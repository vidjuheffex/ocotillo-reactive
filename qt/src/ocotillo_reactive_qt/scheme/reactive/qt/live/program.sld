;; Ocotillo owns Scheme revisions. The Qt host owns widgets, retained cells
;; and stylesheet watches, which commit only after the new view validates.
(define-library (reactive qt live program)
  (export open-program open-panel-program program-name rebuild! dispose-program!
          watch-paths core-changed? build-error restart call-with-revision)
  (import (scheme base) (ocotillo python)
          (only (scheme list) find)
          (only (reactive core) on-dispose)
          (only (reactive retention) retain-cell binding-module)
          (only (reactive qt stylesheets) current-sheets watch-sheet! refresh-sheets!)
          (only (reactive qt live settings) current-settings present-ui)
          (only pathlib Path)
          (only ocotillo Session)
          (only ocotillo_reactive LIVE_DIR)
          (only importlib import_module)
          (only traceback print_exception))
  (begin
    (define-record-type program
      (make-program path core initial session scope loaded cells cleanup error sheets missing settings)
      program?
      (path path-of) (core core-of) (initial initial-source) (session session-of)
      (scope scope-of) (loaded loaded? set-loaded!) (cells cells-of set-cells!)
      (cleanup cleanup-of set-cleanup!) (error build-error set-error!)
      (sheets sheets-of set-sheets!) (missing missing-of set-missing!)
      (settings settings-of))

    (define (open-program file . args)
      (let* ((p (open-panel-program file)) (path (path-of p)) (sys (import_module "sys")))
        (attribute-set! sys "argv" (list->python-list (cons (str path) (map str args))))
        (.insert sys.path 0 (str path.parent))
        p))

    (define (open-panel-program file . supplied)
      (let* ((path (.resolve (Path (str file))))
             (session (if (pair? supplied) (car supplied)
                          (call/kw Session (library-path (make-tuple LIVE_DIR) import-base #f)))))
        ;; The standalone launcher and its panel have separate Scheme
        ;; environments. Use the panel's own parameters for every build.
        (call/kw session.load
          (source "(import (scheme base) (reactive) (reactive qt)
                           (only (reactive qt live program) call-with-revision))"
           filename path))
        (let ((core (find (lambda (source) (.match source "reactive/core.sld"))
                          (tuple->list (.dependencies session)))))
          (make-program path core (and core (.read_bytes core)) session
                        (item-ref session "call-with-revision") #f (make-dict)
                        '() "" #f '() (make-dict)))))

    (define (restart)
      (let ((sys (import_module "sys")) (os (import_module "os")))
        (.execv os sys.executable
                (list->python-list (cons sys.executable (cdr (python-list->list sys.orig_argv)))))))

    (define (program-name p) (attribute-ref (path-of p) "name"))
    (define (core-changed? p)
      (let ((core (core-of p)))
        (and core (or (not (.exists core)) (not (equal? (.read_bytes core) (initial-source p)))))))

    (define (watch-paths p)
      (let ((paths '()))
        (for-each
          (lambda (file)
            (let ancestor ((dir file.parent))
              (if (or (.is_dir dir) (equal? dir dir.parent))
                  (unless (member (str dir) paths) (set! paths (cons (str dir) paths)))
                  (ancestor dir.parent)))
            (when (.exists file) (set! paths (cons (str file) paths))))
          (append (tuple->list (.dependencies (session-of p)))
                  (if (loaded? p) '() (list (path-of p)))
                  (if (sheets-of p) (dict-keys (sheets-of p)) '()) (missing-of p)))
        paths))

    (define (dispose-program! p)
      (let ((cleanup (cleanup-of p)))
        (set-cleanup! p '())
        (for-each (lambda (stop) (stop)) cleanup)))

    ;; This procedure runs in the panel session, including when the caller
    ;; is a standalone Scheme host with a different set of library instances.
    (define (call-with-revision retain dispose present sheets watch settings build)
      (parameterize ((retain-cell (lambda (name make) (retain (binding-module) name make)))
                     (on-dispose dispose) (present-ui present)
                     (current-sheets sheets) (watch-sheet! watch) (current-settings settings))
        (build refresh-sheets!)))

    (define (rebuild! p resolve . reset)
      (let* ((session (session-of p))
             (reset-panel? (and (pair? reset) (car reset)))
             (cells (dict-copy (cells-of p))) (sheets (make-dict))
             (cleanup '()) (views '()) (result #f))
        (define (retain owner name make)
          (let* ((previous (dict-ref/default (cells-of p) owner #f))
                 (key (str name))
                 (cell (if (and previous (dict-exists? previous key)
                                (not (and reset-panel? (equal? owner "__main__"))))
                           (dict-ref previous key) (make))))
            ;; Only libraries that actually run register a new set of cells.
            (when (or (not (dict-exists? cells owner)) (eq? previous (dict-ref cells owner)))
              (dict-set! cells owner (make-dict)))
            (dict-set! (dict-ref cells owner) key cell)
            cell))
        (define (validate candidate)
          (set! result (resolve candidate views)))
        (define (build refresh!)
          (if (loaded? p)
              ;; A factory can fail on first load before any view is installed.
              ;; Retry it even if only a missing QSS file has appeared.
              (or (call/kw session.reload
                    (force (or reset-panel? (not (sheets-of p))) validate validate))
                  (begin (refresh! (sheets-of p)) #f))
              (begin
                ;; A failed first load may have evaluated some definitions.
                (unless (equal? (build-error p) "")
                  (call/kw session.reload (force #t)))
                (.load session (path-of p))
                (set-loaded! p #t)
                (validate session)
                #t)))
        (guard (e (else
                    (set-missing! p (dict-keys sheets))
                    (for-each (lambda (stop) (stop)) cleanup)
                    (for-each (lambda (view) (.deleteLater view)) views)
                    (set-error! p (str (string-append (class-name (object-class e)) ": " (str e))))
                    (print_exception e)
                    #f))
          (when (dict-exists? cells "__main__") (dict-delete! cells "__main__"))
          ;; Existing cells must never cross a replacement of their engine.
          (unless (core-changed? p)
            (when ((scope-of p) retain (lambda (stop) (set! cleanup (cons stop cleanup)))
                    (lambda (view) (set! views (cons view views)))
                    sheets (watch-sheet!) (settings-of p) build)
              (dispose-program! p)
              (set-cells! p cells)
              (set-cleanup! p cleanup)
              (set-sheets! p sheets))
            (set-error! p "")
            (set-missing! p '()))
          result)))))
