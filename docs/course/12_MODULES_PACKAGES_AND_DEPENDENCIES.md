# Chapter 12: Modules, Multi-File Projects & Package Management

> **In Simple Words:** Once a program grows past one file, you split it into clean **Units**, import built-in tools from the **22 standard library modules** (`std/` — including `Path`, `Env`, `Url`, `Random`, `Collections`, `FS`, `JSON`, `HTTP`), manage multi-package **workspaces**, and configure host compilers once with `delsafec config`.

As applications grow beyond single scripts, organizing code into clean, cohesive modules and managing third-party dependencies becomes critical for maintainability and security.

DelSafe provides **a modern, decentralized, cryptographically verified package manager** built directly into the `delsafec` compiler CLI (`delsafec pkg`).

---

## 1. The Module System

In DelSafe, **every file is a module**. The module system is designed around three strict principles:

1. **1:1 Mapping Rule:** The declared module name `module <Name>;` must strictly match the file name (`<Name>.dels`).
2. **Deterministic Imports:** A module imports another module using `import <ModuleName>;`.
3. **No Circular Dependency Spaghetti:** The compiler builds an explicit Directed Acyclic Graph (DAG) of dependencies during parsing.

### Example: Multi-Module Setup

```text
my_project/
├── src/
│   ├── auth.dels         <- module auth;
│   ├── database.dels     <- module database;
│   └── main.dels         <- module main;
```

`database.dels` (an Object Pascal-style Unit with `interface` and `implementation`):
```delsafe
module database;

interface

type
    DbConnection = record
        host: String;
        port: Int32;
    end record;

function Connect(host: String; port: Int32) return DbConnection;

implementation

function Connect(host: String; port: Int32) return DbConnection is
begin
    return DbConnection(host, port);
end Connect;

end database.
```

`auth.dels` (a Unit with optional `initialization` / `finalization`):
```delsafe
module auth;

import database;

interface

function Authenticate(borrow db: DbConnection; token: String) return Bool;

implementation

function Authenticate(borrow db: DbConnection; token: String) return Bool is
begin
    // Validating against database
    return Length(token) >= 8;
end Authenticate;

end auth.
```

`main.dels`:
```delsafe
module main;

import database as db_mod;
import auth;

program Main;
var
    conn: db_mod.DbConnection;
    is_ok: Bool;
begin
    conn := db_mod.Connect("127.0.0.1", 5432);
    is_ok := Authenticate(borrow conn, "secure_session_token");

    if is_ok then
        PrintLn("Authentication granted!");
    end if;
end main.
```

### Structured Units & Visibility (`interface` / `implementation` / `public` / `private`)
- Modules without `program Main;` are **library Units** and **always** require Object Pascal sections: `interface` (exported public declarations, routine signatures, contracts, and public module variables) followed by `implementation` (routine bodies and module-private state), plus optional `initialization` and `finalization` sections, closed with `end <ModuleName>.`.
- At module level inside a library unit, **`interface` is public by default** and **`implementation` is private by default**, so you do not need to write redundant `public`/`private` keywords on every top-level routine or type.
- Use `public` and `private` (full keywords; `pub` / `priv` were removed) specifically to **encapsulate fields inside a `record`** or **control methods inside an `impl` block** (and optionally for local visibility in executable `program Main;` files). Accessing a `private` item from another module raises `[E0603]`.
- **Case-insensitive identifier uniqueness (`E0428`):** Because DelSafe targets Free Pascal alongside C99, avoid naming two symbols in the same scope, record, or `program Main;` block so they differ only by case (e.g., type `Acc` and variable `acc`).
- Use `import module_path as alias;` to bind a short qualifier and reference symbols cleanly (`alias.Func()`, `alias.CONST`, `alias.Enum.Variant`, `alias.Record.Method()`).

```delsafe
module wallet;

interface

type
    Wallet = record
        public label: String;
        private cents: Int64;
    end record;

function NewWallet(borrow label: String; initial: Int64) return Wallet;

implementation

function NewWallet(borrow label: String; initial: Int64) return Wallet is
begin
    return Wallet(label, initial);
end NewWallet;

impl Wallet
    public function Balance(borrow self) return Int64 is
    begin
        return self.cents;
    end Balance;
end impl;

end wallet.
```

---

## 2. Standard Project Structure

