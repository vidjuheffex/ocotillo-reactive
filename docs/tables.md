# Reactive tables

`(reactive qt)` exports `table-view` and `table-column`. The declarative
form accepts a reactive list or vector of rows. Give `key` a procedure that
returns a unique stable key for each row. By default the row itself is the
key. The optional `selection` variable holds one key or `#f` for no selection.

```scheme
(import (scheme base) (reactive) (reactive qt))

(define-reactive titles '#("House lights" "Blue hour"))
(define-reactive order '#(0 1))
(define-reactive cue 0)

(table-view
  (properties (minimumWidth 350) (verticalHeaderVisible #f) (rowHeight 30))
  (rows order)
  (selection cue)
  (column "Cue name" (width 'stretch)
    (value (id) (vector-ref titles id))
    (edit (id text)
      (unless (string=? text "")
        (let ((copy (vector-copy titles)))
          (vector-set! copy id text)
          (set! titles copy))))))
```

With records, add `(key record-id)` after `rows`. The `value` expression
receives the row. The optional `edit` handler receives the stable **key**
and the proposed **text**, even when the view is sorted. Write accepted
values to reactive state. Leaving state unchanged restores the previous
cell value. Columns without an editor stay read-only. Editable numeric
values sort numerically. A selection change reuses the cached rows.

Use `verticalHeaderVisible` to show or hide the row numbers and `rowHeight`
to set the default row height in positive pixels. Both properties follow
reactive expressions. Place an optional `width` before the column's `value`.
Stretch columns share the available space. A positive integer such as
`(width 80)` sets the initial width in pixels. Users can resize that column
and row updates preserve the new width. Omit `width` for Qt's default.

For dynamic columns use the procedural form
`(table-view rows-thunk key-proc columns)` and
`(table-column title accessor [sort-accessor [editor [width]]])`.
Use `#f` for omitted options, as in `(table-column "Name" car #f #f 'stretch)`. The rows thunk must
return a Scheme list. Each accessor receives a row. Read-only cells use
`display` for text. An optional sort accessor supplies a typed Qt sort value.
Click headers to sort. Clearing the sort restores the supplied list order.

Both forms create a native QTableView backed by QStandardItemModel and
QSortFilterProxyModel. Use the view on the Qt thread.

Keys are unique, stable Scheme values compared with `equal?` (`#f` is allowed).
All keys and cell values are evaluated before model mutation. Duplicate keys
or an invalid row list raise without changing the previous model. Reactive
dependencies in both `rows-thunk` and accessors trigger refreshes. Keep key
procedures stable and free of side effects. The selected/current row's key is
preserved across reorder, refresh, and sorting when present. When that key is
absent, **both selection and current index are cleared**. A cell update keeps
the existing rows. Use keys for identity because indexes can change on moves.
The watch stops on view destruction or construction-scope `on-dispose`.
The library imposes no application-specific editing or playback policy.

To bind selection to application state, pass two additional procedures in this form.
`(table-view rows-thunk key-proc columns selection-read selection-write!)`.
`selection-read` returns a Scheme list containing zero or one stable key.
`selection-write!` receives that same shape after native selection changes.
An empty list means no selection, and `'(#f)` selects the valid key `#f`.
The callbacks run on the Qt thread. Writes are batched, and reflection into Qt
does not echo the value back to the writer. Refreshes publish only the final
selection, suppressing transient deselection while replacing model rows.
If a requested key is absent, the view clears selection and calls the writer
with `'()`. A selection-only change leaves the existing model rows intact.
Disposal stops both directions of the binding.

```scheme
(define-reactive selected-projects '(7101))
(define-computed detail
  (if (null? selected-projects) "Select a project"
      (project-detail projects (car selected-projects))))

(define project-table
  (table-view (lambda () projects) project-id columns
    (lambda () selected-projects)
    (lambda (keys) (set! selected-projects keys))))

(define page
  (column project-table (label detail)))

;; Configure the native table directly.
(.setMinimumHeight project-table 275)
```
