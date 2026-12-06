(in-package #:cl-stack-code/tests)

;;; RESET-INHERITED-EXCEPTION-PORTS (platform.lisp): a Mach exception port the
;;; parent installed (Zed's crash reporter) must not take the traps SBCL needs
;;; as signals.

(deftest signal-mapped-exception-mask
  (testing "BAD_ACCESS, BAD_INSTRUCTION, ARITHMETIC and BREAKPOINT are cleared"
    (dolist (bit '(#x02 #x04 #x08 #x40))
      (ok (logtest bit cl-stack-code::+signal-mapped-exception-mask+))))
  (testing "CRASH, RESOURCE, GUARD and CORPSE_NOTIFY stay with the crash reporter"
    (dolist (bit '(#x400 #x800 #x1000 #x2000))
      (ok (not (logtest bit cl-stack-code::+signal-mapped-exception-mask+))))))

#+darwin
(progn
  (cffi:defcfun ("mach_port_allocate" %mach-port-allocate) :int
    (task :uint32) (right :uint32) (name :pointer))
  (cffi:defcfun ("mach_port_insert_right" %mach-port-insert-right) :int
    (task :uint32) (name :uint32) (poly :uint32) (type :uint32))
  (cffi:defcfun ("mach_port_destroy" %mach-port-destroy) :int
    (task :uint32) (name :uint32))
  (defun %make-exception-port (task)
    "A new port with receive and send rights (MACH_PORT_RIGHT_RECEIVE,
MACH_MSG_TYPE_MAKE_SEND)."
    (cffi:with-foreign-object (name :uint32)
      (assert (zerop (%mach-port-allocate task 1 name)))
      (let ((port (cffi:mem-ref name :uint32)))
        (assert (zerop (%mach-port-insert-right task port port 20)))
        port))))

#+darwin
(deftest reset-clears-an-inherited-port
  ;; A port for EXC_SOFTWARE (#x20), which SBCL never raises, stands in for
  ;; the parent's: one for EXC_BREAKPOINT would hang this image on its next
  ;; trap, as it hung the agent under Zed.
  (let* ((task (cl-stack-code::%mach-task-self))
         (port (%make-exception-port task))
         (none cl-stack-code::+thread-state-none+))
    (unwind-protect
         (progn
           (ok (zerop (cl-stack-code::%task-set-exception-ports task #x20 port 1 none)))
           (ok (find port (cl-stack-code::inherited-exception-ports) :key #'second))
           (ok (cl-stack-code::reset-inherited-exception-ports))
           (ok (null (cl-stack-code::inherited-exception-ports))))
      (cl-stack-code::%task-set-exception-ports task #x20 0 1 none)
      (%mach-port-destroy task port))))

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
