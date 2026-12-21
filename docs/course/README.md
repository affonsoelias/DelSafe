# DelSafe Masterclass: The Complete Course 🚀

Welcome to the official, progressive **DelSafe Programming Language Course**!

DelSafe combines the structured elegance and readability of Object Pascal with modern systems programming guarantees: **compile-time memory safety via an affine Borrow Checker**, **Design-by-Contract (DbC)**, **algebraic types with pattern matching**, and **seamless zero-boilerplate C & Pascal interoperability** — all with zero garbage collection overhead.

---

## 🧭 New to Compilers or Systems Programming? Start Here!
If you are coming from Python, JavaScript, or starting from scratch:
1. Skim the **[Plain-English Glossary](../GLOSSARY.md)** whenever a technical word pops up.
2. Read **[Chapter 00: Programming & Memory Fundamentals](00_FUNDAMENTALS.md)** first — zero prerequisites, everyday analogies for stack vs. heap, ownership, types, and how `delsafec` works.
3. Follow Chapters **01–14** in order, running the examples and short exercises as you go.

---

## 🎯 Target Audience
- **Beginners & Application Developers:** Who want readable, structured code that runs natively fast and catches bugs before execution.
- **Systems & Kernel Engineers:** Seeking native performance, predictable sub-millisecond latency, zero garbage collector pauses, `packed` bitfields, and fearless memory safety without obscure syntax.
- **Pascal / Delphi Developers:** Transitioning to a modern, type-safe, open-source language with LSP, package manager, profiler, linter, and C99/WASM backends.
- **C / C++ / Rust Developers:** Looking for ultra-fast compilation speeds, familiar C ABI interoperability, and compile-time ownership/thread safety without `'a` lifetime annotations.

---

## 📚 Curriculum (15 Chapters)

| Chapter | Title | Focus & Core Concepts |
| :--- | :--- | :--- |
| **[00. Fundamentals (Start Here)](00_FUNDAMENTALS.md)** | Zero-Prerequisite Intro | What compilers do, Stack vs. Heap, why zero-GC safety matters, DelSafe vs. Python/C/Pascal/Rust, and reading `--explain`. |
| **[01. Getting Started](01_GETTING_STARTED.md)** | Toolchain & Workflow | `program Main;`, `end <Module>.`, Units (`interface`/`implementation`), `delsafec new [--lib]`, `delsafec config`, cross-compilation (`--os`/`--arch`/`--static`), `fix`, `--explain`, `--debug`, `--diff`, `--sanitize`. |
| **[02. Variables, Types & Mutability](02_VARIABLES_TYPES_MUTABILITY.md)** | Type Foundations | `let` vs `var`, Definite Initialization (`E0381`), nominal `distinct type`, `--overflow-checks` & `WrappingAdd`/`WrappingSub`/`WrappingMul`, tuples `(T1, T2)`, `map[K]V`, arrays, sets, subranges. |
| **[03. Control Flow & Pattern Matching](03_CONTROL_FLOW_AND_MATCH.md)** | Deterministic Execution | `if...then...else if...end if;`, loops, algebraic enums, `match` statements/expressions & guards. |
| **[04. Functions & Contracts](04_FUNCTIONS_AND_CONTRACTS.md)** | Design by Contract (DbC) | `procedure`/`function ... return T is`, `require`/`ensure`, compile-time interval proofs (`E0133`), `@must_use`, function types, and `fn` lambdas/closures. |
| **[05. The Borrow Checker](05_THE_BORROW_CHECKER.md)** | Memory Safety | Ownership (`take`, `borrow`, `mut borrow`), disjoint field borrows, `Span<T>` & `ReadOnlySpan<T>`, provenance (`E0310`), `Box<T>`, and deterministic RAII (`impl Drop`). |
| **[06. Records, Copy-Update & UFCS](06_RECORDS_AND_UFCS.md)** | Clean Data & Pipelines | Records, named constructors, `record with (...)` immutable copy-update, `Default(T)`, UFCS (`val.method()`, `Filter`/`Map`/`Find`/`Any`/`All`/`Fold`), and `[derive(...)]`. |
| **[07. Traits, Generics & Derives](07_TRAITS_GENERICS_AND_DERIVES.md)** | Modern Abstractions | Traits, inherent `impl Type`, generic records/bounds (monomorphization), compiler derivations (`Debug`, `JSON`/`FromJSON`, `Clone`, `Equals`). |
| **[08. Error Handling & Cleanup](08_ERROR_HANDLING_RESULT_OPTION.md)** | Safe Error Paths | Monadic handling, `Option<T>`, `Result<T, E>`, `@must_use` (`E0966`), `?` / `try` propagation, `defer`, and `errdefer` (`E0968`). |
| **[09. Async/Await & Concurrency](09_ASYNC_AWAIT_AND_CONCURRENCY.md)** | Concurrent Systems | `async`, `spawn`, `await`, `yield`, OS threads (`Task<T>`), `Send`/`Sync` thread isolation (`E0965`), `Sync` (`AtomicInt32`, `Mutex`), and `Channel<T>`. |
| **[10. Conditional Compilation & Optimizations](10_CONDITIONAL_COMPILATION_AND_OPTIMIZATIONS.md)** | Target & Low-Level Tuning | `@cfg` (OS/arch/freestanding/host cross-targets), `@inline`, `@cold`, Intel inline assembly (`asm ... end asm;`), and `comptime` / `--release`. |
| **[11. FFI & C-ABI Interoperability](11_FFI_AND_INTEROPERABILITY.md)** | Universal Bridges | Three-Tier ABI stability (`E0960`), `import c`, qualified `import pascal`, `extern pascal class`, typed `extern c`, C scalars, `@repr(C)`, variadics `...`, `@link_name`, `.a`/`.lib`, `emit-header` (`--lpk`/`--pascal-helpers`), `bindgen`, and MSYS2/`vcpkg`/`fppkg`/`.lpk`/Boss. |
| **[12. Modules, Projects & Packages](12_MODULES_PACKAGES_AND_DEPENDENCIES.md)** | Code Organization | Units, `public`/`private`, 22 `std/` modules (`Path`, `Env`, `Url`, `Random`, ...), `delsafec new [--lib]`, `delsafe.json`, workspaces, `delsafec config`, `delsafec pkg`, and `sha256` `delsafe.lock`. |
| **[13. Capstone Project: Hosted Service](13_CAPSTONE_PROJECT.md)** | End-to-End Application | Building an in-memory secure cache service with JSON serialization, contracts, `ReadOnlySpan<T>`, `errdefer`, and zero memory leaks. |
| **[14. Systems & Bare-Metal Kernels](14_SYSTEMS_BAREMETAL.md)** | `--freestanding` & Hardware | Zero-libc units, `Span<T>`/`ReadOnlySpan<T>`, `packed record` typed bitfields (`E0967`), `union`, MMIO (`VolatileRead/Write`), atomics/fences, and **Kernel Safira** patterns. |

---

## 🛠 Prerequisites & Quick Setup
You can build the native compiler and run tests immediately using the provided root scripts:

```powershell
# Windows (PowerShell)
.\build.ps1

# Windows (Command Prompt)
build.bat

# Linux / macOS
chmod +x build.sh && ./build.sh
```

Proceed to **[Chapter 00: Fundamentals](00_FUNDAMENTALS.md)** (or **[Chapter 01: Getting Started](01_GETTING_STARTED.md)** if you already know systems basics)!
