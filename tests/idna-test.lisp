(in-package #:cl-stack-idna/tests)

(deftest to-ascii-buecher
  (ok (string= (to-ascii "bücher.de") "xn--bcher-kva.de")))

(deftest to-unicode-roundtrip
  (ok (string= (to-unicode (to-ascii "bücher.de")) "bücher.de")))

(deftest ascii-passthrough
  (ok (string= (to-ascii "example.com") "example.com")))

(defun %code-of (thunk)
  (handler-case (progn (funcall thunk) nil)
    (idna-error (c) (idna-error-code c))))

(deftest-parametrize to-ascii-cases
    ((input options expected)
     ;; CheckHyphens: only positions 3-4, leading and trailing
     ("a--b.com" '() "a--b.com")
     ("ab--cd.example" '() :v2)
     ("ab--cd.example" '(:check-hyphens-p nil) "ab--cd.example")
     ("-ab.com" '() :v3)
     ;; VerifyDnsLength
     ("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" '() :a4-2)
     ("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" '(:verify-dns-length-p nil)
      "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa")
     ("a..b" '() :a4-2)
     ("example.com." '() "example.com.")
     ;; A-labels are decoded and checked
     ("xn---9uc" '() :a3)
     ("xn--0ca24w" '() :b5)
     ;; CheckBidi
     ("0a.א" '() :b1)
     ("aא" '() :b5)
     ;; CheckJoiners
     ("क‍ष" '() :c2)
     ("क्‍ष" '() "xn--11b2ezcw70k")
     ;; CONTEXTO, off by default as in UTS #46 and ICU
     ("a·l" '() "xn--al-0ea")
     ("l·l" '(:check-contexto-p t) "xn--ll-0ea")
     ("a·l" '(:check-contexto-p t) :contexto)
     ("・" '(:check-contexto-p t) :contexto)
     ("ب٠۰" '(:check-contexto-p t :check-bidi-p nil) :contexto))
  (let ((thunk (lambda () (apply #'to-ascii input options))))
    (if (stringp expected)
        (ok (equal (funcall thunk) expected) input)
        (ok (eq (%code-of thunk) expected) input))))

;;; #7: RFC 5892 on top of UTS #46. (input UTS-46-result strict-result)
(deftest-parametrize idna2008-strict
    ((input default strict)
     ("실〮례.테스트" "xn--07jt112bpxg.xn--9t4b11yi5a" :idna2008)
     ("xn--07jt112bpxg.xn--9t4b11yi5a" "xn--07jt112bpxg.xn--9t4b11yi5a" :idna2008)
     ("ـߺ" "xn--chb89f" :idna2008)
     ("〱〲〳〴〵〮〯〻" "xn--07jceefgh4c" :idna2008)
     ("☃.net" "xn--n3h.net" :idna2008)
     ;; what RFC 5892 allows
     ("example.com." "example.com." "example.com.")
     ("straße.de" "xn--strae-oqa.de" "xn--strae-oqa.de")
     ("실례.테스트" "xn--9n2bp8q.xn--9t4b11yi5a" "xn--9n2bp8q.xn--9t4b11yi5a")
     ;; UTS #46 maps first: the result is judged
     ("BÜCHER.de" "xn--bcher-kva.de" "xn--bcher-kva.de")
     ;; the CONTEXTO rules belong to it
     ("a·l" "xn--al-0ea" :contexto)
     ("l·l" "xn--ll-0ea" "xn--ll-0ea"))
  (ok (equal default (to-ascii input)))
  (let ((thunk (lambda () (to-ascii input :check-idna2008-p t))))
    (if (stringp strict)
        (ok (equal strict (funcall thunk)))
        (ok (eq strict (%code-of thunk))))))

(deftest idna2008-strict-to-unicode
  (ok (equal "☃.net" (to-unicode "xn--n3h.net")))
  (ok (eq :idna2008 (%code-of (lambda () (to-unicode "xn--n3h.net" :check-idna2008-p t)))))
  (ok (eq :c2 (%code-of (lambda ()
                          (to-ascii (format nil "क~aष" (code-char #x200D))
                                    :check-idna2008-p t :check-joiners-p nil))))
      "the CONTEXTJ rules belong to it"))

;;; unicode-protocol#9: ZERO WIDTH NON-JOINER between joining letters (RFC 5892 A.1)
(deftest-parametrize zwnj-by-joining-type
    ((code-points expected)
     ;; heh (dual), ZWNJ, alef (right)
     ('(#x646 #x627 #x645 #x647 #x200C #x627 #x6CC) "xn--mgba3gch31f060k")
     ;; transparent marks on both sides are passed over
     ('(#x628 #x64B #x200C #x64B #x627) :ok)
     ;; alef does not join to the left
     ('(#x627 #x200C #x628) :c1)
     ;; nothing after it, nothing before it
     ('(#x628 #x200C) :c1)
     ('(#x200C #x628) :c1)
     ('(#x61 #x200C #x62) :c1))
  (let ((thunk (lambda () (to-ascii (map 'string #'code-char code-points)))))
    (case expected
      (:ok (ok (stringp (funcall thunk))))
      (:c1 (ok (eq :c1 (%code-of thunk))))
      (t (ok (equal expected (funcall thunk)))))))

;;; #10: UseSTD3ASCIIRules is a validity check on the NFC label (UTS #46 rev 33,
;;; status U1), whatever the backend's mapping does with :std3.
(deftest-parametrize std3-ascii-rules
    ((input no-std3)
     ("exa/mple.com:80" "exa/mple.com:80")
     ("ex ample.com" "ex ample.com")
     ("exam!ple.com" "exam!ple.com")
     ("not_a_valid_host_name" "not_a_valid_host_name")
     ("b@c.org" "b@c.org")
     ("b(c).org" "b(c).org")
     ((format nil "c.org~c" #\Return) (format nil "c.org~c" #\Return))
     ((format nil "c.org~c" (code-char #x2474)) "c.org(1)"))
  (ok (eq (%code-of (lambda () (to-ascii input))) :u1) input)
  (ok (eq (%code-of (lambda () (to-unicode input))) :u1) input)
  (ok (equal (to-ascii input :use-std3-ascii-rules-p nil :verify-dns-length-p nil) no-std3)
      (format nil "~s without STD3" input)))

(deftest std3-checks-the-nfc-label
  ;; < + U+0338 composes to U+226E: no ASCII left for STD3 to refuse (ICU4J 79.1 agrees)
  (ok (equal (to-ascii (format nil "a<~cb" (code-char #x338))) "xn--ab-tjv")))

;;; #11: an A-label that decodes to ASCII only is invalid (UTS #46 rev 33, P4)
(deftest-parametrize ascii-a-labels
    ((input)
     ("xn--paypal-.com")
     ("xn--a-.com")
     ("xn--ascii-"))
  (ok (eq (%code-of (lambda () (to-unicode input))) :p4) input)
  (ok (eq (%code-of (lambda () (to-ascii input))) :p4) input))

(deftest lone-surrogate-is-an-idna-error
  (let ((surrogate (code-char #xD900)))
    (if surrogate
        (let ((name (format nil "a~cz" surrogate)))
          (ok (eq (%code-of (lambda () (to-ascii name))) :p1))
          (ok (eq (%code-of (lambda () (to-unicode name))) :p1)))
        (skip "no surrogate characters in this Lisp"))))

(deftest continue-restart-collects-errors
  (let ((codes '()))
    (let ((result (handler-bind ((idna-error (lambda (c)
                                               (push (idna-error-code c) codes)
                                               (continue c))))
                    (to-ascii "ab--cd.क‍ष"))))
      (ok (equal result "ab--cd.xn--11b2er09f") "keeps going")
      (ok (equal (reverse codes) '(:v2 :c2)) "reports each error"))))

(deftest use-value-restart
  (ok (equal (handler-bind ((idna-error (lambda (c) (use-value "fallback" c))))
               (to-ascii "ab--cd.example"))
             "fallback")))
