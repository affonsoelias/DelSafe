# Concurrency, Inline Assembly & Native Ecosystem Architecture

This technical note explains how DelSafe lowers OS concurrency primitives, raw pointers, Intel inline assembly, and native C/Pascal ecosystem dependencies uniformly across Free Pascal and C99 backends.

---

## 1. OS Threading & `Task<T>` Lowering (`async` / `spawn` / `await` / `yield`)

An `async` routine compiles to a task-returning wrapper (`specialize TDelSafeTask<T>` in Pascal, `DelSafeTask` in C99). Invoking `spawn Routine(...)` launches execution on an OS worker thread:
- **Free Pascal Backend:** Uses `BeginThread` / `WaitForThreadTerminate` with `ThreadSwitch` on `yield;`.
- **C99 Backend:** Uses Win32 `CreateThread` / `WaitForSingleObject` (`SwitchToThread` on `yield;`) on Windows and POSIX `pthread_create` / `pthread_join` (`-pthread`, `sched_yield`) on Linux/macOS.

---

## 2. Synchronization (`std/sync.dels`) & Bounded `Channel<T>`

- **Hardware Atomics (`AtomicInt32`):** Lowers to FPC `Interlocked*` intrinsics and GCC/Clang `__atomic_*` built-ins (`NewAtomic`, `AtomicLoad`, `AtomicStore`, `AtomicFetchAdd`, `AtomicCompareExchange`, `AtomicDestroy`).
- **OS Mutexes (`Mutex`):** Backed by critical sections (`TCriticalSection` / `CRITICAL_SECTION`) on Windows and `pthread_mutex_t` on POSIX (`NewMutex`, `MutexLock`, `MutexTryLock`, `MutexUnlock`, `MutexDestroy`).
- **Bounded Ring-Buffer `Channel<T>`:** Thread-safe fixed-capacity queue returning `Option<T>` from `Recv(ch)` / `TryRecv(ch)` (`NewChannel<T>(cap)`, `Send`, `TrySend`, `CloseChannel`, `IsChannelEmpty`, `IsChannelClosed`, `ChannelLen`, `DestroyChannel`).

---

## 3. Raw Pointers (`^T`), Address Casts, Packed Records & `unsafe` Blocks

- Pointer types (`^T`), address-of (`@var`), `PtrFromAddr<T>(addr)`, `AddrOf(ptr)`, `VolatileRead<T>(ptr)`, `VolatileWrite<T>(ptr, val)`, `expr as TargetType`, `USize`/`ISize`, `CStr`, `packed record`, `@align(N)`, `@section("...")`, and `nil` are available for systems programming, kernels, and FFI.
- Dereferencing (`ptr^`), pointer indexing (`ptr[i]`), `PtrFromAddr<T>(addr)`, `VolatileRead<T>(ptr)`, `VolatileWrite<T>(ptr, val)`, and casting integers or unrelated pointers to `^T`/`Pointer`/`CStr` via `as` outside `unsafe ... end unsafe;` are rejected at compile time with Error `E0312`. `VolatileRead`/`VolatileWrite` lower to `*(volatile T*)` in C99 and `{$PUSH}{$OPTIMIZATION OFF}` typed accessors in Free Pascal; `@align(N)` (power-of-two) and `@section("...")` emit `__attribute__((aligned(N), section("...")))` in C99 and `{$CODEALIGN ...}` directives in Free Pascal.
- Use `extern asm` (optionally `extern asm "sym_name"`) to link assembly-defined symbols (`cdecl; external name '...'` in Pascal, `__asm__` in C99).

### 3.1 Low-Level Routine Attributes & Typed C-ABI Function Pointers (Phase 62.3)

- **`@noreturn`:** Marks non-returning halt/panic routines (`DelSafePanic`, scheduler idle/abort loops) using `noreturn;` in Free Pascal and `__attribute__((noreturn))` in C99 (returning a value inside `@noreturn` is rejected).
- **`@naked`:** Emits prologue/epilogue-free interrupt/ISR stubs (`nostackframe; assembler;` in Free Pascal implementation bodies; `__attribute__((naked))` basic `asm` in C99), enforcing assembly-only bodies with no local variables or contracts.
- **Typed C-ABI Function Pointers:** Direct C-calling-convention function/procedure pointer types (`extern c procedure(...)`, `extern c function(...) return T`) carry Copy semantics with zero heap closure thunk allocation (`TDelSafeCFn_*` in FPC, typed function pointers in C99). They work inside `packed record`, fixed arrays, variables, indirect calls, and `unsafe` `USize` casts in both hosted and `--freestanding` modes.

### 3.2 Freestanding Atomics & Memory Fences (Phase 62.4)

