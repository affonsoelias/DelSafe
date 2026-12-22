# WebAssembly Guide (`--target=wasm`)

DelSafe compiles directly to **standalone WebAssembly (`.wasm`)** binaries — no Emscripten, no JavaScript glue runtime, and no garbage collector required.

Under the hood, `delsafec` checks all types, contracts, and borrow rules, transpiles your module to portable C99 with a minimal built-in `__wasm__` standalone runtime, and invokes **Clang** (`wasm32` + `lld`):

```text
calc_wasm.dels  ──►  delsafec (type & borrow checks)  ──►  generated/c/calc_wasm.c
                                                                  │
                                 clang --target=wasm32 -nostdlib -Wl,--no-entry -Wl,--export-all
                                                                  ▼
                                                          public/calc_wasm.wasm
                                                     (+ .wasm.json / .html runner)
```

---

## 1. Prerequisites & Toolchain Check

You need **Clang** with the **LLD (`wasm-ld`)** linker capable of targeting `wasm32`:

- **Windows (MSYS2 UCRT64):**
  ```bash
  pacman -S --needed mingw-w64-ucrt-x86_64-clang mingw-w64-ucrt-x86_64-lld
  ```
  Ensure `C:\msys64\ucrt64\bin` is on your Windows `PATH` (or configure it persistently with `delsafec config set clang <path>`).
- **Linux (Debian / Ubuntu):**
  ```bash
  sudo apt install clang lld
  ```
- **macOS (Homebrew):**
  ```bash
  brew install llvm
  ```
  Make sure Homebrew's LLVM `bin/` directory is on `PATH` (Apple's default Xcode Clang may omit `wasm32` / `wasm-ld`).

Verify your setup with:

```bash
delsafec --doctor
```

> **Note:** `wasm32 -nostdlib` compiles **standalone** WebAssembly modules (zero WASI or Emscripten imports). They run identically in browsers, Node.js, Deno, Bun, and embedded Wasm runtimes.

---

## 2. Quickstart: Your First `.wasm` Module

Save the following library unit as `calc_wasm.dels`:

```delsafe
module calc_wasm;

interface

export extern c function Add(a, b: Int32) return Int32;
export extern c function Factorial(n: Int32) return Int64;
export extern c function SumRange(n: Int32) return Int32;
export extern c function GreetLen(s: String) return Int32;
export extern c function Greet(name: String) return String;

implementation

export extern c function Add(a, b: Int32) return Int32 is
begin
    return a + b;
end Add;

export extern c function Factorial(n: Int32) return Int64 is
var
    acc: Int64;
    i: Int32;
begin
    acc := 1;
    i := 2;
    while i <= n do
        acc := acc * (i as Int64);
        i := i + 1;
    end while;
    return acc;
end Factorial;

export extern c function SumRange(n: Int32) return Int32 is
var
    nums: array of Int32;
    i: Int32;
    total: Int32;
begin
    i := 1;
    while i <= n do
        Push(nums, i);
        i := i + 1;
    end while;
    total := 0;
    i := 0;
    while i < Length(nums) do
        total := total + nums[i];
        i := i + 1;
    end while;
    return total;
end SumRange;

export extern c function GreetLen(s: String) return Int32 is
begin
    return Length(borrow s);
end GreetLen;

export extern c function Greet(name: String) return String is
begin
    return "Hello, " + name + "!";
end Greet;

end calc_wasm.
```

> **Tip:** Both plain `interface` unit functions and `export extern c` functions are exported in the generated `.wasm` binary (since Clang is invoked with `-Wl,--export-all`). Using `export extern c` ensures clean C-ABI signatures (`E0960` guarded) and marks exports explicitly in `delsafec emit wasm --manifest`.

### Compile to `.wasm`

```bash
# Development build (-O2, runtime overflow checks enabled, plus manifest & HTML runner)
delsafec emit wasm calc_wasm.dels --manifest --html -o public/calc_wasm.wasm

# Production release build (-O3 -flto, runtime overflow checks off by default)
delsafec emit wasm calc_wasm.dels --release -o public/calc_wasm.wasm

# You can also use --target=wasm with regular commands:
delsafec calc_wasm.dels --target=wasm --html -o public/calc_wasm.wasm
delsafec build --target=wasm --release -o public/calc_wasm.wasm
```

Generated artifacts:
- `public/calc_wasm.wasm` — standalone WebAssembly binary.
- `public/calc_wasm.wasm.json` — export metadata manifest (when `--manifest` / `--wasm-manifest` is passed).
- `public/calc_wasm.html` — ready-to-open browser runner (when `--html` is passed).

---

## 3. Running in the Browser and Node.js

### Browser (Built-in `--html` Runner)

Serve `public/` over HTTP (browsers block `fetch("*.wasm")` on `file://` URLs):

```bash
python -m http.server 8000 --directory public
```