When you initialize a new project with `delsafec new <project_name>` (or `delsafec new .` inside an existing directory):

```bash
delsafec new my_service
```

DelSafe generates the canonical directory hierarchy:

```text
my_service/
├── delsafe.json              <- Project manifest and dependency declarations
├── src/
│   └── my_service.dels       <- Application entry point (module My_service; program Main;)
├── tests/
│   └── my_service_test.dels  <- Automated test suite (run with 'delsafec test')
├── bin/                      <- Output native binaries (gitignored)
├── .gitignore                <- Ignores bin/, build/, generated/, .delsafe/
└── README.md
```

*(When dependencies are added or builds run, `.delsafe/deps/`, `delsafe.lock`, and `build/` directories are created automatically.)*

---

## 3. The Project Manifest: `delsafe.json`

The `delsafe.json` file is the declarative manifest for your project:

```json
{
  "name": "my_service",
  "version": "1.0.0",
  "description": "High-throughput microservice built with DelSafe and Zephyr",
  "backend": "pascal",
  "entry": "src/my_service.dels",
  "output": "bin/my_service.exe",
  "outputs": {
    "bin_dir": "bin",
    "pascal_src_dir": "build/pascal",
    "pascal_unit_dir": "build/units",
    "c_src_dir": "build/c",
    "as_unit": false
  },
  "system_libs": [],
  "pascal_packages": [],
  "dependencies": [
    {
      "name": "delsafe_json",
      "git": "https://github.com/delsafe/delsafe-json.git",
      "version": "v1.2.0"
    },
    {
      "name": "local_utils",
      "path": "libs/local_utils"
    }
  ]
}
```

### Manifest Fields:
- `backend`: Default target backend (`"pascal"` or `"c"`).
- `entry`: Relative path to the application's main entry file.
- `output`: Destination binary path.
- `outputs`: Configurable directories for binaries, generated Pascal/C sources, FPC units, and `--unit` mode (`as_unit`).
- `system_libs` / `pascal_packages`: Native C libraries (resolved via `pkg-config`) and Free Pascal packages (`fppkg` / OPM).
- `dependencies`: External Registry, Git, or local monorepo path dependencies.

---

## 4. Using the Package Manager (`delsafec pkg`)

DelSafe's package manager handles downloading, updating, and locking dependencies without external package managers like npm or cargo.

### 4.1 Adding Dependencies (`delsafec pkg add`)

You can add dependencies via Git URL, semantic tag, branch, or local folder:

```bash
# 1. Add remote Git repository with a semantic version tag:
delsafec pkg add https://github.com/delsafe/delsafe-http.git --version=v1.2.0

# 2. Add remote Git repository pinned to a specific branch:
delsafec pkg add https://github.com/delsafe/delsafe-json.git --branch=main

# 3. Add shorthand package@version from the official Registry:
delsafec pkg add delsafe-crypto@v2.1.0

# 4. Add a local mono-repo dependency:
delsafec pkg add common_types --path=libs/common_types
```

When you run `pkg add`, the compiler:
1. Clones or fetches the repository into the global cache (`~/.delsafe/cache`).
2. Extracts the exact Git commit SHA.
3. Resolves and links nested dependencies recursively.
4. Updates `delsafe.json` and writes the exact cryptographic state to `delsafe.lock`.

### 4.2 Listing Dependencies (`delsafec pkg list` or `ls`)

Inspect all active dependencies in the current project:

```bash
delsafec pkg list
```

Output:
```text
========================================================
  DelSafe Package Manager - Active Dependencies
========================================================
  * delsafe_http   v1.2.0  [Git: https://github.com/delsafe/delsafe-http.git]
  * delsafe_json   v1.0.4  [Git: https://github.com/delsafe/delsafe-json.git]
  * local_utils   (local) [Path: libs/local_utils]
--------------------------------------------------------
  Total: 3 dependencies registered.
========================================================
```

### 4.3 Updating Dependencies (`delsafec pkg update`)

To update dependencies to their latest upstream tags/commits:

```bash
delsafec pkg update
```

### 4.4 Removing Dependencies (`delsafec pkg remove <name>`)

```bash
delsafec pkg remove delsafe_http
```

### 4.5 Native Ecosystem (`vcpkg`, `.lpk`), Library Scaffolding (`--lib`) & Publishing

