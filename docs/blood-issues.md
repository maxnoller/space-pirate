# Problems with Blood

Found with 0.0.26. Each has the smallest program that shows it.

## A clone of a `str` parameter counts as a view of the argument

```blood
namespace main

struct U { notes: Vec<str> = [] }
fn U.label(mut u: U, text: str) { u.notes.push(text.clone()) }
fn U.para(mut u: U, text: str) { u.label(text[1..2]) }
fn main() { let u = U {}
 u.para("abc") }
```

`blood run` rejects `U.para` with `view_escapes`: "borrows `text` here". But `label` keeps only a clone, and `blood guide ownership` says that `.clone()` makes
an owner. The error is reported at the caller, far from its cause.

Way around: declare the parameter as `text: view str` and keep `text.to_owned()`.
