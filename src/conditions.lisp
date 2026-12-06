(in-package #:cl-stack-code)

;;; Conditions (CLHS 9). RUN-CLI handles every ERROR and returns
;;; CONDITION-EXIT-CODE: 2 for usage and configuration errors, 1 otherwise.

(define-condition code-error (error)
  ((message :initarg :message :reader code-error-message :initform nil))
  (:documentation "Root of cl-stack-code's errors.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c) "cl-stack-code error")))))

(define-condition code-usage-error (code-error) ()
  (:documentation "The command line is wrong: bad or unknown flags, no -p, no
prompt, a --cwd that is not a directory. Exit 2."))

(define-condition permission-rule-error (code-usage-error)
  ((text :initarg :text :reader permission-rule-error-text :initform nil
         :documentation "The rule as given (a string, or the JSON object)."))
  (:documentation "A permission rule string or object does not parse.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "bad permission rule ~s"
                                        (permission-rule-error-text c)))))))

(define-condition settings-error (code-error)
  ((file :initarg :file :reader settings-error-file :initform nil
         :documentation "The settings file (a pathname), or NIL for a string.")
   (key :initarg :key :reader settings-error-key :initform nil
        :documentation "Key path of the bad value (\"maxTurns\",
\"permissions.allow[1]\", \"env.FOO\"), or NIL when the file is not JSON or
not an object."))
  (:documentation "A settings file is not JSON, not an object, or holds a
value of the wrong type. Restarts: CONTINUE (skip the file), USE-VALUE (a
SETTINGS to use instead). Exit 2.")
  (:report (lambda (c s)
             (format s "~@[~a: ~]~@[~a: ~]~a"
                     (and (settings-error-file c)
                          (uiop:native-namestring (settings-error-file c)))
                     (settings-error-key c)
                     (or (code-error-message c) "invalid settings")))))

(define-condition model-not-found (code-error)
  ((designator :initarg :designator :reader model-not-found-designator
               :initform nil))
  (:documentation "No provider for the model designator. Restart USE-VALUE
(an LLM-BACKEND). Exit 2.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "unknown provider in model ~s"
                                        (model-not-found-designator c)))))))

(define-condition run-failed (code-error)
  ((cause :initarg :cause :reader run-failed-cause :initform nil))
  (:documentation "The agent run signalled; CAUSE is the condition. Exit 1.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (and (run-failed-cause c)
                                     (princ-to-string (run-failed-cause c)))
                                "the run failed")))))

(defgeneric condition-exit-code (condition)
  (:documentation "Process exit code for CONDITION when it ends RUN-CLI.")
  (:method ((condition condition)) 1)
  (:method ((condition code-usage-error)) 2)
  (:method ((condition settings-error)) 2)
  (:method ((condition model-not-found)) 2))

;;; H3c: sessions.

(define-condition session-error (code-error)
  ((session :initarg :session :reader session-error-session :initform nil
            :documentation "The session id, or NIL."))
  (:documentation "Root of the session errors: a session directory or file
that cannot be read or written, an id that already exists. Exit 1.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "session ~@[~a ~]error"
                                        (session-error-session c)))))))

(define-condition session-not-found (session-error)
  ((designator :initarg :designator :reader session-not-found-designator
               :initform nil
               :documentation "The id or prefix asked for, or NIL for
--continue."))
  (:documentation "No session (or no unique one) for an id, a prefix or
--continue in this project. Exit 2: it comes from the command line.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (if (session-not-found-designator c)
                                    (format nil "no session ~s in this project"
                                            (session-not-found-designator c))
                                    "no session to continue in this project"))))))

(define-condition session-conflict (session-error)
  ((expected :initarg :expected :reader session-conflict-expected :initform nil
             :documentation "The head revision id this process built on, or NIL
for an empty session.")
   (actual :initarg :actual :reader session-conflict-actual :initform nil
           :documentation "The head revision id on disk."))
  (:documentation "Another process moved the session's head since this one
read it (the head ref's compare-and-swap failed). Nothing was written.
COMMIT-TURN offers the restart FORK-SESSION (save the turn as a new session
cloned at EXPECTED); ABORT gives up. Exit 1.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "session ~a changed in another process (head ~a, expected ~a)"
                                        (session-error-session c)
                                        (or (session-conflict-actual c) "none")
                                        (or (session-conflict-expected c) "none")))))))

(define-condition session-locked (session-error)
  ((file :initarg :file :reader session-locked-file :initform nil
         :documentation "The lock file (a pathname)."))
  (:documentation "The session's lock file stayed taken for
*SESSION-LOCK-TIMEOUT* seconds. Exit 1.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "session ~a is locked by another process~@[ (~a)~]"
                                        (session-error-session c)
                                        (and (session-locked-file c)
                                             (uiop:native-namestring (session-locked-file c)))))))))

