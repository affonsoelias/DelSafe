# DelSafe Standard Library & Intrinsics Reference

DelSafe ships with its standard library in `std/*.dels` alongside built-in compiler intrinsics supported identically across Free Pascal and GCC/Clang C99 backends.

Import any standard library module using `import <Module>;` (for example, `import Math;`, `import FS;`, `import Sync;`).

---

## 1. Standard Library Modules (`std/*.dels`)

### `Bytes` (`std/bytes.dels`)
- **Types:** `ByteBuf`, `ByteReader`
- **Buffers, Endianness & Readers:** `NewBuf`, `FromBytes`, `FromStr`, `ToStr`, `BufLen`, `BufClear`, `AsBytes`, `PutByte`, `PutBytes`, `PutStr`, `PutU16BE`, `PutU16LE`, `PutU32BE`, `PutU32LE`, `PutU64BE`, `PutU64LE`, `NewReader`, `Remaining`, `ReadByte`, `ReadExact`, `ReadU16BE`, `ReadU16LE`, `ReadU32BE`, `ReadU32LE`, `ReadU64BE`, `ReadU64LE` (returning `Result<..., String>`)
- **`Span<UInt8>` & Encodings:** `SpanEquals`, `SpanToHex`, `SpanReadU16BE`, `SpanReadU32BE`, `SpanReadU32LE`, `SpanReadU64BE`, `EqualBytes`, `ConstantTimeEqual`, `Concat`, `SliceBytes`, `HexEncode`, `HexDecode`, `Base64Encode`, `Base64Decode`, `Base64UrlEncode`, `Base64UrlDecode`

### `Cli` (`std/cli.dels`)
- **Types:** `CliOption`, `CliArgs`
- **Routines:** `ParseArgs`, `ParseArgsWithValueFlags`, `ParseSystemArgs`, `HasFlag`, `GetOption`, `GetOptionOr`, `GetOptionInt`, `PositionalCount`, `PositionalAt` (supports `--flag`, `-f`, `--key=val`, value flags, and `--` separator)

### `Collections` (`std/collections.dels`)
- **Types:** `FixedBuffer { capacity: UInt32; count: UInt32; }`, `StringBuilder { buffer: String; length: UInt32; }`
- **Buffer & Builder Routines:**
  - `NewBuffer(borrow cap: UInt32) return FixedBuffer`
  - `IsFull(borrow buf: FixedBuffer) return Bool`
  - `Available(borrow buf: FixedBuffer) return UInt32`
  - `PushItem(mut borrow buf: FixedBuffer) return Bool`
  - `NewStringBuilder() return StringBuilder`
  - `Append(mut borrow sb: StringBuilder; borrow text: String)`
  - `ToString(borrow sb: StringBuilder) return String`
- **Generic Algorithms (`std/collections.dels`):**
  - `Sort<T>(mut borrow items: array of T)`, `SortBy<T>(mut borrow items: array of T; cmp: function(T, T) return Int32)`
  - `SortSpan<T>(s: Span<T>)`, `SortSpanBy<T>(s: Span<T>; cmp: function(T, T) return Int32)`
  - `BinarySearch<T>(borrow items: array of T; target: T) return Option<Int32>`, `BinarySearchSpan<T>(s: Span<T>; target: T) return Option<Int32>`
  - `IsSorted<T>(borrow items: array of T) return Bool`, `IsSortedSpan<T>(s: Span<T>) return Bool`
  - `Reverse<T>(mut borrow items: array of T)`, `ReverseSpan<T>(s: Span<T>)`
  - **UFCS Functional Helpers (arrays & `ReadOnlySpan<T>`):** `Filter<T>`, `Map<T, U>`, `Find<T>`, `Any<T>`, `All<T>`, `Fold<T, Acc>` and span equivalents `FilterSpan<T>`, `MapSpan<T, U>`, `FindSpan<T>`, `AnySpan<T>`, `AllSpan<T>`, `FoldSpan<T, Acc>` (call naturally via UFCS, e.g. `arr.Filter(IsEven)` or `sp.FoldSpan(0, SumAcc)`).

