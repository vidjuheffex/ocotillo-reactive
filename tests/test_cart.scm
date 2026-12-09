;; cart.scm, run as it is and clicked.
;;
;;   QT_QPA_PLATFORM=offscreen uv run ocotillo tests/test_cart.scm

(import (scheme base)
        (scheme load)
        (scheme process-context)
        (scheme python)
        (srfi 64)
        (reactive)
        (reactive qt)
        (only PySide6.QtCore QTimer)
        (only PySide6.QtWidgets
              QApplication QDialog QLabel QLineEdit QPushButton QWidget))

(test-begin "cart")

;; The dialog that is open, whether one is, what it says, and its button
;; of this title.
(define (dialog) (QApplication.activeModalWidget))
(define (dialog-open?) (is-a? (dialog) QDialog))
(define (message) (.text (.findChild (dialog) QLabel)))
(define (button-of widget title)
  (let loop ((buttons (vector->list (.findChildren widget QPushButton))))
    (if (equal? title (.text (car buttons)))
        (car buttons)
        (loop (cdr buttons)))))
(define (press! title) (.click (button-of (dialog) title)))
(define (give-name! name)
  (.setText (.findChild (dialog) QLineEdit) name)
  (press! "OK"))

;; `define-ui` returns when the window is closed, so the cart is used from
;; a timer that goes off once Qt's event loop runs. However that ends, the
;; windows are closed from a second timer, once Qt has been back to its
;; event loop. Qt reports an error in a timer's procedure and goes on, so
;; the first one says when it got to its end.
(define used-to-the-end? #f)

(define (leave-cart)
  (test-equal "the dialogs are deleted once they're closed" 1
    (vector-length (QApplication.topLevelWidgets)))
  (QApplication.closeAllWindows))

(define (use-cart)
  (dynamic-wind
    (lambda () #f)
    (lambda ()
      (let* ((window (vector-ref (QApplication.topLevelWidgets) 0))
             (labels (.findChildren window QLabel))
             (total (vector-ref labels 0))
             (items (vector-ref labels 1))
             (less (button-of window "−"))
             (more (button-of window "+"))
             (checkout (button-of window "Check out"))
             (undo (button-of window "Undo"))
             (redo (button-of window "Redo")))
        (define (enabled)
          (let loop ((buttons (list less more checkout undo redo)))
            (cond ((null? buttons) '())
                  ((.isEnabled (car buttons)) (cons (.text (car buttons)) (loop (cdr buttons))))
                  (else (loop (cdr buttons))))))
        (test-assert "the window is shown" (.isVisible window))
        (test-equal "the window has the cart's title" "Shopping Cart" (.windowTitle window))
        (test-equal "the total starts at nothing" "$0.00" (.text total))
        (test-equal "under it is the count and the price" "0 × $12.50" (.text items))
        (test-equal "an empty cart can only be added to" '("+") (enabled))
        (.click more)
        (.click more)
        (test-equal "+ adds one at the price" '("$25.00" "2 × $12.50")
          (list (.text total) (.text items)))
        (test-equal "which can be taken away, checked out or undone"
          '("−" "+" "Check out" "Undo") (enabled))
        (.click less)
        (test-equal "− takes one away" "$12.50" (.text total))

        (.click undo)
        (test-equal "Undo takes back the last click" "$25.00" (.text total))
        (test-equal "which can then be redone" '("−" "+" "Check out" "Undo" "Redo") (enabled))
        (.click undo)
        (.click undo)
        (test-equal "Undo goes back to the empty cart" "$0.00" (.text total))
        (test-equal "where there's nothing left to undo" '("+" "Redo") (enabled))
        (.click redo)
        (.click redo)
        (.click redo)
        (test-equal "Redo makes each click again" "$12.50" (.text total))
        (test-equal "and then has none left" '("−" "+" "Check out" "Undo") (enabled))

        (.click checkout)
        (test-equal "Check out asks for a name" "Your name?" (message))
        (test-equal "in a dialog with the cart's title" "Shopping Cart"
          (.windowTitle (dialog)))
        (press! "Cancel")
        (test-assert "a cancelled name ends the checkout" (not (dialog-open?)))

        (.click checkout)
        (give-name! "Ada")
        (test-equal "a name brings up the charge" "Charge Ada $12.50?" (message))
        (press! "No")
        (test-assert "No ends the checkout" (not (dialog-open?)))
        (test-equal "and leaves the cart as it was" "$12.50" (.text total))
        (test-equal "with its clicks still to undo" '("−" "+" "Check out" "Undo") (enabled))

        (.click checkout)
        (give-name! "Ada")
        (press! "Yes")
        (test-equal "Yes says thanks" "Thanks, Ada!" (message))
        (test-equal "with the cart empty behind it" "$0.00" (.text total))
        (test-equal "and nothing to undo, since the charge was made" '("+") (enabled))
        (press! "OK")
        (test-assert "and that ends the checkout" (not (dialog-open?)))
        (set! used-to-the-end? #t)))
    (lambda () (QTimer.singleShot 0 leave-cart))))

(QTimer.singleShot 0 use-cart)
(load "src/ocotillo_reactive/demos/cart.scm")

(test-assert "the cart was used to the end" used-to-the-end?)

;; The cart's variables are this program's, since `load` defines them here.
(test-equal "the count is what the checkout left" 0 count)
(test-equal "the total follows it" 0.0 total)

(test-end "cart")
(exit (test-exit-code (test-runner-current)))
