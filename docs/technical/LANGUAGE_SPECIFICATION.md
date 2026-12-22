# Formal Specification of the DelSafe Language (DelSafe)

> **"The clarity, structure, and discipline of Object Pascal with the strict memory safety and modern expressiveness of Rust."**

---

## 1. Overview and Core Principles

**DelSafe** is a compiled, statically and strongly typed systems programming language with deterministic memory management and no garbage collector. Its core pillars are:

1. **Modern Object Orientation (UFCS - Uniform Function Call Syntax):**
   - Pure data modeled via `record` types and algebraic `enum` variants (ADTs).
   - No fragile deep class inheritance or implicit vtables.
   - Any function or procedure whose first parameter is `borrow T`, `mut borrow T`, or `take T` can be called either procedurally (`Inspect(borrow buf)`) or in method style (`buf.Inspect()`).
2. **Syntactic Determinism:** An unambiguous, explicit grammar ideal for human readability, maintenance, and reliable AI code generation and analysis.
3. **Static Memory Safety (Ownership & Borrowing):** Compile-time lifetime and ownership checking eliminates null dereferences, use-after-free bugs, double frees, and data races.
4. **Native Contracts:** Preconditions (`require`) and postconditions (`ensure`) integrated directly into routine signatures (Ada/Eiffel style).
5. **Monadic & Exhaustive Error Handling:** Built-in `Result<T, E>` and `Option<T>` types paired with exhaustive `match` expressions and statements.
6. **Disciplined Structure:** Explicit keywords (`module`, `contract`, `begin ... end`, `if ... then ... else ... end if`, `type`, `record ... end record`, `enum ... end enum`) instead of cryptic symbol soup.

---

## 2. Lexical Elements (Lexer)

### 2.1 Identifiers and Keywords
- **Identifiers:** Begin with an ASCII letter (`a-z`, `A-Z`) or underscore (`_`), followed by letters, digits (`0-9`), or underscores. Uniqueness is enforced case-insensitively (`E0428`) for Free Pascal backend parity (`PascalCase` for types/modules, `camelCase` or `snake_case` for variables and routines).
- **Reserved Keywords:**
  ```text
  and, as, asm, async, await, begin, borrow, break, case, const, contract,
  continue, default, defer, distinct, div, do, downto, else, end, ensure, enum,
  errdefer, except, export, extern, false, finalization, for, function, if, impl,
  implies, import, in, initialization, interface, implementation, is,
  let, match, mod, module, mut, nil, not, of, or, out, packed, private, procedure,
  program, public, raise, record, repeat, require, return, set, shl, shr,
  spawn, struct, take, then, to, trait, true, try, type, union, unsafe, until,
  var, while, with, xor
  ```

### 2.2 Literals
- **Integers:** Decimal (`42`, `100_000`), Hexadecimal (`$FF` or `0xFF`), Binary (`%1010` or `0b1010`).
- **Floating-Point:** `3.14159`, `1.0e-5`.
- **Boolean:** `true`, `false`.
- **Character (`Char`):** Single-quoted: `'a'`, `'\n'`, `'\t'`, `'\b'`, `'\\'`, `'\''`, `'\0'`.
- **String (`String` / `CStr`):** Double-quoted: `"Hello, World!"` (with escapes `\n`, `\t`, `\b`, `\"`, `\\`, `\r`) and interpolated strings `$"Score: {score}"`.

### 2.3 Operators and Punctuation
- **Assignment:** `:=` and compound `+=`, `-=`, `*=`, `/=`, `%=`, `mod=`, `&=`, `|=`, `^=`, `<<=`, `>>=`
- **Relational Operators:** `=` (equal), `<>` (not equal; C-style `!=` is rejected with `E0000`), `<`, `<=`, `>`, `>=`
- **Arithmetic Operators:** `+`, `-`, `*`, `/`, `div`, `mod`
- **Logical & Bitwise Operators:** `and`, `or`, `xor`, `implies` (boolean; no `&&`/`||`), `&`, `|` (pure integer bitwise, higher precedence than comparisons), `not`, `shl`, `shr`, `in`
- **Punctuation:** `;`, `:`, `,`, `.`, `..`, `(`, `)`, `[`, `]`, `<`, `>`, `@`, `^`, `?`
- **Wildcard / Discard:** `_`

