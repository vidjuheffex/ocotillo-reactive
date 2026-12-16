"""Embed Scheme mixer panels in a Python-owned Qt window and event loop."""

import argparse
import sys
from pathlib import Path

import ocotillo
from PySide6.QtGui import QKeySequence, QShortcut
from PySide6.QtWidgets import QApplication, QMainWindow, QPushButton, QTabWidget

from ocotillo_reactive import LIBRARY_DIR, configure_live
from ocotillo_reactive_qt import LIBRARY_DIR as QT_LIBRARY_DIR


def panel_session(source, dev=False):
    """Locate Scheme libraries beside the panel and in the installed package."""
    if dev:
        configure_live(source, QT_LIBRARY_DIR)
    else:
        ocotillo.libraries.discover(source, library_path=[LIBRARY_DIR, QT_LIBRARY_DIR])
    return ocotillo.Session()


class MixerWindow(QMainWindow):
    """Manage panel creation, ownership, and shortcuts in the host."""

    def __init__(self, dev=False, source=None):
        super().__init__()
        source = source or Path(__file__).with_name("embedded-mixer.scm")
        session = panel_session(source, dev)
        session.run("(import (scheme base) (mixer document)) (define newdocument make-mixer-document)")
        self.make_document = session.env["newdocument"]
        self.make_panel = None
        self.setWindowTitle("Embedded mixers")
        self.tabs = QTabWidget()
        self.tabs.setTabsClosable(True)
        self.tabs.tabCloseRequested.connect(self.close_panel)
        self.setCentralWidget(self.tabs)
        self.panel_count = 0
        new_panel = QPushButton("＋ New mixer", self)
        new_panel.setAccessibleName("New mixer")
        new_panel.setMinimumHeight(30)
        QShortcut(QKeySequence(QKeySequence.StandardKey.New), self).activated.connect(self.add_panel)
        new_panel.clicked.connect(self.add_panel)
        self.addToolBar("Mixers").addWidget(new_panel)
        if dev:
            session.run("(import (scheme base) (reactive qt live)) (define attach watch-factory!)")
            session.env["attach"](self, str(source), "mixer", self.prepare_reload)
        else:
            session.run(source.read_text(encoding="utf-8"), source)
            self.make_panel = session.env["mixer"]
            self.add_panel()

    def build_panel(self, factory, name, document=None):
        """Bind a replacement view to the tab’s document, or start a new mix."""
        if document is None:
            document = self.make_document()

        def report(value):
            self.statusBar().showMessage(f"{name} · {value}")

        panel = factory(document, report)
        panel.document = document
        return panel

    def prepare_reload(self, factory):
        """Build replacement panels against the open tabs’ existing documents.

        Returns:
            A callback that swaps the tabs after every panel builds successfully.
        """
        panels = []
        try:
            for i in range(self.tabs.count()):
                old = self.tabs.widget(i)
                name = self.tabs.tabText(i)
                panels.append((name, self.build_panel(factory, name, old.document)))
            if self.make_panel is None:
                panels.append(("Mixer 1", self.build_panel(factory, "Mixer 1")))
        except Exception:
            for _, panel in panels:
                panel.deleteLater()
            raise

        def install():
            selected = self.tabs.currentIndex()
            if self.make_panel is None:
                self.panel_count = 1
            self.make_panel = factory
            while self.tabs.count():
                self.close_panel(0)
            for name, panel in panels:
                self.tabs.addTab(panel, name)
            self.tabs.setCurrentIndex(max(0, selected))

        return install

    def add_panel(self):
        """Mount an independent Scheme widget in a new tab."""
        if self.make_panel is None:
            return
        self.panel_count += 1
        name = f"Mixer {self.panel_count}"
        panel = self.build_panel(self.make_panel, name)
        index = self.tabs.addTab(panel, name)
        self.tabs.setCurrentIndex(index)

    def close_panel(self, index):
        """Destroy the tab's widget and release its Scheme subscriptions."""
        panel = self.tabs.widget(index)
        self.tabs.removeTab(index)
        panel.deleteLater()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dev", action="store_true", help="live reload Scheme mixer panels")
    options = parser.parse_args()
    app = QApplication(sys.argv)
    host = MixerWindow(dev=options.dev)
    host.show()
    sys.exit(app.exec())
