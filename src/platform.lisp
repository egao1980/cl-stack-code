(in-package #:cl-stack-code)

;;; Inherited Mach exception ports (macOS).
;;;
;;; SBCL's runtime gets hardware traps as BSD signals: brk → SIGTRAP (pending
;;; interrupts at the end of pseudo-atomic sections, internal errors,
;;; breakpoints), SIGSEGV / SIGBUS, SIGILL and SIGFPE. The kernel makes those
;;; signals only when no Mach exception port takes the exception, and task
;;; exception ports survive fork and exec. A parent with an in-process crash
;;; reporter hands its port to the processes it spawns: Zed 1.29 does, for ACP
;;; agents. That handler swallows the child's EXC_BREAKPOINT, the thread
;;; resumes at the same brk, and the image spins at full CPU without
;;; answering.
;;;
;;; RESET-INHERITED-EXCEPTION-PORTS, called first by MAIN, clears the ports for
;;; the exception types the kernel maps to those signals. EXC_CRASH,
;;; EXC_RESOURCE, EXC_GUARD and EXC_CORPSE_NOTIFY stay with the system crash
;;; reporter. Children (the Lisp image, shell jobs, MCP servers) inherit the
;;; cleared ports.

(defparameter +signal-mapped-exception-mask+
  (logior #x02 #x04 #x08 #x10 #x20 #x40)
  "EXC_MASK_BAD_ACCESS, _BAD_INSTRUCTION, _ARITHMETIC, _EMULATION, _SOFTWARE and
_BREAKPOINT: the Mach exceptions the kernel turns into the signals SBCL handles.")

(defparameter +exception-default+ 1
  "EXCEPTION_DEFAULT, the behavior passed with MACH_PORT_NULL.")

(defparameter +thread-state-none+ #+arm64 5 #-arm64 13
  "THREAD_STATE_NONE for this architecture.")

#+darwin
(progn
  (cffi:defcfun ("task_set_exception_ports" %task-set-exception-ports) :int
    (task :uint32) (mask :uint32) (new-port :uint32) (behavior :int) (flavor :int))
  (cffi:defcfun ("task_get_exception_ports" %task-get-exception-ports) :int
    (task :uint32) (mask :uint32) (masks :pointer) (count :pointer)
    (ports :pointer) (behaviors :pointer) (flavors :pointer))
  (defun %mach-task-self ()
    (cffi:mem-ref (cffi:foreign-symbol-pointer "mach_task_self_") :uint32)))

(defun exception-ports (&optional (mask +signal-mapped-exception-mask+))
  "This task's Mach exception ports for MASK: a list of (MASK PORT BEHAVIOR), one
per distinct handler, PORT 0 for none. NIL on other systems or when the call
fails."
  (declare (ignorable mask))
  #+darwin
  (cffi:with-foreign-objects ((masks :uint32 32) (count :uint32) (ports :uint32 32)
                              (behaviors :uint32 32) (flavors :int 32))
    (setf (cffi:mem-ref count :uint32) 32)
    (when (zerop (%task-get-exception-ports (%mach-task-self) mask masks count
                                            ports behaviors flavors))
      (loop for i below (cffi:mem-ref count :uint32)
            collect (list (cffi:mem-aref masks :uint32 i)
                          (cffi:mem-aref ports :uint32 i)
                          (cffi:mem-aref behaviors :uint32 i)))))
  #-darwin nil)

(defun inherited-exception-ports ()
  "The handlers installed for +SIGNAL-MAPPED-EXCEPTION-MASK+: the entries of
EXCEPTION-PORTS that have a port."
  (remove 0 (exception-ports) :key #'second))

(defun reset-inherited-exception-ports ()
  "Clear this task's Mach exception ports for +SIGNAL-MAPPED-EXCEPTION-MASK+, so
those traps reach SBCL as signals whatever the parent installed. → T when the
ports were cleared; NIL on other systems or when the call fails."
  #+darwin
  (zerop (%task-set-exception-ports (%mach-task-self) +signal-mapped-exception-mask+
                                    0 +exception-default+ +thread-state-none+))
  #-darwin nil)

;;; Native stderr while the TUI owns the terminal (#92).
;;;
;;; Native libraries in this process (llama.cpp / ggml Metal while a model
;;; loads, vllm.cpp) and children that inherit fd 2
;;; write straight to the terminal and draw over the TUI. The TUI writes to
;;; fd 1, so CALL-WITH-NATIVE-STDERR points fd 2 at a log file for the call and
;;; puts the terminal back after it, however it exits.

(defparameter +native-log-max-size+ (* 1024 1024)
  "A native log bigger than this is started afresh rather than appended to.")

#+(and sbcl unix)
(progn
  (cffi:defcfun ("dup" %dup) :int (fd :int))
  (cffi:defcfun ("dup2" %dup2) :int (fd :int) (new :int))
  (cffi:defcfun ("close" %close-fd) :int (fd :int))
  (cffi:defcfun ("fflush" %fflush) :int (stream :pointer)))

(defun %flush-lisp-error-output ()
  (dolist (stream (list *error-output* *trace-output*
                        #+sbcl sb-sys:*stderr*))
    (ignore-errors (finish-output stream))))

(defun %open-native-log (log-path)
  "LOG-PATH open for appending (afresh past +NATIVE-LOG-MAX-SIZE+), or NIL."
  (ignore-errors
   (ensure-directories-exist log-path)
   (let ((size (with-open-file (s log-path :if-does-not-exist nil)
                 (and s (file-length s)))))
     (open log-path :direction :output :element-type '(unsigned-byte 8)
                    :if-exists (if (and size (> size +native-log-max-size+))
                                   :supersede
                                   :append)
                    :if-does-not-exist :create))))

(defun call-with-native-stderr (log-path fn)
  "Call FN with this process's fd 2 sent to LOG-PATH (appended to; made with
its directory when missing), then point fd 2 back where it was, however FN
exits. → (values FN's primary value, bytes written to the log meanwhile).
Where fd 2 cannot be moved (not SBCL on Unix, or the log does not open) FN
runs with stderr as it is, and the count is 0."
  #+(and sbcl unix)
  (let* ((log (%open-native-log log-path))
         (saved (if log (%dup 2) -1)))
    (when (and log (not (minusp saved)))
      (%flush-lisp-error-output)
      (%fflush (cffi:null-pointer))
      (when (minusp (%dup2 (sb-sys:fd-stream-fd log) 2))
        (%close-fd saved)
        (setf saved -1)))
    (if (minusp saved)
        (unwind-protect (values (funcall fn) 0)
          (when log (close log)))
        (let ((start (file-length log)))
          (unwind-protect
               (values (funcall fn)
                       (progn (%flush-lisp-error-output)
                              (%fflush (cffi:null-pointer))
                              (- (file-length log) start)))
            (%flush-lisp-error-output)
            (%fflush (cffi:null-pointer))
            (%dup2 saved 2)
            (%close-fd saved)
            (close log)))))
  #-(and sbcl unix)
  (progn log-path (values (funcall fn) 0)))
