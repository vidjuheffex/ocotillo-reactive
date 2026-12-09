"""Run a bundled demo or a Scheme application with the Qt libraries."""

import argparse
from pathlib import Path

import ocotillo

from . import LIBRARY_DIR, PACKAGE_DIR


def main():
    """Launch a program with its remaining command-line arguments."""
    demos = PACKAGE_DIR / "demos"
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dev", action="store_true", help="watch sources and retain state")
    parser.add_argument("program", help="Scheme file or demo: " + ", ".join(
        path.stem for path in sorted(demos.glob("*.scm")) if path.stem != "run"))
    parser.add_argument("args", nargs=argparse.REMAINDER)
    options = parser.parse_args()
    path = Path(options.program)
    if not path.is_file() and path.name == options.program:
        path = demos / (options.program + ".scm")
    if not path.is_file():
        parser.error(f"unknown program: {options.program}")
    if options.dev:
        from .live import launch

        return launch(str(path), *options.args)
    ocotillo.run(path, options.args, library_path=[LIBRARY_DIR])


if __name__ == "__main__":
    raise SystemExit(main())