(define-condition session-lock-error (session-error)
  ((file :initarg :file :reader session-lock-error-file :initform nil
         :documentation "The lock file (a pathname).")
   (operation :initarg :operation :reader session-lock-error-operation
              :initform :read
              :documentation ":READ or :DELETE.")
   (cause :initarg :cause :reader session-lock-error-cause :initform nil
          :documentation "The file or stream error underneath."))
  (:documentation "The session's lock file exists but cannot be read or
removed (permission denied, not a lock file). A lock file that vanishes
between the probe and the read is not an error: another process released or
broke it. While waiting for the lock the restart BREAK-LOCK (remove the lock
file and take it) is offered for an unreadable lock: safe only when no other
process holds it. Exit 1.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "session ~@[~a ~]lock file ~a cannot be ~:[read~;removed~]: ~a"
                                        (session-error-session c)
                                        (and (session-lock-error-file c)
                                             (uiop:native-namestring (session-lock-error-file c)))
                                        (eq :delete (session-lock-error-operation c))
                                        (session-lock-error-cause c)))))))

(define-condition session-turn-not-found (session-error)
  ((designator :initarg :designator :reader session-turn-not-found-designator
               :initform nil
               :documentation "The turn number, id prefix or count asked for."))
  (:documentation "/fork AT or /rewind N names no turn of the session.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "no turn ~a in this session"
                                        (session-turn-not-found-designator c)))))))

(defmethod condition-exit-code ((condition session-not-found)) 2)

;;; H5a: plans (src/plans.lisp).

(define-condition plan-error (code-error)
  ((plan :initarg :plan :reader plan-error-plan :initform nil
         :documentation "The PLAN, or NIL."))
  (:documentation "Root of the plan errors: a plan that cannot be opened,
read or written, or an operation on a plan that is no longer open. Exit 1.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c) "plan error")))))

(define-condition plan-not-found (plan-error)
  ((designator :initarg :designator :reader plan-not-found-designator :initform nil
               :documentation "The plan id asked for."))
  (:documentation "REOPEN-PLAN: no plan with that id under the plans
directory, the plan is no longer :OPEN, or its area directory is gone. Exit 2
(it comes from the command line). H5c-0: user-facing, an H5a plan is a
preview.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "no open preview ~a" (plan-not-found-designator c)))))))

(define-condition plan-drift (plan-error)
  ((paths :initarg :paths :reader plan-drift-paths :initform '()
          :documentation "Relative POSIX paths (sorted, string<) that changed
both in the area and in the working copy since the plan's base, to different
results."))
  (:documentation "APPROVE-PLAN: the working copy changed since the plan's
base at paths the plan changed too. Signalled once, with every such path,
before anything is written. Restarts REBASE-PLAN (merge the working copy
into the area and make it the new base; nothing is applied), OVERWRITE-PLAN
(apply, the plan's version wins at PATHS) and ABORT-APPROVAL (write nothing;
the plan stays open). Unhandled, nothing is written and the plan stays open.
Exit 1.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "the working copy changed since preview ~a was opened: ~{~a~^, ~}"
                                        (let ((p (plan-error-plan c)))
                                          (if p (plan-id p) "?"))
                                        (plan-drift-paths c)))))))

(defmethod condition-exit-code ((condition plan-not-found)) 2)

;;; R4d-4b: plan mode's sandbox (src/sandbox.lisp).

(define-condition plan-sandbox-unavailable (plan-error)
  ((reason :initarg :reason :reader plan-sandbox-unavailable-reason :initform nil
           :documentation "Why plan mode cannot confine: a string (the backend's
CONFINEMENT-UNAVAILABLE reason, the printed refusal, the canary's failure, or
+NO-SANDBOX-BACKEND-REASON+).")
   (backend :initarg :backend :reader plan-sandbox-unavailable-backend :initform nil
            :documentation "The confining backend that refused, or NIL when the
platform has none."))
  (:documentation "OPEN-PLAN-SANDBOX with sandbox.failIfUnavailable set: plan
mode cannot confine the shell, and the user asked to refuse rather than ask
before each bash and job_input call. Signalled before the model is called and
before anything runs. Exit 1.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "preview ~a: no sandbox (~a) and sandbox.failIfUnavailable is set; nothing ran"
                                        (let ((p (plan-error-plan c)))
                                          (if p (subseq (plan-id p) 0 8) "?"))
                                        (plan-sandbox-unavailable-reason c)))))))

;;; H5b: checkpoints (src/checkpoints.lisp).

