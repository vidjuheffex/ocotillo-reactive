;; Reactive variables.
;;
;; A reactive variable is one whose assignments are noticed, and a computed
;; variable is one whose value is an expression's:
;;
;;   (define-reactive count 0)
;;   (define-reactive price 12.50)
;;   (define-computed total (* count price))
;;
;;   (set! count 3)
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

(define-library (reactive)
  (export define-reactive define-reactive-once define-computed watch batch
          retain-cell binding-module on-dispose call-with-undo-group
          make-history current-history history-can-undo? history-can-redo?
          undo redo can-undo? can-redo? forget-history)
  (import (scheme base)
          (only ocotillo.lang.core declaration-module)
          (srfi 211 explicit-renaming)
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
      (expression cell-expression)
      (stale? cell-stale? set-cell-stale!)
      (failed? cell-failed? set-cell-failed!)
      (sources cell-sources set-cell-sources!)
      (dependents cell-dependents set-cell-dependents!))

    (define (reactive-cell value)
      (make-cell value #f #f #f '() '() (current-history)))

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

    (define (forget-sources! cell)
      (for-each (lambda (source)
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
          (set-cell-sources! reader (cons cell (cell-sources reader)))
          (set-cell-dependents! cell (cons reader (cell-dependents cell)))))
      (when (or (cell-stale? cell) (cell-failed? cell))
        (evaluate! cell))
      (cell-value cell))

    (define (mark-dependents! cell)
      (for-each (lambda (dependent)
                  (unless (cell-stale? dependent)
                    (set-cell-stale! dependent #t)
                    (mark-dependents! dependent)))
                (cell-dependents cell)))

    ;; Gives a cell a value. If it's a different one, what follows from the
    ;; cell is out of date.
    (define (assign! cell value)
      (let ((same? (equal? value (cell-value cell))))
        (set-cell-value! cell value)
        (unless same?
          (mark-dependents! cell)
          (set! changed? #t))))

    ;; Assigns a reactive variable's cell. The value it had is noted in the
    ;; step under way, unless the step has an earlier one.
    (define (cell-set! cell value)
      (let* ((history (cell-history cell)) (step (history-step history)))
        (when (null? step)
          (set! pending (cons history pending)))
        (unless (assq cell step)
          (set-history-step! history (cons (cons cell (cell-value cell)) step))))
      (assign! cell value)
      (update!))

    ;; Calls the watchers and then ends the step, unless a batch, an update
    ;; or an evaluation is under way, at whose end this is called again. A
    ;; watcher may assign a reactive variable, and the end of a step changes
    ;; whether there's one to undo, so this repeats until nothing is left
    ;; of either.
    (define (update!)
      (unless (busy?)
        (parameterize ((busy? #t))
          (let settle ()
            (cond (changed?
                   (set! changed? #f)
                   (for-each (lambda (watcher) (watcher)) watchers)
                   (settle))
                  ((pair? pending)
                   (end-step! (car pending))
                   (settle)))))))

    ;; Undo.
    ;;
    ;; A step is the assignments from one update to the next: a single
    ;; assignment, or those of a batch, with what the watchers assigned for
    ;; them. It is kept as a list with a pair for each cell, of the cell and
    ;; the value to give it. `undo-steps` has the steps that can be undone,
    ;; the last first, with the values the cells had before each. For
    ;; `redo-steps` they are the values the cells had after it.
    ;;
    ;; The steps hold their cells and values, so only the last `step-limit`
    ;; are kept. Undoing a step assigns its cells and nothing else: what the
    ;; program did besides isn't taken back.
    (define-record-type history
      (%make-history step undo redo group undoable redoable)
      history?
      (step history-step set-history-step!)
      (undo history-undo set-history-undo!)
      (redo history-redo set-history-redo!)
      (group history-group set-history-group!)
      (undoable history-undoable)
      (redoable history-redoable))

    (define (make-history)
      (define (flag) (make-cell #f #f #f #f '() '() #f))
      (%make-history '() '() '() #f (flag) (flag)))
    (define current-history (make-parameter (make-history)))
    ;; Only histories with unfinished assignments need settling after a batch.
    (define pending '())
    (define step-limit 100)

    ;; Adjacent updates made with the same token share a history entry.
    ;; Watchers still run after each update, even across Qt event callbacks.
    (define undo-group (make-parameter #f))
    (define (call-with-undo-group token thunk)
      (parameterize ((undo-group token)) (thunk)))

    ;; Whether there's a step to undo, and one to redo. They are cells so
    ;; that an expression which reads one is evaluated again when it changes.
    (define (note-steps! h)
      (assign! (history-undoable h) (pair? (history-undo h)))
      (assign! (history-redoable h) (pair? (history-redo h))))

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

    ;; Ends the step under way. If it changed a cell it can be undone from
    ;; now on, and what was undone before it can't be redone.
    (define (end-step! h)
      (let ((changes (changes-made (history-step h))))
        (set-history-step! h '())
        (set! pending (without h pending))
        (when (pair? changes)
          (if (and (history-group h) (eq? (history-group h) (undo-group)) (pair? (history-undo h)))
              (let* ((original (car (history-undo h)))
                     (added (filter-new-changes changes original))
                     (merged (changes-made (append original added))))
                (set-history-undo! h (if (null? merged) (cdr (history-undo h))
                                     (cons merged (cdr (history-undo h)))))
                (when (null? merged) (set-history-group! h #f)))
              (begin
                (set-history-undo! h (first-of step-limit (cons changes (history-undo h))))
                (set-history-group! h (undo-group))))
          (set-history-redo! h '())
          (note-steps! h))))

    ;; Gives each cell the value it's listed with, and returns the changes
    ;; that take that back.
    (define (make-changes! changes)
      (map (lambda (change)
             (let* ((cell (car change))
                    (taken (cell-value cell)))
               (assign! cell (cdr change))
               (cons cell taken)))
           changes))

    ;; (undo) takes back the last step that hasn't been undone: each
    ;; variable assigned in it has the value it had before. Without such a
    ;; step it does nothing. In a batch, what the batch has assigned so far
    ;; is the last step.
    (define (undo . histories)
      (let ((h (if (null? histories) (current-history) (car histories))))
        (end-step! h)
        (set-history-group! h #f)
        (when (pair? (history-undo h))
          (let ((changes (car (history-undo h))))
            (set-history-undo! h (cdr (history-undo h)))
            (set-history-redo! h (cons (make-changes! changes) (history-redo h)))
            (note-steps! h)
            (update!)))))

    ;; (redo) makes the step that was last undone again. Without one it
    ;; does nothing, and there is none once a variable has been assigned
    ;; after the undo.
    (define (redo . histories)
      (let ((h (if (null? histories) (current-history) (car histories))))
        (end-step! h)
        (set-history-group! h #f)
        (when (pair? (history-redo h))
          (let ((changes (car (history-redo h))))
            (set-history-redo! h (cdr (history-redo h)))
            (set-history-undo! h (cons (make-changes! changes) (history-undo h)))
            (note-steps! h)
            (update!)))))

    ;; (forget-history) leaves nothing to undo or redo, also of what a batch
    ;; that is under way has assigned. The variables keep their values.
    (define (forget-history . histories)
      (let ((h (if (null? histories) (current-history) (car histories))))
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
    (define (history-can-undo? h) (cell-ref (history-undoable h)))
    (define (history-can-redo? h) (cell-ref (history-redoable h)))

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
             (seen (cell-ref cell))
             (stopped? #f))
        (define (check!)
          (unless stopped?
            (let ((value (cell-ref cell)))
              (unless (equal? value seen)
                (set! seen value)
                (react value)))))
        (react seen)
        (set! watchers (append watchers (list check!)))
        (lambda ()
          (set! stopped? #t)
          (forget-sources! cell)
          (set! watchers (without check! watchers)))))

    ;; A live host supplies storage for a module binding across evaluations.
    (define retain-cell (make-parameter (lambda (name make) (make))))
    ;; Available to the host while it retains a cell; preserves the existing
    ;; two-argument retain-cell hook. The initializer can be any procedure.
    (define binding-module (make-parameter #f))
    (define on-dispose (make-parameter (lambda (stop) #f)))

    ;; Ask Ocotillo at the defining macro's use site, before expanding the
    ;; initializer into a thunk. A local definition has no module owner.
    (define-syntax define-reactive
      (er-macro-transformer
        (lambda (form rename compare)
          (cons (rename 'define-reactive-in) (cons (declaration-module) (cdr form))))))

    (define-syntax define-reactive-in
      (syntax-rules ()
        ((_ owner name value)
         (begin
           (define cell (if owner
                            (parameterize ((binding-module owner))
                              ((retain-cell) 'name (lambda () (reactive-cell value))))
                            (reactive-cell value)))
           (define-syntax name
             (identifier-syntax
               (_ (cell-ref cell))
               ((set! _ new-value) (cell-set! cell new-value))))))))

    ;; Compatibility spelling for programs written before automatic retention.
    (define-syntax define-reactive-once
      (syntax-rules ()
        ((_ name value) (define-reactive name value))))

    ;; (define-computed name expression) defines a variable whose value is
    ;; the expression's. The expression is evaluated when the variable is
    ;; read, if it hasn't been since a reactive variable it used was
    ;; assigned. The variable can't be assigned.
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

    ;; (watch expression procedure) calls the procedure with the
    ;; expression's value now, and again each time the value has changed
    ;; after an assignment. It returns a procedure of no arguments that
    ;; stops the watcher.
    (define-syntax watch
      (syntax-rules ()
        ((_ expression procedure)
         (watch! (lambda () expression) procedure))))

    ;; (batch body ...) evaluates the body and calls the watchers once at
    ;; the end, in place of after each assignment. A computed variable read
    ;; in the body has followed the assignments before the read.
    (define-syntax batch
      (syntax-rules ()
        ((_ body ...)
         (call-in-batch (lambda () body ...)))))))
