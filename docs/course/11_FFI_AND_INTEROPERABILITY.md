# Chapter 11: Foreign Function Interface (FFI) & Zero-Boilerplate Interoperability

> **In Simple Words:** **FFI** lets your DelSafe code call battle-tested C libraries (like SQLite, curl, or SDL) and Object Pascal units directly — and lets C/Pascal programs call your DelSafe libraries back! Notice the ABI guarantee: compiler-managed types (`String`, `map[...]`, closures) stay inside DelSafe (`E0960`), while FFI boundaries speak rock-solid **Tier 1 C-ABI** types (`Int32`, `CStr`, `@repr(C)`/`packed` records, `Span<T>`).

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
   │  • export extern c (emit-hdr)  │       │  • emit pascal --unit          │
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

## 🌟 Level 1: Direct Header / Unit Imports (`import c` / `import pascal`) + Explicit Signatures

DelSafe simplifies linking external headers and Pascal units with minimal ceremony:

### How it Works:
1. You write `import c "<header.h>";` (or `import link "<lib>";`) to include C headers and link libraries.
2. You write `import pascal UnitName;` to add Free Pascal / Delphi units to `uses`.
3. Foreign routines are declared with explicit typed **`extern c` / `extern pascal`** signatures (`E0425` is raised if an undeclared foreign symbol is called — there is no silent untyped fallback).

### Step-by-Step Practical Example:

Create `interop_auto.dels`:

```delsafe
module interop_auto;

// 1. Import Free Pascal and C99 units/headers
import pascal SysUtils;
import c "<math.h>";

// 2. Declare exact typed FFI signatures (strictly type-checked; no silent fallback)
extern pascal function GetTickCount64() return UInt64;
extern c function sin(x: Float64) return Float64;
extern c function sqrt(x: Float64) return Float64;

program Main;
var
    start_ticks: UInt64;
    angle: Float64;
    sin_result: Float64;
    hypotenuse: Float64;
begin
    PrintLn("=== C99 & PASCAL INTEROP DEMO ===");

    // Step 1: Call Free Pascal's GetTickCount64():
    start_ticks := GetTickCount64();
    PrintLn("System uptime ticks: " + IntToStr(Int32(start_ticks)));

    // Step 2: Call C99 <math.h> trigonometry directly:
    angle := 0.785398; // ~45 degrees
    sin_result := sin(angle);
    PrintLn("C sin(45 deg) = " + FloatToStr(sin_result));

    // Step 3: Call C99 <math.h> sqrt directly:
    hypotenuse := sqrt(9.0 + 16.0); // sqrt(25) = 5.0
    PrintLn("C sqrt(3^2 + 4^2) = " + FloatToStr(hypotenuse));

    PrintLn("\nSuccess: C and Pascal called with typed zero-overhead ABI!");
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

// Case A: Standard C runtime (portable: msvcrt on Windows, libc on Linux/macOS)
extern c function puts(s: CStr) return CInt;

// Case B: Dynamic shared library (.dll / .so / .dylib)
extern c "sqlite3" function sqlite3_libversion() return CStr;
extern c "raylib" procedure InitWindow(width, height: CInt; title: CStr);
```

### 2. Calling Conventions: `extern c` (default) vs `stdcall`

DelSafe unifies all C-ABI declarations, function pointers, callbacks, and exports under **`extern c`** (retiring legacy `cdecl` syntax in DelSafe source; Free Pascal still emits `cdecl;` internally where required). For Windows Win32 APIs, specify `stdcall` (on exports, `export stdcall` emits `DELSAFE_STDCALL` in C headers/sources and `stdcall` on Windows / `cdecl` elsewhere in FPC):

```delsafe
extern c "kernel32" stdcall function GetCurrentProcessId() return UInt32;

export stdcall function StdSum(a: Int32; b: Int32) return Int32 is
begin
    return a + b;
end StdSum;
```

### 3. Safe `CStr` vs. `String` Ownership Boundaries

DelSafe strictly separates borrowed C strings (`CStr`, mapped to `const char*` / `PChar`) from managed, RAII-owned `String` values. Implicitly assigning or returning a `CStr` into a `String` raises compile error **`E0308`**. Instead, cross the boundary explicitly (available in hosted mode):
- **`StringAsCStr(borrow s)`**: Yields a temporary borrowed `CStr` pointing to `s`'s null-terminated buffer without heap allocation.
- **`CStrToString(cs)`**: Copies a null-terminated `CStr` into a fresh owned DelSafe `String` (`nil` safely becomes `""`).

