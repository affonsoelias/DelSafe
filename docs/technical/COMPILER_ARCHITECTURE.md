# Internal Architecture of the DelSafe Compiler (`delsafec`)

The official DelSafe compiler (`delsafec`) is implemented in **Free Pascal** as a modular, multi-stage pipeline compiler.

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
  [ 4. Ownership Analyzer (Borrow Checker) ] ----> Branch Flow, Lifetimes & Ownership
           |                                        (uDelSafeBorrowChecker)
           v
  [ 5. Shared AST Lowering Pass ] ---------------> Desugars if/match-expr, '?', for..in, defer & Drop
           |                                        (uDelSafeLowering)
           v
  [ 6. AST Optimizer & Incremental Cache ] ------> Constant Folding / DCE (uDelSafeOptimizer)
           |                                        + SHA-256 Graph Cache (uDelSafeIncremental)
           v
  [ 7. Code Emitters & Toolchain (uDelSafeToolchain) ]
           |-- Option A (Default): Object Pascal Emitter (uDelSafeEmitterPascal) -> FPC / Pas2JS
           '-- Option B (--target=c/wasm): C99 Emitter (uDelSafeEmitterC) -------> GCC / Clang
```

---

## 2. Core Compiler Modules (`compiler/src/`)

### Frontend, Typing & Memory Safety
- **`uDelSafeTokens.pas`**: Token enumeration (`TTokenKind`), structural keywords, ownership modifiers, and line/column tracking.
- **`uDelSafeLexer.pas`**: Scanner supporting UTF-8 strings/escapes, `$FF`/`0xFF` hex, `%1010`/`0b1010` binary, raw inline `asm ... end asm;` blocks (disambiguated from `extern asm` declarations), and `//`, `///`, `{ }`, `/* */` comments.
- **`uDelSafeAST.pas`**: AST node hierarchy (`TASTModule` including per-module `.dels` `SourceFile` / `ModuleFiles` paths for multi-file `#line` mapping, `TASTRecordDecl`, `TASTEnumDecl`, `TASTFunction`, `TASTProgramBlock`, statements, and expressions).
- **`uDelSafeParser.pas`**: Hand-written recursive-descent parser for Units (`interface`/`implementation`), generics, tuples, lambdas, `match` guards, contracts, and mandatory typed `end <construct>;` closers, including trailing attribute forwarding across `const`/`type` sections.
- **`uDelSafeCfg.pas`** & **`uDelSafeDerives.pas`**: `@cfg(...)` inactive AST branch pruning (including `@cfg(freestanding)`, `@cfg(hosted)`, `@cfg(profile = "...")`, and `@cfg(os/target_os/arch/target_arch/macos)` for cross-compilation) and automatic `[derive(Debug, JSON, Clone, Equals)]` code synthesis.
- **`uDelSafeSymbols.pas`** & **`uDelSafeTypeChecker.pas`**: Lexical symbol tables (using `ResolveTypeSymbol` in type positions to tolerate case-insensitive shadowing), strict typing (`CChar`..`CULong`, strict `E0425` typed-`extern` enforcement, `CStr`/`String` isolation, C variadics), `let` immutability, monomorphization, UFCS resolution, `match` exhaustiveness checking, `--freestanding` semantic enforcement (`E0950`), and C-ABI boundary enforcement (`E0960`, see [ABI_AND_STABILITY.md](ABI_AND_STABILITY.md)).
- **`uDelSafeBorrowChecker.pas`**: Static ownership analyzer with branch-sensitive snapshot flow and divergence tracking (`if`/`match`/`try`/loops), loop-iteration move soundness (`E0382`), disjoint field borrows, returned/escaping local borrow lifetime verification (`E0310`), and borrow conflict detection (`E0499`/`E0502`/`E0505`).
- **`uDelSafeLowering.pas`**: Shared post-borrow-check AST desugaring pass factoring `TASTIfExpr`, `TASTMatchExpr`, statement-level `?`, 1-D array/`Span<T>` `for..in` loops, LIFO `TASTDeferStmt` splicing, explicit `impl Drop` lowering (`SkipAutoDrop` double-drop guard), and shared RAII/escape analysis ahead of both emitters.
- **`uDelSafeDiagnostics.pas`** & **`uDelSafeJSONDiag.pas`**: Multi-error recovery (`TDiagnosticsBag`), Rust-grade ANSI multi-span source snippet renderer, Levenshtein `"did you mean"` hints, built-in `delsafec --explain` manual, `delsafec fix` `MachineApplicable` edits, and `--emit-json-diag` `v2.0` structured JSON output.

