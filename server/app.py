"""FreeMyFinance Cloud Sync Server (FastAPI + SQLite WAL + AES-256-GCM at rest).

Designed for lightweight Windows Server self-hosting behind frp / reverse proxy.
"""

from __future__ import annotations

import base64
import datetime as dt
import hashlib
import hmac
import json
import logging
import os
import re
import secrets
import smtplib
import sqlite3
import ssl
import threading
import time
import urllib.error
import urllib.request
from contextlib import asynccontextmanager, contextmanager
from email.header import Header as MimeHeader
from email.message import EmailMessage
from email.utils import formataddr, parseaddr
from logging.handlers import RotatingFileHandler
from pathlib import Path
from typing import Any, Literal

from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from fastapi import BackgroundTasks, Depends, FastAPI, Header, HTTPException, Query, Request, Response
from fastapi.middleware.cors import CORSMiddleware
from fastapi.middleware.gzip import GZipMiddleware
from fastapi.responses import JSONResponse
from pydantic import BaseModel, Field

from frpc_supervisor import FrpcSupervisor

APP_VERSION = "1.1.0"
STARTED_AT = time.time()

logger = logging.getLogger("freemyfinance.sync")
logger.setLevel(logging.INFO)
if not logger.handlers:
    _console = logging.StreamHandler()
    _console.setFormatter(logging.Formatter("%(asctime)s [%(levelname)s] %(message)s"))
    logger.addHandler(_console)

EMAIL_RE = re.compile(r"^[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,24}$")
MAX_PAYLOAD_BYTES = 12 * 1024 * 1024  # 12 MB
MAX_HISTORY_PER_USER = 10
MAX_LOCAL_BACKUPS = 7
CODE_TTL_SECONDS = 600  # 10 minutes
CODE_COOLDOWN_SECONDS = 60
TOKEN_TTL_SECONDS = 90 * 86400  # 90 days
LOGIN_MAX_FAILURES = 5
LOGIN_LOCK_SECONDS = 900  # 15 minutes


def _load_dotenv_if_present() -> None:
    env_path = Path(__file__).resolve().parent / ".env"
    if not env_path.exists():
        return
    for raw_line in env_path.read_text(encoding="utf-8").splitlines():
        line = raw_line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        k, v = line.split("=", 1)
        k = k.strip()
        v = v.strip().strip('"').strip("'")
        if k and k not in os.environ:
            os.environ[k] = v


_load_dotenv_if_present()


class Settings:
    def __init__(self) -> None:
        base_dir = Path(__file__).resolve().parent
        self.host = os.environ.get("HOST", "127.0.0.1").strip() or "127.0.0.1"
        self.port = int(os.environ.get("PORT", "8765"))
        self.db_path = Path(os.environ.get("FMF_DB_PATH", str(base_dir / "data" / "sync.db")))
        self.jwt_secret = os.environ.get("FMF_JWT_SECRET", "").strip()
        self.storage_secret = os.environ.get("FMF_STORAGE_SECRET", "").strip()
        self.admin_password = os.environ.get("FMF_ADMIN_PASSWORD", "").strip()
        self.dev_mode = os.environ.get("FMF_DEV_MODE", "0").lower() in ("1", "true", "yes")
        self.allow_registration = os.environ.get("FMF_ALLOW_REGISTRATION", "1").lower() not in (
            "0",
            "false",
            "no",
        )
        raw_proxies = os.environ.get("FMF_TRUSTED_PROXIES", "127.0.0.1,::1,localhost,testclient")
        self.trusted_proxies = {p.strip() for p in raw_proxies.split(",") if p.strip()}

        self.smtp_host = os.environ.get("SMTP_HOST", "").strip()
        self.smtp_port = int(os.environ.get("SMTP_PORT", "465"))
        self.smtp_user = os.environ.get("SMTP_USER", "").strip()
        self.smtp_pass = os.environ.get("SMTP_PASS", "").strip()
        self.smtp_from = os.environ.get("SMTP_FROM", self.smtp_user).strip()
        self.smtp_ssl = os.environ.get("SMTP_SSL", "true").lower() in ("1", "true", "yes")

        # Optional server-side off-site disaster recovery via WebDAV (e.g. Cloudreve https://cloud.sitmc.club/dav)
        self.webdav_url = os.environ.get("WEBDAV_BACKUP_URL", "").strip().rstrip("/")
        self.webdav_user = os.environ.get("WEBDAV_BACKUP_USER", "").strip()
        self.webdav_pass = os.environ.get("WEBDAV_BACKUP_PASS", "").strip()

        self.data_dir = self.db_path.parent
        self.data_dir.mkdir(parents=True, exist_ok=True)
        self.log_dir = self.data_dir / "logs"
        self.log_dir.mkdir(parents=True, exist_ok=True)
        self.log_file = self.log_dir / "sync_server.log"
        self.backup_dir = self.data_dir / "backups"
        self.backup_dir.mkdir(parents=True, exist_ok=True)

        self.secret_file = self.data_dir / ".server_secrets.json"
        persisted: dict[str, Any] = {}
        if self.secret_file.exists():
            try:
                persisted = json.loads(self.secret_file.read_text(encoding="utf-8"))
            except Exception:
                persisted = {}

        dirty = False
        if not self.jwt_secret:
            self.jwt_secret = persisted.get("jwt_secret") or secrets.token_urlsafe(48)
            persisted["jwt_secret"] = self.jwt_secret
            dirty = True
        if not self.storage_secret:
            self.storage_secret = persisted.get("storage_secret") or secrets.token_urlsafe(48)
            persisted["storage_secret"] = self.storage_secret
            dirty = True
        if not self.admin_password:
            self.admin_password = persisted.get("admin_password") or secrets.token_urlsafe(16)
            persisted["admin_password"] = self.admin_password
            dirty = True
        if "allow_registration" in persisted and "FMF_ALLOW_REGISTRATION" not in os.environ:
            self.allow_registration = bool(persisted["allow_registration"])
        if dirty:
            self.secret_file.write_text(
                json.dumps(persisted, indent=2, ensure_ascii=False),
                encoding="utf-8",
            )

        self.aes_key = hashlib.sha256(self.storage_secret.encode("utf-8")).digest()
        self._configure_file_logger()

    def _configure_file_logger(self) -> None:
        target = str(self.log_file.resolve())
        for h in list(logger.handlers):
            if isinstance(h, RotatingFileHandler):
                if getattr(h, "baseFilename", None) == target:
                    return
                logger.removeHandler(h)
                h.close()
        fh = RotatingFileHandler(
            self.log_file,
            maxBytes=5 * 1024 * 1024,
            backupCount=5,
            encoding="utf-8",
        )
        fh.setFormatter(logging.Formatter("%(asctime)s [%(levelname)s] %(message)s"))
        logger.addHandler(fh)

    def set_allow_registration(self, allow: bool) -> None:
        self.allow_registration = allow
        persisted: dict[str, Any] = {}
        if self.secret_file.exists():
            try:
                persisted = json.loads(self.secret_file.read_text(encoding="utf-8"))
            except Exception:
                persisted = {}
        persisted["allow_registration"] = allow
        self.secret_file.write_text(
            json.dumps(persisted, indent=2, ensure_ascii=False),
            encoding="utf-8",
        )


_settings = Settings()
_rate_lock = threading.Lock()
_ip_send_history: dict[str, list[float]] = {}
_failed_logins: dict[str, list[float]] = {}
_backup_lock = threading.Lock()
_last_auto_backup_day: str = ""


def get_settings() -> Settings:
    return _settings


def reload_settings_for_tests() -> None:
    global _settings, _last_auto_backup_day
    with _rate_lock:
        _ip_send_history.clear()
        _failed_logins.clear()
    _last_auto_backup_day = ""
    _settings = Settings()
    _init_db()


@contextmanager
def get_db():
    conn = sqlite3.connect(str(_settings.db_path), timeout=15.0)
    conn.row_factory = sqlite3.Row
    conn.execute("PRAGMA busy_timeout=15000;")
    conn.execute("PRAGMA synchronous=NORMAL;")
    conn.execute("PRAGMA foreign_keys=ON;")
    try:
        yield conn
        conn.commit()
    except Exception:
        conn.rollback()
        raise
    finally:
        conn.close()


def _init_db() -> None:
    with get_db() as db:
        db.execute("PRAGMA journal_mode=WAL;")
        db.executescript(
            """
            CREATE TABLE IF NOT EXISTS users (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                email TEXT NOT NULL UNIQUE COLLATE NOCASE,
                password_hash TEXT NOT NULL,
                password_salt TEXT NOT NULL,
                nickname TEXT NOT NULL DEFAULT '',
                avatar TEXT NOT NULL DEFAULT '',
                token_version INTEGER NOT NULL DEFAULT 1,
                is_disabled INTEGER NOT NULL DEFAULT 0,
                last_login_at INTEGER,
                last_sync_at INTEGER,
                created_at INTEGER NOT NULL
            );

            CREATE TABLE IF NOT EXISTS email_codes (
                email TEXT NOT NULL COLLATE NOCASE,
                purpose TEXT NOT NULL,
                code_hash TEXT NOT NULL,
                attempts INTEGER NOT NULL DEFAULT 0,
                sent_at INTEGER NOT NULL,
                expires_at INTEGER NOT NULL,
                PRIMARY KEY (email, purpose)
            );

            CREATE TABLE IF NOT EXISTS ledger_snapshots (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                revision INTEGER NOT NULL,
                encrypted_payload BLOB NOT NULL,
                encrypted_rules BLOB,
                encrypted_settings BLOB,
                account_count INTEGER NOT NULL DEFAULT 0,
                entry_count INTEGER NOT NULL DEFAULT 0,
                bookkeeping_days INTEGER NOT NULL DEFAULT 0,
                device_name TEXT NOT NULL DEFAULT '',
                created_at INTEGER NOT NULL,
                UNIQUE (user_id, revision)
            );
            CREATE INDEX IF NOT EXISTS idx_snapshots_user_rev
                ON ledger_snapshots(user_id, revision DESC);

            CREATE TABLE IF NOT EXISTS app_update_config (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                version TEXT NOT NULL DEFAULT '1.1.0',
                download_url TEXT NOT NULL DEFAULT '',
                notes TEXT NOT NULL DEFAULT '',
                force_update INTEGER NOT NULL DEFAULT 0,
                updated_at INTEGER NOT NULL DEFAULT 0
            );

            CREATE TABLE IF NOT EXISTS app_beta_update_config (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                enabled INTEGER NOT NULL DEFAULT 0,
                version TEXT NOT NULL DEFAULT '',
                download_url TEXT NOT NULL DEFAULT '',
                notes TEXT NOT NULL DEFAULT '',
                force_update INTEGER NOT NULL DEFAULT 0,
                updated_at INTEGER NOT NULL DEFAULT 0
            );

            CREATE TABLE IF NOT EXISTS exchange_rates_config (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                hkd_micros INTEGER NOT NULL DEFAULT 0,
                usd_micros INTEGER NOT NULL DEFAULT 0,
                eur_micros INTEGER NOT NULL DEFAULT 0,
                gbp_micros INTEGER NOT NULL DEFAULT 0,
                provider_time TEXT NOT NULL DEFAULT '',
                source TEXT NOT NULL DEFAULT 'server',
                auto_daily_enabled INTEGER NOT NULL DEFAULT 1,
                last_auto_day TEXT NOT NULL DEFAULT '',
                updated_at INTEGER NOT NULL DEFAULT 0
            );

            CREATE TABLE IF NOT EXISTS custom_card_artworks (
                id TEXT PRIMARY KEY,
                brand TEXT NOT NULL DEFAULT 'UnionPay',
                country TEXT NOT NULL DEFAULT 'CN',
                issuer TEXT NOT NULL DEFAULT '',
                type TEXT NOT NULL DEFAULT 'Debit',
                level TEXT NOT NULL DEFAULT 'Standard',
                name TEXT NOT NULL DEFAULT '',
                image_url TEXT NOT NULL,
                preview_url TEXT NOT NULL DEFAULT '',
                created_at INTEGER NOT NULL DEFAULT 0
            );

            CREATE TABLE IF NOT EXISTS shared_ai_config (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                enabled INTEGER NOT NULL DEFAULT 0,
                encrypted_api_key BLOB,
                base_url TEXT NOT NULL DEFAULT 'https://api.deepseek.com',
                model TEXT NOT NULL DEFAULT 'deepseek-flash',
                default_monthly_limit INTEGER NOT NULL DEFAULT 10,
                updated_at INTEGER NOT NULL DEFAULT 0
            );

            CREATE TABLE IF NOT EXISTS ai_usage_monthly (
                user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                month TEXT NOT NULL,
                used_count INTEGER NOT NULL DEFAULT 0,
                total_tokens INTEGER NOT NULL DEFAULT 0,
                updated_at INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (user_id, month)
            );

            CREATE TABLE IF NOT EXISTS ai_call_logs (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                email TEXT NOT NULL DEFAULT '',
                month TEXT NOT NULL,
                model TEXT NOT NULL DEFAULT '',
                prompt_tokens INTEGER NOT NULL DEFAULT 0,
                completion_tokens INTEGER NOT NULL DEFAULT 0,
                total_tokens INTEGER NOT NULL DEFAULT 0,
                created_at INTEGER NOT NULL
            );
            CREATE INDEX IF NOT EXISTS idx_ai_call_logs_month
                ON ai_call_logs(month, id DESC);
            """
        )
        existing_cols = {
            row["name"] for row in db.execute("PRAGMA table_info(users)").fetchall()
        }
        if "avatar" not in existing_cols:
            db.execute("ALTER TABLE users ADD COLUMN avatar TEXT NOT NULL DEFAULT ''")
        if "is_disabled" not in existing_cols:
            db.execute("ALTER TABLE users ADD COLUMN is_disabled INTEGER NOT NULL DEFAULT 0")
        if "last_login_at" not in existing_cols:
            db.execute("ALTER TABLE users ADD COLUMN last_login_at INTEGER")
        if "last_sync_at" not in existing_cols:
            db.execute("ALTER TABLE users ADD COLUMN last_sync_at INTEGER")
        if "ai_monthly_limit" not in existing_cols:
            db.execute("ALTER TABLE users ADD COLUMN ai_monthly_limit INTEGER")
        if "is_beta_tester" not in existing_cols:
            db.execute("ALTER TABLE users ADD COLUMN is_beta_tester INTEGER NOT NULL DEFAULT 0")
        if "last_login_ip" not in existing_cols:
            db.execute("ALTER TABLE users ADD COLUMN last_login_ip TEXT NOT NULL DEFAULT ''")
        if "last_login_region" not in existing_cols:
            db.execute("ALTER TABLE users ADD COLUMN last_login_region TEXT NOT NULL DEFAULT ''")
        if "last_app_version" not in existing_cols:
            db.execute("ALTER TABLE users ADD COLUMN last_app_version TEXT NOT NULL DEFAULT ''")

        snap_cols = {
            row["name"] for row in db.execute("PRAGMA table_info(ledger_snapshots)").fetchall()
        }
        if "encrypted_settings" not in snap_cols:
            db.execute("ALTER TABLE ledger_snapshots ADD COLUMN encrypted_settings BLOB")
        if "bookkeeping_days" not in snap_cols:
            db.execute(
                "ALTER TABLE ledger_snapshots ADD COLUMN bookkeeping_days INTEGER NOT NULL DEFAULT 0"
            )


