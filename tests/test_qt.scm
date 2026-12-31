;; (reactive qt): widgets that show reactive variables.
;;
;;   QT_QPA_PLATFORM=offscreen uv run ocotillo tests/test_qt.scm

(import (scheme base)
        (scheme process-context)
        (ocotillo python)
        (srfi 64)
        (reactive)
        (reactive flow)
        (reactive qt)
        (only PySide6.QtCore QEvent Qt)
        (only PySide6.QtTest QTest)
        (only PySide6.QtGui QFocusEvent QFontInfo)
        (only PySide6.QtWidgets
              QApplication QDialog QHBoxLayout QLabel QLineEdit QPushButton
              QVBoxLayout QWidget QSlider))

(test-begin "qt")

(define-reactive count 0)
(define-reactive price 12.50)
(define-computed total (* count price))

;; Labels
(define total-label (label total))
(test-assert "a label is a Qt label" (is-a? total-label QLabel))
(test-equal "a label shows its expression's value" "0.0" (.text total-label))
(set! count 2)
(test-equal "a label shows the value again when it changes" "25.0" (.text total-label))

(define summary (label (string-append (number->string count) " at " (number->string price))))
(test-equal "a label takes any expression" "2 at 12.5" (.text summary))
(set! price 3)
(test-equal "a label follows each variable its expression uses" "2 at 3" (.text summary))

