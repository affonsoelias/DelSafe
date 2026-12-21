# Debugging DelSafe Programs (DWARF & C99 `#line` Source Maps)

DelSafe supports native source-level debugging in **GDB**, **LLDB**, and **VS Code** (`cppdbg` / `CodeLLDB`).

When compiled with `--debug` (or `-g`), `delsafec`:
1. Embeds ANSI C99 `#line <line> "<source.dels>"` source-map directives in emitted `.c` files so DWARF debuggers resolve breakpoints and stack frames directly onto your original `.dels` files — across single files, imported modules, `contract require` / `contract ensure` checks, and `[derive(...)]` generated methods.
2. Passes native DWARF debug flags to the downstream compiler (`-O0 -g` for GCC/Clang, or `-O- -gw -gl` for Free Pascal).

---

## 1. CLI Debug Flags

| Flag | Effect |
| :--- | :--- |
| `--debug` / `-g` | Enable DWARF symbols (`-O0 -g` on GCC/Clang; `-O- -gw -gl` on FPC) and C99 `#line` `.dels` source directives |
| `--debug --release` | Keep optimizations enabled while preserving DWARF symbols (`-O2 -g` on C99 without `-s`; `-O2 -gw -gl` on FPC without `-Xs`) |
| `--no-line-directives` | Suppress C99 `#line` directives so debuggers step through the generated `.c` file instead of `.dels` |

### Common Commands

```bash
# Build or run a delsafe.json project in debug mode
delsafec build --target=c --debug
delsafec run --target=c --debug

# Compile a single C99 binary with full .dels source maps and DWARF symbols
delsafec src/app.dels --target=c --debug -o bin/app.exe

# Inspect emitted C99 #line directives directly
delsafec emit c src/app.dels --debug --stdout

# Step through generated C99 instead of .dels source
delsafec src/app.dels --target=c --debug --no-line-directives -o bin/app_c_debug.exe

# Compile with Free Pascal DWARF + lineinfo (-gw -gl)
delsafec src/app.dels --target=pascal --debug -o bin/app_pas.exe

# Combine C99 Sanitizers with full DWARF .dels backtraces
delsafec src/app.dels --target=c --sanitize=all --debug -o bin/app_asan.exe
```

### Multi-File, Contract & `[derive]` Line Mapping

- **Imported Units:** `delsafec` tracks each module's originating file path on the AST (`ModuleFiles`), so `#line` directives inside functions or methods imported from another `.dels` file resolve directly to that imported `.dels` file rather than the root entry file.
- **Contracts & Derives:** Runtime `contract require` / `contract ensure` assertions and synthesized `[derive(...)]` / `impl` methods preserve the originating `.dels` source line numbers.
- **Headers & Optimizations:** Header emission (`delsafec emit-header`) and tree-shaking pre-passes never emit `#line` directives.

---

## 2. Debugging with GDB & LLDB

### GDB (Linux, macOS, Windows MSYS2)

```bash
gdb ./bin/app.exe
(gdb) break app.dels:42
(gdb) run
(gdb) bt
(gdb) info locals
(gdb) next
```

In `--target=c --debug` builds, `#line` directives use normalized forward slashes (`"C:/path/to/app.dels"`), so `break app.dels:<line>` works reliably in both GDB and LLDB.

### LLDB (Clang / macOS / Linux)

```bash
delsafec src/app.dels --target=c --cc=clang --debug -o bin/app
lldb ./bin/app
(lldb) breakpoint set --file app.dels --line 42
(lldb) run
(lldb) bt
```

### Verifying Embedded DWARF Line Tables

You can verify `.dels` line entries in the compiled binary using `objdump` or `llvm-dwarfdump`:

```bash
objdump --dwarf=decodedline bin/app.exe
```

---

## 3. VS Code / DAP Recipes

Ready-to-use configurations are included in [`.vscode/tasks.json`](../../.vscode/tasks.json) and [`.vscode/launch.json`](../../.vscode/launch.json):

- **DelSafe: Debug Current File (C99 / GDB)**: builds the active `.dels` file with `--target=c --debug` and launches GDB (`C/C++` extension / `cppdbg`).
- **DelSafe: Debug Current File (C99 / CodeLLDB)**: builds with `--target=c --cc=clang --debug` and launches `CodeLLDB` (`vadimcn.vscode-lldb`).
- **DelSafe: Debug Current File (Free Pascal / GDB)**: builds with `--target=pascal --debug` and launches GDB (`-gw -gl` DWARF).

Open any `.dels` file, set a breakpoint in the gutter, and press `F5`.
