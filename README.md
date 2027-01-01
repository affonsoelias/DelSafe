<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/delsafe-logo-dark.png" />
    <source media="(prefers-color-scheme: light)" srcset="assets/delsafe-logo-light.png" />
    <img src="assets/delsafe-logo-light.png" alt="DelSafe (.dels)" width="420" />
  </picture>
</p>

<h1 align="center">DelSafe Programming Language</h1>

> **A modern systems programming language combining the structured readability of Pascal, static memory safety with an ownership and borrow checker, and native dual compilation to Free Pascal and C99.**

---

## Key Highlights

- **High-Assurance Safety & Shared AST Lowering**: Branch-sensitive ownership/borrow flow (`take`, `borrow`, `mut borrow`) with loop soundness (`E0382`), provenance checks for `Span<T>`/`ReadOnlySpan<T>` and record refs (`E0310`), definite initialization (`E0381`), `Send`/`Sync` thread isolation across `spawn` (`E0965`), configurable overflow checks (`--overflow-checks=on|off`, `WrappingAdd`/`WrappingSub`/`WrappingMul`), `@must_use` return enforcement (`E0966`), nominal `distinct type`, `errdefer`, compile-time contract/subrange proofs (`E0133`), and a unified post-borrow-check AST lowering pass (`uDelSafeLowering.pas`) ahead of both native emitters — without a garbage collector.
- **Zero-Copy Views, Copy-Update & Functional Helpers**: Immutable `ReadOnlySpan<T>` slices (`String.AsBytes()`, `AsReadOnlySpan`), concise `record with (field: value)` copy-updates, and zero-overhead UFCS collection helpers (`Filter`, `Map`, `Find`, `Any`, `All`, `Fold`) in `std/collections.dels`.
- **Dual Native Toolchain & Cross-Compilation (`Windows -> Linux x86_64 / aarch64`)**: Directly targets Free Pascal (`--target=pascal`) and GCC/Clang C99 (`--target=c`), with WebAssembly (`--target=wasm`), JavaScript (`--target=js`), persistent toolchain overrides via `delsafec config`, and first-class cross-compilation (`--os`, `--arch`, `--target-triple`, `--libc=musl|gnu`, `--static`) via `zig cc` (zero-sysroot), LLVM `clang + ld.lld`, or Docker/Podman.
- **Production Systems & Web Standard Library (23 Modules)**: Ships portable paths (`std/path.dels`), environment helpers (`std/env.dels`), RFC 3986 URL/query parsing (`std/url.dels`), generic collection algorithms (`std/collections.dels` `Sort<T>`/`BinarySearch<T>`/`Reverse<T>`), deterministic `Xoshiro256**` PRNG (`std/random.dels`), binary buffers (`std/bytes.dels`), cryptography & OS CSPRNG (`std/crypto.dels` SHA-256/512, HMAC, PBKDF2, HS256 JWT), `std/datetime.dels`, strict RFC 3629 `std/utf8.dels`, `std/process.dels`, `std/cli.dels`, `std/log.dels`, `std/testing.dels`, portable shutdown hooks (`std/signal.dels`), `Result`/`Option`-based `std/fs`/`io`/`net` (with readiness polling `SocketPollReady`/`SocketPollFds`)/`json`/`math`, and an audited `libcurl` HTTPS client in `std/http.dels`.
- **MSYS2 + `vcpkg` + Free Pascal Interop**: Native `pkg-config` / MSYS2 `pacman` and reproducible `vcpkg` (`--vcpkg`, `--manifest`, `--vcpkg-triplet`) integration with automatic DLL bundling, alongside `.lpk`/Boss package discovery, qualified `import pascal ... as Alias`, typed `extern pascal class`, installable `--lpk` package generation, and `--pascal-helpers` UFCS wrappers.
- **Rust-Grade Diagnostics & Auto-Fix**: Multi-span snippets, `--explain <E0xxx>`, `delsafec fix <file|dir> [--dry-run]` (including `E0381`, `borrow`/`mut borrow`, all 23 `std/` auto-imports, and Phase 89 migrations), JSON diagnostics (`schema_version: "2.0"`), and LSP quick-fixes + Document Outline.
- **Freestanding / Bare-Metal Ready**: `--freestanding` (or `"profile": "freestanding"` in `delsafe.json`) builds OS kernels and drivers without host libc/RTL to both Free Pascal units (`.pas`) and modular C99 units (`.h`/`.c` with `-masm=intel` inline assembly and `DelSafePanic` contracts), complete with declarative typed bitfields in `packed record` (exact FPC `bitpacked` / C99 `DELSAFE_BITPACKED` parity), `VolatileRead`/`VolatileWrite`, `@align`/`@section`, `@noreturn`/`@naked`, C-ABI function pointers (`E0960` guarded), `Span<T>`/`ReadOnlySpan<T>`, `AlignOf`/`OffsetOf`, `union`/`packed union`, bit-layout helpers, `errdefer`, and freestanding atomics/fences — proven in [Kernel Safira](https://github.com/affonsoelias/KernelSafira), a bootable x86_64 OS kernel compiled with both the Free Pascal and Clang C99 backends.
- **Modern Metaprogramming**: Automatic code synthesis for `record` and `enum` types via `[derive(Debug, JSON, Clone, Equals)]`.
- **Structured Concurrency**: Native lightweight coroutines with `async function`, `await`, and `Task<T>`.
- **Native OS Sockets & HTTP**: Kernel-level socket abstractions with zero-copy request handling (`std/net.dels`).
- **BlaiseVue Ready**: Seamless unit generation (`--unit`) and home to **Zephyr**, BlaiseVue's native high-performance backend.
- **Verification & Native Debugging**: Built-in dual-backend differential testing (`delsafec test --diff`), C99 sanitizers (`--sanitize=address|undefined|all`), `libFuzzer` / `--replay` fuzz harnesses (`delsafec fuzz`), and source-level `.dels` DWARF debugging (`--debug` / `-g` emitting C99 `#line` maps and `-gw -gl` for GDB/LLDB/VS Code).
- **Built-in Developer Tooling & Multi-Package Workspaces**: Instant `delsafec check`, live `delsafec watch`, incremental build & test caching (`--no-cache`), C99 `gcov`/`llvm-cov` test coverage (`--coverage`), pure-Pascal Windows PE32/PE32+ transitive DLL diagnostics (`--doctor --check-dlls`), embedded Language Server (`delsafec lsp` with references, inlay hints, signature help, semantic tokens, and workspace symbols), multi-crate `"workspace"` manifests sharing a unified `delsafe.lock` (`-p <member>`, `--workspace`), automated C/Pascal binding generator (`delsafec bindgen --safe-wrapper`), static linter (`delsafec lint`, `L001`–`L008`), formatter (`delsafec fmt`), heap leak profiler (`delsafec profile`), benchmark runner (`delsafec bench`), documentation generator (`delsafec doc`), and package management via **[delsafe-ecosystem](https://github.com/affonsoelias/delsafe-ecosystem)**.

---

## Quickstart in 60 Seconds

### Quick Install

**Windows (PowerShell):**
```powershell
irm https://raw.githubusercontent.com/affonsoelias/delsafe/main/scripts/install.ps1 | iex
# Or via WinGet (using packaging/winget manifests): winget install AffonsoElias.DelSafe
```

**Linux / macOS:**
```bash
curl -fsSL https://raw.githubusercontent.com/affonsoelias/delsafe/main/scripts/install.sh | bash
# Add --add-to-path to update your shell profile automatically
```

**VS Code Extension (`editors/vscode`):** Install `DelSafe Programming Language` (`delsafe-lang` v1.1.0) via `.vsix` from GitHub Releases or VS Code Marketplace for TextMate syntax highlighting, snippets, formatter, and native `delsafec --lsp` integration.

### Prerequisites

- **[Free Pascal Compiler (FPC 3.2+)](https://www.freepascal.org/)** *(Required)* — Builds `delsafec` from source and powers the default Object Pascal backend (`--target=pascal`).
- **[MSYS2](https://www.msys2.org/) (UCRT64) with GCC, Clang & `pkg-config`** *(Recommended on Windows)* — Required on Windows for the native C99 backend (`--target=c`, `--cc=gcc` or `--cc=clang`), WebAssembly compilation (`--target=wasm` via Clang), native C FFI resolution (`--sys-lib`, `delsafec pkg add-sys`, including `mingw-w64-ucrt-x86_64-curl` for `std/http` HTTPS), and automatic MSYS2 DLL bundling (`--bundle-dlls`):
  ```bash
  # Inside the MSYS2 UCRT64 terminal:
  pacman -S --needed mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-clang mingw-w64-ucrt-x86_64-lld mingw-w64-ucrt-x86_64-pkgconf mingw-w64-ucrt-x86_64-curl
  ```
  Add `C:\msys64\ucrt64\bin` to your Windows `PATH` so `gcc`, `clang`, and `pkg-config` are discovered automatically.
- **[Zig (`zig cc`)](https://ziglang.org/)** *(Recommended for Cross-Compilation)* — DelSafe continues to compile 100% C99, and `zig cc` bundles Clang, LLD, and Linux `musl`/`glibc` sysroots into a single binary. Install Zig to enable effortless zero-sysroot `Windows -> Linux x86_64 / aarch64` cross-compilation (`--os=linux --arch=aarch64 --static`) without needing Docker or manual Linux sysroot directories (note: MSYS2 UCRT64 alone only provides Windows and bare-metal embedded toolchains):
  ```bash
  # Windows (recommended)
  winget install zig.zig
  # or: scoop install zig

  # macOS
  brew install zig

  # Linux: install via your distribution package manager or ziglang.org/download (or set ZIG_EXE)
  ```
- **[`vcpkg`](https://vcpkg.io/)** *(Optional — Native C Dependencies)* — Complements MSYS2 `pacman` and system `pkg-config` for pinned per-project C libraries (`vcpkg.json` via `delsafec pkg add-sys <lib> --vcpkg --manifest`, defaulting to `x64-mingw-dynamic` on Windows/MSYS2).
- **Docker / Podman** *(Optional)* — Containerized Linux cross-builds (`--cross-tool=docker`) for projects linking host Linux C libraries (`libcurl`, `sqlite3`, `openssl`).
- **GCC / Clang & `pkg-config` on Linux / macOS** *(Recommended)* — Install via your system package manager (e.g., `sudo apt install fp-compiler gcc clang lld pkg-config libcurl4-openssl-dev` on Debian/Ubuntu, or `brew install fpc llvm pkg-config curl` on macOS).
- **Pas2JS** *(Optional)* — Needed only for JavaScript output (`--target=js`; pre-bundled when using [BlaiseVue](https://github.com/affonsoelias/BlaiseVue)).
- **[Z3](https://github.com/Z3Prover/z3) or [cvc5](https://cvc5.github.io/)** *(Optional — Formal Contract Verification)* — Not required to build or run DelSafe programs; needed only for `delsafec verify <file>` / `--verify` to mathematically prove `contract require`/`ensure`, subranges, division-by-zero, and overflow obligations (`--emit-smt` also works without a solver installed):
  ```bash
  # Windows
  winget install Microsoft.Z3
  # or inside MSYS2 UCRT64:
  pacman -S --needed mingw-w64-ucrt-x86_64-z3

  # macOS
  brew install z3
  # or cvc5: brew install cvc5/cvc5/cvc5

  # Linux (Debian/Ubuntu)
  sudo apt install z3
  # or cvc5: sudo apt install cvc5
  ```
  Prebuilt `cvc5` binaries are also available at `https://github.com/cvc5/cvc5/releases`. If the binary is not on `PATH`, set `DELSAFE_Z3` / `Z3_EXE` or `DELSAFE_CVC5` / `CVC5_EXE`.

After building, run `./bin/delsafec --doctor` to verify your detected host, cross-compilation, and optional formal verification toolchains (`FPC`, `GCC`, `Clang`, `MSYS2`, `pkg-config`, `vcpkg`, `Pas2JS`, `zig cc`, `clang+lld`, `docker`, and optional `Z3` / `cvc5`).

### Building the Compiler

```bash
# Windows (PowerShell or CMD)
.\build.bat
# or
.\build.ps1

# Linux / macOS
chmod +x build.sh && ./build.sh
```

### Writing Your First Program

Save as `hello.dels`:

```delsafe
module hello;

[derive(Debug, JSON, Clone, Equals)]
type
    User = record
        id: Int32;
        name: String;
        active: Bool;
    end record;

procedure UpdateUser(mut borrow u: User; new_name: String) is
begin
    u.name := new_name;
end UpdateUser;

program Main;
var
    currentUser: User;
    userCopy: User;
begin
    currentUser := User(1, "Alice", true);
    PrintLn("Debug: %s", currentUser.ToString());
    PrintLn("JSON:  %s", currentUser.ToJSON());

    UpdateUser(mut borrow currentUser, "Bob");
    userCopy := currentUser.Clone();

    if currentUser.Equals(borrow userCopy) then
        PrintLn("User successfully updated and cloned!");
    end if;
end hello.
```

### Compiling and Running

```bash
# Fast syntax, type, and borrow check without native codegen/linking
./bin/delsafec check hello.dels

# Compile and run a standalone file with the Free Pascal backend (default)
./bin/delsafec hello.dels -o bin/hello && ./bin/hello
# Or compile & run with live reload (pass --once for a single execution)
./bin/delsafec watch run hello.dels --once

# Compile and run a standalone file with the GCC C99 backend (high optimization)
./bin/delsafec hello.dels --target=c -o bin/hello_c && ./bin/hello_c

# Inside a project directory (with delsafe.json):
./bin/delsafec run

# Cross-compile a standalone static Linux x86_64 binary from Windows (using zig cc)
./bin/delsafec hello.dels --os=linux --arch=x86_64 --static

# Cross-compile for Linux ARM64 (Oracle Cloud Ampere / Raspberry Pi / AWS Graviton)
./bin/delsafec hello.dels --target-triple=aarch64-linux-gnu
```

---

## Real-World Showcase

### Kernel Safira — Bare-Metal x86_64 OS Kernel

**[Kernel Safira](https://github.com/affonsoelias/KernelSafira)** is a bootable x86_64 operating system kernel written in DelSafe with `--freestanding`, demonstrating how the same high-clarity, safety-checked codebase compiles and boots in QEMU with zero host libc on both the **Free Pascal** and **Clang C99** backends:

- Multiboot loader, IDT/IRQ/PIT interrupts, and serial/keyboard drivers.
- Physical & 4 KB virtual memory managers built with `packed` bitfields and `union` page tables.
- Preemptive multitasking, VFS + InitRD TarFS, and an interactive shell using zero-copy `Span<T>`.

### Zephyr — Native Backend Engine for BlaiseVue

DelSafe powers **Zephyr** (`vendor/zephyr`), the native backend engine for the [BlaiseVue](https://github.com/affonsoelias/BlaiseVue) framework:

1. **Source Code**: Written in clean, expressive DelSafe code with zero-copy borrow checking.
2. **Production Target**: Transpiles to C99 and compiles with GCC (`-O3 -flto -s`) for minimal RAM footprint and high request throughput.
3. **Development Target**: Transpiles to Object Pascal for smooth debugging with FPC and Lazarus.

---

## CLI Reference

| Command | Description |
| :--- | :--- |
| `delsafec build` | Build the current project based on `delsafe.json` (`--debug` / `-g` for DWARF + `.dels` `#line`, `--os` / `--arch` / `--target-triple` / `--static` for cross-compilation) |
| `delsafec run [-p <member>]` | Compile and execute the current project binary (warns and skips execution on foreign cross-compiled binaries) |
| `delsafec check [file\|dir]` | Instant lexer, parser, type, borrow, and optional `--verify` check without native codegen or linking |
| `delsafec watch <mode> [target]` | Watch `.dels` and `delsafe.json` files and re-run `check`, `run`, `test`, or `build` on save (`--interval=ms`, `--once`) |
| `delsafec test [filter]` | Run language, compile-fail, freestanding, differential (`--diff`), cached (`--no-cache`), coverage (`--coverage`, `--coverage-lcov`, `--coverage-json`), and C99 sanitizer (`--sanitize=address\|undefined\|all`) tests |
| `delsafec fuzz <file>` | Build and run C99 fuzz harness via Clang `libFuzzer` or deterministic `--replay` under sanitizers |
| `delsafec bench [filter]` | Run benchmark harness with multi-backend comparison |
| `delsafec profile <file>` | Execution profiler and runtime memory leak audit (`--runs=N`, `--json`) |
| `delsafec verify <file>` | Formally prove `contract require`/`ensure` and bounds via external Z3 / cvc5 SMT solver (`--solver=`, `--emit-smt`) |
| `delsafec lint [path]` | Static linter (`L001`–`L008`, `--ptr-style=both\|intrinsic\|cast`, `--fix`, `--json`) |
| `delsafec fix [file\|dir]` | Automatically apply `MachineApplicable` fixes (`E0381`, `borrow`/`mut borrow`, `std/` auto-imports, Phase 89 migrations; `--dry-run` to preview) |
| `delsafec doc [path]` | Generate HTML and Markdown documentation |
| `delsafec emit pascal --unit` | Emit clean Free Pascal unit (add `--lpk` for Lazarus package, `--pascal-helpers` for UFCS helpers, `--freestanding` for bare-metal) |
| `delsafec emit c --unit --freestanding` | Emit zero-libc bare-metal C99 `.h`/`.c` unit pair (Clang/GCC `-masm=intel`) |
| `delsafec emit-header <file>` | Generate C header (`.h`) for C/C++ FFI |
| `delsafec bindgen <file>` | Auto-generate DelSafe FFI bindings (`.dels`) from a C `.h` header (`clang` AST, `#define` expressions, enums, `extern c` callbacks, `--safe-wrapper`) or Pascal `.pas` unit (`--pascal`) |
| `delsafec lsp` | Launch Language Server Protocol engine (diagnostics, code actions, references, inlay hints, signature help, semantic tokens, workspace/document symbols, go-to-definition) |
| `delsafec --explain <E0xxx\|list>` | Print detailed compiler error explanations and fix guidance |
| `delsafec channel [stable\|nightly]` | View or switch the active release channel (`~/.delsafe/config.json`) |
| `delsafec config <set\|get\|unset\|list\|path>` | Configure global (`~/.delsafe/config.json`) or project (`delsafe.json`) toolchain paths (`--project`, `--force`) |
| `delsafec upgrade` | Upgrade toolchain (`--check`, `--nightly`, `--from-source`, `--rollback`) |
| `delsafec new <dir> [--lib] [--clean]` | Scaffold a new application or library unit package (`--clean` for minimal layout, `--lib`, `--author`, `--license`, `--repo`) |
| `delsafec pkg add <pkg>` | Install dependency from remote `delsafe-ecosystem` registry (`--registry=`), Git, or local path and lock `sha256` digest |
| `delsafec pkg publish` | Validate (`delsafe.json`, Git tag, `--check-only`, `test --target=all`) and publish via `delsafe-ecosystem` PR or `--local` registry |
| `delsafec pkg add-sys <lib>` | Resolve/install native C library (`pkg-config`, MSYS2 `pacman`, or `--vcpkg --manifest --vcpkg-triplet=<t>`) |
| `delsafec doctor` / `--doctor` | Diagnose host, cross, optional SMT (`Z3`/`cvc5`), and Windows PE32/PE32+ transitive DLL health (`--check-dlls[=<file>]`) |

---

## Branching, Channels & Release Model

DelSafe uses a streamlined single-branch workflow during pre-1.0 development:

- **Primary Branch (`main`)**: Single integration branch carrying active development (short-lived feature branches are optional for large changes).
- **`stable` Channel (`delsafec channel stable` / `delsafec upgrade`)**: Pulls the latest official GitHub Release built automatically from SemVer tags (`v*.*.*`).
- **`nightly` Channel (`delsafec channel nightly` / `delsafec upgrade --nightly`)**: Pulls the weekly pre-release built every Sunday from `main` via [`.github/workflows/release.yml`](.github/workflows/release.yml).
- **Source Sync (`delsafec upgrade --from-source`)**: Syncs directly against `origin/main` and rebuilds the toolchain locally.

---

## Documentation

- [Plain-English Glossary](docs/GLOSSARY.md) *(Start here if new to compilers or systems programming)*
- [Changelog](CHANGELOG.md)
- [Documentation Index](docs/README.md)
- [Language Reference (`01`–`15`: Syntax, Operators, Loops, Types, Memory, Errors, Concurrency)](docs/reference/README.md)
- [The DelSafe Masterclass Course (`00`–`14`)](docs/course/README.md)
- [Compiler Internals Book (`00`–`06`)](docs/compiler-guide/README.md) *(How `delsafec` works internally, in plain English)*
- [Beginner's Guide](docs/user-guide/BEGINNERS_GUIDE.md)
- [Syntax Cheatsheet](docs/user-guide/SYNTAX_CHEATSHEET.md)
- [Migration Guide (Pre-89 -> Canonical Syntax)](docs/user-guide/MIGRATION_GUIDE.md)
- [CLI Reference Manual](docs/user-guide/CLI_GUIDE.md)
- [Package Manager Guide](docs/user-guide/PACKAGE_MANAGEMENT.md)
- [Cross-Compilation Guide (`Windows -> Linux x86_64 / aarch64`)](docs/user-guide/CROSS_COMPILATION.md)
- [WebAssembly Guide (`--target=wasm`)](docs/user-guide/WEBASSEMBLY.md)
- [Debugging Guide (DWARF & C99 `#line`)](docs/user-guide/DEBUGGING.md)
- [Standard Library & Intrinsics](docs/user-guide/STANDARD_LIBRARY.md)
- [ABI & Stability Policy](docs/technical/ABI_AND_STABILITY.md)
- [Concurrency, Inline Assembly & Freestanding](docs/technical/CONCURRENCY_AND_LOW_LEVEL.md)
- [Language Specification](docs/technical/LANGUAGE_SPECIFICATION.md)
- [Compiler Architecture](docs/technical/COMPILER_ARCHITECTURE.md)
- [AI Diagnostic Mode (JSON)](docs/technical/AI_DIAGNOSTIC_MODE_JSON.md)
- [BlaiseVue & Zephyr Integration](docs/technical/BLAISEVUE_AND_PASCAL_INTEGRATION.md)
- [Test Suite Guide](tests/README.md)
- [Roadmap & Development Plan](docs/planning/DEVELOPMENT_ROADMAP.md)
- [`v0.7.0` Release Readiness & Verification Report](docs/planning/V0_7_0_RELEASE_READINESS.md)
- [`v0.6.0` Release Readiness Report](docs/planning/V0_6_0_RELEASE_READINESS.md)

---

## Ecosystem & Related Repositories

- **[Kernel Safira (`affonsoelias/KernelSafira`)](https://github.com/affonsoelias/KernelSafira)** — Bootable freestanding x86_64 operating system kernel written in DelSafe and validated across both the Free Pascal and C99 backends.
- **[DelSafe Ecosystem (`affonsoelias/delsafe-ecosystem`)](https://github.com/affonsoelias/delsafe-ecosystem)** — Official package registry (`registry/index.json`) and reference packages (`delsafe-sqlite`, `delsafe-jwt`, `delsafe-dotenv`) for DelSafe.
- **[BlaiseVue (`affonsoelias/BlaiseVue`)](https://github.com/affonsoelias/BlaiseVue)** — Universal Object Pascal reactive framework powered by optional DelSafe interop and the native **Zephyr** backend.

---

## License

This project is licensed under the MIT License.
