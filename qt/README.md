<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/vidjuheffex/ocotillo-reactive/main/docs/assets/logo-dark.png">
    <img alt="Ocotillo" width="160" src="https://raw.githubusercontent.com/vidjuheffex/ocotillo-reactive/main/docs/assets/logo.png">
  </picture>
</p>

# Ocotillo Reactive Qt

Build native Qt applications in [Ocotillo Scheme](https://github.com/vidjuheffex/ocotillo).
Bind widgets to Scheme variables, derive values and undo edits.

[Documentation](https://vidjuheffex.github.io/ocotillo-reactive/) ·
[Examples](https://github.com/vidjuheffex/ocotillo-reactive/tree/main/demos) ·
[Apache 2.0](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/LICENSE)

## Try it

With Python 3.12–3.15, run `uv add ocotillo-reactive-qt` in your project.
This installs [the reactive core](https://pypi.org/project/ocotillo-reactive/),
Ocotillo Scheme and PySide6 Essentials for
[background work](https://vidjuheffex.github.io/ocotillo-reactive/async/).

For a Qt application using 0.1.0, replace the old `ocotillo-reactive` dependency
with `ocotillo-reactive-qt`. Keep the same Scheme imports.

Save this as `dinner.scm` and run `uv run ocotillo dinner.scm`.
Each click updates the number of places and enables Undo.

```scheme
(import (scheme base) (reactive) (reactive qt))

(define-reactive guests 0)
(define-computed places (+ guests 1))

(application
  (window "Dinner table"
    (label (string-append "Places to set: " (number->string places)))
    (button "Invite a guest"
      (on clicked () (undoable (set! guests (+ guests 1)))))
    (button "Undo" (properties (enabled can-undo?))
      (on clicked () (undo)))))
```

## Launch from Python

Define a Scheme procedure named `panel` that takes the host's objects and
returns a widget. Launch it from the host's GUI thread.

```python
from ocotillo_reactive_qt import launch
launch("panel.scm", document)
```

Add `live=True` to reload on save. The launcher reuses the host's
`QApplication` or starts one for you. See
[Embedding in Python](https://vidjuheffex.github.io/ocotillo-reactive/embedding/)
for a complete example.

## Share a value between controls

Pick a date in either control and the other updates immediately.

```scheme
(import (scheme base) (reactive) (reactive qt) (only PySide6.QtCore QDate))

(define-reactive day (QDate 2026 12 16))

(application
  (window "Appointment"
    (calendar day (properties (gridVisible #t)))
    (date-edit day)))
```

See [Getting started](https://vidjuheffex.github.io/ocotillo-reactive/getting-started/)
for installation and [the widget catalog](https://vidjuheffex.github.io/ocotillo-reactive/widgets/)
for the available controls.
