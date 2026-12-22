# DelSafe Official Documentation

> **"The structure and discipline of Object Pascal, the uncompromising memory safety of an affine Borrow Checker, and a developer experience designed for both humans and AI agents."**

Welcome to the official documentation for the **DelSafe Programming Language (DelSafe)**. The documentation is organized into dedicated sections for complete beginners, everyday developers, systems engineers, and compiler contributors.

> **Complete beginner or unfamiliar with systems terms?** Start with the **[Plain-English Glossary](GLOSSARY.md)** and **[Chapter 00: Programming & Memory Fundamentals](course/00_FUNDAMENTALS.md)** before diving into syntax.

---

## Documentation Map

### 1. [The DelSafe Masterclass Course](course/README.md)
A comprehensive, progressive 15-chapter curriculum (`00`–`14`) written in plain English that takes you from zero prerequisites to application services and bare-metal kernels:
- **[Curriculum Index](course/README.md):** Starts with no-jargon fundamentals (`00_FUNDAMENTALS.md`), walks step by step through types, contracts, the Borrow Checker, records/UFCS, `errdefer`, concurrency, and FFI, and concludes with capstone projects (`13_CAPSTONE_PROJECT.md` and `14_SYSTEMS_BAREMETAL.md`).

### 2. [Language Reference (`reference/`)](reference/README.md)
Direct, topic-by-topic manual with compiler-verified examples for every core construct:
- **[01. Basic Syntax](reference/01_BASIC_SYNTAX.md)** · **[02. Constants & Variables](reference/02_CONSTANTS_AND_VARIABLES.md)** · **[03. Data Types](reference/03_DATA_TYPES.md)** · **[04. Operators & Precedence](reference/04_OPERATORS.md)**
- **[05. Decision Making](reference/05_DECISION_MAKING.md)** · **[06. Loops](reference/06_LOOPS.md)** · **[07. Arrays, Matrices & Spans](reference/07_ARRAYS_MATRICES_AND_SPANS.md)** · **[08. Sets & Maps](reference/08_SETS_AND_MAPS.md)**
- **[09. Records, Unions & Traits](reference/09_RECORDS_UNIONS_AND_TRAITS.md)** · **[10. Functions, Procedures & Lambdas](reference/10_FUNCTIONS_PROCEDURES_AND_LAMBDAS.md)** · **[11. Pointers & Unsafe](reference/11_POINTERS_AND_UNSAFE.md)** · **[12. Memory Management](reference/12_MEMORY_MANAGEMENT.md)** · **[13. Modules & Units](reference/13_MODULES_AND_UNITS.md)** · **[14. Error Handling](reference/14_ERROR_HANDLING.md)** · **[15. Concurrency](reference/15_CONCURRENCY.md)**

### 3. [Plain-English Glossary](GLOSSARY.md)
- **[Glossary of Concepts](GLOSSARY.md):** Clear, analogy-driven explanations of every term used across the docs (Compiler, Lexer, Parser, AST, Lowering, Stack vs. Heap, Ownership/Borrow, ABI, `Span<T>`/`ReadOnlySpan<T>`, `errdefer`, Bitfields, Freestanding, UFCS, and Monomorphization).

### 4. [Compiler Internals Book (`compiler-guide/`)](compiler-guide/README.md)
A 7-chapter, plain-English walkthrough showing how `delsafec` works inside:
- **[Compiler Guide Index](compiler-guide/README.md):** Reading tracks from overview (`00_PROJECT_MAP.md`, `01_LIFE_OF_A_PROGRAM.md`) through Frontend (`02`), Semantics/Safety/Lowering (`03`), Backends/ABI (`04`), Tooling (`05`), and Contribution Recipes (`06_HOW_TO_CONTRIBUTE.md`).

---