### 2.4 Comments
- Single-line: `// Comment until end of line` (and `///` for doc comments)
- Multi-line block: `{ Pascal block comment }` or `/* C-style comment */`

---

## 3. Formal Grammar (EBNF)

### 3.1 File & Module Structure
```ebnf
SourceFile    ::= ModuleDecl ( UnitDecl | ProgramModule )
ModuleDecl    ::= "module" Identifier ";" { ImportDecl }
ImportDecl    ::= "import" [ "c" | "pascal" | "link" ] ModulePath [ "as" Identifier ] ";"

UnitDecl      ::= "interface" { ImportDecl } { TopLevelDecl }
                  "implementation" { ImportDecl } { TopLevelDecl }
                  [ "initialization" { Statement ";" } ]
                  [ "finalization" { Statement ";" } ]
                  "end" Identifier "."

ProgramModule ::= { TopLevelDecl }
                  "program" "Main" ";" [ VarSection ]
                  Block Identifier "."

TopLevelDecl  ::= ConstDecl | TypeDecl | VarSection | FuncDecl | ProcDecl | TraitDecl | ImplDecl
```

*(Modules without `program Main;` must declare `interface ... implementation ... end <ModuleName>.`, and executable modules must name the entry block `program Main;` [`E0002`].)*

### 3.2 Type Declarations
```ebnf
TypeDecl      ::= "type" { [ DeriveAttr ] [ "public" | "private" ] Identifier [ "<" GenericParamList ">" ] "=" TypeDef ";" }
TypeDef       ::= RecordDef | UnionDef | EnumDef | ArrayDef | MapDef | SetDef | SubrangeDef | PointerDef | TupleDef | FuncTypeDef | AliasDef

RecordDef     ::= [ "packed" ] "record" { [ "public" | "private" ] Identifier ":" TypeRef ";" } "end" "record"
UnionDef      ::= [ "packed" ] "union" { [ "public" | "private" ] Identifier ":" TypeRef ";" } "end" "union"
(* Note: `@packed` and `@align(N)` apply to records and unions. Unions only permit POD fields. *)
EnumDef       ::= "enum" EnumVariant { "," EnumVariant } "end" "enum"
                | "(" EnumVariant { "," EnumVariant } ")"
EnumVariant   ::= Identifier [ "(" FieldList ")" ]
FieldList     ::= FieldDef { "," FieldDef }
FieldDef      ::= Identifier ":" TypeRef
TupleDef      ::= "(" TypeRef "," TypeRef { "," TypeRef } ")"
MapDef        ::= "map" "[" TypeRef "]" TypeRef
FuncTypeDef   ::= [ "extern" "c" ]
                  ( ( "function" "(" [ ParamTypeList ] ")" "return" TypeRef )
                  | ( "procedure" [ "(" [ ParamTypeList ] ")" ] ) )

AliasDef      ::= TypeRef
TypeRef       ::= Identifier [ "<" TypeRefList ">" ]
TypeRefList   ::= TypeRef { "," TypeRef }
```

### 3.3 Functions, Procedures, Signatures & Contracts
```ebnf
FuncDecl      ::= "function" Identifier "(" [ ParamList ] ")" "return" TypeRef "is"
                  [ ContractBlock ]
                  [ VarSection ]
                  Block Identifier ";"

ProcDecl      ::= "procedure" Identifier [ "(" [ ParamList ] ")" ] "is"
                  [ ContractBlock ]
                  [ VarSection ]
                  Block Identifier ";"

ParamList     ::= ParamDef { ";" ParamDef }
ParamDef      ::= [ "take" | "borrow" | "mut borrow" ] Identifier { "," Identifier } ":" TypeRef

ContractBlock ::= "contract" [ RequireClause ] [ EnsureClause ]
RequireClause ::= "require" { Expr ";" }
EnsureClause  ::= "ensure"  { Expr ";" }

VarSection    ::= ( "var" | "let" ) { VarDecl ";" }
VarDecl       ::= Identifier { "," Identifier } [ ":" TypeRef ] [ ":=" Expr ]
```

