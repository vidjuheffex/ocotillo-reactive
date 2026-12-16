;; Qt-thread delivery of independent futures. Workers must use plain data only.
(define-library (reactive qt async)
  (export make-background-runner background-close! await-background)
  (import (scheme base) (ocotillo python)
          (only (reactive) on-dispose)
          (rename (only (reactive flow) await) (await flow-await))
          (only (ocotillo futures) spawn future? future-on-ready! touch)
          (only PySide6.QtCore QCoreApplication QThread QTimer))
  (begin
    (define-record-type <background-runner>
      (%runner app open job)
      runner?
      (app runner-app)
      (open runner-open? runner-open-set!)
      (job runner-job runner-job-set!))

    ;; Forget the continuation even if notification is already queued in Qt.
    ;; Withdrawing a registration never cancels the computation.
    (define (background-close! runner)
      (let ((job (runner-job runner)))
        (runner-open-set! runner #f)
        (runner-job-set! runner #f)
        (when job ((cdr job)))))

    (define (make-background-runner owner)
      (let ((app (QCoreApplication.instance)))
        (unless (and (equal? (QThread.currentThread) (.thread owner))
                     (equal? (QThread.currentThread) (.thread app)))
          (error "make-background-runner: construct on the Qt application thread"))
        (let ((runner (%runner app #t #f)))
          (.connect owner.destroyed (lambda args (background-close! runner)))
          ((on-dispose) (lambda () (background-close! runner)))
          runner)))

    (define (deliver! runner ready)
      (let ((job (runner-job runner)))
        (when job
          ;; A resumed flow may immediately submit its next job. Retrieve
          ;; inside the flow so its guard sees the original worker exception.
          (runner-job-set! runner #f)
          ((car job) (lambda () (touch ready))))))

    (define (await-background runner work)
      ((flow-await
         (lambda (resume)
           (unless (runner-open? runner)
             (error "await-background: runner is closed"))
           (unless (equal? (QThread.currentThread) (.thread (runner-app runner)))
             (error "await-background: start or resume the flow on the Qt thread"))
           (when (runner-job runner)
             (error "await-background: runner already has an outstanding job"))
           (let ((app (runner-app runner))
                 (future (if (future? work) work (spawn work))))
             (define (notify ready)
               ;; Always queue to the application thread, even for late
               ;; registration. Only that thread reads or mutates runner state.
               (QTimer.singleShot 0 app (lambda () (deliver! runner ready))))
             ;; Registering alone leaves lazy futures dormant. A zero-timeout
             ;; demand starts them without waiting or bypassing executor bounds.
             (when (future? work) (touch future 0 (lambda () #f)))
             (runner-job-set! runner (cons resume (future-on-ready! future notify))))))))))
