"""Single-console supervisor for a household and its loopback-only admin UI."""

import argparse
import asyncio
import base64
import getpass
import hashlib
import ipaddress
import json
import os
import secrets
import socket
import ssl
import sys
import tempfile
from contextlib import ExitStack, nullcontext
from datetime import UTC, datetime
from pathlib import Path
from urllib.request import build_opener, ProxyHandler, HTTPSHandler

import uvicorn
from cryptography import x509
from cryptography.hazmat.primitives.serialization import Encoding

from admin import create_admin, setup
from binding_console import console
from app import create_app
from certificates import issue_tls
from review import pending
from store import Store, DEFAULT, Problem

LOCAL = "127.0.0.1"


def choose_host():
    candidates = [LOCAL]
    try:
        for entry in socket.getaddrinfo(socket.gethostname(), None, socket.AF_INET):
            ip = ipaddress.ip_address(entry[4][0])
            if (
                ip.is_private
                and not (
                    ip.is_loopback
                    or ip.is_link_local
                    or ip.is_unspecified
                    or ip.is_multicast
                )
                and str(ip) not in candidates
            ):
                candidates.append(str(ip))
    except OSError:
        pass
    print("首次设置 · 请选择家庭服务地址。手机连接请选择与手机同一 Wi-Fi 的地址。")
    for i, value in enumerate(candidates, 1):
        print(
            f"  {i}. {value}  " + ("仅本机" if value == LOCAL else "局域网，请核对网卡")
        )
    while True:
        choice = input("输入序号或本机的局域网 IPv4 地址 [默认 1] ").strip() or "1"
        if choice in map(str, range(1, len(candidates) + 1)):
            return candidates[int(choice) - 1]
        try:
            ip = ipaddress.IPv4Address(choice)
            if ip.is_private and not (
                ip.is_multicast or ip.is_unspecified or ip.is_link_local
            ):
                with socket.socket() as probe:
                    probe.bind((str(ip), 0))
                return str(ip)
        except (ValueError, OSError):
            pass
        print("地址无效或未分配到本机，请重新选择。")


def identity(store):
    with store.tx() as tx:
        if tx.first("select 1 from admin where status='active'"):
            return
    print("首次设置 · 创建独立管理员账号。密码输入时不显示字符。")
    while True:
        name = input("管理员名称 ").strip()
        if not 0 < len(name) <= 64:
            continue
        pw = getpass.getpass("管理员密码（至少 12 位） ")
        if len(pw) >= 12 and pw == getpass.getpass("确认密码 "):
            setup(store, name, pw)
            return
        print("密码过短或两次输入不一致，请重试。")


def certificate(folder, name):
    cert = x509.load_pem_x509_certificate((folder / (name + ".pem")).read_bytes())
    if not cert.not_valid_before_utc <= datetime.now(UTC) < cert.not_valid_after_utc:
        raise RuntimeError("证书不在有效期内。请检查系统时间及证书有效期。")
    return cert


def addresses(root):
    folder = root / "tls"
    if not folder.exists():
        return choose_host()
    family = certificate(folder, "family")
    hosts = family.extensions.get_extension_for_class(
        x509.SubjectAlternativeName
    ).value.get_values_for_type(x509.IPAddress)
    if (
        len(hosts) != 1
        or hosts[0].version != 4
        or not hosts[0].is_private
        or hosts[0].is_unspecified
        or hosts[0].is_multicast
    ):
        raise RuntimeError("现有证书地址不符合本机或局域网启动条件。")
    return str(hosts[0])


def prepare_tls(store, host):
    tls = store.root / "tls"
    if not tls.exists():
        with tempfile.TemporaryDirectory(dir=store.root) as tmp:
            new = Path(tmp) / "tls"
            issue_tls(new, host)
            new.rename(tls)
    ca = certificate(tls, "ca")
    for name in ("admin", "family"):
        certificate(tls, name).verify_directly_issued_by(ca)
        ctx = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        ctx.load_cert_chain(tls / (name + ".pem"), tls / (name + ".key"))
    return ca.public_bytes(Encoding.DER)


def bind(stack, host, port):
    sock = stack.enter_context(socket.socket(socket.AF_INET, socket.SOCK_STREAM))
    if hasattr(socket, "SO_EXCLUSIVEADDRUSE"):
        sock.setsockopt(socket.SOL_SOCKET, socket.SO_EXCLUSIVEADDRUSE, 1)
    try:
        sock.bind((host, port))
    except OSError as exc:
        raise RuntimeError(
            f"无法使用 {host}:{port}。请检查重复启动、端口占用或本机 IP 变化。已有配置不会被覆盖。"
        ) from exc
    return sock


def probe(tls, family, admin, family_id):
    client = build_opener(
        ProxyHandler({}),
        HTTPSHandler(context=ssl.create_default_context(cafile=str(tls / "ca.pem"))),
    )
    with client.open(admin + "/", timeout=5) as resp:
        if "合家里" not in resp.read().decode():
            raise RuntimeError("管理端校验失败")
    if family:
        with client.open(family + "/api/v1/connection", timeout=5) as resp:
            if json.load(resp)["data"]["family_id"] != family_id:
                raise RuntimeError("家庭标识不匹配")


