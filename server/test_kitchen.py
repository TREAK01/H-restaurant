from store import DAY
from test_api import Case, ThreadPoolExecutor


class Kitchen(Case):
    def setUp(self):
        super().setUp()
        self.a = self.register("小林")
        self.b = self.register("阿远")
        self.key = self.call("hall", self.a)["default_order_meal_id"]
        self.path = "meals/" + self.key
        c = self.call("categories", self.a)[0]
        self.recipe = dict(
            name="米饭",
            category_id=c["id"],
            portion_mode="individual",
            parts=[
                dict(
                    ingredient_text="大米",
                    purpose="ingredient",
                    amount_scaled=75000,
                    unit_id="g",
                ),
                dict(ingredient_text="盐", purpose="seasoning"),
            ],
        )
        r = self.call("recipes", self.a, self.recipe, status=201)
        self.dish = dict(recipe_id=r["id"], revision_id=r["revision_id"])

    def put(self, path, token, obj, status=200):
        return self.call(path, token, obj, "PUT", status)

    def vote(self, t, h):
        return self.put(
            self.path + "/my-votes",
            t,
            dict(expected_version=0, votes=[dict(self.dish, half_units=h)]),
        )

    def test_kitchen(self):
        self.vote(self.a, 2)
        meal = self.vote(self.b, 3)
        b = dict(expected_version=meal["version"], dishes=[self.dish])
        self.call(self.path + "/confirmations", self.b, b, status=403)
        self.assertEqual(self.call("items", self.a)[0]["amount_scaled"], 187500)
        for t in [self.a, self.b]:
            self.put("me/roles", t, dict(expected_version=1, roles=["chef"]))

        def race(t):
            return self.client.post(
                "/api/v1/" + self.path + "/confirmations",
                headers={"Authorization": "Bearer " + t, "Idempotency-Key": "confirm"},
                json=b,
            ).status_code

        with ThreadPoolExecutor(2) as pool:
            self.assertEqual(sorted(pool.map(race, [self.a, self.b])), [201, 409])
        self.assertEqual(len(self.call(self.path + "/menus", self.a)), 1)
        items = self.call("items", self.b)
        self.assertEqual(len(items), 1)
        item = items[0]
        self.assertEqual(item["stage"], "confirmed")
        payload = dict(
            expected_version=item["version"], action="buy", demand_id=item["demand_id"]
        )
        self.call("items/" + item["id"] + "/purchases", self.b, payload, status=201)
        self.assertEqual(self.call("items", self.a)[0]["buyer_name"], "阿远")
        b = dict(expected_version=meal["version"] + 1, confirm_impact=True)
        serving = self.call(self.path + "/services", self.a, b, status=201)
        self.assertEqual(serving["state"], "serving")
        extra = self.call(
            self.path + "/additions",
            self.a,
            dict(
                expected_version=serving["version"],
                dishes=[dict(self.dish, half_units=1)],
            ),
        )
        self.assertEqual(self.call("items", self.a)[0]["amount_scaled"], 225000)
        self.assertTrue(self.call("items", self.a)[0]["review_needed"])
        ended = self.call(
            self.path + "/endings",
            self.b,
            dict(expected_version=extra["version"], confirmed=True),
        )
        opened = self.call(
            self.path + "/reopenings", self.a, dict(expected_version=ended["version"])
        )
        self.assertEqual(opened["state"], "serving")
        self.t += DAY
        self.assertEqual(self.call(self.path, self.a)["state"], "ended")
        self.assertEqual(len(self.call(self.path, self.a)["votes"]), 2)

    def test_joint_shopping(self):
        self.put("me/roles", self.a, dict(expected_version=1, roles=["chef"]))
        pair = self.call("meals?scope=current", self.a)
        self.assertEqual(len(pair), 2)
        for r in pair:
            path = "meals/" + r["id"]
            self.put(
                path + "/recommendations",
                self.a,
                dict(
                    expected_version=r["version"], recipe_ids=[self.dish["recipe_id"]]
                ),
            )
            self.put(
                path + "/my-votes",
                self.b,
                dict(expected_version=0, votes=[dict(self.dish, half_units=2)]),
            )
            self.call(path + "/my-votes", self.b)
            self.call(path + "/attendance", self.b)
            self.call(path + "/diet-warnings", self.a)
            self.call(path + "/preparation", self.a)
            self.call(path + "/preparation", self.b, status=403)
            meal = self.call(path, self.a)
            menu = self.call(
                path + "/confirmations",
                self.a,
                dict(expected_version=meal["version"], dishes=[self.dish]),
                status=201,
            )
            self.call(path + "/menus/" + menu["menu_id"], self.a)
        items = self.call("items", self.b)
        self.assertEqual(len(items), 2)
        payload = [
            dict(
                item_id=i["id"], demand_id=i["demand_id"], expected_version=i["version"]
            )
            for i in items
        ]
        batch = self.call("batches", self.b, dict(items=payload), status=201)
        self.call("items/" + items[0]["id"], self.a)
        reversal = self.call(
            "batches/" + batch["batch_id"] + "/reversals", self.b, dict(confirmed=True)
        )
        self.assertEqual(len(reversal["reversed"]), 2)
        msg = self.call("me/messages", self.b)[0]
        self.put("me/messages/" + msg["id"] + "/read", self.a, dict(read=True), 404)
        self.put("me/messages/" + msg["id"] + "/read", self.b, dict(read=True))

    def test_idea(self):
        self.put("me/roles", self.a, dict(expected_version=1, roles=["chef"]))
        r = self.call(self.path, self.a)
        m = self.put(
            self.path + "/idea",
            self.b,
            dict(expected_version=r["version"], body="随手炒饭"),
        )

        def confirm(row):
            return self.call(
                self.path + "/confirmations",
                self.a,
                dict(expected_version=row["version"], dishes=[], include_idea=True),
                status=201,
            )

        first = confirm(m)
        second = confirm(
            self.call(
                self.path + "/cancellations",
                self.a,
                dict(expected_version=first["version"]),
            )
        )
        serving = self.call(
            self.path + "/services",
            self.a,
            dict(expected_version=second["version"], confirm_impact=True),
            status=201,
        )
        actual = self.put(
            self.path + "/actual-attendance",
            self.b,
            dict(expected_version=serving["version"], actual="away"),
        )
        self.call(
            self.path + "/service-cancellations",
            self.a,
            dict(expected_version=actual["version"]),
        )

    def test_away(self):
        self.vote(self.a, 2)
        b = dict(expected_version=1, planned="pending")
        self.put(self.path + "/attendance", self.a, b, 409)
        self.put(self.path + "/attendance", self.a, dict(b, confirm_removal=True))
        self.assertFalse(self.call("items", self.b))
        self.assertFalse(self.call(self.path, self.a)["votes"])

    def test_task(self):
        task = self.call("tasks", self.a, dict(title="浇水"), status=201, key="water")
        self.call("tasks", self.a, dict(title="浇水"), status=201, key="water")
        self.call("tasks", self.a, dict(title="买菜"), status=409, key="water")
        self.assertEqual(len(self.call("hall", self.b)["tasks"]), 1)
        self.put("tasks/" + task["id"], self.b, dict(expected_version=1, state="done"))
