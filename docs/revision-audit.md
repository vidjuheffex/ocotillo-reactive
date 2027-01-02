# Milestone 6A · Development state across revisions

## Shared development infrastructure

Run `uv run --locked python tests/test_revision_audit.py` to exercise the
development overlay without either renderer. All 14 tests are required to
pass. The original audit below records behavior before the implementation.

Hosts select `ocotillo_reactive.LIVE_DIR` before loading application libraries
and import the private `(reactive revision)` library. Application code keeps
using `(reactive)`. The portable library and public facade require no host API.

```scheme
(define scope (make-revision-scope))
(call-with-revision scope load-application!)
(call-with-revision scope
  (lambda ()
    (reload-library! '(shot))
    (validate-view!)))
(dispose-revision-scope! scope)
```

Use one scope per complete reload unit. On each revision, reevaluate all
libraries owned by that scope. Entries absent from the new evaluation are
retired. Keep unrelated units in separate scopes. A host already running
inside an Ocotillo reload transaction uses `stage-revision!` in place of
`call-with-revision`. Stage once per transaction. Keep validation synchronous
and return to the event loop only after commit or rollback.

| Capability | Implemented behavior |
| --- | --- |
| Mutable state | Module, binding name and declaration kind select the cell. Local declarations stay fresh. |
| Computed state | Replace the expression on the retained node, detach obsolete dependencies, invalidate readers and check observed expressions before publication. |
| Watchers | Delay initial and changed callbacks until commit. Retire the old scope first. Unchanged external observers receive no duplicate value. |
| History | Match a recreated history through a retained cell. Preserve undo, redo, labels and counts. Reject incompatible limits and reloads during an existing document edit. |
| Rollback | Restore values, graph edges, expressions, history stacks and watcher registration from a journal. Run candidate cleanup in reverse order. |

### Boundaries

The implementation uses a first-write journal instead of copying the whole
graph. Synchronous validation sees tentative values. Notifications wait for
commit. Objects mutated internally without a reactive assignment, external
I/O and callbacks that fail after publication are outside this rollback
boundary. Hosts must manage renderer resources separately.

A new document binding acquires the old history when its first compatible
retained cell is defined. Read the history after declaring its cells.
A document with no surviving cells starts fresh. Changed ownership or
a changed limit may require a fresh scope. Retry an interrupted reload
after the open edit ends. Dispose scopes on engine replacement.

## Baseline audit

Reactive 0.9.0 with Ocotillo Scheme 0.17.3 passed five characterization
checks. Three target checks originally failed for redo, external computed
subscriptions and rollback. The tests now assert the corrected behavior.

The fixture models Cairn's `src/app/state.scm` in a temporary Scheme library.
Frame and scrub target live outside the 200-step document history. Selected
track belongs to it. A synthetic playhead switches sources during a scrub,
adding 100 or 200 to distinguish revisions. A separate observer outlives
the module. This exercises real library replacement without Cairn, a native
decoder, a renderer or an application registration protocol. The original host supplied its own retention table and cleanup lists.
The acceptance suite now uses the shared scope.

### Original capability matrix

| Capability | Observed behavior | Remaining work |
| --- | --- | --- |
| Mutable identity and value | The development `define-reactive` passes the defining module and binding name to the host through `binding-module` and `retain-cell`. Frame stays at 8. Redo on the original history writes through to the new selection binding, demonstrating shared cell identity. | Share storage and its lifecycle across hosts. Local definitions should stay fresh. |
| Computed replacement | `define-computed` allocates a new cell. The original external observer receives only 100, missing 200 on commit and 207 on the next frame. | Preserve downstream edges while replacing the expression. |
| Dependency reconciliation | Core `evaluate!` forgets prior sources and tracks new reads. Changing frame during a scrub causes no extra evaluation. Ending the scrub restores the edge. | Apply that process to edited expressions and preserve the committed graph on failure. |
| Watchers | `on-dispose` collects idempotent stops. Explicit commit cleanup leaves exactly one callback on the next change. During validation both generations run. | Stage initial callbacks and suppress double delivery until publication. |
| Undo and redo | Each cell captures its history on construction. Reexecuting `make-history` creates a second, empty stack. Redo through the new binding returns no selection. | Keep the document history and its cells together, including redo, labels and counts. |
| Rollback | After rejection the old formula returns 104 and only the old watcher receives the next update. Frame 4 survived. Both watchers already emitted 104 and 204. | Isolate values, pending edits, graph mutations and notifications during validation. Disposal alone cannot retract callbacks. |
| Ocotillo transactions | The fixture uses `call-with-reload-transaction`, `reload-library!` and commit/rollback hooks. Both cleanup paths run. | No demonstrated need to change Ocotillo. Test other host paths separately, including `Session.reload(validate=...)`. |

### Original architecture recommendation

1. **Reactive** should own a private development scope per engine and session.
   Move the module table pattern from Qt's `live/program.sld` into that scope.
   Infer ownership from declarations in the development facade. Include binding
   kind in compatibility checks. Preserve untouched owners, prune removed
   declarations after successful evaluation and start fresh on rename, kind
   change, explicit reset or engine replacement. Keep production imports and
   the public API unchanged.
2. **Reactive** should stage candidate cells and computed expressions against
   a separate graph. On commit, update compatible nodes in place, detach old
   sources, invalidate dependents and reconcile reads before delivering one
   settled update per changed observer. Retire replaced watchers before
   activating new ones. On failure discard staged state and run candidate
   disposers in reverse order. A batch alone still mutates live state.
3. **Reactive** should resolve explicit document histories before executing
   edits. Prototype recognizing module-level `make-history` through development
   expansion and matching retained cell ownership. Verify multiple documents
   and changed limits before relying on this mapping. Avoid matching by
   construction order. Defer reload during an open edit until safe semantics
   are tested.
4. **Ocotillo** owns declaration provenance, module replacement and the
   transaction boundary. Register cleanup and publication with existing hooks.
   Escalate only a reproducible failure such as missing provenance for a
   specific declaration. Keep validation fallible and publication minimal.
5. **Bamboo and Reactive Qt** should each select the same development scope,
   validate views, then publish or dispose renderer resources. Frameworks own
   timers, native handles and side effects outside Reactive. Keep candidate
   rendering separate from externally visible watcher effects. Verify repeated
   edits, removals, failed builds and retry in both hosts before running
   Cairn's actual shot, playback, selection and undo workflow.
