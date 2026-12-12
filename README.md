# cl-stack-idna

Stack-owned **IDNA2008 / UTS #46** facade (`stack-idna`) over [`unicode-protocol`](https://github.com/egao1980/unicode-protocol) + [`unicode-backend-cl-unicode`](https://github.com/egao1980/unicode-backend-cl-unicode).

**Does not replace** Ultralisp [`egao1980/cl-idna`](https://github.com/egao1980/cl-idna) — that package stays for external/QL consumers. New stack code (quri, demos, …) should depend on **`cl-stack-idna`**.

```lisp
(asdf:load-system "cl-stack-idna")
(stack-idna:to-ascii "bücher.de")     ; => "xn--bcher-kva.de"
(stack-idna:to-unicode "xn--bcher-kva.de")
```

API mirrors `cl-idna` (`to-ascii` / `to-unicode` / `idna-map` + the same keyword args).

## UTS #46

`to-ascii` / `to-unicode` follow UTS #46 (Unicode 13.0) the way ICU `nameToASCII` / `nameToUnicode` do:

- mapping, NFC, A-labels (`xn--…`) decoded and checked again
- `:check-hyphens-p` (V2/V3), `:check-bidi-p` (RFC 5893), `:check-joiners-p` (RFC 5892 CONTEXTJ), all on by default
- `:verify-dns-length-p` (labels 1–63, name 1–253; `to-ascii`, on by default)
- `:check-contexto-p` (RFC 5892 CONTEXTO, ICU `CHECK_CONTEXTO`), off by default

Errors signal `idna-error`; `idna-error-code` is the UTS #46 status code (`:v2`, `:b1`, `:c1`, `:a4-2`, `:contexto`, …).
Restarts: `continue` (ignore this error and go on, like ICU's error flags) and `use-value`.

```lisp
(handler-bind ((stack-idna:idna-error
                 (lambda (c) (print (stack-idna:idna-error-code c)) (continue c))))
  (stack-idna:to-ascii "ab--cd.example"))   ; prints :V2 => "ab--cd.example"
```

Conformance (tests/conformance.lisp): IdnaTestV2.txt 13.0.0 and ICU4J 67.1 (`tests/reference/generate.sh`).
6212 of 6225 IdnaTestV2 toAsciiN rows agree, 6276 of 6289 ICU4J rows. The misses are ZWNJ rows that need Joining_Type, which unicode-protocol does not have yet: such a ZWNJ is rejected (C1).

## License

MIT
