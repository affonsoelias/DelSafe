# Complete DelSafe CLI Guide (`delsafec`)

The official DelSafe compiler (`delsafec`) is an all-in-one toolchain for native compilation, project scaffolding, package management, security auditing, formatting, testing, benchmarking, and IDE integration.

---

## 1. Command Syntax Overview & Quick Map

```bash
delsafec <command | file.dels> [options]
```

| Goal | Command |
| :--- | :--- |
| Create a new app or library | `delsafec new my_app [--clean]` / `delsafec new my_lib --lib [--clean]` |
| Fast syntax, type & borrow check (no native compile) | `delsafec check [file\|dir]` |
| Auto-run on save | `delsafec watch <check\|run\|test\|build> [target]` |
| Compile and run now | `delsafec run [--target=c]` |
| Optimized production build | `delsafec build --release [--target=c]` |
| Run unit tests & FPC/C99 parity | `delsafec test --target=all` / `delsafec test --diff` |
| Format code canonically | `delsafec fmt src/` (`--check` in CI) |
| Catch style & logic warnings (`L001`–`L008`) | `delsafec lint src/` (`--fix` auto-fixes) |
| Auto-apply compiler fixes & migrations | `delsafec fix src/ --dry-run` → `delsafec fix src/` |
| Mathematically prove contracts (Z3 / cvc5) | `delsafec verify src/math_safe.dels` |
| Generate API docs / doctests | `delsafec doc` (`--test` runs doc assertions) |
| Generate bindings from `.h` or `.pas` | `delsafec bindgen include/mylib.h --safe-wrapper` |
| Check toolchains & Windows DLL health | `delsafec doctor --check-dlls` |
| Explain a compiler error code | `delsafec --explain E0381` (or `list`) |

---

## 2. Build and Execution Commands

### `delsafec build`
Compiles the project defined by the `delsafe.json` manifest in the current directory or parent folders.
- Automatically restores missing dependencies from `.delsafe/deps/`.
- Runs parsing, type checking, and the *Borrow Checker*.
- Transpiles output into `generated/pascal/` or `generated/c/`.
- Invokes the native compiler (FPC, GCC, or Clang) and places the binary inside `bin/`.

```bash
delsafec build
delsafec build --target=c
delsafec build --target=c --cc=clang
delsafec build --target=wasm --html -o public/module.wasm
delsafec build --target=js --html -o public/module.js
```

### Compilation Targets (`--target`):
- `--target=pascal`: Compiles to a native binary via Object Pascal and Free Pascal (default).
- `--target=c`: Compiles to a native binary via C99 (using GCC or Clang).
- `--target=wasm`: Compiles directly to a standalone WebAssembly module (`.wasm`) via **Clang** (`clang --target=wasm32 -nostdlib -Wl,--no-entry -Wl,--export-all`). See the [WebAssembly Guide](WEBASSEMBLY.md).
- `--target=js`: Compiles directly to modular JavaScript (`.js`) via **Pas2JS** (`pas2js -Jc`).

### C Compiler Selection (`--cc` / `--c-compiler`), Debug Info (`--debug` / `-g`), & Sanitizers (`--sanitize`):
- `--cc=gcc`: Uses GCC (e.g., MinGW-w64 UCRT64 on Windows).
- `--cc=clang`: Uses Clang / LLVM (native C99 and WebAssembly cross-compilation).
- `--debug` / `-g`: Emits DWARF debug symbols (`-O0 -g` for GCC/Clang, `-O- -gw -gl` for FPC; keeps optimizations without stripping when paired with `--release`) and C99 `#line <line> "<file.dels>"` source maps so GDB, LLDB, and VS Code break and unwind stack traces directly in `.dels` files. See the [Debugging Guide](DEBUGGING.md).
- `--no-line-directives`: Suppresses C99 `#line` emission under `--debug` / `-g` when stepping through generated `.c` code instead of `.dels`.
- `--overflow-checks=<on|off>`: Controls runtime signed/unsigned integer overflow trapping across both Pascal and C99 backends (`on` is the safe default; use `off` only after profiling tight hot loops, or opt into `WrappingAdd`/`WrappingSub`/`WrappingMul`).
- `--sanitize=<address|undefined|thread|all>`: Compiles C99 binaries with ASan/UBSan/TSan (`-O1 -fno-omit-frame-pointer -g`; `thread` requires Linux/macOS Clang/GCC; automatically uses MinGW trap-mode UBSan on Windows when `libubsan` is unavailable). Supported across `build`, `run`, `test`, `fuzz`, and direct `.dels` compilation.

### Cross-Compilation Flags (`--os`, `--arch`, `--target-triple`):
- `--os=<linux|windows|macos>`: Target operating system (`darwin` accepted as alias for `macos`).
- `--arch=<x86_64|aarch64>`: Target CPU architecture (`amd64` -> `x86_64`, `arm64` -> `aarch64`).
- `--target-triple=<triple>`: Unified target triple (e.g., `x86_64-linux-musl`, `aarch64-linux-gnu`).
- `--libc=<musl|gnu>`: Target Linux C library (`musl` chosen automatically when `--static` is set).
- `--sysroot=<dir>`: Target root filesystem directory when linking with `--cross-tool=clang`.
- `--cross-tool=<auto|zig|clang|docker>`: Select cross-compiler driver (`zig cc`, LLVM `clang + ld.lld`, or containerized `docker`/`podman`).
- `--static`: Statically link cross-compiled executables (defaults to `musl` on Linux).
- `--docker-image=<image>`: Override container image when `--cross-tool=docker` (`alpine:3.20` / `gcc:14`).

Foreign targets automatically switch to `--target=c` (unless `--target=pascal` is passed explicitly) and format extensions for the target OS. See the [Cross-Compilation Guide](CROSS_COMPILATION.md).

### Browser HTML Runner (`--html`):
When `--html` is passed together with `--target=wasm` or `--target=js`, the compiler automatically generates a styled `.html` file with an embedded browser runner:
- For `.wasm`: instantiates WebAssembly with `WebAssembly.instantiateStreaming` and exposes exports on `window.delsafeWasm`.
- For `.js`: copies Pas2JS's `rtl.js` runtime and initializes modules under `window.pas`.

### `delsafec run`
Compiles the project application (from `delsafe.json`) — or a single standalone `.dels` file — and executes it immediately. For cross-compiled foreign binaries, it builds normally and skips local execution with a warning.

```bash
delsafec run                       # build & run current project (Free Pascal)
delsafec run --target=c            # build & run with GCC/Clang C99 backend
delsafec run --release             # build & run with optimizations
delsafec run --debug               # build with DWARF + #line debug symbols
delsafec run -p my_crate           # run a specific workspace member
```

