# Chapter 10: Conditional Compilation & Optimization Directives

> **In Simple Words:** Sometimes one function needs a Windows version and a Linux version (`@cfg`), or you want a tiny hot helper expanded directly at the call site (`@inline`), or you need direct CPU instructions (`asm ... end asm;`). DelSafe gives you clean attributes for all of these without messy C preprocessor macros.

When writing high-performance systems and cross-platform applications, you often need fine-grained control over target platforms, function inlining, and compiler optimization hints.

DelSafe provides this through **`@cfg`**, **`@inline`**, **`@cold`**, and **`comptime`**.

---

## 1. Multiplatform Conditional Compilation (`@cfg`)

The `@cfg(...)` attribute controls whether a declaration (function, type, or constant) is compiled based on the target OS, backend, or build profile:

### Platform-Specific Implementations:
```delsafe
module platform_demo;

interface

function GetOSName() return String;

implementation

@cfg(target_os = "windows")
function GetOSName() return String is
begin
    return "Microsoft Windows";
end GetOSName;

@cfg(target_os = "linux")
function GetOSName() return String is
begin
    return "GNU/Linux";
end GetOSName;

@cfg(target_os = "darwin")
function GetOSName() return String is
begin
    return "Apple macOS";
end GetOSName;

end platform_demo.
```

### Supported `@cfg` Queries & Cross-Compilation:
- OS predicates: `@cfg(target_os = "windows" | "linux" | "macos" | "darwin")`, `@cfg(os = "...")`, `@cfg(windows)` / `@cfg(linux)` / `@cfg(macos)`
- Architecture predicates: `@cfg(arch = "x86_64" | "aarch64")`, `@cfg(target_arch = "...")`, `@cfg(x86_64)` / `@cfg(aarch64)`
- Backend & Profile: `@cfg(target = "pascal" | "c" | "wasm" | "js")`, `@cfg(freestanding)`, `@cfg(hosted)`, `@cfg(profile = "freestanding" | "hosted")`, `@cfg(debug)`, `@cfg(release)`
- Negations: `@cfg(not(windows))`, `@cfg(not(arch = "aarch64"))`

When cross-compiling (`delsafec build --os=linux --arch=aarch64 --static`), `@cfg` predicates automatically evaluate against the target OS and architecture (see the [Cross-Compilation Guide](../user-guide/CROSS_COMPILATION.md)).

### Inactive Branch AST Pruning:
Inactive `@cfg` blocks are **pruned from the AST before type-checking**. This means:
- No collision errors for functions with the same name across different platforms.
- Types not supported on a platform are completely omitted from the emitted binary.

---

## 2. Inlining Control: `@inline(always)` & `@inline(never)`

In performance-critical hot loops, function call overhead (stack frame push/pop) can be eliminated by inlining:

```delsafe
module inline_demo;

interface

@inline(always)
function VectorDotProduct(x1, y1, x2, y2: Float64) return Float64;

@inline(never)
procedure SlowLogOperation(msg: String);

implementation

@inline(always)
function VectorDotProduct(x1, y1, x2, y2: Float64) return Float64 is
begin
    return (x1 * x2) + (y1 * y2);
end VectorDotProduct;

@inline(never)
procedure SlowLogOperation(msg: String) is
begin
    PrintLn("[AUDIT LOG] " + msg);
end SlowLogOperation;

end inline_demo.
```

### Backend Code Generation:
- **Free Pascal:** Emits native `inline;` directives.
- **C99 / GCC:** Emits `static inline __attribute__((always_inline))` or `__attribute__((noinline))`.

---

## 3. Optimizing Branch Prediction: `@cold`

Error handling routines or panic handlers are rarely executed. Annotating them with `@cold` instructs the CPU branch predictor to favor the happy path:

```delsafe
@cold
procedure OnCriticalStorageFailure(errorCode: Int32) is
begin
    PrintLn("CRITICAL ERROR: Disk write failed with code: " + IntToStr(errorCode));
    // Rare failure recovery
end OnCriticalStorageFailure;
```

On GCC/Clang, this emits `__attribute__((cold))`, moving the cold code to a separate memory section and keeping the CPU L1 instruction cache hot for high-throughput loops.