```delsafe
var rawVer: CStr := sqlite3_libversion();
var verStr: String := CStrToString(rawVer); // Fresh owned copy
puts(StringAsCStr(borrow verStr));          // Zero-copy borrowed view to C
```

### 4. `@repr(C)` Layout, C Variadics (`...`), `@link_name`, & Static Archives (`.a`/`.lib`)

- **C Struct Layout (`@repr(C)` / `@repr(C, packed)`):** Guarantees C-compatible field alignment and padding across both C99 and Free Pascal (`{$PUSH}{$PACKRECORDS C}` / `packed record`):
  ```delsafe
  type
      @repr(C)
      CAlignedHeader = record
          tag: UInt8;
          val: UInt32; // C natural padding (8 bytes total)
      end record;

      @repr(C, packed)
      CPackedPacket = record
          tag: UInt8;
          val: UInt32; // Byte-packed (5 bytes total)
      end record;
  ```
- **C Variadic Declarations (`...`):** Declare variadic `extern c` functions using trailing `...` (at least one fixed parameter is required; non-`extern c` variadic functions raise `E0308` and missing fixed args raise `E0061`):
  ```delsafe
  @link_name("sprintf")
  extern c function c_sprintf(buf: ^CChar; fmt: CStr; ...) return CInt;
  ```
  DelSafe emits `, ...` in C99 and `cdecl; varargs;` with portable CRT linkage (`'msvcrt'` on Windows / `'c'` on POSIX) in Free Pascal.
- **Symbol Aliasing (`@link_name("c_symbol")`):** Expose an idiomatic DelSafe name while binding to an exact C/linker symbol on both `extern c` imports (`__asm__` in C99, `external ... name` in FPC) and `export` definitions (`__asm__` in C99, `public name` / `exports` in FPC, and Mach-O `_` prefixing automatically handled on macOS).
- **Static Archive Linking (`.a` / `.lib`):** Link static native archives directly with `import link "path/to/libtiny.a";` and `extern c "libtiny.a" ...;` (permitted even in `--freestanding` mode; resolved relative to the source file, CWD, or project root via `{$LINKLIB ...}` + `-Fl` in FPC and direct archive path arguments without `-l` or `pkg-config` in GCC/Clang).

---

## 📊 Type Mapping Reference: DelSafe to C99

When interfacing with C, types map directly according to the C ABI without conversion overhead:

| DelSafe Type | C99 Native Type | Notes |
| :--- | :--- | :--- |
| `CChar` | `char` | Platform C character (`ShortInt` in FPC) |
| `CShort` | `short` | Platform C short signed integer (`SmallInt` in FPC) |
| `CInt` / `CUInt` | `int` / `unsigned int` | Native C `int` / `unsigned int` (`LongInt` / `LongWord` in FPC) |
| `CLong` / `CULong` | `long` / `unsigned long` | Target-ABI `long`: 4 bytes on Windows LLP64, 8 bytes on Linux/macOS LP64 (`TDelSafeCLong`/`TDelSafeCULong`) |
| `Int8` / `UInt8` (`Byte`) | `int8_t` / `uint8_t` | Exact 8-bit signed/unsigned integer |
| `Int16` / `UInt16` (`Word`) | `int16_t` / `uint16_t` | Exact 16-bit signed/unsigned integer |
| `Int32` / `UInt32` | `int32_t` / `uint32_t` | Exact 32-bit signed/unsigned integer |
| `Int64` / `UInt64` | `int64_t` / `uint64_t` | Exact 64-bit signed/unsigned integer |
| `Float32` / `Float64` | `float` / `double` | 32-bit / 64-bit IEEE 754 floating point |
| `Bool` | `bool` | C99 `_Bool` / `bool` |
| `String` | `const char*` / `PChar` | Managed UTF-8 string (use `StringAsCStr` / `CStrToString` at C boundaries) |
| `CStr` | `const char*` / `PChar` | Borrowed FFI/freestanding C-string pointer (0-based indexing; never implicitly converts to `String`) |
| `USize` / `ISize` | `uintptr_t` / `intptr_t` (`size_t` in headers) | Pointer-sized unsigned/signed integers (`PtrUInt` / `PtrInt` in FPC) |
| `^T` / `Pointer` | `T*` / `void*` | Typed and untyped raw pointers (`unsafe` boundary for deref/casts) |
| `@repr(C)` `record` | `struct { ... }` | Standard C struct alignment (`{$PACKRECORDS C}` in FPC) |
| `@repr(C, packed)` / `packed record` | `struct { ... } __attribute__((packed))` | Unpadded ABI layout (`packed record` in FPC) |
| `union` / `packed union` | `union { ... }` | Overlapping ABI layout (`case Integer of` in FPC; field reads gated by `unsafe`) |
| `extern c function(...) return T` | `T (*)(...)` | Zero-overhead C-ABI function pointer callback (no closure heap thunk) |
| `Span<T>` / `Slice<T>` | `DelSafeSpan_<T>` (`{ T* ptr; size_t len; }`) | Non-owning contiguous view ABI-compatible across both backends |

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

