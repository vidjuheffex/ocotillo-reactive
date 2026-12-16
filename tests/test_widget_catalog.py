"""Exercise the checked-in widget catalog through Ocotillo and native Qt."""

import os
import re
import subprocess
import sys
import unittest
from pathlib import Path

os.environ.setdefault("QT_QPA_PLATFORM", "offscreen")

import ocotillo
from PySide6 import QtWidgets

ROOT = Path(__file__).resolve().parents[1]

# Supply values for the documented argument types. Each constructor receives
# its own reactive state so one control cannot mask another's initial value.
ARGUMENTS = {
    "choices": "'(\"One\" \"Two\")",
    "expression": "12",
    "orientation": "Qt.Horizontal",
    "parent": "owner",
    "shape": "QRubberBand.Rectangle",
    "state": "initial",
    "title": '"Test"',
}
INITIAL = {
    "calendar": "(QDate 2026 12 16)",
    "checkbox": "#t",
    "date-edit": "(QDate 2026 12 16)",
    "date-time-edit": "(QDateTime (QDate 2026 12 16) (QTime 12 30))",
    "double-spin-box": "1.25",
    "font-combo-box": "(QFont)",
    "key-sequence-edit": '(QKeySequence "Ctrl+L")',
    "radio-button": "#t",
    "text-area": '"test"',
    "text-edit": '"<b>test</b>"',
    "text-field": '"test"',
    "time-edit": "(QTime 12 30)",
}


class CatalogTest(unittest.TestCase):
    """Verify generation and the public constructors without opening windows."""

    def test_generated_files_current(self):
        """Detect drift between Qt metadata, Scheme and the reference."""
        subprocess.run(
            [sys.executable, "tools/generate_widgets.py", "--check"], cwd=ROOT, check=True
        )

    def test_documented_constructors(self):
        """Instantiate every published signature, including required parent arguments."""
        catalog = (ROOT / "docs/widgets.md").read_text(encoding="utf-8")
        rows = re.findall(r"^\| `\(([^)]+)\)` \| `(Q\w+)`", catalog, re.MULTILINE)
        self.assertTrue(rows)
        ocotillo.libraries.discover(ROOT / "tests/test_qt_widgets.scm")
        session = ocotillo.Session({"__name__": "__main__"})
        session.run("""
            (import (scheme base) (ocotillo python) (reactive) (reactive qt)
                    (only PySide6.QtCore Qt QDate QTime QDateTime)
                    (only PySide6.QtGui QFont QKeySequence)
                    (only PySide6.QtWidgets QRubberBand))
            (define owner (splitter))
        """)
        for signature, native in rows:
            with self.subTest(signature=signature):
                name, *parameters = signature.split()
                args = " ".join(ARGUMENTS[arg] for arg in parameters)
                if name == "text-browser":
                    args = '"<b>test</b>"'
                session.run(f"""
                    (define instance
                      (let ()
                        (define-reactive initial {INITIAL.get(name, "1")})
                        ({name} {args} (properties (objectName "{name}")))))
                """)
                instance = session.env["instance"]
                self.assertIsInstance(instance, getattr(QtWidgets, native))
                self.assertEqual(instance.objectName(), name)
                instance.deleteLater()


if __name__ == "__main__":
    unittest.main()
