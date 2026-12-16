# Changelog

This project follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/)
and [Semantic Versioning](https://semver.org/).

## [Unreleased]

- Qt signal handlers can use `async` and `await` directly through `(reactive qt)`.
  Waiting yields to Qt and resumes on the UI thread. The Qt package adds
  greenlet. Ocotillo 0.14.8 supplies future readiness notifications for both
  signal handlers and existing background runners.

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

[Unreleased]: https://github.com/vidjuheffex/ocotillo-reactive/compare/v0.3.0...HEAD
[0.3.0]: https://github.com/vidjuheffex/ocotillo-reactive/compare/v0.2.1...v0.3.0
[0.2.1]: https://github.com/vidjuheffex/ocotillo-reactive/compare/v0.2.0...v0.2.1
[0.2.0]: https://github.com/vidjuheffex/ocotillo-reactive/compare/v0.1.0...v0.2.0
[0.1.0]: https://github.com/vidjuheffex/ocotillo-reactive/releases/tag/v0.1.0
