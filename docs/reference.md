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

Ordinary assignments and `batch` leave history alone. Wrap the action you
want to reverse in `undoable`. A watcher of both coordinates sees both
changes as they happen. Add `batch` to publish only the final position.

```scheme
(define-reactive x 0)
(define-reactive y 0)

(undoable (set! x 1) (set! y 2))          ; two notifications, one step
(undoable (batch (set! x 3) (set! y 4)))  ; one notification, one step
(undo)                                    ; back to (1, 2)
```

Nested `undoable` forms share the outer step. Separate actions within a
batch create separate steps. Each affected history gets its own step.
Watcher writes count when the watcher runs inside the action. An enclosing
batch can defer watchers until after the action closes. Wrap each synchronous
part of a flow separately. If an action raises, its changes remain undoable.
Use `call-with-edit` for rollback on failure.

Qt two-way bindings record edits and group slider drags automatically.
See [binding options](controls.md#override-a-constructor-binding).

- A step that ends where it started leaves no entry. By default each history keeps the last 100 steps.
- A new recorded step clears redo. Unrecorded writes leave both stacks intact, so undo or redo can overwrite a later unrecorded write to the same cell.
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

## Cancellable document edits

Create a history per document and select it when defining the document's
cells. Keep the history alive when replacing views. Use immutable values
for undoable data. History records assignments, so in-place mutations of
an object and external I/O are outside rollback.

```scheme
(define document (make-history (history-limit 200)))
(parameterize ((current-history document))
  (define-reactive x 0)
  (define-reactive y 0)
  (define drag (begin-edit! document "Move"))
  (update-edit! drag (lambda () (set! x 10) (set! y 4)))
  (update-edit! drag (lambda () (set! x 20) (set! y 8)))
  (commit-edit! drag)
  (undo document)
  (redo document)
  (call-with-edit document (lambda () (set! x 0) (set! y 0)) "Reset"))
```

Each update batches its writes and publishes a live preview. An outer
batch still defers watchers. All writes to this history until the edit
ends belong to it, including watcher writes. Keep unrelated state in another history. Edits nest in stack order. Committing a child folds
its changes into its parent. Cancelling a child restores the child's starting
values. An exception during an update cancels that edit and propagates.

Only an outer commit with a net change adds a step and clears redo.
Cancellation restores all recorded values before notifying observers.
Undo or redo during a gesture cancels the entire open edit first and
consumes that command. Forgetting history keeps current values and closes
all edits. Check `edit-active?` before handling a late pointer release.

Use `batch` for consistent notifications and `call-with-undo-group` for
merging successive committed writes. Use edits when a preview can be
abandoned without losing the existing redo branch.

## The forms

`(reactive)` is in `src/ocotillo_reactive/scheme/reactive.sld`. It doesn't use Qt.

| Form | Behavior |
| --- | --- |
| `(define-reactive name value)` | Create a cell with an initial value. Use `set!` to update it. |
| `(define-computed name expression)` | Cache an expression and recompute it on demand after a dependency changes. |
| `(watch expression procedure)` | Calls the procedure with the expression's value now, and again each time the value has changed after an assignment. Returns a procedure that stops the watcher. |
| `(batch body ...)` | Defer watcher notifications until the end of the batch. Reads still see the latest values. |
| `(undoable body ...)` | Record changes as one step per history. Watcher timing stays unchanged. |
| `(undo [history])` | Restore the values from before the last step, if available. |
| `(redo [history])` | Reapply the most recently undone step, if available. |
| `can-undo?`, `can-redo?` | Whether `(undo)` and `(redo)` have a step. Read and followed as computed variables are. |
| `(forget-history [history])` | Clear undo and redo while preserving current values. |
| `(make-history [(history-limit n)])`, `(current-history)` | Create a history or read the parameter that selects the history for newly created cells. |
| `(history-can-undo? history)`, `(history-can-redo? history)` | Read reactive flags for a specific history. |
| `(begin-edit! history [label])` | Start an edit with an optional string label. The positive history limit defaults to 100. |
| `(update-edit! edit thunk)` | Run a synchronous preview and return its result. |
| `(commit-edit! edit)`, `(cancel-edit! edit)`, `(edit-active? edit)` | Finish, restore or inspect an edit. |
| `(call-with-edit history thunk [label])` | Run one command and commit on success. |
| `(history-undo-count history)`, `(history-redo-count history)` | Observe committed stack sizes. |
| `(history-undo-label history)`, `(history-redo-label history)` | Observe the next command label or `#f` when absent. |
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
