"""Suspend ordinary Qt callbacks without moving widget code off the UI thread."""

from contextvars import copy_context
from time import monotonic
from weakref import ref

from ocotillo.runtime.cooperative import Machine, Parked
from PySide6.QtCore import QCoreApplication, QTimer


class _Disposed(BaseException):
    pass


class _Invocation:
    """Run one Scheme stack in a fresh reactive batch on each Qt turn."""

    def __init__(self, handler, callback):
        self.context = copy_context()
        self.handler = handler
        self.callback = callback
        self.parked = self.timer = self.withdraw = None

    def advance(self, cancel=False):
        try:
            self.context.run(self._step, cancel)
        except _Disposed:
            pass

    def _step(self, cancel):
        parked, self.parked = self.parked, None
        if parked is None:
            state = Machine(self.callback).advance()
        else:
            state = parked.resume(error=_Disposed() if cancel else None)
        while isinstance(state, Parked):
            if self.handler.closed:
                state = state.resume(error=_Disposed())
                continue
            self.parked = state
            try:
                self.pause(state.wait.future, state.wait.register, state.wait.delay)
            except Exception as error:
                self.detach()
                self.parked = None
                state = state.resume(error=error)
            else:
                break

    def pause(self, future, subscribe, seconds):
        """Return control to the signal dispatcher until this wait settles."""
        app = QCoreApplication.instance()
        weak = ref(self)

        def resume():
            invocation = weak()
            if invocation is not None and invocation.resume is resume:
                invocation.detach()
                invocation.handler.batch(invocation.advance)

        self.resume = resume
        self.withdraw = subscribe(future, lambda ready: QTimer.singleShot(0, app, resume))
        self.handler.pending.add(self)
        if seconds is not None:
            deadline = monotonic() + seconds
            self.timer = QTimer()
            self.timer.setSingleShot(True)

            def expire():
                if self.resume is resume:
                    remaining = deadline - monotonic()
                    if remaining <= 0:
                        resume()
                    else:
                        self.timer.start(max(1, int(min(remaining, 2_000_000) * 1000)))

            self.timer.timeout.connect(expire)
            self.timer.start(max(1, int(min(seconds, 2_000_000) * 1000)))

    def detach(self):
        """Disarm both delivery paths before resuming or disposing the stack."""
        self.handler.pending.discard(self)
        self.resume = None
        if self.withdraw is not None:
            self.withdraw()
        self.withdraw = None
        if self.timer is not None:
            self.timer.stop()
            self.timer.deleteLater()
            self.timer = None


class Handler:
    """Own signal invocations until the widget or its live view goes away."""

    def __init__(self, owner, batch):
        self.batch = batch
        self.pending = set()
        self.closed = False
        owner.destroyed.connect(self.close)

    def __call__(self, callback):
        if not self.closed:
            self.batch(_Invocation(self, callback).advance)

    def close(self, *_):
        self.closed = True
        for invocation in tuple(self.pending):
            invocation.detach()
            invocation.advance(cancel=True)
