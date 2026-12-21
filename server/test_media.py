from hashlib import sha256
from io import BytesIO

from PIL import Image
from store import DAY, uid
from test_api import Case


class Media(Case):
    def test_photo(self):
        a = self.register("甲")
        b = self.register("乙")
        meal = self.call("hall", a)["default_order_meal_id"]
        buf = BytesIO()
        Image.new("RGB", (500, 400)).save(buf, format="PNG")
        data = buf.getvalue()
        headers = {
            "Authorization": "Bearer " + a,
            "Content-Type": "application/octet-stream",
            "Idempotency-Key": uid(),
            "X-Content-SHA256": sha256(data).hexdigest(),
        }
        result = self.client.post("/api/v1/files", content=data, headers=headers)
        self.assertEqual(result.status_code, 201, result.text)
        key = result.json()["data"]["file_id"]
        self.call("files/" + key, b, status=404)
        path = "meals/" + meal + "/photos"
        self.call(path, b, dict(file_id=key), status=403)
        self.call(path, a, dict(file_id=key), status=201)
        self.assertEqual(len(self.call(path, b)), 1)
        r = self.client.get(
            "/api/v1/files/" + key + "/content?variant=original",
            headers={"Authorization": "Bearer " + b},
        )
        self.assertEqual(r.content, data)
        self.t += 367 * DAY
        b = self.register("丙")
        self.call("files/" + key, b, status=410)
        self.assertFalse(self.call(path, b))

    def test_subscription(self):
        a = self.register("甲")
        b = self.register("乙")
        with self.client.websocket_connect(
            "/api/v1/changes", headers={"Authorization": "Bearer " + b}
        ) as ws:
            task = self.call("tasks", a, dict(title="浇水"), status=201)
            self.assertEqual(ws.receive_json()["object_id"], task["id"])
            self.call("bindings/current/revocations", b, {}, status=204)
            self.assertEqual(ws.receive()["code"], 4401)
