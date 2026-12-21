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

DelSafe supports four comment forms:

| Style | Syntax | Usage |
| :--- | :--- | :--- |
| Line comment | `// comment` | Ignored by the compiler; for humans reading the source code |
| Doc comment | `/// doc text` | Attached to the next declaration and read by `delsafec doc` (and `/// @bench` by `delsafec bench`) |
| Pascal block comment | `{ comment }` | Single-line or multi-line comment ignored by the compiler |
| C block comment | `/* comment */` | Single-line or multi-line comment ignored by the compiler |

> **Note:** Nested block comments and `(* ... *)` comments are not used in DelSafe. Prefer `//` for everyday notes and `///` when you want automatic API documentation.

### 2.1 What Are `///` Documentation Comments For?

- **Regular comments (`//`, `{ ... }`, `/* ... */`)** are thrown away by the compiler. They only help someone reading that `.dels` file directly.
- **Doc comments (`///`)** are **100% optional** (zero runtime cost), but instead of throwing them away, `delsafec` attaches them to the declaration immediately underneath (`module`, `record` and its fields, `enum` and its variants, `trait`, `function`, or `procedure`).

Two compiler tools read `///` comments:

1. **`delsafec doc <path>`** — automatically generates HTML and Markdown API documentation from your `///` comments. Inside a `///` block:
   - The **first non-empty line** becomes the short **summary**.
   - Any **following lines** become the detailed **description**.
   - **`@param <name> <description>`** documents a parameter.
   - **`@return <description>`** (or **`@returns`**) documents the return value.
2. **`delsafec bench`** — recognizes `/// @bench` above a routine as a benchmark function.

```delsafe
/// Basic billing math helpers.
module doc_comments_demo;

type
    /// Represents a line item in an invoice.
    InvoiceItem = record
        /// Unit price in cents.
        unitCents: Int32;
        /// Number of units purchased.
        quantity: Int32;
    end record;

/// Computes the total price for a single invoice item.
/// Multiplies unit price by quantity without tax.
/// @param item Borrowed invoice item to price.
/// @return Total price in cents.
function LineTotal(borrow item: InvoiceItem) return Int32 is
begin
    return item.unitCents * item.quantity; // regular comment: ignored by `delsafec doc`
end LineTotal;

program Main;
var
    pen: InvoiceItem;
begin
    pen := InvoiceItem(250, 4);
    Assert(LineTotal(borrow pen) = 1000);
    PrintLn("Doc comments demo passed.");
end doc_comments_demo.
```

Generate the documentation with:

```bash
delsafec doc doc_comments_demo.dels
```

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

Use `$"..."` for inline expression interpolation, or printf-style format strings with `Print` (no trailing newline) and `PrintLn` (appends a newline):

```delsafe
module output_demo;

program Main;
var
    itemName: String;
    qty: Int32;
begin
    itemName := "Apples";
    qty := 4;
    Print("Summary -> ");
    PrintLn($"Cart: {qty}x {itemName}");
    PrintLn("Formatted: %dx %s", qty, itemName);
end output_demo.
```

---

## 7. Escape Sequences in `String` and `Char` Literals

An **escape sequence** starts with a backslash (`\`) and represents a special control character or quote inside `"..."` (`String`) or `'...'` (`Char`) literals. DelSafe supports **exactly 8** escape sequences (defined in `compiler/src/uDelSafeLexer.pas`):

| Escape | Name | ASCII / Byte Code | Meaning | `Char` Example | `String` Example |
| :---: | :--- | :---: | :--- | :---: | :--- |
| `\n` | Line Feed (LF) | `10` (`$0A`) | Moves to the next line | `'\n'` | `"Line 1\nLine 2"` |
| `\r` | Carriage Return (CR) | `13` (`$0D`) | Returns cursor to start of line (HTTP/Windows `\r\n`) | `'\r'` | `"GET / HTTP/1.1\r\n"` |
| `\t` | Horizontal Tab | `9` (`$09`) | Inserts a tab stop for alignment | `'\t'` | `"Name\tScore"` |
| `\b` | Backspace | `8` (`$08`) | Moves cursor one character back | `'\b'` | `"abc\b"` |
| `\0` | Null byte | `0` (`$00`) | Zero byte (C-string terminator for `CStr`) | `'\0'` | `"end\0"` |
| `\\` | Backslash | `92` (`$5C`) | Literal backslash character (Windows paths) | `'\\'` | `"C:\\Users\\Dev"` |
| `\"` | Double quote | `34` (`$22`) | Literal `"` inside a double-quoted string | `'\"'` | `"She said \"hi\""` |
| `\'` | Single quote | `39` (`$27`) | Literal `'` inside a `Char` or `String` literal | `'\''` | `"It\'s DelSafe"` |

> **Important:** Hex (`\x1B`) and Unicode (`\u0041`) escape sequences are **not** supported by the DelSafe lexer. An unrecognized sequence like `\x` produces the literal character after the backslash (`x`). To create an arbitrary byte or ASCII control character such as ESC (`27`), use a cast or constructor: `27 as Char` or `Char(27)`.

```delsafe
module escapes_demo;

program Main;
var
    nl: Char;
    cr: Char;
    tab: Char;
    bs: Char;
    nul: Char;
    slash: Char;
    dquote: Char;
    squote: Char;
    escChar: Char;
    pathText: String;
    msg: String;
begin
    nl := '\n';
    cr := '\r';
    tab := '\t';
    bs := '\b';
    nul := '\0';
    slash := '\\';
    dquote := '\"';
    squote := '\'';
    escChar := 27 as Char;

    Assert(Ord(nl) = 10);
    Assert(Ord(cr) = 13);
    Assert(Ord(tab) = 9);
    Assert(Ord(bs) = 8);
    Assert(Ord(nul) = 0);
    Assert(Ord(slash) = 92);
    Assert(Ord(dquote) = 34);
    Assert(Ord(squote) = 39);
    Assert(Ord(escChar) = 27);

    pathText := "C:\\Users\\Dev";
    msg := "Name\tScore\nAlice\t\"100\" (it\'s top)";
    Assert(pathText.Length() = 12);
    Assert(msg.Length() > 0);
    PrintLn("Escape sequences demo passed.");
end escapes_demo.
```
