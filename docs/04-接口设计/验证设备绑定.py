"""2.5.2 设计演练。仅使用内存库和虚构摘要，不实现登录服务。"""
from pathlib import Path
import sqlite3
import unittest

SCHEMA = Path(__file__).resolve().parents[1] / "03-数据库设计" / "schema-v1.sql"


class BindingTests(unittest.TestCase):
    def setUp(self):
        self.db = sqlite3.connect(":memory:")
        self.addCleanup(self.db.close)
        self.run_sql = self.db.execute
        self.db.executescript(SCHEMA.read_text(encoding="utf8"))
        self.db.executescript("""
            INSERT INTO account(id,created_at,updated_at) VALUES('a',1,1);
            INSERT INTO member(id,created_at,updated_at,account_id,nickname)
                VALUES('m',1,1,'a','样例');
            INSERT INTO code(id,created_at,updated_at,account_id,purpose,digest,expires_at,used_at)
                VALUES('c1',1,1,NULL,'register','d1',10,2),
                      ('c2',3,3,'a','replace','d2',10,NULL),
                      ('c3',3,3,NULL,'register','d3',10,NULL);
            INSERT INTO binding(id,created_at,updated_at,account_id,code_id,device_label,activated_at)
                VALUES('old',2,2,'a','c1','old',2);
            INSERT INTO session(id,created_at,updated_at,binding_id,token_digest,expires_at)
                VALUES('s',2,2,'old','t1',20);
            INSERT INTO channel(id,created_at,updated_at,binding_id,provider,endpoint_secret)
                VALUES('p',2,2,'old','demo','dummy');
        """)

    def active(self):
        return self.run_sql("""SELECT m.id,b.id FROM member m
            JOIN account a ON a.id=m.account_id JOIN binding b ON b.account_id=a.id
            JOIN session s ON s.binding_id=b.id WHERE a.status='active'
            AND b.revoked_at IS NULL AND s.revoked_at IS NULL AND s.expires_at>5""").fetchall()

    def revoke(self, binding_id, now=5):
        for table, field in (("binding","revoked_at"), ("session","revoked_at"),
                             ("channel","disabled_at")):
            key = "id" if table == "binding" else "binding_id"
            self.run_sql(f"UPDATE {table} SET {field}=? WHERE {field} IS NULL AND {key}=?",
                         (now,binding_id,))

    def replace(self, code="c2", now=5, fail=False):
        with self.db:
            changed = self.run_sql("""UPDATE code SET used_at=? WHERE id=? AND purpose='replace' AND account_id='a'
                AND expires_at>? AND used_at IS NULL AND revoked_at IS NULL
                AND account_id IN (SELECT id FROM account WHERE status='active')""",
                (now,code,now))
            if changed.rowcount != 1:
                raise ValueError("CODE_UNAVAILABLE")
            self.revoke("old")
            self.run_sql("""INSERT INTO binding(id,created_at,updated_at,account_id,code_id,
                device_label,activated_at) VALUES('new',5,5,'a',?,'new',5)""",(code,))
            self.run_sql("""INSERT INTO session(id,created_at,updated_at,binding_id,
                token_digest,expires_at) VALUES('s2',5,5,'new',?,20)""",("t1" if fail else "t2",))

    def test_replace_once(self):
        self.replace()
        with self.assertRaises(ValueError):
            self.replace()
        self.assertEqual(self.active(), [("m","new")])
        self.assertEqual(self.run_sql("SELECT disabled_at FROM channel").fetchone(), (5,))

    def test_other_member_unchanged(self):
        self.db.executescript("""
            INSERT INTO account(id,created_at,updated_at) VALUES('b',1,1);
            INSERT INTO member(id,created_at,updated_at,account_id,nickname)
                VALUES('n',1,1,'b','其他成员');
            UPDATE code SET used_at=4 WHERE id='c3';
            INSERT INTO binding(id,created_at,updated_at,account_id,code_id,device_label,activated_at)
                VALUES('other',4,4,'b','c3','other',4);
            INSERT INTO session(id,created_at,updated_at,binding_id,token_digest,expires_at)
                VALUES('s3',4,4,'other','t3',20);
        """)
        self.replace()
        self.assertCountEqual(self.active(), [("m","new"), ("n","other")])

    def test_rollback(self):
        with self.assertRaises(sqlite3.IntegrityError):
            self.replace(fail=True)
        self.assertEqual(self.active(), [("m","old")])
        self.assertEqual(self.run_sql("SELECT disabled_at FROM channel").fetchone(), (None,))
        self.replace()
        self.assertEqual(self.active(), [("m","new")])

    def test_wrong_purpose_and_expiry(self):
        for code, now in (("c3",5), ("c2",10), ("c2",11)):
            with self.assertRaises(ValueError):
                self.replace(code,now)
        self.assertEqual(self.active(), [("m","old")])

    def test_disabled(self):
        with self.db:
            self.run_sql("UPDATE account SET status='disabled'")
        with self.assertRaises(ValueError):
            self.replace()
        self.assertEqual(self.active(), [])

    def candidates(self, now):
        rows = self.run_sql("""SELECT a.id,b.id,s.id,s.token_digest,s.expires_at
            FROM account a JOIN binding b ON b.account_id=a.id
            JOIN session s ON s.binding_id=b.id
            WHERE a.status='active' AND b.revoked_at IS NULL
              AND s.revoked_at IS NULL AND s.expires_at>?""", (now,))
        return {tuple(row[:4]): row[4] for row in rows}

    def review(self, latest, approved, now=5):
        # latest 仅由可信、完整的最后在线库生成，无法取得时传 None。
        with self.db:
            self.run_sql("UPDATE code SET revoked_at=? WHERE used_at IS NULL", (now,))
            self.run_sql("UPDATE channel SET disabled_at=? WHERE disabled_at IS NULL", (now,))
            keep = set()
            for key, expiry in self.candidates(now).items():
                until = min(expiry, (latest or {}).get(key, 0))
                if key[1] in approved and until > now:
                    keep.add(key[1])
                    self.run_sql("UPDATE session SET expires_at=? WHERE id=?", (until,key[2]))
                else:
                    self.run_sql("UPDATE session SET revoked_at=? WHERE id=?", (now,key[2]))
            for (bid,) in self.run_sql("SELECT id FROM binding WHERE revoked_at IS NULL").fetchall():
                if bid not in keep:
                    self.revoke(bid, now)
            self.run_sql("UPDATE session SET revoked_at=? WHERE expires_at<=? AND revoked_at IS NULL",
                         (now,now))
        self.assertEqual(self.run_sql("PRAGMA foreign_key_check").fetchall(), [])

    def test_review_keep(self):
        latest = {key: 15 for key in self.candidates(5)}
        self.review(latest, {"old"})
        self.assertEqual(self.active(), [("m","old")])
        self.assertEqual(self.run_sql("SELECT expires_at FROM session").fetchone(), (15,))
        self.assertEqual(self.run_sql("SELECT disabled_at FROM channel").fetchone(), (5,))
        with self.assertRaises(ValueError):
            self.replace()

    def test_review_default_deny(self):
        self.review(self.candidates(5), set())
        self.assertEqual(self.active(), [])

    def test_review_missing_evidence(self):
        self.review(None, {"old"})
        self.assertEqual(self.active(), [])

    def test_review_expired(self):
        self.review(self.candidates(5), {"old"}, now=20)
        self.assertEqual(self.active(), [])

    def test_review_replaced_after_backup(self):
        snapshot = sqlite3.connect(":memory:")
        self.addCleanup(snapshot.close)
        self.db.backup(snapshot)
        self.replace()
        latest = self.candidates(5)
        snapshot.backup(self.db)
        self.assertEqual(self.active(), [("m","old")])
        self.review(latest, {"old"})
        self.assertEqual(self.active(), [])

    def test_review_mismatch(self):
        self.review({("a","old","s","different"):20}, {"old"})
        self.assertEqual(self.active(), [])


if __name__ == "__main__":
    unittest.main(verbosity=2)
