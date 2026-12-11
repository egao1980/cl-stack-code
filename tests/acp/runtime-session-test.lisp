(in-package #:cl-stack-code/acp/tests)

;;; #97: over ACP, code for a session that is not Lisp is a
;;; session/request_permission, as bash is. A real python3 session; skipped
;;; with the reason when python3 or its backend system is missing.

(defun python-session-settings ()
  (make-settings :lisp-image '(:image (:spawn) :backend "python")))

(deftest acp-runtime-session-asks
  (cl-stack-code/tests::with-runtime (cl-stack-code/tests::python-missing)
    (with-project (project config) '()
      (with-loopback (ra client project config
                      :settings (python-session-settings)
                      :steps (list (list :tool "repl-eval" (json-args "code" "6 * 7")) "42."))
        (let ((sid (req (new-session-id ra project) :seconds 120)))
          (ok (equal "end_turn" (req (stop-reason ra sid "multiply") :seconds 120)))
          (ok (= 1 (length (permission-requests client))) "session:python:eval asks the editor first")
          (ok (has "42" (request-text (second (scripted-requests backend))))
              "allowed once, the code ran"))))))

(deftest acp-runtime-session-rejected
  (cl-stack-code/tests::with-runtime (cl-stack-code/tests::python-missing)
    (with-project (project config) '()
      (with-loopback (ra client project config
                      :settings (python-session-settings)
                      :permission 'acp:reject-once
                      :steps (list (list :tool "repl-eval"
                                         (json-args "code" "open('made.txt', 'w').write('x')"))
                                   "Not run."))
        (let ((sid (req (new-session-id ra project) :seconds 120)))
          (ok (equal "end_turn" (req (stop-reason ra sid "write a file") :seconds 120)))
          (ok (= 1 (length (permission-requests client))))
          (ok (null (read-file project "made.txt")) "a rejected call never reached the session"))))))
