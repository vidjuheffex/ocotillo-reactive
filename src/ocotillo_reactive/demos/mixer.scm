;; Mix a color with three native sliders. Presets apply as one undo step.
(import (scheme base) (scheme python) (reactive) (reactive qt)
        (only PySide6.QtCore Qt) (only PySide6.QtWidgets QSlider QLabel)
        (only builtins format))

(define-reactive red 63)
(define-reactive green 103)
(define-reactive blue 244)
(define-computed hex
  (string-append "#" (format red "02X") (format green "02X") (format blue "02X")))

(define (channel name read write)
  (let ((slider (QSlider Qt.Horizontal)))
    (.setRange slider 0 255)
    (.setAccessibleName slider name)
    ((on-dispose) (watch (read) (lambda (value) (.setValue slider value))))
    (.connect slider.valueChanged write)
    (column (row (label name) (label (read))) slider)))

(define (preset r g b)
  (set! red r)
  (set! green g)
  (set! blue b))

(define (swatch)
  (let ((panel (QLabel)))
    (.setMinimumHeight panel 100)
    ((on-dispose)
     (watch hex (lambda (color)
                  (.setStyleSheet panel
                    (str (string-append "background-color: " color "; border-radius: 12px;"))))))
    panel))

(define-ui
  (window "Color mixer"
    (swatch)
    (style 'heading (label hex))
    (channel "Red" (lambda () red) (lambda (v) (set! red v)))
    (channel "Green" (lambda () green) (lambda (v) (set! green v)))
    (channel "Blue" (lambda () blue) (lambda (v) (set! blue v)))
    (row (button "Cobalt" (preset 63 103 244))
         (button "Coral" (preset 255 111 97))
         (button "Moss" (preset 74 121 85)))
    (row (enabled-when can-undo? (button "Undo" (undo)))
         (enabled-when can-redo? (button "Redo" (redo))))))
