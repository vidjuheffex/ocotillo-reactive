# Qt continuation driver experiment

This is a companion to [Ocotillo PR 177](https://github.com/vidjuheffex/ocotillo/pull/177)
at `16d684060dba19ba5ab91724774a362c7717a4a7`. Keep both checkouts together.
It is a source-tree experiment. The installed wheel does not bundle the
experimental compiler or change the normal dependency set.

Use `compiled_view()` while constructing a view. The existing (reactive qt)
widget macros create handlers through the private factory. They retain the
driver selected at construction. The ordinary path lazily imports the
previous handler implementation, which still requires greenlet. The
experimental path runs without that package. It uses the existing Qt loop
and needs no asyncio loop or additional GUI thread.

The test harness compiles an ordinary Scheme procedure with the experimental
emitter and uses the regular button macro to call it. It aliases the Qt
await binding as qt-await to test its identity alongside (srfi 290).

```scheme
(define (load-data)
  (report (qt-await (async (+ 1 (qt-await (async 41)))))))
(define ui (button "Run" (on clicked () (load-data))))
```

The button wrapper must pass through the result of its compiled body. Put
all work that follows a possible wait in that body. Arbitrary ordinary
Python or untransformed Scheme frames between the handler and suspension
cannot resume. An unadapted pending wait in the driver raises an error.
An event handler must also avoid calling blocking I/O on the GUI thread.
Use an existing worker-backed future for blocking work. The cooperative
async constructor schedules its body with Qt, which cannot preempt a long
synchronous section.

Each invocation owns a Python context, a parameter snapshot, and at most
one subscription and timer. Readiness callbacks from producer threads post
to the application thread. A ticket invalidates already-queued events after
a timeout or destruction. Before the next advance the driver withdraws the
subscription, stops its timer, and starts a new Reactive batch. Closing a
handler abandons its waits and unwinds selected dynamic extents. A shared
external future remains available to other handlers. The driver treats
locally spawned jobs as owned by the originating handler.

## Offscreen integration check

Run in a clean virtual environment from the Ocotillo checkout, with this
repository at ../ocotillo-reactive. The test checks that greenlet is absent
from loaded modules. The companion compiler needs its normal dependencies.

```sh
uv venv --python 3.12 /tmp/qt-cps
uv pip install --python /tmp/qt-cps/bin/python -e . pyside6-essentials==6.12.1
reactive="$PWD/../ocotillo-reactive"
export PYTHONPATH="$PWD:$reactive/src:$reactive/qt/src:$reactive/qt/experiments"
export OCOTILLO_LIBRARY_PATH="$reactive/src/ocotillo_reactive/scheme:$reactive/qt/src/ocotillo_reactive_qt/scheme"
export OCOTILLO_BUILD_DIR="/tmp/qt-cps/build"
QT_QPA_PLATFORM=offscreen /tmp/qt-cps/bin/python "$reactive/qt/experiments/test_qt_cps.py" -v
```

Eight tests exercise GUI-thread delivery after a worker completes, nested
cooperative jobs, timeouts, stale delivery, widget destruction, separate
disposal of shared waiters, per-turn batching, parameter isolation and
exception unwinding into a Scheme guard.

Known gaps include flow callback integration inside selected frames, full
timed touch validation, synchronous zero-timeout fallback timing, general
exception handlers, continuations crossing tasks and canceled cleanup
that itself awaits. Live reload, embedded third-party hosts, and ordinary
unmodified applications have not been validated. A default switch and
dependency removal require wider compiler coverage and existing suite parity.
