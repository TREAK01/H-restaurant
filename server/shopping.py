from collections import defaultdict

from catalog import fields, visible
from family import local
from store import check, public, version


def latest(tx, key):
    return tx.first(
        "select * from demand where item_id=? order by version_no desc", key
    )


def demand(tx, item, amount, unit, unknown, reason):
    last = latest(tx, item)
    return tx.add(
        "demand",
        item_id=item,
        version_no=last["version_no"] + 1 if last else 1,
        amount_scaled=amount,
        unit_label=tx.get("unit", unit)["symbol"] if unit else None,
        has_unknown=int(unknown),
        change_reason=reason,
    )


def sync(tx, meal, people):
    groups = defaultdict(list)
    votes = defaultdict(list)
    for v in tx.query(
        "select * from vote where meal_id=? and withdrawn_at is null and decision!='skipped'",
        meal,
    ):
        votes[v["recipe_id"]].append(v)
    dishes = {
        r["recipe_id"]: r
        for r in tx.query(
            "select d.*,r.recipe_id from dish d join revision r on r.id=d.revision_id join menu m on m.id=d.menu_id where m.meal_id=? and m.deactivated_at is null",
            meal,
        )
    }
    for key in votes.keys() | dishes.keys():
        dish = dishes.get(key)
        rows = votes[key]
        ref = dish or rows[0]
        rev = tx.get("revision", ref["revision_id"])
        halves = (
            2 * people
            if rev["portion_mode"] == "shared"
            else sum(v["half_units"] or 0 for v in rows)
        )
        if dish:
            plans = list(
                tx.query(
                    "select p.* from plan p join service s on s.id=p.service_id join dish d on d.id=p.dish_id where s.meal_id=? and s.ended_at is null and s.cancelled_at is null and d.revision_id=?",
                    meal,
                    rev["id"],
                )
            )
            if plans:
                halves = sum(
                    p["total_half_units"]
                    or (
                        p["planned_count"] * 2 if rev["portion_mode"] == "shared" else 0
                    )
                    for p in plans
                )
        for part in tx.query(
            "select * from part where revision_id=? and purpose='ingredient'", rev["id"]
        ):
            symbol = part["unit_id"]
            unit = {"kg": "g", "l": "ml"}.get(symbol, symbol)
            raw = (
                (part["amount_scaled"] or 0) * halves * (1000 if symbol != unit else 1)
            )
            groups[
                part["ingredient_text"], unit, "confirmed" if dish else "pending"
            ].append(
                (
                    part["id"],
                    halves,
                    raw,
                    dish["id"] if dish else None,
                    None if dish else ref["id"],
                )
            )
    old = {
        (i["ingredient_text"], i["unit_id"], i["stage"]): i
        for i in tx.query(
            "select * from item where meal_id=? and archived_at is null", meal
        )
    }
    for key, parts in groups.items():
        name, unit, stage = key
        amount = (sum(p[2] for p in parts) + 1) // 2 or None
        unknown = any(not p[2] for p in parts)
        row = old.pop(key, None)
        if not row and stage == "confirmed" and (name, unit, "pending") not in groups:
            row = old.pop((name, unit, "pending"), None)
        if row:
            prev = latest(tx, row["id"])
            sources = [
                tuple(x)
                for x in tx.query(
                    "select part_id,multiplier_half,dish_id,vote_id from source where demand_id=?",
                    prev["id"],
                )
            ]
            if (
                row["stage"] == stage
                and prev["amount_scaled"] == amount
                and prev["has_unknown"] == unknown
                and sorted(sources)
                == sorted((p, h, d, v) for p, h, _, d, v in parts if h)
            ):
                continue
            item = tx.update(
                "item", row, stage=stage, review_needed=int(row["status"] != "needed")
            )["id"]
        else:
            item = tx.add(
                "item",
                meal_id=meal,
                unit_id=unit,
                kind="auto",
                ingredient_text=name,
                unit_group=unit or "unknown",
                stage=stage,
            )
        did = demand(tx, item, amount, unit, unknown, "menu")
        for part, h, raw, d, v in parts:
            if h:
                tx.add(
                    "source",
                    demand_id=did,
                    part_id=part,
                    multiplier_half=h,
                    dish_id=d,
                    vote_id=v,
                    amount_scaled=(raw + 1) // 2 or None,
                )
    for row in old.values():
        tx.update("item", row, archived_at=tx.t)


