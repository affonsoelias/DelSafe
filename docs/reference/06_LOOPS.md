# 06. Loops

DelSafe supports three loop families: `for` (`to`, `downto`, `in`), `while`, and `repeat ... until`, along with `break` and `continue`.

---

## 1. Counting `for` Loops (`to` / `downto`)

- `for i := a to b do` increments `i` from `a` through `b` (inclusive).
- `for i := b downto a do` decrements `i` from `b` down to `a` (inclusive).
- Every `for` loop closes with `end for;`.

## 2. Collection `for .. in` Loops

`for item in collection do ... end for;` works with:

- Fixed-size arrays (`array[N] of T`)
- Dynamic arrays (`array of T`)
- Slices (`Span<T>` and `ReadOnlySpan<T>`)
- Strings (`String` — iterates each `Char`)
- Maps (`map[K]V` — either `for k in m do` for keys or `for k, v in m do` for key-value pairs)

## 3. `while .. do` and `repeat .. until`

- `while cond do ... end while;` evaluates `cond` **before** each iteration (0 or more runs).
- `repeat ... until cond;` evaluates `cond` **after** each iteration (always runs at least once; stops when `cond` becomes `true`).

---

## 4. Complete Example (`for`, `for..in`, `while`, `repeat`, `break`, `continue`)

```delsafe
module loops_demo;

program Main;
var
    sumUp: Int32;
    sumDown: Int32;
    oddSum: Int32;
    nums: array of Int32;
    word: String;
    aCount: Int32;
    whileCount: Int32;
    repCount: Int32;
begin
    // Counting up
    sumUp := 0;
    for i := 1 to 5 do
        sumUp += i;
    end for;
    Assert(sumUp = 15);

    // Counting down with break
    sumDown := 0;
    for i := 5 downto 1 do
        if i = 2 then
            break;
        end if;
        sumDown += i;
    end for;
    Assert(sumDown = 12);

    // Skipping iterations with continue
    oddSum := 0;
    for i := 1 to 10 do
        if (i mod 2) = 0 then
            continue;
        end if;
        oddSum += i;
    end for;
    Assert(oddSum = 25);

    // Iterating a dynamic array and a string
    nums := [2, 4, 6];
    let mutTotal := 0;
    var accTotal := mutTotal;
    for val in nums do
        accTotal += val;
    end for;
    Assert(accTotal = 12);

    word := "banana";
    aCount := 0;
    for ch in word do
        if ch = 'a' then
            Inc(aCount);
        end if;
    end for;
    Assert(aCount = 3);

    // while loop
    whileCount := 0;
    while whileCount < 4 do
        Inc(whileCount);
    end while;
    Assert(whileCount = 4);

    // repeat..until (always executes at least once)
    repCount := 100;
    repeat
        Inc(repCount);
    until repCount > 50;
    Assert(repCount = 101);

    PrintLn("Loops demo passed.");
end loops_demo.
```

---

## 5. Ownership & Borrow Rules Inside Loops (`E0382`)

The borrow checker analyzes loops soundly: moving a non-`Copy` owned value (like a `Box<T>` or `String` passed via `take`) inside a loop body without reassigning it triggers **`E0382`**, preventing use-after-move on the next iteration. Pass values by `borrow` or `mut borrow` when reading or updating them across iterations.

See [12. Memory Management](12_MEMORY_MANAGEMENT.md) for details.
