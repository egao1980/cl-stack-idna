# cl-stack-idna

Stack-owned **IDNA2008 / UTS #46** facade (`stack-idna`) over [`unicode-protocol`](https://github.com/egao1980/unicode-protocol) and [`cl-stack-unicode`](https://github.com/egao1980/cl-stack-unicode), which loads the best Unicode backend for the Lisp (ICU where cl-stack-icu has natives).

**Does not replace** Ultralisp [`egao1980/cl-idna`](https://github.com/egao1980/cl-idna) — that package stays for external/QL consumers. New stack code (quri, demos, …) should depend on **`cl-stack-idna`**.

```lisp
(asdf:load-system "cl-stack-idna")
(stack-idna:to-ascii "bücher.de")     ; => "xn--bcher-kva.de"
(stack-idna:to-unicode "xn--bcher-kva.de")
```

API mirrors `cl-idna` (`to-ascii` / `to-unicode` / `idna-map` + the same keyword args).

## UTS #46

`to-ascii` / `to-unicode` follow UTS #46 (revision 33, on the backend's Unicode tables: ICU 79 data with the ICU backend, Unicode 18.0 with cl-unicode) the way ICU `nameToASCII` / `nameToUnicode` do:

- mapping, NFC, A-labels (`xn--…`) decoded and checked again; an A-label that decodes to ASCII only is an error (`:p4`: `xn--paypal-` is not `paypal`)
- `:use-std3-ascii-rules-p` (on by default): ASCII in a label must be a-z, 0-9 or `-` (`:u1`), checked on the NFC label
- `:check-hyphens-p` (V2/V3), `:check-bidi-p` (RFC 5893), `:check-joiners-p` (RFC 5892 CONTEXTJ), all on by default
- `:verify-dns-length-p` (labels 1–63, name 1–253; `to-ascii`, on by default)
- `:check-contexto-p` (RFC 5892 CONTEXTO, ICU `CHECK_CONTEXTO`), off by default

Errors signal `idna-error`; `idna-error-code` is the UTS #46 status code (`:p1`, `:u1`, `:p4`, `:v2`, `:b1`, `:c1`, `:a4-2`, `:contexto`, …).
Restarts: `continue` (ignore this error and go on, like ICU's error flags) and `use-value`.

```lisp
(handler-bind ((stack-idna:idna-error
                 (lambda (c) (print (stack-idna:idna-error-code c)) (continue c))))
  (stack-idna:to-ascii "ab--cd.example"))   ; prints :V2 => "ab--cd.example"
```

Needs unicode-protocol 0.2.0 and a backend whose `idna-map` signals for disallowed code points: unicode-backend-icu 0.2.0 or unicode-backend-cl-unicode 0.4.0 or later. **0.4.0** depends on `cl-stack-unicode` instead of the cl-unicode backend ([cl-stack#932](https://github.com/egao1980/cl-stack/issues/932)). The test vectors are unchanged: IdnaTestV2 18.0.0 and ICU4J 79.1 agree as before.

Conformance (tests/conformance.lisp): IdnaTestV2.txt 18.0.0 and ICU4J 79.1 (Unicode 18.0, `tests/reference/generate.sh`).
ICU4J toAsciiN: 6456 of 6469 rows agree; IdnaTestV2 toUnicode: 6383 of 6396. Known differences:

- ZWNJ rows that need Joining_Type, which unicode-protocol does not have yet: such a ZWNJ is rejected (C1). 13 rows.
- A trailing root label (`example.com.`): IdnaTestV2 reports A4_2 in ToASCII; ICU accepts it, and so does `to-ascii`. 68 toAsciiN rows.

## License

MIT
