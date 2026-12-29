"""Exercise real signals outside the test runner's Qt and signal state."""

import os
import subprocess
import sys
import textwrap
import unittest


class InterruptTests(unittest.TestCase):
    def run_app(self, source):
        result = subprocess.run(
            [sys.executable, "-c", textwrap.dedent(source)],
            env={**os.environ, "QT_QPA_PLATFORM": "offscreen"},
            capture_output=True, text=True, timeout=20,
        )
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("KeyboardInterrupt", result.stderr)
        self.assertNotIn("Traceback", result.stderr)
        self.assertIn("done", result.stdout)

    @unittest.skipUnless(os.name == "posix", "uses POSIX SIGINT delivery")
    def test_standalone_interrupt_and_restore(self):
        self.run_app("""
            import os, signal, subprocess, sys
            import ocotillo
            from PySide6.QtCore import QTimer
            from PySide6.QtWidgets import QApplication

            signal.signal(signal.SIGINT, signal.default_int_handler)
            session = ocotillo.Session()
            session.eval("(import (scheme base) (reactive qt))")
            app = QApplication.instance()
            quits = []
            app.aboutToQuit.connect(lambda: quits.append(True))
            # Send from another process while the native loop is idle.
            child = subprocess.Popen([sys.executable, "-c",
                "import os, signal, sys, time; pid = int(sys.argv[1]); "
                "time.sleep(.2); os.kill(pid, signal.SIGINT); "
                "time.sleep(.2); os.kill(pid, signal.SIGINT)", str(os.getpid())])
            QTimer.singleShot(5000, lambda: app.exit(9))
            status = app.exec()
            assert status == 0, status
            assert child.wait(timeout=5) == 0
            assert quits == [True]
            assert signal.getsignal(signal.SIGINT) is signal.default_int_handler
            assert signal.set_wakeup_fd(-1) == -1
            print("done")
        """)

    def test_existing_handler_and_wakeup_socket(self):
        self.run_app("""
            import signal, socket
            from PySide6.QtCore import QTimer
            from ocotillo_reactive_qt.application import StandaloneApplication

            app = StandaloneApplication([])
            def custom(*args):
                pass
            signal.signal(signal.SIGINT, custom)
            QTimer.singleShot(0, lambda: app.exit(int(signal.getsignal(signal.SIGINT) is not custom)))
            assert app.exec() == 0
            assert signal.getsignal(signal.SIGINT) is custom
            signal.signal(signal.SIGINT, signal.default_int_handler)
            reader, writer = socket.socketpair()
            with reader, writer:
                writer.setblocking(False)
                signal.set_wakeup_fd(writer.fileno())
                QTimer.singleShot(0, app.quit)
                assert app.exec() == 0
                assert signal.set_wakeup_fd(-1) == writer.fileno()
            print("done")
        """)
