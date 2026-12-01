# Chapter 11: Foreign Function Interface (FFI) & Zero-Boilerplate Interoperability

> **"DelSafe is not an isolated island. It is a modern bridge."**

One of the greatest pitfalls of new systems programming languages is the **"Rewrite Trap"** — forcing teams to rewrite millions of lines of proven C libraries, operating system APIs, and Pascal components from scratch.

DelSafe takes the opposite approach. Interoperability is the **crown jewel of the language**. DelSafe provides **seamless, bidirectional, zero-cost integration** with both the vast C99/C++ ecosystem and the rich Free Pascal / Delphi landscape.

---

## 🗺️ The Dual-Bridge Architecture

DelSafe features a unified compilation architecture that allows simultaneous communication with C and Pascal:

```
                  ┌──────────────────────────────────────────────┐
                  │           DelSafe Source Code (.dels)         │
                  │   (Type-safe, Borrow-checked, Contracts)     │
                  └──────────────────────┬───────────────────────┘
                                         │
                    ┌────────────────────┴───────────────────┐
                    ▼                                        ▼
   ┌────────────────────────────────┐       ┌────────────────────────────────┐
   │     C99 / C++ Native Bridge    │       │   Object Pascal (FPC) Bridge   │
   │  • import c "<header.h>"       │       │  • import pascal UnitName      │
   │  • extern c "lib" function     │       │  • extern pascal function      │
   │  • export cdecl (emit-header)  │       │  • emit pascal --unit          │
   └────────────────────────────────┘       └────────────────────────────────┘
                    │                                        │
                    ▼                                        ▼
   ┌────────────────────────────────┐       ┌────────────────────────────────┐
   │   GCC / Clang Native Binary    │       │    Free Pascal Native Binary   │
   │   (Linux / macOS / Windows)    │       │     (GUI, Lazarus, Services)   │
   └────────────────────────────────┘       └────────────────────────────────┘
```

In this chapter, you will learn the 5 levels of DelSafe interoperability, step-by-step.

---

## 🌟 Level 1: Zero-Boilerplate Auto-Import (No `extern` Required!)

In most systems languages, calling an external function requires manually copying C signatures, creating tedious header bindings, and maintaining fragile binding wrappers.

In DelSafe, **standard libraries are auto-imported with zero boilerplate**.

### How it Works:
1. You write `import c "<header.h>";` for C standard library headers.
2. You write `import pascal UnitName;` for Free Pascal / Delphi standard units.
3. The DelSafe compiler **automatically resolves the symbol names, arguments, return types, and linkage** — with **ZERO manual `extern` declarations**!

### Step-by-Step Practical Example:

Create `interop_auto.dels`:

```delsafe
module interop_auto;

// 1. Auto-import Free Pascal standard units
import pascal SysUtils;
import pascal DateUtils;

// 2. Auto-import C99 standard library headers
import c "<math.h>";
import c "<stdio.h>";

program Main;
var
    start_ticks: UInt64;
    angle: Float64;
    sin_result: Float64;
    hypotenuse: Float64;
begin
    PrintLn("=== ZERO-BOILERPLATE INTEROP DEMO ===");

    // Step 1: Call Free Pascal's SysUtils.GetTickCount64() directly:
    start_ticks := GetTickCount64();
    PrintLn("System uptime ticks: " + IntToStr(Int32(start_ticks)));

    // Step 2: Call C99 <math.h> trigonometry directly:
    angle := 0.785398; // ~45 degrees
    sin_result := sin(angle);
    PrintLn("C sin(45 deg) = " + FloatToStr(sin_result));

    // Step 3: Call C99 <math.h> sqrt directly:
    hypotenuse := sqrt(9.0 + 16.0); // sqrt(25) = 5.0
    PrintLn("C sqrt(3^2 + 4^2) = " + FloatToStr(hypotenuse));

    PrintLn("\nSuccess: C and Pascal called with zero manual binding lines!");
end interop_auto.
```

