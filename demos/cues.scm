;; An editable lighting rehearsal. The operator can advance the cue or
;; let the sequence play on Qt's clock, then stop it mid-cue.
(import (scheme base) (ocotillo python) (reactive) (reactive qt)
        (only PySide6.QtCore Qt QTimer)
        (only PySide6.QtGui QBrush QColor QLinearGradient QPainter QPainterPath QPixmap))

(define cues '#(#("House lights" "#e4a950" "Warm wash across the stage")
                #("Blue hour" "#395ac2" "Cool backlight on the silhouette")
                #("Curtain call" "#d24e70" "Rose wash for the final bow")))
;; Stable IDs index cue data independently of the editable running order.
(define-reactive order '#(0 1 2))
(define-reactive titles (vector-map (lambda (entry) (vector-ref entry 0)) cues))
(define-reactive durations '#(2 2 2))
(define-reactive cue 0)
(define-computed position
  (let find ((i 0))
    (cond ((= i (vector-length order)) -1)
          ((= (vector-ref order i) cue) i)
          (else (find (+ i 1))))))
(define (with-value entries i value)
  (let ((copy (vector-copy entries)))
    (vector-set! copy i value)
    copy))
(define (move! offset)
  (let ((dest (+ position offset)))
    (when (< -1 dest (vector-length order))
      (undoable
        (set! order (with-value (with-value order position (vector-ref order dest)) dest cue))))))
;; Reuse vacant custom IDs so repeated insert/delete cycles stay bounded.
(define (insert-cue!)
  (let* ((row (+ position 1))
         (id (let find ((i (vector-length cues)))
               (if (memv i (vector->list order)) (find (+ i 1)) i))))
    (define (store entries value)
      (if (= id (vector-length entries))
          (vector-append entries (vector value))
          (with-value entries id value)))
    (undoable
      (batch
        (set! titles (store titles "New cue"))
        (set! durations (store durations 2))
        (set! order (vector-append (vector-copy order 0 row) (vector id)
                                   (vector-copy order row)))
        (set! cue id)))))

(define-reactive playing? #f)
(define (delete-cue!)
  (when cue
    (let* ((row position)
           (remaining (vector-append (vector-copy order 0 row)
                                     (vector-copy order (+ row 1))))
           (count (vector-length remaining)))
      (undoable
        (batch
          (set! order remaining)
          (set! cue (and (> count 0) (vector-ref remaining (modulo row count))))
          (when (= count 0) (set! playing? #f)))))))

(define-computed current
  (cond ((not cue) '#("" "#111725" "Insert a cue to start a rehearsal."))
        ((< cue (vector-length cues)) (vector-ref cues cue))
        (else '#("" "#87adba" "Custom stage wash"))))
(define clock (QTimer))
;; A new active cue gets its full duration, including when two cues have
;; equal durations and the operator deletes the first one mid-playback.
(watch (and cue (cons cue (vector-ref durations cue)))
  (lambda (timing)
    (when timing (.setInterval clock (* 1000 (cdr timing))))))
(define (advance)
  (when cue (set! cue (vector-ref order (modulo (+ position 1) (vector-length order))))))
(.connect clock.timeout advance)
(watch playing? (lambda (playing) (if playing (.start clock) (.stop clock))))
((on-dispose) (lambda () (.stop clock) (.deleteLater clock)))

(define (draw-beam! painter light x)
  (define beam (QPainterPath))
  (.moveTo beam x 12)
  (.lineTo beam (+ x 62) 114)
  (.lineTo beam (- x 38) 114)
  (.closeSubpath beam)
  (.fillPath painter beam (QBrush light))
  (.fillRect painter (- x 5) 6 10 6 (QColor "#ece6dc")))

(define (draw-stage! painter color)
  (define light (QLinearGradient 0 10 0 122))
  (.setRenderHint painter QPainter.Antialiasing)
  (.setPen painter Qt.NoPen)
  (.setColorAt light 0 color)
  (.setColorAt light 1 (QColor "#242b3a"))
  (for-each (lambda (x) (draw-beam! painter light x)) '(48 148 248))
  (.setBrush painter (QColor "#273142"))
  (.drawEllipse painter 8 105 304 22)
  (.setBrush painter color)
  (.setOpacity painter 0.45)
  (for-each (lambda (x) (.drawEllipse painter x 109 76 9)) '(18 118 218)))

(define (stage-image color)
  (define image (QPixmap 320 140))
  (.fill image (QColor "#111725"))
  (with-painter (painter image)
    (draw-stage! painter (QColor (str color))))
  image)

(define-computed stage-color (vector-ref current 1))

(define (rename-cue! id text)
  (unless (string=? text "")
    (undoable
      (set! titles (with-value titles id text)))))

(define (set-duration! id text)
  (let ((seconds (string->number text)))
    (when (and (exact-integer? seconds) (<= 1 seconds 3600))
      (undoable
        (set! durations (with-value durations id seconds))))))

(define (cue-sheet)
  (define sheet
    (table-view
      (properties (accessibleName "Cue sheet") (minimumWidth 350))
      (rows order)
      (selection cue)
      (column "Cue name"
        (value (id) (vector-ref titles id))
        (edit (id text) (rename-cue! id text)))
      (column "Seconds"
        (value (id) (vector-ref durations id))
        (edit (id text) (set-duration! id text)))))
  (.setFixedHeight sheet 125)
  (.setColumnWidth sheet 0 204)
  sheet)

(define requires-cue (properties (enabled (and cue #t))))

(application
  (properties
    (style "Fusion")
    (styleSheet (qss "styles/default.qss")))
  (window "Lighting rehearsal"
    (image (stage-image stage-color) (properties (alignment Qt.AlignCenter)))
    (cue-sheet)
    (label (if cue (string-append "CUE " (number->string (+ position 1)) " / "
                                 (number->string (vector-length order))) "Cue sheet")
      (properties (class "caption")))
    (label (if cue (vector-ref titles cue) "No cues")
      (properties (class "heading")))
    (label (vector-ref current 2))
    (row
      (button "Insert cue" (on clicked () (insert-cue!)))
      (button "Delete cue" (properties requires-cue)
        (on clicked () (delete-cue!))))
    (row
      (button "Move up" (properties (enabled (> position 0)))
        (on clicked () (move! -1)))
      (button "Move down"
        (properties (enabled (< position (- (vector-length order) 1))))
        (on clicked () (move! 1)))
      (button "Undo" (properties (enabled can-undo?)) (on clicked () (undo)))
      (button "Redo" (properties (enabled can-redo?)) (on clicked () (redo))))
    (row
      (button "Play"
        (properties
          (class "primary")
          (enabled (and cue (not playing?))))
        (on clicked () (set! playing? #t)))
      (button "Pause" (properties (enabled playing?))
        (on clicked () (set! playing? #f)))
      (button "Next cue" (properties requires-cue) (on clicked () (advance))))))
