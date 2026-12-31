;; A shopping cart: a total that follows a count and a price, a checkout
;; that asks before it charges, and an Undo.
;;
;;   uv run ocotillo demos/run.scm cart

(import (scheme base)
        (reactive)
        (reactive flow)
        (reactive qt)
        (only builtins format))

(define-reactive count 0)
(define-reactive price 12.50)

(define-computed total
  (* count price))

;; 37.5 as "$37.50", with Python's `format`.
(define (money amount)
  (string-append "$" (format amount ".2f")))

;; Canceling either prompt leaves the cart intact. Confirming clears the
;; cart and its undo history so Undo cannot reopen a completed checkout.
(define-flow (checkout)
  (let ((name (or (ask "Your name?") (leave))))
    (unless (confirm (string-append "Charge " name " " (money total) "?"))
      (leave))
    (set! count 0)
    (forget-history)
    (notify (string-append "Thanks, " name "!"))))

(define requires-items (properties (enabled (> count 0))))
(define primary (properties (class "primary")))
(define quiet (properties (class "quiet")))

(application
  (properties
    (style "Fusion")
    (styleSheet (qss "styles/default.qss")))
  (window "Shopping Cart"
    (label (money total) (properties (class "heading")))
    (label (string-append (number->string count) " × " (money price))
      (properties (class "caption")))
    (row
      (button "−" (properties requires-items)
        (on clicked () (undoable (set! count (- count 1)))))
      (button "+" (on clicked () (undoable (set! count (+ count 1))))))
    (button "Check out"
      (properties primary requires-items)
      (on clicked () (checkout)))
    (row
      (button "Undo" (properties quiet (enabled can-undo?))
        (on clicked () (undo)))
      (button "Redo" (properties quiet (enabled can-redo?))
        (on clicked () (redo))))))