### Optimization, Caching & Code Generation
- **`uDelSafeOptimizer.pas`**: AST constant folding, algebraic simplifications, and dead-code elimination (`--opt` / `--release`).
- **`uDelSafeIncremental.pas`**: SHA-256 transitive dependency graph caching under `.delsafe/cache/build/` (`--incremental`).
- **`uDelSafeEmitterPascal.pas`**: Emits idiomatic Object Pascal programs and `--unit` files (unified lossless `TDelSafeOpt_<T>`/`TDelSafeRes_<V>__<E>` monads, strict `public`/`private` visibility + transitive type promotion, shared `uDelSafeRuntime.pas`, installable `--lpk` Lazarus packages, `--pascal-helpers` `record helper` UFCS wrappers, qualified `import pascal ... as Alias`, and typed `extern pascal class`), bare-metal `--unit --freestanding` units (no `SysUtils`, `DelSafePanic` contract/assertion lowering), and Pas2JS (`--target=js`) code.
- **`uDelSafeEmitterC.pas`**: Emits portable C99 (unified lossless `DelSafeOpt_<T>`/`DelSafeRes_<V>__<E>` monads, `TryGetFixedArrayInfo` parameter bounds handling, plus `wasm32` target via Clang), Win32/POSIX threads, atomics, channels, bare-metal `--unit --freestanding` paired `.h`/`.c` zero-libc units (`static` private isolation, `DelSafePanic`), conservative `-masm=intel` inline `asm` lowering (`E0951`), and multi-file `#line <line> "<file.dels>"` source-map directives (`--debug` / `-g`, opt-out via `--no-line-directives`).
- **`uDelSafeConfig.pas`** & **`uDelSafeToolchain.pas`**: Layered configuration loader (`~/.delsafe/config.json` + project/workspace `delsafe.json` `"toolchain"` blocks + `DELSAFE_*` env vars) and cross-platform host detection for `fpc`, GCC/MSYS2 UCRT64/MINGW64/CLANG64, `clang`, `lld`, `pkg-config`, `pas2js`, `vcpkg` (`VCPKG_EXE`, `VCPKG_ROOT`, project `vcpkg_installed/<triplet>/`, `PKG_CONFIG_PATH` prepending, `ResolveVcpkgFallbackLib`), Lazarus `.lpk` XML & Boss `boss.json` unit resolution (`ResolvePascalPackagePaths`), pluggable C cross-compilation drivers (`ResolveCrossTargetSpec`/`CompileWithCrossC` supporting `zig cc`, `clang + ld.lld`, and Docker/Podman), direct `.a`/`.lib` static archive linking, transitive Windows MSYS2 + `vcpkg` DLL bundling, DWARF debug symbol wiring (`-O0 -g` / `-O- -gw -gl`), sanitizer/libFuzzer probing, provenance diagnostics (`--doctor`), and exact stdout capture (`RunProcessCaptureExact`).

