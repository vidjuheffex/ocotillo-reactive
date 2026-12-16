"""Qt resources for Ocotillo Reactive."""

import sys
from pathlib import Path

PACKAGE_DIR = Path(__file__).resolve().parent
LIBRARY_DIR = PACKAGE_DIR / "scheme"


def stylesheet(name):
    """Read a bundled Qt Widgets stylesheet."""
    return (PACKAGE_DIR / "styles" / name).read_text(encoding="utf-8")


def qss_directory():
    """Locate the Scheme source calling qss, including cached libraries.

    Ocotillo compiles scripts and loaded forms with their original filename.
    For a cached library, its loader retains the source path while the code
    filename points into the Python build directory.
    """
    caller = sys._getframe(1)
    spec = caller.f_globals.get("__spec__")
    library = getattr(getattr(spec, "loader", None), "library", None)
    source = getattr(library, "path", caller.f_code.co_filename)
    return Path(source).resolve().parent
