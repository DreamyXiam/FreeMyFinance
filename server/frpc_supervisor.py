"""Built-in SakuraFrp / frpc companion supervisor for FreeMyFinance Sync Server.

Reads `server/frpc.toml` (SakuraFrp TOML format), generates a deterministic 10-year
TLS certificate for Auto-HTTPS (required by Mainland China data-center compliance on TCP tunnels),
and supervises `server/frp/frpc.exe` with `--watch <server_pid>` so frpc starts and stops
atomically alongside the Python sync server.
"""

from __future__ import annotations

import base64
import datetime as dt
import hashlib
import hmac
import logging
import os
import subprocess
import threading
import time
from pathlib import Path
from typing import Any

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import NameOID

try:
    import tomllib  # Python 3.11+
except ModuleNotFoundError:  # pragma: no cover
    tomllib = None  # type: ignore[assignment]

logger = logging.getLogger("freemyfinance.sync")

_SECP256R1_ORDER = int(
    "FFFFFFFF00000000FFFFFFFFFFFFFFFFBCE6FAADA7179E84F3B9CAC2FC632551",
    16,
)


def parse_frpc_toml(toml_path: Path) -> dict[str, Any]:
    text = toml_path.read_text(encoding="utf-8")
    if tomllib is not None:
        return tomllib.loads(text)
    # Minimal fallback parser for Python 3.10 without tomllib
    data: dict[str, Any] = {"auth": {}, "transport": {"tls": {}}, "proxies": []}
    cur_proxy: dict[str, Any] | None = None
    for raw in text.splitlines():
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        if line == "[[proxies]]":
            cur_proxy = {}
            data["proxies"].append(cur_proxy)
            continue
        if "=" not in line:
            continue
        k, v = [p.strip() for p in line.split("=", 1)]
        if "#" in v and not (v.startswith('"') or v.startswith("'")):
            v = v.split("#", 1)[0].strip()
        parsed_v: Any
        if (v.startswith('"') and v.endswith('"')) or (v.startswith("'") and v.endswith("'")):
            parsed_v = v[1:-1]
        elif v.lower() in ("true", "false"):
            parsed_v = v.lower() == "true"
        elif v.isdigit():
            parsed_v = int(v)
        else:
            parsed_v = v
        if cur_proxy is not None:
            cur_proxy[k] = parsed_v
        elif k == "auth.token":
            data["auth"]["token"] = parsed_v
        elif k == "transport.tls.enable":
            data["transport"]["tls"]["enable"] = parsed_v
        elif k == "transport.tls.disableCustomTLSFirstByte":
            data["transport"]["tls"]["disableCustomTLSFirstByte"] = parsed_v
        else:
            data[k] = parsed_v
    return data


def ensure_deterministic_tls_cert(
    cert_dir: Path,
    *,
    server_addr: str,
    auth_token: str,
) -> str:
    """Ensure `<server_addr>.crt` and `<server_addr>.key` exist in `cert_dir`.

    Derives the ECDSA P-256 keypair deterministically from `(auth_token, server_addr)` so
    SubjectPublicKeyInfo (SPKI) remains identical even across fresh Windows Server deployments.
    Returns base64-encoded DER SubjectPublicKeyInfo for client SPKI pinning.
    """
    cert_dir.mkdir(parents=True, exist_ok=True)
    crt_file = cert_dir / f"{server_addr}.crt"
    key_file = cert_dir / f"{server_addr}.key"

    seed = hmac.new(
        auth_token.encode("utf-8"),
        f"FMF-AutoHTTPS-SPKI-v1:{server_addr.lower()}".encode("utf-8"),
        hashlib.sha256,
    ).digest()
    priv_int = (int.from_bytes(seed, "big") % (_SECP256R1_ORDER - 1)) + 1
    priv_key = ec.derive_private_key(priv_int, ec.SECP256R1())
    spki_der = priv_key.public_key().public_bytes(
        serialization.Encoding.DER,
        serialization.PublicFormat.SubjectPublicKeyInfo,
    )
    spki_b64 = base64.b64encode(spki_der).decode("ascii")

    regenerate = True
    if crt_file.exists() and key_file.exists():
        try:
            existing = x509.load_pem_x509_certificate(crt_file.read_bytes())
            existing_spki = existing.public_key().public_bytes(
                serialization.Encoding.DER,
                serialization.PublicFormat.SubjectPublicKeyInfo,
            )
            if existing_spki == spki_der and existing.not_valid_after_utc > dt.datetime.now(
                dt.timezone.utc
            ) + dt.timedelta(days=30):
                regenerate = False
        except Exception:
            regenerate = True

    if regenerate:
        subject = issuer = x509.Name(
            [
                x509.NameAttribute(NameOID.COUNTRY_NAME, "CN"),
                x509.NameAttribute(NameOID.ORGANIZATION_NAME, "FreeMyFinance Sync"),
                x509.NameAttribute(NameOID.COMMON_NAME, server_addr),
            ]
        )
        serial_int = int.from_bytes(hashlib.sha256(spki_der).digest()[:15], "big") | 1
        cert = (
            x509.CertificateBuilder()
            .subject_name(subject)
            .issuer_name(issuer)
            .public_key(priv_key.public_key())
            .serial_number(serial_int)
            .not_valid_before(dt.datetime(2025, 1, 1, 0, 0, 0, tzinfo=dt.timezone.utc))
            .not_valid_after(dt.datetime(2036, 12, 31, 23, 59, 59, tzinfo=dt.timezone.utc))
            .add_extension(
                x509.SubjectAlternativeName([x509.DNSName(server_addr)]),
                critical=False,
            )
            .sign(priv_key, hashes.SHA256())
        )
        key_pem = priv_key.private_bytes(
            serialization.Encoding.PEM,
            serialization.PrivateFormat.TraditionalOpenSSL,
            serialization.NoEncryption(),
        )
        crt_pem = cert.public_bytes(serialization.Encoding.PEM)
        key_file.write_bytes(key_pem)
        crt_file.write_bytes(crt_pem)
        logger.info("Generated 10-year deterministic TLS cert for %s (SPKI=%s)", server_addr, spki_b64)

    return spki_b64


