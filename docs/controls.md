# Qt controls and bindings

`(reactive qt)` is in `qt/src/ocotillo_reactive_qt/scheme/reactive/qt.sld`.
The widget forms return native PySide6 widgets. Each accepts an optional
`(properties ...)` block followed by `(bind ...)` clauses and `(on ...)` or `(on-mount ...)` handlers.
Layout children come last.

| Form | Behavior |
| --- | --- |
| `(bind-property! widget read show signal receive!)` | Calls `(show widget (read))` initially and when its reactive dependencies change. Calls `(receive! widget arg ...)` for native signal emissions, suppressing write-back while applying the model. Returns the widget. The binding stops on widget destruction or live-view disposal. |
| `(widget expression [properties] handler ...)` | Evaluate a native widget expression once, configure it and return that same widget. |
| `(properties entry ...)` | Combine reusable groups and `(name value)` entries into an alist. |
| `(label expression [properties] handler ...)` | Shows the expression's value as `display` writes it, and shows it again when it changes. |
| `(button title [properties] handler ...)` | Create a push button. Use `(on clicked () body ...)` to handle clicks. |
| `(column [properties] handler ... child ...)` | Arranges widgets from top to bottom. |
| `(row [properties] handler ... child ...)` | Arranges widgets from left to right. |
| `(window title [properties] handler ... child ...)` | A column with a title and a margin. |
| `(stretch)`, `(stretch factor)` | Reserve a flexible gap in a [box layout](#layout-alignment-and-spacing). |
| `(space size)` | Add a fixed gap in a [box layout](#layout-alignment-and-spacing). |
| `(enabled-when expression widget)` | Enables the widget while the expression's value isn't `#f`, and disables it while it is. |
| `(application [properties] handler ... widget)` | Configures Qt, shows one widget and runs the event loop until it exits. |
| `(qss path ...)` | Reads one or more stylesheet files relative to the calling source file. |
| `(ask question)` | Shows the question with a line to type on. Returns what was typed, or `#f` if the dialog was cancelled or closed. |
| `(confirm question)` | Shows the question with Yes and No. Returns `#t` for Yes, and `#f` for No or if the dialog was closed. |
| `(notify message)` | Shows the message, and returns when it's dismissed. |

A modal dialog blocks clicks in other windows.
Enter presses its OK or Yes. It has the title of the window that
`application` showed.

A label accepts any expression. Here it follows the current count.

```scheme
(label (string-append "Items: " (number->string count)))
```

## Application and stylesheets

Importing `(reactive qt)` creates a `QApplication` if one is needed and leaves
the Qt platform or host theme alone. A standalone program calls `application`
once with one window. Its optional properties and handlers are installed
before the window expression runs. The window title also supplies the title
of dialogs opened with `ask`, `confirm` and `notify`.

```scheme
(import (scheme base) (reactive) (reactive qt))

(define-reactive compact? #f)

(application
  (properties
    (applicationName "Inventory")
    (style "Fusion")
    (styleSheet (qss "base.qss" "inventory.qss")))
  (window "Inventory"
    (button "Toggle size"
      (properties (class (if compact? "primary compact" "primary")))
      (on clicked () (set! compact? (not compact?))))))
```

For this example, put a base rule in `base.qss` beside the Scheme file.

```css
QPushButton.primary { background: #2563eb; color: white; padding: 12px; }
```

In `inventory.qss`, target buttons with both classes.

```css
QPushButton.primary.compact { padding: 4px; }
```

- `style` selects a Qt style by name through `QApplication.setStyle`. Omit it
  to keep the current style. Fusion is optional.
- `styleSheet` accepts a QSS string. `qss` reads one or more UTF-8 files in
  order and joins them with newlines. Relative paths start at the Scheme
  file containing the `qss` expression. Absolute paths work too.
- `class` accepts space-separated names. When the value changes, the widget
  re-evaluates its selectors. The names and their appearance belong to your
  stylesheet. See the [demo rules](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/styles/default.qss).

Use an application stylesheet for every window and dialog. To style just one
panel and its descendants, put `styleSheet` on the panel. This also works
when a Python host owns the application and event loop.

```scheme
(define (inventory-panel)
  (column
    (properties (styleSheet (qss "base.qss" "inventory.qss")))
    (label "Inventory")
    (button "Refresh" (properties (class "primary compact"))
      (on clicked () (refresh!)))))
```

For embedded applications, return the panel directly. Calling `application`
configures the process-wide Qt application and normally starts its event loop.
See [Embedding in Python](embedding.md) and [Live reload](live.md).

## Widget properties and signals

Write each property as `(name value)` using the Qt spelling of the name.
The value is a Scheme expression. Use the same `properties` form to define
a reusable group or to configure a widget directly.

```scheme
(define-reactive busy? #f)
(define-reactive project "Desert Bloom")
(define primary
  (properties
    (class "primary")
    (minimumHeight 32)))

(button "Refresh"
  (properties primary
    (enabled (not busy?))
    (toolTip (string-append "Refresh " project)))
  (on clicked () (refresh!)))
```

Changing `busy?` only reevaluates `enabled`. The tooltip follows `project`.
Literal strings, numbers, booleans, characters and quoted data install once
without watchers. The last occurrence of a key
wins before any watches start, so an overridden expression never runs.
An explicit `text` property also replaces a label's default expression.

Use a group's name inside `properties` to include its entries at that position.
Each widget gets its own subscriptions. Overriding a value leaves the original
group unchanged.

```scheme
(define available (properties (enabled (not busy?))))
(define action (properties primary available))

(row
  (properties (spacing 10) (margins '(8 4 8 4)))
  (button "Refresh" (properties action (minimumHeight 40))
    (on clicked () (refresh!)))
  (button "Clear" (properties available)
    (on clicked () (clear!))))
```

Groups are alists. Literal entries hold their values, and reactive entries
hold deferred bindings. A named ordinary alist works too. To combine a group
returned by a procedure, use `(include expression)` inside `properties`.
For example, `(properties (include (button-defaults size)) available)`
evaluates `(button-defaults size)` once when building the group.

On `row`, `column`, `window`, `group-box`, `form` and `grid`, `layoutAlignment`,
`spacing` and `margins` configure the [layout](#layout-alignment-and-spacing).
Other properties go through Qt's `setProperty`. Undeclared names create
dynamic properties such as `class`. A rejected write to a declared property
raises an error.

Use `widget` for an existing widget or a native constructor. For example,
with `(only PySide6.QtWidgets QLineEdit)` imported, this field updates search
state as the user types and accepts Enter as a separate action.

```scheme
(define-reactive search "")
(widget (QLineEdit)
  (properties (placeholderText "Find a project"))
  (on textEdited (value) (set! search value))
  (on returnPressed () (search-projects! search)))
```

Handlers connect after initial property writes. An empty parameter list
ignores signal arguments. Otherwise name the arguments the handler receives.
Each handler runs in a batch. The original `(button title body ...)`
click shorthand remains available by itself. For two-way synchronization
with feedback suppression, use `bind-property!`.

Widget watches and signal handlers stop on Qt destruction or live-view
disposal. A plain `watch` now also registers its stop procedure with the
current `on-dispose` scope. You can still call the returned procedure to stop
it early. Outside a disposal scope a plain watch lasts until stopped.

## Layout alignment and spacing

A `window` already stacks its children vertically. In a tall window, use
`'top` to keep the label and button row together. Qt still measures the
controls using the current font, padding and other stylesheet rules.

```scheme
(window "Ocotillo Demo"
  (properties (layoutAlignment 'top) (spacing 8) (margins 12))
  (label "Hello world")
  (row (button "Press me") (button "Press me too")))
```

| Setting | What it controls |
| --- | --- |
| `(layoutAlignment 'top)` | Where Qt places the group of children within the container. A label's own `alignment` controls its text. |
| `(spacing 8)` | The usual gap between neighboring widgets. The default is 12. |
| `(margins '(8 4 8 4))` | Insets around the contents in left, top, right, bottom order. A single number sets all four sides. |
| `(space 24)` | Extra space at this position. With `spacing` set to 8, the gap between two adjacent controls includes 8 + 24 pixels. |
| `(stretch)` | A flexible gap that can absorb spare room as the container grows. |

Use `'left`, `'right`, `'hcenter`, `'top`, `'bottom`, `'vcenter` or `'center`.
Combine one horizontal and one vertical direction in either order, as in
`'(top right)`. Native Qt alignment flags such as `Qt.AlignTop` work too.
Use `'default` to restore normal Qt sizing. For example,
`(layoutAlignment (if compact? 'top 'default))` switches the layout in place.
On a `form`, this sets Qt's `formAlignment` for the whole form.

Place `space` and `stretch` directly inside a `row`, `column`, `window` or
`group-box`. A row allocates space horizontally. The others allocate it
vertically. To position a form or grid, wrap it in a row or column.

### Toolbar and dialog actions

Put a stretch between the title and action to push them apart. For a
dialog's action row, put the stretch first to keep both buttons on the right.

```scheme
(row (properties (class "toolbar"))
  (label "Project 327") (stretch) (button "Refresh"))

(row (stretch) (button "Cancel") (button "Save"))
```

`(stretch)` uses Qt's default factor of zero. When all factors are zero,
Qt considers the size policies of the widgets, including expanding tables
and editors. Positive factors divide the available space proportionally.
In this row the second gap gets about twice as much room as the first.

```scheme
(row (button "A") (stretch 1) (button "B") (stretch 2) (button "C"))
```

### A compact form

Spacer sizes and stretch factors accept nonnegative exact integers.
Both arguments can be reactive expressions. Toggle the checkbox to change
the gap between sections while keeping the same text fields.

```scheme
(define-reactive compact? #f)
(define-reactive username "")
(define-reactive password "")

(column
  (properties (layoutAlignment 'top))
  (checkbox "Compact" compact?)
  (label "Account")
  (text-field username)
  (space (if compact? 8 24))
  (label "Authentication")
  (password-field password))
```

For a flexible gap, use the same pattern with `(stretch (if compact? 1 2))`
alongside another weighted stretch. The layout updates the native spacer
when the value changes. Closing the view or replacing it during live
development releases its subscriptions.

## Initialize a widget

Place `(on-mount body ...)` after properties and before children to run once
on the next Qt event loop turn. It runs in the same batch and supports the
same [async waits](async.md) as a signal handler. Hiding and showing the
widget again does not repeat it.

```scheme
(define-reactive loaded? #f)
(define-reactive tasks '())

(column
  (on-mount
    (unless loaded?
      (set! tasks (await (async (fetch-tasks))))
      (set! loaded? #t)))
  (label (if loaded? (number->string (length tasks)) "Loading…")))
```

Here `fetch-tasks` is your read procedure. Each rebuilt view schedules its
own mount. Retaining `loaded?` across [live edits](live.md) prevents a second
fetch once the first succeeds. Disposal cancels a queued mount and drops
pending results. Work that has already started can still finish.

## Controls and bindings

The [widget catalog](widgets.md) maps every generated constructor to its
native Qt class and default binding. For example, `(calendar day)` binds
`selectedDate` to a reactive QDate using the zero-argument `selectionChanged`
signal. `(calendar day (bind selectedDate clicked))` commits on clicks instead.

Use a reactive variable as the state argument. Changes flow in both
directions. Each control returns its native Qt object. Follow the positional
arguments with optional `properties`, `bind` and `on` clauses.

| Form | Behavior |
| --- | --- |
| `(slider state)`, `(dial state)`, `(scroll-bar state)` | A drag updates continuously and makes one undo step. |
| `(double-spin-box state)` | Fractional values with configurable `decimals` and `singleStep`. |
| `(spin-box state)` | Integer QSpinBox. Use `minimum` and `maximum` to set the range. |
| `(text-field state)`, `(password-field state)` | QLineEdit. By default user edits update state immediately via `textEdited`. The password field masks its text. |
| `(text-area state)` | QPlainTextEdit bound to `plainText`. |
| `(checkbox title state)`, `(radio-button title state)` | Bind a boolean to `checked`. Qt handles radio button exclusivity. |
| `(combo-box choices state)` | A list of `(label . data)` pairs binds the selected data. Plain labels bind the zero-based index, with −1 for no selection. |
| `(list-widget choices state)` | A fixed list of labels with a reactive zero-based row index. |
| `(date-edit state)`, `(calendar state)`, `(time-edit state)`, `(date-time-edit state)` | Bind a QDate, QTime or QDateTime as appropriate. |
| `(font-combo-box state)`, `(key-sequence-edit state)` | Bind a QFont or QKeySequence. |
| `(text-edit state)`, `(text-browser expression)` | Edit HTML or display it in a browser. |
| `(progress-bar expression)`, `(image expression)` | Display a number or an image. The image source can be a filename string or a QPixmap. Both expressions are one-way. |
| `(separator)` | A horizontal QFrame. |
| `(tool-button title)`, `(action title)` | A QToolButton or a QAction. Add the action to a menu or toolbar with Qt. |

A two-way control also accepts a pair of procedures in the state position,
as in `(slider (read write!) (properties (maximum 255)))`. Here `read`
takes no arguments and `write!` takes the new value.

### Override a constructor binding

Use `(bind property signal)` to keep the positional state and replace the
default binding. The constructor resolves the override before connecting any
signals. This also works with a pair of read and write procedures.

```scheme
(define-reactive name "")
(text-field name)                               ; every user edit
(text-field name (bind text editingFinished))   ; Enter or focus loss
(text-field name (bind text returnPressed))      ; Enter only
```

The local draft stays in the field until the chosen signal fires. Changes
from the model still update the field immediately. For example, see the
[mixer's hex editor](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/mixer.scm).

Grouping and update frequency are independent. Leaving out `group` inherits
the constructor's grouping. Use `(group #f)` to disable it or name a new
pair of start and finish signals.

```scheme
(define-reactive level 50)
(slider level)                                            ; one undo per drag
(slider level (bind value valueChanged (group #f)))        ; one undo per change
(slider level (properties (tracking #f)))                 ; update on release
```

A combo box uses item data when every choice is a pair. Plain labels,
mixed lists and empty lists keep index binding. Use an explicit binding
to select by index or text even when the choices carry data.

```scheme
(define choices '(("Small" . 101) ("Large" . 205)))
(define-reactive index 1)
(define-reactive size "Large")
(define-reactive size-id 205)

(combo-box choices size-id)
(combo-box choices index (bind currentIndex currentIndexChanged))
(combo-box choices size (bind currentText currentTextChanged))
```

For `currentData`, use unique Qt-compatible values such as integers or
strings. The binding selects the first matching item by data. An unavailable
ID clears the selection and leaves the model value intact.

A constructor with one two-way binding can switch the bound property.
If a custom constructor declares several, the short form matches the
property name. Each default accepts one override.

### Lists of records

Use `list-view` for changing data. It shares the [table](tables.md) rules
for rows, keys and single selection. In this example, choosing Bo sets
`person-id` to `8`. If Bo moves to the first row, Bo stays selected.

```scheme
(import (scheme base) (reactive) (reactive qt))

(define-reactive people '((7 "Ada") (8 "Bo")))
(define-reactive person-id 7)

(application
  (list-view
    (rows people)
    (key car)
    (selection person-id)
    (value (person) (cadr person))))
```

Pass a list or vector to `rows`. Each key must be unique. Removing the
selected key clears the selection to `#f`. Omit `selection` to let the
view track selection locally. For unique strings, `(list-view (rows names))`
uses each string as both key and label. Without `rows`, `(list-view)`
still creates a native QListView for use with your own Qt model.

### Define a binding

For any native control use `(bind property signal state)`. After the signal
fires, the binding reads the named Qt property. This works even when the
signal has no arguments. Updating the widget from state suppresses that
binding's own write-back. Other listeners still receive the signal.
Use `(bind property signal read write!)` for separate procedures.

```scheme
(import (ocotillo python)
        (only PySide6.QtWidgets QSlider QDial)
        (only PySide6.QtCore Qt))

(define-reactive volume 25)

(widget (QSlider Qt.Horizontal)
  (properties (maximum 100))
  (bind value valueChanged volume
    (group sliderPressed sliderReleased)))

(define-widget (gain-knob state) (QDial)
  (properties (maximum 100) (notchesVisible #t))
  (bind value valueChanged state
    (group sliderPressed sliderReleased)))

(gain-knob volume (properties (maximum 120)))
```

`define-widget` defines a constructor macro. The native constructor runs once
per instance. Caller properties override defaults before watches start.
Use distinct parameter names for arguments and literal Qt property names.

A `group` clause creates a fresh token at the first signal and releases it
at the second. Outside that interval each change is a separate step.
`(call-with-undo-group token thunk)` also works inside a batched `on` handler.
Each history remembers the token of its pending writes until commit.
Mixed groups in one batch form a single separate step. Adjacent steps with
the same token merge. Returning to the starting value removes the step.

### Containers and painting

| Form | Behavior |
| --- | --- |
| `(grid width child ...)` | Fill a positive number of columns in row order. |
| `(form (title field) ...)` | Create a QFormLayout with one labeled field per row. |
| `(group-box title child ...)` | Place a column inside a titled QGroupBox. |
| `(stack child ...)`, `(splitter child ...)` | QStackedWidget or QSplitter. |
| `(scroll-area child)` | One resizable child inside a QScrollArea. |
| `(tabs (title page) ...)` | A QTabWidget with a title per page. |

Put properties and handlers before the children. For `tabs`, `stack`,
`tab-bar` and `tool-box`, an optional `(selection page)` binds the zero-based
page index in both directions. This is shorthand for
`(bind currentIndex currentChanged page)`.

```scheme
(define-reactive page 0)
(define-reactive name "")
(tabs
  (selection page)
  ("Profile" (form ("Name" (text-field name))))
  ("Preview" (label name)))
```

A separate tab bar and stack can share one variable. Clicking Preview
sets `page` to `1` and switches the visible widget. Setting `page` to `0`
returns both controls to Profile.

```scheme
(column
  (tab-bar (selection page) "Profile" "Preview")
  (stack (selection page) (text-field name) (label name)))
```

`tool-box` takes the same `(title widget)` pairs as `tabs`. Supply the pages
at construction so Qt can apply the initial selection. The empty
`(tab-bar)` and `(tool-box)` forms remain available for manual population.

`(with-painter (painter device) body ...)` creates a QPainter for the device
and ends it when the body exits, including on error. The [lighting
demo](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/demos/cues.scm) draws into a QPixmap and displays it with `image`.
