# 03. Data Types

DelSafe is statically and strongly typed. There are no implicit lossy numeric conversions; use explicit `as` casts or constructor conversions.

---

## 1. Integer Types

| Type | Alias | Size | Signedness | Typical Range |
| :--- | :--- | :---: | :---: | :--- |
| `Int8` | — | 8-bit | Signed | `-128` .. `127` |
| `Int16` | — | 16-bit | Signed | `-32,768` .. `32,767` |
| `Int32` | — | 32-bit | Signed | `-2,147,483,648` .. `2,147,483,647` |
| `Int64` | — | 64-bit | Signed | `-9.22e18` .. `9.22e18` |
| `UInt8` | `Byte` | 8-bit | Unsigned | `0` .. `255` |
| `UInt16` | `Word` | 16-bit | Unsigned | `0` .. `65,535` |
| `UInt32` | — | 32-bit | Unsigned | `0` .. `4,294,967,295` |
| `UInt64` | — | 64-bit | Unsigned | `0` .. `1.84e19` |
| `ISize` | — | ptr width | Signed | Target pointer-sized signed integer |
| `USize` | — | ptr width | Unsigned | Target pointer-sized unsigned integer |

### C-ABI Scalar Types

For FFI boundaries (`extern c`), use exact C-matching scalars: `CChar`, `CShort`, `CInt`, `CUInt`, `CLong`, `CULong`.

---

## 2. Floating-Point, Boolean, Character & Text Types

| Type | Size / Layout | Notes |
| :--- | :---: | :--- |
| `Float32` | 32-bit IEEE 754 | Single-precision float |
| `Float64` | 64-bit IEEE 754 | Double-precision float (default for float literals) |
| `Bool` | 1 byte | Values `true` and `false` |
| `Char` | 1 byte | Single character literal, e.g. `'A'`, `'\n'`, `'\0'` |
| `String` | Managed text | UTF-8 text; 0-based indexing `s[i]` yields `Char`; `.AsBytes()` gives `ReadOnlySpan<UInt8>` |
| `CStr` | Null-terminated C pointer | 0-based indexing; explicit conversion in hosted code via `CStrToString(cs)` and `StringAsCStr(borrow s)` |

---

## 3. Numeric Literals

| Format | Examples |
| :--- | :--- |
| Decimal | `42`, `100_000`, `-17` |
| Hexadecimal | `$FF`, `0xFF`, `0xDEAD_BEEF` |
| Binary | `%1010`, `0b1010_0101` |
| Floating-point | `3.14`, `0.5`, `1.0e-6` |

Underscores (`_`) may be placed inside numeric literals as visual separators.

---

## 4. Enums, Subranges & Nominal Distinct Types

### Enumerations & Tagged Unions (ADTs)

```delsafe
module types_enum_demo;

type
    Color = enum
        Red,
        Green,
        Blue
    end enum;

    DayOfMonth = 1..31;
    UserId = distinct Int32;
    OrderId = distinct Int32;

program Main;
var
    paint: Color;
    day: DayOfMonth;
    uid: UserId;
    oid: OrderId;
    rawId: Int32;
begin
    paint := Color.Green;
    day := 15;
    uid := UserId(42);
    oid := OrderId(99);
    rawId := uid as Int32;

    Assert(paint = Color.Green);
    Assert((day = 15) and (rawId = 42) and ((oid as Int32) = 99));
    PrintLn("Enum, subrange, and distinct types OK.");
end types_enum_demo.
```

- **Subranges** (`1..31`, `'a'..'z'`) restrict valid values; the compiler and optional `delsafec verify` (Z3/cvc5) check subrange bounds.
- **`distinct type`** (`UserId = distinct Int32;`) creates a new nominal type incompatible with `Int32` and other distinct types like `OrderId`. Convert explicitly with `UserId(42)` or `uid as Int32`.

---

## 5. Tuples, `Option<T>` & `Result<T, E>`

- **Tuples:** fixed heterogeneous groups `(Int32, String)`. Access elements with `.0`, `.1`, or destructure with `let (id, name) := pair;`.
- **`Option<T>`:** represents an optional value — `Some(v)` or `None`. Check with `.is_some`, `.is_none`, `.value`, or `match`.
- **`Result<T, E>`:** represents success or failure — `Ok(v)` or `Err(e)`. Propagate errors concisely with postfix `?` or prefix `try`.

```delsafe
module tuple_monad_demo;

function ParseAge(raw: Int32) return Result<Int32, String> is
begin
    if raw < 0 then
        return Err("age cannot be negative");
    end if;
    return Ok(raw);
end ParseAge;

program Main;
var
    pair: (Int32, String);
    maybeCount: Option<Int32>;
    ageRes: Result<Int32, String>;
begin
    pair := (7, "DelSafe");
    let (id, title) := pair;
    maybeCount := Some(id);
    ageRes := ParseAge(25);

    Assert((pair.0 = 7) and (title = "DelSafe"));
    Assert(maybeCount.is_some and (maybeCount.value = 7));
    Assert(ageRes.is_ok and (ageRes.value = 25));
    PrintLn("Tuples, Option, and Result OK.");
end tuple_monad_demo.
```

---

## 6. Explicit Casts & Overflow Arithmetic

Use `expr as TargetType` for explicit conversions (e.g., `count as Float64`, `byteVal as Int32`, `addr as Pointer`).

With `--overflow-checks=on`, integer `+`, `-`, `*` trap on overflow. When you need explicit overflow semantics, use the built-in helpers:

- **Wrapping:** `WrappingAdd(a, b)`, `WrappingSub(a, b)`, `WrappingMul(a, b)`
- **Checked (returns `Option<T>`):** `CheckedAdd(a, b)`, `CheckedSub(a, b)`, `CheckedMul(a, b)`
- **Saturating:** `SaturatingAdd(a, b)`, `SaturatingSub(a, b)`, `SaturatingMul(a, b)`

---

## See Also

- [07. Arrays, Matrices, and Spans](07_ARRAYS_MATRICES_AND_SPANS.md)
- [08. Sets and Maps](08_SETS_AND_MAPS.md)
- [09. Records, Unions, and Traits](09_RECORDS_UNIONS_AND_TRAITS.md)
