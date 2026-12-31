;;> Reactive results of asynchronous reads. The loader reads dependencies
;;> synchronously and returns an Ocotillo future.
(define-library (reactive resource)
  (export define-resource loading? failed? resource-value resource-error
          resource-status refresh! cancel! dispose-resource! resource-cancel-hook
          define-mutation pending? mutation-status mutation-value mutation-error
          retry! dispose-mutation!)
  (import (scheme base) (scheme cxr) (ocotillo futures)
          (only (reactive core) define-cell-binding transient-cell)
          (only (reactive) watch batch on-dispose))
  (begin
    ;;> During a load, a procedure accepting a zero-argument transport
    ;;> cancellation callback. Outside a load the value is false.
    (define resource-cancel-hook (make-parameter #f))

    (define-record-type resource
      (make-resource read reload cancel dispose)
      resource?
      (read resource-read)
      (reload retry)
      (cancel interrupt)
      (dispose release))

    ;;> Return loading, ready, failed, cancelled or disposed.
    (define (resource-status r) (car ((resource-read r))))
    ;;> True while waiting for the current request.
    (define (loading? r) (eq? 'loading (resource-status r)))
    ;;> True if the most recent request failed.
    (define (failed? r)
      (eq? 'failed (if (resource? r) (resource-status r) (mutation-status r))))
    ;;> Read the most recent successful result, initially false.
    (define (resource-value r) (cadr ((resource-read r))))
    ;;> Read the current failure reason, or false.
    (define (resource-error r) (caddr ((resource-read r))))
    ;;> Retry using the current dependencies.
    (define (refresh! r) ((retry r)))
    ;;> Stop this request. The next dependency change starts another.
    (define (cancel! r) ((interrupt r)))
    ;;> Stop tracking dependencies and release outstanding work permanently.
    (define (dispose-resource! r) ((release r)))

    ;; Callable mutations expose their controls through a private token. No
    ;; global registry retains a component after it leaves the page.
    (define controls (list 'mutation))
    (define (mutation-state m) ((car (m controls))))
    ;;> Read idle, pending, ready, failed, conflict or disposed.
    (define (mutation-status m) (car (mutation-state m)))
    ;;> True while a write is in flight.
    (define (pending? m) (eq? (mutation-status m) 'pending))
    ;;> Read the most recent successful result.
    (define (mutation-value m) (cadr (mutation-state m)))
    ;;> Read the current write failure, or false.
    (define (mutation-error m) (caddr (mutation-state m)))
    ;;> Retry a failed write with the latest requested arguments.
    (define (retry! m) ((cadr (m controls))))
    ;;> Stop observing a mutation. A dispatched server write can still finish.
    (define (dispose-mutation! m) ((caddr (m controls))))

    (define (make-mutation send snapshots? initial optimistic invalidate!)
      (define-cell-binding state (transient-cell (list 'idle #f #f)))
      (define saved initial)
      (define latest #f)
      (define withdraw #f)
      (define closed? #f)
      (define conflict? #f)
      (define result #f)
      (define (publish! status reason)
        (set! state (list status result reason)))
      (define (submit! args)
        (define rollback #f)
        (define (failure! reason)
          (set! withdraw #f)
          (batch
            (when rollback (rollback))
            (publish! 'failed reason)))
        (define (success! value)
          (set! withdraw #f)
          (cond
            ((and snapshots? (not value))
             (set! conflict? #t)
             (publish! 'conflict #f))
            (else
             (set! result value)
             (when snapshots? (set! saved (car args)))
             (if (and snapshots? (not (equal? args latest)))
                 (submit! latest)
                 (begin (publish! 'ready #f) (invalidate!))))))
        (define (finish! job)
          (unless closed?
            (let ((outcome (guard (e (else (cons #f e))) (cons #t (await job)))))
              (if (car outcome) (success! (cdr outcome)) (failure! (cdr outcome))))))
        (guard (e (else (failure! e)))
          (when optimistic
            (let ((undo! (apply optimistic args)))
              (unless (procedure? undo!) (error "mutation: expected a rollback procedure"))
              (set! rollback undo!)))
          (let ((job (if snapshots? (send saved (car args)) (apply send args))))
            (unless (future? job) (error "mutation: expected a future"))
            (set! withdraw (future-on-ready! (async (await job)) finish!))
            (publish! 'pending #f))))
      (define (retry-failed!)
        (when (eq? (car state) 'failed) (submit! latest)))
      (define (dispose!)
        (unless closed?
          (set! closed? #t)
          (when withdraw (withdraw))
          (set! withdraw #f)
          (publish! 'disposed #f)))
      (define (invoke . args)
        (cond
          ((and (pair? args) (eq? (car args) controls))
           (list (lambda () state) retry-failed! dispose!))
          (closed? (error "mutation: disposed"))
          ((and snapshots? (not (= (length args) 1))) (error "mutation: expected one snapshot"))
          (conflict? #f)
          ((and withdraw (not snapshots?)) (error "mutation: already pending"))
          (else
           (set! latest args)
           (unless withdraw
             (if (and snapshots? (equal? (car args) saved))
                 (publish! 'ready #f)
                 (submit! args))))))
      ((on-dispose) dispose!)
      invoke)

    ;;> Define a callable future-backed write. An optimistic procedure returns
    ;;> a rollback thunk. Snapshot writes serialize and coalesce replacements.
    (define-syntax define-mutation
      (syntax-rules (snapshot optimistic invalidate)
        ((_ name send (snapshot initial))
         (define name (make-mutation send #t initial #f (lambda () #f))))
        ((_ name send (optimistic apply!) (invalidate target ...))
         (define name (make-mutation send #f #f apply!
                        (lambda () (refresh! target) ... #f))))
        ((_ name send (optimistic apply!))
         (define-mutation name send (optimistic apply!) (invalidate)))
        ((_ name send (invalidate target ...))
         (define-mutation name send (optimistic #f) (invalidate target ...)))
        ((_ name send)
         (define-mutation name send (invalidate)))))

    (define (start-resource load)
      (define-cell-binding state (transient-cell (list 'loading #f #f)))
      (define-cell-binding revision (transient-cell 0))
      (define last-value #f)
      (define current #f)
      (define closed? #f)
      (define stop! #f)
      (define (withdraw!)
        (let ((cancel current))
          (set! current #f)
          (when cancel (cancel))))
      (define (request)
        ;; Snapshot dependencies before crossing an async boundary.
        (define aborts '())
        (define (register! abort) (set! aborts (cons abort aborts)))
        (define (abort!) (for-each (lambda (abort) (abort)) aborts))
        (guard (reason (else (list revision #f reason abort!)))
          (let ((job (parameterize ((resource-cancel-hook register!)) (load))))
            (unless (future? job) (error "define-resource: expected a future"))
            (list revision job #f abort!))))
      (define (begin! spec)
        (define job (cadr spec))
        (define abort! (car (cdddr spec)))
        (define detach #f)
        (define (cancel-current!) (when detach (detach)) (abort!))
        (define (complete! done)
          (when (eq? current cancel-current!)
            (let ((result (guard (reason (else (list 'failed last-value reason)))
                            (list 'ready (await done) #f))))
              (when (eq? current cancel-current!)
                (set! current #f)
                (set! last-value (cadr result))
                (set! state result)))))
        (withdraw!)
        (cond
          (closed? (abort!))
          (job
           (set! current cancel-current!)
           ;; Awaiting in an eager task also starts lazy futures.
           (set! detach (future-on-ready! (async (await job)) complete!))
           (set! state (list 'loading last-value #f)))
          (else (abort!) (set! state (list 'failed last-value (caddr spec))))))
      (define (cancel!)
        (when current
          (withdraw!)
          (set! state (list 'cancelled last-value #f))))
      (define (dispose!)
        (unless closed?
          (set! closed? #t)
          (stop!)
          (withdraw!)
          (set! state (list 'disposed last-value #f))))
      (define (reload!)
        (unless closed? (set! revision (+ revision 1))))
      (set! stop! (watch (request) begin!))
      ((on-dispose) dispose!)
      (make-resource (lambda () state) reload! cancel! dispose!))

    ;;> Start a future-returning expression now and whenever its inputs change.
    (define-syntax define-resource
      (syntax-rules ()
        ((_ name expression)
         (define name (start-resource (lambda () expression))))))))
