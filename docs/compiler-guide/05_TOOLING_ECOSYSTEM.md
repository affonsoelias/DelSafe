# Chapter 05: Tooling & Ecosystem Units

> **In Simple Words:** A modern compiler isn't just a translator — it includes the editor engine (LSP), package manager, code formatter, linter, FFI binding generator, doc site builder, fuzzer, benchmarker, and memory profiler right inside one `delsafec` binary. Here is what each tooling unit does.

---

## 1. IDE & Editor Intelligence
- **`uDelSafeLSP.pas` (`delsafec lsp`):** Speaks JSON-RPC over `stdin`/`stdout` with VS Code (`editors/vscode/extension.js`) and other LSP clients. Uses `uDelSafeLexer`, `uDelSafeParser`, `uDelSafeCfg`, `uDelSafeTypeChecker`, `uDelSafeBorrowChecker`, and `uDelSafeDiagnostics` in-memory to serve:
  - Live red/yellow squiggles (`publishDiagnostics`) with `@cfg` awareness.
  - One-click quick-fixes (`codeAction`, linked via `diagnostics`) powered directly by `TDiagSuggestion` edits (`E0381` `:= Default(...)`, `var` vs. `let`, `borrow` → `mut borrow`, `CStrToString`/`StringAsCStr`, all 23 `std/` auto-imports, typed `end if;`, `packed record` for bitfields, and Phase 89 migration fixes).
  - Multi-file CLI auto-fixer (`delsafec fix <file|dir> [--dry-run]`, up to 8 convergence passes) reusing the exact same diagnostic suggestions.
  - Autocomplete, hover types + `///` docs, go-to-definition (`F12`), cross-file references (`Shift+F12`), Document Outline, Workspace Symbols (`Ctrl+T`), Signature Help, Semantic Tokens, and Inlay Hints (`borrow`/`mut borrow`/`take`).

---

## 2. Projects, Workspaces & Package Registry
- **`uDelSafeProject.pas`:** Parses `delsafe.json`, builds multi-crate `"workspace"` dependency graphs (`-p <member>`, `--workspace`), scaffolds apps or libraries (`delsafec new [--lib]`), writes deterministic `sha256` `delsafe.lock` files, installs MSYS2/`vcpkg` native libs (`pkg add-sys`) and `.lpk`/Boss Pascal packages (`pkg add-fpc`), and cleans build artifacts (`delsafec clean`).
- **`uDelSafeRegistry.pas`:** Integrates with the remote `delsafe-ecosystem` catalog (`pkg search`, `pkg add <name>@<ver>`, `pkg audit`, `pkg publish`), verifying directory SHA-256 checksums and TLS URLs.
- **`uDelSafeUpgrade.pas`:** Checks and installs compiler updates (`delsafec upgrade`) for `stable` and `nightly` channels or rebuilds from local Git source (`--from-source`).

---

## 3. Code Quality, Docs & Binding Generation
- **`uDelSafeFormatter.pas` (`delsafec fmt`):** Tokenizes `.dels` files and re-emits canonical Pascal-style indentation, keyword casing, spacing, and block alignment without losing comments.
- **`uDelSafeLinter.pas` (`delsafec lint`, `--fix`):** Runs fast static quality rules (`L001`–`L008`, including `L008` `mixed-logical-precedence`), respecting `@allow(...)` suppressions and `delsafe.json` path-glob overrides (`lint.overrides`).
- **`uDelSafeDoc.pas` (`delsafec doc`, `--test`):** Extracts `///` comments, contracts (`require`/`ensure`), and ownership modes into static HTML + Markdown (`API.md`), and executes embedded ```` ```delsafe ```` examples as doctests.
- **`uDelSafeBindgen.pas` (`delsafec bindgen`):** Parses Clang AST JSON dumps from C `.h` headers (with multiline `#define` integer expression evaluation, full `enum` evaluation, and attribute-tolerant `extern c` function-pointer `typedef`s) — or parses Free Pascal `interface` sections directly (`--pascal`) — with optional `--safe-wrapper` scaffolding (`CStr` ↔ `String`, nullable pointers → `Option<^T>`/`Option<Pointer>`).

---

## 4. Verification, Fuzzing, Profiling & Benchmarking
- **`uDelSafeVerify.pas` (`delsafec verify` / `--verify`):** Optional formal SMT contract verifier exporting pure/bounded `contract require`/`ensure`, subrange bounds, division-by-zero, and overflow obligations to SMT-LIB 2 (`QF_NIA`) for Z3 or cvc5.
- **`delsafec check`, `delsafec watch` & `delsafec test --coverage` (`delsafec.lpr`):** Fast check-only mode skipping native codegen/linking, cross-platform recursive file watcher (`check`/`run`/`test`/`build`), isolated per-target incremental test caching (`--no-cache` via `uDelSafeIncremental.pas`), C99 `--coverage` mapped back to `.dels` lines via `#line` (`gcov`/`llvm-cov`, `--coverage-lcov`, `--coverage-json`), and Windows PE32/PE32+ transitive DLL health diagnostics (`delsafec doctor --check-dlls`).
- **`uDelSafeFuzzer.pas` (`delsafec fuzz`):** Wraps user fuzz targets (`function FuzzEntry(data: ReadOnlySpan<UInt8>) ...`) into a Clang `libFuzzer` (`LLVMFuzzerTestOneInput`) harness or deterministic corpus `--replay` runner under ASan/UBSan.
- **`uDelSafeProfiler.pas` (`delsafec profile`):** Wraps `malloc`/`realloc`/`free` counters around C99 runs (`--runs=N`, `--json`) to verify `unfreed blocks = 0` and measure runtime overhead.
- **`uDelSafeBenchmark.pas` (`delsafec bench`):** Discovers benchmark routines (`Bench*`), executes warmup + timed loops on Pascal and C99, and reports min/avg/max timings.

---

➡️ **Next:** **[Chapter 06: How to Contribute (Practical Recipes)](06_HOW_TO_CONTRIBUTE.md)**