### 3.4 Blocks and Control-Flow Statements
```ebnf
Block         ::= "begin" { Statement ";" } "end"

Statement     ::= Assignment
                | LocalDecl
                | TupleDestruct
                | IfStmt
                | WhileStmt
                | RepeatStmt
                | ForStmt
                | MatchStmt
                | TryStmt
                | UnsafeStmt
                | AsmStmt
                | DeferStmt
                | RaiseStmt
                | BreakStmt
                | ContinueStmt
                | YieldStmt
                | ReturnStmt
                | FuncCall

Assignment    ::= LValue ( ":=" | "+=" | "-=" | "*=" | "/=" | "%=" | "mod=" | "&=" | "|=" | "^=" | "<<=" | ">>=" ) Expr
LocalDecl     ::= ( "let" | "var" ) Identifier [ ":" TypeRef ] ":=" Expr
TupleDestruct ::= ( "let" | "var" ) "(" IdentOrWildcard { "," IdentOrWildcard } ")" [ ":" TupleDef ] ":=" Expr
ReturnStmt    ::= "return" [ Expr ]
BreakStmt     ::= "break"
ContinueStmt  ::= "continue"
YieldStmt     ::= "yield"
RaiseStmt     ::= "raise" Expr
DeferStmt     ::= "defer" Statement
AsmStmt       ::= "asm" RawIntelAssemblyLines "end" "asm"

IfStmt        ::= "if" Expr "then" { Statement ";" }
                  { "else" "if" Expr "then" { Statement ";" } }
                  [ "else" { Statement ";" } ]
                  "end" "if"

WhileStmt     ::= "while" Expr "do" { Statement ";" } "end" "while"
RepeatStmt    ::= "repeat" { Statement ";" } "until" Expr
ForStmt       ::= "for" Identifier ":=" Expr ( "to" | "downto" ) Expr "do" { Statement ";" } "end" "for"
                | "for" Identifier [ "," Identifier ] "in" Expr "do" { Statement ";" } "end" "for"

MatchStmt     ::= "match" Expr "do"
                      { [ "case" ] PatternList [ "if" Expr ] ":" { Statement ";" } }
                  "end" "match"

TryStmt       ::= "try" { Statement ";" } "except" { Statement ";" } "end" "try"
UnsafeStmt    ::= "unsafe" { Statement ";" } "end" "unsafe"
```

### 3.5 Expressions, Calls, Lambdas, and UFCS
```ebnf
Expr          ::= LogicalExpr
LogicalExpr   ::= LogicalOrExpr { "implies" LogicalOrExpr }
LogicalOrExpr ::= LogicalAndExpr { ( "or" | "xor" ) LogicalAndExpr }
LogicalAndExpr::= RelationalExpr { "and" RelationalExpr }
RelationalExpr::= BitwiseOrExpr [ ( "=" | "<>" | "<" | "<=" | ">" | ">=" | "in" ) BitwiseOrExpr ]
BitwiseOrExpr ::= BitwiseAndExpr { "|" BitwiseAndExpr }
BitwiseAndExpr::= AdditiveExpr { "&" AdditiveExpr }
AdditiveExpr  ::= MultiplicativeExpr { ( "+" | "-" ) MultiplicativeExpr }
MultiplicativeExpr ::= UnaryExpr { ( "*" | "/" | "div" | "mod" | "shl" | "shr" ) UnaryExpr }
UnaryExpr     ::= [ "-" | "not" | "@" | "await" | "spawn" | "try" ] PrimaryExpr [ "^" | "?" ]

PrimaryExpr   ::= Literal
                | TupleLiteral
                | ArrayLiteral
                | MapLiteral
                | LambdaExpr
                | Identifier [ "." ( Identifier | IntLiteral ) [ "(" [ CallArgList ] ")" ] ]
                | RecordInstantiation
                | FuncCall
                | MatchExpr
                | "if" Expr "then" Expr "else" Expr
                | "(" Expr ")"

LambdaExpr    ::= "fn" "(" [ ParamList ] ")" [ "return" TypeRef ] ( "=>" Expr | "is" { VarSection } "begin" { Statement ";" } "end" "fn" )
MatchExpr     ::= "match" Expr "do" { [ "case" ] PatternList [ "if" Expr ] ":" Expr ";" } "end" "match"
MapLiteral    ::= "[" ( ":" | Expr ":" Expr { "," Expr ":" Expr } ) "]"
RecordInstantiation ::= Identifier "(" [ ArgList ] ")"
FuncCall      ::= Identifier "(" [ CallArgList ] ")"
CallArgList   ::= CallArg { "," CallArg }
CallArg       ::= [ "take" | "borrow" | "mut borrow" ] Expr
```

---

## 4. Type System and Memory Semantics

