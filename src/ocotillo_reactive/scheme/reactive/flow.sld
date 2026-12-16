;; Flows: procedures that wait part way.
;;
;;   (define-flow (checkout)
;;     (let ((name (ask "Your name?")))
;;       (when (confirm (string-append "Charge " name "?"))
;;         (set! count 0))))
;;
;; A call of a flow returns when the flow first waits, with the rest of the
;; flow still to come. The flow goes on when its wait is answered, which is
;; how a program that has an event loop to get back to can ask a question
;; and use the answer on the next line.
;;
;; `await` is the one way to wait, and `ask` above is a procedure that calls
;; it. It can be called from the flow's body or from any procedure the body
;; calls.
;;
;; `(leave)` ends the flow it is written in. It is a syntax parameter of
;; SRFI 139 that `define-flow` adjusts for its body, so it means something
;; only there, and anywhere else it's a syntax error.
;;
;; A flow is a coroutine generator of `(srfi 158)`. Ocotillo runs one on a
;; thread of its own that takes turns with the thread that started or
;; resumed it, so what has to happen in that thread is done through `await`.

(define-library (reactive flow)
  (export define-flow await leave)
  (import (scheme base)
          (srfi 139)
          (only (srfi 158) make-coroutine-generator)
          (only (reactive) batch))
  (begin
    ;; Within a flow, the procedure that waits. Outside one, #f.
    (define current-wait (make-parameter #f))

    ;; (await ask) calls `ask` with a procedure of one argument, `resume`,
    ;; and waits. `ask` is called by whoever started or resumed the flow, in
    ;; their thread, and has to see that `resume` is called once: there and
    ;; then, or later. `await` returns the value passed to `resume`. An
    ;; error in `ask` is raised from `await`.
    (define (await ask)
      (let ((wait (current-wait)))
        (unless wait
          (error "await was called outside a flow"))
        (wait ask)))

    ;; Ocotillo installs the current caller's handlers on every resume, so
    ;; even a continuable exception can be answered by that caller. A
    ;; continuation-based generator can restore the starter's handlers
    ;; instead. Let it finish and raise in the current caller in that case.
    (define (make-flow-generator proc)
      (cond-expand
        (ocotillo (make-coroutine-generator proc))
        (else
          (let ((reraise #f))
            (define (run yield)
              (guard (condition
                       (else (set! reraise (lambda () (raise condition)))))
                (proc yield)))
            (define next (make-coroutine-generator run))
            (lambda ()
              (let ((ask (next)))
                (if reraise (reraise) ask)))))))

    ;; Runs `body` as far as its first wait, and from each wait to the next
    ;; as they are answered.
    (define (run-flow! body)
      (let* ((answer #f)
             (failed? #f)
             (asks
               (make-flow-generator
                 (lambda (yield)
                   (define (wait ask)
                     (yield ask)
                     (if failed? (raise answer) answer))
                   (parameterize ((current-wait wait))
                     (body))))))
        ;; The flow runs in a batch. A computed variable that it reads has
        ;; followed its assignments, and the watchers are called at the end
        ;; of the batch, when the flow next waits. So they are called here
        ;; and not in the flow's thread.
        (define (step!)
          (let ((ask (batch (asks))))
            (unless (eof-object? ask)
              (let ((state 'asking))
                (define (settle! value failure?)
                  (when (eq? state 'answered)
                    (error "a flow's wait was answered twice"))
                  (let ((waited? (eq? state 'waiting)))
                    (set! state 'answered)
                    (set! answer value)
                    (set! failed? failure?)
                    (when waited? (step!))))
                (guard (condition
                         ((eq? state 'asking) (settle! condition #t)))
                  (ask (lambda (value) (settle! value #f))))
                (if (eq? state 'answered)
                    (step!)
                    (set! state 'waiting))))))
        (step!)))

    ;; A flow that another flow starts is started by whoever runs that one,
    ;; so that both ask in the same thread.
    (define (start-flow! body)
      (if (current-wait)
          (await (lambda (resume) (resume (run-flow! body))))
          (run-flow! body)))

    ;; (leave) ends the flow whose body it's written in.
    (define-syntax-parameter leave
      (syntax-rules ()
        ((_ . _) (syntax-error "leave used outside a flow"))))

    ;; (define-flow (name formal ...) body ...) defines a procedure that
    ;; starts the body as a flow. A call returns when the flow first waits,
    ;; or when it ends without waiting.
    (define-syntax define-flow
      (syntax-rules ()
        ((_ (name . formals) body ...)
         (define (name . formals)
           (start-flow!
             (lambda ()
               (call-with-current-continuation
                 (lambda (end)
                   (syntax-parameterize ((leave (syntax-rules () ((_) (end #f)))))
                     body ...)))))))))))
