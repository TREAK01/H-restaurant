from collections import defaultdict

import shopping
from catalog import fields, visible
from family import active, chef, local, message, tasks
from store import check, public, version
from timing import book, due, finish, move, rotate


def attendees(tx, r):
    rows = {
        a["member_id"]: fields(a, "member_id", "planned", "actual")
        for a in tx.query("select * from attendance where meal_id=?", r["id"])
    }
    if r["state"] in ("open", "confirmed"):
        return [
            rows.get(m["id"], dict(member_id=m["id"], planned="home"))
            for m in active(tx)
        ]
    return list(rows.values())


def votes(tx, key):
    return [
        dict(
            **fields(
                r,
                "member_id",
                "recipe_id",
                "revision_id",
                "note",
                "half_units",
                "decision",
            ),
            display_name=r["nickname"],
        )
        for r in tx.query(
            "select v.*,m.nickname from vote v join member m on m.id=v.member_id where v.meal_id=? and withdrawn_at is null",
            key,
        )
    ]


def current(tx, key):
    return tx.first(
        "select * from menu where meal_id=? and deactivated_at is null", key
    )


def idea(tx, key):
    return tx.first("select * from idea where meal_id=?", key)


def dishes(tx, key):
    return list(
        tx.query(
            "select d.*,r.recipe_id from dish d join revision r on r.id=d.revision_id where menu_id=? order by position",
            key,
        )
    )


def menu(tx, r, m):
    check(m["meal_id"] == r["id"], "NOT_FOUND", 404)
    data = dict(
        meal_id=r["id"],
        menu_id=m["id"],
        version=r["row_version"],
        menu_version=m["version_no"],
        state=r["state"],
        dishes=[fields(d, "recipe_id", "revision_id") for d in dishes(tx, m["id"])],
    )
    if m["idea_text"]:
        data["idea"] = m["idea_text"]
    return data


def view(tx, r):
    key = r["id"]
    out = public(r, "local_date", "slot_label", "booking_mode", "state")
    out.update(
        votes=votes(tx, key),
        attendance=attendees(tx, r),
        recommended_recipe_ids=[
            x[0]
            for x in tx.query(
                "select recipe_id from recommend where meal_id=? and withdrawn_at is null",
                key,
            )
        ],
    )
    if row := idea(tx, key):
        out["idea"] = row["body"]
    if m := current(tx, key):
        out.update(active_menu_id=m["id"], menu_version=m["version_no"])
    return out


def count(tx, r):
    return sum(a["planned"] == "home" for a in attendees(tx, r))


def notify(tx, r, title, order=False, extra=False):
    for m in active(tx):
        if m["id"] == tx.mid:
            continue
        if order and not (
            chef(tx, m["id"], r["local_date"])
            or (
                extra
                and tx.first(
                    "select 1 from role where member_id=? and role_key='buyer'", m["id"]
                )
            )
        ):
            continue
        message(
            tx, m["id"], r["id"] + title, title, r["local_date"] + " " + r["slot_label"]
        )


def mine(tx, r):
    return tx.first(
        "select * from attendance where meal_id=? and member_id=?", r["id"], tx.mid
    )


def select(tx, r, b, attendance):
    check(r["state"] in ("open", "confirmed"), "MEAL_CLOSED", 409)
    key = r["id"]
    a = mine(tx, r)
    check(
        (a["row_version"] if a else 0) == b["expected_version"], "VERSION_CONFLICT", 409
    )
    planned = b.get("planned", a["planned"] if a else "home")
    if attendance and planned != "home":
        exists = tx.first(
            "select 1 from vote where meal_id=? and member_id=? and withdrawn_at is null",
            key,
            tx.mid,
        )
        check(
            not exists or b.get("confirm_removal"), "REMOVAL_CONFIRMATION_REQUIRED", 409
        )
    if not attendance or planned != "home":
        tx.query(
            "update vote set withdrawn_at=?,updated_at=?,row_version=row_version+1 where meal_id=? and member_id=? and withdrawn_at is null",
            tx.t,
            tx.t,
            key,
            tx.mid,
        )
    if not attendance:
        check(planned == "home", "NOT_HOME", 409)
        m = current(tx, key)
        accepted = {d["revision_id"] for d in dishes(tx, m["id"])} if m else set()
        new = set()
        for obj in b["votes"]:
            rid = obj["recipe_id"]
            visible(tx, "recipe", rid)
            rev = tx.get("revision", obj["revision_id"])
            check(rev["recipe_id"] == rid and rev["sealed_at"] and rid not in new)
            check((rev["portion_mode"] == "individual") == ("half_units" in obj))
            check(
                not tx.first(
                    "select 1 from vote where meal_id=? and recipe_id=? and revision_id<>? and withdrawn_at is null",
                    key,
                    rid,
                    rev["id"],
                ),
                "VERSION_CONFLICT",
                409,
            )
            new.add(rid)
            tx.add(
                "vote",
                meal_id=key,
                member_id=tx.mid,
                decision="accepted" if rev["id"] in accepted else "pending",
                **obj,
            )
        recommended = {
            x[0]
            for x in tx.query(
                "select recipe_id from recommend where meal_id=? and withdrawn_at is null",
                key,
            )
        }
        if new:
            notify(tx, r, "点餐更新", True, bool(new - recommended))
    if a:
        tx.update("attendance", a, planned=planned)
    else:
        tx.add("attendance", meal_id=key, member_id=tx.mid, planned=planned)
    return tx.update("meal", r)


