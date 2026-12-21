# 08. Sets and Maps

DelSafe includes both compact Pascal **bit-sets** (`set of`) and associative **hash maps** (`map[K]V`).

---

## 1. Pascal Sets (`set of`)

A set stores a compact bitmask of ordinal values (enums or subranges).

| Operation | Syntax | Meaning |
| :--- | :---: | :--- |
| Literal | `[ReadPerm, ExecPerm]` | Set containing listed members |
| Membership | `ReadPerm in perms` | Returns `Bool` (`true` if present) |
| Union | `a + b` | Elements in `a` or `b` |
| Intersection | `a * b` | Elements in both `a` and `b` |
| Difference | `a - b` | Elements in `a` and not in `b` |

> **Dual-backend note:** `+`, `*`, `-`, and `in` compile cleanly on both Free Pascal and GCC C99.

---

## 2. Associative Maps (`map[K]V`)

Maps store key-value pairs (such as `map[String]Int32` or `map[Int32]String`).

| Operation | Syntax | Behavior |
| :--- | :--- | :--- |
| Insert / Update | `m["Alice"] := 10;` | Inserts or overwrites key |
| Compound update | `m["Alice"] += 5;` | Updates existing entry |
| Lookup | `m["Alice"]` | Returns value (or zero/empty default if missing) |
| Membership | `m.Contains("Alice")` | Returns `Bool` |
| Size | `m.Count()` / `m.Length()` | Number of stored entries |
| Delete | `m.Remove("Bob")` | Deletes entry if present |
| Clear | `m.Clear()` | Removes all entries |
| Iterate keys | `for k in m do ... end for;` | Visits each key |
| Iterate pairs | `for k, v in m do ... end for;` | Visits each key and value |

---

## 3. Complete Example

```delsafe
module sets_and_maps_demo;

type
    Permission = enum
        ReadPerm,
        WritePerm,
        ExecPerm
    end enum;
    PermSet = set of Permission;

program Main;
var
    basePerms, extraPerms, unionPerms, interPerms, diffPerms: PermSet;
    scores: map[String]Int32;
    totalScore: Int32;
begin
    // Sets
    basePerms := [ReadPerm, WritePerm];
    extraPerms := [WritePerm, ExecPerm];

    unionPerms := basePerms + extraPerms;
    interPerms := basePerms * extraPerms;
    diffPerms := basePerms - extraPerms;

    Assert((ReadPerm in unionPerms) and (WritePerm in unionPerms) and (ExecPerm in unionPerms));
    Assert((WritePerm in interPerms) and (not (ReadPerm in interPerms)));
    Assert((ReadPerm in diffPerms) and (not (WritePerm in diffPerms)));

    // Maps
    scores["Alice"] := 10;
    scores["Bob"] := 25;
    scores["Alice"] += 5;

    Assert(scores.Count() = 2);
    Assert(scores.Contains("Alice"));
    Assert(not scores.Contains("Carol"));
    Assert(scores["Alice"] = 15);
    Assert(scores["Missing"] = 0);

    totalScore := 0;
    for k, v in scores do
        if k <> "" then
            totalScore += v;
        end if;
    end for;
    Assert(totalScore = 40);

    scores.Remove("Bob");
    Assert(scores.Count() = 1);
    scores.Clear();
    Assert(scores.Count() = 0);

    PrintLn("Sets and maps demo passed.");
end sets_and_maps_demo.
```