### `Crypto` (`std/crypto.dels`)
- **Hashing & KDF (NIST / RFC 4231 / RFC 6070):** `Sha256`, `Sha256Hex`, `Sha256Str`, `Sha512`, `Sha512Hex`, `Sha512Str`, `HmacSha256`, `HmacSha256Hex`, `HmacSha512`, `HmacSha512Hex`, `Pbkdf2Sha256`
- **Passwords, JWT, Equality & OS CSPRNG:** `HashPassword`, `VerifyPassword`, `JwtSignHS256`, `JwtVerifyHS256`, `CryptoEqual`, `ConstantTimeEqualStr`, `RandomBytes`, `RandomHex`, `RandomUInt64` (backed by `OsRandomBytes`)

### `DateTime` (`std/datetime.dels`)
- **Types:**
  - `DateTime { year, month, day, hour, minute, second, millisecond, offset_seconds: Int32 }`
  - `Duration { total_ms: Int64 }`
- **Calendar & Clocks:** `IsLeapYear(year)`, `DaysInMonth(year, month)`, `DayOfWeek(borrow dt)`, `IsoWeekday(borrow dt)`, `UnixMillisNow()`, `UnixSecondsNow()`, `LocalUtcOffsetSeconds()`, `NowUtc()`, `NowLocal()`
- **Constructors & Timezones:** `FromUnixSeconds(secs)`, `FromUnixMillis(ms)`, `FromUnixMillisWithOffset(ms, offset_seconds)`, `FromParts(year, month, day, hour, minute, second) return Result<DateTime, String>`, `FromPartsWithOffset(year, month, day, hour, minute, second, millisecond, offset_seconds) return Result<DateTime, String>`, `ToUnixMillis(borrow dt)`, `ToUnixSeconds(borrow dt)`, `ToUtc(borrow dt)`, `WithOffset(borrow dt, offset_seconds)`
- **Duration & Arithmetic:** `DurationFromMillis(ms)`, `DurationFromSeconds(secs)`, `DurationFromMinutes(mins)`, `DurationFromHours(hours)`, `DurationFromDays(days)`, `DurationMillis(borrow d)`, `DurationSeconds(borrow d)`, `AddDuration(borrow dt, borrow d)`, `SubDuration(borrow dt, borrow d)`, `Diff(borrow a, borrow b)`, `Compare(borrow a, borrow b)`
- **ISO-8601 Formatting & Parsing:** `FormatDate(borrow dt)`, `FormatTime(borrow dt)`, `FormatIso8601(borrow dt)`, `FormatIso8601Millis(borrow dt)`, `ParseIso8601(borrow s) return Result<DateTime, String>`

### `Env` (`std/env.dels`)
- **Types:** `EnvError = enum NotFound, InvalidName, InvalidInt, InvalidBool, OperationFailed end enum;`
- **Routines:**
  - `Has(borrow name)`, `Get(borrow name) return Option<String>`, `GetOr(borrow name, fallback)`, `GetRequired(borrow name) return Result<String, EnvError>`
  - `GetInt(borrow name) return Result<Int32, EnvError>`, `GetIntOr(borrow name, fallback)`, `GetBool(borrow name) return Result<Bool, EnvError>`, `GetBoolOr(borrow name, fallback)` (`1`/`true`/`yes`/`on`, `0`/`false`/`no`/`off`)
  - `SetVar(borrow name, value) return Result<Bool, EnvError>`, `UnsetVar(borrow name) return Result<Bool, EnvError>`
  - `CurrentDir() return Result<String, EnvError>`, `SetCurrentDir(borrow path) return Result<Bool, EnvError>`, `TempDir()`, `HomeDir() return Option<String>`, `Args() return array of String`

### `FS` (`std/fs.dels`)
- **Types:** `FileInfo { path: String; size_bytes: Int64; exists: Bool; is_dir: Bool; }`, `FsError = enum NotFound, AlreadyExists, ReadFailed, WriteFailed, InvalidPath end enum;`
- **Routines:**
  - `MakeDir`, `DeleteDir`, `RemoveFile`, `HasDir`, `GetFileSize`, `ReadDir`, `CopyFileTo`, `MoveFile`, `GetFileInfo`
  - **Result & Binary APIs:** `ReadBytes`, `WriteBytes`, `ReadText`, `WriteText`, `EnsureDir`, `RemoveFileSafe` (returning `Result<..., FsError>`)

### `IO` (`std/io.dels`)
- **Types:** `IOError = enum FileNotFound, PermissionDenied, DiskError end enum;`
- **Routines:**
  - `LogInfo`, `WriteOut`, `ReadLine`, `GetEnvVar`, `SetEnvVar`, `Exists`, `ReadAll`, `WriteAll`
  - **Result & Binary APIs:** `TryReadAll`, `TryWriteAll`, `TryReadBytes`, `TryWriteBytes` (returning `Result<..., IOError>`)

