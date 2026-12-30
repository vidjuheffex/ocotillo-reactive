;;> Define reactive state, track changes and manage undo history.
(define-library (reactive)
  (export define-reactive define-reactive-once define-transient define-computed watch batch
          retain-cell binding-module on-dispose call-with-undo-group
          make-history current-history history-can-undo? history-can-redo?
          undo redo can-undo? can-redo? forget-history)
  (import (reactive core) (reactive retention)))
