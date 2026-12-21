"""Source checkout launcher. Keep dependencies out of the system Python."""

import hashlib
import subprocess
import sys
from pathlib import Path


def main():
    if sys.version_info < (3, 12):
        print("源码版需要 Python 3.12 或更高版本，也可以使用免安装包。")
        return 1
    folder = Path(__file__).resolve().parent
    venv = folder / ".venv-start"
    exe = venv / "Scripts/python.exe"
    if not exe.exists():
        print("正在创建独立运行环境…", flush=True)
        subprocess.run([sys.executable, "-m", "venv", str(venv)], check=True)
    deps = folder / "requirements.txt"
    digest = hashlib.sha256(deps.read_bytes()).hexdigest()
    stamp = venv / "requirements.sha256"
    if not stamp.exists() or stamp.read_text("ascii") != digest:
        print("正在安装服务器依赖，首次需要联网…", flush=True)
        subprocess.run(
            [
                str(exe),
                "-m",
                "pip",
                "install",
                "--disable-pip-version-check",
                "-r",
                str(deps),
            ],
            check=True,
        )
        subprocess.run([str(exe), "-m", "pip", "check"], check=True)
        stamp.write_text(digest, "ascii")
    return subprocess.call(
        [str(exe), "-X", "utf8", str(folder / "start.py"), *sys.argv[1:]]
    )


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(0)
    except (OSError, subprocess.CalledProcessError) as exc:
        print("环境初始化未完成。请检查 Python、网络和目录权限，或改用免安装包。", exc)
        sys.exit(1)
