# DelSafe Syntax Cheatsheet (v0.7.0)

A concise, authoritative reference of DelSafe's modern syntax, mandatory typed closers, ownership rules, and low-level constructs. For full explanations, precedence tables, and compiler-verified examples of every core topic, see the **[Language Reference (`docs/reference/`)](../reference/README.md)**.

---

## 1. File Kinds: Executable Program vs. Reusable Unit

Every `.dels` file begins with `module <Name>;`, where `<Name>` must match the filename (`E0005` on mismatch, ignoring leading digits/underscores and case).

### Executable Module (`program Main;`)
- Entry point **must** be named `program Main;` (`E0002` otherwise).
- Must close with `end <ModuleName>.` (matching the `module <Name>;` declaration).

```delsafe
module hello;

import Math;

program Main;
var
    x: Int32;
begin
    x := 42;
    PrintLn($"Answer: {x}");
end hello.
```

### Reusable Library Module (Unit: `interface` / `implementation`)
Any module **without** `program Main;` **must** use the Object Pascal Unit layout:

```delsafe
module math_utils;

interface

const
    SCALE = 2;

type
    Point = record
        x: Int32;
        y: Int32;
    end record;

function Add(a, b: Int32) return Int32
contract
    require
        a >= 0;
        b >= 0;
    ensure
        result >= a;

implementation

var
    PrivateCounter: Int32;

function Add(a, b: Int32) return Int32 is
begin
    return a + b;
end Add;

initialization
    PrivateCounter := 0;

finalization
    PrivateCounter := 0;

end math_utils.
```

> **Unit & visibility rules:**
> - Library units (without `program Main;`) always require `interface` and `implementation`.
> - Items in `interface` are public by default (`private` is disallowed in `interface`).
> - Items in `implementation` are private by default (no need for redundant module-level `public`/`private`).
> - Use `public` / `private` inside `record` and `impl` blocks to encapsulate internal fields/methods (abbreviated `pub`/`priv` were removed).
> - Avoid case-only identifier collisions in the same scope/record/program block (`E0428`, for Free Pascal parity).
> - Contracts on `interface` routines are written only in `interface` (not repeated in `implementation`).

---

## 2. Mandatory Typed Block & Declaration Closers

DelSafe rejects anonymous `end;` blocks (`E0001`). Every construct closes with its explicit keyword or name:

| Construct | Opening | Mandatory Closing |
| :--- | :--- | :--- |
| Module / Unit | `module Foo;` | `end Foo.` |
| Function / Procedure | `function F(...) return T is` / `procedure P is` | `end F;` / `end P;` |
| Conditional | `if <cond> then ... [else if ... then] [else ...]` | `end if;` |
| While Loop | `while <cond> do` | `end while;` |
| For Loop | `for i := a to\|downto b do` / `for x in xs do` | `end for;` |
| Post-test Loop | `repeat` | `until <cond>;` |
| Pattern Match | `match <expr> do` (`:`, `if` guard, `;` in expr, `Some(let v)`) | `end match;` / `end match` (expr) |
| Record | `Name = [packed] record` | `end record;` |
| Union | `Name = [packed] union` | `end union;` |
| Enum / ADT | `Name = enum` | `end enum;` |
| Trait | `Name = trait` (or `trait Name`) | `end trait;` |
| Impl Block | `impl Type` / `impl Trait for Type` | `end impl;` |
| Exception Guard | `try ... except ...` | `end try;` |
| Unsafe Block | `unsafe` | `end unsafe;` |
| Inline Assembly | `asm` | `end asm;` |
| Multi-line Lambda | `fn(...) [return T] is [var ...] begin` | `end fn` |
| External Pascal Class | `@cfg(target = "pascal") extern pascal class T from "U"` | `end class;` |

---

## 3. Routines, Parameters, Ownership & Contracts

```delsafe
// Procedure (no return type; parentheses optional when parameterless)
procedure Reset is
begin
    PrintLn("Reset");
end Reset;

// Function (must specify `return <Type>`)
function SumPoints(borrow a, b: Point) return Int32 is
begin
    return a.x + a.y + b.x + b.y;
end SumPoints;

// Ownership parameter modes:
//   borrow x: T     -> immutable borrow (shared read)
//   mut borrow x: T -> exclusive mutable borrow
//   take x: T       -> move ownership (use after move => E0382)
```

