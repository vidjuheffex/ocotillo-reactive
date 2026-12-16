;; Shared by the standalone mixer and the embedded panel.
(define-library (mixer controls)
  (export channel channel-control)
  (import (scheme base) (reactive) (reactive qt))
  (begin
    (define (channel-control name read write!)
      (column
        (row (label name) (label (read)))
        (slider (read write!)
          (properties (maximum 255) (accessibleName name)))))

    (define-syntax channel
      (syntax-rules ()
        ((_ name value)
         (channel-control name (lambda () value) (lambda (v) (set! value v))))))))
