import secrets

from store import DAY, check, iso, public


def issue(s, tx, account_id=None):
    if account_id:
        check(tx.get("account", account_id)["status"] == "active")
        tx.query(
            "UPDATE code SET revoked_at=?,updated_at=?,row_version=row_version+1 WHERE account_id=? AND used_at IS NULL AND revoked_at IS NULL",
            tx.t,
            tx.t,
            account_id,
        )
    value = secrets.token_urlsafe(18)
    end = tx.t + 900000
    key = tx.add(
        "code",
        purpose="replace" if account_id else "register",
        account_id=account_id,
        digest=s.digest("code:" + value),
        expires_at=end,
    )
    return dict(code_id=key, code=value, expires_at=iso(end))


def revoke(tx, binding):
    tx.update("binding", binding, revoked_at=tx.t)
    for table, field in [("session", "revoked_at"), ("channel", "disabled_at")]:
        tx.query(
            f"UPDATE {table} SET {field}=?,updated_at=?,row_version=row_version+1 WHERE binding_id=? AND {field} IS NULL",
            tx.t,
            tx.t,
            binding["id"],
        )


def join(s, tx, scope, b, replace):
    c = tx.first(
        "SELECT * FROM code WHERE digest=? AND purpose=? AND used_at IS NULL AND revoked_at IS NULL AND expires_at>?",
        scope,
        "replace" if replace else "register",
        tx.t,
    )
    check(c, "CODE_UNAVAILABLE")
    check(0 < len(b["device_label"].strip()) <= 80)
    if replace:
        account = c["account_id"]
        a = tx.get("account", account)
        check(a["status"] == "active", "CODE_UNAVAILABLE")
        member = tx.first("select id from member where account_id=?", account)[0]
        old = tx.first(
            "SELECT * FROM binding WHERE account_id=? AND revoked_at IS NULL", account
        )
        if old:
            revoke(tx, old)
        tx.update("account", a)
    else:
        name = b["nickname"].strip()
        check(0 < len(name) <= 40)
        account = tx.add("account")
        member = tx.add("member", account_id=account, nickname=name)
        from family import refresh_people

        refresh_people(tx)
    tx.update("code", c, used_at=tx.t)
    binding = tx.add(
        "binding",
        account_id=account,
        code_id=c["id"],
        device_label=b["device_label"].strip(),
        activated_at=tx.t,
    )
    token = secrets.token_urlsafe(32)
    end = tx.t + 30 * DAY
    tx.add(
        "session",
        binding_id=binding,
        token_digest=s.digest("session:" + token),
        expires_at=end,
    )
    return dict(
        member_id=member, binding_id=binding, session_token=token, expires_at=iso(end)
    )


def authenticate(s, tx, header):
    check(header.startswith("Bearer "), "SESSION_EXPIRED", 401)
    session = tx.first(
        "SELECT * FROM session WHERE token_digest=?", s.digest("session:" + header[7:])
    )
    check(session, "SESSION_EXPIRED", 401)
    binding = tx.get("binding", session["binding_id"])
    account = tx.get("account", binding["account_id"])
    check(
        session["revoked_at"] is None
        and binding["revoked_at"] is None
        and account["status"] == "active",
        "DEVICE_REVOKED",
        401,
    )
    check(tx.t < session["expires_at"], "SESSION_EXPIRED", 401)
    tx.session, tx.binding = session, binding
    tx.me = tx.first("SELECT * FROM member WHERE account_id=?", account["id"])
    tx.mid = tx.me["id"]
    tx.roles = roles(tx, tx.mid)


def roles(tx, mid):
    return [r[0] for r in tx.query("select role_key from role where member_id=?", mid)]


def member(tx, row):
    m = public(row, "nickname", "file_id")
    m["roles"] = roles(tx, row["id"])
    m["keywords"] = [
        r[0] for r in tx.query("select keyword from diet where member_id=?", row["id"])
    ]
    return m


def routes(route):
    @route("GET", "me")
    def me(tx, b, p):
        return dict(
            member_id=tx.mid,
            nickname=tx.me["nickname"],
            roles=tx.roles,
            binding_id=tx.binding["id"],
            version=tx.me["row_version"],
            permissions=["vote", "purchase", "task"] + tx.roles,
            session_expires_at=iso(tx.session["expires_at"]),
        )

    @route("POST", "sessions/current/renewals")
    def renew(tx, b, p):
        return dict(
            expires_at=iso(
                tx.update("session", tx.session, expires_at=tx.t + 30 * DAY)[
                    "expires_at"
                ]
            )
        )

    @route("POST", "bindings/current/revocations")
    def logout(tx, b, p):
        revoke(tx, tx.binding)
        tx.update("account", tx.get("account", tx.me["account_id"]))