## 🏛️ Level 3: Interoperating with Object Pascal Units & Classes (`import pascal`, `extern pascal class`)

If you have existing Free Pascal units, Lazarus classes, or BlaiseVue components, import them (optionally with `as Alias`) and declare typed external routines or classes (`extern pascal class`). Always guard Pascal-only FFI with `@cfg(target = "pascal")` in cross-backend code (`E0701` otherwise):

```delsafe
module custom_pascal;

@cfg(target = "pascal")
import pascal SysUtils as PasSys;

@cfg(target = "pascal")
extern pascal function FormatDateTime(fmt: String; dt: Float64) return String;

@cfg(target = "pascal")
extern pascal class TStringList from "Classes"
    function Create() return Self;
    procedure Add(borrow line: String);
    function Count() return Int32;
    procedure Free();
end class;
```

---

## 📤 Level 4: Exporting DelSafe to C, C++, Python & Rust (`emit-header`)

Interoperability in DelSafe is **bidirectional**. You can write high-performance, memory-safe algorithms in DelSafe and export them to external ecosystems:

### Step 1: Write your DelSafe library with `export extern c`, `@repr(C)`, `@link_name`

Create `algorithms.dels`:

```delsafe
module algorithms;

interface

const
    ALGO_VERSION: Int32 = 2;

type
    @repr(C)
    DigestChunk = record
        bytes: array[4] of UInt8;
        tag: UInt32;
    end record;

    BinaryOp = extern c function(Int32, Int32) return Int32;

@link_name("algo_compute_hash")
export extern c function ComputeHash(data: CStr) return UInt32;
export extern c function FastMultiply(op: BinaryOp; a, b: Int32) return Int32;

implementation

@link_name("algo_compute_hash")
export extern c function ComputeHash(data: CStr) return UInt32 is
var
    hash: UInt32;
    i: Int32;
begin
    hash := 5381;
    i := 0;
    while data[i] <> '\0' do
        hash := ((hash * 33) + UInt32(Ord(data[i])));
        i := i + 1;
    end while;
    return hash;
end ComputeHash;

export extern c function FastMultiply(op: BinaryOp; a, b: Int32) return Int32 is
begin
    return op(a, b);
end FastMultiply;

end algorithms.
```

### Step 2: Automatically Generate C Header (`.h`)

Run the DelSafe header generator:

```bash
delsafec emit-header algorithms.dels -o include/algorithms.h
```

`emit-header` generates complete C99/C++ headers with `DELSAFE_API` (`dllexport`/`dllimport`/`visibility`), `DELSAFE_STDCALL`, `DELSAFE_PACKED`, `DELSAFE_ALIGNED(n)`, `DELSAFE_NORETURN`, exported literal `#define` constants, fixed array fields (`uint8_t bytes[4]`), `cfn` function-pointer typedefs/parameters, `DelSafeSpan_<T>` views, `union` declarations, `@link_name` symbol names, `, ...` variadics, and C99-aligned `borrow`/`mut borrow` parameter types:

