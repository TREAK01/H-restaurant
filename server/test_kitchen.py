from test_api import Case, ThreadPoolExecutor
from store import DAY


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
        self.t += DAY
        self.assertEqual(self.call(self.path, self.a)["state"], "ended")
        self.assertEqual(len(self.call(self.path, self.a)["votes"]), 2)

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
