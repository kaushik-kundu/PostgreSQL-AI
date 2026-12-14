import base64
import unittest
from dataclasses import replace
from unittest.mock import patch

from fastapi.testclient import TestClient

from app import auth, db, main


class LiveLabsDesktopSessionTests(unittest.TestCase):
    def setUp(self):
        self.client = TestClient(
            main.app, base_url="http://127.0.0.1:8000", client=("127.0.0.1", 50100)
        )
        self.settings = replace(
            main.settings,
            livelabs_desktop_session=True,
            port=8000,
            basic_auth_user="test-admin",
            basic_auth_password="test-password",
        )
        self.basic = "Basic " + base64.b64encode(b"test-admin:test-password").decode()

    def test_local_home_creates_a_signed_workshop_session(self):
        workshop_user = {"id": 42, "email": "livelabs-workshop@session.invalid", "role": "user"}
        with (
            patch.object(main, "settings", self.settings),
            patch.object(auth, "settings", self.settings),
            patch.object(main.app.state, "workshop_user", workshop_user, create=True),
            patch.object(main, "get_default_space_id", return_value=7),
            patch.object(main, "_upsert_search_session", return_value=(1, "Workshop")),
            patch.object(main, "_ensure_session_name"),
            patch.object(main, "list_spaces", return_value=[{"id": 7}]),
        ):
            protected = self.client.get("/api/me", headers={"Authorization": self.basic})
            self.assertEqual(protected.status_code, 401)
            self.assertNotIn("www-authenticate", protected.headers)
            home = self.client.get("/")
            self.assertEqual(home.status_code, 200)
            self.assertIn("HttpOnly", home.headers["set-cookie"])
            self.assertIn("const workshopDesktopSession = true;", home.text)
            self.assertNotIn("set-cookie", self.client.get("/").headers)
            self.assertEqual(
                self.client.get("/api/me").json(),
                {"user": workshop_user, "spaces": [{"id": 7}]},
            )

    def test_workshop_pool_checks_connections_before_reuse(self):
        with (
            patch.object(db, "_pool", None),
            patch.object(db, "settings", self.settings),
            patch.object(db, "build_database_url", return_value="postgresql://example.invalid/workshop"),
            patch.object(db, "ConnectionPool") as pool,
        ):
            db.get_pool()
            self.assertIs(pool.call_args.kwargs["check"], pool.check_connection)

    def test_workshop_requests_must_come_from_the_local_desktop(self):
        with patch.object(auth, "settings", self.settings):
            for headers in (
                {"Host": "external.example"},
                {"X-Forwarded-For": "127.0.0.1"},
                {"Sec-Fetch-Site": "cross-site"},
            ):
                with self.subTest(headers=headers):
                    self.assertEqual(self.client.get("/", headers=headers).status_code, 403)
            remote_client = TestClient(
                main.app, base_url="http://127.0.0.1:8000", client=("192.0.2.1", 50100)
            )
            self.assertEqual(remote_client.get("/").status_code, 403)

    def test_normal_mode_keeps_the_basic_auth_challenge(self):
        with patch.object(auth, "settings", replace(self.settings, livelabs_desktop_session=False)):
            denied = self.client.get("/api/me")
            self.assertEqual(denied.status_code, 401)
            self.assertIn("Basic", denied.headers["www-authenticate"])
            self.assertEqual(
                self.client.get("/api/me", headers={"Authorization": self.basic}).status_code,
                200,
            )
