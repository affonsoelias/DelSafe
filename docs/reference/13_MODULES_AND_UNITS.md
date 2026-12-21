# 13. Modules and Units

Every DelSafe source file is a `module` whose name matches its filename (`E0005`). A file is either an **executable program** (`program Main;`) or a **reusable library unit** (`interface` / `implementation`).

---

## 1. Executable Program (`program Main;`)

```delsafe
module my_app;

import Math;
import Strings as Str;

program Main;
begin
    PrintLn(Str.RepeatText("DelSafe ", 2));
end my_app.
```

- Entry point must be named `program Main;` (`E0002` otherwise).
- Must end with `end my_app.`.

---

## 2. Reusable Library Unit (`interface` / `implementation`)

Any `.dels` file **without** `program Main;` must declare `interface` and `implementation`:

```delsafe
module math_helpers;

interface

const
    SCALE_FACTOR = 10;

type
    Vec2 = record
        public x: Int32;
        public y: Int32;
    end record;

function ScaleValue(v: Int32) return Int32
contract
    require
        v >= 0;
    ensure
        result >= v;

implementation

var
    g_calls: Int32;

function HelperAdd(a, b: Int32) return Int32 is
begin
    return a + b;
end HelperAdd;

function ScaleValue(v: Int32) return Int32 is
begin
    Inc(g_calls);
    return HelperAdd(v * SCALE_FACTOR, 0);
end ScaleValue;

initialization
    g_calls := 0;

finalization
    g_calls := 0;

end math_helpers.
```

### Visibility Rules

- Everything in `interface` is **public** by default — **do NOT write `public function` in `interface`** (`private` is disallowed in `interface`).
- Everything in `implementation` is **private** by default — no redundant module-level `public`/`private` is needed.
- Reserve `public` / `private` specifically for `record` fields and `impl` methods (abbreviated `pub`/`priv` were removed).
- Contracts on exported routines are written once in `interface`, not repeated in `implementation`.
- `initialization` runs once at startup; `finalization` runs once at shutdown (optional).

---

## 3. Imports & Aliasing

- Standard import: `import Math;` or `import my_unit;`
- Aliased import: `import Strings as Str;` (call as `Str.RepeatText(...)` to prevent name clashes).
- C/Pascal FFI imports: `import c "foo.h";`, `import link "libfoo.a";`, `import pascal MyUnit as MU;`.
- Multi-hop re-exported qualifiers are resolved through `delsafe.json` `paths.delsafe`.

---

## 4. Project Configuration (`delsafe.json`) & `--unit` Emission

A project's `delsafe.json` configures module search paths, backend, and freestanding profile:

- `paths.delsafe`: list of source directories searched by `build`, `run`, `check`, `fix`, `lint`, and `test`.
- `outputs.as_unit`: emit modular `.pas` units (Free Pascal) or `.h`/`.c` pairs (C99) when compiling with `--unit`.
- `profile`: `"hosted"` (default) or `"freestanding"` (no libc/RTL).

Minimal `delsafe.json` example:

```json
{
  "name": "my_project",
  "version": "0.1.0",
  "profile": "hosted",
  "paths": {
    "delsafe": ["src"]
  },
  "outputs": {
    "as_unit": false
  }
}
```

```bash
delsafec emit pascal my_unit.dels --unit
delsafec emit c my_unit.dels --unit --freestanding
```

---

## See Also

- [Package Management Guide](../user-guide/PACKAGE_MANAGEMENT.md)
- [CLI Reference Manual](../user-guide/CLI_GUIDE.md)
- [BlaiseVue & Zephyr Integration](../technical/BLAISEVUE_AND_PASCAL_INTEGRATION.md)
