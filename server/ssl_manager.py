"""Let's Encrypt short-lived IP SSL certificate manager for FreeMyFinance Sync Server."""

from __future__ import annotations

import datetime as dt
import json
import os
import shutil
import subprocess
import time
from pathlib import Path
from typing import Any

from cryptography import x509

BASE_DIR = Path(__file__).resolve().parent
DATA_DIR = Path(os.environ.get("FMF_DATA_DIR", str(BASE_DIR / "data")))
SSL_DIR = DATA_DIR / "ssl"
CONFIG_PATH = SSL_DIR / "config.json"
CERT_PATH = SSL_DIR / "fullchain.pem"
KEY_PATH = SSL_DIR / "privkey.pem"

RENEW_THRESHOLD_HOURS = 72.0

_DEFAULT_CONFIG: dict[str, Any] = {
    "enabled": False,
    "auto_renew": True,
    "public_ip": "",
    "https_port": 4434,
    "acme_tool": "",
    "last_renewed_at": 0,
    "last_message": "尚未配置 IP HTTPS 证书",
}


def _ensure_dir() -> None:
    SSL_DIR.mkdir(parents=True, exist_ok=True)


def load_config() -> dict[str, Any]:
    _ensure_dir()
    cfg = dict(_DEFAULT_CONFIG)
    if CONFIG_PATH.exists():
        try:
            loaded = json.loads(CONFIG_PATH.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                cfg.update(loaded)
        except Exception:
            pass
    return cfg


def save_config(cfg: dict[str, Any]) -> dict[str, Any]:
    _ensure_dir()
    merged = dict(_DEFAULT_CONFIG)
    merged.update(cfg)
    CONFIG_PATH.write_text(
        json.dumps(merged, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    return merged


def active_ssl_files() -> tuple[str, str] | None:
    cfg = load_config()
    if cfg.get("enabled") and CERT_PATH.exists() and KEY_PATH.exists():
        return (str(CERT_PATH), str(KEY_PATH))
    return None


def inspect_cert() -> dict[str, Any]:
    if not CERT_PATH.exists() or not KEY_PATH.exists():
        return {
            "exists": False,
            "not_after": None,
            "remaining_hours": 0.0,
            "san_ips": [],
            "error": "",
        }
    try:
        raw = CERT_PATH.read_bytes()
        cert = x509.load_pem_x509_certificate(raw)
        not_after = cert.not_valid_after_utc
        remaining_hours = (
            not_after - dt.datetime.now(dt.timezone.utc)
        ).total_seconds() / 3600.0
        san_ips: list[str] = []
        try:
            ext = cert.extensions.get_extension_for_class(x509.SubjectAlternativeName)
            san_ips = [str(ip) for ip in ext.value.get_values_for_type(x509.IPAddress)]
        except x509.ExtensionNotFound:
            pass
        return {
            "exists": True,
            "not_after": not_after.isoformat(),
            "remaining_hours": round(remaining_hours, 1),
            "san_ips": san_ips,
            "error": "",
        }
    except Exception as exc:
        return {
            "exists": False,
            "not_after": None,
            "remaining_hours": 0.0,
            "san_ips": [],
            "error": str(exc),
        }


def detect_acme_tool(preferred: str = "") -> tuple[str, str]:
    """Return (kind, executable_path) where kind is 'certbot', 'simple-acme', or ''."""
    pref = preferred.strip()
    if pref and Path(pref).exists():
        name = Path(pref).name.lower()
        return ("simple-acme" if "wacs" in name else "certbot", pref)
    certbot = shutil.which("certbot")
    if certbot:
        return ("certbot", certbot)
    for exe in ("wacs.exe", "wacs", "simple-acme.exe"):
        found = shutil.which(exe)
        if found:
            return ("simple-acme", found)
    for candidate in (
        r"C:\simple-acme\wacs.exe",
        r"C:\win-acme\wacs.exe",
        r"C:\Certbot\bin\certbot.exe",
    ):
        if Path(candidate).exists():
            name = Path(candidate).name.lower()
            return ("simple-acme" if "wacs" in name else "certbot", candidate)
    return ("", "")


def needs_renewal() -> bool:
    info = inspect_cert()
    if not info["exists"]:
        return True
    return float(info["remaining_hours"]) < RENEW_THRESHOLD_HOURS


def issue_or_renew_ip_cert(ip: str | None = None) -> tuple[bool, str]:
    cfg = load_config()
    target_ip = (ip if ip is not None else str(cfg.get("public_ip", ""))).strip()
    if not target_ip:
        return False, "请先填写服务器公网 IPv4 地址"

    kind, exe = detect_acme_tool(str(cfg.get("acme_tool", "")))
    if not exe:
        msg = (
            "未检测到 certbot 或 simple-acme（wacs.exe）。"
            "请先安装 certbot (>= 4.0) 或 simple-acme，并放行 TCP 80 端口后重试。"
        )
        cfg["public_ip"] = target_ip
        cfg["last_message"] = msg
        save_config(cfg)
        return False, msg

    _ensure_dir()
    creationflags = getattr(subprocess, "CREATE_NO_WINDOW", 0)

    if kind == "certbot":
        work_dir = SSL_DIR / "certbot_work"
        config_dir = SSL_DIR / "certbot_conf"
        logs_dir = SSL_DIR / "certbot_logs"
        for d in (work_dir, config_dir, logs_dir):
            d.mkdir(parents=True, exist_ok=True)
        cmd = [
            exe,
            "certonly",
            "--standalone",
            "--preferred-challenges",
            "http",
            "--preferred-profile",
            "shortlived",
            "--ip-address",
            target_ip,
            "--non-interactive",
            "--agree-tos",
            "--register-unsafely-without-email",
            "--force-renewal",
            "--config-dir",
            str(config_dir),
            "--work-dir",
            str(work_dir),
            "--logs-dir",
            str(logs_dir),
        ]
        try:
            proc = subprocess.run(
                cmd,
                capture_output=True,
                text=True,
                timeout=180,
                creationflags=creationflags,
                check=False,
            )
            if proc.returncode != 0:
                tail = (proc.stderr or proc.stdout or "").strip()[-400:]
                msg = f"certbot 申请/续期失败：{tail or proc.returncode}"
                cfg["public_ip"] = target_ip
                cfg["last_message"] = msg
                save_config(cfg)
                return False, msg
            live_dir = config_dir / "live" / target_ip
            src_cert = live_dir / "fullchain.pem"
            src_key = live_dir / "privkey.pem"
            if not src_cert.exists() or not src_key.exists():
                msg = f"certbot 执行完成但未找到证书文件：{live_dir}"
                cfg["public_ip"] = target_ip
                cfg["last_message"] = msg
                save_config(cfg)
                return False, msg
            shutil.copyfile(src_cert, CERT_PATH)
            shutil.copyfile(src_key, KEY_PATH)
        except Exception as exc:
            msg = f"调用 certbot 异常：{exc}"
            cfg["public_ip"] = target_ip
            cfg["last_message"] = msg
            save_config(cfg)
            return False, msg
    else:
        cmd = [
            exe,
            "--source",
            "manual",
            "--host",
            target_ip,
            "--validation",
            "selfhosting",
            "--validationmode",
            "http-01",
            "--profile",
            "shortlived",
            "--baseuri",
            "https://acme-v02.api.letsencrypt.org/",
            "--store",
            "pemfiles",
            "--pemfilespath",
            str(SSL_DIR),
            "--pemfilesname",
            "fmf_ip",
            "--accepttos",
            "--notaskscheduler",
            "--closeonfinish",
        ]
        email = str(cfg.get("email", "")).strip()
        if email:
            cmd.extend(["--emailaddress", email])
        try:
            proc = subprocess.run(
                cmd,
                capture_output=True,
                text=True,
                encoding="utf-8",
                errors="replace",
                timeout=180,
                creationflags=creationflags,
                check=False,
            )
            if proc.returncode != 0:
                combined = ((proc.stderr or "") + "\n" + (proc.stdout or "")).strip()
                tail = combined[-600:]
                msg = f"simple-acme 申请/续期失败（exit {proc.returncode}）：\n{tail or '无控制台输出，请检查 C:\\simple-acme\\wacs.exe 权限或日志'}"
                cfg["public_ip"] = target_ip
                cfg["last_message"] = msg
                save_config(cfg)
                return False, msg
            src_cert = SSL_DIR / "fmf_ip-chain.pem"
            if not src_cert.exists():
                src_cert = SSL_DIR / "fmf_ip-crt.pem"
            src_key = SSL_DIR / "fmf_ip-key.pem"
            if not src_cert.exists() or not src_key.exists():
                msg = "simple-acme 执行完成但未找到 fmf_ip-chain.pem / fmf_ip-key.pem"
                cfg["public_ip"] = target_ip
                cfg["last_message"] = msg
                save_config(cfg)
                return False, msg
            shutil.copyfile(src_cert, CERT_PATH)
            shutil.copyfile(src_key, KEY_PATH)
        except Exception as exc:
            msg = f"调用 simple-acme 异常：{exc}"
            cfg["public_ip"] = target_ip
            cfg["last_message"] = msg
            save_config(cfg)
            return False, msg

    info = inspect_cert()
    cfg["public_ip"] = target_ip
    cfg["last_renewed_at"] = int(time.time())
    cfg["last_message"] = f"证书已更新，剩余 {info['remaining_hours']} 小时"
    save_config(cfg)
    return True, cfg["last_message"]
