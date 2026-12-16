"""2.4.7 升级演练：只在临时目录构造合成旧库，不接收线上路径。"""
from contextlib import closing
from pathlib import Path
import hashlib
import json
import runpy
import sqlite3
import tempfile
import unittest

HERE = Path(__file__).resolve().parent
storage = runpy.run_path(str(HERE / "验证存储与恢复.py"))
add, snapshot, restore, inspect_set, validate, verify, png, DAY = (
    storage[n] for n in ("add", "snapshot", "restore", "inspect_set", "validate", "verify", "png", "DAY"))
V1 = (HERE / "schema-v1.sql").read_text(encoding="utf8")
prefix, marker, changes = V1.partition("-- V001: 2.4.7")
verify(marker and changes.rstrip().endswith("COMMIT;"), "migration boundary")
V0 = prefix + "COMMIT;"
DELTA = changes.rsplit("COMMIT;", 1)[0]


def version(db):
    return db.execute("PRAGMA user_version").fetchone()[0]


def structure(db):
    return db.execute("""SELECT type,name,tbl_name,sql FROM sqlite_schema
        WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name""").fetchall()


def reference(script):
    with closing(sqlite3.connect(":memory:")) as db:
        db.executescript(script)
        return structure(db)


KNOWN = {0: reference(V0), 1: reference(V1)}


def verify_known(db):
    v = version(db)
    verify(v in KNOWN, "unsupported version")
    verify(structure(db) == KNOWN[v], "unexpected structure")
    validate(db)
    return v


def migrate_copy(db, fault=False):
    """仅对脱离在线写入的恢复副本运行。executescript 之前不得有打开的事务。"""
    verify(not db.in_transaction, "active transaction")
    if verify_known(db) == 1:
        return
    try:
        db.executescript("PRAGMA foreign_keys=ON; PRAGMA recursive_triggers=ON; BEGIN IMMEDIATE;" + DELTA)
        verify(db.in_transaction, "migration prematurely committed")
        if fault:
            raise RuntimeError("simulated fault before commit")
        verify(verify_known(db) == 1, "wrong result version")
        db.commit()
    except Exception:
        db.rollback()
        raise


def switch(root, name):
    # 仅演练同一临时目录中服务停止时的代际选择，旧目录不改名。
    tmp = root / "current.tmp"
    tmp.write_text(name, encoding="utf8")
    tmp.replace(root / "current")


def rehearse(root, fault=None):
    old = (root / "current").read_text(encoding="utf8")
    live = root / old
    with closing(sqlite3.connect(live / "family.sqlite")) as db:
        if verify_known(db) == 1:
            return None
        folder = snapshot(db, live, root / "vault", DAY)
    if fault == "bad_backup":
        (folder / "family.sqlite").write_bytes(b"corrupt fixture")
    inspect_set(folder)
    candidate = root / ("candidate-" + folder.name)
    restore(folder, candidate, DAY)
    with closing(sqlite3.connect(candidate / "family.sqlite")) as copy:
        migrate_copy(copy, fault == "sql")
    with closing(sqlite3.connect(candidate / "family.sqlite")) as copy:
        verify(verify_known(copy) == 1, "candidate not ready")
    switch(root, candidate.name)
    try:
        if fault == "startup":
            raise RuntimeError("simulated startup failure")
        with closing(sqlite3.connect(candidate / "family.sqlite")) as reopened:
            verify(verify_known(reopened) == 1, "failed read-only window")
    except Exception:
        switch(root, old)
        raise
    return folder


class MigrationTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory(prefix="hejiali-schema-")
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name).resolve()
        live = self.root / "old"
        live.mkdir()
        switch(self.root, "old")
        data = png((7, 40, 71))
        self.sha = hashlib.sha256(data).hexdigest()
        path = storage["object_path"](live, self.sha)
        path.parent.mkdir(parents=True)
        path.write_bytes(data)
        with closing(self.open_current()) as db:
            db.executescript(V0)
            with db:
                add(db,"account","a")
                add(db,"member","m",account_id="a",nickname="小林")
                add(db,"settings","system",purchase_photo_months=6)
                add(db,"schedule","family")
                add(db,"slot","s",schedule_id="family",kind="dinner",label="晚餐")
                add(db,"meal","d",slot_id="s",local_date="2026-12-16",slot_label="晚餐",state="confirmed")
                add(db,"menu","v",meal_id="d",member_id="m",version_no=1,confirmed_at=1,
                    chef_name="小林",idea_text="烩饭")
                db.execute("UPDATE menu SET sealed_at=1")
                add(db,"file","f",account_id="a",relative_path=path.relative_to(live).as_posix(),
                    checksum=self.sha,size_bytes=len(data),mime_type="image/png",storage_state="ready")
                add(db,"photo","p",file_id="f",meal_id="d",expires_at=3*DAY)
                add(db,"backup","previous",kind="backup",snapshot_key="yesterday",schema_version="0",state="done")

    def open_current(self):
        path = self.root / (self.root / "current").read_text(encoding="utf8") / "family.sqlite"
        db = sqlite3.connect(path)
        db.execute("PRAGMA foreign_keys=ON")
        return db

    def assert_old(self):
        self.assertEqual((self.root/"current").read_text(encoding="utf8"), "old")
        with closing(self.open_current()) as db:
            self.assertEqual(verify_known(db), 0)
            self.assertEqual(db.execute("SELECT idea_text FROM menu").fetchone(), ("烩饭",))
            self.assertEqual(storage["digest"](storage["object_path"](self.root/"old",self.sha)),self.sha)

    def test_upgrade_and_restore_backup(self):
        folder = rehearse(self.root)
        self.assertEqual(inspect_set(folder)["schema_version"],0)
        with closing(self.open_current()) as db:
            self.assertEqual(verify_known(db),1)
            self.assertEqual(db.execute("SELECT purchase_photo_months,backup_minute,backup_days FROM settings").fetchone(),(6,180,7))
            self.assertEqual(db.execute("SELECT uploader_id,expires_at FROM photo").fetchone(),(None,3*DAY))
            self.assertEqual(db.execute("SELECT trigger_source FROM backup").fetchone(),("unknown",))
            self.assertEqual(db.execute("SELECT chef_name,idea_text FROM menu").fetchone(),("小林","烩饭"))
            with self.assertRaises(sqlite3.IntegrityError):
                db.execute("UPDATE menu SET chef_name='其他人'")
        active = self.root / (self.root/"current").read_text(encoding="utf8")
        self.assertEqual(storage["digest"](storage["object_path"](active,self.sha)),self.sha)
        target = self.root / "restored"
        restore(folder,target,DAY)
        with closing(sqlite3.connect(target/"family.sqlite")) as old:
            self.assertEqual(verify_known(old),0)
            self.assertEqual(old.execute("SELECT count(*) FROM photo").fetchone(),(1,))

    def test_repeat(self):
        rehearse(self.root)
        self.assertIsNone(rehearse(self.root))
        self.assertEqual(len(list((self.root/"vault"/"sets").iterdir())),1)

    def test_partial_sql(self):
        with self.assertRaisesRegex(RuntimeError,"before commit"):
            rehearse(self.root,"sql")
        self.assert_old()
        with closing(sqlite3.connect(next(self.root.glob("candidate-*/family.sqlite")))) as copy:
            self.assertEqual(verify_known(copy),0)
        self.assertIsNotNone(rehearse(self.root))

    def test_switch_back(self):
        with self.assertRaisesRegex(RuntimeError,"startup failure"):
            rehearse(self.root,"startup")
        self.assert_old()

    def test_bad_backup(self):
        with self.assertRaisesRegex(ValueError,"snapshot mismatch"):
            rehearse(self.root,"bad_backup")
        self.assert_old()
        self.assertFalse(list(self.root.glob("candidate-*")))

    def test_unknown_or_drift(self):
        for sql in ("PRAGMA user_version=2","ALTER TABLE meal ADD COLUMN surprise INTEGER"):
            with self.subTest(sql=sql), closing(sqlite3.connect(":memory:")) as db:
                db.executescript(V0 + sql)
                before = structure(db), version(db)
                with self.assertRaises(ValueError):
                    migrate_copy(db)
                self.assertEqual((structure(db),version(db)),before)

    def test_legacy_manifest(self):
        with closing(self.open_current()) as db:
            folder = snapshot(db, self.root/"old", self.root/"vault", DAY)
        path = folder/"manifest.json"
        data = json.loads(path.read_text(encoding="utf8"))
        del data["schema_version"]
        path.write_text(json.dumps(data), encoding="utf8")
        restore(folder,self.root/"legacy",DAY)
        with closing(sqlite3.connect(self.root/"legacy"/"family.sqlite")) as db:
            migrate_copy(db)
            self.assertEqual(verify_known(db),1)
        data["schema_version"] = 1
        path.write_text(json.dumps(data), encoding="utf8")
        with self.assertRaisesRegex(ValueError,"version mismatch"):
            inspect_set(folder)

    def test_uploader_and_task(self):
        rehearse(self.root)
        with closing(self.open_current()) as db:
            add(db,"account","b")
            add(db,"member","second",account_id="b",nickname="阿远")
            with self.assertRaises(sqlite3.IntegrityError):
                add(db,"photo","missing",file_id="f",meal_id="d",expires_at=4*DAY)
            add(db,"photo","p2",file_id="f",meal_id="d",expires_at=4*DAY,uploader_id="second")
            self.assertEqual(db.execute("SELECT uploader_id FROM photo WHERE id='p2'").fetchone(),("second",))
            with self.assertRaises(sqlite3.IntegrityError):
                db.execute("UPDATE photo SET uploader_id='m' WHERE id='p2'")
            fields = dict(kind="backup",snapshot_key="upgrade",schema_version="1",state="failed")
            with self.assertRaises(sqlite3.IntegrityError):
                add(db,"backup","invalid",**fields)
            add(db,"backup","ok",trigger_source="upgrade",failure_reason="test",**fields)
            for clause in ["backup_minute=1440","backup_days=0"]:
                with self.assertRaises(sqlite3.IntegrityError):
                    db.execute("UPDATE settings SET "+clause)


if __name__ == "__main__":
    unittest.main(verbosity=2)
