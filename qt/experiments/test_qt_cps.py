"""Offscreen test against the actual (reactive qt) button macro and Qt event loop."""

import sys
import threading
import unittest
from time import monotonic

from PySide6.QtCore import QCoreApplication, QEvent, QTimer
from PySide6.QtWidgets import QApplication, QPushButton
from qt_cps import Handler, QtRuntime, compiled_view
from shiboken6 import isValid

from experiments.effects import compile_graph
from experiments.selective_cps import TaskOutcome, make_mutex, new_compiler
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
        c = self.c = new_compiler()
        c.run("(import (rename (only (reactive qt) button await) (await qt-await)))")
        self.runtime = QtRuntime(c, c.env[names.munge("qt-await")])
        self.out = []
        c.env["report"] = lambda x: self.out.append((x, threading.get_ident()))
        self.state = TaskOutcome()
        c.env["job"] = self.runtime.make_pending(False, make_mutex(), True, self.state.wait,
                                                 self.state.callbacks.register)

    def tearDown(self):
        self.assertEqual(self.errors, [])

    def button(self, body):
        compile_graph(self.c, f"(define (load-data) {body})", runtime=self.runtime)
        with compiled_view():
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

    def test_same_thread_nested_async(self):
        button = self.button("(report (qt-await (async (+ 1 (qt-await (async 41))))))")
        button.click()
        self.assertFalse(self.out)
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

        slot = Handler(button, batch)
        compile_graph(self.c, "(define (entry) (report (await job)))", runtime=self.runtime)
        slot(self.c.env["entry"])
        slot(self.c.env["entry"])
        self.assertEqual(len(slot.pending), 2)
        self.state.publish(lambda: 42)
        self.spin(lambda: not slot.pending)
        self.assertEqual(len(batches), 4)
        self.assertEqual(len(self.out), 2)

    def test_dynamic_parameters_isolated_between_handlers(self):
        from experiments.context_parameters import ContextParameter

        p = self.c.env["p"] = ContextParameter(0)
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
        old, current = (Handler(button, lambda step: step()) for _ in range(2))
        compile_graph(self.c, "(define (entry) (report (await job)))", runtime=self.runtime)
        old(self.c.env["entry"])
        current(self.c.env["entry"])
        old.close()
        self.state.publish(lambda: 9)
        self.spin(lambda: not current.pending)
        self.assertEqual(self.out, [(9, threading.get_ident())])
        self.assertFalse(old.pending)


if __name__ == "__main__":
    unittest.main()
