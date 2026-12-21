from datetime import date, datetime, timedelta
from hashlib import sha256

from catalog import visible
from family import local
from store import check, encode, version

SLOTS = ("breakfast", "lunch", "dinner")


def pair(tx, s):
    dt = local(tx)
    day = dt.date()
    m = dt.hour * 60 + dt.minute
    index = int(m >= s["lunch_to_dinner_min"]) + int(m >= s["dinner_to_breakfast_min"])
    return [
        ((day + timedelta(days=i // 3)).isoformat(), SLOTS[i % 3])
        for i in [index, index + 1]
    ]


def move(tx, r, state, reason, auto=False, service=None):
    closed = state in ("expired", "ended")
    tx.add(
        "transition",
        meal_id=r["id"],
        from_state=r["state"],
        to_state=state,
        reason=reason,
        occurred_at=tx.t,
        member_id=None if auto else tx.mid,
        actor_name=None if auto else tx.me["nickname"],
        service_id=service,
    )
    return tx.update(
        "meal",
        r,
        state=state,
        closed_at=tx.t if closed else None,
        close_reason=reason if closed else None,
    )


def finish(tx, r, state, reason, auto=False):
    srv = tx.first(
        "select * from service where meal_id=? and ended_at is null and cancelled_at is null",
        r["id"],
    )
    if srv:
        tx.update("service", srv, ended_at=tx.t)
    return move(tx, r, state, reason, auto, srv["id"] if srv else None)


def due(tx, r, s):
    if r["booking_mode"] == "special":
        return False
    if r["cutoff_at"] is not None:
        return r["cutoff_at"] <= tx.t
    day, kind = pair(tx, s)[0]
    return (r["local_date"], SLOTS.index(r["slot_id"])) < (day, SLOTS.index(kind))


def affected(tx, s):
    for r in tx.query("select * from meal where closed_at is null"):
        if due(tx, r, s):
            yield r, "ended" if r["state"] == "serving" else "expired"


def rotate(tx):
    s = tx.get("schedule", "family")
    for r, state in list(affected(tx, s)):
        tx.add(
            "event",
            event_type="changed",
            object_type="meals",
            object_id=r["id"],
            object_version=r["row_version"] + 1,
            occurred_at=tx.t,
            payload="{}",
            state="done",
        )
        finish(tx, r, state, "rotation", True)
    ids = []
    for day, key in pair(tx, s):
        existing = tx.first(
            "select id from meal where local_date=? and slot_id=? and booking_mode='daily'",
            day,
            key,
        )
        ids.append(
            existing[0]
            if existing
            else tx.add(
                "meal",
                slot_id=key,
                slot_label=tx.get("slot", key)["label"],
                local_date=day,
            )
        )
    return ids


def book(tx, b):
    slot = visible(tx, "slot", b["slot_id"])
    day = date.fromisoformat(b["local_date"])
    check(day >= local(tx).date())
    cutoff = None
    if b.get("cutoff_at"):
        dt = datetime.fromisoformat(b["cutoff_at"])
        check(dt.tzinfo and dt.astimezone(local(tx).tzinfo).date() == day)
        cutoff = int(dt.timestamp() * 1000)
        check(cutoff > tx.t)
    if b["booking_mode"] == "daily":
        check((slot["kind"] == "custom") == (cutoff is not None))
        old = tx.first(
            "select id from meal where local_date=? and slot_id=? and booking_mode='daily'",
            b["local_date"],
            slot["id"],
        )
        if old:
            return old[0]
    key = tx.add(
        "meal",
        member_id=tx.mid,
        slot_id=slot["id"],
        slot_label=slot["label"],
        local_date=day.isoformat(),
        booking_mode=b["booking_mode"],
        cutoff_at=cutoff,
        activity_name=b.get("activity_name"),
    )
    check(
        not due(tx, tx.get("meal", key), tx.get("schedule", "family")),
        "MEAL_CLOSED",
        409,
    )
    return key


def preview(tx, b):
    current = tx.get("schedule", "family")
    version(current, b)
    check(b["lunch_to_dinner_min"] < b["dinner_to_breakfast_min"])
    rows = [
        dict(
            meal_id=r["id"],
            version=r["row_version"],
            local_date=r["local_date"],
            slot_label=r["slot_label"],
            from_state=r["state"],
            to_state=state,
        )
        for r, state in affected(tx, b)
    ]
    rows.sort(key=lambda row: row["meal_id"])
    digest = sha256(
        encode(
            [
                tx.mid,
                pair(tx, current),
                pair(tx, b),
                {k: v for k, v in b.items() if k not in ("preview_id", "confirmed")},
                rows,
            ]
        ).encode()
    ).hexdigest()
    return dict(preview_id=digest, affected=rows)


def routes(route):
    @route("GET", "schedule")
    def schedule(tx, b, p):
        s = tx.get("schedule", "family")
        return dict(
            version=s["row_version"],
            timezone=s["timezone"],
            lunch_to_dinner_min=s["lunch_to_dinner_min"],
            dinner_to_breakfast_min=s["dinner_to_breakfast_min"],
            auto_end=bool(s["auto_end"]),
            end_on_next=bool(s["end_on_next"]),
        )

    @route("POST", "schedule/previews")
    def impact(tx, b, p):
        return preview(tx, b)

    @route("PUT", "schedule")
    def save(tx, b, p):
        check(
            b["confirmed"] and b["preview_id"] == preview(tx, b)["preview_id"],
            "PREVIEW_STALE",
            409,
        )
        tx.update(
            "schedule",
            tx.get("schedule", "family"),
            **{
                k: b[k]
                for k in (
                    "lunch_to_dinner_min",
                    "dinner_to_breakfast_min",
                    "auto_end",
                    "end_on_next",
                )
            },
        )
        rotate(tx)
        return schedule(tx, b, p)
