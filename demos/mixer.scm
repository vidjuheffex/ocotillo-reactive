;; Mix a color with three native sliders. Presets apply as one undo step.
(import (scheme base) (ocotillo python) (reactive) (reactive qt) (mixer controls)
        (only PySide6.QtCore Qt)
        (only re fullmatch Match)
        (only PySide6.QtGui QKeySequence QShortcut)
        (only PySide6.QtWidgets QLabel)
        (only builtins format))

(define-reactive red 63)
(define-reactive green 103)
(define-reactive blue 244)
(define-computed hex
  (string-append "#" (format red "02X") (format green "02X") (format blue "02X")))


(define (preset r g b)
  (undoable
    (set! red r)
    (set! green g)
    (set! blue b)))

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
  (define (restore!) (.setText field (str hex)))
  (define (commit! value)
    (when (.isModified field) (apply-hex value)))
  (define field
    (text-field ((lambda () hex) commit!)
      (properties (accessibleName "Hex color"))
      (bind text editingFinished)
      (on editingFinished () (restore!))))
  (define cancel (QShortcut (QKeySequence "Escape") field))
  (.setContext cancel Qt.WidgetShortcut)
  (.connect cancel.activated restore!)
  field)

(define (swatch)
  (widget (QLabel)
    (properties
      (minimumHeight 100)
      (styleSheet (string-append "background-color: " hex "; border-radius: 12px;")))))

(application
  (properties
    (style "Fusion")
    (styleSheet (qss "styles/default.qss")))
  (window "Color mixer"
    (swatch)
    (column (label "Hex color" (properties (class "caption"))) (hex-editor))
    (channel "Red" red)
    (channel "Green" green)
    (channel "Blue" blue)
    (row
      (button "Cobalt" (on clicked () (preset 63 103 244)))
      (button "Coral" (on clicked () (preset 255 111 97)))
      (button "Moss" (on clicked () (preset 74 121 85))))
    (row
      (button "Undo" (properties (enabled can-undo?)) (on clicked () (undo)))
      (button "Redo" (properties (enabled can-redo?)) (on clicked () (redo))))))
