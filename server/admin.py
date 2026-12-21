"""Admin port must remain loopback-only. No default account."""

import hashlib
import hmac
import json
import logging
import secrets

from app import Attempts, failure
from fastapi import FastAPI, Request
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import HTMLResponse, JSONResponse, Response
from identity import issue, revoke
from review import pending, review
from store import ROOT, Problem, check, encode, iso, public, uid, version


def verifier(password, salt):
    return hashlib.scrypt(
        password.encode(), salt=salt, n=32768, r=8, p=2, maxmem=128 * 1024 * 1024
    ).hex()


def setup(s, login, password):
    check(len(password) >= 12 and 0 < len(login.strip()) <= 64)
    salt = secrets.token_bytes(16)
    value = salt.hex() + ":" + verifier(password, salt)
    with s.tx() as tx:
        check(
            not tx.first("select 1 from admin where status='active'"),
            "ALREADY_INITIALIZED",
            409,
        )
        ref = uid()
        (s.root / ref).write_text(value, "ascii")
        existing = tx.first("select * from admin where login_name=?", login)
        if existing:
            tx.update("admin", existing, auth_ref=ref, status="active")
        else:
            tx.add("admin", login_name=login, auth_ref=ref)


def valid(s, r, password):
    if not r or r["status"] != "active" or not isinstance(password, str):
        return False
    salt, digest = (s.root / r["auth_ref"]).read_text("ascii").split(":")
    return hmac.compare_digest(verifier(password, bytes.fromhex(salt)), digest)


def manage(s, tx, path, method, b):
    if path == "accounts" and method == "GET":
        out = []
        for a in tx.query("select * from account"):
            m = tx.first("select * from member where account_id=?", a["id"])
            device = tx.first(
                "select * from binding where account_id=? and revoked_at is null",
                a["id"],
            )
            row = dict(**public(a, "status"), member_id=m["id"], nickname=m["nickname"])
            if device:
                row.update(
                    binding_id=device["id"],
                    binding_version=device["row_version"],
                    device_label=device["device_label"],
                )
            out.append(row)
        return out
    if path == "codes" and method == "GET":
        return [
            dict(
                **public(r, "purpose", "account_id"),
                expires_at=iso(r["expires_at"]),
                status="used"
                if r["used_at"]
                else "revoked"
                if r["revoked_at"]
                else "expired"
                if r["expires_at"] <= tx.t
                else "active",
            )
            for r in tx.query("select * from code order by rowid desc")
        ]
    if path == "codes" and method == "POST":
        check(b.get("purpose") in ("register", "replace"))
        account = None
        if b["purpose"] == "replace":
            account = b["account_id"]
            version(tx.get("account", account), b)
        return issue(s, tx, account)
    if path == "settings" and method in ("GET", "PATCH"):
        r = tx.get("settings", "system")
        keys = ["purchase_photo_months", "backup_minute", "backup_days"]
        if method == "PATCH":
            version(r, b)
            data = {k: b[k] for k in keys if k in b}
            check(
                data
                and all(
                    type(v) == int
                    and 0 <= v <= 3650
                    and (v > 0 or k == "backup_minute")
                    for k, v in data.items()
                )
            )
            check(data.get("backup_minute", 0) < 1440)
            r = tx.update("settings", r, **data)
        return dict(version=r["row_version"], **{k: r[k] for k in keys})
    parts = path.split("/")
    if (
        len(parts) == 3
        and parts[-1] == "revocations"
        and method == "POST"
        and parts[0] in ("codes", "bindings")
    ):
        table = parts[0][:-1]
        r = tx.get(table, parts[1])
        version(r, b)
        check(not r["revoked_at"])
        if table == "binding":
            revoke(tx, r)
            tx.update("account", tx.get("account", r["account_id"]))
        else:
            check(not r["used_at"])
            tx.update("code", r, revoked_at=tx.t)
        return
    if len(parts) == 2 and parts[0] == "accounts" and method == "PATCH":
        a = tx.get("account", parts[1])
        version(a, b)
        check(b["status"] in ("active", "disabled") and b["status"] != a["status"])
        disable = b["status"] == "disabled"
        if disable:
            for r in list(
                tx.query(
                    "select * from binding where account_id=? and revoked_at is null",
                    a["id"],
                )
            ):
                revoke(tx, r)
            tx.query(
                "update code set revoked_at=?,updated_at=?,row_version=row_version+1 where account_id=? and used_at is null and revoked_at is null",
                tx.t,
                tx.t,
                a["id"],
            )
        r = tx.update(
            "account", a, status=b["status"], disabled_at=tx.t if disable else None
        )
        from family import refresh_people

        refresh_people(tx)
        return dict(version=r["row_version"], status=r["status"])
    raise Problem(404, "NOT_FOUND")


