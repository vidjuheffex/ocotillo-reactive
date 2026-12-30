;; Widget forms return native PySide6 widgets. A properties block combines
;; named groups with individual Qt properties, each tracked independently.
;;
;;   (button "Refresh"
;;     (properties primary (enabled (not busy?)))
;;     (on clicked () (refresh!)))

(define-library (reactive qt)
  (export application present-ui window column row space stretch button widget properties qss enabled-when
          define-widget bind-property! with-painter password-field image separator
          group-box grid form stack splitter scroll-area tabs table-view table-column
          ;; BEGIN generated exports
          calendar checkbox color-dialog column-view combo-box command-link-button date-edit
          date-time-edit dial dialog dialog-button-box dock-widget double-spin-box
          error-message file-dialog focus-frame font-combo-box font-dialog frame
          graphics-view header-view input-dialog key-sequence-edit lcd-number label
          text-field list-view list-widget main-window mdi-area mdi-sub-window menu menu-bar
          message-box text-area progress-bar progress-dialog radio-button rubber-band
          scroll-bar size-grip slider spin-box splash-screen splitter-handle status-bar
          tab-bar table-widget text-browser text-edit time-edit tool-bar tool-box
          tool-button tree-view tree-widget undo-view panel wizard wizard-page
          ;; END generated exports
          action ask confirm notify async await)
  (import (scheme base)
          (scheme write)
          (only (scheme cxr) caddr cdddr)
          (only (scheme list) span any every filter partition)
          (srfi 211 syntax-case)
          (only PySide6.QtCore QObject Qt QTimer)
          (only ocotillo_reactive_qt.application StandaloneApplication single_argument_slot)
          (ocotillo python)
          (only (reactive) watch batch on-dispose call-with-undo-group)
          (rename (only (reactive flow) await) (await flow-await))
          (rename (only (ocotillo futures) async await)
                  (await future-await))
          (only (ocotillo scheduler) scheduler-required?)
          (only (reactive qt scheduler) make-qt-handler)
          (reactive qt stylesheets)
          (only (reactive qt rows) row-view make-table table-column)
          (only (reactive qt live settings) scoped-writer present-ui)
          (only types NoneType)
          (only weakref ref)
          (only PySide6.QtGui QPainter QAction QPixmap)
          (only PySide6.QtWidgets
                ;; BEGIN generated imports
                QCalendarWidget QCheckBox QColorDialog QColumnView QComboBox
                QCommandLinkButton QDateEdit QDateTimeEdit QDial QDialog QDialogButtonBox
                QDockWidget QDoubleSpinBox QErrorMessage QFileDialog QFocusFrame
                QFontComboBox QFontDialog QFrame QGraphicsView QHeaderView QInputDialog
                QKeySequenceEdit QLCDNumber QLabel QLineEdit QListView QListWidget
                QMainWindow QMdiArea QMdiSubWindow QMenu QMenuBar QMessageBox QPlainTextEdit
                QProgressBar QProgressDialog QRadioButton QRubberBand QScrollBar QSizeGrip
                QSlider QSpinBox QSplashScreen QSplitterHandle QStatusBar QTabBar
                QTableWidget QTextBrowser QTextEdit QTimeEdit QToolBar QToolBox QToolButton
                QTreeView QTreeWidget QUndoView QWidget QWizard QWizardPage
                ;; END generated imports
                QApplication QTableView QHBoxLayout QVBoxLayout QGridLayout QFormLayout
                QPushButton QGroupBox QStackedWidget QSplitter QScrollArea QTabWidget))
  (begin
    ;; Widgets need a QApplication even in a panel built without (application ...).
    ;; Importing the library leaves the platform or host style alone.
    (define qt-app
      (let ((running (QApplication.instance)))
        (if (is-a? running QApplication) running (StandaloneApplication))))

    ;; What `display` writes for `value`, as the `str` that Qt takes.
    (define (text value)
      (let ((port (open-output-string)))
        (display value port)
        (str (get-output-string port))))

    ;; Spacers are layout instructions. Each use creates a native item and
    ;; gives its containing widget ownership of any reactive subscription.
    (define-record-type <spacer>
      (make-spacer entry) spacer? (entry spacer-entry))

    (define (widget-child child)
      (when (spacer? child)
        (error "space and stretch require a row, column, window or group-box"))
      child)

    (define (spacer-writer kind)
      (let ((item #f))
        (lambda (target n)
          (unless (and (exact-integer? n) (>= n 0))
            (error (if (eq? kind 'space)
                       "space: expected a nonnegative integer size"
                       "stretch: expected a nonnegative integer factor") n))
          (let ((layout (.layout target)))
            (cond
              ((not item)
               (if (eq? kind 'space) (.addSpacing layout n) (.addStretch layout n))
               (set! item (.itemAt layout (- (.count layout) 1))))
              ((eq? kind 'stretch)
               ;; A sibling may have been removed since installation.
               (.setStretch layout (.indexOf layout item) n))
              (else
                (let ((policy (.sizePolicy item)) (row? (is-a? layout QHBoxLayout)))
                  (.changeSize item (if row? n 0) (if row? 0 n)
                               (.horizontalPolicy policy) (.verticalPolicy policy))
                  (.invalidate layout))))))))

    ;; A row or a column has no margin of its own, so that its children
    ;; start where the widgets beside it do.
    (define (pack widget layout children)
      (.setLayout widget layout)
      (.setContentsMargins layout 0 0 0 0)
      (.setSpacing layout 12)
      (for-each
        (lambda (child)
          (if (spacer? child)
              (install-property! widget spacer-writer (spacer-entry child))
              (.addWidget layout child)))
        children)
      widget)

    (define (make-group title . children)
      (pack (QGroupBox (text title)) (QVBoxLayout) children))

    (define (make-grid width . children)
      (unless (and (exact-integer? width) (positive? width))
        (error "grid: expected a positive column count" width))
      (let* ((layout (QGridLayout)) (panel (pack (QWidget) layout '())))
        (do ((xs children (cdr xs)) (i 0 (+ i 1))) ((null? xs) panel)
          (.addWidget layout (car xs) (quotient i width) (modulo i width)))))

    (define (make-form . fields)
      (let* ((layout (QFormLayout)) (panel (pack (QWidget) layout '())))
        (for-each (lambda (field) (.addRow layout (text (car field)) (cdr field))) fields)
        panel))

    ;; Populate before applying the initial selection. Adding the first
    ;; page to an empty Qt control otherwise overwrites a nonzero index.
    (define (make-pages book . pages)
      (for-each
        (lambda (page)
          (cond ((is-a? book QTabBar) (.addTab book (text page)))
                ((is-a? book QToolBox) (.addItem book (cdr page) (text (car page))))
                (else (.addTab book (cdr page) (text (car page))))))
        pages)
      book)

    (define (populate panel . children)
      (for-each (lambda (child) (.addWidget panel child)) children)
      panel)

    (define (make-scroll child)
      (let ((area (QScrollArea)))
        (.setWidgetResizable area #t)
        (.setWidget area child)
        area))

    ;; (column child ...) arranges widgets from top to bottom.
    (define (make-column . children)
      (pack (QWidget) (QVBoxLayout) children))

    ;; (row child ...) arranges widgets from left to right.
    (define (make-row . children)
      (pack (QWidget) (QHBoxLayout) children))

    ;; A window or a dialog keeps what is in it off its edges, and isn't
    ;; narrower than a short line of text.
    (define (frame! widget)
      (.setContentsMargins (.layout widget) 24 24 24 24)
      (.setMinimumWidth widget 260)
      widget)

    ;; (window title child ...) is a column with a title and a margin, for
    ;; the top of a user interface.
    (define (make-window title . children)
      (let ((widget (apply make-column children)))
        (.setWindowTitle widget (text title))
        (frame! widget)))

    ;; Calls `(show widget value)` with the value of `(read)` now, and again
    ;; when it changes, for as long as the widget lasts. Returns the widget.
    ;;
    ;; Qt says when the widget is destroyed, with its window or on its own,
    ;; and the watcher is stopped then. The watcher holds the widget weakly,
    ;; so that one the program drops before placing it is destroyed too.
    (define (follow! widget read show)
      (let* ((held (ref widget))
             (stop (watch (read) (lambda (value) (show (held) value)))))
        ;; The application survives every view. Its watches are already
        ;; released by the revision's on-dispose scope.
        (unless (eq? widget qt-app)
          (.connect widget.destroyed (lambda arguments (stop))))
        widget))

    ;; Reflect the expression into a native widget and route its signal back.
    ;; Only suppress our own callback during reflection; other Qt listeners
    ;; still receive the signal. Neither callback needs to capture the widget.
    (define (bind-property! widget read show signal receive!)
      (let ((held (ref widget)) (reflecting? (make-parameter #f)))
        (follow! widget read
          (lambda (target value)
            (parameterize ((reflecting? #t)) (show target value))))
        (connect-signal! signal
          (lambda args
            (unless (reflecting?)
              (apply receive! (held) args))))
        widget))

    ;; A deferred value is distinct from a procedure stored as ordinary data.
    ;; Reading it waits until overrides are resolved and a widget owns it.
    (define-record-type <property-binding>
      (property-binding read) property-binding? (read property-reader))

    ;; Properties and spacer arguments follow the same evaluation rules.
    (define-syntax property-entry
      (lambda (form)
        (syntax-case form (quote)
          ((_ key (quote datum)) #'(cons 'key (quote datum)))
          ((_ key value)
           (let ((v (syntax->datum #'value)))
             (if (or (string? v) (number? v) (boolean? v) (char? v))
                 #'(cons 'key value)
                 #'(cons 'key (property-binding (lambda () value)))))))))

    (define-syntax space
      (syntax-rules ()
        ((_ size) (make-spacer (property-entry space size)))))

    (define-syntax stretch
      (syntax-rules ()
        ((_) (stretch 0))
        ((_ factor) (make-spacer (property-entry stretch factor)))))

    ;; A name contributes an existing alist. Literal values stay ordinary
    ;; data so they can be installed without a subscription.
    (define-syntax properties
      (lambda (form)
        (define (part entry)
          (syntax-case entry (quote quasiquote include)
            (group (identifier? #'group) #'group)
            ((include expression) #'expression)
            ((quote _) (syntax-violation 'properties "expected (name value)" form entry))
            ((quasiquote _) (syntax-violation 'properties "expected (name value)" form entry))
            ((key value)
             (identifier? #'key)
             #'(list (property-entry key value)))
            (_ (syntax-violation 'properties "expected a group name or (name value)" form entry))))
        (with-syntax (((entries ...) (map part (cdr form))))
          #'(append entries ... '()))))

    ;; Walk backwards so each name keeps its last position and value.
    (define (effective-properties entries)
      (let loop ((remaining (reverse entries)) (result '()))
        (if (null? remaining)
            result
            (let ((entry (car remaining)))
              (unless (and (pair? entry) (symbol? (car entry)))
                (error "widget: expected a (property . value) pair" entry))
              (loop (cdr remaining)
                    (if (assq (car entry) result) result (cons entry result)))))))

    (define (repolish! target)
      (let ((style (.style target)))
        (.unpolish style target)
        (.polish style target)
        (.update target)))

    (define (property-writer key)
      (let ((name (str (symbol->string key))))
        (lambda (target value)
          (cond
            ;; These two settings live on the table's vertical header.
            ((and (eq? key 'verticalHeaderVisible) (is-a? target QTableView))
             (.setVisible (.verticalHeader target) value))
            ((and (eq? key 'rowHeight) (is-a? target QTableView))
             (unless (and (exact-integer? value) (positive? value))
               (error "rowHeight: expected a positive integer" value))
             (.setDefaultSectionSize (.verticalHeader target) value))
            ;; setProperty also returns false for successful dynamic properties
            ;; such as class. Only a declared property can reject a write.
            ((not (.setProperty target name (if (string? value) (str value) value)))
             (if (>= (.indexOfProperty (.metaObject target) name) 0)
                 (error "widget: cannot set Qt property" key value)
                 (when (is-a? target QWidget) (repolish! target))))))))

    ;; Once a sheet is installed Qt reports an unnamed proxy style. Remember
    ;; the underlying style so live edits can remove a later style override.
    (define initial-style-name (.objectName (.style qt-app)))
    (define (style-name app)
      (let ((name (.objectName (.style app))))
        (if (equal? name "") initial-style-name name)))

    ;; QApplication.setStyle takes a style name but is not a Qt property.
    (define (application-writer key)
      (case key
        ((style)
         (scoped-writer key qt-app style-name
           (lambda (app name)
             (when (is-a? (QApplication.setStyle (str name)) NoneType)
               (error "application: unknown Qt style" name)))))
        (else
         (scoped-writer key qt-app
           (lambda (app) (.property app (str (symbol->string key))))
           (property-writer key)))))

    (define (layout-alignment value)
      (define (axes? x y)
        (and (memq x '(left right hcenter)) (memq y '(top bottom vcenter))))
      (case value
        ((default) (Qt.AlignmentFlag 0))
        ((top) Qt.AlignTop)
        ((bottom) Qt.AlignBottom)
        ((left) Qt.AlignLeft)
        ((right) Qt.AlignRight)
        ((center) Qt.AlignCenter)
        ((hcenter) Qt.AlignHCenter)
        ((vcenter) Qt.AlignVCenter)
        (else
          (cond
            ((is-a? value Qt.AlignmentFlag) value)
            ((and (list? value) (= (length value) 2)
                  (or (axes? (car value) (cadr value)) (axes? (cadr value) (car value))))
             (operator..or_ (layout-alignment (car value)) (layout-alignment (cadr value))))
            (else (error "layoutAlignment: expected an alignment, a horizontal and vertical pair, or 'default" value))))))

    ;; Only layout forms route these keys to the layout they created.
    (define (layout-writer key)
      (case key
        ((layoutAlignment)
         (lambda (target value)
           (let ((layout (.layout target)) (flags (layout-alignment value)))
             (if (is-a? layout QFormLayout)
                 (.setFormAlignment layout flags)
                 (.setAlignment layout flags))
             (.invalidate layout))))
        ((spacing) (lambda (target n) (.setSpacing (.layout target) n)))
        ((margins)
         (lambda (target margins)
           (let ((layout (.layout target)))
             (if (list? margins)
                 (apply (method-ref layout 'setContentsMargins) margins)
                 (.setContentsMargins layout margins margins margins margins)))))
        (else (property-writer key))))

    (define (install-property! target writer entry)
      (let ((write! (writer (car entry))) (value (cdr entry)))
        (if (property-binding? value)
            (let ((read (property-reader value)))
              (follow! target (if (eq? (car entry) 'styleSheet) (sheet-reader read) read) write!))
            (write! target value))))

    ;; Qt disconnects on destruction. A live rebuild can retire a view
    ;; earlier, so disconnect just this connection when its scope ends.
    (define (connect-signal! signal callback)
      (let ((connection (.connect signal callback)))
        ((on-dispose) (lambda () (QObject.disconnect connection)))))

    ;; Classify the user body once, before adding the signal adapter.
    ;; A queued mount can outlive a retired view even if its widget survives.
    (define (make-handler target callback)
      (define (run-batch step) (batch (step)))
      (if (scheduler-required? callback)
          (let ((slot (make-qt-handler target run-batch)))
            ((on-dispose) (lambda () (.close slot)))
            slot)
          (let ((active? #t))
            (define (close . ignored) (set! active? #f))
            (.connect target.destroyed close)
            ((on-dispose) close)
            (lambda (step) (when active? (run-batch step))))))

    ;; PySide chooses signal overloads from the connected procedure's arity.
    ;; Keep the original argument list and suspend only its body.
    (define (connect! target handler)
      (connect-signal! (attribute-ref target (car handler))
                       ((cdr handler) target)))

    ;; A resumable Scheme procedure exposes *args to PySide, which then
    ;; selects clicked() instead of clicked(bool) for a checkable button.
    (define-syntax signal-slot
      (syntax-rules ()
        ((_ (arg) body ...) (single_argument_slot (lambda (arg) body ...)))
        ((_ args body ...) (lambda args body ...))))

    (define-syntax signal-without-arguments
      (syntax-rules ()
        ((_ signal body ...)
         (cons signal
               (lambda (target)
                 (let* ((proc (lambda () body ...))
                        (run (make-handler target proc)))
                   (lambda ignored (run proc) #f)))))))

    ;; Parent the timer to the widget so closing before the first event
    ;; releases the Python callback and any host objects it captured.
    (define (mount callback)
      (lambda (target)
        (let ((run (make-handler target callback)) (timer (QTimer target)))
          (.setSingleShot timer #t)
          (.connect timer.timeout (lambda () (.deleteLater timer) (run callback)))
          (.start timer 0))))

    ;; Preserve callback waits in explicit flows. A future suspends only the
    ;; current signal handler, with ordinary SRFI 290 behavior elsewhere.
    (define (await value . options)
      (if (and (procedure? value) (null? options))
          (flow-await value)
          (apply future-await value options)))

    ;; Qt exposes currentData as read-only. Select the item carrying that
    ;; value, including when the user's model changes after construction.
    (define (binding-writer target key)
      (if (and (eq? key 'currentData) (is-a? target QComboBox))
          (lambda (box value)
            (.setCurrentIndex box (.findData box (if (string? value) (str value) value))))
          (property-writer key)))

    ;; Each binding owns a gesture token and suppresses just its own write-back.
    ;; Read the property for notifications which carry no value (textChanged).
    (define (two-way key signal read write! start finish)
      (lambda (target)
        (let ((token #f) (name (str (symbol->string key))))
          (when (< (.indexOfProperty (.metaObject target) name) 0)
            (error "bind: unknown Qt property" key))
          (when start
            (connect-signal! (attribute-ref target start) (lambda args (set! token (list 'gesture))))
            (connect-signal! (attribute-ref target finish) (lambda args (set! token #f))))
          (bind-property! target read (binding-writer target key) (attribute-ref target signal)
            (lambda (control . args)
              (batch
                (call-with-undo-group token
                  (lambda () (write! (.property control name))))))))))

    (define-syntax binding
      (syntax-rules ()
        ((_ key signal (reader writer) start finish)
         (two-way 'key 'signal reader writer start finish))
        ((_ key signal state start finish)
         (two-way 'key 'signal (lambda () state) (lambda (v) (set! state v)) start finish))))

    (define (configure! target entries handlers writer)
      ;; A caller can supply an existing widget. If a later clause fails,
      ;; release the watches and connections installed by this form alone.
      (let ((stops '()))
        (guard (problem (else (for-each (lambda (stop) (stop)) stops)
                              (raise problem)))
          (parameterize ((on-dispose (lambda (stop) (set! stops (cons stop stops)))))
            ;; Qt rejects a value outside its current range. Set bounds first,
            ;; even if the value came from a constructor default.
            (let ((props (effective-properties entries)))
              (for-each (lambda (entry)
                          (unless (eq? (car entry) 'value)
                            (install-property! target writer entry)))
                        props)
              (let ((value (assq 'value props)))
                (when value (install-property! target writer value))))
            ;; Finish initial writes before any user signal handler runs.
            (for-each (lambda (handler) (when (procedure? handler) (handler target))) handlers)
            (for-each (lambda (handler) (when (pair? handler) (connect! target handler))) handlers)))
        (for-each (on-dispose) (reverse stops))
        target))

    (define (make-button title)
      (QPushButton (text title)))

    (define (enable-by! widget read)
      (follow! widget read
               (lambda (widget value) (.setEnabled widget (if value #t #f)))))

    ;; A group always comes last. Keep it separate from the state or
    ;; read/write pair so a constructor override can inherit either part.
    (define (binding-parts clause)
      (let ((tail (reverse (cdddr clause))))
        (if (and (pair? tail) (pair? (car tail))
                 (eq? (syntax->datum (caar tail)) 'group))
            (values (reverse (cdr tail)) (car tail))
            (values (reverse tail) #f))))

    ;; Parse properties, bindings, signals and children once for all widgets.
    ;; Bare layout names still denote procedures for (apply column children).
    (define (widget-transformer kind)
      (lambda (form)
        (define (page-selection? part)
          (and (memq kind '(tabs stack tab-bar tool-box))
               (pair? part) (eq? (syntax->datum (car part)) 'selection)))
        (define (handler? part)
          (or (page-selection? part)
              (and (pair? part) (memq (syntax->datum (car part)) '(on bind on-mount)))))
        (define (property-block? part)
          (syntax-case part (properties)
            ((properties . _) #t)
            (_ #f)))
        (define (binding-clause part)
          (define (invalid)
            (syntax-violation kind "expected (bind property signal state [group])" form part))
          (syntax-case part ()
            ((_ key signal args ...)
             (and (identifier? #'key) (identifier? #'signal))
             (let-values (((state group) (binding-parts part)))
               (with-syntax ((source (case (length state)
                                       ((1) (car state))
                                       ((2) state)
                                       (else (invalid)))))
                 (syntax-case group ()
                   (#f #'(binding key signal source #f #f))
                   ((_ #f) #'(binding key signal source #f #f))
                   ((_ start finish)
                    (and (identifier? #'start) (identifier? #'finish))
                    #'(binding key signal source 'start 'finish))
                   (_ (syntax-violation kind "expected (group start finish) or (group #f)" form group))))))
            (_ (invalid))))
        (define (handler part)
          (syntax-case part ()
            ((_ state) (page-selection? part) #'(binding currentIndex currentChanged state #f #f))
            ((_ . rest) (page-selection? part)
             (syntax-violation kind "expected (selection state)" form part))
            ((tag . rest) (eq? (syntax->datum #'tag) 'bind) (binding-clause part))
            ((tag body more ...) (eq? (syntax->datum #'tag) 'on-mount)
             #'(let ((mount-body (lambda () body more ...))) (mount mount-body)))
            ((tag) (eq? (syntax->datum #'tag) 'on-mount)
             (syntax-violation kind "expected (on-mount body ...)" form part))
            ((_ signal () body more ...)
             (identifier? #'signal)
             #'(signal-without-arguments 'signal body more ...))
            ((_ signal (arg ...) body more ...)
             (identifier? #'signal)
             #'(cons 'signal
                     (lambda (target)
                       (let* ((proc (lambda (arg ...) body more ...))
                              (run (make-handler target proc)))
                         (signal-slot (arg ...) (run (lambda () (proc arg ...))) #f)))))
            (_ (syntax-violation kind "expected (on signal (args ...) body ...)" form part))))
        (define (child-expression part)
          (case kind
            ((tabs tool-box form)
             (syntax-case part (space stretch)
               ((space . _) (syntax-violation kind "space requires a box layout" form part))
               ((stretch . _) (syntax-violation kind "stretch requires a box layout" form part))
               ((title content) #'(cons title (widget-child content)))
               (_ (syntax-violation kind "expected (title widget)" form part))))
            ((grid stack splitter scroll-area tab-bar)
             (with-syntax ((child part)) #'(widget-child child)))
            (else part)))
        (define (constructor input children)
          (with-syntax ((arg input) ((child ...) (map child-expression children)))
            (case kind
              ((application) #'qt-app)
              ((widget) #'arg)
              ((button) #'(make-button arg))
              ((group-box) #'(make-group arg child ...))
              ((grid) #'(make-grid arg child ...))
              ((form) #'(make-form child ...))
              ((tabs) #'(make-pages (QTabWidget) child ...))
              ((tab-bar) #'(make-pages (QTabBar) child ...))
              ((tool-box) #'(make-pages (QToolBox) child ...))
              ((scroll-area) #'(make-scroll child ...))
              ((stack) #'(populate (QStackedWidget) child ...))
              ((splitter) #'(populate (QSplitter) child ...))
              ((column) #'(make-column child ...))
              ((row) #'(make-row child ...))
              ((window) #'(make-window arg child ...)))))
        (define (build input props rest)
          (when (any property-block? rest)
            (syntax-violation kind "use one properties block before signals and children" form))
          (let-values (((signals body) (span handler? rest)))
            (when (any handler? body)
              (syntax-violation kind "signal clauses must precede children" form))
            (when (and (pair? body)
                       (or (eq? kind 'widget)
                           (and (eq? kind 'button) (pair? signals))))
              (syntax-violation kind "expected only bind, on or on-mount clauses" form))
            (when (and (memq kind '(application scroll-area)) (not (= (length body) 1)))
              (syntax-violation kind "expected exactly one child" form))
            (with-syntax ((make (constructor input body))
                          (entries props)
                          (writer (case kind
                                    ((application) #'application-writer)
                                    ((column row window form grid group-box) #'layout-writer)
                                    (else #'property-writer)))
                          ((action ...) (map handler signals))
                          ((expression ...) body))
              (cond
                ((eq? kind 'application)
                 ;; Configure the singleton before evaluating the window expression.
                 #'(begin
                     (configure! make entries (list action ...) writer)
                     (present! expression ...)))
                ((and (eq? kind 'button) (pair? body))
                 ;; Original (button title body ...) shorthand.
                 #'(configure! make entries
                     (list (signal-without-arguments 'clicked expression ...)) writer))
                (else #'(configure! make entries (list action ...) writer))))))
        (define (parse input args)
          (syntax-case args (properties quote quasiquote)
            (((properties entry ...) rest ...)
             (build input #'(properties entry ...) #'(rest ...)))
            ;; Otherwise an old button alist silently becomes a click body.
            (((quote (entry ...)) rest ...)
             (syntax-violation kind "use (properties (name value) ...)" form))
            (((quasiquote (entry ...)) rest ...)
             (syntax-violation kind "use (properties (name value) ...)" form))
            (_ (build input #''() args))))
        (cond
          ((identifier? form)
           (case kind
             ((row) #'make-row) ((column) #'make-column) ((window) #'make-window)
             (else (syntax-violation kind "expected a widget form" form))))
          ((memq kind '(application row column form stack splitter scroll-area tabs tab-bar tool-box)) (parse #'#f (cdr form)))
          ((null? (cdr form)) (syntax-violation kind "missing widget argument" form))
          (else (parse (cadr form) (cddr form))))))

    (define-syntax application (widget-transformer 'application))
    (define-syntax widget (widget-transformer 'widget))
    (define-syntax button (widget-transformer 'button))
    (define-syntax column (widget-transformer 'column))
    (define-syntax row (widget-transformer 'row))
    (define-syntax window (widget-transformer 'window))

    (define-syntax group-box (widget-transformer 'group-box))
    (define-syntax grid (widget-transformer 'grid))
    (define-syntax form (widget-transformer 'form))
    (define-syntax stack (widget-transformer 'stack))
    (define-syntax splitter (widget-transformer 'splitter))
    (define-syntax scroll-area (widget-transformer 'scroll-area))
    (define-syntax tabs (widget-transformer 'tabs))
    (define-syntax tab-bar (widget-transformer 'tab-bar))
    (define-syntax tool-box (widget-transformer 'tool-box))

    ;; Resolve short bind clauses at expansion time. Only the final binding
    ;; reaches widget, so the original signal and watchers never get installed.
    (define-syntax instantiate
      (lambda (form)
        (define (bind? clause)
          (and (pair? clause) (eq? (syntax->datum (car clause)) 'bind)))
        (define (override? clause)
          (and (bind? clause) (>= (length clause) 3)
               (let-values (((state group) (binding-parts clause))) (null? state))))
        (define (inherit base override)
          (let-values (((state group) (binding-parts base))
                       ((ignored change) (binding-parts override)))
            (let ((chosen (or change group)))
              (append (list (car override) (cadr override) (caddr override))
                      state (if chosen (list chosen) '())))))
        (define (merge clauses args)
          (define defaults (filter bind? clauses))
          ;; A single default can switch property (e.g. index to text).
          ;; With multiple bindings the property identifies the state.
          (define (matches? base override)
            (or (= (length defaults) 1)
                (eq? (syntax->datum (cadr base)) (syntax->datum (cadr override)))))
          (let-values (((overrides extra) (partition override? args)))
            (define (resolve clause)
              (if (bind? clause)
                  (let ((changes (filter (lambda (arg) (matches? clause arg)) overrides)))
                    (cond ((null? changes) clause)
                          ((null? (cdr changes)) (inherit clause (car changes)))
                          (else (syntax-violation 'bind "multiple overrides for one binding" form))))
                  clause))
            (for-each (lambda (arg)
                        (unless (any (lambda (base) (matches? base arg)) defaults)
                          (syntax-violation 'bind "no matching default binding" form arg)))
                      overrides)
            (append (map resolve clauses) extra)))
        (syntax-case form (properties)
          ((_ make (defaults ...) clauses ((properties entry ...) rest ...))
           (with-syntax (((arg ...) (merge #'clauses #'(rest ...))))
             #'(widget make (properties defaults ... entry ...) arg ...)))
          ((_ make defaults clauses args)
           (with-syntax (((arg ...) (merge #'clauses #'args)))
             #'(widget make (properties . defaults) arg ...))))))

    (define-syntax define-widget
      (syntax-rules (properties)
        ((_ (name arg ...) make (properties default ...) clause ...)
         (define-syntax name
           (syntax-rules ()
             ((_ arg ... . tail)
              (instantiate make (default ...) (clause ...) tail)))))
        ((_ (name arg ...) make clause ...)
         (define-widget (name arg ...) make (properties) clause ...))))

    (define (as-pixmap source)
      (if (string? source) (QPixmap (str source)) source))

    (define (make-list-widget choices)
      (let ((view (QListWidget)))
        (for-each (lambda (item) (.addItem view (text item))) choices)
        view))

    (define (make-combo choices)
      (let ((box (QComboBox)))
        (for-each
          (lambda (choice)
            (if (pair? choice)
                (let ((data (cdr choice)))
                  (.addItem box (text (car choice)) (if (string? data) (str data) data)))
                (.addItem box (text choice))))
          choices)
        box))

    (define-syntax list-view
      (syntax-rules ()
        ((_ arg ...) (row-view widget list-view arg ...))))

    (define-syntax table-view
      (lambda (form)
        (if (identifier? form)
            #'make-table
            (with-syntax (((arg ...) (cdr form)))
              #'(row-view widget table-view arg ...)))))

    ;; Inspect the choices once. Mixed lists keep index binding because
    ;; their plain labels have no item data to select by.
    (define-syntax combo-box
      (syntax-rules ()
        ((_ choices state . args)
         (let ((items choices))
           (if (and (pair? items) (every pair? items))
               (instantiate (make-combo items) ()
                 ((bind currentData currentIndexChanged state)) args)
               (instantiate (make-combo items) ()
                 ((bind currentIndex currentIndexChanged state)) args))))))

    ;; Regenerate with uv run python tools/generate_widgets.py.
    ;; BEGIN generated constructors
    (define-widget (calendar state) (QCalendarWidget)
      (bind selectedDate selectionChanged state))
    (define-widget (checkbox title state) (QCheckBox (text title))
      (bind checked toggled state))
    (define-widget (color-dialog) (QColorDialog))
    (define-widget (column-view) (QColumnView))
    (define-widget (command-link-button title) (QCommandLinkButton (text title)))
    (define-widget (date-edit state) (QDateEdit)
      (bind date dateChanged state))
    (define-widget (date-time-edit state) (QDateTimeEdit)
      (bind dateTime dateTimeChanged state))
    (define-widget (dial state) (QDial)
      (bind value valueChanged state (group sliderPressed sliderReleased)))
    (define-widget (dialog) (QDialog))
    (define-widget (dialog-button-box) (QDialogButtonBox))
    (define-widget (dock-widget) (QDockWidget))
    (define-widget (double-spin-box state) (QDoubleSpinBox)
      (bind value valueChanged state))
    (define-widget (error-message) (QErrorMessage))
    (define-widget (file-dialog) (QFileDialog))
    (define-widget (focus-frame) (QFocusFrame))
    (define-widget (font-combo-box state) (QFontComboBox)
      (bind currentFont currentFontChanged state))
    (define-widget (font-dialog) (QFontDialog))
    (define-widget (frame) (QFrame))
    (define-widget (graphics-view) (QGraphicsView))
    (define-widget (header-view orientation) (QHeaderView orientation))
    (define-widget (input-dialog) (QInputDialog))
    (define-widget (key-sequence-edit state) (QKeySequenceEdit)
      (bind keySequence keySequenceChanged state))
    (define-widget (lcd-number expression) (QLCDNumber)
      (properties (value expression)))
    (define-widget (label expression) (QLabel)
      (properties (text (text expression))))
    (define-widget (text-field state) (QLineEdit)
      (bind text textEdited state))
    (define-widget (list-widget choices state) (make-list-widget choices)
      (bind currentRow currentRowChanged state))
    (define-widget (main-window) (QMainWindow))
    (define-widget (mdi-area) (QMdiArea))
    (define-widget (mdi-sub-window) (QMdiSubWindow))
    (define-widget (menu) (QMenu))
    (define-widget (menu-bar) (QMenuBar))
    (define-widget (message-box) (QMessageBox))
    (define-widget (text-area state) (QPlainTextEdit)
      (bind plainText textChanged state))
    (define-widget (progress-bar expression) (QProgressBar)
      (properties (value expression)))
    (define-widget (progress-dialog) (QProgressDialog))
    (define-widget (radio-button title state) (QRadioButton (text title))
      (bind checked toggled state))
    (define-widget (rubber-band shape) (QRubberBand shape))
    (define-widget (scroll-bar state) (QScrollBar)
      (bind value valueChanged state (group sliderPressed sliderReleased)))
    (define-widget (size-grip parent) (QSizeGrip parent))
    (define-widget (slider state) (QSlider Qt.Horizontal)
      (bind value valueChanged state (group sliderPressed sliderReleased)))
    (define-widget (spin-box state) (QSpinBox)
      (bind value valueChanged state))
    (define-widget (splash-screen) (QSplashScreen))
    (define-widget (splitter-handle orientation parent) (QSplitterHandle orientation parent))
    (define-widget (status-bar) (QStatusBar))
    (define-widget (table-widget) (QTableWidget))
    (define-widget (text-browser expression) (QTextBrowser)
      (properties (html expression)))
    (define-widget (text-edit state) (QTextEdit)
      (bind html textChanged state))
    (define-widget (time-edit state) (QTimeEdit)
      (bind time timeChanged state))
    (define-widget (tool-bar) (QToolBar))
    (define-widget (tool-button title) (QToolButton)
      (properties (text (text title))))
    (define-widget (tree-view) (QTreeView))
    (define-widget (tree-widget) (QTreeWidget))
    (define-widget (undo-view) (QUndoView))
    (define-widget (panel) (QWidget))
    (define-widget (wizard) (QWizard))
    (define-widget (wizard-page) (QWizardPage))
    ;; END generated constructors

    (define-widget (image expression) (QLabel)
      (properties (pixmap (as-pixmap expression))))
    (define-widget (password-field state) (QLineEdit)
      (properties (echoMode QLineEdit.Password))
      (bind text textEdited state))
    (define-widget (action title) (QAction (text title)))
    (define-widget (separator) (QFrame)
      (properties (frameShape QFrame.HLine)))

    (define-syntax with-painter
      (syntax-rules ()
        ((_ (painter device) body ...)
         (let ((painter (QPainter device)))
           (dynamic-wind (lambda () #f)
                         (lambda () body ...)
                         (lambda () (.end painter)))))))

    ;; (enabled-when expression widget) returns the widget, enabled while
    ;; the expression's value isn't #f and disabled while it is. A disabled
    ;; widget is drawn faint and takes no clicks.
    (define-syntax enabled-when
      (syntax-rules ()
        ((_ expression widget)
         (enable-by! widget (lambda () expression)))))

    ;; The title of the program's user interface, once `application` has
    ;; shown it. A dialog has the same title.
    (define title-of-ui "")

    ;; A dialog that shows the message over a row of buttons, with `line`
    ;; between them if it's a widget to type on and not #f. The button
    ;; titled `accept` is the one that Enter presses, and it accepts the
    ;; dialog. The one titled `reject`, if that isn't #f, rejects it, as
    ;; closing the dialog does.
    (define (make-dialog message line accept reject)
      (let* ((dialog (QDialog))
             (layout (QVBoxLayout dialog))
             (buttons (QHBoxLayout))
             (words (QLabel (text message)))
             (accepting (QPushButton (text accept))))
        (.setWindowTitle dialog title-of-ui)
        (.setWordWrap words #t)
        (.addWidget layout words)
        (when line
          (.addWidget layout line))
        (.addStretch buttons)
        (when reject
          (let ((rejecting (QPushButton (text reject))))
            ;; Qt has Enter press the button of a dialog that Tab last
            ;; reached, and the first one before that, leaving out a button
            ;; that says otherwise. This one does, which leaves the other.
            (.setAutoDefault rejecting #f)
            (.connect rejecting.clicked (lambda arguments (.reject dialog)))
            (.addWidget buttons rejecting)))
        (.connect accepting.clicked (lambda arguments (.accept dialog)))
        (.addWidget buttons accepting)
        (.addLayout layout buttons)
        (.setSpacing layout 16)
        (.setSpacing buttons 12)
        (.setFocus (or line accepting))
        (frame! dialog)))

    (define (accepted? dialog)
      (= 1 (.result dialog)))

    ;; Shows the dialog that `(make)` returns, from a flow, and returns
    ;; `(answer dialog)` once it's closed.
    ;;
    ;; Qt's `exec` would wait here with an event loop of its own. This
    ;; shows the dialog and lets the flow wait, so the program gets back to
    ;; the event loop it has, and the flow goes on from the dialog's
    ;; `finished` signal. The dialog is modal: the other windows don't take
    ;; clicks while it's open.
    ;;
    ;; A flow doesn't run in Qt's thread, and a widget can only be made and
    ;; used there. So the dialog is made, shown and read inside `await`,
    ;; which is where the flow's caller, in Qt's thread, takes over.
    ;;
    ;; The procedure connected to `finished` is what holds the dialog while
    ;; it's open. `deleteLater` has Qt delete it once that has returned.
    (define (wait-for make answer)
      (flow-await
        (lambda (resume)
          (let ((dialog (make)))
            (.connect dialog.finished
                      (lambda arguments
                        (.deleteLater dialog)
                        (resume (answer dialog))))
            (.setModal dialog #t)
            (.show dialog)))))

    ;; (ask question) shows the question with a line to type on. It returns
    ;; what was typed, or #f if the dialog was cancelled or closed.
    (define (ask question)
      (wait-for (lambda () (make-dialog question (QLineEdit) "OK" "Cancel"))
                (lambda (dialog)
                  (and (accepted? dialog)
                       (.text (.findChild dialog QLineEdit))))))

    ;; (confirm question) shows the question with Yes and No. It returns #t
    ;; for Yes, and #f for No or if the dialog was closed.
    (define (confirm question)
      (wait-for (lambda () (make-dialog question #f "Yes" "No"))
                accepted?))

    ;; (notify message) shows the message, and returns when it's dismissed.
    (define (notify message)
      (wait-for (lambda () (make-dialog message #f "OK" #f))
                (lambda (dialog) #t)))

    (define (present! widget)
      (set! title-of-ui (.windowTitle widget))
      ((present-ui) widget))))
