# 12. Memory Management

DelSafe achieves deterministic, **zero-GC** memory safety at compile time through affine ownership, borrowing, definite initialization, provenance tracking, RAII (`Drop`), and scoped cleanup (`defer` / `errdefer`).

---

## 1. Stack vs. Heap

- **Stack (default):** scalars, fixed arrays (`array[N] of T`), tuples, and `record` values live directly on the stack with zero allocator overhead.
- **Heap (explicit):** `Box<T>` (`Box(value)`) allocates a single owned value on the heap and frees it automatically when the owning binding leaves scope. Dynamic arrays (`array of T`), `String`, and `map[K]V` also manage their backing buffers automatically without a garbage collector.

---

## 2. Ownership & Move Semantics (`E0382`)

- Every non-`Copy` owned value has a single owner at any point in time.
- Passing an owned value by `take` (or assigning a `Box<T>` to another owner) **moves** ownership.
- Using a moved variable afterward fails compilation with **`E0382`**.
- Moving an owned value inside a loop without reassigning it also fails with **`E0382`**.

---

## 3. Borrowing & Disjoint Fields

- `borrow x: T` creates an immutable (shared) reference — many readers may exist at once.
- `mut borrow x: T` creates an exclusive mutable reference — no other borrow may overlap while it is active.
- **Disjoint field borrows:** borrowing `mut borrow rec.a` and `borrow rec.b` simultaneously is allowed because the fields do not overlap.
- **Provenance (`E0310`):** returning or storing a `Span<T>`, `ReadOnlySpan<T>`, or reference that could outlive its backing local variable is rejected with **`E0310`**.

---

## 4. Definite Initialization (`E0381`) & `@uninit`

Every variable must be assigned on all execution paths before it is read (`E0381`). Use `Default(T)` or `out` parameters to initialize cleanly. For large unmanaged, non-`Drop` buffers overwritten in a loop (e.g., DMA or 4 KB kernel pages), opt in explicitly with **`@uninit`** on a mutable `var`:

```delsafe
@uninit var pageBuf: array[4096] of UInt8;
```

`@uninit` is disallowed on `let`, with initializers (`:=`), and on managed/`Drop` types (`String`, `Box<T>`, dynamic arrays, `map[...]`, `Option<T>`, `Result<T, E>`).

---

## 5. RAII (`Drop`), `defer` & `errdefer`

- Implement `trait Drop` (`procedure Drop(mut borrow self)`) to run deterministic cleanup when a value goes out of scope.
- **`defer <stmt>;`** runs unconditionally in LIFO order when the enclosing routine returns.
- **`errdefer <stmt>;`** runs in LIFO order **only** when the routine exits via `Err(...)`, `None`, `?`, or `raise` (cannot contain `return`, `?`, or escaping `break`/`continue`, guarded by `E0968`).

```delsafe
module memory_mgmt_demo;

type
    Counter = record
        count: Int32;
    end record;

    PointPair = record
        x: Int32;
        y: Int32;
    end record;

    TrackedResource = record
        id: Int32;
    end record;

var
    g_log: String;
    g_dropped: Int32;

impl Drop for TrackedResource
    procedure Drop(mut borrow self) is
    begin
        g_dropped += self.id;
    end Drop;
end impl;

procedure BumpXAndReadY(mut borrow xField: Int32; borrow yField: Int32) is
begin
    xField += yField;
end BumpXAndReadY;

function ProcessStep(shouldFail: Bool) return Result<Int32, String> is
begin
    defer g_log += "always;";
    errdefer g_log += "rollback;";
    if shouldFail then
        return Err("failed");
    end if;
    return Ok(42);
end ProcessStep;

procedure RunScopedDrop is
var
    res: TrackedResource;
begin
    res := TrackedResource(7);
    Assert(res.id = 7);
    // Drop runs automatically when `res` leaves scope
end RunScopedDrop;

program Main;
var
    boxed: Box<Counter>;
    okRes, errRes: Result<Int32, String>;
    pt: PointPair;
begin
    boxed := Box(Counter(99));
    Assert(boxed.count = 99);

    // Disjoint field borrows (mut borrow pt.x alongside borrow pt.y)
    pt := PointPair(10, 5);
    BumpXAndReadY(mut borrow pt.x, borrow pt.y);
    Assert(pt.x = 15);

    // Deterministic RAII Drop
    g_dropped := 0;
    RunScopedDrop();
    Assert(g_dropped = 7);

    // Ownership move illustration:
    // var moved := Box(Counter(1));
    // var owner2 := moved;   // ownership moves to `owner2`
    // PrintLn($"{moved.count}"); // ERROR E0382: use of moved value

    g_log := "";
    okRes := ProcessStep(false);
    Assert(okRes.is_ok and (g_log = "always;"));

    g_log := "";
    errRes := ProcessStep(true);
    Assert(errRes.is_err and (g_log = "rollback;always;"));

    PrintLn("Memory management demo passed.");
end memory_mgmt_demo.
```

---

## 6. `--freestanding` Memory Model

In bare-metal mode (`--freestanding` or `"profile": "freestanding"` in `delsafe.json`), there is no host libc or OS heap allocator. Programs rely on stack values, static/global arrays (`@align`, `@section`, `--emit-sections-asm` on FPC), `@uninit` buffers, `Span<T>`/`ReadOnlySpan<T>`, `packed record`/`union`, `VolatileRead`/`VolatileWrite`, and custom allocators built on raw pointers.

---

## See Also

- [Ownership & Borrowing Guide](../user-guide/OWNERSHIP_AND_BORROWING.md)
- [Static Memory Safety Specification](../technical/MEMORY_SAFETY.md)
- [11. Pointers and Unsafe](11_POINTERS_AND_UNSAFE.md)