### `JSON` (`std/json.dels`)
- **Types:** `JsonError = enum InvalidJson, KeyNotFound, TypeMismatch end enum;`, `JsonBuilder { buffer: String; count: UInt32; }`
- **Builder Routines:** `NewJsonBuilder()`, `AddString`, `AddInt`, `AddFloat`, `AddBool`, `AddRaw`, `Build(borrow jb) return String`
- **Parser & Query Routines:**
  - `Validate(borrow json: String) return Bool`, `TryParse(borrow json: String) return Result<String, JsonError>`
  - `HasKey(borrow json, key: String) return Bool`
  - `GetString`, `GetInt`, `GetFloat`, `GetBool`, `GetObject`, `GetArray` (returning `Option<...>`)
  - Legacy `mut borrow` extractors: `ExtractString`, `ExtractInt`, `ExtractFloat`, `ExtractBool`, `ExtractObject`, `ExtractArray`
  - `ArrayLength(borrow json_array: String) return Int32`
  - `ArrayGet`, `ArrayGetString`, `ArrayGetInt`, `ArrayGetFloat`

### `Log` (`std/log.dels`) *(import as alias, e.g. `import Log as Logger;`, when also calling built-in math `Log()`)*
- **Types:** `LogLevel`, `LogFormat` (`Text`, `Json`), `LogField`, `Logger`
- **Routines:** `NewLogger`, `LevelToString`, `LevelRank`, `ShouldLog`, `Field`, `FieldInt`, `FieldBool`, `FormatEntry`, `LogWith`, `LogTrace`, `LogDebug`, `LogInfo`, `LogWarn`, `LogError`

### `Math` (`std/math.dels`)
- **Types:** `MathError = enum DivisionByZero, InvalidDomain end enum;`
- **Routines:** `Abs`, `Max`, `Min`, `Clamp` (with `require min_val <= max_val`), `SqrtSafe(borrow x: Float64) return Result<Float64, MathError>`, `DivSafe(a, b: Float64) return Result<Float64, MathError>`

