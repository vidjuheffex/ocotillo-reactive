# Background work

`(reactive qt)` provides both `async` and `await`. Use them in a signal handler,
an [on-mount handler](controls.md#initialize-a-widget) or a procedure either calls.

```scheme
(import (scheme base) (only (srfi 18) thread-sleep!)
        (reactive) (reactive qt))

(define-reactive status "Ready")

(define (fetch)
  (thread-sleep! 1)
  "Loaded")

(define (refresh!)
  (set! status "Loading…")
  (let ((pending (async (fetch))))
    (set! status (await pending))))

(application
  (column
    (label status)
    (button "Refresh" (on clicked () (refresh!)))))
```

For synchronous execution, replace the `let` in `refresh!` with
`(set! status (fetch))`. The imports, signal and reactive bindings stay the same.

`async` runs its body on an Ocotillo worker. Pass plain data into the worker.
Read reactive inputs before starting it and update widgets or reactive state
after `await`. If a future is ready, `await` returns immediately. Otherwise
the current batch flushes and Qt can process more events. Once the future
is ready, the handler continues on the Qt thread in a fresh batch. A
surrounding `guard` can handle the original worker exception.

Qt schedules resumptions with its own event loop. You do not need to
install a scheduler or start asyncio. Keep the pending `await` in a Scheme
module that imports futures or Reactive Qt. Synchronous Python callbacks
cannot suspend their caller. Return a future from Python and await it in
the signal body.

Destroying the signal owner or disposing its live view drops pending delivery.
The underlying work can still finish and have external side effects. Other
clicks can start new work while a handler is waiting. Disable the button
while busy if the application allows only one request at a time.

Outside a Reactive Qt handler, waiting for a future uses Ocotillo's
ordinary blocking `await`. In particular, a wait at application startup can
delay the first window. Use the `await` provided by `(reactive qt)` for Qt
handlers. Importing another `await` over that binding can bypass Qt delivery.

For [flows](reference.md#flows) that wait for a callback or dialog, keep
using `(reactive flow)`. A flow runs on its own thread. Put the future wait
in the signal handler so Qt can keep processing events.
