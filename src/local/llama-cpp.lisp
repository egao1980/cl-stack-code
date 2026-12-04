(in-package #:cl-stack-code)

;;; The llama-cpp provider (#80): llm-backend-llama-cpp, a GGUF in-process.
;;;
;;;   --model llama-cpp:/models/x.gguf     or  --model llama-cpp  with LLAMA_MODEL_PATH
;;;
;;; Load parameters come from the environment (settings "env" or the process):
;;;   LLAMA_CPP_N_CTX          context size (default 32768)
;;;   LLAMA_CPP_CHAT_TEMPLATE  auto (default: the GGUF's own) | gguf | chatml |
;;;                            llama3 | plain | none
;;; Per-call parameters are modelParams: temperature, max_tokens,
;;; chat_template_kwargs ({"enable_thinking": false}), chat_template.

(defparameter +llama-cpp-default-n-ctx+ 32768)

(defun %llama-cpp-chat-template (env)
  (let ((raw (%env-value env "LLAMA_CPP_CHAT_TEMPLATE")))
    (if (null raw)
        :auto
        (let ((key (find raw '(:auto :gguf :chatml :llama3 :plain :none)
                         :test #'string-equal)))
          (or key
              (error 'settings-error
                     :key "env.LLAMA_CPP_CHAT_TEMPLATE"
                     :message (format nil "LLAMA_CPP_CHAT_TEMPLATE: one of auto, gguf, chatml, ~
                                           llama3, plain, none, not ~s" raw)))))))

(defun llama-cpp-provider (model env)
  "The llama-cpp provider factory: MODEL (a GGUF path) or LLAMA_MODEL_PATH."
  (let* ((path (%local-model-path "llama-cpp" model env "LLAMA_MODEL_PATH"))
         (n-ctx (%env-integer env "LLAMA_CPP_N_CTX" +llama-cpp-default-n-ctx+))
         (template (%llama-cpp-chat-template env)))
    (%shared-local-backend
     (list "llama-cpp" path n-ctx template)
     (lambda ()
       (llm-backend-llama-cpp:make-llama-cpp-backend
        :model-path path :n-ctx n-ctx :chat-template template)))))

(register-provider "llama-cpp" #'llama-cpp-provider)
