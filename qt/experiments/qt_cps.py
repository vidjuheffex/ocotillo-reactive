"""Opt-in Qt driver for the companion Ocotillo selective CPS checkout."""

from contextlib import contextmanager
from contextvars import ContextVar, copy_context
from math import isfinite
from numbers import Real
from time import monotonic

from PySide6.QtCore import QCoreApplication, QTimer
from ocotillo_reactive_qt import handlers

from experiments import persistent_cps as vm
from experiments.effects import GraphRuntime
from experiments.selective_cps import TaskOutcome, make_mutex
from ocotillo import names
from ocotillo.runtime import control_runtime as control
from ocotillo.runtime.srfi18_runtime import SchemeTime

_slot = ContextVar("qt_signal_invocation", default=None)


class Disposed(BaseException):
    pass


class QtRuntime(GraphRuntime):
    def __init__(self, compiler, qt_await):
        super().__init__(compiler, cooperative_spawn=True)
        self.qt_await = qt_await
        self.ready = compiler.env[names.munge("future-ready?")]

    def direct_callable(self, proc):
        return proc is not self.qt_await and super().direct_callable(proc)

    def is_wait(self, proc, args):
        if proc is self.qt_await:
            return not (len(args) == 1 and callable(args[0]))
        return super().is_wait(proc, args)

    def start(self, proc, *args):
        slot = _slot.get()
        if slot is None:
            return super().start(proc, *args)
        state = self.enter(proc, *args)
        if isinstance(state, vm.Suspended):
            slot.parked = state
            return state
        return state.value

    def poll(self, args, target, wind):
        future, *options = args
        if not options:
            return super().poll((future,), target, wind)
        timeout = options[0]
        if len(options) > 2 or (len(options) == 2 and not callable(options[1])):
            raise TypeError("invalid touch options")
        if timeout is False:
            return super().poll((future,), target, wind)
        if isinstance(timeout, SchemeTime):
            delay = max(0, timeout.seconds - monotonic())
        elif isinstance(timeout, Real) and timeout is not True and isfinite(timeout) and timeout >= 0:
            delay = float(timeout)
        else:
            raise ValueError("invalid touch timeout")
        result = super().poll((future,), target, wind)
        if isinstance(result, vm.Suspended):
            slot = _slot.get()
            slot.deadline = monotonic() + delay
            slot.timeout = options[1] if len(options) == 2 else None
        return result

    def foreign_call(self, proc, args):
        if proc is not self.eager:
            return super().foreign_call(proc, args)
        thunk, = args
        if not callable(thunk):
            raise TypeError("expected a future thunk")
        slot = _slot.get()
        outcome = TaskOutcome()
        future = self.make_pending(False, make_mutex(), True, outcome.wait, outcome.callbacks.register)
        child = Invocation(slot.handler, outcome)
        child.schedule(lambda: self.enter(thunk))
        return future


class Invocation:
    def __init__(self, handler, outcome=None):
        self.handler = handler
        self.outcome = outcome
        self.bindings = control.capture_parameter_bindings()
        self.context = copy_context()
        self.context.run(vm._ACTIVE.set, None)
        self.context.run(_slot.set, self)
        self.context.run(handlers._driver.set, handler.factory)
        self.parked = self.deadline = self.timeout = None
        self.ticket = self.withdraw = self.timer = None
        self.handler.pending.add(self)

    def schedule(self, step):
        QTimer.singleShot(0, self.handler.app, lambda: self.advance(step))

    def advance(self, step, closing=False):
        if self.handler.closed and not closing:
            return

        def bound():
            try:
                return step()
            finally:
                self.bindings = control.capture_parameter_bindings()

        def turn():
            return self.context.run(control.run_with_parameter_bindings, bound, self.bindings)

        # Reactive batch need not return the result of its thunk.
        result = []
        self.parked = None
        try:
            self.handler.batch(lambda: result.append(turn()))
            state, = result
            if self.parked is not None and self.parked is not state:
                raise vm.Unsupported("the Qt signal wrapper must tail-call its compiled body")
            if isinstance(state, vm.Suspended):
                if self.handler.closed:
                    return self.advance(lambda: state.abort(Disposed()), closing=True)
                self.park(state)
                return
        except BaseException as exc:
            self.finish()
            if self.outcome is not None:
                reason = exc.payload if isinstance(exc, control.SchemeRaise) else exc
                self.outcome.publish(lambda: control.raise_(reason))
            elif not isinstance(exc, Disposed):
                raise
        else:
            self.finish()
            if self.outcome is not None:
                self.outcome.publish(lambda: state.value)

    def finish(self):
        self.detach()
        self.handler.pending.discard(self)

    def detach(self):
        self.ticket = None
        if self.withdraw is not None:
            self.withdraw()
            self.withdraw = None
        if self.timer is not None:
            self.timer.stop()
            self.timer.deleteLater()
            self.timer = None

    def park(self, state):
        self.parked = state
        ticket = self.ticket = object()
        app = self.handler.app

        def deliver(expired=False):
            if self.ticket is not ticket or self.handler.closed:
                return
            if expired and monotonic() < self.deadline:
                arm()
                return
            timeout = self.timeout
            self.detach()
            self.deadline = self.timeout = None
            if expired and not state.runtime.ready(state.future):
                if timeout is None:
                    self.advance(lambda: state.abort(control.SchemeError("future wait timed out")))
                else:
                    state.resumed = True
                    code = vm.Code((), None, (("const", timeout), ("tail", 0)))
                    self.advance(lambda: state.runtime._drive(code, 0, [], {}, state.frame, state.wind))
            else:
                self.advance(state.resume)

        def arm():
            self.timer.start(max(1, int(min(2_000_000, self.deadline - monotonic()) * 1000)))

        self.withdraw = state.runtime.register(state.future, lambda _: QTimer.singleShot(0, app, deliver))
        if self.deadline is not None:
            self.timer = QTimer()
            self.timer.setSingleShot(True)
            self.timer.timeout.connect(lambda: deliver(True))
            arm()

    def cancel(self):
        state = self.parked
        self.detach()
        if state is not None:
            self.advance(lambda: state.abort(Disposed()), closing=True)
        else:
            self.finish()
            if self.outcome is not None:
                self.outcome.publish(lambda: control.raise_(Disposed()))


class Handler:
    def __init__(self, owner, batch):
        self.factory = Handler
        self.batch = batch
        self.pending = set()
        self.closed = False
        self.app = QCoreApplication.instance()
        owner.destroyed.connect(self.close)

    def __call__(self, callback):
        if not self.closed:
            Invocation(self).advance(callback)

    def close(self, *_):
        self.closed = True
        for invocation in tuple(self.pending):
            invocation.cancel()


@contextmanager
def compiled_view():
    token = handlers._driver.set(Handler)
    try:
        yield
    finally:
        handlers._driver.reset(token)
