# DelSafe Plain-English Glossary

> **New to programming or systems languages?** Read this page first! Every technical word in the DelSafe documentation is explained here in everyday language, with a simple analogy and a quick example.

---

## 1. How a Compiler Works

### Compiler
A translator program (`delsafec`) that reads the `.dels` files you write and turns them into a fast native executable (`.exe` on Windows, or an ELF/Mach-O binary on Linux/macOS) before you ever run the program.
- **Analogy:** Writing a recipe in English and translating it into exact kitchen-step instructions so the chef (your CPU) doesn't have to guess or look things up while cooking.

### Transpiler & Backends (`--target=pascal` vs. `--target=c`)
`delsafec` checks all rules first, then translates ("transpiles") your validated program into clean **Object Pascal** (compiled by Free Pascal, the default) or **C99** (compiled by GCC or Clang). Both backends produce genuine machine code with zero garbage collector.

### Lexer & Tokens
The **Lexer** (`uDelSafeLexer.pas`) scans your source text character by character and groups letters and punctuation into meaningful words called **Tokens** — such as `module`, `if`, `42`, `"hello"`, and `:=`.
- **Analogy:** Breaking a sentence into individual words and punctuation marks before checking grammar.

### Parser & AST (Abstract Syntax Tree)
The **Parser** (`uDelSafeParser.pas`) reads those tokens and checks grammar rules (for example, that every `if` ends with `end if;`). It builds an **AST** — a structured tree representing the meaning of your code rather than raw text.

### Symbol Table & Type Checker
The **Symbol Table** (`uDelSafeSymbols.pas`) is the compiler's phonebook of every variable, type, and function currently in scope. The **Type Checker** (`uDelSafeTypeChecker.pas`) verifies that operations make sense — for example, you can't add a `String` to a `Bool` or forget an `if` branch when returning a value.

### Borrow Checker
A compile-time memory safety guard (`uDelSafeBorrowChecker.pas`) that tracks who *owns* a piece of data and who is *borrowing* it, preventing use-after-free, double-free, and conflicting edits before your program even runs.

### Lowering (`TDelSafeLowering`) & Optimizer
**Lowering** (`uDelSafeLowering.pas`) simplifies high-level features (such as `defer`, `errdefer`, `?`, `record with (...)`, and `for..in` loops) into simple, explicit steps shared by *both* the Pascal and C99 backends. The **Optimizer** (`uDelSafeOptimizer.pas`) trims unreachable branches and folds constant math.

### Emitter & Linker
An **Emitter** (`uDelSafeEmitterPascal.pas` or `uDelSafeEmitterC.pas`) prints the lowered AST as `.pas` or `.c` source files. The **Linker** stitches compiled object files and external libraries (like `libcurl`) into your final runnable program.

---

## 2. Memory & Safety Concepts

### Stack vs. Heap
- **Stack:** A super-fast scratchpad managed automatically by function calls. Local numbers (`Int32`) and fixed `record` values live here and disappear automatically when the function returns.
  - **Analogy:** Plates stacked next to the sink — last plate placed on top is the first taken off.
- **Heap:** A larger shared storage room used when data needs to grow dynamically (`String`, `array of T`, `Box<T>`) or outlive one function call. DelSafe automatically cleans up heap allocations using Ownership and `Drop` instead of pausing your program with a Garbage Collector.

### Ownership (`take`)
Every heap-allocated value has **one clear owner** at a time. Passing a value with `take` **moves** ownership to the caller/function — just like handing someone your house keys. Once you give the keys away, you can't walk back inside (`E0382`).

### Borrowing (`borrow` and `mut borrow`)
Instead of giving away ownership, you can lend data temporarily:
- `borrow x` (**read-only lend**): Many readers can look at `x` at the same time, and nobody can change it while borrowed.
- `mut borrow x` (**exclusive edit lend**): Only **one** borrower can edit `x` at a time (`E0499` / `E0502`), preventing surprise changes underneath another reader.

### Lifetime & Provenance (`E0310`)
A value's **lifetime** is how long it stays alive in memory. **Provenance** tracks which original variable a pointer or `Span<T>` came from, so the compiler stops you from returning a view that points to a local variable about to vanish when a function finishes (`E0310`).

### Definite Initialization (`E0381`)
A rule ensuring you never read a local `var` before assigning it on **every** possible branch (or initializing it with `:= Default(T)`).

### Overflow Checks (`--overflow-checks=on|off`)
What happens when a number gets too big for its box (for example, adding `1` to `UInt8(255)`):
- **Checked (default):** Stops safely instead of silently wrapping around.
- **Explicit choices:** `WrappingAdd` wraps like a car odometer (`255 + 1 = 0`), `CheckedAdd` returns `Option<T>`, and `SaturatingAdd` clamps at the maximum (`255 + 1 = 255`).

### `Drop` (Deterministic RAII)
If a `record` owns OS handles, sockets, or memory, implementing `Drop` ensures DelSafe automatically runs your cleanup code the moment that variable leaves scope — predictable down to the exact line of code.

### `unsafe` Block
A clearly marked `unsafe ... end unsafe;` zone required for operations where *you* (not the compiler) verify safety — such as dereferencing raw hardware pointers (`^T`), reading memory-mapped registers (`VolatileRead`), or reading a `union` field.

