# Change Log

All notable changes to the **DelSafe Programming Language (`delsafe-lang`)** VS Code extension will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this extension adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [1.0.1] - 2026-12-06

### Changed
- **Distinct Block Highlighting (`begin` / outer `end` vs. inner typed `end`)**: Split TextMate block scopes in `syntaxes/delsafe.tmLanguage.json` into:
  - `keyword.control.block.begin-end.dels` (`#FFD700` yellow) for `begin` and outer routine/module closers (`end FuncName;`, `end ModuleName.`).
  - `keyword.control.block.inner-end.dels` (`#F44747` red) for inner typed closers (`end if`, `end while`, `end for`, `end match`, `end try`, `end unsafe`, `end asm`, `end record`, `end union`, `end enum`, `end trait`, `end impl`, `end fn`).
- Bound default token color rules via `contributes.configurationDefaults` in `package.json` (mirrored in workspace `.vscode/settings.json`).

### Added
- **Expanded DelSafe Keyword Coverage**: Added highlighting support for `procedure`, `interface`, `implementation`, `is`, `const`, `pub`, `priv`, `export`, `cdecl`, `stdcall`, `union`, `trait`, `impl`, `unsafe`, `asm`, `try`, `except`, `raise`, `defer`, `repeat`, `until`, `break`, `continue`, `div`, `shl`, `shr`, and `xor`.

### Fixed
- **Bracket-Pair Colorization Conflict**: Removed `["begin", "end"]` from `brackets` and scoped `colorizedBracketPairs` to `()` and `[]` in `language-configuration.json` so VS Code no longer falsely pairs `begin` with inner `end if;` statements.

### Removed
- Consolidated extension maintenance onto `editors/vscode/` by removing the legacy duplicate `ide/vscode/` directory.

---

## [1.0.0] - 2026-11-26

### Added
- **Native Language Server (`delsafec --lsp`)**: Real-time diagnostics, canonical formatting (`Shift+Alt+F` via `textDocument/formatting`), workspace-wide symbol rename (`F2`), Borrow Checker ownership quick-fixes (`Ctrl+.`), standard-library auto-imports (`std.fs`, `std.time`, `std.http`, `std.json`), smart completion (`Ctrl+Space`), hover signatures, and go-to-definition (`F12`).
- **DelSafe TextMate Grammar & Snippets**: Syntax highlighting for `.dels` modules, records, algebraic enums, contracts (`require`/`ensure`), ownership modifiers (`borrow`, `take`, `mut`), monads (`Result`, `Option`, `Ok`, `Err`, `Some`, `None`), numeric bases, and snippets (`snippets/delsafe.json`).
- **Project Commands & Problem Matcher**: Built-in commands to initialize (`delsafe.json`), build, run, compile via Free Pascal or C99/GCC backends, refresh AI-mode diagnostics, and map compiler diagnostics via the `delsafec` problem matcher.
