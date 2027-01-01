# DelSafe (`delsafec`) Development Roadmap & Engineering Plan

This document tracks the official development status of the compiler toolchain and engineering milestones for the **DelSafe** programming language.

---

## 📌 Consolidated Phase Status

### ✅ Phase 1: Core Architecture & Lexer / Parser (Completed)
- [x] Official token definitions in `uDelSafeTokens.pas`.
- [x] Lexical analyzer (Tokenizer with line, column, literals, and comment tracking) in `uDelSafeLexer.pas`.
- [x] Abstract Syntax Tree (declaration, statement, and expression nodes) in `uDelSafeAST.pas`.
- [x] Recursive-descent parser with support for generics and contracts in `uDelSafeParser.pas`.
- [x] Visual AST dumper (`--dump-ast` CLI flag).

### ✅ Phase 2: Symbol Table & Type System (Completed)
- [x] Hierarchical lexical scope resolution in `uDelSafeSymbols.pas`.
- [x] Static typing for primitives, records, algebraic enums, and generics (`Result`/`Option`) in `uDelSafeTypeChecker.pas`.
- [x] Immutability enforcement for variables declared with `let` (Error `E0384`).
- [x] Exhaustiveness checking in `match` expressions/statements (Error `E0004` with missing variant suggestion).

### ✅ Phase 3: Ownership Analyzer / Borrow Checker (Completed)
- [x] Lifecycle tracking for every resource in `uDelSafeBorrowChecker.pas`.
- [x] Strict `take` semantics blocking *Use-After-Move* and *Double-Move* (Error `E0382`).
- [x] Shared read borrowing (`borrow`) and exclusive mutable borrowing (`mut borrow`, Error `E0502`).
- [x] Exact source line and column tracking for ownership transfer locations.

### ✅ Phase 4: Code Emitters & Native Executables (Completed)
- [x] Automatic host toolchain diagnostics (`delsafec --doctor`) with cross-platform conditional compilation in `uDelSafeToolchain.pas`.
- [x] Object Pascal emitter (`uDelSafeEmitterPascal.pas`) + automatic `fpc` invocation.
- [x] C99 emitter (`uDelSafeEmitterC.pas`) + automatic GCC invocation (MSYS2 on Windows / native on Linux/macOS).
- [x] Modern UFCS ergonomics (`my_buffer.Inspect()`).

### ✅ Phase 5: AI Mode (JSON Diagnostics & Auto-Fix) (Completed)
- [x] Implementation of `--emit-json-diagnostics` (`uDelSafeJSONDiag.pas`).
- [x] Standardized diagnostic schema with line/column spans.
- [x] Enriched move context (`moved_at`) and machine-applicable `suggested_fix` metadata.

### ✅ Phase 6: External Interoperability (`extern` & `import pascal`) (Completed)
- [x] `extern function` keyword for declaring native C functions (`puts`, `sqrt`, etc.).
- [x] `import pascal <UnitName>` for direct inclusion of Free Pascal / Lazarus units and Boss packages.
- [x] C calling convention (`cdecl`) support with dynamic/static linking (`msvcrt`/`libc`).
- [x] Contract (`contract require / ensure`) support on `extern` functions.

### ✅ Phase 7: Official VS Code Extension for DelSafe (`.dels`) (Completed)
- [x] Extension package created in `editors/vscode/` with TextMate syntax highlighting.
- [x] Complete snippets for `module`, `contract`, `record`, `enum`, `match`, `extern`, `if`, etc.
- [x] JSON diagnostic integration (`--emit-json-diagnostics`) surfaced in the VS Code *Problems* panel with suggested fixes.
- [x] Integrated commands for compiling via Pascal and C99 backends directly from the editor.

### ✅ Phase 8: Standard Library (`std/`) & Module Resolution (Completed)
- [x] Automatic recursive resolution of `import <Module>` in `delsafec` (local directories and `std/`).
- [x] `std/math.dels`: Constants and core mathematical routines (`Abs`, `Max`, `Min`, `Clamp`, `Pow`, `SqrtSafe`).
- [x] `std/strings.dels`: String manipulation and validation utilities.
- [x] `std/io.dels`: Safe I/O types and routines.
- [x] `std/collections.dels`: Ownership-aware data structures and UFCS methods.

### ✅ Phase 9: LSP (Language Server Protocol) & Real-Time IDE Support (Completed)
- [x] Official DelSafe LSP server in `compiler/src/uDelSafeLSP.pas` under `delsafec --lsp`.
- [x] JSON-RPC protocol with HTTP-style framing (`Content-Length: ...\r\n\r\n{...}`) in pure UTF-8 via `fpjson`.
- [x] Real-time diagnostics (`textDocument/publishDiagnostics`) wired to Lexer, Parser, TypeChecker, and Borrow Checker.
- [x] Smart autocomplete (`textDocument/completion`) for ownership keywords (`borrow`, `take`, `mut`), primitive types, monads, and local AST symbols.
- [x] Hover tooltips (`textDocument/hover`) documenting borrow/ownership semantics, signatures, and contracts.
- [x] Go-to-Definition (`textDocument/definition`) resolving functions, records, and enums across source files.
- [x] VS Code / Antigravity IDE client integration (`editors/vscode/extension.js` v0.9.0).

---

### ✅ Phase 10: Developer Experience & Project Management (`init`, `build`, `run`) (Completed)
- [x] `delsafec init [name]` / `delsafec new`: Structured project scaffolding with `delsafe.json`, `src/main.dels`, `tests/`, `.gitignore`, and `README.md`.
- [x] Project Manifest (`delsafe.json`): Name, version, `entry`, default backend (`pascal` or `c`), and `output`.
- [x] Automated `delsafec build` and `delsafec run` commands with backend override (`--target=c`).
- [x] VS Code / Antigravity IDE command palette integration for init, build, and run.
- [x] Native project module in Pascal (`compiler/src/uDelSafeProject.pas`).

---

### ✅ Phase 11: Language Maturity for Self-Hosting (Completed)
- [x] Support for `Box<T>` and `Option<Box<T>>`: heap pointers with strict ownership for recursive structures (AST nodes, trees, linked lists).
- [x] Smart auto-dereferencing in Pascal (`^.` / `^`) and C99 (`->` / `*`) emitters.
- [x] Native string operations: concatenation (`+`), equality (`=`, `<>`), `Length(s)`, `CharAt(s, idx)`, `Substring(s, start, len)`.
- [x] File I/O in `std/io.dels`: `FileExists`, `ReadFile`, and `WriteFile` with FPC and GCC backends.
- [x] Collections and `StringBuilder` (`NewStringBuilder`, `Append`, `ToString`) + dynamic buffers in `std/collections.dels`.
- [x] Recursive AST & I/O validation via `08_box_and_recursion.dels` and `09_std_io_and_collections.dels`.

---

### ✅ Phase 12: Self-Hosted DelSafe Compiler (`delsafec-core`) (Completed)
- [x] Token definitions in `compiler/dels/tokens.dels`.
- [x] 100% native DelSafe lexer in `compiler/dels/lexer.dels`.
- [x] Recursive AST nodes via `Box` in `compiler/dels/ast.dels`.
- [x] Native recursive-descent parser in `compiler/dels/parser.dels`.
- [x] Native C99 emitter in `compiler/dels/emitter.dels`.
- [x] Self-hosted compiler driver in `compiler/dels/main.dels`.
- [x] Full bootstrapping: DelSafe compiler built by bootstrap `delsafec`, transpiling `.dels` programs into native executables via GCC.

---

### ✅ Phase 13: Canonical Module Validation & Hierarchical Namespaces (Completed)
- [x] **Strict 1:1 Module Name Validation (Pascal/Java-style)**: Declared `module <Name>;` must match `<Name>.dels` on disk (`E0005` on mismatch).
- [x] **Hierarchical Namespaces**: Dotted imports (e.g., `import Compiler.Dels.Tokens;` -> `compiler/dels/tokens.dels` in project or `std/`).
- [x] **Canonical Alignment**: Examples and `compiler/dels/` modules aligned to 1:1 naming.
- [x] **Dual-Backend Validation**: `examples/10_hierarchical_modules.dels` verified with 100% parity on Free Pascal and GCC.

### ✅ Phase 14: Traits & Static Polymorphism (Type-Level Contracts) (Completed)
- [x] **`trait` Declarations**: Behavioral contracts via `trait Name ... end trait;` at module or `type` level.
- [x] **Trait Implementations (`impl Trait for Type`)**: Method blocks for records with automatic `borrow self` typing.
- [x] **Strict Semantic Checking**:
  - Completeness validation (`E0046`) if a type omits required trait methods.
  - Signature matching (`E0053`) for parameters and return types.
  - Trait bound validation (`E0277`) on generic calls (e.g., `<T: Printable>`).
- [x] **Static Dispatch (*Zero-Cost Abstractions*)**: Compile-time UFCS method resolution mapped statically to `<Type>_<Method>` with zero vtables or runtime overhead.
- [x] **Static Monomorphization of Bounded Generics**: Specialized native code emitted per concrete type argument.
- [x] **Dual-Backend Validation**: Verified on Free Pascal and GCC in `examples/11_traits_and_polymorphism.dels`.

### ✅ Phase 15: Package Manager & Integrated Test Runner (`delsafec add` / `delsafec test`) (Completed)
- [x] **`"dependencies"` in `delsafe.json`**: Local `path`, `git`, and SemVer version constraints.
- [x] **`delsafec add <package>` CLI**: `--path=...`, `--git=...`, `--version=...`, synced with global cache (`~/.delsafe/cache/<pkg>`).
- [x] **Multi-Level Dependency Module Resolution**: Resolves `<dep>/`, `<dep>/src/`, and global cache cleanly.
- [x] **Integrated Native Test Runner (`delsafec test`)**: Runs tests with name filtering, millisecond latency measurement, `PASS`/`FAIL` status, and `--target=pascal|c|all`.
- [x] **Validated Sample**: `examples/12_package_manager_and_tests/` passing on Free Pascal and GCC.

---

### ✅ Phase 16: Self-Hosted Compiler Expansion (`compiler/dels/`) to Full Parity (Completed)
- [x] **Native Type Checker (`compiler/dels/typechecker.dels`)**: Native `SymbolTable`, assignment/control-flow checking, `E0001`, `E0002`, and `E0003`.
- [x] **Native Borrow Checker (`compiler/dels/borrowchecker.dels`)**: Ownership tracking (`osAvailable`, `osMoved`, `osBorrowed`, `osMutBorrowed`) detecting `E0382` and `E0502`.
- [x] **Expanded AST, Parser & C99 Emitter**: Local `var`, control flow, compound expressions, C99 comparisons, and statement blocks.
- [x] **4-Stage Self-Hosted Pipeline (`compiler/dels/main.dels`)**: `[1/4] Lexer/Parser`, `[2/4] Type Checker`, `[3/4] Borrow Checker`, `[4/4] C99 Emitter` in pure DelSafe.
- [x] **Dual-Backend Validation**: Verified on Free Pascal and GCC processing `examples/13_self_hosted_compiler_demo.dels`.

### ✅ Phase 17: Standard Library (`std/`) & Lightweight Concurrency Primitives (Completed)
- [x] **JSON Parser & Builder (`std/json.dels`)**: `JsonBuilder` and zero-allocation extractors (`ExtractString`, `ExtractInt`, `ExtractBool`, `Validate`, `HasKey`).
- [x] **Concurrency & Synchronization Primitives (`std/sync.dels`)**: `AtomicInt32`, `Mutex`, and bounded ring-buffer `Channel`.
- [x] **Networking & HTTP Protocols (`std/net.dels`)**: TCP `Socket` abstractions and HTTP request/response builders & parsers.
- [x] **Dual-Backend Validation**: Verified on Free Pascal and GCC C99 in `examples/14_stdlib_and_concurrency.dels`.

### ✅ Phase 18: Developer Tooling Polish (LSP & VS Code Extension) (Completed)
- [x] **LSP Enhancements (`compiler/src/uDelSafeLSP.pas`)**: Completion for keywords/types/traits/UFCS, full `FormatFunctionSignature`, Markdown hover for contracts/records/enums/traits, go-to-definition, and `delsafec lsp` subcommand.
- [x] **VS Code Extension (`ide/vscode/`)**: TextMate grammar, smart indentation configuration, snippets, stdio LSP client, and C99/Pascal build commands.

### ✅ Phase 19: Git Dependency Support in `delsafec add` (Completed)
- [x] **Automatic Git Clone & Cache**: `delsafec add <git-url> [--branch=...|--tag=...|--version=...]` stored in `~/.delsafe/cache/<pkg>` and replicated into `.delsafe/deps/<pkg>`.
- [x] **Recursive Transitive Dependency Resolution** with circular dependency protection and automatic restore on `build`, `run`, and `test`.

### ✅ Phase 20: Real OS Sockets & Native HTTP Server (Completed)
- [x] **Native OS Networking (`std/net.dels`)**:
  - Free Pascal backend using native `Sockets` unit (`fpsocket`, `fpbind`, `fplisten`, `fpaccept`, `fpconnect`, `fpsend`, `fprecv`, `CloseSocket`).
  - C99 backend using `WinSock2` (`-lws2_32` on Windows) and POSIX `<sys/socket.h>`.
  - Built-in primitives `SocketCreate`, `SocketListen`, `SocketAccept`, `SocketConnect`, `SocketSend`, `SocketRecv`, `SocketClose`.
- [x] **High-Performance Native HTTP & REST Server**: Zero external dependencies, request parser, structured response builders, and `std/json.dels` integration verified in `examples/15_http_server_and_sockets.dels` on Free Pascal and GCC.

### ✅ Phase 21: First-Class Interoperability (Free Pascal Units & C Headers / FFI) (Completed)
- [x] **Zero-Boilerplate Transparent Auto-Import**: Direct invocation of Pascal units (`import pascal SysUtils;`) and C headers (`import c "<math.h>";`) without manual `extern` wrappers.
- [x] **Free Pascal & C Header Support**: Automatic `uses` injection, native linking (`-lm`, `-lws2_32`), and math header redeclaration conflict prevention verified in `examples/16_pascal_and_c_interop.dels`.

### ✅ Phase 21.1: First-Class BlaiseVue Integration & Pascal Tooling Pipeline (Completed)
- [x] **Reusable Free Pascal Unit Emission (`--unit`)**: Canonical `<ModuleName>.pas` emission with clean `interface`/`implementation` sections (`uses` compatibility in 0.1s).
- [x] **Custom Output Directory (`--out-dir` / `-d`)**: Direct emission to framework directories (e.g., `.blaisevue/generated/`).
- [x] **Headless Execution (`--silent` + `--emit-json-diag`)**: Strict exit codes and structured error diagnostics for IDE/CLI tooling.
- [x] **Reactive Watch Mode (`--watch` / `-w`)**: Timestamp monitoring with atomic unit regeneration validated via `examples/17_blaisevue_component_store.dels`.

### ✅ Phase 22: Autonomous Self-Hosted Compiler Bootstrapping (`compiler/dels/`) (Completed)
- [x] **Native CLI Arguments (`ParamCount`, `ParamStr`)** with Pascal/C99 parity (`g_delsafe_argc`, `g_delsafe_argv`).
- [x] **Autonomous Driver (`compiler/dels/main.dels`)**: Parses `<file.dels> [-o output.c]`, compiled to `bin/delsafec-core.exe` and verified compiling `examples/13_self_hosted_compiler_demo.dels`.

### ✅ Phase 23: Recursive Self-Hosting (`delsafec-core` Compiling Itself) (Completed)
- [x] **Expanded Native Parser, AST, TypeChecker & C99 Emitter**: Composite `type ... = record ... end;`, top-level functions with multiple parameters, nested calls, `typedef struct`, and C prototypes validated on `examples/18_self_hosted_functions_and_structs.dels`.

