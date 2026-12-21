"""Local commands. No network listener unless explicitly requested."""

import argparse
import getpass
import ipaddress
from pathlib import Path

import uvicorn
from admin import create_admin, setup
from app import create_app
from maintenance import recover, snapshot
from store import DEFAULT, Store, check


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--home", type=Path, default=DEFAULT)
    commands = parser.add_subparsers(dest="cmd", required=True)
    commands.add_parser("init")
    commands.add_parser("backup")
    tls = commands.add_parser("certificates")
    tls.add_argument("host")
    pair = commands.add_parser("pair")
    pair.add_argument("url")
    pair.add_argument("ca", type=Path)
    restore = commands.add_parser("recover")
    restore.add_argument("key")
    restore.add_argument("--trusted-last-live", action="store_true")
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
    elif args.cmd == "certificates":
        from certificates import issue_tls

        issue_tls(s.root / "tls", args.host)
        print("证书已写入服务器私有目录。请只向成员传递公开连接资料。")
    elif args.cmd == "pair":
        import base64
        import hashlib
        import json

        from cryptography import x509
        from cryptography.hazmat.primitives.serialization import Encoding

        cert = x509.load_pem_x509_certificate(args.ca.read_bytes())
        check(cert.extensions.get_extension_for_class(x509.BasicConstraints).value.ca)
        der = cert.public_bytes(Encoding.DER)
        print(
            json.dumps(
                dict(
                    url=args.url, family_id=s.family, ca=base64.b64encode(der).decode()
                )
            )
        )
        print("SHA-256", hashlib.sha256(der).hexdigest())
    elif args.cmd == "backup":
        print(snapshot(s))
    elif args.cmd == "recover":
        recover(s, args.key, args.destination, args.trusted_last_live)
        print(
            "恢复到新目录，需重新设置管理员。如启用审核，完成审核前不能启动家庭服务。"
        )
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