def confirm(tx, r, b):
    key = r["id"]
    check(r["state"] in ("open", "confirmed"), "MEAL_CLOSED", 409)
    old = current(tx, key)
    if old:
        tx.update("menu", old, deactivated_at=tx.t)
    note = idea(tx, key) if b.get("include_idea") else None
    num = tx.first("select count(*) from menu where meal_id=?", key)[0] + 1
    menu_id = tx.add(
        "menu",
        meal_id=key,
        member_id=tx.mid,
        chef_name=tx.me["nickname"],
        version_no=num,
        confirmed_at=tx.t,
        idea_text=note["body"] if note else None,
    )
    for i, d in enumerate(b["dishes"]):
        rev = tx.get("revision", d["revision_id"])
        check(rev["recipe_id"] == d["recipe_id"] and rev["sealed_at"])
        tx.add("dish", menu_id=menu_id, position=i, revision_id=rev["id"])
    m = tx.update("menu", tx.get("menu", menu_id), sealed_at=tx.t)
    tx.query(
        "update vote set decision=case when revision_id in (select revision_id from dish where menu_id=?) then 'accepted' else 'skipped' end,updated_at=?,row_version=row_version+1 where meal_id=? and withdrawn_at is null",
        menu_id,
        tx.t,
        key,
    )
    notify(tx, r, "菜单已确认")
    return move(tx, r, "confirmed", "confirm"), m


def serve(tx, r, b):
    check(r["state"] == "confirmed", "NOT_CONFIRMED", 409)
    v = votes(tx, r["id"])
    previous = (
        list(
            tx.query(
                "select * from meal where state='serving' and booking_mode='daily'"
            )
        )
        if r["booking_mode"] == "daily" and tx.get("schedule", "family")["end_on_next"]
        else []
    )
    if (
        previous
        or r["local_date"] != local(tx).date().isoformat()
        or any(x["decision"] == "pending" for x in v)
    ):
        check(b.get("confirm_impact"), "IMPACT_CONFIRMATION_REQUIRED", 409)
    for row in previous:
        finish(tx, row, "ended", "next")
    m = current(tx, r["id"])
    n = count(tx, r)
    for a in attendees(tx, r):
        if not tx.first(
            "select 1 from attendance where meal_id=? and member_id=?",
            r["id"],
            a["member_id"],
        ):
            tx.add("attendance", meal_id=r["id"], member_id=a["member_id"])
    sid = tx.add(
        "service",
        meal_id=r["id"],
        menu_id=m["id"],
        member_id=tx.mid,
        started_at=tx.t,
        planned_count=n,
    )
    for d in dishes(tx, m["id"]):
        rows = [x for x in v if x["revision_id"] == d["revision_id"]]
        plan = tx.add(
            "plan",
            service_id=sid,
            dish_id=d["id"],
            batch_no=0,
            planned_count=n,
            total_half_units=sum(x.get("half_units", 0) for x in rows) or None,
        )
        for x in rows:
            tx.add(
                "portion",
                plan_id=plan,
                **{
                    k: x[k]
                    for k in ("member_id", "display_name", "half_units", "note")
                    if k in x
                },
            )
    notify(tx, r, "开饭啦")
    return move(tx, r, "serving", "serve", service=sid)


