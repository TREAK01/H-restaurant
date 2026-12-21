import json
import logging
import sqlite3
from collections import deque
from threading import Lock

import catalog
import changes
import family
import identity
import maintenance
import meals
import photos
import shopping
import timing
from fastapi import FastAPI, Request
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import JSONResponse, Response
from jsonschema import Draft7Validator, FormatChecker
from store import DAY, ROOT, Problem, Store, check, encode, iso, uid

contract = json.loads((ROOT / "api/openapi.json").read_text("utf-8-sig"))
log = logging.getLogger("uvicorn.error")


class Attempts:
    def __init__(self):
        self.entries = deque()
        self.lock = Lock()

    def limit(self, t, host):
        with self.lock:
            while self.entries and self.entries[0][0] <= t - 60000:
                self.entries.popleft()
            check(
                len(self.entries) < 100
                and sum(ip == host for _, ip in self.entries) < 15,
                "RATE_LIMITED",
                429,
            )
            self.entries.append((t, host))


def failure(exc, rid, headers):
    if exc.status == 429:
        headers["Retry-After"] = "60"
    return JSONResponse(
        dict(
            type="about:blank",
            title=exc.code,
            status=exc.status,
            detail=exc.code,
            code=exc.code,
            request_id=rid,
        ),
        status_code=exc.status,
        headers=headers,
        media_type="application/problem+json",
    )


def perform(s, tx, method, path, fn, headers, body, params):
    if path == "connection":
        return dict(family_id=s.family, api_versions=["v1"])
    joining = path in ("registrations", "replacements")
    if joining:
        scope = s.digest("code:" + body["code"])
    else:
        identity.authenticate(s, tx, headers.get("authorization", ""))
        scope = tx.binding["id"]
    if method == "GET":
        return fn(tx, body, params)
    key = headers.get("idempotency-key", "")
    check(0 < len(key.strip()) <= 128, "IDEMPOTENCY_KEY_REQUIRED")
    operation = method + " " + path
    fingerprint = s.digest(encode([body, params]))
    old = tx.first(
        "SELECT * FROM request WHERE scope=? AND operation=? AND request_key=?",
        scope,
        operation,
        key,
    )
    if old:
        check(old["input_digest"] == fingerprint, "IDEMPOTENCY_MISMATCH", 409)
        check(not joining, "BINDING_RESULT_UNAVAILABLE", 409)
        return json.loads(old["result_ref"])
    tx.request_id = tx.add(
        "request",
        scope=scope,
        operation=operation,
        request_key=key,
        input_digest=fingerprint,
        binding_id=None if joining else scope,
        expires_at=tx.t + DAY,
    )
    result = (
        identity.join(s, tx, scope, body, path == "replacements")
        if joining
        else fn(tx, body, params)
    )
    tx.update(
        "request",
        tx.get("request", tx.request_id),
        state="done",
        result_ref=None if joining else encode(result),
    )
    changes.record(tx, path, params, result)
    return result


def create_app(store=None):
    s = store or Store()
    from review import pending

    with s.tx() as tx:
        check(
            not (s.root / "incomplete").exists() and not pending(tx),
            "RECOVERY_PENDING",
            503,
        )
    app = FastAPI(
        lifespan=maintenance.lifespan(s),
        openapi_url=None,
        docs_url=None,
        redoc_url=None,
        redirect_slashes=False,
    )
    attempts = Attempts()

    def route(method, path):
        url = "/api/v1/" + path
        spec = contract["paths"][url][method.lower()]
        status = int(next(iter(spec["responses"])))
        schema = (
            spec.get("requestBody", {})
            .get("content", {})
            .get("application/json", {})
            .get("schema", {"type": "object", "maxProperties": 0})
        )
        validator = Draft7Validator(
            dict(schema, components=contract["components"]),
            format_checker=FormatChecker(),
        )

        def register(fn):
            async def endpoint(request: Request):
                rid = uid()
                headers = {"Cache-Control": "no-store", "X-Request-Id": rid}
                try:
                    if path in ("registrations", "replacements"):
                        attempts.limit(s.clock(), request.client.host)
                    upload = method == "POST" and path == "files"
                    if upload:

                        def auth():
                            with s.tx() as tx:
                                identity.authenticate(
                                    s, tx, request.headers.get("authorization", "")
                                )

                        await run_in_threadpool(auth)
                    raw = bytearray()
                    async for chunk in request.stream():
                        check(
                            len(raw) + len(chunk)
                            <= (photos.LIMIT if upload else 524288),
                            "BODY_TOO_LARGE",
                            413,
                        )
                        raw.extend(chunk)
                    check(
                        not raw
                        or request.headers.get("content-type", "").split(";")[0]
                        == (
                            "application/octet-stream" if upload else "application/json"
                        ),
                        "INVALID_MEDIA_TYPE",
                        415,
                    )
                    if upload:
                        checksum = request.headers.get("x-content-sha256", "")
                        body = dict(
                            checksum=checksum,
                            mime=await run_in_threadpool(
                                photos.validate, raw, checksum
                            ),
                        )
                    else:
                        body = json.loads(raw) if raw else {}
                        check(validator.is_valid(body))

                    def run():
                        with s.tx() as tx:
                            tx.root = s.root
                            tx.channel_key = s.digest("channel-storage-v1")
                            tx.raw = raw
                            tx.params = request.query_params
                            data = perform(
                                s,
                                tx,
                                method,
                                path,
                                fn,
                                request.headers,
                                body,
                                request.path_params,
                            )
                            if isinstance(data, Response):
                                data.headers.update(headers)
                                return data
                            if status == 204:
                                return Response(status_code=204, headers=headers)
                            return JSONResponse(
                                dict(
                                    data=data,
                                    meta=dict(
                                        request_id=rid,
                                        server_time=iso(tx.t),
                                        family_timezone="Asia/Shanghai",
                                        restore_epoch=s.epoch,
                                    ),
                                ),
                                status_code=status,
                                headers=headers,
                            )

                    response = await run_in_threadpool(run)
                    log.info("%s %s %s %s", rid, method, path, status)
                    return response
                except Problem as e:
                    return failure(e, rid, headers)
                except (ValueError, OverflowError, RecursionError):
                    return failure(Problem(400, "INVALID_INPUT"), rid, headers)
                except sqlite3.IntegrityError:
                    return failure(Problem(409, "CONSTRAINT_CONFLICT"), rid, headers)
                except sqlite3.OperationalError as e:
                    if e.sqlite_errorcode not in (
                        sqlite3.SQLITE_BUSY,
                        sqlite3.SQLITE_LOCKED,
                    ):
                        raise
                    return failure(Problem(503, "SERVER_BUSY"), rid, headers)

            app.add_api_route(url, endpoint, methods=[method])
            return fn

        return register

    for path in ("connection", "registrations", "replacements"):
        route("GET" if path == "connection" else "POST", path)(None)
    for module in (identity, catalog, family, timing, shopping, meals, photos):
        module.routes(route)
    changes.register(app, s)
    return app
