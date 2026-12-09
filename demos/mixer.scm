;; Mix a color with three native sliders. Presets apply as one undo step.
(import (scheme base) (scheme python) (reactive) (reactive qt) (mixer controls)
        (only PySide6.QtCore Qt)
        (only re fullmatch Match)
        (only PySide6.QtGui QKeySequence QShortcut)
        (only PySide6.QtWidgets QLabel QLineEdit)
        (only builtins format))

(define-reactive red 63)
(define-reactive green 103)
(define-reactive blue 244)
(define-computed hex
  (string-append "#" (format red "02X") (format green "02X") (format blue "02X")))


(define (preset r g b)
  (set! red r)
  (set! green g)
  (set! blue b))

(define (apply-hex value)
  (when (is-a? (fullmatch "#?[0-9A-Fa-f]{6}" value) Match)
    (let ((start (- (string-length value) 6)))
      (define (byte offset)
        (substring value (+ start offset) (+ start offset 2)))
      (preset (string->number (byte 0) 16)
              (string->number (byte 2) 16)
              (string->number (byte 4) 16)))))

;; Keep partial input in the field until Enter or focus loss. After a commit
;; attempt, show the current RGB color even if the draft was invalid.
(define (hex-editor)
  (let* ((field (QLineEdit))
         (cancel (QShortcut (QKeySequence "Escape") field)))
    (.setAccessibleName field "Hex color")
    (.setContext cancel Qt.WidgetShortcut)
    (.connect cancel.activated (lambda () (.setText field (str hex))))
    (bind-property! field (lambda () hex) (lambda (f v) (.setText f (str v)))
      field.editingFinished
      (lambda (f)
        (when (.isModified f)
          (batch (apply-hex (.text f)))
          (.setText f (str hex)))))))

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
    (column (style 'caption (label "Hex color")) (hex-editor))
    (channel "Red" red)
    (channel "Green" green)
    (channel "Blue" blue)
    (row (button "Cobalt" (preset 63 103 244))
         (button "Coral" (preset 255 111 97))
         (button "Moss" (preset 74 121 85)))
    (row (enabled-when can-undo? (button "Undo" (undo)))
         (enabled-when can-redo? (button "Redo" (redo))))))
