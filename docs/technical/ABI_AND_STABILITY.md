# DelSafe ABI & Stability Policy

This document defines DelSafe's **Application Binary Interface (ABI)** stability guarantees as of **`v0.6.0`** (Phase 81). It distinguishes stable cross-language FFI boundaries from compiler-internal runtime representations.

---

## 1. ABI Stability Tiers

### Tier 1 — Stable Public FFI & Bare-Metal Contracts
These types and attributes have deterministic memory layouts matching standard C (`x86_64` System V / Win64 / `aarch64`) and Free Pascal ELF/COFF binaries:

1. **Primitive Scalar Types:**
   - Fixed-width integers & floats: `Int8`/`UInt8`, `Int16`/`UInt16`, `Int32`/`UInt32`, `Int64`/`UInt64`, `Float32` (`float`), `Float64` (`double`), `Bool`, `Char`, `Pointer`, `^T`.
   - Platform / C FFI aliases: `CChar`, `CSChar`, `CUChar`, `CShort`, `CUShort`, `CInt`, `CUInt`, `CLong`, `CULong`, `CLongLong`, `CULongLong`, `CFloat`, `CDouble`, `ISize` (`intptr_t`), `USize` (`uintptr_t`).
2. **Aggregate Layout Guarantees:**
   - `@repr(C)` `record`: C-standard field alignment and padding matching the target platform's C compiler (`SizeOf`, `AlignOf`, `OffsetOf`).
   - `packed record` / `packed union`: `AlignOf = 1`, zero inter-field padding.
   - `@align(N)` on `record` or globals: minimum byte alignment `N`.
   - `union`: overlapping C union layout with size rounded to max member alignment.
   - Fixed-size `array[N] of T` and `Span<T>` (`Slice<T>`): `{ ptr: T*; len: size_t; }`. Inside DelSafe C99 functions, fixed-size array parameters preserve their static element count (`Length`, `SizeOf`, `.AsSpan().len`).
3. **Callable & Boundary Attributes:**
   - `export cdecl`, `export stdcall`, `@link_name("sym")`, `extern c`, `extern c "..."` (including C variadics `...`).
   - C-ABI function pointers (`cfn`): `extern c function/procedure(...)` and `cdecl function/procedure(...)`.
   - Null-terminated C strings (`CStr`) with strict type isolation from managed `String` (`E0308`).
   - Generated C headers (`delsafec emit-header`) conform to `-std=c99 -Wall -Wextra` and freestanding units (`--unit --freestanding`) emit zero-libc `.h`/`.c` and `.pas` interfaces.

### Tier 2 — Source-Level & Hosted Tooling Contracts
Stable at the source/CLI level across minor pre-1.0 releases:
- Standard library modules under `std/*.dels` (`Bytes`, `Collections`, `Crypto`, `DateTime`, `Env`, `FS`, `HTTP`, `IO`, `JSON`, `Log`, `Math`, `Net`, `Path`, `Process`, `Random`, `Strings`, `Sync`, `Testing`, `Time`, `Url`, `UTF8`).
- Project & toolchain manifests (`delsafe.json`, `delsafe.lock`, `~/.delsafe/config.json`) and `--emit pascal --unit` / `--pascal-helpers` APIs.

### Tier 3 — Opaque Compiler-Internal Representations
Compiler-internal representations may evolve between DelSafe versions and **must not** cross C FFI (`export cdecl`, `export stdcall`, `cdecl`, `stdcall`, `extern c`) boundaries. Crossing a C-ABI boundary with any of these types is rejected at compile time with **`E0960`**:
- Associative maps (`map[K] V`)
- Capturing closures (`function(...) return ...` / `procedure(...)` without `cdecl` / `extern c`)
- Concurrency runtime handles (`Task<T>`, `Channel<T>`)
- Heap wrapper (`Box<T>`)
- Dynamic arrays (`array of T`; pass `Span<T>` or `^T` + length instead)

**Internal Typed Monad Unification (Phase 81.1):** All concrete `Option<T>` and `Result<T, E>` types compile to deterministic, lossless per-type structs (`TDelSafeOpt_<T>` / `DelSafeOpt_<T>` and `TDelSafeRes_<V>__<E>` / `DelSafeRes_<V>__<E>`), guaranteeing exact 64-bit integer and struct payload preservation without legacy `Double`-backed coercion.

---

## 2. Automated Verification

- **Cross-Backend ABI Regression Test:** `tests/abi/abi_layout_and_monads_test.dels` (executed under `delsafec test --target=all` and `delsafec test --diff`).
- **Negative C-ABI Boundary Guards:** `tests/compile_fail/cabi_export_map_fail.dels`, `tests/compile_fail/cabi_export_closure_fail.dels`, `tests/compile_fail/cabi_extern_task_fail.dels` (`E0960`).
- **C99 Header Compliance:** Verified via `delsafec emit-header` compiled with `gcc -std=c99 -Wall -Wextra -fsyntax-only`.
- **Real Bare-Metal Stress Target:** Compiled continuously against **Kernel Safira** (`--unit --freestanding` on both Free Pascal x86_64 and C99 ELF targets).