```c
#ifndef DELSAFE_ALGORITHMS_H
#define DELSAFE_ALGORITHMS_H

#include <stdint.h>
#include <stdbool.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/* DELSAFE_API, DELSAFE_STDCALL, DELSAFE_PACKED, DELSAFE_ALIGNED, DELSAFE_NORETURN macros ... */

#define ALGO_VERSION 2

typedef struct {
    uint8_t bytes[4];
    uint32_t tag;
} DigestChunk;

typedef int32_t (*BinaryOp)(int32_t, int32_t);

DELSAFE_API uint32_t algo_compute_hash(const char* data);
DELSAFE_API int32_t FastMultiply(BinaryOp op, int32_t a, int32_t b);

#ifdef __cplusplus
}
#endif

#endif /* DELSAFE_ALGORITHMS_H */
```

### Step 3: Consuming from C or C++

Now any standard C or C++ application can include `algorithms.h` and link directly with your DelSafe library:

```c
// main.c (C Application consuming DelSafe)
#include <stdio.h>
#include "algorithms.h"

static int32_t my_mul(int32_t x, int32_t y) { return x * y; }

int main(void) {
    uint32_t hash = algo_compute_hash("DelSafe");
    int32_t prod = FastMultiply(my_mul, 6, 7);

    printf("Hash computed by DelSafe (v%d): %u\n", ALGO_VERSION, hash);
    printf("Multiplication: %d\n", prod);
    return 0;
}
```

---

## 🧰 Level 5: Compiler CLI Flags for External Linking

When linking external native libraries, `delsafec` provides familiar GNU/Clang CLI flags:

| Flag | Purpose | Example |
| :--- | :--- | :--- |
| `-l<lib>` | Link with a system/dynamic library or direct static archive (`.a`/`.lib`) | `delsafec app.dels -lsqlite3 -llibtiny.a` |
| `-L<dir>` | Add directory to the library search path | `delsafec app.dels -L./libs -lmylib` |
| `-I<dir>` | Add directory to C header search path | `delsafec app.dels -I./include` |
| `-Fu<dir>` | Add Free Pascal unit search path | `delsafec app.dels -FuC:/lazarus/components` |
| `--c-source <file.c>` | Compile an extra `.c` source file into the final binary | `delsafec app.dels --c-source helper.c` |
| `--shared-lib <file.dll>` | Automatically copy dynamic library to the executable output folder | `delsafec app.dels --shared-lib sqlite3.dll` |
| `--sys-lib=<lib>` | Resolve a C system library via `pkg-config` / `vcpkg` and bundle DLLs | `delsafec app.dels --sys-lib=sqlite3` |
| `--vcpkg-triplet=<t>` | Select `vcpkg` triplet (`x64-mingw-dynamic`, `x64-linux`, etc.) | `delsafec build --vcpkg-triplet=x64-mingw-dynamic` |
| `--fpc-pkg=<pkg>` | Include Free Pascal, Lazarus `.lpk`, or Boss package units | `delsafec app.dels --fpc-pkg=horse` |
| `--lpk` / `--pascal-helpers` | Emit installable Lazarus `.lpk` package and Object Pascal UFCS helpers | `delsafec emit pascal unit.dels --unit --lpk --pascal-helpers` |
| `--bundle-dlls` / `--no-bundle-dlls` | Toggle automatic transitive MSYS2/`vcpkg` DLL copying on Windows | `delsafec build --no-bundle-dlls` |

---

## 🧩 Level 6: Native Ecosystem Integration (`pkg-config`, MSYS2, `vcpkg`, `.lpk` & Boss)

DelSafe discovers native C/C++ libraries via **`pkg-config`**, **MSYS2 UCRT64**, and **`vcpkg`** (project-local `vcpkg_installed/<triplet>/` or global `$VCPKG_ROOT`, defaulting to `x64-mingw-dynamic` on Windows/MSYS2), and Free Pascal / Lazarus libraries via **`fppkg`**, **Lazarus `.lpk` XML**, and **Boss (`boss.json`)**:

- **Automatic `extern c "<lib>"` Linking:** When you declare `extern c "sqlite3" ...;`, the compiler queries `pkg-config` (including `<vcpkg_prefix>/lib/pkgconfig` + `-I`/`-L` fallbacks) and, on Windows, bundles transitive MSYS2/`vcpkg` DLLs alongside the binary automatically.
- **Persistent Project Commands:**
  ```bash
  # Install/verify a native C library via MSYS2 pacman + pkg-config and add to delsafe.json ("system_libs")
  delsafec pkg add-sys sqlite3

  # Or manage pinned C dependencies via vcpkg manifest mode (creates/updates vcpkg.json)
  delsafec pkg add-sys raylib --vcpkg --manifest --vcpkg-triplet=x64-mingw-dynamic

  # Install/locate a Free Pascal, Lazarus (.lpk), or Boss package and add to "pascal_packages"
  delsafec pkg add-fpc lazutils
  ```

