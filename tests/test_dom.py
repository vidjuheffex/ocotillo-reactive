"""Exercise browser bindings on the standalone JavaScript target."""

import shutil
import subprocess
import unittest

from ocotillo import compile_javascript


class DomTests(unittest.TestCase):
    @unittest.skipUnless(shutil.which("node"), "requires Node.js")
    def test_properties_and_disposal(self):
        module = compile_javascript("""
            (import (scheme base) (ocotillo javascript) (reactive) (reactive dom))
            (define element (js-global "field"))
            (define lookups 0)
            (define-reactive n 0)
            (define-computed label (number->string n))
            (define stop! (bind-text! (begin (set! lookups (+ lookups 1)) element) label))
            (bind-disabled! element (= n 0))
            (bind-checked! element (> n 0))
            (bind-value! element label)
            (define (check text value active)
              (unless (and (string=? element.textContent text)
                           (string=? element.value value)
                           (eq? element.checked active)
                           (eq? element.disabled (not active))
                           (= lookups 1))
                (error "unexpected DOM state")))
            (check "0" "0" #f)
            (undoable (set! n 1))
            (check "1" "1" #t)
            (stop!)
            (stop!)
            (undo)
            (check "1" "0" #f)""")
        subprocess.run(
            ["node", "--input-type=module"],
            input="globalThis.field = {};\n" + module,
            text=True, check=True, timeout=15,
        )

    @unittest.skipUnless(shutil.which("node"), "requires Node.js")
    def test_two_way_disposal(self):
        module = compile_javascript("""
            (import (scheme base) (ocotillo javascript) (reactive) (reactive dom))
            (define field (js-global "field"))
            (define-reactive text "initial")
            (define stop! (sync-value! field text))
            (.edit field "first")
            (unless (string=? text "first") (error "input was ignored"))
            (stop!)
            (stop!)
            (.edit field "second")
            (unless (string=? text "first") (error "listener still active"))
            (set! text "third")
            (unless (string=? field.value "second") (error "watcher still active"))""")
        subprocess.run(
            ["node", "--input-type=module"],
            input="""
                globalThis.field = new EventTarget();
                field.edit = value => {
                    field.value = value;
                    field.dispatchEvent(new Event("input"));
                };
            """ + module,
            text=True, check=True, timeout=15,
        )
