"""2.4.6 文件备份验证。仅在测试创建的临时目录内运行，不是部署或清理工具。"""
from contextlib import closing
from datetime import datetime, timedelta
from io import BytesIO
import hashlib
import json
from pathlib import Path
import re
import shutil
import sqlite3
import struct
import tempfile
import unittest
import uuid
import zlib

SQL = Path(__file__).with_name("schema-v1.sql").read_text(encoding="utf8")
DAY = 86400000


def png(rgb):
    """生成 1×1 PNG 作为合成测试夹具，不读取家庭图片。"""
    def chunk(key, data):
        return struct.pack(">I", len(data)) + key + data + struct.pack(">I", zlib.crc32(key + data))
    return (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">2I5B", 1, 1, 8, 2, 0, 0, 0))
            + chunk(b"IDAT", zlib.compress(b"\0" + bytes(rgb))) + chunk(b"IEND", b""))


def digest(path):
    with path.open("rb") as stream:
        return hashlib.file_digest(stream, "sha256").hexdigest()


def verify(condition, message):
    if not condition:
        raise ValueError(message)


def add(db, table, key, **fields):
    row = dict(id=key, created_at=0, updated_at=0, **fields)
    db.execute(f'INSERT INTO "{table}" ({",".join(row)}) VALUES ({",".join("?" for _ in row)})',
               list(row.values()))


def object_path(root, key):
    verify(re.fullmatch("[0-9a-f]{64}", key), "invalid digest")
    return root / "objects" / key[:2] / key


def validate(db):
    verify(db.execute("PRAGMA integrity_check").fetchall() == [("ok",)], "database")
    verify(not db.execute("PRAGMA foreign_key_check").fetchall(), "foreign keys")


def required(db, now):
    rows = db.execute("""
        WITH wanted(id) AS (
            SELECT file_id FROM revision WHERE file_id IS NOT NULL AND sealed_at IS NOT NULL
            UNION SELECT file_id FROM member WHERE file_id IS NOT NULL
            UNION SELECT file_id FROM photo WHERE expired_at IS NULL AND expires_at>?
        )
        SELECT f.id,f.relative_path,f.checksum,f.size_bytes,f.storage_state
        FROM wanted JOIN file f USING(id) ORDER BY f.id""", (now,))
    files = {}
    for key, path, sha, size, state in rows:
        verify(state == "ready" and path == object_path(Path("."),sha).as_posix(), "unavailable reference")
        files[key] = [sha, size]
    return files


def check_file(path, sha, size):
    verify(path.is_file() and path.stat().st_size == size and digest(path) == sha, "object mismatch")


def save_blob(source, dest, sha, size):
    if not dest.exists():
        dest.parent.mkdir(parents=True, exist_ok=True)
        tmp = dest.with_suffix(".partial")
        shutil.copyfile(source, tmp)
        check_file(tmp, sha, size)
        tmp.replace(dest)
    check_file(dest, sha, size)


def snapshot(db, live, vault, now, after_db=None, interrupt=False):
    # 测试假定单个备份任务且备份期间不回收文件。发布仅靠同目录重命名。
    key = uuid.uuid4().hex
    work = vault / "sets" / (key + ".partial")
    work.mkdir(parents=True)
    sql = work / "family.sqlite"
    with closing(sqlite3.connect(sql)) as copy:
        db.backup(copy)
        copy.execute("PRAGMA journal_mode=DELETE")
        validate(copy)
        files = required(copy, now)
        version = copy.execute("PRAGMA user_version").fetchone()[0]
    if after_db:
        after_db()
    for sha, size in files.values():
        source = object_path(live, sha)
        check_file(source, sha, size)
        save_blob(source, object_path(vault, sha), sha, size)
    manifest = {"format": 1, "schema_version": version, "taken": now, "database": digest(sql), "files": files}
    (work / "manifest.json").write_text(json.dumps(manifest, sort_keys=True), encoding="utf8")
    if interrupt:
        raise InterruptedError("before publish")
    return work.rename(work.with_name(key))


def inspect_set(folder):
    verify(re.fullmatch("[0-9a-f]{32}", folder.name), "unpublished")
    info = json.loads((folder / "manifest.json").read_text(encoding="utf8"))
    sql = folder / "family.sqlite"
    verify(info["format"] == 1 and digest(sql) == info["database"], "snapshot mismatch")
    with closing(sqlite3.connect(sql.as_uri() + "?mode=ro", uri=True)) as db:
        validate(db)
        version = db.execute("PRAGMA user_version").fetchone()[0]
        verify(version in (0,1) and version == info.get("schema_version", 0), "version mismatch")
        verify(required(db, info["taken"]) == info["files"], "manifest mismatch")
    for sha, size in info["files"].values():
        check_file(object_path(folder.parent.parent, sha), sha, size)
    return info


