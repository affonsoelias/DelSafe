# Changelog

All notable changes to the **DelSafe Programming Language** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- **Bare-Metal MMIO `VolatileRead<T>` / `VolatileWrite<T>` & Layout Attributes (`@align(N)`, `@section("...")`) (Phase 62.1 & 62.2)**: Added `VolatileRead<T>(ptr)` and `VolatileWrite<T>(ptr, val)` intrinsics (enforced inside `unsafe` via `E0312`, lowered to `*(volatile T*)` in C99 and `{$PUSH}{$OPTIMIZATION OFF}` typed helpers in Free Pascal) plus power-of-two `@align(N)` and `@section("...")` attributes on records, module variables (unit `interface`/`implementation` and program vars), and routines (`__attribute__((aligned/section))` in C99, `{$CODEALIGN ...}` in FPC), with hosted/freestanding/compile-fail tests.
- **Dedicated Freestanding Unit Test Suite (`tests/freestanding/` in `delsafec test`)**: Integrated cross-platform `--unit --freestanding` verification for both Free Pascal and C99 into `delsafec test` via in-memory emission checks (`// target:`, `// expect-emit-pascal:`, `// forbid-emit-pascal:`, `// expect-emit-c:`, `// forbid-emit-c:`, `// expect-header-c:`, `// forbid-header-c:`, `// expect-error:`), covering `baremetal_unit_test.dels` (with `tests/fixtures/freestanding_ports_helper.dels`), `freestanding_string_fail.dels` (`E0950`), and `freestanding_c_asm_cpuid_fail.dels` (`E0951`).
- **Linter Rule `L007` (`ptr-from-addr-style`) & 3-Level Configuration**: Added optional enforcement of `PtrFromAddr<T>(addr)` vs. `addr as ^T` (zero false positives on scalar/non-pointer `as` casts) configurable via global `lint.ptr_from_addr_style` / `lint.ptr_from_addr_severity` and path-matched `lint.overrides` in `delsafe.json`, `@allow(ptr-from-addr-style)` on modules/functions, and `--ptr-style=both|intrinsic|cast` on `delsafec lint`, with recursive directory linting and `--fix` auto-conversion.
- **Bare-Metal C99 Freestanding Unit Emission (`--unit --freestanding`)**: Emits modular `.h`/`.c` unit pairs with zero `libc` dependencies (`<stdint.h>`, `<stdbool.h>`, `<stddef.h>`), `static` private symbol isolation, `DelSafePanic` lowering for `require`/`ensure` contracts and `Assert`, zero-initialization without external `memset`, and conservative Intel inline `asm` operand/clobber lowering for `-masm=intel` with explicit `E0951` errors on unsupported instructions.
- **Freestanding / Bare-Metal Profile**: Added `--freestanding` (with `--hosted` / `--no-freestanding` overrides) on the CLI, `"profile": "freestanding"` in `delsafe.json`, and `@cfg(freestanding)` / `@cfg(hosted)` / `@cfg(profile = "...")` conditional compilation.
- **Freestanding Semantic Enforcement (`E0950`)**: Blocked heap, OS, and hosted-RTL constructs in freestanding mode (`String`, dynamic `array of`, `map`, `Box<T>`, `Task<T>`, `Channel<T>`, `async`/`await`/`spawn`, `try`/`raise`, capturing lambdas, `initialization`/`finalization`, module variable initializers, hosted built-ins, and external dynamic libraries).
- **Low-Level Types, Intrinsics & Casts**: Added `USize`, `ISize`, `CStr`, `PtrFromAddr<T>(addr)`, `AddrOf(ptr)`, and explicit `expr as TargetType` casts, integrated with `unsafe ... end unsafe;` (`E0312` outside `unsafe`) and the Borrow Checker, plus 0-based indexing on `CStr` and raw pointers `^T`.
- **Systems Primitives & Lexer Escape**: Added `packed record` / `@packed`, `extern asm` declarations, direct `@func` pointer references without closure thunks, and `\b` escape support in string/char literals.
- **Bare-Metal Free Pascal Unit Emission (`--unit --freestanding`)**: Emits freestanding FPC units (`{$mode fpc}{$modeswitch result}{$H-}{$asmmode intel}{$assertions off}{$implicitexceptions off}`) without `SysUtils`, lowers `require`/`ensure` contracts and `Assert` to `DelSafePanic`, and resolves cross-module dependencies via interface-only mode.
- **C99 Backend & Tests**: Added C99 codegen support for the new low-level constructs (`USize`/`uintptr_t`, `ISize`/`intptr_t`, `CStr`/`const char*`, `__attribute__((packed))`, `as` casts, `PtrFromAddr`, `AddrOf`, `extern asm`, and `@func`), along with passing and compile-fail tests (`low_level_cast_packed_test.dels` and `unsafe_ptr_*_fail.dels`).
- Automatically generate a starter `CHANGELOG.md` (`v0.1.0`) during `delsafec init`.

