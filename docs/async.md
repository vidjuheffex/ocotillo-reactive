# Background work

`(reactive qt)` provides both `async` and `await`. Use them in an ordinary
signal handler or in a procedure it calls.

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

Destroying the signal owner or disposing its live view drops pending delivery.
The underlying work can still finish and have external side effects. Other
clicks can start new work while a handler is waiting. Disable the button
while busy if the application allows only one request at a time.

Outside a Reactive Qt signal handler, waiting for a future uses Ocotillo's
ordinary blocking `await`. In particular, a wait at application startup can
delay the first window. Use the `await` provided by `(reactive qt)` for Qt
handlers. Importing another `await` over that binding can bypass Qt delivery.

## Existing flow programs

`(reactive qt async)` still supports explicit flows. Construct a runner with
`(make-background-runner owner)` on the Qt application thread. In a flow
started or resumed on that thread, `(await-background runner work)` accepts
a thunk or a future. Each runner accepts one outstanding job. Readiness
notifications queue delivery on the Qt thread. A flow can reuse the runner
after success or failure.

`(background-close! runner)` drops pending delivery and can be called
repeatedly. Owner destruction and disposal of the construction scope also
close the runner. Overlapping jobs and use after close raise inside the
flow. See [flow error handling](reference.md#threads-and-errors).