---

## 4. Types, Literals & Collections

- **Integers:** `Int8`, `Int16`, `Int32`, `Int64`, `UInt8` (`Byte`), `UInt16` (`Word`), `UInt32`, `UInt64`, `USize`, `ISize`
- **C ABI Scalars & C-String Conversions:** `CChar`, `CShort`, `CInt`, `CUInt`, `CLong`, `CULong`; `CStrToString(cs)` / `StringAsCStr(borrow s)` (hosted explicit `CStr`/`String` boundary)
- **Floats / Bool / Text:** `Float32`, `Float64`, `Bool`, `Char` (`'\b'`, `'\n'`, `'\0'`, ...), `String` (`s[i]` is 0-based `Char`), `CStr` (null-terminated C string / `PChar`, 0-based indexing)
- **Numeric Literals:** `42`, `100_000`, `$FF` / `0xFF`, `%1010` / `0b1010`, `3.14`
- **Nominal Types (`distinct type`):** `UserId = distinct Int32;` (separate type from `Int32` and `OrderId`; explicit `UserId(42)` or `id as Int32` conversion)
- **Arrays, Views & Slices:** `array[5] of Int32`, `array[3, 3] of Float64`, `array of T`, `[10, 20, 30]`, `Span<T>` / `ReadOnlySpan<T>` (`SpanFromArray(a)` / `a.AsSpan()`, `AsReadOnlySpan(a)` / `a.AsReadOnlySpan()`, `str.AsBytes()`, `unsafe { SpanFromPtr<T>(ptr, len) }`, `SubSpan(s, off, len)` / `s.SubSpan(...)`, `s[i]`, `s.len`, `for x in s`)
- **Records, Bitfields, Copy-Update & Unions:** `Name = [packed] record ... end record;`, `record` copy-update (`let prod := dev with (host: "0.0.0.0", port: 443);`), declarative bitfields in `packed record` (`present: Bool : 1; pfn: UInt64 : 40;`), `Name = [packed] union ... end union;` (`@repr(C)`, `@repr(C, packed)`, `@packed`, direct writes safe, field reads require `unsafe`), `@align(N)`, `@section("...")`, `AlignOf(T)` / `AlignOf<T>()`, `OffsetOf(Rec, field)`
- **Maps:** `map[String]Int32`, `["alice": 100, "bob": 85]`, empty `[:]`
- **Sets & Subranges:** `set of Digit`, `1..31`, `[Read, Write]`, `x in mySet`
- **Tuples & Destructuring:** `(Int32, String)`, `pair.0`, `let (id, name) := pair;`
- **Monads, Error Propagation & Cleanup:** `Option<T>` (`Some(v)` / `None`), `Result<T, E>` (`Ok(v)` / `Err(e)`), `expr?`, `try expr`, `defer <stmt>;` (always runs LIFO), `errdefer <stmt>;` (runs LIFO only on `Err`/`None`/`?`/`raise`)
- **Routine Attributes, FFI & C-ABI Callbacks:** `@must_use` (`_ := Call();` to discard explicitly), `@noreturn`, `@naked` (`asm`-only body), `@link_name("c_sym")`, `export extern c` / `export stdcall`, `extern c ...(...; ...)` (C variadics), `import link "libfoo.a"`, `import pascal Unit as Alias;`, `extern pascal class Name from "Unit" ... end class;` (`E0701` if unguarded under C/Wasm), `extern c procedure(...)`, `extern c function(...) return T` (all function types and lambdas use `return T`, never `: T`)
- **Heap, Pointers, MMIO & Bit/Atomic Intrinsics:** `Box<T>` (`Box(v)`), `@uninit` (opt-in uninitialized mutable `var` buffers), `^T`, `@var`, `@func`, `nil`, `PtrFromAddr<T>(addr)`, `AddrOf(ptr)`, `VolatileRead<T>(ptr)`, `VolatileWrite<T>(ptr, val)`, `BitMask`/`BitTest`/`BitSet`/`BitClear`/`BitExtract`/`BitInsert`, freestanding `AtomicLoad<T>`/`AtomicStore<T>`/`AtomicExchange<T>`/`AtomicFetchAdd<T>`/`AtomicFetchSub<T>`/`AtomicCompareExchange<T>` (inside `unsafe`), safe `MemoryFence()`/`ReadFence()`/`WriteFence()`/`CompilerFence()`/`CpuRelax()`, `expr as Type`, `extern asm`, `--emit-sections-asm` (FPC companion `.s` sections)
- **Conditional Attributes (`@cfg`):** `@cfg(freestanding)`, `@cfg(hosted)`, `@cfg(profile = "freestanding")`, `@cfg(target = "pascal" | "c")`, `@cfg(linux | windows | macos | darwin)`, `@cfg(x86_64 | aarch64 | amd64 | arm64)`, `@cfg(target_os = "...")`, `@cfg(target_arch = "...")`, `@cfg(not(...))`
- **Linter Suppression (`@allow`):** `@allow(ptr-from-addr-style)` / `@allow(L007)`, `@allow(mixed-logical-precedence)` / `@allow(L008)`, or `@allow(all)` on modules, functions, or procedures
- **Optional Formal Contract Verification (`delsafec verify`):** Opt-in SMT proofs (`z3` or `cvc5`) over `contract require` / `contract ensure`, subranges, div-by-zero, and overflow checks: `delsafec verify file.dels [--solver=auto|z3|cvc5] [--emit-smt] [--json]` or `delsafec file.dels --verify` (check solver availability with `delsafec --doctor`)
- **Inline `if` Expression:** `let tag := if x > 0 then "pos" else "neg";`
- **Operators:** `div`, `mod`, `shl`, `shr`, `&`, `|` (pure integer bitwise, higher precedence than comparisons), `=`, `<>` (`!=`, `&&`, `||` are disallowed), `and` > `or` / `xor` > `implies` (`L008` warns on unparenthesized mixed `and`/`or`), `not`, `in`, `+=`, `-=`, `*=`, `/=`, `mod=`, `%=`, `&=`, `|=`, `^=`, `<<=`, `>>=`, `Inc(x)`, `Dec(x)` — full table in [04. Operators and Precedence](../reference/04_OPERATORS.md)

