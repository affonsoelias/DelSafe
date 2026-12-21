# Chapter 06: How to Contribute (Step-by-Step Recipes)

> **In Simple Words:** Ready to change `delsafec` yourself — or understand exactly where a new feature touches the codebase? Here are four practical recipes and the Windows/Linux build loop used every day in this repository.

---

## 1. Building & Testing the Compiler

### Build on Windows (PowerShell)
> **Important Windows Tip:** If VS Code is open with the DelSafe extension, a background `delsafec --lsp` process may lock `bin\delsafec.exe`. Rename the existing binary before rebuilding:

```powershell
if (Test-Path "bin\delsafec.exe") {
    Move-Item "bin\delsafec.exe" ("bin\delsafec.exe.old_" + (Get-Date -Format "HHmmss")) -Force
}
.\build.ps1
```

### Build on Linux / macOS
```bash
chmod +x build.sh && ./build.sh
```

### Fast Targeted Tests
```bash
# Run one test by name across both backends (identical stdout & exit code)
.\bin\delsafec.exe test --diff my_feature_test

# Run with C99 UndefinedBehaviorSanitizer
.\bin\delsafec.exe test my_feature_test --target=c --sanitize=undefined

# Run the full Free Pascal + C99 suite
.\bin\delsafec.exe test --target=all
```

---

## 2. Recipe 1: Adding a New Diagnostic (`E0xxx`, `--explain`, Quick-Fix)

1. **Choose an unused error code** by checking `ListSupportedErrorCodes` at the bottom of `compiler/src/uDelSafeDiagnostics.pas` (e.g., `E0969`).
2. **Raise the error** from `uDelSafeTypeChecker.pas` or `uDelSafeBorrowChecker.pas` via `Error('E0969', 'Clear one-line problem summary', Node.Line, Node.Col);`.
3. **Add `--explain` help** inside `GetErrorExplanation` and register the code in `ListSupportedErrorCodes` in `uDelSafeDiagnostics.pas` (include a short `Failing example` and `Fixed example`).
4. **Optional quick-fix & hint:** Inside `BuildEnrichedDiagnostic`, match `else if ACode = 'E0969' then`, call `Result.AddHelp(...)`, and optionally call `Result.AddSingleEditSuggestion(..., daMachineApplicable, ...)` so `delsafec fix` and VS Code show an automatic quick-fix.
5. **Add a compile-fail test** under `tests/compile_fail/<name>_fail.dels` starting with `// expect-error: E0969`.

---

## 3. Recipe 2: Adding a New Built-In Function

1. **Register symbol (if global):** Add `FGlobalScope.Define(...)` in `compiler/src/uDelSafeSymbols.pas` (skip if handled contextually by receiver type).
2. **Type-check arguments & return type:** Handle `if SameText(Call.Callee, 'MyBuiltin') then` in `TDelSafeTypeChecker.CheckCall` (`compiler/src/uDelSafeTypeChecker.pas`) — check arg count, `--freestanding` restrictions (`CheckFreestandingType`), and mutability if modifying a variable.
3. **Emit Pascal & C99 code:**
   - Add the call + helper emission in `compiler/src/uDelSafeEmitterPascal.pas`.
   - Add the matching C99 expression + runtime helper in `compiler/src/uDelSafeEmitterC.pas`.
4. **Verify parity:** Write a test in `tests/language/` and run `delsafec test --diff <test_name>` to prove both backends match!

---

## 4. Recipe 3: Adding a New Linter Rule

1. Open `compiler/src/uDelSafeLinter.pas`.
2. Add your rule ID (for example `L009` and a kebab-case alias like `unused-foo`) following the existing `L001`–`L008` pattern, respecting `@allow(...)` suppressions.
3. Add a test case under `tests/tooling/` or run `.\bin\delsafec.exe lint` against a sample file, plus `.\build.ps1` to confirm zero regressions.

---

## 5. Recipe 4: Writing Good Tests (`language/` vs. `compile_fail/`)

- **Positive parity tests (`tests/language/<area>/*_test.dels`):**
  - Use `Assert(condition, "clear message");` and print one final summary line (`PrintLn("PASS: ...");`).
  - Run with both `--diff` and `--target=c --sanitize=undefined` to verify bit-level parity and zero UB.
- **Negative safety tests (`tests/compile_fail/*_fail.dels`):**
  - Put `// expect-error: E0xxx` on line 1 (matching the exact code your check emits).
  - Keep each compile-fail test minimal (~10–25 lines) testing **one** broken invariant cleanly.
- **Keep ABI contracts untouched:** Whenever touching record layout, monads, calling conventions, or headers, run `.\bin\delsafec.exe test --diff abi_layout_and_monads_test` to confirm Tiers 1–3 remain stable.
