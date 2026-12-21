import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor

from app import contract, create_app
from fastapi.testclient import TestClient
from identity import issue
from jsonschema import Draft7Validator, FormatChecker
from store import Store, uid


class Case(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.t = 1797904800000
        self.s = Store(temp.name, lambda: self.t)
        self.app = create_app(self.s)
        self.client = TestClient(self.app)

    def call(self, path, token="", body=None, method=None, status=200, key=None):
        headers = {"Idempotency-Key": key or uid()}
        if token:
            headers["Authorization"] = "Bearer " + token
        r = self.client.request(
            method or ("GET" if body is None else "POST"),
            "/api/v1/" + path,
            headers=headers,
            json=body,
        )
        self.assertEqual(r.status_code, status, (path, r.text))
        if status in (200, 201):
            op = contract["paths"][
                next(
                    rt.path
                    for rt in self.app.routes
                    if rt.path_regex.fullmatch("/api/v1/" + path.split("?")[0])
                    and r.request.method in getattr(rt, "methods", [])
                )
            ][r.request.method.lower()]
            schema = op["responses"][str(status)]["content"]["application/json"][
                "schema"
            ]
            Draft7Validator(
                dict(schema, components=contract["components"]),
                format_checker=FormatChecker(),
            ).validate(r.json())
        if status == 204:
            return
        if status >= 400:
            return r.json()["code"]
        self.assertEqual(r.headers["X-Request-Id"], r.json()["meta"]["request_id"])
        return r.json()["data"]

    def code(self, account=None):
        with self.s.tx() as tx:
            return issue(self.s, tx, account)["code"]

    def register(self, name):
        return self.call(
            "registrations",
            body=dict(code=self.code(), nickname=name, device_label="测试手机"),
            status=201,
        )["session_token"]


class Identity(Case):
    def test_join(self):
        b = dict(code=self.code(), nickname="测试", device_label="手机")
        result = self.call("registrations", body=b, key="same", status=201)
        self.assertEqual(
            self.call("registrations", body=b, key="same", status=409),
            "BINDING_RESULT_UNAVAILABLE",
        )
        self.call("registrations", body=b, status=400)
        token = result["session_token"]
        me = self.call("me", token)
        with self.s.tx() as tx:
            aid = tx.get("member", me["member_id"])["account_id"]
            dump = "".join(tx.db.iterdump())
            self.assertNotIn(token, dump)
            self.assertNotIn(b["code"], dump)
        c = self.code(aid)
        self.call("me", token)
        new = self.call(
            "replacements", body=dict(code=c, device_label="新机"), status=201
        )
        self.assertEqual(new["member_id"], me["member_id"])
        self.assertEqual(self.call("me", token, status=401), "DEVICE_REVOKED")
        self.call("bindings/current/revocations", new["session_token"], {}, status=204)
        self.call("me", new["session_token"], status=401)

    def test_race(self):
        b = dict(code=self.code(), nickname="林", device_label="手机")

        def race(i):
            return self.client.post(
                "/api/v1/registrations", headers={"Idempotency-Key": uid()}, json=b
            ).status_code

        with ThreadPoolExecutor(2) as pool:
            self.assertEqual(sorted(pool.map(race, range(2))), [201, 400])

    def test_expired(self):
        token = self.register("林")
        c = self.code()
        self.t += 900000
        self.call(
            "registrations",
            body=dict(code=c, nickname="二", device_label="手机"),
            status=400,
        )
        self.t += 30 * 86400000
        self.call("me", token, status=401)
        self.assertEqual(self.client.get("/admin/api/v1/codes").status_code, 404)
