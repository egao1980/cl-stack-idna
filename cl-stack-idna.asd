(defsystem "cl-stack-idna"
  :version "0.3.0"
  :description "Stack IDNA2008 / UTS #46 facade over unicode-protocol (does not replace Ultralisp cl-idna)"
  :author "Nikolai Matiushev"
  :license "MIT"
  :depends-on ("unicode-protocol" (:version "unicode-backend-cl-unicode" "0.4.0"))

  :serial t
  :pathname "src"
  :components ((:file "package")
               (:file "punycode")
               (:file "idna"))
  :in-order-to ((test-op (test-op "cl-stack-idna/tests"))))

(defsystem "cl-stack-idna/tests"
  :depends-on ("cl-stack-idna" "rove")
  :pathname "tests"
  :serial t
  :components ((:file "package")
               (:file "idna-test")
               (:file "conformance")
               (:static-file "data/IdnaTestV2-18.0.0.txt")
               (:static-file "data/icu4j-79.1.tsv"))
  :perform (test-op (o c)
             (unless (symbol-call :rove :run c)
               (error "tests failed for ~A" (component-name c)))))
