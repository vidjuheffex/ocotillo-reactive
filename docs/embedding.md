# Launch a Scheme panel from Python

Install `ocotillo-reactive-qt` in the Python environment that runs the host.
It requires Ocotillo 0.15.13 or later.
Call `launch` on the GUI thread. If the host supplies an object called
`resolve`, the entire development launcher can be two lines.

```python
from ocotillo_reactive_qt import launch
launch("panel.scm", resolve, live=True)
```

When Reactive Qt owns the application and runs its event loop, Ctrl+C
requests a normal Qt quit. A busy callback must return before Qt can
process the request. Existing applications, custom SIGINT handlers and
event loops with their own signal wakeup descriptor retain control.

For production, omit `live=True`. The panel loads once, without a file
watcher or development tools.

```python
from ocotillo_reactive_qt import launch
launch("panel.scm", resolve)
```

## Write a panel

The file defines a procedure named `panel` that returns a native Qt widget.
Each positional argument after the path becomes a parameter of `panel`, in
order. The procedure receives the original Python objects in the same
interpreter. Use `dot-syntax` to call their methods.

```scheme
(import (scheme base) (reactive qt) (only (ocotillo python) dot-syntax))

(define (panel resolve)
  (window "My Fusion Panel"
    (button "Add Note"
      (on clicked ()
        (let* ((comp (.GetCurrentComp (.Fusion resolve)))
               (note (.AddTool comp "Note" -32768 -32768)))
          (.SetInput note "Comments" "Hello World"))))))
```

This example assumes an open Fusion composition. The launcher handles
presentation, so leave `(application ...)` out of a panel file. Standalone
Scheme programs can continue to use `(application ...)` and the
[Scheme live launcher](live.md).

## Try it in ordinary Python

Save this as `counter.scm`. The Python callback can be any callable that
accepts the new count.

```scheme
(import (scheme base) (reactive) (reactive qt))

(define-reactive count 0)

(define (panel report)
  (window "Counter"
    (label (number->string count))
    (button "Add one"
      (on clicked ()
        (set! count (+ count 1))
        (report count)))))
```

Save the following as `counter.py` beside it and run `python counter.py`.

```python
from pathlib import Path
from ocotillo_reactive_qt import launch

launch(Path(__file__).with_name("counter.scm"), print, live=True)
```

Click **Add one**, change the button text and save. The window keeps its
count and each new panel receives the same `print` function. Top-level
`define-reactive` bindings survive edits. Put state that should start over
in the factory. The launcher also watches imported libraries and Scheme
`include` files. Editing a stylesheet read by `qss` updates the widgets
in place.

If a build fails, the last working panel stays visible. Open **λ** to see
the error. **Restart panel** runs the panel file with fresh top-level
state and the same Python objects. It leaves the host process and unchanged
imported libraries running. Only [standalone apps](live.md#restart-a-panel-or-process)
offer **Restart process**.

## Paths and lifetime

Relative paths start in the host's working directory. Pass a `Path` as above
when the host starts elsewhere. Ocotillo discovers Scheme libraries from the
source location, project settings and installed packages. `qss` paths are
relative to the Scheme file that uses them.

- Each call to `launch` creates an independent Ocotillo session. Two panels
  can import different implementations of the same Scheme library. They
  have separate undo histories and can share Python objects passed as arguments.
- With an existing PySide6 `QApplication`, `launch` shows the window and
  returns it immediately. The host runs the event loop. You can ignore the
  return value or keep it to resize or close the window.
- Without a `QApplication`, `launch` creates one, runs the event loop and
  returns its exit status when the loop ends.
- Closing the window releases the panel. Use `on-dispose` to release external
  resources on close or when a live revision is replaced.

## Embed multiple panels in a custom PySide6 window

From inside `demos/`, run `uv run ocotillo run.scm embedded-mixer` or
launch the host directly with `uv run python embedded_mixer.py`. Add `--dev`
to either command to reload the Scheme panel and its imported libraries on
save. The host keeps its tabs, selected tab, and each mixer’s color. **New mixer** opens another tab
with its own RGB state. Close a tab with its × button and open another with
the host’s New shortcut. The status bar receives color changes from Scheme.

Create the host’s `QApplication` before importing `(reactive qt)`. Use the
same session for the document and the panel so both use the same Scheme
record types and reactive engine. This example assumes the host runs from
the `demos` directory.

```python
import ocotillo

session = ocotillo.load("embedded-mixer.scm")
document = session["make-mixer-document"]()
panel = session["mixer"](document, on_color_changed)
tabs.addTab(panel, "Mixer")
```

For live editing, the [mixer host](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/embedded_mixer.py)
passes `library_path=[LIVE_DIR]` from `ocotillo_reactive` when creating
the session. It passes that session as the last argument to
`watch-factory!` so the document and the reloaded panel share their libraries.

The Scheme procedure returns a native `QWidget`. The document owns the reactive RGB cells and undo history. The host owns the theme, shortcuts, and event loop.
Removing a tab leaves its widget alive, so the host calls `deleteLater()` to
destroy it. The panel releases its subscriptions on Qt’s `destroyed` signal.
Each mixer tab has its own Undo and Redo buttons. On a live rebuild the host passes the same document to the new panel, so both
Undo and Redo still work across the edit.

To give a document its own history, create one with `(make-history)` and
bind `current-history` with `parameterize` while creating its reactive
cells. Later edits to those cells use that history from any view. Buttons
can call `(undo history)` and `(redo history)` and follow the reactive
predicates `(history-can-undo? history)` and `(history-can-redo? history)`.
Applications that use `(undo)` and `(redo)` use the current history, which
defaults to a single application-wide history. [Python host](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/embedded_mixer.py) ·
[Scheme panel](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/embedded-mixer.scm)