_init_db()


# --- Networking, Rate Limits & Backup Helpers ---


def _extract_client_ip(request: Request) -> str:
    direct = request.client.host if request.client else "unknown"
    if direct in _settings.trusted_proxies or "*" in _settings.trusted_proxies:
        xff = request.headers.get("x-forwarded-for", "").strip()
        if xff:
            first_hop = xff.split(",")[0].strip()
            if first_hop:
                return first_hop
        xri = request.headers.get("x-real-ip", "").strip()
        if xri:
            return xri
    return direct


def _check_ip_rate_limit(ip: str) -> None:
    now = time.time()
    # Local TCP tunnels (e.g. SakuraFrp TCP mode) forward all users from 127.0.0.1 without X-Forwarded-For;
    # per-email 60s cooldown still protects individual mailboxes, so allow a higher aggregate ceiling on loopback.
    hourly_cap = 120 if ip in _settings.trusted_proxies else 20
    with _rate_lock:
        recent = [t for t in _ip_send_history.get(ip, []) if now - t < 3600]
        if len(recent) >= hourly_cap:
            raise HTTPException(status_code=429, detail="验证码请求过于频繁，请 1 小时后再试")
        recent.append(now)
        _ip_send_history[ip] = recent


def _check_login_allowed(bucket_key: str) -> None:
    now = time.time()
    with _rate_lock:
        recent = [t for t in _failed_logins.get(bucket_key, []) if now - t < LOGIN_LOCK_SECONDS]
        _failed_logins[bucket_key] = recent
        if len(recent) >= LOGIN_MAX_FAILURES:
            wait_min = max(1, int((LOGIN_LOCK_SECONDS - (now - recent[0])) // 60) + 1)
            raise HTTPException(
                status_code=429,
                detail=f"密码连续错误次数过多，已临时锁定，请 {wait_min} 分钟后再试或通过邮箱重置密码",
            )


def _record_login_failure(bucket_key: str) -> None:
    now = time.time()
    with _rate_lock:
        recent = [t for t in _failed_logins.get(bucket_key, []) if now - t < LOGIN_LOCK_SECONDS]
        recent.append(now)
        _failed_logins[bucket_key] = recent


def _clear_login_failures(*bucket_keys: str) -> None:
    with _rate_lock:
        for k in bucket_keys:
            _failed_logins.pop(k, None)


def perform_sqlite_hot_backup(tag: str = "") -> Path:
    """Create a consistent online backup of the WAL SQLite database."""
    stamp = tag or dt.datetime.now().strftime("%Y%m%d-%H%M%S")
    dest_path = _settings.backup_dir / f"sync-{stamp}.db"
    with _backup_lock:
        src = sqlite3.connect(str(_settings.db_path), timeout=15.0)
        dst = sqlite3.connect(str(dest_path))
        try:
            src.backup(dst)
        finally:
            dst.close()
            src.close()
        backups = sorted(
            _settings.backup_dir.glob("sync-*.db"),
            key=lambda p: p.stat().st_mtime,
            reverse=True,
        )
        for old in backups[MAX_LOCAL_BACKUPS:]:
            try:
                old.unlink()
            except OSError:
                pass
    logger.info("SQLite hot backup created: %s (%d bytes)", dest_path.name, dest_path.stat().st_size)
    return dest_path


def _maybe_daily_auto_backup() -> None:
    global _last_auto_backup_day
    today = dt.datetime.now().strftime("%Y%m%d")
    if _last_auto_backup_day == today:
        return
    _last_auto_backup_day = today
    try:
        perform_sqlite_hot_backup(tag=today)
    except Exception:
        logger.warning("Daily SQLite hot backup failed", exc_info=True)


# --- Crypto & Auth Helpers ---


def _hash_password(password: str, salt_hex: str | None = None) -> tuple[str, str]:
    salt = bytes.fromhex(salt_hex) if salt_hex else secrets.token_bytes(16)
    digest = hashlib.pbkdf2_hmac("sha256", password.encode("utf-8"), salt, 310_000)
    return digest.hex(), salt.hex()


def _verify_password(password: str, expected_hex: str, salt_hex: str) -> bool:
    actual_hex, _ = _hash_password(password, salt_hex)
    return hmac.compare_digest(actual_hex, expected_hex)


def _hash_otp(email: str, purpose: str, code: str) -> str:
    msg = f"{email.lower()}:{purpose}:{code}".encode("utf-8")
    return hmac.new(_settings.jwt_secret.encode("utf-8"), msg, hashlib.sha256).hexdigest()


def _b64url_encode(data: bytes) -> str:
    return base64.urlsafe_b64encode(data).rstrip(b"=").decode("ascii")


def _b64url_decode(text: str) -> bytes:
    pad = "=" * ((4 - len(text) % 4) % 4)
    return base64.urlsafe_b64decode(text + pad)


def _issue_token(user_id: int, email: str, token_version: int) -> str:
    now = int(time.time())
    header = _b64url_encode(json.dumps({"alg": "HS256", "typ": "JWT"}).encode("utf-8"))
    payload = _b64url_encode(
        json.dumps(
            {
                "sub": user_id,
                "email": email.lower(),
                "tv": token_version,
                "iat": now,
                "exp": now + TOKEN_TTL_SECONDS,
            }
        ).encode("utf-8")
    )
    signing_input = f"{header}.{payload}".encode("ascii")
    sig = _b64url_encode(
        hmac.new(_settings.jwt_secret.encode("utf-8"), signing_input, hashlib.sha256).digest()
    )
    return f"{header}.{payload}.{sig}"


def _decode_token(token: str) -> dict[str, Any]:
    parts = token.split(".")
    if len(parts) != 3:
        raise HTTPException(status_code=401, detail="登录凭证无效，请重新登录")
    signing_input = f"{parts[0]}.{parts[1]}".encode("ascii")
    expected_sig = _b64url_encode(
        hmac.new(_settings.jwt_secret.encode("utf-8"), signing_input, hashlib.sha256).digest()
    )
    if not hmac.compare_digest(parts[2], expected_sig):
        raise HTTPException(status_code=401, detail="登录凭证签名无效，请重新登录")
    try:
        claims = json.loads(_b64url_decode(parts[1]).decode("utf-8"))
    except Exception as exc:
        raise HTTPException(status_code=401, detail="登录凭证格式损坏") from exc
    if int(claims.get("exp", 0)) < int(time.time()):
        raise HTTPException(status_code=401, detail="登录已过期，请重新登录")
    return claims


def _encrypt_blob(plaintext: str) -> bytes:
    aes = AESGCM(_settings.aes_key)
    nonce = secrets.token_bytes(12)
    ct = aes.encrypt(nonce, plaintext.encode("utf-8"), b"FreeMyFinanceCloud:v1")
    return nonce + ct


def _decrypt_blob(blob: bytes) -> str:
    if len(blob) < 28:
        raise ValueError("Encrypted blob truncated")
    aes = AESGCM(_settings.aes_key)
    pt = aes.decrypt(blob[:12], blob[12:], b"FreeMyFinanceCloud:v1")
    return pt.decode("utf-8")


def _build_from_header() -> tuple[str, str]:
    """Return RFC-compliant (From header, envelope sender email) compatible with QQ/163/Exmail."""
    raw_from = _settings.smtp_from or _settings.smtp_user
    disp_name, addr = parseaddr(raw_from)
    envelope_addr = addr or _settings.smtp_user
    if not disp_name:
        disp_name = "FreeMyFinance"
    encoded_name = str(MimeHeader(disp_name, "utf-8"))
    return formataddr((encoded_name, envelope_addr)), envelope_addr


def _deliver_email_message(msg: EmailMessage, envelope_from: str, to_email: str) -> None:
    if _settings.smtp_ssl:
        with smtplib.SMTP_SSL(_settings.smtp_host, _settings.smtp_port, timeout=15) as server:
            if _settings.smtp_user:
                server.login(_settings.smtp_user, _settings.smtp_pass)
            server.send_message(msg, from_addr=envelope_from, to_addrs=[to_email])
    else:
        with smtplib.SMTP(_settings.smtp_host, _settings.smtp_port, timeout=15) as server:
            server.ehlo()
            if server.has_extn("starttls"):
                server.starttls()
                server.ehlo()
            if _settings.smtp_user:
                server.login(_settings.smtp_user, _settings.smtp_pass)
            server.send_message(msg, from_addr=envelope_from, to_addrs=[to_email])


def _send_smtp_email(to_email: str, code: str, purpose: str) -> None:
    action_label = "注册账号" if purpose == "register" else "重置密码"
    if not _settings.smtp_host:
        if _settings.dev_mode:
            logger.info("[DEV_MODE] Email OTP for %s (%s): %s", to_email, purpose, code)
            return
        raise HTTPException(status_code=503, detail="服务端尚未配置 SMTP 发信邮箱")

    from_header, envelope_from = _build_from_header()
    msg = EmailMessage()
    msg["Subject"] = f"【FreeMyFinance】您的{action_label}验证码：{code}"
    msg["From"] = from_header
    msg["To"] = to_email
    msg.set_content(
        f"您好！\n\n您正在 FreeMyFinance 进行{action_label}操作。\n"
        f"您的 6 位验证码为：{code}\n\n"
        f"验证码 10 分钟内有效，如非本人操作请忽略本邮件。"
    )
    msg.add_alternative(
        f"""
        <div style="font-family:-apple-system,BlinkMacSystemFont,'Segoe UI',Roboto,sans-serif;max-width:460px;margin:0 auto;padding:24px;border-radius:16px;background:#f7fbfb;border:1px solid #d9efed;">
          <div style="color:#39C5BB;font-weight:800;font-size:18px;">FreeMyFinance 云同步</div>
          <p style="color:#1e293b;font-size:14px;margin-top:14px;">您正在进行<strong>{action_label}</strong>，请在应用内输入以下验证码：</p>
          <div style="margin:18px 0;padding:14px 20px;background:#ffffff;border-radius:12px;text-align:center;font-size:28px;font-weight:800;letter-spacing:6px;color:#0f172a;border:1px solid #bce8e4;">
            {code}
          </div>
          <p style="color:#64748b;font-size:12px;">验证码 10 分钟内有效，请勿泄露给他人。如非本人操作请直接忽略。</p>
        </div>
        """,
        subtype="html",
    )

    try:
        _deliver_email_message(msg, envelope_from, to_email)
        logger.info("Sent OTP email (%s) to %s", purpose, to_email)
    except Exception as exc:
        logger.exception("Failed to send SMTP email to %s", to_email)
        raise HTTPException(status_code=502, detail="验证码邮件发送失败，请稍后重试") from exc


def _webdav_state_path() -> Path:
    return _settings.data_dir / "webdav_backup_state.json"


def get_webdav_backup_state() -> dict[str, Any]:
    path = _webdav_state_path()
    default: dict[str, Any] = {
        "auto_24h_enabled": False,
        "last_backup_at": 0,
        "last_filename": "",
        "last_bytes": 0,
        "last_status": "",
    }
    if path.exists():
        try:
            loaded = json.loads(path.read_text(encoding="utf-8"))
            if isinstance(loaded, dict):
                default.update(loaded)
        except Exception:
            pass
    default["configured"] = bool(
        _settings.webdav_url and _settings.webdav_user and _settings.webdav_pass
    )
    return default


def _save_webdav_backup_state(state: dict[str, Any]) -> None:
    clean = {k: v for k, v in state.items() if k != "configured"}
    _webdav_state_path().write_text(
        json.dumps(clean, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )


def set_webdav_auto_sync(enabled: bool) -> dict[str, Any]:
    state = get_webdav_backup_state()
    state["auto_24h_enabled"] = bool(enabled)
    _save_webdav_backup_state(state)
    logger.info("WebDAV 24h auto backup set to %s", bool(enabled))
    return get_webdav_backup_state()


def _build_webdav_ssl_context() -> ssl.SSLContext:
    """Build a TLS context that works cleanly on Windows Server with missing OpenSSL CA paths."""
    try:
        import certifi  # type: ignore[import-not-found]

        return ssl.create_default_context(cafile=certifi.where())
    except Exception:
        ctx = ssl.create_default_context()
        try:
            ctx.load_default_certs()
        except Exception:
            pass
        return ctx


def perform_webdav_full_backup() -> dict[str, Any]:
    s = Settings()
    if not (s.webdav_url and s.webdav_user and s.webdav_pass):
        raise RuntimeError(
            "未配置 WEBDAV_BACKUP_URL / WEBDAV_BACKUP_USER / WEBDAV_BACKUP_PASS，请先在 .env 中填写。"
        )
    dest = perform_sqlite_hot_backup(tag="webdav")
    payload = dest.read_bytes()
    auth = base64.b64encode(
        f"{s.webdav_user}:{s.webdav_pass}".encode("utf-8")
    ).decode("ascii")
    target = f"{s.webdav_url}/fmf_server_db_latest.db"
    req = urllib.request.Request(
        target,
        data=payload,
        method="PUT",
        headers={
            "Authorization": f"Basic {auth}",
            "Content-Type": "application/octet-stream",
        },
    )
    ssl_ctx = _build_webdav_ssl_context()
    with urllib.request.urlopen(req, timeout=30, context=ssl_ctx) as resp:
        status = int(resp.status)
    now_ts = int(time.time())
    state = get_webdav_backup_state()
    state.update(
        {
            "last_backup_at": now_ts,
            "last_filename": dest.name,
            "last_bytes": len(payload),
            "last_status": f"HTTP {status}",
        }
    )
    _save_webdav_backup_state(state)
    logger.info(
        "WebDAV full DB backup succeeded: %s (%d bytes, HTTP %s)",
        dest.name,
        len(payload),
        status,
    )
    return {
        "ok": True,
        "filename": dest.name,
        "size_bytes": len(payload),
        "http_status": status,
        "last_backup_at": now_ts,
    }


def _maybe_24h_webdav_auto_backup() -> None:
    try:
        state = get_webdav_backup_state()
        if not state.get("auto_24h_enabled"):
            return
        if not state.get("configured"):
            return
        last_ts = int(state.get("last_backup_at") or 0)
        if time.time() - last_ts < 86400:
            return
        perform_webdav_full_backup()
    except Exception:
        logger.warning("24h WebDAV auto backup failed", exc_info=True)


def _backup_encrypted_snapshot_to_webdav(user_id: int, revision: int, blob: bytes) -> None:
    if not (_settings.webdav_url and _settings.webdav_user and _settings.webdav_pass):
        return
    try:
        auth = base64.b64encode(
            f"{_settings.webdav_user}:{_settings.webdav_pass}".encode("utf-8")
        ).decode("ascii")
        target = f"{_settings.webdav_url}/fmf_user_{user_id}_latest.enc"
        req = urllib.request.Request(
            target,
            data=blob,
            method="PUT",
            headers={
                "Authorization": f"Basic {auth}",
                "Content-Type": "application/octet-stream",
            },
        )
        with urllib.request.urlopen(
            req,
            timeout=15,
            context=_build_webdav_ssl_context(),
        ) as resp:
            logger.info("WebDAV off-site backup user=%s rev=%s status=%s", user_id, revision, resp.status)
    except Exception:
        logger.warning("WebDAV off-site backup failed for user=%s rev=%s", user_id, revision, exc_info=True)


def get_current_user(
    request: Request,
    authorization: str | None = Header(default=None),
    x_app_version: str | None = Header(default=None),
) -> sqlite3.Row:
    if not authorization or not authorization.lower().startswith("bearer "):
        raise HTTPException(status_code=401, detail="请先登录云账号")
    token = authorization[7:].strip()
    claims = _decode_token(token)
    with get_db() as db:
        row = db.execute("SELECT * FROM users WHERE id = ?", (int(claims["sub"]),)).fetchone()
    if not row:
        raise HTTPException(status_code=401, detail="登录状态已失效，请重新登录")
    if int(row["is_disabled"] or 0) != 0:
        raise HTTPException(status_code=403, detail="该账号已被管理员冻结")
    if int(row["token_version"]) != int(claims.get("tv", -1)):
        raise HTTPException(status_code=401, detail="登录状态已失效，请重新登录")
    client_ip = _extract_client_ip(request)
    clean_ver = (x_app_version or "").strip().lstrip("vV")[:32]
    row_keys = row.keys()
    cur_ip = (row["last_login_ip"] if "last_login_ip" in row_keys else "") or ""
    cur_region = (row["last_login_region"] if "last_login_region" in row_keys else "") or ""
    cur_ver = (row["last_app_version"] if "last_app_version" in row_keys else "") or ""
    need_ip = bool(client_ip) and (client_ip != cur_ip or not cur_region)
    need_ver = bool(clean_ver) and clean_ver != cur_ver
    if need_ip or need_ver:
        _record_user_client_meta_async(
            int(row["id"]),
            client_ip if need_ip else "",
            clean_ver if need_ver else "",
        )
    return row


def require_admin(
    request: Request,
    x_admin_token: str | None = Header(default=None),
) -> None:
    client_ip = _extract_client_ip(request)
    bucket = f"admin:{client_ip}"
    _check_login_allowed(bucket)
    provided = (x_admin_token or "").strip()
    if not provided or not hmac.compare_digest(provided, _settings.admin_password):
        _record_login_failure(bucket)
        raise HTTPException(status_code=401, detail="管理员密钥错误")
    _clear_login_failures(bucket)


# --- Schemas ---


class SendCodeRequest(BaseModel):
    email: str
    purpose: Literal["register", "reset"] = "register"


class RegisterRequest(BaseModel):
    email: str
    code: str = Field(min_length=6, max_length=6)
    password: str = Field(min_length=8, max_length=128)
    nickname: str = Field(default="", max_length=32)
    avatar: str = Field(default="", max_length=280000)


class LoginRequest(BaseModel):
    email: str
    password: str = Field(min_length=1, max_length=128)


class ResetPasswordRequest(BaseModel):
    email: str
    code: str = Field(min_length=6, max_length=6)
    new_password: str = Field(min_length=8, max_length=128)


class ChangePasswordRequest(BaseModel):
    old_password: str = Field(min_length=1, max_length=128)
    new_password: str = Field(min_length=8, max_length=128)


class DeleteAccountRequest(BaseModel):
    password: str = Field(min_length=1, max_length=128)


class ProfileUpdateRequest(BaseModel):
    nickname: str | None = Field(default=None, max_length=32)
    avatar: str | None = Field(default=None, max_length=280000)


class LedgerPushRequest(BaseModel):
    payload: str
    rules_json: str = ""
    settings_json: str = Field(default="", max_length=512000)
    account_count: int = Field(default=0, ge=0, le=10000)
    entry_count: int = Field(default=0, ge=0, le=1000000)
    bookkeeping_days: int = Field(default=0, ge=0, le=100000)
    device_name: str = Field(default="", max_length=64)
    base_revision: int | None = Field(default=None, ge=0)


class AdminTestEmailRequest(BaseModel):
    email: str


class AdminRegistrationToggleRequest(BaseModel):
    allow: bool


class AdminUserStatusRequest(BaseModel):
    disabled: bool


class SharedAiChatRequest(BaseModel):
    messages: list[dict[str, Any]] = Field(min_length=1, max_length=20)
    max_tokens: int = Field(default=1200, ge=1, le=2048)
    temperature: float | None = Field(default=None, ge=0.0, le=2.0)
    thinking: dict[str, Any] | None = None


class AdminAppUpdateRequest(BaseModel):
    version: str = Field(min_length=5, max_length=20)
    download_url: str = Field(default="", max_length=500)
    notes: str = Field(default="", max_length=2000)
    force_update: bool = False


# --- App & Routes ---


_frpc = FrpcSupervisor(
    base_dir=Path(__file__).resolve().parent,
    data_dir=_settings.data_dir,
    local_service_port=_settings.port,
)


@asynccontextmanager
async def _lifespan(_app: FastAPI):
    _frpc.local_service_port = _settings.port
    _frpc.data_dir = _settings.data_dir
    _frpc.cert_dir = _settings.data_dir / "certs"
    _frpc.log_path = _settings.data_dir / "logs" / "frpc.log"
    _frpc.start()
    try:
        yield
    finally:
        _frpc.stop()


app = FastAPI(title="FreeMyFinance Cloud Sync API", version=APP_VERSION, lifespan=_lifespan)
app.add_middleware(GZipMiddleware, minimum_size=512)
app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE"],
    allow_headers=["Authorization", "Content-Type", "X-Admin-Token"],
)


def _normalize_email(raw: str) -> str:
    email = raw.strip().lower()
    if not EMAIL_RE.match(email) or len(email) > 120:
        raise HTTPException(status_code=400, detail="请输入有效的邮箱地址")
    return email


def _validate_avatar_value(raw: str) -> str:
    v = raw.strip()
    if not v:
        return ""
    if len(v) > 280000:
        raise HTTPException(status_code=413, detail="头像图片过大，请选择较小的图片")
    if v.startswith("preset:") or v.startswith("data:image/"):
        return v
    raise HTTPException(status_code=400, detail="不支持的头像格式")


def _user_dict(row: sqlite3.Row) -> dict[str, Any]:
    nickname = (row["nickname"] or "").strip()
    if not nickname:
        nickname = row["email"].split("@")[0]
    avatar = row["avatar"] if "avatar" in row.keys() and row["avatar"] else ""
    return {
        "id": int(row["id"]),
        "email": row["email"],
        "nickname": nickname,
        "avatar": avatar,
        "created_at": int(row["created_at"]),
    }


def _consume_email_code(db: sqlite3.Connection, email: str, purpose: str, code: str) -> None:
    now = int(time.time())
    db.execute("DELETE FROM email_codes WHERE expires_at < ?", (now - 60,))
    row = db.execute(
        "SELECT * FROM email_codes WHERE email = ? AND purpose = ?",
        (email, purpose),
    ).fetchone()
    if not row or int(row["expires_at"]) < now:
        raise HTTPException(status_code=400, detail="验证码不存在或已过期，请重新获取")
    if int(row["attempts"]) >= 5:
        db.execute("DELETE FROM email_codes WHERE email = ? AND purpose = ?", (email, purpose))
        raise HTTPException(status_code=400, detail="验证码错误次数过多，请重新获取")
    expected = row["code_hash"]
    actual = _hash_otp(email, purpose, code.strip())
    if not hmac.compare_digest(actual, expected):
        db.execute(
            "UPDATE email_codes SET attempts = attempts + 1 WHERE email = ? AND purpose = ?",
            (email, purpose),
        )
        raise HTTPException(status_code=400, detail="验证码不正确")
    db.execute("DELETE FROM email_codes WHERE email = ? AND purpose = ?", (email, purpose))


def _format_uptime(seconds: float) -> str:
    sec = max(0, int(seconds))
    days, rem = divmod(sec, 86400)
    hours, rem = divmod(rem, 3600)
    mins, s = divmod(rem, 60)
    if days > 0:
        return f"{days}天 {hours}小时 {mins}分"
    if hours > 0:
        return f"{hours}小时 {mins}分"
    return f"{mins}分 {s}秒"


def _db_total_bytes() -> int:
    total = 0
    for suffix in ("", "-wal", "-shm"):
        p = Path(f"{_settings.db_path}{suffix}")
        if p.exists():
            total += p.stat().st_size
    return total


# --- JSON Status & Health Endpoints (No Web HTML UI) ---


@app.get("/")
def public_status_json() -> dict[str, Any]:
    return {
        "ok": True,
        "service": "FreeMyFinance Sync",
        "version": APP_VERSION,
        "allow_registration": _settings.allow_registration,
        "uptime_seconds": int(time.time() - STARTED_AT),
    }


def _parse_semver_tuple(raw: str) -> tuple[int, int, int] | None:
    cleaned = (raw or "").strip().lstrip("vV")
    parts = cleaned.split(".")
    if len(parts) != 3:
        return None
    try:
        return (int(parts[0]), int(parts[1]), int(parts[2]))
    except ValueError:
        return None


def _get_app_update_dict() -> dict[str, Any]:
    with get_db() as db:
        row = db.execute("SELECT * FROM app_update_config WHERE id = 1").fetchone()
    if not row:
        return {
            "version": APP_VERSION,
            "download_url": "",
            "notes": "",
            "force_update": False,
            "channel": "stable",
            "updated_at": 0,
        }
    return {
        "version": str(row["version"] or APP_VERSION).strip(),
        "download_url": str(row["download_url"] or "").strip(),
        "notes": str(row["notes"] or ""),
        "force_update": bool(row["force_update"]),
        "channel": "stable",
        "updated_at": int(row["updated_at"] or 0),
    }


def _get_beta_update_dict() -> dict[str, Any]:
    with get_db() as db:
        row = db.execute("SELECT * FROM app_beta_update_config WHERE id = 1").fetchone()
    if not row:
        return {
            "enabled": False,
            "version": "",
            "download_url": "",
            "notes": "",
            "force_update": False,
            "channel": "beta",
            "updated_at": 0,
        }
    return {
        "enabled": bool(row["enabled"]),
        "version": str(row["version"] or "").strip(),
        "download_url": str(row["download_url"] or "").strip(),
        "notes": str(row["notes"] or ""),
        "force_update": bool(row["force_update"]),
        "channel": "beta",
        "updated_at": int(row["updated_at"] or 0),
    }


def _try_get_optional_user(authorization: str | None) -> sqlite3.Row | None:
    if not authorization or not authorization.lower().startswith("bearer "):
        return None
    token = authorization[7:].strip()
    if not token:
        return None
    try:
        claims = _decode_token(token)
        with get_db() as db:
            row = db.execute("SELECT * FROM users WHERE id = ?", (int(claims["sub"]),)).fetchone()
        if not row or int(row["is_disabled"] or 0) != 0:
            return None
        if int(row["token_version"]) != int(claims.get("tv", -1)):
            return None
        return row
    except Exception:
        return None


@app.get("/api/v1/health")
def health() -> dict[str, Any]:
    return {
        "ok": True,
        "service": "FreeMyFinance Sync",
        "version": APP_VERSION,
        "allow_registration": _settings.allow_registration,
        "uptime_seconds": int(time.time() - STARTED_AT),
        "frpc": _frpc.status_dict(),
    }


_ip_region_cache: dict[str, tuple[float, str]] = {}
_ip_region_lock = threading.Lock()


def _lookup_ip_region(ip: str) -> str:
    clean = (ip or "").strip()
    if not clean or clean in ("unknown", "127.0.0.1", "::1", "testclient") or clean.startswith(
        ("10.", "192.168.", "172.16.", "172.17.", "172.18.", "172.19.", "172.2", "172.30.", "172.31.")
    ):
        return "内网/本机" if clean else ""
    now = time.time()
    with _ip_region_lock:
        cached = _ip_region_cache.get(clean)
        if cached and now - cached[0] < 86400:
            return cached[1]
    region = ""
    try:
        url = f"http://ip-api.com/json/{urllib.parse.quote(clean)}?lang=zh-CN&fields=status,country,regionName,city"
        with urllib.request.urlopen(url, timeout=3) as resp:
            data = json.loads(resp.read().decode("utf-8"))
        if data.get("status") == "success":
            parts = []
            for k in ("country", "regionName", "city"):
                v = str(data.get(k) or "").strip()
                if v and v not in parts:
                    parts.append(v)
            region = " ".join(parts)
    except Exception:
        region = ""
    with _ip_region_lock:
        if len(_ip_region_cache) > 2000:
            _ip_region_cache.clear()
        # Cache empty lookup results for 10 minutes to avoid hammering upstream.
        cache_ts = now if region else now - 86400 + 600
        _ip_region_cache[clean] = (cache_ts, region)
    return region


def _record_user_client_meta_async(
    user_id: int,
    client_ip: str,
    app_version: str = "",
) -> None:
    clean_ip = (client_ip or "").strip()
    clean_ver = (app_version or "").strip().lstrip("vV")[:32]

    def _work() -> None:
        region = _lookup_ip_region(clean_ip) if clean_ip else ""
        try:
            with get_db() as db:
                if clean_ip and clean_ver:
                    db.execute(
                        "UPDATE users SET last_login_ip = ?, last_login_region = ?, last_app_version = ? WHERE id = ?",
                        (clean_ip, region, clean_ver, user_id),
                    )
                elif clean_ip:
                    db.execute(
                        "UPDATE users SET last_login_ip = ?, last_login_region = ? WHERE id = ?",
                        (clean_ip, region, user_id),
                    )
                elif clean_ver:
                    db.execute(
                        "UPDATE users SET last_app_version = ? WHERE id = ?",
                        (clean_ver, user_id),
                    )
        except Exception:
            pass

    threading.Thread(target=_work, daemon=True).start()


@app.get("/api/v1/app/update")
def get_public_app_update(
    request: Request,
    authorization: str | None = Header(default=None),
    x_app_version: str | None = Header(default=None),
) -> dict[str, Any]:
    """Compact JSON direct-check endpoint; serves beta update to logged-in beta testers when enabled."""
    stable = _get_app_update_dict()
    user = _try_get_optional_user(authorization)
    if user is not None:
        _record_user_client_meta_async(
            int(user["id"]),
            _extract_client_ip(request),
            x_app_version or "",
        )
    if user is not None and int(user["is_beta_tester"] or 0) != 0:
        beta = _get_beta_update_dict()
        if beta["enabled"] and beta["version"]:
            beta_ver = _parse_semver_tuple(beta["version"])
            stable_ver = _parse_semver_tuple(stable["version"])
            if beta_ver is not None and (stable_ver is None or beta_ver >= stable_ver):
                return {
                    "version": beta["version"],
                    "download_url": beta["download_url"],
                    "notes": beta["notes"],
                    "force_update": beta["force_update"],
                    "channel": "beta",
                    "updated_at": beta["updated_at"],
                }
    return stable


# --- Server-pushed Daily Exchange Rates (Base: CNY) ---

_RATES_CURRENCIES = ("HKD", "USD", "EUR", "GBP")
_rates_lock = threading.Lock()


def _rate_to_micros(raw: Any) -> int:
    val = float(raw)
    if val <= 0:
        raise ValueError("汇率必须大于 0")
    micros = int(round(val * 1_000_000))
    if micros <= 0 or micros > 1_000_000_000:
        raise ValueError("汇率超出有效范围")
    return micros


def get_exchange_rates_dict(*, include_admin: bool = False) -> dict[str, Any]:
    with get_db() as db:
        row = db.execute("SELECT * FROM exchange_rates_config WHERE id = 1").fetchone()
    if not row:
        base: dict[str, Any] = {
            "ok": False,
            "base": "CNY",
            "rates": {},
            "provider_time": "",
            "source": "server",
            "updated_at": 0,
        }
        if include_admin:
            base["auto_daily_enabled"] = True
            base["last_auto_day"] = ""
        return base
    rates: dict[str, int] = {}
    for code, col in (
        ("HKD", "hkd_micros"),
        ("USD", "usd_micros"),
        ("EUR", "eur_micros"),
        ("GBP", "gbp_micros"),
    ):
        v = int(row[col] or 0)
        if v > 0:
            rates[code] = v
    result: dict[str, Any] = {
        "ok": len(rates) > 0,
        "base": "CNY",
        "rates": rates,
        "provider_time": str(row["provider_time"] or ""),
        "source": str(row["source"] or "server"),
        "updated_at": int(row["updated_at"] or 0),
    }
    if include_admin:
        result["auto_daily_enabled"] = bool(row["auto_daily_enabled"])
        result["last_auto_day"] = str(row["last_auto_day"] or "")
    return result


def save_exchange_rates(
    rates: dict[str, int],
    *,
    provider_time: str = "",
    source: str = "manual",
    auto_daily_enabled: bool | None = None,
    last_auto_day: str | None = None,
) -> dict[str, Any]:
    current = get_exchange_rates_dict(include_admin=True)
    now = int(time.time())
    if not provider_time:
        provider_time = dt.datetime.now(_CST_TZ).strftime("%Y-%m-%d %H:%M:%S")
    hkd = int(rates.get("HKD", current["rates"].get("HKD", 0)) or 0)
    usd = int(rates.get("USD", current["rates"].get("USD", 0)) or 0)
    eur = int(rates.get("EUR", current["rates"].get("EUR", 0)) or 0)
    gbp = int(rates.get("GBP", current["rates"].get("GBP", 0)) or 0)
    auto_flag = (
        1
        if (current["auto_daily_enabled"] if auto_daily_enabled is None else auto_daily_enabled)
        else 0
    )
    auto_day = current["last_auto_day"] if last_auto_day is None else last_auto_day
    with get_db() as db:
        db.execute(
            """
            INSERT INTO exchange_rates_config (
                id, hkd_micros, usd_micros, eur_micros, gbp_micros,
                provider_time, source, auto_daily_enabled, last_auto_day, updated_at
            )
            VALUES (1, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                hkd_micros = excluded.hkd_micros,
                usd_micros = excluded.usd_micros,
                eur_micros = excluded.eur_micros,
                gbp_micros = excluded.gbp_micros,
                provider_time = excluded.provider_time,
                source = excluded.source,
                auto_daily_enabled = excluded.auto_daily_enabled,
                last_auto_day = excluded.last_auto_day,
                updated_at = excluded.updated_at
            """,
            (hkd, usd, eur, gbp, provider_time, source, auto_flag, auto_day, now),
        )
    return get_exchange_rates_dict(include_admin=True)


def set_exchange_rates_auto_daily(enabled: bool) -> dict[str, Any]:
    current = get_exchange_rates_dict(include_admin=True)
    return save_exchange_rates(
        current["rates"],
        provider_time=current["provider_time"],
        source=current["source"],
        auto_daily_enabled=enabled,
    )


def refresh_exchange_rates_from_upstream() -> dict[str, Any]:
    """Fetch free daily CNY-based rates from Frankfurter (ECB reference rates, no API key required)."""
    url = "https://api.frankfurter.dev/v1/latest?base=CNY&symbols=HKD,USD,EUR,GBP"
    req = urllib.request.Request(
        url,
        headers={"User-Agent": f"FreeMyFinance-Sync/{APP_VERSION}"},
    )
    with urllib.request.urlopen(req, timeout=20, context=_build_webdav_ssl_context()) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    if not isinstance(data, dict) or data.get("base") != "CNY":
        raise RuntimeError("Frankfurter 汇率服务返回异常结果")
    raw_rates = data.get("rates")
    if not isinstance(raw_rates, dict):
        raise RuntimeError("Frankfurter 汇率数据格式无效")
    parsed: dict[str, int] = {}
    for code in _RATES_CURRENCIES:
        inv = raw_rates.get(code)
        if inv is None or float(inv) <= 0:
            raise RuntimeError(f"Frankfurter 缺少 {code} 汇率")
        # Frankfurter gives 1 CNY = inv <code> -> 1 <code> = (1 / inv) CNY
        parsed[code] = _rate_to_micros(1.0 / float(inv))
    now_cst = dt.datetime.now(_CST_TZ)
    rate_date = str(data.get("date") or now_cst.strftime("%Y-%m-%d")).strip()
    provider_time = f"{rate_date} {now_cst.strftime('%H:%M:%S')}"
    today_cst = now_cst.strftime("%Y-%m-%d")
    saved = save_exchange_rates(
        parsed,
        provider_time=provider_time,
        source="frankfurter",
        last_auto_day=today_cst,
    )
    logger.info("Daily exchange rates refreshed from Frankfurter (%s): %s", rate_date, parsed)
    return saved


_RATES_AUTO_INTERVAL_SECONDS = 6 * 3600


def _rates_due_for_refresh(current: dict[str, Any]) -> bool:
    if not current.get("auto_daily_enabled"):
        return False
    if not current.get("ok"):
        return True
    last_updated = int(current.get("updated_at") or 0)
    return (time.time() - last_updated) >= _RATES_AUTO_INTERVAL_SECONDS


def _maybe_daily_rates_refresh() -> None:
    if not _rates_lock.acquire(blocking=False):
        return
    try:
        current = get_exchange_rates_dict(include_admin=True)
        if not _rates_due_for_refresh(current):
            return
        refresh_exchange_rates_from_upstream()
    except Exception:
        logger.warning("Daily exchange rates auto-refresh failed", exc_info=True)
    finally:
        _rates_lock.release()


@app.get("/api/v1/rates")
def get_public_rates(background_tasks: BackgroundTasks, response: Response) -> dict[str, Any]:
    """Compact JSON (~160 bytes) exchange rates persisted in SQLite, auto-refreshed every 6 hours."""
    response.headers["Cache-Control"] = "public, max-age=300"
    current = get_exchange_rates_dict(include_admin=True)
    if _rates_due_for_refresh(current):
        background_tasks.add_task(_maybe_daily_rates_refresh)
    return get_exchange_rates_dict(include_admin=False)


# --- Server-pushed Custom Card Artworks ---

def list_custom_card_artworks() -> list[dict[str, Any]]:
    with get_db() as db:
        rows = db.execute(
            "SELECT * FROM custom_card_artworks ORDER BY created_at DESC, id DESC"
        ).fetchall()
    return [
        {
            "id": str(r["id"]),
            "brand": str(r["brand"] or "UnionPay"),
            "country": str(r["country"] or "CN"),
            "issuer": str(r["issuer"] or ""),
            "type": str(r["type"] or "Debit"),
            "level": str(r["level"] or "Standard"),
            "name": str(r["name"] or ""),
            "imageUrl": str(r["image_url"] or ""),
            "previewUrl": str(r["preview_url"] or r["image_url"] or ""),
            "createdAt": int(r["created_at"] or 0),
        }
        for r in rows
    ]


def add_custom_card_artwork(
    *,
    issuer: str,
    name: str,
    image_url: str,
    brand: str = "UnionPay",
    country: str = "CN",
    card_type: str = "Debit",
    level: str = "Standard",
    preview_url: str = "",
) -> dict[str, Any]:
    clean_issuer = issuer.strip()
    clean_name = name.strip()
    clean_url = image_url.strip()
    clean_preview = preview_url.strip() or clean_url
    if not clean_issuer or not clean_name:
        raise ValueError("请填写银行/发行方与卡面名称")
    if not clean_url.startswith("https://"):
        raise ValueError("卡面图片 URL 必须以 https:// 开头")
    card_id = f"srv-{hashlib.sha1(clean_url.encode('utf-8')).hexdigest()[:12]}"
    now = int(time.time())
    with get_db() as db:
        db.execute(
            """
            INSERT INTO custom_card_artworks (
                id, brand, country, issuer, type, level, name, image_url, preview_url, created_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                brand = excluded.brand,
                country = excluded.country,
                issuer = excluded.issuer,
                type = excluded.type,
                level = excluded.level,
                name = excluded.name,
                image_url = excluded.image_url,
                preview_url = excluded.preview_url,
                created_at = excluded.created_at
            """,
            (
                card_id,
                brand.strip() or "UnionPay",
                (country.strip() or "CN").upper(),
                clean_issuer,
                card_type.strip() or "Debit",
                level.strip() or "Standard",
                clean_name,
                clean_url,
                clean_preview,
                now,
            ),
        )
    return {
        "id": card_id,
        "brand": brand.strip() or "UnionPay",
        "country": (country.strip() or "CN").upper(),
        "issuer": clean_issuer,
        "type": card_type.strip() or "Debit",
        "level": level.strip() or "Standard",
        "name": clean_name,
        "imageUrl": clean_url,
        "previewUrl": clean_preview,
        "createdAt": now,
    }


_BASE_CARDS_PATH = Path(__file__).resolve().parent / "card_catalog.json"
_base_cards_cache: tuple[float, list[dict[str, Any]]] | None = None


def _load_base_card_catalog() -> list[dict[str, Any]]:
    global _base_cards_cache
    if not _BASE_CARDS_PATH.exists():
        return []
    try:
        mtime = _BASE_CARDS_PATH.stat().st_mtime
        if _base_cards_cache is not None and _base_cards_cache[0] == mtime:
            return _base_cards_cache[1]
        data = json.loads(_BASE_CARDS_PATH.read_text(encoding="utf-8"))
        cards = data.get("cards", []) if isinstance(data, dict) else []
        cleaned = [c for c in cards if isinstance(c, dict) and c.get("imageUrl")]
        _base_cards_cache = (mtime, cleaned)
        return cleaned
    except Exception:
        logger.warning("Failed to load server card_catalog.json", exc_info=True)
        return []


def delete_custom_card_artwork(card_id: str) -> None:
    with get_db() as db:
        db.execute("DELETE FROM custom_card_artworks WHERE id = ?", (card_id.strip(),))


@app.get("/api/v1/cards")
def get_public_custom_cards(response: Response) -> dict[str, Any]:
    """Return full card catalog (custom SQLite cards + server/card_catalog.json baseline)."""
    response.headers["Cache-Control"] = "public, max-age=300"
    custom = list_custom_card_artworks()
    base = _load_base_card_catalog()
    seen_ids: set[str] = set()
    seen_urls: set[str] = set()
    merged: list[dict[str, Any]] = []
    for c in [*custom, *base]:
        cid = str(c.get("id") or "")
        url = str(c.get("imageUrl") or "")
        if not cid or not url:
            continue
        if cid in seen_ids or url in seen_urls:
            continue
        seen_ids.add(cid)
        seen_urls.add(url)
        merged.append(c)
    return {"ok": True, "cards": merged}


# --- Shared AI Quota & Proxy Endpoints (Logged-in Users Only) ---

_CST_TZ = dt.timezone(dt.timedelta(hours=8))
_ai_quota_lock = threading.Lock()


def _current_ai_month() -> str:
    return dt.datetime.now(_CST_TZ).strftime("%Y-%m")


def _get_shared_ai_config(*, include_key: bool = False) -> dict[str, Any]:
    with get_db() as db:
        row = db.execute("SELECT * FROM shared_ai_config WHERE id = 1").fetchone()
    if not row:
        cfg: dict[str, Any] = {
            "enabled": False,
            "configured": False,
            "base_url": "https://api.deepseek.com",
            "model": "deepseek-flash",
            "default_monthly_limit": 10,
            "updated_at": 0,
        }
        if include_key:
            cfg["api_key"] = ""
        return cfg
    enc = row["encrypted_api_key"]
    key_plain = ""
    configured = False
    if enc:
        try:
            key_plain = _decrypt_blob(bytes(enc))
            configured = bool(key_plain.strip())
        except Exception:
            configured = False
    cfg = {
        "enabled": bool(row["enabled"]),
        "configured": configured,
        "base_url": str(row["base_url"] or "https://api.deepseek.com").strip().rstrip("/"),
        "model": str(row["model"] or "deepseek-flash").strip(),
        "default_monthly_limit": max(0, int(row["default_monthly_limit"] if row["default_monthly_limit"] is not None else 10)),
        "updated_at": int(row["updated_at"] or 0),
    }
    if include_key:
        cfg["api_key"] = key_plain.strip()
    return cfg


IOS_DEFAULT_AI_MONTHLY_LIMIT = max(
    0,
    int(os.environ.get("FMF_IOS_AI_MONTHLY_LIMIT", "350") or "350"),
)


def _is_ios_client(x_client_platform: str | None) -> bool:
    val = (x_client_platform or "").strip().lower()
    return val in ("ios", "iphone", "ipad", "ipados")


def _resolve_ai_monthly_limit(
    user_override_limit: int | None,
    default_monthly_limit: int,
    *,
    is_ios: bool = False,
) -> int:
    if user_override_limit is not None:
        return max(0, int(user_override_limit))
    if is_ios:
        return max(int(default_monthly_limit), IOS_DEFAULT_AI_MONTHLY_LIMIT)
    return int(default_monthly_limit)


def _get_user_ai_quota(
    user_id: int,
    user_override_limit: int | None,
    *,
    is_ios: bool = False,
) -> dict[str, Any]:
    cfg = _get_shared_ai_config(include_key=False)
    month = _current_ai_month()
    with get_db() as db:
        u_row = db.execute(
            "SELECT used_count, total_tokens FROM ai_usage_monthly WHERE user_id = ? AND month = ?",
            (user_id, month),
        ).fetchone()
    used = int(u_row["used_count"]) if u_row else 0
    total_tokens = int(u_row["total_tokens"]) if u_row else 0
    limit = _resolve_ai_monthly_limit(
        user_override_limit,
        int(cfg["default_monthly_limit"]),
        is_ios=is_ios,
    )
    remaining = max(0, limit - used)
    return {
        "enabled": bool(cfg["enabled"]),
        "configured": bool(cfg["configured"]),
        "model": cfg["model"],
        "month": month,
        "used": used,
        "limit": limit,
        "remaining": remaining,
        "total_tokens": total_tokens,
        "is_custom_limit": user_override_limit is not None,
    }


def _forward_shared_ai_request(
    *,
    base_url: str,
    api_key: str,
    payload: dict[str, Any],
) -> tuple[int, dict[str, Any]]:
    endpoint = f"{base_url.rstrip('/')}/chat/completions"
    req = urllib.request.Request(
        endpoint,
        data=json.dumps(payload, ensure_ascii=False).encode("utf-8"),
        method="POST",
        headers={
            "Authorization": f"Bearer {api_key}",
            "Content-Type": "application/json",
        },
    )
    with urllib.request.urlopen(req, timeout=45) as resp:
        raw = resp.read().decode("utf-8", errors="replace")
        return resp.status, json.loads(raw)


@app.get("/api/v1/ai/quota")
def get_my_ai_quota(
    user: sqlite3.Row = Depends(get_current_user),
    x_client_platform: str | None = Header(default=None),
) -> dict[str, Any]:
    override = (
        int(user["ai_monthly_limit"])
        if "ai_monthly_limit" in user.keys() and user["ai_monthly_limit"] is not None
        else None
    )
    return _get_user_ai_quota(
        int(user["id"]),
        override,
        is_ios=_is_ios_client(x_client_platform),
    )


@app.post("/api/v1/ai/chat")
def shared_ai_chat(
    req: SharedAiChatRequest,
    user: sqlite3.Row = Depends(get_current_user),
    x_client_platform: str | None = Header(default=None),
) -> dict[str, Any]:
    uid = int(user["id"])
    override = (
        int(user["ai_monthly_limit"])
        if "ai_monthly_limit" in user.keys() and user["ai_monthly_limit"] is not None
        else None
    )
    cfg = _get_shared_ai_config(include_key=True)
    if not cfg["enabled"] or not cfg["configured"]:
        raise HTTPException(
            status_code=503,
            detail="管理员暂未启用共享 AI 服务，请填入自己的 DeepSeek API Key 使用",
        )
    month = _current_ai_month()
    limit = _resolve_ai_monthly_limit(
        override,
        int(cfg["default_monthly_limit"]),
        is_ios=_is_ios_client(x_client_platform),
    )
    with _ai_quota_lock:
        with get_db() as db:
            row = db.execute(
                "SELECT used_count FROM ai_usage_monthly WHERE user_id = ? AND month = ?",
                (uid, month),
            ).fetchone()
            used = int(row["used_count"]) if row else 0
        if used >= limit:
            raise HTTPException(
                status_code=429,
                detail=f"本月共享 AI 免费额度已用完（{used}/{limit} 次），可填写自己的 API Key 或联系管理员调整",
            )

    upstream_payload: dict[str, Any] = {
        "model": cfg["model"],
        "messages": req.messages,
        "stream": False,
        "max_tokens": min(req.max_tokens, 2048),
    }
    if req.temperature is not None:
        upstream_payload["temperature"] = req.temperature
    if req.thinking is not None:
        upstream_payload["thinking"] = req.thinking

    try:
        status, body = _forward_shared_ai_request(
            base_url=cfg["base_url"],
            api_key=cfg["api_key"],
            payload=upstream_payload,
        )
    except urllib.error.HTTPError as exc:
        logger.warning("Shared AI upstream HTTP error %s for user=%s", exc.code, uid)
        raise HTTPException(
            status_code=502 if exc.code >= 500 else exc.code,
            detail=f"共享 AI 上游调用失败（HTTP {exc.code}），本次不扣减额度",
        ) from exc
    except Exception as exc:
        logger.exception("Shared AI request failed for user=%s", uid)
        raise HTTPException(status_code=502, detail="连接共享 AI 服务失败，本次不扣减额度") from exc

    if status < 200 or status >= 300:
        raise HTTPException(status_code=502, detail="共享 AI 上游返回异常，本次不扣减额度")

    usage = body.get("usage") if isinstance(body, dict) else None
    prompt_tokens = int(usage.get("prompt_tokens", 0)) if isinstance(usage, dict) else 0
    completion_tokens = int(usage.get("completion_tokens", 0)) if isinstance(usage, dict) else 0
    tokens = int(usage.get("total_tokens", 0)) if isinstance(usage, dict) else 0
    if tokens == 0 and (prompt_tokens > 0 or completion_tokens > 0):
        tokens = prompt_tokens + completion_tokens
    now = int(time.time())
    with _ai_quota_lock:
        with get_db() as db:
            db.execute(
                """
                INSERT INTO ai_usage_monthly (user_id, month, used_count, total_tokens, updated_at)
                VALUES (?, ?, 1, ?, ?)
                ON CONFLICT(user_id, month) DO UPDATE SET
                    used_count = used_count + 1,
                    total_tokens = total_tokens + excluded.total_tokens,
                    updated_at = excluded.updated_at
                """,
                (uid, month, max(0, tokens), now),
            )
            db.execute(
                """
                INSERT INTO ai_call_logs (
                    user_id, email, month, model, prompt_tokens, completion_tokens, total_tokens, created_at
                )
                VALUES (?, ?, ?, ?, ?, ?, ?, ?)
                """,
                (
                    uid,
                    str(user["email"] or ""),
                    month,
                    str(cfg["model"] or ""),
                    max(0, prompt_tokens),
                    max(0, completion_tokens),
                    max(0, tokens),
                    now,
                ),
            )
            db.execute(
                """
                DELETE FROM ai_call_logs
                WHERE id NOT IN (
                    SELECT id FROM ai_call_logs ORDER BY id DESC LIMIT 500
                )
                """
            )
            after_row = db.execute(
                "SELECT used_count FROM ai_usage_monthly WHERE user_id = ? AND month = ?",
                (uid, month),
            ).fetchone()
            new_used = int(after_row["used_count"]) if after_row else used + 1

    body["_quota"] = {
        "month": month,
        "used": new_used,
        "limit": limit,
        "remaining": max(0, limit - new_used),
    }
    logger.info("Shared AI call user=%s month=%s used=%s/%s tokens=%s", uid, month, new_used, limit, tokens)
    return body


# --- Client Auth & Account Lifecycle ---


@app.post("/api/v1/auth/send-code")
def send_code(req: SendCodeRequest, request: Request) -> dict[str, Any]:
    if req.purpose == "register" and not _settings.allow_registration:
        raise HTTPException(status_code=403, detail="当前节点已暂停新用户注册，请联系管理员")
    email = _normalize_email(req.email)
    client_ip = _extract_client_ip(request)
    _check_ip_rate_limit(client_ip)
    now = int(time.time())

    with get_db() as db:
        db.execute("DELETE FROM email_codes WHERE expires_at < ?", (now - 60,))
        existing_user = db.execute("SELECT id FROM users WHERE email = ?", (email,)).fetchone()
        if req.purpose == "register" and existing_user:
            raise HTTPException(status_code=409, detail="该邮箱已注册，请直接登录")
        if req.purpose == "reset" and not existing_user:
            raise HTTPException(status_code=404, detail="该邮箱尚未注册")

        prev = db.execute(
            "SELECT sent_at FROM email_codes WHERE email = ? AND purpose = ?",
            (email, req.purpose),
        ).fetchone()
        if prev and now - int(prev["sent_at"]) < CODE_COOLDOWN_SECONDS:
            wait_s = CODE_COOLDOWN_SECONDS - (now - int(prev["sent_at"]))
            raise HTTPException(status_code=429, detail=f"发送太频繁，请 {wait_s} 秒后再试")

        code = f"{secrets.randbelow(1_000_000):06d}"
        code_hash = _hash_otp(email, req.purpose, code)
        db.execute(
            """
            INSERT INTO email_codes(email, purpose, code_hash, attempts, sent_at, expires_at)
            VALUES (?, ?, ?, 0, ?, ?)
            ON CONFLICT(email, purpose) DO UPDATE SET
                code_hash = excluded.code_hash,
                attempts = 0,
                sent_at = excluded.sent_at,
                expires_at = excluded.expires_at
            """,
            (email, req.purpose, code_hash, now, now + CODE_TTL_SECONDS),
        )

    _send_smtp_email(email, code, req.purpose)
    resp: dict[str, Any] = {"ok": True, "expires_in": CODE_TTL_SECONDS}
    if _settings.dev_mode and not _settings.smtp_host:
        resp["dev_code"] = code
    return resp


@app.post("/api/v1/auth/register")
def register(
    req: RegisterRequest,
    request: Request,
    x_app_version: str | None = Header(default=None),
) -> dict[str, Any]:
    if not _settings.allow_registration:
        raise HTTPException(status_code=403, detail="当前节点已暂停新用户注册，请联系管理员")
    email = _normalize_email(req.email)
    nickname = req.nickname.strip() or email.split("@")[0]
    avatar = _validate_avatar_value(req.avatar)
    now = int(time.time())
    pw_hash, pw_salt = _hash_password(req.password)

    with get_db() as db:
        if db.execute("SELECT id FROM users WHERE email = ?", (email,)).fetchone():
            raise HTTPException(status_code=409, detail="该邮箱已注册，请直接登录")
        _consume_email_code(db, email, "register", req.code)
        cur = db.execute(
            """
            INSERT INTO users(
                email, password_hash, password_salt, nickname, avatar, token_version,
                is_disabled, last_login_at, created_at
            )
            VALUES (?, ?, ?, ?, ?, 1, 0, ?, ?)
            """,
            (email, pw_hash, pw_salt, nickname, avatar, now, now),
        )
        user_id = int(cur.lastrowid)
        row = db.execute("SELECT * FROM users WHERE id = ?", (user_id,)).fetchone()

    logger.info("Registered new user id=%s email=%s", user_id, email)
    _record_user_client_meta_async(user_id, _extract_client_ip(request), x_app_version or "")
    token = _issue_token(user_id, email, 1)
    return {"token": token, "user": _user_dict(row)}


@app.post("/api/v1/auth/login")
def login(
    req: LoginRequest,
    request: Request,
    x_app_version: str | None = Header(default=None),
) -> dict[str, Any]:
    email = _normalize_email(req.email)
    client_ip = _extract_client_ip(request)
    email_bucket = f"acct:{email}"
    enforce_ip_bucket = client_ip not in _settings.trusted_proxies
    ip_bucket = f"ip:{client_ip}"
    _check_login_allowed(email_bucket)
    if enforce_ip_bucket:
        _check_login_allowed(ip_bucket)

    with get_db() as db:
        row = db.execute("SELECT * FROM users WHERE email = ?", (email,)).fetchone()
    if not row or not _verify_password(req.password, row["password_hash"], row["password_salt"]):
        _record_login_failure(email_bucket)
        if enforce_ip_bucket:
            _record_login_failure(ip_bucket)
        raise HTTPException(status_code=401, detail="邮箱或密码错误")
    if int(row["is_disabled"] or 0) != 0:
        raise HTTPException(status_code=403, detail="该账号已被管理员冻结")

    _clear_login_failures(email_bucket, ip_bucket)
    now = int(time.time())
    with get_db() as db:
        db.execute("UPDATE users SET last_login_at = ?, last_login_ip = ? WHERE id = ?", (now, client_ip, int(row["id"])))
    _record_user_client_meta_async(int(row["id"]), client_ip, x_app_version or "")

    token = _issue_token(int(row["id"]), row["email"], int(row["token_version"]))
    return {"token": token, "user": _user_dict(row)}


@app.post("/api/v1/auth/reset-password")
def reset_password(
    req: ResetPasswordRequest,
    request: Request,
    x_app_version: str | None = Header(default=None),
) -> dict[str, Any]:
    email = _normalize_email(req.email)
    pw_hash, pw_salt = _hash_password(req.new_password)
    with get_db() as db:
        row = db.execute("SELECT * FROM users WHERE email = ?", (email,)).fetchone()
        if not row:
            raise HTTPException(status_code=404, detail="该邮箱尚未注册")
        if int(row["is_disabled"] or 0) != 0:
            raise HTTPException(status_code=403, detail="该账号已被管理员冻结")
        _consume_email_code(db, email, "reset", req.code)
        next_tv = int(row["token_version"]) + 1
        db.execute(
            "UPDATE users SET password_hash = ?, password_salt = ?, token_version = ? WHERE id = ?",
            (pw_hash, pw_salt, next_tv, int(row["id"])),
        )
        updated = db.execute("SELECT * FROM users WHERE id = ?", (int(row["id"]),)).fetchone()

    _clear_login_failures(f"acct:{email}")
    _record_user_client_meta_async(int(updated["id"]), _extract_client_ip(request), x_app_version or "")
    logger.info("Password reset via OTP for user id=%s email=%s", updated["id"], email)
    token = _issue_token(int(updated["id"]), updated["email"], next_tv)
    return {"token": token, "user": _user_dict(updated)}


@app.post("/api/v1/auth/change-password")
def change_password(
    req: ChangePasswordRequest,
    user: sqlite3.Row = Depends(get_current_user),
) -> dict[str, Any]:
    if not _verify_password(req.old_password, user["password_hash"], user["password_salt"]):
        raise HTTPException(status_code=400, detail="原密码不正确")
    pw_hash, pw_salt = _hash_password(req.new_password)
    next_tv = int(user["token_version"]) + 1
    uid = int(user["id"])
    with get_db() as db:
        db.execute(
            "UPDATE users SET password_hash = ?, password_salt = ?, token_version = ? WHERE id = ?",
            (pw_hash, pw_salt, next_tv, uid),
        )
        updated = db.execute("SELECT * FROM users WHERE id = ?", (uid,)).fetchone()
    token = _issue_token(uid, updated["email"], next_tv)
    return {"token": token, "user": _user_dict(updated)}


@app.get("/api/v1/auth/me")
def get_me(user: sqlite3.Row = Depends(get_current_user)) -> dict[str, Any]:
    return {"user": _user_dict(user)}


@app.patch("/api/v1/auth/profile")
def update_profile(
    req: ProfileUpdateRequest,
    user: sqlite3.Row = Depends(get_current_user),
) -> dict[str, Any]:
    uid = int(user["id"])
    next_nickname = (user["nickname"] or "").strip()
    next_avatar = user["avatar"] if "avatar" in user.keys() and user["avatar"] else ""

    if req.nickname is not None:
        trimmed = req.nickname.strip()
        if not trimmed:
            raise HTTPException(status_code=400, detail="昵称不能为空")
        next_nickname = trimmed
    if req.avatar is not None:
        next_avatar = _validate_avatar_value(req.avatar)

    with get_db() as db:
        db.execute(
            "UPDATE users SET nickname = ?, avatar = ? WHERE id = ?",
            (next_nickname, next_avatar, uid),
        )
        updated = db.execute("SELECT * FROM users WHERE id = ?", (uid,)).fetchone()
    return {"user": _user_dict(updated)}


@app.delete("/api/v1/auth/account")
def delete_own_account(
    req: DeleteAccountRequest,
    user: sqlite3.Row = Depends(get_current_user),
) -> dict[str, Any]:
    if not _verify_password(req.password, user["password_hash"], user["password_salt"]):
        raise HTTPException(status_code=400, detail="密码验证失败，无法注销账号")
    uid = int(user["id"])
    email = user["email"]
    with get_db() as db:
        db.execute("DELETE FROM users WHERE id = ?", (uid,))
        db.execute("DELETE FROM email_codes WHERE email = ?", (email,))
    logger.info("User self-deleted account id=%s email=%s", uid, email)
    return {"ok": True}


# --- Ledger Sync Endpoints ---


@app.get("/api/v1/sync/meta")
def sync_meta(user: sqlite3.Row = Depends(get_current_user)) -> dict[str, Any]:
    uid = int(user["id"])
    with get_db() as db:
        rows = db.execute(
            """
            SELECT revision, account_count, entry_count, bookkeeping_days, device_name, created_at
            FROM ledger_snapshots
            WHERE user_id = ?
            ORDER BY revision DESC
            LIMIT ?
            """,
            (uid, MAX_HISTORY_PER_USER),
        ).fetchall()
    if not rows:
        return {
            "has_data": False,
            "latest_revision": 0,
            "updated_at": None,
            "account_count": 0,
            "entry_count": 0,
            "bookkeeping_days": 0,
            "device_name": "",
            "user": _user_dict(user),
            "snapshots": [],
        }
    latest = rows[0]
    return {
        "has_data": True,
        "latest_revision": int(latest["revision"]),
        "updated_at": int(latest["created_at"]),
        "account_count": int(latest["account_count"]),
        "entry_count": int(latest["entry_count"]),
        "bookkeeping_days": int(latest["bookkeeping_days"] or 0),
        "device_name": latest["device_name"],
        "user": _user_dict(user),
        "snapshots": [
            {
                "revision": int(r["revision"]),
                "account_count": int(r["account_count"]),
                "entry_count": int(r["entry_count"]),
                "bookkeeping_days": int(r["bookkeeping_days"] or 0),
                "device_name": r["device_name"],
                "updated_at": int(r["created_at"]),
            }
            for r in rows
        ],
    }


@app.put("/api/v1/sync/ledger")
def push_ledger(
    req: LedgerPushRequest,
    background_tasks: BackgroundTasks,
    user: sqlite3.Row = Depends(get_current_user),
) -> dict[str, Any]:
    raw_bytes = len(req.payload.encode("utf-8"))
    if raw_bytes == 0 or raw_bytes > MAX_PAYLOAD_BYTES:
        raise HTTPException(status_code=413, detail="账本数据大小超出限制")
    try:
        parsed = json.loads(req.payload)
        if not isinstance(parsed, dict) or parsed.get("format") != "FreeMyFinance":
            raise ValueError("Invalid format")
    except Exception as exc:
        raise HTTPException(status_code=400, detail="上传的账本格式无效") from exc

    # Defense-in-depth privacy guard: strip any accidental CVV / full card secrets before encrypting.
    accounts_list = parsed.get("accounts")
    sanitized_changed = False
    if isinstance(accounts_list, list):
        for acct in accounts_list:
            if isinstance(acct, dict):
                for forbidden in ("cvv", "CVV", "securityCode", "cardNumber", "fullCardNumber"):
                    if forbidden in acct:
                        acct.pop(forbidden, None)
                        sanitized_changed = True
                if acct.get("cardRef"):
                    acct["cardRef"] = ""
                    sanitized_changed = True
    clean_payload = (
        json.dumps(parsed, ensure_ascii=False) if sanitized_changed else req.payload
    )

    enc_payload = _encrypt_blob(clean_payload)
    enc_rules = _encrypt_blob(req.rules_json) if req.rules_json else None
    enc_settings = _encrypt_blob(req.settings_json) if req.settings_json else None
    now = int(time.time())
    uid = int(user["id"])

    with get_db() as db:
        # Acquire write lock before reading MAX(revision) so concurrent pushes serialize cleanly (409 instead of 500).
        db.execute("BEGIN IMMEDIATE")
        cur = db.execute(
            "SELECT COALESCE(MAX(revision), 0) AS max_rev FROM ledger_snapshots WHERE user_id = ?",
            (uid,),
        ).fetchone()
        max_rev = int(cur["max_rev"])
        if req.base_revision is not None and max_rev > 0 and req.base_revision < max_rev:
            return JSONResponse(
                status_code=409,
                content={
                    "detail": f"云端已有更新版本（v{max_rev}），请先同步合并",
                    "code": "revision_conflict",
                    "latest_revision": max_rev,
                },
            )
        next_rev = max_rev + 1
        db.execute(
            """
            INSERT INTO ledger_snapshots(
                user_id, revision, encrypted_payload, encrypted_rules, encrypted_settings,
                account_count, entry_count, bookkeeping_days, device_name, created_at
            )
            VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            (
                uid,
                next_rev,
                enc_payload,
                enc_rules,
                enc_settings,
                req.account_count,
                req.entry_count,
                req.bookkeeping_days,
                req.device_name.strip(),
                now,
            ),
        )
        db.execute("UPDATE users SET last_sync_at = ? WHERE id = ?", (now, uid))
        db.execute(
            """
            DELETE FROM ledger_snapshots
            WHERE user_id = ? AND revision NOT IN (
                SELECT revision FROM ledger_snapshots
                WHERE user_id = ?
                ORDER BY revision DESC
                LIMIT ?
            )
            """,
            (uid, uid, MAX_HISTORY_PER_USER),
        )

    background_tasks.add_task(_backup_encrypted_snapshot_to_webdav, uid, next_rev, enc_payload)
    background_tasks.add_task(_maybe_daily_auto_backup)
    background_tasks.add_task(_maybe_24h_webdav_auto_backup)
    return {
        "ok": True,
        "revision": next_rev,
        "updated_at": now,
        "account_count": req.account_count,
        "entry_count": req.entry_count,
        "bookkeeping_days": req.bookkeeping_days,
    }


@app.get("/api/v1/sync/ledger")
def pull_ledger(
    revision: int | None = Query(default=None, ge=1),
    user: sqlite3.Row = Depends(get_current_user),
) -> dict[str, Any]:
    uid = int(user["id"])
    with get_db() as db:
        if revision is None:
            row = db.execute(
                """
                SELECT * FROM ledger_snapshots
                WHERE user_id = ?
                ORDER BY revision DESC
                LIMIT 1
                """,
                (uid,),
            ).fetchone()
        else:
            row = db.execute(
                "SELECT * FROM ledger_snapshots WHERE user_id = ? AND revision = ?",
                (uid, revision),
            ).fetchone()
    if not row:
        raise HTTPException(status_code=404, detail="云端暂无已保存的账本记录")
    try:
        payload = _decrypt_blob(bytes(row["encrypted_payload"]))
        rules_json = (
            _decrypt_blob(bytes(row["encrypted_rules"])) if row["encrypted_rules"] else ""
        )
        settings_json = (
            _decrypt_blob(bytes(row["encrypted_settings"]))
            if "encrypted_settings" in row.keys() and row["encrypted_settings"]
            else ""
        )
    except Exception as exc:
        logger.exception("Failed to decrypt snapshot user=%s", uid)
        raise HTTPException(status_code=500, detail="云端账本解密失败，请检查服务端密钥") from exc

    return {
        "revision": int(row["revision"]),
        "updated_at": int(row["created_at"]),
        "account_count": int(row["account_count"]),
        "entry_count": int(row["entry_count"]),
        "bookkeeping_days": int(row["bookkeeping_days"] or 0)
        if "bookkeeping_days" in row.keys()
        else 0,
        "device_name": row["device_name"],
        "payload": payload,
        "rules_json": rules_json,
        "settings_json": settings_json,
        "user": _user_dict(user),
    }


@app.delete("/api/v1/sync/snapshots/{revision}")
def delete_snapshot(
    revision: int,
    user: sqlite3.Row = Depends(get_current_user),
) -> dict[str, Any]:
    uid = int(user["id"])
    with get_db() as db:
        cur = db.execute(
            "DELETE FROM ledger_snapshots WHERE user_id = ? AND revision = ?",
            (uid, revision),
        )
    if cur.rowcount == 0:
        raise HTTPException(status_code=404, detail="指定的历史快照不存在")
    return {"ok": True, "deleted_revision": revision}


# --- Admin Management APIs (Metadata Only — Never Decrypts User Ledgers) ---


@app.get("/api/v1/admin/overview", dependencies=[Depends(require_admin)])
def admin_overview() -> dict[str, Any]:
    with get_db() as db:
        user_count = int(db.execute("SELECT COUNT(*) AS c FROM users").fetchone()["c"])
        snap_count = int(db.execute("SELECT COUNT(*) AS c FROM ledger_snapshots").fetchone()["c"])
    backups = sorted(
        (p.name for p in _settings.backup_dir.glob("sync-*.db")),
        reverse=True,
    )
    uptime_s = time.time() - STARTED_AT
    return {
        "version": APP_VERSION,
        "uptime_seconds": int(uptime_s),
        "uptime_human": _format_uptime(uptime_s),
        "user_count": user_count,
        "snapshot_count": snap_count,
        "db_total_bytes": _db_total_bytes(),
        "smtp_configured": bool(_settings.smtp_host),
        "webdav_configured": bool(
            _settings.webdav_url and _settings.webdav_user and _settings.webdav_pass
        ),
        "dev_mode": _settings.dev_mode,
        "allow_registration": _settings.allow_registration,
        "frpc": _frpc.status_dict(),
        "backups": backups,
    }


@app.get("/api/v1/admin/users", dependencies=[Depends(require_admin)])
def admin_list_users() -> dict[str, Any]:
    with get_db() as db:
        rows = db.execute(
            """
            SELECT
                u.id,
                u.email,
                u.nickname,
                u.is_disabled,
                u.created_at,
                u.last_login_at,
                u.last_sync_at,
                COUNT(s.id) AS snapshot_count,
                COALESCE(MAX(s.revision), 0) AS latest_revision,
                COALESCE(
                    SUM(
                        LENGTH(s.encrypted_payload)
                        + COALESCE(LENGTH(s.encrypted_rules), 0)
                        + COALESCE(LENGTH(s.encrypted_settings), 0)
                    ),
                    0
                ) AS encrypted_bytes,
                (
                    SELECT s2.device_name
                    FROM ledger_snapshots s2
                    WHERE s2.user_id = u.id
                    ORDER BY s2.revision DESC
                    LIMIT 1
                ) AS latest_device,
                (
                    SELECT s2.created_at
                    FROM ledger_snapshots s2
                    WHERE s2.user_id = u.id
                    ORDER BY s2.revision DESC
                    LIMIT 1
                ) AS latest_snap_at
            FROM users u
            LEFT JOIN ledger_snapshots s ON s.user_id = u.id
            GROUP BY u.id
            ORDER BY u.id DESC
            """
        ).fetchall()
    return {
        "users": [
            {
                "id": int(r["id"]),
                "email": r["email"],
                "nickname": (r["nickname"] or "").strip() or r["email"].split("@")[0],
                "is_disabled": bool(r["is_disabled"]),
                "created_at": int(r["created_at"]),
                "last_login_at": int(r["last_login_at"]) if r["last_login_at"] else None,
                "latest_sync_at": int(r["latest_snap_at"] or r["last_sync_at"] or 0) or None,
                "snapshot_count": int(r["snapshot_count"]),
                "latest_revision": int(r["latest_revision"]),
                "latest_device": r["latest_device"] or "",
                "encrypted_bytes": int(r["encrypted_bytes"]),
            }
            for r in rows
        ]
    }


@app.patch("/api/v1/admin/users/{user_id}/status", dependencies=[Depends(require_admin)])
def admin_set_user_status(user_id: int, req: AdminUserStatusRequest) -> dict[str, Any]:
    with get_db() as db:
        row = db.execute("SELECT id, email, token_version FROM users WHERE id = ?", (user_id,)).fetchone()
        if not row:
            raise HTTPException(status_code=404, detail="用户不存在")
        next_tv = int(row["token_version"]) + (1 if req.disabled else 0)
        db.execute(
            "UPDATE users SET is_disabled = ?, token_version = ? WHERE id = ?",
            (1 if req.disabled else 0, next_tv, user_id),
        )
    logger.info("Admin updated user id=%s email=%s disabled=%s", user_id, row["email"], req.disabled)
    return {"ok": True, "id": user_id, "is_disabled": req.disabled}


@app.delete("/api/v1/admin/users/{user_id}", dependencies=[Depends(require_admin)])
def admin_delete_user(user_id: int) -> dict[str, Any]:
    with get_db() as db:
        row = db.execute("SELECT email FROM users WHERE id = ?", (user_id,)).fetchone()
        if not row:
            raise HTTPException(status_code=404, detail="用户不存在")
        db.execute("DELETE FROM users WHERE id = ?", (user_id,))
        db.execute("DELETE FROM email_codes WHERE email = ?", (row["email"],))
    logger.info("Admin deleted user id=%s email=%s", user_id, row["email"])
    return {"ok": True}


@app.post("/api/v1/admin/test-email", dependencies=[Depends(require_admin)])
def admin_test_email(req: AdminTestEmailRequest) -> dict[str, Any]:
    to_email = _normalize_email(req.email)
    if not _settings.smtp_host:
        if _settings.dev_mode:
            logger.info("[DEV_MODE] Admin test email simulated to %s", to_email)
            return {"ok": True, "message": f"当前为开发模式（未填 SMTP_HOST），已在日志模拟发送至 {to_email}"}
        raise HTTPException(status_code=400, detail="尚未在 server/.env 配置 SMTP_HOST")

    from_header, envelope_from = _build_from_header()
    msg = EmailMessage()
    msg["Subject"] = "【FreeMyFinance】SMTP 发信连通性测试成功"
    msg["From"] = from_header
    msg["To"] = to_email
    msg.set_content(
        "恭喜！您的 FreeMyFinance Windows Server 云同步后端 SMTP 邮箱配置已连通，验证码发信功能可正常使用。"
    )
    try:
        _deliver_email_message(msg, envelope_from, to_email)
        logger.info("Admin SMTP test succeeded to %s", to_email)
        return {"ok": True, "message": f"测试邮件已成功发送至 {to_email}，请查收收件箱或垃圾箱"}
    except Exception as exc:
        logger.exception("Admin SMTP test failed to %s", to_email)
        raise HTTPException(status_code=502, detail=f"SMTP 发送失败：{exc}") from exc


@app.post("/api/v1/admin/backup", dependencies=[Depends(require_admin)])
def admin_trigger_backup() -> dict[str, Any]:
    dest = perform_sqlite_hot_backup()
    return {
        "ok": True,
        "filename": dest.name,
        "size_bytes": dest.stat().st_size,
    }


@app.get("/api/v1/admin/webdav-backup", dependencies=[Depends(require_admin)])
def admin_get_webdav_backup() -> dict[str, Any]:
    return get_webdav_backup_state()


@app.post("/api/v1/admin/webdav-backup/run", dependencies=[Depends(require_admin)])
def admin_run_webdav_backup() -> dict[str, Any]:
    try:
        return perform_webdav_full_backup()
    except RuntimeError as exc:
        raise HTTPException(status_code=400, detail=str(exc)) from exc
    except Exception as exc:
        logger.exception("Manual WebDAV backup failed")
        raise HTTPException(status_code=502, detail=f"WebDAV 备份失败：{exc}") from exc


@app.post("/api/v1/admin/webdav-backup/auto", dependencies=[Depends(require_admin)])
def admin_toggle_webdav_auto(req: AdminRegistrationToggleRequest) -> dict[str, Any]:
    return set_webdav_auto_sync(req.allow)


@app.post("/api/v1/admin/registration", dependencies=[Depends(require_admin)])
def admin_toggle_registration(req: AdminRegistrationToggleRequest) -> dict[str, Any]:
    _settings.set_allow_registration(req.allow)
    logger.info("Admin toggled allow_registration=%s", req.allow)
    return {"ok": True, "allow_registration": _settings.allow_registration}


@app.get("/api/v1/admin/app-update", dependencies=[Depends(require_admin)])
def admin_get_app_update() -> dict[str, Any]:
    return _get_app_update_dict()


class AdminRatesUpdateRequest(BaseModel):
    HKD: float = Field(gt=0, le=1000)
    USD: float = Field(gt=0, le=1000)
    EUR: float = Field(gt=0, le=1000)
    GBP: float = Field(gt=0, le=1000)


@app.get("/api/v1/admin/rates", dependencies=[Depends(require_admin)])
def admin_get_rates() -> dict[str, Any]:
    return get_exchange_rates_dict(include_admin=True)


@app.put("/api/v1/admin/rates", dependencies=[Depends(require_admin)])
def admin_set_rates(req: AdminRatesUpdateRequest) -> dict[str, Any]:
    rates = {
        "HKD": _rate_to_micros(req.HKD),
        "USD": _rate_to_micros(req.USD),
        "EUR": _rate_to_micros(req.EUR),
        "GBP": _rate_to_micros(req.GBP),
    }
    saved = save_exchange_rates(rates, source="manual")
    logger.info("Admin updated exchange rates manually: %s", rates)
    return saved


@app.post("/api/v1/admin/rates/refresh", dependencies=[Depends(require_admin)])
def admin_refresh_rates() -> dict[str, Any]:
    try:
        return refresh_exchange_rates_from_upstream()
    except Exception as exc:
        logger.exception("Admin exchange rates refresh failed")
        raise HTTPException(status_code=502, detail=f"拉取汇率失败：{exc}") from exc


@app.post("/api/v1/admin/rates/auto", dependencies=[Depends(require_admin)])
def admin_toggle_rates_auto(req: AdminRegistrationToggleRequest) -> dict[str, Any]:
    return set_exchange_rates_auto_daily(req.allow)


@app.put("/api/v1/admin/app-update", dependencies=[Depends(require_admin)])
def admin_set_app_update(req: AdminAppUpdateRequest) -> dict[str, Any]:
    version = req.version.strip().lstrip("vV")
    if not re.match(r"^\d+\.\d+\.\d+$", version):
        raise HTTPException(status_code=400, detail="版本号格式必须为 x.y.z（例如 1.1.1）")
    download_url = req.download_url.strip()
    if download_url:
        if not (download_url.startswith("https://") or download_url.startswith("http://")):
            raise HTTPException(status_code=400, detail="下载地址必须以 https:// 开头（建议放 Cloudreve 网盘）")
        if not download_url.lower().split("?")[0].endswith(".apk"):
            raise HTTPException(status_code=400, detail="下载地址需指向 .apk 直链")
    now = int(time.time())
    with get_db() as db:
        db.execute(
            """
            INSERT INTO app_update_config (id, version, download_url, notes, force_update, updated_at)
            VALUES (1, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                version = excluded.version,
                download_url = excluded.download_url,
                notes = excluded.notes,
                force_update = excluded.force_update,
                updated_at = excluded.updated_at
            """,
            (version, download_url, req.notes.strip(), 1 if req.force_update else 0, now),
        )
    logger.info("Admin published app update v%s -> %s", version, download_url or "(empty)")
    return {"ok": True, "update": _get_app_update_dict()}


@app.get("/api/v1/admin/logs", dependencies=[Depends(require_admin)])
def admin_tail_logs(lines: int = Query(default=100, ge=10, le=500)) -> dict[str, Any]:
    if not _settings.log_file.exists():
        return {"lines": []}
    content = _settings.log_file.read_text(encoding="utf-8", errors="replace").splitlines()
    return {"lines": content[-lines:]}


if __name__ == "__main__":
    import uvicorn
    import ssl_manager

    ssl_files = ssl_manager.active_ssl_files()
    if ssl_files:
        cert_file, key_file = ssl_files
        ssl_cfg = ssl_manager.load_config()
        https_port = int(ssl_cfg.get("https_port") or (_settings.port + 1))
        if https_port == _settings.port:
            https_port = _settings.port + 1

        def _run_https() -> None:
            uvicorn.run(
                "app:app",
                host=_settings.host,
                port=https_port,
                reload=False,
                timeout_keep_alive=65,
                ssl_certfile=cert_file,
                ssl_keyfile=key_file,
            )

        logger.info(
            "Starting FreeMyFinance Sync Server v%s dual-stack: HTTP http://%s:%d + HTTPS https://%s:%d",
            APP_VERSION,
            _settings.host,
            _settings.port,
            _settings.host,
            https_port,
        )
        threading.Thread(target=_run_https, name="https-uvicorn", daemon=True).start()
        uvicorn.run(
            "app:app",
            host=_settings.host,
            port=_settings.port,
            reload=False,
            timeout_keep_alive=65,
        )
    else:
        logger.info(
            "Starting FreeMyFinance Sync Server v%s on http://%s:%d",
            APP_VERSION,
            _settings.host,
            _settings.port,
        )
        uvicorn.run(
            "app:app",
            host=_settings.host,
            port=_settings.port,
            reload=False,
            timeout_keep_alive=65,
        )
