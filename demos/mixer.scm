;; Mix a color with three native sliders. Presets apply as one undo step.
(import (scheme base) (scheme python) (reactive) (reactive qt)
        (only PySide6.QtCore Qt) (only PySide6.QtWidgets QSlider QLabel)
        (only builtins format))

(define-reactive red 63)
(define-reactive green 103)
(define-reactive blue 244)
(define-computed hex
  (string-append "#" (format red "02X") (format green "02X") (format blue "02X")))

(define (rgb-slider name)
  (let ((slider (QSlider Qt.Horizontal)))
    (.setRange slider 0 255)
    (.setAccessibleName slider name)
    slider))

(define-syntax channel
  (syntax-rules ()
    ((_ name value)
     (column (row (label name) (label value))
             (bind-slider (rgb-slider name) value)))))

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
    (channel "Red" red)
    (channel "Green" green)
    (channel "Blue" blue)
    (row (button "Cobalt" (preset 63 103 244))
         (button "Coral" (preset 255 111 97))
         (button "Moss" (preset 74 121 85)))
    (row (enabled-when can-undo? (button "Undo" (undo)))
         (enabled-when can-redo? (button "Redo" (redo))))))
