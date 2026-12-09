;; A library with reactive variables, for tests/test_reactive.scm.

(define-library (shelf)
  (export on-shelf worth count-shelf sell-one!)
  (import (scheme base)
          (reactive))
  (begin
    (define-reactive on-shelf 4)
    (define-computed worth (* 2 on-shelf))

    (define (count-shelf) on-shelf)

    (define (sell-one!)
      (set! on-shelf (- on-shelf 1)))))
