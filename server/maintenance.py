"""Local-only backup, offline recovery and background rotation."""

import asyncio
import hashlib
import json
import logging
import shutil
import sqlite3
from contextlib import asynccontextmanager, closing
from datetime import timedelta
from pathlib import Path

from family import local
from identity import revoke
from store import DAY, Store, check, encode, uid
from timing import rotate


def checksum(path):
    with path.open("rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def verify(s, folder):
    raw = (folder / "manifest.json").read_text("utf8")
    check(
        s.digest("backup:" + raw) == (folder / "seal").read_text("ascii"),
        "BAD_MANIFEST",
    )
    data = json.loads(raw)
    for name, digest in data["files"].items():
        check(checksum(folder / name) == digest, "BAD_BACKUP")
    return data


def snapshot(s, scheduled=False):
    key = uid()
    dest = s.root / "backups" / key
    tmp = dest.with_suffix(".partial")
    with s.tx() as tx:
        settings = tx.get("settings", "system")
        if scheduled:
            dt = local(tx)
            when = dt.replace(hour=0, minute=0, second=0, microsecond=0) + timedelta(
                minutes=settings["backup_minute"]
            )
            if dt < when:
                when -= timedelta(days=1)
            if tx.first(
                "select 1 from backup where kind='backup' and trigger_source='scheduled' and state='done' and created_at>=?",
                int(when.timestamp() * 1000),
            ):
                return
        (tmp / "files").mkdir(parents=True)
        dbfile = tmp / "family.sqlite"
        with (
            closing(sqlite3.connect(s.path)) as src,
            closing(sqlite3.connect(dbfile)) as dst,
        ):
            src.backup(dst)
            check(dst.execute("pragma integrity_check").fetchone()[0] == "ok")
        files = {"family.sqlite": checksum(dbfile)}
        for r in tx.query("select * from file where storage_state='ready'"):
            path = "files/" + r["id"]
            shutil.copyfile(s.root / path, tmp / path)
            files[path] = r["checksum"]
        raw = encode(dict(files=files, created_at=tx.t, key=key))
        (tmp / "manifest.json").write_text(raw, "utf8")
        (tmp / "seal").write_text(s.digest("backup:" + raw), "ascii")
        verify(s, tmp)
        tmp.rename(dest)
        tx.add(
            "backup",
            kind="backup",
            snapshot_key=key,
            manifest_path=key + "/manifest.json",
            schema_version="1",
            state="done",
            trigger_source="scheduled" if scheduled else "manual",
            verified_at=tx.t,
            finished_at=tx.t,
        )
        old = list(
            tx.query(
                "select snapshot_key from backup where kind='backup' and state='done' and created_at<=?",
                tx.t - settings["backup_days"] * DAY,
            )
        )
    for row in old:
        name = row[0]
        path = dest.parent / name
        if (
            len(name) == 32
            and name.isalnum()
            and path.is_dir()
            and not path.is_symlink()
            and not path.is_junction()
        ):
            try:
                verify(s, path)
                shutil.rmtree(path)
            except (OSError, ValueError):
                logging.warning("Backup cleanup deferred")
    return key


def cleanup(s):
    with s.tx() as tx:
        rotate(tx)
        from shopping import expire_orders

        expire_orders(tx)
        tx.query(
            "update photo set expired_at=?,updated_at=?,row_version=row_version+1 where expired_at is null and expires_at<=?",
            tx.t,
            tx.t,
            tx.t,
        )
        tx.query(
            """update file set storage_state='removed',relative_path=null,removed_at=?,updated_at=?,row_version=row_version+1
         where (storage_state='staged' and created_at<=?) or
         (storage_state='ready' and exists(select 1 from photo where file_id=file.id)
          and not exists(select 1 from photo where file_id=file.id and expired_at is null)
          and not exists(select 1 from member where file_id=file.id)
          and not exists(select 1 from revision where file_id=file.id))""",
            tx.t,
            tx.t,
            tx.t - DAY,
        )
        remove = [
            r[0] for r in tx.query("select id from file where storage_state='removed'")
        ]
    for key in remove:
        if key.isalnum() and len(key) == 32:
            (s.root / "files" / key).unlink(missing_ok=True)


def recover(s, key, target, trusted=False):
    # Never restore over an existing instance or reactivate historical credentials.
    check(len(key) == 32 and key.isalnum())
    folder = s.root / "backups" / key
    data = verify(s, folder)
    target = Path(target).resolve()
    check(not target.is_relative_to(s.root) and not target.exists())
    target.mkdir(mode=0o700)
    (target / "incomplete").touch()
    shutil.copyfile(folder / "family.sqlite", target / "family.sqlite")
    shutil.copyfile(s.root / "identity.key", target / "identity.key")
    recovered = Store(target, s.clock)
    with recovered.tx() as tx:
        tx.query("update channel set disabled_at=? where disabled_at is null", tx.t)
        tx.query("update delivery set state='suppressed' where state='pending'")
        if trusted:
            (target / "review.source").write_text(str(s.path), "utf8")
            tx.add(
                "backup",
                kind="restore",
                snapshot_key=uid(),
                schema_version="1",
                trigger_source="manual",
                state="pending",
            )
        else:
            for r in list(tx.query("select * from binding where revoked_at is null")):
                revoke(tx, r)
        tx.query(
            "update code set revoked_at=?,updated_at=?,row_version=row_version+1 where used_at is null and revoked_at is null",
            tx.t,
            tx.t,
        )
        tx.query(
            "update file set storage_state='removed',relative_path=null,removed_at=? where storage_state='staged'",
            tx.t,
        )
        tx.query(
            "update admin set status='disabled',row_version=row_version+1,updated_at=?",
            tx.t,
        )
    cleanup(recovered)
    with recovered.tx() as tx:
        for r in tx.query("select id from file where storage_state='ready'"):
            path = "files/" + r[0]
            check(path in data["files"])
            shutil.copyfile(folder / path, target / path)
            check(checksum(target / path) == data["files"][path])
    recovered.epoch = uid()
    (target / "restore.epoch").write_text(recovered.epoch, "ascii")
    (target / "incomplete").unlink()
    return recovered


def lifespan(s):
    async def work():
        while True:
            try:
                await asyncio.to_thread(cleanup, s)
                await asyncio.to_thread(snapshot, s, True)
            except Exception as e:
                logging.error("Maintenance deferred: %s", type(e).__name__)
            await asyncio.sleep(60)

    @asynccontextmanager
    async def run(app):
        task = asyncio.create_task(work())
        try:
            yield
        finally:
            task.cancel()
            await asyncio.gather(task, return_exceptions=True)

    return run
