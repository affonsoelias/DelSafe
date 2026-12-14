# Chapter 01: Life of a Program Through `delsafec`

> **In Simple Words:** What happens in the ~50 milliseconds after you press Enter on `delsafec sample.dels`? Let's trace one tiny 12-line DelSafe program from plain text all the way to a native `.exe` / Linux binary, naming the exact Pascal class handling each step.

---

## 1. Our Sample Program (`sample.dels`)

```delsafe
module sample;

function DoubleIfPositive(n: Int32) return Int32 is
begin
    defer PrintLn("checked");
    if n > 0 then
        return n * 2;
    end if;
    return 0;
end DoubleIfPositive;

program Main;
begin
    PrintLn($"Out: {DoubleIfPositive(21)}");
end sample.
```

---

## 2. Step-by-Step Pipeline Trace

```text
  sample.dels (text)
        │
        ▼
  [1] uDelSafeLexer.TDelSafeLexer         ──▶  TToken stream (`module`, `sample`, `;`, ...)
        │
        ▼
  [2] uDelSafeParser.TDelSafeParser       ──▶  TASTModule tree (Functions, ProgramBlock, Stmts)
        │
        ▼
  [3] uDelSafeTypeChecker                 ──▶  Verifies `n` is Int32, returns Int32, no E0381
        │
        ▼
  [4] uDelSafeBorrowChecker               ──▶  Verifies ownership (`take`/`borrow`) & lifetime rules
        │
        ▼
  [5] uDelSafeLowering + Optimizer        ──▶  Splices `defer` before BOTH `return`s + expands `$"..."`
        │
        ├──▶ [6a] uDelSafeEmitterPascal   ──▶  generated/pascal/sample.pas ──▶ fpc   ──▶ sample.exe
        │
        └──▶ [6b] uDelSafeEmitterC        ──▶  generated/c/sample.c        ──▶ gcc   ──▶ sample.exe
```

### Step 1: CLI & Module Loading (`compiler/delsafec.lpr`)
`delsafec.lpr` parses your command-line options (`--target=pascal` vs. `--target=c`, `--freestanding`, `--release`, `--debug`), locates `sample.dels`, and reads any `import ...;` files recursively (including `std/*.dels`) into a single merged module AST.

### Step 2: Lexing & Parsing (`uDelSafeLexer` → `uDelSafeParser`)
1. `TDelSafeLexer.NextToken` turns characters into tokens: `tokModule`, `tokIdentifier("sample")`, `tokSemicolon`, etc. Notice `$"Out: {DoubleIfPositive(21)}"` is tagged as `tokInterpStringLiteral`.
2. `TDelSafeParser.ParseModule` checks grammar rules (ensuring `module sample;` matches `end sample.`, and `if ... then` closes with `end if;`) and builds `TASTModule` holding:
   - `DoubleIfPositive: TASTFunction` containing a `TASTDeferStmt`, a `TASTIfStmt`, and two `TASTReturnStmt`s.
   - `ProgramBlock: TASTProgramBlock`.
3. `uDelSafeCfg` strips any declarations whose `@cfg(...)` evaluates to false for the target platform, and `uDelSafeDerives` generates methods for any `[derive(...)]` records.

### Step 3: Symbols & Type Checking (`uDelSafeSymbols` → `uDelSafeTypeChecker`)
`TDelSafeTypeChecker.CheckModule` walks the AST in deterministic order:
1. Registers constants, types (`record`, `enum`, `distinct`), traits, `impl`s, and function signatures in `TSymbolTable`.
2. Walks every function body:
   - Confirms `n > 0` compares two compatible types and yields `Bool`.
   - Confirms `return n * 2;` and `return 0;` both match `Int32`.
   - Checks Definite Initialization (`E0381`), `@must_use` (`E0966`), contracts (`require`/`ensure`), bitfield sizes (`E0967`), and `errdefer` scope rules (`E0968`).
   - Stamps out concrete copies of any generic functions or generic records called (`MonomorphizeFunction`, `InstantiateGenericRecord`).

### Step 4: Borrow Checking (`uDelSafeBorrowChecker`)
`TDelSafeBorrowChecker.CheckModule` walks execution paths and branches:
- Tracks whether each variable is **Owned**, **Moved (`take`)**, **Immutably Borrowed (`borrow`)**, or **Mutably Borrowed (`mut borrow`)**.
- Checks that `defer` and `errdefer` statements don't use already-moved variables and that no returned `^T` or `Span<T>` escapes a local variable's scope (`E0310`).
- If any rule fails in Steps 2–4, `uDelSafeDiagnostics` prints the colorful Rust-style error snippet (`error[E0xxx]: ...`) and stops **before** emitting target code.

### Step 5: Shared AST Lowering & Optimization (`uDelSafeLowering` → `uDelSafeOptimizer`)
Before **either** backend sees the AST, `TDelSafeLowering.LowerModule` rewrites high-level features so Pascal and C99 behave 100% identically:
- **Pass A (`LowerPassAStmtList`):** Unwraps `?` (`try` propagation), `match` expressions, `record with (...)` copy-updates, and `for..in` loops over arrays/spans.
- **Pass B (`LowerPassBStmtList`):** Pops `defer PrintLn("checked");` out of the body and **splices clones of it** in LIFO order right before `return n * 2;` (hoisting expressions like `DoubleIfPositive(21)` or calls with side effects into `__l_ret_1` first!) and before `return 0;`.
- `TDelSafeOptimizer` then folds compile-time constants (`10 * 1024` -> `10240`) and prunes `if false` / unreachable code.

### Step 6: Code Emission & Native Linking (`uDelSafeEmitterPascal` / `uDelSafeEmitterC` + `uDelSafeToolchain`)
- **Pascal Backend (`--target=pascal`):** `TDelSafeEmitterPascal` writes `generated/pascal/sample.pas`, and `uDelSafeToolchain` runs `fpc` to produce `sample.exe`.
- **C99 Backend (`--target=c`):** `TDelSafeEmitterC` writes `generated/c/sample.c`, and `uDelSafeToolchain` runs `gcc` or `clang` (or `zig cc` for cross-compilation) to produce `sample.exe`.

---

➡️ **Next:** **[Chapter 02: Frontend — Lexer, Parser & AST](02_FRONTEND_LEXER_AST.md)**
