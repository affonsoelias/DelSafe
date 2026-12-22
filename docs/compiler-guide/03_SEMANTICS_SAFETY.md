# Chapter 03: Semantics, Safety, Lowering & Diagnostics

> **In Simple Words:** This is the "brain" of `delsafec`. After the frontend builds the AST, these 7 units check types and invariants, verify ownership/borrows, simplify high-level constructs into clean common steps (`Lowering`), trim dead branches (`Optimizer`), and print helpful human + JSON error messages.

---

## 1. `uDelSafeSymbols.pas` — Scopes & Lookup
`TSymbolTable` manages nested lexical scopes (`EnterScope` / `LeaveScope`):
- Registers built-in types (`Int8`..`UInt64`, `Float32`/`Float64`, `Bool`, `Char`, `String`, `CStr`, `Pointer`, `USize`/`ISize`) and built-in intrinsics (`Length`, `PrintLn`, `SpanFromArray`, `AsReadOnlySpan`, `WrappingAdd`, `WrappingSub`, `WrappingMul`, etc.).
- Stores `TSymbol` entries (`skVariable`, `skConstant`, `skType`, `skFunction`, `skEnumVariant`, `skTrait`) with `IsMutable`, `IsPublic`, `Ownership`, and `SourceModule` for visibility enforcement (`E0603`).

---

## 2. `uDelSafeTypeChecker.pas` — Static Rules & Generics
`TDelSafeTypeChecker.CheckModule` runs in clear sub-passes:
1. **Register Types & Constants:** Validates `distinct type`, `union` POD-only fields, and `packed record` typed bitfields (`E0967`: requires `packed record`, checks base type capacities `1..61` / `64`, verifies byte alignment before mixed fields and multiple-of-8 total bits, forbids `@`/`OffsetOf`/`mut borrow`).
2. **Normalize & Register Signatures:** Resolves aliases, enforces case-insensitive identifier uniqueness (`E0428`) for Free Pascal parity, and validates `export extern c`/`extern c` FFI boundaries (`E0960` rejects managed types like `map[...]` or `Task<T>` across C boundaries).
3. **Check Bodies & Statements (`CheckStmt`, `CheckExpr`):**
   - **Definite Initialization (`E0381`) & `@uninit`:** Tracks uninitialized local `var`s across `if`/`else`/`match`/loops so every variable is assigned before first read, while honoring opt-in `@uninit` only on unmanaged, non-`Drop` mutable `var` declarations (rejecting `let`, initializers, and managed/`Drop` types).
   - **Intervals & Static Contracts (`E0133`):** Narrowed integer intervals verify `subrange` bounds and `contract require` clauses at compile time whenever provable statically.
   - **Concurrency (`E0965`):** `CheckSpawn` inspects every argument and closure crossing `spawn` for `Send`/`Sync` safety.
   - **Error Hygiene (`E0966`, `E0968`):** Enforces `@must_use` on `Result<T, E>`, `Task<T>`, and annotated items (`E0966`), and validates `errdefer` scope/control-flow rules (`E0968`).
   - **Monomorphization:** When generic functions or records are called (`Filter<Int32>`, `Box<Node>`), concrete specialized AST nodes are stamped out (`MonomorphizeFunction` / `InstantiateGenericRecord`) and queued for checking and codegen.

---

## 3. `uDelSafeBorrowChecker.pas` — Ownership, Borrows & Provenance
`TDelSafeBorrowChecker` runs right after type checking and before lowering:
- **Move & Partial-Move Tracking (`E0382`):** Tracks moved whole variables and individual moved record fields across branches and loops (if a variable is moved inside a loop body without being reinitialized before the next iteration, it errors immediately).
- **Aliasing XOR Mutability (`E0499` / `E0502` / `E0505`):** Permits multiple simultaneous `borrow` readers OR one exclusive `mut borrow` writer — while allowing disjoint field borrows (`mut borrow r.a, mut borrow r.b`).
- **Span & Reference Provenance (`E0310`):** Prevents local arrays/variables from escaping through returned pointers, `Span<T>`, or `ReadOnlySpan<T>`, and catches collection mutations (`arr.Push(...)`) while a derived `Span` is still borrowed.
- **Closure Captures (`CheckLambda`):** Enforces ownership rules on variables captured by `fn(...)` closures.

---

## 4. `uDelSafeLowering.pas` — Shared Two-Pass AST Lowering
Instead of duplicating tricky logic inside both the Pascal emitter and C99 emitter, `TDelSafeLowering.LowerModule` rewrites complex features **once** on the validated AST:
- **Pass A (`LowerPassAStmtList`):** Desugars inline `if` expressions, `match` expressions, `?` (`try` propagation into explicit `match` with `return Err/None`), `record with (...)` copy-updates, and `for x in arr` loops into explicit indexed loops.
- **Pass B (`LowerPassBStmtList`):** Maintains a lexical `TCleanupFrame` stack tracking `defer`, `errdefer`, and auto-`Drop` calls in chronological order:
  - Normal `break`/`continue`/fall-through splices `defer` + `Drop` in LIFO order.
  - `return Err(...)`, `None`, `?` failures, and `raise` (respecting enclosing `try..except` frames) splice both `defer` and `errdefer` in exact interleaved LIFO order.
  - Dynamic `Result`/`Option` returns (`return res;`) hoist `res` into a temp `__l_ret_N` and wrap `errdefer` cleanups inside `if __l_ret_N.is_err then ...` / `.is_none`.

---

## 5. `uDelSafeOptimizer.pas` — Safe AST Optimization
Enabled via `--opt` or `--release`, `TDelSafeOptimizer` simplifies lowered AST nodes without altering observable behavior:
- Folds constant arithmetic, comparisons, boolean logic, and literal string concatenations.
- Eliminates statically `if false` / `while false` dead branches and unreachable statements after unconditional `return` or `raise`.

---

## 6. `uDelSafeDiagnostics.pas` & `uDelSafeJSONDiag.pas` — Teaching Errors
- **`uDelSafeDiagnostics.pas` (`BuildEnrichedDiagnostic`, `RenderDiagnostic`):** Takes raw errors (`E0xxx`), maps source lines and carets, extracts identifier/quote context to produce multi-span labels, generates `MachineApplicable` source edits (`TDiagEdit` for `delsafec fix` and LSP code actions), and hosts the full `delsafec --explain E0xxx` manual.
- **`uDelSafeJSONDiag.pas`:** Outputs structured `schema_version: "2.0"` JSON payloads used by AI coding agents, CI scripts, and `delsafec lsp`.

---

➡️ **Next:** **[Chapter 04: Backends, ABI & Toolchains](04_BACKENDS_AND_ABI.md)**
