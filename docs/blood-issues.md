# Problems with Blood

Found with 0.0.26. Each has the smallest program that shows it. Nothing of this has been reported to Blood.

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

## An `if` or `match` that chooses between two lists copies the chosen one

The guide says that nothing is copied without `.clone()`. A place that is the value of an `if` or `match` is, down to the
last element, and neither `check` nor `lint` says so. Asking a rock how deep a hole is copied 2 MB this way.

```blood
struct Pair { a: Vec<f32>, b: Vec<f32> }

priv fn total(xs: [f32]) -> f32 {
    let sum: f32 = 0.0
    for x in xs { sum += x }
    sum
}

priv fn copies(p: Pair, first: bool) -> f32 { total(if first { p.a } else { p.b }) }
priv fn borrows(p: Pair, first: bool) -> f32 { total(if first { p.a[..] } else { p.b[..] }) }

pub fn main() {
    provide { std.sys.Host } {
        let p = Pair { a: Vec.filled(1_000_000, 1.0f32), b: Vec.filled(1_000_000, 2.0f32) }
        let start = std.perf.heap_bytes()
        let _ = copies(p, true).black_box()
        let between = std.perf.heap_bytes()
        let _ = borrows(p, true).black_box()
        let end = std.perf.heap_bytes()
        std.sys.Stdio.eprintln("copies: ${between - start} bytes, borrows: ${end - between} bytes")
    }
}
```

`copies: 4000008 bytes, borrows: 0 bytes`. The same happens with `let xs = if ...` and `match`.

**Instead:** choose between slices, `if first { p.a[..] } else { p.b[..] }`, or say `let xs: [f32] = if ...`. To find such places,
compare `std.perf.heap_bytes()` before and after, or run `blood profile ENTRY --alloc`.
