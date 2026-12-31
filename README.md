<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://raw.githubusercontent.com/vidjuheffex/ocotillo-reactive/main/docs/assets/logo-dark.png">
    <img alt="Ocotillo" width="160" src="https://raw.githubusercontent.com/vidjuheffex/ocotillo-reactive/main/docs/assets/logo.png">
  </picture>
</p>

# Ocotillo Reactive

Reactive variables, computed values, undo and flows for
[Ocotillo Scheme](https://github.com/vidjuheffex/ocotillo).
Add native Qt widgets when you need a desktop interface.

[Documentation](https://vidjuheffex.github.io/ocotillo-reactive/) ·
[Examples](https://github.com/vidjuheffex/ocotillo-reactive/tree/main/demos) ·
[Apache 2.0](https://github.com/vidjuheffex/ocotillo-reactive/blob/main/LICENSE)

## Choose a package

With Python 3.12–3.15, run one of these commands in your project.

| To use | Install |
| --- | --- |
| State and flows without Qt | `uv add ocotillo-reactive` |
| State, flows and native Qt widgets | `uv add ocotillo-reactive-qt` |

**Upgrading a Qt project from 0.1.0?** Replace `ocotillo-reactive` with
`ocotillo-reactive-qt` in your dependencies. Your Scheme imports stay the same.

For other Scheme implementations, see the
[standalone source archive and requirements](https://vidjuheffex.github.io/ocotillo-reactive/standalone/).

## Track asynchronous reads

Import `(reactive resource)` with `(reactive)` and `(ocotillo futures)`
on Ocotillo. A resource starts immediately on the active event loop.

```scheme
(define-reactive query "north")
(define (lookup text) (async (string-length text)))
(define-resource result (lookup query))
(watch (resource-status result)
  (lambda (status)
    (when (eq? status 'ready) (display (resource-value result)))))
```

Read dependencies while constructing the future. In this example, reading
`query` as an argument registers the dependency. Reading it for the first
time inside an asynchronous task is too late.

- `loading?` and `failed?` report the current state. `resource-value` keeps the
  last successful value through reloads and failures. It starts as `#f`.
- `resource-status` returns `loading`, `ready`, `failed`, `cancelled` or `disposed`.
  Use the status to distinguish a successful false result. `resource-error`
  returns the current failure reason.
- `refresh!` retries. `cancel!` withdraws the observer until the next dependency
  change or refresh. `dispose-resource!` permanently stops tracking. Component
  removal runs disposal automatically.
- A superseded load cannot publish a late result. A transport can register a
  zero-argument abort procedure with `(resource-cancel-hook)` during setup.
  Without a transport hook the underlying work may still run.

Use `define-reactive` for both document and UI state. Wrap actions in
`undoable` to record them. Add `batch` when watchers should see only the
final values. Resource status updates stay outside history.

```scheme
(define-reactive count 0)
(define (increment)
  (undoable (set! count (+ count 1))))
```

## Write through a mutation

Use `(reactive resource)` for writes too. Pass a procedure returning a
future. Call the mutation like a procedure, and read its status reactively.

```scheme
(define-mutation add-task create-task (invalidate tasks))
(add-task "Review the draft")
```

`pending?` stays true until completion. `failed?`, `mutation-error` and
`mutation-value` expose the outcome. `retry!` repeats a failed call.
An ordinary mutation rejects overlapping submissions. Disable the submit
button while pending. Use `(invalidate resource ...)` to refresh reads on
success. For an optimistic preview, provide `(optimistic preview!)` before
the optional invalidation clause. The preview receives the write arguments
and returns a zero-argument rollback procedure that runs on failure.
Disposal withdraws the observer. It cannot reverse a dispatched write.

For whole-document saves, use snapshot mode.

```scheme
(define-mutation save save-board (snapshot initial))
(watch tasks save)
```

The service receives the last acknowledged snapshot and the latest requested
snapshot. It returns true for acceptance or false for a conflict. The
mutation serializes saves and coalesces queued edits. On conflict, further
writes stop until the component is recreated with a fresh snapshot.
`mutation-status` returns idle, pending, ready, failed, conflict or disposed.

## Bind browser elements

In a Scheme program compiled to JavaScript, import `(reactive dom)` alongside
`(reactive)`. The core package includes both libraries.

```scheme
(import (scheme base) (ocotillo javascript) (reactive) (reactive dom))
(define document (js-global "document"))
(define output (.getElementById document "total"))
(define-reactive count 0)
(define stop! (bind-text! output (number->string count)))
(set! count 1)
(stop!)
```

Each binding evaluates the element once, writes immediately and watches the
expression for changes. Call the returned procedure before removing the element.
Use `bind-text!` for plain text, `bind-value!` for string values, and
`bind-checked!` or `bind-disabled!` for booleans. Updates flow from state to
the element. Use `sync-value!` and `sync-checked!` with writable variables for two-way
updates on input and change. Stopping a two-way binding removes its listener.

Use `bind-hidden!` to hide an element while preserving its state.
For dynamic content, place a `<template id="results"></template>` marker
in the page and render before it with `bind-sxml!`.

```scheme
(define marker (.getElementById document "results"))
(define-reactive names '())
(define stop-results!
  (bind-sxml! marker
    (if (null? names)
        '()
        `(ul ,@(map (lambda (name) `(li ,name)) names)))))
(set! names '("Ada" "Grace"))
```

A region accepts text, numbers, supported HTML elements and lists of
siblings. An empty list clears it. Strings always become text nodes.
The renderer accepts a limited set of tags and attributes. It rejects
unsupported forms, including scripts, raw styles and string event handlers.

Use `action` for a callback body or a one-argument procedure for `onclick`, `oninput` and `onchange`. A `ref`
procedure receives the node during construction and can attach bindings.
Calling `stop-results!` stops the outer watcher and clears the region.
Removing a node disposes listeners and bindings registered through
`on-dispose` during construction. Pass a stable procedure to `ref` to
keep its bindings across updates.

### Keep a row's identity

Use a stable string or exact integer key when inserting or reordering rows.

```scheme
(define (row id label)
  `(li (@ (key ,id))
     ,label (input (@ (aria-label "Note")))))
```

Keys are unique among siblings and stay out of HTML. A matching key and
tag reuse the node. Unkeyed siblings match by position and tag. The
renderer moves siblings around a focused subtree so reordering preserves
focus and text selection. Unchanged value attributes leave local edits
alone. Changing the declared value can overwrite an edit. Removing the
row or changing its key or tag discards its local DOM state.

### Compose client components

A component is an ordinary procedure that returns SXML. Import
`(reactive)` and `(reactive dom)` on the JavaScript target.

```scheme
(define (counter title)
  (define-reactive count 0)
  (define-reactive name title)
  `(section
     (input (@ (value ,(bind name))))
     (button (@ (onclick ,(action (set! count (+ count 1))))) "+")
     (output ,(reactive name) ": " ,(reactive count))))

(define-reactive ids '("A" "B"))
(define (row id) (keyed id (counter id)))
(define stop-counters! (bind-sxml! marker (map row ids)))
```

A direct call such as `(counter "A")` creates fresh state whenever its
enclosing expression runs. Inside the returned SXML, `reactive` watches a
child or property independently. Use `bind` for writable value and checked
properties. A component can return several siblings or an empty list.

For a list that changes, `(keyed id (counter id))` runs the procedure
on first insertion. A stable key and factory procedure preserve that
instance across moves. Arguments are initial values. Pass a getter and
read it inside `reactive` for a live input. Removing an instance stops
its registered effects and listeners. Reinserting it starts fresh.

## Watch a computed value

Save this as `total.scm` and run `uv run ocotillo total.scm`.
The watcher prints 30, 50 and 30 again after undo.

```scheme
(import (scheme base) (scheme write) (reactive))

(define-reactive quantity 3)
(define-computed total (* 10 quantity))
(define stop! (watch total (lambda (value) (display value) (newline))))

(undoable (set! quantity 5))
(undo)
(stop!)
```

## Build a Qt interface

With `ocotillo-reactive-qt` installed, save this as `dinner.scm` and run
`uv run ocotillo dinner.scm`. Each click updates the number of places and enables Undo.

```scheme
(import (scheme base) (reactive) (reactive qt))

(define-reactive guests 0)
(define-computed places (+ guests 1))

(application
  (window "Dinner table"
    (label (string-append "Places to set: " (number->string places)))
    (button "Invite a guest"
      (on clicked () (undoable (set! guests (+ guests 1)))))
    (button "Undo" (properties (enabled can-undo?))
      (on clicked () (undo)))))
```

See [Getting started](https://vidjuheffex.github.io/ocotillo-reactive/getting-started/)
for installation and [the widget catalog](https://vidjuheffex.github.io/ocotillo-reactive/widgets/)
for the available controls.
