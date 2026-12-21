# 04. Operators and Precedence

This page lists every DelSafe operator in exact precedence order, directly matching `compiler/src/uDelSafeParser.pas`.

---

## 1. Full Precedence Table (Highest to Lowest)

| Level | Category | Operators | Notes |
| :---: | :--- | :--- | :--- |
| 1 | Primary / Postfix | `()`, `[]`, `.`, `^`, `?` | Calls, indexing, field/method access, pointer dereference, error propagation |
| 2 | Unary | `-`, `not`, `@`, `await`, `spawn`, `try` | Arithmetic negation, boolean/bitwise NOT, address-of, concurrency, try prefix |
| 3 | Cast | `as` | Explicit type conversion (`x as Float64`) |
| 4 | Multiplicative | `*`, `/`, `div`, `mod`, `shl`, `shr` | Float `/`, integer `div` & `mod`, bit shifts (also set intersection `*`) |
| 5 | Additive | `+`, `-` | Addition, subtraction, string concatenation, set union `+` / difference `-` |
| 6 | Bitwise AND | `&` | **Pure integer bitwise AND** (higher precedence than comparisons!) |
| 7 | Bitwise OR | `|` | **Pure integer bitwise OR** (higher precedence than comparisons!) |
| 8 | Relational | `=`, `<>`, `<`, `<=`, `>`, `>=`, `in` | Equality, inequality, ordering, set membership |
| 9 | Logical AND | `and` | Boolean short-circuit AND (binds tighter than `or` and `xor`) |
| 10 | Logical OR / XOR | `or`, `xor` | Boolean OR and exclusive OR |
| 11 | Implication | `implies` | Boolean implication: *"if A is true, then B must be true"* (`(not a) or b`) |

> **Division Operators (`/` vs. `div` vs. `mod`):**
> - `/` is **floating-point division**: `7 / 2` yields `3.5`.
> - `div` is **integer quotient**: `7 div 2` yields `3`.
> - `mod` is **integer remainder**: `7 mod 2` yields `1`.

> **Important Precedence Highlight:** Because `&` and `|` bind tighter than `=`, `<>`, `<`, `>`, you can write `if flags & $0F = $0F then` directly and it parses as `(flags & $0F) = $0F`.

---

## 2. Disallowed C-Style Operators (`E0000`)

To preserve DelSafe's Pascal/Ada clarity and eliminate ambiguity, three C-style operators are **intentionally rejected** at lex time:

| Rejected Operator | Error | Canonical Replacement | Auto-Fix (`delsafec fix`) |
| :---: | :---: | :---: | :---: |
| `!=` | `E0000` | `<>` | Yes (`MachineApplicable`) |
| `&&` | `E0000` | `and` (boolean) or `&` (bitwise) | Manual / help message |
| `||` | `E0000` | `or` (boolean) or `|` (bitwise) | Manual / help message |

In addition, using `&` or `|` on `Bool` operands fails type checking (`E0308`) — use `and` / `or` for booleans.

---

## 3. Mixing `and` with `or` / `xor` (`L008`)

Although `and` has higher precedence than `or` and `xor`, `delsafec lint` emits **`L008` (`mixed-logical-precedence`)** when `and` and `or`/`xor` are mixed without explicit parentheses:

```delsafe
// Preferred (clear, no L008 warning):
if (isAdmin and isActive) or hasOverride then
    ...
end if;
```

Suppress intentionally with `@allow(mixed-logical-precedence)` or `@allow(L008)` if desired.

---

## 4. Assignment & Compound Assignment Operators

| Operator | Meaning | Notes |
| :--- | :--- | :--- |
| `:=` | Assignment | Works on variables, record fields, array/map indices |
| `+=`, `-=`, `*=`, `/=` | Add/sub/mul/div and assign | Works on numbers, record fields, array elements, maps (`+=` for strings too) |
| `mod=`, `%=` | Modulo and assign | Integer remainder |
| `&=`, `|=`, `^=` | Bitwise AND/OR/XOR and assign | Integer operands |
| `<<=`, `>>=` | Shift left/right and assign | Integer operands |
| `Inc(x)`, `Inc(x, n)` | Increment by `1` or `n` | Built-in procedure |
| `Dec(x)`, `Dec(x, n)` | Decrement by `1` or `n` | Built-in procedure |

---

## 5. Set & String Operators

- **Sets (`set of T`):** `+` (union), `*` (intersection), `-` (difference), `in` (membership).
- **Strings (`String`):** `+` (concatenation), `=` / `<>` / `<` / `<=` / `>` / `>=` (lexicographical comparison).

```delsafe
module operators_demo;

program Main;
var
    flags: UInt32;
    total: Int32;
    a, b: Int32;
    ok: Bool;
begin
    a := 10;
    b := 20;
    flags := $0A;

    // Bitwise operators bind tighter than '=' and '<>'
    Assert((flags & $0F = $0A) and (flags | $01 = $0B));
    Assert(a <> b);

    // Integer div / mod vs floating-point /
    Assert((7.0 / 2.0) = 3.5);
    total := 29 div 5;
    Assert(total = 5);
    Assert((29 mod 5) = 4);

    // Bit shifts and bitwise NOT
    Assert((1 shl 4) = 16);
    Assert((16 shr 2) = 4);

    // Compound assignments
    total += 10;
    total mod= 6;
    Assert(total = 3);
    Inc(total, 2);
    Dec(total);
    Assert(total = 4);

    // String concatenation and comparison
    let greeting := "Del" + "Safe";
    Assert((greeting = "DelSafe") and (greeting <> "Other") and ("abc" < "abd"));

    // Boolean logic with clear parentheses + `implies`
    ok := ((a < b) and (total = 4)) or false;
    Assert(ok and (not false) and (false implies false) and (true implies ok));
    PrintLn("Operators demo passed.");
end operators_demo.
```
