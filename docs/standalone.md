# Standalone Scheme libraries

The [Scheme archive](https://github.com/vidjuheffex/ocotillo-reactive/releases/latest/download/ocotillo-reactive-scheme.tar.gz)
contains the same state and flow libraries as the core wheel, along with their
license. Extract it and add the directory containing `reactive.sld` to your
implementation’s library search path. Keep the `reactive/` directory beside it.

## Requirements

- `(reactive)` imports `(scheme base)` and `(srfi 211 identifier-syntax)`.
- `(reactive flow)` also uses `(srfi 139)` and `make-coroutine-generator` from `(srfi 158)`.
- The optional `(reactive resource)` library uses `(ocotillo futures)` on
  desktop and JavaScript. The state and flow libraries do not depend on it.
- The optional `(reactive dom)` library requires Ocotillo's JavaScript target
  and `(ocotillo javascript)`. Other targets can leave it unimported.

Ocotillo and Chibi-Scheme 0.12 run the four state and flow source files unchanged.
On Chibi you can use both libraries without installing Python or Qt.
Other R7RS implementations need the SRFIs listed above and may use different
library filenames.

## Try it

Save this as `example.scm` beside `reactive.sld`. From that directory, run
`chibi-scheme -I . example.scm` or `ocotillo --library-path . example.scm`.

```scheme
(import (scheme base) (scheme write) (reactive))

(define-reactive quantity 3)
(define-computed total (* 10 quantity))
(define stop! (watch total (lambda (value) (display value) (newline))))

(undoable (set! quantity 5))
(undo)
(stop!)
```

The watcher prints 30 immediately, 50 after the assignment and 30 after undo.

## Suspending a flow

An unhandled error before the first wait reaches the caller that started the
flow. After a wait, it reaches the caller that resumed it. Both implementations
preserve the original raised object.

Handle `raise-continuable` inside the flow if you need the handler's return
value. Ocotillo can also resume from a handler in the caller. On Chibi,
an exception that escapes the flow ends it and is raised again in the caller.

If you wrap an `await` in `dynamic-wind`, the timing of the hooks depends on
how the Scheme implementation suspends the flow.

| One wait inside `dynamic-wind` | Ocotillo | Chibi-Scheme 0.12 |
|---|---|---|
| Enter the body | `before` | `before` |
| Suspend at `await` | — | `after` |
| Resume | — | `before` |
| Finish or `leave` | `after` | `after` |

Ocotillo pauses the flow's thread. Chibi exits and re-enters the body using
continuations. If a resource must stay open across a wait, keep its lifetime
separate from these hooks.

See [State and flows](https://vidjuheffex.github.io/ocotillo-reactive/reference/)
for batching, undo history and callback-based flows.
