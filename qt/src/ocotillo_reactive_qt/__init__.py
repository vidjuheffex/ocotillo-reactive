"""Launch Scheme panels and locate Qt resources for Ocotillo Reactive."""

import sys
from contextlib import ExitStack
from pathlib import Path

PACKAGE_DIR = Path(__file__).resolve().parent
LIBRARY_DIR = PACKAGE_DIR / "scheme"

# Qt does not own unparented widgets. Keep each Python wrapper alive even
# when the caller ignores the return value of launch().
_windows = {}
_owned_app = None


def launch(source, *args, live=False):
    """Open the widget returned by the Scheme procedure `panel` on the GUI thread.

    Args:
        source: Path to the Scheme file, relative to the working directory or absolute.
        *args: Python objects to pass unchanged to each call of `panel`.
        live: Watch the source, imported libraries and stylesheets for edits.

    Returns:
        The visible widget when the host owns Qt's event loop, or the exit
        status after running the event loop for a newly created application.
    """
    from threading import current_thread, main_thread

    from PySide6.QtCore import Qt
    from PySide6.QtWidgets import QApplication, QWidget

    global _owned_app
    if current_thread() is not main_thread():
        raise RuntimeError("launch must run on the Qt main thread")
    path = Path(source).resolve()
    app = QApplication.instance()
    if app is None:
        from .application import StandaloneApplication

        _owned_app = app = StandaloneApplication([])
    elif not isinstance(app, QApplication):
        raise RuntimeError("launch requires a QApplication for Qt Widgets")
    run_loop = app is _owned_app and app.thread().loopLevel() == 0

    def build(factory):
        if not callable(factory):
            raise TypeError(f"{path} must define a panel procedure")
        view = factory(*args)
        if not isinstance(view, QWidget):
            raise TypeError(f"panel in {path} must return a QWidget")
        return view

    window = _live_window(path, build) if live else _production_window(path, build)
    window.setAttribute(Qt.WidgetAttribute.WA_DeleteOnClose)
    if not run_loop:
        window.setAttribute(Qt.WidgetAttribute.WA_QuitOnClose, False)
    key = id(window)
    _windows[key] = window
    window.destroyed.connect(lambda: _windows.pop(key, None))
    window.show()
    if run_loop:
        return app.exec()
    return window


def _live_window(path, build):
    """Prepare each revision before replacing the last working widget."""
    import ocotillo
    from PySide6.QtWidgets import QMainWindow

    from ocotillo_reactive import LIVE_DIR

    session = ocotillo.load(
        source="(import (reactive qt live))", filename=path, library_path=[LIVE_DIR]
    )
    window = QMainWindow()
    window.setWindowTitle(path.name)

    def prepare(factory):
        view = build(factory)

        def install():
            first = window.centralWidget() is None
            window.setWindowTitle(view.windowTitle())
            window.setCentralWidget(view)
            if first:
                window.adjustSize()

        return install

    session["watch-factory!"](window, str(path), "panel", prepare, session)
    return window


def _production_window(path, build):
    """Own top-level watches and the panel in one disposal scope."""
    import ocotillo

    session = ocotillo.Session(import_base=False)
    mount = session.eval("""
        (import (scheme base) (only (reactive) on-dispose)
                (only (reactive qt) present-ui))
        (lambda (build dispose)
          (parameterize ((on-dispose dispose)
                         (present-ui (lambda (view)
                           (error "Expected a panel factory, got application"))))
            (build)))
    """, filename=path)

    def load():
        session.load(path)
        try:
            factory = session["panel"]
        except KeyError:
            raise TypeError(f"{path} must define a panel procedure") from None
        return build(factory)

    with ExitStack() as cleanup:
        window = mount(load, cleanup.callback)
        lifetime = cleanup.pop_all()
        window.destroyed.connect(lambda: lifetime.close())
    return window


def stylesheet(name):
    """Read a bundled Qt Widgets stylesheet."""
    return (PACKAGE_DIR / "styles" / name).read_text(encoding="utf-8")


def qss_directory():
    """Locate the Scheme source calling qss, including cached libraries.

    Ocotillo compiles scripts and loaded forms with their original filename.
    For a cached library, its loader retains the source path while the code
    filename points into the Python build directory. A prebuilt library
    has no source path and ships its resources beside the generated module.
    """
    caller = sys._getframe(1)
    spec = caller.f_globals.get("__spec__")
    library = getattr(getattr(spec, "loader", None), "library", None)
    source = getattr(library, "path", None) or caller.f_code.co_filename
    return Path(source).resolve().parent
