"""运行方式：python 验证约束.py。仅使用内存库，服务端尚未实现的规则通过示例函数演示。"""
import calendar
import sqlite3
import unittest
from datetime import datetime, timezone
from decimal import Decimal
from pathlib import Path

SQL = Path(__file__).with_name("schema-v1.sql").read_text(encoding="utf8")


def scaled(text):
    n = Decimal(text)
    if not n.is_finite() or n <= 0 or n.as_tuple().exponent < -3:
        raise ValueError("数量必须为正，最多三位小数")
    return int(n * 1000)


def deadline(start, months):
    year, month = divmod(start.year * 12 + start.month - 1 + months, 12)
    last_day = calendar.monthrange(year, month + 1)[1]
    return start.replace(year=year, month=month + 1, day=min(start.day, last_day))


class Rules(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(":memory:")
        self.addCleanup(self.db.close)
        self.db.executescript(SQL)
        self.add("account", "a", status="active")
        self.add("member", "m", account_id="a", nickname="小林")
        self.add("schedule", "family")
        self.add("slot", "s", schedule_id="family", label="晚餐", kind="dinner")
        self.meal = dict(slot_id="s", local_date="2026-12-16", slot_label="晚餐")
        self.add("meal", "d", **self.meal)

    def add(self, table, key, **values):
        row = dict(id=key, created_at=0, updated_at=0)
        row.update(values)
        cols = ", ".join(row)
        params = ", ".join("?" for _ in row)
        self.db.execute(f'INSERT INTO "{table}" ({cols}) VALUES ({params})', list(row.values()))

    def reject(self, *args, **kwargs):
        with self.assertRaises(sqlite3.IntegrityError):
            self.add(*args, **kwargs)

    def test_structure(self):
        tables = self.db.execute("SELECT name FROM sqlite_master WHERE type='table'").fetchall()
        self.assertEqual(len(tables), 48)
        self.assertEqual(sum(len(self.db.execute(f'PRAGMA foreign_key_list("{t}")').fetchall())
                             for t, in tables), 86)
        self.assertEqual(self.db.execute("PRAGMA foreign_key_check").fetchall(), [])
        self.assertEqual(self.db.execute("PRAGMA integrity_check").fetchone(), ("ok",))
        self.reject("role", "bad", member_id="unknown", role_key="chef")

    def test_names(self):
        common = dict(kind="auto", meal_id="d", stage="confirmed")
        self.add("item", "i", ingredient_text="番茄", unit_group="mass", **common)
        for n, raw in enumerate([" 番茄 ", "　番茄　", "\t番茄", "  "]):
            self.reject("item", str(n), ingredient_text=raw.strip(), unit_group="mass", **common)
        self.reject("item", "bad", ingredient_text=" 番茄 ", unit_group="mass", **common)
        self.add("item", "j", ingredient_text="番 茄", unit_group="mass", **common)
        self.add("item", "k", ingredient_text="西红柿", unit_group="mass", **common)
        self.add("item", "l", ingredient_text="番茄", unit_group="count", **common)
        self.add("item", "n", ingredient_text="番茄", unit_group="mass",
                 **dict(common, stage="pending"))

    def test_amount(self):
        self.assertEqual(scaled("100") + 1000 * scaled("0.2"), scaled("300"))
        for bad in ["0.0001", "1.2345", "0", "-2"]:
            with self.assertRaises(ValueError):
                scaled(bad)
        # 两个半份合计后再除以 2，禁止逐项截断。
        twice_total = sum(scaled("0.001") * half for half in (1, 1))
        self.assertEqual(twice_total, 2 * scaled("0.001"))
        self.add("unit", "u", symbol="g", scale=1, dimension="mass")
        self.add("item", "i", kind="custom")
        fields = dict(item_id="i", member_id="m", unit_id="u", name="糖")
        self.reject("custom", "bad", amount_scaled=1.25, **fields)
        self.add("custom", "good", amount_scaled=scaled("1.235"), **fields)

    def test_activities(self):
        self.reject("meal", "duplicate", **self.meal)
        for name in ["生日宴", "同学会"]:
            self.add("meal", name, booking_mode="special", activity_name=name, **self.meal)
        self.reject("meal", "empty", booking_mode="special", **self.meal)
        self.reject("meal", "timed", booking_mode="special", activity_name="宴会",
                    cutoff_at=9, **self.meal)
        self.add("slot", "c", schedule_id="family", label="下午茶", kind="custom")
        custom = dict(self.meal, slot_id="c", slot_label="下午茶")
        self.reject("meal", "tea", **custom)
        self.add("meal", "tea", cutoff_at=1000, **custom)

    def test_retention(self):
        self.add("settings", "system")
        self.add("admin", "manager", login_name="manager", auth_ref="example")
        self.add("file", "f", account_id="a", checksum="sample", size_bytes=32,
                 mime_type="image/jpeg", storage_state="ready", relative_path="sample.jpg")
        self.db.execute("UPDATE member SET file_id='f' WHERE id='m'")

        def upload(key, start):
            months, = self.db.execute("SELECT purchase_photo_months FROM settings").fetchone()
            end = deadline(start, months)
            self.add("photo", key, uploader_id="m", file_id="f", meal_id="d", created_at=int(start.timestamp()*1000),
                     expires_at=int(end.timestamp()*1000))
            return end

        start = datetime(2028, 2, 29, 12, tzinfo=timezone.utc)
        old = upload("before", start)
        self.assertEqual(old.date().isoformat(), "2029-02-28")
        self.db.execute("UPDATE settings SET purchase_photo_months=3,admin_id='manager'")
        new = upload("after", start.replace(month=3, day=31))
        self.assertEqual(new.date().isoformat(), "2028-06-30")
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("UPDATE photo SET expires_at=1 WHERE id='before'")
        self.assertEqual(self.db.execute("SELECT expires_at FROM photo WHERE id='before'").fetchone(),
                         (int(old.timestamp()*1000),))
        self.db.execute("UPDATE photo SET expired_at=expires_at WHERE id='after'")
        self.assertEqual(self.db.execute("SELECT file_id FROM member").fetchone(), ("f",))
        with self.assertRaises(sqlite3.IntegrityError):
            self.db.execute("DELETE FROM file WHERE id='f'")

    def test_binding_and_menu(self):
        for n in (1, 2):
            self.add("code", f"c{n}", purpose="replace", account_id="a", digest=str(n), expires_at=20)
        fields = dict(account_id="a", device_label="test", activated_at=1)
        self.add("binding", "one", code_id="c1", **fields)
        self.reject("binding", "two", code_id="c2", **fields)
        self.db.execute("UPDATE binding SET revoked_at=2 WHERE id='one'")
        self.add("binding", "two", code_id="c2", **fields)
        menu = dict(meal_id="d", member_id="m", confirmed_at=5, chef_name="小林", idea_text="炒饭")
        self.add("menu", "v1", version_no=1, **menu)
        self.db.execute("UPDATE menu SET sealed_at=5 WHERE id='v1'")
        self.reject("menu", "v2", version_no=2, **menu)
        self.db.execute("UPDATE menu SET deactivated_at=6 WHERE id='v1'")
        self.reject("menu", "reuse", version_no=1, **menu)
        self.add("menu", "v2", version_no=2, **menu)


if __name__ == "__main__":
    unittest.main(verbosity=2)