### Compiling and Running:
```bash
# Compile and run with Free Pascal backend:
delsafec interop_auto.dels -o bin/interop_pas.exe
./bin/interop_pas.exe

# Compile and run with GCC C99 backend:
delsafec interop_auto.dels --target=c -o bin/interop_c.exe
./bin/interop_c.exe
```

Output on both targets:
```text
=== ZERO-BOILERPLATE INTEROP DEMO ===
System uptime ticks: 48920114
C sin(45 deg) = 0.707107
C sqrt(3^2 + 4^2) = 5
Success: C and Pascal called with zero manual binding lines!
```

---

## ⚡ Level 2: Explicit C FFI (`extern c`) & Dynamic Libraries

When consuming **custom C libraries, third-party DLLs (`.dll`, `.so`, `.dylib`), operating system APIs, or graphics libraries (Raylib, SQLite3, SDL2)**, you declare them explicitly using `extern c`.

### 1. Anatomy of an `extern c` Declaration

```delsafe
// Format:
// extern c ["optional_library_name"] (function Name(params) return Type; | procedure Name(params);)

// Case A: Standard C runtime (libc / msvcrt)
extern c function puts(s: String) return Int32;

// Case B: Dynamic shared library (.dll / .so)
extern c "sqlite3" function sqlite3_libversion() return String;
extern c "raylib" procedure InitWindow(width, height: Int32; title: String);
```

### 2. Calling Conventions: `cdecl` vs `stdcall`

By default, `extern c` uses the standard **`cdecl`** calling convention. For Windows Win32 APIs, specify `stdcall`:

```delsafe
extern c "kernel32" stdcall function GetCurrentProcessId() return UInt32;
```

---

## 📊 Type Mapping Reference: DelSafe to C99

When interfacing with C, types map directly according to the C ABI without conversion overhead:

| DelSafe Type | C99 Native Type | Notes |
| :--- | :--- | :--- |
| `Int8` | `int8_t` / `signed char` | Exact 8-bit signed integer |
| `Int16` | `int16_t` / `short` | Exact 16-bit signed integer |
| `Int32` | `int32_t` / `int` | Standard 32-bit integer |
| `Int64` | `int64_t` / `long long` | Exact 64-bit signed integer |
| `UInt8` (`Byte`) | `uint8_t` / `unsigned char` | Raw byte / unsigned 8-bit |
| `UInt16` | `uint16_t` / `unsigned short` | Unsigned 16-bit |
| `UInt32` | `uint32_t` / `unsigned int` | Unsigned 32-bit |
| `UInt64` | `uint64_t` / `unsigned long long` | Unsigned 64-bit |
| `Float32` | `float` | 32-bit single precision |
| `Float64` | `double` | 64-bit double precision |
| `Bool` | `bool` / `int` | Boolean (`1` or `0`) |
| `String` | `const char*` / `PChar` | Null-terminated UTF-8 string pointer (hosted) |
| `CStr` | `const char*` / `PChar` | Freestanding/FFI C-string pointer (0-based indexing) |
| `USize` / `ISize` | `uintptr_t` / `intptr_t` | Pointer-sized unsigned/signed integers (`PtrUInt` / `PtrInt` in FPC) |
| `^T` / `Pointer` | `T*` / `void*` | Typed and untyped raw pointers (`unsafe` boundary for deref/casts) |
| `packed record` | `struct __attribute__((packed))` | Exact hardware/ABI layout (`packed record` in FPC) |
| `Ptr` | `void*` | Raw memory address pointer |

---

## 🛡️ Superpower: Attaching Contracts to Foreign C Functions!

One of the most dangerous aspects of C libraries is that passing invalid arguments (e.g. negative numbers, out-of-bounds indices, null pointers) leads to crashes or memory corruption.

In DelSafe, **you can attach Design-by-Contract (`require`) to foreign C functions**! The DelSafe compiler verifies the pre-condition *before* execution ever enters the C runtime:

