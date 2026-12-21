# Chapter 06: Records, Copy-Update & UFCS Pipelines

> **In Simple Words:** Instead of tangled class inheritance trees, DelSafe groups data in clean **Records** (`record`), lets you call helper functions naturally with dot syntax (`user.Area()`, called **UFCS**), updates immutable configs cleanly with `record with (...)`, and filters/maps collections using simple typed helpers.

DelSafe provides a modern, high-performance approach to **Object-Oriented Programming (OOP)**. Instead of relying on heavyweight classes and fragile inheritance trees, DelSafe follows the proven architectural paradigm of modern systems languages (such as Rust, Go, and Ada 2012): **Composition over Inheritance**, **Value-Type Records**, and **Uniform Function Call Syntax (UFCS)**.

---

## 1. The Object-Oriented Philosophy of DelSafe

In classic object-oriented languages (like Java, C++, or pre-2000 Delphi), OOP is built around classes with inheritance (`class Car extends Vehicle`):

### Why DelSafe Rejects Classic Class Inheritance:
1. **The Fragile Base Class Problem:** Modifying a base class silently breaks assumptions in derived subclasses throughout the codebase.
2. **Virtual Method Indirection (vtable penalties):** Every virtual call requires pointer chasing, destroying CPU instruction caches and branch prediction.
3. **Forced Heap Allocation & Garbage Collection:** Classic objects live in the heap, causing memory fragmentation and GC pauses.
4. **State Bloat:** Subclasses inherit every internal field of their ancestors, creating tightly coupled, bloated data structures.

### The DelSafe Solution:
DelSafe satisfies all fundamental pillars of OOP with **Zero-Cost Abstractions**:

| OOP Pillar | Classic OOP (Java / Delphi) | Modern DelSafe OOP |
| :--- | :--- | :--- |
| **Encapsulation & State** | Heap-allocated `class` | Stack-allocated **`record`** (contiguous, predictable, 0 GC) |
| **Methods & Behavior** | Methods inside class body | **UFCS** (`instance.Method()`) with explicit ownership |
| **Polymorphism** | `virtual` / `override` vtables | **`trait`** contracts & Generics with Trait Bounds |
| **Code Reuse** | Subclassing (`class B : A`) | **Composition** (nesting records) & `[derive(...)]` |
| **Visibility** | `private` / `protected` / `public` | Unit `interface`/`implementation` sections, plus `public`/`private` inside `record` and `impl` |

---

## 2. Encapsulation: Declaring Records & Constructors

A `record` represents the object's encapsulated state. Fields are laid out contiguously in memory:

```delsafe
module geometry;

type
    Point = record
        x: Float64;
        y: Float64;
    end record;

    // Composition: Rectangle encapsulates a Point for its origin
    Rectangle = record
        origin: Point;
        width: Float64;
        height: Float64;
    end record;
```

### Positional & Named Constructors, and `Default(T)`
Every record automatically provides both positional and named-field constructors, plus zero-initialization via `Default(T)`:

```delsafe
program Main;
var
    pt, origin: Point;
    rect: Rectangle;
begin
    pt := Point(10.0, 20.0);
    origin := Default(Point);
    rect := Rectangle(width: 100.0, height: 50.0, origin: pt);

    PrintLn("Origin: (" + FloatToStr(rect.origin.x) + ", " + FloatToStr(rect.origin.y) + ")");
    PrintLn("Width: " + FloatToStr(rect.width));
end geometry.
```

---

## 3. Methods & Uniform Function Call Syntax (UFCS)

In traditional languages, there is a rigid divide between procedural functions (`CalculateArea(rect)`) and methods (`rect.CalculateArea()`).

In DelSafe, **UFCS unifies both worlds**: any function whose first parameter receives the record (either by `borrow`, `mut borrow`, or `take`) can be called using standard object-oriented dot-syntax:

$$\text{Function}(x, y) \iff x.\text{Function}(y)$$

### Defining Read-Only and Mutating Methods:

```delsafe
module shapes;

type
    Circle = record
        radius: Float64;
    end record;

// Read-Only Method: Takes an immutable borrow of self
function Area(borrow self: Circle) return Float64 is
begin
    return 3.1415926535 * self.radius * self.radius;
end Area;

// Read-Only Method: Computes perimeter
function Perimeter(borrow self: Circle) return Float64 is
begin
    return 2.0 * 3.1415926535 * self.radius;
end Perimeter;

// Mutating Method: Takes an exclusive mutable borrow of self
procedure Scale(mut borrow self: Circle; factor: Float64) is
begin
    self.radius := self.radius * factor;
end Scale;

program Main;
var
    c: Circle;
    a: Float64;
begin
    c := Circle(10.0);

    // Calling methods with natural OO dot-notation:
    a := c.Area();
    PrintLn("Initial area: " + FloatToStr(a));
    PrintLn("Perimeter: " + FloatToStr(c.Perimeter()));

    // Mutating method call (guaranteed safe by the Borrow Checker):
    c.Scale(2.0);
    PrintLn("Scaled area: " + FloatToStr(c.Area()));

    // Both syntax forms are identical under the hood:
    // c.Area() <===> Area(c)
end shapes.
```

