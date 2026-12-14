# Chapter 07: Traits, Generics & Compiler Derivations

> **In Simple Words:** **Traits** let you write a checklist of capabilities (for example, "anything that knows how to `PrintInfo`"), while **Generics** (`Box<T>`, `Sort<T>`) let you write a helper function once and have the compiler automatically generate a fast, specialized copy for each real type (**Monomorphization**) — zero runtime cost!

DelSafe achieves safe code reuse and polymorphism through **Traits** (interfaces without class inheritance) and **Generics with Trait Bounds**.

---

## 1. Defining Traits

A `trait` defines a contract of method signatures:

```delsafe
module traits_demo;

interface

trait Printable
    procedure PrintInfo(borrow self);
end trait;

trait AreaCalculable
    function GetArea(borrow self) return Float64;
end trait;

implementation

end traits_demo.
```

---

## 2. Implementing Traits (`impl`)

Types explicitly implement traits using the `impl` block:

```delsafe
type
    Circle = record
        radius: Float64;
    end record;

    Square = record
        side: Float64;
    end record;

impl AreaCalculable for Circle
    function GetArea(borrow self) return Float64 is
    begin
        return 3.14159 * self.radius * self.radius;
    end GetArea;
end impl;

impl AreaCalculable for Square
    function GetArea(borrow self) return Float64 is
    begin
        return self.side * self.side;
    end GetArea;
end impl;
```

---

## 2b. Inherent `impl` Blocks & Associated Functions

Types can also define methods and constructors directly via inherent `impl Type` blocks without declaring a separate trait:

```delsafe
type
    Vector2D = record
        x: Int32;
        y: Int32;
    end record;

impl Vector2D
    function New(ax, ay: Int32) return Self is
    begin
        return Vector2D(ax, ay);
    end New;

    function Add(borrow self; other: Self) return Self is
    begin
        return Vector2D(self.x + other.x, self.y + other.y);
    end Add;
end impl;
```

Call static associated functions with `Type.Method(...)` (`Vector2D.New(3, 4)`) and instance methods with dot notation (`v1.Add(v2)`).

---

## 3. Generics & Trait Bounds

You can write generic functions constrained by traits using `<T: Trait>` bounds:

```delsafe
procedure DisplayArea<T: AreaCalculable>(borrow shape: T) is
begin
    PrintLn("Calculated area: " + FloatToStr(shape.GetArea()));
end DisplayArea;
```

### Multi-Parameter Generic Records

Records can also declare multiple type parameters (`Pair<T, U>`), which the compiler monomorphizes cleanly for every concrete combination:

```delsafe
type
    Pair<T, U> = record
        first: T;
        second: U;
    end record;
```

---

## 4. Automatic Compiler Derivations (`[derive(...)]`)

Writing boilerplate for serializing, cloning, or printing structures is error-prone. DelSafe includes a compile-time derivation engine:

```delsafe
[derive(Debug, JSON, Clone, Equals)]
type
    Player = record
        id: Int32;
        nickname: String;
        score: Int32;
    end record;
```

When annotated with `[derive(...)]`, the compiler automatically generates:

1. **`Debug` (`ToString()`):**
   ```delsafe
   p.ToString() // "Player { id: 1, nickname: Alice, score: 9500 }"
   ```
2. **`JSON` (`ToJSON()` and `FromJSON()`):**
   ```delsafe
   let raw := p.ToJSON(); // "{\"id\": 1, \"nickname\": \"Alice\", \"score\": 9500}"
   let restored := Player.FromJSON(raw);
   ```
   `[derive(...)]` also supports `Char`, nested `Record` and `Enum` types, `Option<T>`, `Result<T, E>`, subranges, and fixed/dynamic `array` fields (`Debug`, `JSON`, `Equals`).
3. **`Clone` (`Clone()`):**
   Deep copy of the record with independent ownership.
4. **`Equals` (`Equals(borrow other)`):**
   Field-by-field equality comparison returning a `Bool`.

### Working Example:

```delsafe
module derives_example;

[derive(Debug, JSON, Clone, Equals)]
type
    Item = record
        code: String;
        price: Float64;
    end record;

program Main;
var
    it1: Item;
    it2: Item;
    it_clone: Item;
    json_repr: String;
begin
    it1 := Item("SKU-994", 49.90);
    it2 := Item("SKU-994", 49.90);
    it_clone := it1.Clone();

    // Debug output:
    PrintLn("Debug repr: " + it1.ToString());

    // JSON serialization:
    json_repr := it1.ToJSON();
    PrintLn("JSON format: " + json_repr);

    // Equality:
    if it1.Equals(borrow it2) then
        PrintLn("it1 and it2 are structurally identical!");
    end if;
end derives_example.
```

---

## 5. Summary & Hands-On Exercise
1. Traits decouple interface definitions from data representations.
2. Trait bounds `<T: Bound>` enable zero-cost generic dispatch (monomorphization).
3. The `[derive(...)]` attribute eliminates boilerplate for debugging, JSON serialization, deserialization (`FromJSON`), cloning, and comparisons.

**Exercise:** Add `[derive(Debug, JSON, Equals)]` to a `Product` record, serialize it with `.ToJSON()`, parse it back with `Product.FromJSON(...)`, and compare with `.Equals(borrow ...)`.

➡️ **Next:** **[Chapter 08: Error Handling & Cleanup](08_ERROR_HANDLING_RESULT_OPTION.md)**
