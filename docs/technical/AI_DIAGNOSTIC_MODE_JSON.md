# AI Mode & JSON Diagnostics (`--emit-json-diagnostics`)

The official DelSafe compiler was designed from day one for seamless collaboration between **Humans** and **AI Coding Agents**.

When invoked with `--emit-json-diag` (or `--emit-json-diagnostics`), the compiler suppresses visual banners and outputs a standardized JSON payload to `stdout`.

---

## 1. JSON Diagnostic Schema (`v2.0`)

```json
{
  "schema_version": "2.0",
  "diagnostics": [
    {
      "severity": "Error",
      "code": "E0382",
      "file": "tests/compile_fail/borrow_use_after_move_fail.dels",
      "range": {
        "start": { "line": 21, "col": 19 },
        "end": { "line": 21, "col": 25 }
      },
      "message": "Use of field \"buf.id\" after move of variable \"buf\"",
      "spans": [
        { "file": "tests/compile_fail/borrow_use_after_move_fail.dels", "start_line": 21, "start_col": 19, "end_line": 21, "end_col": 25, "label": "Use of field \"buf.id\" after move of variable \"buf\"", "is_primary": true },
        { "file": "tests/compile_fail/borrow_use_after_move_fail.dels", "start_line": 20, "start_col": 19, "end_line": 20, "end_col": 23, "label": "value moved here via \"take\"", "is_primary": false }
      ],
      "notes": [
        "Variables passed with \"take\" transfer ownership and cannot be read or moved again."
      ],
      "help": [
        "Pass as \"borrow\" to read without moving, or call \".Clone()\" if you need an independent owned copy."
      ],
      "suggestions": [
        {
          "title": "borrow instead of moving with \"take\"",
          "applicability": "MachineApplicable",
          "edits": [
            { "file": "tests/compile_fail/borrow_use_after_move_fail.dels", "start_line": 20, "start_col": 19, "end_line": 20, "end_col": 23, "new_text": "borrow" }
          ]
        }
      ]
    }
  ]
}
```

---

## 2. Payload Fields & Diagnostics Commands

| Field | Type | Description |
|:---|:---|:---|
| `schema_version` | String | Schema protocol version (`"2.0"`). |
| `severity` | String | Diagnostic level: `"Error"`, `"Warning"`, or `"Info"`. |
| `code` | String | Standardized error code (e.g., `E0382` ownership, `E0308` type mismatch, `E0004` non-exhaustive match). |
| `file` | String | Source file path of the primary span. |
| `range` | Object | Exact primary source span (`start` and `end` with `line` and `col`). |
| `message` | String | Human-readable error message. |
| `spans` | Array | Ordered primary (`is_primary: true`) and secondary context spans across files. |
| `notes` | Array\<String\> | Detailed compiler rationale notes. |
| `help` | Array\<String\> | Actionable remediation guidance (e.g., Levenshtein `"did you mean"`, `std.*` auto-import hints). |
| `suggestions` | Array | Structured fix proposals with `title`, `applicability` (`MachineApplicable`, etc.), and precise `edits[]` (`file`, `start_line`, `start_col`, `end_line`, `end_col`, `new_text`). |

### Related Tooling & CLI Options:
- **`delsafec fix [file] [--dry-run]`**: Automatically applies `MachineApplicable` edits (previewing diffs cleanly under `--dry-run`).
- **`delsafec --explain <E0xxx | list>`**: Prints built-in error documentation, broken examples, and fixes.
- **`--max-errors=N` / `--no-color`**: Controls multi-error recovery limit per pass (default: `20`) and disables ANSI terminal color output (also respects `NO_COLOR=1`).
- **Embedded LSP (`delsafec lsp`)**: Surfaces `textDocument/codeAction` `WorkspaceEdit` quick-fixes and `textDocument/documentSymbol` Outline trees alongside `@cfg`-aware diagnostics.

---

## 3. Standardized Error Code Reference

- **`E0000`:** Lexical Error (unterminated string literal, invalid character, or rejected C-style operators `!=` [with `MachineApplicable` `<>` quick-fix], `&&`, and `||`).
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
- **`E0381`:** Use of possibly-uninitialized variable (definite initialization check; fix with `:= Default(...)`, assign on all paths, or use opt-in `@uninit` on large unmanaged mutable `var` buffers).
- **`E0382`:** Use of moved value (*Use-After-Move*).
- **`E0384`:** Attempt to reassign an immutable `let` variable or `const`.
- **`E0412`:** Unrecognized type identifier.
- **`E0425`:** Unresolved variable, type, or function identifier in scope (including calling an undeclared foreign symbol without a typed `extern c` / `extern pascal` signature).
- **`E0428`:** Case-insensitive identifier collision in the same scope, record, or `program Main;` block (Free Pascal backend parity).
- **`E0502`:** Mutable borrow conflict with active shared borrows.
- **`E0603`:** Access to a `private` module/unit member from outside its module.
- **`E0701`:** Pascal-only FFI (`import pascal`, `extern pascal`, `extern pascal class`) used under `--target=c` or `--target=wasm` without a `@cfg(target = "pascal")` guard.
- **`E0950`:** Hosted/heap/OS construct (`String`, dynamic `array of T`, `map`, `Box<T>`, `async`/`spawn`/`await`, `try`/`raise`, capturing closure, `initialization`/`finalization`, module initializer, dynamic shared FFI library, or hosted built-in such as `CStrToString`/`StringAsCStr`) used in `--freestanding` mode (`.a`/`.lib`/`"static"` archives remain permitted).
- **`E0951`:** Unsupported instruction or wrong operand count in C99 freestanding inline `asm` (move complex assembly to `.s` via `extern asm`).
- **`E0960`:** Non-C-ABI managed type (`map[...]`, capturing closure, `Task<T>`, `Channel<T>`, `Box<T>`, dynamic `array of T`) used across an `extern c` / `export extern c` boundary.
- **`E0965`:** Non-`Send`/`Sync` value or reference crossing a `spawn` thread boundary.
- **`E0966`:** Ignored return value marked `@must_use` (or `Result<T, E>` / `Task<T>`); bind or explicitly discard with `_ := Call();`.
- **`E0967`:** Invalid `packed record` bitfield declaration or usage (must be inside `packed record`, multiple-of-8 total bits, no `@`/`OffsetOf`/`mut borrow`).
- **`E0968`:** Invalid control-flow statement (`return`, `?`, escaping `break`/`continue`) inside `defer` or `errdefer`.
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
- **`L008` (`mixed-logical-precedence`):** Unparenthesized mix of `and` with `or` / `xor` (suggests adding explicit parentheses; suppressible with `@allow(mixed-logical-precedence)` or `@allow(L008)`).
