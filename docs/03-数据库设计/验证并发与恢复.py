"""2.4.5 并发验证。所有文件只在运行时创建的临时目录中，SQL 为业务写入示例。"""
import hashlib
from datetime import date
import sqlite3
import subprocess
import sys
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing, contextmanager
from pathlib import Path
from threading import Barrier
from uuid import uuid4

SCHEMA = Path(__file__).with_name("schema-v1.sql").read_text(encoding="utf8")


def connect(path, timeout=5):
    db = sqlite3.connect(path, timeout=timeout, isolation_level=None)
    db.execute("PRAGMA foreign_keys=ON")
    db.execute("PRAGMA recursive_triggers=ON")
    db.execute("PRAGMA synchronous=FULL")
    return db


@contextmanager
def write(db):
    db.execute("BEGIN IMMEDIATE")
    with db:
        yield


def one(db, sql, *values):
    return db.execute(sql, values).fetchone()[0]


def add(db, table, **values):
    # 表和列只取自本文件固定测试夹具。
    row = dict(id=uuid4().hex, created_at=1, updated_at=1)
    row.update(values)
    db.execute(f'INSERT INTO "{table}" ({",".join(row)}) VALUES ({",".join("?" for _ in row)})',
               list(row.values()))
    return row["id"]


def event(db, key, version, kind, request=None):
    add(db, "event", event_type=kind, object_type="meal", object_id=key,
        object_version=version, occurred_at=2, payload="{}", request_id=request)


def revision(db, number):
    key = f"r{number}"
    add(db, "revision", id=key, recipe_id="rice", category_id="food", member_id="lin",
        revision_no=number, name="米饭", category_label="主食", portion_mode="individual")
    add(db, "part", revision_id=key, position=1, purpose="ingredient", ingredient_text="大米",
        unit_id="g", unit_label="g", amount_scaled=100000 if number == 1 else 120000)
    db.execute("UPDATE revision SET sealed_at=2 WHERE id=?", (key,))


def vote(db, who, seen="r1", meal="d"):
    state, version = db.execute("SELECT state,row_version FROM meal WHERE id=?", (meal,)).fetchone()
    if state not in ("open", "confirmed"):
        return "closed"
    if one(db, """SELECT id FROM revision WHERE recipe_id='rice' AND sealed_at IS NOT NULL
                   ORDER BY revision_no DESC LIMIT 1""") != seen:
        return "recipe changed"
    add(db, "vote", member_id=who, meal_id=meal, recipe_id="rice", revision_id=seen, half_units=3)
    db.execute("UPDATE meal SET row_version=row_version+1 WHERE id=?", (meal,))
    event(db, meal, version+1, "vote")
    return "voted"


def confirm(db, who, expected=1, unsafe=False):
    if not unsafe and one(db, "SELECT row_version FROM meal WHERE id='d'") != expected:
        return "stale"
    number = one(db, "SELECT coalesce(max(version_no),0)+1 FROM menu WHERE meal_id='d'")
    db.execute("UPDATE menu SET deactivated_at=5 WHERE meal_id='d' AND deactivated_at IS NULL")
    key = add(db, "menu", meal_id="d", member_id=who, version_no=number, confirmed_at=3,
              chef_name=who, idea_text="炒饭" if who == "lin" else "煮粥")
    db.execute("UPDATE menu SET sealed_at=4 WHERE id=?", (key,))
    db.execute("UPDATE meal SET state='confirmed',row_version=row_version+1 WHERE id='d'")
    event(db, "d", number, "confirmed")
    return "confirmed"


def serve(db, expected=2):
    count = db.execute("""UPDATE meal SET state='serving',row_version=row_version+1
        WHERE id='d' AND state='confirmed' AND row_version=?""",(expected,)).rowcount
    if not count:
        return "review"
    menu = one(db, "SELECT id FROM menu WHERE meal_id='d' AND deactivated_at IS NULL")
    add(db, "service", meal_id="d", menu_id=menu, member_id="lin", started_at=6, planned_count=2)
    event(db, "d", expected+1, "served")
    return "served"


def buy(db, who, item="i", batch=None):
    if not db.execute("""UPDATE item SET status='bought',row_version=row_version+1
            WHERE id=? AND status='needed' AND row_version=1""", (item,)).rowcount:
        return "review"
    add(db, "purchase", member_id=who, item_id=item, actor_name=who, action="buy",
        previous_status="needed", next_status="bought", demand_id="need-"+item, batch_id=batch)
    return "bought"


