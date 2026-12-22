# Chapter 14: Systems Programming & Bare-Metal Kernels (`--freestanding`)

> **In Simple Words:** Most programs run *inside* Windows, Linux, or macOS — which handle files, memory allocation, threads, and crashes for you. When you write an operating system kernel, bootloader, or hardware driver, **there is no OS underneath you**. This chapter shows how DelSafe's `--freestanding` mode lets you control every bit in memory and hardware registers safely, using the exact same patterns that power **Kernel Safira**.

---

## 1. Hosted vs. Freestanding (`--freestanding`)

When you pass `--freestanding` (or set `"profile": "freestanding"` in `delsafe.json`), `delsafec` removes all OS/libc/heap assumptions:

| Available in `--freestanding` | Forbidden in `--freestanding` (`E0950`) |
| :--- | :--- |
| Scalars (`UInt8`..`UInt64`, `Int8`..`Int64`, `Bool`, `Char`) | Managed heap `String` concatenation/literals |
| `CStr` (raw zero-terminated string pointer) | Dynamic `array of T` (`SetLength`, `Push`) |
| Fixed arrays (`array[N] of T`), `Span<T>`, `ReadOnlySpan<T>` | `map[K]V`, `Box<T>`, capturing closures `fn(...)` |
| `packed record`, typed bitfields, `union`, `enum` | `spawn` / `async` / `Channel<T>` / OS `std/fs`, `std/net` |
| `defer`, `out` parameters, `Bool` / `enum` status codes | `Result<T, E>` (`Ok`/`Err`), `try ... except` / `raise` |
| `unsafe`, `^T`, `PtrFromAddr<T>`, `VolatileRead/Write`, `asm` | Module-level runtime var initializers |

> **Tip:** Both `--target=pascal` (clean `.pas` unit without host RTL) and `--target=c` (zero-libc `.h`/`.c` unit compiled with `-ffreestanding -masm=intel`) work seamlessly in `--freestanding` mode.

---

## 2. Zero-Copy Views (`Span<T>` & `ReadOnlySpan<T>`)

In kernel code, copying buffers wastes precious CPU time and requires an allocator. Instead, pass a non-owning **`Span<T>`** (mutable window) or **`ReadOnlySpan<T>`** (immutable window):

```delsafe
function Checksum(bytes: ReadOnlySpan<UInt8>) return UInt32 is
var
    sum: UInt32 := 0;
    b: UInt8;
begin
    for b in bytes do
        sum := WrappingAdd(sum, b as UInt32);
    end for;
    return sum;
end Checksum;
```

- `arr.AsSpan()` creates a mutable `Span<T>` over a fixed or dynamic array.
- `arr.AsReadOnlySpan()` (or implicitly passing `Span<T>`) creates a `ReadOnlySpan<T>` (`E0384` if you try to write to `bytes[0]`).
- `SpanFromPtr<T>(ptr, count)` wraps a raw hardware memory address into a bounds-checked `Span<T>` inside `unsafe`.

---

## 3. Hardware-Exact Memory Layouts: `packed record`, Bitfields & `union`

Hardware specifications (like x86_64 Page Table Entries, GDT descriptors, and device control registers) pack multiple flags and numbers into exact bit ranges of 8, 16, 32, or 64 bits.

### Manual Masks vs. Declarative Typed Bitfields (`packed record`)
Instead of fragile manual shifts (`(val shr 12) and $FFFFFFFFFF`), DelSafe lets you declare **typed bitfields** directly inside `packed record`:

```delsafe
type
    // 64-bit x86_64 Page Table Entry (total: 1+1+1+9+40+11+1 = 64 bits = 8 bytes)
    PageEntry64 = packed record
        present: Bool : 1;
        writable: Bool : 1;
        user: Bool : 1;
        flags: UInt64 : 9;
        pfn: UInt64 : 40;
        avail: UInt64 : 11;
        nx: Bool : 1;
    end record;

    // Overlay the bitfields with a raw 64-bit integer using a union
    PageEntryRaw = union
        bits: PageEntry64;
        raw: UInt64;
    end union;
```

**Compile-Time Safety Guarantees (`E0967`):**
- Bitfields are allowed **only** inside `packed record` (never in regular `record` or directly inside `union`).
- Supported bitfield base types are `Bool` (`: 1`) and unsigned fixed-width integers (`UInt8`, `UInt16`, `UInt32`, `UInt64`; widths `1..61` or `64` for `UInt64`).
- Total bit width **must be an exact multiple of 8 bits** (so add explicit `_reserved: UInt8 : <n>;` fields for unused hardware bits).
- Both Free Pascal (`bitpacked record`) and C99 (`DELSAFE_BITPACKED`) pack fields **LSB-first bit-for-bit identically**.
- Taking `@rec.bitfield`, `OffsetOf`, or passing a bitfield by `mut borrow` / `out` is rejected (`E0967`), and constant overflow (e.g. assigning `8` to a `3`-bit field) is caught at compile time.
- Reading fields out of a `union` requires an explicit `unsafe ... end unsafe;` block.

### Controlling Alignment & Linker Sections
Use `@align(N)` and `@section("...")` when hardware requires aligned tables (IDT, GDT, DMA rings) or special bootloader headers:

```delsafe
const
    @section(".multiboot")
    @align(4)
    MULTIBOOT_MAGIC: UInt32 = $1BADB002;
```

Use `SizeOf(T)`, `AlignOf<T>()`, and `OffsetOf(Rec, field)` to verify layout invariants statically or in `contract` checks.

