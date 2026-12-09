;; Shared by the standalone mixer and the embedded panel.
(define-library (mixer controls)
  (export channel)
  (import (scheme base) (scheme python) (reactive) (reactive qt)
          (only PySide6.QtCore Qt) (only PySide6.QtWidgets QSlider))
  (begin
    (define (rgb-slider name read write!)
      (let ((slider (QSlider Qt.Horizontal)) (drag #f))
        (.setRange slider 0 255)
        (.setAccessibleName slider name)
        (.connect slider.sliderPressed (lambda () (set! drag (list 'drag))))
        (.connect slider.sliderReleased (lambda () (set! drag #f)))
        (bind-property! slider read (lambda (s v) (.setValue s v)) slider.valueChanged
          (lambda (s v) (call-with-undo-group drag (lambda () (write! v)))))))

    (define-syntax channel
      (syntax-rules ()
        ((_ name value)
         (column (row (label name) (label value))
                 (rgb-slider name (lambda () value) (lambda (v) (set! value v)))))))))