def build_runtime_ini(
    parsed: dict[str, Any],
    *,
    cert_dir: Path,
    server_port_override: int | None = None,
) -> tuple[Path, list[str]]:
    """Convert `frpc.toml` config into SakuraFrp `0.51.0-sakura` `frpc.runtime.ini`."""
    user = str(parsed.get("user", "")).strip()
    auth = parsed.get("auth") or {}
    token = str(auth.get("token") or parsed.get("token") or "").strip()
    server_addr = str(parsed.get("serverAddr") or parsed.get("server_addr") or "").strip()
    server_port = int(parsed.get("serverPort") or parsed.get("server_port") or 7000)

    transport = parsed.get("transport") or {}
    tls_cfg = transport.get("tls") or {}
    tls_enable = bool(tls_cfg.get("enable", False))
    disable_first_byte = bool(tls_cfg.get("disableCustomTLSFirstByte", False))

    if not server_addr or not token:
        raise ValueError("frpc.toml 缺少 serverAddr 或 auth.token")

    ensure_deterministic_tls_cert(cert_dir, server_addr=server_addr, auth_token=token)

    lines = [
        "[common]",
        f"server_addr = {server_addr}",
        f"server_port = {server_port}",
        f"token = {token}",
        "login_fail_exit = false",
        f"tls_enable = {'true' if tls_enable else 'false'}",
        f"disable_custom_tls_first_byte = {'true' if disable_first_byte else 'false'}",
    ]
    if user:
        lines.insert(1, f"user = {user}")

    endpoints: list[str] = []
    proxies = parsed.get("proxies") or []
    for idx, p in enumerate(proxies):
        if not isinstance(p, dict):
            continue
        name = str(p.get("name") or f"proxy_{idx + 1}").strip()
        ptype = str(p.get("type") or "tcp").strip().lower()
        local_ip = str(p.get("localIP") or p.get("local_ip") or "127.0.0.1").strip()
        local_port = int(server_port_override or p.get("localPort") or p.get("local_port") or 8765)
        remote_port = p.get("remotePort") or p.get("remote_port")
        auto_https = p.get("autoHttps", p.get("auto_https", "auto" if ptype == "tcp" else ""))

        lines.extend(
            [
                "",
                f"[{name}]",
                f"type = {ptype}",
                f"local_ip = {local_ip}",
                f"local_port = {local_port}",
            ]
        )
        if remote_port:
            lines.append(f"remote_port = {int(remote_port)}")
        if p.get("customDomains"):
            domains = p["customDomains"]
            if isinstance(domains, list):
                lines.append(f"custom_domains = {','.join(str(d) for d in domains)}")
        if auto_https:
            lines.append(f"auto_https = {auto_https}")
            if remote_port:
                endpoints.append(f"https://{server_addr}:{int(remote_port)}")
        elif remote_port:
            endpoints.append(f"http://{server_addr}:{int(remote_port)}")

    ini_path = cert_dir / "frpc.runtime.ini"
    ini_path.write_text("\n".join(lines) + "\n", encoding="utf-8")
    return ini_path, endpoints