```delsafe
module safe_c_contracts;

// Foreign C function wrapped in a contract:
extern c function sqrt(x: Float64) return Float64
contract
    require
        x >= 0.0; // The C function will NEVER receive a negative number!

extern c function puts(s: String) return Int32
contract
    require
        Length(s) > 0; // Guard against empty or null strings

program Main;
var
    val: Float64;
begin
    val := sqrt(144.0); // OK!
    PrintLn("Square root: " + FloatToStr(val));

    // This contract violation will be caught by DelSafe BEFORE touching C:
    // val := sqrt(-25.0); // Contract Violation: Pre-condition 'x >= 0.0' failed!
end safe_c_contracts.
```

---

## 🏛️ Level 3: Interoperating with Object Pascal Units (`extern pascal`)

If you have legacy Pascal code or specialized Free Pascal units without auto-import headers, declare them with `extern pascal`:

```delsafe
module custom_pascal;

// Consuming Pascal functions with native Pascal ABI
extern pascal function FormatDateTime(fmt: String; dt: Float64) return String;

program Main;
var
    formatted: String;
begin
    formatted := FormatDateTime("YYYY-MM-DD", 45000.0);
    PrintLn("Formatted date: " + formatted);
end custom_pascal.
```

---

## 📤 Level 4: Exporting DelSafe to C, C++, Python & Rust (`emit-header`)

Interoperability in DelSafe is **bidirectional**. You can write high-performance, memory-safe algorithms in DelSafe and export them to external ecosystems:

### Step 1: Write your DelSafe library with `export cdecl`

Create `algorithms.dels`:

```delsafe
module algorithms;

interface

export cdecl function ComputeHash(data: String) return UInt32;
export cdecl function FastMultiply(a, b: Int32) return Int32;

implementation

export cdecl function ComputeHash(data: String) return UInt32 is
var
    hash: UInt32;
    i: Int32;
begin
    hash := 5381;
    i := 0;
    while i < Int32(Length(data)) do
        hash := ((hash * 33) + UInt32(Ord(data[i])));
        i := i + 1;
    end while;
    return hash;
end ComputeHash;

export cdecl function FastMultiply(a, b: Int32) return Int32 is
begin
    return a * b;
end FastMultiply;

end algorithms.
```

### Step 2: Automatically Generate C Header (`.h`)

Run the DelSafe header generator:

```bash
delsafec emit-header algorithms.dels -o include/algorithms.h
```

Output:
```text
C header (C99/C++) generated successfully:
  --> include/algorithms.h
```

Inspect `include/algorithms.h`:

```c
#ifndef DELSAFE_ALGORITHMS_H
#define DELSAFE_ALGORITHMS_H

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

#ifdef _WIN32
  #define DELSAFE_EXPORT __declspec(dllexport)
#else
  #define DELSAFE_EXPORT __attribute__((visibility("default")))
#endif

DELSAFE_EXPORT uint32_t ComputeHash(const char* data);
DELSAFE_EXPORT int32_t FastMultiply(int32_t a, int32_t b);

#ifdef __cplusplus
}
#endif

#endif // DELSAFE_ALGORITHMS_H
```

### Step 3: Consuming from C or C++

Now any standard C or C++ application can include `algorithms.h` and link directly with your DelSafe library:

```c
// main.c (C Application consuming DelSafe)
#include <stdio.h>
#include "algorithms.h"

int main() {
    uint32_t hash = ComputeHash("DelSafe");
    int32_t prod = FastMultiply(6, 7);

    printf("Hash computed by DelSafe: %u\n", hash);
    printf("Multiplication: %d\n", prod);
    return 0;
}
```

---

## 🧰 Level 5: Compiler CLI Flags for External Linking

When linking external native libraries, `delsafec` provides familiar GNU/Clang CLI flags:

