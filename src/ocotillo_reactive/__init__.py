"""Reactive Scheme libraries and Qt resources for Ocotillo."""

from pathlib import Path

PACKAGE_DIR = Path(__file__).resolve().parent
LIBRARY_DIR = PACKAGE_DIR / "scheme"


def stylesheet(name):
    """Read a bundled Qt Widgets stylesheet."""
    return (PACKAGE_DIR / "styles" / name).read_text(encoding="utf-8")
