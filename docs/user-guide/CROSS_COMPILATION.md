# Cross-Compilation Guide (`Windows -> Linux x86_64 / aarch64`)

DelSafe supports first-class cross-compilation so you can build production **Linux `x86_64`**, **Linux `aarch64` (ARM64)**, and **macOS** binaries directly from a Windows or Linux host via C99 cross-compilers (`zig cc`, Clang + sysroot/LLD, or Docker/Podman).

---

## Quick Start

```powershell
# Verify detected native & cross toolchains
delsafec --doctor

# Build a static musl binary for Linux x86_64 inside a delsafe.json project (VPS / containers)
delsafec build --os=linux --arch=x86_64 --libc=musl --static

# Build a standalone .dels file directly for Linux ARM64 (Oracle Cloud Ampere / Raspberry Pi / AWS Graviton)
delsafec src/main.dels --target-triple=aarch64-linux-gnu

# Emit a freestanding bare-metal ELF object (.o) via built-in Clang + LLD
delsafec src/kernel.dels --os=linux --arch=aarch64 --freestanding -o build/kernel.o
```

> When a foreign target (`--os`, `--arch`, or `--target-triple`) is selected without an explicit `--target=pascal`, `delsafec` automatically selects `--target=c` and isolates incremental build caches under target-specific keys.

---

## Recommended Setup (`zig cc`)

On Windows, MSYS2 (`ucrt64`) ships native GCC and Clang (`x86_64-w64-mingw32`) plus bare-metal embedded toolchains (`arm-none-eabi`, `riscv64-unknown-elf`), **without a Linux `glibc` or `musl` sysroot**.

Installing **Zig** gives `delsafec` an all-in-one zero-sysroot C99 cross-compiler (`zig cc`), bundling LLVM Clang, LLD, CRT objects, and Linux `musl`/`glibc` headers while DelSafe continues generating standard C99 code:

```powershell
# Windows (recommended)
winget install zig.zig
# or: scoop install zig

# Verify in a fresh terminal after PATH refreshes (or set $env:ZIG_EXE = "C:\path\to\zig.exe")
delsafec --doctor
```

- **macOS:** `brew install zig`
- **Linux:** install `zig` from your distribution repository or [ziglang.org/download](https://ziglang.org/download/) (or set `ZIG_EXE`).

Sample `delsafec --doctor` diagnostics when configured:

```text
[INFO] Cross-Compilation Toolchains (--os / --arch / --target-triple):
     zig cc  : zig.exe (0.14.x — ready for zero-sysroot Linux cross-builds)
     clang+lld: C:\msys64\ucrt64\bin\clang.exe + C:\msys64\ucrt64\bin\ld.lld.exe (requires --sysroot or --freestanding)
     docker  : not found
```

---

## CLI Options

| Flag | Values / Example | Description |
| :--- | :--- | :--- |
| `--os=<name>` | `linux`, `windows`, `macos` | Target operating system (`darwin` accepted as alias for `macos`). |
| `--arch=<arch>` | `x86_64`, `aarch64` | Target CPU architecture (`amd64` -> `x86_64`, `arm64` -> `aarch64`). |
| `--target-triple=<t>` | `x86_64-linux-musl`, `aarch64-linux-gnu` | Unified target triple (sets OS, arch, and libc together). |
| `--libc=<name>` | `musl`, `gnu` | Linux C library ABI (`musl` is chosen automatically with `--static`). |
| `--sysroot=<dir>` | `C:\sysroots\linux-arm64` | Target sysroot directory when linking with `--cross-tool=clang`. |
| `--cross-tool=<t>` | `auto`, `zig`, `clang`, `docker` | Select cross-compiler driver explicitly. |
| `--static` | *(flag)* | Static linking (selects `musl` automatically on Linux unless `--libc=gnu`). |
| `--docker-image=<img>` | `alpine:3.20`, `gcc:14` | Override container image used with `--cross-tool=docker`. |

---

## Supported Cross-Compiler Drivers (`--cross-tool`)

1. **`zig` (Recommended for zero-sysroot Linux executables):**
   - Install once (`winget install zig.zig`, Scoop `scoop install zig`, or set `ZIG_EXE`).
   - Bundles headers, crt startup objects, and musl/glibc sysroots for `x86_64-linux-musl`, `x86_64-linux-gnu`, `aarch64-linux-musl`, and `aarch64-linux-gnu`.
2. **`clang` (LLVM Clang + `ld.lld`):**
   - Works out-of-the-box for `--freestanding` relocatable ELF objects (`.o`) with zero sysroot.
   - For hosted executables (`main` + libc/sockets), pass `--sysroot=<dir>` pointing to the target sysroot.
3. **`docker` (Containerized Linux builds):**
   - Runs the container image (`alpine:3.20` for `musl`, `gcc:14` for `gnu`) with `--platform linux/amd64` or `--platform linux/arm64` and mounts the common project directory to `/work`.
   - You can override the binary path via `DOCKER_EXE` (supports Docker and Podman).
   - **Native C library note (`libcurl`, `sqlite3`, `openssl`):** For projects using external Linux system libraries (such as `std/http` with `libcurl`), use `--cross-tool=docker` with a container image that provides those `-dev` packages or supply a matching target directory via `--sysroot=<dir>`.

---

## Output Naming & Foreign Execution Safety

- **Target-OS Output Extensions:** Unless `-o <path>` or an explicit `delsafe.json` `"output"` is provided, `delsafec` automatically formats the binary extension to match the **target OS**:
  - `linux` / `macos` executables: extensionless (e.g. `bin/main`, stripping `.exe` or `.dels`)
  - `windows` executables: `.exe`
  - Shared libraries (`--lib` / `"type": "cdylib"`): `.dll` (Windows), `.dylib` (macOS), `lib<name>.so` (Linux)
  - Freestanding cross C builds (`--freestanding`): `.o` ELF relocatable object
- **Safe `delsafec run` Behavior:** Running `delsafec run --os=linux ...` from a Windows host compiles the cross-targeted binary normally and prints a clear warning skipping local execution so Windows will not try to launch an ELF binary.

---

## Project Manifest Configuration (`delsafe.json`)

You can set defaults either at top-level / `"cross"` or per entry in `"targets"`:

```json
{
  "name": "zephyr_api",
  "version": "1.0.0",
  "entry": "src/main.dels",
  "cross": {
    "os": "linux",
    "arch": "x86_64",
    "libc": "musl",
    "static": true,
    "tool": "auto"
  },
  "targets": [
    {
      "name": "linux_amd64",
      "entry": "src/main.dels",
      "target": "c",
      "os": "linux",
      "arch": "x86_64",
      "libc": "musl",
      "static": true,
      "output": "bin/zephyr_api-linux-x86_64"
    },
    {
      "name": "linux_arm64",
      "entry": "src/main.dels",
      "target": "c",
      "target_triple": "aarch64-linux-gnu",
      "output": "bin/zephyr_api-linux-aarch64"
    }
  ]
}
```

---

## Conditional Compilation (`@cfg`)

Target OS and architecture predicates update automatically during cross-compilation (including `delsafec emit`):

- OS predicates: `@cfg(linux)`, `@cfg(windows)`, `@cfg(macos)` / `@cfg(darwin)`, `@cfg(os = "linux")`, `@cfg(target_os = "macos")`
- Architecture predicates: `@cfg(x86_64)` / `@cfg(amd64)`, `@cfg(aarch64)` / `@cfg(arm64)`, `@cfg(arch = "aarch64")`, `@cfg(target_arch = "x86_64")`
- Negations: `@cfg(not(windows))`, `@cfg(not(arch = "aarch64"))`
