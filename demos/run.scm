;; Select a demo from this directory. Only this entry point interprets --dev.
(import (scheme base) (scheme process-context) (scheme write)
        (only builtins str)
        (only os.path dirname join)
        (only ocotillo run)
        (only (reactive qt live) launch))

(define (usage)
  (display "Usage: ocotillo demos/run.scm {cart|cues|mixer} [--dev] [ARG ...]\n"
           (current-error-port))
  (exit 2))

(let ((args (cdr (command-line))))
  (unless (and (pair? args) (member (car args) '("cart" "cues" "mixer")))
    (usage))
  (let ((path (join (dirname (str (car (command-line))))
                    (str (string-append (car args) ".scm"))))
        (rest (cdr args)))
    (if (and (pair? rest) (equal? (car rest) "--dev"))
        (exit (apply launch path (cdr rest)))
        (run path (list->vector (map str rest))))))