(define-condition checkpoint-error (code-error)
  ((session :initarg :session :reader checkpoint-error-session :initform nil
            :documentation "The session id, or NIL."))
  (:documentation "Root of the checkpoint errors: a checkpoint store or
file that cannot be read or written, an explicit checkpoints.kind that does
not fit the project (\"checkpoints.kind git: DIR is not a git worktree\",
\"checkpoints.kind jj: DIR is not a jj workspace\"). Exit 1.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c) "checkpoint error")))))

(define-condition checkpoint-not-found (checkpoint-error)
  ((designator :initarg :designator :reader checkpoint-not-found-designator
               :initform nil
               :documentation "The turn (\"0\", a number, an id prefix) or
checkpoint id asked for, as given."))
  (:documentation "No checkpoint for that checkpoint id or prefix
(FIND-CHECKPOINT), or no files state for that turn (a files rewind of a
turn that TURN-CHECKPOINT answers NIL for). The default message is
\"session S has no checkpoint for turn T\" (or \"session S has no checkpoint
X\" for FIND-CHECKPOINT). Exit 2: it comes from the command line.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "session ~a has no checkpoint for turn ~a"
                                        (or (checkpoint-error-session c) "?")
                                        (checkpoint-not-found-designator c)))))))

(define-condition checkpoint-expired (checkpoint-error)
  ((checkpoint :initarg :checkpoint :reader checkpoint-expired-checkpoint
               :initform nil
               :documentation "The CHECKPOINT whose files are gone."))
  (:documentation "A files rewind needs a checkpoint whose files were
garbage-collected (retention, CHECKPOINTER-KEEP), or whose backend no
longer has them (a jj commit dropped from jj's operation log, a git commit
whose private ref was deleted and the object pruned). Nothing was restored.
The default message is \"checkpoint <id8> for turn T was garbage-collected\".
Exit 1.")
  (:report (lambda (c s)
             ;; CHECKPOINT is defined later (src/checkpoints.lisp): not inlined (#67).
             (declare (notinline checkpoint-id checkpoint-turn))
             (format s "~a" (or (code-error-message c)
                                (let ((k (checkpoint-expired-checkpoint c)))
                                  (format nil "checkpoint ~a for turn ~a was garbage-collected"
                                          (if k (subseq (checkpoint-id k) 0 8) "?")
                                          (if k (checkpoint-turn k) "?"))))))))

(defmethod condition-exit-code ((condition checkpoint-not-found)) 2)

;;; H4b: the Lisp image (src/lisp-image.lisp).

(define-condition lisp-image-error (code-error)
  ((image :initarg :image :reader lisp-image-error-image :initform nil
          :documentation "The image designator: (:SPAWN) or (:ATTACH HOST PORT).")
   (cause :initarg :cause :reader lisp-image-error-cause :initform nil
          :documentation "The condition that stopped it, or NIL."))
  (:documentation "The product could not start its Lisp image:
\"cannot start the Lisp image: <cause>\" (spawn) or \"cannot attach to the
Lisp image at HOST:PORT: <cause>\" (attach). #97: for a session that is not
Lisp, \"cannot start the <backend> session: <cause>\". Exit 1.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c) "cannot start the Lisp image")))))

;;; H3d: the SDK and --rpc (src/client.lisp, src/rpc.lisp). Given code.
;;; --rpc maps each of them to a JSON-RPC error code (+RPC-ERROR-CODES+).

(define-condition client-closed (code-error) ()
  (:documentation "A client function was called after CLOSE-CLIENT (or while
it closed). JSON-RPC -32014.")
  (:default-initargs :message "the client is closed"))

(define-condition session-not-open (code-error)
  ((id :initarg :id :reader session-not-open-id :initform nil
       :documentation "The session id the caller gave."))
  (:documentation "No session with that id is open in this client (or the
session was closed). Open it with CLIENT-RESUME-SESSION (session/resume).
JSON-RPC -32002.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "session ~a is not open (session/resume opens it)"
                                        (session-not-open-id c)))))))

(define-condition turn-busy (code-error)
  ((session-id :initarg :session-id :reader turn-busy-session-id :initform nil))
  (:documentation "The session has a turn running or waiting for approvals:
one turn per session at a time. JSON-RPC -32003.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "session ~a has a turn running (wait for its result, steer it or interrupt it)"
                                        (turn-busy-session-id c)))))))

(define-condition turn-not-running (code-error)
  ((session-id :initarg :session-id :reader turn-not-running-session-id :initform nil))
  (:documentation "Steering needs a running turn. JSON-RPC -32004.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "session ~a has no turn running (start one with turn/start)"
                                        (turn-not-running-session-id c)))))))

(define-condition approval-not-found (code-error)
  ((id :initarg :id :reader approval-not-found-id :initform nil
       :documentation "The tool call id the caller answered."))
  (:documentation "No approval with that id is waiting in the session.
JSON-RPC -32005.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "no approval ~a is waiting" (approval-not-found-id c)))))))

