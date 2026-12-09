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

(define-ui
  (window "Shopping Cart"
    (style 'heading (label (money total)))
    (style 'caption (label (string-append (number->string count) " × " (money price))))
    (row (enabled-when (> count 0) (button "−" (set! count (- count 1))))
         (button "+" (set! count (+ count 1))))
    (enabled-when (> count 0)
      (style 'primary (button "Check out" (checkout))))
    (row (enabled-when can-undo? (style 'quiet (button "Undo" (undo))))
         (enabled-when can-redo? (style 'quiet (button "Redo" (redo)))))))