> **Backend alignment note (Free Pascal vs. C99):** Free Pascal 3.2.2 internally caps global `.bss`/`.data` alignment (`$CODEALIGN VARMIN`) at **16 bytes** (`2^4`) and warns if `@align(N > 16)` (such as `@align(4096)`) is placed on a global variable. Pass **`--emit-sections-asm`** to `delsafec emit pascal --unit --freestanding` to emit a companion `<module>_sections.s` ELF/GAS file with exact `.section`, `.balign`, and `.zero` directives referenced via `external name` (zero warnings!), or build with `--target=c` where `_Alignas(N)` / `__attribute__((aligned(N)))` honors arbitrary powers of two natively.

### Zero-Overhead Uninitialized Buffers (`@uninit`, Phase 90.3)
For large unmanaged, non-`Drop` kernel/DMA buffers (such as 4 KB pages) that you overwrite completely before reading, opt in explicitly with **`@uninit`** on a mutable `var` declaration to suppress mandatory `E0381` zero-initialization:

```delsafe
@uninit var pageBuf: array[4096] of UInt8;
```

`@uninit` is rejected on `let`, with initializers (`:=`), and on managed/`Drop` types (`String`, `Box<T>`, dynamic arrays, `map[...]`, `Option<T>`, `Result<T, E>`).

---

## 4. `unsafe`, MMIO, Inline Assembly & Atomics

When you genuinely must talk to raw addresses or CPU instructions, isolate the sharp edges inside `unsafe ... end unsafe;`:

- **Memory-Mapped I/O (MMIO):** Always use `VolatileRead<T>(ptr)` and `VolatileWrite<T>(ptr, value)` so compiler optimizations never eliminate hardware register accesses.
- **Port I/O & Special Registers (`asm ... end asm;`):** Write clean pure Intel-syntax assembly (`mov dx, port`, `rdmsr`, `wrmsr`, `rdtsc`, `pushfq`/`popfq`, `lock xchg`, `dword ptr [ptr]`), emitted identically for FPC and Clang/GCC (`-masm=intel`) with automatic implicit clobbers (keeping `cpuid` and complex stubs in external `.s` files linked via `extern asm`).
- **Low-level Atomics & Fences:** Inside `unsafe`, use `AtomicLoad<T>`, `AtomicStore<T>`, `AtomicFetchAdd<T>`, `AtomicCompareExchange<T>`, plus safe barriers `MemoryFence()`, `ReadFence()`, `WriteFence()`, and `CpuRelax()` for spinlocks.
- **Linker / Interrupt Helpers:** Mark trap handlers or halt loops with `@noreturn`, and bare entry stubs with `@naked`.

---

## 5. Complete Commented Bare-Metal Example (`pte_demo.dels`)

This standalone `--freestanding` unit compiles cleanly on **both** `--target=pascal` and `--target=c`:

```delsafe
module pte_demo;

interface

type
    PageEntry64 = packed record
        present: Bool : 1;
        writable: Bool : 1;
        user: Bool : 1;
        flags: UInt64 : 9;
        pfn: UInt64 : 40;
        avail: UInt64 : 11;
        nx: Bool : 1;
    end record;

    PageEntryRaw = union
        bits: PageEntry64;
        raw: UInt64;
    end union;

function MapKernelPage(phys_addr: UInt64; vga_row: Span<UInt16>; idx: Int32; out out_pte: UInt64) return Bool;

implementation

procedure ReleaseTempLock(mut borrow locked: Bool) is
begin
    locked := false;
end ReleaseTempLock;

function MapKernelPage(phys_addr: UInt64; vga_row: Span<UInt16>; idx: Int32; out out_pte: UInt64) return Bool is
var
    lock_held: Bool := true;
    entry: PageEntryRaw;
begin
    // Guaranteed LIFO cleanup on every return path (error or success)
    defer ReleaseTempLock(mut borrow lock_held);

    // Reject invalid VGA column before writing anything
    if (idx < 0) or (idx >= vga_row.len) then
        out_pte := 0;
        return false;
    end if;

    // Build an executable-disabled kernel RW page entry declaratively
    entry.raw := 0;
    entry.bits := PageEntry64(true, true, false, 0, phys_addr shr 12, 0, true);

    vga_row[idx] := $0F4B; // White 'K' on black background

    unsafe
        MemoryFence();
        out_pte := entry.raw;
    end unsafe;
    return true;
end MapKernelPage;

end pte_demo.
```

Build this bare-metal unit for either backend:

```bash
delsafec emit pascal pte_demo.dels --unit --freestanding --out-dir=build_pas
delsafec emit c pte_demo.dels --unit --freestanding --out-dir=build_c
```

> **Optional formal proof tip:** If you have **Z3** or **cvc5** installed (check with `delsafec --doctor`), you can mathematically prove `contract require` / `contract ensure` invariants, subrange bounds, and arithmetic safety on critical freestanding routines (like page allocators or index math) with `delsafec verify my_kernel_unit.dels --freestanding`.

---

## 6. Hands-On Exercise

1. Add a `CtrlReg8` `packed record` (1 byte = 8 bits) representing a fictional UART control register with `enable: Bool : 1`, `baud_div: UInt8 : 3`, `parity: UInt8 : 2`, and `_reserved: UInt8 : 2`.
2. Intentionally remove `_reserved` (making 6 bits total) and compile to watch `E0967` explain why padding bits are required.
3. Put `_reserved` back, wrap `CtrlReg8` in a `union`, and assert `SizeOf(CtrlReg8) = 1`.

---

## Where to Next?
- Review hardware/FFI guarantees in the **[ABI & Stability Policy](../technical/ABI_AND_STABILITY.md)**.
- Explore the **[Concurrency & Low-Level Reference](../technical/CONCURRENCY_AND_LOW_LEVEL.md)**.
