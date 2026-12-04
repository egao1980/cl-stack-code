(in-package #:cl-stack-code)

;;; The vllm-cpp provider (#80): llm-backend-vllm-cpp, a model in-process over
;;; vllm.cpp (a safetensors directory or a GGUF).
;;;
;;;   --model vllm-cpp:/models/Qwen3-4B     or  --model vllm-cpp  with VLLM_MODEL_PATH
;;;
;;; Load parameters come from the environment (settings "env" or the process):
;;;   VLLM_DEVICE            auto | cpu | cuda (default: vllm-cpp:default-device)
;;;   VLLM_MAX_MODEL_LEN     context length (default: what the KV pool holds)
;;;   VLLM_NUM_BLOCKS        KV pool blocks (exact; one is the null block)
;;;   VLLM_KV_CACHE_MEMORY   KV pool size in bytes, or with K / M / G (e.g. 2G)
;;;   VLLM_TOOL_PARSER       e.g. qwen3_coder, hermes (default: detected)
;;;   VLLM_REASONING_PARSER  e.g. deepseek_r1, qwen3 (default: detected)
;;;   VLLM_PREFIX_CACHING    on (default) | off | default
;;; Without VLLM_NUM_BLOCKS or VLLM_KV_CACHE_MEMORY the pool is 256 blocks
;;; (8192 tokens for Qwen3, about 4000 for Qwen3.5): set one for a coding agent.
;;; Per-call parameters are modelParams (temperature, top_p, top_k, max_tokens,
;;; chat_template_kwargs, ...), sent in the request as written.

(defun %vllm-device (env)
  (let ((raw (%env-value env "VLLM_DEVICE")))
    (if (null raw)
        (vllm-cpp:default-device)
        (or (find raw '(:auto :cpu :cuda) :test #'string-equal)
            (error 'settings-error
                   :key "env.VLLM_DEVICE"
                   :message (format nil "VLLM_DEVICE: auto, cpu or cuda, not ~s" raw))))))

(defun %env-bytes (env name)
  "ENV's NAME as bytes: digits, optionally followed by K, M or G (1024s)."
  (let ((raw (%env-value env name)))
    (when raw
      (let* ((s (string-trim " " raw))
             (unit (and (plusp (length s)) (char-upcase (char s (1- (length s))))))
             (scale (case unit (#\K 1024) (#\M (expt 1024 2)) (#\G (expt 1024 3)) (t 1)))
             (digits (if (= scale 1) s (subseq s 0 (1- (length s)))))
             (n (ignore-errors (parse-integer digits))))
        (unless (and n (plusp n))
          (error 'settings-error
                 :key (format nil "env.~a" name)
                 :message (format nil "~a: a byte count such as 2147483648 or 2G, not ~s"
                                  name raw)))
        (* n scale)))))

(defun %vllm-prefix-caching (env)
  (let ((raw (%env-value env "VLLM_PREFIX_CACHING")))
    (cond ((null raw) :on)
          ((find raw '(:on :off :default) :test #'string-equal))
          (t (error 'settings-error
                    :key "env.VLLM_PREFIX_CACHING"
                    :message (format nil "VLLM_PREFIX_CACHING: on, off or default, not ~s"
                                     raw))))))

(defun vllm-cpp-provider (model env)
  "The vllm-cpp provider factory: MODEL (a directory or GGUF) or VLLM_MODEL_PATH."
  (let* ((path (%local-model-path "vllm-cpp" model env "VLLM_MODEL_PATH"))
         (options (list :device (%vllm-device env)
                        :max-model-len (%env-integer env "VLLM_MAX_MODEL_LEN" nil)
                        :num-blocks (%env-integer env "VLLM_NUM_BLOCKS" nil)
                        :kv-cache-memory-bytes (%env-bytes env "VLLM_KV_CACHE_MEMORY")
                        :tool-parser (%env-value env "VLLM_TOOL_PARSER")
                        :reasoning-parser (%env-value env "VLLM_REASONING_PARSER")
                        :enable-prefix-caching (%vllm-prefix-caching env))))
    (%shared-local-backend
     (list* "vllm-cpp" path options)
     (lambda ()
       (apply #'llm-backend-vllm-cpp:make-vllm-cpp-backend :model-path path options)))))

(register-provider "vllm-cpp" #'vllm-cpp-provider)
