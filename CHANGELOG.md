# Changelog

All notable changes to the **DelSafe Programming Language** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed
- **Canonical Compiler Architecture (Phase 72.1)**: Designated the Free Pascal `delsafec` implementation (`compiler/delsafec.lpr` + `compiler/src/`) as the single canonical compiler, eliminating dual-compiler parity overhead ahead of `v1.0.0`.
- **VS Code Extension (`v1.0.1`, `editors/vscode/`)**:
  - Updated TextMate grammar (`editors/vscode/syntaxes/delsafe.tmLanguage.json`) with distinct scopes for `begin` / outer `end` (`keyword.control.block.begin-end.dels`, yellow `#FFD700`) and inner typed block `end` keywords (`keyword.control.block.inner-end.dels`, red `#F44747`), plus expanded DelSafe keywords (`procedure`, `interface`, `implementation`, `is`, `const`, `pub`, `priv`, `export`, `cdecl`, `stdcall`, `union`, `trait`, `impl`, `unsafe`, `asm`, `try`, `except`, `raise`, `defer`, `repeat`, `until`, `break`, `continue`, `div`, `shl`, `shr`, `xor`).
  - Configured default token color rules in `editors/vscode/package.json` and `.vscode/settings.json`, and updated `editors/vscode/README.md` to reference `delsafe-lang-1.0.1.vsix`.

### Removed
- **Legacy Self-Hosting Prototype**: Removed `compiler/dels/` and `uDelSafeBootstrap.pas` (`delsafec bootstrap`).
- **Duplicate IDE Extension Directory**: Removed legacy `ide/vscode/`, consolidating all VS Code extension files into `editors/vscode/`.

### Fixed
- **LSP Transitive Import Resolution & Go-to-Definition (`compiler/src/uDelSafeLSP.pas`)**:
  - Fixed false-positive `E0412` undefined-type diagnostics on imported standard library symbols (such as `Socket` in `std/http.dels`) by adding Windows `%XX` URI decoding (`URIToFilePath` / `FilePathToURI`), `@cfg` conditional compilation filtering (`ApplyCfgToModule`), and transitive import resolution (`ResolveLSPImports`) across local directories, `std/`, `delsafe.json` paths, and open editor buffers.
  - Updated `textDocument/definition` (`F12`) to prioritize local declarations and resolve cross-module definitions via `TASTModule.ModuleFiles`.
- **VS Code Bracket Matching (`editors/vscode/language-configuration.json`)**: Removed `["begin", "end"]` from `brackets` and added explicit `colorizedBracketPairs` (`()` and `[]`) to prevent false unmatched-bracket highlights across routine and inner typed `end` blocks.

### Added
- **VS Code Extension Changelog (`editors/vscode/CHANGELOG.md`)**: Created dedicated release history for the VS Code extension (`[1.0.0]` and `[1.0.1]`).
- **Rust-Grade Diagnostics Roadmap (Phase 73, Planned)**: Documented Phase 73 (`73.1`–`73.5`) in `docs/planning/DEVELOPMENT_ROADMAP.md` covering structured multi-span diagnostics, machine-applicable fix suggestions, `--explain`, LSP Quick Fixes (`textDocument/codeAction`), and `delsafec fix`.
- **Debugging Experience — C99 `#line` Source Maps, DWARF Symbols & VS Code Recipes (Phase 69)**:
  - **C99 `#line` Source Directives (Phase 69.1)**: Added `TASTModule.SourceFile` / `ModuleFiles` transitive source mapping and emitted ANSI C99 `#line <line> "<path.dels>"` directives in `uDelSafeEmitterC.pas` under `--debug` / `-g` (with `--no-line-directives` opt-out) across functions, `impl` and `@derive(...)` methods, lambdas, `main`, `contract require`/`ensure` assertions, and statements, suppressing `#line` in headers and tree-shaking pre-passes.
  - **Native DWARF Symbols & IDE Recipes (Phase 69.2)**: Wired `--debug` / `-g` into `CompileWithGCC`, `CompileWithClang` (`-O0 -g`, or `-O2 -g` with `--release`), and `CompileWithFPC` (`-O- -gw -gl`, or `-O2 -gw -gl` with `--release`), separated debug incremental build cache keys, added VS Code build tasks and DAP configurations (`.vscode/tasks.json`, `.vscode/launch.json` for GDB, CodeLLDB, and Free Pascal), and wrote `docs/user-guide/DEBUGGING.md`.