### 4.1 Primitive Types
- Signed Integers: `Int8`, `Int16`, `Int32`, `Int64`
- Unsigned Integers: `UInt8`, `UInt16`, `UInt32`, `UInt64`
- Floating-Point: `Float32`, `Float64`
- Boolean: `Bool` (`true` or `false`)
- Text: `Char` and `String` (managed/deterministic memory)
- Pointer-Sized Integers & Raw Strings: `USize`, `ISize`, `CStr`
- C ABI Scalar Aliases: `CChar` (`char`), `CShort` (`short`), `CInt` (`int`), `CUInt` (`unsigned int`), `CLong` (`long` — 4 bytes Windows LLP64 / 8 bytes Linux & macOS LP64), `CULong` (`unsigned long`)
- Empty / Unit: `Void`

### 4.2 Built-In Monadic, View & Concurrency Types
- `Option<T>`:
  - `Some(val: T)`
  - `None`
- `Result<T, E>`:
  - `Ok(val: T)`
  - `Err(err: E)`
- `Span<T>` (`Slice<T>` alias): Non-owning, Copy-semantics `(ptr, len)` view (`SpanFromArray` / `.AsSpan()`, `SpanFromPtr<T>(ptr, len)`, `SubSpan`, `s[i]`, `for x in s`), supported in both hosted and `--freestanding` modes.
- `Task<T>` / `Task<Void>`: Native OS-thread handle produced by `async` routines and `spawn`, resolved via `await`.
- `Channel<T>`: Bounded generic ring-buffer channel (`NewChannel<T>(cap)`, `Send`, `Recv`, `TrySend`, `TryRecv`, `CloseChannel`, `DestroyChannel`).

### 4.3 Ownership & Borrowing Rules

1. **Single Ownership:** Each heap-managed or linear value belongs to one owner variable in scope.
2. **Move (`take`):** Passing a value with `take` transfers ownership to the callee; further use in the caller triggers compile error `E0382`.
3. **Immutable Borrow (`borrow`):** Multiple concurrent shared read-only borrows are permitted.
4. **Mutable Borrow (`mut borrow`):** Exclusive mutable borrow; no other read or write borrow may overlap.
5. **Call-Site Annotations:** When a signature uses explicit `take` or `mut borrow`, callers explicitly annotate ownership transfer or mutation (`take var_name`, `mut borrow var_name`).

---

## 5. First-Class Interoperability (Pascal & C FFI)

DelSafe integrates natively with Free Pascal units and C99 headers/libraries with **explicit typed foreign contracts** (calling an undeclared foreign symbol raises `E0425` — there is no silent `Float64` fallback):

### 5.1 Importing Free Pascal Units (`import pascal`) & External Pascal Classes
Consume units and classes from Free Pascal, Lazarus (`.lpk`), Boss (`boss.json`), or BlaiseVue via `import pascal` (with optional `as Alias` qualification) and typed `extern pascal` / `extern pascal class` signatures (guard with `@cfg(target = "pascal")` when building multi-backend libraries — unguarded Pascal FFI raises `E0701` under `--target=c` or `--target=wasm`):

```delsafe
module PascalExample;

@cfg(target = "pascal")
import pascal SysUtils as PasSys;

@cfg(target = "pascal")
extern pascal function GetTickCount64() return UInt64;

@cfg(target = "pascal")
extern pascal class TStringList from "Classes"
    function Create() return Self;
    procedure Add(borrow line: String);
    function Count() return Int32;
    procedure Free();
end class;
```

Method parameters inside `extern pascal class` map `borrow` -> `const`, `mut borrow` -> `var`, and `out` -> `out`.

### 5.2 Importing C Headers and Libraries (`import c` & `extern c`)
Include C library headers, link libraries (or `.a`/`.lib` static archives), and bind C functions with exact C-ABI scalar/pointer types:

```delsafe
module CExample;

import c "<math.h>";
import link "-lm";

extern c function sqrt(x: Float64) return Float64;

program Main;
var
    root_val: Float64;
begin
    root_val := sqrt(25.0);
    PrintLn("Square root of 25.0 = %f", root_val);
end CExample.
```

### 5.3 C-ABI Hardening, Layout, Variadics, `@link_name`, Static Archives & Headers

