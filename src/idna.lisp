(in-package #:cl-stack-idna)

;;; Compatible surface with egao1980/cl-idna, backed by unicode-protocol.
;;; Does NOT shadow or redefine the Ultralisp cl-idna system.

;;; UTS #46 (revision 33) processing, validity criteria, ToASCII and ToUnicode,
;;; built on unicode-protocol (mapping table, NFC, General_Category, Bidi_Class,
;;; Canonical_Combining_Class, Script). References: IdnaTestV2.txt 18.0.0 and
;;; ICU4J 79.1 (tests/conformance.lisp).

(defconstant +hyphen+ #x2D)
(defconstant +full-stop+ #x2E)
(defconstant +zwnj+ #x200C)
(defconstant +zwj+ #x200D)
(defconstant +virama-combining-class+ 9)

(defun %code-points (string)
  (loop with i = 0
        with n = (length string)
        while (< i n)
        collect (let ((cp (unicode-protocol:string-code-point string i)))
                  (incf i (if (and (> cp #xFFFF)
                                   (<= #xD800 (char-code (char string i)) #xDBFF))
                              2
                              1))
                  cp)))

(defun %string (code-points)
  (with-output-to-string (out)
    (dolist (cp code-points)
      (if (< cp char-code-limit)
          (write-char (code-char cp) out)
          (write-string (unicode-protocol:code-point-string cp) out)))))

(defun %fail (code label format-control &rest arguments)
  "Signal IDNA-ERROR CODE about LABEL (code points, or NIL for the whole name).
Restart CONTINUE ignores it and returns NIL."
  (restart-case
      (error 'idna-error
             :code code
             :label (and label (%string label))
             :message (apply #'format nil format-control arguments))
    (continue ()
      :report "Ignore this IDNA error and go on."
      nil)))

(defun %map-code-point (code-point transitional std3)
  "UTS #46 mapping of CODE-POINT: a list of code points, or :DISALLOWED."
  (if (and (< code-point 128) (not std3))
      ;; ASCII maps to its lower case: a plain ASCII name needs no backend (#16).
      (list (if (<= #x41 code-point #x5A) (+ code-point 32) code-point))
      (handler-case
          (%code-points (unicode-protocol:idna-map (%string (list code-point))
                                                   :transitional transitional
                                                   :std3 std3))
        (unicode-protocol:unicode-idna-error () :disallowed))))

(defun %split-labels (code-points)
  (loop with label = '()
        for cp in code-points
        if (= cp +full-stop+)
          collect (nreverse label) into labels
          and do (setf label '())
        else do (push cp label)
        finally (return (append labels (list (nreverse label))))))

(defstruct (%label (:constructor %make-label (text unicode kind)))
  text      ; code points after mapping (the A-label itself for xn--)
  unicode   ; code points after Punycode decoding
  kind)     ; :plain, :ace or :bad-ace (Punycode failed)

(defun %ace-p (code-points)
  (and (>= (length code-points) 4)
       (equal (subseq code-points 0 4) '(#x78 #x6E #x2D #x2D))))

(defun %ascii-p (code-points)
  (every (lambda (cp) (< cp 128)) code-points))

(defun %nfc (code-points)
  (if (%ascii-p code-points)
      code-points
      (%code-points (unicode-protocol:normalize (%string code-points) :form :nfc))))

(defun %std3-ascii-p (code-point)
  "UseSTD3ASCIIRules: ASCII must be a-z, 0-9 or hyphen; other code points pass."
  (or (>= code-point 128)
      (<= #x61 code-point #x7A)
      (<= #x30 code-point #x39)
      (= code-point +hyphen+)))

(defun %after-virama-p (reversed-before)
  (and reversed-before
       (eql (unicode-protocol:combining-class (first reversed-before))
            +virama-combining-class+)))

(defun %joins-p (code-points types)
  "Whether the first of CODE-POINTS that is not transparent has a Joining_Type of TYPES."
  (loop for cp in code-points
        for type = (unicode-protocol:joining-type cp)
        unless (eq type :t)
          return (member type types)))

(defun %check-joiners (label)
  "RFC 5892 appendix A.1 / A.2: a joiner stands after a virama; a ZWNJ also between a
letter that joins to the left and one that joins to the right."
  (loop with before = '()
        for (cp . after) on label
        do (cond ((and (= cp +zwnj+)
                       (not (%after-virama-p before))
                       (not (and (%joins-p before '(:l :d)) (%joins-p after '(:r :d)))))
                  (%fail :c1 label "ZERO WIDTH NON-JOINER where no letters join"))
                 ((and (= cp +zwj+) (not (%after-virama-p before)))
                  (%fail :c2 label "ZERO WIDTH JOINER not after a virama")))
           (push cp before)))

(defun %script-in-p (code-point scripts)
  (member (unicode-protocol:script code-point) scripts))

(defun %contexto-ok-p (code-point previous next label)
  "RFC 5892 appendix A.3 - A.9 for CODE-POINT between PREVIOUS and NEXT."
  (cond ((= code-point #xB7)
         (and (eql previous #x6C) (eql next #x6C)))
        ((= code-point #x375)
         (and next (%script-in-p next '(:greek))))
        ((or (= code-point #x5F3) (= code-point #x5F4))
         (and previous (%script-in-p previous '(:hebrew))))
        ((= code-point #x30FB)
         (some (lambda (cp) (%script-in-p cp '(:hiragana :katakana :han))) label))
        ((<= #x660 code-point #x669)
         (notany (lambda (cp) (<= #x6F0 cp #x6F9)) label))
        ((<= #x6F0 code-point #x6F9)
         (notany (lambda (cp) (<= #x660 cp #x669)) label))
        (t t)))

(defun %check-contexto (label)
  (loop for (previous code-point next) on (cons nil label)
        while code-point
        unless (%contexto-ok-p code-point previous next label)
          do (%fail :contexto label "CONTEXTO rule fails for U+~4,'0X" code-point)))

(defun %bidi-classes (label)
  (mapcar #'unicode-protocol:bidi-class label))

(defun %rtl-label-p (label)
  (some (lambda (cp)
          (and (>= cp 128)
               (member (unicode-protocol:bidi-class cp) '(:r :al :an))))
        label))

(defun %bidi-rule-violation (label)
  "First RFC 5893 section 2 rule LABEL breaks, as :b1 - :b6, or NIL."
  (let* ((classes (%bidi-classes label))
         (last-strong (find :nsm classes :test-not #'eq :from-end t)))
    (flet ((only (allowed) (every (lambda (class) (member class allowed)) classes)))
      (case (first classes)
        ((:r :al)
         (cond ((not (only '(:r :al :an :en :es :cs :et :on :bn :nsm))) :b2)
               ((not (member last-strong '(:r :al :en :an))) :b3)
               ((and (member :en classes) (member :an classes)) :b4)))
        (:l
         (cond ((not (only '(:l :en :es :cs :et :on :bn :nsm))) :b5)
               ((not (member last-strong '(:l :en))) :b6)))
        (t :b1)))))

(defun %check-label (label &key std3 check-hyphens check-joiners check-contexto check-idna2008)
  "UTS #46 section 4.1 validity criteria for the %LABEL LABEL (V1 - V7, CONTEXTO)."
  (let ((cps (%label-unicode label)))
    (when (and cps (not (eq (%label-kind label) :bad-ace)))
      (unless (equal cps (%nfc cps))
        (%fail :v1 cps "label is not in NFC"))
      (when check-hyphens
        (when (and (>= (length cps) 4)
                   (= (third cps) +hyphen+)
                   (= (fourth cps) +hyphen+))
          (%fail :v2 cps "hyphens in positions 3 and 4"))
        (when (or (= (first cps) +hyphen+) (= (car (last cps)) +hyphen+))
          (%fail :v3 cps "label begins or ends with a hyphen")))
      (when (member +full-stop+ cps)
        (%fail :v4 cps "label contains FULL STOP"))
      (when std3
        (let ((bad (find-if-not #'%std3-ascii-p cps)))
          (when bad
            (%fail :u1 cps "U+~4,'0X is not allowed by STD3 rules" bad))))
      (when (and (>= (first cps) 128)
                 (member (unicode-protocol:general-category (first cps)) '(:mn :mc :me)))
        (%fail :v5 cps "label begins with a combining mark"))
      ;; Mapping already rejected disallowed code points of plain labels; decoded
      ;; A-labels are checked here, always with Nontransitional Processing.
      (when (eq (%label-kind label) :ace)
        (let ((bad (find-if-not (lambda (cp) (equal (%map-code-point cp nil nil) (list cp)))
                                cps)))
          (when bad
            (%fail :v6 cps "code point U+~4,'0X is not valid" bad))))
      (when check-idna2008
        (%check-idna2008 cps))
      (when (or check-joiners check-idna2008)
        (%check-joiners cps))
      (when (or check-contexto check-idna2008)
        (%check-contexto cps)))))

(defun %process (name &key transitional std3 check-hyphens check-bidi check-joiners
                        check-contexto check-idna2008)
  "UTS #46 section 4 Processing of NAME: a list of %LABEL. Errors are signalled.
STD3 is checked on the NFC labels (UTS #46 revision 33, U1), not in the mapping.
A surrogate becomes U+FFFD after its error, so NFC and look-ups can go on."
  (let* ((mapped (loop for cp in (%code-points name)
                       for mapping = (%map-code-point cp transitional nil)
                       if (eq mapping :disallowed)
                         do (%fail :p1 nil "disallowed code point U+~4,'0X" cp)
                         and collect (if (<= #xD800 cp #xDFFF) #xFFFD cp)
                       else
                         append mapping))
         (labels (mapcar (lambda (text)
                           (if (%ace-p text)
                               (let ((decoded (and (%ascii-p text)
                                                   (punycode-decode (%string (nthcdr 4 text))))))
                                 (cond ((null decoded)
                                        (%fail :a3 text "invalid Punycode")
                                        (%make-label text text :bad-ace))
                                       ((%ascii-p decoded)
                                        ;; UTS #46 rev 33 P4: xn--paypal- is not paypal
                                        (%fail :p4 text "A-label decodes to ASCII only")
                                        (%make-label text decoded :ace))
                                       (t (%make-label text decoded :ace))))
                               (%make-label text text :plain)))
                         (%split-labels (%nfc mapped)))))
    (dolist (label labels)
      (%check-label label :std3 std3
                          :check-hyphens check-hyphens
                          :check-joiners check-joiners
                          :check-contexto check-contexto
                          :check-idna2008 check-idna2008))
    (when (and check-bidi (some (lambda (label) (%rtl-label-p (%label-unicode label))) labels))
      (dolist (label labels)
        (let* ((cps (%label-unicode label))
               (code (and cps (%bidi-rule-violation cps))))
          (when code
            (%fail code cps "RFC 5893 Bidi rule ~a" (subseq (string-downcase code) 1))))))
    labels))

(defun %verify-dns-length (labels)
  "UTS #46 section 4.2 VerifyDnsLength on the ASCII LABELS (strings)."
  (let* ((labels (if (and (rest labels) (string= (car (last labels)) ""))
                     (butlast labels)
                     labels))
         (total (+ (reduce #'+ labels :key #'length) (1- (length labels)))))
    (dolist (label labels)
      (unless (<= 1 (length label) 63)
        (%fail :a4-2 (%code-points label) "label length ~d is not 1 to 63" (length label))))
    (unless (<= 1 total 253)
      (%fail :a4-1 nil "domain name length ~d is not 1 to 253" total))))

(defun %read-value ()
  (format *query-io* "~&Value to return: ")
  (force-output *query-io*)
  (list (read *query-io*)))

(defun to-ascii (string &key transitional-processing-p
                          (use-std3-ascii-rules-p t)
                          (check-hyphens-p t)
                          (check-bidi-p t)
                          (check-joiners-p t)
                          check-contexto-p
                          check-idna2008-p
                          (verify-dns-length-p t))
  "UTS #46 ToASCII of STRING (ICU nameToASCII). A-labels are decoded and checked.
CHECK-CONTEXTO-P adds the RFC 5892 CONTEXTO rules (ICU CHECK_CONTEXTO).
CHECK-IDNA2008-P refuses, after the UTS #46 mapping, every code point that RFC 5892
disallows (IDNA2008-CATEGORY), with its CONTEXTJ and CONTEXTO rules.
Errors signal IDNA-ERROR with restarts CONTINUE and USE-VALUE."
  (restart-case
      (let ((labels (mapcar (lambda (label)
                              (let ((text (%label-text label)))
                                (if (%ascii-p text)
                                    (%string text)
                                    (concatenate 'string "xn--" (punycode-encode text)))))
                            (%process string
                                      :transitional transitional-processing-p
                                      :std3 use-std3-ascii-rules-p
                                      :check-hyphens check-hyphens-p
                                      :check-bidi check-bidi-p
                                      :check-joiners check-joiners-p
                                      :check-contexto check-contexto-p
                                      :check-idna2008 check-idna2008-p))))
        (when verify-dns-length-p
          (%verify-dns-length labels))
        (format nil "~{~a~^.~}" labels))
    (use-value (value)
      :report "Return a value from TO-ASCII instead."
      :interactive %read-value
      value)))

(defun to-unicode (string &key transitional-processing-p
                            (use-std3-ascii-rules-p t)
                            (check-hyphens-p t)
                            (check-bidi-p t)
                            (check-joiners-p t)
                            check-contexto-p
                            check-idna2008-p)
  "UTS #46 ToUnicode of STRING (ICU nameToUnicode). An empty label other than a
trailing root label is an error (:x4-2), as in ICU.
Errors signal IDNA-ERROR with restarts CONTINUE and USE-VALUE."
  (restart-case
      (let ((labels (mapcar (lambda (label) (%string (%label-unicode label)))
                            (%process string
                                      :transitional transitional-processing-p
                                      :std3 use-std3-ascii-rules-p
                                      :check-hyphens check-hyphens-p
                                      :check-bidi check-bidi-p
                                      :check-joiners check-joiners-p
                                      :check-contexto check-contexto-p
                                      :check-idna2008 check-idna2008-p))))
        (loop for (label . rest) on labels
              when (and (string= label "") (or rest (null (rest labels))))
                do (%fail :x4-2 nil "empty label"))
        (format nil "~{~a~^.~}" labels))
    (use-value (value)
      :report "Return a value from TO-UNICODE instead."
      :interactive %read-value
      value)))

(defun idna-map (name &key transitional-processing-p (use-std3-ascii-rules-p t))
  "UTS #46 mapping step only → string."
  (unicode-protocol:idna-map
   name
   :transitional transitional-processing-p
   :std3 use-std3-ascii-rules-p))