### The Architectural Benefits of UFCS:
1. **Zero Runtime Overhead:** Direct function calls without vtables or pointer overhead.
2. **Open Extensibility:** You can add new methods to *any* record type (even types from third-party libraries) without altering the original record definition!
3. **First-Class Tooling & IDE Autocomplete:** The DelSafe LSP and IDEs discover all available functions for any record type when you type `.`.

---

## 4. Composition Over Inheritance

Rather than creating fragile inheritance hierarchies like `Vehicle -> MotorVehicle -> Car`, DelSafe models domains by composing independent, reusable components:

```delsafe
module vehicle_system;

type
    Engine = record
        horsepower: Int32;
        is_running: Bool;
    end record;

    GPS = record
        latitude: Float64;
        longitude: Float64;
    end record;

    // Car is composed of an Engine and a GPS unit
    Car = record
        model: String;
        engine: Engine;
        navigation: GPS;
    end record;

procedure Start(mut borrow self: Engine) is
begin
    self.is_running := true;
end Start;

procedure Drive(mut borrow self: Car) is
begin
    self.engine.Start();
    PrintLn(self.model + " is driving smoothly!");
end Drive;

program Main;
var
    my_car: Car;
begin
    my_car := Car("DelSafe GT", Engine(450, false), GPS(-23.5505, -46.6333));
    my_car.Drive();
end vehicle_system.
```

---

## 5. Automatic Derivations on Objects (`[derive(...)]`)

To eliminate tedious boilerplate, records can automatically derive fundamental object behaviors at compile time:

```delsafe
[derive(Debug, JSON, Clone, Equals)]
type
    Account = record
        id: Int64;
        owner: String;
        balance: Float64;
    end record;
```

The compiler synthesizes:
- **`Debug` (`acc.ToString()`):** Formats the object into a readable debug representation.
- **`JSON` (`acc.ToJSON()` / `Account.FromJSON(raw)`):** Serializes and deserializes records using valid JSON strings.
- **`Clone` (`acc.Clone()`):** Deep-copies the object with independent memory ownership.
- **`Equals` (`acc.Equals(borrow other)`):** Compares all fields for equality.

> **Tip:** You can also group associated constructors and methods directly inside `impl Type ... end impl;` blocks, covered in the next chapter.

---

## 6. Immutable Copy-Update (`record with (...)`) & UFCS Collection Pipelines

### 6.1 Updating Records Without Mutating the Original (`with (...)`)
When working with immutable `let` bindings or configuration structs, `record with (...)` creates a new **copy** of the record while overriding only the fields you name — the original record is never modified:

```delsafe
let dev   := ServerConfig(host: "127.0.0.1", port: 8080, tls: false, workers: 2);
let stage := dev with (port: 8443, tls: true);
let prod  := stage with (host: "0.0.0.0", port: 443) with (workers: 16);

// `dev` stays completely unchanged: host="127.0.0.1", port=8080, tls=false, workers=2
// `stage` keeps host="127.0.0.1", workers=2 and overrides port=8443, tls=true
// `prod` chains another `with (...)` update to set workers=16
```

You can also encapsulate internal `record` fields with `public` and `private` (so callers in other modules must go through your `impl` methods instead of mutating internal state directly):

```delsafe
type
    Account = record
        public owner: String;
        private balance: Int64;
    end record;

impl Account
    public function Open(owner: String; initial: Int64) return Self is
    begin
        return Account(owner, initial);
    end Open;

    public function Balance(borrow self) return Int64 is
    begin
        return self.balance;
    end Balance;
end impl;
```

### 6.2 UFCS Functional Helpers (`std/collections.dels`)
Import `Collections` to chain clean, zero-macro functional operations over `array of T` or `ReadOnlySpan<T>` (`*Span` variants):
- `Filter` / `FilterSpan`, `Map` / `MapSpan`, `Find` / `FindSpan`, `Any` / `AnySpan`, `All` / `AllSpan`, `Fold` / `FoldSpan`.

```delsafe
import Collections;

function IsAdult(age: Int32) return Bool is begin return age >= 18; end IsAdult;
function SumAge(acc, age: Int32) return Int32 is begin return acc + age; end SumAge;

// Inside Main:
let ages := [12, 21, 17, 34];
let adults := ages.Filter(IsAdult);
let total := adults.Fold(0, SumAge); // 55
```

---

## 7. Summary & Hands-On Exercise

1. **DelSafe is data-oriented**, favoring **Composition, Stack Records, `record with (...)`, and UFCS** over fragile class inheritance.
2. **Records** provide contiguous, cache-friendly value semantics with zero garbage collection overhead.
3. **UFCS** enables clean `instance.Method()` dot-syntax for both user records and `std/collections` functional helpers (`Filter`, `Map`, `Find`, `Any`, `All`, `Fold`).
4. **Borrow Checker integration** ensures that methods taking `mut borrow self` can never suffer from data races or concurrent aliasing bugs.

**Exercise:** Declare a `Config` record with 3 fields, create a `let base := ...;` instance, derive `prod := base with (...)` changing only 1 field, and verify `base` stays unchanged.

➡️ **Next:** **[Chapter 07: Traits, Generics & Compiler Derivations](07_TRAITS_GENERICS_AND_DERIVES.md)**