- **`@repr(C)` & `@repr(C, packed)`:** Enforces C-ABI struct padding (`{$PACKRECORDS C}` in FPC, natural C struct in C99) or byte-packed layout (`packed record` / `__attribute__((packed))`).
- **Safe `CStr` / `String` Boundary:** Borrowed `CStr` does not implicitly convert to owned `String` (`E0308`); cross explicitly via hosted `CStrToString(cs)` (`nil`-safe `""`) and `StringAsCStr(borrow s)`.
- **C Variadic Declarations (`...`):** Trailing `...` on `extern c` functions (`cdecl; varargs;` in FPC, `, ...` in C99; requires `extern c` with `E0308` and >= 1 fixed parameter with `E0061`).
- **`@link_name("c_symbol")` & `export stdcall`:** Maps a DelSafe routine name to an exact external/exported linker symbol (`__asm__` with automatic `_` prefix under `__APPLE__` in C99; `external ... name` / `public name` / `exports` in FPC). `export stdcall` emits `DELSAFE_STDCALL` in C and `{$IFDEF WINDOWS}stdcall{$ELSE}cdecl{$ENDIF}` in FPC.
- **Static Archive Linking (`.a` / `.lib`):** Declaring `import link "path/to/libfoo.a";` or `extern c "libfoo.a"` resolves archives relative to source/CWD/project root (`{$LINKLIB}` + `-Fl` in FPC; direct archive arguments without `-l` or `pkg-config` in GCC/Clang) and is allowed in `--freestanding` mode.
- **Complete Header Emission (`delsafec emit-header`):** Generates C99/C++ headers with `DELSAFE_API`, `DELSAFE_STDCALL`, `DELSAFE_PACKED`, `DELSAFE_ALIGNED(n)`, `DELSAFE_NORETURN`, exported literal `#define` constants, `DelSafeSpan_<T>` views, `struct`/`union` fixed arrays, `cfn` callback typedefs/params, C99-aligned `borrow`/`mut borrow` params, `, ...`, and `@link_name` symbol names.
- **Automated Binding Generation (`delsafec bindgen`):** Parses C headers via host `clang -Xclang -ast-dump=json -fsyntax-only` or Free Pascal `interface` units (`--pascal` / `-p`, auto-detected for `.pas`/`.pp`/`.inc`) to emit typed DelSafe `.dels` binding modules with `#define` literal and integer constant-expression constants, `@repr(C)`/`packed` records, unions, evaluated enums, `extern c` callbacks, opaque stubs, `import link`, `extern c` / `extern pascal` declarations, and optional `--safe-wrapper` scaffolding (`CStr` ↔ `String`, nullable pointers → `Option<^T>`/`Option<Pointer>`).

---

## 6. Traits and Static Polymorphism

DelSafe favors composition over inheritance using **Traits** and decoupled implementations (`impl ... for ...`) with compile-time static dispatch (*Zero-Cost Abstractions*):

```delsafe
module TraitsExample;

interface

trait Printable
    function Describe(borrow self) return String;
end trait;

type
    Circle = record
        radius: Int32;
    end record;

procedure DisplayElement<T: Printable>(borrow item: T);

implementation

impl Printable for Circle
    function Describe(borrow self) return String is
    begin
        return "Geometric Circle";
    end Describe;
end impl;

// Static polymorphism with trait bound:
procedure DisplayElement<T: Printable>(borrow item: T) is
begin
    PrintLn("Element: %s", item.Describe());
end DisplayElement;

end TraitsExample.
```

---

## 7. OS Networking, HTTPS & Web Standard Library (`std/net`, `std/http`, `std/datetime`, `std/utf8`)

Real OS-level sockets and production web/SaaS primitives built into both compiler backends:
- **Object Pascal Backend:** Uses FPC's native `Sockets` unit (`fpsocket`, `fpbind`, `fplisten`, `fpaccept`, `fpconnect`, `fpsend`, `fprecv`).
- **C99 Backend:** Uses `WinSock2` (`<winsock2.h>`) on Windows and POSIX BSD sockets on Linux/macOS.
- Built-in HTTP server/parser in `std/net.dels`, audited outbound `libcurl` HTTPS client with default-on TLS verification in `std/http.dels`, UTC/Local ISO-8601 `DateTime`/`Duration` arithmetic in `std/datetime.dels`, and strict RFC 3629 `std/utf8.dels`.

---

## 8. Unit Emission & Lazarus Packaging (`delsafec emit pascal --unit` / `--lpk`)

