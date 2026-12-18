;; Exercise native layout negotiation after Qt processes resize and style events.
(import (scheme base) (scheme process-context) (ocotillo python)
        (srfi 64) (reactive) (reactive qt)
        (only PySide6.QtCore QCoreApplication QEvent Qt)
        (only PySide6.QtWidgets QSpacerItem))

(test-begin "qt-layout")

(define (settle) (QCoreApplication.processEvents))
(define (present widget)
  (.resize widget 720 480)
  (.show widget)
  (settle))
(define (item widget index) (.itemAt (.layout widget) index))
(define (alignment widget) (.alignment (.layout widget)))
(define (gap a b) (- (.y b) (.y a) (.height a)))

;; The original tall panel. Neither the label nor the nested row should
;; absorb spare height when the layout is aligned to the top.
(define-reactive position 'top)
(define-reactive sheet ".toolbar QLabel { font-size: 14px; } .toolbar QPushButton { padding: 2px; }")
(define heading (label "Hello world" (properties (alignment Qt.AlignRight))))
(define press (button "Press me"))
(define buttons (row press (button "Press me too")))
(define panel-box
  (column (properties (class "toolbar") (styleSheet sheet)
                      (layoutAlignment position) (spacing 8))
    heading buttons))
(present panel-box)
(test-equal "top keeps the content together" '(0 8)
  (list (.y heading) (gap heading buttons)))
(test-assert "nested controls stay near the top"
  (< (+ (.y buttons) (.height buttons)) (/ (.height panel-box) 2)))
(test-equal "layout alignment leaves label alignment alone" Qt.AlignRight (.alignment heading))
(test-equal "the container keeps its QSS class" "toolbar" (.property panel-box "class"))
(define old-heights (list (.height heading) (.height press)))
(set! sheet ".toolbar QLabel { font-size: 28px; } .toolbar QPushButton { padding: 16px; }")
(settle)
(test-assert "descendant QSS font and padding changes resize both controls"
  (and (> (.height heading) (car old-heights)) (> (.height press) (cadr old-heights))))
(test-equal "new size hints preserve the gap" 8 (gap heading buttons))
(set! position '(right bottom))
(settle)
(test-assert "reactive bottom right alignment moves the same controls"
  (and (> (.x heading) 0) (> (.y heading) (/ (.height panel-box) 2))))
(set! position '(top left))
(settle)
(test-equal "either axis can come first" '(0 0) (list (.x heading) (.y heading)))
(set! position 'default)
(settle)
(test-equal "default restores an unaligned layout"
  (alignment (column)) (alignment panel-box))
(test-assert "the original layout distributes the extra height"
  (> (.height heading) (.height (.sizeHint heading))))

(test-equal "symbolic alignments match native flags"
  (list Qt.AlignTop Qt.AlignBottom Qt.AlignLeft Qt.AlignRight
        Qt.AlignCenter Qt.AlignHCenter Qt.AlignVCenter)
  (map (lambda (flag) (alignment (row (properties (layoutAlignment flag)))))
       '(top bottom left right center hcenter vcenter)))
(test-equal "native flags pass through" Qt.AlignCenter
  (alignment (grid 2 (properties (layoutAlignment Qt.AlignCenter)))))
(define bottom-form (form (properties (layoutAlignment 'bottom))))
(test-equal "forms use their own content alignment" Qt.AlignBottom
  (.formAlignment (.layout bottom-form)))

;; A fixed spacer adds to the usual gap and keeps its native size policy.
(define-reactive compact? #f)
(define first (label "Account"))
(define second (label "Authentication"))
(define fields
  (column (properties (layoutAlignment 'top) (spacing 6))
    first (space (if compact? 8 24)) second))
(define toolbar
  (apply row (list (stretch) (button "A") (space (if compact? 4 16)) (button "B") (stretch))))
(present fields)
(present toolbar)
(define fixed-item (item fields 1))
(test-assert "no dummy widget" (is-a? fixed-item QSpacerItem))
(test-equal "fixed space adds to spacing" 30 (gap first second))
(test-equal "the row spacer has a fixed width" 16 (.width (.geometry (item toolbar 2))))
(test-equal "bare stretch uses Qt's zero factor" 0 (.stretch (.layout toolbar) 0))
(test-assert "leading and trailing stretches share the spare width"
  (let ((a (.width (.geometry (item toolbar 0)))) (b (.width (.geometry (item toolbar 4)))))
    (and (> a 0) (<= (abs (- a b)) 1))))
(set! compact? #t)
(settle)
(test-equal "compact spacing changes vertically and horizontally" '(14 4)
  (list (gap first second) (.width (.geometry (item toolbar 2)))))
(test-assert "the same native item changes size" (eq? fixed-item (item fields 1)))

(define-reactive weight 2)
(define weighted (row (button "A") (stretch 1) (button "B") (stretch weight) (button "C")))
(present weighted)
(define (share index) (.width (.geometry (item weighted index))))
(test-assert "weights divide available width in a 1 to 2 ratio"
  (and (> (share 1) 0) (<= (abs (- (* 2 (share 1)) (share 3))) 2)))
(set! weight 1)
(settle)
(test-assert "changing the weight redistributes space" (<= (abs (- (share 1) (share 3))) 1))
(define footer (button "Close"))
(define dialog-box (window "Options" (group-box "Options" (space 10) (stretch)) (stretch 1) footer))
(present dialog-box)
(test-assert "vertical stretch pushes the footer toward the bottom"
  (> (.y footer) (/ (.height dialog-box) 2)))

(define-reactive notes "")
(define editor (text-edit notes))
(define table (table-view (rows '()) (key car) (column "Title" (value (r) (car r)))))
(define workspace (column (label "Details") editor table))
(present workspace)
(define heights (list (.height editor) (.height table)))
(.resize workspace 720 800)
(settle)
(test-assert "without alignment or spacers expanding controls still grow"
  (and (> (.height editor) (car heights)) (> (.height table) (cadr heights))))

(define reads 0)
(define (tracked n) (set! reads (+ reads 1)) n)
(define temporary (column (space (tracked weight)) (stretch (tracked weight))))
(.deleteLater temporary)
(QCoreApplication.sendPostedEvents None QEvent.DeferredDelete)
(set! weight 3)
(test-equal "destruction stops both subscriptions" 2 reads)
(define stops '())
(define revision
  (parameterize ((on-dispose (lambda (stop) (set! stops (cons stop stops)))))
    (row (space 10) (stretch) (stretch 2) (space weight) (stretch weight))))
(test-equal "only expressions install subscriptions" 2 (length stops))
(for-each (lambda (stop) (stop)) stops)
(set! weight 4)
(test-equal "retired live revisions stop updating" '(3 3)
  (list (.width (.sizeHint (item revision 3))) (.stretch (.layout revision) 4)))

(test-error "unknown alignment" #t (row (properties (layoutAlignment 'near))))
(test-error "conflicting axes" #t (column (properties (layoutAlignment '(top bottom)))))
(test-error "negative space" #t (column (space -1)))
(test-error "fractional stretch" #t (row (stretch 1.5)))
(test-error "negative stretch" #t (row (stretch -1)))
(test-error "spacers are not grid widgets" #t (grid 2 (space 6)))
(test-error "spacers are not form fields" #t (form ("Label" (stretch))))
(test-error "spacers are not splitter children" #t (splitter (stretch)))

(test-end "qt-layout")
(exit (test-exit-code))
