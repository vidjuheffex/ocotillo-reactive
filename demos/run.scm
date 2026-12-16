;; Resolve demo paths relative to this script so it also runs from demos/.
(import (scheme base) (scheme process-context) (scheme write)
        (only builtins str)
        (only (ocotillo python) list->python-list)
        (only os execv)
        (only sys executable)
        (only os.path dirname join)
        (only ocotillo run)
        (only (reactive qt live) launch))

(define (usage)
  (display "Usage: ocotillo demos/run.scm {cart|cues|dinner|mixer} [--dev] [ARG ...]\n       ocotillo demos/run.scm embedded-mixer [--dev]\n"
           (current-error-port))
  (exit 2))

(let* ((argv (command-line))
       (directory (dirname (str (car argv))))
       (args (cdr argv)))
  (when (null? args) (usage))
  (let ((name (car args)) (rest (cdr args)))
    (cond
      ((equal? name "embedded-mixer")
       (unless (or (null? rest) (equal? rest '("--dev"))) (usage))
       ;; The embedded demo owns QApplication in Python, so pass --dev on to its host.
       (execv executable
              (list->python-list (append (list executable (join directory "embedded_mixer.py")) (map str rest)))))
      ((member name '("cart" "cues" "dinner" "mixer"))
       (let ((path (join directory (str (string-append name ".scm")))))
         (if (and (pair? rest) (equal? (car rest) "--dev"))
             (exit (apply launch path (cdr rest)))
             (run path (list->vector (map str rest))))))
      (else (usage)))))