---

## 4. Low-Level Intel Inline Assembly (`asm ... end asm;`)

For kernel hooks, hardware instructions (`rdtsc`, `nop`, CPU fences), or tight low-level sequences, DelSafe supports **Intel-syntax inline assembly** blocks enclosed in `asm ... end asm;`:

```delsafe
module asm_demo;

@cfg(target_arch = "x86_64")
procedure ExecuteLowLevelProbe is
begin
    asm
        nop
        rdtsc
        mov eax, 42
        add eax, 8
    end asm;
end ExecuteLowLevelProbe;

program Main;
begin
    asm
        nop
        nop
    end asm;

    ExecuteLowLevelProbe();
    PrintLn("Inline assembly executed cleanly!");
end asm_demo.
```

See also the full runnable example at [examples/stdlib_and_systems/inline_assembly_intel.dels](../../examples/stdlib_and_systems/inline_assembly_intel.dels).

### How `asm ... end asm;` Targets Both Backends:
- **Free Pascal Backend:** Emits `{$ASMMODE INTEL}` followed by `asm ... end;`.
- **C99 Hosted Backend (GCC / Clang):** Wraps each instruction inside `__asm__ volatile (".intel_syntax noprefix\n\t" ... ".att_syntax prefix");`, restoring AT&T syntax afterward so surrounding C code is unaffected.
- **C99 Freestanding Backend (`--freestanding`, `-masm=intel`):** Binds in-scope parameters, locals, and `result` to `%[var]` named operands (`"r"`, `"=&r"`, `"+r"`), converts `$HEX` literals to `0xHEX`, supports optional `lock` prefixes and bracket-aware reserved keywords (`dword ptr [ptr]`), and infers register/`"cc"`/`"memory"` clobbers across an expanded allowlist of x86_64 system instructions (including `rdmsr`/`wrmsr`, `rdtsc`/`rdtscp`, `pushfq`/`popfq`, `mul`/`div`/`idiv`, `bt`/`bts`/`btr`/`btc`, `bsf`/`bsr`, `cmpxchg`, and `movsxd`). Unsupported instructions (such as `cpuid`) trigger **`E0951`**, directing complex sequences to `.s` files linked via `extern asm`.

### Safety & Best Practices:
1. **Explicit Closing:** Every `asm` block must terminate with `end asm;` (bare `end;` is rejected by the parser).
2. **Portability with `@cfg`:** Guard architecture-specific instructions (like `rdtsc` or `eax`) with `@cfg` when targeting ARM64 or WebAssembly.
3. **Register & Memory Discipline:** Inline assembly bypasses high-level type and borrow checks inside the block; pair raw pointer operations outside `asm` with `unsafe ... end unsafe;` and preserve callee-saved registers.

---

## 5. Compile-Time Folding (`comptime`) & `--release` / `--opt` Builds

DelSafe's AST optimizer evaluates constant arithmetic, boolean expressions, and string literal concatenations at compile time, eliminates dead branches (`if false then ...`), and passes native optimization flags when building with `--release` (`-O3 -XX -Xs` for FPC, `-O3 -flto -s` for GCC/Clang) or `--opt` (`-O`).

---

## 6. Summary & Hands-On Exercise
1. Use `@cfg` for clean cross-platform code without `#ifdef` spaghetti (and `@cfg(freestanding)` / `@cfg(hosted)` when writing bare-metal units covered in **[Chapter 14](14_SYSTEMS_BAREMETAL.md)**).
2. Use `@inline(always)` on small, frequently called computational kernels and `@cold` on rare error branches.
3. Use `asm ... end asm;` when direct Intel-syntax CPU instructions are required across both Pascal and C99 backends.
4. Build production binaries with `--release` (or `--opt`) to enable AST constant folding and dead-code elimination.

**Exercise:** Write two `@cfg` versions of `PlatformBanner()` — `@cfg(windows)` and `@cfg(not(windows))` — and verify compilation with `delsafec run`.

➡️ **Next:** **[Chapter 11: FFI & Zero-Boilerplate Interoperability](11_FFI_AND_INTEROPERABILITY.md)**