- **Automated C & Pascal Binding Generator (`delsafec bindgen`, Phase 66)**:
  - **C99 Header Bindgen (Phase 66.1)**: Implemented `uDelSafeBindgen.pas` invoking host `clang -Xclang -ast-dump=json -fsyntax-only` to generate DelSafe FFI units (`.dels`) with `#define` literal constants, enums, `@repr(C)`/`@repr(C, packed)` records, fixed-size arrays, unions, opaque handle stubs, `cdecl` function pointer aliases, variadic `...` signatures, `import link`, and `extern c` declarations (supporting `-I`, `--lib`, `--module`, `-o`/`--out=`, `--stdout`).
  - **Pascal Unit Interface Bindgen (Phase 66.2)**: Added `--pascal` / `-p` mode (auto-detected on `.pas`/`.pp`/`.inc`) to parse Free Pascal `interface` blocks (`const`, `type`, `function`/`procedure`) into `import pascal` / `extern pascal` DelSafe modules mapping `const`/`var` params to `borrow`/`mut borrow`, `PChar` -> `CStr`, and Pascal primitives.
  - **C ABI & Record Codegen Fixes**: Fixed FPC `extern` non-borrow value parameter passing (`uDelSafeEmitterPascal.pas`) so C unions/records passed by value match Win64 C ABI, and fixed positional constructor emission for records with inline fixed-size arrays across both FPC and C99 emitters.