### `Path` (`std/path.dels`)
- **Platform & Normalization:** `Separator()`, `IsSeparator(borrow ch)`, `IsAbsolute(borrow p)`, `IsRelative(borrow p)`, `ToSlash(borrow p)`, `ToNative(borrow p)`, `Normalize(borrow p)` (handles both `\` and `/`, `.` and `..`, drive roots, and UNC prefixes)
- **Manipulation & Components:** `JoinPaths(borrow a, b)`, `JoinAll(borrow parts)`, `DirName(borrow p)`, `BaseName(borrow p)`, `Stem(borrow p)`, `Extension(borrow p)`, `WithExtension(borrow p, ext)`, `HasExtension(borrow p, ext)`

### `Process` (`std/process.dels`)
- **Types:** `ProcessError`, `ProcessOutput { exit_code: Int32; stdout_text, stderr_text: String; }`
- **Routines:** `Run(prog, args)`, `RunInDir(prog, args, cwd)`, `RunChecked(prog, args)`, `RunCheckedInDir(prog, args, cwd)`, `OutputSuccess` (backed by `ExecProcess` without shell invocation)

### `Random` (`std/random.dels`) *(deterministic PRNG, separate from `std/crypto` OS CSPRNG)*
- **Types:** `Rng { s0, s1, s2, s3: UInt64; }` (SplitMix64 seeding + Xoshiro256** generator)
- **Routines:** `FromSeed(seed: UInt64)`, `FromSystemEntropy()`, `NextUInt64`, `NextUInt32`, `NextIntRange(min_val, max_val)`, `NextFloat` (`[0.0, 1.0)`), `NextFloatRange(min_val, max_val)`, `NextBool`, `NextChance(probability)`, `FillBytes(mut borrow r, mut borrow buf)`, `Shuffle<T>(mut borrow r, mut borrow items)`

### `Signal` (`std/signal.dels`)
- **Constants:** `SIG_INT: Int32 = 2`, `SIG_TERM: Int32 = 15`
- **Routines:** `InstallShutdownHook() return Bool`, `ShutdownRequested() return Bool`, `LastShutdownSignal() return Int32`, `ResetShutdownFlag()`, `TriggerShutdown(code: Int32)` (portable `SIGINT`/`SIGTERM` graceful shutdown hooks across Windows and POSIX)

### `Url` (`std/url.dels`)
- **Types:** `UrlError = enum EmptyInput, InvalidScheme, InvalidPort, InvalidPercentEncoding, InvalidHost end enum;`, `QueryParam { key, param_val: String; }`, `ParsedUrl { scheme, userinfo, host: String; port: Int32; path, query, fragment: String; }`
- **Encoding & Query Strings:** `PercentEncode`, `PercentDecode`, `FormEncode`, `FormDecode`, `ParseQuery`, `BuildQuery`, `QueryGet`, `QueryGetAll`, `QuerySet`, `QueryAppend`
- **URL Parsing & Formatting:** `Parse(borrow raw) return Result<ParsedUrl, UrlError>` (RFC 3986 scheme, userinfo, IPv4/host/IPv6 `[...]`, port validation), `FormatUrl(borrow u)`, `EffectivePort(borrow u)`, `Origin(borrow u)`

### `Strings` (`std/strings.dels`)
- **Routines:** `IsEmpty`, `Equals`, `PrintMessage`, `StrLen`, `GetChar`, `Substr`, `SplitBy`, `JoinWith`, `PadStart`, `PadEnd`, `RepeatText`, `ParseFloat`, `TryParseInt`, `TryParseFloat`

### `Net` (`std/net.dels`) & `HTTP` (`std/http.dels`)
- **`Net` Types:** `Socket`, `HttpRequest`, `HttpResponse`, `NetError`
- **`Net` Routines:** `NewSocket`, `Connect`, `SendData`, `CloseSocket`, `SocketListenServer`, `SocketAcceptClient`, `SocketConnectClient`, `SocketSendString`, `SocketRecvString`, `SocketCloseHandle`, `SocketSetTimeoutMs`, `SocketGetPeerIP`, `SocketSendRawHex`, `SocketRecvRawHex`, `BuildHttpRequest`, `BuildHttpResponse`, `ParseHttpRequest`, `ParseHttpResponse`, plus `Result`-returning `Listen`, `Accept`, `ConnectTo`, `SendBytes`, `RecvBytes`, `SendText`, `RecvText` (`Result<..., NetError>`)
- **`Net` Readiness Polling & Non-Blocking I/O:** Constants `POLL_READ = 1`, `POLL_WRITE = 2`, `POLL_ERR = 4`; routines `SocketSetNonBlockingMode(borrow s: Socket; non_blocking: Bool) return Bool`, `SocketPollReady(borrow s: Socket; events: Int32; timeout_ms: Int32) return Int32`, `SocketPollFds(borrow fds: array of Int32; borrow events: array of Int32; timeout_ms: Int32) return array of Int32`
- **`HTTP` Server & Local Types/Routines:** `Client`, `Server`, `NewClient`, `Get`, `Post`, `NewServer`, `AcceptRequest`, `SendResponse`, `StopServer`
- **`HTTP` Outbound HTTPS Client (`libcurl` FFI, default-on TLS verification):**
  - **Types:** `HttpHeader { name, hdr_val: String }`, `HttpsOptions { timeout_ms, connect_timeout_ms: Int32; verify_tls, follow_redirects: Bool; ca_bundle_path, no_proxy, user_agent: String; max_response_bytes: Int32; headers: array of HttpHeader; }`, `HttpsResponse { status_code: UInt32; content_type, body, headers_raw, effective_url: String; }`
  - **Routines:** `HttpsBackendVersion()`, `DefaultHttpsOptions()`, `AddHeader(mut borrow opts, borrow name, value)`, `HttpsRequest(borrow method, url, content_type, body, borrow opts) return Result<HttpsResponse, String>`, `HttpsGet(borrow url, borrow opts)`, `HttpsPost(borrow url, content_type, body, borrow opts)`, `HttpsPut(borrow url, content_type, body, borrow opts)`, `HttpsDelete(borrow url, borrow opts)`, `HttpsGetJson(borrow url, borrow opts)`, `HttpsPostJson(borrow url, json_body, borrow opts)`, `GetResponseHeader(borrow resp, borrow header_name) return Option<String>`
  - **Notes:** Resolves `curl` / `libcurl` via `pkg-config` or `vcpkg` (`--sys-lib=curl` / `--vcpkg` / `"system_libs"`), bundles MSYS2/`vcpkg` TLS DLLs on Windows, validates CR/LF/NUL in headers, and enforces bounded response buffers.

### `Sync` (`std/sync.dels`)
- **Types:** `AtomicInt32`, `Mutex`
- **Atomics:** `NewAtomic`, `AtomicLoad`, `AtomicStore`, `AtomicFetchAdd`, `AtomicAdd`, `AtomicCompareExchange`, `AtomicDestroy`
- **Mutexes:** `NewMutex`, `Lock`, `Unlock`, `IsLocked`, `MutexLock`, `MutexTryLock`, `MutexUnlock`, `MutexDestroy`

### `Testing` (`std/testing.dels`)
- **Types:** `TestContext`
- **Routines:** `NewSuite`, `BeginCase`, `EndCase`, `RecordFailure`, `ExpectTrue`, `ExpectFalse`, `ExpectEqInt`, `ExpectEqStr`, `ExpectEqBool`, `ExpectNear`, `ExpectContains`, `ExpectBytesEq`, `ExpectOkStr`, `ExpectErrStr`, `ExpectOkInt`, `ExpectErrInt`, `FailureCount`, `AllPassed`, `FormatReport`, `FinishSuite`

### `Time` (`std/time.dels`)
- **Types:** `Timer { start_ns: UInt64; stop_ns: UInt64; is_running: Bool; }`
- **Routines:** `NowNs`, `Sleep(ms: UInt32)`, `NewTimer`, `StartTimer`, `StopTimer`, `ElapsedNs`, `ElapsedMs`

### `UTF8` (`std/utf8.dels`)
- **Types:** `Utf8DecodeResult { codepoint: UInt32; byte_len: Int32; valid: Bool; }`
- **Validation & Iteration:** `ByteLen(borrow s)`, `CharByteLen(first_byte)`, `DecodeAt(borrow s, byte_idx) return Utf8DecodeResult`, `IsValid(borrow s) return Bool`, `IsCharBoundary(borrow s, byte_idx) return Bool`, `CharCount(borrow s) return Int32`, `EncodeCodepoint(cp: UInt32) return Result<String, String>`, `Codepoints(borrow s) return array of UInt32`, `TryCodepoints(borrow s) return Result<array of UInt32, String>`
- **Character-Aware Indexing & Slicing:** `Chars(borrow s) return array of String`, `CharIndexToByteOffset(borrow s, char_idx) return Int32`, `CharAtIndex(borrow s, char_idx) return Option<String>`, `CodepointAtIndex(borrow s, char_idx) return Option<UInt32>`, `SliceChars(borrow s, start_char, count) return String`, `TruncateChars(borrow s, max_chars) return String`, `LossyToString(borrow s) return String`

---

## 2. Built-In Compiler Intrinsics & UFCS Methods

These intrinsics are available globally without extra imports:

- **Console & Assertions:** `Print(...)`, `PrintLn(...)`, `ReadLn()`, `Assert(cond[, msg])`
- **Strings & Conversions:** `Length(s)`, `CharAt(s, idx)`, `Substring(s, start, count)`, `Trim`, `UpperCase`, `LowerCase`, `StartsWith`, `EndsWith`, `Contains`, `IndexOf`, `Replace`, `Split`, `Join`, `PadLeft`, `PadRight`, `RepeatStr`, `IntToStr`, `FloatToStr`, `StrToInt`, `StrToFloat`, `TryStrToInt`, `TryStrToFloat`, `Ord(ch)`, `Chr(n)`
- **Math & Checked Overflow Intrinsics:** `Abs`, `Min`, `Max`, `Clamp`, `Sqrt`, `Floor`, `Ceil`, `Round`, `Pow`, `Exp`, `Log`, `Sin`, `Cos`, `Tan`, `Atan2`, `RandomInt`, `RandomFloat`; integer overflow helpers `WrappingAdd`/`WrappingSub`/`WrappingMul`, `CheckedAdd`/`CheckedSub`/`CheckedMul` (returning `Option<T>`), `SaturatingAdd`/`SaturatingSub`/`SaturatingMul`
- **Dynamic Arrays (`array of T`) & Maps (`map[K]V`):** `SetLength`, `Length`, `.Push()`, `.Pop()`, `.Clear()`, `.Insert()`, `.Delete()`, `.Slice()`, `.Contains()`, `.Remove()`, `.Count()`
- **File System, Binary I/O, Environment, Sockets, Crypto & Process (hosted):** `FileExists`, `ReadFile`, `WriteFile`, `ReadFileBytes`, `WriteFileBytes`, `CreateDir`, `RemoveDir`, `DeleteFile`, `DirExists`, `ListDir`, `CopyFile`, `RenameFile`, `GetEnv`, `SetEnv`, `HasEnv`, `UnsetEnv`, `GetCwd`, `SetCwd`, `GetTempDir`, `SocketSendBytes`, `SocketRecvBytes`, `OsRandomBytes`, `ExecProcess`
- **Memory & Concurrency:** `Box(val)`, `Free(x)`, `Dispose(x)`, `Default(T)`, `SizeOf(T)`, `Inc(x)`, `Dec(x)`, `NewChannel<T>(cap)`, `Send`, `Recv`, `TrySend`, `TryRecv`, `CloseChannel`, `IsChannelEmpty`, `IsChannelClosed`, `ChannelLen`, `DestroyChannel`
- **Low-Level Memory, Layout, Views & Bit Intrinsics (`--freestanding` safe):** `PtrFromAddr<T>(addr)`, `AddrOf(ptr)`, `VolatileRead<T>(ptr)`, `VolatileWrite<T>(ptr, val)`, `AlignOf(T)` / `AlignOf<T>()`, `OffsetOf(Rec, field)`, `SpanFromPtr<T>(ptr, len)`, `SpanFromArray(arr)` / `arr.AsSpan()`, `AsReadOnlySpan(arr)` / `arr.AsReadOnlySpan()`, `str.AsBytes()` (`ReadOnlySpan<UInt8>`), `SubSpan(s, start, len)` / `s.SubSpan(...)`, `BitMask(w)`, `BitTest(v, bit)`, `BitSet(v, bit)`, `BitClear(v, bit)`, `BitExtract(v, lsb, w)`, `BitInsert(v, lsb, w, val)`
- **FFI & C-String Boundaries (hosted-only):** `CStrToString(cs)` (fresh owned copy from `CStr`, `nil` -> `""`), `StringAsCStr(borrow s)` (borrowed null-terminated `CStr` view; implicit `CStr -> String` raises `E0308`)
- **Freestanding Atomics & Memory Barriers (`--freestanding` safe):** `AtomicLoad<T>(ptr)`, `AtomicStore<T>(ptr, val)`, `AtomicExchange<T>(ptr, val)`, `AtomicFetchAdd<T>(ptr, delta)`, `AtomicFetchSub<T>(ptr, delta)`, `AtomicCompareExchange<T>(ptr, expected, desired)` (all inside `unsafe`), plus safe `MemoryFence()`, `ReadFence()`, `WriteFence()`, `CompilerFence()`, `CpuRelax()`

---

## 3. Standard Library API Conventions

All standard library modules follow consistent signatures across both native backends:

- **Error Handling (`Result<T, E>` vs. `Option<T>`)**:
  - Fallible operations that can fail for domain or OS reasons return `Result<T, ModuleError>` (or `Result<T, String>` for human-readable parse diagnostics).
  - Non-error lookups (missing keys, empty collections, optional searches such as `BinarySearch`, `QueryGet`, `GetString`, `Env.Get`) return `Option<T>`.
- **Parameter Ownership (`borrow`, `mut borrow`, and by-value)**:
  - Pass `String`, dynamic `array of T`, and larger `record` parameters by `borrow` for read-only inspection and `mut borrow` for in-place mutation (`Sort`, `Reverse`, `Shuffle`, `QuerySet`, `Next*`).
  - Pass scalars (`Int32`, `UInt64`, `Float64`, `Bool`), small `enum` values, and non-owning `Span<T>` views by value.
- **Naming Hygiene Across Dual Backends**:
  - Avoid DelSafe reserved keywords (`set`, `require`, `map`, `begin`, `end`) as exported symbol names (use `SetVar`/`UnsetVar`/`GetRequired` in `std/env.dels`).
  - Avoid colliding exported routine or type names with global compiler intrinsics (`Join`, `Length`), Pascal RTL symbols (`Format` -> `FormatUrl`), or the parent `module` identifier (`Url` module -> `ParsedUrl` record) so qualified imports (`Module.Symbol(...)`) resolve cleanly everywhere.
