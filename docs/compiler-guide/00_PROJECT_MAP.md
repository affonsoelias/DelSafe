# Chapter 00: Project Map — Where Everything Lives

> **In Simple Words:** Before diving into 70,000+ lines of compiler code, you need a map. Here is every folder in the DelSafe repository and every single Pascal file inside `compiler/` explained in one sentence.

---

## 1. Repository Layout

| Path | What Lives Here |
| :--- | :--- |
| [`compiler/`](../../compiler/) | The compiler itself: `delsafec.lpr` (entry point & CLI) and all 31 units in `compiler/src/*.pas`. Compiled using Free Pascal (`fpc`). |
| [`std/`](../../std/) | The 22 standard library modules written *in DelSafe* (`path.dels`, `env.dels`, `url.dels`, `random.dels`, `collections.dels`, `bytes.dels`, `crypto.dels`, `fs.dels`, `http.dels`, `json.dels`, `sync.dels`, etc.). |
| [`tests/`](../../tests/) | Automated tests: `abi/`, `language/` (feature tests), `compile_fail/` (`// expect-error: E0xxx`), `freestanding/` (bare-metal checks), `fuzz/`, `fixtures/`, and `tooling/`. |
| [`docs/`](../README.md) | All documentation: `GLOSSARY.md`, `course/` (`00`–`14`), `compiler-guide/` (`00`–`06`), `user-guide/`, `technical/`, and `planning/`. |
| [`editors/`](../../editors/vscode/) | Official VS Code extension `v1.1.0` (`extension.js`, TextMate grammar in `syntaxes/`, snippets, `.vsix` package) connecting directly to `delsafec lsp`. |
| [`packaging/`](../../packaging/) | Distribution package manifests: WinGet `1.6.0` templates (`packaging/winget/`) and multi-OS Homebrew formula (`packaging/homebrew/delsafe.rb`). |
| [`scripts/`](../../scripts/) | Installers (`install.ps1`, `install.sh`), release packagers (`package_release.ps1`/`.sh`), WinGet manifest generator (`generate_winget_manifest.ps1`), and registry PR verifier (`verify_registry_entry.py`). |
| [`examples/`](../../examples/) | Standalone sample `.dels` programs (systems, inline assembly, stdlib demos). |
| `build.ps1` / `build.bat` / `build.sh` | Root scripts that build `bin/delsafec` using FPC and run `--doctor` + the test suite. |
| `bin/` & `generated/` | Build outputs: compiled `delsafec` binary plus generated `.pas` / `.c` / `.h` intermediate files. |

---

## 2. All 32 Compiler Source Files (`compiler/`)

The compiler is written in clean Object Pascal (`{$mode objfpc}{$H+}`) with zero external Pascal dependencies beyond the Free Pascal RTL (`SysUtils`, `Classes`, `Process`, etc.).

### Entry Point & CLI Driver (1 file)

| File | Approx. Size | Role in Plain English |
| :--- | :--- | :--- |
| `compiler/delsafec.lpr` | ~6,200 lines | Parses CLI flags (`build`, `run`, `test`, `lsp`, `emit`, `--explain`, `config`, `verify`, etc.) and orchestrates the full compiler pipeline. |

### Stage A: Frontend — Turning Text into an AST (6 units)

| Unit (`compiler/src/`) | Role in Plain English |
| :--- | :--- |
| `uDelSafeTokens.pas` | Defines every keyword, operator, and punctuation token (`TTokenKind`) and maps lowercase strings to keywords. |
| `uDelSafeLexer.pas` | Scans raw `.dels` characters into tokens (`TToken`), stripping comments and recognizing `///` doc comments, `$HEX`, `%BIN`, and `$"..."` strings. |
| `uDelSafeAST.pas` | Defines every AST node class (`TASTModule`, `TASTFunction`, `TASTRecordDecl`, `TASTStmt`, `TASTExpr`) plus `CloneASTNode` and `Dump`. |
| `uDelSafeParser.pas` | Reads tokens and builds the AST (`TDelSafeParser`), enforcing typed closers (`end if;`, `end record;`), parsing bitfields, `errdefer`, and `with (...)`. |
| `uDelSafeCfg.pas` | Evaluates `@cfg(...)` conditions (`windows`, `linux`, `freestanding`, `target = "c"`, `not(...)`) before type checking so dead target code is skipped cleanly. |
| `uDelSafeDerives.pas` | Expands `[derive(Debug, JSON, Clone, Equals)]` on records into real AST methods (`ToString`, `ToJSON`, `FromJSON`, `Clone`, `Equals`). |

### Stage B: Semantics, Safety & Lowering (7 units)

