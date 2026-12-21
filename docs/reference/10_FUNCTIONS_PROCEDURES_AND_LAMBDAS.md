# 10. Functions, Procedures, and Lambdas

DelSafe separates routines that return a value (`function ... return T`) from routines that do not (`procedure`). Every routine body starts with `is` and ends with `end <Name>;`.

---

## 1. `procedure` vs. `function ... return T`

- **`procedure`**: no return type; parentheses are optional when there are no parameters.
- **`function`**: **always** declares its return type with `return <Type>` (never `: <Type>`).
- Parameters of the same type can be grouped: `a, b: Int32`.

## 2. Parameter Passing Modes

| Mode | Syntax | Meaning |
| :--- | :--- | :--- |
| Value | `x: T` | Copies small/Copy types; moves owned types |
| Immutable borrow | `borrow x: T` | Shared read-only reference without copying or moving |
| Mutable borrow | `mut borrow x: T` | Exclusive read/write reference |
| Move | `take x: T` | Transfers ownership into the callee (`E0382` if caller reuses it) |
| Output | `out dst: T` | Callee initializes `dst`; caller's variable counts as initialized afterward |

## 3. Contracts (`require` / `ensure`) & `@must_use`

- Attach design-by-contract preconditions and postconditions with `contract require ...; ensure ...;`.
- Contracts are checked at runtime (and can be formally proved with `delsafec verify` using Z3/cvc5).
- Mark important return values with `@must_use` — ignoring the return triggers `E0966` unless explicitly discarded with `_ := Call();`.

## 4. Function Types, `extern c` Callbacks & Lambdas

- **Function types** always use `return Type` (never `: Type`):
  - `type IntOp = function(a, b: Int32) return Int32;`
- **C-ABI function pointers, callbacks, and exports** always use `extern c` (never `cdecl`):
  - `type CCallback = extern c function(code: CInt) return CInt;`
  - `export extern c function MyEntry(x: CInt) return CInt is ... end MyEntry;`
- **Is `stdcall` optional?** **Yes.** Leave it out for all normal C, C++, Python, Rust, and bare-metal code (`extern c` / `export extern c`). Only write `export stdcall` when a Windows 32-bit Win32 API / COM / legacy DLL caller explicitly demands `__stdcall`. See [Chapter 11: FFI](../course/11_FFI_AND_INTEROPERABILITY.md) for the full decision table.
- **Single-expression lambdas** use `=>`:
  - `let addOne := fn(x: Int32) return Int32 => x + 1;`
- **Multi-statement block lambdas** require **`is`** before `[var ...] begin ... end fn`:
  - `let scale := fn(x: Int32) return Int32 is var k: Int32; begin k := 3; return x * k; end fn;`

---

## 5. Complete Example

```delsafe
module functions_lambdas_demo;

type
    IntTransform = function(x: Int32) return Int32;
    CTransform = extern c function(x: CInt) return CInt;

function Identity<T>(val: T) return T is
begin
    return val;
end Identity;

procedure AddToTotal(borrow delta: Int32; mut borrow total: Int32) is
begin
    total += delta;
end AddToTotal;

function ConsumeCount(take n: Int32) return Int32 is
begin
    return n + 1;
end ConsumeCount;

@must_use
function SafeDivide(num, den: Int32) return Int32 is
contract
    require
        den <> 0;
    ensure
        result * den <= num;
begin
    return num div den;
end SafeDivide;

procedure DivRem(a, b: Int32; out q: Int32; out r: Int32) is
begin
    q := a div b;
    r := a mod b;
end DivRem;

function ApplyTwice(f: IntTransform; x: Int32) return Int32 is
begin
    return f(f(x));
end ApplyTwice;

program Main;
var
    q, r, ans: Int32;
begin
    ans := SafeDivide(20, 4);
    Assert(ans = 5);

    DivRem(17, 5, out q, out r);
    Assert((q = 3) and (r = 2));

    // Parameter modes & generics
    var running := 10;
    let delta := 5;
    AddToTotal(borrow delta, mut borrow running);
    Assert(running = 15);
    Assert(ConsumeCount(take running) = 16);
    Assert(Identity<Int32>(42) = 42);

    // Single-expression lambda (=>)
    let addOne := fn(x: Int32) return Int32 => x + 1;
    Assert(ApplyTwice(addOne, 10) = 12);

    // Multi-statement block lambda (mandatory `is`)
    let doublePlusOne := fn(x: Int32) return Int32 is
    var
        tmp: Int32;
    begin
        tmp := x * 2;
        return tmp + 1;
    end fn;
    Assert(doublePlusOne(5) = 11);

    PrintLn("Functions, procedures, and lambdas demo passed.");
end functions_lambdas_demo.
```