class FrpcSupervisor:
    def __init__(self, *, base_dir: Path, data_dir: Path, local_service_port: int) -> None:
        self.base_dir = base_dir
        self.data_dir = data_dir
        self.local_service_port = local_service_port
        self.toml_path = base_dir / "frpc.toml"
        self.exe_path = base_dir / "frp" / ("frpc.exe" if os.name == "nt" else "frpc")
        self.cert_dir = data_dir / "certs"
        self.log_path = data_dir / "logs" / "frpc.log"

        self._stop_event = threading.Event()
        self._thread: threading.Thread | None = None
        self._proc: subprocess.Popen[str] | None = None
        self._lock = threading.Lock()
        self.connected = False
        self.endpoints: list[str] = []
        self.last_message = "未启用"

    @property
    def enabled(self) -> bool:
        if os.environ.get("FMF_DISABLE_FRPC", "0").lower() in ("1", "true", "yes"):
            return False
        return self.toml_path.exists() and self.exe_path.exists()

    def status_dict(self) -> dict[str, Any]:
        return {
            "enabled": self.enabled,
            "running": self._proc is not None and self._proc.poll() is None,
            "connected": self.connected,
            "endpoints": list(self.endpoints),
            "last_message": self.last_message,
        }

    def start(self) -> None:
        if not self.enabled:
            if not self.toml_path.exists():
                self.last_message = "未检测到 frpc.toml，跳过内置穿透启动"
            elif not self.exe_path.exists():
                self.last_message = f"未找到 {self.exe_path}，跳过内置穿透启动"
            return
        if self._thread and self._thread.is_alive():
            return
        self._stop_event.clear()
        self._thread = threading.Thread(target=self._run_loop, name="frpc-supervisor", daemon=True)
        self._thread.start()

    def stop(self) -> None:
        self._stop_event.set()
        with self._lock:
            proc = self._proc
            self._proc = None
        if proc and proc.poll() is None:
            try:
                proc.terminate()
                proc.wait(timeout=4)
            except Exception:
                try:
                    proc.kill()
                except Exception:
                    pass
        self.connected = False

    def _append_frpc_log(self, line: str) -> None:
        try:
            self.log_path.parent.mkdir(parents=True, exist_ok=True)
            if self.log_path.exists() and self.log_path.stat().st_size > 2 * 1024 * 1024:
                prev = self.log_path.with_suffix(".log.1")
                if prev.exists():
                    prev.unlink()
                self.log_path.rename(prev)
            with self.log_path.open("a", encoding="utf-8") as f:
                f.write(line + "\n")
        except Exception:
            pass

    def _run_loop(self) -> None:
        my_pid = os.getpid()
        while not self._stop_event.is_set():
            try:
                parsed = parse_frpc_toml(self.toml_path)
                ini_path, endpoints = build_runtime_ini(
                    parsed,
                    cert_dir=self.cert_dir,
                    server_port_override=self.local_service_port,
                )
                self.endpoints = endpoints
                cmd = [
                    str(self.exe_path.resolve()),
                    "-n",
                    "--disable_log_color",
                    "--watch",
                    str(my_pid),
                    "-c",
                    str(ini_path.resolve()),
                ]
                creationflags = getattr(subprocess, "CREATE_NO_WINDOW", 0)
                logger.info("Starting companion frpc tunnel -> %s", ", ".join(endpoints) or ini_path.name)
                proc = subprocess.Popen(
                    cmd,
                    cwd=str(self.cert_dir.resolve()),
                    stdout=subprocess.PIPE,
                    stderr=subprocess.STDOUT,
                    text=True,
                    encoding="utf-8",
                    errors="replace",
                    creationflags=creationflags,
                )
                with self._lock:
                    self._proc = proc
                self.last_message = "正在连接穿透节点..."

                assert proc.stdout is not None
                for raw_line in proc.stdout:
                    line = raw_line.rstrip("\r\n")
                    if not line:
                        continue
                    self._append_frpc_log(line)
                    if "隧道启动成功" in line or "start proxy success" in line:
                        self.connected = True
                        ep = self.endpoints[0] if self.endpoints else "公网隧道"
                        self.last_message = f"隧道已连通 ({ep})"
                        logger.info("[frpc] %s", line)
                    elif "[E]" in line or "[W]" in line:
                        self.last_message = line
                        logger.warning("[frpc] %s", line)

                rc = proc.wait()
                self.connected = False
                if self._stop_event.is_set():
                    break
                self.last_message = f"frpc 进程退出 (code={rc})，5 秒后自动重连"
                logger.warning("Companion frpc exited with code %s; restarting in 5s", rc)
            except Exception as exc:
                self.connected = False
                self.last_message = f"frpc 启动异常: {exc}"
                logger.exception("Failed to run companion frpc")

            self._stop_event.wait(5.0)