| Unit (`compiler/src/`) | Role in Plain English |
| :--- | :--- |
| `uDelSafeSymbols.pas` | Scoped symbol lookup table (`TScope`, `TSymbolTable`) tracking modules, variables, constants, functions, traits, and types. |
| `uDelSafeTypeChecker.pas` | Checks types, contracts, definite initialization (`E0381`), `Send`/`Sync` (`E0965`), `@must_use` (`E0966`), packed bitfields (`E0967`), `errdefer` (`E0968`), and stamps out generics. |
| `uDelSafeBorrowChecker.pas` | Enforces move-after-use (`E0382`), conflicting borrows (`E0499`/`E0502`), `Span<T>`/`ReadOnlySpan<T>` provenance (`E0310`), and RAII `Drop` safety. |
| `uDelSafeLowering.pas` | Simplifies high-level syntax (`?`, `record with`, `for..in`, `defer`, `errdefer`, RAII `Drop`) into plain statements shared by both backends. |
| `uDelSafeOptimizer.pas` | Performs safe AST cleanup (constant folding, `if true`/`while false` pruning, unreachable post-`return` dead-code removal). |
| `uDelSafeDiagnostics.pas` | Formats Rust-style colored multi-span error snippets, `delsafec --explain E0xxx` guides, and `MachineApplicable` source edits for `fix` / LSP. |
| `uDelSafeJSONDiag.pas` | Serializes diagnostics to structured JSON (`schema_version: "2.0"`) for AI agents, CI tools, and automation. |

### Stage C: Backends, ABI & Toolchains (6 units)

| Unit (`compiler/src/`) | Role in Plain English |
| :--- | :--- |
| `uDelSafeEmitterPascal.pas` | Translates the lowered AST into clean Object Pascal (`.pas` programs or `--unit` / `--freestanding` / BlaiseVue units, including `bitpacked record`). |
| `uDelSafeEmitterC.pas` | Translates the lowered AST into portable C99 (`.c` hosted, `--freestanding` `.h`/`.c`, WASM, `DELSAFE_BITPACKED`, sanitizers, and `#line` debug info). |
| `uDelSafeHeaderGen.pas` | Generates ANSI C/C++ `.h` headers (`emit-header`) for `export extern c`/`export stdcall` libraries with portable ABI macros (`DELSAFE_API`, `DELSAFE_BITPACKED`). |
| `uDelSafeToolchain.pas` | Invokes external compilers (`fpc`, `gcc`, `clang`, `pas2js`, `zig cc`, `ld.lld`, `docker`), locates `gcov`/`llvm-cov`, runs pure-Pascal PE32/PE32+ transitive DLL diagnostics, resolves `pkg-config`/`vcpkg`/`.lpk`, and runs `--doctor`. |
| `uDelSafeConfig.pas` | Reads/writes global (`~/.delsafe/config.json`) and project (`delsafe.json`) settings (`delsafec config`, release channels, toolchain overrides). |
| `uDelSafeIncremental.pas` | Caches SHA-256 digests, compiler stamps, and flag fingerprints for both `delsafec build` (`.delsafe/cache/build/`) and `delsafec test` (`.delsafe/cache/tests/`). |

### Stage D: Tooling & Ecosystem (12 units)

| Unit (`compiler/src/`) | Role in Plain English |
| :--- | :--- |
| `uDelSafeLSP.pas` | Embedded JSON-RPC Language Server powering VS Code diagnostics, hover, go-to-definition, references, inlay hints, signature help, outline, and quick-fixes. |
| `uDelSafeProject.pas` | Loads `delsafe.json` manifests, resolves multi-crate `"workspace"` DAGs, scaffolds projects (`delsafec new`), and manages dependencies/lockfiles. |
| `uDelSafeRegistry.pas` | Handles `delsafe-ecosystem` search, SHA-256 package verification, publishing (`pkg publish`), and security auditing (`pkg audit`). |
| `uDelSafeBindgen.pas` | Reads C `.h` headers (via Clang AST JSON) or Free Pascal `.pas` units to auto-generate typed `.dels` FFI bindings (`delsafec bindgen`). |
| `uDelSafeFormatter.pas` | Canonical code formatter (`delsafec fmt`) normalizing indentation, casing, spacing, and typed closers (`end if;`). |
| `uDelSafeLinter.pas` | Static analyzer (`delsafec lint`, rules `L001`–`L008`, `--fix`) catching style/clarity issues like unused imports, pointer style, or mixed logical precedence. |
| `uDelSafeVerify.pas` | Optional formal SMT contract verifier (`delsafec verify` / `--verify`) exporting pure/bounded contracts & subranges to Z3 / cvc5. |
| `uDelSafeDoc.pas` | Extracts `///` doc comments and contracts into static HTML + Markdown docs and runs embedded doctests (`delsafec doc --test`). |
| `uDelSafeFuzzer.pas` | Compiles Clang `libFuzzer` targets or `--replay` harnesses with ASan/UBSan (`delsafec fuzz`). |
| `uDelSafeBenchmark.pas` | Compiles and times benchmarks comparing Pascal vs. C99 (`delsafec bench`). |
| `uDelSafeProfiler.pas` | Instruments heap allocations (`delsafec profile`) to certify zero memory leaks (`unfreed blocks: 0`). |
| `uDelSafeUpgrade.pas` | Implements self-updating (`delsafec upgrade`) from GitHub releases or local source. |

---

➡️ **Next:** **[Chapter 01: Life of a Program Through `delsafec`](01_LIFE_OF_A_PROGRAM.md)**
