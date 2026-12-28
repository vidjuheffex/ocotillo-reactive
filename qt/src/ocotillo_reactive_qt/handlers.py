"""Bind Ocotillo signal handlers to the existing Qt application thread."""

from math import ceil
from time import monotonic

from ocotillo.scheduler import ScheduledHandler
from PySide6.QtCore import QCoreApplication, QTimer, Qt


class _Timer:
    """Qt timers take signed 32-bit milliseconds. Split very long waits."""

    def __init__(self, seconds, callback):
        self.timer = QTimer()
        self.timer.setSingleShot(True)
        self.timer.setTimerType(Qt.TimerType.PreciseTimer)
        deadline = monotonic() + seconds

        def expire():
            remaining = deadline - monotonic()
            if remaining <= 0:
                callback()
            else:
                self._arm(remaining)

        self.timer.timeout.connect(expire)
        self._arm(seconds)

    def _arm(self, seconds):
        self.timer.start(max(1, ceil(min(seconds, 2_000_000) * 1000)))

    def cancel(self):
        self.timer.stop()
        self.timer.deleteLater()


class QtScheduler:
    """Post to the application's thread, including from a worker."""

    def __init__(self):
        self.app = QCoreApplication.instance()

    def call_soon(self, callback):
        QTimer.singleShot(0, self.app, callback)

    call_soon_threadsafe = call_soon

    def call_later(self, seconds, callback):
        return _Timer(seconds, callback)


class Handler(ScheduledHandler):
    def __init__(self, owner, batch):
        super().__init__(QtScheduler(), batch=batch, worker_producers=True)
        owner.destroyed.connect(self.close)
