# Chapter 02: Frontend — Tokens, Lexer, AST, Parser, `@cfg` & Derives

> **In Simple Words:** The frontend's job is purely structural: turn raw characters in a `.dels` file into a clean tree of objects (`TASTModule`) — checking grammar and removing inactive `@cfg(...)` blocks, without worrying yet about whether variable `x` has the right type.

---

## 1. `uDelSafeTokens.pas` — The Word Dictionary
Defines `TTokenKind` (an enumeration of every keyword, operator, and symbol in DelSafe) and `TToken`:
- Keywords like `module`, `record`, `defer`, `errdefer`, `borrow`, `take`, `match`, `unsafe`.
- Literals like `tokIntLiteral`, `tokFloatLiteral`, `tokStringLiteral`, `tokInterpStringLiteral`, `tokCharLiteral`.
- Compound assignment and bitwise operators (`+=`, `&=`, `<<=`, `=>`, `..`, `?`, `@`, `^`).
- `LookupKeyword(S)` converts identifier text (case-insensitively) into its keyword token or `tokIdentifier`.

---

## 2. `uDelSafeLexer.pas` — Scanning Characters into Tokens
`TDelSafeLexer` walks the input string once with a single character cursor (`FPos`):
- Tracks 1-based `Line` and `Col` on every token so diagnostics point at exact coordinates.
- Skips `//` single-line comments and `{ ... }` / `/* ... */` block comments.
- Captures `///` documentation comments into `TToken.DocComment`, which `uDelSafeParser` attaches to functions, records, and constants for `delsafec doc` and `emit-header`.
- Parses numeric literals (`42`, `100_000`, `$FF`, `0xFF`, `%1010`, `0b1010`, `3.14`) and string/char escapes (`\n`, `\r`, `\t`, `\b`, `\0`, `\\`, `\"`, `\'`, `$"hello {name}"`).

---

## 3. `uDelSafeAST.pas` — The Tree Data Structures
Every construct in DelSafe inherits from `TASTNode` (`Line`, `Col`, `EndLine`, `IsPublic`, `SourceModule`):
- **Expressions (`TASTExpr`):** `TASTLiteralExpr`, `TASTIdentifierExpr`, `TASTMemberAccessExpr`, `TASTBinaryExpr`, `TASTUnaryExpr` (`@`, `^`, `not`, `?`), `TASTCastExpr`, `TASTCallExpr`, `TASTRecordWithExpr`, `TASTMatchExpr`, `TASTIfExpr`, `TASTLambdaExpr`, `TASTSpawnExpr`, `TASTAwaitExpr`.
- **Statements (`TASTStmt`):** `TASTVarDeclStmt`, `TASTAssignStmt`, `TASTCallStmt`, `TASTIfStmt`, `TASTWhileStmt`, `TASTForStmt`, `TASTRepeatStmt`, `TASTMatchStmt`, `TASTReturnStmt`, `TASTDeferStmt` (handles both `defer` and `errdefer` via `IsErrDefer`), `TASTTryStmt`, `TASTRaiseStmt`, `TASTUnsafeStmt`, `TASTAsmStmt`.
- **Declarations:** `TASTConstDecl`, `TASTTypeAliasDecl`, `TASTRecordField` (includes `BitWidth: Integer` for `packed` bitfields), `TASTRecordDecl` (`IsPacked`, `HasBitfields`, `IsUnion`, `IsReprC`, `AlignBytes`, `IsMustUse`), `TASTEnumDecl`, `TASTTraitDecl`, `TASTImplDecl`, `TASTFunction`, `TASTProgramBlock`, `TASTModule`.
- **Crucial Helper (`CloneASTNode`):** Deep-copies AST subtrees whenever `TDelSafeLowering` splices `defer`/`errdefer` cleanups across multiple `return` or `break` exits, or when `TDelSafeTypeChecker` monomorphizes generic functions.

---

## 4. `uDelSafeParser.pas` — Recursive-Descent Parsing
`TDelSafeParser` builds `TASTModule` cleanly with one method per grammar rule:
- `Check(...)` peeks at `FCurTok`; `Match(...)` consumes conditionally; `Expect(...)` consumes or raises `EDelSafeParserError` with clear hints (for example, `"Expected 'end if;' to close if statement"`).
- **Mandatory Typed Closers:** `ParseIfStmt`, `ParseWhileStmt`, `ParseForStmt`, `ParseMatchStmt`, `ParseRecordDecl`, `ParseFunction`, and `ParseModule` all verify their matching closing keyword (`end if;`, `end record;`, `end MyModule.`).
- **Context-Sensitive Keywords:** Identifiers like `Map`, `Set`, `Filter`, `record` `with (...)`, or bitfield `: Width` are parsed unambiguously using local lookahead so standard library helper names (`Map<T, U>`, `Set`) never collide with type keywords.
- **Interpolated Strings (`$"..."`):** `ParseInterpolatedString` spawns tiny sub-lexers/sub-parsers over `{...}` holes and builds clean string concatenation AST nodes right at parse time.

---

## 5. `uDelSafeCfg.pas` & `uDelSafeDerives.pas`
- **`uDelSafeCfg.pas`:** Evaluates `@cfg(...)` attributes against the active compilation target (`windows`, `linux`, `macos`, `x86_64`, `aarch64`, `freestanding`, `hosted`, `target = "c" | "pascal"`), including boolean combinators `and(...)`, `or(...)`, `not(...)`. Inactive items are filtered out before semantic checks so Pascal-only code can live safely inside cross-platform files.
- **`uDelSafeDerives.pas`:** Inspects `[derive(Debug, JSON, Clone, Equals)]` on `TASTRecordDecl` and synthesizes full AST function declarations (`ToString`, `ToJSON`, `FromJSON`, `Clone`, `Equals`) as if you had written them by hand. That means generated methods get full type checking, borrow checking, and dual-backend emission automatically!

---

➡️ **Next:** **[Chapter 03: Semantics, Safety, Lowering & Diagnostics](03_SEMANTICS_SAFETY.md)**