Open `http://localhost:8000/calc_wasm.html`. The generated runner uses `WebAssembly.instantiateStreaming(fetch("calc_wasm.wasm"))`, lists all exported functions on screen, and attaches the exports object to `window.delsafeWasm`:

```js
window.delsafeWasm.Add(20, 22);       // 42
window.delsafeWasm.Factorial(10);     // 3628800n (BigInt for Int64)
window.delsafeWasm.SumRange(5);       // 15
```

### Browser (Manual Loading)

```js
const { instance } = await WebAssembly.instantiateStreaming(
  fetch("/calc_wasm.wasm")
);
const wasm = instance.exports;
console.log(wasm.Add(20, 22)); // 42
```

### Node.js

```js
const fs = require("fs");

const bytes = fs.readFileSync("public/calc_wasm.wasm");
WebAssembly.instantiate(bytes).then(({ instance }) => {
  const exp = instance.exports;
  console.log("Add(20, 22) =", exp.Add(20, 22));                // 42
  console.log("Factorial(10) =", exp.Factorial(10).toString()); // "3628800"
  console.log("SumRange(5) =", exp.SumRange(5));                // 15
});
```

> **`BigInt` reminder:** DelSafe `Int64` and `UInt64` map to WebAssembly `i64`, which JavaScript represents as `BigInt` (`3628800n`, not `3628800`).

---

## 4. Export Manifest (`.wasm.json`)

Passing `--manifest` (or `--wasm-manifest`) emits a JSON descriptor alongside the `.wasm` file for build tools, UI frameworks, or typed JS wrappers:

```json
{
  "schema_version": "1.0",
  "module": "calc_wasm",
  "wasm_file": "calc_wasm.wasm",
  "exports": [
    {
      "name": "Add",
      "is_procedure": false,
      "return_type": "Int32",
      "params": [
        { "name": "a", "type": "Int32" },
        { "name": "b", "type": "Int32" }
      ]
    }
  ]
}
```

---

## 5. Memory, Strings & Dynamic Arrays

Because standalone `wasm32 -nostdlib` has no OS heap, DelSafe embeds a **256 KB linear bump allocator** (`__wasm_heap[262144]`) supporting `malloc`, `calloc`, and `realloc` (used automatically by `String`, `array of T`, and `map<K, V>`).

Two allocator helpers are exported directly from every `.wasm` module:

| Exported Helper | Signature | Purpose |
| :--- | :--- | :--- |
| `delsafe_wasm_alloc` | `(size: i32) -> i32` | Allocates an 8-byte-aligned block in Wasm linear memory (with an 8-byte size header so `realloc` works cleanly). Returns `0` (`NULL`) if out of heap space. |
| `delsafe_wasm_reset_heap` | `() -> void` | Resets the bump pointer back to `0`, instantly reclaiming all temporary allocations. |

> **Important:** `free()` is a no-op in the bump allocator. Call `exp.delsafe_wasm_reset_heap()` between requests, button clicks, or animation frames whenever you allocate strings, arrays, or maps.

### Passing Strings Between JavaScript and DelSafe

DelSafe `String` values compile to null-terminated UTF-8 C strings (`const char*`) in Wasm linear memory:

```js
const encoder = new TextEncoder();
const decoder = new TextDecoder();

function writeCString(wasm, str) {
  const bytes = encoder.encode(str + "\0");
  const ptr = wasm.delsafe_wasm_alloc(bytes.length);
  if (ptr === 0) throw new Error("Wasm heap exhausted");
  new Uint8Array(wasm.memory.buffer).set(bytes, ptr);
  return ptr;
}

function readCString(wasm, ptr) {
  const mem = new Uint8Array(wasm.memory.buffer);
  let end = ptr;
  while (mem[end] !== 0) end++;
  return decoder.decode(mem.subarray(ptr, end));
}

// Usage:
const namePtr = writeCString(exp, "DelSafe");
console.log(exp.GreetLen(namePtr));            // 7
const msgPtr = exp.Greet(namePtr);
console.log(readCString(exp, msgPtr));         // "Hello, DelSafe!"
exp.delsafe_wasm_reset_heap();                 // Reclaim all temp memory
```

*(Refresh your `Uint8Array` view from `wasm.memory.buffer` inside helpers rather than caching it across calls.)*

---

## 6. Multi-Target Projects, `@cfg(target = "wasm")` & BlaiseVue

### Multi-Target `delsafe.json`

A single DelSafe unit can build to **WebAssembly**, **JavaScript (Pas2JS)**, and **native executables** simultaneously using `"targets"` (see [`examples/projects/web_pas2js_wasm/delsafe.json`](../../examples/projects/web_pas2js_wasm/delsafe.json)):

