from datetime import timedelta

from app import contract
from family import local
from store import DAY, iso
from test_api import Case


class Workflows(Case):
    def setUp(self):
        super().setUp()
        self.a = self.register("成员甲")
        self.b = self.register("成员乙")
        with self.s.tx() as tx:
            self.day = local(tx).date()
        self.today = self.day.isoformat()

    def put(self, path, b, status=200):
        return self.call(path, self.a, b, "PUT", status)

    def test_contract(self):
        paths = {
            (route.path, m.lower())
            for route in self.app.routes
            for m in getattr(route, "methods", [])
        }
        self.assertEqual(
            paths,
            {
                (p, m)
                for p, ops in contract["paths"].items()
                if p.startswith("/api/")
                for m in ops
            },
        )
        for path, method in paths:
            if path.endswith(
                ("/connection", "/registrations", "/replacements", "/files")
            ):
                continue
            if method == "get":
                self.call(path[8:].replace("{id}", "x"), status=401)
        self.call("connection")
        self.call("sessions/current/renewals", self.a, {})

    def test_profile(self):
        member = self.call(
            "me", self.a, dict(nickname="新昵称", expected_version=1), "PATCH"
        )
        self.put(
            "me/diets", dict(expected_version=member["version"], keywords=["花生"])
        )
        self.assertEqual(self.call("me/diets", self.a)["keywords"], ["花生"])
        self.assertIn(["花生"], [m["keywords"] for m in self.call("members", self.b)])
        self.put(
            "me/duties/chef",
            dict(temporary=True, busy=False, expected_version=0, local_date=self.today),
        )
        self.assertEqual(len(self.call("duties", self.b)), 1)
        self.put("me/preferences", dict(expected_version=0, topic="meal", mode="quiet"))
        self.assertEqual(self.call("me/preferences", self.a)[0]["mode"], "quiet")
        self.put("me/channels/test", dict(endpoint_secret="test-endpoint-private"))
        with self.s.tx() as tx:
            self.assertNotIn("test-endpoint-private", "".join(tx.db.iterdump()))

    def test_dictionary(self):
        for path, data in [
            ("slots", dict(label="午茶", kind="custom", duration_min=90)),
            ("categories", dict(label="点心", sort_order=9)),
            ("units", dict(symbol="包")),
        ]:
            obj = self.call(path, self.a, data, status=201)
            key = path + "/" + obj["id"]
            self.put(key, dict(data, expected_version=1))
            self.assertIn(obj["id"], [v["id"] for v in self.call(path, self.b)])
            self.put(key + "/retirement", dict(retired=True, expected_version=2))
            self.assertNotIn(obj["id"], [v["id"] for v in self.call(path, self.b)])

    def test_schedule(self):
        self.call("hall", self.a)
        current = self.call("schedule", self.a)
        b = dict(
            expected_version=current["version"],
            lunch_to_dinner_min=600,
            dinner_to_breakfast_min=1050,
            auto_end=True,
            end_on_next=True,
        )
        preview = self.call("schedule/previews", self.a, b)
        self.put("schedule", dict(b, preview_id="fake", confirmed=True), 409)
        self.put("schedule", dict(b, preview_id=preview["preview_id"], confirmed=True))
        s = self.call(
            "slots",
            self.a,
            dict(kind="custom", label="午茶", duration_min=60),
            status=201,
        )
        day = (self.day + timedelta(days=1)).isoformat()
        special = self.call(
            "meals",
            self.a,
            dict(
                local_date=day,
                slot_id=s["id"],
                booking_mode="special",
                activity_name="聚餐",
            ),
            status=201,
        )
        normal = self.call(
            "meals",
            self.a,
            dict(
                local_date=day,
                slot_id=s["id"],
                booking_mode="daily",
                cutoff_at=iso(self.t + DAY),
            ),
            status=201,
        )
        self.t += DAY
        self.assertEqual(self.call("meals/" + normal["id"], self.b)["state"], "expired")
        self.assertEqual(self.call("meals/" + special["id"], self.b)["state"], "open")

    def test_custom(self):
        data = dict(name="糖", unit_id="g", amount_scaled=1200, due_date=self.today)
        r = self.call("custom-orders", self.a, data, status=201)
        key = "custom-orders/" + r["id"]
        self.call("custom-orders", self.a, data, status=409)
        self.call(key, self.b, dict(data, expected_version=1), "PUT", 403)
        row = self.put(key, dict(data, expected_version=1, name="白糖"))
        self.assertEqual(self.call("custom-orders", self.a)[0]["name"], "白糖")
        closed = self.put(
            key + "/archive", dict(action="cancel", expected_version=row["version"])
        )
        self.put(
            key + "/archive", dict(action="restore", expected_version=closed["version"])
        )

    def test_recipe(self):
        c = self.call("categories", self.a)[0]
        data = dict(
            name="炒饭",
            portion_mode="shared",
            parts=[dict(ingredient_text="鸡蛋", purpose="ingredient")],
            category_id=c["id"],
        )
        r = self.call("recipes", self.a, data, status=201)
        key = "recipes/" + r["id"]
        self.put("me/favorites/" + r["id"], dict(favorite=True))
        self.assertTrue(self.call("recipes?favorite=true", self.a))
        self.assertFalse(self.call("recipes?favorite=true", self.b))
        self.call(
            key + "/revisions",
            self.a,
            dict(data, expected_version=1, name="蛋炒饭"),
            status=201,
        )
        self.assertEqual(
            self.call(key + "/revisions/" + r["revision_id"], self.b)["name"], "炒饭"
        )
        self.call(
            key + "/restorations",
            self.b,
            dict(expected_version=2, revision_id=r["revision_id"], confirmed=True),
            status=201,
        )
        self.assertEqual(len(self.call(key + "/revisions", self.b)), 3)
        self.assertEqual(self.call(key, self.a)["name"], "炒饭")
        self.put(key + "/retirement", dict(retired=True, expected_version=3))
