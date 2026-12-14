# DelSafe Package Manager and Dependencies (`delsafec pkg`)

**DelSafe** ships with a modern, decentralized, cryptographically verified package manager built directly into the `delsafec` compiler.

It manages local dependencies, remote Git repositories, semantic versions, and lockfiles with SHA integrity and TLS verification.

---

## 1. Architecture Overview

1. **Declarative Manifest (`delsafe.json`):** Defines project metadata, entry point (`entry`), default backend (`pascal` or `c`), and dependency declarations.
2. **Cryptographic Lockfile (`delsafe.lock`):** Pins the exact Git commit hashes installed, guaranteeing 100% *Reproducible Builds*.
3. **Integrity Audit (`delsafec pkg audit`):** Detects tampering in downloaded files and enforces secure TLS connections (`https://`).
4. **Global Cache and Local Dependencies:**
   - Remote packages are stored in the global cache (`~/.delsafe/cache/<package>`).
   - Active copies are synchronized into the current project's `.delsafe/deps/<package>` directory.
   - Dependencies are automatically restored during `delsafec build`, `run`, and `test`.

---

## 2. Standard DelSafe Project Layout

When you create a new project with `delsafec new my_app` (or a reusable library unit package with `delsafec new --lib my_lib --author="..." --license=MIT`):

```text
my_app/
├── delsafe.json           <- Configuration and dependency manifest
├── delsafe.lock           <- Exact version and commit lockfile (created on pkg add/update)
├── src/
│   └── my_app.dels        <- Application entry point (module My_app; program Main;)
├── tests/
│   └── my_app_test.dels   <- Automated unit test suite
├── .delsafe/
│   └── deps/              <- Installed dependencies ready for import
├── bin/                   <- Compiled native executables
├── build/                 <- Organized compiler outputs
│   ├── pascal/            <- Generated Object Pascal sources
│   ├── units/             <- Compiled FPC .ppu / .o units
│   └── c/                 <- Generated C99 sources
├── .gitignore             <- Ignores bin/, build/, generated/, and .delsafe/
└── README.md
```

---

## 3. The `delsafe.json` Manifest

Complete manifest example:

```json
{
  "name": "my_app",
  "version": "1.0.0",
  "description": "High-performance application written in DelSafe",
  "backend": "pascal",
  "entry": "src/main.dels",
  "output": "bin/my_app.exe",
  "dependencies": [
    {
      "name": "logger_lib",
      "path": "libs/logger_lib"
    },
    {
      "name": "delsafe_http",
      "git": "https://github.com/delsafe/delsafe-http.git",
      "version": "v1.2.0"
    }
  ]
}
```

---

## 4. Package Manager Subcommands (`delsafec pkg`)

### 4.1 Add Dependencies (`delsafec pkg add`)

You can add packages in four ways (pass `--registry=<url>` or set `DELSAFE_REGISTRY_URL` to override the default `delsafe-ecosystem` index):

```bash
# 1. From the remote DelSafe Registry (git+subdir or SHA-256-verified tarball):
delsafec pkg add my_pkg@^1.0.0
delsafec pkg add my_pkg --registry=file:///path/to/index.json

# 2. Via Git URL with a specific tag/version or branch:
delsafec pkg add https://github.com/delsafe/delsafe-http.git --version=v1.2.0
delsafec pkg add https://github.com/delsafe/delsafe-json.git --branch=main

# 3. Shorthand package@version syntax:
delsafec pkg add delsafe-sync@v2.0.0
delsafec pkg add https://github.com/delsafe/delsafe-db.git#v1.0.0

# 4. Local dependency from another folder in a monorepo:
delsafec pkg add math_extra --path=libs/math_extra
```

The command resolves the registry origin or Git commit SHA, verifies SHA-256 checksums, recursively validates transitive SemVer constraints, and records real `sha256-...` digests in `delsafe.lock`.

### 4.2 List Dependencies (`delsafec pkg list` or `ls`)

Displays a clean summary of all declared dependencies and their sources:

```bash
delsafec pkg list
```

Output:
```text
========================================================
  Project Dependencies: "my_app" (v1.0.0)
========================================================
  * logger_lib         -> Local: libs/logger_lib
  * delsafe_http        -> Git: https://github.com/delsafe/delsafe-http.git (v1.2.0)
========================================================
```

### 4.3 Security & Integrity Audit (`delsafec pkg audit`)

Verifies that local packages under `.delsafe/deps/` match the exact commit hashes and `sha256-...` digests pinned in `delsafe.lock`, checks TLS policy compliance, and detects incompatible transitive SemVer requirements across dependencies (exiting non-zero on tampering or conflicts):

```bash
delsafec pkg audit
```

Output:
```text
========================================================
  DelSafe Security & Integrity Auditor (delsafec pkg audit)
========================================================
Auditing dependencies in: C:\Users\...\my_app
  [OK] delsafe_http: Commit e89b147a23 verified intact (Secure TLS: Yes)
  [OK] logger_lib: Local dependency at "libs/logger_lib" (Trusted local source)

--------------------------------------------------------
 Results: 2 packages audited | 0 tampered | 0 warnings
 Status: SECURE ENVIRONMENT (BlaiseVue Verified)
========================================================
```

