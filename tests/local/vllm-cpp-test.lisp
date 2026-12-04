(defpackage #:cl-stack-code/vllm-cpp/tests
  ;; Its own package: rove runs the tests of the package named after the
  ;; system.
  (:use #:cl #:rove #:cl-stack-code)
  (:shadowing-import-from #:cl-stack-code #:plan)
  (:import-from #:cl-stack-code/tests #:with-project #:env-lookup #:code
                #:failure #:has)
  (:local-nicknames (#:llm #:llm-protocol)
                    (#:json #:json-protocol)))

(in-package #:cl-stack-code/vllm-cpp/tests)

;;; #80: the vllm-cpp provider (cl-stack-code/vllm-cpp). Building a backend
;;; loads no model. The headless run below goes through the real
;;; llm-backend-vllm-cpp backend with a stand-in for vllm.cpp's chat stream,
;;; which answers with two tool calls in one reply. The model-backed test
;;; needs VLLM_CPP_LIVE=1 and VLLM_MODEL_PATH.

(defmacro with-fresh-vllm-backends (&body body)
  `(let ((cl-stack-code::*local-backends* (make-hash-table :test 'equal)))
     ,@body))

(deftest vllm-cpp-provider-registered
  (ok (assoc "vllm-cpp" *registered-providers* :test #'string=)))

(deftest vllm-cpp-provider-from-designator
  (with-fresh-vllm-backends
    (uiop:with-temporary-file (:pathname tmp :type "gguf")
      (let ((path (uiop:native-namestring tmp)))
        (multiple-value-bind (backend provider model)
            (resolve-model (format nil "vllm-cpp:~a" path) :env (env-lookup))
          (ok (typep backend 'llm-backend-vllm-cpp:vllm-cpp-backend))
          (ok (equal "vllm-cpp" provider))
          (ok (equal path model))
          (ok (equal path (llm-backend-vllm-cpp:vllm-cpp-model-path backend)))
          (ok (eq (vllm-cpp:default-device) (llm-backend-vllm-cpp:vllm-cpp-device backend)))
          (ok (equal '(:enable-prefix-caching :on)
                     (llm-backend-vllm-cpp:vllm-cpp-load-options backend)))
          (ok (null (llm-backend-vllm-cpp:vllm-cpp-engine backend)) "no model loaded yet"))))))

(deftest vllm-cpp-provider-from-env
  (with-fresh-vllm-backends
    (uiop:with-temporary-file (:pathname tmp :type "gguf")
      (let* ((path (uiop:native-namestring tmp))
             (env (env-lookup "VLLM_MODEL_PATH" path
                              "VLLM_DEVICE" "cpu"
                              "VLLM_MAX_MODEL_LEN" "16384"
                              "VLLM_KV_CACHE_MEMORY" "2G"
                              "VLLM_TOOL_PARSER" "qwen3_coder"
                              "VLLM_PREFIX_CACHING" "off"))
             (backend (resolve-model "vllm-cpp" :env env)))
        (ok (equal path (llm-backend-vllm-cpp:vllm-cpp-model-path backend)))
        (ok (eq :cpu (llm-backend-vllm-cpp:vllm-cpp-device backend)))
        (let ((o (llm-backend-vllm-cpp:vllm-cpp-load-options backend)))
          (ok (= 16384 (getf o :max-model-len)))
          (ok (= (* 2 1024 1024 1024) (getf o :kv-cache-memory-bytes)))
          (ok (equal "qwen3_coder" (getf o :tool-parser)))
          (ok (eq :off (getf o :enable-prefix-caching))))
        (ok (eq backend (resolve-model "vllm-cpp" :env env)) "shared in the process")))))

(deftest vllm-cpp-provider-errors
  (with-fresh-vllm-backends
    (ok (typep (failure (resolve-model "vllm-cpp" :env (env-lookup))) 'model-not-found))
    (uiop:with-temporary-file (:pathname tmp :type "gguf")
      (let ((d (format nil "vllm-cpp:~a" (uiop:native-namestring tmp))))
        (ok (typep (failure (resolve-model d :env (env-lookup "VLLM_DEVICE" "tpu"))) 'settings-error))
        (ok (typep (failure (resolve-model d :env (env-lookup "VLLM_KV_CACHE_MEMORY" "lots")))
                   'settings-error))
        (ok (typep (failure (resolve-model d :env (env-lookup "VLLM_PREFIX_CACHING" "maybe")))
                   'settings-error))))))

;;; Two tool calls in one reply, through the backend, in a headless run.

(defun %vllm-chunk (on-delta h)
  (funcall on-delta (json:encode h) nil))

(defun %vllm-obj (&rest kv)
  (let ((h (make-hash-table :test 'equal)))
    (loop for (k v) on kv by #'cddr do (setf (gethash k h) v))
    h))

(defun %two-calls-then-answer (requests)
  "A stand-in for vllm-cpp:chat-stream: the first request gets two read
calls in one reply, the next one an answer that quotes both tool results.
Each request body is pushed on the car of REQUESTS."
  (lambda (engine request-json on-delta)
    (declare (ignore engine))
    (let* ((body (json:decode request-json))
           (tool-msgs (remove-if-not (lambda (m) (equal "tool" (gethash "role" m)))
                                     (coerce (gethash "messages" body) 'list))))
      (push body (car requests))
      (if (null tool-msgs)
          (progn
            (%vllm-chunk on-delta
                         (%vllm-obj "choices"
                                    (vector (%vllm-obj "delta"
                                                       (%vllm-obj "tool_calls"
                                                                  (vector (%vllm-obj "index" 0 "id" "call_a"
                                                                                     "function" (%vllm-obj "name" "read" "arguments" "{\"file_path\":\"a.txt\"}"))
                                                                          (%vllm-obj "index" 1 "id" "call_b"
                                                                                     "function" (%vllm-obj "name" "read" "arguments" "{\"file_path\":\"b.txt\"}"))))))))
            (%vllm-chunk on-delta
                         (%vllm-obj "choices" (vector (%vllm-obj "finish_reason" "tool_calls" "delta" (%vllm-obj))))))
          (%vllm-chunk on-delta
                       (%vllm-obj "choices"
                                  (vector (%vllm-obj "finish_reason" "stop"
                                                     "delta" (%vllm-obj "content"
                                                                        (format nil "saw ~a tool results: ~{~a~^ | ~}"
                                                                                (length tool-msgs)
                                                                                (mapcar (lambda (m) (gethash "content" m))
                                                                                        tool-msgs))))))))
      (funcall on-delta "" t))))

(deftest vllm-cpp-two-tool-calls-in-a-headless-run
  (with-project (project config) '(("a.txt" . "alpha-content") ("b.txt" . "beta-content"))
    (let* ((requests (list nil))
           (backend (llm-backend-vllm-cpp:make-vllm-cpp-backend :model-path "/m" :engine :fake))
           (saved llm-backend-vllm-cpp:*chat-stream-fn*))
      ;; global, not bound: the run may call the backend from another thread
      (setf llm-backend-vllm-cpp:*chat-stream-fn* (%two-calls-then-answer requests))
      (unwind-protect
           (multiple-value-bind (exit out err)
               (code project config '("-p" "read a.txt and b.txt" "--permission-mode" "acceptEdits")
                     :model "vllm-cpp:/m"
                     :providers (list (cons "vllm-cpp" (lambda (model env)
                                                         (declare (ignore model env))
                                                         backend))))
             (ok (eql 0 exit) err)
             (ok (= 2 (length (car requests))) "two model calls")
             (ok (has "saw 2 tool results" out) out)
             (ok (has "alpha-content" out) out)
             (ok (has "beta-content" out) out)
             (let* ((second (first (car requests)))
                    (msgs (coerce (gethash "messages" second) 'list))
                    (assistant (find "assistant" msgs :key (lambda (m) (gethash "role" m))
                                                      :test #'equal)))
               (ok (= 2 (length (gethash "tool_calls" assistant)))
                   "the assistant turn carries both calls")
               (ok (equal '("call_a" "call_b")
                          (mapcar (lambda (m) (gethash "tool_call_id" m))
                                  (remove-if-not (lambda (m) (equal "tool" (gethash "role" m))) msgs)))
                   "one tool message per call, in order")))
        (setf llm-backend-vllm-cpp:*chat-stream-fn* saved)))))

(deftest vllm-cpp-provider-live
  (let ((live (uiop:getenv "VLLM_CPP_LIVE"))
        (path (uiop:getenv "VLLM_MODEL_PATH")))
    (cond
      ((not (and live (plusp (length live)) path (plusp (length path))))
       (skip "set VLLM_CPP_LIVE=1 and VLLM_MODEL_PATH"))
      ((not (vllm-cpp:vllm-available-p)) (skip "libvllm not present"))
      (t
       (with-fresh-vllm-backends
         (let ((backend (resolve-model "vllm-cpp" :env (env-lookup "VLLM_MODEL_PATH" path
                                                                   "VLLM_MAX_MODEL_LEN" "4000"))))
           (unwind-protect
                (let* ((no-think (let ((h (make-hash-table :test 'equal)))
                                   ;; NIL is written as JSON false.
                                   (setf (gethash "enable_thinking" h) nil)
                                   h))
                       (r (llm:generate backend (list (llm:user-turn "Reply with pong."))
                                        ;; Thinking off: a reasoning model would
                                        ;; spend the 64 tokens thinking.
                                        :settings (llm:make-llm-settings
                                                   :temperature 0 :max-tokens 64
                                                   :extra (list "chat_template_kwargs" no-think)))))
                  (ok (plusp (length (or (llm:llm-response-text r) "")))))
             (llm-backend-vllm-cpp:close-vllm-cpp-backend backend))))))))