---

## 🛠️ Level 7: External Assembly (`extern asm`) & Freestanding Kernel Units

For kernels, bootloaders, and hardware drivers without a host OS or C runtime (`--freestanding`), DelSafe links directly to external `.s` assembly routines using `extern asm` and exports ABI-stable functions with `export extern c`:

```delsafe
module kernel_entry;

interface

extern asm "boot_halt" procedure BootHalt;
export extern c procedure KernelMain(magic: UInt32);

implementation

export extern c procedure KernelMain(magic: UInt32) is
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

1. **Strings across boundaries (`CStr` vs. `String`):** Use `CStr` and `CInt`/`CLong`/`CChar` in `extern c` signatures; convert explicitly at the boundary with `StringAsCStr(borrow s)` and `CStrToString(cs)` (`E0308` prevents accidental implicit conversion).
2. **Contracts on FFI:** Always attach `contract require` to foreign C functions that have constraints (e.g. non-null, valid bounds, positive numbers).
3. **Memory Ownership & Layout:** Memory allocated by C (e.g. `malloc`) should be freed by C (`free`); memory managed by DelSafe's Borrow Checker is cleaned up automatically by DelSafe. Annotate shared FFI structs with `@repr(C)` or `@repr(C, packed)`.

---

## 🏁 Summary
- **For headers and Pascal units:** Combine `import c "<header.h>"` / `import pascal UnitName` with strict typed `extern c` / `extern pascal` declarations (`E0425` catches undeclared foreign calls), or generate binding units automatically with `delsafec bindgen`.
- **For native C libraries & static archives:** Use `extern c "<lib>"` (with `@link_name`, `...` variadics, `@repr(C)`, and `import link "libfoo.a"` for `.a`/`.lib` static archives).
- **For safety:** Protect foreign C routines with DelSafe `contract require` and explicit `CStrToString` / `StringAsCStr` conversions.
- **For exporting:** Use `export extern c` / `export stdcall` (`@link_name` optional) and generate complete C99/C++ headers with `delsafec emit-header`.
- **ABI Tiers & FFI Boundary Guards (`E0960`):** DelSafe refuses compiler-internal managed types (`map[...]`, capturing closures, `Task<T>`, `Channel<T>`, `Box<T>`, dynamic `array of T`) in `export extern c`/`extern c` signatures (`E0960`) so C callers rely only on stable C-ABI types. See the full [ABI & Stability Policy](../technical/ABI_AND_STABILITY.md).

---

## ⚙️ Automated Binding Generation (`delsafec bindgen`) & Hands-On Exercise

Instead of transcribing large `.h` headers or `.pas` unit interfaces by hand, use `delsafec bindgen` to generate typed DelSafe modules automatically:

```bash
# C header -> DelSafe unit (uses host clang AST JSON):
delsafec bindgen include/mylib.h --lib=libmylib.a --module=mylib_bindings -Iinclude -o mylib_bindings.dels

# Free Pascal unit -> DelSafe wrapper unit (--pascal optional for .pas/.pp/.inc):
delsafec bindgen --pascal PasDemo.pas --module=pasdemo_bindings -o pasdemo_bindings.dels
```

- **C Headers:** Emits `#define` literal constants, enums, `@repr(C)` / `@repr(C, packed)` records, fixed-size arrays, unions, opaque handle stubs, `extern c` function-pointer aliases, variadic `...` declarations, `import link`, and `extern c` prototypes compatible with both `--target=pascal` and `--target=c`.
- **Pascal Units:** Emits `import pascal <Unit>` and `extern pascal` routines mapping `const`/`var` parameters to `borrow`/`mut borrow` and `PChar` to `CStr`.

**Exercise:** Export a tiny `export extern c function AddI32(a, b: Int32) return Int32` in a unit, run `delsafec emit-header` on it, and inspect the generated `.h` file!

➡️ **Next:** **[Chapter 12: Modules, Multi-File Projects & Package Management](12_MODULES_PACKAGES_AND_DEPENDENCIES.md)**
