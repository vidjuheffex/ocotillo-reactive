# Ocotillo Reactive

Build native Qt applications in [Ocotillo Scheme](https://vidjuheffex.github.io/ocotillo/docs/).
A reactive variable can drive several widgets. Edit any of them and the others
follow. The widgets are ordinary PySide6 objects, so you can still call Qt methods.

## One value, two controls

```scheme
(import (scheme base) (reactive) (reactive qt))

(define-reactive volume 25)

(define-ui
  (window "Volume"
    (slider volume)
    (spin-box volume)
    (button "Undo" (properties (enabled can-undo?))
      (on clicked () (undo)))))
```

Drag the slider, then click Undo. The slider and spin box both return to 25.
By default, one drag counts as one edit.

[Get started](getting-started.md) or [run the examples](examples.md) to try
a color mixer, a lighting console and a shopping cart.

## Find a feature

- [State and flows](reference.md) covers computed values, undo and multi-step interactions.
- [Qt controls and bindings](controls.md) explains properties, signals and two-way binding.
- [Widget catalog](widgets.md) lists constructors and their Qt classes.
- [Reactive tables](tables.md) shows how to edit and sort rows while keeping selection.
- [Background work](async.md) keeps the UI responsive during long tasks.
- [Live reload](live.md) lets you change the UI while the application runs.
- [Embedding in Python](embedding.md) adds a Scheme panel to a Python application.
