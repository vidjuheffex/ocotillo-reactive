"""Check resource races independently of HTTP and browser timing."""

import shutil
import subprocess
import unittest

from ocotillo import compile_javascript


class ResourceTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("node"), "requires Node.js")
    def test_out_of_order_results_and_disposal(self):
        module = compile_javascript("""
            (import (scheme base) (ocotillo javascript) (ocotillo futures)
                    (reactive) (reactive resource))
            (define-reactive query "first")
            (define start (js-global "start"))
            (define tick (js-global "tick"))
            (define (fetch-data q)
              (if (string=? q "invalid")
                  (raise 'invalid-input)
                  (promise->future (start q))))
            (define-resource r (fetch-data query))
            (define (expect state value)
              (unless (and (eq? state (resource-status r)) (equal? value (resource-value r)))
                (error "wrong resource state" state)))
            (expect 'loading #f)
            (set! query "second")
            (await (promise->future (tick "second" "new")))
            (expect 'ready "new")
            (await (promise->future (tick "first" "old")))
            (expect 'ready "new")
            (undoable (set! query "invalid"))
            (expect 'failed "new")
            (unless (eq? (resource-error r) 'invalid-input) (error "missing error"))
            (undo)
            (expect 'loading "new")
            (cancel! r)
            (await (promise->future (tick "second" "ignored")))
            (expect 'cancelled "new")
            (refresh! r)
            (expect 'loading "new")
            (dispose-resource! r)
            (dispose-resource! r)
            (await (promise->future (tick "second" "disposed")))
            (set! query "never")
            (refresh! r)
            (expect 'disposed "new")""")
        subprocess.run(
            ["node", "--input-type=module"],
            input="""
                const pending = new Map();
                globalThis.start = key => new Promise(resolve => pending.set(key, resolve));
                globalThis.tick = (key, value) => {
                    pending.get(key)(value);
                    pending.delete(key);
                    return new Promise(resolve => setImmediate(resolve));
                };
            """ + module + """
                if (pending.size) throw Error("disposed loader ran");
            """,
            text=True, check=True, timeout=15,
        )

    @unittest.skipUnless(shutil.which("node"), "requires Node.js")
    def test_mutation_rollback_retry_invalidation_and_disposal(self):
        module = compile_javascript("""
            (import (scheme base) (ocotillo javascript) (ocotillo futures)
                    (reactive) (reactive resource))
            (define-reactive count 0)
            (define attempts 0)
            (define reads 0)
            (define (load)
              (set! reads (+ 1 reads))
              (async reads))
            (define-resource r (load))
            (define (save n)
              (set! attempts (+ attempts 1))
              (async (if (= attempts 1) (raise 'offline) n)))
            (define (preview n)
              (let ((old count))
                (set! count n)
                (lambda () (set! count old))))
            (define-mutation commit save (optimistic preview) (invalidate r))
            (define-mutation simple save)
            (define (tick) (await (promise->future ((js-global "tick")))))
            (tick)
            (commit 5)
            (unless (and (pending? commit) (= count 5)) (error "preview"))
            (tick)
            (unless (and (failed? commit) (= count 0) (= reads 1)
                         (eq? 'offline (mutation-error commit))) (error "rollback"))
            (retry! commit)
            (tick)
            (unless (and (= count 5) (= reads 2) (= 5 (mutation-value commit))
                         (not (pending? commit))) (error "retry"))
            (simple 4)
            (dispose-mutation! simple)
            (tick)
            (unless (eq? (mutation-status simple) 'disposed) (error "disposed"))""")
        subprocess.run(
            ["node", "--input-type=module"],
            input="globalThis.tick = () => new Promise(resolve => setImmediate(resolve));\n" + module,
            text=True, check=True, timeout=15,
        )