### ✅ Phase 24: Native Tooling & Developer Experience (`delsafec fmt` & `delsafec test`) (Completed)
- [x] **Canonical Formatter (`delsafec fmt`)**: `uDelSafeFormatter.pas` with 4-space indentation, operator spacing normalization, literal/comment preservation, recursive directory formatting, and CI `--check` mode.
- [x] **Native Assertions (`Assert`)**: Dual-backend support (`Assert` in Pascal, `<assert.h>` in C99).
- [x] **Flexible Test Runner (`delsafec test`)**: Standalone file or filter execution with `[ PASS ]`/`[ FAIL ]` status and millisecond timings.

### ✅ Phase 25: Expanded Canonical Standard Library (`std/`) (Completed)
- [x] **`std.fs`**: `CreateDir`, `RemoveDir`, `DeleteFile`, `DirExists`, `FileSize`, and `FileInfo` with Pascal/C99 parity.
- [x] **`std.time`**: High-resolution `GetNanoseconds(): UInt64` (Windows QPC / POSIX `clock_gettime`) and `SleepMs(ms: UInt32)` plus `Timer` helpers.
- [x] **`std.json` & `std.http`**: Fast JSON builders/extractors and HTTP `Client`/`Server` abstractions validated via `examples/20_stdlib_expanded.dels`.

### ✅ Phase 26: Incremental Compilation & Object Cache (`delsafec build --incremental`) (Completed)
- [x] **Autonomous SHA-256 Change Detection (`uDelSafeIncremental.pas`)**: Tracks source files, transitive imports, and output binaries in `.delsafe/cache/build/`.
- [x] **Instant Fast-Path**: Skips parsing, type checking, emission, and native compilation (0 ms) when hashes match across both Free Pascal and GCC C99 backends; cleaned by `delsafec clean`.

### ✅ Phase 27: AST Optimizations & Release Mode (`delsafec build --release`) (Completed)
- [x] **Constant Folding & Algebraic Simplification (`uDelSafeOptimizer.pas`)**: Compile-time arithmetic, boolean short-circuiting, string literal concatenation, and identity reduction.
- [x] **Dead Code Elimination (DCE)**: Removes unreachable `if false`/`while false` branches and statements after unconditional `return`.
- [x] **Release Pipeline (`--release` / `--opt` / `-O`)**: Passes `-O3 -XX -Xs` to FPC and `-O3 -flto -s` to GCC (~13.8 KB binaries) validated via `examples/21_optimizer_and_release.dels`.

### ✅ Phase 28: LSP Expansion & VS Code Extension v1.0.0 (Completed)
- [x] **Integrated LSP Formatting (`textDocument/formatting`)**, **Safe Rename (`textDocument/rename`)**, and **Quick-Fix Code Actions (`textDocument/codeAction`)** for `borrow`/`mut borrow` and missing `std` imports.
- [x] **VS Code Extension v1.0.0**: Published manifest & `.vsix` package in `editors/vscode/`.

### ✅ Phase 29: Closed-Loop Stage 3 Self-Hosting Bootstrapping (Completed)
- [x] **`delsafec bootstrap` Command**: Stage 1 (Pascal -> `delsafec-stage1`) -> Stage 2 (`stage2_compiler.c` + `stage2_suite.c`) -> Stage 3 (`stage3_compiler.c` + `stage3_suite.c`).
- [x] **Bit-for-Bit Fixed-Point Convergence Verified**: 0 byte difference and identical SHA-256 checksums across Stage 2 and Stage 3 outputs.

### ✅ Phase 30: WebAssembly (`.wasm`) & JavaScript via `pas2js` (`--target=js` / `--target=wasm`) (Completed)
- [x] **JavaScript Target (`--target=js` / `pas2js`)**: Transpiles to Object Pascal -> clean ECMAScript + `rtl.js` with zero Node.js/bundler requirement.
- [x] **Pure WebAssembly Target (`--target=wasm`)**: Direct compilation via Clang `wasm32 -nostdlib` with optional HTML runner (`--html`).
- [x] **Flexible C Compiler Selection (`--cc=gcc|clang`)**, multi-target `"targets"` in `delsafe.json`, and 4-toolchain `delsafec --doctor`.

### ✅ Phase 31: Structured Concurrency & Async/Await Coroutines (Completed)
- [x] **`async function`, `await`, `spawn`, and `Task<T>`** with borrow-checker validation and emission across Free Pascal, C99, WebAssembly, and JavaScript (`examples/test_fase31_async/async_demo.dels`).

