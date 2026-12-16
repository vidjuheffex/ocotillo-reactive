;; Ocotillo reports macro expansion errors as Python SyntaxError objects.
(import (scheme base)
        (scheme eval)
        (scheme process-context)
        (ocotillo python)
        (srfi 64)
        (only builtins SyntaxError))

(test-begin "syntax")

(define (syntax-error-of form)
  (guard (condition ((is-a? condition SyntaxError) (str condition)))
    (eval form library-user)
    #f))

;; What isn't an expression
(define library-user (environment '(scheme base) '(reactive) '(reactive flow)))
(eval '(begin (define-reactive base 1)
              (define-computed derived (+ base 1)))
      library-user)
(test-equal "a program that uses the variables compiles" #f
  (syntax-error-of '(begin (set! base 2) derived)))
(test-equal "assigning a computed variable is a syntax error"
  "set!: derived is a syntax keyword"
  (syntax-error-of '(set! derived 5)))
(test-equal "and so is assigning whether there's a step to undo"
  "set!: can-undo? is a syntax keyword"
  (syntax-error-of '(set! can-undo? #t)))

;; `leave` belongs to the flow it's written in, and is no procedure.
(test-equal "a flow that leaves compiles" #f
  (syntax-error-of '(define-flow (leaves) (leave))))
(test-equal "leave is a syntax error outside a flow" "leave used outside a flow"
  (syntax-error-of '(leave)))
(test-equal "also in a procedure that a flow calls" "leave used outside a flow"
  (syntax-error-of '(begin (define (helper) (leave))
                           (define-flow (calls-helper) (helper)))))

(test-end "syntax")
(exit (test-exit-code (test-runner-current)))
