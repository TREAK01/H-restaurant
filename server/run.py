"""Local commands. No network listener unless explicitly requested."""

import argparse, getpass, ipaddress
from pathlib import Path
import uvicorn
from admin import setup, create_admin
from app import create_app
from maintenance import snapshot, recover
from store import Store, DEFAULT, check


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--home", type=Path, default=DEFAULT)
    commands = parser.add_subparsers(dest="cmd", required=True)
    commands.add_parser("init")
    commands.add_parser("backup")
    restore = commands.add_parser("recover")
    restore.add_argument("key")
    restore.add_argument("destination", type=Path)
    for name in ["admin", "serve"]:
        p = commands.add_parser(name)
        p.add_argument("--cert", required=True, type=Path)
        p.add_argument("--key", required=True, type=Path)
        if name == "serve":
            p.add_argument("--host", default="127.0.0.1")
    args = parser.parse_args()
    if args.cmd != "init" and not (args.home / "family.sqlite").exists():
        parser.error("Initialize a household first")
    s = Store(args.home)
    if args.cmd == "init":
        name = input("本机管理员名称 ").strip()
        password = getpass.getpass("密码（至少 12 位） ")
        check(password == getpass.getpass("再次输入密码 "))
        setup(s, name, password)
        print("家庭 ID", s.family)
    elif args.cmd == "backup":
        print(snapshot(s))
    elif args.cmd == "recover":
        recover(s, args.key, args.destination)
        print("恢复到新目录，需重新设置管理员并为成员换机。")
    else:
        host = getattr(args, "host", "127.0.0.1")
        check(
            ipaddress.ip_address(host).is_private
            and not ipaddress.ip_address(host).is_unspecified
        )
        admin = args.cmd == "admin"
        uvicorn.run(
            create_admin(s) if admin else create_app(s),
            host=host,
            port=8444 if admin else 8443,
            ssl_certfile=str(args.cert),
            ssl_keyfile=str(args.key),
            proxy_headers=False,
            access_log=False,
            workers=1,
        )


if __name__ == "__main__":
    main()
