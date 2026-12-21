"""Two actual Dart clients against an ephemeral TLS server; no device or LAN access."""

import base64
import json
import socket
import subprocess
import tempfile
import threading
import time
from pathlib import Path

import uvicorn
from app import create_app
from certificates import issue_tls
from identity import issue
from store import ROOT, Store


def run(root, sock):
    s = Store(root)
    ca = base64.b64encode(issue_tls(root / "tls", "127.0.0.1")).decode()
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    cfg = uvicorn.Config(
        create_app(s),
        log_level="warning",
        access_log=False,
        ssl_certfile=str(root / "tls/family.pem"),
        ssl_keyfile=str(root / "tls/family.key"),
        proxy_headers=False,
    )
    server = uvicorn.Server(cfg)
    thread = threading.Thread(
        target=server.run, kwargs={"sockets": [sock]}, daemon=True
    )
    thread.start()
    try:
        for _ in range(150):
            if server.started:
                break
            time.sleep(0.05)
        if not server.started:
            raise RuntimeError("startup failed")
        with s.tx() as tx:
            payload = dict(
                pairing=dict(
                    ca=ca, url=f"https://127.0.0.1:{port}", family_id=s.family
                ),
                a=issue(s, tx)["code"],
                b=issue(s, tx)["code"],
            )
        import shutil

        dart = shutil.which("dart")
        subprocess.run(
            [dart, "tool/family_smoke.dart"],
            input=json.dumps(payload).encode(),
            cwd=ROOT / "mobile",
            timeout=50,
            check=True,
        )
    finally:
        server.should_exit = True
        thread.join(8)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as tmp, socket.socket() as sock:
        run(Path(tmp), sock)