### ✅ Phase 32: Canonical Documentation Generator (`delsafec doc`) (Completed)
- [x] **Structured Docstrings (`///`, `@param`, `@return`)** extracting ownership modifiers and `require`/`ensure` contracts.
- [x] **Static Docs Site & Doctests (`--test`)**: Generates HTML/CSS/client search (`index.html`, `search.js`) plus Markdown (`--format=md`) and executes embedded ```delsafe code blocks (`examples/test_fase32_doc/geometria.dels`).

### ✅ Phase 33: Community Package Registry (`delsafec pkg publish` / `search`) (Completed)
- [x] **Registry Index Client & Publisher**: SHA-256 integrity hashing, SemVer compatibility (`^`, `~`, `*`, exact), `~/.delsafe/registry/index.json`, and `delsafe.lock` cryptographic lockfile integration.

### ✅ Phase 34: First-Class BlaiseVue Integration (SFC `<script lang="delsafe">`, Wasm & Zephyr Backend) (Completed)
- [x] **Subphase 34.1 — SFC `<script lang="delsafe">`, Unit Emission & Full-Stack Sharing**:
  - `delsafec emit pascal --unit --shared-runtime --out-dir=.blaisevue/generated --silent` emits clean Pascal units and shared `uDelSafeRuntime.pas` for BlaiseVue's `pas2js` pipeline, with `--source-file` / `--line-offset` / `--emit-json-diag` diagnostics and typed `TComponentThis`.
- [x] **Subphase 34.2 — Zephyr Native DelSafe Backend (`BlaiseVue/vendor/zephyr`)**:
  - Built-in HTTP/1.1 Keep-Alive + WebSocket (RFC 6455) + static SPA server with DoS timeouts, path traversal guard (`IsSafePath`), rate limiter, CORS, and OWASP security headers.
- [x] **Subphase 34.3 — WebAssembly Components (`<script lang="delsafe" target="wasm">`)**:
  - `delsafec emit wasm --manifest` compiling to freestanding `wasm32` with linear heap and `.wasm.json` export manifest.

### ✅ Phase 35: Native Shared Libraries (`.dll` / `.so` / `.dylib`) & C Header Generator (`.h`) (Completed)
- [x] **`cdylib` / `--lib` Builds** with `export function` across Free Pascal (`library ... exports`) and C99 (`__declspec(dllexport)` / `visibility("default")`).
- [x] **`delsafec emit-header`**: Generates C99/C++-compatible `.h` headers validated with Python `ctypes` and C hosts.

### ✅ Phase 36: Canonical Benchmarking Suite (`delsafec bench`) (Completed)
- [x] **Integrated Benchmark Harness**: Warm-up runs, nanosecond resolution, mean/std-dev/median/ops-per-sec statistics, multi-backend comparison tables, and `--json` export.

### ✅ Phase 37: Automatic Derive Metaprogramming (`[derive(Debug, JSON, Clone, Equals)]`) (Completed)
- [x] **Compile-Time Method Generation (`uDelSafeDerives.pas`)**: `ToString`, `ToJSON`, `Clone`, and `Equals` on `record` and `enum` types across Free Pascal and GCC C99 (`tests/02_derives_test.dels`).

### ✅ Phase 38: Canonical Static Linter (`delsafec lint`) (Completed)
- [x] **Code Smells & Style Checks**: `L001` unused variables, `L002` unused imports, `L003` dead code, `L004` unused params, `L005` redundant booleans, `L006` PascalCase naming, plus `--fix` and `--json`.

### ✅ Phase 39: Execution Profiler & Memory Leak Detector (`delsafec profile`) (Completed)
- [x] **Latency & Memory Auditing**: Compiles Pascal targets with `-gh -gl` (`heaptrc`) to catch leaks with callstacks, runs bare-metal C99 checks, and exports `--json` telemetry.

### ✅ Phase 40: Conditional Compilation, Compile-Time Eval & Optimization Attributes (`@cfg`, `comptime`, `@inline`) (Completed)
- [x] **`@cfg(...)` / `[cfg(...)]` AST Pruning (`ApplyCfgToModule`)**, compile-time division-by-zero/overflow checking (`E0301`), and `@inline(always|never)` / `@cold` hints.

---

### ✅ Open-Source Milestone: 1-Click Build & Full English Standardization (Completed)
- [x] **1-Click Bootstrap Scripts**: `build.bat`, `build.ps1`, `build.sh` compiling and verifying `delsafec`.
- [x] **English Standard Documentation & Repo Hygiene**: Root English `README.md`, canonical technical docs under `docs/`, `.gitignore` filtering build artifacts, `LICENSE`, and contribution guidelines.

---

### ✅ Phase 41: Compiler Toolchain Self-Upgrade (`delsafec upgrade`) (Completed)
- [x] **Hybrid Upgrade Architecture (GitHub Releases Binary & `--from-source`)**: `--check`, `--binary`, `--from-source`, `--version=<tag>`, `--nightly`, SHA-256 verification (`E9991`), atomic replacement with auto-rollback on Windows/POSIX, `--rollback`, and `--dry-run`.

---

### ✅ Phase 42: Canonical Counting Loops (`for ... to` / `for ... downto`) (Completed)
- [x] **Full Pipeline Support**: `to` / `downto` tokens, `TASTForStmt`, loop variable inference, BorrowChecker/Linter integration, Pascal & C99 emission, and `tests/04_for_loop_test.dels`.

---

### ✅ Phase 43: Classic Pascal Data & Control Constructs (Fixed N-D Arrays, `repeat...until`, `set of`, Subranges) (Completed)
- [x] **1D/2D/3D/N-D Fixed Arrays** with multi-index access and literal bounds checks (`E0309`).
- [x] **Post-Test Loop (`repeat ... until <cond>;`)** mapped to Pascal `repeat` and C99 `do ... while`.
- [x] **Classic Sets (`set of T`, `in`, `+`, `*`, `-`)** mapped to Pascal sets / C99 bitmasks, plus **Subrange Types** (`1..31`, `'A'..'Z'`) validated in `tests/05_fase43_arrays_repeat_set_subrange_test.dels`.

---

### ✅ Phase 44: Fine-Grained Loop Control (`break`, `continue`) & Canonical `const` Blocks (Completed)
- [x] **`break` / `continue`** validated inside loops (`E0310` outside loops) across `for`, `while`, and `repeat...until`.
- [x] **Module-Level `const` Declarations** (`skConstant` immutability, `E0384` on reassignment) validated in `tests/06_fase44_break_continue_const_test.dels`.

---

### ✅ Phase 45: Dynamic Structures, Scope Safety, Ergonomics & Systems (`array of T`, `defer`, `$"..."`, `try...except`, `unsafe`, Raw Pointers) (Completed)
- [x] **Resizable Dynamic Arrays (`array of T`)** with `SetLength`, `Length`, and `.Push`.
- [x] **Deterministic Scope Cleanup (`defer`)** in LIFO order before any exit path.
- [x] **Compile-Time String Interpolation (`$"..."`)** and **`try ... except` / `raise`**.
- [x] **Unsafe Boundary Blocks (`unsafe ... end;`) & Raw Pointers (`^T`, `@var`, `ptr^`, `nil`)** enforced via `E0312` (`tests/07_fase45_dynarray_defer_interp_try_ptr_test.dels`).

---

### ✅ Phase 46: Bitwise Operators, `for..in` Iteration, Universal `match`, `var`/`let` Ergonomics & Maps (`map[K]V`) (Completed)
- [x] **Bitwise Operators (`shl`, `shr`, `xor`, `and`/`or`/`not`)** + hex (`$FF` / `0xFF`) and binary (`%1010` / `0b1010`) literals.
- [x] **`for item in collection`**, full **Pattern Matching (`match`)**, multi-var declarations + type inference, and associative **Maps (`map[K]V`)** (`tests/08_fase46_bitwise_forin_match_var_map_test.dels`).

---

### ✅ Phase 47: Array Literals, Map Iteration, System Casts & `String[i]`, Compound Assignments & Full `Option<T>` / `Result<T, E>` (Completed)
- [x] **Array Literals (`[10, 20, 30]`) + `.Pop()` / `.Clear()`**, **`for k, v in map`**, explicit numeric/system casts (`Ord`, `Chr`, `SizeOf`, `s[i]`), `+=`/`-=`/`*=`/`Inc`/`Dec`, value `Option<T>`/`Result<T, E>`, and simple type aliases (`tests/09_fase47_arrlit_mapfor_casts_compassign_option_alias_test.dels`).

---

### ✅ Phase 48: Multi-Value/Range `match`, Inline `if..then..else` Expressions, String/Math Intrinsics, Slices & Named Constructors / `Default(T)` (Completed)
- [x] **Comma Lists & Inclusive Ranges in `match`**, inline ternary **`if cond then a else b`**, String/Math UFCS intrinsics, dynamic array `.Delete`/`.Insert`/`.Slice`, named record constructors, and `Default(T)` (`tests/10_fase48_matchrange_ifexpr_strmath_arrslice_default_test.dels`).

---

## 🔎 Complete Language Gap Audit & Execution (Phases 49–56)

### ✅ Phase 49: 1. Type System, Generics & Algebraic Data Types (ADTs) (Completed)
- [x] **1.1 Tagged-Union Enums with Payloads (Real ADTs)** with positional/named constructors and pattern destructuring (`case Shape.Rect(let w, let h) =>`).
- [x] **1.2 Multi-Parameter Generic `Record<T, U>` & Compound Monomorphization**.
- [x] **1.3 Value-Based `Option<T>` & `Result<T, E>`** for records and ADTs (`tests/language/types/adt_generics_monads_test.dels`, 25/25 PASS).
- [x] **1.4 Anonymous Tuples (`(Int32, String)`) & Destructuring (`let (a, b) := ...`)** with static arity checks (`E0308`).
- [x] **1.5 Function Types (Callbacks) & Closures/Lambdas** (`fn(x: Int32) => ...`, captured closures, curried calls `MakeAdder(50)(7)` in `tests/language/types/tuples_and_closures_test.dels`, FPC 25/25 | C99 25/25 PASS).

### ✅ Phase 50: 2. Design-by-Contract (`contract` / `require` / `ensure`) (Completed)
- [x] **2.1 Runtime Enforcement of `ensure` Postconditions** before every return path on both backends.
- [x] **2.2 Special `result` Identifier in `ensure` & Generic Contracts** (`tests/11_fase50_56_contracts_ensure_ufcs_lit_fmt_header_test.dels`).

### ✅ Phase 51: 3. Expressions, Operators & Control Flow (Completed)
- [x] **3.1 Fast Error Propagation (`?` / `try expr`)** for compatible `Result` and `Option` returns.
- [x] **3.2 Expression `match` & Pattern Guards (`if` / `when`)**.
- [x] **3.3 Inline `let` / `var` Anywhere Inside `begin..end` and Nested Blocks**.
- [x] **3.4 `div`, `/=`, `mod=`, `&=`, `|=`, `^=`, `<<=`, `>>=` Operators**.
- [x] **3.5 Map Literals (`["a": 1, "b": 2]`, `[:]`) & Full Char/String Escapes** (`tests/12_fase51_tryop_matchexpr_inlinevar_divcomp_maplit_test.dels`, 12/12 PASS).

### ✅ Phase 52: 4. Borrow Checker & Memory Lifecycle (Completed)
- [x] **4.1 Post-Inference Borrow Checker Integration & Monomorphized Generic Validation**.
- [x] **4.2 Restoring `vsBorrowedMut` & Disjoint Field Borrows** (`obj.a` vs `obj.b`).
- [x] **4.3 Heap Cleanup in C99 (`Free`/`Dispose` & RAII/`Drop`)** for `Box<T>`, dynamic arrays, maps, and temporary strings.

### ✅ Phase 53: 5. Concurrency (`async` / `await` / `spawn` / `yield`) & `std/sync.dels` (Completed)
- [x] **5.1 Real OS Threads for `spawn`/`await` & `yield`**: `BeginThread`/`WaitForThreadTerminate` in FPC; `CreateThread`/`pthread_create` (`-pthread`) in C99; typed `Task<T>`/`Task<Void>` handles and cooperative `yield;`.
- [x] **5.2 Real Synchronization & Bounded Generic `Channel<T>`**: Hardware `AtomicInt32` (`Interlocked*` / `__atomic_*`), OS `Mutex`, and thread-safe ring-buffer `Channel<T>` validated in `tests/language/concurrency/threads_sync_channels_test.dels` (`FPC 27/27 | C99 27/27 PASS`).

### ✅ Phase 54: 6. Module System, Visibility, Inherent Methods & Derive `FromJSON` (Completed)
- [x] **6.1 Import Aliases (`import X as Y;`), Visibility (`pub` / `priv` with `E0603`), & Qualified Access**.
- [x] **6.2 Direct Inherent `impl Type` Blocks** (`Self`, UFCS calls, and static associated methods like `Vector2D.New(3, 4)`).
- [x] **6.3 Expanded `[derive(Debug, JSON, Clone, Equals)]` & Auto-Generated `FromJSON`** (`tests/13_fase54_modules_pub_inherent_impl_derives_fromjson_test.dels`, 13/13 PASS).

### ✅ Phase 55: 7. Standard Library (`std/*.dels`) & System Intrinsics (Completed)
- [x] **7.1 Advanced Strings & Conversions** (`Split`, `Join`, `PadLeft`, `PadRight`, `RepeatStr`, `StrToFloat`, `TryStrToInt`, `TryStrToFloat`).
- [x] **7.2 Complete Math Intrinsics** (`Sqrt`, `Floor`, `Ceil`, `Round`, `Pow`, `Exp`, `Log`, `Sin`, `Cos`, `Tan`, `Atan2`, `RandomInt`, `RandomFloat`).
- [x] **7.3 Console, Environment Variables & File System** (`Print`, `ReadLn`, `GetEnv`, `SetEnv`, `ListDir`, `CopyFile`, `RenameFile`).
- [x] **7.4 Structured JSON Parser in `std/json.dels`** (`ExtractObject`, `ExtractArray`, `ArrayLength`, `ArrayGet*`, `Float64`, verified in `tests/16_fase55_stdlib_intrinsics_json_test.dels`, 16/16 PASS).
- [x] **7.5 On-Demand Embedded Runtime / Tree-Shaking** shrinking minimal templates to ~32 lines (Pascal) / ~64 lines (C99).
- [x] **7.6 Framework-Agnostic `delsafec new` / `init` Build Directories** (`build/pascal`, `build/c`, `build/units`).
- [x] **7.7 Project-Named Entrypoint in `delsafec new`** (`src/<project>.dels` + `tests/<project>_test.dels`).

### ✅ Phase 56: 8. Compiler Tooling Hardening (`fmt`, `emit-header`, `lexer`) (Completed)
- [x] **8.1 Canonical Formatter Fix (`delsafec fmt`)** for compound operators, generic brackets, unary `-`, and nested structured blocks.
- [x] **8.2 Complete C Header Export (`delsafec emit-header`)** including `enum`, type aliases, subranges, and fixed arrays.
- [x] **8.3 Direct Postfix/UFCS on Literals & Parenthesized Expressions** (`55.Clamp(0, 40)`, `"  delsafe  ".Trim()`, `"DelSafe"[0]`, validated in `tests/11_fase50_56_contracts_ensure_ufcs_lit_fmt_header_test.dels`, 11/11 PASS).

---

### ✅ Phase 57: Ada + Object Pascal Syntax Evolution (`procedure`, `return T is`, `end Name;`, Structured `interface`/`implementation` Units — Clean Cutover) (Completed)

> **Design Decisions (No Legacy Backward Compatibility)**:
> - **Rust-Style Ownership Parameters Preserved**: Explicit ownership modifiers (`borrow`, `mut borrow`, `take`) remain required and support grouped declarations (`function Distance(borrow a, b: Point) return Float64;`).
> - **Hard Syntax Cutover**: Legacy syntax (`function ...: Type`, `function ...: Void`, anonymous `end;` on routines/modules, units without `interface`/`implementation`) is rejected cleanly.

- [x] **57.1 Strict Tokens, AST & Parser (`procedure`, `return T is`, `end Name;`, `end Module.`)**.
- [x] **57.2 Structured Object Pascal Unit Layout (`interface`, `implementation`, `initialization`, `finalization`) & Semantics**.
- [x] **57.3 Tooling Updates (`fmt`, `lint`, `doc`, `derives`, `delsafec new`)**.
- [x] **57.4 Full Repository Cutover & Test Suite (`tests/15_fase57_ada_syntax_units_test.dels`, 15/15 PASS on FPC and C99)**.

---

### ✅ Phase 58: Typed Block/Declaration Endings (`end if;`, `end while;`, `end record;`, ...) & Flattened `else if` (Completed)

> **Design Decisions (Clean Cutover, No `elsif`)**:
> - **Flattened `else if`**: Conditional chains use `else if <cond> then ...` and close with a single `end if;` at the end of the entire chain.
> - **Mandatory Typed Endings**: `end if;`, `end while;`, `end for;`, `end match;`, `end try;`, `end unsafe;`, `end asm;`, `end record;`, `end enum;`, `end trait;`, `end impl;` (`repeat ... until` continues closing with `until`; bare `end;` is rejected).

- [x] **58.1 Lexer & Parser (`uDelSafeLexer.pas`, `uDelSafeParser.pas`)**.
- [x] **58.2 Tooling (`uDelSafeFormatter.pas`, `uDelSafeProject.pas`, `uDelSafeLSP.pas`, VS Code Snippets)**.
- [x] **58.3 Full Repository Migration (`std/`, `tests/`, `examples/`, `docs/course/`)**.
- [x] **58.4 Test Suite & Dual-Backend Verification (`tests/17_fase58_typed_end_and_elseif_test.dels`, 17/17 PASS on FPC and C99)**.

---

### ✅ Phase 59: Native Ecosystem Integration — MSYS2 / `pkg-config`, Auto DLL Bundling & `fppkg`/Lazarus OPM (Completed)

> **Goal**: Leverage native C/C++ packages (via MSYS2/`pacman` + `pkg-config` on Windows and system managers + `pkg-config` on Linux/macOS) and Pascal packages from `fppkg`/Lazarus OPM seamlessly.

- [x] **59.1 Universal C Library Resolution via `pkg-config`** (`"system_libs"` in `delsafe.json`, `--sys-lib=<lib>`).
- [x] **59.2 MSYS2 `pacman` Integration (`delsafec pkg add-sys <lib>`) & Automatic Windows DLL Bundling (`BundleMSYS2Dlls`)**.
- [x] **59.3 Free Pascal `fppkg` & Lazarus OPM Discovery** (`"pascal_packages"`, `--fpc-pkg=<pkg>`, `delsafec pkg add-fpc <pkg>`).
- [x] **59.4 `extern c "<lib>"` Auto-Linking & Transitive Native Dependency Propagation** (`tests/language/ffi/msys2_sqlite3_autolink_test.dels`, FPC 28/28 | C99 28/28 PASS).

---

### ✅ Phase 60: Complete Self-Upgrade System (`delsafec upgrade`), Multiplatform Releases & Official Installers (Completed)

- [x] **60.1 `delsafec upgrade` Hardening & Full Atomic Update (`uDelSafeUpgrade.pas`, `delsafec.lpr`)**:
  - Atomic update of both executable (`bin/delsafec`) and standard library (`std/*.dels`) with `.bak` / `std.bak` backup and full `--rollback`.
  - Safe Windows binary lock handling during `--from-source`, `nightly` channel (`--nightly` / `--channel=nightly`), mandatory SHA-256 verification by default (`E9991`, `E9992`, `--allow-unsigned`), offline `--url=file:///...`, POSIX `chmod +x`, local `~/.delsafe/update_check.json` cache, and unified `-V` / `--version`.
- [x] **60.2 Multiplatform Release Packaging & CI/CD (`scripts/package_release.*`, `.github/workflows/release.yml`)**:
  - Cross-platform `.zip`/`.tar.gz` + `.sha256` + `SHA256SUMS.txt` builders and automated GitHub Releases on `v*.*.*` tags, weekly `nightly` schedule, and `workflow_dispatch`.
- [x] **60.3 Official Multiplatform Installers (`scripts/install.ps1`, `scripts/install.sh`)**:
  - Installs into `~/.delsafe/bin` + `~/.delsafe/std` with SHA-256 validation, `--nightly`/`--version`, and `PATH` configuration, verified offline across check, nightly, invalid/missing checksum errors, full upgrade, and rollback.

---

### ✅ Phase 61: Freestanding / Bare-Metal Systems Programming, Modular C99/FPC Units, Linter `L007` & Freestanding Test Suite (Completed)

- [x] **61.1 Freestanding Profile & Low-Level Systems Primitives**:
  - Added `--freestanding` (`--hosted` / `--no-freestanding` overrides), `"profile": "freestanding"` in `delsafe.json`, `@cfg(freestanding)` / `@cfg(hosted)` / `@cfg(profile = "...")`, semantic guard `E0950`, `USize`/`ISize`/`CStr`, `PtrFromAddr<T>(addr)`, `AddrOf(ptr)`, explicit `expr as TargetType` casts, `packed record` / `@packed`, `extern asm`, `@func`, and Free Pascal `--unit --freestanding` (`DelSafePanic` lowering without `SysUtils`).
- [x] **61.2 Bare-Metal C99 Modular Units (`--unit --freestanding`)**:
  - Emits paired zero-libc `.h` + `.c` units (`<stdint.h>`, `<stdbool.h>`, `<stddef.h>`), `static` private symbol isolation, C99 `= {0}` zero-initialization without external `memset`, `DELSAFE_EXPORT`, `DelSafePanic` contracts/assertions, and conservative `-masm=intel` inline `asm` lowering (`E0951` on unsupported instructions).
- [x] **61.3 Static Linter Rule `L007` (`ptr-from-addr-style`) & 3-Level Configuration**:
  - Configurable via global `lint` + path-matched `lint.overrides` in `delsafe.json`, `@allow(ptr-from-addr-style)` / `@allow(L007)` attributes, and `--ptr-style=both|intrinsic|cast` on `delsafec lint`, with recursive directory linting and `--fix` auto-conversion.
- [x] **61.4 Dedicated `tests/freestanding/` Unit Test Suite & Frontend Fixes**:
  - Integrated cross-platform in-memory `--unit --freestanding` verification for Pascal and C99 into `delsafec test` (`tests/freestanding/`, `tests/fixtures/freestanding_ports_helper.dels`; `FPC 35/35 | C99 36/36`), and resolved `extern asm` lexing (`uDelSafeLexer.pas`) plus trailing attribute forwarding after `const` sections (`uDelSafeParser.pas`).

---

### ✅ Phase 62: Advanced Bare-Metal & Systems Programming Extensions (Completed)

- [x] **62.1 Volatile MMIO Primitives**: `VolatileRead<T>(ptr)` / `VolatileWrite<T>(ptr, val)` (`E0312` outside `unsafe`, `*(volatile T*)` in C99 and `{$PUSH}{$OPTIMIZATION OFF}` typed helpers in Free Pascal) preserving memory-mapped I/O reads and writes across optimization levels (`tests/language/memory/volatile_align_test.dels`, `tests/compile_fail/unsafe_volatile_*_fail.dels`, `tests/freestanding/baremetal_unit_test.dels`).
- [x] **62.2 Explicit Alignment & Linker Sections**: Power-of-two `@align(N)` and `@section("...")` attributes on records, module variables, and routines (`__attribute__((aligned(N), section("...")))` in C99, `{$CODEALIGN ...}` in Free Pascal) for 4 KB page tables, GDT/IDT tables, DMA buffers, and custom boot/kernel sections.
- [x] **62.3 Low-Level Routine Attributes & Typed C-ABI Function Pointers**: `@noreturn` (e.g., `DelSafePanic`, halt loops), `@naked`, and typed C-ABI function pointers inside `packed record` for driver, ISR, syscall, and VFS dispatch tables (`cdecl function/procedure`, `extern c function/procedure`, `tests/language/memory/cabi_fnptr_and_attrs_test.dels`, `tests/freestanding/baremetal_unit_test.dels`, `tests/compile_fail/{noreturn_with_return_fail,naked_non_asm_fail,cfn_non_cdecl_fail}.dels`).
- [x] **62.4 Freestanding Atomics & Memory Fences**: Intrinsics (`AtomicLoad<T>`, `AtomicStore<T>`, `AtomicExchange<T>`, `AtomicFetchAdd<T>`, `AtomicFetchSub<T>`, `AtomicCompareExchange<T>` for `Int32`/`UInt32`/`Int64`/`UInt64`/`ISize`/`USize`/`Pointer`/`^T` gated by `unsafe` via `E0312` and disambiguated from `Sync.Atomic*`, plus safe `MemoryFence()`, `ReadFence()`, `WriteFence()`, `CompilerFence()`, `CpuRelax()`) lowered to zero-header `__atomic_*` / `pause` in C99 and `{$IFDEF CPUX86_64}` inline Intel assembly (`lock xadd`/`lock cmpxchg`/`xchg`/`mfence`/`lfence`/`sfence`/`pause`) + portable `Interlocked*`/barrier fallbacks in Free Pascal (`tests/language/memory/atomic_and_fence_test.dels`, `tests/freestanding/baremetal_unit_test.dels`, `tests/compile_fail/{unsafe_atomic_load_fail,atomic_unsupported_type_fail,atomic_fetch_add_pointer_fail}.dels`).
- [x] **62.5 Zero-Allocation Views & Layout Introspection**: Non-owning `Span<T>` / `Slice<T>` (pointer + length with bounds checks, `SpanFromPtr<T>`, `SpanFromArray` / `.AsSpan()`, `SubSpan`, `for x in span`, freestanding-safe Copy semantics) and `comptime` `AlignOf(T)` / `AlignOf<T>()` / `OffsetOf(Rec, field)` for Multiboot, ACPI, and wire-format parsing without heap allocation (`tests/language/memory/span_and_layout_test.dels`, `tests/freestanding/baremetal_unit_test.dels`, `tests/compile_fail/{unsafe_span_from_ptr_fail,offsetof_unknown_field_fail,span_readonly_len_fail}.dels`).
- [x] **62.6 Unions & Hardware Descriptor Ergonomics**: POD `union` / `packed union` records with `@align(N)` support (safe direct writes, `unsafe`-gated field reads via `E0312`, C99 `typedef union` and Free Pascal variant `case Integer of` records, Copy semantics) plus zero-overhead 64-bit bit-layout intrinsics (`BitMask`, `BitTest`, `BitSet`, `BitClear`, `BitExtract`, `BitInsert`) for PTEs, GDT/IDT descriptors, and hardware registers (`tests/language/memory/union_and_bits_test.dels`, `tests/freestanding/baremetal_unit_test.dels`, `tests/compile_fail/{unsafe_union_read_fail,union_managed_field_fail,union_positional_ctor_fail}.dels`).

---

### ✅ Phase 63: Library Scaffolding (`--lib`) & Remote `delsafe-ecosystem` Registry Sync (Completed)

> **Goal**: Transition `delsafec search` and `delsafec pkg add <name>` from local-only `~/.delsafe/registry/` storage to live synchronization with `affonsoelias/delsafe-ecosystem` and real cryptographic lockfile tracking.

- [x] **63.1 Library Project Template (`delsafec new --lib <name>`)**:
  - Added `--lib` (`--author=`, `--license=`, `--repo=`) to `delsafec new` / `init` (`HandleProjectInit` in `uDelSafeProject.pas`, `compiler/delsafec.lpr`), scaffolding structured Units (`interface ... implementation ... end <name>.`), `delsafe.json` (`type: "lib"`, `author`, `license`, `repository`, `paths.delsafe`, `outputs.as_unit: true`), `LICENSE`, and `tests/<name>_test.dels` importing and exercising the library unit across both FPC and C99 backends.
- [x] **63.2 Remote Registry Client (`uDelSafeRegistry.pas`)**:
  - Implemented `SyncRegistryIndex` and `GetEffectiveRegistryUrl` fetching and caching `affonsoelias/delsafe-ecosystem` `registry/index.json` (`--registry=` / `DELSAFE_REGISTRY_URL` / `file:///` override) with `remote_index_cache.json` offline fallback and empty initialization without hardcoded mock entries.
  - Extended `FetchPackageFromRegistry` to materialize packages from `git`/`repository` (`tag`/`commit` + traversal-safe `subdir`), `tarball_url` (with pre-extract `sha256` verification and `tar` extraction), and local registry storage.
- [x] **63.3 Real Lockfile Digests & SemVer Conflict Detection (`uDelSafeProject.pas`)**:
  - Recorded real 40-char Git commit SHAs and computed `sha256-<hash>` content checksums (`ComputePackageChecksum`) in `delsafe.lock` (`UpdateLockfile`) across `add`, `restore`, and `update` flows.
  - Enforced real disk `sha256-...` verification and implemented `CheckTransitiveSemVerConflicts` (`AreVersionRequirementsCompatible` supporting `^`, `~`, `>=`, `<=`, `>`, `<`, comma ranges) in `delsafec pkg audit`, failing with exit code 1 on tampering or incompatible transitive constraints.

---

### ✅ Phase 64: Automated Package Publishing (`delsafec pkg publish`) & Ecosystem CI (Completed)

- [x] **64.1 Pre-Publish Validation Gate**:
  - Verify required `delsafe.json` fields (`name`, SemVer `version`, `license`, `description`, `repository` for remote mode, valid Unit `entry` with `interface` + `implementation`), enforce clean Git working tree (unless `--allow-dirty`) and pushed `v<version>` tag (`git ls-remote`, unless `--no-verify` or `--local`), and run `--check-only` + `delsafec test --target=all` (opt-out via `--no-verify`).
- [x] **64.2 Remote vs. Local Publish Modes**:
  - Scoped `~/.delsafe/registry/` publishing explicitly to `--local` (or `--registry=local`) for offline testing.
  - Default `delsafec pkg publish` generates the signed registry metadata entry (saving `.delsafe/publish/<name>-<ver>.json` or `--out-entry=<file>`) and opens an automated Pull Request against `affonsoelias/delsafe-ecosystem` via `gh` CLI (`GH_EXE`, `DELSAFE_ECOSYSTEM_LOCAL_REPO`) or `DELSAFE_REGISTRY_TOKEN` GitHub REST API fallback, supporting `--dry-run`, `--subdir=`, and `--ecosystem-repo=`.
- [x] **64.3 `delsafe-ecosystem` PR Verification Workflow**:
  - Created standalone verifier `scripts/verify_registry_entry.py` and GitHub Actions workflow `docs/ecosystem/verify-registry-pr.yml` validating `registry/index.json` schema, cloning target Git tags or downloading tarballs, verifying byte-for-byte ASCII-ordinal SHA-256 checksum parity with `ComputePackageChecksum`, and running `--check-only` + `delsafec test --target=all` on Linux and Windows.

---

### ✅ Phase 65: FFI ABI Hardening & C Interoperability Enhancements (Completed)

> **Goal**: Eliminate ABI mismatches and untyped assumptions when wrapping real-world C libraries (SQLite, Raylib, SDL2, OpenSSL, libpq, zlib) and exporting DelSafe libraries to C/C++/Python.

- [x] **65.1 Typed Foreign Signatures & ABI Scalar Aliases**:
  - Replaced the silent `Float64` fallback in `TDelSafeTypeChecker` with strict `E0425` diagnostics requiring explicit typed `extern c` / `extern pascal` declarations for foreign functions.
  - Added C ABI scalar types (`CChar`, `CShort`, `CInt`, `CUInt`, `CLong`, `CULong`) across C99 (`char`/`short`/`int`/`unsigned int`/`long`/`unsigned long`), Free Pascal (`ShortInt`/`SmallInt`/`LongInt`/`LongWord` and target-aware `TDelSafeCLong`/`TDelSafeCULong`), and `emit-header` (`tests/language/ffi/cabi_types_and_cstr_test.dels`, `tests/compile_fail/undeclared_foreign_fn_fail.dels`).
- [x] **65.2 Layout Attributes, Variadics & Symbol Aliasing**:
  - Added `@repr(C)` and `@repr(C, packed)` alongside `packed record` / `@packed`, `@align(N)`, typed C-ABI function pointers (`cfn(...)`), and `union` support (`{$PUSH}{$PACKRECORDS C}`...`{$POP}` in FPC; natural/packed C layout in C99).
  - Added C variadic `extern c` declarations (`...` in DelSafe/C99 and `cdecl; varargs;` in FPC with `E0308`/`E0061` validation and portable CRT binding).
  - Added `@link_name("c_symbol")` for both `extern c` and exported routines (`__asm__` with `__APPLE__` prefix handling in C99; `external ... name` / `public name` / `exports` in FPC) plus static archive resolution and linking for `.a` / `.lib` (`{$LINKLIB ...}` + `-Fl` in FPC; direct archive arguments in GCC/Clang) (`tests/language/ffi/ffi_repr_varargs_linkname_test.dels`, `variadic_non_extern_fail.dels`, `variadic_too_few_args_fail.dels`).
- [x] **65.3 Safe `CStr` / `String` Ownership Boundaries**:
  - Kept borrowed `CStr` pointers strictly separated from managed `String` values (`E0308` on implicit `CStr -> String`), adding hosted-only `CStrToString(cs)` (fresh owned copy, `nil`-safe `""`) and `StringAsCStr(borrow s)` conversion intrinsics across both backends (`tests/language/ffi/cabi_types_and_cstr_test.dels`, `tests/compile_fail/cstr_implicit_to_string_fail.dels`).
- [x] **65.4 `delsafec emit-header` Fixes & Completeness (`uDelSafeHeaderGen.pas`)**:
  - Aligned `owBorrow` (by-value matching C99 ABI) and `owMutBorrow` pointer parameters in `BuildFuncPrototype`.
  - Added `FormatCDeclarator` for fixed-size array fields/aliases (`array[N] of T`), C function-pointer callbacks (`cfn(...)`), and `DelSafeSpan_<T>` structs (`Span<T>`/`Slice<T>`), plus `union`/`DELSAFE_PACKED`/`DELSAFE_ALIGNED(N)` structs, exported literal `const` `#define`s, `DELSAFE_STDCALL`, `DELSAFE_NORETURN`, `, ...` variadics, and `@link_name` symbol names.

---

### ✅ Phase 66: Automated Binding Generator (`delsafec bindgen`) (Completed)

- [x] **66.1 C Header Binding Generator (`delsafec bindgen <header.h>`)**:
  - Invokes host `clang -Xclang -ast-dump=json -fsyntax-only` (supporting `-I<dir>`, `--lib <lib>`, `--module <name>`, `-o` / `--out=<out.dels>`, `--stdout`) to generate self-contained DelSafe Units (`.dels`) containing literal `#define` constants, `@repr(C)` / `@repr(C, packed)` records, unions, enums, opaque handle records, `cdecl` callback aliases, variadics `...`, `import link`, and `extern c` declarations.
- [x] **66.2 Pascal Unit Interface Generator (`delsafec bindgen --pascal <Unit.pas>`)**:
  - Parses Free Pascal `interface` sections (auto-detected for `.pas`/`.pp`/`.inc` or explicit `--pascal`) to generate typed `import pascal` / `extern pascal` DelSafe wrapper units mapping Pascal scalar types, `const`/`var` parameters to `borrow`/`mut borrow`, `AnsiString`/`String`, `PChar` (`CStr`), enums, records, and constants.

---

### ✅ Phase 67: Advanced Free Pascal, Lazarus & BlaiseVue Interoperability (Completed)

- [x] **67.1 Lazarus `.lpk` & Boss Package Resolution (`delsafec pkg add-fpc`)**:
  - Extended `ResolvePascalPackagePaths` (`uDelSafeToolchain.pas`) beyond `fppkg` / OPM folders to parse Lazarus `.lpk` XML manifests (`<OtherUnitFiles>`, `<UnitOutputDirectory>`, `<IncludeFiles>`, `<PackageName>`, wiring `-Fu` and `-Fi`) and Boss (`boss.json` / `modules/`), unlocking Horse, ZeosLib, Synapse, Indy, DataSet-Serialize, and Lazarus component packs.
- [x] **67.2 Qualified `import pascal` & Typed External Pascal Classes**:
  - Added `import pascal UnitName as Alias;`, `@cfg(...)`-guarded `import pascal` and `extern pascal class <Name> [from "<Unit>"] ... end class;` bindings (constructors, methods, `.Free`) with `borrow` (`const`), `mut borrow` (`var`), and `out` (`owOut`) parameter mapping.
  - Emits clear compile-time diagnostic `E0701` (`delsafec --explain E0701`) when unguarded `import pascal` / `extern pascal` is compiled for `--target=c` or `--target=wasm`.
- [x] **67.3 Seamless Consumption of DelSafe Units from Pascal / Lazarus / BlaiseVue**:
  - Enforced strict visibility mapping (`pub` in `interface`, `priv` hidden in `implementation` with transitive public type promotion) on `delsafec emit pascal --unit`.
  - Added `delsafec emit pascal --lpk` (`--pkg-name=<Name>`) to generate an installable Lazarus package (`.lpk`) bundling generated units and `uDelSafeRuntime.pas` (`--shared-runtime`).
  - Added `--pascal-helpers` emission generating `{$modeswitch typehelpers}` Object Pascal `record helper` wrappers so UFCS DelSafe methods (`user.ToJSON`) work with dot-notation in Free Pascal.

---

### ✅ Phase 68: C99 Safety Verification — Sanitizers (ASan/UBSan) & Fuzzing (Completed)

> **Goal**: Independently verify memory safety, absence of undefined behavior, and parser/runtime resilience in C99 code emitted by `delsafec` across real-world workloads (such as Zephyr and systems libraries).

- [x] **68.1 Sanitizer Build & Test Modes (`--sanitize=address|undefined|all`)**:
  - Added `--sanitize=address|undefined|all` across `build`, `run`, `test`, `fuzz`, and standalone compilation in `compiler/delsafec.lpr`, plus toolchain probing and `-O1` debug-frame overrides (`ProbeSanitizerFlags`, `HasSanitizerFlags` in `uDelSafeToolchain.pas`, with automatic MinGW trap-mode UBSan fallback on Windows).
  - Verified all 61 C99 tests passing under `--target=c --sanitize=undefined` on both GCC (`61/61`) and Clang.
- [x] **68.2 Integrated Fuzzing Harness (`delsafec fuzz` / `libFuzzer`)**:
  - Added `uDelSafeFuzzer.pas` (`LLVMFuzzerTestOneInput` for Clang `-fsanitize=fuzzer,address,undefined` and portable C99 `--replay` seed-corpus harness for all platforms including Windows).
  - Created seed corpora and fuzz targets (`tests/fuzz/json_parser_fuzz.dels` with 4 seeds; `tests/fuzz/http_parser_fuzz.dels` with 5 seeds), both passing UBSan corpus replay with `0 crashes`.
- [x] **68.3 Compiler & Runtime Hardening CI Gate**:
  - Added the `hardening-and-diff` Linux workflow job in `.github/workflows/ci.yml` running `test --diff`, `test --target=c --sanitize=all`, `--replay`, and 5s `libFuzzer` runs on JSON and HTTP parser fuzz targets.
- [x] **68.4 Dual-Backend Differential Testing (Free Pascal vs. C99)**:
  - Added `delsafec test --diff` (`HandleDifferentialTest` and `RunProcessCaptureExact`), asserting identical compile diagnostics (`compile_fail/`), freestanding emit parity, exit codes, and byte-for-byte stdout (`60/60 identical | 0 diverged | 1 skipped`).

---

### ✅ Phase 69: Debugging Experience — C99 `#line` Source Maps & Native DWARF Debugging (Completed)

> **Goal**: Enable breakpoints and stack traces directly on `.dels` source files in GDB, LLDB, and VS Code.

- [x] **69.1 C99 `#line` Source Directives (`uDelSafeEmitterC.pas`)**:
  - Added per-module `.dels` source file tracking on `TASTModule` (`SourceFile` / `ModuleFiles`) and emitted normalized `#line <line> "<file.dels>"` directives under `--debug` / `-g` (with `--no-line-directives` opt-out) across functions, `impl`/derived methods, lambdas, `main`, `contract require`/`ensure` checks, and statements, verified across multi-file imports (`helper_mod.dels` + `debug_demo.dels`).
- [x] **69.2 Native Debug Symbol Integration & IDE Recipes**:
  - Wired `-O0 -g` (`-O2 -g` when combined with `--release`) for GCC/Clang and `-O- -gw -gl` (`-O2 -gw -gl` with `--release`) for Free Pascal in `uDelSafeToolchain.pas`, verified DWARF `.dels` line tables via `objdump --dwarf=decodedline` (`51` C99 matches / `48` FPC matches) and live GDB `.dels` breakpoints/backtraces, and added `.vscode/tasks.json`, `.vscode/launch.json` (GDB, CodeLLDB, Pascal DAP), and `docs/user-guide/DEBUGGING.md`.

---

### ✅ Phase 70: Cross-Compilation Toolchain (`Windows -> Linux x86_64 / aarch64`) (Completed)

> **Goal**: Produce Linux production binaries (e.g., Zephyr services for VPS and Oracle Cloud ARM) directly from Windows or macOS development machines.

- [x] **70.1 Cross-Target CLI Flags & Manifest Support**:
  - Added `--os=linux|windows|macos`, `--arch=x86_64|aarch64`, `--target-triple=...`, `--libc=musl|gnu`, `--sysroot=<dir>`, `--cross-tool=auto|zig|clang|docker`, `--static`, and `--docker-image=...` across CLI (`build`, `run`, `emit`, standalone) and `delsafe.json` (top-level, `"cross": {}`, and per-`targets[]`), plus automatic C99 target selection, target-aware output naming, cross build cache isolation, and `@cfg(arch / os)` support (`uDelSafeCfg.pas`, `uDelSafeProject.pas`).
- [x] **70.2 Pluggable C Cross-Compiler Integration**:
  - Implemented `ResolveCrossTargetSpec` and `CompileWithCrossC` (`uDelSafeToolchain.pas`) supporting `zig cc` (including `ZIG_EXE`), LLVM `clang` + `ld.lld` + `--sysroot` (and sysroot-less `--freestanding` ELF `.o`), and containerized `docker` / `podman` (`DOCKER_EXE`), with target-OS link flags (`-pthread -lm` for Linux, `-lws2_32 -lm` for Windows, `-lm` for macOS) and `delsafec --doctor` cross-toolchain diagnostics (`docs/user-guide/CROSS_COMPILATION.md`).

---

### ✅ Phase 71: Production Web & SaaS Standard Library (`std/datetime`, `std/utf8`, `std/http` HTTPS Client) (Completed)

> **Goal**: Deliver core standard-library primitives needed by production web/SaaS backends and Zephyr.

- [x] **71.1 `std/datetime.dels`**:
  - UTC timestamps (`NowUtc`, `NowLocal`, `FromUnixSeconds`, `FromUnixMillis`, `ToUnixMillis`, `ToUnixSeconds`), ISO-8601 parsing and formatting (`ParseIso8601`, `FormatIso8601`, `FormatIso8601Millis`, `FormatDate`, `FormatTime`), `Duration` arithmetic (`AddDuration`, `SubDuration`, `Diff`, `Compare`), leap-year/calendar validation (`IsLeapYear`, `DaysInMonth`, `DayOfWeek`, `IsoWeekday`), and timezone/offset handling (`WithOffset`, `ToUtc`, `LocalUtcOffsetSeconds`) (`tests/language/stdlib/stdlib_datetime_test.dels`).
- [x] **71.2 `std/utf8.dels`**:
  - Strict RFC 3629 UTF-8 validation (`IsValid`, `DecodeAt`, `CharByteLen`, `IsCharBoundary`), Unicode codepoint iteration (`Codepoints`, `TryCodepoints`, `CodepointAtIndex`), UTF-8 encoding (`EncodeCodepoint`), and safe character-aware counting/slicing (`CharCount`, `Chars`, `CharAtIndex`, `SliceChars`, `TruncateChars`, `LossyToString`) (`tests/language/stdlib/stdlib_utf8_test.dels`).
- [x] **71.3 Outbound HTTPS Client (`std/http.dels`)**:
  - Audited C FFI HTTPS client via `libcurl` (`extern c "curl"` with `pkg-config` resolution and MSYS2/DLL bundling) supporting default-on TLS certificate verification (`verify_tls`, `ca_bundle_path`), timeouts (`timeout_ms`, `connect_timeout_ms`), custom headers (`AddHeader`, `GetResponseHeader`), CR/LF/NUL sanitization, bounded response buffers, and JSON request/response helpers (`HttpsGet`, `HttpsPost`, `HttpsPut`, `HttpsDelete`, `HttpsGetJson`, `HttpsPostJson`) (`tests/language/stdlib/stdlib_https_client_test.dels`).

---

### 🔄 Phase 72: Canonical Compiler Architecture & `v0.6.0` Stabilization (In Progress)

> **Goal**: Designate the Free Pascal `delsafec` compiler as the single canonical compiler and stabilize language semantics, compatibility guarantees, and release verification ahead of `v0.6.0`.

- [x] **72.1 Architectural Decision (Canonical Free Pascal Compiler)**:
  - Designated the Free Pascal `delsafec` compiler (`compiler/delsafec.lpr` + `compiler/src/`) as the single official compiler for DelSafe, avoiding dual-compiler maintenance overhead while keeping full focus on C99/Free Pascal interoperability, stdlib coverage, and production tooling.
  - Removed the legacy `compiler/dels/` self-hosting prototype and `uDelSafeBootstrap.pas` (`delsafec bootstrap`).
- [ ] **72.2 Pre-`v0.6.0` Specification Freeze & CI Matrix**:
  - Formal language specification freeze (`docs/spec/` EBNF grammar, ownership/ABI semantics, and SemVer compatibility guarantees for `v0.6.0`).
  - Full GitHub Actions CI matrix (`ubuntu-latest`, `windows-latest`, `macos-latest`) running `delsafec test --target=all`, `delsafec test --diff`, C99 `--sanitize=address,undefined`, and an official automated CLI integration test suite (`tests/cli/` covering `new --lib`, `pkg add`/`publish`/`audit`, `vcpkg`, `cross`, `emit --lpk`, `bindgen`, `fix`, and `lsp`).

---

### ✅ Phase 73: Rust-Grade Compiler Diagnostics, Inline Suggestions & Auto-Fix Engine (Completed)

> **Goal**: Turn every compiler error into an actionable, source-annotated diagnostic with exact fix diffs in the CLI, structured JSON fixes for AI agents, and 1-click quick-fixes in VS Code.

- [x] **73.1 Rich Diagnostic Engine & Source Snippet Renderer (`uDelSafeDiagnostics.pas`)**:
  - Introduce shared diagnostic structures (`TDiagSpan`, `TDiagEdit`, `TDiagSuggestion` with `MachineApplicable` vs. `MaybeIncorrect` applicability, and `TDelSafeDiagnostic`).
  - Render `rustc`-style ANSI terminal snippets reading the originating `.dels` file lines with primary (`^^^`) and secondary (`---`) multi-span underlines (e.g., declaration + move + use-after-move sites), inline `help:` diff previews (`-` / `+`), `--no-color` fallback, and full compatibility with `tests/compile_fail/` `// expect-error:` directives.
- [x] **73.2 Context-Aware Fix Suggestions ("Did You Mean" & Actionable Hints)**:
  - **Borrow Checker (`E0382`, `E0502`, `E0499`, `E0505`):** Show move/borrow origin spans (`MovedLine`/`BorrowLine`) and suggest exact `take` -> `borrow`, `.Clone()`, scope narrowing, or disjoint field borrows.
  - **Name & Import Resolution (`E0425`, `E0412`, `E0609`, `E0599`):** Compute Levenshtein distance (`<= 2`) against visible symbols/fields/enum variants for `"did you mean '...'"` (`MachineApplicable`), plus auto-import hints for `std/` modules.
  - **Type, Mutability, Safety & Syntax Fixes:** Emit concrete replacement diffs for `CStr` <-> `String` (`CStrToString` / `StringAsCStr`), explicit numeric `as T` casts (`E0308`), `unsafe ... end unsafe;` wrapping (`E0312`), exact typed closer replacement (`E0001` `end;` -> `end if;` / `end <Name>;`), `let` -> `var` mutability fixes, missing `match` arm skeletons, and `cdecl` hints for C-ABI callbacks.
- [x] **73.3 Multi-Error Recovery (`TDiagnosticsBag`)**:
  - Accumulate multiple diagnostics per compilation (`--max-errors=N`) across Parser synchronization points, Type Checker, and Borrow Checker before halting code emission, instead of stopping at the first exception.
- [x] **73.4 Unified LSP Quick-Fixes, JSON Diagnostics v2 & `delsafec fix`**:
  - Replace hardcoded heuristics in `uDelSafeLSP.pas` (`textDocument/codeAction`) with live compiler `TDiagEdit` spans (`Ctrl+.` in VS Code).
  - Extend `--emit-json-diag` (`uDelSafeJSONDiag.pas`) to output multi-diagnostic `diagnostics[]`, multi-span `context`, and structured `suggestions[]` with exact edit ranges.
  - Add `delsafec fix <file | project> [--dry-run]` to apply `MachineApplicable` fixes automatically from the CLI.
- [x] **73.5 Built-In Error Explanations (`delsafec --explain <E0xxx>`)**:
  - Embed an interactive error manual covering core diagnostic codes (`E0001`–`E0951`) with why the error happens, a minimal failing example, and a minimal fixed example.

---

### ✅ Phase 74: `vcpkg` Native C Library Integration (Completed)

> **Goal**: Complement MSYS2 `pacman` and system `pkg-config` with lean, Python-free, per-project reproducible C library resolution via `vcpkg` across Windows (MinGW triplets compatible with GCC/Clang + FPC), Linux, and macOS.

- [x] **74.1 `vcpkg` Discovery & Triplet Selection (`uDelSafeToolchain.pas`)**:
  - Implemented `vcpkg` discovery (`VCPKG_EXE`, `VCPKG_ROOT`, `PATH`, standard install roots), project-local manifest resolution (`vcpkg_installed/<triplet>/`), and global classic resolution (`$VCPKG_ROOT/installed/<triplet>/`), reported directly in `delsafec --doctor`.
  - Added DelSafe-compatible triplet selection (`GetDefaultVcpkgTriplet`, `ResolveVcpkgPrefix` — defaulting to `x64-mingw-dynamic` on MSYS2/Windows, `x64-linux`/`arm64-linux` on Linux, `arm64-osx`/`x64-osx` on macOS) with overrides via `--vcpkg-triplet=<t>`, `VCPKG_DEFAULT_TRIPLET`, and `delsafe.json` (`"vcpkg_triplet"` / `"vcpkg": { "triplet": ... }`).
- [x] **74.2 Unified `pkg-config`, Linker & Runtime DLL Bundling**:
  - Prepended `<vcpkg_prefix>/lib/pkgconfig` and `<vcpkg_prefix>/share/pkgconfig` to `PKG_CONFIG_PATH` during `ResolvePkgConfigLib` and `ResolveSystemLibDllName`, with fallback `-I`/`-L` + `.a`/`.dll.a`/`.lib`/`.so`/`.dylib`/header-only port probing (`ResolveVcpkgFallbackLib`).
  - Extended `BundleMSYS2Dlls` (`ExtraBinDir`) and `ResolveSystemLibDllName` (`dlltool -I` on `.dll.a` and `.lib`) to bundle required DLLs from `vcpkg_installed/<triplet>/bin/` or `$VCPKG_ROOT/installed/<triplet>/bin/` next to output executables across both Free Pascal and C99 targets.
- [x] **74.3 CLI Manifest Workflow (`delsafec pkg add-sys --vcpkg`) & Verification**:
  - Added `--vcpkg`, `--manifest` / `--vcpkg-manifest`, and `--vcpkg-triplet=<t>` to `delsafec pkg add-sys <lib>` (`InstallVcpkgSystemLib`, `HandleProjectAddSys`) managing `vcpkg.json` and `delsafe.json`.
  - Verified live against host `C:\vcpkg` (`raylib` linking + execution + transitive `raylib.dll`/`glfw3.dll` bundling on both C99 and FPC) and deterministic `vcpkg_installed/x64-mingw-dynamic/` fixtures (`.pc`, `.pc`-less `.a`, DLL bundling, and `VCPKG_EXE` manifest workflow), plus full documentation in `README.md`, `CLI_GUIDE.md`, and `PACKAGE_MANAGEMENT.md`.

---

### ✅ Phase 75: Production Standard Library Expansion & Idiomatic Binary I/O (Completed)

> **Goal**: Evolve `std/` into a production-ready systems/backend battery with idiomatic binary buffers, typed `Result` errors, cryptography, subprocess control, and rich testing utilities.

- [x] **75.1 Binary Buffers (`std/bytes.dels`) & Idiomatic `Result` I/O (`std/fs`, `std/io`, `std/net`)**:
  - Added hosted binary I/O and raw socket intrinsics (`ReadFileBytes`, `WriteFileBytes`, `SocketSendBytes`, `SocketRecvBytes`) across FPC and C99, plus typed 64-bit integer monad precision (`Int64`/`UInt64`/`ISize`/`USize` in `IsCompoundMonadType`).
  - Added `std/bytes.dels` (`ByteBuf`, `ByteReader`, BE/LE 16/32/64-bit read/write, `Span<UInt8>` helpers, constant-time equality, Hex, Base64, Base64URL) and modernized `std/fs.dels` (`FsError`, `ReadBytes`/`WriteBytes`/`ReadText`/`WriteText`/`EnsureDir`/`RemoveFileSafe`), `std/io.dels` (`TryReadAll`/`TryWriteAll`/`TryReadBytes`/`TryWriteBytes`), and `std/net.dels` (`NetError`, `Listen`/`Accept`/`ConnectTo`/`SendBytes`/`RecvBytes`/`SendText`/`RecvText`) (`tests/language/stdlib/stdlib_bytes_io_net_test.dels`).
- [x] **75.2 Standard Cryptography (`std/crypto.dels`)**:
  - Added OS CSPRNG intrinsic (`OsRandomBytes` via `advapi32.dll!SystemFunction036` on Windows and `/dev/urandom` on POSIX) plus pure-DelSafe FIPS 180-4 `Sha256`/`Sha512`, RFC 2104 `HmacSha256`/`HmacSha512`, RFC 2898 `Pbkdf2Sha256`, salted `HashPassword`/`VerifyPassword`, `JwtSignHS256`/`JwtVerifyHS256`, `ConstantTimeEqualStr`, and `RandomBytes`/`RandomHex`/`RandomUInt64` verified against NIST, RFC 4231, and RFC 6070 vectors (`tests/language/stdlib/stdlib_crypto_test.dels`).
- [x] **75.3 Process Control, CLI Parsing & Structured Logging (`std/process`, `std/cli`, `std/log`)**:
  - Added `ExecProcess` cross-platform direct subprocess spawning (`TProcess` in FPC; Win32 `CreateProcessA` / POSIX `fork`+`execvp`+`poll` without shell injection or pipe deadlock), `std/process.dels` (`Run`/`RunInDir`/`RunChecked`/`RunCheckedInDir`), `std/cli.dels` (`ParseArgs`/`ParseArgsWithValueFlags`/`ParseSystemArgs`), and `std/log.dels` (`Text` and escaped `Json` leveled structured logging).
- [x] **75.4 Test Framework Module (`std/testing.dels`)**:
  - Added `TestContext` (`NewSuite`, `BeginCase`/`EndCase`, non-aborting failure accumulation, `ExpectTrue`/`False`/`EqInt`/`EqStr`/`EqBool`/`Near`/`Contains`/`BytesEq`/`OkStr`/`ErrStr`/`OkInt`/`ErrInt`, `FormatReport`, `FinishSuite`) (`tests/language/stdlib/stdlib_process_cli_log_testing_test.dels`).

---

### ✅ Phase 76: Modern LSP Ergonomics & Multi-Package Workspaces (Completed)

> **Goal**: Elevate day-to-day IDE productivity and multi-crate project organization ahead of `v0.6.0`.

- [x] **76.1 LSP Productivity Features (`uDelSafeLSP.pas`, `uDelSafeAST.pas`, `editors/vscode/extension.js`)**:
  - Added workspace folder indexing (`FWorkspaceRoots` + `CollectWorkspaceDelsFiles`), fixed `RunDelSafeLSP` exception-path JSON lifetime handling, and implemented `textDocument/references` (`Shift+F12` with local routine scoping and `includeDeclaration` filtering), `textDocument/inlayHint` (inferred `: Type` hints via `TASTVarDecl.HasExplicitType` plus ownership `borrow`/`take`/`mut borrow`/`out` & parameter-name hints with UFCS receiver guard), `textDocument/signatureHelp` (`(`, `,` with UFCS receiver parameter shift), `textDocument/semanticTokens/full` (16 token types / 4 modifiers delta-encoded), and `workspace/symbol` (`Ctrl+T` across open and unopened workspace files), all wired into the VS Code extension client.
- [x] **76.2 Multi-Package Workspaces (`uDelSafeProject.pas`, `uDelSafeIncremental.pas`, `compiler/delsafec.lpr`)**:
  - Supported `"workspace": { "members": [...], "default_members": [...], "exclude": [...] }` and `{ "workspace": true }` sibling dependencies in `delsafe.json`, with single-star glob expansion, exclude filtering, and topological dependency ordering (`ResolveWorkspaceMembers`, `FindWorkspaceRoot`).
  - Added collision-free shared incremental build caching at workspace root (`.delsafe/cache/build/<src>_<hash8>_<target>.cache.json`), unified root `delsafe.lock` & `.delsafe/deps/`, automatic `src/` inclusion in project test environments, and `-p <member>` / `--workspace` support across `build`, `run`, `test`, `clean`, and `pkg` (`list`, `update`, `audit`, `add`, `remove`).

---

### ✅ Phase 77: Deeper Safety Analysis & Shared Compiler Lowering Pass (Completed)

> **Goal**: Strengthen compile-time safety guarantees while reducing code duplication across the Free Pascal and C99 emitters ahead of `v0.6.0`.

- [x] **77.1 Advanced Borrow Checker & Static Contract Verification (`uDelSafeBorrowChecker.pas`, `uDelSafeTypeChecker.pas`, `uDelSafeDiagnostics.pas`)**:
  - Added branch-sensitive `TBorrowSnapshot` capture/restore/merge and divergence tracking (`CheckStmtFlow` across `return`, `raise`, `break`, `continue`, `@noreturn`, `if`/`else`, `match` statements/expressions, and `try`/`except`) plus loop-iteration move soundness (`E0382` on non-diverging/continue loop back-edges while permitting move-before-`break`).
  - Added local storage provenance and returned/escaping borrow lifetime verification (`E0310` for `@localVar`, `SpanFromArray`, `AsSpan`, `SubSpan`, `SpanFromPtr`, `StringAsCStr` returned or assigned to globals/`mut borrow`/`out` params, while allowing borrows derived from `borrow` parameters).
  - Added compile-time constant & integer-interval proof checking (`TryEvalConstInt`, `TryEvalIntInterval`, `TryEvalConstBool`, `CheckSubrangeBounds`) reporting `E0133` on out-of-range subranges, provably false call-site `contract require` arguments, unsatisfiable `require` clauses, and constant `return` expressions violating `contract ensure`.
- [x] **77.2 Shared AST Lowering / Desugaring Pass (`uDelSafeLowering.pas`, `uDelSafeEmitterPascal.pas`, `uDelSafeEmitterC.pas`, `compiler/delsafec.lpr`)**:
  - Created `TDelSafeLowering` running after TypeChecker + BorrowChecker (never inside LSP or `--check-only`/`--dump-ast`) and before Optimizer and both emitters, desugaring `TASTIfExpr`, `TASTMatchExpr`, statement-level `?`, 1-D array/`Span<T>` `for..in` loops, `TASTDeferStmt` (LIFO splicing on scope exit/`break`/`continue`/`return`), and explicit `impl Drop` cleanups with `SkipAutoDrop` double-drop prevention.
  - Deduplicated shared RAII/escape helpers (`LowerFindDropFunc`, `LowerRaiiExprUsesVar`, `LowerIsNonBorrowArgCapture`, `LowerIsVarEscapedInStmts`) across `uDelSafeEmitterPascal.pas` and `uDelSafeEmitterC.pas`, verified with `tests/language/memory/phase77_safety_and_lowering_test.dels` (FPC, C99, C99 UBSan, and `--diff`) and 7 new `tests/compile_fail/` tests.

---

### ✅ Phase 78: Real-World Ecosystem Dogfooding (`delsafe-ecosystem`) (Completed)

> **Goal**: Validate the complete library authoring, publishing, and verification pipeline with real community packages before `v0.6.0`.

- [x] **78.1 Official Reference Community Packages (`delsafe-sqlite`, `delsafe-jwt`, `delsafe-dotenv`)**:
  - Scaffolded, implemented, and tested 3 real reference library packages inside `DelSafe-ecosystem` (`packages/delsafe-sqlite`, `packages/delsafe-jwt`, `packages/delsafe-dotenv`) with local annotated tags (`<pkg>-v0.1.0`), `.github/workflows/verify-registry-pr.yml`, and `registry/index.json` signed entries (`delsafec pkg publish --dry-run` + `verify_registry_entry.py --repo-override` passing 3/3 across Free Pascal and C99).
  - Validated full consumer workflow end-to-end (`delsafec new` -> `pkg search` -> `pkg add` -> `pkg audit` -> multi-package consumer build/run across both `--target=pascal` and `--target=c` with transitive `libsqlite3-0.dll` bundling).
  - Fed real-world dogfooding fixes directly back into the toolchain: preserved hyphenated manifest package names alongside `snake_case` module identifiers + `.gitattributes` LF rules in `new --lib` (`uDelSafeProject.pas`), added `--tag` / monorepo `--subdir` tag & clean-tree scoping + canonical LF-normalized SHA-256 hashing (`SHA256FileCanonical` in `uDelSafeRegistry.pas` & `verify_registry_entry.py`), cleared Windows read-only `.git` attributes in `pkg clean` / cache removal (`uDelSafeProject.pas`, `uDelSafeRegistry.pas`), and added `TASTModule.TransitiveImports` propagation (`uDelSafeAST.pas`, `delsafec.lpr`, `uDelSafeTypeChecker.pas`, `uDelSafeEmitterPascal.pas`, `uDelSafeEmitterC.pas`) so multi-hop qualified module calls resolve cleanly in downstream consumers.

---

### ✅ Phase 79: Configurable Toolchain Paths & User/Project Config (`delsafec config`) (Completed)

> **Goal**: Allow optional user-level (`~/.delsafe/config.json`) and project-level (`delsafe.json`) toolchain path overrides while keeping automatic detection (`FPC`, `Pas2JS`, `MSYS2`, `GCC`, `Clang`, `Zig`, `Docker/Podman`, `vcpkg`) as the zero-config default ahead of `v0.6.0`.

- [x] **79.1 Unified Global & Project Toolchain Configuration (`uDelSafeConfig.pas`, `uDelSafeProject.pas`, `uDelSafeUpgrade.pas`)**:
  - Centralize JSON config management over `~/.delsafe/config.json` (preserving `channel`) and optional `"toolchain"` blocks in `delsafe.json` (`fpc`, `pas2js`, `msys2`, `msys2_subsystem`, `gcc`, `clang`, `zig`, `docker`, `vcpkg`), accepting root directories, `bin/` folders, full executable paths, `~/`, and project-relative paths (e.g., `./vendor/pas2js`) with precedence: `env` > `project (delsafe.json)` > `workspace (delsafe.json)` > `global (~/.delsafe/config.json)` > `auto-detection`.
- [x] **79.2 Smart Directory Resolution, Env Overrides & Cleanup (`uDelSafeToolchain.pas`)**:
  - Derive `fppkg` and `units` from configured `fpc`, derive `gcc`/`clang`/`pkg-config`/`pacman`/`objdump`/`dlltool`/`ld.lld` from configured `msys2`, add environment variable overrides (`DELSAFE_FPC`/`FPC_EXE`, `DELSAFE_PAS2JS`/`PAS2JS_EXE`, `DELSAFE_MSYS2`/`MSYS2_ROOT`, `DELSAFE_MSYS2_SUBSYSTEM`, `DELSAFE_GCC`, `DELSAFE_CLANG`, alongside `ZIG_EXE`, `DOCKER_EXE`, `VCPKG_EXE`/`VCPKG_ROOT`), and remove machine-specific hardcoded `pas2js` paths.
- [x] **79.3 `delsafec config` CLI & `--doctor` Provenance Diagnostics (`compiler/delsafec.lpr`, `uDelSafeToolchain.pas`)**:
  - Add `delsafec config set|get|unset|list|show|path [--project] [--force]` with immediate binary validation and relative-path support, and upgrade `delsafec --doctor` to report source provenance (`[env: ...]`, `[project]`, `[config]`, `[auto]`) and warn with graceful auto-fallback if a configured path is invalid or missing.

---

### ✅ Phase 80: Standard Library Completion & API Consistency Audit (`v0.6.0` Target) (Completed)

> **Goal**: Close the remaining universal standard-library gaps and audit `std/` APIs for consistent ergonomics across the ecosystem ahead of `v0.6.0`.

- [x] **80.1 Portable Paths & Environment (`std/path.dels`, `std/env.dels`)**:
  - Added cross-platform path manipulation (`JoinPaths`, `JoinAll`, `DirName`, `BaseName`, `Stem`, `Extension`, `WithExtension`, `HasExtension`, `Normalize`, `IsAbsolute`, `ToSlash`, `ToNative` handling Windows `\` and POSIX `/`) and typed environment/OS helpers (`Has`, `Get`, `GetOr`, `GetRequired`, `GetInt*`, `GetBool*`, `SetVar`, `UnsetVar`, `CurrentDir`, `SetCurrentDir`, `TempDir`, `HomeDir`, `Args`) backed by new `HasEnv`/`UnsetEnv`/`GetCwd`/`SetCwd`/`GetTempDir` builtins.
- [x] **80.2 URL & Query Parsing (`std/url.dels`)**:
  - Implemented RFC-compliant URL parsing (`ParsedUrl`, IPv6 support, port validation, `FormatUrl`, `EffectivePort`, `Origin`), `PercentEncode`/`PercentDecode`, `FormEncode`/`FormDecode`, and query string builders/parsers (`ParseQuery`, `BuildQuery`, `QueryGet*`, `QuerySet`, `QueryAppend`).
- [x] **80.3 Generic Algorithms & Deterministic PRNG (`std/collections.dels`, `std/random.dels`)**:
  - Added iterative generic `Sort<T>`, `SortBy<T>`, `SortSpan<T>`, `SortSpanBy<T>`, `BinarySearch<T>`, `BinarySearchSpan<T>`, `IsSorted*`, and `Reverse*` over arrays and `Span<T>`, plus deterministic `Xoshiro256**` PRNG (`FromSeed`, `FromSystemEntropy`, `NextUInt64`/`32`, `NextIntRange`, `NextFloat*`, `NextBool`/`Chance`, `FillBytes`, `Shuffle<T>`) separate from `std/crypto` CSPRNG (`tests/language/stdlib/stdlib_path_env_url_test.dels`, `tests/language/stdlib/stdlib_collections_random_audit_test.dels`).
- [x] **80.4 Standard Library API Consistency Audit**:
  - Standardized `Option<T>` / `Result<T, E>` wrappers across `std/json.dels` (`TryParse`, `Get*`) and `std/math.dels` (`DivSafe`), aligned `borrow` vs. value parameter conventions across `std/`, and documented Section 3 conventions in `docs/user-guide/STANDARD_LIBRARY.md`.

---

### ✅ Phase 81: ABI Stability, Compiler Edge-Case Polish & Real-World Dogfooding (`v0.6.0` Target) (Completed)

> **Goal**: Lock down predictable C/Pascal ABI guarantees, unify internal monad layouts, eliminate dual-backend edge cases, and validate stability on real bare-metal and hosted projects ahead of `v0.6.0`.

- [x] **81.1 Unified Typed `Option<T>` / `Result<T, E>` Representation (`uDelSafeEmitterPascal.pas`, `uDelSafeEmitterC.pas`)**:
  - Retired legacy `double`-backed `TDelSafeOption` / `DelSafeResult` lowering for concrete `Option<T>` and `Result<T, E>` types (including `TryStrToInt` -> `Option<Int32>` and `TryStrToFloat` -> `Option<Float64>`), ensuring lossless 64-bit (`Int64`/`UInt64`) deterministic struct layouts (`TDelSafeOpt_<T>` / `DelSafeOpt_<T>` and `TDelSafeRes_<V>__<E>` / `DelSafeRes_<V>__<E>`) across Free Pascal and C99.
- [x] **81.2 Language, FFI Boundary & Dual-Backend Edge-Case Hardening**:
  - Fixed C99 fixed-size `array[N] of T` parameter decay (`TryGetFixedArrayInfo` for `SizeOf`/`Length`/`AsSpan`), hardened case-insensitive type vs. variable shadowing (`FSymbols.ResolveTypeSymbol` + `IsRecordName`), and enforced compile-time `E0960` rejection of non-C-ABI internal types (`map[...]`, capturing `fn(...)`, `Task<T>`, `Channel<T>`, `Box<T>`, dynamic `array of T`) on `export cdecl`/`export stdcall`/`cdecl`/`extern c` signatures.
- [x] **81.3 Automated ABI Regression Suite & Stability Policy (`tests/abi/`, `docs/technical/ABI_AND_STABILITY.md`)**:
  - Added cross-backend ABI test (`tests/abi/abi_layout_and_monads_test.dels` asserting `SizeOf`/`AlignOf`/`OffsetOf`, `@repr(C)`/`packed`/`@align`/`union`, `Span<UInt8>`, `cfn`, 64-bit monads, `--diff` 1/1 identical) plus 3 `E0960` compile-fail tests (`cabi_export_map_fail`, `cabi_export_closure_fail`, `cabi_extern_task_fail`), verified `emit-header` with `gcc -std=c99 -Wall -Wextra -fsyntax-only` (0 warnings/errors) and `emit pascal --unit`, and documented formal ABI stability tiers in [`docs/technical/ABI_AND_STABILITY.md`](../technical/ABI_AND_STABILITY.md).
- [x] **81.4 Real-World Stress Validation (Bare-Metal + Dual-Backend)**:
  - **Bare-Metal / Systems Dogfooding — Kernel Safira (`C:\Users\Pichau\Documents\Kernel_Safira`)**: Validated `--unit --freestanding` builds across both `-Backend pascal` (`43,836` bytes) and `-Backend c` (`18,916` bytes) with zero errors alongside `delsafec test --target=all` (`FPC 82/82 | C99 84/84`).

---

### ✅ Phase 82: Zero-Friction Distribution & Multi-OS Packaging (`v0.6.0` Target) (Completed)

> **Goal**: Deliver effortless installation, marketplace tooling, and polished cross-platform packaging for the `v0.6.0` release.

- [x] **82.1 Installers, Marketplace & Multi-OS CI Gate**:
  - Upgraded `scripts/install.ps1` (TLS 1.2, offline `-LocalArchive`/`-LocalChecksum`, preserved config) and `scripts/install.sh` (`--local-archive`, `--add-to-path`, `--nightly` release filtering), enhanced `scripts/package_release.ps1` / `scripts/package_release.sh` with `CHANGELOG.md` and staged binary verification, and added WinGet `1.6.0` (`packaging/winget/` + `scripts/generate_winget_manifest.ps1`) and Homebrew (`packaging/homebrew/delsafe.rb`) templates.
  - Upgraded `editors/vscode/` to `v1.1.0` (Phase 79–85 syntax grammar keywords/attributes/types, Marketplace metadata, `Run Tests` / `Auto-Fix` / `Verify Contracts` commands) and wired multi-OS CI packaging/installer smoke tests (`.github/workflows/ci.yml`) + `libcurl` deps, `test --target=all`, and `.vsix` / optional `VSCE_PAT` release automation (`.github/workflows/release.yml`).
- [x] **82.2 Stability Evaluation (Post-Dogfooding)**:
  - Bumped compiler version to **`0.6.0`**, verified `delsafec test --target=all` (**`FPC 110/110 | C99 112/112`**), `delsafec test --diff` (**`110/110 identical | 0 diverged`**), `delsafec verify` (`Z3 4/4`), standalone local packaging + WinGet generation + offline `install.ps1` execution, and **Kernel Safira** bare-metal dual-backend builds (`pascal=43,836 bytes`, `c=18,916 bytes`), documented in [`docs/planning/V0_6_0_RELEASE_READINESS.md`](V0_6_0_RELEASE_READINESS.md).

---

### ✅ Phase 83: High-Assurance Safety & Static Verification (`v0.6.0` Target) (Done)

> **Goal**: Close the remaining safety gap toward Rust and Ada/SPARK through purely compile-time and codegen-level hardening — **with zero ABI changes** to Tier 1/2/3 boundaries.

- [x] **83.1 Static Thread-Isolation Checking (`Send`/`Sync` for `spawn`)**:
  - Enforce compile-time thread-safety rules in `uDelSafeTypeChecker.pas` / `uDelSafeBorrowChecker.pas` so non-thread-safe types (raw pointers `^T`, unsynchronized mutable borrows, or non-isolated handles) cannot cross `spawn` boundaries without `Mutex<T>`, `Channel<T>`, or atomics.
- [x] **83.2 Configurable / Safe-Mode Integer Overflow Checking (FPC & C99)**:
  - Add checked signed/unsigned arithmetic (`+`, `-`, `*`) in safe/debug builds across both Free Pascal (`{$Q+}` / checked helpers) and C99 (`__builtin_*_overflow` / portable overflow guards calling `DelSafePanic`), paired with explicit wrapping intrinsics (`WrappingAdd`/`WrappingSub`/`WrappingMul`) and opt-out CLI flags (`--overflow-checks=on|off`).
- [x] **83.3 Borrow Provenance & Lifetimes for `Span<T>` and Record-Stored References**:
  - Extend `uDelSafeBorrowChecker.pas` to track storage provenance across `Span<T>` and borrowed references stored inside `record` fields, preventing escaped dangling views without introducing Rust-style `'a` lifetime annotations or altering `Span<T>`/`record` layouts.
- [x] **83.4 Stronger Interval Analysis & Static Contract Verification (`require`/`ensure`)**:
  - Strengthen compile-time integer-interval propagation across branches/loops in `uDelSafeTypeChecker.pas` and explore optional static verification export of `contract require` / `contract ensure` clauses (inspired by Ada/SPARK) to prove bounds/contracts statically and elide redundant runtime checks.
- [x] **83.5 Automatic `@must_use` Enforcement for `Result<T, E>` & `Task<T>`**:
  - Warn or error at compile time whenever a `Result<T, E>` or `Task<T>` return value (or custom `@must_use` function/type) is silently discarded without explicit consumption (`?`, `match`, assignment, or intentional `_ := ...`), with zero syntax overhead and zero ABI impact.
- [x] **83.6 Nominal Strong Types (`distinct type`)**:
  - Add zero-cost nominal newtypes (`type UserId = distinct Int64;`, `type PortAddr = distinct UInt16;`) preventing accidental mixing of semantically incompatible values (Ada/Nim-inspired) while keeping the exact underlying binary layout and C-ABI representation.
- [x] **83.7 Static Definite Initialization Analysis**:
  - Verify across control-flow branches in `uDelSafeTypeChecker.pas` / `uDelSafeBorrowChecker.pas` that local `var` bindings are assigned on every reachable path before their first read (unless explicitly initialized with `Default(T)`), catching uninitialized-state logic bugs statically.
- [x] **83.8 Compiler Soundness Suite & Sanitizer/Fuzzing Hardening**:
  - Add a dedicated negative *soundness* test suite targeting borrow-checker edge cases, `Span<T>` provenance, `Drop`, and `Send`/`Sync`, plus C99 `ThreadSanitizer` (TSan) alongside ASan/UBSan and parser/typechecker/runtime fuzzing in CI.
- [x] **83.9 Didactic Diagnostics (`--explain`) & LSP Quick-Fixes**:
  - Every new compile-time rule in Phase 83 (`Send`/`Sync`, overflow checks, `Span<T>`/record provenance, `@must_use`, `distinct type`, and definite initialization) must ship with plain-English actionable diagnostics, full `delsafec --explain E0xxx` entries, and `TDiagEdit` quick-fixes in `delsafec fix` / `delsafec lsp` so the compiler teaches instead of frustrating developers.

---

### ✅ Phase 84: Ergonomic Value Semantics, Zero-Copy Views & Systems Polish (`v0.6.0` Target) (Done)

> **Goal**: Adopt the highest-leverage zero-GC ergonomics from modern C# and Zig/Ada (`ReadOnlySpan<T>`, `record with`, UFCS collection pipelines, `errdefer`, and exact `packed` bitfields) while preserving DelSafe's lean Pascal/Ada DNA and **zero ABI changes**. Every new check (`ReadOnlySpan<T>` mutation, `record with` unknown fields, `errdefer` scope rules, and `packed` bitfield width mismatches) must include clear didactic diagnostics, `--explain` documentation, and LSP/`delsafec fix` quick-fixes.

- [x] **84.1 `ReadOnlySpan<T>` (Immutable Zero-Copy View)**:
  - Add compile-time read-only slice view `ReadOnlySpan<T>` (`const T* ptr; size_t len;` in C99 / `{ ptr; len }` in FPC — ABI-identical to `Span<T>`), rejecting element mutation (`s[i] := ...`), allowing zero-copy conversion from `Span<T>` and `String.AsBytes()`, and full `--freestanding` compatibility.
- [x] **84.2 Immutable Record Copy-Update (`record with (...)`)**:
  - Support `let prod := dev with (host: "0.0.0.0", port: 443);` reusing DelSafe's named record constructor syntax, desugared purely in `TDelSafeLowering` to a value copy plus field overrides (works in hosted and `--freestanding`, zero ABI impact).
- [x] **84.3 Lightweight UFCS Functional Helpers in `std/collections.dels`**:
  - Add generic zero-syntax-overhead collection helpers (`Filter`, `Map`, `Find`, `Any`, `All`, `Fold`) over arrays and `Span<T>`/`ReadOnlySpan<T>` usable via UFCS without adding SQL-like query syntax or expression trees.
- [x] **84.4 Error-Path Cleanup (`errdefer`)**:
  - Add Zig/Swift-style `errdefer <stmt>;` executing LIFO cleanup statements only when a routine exits via `Err(...)`, `None`, or `raise` (skipped on `Ok(...)` / `Some(...)` / normal return), lowered cleanly in `TDelSafeLowering` alongside `defer` with zero ABI impact.
- [x] **84.5 Declarative Typed Bitfields in `packed record`**:
  - Support exact bit-width fields in `packed record` (Zig/Ada-inspired) with compile-time total-width verification for hardware registers, GDT/IDT descriptors, and page-table entries (`PTE`) in bare-metal systems like **Kernel Safira**, eliminating error-prone manual bit shifts/masks across FPC (`bitpacked record`) and C99 (`uint64_t field : N`).

---

### ✅ Phase 85: Complete Learning Manual, Compiler Internals Guide & Code Documentation (`v0.6.0` Target) (Done)

> **Goal**: Turn `docs/` and `compiler/src/` into a crystal-clear, progressive manual written in **plain, accessible English** — guiding complete beginners from zero to mastering DelSafe, and teaching anyone how every compiler stage and repository directory works internally.

- [x] **85.1 Glossary, Project Map & Doc Sync (`docs/GLOSSARY.md`, `docs/README.md`, `README.md`)**:
  - Add a jargon-free `docs/GLOSSARY.md` explaining core concepts in plain English with everyday analogies (Compiler, Lexer, Parser, AST, Lowering, Stack vs. Heap, Ownership/Borrow, ABI, `cdecl`/`stdcall`, `Span<T>`, `Option`/`Result`, Freestanding, UFCS, FFI, Monomorphization).
  - Synchronize `docs/README.md`, `README.md`, and `docs/user-guide/` to reflect all 22 `std/` modules (`Path`, `Env`, `Url`, `Random`), `delsafec config`, `docs/technical/ABI_AND_STABILITY.md`, `tests/abi/`, and Phase 83–84 features.
- [x] **85.2 Progressive Beginner-to-Master Course (`docs/course/`)**:
  - Add `00_FUNDAMENTALS.md` (zero-prerequisite introduction to compilers, memory, types, and safety before syntax) and `14_SYSTEMS_BAREMETAL.md` (`unsafe`, `Span<T>`/`ReadOnlySpan<T>`, `packed` bitfields, `union`, MMIO, and `--freestanding`, bridging directly into OS kernels like **Kernel Safira**).
  - Refresh Chapters `01`–`13` with plain-English intros ("In Simple Words"), line-by-line commented runnable examples, and small hands-on exercises covering Phases 79–84.
- [x] **85.3 Compiler Internals Book (`docs/compiler-guide/`)**:
  - Write a 7-chapter gradual guide to understanding and modifying `delsafec`:
    - `00_PROJECT_MAP.md` (repository layout: `compiler/`, `std/`, `tests/`, `editors/`, `scripts/`, `docs/`, build scripts)
    - `01_LIFE_OF_A_PROGRAM.md` (step-by-step trace of a 10-line `.dels` program through Tokens -> AST -> Type/Borrow Check -> Lowering -> Pascal/C99 -> executable)
    - `02_FRONTEND_LEXER_AST.md` (`uDelSafeTokens`, `uDelSafeLexer`, `uDelSafeAST`, `uDelSafeParser`, `uDelSafeCfg`, `uDelSafeDerives`)
    - `03_SEMANTICS_SAFETY.md` (`uDelSafeSymbols`, `uDelSafeTypeChecker`, `uDelSafeBorrowChecker`, `uDelSafeLowering`, `uDelSafeOptimizer`, `uDelSafeDiagnostics`/`uDelSafeJSONDiag`)
    - `04_BACKENDS_AND_ABI.md` (`uDelSafeEmitterPascal`, `uDelSafeEmitterC`, `uDelSafeHeaderGen`, `uDelSafeToolchain`, `uDelSafeConfig`, `uDelSafeIncremental`)
    - `05_TOOLING_ECOSYSTEM.md` (`uDelSafeLSP`, `uDelSafeProject`, `uDelSafeRegistry`, `uDelSafeBindgen`, `uDelSafeFormatter`, `uDelSafeLinter`, `uDelSafeDoc`, `uDelSafeFuzzer`, `uDelSafeBenchmark`, `uDelSafeProfiler`, `uDelSafeUpgrade`)
    - `06_HOW_TO_CONTRIBUTE.md` (step-by-step recipes: adding an `E0xxx` diagnostic, adding a builtin, adding a lint rule, and writing tests)
- [x] **85.4 In-Code Compiler Documentation (`compiler/delsafec.lpr`, `compiler/src/*.pas`)**:
  - Add a standardized plain-English module header comment at the top of all 30 `compiler/src/*.pas` units (purpose, inputs/outputs, callers, and reading order) plus section index banners in the largest files (`delsafec.lpr`, `uDelSafeParser.pas`, `uDelSafeTypeChecker.pas`, `uDelSafeEmitterPascal.pas`, `uDelSafeEmitterC.pas`, `uDelSafeLSP.pas`).

---

## ✅ Released: `v0.6.0`

All remaining planned milestones (**Phases 78–85**) converge into the **`v0.6.0`** release alongside already completed Phases **75–77**:

| Scope | Phases | Focus |
| :--- | :--- | :--- |
| **Core, Stdlib, Config & APIs** | Phases 75–77, 79–80 *(Done)* | Production stdlib (`path`, `env`, `url`, `random`, generic `collections`, `bytes`, `crypto`, `process`, `cli`, `log`, `testing`), LSP & workspaces, branch-sensitive borrow flow, static contract/subrange proofs, shared `TDelSafeLowering`, configurable toolchain paths (`delsafec config`) |
| **Community Ecosystem** | Phase 78 *(Done)* | Official `delsafe-ecosystem` reference packages (`delsafe-sqlite`, `delsafe-jwt`, `delsafe-dotenv`), monorepo publish/checksum polish, transitive qualifiers & consumer dogfooding |
| **ABI Stability & Real-World Stress** | Phase 81 *(Done)* | Unified typed monads, `E0960` FFI boundary guards, ABI golden tests, compiler edge-case polish & **Kernel Safira** dual-backend validation |
| **Distribution & Release Readiness** | Phase 82 *(Done)* | Installers (`install.ps1`/`install.sh`), WinGet/Homebrew manifests, VS Code `1.1.0`, multi-OS CI & `0.6.0` readiness evaluation ([`V0_6_0_RELEASE_READINESS.md`](V0_6_0_RELEASE_READINESS.md)) |
| **High-Assurance Safety & Verification** | Phase 83 *(Done)* | `Send`/`Sync` thread isolation for `spawn`, configurable overflow checks, `Span<T>`/record provenance, intervals & static contracts, `@must_use` for `Result`/`Task`, `distinct type`, definite initialization & soundness/TSan hardening (ABI-neutral) |
| **Ergonomics, Views & Systems Polish** | Phase 84 *(Done)* | `ReadOnlySpan<T>`, `record with (...)` copy-update, UFCS collection helpers (`Filter`/`Map`/`Find`/`Any`/`All`/`Fold`), `errdefer`, and declarative `packed` bitfields (ABI-neutral) |
| **Learning Manual & Compiler Guide** | Phase 85 *(Done)* | Plain-English `GLOSSARY.md`, `00_FUNDAMENTALS.md`, `14_SYSTEMS_BAREMETAL.md`, refreshed `docs/course/`, 7-chapter `docs/compiler-guide/`, and in-code headers/section maps across `compiler/src/*.pas` |

---

## 🔭 Post-`v0.6.0` Expansion Directions (Optional / Non-Blocking)

### 🔄 Phase 86: Optional Formal Verification & Safety Tooling (`Post-v0.6.0`, Zero Syntax Complexity) (In Progress)

> **Design Boundary**: DelSafe intentionally excludes Rust-style explicit lifetime parameters (`'a`/`'b`/`'static`), `Pin`/`Unpin`, and dependent types to preserve low cognitive load and Pascal/Ada readability. Future safety investments stay **invisible or opt-in** with zero syntax burden and zero ABI impact:

- [x] **86.1 Optional Formal Contract Verifier (`delsafec verify` / SMT-Z3 & cvc5)**:
  - Opt-in verification command (`compiler/src/uDelSafeVerify.pas`, `delsafec verify` / `--verify`) exporting existing `contract require` / `contract ensure` clauses and subrange bounds to an external SMT solver (Z3 / cvc5, Ada/SPARK-inspired) to mathematically prove critical functions and report counterexamples without adding syntax complexity for everyday code.
- [ ] **86.2 Internal Borrow Provenance Refinements (Zero `'a` Annotations)**:
  - Continually refine internal compiler provenance inference (and at most lightweight opt-in attributes like `@noescape` if real-world usage in **Kernel Safira** warrants it) without exposing explicit lifetime syntax to users.

---

### 📋 Phase 87: Standard Library & Ecosystem Expansion (`Post-v0.6.0`, Two-Layer Principle) (Planned)

> **Two-Layer Principle**: Keep `std/` lean with universal, dependency-light primitives while scaling heavier domains through `delsafe-ecosystem` and automated `delsafec bindgen` C/Pascal interop:

- [ ] **87.1 Lean Universal `std/` Additions**:
  - `std/csv`, `std/toml` / `std/ini`, `std/regex`, `std/compress` (gzip/deflate/zip), lightweight HTTP server support in `std/http`, and monotonic clock / timers (`Instant`, `Stopwatch`, `Sleep`).
- [ ] **87.2 Ecosystem Packages (`delsafe-ecosystem` + `bindgen`)**:
  - Keep heavy or specialized domains (databases such as SQLite/PostgreSQL, graphics/audio such as Raylib/SDL2, image/PDF codecs, advanced TLS, and Lazarus/FCL GUI interop) as external ecosystem packages instead of bloating `std/`.

---

### ✅ Phase 88: Developer Experience & Zero-Syntax Compiler Tooling (`Post-v0.6.0`) (Completed)

> **Zero-Syntax Ergonomics Principle**: Dramatically improve day-to-day productivity, FFI workflows, and diagnostics purely through `delsafec` tooling — without adding any language syntax complexity or changing the ABI:

- [x] **88.1 Instant Check Mode (`delsafec check`)**:
  - Added `delsafec check [file.dels | dir]` (plus project/workspace `-p`/`--workspace` mode) running lexer, parser, type checker, borrow checker, and optional `--verify` proofs without invoking Free Pascal or GCC/Clang codegen/linking, reporting elapsed time in milliseconds.
- [x] **88.2 Live File Watcher (`delsafec watch`)**:
  - Added `delsafec watch [check|run|test|build] [target]` with recursive `.dels` + `delsafe.json` polling (`--interval=<ms>`, `--once`, `--max-runs=<N>`, `--watch-dir=<dir>`, `--clear`) and inherited stdio child execution across Windows, Linux, and macOS.
- [x] **88.3 Enhanced `delsafec bindgen` for Real-World C & Pascal Headers**:
  - Extended `compiler/src/uDelSafeBindgen.pas` with backslash-continued `#define` parsing, a full C integer constant-expression evaluator (`|`, `^`, `&`, `<<`, `>>`, `+`, `-`, `*`, `/`, `%`, unary, casts, hex/bin/octal, cross-referencing `#define` and `enum` constants across two passes), full Clang AST `enum` constant evaluation, attribute-tolerant function-pointer `typedef`s emitting canonical `extern c`, and optional `--safe-wrapper` scaffolding (`String`/`CStr` and `Option<Pointer>`/`Option<^T>`).
- [x] **88.4 Recursive Native DLL Diagnostics (`--bundle-dlls` & `--doctor`)**:
  - Added recursive PE import inspection (`InspectBinaryDllDependencies`, `DiagnoseMissingDllsForBinary`), `objdump`/`llvm-objdump` fallback, version-mismatch hints (e.g., `libcrypto`/`libssl` `pacman -Syu` guidance), automatic `STATUS_DLL_NOT_FOUND` (`-1073741515`) diagnostics on `run`/`test` failure, and `delsafec --doctor --check-dlls[=<file>]`.
- [x] **88.5 Expanded LSP Quick-Fixes & `delsafec fix` Automation**:
  - Expanded `compiler/src/uDelSafeDiagnostics.pas` (`E0381` `:= Default(...)` upgraded to `MachineApplicable` with signature-safe filtering, `E0382` `borrow ` insertion, `E0384` `borrow` -> `mut borrow`, `E0308` `CStrToString`/`StringAsCStr`, all 23 `std/` auto-imports, and Phase 89 migration fixes for `pub`, `priv`, `@derive`, `match ... with`, `when`, `cdecl`/`export cdecl`, and `: Type` return annotations), attached matching diagnostics in `uDelSafeLSP.pas` `codeAction`, and added directory mode + 8-pass convergence to `delsafec fix`.
- [x] **88.6 Incremental Multi-Module Build & Test Cache**:
  - Extended `compiler/src/uDelSafeIncremental.pas` with `GetCurrentCompilerStamp`, `flags_fingerprint`, fast size+mtime+SHA-256 validation (`AreCachedFilesUnchanged`), and isolated per-target test caching (`GetTestCacheDir` / `GetTestBinaryPath` under `.delsafe/cache/tests/`). `delsafec test` prints `PASS (cached, X ms)` on hits and supports `--no-cache` / `--force`; `delsafec clean` removes build, test, and coverage caches.
- [x] **88.7 Test Coverage Reporting (`delsafec test --coverage`)**:
  - Instrumented C99 test builds with `--coverage` + `#line` directives (`gcov` / `llvm-cov`), mapping execution counts back to `.dels` lines with an aligned summary table and optional `--coverage-lcov=<file>` / `--coverage-json=<file>` exports.

---

### ✅ Phase 89: Semantic Clarity & Dual-Backend Hygiene (`Post-v0.6.0`) (Completed)

> **Pascal/Ada Clarity Principle**: Eliminate subtle operator precedence and backend-parity surprises with clear DelSafe diagnostics — without introducing C-style `&&` / `||` operators or breaking DelSafe's readable DNA:

- [x] **89.1 Logical vs. Bitwise Operator Hygiene (`and`/`or` vs. `&`/`|`, No `&&`/`||`, `<>` Only)**:
  - Preserve `and` / `or` as DelSafe's boolean operators (intentionally excluding `&&` and `||`) and standardize inequality on `<>` (rejecting `!=` with `E0000` and a `MachineApplicable` quick-fix).
  - Fix flat left-to-right precedence in `compiler/src/uDelSafeParser.pas` (`ParseLogicalExpr`) so `and` binds tighter than `or` (or require explicit parentheses when mixing `and` and `or`, Ada-style).
  - Separate `&` and `|` in `compiler/src/uDelSafeLexer.pas` / `uDelSafeTypeChecker.pas` as pure bitwise operators (emitting a didactic error suggesting `and`/`or` if used on `Bool`), preceded by non-breaking `delsafec lint` warnings for `&`/`|` on `Bool` and unparenthesized mixed `and`/`or`.
- [x] **89.2 Case-Insensitive Identifier Collision Detection (Pascal Backend Parity)**:
  - Detect case-only identifier collisions in the same scope/module (e.g., variable `acc` alongside record/enum type `Acc`) during DelSafe semantic analysis (`compiler/src/uDelSafeSymbols.pas` / `uDelSafeTypeChecker.pas`) — or safely disambiguate emitted names in `compiler/src/uDelSafeEmitterPascal.pas` — so users get a clear DelSafe diagnostic instead of a late Free Pascal `Duplicate identifier` error.
- [x] **89.3 Canonical Lambda Syntax (`return Type` + Mandatory `is` for Block Bodies)**:
  - Standardize explicit lambda return annotations on `fn(...) return Type` (matching `function ... return Type` and keeping `:` exclusively for parameter/variable types), removing `fn(...): Type` with a didactic parser error (`Expected "return Type" instead of ": Type" for lambda return type`).
  - Require `is` before multi-statement block lambda bodies (`fn(...) [return Type] is [var ...] begin ... end fn`) to match `function` / `procedure` consistently, while single-expression lambdas keep `=>` (`fn(...) [return Type] => expr`); simplify `LookaheadIsLambda` in `compiler/src/uDelSafeParser.pas` and migrate remaining tests/docs/Zephyr lambdas.
- [x] **89.4 Canonical Derive Attribute (`[derive(...)]`, Remove `@derive(...)`)**:
  - Standardize type derivations exclusively on `[derive(Debug, JSON, Clone, Equals)]` (reserving `@...` for compiler/ABI directives like `@packed`, `@align`, `@repr(C)`, `@must_use`), removing `@derive(...)` with a didactic parser error suggesting `[derive(...)]`.
- [x] **89.5 Canonical Function Type Return (`return Type`, Remove `: Type`)**:
  - Enforce `return Type` on function type declarations (`type F = function(x: Int32) return Bool;`) and remove the alternate `: Type` return form so `function`, `type ... = function`, and `fn(...)` all follow one universal rule (`:` for variables/params/fields, `return` for return types).
- [x] **89.6 Canonical C-ABI Syntax (`extern c`, Retire `cdecl`)**:
  - Standardize C-ABI function pointer types (`type Op = extern c function(a: CInt; b: CInt) return CInt;`) and C-ABI callbacks/exports on `extern c`, deprecating/retiring legacy `cdecl` syntax with a clear migration across `std/http.dels`, FFI tests, and **Kernel Safira**.
- [x] **89.7 Canonical Delphi-Style `match` Syntax (`do`, `:`, `if`, `;`, `Some(let v)`)**:
  - Standardize `match` on: `match expr do`, Delphi-style `:` arm separator (removing `=>` from `match`, keeping `=>` exclusively for single-expression lambdas), optional `case` (still required for statement-arm `case let x if ...:`), `if` guards (removing `when`), explicit `Some(let v)` / `Ok(let v)` bindings (removing bare `Some(v)`), `;`-only arm terminators in `match` expressions (removing `,`), and removing `match ... with` and optional `begin ... end;` arm blocks.
  - Provide didactic parser errors and gradual migration across tests, docs, and **Zephyr**.
- [x] **89.8 Canonical Visibility Keywords (`public` / `private`, Remove `pub` / `priv`)**:
  - Standardize visibility on full Pascal/Ada-style words `public` and `private`, removing abbreviated `pub` and `priv` aliases with didactic errors.
  - Preserve mandatory `interface` / `implementation` sections for all library units (where `interface` is public by default and `implementation` is private by default without redundant module-level keywords), using `public` and `private` specifically for `record` field encapsulation and `impl` methods (and optional local visibility in executable `program Main;` files).
- [x] **89.9 Phase 89 Documentation Refresh (`docs/course/` & `docs/user-guide/`)**:
  - Update `docs/course/12_MODULES_PACKAGES_AND_DEPENDENCIES.md`, `docs/course/06_RECORDS_AND_UFCS.md`, `docs/course/03_CONTROL_FLOW_AND_MATCH.md`, `docs/course/04_FUNCTIONS_AND_CONTRACTS.md`, `docs/course/11_FFI_AND_INTEROPERABILITY.md`, and `docs/user-guide/SYNTAX_CHEATSHEET.md` with clear, beginner-friendly examples of `public`/`private` on `record`/`impl` vs. `interface`/`implementation`, expanded `record with (...)` copy-update walkthroughs, canonical Delphi-style `match`, `extern c`, `[derive(...)]`, and canonical `fn(...) return Type` / `is` lambdas.

---

### ✅ Phase 90: Systems & Bare-Metal Polish (`Post-v0.6.0`, Kernel Safira Feedback) (Completed)

> **Focused Low-Level Principle**: Solve real bare-metal and diagnostics needs discovered in **Kernel Safira** while keeping DelSafe's Pascal/Ada readability, pure Intel `asm ... end asm;` blocks, and CPU-agnostic compiler core intact:

- [x] **90.1 Build / Commit Hash in `delsafec --version`**:
  - Added compile-time `DELSAFE_BUILD_DATE` (`{$I %DATE%}`) and `DELSAFE_BUILD_COMMIT` (`{$I %DELSAFE_GIT_HASH%}` populated by `build.ps1`, `build.sh`, and `build.bat`) so `delsafec --version` prints `delsafec 0.6.0+<hash> (<date>, <os>-<arch>, channel: <ch>)`.
- [x] **90.2 Native `@section("...")` Emission in the Free Pascal Backend**:
  - Added `--emit-sections-asm` on `delsafec emit pascal --unit --freestanding` to emit companion `<module>_sections.s` ELF/GAS `.section` files with `.balign` and `.zero`, referencing them via `external name` in `.pas` without FPC 3.2.2's 16-byte `.bss` alignment limit or warning (plus `{$IFDEF EMBEDDED}` `section '<name>';` for initialized globals).
- [x] **90.3 Opt-In `@uninit` Attribute for Zero-Overhead Buffers (`E0381`)**:
  - Added `@uninit` on mutable `var` declarations (header and inline) to bypass mandatory zero-initialization (`E0381`) for unmanaged, non-`Drop` scalars, fixed arrays, records, and unions overwritten in loops — rejecting `let`, initializers, `String`/`Box`/dynamic arrays/`map`/`Option`/`Result`, and `Drop` records.
- [x] **90.4 Pure Intel Inline Assembly (`asm ... end asm;`) Boundary Hardening**:
  - Kept `asm ... end asm;` strictly pure Intel assembly while expanding C99 freestanding safe allowlist (`rdmsr`, `wrmsr`, `rdtsc`, `rdtscp`, `xgetbv`, `xsetbv`, `pushfq`/`popfq`, `mul`/`div`/`idiv`, `bswap`, `bt`/`bts`/`btr`/`btc`, `bsf`/`bsr`/`lzcnt`/`tzcnt`/`popcnt`, `cmpxchg`, `movsxd`, `imul`, `int`, `ud2`, `clflush`, `prefetch*`, `fxsave`/`fxrstor`, `xsave`/`xrstor`, `rdfsbase`/`wrfsbase`/`rdgsbase`/`wrgsbase`, `stac`/`clac`) with exact implicit clobbers, optional `lock` prefix, and bracket-aware reserved keyword protection (`dword ptr [ptr]`).

---

## ✅ Released: `v0.7.0` (2026-12-21)

Published release: [`v0.7.0`](https://github.com/affonsoelias/DelSafe/releases/tag/v0.7.0).

| Scope | Phases | Focus |
| :--- | :--- | :--- |
| **Developer Experience & Zero-Syntax Tooling** | Phase 88 *(Done)* | `delsafec check`, `delsafec watch`, enhanced `delsafec bindgen`, recursive Windows DLL diagnostics, expanded LSP quick-fixes & `delsafec fix`, incremental multi-module test cache, and `delsafec test --coverage` |
| **Canonical Syntax & Dual-Backend Hygiene** | Phase 89 *(Done)* | `<>`-only inequality, `and`/`or` vs. pure bitwise `&`/`|`, `E0428` case-insensitive collision check, `L008` mixed logical precedence lint, `return Type` + mandatory `is` on block lambdas, `[derive(...)]`, `extern c`, Delphi-style `match`, and `public`/`private` |
| **Systems & Bare-Metal Polish** | Phase 90 *(Done)* | Git commit/build metadata in `delsafec --version`, FPC companion ELF section emission (`--emit-sections-asm`), opt-in `@uninit` attribute (`E0381`), and pure Intel `asm ... end asm;` hardening |
| **Reference & Migration Documentation** | Docs Overhaul *(Done)* | Language Reference (`docs/reference/01`–`15`, including Error Handling and Concurrency), `docs/user-guide/MIGRATION_GUIDE.md`, expanded escapes/`///`/FFI/`CLI_GUIDE.md`, and verified runnable course examples |

---

## ✅ Released: `v0.7.1` (2026-12-31)

> **Stability First**: Syntax and major compiler features stayed frozen after `v0.7.0`, and real-world dogfooding across **Kernel Safira**, **Zephyr**, **BlaiseVue**, **BlaiseNotebook**, and WebAssembly drove targeted compiler, diagnostics, packaging, and editor fixes.

- [x] **Non-`export` `extern c` in `interface` + `implementation` (`E9999`)**: Resolved in `v0.7.0` (`ff314d5`); regression-covered by `tests/freestanding/extern_c_unit_impl_test.dels`.
- [x] **Respect `paths.delsafe` in single-target CLI commands**: Resolved in `v0.7.0` (`ff314d5`) via `ApplyNearestProjectContext` across `check`, `fix`, and `lint`.
- [x] **Linter `L002` (`unused-import`) unqualified calls**: Resolved in `v0.7.0` (`ff314d5`) via imported symbol scanning in `uDelSafeLinter.pas`.
- [x] **Refresh package manager checksums for `v0.7.0`**: Updated `packaging/winget/AffonsoElias.DelSafe.installer.yaml` and `packaging/homebrew/delsafe.rb` (`macos-aarch64`, `linux-x86_64`) from the published `v0.7.0` `SHA256SUMS.txt`.
- [x] **Cross-platform executable & `std/` resolution (`GetCompilerExecutablePath` / `GetCompilerStdDir`)**: Fixed macOS/POSIX `ParamStr(0)` when invoked via `PATH` or symlinks (using `_NSGetExecutablePath`, `/proc/self/exe`, `realpath`, and `PATH` lookup in `uDelSafeConfig.pas`).
- [x] **Win32 C99 symbol collision escaping (`CFuncName`)**: Automatically prefixes non-`extern`/non-`export` DelSafe routines colliding with `<windows.h>` APIs/macros (e.g., `Time.Sleep`, `FS.GetFileSize`, `FS.MoveFile`, `CloseHandle`) with `ds_` in `uDelSafeEmitterC.pas`.
- [x] **Recursive `record` / payload `enum` with `array of Self` in Free Pascal**: Emit inline `array of T<Name>` inside self-referential declarations and break topological sort cycles in `uDelSafeEmitterPascal.pas`.
- [x] **Standalone WebAssembly (`__wasm__`) runtime & guide**: Hardened 256 KB bump allocator (`calloc`/`realloc`), freestanding trap stubs, pure-C 64-bit mul overflow checks, and added [`docs/user-guide/WEBASSEMBLY.md`](../user-guide/WEBASSEMBLY.md).
- [x] **Minimal `delsafec new --clean` scaffold & `new --lib` cleanup**: Added `--clean` flag and removed obsolete `pub` from generated library templates.
- [x] **Pas2JS `Halt(1)` & C99 `String + Char` parity**: Replaced `Halt(1)` with `Exception.Create(...)` under `PAS2JS` (BlaiseVue) and promoted `Char` via `DelSafeCharToStr(...)` in C99 concatenation (Zephyr `v0.9.0`).
- [x] **Kernel Safira Phases 14, 15 & 26 fixes**: Resolved module-level `var` / untyped `const` type lookup, C99 bitwise `and`/`or`, exact `IsPointerTarget` checks (`GdtPointer`/`IdtPointer`), false-positive `E0382` on global indexed array `return`, and exponential `TASTBinaryExpr` recursion in both emitters.
- [x] **BlaiseNotebook diagnostics & UTF-8 BOM polish**: Fixed `E0308` expected/actual type extraction and initializer/const/assign spans, and stripped leading UTF-8 BOM (`EF BB BF`) across lexer, diagnostics, and formatter.
- [x] **Untyped large integer constant inference**: Inferred `UInt32` / `Int64` / `UInt64` for untyped integer `const` values exceeding `High(Int32)` for Free Pascal ↔ C99 parity.
- [x] **GitHub Actions Node.js 24 & VS Code Extension `v1.2.0`**: Upgraded CI/release workflows to Node.js 24 action majors and aligned `editors/vscode/` grammar/snippets with Phase 89/90 canonical syntax.

---

## 🔭 Next Focus: `v0.8.0` (Planned)

- [ ] **Phase 72.2 — Specification Freeze & Automated CLI Test Suite**: Formal EBNF grammar specification in `docs/spec/` and automated end-to-end `tests/cli/` matrix in CI covering `new --clean`/`--lib`, `check`, `fix`, `fmt`, `lint`, `bindgen`, `pkg`, `watch`, and `lsp`.
- [ ] **Phase 87 — Lean `std/` & Ecosystem Expansion**: `std/csv`, `std/toml` / `std/ini`, `std/regex`, `std/compress` (`gzip`/`deflate`/`zip`), monotonic timers (`Instant`, `Stopwatch`), and specialized ecosystem packages.
- [ ] **Phase 86.2 — Internal Borrow Provenance Refinements**: Continue strengthening internal provenance inference (zero `'a` annotations) based on real-world feedback from **Kernel Safira**, **Zephyr**, and **BlaiseNotebook**.
