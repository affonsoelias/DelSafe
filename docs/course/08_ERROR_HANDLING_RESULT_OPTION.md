# Chapter 08: Safe Error Handling with Result & Option

> **In Simple Words:** Instead of letting missing values silently turn into `nil` crashes, DelSafe uses **two explicit boxes**: `Option<T>` ("maybe there is a value inside, maybe `None`") and `Result<T, E>` ("either `Ok(value)` or `Err(reason)`"). Even better: `@must_use` makes sure you don't forget to check a `Result`, and `errdefer` cleans up resources **only** when something fails!

Tony Hoare, the inventor of the null pointer reference in 1965, famously referred to it as his *"billion-dollar mistake"*.

In safe DelSafe code, **regular variables and records cannot be null** (raw pointers `^T` and `nil` are strictly isolated inside `unsafe ... end unsafe;` blocks). Instead, optional values and recoverable errors are modeled explicitly using **`Option<T>`** and **`Result<T, E>`**.

---

## 1. Optional Values: `Option<T>`

An `Option` represents a value that may or may not be present:

```delsafe
module option_demo;

type
    IntLookup = enum
        Missing,
        Found(index: Int32)
    end enum;

function FindUserIndex(name: String) return IntLookup is
begin
    if name = "Alice" then
        return IntLookup.Found(0);
    else if name = "Bob" then
        return IntLookup.Found(1);
    else
        return IntLookup.Missing;
    end if;
end FindUserIndex;

program Main;
var
    search: IntLookup;
begin
    search := FindUserIndex("Charlie");

    match search do
        case IntLookup.Found(let idx):
            PrintLn("User found at index: " + IntToStr(idx));
        case IntLookup.Missing:
            PrintLn("User does not exist in registry.");
    end match;
end option_demo.
```

Because `IntLookup` must be unpacked with `match`, it is **impossible** to forget to check for absence and crash at runtime.

---

## 2. Recoverable Errors: `Result<T, E>`

When an operation can fail with an error cause, use `Result`:

- **`Ok(value)`:** Success with the returned computation.
- **`Err(error_code)`:** Failure with an error message or error type.

```delsafe
module result_demo;

type
    MathOutcome = enum
        Success(value: Int32),
        Failure(msg: String)
    end enum;

function SafeDivide(a, b: Int32) return MathOutcome is
begin
    if b = 0 then
        return MathOutcome.Failure("Division by zero error!");
    end if;
    return MathOutcome.Success(a div b);
end SafeDivide;

program Main;
var
    res: MathOutcome;
begin
    res := SafeDivide(100, 4);
    match res do
        case MathOutcome.Success(let val):
            PrintLn("Division succeeded: " + IntToStr(val));
        case MathOutcome.Failure(let msg):
            PrintLn("Operation failed: " + msg);
    end match;

    res := SafeDivide(100, 0);
    match res do
        case MathOutcome.Success(let val):
            PrintLn("Division succeeded: " + IntToStr(val));
        case MathOutcome.Failure(let msg):
            PrintLn("Handled gracefully: " + msg);
    end match;
end result_demo.
```

---

## 3. Built-In Generic `Option<T>`, `Result<T, E>`, and Error Propagation (`?` / `try`)

In addition to custom payload enums, DelSafe includes built-in generic `Option<T>` and `Result<T, E>` types with `Some(v)` / `None`, `Ok(v)` / `Err(e)`, field accessors (`.is_some`, `.is_none`, `.is_ok`, `.is_err`, `.value`, `.error`), and `?` / `try <expr>` early-return propagation:

```delsafe
function ParsePositive(x: Int32) return Result<Int32, String> is
begin
    if x <= 0 then
        return Err("value must be positive");
    end if;
    return Ok(x);
end ParsePositive;

function SumPositives(a, b: Int32) return Result<Int32, String> is
begin
    let va := ParsePositive(a)?;
    let vb := try ParsePositive(b);
    return Ok(va + vb);
end SumPositives;
```

You can inspect `Option<T>` and `Result<T, E>` either via exhaustive `match` (`case Some(let v):`, `case Ok(let v):`, `case Err(let msg):`) or via `.is_some` / `.is_ok` checks.

---

## 3.5 `@must_use` (`E0966`) and Error-Path Cleanup (`errdefer`, `E0968`)

1. **No Forgotten Errors (`@must_use` / `E0966`):** `Result<T, E>`, `Task<T>`, and any custom routine or record marked `@must_use` cannot be silently discarded as a bare statement. Either store/inspect the result (`let r := TrySave();`), propagate with `?`, or intentionally ignore it with `_ := TrySave();`.
2. **Error-Only Cleanup (`errdefer <stmt>;`):** While `defer` runs on *every* exit, **`errdefer`** runs in LIFO order **only** if the routine exits through `Err(...)`, `None`, a failed `?` propagation, or `raise` — and is skipped completely when returning `Ok(...)`, `Some(...)`, or reaching the normal end of a function:

```delsafe
function WriteReport(path: String) return Result<Int32, String> is
begin
    // Runs on EVERY exit (success or error)
    defer PrintLn("Leaving WriteReport");
    // Runs ONLY if we return Err(...) or fail via `?`
    errdefer DeleteFile(path);

    let step := ValidateHeader()?; // If this fails, DeleteFile runs, then PrintLn!
    return Ok(step);               // On Ok, DeleteFile is skipped!
end WriteReport;
```

*(Note: Keep `errdefer` statements focused on cleanup — returning or using `?` inside `errdefer` is rejected with `E0968`.)*

---

## 4. Advantages Over Traditional Exceptions

1. **Zero Hidden Control Flow:** Functions declare their failure possibilities in their return type signatures. Callers can never be surprised by uncaught exceptions crashing the process.
2. **Deterministic RAII Cleanup:** Stack frames unwind safely through regular return values; destructors (`Drop` and `defer`) run deterministically without exception table lookups.
3. **Compiler Verification:** The exhaustive `match` ensures that every error path is accounted for.

---

## 5. Summary & Hands-On Exercise
1. `Option<T>` eliminates null-pointer crashes in safe code.
2. `Result<T, E>` makes error states an explicit, verifiable part of function signatures, `@must_use` (`E0966`) prevents ignoring them, and `?` / `try` propagate failures cleanly.
3. Combine `defer` (always runs) with `errdefer` (runs only on error exits) for leak-free cleanup.
4. Combine both with `match` for rock-solid fault tolerance.

**Exercise:** Write a function `LoadStep(fail_now: Bool) return Result<Int32, String>` containing `defer PrintLn("always");` and `errdefer PrintLn("rollback");`. Call it with `true` and `false` to watch `errdefer` skip on `Ok` and trigger on `Err`.

➡️ **Next:** **[Chapter 09: Async/Await & Concurrency](09_ASYNC_AWAIT_AND_CONCURRENCY.md)**
