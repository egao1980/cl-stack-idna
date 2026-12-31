# cl-stack-idna

Stack-owned **IDNA2008 / UTS #46** facade (`stack-idna`) over [`unicode-protocol`](https://github.com/egao1980/unicode-protocol). It loads no Unicode backend: your application does (see [Unicode backend](#unicode-backend)).

**Does not replace** Ultralisp [`egao1980/cl-idna`](https://github.com/egao1980/cl-idna) — that package stays for external/QL consumers. New stack code (quri, demos, …) should depend on **`cl-stack-idna`**.

```lisp
(asdf:load-system "cl-stack-idna")
(asdf:load-system "cl-stack-unicode")    ; a Unicode backend, chosen by the application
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
- `:check-idna2008-p` (0.5.0), off by default: after the mapping, every code point must be allowed by RFC 5892 (`:idna2008`), and the CONTEXTJ and CONTEXTO rules hold. UTS #46 alone, as ICU, accepts `☃.net` and U+302E, which IDNA2008 disallows

`(idna2008-category cp)` → `:pvalid`, `:contextj`, `:contexto`, `:disallowed` or `:unassigned`: the derived property, computed from the backend's data.

```lisp
(stack-idna:to-ascii "☃.net")                        ; => "xn--n3h.net"
(stack-idna:to-ascii "☃.net" :check-idna2008-p t)    ; idna-error, code :idna2008
(stack-idna:idna2008-category #x2603)                ; => :disallowed
```

Errors signal `idna-error`; `idna-error-code` is the UTS #46 status code (`:p1`, `:u1`, `:p4`, `:v2`, `:b1`, `:c1`, `:a4-2`, …), `:contexto` or `:idna2008`.
Restarts: `continue` (ignore this error and go on, like ICU's error flags) and `use-value`.

```lisp
(handler-bind ((stack-idna:idna-error
                 (lambda (c) (print (stack-idna:idna-error-code c)) (continue c))))
  (stack-idna:to-ascii "ab--cd.example"))   ; prints :V2 => "ab--cd.example"
```

## Unicode backend

Since 0.6.0 this library depends on `unicode-protocol` only ([#16](https://github.com/egao1980/cl-stack-idna/issues/16)). Name a backend in your application's own `:depends-on`: [`cl-stack-unicode`](https://github.com/egao1980/cl-stack-unicode) 0.1.2 or later picks the best one for the Lisp, or name a `unicode-backend-*` system.

Without a backend, names that are all ASCII and have no `xn--` label work as always (except with `:check-idna2008-p`). Any other name signals `unicode-protocol:unicode-error`, which says that no backend is loaded.

## Conformance

`tests/conformance.lisp`: IdnaTestV2.txt 18.0.0 and ICU4J 79.1 (Unicode 18.0, `tests/reference/generate.sh`).
ICU4J: every row agrees. IdnaTestV2 toUnicode: every row agrees. One known difference in ToASCII: a trailing root label (`example.com.`) is A4_2 in IdnaTestV2; ICU accepts it, and so does `to-ascii`.
`idna2008-category` agrees with Idna2008.txt 18.0.0 (unicode.org) on all 1,114,112 code points.

## License

MIT
