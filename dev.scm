;; Run a reactive Qt program with live source updates.
(import (scheme base) (scheme process-context) (scheme write) (only (reactive qt live) launch))

(let ((args (cdr (command-line))))
  (when (null? args)
    (display "Usage: ocotillo dev.scm PROGRAM.scm [ARG ...]\n" (current-error-port))
    (exit 2))
  (exit (apply launch args)))
