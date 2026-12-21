# Chapter 00: Programming & Memory Fundamentals (Zero Prerequisites)

> **Never written a compiled language before?** Or maybe words like *compiler*, *stack*, *heap*, *borrow*, or *ABI* sound intimidating? Take 10 minutes to read this page first. Everything here is explained in everyday English — zero prior systems knowledge needed.

*(Any time you bump into an unfamiliar word later, check the [Plain-English Glossary](../GLOSSARY.md).)*

---

## 1. What Does a Compiler (`delsafec`) Actually Do?

When you write a program in Python or JavaScript, an **interpreter** reads your code line by line while the program is running. That makes starting quick, but the computer has to figure out types and translate instructions over and over while running.

A **compiler** like `delsafec` works more like translating a cookbook **before** anyone steps into the kitchen:

```text
  Your Code (.dels)
         │
         ▼
  1. Lexer & Parser   ──▶ Checks spelling and grammar (e.g. every `if` ends with `end if;`)
         │
         ▼
  2. Type & Borrow    ──▶ Checks types, uninitialized vars, ownership, and safety rules
     Checker              (catches bugs BEFORE your program can ever crash a user!)
         │
         ▼
  3. Lowering         ──▶ Simplifies high-level conveniences (defer, errdefer, ?, loops)
         │
         ▼
  4. Backend          ──▶ Translates to Object Pascal (FPC) or C99 (GCC/Clang)
         │
         ▼
  5. Native Binary    ──▶ Standalone machine code (.exe / Linux binary) — fast, zero GC
```

Because every check happens **up front** during compilation:
- Your finished executable starts in milliseconds with **no runtime interpreter** and **no Garbage Collector pauses**.
- Bugs like typos, type mismatches, forgotten errors, and dangling pointers are caught **on your screen while coding**, instead of exploding in production.

---

## 2. Why Does DelSafe Compile to Free Pascal or C99?

Most new languages invent a brand-new machine-code generator from scratch (which takes years to stabilize across Windows, Linux, macOS, ARM64, and WebAssembly). Instead, DelSafe checks all safety rules itself and then **emits clean Free Pascal (default) or C99** (using GCC, Clang, or `zig cc`).

This gives you two huge practical wins:
1. **Instant portability everywhere:** If FPC, GCC, Clang, or `zig cc` runs on a platform — from desktop Windows/Linux to Raspberry Pi ARM64, WebAssembly, or bare-metal OS kernels — DelSafe runs there too.
2. **Inspectable output:** You can pass `--stdout` or look inside `generated/pascal/` or `generated/c/` at any time to see the exact human-readable code DelSafe produced.

---

## 3. How Computer Memory Works: Stack vs. Heap

To understand DelSafe's safety rules, you only need one mental picture of computer memory: **two storage spaces**.

| Storage Space | Everyday Analogy | Speed & Lifetime | What Lives Here in DelSafe |
| :--- | :--- | :--- | :--- |
| **The Stack** | A neat stack of sticky notes on your desk | **Instant.** Created when a function starts, automatically swept away when it returns. | `Int32`, `Float64`, `Bool`, small fixed `record`s, `array[8] of Int32`, `Span<T>`. |
| **The Heap** | A shared warehouse down the hall | **Flexible.** Can grow to any size or outlive one function, but someone must return the key (`Free`) when done. | `String`, dynamic `array of T`, `map[K]V`, `Box<T>`. |

### Why Other Languages Crash or Pause (and How DelSafe Avoids Both)
- **C / C++:** Let you manage the warehouse manually. If you forget to return a key -> **memory leak**. If you return a key twice -> **double free crash**. If you walk back into the room after returning the key -> **use-after-free security bug**.
- **Python / Java / Go / C#:** Hire a full-time warehouse janitor (**Garbage Collector**) that periodically pauses or scans memory to guess what is safe to throw away.
- **DelSafe (Ownership & Borrowing):** Uses **simple compile-time rules** so the compiler *knows* the exact owner of every warehouse box, automatically cleans it up when the owner finishes (`Drop`), and forbids reading stale pointers — **zero manual `free()` bugs AND zero Garbage Collector pauses**.