When transpiled in unit mode:
1. Emits `unit <ModuleName>;` in `<ModuleName>.pas` with strict `public`/`private` visibility enforcement and transitive promotion of publicly referenced types.
2. Publicly exports record types, enums, function signatures, and monadic helpers in `interface` (pass `--pascal-helpers` for `{$modeswitch typehelpers}` UFCS dot-notation wrappers, and `--shared-runtime` to factor helpers into `uDelSafeRuntime.pas`).
3. Isolates private declarations and implementations in `implementation`.
4. Generates installable Lazarus `.lpk` packages via `--lpk` (`--pkg-name=<Name>`), ready for immediate import in Free Pascal, Lazarus, and BlaiseVue (`uses <ModuleName>;`).

---

## 9. Low-Level Access, Freestanding Mode & Intel Inline Assembly

DelSafe supports systems programming, drivers, and bare-metal kernels while preserving explicit safety boundaries.

### 9.1 Low-Level Types, Attributes, Intrinsics & Casts
- **Pointer-Sized & C-String Types:** `USize`, `ISize`, `CStr` (null-terminated 0-based C string / `PChar`), and raw pointers `^T` / `Pointer`.
- **Memory Layout, `@uninit` & Unions:** `@repr(C)`, `@repr(C, packed)`, `packed record` / `packed union` / `@packed`, `@align(N)` (power-of-two on records, unions, variables, and routines; on Free Pascal 3.2.2, pass **`--emit-sections-asm`** to `emit pascal --unit --freestanding` to emit companion `<module>_sections.s` files honoring `@section("...")` and `>16`-byte `.bss` alignment with zero warnings, while C99 honors arbitrary power-of-two alignments natively via `_Alignas(N)` / `__attribute__((aligned(N)))`), `@section("...")`, **`@uninit`** (opt-in on mutable `var` declarations for unmanaged, non-`Drop` buffers bypassing `E0381`), `AlignOf(T)` / `AlignOf<T>()`, and `OffsetOf(RecordType, field)`. POD `union` types allow safe direct top-level field writes while gating field reads inside `unsafe` (`E0312`).
- **Bit Manipulation:** `BitMask(w)`, `BitTest(v, b)`, `BitSet(v, b)`, `BitClear(v, b)`, `BitExtract(v, lsb, w)`, and `BitInsert(v, lsb, w, val)`.
- **Zero-Allocation Views (`Span<T>` / `Slice<T>`):** Bounds-checked non-owning views created via `SpanFromArray` / `.AsSpan()`, `unsafe { SpanFromPtr<T>(ptr, len) }`, and `SubSpan` / `.SubSpan()`, supporting `for x in span`, `s[i]`, `.len`, and `.ptr`.
- **Routine Attributes & C-ABI Callbacks:** `@noreturn`, `@naked` (asm-only ISR/boot stubs), and zero-overhead `extern c` function pointer types usable inside `packed record`, fixed arrays, and hardware dispatch tables.
- **Explicit Address/MMIO Access & Atomic Intrinsics:**
  - `PtrFromAddr<T>(addr)`, `AddrOf(ptr)`, `VolatileRead<T>(ptr)`, `VolatileWrite<T>(ptr, val)`, and `expr as TargetType`.
  - Freestanding pointer atomics (`AtomicLoad<T>`, `AtomicStore<T>`, `AtomicExchange<T>`, `AtomicFetchAdd<T>`, `AtomicFetchSub<T>`, `AtomicCompareExchange<T>`) plus safe barrier/spin primitives (`MemoryFence()`, `ReadFence()`, `WriteFence()`, `CompilerFence()`, `CpuRelax()`).
  - Dereferencing (`ptr^`), pointer indexing (`ptr[i]`), `PtrFromAddr<T>(addr)`, `VolatileRead<T>`/`VolatileWrite<T>`, reading `union` fields, `SpanFromPtr<T>`, pointer `Atomic*<T>`, and integer/unrelated-pointer `as` casts to `^T`/`Pointer`/`CStr` are enforced inside `unsafe ... end unsafe;` (`E0312` outside).
- **Direct Routine Pointers & External Assembly:** `@FuncName` yields a raw `Pointer` (or typed `cfn(...)` value) without closure thunk allocation, and `extern asm` (optionally `extern asm "symbol"`) imports symbols from external `.s` assembly objects.

