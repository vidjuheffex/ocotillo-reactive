;;> Bind browser element properties to reactive expressions on Ocotillo's
;;> JavaScript target. Each binding writes immediately and returns a
;;> zero-argument procedure that stops future writes.
(define-library (reactive dom)
  (export bind-text! bind-value! bind-checked! bind-disabled!
          bind-hidden! sync-value! sync-checked! bind-sxml! hydrate-sxml!
          bind reactive component keyed component-path action boundary on-mount)
  (import (scheme base) (ocotillo javascript) (only (reactive) watch on-dispose batch))
  (begin
    (define (text-writer element)
      (lambda (value) (set! element.textContent value)))
    (define (value-writer element)
      (lambda (value)
        (unless (js-eq? element.value value) (set! element.value value))))
    (define (checked-writer element)
      (lambda (value) (set! element.checked value)))
    (define (disabled-writer element)
      (lambda (value) (set! element.disabled value)))

    ;;> Set textContent from a string expression. The browser treats it as plain text.
    (define-syntax bind-text!
      (syntax-rules ()
        ((_ element expression) (watch expression (text-writer element)))))

    ;;> Set a form control's value from a string expression.
    (define-syntax bind-value!
      (syntax-rules ()
        ((_ element expression) (watch expression (value-writer element)))))

    ;;> Set a checkbox or radio button's checked state from a boolean expression.
    (define-syntax bind-checked!
      (syntax-rules ()
        ((_ element expression) (watch expression (checked-writer element)))))

    ;;> Set a form control's disabled state from a boolean expression.
    (define-syntax bind-disabled!
      (syntax-rules ()
        ((_ element expression) (watch expression (disabled-writer element)))))

    (define (hidden-writer element)
      (lambda (value) (set! element.hidden value)))

    ;;> Hide the element when the expression is true, preserving its children.
    (define-syntax bind-hidden!
      (syntax-rules ()
        ((_ element expression) (watch expression (hidden-writer element)))))

    ;; Both directions share one lifetime, including when the caller stops twice.
    (define (listen! element type change stop!)
      (define (disconnect!)
        (.removeEventListener element type change)
        (stop!))
      (.addEventListener element type change)
      ((on-dispose) disconnect!)
      disconnect!)

    ;;> Keep a text field and a writable reactive string in sync on input.
    (define-syntax sync-value!
      (syntax-rules ()
        ((_ element variable)
         (let ((field element))
           (listen! field "input" (lambda (event) (set! variable (read-value field)))
                    (bind-value! field variable))))))

    (define (read-value element) element.value)
    (define (read-checked element) element.checked)

    ;;> Keep a checkbox and a writable reactive boolean in sync on change.
    (define-syntax sync-checked!
      (syntax-rules ()
        ((_ element variable)
         (let ((field element))
           (listen! field "change" (lambda (event) (set! variable (read-checked field)))
                    (bind-checked! field variable))))))

    ;; Browser templates carry closures so their dependencies are read when
    ;; the node is mounted, independently of the enclosing expression.
    (define-record-type binding
      (make-binding read write)
      binding?
      (read binding-read)
      (write binding-write))

    ;;> Watch a child expression or a value, checked, hidden or disabled property.
    (define-syntax reactive
      (syntax-rules ()
        ((_ expression) (make-binding (lambda () expression) #f))))

    ;;> Synchronize a writable variable with a value or checked property.
    (define-syntax bind
      (syntax-rules ()
        ((_ variable)
         (make-binding (lambda () variable) (lambda (value) (set! variable value))))))

    ;;> Create a browser event callback. Use a lambda to access the event.
    (define-syntax action
      (syntax-rules ()
        ((_ expression rest ...) (lambda (event) expression rest ...))))

    ;; A watcher may fire long after its parent rendered. Capture the
    ;; nearest handler when subscribing and restore it when rendering.
    ;;> Innermost first. Preserve ancestry when a later render mounts children.
    (define component-path (make-parameter '()))
    (define current-boundary (make-parameter #f))
    (define-record-type protected-view
      (protect-view fallback read)
      protected-view?
      (fallback view-fallback)
      (read protected-read))

    ;;> Keep render failures local to this subtree. The fallback receives
    ;;> the raised condition and is protected by the enclosing boundary.
    (define-syntax boundary
      (syntax-rules ()
        ((_ fallback expression)
         (protect-view fallback (lambda () expression)))))

    ;;> Run after the outer render has placed the nodes and replayed edits.
    ;;> Skip abandoned renders. Effects created here belong to this mount.
    (define-syntax on-mount
      (syntax-rules ()
        ((_ body ...) (after-mount! (lambda () body ...)))))

    (define (after-mount! run!)
      (define keep! (on-dispose))
      (define fail! (current-boundary))
      (define live? #t)
      (keep! (lambda () (set! live? #f)))
      ((js-global "queueMicrotask")
       (lambda ()
         (when live?
           (guard (e (else (if fail! (fail! e) (raise e))))
             (parameterize ((on-dispose keep!) (current-boundary fail!))
               (run!)))))))

    ;;> Keep an ordinary procedure call mounted by sibling key and procedure.
    (define-syntax keyed
      (syntax-rules ()
        ((_ key (factory arg ...)) (component key factory arg ...))))

    (define-record-type instance
      (make-instance key factory args)
      instance?
      (key instance-key)
      (factory instance-factory)
      (args instance-args))

    ;;> Mount a procedure once per sibling key. Arguments initialize a new
    ;;> instance. Use a stable factory procedure to retain it across updates.
    (define (component key factory . args)
      (unless (and (or (string? key) (exact-integer? key)) (procedure? factory))
        (error "component: expected a string or integer key and a procedure"))
      (make-instance key factory args))

    ;; A user can edit server HTML while the module is in flight. Queue
    ;; writeback until all the watches have subscribed. Suppress the first
    ;; field write so the native selection and caret survive that interval.
    (define queue-edit (make-parameter #f))
    (define (connect! node key binding)
      (define read (binding-read binding))
      (define write (binding-write binding))
      (define (sync! type current initial writer)
        (define edited? (and (queue-edit) write (not (js-eq? (current) initial))))
        (define (publish value)
          (if edited? (set! edited? #f) (writer value)))
        (when edited?
          (let ((value (current))) ((queue-edit) (lambda () (write value)))))
        (let ((stop! (watch (read) publish)))
          (when write
            (listen! node type (lambda (event) (write (current))) stop!))))
      (case key
        ((value) (sync! "input" (lambda () node.value) node.defaultValue (value-writer node)))
        ((checked) (sync! "change" (lambda () node.checked) node.defaultChecked (checked-writer node)))
        ((hidden) (bind-hidden! node (read)))
        ((disabled) (bind-disabled! node (read)))))

    ;; Keys belong to a sibling list. They never become DOM attributes.
    (define-record-type view
      (make-view node tag key fields children cleanup)
      view?
      (node view-node)
      (tag view-tag)
      (key view-key)
      (fields view-fields)
      (children view-children set-view-children!)
      (cleanup view-cleanup set-view-cleanup!))

    (define (dispose-view! item)
      ;; A nested region releases its own children when its subscription stops.
      (unless (procedure? (view-tag item))
        (for-each dispose-view! (view-children item)))
      (release-effects! item))

    (define (release-effects! item)
      (for-each (lambda (effect) ((cdr effect))) (view-cleanup item)))

    (define (remove-view! item)
      (define node (view-node item))
      (dispose-view! item)
      (.remove node))

    (define (validate! fields)
      (let loop ((rest fields))
        (unless (null? rest)
          (let ((field (car rest)))
            (unless (and (list? field) (= (length field) 2) (symbol? (car field)))
              (error "bind-sxml!: expected (name value)"))
            (let ((key (car field)) (value (cadr field)))
              (unless (if (binding? value)
                          (case key
                            ((value checked) #t)
                            ((hidden disabled) (not (binding-write value)))
                            (else #f))
                          (case key
                            ((key) (or (string? value) (exact-integer? value)))
                            ((class id title role aria-label aria-live alt placeholder value type)
                             (string? value))
                            ((hidden checked disabled selected) (boolean? value))
                            ((onclick onchange oninput ref) (procedure? value))
                            (else #f)))
                (error "bind-sxml!: unsupported attribute or value" key))
              (when (assoc key (cdr rest))
                (error "bind-sxml!: duplicate attribute" key))))
          (loop (cdr rest)))))

    (define (field-value fields key)
      (let ((field (assoc key fields))) (and field (cadr field))))

    (define (event-name key)
      (let ((name (symbol->string key)))
        (substring name 2 (string-length name))))

    ;; Reuse effects when the callback is unchanged. A ref owns only the
    ;; watchers it installs, independently of the lifetime of child nodes.
    (define (update-fields! item previous)
      (define node (view-node item))
      (define fields (view-fields item))
      (define old (if previous (view-fields previous) '()))
      (define (keep! key stop!)
        (set-view-cleanup! item (cons (cons key stop!) (view-cleanup item))))
      (when previous
        (for-each
          (lambda (effect)
            (let ((key (car effect)))
              (if (eq? (field-value old key) (field-value fields key))
                  (keep! key (cdr effect))
                  ((cdr effect)))))
          (view-cleanup previous))
        (for-each
          (lambda (field)
            (let ((key (car field)))
              (unless (assoc key fields)
                (case key
                  ((key onclick onchange oninput ref) #f)
                  (else (.removeAttribute node (symbol->string key)))))))
          old))
      (for-each
        (lambda (field)
          (let ((key (car field)) (value (cadr field)))
            ;; A plain initial value is one-way. Leave native edits intact
            ;; until the application actually changes that property.
            (define edited?
              (and (queue-edit) (not (binding? value))
                   (case key
                     ((value) (not (js-eq? node.value node.defaultValue)))
                     ((checked) (not (js-eq? node.checked node.defaultChecked)))
                     ((selected) (not (js-eq? node.selected node.defaultSelected)))
                     (else #f))))
            (unless (or edited? (equal? field (assoc key old)))
              (if (binding? value)
                  (parameterize ((on-dispose (lambda (stop!) (keep! key stop!))))
                    (connect! node key value))
                  (case key
                    ((key) #f)
                    ((ref)
                     (parameterize ((on-dispose (lambda (stop!) (keep! key stop!))))
                       (value node)))
                    ((onclick onchange oninput)
                     (let ((event (event-name key)))
                       (.addEventListener node event value)
                       (keep! key (lambda () (.removeEventListener node event value)))))
                    ((hidden checked disabled selected)
                     (if value
                         (.setAttribute node (symbol->string key) "")
                         (.removeAttribute node (symbol->string key)))
                     (case key
                       ((checked) (set! node.checked value))
                       ((selected) (set! node.selected value))))
                    (else
                     (.setAttribute node (symbol->string key) value)
                     (when (and (eq? key 'value) (not (js-eq? node.value value)))
                       (set! node.value value))))))))
        fields))

    ;; Install the final suffix from right to left. Never reparent the focused
    ;; subtree: moving its siblings instead keeps native focus and selection.
    (define (order! doc parent end items)
      (define (place! item next)
        (let ((node (view-node item)))
          (unless (or (and (js-eq? node.parentNode parent) (js-eq? node.nextSibling next))
                      (.contains node doc.activeElement))
            (.insertBefore parent node next))
          (if (procedure? (view-tag item))
              (place-all! (reverse (view-children item)) node)
              node)))
      (define (place-all! rest next)
        (if (null? rest) next
            (place-all! (cdr rest) (place! (car rest) next))))
      (place-all! items end))

    (define (flatten tree)
      (cond ((null? tree) '())
            ((and (pair? tree) (not (symbol? (car tree))))
             (apply append (map flatten tree)))
            (else (list tree))))

    ;; A direct procedure call can create computed cells and watchers while
    ;; evaluating the template. Release them with that evaluation, including
    ;; when a failed render leaves the previous tree on screen.
    (define (watch-tree! read update!)
      (define active '())
      (define path (component-path))
      (define fail! (current-boundary))
      (define initial? #t)
      (define (release! effects)
        (for-each (lambda (stop!) (stop!)) effects))
      (define (evaluate)
        (let ((pending '()))
          (define (keep! stop!) (set! pending (cons stop! pending)))
          (guard (e (else
                      (release! pending)
                      ;; Leave dependency tracking before replacing a subtree.
                      (if (and fail! (not initial?)) (vector e) (raise e))))
            (let ((tree (parameterize ((component-path path) (on-dispose keep!) (current-boundary fail!))
                          (read))))
              (cons tree pending)))))
      (define (render! result)
        (if (vector? result)
            (fail! (vector-ref result 0))
            (guard (e (else
                        (release! (cdr result))
                        (if (and fail! (not initial?)) (fail! e) (raise e))))
              (parameterize ((component-path path) (current-boundary fail!)) (update! (car result)))
              (release! active)
              (set! active (cdr result)))))
      (let ((stop! (watch (evaluate) render!)))
        (set! initial? #f)
        (lambda ()
          (stop!)
          (release! active)
          (set! active '()))))

    (define (protect! tree update!)
      (define outer (current-boundary))
      (define (fail! reason)
        (guard (e (else (if outer (outer e) (raise e))))
          (parameterize ((current-boundary outer))
            (update! ((view-fallback tree) reason)))))
      ;; Give the protected expression its own lifetime. Replacing that
      ;; binding releases its subscriptions, listeners and mount hooks.
      (guard (e (else (fail! e)))
        (parameterize ((current-boundary fail!))
          (update! (make-binding (protected-read tree) #f))))
      (lambda () #f))

    ;; During the first pass each parent owns a bounded cursor over its
    ;; existing children. Nested component fragments share the parent cursor.
    ;; Later renders use the usual keyed views without consulting the DOM.
    (define-record-type cursor
      (make-cursor next end)
      cursor?
      (next cursor-next advance!)
      (end cursor-end))

    (define (claim! range tag)
      (and range
           (let ((node (cursor-next range)))
             (and (not (js-eq? node (cursor-end range)))
                  (not (js-null? node))
                  (if tag (js-eq? node.localName (symbol->string tag))
                      (js-eq? node.nodeType 3))
                  (begin (advance! range node.nextSibling) node)))))

    (define (discard-rest! range)
      (let ((node (cursor-next range)))
        (unless (or (js-null? node) (js-eq? node (cursor-end range)))
          (advance! range node.nextSibling)
          (.remove node)
          (discard-rest! range))))

    (define (bind-region! marker subscribe publish! range)
      (define doc marker.ownerDocument)
      (define current '())
      (define (clear!)
        (let ((old current))
          (set! current '())
          (for-each remove-view! old)))
      (define (update! tree)
        ;; Ordinary updates construct new nodes off-document and defer live
        ;; changes. The initial hydration pass connects existing nodes in place.
        (define pending '())
        (define fresh '())
        (define (later! change) (set! pending (cons change pending)))
        (define (reconcile parent end previous trees cursor)
          (define old (list->vector previous))
          ;; The map stores an old index, then #f once the key has been used.
          ;; Prefix keys so exact integers never round through a JS Number.
          (define keyed #f)
          (define (key-id key)
            (unless keyed (set! keyed (make-object (js-global "Map"))))
            (if (string? key) (string-append "s:" key)
                (string-append "i:" (number->string key))))
          (define position 0)
          (define (match! key tag)
            (define index
              (cond (key
                     (let* ((id (key-id key)) (index (.get keyed id)))
                       (when (eq? index #f)
                         (error "bind-sxml!: duplicate sibling key" key))
                       (.set keyed id #f)
                       (and (not (js-undefined? index)) (exact index))))
                    ((< position (vector-length old)) position)
                    (else #f)))
            (set! position (+ position 1))
            (and index
                 (let ((item (vector-ref old index)))
                   (and item (equal? key (view-key item)) (eq? tag (view-tag item))
                        (begin (vector-set! old index #f) item)))))
          ;; A comment ends a region of zero or more siblings. Its view
          ;; tracks the current nodes so moving an instance moves all roots.
          (define (mount! key identity subscribe)
            (or (match! key identity)
                (let* ((fragment (.createDocumentFragment doc))
                       (anchor (.createComment doc ""))
                       (item (make-view anchor identity key '() '() '())))
                  (define (keep! stop!)
                    (set-view-cleanup! item (cons (cons 'scope stop!) (view-cleanup item))))
                  (set! fresh (cons item fresh))
                  (.appendChild fragment anchor)
                  (parameterize ((on-dispose keep!))
                    (bind-region! anchor subscribe
                      (lambda (children) (set-view-children! item children)) cursor))
                  item)))
          (define (build tree)
            (cond
              ((protected-view? tree)
               (mount! #f (protected-read tree) (lambda (update!) (protect! tree update!))))
              ((instance? tree)
               (let ((factory (instance-factory tree)))
                 (mount! (instance-key tree) factory
                   (lambda (update!)
                     (parameterize ((component-path (cons (instance-key tree) (component-path))))
                       (update! (apply factory (instance-args tree))))
                     (lambda () #f)))))
              ((binding? tree)
               (when (binding-write tree) (error "bind: expected value or checked attribute"))
               (let ((read (binding-read tree)))
                 (mount! #f read (lambda (update!) (watch-tree! read update!)))))
              ((or (string? tree) (number? tree))
               (let* ((text (if (string? tree) tree (number->string tree)))
                      (prior (match! #f #f))
                      (adopted (and (not prior) (claim! cursor #f)))
                      (node (if prior (view-node prior) (or adopted (.createTextNode doc text)))))
                 (when (and (or prior adopted) (not (js-eq? node.data text)))
                   (later! (lambda () (set! node.data text))))
                 (make-view node #f #f '() '() '())))
              ((not (pair? tree)) (error "bind-sxml!: expected text, element or list"))
              (else
               (let* ((tag (car tree)) (body (cdr tree))
                      (attrs? (and (pair? body) (pair? (car body)) (eq? (caar body) '@)))
                      (fields (if attrs? (cdr (car body)) '())))
                 (case tag
                   ((article aside blockquote br button code dd div dl dt em fieldset
                     footer h1 h2 h3 h4 h5 h6 header hr i input label legend li main
                     nav ol option output p pre section select small span strong table
                     tbody td textarea th thead tr ul) #t)
                   (else (error "bind-sxml!: unsupported element" tag)))
                 (validate! fields)
                 (let* ((key (field-value fields 'key))
                        (prior (match! key tag))
                        (adopted (and (not prior) (claim! cursor tag)))
                        (node (if prior (view-node prior)
                                  (or adopted (.createElement doc (symbol->string tag)))))
                        (item (make-view node tag key fields '() '())))
                   (if prior
                       (later! (lambda () (update-fields! item prior)))
                       (begin
                         (set! fresh (cons item fresh))
                         (update-fields! item #f)))
                   (let ((children (if attrs? (cdr body) body))
                         (before (if prior (view-children prior) '()))
                         (inside (and adopted (make-cursor node.firstChild (js-null)))))
                     (unless (and (not inside) (null? children) (null? before))
                       (set-view-children! item
                         (reconcile node (js-null) before (flatten children) inside))
                       (when inside (discard-rest! inside))))
                   item)))))
          (let index ((i 0))
            (when (< i (vector-length old))
              (let ((key (view-key (vector-ref old i))))
                (when key (let ((id (key-id key))) (.set keyed id i))))
              (index (+ i 1))))
          ;; Positional matching requires left-to-right evaluation.
          (let collect ((rest trees) (items '()))
            (if (pair? rest)
                (collect (cdr rest) (cons (build (car rest)) items))
                (begin
                  (later! (lambda ()
                            (vector-for-each (lambda (item) (when item (remove-view! item))) old)
                            ;; A detached anchor's parent will place its roots.
                            ;; Moving them into the fragment here would blur inputs.
                            (unless (and cursor (js-eq? parent.nodeType 11))
                              (order! doc parent end items))))
                  (reverse items)))))
        (let ((next
               (guard (e (else (for-each release-effects! fresh) (raise e)))
                 (reconcile marker.parentNode marker current (flatten tree) range))))
          ;; Only the outer marker owns this range. Drop surplus siblings
          ;; before placing new roots so cleanup cannot consume live nodes.
          (when (and range (js-eq? marker (cursor-end range)))
            (discard-rest! range))
          (set! range #f)
          (for-each (lambda (change) (change)) (reverse pending))
          (set! current next)
          (publish! next)))
      (let ((stop! (subscribe update!)))
        (define (dispose!) (stop!) (clear!))
        ((on-dispose) dispose!)
        dispose!))

    ;;> Render text, SXML or a list of siblings before a stable marker.
    ;;> A key attribute matches siblings by string or exact integer and tag.
    ;;> Unkeyed nodes match by position and tag. Return a procedure that stops
    ;;> watching and removes the rendered nodes.
    (define-syntax bind-sxml!
      (syntax-rules ()
        ((_ marker expression)
         (bind-region! marker (lambda (update!) (watch-tree! (lambda () expression) update!))
                       (lambda (children) #f) #f))))

    ;;> Adopt the siblings between an rr:start comment and a marked
    ;;> template. Unmarked templates work like bind-sxml!.
    (define (hydrate! marker read)
      (define edits '())
      (define (enqueue! edit) (set! edits (cons edit edits)))
      (define (subscribe update!) (watch-tree! read update!))
      (define (start node)
        (cond ((js-null? node) #f)
              ((and (js-eq? node.nodeType 8) (js-eq? node.data "rr:start")) node)
              (else (start node.previousSibling))))
      (let ((beginning (and (.hasAttribute marker "data-rr-hydrate")
                            (start marker.previousSibling))))
        (if beginning
            (let* ((range (make-cursor beginning.nextSibling marker))
                   (stop! (parameterize ((queue-edit enqueue!))
                            (bind-region! marker subscribe (lambda (children) #f) range))))
              (.remove beginning)
              (.removeAttribute marker "data-rr-hydrate")
              (unless (null? edits)
                (batch (for-each (lambda (edit) (edit)) (reverse edits))))
              stop!)
            (bind-region! marker subscribe (lambda (children) #f) #f))))

    (define-syntax hydrate-sxml!
      (syntax-rules ()
        ((_ marker expression) (hydrate! marker (lambda () expression)))))))
