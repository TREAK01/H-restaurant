"""Single-household storage. No database or secret in the source tree."""

import hashlib
import hmac
import json
import os
import secrets
import sqlite3
import sys
import time
from contextlib import closing, contextmanager
from datetime import UTC, datetime
from pathlib import Path
from uuid import uuid4

ROOT = (
    Path(sys._MEIPASS)
    if getattr(sys, "frozen", False)
    else Path(__file__).resolve().parent.parent
)
BASE = Path(sys.executable).parent if getattr(sys, "frozen", False) else ROOT
SCHEMA = ROOT / "docs/03-数据库设计/schema-v1.sql"
DEFAULT = Path(os.getenv("HEJIALI_HOME", BASE / "server/instance")).resolve()
DAY = 86400000


def uid():
    return uuid4().hex


def now():
    return time.time_ns() // 1000000


def iso(t):
    return (
        datetime.fromtimestamp(t / 1000, UTC)
        .isoformat(timespec="milliseconds")
        .replace("+00:00", "Z")
    )


def encode(o):
    return json.dumps(
        o, sort_keys=True, separators=(",", ":"), ensure_ascii=False, allow_nan=False
    )


class Problem(Exception):
    def __init__(self, status, code):
        self.status, self.code = status, code


def check(ok, code="INVALID_INPUT", status=400):
    if not ok:
        raise Problem(status, code)


def version(row, b):
    check(row["row_version"] == b["expected_version"], "VERSION_CONFLICT", 409)


def public(r, *keys):
    return dict(
        id=r["id"],
        version=r["row_version"],
        **{k: r[k] for k in keys if r[k] is not None},
    )


class Tx:
    def __init__(self, db, t):
        self.db, self.t = db, t

    def query(self, sql, *args):
        return self.db.execute(sql, args)

    def first(self, sql, *args):
        return self.query(sql, *args).fetchone()

    def get(self, table, id):
        row = self.first(f'SELECT * FROM "{table}" WHERE id=?', id)
        check(row, "NOT_FOUND", 404)
        return row

    def add(self, table, **values):
        data = {"id": uid(), "created_at": self.t, "updated_at": self.t, **values}
        self.query(
            f'INSERT INTO "{table}" ({",".join(data)}) VALUES ({",".join("?" for _ in data)})',
            *data.values(),
        )
        return data["id"]

    def update(self, table, row, **values):
        data = {"updated_at": self.t, **values}
        fields = ",".join(k + "=?" for k in data)
        cursor = self.query(
            f'UPDATE "{table}" SET {fields},row_version=row_version+1 WHERE id=? AND row_version=?',
            *data.values(),
            row["id"],
            row["row_version"],
        )
        check(cursor.rowcount == 1, "VERSION_CONFLICT", 409)
        return self.get(table, row["id"])


def seed(tx):
    tx.add("schedule", id="family")
    tx.add("settings", id="system")
    for key, label in zip(("breakfast", "lunch", "dinner"), ("早餐", "午餐", "晚餐")):
        tx.add("slot", id=key, schedule_id="family", kind=key, label=label)
    for i, label in enumerate(("主食", "家常菜", "汤羹", "饮品", "其他")):
        tx.add("category", label=label, sort_order=i)
    for symbol in ("g", "kg", "ml", "l"):
        tx.add(
            "unit",
            id=symbol,
            symbol=symbol,
            scale=1000 if symbol in ("kg", "l") else 1,
            dimension="mass" if symbol.endswith("g") else "volume",
        )


def structure(db):
    return db.execute(
        "SELECT type,name,sql FROM sqlite_schema WHERE name NOT LIKE 'sqlite_%' ORDER BY type,name"
    ).fetchall()


class Store:
    def __init__(self, root=DEFAULT, clock=now):
        self.root, self.clock = Path(root).resolve(), clock
        self.path = self.root / "family.sqlite"
        self.root.mkdir(parents=True, exist_ok=True, mode=0o700)
        for folder in ("files", "staging", "thumbnails", "backups"):
            (self.root / folder).mkdir(exist_ok=True, mode=0o700)
        keyfile = self.root / "identity.key"
        if not self.path.exists() and not keyfile.exists():
            with keyfile.open("xb") as f:
                f.write(secrets.token_bytes(32))
            keyfile.chmod(0o600)
        epoch = self.root / "restore.epoch"
        self.epoch = epoch.read_text("ascii") if epoch.exists() else "initial"
        self.secret = keyfile.read_bytes()
        if len(self.secret) != 32:
            raise RuntimeError("Invalid household key")
        self.family = self.digest("family")[:32]
        schema = SCHEMA.read_text("utf-8-sig")
        fresh = not self.path.exists()
        with (
            closing(sqlite3.connect(":memory:")) as baseline,
            closing(sqlite3.connect(self.path, isolation_level=None)) as db,
        ):
            baseline.executescript(schema)
            if fresh:
                db.executescript(schema.rstrip().removesuffix("COMMIT;"))
                seed(Tx(db, clock()))
                db.execute("PRAGMA application_id=" + str(int(self.family[:7], 16)))
                db.commit()
            if (
                db.execute("PRAGMA user_version").fetchone() != (1,)
                or structure(db) != structure(baseline)
                or db.execute("PRAGMA application_id").fetchone()
                != (int(self.family[:7], 16),)
                or db.execute("PRAGMA quick_check").fetchone() != ("ok",)
                or db.execute("PRAGMA foreign_key_check").fetchone()
            ):
                raise RuntimeError(
                    "Household key, schema or integrity mismatch; refusing startup"
                )
            db.execute("PRAGMA journal_mode=WAL")

    def digest(self, value):
        return hmac.new(self.secret, value.encode(), hashlib.sha256).hexdigest()

    @contextmanager
    def tx(self):
        with closing(
            sqlite3.connect(
                self.path.as_uri() + "?mode=rw",
                uri=True,
                timeout=5,
                isolation_level=None,
            )
        ) as db:
            db.row_factory = sqlite3.Row
            db.execute("PRAGMA foreign_keys=ON")
            db.execute("PRAGMA recursive_triggers=ON")
            db.execute("BEGIN IMMEDIATE")
            tx = Tx(db, self.clock())
            yield tx
            db.commit()
