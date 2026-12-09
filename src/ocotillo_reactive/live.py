"""Development host for Scheme programs using (reactive qt)."""

import importlib
import os
import sys
import traceback
from pathlib import Path

import ocotillo

from . import LIBRARY_DIR, stylesheet
from ocotillo.lang.module import IMPORT_SETS
from PySide6.QtCore import QFileSystemWatcher, QRectF, Qt, QTimer
from PySide6.QtGui import QBrush, QColor, QConicalGradient, QPainter, QPen
from PySide6.QtWidgets import QApplication, QGraphicsDropShadowEffect, QMainWindow, QToolButton, QMenu


class DevButton(QToolButton):
    """Draw a clockwise sweep along the rim while a refresh is pending."""

    def __init__(self):
        super().__init__()
        self.angle = 90
        self.animation = QTimer(self)
        self.animation.setInterval(24)
        self.animation.timeout.connect(self.advance)
        self.settle = QTimer(self)
        self.settle.setSingleShot(True)
        self.settle.setInterval(650)
        self.settle.timeout.connect(self.finish_animation)

    def advance(self):
        self.angle = (self.angle - 7) % 360
        self.update()

    def set_rebuilding(self, active):
        if active:
            self.settle.stop()
            if not self.animation.isActive():
                self.animation.start()
                self.update()
        elif self.animation.isActive():
            self.settle.start()

    def finish_animation(self):
        """Hide the ring after a quiet interval, preserving its phase."""
        self.animation.stop()
        self.update()

    def paintEvent(self, event):
        super().paintEvent(event)
        if not self.animation.isActive():
            return
        rim = QRectF(self.rect()).adjusted(2, 2, -2, -2)
        gradient = QConicalGradient(rim.center(), self.angle)
        gradient.setColorAt(0, QColor("#a7ddff"))
        gradient.setColorAt(0.22, QColor("#329aff"))
        gradient.setColorAt(0.74, QColor(60, 146, 255, 0))
        gradient.setColorAt(1, QColor(60, 146, 255, 0))
        with QPainter(self) as painter:
            painter.setRenderHint(QPainter.RenderHint.Antialiasing)
            painter.setBrush(Qt.BrushStyle.NoBrush)
            painter.setPen(QPen(QBrush(gradient), 4))
            painter.drawEllipse(rim)


