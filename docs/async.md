# Background work

`(reactive qt async)` provides three procedures for running work outside the Qt event loop.

| Procedure | Contract |
| --- | --- |
| `(make-background-runner owner)` | Construct on the Qt application thread with a living QObject owner. Creates its Qt timer immediately and registers cleanup with the current `on-dispose` scope. |
| `(background-close! runner)` | Idempotently close the runner and drop pending delivery. Call on the Qt thread. Owner destruction and construction-scope disposal also close it. |
| `(await-background runner thunk)` | Flow-only. Start/resume the flow on the Qt thread. Run `thunk` in an independent Ocotillo `(ocotillo futures)` worker and return its single result (including `#f`). Worker exceptions are raised inside the awaiting flow, where `guard` can handle them. |

Only one job may be outstanding per runner. Overlap, use after close, and
worker-start failures raise inside the flow. The runner can be reused after
success or failure, including immediately awaiting again in the same flow.
Completion is polled by a GUI-owned timer, keeping the event loop responsive.
Flow delivery and its reactive watchers happen exactly once on the Qt thread.
An unhandled error after delivery follows the [flow error rules](reference.md#threads-and-errors).
There is no error logging policy in the runner.

Snapshot reactive inputs **before** handing a thunk to the worker. The worker
must not read or write reactive state or touch widgets, including via captured
procedures. It may do independent I/O or computation on plain data. Closing a runner drops delivery to the suspended flow. The worker can still finish and have external side effects. Return exactly one value. Use a list or vector for several.

```scheme
(import (reactive qt async) (reactive qt table))
;; Construct while building the view, not in the flow's coroutine thread.
(define runner (make-background-runner panel))
(define-flow (refresh)
  (let ((request query))                 ; snapshot reactive input
    (guard (problem (else (set! status "Could not load")))
      (set! rows (await-background runner (lambda () (fetch-rows request)))))))

(define sheet
  (table-view (lambda () rows) car
    (list (table-column "Name" cadr)
          (table-column "Size" (lambda (row) (format-size (caddr row))) caddr))))
```