def create_admin(s, port=8444):
    app = FastAPI(openapi_url=None)
    origin = f"https://127.0.0.1:{port}"
    sessions = {}
    attempts = Attempts()

    @app.get("/")
    def page():
        return HTMLResponse(
            (ROOT / "server/admin.html").read_text("utf8"),
            headers={
                "Cache-Control": "no-store",
                "X-Frame-Options": "DENY",
                "Content-Security-Policy": "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'",
            },
        )

    @app.api_route("/admin/api/v1/{path:path}", methods=["GET", "POST", "PATCH", "PUT"])
    async def endpoint(path: str, request: Request):
        rid = uid()
        headers = {"X-Request-Id": rid, "Cache-Control": "no-store"}
        method = request.method
        try:
            check(
                request.url.scheme == "https" and request.headers["host"] == origin[8:],
                "FORBIDDEN",
                403,
            )
            if method != "GET":
                check(request.headers.get("origin") == origin, "FORBIDDEN", 403)
            raw = await request.body()
            check(len(raw) < 16384)
            b = json.loads(raw) if raw else {}
            check(isinstance(b, dict))

            def run():
                t = s.clock()
                for token in list(sessions):
                    if sessions[token][2] <= t:
                        sessions.pop(token, None)
                token = request.cookies.get("admin", "")

                def reply(data, status=200):
                    if data is None:
                        return Response(status_code=204, headers=headers)
                    return JSONResponse(
                        dict(
                            data=data,
                            meta=dict(
                                server_time=iso(t),
                                family_timezone="Asia/Shanghai",
                                request_id=rid,
                            ),
                        ),
                        headers=headers,
                        status_code=status,
                    )

                with s.tx() as tx:
                    if path == "sessions" and method == "POST":
                        attempts.limit(t, "local")
                        a = tx.first(
                            "select * from admin where login_name=?", b["login_name"]
                        )
                        check(valid(s, a, b["password"]), "ADMIN_LOGIN_FAILED", 401)
                        token = secrets.token_urlsafe(32)
                        csrf = secrets.token_urlsafe(24)
                        sessions[token] = (a["id"], csrf, t + 900000)
                        response = reply(dict(csrf_token=csrf))
                        response.set_cookie(
                            "admin",
                            token,
                            secure=True,
                            httponly=True,
                            samesite="strict",
                            path="/admin",
                        )
                        return response
                    session = sessions.get(token)
                    check(session and session[2] > t, "ADMIN_SESSION_EXPIRED", 401)
                    aid, csrf, _ = session
                    a = tx.get("admin", aid)
                    check(a["status"] == "active", "FORBIDDEN", 403)
                    sessions[token] = (aid, csrf, t + 900000)
                    job = pending(tx)
                    if method == "GET" and path == "settings":
                        result = manage(s, tx, path, method, b)
                        pairing = s.root / "pairing.json"
                        if pairing.exists() and not job:
                            info = json.loads(pairing.read_text("utf8"))
                            if info.get("family_id") == s.family:
                                result["pairing"] = {
                                    k: info[k] for k in ("url", "family_id", "ca")
                                }
                        if job:
                            result.update(
                                restore_id=job["id"], restore_version=job["row_version"]
                            )
                        return reply(result)
                    if method == "GET":
                        if path.startswith("restores/"):
                            return reply(review(s, tx, aid, path, method, b))
                        return reply(manage(s, tx, path, method, b))
                    check(
                        request.headers.get("x-csrf-token") == csrf, "INVALID_CSRF", 403
                    )
                    if path == "sessions/current/revocations":
                        sessions.pop(token, None)
                        return reply(None)
                    if path != "codes" or b.get("purpose") != "register":
                        attempts.limit(t, "reauth")
                        check(
                            valid(s, a, b.pop("admin_password", None)),
                            "REAUTH_REQUIRED",
                            403,
                        )
                    key = request.headers.get("idempotency-key", "")
                    check(0 < len(key) <= 128)
                    scope = "admin:" + aid
                    digest = s.digest(encode(b))
                    old = tx.first(
                        "select * from request where scope=? and operation=? and request_key=?",
                        scope,
                        path,
                        key,
                    )
                    if old:
                        check(
                            digest == old["input_digest"], "IDEMPOTENCY_MISMATCH", 409
                        )
                        return reply(json.loads(old["result_ref"]))
                    if path.startswith("restores/"):
                        data = review(s, tx, aid, path, method, b)
                    else:
                        check(not job, "RECOVERY_PENDING", 409)
                        data = manage(s, tx, path, method, b)
                    stored = (
                        {k: v for k, v in data.items() if k != "code"} if data else None
                    )
                    tx.add(
                        "request",
                        admin_id=aid,
                        scope=scope,
                        operation=path,
                        request_key=key,
                        input_digest=digest,
                        state="done",
                        result_ref=encode(stored),
                    )
                    return reply(data, 201 if path == "codes" else 200)

            result = await run_in_threadpool(run)
            logging.info("admin %s %s %s", rid, method, result.status_code)
            return result
        except Problem as e:
            return failure(e, rid, headers)
        except (ValueError, TypeError, KeyError, OverflowError):
            return failure(Problem(400, "INVALID_INPUT"), rid, headers)

    return app
