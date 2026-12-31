(in-package #:cl-stack-idna/tests)

;;; #16: the library depends on unicode-protocol; the application chooses the backend.

(defun %dependency-name (dependency)
  (cond ((atom dependency) (string-downcase dependency))
        ((eq (first dependency) :version) (%dependency-name (second dependency)))
        ((eq (first dependency) :feature)
         (and (uiop:featurep (second dependency))
              (%dependency-name (third dependency))))))

(defun %dependency-closure (system)
  "Names of every system SYSTEM depends on, directly or not."
  (let ((seen '()))
    (labels ((walk (name)
               (let ((system (asdf:find-system name nil)))
                 (when system
                   (dolist (dependency (asdf:system-depends-on system))
                     (let ((name (%dependency-name dependency)))
                       (when (and name (not (member name seen :test #'string=)))
                         (push name seen)
                         (walk name))))))))
      (walk system))
    seen))

(defun %backend-system-p (name)
  (or (search "-backend-" name)
      (member name '("cl-stack-unicode" "cl-stack-icu") :test #'string=)))

(deftest no-backend-in-the-dependencies
  (ok (null (remove-if-not #'%backend-system-p (%dependency-closure "cl-stack-idna")))))

(defun %call-without-backend (thunk)
  (let ((backends (unicode-protocol:unicode-backends)))
    (unwind-protect
         (let ((unicode-protocol:*unicode-backend* nil))
           (mapc #'unicode-protocol:unregister-unicode-backend backends)
           (funcall thunk))
      (mapc #'unicode-protocol:register-unicode-backend backends))))

(defun %outcome (function name &rest options)
  "What FUNCTION answers for NAME: a string, or the IDNA-ERROR code."
  (handler-case (apply function name options)
    (idna-error (c) (idna-error-code c))))

(deftest-parametrize ascii-names-need-no-backend
    ((name to-ascii to-unicode)
     ("example.com" "example.com" "example.com")
     ("Example.COM" "example.com" "example.com")
     ("a-1.example" "a-1.example" "a-1.example")
     ("1.2.example" "1.2.example" "1.2.example")
     ("ab--cd.example" :v2 :v2)
     ("-a.example" :v3 :v3)
     ("a_b.example" :u1 :u1)
     ("a b.example" :u1 :u1)
     ("a..b" :a4-2 :x4-2)
     ("" :a4-2 :x4-2))
  (flet ((check ()
           (list (%outcome #'to-ascii name :check-contexto-p t)
                 (%outcome #'to-unicode name :check-contexto-p t))))
    (ok (equal (list to-ascii to-unicode) (check)))
    (ok (equal (list to-ascii to-unicode) (%call-without-backend #'check)))))

(deftest-parametrize other-names-need-a-backend
    ((name)
     ("bücher.de")
     ("xn--bcher-kva.de"))
  (dolist (function (list #'to-ascii #'to-unicode))
    (ok (eq :no-backend
            (%call-without-backend
             (lambda ()
               (handler-case (funcall function name)
                 (idna-error (c) (idna-error-code c))
                 (unicode-protocol:unicode-error () :no-backend))))))))

(deftest ascii-shortcut-agrees-with-the-backend
  (let ((ascii (coerce (loop for code below 128 collect (code-char code)) 'string)))
    (ok (string= (string-downcase ascii) (unicode-protocol:idna-map ascii)))
    (ok (string= ascii (unicode-protocol:normalize ascii :form :nfc)))
    (ok (notany (lambda (char)
                  (or (member (unicode-protocol:general-category char) '(:mn :mc :me))
                      (member (unicode-protocol:bidi-class char) '(:r :al :an))))
                ascii))))
