;; Each embedded mixer tab keeps one document. When the host rebuilds a
;; panel, its new widgets bind to the same three channels and undo history.
(define-library (mixer document)
  (export make-mixer-document mixer-history mixer-red mixer-green mixer-blue
          channel-read channel-write!)
  (import (scheme base) (reactive))
  (begin
    (define-record-type mixer-document
      (document history red green blue)
      mixer-document?
      (history mixer-history)
      (red mixer-red)
      (green mixer-green)
      (blue mixer-blue))

    (define-record-type mixer-channel
      (channel read write!)
      mixer-channel?
      (read channel-read)
      (write! channel-write!))

    ;; The two procedures close over one reactive cell. For example,
    ;; (channel-read red) returns the reader and ((channel-read red)) reads it.
    (define (make-channel initial)
      (define-reactive value initial)
      (channel (lambda () value) (lambda (v) (set! value v))))

    (define (make-mixer-document)
      (let ((history (make-history)))
        ;; Each cell remembers the history active when it was created.
        (parameterize ((current-history history))
          (document history (make-channel 63) (make-channel 103) (make-channel 244)))))))