def item_view(tx, r):
    d = latest(tx, r["id"])
    out = public(r, "kind", "status", "meal_id", "unit_id", "ingredient_text", "stage")
    if r["kind"] == "custom":
        out.update(
            ingredient_text=tx.first(
                "select name from custom where item_id=?", r["id"]
            )[0],
            stage="confirmed",
        )
    out.update(
        review_needed=bool(r["review_needed"]),
        has_unknown=bool(d["has_unknown"]),
        demand_id=d["id"],
        **fields(d, "amount_scaled"),
    )
    history = [
        dict(
            operation_id=x["id"],
            actor=x["member_id"],
            actor_name=x["actor_name"],
            status=x["next_status"],
        )
        for x in tx.query(
            "select * from purchase where item_id=? order by rowid", r["id"]
        )
    ]
    if history:
        last = history[-1]
        out.update(
            history=history,
            operation_id=last["operation_id"],
            operator_name=last["actor_name"],
        )
        if r["status"] == "bought":
            buyer = tx.first(
                "select * from purchase where item_id=? and next_status='bought' and action not in ('review','undo') order by rowid desc",
                r["id"],
            )
            if buyer:
                out.update(buyer_name=buyer["actor_name"], buyer_id=buyer["member_id"])
    return out


def mark(tx, r, b, batch=None):
    if r["meal_id"]:
        from timing import due

        m = tx.get("meal", r["meal_id"])
        check(
            not m["closed_at"] and not due(tx, m, tx.get("schedule", "family")),
            "MEAL_CLOSED",
            409,
        )
    elif r["status"] not in ("bought", "available"):
        check(
            tx.first("select due_date from custom where item_id=?", r["id"])[0]
            >= local(tx).date().isoformat(),
            "ORDER_EXPIRED",
            409,
        )
    version(r, b)
    check(
        not r["archived_at"] and latest(tx, r["id"])["id"] == b["demand_id"],
        "DEMAND_CHANGED",
        409,
    )
    action = b["action"]
    new = {
        "buy": "bought",
        "supplement": "bought",
        "missing": "missing",
        "available": "available",
        "review": r["status"],
    }.get(action)
    correct = None
    if action in ("undo", "correct"):
        last = tx.first(
            "select * from purchase where item_id=? order by rowid desc", r["id"]
        )
        check(
            last
            and last["id"] == b.get("corrects_id")
            and last["demand_id"] == b["demand_id"],
            "VERSION_CONFLICT",
            409,
        )
        correct = last["id"]
        if action == "undo":
            check(last["member_id"] == tx.mid, "FORBIDDEN", 403)
            new = last["previous_status"]
        else:
            check(b.get("confirmed"))
            new = b.get("next_status")
    elif action == "review":
        check(r["review_needed"])
    elif action == "buy":
        check(
            r["status"] != "bought" and not r["review_needed"], "REVIEW_REQUIRED", 409
        )
    check(new)
    tx.add(
        "purchase",
        item_id=r["id"],
        member_id=tx.mid,
        actor_name=tx.me["nickname"],
        action=action,
        previous_status=r["status"],
        next_status=new,
        demand_id=b["demand_id"],
        corrects_id=correct,
        batch_id=batch,
        detail=b.get("detail"),
    )
    return item_view(tx, tx.update("item", r, status=new, review_needed=0))


def expire_orders(tx):
    for c in list(
        tx.query(
            "select c.* from custom c join item i on i.id=c.item_id where i.archived_at is null and i.status not in ('bought','available') and c.due_date<?",
            local(tx).date().isoformat(),
        )
    ):
        tx.update("custom", c, archive_reason="expired")
        tx.update("item", tx.get("item", c["item_id"]), archived_at=tx.t)


