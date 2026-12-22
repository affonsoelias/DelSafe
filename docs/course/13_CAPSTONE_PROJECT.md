# Chapter 13: Capstone Project: High-Performance In-Memory Cache

> **In Simple Words:** Now it's time to put everything together in one real application — combining records, enums, `match`, contracts, ownership (`borrow`/`mut borrow`), `@cfg`, and `delsafec profile` to prove zero memory leaks!

Congratulations on reaching the hosted-services capstone of the DelSafe Masterclass! In this hands-on project, you will build an **In-Memory Secure Cache Service** that integrates every pillar of the language:

1. **Records with Compiler Derivations** (`[derive(Debug, JSON, Clone, Equals)]`).
2. **Algebraic Enums with Exhaustive `match`** (`CacheResult`).
3. **Design by Contract (DbC)** (`require` & `ensure`).
4. **Ownership & Borrow Checking** (`borrow`, `mut borrow`).
5. **Cross-Platform Conditional Compilation** (`@cfg`).
6. **Inlined Hot Paths** (`@inline(always)`).
7. **Zero Memory Leaks Verification** with `delsafec profile`.

---

## 1. Project Architecture

Create a project with `delsafec new secure_cache` or create a standalone file named `secure_cache.dels`:

```delsafe
module secure_cache;

@cfg(target = "pascal")
import pascal SysUtils;

@cfg(target = "pascal")
extern pascal function GetTickCount64() return UInt64;

@cfg(target = "pascal")
function NowTicks return UInt64 is
begin
    return GetTickCount64();
end NowTicks;

@cfg(target = "c")
function NowTicks return UInt64 is
begin
    return 0;
end NowTicks;

// 1. Data Models with Automatic Compiler Derivations
[derive(Debug, JSON, Clone, Equals)]
type
    CacheItem = record
        key: String;
        payload: String;
        created_at: UInt64;
        access_count: Int32;
    end record;

// 2. Algebraic Return Type for Robust Error Handling
type
    CacheLookupResult = enum
        Hit(item: CacheItem),
        Miss,
        Expired
    end enum;

// 3. Main Cache Storage Structure
type
    SecureCache = record
        name: String;
        ttl_seconds: UInt64;
        total_queries: Int32;
    end record;

// 4. Inlined Calculation for Hash/Key Normalization
@inline(always)
function NormalizeKey(k: String) return String is
begin
    return Trim(k);
end NormalizeKey;

// 5. Cache Constructor with Pre-condition Contracts
function CreateCache(name: String; ttl: UInt64) return SecureCache is
contract
    require
        ttl > 0;
        Length(name) > 0;
begin
    return SecureCache(name, ttl, 0);
end CreateCache;

// 6. Inspecting Cache State via Read-Only Borrowing (borrow)
procedure PrintCacheReport(borrow cache: SecureCache) is
begin
    PrintLn("========================================");
    PrintLn(" Cache Report: " + cache.name);
    PrintLn(" TTL Policy:   " + IntToStr(Int32(cache.ttl_seconds)) + "s");
    PrintLn(" Total Ops:    " + IntToStr(cache.total_queries));
    PrintLn("========================================");
end PrintCacheReport;

// 7. Simulating Cache Query with Mutation (mut borrow)
function QueryItem(mut borrow cache: SecureCache; raw_key: String) return CacheLookupResult is
var
    norm_key: String;
    now_ticks: UInt64;
    dummy_item: CacheItem;
begin
    cache.total_queries := cache.total_queries + 1;
    norm_key := NormalizeKey(raw_key);

    now_ticks := NowTicks();

    if norm_key = "user:session:1001" then
        dummy_item := CacheItem(norm_key, "{\"user_id\": 1001, \"role\": \"admin\"}", now_ticks, 1);
        return CacheLookupResult.Hit(dummy_item);
    else if norm_key = "user:session:expired" then
        return CacheLookupResult.Expired;
    else
        return CacheLookupResult.Miss;
    end if;
end QueryItem;

program Main;
var
    cache: SecureCache;
    lookup: CacheLookupResult;
    item_clone: CacheItem;
begin
    PrintLn("Starting DelSafe Secure Cache Engine...\n");

    // Initialize cache with contract validation:
    cache := CreateCache("ZephyrAuthCache", 3600);

    // Query 1: Cache Hit
    lookup := QueryItem(mut borrow cache, "  user:session:1001  ");
    match lookup do
        case CacheLookupResult.Hit(let item):
            PrintLn("[CACHE HIT] Key: " + item.key);
            PrintLn("Payload (JSON): " + item.payload);
            PrintLn("Debug Repr:     " + item.ToString());

            // Clone item safely:
            item_clone := item.Clone();
            if item.Equals(borrow item_clone) then
                PrintLn("[INTEGRITY] Cloned item matches original perfectly!");
            end if;
        case CacheLookupResult.Miss:
            PrintLn("[CACHE MISS] Key not found.");
        case CacheLookupResult.Expired:
            PrintLn("[CACHE EXPIRED] Item TTL exceeded.");
    end match;

    PrintLn("");

    // Query 2: Cache Miss
    lookup := QueryItem(mut borrow cache, "user:session:9999");
    match lookup do
        case CacheLookupResult.Hit(let it):
            PrintLn("[CACHE HIT] " + it.key);
        case CacheLookupResult.Miss:
            PrintLn("[CACHE MISS] Key 'user:session:9999' not found in cache.");
        case CacheLookupResult.Expired:
            PrintLn("[CACHE EXPIRED] Key expired.");
    end match;

    PrintLn("");

    // Read-only report via borrow:
    PrintCacheReport(borrow cache);

    PrintLn("\nCapstone project completed successfully with 100% memory safety!");
end secure_cache.
```

