(defpackage #:cl-stack-code/llama-cpp/tests
  ;; Its own package: rove runs the tests of the package named after the
  ;; system.
  (:use #:cl #:rove #:cl-stack-code)
  (:shadowing-import-from #:cl-stack-code #:plan)
  (:import-from #:cl-stack-code/tests #:with-project #:env-lookup #:code
                #:failure #:has)
  (:local-nicknames (#:llm #:llm-protocol)
                    (#:json #:json-protocol)))

(in-package #:cl-stack-code/llama-cpp/tests)

;;; #80: the llama-cpp provider (cl-stack-code/llama-cpp). Building a backend
;;; loads no model (the engine loads on the first call), so these run
;;; wherever the llama-cpp overlay loads. The model-backed test needs
;;; CL_STACK_CODE_LLAMA_TEST_MODEL (a chat GGUF with a template, e.g.
;;; SmolLM2-135M-Instruct-Q4_0.gguf) and skips without it.

(defmacro with-fresh-local-backends (&body body)
  `(let ((cl-stack-code::*local-backends* (make-hash-table :test 'equal)))
     ,@body))

(deftest llama-cpp-provider-registered
  (ok (assoc "llama-cpp" *registered-providers* :test #'string=)
      "loading cl-stack-code/llama-cpp registers the provider"))

(deftest llama-cpp-provider-from-designator
  (with-fresh-local-backends
    (uiop:with-temporary-file (:pathname tmp :type "gguf")
      (let ((path (uiop:native-namestring tmp)))
        (multiple-value-bind (backend provider model)
            (resolve-model (format nil "llama-cpp:~a" path) :env (env-lookup))
          (ok (typep backend 'llm-backend-llama-cpp:llama-cpp-backend))
          (ok (equal "llama-cpp" provider))
          (ok (equal path model))
          (ok (equal path (llm-backend-llama-cpp:llama-cpp-model-path backend)))
          (ok (= 32768 (llm-backend-llama-cpp::llama-cpp-n-ctx backend)) "default context")
          (ok (eq :auto (llm-backend-llama-cpp:llama-cpp-chat-template backend)))
          (ok (null (llm-backend-llama-cpp:llama-cpp-engine backend)) "no model loaded yet"))))))

(deftest llama-cpp-provider-from-env
  (with-fresh-local-backends
    (uiop:with-temporary-file (:pathname tmp :type "gguf")
      (let* ((path (uiop:native-namestring tmp))
             (env (env-lookup "LLAMA_MODEL_PATH" path
                              "LLAMA_CPP_N_CTX" "8192"
                              "LLAMA_CPP_CHAT_TEMPLATE" "chatml"))
             (backend (resolve-model "llama-cpp" :env env)))
        (ok (equal path (llm-backend-llama-cpp:llama-cpp-model-path backend)))
        (ok (= 8192 (llm-backend-llama-cpp::llama-cpp-n-ctx backend)))
        (ok (eq :chatml (llm-backend-llama-cpp:llama-cpp-chat-template backend)))
        (ok (eq backend (resolve-model "llama-cpp" :env env))
            "one backend per model and parameters in a process")
        (ok (not (eq backend (resolve-model "llama-cpp"
                                            :env (env-lookup "LLAMA_MODEL_PATH" path)))))))))

(deftest llama-cpp-provider-errors
  (with-fresh-local-backends
    (ok (typep (failure (resolve-model "llama-cpp" :env (env-lookup))) 'model-not-found))
    (ok (typep (failure (resolve-model "llama-cpp:/no/such.gguf" :env (env-lookup)))
               'model-not-found))
    (uiop:with-temporary-file (:pathname tmp :type "gguf")
      (let ((d (format nil "llama-cpp:~a" (uiop:native-namestring tmp))))
        (ok (typep (failure (resolve-model d :env (env-lookup "LLAMA_CPP_N_CTX" "0")))
                   'settings-error))
        (ok (typep (failure (resolve-model d :env (env-lookup "LLAMA_CPP_CHAT_TEMPLATE" "jinja2")))
                   'settings-error))))))

(deftest llama-cpp-provider-live
  (let ((model (uiop:getenv "CL_STACK_CODE_LLAMA_TEST_MODEL")))
    (if (not (and model (plusp (length model))))
        (skip "CL_STACK_CODE_LLAMA_TEST_MODEL is not set")
        (with-fresh-local-backends
          (let ((backend (resolve-model (format nil "llama-cpp:~a" model)
                                        :env (env-lookup "LLAMA_CPP_N_CTX" "2048"))))
            (unwind-protect
                 (let ((r (llm:generate backend (list (llm:user-turn "Say hello."))
                                        :settings (llm:make-llm-settings
                                                   :max-tokens 16
                                                   :extra (list "max_tokens" 16))
                                        :tools (list (llm:make-llm-tool
                                                      :name "greet"
                                                      :description "Greet someone."
                                                      :parameters (json:decode "{\"type\":\"object\",\"properties\":{\"who\":{\"type\":\"string\"}},\"required\":[\"who\"]}"))))))
                   (ok (member (llm:llm-response-finish-reason r) '(:stop :tool-use :length)))
                   (ok (llm:llm-response-parts r) "a reply"))
              (llm-backend-llama-cpp:close-llama-cpp-backend backend)))))))