- **C99 Sanitizers, Fuzzing Harness, CI Hardening Gate & Differential Testing (Phase 68)**: Added `--sanitize=address|undefined|all` across `build`, `run`, `test`, and `fuzz` (`uDelSafeToolchain.pas` compiler probing, `-O1` debug-frame overrides, and automatic Windows MinGW trap-mode UBSan fallback), integrated `delsafec fuzz <file.dels>` (`uDelSafeFuzzer.pas` supporting Clang `libFuzzer` and portable C99 `--replay` against `tests/fuzz/corpus/`) with initial `json_parser_fuzz.dels` and `http_parser_fuzz.dels` harnesses, added `delsafec test --diff` for dual-backend FPC vs. C99 parity checking (`60/60 identical | 0 diverged`), and wired the `hardening-and-diff` Linux CI gate in `.github/workflows/ci.yml`.
- **Layout Attributes, C Variadics, `@link_name`, Static Archives & C Header Completeness (Phase 65.2 & 65.4)**: Added `@repr(C)` / `@repr(C, packed)` record layout attributes (`{$PACKRECORDS C}` in FPC), C variadic `extern c` declarations (`...` / `cdecl; varargs;` with `E0308`/`E0061` checks and portable CRT fallback), `@link_name("sym")` linker symbol aliasing (`__asm__` with Apple `_` prefix handling in C99; `external ... name` / `public name` / `exports` in FPC), `.a`/`.lib` static archive path resolution and linking (`{$LINKLIB}`/`-Fl` in FPC; direct archive arguments in GCC/Clang), and complete C99/C++ `delsafec emit-header` output (`DELSAFE_STDCALL`, `DELSAFE_PACKED`, `DELSAFE_ALIGNED`, `DELSAFE_NORETURN`, `FormatCDeclarator` for fixed arrays/`cfn`, `DelSafeSpan_<T>`, unions, literal `const` `#define`s, `owBorrow` ABI alignment, `, ...`, and `@link_name`), verified with `ffi_repr_varargs_linkname_test.dels`, 2 compile-fail tests (`variadic_non_extern_fail.dels`, `variadic_too_few_args_fail.dels`), GCC `-std=c99 -fsyntax-only` header validation, and cross-backend static `.a` linking smoke tests (`FPC 60/60 | C99 61/61`).
- **C ABI Scalar Aliases, Strict Foreign Signatures & `CStr`/`String` Boundaries (Phase 65.1 & 65.3)**: Added standard C ABI scalar types (`CChar`, `CShort`, `CInt`, `CUInt`, `CLong`, `CULong` — mapping to exact C99 types, LLP64/LP64-aware `TDelSafeCLong`/`TDelSafeCULong` in Free Pascal, and C headers in `uDelSafeHeaderGen`), replaced the silent `Float64` foreign-call fallback with strict `E0425` typed-`extern` enforcement, and added hosted-only `CStrToString(cs)` / `StringAsCStr(s)` boundary intrinsics (`E0308` on implicit `CStr -> String`), verified across FPC and C99 with `cabi_types_and_cstr_test.dels` and 2 compile-fail tests (`undeclared_foreign_fn_fail.dels`, `cstr_implicit_to_string_fail.dels`).
- **Freestanding Atomics & Memory Fences (Phase 62.4)**: Added bare-metal pointer atomic intrinsics (`AtomicLoad<T>`, `AtomicStore<T>`, `AtomicExchange<T>`, `AtomicFetchAdd<T>`, `AtomicFetchSub<T>`, `AtomicCompareExchange<T>` supporting `Int32`, `UInt32`, `Int64`, `UInt64`, `ISize`, `USize`, `Pointer`, and typed pointers `^T`, gated inside `unsafe` via `E0312` and coexisting cleanly with `Sync.Atomic*`) alongside safe barrier intrinsics (`MemoryFence`, `ReadFence`, `WriteFence`, `CompilerFence`, `CpuRelax`) usable in both hosted and `--freestanding` modes; lowered to zero-header `__atomic_*` / `pause` in C99 and `{$IFDEF CPUX86_64}` inline Intel assembly (`lock xadd`, `lock cmpxchg`, `xchg`, `mfence`/`lfence`/`sfence`/`pause`) with portable `Interlocked*`/barrier fallbacks in Free Pascal, verified across FPC and C99 with `atomic_and_fence_test.dels`, updated `baremetal_unit_test.dels`, and 3 compile-fail tests (`unsafe_atomic_load_fail.dels`, `atomic_unsupported_type_fail.dels`, `atomic_fetch_add_pointer_fail.dels`).
- **Unions & Hardware Descriptor Bit-Layout Intrinsics (Phase 62.6)**: Added POD `union` and `packed union` type declarations (supporting `@packed` and `@align(N)` attributes, POD Copy semantics, safe zero-initialization via `Default(T)` / `{0}`, safe direct top-level field writes, `unsafe`-gated field reads via `E0312`, rejection of managed fields and positional constructors via `E0308`, C99 `typedef union` emission, and Free Pascal `case Integer of` variant record emission) plus zero-overhead 64-bit bit-layout intrinsics (`BitMask`, `BitTest`, `BitSet`, `BitClear`, `BitExtract`, `BitInsert`) available in both hosted and `--freestanding` modes, verified across FPC and C99 with `union_and_bits_test.dels`, updated `baremetal_unit_test.dels`, and 3 compile-fail tests (`unsafe_union_read_fail.dels`, `union_managed_field_fail.dels`, `union_positional_ctor_fail.dels`).
- **Zero-Allocation Views (`Span<T>` / `Slice<T>`) & Layout Introspection (`AlignOf` / `OffsetOf`) (Phase 62.5)**: Added non-owning, Copy-semantics `Span<T>` (`Slice<T>` alias) views usable in both hosted and `--freestanding` modes (`SpanFromArray` / `.AsSpan()` on fixed/dynamic arrays, `unsafe { SpanFromPtr<T>(ptr, len) }`, bounds-checked `SubSpan` / `.SubSpan()`, bounds-checked indexing `s[i]` for reads/writes, `for x in span`, read-only `.len` / `.ptr`, and `Length`/`Count`), alongside `comptime` `AlignOf(T)` / `AlignOf<T>()` and `OffsetOf(RecordType, field)` (`__alignof__` / `offsetof` in C99; `P<Rec>(nil)^` probe/field offsets and `@align(N)` propagation in FPC, with layout-dependent `const` ordering after `type` declarations), verified across FPC and C99 with `span_and_layout_test.dels`, updated `baremetal_unit_test.dels`, and 3 compile-fail tests (`unsafe_span_from_ptr_fail.dels`, `offsetof_unknown_field_fail.dels`, `span_readonly_len_fail.dels`).
- **Low-Level Routine Attributes & Typed C-ABI Function Pointers (Phase 62.3)**: Added `@noreturn` (`noreturn;` in FPC / `__attribute__((noreturn))` in C99), `@naked` (`nostackframe; assembler;` in FPC implementation bodies / `__attribute__((naked))` basic `asm` in C99, forbidding locals/contracts/non-`asm` statements), and direct zero-overhead C-ABI function pointer types (`cdecl procedure(...)`, `cdecl function(...) return T`, `extern c procedure|function(...)` — usable in `packed record`, fixed arrays, variables, `unsafe` `USize` casts, and indirect calls in both hosted and `--freestanding` modes), verified across FPC and C99 with `cabi_fnptr_and_attrs_test.dels`, updated `baremetal_unit_test.dels`, and 3 compile-fail tests (`noreturn_with_return_fail.dels`, `naked_non_asm_fail.dels`, `cfn_non_cdecl_fail.dels`).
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
