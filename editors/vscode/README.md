# Official VS Code Extension for DelSafe (DelSafe)

This extension adds full first-class support for the **DelSafe** programming language (`.dels`) in Visual Studio Code and derivatives (Cursor, VSCodium, Windsurf).

---

## Features

1. **High-Performance Native LSP (`delsafec --lsp`):**
   - **Canonical Formatting (`Shift + Alt + F` / `formatOnSave`)**: Direct integration with `textDocument/formatting` powered by `uDelSafeFormatter.pas` (4-space indentation, normalized operators).
   - **Safe Refactoring (`F2` / Rename Symbol)**: Atomic workspace-wide rename via `textDocument/rename` without altering literals or comments.
   - **Quick-Fix Code Actions (`Ctrl + .`)**: Live compiler `TDiagEdit` fixes (`take` -> `borrow`, `.Clone()`, `let` -> `var`, `unsafe` wrapping, typed `end` closers, unused-import removal, and `std.*` auto-imports).
   - **Smart Autocompletion (`Ctrl + Space`)**: Keywords, ownership modifiers, primitive types, monads, and local symbols (`@cfg`-aware).
   - **Hover & Document Outline**: Function signatures, inferred types, ownership semantics tooltips, and `textDocument/documentSymbol` outline navigation.
   - **Go to Definition (`F12`) & Find All References (`Shift + F12`)**: Cross-module navigation via `TASTModule.ModuleFiles`, workspace-wide reference search, and routine-scoped local variable reference lookup.
   - **Inlay Hints, Signature Help & Semantic Tokens**: Inferred `: Type` variable hints, `borrow`/`take`/`mut borrow` parameter cues (UFCS-aware), live `(` / `,` parameter signature help, and compiler-backed semantic token highlighting (`16` token types / `4` modifiers).
   - **Workspace Symbol Search (`Ctrl + T`)**: Fast project-wide symbol jump across both open and unopened `.dels` workspace files.
2. **Full Syntax Highlighting (TextMate Grammar `v1.2.0`):**
   - Distinct block highlighting separating `begin` / outer `end` (yellow `#FFD700`) from inner typed `end` closers (red `#F44747`), with scoped `()`/`[]` bracket pair matching.
   - Dedicated highlighting for canonical Phase 89/90 syntax: `public`/`private` visibility, `extern c`, `[derive(...)]`, `fn`/`=>` lambdas, bitwise `&`/`|`, `///` doc comments, interpolated `$"..."` strings (including `\b` and `\'` escapes), ownership modifiers (`borrow`, `take`, `mut`, `out`), attributes (`@cfg`, `@repr`, `@align`, `@section`, `@uninit`, `@must_use`, ...), `distinct`, `errdefer`, and `async`/`await`/`spawn`.
   - Built-in highlighting for systems/C-ABI types (`ISize`, `USize`, `CStr`, `CChar`..`CULong`, `Pointer`) and monads/views (`Result`, `Option`, `Span`, `ReadOnlySpan`, `Box`, `Task`, `Channel`, `Mutex`).
3. **Smart Snippets:**
   - Generate modules, functions with contracts, records, algebraic enums, and exhaustive `match` blocks cleanly with `Tab`.
4. **Built-In Commands:**
   - `DelSafe: Format Document (Shift+Alt+F)`.
   - `DelSafe: Run Project Tests (All Backends)` (`delsafec test --target=all`).
   - `DelSafe: Auto-Fix Current File` (`delsafec fix`).
   - `DelSafe: Verify Contracts (SMT / Z3)` (`delsafec verify`).
   - `DelSafe: Compile Current File (Pascal Backend)`.
   - `DelSafe: Compile Current File (C99 / GCC Backend)`.
   - `DelSafe: Build Project (Build)` & `DelSafe: Run Project (Run)`.

---

## Local Installation in VS Code

You can install the extension in **under 30 seconds** using either method below:

### Method 1: Direct Copy to Extensions Folder (Recommended)

Open a terminal (PowerShell on Windows) and run:

```powershell
# Create local VS Code extension directory
New-Item -ItemType Directory -Path "$HOME/.vscode/extensions/delsafe-lang" -Force

# Copy extension files
Copy-Item -Path "editors/vscode/*" -Destination "$HOME/.vscode/extensions/delsafe-lang" -Recurse -Force
```

Then restart or reload VS Code (`Ctrl + Shift + P` -> `Developer: Reload Window`). Any `.dels` file will open with full syntax highlighting and tooling enabled!

### Method 2: VSIX Packaging (via `vsce`)

If you have npm's `vsce` tool installed:

```bash
cd editors/vscode
npx @vscode/vsce package --no-dependencies
code --install-extension delsafe-lang-1.2.0.vsix
```

---

## Optional Settings

In your VS Code `settings.json`:

```json
{
  "delsafe.compilerPath": "/path/to/delsafe/bin/delsafec"
}
```
*(On Windows, use `"C:/path/to/delsafe/bin/delsafec.exe"`. If omitted, the extension automatically searches for `bin/delsafec` inside the active workspace).*
