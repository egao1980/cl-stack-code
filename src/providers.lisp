(in-package #:cl-stack-code)

;;; Model designators → backends. A provider is a factory
;;; (lambda (model env) …) → LLM-BACKEND; MODEL is the ref's model or NIL, ENV
;;; the effective environment lookup (name → string or NIL).

(defparameter +default-model+ "anthropic"
  "Model designator when no layer sets one: the provider's default model.")

(defun %env-value (env name)
  "NAME through ENV, or NIL when unset or empty."
  (let ((value (funcall env name)))
    (and (stringp value) (plusp (length value)) value)))

(defun %anthropic-provider (model env)
  (llm-protocol-anthropic:make-anthropic-backend
   :api-key (or (%env-value env "ANTHROPIC_API_KEY")
                (%env-value env "ANTHROPIC_AUTH_TOKEN"))
   :base-url (or (%env-value env "ANTHROPIC_BASE_URL")
                 llm-protocol-anthropic:+default-anthropic-base-url+)
   :default-model (or model (%env-value env "ANTHROPIC_MODEL"))))

(defun %openai-provider (model env)
  (llm-protocol-openai:make-openai-compat-backend
   :api-key (or (%env-value env "OPENAI_API_KEY")
                (%env-value env "LM_API_TOKEN"))
   :base-url (or (%env-value env "OPENAI_BASE_URL")
                 llm-protocol-openai:+default-openai-base-url+)
   :default-model (or model (%env-value env "OPENAI_MODEL"))))

;;; In-process providers (#80). llama-cpp and vllm-cpp run the model inside
;;; this process over native libraries (llm-backend-llama-cpp,
;;; llm-backend-vllm-cpp). The core never depends on them: each lives in an
;;; optional system (cl-stack-code/llama-cpp, cl-stack-code/vllm-cpp) that
;;; loads its native overlay when ASDF loads it, and calls REGISTER-PROVIDER.
;;; The core's entry for the name loads that system on first use (like
;;; --acp's cl-stack-code/acp), so the binary and installs without the
;;; overlays never touch a native library.

(defvar *provider-systems*
  '(("llama-cpp" . "cl-stack-code/llama-cpp")
    ("vllm-cpp" . "cl-stack-code/vllm-cpp"))
  "Provider name → the ASDF system that registers it when loaded.")

(defvar *registered-providers* '()
  "Providers registered by optional systems: an alist name → factory.")

(defun register-provider (name factory)
  "Register FACTORY ((lambda (model env)) → LLM-BACKEND) as provider NAME, the
way an optional provider system makes itself known. Replaces an earlier one."
  (setf *registered-providers*
        (acons name factory
               (remove name *registered-providers* :key #'car :test #'string-equal)))
  name)

(defun %provider-missing-dependency (system asdf condition)
  (make-condition
   'code-usage-error
   :message (format nil "the model needs the ~a system, and ~a, which it depends on, ~
                         is not installed: ~a. Install it (cl-repo: ~
                         (cl-repo:ensure-system-dependencies \"cl-stack-code\" :with ~
                         '(\"~a\") :also-tests nil))"
                    system (uiop:symbol-call asdf "MISSING-REQUIRES" condition)
                    condition system)))

(defun load-provider-system (system)
  "Load SYSTEM with ASDF when ASDF can find it (else do nothing). A dependency
that is not installed signals CODE-USAGE-ERROR naming it and how to install it."
  (let ((asdf (find-package "ASDF")))
    (when (and asdf (uiop:symbol-call asdf "FIND-SYSTEM" system nil))
      (let ((*standard-output* *error-output*)
            (missing (find-symbol "MISSING-COMPONENT" asdf)))
        (handler-bind ((error (lambda (c)
                                (when (and missing (typep c missing))
                                  (error (%provider-missing-dependency system asdf c))))))
          (uiop:symbol-call asdf "LOAD-SYSTEM" system))))))

(defvar *provider-system-loader* 'load-provider-system
  "(lambda (system)) that loads an optional provider system.")

(defun %ensure-provider (name)
  "NAME's registered factory, loading its system first when it is not."
  (flet ((registered () (cdr (assoc name *registered-providers* :test #'string-equal))))
    (let ((system (cdr (assoc name *provider-systems* :test #'string-equal))))
      (or (registered)
          (progn (when system (funcall *provider-system-loader* system))
                 (registered))
          (error 'code-usage-error
                 :message (format nil "provider ~a needs the ~a system: install it (cl-repo: ~
                                       (cl-repo:ensure-system-dependencies \"cl-stack-code\" ~
                                       :with '(\"~:*~a\") :also-tests nil)), or load it before ~
                                       the run"
                                  name system))))))

(defun %on-demand-provider (name)
  (lambda (model env) (funcall (%ensure-provider name) model env)))

(defun default-providers ()
  "→ alist ((\"anthropic\" . factory) (\"openai\" . factory) (\"llama-cpp\" .
factory) (\"vllm-cpp\" . factory)). anthropic reads ANTHROPIC_API_KEY /
ANTHROPIC_AUTH_TOKEN, ANTHROPIC_BASE_URL and ANTHROPIC_MODEL through ENV;
openai reads OPENAI_API_KEY / LM_API_TOKEN, OPENAI_BASE_URL and OPENAI_MODEL.
A designator's model wins over the *_MODEL variable. llama-cpp and vllm-cpp
load their optional system (*PROVIDER-SYSTEMS*) on first use."
  (list* (cons "anthropic" #'%anthropic-provider)
         (cons "openai" #'%openai-provider)
         (mapcar (lambda (entry) (cons (car entry) (%on-demand-provider (car entry))))
                 *provider-systems*)))

(defun resolve-model (designator &key providers (env (constantly nil)))
  "→ (values backend provider-name model) for DESIGNATOR (\"provider:model\" or
\"provider\"). PROVIDERS (an alist name → factory) is searched before
DEFAULT-PROVIDERS. No provider signals MODEL-NOT-FOUND with a USE-VALUE
restart (a backend, returned as the first value)."
  (multiple-value-bind (name model)
      (handler-case (llm:parse-provider-ref designator)
        (error () (values nil nil)))
    (let* ((known (append providers (default-providers)))
           (entry (and name (assoc name known :test #'string-equal))))
      (if entry
          (values (funcall (cdr entry) model env) name model)
          (restart-case
              (error 'model-not-found
                     :designator designator
                     :message (format nil "unknown provider ~s in model ~s (known: ~{~a~^, ~})"
                                      (or name "") designator
                                      (remove-duplicates (mapcar #'car known)
                                                         :test #'string-equal
                                                         :from-end t)))
            (use-value (backend)
              :report "Use this LLM backend instead."
              (values backend name model)))))))
