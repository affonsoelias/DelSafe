# 02. Constants and Variables

DelSafe distinguishes between compile-time constants (`const`), immutable runtime bindings (`let`), and mutable variables (`var`).

---

## 1. Compile-Time Constants (`const`)

Constants are declared in a `const` section at module level (or inside `interface` / `implementation` of a unit). Types may be inferred or specified explicitly.

```delsafe
module constants_and_vars_demo;

const
    MAX_ITEMS = 100;
    TAX_RATE: Float64 = 0.08;
    APP_TITLE = "DelSafe App";

program Main;
var
    count: Int32;
    total: Float64;
begin
    let basePrice := 50.0;
    count := 3;
    total := (basePrice * (count as Float64)) * (1.0 + TAX_RATE);
    PrintLn($"App: {APP_TITLE}, max={MAX_ITEMS}, total={total}");
end constants_and_vars_demo.
```

- Constants cannot be reassigned.
- In library units, constants declared in `interface` are public to importers; constants in `implementation` are private to the unit.

---

## 2. Mutable (`var`) vs. Immutable (`let`)

| Keyword | Mutability | Typical Place | Type Annotation |
| :--- | :--- | :--- | :--- |
| `var` | Mutable | Header `var` section or inline inside `begin ... end` | Required when uninitialized; optional with `:=` |
| `let` | Immutable | Inline inside `begin ... end` (or `match` / `if` blocks) | Optional (inferred from initializer) |

- Inside a routine's header `var` section, you can group variables of the same type:
  ```delsafe
  var
      x, y: Int32;
      labelText: String;
  ```
- Inside any `begin ... end`, `if`, or loop body, you can declare inline `var` or `let`:
  ```delsafe
  var running := 0;
  let step := 5;
  running += step;
  ```

---

## 3. Definite Initialization (`E0381`)

DelSafe guarantees you can never read an uninitialized local variable. Every variable must be assigned on **all** control-flow paths before it is read; otherwise compilation fails with **`E0381`**.

Use `Default(T)` to zero-initialize any scalar, record, or fixed-size array (`Default(array[N] of T)`):

```delsafe
module definite_init_demo;

program Main;
var
    buf: array[8] of UInt8;
    score: Int32;
    flag: Bool;
begin
    buf := Default(array[8] of UInt8);
    score := Default(Int32);
    flag := Default(Bool);
    Assert((buf[0] = 0) and (score = 0) and (not flag));
    PrintLn("Defaults initialized safely.");
end definite_init_demo.
```

- Scalar defaults: `0` for integers, `0.0` for floats, `false` for `Bool`, `""` for `String`, `nil` for pointers.
- `delsafec fix` can automatically insert `:= Default(...)` for `E0381` diagnostics.
- Variables passed as `out` arguments are treated as initialized after the call returns.
- For large unmanaged, non-`Drop` buffers (such as 4 KB kernel pages or DMA buffers) that you overwrite completely before reading, opt in explicitly with **`@uninit`** on a mutable `var` (never allowed on `let`, with an initializer, or on managed/`Drop` types):
  ```delsafe
  @uninit var pageBuf: array[4096] of UInt8;
  ```

---

## 4. Scope & Shadowing

- Module-level `var` and `const` declarations are visible throughout the module (or exported if placed in a unit's `interface`).
- Inline `let` / `var` declarations inside an `if`, `for`, `while`, or `repeat` block are scoped strictly to that block.
- Inner scopes must not introduce case-only collisions with outer types or variables (`E0428`):
  - **Invalid:** `var user: User;` (collides with type `User` in Free Pascal).
  - **Valid:** `var currentUser: User;`.

```delsafe
module scope_demo;

program Main;
var
    total: Int32;
begin
    total := 10;
    if total > 5 then
        let bonus := 3; // visible only inside this `if` block
        total += bonus;
    end if;

    for i := 1 to 3 do
        let doubled := i * 2; // visible only inside this `for` block
        total += doubled;
    end for;

    Assert(total = 25);
    PrintLn($"Scope demo passed: total={total}");
end scope_demo.
```

---

## See Also

- [03. Data Types](03_DATA_TYPES.md)
- [12. Memory Management](12_MEMORY_MANAGEMENT.md)
