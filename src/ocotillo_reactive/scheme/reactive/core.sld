;; Reactive variables.
;;
;; A reactive variable is one whose assignments are noticed, and a computed
;; variable is one whose value is an expression's:
;;
;;   (define-reactive count 0)
;;   (define-reactive price 12.50)
;;   (define-computed total (* count price))
;;
;;   (undoable (set! count 3))
;;   total                               ; => 37.5
;;
;; Each is a keyword and not a variable. `count` written alone stands for
;; reading a cell that holds its value, and `(set! count 3)` for assigning
;; the cell, which is what `identifier-syntax` of SRFI 211 is for. So a
;; program reads and assigns one as it does any variable, with the `set!` of
;; `(scheme base)`, and the library sees each read and each assignment.
;;
;; A read during the evaluation of an expression is noted: the expression
;; used that variable. An assignment marks what used the variable, and what
;; used that, as out of date. A computed variable that is out of date is
;; evaluated again when it's next read.
;;
;; An assignment is also noted with the value the variable had, so the
;; library can take it back:
;;
;;   (undo)
;;   count                               ; => 0
;;   (redo)
;;   count                               ; => 3

(define-library (reactive core)
  (cond-expand
    ((library (reactive revision))
     (export %begin-revision! %replace-expression! %computed-cell %read-only
             %match-history! %detach! %check-cell! %validate-cell!))
    (else))
  (export define-cell-binding reactive-cell transient-cell
          define-reactive define-reactive-once define-computed watch batch undoable
          on-dispose call-with-undo-group
          make-history current-history history-can-undo? history-can-redo?
          history-limit history-undo-count history-redo-count history-undo-label history-redo-label
          begin-edit! update-edit! commit-edit! cancel-edit! edit-active? call-with-edit
          undo redo can-undo? can-redo? forget-history)
  (import (scheme base)
          (srfi 211 identifier-syntax))
  (begin
    ;; A cell holds the value of a reactive variable, of a computed variable
    ;; or of a watcher's expression. The first has no expression. `sources`
    ;; are the cells that the expression read when it was last evaluated,
    ;; and `dependents` the cells whose expressions read this one.
    ;;
    ;; `stale?` is whether a source has been assigned since the expression
    ;; was last evaluated, and `failed?` whether that evaluation raised an
    ;; error in place of returning a value. Either way the next read
    ;; evaluates it. A stale cell's dependents are stale too.
    (define-record-type cell
      (make-cell value expression stale? failed? sources dependents history)
      cell?
      (history cell-history)
      (value cell-value set-cell-value!)
      (expression cell-expression set-expression!)
      (stale? cell-stale? set-cell-stale!)
      (failed? cell-failed? set-cell-failed!)
      (sources cell-sources set-cell-sources!)
      (dependents cell-dependents set-cell-dependents!))

    (define (reactive-cell value)
      (make-cell value #f #f #f '() '() (canonical (current-history))))

    ;; Status changes from external work must not create undo steps.
    (define (transient-cell value)
      (make-cell value #f #f #f '() '() #f))

    ;; The expression is a procedure of no arguments. It isn't called until
    ;; the cell is read.
    (define (computed-cell expression)
      (make-cell #f expression #t #f '() '() #f))

    ;; The cell whose expression is being evaluated, or #f.
    (define evaluating (make-parameter #f))

    ;; True during a batch, an update and an evaluation. The watchers
    ;; aren't called for an assignment made then until it ends.
    (define busy? (make-parameter #f))

    ;; Whether a reactive variable has changed since the watchers were last
    ;; called.
    (define changed? #f)

    ;; The watchers, in the order the program made them. Each is a procedure
    ;; of no arguments that reacts if its value has changed.
    (define watchers '())

    (define (without item items)
      (cond ((null? items) '())
            ((eq? item (car items)) (cdr items))
            (else (cons (car items) (without item (cdr items))))))

    ;; Private development transaction. Lists of edges and history entries
    ;; are persistent, so the first mutation only needs a shallow snapshot.
    (define journal #f)
    (define (save-cell! c)
      (unless (assq c (vector-ref journal 0))
        (let ((value (cell-value c)) (expression (cell-expression c))
              (stale (cell-stale? c)) (failed (cell-failed? c))
              (sources (cell-sources c)) (dependents (cell-dependents c)))
          (vector-set! journal 0
            (cons (cons c (lambda ()
                            (set-cell-value! c value)
                            (set-expression! c expression)
                            (set-cell-stale! c stale)
                            (set-cell-failed! c failed)
                            (set-cell-sources! c sources)
                            (set-cell-dependents! c dependents)))
                  (vector-ref journal 0))))))

    (define (forget-sources! cell)
      (when journal (save-cell! cell))
      (for-each (lambda (source)
                  (when journal (save-cell! source))
                  (set-cell-dependents! source (without cell (cell-dependents source))))
                (cell-sources cell))
      (set-cell-sources! cell '()))

    ;; Evaluates the cell's expression, noting the cells it reads. An
    ;; expression may assign a reactive variable, so this ends as a batch
    ;; does.
    (define (evaluate! cell)
      (forget-sources! cell)
      (set-cell-stale! cell #f)
      (set-cell-failed! cell #t)
      (set-cell-value! cell
                       (parameterize ((evaluating cell) (busy? #t))
                         ((cell-expression cell))))
      (set-cell-failed! cell #f)
      (update!))

    ;; The cell's value. The expression that is being evaluated, if one is,
    ;; depends on the cell from now on.
    (define (cell-ref cell)
      (let ((reader (evaluating)))
        (when (and reader (not (memq cell (cell-sources reader))))
          (when journal (save-cell! reader) (save-cell! cell))
          (set-cell-sources! reader (cons cell (cell-sources reader)))
          (set-cell-dependents! cell (cons reader (cell-dependents cell)))))
      (when (or (cell-stale? cell) (cell-failed? cell))
        (evaluate! cell))
      (cell-value cell))

    (define (mark-dependents! cell)
      (for-each (lambda (dependent)
                  (unless (cell-stale? dependent)
                    (when journal (save-cell! dependent))
                    (set-cell-stale! dependent #t)
                    (mark-dependents! dependent)))
                (cell-dependents cell)))

    ;; Gives a cell a value. If it's a different one, what follows from the
    ;; cell is out of date.
    (define (assign! cell value)
      (when journal (save-cell! cell))
      (let ((same? (equal? value (cell-value cell))))
        (set-cell-value! cell value)
        (unless same?
          (mark-dependents! cell)
          (set! changed? #t))
        (not same?)))

    ;; Capture the first value per cell, independently of watcher scheduling.
    (define (cell-set! cell value)
      (let ((old (cell-value cell)) (h (canonical (cell-history cell))))
        (when (and (assign! cell value) h (or (recording?) (active-edit h)))
          (when journal (save-history! h))
          (let ((step (history-step h)))
            (when (and (null? step) (not (active-edit h)))
              (set! pending (cons h pending)))
            (unless (assq cell step)
              (set-history-step! h (cons (cons cell old) step))))))
      (update!))

    (define (update!)
      (unless (or journal (busy?))
        (parameterize ((busy? #t))
          (let settle ()
            (when changed?
              (set! changed? #f)
              (for-each (lambda (watcher) (watcher)) watchers)
              (settle))))))

    ;; Each stack entry pairs an optional label with its cell changes.
    (define-record-type history
      (%make-history step undo redo group limit active counts labels origin)
      history?
      (step history-step set-history-step!)
      (undo history-undo set-history-undo!)
      (redo history-redo set-history-redo!)
      (group history-group set-history-group!)
      (limit step-limit)
      (active active-edit set-active-edit!)
      (counts counts)
      (labels labels)
      (origin origin set-origin!))

    (define-record-type limit-option
      (limit-option-of n) limit-option? (n limit-value))

    (define (history-limit n)
      (unless (and (exact-integer? n) (positive? n)) (error "expected positive history limit"))
      (limit-option-of n))

    (define (make-history . options)
      (unless (or (null? options)
                  (and (null? (cdr options)) (limit-option? (car options))))
        (error "expected one history-limit option"))
      (%make-history '() '() '() #f
        (if (null? options) 100 (limit-value (car options))) #f
        (transient-cell '(0 . 0)) (transient-cell '(#f . #f)) #f))
    (define current-history (make-parameter (make-history)))
    (define pending '())
    (define recording? (make-parameter #f))

    (define (canonical h) (if (and (history? h) (origin h)) (origin h) h))

    (define (save-history! h)
      (unless (assq h (vector-ref journal 0))
        (when (active-edit h) (error "reload during an open edit"))
        (let ((step (history-step h)) (undo (history-undo h))
              (redo (history-redo h)) (group (history-group h)))
          (vector-set! journal 0
            (cons (cons h (lambda ()
                            (set-history-step! h step)
                            (set-history-undo! h undo)
                            (set-history-redo! h redo)
                            (set-history-group! h group)
                            (set-active-edit! h #f)))
                  (vector-ref journal 0))))))

    (define (%check-cell! c)
      (when (cell-history c) (save-history! (canonical (cell-history c)))))

    ;; A recreated document adopts the stack of its first retained cell.
    ;; Reject ambiguous ownership instead of combining independent stacks.
    (define (%match-history! c fresh?)
      (let ((old (canonical (cell-history c))) (new (current-history)))
        (unless (eq? old (canonical new))
          (unless (and fresh? old new (not (origin new))
                       (= (step-limit old) (step-limit new))
                       (null? (history-undo new)) (null? (history-redo new))
                       (not (active-edit new)))
            (error "incompatible retained history"))
          (set-origin! new old))))

    ;; Validate observed expressions while the host can still reject the
    ;; revision. Preserve lazy evaluation for unused declarations.
    (define (%validate-cell! c)
      (when (and (cell-expression c) (pair? (cell-dependents c)))
        (cell-ref c)))

    (define %computed-cell computed-cell)
    (define %detach! forget-sources!)
    (define (%replace-expression! cell expression)
      (forget-sources! cell)
      (set-expression! cell expression)
      (set-cell-stale! cell #t)
      (mark-dependents! cell)
      (set! changed? #t))

    (define (%begin-revision! rollback! commit! discard publish)
      (when (or journal (busy?) (recording?)) (error "busy reactive engine"))
      (let ((before changed?) (steps pending) (previous watchers)
            (document-before (current-history))
            ;; Ocotillo restores global bindings before invoking rollback.
            (saved (vector '())))
        (rollback!
          (lambda ()
            (set! journal saved)
            (dynamic-wind
              (lambda () #f)
              discard
              (lambda ()
                (for-each (lambda (entry) ((cdr entry))) (vector-ref saved 0))
                (current-history document-before)
                (set! watchers previous)
                (set! pending steps)
                (set! changed? before)
                (set! journal #f)))))
        (commit!
          (lambda ()
            (dynamic-wind
              (lambda () #f)
              publish
              (lambda () (set! journal #f) (update!)))))
        (set! journal saved)))

    ;; Nested commands share the outer boundary. Close the step even on
    ;; exceptional exits so a later command cannot inherit earlier writes.
    (define (call-with-undo-group token thunk)
      (if (recording?)
          (thunk)
          (dynamic-wind
            (lambda () #f)
            (lambda () (parameterize ((recording? #t)) (thunk)))
            (lambda ()
              (for-each (lambda (h) (finish-step! h token)) pending)
              (update!)))))

    ;;> Record synchronous changes as one undo step without delaying watchers.
    (define-syntax undoable
      (syntax-rules ()
        ((_ body ...) (call-with-undo-group #f (lambda () body ...)))))

    (define (note-steps! h)
      (define (top stack) (and (pair? stack) (caar stack)))
      (assign! (counts h) (cons (length (history-undo h)) (length (history-redo h))))
      (assign! (labels h) (cons (top (history-undo h)) (top (history-redo h)))))

    (define (first-of count items)
      (if (or (= count 0) (null? items))
          '()
          (cons (car items) (first-of (- count 1) (cdr items)))))

    ;; Those of `changes` whose cell has another value than the one listed.
    (define (changes-made changes)
      (cond ((null? changes) '())
            ((equal? (cdar changes) (cell-value (caar changes)))
             (changes-made (cdr changes)))
            (else (cons (car changes) (changes-made (cdr changes))))))

    (define (filter-new-changes changes original)
      (cond ((null? changes) '())
            ((assq (caar changes) original) (filter-new-changes (cdr changes) original))
            (else (cons (car changes) (filter-new-changes (cdr changes) original)))))

    (define (merge-changes original changes)
      (changes-made (append original (filter-new-changes changes original))))

    ;; Only a changed outer commit can evict a step or invalidate redo.
    (define (record-step! h changes token label)
      (when (pair? changes)
        (let ((past (history-undo h)))
          (if (and token (eq? (history-group h) token) (pair? past))
              (let ((merged (merge-changes (cdar past) changes)))
                (set-history-undo! h (if (null? merged) (cdr past)
                                         (cons (cons label merged) (cdr past))))
                (when (null? merged) (set-history-group! h #f)))
              (begin
                (set-history-undo! h (first-of (step-limit h) (cons (cons label changes) past)))
                (set-history-group! h token))))
        (set-history-redo! h '())
        (note-steps! h)))

    (define-record-type edit
      (new-edit history parent label changes open?) edit?
      (history document) (parent parent-edit) (label edit-label)
      (changes originals set-originals!) (open? edit-active? set-edit-active!))

    (define (end-step! h) (finish-step! h #f))

    (define (finish-step! h token)
      (when journal (save-history! h))
      (let ((changes (changes-made (history-step h)))
            (edit (active-edit h)))
        (set-history-step! h '())
        (set! pending (without h pending))
        (if edit
            (set-originals! edit (merge-changes (originals edit) changes))
            (record-step! h changes token #f))))

    ;; Gives each cell the value it's listed with, and returns the changes
    ;; that take that back.
    (define (make-changes! changes)
      (map (lambda (change)
             (let* ((cell (car change))
                    (taken (cell-value cell)))
               (assign! cell (cdr change))
               (cons cell taken)))
           changes))

    ;;> Start a document edit, optionally naming its eventual undo step.
    (define (begin-edit! h . label)
      (set! h (canonical h))
      (unless (or (null? label) (and (null? (cdr label)) (string? (car label))))
        (error "expected an optional edit label"))
      (end-step! h)
      (let ((edit (new-edit h (active-edit h) (and (pair? label) (car label)) '() #t)))
        (set-active-edit! h edit)
        edit))

    (define (check-edit! edit)
      (unless (and (edit-active? edit) (eq? edit (active-edit (document edit))))
        (error "expected the innermost open edit")))

    (define (finish! edit save?)
      (check-edit! edit)
      (let ((h (document edit)) (parent (parent-edit edit)))
        (end-step! h)
        (set-active-edit! h parent)
        (set-edit-active! edit #f)
        (let ((changes (originals edit)))
          (set-originals! edit '())
          (cond ((not save?) (make-changes! changes))
                (parent (set-originals! parent (merge-changes (originals parent) changes)))
                (else (record-step! h changes #f (edit-label edit)))))
        (update!)))

    (define (commit-edit! edit) (finish! edit #t))
    (define (cancel-edit! edit) (finish! edit #f))

    ;; Unwind children without publishing any intermediate restored state.
    (define (abort-through! edit)
      (let ((h (document edit)))
        (parameterize ((busy? #t))
          (let loop ()
            (when (edit-active? edit)
              (cancel-edit! (active-edit h))
              (loop))))
        (update!)))

    ;;> Publish one coherent preview. An exception cancels this edit.
    (define (update-edit! edit thunk)
      (check-edit! edit)
      (guard (e (else (abort-through! edit) (raise e)))
        (call-in-batch thunk)))

    ;;> Commit a synchronous command or restore its document on failure.
    (define (call-with-edit h thunk . label)
      (let* ((edit (apply begin-edit! h label))
             (result (update-edit! edit thunk)))
        (commit-edit! edit)
        result))

    (define (replay! h backward?)
      (set! h (canonical h))
      (if (active-edit h)
          (let root ((edit (active-edit h)))
            (if (parent-edit edit) (root (parent-edit edit)) (abort-through! edit)))
          (begin
            (end-step! h)
            (set-history-group! h #f)
            (let ((from (if backward? (history-undo h) (history-redo h)))
                  (to (if backward? (history-redo h) (history-undo h))))
              (when (pair? from)
                (let ((reverse-step (cons (caar from) (make-changes! (cdar from)))))
                  ((if backward? set-history-undo! set-history-redo!) h (cdr from))
                  ((if backward? set-history-redo! set-history-undo!) h (cons reverse-step to)))
                (note-steps! h)
                (update!))))))

    (define (undo . histories)
      (replay! (if (null? histories) (current-history) (car histories)) #t))
    (define (redo . histories)
      (replay! (if (null? histories) (current-history) (car histories)) #f))

    ;; (forget-history) leaves nothing to undo or redo, also of what a batch
    ;; that is under way has assigned. The variables keep their values.
    (define (forget-history . histories)
      (let ((h (canonical (if (null? histories) (current-history) (car histories)))))
        (when journal (save-history! h))
        (let discard ((edit (active-edit h)))
          (when edit
            (set-edit-active! edit #f)
            (set-originals! edit '())
            (discard (parent-edit edit))))
        (set-active-edit! h #f)
        (set-history-group! h #f)
        (set-history-step! h '())
        (set! pending (without h pending))
        (set-history-undo! h '())
        (set-history-redo! h '())
        (note-steps! h)
        (update!)))

    ;; `can-undo?` is whether `(undo)` has a step to take back, and
    ;; `can-redo?` whether `(redo)` has one to make again. Each is read as a
    ;; computed variable is, and followed as one.
    (define (history-undo-count h) (car (cell-ref (counts (canonical h)))))
    (define (history-redo-count h) (cdr (cell-ref (counts (canonical h)))))
    (define (history-undo-label h) (car (cell-ref (labels (canonical h)))))
    (define (history-redo-label h) (cdr (cell-ref (labels (canonical h)))))
    (define (history-can-undo? h) (positive? (history-undo-count h)))
    (define (history-can-redo? h) (positive? (history-redo-count h)))

    (define-syntax can-undo?
      (identifier-syntax (history-can-undo? (current-history))))

    (define-syntax can-redo?
      (identifier-syntax (history-can-redo? (current-history))))

    (define (call-in-batch thunk)
      (let ((result (parameterize ((busy? #t)) (thunk))))
        (update!)
        result))

    ;; Calls `react` with the value of `expression` now, and again when it
    ;; differs from the value `react` last got. Returns the procedure that
    ;; stops it. An update that is under way calls the watchers it started
    ;; with, so a stopped one also has to refuse.
    (define (watch! expression react)
      (let* ((cell (computed-cell expression))
             (seen #f)
             (initial? (if journal #t #f))
             (stopped? #f))
        (define (check!)
          (unless stopped?
            (let ((value (cell-ref cell)))
              (when (or initial? (not (equal? value seen)))
                (set! initial? #f)
                (set! seen value)
                (react value)))))
        (define (stop!)
          (unless stopped?
            ;; An explicit stop during validation must also be reversible.
            (when journal
              (vector-set! journal 0
                (cons (cons stop! (lambda () (set! stopped? #f)))
                      (vector-ref journal 0))))
            (set! stopped? #t)
            (forget-sources! cell)
            (set! watchers (without check! watchers))))
        (guard (e (else (stop!) (raise e)))
          ;; The initial read belongs to this watcher. A surrounding
          ;; computation must not subscribe to it or to its callback.
          (parameterize ((evaluating #f))
            (set! seen (cell-ref cell))
            (if initial? (set! changed? #t) (react seen)))
          (set! watchers (append watchers (list check!)))
          ((on-dispose) stop!)
          stop!)))

    (define on-dispose (make-parameter (lambda (stop) #f)))

    ;;> Bind \var{name} to a reactive variable initialized with \var{value}.
    ;;> Assign with \code{set!} to notify dependents.
    (define-syntax define-reactive
      (syntax-rules ()
        ((_ name value) (define-cell-binding name (reactive-cell value)))))

    (define-syntax define-cell-binding
      (syntax-rules ()
        ((_ name initializer)
         (begin
           (define cell initializer)
           (define-syntax name
             (identifier-syntax
               (_ (cell-ref cell))
               ((set! _ new-value) (cell-set! cell new-value))))))))

    ;; Compatibility spelling for programs written before automatic retention.
    (define-syntax define-reactive-once
      (syntax-rules ()
        ((_ name value) (define-reactive name value))))

    (define-syntax %read-only
      (syntax-rules ()
        ((_ name initializer)
         (begin
           (define cell initializer)
           (define-syntax name (identifier-syntax (cell-ref cell)))))))

    ;;> Bind \var{name} to a read-only computed value. The next read
    ;;> reevaluates \var{expression} after a dependency changes.
    (define-syntax define-computed
      (syntax-rules ()
        ((_ name expression)
         (begin
           (define cell
             (let ((made (computed-cell (lambda () expression))))
               ((on-dispose) (lambda () (forget-sources! made)))
               made))
           (define-syntax name
             (identifier-syntax (cell-ref cell)))))))

    ;;> Call \var{procedure} with the current value of \var{expression}
    ;;> and again when it changes. Call the returned procedure with no
    ;;> arguments to stop watching.
    (define-syntax watch
      (syntax-rules ()
        ((_ expression procedure)
         (watch! (lambda () expression) procedure))))

    ;;> Defer \ref{watch} callbacks until the body finishes. Computed
    ;;> values read inside the body reflect earlier assignments.
    (define-syntax batch
      (syntax-rules ()
        ((_ body ...)
         (call-in-batch (lambda () body ...)))))))
