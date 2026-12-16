<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/vidjuheffex/ocotillo-reactive/main/docs/assets/logo-dark.png">
    <img alt="Ocotillo" width="160" src="https://raw.githubusercontent.com/vidjuheffex/ocotillo-reactive/main/docs/assets/logo.png">
  </picture>
</p>

# Ocotillo Reactive

Reactive variables, computed values, undo and flows for
[Ocotillo Scheme](https://github.com/vidjuheffex/ocotillo).
Add native Qt widgets when you need a desktop interface.

[Documentation](https://vidjuheffex.github.io/ocotillo-reactive/) ·
[Examples](https://github.com/vidjuheffex/ocotillo-reactive/tree/main/demos) ·
[Apache 2.0](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/LICENSE)

## Choose a package

With Python 3.12–3.14, run one of these commands in your project.

| To use | Install |
| --- | --- |
| State and flows without Qt | `uv add ocotillo-reactive` |
| State, flows and native Qt widgets | `uv add ocotillo-reactive-qt` |

**Upgrading a Qt project from 0.1.0?** Replace `ocotillo-reactive` with
`ocotillo-reactive-qt` in your dependencies. Your Scheme imports stay the same.

For other Scheme implementations, see the
[standalone source archive and requirements](https://vidjuheffex.github.io/ocotillo-reactive/standalone/).

## Watch a computed value

Save this as `total.scm` and run `uv run ocotillo total.scm`.
The watcher prints 30, 50 and 30 again after undo.

```scheme
(import (scheme base) (scheme write) (reactive))

(define-reactive quantity 3)
(define-computed total (* 10 quantity))
(define stop! (watch total (lambda (value) (display value) (newline))))

(set! quantity 5)
(undo)
(stop!)
```

## Build a Qt interface

With `ocotillo-reactive-qt` installed, save this as `dinner.scm` and run
`uv run ocotillo dinner.scm`. Each click updates the number of places and enables Undo.

```scheme
(import (scheme base) (reactive) (reactive qt))

(define-reactive guests 0)
(define-computed places (+ guests 1))

(application
  (window "Dinner table"
    (label (string-append "Places to set: " (number->string places)))
    (button "Invite a guest"
      (on clicked () (set! guests (+ guests 1))))
    (button "Undo" (properties (enabled can-undo?))
      (on clicked () (undo)))))
```

See [Getting started](https://vidjuheffex.github.io/ocotillo-reactive/getting-started/)
for installation and [the widget catalog](https://vidjuheffex.github.io/ocotillo-reactive/widgets/)
for the available controls.
