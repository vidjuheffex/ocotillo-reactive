;; Each live revision owns its stylesheet dependencies. Ordinary applications
;; just read the files once, without monitoring them for changes.
(define-library (reactive qt stylesheets)
  (export qss current-sheets watch-sheet! sheet-reader refresh-sheets!)
  (import (scheme base) (ocotillo python)
          (only (reactive core) define-reactive make-history current-history forget-history batch)
          (only ocotillo_reactive_qt qss_directory))
  (begin
    (define current-sheets (make-parameter #f))
    (define watch-sheet! (make-parameter (lambda (path) #f)))

    ;; Later evaluations (for example after toggling a theme) run outside
    ;; the parameterization that built the view.
    (define (sheet-reader read)
      (let ((files (current-sheets)) (register! (watch-sheet!)))
        (if files
            (lambda ()
              (parameterize ((current-sheets files) (watch-sheet! register!))
                (read)))
            read)))

    ;; Capture the caller's directory here so a property defined in a library
    ;; resolves against that library, even when used by a different program.
    (define-syntax qss
      (syntax-rules ()
        ((_ first rest ...)
         (read-sheets (qss_directory) (list first rest ...)))))

    (define (read-file path)
      (.read_text path "utf-8"))

    ;; Saving a file must never turn into an undo step in the user's document.
    (define sheet-history (make-history))
    (define (live-file path)
      ;; Register the dependency before raising a read error. A later save
      ;; can then repair a missing file, even after a reactive path change.
      (define-reactive content
        (guard (e (else (lambda () (raise e)))) (read-file path)))
      (cons (lambda () (if (procedure? content) (content) content))
            (lambda (text) (set! content text))))

    (define (sheet-text path)
      (let ((files (current-sheets)))
        (if files
            (begin
              (unless (dict-exists? files path)
                ((watch-sheet!) path)
                (parameterize ((current-history sheet-history))
                  (dict-set! files path (live-file path))))
              ((car (dict-ref files path))))
            (read-file path))))

    (define (read-sheets directory names)
      (let ((texts (map (lambda (name)
                          (sheet-text (.resolve (.joinpath directory (str name)))))
                        names)))
        (.join "\n" (list->python-list texts))))

    (define (refresh-sheets! files)
      ;; Read everything before changing anything. A missing or unreadable
      ;; file must leave all previously displayed sheets in place.
      (let ((updates (map (lambda (path)
                            (cons (cdr (dict-ref files path)) (read-file path)))
                          (dict-keys files))))
        (unless (null? updates)
          (batch (for-each (lambda (entry) ((car entry) (cdr entry))) updates))
          (forget-history sheet-history))))))