def additions(tx, r, extra):
    key = r["id"]
    srv = tx.first(
        "select * from service where meal_id=? and ended_at is null and cancelled_at is null",
        key,
    )
    batch = tx.first(
        "select coalesce(max(batch_no),0)+1 from plan where service_id=?", srv["id"]
    )[0]
    old = current(tx, key)
    existing = {d["recipe_id"]: d["revision_id"] for d in dishes(tx, old["id"])}
    changed = {d["recipe_id"]: d for d in extra}
    check(len(changed) == len(extra))
    for rid, d in changed.items():
        rev = tx.get("revision", d["revision_id"])
        check(
            rev["recipe_id"] == rid
            and rev["sealed_at"]
            and existing.get(rid, rev["id"]) == rev["id"]
        )
        check((rev["portion_mode"] == "individual") == ("half_units" in d))
        existing[rid] = rev["id"]
    tx.update("menu", old, deactivated_at=tx.t)
    mid = tx.add(
        "menu",
        meal_id=key,
        member_id=tx.mid,
        chef_name=tx.me["nickname"],
        version_no=old["version_no"] + 1,
        confirmed_at=tx.t,
        idea_text=old["idea_text"],
    )
    for pos, (rid, revision) in enumerate(existing.items()):
        did = tx.add("dish", menu_id=mid, revision_id=revision, position=pos)
        if rid in changed:
            d = changed[rid]
            pid = tx.add(
                "plan",
                service_id=srv["id"],
                dish_id=did,
                batch_no=batch,
                planned_count=srv["planned_count"],
                total_half_units=d.get("half_units"),
            )
            tx.add(
                "portion",
                plan_id=pid,
                member_id=tx.mid,
                display_name=tx.me["nickname"],
                half_units=d.get("half_units"),
                note=d.get("note"),
            )
    tx.update("menu", tx.get("menu", mid), sealed_at=tx.t)
    shopping.sync(tx, key, srv["planned_count"])
    return tx.update("meal", r)


def action(tx, r, b, kind):
    if kind in ("attendance", "my-votes"):
        return select(tx, r, b, kind == "attendance")
    version(r, b)
    key = r["id"]
    if kind == "idea":
        check(r["state"] in ("open", "confirmed"))
        row = idea(tx, key)
        if row:
            tx.update("idea", row, editor_id=tx.mid, body=b["body"])
        else:
            tx.add(
                "idea", meal_id=key, author_id=tx.mid, editor_id=tx.mid, body=b["body"]
            )
        return tx.update("meal", r)
    if kind == "actual-attendance":
        check(r["state"] == "serving")
        a = mine(tx, r)
        check(a)
        tx.update("attendance", a, actual=b["actual"])
        return tx.update("meal", r)
    if kind == "endings":
        check(b["confirmed"] and not r["closed_at"])
        return finish(tx, r, "ended", "manual")
    check(chef(tx, tx.mid, r["local_date"]), "FORBIDDEN", 403)
    if kind == "recommendations":
        check(r["state"] in ("open", "confirmed"))
        tx.query(
            "update recommend set withdrawn_at=?,updated_at=?,row_version=row_version+1 where meal_id=? and withdrawn_at is null",
            tx.t,
            tx.t,
            key,
        )
        for rid in b["recipe_ids"]:
            visible(tx, "recipe", rid)
            tx.add("recommend", meal_id=key, recipe_id=rid, member_id=tx.mid)
        return tx.update("meal", r)
    if kind == "cancellations":
        check(r["state"] == "confirmed")
        tx.update("menu", current(tx, key), deactivated_at=tx.t)
        tx.query(
            "update vote set decision='pending',updated_at=?,row_version=row_version+1 where meal_id=? and withdrawn_at is null",
            tx.t,
            key,
        )
        return move(tx, r, "open", "cancel")
    if kind == "services":
        return serve(tx, r, b)
    if kind == "service-cancellations":
        check(r["state"] == "serving")
        srv = tx.first(
            "select * from service where meal_id=? and cancelled_at is null and ended_at is null",
            key,
        )
        tx.update("service", srv, cancelled_at=tx.t)
        return move(tx, r, "confirmed", "cancel_service", service=srv["id"])
    if kind == "reopenings":
        check(
            r["state"] == "ended"
            and r["close_reason"] == "manual"
            and not due(tx, r, tx.get("schedule", "family"))
        )
        check(
            not tx.first("select 1 from meal where state='serving'"),
            "ALREADY_SERVING",
            409,
        )
        srv = tx.first(
            "select * from service where meal_id=? and ended_at=? and cancelled_at is null order by rowid desc",
            key,
            r["closed_at"],
        )
        check(srv, "NOT_SERVED", 409)
        tx.update("service", srv, ended_at=None)
        return move(tx, r, "serving", "reopen", service=srv["id"])
    if kind == "additions":
        check(r["state"] == "serving" and b["dishes"])
        return additions(tx, r, b["dishes"])
    raise ValueError()


