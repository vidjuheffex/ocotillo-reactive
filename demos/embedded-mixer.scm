(import (scheme base) (scheme python) (reactive) (reactive qt) (mixer controls) (mixer document)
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
        (let* ((swatch (QLabel))
               (panel (column swatch (label hex)
                              (control "Red" red) (control "Green" green)
                              (control "Blue" blue)
                              (row (enabled-when (history-can-undo? history) (button "Undo" (undo history)))
                                   (enabled-when (history-can-redo? history) (button "Redo" (redo history)))))))
          (.setMinimumHeight swatch 80)
          ((on-dispose)
           (watch hex
             (lambda (color)
               (.setStyleSheet swatch (str (string-append "background-color: " color)))
               (color-changed (str color)))))
          (.connect panel.destroyed
            (lambda args (for-each (lambda (stop) (stop)) stops) (set! stops '())))
          panel)))))
