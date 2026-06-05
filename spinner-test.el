;;; spinner-test.el --- Tests for spinner.el -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Free Software Foundation, Inc.

;; This program is free software; you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <http://www.gnu.org/licenses/>.

;;; Commentary:

;; ERT tests for spinner.el, focused on how `spinner-start' wires the
;; spinner into `mode-line-process' without nesting, duplicating, or
;; corrupting the existing value.
;;
;; Run from the package directory with:
;;
;;     emacs -Q --batch -L . -l ert -l spinner-test.el \
;;       -f ert-run-tests-batch-and-exit

;;; Code:

(require 'ert)
(require 'spinner)

(defmacro spinner-test--with-mode-line (initial &rest body)
  "Evaluate BODY in a temp buffer with `mode-line-process' set to INITIAL.
INITIAL is forced buffer-local so the test is isolated, and the
buffer's spinner is always stopped afterwards to cancel its timer."
  (declare (indent 1) (debug (form body)))
  `(with-temp-buffer
     (setq-local mode-line-process ,initial)
     (unwind-protect
         (progn ,@body)
       (spinner-stop))))


;;; The recursive presence check.

(ert-deftest spinner-test-contains-p-finds-bare-symbol ()
  (should (spinner--mode-line-contains-p 'spinner--mode-line-construct)))

(ert-deftest spinner-test-contains-p-finds-top-level ()
  (should (spinner--mode-line-contains-p
           '("x" spinner--mode-line-construct))))

(ert-deftest spinner-test-contains-p-finds-nested ()
  "The symbol is found even when another mode nested it in a sublist."
  (should (spinner--mode-line-contains-p
           '((("x") spinner--mode-line-construct) foo))))

(ert-deftest spinner-test-contains-p-handles-non-lists ()
  "Strings and nil are searched without error and report absence."
  (should-not (spinner--mode-line-contains-p nil))
  (should-not (spinner--mode-line-contains-p "  Run"))
  (should-not (spinner--mode-line-contains-p '("a" foo))))


;;; `spinner-start' mode-line wiring.

(ert-deftest spinner-test-appends-to-list-of-constructs ()
  "A flat list of constructs gets the spinner appended as a sibling."
  (spinner-test--with-mode-line (list "a" 'some-sym)
    (spinner-start 'moon)
    (should (equal mode-line-process
                   (list "a" 'some-sym 'spinner--mode-line-construct)))
    ;; Existing elements stay at top level, so flat membership still works.
    (should (memq 'some-sym mode-line-process))))

(ert-deftest spinner-test-appends-when-car-is-a-cons ()
  "A list whose car is a cons is a list of constructs: append, do not wrap."
  (spinner-test--with-mode-line (list '(:eval (ignore)) "x")
    (spinner-start 'moon)
    (should (equal mode-line-process
                   (list '(:eval (ignore)) "x"
                         'spinner--mode-line-construct)))))

(ert-deftest spinner-test-wraps-a-string ()
  "A non-list value (a plain string) is wrapped into a list of constructs."
  (spinner-test--with-mode-line " Run"
    (spinner-start 'moon)
    (should (equal mode-line-process
                   (list " Run" 'spinner--mode-line-construct)))))

(ert-deftest spinner-test-wraps-nil ()
  "A nil value becomes a valid list of constructs led by an empty string."
  (spinner-test--with-mode-line nil
    (spinner-start 'moon)
    (should (equal mode-line-process
                   (list "" 'spinner--mode-line-construct)))))

(ert-deftest spinner-test-wraps-an-eval-construct ()
  "A bare `:eval' form is wrapped, not corrupted by appending into it."
  (spinner-test--with-mode-line '(:eval (ignore))
    (spinner-start 'moon)
    (should (equal (car mode-line-process) '(:eval (ignore))))
    (should (eq (cadr mode-line-process) 'spinner--mode-line-construct))))

(ert-deftest spinner-test-wraps-a-conditional-construct ()
  "A `(SYMBOL THEN ELSE)' conditional form is wrapped, not corrupted."
  (spinner-test--with-mode-line '(mode-sym " on" " off")
    (spinner-start 'moon)
    (should (equal (car mode-line-process) '(mode-sym " on" " off")))
    (should (eq (cadr mode-line-process) 'spinner--mode-line-construct))))

(ert-deftest spinner-test-re-entry-does-not-duplicate ()
  "Starting twice in the same buffer adds the construct only once."
  (spinner-test--with-mode-line (list "a")
    (spinner-start 'moon)
    (spinner-start 'moon)
    (should (equal mode-line-process
                   (list "a" 'spinner--mode-line-construct)))))

(ert-deftest spinner-test-does-not-re-add-when-nested-by-another-mode ()
  "When another mode has nested our construct, do not add a second one.
A top-level `memq' would miss the nested symbol; the recursive guard
must detect it and leave `mode-line-process' untouched."
  (spinner-test--with-mode-line (list (list "a" 'spinner--mode-line-construct)
                                      'foo-construct)
    (spinner-start 'moon)
    (should (equal mode-line-process
                   (list (list "a" 'spinner--mode-line-construct)
                         'foo-construct)))))

;;; help-echo: storage on the object.

(ert-deftest spinner-test-create-stores-help-echo ()
  "`spinner-create' stores its HELP-ECHO argument on the spinner."
  (should (equal (spinner--help-echo (spinner-create 'moon nil nil nil "hi"))
                 "hi")))

(ert-deftest spinner-test-create-defaults-help-echo-nil ()
  "Without a HELP-ECHO argument, the help-echo field defaults to nil."
  (should-not (spinner--help-echo (spinner-create 'moon))))

;;; help-echo: rendering in spinner-print.

(ert-deftest spinner-test-print-applies-help-echo ()
  "`spinner-print' propertizes the current frame with the spinner's help-echo."
  (let ((s (spinner-create 'moon nil nil nil "Working")))
    (setf (spinner--active-p s) t
          (spinner--counter s) 0)
    (let ((printed (spinner-print s)))
      (should (stringp printed))
      (should (equal (get-text-property 0 'help-echo printed) "Working")))))

(ert-deftest spinner-test-print-without-help-echo-has-no-property ()
  "Without a help-echo, `spinner-print' returns a string lacking the property.
This also guards against mutating the shared `spinner-types' frame strings."
  (let ((s (spinner-create 'moon)))
    (setf (spinner--active-p s) t
          (spinner--counter s) 0)
    (let ((printed (spinner-print s)))
      (should (stringp printed))
      (should-not (get-text-property 0 'help-echo printed)))))

(ert-deftest spinner-test-print-during-delay-returns-nil ()
  "While the delay counter is negative, `spinner-print' still returns nil."
  (let ((s (spinner-create 'moon nil nil nil "Working")))
    (setf (spinner--active-p s) t
          (spinner--counter s) -1)
    (should-not (spinner-print s))))

;;; help-echo: spinner-start wiring and precedence.

(ert-deftest spinner-test-start-quick-path-sets-help-echo ()
  "`spinner-start' with a TYPE stores HELP-ECHO on the buffer's spinner."
  (spinner-test--with-mode-line nil
    (spinner-start 'moon nil nil "Fetching")
    (should (equal (spinner--help-echo spinner-current) "Fetching"))))

(ert-deftest spinner-test-start-overrides-created-help-echo ()
  "A non-nil HELP-ECHO at `spinner-start' overrides the create-time value."
  (let ((s (spinner-create 'moon nil nil nil "created")))
    (unwind-protect
        (progn
          (spinner-start s nil nil "started")
          (should (equal (spinner--help-echo s) "started")))
      (spinner-stop s))))

(ert-deftest spinner-test-start-omitting-help-echo-preserves ()
  "Omitting HELP-ECHO at `spinner-start' leaves the create-time value intact."
  (let ((s (spinner-create 'moon nil nil nil "created")))
    (unwind-protect
        (progn
          (spinner-start s)
          (should (equal (spinner--help-echo s) "created")))
      (spinner-stop s))))

(provide 'spinner-test)
;;; spinner-test.el ends here