### `delsafec check [file.dels | dir]`
**When to use it:** while editing or in fast CI checks. It runs the lexer, parser, type checker, and *Borrow Checker* (plus optional `--verify` proofs) in milliseconds **without** calling Free Pascal, GCC/Clang, or the linker — and automatically loads the nearest `delsafe.json` (`paths.delsafe`, `profile: freestanding`).

```bash
delsafec check                         # check current delsafe.json project / workspace
delsafec check src/main.dels           # check a single file in milliseconds
delsafec check src/                    # check all .dels files recursively
delsafec check src/ --verify           # also run Z3 / cvc5 contract verification
delsafec check -p my_crate             # check one workspace member
```

### `delsafec watch [check|run|test|build] [target]`
Watches `.dels` and `delsafe.json` files recursively and re-runs the chosen command automatically whenever you save a file (works on Windows, Linux, and macOS).

```bash
delsafec watch check src/main.dels         # fastest feedback loop (no linking)
delsafec watch run src/main.dels           # recompile and re-run on save
delsafec watch test --target=all           # TDD loop across FPC and C99
delsafec watch build --interval=200 --clear # rebuild project and clear screen each run
```
Watcher flags: `--interval=<ms>` (default `300`), `--once` (run once and exit), `--max-runs=<N>`, `--watch-dir=<dir>`, `--clear`.

