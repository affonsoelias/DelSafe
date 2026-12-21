# 09. Records, Unions, and Traits

DelSafe uses value-oriented `record` types (with optional `packed` layout and declarative bitfields), `union` types for overlapping layouts, `impl` blocks with UFCS, `trait` interfaces, and `[derive(...)]` metaprogramming.

---

## 1. Records, Visibility & `[derive(...)]`

- Close every record with `end record;`.
- Use `public` and `private` inside `record` and `impl` blocks to control member visibility (abbreviated `pub`/`priv` are rejected).
- Use `[derive(Debug, JSON, Clone, Equals)]` (never `@derive(...)`) to synthesize `ToString()`, `ToJSON()`, `Clone()`, and `Equals(borrow other)`.
- Construct records positionally `Point(1, 2)` or with named fields `ServerCfg(host: "127.0.0.1", port: 8080)`.
- Use **`record with (...)`** for concise copy-update without mutating the original value:
  ```delsafe
  let prod := dev with (host: "0.0.0.0", port: 443);
  ```

---

## 2. `packed record`, Bitfields & `union`

- `packed record` removes alignment padding (matching FPC `packed`/`bitpacked` and C99 `DELSAFE_BITPACKED`).
- Declarative bitfields are valid inside `packed record` with unsigned integers (`UInt8`..`UInt64`) or `Bool : 1`:
  ```delsafe
  type
      FlagsReg = packed record
          enabled: Bool : 1;
          mode: UInt8 : 3;
          reserved: UInt8 : 4;
      end record;
  ```
- `union` / `packed union` overlaps fields at offset `0`. Direct writes are safe; reading a union field requires `unsafe ... end unsafe;`.
- Layout directives: `@align(N)`, `@section("name")`, `@repr(C)`, `@repr(C, packed)`, and intrinsics `SizeOf(T)`, `AlignOf(T)`, `OffsetOf(Rec, field)`.

---

## 3. `impl`, UFCS & `trait`

- Attach methods to a type with `impl TypeName ... end impl;`.
- Define shared behavior with `trait Name ... end trait;` and implement with `impl Name for TypeName ... end impl;`.
- **UFCS (Uniform Function Call Syntax):** any free function `Foo(x, y)` can also be called as `x.Foo(y)`.

---

## 4. Complete Example

```delsafe
module records_traits_demo;

[derive(Debug, JSON, Clone, Equals)]
type
    ServerCfg = record
        host: String;
        port: Int32;
        tls: Bool;
    end record;

    PteWord = packed union
        raw: UInt64;
        loByte: UInt8;
    end union;

    FlagsReg = packed record
        enabled: Bool : 1;
        mode: UInt8 : 3;
        reserved: UInt8 : 4;
    end record;

    CounterBox = record
        public labelText: String;
        private count: Int32;
    end record;

impl CounterBox
    public function Value(borrow self) return Int32 is
    begin
        return self.count;
    end Value;

    public procedure Bump(mut borrow self) is
    begin
        Inc(self.count);
    end Bump;
end impl;

function IsSecure(borrow cfg: ServerCfg) return Bool is
begin
    return cfg.tls;
end IsSecure;

trait Describable
    function Describe(borrow self) return String;
end trait;

impl Describable for ServerCfg
    function Describe(borrow self) return String is
    begin
        return $"{self.host}:{self.port}";
    end Describe;
end impl;

program Main;
var
    dev, prod, copied: ServerCfg;
    pte: PteWord;
    lo: UInt8;
    flags: FlagsReg;
    cb: CounterBox;
begin
    dev := ServerCfg(host: "127.0.0.1", port: 8080, tls: false);
    prod := dev with (host: "0.0.0.0", port: 443, tls: true);
    copied := prod.Clone();

    Assert(dev.port = 8080);
    Assert(prod.tls and prod.Equals(borrow copied));
    Assert(prod.Describe() = "0.0.0.0:443");
    // UFCS: free function IsSecure(borrow prod) called as a method
    Assert(prod.IsSecure());

    // Encapsulated public/private record + impl methods
    cb := CounterBox("hits", 1);
    cb.Bump();
    Assert(cb.Value() = 2);

    // Declarative bitfields inside packed record (1 byte total)
    flags := Default(FlagsReg);
    flags.enabled := true;
    flags.mode := 5;
    Assert((SizeOf(FlagsReg) = 1) and flags.enabled and (flags.mode = 5));

    // Union writes are safe; reads require unsafe
    pte.raw := $0000_0000_0000_00AB;
    unsafe
        lo := pte.loByte;
    end unsafe;
    Assert(lo = $AB);

    PrintLn($"Prod JSON: {prod.ToJSON()}");
end records_traits_demo.
```
