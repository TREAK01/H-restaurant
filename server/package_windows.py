"""Build an allowlisted Windows distribution; never copy an instance or checkout."""

from importlib.metadata import distributions
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
from zipfile import ZipFile, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parent.parent


def build(folder):
    output = folder / "dist"
    compat = Path(sys.base_prefix) / "abi3t-compat/python3t.dll"
    subprocess.run(
        [
            sys.executable,
            "-m",
            "PyInstaller",
            "--noconfirm",
            "--onedir",
            "--console",
            "--name",
            "Hejiali",
            "--contents-directory",
            "runtime",
            "--specpath",
            str(folder),
            "--workpath",
            str(folder / "work"),
            "--distpath",
            str(output),
            *(["--add-binary", str(compat) + ":."] if compat.exists() else []),
            "--collect-data",
            "tzdata",
            "--collect-submodules",
            "uvicorn",
            "--collect-submodules",
            "websockets",
            "--add-data",
            str(ROOT / "api/openapi.json") + ":api",
            "--add-data",
            str(ROOT / "docs/03-数据库设计/schema-v1.sql") + ":docs/03-数据库设计",
            "--add-data",
            str(ROOT / "server/admin.html") + ":server",
            str(ROOT / "server/start.py"),
        ],
        cwd=ROOT,
        check=True,
    )
    package = output / "Hejiali"
    shutil.copyfile(ROOT / "start.bat", package / "start.bat")
    shutil.copyfile(ROOT / "LICENSE", package / "LICENSE.txt")
    shutil.copyfile(ROOT / "server/快速启动.md", package / "使用说明.txt")
    notices = package / "licenses"
    notices.mkdir()
    shutil.copyfile(Path(sys.base_prefix) / "LICENSE.txt", notices / "Python.txt")
    for dist in distributions():
        for file in dist.files or []:
            if file.name.lower().startswith(
                ("license", "copying", "notice")
            ) and file.suffix not in (".py", ".pyc"):
                path = dist.locate_file(file)
                if path.is_file():
                    shutil.copyfile(path, notices / (dist.name + "-" + file.name))
    subprocess.run(
        [str(package / "Hejiali.exe"), "--check"], cwd=package, check=True, timeout=80
    )
    dest = ROOT / "archives/windows"
    dest.mkdir(exist_ok=True, parents=True)
    archive = dest / "Hejiali-Server-0.9.0-win64.zip"
    with ZipFile(archive.with_suffix(".tmp"), "w", ZIP_DEFLATED) as z:
        for path in sorted(package.rglob("*")):
            if path.is_file():
                if (
                    path.suffix.lower() in (".key", ".sqlite", ".db", ".pem", ".log")
                    or "instance" in path.relative_to(package).parts
                ):
                    raise RuntimeError("Unexpected private file " + path.name)
                z.write(path, path.relative_to(output))
    archive.with_suffix(".tmp").replace(archive)
    print(archive)


if __name__ == "__main__":
    with tempfile.TemporaryDirectory() as work:
        build(Path(work))