def routes(route):
    @route("GET", "hall")
    def hall(tx, b, p):
        keys = rotate(tx)
        rows = [view(tx, tx.get("meal", k)) for k in keys]
        rows.extend(
            view(tx, r)
            for r in tx.query(
                "select * from meal where closed_at is null and (booking_mode='special' or cutoff_at is not null) order by local_date"
            )
        )

        return dict(
            meals=rows,
            tasks=tasks(tx),
            unread_count=tx.first(
                "select count(*) from message where member_id=? and read_at is null",
                tx.mid,
            )[0],
            current_meal_id=next(
                (r["id"] for r in rows if r["state"] == "serving"), keys[1]
            ),
            default_order_meal_id=keys[1],
        )

    @route("GET", "meals")
    def meals(tx, b, p):
        current = rotate(tx)
        scope = tx.params.get("scope")
        check(scope in (None, "current", "future", "history", "custom", "special"))

        def matches(row):
            if tx.params.get("local_date", row["local_date"]) != row["local_date"]:
                return False
            if scope is None:
                return True
            if scope == "current":
                return row["id"] in current
            if row["closed_at"]:
                return scope == "history"
            if row["booking_mode"] == "special":
                return scope == "special"
            if row["cutoff_at"]:
                return scope == "custom"
            return scope == "future" and row["id"] not in current

        return [
            view(tx, r)
            for r in tx.query("select * from meal order by local_date,rowid")
            if matches(r)
        ]

    @route("POST", "meals")
    def create(tx, b, p):
        return view(tx, tx.get("meal", book(tx, b)))

    def lookup(tx, p):
        rotate(tx)
        return tx.get("meal", p["id"])

    @route("GET", "meals/{id}")
    def detail(tx, b, p):
        return view(tx, lookup(tx, p))

    @route("GET", "meals/{id}/my-votes")
    def own(tx, b, p):
        r = lookup(tx, p)
        a = mine(tx, r)
        rows = [
            {
                k: v
                for k, v in x.items()
                if k in ("recipe_id", "revision_id", "half_units", "note")
            }
            for x in votes(tx, r["id"])
            if x["member_id"] == tx.mid
        ]
        return dict(version=a["row_version"] if a else 0, votes=rows)

    @route("GET", "meals/{id}/attendance")
    def attendance(tx, b, p):
        data = own(tx, b, p)
        a = mine(tx, tx.get("meal", p["id"]))
        return dict(
            version=data["version"],
            planned=a["planned"] if a else "home",
            remove_recipe_ids=[x["recipe_id"] for x in data["votes"]],
        )

    @route("GET", "meals/{id}/menus")
    def menus(tx, b, p):
        r = lookup(tx, p)
        return [
            menu(tx, r, m)
            for m in tx.query(
                "select * from menu where meal_id=? order by version_no desc", r["id"]
            )
        ]

    @route("GET", "meals/{id}/menus/{menu_id}")
    def history(tx, b, p):
        return menu(tx, lookup(tx, p), tx.get("menu", p["menu_id"]))

    @route("GET", "meals/{id}/preparation")
    def preparation(tx, b, p):
        r = lookup(tx, p)
        check(chef(tx, tx.mid, r["local_date"]), "FORBIDDEN", 403)
        groups = defaultdict(list)
        for vote in votes(tx, r["id"]):
            groups[vote["member_id"]].append(vote)
        return dict(
            version=r["row_version"],
            members=[dict(member_id=k, votes=v) for k, v in groups.items()],
        )

    @route("GET", "meals/{id}/diet-warnings")
    def warnings(tx, b, p):
        r = lookup(tx, p)
        return [
            dict(x)
            for x in tx.query(
                "select distinct v.recipe_id,d.member_id,d.keyword from vote v join part p on p.revision_id=v.revision_id join diet d on instr(p.ingredient_text,d.keyword)>0 where v.meal_id=? and v.withdrawn_at is null",
                r["id"],
            )
        ]

    @route("POST", "meals/{id}/confirmations")
    def publish(tx, b, p):
        r = lookup(tx, p)
        check(chef(tx, tx.mid, r["local_date"]), "FORBIDDEN", 403)
        version(r, b)
        row, m = confirm(tx, r, b)
        shopping.sync(tx, r["id"], count(tx, row))
        return menu(tx, row, m)

    def register(kind, method):
        @route(method, "meals/{id}/" + kind)
        def handle(tx, b, p):
            row = action(tx, lookup(tx, p), b, kind)
            if kind in ("attendance", "my-votes", "cancellations"):
                shopping.sync(tx, row["id"], count(tx, row))
            return view(tx, row)

    for name in [
        "attendance",
        "my-votes",
        "actual-attendance",
        "recommendations",
        "idea",
    ]:
        register(name, "PUT")
    for name in [
        "cancellations",
        "services",
        "service-cancellations",
        "endings",
        "reopenings",
        "additions",
    ]:
        register(name, "POST")
