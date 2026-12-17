"""Exercise the installed wheel from a consumer directory with no project config."""

import os
import subprocess
import sys
from pathlib import Path
from tempfile import TemporaryDirectory

import ocotillo_reactive_qt as qt

import ocotillo_reactive as reactive

PROGRAM = """
(import (scheme base) (ocotillo python) (reactive) (reactive flow)
        (reactive qt) (reactive qt live)
        (only PySide6.QtWidgets QApplication))

(define app (QApplication.instance))
(unless (equal? "" (.styleSheet app)) (error "Unexpected library theme"))
(unless (= 42 (await (async 42))) (error "Expected a result from the Qt async API"))
(parameterize ((present-ui (lambda (widget)
                             (unless (equal? "/* base */\\n/* override */" (.styleSheet widget))
                               (error "Stylesheets out of order")))))
  (application
    (window "Consumer"
      (properties (styleSheet (qss "base.qss" "local.qss"))))))

(define items (table-view (lambda () '("One")) values (list (table-column "Item" values))))
(unless (= 1 (.rowCount (.model items))) (error "Expected one table row"))

(define-reactive volume 25)
(define bar (slider volume))
(define box (spin-box volume))
(.setValue box 42)
(unless (= volume 42 (.value bar)) (error "Edit did not reach the slider"))
(undo)
(unless (= volume 25 (.value bar) (.value box)) (error "Undo did not update both controls"))
"""


def main():
    """Verify packaged resources and discover Scheme libraries via the console script."""
    if any(
        module.PACKAGE_DIR.is_relative_to(Path(__file__).resolve().parents[1])
        for module in (reactive, qt)
    ):
        raise RuntimeError("Expected a wheel installation, found the source tree")
    if not qt.stylesheet("development.qss").strip():
        raise RuntimeError("Empty development stylesheet")
    for path in (
        reactive.PACKAGE_DIR / "dev-libs/reactive.sld",
        qt.PACKAGE_DIR / "live_overlay.py",
    ):
        if not path.is_file():
            raise FileNotFoundError(path)

    with TemporaryDirectory() as directory:
        source = Path(directory) / "app"
        source.mkdir()
        (source / "base.qss").write_text("/* base */", encoding="utf-8")
        (source / "local.qss").write_text("/* override */", encoding="utf-8")
        program = source / "consumer.scm"
        program.write_text(PROGRAM, encoding="utf-8")
        env = dict(os.environ, QT_QPA_PLATFORM="offscreen")
        env.pop("PYTHONPATH", None)
        subprocess.run(
            [Path(sys.executable).with_name("ocotillo"), program],
            cwd=directory,
            env=env,
            check=True,
        )


if __name__ == "__main__":
    main()
