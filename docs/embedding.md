# Embed a panel in a PySide6 app

From inside `demos/`, run `uv run ocotillo run.scm embedded-mixer` or
launch the host directly with `uv run python embedded_mixer.py`. Add `--dev`
to either command to reload the Scheme panel and its imported libraries on
save. The host keeps its tabs, selected tab, and each mixer’s color. **New mixer** opens another tab
with its own RGB state. Close a tab with its × button and open another with
the host’s New shortcut. The status bar receives color changes from Scheme.

Create the host’s `QApplication` before importing `(reactive qt)`. The Python
host compiles the Scheme source once with `ocotillo.Session`, takes the
`mixer` procedure from the session, and calls it once per panel.

```python
document = make_document()
panel = make_panel(document, on_color_changed)
tabs.addTab(panel, "Mixer")
```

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
