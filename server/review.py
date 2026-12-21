"""Recovery reviews only run on an isolated copy, with the old server stopped."""

import json
import sqlite3
from contextlib import closing
from pathlib import Path

from identity import revoke
from store import Tx, check, encode, version


def pending(tx):
    return tx.first("select * from backup where kind='restore' and state='pending'")


def proof(tx, b):
    row = tx.first(
        """select a.id,s.id,s.token_digest,s.expires_at from account a
        join binding b on a.id=b.account_id join session s on s.binding_id=b.id
        where b.id=? and b.revoked_at is null and a.status='active'
        and s.revoked_at is null and s.expires_at>?""",
        b["id"],
        tx.t,
    )
    return tuple(row) if row else None


def compare(tx, live, b):
    current = proof(tx, b)
    other = proof(live, b)
    if not current or not other or current[:3] != other[:3]:
        return None
    return min(current[3], other[3])


def review(s, tx, admin, path, method, b):
    job = pending(tx)
    parts = path.split("/")
    check(job and len(parts) in (3, 4) and parts[1] == job["id"], "NOT_FOUND", 404)
    source = Path((s.root / "review.source").read_text("utf8"))
    with closing(
        sqlite3.connect(source.as_uri() + "?mode=ro", uri=True, isolation_level=None)
    ) as db:
        db.row_factory = sqlite3.Row
        db.execute("begin")
        check(
            db.execute("pragma application_id").fetchone()[0] == int(s.family[:7], 16)
        )
        check(db.execute("pragma quick_check").fetchone()[0] == "ok")
        live = Tx(db, tx.t)
        rows = list(tx.query("select * from binding where revoked_at is null"))
        choices = {}
        for choice in tx.query(
            "select result_ref from request where scope=? order by rowid",
            "review:" + job["id"],
        ):
            x = json.loads(choice[0])
            choices[x["binding_id"]] = x["decision"]
        if parts[2] == "bindings" and method == "GET" and len(parts) == 3:
            result = []
            for r in rows:
                ok = compare(tx, live, r) is not None
                result.append(
                    dict(
                        binding_id=r["id"],
                        eligible=ok,
                        reason="matched" if ok else "not_matched",
                        version=job["row_version"],
                        device_label=r["device_label"],
                        nickname=tx.first(
                            "select nickname from member where account_id=?",
                            r["account_id"],
                        )[0],
                        decision=choices.get(r["id"], "revoke"),
                    )
                )
            return result
        version(job, b)
        if method == "PUT" and parts[2] == "bindings" and len(parts) == 4:
            r = tx.get("binding", parts[3])
            check(not r["revoked_at"] and b["decision"] in ("keep", "revoke"))
            check(b["decision"] == "revoke" or compare(tx, live, r), "INELIGIBLE", 409)
            tx.add(
                "request",
                admin_id=admin,
                scope="review:" + job["id"],
                operation="review",
                request_key=str(job["row_version"]),
                input_digest=s.digest(encode(b)),
                state="done",
                result_ref=encode(dict(binding_id=r["id"], decision=b["decision"])),
            )
            return dict(version=tx.update("backup", job)["row_version"])
        check(method == "POST" and parts[2] == "confirmations" and len(parts) == 3)
        kept = 0
        for r in rows:
            if choices.get(r["id"]) == "keep":
                end = compare(tx, live, r)
                check(end, "RECHECK_REQUIRED", 409)
                sid = proof(tx, r)[1]
                tx.update("session", tx.get("session", sid), expires_at=end)
                tx.query(
                    "update session set revoked_at=? where binding_id=? and id<>? and revoked_at is null",
                    tx.t,
                    r["id"],
                    sid,
                )
                kept += 1
            else:
                revoke(tx, r)
        tx.update(
            "backup",
            job,
            state="done",
            admin_id=admin,
            finished_at=tx.t,
            verified_at=tx.t,
        )
        return dict(kept=kept, rebind=len(rows) - kept)
