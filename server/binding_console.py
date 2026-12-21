"""Interactive Windows shortcuts. Use the existing loopback admin API and its audit trail."""

import asyncio
import getpass
import http.client
import json
import os
from pathlib import Path
import secrets
import ssl
import subprocess
import sys
from datetime import datetime
from urllib.parse import urlsplit


class AdminError(Exception):
    pass


def issue_code(admin, ca, replacing, ask=input, password=getpass.getpass):
    url = urlsplit(admin)
    if url.scheme != "https" or url.hostname != "127.0.0.1":
        raise AdminError("管理端必须在本机。")
    name = ask("管理员名称（回车取消） ").strip()
    if not name:
        return None
    secret = password("管理员密码（输入时不显示） ")
    conn = http.client.HTTPSConnection(
        url.hostname,
        url.port,
        context=ssl.create_default_context(cafile=str(ca)),
        timeout=10,
    )
    headers = {"Origin": admin, "Content-Type": "application/json"}

    def request(path, body=None):
        headers["Idempotency-Key"] = secrets.token_hex(16)
        conn.request(
            "GET" if body is None else "POST",
            "/admin/api/v1/" + path,
            None if body is None else json.dumps(body),
            headers,
        )
        response = conn.getresponse()
        raw = response.read()
        if response.status == 204:
            return None
        if response.status >= 400:
            raise AdminError(
                {
                    401: "登录失败，请核对管理员名称和密码。",
                    429: "尝试次数过多，请稍后再试。",
                    409: "状态已变化，请重新核对。",
                }.get(response.status, "操作未完成，请在本机管理后台核对。")
            )
        if path == "sessions":
            headers["Cookie"] = response.getheader("Set-Cookie").split(";")[0]
        return json.loads(raw)["data"]

    try:
        session = request("sessions", dict(login_name=name, password=secret))
        headers["X-CSRF-Token"] = session["csrf_token"]
        data = {"purpose": "register"}
        if replacing:
            accounts = [r for r in request("accounts") if r["status"] == "active"]
            for i, a in enumerate(accounts, 1):
                label = f"{a['nickname']} · {a.get('device_label', '未绑定')} · {a['id'][-6:]}"
                print(i, "".join(ch for ch in label if ch.isprintable()))
            if not accounts:
                raise AdminError("尚无成员，请按 B 生成首次绑定码。")
            choice = ask("核对原成员后输入序号（回车取消） ").strip()
            if not choice:
                return None
            if choice not in map(str, range(1, len(accounts) + 1)):
                raise AdminError("序号无效。")
            a = accounts[int(choice) - 1]
            if (
                ask("新机绑定后旧机将退出。输入 Y 确认签发换机码 ").strip().upper()
                != "Y"
            ):
                return None
            data = dict(
                purpose="replace",
                account_id=a["id"],
                expected_version=a["version"],
                admin_password=secret,
            )
        return request("codes", data)
    finally:
        if "X-CSRF-Token" in headers:
            try:
                request("sessions/current/revocations", {})
            except (OSError, AdminError, http.client.HTTPException):
                pass
        conn.close()


def shortcuts(store, admin, key):
    if key == "c":
        path = store.root / "pairing.json"
        subprocess.run(
            [str(Path(os.environ["SystemRoot"]) / "System32/clip.exe")],
            input=path.read_bytes(),
            check=True,
            timeout=5,
        )
        print("已复制手机连接资料。请单独发送，不要和一次性码一起分享。")
        return
    result = issue_code(admin, store.root / "tls/ca.pem", key == "r")
    if result:
        expiry = (
            datetime.fromisoformat(result["expires_at"])
            .astimezone()
            .strftime("%H:%M:%S")
        )
        print("\n", "换机码" if key == "r" else "新成员绑定码", "  ", result["code"])
        print(f"一次有效，{expiry} 到期。请勿分享窗口截图。\n", flush=True)


async def console(store, admin):
    if sys.platform != "win32" or not sys.stdin or not sys.stdin.isatty():
        return
    import msvcrt

    while True:
        print(
            "\n手机绑定   [C] 复制连接资料   [B] 生成绑定码   [R] 老成员换机码",
            flush=True,
        )
        while True:
            await asyncio.sleep(0.15)
            if not msvcrt.kbhit():
                continue
            key = msvcrt.getwch().lower()
            if key in ("\x00", "\xe0"):
                msvcrt.getwch()
            elif key in ("b", "c", "r"):
                break
        try:
            await asyncio.to_thread(shortcuts, store, admin, key)
        except AdminError as err:
            print(err)
        except (
            EOFError,
            OSError,
            ValueError,
            http.client.HTTPException,
            subprocess.SubprocessError,
        ):
            print("操作未完成。请使用本机管理后台。")
