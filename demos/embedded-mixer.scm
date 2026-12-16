(import (scheme base) (ocotillo python) (reactive) (reactive qt) (mixer controls) (mixer document)
        (only builtins format)
        (only PySide6.QtWidgets QLabel))


(define (mixer document color-changed)
  (define (control name channel)
    (channel-control name (channel-read channel) (channel-write! channel)))
  (let ((stops '()) (history (mixer-history document))
        (red (mixer-red document)) (green (mixer-green document)) (blue (mixer-blue document)))
    ;; Each panel collects its own subscriptions so destroying the old view
    ;; after a reload leaves the replacement view subscribed.
    (parameterize ((on-dispose (lambda (stop) (set! stops (cons stop stops)))))
      (guard (e (else (for-each (lambda (stop) (stop)) stops) (raise e)))
        (define-computed hex
          (string-append "#" (format ((channel-read red)) "02X")
                             (format ((channel-read green)) "02X")
                             (format ((channel-read blue)) "02X")))
        (let ((panel
                (column
                  (widget (QLabel)
                    (properties
                      (minimumHeight 80)
                      (styleSheet (string-append "background-color: " hex))))
                  (label hex)
                  (control "Red" red)
                  (control "Green" green)
                  (control "Blue" blue)
                  (row
                    (button "Undo" (properties (enabled (history-can-undo? history)))
                      (on clicked () (undo history)))
                    (button "Redo" (properties (enabled (history-can-redo? history)))
                      (on clicked () (redo history)))))))
          (watch hex (lambda (color) (color-changed (str color))))
          (.connect panel.destroyed
            (lambda args (for-each (lambda (stop) (stop)) stops) (set! stops '())))
          panel)))))