(test-equal "a label shows a value as display writes it" "(1/2 #t half)"
  (.text (label (list 1/2 #t 'half))))

;; Buttons
(define more (button "+" (set! count (+ count 1))))
(test-assert "a button is a Qt button" (is-a? more QPushButton))
(test-equal "a button shows its title" "+" (.text more))
(test-equal "a button's body waits for a click" 2 count)
(.click more)
(test-equal "a click evaluates the button's body" 3 count)
(.click more)
(test-equal "each click evaluates it again" 4 count)
(test-equal "a label follows what a button assigns" "12" (.text total-label))

(define shown '())
(watch total (lambda (value) (set! shown (cons value shown))))
(set! shown '())
(define restock (button "Restock" (undoable (set! count 10) (set! price 5))))
(.click restock)
(test-equal "a button's assignments show up together" '(50) shown)

;; How long a label follows
(define evaluations 0)
(define (counted value)
  (set! evaluations (+ evaluations 1))
  value)
(define (evaluations-after-a-change)
  (gc..collect)
  (set! evaluations 0)
  (set! count (+ count 1))
  evaluations)

(define (make-lasting-window)
  (window "Lasting" (label (counted total))))
(define lasting (make-lasting-window))
(test-equal "a label in a window follows while the window lasts" 1
  (evaluations-after-a-change))
(test-equal "and shows the value" (number->string total)
  (.text (vector-ref (.findChildren lasting QLabel) 0)))
(set! lasting #f)
(test-equal "a label stops following when its window is gone" 0
  (evaluations-after-a-change))

(define kept (label (counted total)))
(define (make-passing-window)
  (window "Passing" kept)
  #t)
(make-passing-window)
(test-equal "also a label that the program still holds" 0
  (evaluations-after-a-change))

(define (make-loose-label)
  (label (counted total))
  #t)
(make-loose-label)
(test-equal "a label that nothing holds stops following" 0
  (evaluations-after-a-change))

;; Enabling
(set! count 0)
(define less (enabled-when (> count 0) (button "-" (set! count (- count 1)))))
(test-assert "enabled-when returns its widget" (is-a? less QPushButton))
(test-assert "the widget is disabled while the expression is #f" (not (.isEnabled less)))
(set! count 2)
(test-assert "and enabled while it isn't" (.isEnabled less))
(.click less)
(.click less)
(test-equal "a button can be disabled by what its click assigns" '(0 #f)
  (list count (.isEnabled less)))
(.click less)
(test-equal "a disabled button's click does nothing" 0 count)
(define few (enabled-when (memv count '(1 2 3)) (label "a few")))
(test-assert "any widget can be enabled by an expression" (not (.isEnabled few)))
(set! count 3)
(test-assert "and any value but #f enables it" (.isEnabled few))

(define (make-loose-button)
  (enabled-when (counted (> count 0)) (button "Loose" #f))
  #t)
(make-loose-button)
(test-equal "a widget that nothing holds stops following its expression" 0
  (evaluations-after-a-change))

;; Undo
(set! count 1)
(set! price 2)
(forget-history)
(define back (enabled-when can-undo? (button "Undo" (undo))))
(define again (enabled-when can-redo? (button "Redo" (redo))))
(test-equal "with no step to undo or redo, their buttons are disabled" '(#f #f)
  (list (.isEnabled back) (.isEnabled again)))
(.click restock)
(test-equal "a click leaves a step to undo" '(#t #f)
  (list (.isEnabled back) (.isEnabled again)))
(.click back)
(test-equal "what a click assigned is one step" '(1 2) (list count price))
(test-equal "a label shows what was undone" "2" (.text total-label))
(test-equal "and the step can be redone" '(#f #t)
  (list (.isEnabled back) (.isEnabled again)))
(.click again)
(test-equal "which a click does" '(10 5 "50") (list count price (.text total-label)))

;; A plain application leaves the platform's appearance alone.
(define app (QApplication.instance))
(test-equal "import doesn't install a theme" "" (.styleSheet app))
(define presented #f)
(define name-changes 0)
(define (capture widget) (set! presented widget))
(parameterize ((present-ui capture))
  (application (window "Plain")))
(test-equal "application presents one window" "Plain" (.windowTitle presented))
(test-equal "no implicit stylesheet" "" (.styleSheet app))
(parameterize ((present-ui capture))
  (application
    (properties (style "Fusion") (applicationName "Inventory"))
    (on applicationNameChanged () (set! name-changes (+ 1 name-changes)))
    (label (.applicationName app))))
(test-equal "application properties precede child construction" "Inventory" (.text presented))
(test-equal "explicit Qt style" "fusion" (.objectName (.style app)))
(.setApplicationName app "Store")
(test-equal "application signals connect after initial properties" 1 name-changes)
(test-error "unknown application style" #t
  (parameterize ((present-ui capture))
    (application (properties (style "missing-style")) (label "ignored"))))

;; Classes belong to the stylesheet, including names the library has never seen.
(define-reactive compact? #t)
(define tagged
  (label "Total" (properties (class (if compact? "amount compact" "amount")))))
(define panel
  (column
    (properties (styleSheet "QLabel.amount { font-size: 30px; }
                             QLabel.amount.compact { font-size: 12px; }"))
    tagged))
(define (font-size widget)
  (.ensurePolished widget)
  (.pixelSize (QFontInfo (.font widget))))
(test-equal "multiple classes select a rule" 12 (font-size tagged))
(set! compact? #f)
(test-equal "removing a class repolishes the widget" 30 (font-size tagged))
(set! compact? #t)
(test-equal "adding it back restores the rule" 12 (font-size tagged))
(test-equal "a panel stylesheet stays local" "" (.styleSheet app))

;; Layout
(define first-child (label "first"))
(define second-child (label "second"))
(define stacked (column first-child second-child))
(test-assert "a column arranges its children from top to bottom"
  (is-a? (.layout stacked) QVBoxLayout))
(test-equal "a column keeps its children in order" '(0 1)
  (list (.indexOf (.layout stacked) first-child)
        (.indexOf (.layout stacked) second-child)))

(define left-child (label "left"))
(define right-child (label "right"))
(define side-by-side (row left-child right-child))
(test-assert "a row arranges its children from left to right"
  (is-a? (.layout side-by-side) QHBoxLayout))
(test-equal "a row keeps its children in order" '(0 1)
  (list (.indexOf (.layout side-by-side) left-child)
        (.indexOf (.layout side-by-side) right-child)))

(define cart (window "Shopping Cart" stacked side-by-side))
(test-equal "a window shows its title" "Shopping Cart" (.windowTitle cart))
(test-assert "a window holds its children"
  (and (.isAncestorOf cart first-child) (.isAncestorOf cart right-child)))
(test-assert "a window isn't shown until it's the user interface"
  (not (.isVisible cart)))
(define (left-margin widget)
  (.left (.contentsMargins (.layout widget))))
(test-assert "a window keeps its children off its edges" (> (left-margin cart) 0))
(test-equal "a row or a column in it starts where the window's other children do" '(0 0)
  (list (left-margin stacked) (left-margin side-by-side)))

;; Questions
(define (dialog) (QApplication.activeModalWidget))
(define (dialog-open?) (is-a? (dialog) QDialog))
(define (message) (.text (.findChild (dialog) QLabel)))
(define (line) (.findChild (dialog) QLineEdit))
(define (buttons) (vector->list (.findChildren (dialog) QPushButton)))
(define (titles) (map (lambda (button) (.text button)) (buttons)))
;; The titles of the buttons that Enter presses.
(define (default-titles)
  (let loop ((buttons (buttons)))
    (cond ((null? buttons) '())
          ((.isDefault (car buttons)) (cons (.text (car buttons)) (loop (cdr buttons))))
          (else (loop (cdr buttons))))))
(define (press! title)
  (let loop ((buttons (buttons)))
    (if (equal? title (.text (car buttons)))
        (.click (car buttons))
        (loop (cdr buttons)))))
(define answers '())
(define (answers-so-far)
  (let ((so-far (reverse answers)))
    (set! answers '())
    so-far))

(define-flow (ask-name)
  (set! answers (cons (ask "Your name?") answers))
  (set! answers (cons 'asked answers)))
(ask-name)
(test-assert "ask shows a dialog" (dialog-open?))
(test-equal "the dialog shows the question" "Your name?" (message))
(test-assert "over a line to type on" (is-a? (line) QLineEdit))
(test-equal "and its buttons are Cancel and OK" '("Cancel" "OK") (titles))
(test-equal "OK is the button that Enter presses" '("OK") (default-titles))
(test-assert "and the line is where typing goes"
  (is-a? (.focusWidget (dialog)) QLineEdit))
(test-equal "the flow waits while the dialog is open" '() (answers-so-far))
(.setText (line) "Ada")
(press! "OK")
(test-equal "the flow goes on with what was typed" '("Ada" asked) (answers-so-far))
(test-assert "the dialog is gone" (not (dialog-open?)))
(ask-name)
(.setText (line) "Ada")
(press! "Cancel")
(test-equal "ask returns #f when the dialog is cancelled" '(#f asked) (answers-so-far))
(ask-name)
(.reject (dialog))
(test-equal "and #f when it's closed" '(#f asked) (answers-so-far))

(define-flow (confirm-charge)
  (set! answers (cons (confirm (list "Charge" total)) answers)))
(confirm-charge)
(test-equal "confirm shows the question as display writes it"
  (string-append "(Charge " (number->string total) ")")
  (message))
(test-assert "with no line to type on" (not (is-a? (line) QLineEdit)))
(test-equal "its buttons are No and Yes" '("No" "Yes") (titles))
(test-equal "Yes is the button that Enter presses" '("Yes") (default-titles))
;; Off the screen a dialog isn't the active window, so its buttons aren't
;; told when Tab reaches them. This tells No.
(test-equal "also once Tab has reached No" '("Yes")
  (begin
    (QApplication.sendEvent (car (buttons)) (QFocusEvent QEvent.Type.FocusIn))
    (default-titles)))
(test-equal "the flow waits for the answer" '() (answers-so-far))
(press! "Yes")
(test-equal "confirm returns #t for Yes" '(#t) (answers-so-far))
(confirm-charge)
(press! "No")
(test-equal "#f for No" '(#f) (answers-so-far))
(confirm-charge)
(.reject (dialog))
(test-equal "and #f when the dialog is closed" '(#f) (answers-so-far))

(define-flow (sell-out)
  (set! count 0)
  (notify "Sold out")
  (set! answers (cons 'dismissed answers)))
(set! count 7)
(sell-out)
(test-equal "notify shows a message" "Sold out" (message))
(test-equal "its one button is OK" '("OK") (titles))
(test-equal "the flow waits until it's dismissed" '() (answers-so-far))
(test-equal "a label shows what the flow assigned before it waited" "0"
  (.text total-label))
(press! "OK")
(test-equal "and then goes on" '(dismissed) (answers-so-far))
(sell-out)
(.reject (dialog))
(test-equal "also when the dialog is closed" '(dismissed) (answers-so-far))

(define-flow (ask-this question)
  (confirm question))
(define (height-asking question)
  (ask-this question)
  (let ((height (.height (dialog))))
    (press! "No")
    height))
(test-assert "a long question is shown on several lines"
  (> (height-asking "Charge the card that ends in 4242 for everything that is in the cart?")
     (height-asking "Charge?")))

(define checkout (button "Check out" (ask-name)))
(.click checkout)
(test-assert "a button can start a flow" (is-a? (line) QLineEdit))
(.reject (dialog))
(answers-so-far)

(test-error "a question is an error outside a flow" #t (ask "Your name?"))
(test-assert "and shows nothing" (not (dialog-open?)))

(define-reactive level 12)
(define volume (QSlider))
(define writes 0)
(define dispose-volume #f)
(parameterize ((on-dispose
                (lambda (stop)
                  (let ((previous dispose-volume))
                    (set! dispose-volume (lambda () (stop) (when previous (previous))))))))
  (bind-property! volume (lambda () level)
    (lambda (widget value) (.setValue widget value))
    volume.valueChanged
    (lambda (widget v) (set! writes (+ writes 1)) (set! level v))))
(test-equal "binding initializes a native property" 12 (.value volume))
(set! level 21)
(test-equal "reflecting state does not write back" '(21 0) (list (.value volume) writes))
(.setValue volume 37)
(test-equal "native signal updates state once" '(37 1) (list level writes))
(dispose-volume)
(.setValue volume 40)
(set! level 42)
(test-equal "disposed binding stops in both directions" '(40 1) (list (.value volume) writes))

(test-end "qt")
(exit (test-exit-code (test-runner-current)))
