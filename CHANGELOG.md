# Changelog

This project follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and [Semantic Versioning](https://semver.org/).

## [Unreleased]

## [0.6.0] - 2026-12-18

### Added

- Python hosts can call `ocotillo_reactive_qt.launch("panel.scm", *args)`
  to open a Scheme panel. Add `live=True` to keep reactive state and pass
  the same Python objects to each revision. Each window has its own
  Ocotillo session, Scheme libraries and undo history.
- The **λ** menu now offers **Restart panel** to reset the main file's
  reactive state in place. Standalone apps also offer **Restart process**
  for a fresh interpreter.
- Qt widgets accept `(on-mount body ...)` to run once on the next Qt event
  loop turn. Mount handlers support `async` and `await`. Disposing the view
  cancels queued handlers and discards pending results.
- `table-view` accepts reactive `verticalHeaderVisible` and `rowHeight`
  properties. Use `(width 'stretch)` to share available space or `(width 80)`
  to set an initial column width in pixels. Row updates preserve manual
  resizing. The procedural `table-column` form also accepts an optional width.

### Changed

- Both packages now require `ocotillo-scheme>=0.15.0`. Live reload uses
  Ocotillo's session API to watch transitive Scheme includes and validate
  each new view before replacing the working one.

## [0.5.0] - 2026-12-17

### Added

- `tabs`, `stack`, `tab-bar` and `tool-box` accept `(selection page)` for a
  two-way page index. You can supply tab titles and tool box pages directly.
- `list-view` accepts reactive rows, a stable key, an optional selection
  and a display value. Selection follows the same key through refreshes.

### Changed

- **Breaking change for paired combo-box choices.** A nonempty list of
  `(label . data)` pairs now binds item data by default. Add
  `(bind currentIndex currentIndexChanged)` to keep storing an index.
  Plain labels and mixed lists still use indexes.

### Removed

- **Breaking change.** Removed `(reactive qt table)`. Import `(reactive qt)`
  for `table-view` and `table-column`. Existing table expressions stay the same.

## [0.4.0] - 2026-12-16

### Added

- `(reactive qt)` now exports `async` and `await` for
  [background work](https://vidjuheffex.github.io/ocotillo-reactive/async/).
  While a signal handler waits, Qt processes other events. The handler
  resumes on the UI thread in a fresh reactive batch.

### Removed

- **Breaking change for programs that import `(reactive qt async)`**.
  That library has been removed. Import `(reactive qt)`, drop
  `make-background-runner` and `background-close!`, and move the wait into
  a signal handler. Replace `(await-background runner (lambda () (fetch)))`
  with `(await (async (fetch)))`. To limit work to one request at a time,
  disable the control while waiting.

### Changed

- Both packages now require `ocotillo-scheme>=0.14.8`. The Qt package also
  installs `greenlet>=3.3`.

## [0.3.0] - 2026-12-16

### Changed

- **Qt migration**. Replace `(define-ui widget)` with `(application widget)`.
  Replace `(style 'primary (button ...))` or `(look "primary")` with
  `(button "Save" (properties (class "primary")) ...)`. The library no
  longer installs Fusion or a theme. To keep the previous appearance, copy
  [the demo stylesheet](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/styles/default.qss)
  beside the program and use
  `(application (properties (style "Fusion") (styleSheet (qss "default.qss"))) widget)`.

### Added

- Application properties and signal handlers run their setup before window
  construction. Load QSS files in order with `qss` on an application or a
  widget. In development mode, stylesheet edits update the existing widgets.

## [0.2.1] - 2026-12-16

### Fixed

- On Chibi-Scheme, an unhandled error after `await` now reaches the caller
  that resumed the flow. The original raised object is preserved.

## [0.2.0] - 2026-12-16

### Changed

- **Qt users upgrading from 0.1.0** should replace the `ocotillo-reactive`
  dependency with `ocotillo-reactive-qt`. Existing Scheme imports stay the same.
- `ocotillo-reactive` now provides state, computed values, watchers, undo and
  flows without installing PySide6.

### Added

- `uv add ocotillo-reactive-qt` installs native Qt widgets, live reload,
  PySide6 Essentials and the matching version of the reactive core.
- The attached `ocotillo-reactive-scheme.tar.gz` contains the four Scheme
  libraries, the license and standalone instructions. See the
  [Scheme requirements](https://vidjuheffex.github.io/ocotillo-reactive/standalone/).

## [0.1.0] - 2026-12-16

### Added

- Reactive Scheme state, computed values, watchers, undo and redo.
- Native Qt widgets with reactive properties, signal handlers and configurable bindings.
- Editable tables with stable row identities, sorting and selection.
- Flows for multi-step interactions and background work.
- Live reload, Python embedding, a widget catalog and runnable examples.

[Unreleased]: https://github.com/vidjuheffex/ocotillo-reactive/compare/v0.6.0...HEAD
[0.6.0]: https://github.com/vidjuheffex/ocotillo-reactive/compare/v0.5.0...v0.6.0
[0.5.0]: https://github.com/vidjuheffex/ocotillo-reactive/compare/v0.4.0...v0.5.0
[0.4.0]: https://github.com/vidjuheffex/ocotillo-reactive/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/vidjuheffex/ocotillo-reactive/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/vidjuheffex/ocotillo-reactive/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/vidjuheffex/ocotillo-reactive/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/vidjuheffex/ocotillo-reactive/releases/tag/v0.1.0
