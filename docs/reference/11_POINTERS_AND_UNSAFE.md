# 11. Pointers and Unsafe

Safe DelSafe code relies on values, `borrow` / `mut borrow`, `Span<T>`, and `Box<T>`. Prefer those safe tools whenever you can — reach for raw pointers (`^T`, `Pointer`) and `unsafe` only when interfacing with C libraries, hardware registers (MMIO), or OS kernels.

---

## 1. Pointer Types & Operations

| Syntax | Meaning |
| :--- | :--- |
| `^T` | Typed raw pointer to `T` (e.g., `^Int32`, `^UInt16`) |
| `Pointer` | Untyped raw pointer (equivalent to C `void*`) |
| `nil` | Null pointer constant |
| `@varName` | Address of variable `varName` |
| `@FuncName` | Address of function or procedure |
| `ptr^` | Dereference pointer (read/write inside `unsafe`) |
| `ptr[i]` | Pointer indexing (inside `unsafe`) |
| `PtrFromAddr<T>(addr)` | Create typed pointer `^T` from integer address `USize` (inside `unsafe`) |
| `AddrOf(ptr)` | Convert pointer to integer address `USize` |
| `VolatileRead<T>(ptr)` | Uncached hardware/MMIO read (inside `unsafe`) |
| `VolatileWrite<T>(ptr, val)` | Uncached hardware/MMIO write (inside `unsafe`) |

---

## 2. Layout Intrinsics

- `SizeOf(T)` / `SizeOf<T>()` — size in bytes.
- `AlignOf(T)` / `AlignOf<T>()` — alignment requirement in bytes.
- `OffsetOf(RecType, fieldName)` — byte offset of a field within a record.

---

## 3. What Requires `unsafe ... end unsafe;`

The compiler enforces `unsafe` blocks for:
- Dereferencing or indexing raw pointers (`p^`, `p[i]`)
- `PtrFromAddr<T>(addr)` and `SpanFromPtr<T>(ptr, len)`
- `VolatileRead<T>` / `VolatileWrite<T>`
- Freestanding atomic intrinsics (`AtomicLoad<T>`, `AtomicStore<T>`, `AtomicExchange<T>`, `AtomicFetchAdd<T>`, `AtomicFetchSub<T>`, `AtomicCompareExchange<T>`)
- Reading fields of a `union` / `packed union`

---

## 4. Complete Example

```delsafe
module pointers_unsafe_demo;

type
    Pair = packed record
        lo: UInt16;
        hi: UInt16;
    end record;

program Main;
var
    value: Int32;
    ptr: ^Int32;
    prev: Int32;
    arr: array[4] of UInt16;
    uptr: ^UInt16;
    readBack: UInt16;
begin
    value := 100;
    ptr := nil;

    unsafe
        ptr := @value;
        prev := ptr^;
        ptr^ := 250;
    end unsafe;

    Assert((prev = 100) and (value = 250) and (ptr <> nil));

    // PtrFromAddr + pointer indexing + untyped Pointer + VolatileRead/Write
    arr := Default(array[4] of UInt16);
    var untyped: Pointer;
    unsafe
        uptr := PtrFromAddr<UInt16>(AddrOf(@arr));
        untyped := @arr;
        VolatileWrite<UInt16>(uptr, $1234);
        uptr[1] := $5678;
        readBack := VolatileRead<UInt16>(uptr);
    end unsafe;

    Assert((readBack = $1234) and (arr[0] = $1234) and (arr[1] = $5678) and (untyped <> nil));
    Assert((SizeOf(Pair) = 4) and (OffsetOf(Pair, hi) = 2));

    PrintLn("Pointers and unsafe demo passed.");
end pointers_unsafe_demo.
```

---

## 5. Pure Intel Inline Assembly (`asm ... end asm;`) & `extern asm`

DelSafe keeps `asm ... end asm;` strictly **pure Intel assembly** — high-level control flow (`if`, `for`, expressions) belongs in DelSafe code outside the `asm` block.

- **Free Pascal backend:** emits `{$ASMMODE INTEL}` with native `asm ... end;`.
- **C99 freestanding backend (`--freestanding`, `-masm=intel`):** binds in-scope parameters/locals to `%[var]` operands, converts `$HEX` to `0xHEX`, protects addressing keywords outside brackets (`dword ptr [ptr]`), supports optional `lock` prefixes, and infers register/`"cc"`/`"memory"` clobbers across a safe x86_64 allowlist (`mov`, `in`, `out`, `cli`, `sti`, `hlt`, `invlpg`, `lgdt`, `lidt`, `rdmsr`, `wrmsr`, `rdtsc`, `pushfq`/`popfq`, `bt`/`bts`/`btr`/`btc`, `bsf`/`bsr`, `cmpxchg`, `movsxd`, `mul`/`div`/`idiv`, etc.).
- **External assembly (`.s` files):** for instructions outside the allowlist (such as `cpuid`) or multi-page ISR stubs, declare `extern asm "sym_name" procedure MyStub;`.
