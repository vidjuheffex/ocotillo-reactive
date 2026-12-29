"""Resolve assets from the source tree or the relocated module."""

import unittest
from pathlib import Path
from types import SimpleNamespace

from ocotillo_reactive_qt import qss_directory


class ResourceDirectoryTests(unittest.TestCase):
    def test_resource_directory(self):
        root = Path(__file__).resolve().parent
        module = root / "dist" / "view.py"
        source = root / "src" / "view.sld"
        lookup = compile("qss_directory()", str(module), "eval")
        for path, expected in ((None, module.parent), (source, source.parent)):
            with self.subTest(path=path):
                library = SimpleNamespace(path=path)
                spec = SimpleNamespace(loader=SimpleNamespace(library=library))
                self.assertEqual(
                    eval(lookup, {"__spec__": spec, "qss_directory": qss_directory}),
                    expected,
                )