### 4.4 Update Dependencies (`delsafec pkg update` or `upgrade`)

Fetches newer versions or commits from Git remotes and updates both the manifest and lockfile:

```bash
# Update all dependencies
delsafec pkg update

# Update a single dependency
delsafec pkg update delsafe_http
```

### 4.5 Remove Dependencies (`delsafec pkg remove` or `rm`)

Removes the dependency from `delsafe.json`, updates `delsafe.lock`, and cleans its files from `.delsafe/deps/`:

```bash
delsafec pkg remove delsafe_http
# or shorthand:
delsafec pkg rm delsafe_http
```

### 4.6 Clean Global Cache (`delsafec pkg clean`)

Clears the shared cache at `~/.delsafe/cache/`, forcing fresh downloads when needed:

```bash
delsafec pkg clean
```

### 4.7 Native C & Free Pascal Dependencies (`add-sys`, `add-fpc`)

DelSafe manages native C/OS libraries via **`pkg-config`**, **MSYS2 `pacman`**, and **`vcpkg`**, and Free Pascal / Lazarus packages via **`fppkg`**, **Lazarus OPM / `.lpk`**, and **Boss**:

```bash
# Install/verify C libraries via MSYS2 pacman + pkg-config and register in delsafe.json ("system_libs")
delsafec pkg add-sys sqlite3
delsafec pkg add-sys curl          # Required for std/http outbound HTTPS (libcurl)

# Install via vcpkg (manifest mode creates/updates vcpkg.json + vcpkg_installed/<triplet>/)
delsafec pkg add-sys raylib --vcpkg --manifest --vcpkg-triplet=x64-mingw-dynamic
delsafec pkg add-sys zlib --vcpkg  # Classic global vcpkg install (or VCPKG_ROOT)

# Install/locate a Free Pascal, Lazarus (.lpk), or Boss package and register in "pascal_packages"
delsafec pkg add-fpc lazutils
delsafec pkg add-fpc horse         # Resolves .lpk XML (<OtherUnitFiles>/<IncludeFiles>) or boss.json modules/
```

**How `vcpkg` Integration Works:**
- `delsafec` automatically checks project-local `vcpkg_installed/<triplet>/` folders and global `$VCPKG_ROOT/installed/<triplet>/` roots (`VCPKG_EXE`, `VCPKG_ROOT`, or `PATH`).
- Recommended default triplet on Windows/MSYS2 is `x64-mingw-dynamic` (compatible with MSYS2 GCC/Clang and Free Pascal), with `x64-linux`/`arm64-linux` on Linux and `arm64-osx`/`x64-osx` on macOS. You can override it via `--vcpkg-triplet=<triplet>`, `VCPKG_DEFAULT_TRIPLET`, or `"vcpkg_triplet"` in `delsafe.json`.
- `<vcpkg_prefix>/lib/pkgconfig` and `share/pkgconfig` are prepended to `PKG_CONFIG_PATH` automatically, with `-I`/`-L` fallback probing for ports without `.pc` files. On Windows, required DLLs from both MSYS2 and `<vcpkg_prefix>/bin/` are bundled next to output executables across both C99 and Free Pascal backends (unless `"bundle_dlls": false` or `--no-bundle-dlls`).

`ResolvePascalPackagePaths` automatically parses Lazarus `.lpk` XML manifests (`<OtherUnitFiles>`, `<UnitOutputDirectory>`, `<IncludeFiles>`, `<PackageName>`) and Boss (`boss.json` / `modules/`), wiring `-Fu` and `-Fi` flags for Horse, ZeosLib, Synapse, Indy, DataSet-Serialize, and Lazarus packs.

### 4.8 Registry Search & Publishing (`search`, `publish`)

```bash
# Search the official delsafe-ecosystem registry (or shorthand: delsafec search http)
delsafec pkg search http [--registry=<url|local>]

# Simulate publishing (runs validation gates & computes SHA-256 without pushing or opening a PR)
delsafec pkg publish --dry-run

# Publish to affonsoelias/delsafe-ecosystem via Pull Request (requires gh auth login or DELSAFE_REGISTRY_TOKEN)
delsafec pkg publish

# Publish offline to ~/.delsafe/registry/index.json for local testing
delsafec pkg publish --local
```

**Pre-Publish Validation Gate:**
Before publishing, `delsafec pkg publish` validates:
1. Required `delsafe.json` fields (`name`, SemVer `version`, `license`, `description`, `repository` for remote publish, and valid Library Unit `entry` with `interface` and `implementation` sections).
2. Clean Git working tree (scoped to `.` when `--subdir` is set, unless `--allow-dirty`) and pushed tag on remote via `git ls-remote` (`<name>-v<version>` by default when `--subdir` is set, `v<version>` otherwise, or override with `--tag=<tag>`, skipped with `--no-verify` or `--local`).
3. Compiler check (`delsafec <entry> --check-only`), canonical LF-normalized directory SHA-256 checksum computation (`SHA256FileCanonical`), and multi-backend package tests (`delsafec test --target=all`, skipped with `--no-verify`).