### Changed
- Added a smart GitHub Actions `check` gate to skip scheduled `nightly` builds when `main` has no new commits since the last nightly build.

### Fixed
- **Pascal Fixed-Array Element Mapping (`uDelSafeEmitterPascal.pas`)**: Passed fixed array element types through `EmitTypeRef` in `FormatPascalArrayType` so module variables/fields like `array[N] of RecordType` resolve to `array[0..N-1] of TRecordType` instead of unprefixed `RecordType`.
- **C99 External Declaration Ordering (`uDelSafeEmitterC.pas`)**: Emitted `extern` / `extern asm` declarations ahead of non-external function definitions in generated `.c` units so `implementation` routines can invoke private external symbols without C99 implicit-declaration errors.
- **Lexer (`extern asm` Declarations)**: Prevented `ScanAsmBlock` from triggering when `asm` immediately follows `extern` (`extern asm "symbol"`).
- **Parser (Trailing Attributes After `const` Sections)**: Cleared per-item attributes on each constant iteration and forwarded trailing attributes/visibility modifiers (`@cfg(...)`, `@allow(...)`, etc.) to subsequent declarations instead of consuming them in `ParseConstSection`.

## [0.5.3] - 2026-11-27

### Added
- Persistent `delsafec channel` command (`stable` | `nightly`) for managing release channels.
- Multiplatform CI workflow (`ci.yml`) covering Windows, Linux, and macOS builds and tests.

### Changed
- Aligned the Masterclass course, user guides, and technical specifications with `v0.5.3`.

### Fixed
- Handled missing external executables cleanly in `RunCommandCapture`.
- Installed MSYS2 `sqlite3` on Windows CI runners, fixed Linux/macOS CI dependencies, and reset `LASTEXITCODE` after expected-fail channel checks on Windows.

## [0.5.2] - 2026-11-26

### Fixed
- Switched `RunCommandCapture` to `TProcess.Parameters` on Linux and synchronized libc `getenv`.

## [0.5.1] - 2026-11-26

### Changed
- Completed the rebrand from Aether to **DelSafe** (`delsafec` CLI and `.dels` source files).

## [0.5.0] - 2026-11-25

### Added
- Native MSYS2, `pkg-config`, and `fppkg` toolchain discovery alongside self-upgrade (`delsafec upgrade`) and GitHub Actions binary release packaging.
- Binary-safe `SocketSendFile` and complete send-all loops for C99 and Pascal targets (`std/net`).
- Real OS thread primitives (`spawn`/`await`/`yield`), atomic/mutex support in `std/sync`, and generic `Channel<T>`.
- Tagged ADTs with payloads, generics, value monads, tuples, closures, and structured Ada + Object Pascal syntax.

[Unreleased]: https://github.com/affonsoelias/delsafe/compare/v0.5.3...HEAD
[0.5.3]: https://github.com/affonsoelias/delsafe/compare/v0.5.2...v0.5.3
[0.5.2]: https://github.com/affonsoelias/delsafe/compare/v0.5.1...v0.5.2
[0.5.1]: https://github.com/affonsoelias/delsafe/compare/v0.5.0...v0.5.1
[0.5.0]: https://github.com/affonsoelias/delsafe/releases/tag/v0.5.0
