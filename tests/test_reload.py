"""Exercise editor saves through the live cart's Qt event loop."""

import os
import shutil
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest.mock import patch

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

from ocotillo_reactive.live import LiveApp
from PySide6.QtWidgets import QLabel, QPushButton


class ReloadTest(unittest.TestCase):
    def test_live_edits(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            shutil.copytree(ROOT / "src", root / "src")
            shutil.copy(ROOT / "pyproject.toml", root)
            program = root / "store.scm"
            shutil.copy(ROOT / "src/ocotillo_reactive/demos/cart.scm", program)
            currency = root / "src/ocotillo_reactive/scheme/currency.sld"
            currency.write_text('(define-library (currency) (export prefix) '
                                '(import (scheme base) (reactive)) '
                                '(begin (define-reactive count 7) '
                                '(define prefix (if (= count 7) "$" "wrong"))))')
            program.write_text(program.read_text().replace("(only builtins format)",
                               "(currency) (only builtins format)").replace('"$"', "prefix"))
            cart = LiveApp(program)

            def wait_for(predicate):
                deadline = time.monotonic() + 5
                while not predicate() and time.monotonic() < deadline:
                    cart.app.processEvents()
                    time.sleep(0.01)
                self.assertTrue(predicate())

            def label():
                return cart.window.centralWidget().findChild(QLabel).text()

            def click(title):
                buttons = cart.window.centralWidget().findChildren(QPushButton)
                next(button for button in buttons if button.text() == title).click()

            click("+")
            self.assertEqual(label(), "$12.50")
            old = cart.window.centralWidget()
            source = program.read_text()
            program.write_text("(")
            wait_for(lambda: cart.timer.isActive())
            self.assertEqual(cart.window.statusBar().currentMessage(), "")
            frame = cart.dev_button.grab().toImage()
            wait_for(lambda: cart.dev_button.animation.isActive()
                     and cart.dev_button.grab().toImage() != frame)
            wait_for(lambda: not cart.timer.isActive())
            self.assertTrue(cart.dev_button.animation.isActive())
            phase = cart.dev_button.angle
            cart.schedule_refresh(program)
            self.assertEqual(cart.dev_button.angle, phase)
            wait_for(lambda: not cart.dev_button.animation.isActive())
            self.assertEqual(cart.dev_button.text(), "λ !")
            self.assertIs(cart.window.centralWidget(), old)
            self.assertIn("IncompleteInput", cart.diagnostic.text())

            replacement = root / "saved.tmp"
            replacement.write_text(source.replace("Shopping Cart", "Updated Cart")
                                   .replace("(define-reactive count 0)",
                                            "(define-reactive count (error \"reran\"))\n"
                                            "(define-reactive discount 0)"))
            replacement.replace(program)
            wait_for(lambda: cart.window.windowTitle() == "Updated Cart")
            self.assertEqual(label(), "$12.50")
            self.assertIn(("__main__", "discount"), cart.cells)
            currency.write_text(currency.read_text().replace('"$"', '"USD "')
                                .replace("count 7)", "count 99)", 1))
            wait_for(lambda: label() == "USD 12.50")
            click("Undo")
            self.assertEqual(label(), "USD 0.00")

            qt = root / "src/ocotillo_reactive/scheme/reactive/qt.sld"
            qt.write_text(qt.read_text().replace('(QPushButton (text title))',
                          '(QPushButton (text (string-append "Live " title)))'))
            wait_for(lambda: any(b.text() == "Live +" for b in
                                 cart.window.centralWidget().findChildren(QPushButton)))
            click("Live +")
            self.assertEqual(label(), "USD 12.50")
            self.assertEqual(cart.dev_button.text(), "λ")
            core = root / "src/ocotillo_reactive/scheme/reactive.sld"
            core.write_text(core.read_text() + "\n;; edit\n")
            wait_for(lambda: "State engine changed" in cart.diagnostic.text())
            with patch("ocotillo_reactive.live.os.execv") as replace_process:
                cart.dev_menu.actions()[-1].trigger()
                replace_process.assert_called_once_with(
                    sys.executable, [sys.executable, *sys.orig_argv[1:]]
                )
            cart.window.close()


if __name__ == "__main__":
    unittest.main()
