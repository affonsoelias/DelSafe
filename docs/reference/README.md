# DelSafe Language Reference

A direct, topic-by-topic reference manual for the **DelSafe Programming Language**, covering every core syntax construct, operator, data structure, safety rule, and module convention.

All code examples in this reference use **canonical Phase 89 syntax** (`<>` for inequality, `and`/`or`/`xor` for boolean logic, `&`/`|` for integer bitwise ops, `[derive(...)]`, `public`/`private`, `extern c`, Delphi-style `match expr do` with `:`, `return Type` on all functions/lambdas, and `is` on block lambdas) and are checked with `delsafec check`.

---

## Topics

| # | Topic | What It Covers |
| :---: | :--- | :--- |
| 01 | [Basic Syntax](01_BASIC_SYNTAX.md) | Module header & filename rule (`E0005`), `program Main;` vs. unit, comments, identifiers (`E0428`), semicolons, mandatory typed `end` closers, string interpolation, `Print`/`PrintLn` |
| 02 | [Constants and Variables](02_CONSTANTS_AND_VARIABLES.md) | `const` declarations, `let` (immutable) vs. `var` (mutable), type inference (`:=`), definite initialization (`E0381`), `Default(T)`, scope and shadowing |
| 03 | [Data Types](03_DATA_TYPES.md) | Integers, C-ABI scalars, floats, `Bool`, `Char`, `String` vs. `CStr`, numeric literals, `enum`/ADTs, subranges, `distinct type`, tuples, `Option<T>`, `Result<T, E>`, casts (`as`), overflow arithmetic |
| 04 | [Operators and Precedence](04_OPERATORS.md) | Full operator precedence table matching `uDelSafeParser.pas`, disallowed C-style operators (`!=`, `&&`, `||`), `L008` mixed logical warning, compound assignments, `Inc`/`Dec`, set and string operators |
| 05 | [Decision Making](05_DECISION_MAKING.md) | `if / else if / else / end if;`, inline `if` expression, `match expr do` statements and expressions, optional `case`, multi-value and range patterns, `if` guards, `Some(let v)`/`Ok(let v)`/`Err(let e)` |
| 06 | [Loops](06_LOOPS.md) | `for..to`, `for..downto`, `for..in` (arrays, spans, strings, maps), `while..do`, `repeat..until`, `break`, `continue`, ownership rules in loops (`E0382`) |
| 07 | [Arrays, Matrices, and Spans](07_ARRAYS_MATRICES_AND_SPANS.md) | Static 1D arrays, multidimensional arrays/matrices (`array[R, C] of T`), dynamic arrays (`array of T`), `Span<T>`, `ReadOnlySpan<T>`, `SubSpan`, UFCS helpers (`Filter`, `Map`, `Find`, `Any`, `All`, `Fold`, `Sort<T>`) |
| 08 | [Sets and Maps](08_SETS_AND_MAPS.md) | Pascal `set of` (`+`, `*`, `-`, `in`) and associative hash maps `map[K]V` (`Count`, `Length`, `Contains`, `Remove`, `Clear`, `for k, v in`) |
| 09 | [Records, Unions, and Traits](09_RECORDS_UNIONS_AND_TRAITS.md) | `record`, `packed record`, bitfields, `public`/`private`, constructors, `record with (...)`, `union`/`packed union`, `impl`, UFCS, `trait`, `[derive(Debug, JSON, Clone, Equals)]` |
| 10 | [Functions, Procedures, and Lambdas](10_FUNCTIONS_PROCEDURES_AND_LAMBDAS.md) | `procedure` vs. `function ... return T`, parameter modes (`borrow`, `mut borrow`, `take`, `out`), contracts, generics, `@must_use`, `extern c` function pointers, lambdas (`=>` and `is ... end fn`) |
| 11 | [Pointers and Unsafe](11_POINTERS_AND_UNSAFE.md) | `^T`, `Pointer`, `@var`, `@func`, `p^`, `p[i]`, `nil`, `PtrFromAddr<T>`, `AddrOf`, `VolatileRead`/`VolatileWrite`, `SizeOf`/`AlignOf`/`OffsetOf`, `unsafe ... end unsafe;` |
| 12 | [Memory Management](12_MEMORY_MANAGEMENT.md) | Zero-GC model, stack vs. heap, ownership & moves (`E0382`), borrowing & disjoint fields, provenance (`E0310`), definite init (`E0381`), `Box<T>`, `Drop`, `defer`/`errdefer`, `--freestanding` |
| 13 | [Modules and Units](13_MODULES_AND_UNITS.md) | `program Main;` vs. `interface`/`implementation` units, visibility rules, `import`/`as`, `initialization`/`finalization`, `delsafe.json`, dual-backend `--unit` emission |
| 14 | [Error Handling](14_ERROR_HANDLING.md) | `Option<T>`, `Result<T, E>`, `@must_use` (`E0966`), `?` / `try` propagation, `defer` vs. `errdefer` (`E0968`), `try ... except ... end try;` |
| 15 | [Concurrency](15_CONCURRENCY.md) | `async function`, `spawn`, `await`, `Task<T>`, `yield`, `Channel<T>`, `Sync.AtomicInt32`, `Sync.Mutex`, and `Send`/`Sync` safety (`E0965`) |

---

## Related Documentation

- **[DelSafe Masterclass Course (`00`–`14`)](../course/README.md)** — Progressive, beginner-friendly tutorial curriculum.
- **[Syntax Cheatsheet](../user-guide/SYNTAX_CHEATSHEET.md)** — Condensed 1-page quick card.
- **[Standard Library & Intrinsics](../user-guide/STANDARD_LIBRARY.md)** — All 23 `std/*.dels` modules and built-in intrinsics.
- **[Formal Language Specification](../technical/LANGUAGE_SPECIFICATION.md)** — EBNF grammar and formal semantics.
- **[Plain-English Glossary](../GLOSSARY.md)** — Analogy-driven explanations of compiler and systems terms.
