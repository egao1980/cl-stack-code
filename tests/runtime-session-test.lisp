(in-package #:cl-stack-code/tests)

;;; #97: sessions that are not Lisp (backend python, node, shell,
;;; powershell). First the parts that start no process: settings, flags,
;;; checks, the policy, the texts. Then real sessions with the scripted model:
;;; python3 and bash, each skipped with the reason when its program or its
;;; backend system is missing.

(defun session-settings (&rest kv)
  "A settings.json text with a session object from alternating keys and values."
  (json:encode (args "session" (apply #'args kv))))

(defun session-layer (&rest plist)
  (make-settings :lisp-image plist))

;;; Settings and flags.

(deftest runtime-session-settings-object
  (let ((s (parse-settings (session-settings "image" "spawn" "backend" "python"
                                             "command" "uv run python"))))
    (multiple-value-bind (image backend observe policy program command) (lisp-image-settings s)
      (ok (equal '(:spawn) image))
      (ok (equal "python" backend))
      (ok (null observe))
      (ok (eq :turn policy))
      (ok (null program))
      (ok (equal "uv run python" command)))
    (ok (lisp-image-enabled-p s))
    (ok (foreign-session-p s)))
  (let ((s (parse-settings (session-settings "image" "spawn" "backend" "shell" "program" "zsh"))))
    (ok (equal "zsh" (nth-value 4 (lisp-image-settings s))))
    (ok (foreign-session-p s)))
  (ok (not (foreign-session-p (parse-settings (session-settings "image" "spawn" "backend" "slynk"))))
      "swank and slynk are Lisp images under either name")
  (ok (equal "node" (nth-value 1 (lisp-image-settings
                                  (parse-settings (lisp-settings "image" "spawn" "backend" "node")))))
      "lispImage is an alias: it takes the new backends too")
  (ok (equal '("swank" "slynk" "python" "node" "shell" "powershell") +session-backend-names+))
  (let ((merged (merge-settings (parse-settings (lisp-settings "image" "spawn"))
                                (parse-settings (session-settings "backend" "python")))))
    (ok (equal '(:spawn) (lisp-image-settings merged)))
    (ok (equal "python" (nth-value 1 (lisp-image-settings merged)))
        "across files the two names are one object, merged per key")))

(deftest-parametrize runtime-session-settings-errors
    ((json key)
     :ids ("not-object" "backend" "program-empty" "command-type" "both-names" "alias-backend"
           "image")
     ("{\"session\": true}" "session")
     ("{\"session\": {\"backend\": \"ruby\"}}" "session.backend")
     ("{\"session\": {\"program\": \" \"}}" "session.program")
     ("{\"session\": {\"command\": 5}}" "session.command")
     ("{\"session\": {\"image\": \"spawn\"}, \"lispImage\": {\"image\": \"spawn\"}}" "lispImage")
     ("{\"lispImage\": {\"backend\": \"cmucl\"}}" "lispImage.backend")
     ("{\"session\": {\"image\": \"attach:x\"}}" "session.image"))
  (let ((c (failure (parse-settings json))))
    (ok (typep c 'settings-error))
    (ok (and c (equal key (settings-error-key c))))))

(deftest runtime-session-program-is-a-user-key
  (with-project (project config) '()
    (write-file project ".cl-stack-code/settings.json"
                (session-settings "image" "spawn" "backend" "shell" "program" "/tmp/not-yours"))
    (write-file project ".cl-stack-code/settings.local.json" (session-settings "command" "evil"))
    (let ((s (load-settings project :user-config-dir config)))
      (multiple-value-bind (image backend observe policy program command) (lisp-image-settings s)
        (declare (ignore observe policy))
        (ok (equal '(:spawn) image) "the project file still turns the session on")
        (ok (equal "shell" backend))
        (ok (null program) "a project file cannot choose the program")
        (ok (null command) "a local file cannot either")))
    (write-file config "settings.json" (session-settings "program" "zsh"))
    (ok (equal "zsh" (nth-value 4 (lisp-image-settings (load-settings project :user-config-dir config))))
        "the user file can")))

(deftest runtime-session-flags
  (let ((layer (invocation-settings (parse-arguments '("-p" "--session" "python" "hi")))))
    (ok (equal '(:spawn) (getf (settings-lisp-image layer) :image)))
    (ok (equal "python" (getf (settings-lisp-image layer) :backend))))
  (let ((layer (invocation-settings (parse-arguments '("-p" "--session" "attach:4005" "hi")))))
    (ok (equal '(:attach "127.0.0.1" 4005) (getf (settings-lisp-image layer) :image)))
    (ok (null (getf (settings-lisp-image layer) :backend)) "a designator leaves the backend alone"))
  (ok (equal '(:off) (getf (settings-lisp-image
                            (invocation-settings (parse-arguments '("-p" "--session" "off" "hi"))))
                           :image)))
  (let ((c (failure (parse-arguments '("-p" "--session" "ruby" "hi")))))
    (ok (typep c 'code-usage-error))
    (ok (has "unknown --session \"ruby\": use spawn, attach:[HOST:]PORT, off or a backend (swank, slynk, python, node, shell, powershell)"
             (princ-to-string c))))
  (let ((c (failure (parse-arguments '("-p" "--session" "python" "--lisp-image" "spawn" "hi")))))
    (ok (typep c 'code-usage-error))
    (ok (has "--session and --lisp-image are the same flag" (princ-to-string c)))))

;;; The checks before anything starts.

(deftest-parametrize runtime-session-checks
    ((plist mode deny error)
     :ids ("python" "shell-program" "python-command" "accept-edits" "bypass" "plan" "preview"
           "attach" "observe" "program-python" "command-shell" "bash-denied" "spawn-denied"
           "spawn-denied-glob" "eval-denied" "off-in-plan" "lisp-bash-denied")
     ('(:image (:spawn) :backend "python") :default nil nil)
     ('(:image (:spawn) :backend "shell" :program "zsh") :default nil nil)
     ('(:image (:spawn) :backend "python" :command "uv run python") :default nil nil)
     ('(:image (:spawn) :backend "node") :accept-edits nil nil)
     ('(:image (:spawn) :backend "powershell") :bypass-permissions nil nil)
     ('(:image (:spawn) :backend "python") :plan nil
      "a python session is not available in plan mode: its code runs outside the plan area and its sandbox")
     ('(:image (:spawn) :backend "shell") :preview nil
      "a shell session is not available in preview mode: its code runs outside the preview area and its sandbox")
     ('(:image (:attach "127.0.0.1" 4005) :backend "python") :default nil
      "a python session starts with spawn only")
     ('(:image (:attach "127.0.0.1" 4005) :backend "node" :observe t) :default nil
      "a node session starts with spawn only")
     ('(:image (:spawn) :backend "python" :program "zsh") :default nil
      "session.program is for backend shell; backend python takes session.command")
     ('(:image (:spawn) :backend "shell" :command "zsh -f") :default nil
      "session.command is not for backend shell")
     ('(:image (:spawn) :backend "python") :bypass-permissions '("bash" "*")
      "a python session cannot start: A rule denies the bash tool.")
     ('(:image (:spawn) :backend "shell") :default '("repl-spawn" "image:spawn:shell")
      "a shell session cannot start: the deny rule repl-spawn(image:spawn:shell) covers repl-spawn(image:spawn:shell)")
     ('(:image (:spawn) :backend "shell") :default '("repl-*" "image:spawn:*")
      "a shell session cannot start: the deny rule repl-*(image:spawn:*)")
     ('(:image (:spawn) :backend "python") :default '("repl-eval" "session:python:eval") nil)
     ('(:backend "python") :plan nil nil)
     ('(:image (:spawn)) :default '("bash" "*") nil))
  (let* ((settings (merge-settings
                    (apply #'session-layer plist)
                    (and deny (make-settings
                               :deny (list (a:make-permission-rule (first deny) (second deny) :deny))))))
         (c (failure (check-lisp-image-settings settings mode))))
    (if error
        (ok (and (typep c 'code-usage-error) (has error (princ-to-string c)))
            (format nil "~a (got ~a)" error c))
        (ok (null c) "accepted"))))

;;; The policy: what a tool call gets, per mode.

(defun session-verdict (settings action &rest resources)
  "(effect feedback) of CODE-PERMISSION-POLICY for SETTINGS on ACTION and
RESOURCES; (NIL NIL) when it has no opinion (the rules and the ask decide)."
  (let ((policy (cl-stack-code::code-permission-policy settings)))
    (if (null policy)
        (list nil nil)
        (multiple-value-bind (effect rule) (funcall policy action resources :ask)
          (list effect (and rule (a:permission-rule-feedback rule)))))))

(defun session-mode-settings (mode &key (backend "python") deny observe)
  (make-settings :permission-mode mode
                 :lisp-image (list* :image (if observe '(:attach "127.0.0.1" 4005) '(:spawn))
                                    :backend backend
                                    (and observe '(:observe t)))
                 :deny (and deny (list (a:make-permission-rule (first deny) (second deny) :deny)))))

(deftest-parametrize runtime-session-policy-by-mode
    ((mode action resource effect)
     :ids ("default-python" "default-shell" "accept-edits-shell" "bypass-shell"
           "plan-python" "plan-shell" "plan-javascript" "plan-powershell" "plan-load"
           "plan-spawn" "plan-attach-url" "plan-attach-python" "plan-attach-powershell"
           "plan-compile" "preview-python" "preview-shell"
           "preview-spawn" "preview-attach-python" "plan-lisp-pure" "plan-lisp-eval-symbol"
           "plan-lisp-load-symbol" "plan-lisp-spawn" "plan-lisp-attach" "plan-lisp-attach-host-python"
           "plan-lookup")
     (:default "repl-eval" '("session:python:eval") nil)
     (:default "repl-eval" '("session:shell:eval") nil)
     (:accept-edits "repl-eval" '("session:shell:eval") nil)
     (:bypass-permissions "repl-eval" '("session:shell:eval") nil)
     (:plan "repl-eval" '("session:python:eval") :deny)
     (:plan "repl-eval" '("session:shell:eval") :deny)
     (:plan "debug-eval-in-frame" '("session:javascript:eval") :deny)
     (:plan "inspect" '("session:powershell:eval") :deny)
     (:plan "repl-load-system" '("session:python:load:os") :deny)
     (:plan "repl-spawn" '("image:spawn:shell") :deny)
     (:plan "repl-connect" '("image:node:ws://127.0.0.1:9229/abc") :deny)
     (:plan "repl-connect" '("image:python:127.0.0.1:5000") :deny)
     (:plan "repl-connect" '("image:powershell:example.org:5001") :deny)
     (:plan "repl-compile" '("path:a.py" "session:python:eval") :deny)
     (:preview "repl-eval" '("session:python:eval") :deny)
     (:preview "repl-eval" '("session:shell:eval") :deny)
     (:preview "repl-spawn" '("image:spawn:python") :deny)
     (:preview "repl-connect" '("image:python:127.0.0.1:5000") :deny)
     (:plan "repl-eval" '("lisp:pure") nil)
     (:plan "repl-eval" '("lisp:calls my:eval") nil)
     (:plan "repl-eval" '("lisp:calls my:load:x") nil)
     (:plan "repl-spawn" '("image:spawn") nil)
     (:plan "repl-connect" '("image:127.0.0.1:4005") nil)
     (:plan "repl-connect" '("image:python:4005") nil)
     (:plan "repl-describe" '("*") nil))
  (destructuring-bind (got feedback)
      (apply #'session-verdict (session-mode-settings mode) action resource)
    (ok (eq effect got) (format nil "~(~a~) ~a ~{~a~^ ~} → ~(~a~)" mode action resource got))
    (when effect
      (ok (equal cl-stack-code::+session-area-feedback+ feedback) "the feedback says why"))))

(deftest runtime-session-policy-bash-denied
  (let ((settings (session-mode-settings :bypass-permissions :deny '("bash" "*"))))
    (ok (equal (list :deny cl-stack-code::+session-bash-denied-feedback+)
               (session-verdict settings "repl-eval" "session:shell:eval"))
        "a deny rule on bash covers shell code")
    (ok (equal :deny (first (session-verdict settings "repl-eval" "session:python:eval"))))
    (ok (equal :deny (first (session-verdict settings "repl-load-system" "session:python:load:os"))))
    (ok (equal :deny (first (session-verdict settings "repl-spawn" "image:spawn:shell"))))
    (ok (null (first (session-verdict settings "repl-eval" "lisp:calls uiop:run-program")))
        "Lisp code keeps its own resources and rules"))
  (ok (null (first (session-verdict (session-mode-settings :default :deny '("bash" "bash:rm *"))
                                    "repl-eval" "session:shell:eval")))
      "a rule on some bash commands does not reach session code (it asks)")
  (ok (equal :deny (first (session-verdict (session-mode-settings :default :deny '("*" "*"))
                                           "repl-eval" "session:python:eval")))))

(deftest runtime-session-policy-observe
  (let ((settings (session-mode-settings :default :backend "swank" :observe t)))
    (ok (equal (list :deny cl-stack-code::+session-observe-feedback+)
               (session-verdict settings "repl-spawn" "image:spawn:python")))
    (ok (equal :deny (first (session-verdict settings "repl-connect" "image:node:ws://127.0.0.1:9229/x"))))
    (ok (equal :deny (first (session-verdict settings "repl-connect" "image:python:127.0.0.1:5000")))
        "#99: an attach to a Python helper is not Lisp")
    (ok (null (first (session-verdict settings "repl-connect" "image:127.0.0.1:4005"))))
    (ok (null (first (session-verdict settings "repl-eval" "lisp:pure"))))))

(deftest runtime-session-policy-is-off-without-a-session
  (ok (null (cl-stack-code::code-permission-policy (make-settings)))
      "no session: the run's policy is what it was")
  (ok (null (session-permission-policy (make-settings :permission-mode :plan))))
  (ok (session-permission-policy (session-mode-settings :default :backend "swank"))
      "a Lisp image has it too: the agent can spawn another session itself"))

(deftest runtime-session-policy-explains
  (let ((decision (policy-protocol:evaluate-policy
                   'session-code
                   (list :action "repl-eval" :resources '("lisp:reads x" "session:shell:eval")
                         :context (session-policy-context (session-mode-settings :preview))))))
    (ok (eq :forbid (policy-protocol:decision-effect decision)))
    (ok (equal "area-eval" (policy-protocol:policy-rule-id (policy-protocol:decision-rule decision))))
    (ok (equal "session:shell:eval" (policy-protocol:decision-resource decision)) "the resource that decided")
    (ok (policy-protocol:decision-proof decision) "the decision carries its proof")
    (let ((why (policy-protocol:decision-why-not decision "bash-denied-eval")))
      (ok (and why (eq :condition (policy-protocol:policy-why-not-reason why)))
          "why the bash rule did not decide: its condition is false")))
  (ok (equal '(("mode" "default") ("bash" "denied"))
             (mapcar (lambda (fact) (mapcar #'string-downcase (mapcar #'string fact)))
                     (session-policy-context
                      (session-mode-settings :default :deny '("bash" "*")))))))

;;; Texts: description, prompt section, state, banner, marker, notices.

(defparameter +python-info+
  '(:name "image" :language :python :implementation "CPython" :version "3.12.1" :pid 4242
    :context "__main__" :capabilities (:eval :output) :spawned t)
  "What LISP-MCP/AGENT:LISP-TOOLS-CONNECTION-INFO says of a Python session.")

(defun started-session (info &rest plist)
  "A settings object as START-LISP-IMAGE leaves it after the connection said
INFO (a LISP-TOOLS-CONNECTION-INFO plist)."
  (let ((settings (apply #'session-layer plist)))
    (cl-stack-code::%note-session-info settings info)
    settings))

(deftest runtime-session-info
  (ok (equal '(:language "python" :implementation "CPython" :version "3.12.1" :context "__main__")
             (cl-stack-code::%session-info-of +python-info+)))
  (ok (equal '(:language "shell" :implementation "GNU bash" :version "5.2.37" :context "/srv/my app (x)")
             (cl-stack-code::%session-info-of
              '(:name "image" :language :shell :implementation "GNU bash" :version "5.2.37"
                :context "/srv/my app (x)")))
      "lisp-mcp#46: no text to parse, so any context reads back")
  (ok (null (cl-stack-code::%session-info-of nil)) "no connection")
  (ok (null (cl-stack-code::%session-info-of '(:name "image" :closed t))) "closed")
  (ok (null (session-info (session-layer :image '(:spawn) :backend "python"))) "nothing before the start")
  (ok (equal "CPython" (getf (session-info (started-session +python-info+ :image '(:spawn)
                                                                                :backend "python"))
                             :implementation))))

(deftest runtime-session-texts
  (let ((before (session-layer :image '(:spawn) :backend "python"))
        (after (started-session +python-info+ :image '(:spawn) :backend "python")))
    (ok (equal "python session (spawned)" (lisp-image-description before)))
    (ok (equal "python session (spawned, CPython 3.12.1, context __main__)"
               (lisp-image-description after)))
    (ok (equal "python session" (session-label after)))
    (ok (equal "λ image" (session-label (session-layer :image '(:spawn)))))
    (ok (equal '(:name "image"
                 :description "python session (spawned, CPython 3.12.1, context __main__)"
                 :observe nil :on-debugger :turn :debuggers () :label "python session")
               (lisp-image-state after)))
    (ok (equal "javascript session"
               (session-label (started-session '(:name "image" :language :javascript :implementation "Node.js" :version "v22.1.0" :pid 1
                                                 :context "main" :spawned t)
                                               :image '(:spawn) :backend "node")))
        "the language is the connection's word once it started")))

(deftest runtime-session-banner-and-marker
  (let* ((image (lisp-image-state (started-session +python-info+ :image '(:spawn)
                                                                       :backend "python")))
         (state (fresh-state :cwd #p"/srv/app/" :image image)))
    (ok (null (image-banner-text state)))
    (ok (equal (format nil " mock · default · python session · ~a" (native #p"/srv/app/"))
               (status-line-text state)))
    (setf (getf (state-image state) :debuggers)
          '((:connection "image" :thread "MainThread" :level 1
             :condition "ZeroDivisionError: division by zero
second line")))
    (ok (equal "python session is in the debugger: ZeroDivisionError: division by zero (thread MainThread)"
               (image-banner-text state)))
    (ok (has "python session (debugger)" (status-line-text state)))
    (ok (not (has "swank" (image-banner-text state))))
    (ok (not (has "λ" (status-line-text state))) "no Lisp wording for a session that is not Lisp")))

(deftest runtime-session-notices
  (let ((dbg (make-instance 'lt:image-event :kind :debugger :connection "image" :thread 1 :level 1
                                            :condition "ValueError: boom" :text "<lisp-image-event …>"))
        (job (make-instance 'lt:image-event :kind :job :connection "image" :job "j1" :job-state :done
                                            :text "<lisp-image-event …>"))
        (other (make-instance 'lt:image-event :kind :job :connection "shell-1" :job "j2"
                                              :job-state :failed :text "<lisp-image-event …>")))
    (ok (equal "python session entered the debugger (thread 1, level 1): ValueError: boom"
               (image-event-notice dbg "python session")))
    (ok (equal "python session: job j1 done" (image-event-notice job "python session")))
    (ok (equal "session shell-1: job j2 failed" (image-event-notice other "python session"))
        "a session the agent started is named by its connection")
    (ok (equal "λ image: job j2 failed" (image-event-notice other))
        "a Lisp image's notices are H4b's")
    (ok (equal "python session: job j1 done"
               (getf (rest (image-event-message job "python session")) :notice)))))

(deftest runtime-session-system-prompt
  (with-project (project config) '()
    (let ((settings (started-session +python-info+ :image '(:spawn) :backend "python"))
          (tools (lt:make-lisp-tools :root project)))
      (unwind-protect
           (let ((prompt (assemble-system-prompt project :settings settings :user-config-dir config
                                                         :lisp-image tools)))
             (ok (has (format nil "# Live session~%- Session: python session (spawned, CPython 3.12.1, context __main__), connection \"image\"~%")
                      prompt))
             (ok (has "take python source on this session" prompt))
             (ok (not (has "# Lisp image" prompt)))
             (ok (has (lt:lisp-tools-instructions tools) prompt)))
        (lt:close-lisp-tools tools)))))

;;; Real sessions.

(defun runtime-missing (system &rest command)
  "NIL when the backend SYSTEM is installed and COMMAND (a program and its
arguments) runs; else the reason to skip."
  (cond ((null (asdf:find-system system nil))
         (format nil "the backend system ~a is not installed" system))
        ((not (eql 0 (nth-value 2 (handler-case
                                      (uiop:run-program command :output nil :error-output nil
                                                                :ignore-error-status t)
                                    (error () (values nil nil 127))))))
         (format nil "~a does not run here" (first command)))
        (t nil)))

(defun python-missing () (runtime-missing "repl-backend-python" "python3" "--version"))
(defun bash-missing () (runtime-missing "repl-backend-shell" "bash" "--version"))

(defmacro with-runtime ((missing) &body body)
  "BODY, or a skip with the reason when (MISSING) gives one."
  (let ((why (gensym "WHY")))
    `(let ((,why (,missing)))
       (if ,why
           (skip ,why)
           (progn ,@body)))))

(defun session-stream-run (project config argv steps)
  (code project config (append '("-p" "--output-format" "stream-json") argv) :steps steps))

(deftest runtime-session-cli-python
  (with-runtime (python-missing)
    (with-project (project config) '()
      (write-file project ".cl-stack-code/settings.json"
                  (session-settings "image" "spawn" "backend" "python"))
      (multiple-value-bind (exit out err backend)
          (session-stream-run project config
                              '("--allowed-tools" "repl-eval(session:python:eval)" "divide")
                              (list (list :tool "repl-eval" (json-args "code" "6 * 7"))
                                    (list :tool "repl-eval" (json-args "code" "1 / 0"))
                                    (list :tool "debug-backtrace" "{}")
                                    "It divides by zero."))
        (ok (= 0 exit) err)
        (let ((init (first (events out "system"))))
          (ok (not (member "lisp_image" (jkeys init) :test #'string=))
              "no lisp_image for a session that is not Lisp")
          (ok (equal "spawn" (jget init "session" "kind")))
          (ok (equal "python" (jget init "session" "backend")))
          (ok (equal "python" (jget init "session" "language")))
          (ok (stringp (jget init "session" "implementation")))
          (ok (stringp (jget init "session" "version")))
          (ok (stringp (jget init "session" "context")))
          (ok (member "repl-eval" (coerce (jget init "tools") 'list) :test #'string=)))
        (ok (has "42" (jget (tool-result-named out "repl-eval" 0) "content")))
        (let ((stop (jget (tool-result-named out "repl-eval" 1) "content")))
          (ok (has "ZeroDivisionError" stop) "the error stop is the call's result")
          (ok (has "DEBUGGER" stop)))
        (ok (has "0:" (jget (tool-result-named out "debug-backtrace") "content")) "the backtrace")
        (ok (null (events out "image_event")) "a tool call's error stop is not an image event")
        (let ((system (request-system (first (scripted-requests backend)))))
          (ok (has "# Live session" system))
          (ok (has "- Session: python session (spawned, " system)))
        (ok (equal "success" (jget (car (last (json-lines out))) "subtype")))))))

(deftest runtime-session-cli-python-job
  (with-runtime (python-missing)
    (with-project (project config) '()
      (multiple-value-bind (exit out err backend)
          (session-stream-run project config
                              '("--session" "python" "--allowed-tools" "repl-eval(session:python:eval)" "wait")
                              (list (list :tool "repl-eval"
                                          (json-args "code" "import time; time.sleep(3); 7" "timeout" 1))
                                    (list :tool "job-wait" (json-args "id" "j1" "timeout" 30))
                                    ;; the event is written on the loop while the run goes on:
                                    ;; -p does not wait for events after its last answer
                                    (list :tool "repl-eval" (json-args "code" "time.sleep(1); 8"))
                                    "Done."))
        (declare (ignorable backend))
        (ok (= 0 exit) err)
        (ok (has "job j1" (jget (tool-result-named out "repl-eval") "content"))
            "past its timeout the call goes on as a job")
        (let ((event (first (events out "image_event"))))
          (ok event (format nil "the job's end is an image event~@[ (results: ~{~a~^ | ~})~]"
                            (and (null event)
                                 (mapcar (lambda (e) (jget e "content")) (tool-result-events out)))))
          (when event
            (ok (equal "job" (jget event "kind")))
            (ok (equal "image" (jget event "connection")))
            (ok (equal "j1" (jget event "job")))))))))

(deftest-parametrize runtime-session-cli-permissions
    ((backend code argv status reason)
     :ids ("python-ask" "python-allow" "python-allow-tool" "python-deny" "python-bypass"
           "python-accept-edits" "shell-ask" "shell-allow" "shell-deny" "shell-bypass"
           "shell-allow-python-only")
     ("python" "1 + 1" '() "denied" "headless")
     ("python" "1 + 1" '("--allowed-tools" "repl-eval(session:python:eval)") "done" nil)
     ("python" "1 + 1" '("--allowed-tools" "repl-eval") "done" nil)
     ("python" "1 + 1" '("--allowed-tools" "repl-eval" "--disallowed-tools" "repl-eval(session:python:eval)")
      "denied" "denied")
     ("python" "1 + 1" '("--permission-mode" "bypassPermissions") "done" nil)
     ("python" "1 + 1" '("--permission-mode" "acceptEdits") "denied" "headless")
     ("shell" "echo $((1 + 1))" '() "denied" "headless")
     ("shell" "echo $((1 + 1))" '("--allowed-tools" "repl-eval(session:shell:eval)") "done" nil)
     ("shell" "echo $((1 + 1))" '("--allowed-tools" "repl-eval" "--disallowed-tools" "*(session:shell:eval)")
      "denied" "denied")
     ("shell" "echo $((1 + 1))" '("--permission-mode" "bypassPermissions") "done" nil)
     ("shell" "echo $((1 + 1))" '("--allowed-tools" "repl-eval(session:python:eval)") "denied" "headless"))
  ;; reason: "headless" = an ask -p could not put to anyone; "denied" = a rule
  (let ((why (if (string= backend "python") (python-missing) (bash-missing))))
    (if why
        (skip why)
        (with-project (project config) '()
          (multiple-value-bind (exit out err)
              (session-stream-run project config (append (list "--session" backend) argv '("run it"))
                                  (list (list :tool "repl-eval" (json-args "code" code)) "Ran."))
            (ok (= 0 exit) err)
            (let ((result (tool-result-named out "repl-eval"))
                  (final (car (last (json-lines out)))))
              (ok (equal status (jget result "status"))
                  (format nil "~a ~{~a~^ ~}: ~a" backend argv (jget result "status")))
              (if reason
                  (ok (equal reason (jget final "permission_denials" 0 "reason")))
                  (ok (has "2" (jget result "content")) "the code ran"))))))))

(deftest-parametrize runtime-session-cli-refused
    ((argv needle)
     :ids ("plan" "preview" "bash-denied" "spawn-denied" "attach" "observe")
     ('("--session" "python" "--permission-mode" "plan") "a python session is not available in plan mode")
     ('("--session" "shell" "--permission-mode" "preview")
      "a shell session is not available in preview mode")
     ('("--session" "shell" "--disallowed-tools" "bash" "--permission-mode" "bypassPermissions")
      "a shell session cannot start: A rule denies the bash tool.")
     ('("--session" "python" "--disallowed-tools" "repl-spawn(image:spawn:python)")
      "a python session cannot start: the deny rule")
     ('("--session" "attach:4005") "a python session starts with spawn only")
     ('("--session" "python" "--lisp-observe") "a python session starts with spawn only"))
  (with-project (project config) '()
    ;; the attach row gets its backend from the project file
    (when (equal argv '("--session" "attach:4005"))
      (write-file project ".cl-stack-code/settings.json" (session-settings "backend" "python")))
    (multiple-value-bind (exit out err backend)
        (code project config (append '("-p") argv '("hi")) :steps (list "Hello."))
      (ok (= 2 exit))
      (ok (equal "" out))
      (ok (has needle err) err)
      (ok (null (scripted-requests backend)) "nothing started, no model call"))))

(deftest runtime-session-cli-missing-interpreter
  (with-runtime (python-missing)
    (with-project (project config) '()
      (write-file config "settings.json"
                  (session-settings "image" "spawn" "backend" "python"
                                    "command" "no-such-python-anywhere"))
      (multiple-value-bind (exit out err backend)
          (code project config '("-p" "hi") :steps (list "Hello."))
        (ok (= 1 exit))
        (ok (equal "" out))
        (ok (has "cl-stack-code: cannot start the python session: " err) err)
        (ok (null (scripted-requests backend)))))))

(deftest runtime-session-cli-agent-spawn-follows-bash
  ;; A Lisp image run: the agent asks for a shell session itself.
  (with-runtime (bash-missing)
    (with-project (project config) '()
      (multiple-value-bind (exit out err)
          (session-stream-run project config
                              '("--lisp-image" "spawn" "--permission-mode" "bypassPermissions"
                                "--disallowed-tools" "bash" "get a shell")
                              (list (list :tool "repl-spawn" (json-args "backend" "shell"))
                                    (list :tool "repl-eval" (json-args "code" "(+ 1 2)"))
                                    "No shell."))
        (ok (= 0 exit) err)
        (let ((spawn (tool-result-named out "repl-spawn")))
          (ok (equal "denied" (jget spawn "status"))
              "bypassPermissions does not lift the bash rule from a shell session")
          (ok (has "A rule denies the bash tool." (jget spawn "content"))))
        (ok (has "=> 3" (jget (tool-result-named out "repl-eval") "content"))
            "the Lisp image itself still works")))))

;;; Interactive: the ask is a dialog; the status line names the session.

(deftest runtime-session-program-asks
  (with-runtime (python-missing)
    (with-project (project config) '()
      (with-code-tui (tui program backend
                          :argv '("--session" "python")
                          :steps (list (list :tool "repl-eval" (json-args "code" "6 * 7")) "42."))
          (project config)
        (ok (wait-for* tui (lambda () (search "python session" (last-row tui)))
                       :timeout *image-timeout*)
            "the status line marker")
        (ok (not (search "λ" (last-row tui))))
        (ok (uiop:string-prefix-p "python session (spawned, "
                                  (getf (state-image (code-program-state program)) :description)))
        (send-line tui "multiply")
        (ok (wait-screen tui "Permission" :timeout *image-timeout*) "session:python:eval asks")
        (ok (on-screen tui "repl-eval"))
        (ok (= 1 (length (scripted-requests backend))) "nothing ran yet")
        (h:tui-type tui "1")
        (ok (wait-screen tui "42." :timeout *image-timeout*))
        (ok (has "42" (result-content
                       (car (last (request-tool-results (second (scripted-requests backend))))))))))))

;;; The SDK: the ask is an approval_request the caller answers.

(deftest runtime-session-client-asks
  (with-runtime (python-missing)
    (with-project (project config) '()
      (with-test-client (client backend events project config
                         :settings (session-layer :image '(:spawn) :backend "python")
                         :steps (list (list :tool "repl-eval" (json-args "code" "6 * 7")) "42."))
        (let* ((s (client-new-session client))
               (turn (client-turn s "multiply"))
               (req (first (pending-now s))))
          (ok req "the run waits for the caller")
          (ok (equal "repl-eval" (event-value req "name")))
          (ok (equal "python" (event-value (code-session-init s) "session" "language")))
          (client-respond-approval s (event-value req "id") :once)
          (let ((result (client-wait turn :timeout 60)))
            (ok (equal "success" (event-value result "subtype"))))
          (ok (has "42" (event-value (first (events-of (code-turn-events turn) "tool_result"))
                                     "content")))
          (ok (typep (failure (client-set-permission-mode s :plan)) 'code-usage-error)
              "the session cannot move to plan mode"))))))
