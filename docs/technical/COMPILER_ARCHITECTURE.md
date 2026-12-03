# Internal Architecture of the DelSafe Compiler (`delsafec`)

The official DelSafe compiler (`delsafec`) is implemented in **Free Pascal** as a modular, multi-stage pipeline compiler (with a self-hosting DelSafe frontend/emitter in `compiler/dels/`).

---

## 1. Compilation Pipeline

```text
  [ Source Code .dels ]
           |
           v
  [ 1. Lexical Analyzer (uDelSafeLexer) ] --------> Emits Token Stream (uDelSafeTokens)
           |
           v
  [ 2. Recursive Parser (uDelSafeParser) ] -------> Builds AST (uDelSafeAST)
           |                                        + @cfg Pruning (uDelSafeCfg)
           |                                        + [derive(...)] Expansion (uDelSafeDerives)
           v
  [ 3. Symbol Table & Type Checker ] ------------> Validates Scopes, Types & Exhaustiveness
           |                                        (uDelSafeSymbols, uDelSafeTypeChecker)
           v
  [ 4. Ownership Analyzer (Borrow Checker) ] ----> Enforces Ownership, Disjoint Fields & RAII Drop
           |                                        (uDelSafeBorrowChecker)
           v
  [ 5. AST Optimizer & Incremental Cache ] ------> Constant Folding / DCE (uDelSafeOptimizer)
           |                                        + SHA-256 Graph Cache (uDelSafeIncremental)
           v
  [ 6. Code Emitters & Toolchain (uDelSafeToolchain) ]
           |-- Option A (Default): Object Pascal Emitter (uDelSafeEmitterPascal) -> FPC / Pas2JS
           '-- Option B (--target=c/wasm): C99 Emitter (uDelSafeEmitterC) -------> GCC / Clang
```

---

## 2. Core Compiler Modules (`compiler/src/`)

### Frontend, Typing & Memory Safety
- **`uDelSafeTokens.pas`**: Token enumeration (`TTokenKind`), structural keywords, ownership modifiers, and line/column tracking.
- **`uDelSafeLexer.pas`**: Scanner supporting UTF-8 strings/escapes, `$FF`/`0xFF` hex, `%1010`/`0b1010` binary, raw inline `asm ... end asm;` blocks (disambiguated from `extern asm` declarations), and `//`, `///`, `{ }`, `/* */` comments.
- **`uDelSafeAST.pas`**: AST node hierarchy (`TASTModule`, `TASTRecordDecl`, `TASTEnumDecl`, `TASTFunction`, `TASTProgramBlock`, statements, and expressions).
- **`uDelSafeParser.pas`**: Hand-written recursive-descent parser for Units (`interface`/`implementation`), generics, tuples, lambdas, `match` guards, contracts, and mandatory typed `end <construct>;` closers, including trailing attribute forwarding across `const`/`type` sections.
- **`uDelSafeCfg.pas`** & **`uDelSafeDerives.pas`**: `@cfg(...)` inactive AST branch pruning (including `@cfg(freestanding)`, `@cfg(hosted)`, and `@cfg(profile = "...")`) and automatic `[derive(Debug, JSON, Clone, Equals)]` code synthesis.
- **`uDelSafeSymbols.pas`** & **`uDelSafeTypeChecker.pas`**: Lexical symbol tables, strict typing (`CChar`..`CULong`, strict `E0425` typed-`extern` enforcement, `CStr`/`String` isolation, C variadics), `let` immutability, monomorphization, UFCS resolution, `match` exhaustiveness checking, and `--freestanding` semantic enforcement (`E0950`).
- **`uDelSafeBorrowChecker.pas`**: Static ownership analyzer tracking `vsOwned`, `vsMoved`, `vsBorrowedShared`, `vsBorrowedMut`, disjoint field borrows, partial moves, and LIFO RAII `Drop` emission (`E0382`, `E0502`).