- **Raw Pointer Atomics (gated by `unsafe` via `E0312`):** `AtomicLoad<T>(ptr)`, `AtomicStore<T>(ptr, val)`, `AtomicExchange<T>(ptr, val)`, `AtomicCompareExchange<T>(ptr, expected, desired)` (supporting `Int32`, `UInt32`, `Int64`, `UInt64`, `ISize`, `USize`, `Pointer`, and typed pointers `^T`), plus `AtomicFetchAdd<T>(ptr, delta)` and `AtomicFetchSub<T>(ptr, delta)` (supporting atomic integer types only; `E0308` otherwise). Calls without generic type arguments continue to resolve cleanly to `std/sync.dels` (`AtomicInt32`).
- **Safe Barriers & Spin Hint:** `MemoryFence()`, `ReadFence()`, `WriteFence()`, `CompilerFence()`, and `CpuRelax()` are permitted outside `unsafe` and in `--freestanding` mode.
- **Backend Lowering:** Emits zero-header GCC/Clang built-ins (`__atomic_load_n`, `__atomic_store_n`, `__atomic_exchange_n`, `__atomic_fetch_add`/`_sub`, `__atomic_compare_exchange_n`, `__atomic_thread_fence`, `__atomic_signal_fence`, and x86/ARM `pause`/`yield`) in C99 without `<stdatomic.h>` or `<pthread.h>`, and `{$IFDEF CPUX86_64}` inline Intel assembly (`mov`/`lfence`, `xchg`, `lock xadd`, `lock cmpxchg`, `mfence`/`sfence`/`pause`) with portable FPC `Interlocked*`/`ReadBarrier`/`WriteBarrier`/`ReadWriteBarrier` fallbacks elsewhere.

### 3.3 Zero-Allocation Views (`Span<T>` / `Slice<T>`) & Layout Introspection (Phase 62.5)

- **`Span<T>` (`Slice<T>` alias):** Non-owning `(ptr, len)` view with Copy semantics and full `--freestanding` compatibility. Construct via `SpanFromArray(arr)` / `arr.AsSpan()` on fixed/dynamic arrays or `unsafe { SpanFromPtr<T>(ptr, len) }`, slice with bounds-checked `SubSpan(s, start, len)` / `s.SubSpan(start, len)`, index via bounds-checked `s[i]`, iterate with `for x in s do`, and query `Length(s)` / `Count(s)` or read-only `s.len` / `s.ptr`.
- **Layout Introspection:** `AlignOf(T)` / `AlignOf<T>()` and `OffsetOf(RecordType, field)` evaluate with compile-time layout accuracy (`__alignof__` / `offsetof` in C99; `P<Rec>(nil)^` probe/field offsets and `@align(N)` propagation in Free Pascal), supporting `const` table definitions (`const MY_OFF = OffsetOf(MyRec, field);`).

### 3.4 POD Unions & Bit-Layout Intrinsics (Phase 62.6)

- **`union` & `packed union`:** Declared with `type U = [packed] union ... end union;` (supporting `@packed` and `@align(N)`), POD Copy semantics, safe zero-initialization (`Default(U)` in FPC / `{0}` in C99), safe direct top-level field writes, and `unsafe`-gated field reads (`E0312`). Managed fields and positional constructors are rejected (`E0308`). Emits `typedef union` in C99 and `case Integer of` variant records in Free Pascal.
- **64-Bit Bit-Layout Helpers:** `BitMask(width)`, `BitTest(val, bit)`, `BitSet(val, bit)`, `BitClear(val, bit)`, `BitExtract(val, lsb, width)`, and `BitInsert(val, lsb, width, fieldVal)` are available in both hosted and `--freestanding` modes for page-table entries, GDT/IDT descriptors, and hardware registers.

---

## 3.5. Freestanding / Bare-Metal Profile (`--freestanding`)

- Activate via `--freestanding` on the CLI or `"profile": "freestanding"` in `delsafe.json` (override with `--hosted` / `--no-freestanding`). Conditional blocks can query `@cfg(freestanding)`, `@cfg(hosted)`, or `@cfg(profile = "freestanding")`.
- **Pascal Emission (`--unit --freestanding`)**: Emits `{$mode fpc}{$modeswitch result}{$H-}{$asmmode intel}{$assertions off}{$implicitexceptions off}` with no `SysUtils`/`Math`, maps `export extern c` to `cdecl; public name '...'`, maps `CStr` to `PChar`, and routes contracts (`require`/`ensure`) and `Assert` to `DelSafePanic(msg, file_name, line)`.
- **C99 Emission (`--unit --freestanding`)**: Emits paired `<module>.h` + `<module>.c` files using only freestanding standard headers (`<stdint.h>`, `<stdbool.h>`, `<stddef.h>`), with zero `libc` dependencies and no synthetic `int main`. Private constants, types, variables, and helper prototypes are isolated with `static` (strict `(void)` parameterless prototypes), local `result` and fixed arrays use C99 `= {0}` zero-initialization without external `memset`, `export extern c` emits ELF-safe `DELSAFE_EXPORT`, and contracts (`require`/`ensure`) / `Assert` lower to `DelSafePanic(msg, fileName, line)`. Recommended cross-ELF flags (Clang default or optional `x86_64-elf-gcc`):
  ```bash
  clang --target=x86_64-none-elf -std=c99 -ffreestanding -masm=intel -mcmodel=small -mno-red-zone -mno-sse -mno-sse2 -mno-mmx -fno-stack-protector -fno-pic -fno-pie -O1 -c
  ```
