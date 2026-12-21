from test_api import Case, TestClient, uid
from admin import setup, create_admin
from maintenance import snapshot, recover
from store import DAY
from pathlib import Path
import tempfile


class Management(Case):
    def test_admin(self):
        password = uid()
        setup(self.s, "operator", password)
        origin = "https://127.0.0.1:8444"
        client = TestClient(create_admin(self.s), base_url=origin)
        prefix = "/admin/api/v1/"
        h = {"Origin": origin, "Idempotency-Key": uid()}
        r = client.post(
            prefix + "sessions",
            json=dict(login_name="operator", password=password),
            headers=h,
        )
        self.assertEqual(r.status_code, 200, r.text)
        obj = dict(purpose="register")
        self.assertEqual(
            client.post(prefix + "codes", json=obj, headers=h).status_code, 403
        )
        h["X-CSRF-Token"] = r.json()["data"]["csrf_token"]
        c = client.post(prefix + "codes", json=obj, headers=h)
        self.assertEqual(c.status_code, 201, c.text)
        self.assertNotIn(
            "code", client.post(prefix + "codes", json=obj, headers=h).json()["data"]
        )
        self.t += 900000
        self.assertEqual(client.get(prefix + "codes").status_code, 401)

    def test_recovery(self):
        self.register("甲")
        key = snapshot(self.s, True)
        self.assertIsNone(snapshot(self.s, True))
        with tempfile.TemporaryDirectory() as tmp:
            recovered = recover(self.s, key, Path(tmp) / "copy")
            with recovered.tx() as tx:
                self.assertFalse(
                    tx.first("select * from binding where revoked_at is null")
                )
                self.assertEqual(tx.first("select count(*) from member")[0], 1)
            self.assertNotEqual(recovered.epoch, self.s.epoch)
        self.t += 7 * DAY
        snapshot(self.s, True)
        self.assertFalse((self.s.root / "backups" / key).exists())