```json
{
  "name": "calc_web_multitarget",
  "version": "0.1.0",
  "entry": "calc_web.dels",
  "targets": [
    {
      "name": "modulo_wasm",
      "entry": "calc_web.dels",
      "target": "wasm",
      "backend": "clang",
      "output": "public/calc_web.wasm"
    },
    {
      "name": "modulo_js",
      "entry": "calc_web.dels",
      "target": "js",
      "backend": "pas2js",
      "output": "public/calc_web.js"
    }
  ]
}
```

Check a unit specifically for Wasm compatibility without invoking Clang:

```bash
delsafec check calc_wasm.dels --target=wasm
```

### Guarding Platform-Specific Code with `@cfg`

Use `@cfg(target = "wasm")` or `@cfg(target = "pascal")` when sharing modules across desktop and browser builds. Unguarded `import pascal` / `extern pascal` declarations emit diagnostic **`E0701`** under `--target=c` or `--target=wasm`:

```delsafe
@cfg(target = "pascal")
import pascal SysUtils;

@cfg(target = "wasm")
function PlatformTag() return String is
begin
    return "wasm32";
end PlatformTag;

@cfg(target = "pascal")
function PlatformTag() return String is
begin
    return "pascal-native";
end PlatformTag;
```

### BlaiseVue Integration

In [BlaiseVue](https://github.com/affonsoelias/BlaiseVue), `<script lang="delsafe" target="wasm">` SFC blocks invoke `delsafec emit wasm --manifest` to compile DelSafe logic directly into a `.wasm` binary with its `.wasm.json` export descriptor for reactive browser apps. See [BlaiseVue & Zephyr Integration](../technical/BLAISEVUE_AND_PASCAL_INTEGRATION.md).

---

## 7. Supported Features vs. Standalone `wasm32` Limitations

| Feature | Status on `--target=wasm` | Notes |
| :--- | :--- | :--- |
| Scalars, loops, `match`, contracts | Supported | `Int64`/`UInt64` map to JS `BigInt` |
| Checked integer overflow | Supported | Default ON in dev (`--overflow-checks=on`); traps via Wasm `unreachable` (`__builtin_trap()`) |
| `record`, `enum`, `union`, `packed` bitfields | Supported | Exact `DELSAFE_BITPACKED` layout |
| `Span<T>`, `ReadOnlySpan<T>` | Supported | Bounds failures trap via Wasm `unreachable` |
| `String`, `array of T`, `map<K, V>` | Supported | Backed by built-in 256 KB bump heap (`malloc`/`calloc`/`realloc`); call `delsafe_wasm_reset_heap()` |
| Math builtins (`fabs`, `floor`, `ceil`, `sqrt`) | Supported | Mapped directly to Clang `__builtin_*` |
| Cooperative `async`/`await` | Supported | Single-threaded; no OS thread spawning |
| `PrintLn` / `printf` / `puts` | No-op stub | Standalone `wasm32 -nostdlib` has no stdout; return values or write to linear memory instead |
| `std/fs`, `std/net`, `std/http`, `std/process`, `std/signal` | Unavailable | No host OS / WASI syscalls in standalone mode |
| OS threads (`spawn` with pthread/Win32) | Unavailable | Single-threaded linear memory |
| `import pascal` / `extern pascal` | Error `E0701` | Guard with `@cfg(target = "pascal")` |

---

## 8. Troubleshooting

- **`Clang compiler not found on the system`:** Install `clang` + `lld` (see Section 1) and verify with `delsafec --doctor`. On Windows, confirm `C:\msys64\ucrt64\bin` is in `PATH`.
- **Browser error on `file://` (`fetch API cannot load file:///...`):** Serve the output folder with a local HTTP server (e.g., `python -m http.server 8000 --directory public`).
- **`TypeError: Cannot mix BigInt and other types`:** Pass/receive `BigInt` values (`10n`) for `Int64`/`UInt64` parameters and return values.
- **Functions return `0` (`NULL`) or fail after many calls:** The 256 KB bump heap filled up because `free()` is a no-op — call `delsafe_wasm_reset_heap()` after consuming returned strings/buffers.
- **`RuntimeError: unreachable`:** A runtime safety check triggered a trap (for example, integer overflow under `--overflow-checks=on`, or an out-of-bounds `Span<T>` access).
- **`E0701` during compile/check:** Pascal-only FFI (`import pascal` / `extern pascal`) must be wrapped with `@cfg(target = "pascal")`.

---

## See Also

- [CLI Reference Manual](CLI_GUIDE.md) — full flag listing for `--target=wasm`, `--html`, `--manifest`, and `delsafec emit wasm`
- [Cross-Compilation Guide](CROSS_COMPILATION.md) — native Linux/ARM64 targets via `zig cc` and Clang+`ld.lld`
- [ABI & Stability Policy](../technical/ABI_AND_STABILITY.md) — C-ABI export rules and `E0960` boundaries
