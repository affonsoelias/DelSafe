# The DelSafe Compiler Internals Book

> **Want to understand how `delsafec` actually works under the hood?** This 7-chapter guide is written in **plain, everyday English** — no PhD in compiler theory required. Every file in `compiler/src/` is explained with simple analogies, diagrams, and concrete reading paths.

*(If any technical term is unfamiliar, check the [Plain-English Glossary](../GLOSSARY.md) at any time.)*

---

## Chapters

| Chapter | Title | What You Will Understand |
| :--- | :--- | :--- |
| **[00. Project Map](00_PROJECT_MAP.md)** | Directory & File Index | Where everything lives (`compiler/`, `std/`, `tests/`, `editors/`, `scripts/`) and what all 30 units in `compiler/src/` + `delsafec.lpr` do. |
| **[01. Life of a Program](01_LIFE_OF_A_PROGRAM.md)** | End-to-End Trace | Following one small 10-line `.dels` program step by step from source text → Tokens → AST → Checks → Lowering → Pascal/C99 → native executable. |
| **[02. Frontend (Lexer & AST)](02_FRONTEND_LEXER_AST.md)** | Reading DelSafe Source | `uDelSafeTokens`, `uDelSafeLexer`, `uDelSafeAST`, `uDelSafeParser`, `uDelSafeCfg`, and `uDelSafeDerives`. |
| **[03. Semantics, Safety & Lowering](03_SEMANTICS_SAFETY.md)** | Enforcing Rules & Simplifying | `uDelSafeSymbols`, `uDelSafeTypeChecker`, `uDelSafeBorrowChecker`, `uDelSafeLowering`, `uDelSafeOptimizer`, `uDelSafeDiagnostics`, and `uDelSafeJSONDiag`. |
| **[04. Backends, ABI & Toolchains](04_BACKENDS_AND_ABI.md)** | Generating Native Code | `uDelSafeEmitterPascal`, `uDelSafeEmitterC`, `uDelSafeHeaderGen`, `uDelSafeToolchain`, `uDelSafeConfig`, and `uDelSafeIncremental`. |
| **[05. Tooling & Ecosystem](05_TOOLING_ECOSYSTEM.md)** | IDE, Packages & Quality | `uDelSafeLSP`, `uDelSafeProject`, `uDelSafeRegistry`, `uDelSafeBindgen`, `uDelSafeFormatter`, `uDelSafeLinter`, `uDelSafeDoc`, `uDelSafeFuzzer`, `uDelSafeBenchmark`, `uDelSafeProfiler`, `uDelSafeUpgrade`. |
| **[06. How to Contribute](06_HOW_TO_CONTRIBUTE.md)** | Practical Recipes | Step-by-step recipes to add an `E0xxx` diagnostic, add a built-in function, add a linter rule, rebuild `delsafec`, and run differential tests. |

---

## Recommended Reading Order

1. **Just browsing the repository?** Read **[00. Project Map](00_PROJECT_MAP.md)** and **[01. Life of a Program](01_LIFE_OF_A_PROGRAM.md)** (15 minutes total).
2. **Debugging a parser or type/borrow error?** Read **[02](02_FRONTEND_LEXER_AST.md)** and **[03](03_SEMANTICS_SAFETY.md)**.
3. **Working on Pascal, C99, `--freestanding`, or ABI stability?** Read **[04](04_BACKENDS_AND_ABI.md)** alongside [ABI & Stability Policy](../technical/ABI_AND_STABILITY.md).
4. **Ready to make your first change?** Follow **[06. How to Contribute](06_HOW_TO_CONTRIBUTE.md)**.
