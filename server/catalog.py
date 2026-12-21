from store import check, public, version


def visible(tx, table, key):
    r = tx.get(table, key)
    check(r["retired_at"] is None, "RETIRED", 409)
    return r


def fields(row, *names):
    return {k: row[k] for k in names if row[k] is not None}


def view(tx, r, revision=None):
    v = (
        tx.get("revision", revision)
        if revision
        else tx.first(
            "select * from revision where recipe_id=? and sealed_at is not null order by revision_no desc",
            r["id"],
        )
    )
    check(v and v["recipe_id"] == r["id"] and v["sealed_at"], "NOT_FOUND", 404)
    parts = [
        fields(p, "ingredient_text", "purpose", "amount_scaled", "unit_id")
        for p in tx.query(
            "select * from part where revision_id=? order by position", v["id"]
        )
    ]
    return dict(
        **public(r),
        **fields(v, "name", "category_id", "portion_mode", "file_id"),
        instructions=v["instructions"] or "",
        notes=v["notes"] or "",
        revision_id=v["id"],
        retired=r["retired_at"] is not None,
        parts=parts,
    )


def save(tx, r, b):
    c = visible(tx, "category", b["category_id"])
    name = b["name"].strip()
    check(name and len(name) <= 100)
    if b.get("file_id"):
        from photos import attach

        existing = tx.first(
            "select 1 from revision where recipe_id=? and file_id=? and sealed_at is not null",
            r["id"],
            b["file_id"],
        )
        if not existing:
            attach(tx, b["file_id"])
    num = tx.first("select count(*) from revision where recipe_id=?", r["id"])[0] + 1
    key = tx.add(
        "revision",
        member_id=tx.mid,
        recipe_id=r["id"],
        revision_no=num,
        category_id=c["id"],
        category_label=c["label"],
        portion_mode=b["portion_mode"],
        name=name,
        instructions=b.get("instructions"),
        notes=b.get("notes"),
        file_id=b.get("file_id"),
    )
    for i, part in enumerate(b["parts"]):
        unit = (
            visible(tx, "unit", part["unit_id"])["symbol"]
            if part.get("unit_id")
            else None
        )
        check(part["ingredient_text"].strip())
        tx.add("part", revision_id=key, position=i, unit_label=unit, **part)
    tx.update("revision", tx.get("revision", key), sealed_at=tx.t)
    return view(tx, r)


def dictionary(route, path, table, columns):
    @route("GET", path)
    def all_rows(tx, b, p):
        return [
            public(r, *columns)
            for r in tx.query(
                f"select * from {table} where retired_at is null order by "
                + ("sort_order" if table == "category" else "rowid")
            )
        ]

    @route("POST", path)
    @route("PUT", path + "/{id}")
    def write(tx, b, p):
        data = {k: b.get(k) for k in columns}
        check(data[columns[0]].strip())
        if table == "slot":
            check(data["kind"] == "custom" or p)
        if table == "unit":
            data.update(dimension="custom", scale=1)
        if p:
            r = tx.get(table, p["id"])
            version(r, b)
            if table == "unit":
                check(r["dimension"] == "custom")
            if table == "slot":
                check(r["kind"] == data["kind"])
            return public(tx.update(table, r, **data), *columns)
        if table == "slot":
            data["schedule_id"] = "family"
        return public(tx.get(table, tx.add(table, **data)), *columns)


def retirement(route, path, table):
    @route("PUT", path + "/{id}/retirement")
    def retire(tx, b, p):
        r = tx.get(table, p["id"])
        version(r, b)
        if table == "slot":
            check(r["kind"] == "custom")
        if table == "unit":
            check(r["dimension"] == "custom")
        return dict(
            version=tx.update(table, r, retired_at=tx.t if b["retired"] else None)[
                "row_version"
            ]
        )


def routes(route):
    for table, cols in [
        ("unit", ["symbol"]),
        ("category", ["label", "sort_order"]),
        (
            "slot",
            ["label", "kind", "window_start_min", "window_end_min", "duration_min"],
        ),
    ]:
        path = "categories" if table == "category" else table + "s"
        dictionary(route, path, table, cols)
        retirement(route, path, table)
    retirement(route, "recipes", "recipe")

    @route("POST", "recipes")
    def create(tx, b, p):
        return save(tx, tx.get("recipe", tx.add("recipe", member_id=tx.mid)), b)

    @route("GET", "recipes")
    def recipes(tx, b, p):
        q = tx.params.get("q", "").casefold()
        result = []
        for r in tx.query("select * from recipe where retired_at is null"):
            if tx.params.get("favorite") == "true" and not tx.first(
                "select 1 from favorite where member_id=? and recipe_id=?",
                tx.mid,
                r["id"],
            ):
                continue
            v = view(tx, r)
            if tx.params.get("category_id", v["category_id"]) != v["category_id"]:
                continue
            if q and not any(
                q in name.casefold()
                for name in [v["name"]]
                + [part["ingredient_text"] for part in v["parts"]]
            ):
                continue
            result.append(v)
        return result

    @route("GET", "recipes/{id}")
    @route("GET", "recipes/{id}/revisions/{revision_id}")
    def detail(tx, b, p):
        return view(tx, tx.get("recipe", p["id"]), p.get("revision_id"))

    @route("GET", "recipes/{id}/revisions")
    def history(tx, b, p):
        r = tx.get("recipe", p["id"])
        return [
            view(tx, r, v[0])
            for v in tx.query(
                "select id from revision where recipe_id=? order by revision_no desc",
                p["id"],
            )
        ]

    @route("POST", "recipes/{id}/revisions")
    @route("POST", "recipes/{id}/restorations")
    def edit(tx, b, p):
        r = visible(tx, "recipe", p["id"])
        version(r, b)
        if "revision_id" in b:
            check(b["confirmed"])
            b = view(tx, r, b["revision_id"])
        return save(tx, tx.update("recipe", r), b)

    @route("PUT", "me/favorites/{recipe_id}")
    def favorite(tx, b, p):
        key = p["recipe_id"]
        visible(tx, "recipe", key)
        tx.query("delete from favorite where member_id=? and recipe_id=?", tx.mid, key)
        if b["favorite"]:
            tx.add("favorite", member_id=tx.mid, recipe_id=key)
        return b
