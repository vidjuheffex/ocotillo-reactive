"""Characterize development revisions without a renderer or a sibling checkout."""

import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from ocotillo.embedding import Session
from ocotillo_reactive import LIVE_DIR


class RevisionAudit(unittest.TestCase):
    """Exercise Cairn's playhead and document boundaries in a real library."""

    def setUp(self):
        directory = TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        (self.root / "sink.sld").write_text("""
          (define-library (sink) (import (scheme base)) (export event-sink)
            (begin (define event-sink (make-parameter #f))))
        """)
        self.session = Session(library_path=[LIVE_DIR, self.root])
        self.run_scheme = self.session.eval
        self.events = []
        self.run_scheme("(import (scheme base) (reactive) (ocotillo reload) (reactive revision) (sink))")
        self.session["emit!"] = self.events.append
        self.session["load-state!"] = lambda: self.run_scheme("(import (shot))")
        self.run_scheme("""
          (event-sink emit!)
          (define scope (make-revision-scope))
        """)
        self.write(1)
        self.run_scheme("""
          (call-with-revision scope load-state!)
          (define original history)
        """)
        self.assertEqual(self.events, [100])

    def write(self, version):
        """Replace the app module, changing its computed playhead formula."""
        (self.root / "shot.sld").write_text(f"""
          (define-library (shot)
            (export history frame scrub-target selected playhead observe)
            (import (scheme base) (reactive) (sink))
            (begin
              (define-reactive frame 0)
              (define-reactive scrub-target #f)
              (define history (make-history (history-limit 200)))
              (define prior (current-history))
              (current-history history)
              (define-reactive selected #f)
              (current-history prior)
              (define-computed playhead (+ {version * 100} (or scrub-target frame)))
              (define (observe handler) (watch playhead handler))
              (define stop (watch frame (lambda (n) ((event-sink) (+ {version * 100} n)))))))
        """)

    def revise(self, validate="(values)"):
        """Reload and validate the complete scope in one transaction."""
        self.write(2)
        self.run_scheme(f"""
          (call-with-revision scope
            (lambda () (reload-library! '(shot)) {validate}))
        """)

    def test_retained_cells_keep_the_original_history(self):
        self.run_scheme("(set! frame 8) (undoable (set! selected 7)) (undo original)")
        self.revise()
        self.assertEqual(self.run_scheme("frame"), 8)
        self.assertTrue(self.run_scheme("(history-can-redo? original)"))
        self.assertTrue(self.run_scheme("(history-can-redo? history)"))
        self.run_scheme("(redo original)")
        self.assertEqual(self.run_scheme("selected"), 7)
        self.run_scheme("(undo original)")
        self.assertFalse(self.run_scheme("selected"))

    def test_commit_stops_the_old_watcher(self):
        self.revise()
        self.run_scheme("(set! frame 3)")
        self.assertEqual(self.events, [100, 200, 203])

    def test_rollback_stops_candidate_without_leaking_writes_and_callbacks(self):
        with self.assertRaisesRegex(Exception, "rejected"):
            self.revise('(set! frame 4) (error "rejected")')
        self.assertEqual(self.run_scheme("playhead"), 100)
        self.run_scheme("(set! frame 5)")
        self.assertEqual(self.events, [100, 105])

    def test_external_subscriber_keeps_computed_updates(self):
        self.run_scheme("(define cancel (observe emit!))")
        self.run_scheme("(set! frame 2)")
        self.assertEqual(self.events, [100, 100, 102, 102])
        self.events.clear()
        self.revise()
        self.assertEqual(self.run_scheme("playhead"), 202)
        self.run_scheme("(set! frame 7)")
        self.assertEqual(self.events, [202, 202, 207, 207])

    def test_branch_changes_detach_and_restore_frame_dependency(self):
        self.run_scheme("""
          (define reads 0)
          (define-computed current
            (begin (set! reads (+ reads 1)) (or scrub-target frame)))
          (define stop (watch current (lambda (n) #f)))
          (set! scrub-target 9)
          (set! frame 2)
        """)
        self.assertEqual(self.run_scheme("reads"), 2)
        self.run_scheme("(set! scrub-target #f) (set! frame 3)")
        self.assertEqual(self.run_scheme("reads"), 4)
        self.assertEqual(self.run_scheme("current"), 3)

    def test_target_document_redo_through_reloaded_binding(self):
        self.run_scheme("(undoable (set! selected 7)) (undo history)")
        self.revise()
        self.run_scheme("(redo history)")
        self.assertEqual(self.run_scheme("selected"), 7)

    def test_target_external_observer_follows_new_expression(self):
        observed = []
        self.session["record!"] = observed.append
        self.run_scheme("(define cancel (observe record!))")
        self.revise()
        self.run_scheme("(set! frame 7)")
        self.assertEqual(observed, [100, 200, 207])

    def test_target_rejected_revision_is_invisible(self):
        with self.assertRaisesRegex(Exception, "rejected"):
            self.revise('(set! frame 4) (error "rejected")')
        self.assertEqual((self.run_scheme("frame"), self.events), (0, [100]))

    def test_failed_expression_restores_graph_and_allows_retry(self):
        observed = []
        self.session["record!"] = observed.append
        self.run_scheme("(define cancel (observe record!))")
        self.write(2)
        source = self.root / "shot.sld"
        source.write_text(source.read_text().replace(
            "(+ 200 (or scrub-target frame))", '(error "bad formula")'
        ))
        with self.assertRaisesRegex(Exception, "bad formula"):
            self.run_scheme("(call-with-revision scope (lambda () (reload-library! '(shot))))")
        self.run_scheme("(set! frame 2)")
        self.revise("(set! frame 3) (set! frame 4)")
        self.revise()
        self.run_scheme("(set! frame 5)")
        self.assertEqual(observed, [100, 102, 204, 205])
        self.assertEqual(self.events, [100, 102, 204, 204, 205])

    def test_rejected_edit_preserves_redo_and_computed_sources(self):
        self.run_scheme("""
          (undoable (set! selected 9)) (undo history)
          (define cancel (observe emit!))
        """)
        with self.assertRaisesRegex(Exception, "rejected"):
            self.revise("""
              (redo history) (undoable (set! selected 3))
              (set! scrub-target 42) playhead (error "rejected")
            """)
        self.assertFalse(self.run_scheme("selected"))
        self.assertEqual(self.run_scheme("(history-redo-count history)"), 1)
        self.run_scheme("(redo history) (set! frame 2)")
        self.assertEqual(self.run_scheme("selected"), 9)
        self.assertEqual(self.events, [100, 100, 102, 102])

    def test_open_edit_defers_reload(self):
        self.run_scheme('(define edit (begin-edit! history "Select")) (set! selected 4)')
        with self.assertRaisesRegex(Exception, "open edit"):
            self.revise()
        self.run_scheme("(commit-edit! edit)")
        self.revise()
        self.assertEqual(self.run_scheme("(history-undo-label history)"), "Select")
        self.run_scheme("(undo history)")
        self.assertFalse(self.run_scheme("selected"))

    def test_disposal_releases_scope_watchers(self):
        self.revise()
        self.run_scheme("""
          (dispose-revision-scope! scope)
          (dispose-revision-scope! scope)
          (set! frame 8)
        """)
        self.assertEqual(self.events, [100, 200])

    def test_host_transaction_may_reject_after_staging(self):
        self.write(2)
        self.run_scheme("(define cancel (observe emit!))")
        with self.assertRaisesRegex(Exception, "host failed"):
            self.run_scheme("""
              (call-with-reload-transaction
                (lambda ()
                  (stage-revision! scope (lambda () (reload-library! '(shot))))
                  (cancel) (set! frame 7) (error "host failed")))
            """)
        self.run_scheme("(set! frame 1)")
        self.assertEqual(self.events, [100, 100, 101, 101])

    def test_history_limit_change_rejects_incompatible_stack(self):
        self.write(2)
        source = self.root / "shot.sld"
        source.write_text(source.read_text().replace("history-limit 200", "history-limit 5"))
        self.run_scheme("(undoable (set! selected 7))")
        with self.assertRaisesRegex(Exception, "incompatible retained history"):
            self.run_scheme("(call-with-revision scope (lambda () (reload-library! '(shot))))")
        self.run_scheme("(undo history)")
        self.assertFalse(self.run_scheme("selected"))
        self.assertEqual(self.events, [100])


if __name__ == "__main__":
    unittest.main()
