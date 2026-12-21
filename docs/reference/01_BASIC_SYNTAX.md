# 01. Basic Syntax

This page covers the foundational syntax of every `.dels` source file: module headers, comments, identifiers, semicolons, typed block closers, string interpolation, and basic output.

---

## 1. Module Header & Filename Rule

Every `.dels` file starts with `module <Name>;` and ends with `end <Name>.`.

- The module name **must match the filename** (ignoring case and leading digits/underscores). A mismatch triggers `E0005`.
- An executable file contains a `program Main;` entry point.
- A reusable library file omits `program Main;` and uses `interface` / `implementation` sections (see [13. Modules and Units](13_MODULES_AND_UNITS.md)).

```delsafe
module basic_syntax_demo;

program Main;
var
    greeting: String;
begin
    greeting := "Hello, DelSafe!";
    PrintLn(greeting);
end basic_syntax_demo.
```

---

## 2. Comments

DelSafe supports three comment styles:

| Style | Syntax | Usage |
| :--- | :--- | :--- |
| Line comment | `// comment` | Single-line remarks until end of line |
| Doc comment | `/// doc text` | Attached to the following declaration for `delsafec doc` |
| Pascal block comment | `{ comment }` | Single-line or multi-line block comment |
| C block comment | `/* comment */` | Single-line or multi-line block comment |

> **Note:** Nested comments and `(* ... *)` comments are not used in DelSafe. Prefer `//` for everyday comments and `///` for API documentation.

---

## 3. Identifiers & Case Sensitivity (`E0428`)

- Identifiers start with a letter (`A`–`Z`, `a`–`z`) or underscore (`_`), followed by letters, digits (`0`–`9`), or underscores.
- To preserve full parity with the Free Pascal backend, **case-only identifier collisions** in the same scope, record, or `program Main;` block are rejected with **`E0428`**.
  - Example error: declaring variable `user: User;` or `acc: Acc;` in the same scope.
  - Fix: use distinct names such as `currentUser: User;` or `totalAcc: Accum;`.
- Always write keywords in lowercase (`module`, `program`, `function`, `procedure`, `begin`, `end`, `if`, `then`, `else`, `for`, `while`, `repeat`, `until`, `match`, `do`, `return`).

---

## 4. Statements & Semicolons

- Statements and declarations are terminated with `;`.
- Whitespace and indentation are not significant, though 4-space indentation is the convention enforced by `delsafec fmt`.
- Compound assignment uses `:=` for assignment (never `=`, which is equality comparison).

---

## 5. Mandatory Typed Block Closers

DelSafe forbids anonymous `end;` closers (`E0001`). Every block closes with its explicit keyword or declared name:

| Construct | Opening | Mandatory Closing |
| :--- | :--- | :--- |
| Module / Unit | `module Name;` | `end Name.` |
| Function / Procedure | `function F(...) return T is` / `procedure P is` | `end F;` / `end P;` |
| Conditional | `if cond then` | `end if;` |
| While loop | `while cond do` | `end while;` |
| For loop | `for i := a to b do` / `for x in xs do` | `end for;` |
| Post-test loop | `repeat` | `until cond;` |
| Pattern match | `match expr do` | `end match;` (stmt) / `end match` (expr) |
| Record | `Name = [packed] record` | `end record;` |
| Union | `Name = [packed] union` | `end union;` |
| Enum / ADT | `Name = enum` | `end enum;` |
| Trait | `Name = trait` | `end trait;` |
| Impl block | `impl Type` / `impl Trait for Type` | `end impl;` |
| Exception guard | `try ... except ...` | `end try;` |
| Unsafe block | `unsafe` | `end unsafe;` |
| Inline assembly | `asm` | `end asm;` |
| Block lambda | `fn(...) [return T] is [var ...] begin` | `end fn` |
| External Pascal class | `extern pascal class T from "Unit"` | `end class;` |

---

## 6. String Interpolation & Console Output

Use `$"..."` for inline expression interpolation, or printf-style format strings with `Print` / `PrintLn`:

```delsafe
module output_demo;

program Main;
var
    itemName: String;
    qty: Int32;
begin
    itemName := "Apples";
    qty := 4;
    PrintLn($"Cart: {qty}x {itemName}");
    PrintLn("Formatted: %dx %s", qty, itemName);
end output_demo.
```

Escape sequences in string and `Char` literals include `\n`, `\r`, `\t`, `\b`, `\0`, `\\`, `\"`, and `\'`.