- **Compile-Time Guards (`E0950` / `E0951`)**: `E0950` rejects managed `String`, dynamic `array of T`, `map`, `Box<T>`, `async`/`spawn`/`await`, `try`/`except`, capturing closures, `initialization`/`finalization`, module variable initializers, external dynamic libraries (while permitting `.a`/`.lib`/`"static"` archives), and hosted stdlib/OS built-ins (including `CStrToString` / `StringAsCStr`). `E0951` rejects unsupported instructions or wrong operand counts in C99 freestanding inline `asm` blocks.

---

## 4. Intel-Syntax Inline Assembly (`asm ... end asm;`)

The lexer captures raw assembly lines inside `asm ... end asm;` via `ScanAsmBlock` (`uDelSafeLexer.pas`) and the parser emits a `TASTAsmStmt`:

- **Free Pascal Emitter (`uDelSafeEmitterPascal.pas`):**
  ```pascal
  {$ASMMODE INTEL}
  asm
    nop
    mov eax, 42
  end;
  ```
- **C99 Hosted Emitter (`uDelSafeEmitterC.pas`):**
  ```c
  __asm__ volatile (
      ".intel_syntax noprefix\n\t"
      "nop\n\t"
      "mov eax, 42\n\t"
      ".att_syntax prefix"
  );
  ```
- **C99 Freestanding Emitter (`--freestanding`, compiled with `-masm=intel`):**
  Translates an expanded safe allowlist of x86_64 system instructions (`mov`, `movzx`, `movsx`, `movsxd`, `lea`, `in`, `out`, `cli`, `sti`, `hlt`, `nop`, `pause`, `wbinvd`, `mfence`/`lfence`/`sfence`, `cld`/`std`, `iretq`, `swapgs`, `lgdt`, `lidt`, `ltr`, `lldt`, `invlpg`, `sgdt`, `sidt`, `str`, `push`, `pop`, `pushfq`/`popfq`, `rdmsr`, `wrmsr`, `rdtsc`, `rdtscp`, `xgetbv`, `xsetbv`, `add`, `sub`, `imul`, `mul`/`div`/`idiv`, `and`, `or`, `xor`, `shl`, `shr`, `sar`, `rol`, `ror`, `inc`, `dec`, `not`, `neg`, `bswap`, `bt`/`bts`/`btr`/`btc`, `bsf`/`bsr`/`lzcnt`/`tzcnt`/`popcnt`, `cmp`, `test`, `xchg`, `cmpxchg`, `int`, `ud2`, `clflush`, `prefetch*`, `fxsave`/`fxrstor`, `xsave`/`xrstor`, `rdfsbase`/`wrfsbase`/`rdgsbase`/`wrgsbase`, `stac`/`clac`) with optional `lock` prefix and bracket-aware reserved keyword protection (e.g., `dword ptr [ptr]`). In-scope parameters, local variables, and `result` are automatically bound to GCC/Clang named operands (`%[var]` with `"r"`, `"=&r"`, or `"+r"`), DelSafe `$HEX` literals convert to `0xHEX`, and canonical 64-bit register (`"rax"`, `"rdx"`, `"rcx"`), `"cc"`, and `"memory"` clobbers are inferred automatically. Any unmapped instruction (such as `cpuid`) raises **`E0951`**, directing the author to move complex assembly into an external `.s` file linked via `extern asm`. For Free Pascal bare-metal units needing `@section("...")` or `>16`-byte `.bss` alignment, pass **`--emit-sections-asm`** to generate a companion `<module>_sections.s` ELF assembly file; for large unmanaged buffers overwritten in a loop, use opt-in **`@uninit`** on mutable `var` declarations.

Guard architecture-specific instructions (e.g., `rdtsc`, x86 registers) with `@cfg(target_arch = "x86_64")` when targeting ARM64 or WebAssembly.

---

## 5. Native Ecosystem Integration & FFI ABI Lowering