class Listener(uvicorn.Server):
    # The supervisor owns Ctrl+C and drains both listeners together.
    capture_signals = staticmethod(nullcontext)


async def serve(store, host, der, ports, check_only):
    tls = store.root / "tls"
    with store.tx() as tx:
        reviewing = bool(pending(tx))
    listeners = []
    for name, app in [
        ("admin", create_admin(store, ports["admin"].getsockname()[1])),
        ("family", None if reviewing else create_app(store)),
    ]:
        if app is None:
            continue
        config = uvicorn.Config(
            app,
            log_level="warning",
            proxy_headers=False,
            access_log=False,
            ssl_certfile=str(tls / (name + ".pem")),
            ssl_keyfile=str(tls / (name + ".key")),
            timeout_graceful_shutdown=8,
        )
        config.load()
        listeners.append((Listener(config), ports[name]))
    admin = "https://" + LOCAL + ":" + str(ports["admin"].getsockname()[1])
    family = (
        None
        if reviewing
        else "https://" + host + ":" + str(ports["family"].getsockname()[1])
    )
    tasks = [
        asyncio.create_task(server.serve(sockets=[sock])) for server, sock in listeners
    ]
    try:
        async with asyncio.timeout(25):
            while not all(listener.started for listener, _ in listeners):
                if any(t.done() for t in tasks):
                    raise RuntimeError("服务器未正常启动。")
                await asyncio.sleep(0.05)
        await asyncio.to_thread(probe, tls, family, admin, store.family)
        if check_only:
            print(
                "自检通过 · 数据库、管理员、证书和两个 HTTPS 入口均可用。", flush=True
            )
            return
        print("\n合家里运行中　按 Ctrl+C 同时停止服务。")
        print("本机管理后台 ", admin)
        print("本机浏览器核验用 CA 文件 ", tls / "ca.pem")
        if family:
            print("家庭服务 ", family)
            print("手机连接资料 ", store.root / "pairing.json")
            print("核对指纹 SHA-256 ", hashlib.sha256(der).hexdigest(), flush=True)
        else:
            print(
                "恢复审核尚未完成，仅启动管理后台。完成审核后请重新启动。", flush=True
            )
        shortcut = None
        if family:
            if host == LOCAL:
                print("注意：当前仅本机访问。手机绑定需使用服务器的局域网地址。")
            shortcut = asyncio.create_task(console(store, admin))
        try:
            await asyncio.wait(tasks, return_when=asyncio.FIRST_COMPLETED)
        finally:
            if shortcut:
                shortcut.cancel()
                await asyncio.gather(shortcut, return_exceptions=True)
        raise RuntimeError("一个服务意外退出，已协调关闭其他服务。")
    finally:
        for server, _ in listeners:
            server.should_exit = True
        await asyncio.gather(*tasks, return_exceptions=True)


def start(root, check_only=False):
    root = Path(root).resolve()
    if (root / "incomplete").exists():
        raise RuntimeError("该目录恢复未完成，不能启动。")
    if (root / "identity.key").exists() != (root / "family.sqlite").exists():
        raise RuntimeError("数据库与家庭密钥不完整。请检查实例目录和备份。")
    if not (root / "family.sqlite").exists() and root.exists() and any(root.iterdir()):
        raise RuntimeError("实例目录非空但缺少数据库。请检查备份，不会覆盖原目录。")
    host = LOCAL if check_only else addresses(root)
    with ExitStack() as stack:
        ports = {"admin": bind(stack, LOCAL, 0 if check_only else 8444)}
        store = Store(root)
        with store.tx() as tx:
            reviewing = bool(pending(tx))
        if not reviewing:
            ports["family"] = bind(stack, host, 0 if check_only else 8443)
        if check_only:
            setup(store, "self-test", secrets.token_urlsafe(24))
        else:
            identity(store)
        der = prepare_tls(store, host)
        if not reviewing:
            pairing = dict(
                url=f"https://{host}:{ports['family'].getsockname()[1]}",
                family_id=store.family,
                ca=base64.b64encode(der).decode(),
            )
            tmp = root / "pairing.json.tmp"
            tmp.write_text(json.dumps(pairing, separators=(",", ":")), "utf8")
            os.replace(tmp, root / "pairing.json")
        asyncio.run(serve(store, host, der, ports, check_only))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    try:
        if args.check:
            with tempfile.TemporaryDirectory() as tmp:
                start(tmp, True)
        else:
            start(DEFAULT)
    except (EOFError, KeyboardInterrupt):
        print("已停止。")
    except (RuntimeError, OSError, Problem, ValueError, TimeoutError) as exc:
        print("启动失败。", str(exc) or type(exc).__name__)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
