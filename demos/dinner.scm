;; The README's dinner table example. Run with uv run ocotillo demos/run.scm dinner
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
