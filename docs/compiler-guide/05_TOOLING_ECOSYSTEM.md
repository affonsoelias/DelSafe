# Chapter 05: Tooling & Ecosystem Units

> **In Simple Words:** A modern compiler isn't just a translator — it includes the editor engine (LSP), package manager, code formatter, linter, FFI binding generator, doc site builder, fuzzer, benchmarker, and memory profiler right inside one `delsafec` binary. Here is what each tooling unit does.

---

## 1. IDE & Editor Intelligence
- **`uDelSafeLSP.pas` (`delsafec lsp`):** Speaks JSON-RPC over `stdin`/`stdout` with VS Code (`editors/vscode/extension.js`) and other LSP clients. Uses `uDelSafeLexer`, `uDelSafeParser`, `uDelSafeCfg`, `uDelSafeTypeChecker`, `uDelSafeBorrowChecker`, and `uDelSafeDiagnostics` in-memory to serve:
  - Live red/yellow squiggles (`publishDiagnostics`) with `@cfg` awareness.
  - One-click quick-fixes (`codeAction`) powered directly by `TDiagSuggestion` edits (`var` vs. `let`, typed `end if;`, `packed record` for bitfields).
  - Autocomplete, hover types + `///` docs, go-to-definition (`F12`), cross-file references (`Shift+F12`), Document Outline, Workspace Symbols (`Ctrl+T`), Signature Help, Semantic Tokens, and Inlay Hints (`borrow`/`mut borrow`/`take`).

---

## 2. Projects, Workspaces & Package Registry
- **`uDelSafeProject.pas`:** Parses `delsafe.json`, builds multi-crate `"workspace"` dependency graphs (`-p <member>`, `--workspace`), scaffolds apps or libraries (`delsafec new [--lib]`), writes deterministic `sha256` `delsafe.lock` files, installs MSYS2/`vcpkg` native libs (`pkg add-sys`) and `.lpk`/Boss Pascal packages (`pkg add-fpc`), and cleans build artifacts (`delsafec clean`).
- **`uDelSafeRegistry.pas`:** Integrates with the remote `delsafe-ecosystem` catalog (`pkg search`, `pkg add <name>@<ver>`, `pkg audit`, `pkg publish`), verifying directory SHA-256 checksums and TLS URLs.
- **`uDelSafeUpgrade.pas`:** Checks and installs compiler updates (`delsafec upgrade`) for `stable` and `nightly` channels or rebuilds from local Git source (`--from-source`).

---

## 3. Code Quality, Docs & Binding Generation
- **`uDelSafeFormatter.pas` (`delsafec fmt`):** Tokenizes `.dels` files and re-emits canonical Pascal-style indentation, keyword casing, spacing, and block alignment without losing comments.
- **`uDelSafeLinter.pas` (`delsafec lint`, `--fix`):** Runs fast static quality rules (`L001`–`L007`), respecting `@allow(...)` suppressions and `delsafe.json` path-glob overrides (`lint.overrides`).
- **`uDelSafeDoc.pas` (`delsafec doc`, `--test`):** Extracts `///` comments, contracts (`require`/`ensure`), and ownership modes into static HTML + Markdown (`API.md`), and executes embedded ```` ```delsafe ```` examples as doctests.
- **`uDelSafeBindgen.pas` (`delsafec bindgen`):** Parses Clang AST JSON dumps from C `.h` headers — or parses Free Pascal `interface` sections directly (`--pascal`) — to emit ready-to-import typed `.dels` wrapper modules.

---

## 4. Verification, Fuzzing, Profiling & Benchmarking
- **`uDelSafeFuzzer.pas` (`delsafec fuzz`):** Wraps user fuzz targets (`function FuzzEntry(data: ReadOnlySpan<UInt8>) ...`) into a Clang `libFuzzer` (`LLVMFuzzerTestOneInput`) harness or deterministic corpus `--replay` runner under ASan/UBSan.
- **`uDelSafeProfiler.pas` (`delsafec profile`):** Wraps `malloc`/`realloc`/`free` counters around C99 runs (`--runs=N`, `--json`) to verify `unfreed blocks = 0` and measure runtime overhead.
- **`uDelSafeBenchmark.pas` (`delsafec bench`):** Discovers benchmark routines (`Bench*`), executes warmup + timed loops on Pascal and C99, and reports min/avg/max timings.

---

➡️ **Next:** **[Chapter 06: How to Contribute (Practical Recipes)](06_HOW_TO_CONTRIBUTE.md)**