---

## 5. Lambdas, Concurrency & Low-Level Assembly

```delsafe
// 1. Lambdas & closures (=> for single-expr, mandatory `is` for block)
let addOne := fn(x: Int32) return Int32 => x + 1;
let blockFn := fn(x: Int32) return Int32 is
begin
    return x * 2;
end fn;

// 2. OS-thread Concurrency
async function Work(n: Int32) return Int32 is
begin
    yield;
    return n * n;
end Work;
// var t: Task<Int32> := spawn Work(6);
// var res: Int32 := await t;

// 3. Intel-Syntax Inline Assembly (identical on FPC & Clang/GCC -masm=intel)
procedure OutPortB(port: UInt16; val: UInt8) is
begin
    asm
        mov dx, port
        mov al, val
        out dx, al
    end asm;
end OutPortB;

// 4. Bare-Metal Systems & Kernel Primitives (--freestanding)
type
    @align(16)
    IdtEntry = packed record
        offsetLow: UInt16;
        selector: UInt16;
        handler: extern c procedure(irq: UInt32);
    end record;

    PteEntry = packed union
        raw: UInt64;
        loByte: UInt8;
    end union;

@cfg(freestanding)
export extern c procedure WriteVgaCell(cell: UInt16; lockPtr: ^UInt32) is
var
    vgaPtr: ^UInt16;
    pte: PteEntry;
begin
    pte.raw := BitInsert(BitSet(0, 0), 12, 20, $B8);
    unsafe
        while not AtomicCompareExchange<UInt32>(lockPtr, 0, 1) do
            CpuRelax();
        end while;
        vgaPtr := PtrFromAddr<UInt16>($000B8000);
        VolatileWrite<UInt16>(vgaPtr, cell);
        AtomicStore<UInt32>(lockPtr, 0);
    end unsafe;
    MemoryFence();
end WriteVgaCell;
```