### Data Race & `Send` / `Sync` (`E0965`)
A **data race** happens when two OS threads touch the same memory at the same time and at least one of them is writing. DelSafe checks arguments sent across `spawn` (`E0965`) so raw unsynchronized pointers or shared mutable borrows require thread-safe wrappers (`Mutex`, `AtomicInt32`, `Channel<T>`) or explicit `unsafe` review.

---

## 3. Types, Views & Error Handling

### Static Typing
Every variable and expression has a known type checked at compile time, catching mismatches immediately (`E0308`) instead of crashing users later.

### `distinct type`
A way to create a brand-new, incompatible type from an existing one — for example `type UserId = distinct Int32;` and `type OrderId = distinct Int32;`. Even though both hold an `Int32` underneath, the compiler prevents accidentally passing a `UserId` where an `OrderId` is expected.

### `Span<T>` & `ReadOnlySpan<T>`
A lightweight, non-owning **"window" `(pointer, length)`** into an existing array or buffer — zero copying and zero heap allocation:
- `Span<T>`: lets you read and edit the elements in that window.
- `ReadOnlySpan<T>`: read-only window (`E0384` if you try to write to it). Great for passing `arr.AsReadOnlySpan()` or `str.AsBytes()` without copying.

### `record` & `record with (...)`
A `record` groups related fields together (like a `struct` in C). **`record with (...)`** makes an updated copy of a record in one clean expression (`let prod := dev with (port: 443);`) without mutating the original.

### `packed record`, Typed Bitfields (`E0967`) & `union`
- **`packed record`**: packs fields tightly byte-for-byte with zero padding gaps, matching hardware layouts across Free Pascal and C99.
- **Typed bitfields** (`present: Bool : 1; pfn: UInt64 : 40;`): packs fields down to exact bit counts inside a `packed record`, verifying at compile time (`E0967`) that bit widths fit their types and total a clean multiple of 8 bits.
- **`union`**: lets two or more fields share the exact same bytes in memory (for example viewing a 64-bit Page Table Entry both as bitfields and as a raw `UInt64`).

### `Option<T>` & `Result<T, E>` (Monads)
Safe alternatives to `nil` crashes and forgotten error codes:
- `Option<T>`: either `Some(value)` (something is there) or `None` (nothing is there).
- `Result<T, E>`: either `Ok(value)` (succeeded) or `Err(error)` (failed with a clear reason).
- The `?` operator unwraps `Ok`/`Some`, or returns `Err`/`None` early from your function automatically.

### `@must_use` (`E0966`)
An attribute (also automatic on `Result<T, E>` and `Task<T>`) warning/erroring (`E0966`) if you call a function and accidentally throw away its return value without inspecting it or explicitly discarding it with `_ := ...`.

### `defer` & `errdefer` (`E0968`)
Cleanup statements registered now to run automatically when the current block/function exits:
- `defer CloseFile(f);` runs on **every** exit (normal return, `break`, `Err`, `raise`).
- `errdefer FreeTempBuf(b);` runs **only** when the routine exits via an error (`Err(...)`, `None`, `?`, or `raise`) — skipped when everything succeeds!

### UFCS (Uniform Function Call Syntax)
Writing `x.Foo(y)` as a clean shortcut for `Foo(x, y)`. Because DelSafe supports UFCS across arrays, spans, records, and `std/` helpers (like `nums.Filter(IsPositive)`), code reads naturally left-to-right without heavy class hierarchies.

### Monomorphization (Generics)
When you write one generic helper like `Sort<T>(...)` or `Filter<T>(...)`, the compiler automatically stamps out specialized, fast native copies for each concrete type you actually use (`Int32`, `String`, etc.) — zero runtime boxing overhead.

---

## 4. Low-Level, Interop & Tooling

### ABI (Application Binary Interface) & Tiers 1–3
While syntax is how code looks to *humans*, **ABI** is the binary contract in memory (byte sizes, struct alignment, CPU registers) so compiled DelSafe functions can talk directly to C libraries (`Tier 1: C-ABI`), bare-metal kernels (`Tier 2: Freestanding`), and Free Pascal/Lazarus units (`Tier 3: Pascal Unit`). See [ABI & Stability Policy](technical/ABI_AND_STABILITY.md).

### Calling Conventions (`extern c`, `stdcall`)
Low-level rules deciding how function arguments and return values travel through CPU registers/stack. Marking a function `export extern c` makes it directly callable from C, Python `ctypes`, Rust, or OS bootloaders (emitting the standard C `cdecl` ABI under the hood).

### FFI (Foreign Function Interface)
Calling code written in another language without rewriting it — `import c`, `extern c`, `import pascal`, and `delsafec bindgen` (which auto-generates DelSafe bindings from `.h` headers or `.pas` units).

### Freestanding / Bare-Metal (`--freestanding`)
Compiling without an operating system, C runtime (`libc`), or heap allocator — used to build OS kernels, bootloaders, drivers, and microcontrollers (such as **Kernel Safira**).

### LSP (Language Server Protocol)
The built-in editor engine (`delsafec lsp`) that powers red squiggles, autocomplete, hover types, go-to-definition (`F12`), inlay hints, and one-click quick-fixes in VS Code.

### Sanitizers (`ASan`, `UBSan`, `TSan`) & Differential Testing (`--diff`)
- **Sanitizers** (`--sanitize=address|undefined|thread`) instrument C99 builds to trap out-of-bounds memory access, undefined behavior, or data races at runtime.
- **Differential Testing** (`delsafec test --diff`) runs every test on **both** the Free Pascal backend and the GCC C99 backend and confirms both produce the exact same output and exit code.
