"""Exercise editor saves through the live cart's Qt event loop."""

import os
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest.mock import patch

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import ocotillo
from ocotillo_reactive import LIVE_DIR
from PySide6.QtCore import QFileSystemWatcher, QPoint, QTimer
from PySide6.QtWidgets import QApplication, QLabel, QPushButton, QToolButton


class ReloadTest(unittest.TestCase):
    def test_library_path_switch_with_shared_cache(self):
        """Compile the same renamed import in normal, live, then normal mode."""
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            source = root / "probe.sld"
            source.write_text(
                "(define-library (probe) (export value local) "
                "(import (scheme base) (rename (reactive) (define-reactive state))) "
                "(begin (state value 7) (define (local) (state n 1) n)))"
            )
            for live in (False, True, False):
                with self.subTest(live=live), patch.dict(
                    os.environ, OCOTILLO_BUILD_DIR=str(root / "cache")
                ):
                    session = ocotillo.load(
                        source="(import (scheme base) (reactive))",
                        filename=root / "check.scm",
                        library_path=[LIVE_DIR] if live else [],
                    )
                    owners = []
                    session["record!"] = owners.append
                    session["load-probe!"] = lambda: session.eval(
                        "(import (probe)) (define total (+ value (local)))"
                    )
                    session.eval("""
                        (parameterize ((retain-cell (lambda (name make)
                                                      (record! (binding-module)) (make))))
                          (load-probe!))
                    """)
                    self.assertEqual(session["total"], 8)
                    self.assertEqual(owners, ["probe"] if live else [])

    def test_live_edits(self):
        # The fixture must import its own editable copy of the Scheme modules.
        subprocess.run([sys.executable, __file__, "--live-edit-fixture"], check=True)

    def exercise_live_edits(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            shutil.copytree(ROOT / "src", root / "src")
            shutil.copytree(ROOT / "qt/src", root / "qt/src")
            shutil.copy(ROOT / "pyproject.toml", root)
            program = root / "store.scm"
            shutil.copy(ROOT / "demos/cart.scm", program)
            shutil.copytree(ROOT / "demos/styles", root / "styles")
            currency = root / "src/ocotillo_reactive/scheme/currency.sld"
            currency.write_text('(define-library (currency) (export prefix) '
                                '(import (scheme base) (reactive)) '
                                '(begin (define-reactive count 7) '
                                '(define prefix (if (= count 7) "$" "wrong"))))')
            program.write_text(program.read_text().replace("(only builtins format)",
                               "(currency) (only builtins format)").replace('"$"', "prefix"))
            launcher = root / "dev.scm"
            launcher.write_text(
                '(import (scheme base) (scheme process-context) (reactive qt live)) '
                '(define host (open-live-window (cadr (command-line))))'
            )
            ocotillo.run(launcher, [str(program)])
            window = next(w for w in QApplication.topLevelWidgets() if w.isVisible())
            button = window.findChild(QToolButton, "devTools")
            self.assertEqual(button.accessibleName(), "Development tools")
            menu = button.menu()
            diagnostic = menu.actions()[0]
            actions = {action.text(): action for action in menu.actions()}
            debounce = window.findChild(QTimer, "liveDebounce")
            animation = window.findChild(QTimer, "liveAnimation")

            def assert_overlay_position():
                central = window.centralWidget()
                corner = central.mapTo(window, QPoint(central.width(), central.height()))
                self.assertEqual(button.parentWidget(), window)
                self.assertEqual(button.x() + button.width() + 12, corner.x())
                self.assertEqual(button.y() + button.height() + 12, corner.y())
                self.assertTrue(button.isVisible())

            QApplication.processEvents()
            assert_overlay_position()
            window.resize(window.width() + 80, window.height() + 60)
            QApplication.processEvents()
            assert_overlay_position()

            def wait_for(predicate):
                deadline = time.monotonic() + 5
                while not predicate() and time.monotonic() < deadline:
                    QApplication.processEvents()
                    time.sleep(0.01)
                self.assertTrue(predicate())

            def label():
                return window.centralWidget().findChild(QLabel).text()

            def click(title):
                buttons = window.centralWidget().findChildren(QPushButton)
                next(button for button in buttons if button.text() == title).click()

            click("+")
            self.assertEqual(label(), "$12.50")
            previous = window.centralWidget()
            geometry = window.geometry()
            with patch("os.execv") as replace_process:
                actions["Restart panel"].trigger()
                replace_process.assert_not_called()
            self.assertIsNot(window.centralWidget(), previous)
            self.assertEqual(window.geometry(), geometry)
            self.assertEqual(label(), "$0.00")
            click("+")
            self.assertEqual(label(), "$12.50")
            old = window.centralWidget()
            source = program.read_text()
            sheet = root / "styles/default.qss"
            original = sheet.read_text()
            total = old.findChild(QLabel)
            self.assertEqual(total.font().pixelSize(), 40)
            replacement = sheet.with_suffix(".tmp")
            replacement.write_text(original.replace("40px", "33px"))
            replacement.replace(sheet)
            wait_for(lambda: total.font().pixelSize() == 33)
            self.assertIs(window.centralWidget(), old)
            self.assertEqual(label(), "$12.50")
            sheet.unlink()
            wait_for(lambda: "default.qss" in diagnostic.text())
            self.assertEqual(total.font().pixelSize(), 33)
            sheet.write_text(original)
            wait_for(lambda: total.font().pixelSize() == 40 and button.text() == "λ")
            self.assertIs(window.centralWidget(), old)
            click("Undo")
            self.assertEqual(label(), "$0.00")
            click("Redo")
            program.write_text("(")
            wait_for(lambda: debounce.isActive())
            self.assertEqual(window.statusBar().currentMessage(), "")
            frame = button.grab().toImage()
            wait_for(lambda: animation.isActive()
                     and button.grab().toImage() != frame)
            wait_for(lambda: not debounce.isActive())
            self.assertTrue(animation.isActive())
            phase = button.grab().toImage()
            window.findChild(QFileSystemWatcher).fileChanged.emit(str(program))
            self.assertEqual(button.grab().toImage(), phase)
            wait_for(lambda: not animation.isActive())
            self.assertEqual(button.text(), "λ !")
            self.assertIs(window.centralWidget(), old)
            self.assertIn("IncompleteInput", diagnostic.text())

            replacement = root / "saved.tmp"
            replacement.write_text(source.replace("Shopping Cart", "Updated Cart")
                                   .replace("(* count price)", "(- (* count price) discount)")
                                   .replace("(define-reactive count 0)",
                                            "(define-reactive count (error \"reran\"))\n"
                                            "(define-reactive discount 0)"))
            replacement.replace(program)
            wait_for(lambda: window.windowTitle() == "Updated Cart")
            self.assertEqual(label(), "$12.50")
            # The new initializer raises only when starting with fresh cells.
            # A failed restart must leave the current view and its state usable.
            current = window.centralWidget()
            actions["Restart panel"].trigger()
            self.assertIn("reran", diagnostic.text())
            self.assertIs(window.centralWidget(), current)
            self.assertEqual(label(), "$12.50")
            currency.write_text(currency.read_text().replace('"$"', '"USD "')
                                .replace("count 7)", "count 99)", 1))
            wait_for(lambda: label() == "USD 12.50")
            click("Undo")
            self.assertEqual(label(), "USD 0.00")

            qt = root / "qt/src/ocotillo_reactive_qt/scheme/reactive/qt.sld"
            qt.write_text(qt.read_text().replace('(QPushButton (text title))',
                          '(QPushButton (text (string-append "Live " title)))'))
            wait_for(lambda: any(b.text() == "Live +" for b in
                                 window.centralWidget().findChildren(QPushButton)))
            click("Live +")
            self.assertEqual(label(), "USD 12.50")
            self.assertEqual(button.text(), "λ")
            # A rejected revision must not leave its application-wide style
            # behind. A successful edit can remove the stylesheet altogether.
            current = window.centralWidget()
            program.write_text(
                '(import (scheme base) (reactive qt) (ocotillo python) '
                '        (only PySide6.QtWidgets QApplication)) '
                '(define pending (label "Rejected" (on-mount '
                '  (.setProperty (QApplication.instance) "failedMount" #t)))) '
                '(application (properties (styleSheet "QLabel { color: red; }")) '
                '(error "failed to build window"))'
            )
            wait_for(lambda: "failed to build window" in diagnostic.text())
            self.assertIs(window.centralWidget(), current)
            self.assertEqual(QApplication.instance().styleSheet(), original)
            program.write_text(
                '(import (scheme base) (reactive qt)) '
                '(import (reactive)) '
                '(define-reactive status "waiting") '
                '(application (window "Plain" (on-mount (set! status "mounted")) '
                '  (label status)))'
            )
            wait_for(lambda: window.windowTitle() == "Plain" and label() == "mounted")
            self.assertIsNone(QApplication.instance().property("failedMount"))
            self.assertEqual(QApplication.instance().styleSheet(), "")

            # A file selected after startup also belongs to this live panel.
            extra = root / "styles/large.qss"
            extra.write_text("QLabel { font-size: 28px; }")
            program.write_text("""
                (import (scheme base) (reactive) (reactive qt))
                (define-reactive large? #f)
                (application
                  (window "Scoped"
                    (properties (styleSheet (if large? (qss "styles/large.qss") "")))
                    (label "Measure")
                    (button "Expand" (on clicked () (set! large? #t)))))
            """)
            wait_for(lambda: window.windowTitle() == "Scoped")
            panel = window.centralWidget()
            size_label = panel.findChild(QLabel)
            click("Live Expand")
            wait_for(lambda: size_label.font().pixelSize() == 28)
            extra.write_text("QLabel { font-size: 32px; }")
            wait_for(lambda: size_label.font().pixelSize() == 32)
            self.assertIs(window.centralWidget(), panel)
            self.assertEqual(QApplication.instance().styleSheet(), "")

            core = root / "src/ocotillo_reactive/scheme/reactive/core.sld"
            core.write_text(core.read_text() + "\n;; edit\n")
            wait_for(lambda: "State engine changed" in diagnostic.text())
            with patch("os.execv") as replace_process:
                actions["Restart process"].trigger()
                replace_process.assert_called_once_with(
                    sys.executable, [sys.executable, *sys.orig_argv[1:]]
                )
            window.close()


if __name__ == "__main__":
    if sys.argv[1:] == ["--live-edit-fixture"]:
        ReloadTest().exercise_live_edits()
    else:
        unittest.main()
