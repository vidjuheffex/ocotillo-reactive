"""Reactive Scheme libraries and Qt resources for Ocotillo."""

from pathlib import Path

PACKAGE_DIR = Path(__file__).resolve().parent
LIBRARY_DIR = PACKAGE_DIR / "scheme"


def configure_live(source):
    """Select live bindings before loading the panel and its dependencies."""
    from ocotillo import libraries

    live_dir = PACKAGE_DIR / "dev-libs"
    settings = libraries.discover(source, library_path=[live_dir])
    if LIBRARY_DIR in settings.package_path:
        return settings
    return libraries.configure(library_path=[*settings.library_path, LIBRARY_DIR])


def stylesheet(name):
    """Read a bundled Qt Widgets stylesheet."""
    return (PACKAGE_DIR / "styles" / name).read_text(encoding="utf-8")