def restore(folder, target, now):
    # 只重建到全新目录，不切换线上服务。
    info = inspect_set(folder)
    verify(now >= info["taken"], "clock")
    target.mkdir(exist_ok=False)
    sql = target / "family.sqlite"
    shutil.copyfile(folder / "family.sqlite", sql)
    verify(digest(sql) == info["database"], "copy mismatch")
    with closing(sqlite3.connect(sql)) as db:
        db.execute("PRAGMA foreign_keys=ON")
        with db:
            db.execute("UPDATE photo SET expired_at=? WHERE expired_at IS NULL AND expires_at<=?", (now,now))
            keep = required(db, now)
            for sha, size in keep.values():
                save_blob(object_path(folder.parent.parent,sha), object_path(target,sha), sha, size)
            for key, in db.execute("SELECT id FROM file WHERE storage_state!='removed'").fetchall():
                if key not in keep:
                    db.execute("""UPDATE file SET relative_path=NULL,storage_state='removed',
                        removed_at=? WHERE id=?""", (now,key))
        validate(db)
        verify(required(db, now) == keep, "restore references")
    (target / "verified").touch()


def retention_plan(vault, now, days=7):
    # 输出计划，不删除备份。任何校验失败都中止计算。
    sets = {p: inspect_set(p) for p in (vault/"sets").iterdir() if not p.name.endswith(".partial")}
    keep = [m for m in sets.values() if m["taken"] > now - days*DAY]
    verify(keep, "no recent usable snapshot")
    old = {p.name for p,m in sets.items() if m["taken"] <= now-days*DAY}
    used = {v[0] for m in keep for v in m["files"].values()}
    unused = {v[0] for m in sets.values() for v in m["files"].values()} - used
    return old, unused


def due_slot(now, last_success):
    """传入同一家庭时区的本地时刻。错过多天时只返回最近一次应执行的时间。"""
    slot = now.replace(hour=3, minute=0, second=0, microsecond=0)
    if slot > now:
        slot -= timedelta(days=1)
    return slot if last_success is None or last_success < slot else None


