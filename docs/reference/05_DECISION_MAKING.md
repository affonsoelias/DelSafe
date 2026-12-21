# 05. Decision Making

DelSafe provides structured conditionals (`if / else if / else`), inline `if` expressions, and Delphi-style pattern matching (`match expr do`) in both statement and expression forms.

---

## 1. `if / else if / else / end if;`

Every `if` statement must close with `end if;`. Conditions must have type `Bool`.

```delsafe
module if_demo;

function ClassifyTemp(celsius: Int32) return String is
begin
    if celsius <= 0 then
        return "freezing";
    else if celsius < 20 then
        return "cool";
    else if celsius < 30 then
        return "warm";
    else
        return "hot";
    end if;
end ClassifyTemp;

program Main;
begin
    Assert(ClassifyTemp(-2) = "freezing");
    Assert(ClassifyTemp(15) = "cool");
    Assert(ClassifyTemp(25) = "warm");
    Assert(ClassifyTemp(35) = "hot");

    // Inline if expression
    let parity := if (4 mod 2) = 0 then "even" else "odd";
    Assert(parity = "even");
    PrintLn($"Parity: {parity}");
end if_demo.
```

---

## 2. Canonical `match expr do` Rules

DelSafe uses one unified, Delphi-style `match` syntax:

- Always `match <expr> do ... end match;` (never `match ... with`).
- Arms are separated by `:` (never `=>`, which is reserved for single-expression lambdas).
- Pattern guards use `if <cond>` (never `when`).
- Payload bindings always use explicit `let`: `Some(let v)`, `Ok(let v)`, `Err(let e)` (never bare `Some(v)`).
- **When to write `case`:**
  - **Optional** on literal, range, and wildcard arms (`200:` and `case 200:` are both valid).
  - **Required** on binding, guard, ADT, and monad arms (`case let c if ...:`, `case Some(let v):`, `case Ok(let v):`, `case Shape.Circle(let r):`).
- **Closing `end match;` vs. `end match`:**
  - As a **statement**, close with `end match;` and write statements directly under each arm (no `begin ... end;`).
  - As an **expression** (e.g., `return match ...` or `let label := match ...`), every arm ends with `;` (never `,`) and the outer statement provides the final `;` after `end match`.

---

## 3. Match Statement vs. Match Expression

```delsafe
module match_demo;

function ClassifyHttp(code: Int32) return String is
begin
    return match code do
        case 200, 201: "OK";
        case 202..299: "ACCEPTED_RANGE";
        case let c if c >= 500: "SERVER_ERR";
        case let c if c >= 400: "CLIENT_ERR";
        case _: "OTHER";
    end match;
end ClassifyHttp;

function ScoreResult(res: Result<Int32, String>) return Int32 is
begin
    return match res do
        case Ok(let v) if v > 50: v * 2;
        case Ok(let v): v + 1;
        case Err(let _msg): -1;
    end match;
end ScoreResult;

program Main;
var
    grade: Int32;
    letter: Char;
    optVal: Option<Int32>;
begin
    Assert(ClassifyHttp(200) = "OK");
    Assert(ClassifyHttp(204) = "ACCEPTED_RANGE");
    Assert(ClassifyHttp(404) = "CLIENT_ERR");
    Assert(ClassifyHttp(503) = "SERVER_ERR");
    Assert(ScoreResult(Ok(80)) = 160);
    Assert(ScoreResult(Ok(10)) = 11);
    Assert(ScoreResult(Err("bad")) = -1);

    // Match statement with multi-statement arm (no begin..end), ranges, and wildcard
    letter := 'B';
    grade := 0;
    var bonus := 0;
    match letter do
        'A':
            grade := 4;
            bonus := 10;
        'B'..'C':
            grade := 3;
            bonus := 5;
        _:
            grade := 0;
            bonus := 0;
    end match;
    Assert((grade = 3) and (bonus = 5));

    // Matching Option<T>
    optVal := Some(12);
    match optVal do
        case Some(let n):
            Assert(n = 12);
        case None:
            Assert(false);
    end match;

    PrintLn("Match demo passed.");
end match_demo.
```

---

## See Also

- [04. Operators and Precedence](04_OPERATORS.md)
- [06. Loops](06_LOOPS.md)
- [03. Data Types](03_DATA_TYPES.md) (`Option<T>` and `Result<T, E>`)
