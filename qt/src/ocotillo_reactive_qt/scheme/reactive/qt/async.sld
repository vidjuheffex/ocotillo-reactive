;; Qt-thread delivery of independent futures. Workers must use plain data only.
(define-library (reactive qt async)
  (export make-background-runner background-close! await-background)
  (import (scheme base) (ocotillo python)
          (only (reactive) on-dispose)
          (rename (only (reactive flow) await) (await flow-await))
          (rename (only (ocotillo futures) spawn future-ready? touch)
                  (spawn future-spawn) (touch future-result))
          (only PySide6.QtCore QCoreApplication QThread QTimer))
  (begin
    (define-record-type <background-runner>
      (%runner timer open job)
      runner?
      (timer runner-timer)
      (open runner-open? runner-open-set!)
      (job runner-job runner-job-set!))

    ;; No join or cancellation: forget the continuation and let the independent
    ;; future finish. In particular, a closed runner never resumes a flow.
    (define (background-close! runner)
      (when (runner-open? runner)
        (runner-open-set! runner #f)
        (runner-job-set! runner #f)
        (.stop (runner-timer runner))
        (.deleteLater (runner-timer runner))))

    ;; Capture failure as an outcome procedure, not an exception raised by a
    ;; Qt timer. Calling the outcome after flow-await raises inside the flow.
    (define (outcome future)
      (guard (condition (else (lambda () (raise condition))))
        (let ((value (future-result future))) (lambda () value))))

    (define (poll! runner)
      (let ((job (runner-job runner)))
        (when (and (runner-open? runner) job
                   (future-ready? (car job)))
          (.stop (runner-timer runner))
          (runner-job-set! runner #f)
          ;; Clear before delivery: the resumed flow may immediately await
          ;; another job. Never catch errors from resume and settle it twice.
          ((cdr job) (outcome (car job))))))

    (define (make-background-runner owner)
      (unless (and (equal? (QThread.currentThread) (.thread owner))
                   (equal? (QThread.currentThread)
                           (.thread (QCoreApplication.instance))))
        (error "make-background-runner: construct on the Qt application thread"))
      (let* ((timer (QTimer owner)) (runner (%runner timer #t #f)))
        (.setInterval timer 5)
        (.connect timer.timeout (lambda () (poll! runner)))
        (.connect owner.destroyed (lambda args (background-close! runner)))
        ;; Registration must happen now, in the view's construction scope.
        ((on-dispose) (lambda () (background-close! runner)))
        runner))

    ;; Flow-only; thunk returns exactly one value, including #f. Only the
    ;; setup below touches runner/Qt state; the worker executes just thunk.
    (define (await-background runner thunk)
      ((flow-await
         (lambda (resume)
           (unless (runner-open? runner)
             (error "await-background: runner is closed"))
           (unless (equal? (QThread.currentThread)
                           (.thread (runner-timer runner)))
             (error "await-background: start or resume the flow on the Qt thread"))
           (when (runner-job runner)
             (error "await-background: runner already has an outstanding job"))
           (guard (condition
                    (else
                      (runner-job-set! runner #f)
                      (.stop (runner-timer runner))
                      (raise condition)))
             (runner-job-set! runner (cons (future-spawn thunk) resume))
             (.start (runner-timer runner)))))))))
