# Live reload

Use the demo runner to watch a Scheme file and its imports. Each successful
save replaces the widgets while retaining the reactive cells that back them.

Run [the dinner example](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/dinner.scm) with live editing enabled.

```sh
uv run ocotillo demos/run.scm dinner --dev
```

Invite a guest, then edit the label in `demos/dinner.scm` and save.
The window rebuilds with the guest count and undo
history intact. New top-level state initializes on its first save. Open **λ**
for build diagnostics or **Restart with fresh state** to try a new initial
value. Changes to the state engine itself require a restart.

## Edit a stylesheet

Run `uv run ocotillo demos/run.scm cart --dev`, add an item and change the
heading size in `demos/styles/default.qss`. The host watches files read by
`qss` in a `styleSheet` property. Saving the file updates the open widgets in
place and leaves the cart's undo history alone. If a file becomes unreadable,
the **λ** menu reports the error and the last working stylesheet stays
visible until the file is readable again. Qt handles QSS syntax diagnostics.

## Launch your own application

Keep the launcher separate from your UI file. Save the following in
`dev.scm` beside the [dinner example](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/dinner.scm).

```scheme
(import (scheme base) (scheme process-context) (reactive qt live))
(exit (launch "dinner.scm"))
```

Run `uv run ocotillo dev.scm` from that directory. The host watches
`dinner.scm` and the libraries it imports. Use `on-dispose` to release
resources that outlive a view, such as timers. Watches created inside
the live scope stop automatically.

## How the host works

The [Scheme live host](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/qt/src/ocotillo_reactive_qt/scheme/reactive/qt/live.sld)
owns the file watcher, event timers, development menu, animated indicator, and
window replacement. The [Scheme reload loop](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/qt/src/ocotillo_reactive_qt/scheme/reactive/qt/live/program.sld)
calls Ocotillo’s session API and the Python import machinery through Scheme
interop. It uses Ocotillo’s import metadata to reload dependencies in order.
The live launcher searches the package’s `dev-libs` directory first. Its
version of `(reactive)` reuses `(reactive core)` and supplies a
`define-reactive` that uses Ocotillo’s `declaration-module` query at macro expansion time, so
the host can retain a cell by its module and binding name across revisions.