def routes(route):
    @route("GET", "items")
    def items(tx, b, p):
        from timing import rotate

        rotate(tx)
        expire_orders(tx)
        meal = tx.params.get("meal_id")
        return [
            item_view(tx, r)
            for r in tx.query(
                "select * from item where archived_at is null and ((? is null and (meal_id is null or exists(select 1 from meal where id=item.meal_id and closed_at is null))) or meal_id=?) order by stage='pending',rowid",
                meal,
                meal,
            )
        ]

    @route("GET", "items/{id}")
    def detail(tx, b, p):
        return item_view(tx, tx.get("item", p["id"]))

    @route("POST", "items/{id}/purchases")
    def purchase(tx, b, p):
        return mark(tx, tx.get("item", p["id"]), b)

    @route("POST", "batches")
    def batch(tx, b, p):
        key = tx.add("batch", member_id=tx.mid, operation_key=tx.request_id)
        out = []
        for obj in b["items"]:
            r = tx.get("item", obj["item_id"])
            check(
                r["stage"] == "confirmed"
                and r["status"] == "needed"
                and not r["review_needed"]
            )
            if out:
                check(
                    (r["ingredient_text"], r["unit_id"])
                    == (out[0]["ingredient_text"], out[0].get("unit_id"))
                )
            out.append(mark(tx, r, dict(obj, action="buy"), key))
        check(len(out) >= 2)
        return dict(batch_id=key, items=out)

    @route("POST", "batches/{id}/reversals")
    def reverse(tx, b, p):
        check(
            b["confirmed"] and tx.get("batch", p["id"])["member_id"] == tx.mid,
            "FORBIDDEN",
            403,
        )
        result = dict(reversed=[], skipped=[])
        for x in tx.query("select * from purchase where batch_id=?", p["id"]):
            r = tx.get("item", x["item_id"])
            view = item_view(tx, r)
            if (
                r["archived_at"]
                or (r["meal_id"] and tx.get("meal", r["meal_id"])["closed_at"])
                or view["operation_id"] != x["id"]
                or view["demand_id"] != x["demand_id"]
            ):
                result["skipped"].append(r["id"])
            else:
                mark(
                    tx,
                    r,
                    dict(
                        action="undo",
                        corrects_id=x["id"],
                        expected_version=view["version"],
                        demand_id=x["demand_id"],
                    ),
                )
                result["reversed"].append(r["id"])
        return result

    @route("GET", "custom-orders")
    def orders(tx, b, p):
        expire_orders(tx)
        archived = tx.params.get("archived") == "true"
        return [
            dict(
                **public(r, "unit_id", "status"),
                **fields(c, "name", "amount_scaled", "due_date", "note", "member_id"),
            )
            for c in tx.query("select * from custom")
            if bool((r := tx.get("item", c["item_id"]))["archived_at"]) == archived
        ]

    @route("POST", "custom-orders")
    @route("PUT", "custom-orders/{id}")
    def order(tx, b, p):
        data = {
            k: b.get(k)
            for k in ("name", "amount_scaled", "unit_id", "note", "due_date")
        }
        expire_orders(tx)
        check(data["due_date"] >= local(tx).date().isoformat() and data["name"].strip())
        visible(tx, "unit", data["unit_id"])
        if not b.get("allow_duplicate"):
            check(
                not tx.first(
                    "select 1 from custom c join item i on i.id=c.item_id where i.archived_at is null and c.name=? and c.due_date=? and i.id<>?",
                    data["name"],
                    data["due_date"],
                    p.get("id", ""),
                ),
                "POSSIBLE_DUPLICATE",
                409,
            )
        if p:
            r = tx.get("item", p["id"])
            version(r, b)
            c = tx.first("select * from custom where item_id=?", p["id"])
            check(
                c
                and c["member_id"] == tx.mid
                and not r["archived_at"]
                and r["status"] == "needed",
                "FORBIDDEN",
                403,
            )
            tx.update("custom", c, **data)
            key = tx.update("item", r, unit_id=data["unit_id"])["id"]
        else:
            key = tx.add("item", kind="custom", unit_id=data["unit_id"])
            tx.add("custom", item_id=key, member_id=tx.mid, **data)
        demand(tx, key, data["amount_scaled"], data["unit_id"], False, "custom")
        return item_view(tx, tx.get("item", key))

    @route("PUT", "custom-orders/{id}/archive")
    def archive(tx, b, p):
        r = tx.get("item", p["id"])
        version(r, b)
        c = tx.first("select * from custom where item_id=?", r["id"])
        check(c and c["member_id"] == tx.mid, "FORBIDDEN", 403)
        restore = b["action"] == "restore"
        check(bool(r["archived_at"]) == restore)
        if restore:
            check(
                c["archive_reason"] != "expired"
                and c["due_date"] >= local(tx).date().isoformat(),
                "ORDER_EXPIRED",
                409,
            )
            check(
                not tx.first(
                    "select 1 from custom c join item i on i.id=c.item_id where i.archived_at is null and c.name=? and c.due_date=?",
                    c["name"],
                    c["due_date"],
                ),
                "POSSIBLE_DUPLICATE",
                409,
            )
        if not restore:
            check(
                (b["action"] == "archive") == (r["status"] in ("bought", "available"))
            )
        tx.update("custom", c, archive_reason=None if restore else b["action"])
        return item_view(
            tx, tx.update("item", r, archived_at=None if restore else tx.t)
        )