1. **Strict Typed Foreign Signatures (`E0425`) & C-ABI Scalar Lowering:** Calling an undeclared foreign function raises `E0425` (no silent `Float64` fallback). `CChar`, `CShort`, `CInt`, `CUInt`, `CLong`, and `CULong` lower directly to C99 types (`char`..`unsigned long`) and exact FPC equivalents (`ShortInt`, `SmallInt`, `LongInt`, `LongWord`, plus LLP64/LP64-aware `TDelSafeCLong`/`TDelSafeCULong`). Hosted `CStrToString` / `StringAsCStr` handle `CStr`/`String` conversion explicitly (`E0308` rejects implicit conversion).
2. **`@repr(C)` Layout, C Variadics, `@link_name`, & `stdcall`:**
   - `@repr(C)` emits `{$PUSH}{$PACKRECORDS C}`...`{$POP}` in FPC and standard C structs in C99; `@repr(C, packed)` emits `packed record` / `__attribute__((packed))`.
   - Trailing `...` on `extern c` functions (`E0308` if non-`extern c`; `E0061` if 0 fixed params) emits `, ...` in C99 and `cdecl; varargs;` with portable CRT linkage (`{$IFDEF WINDOWS}'msvcrt'{$ELSE}'c'{$ENDIF}`) in FPC.
   - `@link_name("sym")` emits prototype-level `__asm__("sym")` (`_sym` under `#ifdef __APPLE__`) in C99 and `external ... name` / `public name` / `exports` in FPC. `export stdcall` places `DELSAFE_STDCALL` between return type and identifier in C99 and `{$IFDEF WINDOWS}stdcall{$ELSE}cdecl{$ENDIF}` in FPC.
3. **Static Archive Linking (`.a` / `.lib`):** `delsafec.lpr` (`IsStaticArchivePath`, `ResolveStaticArchivePath`, `CollectExternOrLinkLib`) resolves `.a`/`.lib` paths from `import link`, `extern c`, or `-l` against source dir, CWD, or project root without invoking `pkg-config` or stripping `lib`, emitting `{$LINKLIB <name>}` + `-Fl"<dir>"` for FPC and passing `"<path>"` directly in GCC/Clang (`FormatCLibFlags` in `uDelSafeToolchain.pas`).
4. **`delsafec emit-header` (`uDelSafeHeaderGen.pas`):** Emits C99/C++ headers with `DELSAFE_API`, `DELSAFE_STDCALL`, `DELSAFE_PACKED`, `DELSAFE_ALIGNED(n)`, `DELSAFE_NORETURN`, `#define` literal constants, `DelSafeSpan_<T>` views, `FormatCDeclarator` (fixed arrays and `cfn` pointers), unions/packed/aligned structs, C99-aligned `owBorrow`/`owMutBorrow` parameters, `, ...`, and `@link_name`.
5. **`pkg-config`, `vcpkg` & `extern c "<lib>"`:** For dynamic/system libraries such as `extern c "sqlite3"`, `--sys-lib=sqlite3`, or `delsafec pkg add-sys <lib>` (with optional `--vcpkg --manifest --vcpkg-triplet=<t>`), `uDelSafeToolchain.pas` resolves `vcpkg_installed/<triplet>/` or `$VCPKG_ROOT/installed/<triplet>/` (defaulting to `x64-mingw-dynamic` on Windows/MSYS2), prepends `<vcpkg_prefix>/lib/pkgconfig` and `share/pkgconfig` to `PKG_CONFIG_PATH`, runs `pkg-config --cflags --libs` (with `ResolveVcpkgFallbackLib` `-I`/`-L` + archive/header-only fallback for ports without `.pc` files), and injects flags uniformly for both C99 and FPC backends.
6. **Transitive Windows MSYS2 & `vcpkg` DLL Bundling:** By default (`--bundle-dlls`, `"bundle_dlls": true`), `BundleMSYS2Dlls` inspects linked DLL imports and copies required runtime DLLs from MSYS2 and `<vcpkg_prefix>/bin/` alongside output executables across both C99 and Free Pascal backends. Pass `--no-bundle-dlls` to disable.
7. **Free Pascal, Lazarus (`.lpk`) & Boss Packages (`--fpc-pkg` / `delsafec pkg add-fpc`):** `ResolvePascalPackagePaths` discovers unit and include paths across `fppkg`, Lazarus OPM, `.lpk` XML manifests (`<OtherUnitFiles>`, `<UnitOutputDirectory>`, `<IncludeFiles>`, `<PackageName>`), and Boss (`boss.json`/`modules/`), alongside qualified `import pascal Unit as Alias;` and typed `extern pascal class` bindings (guarded via `@cfg(target = "pascal")` or flagged with `E0701` on `--target=c`/`wasm`).
