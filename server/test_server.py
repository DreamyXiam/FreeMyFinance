import contextlib
import json
import logging
import os
import sqlite3
import tempfile
import unittest
from pathlib import Path

os.environ["FMF_DEV_MODE"] = "1"
os.environ["FMF_DISABLE_FRPC"] = "1"
os.environ["SMTP_HOST"] = ""
os.environ["FMF_ADMIN_PASSWORD"] = "TestAdminSecret2026!"
_tmp_dir = tempfile.TemporaryDirectory()
os.environ["FMF_DB_PATH"] = str(Path(_tmp_dir.name) / "test_sync.db")

from fastapi.testclient import TestClient  # noqa: E402
import app as sync_app  # noqa: E402


class SyncServerTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        sync_app.reload_settings_for_tests()
        cls.client = TestClient(sync_app.app)
        cls.admin_headers = {"X-Admin-Token": "TestAdminSecret2026!"}

    @classmethod
    def tearDownClass(cls) -> None:
        for h in list(sync_app.logger.handlers):
            if isinstance(h, logging.FileHandler):
                sync_app.logger.removeHandler(h)
                h.close()
        _tmp_dir.cleanup()

    def test_01_web_pages_and_health(self) -> None:
        r_home = self.client.get("/")
        self.assertEqual(r_home.status_code, 200)
        self.assertTrue(r_home.json()["ok"])
        self.assertIn("application/json", r_home.headers.get("content-type", ""))

        # Web admin HTML UI intentionally removed in favor of Windows desktop GUI
        r_admin_html = self.client.get("/admin")
        self.assertEqual(r_admin_html.status_code, 404)

        r_health = self.client.get("/api/v1/health")
        self.assertEqual(r_health.status_code, 200)
        self.assertTrue(r_health.json()["ok"])

        r_upd = self.client.get("/api/v1/app/update")
        self.assertEqual(r_upd.status_code, 200)
        self.assertIn("version", r_upd.json())

        # Admin publishes a domestic direct update announcement
        r_pub = self.client.put(
            "/api/v1/admin/app-update",
            headers=self.admin_headers,
            json={
                "version": "1.1.2",
                "download_url": "https://cloud.sitmc.club/f/test/FreeMyFinance-v1.1.2-android.apk",
                "notes": "国内直连秒更测试",
                "force_update": False,
            },
        )
        self.assertEqual(r_pub.status_code, 200)
        r_upd2 = self.client.get("/api/v1/app/update")
        self.assertEqual(r_upd2.json()["version"], "1.1.2")
        self.assertEqual(
            r_upd2.json()["download_url"],
            "https://cloud.sitmc.club/f/test/FreeMyFinance-v1.1.2-android.apk",
        )
        self.assertEqual(r_upd2.json()["notes"], "国内直连秒更测试")
        self.assertLess(len(r_upd2.content), 600)

    def test_02_full_auth_encryption_pruning_and_lifecycle(self) -> None:
        email = "student@sitmc.club"
        # 1. Send register OTP
        r = self.client.post(
            "/api/v1/auth/send-code",
            json={"email": email, "purpose": "register"},
            headers={"X-Forwarded-For": "198.51.100.10"},
        )
        self.assertEqual(r.status_code, 200)
        code = r.json()["dev_code"]
        self.assertEqual(len(code), 6)

        # Cooldown enforced
        r_cool = self.client.post(
            "/api/v1/auth/send-code",
            json={"email": email, "purpose": "register"},
            headers={"X-Forwarded-For": "198.51.100.10"},
        )
        self.assertEqual(r_cool.status_code, 429)

        # Wrong code rejected
        r_bad = self.client.post(
            "/api/v1/auth/register",
            json={
                "email": email,
                "code": "000000" if code != "000000" else "111111",
                "password": "Password123!",
            },
        )
        self.assertEqual(r_bad.status_code, 400)

        # 2. Register succeeds
        r_reg = self.client.post(
            "/api/v1/auth/register",
            json={"email": email, "code": code, "password": "Password123!", "nickname": "小明"},
        )
        self.assertEqual(r_reg.status_code, 200)
        token = r_reg.json()["token"]
        self.assertEqual(r_reg.json()["user"]["nickname"], "小明")
        headers = {"Authorization": f"Bearer {token}"}

        # 3. Push 12 revisions -> auto-prunes to latest 10 (revisions 3..12)
        secret_note = "绝密生活费备注_不应明文出现在SQLite"
        for rev_idx in range(1, 13):
            payload = json.dumps(
                {
                    "format": "FreeMyFinance",
                    "version": 13,
                    "accounts": [],
                    "entries": [{"note": secret_note}],
                    "seq": rev_idx,
                },
                ensure_ascii=False,
            )
            r_push = self.client.put(
                "/api/v1/sync/ledger",
                headers=headers,
                json={
                    "payload": json.dumps(
                        {
                            "format": "FreeMyFinance",
                            "version": 13,
                            "accounts": [
                                {
                                    "id": "a1",
                                    "name": "信用卡",
                                    "openingCents": 0,
                                    "cardRef": "0123456789abcdef0123456789abcdef",
                                    "cvv": "999",
                                }
                            ],
                            "entries": [{"note": secret_note}],
                            "seq": rev_idx,
                        },
                        ensure_ascii=False,
                    ),
                    "rules_json": json.dumps([{"merchant": "瑞幸", "category": "餐饮"}], ensure_ascii=False),
                    "settings_json": json.dumps({"skin": "mint", "recorded_days": [20261218, 20261219]}),
                    "account_count": 2,
                    "entry_count": rev_idx,
                    "bookkeeping_days": 18,
                    "device_name": "Meizu 16th Plus",
                },
            )
            self.assertEqual(r_push.status_code, 200)
            self.assertEqual(r_push.json()["revision"], rev_idx)

        # Verify at-rest encryption in raw SQLite file (plaintext never stored!)
        raw_db_bytes = Path(os.environ["FMF_DB_PATH"]).read_bytes()
        self.assertNotIn(secret_note.encode("utf-8"), raw_db_bytes)

        r_meta = self.client.get("/api/v1/sync/meta", headers=headers)
        self.assertEqual(r_meta.status_code, 200)
        snaps = r_meta.json()["snapshots"]
        self.assertEqual(len(snaps), 10)
        self.assertEqual(snaps[0]["revision"], 12)
        self.assertEqual(snaps[-1]["revision"], 3)
        self.assertEqual(self.client.get("/api/v1/sync/ledger?revision=1", headers=headers).status_code, 404)

        # Delete specific historical snapshot (revision 3)
        r_del_snap = self.client.delete("/api/v1/sync/snapshots/3", headers=headers)
        self.assertEqual(r_del_snap.status_code, 200)
        self.assertEqual(self.client.get("/api/v1/sync/ledger?revision=3", headers=headers).status_code, 404)

        # Pull latest (revision 12) & verify CVV/cardRef stripped + settings_json/bookkeeping_days preserved
        r_pull12 = self.client.get("/api/v1/sync/ledger", headers=headers)
        self.assertEqual(r_pull12.status_code, 200)
        pulled_body = r_pull12.json()
        self.assertEqual(pulled_body["bookkeeping_days"], 18)
        self.assertEqual(json.loads(pulled_body["settings_json"])["skin"], "mint")
        pulled_ledger = json.loads(pulled_body["payload"])
        self.assertEqual(pulled_ledger["seq"], 12)
        self.assertNotIn("cvv", pulled_ledger["accounts"][0])
        self.assertEqual(pulled_ledger["accounts"][0]["cardRef"], "")

        # 4. frp X-Forwarded-For IP brute-force isolation test
        # Simulate attacker IP 203.0.113.99 failing login 5 times on another email
        for _ in range(5):
            r_fail = self.client.post(
                "/api/v1/auth/login",
                json={"email": "other@sitmc.club", "password": "wrong"},
                headers={"X-Forwarded-For": "203.0.113.99"},
            )
            self.assertEqual(r_fail.status_code, 401)
        # 6th attempt from attacker IP is locked with 429
        r_locked = self.client.post(
            "/api/v1/auth/login",
            json={"email": "other@sitmc.club", "password": "wrong"},
            headers={"X-Forwarded-For": "203.0.113.99"},
        )
        self.assertEqual(r_locked.status_code, 429)

        # Meanwhile, legitimate user on IP 198.51.100.25 behind the SAME frpc logs in cleanly!
        r_ok_login = self.client.post(
            "/api/v1/auth/login",
            json={"email": email, "password": "Password123!"},
            headers={"X-Forwarded-For": "198.51.100.25"},
        )
        self.assertEqual(r_ok_login.status_code, 200)

        # 5. Reset password via OTP preserves ledger & revokes old token
        r_rst_code = self.client.post(
            "/api/v1/auth/send-code",
            json={"email": email, "purpose": "reset"},
            headers={"X-Forwarded-For": "198.51.100.25"},
        )
        rst_code = r_rst_code.json()["dev_code"]
        r_rst = self.client.post(
            "/api/v1/auth/reset-password",
            json={"email": email, "code": rst_code, "new_password": "NewPassword456!"},
        )
        self.assertEqual(r_rst.status_code, 200)
        token2 = r_rst.json()["token"]
        self.assertEqual(self.client.get("/api/v1/sync/meta", headers=headers).status_code, 401)

        # 6. Authenticated change-password & profile update
        headers2 = {"Authorization": f"Bearer {token2}"}
        r_chg = self.client.post(
            "/api/v1/auth/change-password",
            headers=headers2,
            json={"old_password": "NewPassword456!", "new_password": "FinalPassword789!"},
        )
        self.assertEqual(r_chg.status_code, 200)
        headers3 = {"Authorization": f"Bearer {r_chg.json()['token']}"}

        r_prof = self.client.patch(
            "/api/v1/auth/profile",
            headers=headers3,
            json={"nickname": "大明同学", "avatar": "preset:cat"},
        )
        self.assertEqual(r_prof.status_code, 200)
        self.assertEqual(r_prof.json()["user"]["nickname"], "大明同学")
        self.assertEqual(r_prof.json()["user"]["avatar"], "preset:cat")

        # 7. Shared AI quota & proxy (logged-in users only, default 10/month, admin-controlled)
        self.assertEqual(self.client.get("/api/v1/ai/quota").status_code, 401)
        self.assertEqual(
            self.client.post("/api/v1/ai/chat", json={"messages": [{"role": "user", "content": "hi"}]}).status_code,
            401,
        )
        r_q0 = self.client.get("/api/v1/ai/quota", headers=headers3)
        self.assertEqual(r_q0.status_code, 200)
        self.assertEqual(r_q0.json()["limit"], 10)
        self.assertEqual(r_q0.json()["used"], 0)
        self.assertEqual(r_q0.json()["remaining"], 10)

        # Configure shared API key encrypted in DB & enable
        secret_api_key = "sk-shared-secret-test-key-999"
        with sync_app.get_db() as db:
            db.execute(
                """
                INSERT INTO shared_ai_config (id, enabled, encrypted_api_key, base_url, model, default_monthly_limit, updated_at)
                VALUES (1, 1, ?, 'https://api.deepseek.com', 'deepseek-flash', 10, 1797078000)
                ON CONFLICT(id) DO UPDATE SET
                    enabled = 1,
                    encrypted_api_key = excluded.encrypted_api_key,
                    default_monthly_limit = 10
                """,
                (sync_app._encrypt_blob(secret_api_key),),
            )
        # Verify shared API key is NOT stored in plaintext in SQLite
        self.assertNotIn(secret_api_key.encode("utf-8"), Path(os.environ["FMF_DB_PATH"]).read_bytes())

        orig_forward = sync_app._forward_shared_ai_request
        try:
            sync_app._forward_shared_ai_request = lambda **kw: (
                200,
                {
                    "choices": [{"message": {"content": "本月餐饮占比最高。"}}],
                    "usage": {"total_tokens": 120},
                },
            )
            r_chat1 = self.client.post(
                "/api/v1/ai/chat",
                headers=headers3,
                json={"messages": [{"role": "user", "content": "分析"}]},
            )
            self.assertEqual(r_chat1.status_code, 200)
            self.assertEqual(r_chat1.json()["_quota"]["used"], 1)
            self.assertEqual(r_chat1.json()["_quota"]["remaining"], 9)

            # Admin caps this user's monthly limit to 1 -> next call returns 429
            with sync_app.get_db() as db:
                uid_for_ai = db.execute("SELECT id FROM users WHERE email = ?", (email,)).fetchone()["id"]
                db.execute("UPDATE users SET ai_monthly_limit = 1 WHERE id = ?", (uid_for_ai,))
            r_chat_blocked = self.client.post(
                "/api/v1/ai/chat",
                headers=headers3,
                json={"messages": [{"role": "user", "content": "再分析"}]},
            )
            self.assertEqual(r_chat_blocked.status_code, 429)

            # Admin raises limit to 20 -> succeeds again
            with sync_app.get_db() as db:
                db.execute("UPDATE users SET ai_monthly_limit = 20 WHERE id = ?", (uid_for_ai,))
            r_chat2 = self.client.post(
                "/api/v1/ai/chat",
                headers=headers3,
                json={"messages": [{"role": "user", "content": "再分析"}]},
            )
            self.assertEqual(r_chat2.status_code, 200)
            self.assertEqual(r_chat2.json()["_quota"]["limit"], 20)
            self.assertEqual(r_chat2.json()["_quota"]["used"], 2)
            with sync_app.get_db() as db:
                log_cnt = db.execute("SELECT COUNT(*) AS c FROM ai_call_logs").fetchone()["c"]
                self.assertEqual(int(log_cnt), 2)
        finally:
            sync_app._forward_shared_ai_request = orig_forward

        # 8. Admin Console APIs: overview, users, hot backup, registration toggle, freeze/unfreeze
        self.assertEqual(self.client.get("/api/v1/admin/overview").status_code, 401)
        r_ov = self.client.get("/api/v1/admin/overview", headers=self.admin_headers)
        self.assertEqual(r_ov.status_code, 200)
        self.assertEqual(r_ov.json()["user_count"], 1)

        r_users = self.client.get("/api/v1/admin/users", headers=self.admin_headers)
        self.assertEqual(r_users.status_code, 200)
        uid = r_users.json()["users"][0]["id"]
        self.assertEqual(r_users.json()["users"][0]["snapshot_count"], 9)

        # Trigger online SQLite hot backup & verify backup DB integrity
        r_bkp = self.client.post("/api/v1/admin/backup", headers=self.admin_headers)
        self.assertEqual(r_bkp.status_code, 200)
        bkp_file = sync_app.get_settings().backup_dir / r_bkp.json()["filename"]
        self.assertTrue(bkp_file.exists())
        with contextlib.closing(sqlite3.connect(str(bkp_file))) as bdb:
            cnt = bdb.execute("SELECT COUNT(*) FROM users").fetchone()[0]
            self.assertEqual(cnt, 1)

        # Admin test email & logs
        r_mail = self.client.post(
            "/api/v1/admin/test-email",
            headers=self.admin_headers,
            json={"email": "admin@sitmc.club"},
        )
        self.assertEqual(r_mail.status_code, 200)
        r_logs = self.client.get("/api/v1/admin/logs?lines=50", headers=self.admin_headers)
        self.assertEqual(r_logs.status_code, 200)
        self.assertTrue(len(r_logs.json()["lines"]) > 0)

        # Toggle registration closed -> new send-code blocked with 403 -> reopen
        self.client.post("/api/v1/admin/registration", headers=self.admin_headers, json={"allow": False})
        r_closed = self.client.post(
            "/api/v1/auth/send-code",
            json={"email": "newbie@sitmc.club", "purpose": "register"},
            headers={"X-Forwarded-For": "198.51.100.88"},
        )
        self.assertEqual(r_closed.status_code, 403)
        self.client.post("/api/v1/admin/registration", headers=self.admin_headers, json={"allow": True})

        # Freeze user -> existing JWT blocked immediately with 403 -> unfreeze
        self.client.patch(
            f"/api/v1/admin/users/{uid}/status",
            headers=self.admin_headers,
            json={"disabled": True},
        )
        self.assertEqual(self.client.get("/api/v1/sync/meta", headers=headers3).status_code, 403)
        self.client.patch(
            f"/api/v1/admin/users/{uid}/status",
            headers=self.admin_headers,
            json={"disabled": False},
        )

        # Re-login after freeze bumped token_version, then self-delete account
        r_relogin = self.client.post(
            "/api/v1/auth/login",
            json={"email": email, "password": "FinalPassword789!"},
            headers={"X-Forwarded-For": "198.51.100.25"},
        )
        self.assertEqual(r_relogin.status_code, 200)
        headers4 = {"Authorization": f"Bearer {r_relogin.json()['token']}"}

        r_del_acct = self.client.request(
            "DELETE",
            "/api/v1/auth/account",
            headers=headers4,
            json={"password": "FinalPassword789!"},
        )
        self.assertEqual(r_del_acct.status_code, 200)
        r_ov_after = self.client.get("/api/v1/admin/overview", headers=self.admin_headers)
        self.assertEqual(r_ov_after.json()["user_count"], 0)
        self.assertEqual(r_ov_after.json()["snapshot_count"], 0)

    def test_03_client_app_version_recorded_across_endpoints(self) -> None:
        import time

        def _get_ver(target_email: str) -> str:
            for _ in range(30):
                with sync_app.get_db() as db:
                    row = db.execute(
                        "SELECT last_app_version FROM users WHERE email = ?",
                        (target_email,),
                    ).fetchone()
                if row and row["last_app_version"]:
                    return str(row["last_app_version"])
                time.sleep(0.05)
            return ""

        def _wait_ver(target_email: str, expected: str) -> str:
            for _ in range(30):
                with sync_app.get_db() as db:
                    row = db.execute(
                        "SELECT last_app_version FROM users WHERE email = ?",
                        (target_email,),
                    ).fetchone()
                if row and str(row["last_app_version"] or "") == expected:
                    return expected
                time.sleep(0.05)
            return _get_ver(target_email)

        email = "versioncheck@sitmc.club"
        r_code = self.client.post(
            "/api/v1/auth/send-code",
            json={"email": email, "purpose": "register"},
            headers={"X-App-Version": "1.2.0"},
        )
        self.assertEqual(r_code.status_code, 200)
        code = r_code.json()["dev_code"]

        r_reg = self.client.post(
            "/api/v1/auth/register",
            json={"email": email, "code": code, "password": "Password123!"},
            headers={"X-App-Version": "1.2.0"},
        )
        self.assertEqual(r_reg.status_code, 200)
        self.assertEqual(_wait_ver(email, "1.2.0"), "1.2.0")

        r_login = self.client.post(
            "/api/v1/auth/login",
            json={"email": email, "password": "Password123!"},
            headers={"X-App-Version": "1.2.1"},
        )
        self.assertEqual(r_login.status_code, 200)
        token = r_login.json()["token"]
        self.assertEqual(_wait_ver(email, "1.2.1"), "1.2.1")

        # Authenticated endpoints (e.g. /api/v1/sync/meta, /api/v1/auth/profile) update version via get_current_user
        r_meta = self.client.get(
            "/api/v1/sync/meta",
            headers={"Authorization": f"Bearer {token}", "X-App-Version": "1.2.2"},
        )
        self.assertEqual(r_meta.status_code, 200)
        self.assertEqual(_wait_ver(email, "1.2.2"), "1.2.2")

        r_prof = self.client.patch(
            "/api/v1/auth/profile",
            headers={"Authorization": f"Bearer {token}", "X-App-Version": "1.2.3"},
            json={"nickname": "版本测试"},
        )
        self.assertEqual(r_prof.status_code, 200)
        self.assertEqual(_wait_ver(email, "1.2.3"), "1.2.3")

    def test_04_ios_ai_quota_350_and_revision_conflict(self) -> None:
        email = "iosquota@sitmc.club"
        r_code = self.client.post(
            "/api/v1/auth/send-code",
            json={"email": email, "purpose": "register"},
        )
        self.assertEqual(r_code.status_code, 200)
        code = r_code.json()["dev_code"]
        r_reg = self.client.post(
            "/api/v1/auth/register",
            json={"email": email, "code": code, "password": "Password123!"},
        )
        self.assertEqual(r_reg.status_code, 200)
        token = r_reg.json()["token"]

        # Android gets default monthly quota (10); iOS gets 350
        r_android_q = self.client.get(
            "/api/v1/ai/quota",
            headers={"Authorization": f"Bearer {token}", "X-Client-Platform": "android"},
        )
        self.assertEqual(r_android_q.status_code, 200)
        self.assertEqual(r_android_q.json()["limit"], 10)

        r_ios_q = self.client.get(
            "/api/v1/ai/quota",
            headers={"Authorization": f"Bearer {token}", "X-Client-Platform": "iOS"},
        )
        self.assertEqual(r_ios_q.status_code, 200)
        self.assertEqual(r_ios_q.json()["limit"], 350)

        # Optimistic concurrency control on base_revision
        payload = json.dumps({"format": "FreeMyFinance", "version": 13, "accounts": [], "entries": []})
        r1 = self.client.put(
            "/api/v1/sync/ledger",
            headers={"Authorization": f"Bearer {token}"},
            json={"payload": payload, "base_revision": 0},
        )
        self.assertEqual(r1.status_code, 200)
        self.assertEqual(r1.json()["revision"], 1)

        r2 = self.client.put(
            "/api/v1/sync/ledger",
            headers={"Authorization": f"Bearer {token}"},
            json={"payload": payload, "base_revision": 1},
        )
        self.assertEqual(r2.status_code, 200)
        self.assertEqual(r2.json()["revision"], 2)

        # Stale base_revision=1 must be rejected with HTTP 409
        r_conflict = self.client.put(
            "/api/v1/sync/ledger",
            headers={"Authorization": f"Bearer {token}"},
            json={"payload": payload, "base_revision": 1},
        )
        self.assertEqual(r_conflict.status_code, 409)
        self.assertEqual(r_conflict.json()["code"], "revision_conflict")
        self.assertEqual(r_conflict.json()["latest_revision"], 2)


if __name__ == "__main__":
    unittest.main()
