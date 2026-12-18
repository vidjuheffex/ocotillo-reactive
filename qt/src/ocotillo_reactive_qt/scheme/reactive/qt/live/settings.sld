;; A candidate and the visible revision briefly share the same QApplication.
;; On failure the candidate is disposed. On success the previous revision is
;; disposed. Only the newest remaining writer should control each setting.
(define-library (reactive qt live settings)
  (export current-settings scoped-writer present-ui)
  (import (scheme base) (ocotillo python)
          (only PySide6.QtWidgets QApplication)
          (only (scheme list) filter)
          (only (reactive core) on-dispose))
  (begin
    (define current-settings (make-parameter #f))

    ;; Keep the presentation hook stable when (reactive qt) itself reloads.
    (define present-ui
      (make-parameter
        (lambda (widget)
          (.show widget)
          (.exec (QApplication.instance)))))

    (define (scoped-writer key target read write!)
      (let ((settings (current-settings)))
        (if (not settings)
            write!
            (let ((value (read target)))
              (define (restore!) (write! target value))
              (unless (dict-exists? settings key)
                (let ((initial value))
                  (dict-set! settings key (list (lambda () (write! target initial))))))
              (dict-set! settings key (cons restore! (dict-ref settings key)))
              ((on-dispose)
                (lambda ()
                  (let* ((writers (dict-ref settings key))
                         (remaining (filter (lambda (w) (not (eq? w restore!))) writers)))
                    (dict-set! settings key remaining)
                    (when (eq? (car writers) restore!)
                      ((car remaining)))
                    (when (null? (cdr remaining)) (dict-delete! settings key)))))
              (lambda (app next)
                (write! app next)
                (set! value next))))))))
