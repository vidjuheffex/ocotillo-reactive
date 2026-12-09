;; Development entry point for programs that present a Qt window.
(define-library (reactive qt live)
  (export launch)
  (import (only ocotillo_reactive.live launch)))
