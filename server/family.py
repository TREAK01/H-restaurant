from datetime import datetime
from zoneinfo import ZoneInfo

from catalog import fields
from identity import member
from store import check, iso, public, version


def local(tx):
    return datetime.fromtimestamp(tx.t / 1000, ZoneInfo("Asia/Shanghai"))


def active(tx):
    return list(
        tx.query(
            "select m.* from member m join account a on m.account_id=a.id where a.status='active'"
        )
    )


def refresh_people(tx):
    from meals import count
    from shopping import sync

    for r in list(tx.query("select * from meal where state in ('open','confirmed')")):
        sync(tx, r["id"], count(tx, r))
        updated = tx.update("meal", r)
        tx.add(
            "event",
            event_type="changed",
            object_type="meals",
            object_id=r["id"],
            object_version=updated["row_version"],
            occurred_at=tx.t,
            payload="{}",
            state="done",
        )


def chef(tx, mid, day):
    return bool(
        tx.first("select 1 from role where member_id=? and role_key='chef'", mid)
        or tx.first(
            "select 1 from duty where member_id=? and role_key='chef' and temporary=1 and local_date=?",
            mid,
            day,
        )
    )


def message(tx, mid, key, title, text):
    old = tx.first("select * from message where member_id=? and group_key=?", mid, key)
    if old:
        tx.update("message", old, title=title, body=text, read_at=None)
    else:
        tx.add("message", member_id=mid, group_key=key, title=title, body=text)


def tasks(tx):
    return [
        public(r, "title", "state", "member_id")
        for r in tx.query("select * from task order by rowid desc")
    ]


def duty(r):
    return dict(
        **fields(r, "member_id", "role_key", "local_date"),
        temporary=bool(r["temporary"]),
        busy=bool(r["busy"]),
        version=r["row_version"],
    )


def inbox(r):
    data = dict(id=r["id"], title=r["title"], body=r["body"])
    if r["read_at"]:
        data["read_at"] = iso(r["read_at"])
    return data


def preference(r):
    return dict(
        version=r["row_version"],
        **fields(r, "topic", "mode", "quiet_from_min", "quiet_to_min"),
    )