**Flags & Environment Variables:**
- `--local` / `--registry=local`: Publish exclusively to `~/.delsafe/registry/` for offline testing.
- `--dry-run` / `-n`: Run all gates and display checksum/signature without modifying the registry or opening a PR.
- `--no-verify`: Skip pushed tag `git ls-remote`, `--check-only`, and `delsafec test --target=all`.
- `--allow-dirty`: Allow uncommitted Git working tree changes during pre-publish checks.
- `--subdir=<path>`: Publish a package located inside a repository subdirectory (defaults tag lookup to `<name>-v<version>` and scopes dirty-tree checks to the subdirectory).
- `--tag=<tag>`: Explicitly override the Git tag expected/recorded in the registry entry (default: `v<version>` for root repos, `<name>-v<version>` for `--subdir` monorepos).
- `--ecosystem-repo=<owner/repo>`: Override target ecosystem repository (default `affonsoelias/delsafe-ecosystem`).
- `--out-entry=<file.json>`: Write generated signed registry entry JSON to a custom path (in addition to `.delsafe/publish/<name>-<ver>.json`).
- `GH_EXE`, `DELSAFE_ECOSYSTEM_LOCAL_REPO`, `DELSAFE_REGISTRY_TOKEN`: Override `gh` executable path, target a local bare/cloned ecosystem repository, or submit PRs via GitHub REST API PAT.

**Library Scaffolding Note:** `delsafec new --lib <pkg-name>` preserves valid lowercase hyphenated package names (e.g., `delsafe-sqlite`) in `delsafe.json` while generating valid snake_case module/file identifiers (`src/delsafe_sqlite.dels`) and a `.gitattributes` (`* text=auto eol=lf`) file for deterministic cross-OS hashing.

**Ecosystem CI Verification:**
PRs submitted to `delsafe-ecosystem` are automatically verified on Linux and Windows using [`scripts/verify_registry_entry.py`](../../scripts/verify_registry_entry.py) (supporting `--repo-override <url>=<local_path>` for local offline verification) and [`.github/workflows/verify-registry-pr.yml`](../ecosystem/verify-registry-pr.yml) (schema validation, tag clone / tarball extraction, bit-for-bit canonical LF-normalized SHA-256 verification, `--check-only`, and `delsafec test --target=all`).

### Official Reference Packages (`delsafe-ecosystem`)

Three reference libraries validate the full authoring, monorepo tagging (`<name>-v<version>`), SHA-256 checksum, and `verify-registry-pr.yml` pipeline:
- **`delsafe-sqlite` (`0.1.0`)**: Safe C FFI `sqlite3` driver and prepared statements (`"system_libs": ["sqlite3"]` with automatic DLL bundling on Windows).
- **`delsafe-jwt` (`0.1.0`)**: RFC 7519 HS256 JWT claims builder, 64-bit timestamp parser, and constant-time verifier.
- **`delsafe-dotenv` (`0.1.0`)**: Lightweight `.env` parser and environment loader (`DotEnv*` prefix-safe exports).

```bash
delsafec pkg add delsafe-sqlite
delsafec pkg add delsafe-jwt
delsafec pkg add delsafe-dotenv
```

---

## 5. Multi-Package Workspaces

Monorepos and multi-crate projects can declare a `"workspace"` block in the root `delsafe.json` (either as a virtual workspace without an `"entry"`, or alongside a root package):

```json
{
  "workspace": {
    "members": ["crates/*"],
    "default_members": ["crates/cli_app"],
    "exclude": ["crates/experimental"]
  }
}
```

Sibling crates reference each other with `{ "workspace": true }` inside `"dependencies"`:

```json
{
  "name": "cli_app",
  "version": "0.1.0",
  "type": "bin",
  "entry": "src/main.dels",
  "dependencies": {
    "mathlib": { "workspace": true }
  }
}
```

- **Topological Build & Shared Cache:** `delsafec build` resolves single-star globs (`crates/*`), filters `exclude` entries, sorts members in dependency order, and stores per-file hashed incremental caches under `<workspace_root>/.delsafe/cache/build/`.
- **Unified Lockfile & Deps:** `delsafec pkg add`, `remove`, `update`, `audit`, and `list` synchronize a single `<workspace_root>/delsafe.lock` and `<workspace_root>/.delsafe/deps/`.
- **Filtering & Testing:** Pass `-p <member>` / `--package=<member>` (or `--workspace` / `--all` to override `default_members`) to `delsafec build`, `delsafec run`, and `delsafec test` (including `--target=all` and `--diff`). Running `delsafec clean` removes artifacts across all members and the shared build cache.
