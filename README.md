# DelSafe Programming Language

> **A modern systems programming language combining the structured readability of Pascal, static memory safety with an ownership and borrow checker, and native dual compilation to Free Pascal and C99.**

---

## Key Highlights

- **Compile-Time Memory Safety**: Ownership semantics (`take`, `borrow`, `mut borrow`) without a garbage collector or runtime overhead.
- **Dual Native Toolchain**: Directly targets Free Pascal (`--target=pascal`) and GCC/Clang C99 (`--target=c`), with WebAssembly (`--target=wasm`) and JavaScript (`--target=js`) support.
- **Freestanding / Bare-Metal Ready**: `--freestanding` (or `"profile": "freestanding"` in `delsafe.json`) builds OS kernels and drivers without host libc/RTL to both Free Pascal units (`.pas`) and modular C99 units (`.h`/`.c` with `-masm=intel` inline assembly and `DelSafePanic` contracts), complete with `VolatileRead`/`VolatileWrite`, `@align`/`@section`, `@noreturn`/`@naked`, C-ABI function pointers, `Span<T>`, `AlignOf`/`OffsetOf`, `union`/`packed union`, bit-layout helpers, and freestanding atomics/fences.
- **Modern Metaprogramming**: Automatic code synthesis for `record` and `enum` types via `[derive(Debug, JSON, Clone, Equals)]`.
- **Structured Concurrency**: Native lightweight coroutines with `async function`, `await`, and `Task<T>`.
- **Native OS Sockets & HTTP**: Kernel-level socket abstractions with zero-copy request handling (`std/net.dels`).
- **BlaiseVue Ready**: Seamless unit generation (`--unit`) and home to **Zephyr**, BlaiseVue's native high-performance backend.
- **Verification & Native Debugging**: Built-in dual-backend differential testing (`delsafec test --diff`), C99 sanitizers (`--sanitize=address|undefined|all`), `libFuzzer` / `--replay` fuzz harnesses (`delsafec fuzz`), and source-level `.dels` DWARF debugging (`--debug` / `-g` emitting C99 `#line` maps and `-gw -gl` for GDB/LLDB/VS Code).
- **Built-in Developer Tooling**: Embedded Language Server (`delsafec lsp`), automated C/Pascal binding generator (`delsafec bindgen`), static linter (`delsafec lint`), formatter (`delsafec fmt`), heap leak profiler (`delsafec profile`), benchmark runner (`delsafec bench`), documentation generator (`delsafec doc`), and package management via **[delsafe-ecosystem](https://github.com/affonsoelias/delsafe-ecosystem)**.

---

## Quickstart in 60 Seconds

### Prerequisites

- **[Free Pascal Compiler (FPC 3.2+)](https://www.freepascal.org/)** *(Required)* — Builds `delsafec` from source and powers the default Object Pascal backend (`--target=pascal`).
- **[MSYS2](https://www.msys2.org/) (UCRT64) with GCC, Clang & `pkg-config`** *(Recommended on Windows)* — Required on Windows for the native C99 backend (`--target=c`, `--cc=gcc` or `--cc=clang`), WebAssembly compilation (`--target=wasm` via Clang), native C FFI resolution (`--sys-lib`, `delsafec pkg add-sys`), and automatic MSYS2 DLL bundling (`--bundle-dlls`):
  ```bash
  # Inside the MSYS2 UCRT64 terminal:
  pacman -S --needed mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-clang mingw-w64-ucrt-x86_64-lld mingw-w64-ucrt-x86_64-pkgconf
  ```
  Add `C:\msys64\ucrt64\bin` to your Windows `PATH` so `gcc`, `clang`, and `pkg-config` are discovered automatically.
- **GCC / Clang & `pkg-config` on Linux / macOS** *(Recommended)* — Install via your system package manager (e.g., `sudo apt install fp-compiler gcc clang lld pkg-config` on Debian/Ubuntu, or `brew install fpc llvm pkg-config` on macOS).
- **Pas2JS** *(Optional)* — Needed only for JavaScript output (`--target=js`; pre-bundled when using [BlaiseVue](https://github.com/affonsoelias/BlaiseVue)).

After building, run `./bin/delsafec --doctor` to verify your detected toolchains (`FPC`, `GCC`, `Clang`, `MSYS2`, `pkg-config`, and `Pas2JS`).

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
module main;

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
    user: User;
    clone: User;
begin
    user := User(1, "Alice", true);
    PrintLn("Debug: %s", user.ToString());
    PrintLn("JSON:  %s", user.ToJSON());

    UpdateUser(mut borrow user, "Bob");
    clone := user.Clone();

    if user.Equals(borrow clone) then
        PrintLn("User successfully updated and cloned!");
    end if;
end main.
```

### Compiling and Running

```bash
# Compile and run with the Free Pascal backend (default)
./bin/delsafec run hello.dels

# Compile and run with the GCC C99 backend (high optimization)
./bin/delsafec run hello.dels --target=c
```

---

## Architecture: Zephyr Backend for BlaiseVue

DelSafe powers **Zephyr** (`vendor/zephyr`), the native backend engine for the BlaiseVue framework:

1. **Source Code**: Written in clean, expressive DelSafe code with zero-copy borrow checking.
2. **Production Target**: Transpiles to C99 and compiles with GCC (`-O3 -flto -s`) for minimal RAM footprint and high request throughput.
3. **Development Target**: Transpiles to Object Pascal for smooth debugging with FPC and Lazarus.

---

## CLI Reference

| Command | Description |
| :--- | :--- |
| `delsafec build` | Build the current project based on `delsafe.json` (`--debug` / `-g` for DWARF + `.dels` `#line` maps) |
| `delsafec run [file.dels]` | Compile and execute immediately |
| `delsafec test [filter]` | Run language, compile-fail, freestanding, differential (`--diff`), and C99 sanitizer (`--sanitize=address\|undefined\|all`) tests |
| `delsafec fuzz <file>` | Build and run C99 fuzz harness via Clang `libFuzzer` or deterministic `--replay` under sanitizers |
| `delsafec bench [filter]` | Run benchmark harness with multi-backend comparison |
| `delsafec profile <file>` | Execution profiler and runtime memory leak audit (`--runs=N`, `--json`) |
| `delsafec lint [path]` | Static linter (`L001`–`L007`, `--ptr-style=both\|intrinsic\|cast`, `--fix`, `--json`) |
| `delsafec doc [path]` | Generate HTML and Markdown documentation |
| `delsafec emit pascal --unit` | Emit clean Free Pascal unit for external consumption (add `--freestanding` for bare-metal) |
| `delsafec emit c --unit --freestanding` | Emit zero-libc bare-metal C99 `.h`/`.c` unit pair (Clang/GCC `-masm=intel`) |
| `delsafec emit-header <file>` | Generate C header (`.h`) for C/C++ FFI |
| `delsafec bindgen <file>` | Auto-generate DelSafe FFI bindings (`.dels`) from a C `.h` header (`clang` AST) or Pascal `.pas` unit (`--pascal`) |
| `delsafec lsp` | Launch Language Server Protocol engine |
| `delsafec channel [stable\|nightly]` | View or switch the active release channel (`~/.delsafe/config.json`) |
| `delsafec upgrade` | Upgrade toolchain (`--check`, `--nightly`, `--from-source`, `--rollback`) |
| `delsafec --doctor` | Diagnose compiler toolchains (FPC, GCC, Clang, Pas2JS) |

---

## Branching, Channels & Release Model

DelSafe uses a streamlined single-branch workflow during pre-1.0 development:

- **Primary Branch (`main`)**: Single integration branch carrying active development (short-lived feature branches are optional for large changes).
- **`stable` Channel (`delsafec channel stable` / `delsafec upgrade`)**: Pulls the latest official GitHub Release built automatically from SemVer tags (`v*.*.*`).
- **`nightly` Channel (`delsafec channel nightly` / `delsafec upgrade --nightly`)**: Pulls the weekly pre-release built every Sunday from `main` via [`.github/workflows/release.yml`](.github/workflows/release.yml).
- **Source Sync (`delsafec upgrade --from-source`)**: Syncs directly against `origin/main` and rebuilds the toolchain locally.

---

## Documentation

- [Changelog](CHANGELOG.md)
- [The DelSafe Masterclass Course](docs/course/README.md)
- [Documentation Index](docs/README.md)
- [CLI Reference Manual](docs/user-guide/CLI_GUIDE.md)
- [Debugging Guide (DWARF & C99 `#line`)](docs/user-guide/DEBUGGING.md)
- [Concurrency, Inline Assembly & Freestanding](docs/technical/CONCURRENCY_AND_LOW_LEVEL.md)
- [Test Suite Guide](tests/README.md)
- [Roadmap & Development Plan](docs/planning/DEVELOPMENT_ROADMAP.md)
- [Language Specification](docs/technical/LANGUAGE_SPECIFICATION.md)
- [BlaiseVue & Zephyr Integration](docs/technical/BLAISEVUE_AND_PASCAL_INTEGRATION.md)

---

## Ecosystem & Related Repositories

- **[DelSafe Ecosystem (`affonsoelias/delsafe-ecosystem`)](https://github.com/affonsoelias/delsafe-ecosystem)** — Official package registry (`registry/index.json`) and community ecosystem index for DelSafe.
- **[BlaiseVue (`affonsoelias/BlaiseVue`)](https://github.com/affonsoelias/BlaiseVue)** — Universal Object Pascal reactive framework powered by optional DelSafe interop and the native **Zephyr** backend.

---

## License

This project is licensed under the MIT License.
