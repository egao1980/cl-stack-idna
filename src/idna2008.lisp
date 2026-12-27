(in-package #:cl-stack-idna)

;;; The derived property of RFC 5892, computed from the backend's properties as section 3
;;; says. Reference: Idna2008.txt (unicode.org), every code point (tests/conformance.lisp).

(defun %in-ranges-p (code-point ranges)
  "Whether CODE-POINT is in RANGES, a list of numbers and (FIRST . LAST)."
  (some (lambda (range)
          (if (consp range)
              (<= (car range) code-point (cdr range))
              (= code-point range)))
        ranges))

(defun %exception-category (code-point)
  "RFC 5892 section 2.6, Exceptions, or NIL."
  (cond ((%in-ranges-p code-point '(#xDF #x3C2 (#x6FD . #x6FE) #xF0B #x3007))
         :pvalid)
        ((%in-ranges-p code-point '(#xB7 #x375 (#x5F3 . #x5F4) #x30FB
                                    (#x660 . #x669) (#x6F0 . #x6F9)))
         :contexto)
        ((%in-ranges-p code-point '(#x640 #x7FA (#x302E . #x302F) (#x3031 . #x3035) #x303B))
         :disallowed)))

(defun %noncharacter-p (code-point)
  (or (<= #xFDD0 code-point #xFDEF)
      (= (logand code-point #xFFFE) #xFFFE)))

(defun %unstable-p (code-point)
  "RFC 5892 section 2.2: NFKC and case folding change CODE-POINT."
  (let ((string (%string (list code-point))))
    (string/= string
              (unicode-protocol:normalize
               (unicode-protocol:casefold (unicode-protocol:normalize string :form :nfkc))
               :form :nfkc))))

(defun %ignorable-p (code-point)
  "RFC 5892 sections 2.3, 2.4 and 2.9: IgnorableProperties, IgnorableBlocks, OldHangulJamo."
  (or (unicode-protocol:binary-property-p code-point :default-ignorable-code-point)
      (unicode-protocol:binary-property-p code-point :white-space)
      (%in-ranges-p code-point
                    '(;; Combining Diacritical Marks for Symbols, Musical Symbols,
                      ;; Ancient Greek Musical Notation
                      (#x20D0 . #x20FF) (#x1D100 . #x1D1FF) (#x1D200 . #x1D24F)
                      ;; Hangul_Syllable_Type L, V and T
                      (#x1100 . #x11FF) (#xA960 . #xA97C) (#xD7B0 . #xD7FB)))))

(defun idna2008-category (code-point)
  "The IDNA derived property of CODE-POINT (RFC 5892): :PVALID, :CONTEXTJ, :CONTEXTO,
:DISALLOWED or :UNASSIGNED, on the Unicode version of the backend."
  (check-type code-point (integer 0 #x10FFFF))
  (if (<= #xD800 code-point #xDFFF)
      :disallowed                       ; a surrogate has no properties here
      (let ((category (unicode-protocol:general-category code-point)))
        (cond ((%exception-category code-point))
              ((%noncharacter-p code-point) :disallowed)
              ((eq category :cn) :unassigned)
              ((< code-point #x80)
               (if (%std3-ascii-p code-point) :pvalid :disallowed))
              ((or (= code-point +zwnj+) (= code-point +zwj+)) :contextj)
              ((and (member category '(:ll :lu :lo :nd :lm :mn :mc))
                    (not (%ignorable-p code-point))
                    (not (%unstable-p code-point)))
               :pvalid)
              (t :disallowed)))))

(defun %check-idna2008 (label)
  "LABEL (code points) has only what RFC 5892 allows. The CONTEXTJ and CONTEXTO rules are
checked apart."
  (dolist (cp label)
    (let ((category (idna2008-category cp)))
      (when (member category '(:disallowed :unassigned))
        (%fail :idna2008 label "U+~4,'0X is ~(~a~) in IDNA2008" cp category)))))
