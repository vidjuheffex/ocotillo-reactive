;; Qt widgets that show reactive variables.
;;
;;   (define-ui
;;     (window "Shopping Cart"
;;       (column
;;         (label total)
;;         (button "+" (set! count (+ count 1))))))
;;
;; A widget form makes a PySide6 widget. `label` and `button` are syntax,
;; since a label's expression is evaluated again when its value changes, and
;; a button's body each time it's clicked.
;;
;; `style` and `enabled-when` take a widget and return it, drawn another way
;; or enabled only while an expression is true:
;;
;;   (enabled-when (> count 0)
;;     (style 'primary (button "Check out" (checkout))))
;;
;; `ask`, `confirm` and `notify` show a dialog from a flow of
;; `(reactive flow)`, and return when it's closed:
;;
;;   (define-flow (checkout)
;;     (when (confirm "Empty the cart?")
;;       (set! count 0)))

(define-library (reactive qt)
  (export define-ui present-ui window column row label button style enabled-when
          bind-slider ask confirm notify)
  (import (scheme base)
          (scheme write)
          (scheme python)
          (only (reactive) watch batch on-dispose call-with-undo-group)
          (only (reactive flow) await)
          (only ocotillo_reactive stylesheet)
          (only weakref ref)
          (only PySide6.QtWidgets
                QApplication QDialog QHBoxLayout QLabel QLineEdit QPushButton
                QVBoxLayout QWidget))
  (begin
    ;; How the widgets are drawn. Each colour that is used is named here,
    ;; so the look is the same whether the system's is light or dark.
    ;;
    ;; `look` is a property that `style` gives a widget. The button of a
    ;; dialog that Enter presses is drawn as a primary one.
    (define theme (stylesheet "widgets.qss"))

    (define styles '(heading caption primary quiet))

    ;; Qt needs an application before the first widget is made, so importing
    ;; this library makes one, unless the program already has. The one made
    ;; here has the theme, over Qt's Fusion style, which draws the same on
    ;; each system. A program's own application is left as the program
    ;; made it.
    (define application
      (let ((running (QApplication.instance)))
        (if (is-a? running QApplication)
            running
            (let ((made (QApplication)))
              (.setStyle made "Fusion")
              (.setStyleSheet made theme)
              made))))

    ;; What `display` writes for `value`, as the `str` that Qt takes.
    (define (text value)
      (let ((port (open-output-string)))
        (display value port)
        (str (get-output-string port))))

    ;; A row or a column has no margin of its own, so that its children
    ;; start where the widgets beside it do.
    (define (stack layout children)
      (let ((widget (QWidget)))
        (.setLayout widget layout)
        (.setContentsMargins layout 0 0 0 0)
        (.setSpacing layout 12)
        (for-each (lambda (child) (.addWidget layout child)) children)
        widget))

    ;; (column child ...) arranges widgets from top to bottom.
    (define (column . children)
      (stack (QVBoxLayout) children))

    ;; (row child ...) arranges widgets from left to right.
    (define (row . children)
      (stack (QHBoxLayout) children))

    ;; A window or a dialog keeps what is in it off its edges, and isn't
    ;; narrower than a short line of text.
    (define (frame! widget)
      (.setContentsMargins (.layout widget) 24 24 24 24)
      (.setMinimumWidth widget 260)
      widget)

    ;; (window title child ...) is a column with a title and a margin, for
    ;; the top of a user interface.
    (define (window title . children)
      (let ((widget (apply column children)))
        (.setWindowTitle widget (text title))
        (frame! widget)))

    ;; Calls `(show widget value)` with the value of `(read)` now, and again
    ;; when it changes, for as long as the widget lasts. Returns the widget.
    ;;
    ;; Qt says when the widget is destroyed, with its window or on its own,
    ;; and the watcher is stopped then. The watcher holds the widget weakly,
    ;; so that one the program drops before placing it is destroyed too.
    (define (follow! widget read show)
      (let* ((held (ref widget))
             (stop (watch (read) (lambda (value) (show (held) value)))))
        ((on-dispose) stop)
        (.connect widget.destroyed (lambda arguments (stop)))
        widget))

    ;; Bind a configured QSlider in both directions. Suppress only our own
    ;; write-back when Qt clamps a value or another subscriber needs its signal.
    (define (bind-slider! slider read write!)
      (let ((gesture #f) (syncing? (make-parameter #f)) (active? #t))
        (follow! slider read
          (lambda (widget value)
            (parameterize ((syncing? #t)) (.setValue widget value))))
        (.connect slider.sliderPressed (lambda () (set! gesture (list 'drag))))
        (.connect slider.sliderReleased (lambda () (set! gesture #f)))
        (.connect slider.valueChanged
          (lambda (value)
            (when (and active? (not (syncing?)))
              (call-with-undo-group gesture (lambda () (write! value))))))
        ((on-dispose) (lambda () (set! active? #f)))
        slider))

    (define-syntax bind-slider
      (syntax-rules ()
        ((_ widget variable)
         (bind-slider! widget (lambda () variable)
                       (lambda (value) (set! variable value))))))

    (define (make-label read)
      (follow! (QLabel) read
               (lambda (widget value) (.setText widget (text value)))))

    (define (enable-by! widget read)
      (follow! widget read
               (lambda (widget value) (.setEnabled widget (if value #t #f)))))

    (define (make-button title act)
      (let ((widget (QPushButton (text title))))
        (.connect widget.clicked (lambda arguments (batch (act))))
        widget))

    ;; (label expression) shows the expression's value as `display` writes
    ;; it, and shows it again when it has changed after an assignment.
    (define-syntax label
      (syntax-rules ()
        ((_ expression)
         (make-label (lambda () expression)))))

    ;; (button title body ...) evaluates the body each time the button is
    ;; clicked. The body is a batch: what it assigns shows up together.
    (define-syntax button
      (syntax-rules ()
        ((_ title body ...)
         (make-button title (lambda () body ...)))))

    ;; (enabled-when expression widget) returns the widget, enabled while
    ;; the expression's value isn't #f and disabled while it is. A disabled
    ;; widget is drawn faint and takes no clicks.
    (define-syntax enabled-when
      (syntax-rules ()
        ((_ expression widget)
         (enable-by! widget (lambda () expression)))))

    ;; (style name widget) returns the widget, drawn in the style of that
    ;; name: `heading` or `caption` for a label, `primary` or `quiet` for a
    ;; button. A style that the widget had before is replaced.
    ;;
    ;; Qt works out how a widget is drawn the first time it's needed, so one
    ;; that has been through that is put through it again.
    (define (style name widget)
      (unless (memq name styles)
        (error "style: not a style of the theme" name))
      (.setProperty widget "look" (text name))
      (let ((drawn-by (.style widget)))
        (.unpolish drawn-by widget)
        (.polish drawn-by widget))
      widget)

    ;; The title of the program's user interface, once `define-ui` has
    ;; shown it. A dialog has the same title.
    (define title-of-ui "")

    ;; A dialog that shows the message over a row of buttons, with `line`
    ;; between them if it's a widget to type on and not #f. The button
    ;; titled `accept` is the one that Enter presses, and it accepts the
    ;; dialog. The one titled `reject`, if that isn't #f, rejects it, as
    ;; closing the dialog does.
    ;;
    ;; The dialog is made of the widgets a window is, so it has the theme
    ;; on every system.
    (define (make-dialog message line accept reject)
      (let* ((dialog (QDialog))
             (layout (QVBoxLayout dialog))
             (buttons (QHBoxLayout))
             (words (QLabel (text message)))
             (accepting (QPushButton (text accept))))
        (.setWindowTitle dialog title-of-ui)
        (.setWordWrap words #t)
        (.addWidget layout words)
        (when line
          (.addWidget layout line))
        (.addStretch buttons)
        (when reject
          (let ((rejecting (QPushButton (text reject))))
            ;; Qt has Enter press the button of a dialog that Tab last
            ;; reached, and the first one before that, leaving out a button
            ;; that says otherwise. This one does, which leaves the other.
            (.setAutoDefault rejecting #f)
            (.connect rejecting.clicked (lambda arguments (.reject dialog)))
            (.addWidget buttons rejecting)))
        (.connect accepting.clicked (lambda arguments (.accept dialog)))
        (.addWidget buttons accepting)
        (.addLayout layout buttons)
        (.setSpacing layout 16)
        (.setSpacing buttons 12)
        (.setFocus (or line accepting))
        (frame! dialog)))

    (define (accepted? dialog)
      (= 1 (.result dialog)))

    ;; Shows the dialog that `(make)` returns, from a flow, and returns
    ;; `(answer dialog)` once it's closed.
    ;;
    ;; Qt's `exec` would wait here with an event loop of its own. This
    ;; shows the dialog and lets the flow wait, so the program gets back to
    ;; the event loop it has, and the flow goes on from the dialog's
    ;; `finished` signal. The dialog is modal: the other windows don't take
    ;; clicks while it's open.
    ;;
    ;; A flow doesn't run in Qt's thread, and a widget can only be made and
    ;; used there. So the dialog is made, shown and read inside `await`,
    ;; which is where the flow's caller, in Qt's thread, takes over.
    ;;
    ;; The procedure connected to `finished` is what holds the dialog while
    ;; it's open. `deleteLater` has Qt delete it once that has returned.
    (define (wait-for make answer)
      (await
        (lambda (resume)
          (let ((dialog (make)))
            (.connect dialog.finished
                      (lambda arguments
                        (.deleteLater dialog)
                        (resume (answer dialog))))
            (.setModal dialog #t)
            (.show dialog)))))

    ;; (ask question) shows the question with a line to type on. It returns
    ;; what was typed, or #f if the dialog was cancelled or closed.
    (define (ask question)
      (wait-for (lambda () (make-dialog question (QLineEdit) "OK" "Cancel"))
                (lambda (dialog)
                  (and (accepted? dialog)
                       (.text (.findChild dialog QLineEdit))))))

    ;; (confirm question) shows the question with Yes and No. It returns #t
    ;; for Yes, and #f for No or if the dialog was closed.
    (define (confirm question)
      (wait-for (lambda () (make-dialog question #f "Yes" "No"))
                accepted?))

    ;; (notify message) shows the message, and returns when it's dismissed.
    (define (notify message)
      (wait-for (lambda () (make-dialog message #f "OK" #f))
                (lambda (dialog) #t)))

    ;; (define-ui widget) is the program's user interface. It shows the
    ;; widget and runs Qt's event loop, and returns when the window is closed.
    (define present-ui
      (make-parameter
        (lambda (widget)
          (.show widget)
          (.exec application))))

    (define (define-ui widget)
      (set! title-of-ui (.windowTitle widget))
      ((present-ui) widget))))
