"""Exercise each release artifact in a consumer directory outside the checkout."""

import os
import shutil
import subprocess
import sys
import tarfile
import tomllib
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
DIST = ROOT / "dist"
LIBRARIES = {
    "reactive.sld",
    "reactive/core.sld",
    "reactive/dom.sld",
    "reactive/resource.sld",
    "reactive/flow.sld",
    "reactive/retention.sld",
}


def check_sources(directory):
    """Require the core libraries with no Qt library mixed in."""
    paths = {str(path.relative_to(directory)) for path in directory.rglob("*.sld")}
    if paths != LIBRARIES:
        raise RuntimeError(f"Unexpected libraries in {directory}: {paths}")


def check_distributions(root):
    """Verify source-only, core-only and Qt installs in that order."""
    env = {
        k: v
        for k, v in os.environ.items()
        if k not in {"PYTHONPATH", "VIRTUAL_ENV", "R7RS_PATH", "AKKU_ENV"}
        and not k.startswith("OCOTILLO_")
    }
    project = tomllib.loads((ROOT / "pyproject.toml").read_text())["project"]
    version = project["version"]
    python = root / "venv/bin/python"
    ocotillo = python.with_name("ocotillo")

    def run(*args, cwd=root):
        subprocess.run(args, cwd=cwd, env=env, check=True)

    def install(*packages):
        run(
            "uv", "pip", "install", "--link-mode", "copy", "--python", python, *packages
        )

    def suites(name, *args):
        # Separate consumers keep generated modules from masking missing sources.
        consumer = root / name
        consumer.mkdir()
        shutil.copy(ROOT / "tests/shelf.sld", consumer)
        for suite in ("test_reactive.scm", "test_edits.scm", "test_flow.scm", "test_syntax.scm"):
            shutil.copy(ROOT / "tests" / suite, consumer)
            run(ocotillo, *args, suite, cwd=consumer)

    run("uv", "venv", "--python", sys.executable, root / "venv")
    install(*project["dependencies"])
    with tarfile.open(DIST / "ocotillo-reactive-scheme.tar.gz") as archive:
        archive.extractall(root, filter="data")
    sources = root / f"ocotillo-reactive-{version}"
    check_sources(sources)
    suites("standalone", "--library-path", sources)

    core = DIST / "core" / f"ocotillo_reactive-{version}-py3-none-any.whl"
    qt = DIST / "qt" / f"ocotillo_reactive_qt-{version}-py3-none-any.whl"
    with ZipFile(core) as wheel:
        for path in LIBRARIES:
            if (
                wheel.read(f"ocotillo_reactive/scheme/{path}")
                != (sources / path).read_bytes()
            ):
                raise RuntimeError(f"Archive and core wheel disagree on {path}")
    install(core)
    run(
        python,
        "-c",
        """
from importlib.util import find_spec
import ocotillo_reactive
assert not (ocotillo_reactive.LIBRARY_DIR / "reactive/qt.sld").exists()
assert find_spec("PySide6") is None and find_spec("ocotillo_reactive_qt") is None
""",
    )
    suites("core")
    run(python, ROOT / "tests/test_revision_audit.py", cwd=root)

    install(qt)
    run("uv", "pip", "check", "--python", python)
    run("chmod", "-R", "a-w", root / "venv/lib")
    try:
        run(python, ROOT / "tests/check_wheel.py")
    finally:
        run("chmod", "-R", "u+w", root / "venv/lib")


if __name__ == "__main__":
    with TemporaryDirectory() as directory:
        check_distributions(Path(directory))
