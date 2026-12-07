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
- **Routines:**
  - `NewBuffer(borrow cap: UInt32) return FixedBuffer`
  - `IsFull(borrow buf: FixedBuffer) return Bool`
  - `Available(borrow buf: FixedBuffer) return UInt32`
  - `PushItem(mut borrow buf: FixedBuffer) return Bool`
  - `NewStringBuilder() return StringBuilder`
  - `Append(mut borrow sb: StringBuilder; borrow text: String)`
  - `ToString(borrow sb: StringBuilder) return String`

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
- **Types:** `JsonBuilder { buffer: String; count: UInt32; }`
- **Builder Routines:** `NewJsonBuilder()`, `AddString`, `AddInt`, `AddFloat`, `AddBool`, `AddRaw`, `Build(borrow jb) return String`
- **Parser & Query Routines:**
  - `Validate(borrow json: String) return Bool`
  - `HasKey(borrow json, key: String) return Bool`
  - `ExtractString`, `ExtractInt`, `ExtractFloat`, `ExtractBool`, `ExtractObject`, `ExtractArray`
  - `ArrayLength(borrow json_array: String) return Int32`
  - `ArrayGet`, `ArrayGetString`, `ArrayGetInt`, `ArrayGetFloat`

### `Log` (`std/log.dels`) *(import as alias, e.g. `import Log as Logger;`, when also calling built-in math `Log()`)*
- **Types:** `LogLevel`, `LogFormat` (`Text`, `Json`), `LogField`, `Logger`
- **Routines:** `NewLogger`, `LevelToString`, `LevelRank`, `ShouldLog`, `Field`, `FieldInt`, `FieldBool`, `FormatEntry`, `LogWith`, `LogTrace`, `LogDebug`, `LogInfo`, `LogWarn`, `LogError`

### `Math` (`std/math.dels`)
- **Types:** `MathError = enum DivisionByZero, InvalidDomain end enum;`
- **Routines:** `Abs`, `Max`, `Min`, `Clamp` (with `require min_val <= max_val`), `SqrtSafe(borrow x: Float64) return Result<Float64, MathError>`

### `Process` (`std/process.dels`)
- **Types:** `ProcessError`, `ProcessOutput { exit_code: Int32; stdout_text, stderr_text: String; }`
- **Routines:** `Run(prog, args)`, `RunInDir(prog, args, cwd)`, `RunChecked(prog, args)`, `RunCheckedInDir(prog, args, cwd)`, `OutputSuccess` (backed by `ExecProcess` without shell invocation)

### `Strings` (`std/strings.dels`)
- **Routines:** `IsEmpty`, `Equals`, `PrintMessage`, `StrLen`, `GetChar`, `Substr`, `SplitBy`, `JoinWith`, `PadStart`, `PadEnd`, `RepeatText`, `ParseFloat`, `TryParseInt`, `TryParseFloat`

### `Net` (`std/net.dels`) & `HTTP` (`std/http.dels`)
- **`Net` Types:** `Socket`, `HttpRequest`, `HttpResponse`, `NetError`
- **`Net` Routines:** `NewSocket`, `Connect`, `SendData`, `CloseSocket`, `SocketListenServer`, `SocketAcceptClient`, `SocketConnectClient`, `SocketSendString`, `SocketRecvString`, `SocketCloseHandle`, `SocketSetTimeoutMs`, `SocketGetPeerIP`, `SocketSendRawHex`, `SocketRecvRawHex`, `BuildHttpRequest`, `BuildHttpResponse`, `ParseHttpRequest`, `ParseHttpResponse`, plus `Result`-returning `Listen`, `Accept`, `ConnectTo`, `SendBytes`, `RecvBytes`, `SendText`, `RecvText` (`Result<..., NetError>`)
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
- **Math:** `Abs`, `Min`, `Max`, `Clamp`, `Sqrt`, `Floor`, `Ceil`, `Round`, `Pow`, `Exp`, `Log`, `Sin`, `Cos`, `Tan`, `Atan2`, `RandomInt`, `RandomFloat`
- **Dynamic Arrays (`array of T`) & Maps (`map[K]V`):** `SetLength`, `Length`, `.Push()`, `.Pop()`, `.Clear()`, `.Insert()`, `.Delete()`, `.Slice()`, `.Contains()`, `.Remove()`, `.Count()`
- **File System, Binary I/O, Sockets, Crypto & Process (hosted):** `FileExists`, `ReadFile`, `WriteFile`, `ReadFileBytes`, `WriteFileBytes`, `CreateDir`, `RemoveDir`, `DeleteFile`, `DirExists`, `ListDir`, `CopyFile`, `RenameFile`, `GetEnv`, `SetEnv`, `SocketSendBytes`, `SocketRecvBytes`, `OsRandomBytes`, `ExecProcess`
- **Memory & Concurrency:** `Box(val)`, `Free(x)`, `Dispose(x)`, `Default(T)`, `SizeOf(T)`, `Inc(x)`, `Dec(x)`, `NewChannel<T>(cap)`, `Send`, `Recv`, `TrySend`, `TryRecv`, `CloseChannel`, `IsChannelEmpty`, `IsChannelClosed`, `ChannelLen`, `DestroyChannel`
- **Low-Level Memory, Layout, Views & Bit Intrinsics (`--freestanding` safe):** `PtrFromAddr<T>(addr)`, `AddrOf(ptr)`, `VolatileRead<T>(ptr)`, `VolatileWrite<T>(ptr, val)`, `AlignOf(T)` / `AlignOf<T>()`, `OffsetOf(Rec, field)`, `SpanFromPtr<T>(ptr, len)`, `SpanFromArray(arr)` / `arr.AsSpan()`, `SubSpan(s, start, len)` / `s.SubSpan(...)`, `BitMask(w)`, `BitTest(v, bit)`, `BitSet(v, bit)`, `BitClear(v, bit)`, `BitExtract(v, lsb, w)`, `BitInsert(v, lsb, w, val)`
- **FFI & C-String Boundaries (hosted-only):** `CStrToString(cs)` (fresh owned copy from `CStr`, `nil` -> `""`), `StringAsCStr(borrow s)` (borrowed null-terminated `CStr` view; implicit `CStr -> String` raises `E0308`)
- **Freestanding Atomics & Memory Barriers (`--freestanding` safe):** `AtomicLoad<T>(ptr)`, `AtomicStore<T>(ptr, val)`, `AtomicExchange<T>(ptr, val)`, `AtomicFetchAdd<T>(ptr, delta)`, `AtomicFetchSub<T>(ptr, delta)`, `AtomicCompareExchange<T>(ptr, expected, desired)` (all inside `unsafe`), plus safe `MemoryFence()`, `ReadFence()`, `WriteFence()`, `CompilerFence()`, `CpuRelax()`
