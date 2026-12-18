"""Verify a Scheme panel's lifetime inside a Python-owned Qt application."""

import gc
import os
import sys
import shutil
import tempfile
import time
import unittest
import weakref
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from PySide6.QtCore import QCoreApplication, QEvent, QPoint
from PySide6.QtGui import QKeySequence
from PySide6.QtTest import QTest
from PySide6.QtWidgets import QApplication, QPushButton, QSlider, QToolButton

from demos.embedded_mixer import MixerWindow


class EmbeddedMixerTest(unittest.TestCase):
    def test_live_reload_keeps_the_host_and_each_tabs_color(self):
        app = QApplication.instance() or QApplication([])
        def wait_for(predicate):
            deadline = time.monotonic() + 5
            while not predicate() and time.monotonic() < deadline:
                QTest.qWait(20)
            self.assertTrue(predicate())

        demos = Path(__file__).resolve().parents[1] / "demos"
        with tempfile.TemporaryDirectory() as temp:
            source = Path(temp) / "embedded-mixer.scm"
            shutil.copy(demos / source.name, source)
            shutil.copytree(demos / "mixer", source.parent / "mixer")
            host = MixerWindow(dev=True, source=source)
            # Remove the watcher before the fixture directory disappears.
            self.addCleanup(QCoreApplication.sendPostedEvents, None, QEvent.Type.DeferredDelete)
            self.addCleanup(host.deleteLater)
            host.show()
            host.add_panel()
            tabs = host.tabs
            button = host.findChild(QToolButton, "devTools")
            def assert_overlay_position():
                central = host.centralWidget()
                corner = central.mapTo(host, QPoint(central.width(), central.height()))
                self.assertEqual(button.parentWidget(), host)
                self.assertEqual(button.x() + button.width() + 12, corner.x())
                self.assertEqual(button.y() + button.height() + 12, corner.y())
            QTest.qWait(20)
            assert_overlay_position()
            host.resize(host.width() + 60, host.height() + 40)
            QTest.qWait(20)
            assert_overlay_position()
            tabs.widget(0).findChild(QSlider).setValue(180)
            tabs.widget(0).findChild(QSlider).setValue(210)
            def click(index, title):
                buttons = tabs.widget(index).findChildren(QPushButton)
                button = next(button for button in buttons if button.text() == title)
                self.assertTrue(button.isEnabled())
                button.click()

            click(0, "Undo")
            tabs.widget(1).findChild(QSlider).setValue(20)
            old = tabs.widget(0)
            text = source.read_text()
            source.write_text("(")
            wait_for(lambda: button.text() == "λ !")
            self.assertIs(tabs.widget(0), old)
            source.write_text(text.replace('"Red"', '"Scarlet"'))
            wait_for(lambda: tabs.widget(0) is not old)
            self.assertEqual(tabs.currentIndex(), 1)
            for i, value in enumerate([180, 20]):
                slider = tabs.widget(i).findChild(QSlider)
                self.assertEqual(slider.accessibleName(), "Scarlet")
                self.assertEqual(slider.value(), value)
            first = tabs.widget(0).findChild(QSlider)
            click(0, "Redo")
            self.assertEqual(first.value(), 210)
            click(0, "Undo")
            click(0, "Undo")
            self.assertEqual(first.value(), 63)
            self.assertEqual(tabs.widget(1).findChild(QSlider).value(), 20)
            click(1, "Undo")
            self.assertEqual(tabs.widget(1).findChild(QSlider).value(), 63)
            self.assertTrue(host.isVisible())

    def test_independent_panels_and_host_ownership(self):
        app = QApplication.instance() or QApplication([])
        app.setStyleSheet("QMainWindow { background-color: #293444; }")
        style = app.style()
        theme = app.styleSheet()
        host = MixerWindow()
        self.addCleanup(host.close)
        host.show()
        host.activateWindow()
        app.processEvents()

        first = host.tabs.widget(0).findChild(QSlider)
        first.setValue(180)
        for _ in range(2):
            QTest.keySequence(host, QKeySequence(QKeySequence.StandardKey.New))
            self.assertEqual(host.tabs.count(), 2)
            second = host.tabs.widget(1).findChild(QSlider)
            self.assertEqual(second.value(), 63)
            second.setValue(0)
            self.assertEqual(first.value(), 180)
            def button(index, text):
                buttons = host.tabs.widget(index).findChildren(QPushButton)
                return next(button for button in buttons if button.text() == text)

            host.tabs.setCurrentIndex(0)
            button(0, "Undo").click()
            self.assertEqual((first.value(), second.value()), (63, 0))
            second.setValue(10)
            self.assertTrue(button(0, "Redo").isEnabled())
            button(0, "Redo").click()
            self.assertEqual((first.value(), second.value()), (180, 10))
            host.close_panel(1)
            QCoreApplication.sendPostedEvents(None, QEvent.Type.DeferredDelete)

        class Observer:
            def __call__(self, color):
                self.color = color

        observer = Observer()
        ref = weakref.ref(observer)
        panel = host.make_panel(host.make_document(), observer)
        host.tabs.addTab(panel, "Observer")
        panel.findChild(QSlider).setValue(128)
        self.assertEqual(observer.color, "#8067F4")
        del observer
        self.assertIsNotNone(ref())
        host.close_panel(1)
        QCoreApplication.sendPostedEvents(None, QEvent.Type.DeferredDelete)
        gc.collect()
        self.assertIsNone(ref(), "destroying a panel releases its color subscription")

        self.assertIs(QApplication.instance(), app)
        self.assertIs(app.style(), style)
        self.assertEqual(app.styleSheet(), theme)
        first.setValue(181)
        self.assertIn("#B567F4", host.statusBar().currentMessage())


if __name__ == "__main__":
    unittest.main()
