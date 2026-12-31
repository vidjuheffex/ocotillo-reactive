;; Selected by the live launcher before importing any panel libraries.
(define-library (reactive)
  (export define-reactive define-reactive-once define-transient define-computed watch batch
          retain-cell binding-module on-dispose call-with-undo-group
          make-history current-history history-can-undo? history-can-redo?
          history-limit history-undo-count history-redo-count history-undo-label history-redo-label
          begin-edit! update-edit! commit-edit! cancel-edit! edit-active? call-with-edit
          undo redo can-undo? can-redo? forget-history)
  (import (scheme base)
          (except (reactive core) define-reactive define-reactive-once)
          (reactive retention)
          (only ocotillo.lang.core declaration-module)
          (srfi 211 explicit-renaming))
  (begin
    ;; Ask Ocotillo at the defining macro's use site, before expanding the
    ;; initializer into a thunk. A local definition has no module owner.
    (define-syntax define-reactive
      (er-macro-transformer
        (lambda (form rename compare)
          (cons (rename 'define-reactive-in) (cons (declaration-module) (cdr form))))))

    (define-syntax define-reactive-in
      (syntax-rules ()
        ((_ owner name value)
         (define-cell-binding name
           (if owner
               (parameterize ((binding-module owner))
                 ((retain-cell) 'name (lambda () (reactive-cell value))))
               (reactive-cell value))))))

    ;; Compatibility spelling for programs written before automatic retention.
    (define-syntax define-reactive-once
      (syntax-rules ()
        ((_ name value) (define-reactive name value))))))
