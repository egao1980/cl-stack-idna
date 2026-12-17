(in-package #:cl-stack-idna/tests)

;;; UTS #46 conformance: IdnaTestV2.txt 18.0.0 (unicode.org) and ICU4J 79.1
;;; (Unicode 18.0) results frozen by tests/reference/generate.sh.

(defun %data-file (name)
  (asdf:system-relative-pathname "cl-stack-idna" (format nil "tests/data/~a" name)))

(defun %unescape (string)
  "Expand \\uXXXX and \\x{HEX} escapes (IdnaTestV2 and fixture syntax). NIL when
the Lisp has no character for one of them (CCL: surrogates)."
  (flet ((char-of (code)
           (or (code-char code) (return-from %unescape nil))))
    (with-output-to-string (out)
      (loop with i = 0
            while (< i (length string))
            do (cond ((and (< (+ i 2) (length string))
                           (string= "\\x{" string :start2 i :end2 (+ i 3)))
                      (let ((end (position #\} string :start i)))
                        (write-char (char-of (parse-integer string :start (+ i 3) :end end :radix 16))
                                    out)
                        (setf i (1+ end))))
                     ((and (<= (+ i 6) (length string))
                           (string= "\\u" string :start2 i :end2 (+ i 2)))
                      (write-char (char-of (parse-integer string :start (+ i 2) :end (+ i 6) :radix 16))
                                  out)
                      (incf i 6))
                     (t (write-char (char string i) out)
                        (incf i)))))))

(defun %split (string char)
  (loop for start = 0 then (1+ pos)
        for pos = (position char string :start start)
        collect (subseq string start pos)
        while pos))

(defun %trim (string)
  (string-trim '(#\Space #\Tab) string))

(defun %data-lines (name)
  (with-open-file (in (%data-file name) :external-format :utf-8)
    (loop for line = (read-line in nil)
          while line
          unless (or (zerop (length line)) (char= (char line 0) #\#))
            collect line)))

(defun %run (function input &rest options)
  "Result of FUNCTION on INPUT as (:ok string) or (:error codes)."
  (let ((codes '()))
    (let ((value (handler-bind ((idna-error (lambda (c)
                                              (push (idna-error-code c) codes)
                                              (continue c))))
                   (apply function input options))))
      (if codes
          (list :error (reverse codes))
          (list :ok value)))))

(defun %agrees-p (got expected)
  "EXPECTED is (:ok string) or (:error ...): an error only has to be an error."
  (if (eq (first expected) :ok)
      (equal got expected)
      (eq (first got) :error)))

;;; IdnaTestV2 columns: source; toUnicode; toUnicodeStatus; toAsciiN; toAsciiNStatus;
;;; toAsciiT; toAsciiTStatus. Blank columns inherit as the file header says.

(defun %status (column)
  (if (member (%trim column) '("" "[]") :test #'string=)
      nil
      (%trim column)))

(defun %idna-test-v2-cases ()
  "Rows of (source to-unicode to-ascii-n to-ascii-t), each (:ok s) or (:error status).
Lines the Lisp cannot hold (surrogates on CCL) are left out."
  (loop for line in (%data-lines "IdnaTestV2-18.0.0.txt")
        for body = (subseq line 0 (position #\# line))
        for cols = (mapcar (lambda (c) (%unescape (%trim c))) (%split body #\;))
        unless (member nil cols)
          collect (destructuring-bind (source uni uni-st an an-st at at-st &rest rest) cols
                    (declare (ignore rest))
                    (let* ((uni (if (string= uni "") source uni))
                           (an (if (string= an "") uni an))
                           (an-st (if (string= an-st "") uni-st an-st))
                           (at (if (string= at "") an at))
                           (at-st (if (string= at-st "") an-st at-st)))
                      (flet ((want (value status)
                               (if (%status status) (list :error status) (list :ok value))))
                        (list source
                              (want uni uni-st)
                              (want an an-st)
                              (want at at-st)))))))

(defun %icu-cases ()
  "Rows of (input to-ascii-n to-ascii-t to-unicode-n to-ascii-n+contexto).
Rows the Lisp cannot hold (surrogates on CCL) are left out."
  (loop for line in (%data-lines "icu4j-79.1.tsv")
        for row = (destructuring-bind (input &rest results) (%split line #\Tab)
                    (cons (%unescape input)
                          (mapcar (lambda (r)
                                    (if (string= "ok:" r :end2 (min 3 (length r)))
                                        (list :ok (%unescape (subseq r 3)))
                                        (list :error (subseq r 4))))
                                  results)))
        unless (or (null (first row))
                   (some (lambda (result) (member nil result)) (rest row)))
          collect row))

(defun %tally (rows)
  "ROWS of (input got expected): agreeing count, total and the misses."
  (let ((misses (remove-if (lambda (row) (%agrees-p (second row) (third row))) rows)))
    (values (- (length rows) (length misses)) (length rows) misses)))

;;; Known gaps, the only allowed misses:
;;; - unicode-protocol has no Joining_Type yet, so a ZWNJ that is not after a
;;;   virama is always rejected (RFC 5892 A.1 regexp branch).
;;; - A trailing root label: IdnaTestV2 18.0.0 reports A4_2 in ToASCII, ICU
;;;   accepts it, and so does cl-stack-idna.

(defun %joining-type-miss-p (row)
  "ROW was rejected for one thing only: a ZWNJ outside a virama context (C1)."
  (equal (second row) '(:error (:c1))))

(defun %root-label-miss-p (row)
  "ROW is a name ending in a root label that IdnaTestV2 refuses with A4_2 in
ToASCII and ICU accepts (cl-stack-idna follows ICU here)."
  (destructuring-bind (input got want) row
    (declare (ignore input))
    (and (eq (first got) :ok)
         (equal want '(:error "[A4_2]"))
         (let ((s (second got)))
           (and (plusp (length s)) (char= (char s (1- (length s))) #\.))))))

(defun %check-rows (name rows)
  (multiple-value-bind (agree total misses) (%tally rows)
    (let* ((root (count-if #'%root-label-miss-p misses))
           (joining (count-if #'%joining-type-miss-p misses))
           (other (remove-if (lambda (row) (or (%joining-type-miss-p row) (%root-label-miss-p row)))
                             misses)))
      (format t "~&~a: ~d of ~d agree (~d misses are the Joining_Type gap, ~d the root label)~%"
              name agree total joining root)
      (loop for (input got want) in other
            repeat 10
            do (format t "~&  miss ~s: got ~s want ~s~%" input got want))
      (ok (null other)
          (format nil "~a: every miss is a known gap" name)))))

(deftest idna-test-v2-conformance
  (let ((cases (%idna-test-v2-cases)))
    (%check-rows "IdnaTestV2 toUnicode"
                 (loop for (src uni) in cases
                       collect (list src (%run #'to-unicode src) uni)))
    (%check-rows "IdnaTestV2 toAsciiN"
                 (loop for (src nil an) in cases
                       collect (list src (%run #'to-ascii src) an)))
    (%check-rows "IdnaTestV2 toAsciiT"
                 (loop for (src nil nil at) in cases
                       collect (list src (%run #'to-ascii src :transitional-processing-p t) at)))))

(deftest icu4j-parity
  (let ((cases (%icu-cases)))
    (%check-rows "ICU4J toAsciiN"
                 (loop for (in an) in cases
                       collect (list in (%run #'to-ascii in) an)))
    (%check-rows "ICU4J toAsciiT"
                 (loop for (in nil at) in cases
                       collect (list in (%run #'to-ascii in :transitional-processing-p t) at)))
    (%check-rows "ICU4J toUnicodeN"
                 (loop for (in nil nil un) in cases
                       collect (list in (%run #'to-unicode in) un)))
    (%check-rows "ICU4J toAsciiN+CONTEXTO"
                 (loop for (in nil nil nil ao) in cases
                       collect (list in (%run #'to-ascii in :check-contexto-p t) ao)))))