### 9.2 Freestanding / Bare-Metal Profile (`--freestanding`)
- **Activation & Conditional Compilation:** Activated via `--freestanding` on the CLI or `"profile": "freestanding"` in `delsafe.json` (overridable via `--hosted` / `--no-freestanding`). Source blocks may query `@cfg(freestanding)`, `@cfg(hosted)`, or `@cfg(profile = "freestanding")`.
- **Semantic Restrictions (`E0950`):** Forbids managed `String`, dynamic `array of T`, `map`, `Box<T>`, `Task<T>`, `Channel<T>`, `async`/`await`/`spawn`, `try`/`raise`, capturing lambdas, `initialization`/`finalization`, module variable initializers, dynamic FFI libraries, and hosted OS/stdlib built-ins (including `CStrToString` / `StringAsCStr`), while permitting static archives (`.a` / `.lib` / `"static"`).
- **Contract & Panic Lowering:** Pre/post-conditions (`require`/`ensure`) and `Assert` route to `DelSafePanic(msg, fileName, line)`, implemented by the kernel (`export extern c procedure DelSafePanic`).
- **Modular Bare-Metal Emission (`--unit --freestanding`):**
  - **Free Pascal:** Emits `{$mode fpc}{$modeswitch result}{$H-}{$asmmode intel}{$assertions off}{$implicitexceptions off}` with direct `uses` only (no `SysUtils`).
  - **C99:** Emits paired `<module>.h` + `<module>.c` files using `<stdint.h>`, `<stdbool.h>`, `<stddef.h>` with `static` private isolation, zero `libc`, and no synthetic `int main`.

### 9.3 Intel-Syntax Inline Assembly (`asm ... end asm;`)
DelSafe supports hardware-level access via **Intel-Syntax Inline Assembly** blocks:

```delsafe
asm
    mov eax, 42
    add eax, 8
    nop
end asm;
```

- **Free Pascal Backend:** Emits `{$ASMMODE INTEL}` with FPC's native `asm ... end;` block.
- **C99 Hosted Backend:** Emits GNU `.intel_syntax noprefix` / `.att_syntax prefix` inline assembly.
- **C99 Freestanding Backend (`--freestanding`, `-masm=intel`):** Binds in-scope parameters, locals, and `result` to `%[var]` operands (`"r"`, `"=&r"`, `"+r"`), converts `$HEX` literals to `0xHEX`, protects addressing keywords outside brackets (`dword ptr [ptr]`), supports optional `lock` prefixes, and infers register/`"cc"`/`"memory"` clobbers across an expanded safe allowlist of x86_64 system instructions (including `rdmsr`/`wrmsr`, `rdtsc`/`rdtscp`, `pushfq`/`popfq`, `mul`/`div`/`idiv`, `bt`/`bts`/`btr`/`btc`, `bsf`/`bsr`, `cmpxchg`, and `movsxd`). Any unsupported instruction (such as `cpuid`) triggers `E0951`, guiding developers to `extern asm` with `.s` files.

---

## 10. Automatic Derive Metaprogramming (`[derive(...)]`)

DelSafe automatically synthesizes common trait methods for `record` and `enum` types via `[derive(...)]`:

```delsafe
type
    [derive(Debug, JSON, Clone, Equals)]
    Point = record
        x: Float64;
        y: Float64;
    end record;

    [derive(Debug, JSON, Clone, Equals)]
    Status = enum
        Pending,
        Processing,
        Completed
    end enum;
```

### 10.1 Automatically Synthesized Traits
- **`Debug`**: Generates `ToString(borrow self) return String` (`Type { field1: val1, ... }` or `Enum.Variant`).
- **`JSON`**: Generates `ToJSON(borrow self) return String` and `FromJSON(borrow json: String) return Self`.
- **`Clone`**: Generates `Clone(borrow self) return Self` for explicit duplication under borrow checking.
- **`Equals`**: Generates `Equals(borrow self; borrow other: Self) return Bool` for recursive structural equality.

Generated methods work naturally via UFCS:
```delsafe
var p1: Point;
var p2: Point;
p1 := Point(10.5, 20.25);
PrintLn("%s", p1.ToString()); // "Point { x: 10.5, y: 20.25 }"
PrintLn("%s", p1.ToJSON());   // "{"x": 10.5, "y": 20.25}"
p2 := p1.Clone();
if p1.Equals(borrow p2) then
    PrintLn("Equal!");
end if;
```
