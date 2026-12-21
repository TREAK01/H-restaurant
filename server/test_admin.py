import tempfile
from pathlib import Path

from admin import create_admin, setup
from maintenance import recover, snapshot
from store import DAY
from test_api import Case, TestClient, uid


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
        self.register("甲")
        row = client.get(prefix + "accounts").json()["data"][0]

        def action(path, data, method="POST"):
            headers = dict(h)
            headers["Idempotency-Key"] = uid()
            return client.request(
                method,
                prefix + path,
                json=dict(data, admin_password=password),
                headers=headers,
            )

        self.assertEqual(
            action(
                "codes/" + c.json()["data"]["code_id"] + "/revocations",
                dict(expected_version=1),
            ).status_code,
            204,
        )
        self.assertEqual(
            action(
                "settings", dict(expected_version=1, purchase_photo_months=6), "PATCH"
            ).status_code,
            200,
        )
        self.assertEqual(
            action(
                "bindings/" + row["binding_id"] + "/revocations",
                dict(expected_version=row["binding_version"]),
            ).status_code,
            204,
        )
        self.assertEqual(
            action(
                "accounts/" + row["id"],
                dict(expected_version=row["version"] + 1, status="disabled"),
                "PATCH",
            ).status_code,
            200,
        )
        self.t += 900000
        self.assertEqual(client.get(prefix + "codes").status_code, 401)

    def test_review(self):
        from app import create_app
        from identity import authenticate
        from review import pending, review
        from store import Problem

        t = self.register("甲")
        self.register("乙")
        key = snapshot(self.s)
        with tempfile.TemporaryDirectory() as tmp:
            recovered = recover(self.s, key, Path(tmp) / "copy", True)
            with self.assertRaises(Problem):
                create_app(recovered)
            setup(recovered, "recovery", uid())
            with recovered.tx() as tx:
                admin = tx.first("select id from admin")[0]
                path = "restores/" + pending(tx)["id"]
                devices = review(recovered, tx, admin, path + "/bindings", "GET", {})
                self.assertEqual(len(devices), 2)
                authenticate(recovered, tx, "Bearer " + t)
                first = tx.binding["id"]
                review(
                    recovered,
                    tx,
                    admin,
                    path + "/bindings/" + first,
                    "PUT",
                    dict(expected_version=1, decision="keep"),
                )
                self.assertEqual(
                    review(
                        recovered,
                        tx,
                        admin,
                        path + "/confirmations",
                        "POST",
                        dict(expected_version=2),
                    ),
                    dict(kept=1, rebind=1),
                )
            create_app(recovered)
            with recovered.tx() as tx:
                authenticate(recovered, tx, "Bearer " + t)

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
