# Reactive library reference

## How it works

A reactive variable is read and assigned as any variable is: `count` is a
number, `(* count price)` is a multiplication, and `(set! count 3)` is the
`set!` of `(scheme base)`.

Scheme can't make reading or assigning a variable do anything, so `count`
isn't one. It's a keyword, which `define-reactive` defines with
`identifier-syntax`: written alone it stands for reading a cell that holds
the value, and `(set! count 3)` for assigning the cell.

```scheme
(define-syntax count
  (identifier-syntax
    (_ (cell-ref cell))
    ((set! _ value) (cell-set! cell value))))
```

So the library sees each read and each assignment. A read while an
expression is evaluated is noted: the expression used that variable. That
is how `total` is known to follow from `count` and `price`. A read in a
procedure that the expression calls counts too. What an expression used is
what it read the last time it was evaluated, so one that takes a branch of
an `if` doesn't follow the variables of the other branch.

An assignment marks what used the variable, and what used that, as out of
date. Then each watcher whose value is different is called, in the order
they were made. A label is a watcher that sets its text. In a batch, such
as a button's body, the watchers are called once, at the end.

A computed variable that is out of date is evaluated again when it's next
read, by a watcher or by the program, and not before. So one that nothing
reads isn't evaluated, and one is left as it is by an assignment to a
variable it didn't use. An error in its expression is raised from the read,
and the next read evaluates it again.

- Assigning a variable a value `equal?` to the one it has leaves what
  follows from it as it is.
- An ordinary variable isn't followed. A computed variable that uses one
  sees its new value when it's next evaluated, which takes an assignment to
  a reactive variable it used.
- A computed variable can't be assigned: `(set! total 5)` is a syntax
  error.
- A library can export the variables, as it can any keyword, and a program
  that imports a reactive variable can assign it. R7RS has that as an error
  for a variable.
- At the top level of a program a variable is defined above the forms that
  use it, as a macro is.

## Undo

The cart has an Undo button, and no code that undoes anything:

```scheme
(button "Undo" (undo))
```

Each assignment to a reactive variable goes through the library, so the
library notes it, with the value the variable had. `(undo)` gives the
variables of the last step those values back, and what follows comes up to
date as it does after any assignment: the total, the two labels, and which
buttons are enabled. `(redo)` makes the step again.

A step is what was assigned from one update to the next: a button's body,
the part of a flow between two waits, or one assignment outside both, with
what the watchers assigned for it. So one click on Undo takes back one
click, whatever that click assigned.

`can-undo?` and `can-redo?` are read as computed variables are, and
followed as they are. That is how the cart's two buttons are enabled only
while they'd do something:

```scheme
(enabled-when can-undo? (style 'quiet (button "Undo" (undo))))
```

- Undo assigns variables, and that's all it does. It can't take back a
  charge, so the cart's checkout calls `(forget-history)` once the charge
  is made, which leaves nothing to undo.
- Every reactive variable is part of a step. A program can't leave one
  out.
- An assignment discards what was undone: there's nothing to redo after it.
- A step that leaves each variable with the value it had isn't a step.
- The last 100 steps are kept. A step holds the values its variables had,
  also for a variable local to a body that has since returned.
- A watcher may assign a variable when a step is undone, as it may after
  any assignment. If that gives the variable the value the undo gave it,
  the step can still be redone. Any other value is a step of its own, and
  leaves nothing to redo.

## Flows

`checkout` asks a question and uses the answer on the next line. A Qt
program can't wait for an answer where it asks: the click that answers is
delivered by Qt's event loop, and the event loop only runs again once the
button's procedure has returned.

`define-flow` defines a procedure that can wait part way. A call runs it as
far as its first question and returns, so Qt gets back to its event loop
with the dialog showing. When the dialog is closed the flow goes on from
where it was, and `(ask "Your name?")` returns what was typed.

`ask` is an ordinary procedure. A flow can call it from its body or from a
procedure the body calls, however many calls down, and nothing on the way is
written differently for it.

`(leave)` ends the flow, as `checkout` does when it has no name to charge.
It's a syntax parameter of SRFI 139 that `define-flow` adjusts for its
body, so it belongs to the flow it's written in, also from a procedure
written there. Anywhere else it's a syntax error, where a procedure of that
name could only fail once the program ran.

`ask`, `confirm` and `notify` are made with `await`, which is the one way a
flow waits. It takes a procedure that sets the question up and is given
`resume`, the procedure to call with the answer:

```scheme
(define (wait milliseconds)
  (await (lambda (resume)
           (QTimer.singleShot milliseconds (lambda () (resume #t))))))

(define-flow (count-down)
  (do ((n 3 (- n 1)))
      ((= n 0))
    (set! count n)
    (wait 1000))
  (set! count 0))
```