;;; H8d: units (src/units.lisp). All are CODE-ERRORs; --rpc maps them through
;;; +RPC-ERROR-CODES+ (-32015 … -32019).

(define-condition unit-not-found (code-error)
  ((unit :initarg :unit :reader unit-not-found-unit :initform nil
         :documentation "The unit id (or ref) as given."))
  (:documentation "No unit with that id in the session's supervisor (or a ref
that names none). The message names the id and units/list (or /ps).")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "no unit ~s in this session: see units/list"
                                        (unit-not-found-unit c)))))))

(define-condition unit-control-denied (code-error)
  ((unit :initarg :unit :reader unit-control-denied-unit :initform nil)
   (action :initarg :action :reader unit-control-denied-action :initform nil
           :documentation "The action name (\"stop\" \"restart\" \"input\" \"close_input\").")
   (rule :initarg :rule :reader unit-control-denied-rule :initform nil
         :documentation "FORMAT-PERMISSION-RULE of the deciding rule (a string), or NIL."))
  (:documentation "A permission rule denies this unit_control action, exactly as
it would deny the agent's unit_control call.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "~a ~a denied~@[ by ~a~]"
                                        (unit-control-denied-action c)
                                        (unit-control-denied-unit c)
                                        (unit-control-denied-rule c)))))))

(define-condition unit-control-needs-confirmation (code-error)
  ((unit :initarg :unit :reader unit-control-needs-confirmation-unit :initform nil)
   (action :initarg :action :reader unit-control-needs-confirmation-action :initform nil)
   (resource :initarg :resource :reader unit-control-needs-confirmation-resource :initform nil
             :documentation "The permission resource (\"stop:shell-job-1\")."))
  (:documentation "The rules ask for this action (the agent would get an
approval request): the caller confirms with its user and calls again with
confirmed true. The TUI shows its confirm dialog instead.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "~a ~a needs confirmation: call again with confirmed true"
                                        (unit-control-needs-confirmation-action c)
                                        (unit-control-needs-confirmation-unit c)))))))

(define-condition unit-control-failed (code-error)
  ((unit :initarg :unit :reader unit-control-failed-unit :initform nil)
   (action :initarg :action :reader unit-control-failed-action :initform nil))
  (:documentation "The action was allowed but could not be carried out (input
to a finished unit or a thread, stdin already closed, a restart that cannot
launch). The message is the unit tool's own text.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "~a ~a failed"
                                        (unit-control-failed-action c)
                                        (unit-control-failed-unit c)))))))

(define-condition subscription-not-found (code-error)
  ((id :initarg :id :reader subscription-not-found-id :initform nil))
  (:documentation "units/unsubscribe (CLIENT-UNSUBSCRIBE-UNITS) of an id that is
not an open subscription of the session.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "no units subscription ~s in this session"
                                        (subscription-not-found-id c)))))))

;;; H3e-1: skills and path-scoped rules. Discovery never lets these escape:
;;; DISCOVER-SKILLS / DISCOVER-RULES turn each into a note and skip the file.

(define-condition skill-format-error (code-error)
  ((path :initarg :path :reader skill-format-error-path :initform nil
         :documentation "The SKILL.md pathname.")
   (reason :initarg :reason :reader skill-format-error-reason :initform nil
           :documentation "Why it is skipped: \"no frontmatter\", \"bad frontmatter (…)\",
\"name is missing\", \"name \\\"X\\\" is not lowercase letters, digits and hyphens
(at most 64)\", \"name \\\"X\\\" does not match its directory \\\"Y\\\"\" or
\"description is missing\"."))
  (:documentation "H3e-1: a SKILL.md that is not an Agent Skill (agentskills.io).")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "skill at ~a: ~a"
                                        (and (skill-format-error-path c)
                                             (uiop:native-namestring (skill-format-error-path c)))
                                        (skill-format-error-reason c)))))))

(define-condition rule-format-error (code-error)
  ((path :initarg :path :reader rule-format-error-path :initform nil
         :documentation "The rule file's pathname.")
   (reason :initarg :reason :reader rule-format-error-reason :initform nil
           :documentation "Why it is skipped: \"bad frontmatter (…)\" or \"paths must
be a list of strings or a comma-separated string\"."))
  (:documentation "H3e-1: a rules/*.md file whose frontmatter cannot be used.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c)
                                (format nil "rule at ~a: ~a"
                                        (and (rule-format-error-path c)
                                             (uiop:native-namestring (rule-format-error-path c)))
                                        (rule-format-error-reason c)))))))

(define-condition instruction-set-error (code-error)
  ()
  (:documentation "H3e-1: the instruction set cannot be committed or read: two
components with one role, a snapshot that is not data, a text that is missing
or does not match its hash (src/instruction-sets.lisp). The message says which.")
  (:report (lambda (c s)
             (format s "~a" (or (code-error-message c) "instruction set error")))))
