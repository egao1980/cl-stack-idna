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
