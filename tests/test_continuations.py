"""Offscreen test against the actual (reactive qt) button macro and Qt event loop."""

import asyncio
import sys
import threading
import unittest
from time import monotonic
from unittest.mock import patch

from PySide6.QtCore import QCoreApplication, QEvent, QTimer
from PySide6.QtWidgets import QApplication, QPushButton
from shiboken6 import isValid

from ocotillo.lang.module import Compiler
from ocotillo.scheduler import ScheduledHandler, current_scheduler
from ocotillo.runtime.cooperative import _Outcome
from ocotillo.runtime.srfi18_runtime import make_mutex
from ocotillo import libraries, names


class Integration(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        libraries.discover()
        cls.app = QApplication.instance() or QApplication([])

    def setUp(self):
        self.errors = []
        old = sys.excepthook
        self.addCleanup(setattr, sys, "excepthook", old)
        sys.excepthook = lambda _, error, tb: self.errors.append(error)
        c = self.c = Compiler()
        c.bootstrap()
        c.run("(import (only (reactive qt scheduler) make-qt-handler))")
        self.make_handler = c.env[names.munge("make-qt-handler")]
        c.run("(import (srfi 290) (only (ocotillo future core) make-pending-future))")
        c.run("(import (rename (only (reactive qt) button await) (await qt-await)))")
        self.out = []
        c.env["report"] = lambda x: self.out.append((x, threading.get_ident()))
        self.state = _Outcome()
        c.env["job"] = c.env[names.munge("make-pending-future")](
            False, make_mutex(), True, self.state.wait, self.state.callbacks.register
        )

    def tearDown(self):
        self.assertEqual(self.errors, [])

    def button(self, body):
        self.c.run(f"(define (load-data) {body})")
        self.c.run('(define ui (button "Run" (on clicked () (load-data))))')
        button = self.c.env["ui"]
        self.assertIsInstance(button, QPushButton)
        self.addCleanup(lambda: isValid(button) and button.deleteLater())
        return button

    def spin(self, done):
        end = monotonic() + 3
        while not done() and not self.errors and monotonic() < end:
            self.app.processEvents()
        if self.errors:
            raise self.errors[0]
        self.assertTrue(done())

    def test_call_free_handlers_skip_scheduler_and_respect_disposal(self):
        self.c.run("(import (only (reactive) on-dispose))")
        with patch.object(ScheduledHandler, "__init__", side_effect=AssertionError):
            self.c.run("""
              (define hits 0)
              (define mounted #f)
              (define checked #t)
              (define stops '())
              (define ui
                (parameterize ((on-dispose (lambda (stop) (set! stops (cons stop stops)))))
                  (button "Run"
                    (on-mount (set! mounted #t))
                    (on clicked () (set! hits (+ hits 1)))
                    (on clicked (value) (set! checked value)))))
            """)
            ui = self.c.env["ui"]
            self.addCleanup(lambda: isValid(ui) and ui.deleteLater())
            self.assertFalse(self.c.env["mounted"])
            ui.click()
            self.assertEqual(self.c.env["hits"], 1)
            self.assertFalse(self.c.env["checked"])
            self.c.run("(for-each (lambda (stop) (stop)) stops)")
            ui.click()
            self.app.processEvents()
            self.assertEqual(self.c.env["hits"], 1)
            self.assertFalse(self.c.env["mounted"])

    def test_named_signal_argument_survives_suspension(self):
        self.c.run("""
          (define ui
            (button "Run"
              (on clicked (checked)
                (qt-await job)
                (report checked))))
        """)
        ui = self.c.env["ui"]
        self.addCleanup(lambda: isValid(ui) and ui.deleteLater())
        ui.setCheckable(True)
        ui.click()
        self.assertEqual(self.out, [])
        ui.setChecked(False)
        self.state.publish(lambda: 42)
        self.spin(lambda: self.out)
        self.assertEqual(self.out, [(True, threading.get_ident())])

    def test_worker_wakes_real_button_on_gui_thread(self):
        button = self.button("(report 1) (report (+ 1 (qt-await job)))")
        button.click()
        owner = threading.get_ident()
        self.assertEqual(self.out, [(1, owner)])
        tick = []
        QTimer.singleShot(0, lambda: tick.append(True))
        self.spin(lambda: tick)
        worker = threading.Thread(target=lambda: self.state.publish(lambda: 41))
        worker.start()
        worker.join()
        self.spin(lambda: len(self.out) == 2)
        self.assertEqual(self.out, [(1, owner), (42, owner)])
        self.assertNotIn("greenlet", sys.modules)

    def test_qt_handler_takes_precedence_over_running_asyncio_loop(self):
        async def check():
            loop = asyncio.get_running_loop()
            self.c.env["host"] = current_scheduler
            self.c.env["thread"] = threading.get_ident
            owner = threading.get_ident()
            button = self.button("""
              (report (host))
              (qt-await job)
              (report (qt-await (async (thread))))
              (report (host))
            """)
            self.assertIs(current_scheduler(), loop)
            button.click()
            scheduler = self.out[0][0]
            self.assertIsNotNone(scheduler)
            self.assertIsNot(scheduler, loop)
            self.assertIs(current_scheduler(), loop)
            self.state.publish(lambda: 42)
            # Only Qt is being pumped while the asyncio task is on the stack.
            self.spin(lambda: len(self.out) == 3)
            self.assertNotEqual(self.out[1][0], owner)
            self.assertEqual(self.out[1][1], owner)
            self.assertEqual(self.out[2], (scheduler, owner))
            self.assertIs(current_scheduler(), loop)

        asyncio.run(check())

    def test_nested_async_delivery_on_owner(self):
        button = self.button("(report (qt-await (async (+ 1 (qt-await (async 41))))))")
        button.click()
        self.spin(lambda: self.out)
        self.assertEqual(self.out, [(42, threading.get_ident())])

    def test_destroy_before_queued_delivery_unwinds(self):
        button = self.button("""
          (dynamic-wind (lambda () (report 1))
                        (lambda () (report (qt-await job)))
                        (lambda () (report 2)))""")
        button.click()
        self.state.publish(lambda: 99)
        button.deleteLater()
        QCoreApplication.sendPostedEvents(None, QEvent.DeferredDelete)
        self.app.processEvents()
        self.assertEqual([x for x, _ in self.out], [1, 2])

    def test_destroy_widget_during_batch_flush(self):
        button = QPushButton()

        def batch(step):
            step()
            button.deleteLater()
            QCoreApplication.sendPostedEvents(None, QEvent.DeferredDelete)

        slot = self.make_handler(button, batch)
        self.c.run("""
          (define (entry)
            (dynamic-wind (lambda () (report 1))
                          (lambda () (report (await job 10)))
                          (lambda () (report 2))))
        """)
        slot(self.c.env["entry"])
        self.assertTrue(slot.closed)
        self.assertFalse(slot.pending)
        self.state.publish(lambda: 99)
        self.app.processEvents()
        self.assertEqual([x for x, _ in self.out], [1, 2])
        self.assertIsNone(current_scheduler())

    def test_future_ready_before_timeout_beyond_qt_integer_limit(self):
        button = self.button("(report (qt-await job 3000000 (lambda () 0)))")
        button.click()
        self.assertEqual(self.out, [])
        self.state.publish(lambda: 42)
        self.spin(lambda: self.out)
        self.assertEqual(self.out, [(42, threading.get_ident())])

    def test_timeout_thunk_and_stale_notification(self):
        button = self.button("(report (+ 1 (qt-await job 0.005 (lambda () 41))))")
        button.click()
        self.spin(lambda: self.out)
        self.state.publish(lambda: 99)
        self.app.processEvents()
        self.assertEqual([x for x, _ in self.out], [42])

    def test_two_waiters_and_batch_per_turn(self):
        button = QPushButton()
        self.addCleanup(lambda: isValid(button) and button.deleteLater())
        batches = []

        def batch(step):
            batches.append(True)
            step()

        slot = self.make_handler(button, batch)
        self.c.run("(define (entry) (report (await job)))")
        slot(self.c.env["entry"])
        slot(self.c.env["entry"])
        self.assertEqual(len(slot.pending), 2)
        self.state.publish(lambda: 42)
        self.spin(lambda: not slot.pending)
        self.assertEqual(len(batches), 4)
        self.assertEqual(len(self.out), 2)

    def test_dynamic_parameters_isolated_between_handlers(self):
        self.c.run("(define p (make-parameter 0))")
        p = self.c.env["p"]
        button = self.button("""
          (parameterize ((p 41))
            (report (+ (p) (qt-await (async (p))))))""")
        button.click()
        self.assertEqual(p(), 0)
        self.spin(lambda: self.out)
        self.assertEqual(self.out, [(82, threading.get_ident())])
        self.assertEqual(p(), 0)

    def test_guard_receives_original_failure_after_unwind(self):
        from ocotillo.runtime import control_runtime as control

        button = self.button("""
          (guard (reason (else (report reason)))
            (dynamic-wind (lambda () (report 1))
                          (lambda () (qt-await job))
                          (lambda () (report 2))))""")
        button.click()
        self.assertEqual([x for x, _ in self.out], [1])
        self.state.publish(lambda: control.raise_(73))
        self.spin(lambda: len(self.out) == 3)
        self.assertEqual([x for x, _ in self.out], [1, 2, 73])

    def test_shared_future_after_handler_disposal(self):
        button = QPushButton()
        self.addCleanup(lambda: isValid(button) and button.deleteLater())
        old, current = (self.make_handler(button, lambda step: step()) for _ in range(2))
        self.c.run("(define (entry) (report (await job)))")
        old(self.c.env["entry"])
        current(self.c.env["entry"])
        old.close()
        self.state.publish(lambda: 9)
        self.spin(lambda: not current.pending)
        self.assertEqual(self.out, [(9, threading.get_ident())])
        self.assertFalse(old.pending)


if __name__ == "__main__":
    unittest.main()
