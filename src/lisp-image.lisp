(in-package #:cl-stack-code)

;;; H4b: the Lisp image layer: lisp-mcp/agent's tools next to the file and
;;; shell tools, one live image, and its debugger events in the agent's inbox.
;;;
;;; Settings and flags (given: src/settings.lisp, src/arguments.lisp)
;;;   "lispImage": {"image", "backend", "observe", "onDebugger"}, merged per
;;;   key; --lisp-image spawn|attach:[HOST:]PORT|off and --lisp-observe go to
;;;   the flag layer. LISP-IMAGE-SETTINGS → (values image backend observe
;;;   on-debugger); LISP-IMAGE-ENABLED-P. Nothing below runs when the merged
;;;   SETTINGS-LISP-IMAGE is NIL (no layer sets a lispImage key), so every
;;;   H3a–H5b path is unchanged.
;;;
;;; Checks (CHECK-LISP-IMAGE-SETTINGS SETTINGS MODE), in -p and in
;;; MAKE-CODE-PROGRAM whenever SETTINGS-LISP-IMAGE is not NIL, before anything
;;; starts (no session written, no model call), CODE-USAGE-ERROR (exit 2):
;;;   observe without attach   "--lisp-observe needs --lisp-image attach:[HOST:]PORT (an observer attaches; it does not spawn)"
;;;   MODE :PLAN, image on     "--lisp-image is not available in plan mode yet (the image would not see the plan area)"
;;;
;;; The source (MAKE-CODE-LISP-TOOLS CWD SETTINGS &key ON-IMAGE-EVENT)
;;;   LISP-MCP/AGENT:MAKE-LISP-TOOLS rooted at CWD, every group, :MODE :OBSERVE
;;;   when observe (else :FULL), :NEEDS-APPROVAL T, :IMAGE-EVENTS T,
;;;   :ON-IMAGE-EVENT as given, and :TOOLS = its catalog minus the names
;;;   HIDDEN-TOOL-NAMES hides (a resource-* deny rule hides a lisp tool as it
;;;   hides a file tool). MAKE-CODE-TOOLS returns it third, after the file and
;;;   shell tools, when LISP-IMAGE-ENABLED-P: (file-tools shell-tools
;;;   lisp-tools). The offered names are the three sources' in that order.
;;;   Permission rules use lisp-mcp's names and resources unchanged:
;;;   repl-eval(lisp:pure), debug-invoke-restart(restart:retry-later),
;;;   repl-load-system(system:my-app). A rule's SPEC is kept as written for
;;;   these tools (PARSE-PERMISSION-RULE's "any other tool" case).
;;;
;;; Starting the image (START-LISP-IMAGE TOOLS SETTINGS) → the tool's text
;;;   spawn   CALL-LISP-TOOL "repl-spawn" {"backend": B, "name": "image"}
;;;   attach  CALL-LISP-TOOL "repl-connect" {"host": H, "port": P,
;;;           "backend": B, "name": "image"}
;;;   The product starts the image itself, before the first turn: permission
;;;   rules do not apply (the user asked for it). Any error →
;;;   LISP-IMAGE-ERROR (exit 1): "cannot start the Lisp image: <cause>" or
;;;   "cannot attach to the Lisp image at H:P: <cause>". The connection is
;;;   named +LISP-IMAGE-CONNECTION+. At the end (headless) or on
;;;   CLOSE-CODE-PROGRAM, CLOSE-LISP-TOOLS: a spawned image is killed, an
;;;   attached one keeps running.
;;;
;;; LISP-IMAGE-DESCRIPTION SETTINGS
;;;   "image (spawned, swank)", "image (attached 127.0.0.1:4005, slynk)",
;;;   "image (attached 127.0.0.1:4005, swank, observe)".
;;;
;;; System prompt (ASSEMBLE-SYSTEM-PROMPT … :LISP-IMAGE TOOLS): after the
;;;   # Environment section (or the plan sections), one section
;;;     # Lisp image
;;;     - Image: <LISP-IMAGE-DESCRIPTION>
;;;     <LISP-MCP/AGENT:LISP-TOOLS-INSTRUCTIONS TOOLS>
;;;   %LISP-IMAGE-SECTIONS TOOLS SETTINGS → that list of one string.
;;;
;;; Events (the source's ON-IMAGE-EVENT; never on the UI thread)
;;;   A queued event (:debugger, :job) is described for people by
;;;   IMAGE-EVENT-NOTICE: "λ image entered the debugger (thread T, level L):
;;;   <the condition's first line>" or "λ image: job jN done" / "λ image: job
;;;   jN failed". IMAGE-EVENT-MESSAGE EVENT → the core event
;;;     (:image-event :kind K :connection C :thread T :level L
;;;                   :condition X :job J :notice N)
;;;   and a :debugger-return → (:image-return :connection C :thread T :level L).
;;;
;;; Headless (-p)
;;;   With the image on: CHECK-LISP-IMAGE-SETTINGS, the three sources,
;;;   START-LISP-IMAGE before the system event, the system prompt section.
;;;   stream-json: the system init event gains "lisp_image": {"name","kind"
;;;   ("spawn"|"attach"),"backend","host","port" (null for spawn),"observe"}
;;;   (only when the image is on). Each queued event, when it arrives, is a
;;;   line {"type":"image_event","kind":"debugger"|"job","connection",
;;;   "thread","level","job","text"} (null where the event has none), written
;;;   on the loop thread, and while the run is going (started, not finished)
;;;   it is posted into the run (LISP-MCP/AGENT:POST-IMAGE-EVENTS): the model
;;;   sees it before its next generate, and a post during the final answer
;;;   makes the loop take one more step (ai-agent-protocol). -p never waits
;;;   for events after the run: they are dropped when the tools close. A
;;;   restart asks (H4a) and -p denies the ask unless a rule allows it
;;;   (permission_denials reason "headless"). Observe mode refuses as a tool
;;;   result in every permission mode, bypassPermissions too. The result
;;;   object is unchanged.
;;;
;;; Interactive (see interactive.lisp "H4b" and program.lisp "H4b")
;;;   MAKE-CODE-PROGRAM does the headless setup (errors before the terminal:
;;;   exit 2 for the checks, 1 for LISP-IMAGE-ERROR) and gives the state
;;;   LISP-IMAGE-STATE. The callback TUI-SENDs IMAGE-EVENT-MESSAGE. The core's
;;;   effects: (:post-image-events) → on the agent thread, POST-IMAGE-EVENTS
;;;   into the run while it is going (else they stay queued);
;;;   (:image-turn) → take the queued events and start a turn (RUN-AI-AGENT-ASYNC
;;;   on the session's turns, or CONTINUE-AI-AGENT-ASYNC) whose message is the
;;;   first event's turn, the others posted right after; none queued → send
;;;   (:turn-end :reason :stop). Its session record's prompt is the first
;;;   event's text. Every :run also posts the queued events right after its
;;;   message (the "notice" policy's events reach the model with the user's
;;;   next message). At each turn end that leaves the program idle, queued
;;;   events → (:image-pending N). The banner (IMAGE-BANNER-TEXT) is one row
;;;   directly above the "─" rule while it is non-NIL. The status line shows
;;;   %IMAGE-MARKER.

(defparameter +lisp-image-connection+ "image"
  "H4b: the connection name of the product's image.")

(defparameter +observe-needs-attach+
  "--lisp-observe needs --lisp-image attach:[HOST:]PORT (an observer attaches; it does not spawn)"
  "The CODE-USAGE-ERROR message of observe without attach.")

(defparameter +image-not-in-plan+
  "--lisp-image is not available in plan mode yet (the image would not see the plan area)"
  "The CODE-USAGE-ERROR message of the image in plan mode.")

(defparameter +image-not-in-preview+
  "--lisp-image is not available in preview mode yet (the image would not see the preview area)"
  "H5c-0: the CODE-USAGE-ERROR message of the image in preview mode.")

;;; #97: sessions that are not Lisp (backend python, node, shell, powershell).
;;;
;;; - Settings: "session" (alias "lispImage"), --session (src/settings.lisp,
;;;   src/arguments.lisp). They spawn only; attach is for swank and slynk.
;;; - Code on such a session runs in its own process, outside the sandbox of
;;;   the bash tool, with the power of the shell. lisp-mcp/agent gives it the
;;;   resources "session:<language>:eval", "session:<language>:load:<name>",
;;;   "image:spawn:<backend>" and, for an attach, "image:<backend>:<host>:<port>"
;;;   or "image:<backend>:<url>" (lisp-mcp 0.12.0, lisp-mcp#47 #48); with no
;;;   rule every call asks. A Lisp scan resource ("lisp:calls x:eval") cannot
;;;   match these globs.
;;; - CHECK-LISP-IMAGE-SETTINGS refuses such a session (CODE-USAGE-ERROR, exit
;;;   2) in plan and preview mode, with attach or observe, with a program /
;;;   command that does not go with the backend, when the policy below
;;;   forbids its spawn, and when a deny rule covers
;;;   repl-spawn(image:spawn:<backend>).
;;; - The policy SESSION-CODE (policy-protocol) decides tool calls, whatever
;;;   the settings' backend (the agent can spawn or attach a session itself
;;;   with repl-spawn / repl-connect). Facts: (mode <permission mode>), (bash
;;;   denied) when a deny rule hides the bash tool, (session observe). It
;;;   forbids the resources above in plan and preview mode and when bash is
;;;   denied, and a spawn or an attach that is not Lisp in observe mode.
;;;   SESSION-PERMISSION-POLICY is its :permission-policy function;
;;;   CODE-PERMISSION-POLICY (src/mcp.lisp) puts it first.
;;; - START-LISP-IMAGE keeps what the connection says about itself
;;;   (LISP-MCP/AGENT:LISP-TOOLS-CONNECTION-INFO, lisp-mcp#46: language,
;;;   implementation, version, context) in the settings object: SESSION-INFO.
;;;   Descriptions, the prompt section, the banner, the status marker and the
;;;   notices name the language ("python session") and never a Lisp backend or
;;;   package.
;;; - stream-json init: "session" {"name","kind","backend","language",
;;;   "implementation","version","context","host","port","observe"} for every
;;;   session; "lisp_image" stays for a Lisp image only.

(defparameter +session-not-in-plan+
  "a ~a session is not available in plan mode: its code runs outside the plan area and its sandbox"
  "#97: the CODE-USAGE-ERROR message of a session that is not Lisp in plan mode (FORMAT: the backend).")

(defparameter +session-not-in-preview+
  "a ~a session is not available in preview mode: its code runs outside the preview area and its sandbox"
  "#97: likewise in preview mode.")

(defparameter +session-spawns-only+
  "a ~a session starts with spawn only: attach and observe are for swank and slynk (the agent can attach with repl-connect, which asks)"
  "#97: the CODE-USAGE-ERROR message of attach with a backend that is not Lisp.")

(defparameter +session-program-needs-shell+
  "session.program is for backend shell; backend ~a takes session.command"
  "#97: the CODE-USAGE-ERROR message of program without backend shell.")

(defparameter +session-command-not-for-shell+
  "session.command is not for backend shell: use session.program (bash, zsh, sh or a path)"
  "#97: the CODE-USAGE-ERROR message of command with backend shell.")

(defparameter +session-area-feedback+
  "Code for a session that is not Lisp cannot run in plan or preview mode: it runs in its own process, outside the area and its sandbox. Use bash, which is confined to the area."
  "#97: the deny feedback of session code, loads, spawns and URL attaches in plan and preview mode.")

(defparameter +session-bash-denied-feedback+
  "A rule denies the bash tool. Code on a session that is not Lisp has the power of the shell, so the same rule denies it. Ask the user to run it, or to change the rule."
  "#97: the deny feedback of session code, loads, spawns and URL attaches when bash is denied.")

(defparameter +session-observe-feedback+
  "This run only observes a Lisp image: a session that is not Lisp cannot be started or attached in observe mode."
  "#97: the deny feedback of a spawn or URL attach in observe mode.")

(defparameter +session-resource-patterns+
  '(("eval" "session:*:eval") ("load" "session:*:load:*") ("spawn" "image:spawn:*")
    ("attach-python" "image:python:*:*") ("attach-powershell" "image:powershell:*:*")
    ("attach-node" "image:node:*:*") ("attach-page" "image:page:*:*"))
  "#97: (id-suffix glob) of the resources lisp-mcp/agent (0.12.0) gives a call
that runs, starts or attaches code outside a Lisp image. An attach glob needs
host and port (or a URL, which has a colon), so a Lisp attach to a host named
python (\"image:python:4005\") does not match it.")

;; Only forbids: a resource no glob matches (a Lisp scan resource such as
;; "lisp:calls x:eval", lisp-mcp#48) gets no decision, which the adapter
;; reads as no opinion. 0.21.0 drops the old permit on the lisp: prefix.
(setf (stack-policy:find-policy 'session-code)
      (stack-policy:make-policy
       :name "session-code"
       :combining :last-match
       :rules (append
               (loop for (suffix glob) in +session-resource-patterns+
                     collect `(forbid :id ,(format nil "area-~a" suffix) :resource ,glob
                                      :when (or (mode plan) (mode preview))
                                      :feedback ,+session-area-feedback+)
                     collect `(forbid :id ,(format nil "bash-denied-~a" suffix) :resource ,glob
                                      :when (bash denied)
                                      :feedback ,+session-bash-denied-feedback+))
               (loop for (suffix glob) in (cddr +session-resource-patterns+)
                     collect `(forbid :id ,(format nil "observe-~a" suffix) :resource ,glob
                                      :when (session observe)
                                      :feedback ,+session-observe-feedback+)))))

(defun session-policy-context (settings &optional (mode (settings-permission-mode settings)))
  "#97: the facts SESSION-CODE decides on for SETTINGS in permission MODE."
  (append (list (list 'mode (permission-mode-name (or mode :default))))
          (and (hidden-tool-names settings '("bash")) (list '(bash denied)))
          (and (nth-value 2 (lisp-image-settings settings)) (list '(session observe)))))

(defun session-permission-policy (settings)
  "#97: the :permission-policy function of SESSION-CODE for SETTINGS, or NIL
when no live session is on (no lisp tools are offered then)."
  (and settings
       (lisp-image-enabled-p settings)
       (plan-mode-permission-policy :policy 'session-code
                                    :context (session-policy-context settings))))

(defun session-spawn-resource (backend)
  "#97: lisp-mcp/agent's resource of repl-spawn with BACKEND."
  (if (member backend +lisp-image-backend-names+ :test #'string=)
      "image:spawn"
      (format nil "image:spawn:~a" backend)))

(defun %check-session-program (settings)
  "#97: session.program goes with backend shell only, session.command with
every other backend; else CODE-USAGE-ERROR."
  (multiple-value-bind (image backend observe on-debugger program command)
      (lisp-image-settings settings)
    (declare (ignore image observe on-debugger))
    (let ((shell (string= backend "shell")))
      (cond ((and program (not shell))
             (error 'code-usage-error
                    :message (format nil +session-program-needs-shell+ backend)))
            ((and command shell)
             (error 'code-usage-error :message +session-command-not-for-shell+))
            (t t)))))

(defun %check-foreign-session (settings mode)
  "#97: the product starts the session before the first turn, so the rules
that would stop the agent's own repl-spawn are asked here: SESSION-CODE
(bash denied) and the settings' deny rules. A refusal → CODE-USAGE-ERROR."
  (let* ((backend (nth-value 1 (lisp-image-settings settings)))
         (resource (session-spawn-resource backend))
         (decision (stack-policy:evaluate-policy
                    'session-code
                    (list :action "repl-spawn" :resources (list resource)
                          :context (session-policy-context settings mode)))))
    (when (eq :forbid (stack-policy:decision-effect decision))
      (error 'code-usage-error
             :message (format nil "a ~a session cannot start: ~a" backend
                              (stack-policy:decision-feedback decision))))
    (multiple-value-bind (effect rule)
        (agent:permission-rules-effect (settings-deny settings) "repl-spawn" (list resource))
      (when (eq effect :deny)
        (error 'code-usage-error
               :message (format nil "a ~a session cannot start: the deny rule ~a(~a) covers repl-spawn(~a)"
                                backend (agent:permission-rule-action rule)
                                (agent:permission-rule-resource rule) resource))))
    t))

(defun check-lisp-image-settings (settings mode)
  "→ T when SETTINGS's lispImage goes with permission MODE; otherwise
CODE-USAGE-ERROR (see the file header). H5c-0: refused in plan mode and in
preview mode, each with its own text. #97: a session that is not Lisp has its
own texts and more checks (%CHECK-FOREIGN-SESSION)."
  (multiple-value-bind (image backend observe) (lisp-image-settings settings)
    (let ((foreign (foreign-session-p settings))
          (enabled (lisp-image-enabled-p settings)))
      (flet ((fail (control &rest args)
               (error 'code-usage-error :message (apply #'format nil control args))))
        (cond ((and foreign enabled (or observe (eq :attach (first image))))
               (fail +session-spawns-only+ backend))
              ((and observe (not (eq :attach (first image))))
               (fail +observe-needs-attach+))
              ((and (member mode '(:plan :preview)) enabled)
               (if foreign
                   (fail (if (eq mode :plan) +session-not-in-plan+ +session-not-in-preview+)
                         backend)
                   (fail (if (eq mode :plan) +image-not-in-plan+ +image-not-in-preview+))))
              (t (when enabled
                   (%check-session-program settings)
                   (when foreign
                     (%check-foreign-session settings mode)))
                 t))))))

(defun %condition-text (condition)
  "CONDITION's report, or its type when the report fails."
  (handler-case (princ-to-string condition)
    (error () (format nil "~a" (type-of condition)))))

(defun %lisp-image-failure (image cause text &optional foreign-backend)
  "Signal LISP-IMAGE-ERROR for designator IMAGE with CAUSE (a condition or
NIL) and the cause's TEXT. #97: with FOREIGN-BACKEND (a session that is not
Lisp), \"cannot start the <backend> session: <cause>\"."
  (error 'lisp-image-error
         :image image :cause cause
         :message (cond (foreign-backend
                         (format nil "cannot start the ~a session: ~a" foreign-backend text))
                        ((eq :attach (first image))
                         (format nil "cannot attach to the Lisp image at ~a:~d: ~a"
                                 (second image) (third image) text))
                        (t (format nil "cannot start the Lisp image: ~a" text)))))

(defun make-code-lisp-tools (cwd settings &key on-image-event)
  "→ the LISP-MCP/AGENT:LISP-TOOLS for CWD and SETTINGS (see the file header)."
  (multiple-value-bind (image backend observe) (lisp-image-settings settings)
    (declare (ignore backend))
    (let ((root (uiop:ensure-directory-pathname cwd))
          (mode (if observe :observe :full)))
      (flet ((make (&optional (tools :all))
               (lt:make-lisp-tools :root root :groups nil :tools tools :mode mode
                                   :needs-approval t :image-events t
                                   :on-image-event on-image-event)))
        ;; A source made with :TOOLS :ALL (lisp-mcp 0.9.0, #21) offers the catalog (filtered by MODE),
        ;; so its names are valid :TOOLS for the real one. It has no
        ;; connection yet: closing it is cheap.
        (let* ((source (make))
               (names (lt:lisp-tools-names source))
               (hidden (hidden-tool-names settings names)))
          (if (null hidden)
              source
              (let ((keep (remove-if (lambda (name) (member name hidden :test #'string=))
                                     names)))
                (lt:close-lisp-tools source)
                ;; :TOOLS NIL offers no tool: say why instead.
                (when (null keep)
                  (%lisp-image-failure image nil "every lisp tool is hidden by a deny rule"))
                (make keep))))))))

(defun %session-info-of (info)
  "#97: SESSION-INFO's plist (:language :implementation :version :context, of
strings) from INFO, the plist of LISP-MCP/AGENT:LISP-TOOLS-CONNECTION-INFO
(lisp-mcp#46); NIL when INFO has no language (no such connection, closed or
stopped)."
  (let ((language (getf info :language)))
    (when language
      (flet ((text (key)
               (let ((value (getf info key)))
                 (and value (princ-to-string value)))))
        (list :language (string-downcase (string language))
              :implementation (text :implementation)
              :version (text :version)
              :context (text :context))))))

(defun %connection-info (tools)
  "LISP-TOOLS-CONNECTION-INFO of the product's connection on TOOLS, or NIL
when the session cannot say: it has started, and what it says is only shown."
  (handler-case (lt:lisp-tools-connection-info tools +lisp-image-connection+)
    (repl-protocol:repl-error () nil)))

(defun %note-session-info (settings info)
  "Keep %SESSION-INFO-OF INFO (LISP-TOOLS-CONNECTION-INFO's plist) under :INFO
in SETTINGS's session plist (the run's own merged settings object)."
  (let ((info (%session-info-of info)))
    (when info
      (setf (slot-value settings 'lisp-image)
            (list* :info info (copy-list (settings-lisp-image settings)))))
    info))

(defun session-info (settings)
  "#97: what the started session said about itself, a plist (:language
:implementation :version :context) of strings, or NIL before
START-LISP-IMAGE (and when its answer could not be read)."
  (and settings (getf (settings-lisp-image settings) :info)))

(defun session-language (settings)
  "#97: the language of SETTINGS's session for people: the connection's own
word (\"python\", \"javascript\", \"shell\") once it started, else the
backend's name."
  (or (getf (session-info settings) :language)
      (nth-value 1 (lisp-image-settings settings))))

(defun session-label (settings)
  "#97: how notices, the banner and the status line name SETTINGS's session:
\"λ image\" for a Lisp image, \"<language> session\" otherwise."
  (if (foreign-session-p settings)
      (format nil "~a session" (session-language settings))
      "λ image"))

(defun start-lisp-image (tools settings)
  "Spawn or attach SETTINGS's image on TOOLS. → the tool's result text;
LISP-IMAGE-ERROR when it fails. #97: program / command go to repl-spawn, and
what the connection said about itself is kept in SETTINGS (SESSION-INFO)."
  (multiple-value-bind (image backend observe on-debugger program command)
      (lisp-image-settings settings)
    (declare (ignore observe on-debugger))
    (destructuring-bind (kind &optional host port) image
      (handler-case
          (let ((text (if (eq kind :attach)
                          (lt:call-lisp-tool tools "repl-connect"
                                             (%json-object "host" host "port" port "backend" backend
                                                           "name" +lisp-image-connection+))
                          (lt:call-lisp-tool tools "repl-spawn"
                                             (apply #'%json-object
                                                    "backend" backend
                                                    "name" +lisp-image-connection+
                                                    (append (and program (list "program" program))
                                                            (and command (list "command" command))))))))
            (%note-session-info settings (%connection-info tools))
            text)
        ;; ERROR, not SERIOUS-CONDITION: an interrupt keeps its own exit.
        (error (e)
          (%lisp-image-failure image e (%condition-text e)
                               (and (foreign-session-p settings) backend)))))))

(defun lisp-image-description (settings)
  "\"image (spawned, swank)\", \"image (attached H:P, B[, observe])\". #97: a
session that is not Lisp is \"python session (spawned, CPython 3.12.1,
context __main__)\", or \"python session (spawned)\" before it started."
  (multiple-value-bind (image backend observe) (lisp-image-settings settings)
    (cond ((foreign-session-p settings)
           (let ((info (session-info settings)))
             (format nil "~a session (spawned~@[, ~a~]~@[, context ~a~])"
                     (session-language settings)
                     (and info (string-trim " " (format nil "~a ~a" (getf info :implementation)
                                                        (getf info :version))))
                     (getf info :context))))
          ((eq :attach (first image))
           (format nil "image (attached ~a:~d, ~a~:[~;, observe~])"
                   (second image) (third image) backend observe))
          (t (format nil "image (spawned, ~a)" backend)))))

(defun %lisp-image-sections (tools settings)
  "→ (\"# Lisp image…\"), the system prompt section for TOOLS. #97: a session
that is not Lisp gets \"# Live session\", with its language."
  (list (if (foreign-session-p settings)
            (format nil "# Live session~%- Session: ~a, connection \"~a\"~%- repl-eval and the other code tools take ~a source on this session. Each call asks the user first unless a rule allows it.~%~a"
                    (lisp-image-description settings) +lisp-image-connection+
                    (session-language settings)
                    (lt:lisp-tools-instructions tools))
            (format nil "# Lisp image~%- Image: ~a~%~a"
                    (lisp-image-description settings)
                    (lt:lisp-tools-instructions tools)))))

(defun %lisp-image-object (settings)
  "The headless init event's \"lisp_image\" object for SETTINGS."
  (multiple-value-bind (image backend observe) (lisp-image-settings settings)
    (let ((attach (eq :attach (first image))))
      (%json-object "name" +lisp-image-connection+
                    "kind" (if attach "attach" "spawn")
                    "backend" backend
                    "host" (if attach (second image) :null)
                    "port" (if attach (third image) :null)
                    "observe" (and observe t)))))

(defun %session-object (settings)
  "#97: the headless init event's \"session\" object for SETTINGS: the
\"lisp_image\" keys, then what the connection said (null before it did)."
  (multiple-value-bind (image backend observe) (lisp-image-settings settings)
    (let ((attach (eq :attach (first image)))
          (info (session-info settings)))
      (flet ((said (key) (or (getf info key) :null)))
        (%json-object "name" +lisp-image-connection+
                      "kind" (if attach "attach" "spawn")
                      "backend" backend
                      "language" (said :language)
                      "implementation" (said :implementation)
                      "version" (said :version)
                      "context" (said :context)
                      "host" (if attach (second image) :null)
                      "port" (if attach (third image) :null)
                      "observe" (and observe t))))))

(defun %session-init-keys (settings)
  "#97: the init event's keys for SETTINGS's session: \"session\" always,
\"lisp_image\" (H4b) for a Lisp image."
  (append (and (not (foreign-session-p settings))
               (list "lisp_image" (%lisp-image-object settings)))
          (list "session" (%session-object settings))))

(defun lisp-image-state (settings)
  "→ the interactive state's image plist for SETTINGS: (:name \"image\"
:description (LISP-IMAGE-DESCRIPTION) :observe B :on-debugger P :debuggers ()),
or NIL when the image is off. #97: a session that is not Lisp adds :LABEL
(SESSION-LABEL), which the banner and the status marker show."
  (when (lisp-image-enabled-p settings)
    (multiple-value-bind (image backend observe on-debugger) (lisp-image-settings settings)
      (declare (ignore image backend))
      (append (list :name +lisp-image-connection+
                    :description (lisp-image-description settings)
                    :observe (and observe t)
                    :on-debugger on-debugger
                    :debuggers '())
              (and (foreign-session-p settings)
                   (list :label (session-label settings)))))))

(defun %image-first-line (text)
  (let ((text (or text "")))
    (subseq text 0 (or (position #\Newline text) (length text)))))

(defun image-event-notice (event &optional label)
  "The transcript notice for a queued LISP-MCP/AGENT:IMAGE-EVENT. #97: LABEL
(SESSION-LABEL; default \"λ image\") names the product's session. With the
label of a session that is not Lisp, an event of another connection (one the
agent started) is named by that connection."
  (let ((who (cond ((null label) "λ image")
                   ((or (string= label "λ image")
                        (equal (lt:image-event-connection event) +lisp-image-connection+)
                        (null (lt:image-event-connection event)))
                    label)
                   (t (format nil "session ~a" (lt:image-event-connection event))))))
    (ecase (lt:image-event-kind event)
      (:debugger
       (format nil "~a entered the debugger (thread ~a, level ~a): ~a"
               who (lt:image-event-thread event) (lt:image-event-level event)
               (%image-first-line (lt:image-event-condition event))))
      (:job
       (format nil "~a: job ~a ~(~a~)"
               who (lt:image-event-job event) (lt:image-event-job-state event)))
      (:debugger-return nil))))

(defun image-event-message (event &optional label)
  "The core event for EVENT: (:image-event …) or (:image-return …). #97:
LABEL goes to IMAGE-EVENT-NOTICE."
  (if (eq :debugger-return (lt:image-event-kind event))
      (list :image-return
            :connection (lt:image-event-connection event)
            :thread (lt:image-event-thread event)
            :level (lt:image-event-level event))
      (list :image-event
            :kind (lt:image-event-kind event)
            :connection (lt:image-event-connection event)
            :thread (lt:image-event-thread event)
            :level (lt:image-event-level event)
            :condition (lt:image-event-condition event)
            :job (lt:image-event-job event)
            :notice (image-event-notice event label))))

(defun image-banner-text (state)
  "NIL, or \"λ image is in the debugger: <condition> (thread T)\" for the
newest debugger of STATE-IMAGE, with \" (+K more)\" when K more wait. #97:
the state's :LABEL replaces \"λ image\" (\"python session is in the
debugger: …\")."
  (let ((debuggers (getf (state-image state) :debuggers)))
    (when debuggers
      (let ((newest (first debuggers)))
        (format nil "~a is in the debugger: ~a (thread ~a)~@[ (+~d more)~]"
                (getf (state-image state) :label "λ image")
                (%image-first-line (getf newest :condition))
                (getf newest :thread)
                (and (rest debuggers) (length (rest debuggers))))))))

(defun %image-marker (state)
  "The status line's image marker: \"λ image\", \"λ image (observe)\",
\"λ image (debugger)\" or \"λ image (observe, debugger)\". #97: the state's
:LABEL replaces \"λ image\" (\"python session (debugger)\")."
  (let ((image (state-image state)))
    (format nil "~a~@[ (~{~a~^, ~})~]"
            (getf image :label "λ image")
            (remove nil (list (and (getf image :observe) "observe")
                              (and (getf image :debuggers) "debugger"))))))

(defun %image-event (state event)
  "The core's H4b events (see interactive.lisp \"H4b\"). → effects."
  (flet ((debuggers () (getf (state-image state) :debuggers))
         (set-debuggers (value) (setf (getf (state-image state) :debuggers) value))
         (image-turn ()
           (setf (state-busy-p state) t)
           (list (list :image-turn)))
         (turn-policy-p () (eq :turn (getf (state-image state) :on-debugger))))
    (destructuring-bind (kind &rest args) event
      (ecase kind
        (:image-event
         (destructuring-bind (&key ((:kind event-kind)) connection thread level condition
                                   notice &allow-other-keys)
             args
           (%add-entry state :kind :notice :text notice)
           (when (eq event-kind :debugger)
             (set-debuggers
              (cons (list :connection connection :thread thread :level level
                          :condition condition)
                    (remove-if (lambda (d)
                                 (and (equal connection (getf d :connection))
                                      (equal thread (getf d :thread))
                                      (eql level (getf d :level))))
                               (debuggers)))))
           (cond ((state-busy-p state) (list (list :post-image-events)))
                 ((turn-policy-p) (image-turn))
                 (t '()))))
        (:image-return
         (destructuring-bind (&key connection thread level &allow-other-keys) args
           (set-debuggers
            (remove-if (lambda (d)
                         (and (equal connection (getf d :connection))
                              (equal thread (getf d :thread))
                              (realp level) (realp (getf d :level))
                              (>= (getf d :level) level)))
                       (debuggers)))
           '()))
        (:image-pending
         (let ((n (first args)))
           (if (and (not (state-busy-p state)) (integerp n) (plusp n) (turn-policy-p))
               (image-turn)
               '())))))))

;;; The image link (private): how the source's ON-IMAGE-EVENT reaches the
;;; product. One lock covers three states: buffering (no sink yet: before
;;; the TUI runs), attached (each event goes to the sink) and closed (events
;;; are dropped). The sink only queues (EVENT:WAKE-CALL or TUI:TUI-SEND), so
;;; holding the lock while it runs is short; after %LINK-CLOSE returns no sink
;;; call is in flight and none follows, so the caller may free its event loop.
;;; Lock order: lisp-mcp calls ON-IMAGE-EVENT outside its own lock, and
;;; %LINK-CLOSE releases this lock before CLOSE-LISP-TOOLS takes lisp-mcp's.

(defstruct (%image-link (:conc-name %link-) (:constructor %make-image-link ()))
  (tools nil)                           ; the LISP-TOOLS, once made
  (lock (bt:make-lock "cl-stack-code image link"))
  (sink nil)                            ; (lambda (event)), or NIL: buffer
  (buffer '())                          ; events before the sink, newest first
  (closed nil))

(defun %link-callback (link)
  "The source's :ON-IMAGE-EVENT for LINK (a reader or job thread)."
  (lambda (tools event)
    (declare (ignore tools))
    (bt:with-lock-held ((%link-lock link))
      (cond ((%link-closed link) nil)
            ((%link-sink link) (funcall (%link-sink link) event))
            (t (push event (%link-buffer link)))))
    nil))

(defun %link-attach (link sink)
  "Deliver LINK's events to SINK from now on; the buffered ones go first, in
order."
  (bt:with-lock-held ((%link-lock link))
    (unless (%link-closed link)
      (setf (%link-sink link) sink)
      (dolist (event (reverse (shiftf (%link-buffer link) '())))
        (funcall sink event))))
  link)

(defun %link-close (link)
  "Stop LINK's deliveries, then CLOSE-LISP-TOOLS its tools (a spawned image
is killed, an attached one keeps running). Idempotent. → NIL"
  (when link
    (bt:with-lock-held ((%link-lock link))
      (setf (%link-closed link) t
            (%link-sink link) nil
            (%link-buffer link) '()))
    (let ((tools (%link-tools link)))
      (when tools
        (lt:close-lisp-tools tools))))
  nil)

(defun %post-if-going (tools run)
  "POST-IMAGE-EVENTS of TOOLS into RUN while it is going (started, not
finished); otherwise the events stay queued."
  (when (and tools run (null (agent:agent-run-finish-reason run)))
    (lt:post-image-events tools run)))
