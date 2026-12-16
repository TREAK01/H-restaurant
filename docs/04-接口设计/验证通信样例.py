"""只读核对 2.5.1 的 Markdown 报文样例与 v1 数据库字段，不连接家庭服务器。"""
import json
from pathlib import Path
import re
import sqlite3
import unittest
from urllib.parse import urlsplit
from uuid import UUID

HERE = Path(__file__).resolve().parent
DOC = (HERE / "通信架构与接口规范.md").read_text(encoding="utf8")
SAMPLES = re.findall(r"```json\n(.*?)\n```", DOC, re.S)


class ProtocolExamples(unittest.TestCase):
    def setUp(self):
        self.assertEqual(len(SAMPLES), 5)
        initial, self.command, success, self.conflict, self.change = map(json.loads, SAMPLES)
        self.original = initial["data"]
        self.result = success["data"]
        self.meta = [initial["meta"], success["meta"]]

    def test_reference(self):
        body = self.command["body"]
        self.assertEqual(self.command["method"], "POST")
        self.assertEqual(self.command["path"], f'/api/v1/meals/{self.original["id"]}/confirmations')
        self.assertEqual(UUID(self.command["headers"]["Idempotency-Key"]).version, 4)
        self.assertEqual(body["expected_version"], self.original["version"])
        vote = self.original["votes"][0]
        self.assertEqual(body["dishes"][0], {k:vote[k] for k in ("recipe_id","revision_id")})
        self.assertIs(type(vote["half_units"]), int)
        self.assertGreater(vote["half_units"], 0)
        self.assertEqual(vote["half_units"]/2, 1.5)

    def test_versions(self):
        self.assertEqual(self.result["meal_id"], self.original["id"])
        self.assertGreater(self.result["version"], self.original["version"])
        self.assertEqual(self.conflict["status"], 409)
        self.assertEqual(self.conflict["code"], "VERSION_CONFLICT")
        self.assertEqual(self.conflict["resource_id"], self.original["id"])
        self.assertEqual(self.conflict["expected_version"], self.original["version"])
        self.assertEqual(self.conflict["current_version"], self.result["version"])
        self.assertEqual(len({m["request_id"] for m in self.meta} | {self.conflict["request_id"]}),3)

    def test_change(self):
        self.assertEqual(set(self.change), {"event_id","kind","object_type","object_id","object_version"})
        self.assertEqual(self.change["object_id"], self.result["meal_id"])
        self.assertEqual(self.change["object_version"], self.result["version"])
        self.assertEqual(self.change["object_type"], "meal")

    def test_schema(self):
        db = sqlite3.connect(":memory:")
        self.addCleanup(db.close)
        db.executescript((HERE.parent/"03-数据库设计"/"schema-v1.sql").read_text(encoding="utf8"))
        self.assertEqual(db.execute("PRAGMA user_version").fetchone()[0], 1)
        for table, keys in {
            "meal":"id row_version local_date slot_label booking_mode state",
            "vote":"half_units recipe_id revision_id",
            "menu":"id version_no meal_id",
            "request":"operation scope request_key input_digest result_ref expires_at",
            "event":"id object_type object_id object_version",
        }.items():
            cols = {c[1] for c in db.execute(f'PRAGMA table_info("{table}")')}
            self.assertFalse(set(keys.split()) - cols)

    def test_document(self):
        for link in re.findall(r"\]\(([^)]+)\)", DOC):
            if not urlsplit(link).scheme:
                self.assertTrue((HERE / link).is_file(),link)
        for table in re.findall(r"(?:^\|.*\n)+",DOC,re.M):
            self.assertEqual(len({row.count("|") for row in table.splitlines()}),1)


if __name__ == "__main__":
    unittest.main(verbosity=2)
