(in-package #:cl-stack-code/tests)

;;; Model designators, provider factories and the built-in providers. No
;;; request is sent: the tests only build backends.

(deftest providers-default-list
  (ok (equal '("anthropic" "openai" "llama-cpp" "vllm-cpp") (mapcar #'car (default-providers))))
  (ok (every #'functionp (mapcar #'cdr (default-providers))))
  (ok (equal "anthropic" +default-model+)))

(deftest providers-anthropic-from-env
  (multiple-value-bind (backend provider model)
      (resolve-model "anthropic:claude-x"
                     :env (env-lookup "ANTHROPIC_API_KEY" "k-1"
                                      "ANTHROPIC_BASE_URL" "http://127.0.0.1:9/v1"
                                      "ANTHROPIC_MODEL" "from-env"))
    (ok (typep backend 'llm-protocol-anthropic:anthropic-backend))
    (ok (equal "anthropic" provider))
    (ok (equal "claude-x" model))
    (ok (equal "claude-x" (llm:backend-model backend)) "the designator's model wins")
    (ok (equal "k-1" (llm-protocol-anthropic:anthropic-api-key backend)))
    (ok (equal "http://127.0.0.1:9/v1" (llm-protocol-anthropic:anthropic-base-url backend))))
  (testing "provider only → *_MODEL from env"
    (multiple-value-bind (backend provider model)
        (resolve-model "anthropic" :env (env-lookup "ANTHROPIC_MODEL" "from-env"
                                                    "ANTHROPIC_AUTH_TOKEN" "tok"))
      (ok (equal "anthropic" provider))
      (ok (null model))
      (ok (equal "from-env" (llm:backend-model backend)))
      (ok (equal "tok" (llm-protocol-anthropic:anthropic-api-key backend))))))

(deftest providers-openai-from-env
  (let ((backend (resolve-model "openai:gpt-x"
                                :env (env-lookup "OPENAI_API_KEY" "k-2"
                                                 "OPENAI_BASE_URL" "http://127.0.0.1:9/v1"))))
    (ok (typep backend 'llm-protocol-openai:openai-compat-backend))
    (ok (equal "gpt-x" (llm:backend-model backend)))
    (ok (equal "k-2" (llm-protocol-openai:openai-api-key backend)))
    (ok (equal "http://127.0.0.1:9/v1" (llm-protocol-openai:openai-base-url backend)))))

(deftest providers-custom-factory
  (let* ((b (make-scripted-backend '()))
         (env (env-lookup "X" "y")))
    (multiple-value-bind (backend provider model)
        (resolve-model "mock:big" :providers (list (cons "mock" (scripted-provider b))) :env env)
      (ok (eq b backend))
      (ok (equal "mock" provider))
      (ok (equal "big" model))
      (ok (equal "big" (scripted-model b)))
      (ok (equal "y" (funcall (scripted-env b) "X")) "the factory gets the env lookup"))
    (resolve-model "mock" :providers (list (cons "mock" (scripted-provider b))))
    (ok (null (scripted-model b)) "no model → NIL")))

(deftest providers-custom-overrides-built-in
  (let ((b (make-scripted-backend '())))
    (ok (eq b (resolve-model "anthropic:x" :providers (list (cons "anthropic" (scripted-provider b))))))))

(deftest providers-unknown
  (let ((c (failure (resolve-model "nope:x"))))
    (ok (typep c 'model-not-found))
    (ok (and (typep c 'model-not-found) (equal "nope:x" (model-not-found-designator c))))
    (ok (has "nope" (princ-to-string c)))
    (ok (and (typep c 'model-not-found) (= 2 (condition-exit-code c)))))
  (testing "USE-VALUE supplies a backend"
    (let ((b (make-scripted-backend '())))
      (ok (eq b (handler-bind ((model-not-found
                                 (lambda (c)
                                   (declare (ignore c))
                                   (invoke-restart (find-restart 'use-value) b))))
                  (resolve-model "nope:x")))))))

(deftest condition-exit-codes
  (ok (= 2 (condition-exit-code (make-condition 'code-usage-error :message "x"))))
  (ok (= 2 (condition-exit-code (make-condition 'permission-rule-error :text "x("))))
  (ok (= 2 (condition-exit-code (make-condition 'settings-error :message "x"))))
  (ok (= 2 (condition-exit-code (make-condition 'model-not-found :designator "x"))))
  (ok (= 1 (condition-exit-code (make-condition 'run-failed :message "x"))))
  (ok (= 1 (condition-exit-code (make-condition 'simple-error :format-control "x")))))

;;; #80: the in-process providers load their optional system on first use.

(deftest providers-on-demand-registered
  (let* ((b (make-scripted-backend '()))
         (*registered-providers* (list (cons "llama-cpp" (scripted-provider b)))))
    (multiple-value-bind (backend provider model)
        (resolve-model "llama-cpp:/m/x.gguf" :env (env-lookup "A" "b"))
      (ok (eq b backend) "a registered provider answers without loading anything")
      (ok (equal "llama-cpp" provider))
      (ok (equal "/m/x.gguf" model))
      (ok (equal "/m/x.gguf" (scripted-model b)))
      (ok (equal "b" (funcall (scripted-env b) "A"))))
    (resolve-model "llama-cpp")
    (ok (null (scripted-model b)) "bare provider → NIL model")))

(deftest providers-on-demand-loads-the-system
  (let* ((b (make-scripted-backend '()))
         (*registered-providers* '())
         (*provider-systems* (list (cons "stub" "cl-stack-code/tests/stub-provider")))
         (loaded '()))
    ;; a stand-in loader: loading the system registers the provider
    (flet ((fake-load (system)
             (push system loaded)
             (register-provider "stub" (scripted-provider b))))
      (let ((*provider-system-loader* #'fake-load))
        (ok (eq b (resolve-model "stub:m")))
        (ok (equal '("cl-stack-code/tests/stub-provider") loaded))
        (resolve-model "stub:n")
        (ok (= 1 (length loaded)) "loaded once")))))

(deftest providers-on-demand-missing-system
  (let ((*registered-providers* '())
        (*provider-systems* (list (cons "nosuch" "cl-stack-code/no-such-provider-system"))))
    (let ((c (failure (resolve-model "nosuch:x"))))
      (ok (typep c 'code-usage-error))
      (ok (has "cl-stack-code/no-such-provider-system" (princ-to-string c)))
      (ok (and (typep c 'code-error) (= 2 (condition-exit-code c)))))))

(deftest local-model-path
  (uiop:with-temporary-file (:pathname tmp :type "gguf")
    (let ((path (uiop:native-namestring tmp)))
      (ok (equal path (cl-stack-code::%local-model-path "llama-cpp" path (env-lookup) "M")))
      (ok (equal path (cl-stack-code::%local-model-path "llama-cpp" nil (env-lookup "M" path) "M"))
          "the variable when the designator has no model")))
  (let ((c (failure (cl-stack-code::%local-model-path "llama-cpp" nil (env-lookup) "M"))))
    (ok (typep c 'model-not-found))
    (ok (has "llama-cpp:<path>" (princ-to-string c))))
  (let ((c (failure (cl-stack-code::%local-model-path "llama-cpp" "/no/such/model.gguf" (env-lookup) "M"))))
    (ok (typep c 'model-not-found))
    (ok (has "/no/such/model.gguf" (princ-to-string c))))
  (let ((home (uiop:native-namestring (user-homedir-pathname))))
    (ok (equal (string-right-trim "/" home)
               (string-right-trim "/" (cl-stack-code::%local-model-path "x" "~/" (env-lookup) "M")))
        "~/ is the home directory")))

(deftest local-env-integer
  (ok (= 7 (cl-stack-code::%env-integer (env-lookup) "N" 7)))
  (ok (= 4096 (cl-stack-code::%env-integer (env-lookup "N" "4096") "N" 7)))
  (let ((c (failure (cl-stack-code::%env-integer (env-lookup "N" "lots") "N" 7))))
    (ok (typep c 'settings-error))
    (ok (and (typep c 'settings-error) (equal "env.N" (settings-error-key c))))))