| Flag | Purpose | Example |
| :--- | :--- | :--- |
| `-l<lib>` | Link with a system or dynamic library | `delsafec app.dels -lsqlite3 -lraylib` |
| `-L<dir>` | Add directory to the library search path | `delsafec app.dels -L./libs -lmylib` |
| `-I<dir>` | Add directory to C header search path | `delsafec app.dels -I./include` |
| `-Fu<dir>` | Add Free Pascal unit search path | `delsafec app.dels -FuC:/lazarus/components` |
| `--c-source <file.c>` | Compile an extra `.c` source file into the final binary | `delsafec app.dels --c-source helper.c` |
| `--shared-lib <file.dll>` | Automatically copy dynamic library to the executable output folder | `delsafec app.dels --shared-lib sqlite3.dll` |
| `--sys-lib=<lib>` | Resolve a C system library via `pkg-config` and bundle MSYS2 DLLs | `delsafec app.dels --sys-lib=sqlite3` |
| `--fpc-pkg=<pkg>` | Include Free Pascal packages (`fppkg` / Lazarus OPM units) | `delsafec app.dels --fpc-pkg=bgrabitmap` |
| `--bundle-dlls` / `--no-bundle-dlls` | Toggle automatic transitive MSYS2 DLL copying on Windows (enabled by default) | `delsafec build --no-bundle-dlls` |

---

## 🧩 Level 6: Native Ecosystem Integration (`pkg-config`, MSYS2 & `fppkg`)

DelSafe automatically discovers native C/C++ libraries via **`pkg-config`** (backed by MSYS2 UCRT64 `pacman` on Windows, or `apt`/`dnf`/`brew` on Linux/macOS) and Free Pascal units via **`fppkg` / Lazarus OPM**:

- **Automatic `extern c "<lib>"` Linking:** When you declare `extern c "sqlite3" ...;`, the compiler queries `pkg-config` for include/library flags and, on Windows, bundles transitive MSYS2 DLLs (such as `libsqlite3-0.dll`) alongside the binary automatically.
- **Persistent Project Commands:**
  ```bash
  # Install/verify a native C library via MSYS2 pacman + pkg-config and add to delsafe.json ("system_libs")
  delsafec pkg add-sys sqlite3

  # Install/locate a Free Pascal package via fppkg / OPM and add to delsafe.json ("pascal_packages")
  delsafec pkg add-fpc lazutils
  ```

---

## 🛠️ Level 7: External Assembly (`extern asm`) & Freestanding Kernel Units

For kernels, bootloaders, and hardware drivers without a host OS or C runtime (`--freestanding`), DelSafe links directly to external `.s` assembly routines using `extern asm` and exports ABI-stable functions with `export cdecl`:

```delsafe
module kernel_entry;

interface

extern asm "boot_halt" procedure BootHalt;
export cdecl procedure KernelMain(magic: UInt32);

implementation

export cdecl procedure KernelMain(magic: UInt32) is
begin
    if magic <> $2BADB002 then
        BootHalt();
    end if;
end KernelMain;

end kernel_entry.
```

Emit standalone bare-metal units for either toolchain:
```bash
delsafec emit pascal src/kernel_entry.dels --unit --freestanding --out-dir=build/pas
delsafec emit c src/kernel_entry.dels --unit --freestanding --out-dir=build/c
```

---

## 💡 FFI Best Practices & Memory Safety Checklist

When bridging between DelSafe and foreign code, follow these three golden rules:

1. **Strings across boundaries:** DelSafe `String` values passed to C `extern c` routines are passed as null-terminated UTF-8 C strings (`const char*`).
2. **Contracts on FFI:** Always attach `contract require` to foreign C functions that have constraints (e.g. non-null, valid bounds, positive numbers).
3. **Memory Ownership:** Memory allocated by C (e.g. via `malloc`) should be freed by C (via `free`); memory managed by DelSafe's Borrow Checker is cleaned up automatically by DelSafe.

---

## 🏁 Summary
- **For standard math/system functions:** Use **Zero-Boilerplate** `import c "<header.h>"` and `import pascal UnitName`.
- **For custom DLLs/libraries:** Declare explicitly with `extern c "libname" function ...`.
- **For safety:** Protect foreign C routines with DelSafe `contract require`.
- **For exporting:** Use `export cdecl` and generate C headers with `delsafec emit-header`.

➡️ **Next:** **[Chapter 12: Modules, Multi-File Projects & Package Management](12_MODULES_PACKAGES_AND_DEPENDENCIES.md)**
