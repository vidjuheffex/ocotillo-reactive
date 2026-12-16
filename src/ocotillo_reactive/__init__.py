"""Reactive Scheme libraries for Ocotillo."""

from pathlib import Path

PACKAGE_DIR = Path(__file__).resolve().parent
LIBRARY_DIR = PACKAGE_DIR / "scheme"


def configure_live(source, *library_dirs):
    """Select live bindings before loading the panel and its dependencies."""
    from ocotillo import libraries

    live_dir = PACKAGE_DIR / "dev-libs"
    settings = libraries.discover(source, library_path=[live_dir])
    # Editable installs need explicit source roots outside the checkout.
    extra = [
        path
        for path in (LIBRARY_DIR, *library_dirs)
        if path not in settings.package_path and path not in settings.library_path
    ]
    if extra:
        return libraries.configure(library_path=[*settings.library_path, *extra])
    return settings
