(in-package #:cl-stack-code/tests)

;;; #92: native stderr (llama.cpp / ggml Metal logs, children that inherit
;;; fd 2) goes to a log while the TUI owns the terminal. No model is loaded:
;;; a native write(2, …) and a child process stand in for ggml.

(defun %native-stderr-write (text)
  (let ((octets (map '(vector (unsigned-byte 8)) #'char-code text)))
    (cffi:with-foreign-object (buf :uint8 (length octets))
      (dotimes (i (length octets))
        (setf (cffi:mem-aref buf :uint8 i) (aref octets i)))
      (cffi:foreign-funcall "write" :int 2 :pointer buf :size (length octets) :long))))

(defun %call-with-log-dir (fn)
  (let ((dir (uiop:ensure-directory-pathname
              (merge-pathnames (format nil "cl-stack-code-native-~36R/" (random (expt 36 8)))
                               (uiop:temporary-directory)))))
    (unwind-protect (funcall fn (merge-pathnames "logs/native-stderr.log" dir))
      (uiop:delete-directory-tree dir :validate t :if-does-not-exist :ignore))))

(defun %log-text (path)
  (if (probe-file path) (uiop:read-file-string path) ""))

(deftest native-stderr-goes-to-the-log
  #-(and sbcl unix) (skip "fd 2 is redirected on SBCL / Unix only")
  #+(and sbcl unix)
  (%call-with-log-dir
   (lambda (log)
     (multiple-value-bind (value written)
         (cl-stack-code::call-with-native-stderr
          log
          (lambda ()
            (%native-stderr-write (format nil "ggml_metal_library_compile_pipeline: x~%"))
            (uiop:run-program '("sh" "-c" "echo child-line >&2") :error-output :interactive)
            :done))
       (ok (eq :done value))
       (ok (search "ggml_metal_library_compile_pipeline: x" (%log-text log))
           "a native write lands in the log")
       (ok (search "child-line" (%log-text log)) "so does a child's stderr")
       (ok (= written (length (%log-text log))) "the count is what was written"))
     (testing "fd 2 is back afterwards"
       (let ((before (length (%log-text log))))
         (%native-stderr-write " ")
         (ok (= before (length (%log-text log)))))))))

(deftest native-stderr-restored-on-a-non-local-exit
  #-(and sbcl unix) (skip "fd 2 is redirected on SBCL / Unix only")
  #+(and sbcl unix)
  (%call-with-log-dir
   (lambda (log)
     (ok (signals (cl-stack-code::call-with-native-stderr
                   log (lambda () (%native-stderr-write "before error") (error "boom")))
                  'simple-error))
     (let ((before (length (%log-text log))))
       (%native-stderr-write " ")
       (ok (= before (length (%log-text log))) "fd 2 restored after the error")))))

(deftest tui-run-names-the-native-log
  (%call-with-log-dir
   (lambda (log)
     (testing "quiet run: no note"
       (ok (string= "" (with-output-to-string (s)
                         (cl-stack-code::%run-tui-with-native-log log (lambda () nil) s)))))
     #+(and sbcl unix)
     (testing "native output: one line naming the log"
       (let ((note (with-output-to-string (s)
                     (cl-stack-code::%run-tui-with-native-log
                      log (lambda () (%native-stderr-write (format nil "ggml: y~%"))) s))))
         (ok (search (uiop:native-namestring log) note))
         (ok (search "8 bytes" note)))))))