def routes(route):
    @route("PUT", "me/channels/{provider}")
    def channel(tx, b, p):
        import base64

        from cryptography.fernet import Fernet

        check(0 < len(p["provider"]) <= 64 and 0 < len(b["endpoint_secret"]) <= 8192)
        cipher = Fernet(base64.urlsafe_b64encode(bytes.fromhex(tx.channel_key)))
        value = cipher.encrypt(b["endpoint_secret"].encode()).decode()
        r = tx.first(
            "select * from channel where binding_id=? and provider=? and disabled_at is null",
            tx.binding["id"],
            p["provider"],
        )
        if r:
            return dict(
                version=tx.update("channel", r, endpoint_secret=value)["row_version"]
            )
        tx.add(
            "channel",
            binding_id=tx.binding["id"],
            provider=p["provider"],
            endpoint_secret=value,
        )
        return dict(version=1)

    @route("GET", "members")
    def members(tx, b, p):
        return [member(tx, r) for r in active(tx)]

    @route("PATCH", "me")
    def profile(tx, b, p):
        version(tx.me, b)
        name = b.get("nickname", tx.me["nickname"]).strip()
        check(name and len(name) <= 40)
        if b.get("file_id"):
            from photos import attach

            attach(tx, b["file_id"])
        tx.t = max(tx.t, tx.me["updated_at"] + 1)
        return member(
            tx,
            tx.update(
                "member",
                tx.me,
                nickname=name,
                file_id=b.get("file_id", tx.me["file_id"]),
            ),
        )

    @route("GET", "me/diets")
    def diets(tx, b, p):
        return dict(
            version=tx.me["row_version"], keywords=member(tx, tx.me)["keywords"]
        )

    @route("PUT", "me/diets")
    @route("PUT", "me/roles")
    def edit(tx, b, p):
        version(tx.me, b)
        roles = "roles" in b
        table, key, items = (
            ("role", "role_key", b["roles"])
            if roles
            else ("diet", "keyword", b["keywords"])
        )
        tx.query(f"delete from {table} where member_id=?", tx.mid)
        for value in set(items):
            check(value.strip())
            tx.add(table, member_id=tx.mid, **{key: value.strip()})
        row = tx.update("member", tx.me)
        return member(tx, row) if roles else dict(version=row["row_version"])

    @route("GET", "duties")
    def duties(tx, b, p):
        return [
            duty(r)
            for r in tx.query(
                "select * from duty where local_date=?",
                tx.params.get("local_date", local(tx).date().isoformat()),
            )
        ]

    @route("PUT", "me/duties/{role_key}")
    def set_duty(tx, b, p):
        role = p["role_key"]
        check(b["local_date"] == local(tx).date().isoformat())
        old = tx.first(
            "select * from duty where member_id=? and local_date=? and role_key=?",
            tx.mid,
            b["local_date"],
            role,
        )
        check(
            role in tx.roles or (role == "chef" and (b["temporary"] or old)),
            "FORBIDDEN",
            403,
        )
        data = dict(temporary=int(b["temporary"]), busy=int(b["busy"]))
        if old:
            version(old, b)
            return duty(tx.update("duty", old, **data))
        check(b["expected_version"] == 0, "VERSION_CONFLICT", 409)
        return duty(
            tx.get(
                "duty",
                tx.add(
                    "duty",
                    member_id=tx.mid,
                    role_key=role,
                    local_date=b["local_date"],
                    **data,
                ),
            )
        )

    @route("GET", "tasks")
    def all_tasks(tx, b, p):
        return tasks(tx)

    @route("POST", "tasks")
    def add_task(tx, b, p):
        key = tx.add(
            "task",
            title=b["title"].strip(),
            member_id=tx.mid,
            author_name=tx.me["nickname"],
        )
        return public(tx.get("task", key), "title", "state", "member_id")

    @route("PUT", "tasks/{id}")
    def task(tx, b, p):
        r = tx.get("task", p["id"])
        version(r, b)
        check(r["state"] != b["state"])
        tx.add(
            "tasklog",
            member_id=tx.mid,
            task_id=r["id"],
            before_state=r["state"],
            after_state=b["state"],
            actor_name=tx.me["nickname"],
        )
        return public(
            tx.update("task", r, state=b["state"]), "title", "state", "member_id"
        )

    @route("GET", "me/messages")
    def messages(tx, b, p):
        return [
            inbox(r)
            for r in tx.query(
                "select * from message where member_id=? order by updated_at desc",
                tx.mid,
            )
        ]

    @route("PUT", "me/messages/{id}/read")
    def read(tx, b, p):
        r = tx.get("message", p["id"])
        check(r["member_id"] == tx.mid, "NOT_FOUND", 404)
        return inbox(tx.update("message", r, read_at=tx.t if b["read"] else None))

    @route("GET", "me/preferences")
    def preferences(tx, b, p):
        return [
            preference(r)
            for r in tx.query(
                "select * from preference where member_id=? and binding_id=?",
                tx.mid,
                tx.binding["id"],
            )
        ]

    @route("PUT", "me/preferences")
    def set_pref(tx, b, p):
        old = tx.first(
            "select * from preference where member_id=? and binding_id=? and topic=?",
            tx.mid,
            tx.binding["id"],
            b["topic"],
        )
        data = {k: b.get(k) for k in ("mode", "quiet_from_min", "quiet_to_min")}
        if old:
            version(old, b)
            return preference(tx.update("preference", old, **data))
        check(b["expected_version"] == 0, "VERSION_CONFLICT", 409)
        return preference(
            tx.get(
                "preference",
                tx.add(
                    "preference",
                    member_id=tx.mid,
                    binding_id=tx.binding["id"],
                    topic=b["topic"],
                    **data,
                ),
            )
        )
