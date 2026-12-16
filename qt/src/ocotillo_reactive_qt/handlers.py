"""Suspend ordinary Qt callbacks without moving widget code off the UI thread."""

from contextvars import copy_context
from numbers import Real
from time import monotonic
from weakref import ref

from greenlet import GreenletExit, getcurrent, greenlet
from PySide6.QtCore import QCoreApplication, QTimer

from ocotillo.runtime import control_runtime as control
from ocotillo.runtime.srfi18_runtime import SchemeTime


class _Environment:
    """Keep Ocotillo's thread-local parameters and guards with their stack.

    Greenlets preserve Python context variables. Ocotillo 0.14.8 stores its
    desktop Scheme environment in thread locals, so save that separately.
    Restore converted bindings directly to avoid calling converters twice.
    """

    def __init__(self):
        self.state = vars(control._state).copy()
        self.bindings = control.capture_parameter_bindings()

    def restore(self):
        for parameter, _ in reversed(control.capture_parameter_bindings()):
            parameter._stack().pop()
        vars(control._state).clear()
        vars(control._state).update(self.state)
        for parameter, value in self.bindings:
            parameter._stack().append(value)


class _Invocation(greenlet):
    """One signal invocation, with at most one suspended wait at a time."""

    def __init__(self, handler, callback):
        super().__init__(callback)
        self.gr_context = copy_context()
        self.handler = handler
        self.saved = None
        self.withdraw = None
        self.timer = None

    def advance(self, cancel=False):
        """Run to the next wait or return, then let the reactive batch flush."""
        self.parent = getcurrent()
        caller = _Environment()
        if self.saved is not None:
            self.saved.restore()
            self.saved = None
        try:
            if cancel:
                self.throw()
            else:
                self.switch()
        finally:
            if not self.dead:
                self.saved = _Environment()
            caller.restore()

    def pause(self, future, subscribe, seconds):
        """Return control to the signal dispatcher until this wait settles."""
        if self.handler.closed:
            raise GreenletExit()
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
        self.parent.switch()

    def detach(self):
        """Disarm both delivery paths before resuming or disposing the stack."""
        self.handler.pending.discard(self)
        self.resume = None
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


def wait(future, subscribe, retrieve, *options):
    """Use native SRFI 290 retrieval outside handlers and for immediate results."""
    current = getcurrent()
    if not isinstance(current, _Invocation) or len(options) > 2:
        return retrieve(future, *options)
    if len(options) == 2 and not callable(options[1]):
        return retrieve(future, *options)
    timeout = options[0] if options else False
    if timeout is False:
        seconds = None
    elif isinstance(timeout, SchemeTime):
        seconds = timeout.seconds - monotonic()
    elif isinstance(timeout, Real) and timeout is not True:
        seconds = float(timeout)
    else:
        return retrieve(future, *options)
    if seconds is not None and not 0 < seconds < float("inf"):
        return retrieve(future, *options)

    def suspend():
        current.pause(future, subscribe, seconds)
        return retrieve(future, 0, *options[1:])

    # A zero-timeout demand starts dormant jobs without blocking Qt.
    return retrieve(future, 0, suspend)