def submit(db, note):
    digest = hashlib.sha256(note.encode()).hexdigest()
    result = db.execute("""SELECT input_digest,result_ref FROM request WHERE scope='lin'
        AND operation='vote' AND request_key='retry'""").fetchone()
    if result:
        return result[1] if result[0] == digest else "key conflict"
    request = add(db, "request", scope="lin", operation="vote", request_key="retry", input_digest=digest)
    result_id = add(db, "vote", member_id="lin", meal_id="d", recipe_id="rice",
                    revision_id="r1", half_units=2, note=note)
    db.execute("UPDATE meal SET row_version=row_version+1 WHERE id='d'")
    event(db, "d", 2, "vote", request)
    db.execute("UPDATE request SET state='done',result_ref=? WHERE id=?", (result_id, request))
    return result_id


class RaceTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="hejiali-test-")
        self.addCleanup(temp.cleanup)
        self.path = Path(temp.name) / "family.sqlite"
        self.db = connect(self.path)
        self.addCleanup(self.db.close)
        self.assertEqual(one(self.db, "PRAGMA journal_mode=WAL"), "wal")
        self.db.executescript(SCHEMA)
        with write(self.db):
            for who in ("lin", "yuan"):
                add(self.db, "account", id=who)
                add(self.db, "member", id=who, account_id=who, nickname=who)
                add(self.db, "role", member_id=who, role_key="chef")
            add(self.db, "schedule", id="family")
            add(self.db, "slot", id="s", schedule_id="family", label="晚餐", kind="dinner")
            add(self.db, "meal", id="d", slot_id="s", local_date="2026-12-16", slot_label="晚餐")
            add(self.db, "category", id="food", label="主食")
            add(self.db, "unit", id="g", symbol="g", dimension="mass", scale=1)
            add(self.db, "recipe", id="rice", member_id="lin")
            revision(self.db, 1)
            for item, name in [("i", "大米"), ("j", "鸡蛋")]:
                add(self.db, "item", id=item, kind="auto", meal_id="d", ingredient_text=name,
                    unit_group="mass", stage="confirmed", unit_id="g")
                add(self.db, "demand", id="need-"+item, item_id=item, version_no=1,
                    amount_scaled=100000, unit_label="g", change_reason="测试夹具")

    def tearDown(self):
        self.assertEqual(one(self.db, "PRAGMA integrity_check"), "ok")
        self.assertEqual(self.db.execute("PRAGMA foreign_key_check").fetchall(), [])

    def race(self, *jobs, snapshot="SELECT row_version FROM meal WHERE id='d'"):
        gate = Barrier(len(jobs), timeout=10)
        def worker(job):
            with closing(connect(self.path)) as db:
                before = db.execute(snapshot).fetchall()
                gate.wait()
                with write(db):
                    value = job(db)
                return before, value
        with ThreadPoolExecutor(max_workers=len(jobs)) as pool:
            results = list(pool.map(worker, jobs))
        self.assertTrue(all(r[0] == results[0][0] for r in results))
        return [r[1] for r in results]

    def count(self, table):
        return one(self.db, f'SELECT count(*) FROM "{table}"')

    def test_votes(self):
        result = self.race(lambda db: vote(db, "lin"), lambda db: vote(db, "yuan"))
        self.assertEqual(result, ["voted", "voted"])
        self.assertEqual(one(self.db, "SELECT sum(half_units) FROM vote"), 6)
        with self.assertRaises(sqlite3.IntegrityError), write(self.db):
            vote(self.db, "lin")
        self.assertEqual(self.count("vote"), 2)

    def test_no_version_check_control(self):
        # 对照组：唯一生效菜单约束依旧满足，但第二人会不知情地替换第一人的结果。
        self.race(lambda db: confirm(db, "lin", unsafe=True), lambda db: confirm(db, "yuan", unsafe=True))
        self.assertEqual(self.count("menu"), 2)
        self.assertEqual(self.count("event"), 2)
        self.assertEqual(one(self.db, "SELECT count(*) FROM menu WHERE deactivated_at IS NULL"), 1)

    def test_confirm(self):
        result = self.race(lambda db: confirm(db, "lin"), lambda db: confirm(db, "yuan"))
        self.assertCountEqual(result, ["stale", "confirmed"])
        self.assertEqual((self.count("menu"), self.count("event")), (1,1))

    def test_buy(self):
        result = self.race(lambda db: buy(db, "lin"), lambda db: buy(db, "yuan"),
                           snapshot="SELECT row_version,status FROM item WHERE id='i'")
        self.assertCountEqual(result, ["bought", "review"])
        self.assertEqual(self.count("purchase"), 1)
        self.assertEqual(one(self.db, "SELECT member_id FROM purchase"), ["lin","yuan"][result.index("bought")])

    def test_batch_rollback(self):
        add(self.db, "meal", id="other", slot_id="s", local_date="2026-12-17",
            slot_label="晚餐", state="confirmed")
        self.db.execute("UPDATE item SET meal_id='other',ingredient_text='大米' WHERE id='j'")
        with write(self.db):
            buy(self.db, "yuan", "j")
        with self.assertRaisesRegex(ValueError, "review"), write(self.db):
            add(self.db,"batch",id="b",member_id="lin",operation_key="bulk")
            for item in ("i", "j"):
                if buy(self.db, "lin", item, "b") == "review":
                    raise ValueError("review")
        self.assertEqual(self.count("purchase"), 1)
        self.assertEqual(self.count("batch"), 0)
        self.assertEqual(one(self.db, "SELECT status FROM item WHERE id='i'"), "needed")

    def test_serve_vote(self):
        with write(self.db):
            confirm(self.db, "lin")
        result = self.race(serve, lambda db: vote(db, "yuan"))
        self.assertIn(result, [["served", "closed"], ["review", "voted"]])
        self.assertEqual(self.count("service")+self.count("vote"), 1)

    def test_serve_both_orders(self):
        # 在并发竞速之外，固定先后顺序，确保两个分支都实际执行。
        with closing(connect(self.path)) as second:
            with write(self.db):
                confirm(self.db,"lin")
            with write(second):
                self.assertEqual(vote(second,"yuan"),"voted")
            with write(self.db):
                self.assertEqual(serve(self.db),"review")
            self.assertEqual(self.count("service"),0)
            with write(self.db):
                # 掌勺核对新票并明确决定不采纳，再按最新版本开饭。
                self.db.execute("UPDATE vote SET decision='skipped'")
                self.assertEqual(serve(self.db,3),"served")
            with write(second):
                self.assertEqual(vote(second,"lin"),"closed")
        self.assertEqual(self.count("vote"),1)
        self.assertEqual(self.count("service"),1)

    def test_recipe(self):
        result = self.race(lambda db: revision(db, 2), lambda db: vote(db, "lin"),
                           snapshot="SELECT max(revision_no) FROM revision")
        self.assertIn(result[1], ["recipe changed", "voted"])
        self.assertEqual(self.count("vote"), int(result[1] == "voted"))
        self.assertEqual(one(self.db, "SELECT count(*) FROM vote WHERE revision_id!='r1'"), 0)
        self.assertEqual(vote(self.db, "yuan"), "recipe changed")

    def test_recipe_after_order(self):
        with closing(connect(self.path)) as second:
            with write(self.db):
                vote(self.db,"lin")
            with write(second):
                revision(second,2)
            self.assertEqual(one(self.db, """SELECT amount_scaled FROM vote v
                JOIN part p ON v.revision_id=p.revision_id"""),100000)
            self.assertEqual(one(self.db,"SELECT amount_scaled FROM part WHERE revision_id='r2'"),120000)

    def test_retry(self):
        replies = self.race(*[lambda db: submit(db, "少盐") for _ in range(8)])
        self.assertEqual(set(replies), {one(self.db, "SELECT id FROM vote")})
        with write(self.db):
            self.assertEqual(submit(self.db, "少盐"), replies[0])
            self.assertEqual(submit(self.db, "改备注"), "key conflict")
        self.assertEqual([self.count(t) for t in ("request","vote","event")], [1,1,1])

    def test_rollback(self):
        with self.assertRaisesRegex(RuntimeError, "abort"), write(self.db):
            submit(self.db, "少盐")
            raise RuntimeError("abort")
        self.assertEqual([self.count(t) for t in ("request","vote","event")], [0,0,0])
        self.assertEqual(one(self.db, "SELECT row_version FROM meal WHERE id='d'"), 1)

    def test_busy(self):
        with closing(connect(self.path, timeout=0.02)) as second:
            with write(self.db):
                with self.assertRaises(sqlite3.OperationalError) as exc:
                    with write(second):
                        submit(second, "少盐")
                self.assertEqual(exc.exception.sqlite_errorcode, sqlite3.SQLITE_BUSY)
            with write(second):
                submit(second, "少盐")
        self.assertEqual(self.count("vote"), 1)

    def test_midnight(self):
        for key, day, mode in [("party","2026-12-16","special"), ("future","2026-12-22","daily")]:
            add(self.db, "meal", id=key, slot_id="s", local_date=day, slot_label="晚餐",
                booking_mode=mode, activity_name="生日" if mode=="special" else None)
        with write(self.db):
            vote(self.db, "lin")

        def roll(db, local_day=date(2026,12,17)):
            # 固定家庭本地午夜，仅处理该边界轮出的前一日晚餐。
            rows = db.execute("""SELECT id,state,row_version FROM meal WHERE booking_mode='daily'
                AND local_date < ? AND slot_id IN (SELECT id FROM slot WHERE kind='dinner')
                AND state IN ('open','confirmed','serving')""", (local_day.isoformat(),)).fetchall()
            for key,state,version in rows:
                end = "ended" if state=="serving" else "expired"
                db.execute("""UPDATE meal SET state=?,closed_at=10,close_reason='轮换',
                    row_version=row_version+1 WHERE id=?""", (end,key))
                if end=="ended":
                    db.execute("""UPDATE service SET ended_at=10 WHERE meal_id=?
                        AND ended_at IS NULL AND cancelled_at IS NULL""", (key,))
                db.execute("UPDATE item SET archived_at=10 WHERE meal_id=? AND archived_at IS NULL", (key,))
                add(db,"transition",meal_id=key,from_state=state,to_state=end,reason="轮换",occurred_at=10)
                event(db,key,version+1,end)
            return len(rows)

        self.assertEqual(roll(self.db, date(2026,12,16)), 0)
        self.assertCountEqual(self.race(roll,roll), [0,1])
        with closing(connect(self.path)) as other, write(other):
            self.assertEqual(roll(other), 0)
            self.assertEqual(vote(other,"yuan"), "closed")
        self.assertEqual(dict(self.db.execute("SELECT id,state FROM meal")),
                         {"d":"expired","party":"open","future":"open"})
        self.assertEqual(self.count("transition"), 1)
        self.assertEqual(self.count("vote"), 1)
        self.assertEqual(one(self.db,"SELECT count(*) FROM item WHERE archived_at IS NULL"), 0)

    def test_process_exit(self):
        # 子进程只执行本测试文件的示例写入，绕开正常关闭。父进程先关闭连接。
        self.db.close()
        for committed in (False,True):
            snippet = """
import os, runpy, sys
mod = runpy.run_path(sys.argv[1])
db = mod['connect'](sys.argv[2])
db.execute("BEGIN IMMEDIATE")
mod['submit'](db, "少盐")
if sys.argv[3]=="yes":
    db.commit()
os._exit(17)
"""
            result = subprocess.run([sys.executable, "-X", "utf8", "-c", snippet,
                                     str(Path(__file__).resolve()),str(self.path),
                                     "yes" if committed else "no"],timeout=20)
            self.assertEqual(result.returncode,17)
            with closing(connect(self.path)) as check:
                self.assertEqual(one(check,"PRAGMA integrity_check"), "ok")
                for name in ("request","vote","event"):
                    self.assertEqual(one(check,f"SELECT count(*) FROM {name}"),int(committed))
                self.assertEqual(one(check,"SELECT row_version FROM meal WHERE id='d'"), 1+int(committed))
        self.db = connect(self.path)
        self.addCleanup(self.db.close)
        with write(self.db):
            self.assertEqual(submit(self.db,"少盐"),one(self.db,"SELECT id FROM vote"))
        self.assertEqual(self.count("event"),1)
        self.assertEqual(one(self.db,"SELECT state FROM event"),"pending")


if __name__ == "__main__":
    unittest.main(verbosity=2)
