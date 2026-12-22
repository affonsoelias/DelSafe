# DelSafe `v0.7.0` Release Readiness & Verification Report

**Compiler Version Verified:** `delsafec 0.7.0` (`690d2dc`)
**Release Date:** `2026-12-21`
**Status:** **PUBLISHED** — [`v0.7.0`](https://github.com/affonsoelias/DelSafe/releases/tag/v0.7.0)

---

## 1. Compiler Test Suite, CI & Release Verification

| Check | Scope | Result |
| :--- | :--- | :--- |
| Differential test suite (`delsafec test --diff`) | Byte-for-byte stdout, exit code, compile-error & freestanding emit parity | **`141/141 identical | 0 diverged`** (`2` target-specific skipped at `v0.7.0` cut; expanded to **`143/143`** on post-release `main`) |
| `phase90` targeted tests (`delsafec test phase90 --target=all --no-cache`) | `@uninit` (`E0381`), compile-fail guards & freestanding bare-metal polish | **`FPC 5/5 | C99 5/5`** (`0 failed`) |
| Documentation audit | Complete module examples & relative Markdown links across `docs/` | **`90/90` passing examples**, **`0` broken relative links** |
| GitHub Actions CI ([`50938805664`](https://github.com/affonsoelias/DelSafe/actions/runs/50938805664)) | `C99 Hardening & Differential Testing`, `windows-latest`, `macos-latest`, `ubuntu-latest` | **`4/4 success`** (`2m36s`, `5m40s`, `4m25s`, `1m48s`) |
| Release workflow ([`50939770213`](https://github.com/affonsoelias/DelSafe/actions/runs/50939770213)) | `Check Release Needed`, `Package VS Code Extension`, Windows/Ubuntu/macOS builds, `publish` | **`6/6 success`** (`8m01s` total) |

---

## 2. Major Milestones Delivered in `v0.7.0`

- **Phase 86 — Shutdown Hooks & Socket Readiness Polling:**
  - Added `std/signal.dels` (`SIG_INT`, `SIG_TERM`, `InstallShutdownHook`, `ShutdownRequested`, `LastShutdownSignal`, `ResetShutdownFlag`, `TriggerShutdown`) and socket readiness polling (`SocketPollReady` / `SocketPollFds`).
- **Phase 88 — Zero-Syntax Developer Experience Tooling (`88.1`–`88.7`):**
  - Instant `delsafec check [file|dir]` (with `-p`/`--workspace` support) skipping native codegen/linking.
  - Cross-platform live file watcher `delsafec watch [check|run|test|build]`.
  - Enhanced `delsafec bindgen` (`#define` backslash continuations, two-pass C integer constant-expression evaluator, Clang AST enums, `extern c` function-pointer `typedef`s, and `--safe-wrapper`).
  - Pure-Pascal recursive Windows PE32/PE32+ DLL diagnostics (`delsafec doctor --check-dlls[=<file>]` and automatic `STATUS_DLL_NOT_FOUND` hints).
  - Expanded LSP quick-fixes & multi-file `delsafec fix` (`E0381` `:= Default(...)`, `borrow`/`mut borrow`, all 23 `std/` auto-imports, and Phase 89 migration fixes).
  - Incremental multi-module build & test cache (`--no-cache`, `--force`) and C99 `gcov`/`llvm-cov` test coverage (`delsafec test --coverage`, `--coverage-lcov`, `--coverage-json`).
- **Phase 89 — Canonical Syntax & Dual-Backend Hygiene (`89.1`–`89.9`):**
  - `<>`-only inequality (retiring `!=`), separated boolean `and`/`or` vs. pure bitwise `&`/`|`, `L008` (`mixed-logical-precedence`) lint warning, and `E0428` case-insensitive identifier collision check for Free Pascal parity.
  - Canonical `return Type` on functions, function types, and lambdas; mandatory `is` on multi-statement block lambdas (keeping `=>` for single-expression lambdas).
  - Canonical `[derive(...)]` (removing `@derive(...)`), unified C-ABI `extern c` (retiring `cdecl`), Delphi-style `match expr do` (`:`, `if`, `;`, `Some(let v)`), and `public`/`private` visibility keywords (removing `pub`/`priv`).
- **Phase 90 — Systems & Bare-Metal Polish (`90.1`–`90.4`):**
  - Embedded compile-time build date and git commit hash (`DELSAFE_GIT_HASH`) in `delsafec --version`.
  - FPC companion ELF section emitter (`--emit-sections-asm`) bypassing FPC 3.2.2's 16-byte `.bss` alignment cap with zero warnings.
  - Opt-in `@uninit` attribute for mutable unmanaged non-`Drop` buffers (`E0381`).
  - Expanded pure Intel freestanding `asm ... end asm;` allowlist with exact implicit clobbers, `lock` prefix, and bracket-aware reserved keyword handling.
- **Documentation Overhaul:**
  - Added Language Reference (`docs/reference/01`–`15`, including Error Handling and Concurrency), `docs/user-guide/MIGRATION_GUIDE.md`, and expanded escapes, `///` doc comments, FFI/`stdcall`, and `CLI_GUIDE.md` examples.

---

## 3. Real-World Dogfooding Validation

- **[Kernel Safira](https://github.com/affonsoelias/KernelSafira) (Bare-Metal x86_64 OS Kernel):**
  - Fases 6–8 migrated to canonical `extern c`; `delsafec check` completed in **`63 ms`**.
  - Dual freestanding builds succeeded cleanly: `-Backend pascal` (**`151,408 bytes`**) and `-Backend c` (**`58,508 bytes`**, zero warnings).
  - Compiler fixes driven by Kernel Safira landed in `v0.7.0` (`ff314d5`): non-`export` `extern c` in `interface` + `implementation` (`extern_c_unit_impl_test.dels`), `paths.delsafe` honoring across `check`/`fix`/`lint`, and `L002` (`unused-import`) unqualified call scanning.
- **Zephyr (`BlaiseVue` `vendor/zephyr`):**
  - Exercised end-to-end across **`v0.2.0`–`v0.7.0`** (dynamic routing, middleware pipeline, concurrency, SQLite/PostgreSQL ORM & Auto-REST, SOA/RPC, OpenAPI 3.1, OpenSSL 4.1 auth/crypto, lock-striped cache/Redis RESP2, job queues/cron, DDD/CQRS, outbound HTTPS client, and native PDF 1.4).
  - **48 tests passing** across both backends (`FPC 1/1 | C99 1/1`) with `delsafec test --diff` **`1/1 identical | 0 diverged`**.

---

## 4. Published Release Assets & SHA-256 Checksums

All assets were published on [`v0.7.0`](https://github.com/affonsoelias/DelSafe/releases/tag/v0.7.0) (`2026-12-22T01:03:56Z`):

| Asset | SHA-256 |
| :--- | :--- |
| `delsafe-v0.7.0-windows-x86_64.zip` | `528316d338002e96e1897a115cc370e39c2257ed816df7b6b30af94812c7eb5b` |
| `delsafe-v0.7.0-linux-x86_64.tar.gz` | `e79257aff4f62f3c1a1ec5ad84f3154ea1f6f4eb047a8f502c68675a2313ab30` |
| `delsafe-v0.7.0-macos-aarch64.tar.gz` | `06696523cc3caaedd55b31b267eb936639e2175726dd52913b1a1bd25e505167` |
| `delsafe-lang-1.1.0.vsix` | *(VS Code extension package — see `SHA256SUMS.txt` / release page)* |
| `SHA256SUMS.txt` | *(Canonical checksum index published alongside archives)* |

> Package manager manifests (`packaging/winget/AffonsoElias.DelSafe.installer.yaml` and `packaging/homebrew/delsafe.rb`) have been synchronized with these `v0.7.0` SHA-256 digests on post-release `main`.

---

## 5. Post-Release Stabilization (`v0.7.1` Track)

Syntax changes and major new compiler features are paused after `v0.7.0` while real-world dogfooding drives targeted stabilization fixes. The following improvements have already landed locally on `main` after the `v0.7.0` tag:

- **Cross-platform executable & `std/` resolution** (`GetCompilerExecutablePath` / `GetCompilerStdDir` in `uDelSafeConfig.pas`): fixes macOS/POSIX `ParamStr(0)` when invoked via `PATH` or symlinks.
- **Win32 C99 collision escaping** (`CFuncName` in `uDelSafeEmitterC.pas`): prefixes non-`extern`/non-`export` functions colliding with `<windows.h>` APIs/macros (e.g., `Time.Sleep`, `FS.GetFileSize`, `FS.MoveFile`, `CloseHandle`) with `ds_`.
- **Recursive `record` / payload `enum` with `array of Self`** (`uDelSafeEmitterPascal.pas`): emits inline `array of T<Name>` and breaks topological-sort cycles for Free Pascal parity.
- **Standalone WebAssembly (`__wasm__`) runtime & guide** (`uDelSafeEmitterC.pas`, [`docs/user-guide/WEBASSEMBLY.md`](../user-guide/WEBASSEMBLY.md)): adds `calloc`/`realloc` bump-allocator support, `#define fprintf(...) ((void)0)` + `__builtin_trap()`, and pure-C 64-bit multiply overflow checks avoiding `__multi3`.

See [`DEVELOPMENT_ROADMAP.md`](DEVELOPMENT_ROADMAP.md) for the live `v0.7.1` checklist and deferred **`v0.8.0`** milestones (**Phase 87** & **Phase 86.2**).
