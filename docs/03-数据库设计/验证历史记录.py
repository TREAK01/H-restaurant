"""阶段 2.4.4。只在 SQLite 内存中演示历史追溯，并探测现有草案的保护范围。"""
import sqlite3
import unittest
from pathlib import Path

SQL = Path(__file__).with_name("schema-v1.sql").read_text(encoding="utf8")


BASE = SQL.split("-- 2.4.4 历史保护")[0] + "COMMIT;"


class History(unittest.TestCase):
    protected = True

    def add(self, table, key, **fields):
        row = dict(id=key, created_at=0, updated_at=0)
        row.update(fields)
        self.db.execute(f'INSERT INTO "{table}" ({",".join(row)}) VALUES ({",".join("?" for _ in row)})',
                        list(row.values()))

    def setUp(self):
        self.fixture()

    def fixture(self):
        self.db = sqlite3.connect(":memory:")
        self.addCleanup(self.db.close)
        self.db.executescript(SQL if self.protected else BASE)
        self.run_sql = self.db.execute
        self.add("account", "a")
        self.add("member", "m", account_id="a", nickname="小林")
        self.add("schedule", "family")
        self.add("slot", "s", schedule_id="family", label="晚餐", kind="dinner")
        self.add("meal", "d", slot_id="s", local_date="2026-12-16", slot_label="晚餐", state="confirmed")
        self.add("category", "c", label="主食")
        self.add("unit", "g", symbol="g", dimension="mass", scale=1)
        self.add("recipe", "r", member_id="m")
        self.recipe(1, 100)
        self.menu(1, "r1")
        self.db.commit()

    def recipe(self, version, grams):
        self.add("revision", f"r{version}", recipe_id="r", category_id="c", member_id="m",
                 revision_no=version, name="米饭", category_label="主食", portion_mode="individual")
        self.add("part", f"p{version}", revision_id=f"r{version}", unit_id="g", position=1,
                 ingredient_text="大米", purpose="ingredient", amount_scaled=grams*1000, unit_label="g")

        if self.protected:
            self.run_sql("UPDATE revision SET sealed_at=? WHERE id=?", (version, f"r{version}"))

    def menu(self, version, revision):
        self.add("menu", f"v{version}", meal_id="d", member_id="m", version_no=version,
                 confirmed_at=version, chef_name="小林")
        self.add("dish", f"d{version}", menu_id=f"v{version}", revision_id=revision, position=1)

        if self.protected:
            self.run_sql("UPDATE menu SET sealed_at=? WHERE id=?", (version, f"v{version}"))

    def test_recipe_restore(self):
        self.recipe(2, 120)
        self.run_sql("UPDATE recipe SET retired_at=2 WHERE id='r'")
        self.run_sql("UPDATE recipe SET retired_at=NULL WHERE id='r'")
        old = self.run_sql("SELECT amount_scaled FROM part WHERE revision_id='r1'").fetchone()[0]
        self.recipe(3, old // 1000)
        self.assertEqual(self.run_sql("""
            SELECT revision_no, amount_scaled FROM revision r JOIN part p ON p.revision_id=r.id
            ORDER BY revision_no""").fetchall(), [(1,100000), (2,120000), (3,100000)])
        self.assertEqual(self.run_sql("SELECT revision_id FROM dish WHERE menu_id='v1'").fetchone(), ("r1",))
        with self.assertRaises(sqlite3.IntegrityError):
            self.run_sql("DELETE FROM revision WHERE id='r1'")

    def test_menu_transaction(self):
        self.recipe(2, 120)
        self.db.commit()
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.run_sql("UPDATE menu SET deactivated_at=2 WHERE id='v1'")
            self.menu(2, "missing")
        self.assertEqual(self.run_sql("SELECT version_no FROM menu WHERE deactivated_at IS NULL").fetchall(), [(1,)])
        with self.db:
            self.run_sql("UPDATE menu SET deactivated_at=2 WHERE id='v1'")
            self.menu(2, "r2")
        self.assertEqual(self.run_sql("""
            SELECT m.version_no,p.amount_scaled FROM menu m JOIN dish d ON d.menu_id=m.id
            JOIN part p ON p.revision_id=d.revision_id ORDER BY m.version_no""").fetchall(),
            [(1,100000), (2,120000)])

    def test_member_and_serving(self):
        self.add("service","serve",meal_id="d",menu_id="v1",member_id="m",started_at=10,planned_count=1)
        self.add("plan","plan",service_id="serve",dish_id="d1",batch_no=0,planned_count=1,total_half_units=3)
        self.add("portion","one",plan_id="plan",member_id="m",display_name="小林",half_units=3,note="少盐")
        self.add("attendance","att",meal_id="d",member_id="m",planned="home",actual="away")
        self.run_sql("UPDATE member SET nickname='林林',updated_at=15 WHERE id='m'")
        self.run_sql("UPDATE account SET status='disabled',disabled_at=20 WHERE id='a'")
        self.assertEqual(self.run_sql("""
            SELECT m.nickname,p.display_name,p.half_units,p.note,t.actual FROM portion p
            JOIN member m ON p.member_id=m.id JOIN attendance t ON t.member_id=m.id
            WHERE t.meal_id='d'""").fetchone(),("林林","小林",3,"少盐","away"))
        self.assertEqual(self.run_sql("SELECT chef_name FROM menu").fetchone(),("小林",))

    def test_purchase_photo(self):
        self.add("item","i",kind="auto",meal_id="d",ingredient_text="大米",unit_group="mass",stage="confirmed")
        for v,grams in [(1,250),(2,100)]:
            self.add("demand",f"n{v}",item_id="i",version_no=v,amount_scaled=grams*1000,
                     unit_label="g",change_reason="点菜调整")
        self.add("purchase","first",item_id="i",member_id="m",demand_id="n1",actor_name="小林",
                 action="buy",previous_status="needed",next_status="bought")
        self.add("account","a2")
        self.add("member","m2",account_id="a2",nickname="阿远")
        self.add("purchase","fix",item_id="i",member_id="m2",demand_id="n2",actor_name="阿远",
                 action="correct",previous_status="bought",next_status="available",corrects_id="first")
        self.add("file","f",account_id="a",checksum="sample",size_bytes=32,mime_type="image/jpeg",
                 storage_state="removed",removed_at=20)
        self.add("photo","pic",uploader_id="m",file_id="f",item_id="i",expires_at=15,expired_at=20)
        self.assertEqual(self.run_sql("""
            SELECT a.actor_name,n.amount_scaled,b.actor_name,b.next_status,f.storage_state
            FROM purchase b JOIN purchase a ON b.corrects_id=a.id JOIN demand n ON a.demand_id=n.id
            JOIN photo p ON p.item_id=b.item_id JOIN file f ON f.id=p.file_id
            WHERE b.id='fix'""").fetchone(), ("小林",250000,"阿远","available","removed"))

        with self.assertRaises(sqlite3.IntegrityError):
            self.run_sql("UPDATE purchase SET actor_name='其他人' WHERE id='first'")
        with self.assertRaises(sqlite3.IntegrityError):
            self.run_sql("DELETE FROM demand WHERE id='n2'")

    def test_idea_and_empty(self):
        self.run_sql("UPDATE menu SET deactivated_at=3 WHERE id='v1'")
        self.add("menu","v2",meal_id="d",member_id="m",version_no=2,confirmed_at=4,chef_name="小林")
        with self.assertRaises(sqlite3.IntegrityError):
            self.run_sql("UPDATE menu SET sealed_at=4 WHERE id='v2'")
        self.run_sql("UPDATE menu SET idea_text='用剩饭炒饭',sealed_at=4 WHERE id='v2'")
        self.run_sql("UPDATE menu SET deactivated_at=5 WHERE id='v2'")
        with self.assertRaises(sqlite3.IntegrityError):
            self.run_sql("UPDATE menu SET deactivated_at=NULL WHERE id='v2'")

    def test_name_history(self):
        self.run_sql("UPDATE member SET nickname='林林',updated_at=20 WHERE id='m'")
        self.run_sql("UPDATE member SET nickname='小林',updated_at=30 WHERE id='m'")
        self.run_sql("UPDATE account SET status='disabled',disabled_at=40 WHERE id='a'")
        for at, expected in [(19,"小林"), (20,"林林"), (29,"林林"), (30,"小林")]:
            row = self.run_sql("""SELECT nickname,disabled FROM name_period
                WHERE member_id='m' AND valid_from<=? AND (valid_until IS NULL OR valid_until>?)""",
                (at,at)).fetchall()
            self.assertEqual(row, [(expected,1)])
        with self.assertRaises(sqlite3.IntegrityError):
            self.run_sql("UPDATE member SET nickname='同刻改名' WHERE id='m'")
        with self.assertRaises(sqlite3.IntegrityError):
            self.run_sql("DELETE FROM member_name")

    def test_expired_and_custom_history(self):
        self.add("meal","unused",slot_id="s",local_date="2026-12-15",slot_label="晚餐",
                 state="expired",closed_at=1,close_reason="轮换")
        self.add("unit","u",symbol="瓶",dimension="custom",scale=1)
        self.add("item","i",kind="custom")
        self.add("custom","o",item_id="i",member_id="m",unit_id="u",name="酱油",
                 amount_scaled=1000,archive_reason="已过期")
        with self.assertRaises(sqlite3.IntegrityError):
            self.run_sql("DELETE FROM meal WHERE id='unused'")
        with self.assertRaises(sqlite3.IntegrityError):
            self.run_sql("DELETE FROM custom WHERE id='o'")

    def test_probe_protection(self):
        for protected in (False, True):
            with self.subTest(protected=protected):
                self.protected = protected
                self.fixture()
                self.check_guards()

    def check_guards(self):
        # 此处报告数据库本身允许的操作，服务端未实现。每次探测后回滚。
        cases = {
            "原地改写已确认配方": "UPDATE part SET amount_scaled=999 WHERE id='p1'",
            "向已确认配方追加原料": """INSERT INTO part(id,created_at,updated_at,revision_id,position,
                ingredient_text,purpose) VALUES('extra',1,1,'r1',2,'盐','seasoning')""",
            "改写已确认菜单署名": "UPDATE menu SET chef_name='他人' WHERE id='v1'",
            "移除已确认菜单的唯一菜品": "DELETE FROM dish WHERE id='d1'",
        }
        blocked = []
        for name,statement in cases.items():
            self.run_sql("SAVEPOINT probe")
            try:
                self.run_sql(statement)
            except sqlite3.IntegrityError:
                blocked.append(name)
            else:
                if self.protected:
                    self.fail(f"缺少保护：{name}")
            finally:
                self.run_sql("ROLLBACK TO probe")
                self.run_sql("RELEASE probe")
        print("含增量" if self.protected else "原草案", "拦截", len(blocked), "/", len(cases))
        self.assertEqual(self.run_sql("PRAGMA foreign_key_check").fetchall(), [])
        self.assertEqual(self.run_sql("SELECT amount_scaled FROM part").fetchall(), [(100000,)])


if __name__ == "__main__":
    unittest.main(verbosity=2)
