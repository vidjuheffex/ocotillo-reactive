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
uv run ocotillo demos/run.scm embedded-mixer --dev
```

The demo runner accepts `--dev` immediately after the demo name and forwards
the remaining arguments. Each demo also runs directly, for example
`uv run ocotillo demos/cues.scm`. Direct launches give the app every argument.

| Color mixer | Lighting rehearsal | Shopping cart |
| --- | --- | --- |
| <img src="docs/mixer.png" alt="RGB sliders and a color swatch" width="240"> | <img src="docs/cues.png" alt="Curtain call lighting cue with playback controls" width="240"> | <img src="docs/cart.png" alt="Shopping cart with quantity and undo controls" width="240"> |
| Drag a slider for a live preview, or type a hex color and tab out. Undo restores all channels in one step. [Source](demos/mixer.scm) | Insert, rename, reorder, or delete a cue during rehearsal. Undo restores its timing and selection. [Source](demos/cues.scm) | Change the quantity, undo edits, then check out through two dialogs in a single Scheme flow. [Source](demos/cart.scm) |

<img src="docs/name.png" alt="Cart checkout asking for a name" width="220">
<img src="docs/charge.png" alt="Cart checkout confirming the amount" width="220">

## Embed a panel in a PySide6 app

From inside `demos/`, run `uv run ocotillo run.scm embedded-mixer` or
launch the host directly with `uv run python embedded_mixer.py`. Add `--dev`
gto either command to reload the Scheme panel and its imported libraries on
save. The host keeps its tabs, selected tab, and each mixer’s color. **New mixer** opens another tab
with its own RGB state. Close a tab with its × button and open another with
the host’s New shortcut. The status bar receives color changes from Scheme.

Create the host’s `QApplication` before importing `(reactive qt)`. The Python
host compiles the Scheme source once with `ocotillo.Session`, takes the
`mixer` procedure from the session, and calls it for each panel:

```python
document = make_document()
panel = make_panel(document, on_color_changed)
tabs.addTab(panel, "Mixer")
```

The Scheme procedure returns a native `QWidget`. The document owns the reactive RGB cells and undo history. The host owns the theme, shortcuts, and event loop.
Removing a tab leaves its widget alive, so the host calls `deleteLater()` to
destroy it; the panel releases its subscriptions on Qt’s `destroyed` signal.
Each mixer tab has its own Undo and Redo buttons. On a live rebuild the host passes the same document to the new panel, so both
Undo and Redo still work across the edit.

To give a document its own history, create one with `(make-history)` and
bind `current-history` with `parameterize` while creating its reactive
cells. Later edits to those cells use that history from any view. Buttons
can call `(undo history)` and `(redo history)` and follow the reactive
predicates `(history-can-undo? history)` and `(history-can-redo? history)`.
Applications that use `(undo)` and `(redo)` use the current history, which
defaults to a single application-wide history. [Python host](demos/embedded_mixer.py) ·
[Scheme panel](demos/embedded-mixer.scm)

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
editing, run `uv run ocotillo dev.scm dinner.scm`. Save a change to the label
after inviting a guest. The window rebuilds with the guest count and undo
history intact. New top-level state initializes on its first save. Open **λ**
for build diagnostics or **Restart with fresh state** to try a new initial
value. Changes to the state engine itself require a restart.

## Install in another project

Install the library from its checkout (adjust the path for your project):

```sh
uv add ../ocotillo-pyside6
```

This example requires an Ocotillo build with installed-library discovery.
While that feature is unreleased, install the local Ocotillo checkout in the
same project with `uv add ../ocotillo`.

Save the dinner-table example above as `your-app.scm` and run it normally:

```sh
uv run ocotillo your-app.scm
```

### Optional live reload

Your app chooses how to enable reload. To support an environment variable
and a `--dev` flag, put the UI example in `dinner.scm` and use this as
`your-app.scm`. Run it from the directory containing both files.

```scheme
(import (scheme base) (scheme process-context)
        (only ocotillo run)
        (only (reactive qt live) launch))

(let* ((args (cdr (command-line)))
       (dev-flag? (and (pair? args) (equal? (car args) "--dev")))
       (app-args (if dev-flag? (cdr args) args)))
  (if (or dev-flag? (equal? (get-environment-variable "DINNER_DEV") "1"))
      (exit (apply launch "dinner.scm" app-args))
      (run "dinner.scm" (list->vector app-args))))
```

```sh
DINNER_DEV=1 uv run ocotillo your-app.scm
uv run ocotillo your-app.scm --dev
```

Both commands watch the UI and its imported project libraries. The plain
`uv run ocotillo your-app.scm` command runs the same UI normally.

## Library modules

| Import | What it provides |
| --- | --- |
| `(reactive)` | Reactive state, lazy computed values, watches, batching, undo and redo. |
| `(reactive flow)` | Suspend a procedure for a callback and resume with its result. |
| `(reactive qt)` | Widget composition, reactive labels and controls, dialogs, and window presentation. |
| `(reactive qt live)` | Qt development launcher with source watching and state retention. |

The [library reference](docs/reference.md) explains dependency tracking,
flow threading, and the public forms.

## Project direction

The reactive core owns dependency tracking, batching, and undo. The Qt
target owns widget lifetimes and binding a reactive value to a native
property and signal. Demos choose interaction behavior. For example, the
mixer groups a drag into one undo step and validates hex input on commit.
The cue sheet uses the same binding for selection in a native table view.
Click a column header to sort the display by name or duration. Cycling back
to unsorted shows rehearsal order. Playback always follows rehearsal order. A cue keeps its identity when its row moves.

Write new behavior in Scheme first. The [Scheme live host](src/ocotillo_reactive/scheme/reactive/qt/live.sld)
owns the file watcher, event timers, development menu, animated indicator, and
window replacement. The [Scheme reload loop](src/ocotillo_reactive/scheme/reactive/qt/live/program.sld)
calls Ocotillo’s session API and the Python import machinery through Scheme
interop. It uses Ocotillo’s import metadata to reload dependencies in order.
The live launcher searches the package’s `dev-libs` directory first. Its
version of `(reactive)` reuses `(reactive core)` and supplies a
`define-reactive` that uses Ocotillo 0.3.2’s `declaration-module` query at macro expansion time, so
the host can retain a cell by its module and binding name across revisions.
The demo owns its editable cue list and playback rules. A reusable
table model would earn its place when another app needs shared behavior such
as tracking selection through a filter.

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
QT_QPA_PLATFORM=offscreen uv run ocotillo tests/test_mixer.scm
QT_QPA_PLATFORM=offscreen uv run ocotillo tests/test_cues.scm
uv run python tests/test_reload.py
uv run python tests/test_embedded_mixer.py
```

## License

[Apache License 2.0](LICENSE)