class LiveApp:
    """Watch a Scheme program and the local libraries its view imports."""

    def __init__(self, program):
        self.program = Path(program).resolve(strict=True)
        ocotillo.libraries.discover(self.program)
        settings = ocotillo.libraries.settings()
        ocotillo.libraries.configure(library_path=[*settings.library_path, LIBRARY_DIR])
        self.modules = {}
        self.directories = set()
        qt = importlib.import_module("reactive_qt")
        self.app = QApplication.instance()
        self.window = QMainWindow()
        self.core_path = sys.modules["reactive"].__spec__.loader.library.path
        self.core_source = self.core_path.read_bytes()
        self.build_error = ""
        self.window.setWindowTitle(self.program.name)
        self.dev_button = DevButton()
        shadow = QGraphicsDropShadowEffect(self.dev_button)
        shadow.setColor(QColor(0, 0, 0, 45))
        shadow.setBlurRadius(3)
        shadow.setOffset(0, 1)
        self.dev_button.setGraphicsEffect(shadow)
        self.dev_button.setFixedSize(32, 32)
        self.dev_button.setObjectName("devTools")
        self.dev_button.setAccessibleName("Development tools")
        self.window.setStyleSheet(stylesheet("development.qss"))
        self.dev_button.setPopupMode(QToolButton.ToolButtonPopupMode.InstantPopup)
        self.dev_menu = QMenu(self.dev_button)
        self.dev_menu.setObjectName("devMenu")
        self.diagnostic = self.dev_menu.addAction("Watching source files")
        self.diagnostic.setEnabled(False)
        self.dev_menu.addSeparator()
        self.dev_menu.addAction("Restart with fresh state", self.restart)
        self.dev_button.setMenu(self.dev_menu)
        status = self.window.statusBar()
        status.setSizeGripEnabled(False)
        status.setContentsMargins(4, 0, 8, 4)
        status.setObjectName("devStatus")
        status.addPermanentWidget(self.dev_button)
        self.cells = {}
        self.cleanup = []
        self.sources = {}
        self.pending_modules = set()
        self.timer = QTimer(self.window)
        self.timer.setSingleShot(True)
        self.timer.setInterval(150)
        self.timer.timeout.connect(self.refresh)
        self.watcher = QFileSystemWatcher(self.window)
        self.watcher.directoryChanged.connect(self.schedule_refresh)
        self.watcher.fileChanged.connect(self.schedule_refresh)
        self.app.setStyleSheet(qt.theme)
        self.refresh()

    def schedule_refresh(self, path):
        """Show activity while coalescing the file events from an editor save."""
        if self.app.activeModalWidget() is None:
            self.dev_button.set_rebuilding(True)
        self.timer.start()

    def restart(self):
        """Replace the running process using its original launcher arguments."""
        try:
            os.execv(sys.executable, [sys.executable, *sys.orig_argv[1:]])
        except OSError as error:
            self.build_error = f"Restart failed: {error}"
            self.update_overlay()

    def update_overlay(self):
        """Show current diagnostics even when the first build fails."""
        self.dev_button.set_rebuilding(False)
        issues = [self.build_error] if self.build_error else []
        if (not self.core_path.exists()
                or self.core_path.read_bytes() != self.core_source):
            issues.append("State engine changed. Restart to apply.")
        message = "\n".join(issues)
        self.diagnostic.setText(message or "Watching source files")
        self.dev_button.setProperty("warning", bool(issues))
        self.dev_button.style().unpolish(self.dev_button)
        self.dev_button.style().polish(self.dev_button)
        self.dev_button.setText("λ !" if issues else "λ")
        self.dev_button.setToolTip(message or "Development tools")
        self.window.statusBar().showMessage(
            "Build failed" if self.build_error else "Restart needed" if issues else ""
        )

    def track_imports(self, env):
        """Collect source-backed project imports in dependency-first order."""
        seen = set()
        modules = {}
        roots = ocotillo.libraries.settings().library_path

        def visit(name):
            if name in seen:
                return
            seen.add(name)
            module = sys.modules[name]
            spec = module.__spec__
            library = getattr(spec.loader, "library", None) if spec else None
            path = getattr(library, "path", None)
            if name == "reactive" or not path or not any(path.is_relative_to(r) for r in roots):
                return
            for dependency in vars(module).get(IMPORT_SETS, {}):
                visit(dependency)
            modules[path] = name

        for name in env.get(IMPORT_SETS, {}):
            visit(name)
        self.modules = modules

    def watch_sources(self):
        """Watch parent directories as well so atomic file replacements are noticed."""
        paths = [self.program, self.core_path, *self.modules]
        for path in paths:
            if path.parent not in self.directories:
                self.watcher.addPath(str(path.parent))
                self.directories.add(path.parent)
            if path.exists() and str(path) not in self.watcher.files():
                self.watcher.addPath(str(path))

    def refresh(self):
        """Reload edited sources and install a fully constructed view."""
        if self.app.activeModalWidget() is not None:
            self.timer.start()
            return
        cleanup = []
        views = []
        try:
            self.watch_sources()
            sources = {p: p.read_text() for p in (self.program, *self.modules)}
            if sources == self.sources and not self.pending_modules:
                self.build_error = ""
                self.update_overlay()
                return
            for path, module in self.modules.items():
                if self.sources and sources[path] != self.sources[path]:
                    self.pending_modules.add(module)
                if self.pending_modules.intersection(vars(sys.modules[module]).get(IMPORT_SETS, {})):
                    self.pending_modules.add(module)

            # Libraries that aren't re-evaluated keep their existing bindings.
            cells = {key: cell for key, cell in self.cells.items()
                     if key[0] != "__main__" and key[0] not in self.pending_modules}

            def retain(name, make):
                # Tail-call trampolines keep the compiled initializer in _scheme_raw.
                initializer = getattr(make, "_scheme_raw", make)
                key = (initializer.__globals__["__name__"], str(name))
                cells[key] = self.cells[key] if key in self.cells else make()
                return cells[key]

            def reload_libraries():
                for module in self.modules.values():
                    if module in self.pending_modules:
                        importlib.reload(sys.modules[module])

            session = ocotillo.Session({"__name__": "__main__"})
            session.env.update(retain=retain, dispose=cleanup.append, present=views.append,
                               reloadlibs=reload_libraries)
            session.env["build"] = lambda: session.run(sources[self.program], self.program)
            session.run("""
                (import (scheme base) (reactive) (reactive qt))
                (parameterize ((retain-cell retain))
                  (reloadlibs)
                  (parameterize ((on-dispose dispose) (present-ui present))
                    (build)))
            """)
            if len(views) != 1:
                raise ValueError(f"{self.program} must present one window with define-ui")
            self.track_imports(session.env)
            self.watch_sources()
            sources = {p: sources[p] if p in sources else p.read_text()
                       for p in (self.program, *self.modules)}
        except Exception as error:
            for stop in reversed(cleanup):
                stop()
            for view in views:
                view.deleteLater()
            self.build_error = f"{type(error).__name__}: {error}"
            self.update_overlay()
            self.window.show()
            traceback.print_exc()
            return

        view = views[0]
        for stop in reversed(self.cleanup):
            stop()
        self.window.setWindowTitle(view.windowTitle())
        self.window.setCentralWidget(view)
        self.app.setStyleSheet(sys.modules["reactive_qt"].theme)
        if not self.sources:
            self.window.adjustSize()
        self.window.show()
        self.build_error = ""
        self.update_overlay()
        self.pending_modules.clear()
        self.cleanup, self.cells, self.sources = cleanup, cells, sources


def launch(program, *args):
    """Start a live Scheme program with its normal command-line arguments."""
    path = Path(str(program)).resolve(strict=True)
    sys.argv = [str(path), *map(str, args)]
    sys.path.insert(0, str(path.parent))
    live = LiveApp(path)
    return live.app.exec()