class Storage(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="hejiali-files-")
        self.addCleanup(temp.cleanup)
        root = Path(temp.name).resolve()
        self.live, self.vault, self.target = root/"live", root/"vault", root/"restore"
        self.live.mkdir()
        self.db = sqlite3.connect(self.live/"family.sqlite")
        self.addCleanup(self.db.close)
        self.db.execute("PRAGMA journal_mode=WAL")
        self.db.executescript(SQL)
        add(self.db, "account", "a")
        add(self.db, "member", "m", account_id="a", nickname="小林")
        add(self.db, "item", "i", kind="custom")
        add(self.db, "unit", "u", symbol="瓶", dimension="custom",scale=1)
        add(self.db, "custom", "order", item_id="i", member_id="m",unit_id="u",amount_scaled=1000,name="酱油")
        add(self.db, "purchase","b",item_id="i",member_id="m",actor_name="小林",
            action="buy",previous_status="needed",next_status="bought")
        self.db.execute("UPDATE item SET status='bought'")
        self.pic = self.upload("receipt",(60,80,90))
        self.shared = self.upload("shared",(240,200,120))
        self.db.execute("UPDATE member SET file_id='shared'")
        for name in ("receipt","shared"):
            add(self.db,"photo",name,uploader_id="m",item_id="i",file_id=name,expires_at=2*DAY)
        add(self.db, "category","c",label="家常菜")
        add(self.db, "recipe","r",member_id="m",retired_at=100)
        self.dish = self.upload("dish",(240,90,40))
        add(self.db, "revision","v1",recipe_id="r",member_id="m",category_id="c",
            category_label="家常菜",name="炒蛋",portion_mode="shared",revision_no=1,file_id="dish")
        self.db.execute("UPDATE revision SET sealed_at=1")
        self.db.commit()

    def upload(self, key, color):
        data = png(color)
        sha = hashlib.sha256(data).hexdigest()
        path = object_path(self.live, sha)
        path.parent.mkdir(parents=True,exist_ok=True)
        path.write_bytes(data)
        add(self.db,"file",key,account_id="a",relative_path=path.relative_to(self.live).as_posix(),
            checksum=sha,size_bytes=len(data),mime_type="image/png",storage_state="ready")
        return sha

    def backup(self, now=DAY, **kw):
        return snapshot(self.db,self.live,self.vault,now,**kw)

    def test_backup_schedule(self):
        previous = datetime(2026, 12, 15, 3)
        today = previous + timedelta(days=1)
        self.assertIsNone(due_slot(today - timedelta(seconds=1), previous))
        self.assertEqual(due_slot(today, previous), today)
        self.assertIsNone(due_slot(today + timedelta(hours=1), today))
        wake = today + timedelta(days=3, hours=5)
        self.assertEqual(due_slot(wake, today), today + timedelta(days=3))
        self.assertIsNone(due_slot(wake, wake))
        old = self.backup()
        self.backup(7 * DAY)
        self.assertNotIn(old.name, retention_plan(self.vault, 8 * DAY - 1)[0])
        self.assertIn(old.name, retention_plan(self.vault, 8 * DAY)[0])

    def test_original_and_thumbnail(self):
        from PIL import Image, ImageOps, PngImagePlugin

        # 合成方向标记与测试元数据，既不读取也不改动用户图片。
        image = Image.new("RGB", (1200, 600), "#f0ae55")
        info = PngImagePlugin.PngInfo()
        info.add_text("location", "fixture only")
        exif = Image.Exif()
        exif[274] = 6
        stream = BytesIO()
        image.save(stream, format="PNG", pnginfo=info, exif=exif)
        raw = stream.getvalue()
        sha = hashlib.sha256(raw).hexdigest()
        source = object_path(self.live, sha)
        source.parent.mkdir(parents=True, exist_ok=True)
        source.write_bytes(raw)
        with self.db:
            add(self.db,"file","original",account_id="a",relative_path=source.relative_to(self.live).as_posix(),
                checksum=sha,size_bytes=len(raw),mime_type="image/png",storage_state="ready")
            add(self.db,"photo","original",uploader_id="m",item_id="i",file_id="original",expires_at=3*DAY)

        def thumbnail(root):
            path = root / "thumbnails" / (sha + ".png")
            path.parent.mkdir(exist_ok=True)
            with Image.open(object_path(root,sha)) as original:
                small = ImageOps.exif_transpose(original)
                small.thumbnail((480,480))
                Image.frombytes("RGB",small.size,small.tobytes()).save(path)
            with Image.open(path) as result:
                self.assertEqual(result.size,(240,480))
                self.assertNotIn("location",result.info)
                self.assertFalse(result.getexif())
            return path.read_bytes()

        before = thumbnail(self.live)
        folder = self.backup()
        restore(folder,self.target,DAY+1)
        self.assertFalse((self.target/"thumbnails").exists())
        self.assertEqual(thumbnail(self.target),before)
        for root in (self.live,self.vault,self.target):
            self.assertEqual(object_path(root,sha).read_bytes(),raw)

    def test_live_snapshot(self):
        def later():
            with self.db:
                self.db.execute("UPDATE member SET nickname='林林',updated_at=20")
                self.upload("later",(11,22,33))
                add(self.db,"photo","late",uploader_id="m",item_id="i",file_id="later",expires_at=9*DAY)
        folder = self.backup(after_db=later)
        restore(folder,self.target,DAY+1)
        with closing(sqlite3.connect(self.target/"family.sqlite")) as db:
            self.assertEqual(db.execute("SELECT nickname FROM member").fetchone(),("小林",))
            self.assertEqual(db.execute("SELECT count(*) FROM photo").fetchone(),(2,))
            self.assertEqual(len(required(db,DAY+1)),3)
        self.assertEqual(self.db.execute("SELECT count(*) FROM photo").fetchone(),(3,))

    def test_expired_and_shared(self):
        folder = self.backup()
        restore(folder,self.target,2*DAY)
        self.assertFalse(object_path(self.target,self.pic).exists())
        self.assertTrue(object_path(self.vault,self.pic).exists())
        with closing(sqlite3.connect(self.target/"family.sqlite")) as db:
            self.assertEqual(set(required(db,2*DAY)), {"shared","dish"})
            self.assertEqual(db.execute("SELECT actor_name FROM purchase").fetchone(), ("小林",))
            self.assertEqual(db.execute("SELECT count(*) FROM photo WHERE expired_at IS NOT NULL").fetchone(),(2,))

    def test_same_file_different_expiry(self):
        # 独立实拍记录可以共享同一文件。后一笔仍有效不应解锁前一笔。
        with self.db:
            add(self.db,"item","other",kind="custom")
            add(self.db,"custom","second",item_id="other",member_id="m",unit_id="u",
                amount_scaled=1000,name="醋")
            add(self.db,"photo","later",uploader_id="m",item_id="other",file_id="receipt",expires_at=4*DAY)
        folder = self.backup()
        restore(folder,self.target,3*DAY)
        with closing(sqlite3.connect(self.target/"family.sqlite")) as db:
            accessible = db.execute("""SELECT id FROM photo
                WHERE file_id='receipt' AND expired_at IS NULL AND expires_at>?""", (3*DAY,)).fetchall()
            self.assertEqual(accessible, [("later",)])
            self.assertEqual(digest(object_path(self.target,self.pic)),self.pic)
        after = self.target.with_name("after")
        restore(folder,after,4*DAY)
        self.assertFalse(object_path(after,self.pic).exists())

    def test_manifest_mismatch(self):
        folder = self.backup()
        path = folder/"manifest.json"
        manifest = json.loads(path.read_text(encoding="utf8"))
        manifest["files"].pop("dish")
        path.write_text(json.dumps(manifest),encoding="utf8")
        with self.assertRaisesRegex(ValueError,"manifest mismatch"):
            restore(folder,self.target,DAY)
        self.assertFalse(self.target.exists())

    def test_interrupted(self):
        good = self.backup()
        with self.assertRaises(InterruptedError):
            self.backup(interrupt=True)
        partial, = (self.vault/"sets").glob("*.partial")
        with self.assertRaisesRegex(ValueError,"unpublished"):
            restore(partial,self.target,DAY)
        restore(good,self.target,DAY)
        self.assertTrue((self.target/"verified").exists())

    def test_dedup_and_retention(self):
        old = self.backup()
        self.backup(DAY+1)
        self.assertEqual(len(list((self.vault/"objects").glob("*/*"))),3)
        fresh = self.backup(7*DAY)
        self.assertNotIn("receipt",inspect_set(fresh)["files"])
        self.assertEqual(retention_plan(self.vault,8*DAY+1)[1],{self.pic})
        self.assertIn(old.name,retention_plan(self.vault,8*DAY+1)[0])
        with self.assertRaisesRegex(ValueError,"no recent"):
            retention_plan(self.vault,15*DAY)

    def test_no_overwrite(self):
        folder = self.backup()
        with self.assertRaises(FileExistsError):
            restore(folder,self.live,DAY)
        self.assertTrue(object_path(self.live,self.pic).exists())

    def test_corrupt_database(self):
        folder = self.backup()
        (folder/"family.sqlite").write_bytes(b"broken test fixture")
        with self.assertRaisesRegex(ValueError,"snapshot mismatch"):
            restore(folder,self.target,DAY)
        self.assertFalse(self.target.exists())

    def test_corrupt_blob(self):
        folder = self.backup()
        saved = object_path(self.vault,self.shared)
        data = saved.read_bytes()
        saved.write_bytes(data[:-1]+bytes([data[-1]^255]))
        with self.assertRaisesRegex(ValueError,"object mismatch"):
            restore(folder,self.target,DAY)
        self.assertEqual(digest(object_path(self.live,self.shared)),self.shared)

    def test_missing_source(self):
        good = self.backup()
        src = object_path(self.live,self.pic)
        src.rename(src.with_suffix(".unavailable"))
        with self.assertRaisesRegex(ValueError,"object mismatch"):
            self.backup()
        restore(good,self.target,DAY)
        self.assertEqual(digest(object_path(self.target,self.pic)),self.pic)

    def test_interrupted_without_space(self):
        from unittest.mock import patch
        good = self.backup()
        with self.db:
            self.upload("new",(1,7,8))
            add(self.db,"photo","new",uploader_id="m",item_id="i",file_id="new",expires_at=3*DAY)
        with patch("shutil.copyfile",side_effect=OSError(28,"simulated out of space")):
            with self.assertRaises(OSError):
                self.backup()
        restore(good,self.target,DAY)
        self.assertTrue((self.target/"verified").exists())


if __name__ == "__main__":
    unittest.main(verbosity=2)
