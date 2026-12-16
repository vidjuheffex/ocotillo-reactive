# State and flows

Use `(reactive)` for state and `(reactive flow)` for operations that wait for a callback.
The [shopping cart](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/cart.scm) uses both.

```scheme
(import (scheme base) (reactive))

(define-reactive count 0)
(define-reactive price 12.50)
(define-computed total (* count price))
```

## How it works

Read `count` like any other number and change it with `(set! count 3)`.
The next read of `total` returns 37.5. To observe the change, register a
watcher. It receives the current value immediately and then each distinct
value until you call the procedure returned by `watch`.

```scheme
(import (scheme write))

(define stop! (watch total (lambda (value) (display value) (newline))))
(batch
  (set! count 3)
  (set! price 10))
(stop!)
```

Starting with the definitions above, the watcher prints 0.0 and then 30.
The batch defers notifications until both assignments finish. Within the
batch, reading `total` still gives the latest value.

### Dependency tracking

`define-reactive` uses `identifier-syntax` to translate reads and assignments
into operations on a cell. The expansion has this shape.

```scheme
(define-syntax count
  (identifier-syntax
    (_ (cell-ref cell))
    ((set! _ value) (cell-set! cell value))))
```

Computed values track the cells they read on their most recent evaluation,
including reads inside procedure calls. For example, `(if show? total 0)`
stops tracking `total` when `show?` becomes false. Changing an ordinary
Scheme variable never triggers a refresh.

Assigning a different value marks dependent computations stale. They run
again on the next read. If a computation raises an error, the next read
retries it. Watchers run in registration order and skip values that are
`equal?` to the previous value.

Define reactive names before using them. Libraries can export these bindings.
An importer can assign a reactive variable because the exported syntax
expands into a cell update. Assigning a computed name is a syntax error.

## Undo

Each click below reverses one step and updates every dependent control.

```scheme
(define quiet (properties (class "quiet")))
(button "Undo" (properties quiet (enabled can-undo?))
  (on clicked () (undo)))
```

A button handler, a batch or a section of a flow between waits creates one
step per history. A single assignment outside a batch also creates a step.
Changes made by watchers belong to that update. Sliders group successive
changes during a drag. See [binding options](controls.md#override-a-constructor-binding).

- A step that ends where it started leaves no entry. Each history keeps the last 100 steps.
- A new change after undo clears the redo stack. That includes a watcher writing a different value during undo.
- Undo restores Scheme values. It cannot reverse an external action such as a payment. The cart calls `(forget-history)` after checkout.
- To isolate edits by document, [give each document its own history](embedding.md).

## Flows

The [shopping cart](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/cart.scm)
asks for a name, then asks the user to confirm a charge. Cancelling either
dialog leaves the cart intact.

```scheme
(define-flow (checkout)
  (let ((name (or (ask "Your name?") (leave))))
    (unless (confirm (string-append "Charge " name " " (money total) "?"))
      (leave))
    (set! count 0)
    (forget-history)
    (notify (string-append "Thanks, " name "!"))))
```

Calling `checkout` runs the flow up to the first question and returns control
to Qt. Closing the dialog resumes the flow where it paused. A helper called
by a flow can also wait. The `leave` form exits its enclosing flow and is
a syntax error outside a flow.

Use `await` to wait for another callback. This example imports `QTimer`
from `PySide6.QtCore` and passes a procedure to the timer that resumes
the flow after one second.

```scheme
(import (only PySide6.QtCore QTimer))
(define (wait milliseconds)
  (await (lambda (resume)
           (QTimer.singleShot milliseconds (lambda () (resume #t))))))

(define-flow (count-down)
  (do ((n 3 (- n 1)))
      ((= n 0))
    (set! count n)
    (wait 1000))
  (set! count 0))
```

### Threads and errors

On Ocotillo, the flow and its caller take turns. Create and access widgets on the Qt
thread inside the setup procedure passed to `await`. The flow body runs on
its own thread. Reading a computed value there also evaluates its expression
there, so keep widgets out of that expression.

Reactive assignments reach widget watchers on the Qt thread when the flow
waits or finishes. An unanswered wait can keep the flow thread alive.
Unhandled errors propagate to the call that started or resumed the flow.
Qt reports errors from signal handlers and keeps the event loop running.

For other Scheme implementations, see [how suspension affects `dynamic-wind`](standalone.md#suspending-a-flow).

For independent I/O or computation, see [Background work](async.md).

## The forms

`(reactive)` is in `src/ocotillo_reactive/scheme/reactive.sld`. It doesn't use Qt.

| Form | Behavior |
| --- | --- |
| `(define-reactive name value)` | Create a cell with an initial value. Use `set!` to update it. |
| `(define-computed name expression)` | Cache an expression and recompute it on demand after a dependency changes. |
| `(watch expression procedure)` | Calls the procedure with the expression's value now, and again each time the value has changed after an assignment. Returns a procedure that stops the watcher. |
| `(batch body ...)` | Defer watcher notifications until the end of the batch. Reads still see the latest values. |
| `(undo [history])` | Restore the values from before the last step, if available. |
| `(redo [history])` | Reapply the most recently undone step, if available. |
| `can-undo?`, `can-redo?` | Whether `(undo)` and `(redo)` have a step. Read and followed as computed variables are. |
| `(forget-history [history])` | Clear undo and redo while preserving current values. |
| `(make-history)`, `(current-history)` | Create a history or read the parameter that selects the history for newly created cells. |
| `(history-can-undo? history)`, `(history-can-redo? history)` | Read reactive flags for a specific history. |
| `(call-with-undo-group token thunk)` | Merge adjacent changes made under the same group token. |
| `((on-dispose) stop!)` | Register cleanup in the current disposal scope. Watches register automatically. |

`define-reactive` and `define-computed` also work in a body, where the
variables are local to it.

`(reactive flow)` is in `src/ocotillo_reactive/scheme/reactive/flow.sld`. It doesn't use Qt either.

| Form | Behavior |
| --- | --- |
| `(define-flow (name formal ...) body ...)` | Defines a procedure that starts the body as a flow. A call returns when the flow first waits, or when it ends without waiting. |
| `(await ask)` | Calls `(ask resume)` in the thread of whoever started or resumed the flow, and waits. It returns the value that `resume` is called with, there and then or later. An error in `ask` is raised from `await`. |
| `(leave)` | Ends the flow whose body it's written in. Outside a flow's body it's a syntax error. |
