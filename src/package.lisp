(defpackage #:cl-stack-idna
  (:use #:cl)
  (:nicknames #:stack-idna)
  (:export #:to-ascii
           #:to-unicode
           #:idna-map
           #:idna-error
           #:idna-error-code
           #:idna-error-label
           #:idna2008-category)
  (:documentation "Stack-owned IDNA facade. Prefer this over Ultralisp cl-idna for new stack code."))

(in-package #:cl-stack-idna)

(define-condition idna-error (unicode-protocol:unicode-idna-error)
  ((code :initarg :code :initform nil :reader idna-error-code
         :documentation "UTS #46 status code as in IdnaTestV2.txt: :p1 :v1-:v6 :c1 :c2 :b1-:b6
:a3 :a4-1 :a4-2 :x4-2, or :contexto (RFC 5892 CONTEXTO, ICU CHECK_CONTEXTO), or
:idna2008 (RFC 5892 does not allow the code point, :CHECK-IDNA2008-P).")
   (label :initarg :label :initform nil :reader idna-error-label
          :documentation "The label (string) the error is about, or NIL for the whole name."))
  (:report (lambda (c s)
             (format s "IDNA error~@[ ~a~]~@[ in label ~s~]~@[: ~a~]"
                     (idna-error-code c)
                     (idna-error-label c)
                     (unicode-protocol:unicode-error-message c))))
  (:documentation "UTS #46 / IDNA2008 failure. Signalled with restarts CONTINUE (ignore this
error and go on, as ICU does when it records an error) and USE-VALUE (return a value
from TO-ASCII / TO-UNICODE instead)."))
