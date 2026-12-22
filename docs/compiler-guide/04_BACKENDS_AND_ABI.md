# Chapter 04: Backends, ABI & Toolchains

> **In Simple Words:** Once your AST passes all safety checks and lowering, DelSafe turns that abstract tree into real source code for **Free Pascal** or **C99**, optionally generates `.h` headers for external C users, and invokes native compilers/linkers cleanly on Windows, Linux, macOS, ARM64, or WebAssembly.

---

## 1. `uDelSafeEmitterPascal.pas` — Free Pascal Backend (`--target=pascal`)
The default DelSafe backend emits clean, warning-free Object Pascal (`{$mode objfpc}{$H+}`):
- **Programs & Units (`--unit`):** Emits standalone `.pas` executables or modular Lazarus/BlaiseVue units (`interface ... implementation ...`), optionally sharing `uDelSafeRuntime.pas` (`--shared-runtime`) or UFCS helper wrappers (`--pascal-helpers`).
- **Bitfields & Layout Parity:** Emits `packed record` for `@packed`/`@repr(C, packed)`, `{$PUSH}{$PACKRECORDS C}` for `@repr(C)`, `case Integer of` for `union`, and `bitpacked record` (with `Boolean`, `0..$Mask` subranges, and `QWord`) whenever `HasBitfields` is true.
- **Overflow Checks & Runtime Helpers:** Emits `{$Q+}`/`{$Q-}` based on `--overflow-checks=on|off`, typed `TDelSafeOpt_*` / `TDelSafeRes_*` records, `Span<T>`/`ReadOnlySpan<T>` views, volatile MMIO wrappers (`{$OPTIMIZATION OFF}`), and `{$ASMMODE INTEL}` inline assembly.
- **Line Mapping (`--debug`):** Passes `-gw -gl` so GDB/LLDB/Lazarus debug native binaries directly.

---

## 2. `uDelSafeEmitterC.pas` — C99 / Clang / WASM Backend (`--target=c` / `--target=wasm`)
Emits self-contained, portable C99 (or `.h`/`.c` unit pairs with `--freestanding --unit`):
- **Type & ABI Parity:** Maps `Int32` -> `int32_t`, `USize` -> `uintptr_t`, `CLong` -> `long`, `Span<T>` / `ReadOnlySpan<T>` -> `{ T* ptr; size_t len; }` structs, and typed `DelSafeOpt_*` / `DelSafeRes_*` monad structs.
- **Bitfields (`DELSAFE_BITPACKED`):** Notice a subtle real-world trap solved here! On Windows, MinGW GCC defaults to `-mms-bitfields`, which splits bitfields whenever the underlying C type changes (like `bool` next to `uint64_t`). `uDelSafeEmitterC` defines `DELSAFE_BITPACKED` as `__attribute__((packed, gcc_struct))` on Windows GCC and `__attribute__((packed))` on Linux/macOS/Clang/WASM so bit-level layouts match Free Pascal's `bitpacked record` bit-for-bit everywhere!
- **Source Mapping (`--debug`) & Sanitizers (`--sanitize`):** Emits `#line <line> "<file.dels>"` directives (suppressible via `--no-line-directives`) and supports `-fsanitize=address|undefined|thread` (`ASan`, `UBSan` / MinGW trap-mode UBSan, `TSan`).
- **Freestanding Inline Assembly & Sections:** Binds parameters/locals inside `-masm=intel` blocks using validated GCC extended asm constraints (expanded Phase 90.4 x86_64 allowlist, `lock` prefix, bracket-aware reserved keyword protection, exact implicit clobbers; `E0951` for unsupported ops like `cpuid`), while Free Pascal supports `--emit-sections-asm` to emit companion `<module>_sections.s` ELF/GAS files for `@section("...")` and `>16`-byte `.bss` alignments.

---

## 3. `uDelSafeHeaderGen.pas` — C/C++ FFI Headers (`delsafec emit-header`)
When you compile a library (`--lib` or `delsafec emit-header`), `TDelSafeHeaderGenerator` outputs an ANSI C/C++ header wrapped in `extern "C"`:
- Portable macros (`DELSAFE_API`, `DELSAFE_STDCALL`, `DELSAFE_PACKED`, `DELSAFE_BITPACKED`, `DELSAFE_ALIGNED(n)`, `DELSAFE_NORETURN`).
- Exported literal `#define` constants, `struct`/`union` (with bitfields), `enum`, `DelSafeSpan_*`, `cfn` callback typedefs, and `export extern c`/`export stdcall` function prototypes.
- Keeps Tier 1 (C-ABI), Tier 2 (Freestanding), and Tier 3 (Pascal Unit) ABIs completely isolated from compiler-internal types (`E0960`). See [ABI & Stability Policy](../technical/ABI_AND_STABILITY.md).

---

## 4. `uDelSafeToolchain.pas`, `uDelSafeConfig.pas` & `uDelSafeIncremental.pas`
- **`uDelSafeToolchain.pas`:** Discovers host and cross-compilation compilers (`fpc`, `gcc`, `clang`, `pas2js`, `zig cc`, `ld.lld`, `docker`) and `gcov`/`llvm-cov`, integrates MSYS2 `pacman`, `pkg-config`, `vcpkg` (`--vcpkg-triplet`), and Free Pascal `.lpk`/`fppkg`/Boss packages, copies transitive Windows DLLs (`--bundle-dlls`), inspects PE32/PE32+ import tables natively in pure Pascal (`ReadPEImportedDlls`, reporting `STATUS_DLL_NOT_FOUND` chains and version mismatches), and powers `delsafec --doctor [--check-dlls[=<file>]]`.
- **`uDelSafeConfig.pas`:** Manages persistent user configuration in `~/.delsafe/config.json` and project-level `"toolchain"` overrides in `delsafe.json` (`delsafec config`, `delsafec channel`), respecting precedence: environment variables > nearest `delsafe.json` > workspace `delsafe.json` > `~/.delsafe/config.json` > auto-detection.
- **`uDelSafeIncremental.pas`:** Tracks SHA-256 digests, compiler binary stamps (`GetCurrentCompilerStamp`), and `flags_fingerprint` values for both `delsafec build` (`.delsafe/cache/build/`) and isolated per-target `delsafec test` binaries (`.delsafe/cache/tests/`, bypassable via `--no-cache`).

---

➡️ **Next:** **[Chapter 05: Tooling & Ecosystem Units](05_TOOLING_ECOSYSTEM.md)**
