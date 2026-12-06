(in-package #:cl-stack-code)

;;; Settings: user, project and local JSON files, then the flag layer.
;;; Scalars: the last layer that sets one wins. Rule lists: concatenated in
;;; layer order, later duplicates dropped. env: merged per key, later wins, a
;;; NIL value (JSON null) marks the key unset.

(defparameter +permission-mode-names+
  '("default" "acceptEdits" "bypassPermissions" "plan" "preview")
  "The --permission-mode / permissionMode values, in this order. H5c-0: \"plan\"
explores and proposes a plan document; \"preview\" is H5a's mode (0.4–0.14
\"plan\").")

(defparameter +default-max-turns+ 50
  "maxTurns when no layer sets it.")

(defclass settings ()
  ((model :initarg :model :reader settings-model :initform nil
          :documentation "Provider ref string, or NIL (unset).")
   (max-turns :initarg :max-turns :reader settings-max-turns :initform nil
              :documentation "Integer >= 1, or NIL (unset).")
   (permission-mode :initarg :permission-mode :reader settings-permission-mode
                    :initform nil
                    :documentation ":DEFAULT :ACCEPT-EDITS :BYPASS-PERMISSIONS
:PLAN, or NIL (unset).")
   (allow :initarg :allow :reader settings-allow :initform nil
          :documentation "AI-AGENT-PROTOCOL:PERMISSION-RULEs, effect :ALLOW.")
   (ask :initarg :ask :reader settings-ask :initform nil
        :documentation "PERMISSION-RULEs, effect :ASK.")
   (deny :initarg :deny :reader settings-deny :initform nil
         :documentation "PERMISSION-RULEs, effect :DENY.")
   (env :initarg :env :reader settings-env :initform nil
        :documentation "Alist (name . value) in first-set order; a NIL value
means unset.")
   (append-system-prompt :initarg :append-system-prompt
                         :reader settings-append-system-prompt :initform nil)
   ;; H5b
   (checkpoints :initarg :checkpoints :reader settings-checkpoints :initform nil
                :documentation "The \"checkpoints\" object as a plist of the
keys this layer sets: :ENABLED (T or NIL), :KEEP (an integer >= 1), :KIND
(:AUTO :JJ :GIT :COPY). An absent key is unset; a present :ENABLED NIL means
false. See CHECKPOINT-SETTINGS.")
   ;; H4b
   (lisp-image :initarg :lisp-image :reader settings-lisp-image :initform nil
               :documentation "The \"lispImage\" object as a plist of the keys this
layer sets: :IMAGE (a designator from PARSE-LISP-IMAGE-DESIGNATOR), :BACKEND
(\"swank\" or \"slynk\"), :OBSERVE (T or NIL), :ON-DEBUGGER (:TURN or :NOTICE).
See LISP-IMAGE-SETTINGS.")
   (model-params :initarg :model-params :reader settings-model-params :initform nil
                 :documentation "The \"modelParams\" object as an alist (wire-name
. value) in first-set order; a :NULL value means unset. See
MODEL-PARAMS-LLM-SETTINGS.")
   ;; R4d-4b
   (sandbox :initarg :sandbox :reader settings-sandbox :initform nil
            :documentation "The \"sandbox\" object as a plist of the keys this
layer sets: :NETWORK (:NONE or :ALLOW), :EXTRA-WRITABLE (a list of absolute
directory pathnames), :FAIL-IF-UNAVAILABLE (T or NIL). An absent key is unset;
a present :FAIL-IF-UNAVAILABLE NIL means false. LOAD-SETTINGS keeps it from the
user file and the flag layer only. See SANDBOX-SETTINGS.")
   ;; H3e-1
   (skill-dirs :initarg :skill-dirs :reader settings-skill-dirs :initform nil
               :documentation "\"skillDirs\": directory pathnames (absolute; \"~/\" expanded),
in order. LOAD-SETTINGS keeps it from the user file and the flag layer only.")
   (context-files :initarg :context-files :reader settings-context-files :initform nil
                  :documentation "\"contextFiles\": file pathnames (absolute; \"~/\" expanded),
in order. LOAD-SETTINGS keeps it from the user file and the flag layer only.")
   ;; H3e-2a (src/mcp-config.lisp)
   (mcp :initarg :mcp :reader settings-mcp :initform nil
        :documentation "The MCP keys this layer sets, as a plist: :SERVERS (alist name .
MCP-SERVER-CONFIG, from \"mcpServers\"), :ENABLE-ALL-PROJECT, :ENABLED, :DISABLED (the
project-server approvals), :TIMEOUT, :TOOL-TIMEOUT (ms), :CONFIG-FILES and :STRICT (the
flags). See MCP-SETTINGS.")
   ;; H3f
   (resilience :initarg :resilience :reader settings-resilience :initform nil
               :documentation "The H3f keys (retry, timeouts, contextWindow,
autoCompact, …) as a plist; see src/resilience-config.lisp.")
   ;; H5c-0
   (plan :initarg :plan :reader settings-plan :initform nil
         :documentation "The plan document keys this layer sets, as a plist:
:TEMPLATE (from \"planTemplate\", a keyword of +PLAN-TEMPLATES+), :SAVE-DIRECTORY
(from \"planSaveDirectory\", a relative path string).")
   (files :initarg :files :reader settings-files :initform nil
          :documentation "Settings files this layer was read from, in order."))
  (:documentation "One settings layer, or the merge of several."))

(defmethod print-object ((s settings) stream)
  (print-unreadable-object (s stream :type t)
    (format stream "~@[model ~s~]~@[ files ~d~]" (settings-model s)
            (and (settings-files s) (length (settings-files s))))))

(defun settings-p (x)
  (typep x 'settings))

(defun make-settings (&key model max-turns permission-mode allow ask deny env
                           append-system-prompt files checkpoints lisp-image
                           model-params sandbox skill-dirs context-files mcp resilience
                           plan)
  "A SETTINGS layer. NIL means unset for every scalar. CHECKPOINTS (H5b): a
plist of the checkpoints keys this layer sets. LISP-IMAGE (H4b): a plist of the
lispImage keys this layer sets. MODEL-PARAMS: an alist (wire-name . value) of
the modelParams keys this layer sets (:NULL = unset). SANDBOX (R4d-4b): a plist of the sandbox keys this layer sets. SKILL-DIRS and
CONTEXT-FILES (H3e-1): lists of pathnames. PLAN (H5c-0): a plist of
:TEMPLATE and :SAVE-DIRECTORY."
  (make-instance 'settings :model model :max-turns max-turns
                           :permission-mode permission-mode
                           :allow allow :ask ask :deny deny :env env
                           :append-system-prompt append-system-prompt
                           :checkpoints (copy-list checkpoints)
                           :lisp-image (copy-list lisp-image)
                           :model-params (copy-alist model-params)
                           :sandbox (copy-list sandbox)
                           :skill-dirs (copy-list skill-dirs)
                           :context-files (copy-list context-files)
                           :mcp (copy-list mcp)
                           :resilience (copy-list resilience)
                           :plan (copy-list plan)
                           :files files))

;;; H5b: the checkpoints object.
;;;
;;;   "checkpoints": {"enabled": true, "keep": 50, "kind": "auto"}
;;;
;;; enabled  boolean (default true): record checkpoints. Rewinds of files
;;;          recorded earlier work either way.
;;; keep     integer >= 1 (default +DEFAULT-CHECKPOINT-KEEP+): checkpoints a
;;;          session keeps; older ones are garbage-collected.
;;; kind     "auto" (default), "jj", "git" or "copy": how the files part is
;;;          recorded (RESOLVE-CHECKPOINT-KIND).
;;; Layers merge per key (the last layer that sets a key wins). A bad value
;;; signals SETTINGS-ERROR with key path "checkpoints", "checkpoints.enabled",
;;; "checkpoints.keep" or "checkpoints.kind".

(defparameter +default-checkpoint-keep+ 50
  "H5b: checkpoints.keep when no layer sets it.")

(defparameter +checkpoint-kind-names+ '("auto" "jj" "git" "copy")
  "H5b: the checkpoints.kind values.")

(defun %parse-checkpoints (file value)
  (unless (hash-table-p value)
    (%settings-fail file "checkpoints" "must be an object with enabled, keep and kind"))
  (let ((out '()))
    (multiple-value-bind (enabled present) (%json-present value "enabled")
      (when present
        (unless (member enabled '(t nil))
          (%settings-fail file "checkpoints.enabled" "must be true or false"))
        (setf out (list* :enabled enabled out))))
    ;; JSON false decodes as NIL, which %JSON-PRESENT reports as present.
    (multiple-value-bind (keep present) (%json-present value "keep")
      (when present
        (unless (and (integerp keep) (>= keep 1))
          (%settings-fail file "checkpoints.keep" "must be an integer >= 1"))
        (setf out (list* :keep keep out))))
    (multiple-value-bind (kind present) (%json-present value "kind")
      (when present
        (unless (and (stringp kind) (member kind +checkpoint-kind-names+ :test #'string=))
          (%settings-fail file "checkpoints.kind" "must be one of ~{~a~^, ~}"
                          +checkpoint-kind-names+))
        (setf out (list* :kind (intern (string-upcase kind) :keyword) out))))
    out))

(defun %merge-checkpoints (plists)
  "Per key, the last plist that has it wins."
  (let ((out '()))
    (dolist (plist plists out)
      (loop for (key value) on plist by #'cddr
            do (setf (getf out key) value)))))

(defun checkpoint-settings (settings)
  "→ (values enabled keep kind) of SETTINGS's checkpoints object with the
defaults applied: enabled T, keep +DEFAULT-CHECKPOINT-KEEP+, kind :AUTO."
  (let ((plist (and settings (settings-checkpoints settings))))
    (values (getf plist :enabled t)
            (getf plist :keep +default-checkpoint-keep+)
            (getf plist :kind :auto))))

;;; H4b: the lispImage object (given code).
;;;
;;;   "lispImage": {"image": "spawn", "backend": "swank", "observe": false,
;;;                 "onDebugger": "turn"}
;;;
;;; image       "off" (default), "spawn", or "attach:PORT" / "attach:HOST:PORT"
;;;             (PARSE-LISP-IMAGE-DESIGNATOR): the live image the lisp tools
;;;             start with. --lisp-image sets it from the command line.
;;; backend     "swank" (default) or "slynk".
;;; observe     boolean (default false): the lisp tools in observe mode
;;;             (lisp-mcp/agent :mode :observe). Only with "attach:…".
;;;             --lisp-observe sets it.
;;; onDebugger  "turn" (default) or "notice": what an image event does in the
;;;             interactive mode when no turn runs (see src/lisp-image.lisp).
;;; Layers merge per key. A bad value signals SETTINGS-ERROR with key path
;;; "lispImage", "lispImage.image", "lispImage.backend", "lispImage.observe"
;;; or "lispImage.onDebugger".

(defparameter +lisp-image-backend-names+ '("swank" "slynk")
  "H4b: the backends of a Lisp image.")

;;; #97: sessions that are not Lisp.
;;;
;;;   "session": {"image": "spawn", "backend": "python", "command": "uv run python"}
;;;
;;; - "session" is the neutral name of the object; "lispImage" is its alias.
;;;   One file with both → SETTINGS-ERROR, key "lispImage". Across files and
;;;   flags they are one object, merged per key.
;;; - backend  also "python", "node", "shell", "powershell"
;;;            (+SESSION-BACKEND-NAMES+). These spawn only.
;;; - program  shell only: "bash" (default), "zsh", "sh" or a path.
;;; - command  the interpreter and its leading arguments (not for shell).
;;; - program and command are read from the user file only (LOAD-SETTINGS):
;;;   a repository cannot choose the program that starts.
;;; - Key paths in errors use the name the file used: "session.backend" or
;;;   "lispImage.backend".

(defparameter +foreign-session-backend-names+ '("python" "node" "shell" "powershell")
  "#97: the backends of a session that is not Lisp.")

(defparameter +session-backend-names+
  (append +lisp-image-backend-names+ +foreign-session-backend-names+)
  "#97: the session.backend / lispImage.backend values.")

(defparameter +on-debugger-names+ '("turn" "notice")
  "H4b: the lispImage.onDebugger values.")

(defun parse-lisp-image-designator (string)
  "STRING → (:OFF), (:SPAWN) or (:ATTACH HOST PORT); NIL when it is none of
\"off\", \"spawn\", \"attach:PORT\", \"attach:HOST:PORT\". HOST defaults to
\"127.0.0.1\"; PORT is a decimal integer 1..65535; HOST is not empty and has no
colon."
  (when (stringp string)
    (cond ((string= string "off") (list :off))
          ((string= string "spawn") (list :spawn))
          ((uiop:string-prefix-p "attach:" string)
           (let* ((rest (subseq string (length "attach:")))
                  (colon (position #\: rest))
                  (host (if colon (subseq rest 0 colon) "127.0.0.1"))
                  (port-text (if colon (subseq rest (1+ colon)) rest))
                  (port (and (plusp (length port-text))
                             (every #'digit-char-p port-text)
                             (parse-integer port-text))))
             (and port (<= 1 port 65535)
                  (plusp (length host))
                  (not (find #\: host))
                  (list :attach host port))))
          (t nil))))

(defun %parse-lisp-image (file value &optional (name "lispImage"))
  "→ the session plist of VALUE, the object under key NAME (\"lispImage\" or
\"session\")."
  (flet ((key (sub) (format nil "~a.~a" name sub)))
    (unless (hash-table-p value)
      (%settings-fail file name "must be an object with image, backend, observe and onDebugger"))
    (let ((out '()))
      (multiple-value-bind (image present) (%json-present value "image")
        (when present
          (let ((designator (parse-lisp-image-designator image)))
            (unless designator
              (%settings-fail file (key "image")
                              "must be \"off\", \"spawn\" or \"attach:[HOST:]PORT\""))
            (setf out (list* :image designator out)))))
      (multiple-value-bind (backend present) (%json-present value "backend")
        (when present
          (unless (and (stringp backend)
                       (member backend +session-backend-names+ :test #'string=))
            (%settings-fail file (key "backend") "must be one of ~{~a~^, ~}"
                            +session-backend-names+))
          (setf out (list* :backend backend out))))
      (multiple-value-bind (observe present) (%json-present value "observe")
        (when present
          (unless (member observe '(t nil))
            (%settings-fail file (key "observe") "must be true or false"))
          (setf out (list* :observe observe out))))
      (multiple-value-bind (policy present) (%json-present value "onDebugger")
        (when present
          (unless (and (stringp policy) (member policy +on-debugger-names+ :test #'string=))
            (%settings-fail file (key "onDebugger") "must be one of ~{~a~^, ~}"
                            +on-debugger-names+))
          (setf out (list* :on-debugger (intern (string-upcase policy) :keyword) out))))
      ;; #97
      (dolist (sub '(("program" . :program) ("command" . :command)))
        (multiple-value-bind (text present) (%json-present value (car sub))
          (when present
            (unless (and (stringp text)
                         (plusp (length (string-trim '(#\Space #\Tab) text))))
              (%settings-fail file (key (car sub)) "must be a string that is not empty"))
            (setf out (list* (cdr sub) text out)))))
      out)))

(defun %parse-session-object (file object)
  "#97: the session plist of settings OBJECT, from \"session\" or its alias
\"lispImage\"; NIL when neither is there. Both → SETTINGS-ERROR."
  (multiple-value-bind (session session-p) (%json-present object "session")
    (multiple-value-bind (image image-p) (%json-present object "lispImage")
      (cond ((and session-p image-p)
             (%settings-fail file "lispImage"
                             "is the old name of \"session\": keep one of the two in a file"))
            (session-p (%parse-lisp-image file session "session"))
            (image-p (%parse-lisp-image file image "lispImage"))
            (t nil)))))

(defun lisp-image-settings (settings)
  "→ (values image backend observe on-debugger program command) of SETTINGS's
session (lispImage) object with the defaults applied: image (:OFF), backend
\"swank\", observe NIL, on-debugger :TURN, program and command NIL (#97)."
  (let ((plist (and settings (settings-lisp-image settings))))
    (values (getf plist :image (list :off))
            (getf plist :backend "swank")
            (getf plist :observe nil)
            (getf plist :on-debugger :turn)
            (getf plist :program nil)
            (getf plist :command nil))))

(defun foreign-session-p (settings)
  "#97: true when SETTINGS's session backend is not a Lisp image's (python,
node, shell, powershell)."
  (and (member (nth-value 1 (lisp-image-settings settings))
               +foreign-session-backend-names+ :test #'string=)
       t))

(defun lisp-image-enabled-p (settings)
  "True when SETTINGS's lispImage.image is spawn or attach."
  (not (eq :off (first (lisp-image-settings settings)))))

;;; R4d-4b: the sandbox object (given code).
;;;
;;;   "sandbox": {"network": "none", "extraWritable": ["/abs/dir", "~/cache"],
;;;               "failIfUnavailable": false}
;;;
;;; network            "none" (default) or "allow": the network policy of plan
;;;                    mode's confinement. --allow-network sets "allow" in the
;;;                    flag layer.
;;; extraWritable      array of directories (absolute, or starting with "~/"
;;;                    for the user's home) that plan mode's confinement also
;;;                    makes writable, after the area and the scratch dir.
;;;                    Existence is checked when a plan opens (PLAN-CONFINEMENT).
;;; failIfUnavailable  boolean (default false): when plan mode cannot confine,
;;;                    refuse to run (PLAN-SANDBOX-UNAVAILABLE, exit 1) instead
;;;                    of asking before each bash and job_input call. Claude Code
;;;                    runs unsandboxed unless its failIfUnavailable is set; we
;;;                    never run unconfined silently, so false means "ask".
;;; Layers merge per key (last wins), but LOAD-SETTINGS takes "sandbox" from
;;; the user file and the flag layer only: the project and local files live in
;;; the repository, which must not widen its own sandbox. A bad value signals
;;; SETTINGS-ERROR with key path "sandbox", "sandbox.network",
;;; "sandbox.extraWritable", "sandbox.extraWritable[i]" or
;;; "sandbox.failIfUnavailable".

(defparameter +sandbox-network-names+ '("none" "allow")
  "R4d-4b: the sandbox.network values.")

(defun %sandbox-directory (string)
  "STRING (absolute, or \"~/…\") as a directory pathname, or NIL when it is
neither. \"~/\" is the user's home (USER-HOMEDIR-PATHNAME)."
  (cond ((not (and (stringp string) (plusp (length string)))) nil)
        ((uiop:string-prefix-p "~/" string)
         (uiop:merge-pathnames* (uiop:parse-native-namestring (subseq string 2)
                                                              :ensure-directory t)
                                (user-homedir-pathname)))
        (t (%absolute-directory string))))

(defun %parse-sandbox (file value)
  (unless (hash-table-p value)
    (%settings-fail file "sandbox" "must be an object with network, extraWritable and failIfUnavailable"))
  (let ((out '()))
    (multiple-value-bind (network present) (%json-present value "network")
      (when present
        (unless (and (stringp network) (member network +sandbox-network-names+ :test #'string=))
          (%settings-fail file "sandbox.network" "must be one of ~{~a~^, ~}"
                          +sandbox-network-names+))
        (setf out (list* :network (intern (string-upcase network) :keyword) out))))
    (multiple-value-bind (dirs present) (%json-present value "extraWritable")
      (when present
        (unless (%json-array-p dirs)
          (%settings-fail file "sandbox.extraWritable" "must be an array of directories"))
        (setf out (list* :extra-writable
                         (loop for item across dirs
                               for i from 0
                               collect (or (%sandbox-directory item)
                                           (%settings-fail file (format nil "sandbox.extraWritable[~d]" i)
                                                           "must be an absolute directory or start with ~~/")))
                         out))))
    (multiple-value-bind (fail present) (%json-present value "failIfUnavailable")
      (when present
        (unless (member fail '(t nil))
          (%settings-fail file "sandbox.failIfUnavailable" "must be true or false"))
        (setf out (list* :fail-if-unavailable fail out))))
    out))

(defun sandbox-settings (settings)
  "→ (values network extra-writable fail-if-unavailable) of SETTINGS's sandbox
object with the defaults applied: network :NONE, extra-writable NIL,
fail-if-unavailable NIL."
  (let ((plist (and settings (settings-sandbox settings))))
    (values (getf plist :network :none)
            (getf plist :extra-writable nil)
            (getf plist :fail-if-unavailable nil))))


;;; H3e-1: skillDirs and contextFiles (given code).
;;;
;;;   "skillDirs": ["/abs/skills", "~/more-skills"]
;;;   "contextFiles": ["/abs/context.md", "~/notes.md"]
;;;
;;; Arrays of paths, absolute or starting with "~/" (the user's home). Each
;;; skillDirs entry is a skill root like .claude/skills/ (it holds
;;; <name>/SKILL.md); each contextFiles entry is a user-scope instruction file.
;;; Existence is checked by LOAD-INSTRUCTION-CONTEXT (a note, never an error).
;;; Layers concatenate (user, then the flags), later duplicates dropped; like
;;; "sandbox", LOAD-SETTINGS reads them from the user file and the flag layer
;;; only. --skill-dir and --context-file (repeatable) are the flag layer. A
;;; bad value signals SETTINGS-ERROR with key path "skillDirs",
;;; "skillDirs[i]", "contextFiles" or "contextFiles[i]".

(defun settings-path (string &key directory)
  "H3e-1: STRING (absolute, or \"~/…\") as a pathname (a directory pathname when
DIRECTORY), or NIL when it is neither."
  (cond ((not (and (stringp string) (plusp (length string)))) nil)
        (directory (%sandbox-directory string))
        ((uiop:string-prefix-p "~/" string)
         (uiop:merge-pathnames* (uiop:parse-native-namestring (subseq string 2))
                                (user-homedir-pathname)))
        (t (let ((p (ignore-errors (uiop:parse-native-namestring string))))
             (and p (uiop:absolute-pathname-p p) (pathname-name p) p)))))

(defun %parse-path-array (file key value &key directory)
  (unless (%json-array-p value)
    (%settings-fail file key "must be an array of paths"))
  (loop for item across value
        for i from 0
        collect (or (settings-path item :directory directory)
                    (%settings-fail file (format nil "~a[~d]" key i)
                                    "must be an absolute path or start with ~~/"))))

(defun %merge-paths (lists)
  "Path LISTS concatenated in order; a later duplicate (same native
namestring) is dropped."
  (let ((out '()))
    (dolist (paths lists (nreverse out))
      (dolist (p paths)
        (unless (member (uiop:native-namestring p) out
                        :key #'uiop:native-namestring :test #'string=)
          (push p out))))))

;;; The modelParams object: sampling parameters for every model call.
;;;
;;;   "modelParams": {"temperature": 1.0, "top_p": 0.95, "top_k": 20,
;;;                   "min_p": 0.0, "presence_penalty": 0.0,
;;;                   "repeat_penalty": 1.0,
;;;                   "chat_template_kwargs": {"enable_thinking": true}}
;;;
;;; Keys are wire names. temperature and top_p (numbers) become the
;;; LLM-SETTINGS slots; every other key goes into LLM-SETTINGS-EXTRA, which
;;; the provider backend copies into the request body as written (values of
;;; any JSON type; objects go as objects). Layers merge per key, the later
;;; layer wins; a null value marks the key unset. --model-param KEY=VALUE is
;;; the flag layer (VALUE read as JSON, else taken as a string). A bad value
;;; signals SETTINGS-ERROR with key path "modelParams" or "modelParams.KEY".

(defparameter +model-param-number-keys+ '("temperature" "top_p")
  "modelParams keys that must be numbers (they are LLM-SETTINGS slots).")

(defun %check-model-param (file key value)
  (when (and (member key +model-param-number-keys+ :test #'string=)
             (not (eq value :null))
             (not (realp value)))
    (%settings-fail file (format nil "modelParams.~a" key) "must be a number or null"))
  (cons key value))

(defun %parse-model-params (file value)
  (unless (hash-table-p value)
    (%settings-fail file "modelParams" "must be an object of model parameters"))
  (let ((out '()))
    (maphash (lambda (key v) (push (%check-model-param file key v) out)) value)
    (sort out #'string< :key #'car)))

(defun model-params-llm-settings (settings)
  "→ an LLM-PROTOCOL:LLM-SETTINGS for SETTINGS's modelParams, or NIL when no
key is set: temperature → :TEMPERATURE, top_p → :TOP-P, every other key into
:EXTRA as a plist of wire-name strings in key order."
  (let ((temperature nil) (top-p nil) (extra '()))
    (dolist (entry (and settings (settings-model-params settings)))
      (destructuring-bind (key . value) entry
        (unless (eq value :null)
          (cond ((string= key "temperature") (setf temperature value))
                ((string= key "top_p") (setf top-p value))
                (t (setf extra (list* value key extra)))))))
    (when (or temperature top-p extra)
      (llm:make-llm-settings :temperature temperature :top-p top-p
                             :extra (reverse extra)))))


(defparameter +permission-mode-keywords+
  '(:default :accept-edits :bypass-permissions :plan :preview)
  "Mode keywords in +PERMISSION-MODE-NAMES+ order.")

(defun permission-mode-name (mode)
  "\"acceptEdits\" for :ACCEPT-EDITS, and so on; NIL means :DEFAULT."
  (let ((pos (position (or mode :default) +permission-mode-keywords+)))
    (unless pos
      (error 'code-usage-error
             :message (format nil "unknown permission mode ~s" mode)))
    (nth pos +permission-mode-names+)))

(defun parse-permission-mode (string)
  "The mode keyword for one of +PERMISSION-MODE-NAMES+ (exact case), or NIL."
  (and (stringp string)
       (let ((pos (position string +permission-mode-names+ :test #'string=)))
         (and pos (nth pos +permission-mode-keywords+)))))

;;; Parsing one settings file.

(defun %settings-fail (file key control &rest args)
  (error 'settings-error :file file :key key
                         :message (apply #'format nil control args)))

(defun %json-present (object key)
  "→ (values value present-p) of KEY in the JSON OBJECT; JSON null counts as
absent."
  (multiple-value-bind (value present) (gethash key object)
    (if (or (not present) (eq value :null))
        (values nil nil)
        (values value t))))

(defun %json-array-p (value)
  (and (vectorp value) (not (stringp value))))

(defun %parse-rule-array (file permissions key effect)
  "Rules of PERMISSIONS[KEY] with EFFECT. A bad rule signals SETTINGS-ERROR
with key path permissions.KEY[i]."
  (multiple-value-bind (value present) (%json-present permissions key)
    (when present
      (unless (%json-array-p value)
        (%settings-fail file (format nil "permissions.~a" key)
                        "must be an array of rules"))
      (loop for item across value
            for i from 0
            collect (handler-case (parse-permission-rule item effect)
                      (permission-rule-error (e)
                        (%settings-fail file (format nil "permissions.~a[~d]" key i)
                                        "~a" e)))))))

(defun %parse-env (file value)
  (unless (hash-table-p value)
    (%settings-fail file "env" "must be an object of string or null values"))
  (loop for name being the hash-keys of value using (hash-value v)
        collect (cond ((eq v :null) (list name))
                      ((stringp v) (cons name v))
                      (t (%settings-fail file (format nil "env.~a" name)
                                         "must be a string or null")))))

;;; H5c-0: "planTemplate" ("default" | "spec") and "planSaveDirectory" (a
;;; relative path without "..").

(defparameter +plan-template-names+ '("default" "spec")
  "H5c-0: the planTemplate values (+PLAN-TEMPLATES+ as names).")

(defun %relative-plan-directory-p (value)
  (and (stringp value)
       (plusp (length value))
       (not (member (char value 0) '(#\/ #\\ #\~)))
       (not (and (> (length value) 1) (char= (char value 1) #\:)))
       (notany (lambda (part) (string= part ".."))
               (uiop:split-string value :separator '(#\/ #\\)))))

(defun %parse-plan-settings (file object)
  "→ the plan plist of OBJECT (planTemplate, planSaveDirectory), or NIL."
  (let ((plist '()))
    (multiple-value-bind (value present) (%json-present object "planTemplate")
      (when present
        (unless (and (stringp value) (member value +plan-template-names+ :test #'string=))
          (%settings-fail file "planTemplate" "must be one of ~{~a~^, ~}" +plan-template-names+))
        (setf (getf plist :template) (intern (string-upcase value) :keyword))))
    (multiple-value-bind (value present) (%json-present object "planSaveDirectory")
      (when present
        (unless (%relative-plan-directory-p value)
          (%settings-fail file "planSaveDirectory"
                          "must be a relative path inside the project (no \"..\")"))
        (setf (getf plist :save-directory) value)))
    plist))

(defun settings-plan-template (settings)
  "H5c-0: planTemplate as a keyword (:DEFAULT or :SPEC), or NIL (unset)."
  (and settings (getf (settings-plan settings) :template)))

(defun settings-plan-save-directory (settings)
  "H5c-0: planSaveDirectory, a relative path string, or NIL (unset)."
  (and settings (getf (settings-plan settings) :save-directory)))

(defun parse-settings (json-string &key file)
  "→ SETTINGS from the JSON text of a settings file. FILE (a pathname) is for
messages and SETTINGS-FILES. Bad JSON, a non-object or a value of the wrong
type signals SETTINGS-ERROR naming FILE and the key path. Unknown keys are
ignored. Rules are parsed with PARSE-PERMISSION-RULE."
  (let ((object (handler-case (json:decode json-string)
                  (error (e)
                    (%settings-fail file nil "not valid JSON (~a)" e)))))
    (unless (hash-table-p object)
      (%settings-fail file nil "settings must be a JSON object"))
    (flet ((scalar (key test what)
             (multiple-value-bind (value present) (%json-present object key)
               (when present
                 (unless (funcall test value)
                   (%settings-fail file key "must be ~a" what))
                 value))))
      (let* ((model (scalar "model" #'stringp "a string"))
             (max-turns (scalar "maxTurns" (lambda (v) (and (integerp v) (>= v 1)))
                                "an integer >= 1"))
             (mode (scalar "permissionMode" #'parse-permission-mode
                           (format nil "one of ~{~a~^, ~}" +permission-mode-names+)))
             (append-prompt (scalar "appendSystemPrompt" #'stringp "a string"))
             (permissions (scalar "permissions" #'hash-table-p
                                  "an object with allow, ask and deny arrays"))
             (env (multiple-value-bind (value present) (%json-present object "env")
                    (and present (%parse-env file value))))
             (checkpoints (multiple-value-bind (value present) (%json-present object "checkpoints")
                            (and present (%parse-checkpoints file value))))
             (lisp-image (%parse-session-object file object))
             (model-params (multiple-value-bind (value present)
                               (%json-present object "modelParams")
                             (and present (%parse-model-params file value))))
             ;; R4d-4b
             (sandbox (multiple-value-bind (value present) (%json-present object "sandbox")
                        (and present (%parse-sandbox file value))))
             ;; H3e-1
             (skill-dirs (multiple-value-bind (value present) (%json-present object "skillDirs")
                           (and present (%parse-path-array file "skillDirs" value :directory t))))
             (context-files (multiple-value-bind (value present)
                                (%json-present object "contextFiles")
                              (and present (%parse-path-array file "contextFiles" value))))
             ;; H3e-2a
             (mcp (%parse-mcp-settings file object))
             ;; H3f
             (resilience (and (%resilience-keys-present-p object)
                              (%parse-resilience file object)))
             ;; H5c-0
             (plan (%parse-plan-settings file object)))
        (make-settings
         :model model
         :max-turns max-turns
         :permission-mode (and mode (parse-permission-mode mode))
         :append-system-prompt append-prompt
         :allow (and permissions (%parse-rule-array file permissions "allow" :allow))
         :ask (and permissions (%parse-rule-array file permissions "ask" :ask))
         :deny (and permissions (%parse-rule-array file permissions "deny" :deny))
         :env env
         :checkpoints checkpoints
         :lisp-image lisp-image
         :model-params model-params
         :sandbox sandbox
         :skill-dirs skill-dirs
         :context-files context-files
         :mcp mcp
         :resilience resilience
         :plan plan
         :files (and file (list file)))))))

(defun read-settings-file (pathname)
  "→ SETTINGS from PATHNAME, or NIL when it does not exist. SETTINGS-ERROR
offers CONTINUE (→ NIL) and USE-VALUE (→ the value)."
  (let ((path (probe-file pathname)))
    (when (and path (pathname-name path))   ; a directory has no name
      (restart-case
          (parse-settings
           (handler-case (uiop:read-file-string path :external-format :utf-8)
             (error (e) (%settings-fail path nil "cannot read the file (~a)" e)))
           :file path)
        (continue ()
          :report "Skip this settings file."
          nil)
        (use-value (settings)
          :report "Use these settings instead."
          settings)))))

;;; Merging layers.

(defun %rule-key (rule)
  (list (agent:permission-rule-action rule)
        (agent:permission-rule-resource rule)
        (agent:permission-rule-effect rule)))

(defun %merge-rules (lists)
  "Rule LISTS concatenated in order; a later duplicate is dropped."
  (let ((seen '()) (out '()))
    (dolist (rules lists (nreverse out))
      (dolist (rule rules)
        (let ((key (%rule-key rule)))
          (unless (member key seen :test #'equal)
            (push key seen)
            (push rule out)))))))

(defun %merge-env (alists)
  "Per key: the first layer that names it fixes the position, the last one
gives the value (NIL = unset). Fresh conses; the layers are not modified."
  (let ((out '()))
    (dolist (alist alists (nreverse out))
      (dolist (entry alist)
        (let ((mine (assoc (car entry) out :test #'string=)))
          (if mine
              (setf (cdr mine) (cdr entry))
              (push (cons (car entry) (cdr entry)) out)))))))

(defun merge-settings (&rest layers)
  "→ one SETTINGS from LAYERS, lowest first; NIL layers are skipped."
  (let ((layers (remove nil layers)))
    (flet ((last-set (reader)
             (let ((value nil))
               (dolist (layer layers value)
                 (let ((v (funcall reader layer)))
                   (when v (setf value v)))))))
      (make-settings
       :model (last-set #'settings-model)
       :max-turns (last-set #'settings-max-turns)
       :permission-mode (last-set #'settings-permission-mode)
       :append-system-prompt (last-set #'settings-append-system-prompt)
       :allow (%merge-rules (mapcar #'settings-allow layers))
       :ask (%merge-rules (mapcar #'settings-ask layers))
       :deny (%merge-rules (mapcar #'settings-deny layers))
       :env (%merge-env (mapcar #'settings-env layers))
       :checkpoints (%merge-checkpoints (mapcar #'settings-checkpoints layers))
       :lisp-image (%merge-checkpoints (mapcar #'settings-lisp-image layers))
       :model-params (%merge-env (mapcar #'settings-model-params layers))
       :sandbox (%merge-checkpoints (mapcar #'settings-sandbox layers))
       :skill-dirs (%merge-paths (mapcar #'settings-skill-dirs layers))
       :context-files (%merge-paths (mapcar #'settings-context-files layers))
       :mcp (%merge-mcp (mapcar #'settings-mcp layers))
       ;; H3f
       :resilience (let ((plists (remove nil (mapcar #'settings-resilience layers))))
                     (and plists (%merge-resilience plists)))
       ;; H5c-0
       :plan (%merge-checkpoints (mapcar #'settings-plan layers))
       :files (loop for layer in layers append (settings-files layer))))))

;;; Where the files are.

(defun %absolute-directory (string)
  "STRING as an absolute directory pathname, or NIL when it is empty or
relative."
  (and (stringp string)
       (plusp (length string))
       (let ((p (ignore-errors (uiop:parse-native-namestring string :ensure-directory t))))
         (and p (uiop:absolute-pathname-p p) p))))

(defun user-config-directory (&key (getenv #'uiop:getenv))
  "→ directory pathname: $CL_STACK_CODE_CONFIG_DIR, else
$XDG_CONFIG_HOME/cl-stack-code/, else ~/.config/cl-stack-code/. Empty or
relative values are ignored."
  (or (%absolute-directory (funcall getenv "CL_STACK_CODE_CONFIG_DIR"))
      (let ((xdg (%absolute-directory (funcall getenv "XDG_CONFIG_HOME"))))
        (and xdg (merge-pathnames "cl-stack-code/" xdg)))
      (merge-pathnames ".config/cl-stack-code/" (user-homedir-pathname))))

(defun %directory (pathname)
  "PATHNAME as a directory pathname (its truename when it exists)."
  (let ((dir (uiop:ensure-directory-pathname pathname)))
    (or (probe-file dir) dir)))

(defun settings-file-paths (cwd &key user-config-dir)
  "→ (user project local) settings pathnames for working directory CWD.
Project and local live in .cl-stack-code/ under the project root, or under CWD
when there is no project root."
  (let* ((cwd (%directory cwd))
         (user (uiop:ensure-directory-pathname
                (or user-config-dir (user-config-directory))))
         (project (or (find-project-root cwd) cwd)))
    (list (merge-pathnames "settings.json" user)
          (merge-pathnames ".cl-stack-code/settings.json" project)
          (merge-pathnames ".cl-stack-code/settings.local.json" project))))

(defun load-settings (cwd &key user-config-dir cli)
  "→ the merge of the user, project and local files for CWD, then CLI (the
flag layer). SETTINGS-ERROR restarts are visible to a handler around it.
R4d-4b: the project and local files' \"sandbox\" objects are dropped (a
repository cannot widen its own sandbox); the user file's and CLI's are kept.
H3e-1: so are their skillDirs and contextFiles (dropped from project and local)."
  (destructuring-bind (user project local)
      (mapcar #'read-settings-file (settings-file-paths cwd :user-config-dir user-config-dir))
    (merge-settings (%mcp-layer user :user)
                    (%mcp-layer (%without-sandbox project) :project)
                    (%mcp-layer (%without-sandbox local) :local)
                    (%mcp-layer cli :flag))))

(defun %without-sandbox (layer)
  "LAYER (a SETTINGS or NIL) with its sandbox object, skillDirs and contextFiles
unset (H3e-1: the user-only keys). #97: also the session's program and
command (a repository cannot choose the program a session starts)."
  (flet ((session-program-p (layer)
           (let ((plist (settings-lisp-image layer)))
             (or (getf plist :program) (getf plist :command)))))
    (if (and layer (or (settings-sandbox layer) (settings-skill-dirs layer)
                       (settings-context-files layer) (session-program-p layer)))
        (let ((copy (merge-settings layer)))
          (setf (slot-value copy 'sandbox) nil
                (slot-value copy 'skill-dirs) nil
                (slot-value copy 'context-files) nil
                (slot-value copy 'lisp-image)
                (loop for (key value) on (settings-lisp-image copy) by #'cddr
                      unless (member key '(:program :command))
                        append (list key value)))
          copy)
        layer)))
