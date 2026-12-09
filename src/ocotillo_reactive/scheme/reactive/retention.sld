;; Compatibility parameters for hosts that retain module-level cells.
(define-library (reactive retention)
  (export retain-cell binding-module)
  (import (scheme base))
  (begin
    ;; A live host supplies storage for a module binding across evaluations.
    (define retain-cell (make-parameter (lambda (name make) (make))))
    ;; Available to the host while it retains a cell; preserves the existing
    ;; two-argument retain-cell hook. The initializer can be any procedure.
    (define binding-module (make-parameter #f))))