> For toolchain diagnostics and recursive Windows DLL inspection, see [`delsafec doctor`](#delsafec-doctor--delsafec---doctor) in Section 5.

### `delsafec test [filter | path] [options]`
Runs the automated test suite under `tests/` (or a single test file directly). Use **`--target=all`** to verify both Free Pascal and C99, **`--diff`** to confirm both backends produce identical stdout and exit codes, **`--coverage`** for `.dels` line coverage via `gcov`/`llvm-cov`, and **`--no-cache`** to bypass incremental test caching.

```bash
delsafec test                                               # run all tests (default backend)
delsafec test --target=c                                    # run on C99 backend only
delsafec test --target=all                                  # run on both FPC and C99
delsafec test --diff                                        # differential parity (FPC vs C99)
delsafec test --no-cache                                    # bypass incremental test binary cache
delsafec test --coverage                                    # C99 gcov/llvm-cov mapped via #line
delsafec test --coverage --coverage-lcov=cov.info --coverage-json=cov.json
delsafec test --target=c --sanitize=undefined               # or --sanitize=all on Linux/macOS
delsafec test freestanding --target=all                     # bare-metal unit tests (FPC & C99 .h/.c)
delsafec test math                                          # filter tests matching "math"
delsafec test tests/language/stdlib/math_suite_test.dels    # run a single test file directly
```

Minimal unit test (`tests/language/math_demo_test.dels`):
```delsafe
module math_demo_test;

program Main;
begin
    Assert((2 + 2) = 4, "basic addition must equal 4");
    PrintLn("MATH_DEMO_OK");
end math_demo_test.
```

Minimal compile-fail test (`tests/compile_fail/sample_fail.dels`):
```delsafe
// expect-error: !=
module sample_fail;
...
```

The test runner supports three modes:
1. **`tests/language/**/*_test.dels`**: Compiles and executes end-to-end programs using `Assert(condition, "Descriptive failure message");` (`--target=pascal|c|all`).
2. **`tests/compile_fail/**/*_fail.dels`**: Verifies expected compilation failures matched against `// expect-error: <substring>` directives.
3. **`tests/freestanding/*_test.dels` / `*_fail.dels`**: Emits `--unit --freestanding` units in memory for Pascal and C99 (`.h` + `.c`) without requiring external cross-binutils, validating `// target:`, `// expect-error:`, `// expect-emit-pascal:`, `// forbid-emit-pascal:`, `// expect-emit-c:`, `// forbid-emit-c:`, `// expect-header-c:`, and `// forbid-header-c:`.

See the [Test Suite Guide](../../tests/README.md) for templates and full directive reference.

### `delsafec fuzz <target.dels> [options]`
Feeds randomized or mutated inputs into a parser/decoder under sanitizers (ASan/UBSan) to uncover crashes, out-of-bounds reads, or invalid assertions that unit tests miss. Export `FuzzTarget` / `FuzzInput` (or pass `--entry=<name>`) accepting `(Span<UInt8>)`, `(^UInt8; USize)`, `(String)`, or `(CStr)`:

```delsafe
module parser_fuzz_demo;

import JSON;

interface

export extern c procedure FuzzTarget(input: String);

implementation

export extern c procedure FuzzTarget(input: String) is
begin
    _ := Validate(borrow input);
end FuzzTarget;

end parser_fuzz_demo.
```

```bash
# Deterministic seed-corpus replay under UBSan/ASan (works on Windows, Linux & macOS)
delsafec fuzz tests/fuzz/json_parser_fuzz.dels --replay

# Live Clang libFuzzer + ASan/UBSan execution (Linux / macOS)
delsafec fuzz tests/fuzz/http_parser_fuzz.dels --time=10 --corpus=tests/fuzz/corpus/http_parser_fuzz
```
Supported flags: `--replay`, `--corpus=<dir>`, `--time=<sec>`, `--runs=<N>`, `--entry=<name>`, `--sanitize=<mode>`, and `--cc=<clang|gcc>`.

### `delsafec bench [filter] [function_filter] [options]`
Runs the project's canonical benchmark suite (`benches/*_bench.dels` or explicitly specified `.dels` files):

```bash
# Run all benchmarks in benches/ on the default backend (Free Pascal)
delsafec bench

# Compare Free Pascal vs GCC C99 side by side
delsafec bench --compare

# Filter by file and/or benchmark procedure name
delsafec bench math Fib
delsafec bench benches/math_bench.dels --iters=500

# Output structured JSON for CI/CD pipelines
delsafec bench --compare --json
```

**Benchmark Syntax (`@bench`):**
```delsafe
module math_bench;

interface

function Fibonacci(n: Int32) return Int32;
/// @bench
procedure BenchFibonacci;

implementation

function Fibonacci(n: Int32) return Int32 is
begin
    if n <= 1 then
        return n;
    end if;
    return Fibonacci(n - 1) + Fibonacci(n - 2);
end Fibonacci;

/// @bench
procedure BenchFibonacci is
var
    res: Int32;
begin
    res := Fibonacci(30);
end BenchFibonacci;

end math_bench.
```

Benchmark options:
- `--compare`, `--all-targets`: Compiles and runs benchmarks on both backends (`Free Pascal` and `GCC C99`), reporting execution speed and highlighting the winner (`[FASTEST - X% faster]`).
- `--json`, `--format=json`: Machine-readable JSON output (no banners) with iterations, `avg_ms`, `std_dev_ms`, and `ops_per_sec`.
- `--iters=<N>`: Configures iteration count per benchmark (default: 100).
- `--target=<pascal|c>`: Selects a single backend target.

### `delsafec profile <file.dels> [options]`
Compiles and executes a program with heap instrumentation to report average **execution timing** across `--runs=N` and confirm **zero memory leaks** at exit:
```bash
delsafec profile src/main.dels                    # default backend & leak check
delsafec profile src/main.dels --runs=10 --target=c  # 10 timed runs on C99 backend
delsafec profile src/main.dels --json             # machine-readable report for CI
```

### `delsafec verify <file.dels> [options]` (and `--verify`)
Unlike runtime contracts (which only check the inputs your tests happen to run), `verify` **mathematically proves** your `contract require` / `contract ensure`, subranges, division-by-zero checks, and overflow obligations for **all** possible inputs using an optional external SMT solver (**Z3** or **cvc5**) — returning a concrete counterexample if any bug is possible.

```delsafe
module safe_math_verify;

interface

function ClampPercent(x: Int32) return Int32
contract
    require
        x >= -1000;
        x <= 1000;
    ensure
        result >= 0;
        result <= 100;

implementation

function ClampPercent(x: Int32) return Int32 is
begin
    if x < 0 then
        return 0;
    else if x > 100 then
        return 100;
    end if;
    return x;
end ClampPercent;

end safe_math_verify.
```

```bash
delsafec verify safe_math_verify.dels                # auto-detects z3 or cvc5
delsafec verify safe_math_verify.dels --solver=cvc5  # select solver explicitly
delsafec verify safe_math_verify.dels --emit-smt     # print generated SMT-LIB 2 queries
delsafec verify safe_math_verify.dels --timeout=5000 # per-obligation solver timeout (ms)
delsafec verify safe_math_verify.dels --overflow-checks=on
delsafec verify src/kernel.dels --freestanding       # verify bare-metal unit routines
delsafec verify safe_math_verify.dels --json         # structured JSON summary
delsafec src/main.dels --verify                      # verify before backend codegen
```
- **Installing a solver (optional):** `winget install Microsoft.Z3` (Windows), `brew install z3` (macOS), `sudo apt install z3` (Ubuntu/Debian), or install `cvc5`.
- **Custom paths & diagnostics:** set `DELSAFE_Z3` / `Z3_EXE` or `DELSAFE_CVC5` / `CVC5_EXE` if the solver binary is not on `PATH`, and run `delsafec --doctor` to inspect detected `z3` / `cvc5` versions.

### `delsafec lint [path] [options]`
Runs DelSafe's static code quality analyzer recursively across a file or directory (skipping build/generated/VCS folders):
```bash
delsafec lint src/                          # analyze project sources
delsafec lint src/ --ptr-style=intrinsic    # enforce PtrFromAddr<T>(addr) style (L007)
delsafec lint src/ --fix                    # auto-fix L002 (unused imports) & L007 (ptr style)
delsafec lint src/ --json                   # machine-readable JSON report for CI
```

| Rule | Name | What It Flags | Auto-Fix (`--fix`) |
| :---: | :--- | :--- | :---: |
| `L001` | `unused-variable` | Local variable declared but never read | No |
| `L002` | `unused-import` | Imported module whose exported symbols are never used | Yes |
| `L003` | `unreachable-code` | Statements after an unconditional `return`/`break`/`continue` | No |
| `L004` | `unused-param` | Routine parameter never read in the body | No |
| `L005` | `redundant-boolean` | Comparisons like `flag = true` or `flag = false` | No |
| `L006` | `naming-convention` | Identifier casing deviating from DelSafe conventions | No |
| `L007` | `ptr-from-addr-style` | Inconsistent `PtrFromAddr<T>(addr)` vs. `addr as ^T` (configurable: `both` \| `intrinsic` \| `cast`) | Yes |
| `L008` | `mixed-logical-precedence` | Mixing `and` with `or` / `xor` without explicit parentheses | No |

Suppress a specific rule on a module, function, or procedure with `@allow(<name-or-code>)`, e.g. `@allow(mixed-logical-precedence)` or `@allow(L008)` (or `@allow(all)`).

Optional rule **`L007` (`ptr-from-addr-style`)** checks integer-to-raw-pointer conversions (`PtrFromAddr<T>(addr)` vs. `addr as ^T`) with 3-level precedence (`--ptr-style` CLI flag → `@allow(ptr-from-addr-style)` on a module or function → `lint.overrides` path globs in `delsafe.json` → global `lint.ptr_from_addr_style` / `lint.ptr_from_addr_severity` in `delsafe.json`, default `"both"` / `"warning"`):
```json
{
  "lint": {
    "ptr_from_addr_style": "cast",
    "ptr_from_addr_severity": "error",
    "overrides": [
      {
        "files": ["src/drivers/*.dels"],
        "ptr_from_addr_style": "intrinsic",
        "ptr_from_addr_severity": "warning"
      }
    ]
  }
}
```

### `delsafec clean`
Safely removes all build, test-cache, and coverage artifacts from the current project (`bin/`, `generated/`, `.delsafe/cache/build/`, `.delsafe/cache/tests/`), keeping your source files and the `delsafec` compiler untouched:
```bash
delsafec clean
```

### `delsafec upgrade [options]`
Updates the DelSafe compiler toolchain to the latest version from the official release repository or local Git source:
```bash
# Check whether a new version is available without downloading
delsafec upgrade --check

# Update toolchain automatically (detects git repo or downloads official binary)
delsafec upgrade

# Force update from official prebuilt binary release
delsafec upgrade --binary

# Rebuild from local Git repository source
delsafec upgrade --from-source

# Update to a specific version tag
delsafec upgrade --version=v0.6.0

# Use weekly nightly pre-releases
delsafec upgrade --nightly
delsafec upgrade --channel=nightly

# Update binary only (keep existing std/), or allow unsigned releases
delsafec upgrade --binary --no-std
delsafec upgrade --binary --allow-unsigned

# Custom metadata JSON URL (supports file:/// for offline testing)
delsafec upgrade --url=file:///C:/path/to/release.json

# Simulate the upgrade without modifying files on disk
delsafec upgrade --dry-run

# Roll back immediately to the previous compiler binary and stdlib
delsafec upgrade --rollback
```

**Upgrader Highlights:**
- **Zero External Dependencies**: Uses native `curl` and `tar` (`bsdtar`) available on Windows 10/11, Linux, and macOS.
- **Atomic Replacement on Windows**: Moves the running executable to `delsafec.exe.bak`, installs the new version in place, verifies integrity, and automatically rolls back on failure.
- **SHA-256 Cryptographic Verification**: Validates the downloaded archive hash against the official release signature before extraction (Error `E9991` on mismatch).
- **Instant Rollback**: `--rollback` restores the previous working binary immediately.

### `delsafec channel [stable | nightly]`
View or switch the persistent default release channel saved in `~/.delsafe/config.json` (used by `delsafec upgrade` and shown in `delsafec --version`):
```bash
# Display the currently active release channel
delsafec channel

# Switch default updates to weekly nightly pre-releases
delsafec channel nightly

# Switch default updates back to official SemVer releases
delsafec channel stable

# Explicit set syntax
delsafec channel set nightly

# One-off override via environment variable
DELSAFE_CHANNEL=nightly delsafec upgrade --check
```

Channel precedence: `--nightly` / `--channel=<name>` CLI flags > `DELSAFE_CHANNEL` environment variable > `~/.delsafe/config.json` > `stable` (default).

### `delsafec config <set | get | unset | list | show | path> [--project] [--force]`
Configure optional toolchain overrides globally in `~/.delsafe/config.json` (or `DELSAFE_CONFIG_DIR`) or per-project in `delsafe.json` (`"toolchain": { ... }`). Accepted values include toolchain root directories, `bin/` folders, full executable paths, `~/...`, and project-relative paths (e.g., `./vendor/pas2js`):
```bash
# Configure global paths (validates executables immediately; pass --force to save without validation)
delsafec config set toolchain.fpc C:\lazarus
delsafec config set toolchain.pas2js C:\tools\pas2js --force
delsafec config set toolchain.msys2 C:\msys64
delsafec config set toolchain.msys2_subsystem ucrt64

# Override per-project inside delsafe.json (supports relative paths)
delsafec config set toolchain.pas2js ./vendor/pas2js --project

# Inspect, query, or remove keys
delsafec config get toolchain.fpc
delsafec config list
delsafec config path
delsafec config unset toolchain.pas2js --project
```

Supported keys: `toolchain.fpc`, `toolchain.pas2js`, `toolchain.msys2`, `toolchain.msys2_subsystem`, `toolchain.gcc`, `toolchain.clang`, `toolchain.zig`, `toolchain.docker`, `toolchain.vcpkg`.

Toolchain precedence: `env` (`DELSAFE_FPC`/`FPC_EXE`, `DELSAFE_PAS2JS`/`PAS2JS_EXE`, `DELSAFE_MSYS2`/`MSYS2_ROOT`, `DELSAFE_MSYS2_SUBSYSTEM`, `DELSAFE_GCC`/`GCC_EXE`, `DELSAFE_CLANG`/`CLANG_EXE`, `DELSAFE_ZIG`/`ZIG_EXE`, `DELSAFE_DOCKER`/`DOCKER_EXE`, `DELSAFE_VCPKG`/`VCPKG_EXE`/`VCPKG_ROOT`) > nearest `delsafe.json` > workspace `delsafe.json` > `~/.delsafe/config.json` > automatic detection.

---

## 2.1 Incremental Compilation & Cache System (`--incremental`)

DelSafe features a high-performance **SHA-256** incremental compilation engine that tracks every source file and all of its transitive imports (`import std.fs;`, `import std.http;`, etc.).

### Incremental Flags:
- `--incremental`: Enables cache tracking. If the output executable already exists and neither the entry file nor any transitive dependency changed, compilation returns **immediately** (`0 ms`), reusing the cached binary.
- `--force`: Ignores cached manifests and forces a full end-to-end rebuild.
- `--no-incremental`: Disables incremental cache checks for the current invocation.

```bash
# Fast incremental build
delsafec build src/main.dels --incremental

# Incremental run
delsafec run src/main.dels --incremental

# Force full rebuild ignoring cache
delsafec build src/main.dels --incremental --force
```

Incremental build manifests are saved inside `.delsafe/cache/build/` in deterministic JSON format.

---

## 2.2 AST Optimizations & Release Mode (`--release`, `--opt`)

DelSafe includes a built-in AST optimizer (`uDelSafeOptimizer.pas`) for maximum runtime performance and compact executables:

### AST Optimizations:
1. **Constant Folding**:
   - Integer expressions: `24 * 60 * 60` -> `86400`
   - Boolean expressions: `(100 > 50) and (20 = 20)` -> `true`
   - String literal concatenation: `"DelSafe " + "Engine " + "Release"` -> `"DelSafe Engine Release"`
2. **Algebraic Simplifications**:
   - `x + 0` -> `x`, `x - 0` -> `x`, `x * 1` -> `x`, `x / 1` -> `x`, `not (not x)` -> `x`
3. **Dead Code Elimination (DCE)**:
   - `if false then ... else ... end if;`: unreachable `then` branch is discarded at compile time and `else` is promoted.
   - `while false do ... end while;`: statically false loops are removed from the AST.
   - Unreachable statements following an unconditional `return` are pruned from the AST.

### Optimizer & Release Flags:
- `--release`: Enables the AST optimizer and passes aggressive optimization flags to the native backends:
  - **Free Pascal (`fpc`)**: `-O3 -XX -Xs` (level 3 optimizations, smartlinking unused units, symbol stripping). Typical binaries ~110 KB.
  - **GCC C99 (`gcc`)**: `-O3 -flto -s` (level 3 optimizations, Link-Time Optimization, stripped symbols). Ultra-compact binaries ~13 KB.
- `--opt` or `-O`: Enables AST optimization without full release stripping.

```bash
# Production release build
delsafec build src/main.dels --release

# C99 release build
delsafec build src/main.dels --target=c --release -o bin/app.exe

# Run with AST optimizations enabled
delsafec run src/main.dels --opt
```

---

## 3. Code Emission & Transpilation (`delsafec emit`)

The `emit` command generates transpiled source code, WebAssembly binaries, or the shared BlaiseVue runtime unit without requiring full project compilation:

```bash
delsafec emit <pascal | c | wasm | runtime> [file.dels] [options]
```

### `emit` Options:
- `--unit`: Emits a modular compilation unit — a **Free Pascal Unit** (`.pas`: `unit ...; interface ... implementation ... end.`) for Pascal targets, or a **paired C99 header + source** (`.h` + `.c`) when combined with `emit c --freestanding`.
- `--freestanding`: Enables bare-metal / no-RTL compilation and unit emission (also configurable via `"profile": "freestanding"` in `delsafe.json`; override with `--hosted` or `--no-freestanding`).
- `--emit-sections-asm`: When used with `emit pascal --unit --freestanding`, emits a companion `<module>_sections.s` ELF/GAS assembly file honoring `@section("...")` and `>16`-byte `@align(...)` on uninitialized global buffers via `external name` (eliminating FPC 3.2.2's 16-byte `.bss` alignment cap and warning).
- `--hosted` / `--no-freestanding`: Forces hosted OS/RTL compilation even if `delsafe.json` sets `"profile": "freestanding"`.
- `--shared-runtime`: Generates and uses a shared `uDelSafeRuntime.pas` unit alongside `--unit` emissions (recommended for multi-unit BlaiseVue projects; can also be generated directly via `delsafec emit runtime`).
- `--manifest`: Emits a `.wasm.json` export manifest alongside `.wasm` output.
- `--out-dir=<path>` or `-d <path>`: Writes generated files into the specified directory (e.g., `.blaisevue/generated/`).
- `--stdout`: Prints generated code directly to stdout for pipes and inspection (`| gcc -x c -`, `> out.c`).
- `--silent` or `-s`: Quiet mode for external build tools (exit code 0 on success, errors on stderr).
- `--watch` or `-w`: Watches the source file and regenerates automatically on save (reactive hot-reload).
- `-o <file>`: Sets the exact output filename.

### Practical `emit` Examples:
```bash
# 1. Emit a Pascal unit for BlaiseVue (with shared runtime unit)
delsafec emit pascal src/Store.dels --unit --shared-runtime

# 2. Emit the shared uDelSafeRuntime.pas unit directly
delsafec emit runtime --out-dir=./generated/blaisevue

# 3. Emit WebAssembly with JSON manifest (see WEBASSEMBLY.md for full JS/Node interop)
delsafec emit wasm src/calc.dels --manifest -o public/calc.wasm

# 4. Watch for changes and regenerate on save
delsafec emit pascal src/Store.dels --unit --watch

# 5. Inspect generated C99 output in stdout
delsafec emit c src/main.dels --stdout | head -n 30

# 6. Generate a C header (.h) for exported FFI types and functions
delsafec emit-header src/math_lib.dels -o include/math_lib.h

# 7. Emit bare-metal freestanding units for kernels (Free Pascal or C99 .h/.c)
delsafec emit pascal src/kernel.dels --unit --freestanding --out-dir=generated
delsafec emit c src/kernel.dels --unit --freestanding --out-dir=generated_c
# Cross-compile emitted freestanding C99 units with Clang:
clang --target=x86_64-none-elf -std=c99 -ffreestanding -masm=intel -mcmodel=small -mno-red-zone -fno-stack-protector -Igenerated_c -c generated_c/kernel.c -o build/kernel.o
```

---

### `delsafec emit-header <file.dels> [-o <output.h>]`
Generates an **ANSI C99 / C++ compatible** header (`.h`) with `extern "C"` linkage so C, C++, Python (`ctypes`), or Rust can call your exported DelSafe library:

```bash
delsafec emit-header src/math_lib.dels -o include/math_lib.h
```

Generated header contents:
- Include guards (`#ifndef DELSAFE_<MODULE>_H`) and `<stdint.h>`, `<stdbool.h>`, `<stddef.h>`;
- Portable ABI/visibility macros (`DELSAFE_API` for `dllexport`/`dllimport`/`visibility`, `DELSAFE_STDCALL`, `DELSAFE_PACKED`, `DELSAFE_BITPACKED`, `DELSAFE_ALIGNED(n)`, `DELSAFE_NORETURN`);
- Exported compile-time literal constants as `#define NAME VALUE`;
- `DelSafeSpan_<T>` struct definitions for `Span<T>` / `Slice<T>` parameters and fields;
- Exported `struct` and `union` definitions (including `packed` / `@repr(C)` / `@align(N)` and fixed-size array fields such as `uint8_t bytes[4]`), `enum`, and `cfn` callback typedefs/parameters;
- Prototypes for all exported `extern c` / `stdcall` functions (respecting `@link_name`, `borrow`/`mut borrow` C99-aligned parameters, variadic `, ...`, `@noreturn`, and doc comments `///`).

---

### `delsafec bindgen <header.h | Unit.pas> [options]`
Automatically generates a typed DelSafe interface unit (`.dels`) from either a **C header** (using the host `clang -Xclang -ast-dump=json -fsyntax-only` AST) or a **Free Pascal unit** (`interface` section parser):

```bash
# Generate DelSafe FFI bindings from a C header (supports -I, --lib, --module, -o/--out=, --stdout):
delsafec bindgen include/mylib.h --lib=libmylib.a --module=mylib_bindings -Iinclude -o src/mylib_bindings.dels

# Generate DelSafe FFI bindings with safe idiomatic wrappers (String/CStr, Option<^T>)
delsafec bindgen include/mylib.h --lib=mylib --safe-wrapper -o src/mylib_bindings.dels

# Generate DelSafe wrapper bindings from a Free Pascal unit (--pascal / -p auto-detected for .pas/.pp/.inc):
delsafec bindgen --pascal src/PasDemo.pas --module=pasdemo_bindings -o src/pasdemo_bindings.dels
```

Options:
- `--pascal` / `-p`: Force Pascal `interface` parsing (auto-detected automatically for `.pas`, `.pp`, `.inc`);
- `-o <file.dels>` / `--out=<file.dels>`: Output file path (defaults to `<stem>_bindings.dels` in current working directory);
- `--stdout`: Write generated DelSafe bindings directly to standard output instead of a file;
- `--module <name>` / `--module=<name>`: Override the generated DelSafe `module` identifier;
- `--lib <lib>` / `--lib=<lib>`: Specify the native library passed to `import link "<lib>"` and `extern c "<lib>"` (defaults to `<stem>` for C headers);
- `--safe-wrapper`: Emit safe idiomatic `Safe_*` wrapper functions (`CStr` ↔ `String`, nullable pointers → `Option<^T>`/`Option<Pointer>`) inside `unsafe ... end unsafe;`;
- `-I <dir>` / `-I<dir>`: Forward header include search directories to `clang` when parsing C headers.

---

## 4. Project & Package Management

### `delsafec new [name | .]` (alias: `delsafec init`)
Scaffolds a new DelSafe application or reusable library unit package with `delsafe.json`, `src/<name>.dels`, `tests/<name>_test.dels`, `.gitignore`, and `README.md`:
```bash
# Create a new executable application in a new folder:
delsafec new my_project

# Create a minimal clean application (only delsafe.json, src/<name>.dels, .gitignore, bin/):
delsafec new my_project --clean

# Create a minimal clean library unit (empty interface/implementation):
delsafec new my_lib --lib --clean

# Initialize inside the current directory:
delsafec new .

# Create a reusable library unit (generates interface/implementation + LICENSE + .gitattributes):
delsafec new my_lib --lib --author="Jane Doe" --license=MIT
```

### Custom Paths & Native Interop (`paths` in `delsafe.json`)
In `delsafe.json`, the `"paths"` block configures custom `.dels` search directories, C sources/headers, Free Pascal units, native libraries, and automatic DLL/SO copying:

```json
{
  "name": "my_project",
  "version": "0.1.0",
  "backend": "pascal",
  "entry": "src/main.dels",
  "output": "bin/my_project.exe",
  "paths": {
    "delsafe": [
      "src",
      "libs/my_delsafe_lib"
    ],
    "c_includes": [
      "include"
    ],
    "c_sources": [
      "c_src/helper.c"
    ],
    "pascal_units": [
      "pascal_src"
    ],
    "lib_dirs": [
      "lib"
    ],
    "libs": [
      "raylib"
    ],
    "shared_libs": [
      "lib/raylib.dll"
    ]
  }
}
```

- **`delsafe`**: Extra search paths for imported `.dels` modules (`import trees.oak;`).
- **`c_includes`**: C header directories (`.h`), passed as `-I"<path>"`.
- **`c_sources`**: Extra `.c` files compiled and linked into the final binary.
- **`pascal_units`**: Free Pascal unit directories (`.pas`/`.ppu`), passed as `-Fu"<path>"` to FPC (ideal for BlaiseVue).
- **`lib_dirs`**: Static/dynamic library search folders (`-L` for GCC, `-Fl` for FPC).
- **`libs`**: System/library names to link against (e.g., `-lraylib`, `-lsqlite3`).
- **`shared_libs`**: Dynamic libraries (`.dll` on Windows, `.so` on Linux) **automatically copied alongside the binary** (`bin/`) on build/run.

---

### Output Directories & BlaiseVue Integration (`outputs`)

To integrate cleanly with **BlaiseVue** and control generated artifacts, `delsafe.json` supports `"profile"` (`"hosted"` default or `"freestanding"`) and an `"outputs"` block:

```json
{
  "name": "my_blaise_module",
  "version": "0.1.0",
  "entry": "src/my_module.dels",
  "backend": "pascal",
  "profile": "hosted",
  "outputs": {
    "bin_dir": "bin",
    "pascal_src_dir": ".blaisevue/generated",
    "pascal_unit_dir": "build/units",
    "c_src_dir": "build/c",
    "as_unit": true
  }
}
```

- **`profile`**: `"hosted"` (default) or `"freestanding"` (activates bare-metal checks `E0950` and `@cfg(freestanding)`).
- **`bin_dir`**: Directory for compiled binaries (default: `bin`).
- **`pascal_src_dir`**: Directory for generated Object Pascal `.pas` files (e.g., `.blaisevue/generated`).
- **`pascal_unit_dir`**: Output directory for compiled FPC `.ppu`/`.o` files (`-FU"<dir>"`).
- **`c_src_dir`**: Directory for generated `.c` (and `.h` under `--unit --freestanding`) files.
- **`as_unit`**: When `true`, emits DelSafe code as a **Free Pascal Unit** (`.pas`) or modular bare-metal C99 unit pair (`.h`/`.c` in `--freestanding` mode).

---

### Multi-Target Configuration & C Compilers (`targets` and `c_compiler`)

Projects targeting multiple outputs at once (e.g., WebAssembly, JavaScript, Clang native, and GCC native) can define a `"targets"` array in `delsafe.json`:

```json
{
  "name": "my_multitarget_project",
  "version": "0.1.0",
  "c_compiler": "clang",
  "targets": [
    {
      "name": "web_module",
      "entry": "src/calculator.dels",
      "target": "wasm",
      "backend": "clang",
      "output": "public/calculator.wasm"
    },
    {
      "name": "js_script",
      "entry": "src/calculator.dels",
      "target": "js",
      "backend": "pas2js",
      "output": "public/calculator.js"
    },
    {
      "name": "native_clang_bin",
      "entry": "src/main.dels",
      "target": "c",
      "backend": "clang",
      "output": "bin/app_clang.exe"
    },
    {
      "name": "native_gcc_bin",
      "entry": "src/main.dels",
      "target": "c",
      "backend": "gcc",
      "output": "bin/app_gcc.exe"
    }
  ]
}
```

Running `delsafec build` builds each configured target in sequence.

### Command-Line Path, Output & Interop Flags
You can also specify these flags directly on the CLI:
- `-FE <dir>`: Output directory for compiled executables.
- `-FU <dir>`: Output directory for compiled FPC units (`.ppu` and `.o`).
- `--out-pascal <dir>`: Output directory for generated `.pas` sources.
- `--out-c <dir>`: Output directory for generated `.c` sources.
- `--unit`: Emit/compile as a modular compilation unit — a **Free Pascal Unit** (`.pas`: `unit/interface/implementation`) or paired bare-metal **C99 header + source** (`.h`/`.c` with `--target=c --freestanding`).
- `--lpk`: Emit an installable Lazarus package (`.lpk`) bundling generated Pascal units and `uDelSafeRuntime.pas` (`--shared-runtime`) during `delsafec emit pascal --unit`.
- `--pkg-name=<Name>`: Override package name when emitting `.lpk` manifests.
- `--pascal-helpers`: Generate `{$modeswitch typehelpers}` Object Pascal `record helper` wrappers on Pascal unit emission so UFCS DelSafe methods work with dot-notation in Free Pascal/Lazarus.
- `--freestanding`: Enable bare-metal / no-RTL compilation and unit emission (`E0950` / `E0951` guards, `@cfg(freestanding)`).
- `--hosted` / `--no-freestanding`: Force hosted OS/RTL compilation even if `delsafe.json` configures `"profile": "freestanding"`.
- `--ptr-style=<both|intrinsic|cast>`: Override linter rule `L007` (`ptr-from-addr-style`) on `delsafec lint` (`--fix` auto-converts between `PtrFromAddr<T>(addr)` and `addr as ^T`).
- `-I <dir>`: Add search path for DelSafe modules and C headers.
- `-Fu <dir>`: Add search path for Free Pascal units (`.pas`/`.ppu`).
- `-L <dir>`: Add native library search folder (`-L` GCC, `-Fl` FPC).
- `-l <lib>`: Link with a system/external library or direct static archive (`.a` / `.lib`, e.g., `-lraylib`, `-llibtiny.a`).
- `--c-source <file.c>`: Compile an extra C source file into the executable.
- `--shared-lib <file.dll/.so>`: Copy a shared library to the output directory.
- `--lib` or `--shared`: Build as a **shared dynamic library** (`.dll` on Windows, `.so` on Linux/macOS) exporting `extern c` symbols.
- `--emit-header`: Automatically generate the matching C header (`.h`) next to the built library.
- `--sys-lib=<lib>`: Resolve a native C library via `pkg-config` / `vcpkg` and bundle MSYS2/`vcpkg` DLLs.
- `--vcpkg-triplet=<triplet>`: Select the `vcpkg` triplet (`x64-mingw-dynamic`, `x64-windows`, `x64-linux`, `arm64-linux`, `arm64-osx`), overriding `delsafe.json` (`"vcpkg_triplet"`).
- `--fpc-pkg=<pkg>`: Include Free Pascal package units (`fppkg` / Lazarus OPM / `.lpk` XML / Boss `boss.json`).
- `--bundle-dlls` / `--no-bundle-dlls`: Control automatic transitive MSYS2/`vcpkg` DLL bundling next to Windows binaries (default: enabled).
- `-p <member>` / `--package=<member>` & `--workspace` (`--all`): Scope `build`, `run`, or `test` to a single workspace member or build all workspace members instead of only `default_members`.

### Multi-Package Workspaces (`workspace` in root `delsafe.json`)
A root `delsafe.json` can define `"workspace": { "members": ["crates/*"], "default_members": [...], "exclude": [...] }` and members can depend on siblings via `{ "workspace": true }`. `delsafec build`, `run`, `test`, `clean`, and `pkg` commands automatically share the root `delsafe.lock`, `.delsafe/deps/`, and `.delsafe/cache/build/` cache while building members in topological dependency order.

### `delsafec pkg <subcommand>`
Built-in DelSafe package manager covering Registry packages (`delsafe-ecosystem`), Git/local deps, native C libraries (`pkg-config`, MSYS2, `vcpkg`), and Free Pascal/Lazarus/Boss packages.

**Everyday Package Workflow:**
```bash
delsafec pkg search sqlite                 # 1. find a package in the registry
delsafec pkg add delsafe-sqlite            # 2. install & lock sha256 digest in delsafe.lock
delsafec pkg add-sys sqlite3               # 3. install/verify native C library (MSYS2/pkg-config)
delsafec pkg add-sys raylib --vcpkg --manifest # or pin via vcpkg.json
delsafec pkg add-fpc lazutils              # 4. register Free Pascal / Lazarus (.lpk) / Boss pkg
delsafec pkg list                          # 5. inspect dependency tree
delsafec pkg audit                         # 6. verify SHA integrity & TLS policy
delsafec pkg update                        # 7. update dependencies & refresh lockfile
delsafec pkg publish --dry-run             # 8. validate before publishing a library release
```

**Subcommand Reference:**
- `delsafec new [name | .] [--lib] [--clean] [--author=...] [--license=...] [--repo=...]`: Create a new application or structured library unit package (`--clean` generates a minimal layout with only `delsafe.json`, minimal `src/<name>.dels`, `.gitignore`, and `bin/`; `--lib` sets `type: "lib"` and generates a `Unit` module, adding `LICENSE` and `.gitattributes` when not using `--clean`, preserving hyphenated manifest `"name"` while sanitizing module filenames to `snake_case`).
- `delsafec pkg add <package> [--registry=<url>]`: Add a Registry, Git (`--git=...`), or local (`--path=...`) dependency to `delsafe.json` and record real commit + `sha256-...` digest in `delsafe.lock` (failing on transitive SemVer conflicts).
- `delsafec pkg add-sys <lib> [--vcpkg] [--manifest] [--vcpkg-triplet=<t>]`: Install via MSYS2 `pacman` or `vcpkg` (creating/updating `vcpkg.json` with `--manifest`), verify via `pkg-config` / fallback probing, and register in `"system_libs"`.
- `delsafec pkg add-fpc <pkg>`: Install via `fppkg` / locate FPC or Lazarus OPM units and register in `"pascal_packages"`.
- `delsafec pkg remove <package>` (`rm`): Remove dependency and clean local caches.
- `delsafec pkg update [package]` (`upgrade`): Update Git/Registry dependencies and refresh the lockfile.
- `delsafec pkg publish [--local] [--dry-run] [--no-verify] [--allow-dirty] [--registry=<url|local>] [--subdir=<path>] [--tag=<tag>] [--ecosystem-repo=<owner/repo>] [--out-entry=<file>]`: Validate (`delsafe.json`, pushed Git tag `v<version>` or `<name>-v<version>` for `--subdir` / custom `--tag`, Unit `--check-only`, `test --target=all`), compute deterministic canonical LF-normalized SHA-256 directory checksum + signature, save `.delsafe/publish/<name>-<ver>.json`, and open an automated Pull Request against `affonsoelias/delsafe-ecosystem` via `gh` CLI (`GH_EXE`, `DELSAFE_ECOSYSTEM_LOCAL_REPO`) or `DELSAFE_REGISTRY_TOKEN` (use `--local` for `~/.delsafe/registry/`). Registry PR verification CI lives in `scripts/verify_registry_entry.py` (with `--repo-override` for offline tests) and `docs/ecosystem/verify-registry-pr.yml`.
- `delsafec pkg search <term>` (`find`): Search packages in the Registry catalog.
- `delsafec pkg audit`: Verify SHA integrity hashes and TLS policy compliance.
- `delsafec pkg list` (`ls`): Display the declared dependency tree.
- `delsafec pkg clean`: Clear shared cache at `~/.delsafe/cache`.

> **Tip**: `publish` and `search` can also be invoked at root level: `delsafec publish` and `delsafec search <term>`.

---

## 5. Language Tooling & Diagnostics

### `delsafec doctor` / `delsafec --doctor`
Diagnoses installed host, cross-compilation, and optional formal verification toolchains — showing detected paths, versions, and provenance (`[env: ...]`, `[project]`, `[config]`, `[auto]`) — plus recursive Windows PE32/PE32+ DLL import checks to catch missing transitive DLLs or ABI version mismatches (`libcrypto`/`libssl`) before runtime `ExitCode -1073741515`:

```bash
delsafec doctor                              # full toolchain health check (same as --doctor)
delsafec doctor --check-dlls                 # inspect built project executable DLLs (Windows)
delsafec doctor --check-dlls=bin/my_app.exe  # inspect any specific .exe or .dll transitively
```

Checks performed:
1. **Free Pascal (`fpc`)**: Native Object Pascal compiler.
2. **GCC (`gcc`)**: Native C compiler (MSYS2 UCRT64 on Windows, system GCC on Linux/macOS).
3. **Clang / LLVM (`clang`)**: Native C compiler, WebAssembly (`wasm32`), and cross-target ELF object emitter.
4. **`pkg-config` / MSYS2 / `vcpkg`**: Native C FFI library resolution (`x64-mingw-dynamic`, `x64-windows`, `vcpkg_installed/<triplet>/`) and Windows DLL bundling.
5. **Pas2JS (`pas2js`)**: Free Pascal to modular JavaScript compiler.
6. **Cross-Compilation Toolchains**: `zig cc` (`ZIG_EXE`), `clang + ld.lld`, and `docker` / `podman` (`DOCKER_EXE`).
7. **Optional SMT Solvers (`z3` / `cvc5`)**: Formal verification engines for `delsafec verify`.

### `delsafec fix [file.dels | dir] [--dry-run]`
Re-runs compiler syntax, type, and borrow analysis and automatically applies `MachineApplicable` fixes — always preview with `--dry-run` first:
```bash
# 1. Preview proposed diffs without modifying any files
delsafec fix src/ --dry-run

# 2. Apply safe fixes in place (single file or recursive directory)
delsafec fix src/main.dels
delsafec fix src/
```
Covers `E0000` (`!=` → `<>`), `E0381` (`:= Default(...)`), `E0382` (`borrow`), `E0384` (`let` → `var` / `borrow` → `mut borrow`), `E0308` (`CStrToString` / `StringAsCStr`), auto-imports across all 23 `std/` modules, and Phase 89 migrations (`pub`, `priv`, `@derive`, `match ... with`, `when`, `cdecl`, `: Type`).

### `delsafec --explain <CODE | list>`, `--max-errors=N`, & `--no-color`
Prints a plain-English explanation, minimal broken example, and fix for any compiler diagnostic code:
```bash
delsafec --explain list      # list every documented error code
delsafec --explain E0381     # definite initialization error
delsafec --explain E0428     # case-only identifier collision (FPC parity)
delsafec --explain E0960     # non-C-ABI type crossing an extern c boundary
delsafec build --max-errors=5 --no-color
```
- `--max-errors=N`: Maximum diagnostics reported per compilation pass (default: `20`).
- `--no-color`: Disables ANSI terminal colors (also honors `NO_COLOR=1`).

### `delsafec lsp` (or `--lsp`)
Starts the built-in **Language Server Protocol (LSP)** server, providing completions, hover docs, cross-module go-to-definition (`F12`), cross-file and local-scoped references (`Shift+F12`), inlay hints (inferred variable types and `borrow`/`take`/`mut borrow` parameter cues), signature help (`(`, `,`), full-document semantic tokens, workspace symbols (`Ctrl+T`), Document Outline (`textDocument/documentSymbol`), safe rename (`F2`), formatting (`Shift+Alt+F`), IDE quick-fixes (`textDocument/codeAction`), and real-time `@cfg`-aware diagnostics for VS Code and compatible editors.

### `delsafec --emit-json-diag`
Runs the compiler emitting structured JSON diagnostics (`schema_version: "2.0"`) with multi-span annotations, notes, help text, and `MachineApplicable` edits designed for AI agents and IDE tooling (`--max-errors=N` supported):
```bash
delsafec build --emit-json-diag
```

### `delsafec --check-only`
Legacy single-file alias that skips codegen and binary linking. Prefer **`delsafec check [file|dir]`** for new workflows (it also handles directories and `delsafe.json` projects):
```bash
delsafec src/main.dels --check-only
```

### `delsafec fmt [file | folder] [--check]`
Official canonical code formatter enforcing DelSafe style:
- Canonical 4-space indentation per scope level.
- Standardized spacing around operators (`:=`, `:`, `,`, `;`, `=`, `<`, `>`, `+`, `-`).
- Lossless preservation of string literals, line comments (`//`), and block comments (`/* ... */`).
- Consistent alignment across `module`, `type`, `var`, and `begin ... end` blocks.
- Supports `--check` mode for CI/CD (exits with code 1 on formatting drift).

```bash
# Format a specific file
delsafec fmt src/main.dels

# Format all .dels files recursively
delsafec fmt src/

# Check formatting without writing (CI/CD)
delsafec fmt src/ --check
```

### `delsafec --dump-tokens` and `delsafec --dump-ast`
Prints the lexer token stream or parsed Abstract Syntax Tree (AST) for debugging compiler behavior or studying how DelSafe parses a file:
```bash
delsafec src/main.dels --dump-tokens
delsafec src/main.dels --dump-ast
```

---

## 6. Structured Concurrency & Async/Await (`Task<T>`)

Since **Phase 31**, DelSafe supports native structured concurrency and lightweight cooperative tasks (`Task<T>`):

### Syntax & Primitives:
- `async function Name(params) return Type`: Declares an asynchronous function whose return value is wrapped in `Task<Type>`.
- `await <expr>`: Awaits task completion and safely extracts its resolved value.
- `spawn <expr>`: Dispatches an async task, returning a `Task<T>` handle.
- `Task<T>`: Built-in generic task handle (`specialize TDelSafeTask<T>` in Pascal / `DelSafeTask` in C99).

### DelSafe Example:
```delsafe
module async_demo;

async function ComputeStep(n: Int32) return Int32 is
begin
    if n <= 1 then
        return 1;
    end if;
    return n * (n - 1);
end ComputeStep;

program Main;
var
    t1: Task<Int32>;
    outcome: Int32;
begin
    // Dispatch asynchronous execution
    t1 := spawn ComputeStep(5);

    // Await result cooperatively
    outcome := await t1;
    PrintLn("Result: " + IntToStr(outcome));
end async_demo.
```

### Full Multi-Backend Support:
Async tasks run across all compiler backends:
- **Free Pascal**: Native execution (`--target=pascal`).
- **C99 (GCC & Clang)**: Compact native executables (`--target=c`).
- **WebAssembly**: Standalone `.wasm` modules (`--target=wasm`).
- **JavaScript (Pas2JS)**: Browser and NodeJS execution (`--target=js`).

---

## 7. Canonical Documentation Generator (`delsafec doc`)

Since **Phase 32**, DelSafe includes a built-in documentation generator (`delsafec doc`) that parses `.dels` modules, extracts doc comments (`///`), contracts (`require` / `ensure`), ownership modes (`borrow`, `mut borrow`, `take`), and runs doctests automatically.

### Commands & Options:
```bash
# Generate static HTML documentation for the whole project in docs/api/
delsafec doc

# Generate docs for a specific file
delsafec doc src/math_lib.dels

# Custom output directory
delsafec doc --out-dir=public/api

# Export Markdown documentation for Git repositories
delsafec doc --format=md
delsafec doc --format=all

# Open generated site in the default browser
delsafec doc --open

# Extract and run all embedded code examples (Doctests)
delsafec doc --test
```

### Writing Doc Comments (`///`):
```delsafe
/// Numerical and vector computation module.
module math_lib;

/// Creates a 2D vector with non-negative coordinates.
/// @param x Horizontal X component
/// @param y Vertical Y component
/// @return New Vector2D value
///
/// ```delsafe
/// var v: Vector2D := CreateVector(3.0, 4.0);
/// Assert(v.x > 0.0);
/// ```
function CreateVector(x, y: Float64) return Vector2D is
contract
    require
        x >= 0.0;
        y >= 0.0;
    ensure
        result.x >= 0.0;
var
    v: Vector2D;
begin
    v.x := x;
    v.y := y;
    return v;
end CreateVector;
```

### Generated Features:
1. **Responsive Static HTML Site**:
   - `index.html`: Overview dashboard with module index and dependency metrics.
   - `<Module>.html`: Detailed reference page with sidebar, records, enums, traits, and functions.
   - `style.css`: Clean dark/light theme inspired by Rustdoc and VitePress.
   - `search.js`: Instant client-side search index (`Ctrl+K`).
2. **Markdown Export (`API.md`)**:
   - Summary tables, formal contracts, and formatted code blocks ready for GitHub/GitLab.
3. **Automated Doctest Runner (`--test`)**:
   - Extracts embedded code fences containing assertions (`Assert`) and compiles/executes them in isolation so doc examples never rot.
