;; Loaded once by the host. Each call builds a panel with its own RGB cells.
(import (scheme base) (scheme python) (reactive) (reactive qt) (mixer controls)
        (only builtins format)
        (only PySide6.QtWidgets QLabel))


(define (mixer color-changed . initial)
  (define (channel-start offset default)
    (if (null? initial) default
        (string->number (substring (car initial) offset (+ offset 2)) 16)))
  (let ((stops '()))
    (parameterize ((on-dispose (lambda (stop) (set! stops (cons stop stops)))))
      (define-reactive red (channel-start 1 63))
      (define-reactive green (channel-start 3 103))
      (define-reactive blue (channel-start 5 244))
      (define-computed hex
        (string-append "#" (format red "02X") (format green "02X") (format blue "02X")))
      (let* ((swatch (QLabel))
             (panel (column swatch (label hex)
                            (channel "Red" red) (channel "Green" green)
                            (channel "Blue" blue))))
        (.setMinimumHeight swatch 80)
        ((on-dispose)
         (watch hex
           (lambda (color)
             (.setStyleSheet swatch (str (string-append "background-color: " color)))
             (color-changed (str color)))))
        (.connect panel.destroyed
          (lambda args (for-each (lambda (stop) (stop)) stops) (set! stops '())))
        panel))))
