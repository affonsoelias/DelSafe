# Migration Guide: Pre-Phase 89 (`v0.6.0`) → Canonical Syntax

Phase 89 (plus the `!=` → `<>` standardization) unified duplicate syntax forms across DelSafe so there is **one clear, canonical way** to write every construct.

Most migrations are **applied automatically** by `delsafec fix`.

---

## 1. Automated Migration Workflow

```bash
# 1. Preview all MachineApplicable edits without changing files
delsafec fix src/ --dry-run

# 2. Apply fixes recursively across your project
delsafec fix src/

# 3. Fast check for any remaining manual fixes (e.g., && / || or E0428)
delsafec check

# 4. Run the static linter (checks L008 mixed and/or parentheses too)
delsafec lint src/
```

---

## 2. Before → After Summary Table

| Area | Obsolete (Rejected) | Canonical (Required) | Auto-Fix (`delsafec fix`) |
| :--- | :--- | :--- | :---: |
| Inequality | `a != b` | `a <> b` | Yes |
| Boolean logic | `a && b`, `a \|\| b` | `a and b`, `a or b` | Manual |
| Bitwise on `Bool` | `ok & ready` | `ok and ready` | Manual |
| Mixed `and` / `or` | `a and b or c` | `(a and b) or c` (`L008` warning) | Manual |
| Derive attribute | `@derive(Debug, JSON)` | `[derive(Debug, JSON)]` | Yes |
| Visibility | `pub`, `priv` | `public`, `private` (inside `record`/`impl`) | Yes |
| C-ABI routines/ptrs | `cdecl function`, `export cdecl` | `extern c function`, `export extern c` | Yes |
| Function type return | `type F = function(x: Int32): Bool;` | `type F = function(x: Int32) return Bool;` | Yes |
| Lambda return | `fn(x: Int32): Int32 => x + 1` | `fn(x: Int32) return Int32 => x + 1` | Yes |
| Block lambda body | `fn(x: Int32) begin ... end fn` | `fn(x: Int32) is begin ... end fn` | Manual |
| `match` header | `match x with` | `match x do` | Yes |
| `match` arm arrow | `200 =>` | `200:` | Manual |
| `match` guard | `case let c when c >= 400:` | `case let c if c >= 400:` | Yes |
| `match` payload bind | `case Some(v):` | `case Some(let v):` | Manual |
| `match` expr separator | `200: "OK",` | `200: "OK";` | Manual |
| `match` arm block | `begin ... end;` inside arm | Statements directly under `:` | Manual |
| Case-only collision | `var user: User;` (`E0428`) | `var currentUser: User;` | Manual |

---

## 3. Quick Example (`match` & Lambda)

**Before:**
```delsafe
let addOne := fn(x: Int32): Int32 => x + 1;
match status with
    200 => "OK",
    let c when c >= 500 => "ERR",
    _ => "OTHER",
end match;
```

**After:**
```delsafe
let addOne := fn(x: Int32) return Int32 => x + 1;
let label := match status do
    case 200: "OK";
    case let c if c >= 500: "ERR";
    case _: "OTHER";
end match;
```

---

## 4. Related Docs

- [Language Reference (`01`–`15`)](../reference/README.md)
- [Syntax Cheatsheet](SYNTAX_CHEATSHEET.md)
- [CLI Guide (`delsafec fix`, `check`, `lint`)](CLI_GUIDE.md)