### 5. [User Guides](user-guide/)
Practical manuals for writing, building, and maintaining applications in DelSafe:
- **[Beginner's Guide](user-guide/BEGINNERS_GUIDE.md):** Environment requirements (Free Pascal, MSYS2/GCC, Clang, `vcpkg`, Zig `zig cc` for cross-compilation, `pkg-config`), quickstart, `delsafec --doctor`, `delsafec config`, and creating projects with `delsafec new`.
- **[Syntax Cheatsheet](user-guide/SYNTAX_CHEATSHEET.md):** Concise reference for `program Main;`, `interface`/`implementation` Units, mandatory typed `end` closers, `distinct type`, `ReadOnlySpan<T>`, `record with (...)`, `errdefer`, `packed record` bitfields, `@uninit`, and `asm ... end asm;`.
- **[Migration Guide (Pre-89 → Canonical)](user-guide/MIGRATION_GUIDE.md):** Before/after table and automated `delsafec fix` workflow for migrating pre-Phase 89 code to canonical DelSafe syntax.
- **[Standard Library & Intrinsics](user-guide/STANDARD_LIBRARY.md):** Complete reference of all 23 `std/*.dels` modules (`Bytes`, `Cli`, `Collections`, `Crypto`, `DateTime`, `Env`, `FS`, `HTTP`, `IO`, `JSON`, `Log`, `Math`, `Net`, `Path`, `Process`, `Random`, `Signal`, `Strings`, `Sync`, `Testing`, `Time`, `Url`, `UTF8`) and built-in intrinsics (including UFCS helpers `Filter`/`Map`/`Find`/`Any`/`All`/`Fold`, socket readiness polling, and overflow arithmetic).
- **[CLI Reference Manual](user-guide/CLI_GUIDE.md):** Complete reference of all `delsafec` compiler commands (`new`, `build`, `run`, `check`, `watch`, `test`, `--coverage`, `--no-cache`, `fuzz`, `bench`, `profile`, `verify`, `lint`, `fix`, `fmt`, `doc`, `emit`, `emit-header`, `bindgen --safe-wrapper`, `doctor --check-dlls`, `config`, `upgrade`, `channel`, `--explain`, `--overflow-checks`, `--debug`, `--no-line-directives`, `--sanitize`, `--diff`, and cross-compilation flags).
- **[Cross-Compilation Guide (`Windows -> Linux x86_64 / aarch64`)](user-guide/CROSS_COMPILATION.md):** First-class cross-compilation with `--os`, `--arch`, `--target-triple`, `--libc=musl|gnu`, `--static`, `delsafe.json` `targets[]`, `@cfg(os/arch)`, and `zig cc` / Clang+`ld.lld` / Docker drivers.
- **[WebAssembly Guide (`--target=wasm`)](user-guide/WEBASSEMBLY.md):** Standalone `wasm32 -nostdlib` compilation via Clang/LLD, `--html` browser runner, `--manifest` (`.wasm.json`), JS/Node.js interop with `delsafe_wasm_alloc` / `delsafe_wasm_reset_heap`, multi-target `delsafe.json`, and standalone runtime limitations.
- **[Debugging Guide (DWARF & `#line`)](user-guide/DEBUGGING.md):** Native GDB, LLDB, and VS Code debugging with `--debug`/`-g`, C99 `#line` `.dels` source maps, Free Pascal `-gw -gl`, and ready-to-use `.vscode/launch.json` + `.vscode/tasks.json` recipes.
- **[Package Manager](user-guide/PACKAGE_MANAGEMENT.md):** Managing Registry (`delsafec new --lib`, `delsafec pkg publish`, `verify-registry-pr.yml`, official `delsafe-sqlite`/`delsafe-jwt`/`delsafe-dotenv` packages), Git, local, and native (`add-sys` via MSYS2/`vcpkg`, `add-fpc` including `.lpk`/Boss packages) dependencies, `sha256` `delsafe.lock` digests, and security audits.
- **[Ownership & Borrowing Concepts](user-guide/OWNERSHIP_AND_BORROWING.md):** Practical guide to `take`, `borrow`, `mut borrow`, disjoint field borrows, `Box<T>`, and RAII `Drop`.

---

### 6. [Technical Documentation](technical/)
Formal specifications and compiler architecture:
- **[ABI & Stability Policy](technical/ABI_AND_STABILITY.md):** Three-tier ABI compatibility contract (C-ABI, Freestanding Bare-Metal, Pascal Units), versioning guarantees, and FFI boundary rules (`E0960`).
- **[Language Specification](technical/LANGUAGE_SPECIFICATION.md):** Formal EBNF grammar, type system, UFCS, traits, tuples/closures, `asm ... end asm;`, and zero-boilerplate FFI (`import c`, `import pascal`).
- **[Concurrency & Low-Level Architecture](technical/CONCURRENCY_AND_LOW_LEVEL.md):** OS threading (`spawn`/`await`/`Task<T>` with `Send`/`Sync` checks `E0965`), atomics/mutexes/channels, `unsafe` pointers, Intel inline assembly, and `pkg-config`/MSYS2/`vcpkg`/`fppkg`/`.lpk`/Boss linking.
- **[BlaiseVue & Zephyr Integration](technical/BLAISEVUE_AND_PASCAL_INTEGRATION.md):** Zephyr backend architecture (`vendor/zephyr`), `--unit` / `--lpk` / `--pascal-helpers` / `--shared-runtime` emission, qualified `import pascal ... as Alias`, typed `extern pascal class`, and Lazarus `.lpk`/Boss resolution.
- **[Static Memory Safety](technical/MEMORY_SAFETY.md):** Formal guarantees against Use-After-Free, Double-Free, Data Races, Uninitialized Reads (`E0381`), and Null-Pointer exceptions, plus `Drop`, `errdefer`, and `unsafe` boundaries.
- **[Compiler Architecture](technical/COMPILER_ARCHITECTURE.md):** Internal subsystems of `delsafec` (Lexer, Parser, `@cfg`/`[derive]`, Type Checker, Borrow Checker, Rust-grade Diagnostics/Auto-Fix, AST Optimizer, Emitters, Cross-Compilation/`vcpkg` Toolchain Drivers, and Tooling).
- **[AI Diagnostic Mode (JSON)](technical/AI_DIAGNOSTIC_MODE_JSON.md):** Structured JSON schema (`v2.0`), auto-fix suggestions (`delsafec fix`), `--explain`, LSP code actions/outline, and full error/linter code reference.

---

### 7. [Roadmap & Planning](planning/)
Project evolution, milestones, and release readiness records:
- **[Development Roadmap](planning/DEVELOPMENT_ROADMAP.md):** Complete project phase history and future ecosystem milestones.
- **[`v0.7.0` Release Readiness & Verification Report](planning/V0_7_0_RELEASE_READINESS.md):** Published `v0.7.0` verification matrix, CI/Release runs, Kernel Safira & Zephyr dogfooding, SHA-256 checksums, and `v0.7.1` stabilization track.
- **[`v0.6.0` Release Readiness & Stability Evaluation](planning/V0_6_0_RELEASE_READINESS.md):** Pre-release verification matrix, bare-metal **Kernel Safira** validation, ecosystem audit, and release checklist.

---

### 8. [Testing & Verification](../tests/README.md)
Automated multi-backend test suite guidelines:
- **[Test Suite Guide](../tests/README.md):** Directory layout (`abi/`, `language/`, `compile_fail/`, `freestanding/`, `fuzz/`, `fixtures/`, `tooling/`), running `delsafec test` (`--target=all`, `--diff`, `--sanitize=...`), `delsafec fuzz --replay`, and supported `//` test directives.
