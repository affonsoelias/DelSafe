# AI Mode & JSON Diagnostics (`--emit-json-diagnostics`)

The official DelSafe compiler was designed from day one for seamless collaboration between **Humans** and **AI Coding Agents**.

When invoked with `--emit-json-diag` (or `--emit-json-diagnostics`), the compiler suppresses visual banners and outputs a standardized JSON payload to `stdout`.

---

## 1. JSON Diagnostic Schema

```json
{
  "schema_version": "1.0",
  "diagnostics": [
    {
      "severity": "Error",
      "code": "E0382",
      "file": "path/to/file.dels",
      "range": {
        "start": { "line": 25, "col": 12 },
        "end": { "line": 25, "col": 17 }
      },
      "message": "Use of moved value: \"my_buffer\"",
      "context": {
        "moved_at": {
          "line": 24,
          "col": 19,
          "note": "Value was moved earlier via \"take\""
        }
      },
      "suggested_fix": {
        "strategy": "borrow_instead_of_move",
        "description": "Change call-site modifier to \"borrow\" if ownership transfer is not required.",
        "replacement": "borrow"
      }
    }
  ]
}
```

---

## 2. Payload Fields

| Field | Type | Description |
|:---|:---|:---|
| `schema_version` | String | Schema protocol version (currently `"1.0"`). |
| `severity` | String | Diagnostic level: `"Error"`, `"Warning"`, or `"Info"`. |
| `code` | String | Standardized error code (e.g., `E0382` ownership, `E0308` type mismatch, `E0004` non-exhaustive match). |
| `file` | String | Absolute or relative path of the analyzed source file. |
| `range` | Object | Exact source span (`start` and `end` with `line` and `col`). |
| `message` | String | Human-readable error message. |
| `context` | Object (Optional) | Extra trace information (e.g., where a value was previously moved). |
| `suggested_fix` | Object (Optional) | Machine-applicable fix suggestion for AI agents and IDEs. |

---

## 3. Standardized Error Code Reference

- **`E0000`:** Lexical Error (unterminated string literal, invalid character).
- **`E0001`:** Syntax Error (unexpected token, mismatched `end <construct>`).
- **`E0002`:** Invalid executable block name (entry block must be `program Main;`).
- **`E0004`:** Non-exhaustive `match` (missing variant coverage for an `enum`, `Result`, or `Option`).
- **`E0005`:** Module name mismatch (`module <Name>;` does not match filename `<Name>.dels`).
- **`E0061`:** Wrong number of arguments in function, constructor, or variadic `extern c` call (at least one fixed parameter is required).
- **`E0301`:** Compile-time division by zero.
- **`E0308`:** Type mismatch in assignment, comparison, return expression, implicit `CStr -> String` conversion (use `CStrToString`), invalid `union` field/constructor usage, or variadic marker `...` on a non-`extern c` function.
- **`E0309`:** Constant array index out of bounds.
- **`E0310`:** Loop control statement (`break` / `continue`) used outside a loop.
- **`E0312`:** Unsafe low-level operation (`ptr^`, `ptr[i]`, `PtrFromAddr<T>(addr)`, `VolatileRead`/`VolatileWrite`, `SpanFromPtr<T>`, pointer `Atomic*<T>`, reading `union` fields, or integer/unrelated-pointer `as` cast) used outside an `unsafe ... end unsafe;` block.
- **`E0369`:** Invalid binary or unary operation for the operand type.
- **`E0382`:** Use of moved value (*Use-After-Move*).
- **`E0384`:** Attempt to reassign an immutable `let` variable or `const`.
- **`E0412`:** Unrecognized type identifier.
- **`E0425`:** Unresolved variable, type, or function identifier in scope (including calling an undeclared foreign symbol without a typed `extern c` / `extern pascal` signature).
- **`E0502`:** Mutable borrow conflict with active shared borrows.
- **`E0603`:** Access to a private (`priv`) module/unit member from outside its module.
- **`E0950`:** Hosted/heap/OS construct (`String`, dynamic `array of T`, `map`, `Box<T>`, `async`/`spawn`/`await`, `try`/`raise`, capturing closure, `initialization`/`finalization`, module initializer, dynamic shared FFI library, or hosted built-in such as `CStrToString`/`StringAsCStr`) used in `--freestanding` mode (`.a`/`.lib`/`"static"` archives remain permitted).
- **`E0951`:** Unsupported instruction or wrong operand count in C99 freestanding inline `asm` (move complex assembly to `.s` via `extern asm`).
- **`E9991` / `E9992`:** Release SHA-256 verification failure or missing release checksum during `delsafec upgrade`.

---

## 4. Static Linter Rule Reference (`delsafec lint --json`)

- **`L001` (`unused-variable`):** Local variable declared and never read.
- **`L002` (`unused-import`):** Imported module never referenced (`--fix` removes unused imports safely).
- **`L003` (`unreachable-code`):** Dead statements after unconditional `return` or inside statically false branches, plus redundant comparisons.
- **`L004` (`unused-param`):** Routine parameter never read in the body.
- **`L005` (`redundant-boolean`):** Redundant boolean comparison (`expr = true` / `expr = false`).
- **`L006` (`naming-convention`):** Non-PascalCase type name (`record` / `enum`).
- **`L007` (`ptr-from-addr-style`):** Integer-to-raw-pointer style mismatch (`PtrFromAddr<T>(addr)` vs. `addr as ^T`). Configurable via global `lint.ptr_from_addr_style` / `lint.ptr_from_addr_severity` and path-matched `lint.overrides` in `delsafe.json`, `--ptr-style=both|intrinsic|cast` on `delsafec lint`, suppressible with `@allow(ptr-from-addr-style)` or `@allow(L007)` (or `@allow(all)`), and auto-convertible via `--fix`.
