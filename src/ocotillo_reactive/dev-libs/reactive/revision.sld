;; Host-only library. One scope owns a set of declarations reloaded together.
(define-library (reactive revision)
  (export make-revision-scope call-with-revision stage-revision! dispose-revision-scope!
          revision-computed revision-history)
  (import (scheme base) (ocotillo reload) (reactive retention) (reactive core))
  (begin
    (define-record-type scope
      (make-scope entries stops) scope?
      (entries entries set-entries!)
      (stops stops set-stops!))
    (define (make-revision-scope) (make-scope '() '()))
    (define (run-stops! stops) (for-each (lambda (stop) (stop)) stops))
    (define (dispose-revision-scope! scope)
      (run-stops! (stops scope))
      (for-each (lambda (entry) (%detach! (cdr entry))) (entries scope))
      (set-entries! scope '())
      (set-stops! scope '()))

    (define retain-computed (make-parameter #f))
    (define register-history (make-parameter #f))
    (define (revision-history . options)
      (let ((h (apply make-history options)))
        (when (register-history) ((register-history) h))
        h))

    (define (revision-computed owner name expression)
      (if (and owner (retain-computed))
          ((retain-computed) owner name expression)
          (let ((cell (%computed-cell expression)))
            ((on-dispose) (lambda () (%detach! cell)))
            cell)))

    (define (call-with-revision scope thunk)
      (call-with-reload-transaction (lambda () (stage-revision! scope thunk))))

    ;; Hosts already inside an Ocotillo transaction must use its boundary.
    (define (stage-revision! scope thunk)
      (let ((next '()) (cleanup '()) (fresh '()))
        (define (remember key cell)
          (set! next (cons (cons key cell) next))
          cell)
        (define (retain name make)
          (let* ((key (list (binding-module) name 'state))
                 (old (assoc key (entries scope))))
            (when old (%match-history! (cdr old) (memq (current-history) fresh)))
            (remember key (if old (cdr old) (make)))))
        (define (computed owner name expression)
          (let* ((key (list owner name 'computed))
                 (old (assoc key (entries scope))))
            (when old (%replace-expression! (cdr old) expression))
            (remember key (if old (cdr old) (%computed-cell expression)))))
        (define (publish)
          (run-stops! (stops scope))
          (for-each (lambda (entry)
                      (unless (assoc (car entry) next) (%detach! (cdr entry))))
                    (entries scope))
          (set-entries! scope next)
          (set-stops! scope cleanup))
        (%begin-revision! reload-on-rollback! reload-on-commit!
                          (lambda () (run-stops! cleanup)) publish)
        (for-each (lambda (entry) (%check-cell! (cdr entry))) (entries scope))
        (parameterize ((retain-cell retain)
                       (retain-computed computed)
                       (register-history (lambda (h) (set! fresh (cons h fresh))))
                       (on-dispose (lambda (stop) (set! cleanup (cons stop cleanup)))))
          (call-with-values thunk
            (lambda results
              (for-each (lambda (entry) (%validate-cell! (cdr entry))) next)
              (apply values results))))))))
