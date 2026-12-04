(in-package #:cl-stack-code)

;;; Shared by the in-process providers (#80): the model path, integers from
;;; the environment, and one backend per model and load parameters for the
;;; whole process (a session, its subagents and its compactions share one
;;; loaded model; the backends serialize their calls).

(defun %local-model-path (provider model env variable)
  "MODEL (the designator's), else ENV's VARIABLE: an existing path, ~/ expanded.
Neither, or a missing file, signals MODEL-NOT-FOUND."
  (let ((raw (or model (%env-value env variable))))
    (unless raw
      (error 'model-not-found
             :designator provider
             :message (format nil "~a needs a model: ~a:<path> or ~a" provider provider variable)))
    (let ((path (if (and (> (length raw) 1) (string= "~/" raw :end2 2))
                    (uiop:native-namestring
                     (merge-pathnames (subseq raw 2) (user-homedir-pathname)))
                    raw)))
      (unless (or (probe-file path)
                  (uiop:directory-exists-p path))
        (error 'model-not-found
               :designator (format nil "~a:~a" provider raw)
               :message (format nil "~a: no model at ~a" provider path)))
      path)))

(defun %env-integer (env name default)
  "ENV's NAME as a positive integer, else DEFAULT. Anything else signals
SETTINGS-ERROR."
  (let ((raw (%env-value env name)))
    (if (null raw)
        default
        (let ((n (ignore-errors (parse-integer raw))))
          (unless (and n (plusp n))
            (error 'settings-error
                   :key (format nil "env.~a" name)
                   :message (format nil "~a must be a positive integer, not ~s" name raw)))
          n))))

(defvar *local-backends* (make-hash-table :test 'equal)
  "(provider . load parameters) → the one backend for them in this process.")

(defvar *local-backends-lock* (bt:make-lock "cl-stack-code local backends"))

(defun %shared-local-backend (key make)
  "The backend for KEY, made by MAKE the first time."
  (bt:with-lock-held (*local-backends-lock*)
    (or (gethash key *local-backends*)
        (setf (gethash key *local-backends*) (funcall make)))))
