# 14. Error Handling

DelSafe avoids silent null-pointer crashes by modeling missing values and recoverable errors explicitly with `Option<T>` and `Result<T, E>`, backed by `?` / `try` propagation, `@must_use` enforcement (`E0966`), and deterministic cleanup (`defer` / `errdefer`).

---

## 1. `Option<T>` vs. `Result<T, E>`

| Type | Constructors | Fields | When to Use |
| :--- | :--- | :--- | :--- |
| `Option<T>` | `Some(v)` / `None` | `.is_some`, `.is_none`, `.value` | A value may simply be absent (no error message needed) |
| `Result<T, E>` | `Ok(v)` / `Err(e)` | `.is_ok`, `.is_err`, `.value`, `.error` | An operation can fail with a reason or error code |

- Always unpack safely via exhaustive `match` (using `case Some(let v):`, `case Ok(let v):`, `case Err(let e):`) or check `.is_some` / `.is_ok` first.
- `Result<T, E>` and `Task<T>` are implicitly `@must_use` — ignoring the return triggers **`E0966`** unless explicitly discarded with `_ := Call();`.

---

## 2. Early-Return Propagation (`?` and `try expr`)

- Postfix `expr?` or prefix `try expr` unwraps `Ok(v)` / `Some(v)` and immediately returns `Err(e)` / `None` from the enclosing routine when it fails.

---

## 3. `defer` vs. `errdefer` (`E0968`)

- **`defer <stmt>;`** runs unconditionally in LIFO order when the enclosing routine exits.
- **`errdefer <stmt>;`** runs in LIFO order **only** when the routine exits via `Err(...)`, `None`, `?`, or `raise` (skipped on `Ok(...)` / `Some(...)` / normal return).
- Neither `defer` nor `errdefer` may contain `return`, `?`, or escaping `break`/`continue` (`E0968`).

---

## 4. Structured Exceptions (`try ... except ... end try;`)

When catching runtime exceptions (`raise`), wrap code in `try ... except ... end try;`.

---

## 5. Complete Example

```delsafe
module error_handling_demo;

var
    g_trace: String;

function ParsePositive(n: Int32) return Result<Int32, String> is
begin
    defer g_trace += "always;";
    errdefer g_trace += "err;";
    if n <= 0 then
        return Err("must be positive");
    end if;
    return Ok(n);
end ParsePositive;

function SumTwoPositives(a, b: Int32) return Result<Int32, String> is
begin
    let va := ParsePositive(a)?;
    let vb := try ParsePositive(b);
    return Ok(va + vb);
end SumTwoPositives;

function FindEven(n: Int32) return Option<Int32> is
begin
    if (n mod 2) = 0 then
        return Some(n);
    end if;
    return None;
end FindEven;

program Main;
var
    okRes, errRes: Result<Int32, String>;
    optVal: Option<Int32>;
begin
    g_trace := "";
    okRes := SumTwoPositives(4, 6);
    Assert(okRes.is_ok and (okRes.value = 10) and (g_trace = "always;always;"));

    g_trace := "";
    errRes := SumTwoPositives(4, -1);
    Assert(errRes.is_err and (errRes.error = "must be positive") and (g_trace = "always;err;always;"));

    optVal := FindEven(8);
    match optVal do
        case Some(let v):
            Assert(v = 8);
        case None:
            Assert(false);
    end match;

    PrintLn("Error handling demo passed.");
end error_handling_demo.
```

---

## See Also

- [05. Decision Making](05_DECISION_MAKING.md)
- [12. Memory Management](12_MEMORY_MANAGEMENT.md)
- [Chapter 08: Safe Error Handling](../course/08_ERROR_HANDLING_RESULT_OPTION.md)