```bash
# Scaffold a reusable library Unit package (type: "lib", interface/implementation, LICENSE)
delsafec new my_lib --lib --author="Your Name" --license=MIT

# Add a native C system library (MSYS2 pacman + pkg-config, or vcpkg manifest mode)
delsafec pkg add-sys sqlite3
delsafec pkg add-sys raylib --vcpkg --manifest --vcpkg-triplet=x64-mingw-dynamic

# Add a Free Pascal, Lazarus (.lpk), or Boss package
delsafec pkg add-fpc lazutils

# Search the remote delsafe-ecosystem catalog
delsafec pkg search http

# Validate (manifest, Unit check, Git tag, --check-only, test --target=all) & open a PR on delsafe-ecosystem
delsafec pkg publish --dry-run
delsafec pkg publish              # Or pass --local to publish to ~/.delsafe/registry/

# Clean the global package cache (~/.delsafe/cache)
delsafec pkg clean
```

PRs submitted to `delsafe-ecosystem` are validated in CI via [`scripts/verify_registry_entry.py`](../../scripts/verify_registry_entry.py) and [`.github/workflows/verify-registry-pr.yml`](../ecosystem/verify-registry-pr.yml) (schema validation, tag clone, bit-for-bit SHA-256 verification, `--check-only`, and `delsafec test --target=all`).

---

## 5. The Cryptographic Lockfile: `delsafe.lock`

To achieve **100% Reproducible Builds**, DelSafe records the exact commit hash and tree state of every dependency in `delsafe.lock`:

```json
{
  "lockfile_version": 1,
  "generated_at": "2026-11-22T14:00:00Z",
  "packages": {
    "delsafe_http": {
      "git": "https://github.com/delsafe/delsafe-http.git",
      "version": "v1.2.0",
      "commit": "8f3b21a4d9e0345b172a8c7e9a8f2c3104e8b91a"
    }
  }
}
```

Always commit `delsafe.lock` to your Git version control! This guarantees that any developer or CI/CD runner compiles the exact same bit-for-bit code.

---

## 6. Supply Chain Security: `delsafec pkg audit`

DelSafe includes a built-in security auditor to defend against supply chain attacks, man-in-the-middle tampering, and insecure network transports:

```bash
delsafec pkg audit
```

The auditor validates:
1. **TLS Transport Enforcement:** Flags any insecure HTTP dependency URLs (`http://`).
2. **Cryptographic Integrity (`sha256-...`):** Verifies that downloaded dependencies in `.delsafe/deps/` match the commit SHAs and real directory SHA-256 checksums recorded in `delsafe.lock`.
3. **SemVer Conflict & Cycle Detection:** Detects incompatible transitive SemVer requirements (`^`, `~`, `>=`, ranges) and cyclic dependency loops before compilation.

---

## 7. Global Cache & Offline Compilation

All downloaded packages are stored in the global DelSafe cache:
- Windows: `C:\Users\<User>\.delsafe\cache\`
- Linux / macOS: `~/.delsafe/cache/`

Once a package version is cached, DelSafe can compile your projects **100% offline** without network access.

---

## 8. Summary & Hands-On Exercise
1. Every file is a module: `module Name;` matches `Name.dels`, and DelSafe ships 22 `std/` modules (`Path`, `Env`, `Url`, `Random`, `Collections`, `Bytes`, `Crypto`, `DateTime`, `FS`, `HTTP`, `IO`, `JSON`, `Log`, `Math`, `Net`, `Process`, `Strings`, `Sync`, `Testing`, `Time`, `UTF8`, `Cli`).
2. Projects use `delsafe.json` for metadata, workspaces (`"workspace"`), and dependencies (`delsafec config` persists local compiler paths in `~/.delsafe/config.json` or per-project).
3. Manage packages easily with `delsafec pkg add`, `list`, `update`, and `remove`.
4. Ensure 100% reproducible builds with `delsafe.lock` and audit security with `delsafec pkg audit`.

**Exercise:** Import `Path` and `Env`, call `CurrentDir()`, normalize `"src/../std/path.dels"` with `Normalize(...)`, and inspect `delsafec config list`.

➡️ **Next:** **[Chapter 13: Capstone Project (Building a Real-World Service)](13_CAPSTONE_PROJECT.md)**
