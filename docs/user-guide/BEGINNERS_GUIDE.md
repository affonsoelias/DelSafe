# DelSafe Beginner's Guide

Welcome to **DelSafe**! This guide helps you configure your development environment and compile your first program in just a few minutes.

---

## 1. Quick Install (Pre-Built `v0.6.0` Binaries) & Prerequisites

### Pre-Built Installers (Recommended)

- **Windows (PowerShell):**
  ```powershell
  irm https://raw.githubusercontent.com/affonsoelias/delsafe/main/scripts/install.ps1 | iex
  # Or via WinGet manifests (packaging/winget/): winget install AffonsoElias.DelSafe
  ```
- **Linux / macOS:**
  ```bash
  curl -fsSL https://raw.githubusercontent.com/affonsoelias/delsafe/main/scripts/install.sh | bash
  # Pass --add-to-path to update your shell profile automatically (or use packaging/homebrew/delsafe.rb)
  ```
- **VS Code / Antigravity IDE Extension (`v1.1.0`):** Install `editors/vscode/` (`delsafe-lang`) for TextMate syntax highlighting, formatting, snippets, and live `delsafec --lsp` diagnostics.

### Native Backend Prerequisites

The official DelSafe compiler (`delsafec`) generates native code through highly optimized backends:

### On Windows:
1. **Free Pascal (or Lazarus):**
   - Download and install Lazarus or Free Pascal from: [https://www.lazarus-ide.org/](https://www.lazarus-ide.org/)
   - Ensure the `fpc` command is in your `PATH` or at the default path `C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe`.
2. **MSYS2 (UCRT64) with GCC, Clang & `pkg-config` (Recommended):**
   - Download MSYS2 from: [https://www.msys2.org/](https://www.msys2.org/)
   - In the MSYS2 UCRT64 terminal, install GCC, Clang, LLD, `pkg-config`, and `libcurl` (required for `std/http` outbound HTTPS):
     ```bash
     pacman -S --needed mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-clang mingw-w64-ucrt-x86_64-lld mingw-w64-ucrt-x86_64-pkgconf mingw-w64-ucrt-x86_64-curl
     ```
   - Add `C:\msys64\ucrt64\bin` to your Windows `PATH` for native C99 (`--target=c`), WebAssembly (`--target=wasm`), and C FFI (`--sys-lib`, `delsafec pkg add-sys`).
3. **Zig (`zig cc`) — Recommended for Linux Cross-Compilation from Windows:**
   - MSYS2 UCRT64 ships Windows and bare-metal embedded toolchains, without a Linux `glibc`/`musl` sysroot. Installing **Zig** enables `delsafec` to produce production Linux `x86_64` and `aarch64` executables directly from Windows (DelSafe still compiles 100% C99, using `zig cc` as a zero-sysroot C compiler + linker):
     ```powershell
     winget install zig.zig
     # or: scoop install zig
     ```
   - Restart your terminal after installing so `zig.exe` appears on `PATH` (or set `ZIG_EXE`). See the [Cross-Compilation Guide](CROSS_COMPILATION.md).

### On Linux and macOS:
- Install Free Pascal, GCC/Clang, `pkg-config`, and `libcurl` development headers:
  - **Debian / Ubuntu:** `sudo apt install fp-compiler gcc clang lld pkg-config libcurl4-openssl-dev`
  - **Fedora:** `sudo dnf install fpc gcc clang lld pkgconf-pkg-config libcurl-devel`
  - **Arch Linux:** `sudo pacman -S fpc gcc clang lld pkgconf curl`
  - **macOS:** `brew install fpc llvm pkg-config curl` and Xcode Command Line Tools (`xcode-select --install`).
- Optional for cross-compilation (`Linux <-> macOS / aarch64`): install Zig (`brew install zig` on macOS, or via your distro/tarball on Linux).
- Optional for pinned native C dependencies: **`vcpkg`** (`delsafec pkg add-sys <lib> --vcpkg --manifest`, defaulting to `x64-mingw-dynamic` on Windows/MSYS2; see [Package Management](PACKAGE_MANAGEMENT.md)).

---

## 2. Checking Your Environment with `delsafec --doctor`

To make sure your environment is 100% ready, run in the project terminal:

```bash
./bin/delsafec --doctor
```

The compiler automatically scans your environment and prints a report:
```text
--------------------------------------------------------
   DelSafe Environment Diagnostics (delsafec --doctor)
--------------------------------------------------------
[OK] Free Pascal (FPC) Found:
     Path    : fpc.exe
     Version : 3.2.2

[OK] C Compiler (GCC / MSYS2) Found:
     Path    : C:\msys64\ucrt64\bin\gcc.exe
     Version : gcc.exe (Rev3, Built by MSYS2 project) 16.2.0
     Env     : MSYS2 UCRT64 Active (C:\msys64\ucrt64\bin)
[INFO] Cross-Compilation Toolchains (--os / --arch / --target-triple):
     zig cc  : zig.exe (0.14.x — ready for zero-sysroot Linux cross-builds)
     clang+lld: C:\msys64\ucrt64\bin\clang.exe + C:\msys64\ucrt64\bin\ld.lld.exe (requires --sysroot or --freestanding)
     docker  : not found
     vcpkg   : C:\vcpkg\vcpkg.exe (default triplet: x64-mingw-dynamic)
--------------------------------------------------------
Overall Status: Perfect! All 4 backends (Pascal, C, Wasm, and JS) are 100% operational.
--------------------------------------------------------
```

---

## 3. Your First Program ("Hello World")

Create a file named `my_first_app.dels`:

```delsafe
module MyFirstApp;

program Main;
begin
    PrintLn("Hello, DelSafe World!");
    PrintLn("Rust-grade safety with Pascal elegance.");
end MyFirstApp.
```

### Compiling to a Native Executable:

To compile using the **Object Pascal Backend** (Default):
```bash
./bin/delsafec my_first_app.dels
```
The compiler parses the syntax, checks types and memory ownership, generates intermediate code organized in `generated/pascal/my_first_app.pas`, and invokes Free Pascal to build `bin/my_first_app.exe`.

To run it:
```bash
./bin/my_first_app.exe
```

To validate instantly without generating binaries:
```bash
./bin/delsafec check my_first_app.dels
```

To compile and run immediately in one command (or watch for changes on save):
```bash
./bin/delsafec watch run my_first_app.dels --once
./bin/delsafec watch run my_first_app.dels
```

To compile using the **C99 Backend** (via GCC) — optionally adding `--debug` for DWARF `.dels` source maps:
```bash
./bin/delsafec my_first_app.dels --target=c
./bin/delsafec my_first_app.dels --target=c --debug
```

---

## 4. Creating and Managing a Full Project

For real-world projects with dependencies, tests, and multiple files, use `delsafec new` (creates `delsafe.json`, `src/<name>.dels`, `tests/<name>_test.dels`, `bin/`, `.gitignore`, and `README.md`):

```bash
# 1. Create a new structured project (use `--clean` for a minimal scaffold, or `.` for the current folder)
delsafec new my_project
delsafec new my_clean_app --clean
cd my_project

# 2. Check fast, watch on save, or compile and run immediately
delsafec check
delsafec watch run
delsafec run

# 3. Run unit tests across FPC and C99 (differential parity, cache, and coverage)
delsafec test --target=all
delsafec test --diff
delsafec test --coverage

# 4. Scaffold a structured library unit package or check/publish
delsafec new my_lib --lib --license=MIT
delsafec emit pascal src/my_project.dels --unit
delsafec pkg publish --dry-run

# 5. Inspect error explanations, apply auto-fixes, or check updates
delsafec --explain E0382
delsafec fix src/my_project.dels --dry-run
delsafec upgrade --check
delsafec channel

# 6. Clean binaries and intermediate build files
delsafec clean
```

---

## 5. Next Steps
Now that you have the compiler running, check out:
- [DelSafe Syntax Cheatsheet](SYNTAX_CHEATSHEET.md): Quick reference for modules, Units, `program Main;`, typed `end` closers, and `asm ... end asm;`.
- [Standard Library Reference](STANDARD_LIBRARY.md): Complete guide to `std/*.dels` modules and built-in intrinsics.
- [Complete CLI Guide](CLI_GUIDE.md): All `delsafec` commands, subcommands, and flags.
- [Cross-Compilation Guide (`Windows -> Linux x86_64 / aarch64`)](CROSS_COMPILATION.md): Build Linux and macOS targets directly from Windows (`zig cc`, Clang+`ld.lld`, Docker).
- [Debugging Guide (DWARF & C99 `#line`)](DEBUGGING.md): Setting breakpoints and inspecting stack traces directly on `.dels` files in GDB, LLDB, and VS Code.
- [BlaiseVue & Zephyr Integration](../technical/BLAISEVUE_AND_PASCAL_INTEGRATION.md): Using DelSafe in the BlaiseVue ecosystem with `--unit` and `--watch`.
- [Package Management](PACKAGE_MANAGEMENT.md): Managing Registry, Git, local, and native (`add-sys` / `add-fpc`) dependencies.
- [Ownership & Borrowing Concepts](OWNERSHIP_AND_BORROWING.md): How DelSafe guarantees memory safety without a Garbage Collector.
- [Official Examples](../../examples/): Practical examples ready for study and testing.
