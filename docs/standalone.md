# Standalone Scheme libraries

The [Scheme archive](https://github.com/vidjuheffex/ocotillo-reactive/releases/latest/download/ocotillo-reactive-scheme.tar.gz)
contains the same state and flow libraries as the core wheel, along with their
license. Extract it and add the directory containing `reactive.sld` to your
implementation’s library search path. Keep the `reactive/` directory beside it.

## Requirements

- `(reactive)` imports `(scheme base)` and `(srfi 211 identifier-syntax)`.
- `(reactive flow)` also uses `(srfi 139)` and `make-coroutine-generator` from `(srfi 158)`.

These four source files contain no Python or Qt imports. The automated tests
run on Ocotillo. Other Scheme implementations may need different library
filenames or SRFI imports. R7RS-small alone does not provide all the required
macro facilities.

## Try it

Save this as `example.scm` beside `reactive.sld`. With Ocotillo installed, run
`ocotillo --library-path . example.scm` from that directory.

```scheme
(import (scheme base) (scheme write) (reactive))

(define-reactive quantity 3)
(define-computed total (* 10 quantity))
(define stop! (watch total (lambda (value) (display value) (newline))))

(set! quantity 5)
(undo)
(stop!)
```

The watcher prints 30 immediately, 50 after the assignment and 30 after undo.

See [State and flows](https://vidjuheffex.github.io/ocotillo-reactive/reference/)
for batching, undo history and callback-based flows.
