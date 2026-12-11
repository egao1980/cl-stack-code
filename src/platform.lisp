(in-package #:cl-stack-code)

;;; Inherited Mach exception ports (macOS): MAIN calls
;;; process-protocol:reset-inherited-exception-ports (lisp-mcp#27, #53).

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