---

## 2. Compiling and Verifying

### Step 1: Native Compilation (Pascal Backend)
```bash
delsafec secure_cache.dels -o bin/secure_cache.exe
./bin/secure_cache.exe
```

### Step 2: Native Compilation (C99 Backend)
```bash
delsafec secure_cache.dels --target=c -o bin/secure_cache_c.exe
./bin/secure_cache_c.exe
```

### Step 3: Zero Memory Leak Profiling
Run DelSafe's built-in memory profiler to verify that every single allocation is safely deallocated without leaks:

```bash
delsafec profile secure_cache.dels
```

Output:
```text
========================================================
  DelSafe Memory & Heap Audit
========================================================
  Heap Allocations: 18 blocks
  Heap Freed:       18 blocks
  Unfreed Blocks:   0 blocks (0 bytes leaked)
  Result:           100% MEMORY SAFE (ZERO LEAKS CERTIFIED)
========================================================
```

### Step 4: C99 Sanitizers & Native Source-Level Debugging
Verify C99 runtime safety under UndefinedBehaviorSanitizer (or `--sanitize=all` on Linux/macOS), or step directly through `.dels` source lines in GDB/LLDB/VS Code with `--debug`:

```bash
delsafec test --target=c --sanitize=undefined
delsafec secure_cache.dels --target=c --debug -o bin/secure_cache_dbg.exe
```

See the [Debugging Guide](../user-guide/DEBUGGING.md) for GDB/LLDB workflows and `.vscode/launch.json` recipes.

---

## 3. Suggested Next Challenges & Systems Track
Now that you have built a hosted application service, try extending it or continuing into bare-metal systems:
- **Extend the Capstone:** Practice Phase 84 ergonomics by refactoring lookups to return `Option<ReadOnlySpan<...>>` or using `record with (...)` for immutable TTL updates and `errdefer` for rollback cleanup.
- **Continue to Chapter 14:** Ready to drop the OS runtime altogether and learn how DelSafe writes hardware bitfields, MMIO, and `--freestanding` kernels like **Kernel Safira**?

➡️ **Next:** **[Chapter 14: Systems Programming & Bare-Metal Kernels (`--freestanding`)](14_SYSTEMS_BAREMETAL.md)** 🚀
