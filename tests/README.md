# DelSafe Test Suite Guide

This directory holds the automated test suite executed by `delsafec test` across both **Free Pascal** (`--target=pascal`) and **C99** (`--target=c`) backends.

---

## Directory Layout

- **`tests/language/`** — End-to-end executable language tests (`*_test.dels`) grouped by subsystem:
  - `concurrency/`, `contracts/`, `control_flow/`, `ffi/`, `memory/`, `modules_traits/`, `stdlib/`, `syntax/`, `types/`.
- **`tests/compile_fail/`** — Negative tests (`*_fail.dels`) that must fail compilation with expected error codes/messages declared via `// expect-error: <code>`.
- **`tests/freestanding/`** — Bare-metal `--unit --freestanding` tests (`*_test.dels` and `*_fail.dels`) executed in memory for Free Pascal and C99 (`.h` + `.c`) without requiring external cross-binutils.
- **`tests/fixtures/`** — Shared helper units imported by tests (e.g. `import fixtures.freestanding_ports_helper;`). Because fixture filenames do not end in `_test.dels` or `_fail.dels`, they are not executed standalone.
- **`tests/tooling/`** — Dedicated inputs for compiler tooling workflows such as `delsafec doc`, formatting, and diagnostics.

---

## Running Tests

```bash
# Run the full test suite across both Free Pascal and C99 (FPC 35/35 | C99 36/36)
delsafec test --target=all

# Run only freestanding unit tests across both backends (FPC 2/2 | C99 3/3)
delsafec test freestanding --target=all

# Run tests on a single backend
delsafec test --target=pascal
delsafec test --target=c

# Filter by substring or run a single test file directly
delsafec test math
delsafec test tests/language/stdlib/math_suite_test.dels
```

---

## Supported Test Directives (`// ...`)

Compile-fail and freestanding unit tests use single-line comment directives at the top of the `.dels` file:

| Directive | Scope | Purpose |
| :--- | :--- | :--- |
| `// target: pascal \| c` | `freestanding/` | Restricts the test to a single backend; skipped cleanly on the other backend without failing. |
| `// expect-error: <substring>` | `compile_fail/`, `freestanding/` | Asserts that compilation/emission fails and the error message contains `<substring>` (case-insensitive, e.g., `E0950`, `E0951`, `E0312`). |
| `// expect-emit-pascal: <substring>` | `freestanding/` | Asserts that the emitted `.pas` freestanding unit contains `<substring>`. |
| `// forbid-emit-pascal: <substring>` | `freestanding/` | Asserts that the emitted `.pas` freestanding unit does **not** contain `<substring>`. |
| `// expect-emit-c: <substring>` | `freestanding/` | Asserts that the emitted `.c` freestanding unit contains `<substring>`. |
| `// forbid-emit-c: <substring>` | `freestanding/` | Asserts that the emitted `.c` freestanding unit does **not** contain `<substring>`. |
| `// expect-header-c: <substring>` | `freestanding/` | Asserts that the emitted `.h` freestanding C99 header contains `<substring>`. |
| `// forbid-header-c: <substring>` | `freestanding/` | Asserts that the emitted `.h` freestanding C99 header does **not** contain `<substring>`. |

---

## Minimal Test Templates

### Compile-Fail Test (`tests/compile_fail/<name>_fail.dels`)

```delsafe
// expect-error: E0312
module my_unsafe_fail;

program Main;
var
    p: ^UInt8;
begin
    p := PtrFromAddr<UInt8>($B8000);
end my_unsafe_fail.
```

### Freestanding Unit Test (`tests/freestanding/<name>_test.dels`)

```delsafe
// expect-emit-pascal: unit my_driver_test;
// forbid-emit-pascal: SysUtils
// expect-emit-c: #include "my_driver_test.h"
// expect-header-c: #include <stdint.h>
// forbid-header-c: #include <stdio.h>
module my_driver_test;

interface

export cdecl procedure DriverInit;

implementation

export cdecl procedure DriverInit is
begin
    asm
        nop
    end asm;
end DriverInit;

end my_driver_test.
```
