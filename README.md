<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/vidjuheffex/ocotillo-reactive/main/docs/assets/logo-dark.png">
    <img alt="Ocotillo" width="160" src="https://raw.githubusercontent.com/vidjuheffex/ocotillo-reactive/main/docs/assets/logo.png">
  </picture>
  REACTIVE
</h1>

Build native Qt applications in [Ocotillo Scheme](https://github.com/vidjuheffex/ocotillo).
Bind widgets to Scheme variables, derive values and undo edits.

[Documentation](https://vidjuheffex.github.io/ocotillo-reactive/) ·
[Examples](https://github.com/vidjuheffex/ocotillo-reactive/tree/main/demos) ·
[Apache 2.0](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/LICENSE)

## Try it

With Python 3.12–3.14, run `uv add ocotillo-reactive` in your project.
Save this as `dinner.scm` and run `uv run ocotillo dinner.scm`.
Each click updates the number of places and enables Undo.

```scheme
(import (scheme base) (reactive) (reactive qt))

(define-reactive guests 0)
(define-computed places (+ guests 1))

(define-ui
  (window "Dinner table"
    (label (string-append "Places to set: " (number->string places)))
    (button "Invite a guest"
      (on clicked () (set! guests (+ guests 1))))
    (button "Undo" (properties (enabled can-undo?))
      (on clicked () (undo)))))
```

## Share a value between controls

Pick a date in either control and the other updates immediately.

```scheme
(import (scheme base) (reactive) (reactive qt) (only PySide6.QtCore QDate))

(define-reactive day (QDate 2026 12 16))

(define-ui
  (window "Appointment"
    (calendar day (properties (gridVisible #t)))
    (date-edit day)))
```

See [Getting started](https://vidjuheffex.github.io/ocotillo-reactive/getting-started/)
for installation and [the widget catalog](https://vidjuheffex.github.io/ocotillo-reactive/widgets/)
for the available controls.
