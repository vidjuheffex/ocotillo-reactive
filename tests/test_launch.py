"""Exercise the Python launcher in a host that already owns QApplication."""

import gc
import os
import sys
import tempfile
import time
import unittest
import weakref
from pathlib import Path
from unittest.mock import patch

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

from PySide6.QtCore import QEvent, QFileSystemWatcher, Qt
from PySide6.QtTest import QTest
from PySide6.QtWidgets import QApplication, QLabel, QPushButton, QToolButton

from ocotillo_reactive_qt import launch


class LaunchTest(unittest.TestCase):
    """Launch a factory from outside its source directory, without changing the host."""

    def setUp(self):
        self.app = QApplication.instance() or QApplication([])
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.source = self.root / "tools.scm"
        self.sheet = self.root / "panel.qss"
        self.sheet.write_text("QLabel { color: red; }")
        self.cwd, self.argv, self.path = Path.cwd(), sys.argv[:], sys.path[:]
        self.style, self.theme = self.app.style(), self.app.styleSheet()
        self.main = sys.modules["__main__"]
        self.environment = {k: v for k, v in os.environ.items() if k.startswith("OCOTILLO_")}

    def tearDown(self):
        self.assertIs(QApplication.instance(), self.app)
        self.assertIs(self.app.style(), self.style)
        self.assertEqual(self.app.styleSheet(), self.theme)
        self.assertEqual((Path.cwd(), sys.argv, sys.path), (self.cwd, self.argv, self.path))
        self.assertIs(sys.modules["__main__"], self.main)
        self.assertEqual(
            {k: v for k, v in os.environ.items() if k.startswith("OCOTILLO_")}, self.environment
        )

    def wait_for(self, predicate):
        """Pump Qt until the native file watcher has delivered an editor save."""
        deadline = time.monotonic() + 5
        while not predicate() and time.monotonic() < deadline:
            QTest.qWait(20)
        self.assertTrue(predicate())

    def test_existing_application_owns_loop_and_window_survives_return(self):
        self.source.write_text("""
            (import (scheme base) (reactive) (reactive qt))
            (define (panel host notify)
              ((on-dispose) (lambda () (notify #f)))
              (window "Production"
                (properties (styleSheet (qss "panel.qss")))
                (button "Send" (on clicked () (notify host)))))
        """)
        host, events = object(), []
        with patch.object(QApplication, "exec", side_effect=AssertionError("nested loop")):
            window = weakref.ref(launch(str(self.source), host, events.append))
        gc.collect()
        self.assertTrue(window().isVisible())
        self.assertFalse(window().testAttribute(Qt.WidgetAttribute.WA_QuitOnClose))
        self.assertEqual(window().styleSheet(), self.sheet.read_text())
        self.assertIsNone(window().findChild(QFileSystemWatcher))
        self.assertIsNone(window().findChild(QToolButton, "devTools"))
        window().findChild(QPushButton).click()
        self.assertIs(events[0], host)
        window().close()
        self.app.sendPostedEvents(None, QEvent.Type.DeferredDelete)
        gc.collect()
        self.assertEqual(events, [host, False])
        self.assertIsNone(window())

    def test_live_factory_reuses_objects_state_and_window(self):
        library = self.root / "launch-title.sld"
        library.write_text("""
            (define-library (launch-title)
              (export title) (import (scheme base)) (begin (define title "Tasks")))
        """)
        source = """
            (import (scheme base) (reactive) (reactive qt) (launch-title))
            (define-reactive count 0)
            (define (panel host data record disposed)
              (record host data)
              ((on-dispose) disposed)
              (window title
                (properties (styleSheet (qss "panel.qss"))
                            (layoutAlignment (if (zero? count) 'top 'bottom)))
                (label (number->string count))
                (space (* count 8))
                (button "Add" (on clicked () (undoable (set! count (+ count 1)))))))
        """
        self.source.write_text(source)
        host, data = object(), {"items": []}
        revisions, retired = [], []

        def record(first, second):
            revisions.append((first, second))

        window = launch(self.source, host, data, record, lambda: retired.append(True), live=True)
        tools = window.findChild(QToolButton, "devTools")
        self.assertEqual(tools.text(), "λ")
        self.assertEqual(window.windowTitle(), "Tasks")
        panel = window.centralWidget()
        panel.findChild(QPushButton).click()
        self.assertEqual(panel.layout().itemAt(1).sizeHint().height(), 8)
        self.sheet.write_text("QLabel { color: blue; }")
        self.wait_for(lambda: panel.styleSheet() == self.sheet.read_text())
        self.assertIs(window.centralWidget(), panel)
        self.assertEqual(len(revisions), 1)

        # Switch to production in the same interpreter while this panel is live.
        other = self.root / "other.scm"
        other.write_text('(import (scheme base) (reactive qt)) (define (panel) (window "Other"))')
        launch(other).close()
        self.source.write_text(source.replace('(window title', '(window (string-append title "!")'))
        self.wait_for(lambda: window.windowTitle() == "Tasks!")
        self.assertEqual(window.centralWidget().findChild(QLabel).text(), "1")
        self.assertEqual(window.centralWidget().layout().alignment(), Qt.AlignBottom)
        self.assertEqual(window.centralWidget().layout().itemAt(1).sizeHint().height(), 8)
        self.assertEqual(len(retired), 1)

        self.source.write_text(source.replace('(window title', '(error "broken panel") (window title'))
        self.wait_for(lambda: tools.text() == "λ !")
        self.assertEqual(window.windowTitle(), "Tasks!")
        self.assertEqual(len(retired), 2)
        self.source.write_text(source)
        self.wait_for(lambda: tools.text() == "λ")
        library.write_text(library.read_text().replace("Tasks", "Notes"))
        self.wait_for(lambda: window.windowTitle() == "Notes")
        self.assertEqual(window.centralWidget().findChild(QLabel).text(), "1")
        self.assertIs(window.findChild(QToolButton, "devTools"), tools)

        actions = {action.text(): action for action in tools.menu().actions()}
        self.assertNotIn("Restart process", actions)
        with patch("os.execv") as restart_host:
            actions["Restart panel"].trigger()
            restart_host.assert_not_called()
        self.assertEqual(window.centralWidget().findChild(QLabel).text(), "0")
        self.assertEqual(window.centralWidget().layout().itemAt(1).sizeHint().height(), 0)
        self.assertGreaterEqual(len(revisions), 6)
        for first, second in revisions:
            self.assertIs(first, host)
            self.assertIs(second, data)
        window.close()
        self.app.sendPostedEvents(None, QEvent.Type.DeferredDelete)
        QTest.qWait(20)
        self.assertEqual(len(retired), len(revisions))

    def test_first_build_recovers_when_missing_stylesheet_appears(self):
        self.source.write_text("""
            (import (scheme base) (reactive qt))
            (define (panel)
              (window "Recovered" (properties (styleSheet (qss "missing.qss")))))
        """)
        window = launch(self.source, live=True)
        self.addCleanup(window.close)
        tools = window.findChild(QToolButton, "devTools")
        self.assertEqual(tools.text(), "λ !")
        (self.root / "missing.qss").write_text("QLabel { color: red; }")
        self.wait_for(lambda: window.windowTitle() == "Recovered")
        self.assertEqual(tools.text(), "λ")

    def test_included_sources_follow_the_last_valid_revision(self):
        """A failed factory must leave both the view and its dependencies usable."""
        title = self.root / "title.scm"
        library = self.root / "project-title.sld"
        title.write_text('(define title "One")')
        library.write_text("""
            (define-library (project-title)
              (export title) (import (scheme base)) (include "title.scm"))
        """)
        self.source.write_text("""
            (import (scheme base) (reactive qt) (project-title))
            (define (panel)
              (if (equal? title "Invalid") (error "rejected title") (window title)))
        """)
        window = launch(self.source, live=True)
        self.addCleanup(window.close)
        watcher = window.findChild(QFileSystemWatcher)
        tools = window.findChild(QToolButton, "devTools")
        self.assertIn(str(title.resolve()), watcher.files())
        self.assertEqual(window.windowTitle(), "One")
        original = window.centralWidget()
        title.write_text('(define title "Invalid")')
        self.wait_for(lambda: tools.text() == "λ !")
        self.assertIs(window.centralWidget(), original)
        self.assertIn(str(title.resolve()), watcher.files())
        title.write_text('(define title "Two")')
        self.wait_for(lambda: window.windowTitle() == "Two")
        self.assertEqual(tools.text(), "λ")

        self.source.write_text("""
            (import (scheme base) (reactive qt))
            (define (panel) (window "Independent"))
        """)
        self.wait_for(lambda: window.windowTitle() == "Independent")
        self.assertNotIn(str(library.resolve()), watcher.files())
        self.assertNotIn(str(title.resolve()), watcher.files())

    def test_live_projects_with_same_library_name_are_independent(self):
        """Edits and undo history belong to the window that loaded the library."""
        def open_project(name):
            folder = self.root / name
            folder.mkdir()
            library = folder / "panel-data.sld"
            library.write_text(f"""
                (define-library (panel-data)
                  (export title) (import (scheme base)) (begin (define title "{name}")))
            """)
            path = folder / "panel.scm"
            path.write_text("""
                (import (scheme base) (reactive) (reactive qt) (panel-data))
                (define-reactive count 0)
                (define (panel)
                  (window title
                    (label (number->string count))
                    (button "Add" (on clicked () (undoable (set! count (+ count 1)))))
                    (button "Undo" (on clicked () (undo)))))
            """)
            window = launch(path, live=True)
            self.addCleanup(window.close)
            self.assertEqual(window.windowTitle(), name)
            return window, library

        first, library = open_project("First")
        second, _ = open_project("Second")
        first.centralWidget().findChild(QPushButton).click()
        second.centralWidget().findChild(QPushButton).click()
        original = second.centralWidget()
        library.write_text(library.read_text().replace("First", "Edited"))
        self.wait_for(lambda: first.windowTitle() == "Edited")
        self.assertEqual(first.centralWidget().findChild(QLabel).text(), "1")
        first.centralWidget().findChildren(QPushButton)[1].click()
        self.assertEqual(first.centralWidget().findChild(QLabel).text(), "0")
        self.assertIs(second.centralWidget(), original)
        self.assertEqual(second.windowTitle(), "Second")
        self.assertEqual(original.findChild(QLabel).text(), "1")

    def test_production_factory_errors(self):
        self.source.write_text("(import (scheme base))")
        with self.assertRaisesRegex(TypeError, "panel procedure"):
            launch(self.source)
        self.source.write_text("(import (scheme base)) (define (panel) 42)")
        with self.assertRaisesRegex(TypeError, "QWidget"):
            launch(self.source)

    def test_close_before_mount_releases_host(self):
        self.source.write_text("""
            (import (scheme base) (reactive qt))
            (define (panel host) (window "Transient" (on-mount (host))))
        """)
        calls = []
        for live in (False, True):
            with self.subTest(live=live):
                def host():
                    calls.append(True)

                reference = weakref.ref(host)
                window = launch(self.source, host, live=live)
                del host
                window.close()
                self.app.sendPostedEvents(None, QEvent.Type.DeferredDelete)
                self.app.processEvents()
                gc.collect()
                self.assertIsNone(reference())
                self.assertEqual(calls, [])


if __name__ == "__main__":
    unittest.main()
