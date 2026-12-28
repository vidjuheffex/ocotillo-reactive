(define-library (reactive qt scheduler)
  (export make-qt-handler)
  (import (scheme base) (ocotillo python)
          (only (ocotillo scheduler) make-scheduler)
          (only ocotillo.scheduler ScheduledHandler)
          (only PySide6.QtCore QCoreApplication QTimer Qt)
          (only time monotonic))
  (begin
    ;; Qt accepts signed 32-bit milliseconds. Split longer waits and
    ;; recheck the deadline before delivering the callback.
    (define (call-later seconds callback)
      (let ((timer (QTimer)) (deadline (+ (monotonic) seconds)))
        (define (arm remaining)
          (.start timer (max 1 (exact (ceiling (* 1000 (min remaining 2000000)))))))
        (.setSingleShot timer #t)
        (.setTimerType timer Qt.TimerType.PreciseTimer)
        (.connect timer.timeout
          (lambda ()
            (let ((remaining (- deadline (monotonic))))
              (if (positive? remaining) (arm remaining) (callback)))))
        (arm seconds)
        (lambda ()
          (.stop timer)
          (.deleteLater timer))))

    ;; Capture the application on the GUI thread. The context overload
    ;; posts to that thread even when a worker completes the future.
    (define (make-qt-handler owner run-batch)
      (let* ((app (QCoreApplication.instance))
             (post (lambda (callback) (QTimer.singleShot 0 app callback)))
             (scheduler (make-scheduler post post call-later))
             (slot (call/kw ScheduledHandler scheduler
                            (batch run-batch worker-producers #t))))
        (.connect owner.destroyed slot.close)
        slot))))