A flow is a coroutine generator of
[SRFI 158](https://srfi.schemers.org/srfi-158/srfi-158.html). Ocotillo's
continuations only escape, so it runs one on a thread of its own, which
takes turns with the thread that called it: while the flow runs Qt waits,
and while Qt runs the flow waits. Three things follow.

- A flow's body mustn't make or use a widget, since a Qt widget belongs to
  Qt's thread. The procedure given to `await` is called in Qt's thread, so
  that is where a flow's widgets are made, shown and read. `ask`, `confirm`
  and `notify` do this.
- What a flow assigns shows up when it next waits, or when it ends, as a
  button's assignments do when its body ends. The labels are set then, in
  Qt's thread. A computed variable doesn't wait: `total` is 0 on the line
  after `(set! count 0)`. A flow that reads one evaluates its expression in
  the flow's thread, so an expression that uses a widget would be using it
  from there.
- A flow whose wait is never answered doesn't go on, and can keep its
  thread until the program ends.

An error in a flow is raised from the call that started it or from the
answer that it went on with. In a Qt program that is a button's or a
dialog's signal, so Qt reports the error and the program goes on.

## The forms

`(reactive)` is in `src/ocotillo_reactive/scheme/reactive.sld`. It doesn't use Qt.

| Form | |
| --- | --- |
| `(define-reactive name value)` | Defines a variable whose assignments bring what follows from it up to date. |
| `(define-computed name expression)` | Defines a variable whose value is the expression's. The expression is evaluated when the variable is read, if it hasn't been since a reactive variable it used was assigned. |
| `(watch expression procedure)` | Calls the procedure with the expression's value now, and again each time the value has changed after an assignment. Returns a procedure that stops the watcher. |
| `(batch body ...)` | Evaluates the body and calls the watchers once at the end, in place of after each assignment. A computed variable read in the body has followed the assignments before the read. |
| `(undo)` | Takes back the last step that hasn't been undone: each variable assigned in it has the value it had before. Without one it does nothing. |
| `(redo)` | Makes the step that was last undone again. Without one it does nothing. |
| `can-undo?`, `can-redo?` | Whether `(undo)` and `(redo)` have a step. Read and followed as computed variables are. |
| `(forget-history)` | Leaves nothing to undo or redo. The variables keep their values. |

`define-reactive` and `define-computed` also work in a body, where the
variables are local to it.

`(reactive flow)` is in `src/ocotillo_reactive/scheme/reactive/flow.sld`. It doesn't use Qt either.

| Form | |
| --- | --- |
| `(define-flow (name formal ...) body ...)` | Defines a procedure that starts the body as a flow. A call returns when the flow first waits, or when it ends without waiting. |
| `(await ask)` | Calls `(ask resume)` in the thread of whoever started or resumed the flow, and waits. It returns the value that `resume` is called with, there and then or later. An error in `ask` is raised from `await`. |
| `(leave)` | Ends the flow whose body it's written in. Outside a flow's body it's a syntax error. |

`(reactive qt)` is in `src/ocotillo_reactive/scheme/reactive/qt.sld`. The forms from `label` to
`window` make a PySide6 widget, the next two take one and return it, and
the last three are called from a flow.

| Form | |
| --- | --- |
| `(bind-property! widget read show signal receive!)` | Calls `(show widget (read))` initially and when its reactive dependencies change. Calls `(receive! widget arg ...)` for native signal emissions, suppressing write-back while applying the model. Returns the widget. The binding stops on widget destruction or live-view disposal. |
| `(label expression)` | Shows the expression's value as `display` writes it, and shows it again when it changes. |
| `(button title body ...)` | Evaluates the body each time it's clicked. The body is a batch. |
| `(column child ...)` | Arranges widgets from top to bottom. |
| `(row child ...)` | Arranges widgets from left to right. |
| `(window title child ...)` | A column with a title and a margin. |
| `(style name widget)` | Draws the widget in the style of that name: `'heading` or `'caption` for a label, `'primary` or `'quiet` for a button. Another name is an error. |
| `(enabled-when expression widget)` | Enables the widget while the expression's value isn't `#f`, and disables it while it is. |
| `(define-ui widget)` | Shows the widget and runs Qt's event loop. It returns when the window is closed. |
| `(ask question)` | Shows the question with a line to type on. Returns what was typed, or `#f` if the dialog was cancelled or closed. |
| `(confirm question)` | Shows the question with Yes and No. Returns `#t` for Yes, and `#f` for No or if the dialog was closed. |
| `(notify message)` | Shows the message, and returns when it's dismissed. |

A dialog is modal: the other windows don't take clicks while it's open.
Enter presses its OK or Yes. It has the title of the window that
`define-ui` showed.

A label's expression can be anything:

```scheme
(label (string-append "Items: " (number->string count)))
```

Importing `(reactive qt)` makes the Qt application, unless the program
already has one. The one it makes has the library's look: Qt's Fusion
style, which draws the same on each system, under a style sheet that names
every colour it uses. So the cart is light also where the system is dark. A
program that makes its own application before the import keeps the look it
has, and `style` then does nothing that can be seen.

A widget is the PySide6 object, so a program that imports `(scheme python)`
can call its methods, and a watcher can keep one of its properties up to
date:

```scheme
(define more (button "+" (set! count (+ count 1))))
(watch count
  (lambda (count)
    (.setToolTip more (string-append (number->string count) " in the cart"))))
```

A label follows its expression for as long as the label lasts. Its watcher
stops when Qt destroys the label, with its window or on its own, and it
doesn't keep the label alive. The same goes for a widget and the expression
of its `enabled-when`. A watcher that a program makes with `watch` lasts
until the program stops it.