---

## 4. The Four Safety Shields Working Behind the Scenes

When `delsafec` compiles your code, it protects you automatically with four shields:

1. **No Uninitialized Garbage (`E0381`):** If you declare `var total: Int32;` without a starting value and try to read it on a branch where it wasn't assigned, the compiler refuses to build until you initialize it (`:= 0` or `:= Default(Int32)`).
2. **No Forgotten Errors (`Result`, `Option`, `@must_use`):** Instead of crashing on `null` or silently ignoring failed calls, DelSafe models "might be missing" as `Option<T>` and "might fail" as `Result<T, E>`, and won't let you accidentally ignore a `Result` (`E0966`).
3. **No Overflow Surprises (`--overflow-checks`):** Arithmetic traps overflow safely by default (`on`), or lets you choose `WrappingAdd`, `WrappingSub`, or `WrappingMul` explicitly for modular wrap-around math.
4. **Clear Ownership (`take`, `borrow`, `mut borrow`):**
   - `borrow x`: "Look at `x`, don't change it." (Safe for many readers at once.)
   - `mut borrow x`: "Temporarily hold the only edit pen for `x`." (One writer at a time.)
   - `take x`: "Move `x` to someone else permanently." (You can't touch `x` afterward.)

---

## 5. How DelSafe Compares (In Plain Words)

- **Compared to Python:** You write a little more upfront (types and `end if;`), and in return your code runs **10x–100x faster** as a single native `.exe`/binary, and bugs are caught before running.
- **Compared to Free Pascal / Delphi:** Very familiar structured readability (`begin ... end`), now upgraded with modern safety (no `nil` crashes, borrow checker, `Result<T, E>`, `errdefer`, C99 backend, and WebAssembly).
- **Compared to C:** Same hardware speed, same C ABI compatibility, and same OS kernel power — without buffer overflows, silent use-after-free, or manual header maintenance.
- **Compared to Rust:** Shares the core idea of ownership, borrowing, and `Result`/`Option`, while **deliberately leaving out** explicit lifetime parameters (`'a`/`'b`), `Pin`/`Unpin`, and heavy macro syntax so everyday code stays clean and easy to read.

---

## 6. Your Very First Readable Program (`hello_world.dels`)

Here is a complete DelSafe program with every line explained:

```delsafe
// 1. Every file declares its module name (must match the filename `hello_world.dels`).
module hello_world;

// 2. A simple function that takes an integer and returns a greeting String.
function BuildGreeting(borrow name: String; age: Int32) return String is
contract
    require
        age >= 0; // Precondition: checked statically when possible, or safely at entry!
begin
    return $"Hello, {name}! You are {age} years old.";
end BuildGreeting;

// 3. The entry point of an executable program is always `program Main;`.
program Main;
var
    msg: String; // Mutable local variable (`var`)
begin
    let user_name: String := "Ada"; // Immutable local variable (`let`)
    msg := BuildGreeting(borrow user_name, 28);
    PrintLn(msg);
end hello_world.
```

Try compiling and running it with both backends:

```bash
delsafec hello_world.dels -o hello_world.exe
./hello_world.exe

delsafec hello_world.dels --target=c -o hello_world_c.exe
./hello_world_c.exe
```

### Reading Compiler Messages Like a Teacher
If you ever hit a compiler error (such as `E0381` or `E0382`), ask `delsafec` to teach you why it happened and how to fix it:

```bash
delsafec --explain E0382
delsafec --explain list
```

---

## Next Step
Ready to set up your environment and write your first project? Continue to **[Chapter 01: Getting Started](01_GETTING_STARTED.md)**!