### Optimization, Caching & Code Generation
- **`uDelSafeOptimizer.pas`**: AST constant folding, algebraic simplifications, and dead-code elimination (`--opt` / `--release`).
- **`uDelSafeIncremental.pas`**: SHA-256 transitive dependency graph caching under `.delsafe/cache/build/` (`--incremental`).
- **`uDelSafeEmitterPascal.pas`**: Emits idiomatic Object Pascal programs and `--unit` files (plus shared `uDelSafeRuntime.pas`), bare-metal `--unit --freestanding` units (no `SysUtils`, `DelSafePanic` contract/assertion lowering), and Pas2JS (`--target=js`) code.
- **`uDelSafeEmitterC.pas`**: Emits portable C99 (plus `wasm32` target via Clang), Win32/POSIX threads, atomics, channels, bare-metal `--unit --freestanding` paired `.h`/`.c` zero-libc units (`static` private isolation, `DelSafePanic`), and conservative `-masm=intel` inline `asm` lowering (`E0951`).
- **`uDelSafeToolchain.pas`**: Cross-platform host detection for `fpc`, GCC/MSYS2 UCRT64, `clang`, `lld`, `pkg-config`, `pas2js`, direct `.a`/`.lib` static archive linking, and transitive Windows DLL bundling.

### Developer Tooling & Ecosystem Subsystems
- **`uDelSafeProject.pas`** & **`uDelSafeRegistry.pas`**: `delsafe.json` manifest, `delsafe.lock` lockfiles, `delsafec new`, `pkg` commands (`add`, `add-sys`, `add-fpc`, `audit`, `search`, `publish`).
- **`uDelSafeLSP.pas`** & **`uDelSafeJSONDiag.pas`**: Language Server Protocol engine (`delsafec lsp`) and `--emit-json-diag` schema output.
- **`uDelSafeFormatter.pas`**, **`uDelSafeLinter.pas`**, & **`uDelSafeDoc.pas`**: Canonical formatter (`fmt`), static linter (`lint` rules `L001`–`L007` with 3-level `delsafe.json` + `lint.overrides` + `@allow(...)` config, recursive directory scanning, and `--fix`), and HTML/Markdown/doctest generator (`doc`).
- **`uDelSafeBenchmark.pas`**, **`uDelSafeProfiler.pas`**, & **`uDelSafeHeaderGen.pas`**: Multi-backend benchmark harness (`bench`), heap leak profiler (`profile`), and complete C99/C++ header emitter (`emit-header` supporting `DELSAFE_STDCALL`, `@repr(C)`/`packed`/`@align`, `union`, fixed arrays, `cfn` pointers, `DelSafeSpan_<T>`, literal `#define`s, variadics `, ...`, and `@link_name`).
- **`uDelSafeUpgrade.pas`** & **`uDelSafeBootstrap.pas`**: Self-updater with SHA-256 verification and atomic rollback (`upgrade` / `channel`), plus Stage 1–3 self-hosting bootstrapper (`bootstrap`).

---

## 3. Integrated Test Runner Architecture (`tests/`)

`compiler/delsafec.lpr` (`HandleProjectTest` and `EmitFreestandingUnitToMemory`) discovers all `*_test.dels` and `*_fail.dels` files under `tests/` (excluding helper modules in `tests/fixtures/`) and executes three test modes across Free Pascal and C99:
1. **`tests/language/`**: Compiles and runs native binaries (`Assert` exit status `0`).
2. **`tests/compile_fail/`**: Compiles failing inputs and asserts case-insensitive substring matches from `// expect-error:` directives.
3. **`tests/freestanding/`**: Runs in-memory `--unit --freestanding` emissions (`InterfaceOnly` dependency resolution) for Pascal and C99 (`.c` + `.h`) without requiring external cross-binutils, validating `// target:`, `// expect-error:`, `// expect-emit-*`, `// forbid-emit-*`, `// expect-header-c:`, and `// forbid-header-c:`.
