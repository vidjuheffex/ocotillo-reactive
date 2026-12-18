# Live reload

Use the demo runner to watch a Scheme file and its imports. Each successful
save replaces the widgets while retaining the reactive cells that back them.

Run [the dinner example](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/dinner.scm) with live editing enabled.

```sh
uv run ocotillo demos/run.scm dinner --dev
```

Invite a guest, then edit the label in `demos/dinner.scm` and save.
The window rebuilds with the guest count and undo history intact. New
top-level state initializes on its first save.

## Restart a panel or process

Open **λ** for build diagnostics and restart options.

- **Restart panel** reruns the main Scheme file and initializes its top-level
  reactive state again. Try changing the initial guest count, saving, then
  restarting the panel. The window keeps its size and position. Unchanged
  imported libraries keep their state. If the build fails, the last working
  panel stays visible.
- **Restart process** starts the standalone application again with a fresh
  interpreter. Use it to reload the state engine or reset imported libraries.
  In a Python host, only **Restart panel** is available. Restart the host
  yourself to pick up state engine changes.

## Edit a stylesheet

Run `uv run ocotillo demos/run.scm cart --dev`, add an item and change the
heading size in `demos/styles/default.qss`. The host watches files read by
`qss` in a `styleSheet` property. Saving the file updates the open widgets in
place and leaves the cart's undo history alone. If a file becomes unreadable,
the **λ** menu reports the error and the last working stylesheet stays
visible until the file is readable again. Qt handles QSS syntax diagnostics.

## Launch your own application

For a Python host, use [`launch(..., live=True)`](embedding.md) to pass
Python objects to a Scheme panel on every build.

Keep the launcher separate from your UI file. Save the following in
`dev.scm` beside the [dinner example](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/dinner.scm).

```scheme
(import (scheme base) (scheme process-context) (reactive qt live))
(exit (launch "dinner.scm"))
```

Run `uv run ocotillo dev.scm` from that directory. The host watches
`dinner.scm`, the libraries it imports and their included Scheme files.
Use `on-dispose` to release resources that outlive a view, such as timers.
Watches created inside the live scope stop automatically.

## How the host works

The [Scheme live host](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/qt/src/ocotillo_reactive_qt/scheme/reactive/qt/live.sld)
owns the file watcher, event timers, development menu, animated indicator, and
window replacement. The [Scheme reload loop](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/qt/src/ocotillo_reactive_qt/scheme/reactive/qt/live/program.sld)
uses Ocotillo’s `Session.dependencies()` to decide which Scheme files to
watch. On a save, `Session.reload()` rebuilds affected libraries and runs
the main file again. Reactive builds the proposed view during validation.
If it fails, Ocotillo keeps the previous bindings and Reactive keeps the
visible widgets. Successful revisions update the watch list. A QSS-only
change updates the existing widgets in place.

The live launcher searches the package’s `dev-libs` directory first. Its
version of `(reactive)` reuses `(reactive core)` and supplies a
`define-reactive` that uses Ocotillo’s `declaration-module` query at macro expansion time, so
the host can retain a cell by its module and binding name across revisions.
