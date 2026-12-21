import asyncio

from fastapi import WebSocket, WebSocketDisconnect
from fastapi.concurrency import run_in_threadpool
from identity import authenticate
from store import Problem


def record(tx, path, params, result):
    group = path.split("/")[0]
    if group in (
        "me",
        "files",
        "bindings",
        "sessions",
        "registrations",
        "replacements",
    ):
        return
    obj = result if isinstance(result, dict) else {}
    key = params.get("id") or obj.get("id") or obj.get("meal_id") or "family"
    tx.add(
        "event",
        request_id=tx.request_id,
        event_type="changed",
        object_type=group,
        object_id=key,
        object_version=obj.get("version", 1),
        occurred_at=tx.t,
        payload="{}",
        state="done",
    )


def register(app, s):
    @app.websocket("/api/v1/changes")
    async def changes(ws: WebSocket):
        def read(offset):
            with s.tx() as tx:
                authenticate(s, tx, ws.headers.get("authorization", ""))
                if offset is None:
                    return tx.first("select coalesce(max(rowid),0) from event")[0], []
                rows = list(
                    tx.query(
                        "select rowid,* from event where rowid>? order by rowid limit 100",
                        offset,
                    )
                )
                return (rows[-1]["rowid"] if rows else offset), [
                    dict(
                        event_id=r["id"],
                        kind=r["event_type"],
                        object_type=r["object_type"],
                        object_id=r["object_id"],
                        object_version=r["object_version"],
                    )
                    for r in rows
                ]

        try:
            offset, _ = await run_in_threadpool(read, None)
            await ws.accept()
            while True:
                try:
                    packet = await asyncio.wait_for(ws.receive(), timeout=0.5)
                    if packet["type"] == "websocket.disconnect":
                        return
                except TimeoutError:
                    pass
                offset, events = await run_in_threadpool(read, offset)
                for event in events:
                    await ws.send_json(event)
        except Problem:
            await ws.close(code=4401)
        except WebSocketDisconnect:
            pass
