# Getting started

Use Python 3.12, 3.13, 3.14 or 3.15 with uv. Both packages install Ocotillo and
register their Scheme libraries automatically.

## Choose a package

For state, computed values, undo and flows without Qt, install the core.

```sh
uv add ocotillo-reactive
```

For native Qt widgets, install the Qt package. It installs the matching core
and PySide6 Essentials. Qt handles [background work](async.md) on its own event loop.

```sh
uv add ocotillo-reactive-qt
```

To use the Scheme files directly, see [Standalone Scheme](standalone.md).

### Upgrade a Qt project from 0.1.0

Replace the old dependency so its version constraint doesn't prevent the
upgrade. Your Scheme imports and widget code stay the same.

```sh
uv remove ocotillo-reactive
uv add ocotillo-reactive-qt
```

## Try the core

Save this as `total.scm` and run `uv run ocotillo total.scm`. It works with
either package.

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

See [State and flows](reference.md) for more on dependencies, batching and undo.

## Run the demos

To run the examples from a checkout, use the following commands.

```sh
git clone https://github.com/vidjuheffex/ocotillo-reactive.git
cd ocotillo-reactive
uv sync --locked
uv run ocotillo demos/run.scm dinner
```

The checkout installs the Qt package for development. To use both local
packages in a separate project, add both paths together.

```sh
uv add ../ocotillo-reactive ../ocotillo-reactive/qt
```

## Write your first Qt application

With `ocotillo-reactive-qt` installed, save this as `dinner.scm` and run
`uv run ocotillo dinner.scm`.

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

Invite two guests and click Undo. The label follows `places` and the button
follows `can-undo?`. The handler batches notifications. `undoable` records the change.

## Widget properties and signals

Use `properties` to set Qt properties on any widget or layout. Each value
follows its own reactive inputs. Give a group a name to reuse it.

```scheme
(define primary
  (properties
    (class "primary")
    (minimumHeight 32)))

(button "Invite a guest"
  (properties primary (enabled (< guests 8)))
  (on clicked () (undoable (set! guests (+ guests 1)))))
```

The button has a minimum height of 32 and disables itself at eight
guests. Its `primary` class only changes its appearance when a
[stylesheet](controls.md#application-and-stylesheets) targets that class. The [cart](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/cart.scm) uses `(properties primary requires-items)`
to combine two groups. Use `widget` with a native Qt constructor to
configure other controls the same way. See [properties and signals](controls.md#widget-properties-and-signals).

## Bind controls to state

A slider, spin box and progress bar can share one value. Dragging updates
the other controls immediately. Undo restores the value from the beginning
of the drag.

```scheme
(import (scheme base) (reactive) (reactive qt))

(define-reactive volume 40)
(define range (properties (maximum 100)))

(application
  (window "Volume"
    (row
      (slider volume (properties range))
      (spin-box volume (properties range)))
    (progress-bar volume)
    (button "Undo" (properties (enabled can-undo?))
      (on clicked () (undo)))))
```

Override a control's binding without repeating the state argument.
The [mixer's hex editor](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/mixer.scm) uses `editingFinished` so you can
type a partial color before committing it.

```scheme
(define-reactive name "")
(text-field name (bind text editingFinished))

;; Keep live updates and undo individual changes.
(slider volume (bind value valueChanged (group #f)))

;; Store the selected ID even if the labels or their order change.
(define-reactive project 42)
(combo-box '(("Desert" . 42) ("Forest" . 85)) project)
```

## Choose a Qt widget

The [widget catalog](widgets.md) lists constructor signatures, native
Qt types and default bindings. A calendar and a date editor can share one
reactive QDate. Either control updates both, including when you undo a change.

```scheme
(import (scheme base) (reactive) (reactive qt)
        (only PySide6.QtCore QDate))

(define-reactive day (QDate 2026 12 16))

(application
  (window "Pick a date"
    (calendar day (properties (gridVisible #t)))
    (date-edit day)
    (button "Undo" (properties (enabled can-undo?))
      (on clicked () (undo)))))
```

For application-specific controls, use
[`define-widget`](controls.md#define-a-binding) to declare a native
constructor, property defaults and signal bindings.