### Developer Tooling & Ecosystem Subsystems
- **`uDelSafeProject.pas`** & **`uDelSafeRegistry.pas`**: `delsafe.json` manifest (`new --lib`, `cross`, `targets[]`, `vcpkg_triplet`), `delsafe.lock` real `sha256-...` digests + transitive SemVer conflict detection, `add-sys --vcpkg --manifest`, remote `delsafe-ecosystem` index syncing, `delsafec pkg publish` pre-publish validation gates + `--local`/PR submission via `gh` CLI or `DELSAFE_REGISTRY_TOKEN` (paired with `scripts/verify_registry_entry.py`), plus `audit`, `update`, and `search`.
- **`uDelSafeLSP.pas`**: Language Server Protocol engine (`delsafec lsp`) providing `@cfg`-aware diagnostics, `textDocument/formatting`, `textDocument/rename`, live `TDiagEdit` `codeAction` quick-fixes, `documentSymbol` outline, transitive import resolution, and cross-module `definition` (`F12`).
- **`uDelSafeFormatter.pas`**, **`uDelSafeLinter.pas`**, & **`uDelSafeDoc.pas`**: Canonical formatter (`fmt`), static linter (`lint` rules `L001`–`L007` with 3-level `delsafe.json` + `lint.overrides` + `@allow(...)` config, recursive directory scanning, and `--fix`), and HTML/Markdown/doctest generator (`doc`).
- **`uDelSafeBenchmark.pas`**, **`uDelSafeProfiler.pas`**, **`uDelSafeFuzzer.pas`**, **`uDelSafeHeaderGen.pas`**, & **`uDelSafeBindgen.pas`**: Multi-backend benchmark harness (`bench`), heap leak profiler (`profile`), C99 fuzzing harness generator (`fuzz`: Clang `libFuzzer` `LLVMFuzzerTestOneInput` and portable `--replay` corpus runner with ASan-preserving per-iteration runtime allocation reclamation), complete C99/C++ header emitter (`emit-header` supporting `DELSAFE_STDCALL`, `@repr(C)`/`packed`/`@align`, `union`, fixed arrays, `cfn` pointers, `DelSafeSpan_<T>`, literal `#define`s, variadics `, ...`, and `@link_name`), and automated binding generator (`bindgen`: Clang `-ast-dump=json` C header importer + Free Pascal `interface` unit parser).
- **`uDelSafeUpgrade.pas`**: Self-updater with SHA-256 verification and atomic rollback (`upgrade` / `channel`).

---

## 3. Integrated Test Runner, Differential Parity & Fuzzing (`tests/`)

`compiler/delsafec.lpr` (`HandleProjectTest`, `HandleDifferentialTest`, `HandleFuzzCommand`, and `EmitFreestandingUnitToMemory`) discovers all `*_test.dels` and `*_fail.dels` files under `tests/` (excluding helper/fuzz modules in `tests/fixtures/` and `tests/fuzz/`) and executes four verification modes across Free Pascal and C99:
1. **`tests/language/`** & **`tests/abi/`**: Compiles and runs native binaries (`Assert` exit status `0`, optionally instrumented via `--sanitize=address|undefined|all` on C99), plus cross-backend ABI layout/monad/FFI golden checks (`tests/abi/abi_layout_and_monads_test.dels`).
2. **`tests/compile_fail/`**: Compiles failing inputs and asserts case-insensitive substring matches from `// expect-error:` directives.
3. **`tests/freestanding/`**: Runs in-memory `--unit --freestanding` emissions (`InterfaceOnly` dependency resolution) for Pascal and C99 (`.c` + `.h`) without requiring external cross-binutils, validating `// target:`, `// expect-error:`, `// expect-emit-*`, `// forbid-emit-*`, `// expect-header-c:`, and `// forbid-header-c:`.
4. **Differential Testing (`--diff`) & Seed-Corpus Fuzzing (`fuzz`):** `test --diff` runs both Free Pascal and C99 targets and asserts byte-for-byte identical stdout, exit codes, freestanding parity, and error messages; `tests/fuzz/` holds JSON/HTTP fuzz targets and deterministic regression corpora replayed under sanitizers (`delsafec fuzz ... --replay`) or live Clang `libFuzzer` in CI (`hardening-and-diff`).
