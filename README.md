# Reactive for Ocotillo

Build native desktop interfaces in Scheme with PySide6. A label can read a
computed value, a button can assign ordinary-looking variables with `set!`,
and undo restores an entire button action. The Qt target handles widget
lifetimes and the event loop. The state and flow libraries also work on their own.

## Try a demo

From this checkout, with uv and Python 3.12–3.14:

```sh
uv run ocotillo demos/run.scm mixer
uv run ocotillo demos/run.scm cues --dev
uv run ocotillo demos/run.scm cart
```

The demo runner accepts `--dev` immediately after the demo name and forwards
the remaining arguments. Each demo also runs directly, for example
`uv run ocotillo demos/cues.scm`. Direct launches give the app every argument.

| Color mixer | Lighting rehearsal | Shopping cart |
| --- | --- | --- |
| <img src="docs/mixer.png" alt="RGB sliders and a color swatch" width="240"> | <img src="docs/cues.png" alt="Curtain call lighting cue with playback controls" width="240"> | <img src="docs/cart.png" alt="Shopping cart with quantity and undo controls" width="240"> |
| Drag the native sliders to mix a color. Apply a three-channel preset, then undo it in one step. [Source](src/ocotillo_reactive/demos/mixer.scm) | Play three lighting cues on Qt’s timer, pause the rehearsal, or advance manually. [Source](src/ocotillo_reactive/demos/cues.scm) | Change the quantity, undo edits, then check out through two dialogs in a single Scheme flow. [Source](src/ocotillo_reactive/demos/cart.scm) |

<img src="docs/name.png" alt="Cart checkout asking for a name" width="220">
<img src="docs/charge.png" alt="Cart checkout confirming the amount" width="220">

## Write an application

```scheme
(import (scheme base) (reactive) (reactive qt))

(define-reactive guests 0)
(define-computed places (+ guests 1))

(define-ui
  (window "Dinner table"
    (label (string-append "Places to set: " (number->string places)))
    (button "Invite a guest" (set! guests (+ guests 1)))
    (enabled-when can-undo? (button "Undo" (undo)))))
```

In this checkout, save this as `dinner.scm` and run `uv run ocotillo dinner.scm`. For live
editing, run `uv run reactive-qt --dev dinner.scm`. Save a change to the label
after inviting a guest. The window rebuilds with the guest count and undo
history intact. New top-level state initializes on its first save. Open **λ**
for build diagnostics or **Restart with fresh state** to try a new initial
value. Changes to the state engine itself require a restart.

## Install in another project

This repository builds a Python wheel named `ocotillo-reactive`. It contains
the R7RS library sources, the three demos, the PySide6 development
host, and Qt stylesheets. Installing it also installs Ocotillo and PySide6
Essentials. From another uv project:

```sh
uv add /path/to/ocotillo-reactive
uv run reactive-qt path/to/app.scm
```

To use the Ocotillo command directly in another project, add the installed
Scheme source directory to its library search path:

```sh
uv run ocotillo --library-path "$(uv run python -c 'from ocotillo_reactive import LIBRARY_DIR; print(LIBRARY_DIR)')" path/to/app.scm
```

The optional `reactive-qt` launcher supplies that path and forwards arguments
after the filename. With a checkout, `uv build` produces the wheel and source
distribution. Akku packaging is outside the current distribution.

## Library modules

| Import | What it provides |
| --- | --- |
| `(reactive)` | Reactive state, lazy computed values, watches, batching, undo and redo. |
| `(reactive flow)` | Suspend a procedure for a callback and resume with its result. |
| `(reactive qt)` | Widget composition, reactive labels and controls, dialogs, and window presentation. |
| `(reactive qt live)` | Qt development launcher with source watching and state retention. |

The [library reference](docs/reference.md) explains dependency tracking,
flow threading, and the public forms.

## Appearance

The target creates Qt Widgets. Their default colors, spacing and typography
live in [widgets.qss](src/ocotillo_reactive/styles/widgets.qss). For example,
`(style 'primary (button ...))` sets the property matched by
`QPushButton[look=primary]`. The development control and menu have a separate
[development.qss](src/ocotillo_reactive/styles/development.qss).
Relaunch after editing a stylesheet.

## Tests

```sh
uv run ocotillo tests/test_reactive.scm
uv run ocotillo tests/test_flow.scm
QT_QPA_PLATFORM=offscreen uv run ocotillo tests/test_qt.scm
QT_QPA_PLATFORM=offscreen uv run ocotillo tests/test_cart.scm
uv run python tests/test_reload.py
```

## License

[Apache License 2.0](LICENSE)
