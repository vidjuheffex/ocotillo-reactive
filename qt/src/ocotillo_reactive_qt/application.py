"""PySide signal adapters and standalone event loop handling."""

import signal
import socket
import threading

from PySide6.QtCore import QSocketNotifier, QTimer
from PySide6.QtWidgets import QApplication


class StandaloneApplication(QApplication):
    def exec(self):
        # Embedded hosts create their own QApplication. Also respect a
        # launcher's custom signal handler or existing signal wakeup fd.
        if (threading.current_thread() is not threading.main_thread()
                or signal.getsignal(signal.SIGINT) is not signal.default_int_handler):
            return super().exec()

        reader, writer = socket.socketpair()
        with reader, writer:
            reader.setblocking(False)
            writer.setblocking(False)
            notifier = QSocketNotifier(reader.fileno(), QSocketNotifier.Type.Read)

            # uv can forward SIGINT again about 200 ms after the terminal
            # delivered it. Coalesce that burst before restoring the handler.
            quit_timer = QTimer()
            quit_timer.setSingleShot(True)
            quit_timer.timeout.connect(self.quit)

            def drain():
                if signal.SIGINT in reader.recv(4096) and not quit_timer.isActive():
                    quit_timer.start(300)

            notifier.activated.connect(drain)
            previous = signal.set_wakeup_fd(writer.fileno(), warn_on_full_buffer=False)
            if previous != -1:
                signal.set_wakeup_fd(previous)
                notifier.setEnabled(False)
                return super().exec()

            # Python writes a signal byte even when Qt is idle in native code.
            # Let Qt request shutdown outside the signal handler.
            original = signal.signal(signal.SIGINT, lambda *_: None)
            try:
                return super().exec()
            finally:
                notifier.setEnabled(False)
                signal.set_wakeup_fd(previous)
                signal.signal(signal.SIGINT, original)


def single_argument_slot(callback):
    """Expose a fixed one-argument signature for PySide signal overload selection."""
    return lambda value: callback(value)
