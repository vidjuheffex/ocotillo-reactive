(import (scheme base) (scheme process-context) (ocotillo python)
        (srfi 64) (reactive) (reactive qt)
        (only PySide6.QtTest QTest)
        (only time monotonic)
        (rename (only builtins eval) (eval python-eval)))

(test-begin "qt-worker-start")

;; Each suite runs in a separate process. Keep this as the first async job
;; so an idle worker cannot bypass Thread.start.
(define start-result 'waiting)
(define start-button
  (button "Start"
    (on clicked ()
      (guard (problem (else (set! start-result 'failed)))
        (set! start-result (await (async #f)))))))
(define patcher (python-eval "__import__('unittest.mock', fromlist=['patch']).patch('threading.Thread.start', side_effect=RuntimeError('start failed'))"))
(define thread-start-mock (.start patcher))
(dynamic-wind (lambda () #f) (lambda () (.click start-button)) (lambda () (.stop patcher)))
(.assert_called_once thread-start-mock)
(test-eq "thread start failure reaches the handler" 'failed start-result)
(.click start-button)
(let ((deadline (+ (monotonic) 5)))
  (let loop ()
    (unless (or (eq? start-result #f) (> (monotonic) deadline))
      (QTest.qWait 10)
      (loop))))
(test-eq "retry can deliver false" #f start-result)

(test-end "qt-worker-start")
(exit (test-exit-code (test-runner-current)))
