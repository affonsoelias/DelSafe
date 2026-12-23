
Program delsafec;

{$mode objfpc}{$H+}
{$codepage utf8}

// =============================================================================
// delsafec — Main Compiler Driver & CLI Dispatcher
// -----------------------------------------------------------------------------
// Purpose:        Entry point for `delsafec`. Parses CLI flags, loads imported
//                 modules, runs Frontend -> TypeCheck -> BorrowCheck -> Lower ->
//                 Optimize -> Pascal/C99/WASM/JS Emitters -> Native Toolchain.
// Docs:           docs/compiler-guide/00_PROJECT_MAP.md, 01_LIFE_OF_A_PROGRAM.md
//
// Section Map:
//   - Banner, Help & Diagnostics : PrintBanner, PrintUsage, ReportCLIException
//   - Search Paths & Imports     : InitGlobalPaths, FindModuleFile, CollectModuleImports
//   - Compilation Pipeline       : CompileFile / CompileModule & unit emission
//   - Test, Diff & CLI Commands  : RunUnitTestSuite, Main CLI command dispatch
// =============================================================================

Uses 
SysUtils, Classes, Process,
uDelSafeTokens,
uDelSafeLexer,
uDelSafeAST,
uDelSafeParser,
uDelSafeSymbols,
uDelSafeTypeChecker,
uDelSafeBorrowChecker,
uDelSafeLowering,
uDelSafeEmitterPascal,
uDelSafeEmitterC,
uDelSafeToolchain,
uDelSafeConfig,
uDelSafeJSONDiag,
uDelSafeLSP,
uDelSafeProject,
uDelSafeFormatter,
uDelSafeIncremental,
uDelSafeOptimizer,
uDelSafeDoc,
uDelSafeRegistry,
uDelSafeHeaderGen,
uDelSafeBenchmark,
uDelSafeDerives,
uDelSafeLinter,
uDelSafeProfiler,
uDelSafeCfg,
uDelSafeUpgrade,
uDelSafeFuzzer,
uDelSafeBindgen,
uDelSafeDiagnostics,
uDelSafeVerify;

Procedure PrintBanner;
Begin
  WriteLn('========================================================');
  WriteLn(Format('  DelSafe Compiler (delsafec) - Version %s', [DELSAFE_COMPILER_VERSION]));
  WriteLn('  Pascal Structure + Pascal Safety + AI-Native Design   ');
  WriteLn('========================================================');
End;

Procedure PrintVersionInfo;
Var
  OSName, ArchName, ActiveChannel, VerStr: string;
Begin
  TDelSafeUpgrade.DetectPlatform(OSName, ArchName);
  ActiveChannel := TDelSafeUpgrade.GetConfiguredChannel;
  If DELSAFE_BUILD_COMMIT <> '' Then
    VerStr := DELSAFE_COMPILER_VERSION + '+' + DELSAFE_BUILD_COMMIT
  Else
    VerStr := DELSAFE_COMPILER_VERSION;
  WriteLn(Format('delsafec %s (%s, %s-%s, channel: %s)', [VerStr, DELSAFE_BUILD_DATE, OSName, ArchName, ActiveChannel]));
End;

Procedure PrintUsage;
Begin
  WriteLn('Usage: delsafec <command | file.dels> [options]');
  WriteLn('');
  WriteLn('Build and Execution Commands:');
  WriteLn('  build             Compile the current project or workspace (-p <member>, --workspace)');
  WriteLn('  run               Compile and immediately run the project binary (-p <member>)');
  WriteLn('  check [path]      Fast syntax, type, and borrow check without native codegen/linking (--verify, --emit-json-diag)');
  WriteLn('  watch <mode>      Watch .dels files and re-run check, run, test, or build on save (--interval=ms, --once)');
  WriteLn('  test [filter]     Run unit tests (--target=pascal|c|all, --both, --no-cache, --coverage, --coverage-lcov=<f>, --coverage-json=<f>, -p <member>, --workspace)');
  WriteLn('  bench [filter]    Run benchmark suite (--compare to compare backends)');
  WriteLn('  profile <file>    Run profiling and memory audit (--runs=N, --json)');
  WriteLn('  verify <file>     Formally verify contracts & subranges via SMT solver (Z3 / cvc5)');
  WriteLn('  fuzz <file.dels>  Build and run C99 fuzz harness (--replay, --corpus=<dir>, --time=N)');
  WriteLn('  lint [path]       Run static code quality analysis (--fix, --json, --ptr-style=both|intrinsic|cast)');
  WriteLn('  fix <file|dir>    Automatically apply machine-applicable compiler fixes (--dry-run)');
  WriteLn('  fmt [path]        Format DelSafe code according to canonical rules (--check for CI/CD)');
  WriteLn('  doc [path]        Generate canonical project documentation (HTML, Markdown, and Doctests)');
  WriteLn('  emit-header <file> Generate ANSI C/C++-compatible C header (.h)');
  WriteLn('  bindgen <file>    Generate DelSafe Unit bindings from a C header (.h) or Pascal unit (--pascal, --safe-wrapper)');
  WriteLn('  channel [name]    View or switch the active release channel (stable, nightly)');
  WriteLn('  upgrade           Upgrade the DelSafe compiler toolchain (--check, --binary, --from-source, --rollback)');
  WriteLn('  clean             Clean project build artifacts (bin/ and generated/)');
  WriteLn('');
  WriteLn('Code Emission and Inspection Commands (BlaiseVue Integration):');
  WriteLn('  emit <pascal|c|wasm|runtime> [file] [options]');
  WriteLn('                    Emit transpiled code, Wasm binary, or shared runtime unit');
  WriteLn('    --unit          Generate in Free Pascal Unit format (unit/interface/implementation)');
  WriteLn('    --freestanding  Emit bare-metal / no-RTL code (also via "profile": "freestanding" in delsafe.json)');
  WriteLn('    --hosted        Force hosted OS/RTL profile (overrides delsafe.json)');
  WriteLn('    --shared-runtime Generate/use shared uDelSafeRuntime.pas with --unit (BlaiseVue)');
  WriteLn('    --manifest      Generate .wasm.json export manifest alongside .wasm');
  WriteLn('    --out-dir=<dir> Specify the destination directory for generated files (-d)');
  WriteLn('    --stdout        Print the code directly to the console without saving to disk');
  WriteLn('    --silent, -s    Silent headless mode for external tooling and pipelines');
  WriteLn('    --watch, -w     Watch source file for changes and regenerate automatically');
  WriteLn('    -o <file>       Specify the exact output file name');
  WriteLn('');
  WriteLn('Project and Package Management Commands:');
  WriteLn(
      '  new [name | .] [--lib] [--clean]  Create a new app or library (--clean for minimal layout, --author, --license, --repo)'
  );
  WriteLn(
      '  pkg <subcommand>  Package manager (add, add-sys, add-fpc, remove, update, publish, search, audit, list, clean)'
  );
  WriteLn('  publish           Publish package to delsafe-ecosystem PR or --local (--dry-run, --no-verify, --subdir=<p>, --tag=<t>, --out-entry=<f>)');
  WriteLn('  search <query>    Search community packages available in the Registry (--registry=<url>)');
  WriteLn('  test [filter]     Run unit tests from the tests/ directory (--target=all, --sanitize=..., --diff)');
  WriteLn('  config <subcmd>   Configure toolchain paths (set, get, unset, list, show, path) [--project] [--force]');
  WriteLn(
      '  build             Compile the current project based on the delsafe.json manifest'
  );
  WriteLn(
      '  run               Compile and immediately run the project binary'
  );
  WriteLn(
      '  lsp               Start the language server (Language Server Protocol)'
  );
  WriteLn('');
  WriteLn('Subcommands of "delsafec pkg":');
  WriteLn('  pkg add <package>    Add a dependency to the project (Git, Local, or Registry; --registry=<url>)');
  WriteLn('  pkg add-sys <lib>    Install via MSYS2/vcpkg / verify via pkg-config & register');
  WriteLn('  pkg add-fpc <pkg>    Install via fppkg / locate FPC/OPM units & register');
  WriteLn('  pkg remove <package> Remove a dependency from delsafe.json and clean caches (rm)');
  WriteLn('  pkg update [package] Update Git dependencies and synchronize the lockfile (upgrade)');
  WriteLn('  pkg audit            Inspect cryptographic integrity and TLS security');
  WriteLn('  pkg list             Display the list of declared project dependencies (ls)');
  WriteLn('  pkg clean            Clean the global package cache (~/.delsafe/cache)');
  WriteLn('');
  WriteLn('Main Options:');
  WriteLn('  --doctor          Verify and diagnose the environment (FPC, GCC, Clang, Pas2JS, optional Z3/cvc5, --check-dlls[=<file>])');
  WriteLn('  --target=pascal   Compile generating Object Pascal and invoke FPC (Default)');
  WriteLn('  --target=c        Compile generating C99 and invoke GCC or Clang');
  WriteLn('  --target=wasm     Compile generating WebAssembly binary (.wasm) via Clang');
  WriteLn('  --target=js       Compile generating JavaScript (.js) via Pas2JS');
  WriteLn('  --cc=<gcc|clang>  Select the native C compiler (default: gcc)');
  WriteLn('  --sanitize=<mode> Enable C99 sanitizers: address, undefined, thread, or all');
  WriteLn('  --backend=<name>  Override the target toolchain (e.g., clang, pas2js)');
  WriteLn('  --html            Generate minimal HTML wrapper to test .wasm or .js in the browser');
  WriteLn('  --check-only      Run syntax, type, and borrow checker analysis only');
  WriteLn('  --verify          Run formal SMT contract verification (Z3/cvc5) before codegen');
  WriteLn('  --solver=<name>   Select SMT solver for verify/--verify (auto, z3, cvc5)');
  WriteLn('  --emit-smt        Print generated SMT-LIB 2 queries during verification');
  WriteLn('  --timeout=<ms>    Per-obligation SMT solver timeout in milliseconds (default: 5000)');
  WriteLn('  --incremental     Enable incremental compilation based on SHA-256 hashes');
  WriteLn('  --force           Force full recompilation ignoring the object cache');
  WriteLn('  --release         Release mode: optimize AST and enable -O3, DCE, and symbol stripping');
  WriteLn('  --overflow-checks=<on|off> Configure integer overflow checks (default: on in safe/debug builds, off in --release / --freestanding)');
  WriteLn('  --debug, -g       Debug mode: emit DWARF symbols (-g / -gw -gl) and C99 #line .dels source maps');
  WriteLn('  --no-line-directives  Disable C99 #line directives when compiling with --debug / -g');
  WriteLn('  --opt, -O         Enable AST optimizer (Constant Folding and Dead Code Elimination)');
  WriteLn('  --dump-tokens     Display the Lexer token list');
  WriteLn('  --dump-ast        Display the Abstract Syntax Tree (AST)');
  WriteLn('  --emit-json-diag  Generate structured JSON diagnostics (v2.0)');
  WriteLn('  --explain <CODE>  Display detailed explanation and examples for an error code (or "list")');
  WriteLn('  --no-color        Disable ANSI terminal colors in error snippets (or set NO_COLOR=1)');
  WriteLn('  --max-errors=N    Maximum errors to report per compilation pass (default: 20)');
  WriteLn(

 '  --lsp             Start the language server (Language Server Protocol)'
  );
  WriteLn('  -o <file.exe>     Specify the output executable file name');
  WriteLn('  -FE <dir>         Set output directory for final executables');
  WriteLn('  -FU <dir>         Set output directory for compiled FPC units (.ppu/.o)');
  WriteLn('  --out-pascal <dir> Set directory where generated .pas sources are written');
  WriteLn('  --out-c <dir>     Set directory where generated .c sources are written');
  WriteLn('  --os=<name>       Target OS for cross-compilation (linux, windows, macos)');
  WriteLn('  --arch=<arch>     Target CPU architecture (x86_64, aarch64)');
  WriteLn('  --target-triple=<t> Explicit LLVM/Zig target triple (e.g. aarch64-linux-gnu, x86_64-linux-musl)');
  WriteLn('  --libc=<name>     Target C library for Linux cross-builds (musl, gnu)');
  WriteLn('  --sysroot=<dir>   Target root filesystem for Clang cross-compilation');
  WriteLn('  --cross-tool=<t>  Select cross-compiler driver: auto, zig, clang, docker');
  WriteLn('  --static          Statically link executables when cross-compiling');
  WriteLn('  --docker-image=<i> Container image for --cross-tool=docker');
  WriteLn('  --unit            Emit/compile code as a Pascal Unit (unit... interface... implementation... end.)');
  WriteLn('  -I <dir>          Add search directory for DelSafe modules and C headers');
  WriteLn('  -Fu <dir>         Add search directory for Free Pascal units (.pas/.ppu)');
  WriteLn('  -L <dir>          Add search directory for native libraries (.a/.lib)');
  WriteLn('  -l <lib>          Link with a C/system library (e.g., -lraylib, -lsqlite3)');
  WriteLn('  --c-source <.c>   Compile an additional C file into the final executable');
  WriteLn('  --shared-lib <.dll> Copy shared library (.dll/.so) to the executable directory');
  WriteLn('  --sys-lib=<lib>   Resolve native C library via pkg-config / vcpkg and bundle DLLs');
  WriteLn('  --vcpkg-triplet=<t> Select vcpkg triplet (e.g. x64-mingw-dynamic, x64-windows)');
  WriteLn('  --fpc-pkg=<pkg>   Include Free Pascal package units (fppkg / Lazarus OPM)');
  WriteLn('  --bundle-dlls     Auto-copy transitive MSYS2/vcpkg DLLs next to exe (default on Windows)');
  WriteLn('  --no-bundle-dlls  Disable automatic MSYS2/vcpkg DLL bundling');
  WriteLn('  -V, --version     Display compiler version and host platform');
  WriteLn('  -h, --help        Display this help message');
End;

Function LoadFileContent(Const FileName: String): string;

Var 
  FileStream: TFileStream;
  StringStream: TStringStream;
Begin
  If Not FileExists(FileName) Then
    raise Exception.CreateFmt('File not found: "%s"', [FileName]);

  FileStream := TFileStream.Create(FileName, fmOpenRead Or fmShareDenyWrite);
  StringStream := TStringStream.Create('');
  Try
    StringStream.CopyFrom(FileStream, FileStream.Size);
    Result := StringStream.DataString;
  Finally
    StringStream.Free;
    FileStream.Free;
End;
End;

Procedure DumpTokens(Const SourceFile: String);

Var 
  Source: string;
  Lexer: TDelSafeLexer;
  Tok: TToken;
  Count: Integer;
Begin
  Source := LoadFileContent(SourceFile);
  Lexer := TDelSafeLexer.Create(Source);
  Try
    WriteLn(Format('--- Lexical Analysis (Tokens) of: %s ---', [SourceFile]));
    Count := 0;
    Repeat
      Tok := Lexer.NextToken;
      Inc(Count);
      WriteLn(Format('[Line %3d, Col %3d] %-16s : "%s"',
              [Tok.Line, Tok.Col, TokenKindToString(Tok.Kind), Tok.Value]));
    Until Tok.Kind = tokEOF;
    WriteLn(Format('Total tokens analyzed: %d', [Count]));
  Finally
    Lexer.Free;
End;
End;

Function ExtractLastSegment(Const S: String): string;

Var 
  I: Integer;
Begin
  For I := Length(S) Downto 1 Do
    If S[I] = '.' Then
      Exit(Copy(S, I + 1, Length(S)));
  Result := S;
End;

Function CamelToSnake(Const S: String): string;

Var 
  I: Integer;
Begin
  Result := '';
  For I := 1 To Length(S) Do
    Begin
      If (S[I] In ['A'..'Z']) And (I > 1) And (S[I - 1] <> '.') And (S[I - 1] <>
         '_') And (S[I - 1] <> '/') And (S[I - 1] <> '\') Then
        Result := Result + '_' + LowerCase(S[I])
      Else
        Result := Result + LowerCase(S[I]);
    End;
End;

Var
  GlobalIncludePaths: TStringList = nil;
  GlobalPascalUnitPaths: TStringList = nil;
  GlobalCSources: TStringList = nil;
  GlobalLibDirs: TStringList = nil;
  GlobalLibs: TStringList = nil;
  GlobalSharedLibs: TStringList = nil;
  GlobalExtraCFlags: TStringList = nil;
  GlobalSystemLibs: TStringList = nil;
  GlobalPascalPackages: TStringList = nil;
  GlobalBundleDlls: Boolean = True;
  GlobalOutBinDir: string = '';
  GlobalOutPascalSrcDir: string = '';
  GlobalOutPascalUnitDir: string = '';
  GlobalOutCSrcDir: string = '';
  GlobalAsUnit: Boolean = False;
  GlobalCCompiler: string = 'gcc';
  GlobalTargetKind: string = 'pascal';
  GlobalTargetExplicit: Boolean = False;
  GlobalBackendOverride: string = '';
  GlobalTargetOS: string = '';
  GlobalTargetArch: string = '';
  GlobalTargetTriple: string = '';
  GlobalTargetLibc: string = '';
  GlobalSysroot: string = '';
  GlobalCrossTool: string = '';
  GlobalDockerImage: string = '';
  GlobalVcpkgTriplet: string = '';
  GlobalStaticLink: Boolean = False;
  GlobalStaticExplicit: Boolean = False;
  GlobalEmitHtmlWrapper: Boolean = False;
  GlobalOptionSharedLib: Boolean = False;
  GlobalEmitHeader: Boolean = False;
  GlobalSharedRuntime: Boolean = False;
  GlobalSourceFileDisplay: string = '';
  GlobalLineOffset: Integer = 0;
  GlobalEmitWasmManifest: Boolean = False;
  GlobalFreestanding: Boolean = False;
  GlobalFreestandingExplicit: Boolean = False;
  GlobalOverflowChecksMode: Integer = 0;
  GlobalVerifyContracts: Boolean = False;
  GlobalVerifySolver: string = 'auto';
  GlobalVerifyEmitSMT: Boolean = False;
  GlobalVerifyTimeoutMs: Integer = 5000;
  GlobalVerifyJSON: Boolean = False;
  GlobalSanitizeMode: string = '';
  GlobalSanitizeNotePrinted: Boolean = False;
  GlobalDebugMode: Boolean = False;
  GlobalNoLineDirectives: Boolean = False;
  GlobalNoColor: Boolean = False;
  GlobalMaxErrors: Integer = 20;
  GlobalLastDiagnostics: TDiagnosticsBag = nil;
  GlobalLastSourceFile: string = '';
  GlobalLastSourceText: string = '';
  GlobalBuildCacheRoot: string = '';
  GlobalWorkspaceRoot: string = '';
  GlobalTestNoCache: Boolean = False;
  GlobalLastCompileWasCached: Boolean = False;
  GlobalCoverageMode: Boolean = False;
  GlobalCoverageLcovOut: string = '';
  GlobalCoverageJsonOut: string = '';

Function ShouldUseColor: Boolean;
Begin
  Result := (Not GlobalNoColor) And (GetEnvironmentVariable('NO_COLOR') = '');
End;

Procedure ResetLastDiagnostics(Const SrcFile, SrcText: String);
Begin
  If Assigned(GlobalLastDiagnostics) Then
    FreeAndNil(GlobalLastDiagnostics);
  GlobalLastDiagnostics := TDiagnosticsBag.Create(GlobalMaxErrors);
  GlobalLastSourceFile := SrcFile;
  GlobalLastSourceText := SrcText;
End;

Procedure ReportCLIException(E: Exception; Const FallbackFile: String; UseJSON: Boolean);
Var
  Bag: TDiagnosticsBag;
  OwnBag: Boolean;
  Diag: TDelSafeDiagnostic;
  SrcFile, SrcText, ErrCode: string;
Begin
  SrcFile := GlobalLastSourceFile;
  If SrcFile = '' Then SrcFile := FallbackFile;
  SrcText := GlobalLastSourceText;

  If (E Is EDelSafeDiagnosticBatch) And Assigned(GlobalLastDiagnostics) And GlobalLastDiagnostics.HasErrors Then
  Begin
    Bag := GlobalLastDiagnostics;
    OwnBag := False;
  End
  Else
  Begin
    Bag := TDiagnosticsBag.Create(1);
    OwnBag := True;
    If E Is EDelSafeBorrowError Then
      Diag := BuildEnrichedDiagnostic(EDelSafeBorrowError(E).Code, E.Message, SrcFile, SrcText,
        EDelSafeBorrowError(E).Line, EDelSafeBorrowError(E).Col,
        EDelSafeBorrowError(E).MovedLine, EDelSafeBorrowError(E).MovedCol)
    Else If E Is EDelSafeTypeError Then
      Diag := BuildEnrichedDiagnostic(EDelSafeTypeError(E).Code, E.Message, SrcFile, SrcText,
        EDelSafeTypeError(E).Line, EDelSafeTypeError(E).Col)
    Else If E Is EDelSafeParserError Then
      Diag := BuildEnrichedDiagnostic('E0001', E.Message, SrcFile, SrcText,
        EDelSafeParserError(E).Line, EDelSafeParserError(E).Col)
    Else If E Is EDelSafeLexerError Then
      Diag := BuildEnrichedDiagnostic('E0000', E.Message, SrcFile, SrcText,
        EDelSafeLexerError(E).Line, EDelSafeLexerError(E).Col)
    Else
    Begin
      ErrCode := 'E9999';
      If Pos('E0005', E.Message) > 0 Then ErrCode := 'E0005';
      Diag := BuildEnrichedDiagnostic(ErrCode, E.Message, SrcFile, SrcText, 1 + GlobalLineOffset, 1);
    End;
    Bag.Add(Diag);
  End;

  Try
    If UseJSON Then
      WriteLn(GenerateJSONDiagnosticsBag(Bag))
    Else
      Write(ErrOutput, RenderDiagnosticsBag(Bag, ShouldUseColor, SrcText));
  Finally
    If OwnBag Then
      Bag.Free;
  End;
End;

Function NormalizeSanitizeMode(Const RawMode: String): String;
Var
  M: string;
Begin
  M := LowerCase(Trim(RawMode));
  If (M = '') Or (M = 'none') Then Exit('');
  If (M = 'address') Or (M = 'asan') Then Exit('address');
  If (M = 'undefined') Or (M = 'ubsan') Then Exit('undefined');
  If (M = 'thread') Or (M = 'tsan') Then Exit('thread');
  If (M = 'all') Or (M = 'address,undefined') Or (M = 'undefined,address') Then Exit('all');
  raise Exception.CreateFmt('Invalid --sanitize mode "%s". Expected: address, undefined, thread, all, or none.', [RawMode]);
End;

Procedure InitGlobalPaths;
Begin
  If GlobalIncludePaths = nil Then GlobalIncludePaths := TStringList.Create;
  If GlobalPascalUnitPaths = nil Then GlobalPascalUnitPaths := TStringList.Create;
  If GlobalCSources = nil Then GlobalCSources := TStringList.Create;
  If GlobalLibDirs = nil Then GlobalLibDirs := TStringList.Create;
  If GlobalLibs = nil Then GlobalLibs := TStringList.Create;
  If GlobalSharedLibs = nil Then GlobalSharedLibs := TStringList.Create;
  If GlobalExtraCFlags = nil Then GlobalExtraCFlags := TStringList.Create;
  If GlobalSystemLibs = nil Then GlobalSystemLibs := TStringList.Create;
  If GlobalPascalPackages = nil Then GlobalPascalPackages := TStringList.Create;
End;

Procedure ResetGlobalPathsForProjectBuild;
Begin
  InitGlobalPaths;
  GlobalIncludePaths.Clear;
  GlobalPascalUnitPaths.Clear;
  GlobalCSources.Clear;
  GlobalLibDirs.Clear;
  GlobalLibs.Clear;
  GlobalSharedLibs.Clear;
  GlobalExtraCFlags.Clear;
  GlobalSystemLibs.Clear;
  GlobalPascalPackages.Clear;
  GlobalBundleDlls := True;
  GlobalOutBinDir := '';
  GlobalOutPascalSrcDir := '';
  GlobalOutPascalUnitDir := '';
  GlobalOutCSrcDir := '';
  GlobalAsUnit := False;
  GlobalCCompiler := 'gcc';
  GlobalTargetKind := 'pascal';
  GlobalTargetExplicit := False;
  GlobalBackendOverride := '';
  GlobalTargetOS := '';
  GlobalTargetArch := '';
  GlobalTargetTriple := '';
  GlobalTargetLibc := '';
  GlobalSysroot := '';
  GlobalCrossTool := '';
  GlobalDockerImage := '';
  GlobalVcpkgTriplet := '';
  GlobalStaticLink := False;
  GlobalStaticExplicit := False;
  GlobalEmitHtmlWrapper := False;
  GlobalOptionSharedLib := False;
  GlobalEmitHeader := False;
  GlobalFreestanding := False;
  GlobalFreestandingExplicit := False;
  GlobalOverflowChecksMode := 0;
  GlobalVerifyContracts := False;
  GlobalVerifySolver := 'auto';
  GlobalVerifyEmitSMT := False;
  GlobalVerifyTimeoutMs := 5000;
  GlobalVerifyJSON := False;
End;

Function EffectiveOverflowChecks(IsRelease, IsFreestanding: Boolean): Boolean;
Begin
  If GlobalOverflowChecksMode > 0 Then
    Exit(True);
  If GlobalOverflowChecksMode < 0 Then
    Exit(False);
  Result := (Not IsRelease) And (Not IsFreestanding);
End;

Procedure FreeGlobalPaths;
Begin
  FreeAndNil(GlobalIncludePaths);
  FreeAndNil(GlobalPascalUnitPaths);
  FreeAndNil(GlobalCSources);
  FreeAndNil(GlobalLibDirs);
  FreeAndNil(GlobalLibs);
  FreeAndNil(GlobalSharedLibs);
  FreeAndNil(GlobalExtraCFlags);
  FreeAndNil(GlobalSystemLibs);
  FreeAndNil(GlobalPascalPackages);
  FreeAndNil(GlobalLastDiagnostics);
End;

Function ParsePathFlag(Const Arg: String; Var I: Integer): Boolean;
Var
  Val: string;
Begin
  Result := True;
  InitGlobalPaths;
  If (Arg = '-I') Then
  Begin
    Inc(I);
    If I <= ParamCount Then GlobalIncludePaths.Add(ParamStr(I));
  End
  Else If (Copy(Arg, 1, 2) = '-I') And (Length(Arg) > 2) Then
  Begin
    Val := Copy(Arg, 3, Length(Arg));
    If (Length(Val) > 0) And (Val[1] = '=') Then Val := Copy(Val, 2, Length(Val));
    GlobalIncludePaths.Add(Val);
  End
  Else If (Arg = '-Fu') Then
  Begin
    Inc(I);
    If I <= ParamCount Then GlobalPascalUnitPaths.Add(ParamStr(I));
  End
  Else If (Copy(Arg, 1, 3) = '-Fu') And (Length(Arg) > 3) Then
  Begin
    Val := Copy(Arg, 4, Length(Arg));
    If (Length(Val) > 0) And (Val[1] = '=') Then Val := Copy(Val, 2, Length(Val));
    GlobalPascalUnitPaths.Add(Val);
  End
  Else If (Arg = '-FU') Then
  Begin
    Inc(I);
    If I <= ParamCount Then GlobalOutPascalUnitDir := ParamStr(I);
  End
  Else If (Copy(Arg, 1, 3) = '-FU') And (Length(Arg) > 3) Then
  Begin
    Val := Copy(Arg, 4, Length(Arg));
    If (Length(Val) > 0) And (Val[1] = '=') Then Val := Copy(Val, 2, Length(Val));
    GlobalOutPascalUnitDir := Val;
  End
  Else If (Arg = '-FE') Then
  Begin
    Inc(I);
    If I <= ParamCount Then GlobalOutBinDir := ParamStr(I);
  End
  Else If (Copy(Arg, 1, 3) = '-FE') And (Length(Arg) > 3) Then
  Begin
    Val := Copy(Arg, 4, Length(Arg));
    If (Length(Val) > 0) And (Val[1] = '=') Then Val := Copy(Val, 2, Length(Val));
    GlobalOutBinDir := Val;
  End
  Else If (Arg = '-L') Then
  Begin
    Inc(I);
    If I <= ParamCount Then GlobalLibDirs.Add(ParamStr(I));
  End
  Else If (Copy(Arg, 1, 2) = '-L') And (Length(Arg) > 2) Then
  Begin
    Val := Copy(Arg, 3, Length(Arg));
    If (Length(Val) > 0) And (Val[1] = '=') Then Val := Copy(Val, 2, Length(Val));
    GlobalLibDirs.Add(Val);
  End
  Else If (Arg = '-l') Then
  Begin
    Inc(I);
    If I <= ParamCount Then GlobalLibs.Add(ParamStr(I));
  End
  Else If (Copy(Arg, 1, 2) = '-l') And (Length(Arg) > 2) Then
  Begin
    Val := Copy(Arg, 3, Length(Arg));
    If (Length(Val) > 0) And (Val[1] = '=') Then Val := Copy(Val, 2, Length(Val));
    GlobalLibs.Add(Val);
  End
  Else If (Arg = '--c-source') Then
  Begin
    Inc(I);
    If I <= ParamCount Then GlobalCSources.Add(ParamStr(I));
  End
  Else If Pos('--c-source=', Arg) = 1 Then
  Begin
    GlobalCSources.Add(Copy(Arg, 12, Length(Arg)));
  End
  Else If (Arg = '--shared-lib') Then
  Begin
    Inc(I);
    If I <= ParamCount Then GlobalSharedLibs.Add(ParamStr(I));
  End
  Else If Pos('--shared-lib=', Arg) = 1 Then
  Begin
    GlobalSharedLibs.Add(Copy(Arg, 14, Length(Arg)));
  End
  Else If (Arg = '--out-pascal') Then
  Begin
    Inc(I);
    If I <= ParamCount Then GlobalOutPascalSrcDir := ParamStr(I);
  End
  Else If Pos('--out-pascal=', Arg) = 1 Then
  Begin
    GlobalOutPascalSrcDir := Copy(Arg, 14, Length(Arg));
  End
  Else If (Arg = '--out-c') Then
  Begin
    Inc(I);
    If I <= ParamCount Then GlobalOutCSrcDir := ParamStr(I);
  End
  Else If Pos('--out-c=', Arg) = 1 Then
  Begin
    GlobalOutCSrcDir := Copy(Arg, 9, Length(Arg));
  End
  Else If (Arg = '--unit') Then
  Begin
    GlobalAsUnit := True;
  End
  Else If (Arg = '--freestanding') Then
  Begin
    GlobalFreestanding := True;
    GlobalFreestandingExplicit := True;
  End
  Else If (Arg = '--hosted') Or (Arg = '--no-freestanding') Then
  Begin
    GlobalFreestanding := False;
    GlobalFreestandingExplicit := True;
  End
  Else If (Arg = '--overflow-checks') Or (Arg = '--overflow-checks=on') Then
  Begin
    GlobalOverflowChecksMode := 1;
  End
  Else If Arg = '--overflow-checks=off' Then
  Begin
    GlobalOverflowChecksMode := -1;
  End
  Else If Arg = '--verify' Then
  Begin
    GlobalVerifyContracts := True;
  End
  Else If Pos('--solver=', Arg) = 1 Then
  Begin
    GlobalVerifySolver := Copy(Arg, 10, Length(Arg));
  End
  Else If Arg = '--emit-smt' Then
  Begin
    GlobalVerifyEmitSMT := True;
  End
  Else If Pos('--timeout=', Arg) = 1 Then
  Begin
    GlobalVerifyTimeoutMs := StrToIntDef(Copy(Arg, 11, Length(Arg)), 5000);
  End
  Else If (Arg = '--html') Then
  Begin
    GlobalEmitHtmlWrapper := True;
  End
  Else If Pos('--cc=', Arg) = 1 Then
  Begin
    GlobalCCompiler := Copy(Arg, 6, Length(Arg));
  End
  Else If Pos('--c-compiler=', Arg) = 1 Then
  Begin
    GlobalCCompiler := Copy(Arg, 14, Length(Arg));
  End
  Else If Pos('--backend=', Arg) = 1 Then
  Begin
    Val := LowerCase(Copy(Arg, 11, Length(Arg)));
    If (Val = 'pascal') Or (Val = 'fpc') Then
    Begin
      GlobalTargetKind := 'pascal';
      GlobalTargetExplicit := True;
    End
    Else If (Val = 'c') Or (Val = 'c99') Then
    Begin
      GlobalTargetKind := 'c';
      GlobalTargetExplicit := True;
    End
    Else If Val = 'wasm' Then
    Begin
      GlobalTargetKind := 'wasm';
      GlobalTargetExplicit := True;
    End
    Else If Val = 'js' Then
    Begin
      GlobalTargetKind := 'js';
      GlobalTargetExplicit := True;
    End
    Else
      GlobalBackendOverride := Copy(Arg, 11, Length(Arg));
  End
  Else If Arg = '--target=wasm' Then
  Begin
    GlobalTargetKind := 'wasm';
    GlobalTargetExplicit := True;
  End
  Else If Arg = '--target=js' Then
  Begin
    GlobalTargetKind := 'js';
    GlobalTargetExplicit := True;
  End
  Else If Arg = '--target=c' Then
  Begin
    GlobalTargetKind := 'c';
    GlobalTargetExplicit := True;
  End
  Else If Arg = '--target=pascal' Then
  Begin
    GlobalTargetKind := 'pascal';
    GlobalTargetExplicit := True;
  End
  Else If (Arg = '--os') And (I + 1 <= ParamCount) Then
  Begin
    Inc(I);
    GlobalTargetOS := ParamStr(I);
  End
  Else If Pos('--os=', Arg) = 1 Then
    GlobalTargetOS := Copy(Arg, 6, Length(Arg))
  Else If (Arg = '--arch') And (I + 1 <= ParamCount) Then
  Begin
    Inc(I);
    GlobalTargetArch := ParamStr(I);
  End
  Else If Pos('--arch=', Arg) = 1 Then
    GlobalTargetArch := Copy(Arg, 8, Length(Arg))
  Else If (Arg = '--target-triple') And (I + 1 <= ParamCount) Then
  Begin
    Inc(I);
    GlobalTargetTriple := ParamStr(I);
  End
  Else If Pos('--target-triple=', Arg) = 1 Then
    GlobalTargetTriple := Copy(Arg, 17, Length(Arg))
  Else If (Arg = '--libc') And (I + 1 <= ParamCount) Then
  Begin
    Inc(I);
    GlobalTargetLibc := ParamStr(I);
  End
  Else If Pos('--libc=', Arg) = 1 Then
    GlobalTargetLibc := Copy(Arg, 8, Length(Arg))
  Else If (Arg = '--sysroot') And (I + 1 <= ParamCount) Then
  Begin
    Inc(I);
    GlobalSysroot := ParamStr(I);
  End
  Else If Pos('--sysroot=', Arg) = 1 Then
    GlobalSysroot := Copy(Arg, 11, Length(Arg))
  Else If (Arg = '--cross-tool') And (I + 1 <= ParamCount) Then
  Begin
    Inc(I);
    GlobalCrossTool := ParamStr(I);
  End
  Else If Pos('--cross-tool=', Arg) = 1 Then
    GlobalCrossTool := Copy(Arg, 14, Length(Arg))
  Else If (Arg = '--docker-image') And (I + 1 <= ParamCount) Then
  Begin
    Inc(I);
    GlobalDockerImage := ParamStr(I);
  End
  Else If Pos('--docker-image=', Arg) = 1 Then
    GlobalDockerImage := Copy(Arg, 16, Length(Arg))
  Else If Arg = '--static' Then
  Begin
    GlobalStaticLink := True;
    GlobalStaticExplicit := True;
  End
  Else If (Arg = '--sys-lib') Then
  Begin
    Inc(I);
    If I <= ParamCount Then GlobalSystemLibs.Add(ParamStr(I));
  End
  Else If Pos('--sys-lib=', Arg) = 1 Then
  Begin
    GlobalSystemLibs.Add(Copy(Arg, 11, Length(Arg)));
  End
  Else If (Arg = '--vcpkg-triplet') And (I + 1 <= ParamCount) Then
  Begin
    Inc(I);
    GlobalVcpkgTriplet := ParamStr(I);
  End
  Else If Pos('--vcpkg-triplet=', Arg) = 1 Then
  Begin
    GlobalVcpkgTriplet := Copy(Arg, 17, Length(Arg));
  End
  Else If (Arg = '--fpc-pkg') Then
  Begin
    Inc(I);
    If I <= ParamCount Then GlobalPascalPackages.Add(ParamStr(I));
  End
  Else If Pos('--fpc-pkg=', Arg) = 1 Then
  Begin
    GlobalPascalPackages.Add(Copy(Arg, 11, Length(Arg)));
  End
  Else If (Arg = '--bundle-dlls') Then
  Begin
    GlobalBundleDlls := True;
  End
  Else If (Arg = '--no-bundle-dlls') Then
  Begin
    GlobalBundleDlls := False;
  End
  Else If (Arg = '--shared-runtime') Then
  Begin
    GlobalSharedRuntime := True;
  End
  Else If (Arg = '--wasm-manifest') Or (Arg = '--manifest') Then
  Begin
    GlobalEmitWasmManifest := True;
  End
  Else If (Arg = '--source-file') And (I + 1 <= ParamCount) Then
  Begin
    Inc(I);
    GlobalSourceFileDisplay := ParamStr(I);
  End
  Else If Pos('--source-file=', Arg) = 1 Then
  Begin
    GlobalSourceFileDisplay := Copy(Arg, 15, Length(Arg));
  End
  Else If (Arg = '--line-offset') And (I + 1 <= ParamCount) Then
  Begin
    Inc(I);
    GlobalLineOffset := StrToIntDef(ParamStr(I), 0);
  End
  Else If Pos('--line-offset=', Arg) = 1 Then
  Begin
    GlobalLineOffset := StrToIntDef(Copy(Arg, 15, Length(Arg)), 0);
  End
  Else If (Arg = '--sanitize') Then
  Begin
    Inc(I);
    If I <= ParamCount Then GlobalSanitizeMode := NormalizeSanitizeMode(ParamStr(I));
  End
  Else If Pos('--sanitize=', Arg) = 1 Then
  Begin
    GlobalSanitizeMode := NormalizeSanitizeMode(Copy(Arg, 12, Length(Arg)));
  End
  Else If (Arg = '--debug') Or (Arg = '-g') Then
  Begin
    GlobalDebugMode := True;
  End
  Else If (Arg = '--no-line-directives') Then
  Begin
    GlobalNoLineDirectives := True;
  End
  Else If (Arg = '--no-color') Or (Arg = '--color=never') Then
  Begin
    GlobalNoColor := True;
  End
  Else If Pos('--max-errors=', Arg) = 1 Then
  Begin
    GlobalMaxErrors := StrToIntDef(Copy(Arg, 14, Length(Arg)), 20);
    If GlobalMaxErrors < 1 Then GlobalMaxErrors := 1;
  End
  Else If (Arg = '--max-errors') And (I + 1 <= ParamCount) Then
  Begin
    Inc(I);
    GlobalMaxErrors := StrToIntDef(ParamStr(I), 20);
    If GlobalMaxErrors < 1 Then GlobalMaxErrors := 1;
  End
  Else
    Result := False;
End;

Function FindModuleFile(Const ModName, BaseDir: String): string;

Var 
  Candidate: string;
  ExeDir, StdDir, CacheDir, DepDir: string;
  RelPath, RelPathLower, RelPathSnake: string;
  CleanRelPath, CleanRelPathLower, CleanRelPathSnake: string;
  ProjConfig: TDelSafeProjectConfig;
  I: Integer;
Begin
  Result := '';
  RelPath := StringReplace(ModName, '.', PathDelim, [rfReplaceAll]);
  RelPathLower := LowerCase(RelPath);
  RelPathSnake := StringReplace(CamelToSnake(ModName), '.', PathDelim, [
                  rfReplaceAll]);

  CleanRelPath := RelPath;
  CleanRelPathLower := RelPathLower;
  CleanRelPathSnake := RelPathSnake;
  if (Pos('std' + PathDelim, RelPathLower) = 1) then
  begin
    CleanRelPath := Copy(RelPath, 5, Length(RelPath) - 4);
    CleanRelPathLower := Copy(RelPathLower, 5, Length(RelPathLower) - 4);
    CleanRelPathSnake := Copy(RelPathSnake, 5, Length(RelPathSnake) - 4);
  end;

  // 1. Source file directory
  Candidate := BaseDir + RelPath + '.dels';
  If FileExists(Candidate) Then Exit(Candidate);
  Candidate := BaseDir + RelPathLower + '.dels';
  If FileExists(Candidate) Then Exit(Candidate);
  Candidate := BaseDir + RelPathSnake + '.dels';
  If FileExists(Candidate) Then Exit(Candidate);

  // 1b. Custom include directories (-I and paths.delsafe)
  If Assigned(GlobalIncludePaths) Then
  Begin
    For I := 0 To GlobalIncludePaths.Count - 1 Do
    Begin
      Candidate := IncludeTrailingPathDelimiter(GlobalIncludePaths[I]) + RelPath + '.dels';
      If FileExists(Candidate) Then Exit(Candidate);
      Candidate := IncludeTrailingPathDelimiter(GlobalIncludePaths[I]) + RelPathLower + '.dels';
      If FileExists(Candidate) Then Exit(Candidate);
      Candidate := IncludeTrailingPathDelimiter(GlobalIncludePaths[I]) + RelPathSnake + '.dels';
      If FileExists(Candidate) Then Exit(Candidate);
    End;
  End;

  // 2. std/ subfolder relative to source file directory
  Candidate := BaseDir + 'std' + PathDelim + CleanRelPath + '.dels';
  If FileExists(Candidate) Then Exit(Candidate);
  Candidate := BaseDir + 'std' + PathDelim + CleanRelPathLower + '.dels';
  If FileExists(Candidate) Then Exit(Candidate);
  Candidate := BaseDir + 'std' + PathDelim + CleanRelPathSnake + '.dels';
  If FileExists(Candidate) Then Exit(Candidate);

  // 3. std/ subfolder relative to compiler (bin/../std)
  StdDir := GetCompilerStdDir;
  Candidate := StdDir + PathDelim + CleanRelPath + '.dels';
  If FileExists(Candidate) Then Exit(Candidate);
  Candidate := StdDir + PathDelim + CleanRelPathLower + '.dels';
  If FileExists(Candidate) Then Exit(Candidate);
  Candidate := StdDir + PathDelim + CleanRelPathSnake + '.dels';
  If FileExists(Candidate) Then Exit(Candidate);

  // 4. Current working directory (cwd)
  Candidate := GetCurrentDir + PathDelim + RelPath + '.dels';
  If FileExists(Candidate) Then Exit(Candidate);
  Candidate := GetCurrentDir + PathDelim + RelPathLower + '.dels';
  If FileExists(Candidate) Then Exit(Candidate);
  Candidate := GetCurrentDir + PathDelim + RelPathSnake + '.dels';
  If FileExists(Candidate) Then Exit(Candidate);
  Candidate := GetCurrentDir + PathDelim + 'std' + PathDelim + CleanRelPath + '.dels';
  If FileExists(Candidate) Then Exit(Candidate);
  Candidate := GetCurrentDir + PathDelim + 'std' + PathDelim + CleanRelPathLower + '.dels';
  If FileExists(Candidate) Then Exit(Candidate);
  Candidate := GetCurrentDir + PathDelim + 'std' + PathDelim + CleanRelPathSnake + '.dels';
  If FileExists(Candidate) Then Exit(Candidate);



// 5. Current project dependencies (delsafe.json) and Global Cache (~/.delsafe/cache)
  If LoadProjectConfig(ProjConfig) Then
    Begin
      For I := 0 To High(ProjConfig.Dependencies) Do
        Begin
          If ProjConfig.Dependencies[I].Path <> '' Then
            DepDir := ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig
                      .Dependencies[I].Path)
          Else
            DepDir := GetEffectiveDepsDir(ProjConfig, ProjConfig.Dependencies[I].Name);

          Candidate := DepDir + PathDelim + RelPath + '.dels';
          If FileExists(Candidate) Then Exit(Candidate);
          Candidate := DepDir + PathDelim + 'src' + PathDelim + RelPath +
                       '.dels';
          If FileExists(Candidate) Then Exit(Candidate);
          Candidate := DepDir + PathDelim + RelPathLower + '.dels';
          If FileExists(Candidate) Then Exit(Candidate);
          Candidate := DepDir + PathDelim + 'src' + PathDelim + RelPathLower +
                       '.dels';
          If FileExists(Candidate) Then Exit(Candidate);
          Candidate := DepDir + PathDelim + RelPathSnake + '.dels';
          If FileExists(Candidate) Then Exit(Candidate);
          Candidate := DepDir + PathDelim + 'src' + PathDelim + RelPathSnake +
                       '.dels';
          If FileExists(Candidate) Then Exit(Candidate);

          // Global cache (~/.delsafe/cache/<pkg>)
          CacheDir := GetDelSafeCacheDir + PathDelim + ProjConfig.Dependencies[I]
                      .Name;
          Candidate := CacheDir + PathDelim + RelPath + '.dels';
          If FileExists(Candidate) Then Exit(Candidate);
          Candidate := CacheDir + PathDelim + 'src' + PathDelim + RelPath +
                       '.dels';
          If FileExists(Candidate) Then Exit(Candidate);
          Candidate := CacheDir + PathDelim + RelPathLower + '.dels';
          If FileExists(Candidate) Then Exit(Candidate);
          Candidate := CacheDir + PathDelim + 'src' + PathDelim + RelPathLower +
                       '.dels';
          If FileExists(Candidate) Then Exit(Candidate);
          Candidate := CacheDir + PathDelim + RelPathSnake + '.dels';
          If FileExists(Candidate) Then Exit(Candidate);
          Candidate := CacheDir + PathDelim + 'src' + PathDelim + RelPathSnake +
                       '.dels';
          If FileExists(Candidate) Then Exit(Candidate);
        End;
    End;
End;

Type
  TModImportInfo = Class
  Public
    ModName: String;
    DirectUnaliased: TStringList;
    DirectAliases: TStringList;
    Constructor Create(Const AModName: String);
    Destructor Destroy; Override;
  End;

Constructor TModImportInfo.Create(Const AModName: String);
Begin
  Inherited Create;
  ModName := AModName;
  DirectUnaliased := TStringList.Create;
  DirectAliases := TStringList.Create;
End;

Destructor TModImportInfo.Destroy;
Begin
  DirectAliases.Free;
  DirectUnaliased.Free;
  Inherited Destroy;
End;

Procedure RecordModImportInfo(ModInfos: TFPList; AMod: TASTModule; Const AModName: String);
Var
  I, J: Integer;
  Info: TModImportInfo;
  Imp, AlNm, AlVal: String;
  IsAliasedImp: Boolean;
Begin
  If (Not Assigned(ModInfos)) Or (Not Assigned(AMod)) Then Exit;
  For I := 0 To ModInfos.Count - 1 Do
    If SameText(TModImportInfo(ModInfos[I]).ModName, AModName) Then Exit;
  Info := TModImportInfo.Create(AModName);
  For I := 0 To AMod.ImportAliases.Count - 1 Do
  Begin
    AlNm := AMod.ImportAliases.Names[I];
    AlVal := AMod.ImportAliases.ValueFromIndex[I];
    If (AlNm <> '') And (AlVal <> '') Then
      Info.DirectAliases.Values[AlNm] := AlVal;
  End;
  For I := 0 To AMod.Imports.Count - 1 Do
  Begin
    Imp := AMod.Imports[I];
    IsAliasedImp := False;
    For J := 0 To AMod.ImportAliases.Count - 1 Do
      If SameText(AMod.ImportAliases.ValueFromIndex[J], Imp) Then
      Begin
        IsAliasedImp := True;
        Break;
      End;
    If Not IsAliasedImp Then
      Info.DirectUnaliased.Add(Imp);
  End;
  ModInfos.Add(Info);
End;

Procedure CollectModuleImports(TargetMod: TASTModule; Const BaseDir: String;
                               Visited: TStringList; AllTypes, AllTraits,
                               AllImpls, AllFuncs: TFPList; PascalImports:
                               TStringList; DependencyFiles: TStrings = nil;
                               AllConsts: TFPList = nil;
                               AllModVars: TFPList = nil;
                               InitProcs: TStringList = nil;
                               FiniProcs: TStringList = nil;
                               InterfaceOnly: Boolean = False;
                               ModuleFiles: TStringList = nil;
                               Const TargetOS: String = '';
                               Const TargetBackend: String = 'pascal';
                               Const TargetArch: String = '';
                               ModInfos: TFPList = nil);

Var 
  I, J, K: Integer;
  ModName, ModPath, ModSource: string;
  SubLexer: TDelSafeLexer;
  SubParser: TDelSafeParser;
  SubMod: TASTModule;
  RecDecl: TASTRecordDecl;
  ImplDecl: TASTImplDecl;
  SynProc: TASTFunction;
  ExpectedName, LastSegment: string;
Begin
  For I := 0 To TargetMod.Imports.Count - 1 Do
    Begin
      ModName := TargetMod.Imports[I];
      If Visited.IndexOf(LowerCase(ModName)) >= 0 Then Continue;

      ModPath := FindModuleFile(ModName, BaseDir);
      If ModPath = '' Then
        raise Exception.CreateFmt(

'DelSafe module "%s" not found. Check if the file exists or is located in "std/".'
                                  , [ModName]);

      If Assigned(DependencyFiles) And (DependencyFiles.IndexOf(ExpandFileName(ModPath)) < 0) Then
        DependencyFiles.Add(ExpandFileName(ModPath));

      If Visited.IndexOf(LowerCase(ModPath)) >= 0 Then Continue;
      Visited.Add(LowerCase(ModName));
      Visited.Add(LowerCase(ModPath));
      Visited.Add(LowerCase(ExtractLastSegment(ModName)));

      ModSource := LoadFileContent(ModPath);
      SubLexer := TDelSafeLexer.Create(ModSource);
      SubParser := TDelSafeParser.Create(SubLexer);
      Try
        SubMod := SubParser.ParseModule;
        If Assigned(ModuleFiles) And (SubMod.Name <> '') Then
          ModuleFiles.Values[SubMod.Name] := ExpandFileName(ModPath);
        ApplyCfgToModule(SubMod, TargetOS, TargetBackend, False, GlobalFreestanding, TargetArch);
        Try
          // Strict 1:1 Validation of Imported Modules (Phase 13)
          ExpectedName := ModName;
          LastSegment := ExtractLastSegment(ExpectedName);
          If Not SameText(SubMod.Name, ExpectedName) And Not SameText(SubMod.
             Name, LastSegment) Then
            raise Exception.CreateFmt(

'[Module Error E0005 at %s]: Declared module name "%s" differs from expected "%s". In DelSafe, the module name must match the file name.'
                                      , [ExtractFileName(ModPath), SubMod.Name,
            ExpectedName]);

          RecordModImportInfo(ModInfos, SubMod, SubMod.Name);

          CollectModuleImports(SubMod, ExtractFilePath(ModPath), Visited,
          AllTypes, AllTraits, AllImpls, AllFuncs, PascalImports, DependencyFiles,
          AllConsts, AllModVars, InitProcs, FiniProcs, InterfaceOnly, ModuleFiles,
          TargetOS, TargetBackend, TargetArch, ModInfos);

          For J := 0 To SubMod.PascalImports.Count - 1 Do
          Begin
            If PascalImports.IndexOf(SubMod.PascalImports[J]) < 0 Then
            Begin
              PascalImports.Add(SubMod.PascalImports[J]);
              If J < SubMod.PascalImportCfgs.Count Then
                TargetMod.PascalImportCfgs.Add(SubMod.PascalImportCfgs[J])
              Else
                TargetMod.PascalImportCfgs.Add('');
              If J < SubMod.PascalImportLines.Count Then
                TargetMod.PascalImportLines.Add(SubMod.PascalImportLines[J])
              Else
                TargetMod.PascalImportLines.Add('');
            End;
          End;
          For J := 0 To SubMod.PascalImportAliases.Count - 1 Do
            If TargetMod.PascalImportAliases.IndexOf(SubMod.PascalImportAliases[J]) < 0 Then
              TargetMod.PascalImportAliases.Add(SubMod.PascalImportAliases[J]);
          For J := 0 To SubMod.CImports.Count - 1 Do
            If TargetMod.CImports.IndexOf(SubMod.CImports[J]) < 0 Then
              TargetMod.CImports.Add(SubMod.CImports[J]);
          For J := 0 To SubMod.LinkDirectives.Count - 1 Do
            If TargetMod.LinkDirectives.IndexOf(SubMod.LinkDirectives[J]) < 0 Then
              TargetMod.LinkDirectives.Add(SubMod.LinkDirectives[J]);
          If Not InterfaceOnly Then
          Begin
            For J := 0 To SubMod.Imports.Count - 1 Do
              If (TargetMod.Imports.IndexOf(SubMod.Imports[J]) < 0) And
                 (TargetMod.TransitiveImports.IndexOf(SubMod.Imports[J]) < 0) Then
                TargetMod.TransitiveImports.Add(SubMod.Imports[J]);
            For J := 0 To SubMod.TransitiveImports.Count - 1 Do
              If (TargetMod.Imports.IndexOf(SubMod.TransitiveImports[J]) < 0) And
                 (TargetMod.TransitiveImports.IndexOf(SubMod.TransitiveImports[J]) < 0) Then
                TargetMod.TransitiveImports.Add(SubMod.TransitiveImports[J]);
            For J := 0 To SubMod.ImportAliases.Count - 1 Do
            Begin
              ExpectedName := SubMod.ImportAliases.Names[J];
              If (ExpectedName <> '') And (TargetMod.ImportAliases.Values[ExpectedName] = '') Then
                TargetMod.ImportAliases.Values[ExpectedName] := SubMod.ImportAliases.ValueFromIndex[J];
            End;
          End;
          For J := 0 To SubMod.ExternClasses.Count - 1 Do
            If SubMod.ExternClasses[J].SourceModule = '' Then
              SubMod.ExternClasses[J].SourceModule := SubMod.Name;
          While SubMod.ExternClasses.Count > 0 Do
          Begin
            If (Not InterfaceOnly) Or SubMod.ExternClasses[0].IsPublic Then
              TargetMod.ExternClasses.Add(SubMod.ExternClasses.Extract(SubMod.ExternClasses[0]))
            Else
              SubMod.ExternClasses.Delete(0);
          End;

          // Visibility (Phase 54.1 / 57.2): if the module uses pub/priv explicitly (or is a Unit),
          // declarations without a modifier are private to the module.
          If SubMod.HasExplicitPub Then
          Begin
            For J := 0 To SubMod.Constants.Count - 1 Do
              If Not SubMod.Constants[J].HasExplicitVis Then SubMod.Constants[J].IsPublic := False;
            For J := 0 To SubMod.ModuleVars.Count - 1 Do
              If Not SubMod.ModuleVars[J].HasExplicitVis Then SubMod.ModuleVars[J].IsPublic := False;
            For J := 0 To SubMod.Types.Count - 1 Do
              If Not SubMod.Types[J].HasExplicitVis Then SubMod.Types[J].IsPublic := False;
            For J := 0 To SubMod.Traits.Count - 1 Do
              If Not SubMod.Traits[J].HasExplicitVis Then SubMod.Traits[J].IsPublic := False;
            For J := 0 To SubMod.Functions.Count - 1 Do
              If Not SubMod.Functions[J].HasExplicitVis Then SubMod.Functions[J].IsPublic := False;
          End;

          For J := 0 To SubMod.Constants.Count - 1 Do
            If SubMod.Constants[J].SourceModule = '' Then
              SubMod.Constants[J].SourceModule := SubMod.Name;
          For J := 0 To SubMod.ModuleVars.Count - 1 Do
            If SubMod.ModuleVars[J].SourceModule = '' Then
              SubMod.ModuleVars[J].SourceModule := SubMod.Name;
          For J := 0 To SubMod.Types.Count - 1 Do
          Begin
            If SubMod.Types[J].SourceModule = '' Then
              SubMod.Types[J].SourceModule := SubMod.Name;
            If SubMod.Types[J] is TASTRecordDecl Then
            Begin
              RecDecl := TASTRecordDecl(SubMod.Types[J]);
              For K := 0 To RecDecl.Fields.Count - 1 Do
                If RecDecl.Fields[K].SourceModule = '' Then
                  RecDecl.Fields[K].SourceModule := SubMod.Name;
            End;
          End;
          For J := 0 To SubMod.Traits.Count - 1 Do
            If SubMod.Traits[J].SourceModule = '' Then
              SubMod.Traits[J].SourceModule := SubMod.Name;
          For J := 0 To SubMod.Impls.Count - 1 Do
          Begin
            ImplDecl := TASTImplDecl(SubMod.Impls[J]);
            If ImplDecl.SourceModule = '' Then
              ImplDecl.SourceModule := SubMod.Name;
            For K := 0 To ImplDecl.Methods.Count - 1 Do
              If ImplDecl.Methods[K].SourceModule = '' Then
                ImplDecl.Methods[K].SourceModule := SubMod.Name;
          End;
          For J := 0 To SubMod.Functions.Count - 1 Do
            If SubMod.Functions[J].SourceModule = '' Then
              SubMod.Functions[J].SourceModule := SubMod.Name;

          If Assigned(AllConsts) Then
            While SubMod.Constants.Count > 0 Do
            Begin
              If (Not InterfaceOnly) Or SubMod.Constants[0].IsPublic Then
                AllConsts.Add(SubMod.Constants.Extract(SubMod.Constants[0]))
              Else
                SubMod.Constants.Delete(0);
            End;

          If Assigned(AllModVars) Then
            While SubMod.ModuleVars.Count > 0 Do
            Begin
              If (Not InterfaceOnly) Or SubMod.ModuleVars[0].IsPublic Then
                AllModVars.Add(SubMod.ModuleVars.Extract(SubMod.ModuleVars[0]))
              Else
                SubMod.ModuleVars.Delete(0);
            End;

          While SubMod.Types.Count > 0 Do
          Begin
            If (Not InterfaceOnly) Or SubMod.Types[0].IsPublic Then
              AllTypes.Add(SubMod.Types.Extract(SubMod.Types[0]))
            Else
              SubMod.Types.Delete(0);
          End;

          While SubMod.Traits.Count > 0 Do
          Begin
            If (Not InterfaceOnly) Or SubMod.Traits[0].IsPublic Then
              AllTraits.Add(SubMod.Traits.Extract(SubMod.Traits[0]))
            Else
              SubMod.Traits.Delete(0);
          End;

          While SubMod.Impls.Count > 0 Do
          Begin
            If Not InterfaceOnly Then
              AllImpls.Add(SubMod.Impls.Extract(SubMod.Impls[0]))
            Else
              SubMod.Impls.Delete(0);
          End;

          While SubMod.Functions.Count > 0 Do
          Begin
            If (Not InterfaceOnly) Or SubMod.Functions[0].IsPublic Then
            Begin
              If InterfaceOnly And (TASTFunction(SubMod.Functions[0]).GenericParams.Count = 0) And
                 (TASTFunction(SubMod.Functions[0]).GenericParam = '') Then
                TASTFunction(SubMod.Functions[0]).IsInterfaceDecl := True;
              AllFuncs.Add(SubMod.Functions.Extract(SubMod.Functions[0]));
            End
            Else
              SubMod.Functions.Delete(0);
          End;

          If SubMod.InitBody.Count > 0 Then
          Begin
            SynProc := TASTFunction.Create(SubMod.Line, SubMod.Col, '_delsafe_init_' + SubMod.Name, 'Void');
            SynProc.IsProcedure := True;
            SynProc.IsPublic := True;
            SynProc.HasExplicitVis := True;
            SynProc.SourceModule := SubMod.Name;
            While SubMod.InitBody.Count > 0 Do
              SynProc.Body.Add(SubMod.InitBody.Extract(SubMod.InitBody[0]));
            AllFuncs.Add(SynProc);
            If Assigned(InitProcs) Then
              InitProcs.Add(SynProc.Name);
          End;

          If SubMod.FiniBody.Count > 0 Then
          Begin
            SynProc := TASTFunction.Create(SubMod.Line, SubMod.Col, '_delsafe_fini_' + SubMod.Name, 'Void');
            SynProc.IsProcedure := True;
            SynProc.IsPublic := True;
            SynProc.HasExplicitVis := True;
            SynProc.SourceModule := SubMod.Name;
            While SubMod.FiniBody.Count > 0 Do
              SynProc.Body.Add(SubMod.FiniBody.Extract(SubMod.FiniBody[0]));
            AllFuncs.Add(SynProc);
            If Assigned(FiniProcs) Then
              FiniProcs.Add(SynProc.Name);
          End;
        Finally
          SubMod.Free;
    End;
Finally
  SubParser.Free;
  SubLexer.Free;
End;
End;
End;

Procedure DisambiguatePrivateImportedFunctions(TargetMod: TASTModule);
Type
  TPrivRenameEntry = Record
    SrcMod: string;
    OldName: string;
    NewName: string;
  End;
Var
  Entries: array of TPrivRenameEntry;
  I, J, K, DIdx: Integer;
  Func, OtherFunc: TASTFunction;
  ImplD: TASTImplDecl;
  HasCollision: Boolean;
  SafeMod, CandName: string;
  Shadowed: TStringList;

  Function IsShadowedName(SList: TStrings; Const AName: String): Boolean;
  Var
    Idx: Integer;
  Begin
    Result := False;
    If Not Assigned(SList) Then Exit;
    For Idx := 0 To SList.Count - 1 Do
      If SameText(SList[Idx], AName) Then Exit(True);
  End;

  Function SanitizeModIdent(Const M: String): string;
  Var
    P: Integer;
  Begin
    If Trim(M) = '' Then Exit('__root');
    Result := '';
    For P := 1 To Length(M) Do
      If M[P] in ['a'..'z', 'A'..'Z', '0'..'9', '_'] Then
        Result := Result + M[P]
      Else
        Result := Result + '_';
  End;

  Procedure RenameInStmts(Stmts: TASTNodeList; Const TargetModName, OldNm, NewNm: String; BaseShadow: TStringList); Forward;

  Procedure RenameInExpr(Expr: TASTExpr; Const TargetModName, OldNm, NewNm: String; Shadow: TStringList);
  Var
    Idx, CIdx: Integer;
    CE: TASTCallExpr;
    ME: TASTMatchExpr;
    MC: TASTMatchCase;
    LE: TASTLambdaExpr;
    CaseShadow: TStringList;
    BName: string;
  Begin
    If Not Assigned(Expr) Then Exit;
    If Expr is TASTIdentifierExpr Then
    Begin
      If (Not IsShadowedName(Shadow, TASTIdentifierExpr(Expr).Name)) And
         SameText(TASTIdentifierExpr(Expr).Name, OldNm) Then
        TASTIdentifierExpr(Expr).Name := NewNm;
    End
    Else If Expr is TASTMemberAccessExpr Then
      RenameInExpr(TASTMemberAccessExpr(Expr).Target, TargetModName, OldNm, NewNm, Shadow)
    Else If Expr is TASTBinaryExpr Then
    Begin
      RenameInExpr(TASTBinaryExpr(Expr).Left, TargetModName, OldNm, NewNm, Shadow);
      RenameInExpr(TASTBinaryExpr(Expr).Right, TargetModName, OldNm, NewNm, Shadow);
    End
    Else If Expr is TASTUnaryExpr Then
      RenameInExpr(TASTUnaryExpr(Expr).Expr, TargetModName, OldNm, NewNm, Shadow)
    Else If Expr is TASTCastExpr Then
      RenameInExpr(TASTCastExpr(Expr).Expr, TargetModName, OldNm, NewNm, Shadow)
    Else If Expr is TASTAwaitExpr Then
      RenameInExpr(TASTAwaitExpr(Expr).Expr, TargetModName, OldNm, NewNm, Shadow)
    Else If Expr is TASTSpawnExpr Then
      RenameInExpr(TASTSpawnExpr(Expr).CallExpr, TargetModName, OldNm, NewNm, Shadow)
    Else If Expr is TASTCallExpr Then
    Begin
      CE := TASTCallExpr(Expr);
      If (Not CE.IsQualified) And (Pos('.', CE.Callee) = 0) And
         (Not IsShadowedName(Shadow, CE.Callee)) And SameText(CE.Callee, OldNm) Then
        CE.Callee := NewNm;
      RenameInExpr(CE.CalleeExpr, TargetModName, OldNm, NewNm, Shadow);
      For Idx := 0 To CE.Args.Count - 1 Do
        RenameInExpr(TASTCallArg(CE.Args[Idx]).Expr, TargetModName, OldNm, NewNm, Shadow);
    End
    Else If Expr is TASTIndexExpr Then
    Begin
      RenameInExpr(TASTIndexExpr(Expr).Target, TargetModName, OldNm, NewNm, Shadow);
      For Idx := 0 To TASTIndexExpr(Expr).Indices.Count - 1 Do
        RenameInExpr(TASTExpr(TASTIndexExpr(Expr).Indices[Idx]), TargetModName, OldNm, NewNm, Shadow);
    End
    Else If Expr is TASTSetLiteralExpr Then
      For Idx := 0 To TASTSetLiteralExpr(Expr).Elements.Count - 1 Do
        RenameInExpr(TASTExpr(TASTSetLiteralExpr(Expr).Elements[Idx]), TargetModName, OldNm, NewNm, Shadow)
    Else If Expr is TASTMapLiteralExpr Then
      For Idx := 0 To TASTMapLiteralExpr(Expr).Keys.Count - 1 Do
      Begin
        RenameInExpr(TASTExpr(TASTMapLiteralExpr(Expr).Keys[Idx]), TargetModName, OldNm, NewNm, Shadow);
        If Idx < TASTMapLiteralExpr(Expr).Values.Count Then
          RenameInExpr(TASTExpr(TASTMapLiteralExpr(Expr).Values[Idx]), TargetModName, OldNm, NewNm, Shadow);
      End
    Else If Expr is TASTIfExpr Then
    Begin
      RenameInExpr(TASTIfExpr(Expr).Condition, TargetModName, OldNm, NewNm, Shadow);
      RenameInExpr(TASTIfExpr(Expr).ThenExpr, TargetModName, OldNm, NewNm, Shadow);
      RenameInExpr(TASTIfExpr(Expr).ElseExpr, TargetModName, OldNm, NewNm, Shadow);
    End
    Else If Expr is TASTMatchExpr Then
    Begin
      ME := TASTMatchExpr(Expr);
      RenameInExpr(ME.Expr, TargetModName, OldNm, NewNm, Shadow);
      For Idx := 0 To ME.Cases.Count - 1 Do
      Begin
        MC := TASTMatchCase(ME.Cases[Idx]);
        CaseShadow := TStringList.Create;
        Try
          If Assigned(Shadow) Then CaseShadow.AddStrings(Shadow);
          If Assigned(MC.Pattern) Then
          Begin
            If Assigned(MC.Pattern.Bindings) Then
              For CIdx := 0 To MC.Pattern.Bindings.Count - 1 Do
                CaseShadow.Add(MC.Pattern.Bindings[CIdx]);
            If (MC.Pattern.SubPattern <> '') And (MC.Pattern.SubPattern <> '_') Then
              CaseShadow.Add(MC.Pattern.SubPattern);
          End;
          RenameInExpr(MC.Guard, TargetModName, OldNm, NewNm, CaseShadow);
          RenameInExpr(MC.ValueExpr, TargetModName, OldNm, NewNm, CaseShadow);
        Finally
          CaseShadow.Free;
        End;
      End;
    End
    Else If Expr is TASTTupleLiteralExpr Then
      For Idx := 0 To TASTTupleLiteralExpr(Expr).Elements.Count - 1 Do
        RenameInExpr(TASTExpr(TASTTupleLiteralExpr(Expr).Elements[Idx]), TargetModName, OldNm, NewNm, Shadow)
    Else If Expr is TASTRecordWithExpr Then
    Begin
      RenameInExpr(TASTRecordWithExpr(Expr).BaseExpr, TargetModName, OldNm, NewNm, Shadow);
      For Idx := 0 To TASTRecordWithExpr(Expr).FieldExprs.Count - 1 Do
        RenameInExpr(TASTExpr(TASTRecordWithExpr(Expr).FieldExprs[Idx]), TargetModName, OldNm, NewNm, Shadow);
    End
    Else If Expr is TASTLambdaExpr Then
    Begin
      LE := TASTLambdaExpr(Expr);
      CaseShadow := TStringList.Create;
      Try
        If Assigned(Shadow) Then CaseShadow.AddStrings(Shadow);
        For Idx := 0 To LE.Params.Count - 1 Do
        Begin
          BName := TASTParam(LE.Params[Idx]).Name;
          CaseShadow.Add(BName);
        End;
        RenameInExpr(LE.BodyExpr, TargetModName, OldNm, NewNm, CaseShadow);
        RenameInStmts(LE.BodyStmts, TargetModName, OldNm, NewNm, CaseShadow);
      Finally
        CaseShadow.Free;
      End;
    End;
  End;

  Procedure RenameInStmts(Stmts: TASTNodeList; Const TargetModName, OldNm, NewNm: String; BaseShadow: TStringList);
  Var
    Idx, DIdx, CIdx: Integer;
    S: TASTStmt;
    VD: TASTVarDecl;
    FS: TASTForStmt;
    MS: TASTMatchStmt;
    MC: TASTMatchCase;
    ScopeShadow, InnerShadow: TStringList;
  Begin
    If Not Assigned(Stmts) Then Exit;
    ScopeShadow := TStringList.Create;
    Try
      If Assigned(BaseShadow) Then ScopeShadow.AddStrings(BaseShadow);
      For Idx := 0 To Stmts.Count - 1 Do
      Begin
        S := TASTStmt(Stmts[Idx]);
        If S is TASTVarDeclStmt Then
        Begin
          For DIdx := 0 To TASTVarDeclStmt(S).Decls.Count - 1 Do
          Begin
            VD := TASTVarDecl(TASTVarDeclStmt(S).Decls[DIdx]);
            RenameInExpr(VD.InitialExpr, TargetModName, OldNm, NewNm, ScopeShadow);
            ScopeShadow.Add(VD.Name);
          End;
        End
        Else If S is TASTAssignStmt Then
        Begin
          RenameInExpr(TASTAssignStmt(S).Target, TargetModName, OldNm, NewNm, ScopeShadow);
          RenameInExpr(TASTAssignStmt(S).Expr, TargetModName, OldNm, NewNm, ScopeShadow);
        End
        Else If S is TASTCallStmt Then
          RenameInExpr(TASTCallStmt(S).CallExpr, TargetModName, OldNm, NewNm, ScopeShadow)
        Else If S is TASTReturnStmt Then
          RenameInExpr(TASTReturnStmt(S).Expr, TargetModName, OldNm, NewNm, ScopeShadow)
        Else If S is TASTExprStmt Then
          RenameInExpr(TASTExprStmt(S).Expr, TargetModName, OldNm, NewNm, ScopeShadow)
        Else If S is TASTRaiseStmt Then
          RenameInExpr(TASTRaiseStmt(S).Expr, TargetModName, OldNm, NewNm, ScopeShadow)
        Else If S is TASTIfStmt Then
        Begin
          RenameInExpr(TASTIfStmt(S).Condition, TargetModName, OldNm, NewNm, ScopeShadow);
          RenameInStmts(TASTIfStmt(S).ThenBranch, TargetModName, OldNm, NewNm, ScopeShadow);
          RenameInStmts(TASTIfStmt(S).ElseBranch, TargetModName, OldNm, NewNm, ScopeShadow);
        End
        Else If S is TASTWhileStmt Then
        Begin
          RenameInExpr(TASTWhileStmt(S).Condition, TargetModName, OldNm, NewNm, ScopeShadow);
          RenameInStmts(TASTWhileStmt(S).Body, TargetModName, OldNm, NewNm, ScopeShadow);
        End
        Else If S is TASTRepeatStmt Then
        Begin
          RenameInStmts(TASTRepeatStmt(S).Body, TargetModName, OldNm, NewNm, ScopeShadow);
          RenameInExpr(TASTRepeatStmt(S).Condition, TargetModName, OldNm, NewNm, ScopeShadow);
        End
        Else If S is TASTForStmt Then
        Begin
          FS := TASTForStmt(S);
          RenameInExpr(FS.StartExpr, TargetModName, OldNm, NewNm, ScopeShadow);
          RenameInExpr(FS.EndExpr, TargetModName, OldNm, NewNm, ScopeShadow);
          RenameInExpr(FS.CollectionExpr, TargetModName, OldNm, NewNm, ScopeShadow);
          InnerShadow := TStringList.Create;
          Try
            InnerShadow.AddStrings(ScopeShadow);
            If FS.VarName <> '' Then InnerShadow.Add(FS.VarName);
            If FS.ValVarName <> '' Then InnerShadow.Add(FS.ValVarName);
            RenameInStmts(FS.Body, TargetModName, OldNm, NewNm, InnerShadow);
          Finally
            InnerShadow.Free;
          End;
        End
        Else If S is TASTMatchStmt Then
        Begin
          MS := TASTMatchStmt(S);
          RenameInExpr(MS.Expr, TargetModName, OldNm, NewNm, ScopeShadow);
          For DIdx := 0 To MS.Cases.Count - 1 Do
          Begin
            MC := TASTMatchCase(MS.Cases[DIdx]);
            InnerShadow := TStringList.Create;
            Try
              InnerShadow.AddStrings(ScopeShadow);
              If Assigned(MC.Pattern) Then
              Begin
                If Assigned(MC.Pattern.Bindings) Then
                  For CIdx := 0 To MC.Pattern.Bindings.Count - 1 Do
                    InnerShadow.Add(MC.Pattern.Bindings[CIdx]);
                If (MC.Pattern.SubPattern <> '') And (MC.Pattern.SubPattern <> '_') Then
                  InnerShadow.Add(MC.Pattern.SubPattern);
              End;
              RenameInExpr(MC.Guard, TargetModName, OldNm, NewNm, InnerShadow);
              RenameInExpr(MC.ValueExpr, TargetModName, OldNm, NewNm, InnerShadow);
              RenameInStmts(MC.Body, TargetModName, OldNm, NewNm, InnerShadow);
            Finally
              InnerShadow.Free;
            End;
          End;
        End
        Else If S is TASTUnsafeStmt Then
          RenameInStmts(TASTUnsafeStmt(S).Body, TargetModName, OldNm, NewNm, ScopeShadow)
        Else If S is TASTTryStmt Then
        Begin
          RenameInStmts(TASTTryStmt(S).TryBody, TargetModName, OldNm, NewNm, ScopeShadow);
          RenameInStmts(TASTTryStmt(S).ExceptBody, TargetModName, OldNm, NewNm, ScopeShadow);
        End
        Else If S is TASTDeferStmt Then
        Begin
          If Assigned(TASTDeferStmt(S).Stmt) Then
          Begin
            If TASTDeferStmt(S).Stmt is TASTCallStmt Then
              RenameInExpr(TASTCallStmt(TASTDeferStmt(S).Stmt).CallExpr, TargetModName, OldNm, NewNm, ScopeShadow)
            Else If TASTDeferStmt(S).Stmt is TASTExprStmt Then
              RenameInExpr(TASTExprStmt(TASTDeferStmt(S).Stmt).Expr, TargetModName, OldNm, NewNm, ScopeShadow);
          End;
        End;
      End;
    Finally
      ScopeShadow.Free;
    End;
  End;

Begin
  SetLength(Entries, 0);
  For I := 0 To TargetMod.Functions.Count - 1 Do
  Begin
    Func := TASTFunction(TargetMod.Functions[I]);
    If Func.IsPublic Or Func.IsExtern Or Func.IsExport Or Func.IsInterfaceDecl Or
       (Func.GenericParams.Count > 0) Or (Func.GenericParam <> '') Then
      Continue;
    HasCollision := False;
    For J := 0 To TargetMod.Functions.Count - 1 Do
    Begin
      If I = J Then Continue;
      OtherFunc := TASTFunction(TargetMod.Functions[J]);
      If SameText(Func.Name, OtherFunc.Name) And (Not SameText(Func.SourceModule, OtherFunc.SourceModule)) Then
      Begin
        HasCollision := True;
        Break;
      End;
    End;
    If HasCollision Then
    Begin
      SafeMod := SanitizeModIdent(Func.SourceModule);
      CandName := '__delsafe_priv_' + SafeMod + '__' + Func.Name;
      K := Length(Entries);
      SetLength(Entries, K + 1);
      Entries[K].SrcMod := Func.SourceModule;
      Entries[K].OldName := Func.Name;
      Entries[K].NewName := CandName;
    End;
  End;

  If Length(Entries) = 0 Then Exit;

  For I := 0 To TargetMod.Functions.Count - 1 Do
  Begin
    Func := TASTFunction(TargetMod.Functions[I]);
    For K := 0 To High(Entries) Do
      If SameText(Func.SourceModule, Entries[K].SrcMod) And
         (Not Func.IsPublic) And (Not Func.IsExtern) And (Not Func.IsExport) And
         (Not Func.IsInterfaceDecl) And (Func.GenericParams.Count = 0) And
         (Func.GenericParam = '') And SameText(Func.Name, Entries[K].OldName) Then
      Begin
        Func.Name := Entries[K].NewName;
        Break;
      End;
  End;

  Shadowed := TStringList.Create;
  Try
    For K := 0 To High(Entries) Do
    Begin
      For I := 0 To TargetMod.Constants.Count - 1 Do
        If SameText(TASTConstDecl(TargetMod.Constants[I]).SourceModule, Entries[K].SrcMod) Then
          RenameInExpr(TASTConstDecl(TargetMod.Constants[I]).ValueExpr, Entries[K].SrcMod, Entries[K].OldName, Entries[K].NewName, nil);

      For I := 0 To TargetMod.ModuleVars.Count - 1 Do
        If SameText(TASTVarDecl(TargetMod.ModuleVars[I]).SourceModule, Entries[K].SrcMod) Then
          RenameInExpr(TASTVarDecl(TargetMod.ModuleVars[I]).InitialExpr, Entries[K].SrcMod, Entries[K].OldName, Entries[K].NewName, nil);

      For I := 0 To TargetMod.Functions.Count - 1 Do
      Begin
        Func := TASTFunction(TargetMod.Functions[I]);
        If Not SameText(Func.SourceModule, Entries[K].SrcMod) Then Continue;
        Shadowed.Clear;
        For J := 0 To Func.Params.Count - 1 Do
          Shadowed.Add(TASTParam(Func.Params[J]).Name);
        For J := 0 To Func.Requires.Count - 1 Do
          RenameInExpr(TASTExpr(Func.Requires[J]), Entries[K].SrcMod, Entries[K].OldName, Entries[K].NewName, Shadowed);
        For J := 0 To Func.Ensures.Count - 1 Do
          RenameInExpr(TASTExpr(Func.Ensures[J]), Entries[K].SrcMod, Entries[K].OldName, Entries[K].NewName, Shadowed);
        For J := 0 To Func.LocalVars.Count - 1 Do
        Begin
          RenameInExpr(TASTVarDecl(Func.LocalVars[J]).InitialExpr, Entries[K].SrcMod, Entries[K].OldName, Entries[K].NewName, Shadowed);
          Shadowed.Add(TASTVarDecl(Func.LocalVars[J]).Name);
        End;
        RenameInStmts(Func.Body, Entries[K].SrcMod, Entries[K].OldName, Entries[K].NewName, Shadowed);
      End;

      For I := 0 To TargetMod.Impls.Count - 1 Do
      Begin
        ImplD := TASTImplDecl(TargetMod.Impls[I]);
        If Not SameText(ImplD.SourceModule, Entries[K].SrcMod) Then Continue;
        For J := 0 To ImplD.Methods.Count - 1 Do
        Begin
          Func := TASTFunction(ImplD.Methods[J]);
          Shadowed.Clear;
          For DIdx := 0 To Func.Params.Count - 1 Do
            Shadowed.Add(TASTParam(Func.Params[DIdx]).Name);
          For DIdx := 0 To Func.Requires.Count - 1 Do
            RenameInExpr(TASTExpr(Func.Requires[DIdx]), Entries[K].SrcMod, Entries[K].OldName, Entries[K].NewName, Shadowed);
          For DIdx := 0 To Func.Ensures.Count - 1 Do
            RenameInExpr(TASTExpr(Func.Ensures[DIdx]), Entries[K].SrcMod, Entries[K].OldName, Entries[K].NewName, Shadowed);
          For DIdx := 0 To Func.LocalVars.Count - 1 Do
          Begin
            RenameInExpr(TASTVarDecl(Func.LocalVars[DIdx]).InitialExpr, Entries[K].SrcMod, Entries[K].OldName, Entries[K].NewName, Shadowed);
            Shadowed.Add(TASTVarDecl(Func.LocalVars[DIdx]).Name);
          End;
          RenameInStmts(Func.Body, Entries[K].SrcMod, Entries[K].OldName, Entries[K].NewName, Shadowed);
        End;
      End;

      If Entries[K].SrcMod = '' Then
      Begin
        If Assigned(TargetMod.ProgramBlock) Then
        Begin
          Shadowed.Clear;
          For J := 0 To TargetMod.ProgramBlock.LocalVars.Count - 1 Do
          Begin
            RenameInExpr(TASTVarDecl(TargetMod.ProgramBlock.LocalVars[J]).InitialExpr, '', Entries[K].OldName, Entries[K].NewName, Shadowed);
            Shadowed.Add(TASTVarDecl(TargetMod.ProgramBlock.LocalVars[J]).Name);
          End;
          RenameInStmts(TargetMod.ProgramBlock.Body, '', Entries[K].OldName, Entries[K].NewName, Shadowed);
        End;
        RenameInStmts(TargetMod.InitBody, '', Entries[K].OldName, Entries[K].NewName, nil);
        RenameInStmts(TargetMod.FiniBody, '', Entries[K].OldName, Entries[K].NewName, nil);
      End;
    End;
  Finally
    Shadowed.Free;
  End;
End;

Procedure DisambiguatePublicImportedFunctions(TargetMod: TASTModule; ModInfos: TFPList);
Type
  TPubOwner = Record
    SrcMod: String;
    NewName: String;
  End;
  TPubGroup = Record
    OldName: String;
    Owners: array of TPubOwner;
  End;
Var
  Groups: array of TPubGroup;
  I, J, K, GIdx: Integer;
  Func, OtherFunc: TASTFunction;
  ImplD: TASTImplDecl;
  DistinctMods: TStringList;
  ModNames: TStringList;
  Shadowed: TStringList;
  CallerInfo: TModImportInfo;

  Function SanitizePubModIdent(Const M: String): String;
  Var
    P: Integer;
  Begin
    If Trim(M) = '' Then Exit('__root');
    Result := '';
    For P := 1 To Length(M) Do
      If M[P] in ['a'..'z', 'A'..'Z', '0'..'9', '_'] Then
        Result := Result + M[P]
      Else
        Result := Result + '_';
  End;

  Function ImpMatchesSrcMod(Const AImp, ASrcMod: String): Boolean;
  Var
    LastSeg: String;
  Begin
    If SameText(AImp, ASrcMod) Then Exit(True);
    LastSeg := ExtractLastSegment(AImp);
    Result := (LastSeg <> '') And SameText(LastSeg, ASrcMod);
  End;

  Function FindModInfo(Const AMName: String): TModImportInfo;
  Var
    MIdx: Integer;
  Begin
    Result := nil;
    If Not Assigned(ModInfos) Then Exit;
    For MIdx := 0 To ModInfos.Count - 1 Do
      If SameText(TModImportInfo(ModInfos[MIdx]).ModName, AMName) Then
        Exit(TModImportInfo(ModInfos[MIdx]));
  End;

  Function IsShadowedNamePub(SList: TStrings; Const AName: String): Boolean;
  Var
    SIdx: Integer;
  Begin
    Result := False;
    If Not Assigned(SList) Then Exit;
    For SIdx := 0 To SList.Count - 1 Do
      If SameText(SList[SIdx], AName) Then Exit(True);
  End;

  Function FindPubGroup(Const AFnName: String): Integer;
  Var
    X: Integer;
  Begin
    For X := 0 To High(Groups) Do
      If SameText(Groups[X].OldName, AFnName) Then Exit(X);
    Result := -1;
  End;

  Function ResolveQualifiedOwner(Const CallerModName, Prefix, FnName: String; Out OutNewName: String): Boolean;
  Var
    GrpIdx, OIdx, UIdx: Integer;
    CInfo: TModImportInfo;
    AliasTarget: String;
  Begin
    Result := False;
    OutNewName := '';
    GrpIdx := FindPubGroup(FnName);
    If GrpIdx < 0 Then Exit;
    CInfo := FindModInfo(CallerModName);
    If Assigned(CInfo) Then
    Begin
      AliasTarget := CInfo.DirectAliases.Values[Prefix];
      If AliasTarget <> '' Then
      Begin
        For OIdx := 0 To High(Groups[GrpIdx].Owners) Do
          If (Groups[GrpIdx].Owners[OIdx].SrcMod <> '') And
             ImpMatchesSrcMod(AliasTarget, Groups[GrpIdx].Owners[OIdx].SrcMod) Then
          Begin
            OutNewName := Groups[GrpIdx].Owners[OIdx].NewName;
            Exit(True);
          End;
      End;
      For UIdx := 0 To CInfo.DirectUnaliased.Count - 1 Do
        If ImpMatchesSrcMod(CInfo.DirectUnaliased[UIdx], Prefix) Then
        Begin
          For OIdx := 0 To High(Groups[GrpIdx].Owners) Do
            If (Groups[GrpIdx].Owners[OIdx].SrcMod <> '') And
               ImpMatchesSrcMod(CInfo.DirectUnaliased[UIdx], Groups[GrpIdx].Owners[OIdx].SrcMod) Then
            Begin
              OutNewName := Groups[GrpIdx].Owners[OIdx].NewName;
              Exit(True);
            End;
        End;
    End;
    // Transitive module qualifier match (only if Prefix is not remapped as an alias to another module)
    If Assigned(CInfo) And (CInfo.DirectAliases.Values[Prefix] <> '') Then Exit(False);
    For OIdx := 0 To High(Groups[GrpIdx].Owners) Do
      If (Groups[GrpIdx].Owners[OIdx].SrcMod <> '') And
         SameText(Groups[GrpIdx].Owners[OIdx].SrcMod, Prefix) Then
      Begin
        OutNewName := Groups[GrpIdx].Owners[OIdx].NewName;
        Exit(True);
      End;
  End;

  Function ResolveUnqualifiedOwner(Const CallerModName, FnName: String; Out OutNewName: String): Boolean;
  Var
    GrpIdx, OIdx, UIdx, MatchCount, MatchIdx: Integer;
    CInfo: TModImportInfo;
    AlVal: String;
    IsAliasedOwner: Boolean;
  Begin
    Result := False;
    OutNewName := '';
    GrpIdx := FindPubGroup(FnName);
    If GrpIdx < 0 Then Exit;
    // 1. Caller module defines this public function itself
    For OIdx := 0 To High(Groups[GrpIdx].Owners) Do
      If SameText(Groups[GrpIdx].Owners[OIdx].SrcMod, CallerModName) Then
      Begin
        OutNewName := Groups[GrpIdx].Owners[OIdx].NewName;
        Exit(True);
      End;
    // 2. Direct unaliased imports of CallerMod
    CInfo := FindModInfo(CallerModName);
    If Assigned(CInfo) Then
    Begin
      MatchCount := 0;
      MatchIdx := -1;
      For OIdx := 0 To High(Groups[GrpIdx].Owners) Do
      Begin
        If Groups[GrpIdx].Owners[OIdx].SrcMod = '' Then Continue;
        For UIdx := 0 To CInfo.DirectUnaliased.Count - 1 Do
          If ImpMatchesSrcMod(CInfo.DirectUnaliased[UIdx], Groups[GrpIdx].Owners[OIdx].SrcMod) Then
          Begin
            Inc(MatchCount);
            MatchIdx := OIdx;
            Break;
          End;
      End;
      If MatchCount = 1 Then
      Begin
        OutNewName := Groups[GrpIdx].Owners[MatchIdx].NewName;
        Exit(True);
      End;
      If MatchCount > 1 Then Exit(False);

      // 3. Fallback: if no direct unaliased owner matched, avoid aliased owners and resolve only if unique non-aliased owner remains
      MatchCount := 0;
      MatchIdx := -1;
      For OIdx := 0 To High(Groups[GrpIdx].Owners) Do
      Begin
        If Groups[GrpIdx].Owners[OIdx].SrcMod = '' Then Continue;
        IsAliasedOwner := False;
        For UIdx := 0 To CInfo.DirectAliases.Count - 1 Do
        Begin
          AlVal := CInfo.DirectAliases.ValueFromIndex[UIdx];
          If ImpMatchesSrcMod(AlVal, Groups[GrpIdx].Owners[OIdx].SrcMod) Then
          Begin
            IsAliasedOwner := True;
            Break;
          End;
        End;
        If Not IsAliasedOwner Then
        Begin
          Inc(MatchCount);
          MatchIdx := OIdx;
        End;
      End;
      If MatchCount = 1 Then
      Begin
        OutNewName := Groups[GrpIdx].Owners[MatchIdx].NewName;
        Exit(True);
      End;
    End;
  End;

  Procedure RewritePubStmts(Stmts: TASTNodeList; Const CallerModName: String; BaseShadow: TStringList); Forward;

  Procedure RewritePubExpr(Expr: TASTExpr; Const CallerModName: String; Shadow: TStringList);
  Var
    Idx, CIdx: Integer;
    CE: TASTCallExpr;
    Acc: TASTMemberAccessExpr;
    ME: TASTMatchExpr;
    MC: TASTMatchCase;
    LE: TASTLambdaExpr;
    CaseShadow: TStringList;
    BName, PrefixName, NewTarget: String;
  Begin
    If Not Assigned(Expr) Then Exit;
    If Expr is TASTIdentifierExpr Then
    Begin
      If (Not IsShadowedNamePub(Shadow, TASTIdentifierExpr(Expr).Name)) And
         ResolveUnqualifiedOwner(CallerModName, TASTIdentifierExpr(Expr).Name, NewTarget) And
         (NewTarget <> '') And (Not SameText(TASTIdentifierExpr(Expr).Name, NewTarget)) Then
        TASTIdentifierExpr(Expr).Name := NewTarget;
    End
    Else If Expr is TASTMemberAccessExpr Then
    Begin
      Acc := TASTMemberAccessExpr(Expr);
      If (Acc.Target is TASTIdentifierExpr) And
         (Not IsShadowedNamePub(Shadow, TASTIdentifierExpr(Acc.Target).Name)) And
         ResolveQualifiedOwner(CallerModName, TASTIdentifierExpr(Acc.Target).Name, Acc.Member, NewTarget) Then
        Acc.Member := NewTarget
      Else
        RewritePubExpr(Acc.Target, CallerModName, Shadow);
    End
    Else If Expr is TASTBinaryExpr Then
    Begin
      RewritePubExpr(TASTBinaryExpr(Expr).Left, CallerModName, Shadow);
      RewritePubExpr(TASTBinaryExpr(Expr).Right, CallerModName, Shadow);
    End
    Else If Expr is TASTUnaryExpr Then
      RewritePubExpr(TASTUnaryExpr(Expr).Expr, CallerModName, Shadow)
    Else If Expr is TASTCastExpr Then
      RewritePubExpr(TASTCastExpr(Expr).Expr, CallerModName, Shadow)
    Else If Expr is TASTAwaitExpr Then
      RewritePubExpr(TASTAwaitExpr(Expr).Expr, CallerModName, Shadow)
    Else If Expr is TASTSpawnExpr Then
      RewritePubExpr(TASTSpawnExpr(Expr).CallExpr, CallerModName, Shadow)
    Else If Expr is TASTCallExpr Then
    Begin
      CE := TASTCallExpr(Expr);
      If CE.IsQualified And (CE.Args.Count > 0) And
         (TASTCallArg(CE.Args[0]).Expr is TASTIdentifierExpr) Then
      Begin
        PrefixName := TASTIdentifierExpr(TASTCallArg(CE.Args[0]).Expr).Name;
        If (Not IsShadowedNamePub(Shadow, PrefixName)) And
           ResolveQualifiedOwner(CallerModName, PrefixName, CE.Callee, NewTarget) Then
        Begin
          CE.Args.Delete(0);
          CE.IsQualified := False;
          CE.Callee := NewTarget;
          For Idx := 0 To CE.Args.Count - 1 Do
            RewritePubExpr(TASTCallArg(CE.Args[Idx]).Expr, CallerModName, Shadow);
          Exit;
        End;
      End;
      If (Not CE.IsQualified) And (Pos('.', CE.Callee) = 0) And
         (Not IsShadowedNamePub(Shadow, CE.Callee)) And
         ResolveUnqualifiedOwner(CallerModName, CE.Callee, NewTarget) Then
        CE.Callee := NewTarget;
      RewritePubExpr(CE.CalleeExpr, CallerModName, Shadow);
      For Idx := 0 To CE.Args.Count - 1 Do
        RewritePubExpr(TASTCallArg(CE.Args[Idx]).Expr, CallerModName, Shadow);
    End
    Else If Expr is TASTIndexExpr Then
    Begin
      RewritePubExpr(TASTIndexExpr(Expr).Target, CallerModName, Shadow);
      For Idx := 0 To TASTIndexExpr(Expr).Indices.Count - 1 Do
        RewritePubExpr(TASTExpr(TASTIndexExpr(Expr).Indices[Idx]), CallerModName, Shadow);
    End
    Else If Expr is TASTSetLiteralExpr Then
      For Idx := 0 To TASTSetLiteralExpr(Expr).Elements.Count - 1 Do
        RewritePubExpr(TASTExpr(TASTSetLiteralExpr(Expr).Elements[Idx]), CallerModName, Shadow)
    Else If Expr is TASTMapLiteralExpr Then
      For Idx := 0 To TASTMapLiteralExpr(Expr).Keys.Count - 1 Do
      Begin
        RewritePubExpr(TASTExpr(TASTMapLiteralExpr(Expr).Keys[Idx]), CallerModName, Shadow);
        If Idx < TASTMapLiteralExpr(Expr).Values.Count Then
          RewritePubExpr(TASTExpr(TASTMapLiteralExpr(Expr).Values[Idx]), CallerModName, Shadow);
      End
    Else If Expr is TASTIfExpr Then
    Begin
      RewritePubExpr(TASTIfExpr(Expr).Condition, CallerModName, Shadow);
      RewritePubExpr(TASTIfExpr(Expr).ThenExpr, CallerModName, Shadow);
      RewritePubExpr(TASTIfExpr(Expr).ElseExpr, CallerModName, Shadow);
    End
    Else If Expr is TASTMatchExpr Then
    Begin
      ME := TASTMatchExpr(Expr);
      RewritePubExpr(ME.Expr, CallerModName, Shadow);
      For Idx := 0 To ME.Cases.Count - 1 Do
      Begin
        MC := TASTMatchCase(ME.Cases[Idx]);
        CaseShadow := TStringList.Create;
        Try
          If Assigned(Shadow) Then CaseShadow.AddStrings(Shadow);
          If Assigned(MC.Pattern) Then
          Begin
            If Assigned(MC.Pattern.Bindings) Then
              For CIdx := 0 To MC.Pattern.Bindings.Count - 1 Do
                CaseShadow.Add(MC.Pattern.Bindings[CIdx]);
            If (MC.Pattern.SubPattern <> '') And (MC.Pattern.SubPattern <> '_') Then
              CaseShadow.Add(MC.Pattern.SubPattern);
          End;
          RewritePubExpr(MC.Guard, CallerModName, CaseShadow);
          RewritePubExpr(MC.ValueExpr, CallerModName, CaseShadow);
        Finally
          CaseShadow.Free;
        End;
      End;
    End
    Else If Expr is TASTTupleLiteralExpr Then
      For Idx := 0 To TASTTupleLiteralExpr(Expr).Elements.Count - 1 Do
        RewritePubExpr(TASTExpr(TASTTupleLiteralExpr(Expr).Elements[Idx]), CallerModName, Shadow)
    Else If Expr is TASTRecordWithExpr Then
    Begin
      RewritePubExpr(TASTRecordWithExpr(Expr).BaseExpr, CallerModName, Shadow);
      For Idx := 0 To TASTRecordWithExpr(Expr).FieldExprs.Count - 1 Do
        RewritePubExpr(TASTExpr(TASTRecordWithExpr(Expr).FieldExprs[Idx]), CallerModName, Shadow);
    End
    Else If Expr is TASTLambdaExpr Then
    Begin
      LE := TASTLambdaExpr(Expr);
      CaseShadow := TStringList.Create;
      Try
        If Assigned(Shadow) Then CaseShadow.AddStrings(Shadow);
        For Idx := 0 To LE.Params.Count - 1 Do
        Begin
          BName := TASTParam(LE.Params[Idx]).Name;
          CaseShadow.Add(BName);
        End;
        RewritePubExpr(LE.BodyExpr, CallerModName, CaseShadow);
        RewritePubStmts(LE.BodyStmts, CallerModName, CaseShadow);
      Finally
        CaseShadow.Free;
      End;
    End;
  End;

  Procedure RewritePubStmts(Stmts: TASTNodeList; Const CallerModName: String; BaseShadow: TStringList);
  Var
    Idx, DIdx, CIdx: Integer;
    S: TASTStmt;
    VD: TASTVarDecl;
    FS: TASTForStmt;
    MS: TASTMatchStmt;
    MC: TASTMatchCase;
    ScopeShadow, InnerShadow: TStringList;
  Begin
    If Not Assigned(Stmts) Then Exit;
    ScopeShadow := TStringList.Create;
    Try
      If Assigned(BaseShadow) Then ScopeShadow.AddStrings(BaseShadow);
      For Idx := 0 To Stmts.Count - 1 Do
      Begin
        S := TASTStmt(Stmts[Idx]);
        If S is TASTVarDeclStmt Then
        Begin
          For DIdx := 0 To TASTVarDeclStmt(S).Decls.Count - 1 Do
          Begin
            VD := TASTVarDecl(TASTVarDeclStmt(S).Decls[DIdx]);
            RewritePubExpr(VD.InitialExpr, CallerModName, ScopeShadow);
            ScopeShadow.Add(VD.Name);
          End;
        End
        Else If S is TASTAssignStmt Then
        Begin
          RewritePubExpr(TASTAssignStmt(S).Target, CallerModName, ScopeShadow);
          RewritePubExpr(TASTAssignStmt(S).Expr, CallerModName, ScopeShadow);
        End
        Else If S is TASTCallStmt Then
          RewritePubExpr(TASTCallStmt(S).CallExpr, CallerModName, ScopeShadow)
        Else If S is TASTReturnStmt Then
          RewritePubExpr(TASTReturnStmt(S).Expr, CallerModName, ScopeShadow)
        Else If S is TASTExprStmt Then
          RewritePubExpr(TASTExprStmt(S).Expr, CallerModName, ScopeShadow)
        Else If S is TASTRaiseStmt Then
          RewritePubExpr(TASTRaiseStmt(S).Expr, CallerModName, ScopeShadow)
        Else If S is TASTIfStmt Then
        Begin
          RewritePubExpr(TASTIfStmt(S).Condition, CallerModName, ScopeShadow);
          RewritePubStmts(TASTIfStmt(S).ThenBranch, CallerModName, ScopeShadow);
          RewritePubStmts(TASTIfStmt(S).ElseBranch, CallerModName, ScopeShadow);
        End
        Else If S is TASTWhileStmt Then
        Begin
          RewritePubExpr(TASTWhileStmt(S).Condition, CallerModName, ScopeShadow);
          RewritePubStmts(TASTWhileStmt(S).Body, CallerModName, ScopeShadow);
        End
        Else If S is TASTRepeatStmt Then
        Begin
          RewritePubStmts(TASTRepeatStmt(S).Body, CallerModName, ScopeShadow);
          RewritePubExpr(TASTRepeatStmt(S).Condition, CallerModName, ScopeShadow);
        End
        Else If S is TASTForStmt Then
        Begin
          FS := TASTForStmt(S);
          RewritePubExpr(FS.StartExpr, CallerModName, ScopeShadow);
          RewritePubExpr(FS.EndExpr, CallerModName, ScopeShadow);
          RewritePubExpr(FS.CollectionExpr, CallerModName, ScopeShadow);
          InnerShadow := TStringList.Create;
          Try
            InnerShadow.AddStrings(ScopeShadow);
            If FS.VarName <> '' Then InnerShadow.Add(FS.VarName);
            If FS.ValVarName <> '' Then InnerShadow.Add(FS.ValVarName);
            RewritePubStmts(FS.Body, CallerModName, InnerShadow);
          Finally
            InnerShadow.Free;
          End;
        End
        Else If S is TASTMatchStmt Then
        Begin
          MS := TASTMatchStmt(S);
          RewritePubExpr(MS.Expr, CallerModName, ScopeShadow);
          For DIdx := 0 To MS.Cases.Count - 1 Do
          Begin
            MC := TASTMatchCase(MS.Cases[DIdx]);
            InnerShadow := TStringList.Create;
            Try
              InnerShadow.AddStrings(ScopeShadow);
              If Assigned(MC.Pattern) Then
              Begin
                If Assigned(MC.Pattern.Bindings) Then
                  For CIdx := 0 To MC.Pattern.Bindings.Count - 1 Do
                    InnerShadow.Add(MC.Pattern.Bindings[CIdx]);
                If (MC.Pattern.SubPattern <> '') And (MC.Pattern.SubPattern <> '_') Then
                  InnerShadow.Add(MC.Pattern.SubPattern);
              End;
              RewritePubExpr(MC.Guard, CallerModName, InnerShadow);
              RewritePubExpr(MC.ValueExpr, CallerModName, InnerShadow);
              RewritePubStmts(MC.Body, CallerModName, InnerShadow);
            Finally
              InnerShadow.Free;
            End;
          End;
        End
        Else If S is TASTUnsafeStmt Then
          RewritePubStmts(TASTUnsafeStmt(S).Body, CallerModName, ScopeShadow)
        Else If S is TASTTryStmt Then
        Begin
          RewritePubStmts(TASTTryStmt(S).TryBody, CallerModName, ScopeShadow);
          RewritePubStmts(TASTTryStmt(S).ExceptBody, CallerModName, ScopeShadow);
        End
        Else If S is TASTDeferStmt Then
        Begin
          If Assigned(TASTDeferStmt(S).Stmt) Then
          Begin
            If TASTDeferStmt(S).Stmt is TASTCallStmt Then
              RewritePubExpr(TASTCallStmt(TASTDeferStmt(S).Stmt).CallExpr, CallerModName, ScopeShadow)
            Else If TASTDeferStmt(S).Stmt is TASTExprStmt Then
              RewritePubExpr(TASTExprStmt(TASTDeferStmt(S).Stmt).Expr, CallerModName, ScopeShadow);
          End;
        End;
      End;
    Finally
      ScopeShadow.Free;
    End;
  End;

  Procedure RewriteModuleScope(Const CallerModName: String);
  Var
    M, N, PIdx: Integer;
  Begin
    For M := 0 To TargetMod.Constants.Count - 1 Do
      If SameText(TASTConstDecl(TargetMod.Constants[M]).SourceModule, CallerModName) Then
        RewritePubExpr(TASTConstDecl(TargetMod.Constants[M]).ValueExpr, CallerModName, nil);

    For M := 0 To TargetMod.ModuleVars.Count - 1 Do
      If SameText(TASTVarDecl(TargetMod.ModuleVars[M]).SourceModule, CallerModName) Then
        RewritePubExpr(TASTVarDecl(TargetMod.ModuleVars[M]).InitialExpr, CallerModName, nil);

    For M := 0 To TargetMod.Functions.Count - 1 Do
    Begin
      Func := TASTFunction(TargetMod.Functions[M]);
      If Not SameText(Func.SourceModule, CallerModName) Then Continue;
      Shadowed.Clear;
      For N := 0 To Func.Params.Count - 1 Do
        Shadowed.Add(TASTParam(Func.Params[N]).Name);
      For N := 0 To Func.Requires.Count - 1 Do
        RewritePubExpr(TASTExpr(Func.Requires[N]), CallerModName, Shadowed);
      For N := 0 To Func.Ensures.Count - 1 Do
        RewritePubExpr(TASTExpr(Func.Ensures[N]), CallerModName, Shadowed);
      For N := 0 To Func.LocalVars.Count - 1 Do
      Begin
        RewritePubExpr(TASTVarDecl(Func.LocalVars[N]).InitialExpr, CallerModName, Shadowed);
        Shadowed.Add(TASTVarDecl(Func.LocalVars[N]).Name);
      End;
      RewritePubStmts(Func.Body, CallerModName, Shadowed);
    End;

    For M := 0 To TargetMod.Impls.Count - 1 Do
    Begin
      ImplD := TASTImplDecl(TargetMod.Impls[M]);
      If Not SameText(ImplD.SourceModule, CallerModName) Then Continue;
      For N := 0 To ImplD.Methods.Count - 1 Do
      Begin
        Func := TASTFunction(ImplD.Methods[N]);
        Shadowed.Clear;
        For PIdx := 0 To Func.Params.Count - 1 Do
          Shadowed.Add(TASTParam(Func.Params[PIdx]).Name);
        For PIdx := 0 To Func.Requires.Count - 1 Do
          RewritePubExpr(TASTExpr(Func.Requires[PIdx]), CallerModName, Shadowed);
        For PIdx := 0 To Func.Ensures.Count - 1 Do
          RewritePubExpr(TASTExpr(Func.Ensures[PIdx]), CallerModName, Shadowed);
        For PIdx := 0 To Func.LocalVars.Count - 1 Do
        Begin
          RewritePubExpr(TASTVarDecl(Func.LocalVars[PIdx]).InitialExpr, CallerModName, Shadowed);
          Shadowed.Add(TASTVarDecl(Func.LocalVars[PIdx]).Name);
        End;
        RewritePubStmts(Func.Body, CallerModName, Shadowed);
      End;
    End;

    If CallerModName = '' Then
    Begin
      If Assigned(TargetMod.ProgramBlock) Then
      Begin
        Shadowed.Clear;
        For M := 0 To TargetMod.ProgramBlock.LocalVars.Count - 1 Do
        Begin
          RewritePubExpr(TASTVarDecl(TargetMod.ProgramBlock.LocalVars[M]).InitialExpr, '', Shadowed);
          Shadowed.Add(TASTVarDecl(TargetMod.ProgramBlock.LocalVars[M]).Name);
        End;
        RewritePubStmts(TargetMod.ProgramBlock.Body, '', Shadowed);
      End;
      RewritePubStmts(TargetMod.InitBody, '', nil);
      RewritePubStmts(TargetMod.FiniBody, '', nil);
    End;
  End;

Begin
  SetLength(Groups, 0);
  DistinctMods := TStringList.Create;
  DistinctMods.CaseSensitive := False;
  DistinctMods.Duplicates := dupIgnore;
  DistinctMods.Sorted := True;
  ModNames := TStringList.Create;
  ModNames.CaseSensitive := False;
  ModNames.Duplicates := dupIgnore;
  ModNames.Sorted := True;
  Shadowed := TStringList.Create;
  Try
    For I := 0 To TargetMod.Functions.Count - 1 Do
    Begin
      Func := TASTFunction(TargetMod.Functions[I]);
      If (Not Func.IsPublic) Or Func.IsExtern Or Func.IsExport Or Func.IsInterfaceDecl Or
         (Func.GenericParams.Count > 0) Or (Func.GenericParam <> '') Then
        Continue;
      If FindPubGroup(Func.Name) >= 0 Then Continue;
      DistinctMods.Clear;
      DistinctMods.Add(Func.SourceModule);
      For J := 0 To TargetMod.Functions.Count - 1 Do
      Begin
        OtherFunc := TASTFunction(TargetMod.Functions[J]);
        If (Not OtherFunc.IsPublic) Or OtherFunc.IsExtern Or OtherFunc.IsExport Or OtherFunc.IsInterfaceDecl Or
           (OtherFunc.GenericParams.Count > 0) Or (OtherFunc.GenericParam <> '') Then
          Continue;
        If SameText(Func.Name, OtherFunc.Name) Then
          DistinctMods.Add(OtherFunc.SourceModule);
      End;
      If DistinctMods.Count >= 2 Then
      Begin
        GIdx := Length(Groups);
        SetLength(Groups, GIdx + 1);
        Groups[GIdx].OldName := Func.Name;
        SetLength(Groups[GIdx].Owners, DistinctMods.Count);
        For K := 0 To DistinctMods.Count - 1 Do
        Begin
          Groups[GIdx].Owners[K].SrcMod := DistinctMods[K];
          If DistinctMods[K] = '' Then
            Groups[GIdx].Owners[K].NewName := Func.Name
          Else
            Groups[GIdx].Owners[K].NewName := '__delsafe_mod_' + SanitizePubModIdent(DistinctMods[K]) + '__' + Func.Name;
        End;
      End;
    End;

    If Length(Groups) = 0 Then Exit;

    // Rename colliding public declarations before rewriting call sites
    For I := 0 To TargetMod.Functions.Count - 1 Do
    Begin
      Func := TASTFunction(TargetMod.Functions[I]);
      If (Not Func.IsPublic) Or Func.IsExtern Or Func.IsExport Or Func.IsInterfaceDecl Or
         (Func.GenericParams.Count > 0) Or (Func.GenericParam <> '') Then
        Continue;
      GIdx := FindPubGroup(Func.Name);
      If GIdx < 0 Then Continue;
      For K := 0 To High(Groups[GIdx].Owners) Do
        If SameText(Func.SourceModule, Groups[GIdx].Owners[K].SrcMod) Then
        Begin
          Func.Name := Groups[GIdx].Owners[K].NewName;
          Break;
        End;
    End;

    // Collect every participating caller module
    ModNames.Add('');
    If Assigned(ModInfos) Then
      For I := 0 To ModInfos.Count - 1 Do
      Begin
        CallerInfo := TModImportInfo(ModInfos[I]);
        ModNames.Add(CallerInfo.ModName);
      End;
    For I := 0 To TargetMod.Functions.Count - 1 Do
      ModNames.Add(TASTFunction(TargetMod.Functions[I]).SourceModule);
    For I := 0 To TargetMod.Impls.Count - 1 Do
      ModNames.Add(TASTImplDecl(TargetMod.Impls[I]).SourceModule);

    For I := 0 To ModNames.Count - 1 Do
      RewriteModuleScope(ModNames[I]);
  Finally
    Shadowed.Free;
    ModNames.Free;
    DistinctMods.Free;
  End;
End;

Procedure ResolveModuleImports(TargetMod: TASTModule; Const BaseDir: String;
                               Visited: TStringList; DependencyFiles: TStrings = nil;
                               InterfaceOnly: Boolean = False;
                               Const TargetOS: String = '';
                               Const TargetBackend: String = 'pascal';
                               Const TargetArch: String = '');

Var 
  AllConsts, AllModVars, AllTypes, AllTraits, AllImpls, AllFuncs: TFPList;
  InitList, FiniList: TStringList;
  ModInfos: TFPList;
  I: Integer;
Begin
  AllConsts := TFPList.Create;
  AllModVars := TFPList.Create;
  AllTypes := TFPList.Create;
  AllTraits := TFPList.Create;
  AllImpls := TFPList.Create;
  AllFuncs := TFPList.Create;
  InitList := TStringList.Create;
  FiniList := TStringList.Create;
  ModInfos := TFPList.Create;
  Try
    RecordModImportInfo(ModInfos, TargetMod, '');
    CollectModuleImports(TargetMod, BaseDir, Visited, AllTypes, AllTraits,
                         AllImpls, AllFuncs, TargetMod.PascalImports, DependencyFiles,
                         AllConsts, AllModVars, InitList, FiniList, InterfaceOnly, TargetMod.ModuleFiles,
                         TargetOS, TargetBackend, TargetArch, ModInfos);
    For I := AllConsts.Count - 1 Downto 0 Do
      TargetMod.Constants.Insert(0, TASTNode(AllConsts[I]));
    For I := AllModVars.Count - 1 Downto 0 Do
      TargetMod.ModuleVars.Insert(0, TASTNode(AllModVars[I]));
    For I := AllTypes.Count - 1 Downto 0 Do
      TargetMod.Types.Insert(0, TASTNode(AllTypes[I]));
    For I := AllTraits.Count - 1 Downto 0 Do
      TargetMod.Traits.Insert(0, TASTNode(AllTraits[I]));
    For I := AllImpls.Count - 1 Downto 0 Do
      TargetMod.Impls.Insert(0, TASTNode(AllImpls[I]));
    For I := AllFuncs.Count - 1 Downto 0 Do
      TargetMod.Functions.Insert(0, TASTFunction(AllFuncs[I]));
    For I := 0 To InitList.Count - 1 Do
      TargetMod.InitProcs.Add(InitList[I]);
    For I := 0 To FiniList.Count - 1 Do
      TargetMod.FiniProcs.Add(FiniList[I]);
    If Not InterfaceOnly Then
    Begin
      DisambiguatePrivateImportedFunctions(TargetMod);
      DisambiguatePublicImportedFunctions(TargetMod, ModInfos);
    End;
  Finally
    For I := 0 To ModInfos.Count - 1 Do
      TModImportInfo(ModInfos[I]).Free;
    ModInfos.Free;
    AllConsts.Free;
    AllModVars.Free;
    AllTypes.Free;
    AllTraits.Free;
    AllImpls.Free;
    AllFuncs.Free;
    InitList.Free;
    FiniList.Free;
End;
End;

Procedure AddUniqueLprStr(List: TStrings; Const Val: String);
Var
  T: string;
  I: Integer;
Begin
  If Not Assigned(List) Then Exit;
  T := Trim(Val);
  If T = '' Then Exit;
  For I := 0 To List.Count - 1 Do
    If SameText(List[I], T) Then Exit;
  List.Add(T);
End;

Function NormalizeExternLibName(Const RawLib: String): String;
Var
  Base, LowBase: string;
  P, K: Integer;
Begin
  Base := ExtractFileName(Trim(RawLib));
  LowBase := LowerCase(Base);
  For P := 1 To 4 Do
  Begin
    If (Length(LowBase) > 4) And (Copy(LowBase, Length(LowBase) - 3, 4) = '.dll') Then
      Base := Copy(Base, 1, Length(Base) - 4)
    Else If (Length(LowBase) > 3) And (Copy(LowBase, Length(LowBase) - 2, 3) = '.so') Then
      Base := Copy(Base, 1, Length(Base) - 3)
    Else If (Length(LowBase) > 6) And (Copy(LowBase, Length(LowBase) - 5, 6) = '.dylib') Then
      Base := Copy(Base, 1, Length(Base) - 6)
    Else If (Length(LowBase) > 2) And (Copy(LowBase, Length(LowBase) - 1, 2) = '.a') Then
      Base := Copy(Base, 1, Length(Base) - 2)
    Else
      Break;
    LowBase := LowerCase(Base);
  End;
  If (Length(Base) > 3) And (Pos('lib', LowerCase(Base)) = 1) And (LowerCase(Trim(RawLib)) <> LowerCase(Base)) Then
  Begin
    // Only strip "lib" prefix when an archive/shared extension was stripped (e.g. libsqlite3-0.dll -> sqlite3)
    Delete(Base, 1, 3);
    K := Pos('-', Base);
    If (K > 1) And (K < Length(Base)) And (Base[K + 1] In ['0'..'9']) Then
      Base := Copy(Base, 1, K - 1);
  End;
  Result := Trim(Base);
End;

Procedure WriteRuntimeUnitIfNeeded(Const DestDir: String; Silent: Boolean);
Var
  RuntimePath, Content, Existing: string;
  SL: TStringList;
Begin
  If DestDir <> '' Then ForceDirectories(DestDir);
  RuntimePath := IncludeTrailingPathDelimiter(DestDir) + 'uDelSafeRuntime.pas';
  Content := TDelSafeEmitterPascal.GenerateRuntimeUnit;
  Existing := '';
  If FileExists(RuntimePath) Then
  Begin
    SL := TStringList.Create;
    Try
      SL.LoadFromFile(RuntimePath);
      Existing := SL.Text;
    Finally
      SL.Free;
    End;
  End;
  If (Not FileExists(RuntimePath)) Or (Existing <> Content) Then
  Begin
    SL := TStringList.Create;
    Try
      SL.Text := Content;
      SL.SaveToFile(RuntimePath);
      If Not Silent Then
        WriteLn('  --> ' + RuntimePath + ' (Shared Runtime Unit)');
    Finally
      SL.Free;
    End;
  End;
End;

Procedure SaveWasmManifestToFile(ModuleNode: TASTModule; Const WasmFilePath, ManifestPath: String);
Var
  Lines: TStringList;
  I, J, ExportIdx, ExportTotal: Integer;
  Func: TASTFunction;
  Param: TASTParam;
  RetTypeStr: string;
Begin
  Lines := TStringList.Create;
  Try
    Lines.Add('{');
    Lines.Add('  "schema_version": "1.0",');
    Lines.Add(Format('  "module": "%s",', [EscapeJSONString(ModuleNode.Name)]));
    Lines.Add(Format('  "wasm_file": "%s",', [EscapeJSONString(ExtractFileName(WasmFilePath))]));
    Lines.Add('  "exports": [');

    ExportTotal := 0;
    For I := 0 To ModuleNode.Functions.Count - 1 Do
    Begin
      Func := TASTFunction(ModuleNode.Functions[I]);
      If (Func.SourceModule = '') And (Not Func.IsExtern) And
         (Func.GenericParams.Count = 0) And (Func.GenericParam = '') And
         (Func.IsExport Or Func.IsPublic Or ModuleNode.IsUnit) Then
        Inc(ExportTotal);
    End;

    ExportIdx := 0;
    For I := 0 To ModuleNode.Functions.Count - 1 Do
    Begin
      Func := TASTFunction(ModuleNode.Functions[I]);
      If (Func.SourceModule = '') And (Not Func.IsExtern) And
         (Func.GenericParams.Count = 0) And (Func.GenericParam = '') And
         (Func.IsExport Or Func.IsPublic Or ModuleNode.IsUnit) Then
      Begin
        Inc(ExportIdx);
        If Func.IsProcedure Or (Func.ReturnType = '') Then
          RetTypeStr := 'Void'
        Else
          RetTypeStr := Func.ReturnType;
        Lines.Add('    {');
        Lines.Add(Format('      "name": "%s",', [EscapeJSONString(Func.Name)]));
        If Func.IsProcedure Then
          Lines.Add('      "is_procedure": true,')
        Else
          Lines.Add('      "is_procedure": false,');
        Lines.Add(Format('      "return_type": "%s",', [EscapeJSONString(RetTypeStr)]));
        Lines.Add('      "params": [');
        For J := 0 To Func.Params.Count - 1 Do
        Begin
          Param := TASTParam(Func.Params[J]);
          If J < Func.Params.Count - 1 Then
            Lines.Add(Format('        { "name": "%s", "type": "%s" },', [EscapeJSONString(Param.Name), EscapeJSONString(Param.TypeName)]))
          Else
            Lines.Add(Format('        { "name": "%s", "type": "%s" }', [EscapeJSONString(Param.Name), EscapeJSONString(Param.TypeName)]));
        End;
        Lines.Add('      ]');
        If ExportIdx < ExportTotal Then
          Lines.Add('    },')
        Else
          Lines.Add('    }');
      End;
    End;

    Lines.Add('  ]');
    Lines.Add('}');
    If ExtractFileDir(ManifestPath) <> '' Then
      ForceDirectories(ExtractFileDir(ManifestPath));
    Lines.SaveToFile(ManifestPath);
  Finally
    Lines.Free;
  End;
End;

Function IsBuiltinCrtOrOsLib(Const NormLib: String): Boolean;
Var
  LowLib: string;
Begin
  LowLib := LowerCase(Trim(NormLib));
  Result := (LowLib = '') Or (LowLib = 'msvcrt') Or (LowLib = 'c') Or (LowLib = 'libc') Or
            (LowLib = 'm') Or (LowLib = 'ws2_32') Or (LowLib = 'kernel32') Or
            (LowLib = 'user32') Or (LowLib = 'gdi32') Or (LowLib = 'advapi32') Or
            (LowLib = 'shell32') Or (LowLib = 'ole32') Or (LowLib = 'pthread');
End;

Function IsStaticArchivePath(Const S: String): Boolean;
Var
  Ext: string;
Begin
  Ext := LowerCase(ExtractFileExt(Trim(S)));
  Result := (Ext = '.a') Or (Ext = '.lib');
End;

Function ResolveStaticArchivePath(Const RawPath, BaseSourceFile: String): String;
Var
  T, Cand, RootDir, DummyCfg: string;
Begin
  T := Trim(RawPath);
  If T = '' Then Exit('');
  If FileExists(T) Then Exit(ExpandFileName(T));
  If BaseSourceFile <> '' Then
  Begin
    Cand := IncludeTrailingPathDelimiter(ExtractFileDir(ExpandFileName(BaseSourceFile))) + T;
    If FileExists(Cand) Then Exit(ExpandFileName(Cand));
  End;
  Cand := IncludeTrailingPathDelimiter(GetCurrentDir) + T;
  If FileExists(Cand) Then Exit(ExpandFileName(Cand));
  RootDir := '';
  DummyCfg := '';
  If FindProjectRoot(RootDir, DummyCfg) Then
  Begin
    Cand := IncludeTrailingPathDelimiter(RootDir) + T;
    If FileExists(Cand) Then Exit(ExpandFileName(Cand));
  End;
  Result := T;
End;

Procedure CollectExternOrLinkLib(Const RawLib, BaseSourceFile: String;
                                 EffLibs, EffLibDirs, AutoSysLibs: TStringList);
Var
  T, ResolvedArch, NormLib: string;
Begin
  T := Trim(RawLib);
  If (T = '') Or SameText(T, 'static') Then Exit;
  If IsStaticArchivePath(T) Then
  Begin
    ResolvedArch := ResolveStaticArchivePath(T, BaseSourceFile);
    AddUniqueLprStr(EffLibs, ResolvedArch);
    If ExtractFileDir(ResolvedArch) <> '' Then
      AddUniqueLprStr(EffLibDirs, ExtractFileDir(ResolvedArch));
    Exit;
  End;
  NormLib := NormalizeExternLibName(T);
  If Not IsBuiltinCrtOrOsLib(NormLib) Then
    AddUniqueLprStr(AutoSysLibs, NormLib);
End;

Function FormatCrossOutputPath(Const BaseExePath, EffectiveTarget: String;
                               Const Spec: TCrossTargetSpec; AsLibrary, Freestanding: Boolean): string;
Var
  BaseNoExt: string;
Begin
  Result := BaseExePath;
  BaseNoExt := ChangeFileExt(BaseExePath, '');
  If EffectiveTarget = 'wasm' Then
    Result := BaseNoExt + '.wasm'
  Else If EffectiveTarget = 'js' Then
    Result := BaseNoExt + '.js'
  Else If Freestanding And Spec.UseCross And (EffectiveTarget = 'c') Then
    Result := BaseNoExt + '.o'
  Else If AsLibrary Then
  Begin
    If Spec.OS = 'windows' Then Result := BaseNoExt + '.dll'
    Else If Spec.OS = 'macos' Then Result := BaseNoExt + '.dylib'
    Else Result := BaseNoExt + '.so';
  End
  Else If Spec.OS = 'windows' Then
    Result := BaseNoExt + '.exe'
  Else If (LowerCase(ExtractFileExt(BaseExePath)) = '.exe') Or
          (LowerCase(ExtractFileExt(BaseExePath)) = '.dels') Then
    Result := BaseNoExt;
End;

Procedure CompileFile(Const SourceFile: String; Const TargetMode: String; CheckOnly
                      , DumpASTOnly: Boolean; Const OutputExeName: String;
                      SilentBanner: Boolean; Incremental: Boolean = False;
                      ForceRebuild: Boolean = False; ReleaseMode: Boolean = False;
                      RunOptimizer: Boolean = False; Const BackendChoice: String = '';
                      Const CCompilerChoice: String = ''; AsLibrary: Boolean = False;
                      EmitHeader: Boolean = False);

Var 
  Source: string;
  Lexer: TDelSafeLexer;
  Parser: TDelSafeParser;
  TypeChecker: TDelSafeTypeChecker;
  BorrowChecker: TDelSafeBorrowChecker;
  Lowering: TDelSafeLowering;
  Optimizer: TDelSafeOptimizer;
  ModuleNode: TASTModule;
  GenDir, IntermediateFile, FinalExe: string;
  BaseProjDir, EffCacheRoot, Dummy, TargetBackendStr, CachePath: string;
  CacheProjCfg: TDelSafeProjectConfig;
  GeneratedCode: string;
  EmitterPas: TDelSafeEmitterPascal;
  EmitterC: TDelSafeEmitterC;
  Success: Boolean;
  CompileLog: string;
  CodeFile: TStringList;
  Visited: TStringList;
  DependencyFiles: TStringList;
  FileBase, CleanBase, CleanMod: string;
  P, I: Integer;
  BuildCache: TDelSafeBuildCache;
  CacheUpToDate: Boolean;
  FlagsFingerprint: string;
  EffectiveTarget, EffectiveCComp, EffectiveBackend: string;
  EffIncludes, EffExtraCFlags, EffLibDirs, EffLibs, EffPasUnits, EffPasIncludes, EffDllNames, AutoSysLibs: TStringList;
  TCInfo: TToolchainInfo;
  HasTCInfo: Boolean;
  SysLibName, NormLib, ResolveErr, ResolveHint, MsysLibDir: string;
  ActiveVcpkgPrefix, ActiveVcpkgTriplet, ActiveVcpkgBinDir, SourceDir: string;
  CrossSpec: TCrossTargetSpec;
  VerifyOpts: TVerifyOptions;
  VerifySum: TVerifySummary;
  CheckStartMs: QWord;
Begin
  CheckStartMs := GetTickCount64;
  GlobalLastCompileWasCached := False;
  ModuleNode := nil;
  DependencyFiles := nil;
  EffIncludes := nil;
  EffExtraCFlags := nil;
  EffLibDirs := nil;
  EffLibs := nil;
  EffPasUnits := nil;
  EffPasIncludes := nil;
  EffDllNames := nil;
  AutoSysLibs := nil;
  HasTCInfo := False;

  If Not ResolveCrossTargetSpec(GlobalTargetOS, GlobalTargetArch, GlobalTargetTriple,
                                GlobalTargetLibc, GlobalSysroot, GlobalCrossTool,
                                GlobalStaticLink, GlobalDockerImage, CrossSpec, ResolveErr) Then
    raise Exception.Create(ResolveErr);

  If TargetMode <> '' Then
    EffectiveTarget := LowerCase(TargetMode)
  Else
    EffectiveTarget := 'pascal';

  If CrossSpec.IsForeign And (EffectiveTarget = 'pascal') And (Not GlobalTargetExplicit) Then
  Begin
    EffectiveTarget := 'c';
    If (Not SilentBanner) And (Not CheckOnly) And (Not DumpASTOnly) Then
      WriteLn(Format('      [cross] Auto-selecting C99 backend for foreign target "%s"', [CrossSpec.Triple]));
  End;

  If (LowerCase(BackendChoice) = 'gcc') Or (LowerCase(BackendChoice) = 'clang') Then
    EffectiveCComp := LowerCase(BackendChoice)
  Else If CCompilerChoice <> '' Then
    EffectiveCComp := LowerCase(CCompilerChoice)
  Else
    EffectiveCComp := LowerCase(GlobalCCompiler);

  If BackendChoice <> '' Then
    EffectiveBackend := LowerCase(BackendChoice)
  Else
    EffectiveBackend := LowerCase(GlobalBackendOverride);

  // Determine BaseProjDir and FinalExe upfront for incremental check
  If Not FindProjectRoot(BaseProjDir, Dummy) Then
    BaseProjDir := GetCurrentDir;
  BaseProjDir := ExcludeTrailingPathDelimiter(BaseProjDir);
  If GlobalBuildCacheRoot <> '' Then
    EffCacheRoot := ExcludeTrailingPathDelimiter(GlobalBuildCacheRoot)
  Else If FileExists(BaseProjDir + PathDelim + 'delsafe.json') And
          LoadProjectConfigFromFile(BaseProjDir + PathDelim + 'delsafe.json', CacheProjCfg) Then
    EffCacheRoot := GetEffectiveBuildCacheRoot(CacheProjCfg)
  Else
    EffCacheRoot := BaseProjDir;

  If ReleaseMode Then
    TargetBackendStr := EffectiveTarget + '-release'
  Else
    TargetBackendStr := EffectiveTarget;
  If CrossSpec.UseCross Then
  Begin
    TargetBackendStr := TargetBackendStr + '-' + CrossSpec.Triple;
    If CrossSpec.StaticLink Then
      TargetBackendStr := TargetBackendStr + '-static';
  End;
  If GlobalDebugMode Then
  Begin
    TargetBackendStr := TargetBackendStr + '-debug';
    If GlobalNoLineDirectives Then
      TargetBackendStr := TargetBackendStr + '-noline';
  End;

  If OutputExeName <> '' Then
    FinalExe := OutputExeName
  Else If GlobalOutBinDir <> '' Then
    FinalExe := FormatCrossOutputPath(IncludeTrailingPathDelimiter(GlobalOutBinDir) + ExtractFileName(SourceFile),
                                      EffectiveTarget, CrossSpec, AsLibrary Or GlobalOptionSharedLib, GlobalFreestanding)
  Else
    FinalExe := FormatCrossOutputPath(BaseProjDir + PathDelim + 'bin' + PathDelim + ExtractFileName(SourceFile),
                                      EffectiveTarget, CrossSpec, AsLibrary Or GlobalOptionSharedLib, GlobalFreestanding);

  If AsLibrary Or GlobalOptionSharedLib Then
  Begin
    If CrossSpec.OS = 'windows' Then
    Begin
      If LowerCase(ExtractFileExt(FinalExe)) <> '.dll' Then
        FinalExe := ChangeFileExt(FinalExe, '.dll');
    End
    Else If CrossSpec.OS = 'macos' Then
    Begin
      If LowerCase(ExtractFileExt(FinalExe)) <> '.dylib' Then
        FinalExe := ChangeFileExt(FinalExe, '.dylib');
    End
    Else
    Begin
      If (LowerCase(ExtractFileExt(FinalExe)) <> '.so') And (LowerCase(ExtractFileExt(FinalExe)) <> '.dylib') Then
        FinalExe := ExtractFileDir(FinalExe) + PathDelim + 'lib' + ChangeFileExt(ExtractFileName(FinalExe), '.so');
    End;
  End;

  FlagsFingerprint := SHA256String(
    TargetBackendStr + '|' + EffectiveCComp + '|' + GlobalSanitizeMode + '|' +
    IntToStr(GlobalOverflowChecksMode) + '|' + BoolToStr(GlobalFreestanding, True) + '|' +
    BoolToStr(GlobalDebugMode, True) + '|' + BoolToStr(GlobalNoLineDirectives, True) + '|' +
    BoolToStr(AsLibrary Or GlobalOptionSharedLib, True)
  );

  // Early incremental cache check (0 ms rebuild)
  If Incremental And (Not ForceRebuild) And (Not CheckOnly) And (Not DumpASTOnly) And FileExists(FinalExe) Then
  Begin
    CachePath := GetBuildCachePath(EffCacheRoot, SourceFile, TargetBackendStr);
    If FileExists(CachePath) Then
    Begin
      BuildCache := TDelSafeBuildCache.Create;
      Try
        If BuildCache.LoadFromFile(CachePath) Then
        Begin
          CacheUpToDate := BuildCache.AreCachedFilesUnchanged(FinalExe, FlagsFingerprint);

          If CacheUpToDate Then
          Begin
            CopySharedLibraries(BaseProjDir, FinalExe, GlobalSharedLibs);
            If GlobalBundleDlls Then
            Begin
              TCInfo := DetectToolchain;
              ActiveVcpkgPrefix := ResolveVcpkgPrefix(BaseProjDir, GlobalVcpkgTriplet, TCInfo, ActiveVcpkgTriplet);
              If ActiveVcpkgPrefix = '' Then
                ActiveVcpkgPrefix := ResolveVcpkgPrefix(ExtractFileDir(ExpandFileName(SourceFile)), GlobalVcpkgTriplet, TCInfo, ActiveVcpkgTriplet);
              ActiveVcpkgBinDir := '';
              If (ActiveVcpkgPrefix <> '') And DirectoryExists(ActiveVcpkgPrefix + PathDelim + 'bin') Then
                ActiveVcpkgBinDir := ActiveVcpkgPrefix + PathDelim + 'bin';
              BundleMSYS2Dlls(FinalExe, TCInfo, SilentBanner, nil, ActiveVcpkgBinDir);
            End;
            GlobalLastCompileWasCached := True;
            If Not SilentBanner Then
            Begin
              WriteLn(Format('[INCREMENTAL] No changes detected in "%s" or its %d dependencies.', [ExtractFileName(SourceFile), BuildCache.Files.Count - 1]));
              WriteLn(Format('[INCREMENTAL] Reusing cached executable: "%s"', [FinalExe]));
            End;
            Exit;
          End;
        End;
      Finally
        BuildCache.Free;
      End;
    End;
  End;

  Source := LoadFileContent(SourceFile);
  If GlobalSourceFileDisplay <> '' Then
    ResetLastDiagnostics(GlobalSourceFileDisplay, Source)
  Else
    ResetLastDiagnostics(SourceFile, Source);
  Lexer := TDelSafeLexer.Create(Source, 1 + GlobalLineOffset);
  Parser := TDelSafeParser.Create(Lexer);
  Try
    ModuleNode := Parser.ParseModule;
    If GlobalSourceFileDisplay <> '' Then
      ModuleNode.SourceFile := ExpandFileName(GlobalSourceFileDisplay)
    Else
      ModuleNode.SourceFile := ExpandFileName(SourceFile);
    // Cross-Platform Conditional Compilation (@cfg) - Phase 40 / 70
    ApplyCfgToModule(ModuleNode, CrossSpec.OS, EffectiveTarget, ReleaseMode, GlobalFreestanding, CrossSpec.Arch);

    // Strict 1:1 Module Validation in root file (Phase 13)
    FileBase := ChangeFileExt(ExtractFileName(SourceFile), '');
    CleanBase := FileBase;
    P := 1;
    While (P <= Length(CleanBase)) And (CleanBase[P] In ['0'..'9', '_']) Do
      Inc(P);
    If P <= Length(CleanBase) Then
      CleanBase := Copy(CleanBase, P, Length(CleanBase));
    CleanBase := StringReplace(CleanBase, '_', '', [rfReplaceAll]);
    CleanMod := StringReplace(ModuleNode.Name, '_', '', [rfReplaceAll]);

    If (GlobalSourceFileDisplay = '') And
       (Not SameText(FileBase, ModuleNode.Name)) And
       (Not SameText(CleanBase, CleanMod)) Then
      raise Exception.CreateFmt(

'[Module Error E0005 at %s]: Declared module name "%s" differs from file name "%s.dels". In DelSafe, the module name must match the file name.'
                                , [ExtractFileName(SourceFile), ModuleNode.Name,
      FileBase]);

    DependencyFiles := TStringList.Create;
    DependencyFiles.Add(ExpandFileName(SourceFile));
    Visited := TStringList.Create;
    Try
      ResolveModuleImports(ModuleNode, ExtractFilePath(ExpandFileName(
                           SourceFile)), Visited, DependencyFiles, GlobalAsUnit And GlobalFreestanding,
                           CrossSpec.OS, EffectiveTarget, CrossSpec.Arch);
    Finally
      Visited.Free;
    End;
If DumpASTOnly Then
  Begin
    WriteLn(Format('--- Abstract Syntax Tree (AST) of: %s ---', [SourceFile
            ]));
    WriteLn(ModuleNode.Dump(0));
    Exit;
  End;

If Not SilentBanner Then
  WriteLn(Format('[1/4] Syntax Analysis of "%s": OK', [ExtractFileName(
          SourceFile)]));

// 2. Type Checking and Semantics (Multi-Error Recovery)
TypeChecker := TDelSafeTypeChecker.Create;
Try
  TypeChecker.Freestanding := GlobalFreestanding;
  TypeChecker.TargetBackend := EffectiveTarget;
  TypeChecker.Diagnostics := GlobalLastDiagnostics;
  TypeChecker.SourceFile := GlobalLastSourceFile;
  TypeChecker.SourceText := Source;
  TypeChecker.CheckModule(ModuleNode);
  If Not SilentBanner Then
    If Not GlobalLastDiagnostics.HasErrors Then
      WriteLn('[2/4] Type Checking: OK (0 errors)');

  // 3. Ownership Verification (Borrow Checker)
  BorrowChecker := TDelSafeBorrowChecker.Create(TypeChecker.Symbols);
  Try
    BorrowChecker.Diagnostics := GlobalLastDiagnostics;
    BorrowChecker.SourceFile := GlobalLastSourceFile;
    BorrowChecker.SourceText := Source;
    If Not GlobalLastDiagnostics.IsFull Then
      BorrowChecker.CheckModule(ModuleNode);
    If Not SilentBanner Then
      If Not GlobalLastDiagnostics.HasErrors Then
        WriteLn('[3/4] Ownership Check (Borrow Checker): OK (0 errors)');
  Finally
    BorrowChecker.Free;
  End;

  If GlobalLastDiagnostics.HasErrors Then
    raise EDelSafeDiagnosticBatch.Create(GlobalLastDiagnostics.CombinedMessage);
Finally
  TypeChecker.Free;
End;

If GlobalVerifyContracts Then
Begin
  VerifyOpts := DefaultVerifyOptions;
  VerifyOpts.Solver := GlobalVerifySolver;
  VerifyOpts.EmitSMT := GlobalVerifyEmitSMT;
  VerifyOpts.CheckOverflow := EffectiveOverflowChecks(ReleaseMode, GlobalFreestanding);
  VerifyOpts.TimeoutMs := GlobalVerifyTimeoutMs;
  VerifyOpts.OutputJSON := GlobalVerifyJSON Or SilentBanner;
  If Not VerifyModuleWithSMT(ModuleNode, VerifyOpts, VerifySum) Then
    Halt(1);
End;

If CheckOnly Then
  Begin
    If Not SilentBanner Then
      WriteLn(Format('Check passed in %d ms (0 errors; skipped native codegen & linking).', [GetTickCount64 - CheckStartMs]));
    Exit;
  End;

// 3.25 Shared AST Lowering / Desugaring Pass (before Optimizer & both emitters)
Lowering := TDelSafeLowering.Create;
Try
  Lowering.LowerModule(ModuleNode);
Finally
  Lowering.Free;
End;

// 3.5 AST Optimizations (Constant Folding & Dead Code Elimination)
If RunOptimizer Or ReleaseMode Then
Begin
  Optimizer := TDelSafeOptimizer.Create;
  Try
    If Optimizer.OptimizeModule(ModuleNode) And (Not SilentBanner) Then
    Begin
      WriteLn(Format('      [OPTIMIZER] AST optimized: %d constants folded, %d identities simplified, %d dead branches, and %d unreachable statements eliminated.',
        [Optimizer.Stats.FoldedConstants, Optimizer.Stats.SimplifiedIdentities,
         Optimizer.Stats.EliminatedDeadBranches, Optimizer.Stats.EliminatedUnreachableStmts]));
    End;
  Finally
    Optimizer.Free;
  End;
End;

// 4. Native Dependency Resolution (pkg-config, MSYS2 DLLs, fppkg/OPM, extern c auto-link)
EffIncludes := TStringList.Create;
EffExtraCFlags := TStringList.Create;
EffLibDirs := TStringList.Create;
EffLibs := TStringList.Create;
EffPasUnits := TStringList.Create;
EffPasIncludes := TStringList.Create;
EffDllNames := TStringList.Create;
AutoSysLibs := TStringList.Create;

If Assigned(GlobalIncludePaths) Then
  For I := 0 To GlobalIncludePaths.Count - 1 Do AddUniqueLprStr(EffIncludes, GlobalIncludePaths[I]);
If Assigned(GlobalExtraCFlags) Then
  For I := 0 To GlobalExtraCFlags.Count - 1 Do AddUniqueLprStr(EffExtraCFlags, GlobalExtraCFlags[I]);
If Assigned(GlobalLibDirs) Then
  For I := 0 To GlobalLibDirs.Count - 1 Do AddUniqueLprStr(EffLibDirs, GlobalLibDirs[I]);
If Assigned(GlobalLibs) Then
Begin
  For I := 0 To GlobalLibs.Count - 1 Do
  Begin
    If IsStaticArchivePath(GlobalLibs[I]) Then
    Begin
      SysLibName := ResolveStaticArchivePath(GlobalLibs[I], SourceFile);
      AddUniqueLprStr(EffLibs, SysLibName);
      If ExtractFileDir(SysLibName) <> '' Then
        AddUniqueLprStr(EffLibDirs, ExtractFileDir(SysLibName));
    End
    Else
      AddUniqueLprStr(EffLibs, GlobalLibs[I]);
  End;
End;
If Assigned(GlobalPascalUnitPaths) Then
  For I := 0 To GlobalPascalUnitPaths.Count - 1 Do AddUniqueLprStr(EffPasUnits, GlobalPascalUnitPaths[I]);

For I := 0 To ModuleNode.Functions.Count - 1 Do
Begin
  If TASTFunction(ModuleNode.Functions[I]).IsExtern And
     (TASTFunction(ModuleNode.Functions[I]).ExternAbi = 'c') And
     (TASTFunction(ModuleNode.Functions[I]).ExternLib <> '') Then
    CollectExternOrLinkLib(TASTFunction(ModuleNode.Functions[I]).ExternLib, SourceFile, EffLibs, EffLibDirs, AutoSysLibs);
End;
For I := 0 To ModuleNode.LinkDirectives.Count - 1 Do
  CollectExternOrLinkLib(ModuleNode.LinkDirectives[I], SourceFile, EffLibs, EffLibDirs, AutoSysLibs);

If ((Assigned(GlobalSystemLibs) And (GlobalSystemLibs.Count > 0)) Or
    (Assigned(GlobalPascalPackages) And (GlobalPascalPackages.Count > 0)) Or
    (AutoSysLibs.Count > 0) Or GlobalBundleDlls Or
    ((EffectiveTarget = 'c') And (GlobalSanitizeMode <> ''))) Then
Begin
  TCInfo := DetectToolchain;
  HasTCInfo := True;
  ActiveVcpkgPrefix := ResolveVcpkgPrefix(BaseProjDir, GlobalVcpkgTriplet, TCInfo, ActiveVcpkgTriplet);
  If ActiveVcpkgPrefix = '' Then
  Begin
    SourceDir := ExcludeTrailingPathDelimiter(ExtractFileDir(ExpandFileName(SourceFile)));
    If (SourceDir <> '') And (SourceDir <> BaseProjDir) Then
      ActiveVcpkgPrefix := ResolveVcpkgPrefix(SourceDir, GlobalVcpkgTriplet, TCInfo, ActiveVcpkgTriplet);
  End;
  If (ActiveVcpkgPrefix <> '') And DirectoryExists(ActiveVcpkgPrefix + PathDelim + 'bin') Then
    ActiveVcpkgBinDir := ActiveVcpkgPrefix + PathDelim + 'bin'
  Else
    ActiveVcpkgBinDir := '';
End
Else
Begin
  ActiveVcpkgPrefix := '';
  ActiveVcpkgBinDir := '';
End;

If (EffectiveTarget = 'c') And (GlobalSanitizeMode <> '') Then
Begin
  If Not ProbeSanitizerFlags(EffectiveCComp, GlobalSanitizeMode, TCInfo, EffExtraCFlags, ResolveErr) Then
    raise Exception.Create(ResolveErr);
  If (ResolveErr <> '') And (Not GlobalSanitizeNotePrinted) Then
  Begin
    WriteLn('  [sanitize] Note: ' + ResolveErr);
    GlobalSanitizeNotePrinted := True;
  End;
End;

// Explicit system_libs / --sys-lib (strict pkg-config / vcpkg resolution on native target)
If Assigned(GlobalSystemLibs) Then
Begin
  For I := 0 To GlobalSystemLibs.Count - 1 Do
  Begin
    SysLibName := Trim(GlobalSystemLibs[I]);
    If SysLibName = '' Then Continue;
    If CrossSpec.IsForeign And (CrossSpec.OS <> GetHostOSName) Then
      AddUniqueLprStr(EffLibs, SysLibName)
    Else
    Begin
      If Not ResolvePkgConfigLib(SysLibName, TCInfo, EffIncludes, EffExtraCFlags, EffLibDirs, EffLibs, ResolveErr, ResolveHint, ActiveVcpkgPrefix) Then
        raise Exception.Create(ResolveErr + LineEnding + ResolveHint);
      AddUniqueLprStr(EffDllNames, ResolveSystemLibDllName(SysLibName, TCInfo, ActiveVcpkgPrefix));
    End;
  End;
End;

// Auto-link from extern c "<lib>" and import link "<lib>"
For I := 0 To AutoSysLibs.Count - 1 Do
Begin
  SysLibName := AutoSysLibs[I];
  If CrossSpec.IsForeign And (CrossSpec.OS <> GetHostOSName) Then
    AddUniqueLprStr(EffLibs, SysLibName)
  Else
  Begin
    AddUniqueLprStr(EffDllNames, ResolveSystemLibDllName(SysLibName, TCInfo, ActiveVcpkgPrefix));
    If Not ResolvePkgConfigLib(SysLibName, TCInfo, EffIncludes, EffExtraCFlags, EffLibDirs, EffLibs, ResolveErr, ResolveHint, ActiveVcpkgPrefix) Then
    Begin
      AddUniqueLprStr(EffLibs, SysLibName);
      {$IFDEF MSWINDOWS}
      If TCInfo.MSYS2BinDir <> '' Then
      Begin
        MsysLibDir := ExtractFileDir(ExcludeTrailingPathDelimiter(TCInfo.MSYS2BinDir)) + PathDelim + 'lib';
        If DirectoryExists(MsysLibDir) Then
          AddUniqueLprStr(EffLibDirs, MsysLibDir);
      End;
      {$ENDIF}
      If ActiveVcpkgPrefix <> '' Then
      Begin
        If DirectoryExists(ActiveVcpkgPrefix + PathDelim + 'lib') Then
          AddUniqueLprStr(EffLibDirs, ActiveVcpkgPrefix + PathDelim + 'lib');
        If DirectoryExists(ActiveVcpkgPrefix + PathDelim + 'include') Then
          AddUniqueLprStr(EffIncludes, ActiveVcpkgPrefix + PathDelim + 'include');
      End;
    End;
  End;
End;

// Free Pascal / Lazarus .lpk / Boss / OPM packages
If (EffectiveTarget = 'pascal') And Assigned(GlobalPascalPackages) And (GlobalPascalPackages.Count > 0) Then
Begin
  If Not FindProjectRoot(Dummy, ResolveHint) Then
    Dummy := ExtractFileDir(ExpandFileName(SourceFile));
  If Dummy = '' Then Dummy := GetCurrentDir;
  Dummy := ExcludeTrailingPathDelimiter(Dummy);
  For I := 0 To GlobalPascalPackages.Count - 1 Do
  Begin
    SysLibName := Trim(GlobalPascalPackages[I]);
    If SysLibName = '' Then Continue;
    If Not ResolvePascalPackagePaths(SysLibName, TCInfo, EffPasUnits, ResolveErr, EffPasIncludes, Dummy) Then
      raise Exception.Create(ResolveErr);
  End;
End;

// 5. Code Emission and Executable / Binary Generation
If Not FindProjectRoot(BaseProjDir, Dummy) Then
  BaseProjDir := GetCurrentDir;
BaseProjDir := ExcludeTrailingPathDelimiter(BaseProjDir);

If (EffectiveTarget = 'pascal') Or (EffectiveTarget = 'js') Then
Begin
  If GlobalOutPascalSrcDir <> '' Then
    GenDir := GlobalOutPascalSrcDir
  Else
    GenDir := BaseProjDir + PathDelim + 'generated' + PathDelim + 'pascal';
End
Else
Begin
  If GlobalOutCSrcDir <> '' Then
    GenDir := GlobalOutCSrcDir
  Else
    GenDir := BaseProjDir + PathDelim + 'generated' + PathDelim + 'c';
End;

ForceDirectories(GenDir);
ForceDirectories(ExtractFileDir(FinalExe));

If EffectiveTarget = 'wasm' Then
Begin
  // WebAssembly (.wasm) via Clang
  IntermediateFile := GenDir + PathDelim + ChangeFileExt(ExtractFileName(SourceFile), '.c');
  EmitterC := TDelSafeEmitterC.Create;
  Try
    EmitterC.OverflowChecks := EffectiveOverflowChecks(ReleaseMode, GlobalFreestanding);
    GeneratedCode := EmitterC.Generate(ModuleNode, GlobalFreestanding);
  Finally
    EmitterC.Free;
  End;

  CodeFile := TStringList.Create;
  Try
    CodeFile.Text := GeneratedCode;
    CodeFile.SaveToFile(IntermediateFile);
  Finally
    CodeFile.Free;
  End;

  If Not SilentBanner Then
  Begin
    WriteLn(Format('[4/4] Transpiling to C99 -> "%s"', [ExtractFileName(IntermediateFile)]));
    If ReleaseMode Then
      WriteLn('      Invoking Clang WebAssembly (wasm32) [RELEASE Mode: -O3 -flto]...')
    Else
      WriteLn('      Invoking Clang WebAssembly (wasm32)...');
  End;

  CompileLog := '';
  Success := CompileWithClangWasm(IntermediateFile, FinalExe, CompileLog, ReleaseMode);
  If Success Then
  Begin
    If Incremental Then
      SaveBuildCache(EffCacheRoot, SourceFile, TargetBackendStr, FinalExe, DependencyFiles, FlagsFingerprint);
    If GlobalEmitWasmManifest Then
      SaveWasmManifestToFile(ModuleNode, FinalExe, ChangeFileExt(FinalExe, '.wasm.json'));
    If Not SilentBanner Then
    Begin
      WriteLn('');
      WriteLn('SUCCESS! WebAssembly module (.wasm) generated via Clang:');
      WriteLn('  --> ' + FinalExe);
      If GlobalEmitWasmManifest Then
        WriteLn('  --> ' + ChangeFileExt(FinalExe, '.wasm.json') + ' (Wasm Manifest)');
      If GlobalEmitHtmlWrapper Then
      Begin
        GenerateWasmHtmlWrapper(FinalExe, ChangeFileExt(FinalExe, '.html'));
        WriteLn('  --> ' + ChangeFileExt(FinalExe, '.html') + ' (HTML Runner)');
      End;
    End;
  End
  Else
  Begin
    WriteLn(ErrOutput, 'WebAssembly compilation failed with Clang:');
    WriteLn(ErrOutput, CompileLog);
    Halt(1);
  End;
End
Else If EffectiveTarget = 'js' Then
Begin
  // Web JavaScript (.js) via Pas2JS
  IntermediateFile := GenDir + PathDelim + ChangeFileExt(ExtractFileName(SourceFile), '.pas');
  EmitterPas := TDelSafeEmitterPascal.Create;
  Try
    EmitterPas.OverflowChecks := EffectiveOverflowChecks(ReleaseMode, GlobalFreestanding);
    GeneratedCode := EmitterPas.Generate(ModuleNode, not Assigned(ModuleNode.ProgramBlock));
  Finally
    EmitterPas.Free;
  End;

  CodeFile := TStringList.Create;
  Try
    CodeFile.Text := GeneratedCode;
    CodeFile.SaveToFile(IntermediateFile);
  Finally
    CodeFile.Free;
  End;

  If Not SilentBanner Then
  Begin
    WriteLn(Format('[4/4] Transpiling to Object Pascal -> "%s"', [ExtractFileName(IntermediateFile)]));
    If ReleaseMode Then
      WriteLn('      Invoking Pas2JS [RELEASE Mode: -O1 -Jc]...')
    Else
      WriteLn('      Invoking Pas2JS...');
  End;

  CompileLog := '';
  Success := CompileWithPas2JS(IntermediateFile, FinalExe, CompileLog, ReleaseMode, EffPasUnits);
  If Success Then
  Begin
    If Incremental Then
      SaveBuildCache(EffCacheRoot, SourceFile, TargetBackendStr, FinalExe, DependencyFiles, FlagsFingerprint);
    If Not SilentBanner Then
    Begin
      WriteLn('');
      WriteLn('SUCCESS! JavaScript script (.js) generated via Pas2JS:');
      WriteLn('  --> ' + FinalExe);
      If GlobalEmitHtmlWrapper Then
      Begin
        GenerateJSHtmlWrapper(FinalExe, ChangeFileExt(FinalExe, '.html'));
        WriteLn('  --> ' + ChangeFileExt(FinalExe, '.html') + ' (HTML Runner)');
      End;
    End;
  End
  Else
  Begin
    WriteLn(ErrOutput, 'JavaScript compilation failed with Pas2JS:');
    WriteLn(ErrOutput, CompileLog);
    Halt(1);
  End;
End
Else If EffectiveTarget = 'c' Then
Begin
  // Target C (GCC or Clang)
  IntermediateFile := GenDir + PathDelim + ChangeFileExt(ExtractFileName(SourceFile), '.c');
  EmitterC := TDelSafeEmitterC.Create;
  Try
    EmitterC.OverflowChecks := EffectiveOverflowChecks(ReleaseMode, GlobalFreestanding);
    GeneratedCode := EmitterC.Generate(ModuleNode, GlobalFreestanding, False, GlobalDebugMode And (Not GlobalNoLineDirectives));
  Finally
    EmitterC.Free;
  End;

  CodeFile := TStringList.Create;
  Try
    CodeFile.Text := GeneratedCode;
    CodeFile.SaveToFile(IntermediateFile);
  Finally
    CodeFile.Free;
  End;

  If Not SilentBanner Then
  Begin
    WriteLn(Format('[4/4] Transpiling to C99 -> "%s"', [ExtractFileName(IntermediateFile)]));
    If CrossSpec.UseCross Then
      WriteLn(Format('      Cross-compiling for target "%s" (driver=%s)...', [CrossSpec.Triple, CrossSpec.CrossTool]))
    Else If EffectiveCComp = 'clang' Then
    Begin
      If GlobalDebugMode And ReleaseMode Then
        WriteLn('      Invoking Clang [DEBUG+OPT Mode: -O2 -g]...')
      Else If GlobalDebugMode Then
        WriteLn('      Invoking Clang [DEBUG Mode: -O0 -g]...')
      Else If ReleaseMode Then
        WriteLn('      Invoking Clang [RELEASE Mode: -O3 -flto -s]...')
      Else
        WriteLn('      Invoking Clang...');
    End
    Else
    Begin
      If GlobalDebugMode And ReleaseMode Then
        WriteLn('      Invoking GCC [DEBUG+OPT Mode: -O2 -g]...')
      Else If GlobalDebugMode Then
        WriteLn('      Invoking GCC [DEBUG Mode: -O0 -g]...')
      Else If ReleaseMode Then
        WriteLn('      Invoking GCC [RELEASE Mode: -O3 -flto -s]...')
      Else
        WriteLn('      Invoking GCC...');
    End;
  End;

  CompileLog := '';
  If CrossSpec.UseCross Then
    Success := CompileWithCrossC(CrossSpec, IntermediateFile, FinalExe, CompileLog, ReleaseMode, EffIncludes, GlobalCSources, EffLibDirs, EffLibs, EffExtraCFlags, GlobalDebugMode, GlobalFreestanding)
  Else If EffectiveCComp = 'clang' Then
    Success := CompileWithClang(IntermediateFile, FinalExe, CompileLog, ReleaseMode, EffIncludes, GlobalCSources, EffLibDirs, EffLibs, EffExtraCFlags, GlobalDebugMode)
  Else
    Success := CompileWithGCC(IntermediateFile, FinalExe, CompileLog, ReleaseMode, EffIncludes, GlobalCSources, EffLibDirs, EffLibs, EffExtraCFlags, GlobalDebugMode);

  If Success Then
  Begin
    CopySharedLibraries(BaseProjDir, FinalExe, GlobalSharedLibs);
    If GlobalBundleDlls And HasTCInfo And (CrossSpec.OS = 'windows') And (Not AsLibrary) And (Not GlobalOptionSharedLib) Then
      BundleMSYS2Dlls(FinalExe, TCInfo, SilentBanner, EffDllNames, ActiveVcpkgBinDir);
    If Incremental Then
      SaveBuildCache(EffCacheRoot, SourceFile, TargetBackendStr, FinalExe, DependencyFiles, FlagsFingerprint);
    If EmitHeader Or GlobalEmitHeader Or AsLibrary Or GlobalOptionSharedLib Then
    Begin
      SaveCHeaderToFile(ModuleNode, ChangeFileExt(FinalExe, '.h'));
      If Not SilentBanner Then
        WriteLn('  --> ' + ChangeFileExt(FinalExe, '.h') + ' (C Header)');
    End;
    If Not SilentBanner Then
    Begin
      WriteLn('');
      If AsLibrary Or GlobalOptionSharedLib Or (LowerCase(ExtractFileExt(FinalExe)) = '.dll') Or (LowerCase(ExtractFileExt(FinalExe)) = '.so') Or (LowerCase(ExtractFileExt(FinalExe)) = '.dylib') Then
      Begin
        If EffectiveCComp = 'clang' Then
          WriteLn('SUCCESS! Native Shared Library generated via Clang:')
        Else
          WriteLn('SUCCESS! Native Shared Library generated via GCC:');
      End
      Else If EffectiveCComp = 'clang' Then
        WriteLn('SUCCESS! Native executable generated via Clang:')
      Else
        WriteLn('SUCCESS! Native executable generated via GCC:');
      WriteLn('  --> ' + FinalExe);
    End;
  End
  Else
  Begin
    If EffectiveCComp = 'clang' Then
      WriteLn(ErrOutput, 'Compilation failed with Clang:')
    Else
      WriteLn(ErrOutput, 'Compilation failed with GCC:');
    WriteLn(ErrOutput, CompileLog);
    Halt(1);
  End;
End
Else
Begin
  // Target Pascal (Free Pascal / FPC)
  IntermediateFile := GenDir + PathDelim + ChangeFileExt(ExtractFileName(SourceFile), '.pas');
  EmitterPas := TDelSafeEmitterPascal.Create;
  Try
    EmitterPas.OverflowChecks := EffectiveOverflowChecks(ReleaseMode, GlobalFreestanding);
    GeneratedCode := EmitterPas.Generate(ModuleNode, GlobalAsUnit, AsLibrary Or GlobalOptionSharedLib, GlobalSharedRuntime, GlobalFreestanding);
  Finally
    EmitterPas.Free;
  End;
  If GlobalAsUnit And GlobalSharedRuntime Then
    WriteRuntimeUnitIfNeeded(GenDir, SilentBanner);

  CodeFile := TStringList.Create;
  Try
    CodeFile.Text := GeneratedCode;
    CodeFile.SaveToFile(IntermediateFile);
  Finally
    CodeFile.Free;
  End;

  If Not SilentBanner Then
  Begin
    WriteLn(Format('[4/4] Transpiling to Object Pascal -> "%s"', [ExtractFileName(IntermediateFile)]));
    If GlobalDebugMode And ReleaseMode Then
      WriteLn('      Invoking Free Pascal (fpc) [DEBUG+OPT Mode: -O2 -gw -gl]...')
    Else If GlobalDebugMode Then
      WriteLn('      Invoking Free Pascal (fpc) [DEBUG Mode: -O- -gw -gl]...')
    Else If ReleaseMode Then
      WriteLn('      Invoking Free Pascal (fpc) [RELEASE Mode: -O3 -XX -Xs]...')
    Else
      WriteLn('      Invoking Free Pascal (fpc)...');
  End;

  CompileLog := '';
  Success := CompileWithFPC(IntermediateFile, FinalExe, CompileLog, ReleaseMode, EffPasUnits, EffLibDirs, GlobalOutPascalUnitDir, GlobalAsUnit, GlobalDebugMode, EffPasIncludes, CrossSpec.OS, CrossSpec.Arch);
  If Success Then
  Begin
    If GlobalAsUnit Then
    Begin
      If Not SilentBanner Then
      Begin
        WriteLn('');
        WriteLn('SUCCESS! Object Pascal Unit compiled successfully:');
        If GlobalOutPascalUnitDir <> '' Then
          WriteLn('  --> Units directory (.ppu/.o): ' + GlobalOutPascalUnitDir)
        Else
          WriteLn('  --> ' + IntermediateFile);
      End;
    End
    Else
    Begin
      CopySharedLibraries(BaseProjDir, FinalExe, GlobalSharedLibs);
      If GlobalBundleDlls And HasTCInfo And (CrossSpec.OS = 'windows') And (Not AsLibrary) And (Not GlobalOptionSharedLib) Then
        BundleMSYS2Dlls(FinalExe, TCInfo, SilentBanner, EffDllNames, ActiveVcpkgBinDir);
      If Incremental Then
        SaveBuildCache(EffCacheRoot, SourceFile, TargetBackendStr, FinalExe, DependencyFiles, FlagsFingerprint);
      If EmitHeader Or GlobalEmitHeader Or AsLibrary Or GlobalOptionSharedLib Then
      Begin
        SaveCHeaderToFile(ModuleNode, ChangeFileExt(FinalExe, '.h'));
        If Not SilentBanner Then
          WriteLn('  --> ' + ChangeFileExt(FinalExe, '.h') + ' (C Header)');
      End;
      If Not SilentBanner Then
      Begin
        WriteLn('');
        If AsLibrary Or GlobalOptionSharedLib Or (LowerCase(ExtractFileExt(FinalExe)) = '.dll') Or (LowerCase(ExtractFileExt(FinalExe)) = '.so') Or (LowerCase(ExtractFileExt(FinalExe)) = '.dylib') Then
          WriteLn('SUCCESS! Native Shared Library generated via Free Pascal:')
        Else
          WriteLn('SUCCESS! Native executable generated:');
        WriteLn('  --> ' + FinalExe);
      End;
    End;
  End
  Else
  Begin
    WriteLn(ErrOutput, 'Compilation failed with FPC:');
    WriteLn(ErrOutput, CompileLog);
    If CrossSpec.IsForeign Then
      WriteLn(ErrOutput, Format('Hint: FPC cannot cross-compile to "%s" without a matching FPC cross-compiler & RTL. Use "--target=c" (auto-enabled when "--target=pascal" is omitted) with zig cc, Clang --sysroot=..., or --cross-tool=docker.', [CrossSpec.Triple]));
    Halt(1);
  End;
End;

Finally
  If Assigned(AutoSysLibs) Then AutoSysLibs.Free;
  If Assigned(EffDllNames) Then EffDllNames.Free;
  If Assigned(EffPasIncludes) Then EffPasIncludes.Free;
  If Assigned(EffPasUnits) Then EffPasUnits.Free;
  If Assigned(EffLibs) Then EffLibs.Free;
  If Assigned(EffLibDirs) Then EffLibDirs.Free;
  If Assigned(EffExtraCFlags) Then EffExtraCFlags.Free;
  If Assigned(EffIncludes) Then EffIncludes.Free;
  If Assigned(DependencyFiles) Then DependencyFiles.Free;
  If Assigned(ModuleNode) Then ModuleNode.Free;
  Parser.Free;
  Lexer.Free;
End;
End;

Procedure CompileFile(Const SourceFile: String; TargetPascal: Boolean; CheckOnly
                      , DumpASTOnly: Boolean; Const OutputExeName: String;
                      SilentBanner: Boolean; Incremental: Boolean = False;
                      ForceRebuild: Boolean = False; ReleaseMode: Boolean = False;
                      RunOptimizer: Boolean = False; AsLibrary: Boolean = False;
                      EmitHeader: Boolean = False);
Begin
  If TargetPascal Then
    CompileFile(SourceFile, 'pascal', CheckOnly, DumpASTOnly, OutputExeName, SilentBanner, Incremental, ForceRebuild, ReleaseMode, RunOptimizer, '', '', AsLibrary, EmitHeader)
  Else
    CompileFile(SourceFile, 'c', CheckOnly, DumpASTOnly, OutputExeName, SilentBanner, Incremental, ForceRebuild, ReleaseMode, RunOptimizer, '', '', AsLibrary, EmitHeader);
End;

Procedure EmitFile(Const SourceFile: String; TargetPascal: Boolean; Const CustomOutput: String;
                   Const CustomOutDir: String; AsUnit: Boolean; ToStdout: Boolean; Silent: Boolean;
                   SharedRuntime: Boolean = False; Freestanding: Boolean = False;
                   PascalHelpers: Boolean = False; EmitLpk: Boolean = False; Const PkgName: String = '';
                   EmitSectionsAsm: Boolean = False);
Var 
  Source: string;
  Lexer: TDelSafeLexer;
  Parser: TDelSafeParser;
  TypeChecker: TDelSafeTypeChecker;
  BorrowChecker: TDelSafeBorrowChecker;
  Lowering: TDelSafeLowering;
  ModuleNode: TASTModule;
  BaseProjDir, Dummy, TargetDir, FinalTargetFile, FinalHeaderFile, LpkPath, LpkPkgName: string;
  GeneratedCode, HeaderCode, SectionsAsmCode, FinalSectionsAsmFile: string;
  EmitterPas: TDelSafeEmitterPascal;
  EmitterC: TDelSafeEmitterC;
  CodeFile, LpkUnits: TStringList;
  Visited: TStringList;
  FileBase, CleanBase, CleanMod, TargetExt, FinalBaseName, CrossErr: string;
  P, J: Integer;
  CrossSpec: TCrossTargetSpec;
  VerifyOpts: TVerifyOptions;
  VerifySum: TVerifySummary;
Begin
  If EmitLpk And TargetPascal Then
  Begin
    AsUnit := True;
    SharedRuntime := True;
  End;
  If Not ResolveCrossTargetSpec(GlobalTargetOS, GlobalTargetArch, GlobalTargetTriple,
                                GlobalTargetLibc, GlobalSysroot, GlobalCrossTool,
                                GlobalStaticLink, GlobalDockerImage, CrossSpec, CrossErr) Then
    raise Exception.Create(CrossErr);
  ModuleNode := nil;
  Source := LoadFileContent(SourceFile);
  If GlobalSourceFileDisplay <> '' Then
    ResetLastDiagnostics(GlobalSourceFileDisplay, Source)
  Else
    ResetLastDiagnostics(SourceFile, Source);
  Lexer := TDelSafeLexer.Create(Source, 1 + GlobalLineOffset);
  Parser := TDelSafeParser.Create(Lexer);
  Try
    ModuleNode := Parser.ParseModule;
    If GlobalSourceFileDisplay <> '' Then
      ModuleNode.SourceFile := ExpandFileName(GlobalSourceFileDisplay)
    Else
      ModuleNode.SourceFile := ExpandFileName(SourceFile);
    TargetExt := 'pascal';
    if not TargetPascal then TargetExt := 'c';
    ApplyCfgToModule(ModuleNode, CrossSpec.OS, TargetExt, False, Freestanding, CrossSpec.Arch);

    FileBase := ChangeFileExt(ExtractFileName(SourceFile), '');
    CleanBase := FileBase;
    P := 1;
    While (P <= Length(CleanBase)) And (CleanBase[P] In ['0'..'9', '_']) Do
      Inc(P);
    If P <= Length(CleanBase) Then
      CleanBase := Copy(CleanBase, P, Length(CleanBase));
    CleanBase := StringReplace(CleanBase, '_', '', [rfReplaceAll]);
    CleanMod := StringReplace(ModuleNode.Name, '_', '', [rfReplaceAll]);

    If (GlobalSourceFileDisplay = '') And
       (Not SameText(FileBase, ModuleNode.Name)) And
       (Not SameText(CleanBase, CleanMod)) Then
      raise Exception.CreateFmt(
        '[Module Error E0005 at %s]: Declared module name "%s" differs from file name "%s.dels". In DelSafe, the module name must match the file name.',
        [ExtractFileName(SourceFile), ModuleNode.Name, FileBase]);

    Visited := TStringList.Create;
    Try
      ResolveModuleImports(ModuleNode, ExtractFilePath(ExpandFileName(SourceFile)), Visited, nil, AsUnit And Freestanding,
                           CrossSpec.OS, TargetExt, CrossSpec.Arch);
    Finally
      Visited.Free;
    End;

    If AsUnit And ModuleNode.HasExplicitPub Then
    Begin
      For J := 0 To ModuleNode.Constants.Count - 1 Do
        If Not ModuleNode.Constants[J].HasExplicitVis Then ModuleNode.Constants[J].IsPublic := False;
      For J := 0 To ModuleNode.ModuleVars.Count - 1 Do
        If Not ModuleNode.ModuleVars[J].HasExplicitVis Then ModuleNode.ModuleVars[J].IsPublic := False;
      For J := 0 To ModuleNode.Types.Count - 1 Do
        If Not ModuleNode.Types[J].HasExplicitVis Then ModuleNode.Types[J].IsPublic := False;
      For J := 0 To ModuleNode.Traits.Count - 1 Do
        If Not ModuleNode.Traits[J].HasExplicitVis Then ModuleNode.Traits[J].IsPublic := False;
      For J := 0 To ModuleNode.Functions.Count - 1 Do
        If Not ModuleNode.Functions[J].HasExplicitVis Then ModuleNode.Functions[J].IsPublic := False;
      For J := 0 To ModuleNode.ExternClasses.Count - 1 Do
        If Not ModuleNode.ExternClasses[J].HasExplicitVis Then ModuleNode.ExternClasses[J].IsPublic := False;
    End;

    TypeChecker := TDelSafeTypeChecker.Create;
    Try
      TypeChecker.Freestanding := Freestanding;
      TypeChecker.TargetBackend := TargetExt;
      TypeChecker.Diagnostics := GlobalLastDiagnostics;
      TypeChecker.SourceFile := GlobalLastSourceFile;
      TypeChecker.SourceText := Source;
      TypeChecker.CheckModule(ModuleNode);
      BorrowChecker := TDelSafeBorrowChecker.Create(TypeChecker.Symbols);
      Try
        BorrowChecker.Diagnostics := GlobalLastDiagnostics;
        BorrowChecker.SourceFile := GlobalLastSourceFile;
        BorrowChecker.SourceText := Source;
        If Not GlobalLastDiagnostics.IsFull Then
          BorrowChecker.CheckModule(ModuleNode);
      Finally
        BorrowChecker.Free;
      End;
      If GlobalLastDiagnostics.HasErrors Then
        raise EDelSafeDiagnosticBatch.Create(GlobalLastDiagnostics.CombinedMessage);
    Finally
      TypeChecker.Free;
    End;

    Lowering := TDelSafeLowering.Create;
    Try
      Lowering.LowerModule(ModuleNode);
    Finally
      Lowering.Free;
    End;

    HeaderCode := '';
    SectionsAsmCode := '';
    If TargetPascal Then
    Begin
      EmitterPas := TDelSafeEmitterPascal.Create;
      Try
        EmitterPas.OverflowChecks := EffectiveOverflowChecks(False, Freestanding);
        EmitterPas.EmitSectionsAsm := EmitSectionsAsm;
        GeneratedCode := EmitterPas.Generate(ModuleNode, AsUnit, False, SharedRuntime, Freestanding, PascalHelpers);
        If EmitSectionsAsm And (Not ToStdout) Then
          SectionsAsmCode := EmitterPas.GetSectionsAsm;
      Finally
        EmitterPas.Free;
      End;
    End
    Else
    Begin
      EmitterC := TDelSafeEmitterC.Create;
      Try
        EmitterC.OverflowChecks := EffectiveOverflowChecks(False, Freestanding);
        GeneratedCode := EmitterC.Generate(ModuleNode, Freestanding, AsUnit, GlobalDebugMode And (Not GlobalNoLineDirectives));
        If AsUnit And Freestanding And (Not ToStdout) Then
          HeaderCode := EmitterC.GenerateHeader(ModuleNode, Freestanding);
      Finally
        EmitterC.Free;
      End;
    End;

    If ToStdout Then
    Begin
      Write(GeneratedCode);
      Exit;
    End;

    If TargetPascal Then
    Begin
      If AsUnit Then
        FinalBaseName := ModuleNode.Name
      Else
        FinalBaseName := ExtractFileName(SourceFile);
      TargetExt := '.pas';
    End
    Else
    Begin
      If AsUnit Then
        FinalBaseName := ModuleNode.Name
      Else
        FinalBaseName := ExtractFileName(SourceFile);
      TargetExt := '.c';
    End;

    If CustomOutput <> '' Then
      FinalTargetFile := CustomOutput
    Else If CustomOutDir <> '' Then
    Begin
      TargetDir := ExcludeTrailingPathDelimiter(CustomOutDir);
      ForceDirectories(TargetDir);
      FinalTargetFile := TargetDir + PathDelim + ChangeFileExt(FinalBaseName, TargetExt);
    End
    Else
    Begin
      If Not FindProjectRoot(BaseProjDir, Dummy) Then
        BaseProjDir := GetCurrentDir;
      BaseProjDir := ExcludeTrailingPathDelimiter(BaseProjDir);

      If TargetPascal Then
        TargetDir := BaseProjDir + PathDelim + 'generated' + PathDelim + 'pascal'
      Else
        TargetDir := BaseProjDir + PathDelim + 'generated' + PathDelim + 'c';

      ForceDirectories(TargetDir);
      FinalTargetFile := TargetDir + PathDelim + ChangeFileExt(FinalBaseName, TargetExt);
    End;

    ForceDirectories(ExtractFileDir(FinalTargetFile));
    CodeFile := TStringList.Create;
    Try
      CodeFile.Text := GeneratedCode;
      CodeFile.SaveToFile(FinalTargetFile);
      If (Not TargetPascal) And AsUnit And Freestanding And (HeaderCode <> '') Then
      Begin
        FinalHeaderFile := ChangeFileExt(FinalTargetFile, '.h');
        CodeFile.Text := HeaderCode;
        CodeFile.SaveToFile(FinalHeaderFile);
      End;
      If TargetPascal And EmitSectionsAsm And (SectionsAsmCode <> '') Then
      Begin
        FinalSectionsAsmFile := ExtractFileDir(FinalTargetFile) + PathDelim + ModuleNode.Name + '_sections.s';
        CodeFile.Text := SectionsAsmCode;
        CodeFile.SaveToFile(FinalSectionsAsmFile);
        If Not Silent Then
          WriteLn('  --> Companion sections assembly generated: ', FinalSectionsAsmFile);
      End;
    Finally
      CodeFile.Free;
    End;

    If TargetPascal And AsUnit And SharedRuntime Then
      WriteRuntimeUnitIfNeeded(ExtractFileDir(FinalTargetFile), Silent);

    If TargetPascal And EmitLpk Then
    Begin
      LpkPkgName := Trim(PkgName);
      If LpkPkgName = '' Then LpkPkgName := ModuleNode.Name;
      LpkUnits := TStringList.Create;
      CodeFile := TStringList.Create;
      Try
        LpkUnits.Add('uDelSafeRuntime.pas');
        LpkUnits.Add(ExtractFileName(FinalTargetFile));
        CodeFile.Text := TDelSafeEmitterPascal.GenerateLazarusPackageLpk(LpkPkgName, LpkUnits);
        LpkPath := ExtractFileDir(FinalTargetFile) + PathDelim + LpkPkgName + '.lpk';
        CodeFile.SaveToFile(LpkPath);
      Finally
        CodeFile.Free;
        LpkUnits.Free;
      End;
    End;

    If Not Silent Then
    Begin
      WriteLn(Format('[1/3] Syntax Analysis of "%s": OK', [ExtractFileName(SourceFile)]));
      WriteLn('[2/3] Type and Ownership Check: OK');
      If TargetPascal Then
      Begin
        If AsUnit Then
          WriteLn('[3/3] Object Pascal Unit (BlaiseVue) emitted successfully:')
        Else
          WriteLn('[3/3] Object Pascal code emitted successfully:');
      End
      Else
        WriteLn('[3/3] C99 code emitted successfully:');
      WriteLn('  --> ' + FinalTargetFile);
    End;
  Finally
    ModuleNode.Free;
    Parser.Free;
    Lexer.Free;
  End;
End;

Procedure WatchEmitFile(Const SourceFile: String; TargetPascal: Boolean; Const CustomOutput: String;
                        Const CustomOutDir: String; AsUnit: Boolean; Silent: Boolean);
Var
  LastAge, NewAge: LongInt;
  TimeStr: string;
Begin
  WriteLn('========================================================');
  WriteLn('  DelSafe File Watcher (Hot-Reload / BlaiseVue Ready)    ');
  WriteLn('========================================================');
  WriteLn(Format('Watching for changes in: "%s"', [SourceFile]));
  WriteLn('Press Ctrl+C to stop.');
  WriteLn('');

  // 1. Initial execution
  Try
    EmitFile(SourceFile, TargetPascal, CustomOutput, CustomOutDir, AsUnit, False, Silent);
  Except
    on E: Exception Do
      WriteLn(ErrOutput, 'Initial compilation error: ', E.Message);
  End;

  LastAge := FileAge(SourceFile);
  While True Do
  Begin
    Sleep(250);
    NewAge := FileAge(SourceFile);
    If (NewAge <> -1) And (NewAge <> LastAge) Then
    Begin
      LastAge := NewAge;
      DateTimeToString(TimeStr, 'hh:nn:ss', Now);
      WriteLn(Format('[%s] [WATCH] Change detected in "%s"...', [TimeStr, ExtractFileName(SourceFile)]));
      Try
        EmitFile(SourceFile, TargetPascal, CustomOutput, CustomOutDir, AsUnit, False, Silent);
        WriteLn('      [OK] File regenerated successfully!');
      Except
        on E: Exception Do
          WriteLn(ErrOutput, Format('      [ERROR] %s', [E.Message]));
      End;
      WriteLn('');
    End;
  End;
End;

Function NormalizeTestRelPath(Const S: String): string;
Begin
  Result := StringReplace(S, '\', '/', [rfReplaceAll]);
End;

Function EndsWithLower(Const S, Suffix: String): Boolean;
Var
  LS, LSuf: string;
Begin
  LS := LowerCase(S);
  LSuf := LowerCase(Suffix);
  If Length(LS) < Length(LSuf) Then
    Exit(False);
  Result := Copy(LS, Length(LS) - Length(LSuf) + 1, Length(LSuf)) = LSuf;
End;

Function IsExcludedTestDir(Const DirName: String): Boolean;
Var
  LowName: string;
Begin
  LowName := LowerCase(DirName);
  Result := (LowName = '.') Or (LowName = '..') Or
            (LowName = 'fixtures') Or (LowName = 'fuzz') Or (LowName = 'lib') Or
            (LowName = 'tooling') Or (LowName = 'bin') Or
            (LowName = 'generated') Or (LowName = '.delsafe') Or
            (LowName = 'docs') Or (LowName = 'benches') Or
            (LowName = '.git');
End;

Function IsMatchingTestFile(Const FileName: String; AtTestsRoot: Boolean): Boolean;
Var
  LowName: string;
Begin
  LowName := LowerCase(FileName);
  If Not EndsWithLower(LowName, '.dels') Then
    Exit(False);
  Result := EndsWithLower(LowName, '_test.dels') Or
            EndsWithLower(LowName, '_fail.dels') Or
            (AtTestsRoot And (Pos('test', LowName) > 0));
End;

Procedure CollectTestFiles(Const RootDir, CurrentDir, FilterLower: String;
                           AtRoot: Boolean; OutFiles: TStringList);
Var
  SearchRec: TSearchRec;
  FullPath, RelPath: string;
Begin
  // Collect matching test files in the current directory
  If FindFirst(IncludeTrailingPathDelimiter(CurrentDir) + '*.dels', faAnyFile, SearchRec) = 0 Then
  Begin
    Try
      Repeat
        If (SearchRec.Attr And faDirectory) = 0 Then
        Begin
          If IsMatchingTestFile(SearchRec.Name, AtRoot) Then
          Begin
            FullPath := IncludeTrailingPathDelimiter(CurrentDir) + SearchRec.Name;
            If Length(FullPath) > Length(IncludeTrailingPathDelimiter(RootDir)) Then
              RelPath := Copy(FullPath, Length(IncludeTrailingPathDelimiter(RootDir)) + 1, Length(FullPath))
            Else
              RelPath := SearchRec.Name;
            RelPath := NormalizeTestRelPath(RelPath);
            If (FilterLower = '') Or (Pos(FilterLower, LowerCase(RelPath)) > 0) Then
              OutFiles.Add(FullPath);
          End;
        End;
      Until FindNext(SearchRec) <> 0;
    Finally
      FindClose(SearchRec);
    End;
  End;

  // Recurse into non-excluded subdirectories
  If FindFirst(IncludeTrailingPathDelimiter(CurrentDir) + '*', faDirectory, SearchRec) = 0 Then
  Begin
    Try
      Repeat
        If ((SearchRec.Attr And faDirectory) <> 0) And (Not IsExcludedTestDir(SearchRec.Name)) Then
          CollectTestFiles(RootDir, IncludeTrailingPathDelimiter(CurrentDir) + SearchRec.Name,
                           FilterLower, False, OutFiles);
      Until FindNext(SearchRec) <> 0;
    Finally
      FindClose(SearchRec);
    End;
  End;
End;

Procedure ExtractExpectedErrors(Const FilePath: String; Expected: TStringList);
Var
  Lines: TStringList;
  I: Integer;
  Trimmed, Sub: string;
Begin
  Lines := TStringList.Create;
  Try
    Lines.LoadFromFile(FilePath);
    For I := 0 To Lines.Count - 1 Do
    Begin
      Trimmed := Trim(Lines[I]);
      If LowerCase(Copy(Trimmed, 1, 16)) = '// expect-error:' Then
      Begin
        Sub := Trim(Copy(Trimmed, 17, Length(Trimmed)));
        If Sub <> '' Then
          Expected.Add(Sub);
      End;
    End;
  Finally
    Lines.Free;
  End;
End;

Function TryMatchDirective(Const TrimmedLine, Prefix: String; Out Value: String): Boolean;
Begin
  Result := LowerCase(Copy(TrimmedLine, 1, Length(Prefix))) = Prefix;
  If Result Then
    Value := Trim(Copy(TrimmedLine, Length(Prefix) + 1, Length(TrimmedLine)));
End;

Procedure ExtractTestDirectives(Const FilePath: String; Out TargetFilter: String;
                                  Expected, ExpectedEmitPas, ForbiddenEmitPas,
                                  ExpectedEmitC, ForbiddenEmitC,
                                  ExpectedHdrC, ForbiddenHdrC: TStringList);
Var
  Lines: TStringList;
  I: Integer;
  Trimmed, Val: string;
Begin
  TargetFilter := '';
  Lines := TStringList.Create;
  Try
    Lines.LoadFromFile(FilePath);
    For I := 0 To Lines.Count - 1 Do
    Begin
      Trimmed := Trim(Lines[I]);
      If TryMatchDirective(Trimmed, '// target:', Val) And (Val <> '') Then
        TargetFilter := LowerCase(Val)
      Else If TryMatchDirective(Trimmed, '// expect-error:', Val) And (Val <> '') Then
        Expected.Add(Val)
      Else If TryMatchDirective(Trimmed, '// expect-emit-pascal:', Val) And (Val <> '') Then
        ExpectedEmitPas.Add(Val)
      Else If TryMatchDirective(Trimmed, '// forbid-emit-pascal:', Val) And (Val <> '') Then
        ForbiddenEmitPas.Add(Val)
      Else If TryMatchDirective(Trimmed, '// expect-emit-c:', Val) And (Val <> '') Then
        ExpectedEmitC.Add(Val)
      Else If TryMatchDirective(Trimmed, '// forbid-emit-c:', Val) And (Val <> '') Then
        ForbiddenEmitC.Add(Val)
      Else If TryMatchDirective(Trimmed, '// expect-header-c:', Val) And (Val <> '') Then
        ExpectedHdrC.Add(Val)
      Else If TryMatchDirective(Trimmed, '// forbid-header-c:', Val) And (Val <> '') Then
        ForbiddenHdrC.Add(Val);
    End;
  Finally
    Lines.Free;
  End;
End;

Function CheckEmitContains(Const Haystack, KindLabel: String; Needles: TStringList;
                           MustContain: Boolean; Out FailureReason: String): Boolean;
Var
  K: Integer;
  Found: Boolean;
Begin
  Result := True;
  FailureReason := '';
  For K := 0 To Needles.Count - 1 Do
  Begin
    Found := Pos(Needles[K], Haystack) > 0;
    If MustContain And (Not Found) Then
    Begin
      FailureReason := Format('Missing %s substring "%s"', [KindLabel, Needles[K]]);
      Exit(False);
    End;
    If (Not MustContain) And Found Then
    Begin
      FailureReason := Format('Forbidden %s substring "%s" was emitted', [KindLabel, Needles[K]]);
      Exit(False);
    End;
  End;
End;

Procedure EmitFreestandingUnitToMemory(Const SourceFile: String; TargetPascal: Boolean;
                                       Out OutBody, OutHeader: String);
Var
  Source, TargetExt, FileBase, CleanBase, CleanMod: string;
  Lexer: TDelSafeLexer;
  Parser: TDelSafeParser;
  TypeChecker: TDelSafeTypeChecker;
  BorrowChecker: TDelSafeBorrowChecker;
  Lowering: TDelSafeLowering;
  ModuleNode: TASTModule;
  EmitterPas: TDelSafeEmitterPascal;
  EmitterC: TDelSafeEmitterC;
  Visited: TStringList;
  P: Integer;
Begin
  OutBody := '';
  OutHeader := '';
  ModuleNode := nil;
  Source := LoadFileContent(SourceFile);
  If GlobalSourceFileDisplay <> '' Then
    ResetLastDiagnostics(GlobalSourceFileDisplay, Source)
  Else
    ResetLastDiagnostics(SourceFile, Source);
  Lexer := TDelSafeLexer.Create(Source, 1 + GlobalLineOffset);
  Parser := TDelSafeParser.Create(Lexer);
  Try
    ModuleNode := Parser.ParseModule;
    If GlobalSourceFileDisplay <> '' Then
      ModuleNode.SourceFile := ExpandFileName(GlobalSourceFileDisplay)
    Else
      ModuleNode.SourceFile := ExpandFileName(SourceFile);
    TargetExt := 'pascal';
    If Not TargetPascal Then
      TargetExt := 'c';
    ApplyCfgToModule(ModuleNode, GetCurrentOSName, TargetExt, False, True);

    FileBase := ChangeFileExt(ExtractFileName(SourceFile), '');
    CleanBase := FileBase;
    P := 1;
    While (P <= Length(CleanBase)) And (CleanBase[P] In ['0'..'9', '_']) Do
      Inc(P);
    If P <= Length(CleanBase) Then
      CleanBase := Copy(CleanBase, P, Length(CleanBase));
    CleanBase := StringReplace(CleanBase, '_', '', [rfReplaceAll]);
    CleanMod := StringReplace(ModuleNode.Name, '_', '', [rfReplaceAll]);

    If (GlobalSourceFileDisplay = '') And
       (Not SameText(FileBase, ModuleNode.Name)) And
       (Not SameText(CleanBase, CleanMod)) Then
      raise Exception.CreateFmt(
        '[Module Error E0005 at %s]: Declared module name "%s" differs from file name "%s.dels". In DelSafe, the module name must match the file name.',
        [ExtractFileName(SourceFile), ModuleNode.Name, FileBase]);

    Visited := TStringList.Create;
    Try
      ResolveModuleImports(ModuleNode, ExtractFilePath(ExpandFileName(SourceFile)), Visited, nil, True);
    Finally
      Visited.Free;
    End;

    TypeChecker := TDelSafeTypeChecker.Create;
    Try
      TypeChecker.Freestanding := True;
      TypeChecker.CheckModule(ModuleNode);
      BorrowChecker := TDelSafeBorrowChecker.Create(TypeChecker.Symbols);
      Try
        BorrowChecker.CheckModule(ModuleNode);
      Finally
        BorrowChecker.Free;
      End;
    Finally
      TypeChecker.Free;
    End;

    Lowering := TDelSafeLowering.Create;
    Try
      Lowering.LowerModule(ModuleNode);
    Finally
      Lowering.Free;
    End;

    If TargetPascal Then
    Begin
      EmitterPas := TDelSafeEmitterPascal.Create;
      Try
        EmitterPas.OverflowChecks := EffectiveOverflowChecks(False, True);
        OutBody := EmitterPas.Generate(ModuleNode, True, False, False, True);
      Finally
        EmitterPas.Free;
      End;
    End
    Else
    Begin
      EmitterC := TDelSafeEmitterC.Create;
      Try
        EmitterC.OverflowChecks := EffectiveOverflowChecks(False, True);
        OutBody := EmitterC.Generate(ModuleNode, True, True);
        OutHeader := EmitterC.GenerateHeader(ModuleNode, True);
      Finally
        EmitterC.Free;
      End;
    End;
  Finally
    ModuleNode.Free;
    Parser.Free;
    Lexer.Free;
  End;
End;

Procedure SetupProjectTestEnvironment(Out BaseDir, TestsDir: String);
Var
  ProjConfig: TDelSafeProjectConfig;
  I: Integer;
Begin
  InitGlobalPaths;
  If LoadProjectConfig(ProjConfig) Then
  Begin
    RestoreProjectDependencies(ProjConfig);
    BaseDir := ProjConfig.RootDir;
    If DirectoryExists(ProjConfig.RootDir + PathDelim + 'src') And
       (GlobalIncludePaths.IndexOf(ExpandFileName(ProjConfig.RootDir + PathDelim + 'src')) < 0) Then
      GlobalIncludePaths.Add(ExpandFileName(ProjConfig.RootDir + PathDelim + 'src'));
    If GlobalIncludePaths.IndexOf(ExpandFileName(ProjConfig.RootDir)) < 0 Then
      GlobalIncludePaths.Add(ExpandFileName(ProjConfig.RootDir));
    For I := 0 To High(ProjConfig.PathsDelSafe) Do
      If ProjConfig.PathsDelSafe[I] <> '' Then
        GlobalIncludePaths.Add(ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.PathsDelSafe[I]));
    For I := 0 To High(ProjConfig.PathsCIncludes) Do
      If ProjConfig.PathsCIncludes[I] <> '' Then
        GlobalIncludePaths.Add(ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.PathsCIncludes[I]));
    For I := 0 To High(ProjConfig.PathsCSources) Do
      If ProjConfig.PathsCSources[I] <> '' Then
        GlobalCSources.Add(ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.PathsCSources[I]));
    For I := 0 To High(ProjConfig.PathsPascalUnits) Do
      If ProjConfig.PathsPascalUnits[I] <> '' Then
        GlobalPascalUnitPaths.Add(ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.PathsPascalUnits[I]));
    For I := 0 To High(ProjConfig.PathsLibDirs) Do
      If ProjConfig.PathsLibDirs[I] <> '' Then
        GlobalLibDirs.Add(ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.PathsLibDirs[I]));
    For I := 0 To High(ProjConfig.PathsLibs) Do
      If ProjConfig.PathsLibs[I] <> '' Then
        AddUniqueLprStr(GlobalLibs, ProjConfig.PathsLibs[I]);
    For I := 0 To High(ProjConfig.PathsSharedLibs) Do
      If ProjConfig.PathsSharedLibs[I] <> '' Then
        AddUniqueLprStr(GlobalSharedLibs, ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.PathsSharedLibs[I]));
    For I := 0 To High(ProjConfig.SystemLibs) Do
      AddUniqueLprStr(GlobalSystemLibs, ProjConfig.SystemLibs[I]);
    For I := 0 To High(ProjConfig.PascalPackages) Do
      AddUniqueLprStr(GlobalPascalPackages, ProjConfig.PascalPackages[I]);
    If Not ProjConfig.BundleDlls Then
      GlobalBundleDlls := False;
    CollectTransitiveNativeDeps(ProjConfig, GlobalSystemLibs, GlobalPascalPackages,
                                GlobalIncludePaths, GlobalIncludePaths, GlobalCSources,
                                GlobalPascalUnitPaths, GlobalLibDirs, GlobalLibs, GlobalSharedLibs);
  End
  Else
    BaseDir := GetCurrentDir;

  TestsDir := BaseDir + PathDelim + 'tests';
  If Not DirectoryExists(TestsDir) Then
    TestsDir := BaseDir;
  If DirectoryExists(TestsDir) And (GlobalIncludePaths.IndexOf(TestsDir) < 0) Then
    GlobalIncludePaths.Add(TestsDir);
  If DirectoryExists(TestsDir + PathDelim + 'fixtures') And
     (GlobalPascalUnitPaths.IndexOf(TestsDir + PathDelim + 'fixtures') < 0) Then
    GlobalPascalUnitPaths.Add(TestsDir + PathDelim + 'fixtures');
End;

Function GatherTestFiles(Const Filter, TestsDir: String; OutFiles: TStringList): Boolean;
Var
  FilterNorm, RootBase: string;
Begin
  FilterNorm := LowerCase(NormalizeTestRelPath(Filter));
  If (Filter <> '') And FileExists(Filter) Then
    OutFiles.Add(ExpandFileName(Filter))
  Else If (Filter <> '') And DirectoryExists(Filter) Then
  Begin
    RootBase := ExpandFileName(Filter);
    CollectTestFiles(RootBase, RootBase, '', True, OutFiles);
  End
  Else
    CollectTestFiles(TestsDir, TestsDir, FilterNorm, True, OutFiles);

  OutFiles.Sort;
  If OutFiles.Count = 0 Then
  Begin
    If Filter <> '' Then
      WriteLn(Format('No tests found matching filter "%s".', [Filter]))
    Else
      WriteLn('No test files (*_test.dels / *_fail.dels) found in the "tests/" directory.');
    Exit(False);
  End;
  Result := True;
End;

Function FindFirstLineMismatch(Const PasOut, COut: String): String;
Var
  LP, LC: TStringList;
  I, MaxLines: Integer;
  SP, SC: string;
Begin
  Result := '';
  LP := TStringList.Create;
  LC := TStringList.Create;
  Try
    LP.Text := PasOut;
    LC.Text := COut;
    If LP.Count > LC.Count Then MaxLines := LP.Count Else MaxLines := LC.Count;
    For I := 0 To MaxLines - 1 Do
    Begin
      If I < LP.Count Then SP := LP[I] Else SP := '<EOF>';
      If I < LC.Count Then SC := LC[I] Else SC := '<EOF>';
      If SP <> SC Then
        Exit(Format('line %d differs (FPC: "%s" vs C99: "%s")', [I + 1, SP, SC]));
    End;
  Finally
    LC.Free;
    LP.Free;
  End;
End;

Type
  TCovFileEntry = Record
    SourcePath: string;
    LineNums: array of Integer;
    HitCounts: array of Int64;
  End;
  TCovFileArray = array of TCovFileEntry;

Function NormalizeCovPath(Const P: String): string;
Begin
  Result := StringReplace(Trim(P), '\', '/', [rfReplaceAll]);
End;

Function FindOrAddCovFile(Var Files: TCovFileArray; Const SrcPath: String): Integer;
Var
  I, N: Integer;
  Norm: string;
Begin
  Norm := NormalizeCovPath(SrcPath);
  For I := 0 To High(Files) Do
    If SameText(Files[I].SourcePath, Norm) Then
      Exit(I);
  N := Length(Files);
  SetLength(Files, N + 1);
  Files[N].SourcePath := Norm;
  SetLength(Files[N].LineNums, 0);
  SetLength(Files[N].HitCounts, 0);
  Result := N;
End;

Procedure RecordCovLineHit(Var Entry: TCovFileEntry; LineNo: Integer; Hits: Int64);
Var
  I, N: Integer;
Begin
  For I := 0 To High(Entry.LineNums) Do
    If Entry.LineNums[I] = LineNo Then
    Begin
      Entry.HitCounts[I] := Entry.HitCounts[I] + Hits;
      Exit;
    End;
  N := Length(Entry.LineNums);
  SetLength(Entry.LineNums, N + 1);
  SetLength(Entry.HitCounts, N + 1);
  Entry.LineNums[N] := LineNo;
  Entry.HitCounts[N] := Hits;
End;

Procedure MergeGcovStdout(Const GcovText: String; Var Files: TCovFileArray);
Var
  SL: TStringList;
  I, C1, C2, LineNo, FileIdx: Integer;
  Line, CountPart, LinePart, RestPart, CurSrc: string;
  Hits: Int64;
Begin
  SL := TStringList.Create;
  FileIdx := -1;
  Try
    SL.Text := GcovText;
    For I := 0 To SL.Count - 1 Do
    Begin
      Line := SL[I];
      C1 := Pos(':', Line);
      If C1 = 0 Then Continue;
      CountPart := Trim(Copy(Line, 1, C1 - 1));
      RestPart := Copy(Line, C1 + 1, Length(Line));
      C2 := Pos(':', RestPart);
      If C2 = 0 Then Continue;
      LinePart := Trim(Copy(RestPart, 1, C2 - 1));
      RestPart := Copy(RestPart, C2 + 1, Length(RestPart));
      LineNo := StrToIntDef(LinePart, -1);

      If LineNo = 0 Then
      Begin
        If Pos('Source:', RestPart) = 1 Then
        Begin
          CurSrc := Trim(Copy(RestPart, 8, Length(RestPart)));
          If EndsWithLower(CurSrc, '.dels') Then
            FileIdx := FindOrAddCovFile(Files, CurSrc)
          Else
            FileIdx := -1;
        End;
        Continue;
      End;

      If (FileIdx < 0) Or (LineNo < 0) Or (CountPart = '-') Or (CountPart = '') Then
        Continue;

      If (CountPart = '#####') Or (CountPart = '=====') Then
        Hits := 0
      Else
      Begin
        While (Length(CountPart) > 0) And (CountPart[Length(CountPart)] = '*') Do
          Delete(CountPart, Length(CountPart), 1);
        If Not TryStrToInt64(CountPart, Hits) Then
          Continue;
      End;
      RecordCovLineHit(Files[FileIdx], LineNo, Hits);
    End;
  Finally
    SL.Free;
  End;
End;

Function EscapeJsonSimple(Const S: String): string;
Begin
  Result := StringReplace(S, '\', '\\', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '\"', [rfReplaceAll]);
End;

Procedure PrintCoverageReport(Var Files: TCovFileArray; Const BaseDir, LcovOut, JsonOut: String);
Var
  I, J, TmpL: Integer;
  TmpH: Int64;
  TmpEntry: TCovFileEntry;
  Covered, Total, TotalCovered, TotalLines: Int64;
  Pct, TotalPct: Double;
  NormBase, RelPath, UncovStr: string;
  OutSL: TStringList;
  InvFS: TFormatSettings;
Begin
  If Length(Files) = 0 Then
  Begin
    WriteLn('');
    WriteLn('Coverage: no .dels line hits recorded.');
    Exit;
  End;

  InvFS := DefaultFormatSettings;
  InvFS.DecimalSeparator := '.';

  // Sort files lexicographically by path
  For I := 0 To High(Files) - 1 Do
    For J := I + 1 To High(Files) Do
      If CompareText(Files[I].SourcePath, Files[J].SourcePath) > 0 Then
      Begin
        TmpEntry := Files[I];
        Files[I] := Files[J];
        Files[J] := TmpEntry;
      End;

  NormBase := LowerCase(IncludeTrailingPathDelimiter(NormalizeCovPath(ExpandFileName(BaseDir))));
  TotalCovered := 0;
  TotalLines := 0;

  WriteLn('');
  WriteLn('========================================================');
  WriteLn('  DelSafe Test Coverage Report (C99 --coverage + #line) ');
  WriteLn('========================================================');

  For I := 0 To High(Files) Do
  Begin
    // Sort line numbers ascending
    For J := 0 To High(Files[I].LineNums) - 1 Do
    Begin
      If Files[I].LineNums[J] > Files[I].LineNums[J + 1] Then
      Begin
        TmpL := Files[I].LineNums[J];
        Files[I].LineNums[J] := Files[I].LineNums[J + 1];
        Files[I].LineNums[J + 1] := TmpL;
        TmpH := Files[I].HitCounts[J];
        Files[I].HitCounts[J] := Files[I].HitCounts[J + 1];
        Files[I].HitCounts[J + 1] := TmpH;
      End;
    End;

    Covered := 0;
    Total := Length(Files[I].LineNums);
    For J := 0 To High(Files[I].HitCounts) Do
      If Files[I].HitCounts[J] > 0 Then Inc(Covered);
    Inc(TotalCovered, Covered);
    Inc(TotalLines, Total);

    RelPath := Files[I].SourcePath;
    If Pos(NormBase, LowerCase(RelPath)) = 1 Then
      RelPath := Copy(RelPath, Length(NormBase) + 1, Length(RelPath));
    If Total > 0 Then Pct := (Covered * 100.0) / Total Else Pct := 0.0;
    WriteLn(Format('  %-42s %5.1f%%  (%d/%d lines)', [RelPath, Pct, Covered, Total], InvFS));
  End;

  If TotalLines > 0 Then TotalPct := (TotalCovered * 100.0) / TotalLines Else TotalPct := 0.0;
  WriteLn('--------------------------------------------------------');
  WriteLn(Format('  %-42s %5.1f%%  (%d/%d lines across %d file(s))',
    ['TOTAL', TotalPct, TotalCovered, TotalLines, Length(Files)], InvFS));
  WriteLn('========================================================');

  If LcovOut <> '' Then
  Begin
    If ExtractFileDir(LcovOut) <> '' Then ForceDirectories(ExtractFileDir(LcovOut));
    OutSL := TStringList.Create;
    Try
      OutSL.Add('TN:');
      For I := 0 To High(Files) Do
      Begin
        OutSL.Add('SF:' + Files[I].SourcePath);
        Covered := 0;
        Total := Length(Files[I].LineNums);
        For J := 0 To High(Files[I].LineNums) Do
        Begin
          OutSL.Add(Format('DA:%d,%d', [Files[I].LineNums[J], Files[I].HitCounts[J]]));
          If Files[I].HitCounts[J] > 0 Then Inc(Covered);
        End;
        OutSL.Add('LF:' + IntToStr(Total));
        OutSL.Add('LH:' + IntToStr(Covered));
        OutSL.Add('end_of_record');
      End;
      OutSL.SaveToFile(LcovOut);
      WriteLn('  LCOV report written to: ' + LcovOut);
    Finally
      OutSL.Free;
    End;
  End;

  If JsonOut <> '' Then
  Begin
    If ExtractFileDir(JsonOut) <> '' Then ForceDirectories(ExtractFileDir(JsonOut));
    OutSL := TStringList.Create;
    Try
      OutSL.Add('{');
      OutSL.Add('  "files": [');
      For I := 0 To High(Files) Do
      Begin
        Covered := 0;
        Total := Length(Files[I].LineNums);
        UncovStr := '';
        For J := 0 To High(Files[I].LineNums) Do
        Begin
          If Files[I].HitCounts[J] > 0 Then
            Inc(Covered)
          Else
          Begin
            If UncovStr <> '' Then UncovStr := UncovStr + ', ';
            UncovStr := UncovStr + IntToStr(Files[I].LineNums[J]);
          End;
        End;
        If Total > 0 Then Pct := (Covered * 100.0) / Total Else Pct := 0.0;
        RelPath := Format('    {"path": "%s", "covered": %d, "total": %d, "percent": %.2f, "uncovered_lines": [%s]}',
          [EscapeJsonSimple(Files[I].SourcePath), Covered, Total, Pct, UncovStr], InvFS);
        If I < High(Files) Then RelPath := RelPath + ',';
        OutSL.Add(RelPath);
      End;
      OutSL.Add('  ],');
      OutSL.Add(Format('  "total_covered": %d,', [TotalCovered]));
      OutSL.Add(Format('  "total_lines": %d,', [TotalLines]));
      OutSL.Add(Format('  "percent": %.2f', [TotalPct], InvFS));
      OutSL.Add('}');
      OutSL.SaveToFile(JsonOut);
      WriteLn('  JSON coverage report written to: ' + JsonOut);
    Finally
      OutSL.Free;
    End;
  End;
End;

Function HandleProjectTest(Const Filter: String; TargetPascal: Boolean;
                           Out OutPassed, OutFailed, OutTotal: Integer): Boolean;
Var
  TestsDir, TestFile, TestExe, BaseDir, RelDisplay, TestRunOut, TargetKey: string;
  CovDir, TestSlug, OrigDir, GcovExe, GcovPrefix, GcovOut: string;
  SavedDebug, SavedNoLine: Boolean;
  SavedOutCSrcDir: string;
  CovTCInfo: TToolchainInfo;
  CovFiles: TCovFileArray;
  CovSR: TSearchRec;
  TestFiles, ExpectedErrs: TStringList;
  ExpectedEmitPas, ForbiddenEmitPas, ExpectedEmitC, ForbiddenEmitC, ExpectedHdrC, ForbiddenHdrC: TStringList;
  I, J, ExitCode, CovFlagIdx: Integer;
  PassedCount, FailedCount, RunCount: Integer;
  StartTime, ElapsedTime: TDateTime;
  ElapsedMs: Int64;
  BackendName, MissingSubstr, TargetFilter, EmittedBody, EmittedHdr, FailReason: string;
  IsCompileFail, IsFreestanding, TargetMatches, AllMatched, UseCache: Boolean;
Begin
  OutPassed := 0;
  OutFailed := 0;
  OutTotal := 0;
  Result := False;
  SetLength(CovFiles, 0);
  GcovExe := '';
  GcovPrefix := '';

  SetupProjectTestEnvironment(BaseDir, TestsDir);

  If GlobalCoverageMode And (Not TargetPascal) Then
  Begin
    CovTCInfo := DetectToolchain;
    If Not FindGcovTool(GlobalCCompiler, CovTCInfo, GcovExe, GcovPrefix) Then
      raise Exception.Create('Coverage mode (--coverage) requires "gcov" (GCC) or "llvm-cov" (Clang) on PATH. Run "delsafec --doctor" to check your toolchain.');
  End;

  TestFiles := TStringList.Create;
  Try
    If Not GatherTestFiles(Filter, TestsDir, TestFiles) Then
      Exit(False);

    If TargetPascal Then
      BackendName := 'Free Pascal'
    Else
    Begin
      If LowerCase(GlobalCCompiler) = 'clang' Then
        BackendName := 'Clang C99'
      Else
        BackendName := 'GCC C99';
      If GlobalSanitizeMode <> '' Then
        BackendName := BackendName + ' [sanitize=' + GlobalSanitizeMode + ']';
      If GlobalCoverageMode Then
        BackendName := BackendName + ' [coverage]';
    End;

    WriteLn('========================================================');
    WriteLn('  DelSafe Test Runner - Unit Test Suite                  ');
    WriteLn('  Backend: ' + BackendName);
    WriteLn('========================================================');

    PassedCount := 0;
    FailedCount := 0;
    RunCount := 0;

    For I := 0 To TestFiles.Count - 1 Do
    Begin
      TestFile := TestFiles[I];
      If Pos(LowerCase(IncludeTrailingPathDelimiter(TestsDir)), LowerCase(TestFile)) = 1 Then
        RelDisplay := NormalizeTestRelPath(Copy(TestFile, Length(IncludeTrailingPathDelimiter(TestsDir)) + 1, Length(TestFile)))
      Else
        RelDisplay := ExtractFileName(TestFile);

      IsCompileFail := EndsWithLower(TestFile, '_fail.dels') Or
                       (Pos('compile_fail/', LowerCase(RelDisplay)) > 0);
      IsFreestanding := (Pos('freestanding/', LowerCase(RelDisplay)) > 0) Or
                        (Pos('/freestanding/', '/' + LowerCase(NormalizeTestRelPath(TestFile))) > 0);

      If IsFreestanding Then
      Begin
        ExpectedErrs := TStringList.Create;
        ExpectedEmitPas := TStringList.Create;
        ForbiddenEmitPas := TStringList.Create;
        ExpectedEmitC := TStringList.Create;
        ForbiddenEmitC := TStringList.Create;
        ExpectedHdrC := TStringList.Create;
        ForbiddenHdrC := TStringList.Create;
        Try
          ExtractTestDirectives(TestFile, TargetFilter, ExpectedErrs,
                                ExpectedEmitPas, ForbiddenEmitPas,
                                ExpectedEmitC, ForbiddenEmitC,
                                ExpectedHdrC, ForbiddenHdrC);
          TargetMatches := (TargetFilter = '') Or
                           (TargetPascal And ((TargetFilter = 'pascal') Or (TargetFilter = 'pas'))) Or
                           ((Not TargetPascal) And ((TargetFilter = 'c') Or (TargetFilter = 'c99')));

          If TargetMatches Then
          Begin
            Inc(RunCount);
            If IsCompileFail Then
            Begin
              Write(Format('  [FREESTANDING-FAIL] %s ... ', [RelDisplay]));
              StartTime := Now;
              Try
                EmitFreestandingUnitToMemory(TestFile, TargetPascal, EmittedBody, EmittedHdr);
                Inc(FailedCount);
                WriteLn('FAIL! (Unexpectedly emitted freestanding unit without error)');
              Except
                on E: Exception Do
                Begin
                  ElapsedTime := Now - StartTime;
                  ElapsedMs := Round(ElapsedTime * 86400 * 1000);
                  AllMatched := True;
                  MissingSubstr := '';
                  For J := 0 To ExpectedErrs.Count - 1 Do
                  Begin
                    If Pos(LowerCase(ExpectedErrs[J]), LowerCase(E.Message)) = 0 Then
                    Begin
                      AllMatched := False;
                      MissingSubstr := ExpectedErrs[J];
                      Break;
                    End;
                  End;

                  If AllMatched Then
                  Begin
                    Inc(PassedCount);
                    WriteLn(Format('PASS (expected error, %d ms)', [ElapsedMs]));
                  End
                  Else
                  Begin
                    Inc(FailedCount);
                    WriteLn(Format('FAIL! (Expected error "%s", got: %s)', [MissingSubstr, E.Message]));
                  End;
                End;
              End;
            End
            Else
            Begin
              Write(Format('  [FREESTANDING] %s ... ', [RelDisplay]));
              StartTime := Now;
              Try
                EmitFreestandingUnitToMemory(TestFile, TargetPascal, EmittedBody, EmittedHdr);
                ElapsedTime := Now - StartTime;
                ElapsedMs := Round(ElapsedTime * 86400 * 1000);
                FailReason := '';
                If TargetPascal Then
                Begin
                  AllMatched := CheckEmitContains(EmittedBody, 'Pascal unit', ExpectedEmitPas, True, FailReason) And
                                CheckEmitContains(EmittedBody, 'Pascal unit', ForbiddenEmitPas, False, FailReason);
                End
                Else
                Begin
                  AllMatched := CheckEmitContains(EmittedBody, 'C99 unit', ExpectedEmitC, True, FailReason) And
                                CheckEmitContains(EmittedBody, 'C99 unit', ForbiddenEmitC, False, FailReason) And
                                CheckEmitContains(EmittedHdr, 'C99 header', ExpectedHdrC, True, FailReason) And
                                CheckEmitContains(EmittedHdr, 'C99 header', ForbiddenHdrC, False, FailReason);
                End;

                If AllMatched Then
                Begin
                  Inc(PassedCount);
                  WriteLn(Format('PASS (unit emit, %d ms)', [ElapsedMs]));
                End
                Else
                Begin
                  Inc(FailedCount);
                  WriteLn('FAIL! (' + FailReason + ')');
                End;
              Except
                on E: Exception Do
                Begin
                  Inc(FailedCount);
                  WriteLn('EMIT ERROR: ' + E.Message);
                End;
              End;
            End;
          End;
        Finally
          ExpectedErrs.Free;
          ExpectedEmitPas.Free;
          ForbiddenEmitPas.Free;
          ExpectedEmitC.Free;
          ForbiddenEmitC.Free;
          ExpectedHdrC.Free;
          ForbiddenHdrC.Free;
        End;
      End
      Else If IsCompileFail Then
      Begin
        ExpectedErrs := TStringList.Create;
        ExpectedEmitPas := TStringList.Create;
        ForbiddenEmitPas := TStringList.Create;
        ExpectedEmitC := TStringList.Create;
        ForbiddenEmitC := TStringList.Create;
        ExpectedHdrC := TStringList.Create;
        ForbiddenHdrC := TStringList.Create;
        Try
          ExtractTestDirectives(TestFile, TargetFilter, ExpectedErrs,
                                ExpectedEmitPas, ForbiddenEmitPas,
                                ExpectedEmitC, ForbiddenEmitC,
                                ExpectedHdrC, ForbiddenHdrC);
          If ExpectedErrs.Count = 0 Then
            ExtractExpectedErrors(TestFile, ExpectedErrs);
          TargetMatches := (TargetFilter = '') Or
                           (TargetPascal And ((TargetFilter = 'pascal') Or (TargetFilter = 'pas'))) Or
                           ((Not TargetPascal) And ((TargetFilter = 'c') Or (TargetFilter = 'c99')));
          If TargetMatches Then
          Begin
            Inc(RunCount);
            Write(Format('  [COMPILE-FAIL] %s ... ', [RelDisplay]));
            StartTime := Now;
            Try
              CompileFile(TestFile, TargetPascal, True, False, '', True);
              Inc(FailedCount);
              WriteLn('FAIL! (Unexpectedly compiled without error)');
            Except
              on E: Exception Do
              Begin
                ElapsedTime := Now - StartTime;
                ElapsedMs := Round(ElapsedTime * 86400 * 1000);
                AllMatched := True;
                MissingSubstr := '';
                For J := 0 To ExpectedErrs.Count - 1 Do
                Begin
                  If Pos(LowerCase(ExpectedErrs[J]), LowerCase(E.Message)) = 0 Then
                  Begin
                    AllMatched := False;
                    MissingSubstr := ExpectedErrs[J];
                    Break;
                  End;
                End;

                If AllMatched Then
                Begin
                  Inc(PassedCount);
                  WriteLn(Format('PASS (expected error, %d ms)', [ElapsedMs]));
                End
                Else
                Begin
                  Inc(FailedCount);
                  WriteLn(Format('FAIL! (Expected error "%s", got: %s)', [MissingSubstr, E.Message]));
                End;
              End;
            End;
          End;
        Finally
          ExpectedErrs.Free;
          ExpectedEmitPas.Free;
          ForbiddenEmitPas.Free;
          ExpectedEmitC.Free;
          ForbiddenEmitC.Free;
          ExpectedHdrC.Free;
          ForbiddenHdrC.Free;
        End;
      End
      Else
      Begin
        Inc(RunCount);
        Write(Format('  [TEST] %s ... ', [RelDisplay]));

        If GlobalCoverageMode And (Not TargetPascal) Then
        Begin
          TestSlug := ChangeFileExt(ExtractFileName(TestFile), '') + '_' +
                      Copy(SHA256String(LowerCase(ExpandFileName(TestFile))), 1, 8);
          CovDir := BaseDir + PathDelim + '.delsafe' + PathDelim + 'coverage' + PathDelim + TestSlug;
          ForceDirectories(CovDir);
          // Remove stale gcov artifacts from previous runs
          If FindFirst(CovDir + PathDelim + '*.gcda', faAnyFile, CovSR) = 0 Then
          Begin
            Try Repeat SysUtils.DeleteFile(CovDir + PathDelim + CovSR.Name); Until FindNext(CovSR) <> 0;
            Finally SysUtils.FindClose(CovSR); End;
          End;
          If FindFirst(CovDir + PathDelim + '*.gcno', faAnyFile, CovSR) = 0 Then
          Begin
            Try Repeat SysUtils.DeleteFile(CovDir + PathDelim + CovSR.Name); Until FindNext(CovSR) <> 0;
            Finally SysUtils.FindClose(CovSR); End;
          End;

          TestExe := CovDir + PathDelim + TestSlug {$IFDEF MSWINDOWS} + '.exe' {$ENDIF};
          SavedDebug := GlobalDebugMode;
          SavedNoLine := GlobalNoLineDirectives;
          SavedOutCSrcDir := GlobalOutCSrcDir;
          OrigDir := GetCurrentDir;
          CovFlagIdx := GlobalExtraCFlags.Add('--coverage');
          Try
            GlobalDebugMode := True;
            GlobalNoLineDirectives := False;
            GlobalOutCSrcDir := CovDir;
            Try
              CompileFile(TestFile, TargetPascal, False, False, TestExe, True, False, True);
              SetCurrentDir(CovDir);
              StartTime := Now;
              If GlobalSanitizeMode <> '' Then
              Begin
                ExitCode := RunProcessCaptureExact(TestExe, '', '', TestRunOut, True, True, 'ASAN_OPTIONS', 'detect_leaks=0');
                If Trim(TestRunOut) <> '' Then
                  Write(TrimRight(TestRunOut) + LineEnding);
              End
              Else
                ExitCode := ExecuteProcess(TestExe, '');
              ElapsedTime := Now - StartTime;
              ElapsedMs := Round(ElapsedTime * 86400 * 1000);
              SetCurrentDir(OrigDir);

              If ExitCode = 0 Then
              Begin
                Inc(PassedCount);
                WriteLn(Format('PASS (%d ms)', [ElapsedMs]));
                If FindFirst(CovDir + PathDelim + '*.gcno', faAnyFile, CovSR) = 0 Then
                Begin
                  Try
                    Repeat
                      GcovOut := '';
                      RunProcessCaptureExact(GcovExe, Trim(GcovPrefix + ' -t "' + CovDir + PathDelim + CovSR.Name + '"'),
                                             CovTCInfo.MSYS2BinDir, GcovOut, True, False);
                      If GcovOut <> '' Then
                        MergeGcovStdout(GcovOut, CovFiles);
                    Until FindNext(CovSR) <> 0;
                  Finally
                    SysUtils.FindClose(CovSR);
                  End;
                End;
              End
              Else
              Begin
                Inc(FailedCount);
                WriteLn(Format('FAIL! (ExitCode: %d)', [ExitCode]));
                {$IFDEF MSWINDOWS}
                If ExitCode = -1073741515 Then
                  DiagnoseMissingDllsForBinary(TestExe, DetectToolchain, '');
                {$ENDIF}
              End;
            Except
              on E: Exception Do
              Begin
                Inc(FailedCount);
                WriteLn('COMPILATION ERROR: ' + E.Message);
              End;
            End;
          Finally
            SetCurrentDir(OrigDir);
            If (CovFlagIdx >= 0) And (CovFlagIdx < GlobalExtraCFlags.Count) Then
              GlobalExtraCFlags.Delete(CovFlagIdx);
            GlobalDebugMode := SavedDebug;
            GlobalNoLineDirectives := SavedNoLine;
            GlobalOutCSrcDir := SavedOutCSrcDir;
          End;
        End
        Else
        Begin
          If TargetPascal Then
            TargetKey := 'pascal'
          Else
          Begin
            TargetKey := 'c_' + LowerCase(GlobalCCompiler);
            If GlobalSanitizeMode <> '' Then
              TargetKey := TargetKey + '_' + LowerCase(GlobalSanitizeMode);
          End;
          TestExe := GetTestBinaryPath(BaseDir, TestFile, TargetKey);
          ForceDirectories(ExtractFileDir(TestExe));
          UseCache := (Not GlobalTestNoCache);

          Try
            CompileFile(TestFile, TargetPascal, False, False, TestExe, True, UseCache, Not UseCache);

            StartTime := Now;
            If (Not TargetPascal) And (GlobalSanitizeMode <> '') Then
            Begin
              ExitCode := RunProcessCaptureExact(TestExe, '', '', TestRunOut, True, True, 'ASAN_OPTIONS', 'detect_leaks=0');
              If Trim(TestRunOut) <> '' Then
                Write(TrimRight(TestRunOut) + LineEnding);
            End
            Else
              ExitCode := ExecuteProcess(TestExe, '');
            ElapsedTime := Now - StartTime;
            ElapsedMs := Round(ElapsedTime * 86400 * 1000);

            If ExitCode = 0 Then
            Begin
              Inc(PassedCount);
              If GlobalLastCompileWasCached Then
                WriteLn(Format('PASS (cached, %d ms)', [ElapsedMs]))
              Else
                WriteLn(Format('PASS (%d ms)', [ElapsedMs]));
            End
            Else
            Begin
              Inc(FailedCount);
              WriteLn(Format('FAIL! (ExitCode: %d)', [ExitCode]));
              {$IFDEF MSWINDOWS}
              If ExitCode = -1073741515 Then
                DiagnoseMissingDllsForBinary(TestExe, DetectToolchain, '');
              {$ENDIF}
            End;
          Except
            on E: Exception Do
            Begin
              Inc(FailedCount);
              WriteLn('COMPILATION ERROR: ' + E.Message);
            End;
          End;
        End;
      End;
    End;

    WriteLn('--------------------------------------------------------');
    WriteLn(Format('  Results: %d run | %d passed | %d failed', [
            RunCount, PassedCount, FailedCount]));
    WriteLn('========================================================');

    If GlobalCoverageMode And (Not TargetPascal) Then
      PrintCoverageReport(CovFiles, BaseDir, GlobalCoverageLcovOut, GlobalCoverageJsonOut);

    OutPassed := PassedCount;
    OutFailed := FailedCount;
    OutTotal := RunCount;
    Result := (FailedCount = 0) And (RunCount > 0);
  Finally
    TestFiles.Free;
  End;
End;

Function HandleDifferentialTest(Const Filter: String; Out OutPassed, OutFailed, OutTotal: Integer): Boolean;
Var
  BaseDir, TestsDir, TestFile, RelDisplay, MissingSubstr, TargetFilter: string;
  TestExePas, TestExeC, PasOut, COut, PasErr, CErr, MismatchDetail, EmittedBody, EmittedHdr: string;
  TestFiles, ExpectedErrs, DummyList: TStringList;
  I, J, PasExit, CExit, PassedCount, FailedCount, RunCount, SkippedCount: Integer;
  IsCompileFail, IsFreestanding, PasFailed, CFailed, ErrOk: Boolean;
Begin
  OutPassed := 0;
  OutFailed := 0;
  OutTotal := 0;
  Result := False;

  SetupProjectTestEnvironment(BaseDir, TestsDir);
  TestFiles := TStringList.Create;
  Try
    If Not GatherTestFiles(Filter, TestsDir, TestFiles) Then
      Exit(False);

    WriteLn('========================================================');
    WriteLn('  DelSafe Differential Test Runner (FPC vs C99)         ');
    WriteLn('========================================================');

    PassedCount := 0;
    FailedCount := 0;
    RunCount := 0;
    SkippedCount := 0;

    For I := 0 To TestFiles.Count - 1 Do
    Begin
      TestFile := TestFiles[I];
      If Pos(LowerCase(IncludeTrailingPathDelimiter(TestsDir)), LowerCase(TestFile)) = 1 Then
        RelDisplay := NormalizeTestRelPath(Copy(TestFile, Length(IncludeTrailingPathDelimiter(TestsDir)) + 1, Length(TestFile)))
      Else
        RelDisplay := ExtractFileName(TestFile);

      IsCompileFail := EndsWithLower(TestFile, '_fail.dels') Or
                       (Pos('compile_fail/', LowerCase(RelDisplay)) > 0);
      IsFreestanding := (Pos('freestanding/', LowerCase(RelDisplay)) > 0) Or
                        (Pos('/freestanding/', '/' + LowerCase(NormalizeTestRelPath(TestFile))) > 0);

      If IsFreestanding Then
      Begin
        ExpectedErrs := TStringList.Create;
        DummyList := TStringList.Create;
        Try
          ExtractTestDirectives(TestFile, TargetFilter, ExpectedErrs,
                                DummyList, DummyList, DummyList, DummyList, DummyList, DummyList);
          If TargetFilter <> '' Then
          Begin
            Inc(SkippedCount);
            WriteLn(Format('  [DIFF-SKIP] %s (target=%s only)', [RelDisplay, TargetFilter]));
            Continue;
          End;
          Inc(RunCount);
          Write(Format('  [DIFF-FS] %s ... ', [RelDisplay]));
          PasFailed := False; CFailed := False; PasErr := ''; CErr := '';
          Try
            EmitFreestandingUnitToMemory(TestFile, True, EmittedBody, EmittedHdr);
          Except on E: Exception Do Begin PasFailed := True; PasErr := E.Message; End;
          End;
          Try
            EmitFreestandingUnitToMemory(TestFile, False, EmittedBody, EmittedHdr);
          Except on E: Exception Do Begin CFailed := True; CErr := E.Message; End;
          End;
          If IsCompileFail And PasFailed And CFailed Then
          Begin
            Inc(PassedCount);
            WriteLn('PASS (identical error rejection)');
          End
          Else If (Not IsCompileFail) And (Not PasFailed) And (Not CFailed) Then
          Begin
            Inc(PassedCount);
            WriteLn('PASS (freestanding emit parity)');
          End
          Else
          Begin
            Inc(FailedCount);
            WriteLn(Format('DIVERGED! (FPC err="%s" vs C99 err="%s")', [PasErr, CErr]));
          End;
        Finally
          DummyList.Free;
          ExpectedErrs.Free;
        End;
      End
      Else If IsCompileFail Then
      Begin
        ExpectedErrs := TStringList.Create;
        DummyList := TStringList.Create;
        Try
          ExtractTestDirectives(TestFile, TargetFilter, ExpectedErrs,
                                DummyList, DummyList, DummyList, DummyList, DummyList, DummyList);
          If TargetFilter <> '' Then
          Begin
            Inc(SkippedCount);
            WriteLn(Format('  [DIFF-SKIP] %s (target=%s only)', [RelDisplay, TargetFilter]));
            Continue;
          End;
          If ExpectedErrs.Count = 0 Then
            ExtractExpectedErrors(TestFile, ExpectedErrs);
          Inc(RunCount);
          Write(Format('  [DIFF-FAIL] %s ... ', [RelDisplay]));
          PasFailed := False; CFailed := False; PasErr := ''; CErr := '';
          Try
            CompileFile(TestFile, True, True, False, '', True);
          Except on E: Exception Do Begin PasFailed := True; PasErr := E.Message; End;
          End;
          Try
            CompileFile(TestFile, False, True, False, '', True);
          Except on E: Exception Do Begin CFailed := True; CErr := E.Message; End;
          End;
          ErrOk := PasFailed And CFailed;
          MissingSubstr := '';
          If ErrOk Then
          Begin
            For J := 0 To ExpectedErrs.Count - 1 Do
              If (Pos(LowerCase(ExpectedErrs[J]), LowerCase(PasErr)) = 0) Or
                 (Pos(LowerCase(ExpectedErrs[J]), LowerCase(CErr)) = 0) Then
              Begin
                ErrOk := False;
                MissingSubstr := ExpectedErrs[J];
                Break;
              End;
          End;
          If ErrOk Then
          Begin
            Inc(PassedCount);
            WriteLn('PASS (identical compile error)');
          End
          Else
          Begin
            Inc(FailedCount);
            WriteLn(Format('DIVERGED! (missing="%s", FPC="%s", C99="%s")', [MissingSubstr, PasErr, CErr]));
          End;
        Finally
          DummyList.Free;
          ExpectedErrs.Free;
        End;
      End
      Else
      Begin
        Inc(RunCount);
        TestExePas := BaseDir + PathDelim + 'bin' + PathDelim + 'tests' + PathDelim +
                      ChangeFileExt(ExtractFileName(TestFile), '') + '_diff_pas.exe';
        TestExeC := BaseDir + PathDelim + 'bin' + PathDelim + 'tests' + PathDelim +
                    ChangeFileExt(ExtractFileName(TestFile), '') + '_diff_c.exe';
        ForceDirectories(ExtractFileDir(TestExePas));
        Write(Format('  [DIFF] %s ... ', [RelDisplay]));
        Try
          Try
            CompileFile(TestFile, True, False, False, TestExePas, True);
            CompileFile(TestFile, False, False, False, TestExeC, True);
            PasExit := RunProcessCaptureExact(TestExePas, '', '', PasOut, True, False);
            CExit := RunProcessCaptureExact(TestExeC, '', '', COut, True, False);
            If (PasExit = 0) And (CExit = 0) And (PasOut = COut) Then
            Begin
              Inc(PassedCount);
              WriteLn('PASS (identical stdout & exit=0)');
            End
            Else
            Begin
              Inc(FailedCount);
              If PasExit <> CExit Then
                WriteLn(Format('DIVERGED! (exit code FPC=%d vs C99=%d)', [PasExit, CExit]))
              Else If (PasExit <> 0) or (CExit <> 0) Then
                WriteLn(Format('FAIL! (non-zero exit FPC=%d, C99=%d)', [PasExit, CExit]))
              Else
              Begin
                MismatchDetail := FindFirstLineMismatch(PasOut, COut);
                WriteLn('DIVERGED! (' + MismatchDetail + ')');
              End;
            End;
          Except
            on E: Exception Do
            Begin
              Inc(FailedCount);
              WriteLn('DIVERGED! (compile error: ' + E.Message + ')');
            End;
          End;
        Finally
          If FileExists(TestExePas) Then DeleteFile(TestExePas);
          If FileExists(TestExeC) Then DeleteFile(TestExeC);
        End;
      End;
    End;

    WriteLn('========================================================');
    WriteLn(Format('  Summary (Differential FPC vs C99): %d/%d identical | %d diverged | %d skipped',
            [PassedCount, RunCount, FailedCount, SkippedCount]));
    WriteLn('========================================================');

    OutPassed := PassedCount;
    OutFailed := FailedCount;
    OutTotal := RunCount;
    Result := (FailedCount = 0) And (RunCount > 0);
  Finally
    TestFiles.Free;
  End;
End;

Function DetectFuzzEntryKind(Func: TASTFunction; Out Kind: TFuzzEntryKind; Out ErrMsg: string): Boolean;
Var
  P0, P1: TASTParam;
  T0, T1: string;
Begin
  Result := False;
  ErrMsg := '';
  If Func.IsExtern Then
  Begin
    ErrMsg := Format('Fuzz entry "%s" cannot be an extern declaration.', [Func.Name]);
    Exit;
  End;
  If Func.Params.Count = 1 Then
  Begin
    P0 := TASTParam(Func.Params[0]);
    T0 := Trim(P0.TypeName);
    If SameText(T0, 'Span<UInt8>') Or SameText(T0, 'Slice<UInt8>') Or SameText(T0, 'Span<Byte>') Then
    Begin
      Kind := fekSpanUInt8;
      Exit(True);
    End;
    If SameText(T0, 'String') Or SameText(T0, 'CStr') Then
    Begin
      Kind := fekStringOrCStr;
      Exit(True);
    End;
  End
  Else If Func.Params.Count = 2 Then
  Begin
    P0 := TASTParam(Func.Params[0]);
    P1 := TASTParam(Func.Params[1]);
    T0 := Trim(P0.TypeName);
    T1 := Trim(P1.TypeName);
    If (SameText(T0, '^UInt8') Or SameText(T0, '^Byte') Or SameText(T0, 'Pointer')) And SameText(T1, 'USize') Then
    Begin
      Kind := fekPtrLen;
      Exit(True);
    End;
  End;
  ErrMsg := Format('Unsupported signature for fuzz entry "%s". Expected 1 parameter (Span<UInt8>, String, or CStr) or 2 parameters (^UInt8; USize).', [Func.Name]);
End;

Procedure HandleBindgenCommand;
Var
  Opts: TBindgenOptions;
  I: Integer;
  Arg, Val, ErrMsg, Ext: string;
Begin
  Opts.InputFile := '';
  Opts.OutputFile := '';
  Opts.ModuleName := '';
  Opts.LibName := '';
  Opts.IsPascal := False;
  Opts.ToStdout := False;
  Opts.SafeWrapper := False;
  Opts.IncludePaths := TStringList.Create;
  Try
    I := 2;
    While I <= ParamCount Do
    Begin
      Arg := ParamStr(I);
      If (Arg = '--pascal') Or (Arg = '-p') Then
        Opts.IsPascal := True
      Else If Arg = '--stdout' Then
        Opts.ToStdout := True
      Else If (Arg = '--safe-wrapper') Or (Arg = '--safe-wrappers') Then
        Opts.SafeWrapper := True
      Else If (Arg = '-o') And (I + 1 <= ParamCount) Then
      Begin
        Inc(I);
        Opts.OutputFile := ParamStr(I);
      End
      Else If Pos('--out=', Arg) = 1 Then
        Opts.OutputFile := Copy(Arg, 7, Length(Arg))
      Else If (Arg = '--module') And (I + 1 <= ParamCount) Then
      Begin
        Inc(I);
        Opts.ModuleName := ParamStr(I);
      End
      Else If Pos('--module=', Arg) = 1 Then
        Opts.ModuleName := Copy(Arg, 10, Length(Arg))
      Else If (Arg = '--lib') And (I + 1 <= ParamCount) Then
      Begin
        Inc(I);
        Opts.LibName := ParamStr(I);
      End
      Else If Pos('--lib=', Arg) = 1 Then
        Opts.LibName := Copy(Arg, 7, Length(Arg))
      Else If (Arg = '-I') And (I + 1 <= ParamCount) Then
      Begin
        Inc(I);
        Opts.IncludePaths.Add(ParamStr(I));
      End
      Else If (Copy(Arg, 1, 2) = '-I') And (Length(Arg) > 2) Then
      Begin
        Val := Copy(Arg, 3, Length(Arg));
        If (Length(Val) > 0) And (Val[1] = '=') Then Val := Copy(Val, 2, Length(Val));
        Opts.IncludePaths.Add(Val);
      End
      Else If (Length(Arg) > 0) And (Arg[1] <> '-') And (Opts.InputFile = '') Then
        Opts.InputFile := Arg;
      Inc(I);
    End;

    If Not Opts.ToStdout Then
      PrintBanner;

    If Opts.InputFile = '' Then
    Begin
      WriteLn(ErrOutput, 'Usage: delsafec bindgen <header.h | Unit.pas> [-o <out.dels>] [--pascal] [--module=<name>] [--lib=<lib>] [--safe-wrapper] [-I <dir>] [--stdout]');
      Halt(1);
    End;

    Ext := LowerCase(ExtractFileExt(Opts.InputFile));
    If (Ext = '.pas') Or (Ext = '.pp') Or (Ext = '.inc') Then
      Opts.IsPascal := True;

    If Not HandleBindgen(Opts, ErrMsg) Then
    Begin
      WriteLn(ErrOutput, 'Bindgen Error: ', ErrMsg);
      Halt(1);
    End;
  Finally
    Opts.IncludePaths.Free;
  End;
End;

Procedure HandleFuzzCommand;
Var
  FuzzFile, CorpusDir, EntryName, SanMode, CompChoice, BaseDir, DummyCfg: string;
  Source, GeneratedC, DetectErr, NormLib: string;
  TimeSec, MaxRuns, I: Integer;
  ReplayMode, Ok: Boolean;
  Arg: string;
  Lexer: TDelSafeLexer;
  Parser: TDelSafeParser;
  ModuleNode: TASTModule;
  Visited, DepFiles, EffIncludes, EffCSources, EffLibDirs, EffLibs, EffCFlags, AutoLibs: TStringList;
  TypeChecker: TDelSafeTypeChecker;
  BorrowChecker: TDelSafeBorrowChecker;
  Lowering: TDelSafeLowering;
  EmitterC: TDelSafeEmitterC;
  TargetFunc, CandFunc: TASTFunction;
  EntryKind: TFuzzEntryKind;
  TCInfo: TToolchainInfo;
  ResolveErr, ResolveHint: string;
Begin
  PrintBanner;
  FuzzFile := '';
  CorpusDir := '';
  EntryName := '';
  SanMode := GlobalSanitizeMode;
  CompChoice := GlobalCCompiler;
  ReplayMode := False;
  TimeSec := 10;
  MaxRuns := 0;

  I := 2;
  While I <= ParamCount Do
  Begin
    Arg := ParamStr(I);
    If ParsePathFlag(Arg, I) Then
    Begin
      If GlobalSanitizeMode <> '' Then SanMode := GlobalSanitizeMode;
      CompChoice := GlobalCCompiler;
    End
    Else If Arg = '--replay' Then ReplayMode := True
    Else If Pos('--corpus=', Arg) = 1 Then CorpusDir := Copy(Arg, 10, Length(Arg))
    Else If (Arg = '--corpus') And (I + 1 <= ParamCount) Then
    Begin
      Inc(I);
      CorpusDir := ParamStr(I);
    End
    Else If Pos('--entry=', Arg) = 1 Then EntryName := Copy(Arg, 9, Length(Arg))
    Else If (Arg = '--entry') And (I + 1 <= ParamCount) Then
    Begin
      Inc(I);
      EntryName := ParamStr(I);
    End
    Else If Pos('--time=', Arg) = 1 Then TimeSec := StrToIntDef(Copy(Arg, 8, Length(Arg)), 10)
    Else If (Arg = '--time') And (I + 1 <= ParamCount) Then
    Begin
      Inc(I);
      TimeSec := StrToIntDef(ParamStr(I), 10);
    End
    Else If Pos('--runs=', Arg) = 1 Then MaxRuns := StrToIntDef(Copy(Arg, 8, Length(Arg)), 0)
    Else If (Arg = '--runs') And (I + 1 <= ParamCount) Then
    Begin
      Inc(I);
      MaxRuns := StrToIntDef(ParamStr(I), 0);
    End
    Else If (Length(Arg) > 0) And (Arg[1] <> '-') And (FuzzFile = '') Then
      FuzzFile := Arg;
    Inc(I);
  End;

  If FuzzFile = '' Then
  Begin
    WriteLn(ErrOutput, 'Usage: delsafec fuzz <target.dels> [--corpus=<dir>] [--time=<sec>] [--runs=<N>] [--replay] [--entry=<name>] [--sanitize=<mode>] [--cc=<clang|gcc>]');
    Halt(1);
  End;
  FuzzFile := ExpandFileName(FuzzFile);
  If Not FileExists(FuzzFile) Then
  Begin
    WriteLn(ErrOutput, 'Error: Fuzz target file not found: ', FuzzFile);
    Halt(1);
  End;

  If CorpusDir = '' Then
    CorpusDir := ExtractFileDir(FuzzFile) + PathDelim + 'corpus' + PathDelim + ChangeFileExt(ExtractFileName(FuzzFile), '');

  SetupProjectTestEnvironment(BaseDir, DummyCfg);
  If Not FindProjectRoot(BaseDir, DummyCfg) Then
    BaseDir := GetCurrentDir;
  BaseDir := ExcludeTrailingPathDelimiter(BaseDir);

  Source := LoadFileContent(FuzzFile);
  Lexer := TDelSafeLexer.Create(Source, 1);
  Parser := TDelSafeParser.Create(Lexer);
  ModuleNode := nil;
  EffIncludes := TStringList.Create;
  EffCSources := TStringList.Create;
  EffLibDirs := TStringList.Create;
  EffLibs := TStringList.Create;
  EffCFlags := TStringList.Create;
  AutoLibs := TStringList.Create;
  DepFiles := TStringList.Create;
  Visited := TStringList.Create;
  Try
    ModuleNode := Parser.ParseModule;
    ModuleNode.SourceFile := ExpandFileName(FuzzFile);
    ApplyCfgToModule(ModuleNode, GetCurrentOSName, 'c', False, GlobalFreestanding);
    DepFiles.Add(FuzzFile);
    ResolveModuleImports(ModuleNode, ExtractFilePath(FuzzFile), Visited, DepFiles, False);

    TypeChecker := TDelSafeTypeChecker.Create;
    Try
      TypeChecker.Freestanding := GlobalFreestanding;
      TypeChecker.CheckModule(ModuleNode);
      BorrowChecker := TDelSafeBorrowChecker.Create(TypeChecker.Symbols);
      Try
        BorrowChecker.CheckModule(ModuleNode);
      Finally
        BorrowChecker.Free;
      End;
    Finally
      TypeChecker.Free;
    End;

    TargetFunc := nil;
    For I := 0 To ModuleNode.Functions.Count - 1 Do
    Begin
      CandFunc := TASTFunction(ModuleNode.Functions[I]);
      If (CandFunc.SourceModule <> '') Or CandFunc.IsExtern Then Continue;
      If EntryName <> '' Then
      Begin
        If SameText(CandFunc.Name, EntryName) Then Begin TargetFunc := CandFunc; Break; End;
      End
      Else If SameText(CandFunc.Name, 'FuzzTarget') Or SameText(CandFunc.Name, 'FuzzInput') Then
      Begin
        TargetFunc := CandFunc;
        Break;
      End;
    End;

    If TargetFunc = nil Then
    Begin
      If EntryName <> '' Then
        WriteLn(ErrOutput, Format('Error: Fuzz entry routine "%s" not found in "%s".', [EntryName, ExtractFileName(FuzzFile)]))
      Else
        WriteLn(ErrOutput, Format('Error: No FuzzTarget or FuzzInput routine found in "%s" (pass --entry=<name>).', [ExtractFileName(FuzzFile)]));
      Halt(1);
    End;

    If Not DetectFuzzEntryKind(TargetFunc, EntryKind, DetectErr) Then
    Begin
      WriteLn(ErrOutput, 'Error: ', DetectErr);
      Halt(1);
    End;

    // Ensure emitter retains entry function and does not synthesize a conflicting main()
    TargetFunc.IsExport := True;

    Lowering := TDelSafeLowering.Create;
    Try
      Lowering.LowerModule(ModuleNode);
    Finally
      Lowering.Free;
    End;

    EmitterC := TDelSafeEmitterC.Create;
    Try
      EmitterC.OverflowChecks := EffectiveOverflowChecks(False, GlobalFreestanding);
      GeneratedC := EmitterC.Generate(ModuleNode, GlobalFreestanding);
    Finally
      EmitterC.Free;
    End;

    If Assigned(GlobalIncludePaths) Then EffIncludes.AddStrings(GlobalIncludePaths);
    If Assigned(GlobalCSources) Then EffCSources.AddStrings(GlobalCSources);
    If Assigned(GlobalLibDirs) Then EffLibDirs.AddStrings(GlobalLibDirs);
    If Assigned(GlobalLibs) Then EffLibs.AddStrings(GlobalLibs);
    If Assigned(GlobalExtraCFlags) Then EffCFlags.AddStrings(GlobalExtraCFlags);

    For I := 0 To ModuleNode.Functions.Count - 1 Do
      If TASTFunction(ModuleNode.Functions[I]).IsExtern And
         (TASTFunction(ModuleNode.Functions[I]).ExternAbi = 'c') And
         (TASTFunction(ModuleNode.Functions[I]).ExternLib <> '') Then
        CollectExternOrLinkLib(TASTFunction(ModuleNode.Functions[I]).ExternLib, FuzzFile, EffLibs, EffLibDirs, AutoLibs);
    For I := 0 To ModuleNode.LinkDirectives.Count - 1 Do
      CollectExternOrLinkLib(ModuleNode.LinkDirectives[I], FuzzFile, EffLibs, EffLibDirs, AutoLibs);

    TCInfo := DetectToolchain;
    For I := 0 To AutoLibs.Count - 1 Do
    Begin
      NormLib := AutoLibs[I];
      If Not ResolvePkgConfigLib(NormLib, TCInfo, EffIncludes, EffCFlags, EffLibDirs, EffLibs, ResolveErr, ResolveHint) Then
        AddUniqueLprStr(EffLibs, NormLib);
    End;

    Ok := RunFuzzHarness(GeneratedC, ModuleNode.Name, TargetFunc.Name, BaseDir,
                         EntryKind, CorpusDir, ReplayMode, TimeSec, MaxRuns,
                         SanMode, CompChoice, EffIncludes, EffCSources, EffLibDirs, EffLibs, EffCFlags);
    If Ok Then Halt(0) Else Halt(1);
  Finally
    Visited.Free;
    DepFiles.Free;
    AutoLibs.Free;
    EffCFlags.Free;
    EffLibs.Free;
    EffLibDirs.Free;
    EffCSources.Free;
    EffIncludes.Free;
    If Assigned(ModuleNode) Then ModuleNode.Free;
    Parser.Free;
    Lexer.Free;
  End;
End;

Procedure HandleFmtCommand;
Var
  I: Integer;
  Arg, TargetPath: string;
  CheckOnly: Boolean;
  TotalFiles, FormattedFiles: Integer;
  IsClean: Boolean;
Begin
  TargetPath := '.';
  CheckOnly := False;
  I := 2;
  While I <= ParamCount Do
  Begin
    Arg := ParamStr(I);
    If Arg = '--check' Then
      CheckOnly := True
    Else If (Length(Arg) > 0) And (Arg[1] <> '-') Then
      TargetPath := Arg;
    Inc(I);
  End;

  WriteLn('========================================================');
  WriteLn('  DelSafe Code Formatter (delsafec fmt)                   ');
  If CheckOnly Then
    WriteLn('  Mode: Check (--check)')
  Else
    WriteLn('  Mode: Auto-format');
  WriteLn('========================================================');

  TotalFiles := 0;
  FormattedFiles := 0;

  If FileExists(TargetPath) Then
  Begin
    TotalFiles := 1;
    IsClean := TDelSafeFormatter.FormatFile(TargetPath, CheckOnly);
    If Not IsClean Then
    Begin
      FormattedFiles := 1;
      If CheckOnly Then
        WriteLn(Format('  [UNFORMATTED] %s needs formatting.', [TargetPath]))
      Else
        WriteLn(Format('  [FORMATTED] %s', [TargetPath]));
    End
    Else
      WriteLn(Format('  [OK] %s is already properly formatted.', [TargetPath]));
  End
  Else If DirectoryExists(TargetPath) Then
  Begin
    TDelSafeFormatter.FormatDirectory(TargetPath, TotalFiles, FormattedFiles, CheckOnly);
  End
  Else
  Begin
    WriteLn(ErrOutput, Format('Error: File or directory "%s" not found.', [TargetPath]));
    Halt(1);
  End;

  WriteLn('--------------------------------------------------------');
  If CheckOnly Then
  Begin
    If FormattedFiles > 0 Then
    Begin
      WriteLn(Format('  FAIL: %d of %d files need formatting.', [FormattedFiles, TotalFiles]));
      WriteLn('  Run "delsafec fmt" to format them automatically.');
      WriteLn('========================================================');
      Halt(1);
    End
    Else
    Begin
      WriteLn(Format('  SUCCESS: All %d files are properly formatted!', [TotalFiles]));
      WriteLn('========================================================');
      Halt(0);
    End;
  End
  Else
  Begin
    WriteLn(Format('  Done: %d files checked | %d formatted.', [TotalFiles, FormattedFiles]));
    WriteLn('========================================================');
    Halt(0);
  End;
End;

Function ApplyNearestProjectContext(Const TargetPath: String; Out OutProjConfig: TDelSafeProjectConfig): Boolean;
Var
  OrigDir, StartDir, SrcDir: string;
  J: Integer;
Begin
  Result := False;
  OrigDir := GetCurrentDir;
  If (TargetPath <> '') And FileExists(TargetPath) And (Not DirectoryExists(TargetPath)) Then
    StartDir := ExtractFileDir(ExpandFileName(TargetPath))
  Else If (TargetPath <> '') And DirectoryExists(TargetPath) Then
    StartDir := ExpandFileName(TargetPath)
  Else
    StartDir := OrigDir;
  If StartDir = '' Then StartDir := OrigDir;

  Try
    SetCurrentDir(StartDir);
    If LoadProjectConfig(OutProjConfig) Then
    Begin
      Result := True;
      AddUniqueLprStr(GlobalIncludePaths, ExpandFileName(OutProjConfig.RootDir));
      SrcDir := OutProjConfig.RootDir + PathDelim + 'src';
      If DirectoryExists(SrcDir) Then
        AddUniqueLprStr(GlobalIncludePaths, ExpandFileName(SrcDir));
      For J := 0 To High(OutProjConfig.PathsDelSafe) Do
        If OutProjConfig.PathsDelSafe[J] <> '' Then
          AddUniqueLprStr(GlobalIncludePaths, ExpandFileName(OutProjConfig.RootDir + PathDelim + OutProjConfig.PathsDelSafe[J]));
      For J := 0 To High(OutProjConfig.PathsCIncludes) Do
        If OutProjConfig.PathsCIncludes[J] <> '' Then
          AddUniqueLprStr(GlobalIncludePaths, ExpandFileName(OutProjConfig.RootDir + PathDelim + OutProjConfig.PathsCIncludes[J]));
      If OutProjConfig.Outputs.AsUnit Then
        GlobalAsUnit := True;
      If (Not GlobalFreestandingExplicit) And SameText(OutProjConfig.Profile, 'freestanding') Then
        GlobalFreestanding := True;
      If (Not GlobalTargetExplicit) And (OutProjConfig.Backend <> '') Then
        GlobalTargetKind := LowerCase(OutProjConfig.Backend);
    End;
  Finally
    SetCurrentDir(OrigDir);
  End;
End;

Procedure HandleLintCommand;
Var
  I, J, K: Integer;
  Arg, TargetPath, CliPtrStyle: string;
  OptionFix, OptionJSON: Boolean;
  TotalFiles, CleanFiles, IssueFiles, TotalIssues, TotalFixed: Integer;
  SingleRes: TLintResult;
  ResArray: TLintArrayResult;
  ProjConfig: TDelSafeProjectConfig;
  LintOpts: TLintOptions;
Begin
  TargetPath := '.';
  OptionFix := False;
  OptionJSON := False;
  CliPtrStyle := '';
  I := 2;
  While I <= ParamCount Do
  Begin
    Arg := ParamStr(I);
    If (Arg = '--fix') Or (Arg = '-f') Then
      OptionFix := True
    Else If (Arg = '--json') Or (Arg = '--format=json') Then
      OptionJSON := True
    Else If Pos('--ptr-style=', LowerCase(Arg)) = 1 Then
    Begin
      CliPtrStyle := LowerCase(Trim(Copy(Arg, 13, Length(Arg))));
      If (CliPtrStyle <> 'both') And (CliPtrStyle <> 'intrinsic') And (CliPtrStyle <> 'cast') Then
      Begin
        WriteLn(ErrOutput, Format('Error: Invalid --ptr-style="%s". Expected "both", "intrinsic", or "cast".', [CliPtrStyle]));
        Halt(1);
      End;
    End
    Else If (Arg = '--ptr-style') And (I < ParamCount) Then
    Begin
      Inc(I);
      CliPtrStyle := LowerCase(Trim(ParamStr(I)));
      If (CliPtrStyle <> 'both') And (CliPtrStyle <> 'intrinsic') And (CliPtrStyle <> 'cast') Then
      Begin
        WriteLn(ErrOutput, Format('Error: Invalid --ptr-style="%s". Expected "both", "intrinsic", or "cast".', [CliPtrStyle]));
        Halt(1);
      End;
    End
    Else If ParsePathFlag(Arg, I) Then
      // Consumed by -I and other path flags
    Else If (Length(Arg) > 0) And (Arg[1] <> '-') Then
      TargetPath := Arg;
    Inc(I);
  End;

  LintOpts := TDelSafeLinter.DefaultOptions;
  If ApplyNearestProjectContext(TargetPath, ProjConfig) Then
  Begin
    LintOpts.ProjectRoot := ProjConfig.RootDir;
    LintOpts.PtrFromAddrStyle := ProjConfig.Lint.PtrFromAddrStyle;
    LintOpts.PtrFromAddrSeverity := ProjConfig.Lint.PtrFromAddrSeverity;
    SetLength(LintOpts.Overrides, Length(ProjConfig.Lint.Overrides));
    For I := 0 To High(ProjConfig.Lint.Overrides) Do
    Begin
      SetLength(LintOpts.Overrides[I].Files, Length(ProjConfig.Lint.Overrides[I].Files));
      For K := 0 To High(ProjConfig.Lint.Overrides[I].Files) Do
        LintOpts.Overrides[I].Files[K] := ProjConfig.Lint.Overrides[I].Files[K];
      LintOpts.Overrides[I].PtrFromAddrStyle := ProjConfig.Lint.Overrides[I].PtrFromAddrStyle;
      LintOpts.Overrides[I].PtrFromAddrSeverity := ProjConfig.Lint.Overrides[I].PtrFromAddrSeverity;
    End;
  End;
  If Assigned(GlobalIncludePaths) And (GlobalIncludePaths.Count > 0) Then
  Begin
    SetLength(LintOpts.SearchPaths, GlobalIncludePaths.Count);
    For I := 0 To GlobalIncludePaths.Count - 1 Do
      LintOpts.SearchPaths[I] := GlobalIncludePaths[I];
  End;
  LintOpts.CliPtrFromAddrStyle := CliPtrStyle;

  If Not OptionJSON Then
  Begin
    WriteLn('========================================================');
    WriteLn('  DelSafe Linter & Code Quality (delsafec lint)           ');
    If OptionFix Then
      WriteLn('  Mode: Analysis with auto-fix (--fix)')
    Else
      WriteLn('  Mode: Static quality analysis');
    WriteLn('========================================================');
  End;

  TotalFiles := 0;
  CleanFiles := 0;
  IssueFiles := 0;
  TotalIssues := 0;
  TotalFixed := 0;
  SetLength(ResArray, 0);

  If FileExists(TargetPath) Then
  Begin
    TotalFiles := 1;
    SingleRes := TDelSafeLinter.LintFile(TargetPath, OptionFix, LintOpts);
    SetLength(ResArray, 1);
    ResArray[0] := SingleRes;
    TotalIssues := SingleRes.IssueCount;
    TotalFixed := SingleRes.FixedCount;
    If TotalIssues = 0 Then CleanFiles := 1 Else IssueFiles := 1;
  End
  Else If DirectoryExists(TargetPath) Then
  Begin
    TDelSafeLinter.LintDirectory(TargetPath, OptionFix, LintOpts, TotalFiles, CleanFiles, IssueFiles, TotalIssues, TotalFixed, ResArray);
  End
  Else
  Begin
    WriteLn(ErrOutput, Format('Error: File or directory "%s" not found.', [TargetPath]));
    Halt(1);
  End;

  If OptionJSON Then
  Begin
    WriteLn(TDelSafeLinter.FormatJSON(ResArray));
    If TotalIssues > 0 Then Halt(1) Else Halt(0);
  End;

  // Formatted terminal output
  For I := 0 To High(ResArray) Do
  Begin
    For J := 0 To ResArray[I].IssueCount - 1 Do
    Begin
      WriteLn(TDelSafeLinter.FormatIssue(ResArray[I].Issues[J]));
    End;
  End;

  WriteLn('--------------------------------------------------------');
  WriteLn(Format('  Results: %d file(s) analyzed | %d with issues | %d clean',
    [TotalFiles, IssueFiles, CleanFiles]));
  If OptionFix Then
    WriteLn(Format('  Fixes applied: %d occurrence(s) resolved.', [TotalFixed]));

  If TotalIssues = 0 Then
  Begin
    WriteLn('  [SUCCESS] No quality issues or code smells found!');
    WriteLn('========================================================');
    Halt(0);
  End
  Else
  Begin
    WriteLn(Format('  Total: %d quality issue(s) found.', [TotalIssues]));
    WriteLn('========================================================');
    Halt(1);
  End;
End;

Procedure HandleEmitHeaderCommand(Const SourcePath, OutPath: String);
Var
  Source, DestPath: string;
  Lexer: TDelSafeLexer;
  Parser: TDelSafeParser;
  ModuleNode: TASTModule;
Begin
  ModuleNode := nil;
  DestPath := OutPath;
  If DestPath = '' Then
    DestPath := ChangeFileExt(SourcePath, '.h');

  Source := LoadFileContent(SourcePath);
  Lexer := TDelSafeLexer.Create(Source);
  Parser := TDelSafeParser.Create(Lexer);
  Try
    ModuleNode := Parser.ParseModule;
    ApplyCfgToModule(ModuleNode, GetCurrentOSName, 'c', False);
    SaveCHeaderToFile(ModuleNode, DestPath);
    PrintBanner;
    WriteLn('C header (C99/C++) generated successfully:');
    WriteLn('  --> ' + DestPath);
  Finally
    ModuleNode.Free;
    Parser.Free;
    Lexer.Free;
  End;
End;

Procedure HandleExplainCommand(Const RawCode: String);
Var
  CodeStr, Expl: string;
Begin
  CodeStr := UpperCase(Trim(RawCode));
  If (CodeStr = '') Or (CodeStr = 'LIST') Or (CodeStr = '--LIST') Then
  Begin
    WriteLn(ListSupportedErrorCodes);
    Exit;
  End;
  Expl := GetErrorExplanation(CodeStr);
  If Expl = '' Then
  Begin
    WriteLn(ErrOutput, Format('Unknown error code "%s". Run `delsafec --explain list` to see supported codes.', [CodeStr]));
    Halt(1);
  End;
  WriteLn(Expl);
End;

Procedure CollectDelSafeSourceFiles(Const RootDir: String; OutFiles: TStringList); forward;

Procedure FixSingleFile(Const TargetPath: String; DryRun: Boolean; Out OutApplied: Integer; Out OutRemainingErrors: Boolean);
Var
  Pass, AppliedThisPass, MaxPasses: Integer;
  Summary, SourceText: string;
  Bag: TDiagnosticsBag;
  Lexer: TDelSafeLexer;
  Parser: TDelSafeParser;
  ModuleNode: TASTModule;
  Visited: TStringList;
  TypeChecker: TDelSafeTypeChecker;
  BorrowChecker: TDelSafeBorrowChecker;
Begin
  OutApplied := 0;
  OutRemainingErrors := False;
  If DryRun Then
  Begin
    WriteLn(Format('[fix --dry-run] Analyzing "%s"...', [TargetPath]));
    MaxPasses := 1;
  End
  Else
  Begin
    WriteLn(Format('[fix] Auto-fixing "%s"...', [TargetPath]));
    MaxPasses := 8;
  End;

  For Pass := 1 To MaxPasses Do
  Begin
    SourceText := LoadFileContent(TargetPath);
    Bag := TDiagnosticsBag.Create(GlobalMaxErrors);
    ModuleNode := nil;
    Lexer := TDelSafeLexer.Create(SourceText, 1);
    Parser := TDelSafeParser.Create(Lexer);
    Try
      Try
        ModuleNode := Parser.ParseModule;
        ModuleNode.SourceFile := ExpandFileName(TargetPath);
        ApplyCfgToModule(ModuleNode, GetCurrentOSName, GlobalTargetKind, False, GlobalFreestanding);
        Visited := TStringList.Create;
        Try
          ResolveModuleImports(ModuleNode, ExtractFilePath(ExpandFileName(TargetPath)), Visited, nil, GlobalAsUnit And GlobalFreestanding);
        Finally
          Visited.Free;
        End;
        TypeChecker := TDelSafeTypeChecker.Create;
        Try
          TypeChecker.Freestanding := GlobalFreestanding;
          TypeChecker.Diagnostics := Bag;
          TypeChecker.SourceFile := TargetPath;
          TypeChecker.SourceText := SourceText;
          TypeChecker.CheckModule(ModuleNode);
          BorrowChecker := TDelSafeBorrowChecker.Create(TypeChecker.Symbols);
          Try
            BorrowChecker.Diagnostics := Bag;
            BorrowChecker.SourceFile := TargetPath;
            BorrowChecker.SourceText := SourceText;
            If Not Bag.IsFull Then
              BorrowChecker.CheckModule(ModuleNode);
          Finally
            BorrowChecker.Free;
          End;
        Finally
          TypeChecker.Free;
        End;
      Except
        on E: EDelSafeParserError Do
          Bag.Add(BuildEnrichedDiagnostic('E0001', E.Message, TargetPath, SourceText, E.Line, E.Col));
        on E: EDelSafeLexerError Do
          Bag.Add(BuildEnrichedDiagnostic('E0000', E.Message, TargetPath, SourceText, E.Line, E.Col));
        on E: EDelSafeTypeError Do
          Bag.Add(BuildEnrichedDiagnostic(E.Code, E.Message, TargetPath, SourceText, E.Line, E.Col));
        on E: EDelSafeBorrowError Do
          Bag.Add(BuildEnrichedDiagnostic(E.Code, E.Message, TargetPath, SourceText, E.Line, E.Col, E.MovedLine, E.MovedCol));
      End;

      AppliedThisPass := 0;
      Summary := '';
      If ApplyDiagnosticFixes(Bag, DryRun, AppliedThisPass, Summary) Then
      Begin
        Inc(OutApplied, AppliedThisPass);
        Write(Summary);
        If DryRun Then
        Begin
          WriteLn(Format('[fix --dry-run] Would apply %d machine-applicable fix(es). Re-run without --dry-run to write changes.', [OutApplied]));
          Exit;
        End;
      End
      Else
      Begin
        If Bag.HasErrors Then
        Begin
          OutRemainingErrors := True;
          WriteLn('');
          Write(ErrOutput, RenderDiagnosticsBag(Bag, ShouldUseColor, SourceText));
        End;
        Break;
      End;
    Finally
      If Assigned(ModuleNode) Then ModuleNode.Free;
      Parser.Free;
      Lexer.Free;
      Bag.Free;
    End;
  End;

  If OutApplied > 0 Then
  Begin
    WriteLn(Format('[SUCCESS] Applied %d machine-applicable fix(es) to "%s".', [OutApplied, TargetPath]));
    // Final verification check on patched source
    SourceText := LoadFileContent(TargetPath);
    Bag := TDiagnosticsBag.Create(GlobalMaxErrors);
    ModuleNode := nil;
    Lexer := TDelSafeLexer.Create(SourceText, 1);
    Parser := TDelSafeParser.Create(Lexer);
    Try
      Try
        ModuleNode := Parser.ParseModule;
        ModuleNode.SourceFile := ExpandFileName(TargetPath);
        ApplyCfgToModule(ModuleNode, GetCurrentOSName, GlobalTargetKind, False, GlobalFreestanding);
        Visited := TStringList.Create;
        Try
          ResolveModuleImports(ModuleNode, ExtractFilePath(ExpandFileName(TargetPath)), Visited, nil, GlobalAsUnit And GlobalFreestanding);
        Finally
          Visited.Free;
        End;
        TypeChecker := TDelSafeTypeChecker.Create;
        Try
          TypeChecker.Freestanding := GlobalFreestanding;
          TypeChecker.Diagnostics := Bag;
          TypeChecker.SourceFile := TargetPath;
          TypeChecker.SourceText := SourceText;
          TypeChecker.CheckModule(ModuleNode);
          BorrowChecker := TDelSafeBorrowChecker.Create(TypeChecker.Symbols);
          Try
            BorrowChecker.Diagnostics := Bag;
            BorrowChecker.SourceFile := TargetPath;
            BorrowChecker.SourceText := SourceText;
            If Not Bag.IsFull Then
              BorrowChecker.CheckModule(ModuleNode);
          Finally
            BorrowChecker.Free;
          End;
        Finally
          TypeChecker.Free;
        End;
      Except
        on E: EDelSafeParserError Do
          Bag.Add(BuildEnrichedDiagnostic('E0001', E.Message, TargetPath, SourceText, E.Line, E.Col));
        on E: EDelSafeLexerError Do
          Bag.Add(BuildEnrichedDiagnostic('E0000', E.Message, TargetPath, SourceText, E.Line, E.Col));
      End;
      If Bag.HasErrors Then
      Begin
        OutRemainingErrors := True;
        WriteLn('Remaining diagnostics after auto-fix:');
        Write(ErrOutput, RenderDiagnosticsBag(Bag, ShouldUseColor, SourceText));
      End
      Else
      Begin
        OutRemainingErrors := False;
        WriteLn('Verification: 0 remaining errors!');
      End;
    Finally
      If Assigned(ModuleNode) Then ModuleNode.Free;
      Parser.Free;
      Lexer.Free;
      Bag.Free;
    End;
  End
  Else
    WriteLn('No machine-applicable fixes available.');
End;

Procedure HandleFixCommand;
Var
  I, AppliedInFile, TotalApplied, FilesFixed: Integer;
  Arg, TargetPath: string;
  DryRun, HasRemErr, AnyRemErr: Boolean;
  ProjConfig: TDelSafeProjectConfig;
  FixFiles: TStringList;
Begin
  TargetPath := '';
  DryRun := False;
  I := 2;
  While I <= ParamCount Do
  Begin
    Arg := ParamStr(I);
    If ParsePathFlag(Arg, I) Then
      // Consumed
    Else If (Arg = '--dry-run') Or (Arg = '-n') Then
      DryRun := True
    Else If (Length(Arg) > 0) And (Arg[1] <> '-') And (TargetPath = '') Then
      TargetPath := Arg;
    Inc(I);
  End;

  If (TargetPath = '') Or (TargetPath = '.') Then
  Begin
    If LoadProjectConfig(ProjConfig) Then
      TargetPath := ProjConfig.RootDir + PathDelim + StringReplace(ProjConfig.Entry, '/', PathDelim, [rfReplaceAll])
    Else
    Begin
      WriteLn(ErrOutput, 'Usage: delsafec fix <file.dels | dir | .> [--dry-run] [--no-color]');
      Halt(1);
    End;
  End;

  If DirectoryExists(TargetPath) Then
  Begin
    ApplyNearestProjectContext(TargetPath, ProjConfig);
    PrintBanner;
    FixFiles := TStringList.Create;
    FixFiles.Sorted := True;
    FilesFixed := 0;
    TotalApplied := 0;
    AnyRemErr := False;
    Try
      CollectDelSafeSourceFiles(TargetPath, FixFiles);
      If FixFiles.Count = 0 Then
      Begin
        WriteLn(ErrOutput, Format('No .dels files found in "%s".', [TargetPath]));
        Halt(1);
      End;
      For I := 0 To FixFiles.Count - 1 Do
      Begin
        FixSingleFile(FixFiles[I], DryRun, AppliedInFile, HasRemErr);
        If AppliedInFile > 0 Then Inc(FilesFixed);
        Inc(TotalApplied, AppliedInFile);
        If HasRemErr Then AnyRemErr := True;
      End;
      WriteLn('--------------------------------------------------------');
      If DryRun Then
        WriteLn(Format('[fix --dry-run] Scanned %d file(s): %d file(s) with %d fix(es) available.',
          [FixFiles.Count, FilesFixed, TotalApplied]))
      Else
        WriteLn(Format('Auto-fixed %d file(s), %d total fix(es) applied (scanned %d file(s)).',
          [FilesFixed, TotalApplied, FixFiles.Count]));
      If AnyRemErr And (Not DryRun) Then
        Halt(1);
    Finally
      FixFiles.Free;
    End;
    Exit;
  End;

  If Not FileExists(TargetPath) Then
  Begin
    WriteLn(ErrOutput, Format('Error: File or directory "%s" not found.', [TargetPath]));
    Halt(1);
  End;

  ApplyNearestProjectContext(TargetPath, ProjConfig);
  PrintBanner;
  FixSingleFile(TargetPath, DryRun, TotalApplied, AnyRemErr);
  If AnyRemErr And (Not DryRun) Then
    Halt(1);
End;

Procedure ExecuteSingleProjectBuildOrRun(Const ProjConfig: TDelSafeProjectConfig;
                                         IsRunCmd, PrintBannerNow: Boolean;
                                         ForceCheckOnly: Boolean = False);
Var
  InputFile, OutputExe: string;
  OptionCheckOnly, OptionTargetPascal, OptionJSONDiag, OptionIncremental: Boolean;
  OptionForce, OptionRelease, OptionOptimize, OptionSharedLib, OptionEmitHeader: Boolean;
  HasCliOutExe, SavedStatic, TargetIsLib: Boolean;
  SavedOS, SavedArch, SavedTriple, SavedLibc, SavedSysroot, SavedCrossTool, SavedDockerImg, BuildCrossErr: string;
  BuildCrossSpec: TCrossTargetSpec;
  TargetEntry, TargetOut, TargetBackend, TargetCC, Arg: string;
  I, J, RunExitCode: Integer;
Begin
  If ProjConfig.IsVirtualWorkspace Then
    raise Exception.CreateFmt('"%s" is a virtual workspace without an executable/library entry point. Use "delsafec build" or "delsafec build -p <member>".', [ProjConfig.ConfigFile]);

  ResetGlobalPathsForProjectBuild;
  GlobalBuildCacheRoot := GetEffectiveBuildCacheRoot(ProjConfig);

  InputFile := ProjConfig.RootDir + PathDelim + StringReplace(ProjConfig.Entry, '/', PathDelim, [rfReplaceAll]);
  OutputExe := ProjConfig.RootDir + PathDelim + StringReplace(ProjConfig.Output, '/', PathDelim, [rfReplaceAll]);
  If Not GlobalTargetExplicit Then
  Begin
    If ProjConfig.Backend <> '' Then
      GlobalTargetKind := LowerCase(ProjConfig.Backend)
    Else
      GlobalTargetKind := 'pascal';
  End;
  OptionTargetPascal := GlobalTargetKind <> 'c';
  OptionCheckOnly := False;
  OptionJSONDiag := False;
  OptionIncremental := True; // Enabled by default for delsafe.json projects
  OptionForce := False;
  OptionRelease := False;
  OptionOptimize := False;
  OptionSharedLib := False;
  OptionEmitHeader := False;
  RestoreProjectDependencies(ProjConfig);

  // Load paths declared in the 'paths' section of delsafe.json
  For J := 0 To High(ProjConfig.PathsDelSafe) Do
    If ProjConfig.PathsDelSafe[J] <> '' Then
      GlobalIncludePaths.Add(ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.PathsDelSafe[J]));
  For J := 0 To High(ProjConfig.PathsCIncludes) Do
    If ProjConfig.PathsCIncludes[J] <> '' Then
      GlobalIncludePaths.Add(ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.PathsCIncludes[J]));
  For J := 0 To High(ProjConfig.PathsCSources) Do
    If ProjConfig.PathsCSources[J] <> '' Then
      GlobalCSources.Add(ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.PathsCSources[J]));
  For J := 0 To High(ProjConfig.PathsPascalUnits) Do
    If ProjConfig.PathsPascalUnits[J] <> '' Then
      GlobalPascalUnitPaths.Add(ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.PathsPascalUnits[J]));
  For J := 0 To High(ProjConfig.PathsLibDirs) Do
    If ProjConfig.PathsLibDirs[J] <> '' Then
      GlobalLibDirs.Add(ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.PathsLibDirs[J]));
  For J := 0 To High(ProjConfig.PathsLibs) Do
    If ProjConfig.PathsLibs[J] <> '' Then
      AddUniqueLprStr(GlobalLibs, ProjConfig.PathsLibs[J]);
  For J := 0 To High(ProjConfig.PathsSharedLibs) Do
    If ProjConfig.PathsSharedLibs[J] <> '' Then
      AddUniqueLprStr(GlobalSharedLibs, ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.PathsSharedLibs[J]));
  For J := 0 To High(ProjConfig.SystemLibs) Do
    AddUniqueLprStr(GlobalSystemLibs, ProjConfig.SystemLibs[J]);
  For J := 0 To High(ProjConfig.PascalPackages) Do
    AddUniqueLprStr(GlobalPascalPackages, ProjConfig.PascalPackages[J]);
  If Not ProjConfig.BundleDlls Then
    GlobalBundleDlls := False;
  CollectTransitiveNativeDeps(ProjConfig, GlobalSystemLibs, GlobalPascalPackages,
                              GlobalIncludePaths, GlobalIncludePaths, GlobalCSources,
                              GlobalPascalUnitPaths, GlobalLibDirs, GlobalLibs, GlobalSharedLibs);

  // Load output settings declared in the 'outputs' section of delsafe.json
  If (GlobalOutBinDir = '') And (ProjConfig.Outputs.BinDir <> '') Then
    GlobalOutBinDir := ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.Outputs.BinDir);
  If (GlobalOutPascalSrcDir = '') And (ProjConfig.Outputs.PascalSrcDir <> '') Then
    GlobalOutPascalSrcDir := ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.Outputs.PascalSrcDir);
  If (GlobalOutPascalUnitDir = '') And (ProjConfig.Outputs.PascalUnitDir <> '') Then
    GlobalOutPascalUnitDir := ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.Outputs.PascalUnitDir);
  If (GlobalOutCSrcDir = '') And (ProjConfig.Outputs.CSrcDir <> '') Then
    GlobalOutCSrcDir := ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.Outputs.CSrcDir);
  If ProjConfig.Outputs.AsUnit Then
    GlobalAsUnit := True;
  If (Not GlobalFreestandingExplicit) And SameText(ProjConfig.Profile, 'freestanding') Then
    GlobalFreestanding := True;

  // Apply CLI overrides (--target=c, --os=linux, --arch=aarch64, -o, -I, -Fu, etc.)
  HasCliOutExe := False;
  I := 2;
  While I <= ParamCount Do
  Begin
    Arg := ParamStr(I);
    If (Arg = '-p') Or (Arg = '--package') Then
      Inc(I) // Skip value consumed by workspace member selector
    Else If (Pos('--package=', Arg) = 1) Or (Arg = '--workspace') Or (Arg = '--all') Then
      // Consumed by workspace selector
    Else If ParsePathFlag(Arg, I) Then
      // Consumed by the path flag
    Else If (Arg = '--target=pascal') Or (Arg = '--backend=pascal') Or (Arg = '--backend=fpc') Then
    Begin
      OptionTargetPascal := True;
      GlobalTargetKind := 'pascal';
      GlobalTargetExplicit := True;
    End
    Else If (Arg = '--target=c') Or (Arg = '--backend=c') Or (Arg = '--backend=c99') Then
    Begin
      OptionTargetPascal := False;
      GlobalTargetKind := 'c';
      GlobalTargetExplicit := True;
    End
    Else If (Arg = '--target=wasm') Or (Arg = '--backend=wasm') Then
    Begin
      OptionTargetPascal := False;
      GlobalTargetKind := 'wasm';
      GlobalTargetExplicit := True;
    End
    Else If (Arg = '--target=js') Or (Arg = '--backend=js') Then
    Begin
      OptionTargetPascal := False;
      GlobalTargetKind := 'js';
      GlobalTargetExplicit := True;
    End
    Else If Arg = '--check-only' Then OptionCheckOnly := True
    Else If Arg = '--incremental' Then OptionIncremental := True
    Else If Arg = '--no-incremental' Then OptionIncremental := False
    Else If Arg = '--force' Then OptionForce := True
    Else If (Arg = '--lib') Or (Arg = '--shared') Then OptionSharedLib := True
    Else If Arg = '--emit-header' Then OptionEmitHeader := True
    Else If Arg = '--release' Then
    Begin
      OptionRelease := True;
      OptionOptimize := True;
    End
    Else If (Arg = '--opt') Or (Arg = '-O') Then OptionOptimize := True
    Else If (Arg = '--emit-json-diag') Or (Arg = '--emit-json-diagnostics') Then OptionJSONDiag := True
    Else If Arg = '-o' Then
    Begin
      Inc(I);
      If I <= ParamCount Then
      Begin
        OutputExe := ParamStr(I);
        HasCliOutExe := True;
      End;
    End;
    Inc(I);
  End;

  If ForceCheckOnly Then
  Begin
    OptionCheckOnly := True;
    IsRunCmd := False;
  End;

  If (GlobalTargetTriple = '') And (ProjConfig.TargetTriple <> '') Then
    GlobalTargetTriple := ProjConfig.TargetTriple;
  If (GlobalTargetOS = '') And (ProjConfig.TargetOS <> '') Then
    GlobalTargetOS := ProjConfig.TargetOS;
  If (GlobalTargetArch = '') And (ProjConfig.TargetArch <> '') Then
    GlobalTargetArch := ProjConfig.TargetArch;
  If (GlobalTargetLibc = '') And (ProjConfig.TargetLibc <> '') Then
    GlobalTargetLibc := ProjConfig.TargetLibc;
  If (GlobalSysroot = '') And (ProjConfig.Sysroot <> '') Then
    GlobalSysroot := ProjConfig.Sysroot;
  If (GlobalCrossTool = '') And (ProjConfig.CrossTool <> '') Then
    GlobalCrossTool := ProjConfig.CrossTool;
  If (GlobalDockerImage = '') And (ProjConfig.DockerImage <> '') Then
    GlobalDockerImage := ProjConfig.DockerImage;
  If (GlobalVcpkgTriplet = '') And (ProjConfig.VcpkgTriplet <> '') Then
    GlobalVcpkgTriplet := ProjConfig.VcpkgTriplet;
  If (Not GlobalStaticExplicit) And ProjConfig.StaticLink Then
    GlobalStaticLink := True;

  If (ProjConfig.ProjectType = 'cdylib') Or ((ProjConfig.ProjectType = 'lib') And (Not GlobalAsUnit)) Then
    OptionSharedLib := True;

  If (GlobalOutBinDir <> '') And (OutputExe = ProjConfig.RootDir + PathDelim + StringReplace(ProjConfig.Output, '/', PathDelim, [rfReplaceAll])) Then
    OutputExe := IncludeTrailingPathDelimiter(GlobalOutBinDir) + ExtractFileName(OutputExe);

  If Not ResolveCrossTargetSpec(GlobalTargetOS, GlobalTargetArch, GlobalTargetTriple,
                                GlobalTargetLibc, GlobalSysroot, GlobalCrossTool,
                                GlobalStaticLink, GlobalDockerImage, BuildCrossSpec, BuildCrossErr) Then
  Begin
    If PrintBannerNow And (Not OptionJSONDiag) Then PrintBanner;
    WriteLn(ErrOutput, 'Error: ', BuildCrossErr);
    Halt(1);
  End;

  If (Not HasCliOutExe) And (Not ProjConfig.HasExplicitOutput) Then
    OutputExe := FormatCrossOutputPath(OutputExe, GlobalTargetKind, BuildCrossSpec, OptionSharedLib, GlobalFreestanding);

  If PrintBannerNow And (Not OptionJSONDiag) Then
    PrintBanner;

  Try
    If Length(ProjConfig.Targets) > 0 Then
    Begin
      For J := 0 To High(ProjConfig.Targets) Do
      Begin
        TargetEntry := ProjConfig.RootDir + PathDelim + StringReplace(ProjConfig.Targets[J].Entry, '/', PathDelim, [rfReplaceAll]);
        TargetOut := ProjConfig.RootDir + PathDelim + StringReplace(ProjConfig.Targets[J].Output, '/', PathDelim, [rfReplaceAll]);
        If Not OptionJSONDiag Then
        Begin
          WriteLn('');
          WriteLn(Format('==> Compiling Target [%s] (%s): "%s"', [ProjConfig.Targets[J].Name, ProjConfig.Targets[J].Target, ProjConfig.Targets[J].Entry]));
        End;
        TargetBackend := LowerCase(ProjConfig.Targets[J].Backend);
        If (TargetBackend = 'gcc') Or (TargetBackend = 'clang') Then
          TargetCC := TargetBackend
        Else
          TargetCC := ProjConfig.CCompiler;

        TargetIsLib := (ProjConfig.Targets[J].TargetType = 'cdylib') Or (ProjConfig.Targets[J].TargetType = 'lib') Or OptionSharedLib;

        SavedOS := GlobalTargetOS; SavedArch := GlobalTargetArch; SavedTriple := GlobalTargetTriple;
        SavedLibc := GlobalTargetLibc; SavedSysroot := GlobalSysroot;
        SavedCrossTool := GlobalCrossTool; SavedDockerImg := GlobalDockerImage;
        SavedStatic := GlobalStaticLink;
        Try
          If (SavedOS = '') And (ProjConfig.Targets[J].TargetOS <> '') Then GlobalTargetOS := ProjConfig.Targets[J].TargetOS;
          If (SavedArch = '') And (ProjConfig.Targets[J].TargetArch <> '') Then GlobalTargetArch := ProjConfig.Targets[J].TargetArch;
          If (SavedTriple = '') And (ProjConfig.Targets[J].TargetTriple <> '') Then GlobalTargetTriple := ProjConfig.Targets[J].TargetTriple;
          If (SavedLibc = '') And (ProjConfig.Targets[J].TargetLibc <> '') Then GlobalTargetLibc := ProjConfig.Targets[J].TargetLibc;
          If (SavedSysroot = '') And (ProjConfig.Targets[J].Sysroot <> '') Then GlobalSysroot := ProjConfig.Targets[J].Sysroot;
          If (SavedCrossTool = '') And (ProjConfig.Targets[J].CrossTool <> '') Then GlobalCrossTool := ProjConfig.Targets[J].CrossTool;
          If (SavedDockerImg = '') And (ProjConfig.Targets[J].DockerImage <> '') Then GlobalDockerImage := ProjConfig.Targets[J].DockerImage;
          If (Not GlobalStaticExplicit) Then GlobalStaticLink := ProjConfig.Targets[J].StaticLink;

          CompileFile(TargetEntry, ProjConfig.Targets[J].Target, OptionCheckOnly, False,
                      TargetOut, OptionJSONDiag, OptionIncremental, OptionForce,
                      OptionRelease, OptionOptimize, ProjConfig.Targets[J].Backend, TargetCC,
                      TargetIsLib, OptionEmitHeader);
        Finally
          GlobalTargetOS := SavedOS; GlobalTargetArch := SavedArch; GlobalTargetTriple := SavedTriple;
          GlobalTargetLibc := SavedLibc; GlobalSysroot := SavedSysroot;
          GlobalCrossTool := SavedCrossTool; GlobalDockerImage := SavedDockerImg;
          GlobalStaticLink := SavedStatic;
        End;
      End;
    End
    Else
    Begin
      CompileFile(InputFile, GlobalTargetKind, OptionCheckOnly, False,
                  OutputExe, OptionJSONDiag, OptionIncremental, OptionForce,
                  OptionRelease, OptionOptimize, GlobalBackendOverride, ProjConfig.CCompiler,
                  OptionSharedLib, OptionEmitHeader);
    End;

    If IsRunCmd And Not OptionCheckOnly Then
    Begin
      If BuildCrossSpec.IsForeign Then
      Begin
        WriteLn('');
        WriteLn(Format('Warning: Cannot execute cross-compiled "%s" binary directly on host "%s".',
          [BuildCrossSpec.Triple, GetHostOSName + '/' + GetHostArchName]));
        WriteLn('Deploy the binary to a matching target environment: ', OutputExe);
      End
      Else If OptionSharedLib Or (LowerCase(ExtractFileExt(OutputExe)) = '.dll') Or (LowerCase(ExtractFileExt(OutputExe)) = '.so') Or (LowerCase(ExtractFileExt(OutputExe)) = '.dylib') Or GlobalAsUnit Or (GlobalTargetKind = 'wasm') Or (GlobalTargetKind = 'js') Then
      Begin
        WriteLn('');
        WriteLn('Warning: Project compiled as a shared library, unit, or Web module.');
        WriteLn('Shared libraries do not have a direct native executable entry point for "run".');
      End
      Else
      Begin
        WriteLn('');
        WriteLn('--------------------------------------------------------');
        WriteLn(' Running: ' + ExtractFileName(OutputExe));
        WriteLn('--------------------------------------------------------');
        RunExitCode := ExecuteProcess(OutputExe, '');
        If RunExitCode <> 0 Then
        Begin
          {$IFDEF MSWINDOWS}
          If RunExitCode = -1073741515 Then
            DiagnoseMissingDllsForBinary(OutputExe, DetectToolchain, '');
          {$ENDIF}
          Halt(RunExitCode);
        End;
      End;
    End;
  Except
    on E: Exception Do
    Begin
      ReportCLIException(E, InputFile, OptionJSONDiag);
      Halt(1);
    End;
  End;
End;

Function IsExcludedScanDir(Const DirName: String): Boolean;
Var
  LowName: string;
Begin
  LowName := LowerCase(DirName);
  Result := (LowName = '.') Or (LowName = '..') Or
            (LowName = '.git') Or (LowName = 'bin') Or
            (LowName = 'build') Or (LowName = 'generated') Or
            (LowName = '.delsafe') Or (LowName = 'node_modules') Or
            (LowName = 'fixtures');
End;

Procedure CollectDelSafeSourceFiles(Const RootDir: String; OutFiles: TStringList);
Var
  SR: TSearchRec;
  CleanRoot, FullPath: string;
Begin
  CleanRoot := IncludeTrailingPathDelimiter(RootDir);
  If FindFirst(CleanRoot + '*.dels', faAnyFile, SR) = 0 Then
  Begin
    Try
      Repeat
        If (SR.Attr And faDirectory) = 0 Then
          OutFiles.Add(CleanRoot + SR.Name);
      Until FindNext(SR) <> 0;
    Finally
      SysUtils.FindClose(SR);
    End;
  End;

  If FindFirst(CleanRoot + '*', faDirectory, SR) = 0 Then
  Begin
    Try
      Repeat
        If ((SR.Attr And faDirectory) <> 0) And (Not IsExcludedScanDir(SR.Name)) Then
        Begin
          FullPath := CleanRoot + SR.Name;
          CollectDelSafeSourceFiles(FullPath, OutFiles);
        End;
      Until FindNext(SR) <> 0;
    Finally
      SysUtils.FindClose(SR);
    End;
  End;
End;

Procedure HandleCheckCommand;
Var
  I, CheckedCount, FailedCount: Integer;
  Arg, TargetPath, WsPkgFilter, WsMemberDir, WsOrigDir: string;
  OptionJSONDiag, OptionQuiet, WsAllFlag: Boolean;
  Files: TStringList;
  StartMs: QWord;
  ProjConfig, WsMemberCfg: TDelSafeProjectConfig;
  WsMemberDirs: TStringList;
Begin
  OptionJSONDiag := False;
  OptionQuiet := False;
  TargetPath := '';
  WsPkgFilter := '';
  WsAllFlag := False;

  I := 2;
  While I <= ParamCount Do
  Begin
    Arg := ParamStr(I);
    If (Arg = '-h') Or (Arg = '--help') Then
    Begin
      WriteLn('Usage: delsafec check [file.dels | dir] [options]');
      WriteLn('');
      WriteLn('Run syntax, type, borrow checking, and optional SMT contract verification');
      WriteLn('without invoking Free Pascal, GCC/Clang codegen, or linking.');
      WriteLn('');
      WriteLn('Options:');
      WriteLn('  -p, --package <name>  Check a specific workspace member');
      WriteLn('  --workspace, --all    Check all members of a workspace');
      WriteLn('  --target=<name>       Check semantics for target (pascal, c, wasm, js)');
      WriteLn('  --verify              Run formal SMT contract verification (Z3 / cvc5)');
      WriteLn('  --solver=<name>       Select SMT solver (auto, z3, cvc5)');
      WriteLn('  --emit-smt            Print generated SMT-LIB 2 queries');
      WriteLn('  --timeout=<ms>        SMT solver timeout per obligation');
      WriteLn('  --freestanding        Check under freestanding / no-RTL profile');
      WriteLn('  --hosted              Check under hosted OS/RTL profile');
      WriteLn('  --emit-json-diag      Emit structured JSON diagnostics');
      WriteLn('  -q, --quiet           Suppress progress messages');
      WriteLn('  -I <dir>              Add module search directory');
      Halt(0);
    End
    Else If ParsePathFlag(Arg, I) Then
      // Consumed by ParsePathFlag
    Else If (Arg = '--emit-json-diag') Or (Arg = '--emit-json-diagnostics') Then
      OptionJSONDiag := True
    Else If (Arg = '-q') Or (Arg = '--quiet') Then
      OptionQuiet := True
    Else If (Arg = '-p') Or (Arg = '--package') Then
    Begin
      Inc(I);
      If I <= ParamCount Then WsPkgFilter := ParamStr(I);
    End
    Else If Pos('--package=', Arg) = 1 Then
      WsPkgFilter := Copy(Arg, 11, Length(Arg))
    Else If (Arg = '--workspace') Or (Arg = '--all') Then
      WsAllFlag := True
    Else If (Length(Arg) > 0) And (Arg[1] <> '-') And (TargetPath = '') Then
      TargetPath := Arg;
    Inc(I);
  End;

  StartMs := GetTickCount64;

  // 1. Single file mode
  If (TargetPath <> '') And FileExists(TargetPath) And (Not DirectoryExists(TargetPath)) Then
  Begin
    ApplyNearestProjectContext(TargetPath, ProjConfig);
    If (Not OptionJSONDiag) And (Not OptionQuiet) Then
      PrintBanner;
    Try
      CompileFile(TargetPath, GlobalTargetKind, True, False, '',
                  OptionJSONDiag Or OptionQuiet, False, False, False, False,
                  GlobalBackendOverride, GlobalCCompiler, False, False);
      If (Not OptionJSONDiag) And (Not OptionQuiet) Then
        WriteLn(Format('Check completed: "%s" OK (%d ms).', [TargetPath, GetTickCount64 - StartMs]));
      Halt(0);
    Except
      on E: Exception Do
      Begin
        ReportCLIException(E, TargetPath, OptionJSONDiag);
        Halt(1);
      End;
    End;
  End;

  // 2. Directory mode
  If (TargetPath <> '') And DirectoryExists(TargetPath) Then
  Begin
    ApplyNearestProjectContext(TargetPath, ProjConfig);
    If (Not OptionJSONDiag) And (Not OptionQuiet) Then
      PrintBanner;
    Files := TStringList.Create;
    Files.Sorted := True;
    CheckedCount := 0;
    FailedCount := 0;
    Try
      CollectDelSafeSourceFiles(TargetPath, Files);
      If Files.Count = 0 Then
      Begin
        WriteLn(ErrOutput, Format('No .dels source files found in "%s".', [TargetPath]));
        Halt(1);
      End;
      For I := 0 To Files.Count - 1 Do
      Begin
        Inc(CheckedCount);
        Try
          CompileFile(Files[I], GlobalTargetKind, True, False, '',
                      True, False, False, False, False,
                      GlobalBackendOverride, GlobalCCompiler, False, False);
          If (Not OptionJSONDiag) And (Not OptionQuiet) Then
            WriteLn('  [OK]   ' + Files[I]);
        Except
          on E: Exception Do
          Begin
            Inc(FailedCount);
            If Not OptionJSONDiag Then
              WriteLn('  [FAIL] ' + Files[I]);
            ReportCLIException(E, Files[I], OptionJSONDiag);
          End;
        End;
      End;
      If (Not OptionJSONDiag) And (Not OptionQuiet) Then
      Begin
        WriteLn('--------------------------------------------------------');
        WriteLn(Format('Checked %d file(s): %d passed | %d failed (%d ms).',
          [CheckedCount, CheckedCount - FailedCount, FailedCount, GetTickCount64 - StartMs]));
      End;
      If FailedCount > 0 Then
        Halt(1);
      Halt(0);
    Finally
      Files.Free;
    End;
  End;

  If TargetPath <> '' Then
  Begin
    If OptionJSONDiag Then
      WriteLn(GenerateJSONDiagnostic(TargetPath, 'Error', 'E0001',
              Format('File or directory not found: "%s"', [TargetPath]), 0, 0))
    Else
      WriteLn(ErrOutput, Format('Error: File or directory not found: "%s"', [TargetPath]));
    Halt(1);
  End;

  // 3. Project / Workspace mode
  If Not LoadProjectConfig(ProjConfig) Then
  Begin
    If OptionJSONDiag Then
      WriteLn(GenerateJSONDiagnostic('', 'Error', 'E0001',
              'No "delsafe.json" found and no file/directory specified for "delsafec check".', 0, 0))
    Else
    Begin
      PrintBanner;
      WriteLn(ErrOutput, 'Error: No "delsafe.json" found in the current directory or parent folders.');
      WriteLn(ErrOutput, 'Usage: delsafec check [file.dels | dir] [options]');
    End;
    Halt(1);
  End;

  If ProjConfig.HasWorkspace Then
  Begin
    GlobalWorkspaceRoot := ProjConfig.RootDir;
    GlobalBuildCacheRoot := ProjConfig.RootDir;
    If (Not OptionJSONDiag) And (Not OptionQuiet) Then PrintBanner;
    WsOrigDir := GetCurrentDir;
    WsMemberDirs := TStringList.Create;
    Try
      Try
        If WsPkgFilter <> '' Then
        Begin
          If Not ResolveWorkspaceMemberByName(ProjConfig, WsPkgFilter, WsMemberDir) Then
            raise Exception.CreateFmt('Workspace member "%s" not found in "%s".', [WsPkgFilter, ProjConfig.ConfigFile]);
          If Not LoadProjectConfigFromFile(WsMemberDir + PathDelim + 'delsafe.json', WsMemberCfg) Then
            raise Exception.CreateFmt('Could not load manifest for workspace member "%s".', [WsPkgFilter]);
          If (Not OptionJSONDiag) And (Not OptionQuiet) Then
            WriteLn(Format('==> [Workspace] Checking member "%s" (%s)...', [WsMemberCfg.Name, WsMemberDir]));
          SetCurrentDir(WsMemberDir);
          Try
            ExecuteSingleProjectBuildOrRun(WsMemberCfg, False, False, True);
          Finally
            SetCurrentDir(WsOrigDir);
          End;
        End
        Else
        Begin
          ResolveWorkspaceMembers(ProjConfig, WsMemberDirs,
            (Not WsAllFlag) And (Length(ProjConfig.WorkspaceDefaultMembers) > 0));
          If WsMemberDirs.Count = 0 Then
            raise Exception.Create('No workspace members resolved in "delsafe.json".');
          For I := 0 To WsMemberDirs.Count - 1 Do
          Begin
            If Not LoadProjectConfigFromFile(WsMemberDirs[I] + PathDelim + 'delsafe.json', WsMemberCfg) Then
              Continue;
            If (Not OptionJSONDiag) And (Not OptionQuiet) Then
            Begin
              WriteLn('');
              WriteLn(Format('==> [Workspace %d/%d] Checking "%s" (%s)...',
                [I + 1, WsMemberDirs.Count, WsMemberCfg.Name, WsMemberDirs[I]]));
            End;
            SetCurrentDir(WsMemberDirs[I]);
            Try
              ExecuteSingleProjectBuildOrRun(WsMemberCfg, False, False, True);
            Finally
              SetCurrentDir(WsOrigDir);
            End;
          End;
          If Not ProjConfig.IsVirtualWorkspace Then
          Begin
            If (Not OptionJSONDiag) And (Not OptionQuiet) Then
            Begin
              WriteLn('');
              WriteLn(Format('==> [Workspace Root] Checking "%s"...', [ProjConfig.Name]));
            End;
            ExecuteSingleProjectBuildOrRun(ProjConfig, False, False, True);
          End;
        End;
        If (Not OptionJSONDiag) And (Not OptionQuiet) Then
          WriteLn(Format('Workspace check passed in %d ms.', [GetTickCount64 - StartMs]));
        Halt(0);
      Except
        on E: Exception Do
        Begin
          WriteLn(ErrOutput, 'Workspace Check Error: ', E.Message);
          Halt(1);
        End;
      End;
    Finally
      WsMemberDirs.Free;
    End;
  End;

  GlobalBuildCacheRoot := GetEffectiveBuildCacheRoot(ProjConfig);
  GlobalWorkspaceRoot := ProjConfig.WorkspaceRootDir;
  ExecuteSingleProjectBuildOrRun(ProjConfig, False, Not OptionQuiet, True);
  If (Not OptionJSONDiag) And (Not OptionQuiet) Then
    WriteLn(Format('Project check passed in %d ms.', [GetTickCount64 - StartMs]));
  Halt(0);
End;

Function IsExcludedWatchDir(Const DirName: String): Boolean;
Var
  LowName: string;
Begin
  LowName := LowerCase(DirName);
  Result := (LowName = '.') Or (LowName = '..') Or
            (LowName = '.git') Or (LowName = 'bin') Or
            (LowName = 'build') Or (LowName = 'generated') Or
            (LowName = '.delsafe') Or (LowName = 'node_modules');
End;

Procedure AddWatchDirEntries(Const DirPath: String; Snapshot: TStringList);
Var
  SR: TSearchRec;
  CleanDir, FullPath, LowExt, LowName: string;
Begin
  CleanDir := IncludeTrailingPathDelimiter(DirPath);
  If FindFirst(CleanDir + '*', faAnyFile, SR) = 0 Then
  Begin
    Try
      Repeat
        If (SR.Attr And faDirectory) <> 0 Then
        Begin
          If Not IsExcludedWatchDir(SR.Name) Then
            AddWatchDirEntries(CleanDir + SR.Name, Snapshot);
        End
        Else
        Begin
          LowName := LowerCase(SR.Name);
          LowExt := LowerCase(ExtractFileExt(SR.Name));
          If (LowExt = '.dels') Or (LowName = 'delsafe.json') Then
          Begin
            FullPath := ExpandFileName(CleanDir + SR.Name);
            Snapshot.Add(FullPath + '=' + IntToStr(SR.Time) + ':' + IntToStr(SR.Size));
          End;
        End;
      Until FindNext(SR) <> 0;
    Finally
      SysUtils.FindClose(SR);
    End;
  End;
End;

Procedure CollectWatchSnapshot(WatchRoots: TStrings; Snapshot: TStringList);
Var
  I: Integer;
  Root, FullRoot: string;
  SR: TSearchRec;
Begin
  Snapshot.Clear;
  Snapshot.Sorted := True;
  Snapshot.Duplicates := dupIgnore;
  For I := 0 To WatchRoots.Count - 1 Do
  Begin
    Root := Trim(WatchRoots[I]);
    If Root = '' Then Continue;
    If FileExists(Root) And (Not DirectoryExists(Root)) Then
    Begin
      FullRoot := ExpandFileName(Root);
      If FindFirst(FullRoot, faAnyFile, SR) = 0 Then
      Begin
        Try
          Snapshot.Add(FullRoot + '=' + IntToStr(SR.Time) + ':' + IntToStr(SR.Size));
        Finally
          SysUtils.FindClose(SR);
        End;
      End;
    End
    Else If DirectoryExists(Root) Then
      AddWatchDirEntries(Root, Snapshot);
  End;
End;

Function DiffWatchSnapshots(OldSnap, NewSnap, ChangedNames: TStrings): Boolean;
Var
  I, J: Integer;
  Key, OldVal, NewVal: string;
Begin
  Result := False;
  ChangedNames.Clear;
  I := 0;
  J := 0;
  While (I < OldSnap.Count) Or (J < NewSnap.Count) Do
  Begin
    If I >= OldSnap.Count Then
    Begin
      Key := NewSnap.Names[J];
      ChangedNames.Add(ExtractFileName(Key));
      Result := True;
      Inc(J);
    End
    Else If J >= NewSnap.Count Then
    Begin
      Key := OldSnap.Names[I];
      ChangedNames.Add(ExtractFileName(Key));
      Result := True;
      Inc(I);
    End
    Else If OldSnap.Names[I] = NewSnap.Names[J] Then
    Begin
      OldVal := OldSnap.ValueFromIndex[I];
      NewVal := NewSnap.ValueFromIndex[J];
      If OldVal <> NewVal Then
      Begin
        ChangedNames.Add(ExtractFileName(OldSnap.Names[I]));
        Result := True;
      End;
      Inc(I);
      Inc(J);
    End
    Else If OldSnap.Names[I] < NewSnap.Names[J] Then
    Begin
      ChangedNames.Add(ExtractFileName(OldSnap.Names[I]));
      Result := True;
      Inc(I);
    End
    Else
    Begin
      ChangedNames.Add(ExtractFileName(NewSnap.Names[J]));
      Result := True;
      Inc(J);
    End;
  End;
End;

Function RunChildProcessInheritStdIO(Const ExePath: String; Args: TStrings): Integer;
Var
  Proc: TProcess;
  I: Integer;
Begin
  Proc := TProcess.Create(nil);
  Try
    Proc.Executable := ExePath;
    If Assigned(Args) Then
      For I := 0 To Args.Count - 1 Do
        Proc.Parameters.Add(Args[I]);
    Proc.Options := [poWaitOnExit];
    Proc.Execute;
    Result := Proc.ExitStatus;
  Finally
    Proc.Free;
  End;
End;

Procedure HandleWatchCommand;
Var
  I, IntervalMs, MaxRuns, RunCount, LastExitCode: Integer;
  Arg, WatchMode, ExplicitTarget, ProjRoot, Dummy, TimeStr, SummaryFiles: string;
  ClearScreen, ModeChosen, SkippedTarget: Boolean;
  ForwardArgs, WatchRoots, PrevSnap, CurSnap, ChangedNames, ChildArgs, EmptyArgs: TStringList;

  Function ExecuteWatchPass: Integer;
  Var
    K: Integer;
    TmpExe, PassTime: string;
    PassStart: QWord;
  Begin
    If ClearScreen Then
      Write(#27'[2J'#27'[H');
    PassStart := GetTickCount64;
    ChildArgs.Clear;
    If (WatchMode = 'run') And (ExplicitTarget <> '') And
       FileExists(ExplicitTarget) And (Not DirectoryExists(ExplicitTarget)) And
       (Not FileExists(GetCurrentDir + PathDelim + 'delsafe.json')) Then
    Begin
      TmpExe := IncludeTrailingPathDelimiter(GetTempDir(False)) +
                'delsafe_watch_' + ChangeFileExt(ExtractFileName(ExplicitTarget), '')
                {$IFDEF MSWINDOWS} + '.exe' {$ENDIF};
      ChildArgs.Add(ExplicitTarget);
      ChildArgs.Add('-o');
      ChildArgs.Add(TmpExe);
      SkippedTarget := False;
      For K := 0 To ForwardArgs.Count - 1 Do
      Begin
        If (Not SkippedTarget) And (ForwardArgs[K] = ExplicitTarget) Then
        Begin
          SkippedTarget := True;
          Continue;
        End;
        ChildArgs.Add(ForwardArgs[K]);
      End;
      Result := RunChildProcessInheritStdIO(GetCompilerExecutablePath, ChildArgs);
      If Result = 0 Then
      Begin
        Result := RunChildProcessInheritStdIO(TmpExe, EmptyArgs);
        {$IFDEF MSWINDOWS}
        If Result = -1073741515 Then
          DiagnoseMissingDllsForBinary(TmpExe, DetectToolchain, '');
        {$ENDIF}
      End;
    End
    Else
    Begin
      ChildArgs.Add(WatchMode);
      For K := 0 To ForwardArgs.Count - 1 Do
        ChildArgs.Add(ForwardArgs[K]);
      Result := RunChildProcessInheritStdIO(GetCompilerExecutablePath, ChildArgs);
    End;

    DateTimeToString(PassTime, 'hh:nn:ss', Now);
    If Result = 0 Then
      WriteLn(Format('[%s] [WATCH] Passed in %d ms', [PassTime, GetTickCount64 - PassStart]))
    Else
      WriteLn(Format('[%s] [WATCH] Failed (exit code %d) in %d ms', [PassTime, Result, GetTickCount64 - PassStart]));
  End;

Begin
  WatchMode := 'check';
  ModeChosen := False;
  ExplicitTarget := '';
  IntervalMs := 300;
  MaxRuns := 0;
  ClearScreen := False;
  ForwardArgs := TStringList.Create;
  WatchRoots := TStringList.Create;
  PrevSnap := TStringList.Create;
  CurSnap := TStringList.Create;
  ChangedNames := TStringList.Create;
  ChildArgs := TStringList.Create;
  EmptyArgs := TStringList.Create;
  Try
    I := 2;
    While I <= ParamCount Do
    Begin
      Arg := ParamStr(I);
      If (Not ModeChosen) And ((Arg = '-h') Or (Arg = '--help')) Then
      Begin
        WriteLn('Usage: delsafec watch [check|run|test|build] [target] [options]');
        WriteLn('');
        WriteLn('Watch .dels and delsafe.json files and re-run check, run, test, or build on save.');
        WriteLn('');
        WriteLn('Watcher Options:');
        WriteLn('  --interval=<ms>     Polling interval in milliseconds (default: 300, range 50..10000)');
        WriteLn('  --once              Run once and exit with child exit code');
        WriteLn('  --max-runs=<N>      Stop automatically after N runs');
        WriteLn('  --watch-dir=<dir>   Add an extra directory or file to watch');
        WriteLn('  --clear             Clear terminal before each run');
        WriteLn('');
        WriteLn('All other flags and positional arguments are forwarded to the inner command.');
        Halt(0);
      End
      Else If Pos('--interval=', Arg) = 1 Then
      Begin
        IntervalMs := StrToIntDef(Copy(Arg, 12, Length(Arg)), 300);
        If IntervalMs < 50 Then IntervalMs := 50;
        If IntervalMs > 10000 Then IntervalMs := 10000;
      End
      Else If Arg = '--once' Then
        MaxRuns := 1
      Else If Pos('--max-runs=', Arg) = 1 Then
        MaxRuns := StrToIntDef(Copy(Arg, 12, Length(Arg)), 0)
      Else If Pos('--watch-dir=', Arg) = 1 Then
        WatchRoots.Add(Copy(Arg, 13, Length(Arg)))
      Else If Arg = '--clear' Then
        ClearScreen := True
      Else If (Not ModeChosen) And (Length(Arg) > 0) And (Arg[1] <> '-') Then
      Begin
        If (LowerCase(Arg) = 'check') Or (LowerCase(Arg) = 'run') Or
           (LowerCase(Arg) = 'test') Or (LowerCase(Arg) = 'build') Then
        Begin
          WatchMode := LowerCase(Arg);
          ModeChosen := True;
        End
        Else If EndsWithLower(Arg, '.dels') Or FileExists(Arg) Or DirectoryExists(Arg) Then
        Begin
          WatchMode := 'check';
          ModeChosen := True;
          ExplicitTarget := Arg;
          ForwardArgs.Add(Arg);
        End
        Else
        Begin
          ModeChosen := True;
          ForwardArgs.Add(Arg);
        End;
      End
      Else
      Begin
        If (ExplicitTarget = '') And (Length(Arg) > 0) And (Arg[1] <> '-') And
           (EndsWithLower(Arg, '.dels') Or FileExists(Arg) Or DirectoryExists(Arg)) Then
          ExplicitTarget := Arg;
        ForwardArgs.Add(Arg);
      End;
      Inc(I);
    End;

    If ExplicitTarget <> '' Then
    Begin
      WatchRoots.Add(ExplicitTarget);
      If FileExists(ExplicitTarget) And (Not DirectoryExists(ExplicitTarget)) Then
      Begin
        If FindProjectRoot(ProjRoot, Dummy) Then
          WatchRoots.Add(ProjRoot)
        Else If ExtractFileDir(ExpandFileName(ExplicitTarget)) <> '' Then
          WatchRoots.Add(ExtractFileDir(ExpandFileName(ExplicitTarget)));
      End;
    End
    Else If FindProjectRoot(ProjRoot, Dummy) Then
      WatchRoots.Add(ProjRoot)
    Else
      WatchRoots.Add(GetCurrentDir);

    PrintBanner;
    WriteLn(Format('Watching mode "%s" (interval: %d ms). Press Ctrl+C to stop.', [WatchMode, IntervalMs]));
    For I := 0 To WatchRoots.Count - 1 Do
      WriteLn('  Root: ' + WatchRoots[I]);
    WriteLn('');

    CollectWatchSnapshot(WatchRoots, PrevSnap);
    RunCount := 0;
    Inc(RunCount);
    LastExitCode := ExecuteWatchPass;
    If (MaxRuns > 0) And (RunCount >= MaxRuns) Then
      Halt(LastExitCode);

    While True Do
    Begin
      Sleep(IntervalMs);
      CollectWatchSnapshot(WatchRoots, CurSnap);
      If DiffWatchSnapshots(PrevSnap, CurSnap, ChangedNames) Then
      Begin
        // Snapshot updated BEFORE execution so edits made during build trigger another pass
        PrevSnap.Assign(CurSnap);
        SummaryFiles := '';
        For I := 0 To ChangedNames.Count - 1 Do
        Begin
          If I >= 4 Then
          Begin
            SummaryFiles := SummaryFiles + Format(' (+%d more)', [ChangedNames.Count - 4]);
            Break;
          End;
          If SummaryFiles <> '' Then SummaryFiles := SummaryFiles + ', ';
          SummaryFiles := SummaryFiles + ChangedNames[I];
        End;
        DateTimeToString(TimeStr, 'hh:nn:ss', Now);
        WriteLn('');
        WriteLn(Format('[%s] [WATCH] Change detected (%s) — re-running "%s"...', [TimeStr, SummaryFiles, WatchMode]));
        Inc(RunCount);
        LastExitCode := ExecuteWatchPass;
        If (MaxRuns > 0) And (RunCount >= MaxRuns) Then
          Halt(LastExitCode);
      End;
    End;
  Finally
    EmptyArgs.Free;
    ChildArgs.Free;
    ChangedNames.Free;
    CurSnap.Free;
    PrevSnap.Free;
    WatchRoots.Free;
    ForwardArgs.Free;
  End;
End;

Var 
  InputFile: string;
  OutputExe: string;
  OptionDumpTokens: Boolean;
  OptionDumpAST: Boolean;
  OptionCheckOnly: Boolean;
  OptionTargetPascal: Boolean;
  OptionJSONDiag: Boolean;
  OptionIncremental: Boolean;
  OptionForce: Boolean;
  OptionRelease: Boolean;
  OptionOptimize: Boolean;
  OptionSharedLib: Boolean;
  OptionEmitHeader: Boolean;
  IsRunCommand, HasCliOutExe, SavedStatic: Boolean;
  SavedOS, SavedArch, SavedTriple, SavedLibc, SavedSysroot, SavedCrossTool, SavedDockerImg, BuildCrossErr: string;
  BuildCrossSpec: TCrossTargetSpec;
  ProjConfig: TDelSafeProjectConfig;
  I, J: Integer;
  Arg: string;
  PkgName, OptPath, OptGit, OptVer, FilterName, SubFilter, SubCmd: string;
  OptRegistry, SearchTerm: string;
  IsDryRun, OptCleanTemplate, TargetIsLib, OptionCompare, OptionJSON: Boolean;
  BenchIters, ProfileRuns: Integer;
  TargetEntry, TargetOut, TargetBackend, TargetCC: string;
  EmitTargetPascal, EmitToStdout, HasTargetSpecified, EmitAsUnit, EmitSilent, EmitWatch: Boolean;
  EmitSource, EmitOut, EmitOutDir, EmitKind, DisplaySrcFile, EmitPkgName: string;
  EmitManifest, EmitRelease, EmitPascalHelpers, EmitLpkFlag, EmitSectionsAsm: Boolean;
  UpgradeOpts: TUpgradeOptions;
  PubOpts: TPublishOptions;
  ConfigArgs: TStringList;
  ConfigExit: Integer;
  OptionTargetAll, OptionDiff, HasExplicitTarget, OkPas, OkC, TestOk: Boolean;
  PasPass, PasFail, PasTotal, CPass, CFail, CTotal: Integer;
  WsPkgFilter, WsMemberDir, WsOrigDir, WsRunnableList: string;
  WsAllFlag, WsJsonDiagFlag, WsAllPassed: Boolean;
  WsMemberDirs, WsTargetDirs: TStringList;
  WsMemberCfg, WsRunCfg: TDelSafeProjectConfig;
  WsPasPassSum, WsPasTotalSum, WsCPassSum, WsCTotalSum, WsDiffPassSum, WsDiffTotalSum, WsMembersTested: Integer;
  WsRunnableCount: Integer;
Begin
  SetMultiByteConversionCodePage(CP_UTF8);
  InitGlobalPaths;
  InputFile := '';
  OutputExe := '';
  OptionDumpTokens := False;
  OptionDumpAST := False;
  OptionCheckOnly := False;
  OptionTargetPascal := True;
  OptionJSONDiag := False;
  OptionIncremental := False;
  OptionForce := False;
  OptionRelease := False;
  OptionOptimize := False;
  OptionSharedLib := False;
  OptionEmitHeader := False;
  IsRunCommand := False;

  // Check --version / -V / version
  If (ParamCount >= 1) And ((LowerCase(ParamStr(1)) = '--version') Or (ParamStr(1) = '-V') Or (LowerCase(ParamStr(1)) = 'version')) Then
    Begin
      PrintVersionInfo;
      Halt(0);
    End;

  // Check lint command: lint [path] [--fix] [--json]
  If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'lint') Then
    Begin
      Try
        HandleLintCommand;
      Except
        on E: Exception Do
          Begin
            WriteLn(ErrOutput, 'Error running linter: ', E.Message);
            Halt(1);
          End;
      End;
    End;

  // Check format command: fmt [path] [--check]
  If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'fmt') Then
    Begin
      PrintBanner;
      Try
        HandleFmtCommand;
        Halt(0);
      Except
        on E: Exception Do
          Begin
            WriteLn(ErrOutput, 'Error formatting: ', E.Message);
            Halt(1);
          End;
      End;
    End;

  // Check documentation command: doc [path] [options]
  If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'doc') Then
    Begin
      PrintBanner;
      Try
        HandleDocCommand;
        Halt(0);
      Except
        on E: Exception Do
          Begin
            WriteLn(ErrOutput, 'Error generating documentation: ', E.Message);
            Halt(1);
          End;
      End;
    End;

  // Check clean command: clean
  If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'clean') Then
    Begin
      PrintBanner;
      Try
        HandleProjectClean();
        Halt(0);
      Except
        on E: Exception Do
          Begin
            WriteLn(ErrOutput, 'Error cleaning project: ', E.Message);
            Halt(1);
          End;
      End;
    End;

  // Check C header emission command: emit-header <file> [options]
  If (ParamCount >= 1) And ((LowerCase(ParamStr(1)) = 'emit-header') Or ((LowerCase(ParamStr(1)) = 'emit') And (ParamCount >= 2) And (LowerCase(ParamStr(2)) = 'header'))) Then
    Begin
      EmitSource := '';
      EmitOut := '';
      I := 2;
      If LowerCase(ParamStr(1)) = 'emit' Then Inc(I);
      While I <= ParamCount Do
        Begin
          Arg := ParamStr(I);
          If (Arg = '-o') And (I + 1 <= ParamCount) Then
            Begin
              Inc(I);
              EmitOut := ParamStr(I);
            End
          Else If Pos('--output=', Arg) = 1 Then
            EmitOut := Copy(Arg, 10, Length(Arg))
          Else If EmitSource = '' Then
            EmitSource := Arg;
          Inc(I);
        End;

      If EmitSource = '' Then
        Begin
          PrintBanner;
          WriteLn(ErrOutput, 'Error: No .dels source file specified.');
          WriteLn('Usage: delsafec emit-header <file.dels> [-o <output.h>]');
          Halt(1);
        End;

      If EmitOut = '' Then
        EmitOut := ChangeFileExt(EmitSource, '.h');

      Try
        HandleEmitHeaderCommand(EmitSource, EmitOut);
        Halt(0);
      Except
        on E: Exception Do
          Begin
            WriteLn(ErrOutput, 'Error generating C header: ', E.Message);
            Halt(1);
          End;
      End;
    End;

  // Check emit command: emit <pascal|c|wasm|runtime> [file] [options]
  If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'emit') Then
    Begin
      EmitTargetPascal := True;
      EmitKind := 'pascal';
      EmitSource := '';
      EmitOut := '';
      EmitOutDir := '';
      EmitToStdout := False;
      EmitAsUnit := False;
      EmitSilent := False;
      EmitWatch := False;
      EmitManifest := False;
      EmitRelease := False;
      EmitPascalHelpers := False;
      EmitLpkFlag := False;
      EmitSectionsAsm := False;
      EmitPkgName := '';
      HasTargetSpecified := False;

      I := 2;
      While I <= ParamCount Do
        Begin
          Arg := ParamStr(I);
          If LowerCase(Arg) = 'pascal' Then
            Begin
              EmitTargetPascal := True;
              EmitKind := 'pascal';
              HasTargetSpecified := True;
            End
          Else If LowerCase(Arg) = 'c' Then
            Begin
              EmitTargetPascal := False;
              EmitKind := 'c';
              HasTargetSpecified := True;
            End
          Else If LowerCase(Arg) = 'wasm' Then
            Begin
              EmitKind := 'wasm';
              HasTargetSpecified := True;
            End
          Else If LowerCase(Arg) = 'runtime' Then
            Begin
              EmitKind := 'runtime';
              HasTargetSpecified := True;
            End
          Else If Arg = '--target=pascal' Then
            Begin
              EmitTargetPascal := True;
              EmitKind := 'pascal';
              HasTargetSpecified := True;
            End
          Else If Arg = '--target=c' Then
            Begin
              EmitTargetPascal := False;
              EmitKind := 'c';
              HasTargetSpecified := True;
            End
          Else If Arg = '--target=wasm' Then
            Begin
              EmitKind := 'wasm';
              HasTargetSpecified := True;
            End
          Else If Arg = '--unit' Then
            EmitAsUnit := True
          Else If Arg = '--shared-runtime' Then
            GlobalSharedRuntime := True
          Else If (Arg = '--pascal-helpers') Or (Arg = '--type-helpers') Then
            EmitPascalHelpers := True
          Else If Arg = '--lpk' Then
            EmitLpkFlag := True
          Else If Arg = '--emit-sections-asm' Then
            EmitSectionsAsm := True
          Else If Pos('--pkg-name=', Arg) = 1 Then
            EmitPkgName := Copy(Arg, 12, Length(Arg))
          Else If (Arg = '--pkg-name') And (I + 1 <= ParamCount) Then
            Begin
              Inc(I);
              EmitPkgName := ParamStr(I);
            End
          Else If (Arg = '--manifest') Or (Arg = '--wasm-manifest') Then
            EmitManifest := True
          Else If Arg = '--release' Then
            EmitRelease := True
          Else If Arg = '--html' Then
            GlobalEmitHtmlWrapper := True
          Else If (Arg = '--emit-json-diag') Or (Arg = '--emit-json-diagnostics') Then
            OptionJSONDiag := True
          Else If (Arg = '--source-file') And (I + 1 <= ParamCount) Then
            Begin
              Inc(I);
              GlobalSourceFileDisplay := ParamStr(I);
            End
          Else If Pos('--source-file=', Arg) = 1 Then
            GlobalSourceFileDisplay := Copy(Arg, 15, Length(Arg))
          Else If (Arg = '--line-offset') And (I + 1 <= ParamCount) Then
            Begin
              Inc(I);
              GlobalLineOffset := StrToIntDef(ParamStr(I), 0);
            End
          Else If Pos('--line-offset=', Arg) = 1 Then
            GlobalLineOffset := StrToIntDef(Copy(Arg, 15, Length(Arg)), 0)
          Else If (Arg = '--silent') Or (Arg = '-s') Then
            EmitSilent := True
          Else If (Arg = '--watch') Or (Arg = '-w') Then
            EmitWatch := True
          Else If Pos('--out-dir=', Arg) = 1 Then
            EmitOutDir := Copy(Arg, 11, Length(Arg))
          Else If Pos('--outdir=', Arg) = 1 Then
            EmitOutDir := Copy(Arg, 10, Length(Arg))
          Else If (Arg = '-d') And (I + 1 <= ParamCount) Then
            Begin
              Inc(I);
              EmitOutDir := ParamStr(I);
            End
          Else If Arg = '--stdout' Then
            EmitToStdout := True
          Else If Arg = '-o' Then
            Begin
              Inc(I);
              If I <= ParamCount Then EmitOut := ParamStr(I);
            End
          Else If Pos('-o', Arg) = 1 Then
            EmitOut := Copy(Arg, 3, Length(Arg))
          Else If ParsePathFlag(Arg, I) Then
          Begin
          End
          Else If (Length(Arg) > 0) And (Arg[1] <> '-') Then
            Begin
              If EmitSource = '' Then EmitSource := Arg;
            End;
          Inc(I);
        End;

      If EmitKind = 'runtime' Then
        Begin
          If EmitToStdout Then
            Begin
              Write(TDelSafeEmitterPascal.GenerateRuntimeUnit);
              Halt(0);
            End;
          If EmitOutDir = '' Then
            EmitOutDir := GetCurrentDir + PathDelim + 'generated' + PathDelim + 'pascal';
          If Not EmitSilent Then PrintBanner;
          WriteRuntimeUnitIfNeeded(EmitOutDir, EmitSilent);
          Halt(0);
        End;

      If LoadProjectConfig(ProjConfig) Then
        Begin
          InitGlobalPaths;
          If (Not GlobalFreestandingExplicit) And SameText(ProjConfig.Profile, 'freestanding') Then
            GlobalFreestanding := True;
          For I := 0 To High(ProjConfig.PathsDelSafe) Do
            If ProjConfig.PathsDelSafe[I] <> '' Then
              GlobalIncludePaths.Add(ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.PathsDelSafe[I]));
          If EmitSource = '' Then
            EmitSource := ProjConfig.RootDir + PathDelim + StringReplace(ProjConfig.Entry, '/', PathDelim, [rfReplaceAll]);
          If Not HasTargetSpecified Then
          Begin
            EmitTargetPascal := ProjConfig.Backend <> 'c';
            If EmitTargetPascal Then EmitKind := 'pascal' Else EmitKind := 'c';
          End;
          If EmitOutDir = '' Then
            Begin
              If (EmitKind = 'pascal') And (ProjConfig.Outputs.PascalSrcDir <> '') Then
                EmitOutDir := ProjConfig.RootDir + PathDelim + ProjConfig.Outputs.PascalSrcDir
              Else If (EmitKind = 'c') And (ProjConfig.Outputs.CSrcDir <> '') Then
                EmitOutDir := ProjConfig.RootDir + PathDelim + ProjConfig.Outputs.CSrcDir
              Else If (EmitKind = 'wasm') And (ProjConfig.Outputs.BinDir <> '') Then
                EmitOutDir := ProjConfig.RootDir + PathDelim + ProjConfig.Outputs.BinDir;
            End;
          If ProjConfig.Outputs.AsUnit Then
            EmitAsUnit := True;
          RestoreProjectDependencies(ProjConfig);
        End
      Else If EmitSource = '' Then
        Begin
          WriteLn(ErrOutput, 'Error: No source file specified and no "delsafe.json" found.');
          WriteLn(ErrOutput, 'Usage: delsafec emit <pascal|c|wasm|runtime> [file.dels] [--unit] [--shared-runtime] [--out-dir=dir] [--stdout]');
          Halt(1);
        End;

      If GlobalSourceFileDisplay <> '' Then
        DisplaySrcFile := GlobalSourceFileDisplay
      Else
        DisplaySrcFile := EmitSource;

      If (Not EmitToStdout) And (Not EmitSilent) And (Not EmitWatch) And (Not OptionJSONDiag) Then
        PrintBanner;

      If EmitKind = 'wasm' Then
        Begin
          If EmitOutDir <> '' Then
            GlobalOutBinDir := ExcludeTrailingPathDelimiter(EmitOutDir);
          GlobalEmitWasmManifest := GlobalEmitWasmManifest Or EmitManifest;
          Try
            CompileFile(EmitSource, 'wasm', False, False, EmitOut,
                        EmitSilent Or OptionJSONDiag, False, False,
                        EmitRelease, EmitRelease, 'clang', 'clang', False, False);
            Halt(0);
          Except
            on E: Exception Do
              Begin
                ReportCLIException(E, DisplaySrcFile, OptionJSONDiag);
                Halt(1);
              End;
          End;
        End;

      If EmitWatch Then
        Begin
          WatchEmitFile(EmitSource, EmitTargetPascal, EmitOut, EmitOutDir, EmitAsUnit, EmitSilent);
          Halt(0);
        End;

      Try
        EmitFile(EmitSource, EmitTargetPascal, EmitOut, EmitOutDir, EmitAsUnit, EmitToStdout, EmitSilent, GlobalSharedRuntime, GlobalFreestanding, EmitPascalHelpers, EmitLpkFlag, EmitPkgName, EmitSectionsAsm);
        Halt(0);
      Except
        on E: Exception Do
          Begin
            ReportCLIException(E, DisplaySrcFile, OptionJSONDiag);
            Halt(1);
          End;
      End;
    End;

  // 1. Check project commands: init / new [--lib] [--clean] [--author=...] [--license=...] [--repo=...]
  If (ParamCount >= 1) And ((LowerCase(ParamStr(1)) = 'init') Or (LowerCase(
     ParamStr(1)) = 'new')) Then
    Begin
      PrintBanner;
      PkgName := '';
      IsDryRun := False; // AsLibrary flag
      OptCleanTemplate := False;
      OptPath := '';     // Author
      OptVer := '';      // License
      OptGit := '';      // Repo URL
      I := 2;
      While I <= ParamCount Do
      Begin
        Arg := ParamStr(I);
        If (Arg = '--lib') Or (Arg = '--library') Then
          IsDryRun := True
        Else If Arg = '--clean' Then
          OptCleanTemplate := True
        Else If (Arg = '--author') And (I + 1 <= ParamCount) Then
        Begin Inc(I); OptPath := ParamStr(I); End
        Else If Pos('--author=', Arg) = 1 Then
          OptPath := Copy(Arg, 10, Length(Arg))
        Else If (Arg = '--license') And (I + 1 <= ParamCount) Then
        Begin Inc(I); OptVer := ParamStr(I); End
        Else If Pos('--license=', Arg) = 1 Then
          OptVer := Copy(Arg, 11, Length(Arg))
        Else If ((Arg = '--repo') Or (Arg = '--repository')) And (I + 1 <= ParamCount) Then
        Begin Inc(I); OptGit := ParamStr(I); End
        Else If Pos('--repo=', Arg) = 1 Then
          OptGit := Copy(Arg, 8, Length(Arg))
        Else If Pos('--repository=', Arg) = 1 Then
          OptGit := Copy(Arg, 14, Length(Arg))
        Else If (PkgName = '') And ((Arg = '.') Or ((Length(Arg) > 0) And (Arg[1] <> '-'))) Then
          PkgName := Arg;
        Inc(I);
      End;
      Try
        HandleProjectInit(PkgName, IsDryRun, OptPath, OptVer, OptGit, OptCleanTemplate);
        Halt(0);
      Except
        on E: Exception Do
              Begin
                WriteLn(ErrOutput, 'Error initializing project: ', E.Message);
                Halt(1);
              End;
    End;
End;

// Check unified package management command: pkg
If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'pkg') Then
  Begin
    PrintBanner;
    SubCmd := '';
    If ParamCount >= 2 Then SubCmd := LowerCase(ParamStr(2));

    If SubCmd = 'add' Then
    Begin
      PkgName := '';
      OptPath := '';
      OptGit := '';
      OptVer := '';
      OptRegistry := '';
      I := 3;
      While I <= ParamCount Do
      Begin
        Arg := ParamStr(I);
        If Pos('--path=', Arg) = 1 Then OptPath := Copy(Arg, 8, Length(Arg))
        Else If Pos('--git=', Arg) = 1 Then OptGit := Copy(Arg, 7, Length(Arg))
        Else If Pos('--version=', Arg) = 1 Then OptVer := Copy(Arg, 11, Length(Arg))
        Else If Pos('--branch=', Arg) = 1 Then OptVer := Copy(Arg, 10, Length(Arg))
        Else If Pos('--tag=', Arg) = 1 Then OptVer := Copy(Arg, 7, Length(Arg))
        Else If (Arg = '--registry') And (I + 1 <= ParamCount) Then Begin Inc(I); OptRegistry := ParamStr(I); End
        Else If Pos('--registry=', Arg) = 1 Then OptRegistry := Copy(Arg, 12, Length(Arg))
        Else If PkgName = '' Then PkgName := Arg
        Else If (OptVer = '') And (Length(Arg) > 0) And (Arg[1] <> '-') Then OptVer := Arg;
        Inc(I);
      End;
      Try
        HandleProjectAdd(PkgName, OptPath, OptGit, OptVer, OptRegistry);
        Halt(0);
      Except
        on E: Exception Do
        Begin
          WriteLn(ErrOutput, 'Error adding package: ', E.Message);
          Halt(1);
        End;
      End;
    End
    Else If (SubCmd = 'add-sys') Then
    Begin
      PkgName := '';
      IsDryRun := False;
      OptPath := ''; // Vcpkg triplet override
      OptGit := '';  // UseVcpkg flag ('1' or '')
      OptVer := '';  // VcpkgManifest flag ('1' or '')
      I := 3;
      While I <= ParamCount Do
      Begin
        Arg := ParamStr(I);
        If (Arg = '--no-install') Or (Arg = '--manifest-only') Then IsDryRun := True
        Else If Arg = '--vcpkg' Then OptGit := '1'
        Else If (Arg = '--manifest') Or (Arg = '--vcpkg-manifest') Then Begin OptGit := '1'; OptVer := '1'; End
        Else If (Arg = '--vcpkg-triplet') And (I + 1 <= ParamCount) Then Begin Inc(I); OptPath := ParamStr(I); End
        Else If Pos('--vcpkg-triplet=', Arg) = 1 Then OptPath := Copy(Arg, 17, Length(Arg))
        Else If (PkgName = '') And (Length(Arg) > 0) And (Arg[1] <> '-') Then PkgName := Arg;
        Inc(I);
      End;
      Try
        HandleProjectAddSys(PkgName, IsDryRun, OptGit = '1', OptPath, OptVer = '1');
        Halt(0);
      Except
        on E: Exception Do
        Begin
          WriteLn(ErrOutput, 'Error adding system library: ', E.Message);
          Halt(1);
        End;
      End;
    End
    Else If (SubCmd = 'add-fpc') Then
    Begin
      PkgName := '';
      IsDryRun := False;
      I := 3;
      While I <= ParamCount Do
      Begin
        Arg := ParamStr(I);
        If (Arg = '--no-install') Or (Arg = '--manifest-only') Then IsDryRun := True
        Else If (PkgName = '') And (Length(Arg) > 0) And (Arg[1] <> '-') Then PkgName := Arg;
        Inc(I);
      End;
      Try
        HandleProjectAddFpc(PkgName, IsDryRun);
        Halt(0);
      Except
        on E: Exception Do
        Begin
          WriteLn(ErrOutput, 'Error adding Free Pascal package: ', E.Message);
          Halt(1);
        End;
      End;
    End
    Else If (SubCmd = 'remove') Or (SubCmd = 'rm') Then
    Begin
      PkgName := '';
      If ParamCount >= 3 Then PkgName := ParamStr(3);
      Try
        HandleProjectRemove(PkgName);
        Halt(0);
      Except
        on E: Exception Do
        Begin
          WriteLn(ErrOutput, 'Error removing package: ', E.Message);
          Halt(1);
        End;
      End;
    End
    Else If (SubCmd = 'update') Or (SubCmd = 'upgrade') Then
    Begin
      PkgName := '';
      If ParamCount >= 3 Then PkgName := ParamStr(3);
      Try
        HandleProjectUpdate(PkgName);
        Halt(0);
      Except
        on E: Exception Do
        Begin
          WriteLn(ErrOutput, 'Error updating packages: ', E.Message);
          Halt(1);
        End;
      End;
    End
    Else If SubCmd = 'audit' Then
    Begin
      Try
        HandleProjectAudit();
        Halt(0);
      Except
        on E: Exception Do
        Begin
          WriteLn(ErrOutput, 'Error during security audit: ', E.Message);
          Halt(1);
        End;
      End;
    End
    Else If (SubCmd = 'list') Or (SubCmd = 'ls') Then
    Begin
      Try
        HandleProjectList();
        Halt(0);
      Except
        on E: Exception Do
        Begin
          WriteLn(ErrOutput, 'Error listing dependencies: ', E.Message);
          Halt(1);
        End;
      End;
    End
    Else If SubCmd = 'clean' Then
    Begin
      Try
        HandleProjectCleanCache();
        Halt(0);
      Except
        on E: Exception Do
        Begin
          WriteLn(ErrOutput, 'Error cleaning cache: ', E.Message);
          Halt(1);
        End;
      End;
    End
    Else If SubCmd = 'publish' Then
    Begin
      FillChar(PubOpts, SizeOf(PubOpts), 0);
      I := 3;
      While I <= ParamCount Do
      Begin
        Arg := ParamStr(I);
        If (Arg = '--dry-run') Or (Arg = '-n') Then PubOpts.DryRun := True
        Else If Arg = '--local' Then PubOpts.LocalMode := True
        Else If Arg = '--no-verify' Then PubOpts.NoVerify := True
        Else If Arg = '--allow-dirty' Then PubOpts.AllowDirty := True
        Else If (Arg = '--registry') And (I + 1 <= ParamCount) Then Begin Inc(I); PubOpts.RegistryUrl := ParamStr(I); End
        Else If Pos('--registry=', Arg) = 1 Then PubOpts.RegistryUrl := Copy(Arg, 12, Length(Arg))
        Else If (Arg = '--subdir') And (I + 1 <= ParamCount) Then Begin Inc(I); PubOpts.Subdir := ParamStr(I); End
        Else If Pos('--subdir=', Arg) = 1 Then PubOpts.Subdir := Copy(Arg, 10, Length(Arg))
        Else If (Arg = '--tag') And (I + 1 <= ParamCount) Then Begin Inc(I); PubOpts.Tag := ParamStr(I); End
        Else If Pos('--tag=', Arg) = 1 Then PubOpts.Tag := Copy(Arg, 7, Length(Arg))
        Else If (Arg = '--ecosystem-repo') And (I + 1 <= ParamCount) Then Begin Inc(I); PubOpts.EcosystemRepo := ParamStr(I); End
        Else If Pos('--ecosystem-repo=', Arg) = 1 Then PubOpts.EcosystemRepo := Copy(Arg, 18, Length(Arg))
        Else If (Arg = '--out-entry') And (I + 1 <= ParamCount) Then Begin Inc(I); PubOpts.OutEntryFile := ParamStr(I); End
        Else If Pos('--out-entry=', Arg) = 1 Then PubOpts.OutEntryFile := Copy(Arg, 13, Length(Arg));
        Inc(I);
      End;
      If SameText(Trim(PubOpts.RegistryUrl), 'local') Then
        PubOpts.LocalMode := True;
      Try
        HandlePkgPublish(PubOpts);
        Halt(0);
      Except
        on E: Exception Do
        Begin
          WriteLn(ErrOutput, 'Error publishing package: ', E.Message);
          Halt(1);
        End;
      End;
    End
    Else If (SubCmd = 'search') Or (SubCmd = 'find') Then
    Begin
      SearchTerm := '';
      OptRegistry := '';
      I := 3;
      While I <= ParamCount Do
      Begin
        Arg := ParamStr(I);
        If Pos('--registry=', Arg) = 1 Then OptRegistry := Copy(Arg, 12, Length(Arg))
        Else If SearchTerm = '' Then SearchTerm := Arg;
        Inc(I);
      End;
      Try
        HandlePkgSearch(SearchTerm, OptRegistry);
        Halt(0);
      Except
        on E: Exception Do
        Begin
          WriteLn(ErrOutput, 'Error searching packages: ', E.Message);
          Halt(1);
        End;
      End;
    End
    Else
    Begin
      WriteLn('Usage: delsafec pkg <subcommand> [options]');
      WriteLn('');
      WriteLn('Available Subcommands:');
      WriteLn('  add <package>    Add a dependency to the project (Git, Local, or Registry)');
      WriteLn('  add-sys <lib>    Install MSYS2/vcpkg package (--vcpkg --manifest) & add to system_libs');
      WriteLn('  add-fpc <pkg>    Install via fppkg / locate FPC/OPM units & add to pascal_packages');
      WriteLn('  remove <package> Remove a dependency from delsafe.json and clean caches (rm)');
      WriteLn('  update [package] Update Git dependencies and synchronize the lockfile (upgrade)');
      WriteLn('  publish          Validate & publish package to delsafe-ecosystem PR (--local, --dry-run, --no-verify, --subdir=<p>, --tag=<t>)');
      WriteLn('  search <query>   Search community packages available in the Registry');
      WriteLn('  audit            Inspect cryptographic integrity and TLS security');
      WriteLn('  list             Display the list of all project dependencies (ls)');
      WriteLn('  clean            Clean the global package cache (~/.delsafe/cache)');
      Halt(0);
    End;
  End;

// 2. Check package command: add
If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'add') Then
  Begin
    PrintBanner;
    PkgName := '';
    OptPath := '';
    OptGit := '';
    OptVer := '';
    OptRegistry := '';
    I := 2;
    While I <= ParamCount Do
      Begin
        Arg := ParamStr(I);
        If Pos('--path=', Arg) = 1 Then
          OptPath := Copy(Arg, 8, Length(Arg))
        Else If Pos('--git=', Arg) = 1 Then
               OptGit := Copy(Arg, 7, Length(Arg))
        Else If Pos('--version=', Arg) = 1 Then
               OptVer := Copy(Arg, 11, Length(Arg))
        Else If Pos('--branch=', Arg) = 1 Then
               OptVer := Copy(Arg, 10, Length(Arg))
        Else If Pos('--tag=', Arg) = 1 Then
               OptVer := Copy(Arg, 7, Length(Arg))
        Else If (Arg = '--registry') And (I + 1 <= ParamCount) Then
               Begin Inc(I); OptRegistry := ParamStr(I); End
        Else If Pos('--registry=', Arg) = 1 Then
               OptRegistry := Copy(Arg, 12, Length(Arg))
        Else If PkgName = '' Then
               PkgName := Arg
        Else If (OptVer = '') And (Length(Arg) > 0) And (Arg[1] <> '-') Then
               OptVer := Arg;
        Inc(I);
      End;
    Try
      HandleProjectAdd(PkgName, OptPath, OptGit, OptVer, OptRegistry);
      Halt(0);
    Except
      on E: Exception Do
            Begin
              WriteLn(ErrOutput, 'Error adding package: ', E.Message);
              Halt(1);
            End;
  End;
End;

// Check package command: remove / rm
If (ParamCount >= 1) And ((LowerCase(ParamStr(1)) = 'remove') Or (LowerCase(ParamStr(1)) = 'rm')) Then
  Begin
    PrintBanner;
    PkgName := '';
    If ParamCount >= 2 Then PkgName := ParamStr(2);
    Try
      HandleProjectRemove(PkgName);
      Halt(0);
    Except
      on E: Exception Do
            Begin
              WriteLn(ErrOutput, 'Error removing package: ', E.Message);
              Halt(1);
            End;
  End;
End;

// Check package command: update (shortcut for "delsafec pkg update")
If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'update') Then
  Begin
    PrintBanner;
    PkgName := '';
    If ParamCount >= 2 Then PkgName := ParamStr(2);
    Try
      HandleProjectUpdate(PkgName);
      Halt(0);
    Except
      on E: Exception Do
            Begin
              WriteLn(ErrOutput, 'Error updating packages: ', E.Message);
              Halt(1);
            End;
  End;
End;

// Check config command: config [set|get|unset|list|show|path]
If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'config') Then
  Begin
    ConfigArgs := TStringList.Create;
    Try
      For I := 2 To ParamCount Do
        ConfigArgs.Add(ParamStr(I));
      ConfigExit := HandleConfigCommand(ConfigArgs);
    Finally
      ConfigArgs.Free;
    End;
    Halt(ConfigExit);
  End;

// Check release channel command: channel [stable|nightly|show|set <name>]
If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'channel') Then
  Begin
    PrintBanner;
    Arg := '';
    SubCmd := '';
    If ParamCount >= 2 Then Arg := ParamStr(2);
    If ParamCount >= 3 Then SubCmd := ParamStr(3);
    Try
      TDelSafeUpgrade.HandleChannelCommand(Arg, SubCmd);
      Halt(0);
    Except
      on E: Exception Do
        Begin
          WriteLn(ErrOutput, 'Error managing release channel: ', E.Message);
          Halt(1);
        End;
    End;
  End;

// Check toolchain self-update command: upgrade
If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'upgrade') Then
  Begin
    PrintBanner;
    UpgradeOpts.CheckOnly := False;
    UpgradeOpts.FromSource := False;
    UpgradeOpts.BinaryMode := False;
    UpgradeOpts.Rollback := False;
    UpgradeOpts.DryRun := False;
    UpgradeOpts.AllowUnsigned := False;
    UpgradeOpts.NoStdUpdate := False;
    UpgradeOpts.Channel := TDelSafeUpgrade.GetConfiguredChannel;
    UpgradeOpts.Nightly := SameText(UpgradeOpts.Channel, 'nightly');
    UpgradeOpts.TargetVersion := '';
    UpgradeOpts.CustomUrl := '';

    I := 2;
    While I <= ParamCount Do
      Begin
        Arg := ParamStr(I);
        If (Arg = '--check') Or (Arg = '-c') Then
          UpgradeOpts.CheckOnly := True
        Else If (Arg = '--from-source') Or (Arg = '--source') Or (Arg = '-s') Then
          UpgradeOpts.FromSource := True
        Else If (Arg = '--binary') Or (Arg = '-b') Then
          UpgradeOpts.BinaryMode := True
        Else If (Arg = '--rollback') Or (Arg = '-r') Then
          UpgradeOpts.Rollback := True
        Else If (Arg = '--dry-run') Or (Arg = '--dry') Or (Arg = '-d') Then
          UpgradeOpts.DryRun := True
        Else If Arg = '--nightly' Then
        Begin
          UpgradeOpts.Nightly := True;
          UpgradeOpts.Channel := 'nightly';
        End
        Else If Arg = '--allow-unsigned' Then
          UpgradeOpts.AllowUnsigned := True
        Else If Arg = '--no-std' Then
          UpgradeOpts.NoStdUpdate := True
        Else If (Arg = '--channel') And (I + 1 <= ParamCount) Then
        Begin
          Inc(I);
          UpgradeOpts.Channel := LowerCase(Trim(ParamStr(I)));
          If Not TDelSafeUpgrade.IsValidChannel(UpgradeOpts.Channel) Then
          Begin
            WriteLn(ErrOutput, Format('Error: Invalid channel "%s". Valid channels: stable, nightly.', [ParamStr(I)]));
            Halt(1);
          End;
          UpgradeOpts.Nightly := SameText(UpgradeOpts.Channel, 'nightly');
        End
        Else If Pos('--channel=', Arg) = 1 Then
        Begin
          UpgradeOpts.Channel := LowerCase(Trim(Copy(Arg, 11, Length(Arg))));
          If Not TDelSafeUpgrade.IsValidChannel(UpgradeOpts.Channel) Then
          Begin
            WriteLn(ErrOutput, Format('Error: Invalid channel "%s". Valid channels: stable, nightly.', [Copy(Arg, 11, Length(Arg))]));
            Halt(1);
          End;
          UpgradeOpts.Nightly := SameText(UpgradeOpts.Channel, 'nightly');
        End
        Else If (Arg = '--version') And (I + 1 <= ParamCount) Then
        Begin
          Inc(I);
          UpgradeOpts.TargetVersion := ParamStr(I);
        End
        Else If Pos('--version=', Arg) = 1 Then
          UpgradeOpts.TargetVersion := Copy(Arg, 11, Length(Arg))
        Else If Pos('-v=', Arg) = 1 Then
          UpgradeOpts.TargetVersion := Copy(Arg, 4, Length(Arg))
        Else If (Arg = '--url') And (I + 1 <= ParamCount) Then
        Begin
          Inc(I);
          UpgradeOpts.CustomUrl := ParamStr(I);
        End
        Else If Pos('--url=', Arg) = 1 Then
          UpgradeOpts.CustomUrl := Copy(Arg, 7, Length(Arg))
        Else If (Arg = '-h') Or (Arg = '--help') Then
          Begin
            WriteLn('Usage: delsafec upgrade [options]');
            WriteLn('');
            WriteLn('Toolchain Upgrade Options:');
            WriteLn('  --check, -c           Only check if newer versions are available');
            WriteLn('  --from-source, -s     Upgrade by compiling from the local Git repository');
            WriteLn('  --binary, -b          Download and install the pre-built release (bin + std)');
            WriteLn('  --rollback, -r        Restore previous executable and stdlib backup (.bak)');
            WriteLn('  --dry-run, -d         Simulate all steps without modifying files');
            WriteLn('  --version=<tag>       Install a specific version or tag (e.g., --version=v0.7.0)');
            WriteLn('  --channel=<name>      Select release channel: stable or nightly (defaults to configured channel via "delsafec channel")');
            WriteLn('  --nightly             Shortcut for --channel=nightly');
            WriteLn('  --url=<url>           Custom release metadata JSON URL (supports file:/// for tests)');
            WriteLn('  --allow-unsigned      Allow binary install when no SHA-256 checksum asset exists');
            WriteLn('  --no-std              Update compiler binary only, keeping existing std/ intact');
            Halt(0);
          End
        Else If (Length(Arg) > 0) And (Arg[1] <> '-') And (UpgradeOpts.TargetVersion = '') Then
          UpgradeOpts.TargetVersion := Arg;
        Inc(I);
      End;

    Try
      TDelSafeUpgrade.ExecuteUpgrade(UpgradeOpts);
      Halt(0);
    Except
      on E: Exception Do
            Begin
              WriteLn(ErrOutput, 'Error during toolchain upgrade: ', E.Message);
              Halt(1);
            End;
    End;
  End;

// Check security command: audit
If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'audit') Then
  Begin
    PrintBanner;
    Try
      HandleProjectAudit();
      Halt(0);
    Except
      on E: Exception Do
            Begin
              WriteLn(ErrOutput, 'Error during security audit: ', E.Message);
              Halt(1);
            End;
  End;
End;

// Check Registry publish command: publish
If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'publish') Then
  Begin
    PrintBanner;
    FillChar(PubOpts, SizeOf(PubOpts), 0);
    I := 2;
    While I <= ParamCount Do
      Begin
        Arg := ParamStr(I);
        If (Arg = '--dry-run') Or (Arg = '-n') Then PubOpts.DryRun := True
        Else If Arg = '--local' Then PubOpts.LocalMode := True
        Else If Arg = '--no-verify' Then PubOpts.NoVerify := True
        Else If Arg = '--allow-dirty' Then PubOpts.AllowDirty := True
        Else If (Arg = '--registry') And (I + 1 <= ParamCount) Then Begin Inc(I); PubOpts.RegistryUrl := ParamStr(I); End
        Else If Pos('--registry=', Arg) = 1 Then PubOpts.RegistryUrl := Copy(Arg, 12, Length(Arg))
        Else If (Arg = '--subdir') And (I + 1 <= ParamCount) Then Begin Inc(I); PubOpts.Subdir := ParamStr(I); End
        Else If Pos('--subdir=', Arg) = 1 Then PubOpts.Subdir := Copy(Arg, 10, Length(Arg))
        Else If (Arg = '--tag') And (I + 1 <= ParamCount) Then Begin Inc(I); PubOpts.Tag := ParamStr(I); End
        Else If Pos('--tag=', Arg) = 1 Then PubOpts.Tag := Copy(Arg, 7, Length(Arg))
        Else If (Arg = '--ecosystem-repo') And (I + 1 <= ParamCount) Then Begin Inc(I); PubOpts.EcosystemRepo := ParamStr(I); End
        Else If Pos('--ecosystem-repo=', Arg) = 1 Then PubOpts.EcosystemRepo := Copy(Arg, 18, Length(Arg))
        Else If (Arg = '--out-entry') And (I + 1 <= ParamCount) Then Begin Inc(I); PubOpts.OutEntryFile := ParamStr(I); End
        Else If Pos('--out-entry=', Arg) = 1 Then PubOpts.OutEntryFile := Copy(Arg, 13, Length(Arg));
        Inc(I);
      End;
    If SameText(Trim(PubOpts.RegistryUrl), 'local') Then
      PubOpts.LocalMode := True;
    Try
      HandlePkgPublish(PubOpts);
      Halt(0);
    Except
      on E: Exception Do
        Begin
          WriteLn(ErrOutput, 'Error publishing package: ', E.Message);
          Halt(1);
        End;
    End;
  End;

// Check Registry search command: search / find
If (ParamCount >= 1) And ((LowerCase(ParamStr(1)) = 'search') Or (LowerCase(ParamStr(1)) = 'find')) Then
  Begin
    PrintBanner;
    SearchTerm := '';
    OptRegistry := '';
    I := 2;
    While I <= ParamCount Do
      Begin
        Arg := ParamStr(I);
        If Pos('--registry=', Arg) = 1 Then OptRegistry := Copy(Arg, 12, Length(Arg))
        Else If SearchTerm = '' Then SearchTerm := Arg;
        Inc(I);
      End;
    Try
      HandlePkgSearch(SearchTerm, OptRegistry);
      Halt(0);
    Except
      on E: Exception Do
        Begin
          WriteLn(ErrOutput, 'Error searching packages: ', E.Message);
          Halt(1);
        End;
    End;
  End;

// Check bindgen command: bindgen <header.h | Unit.pas> [-o <out.dels>] [--pascal] [--module=<name>] [--lib=<lib>] [-I <dir>] [--stdout]
If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'bindgen') Then
  Begin
    Try
      HandleBindgenCommand;
    Except
      on E: Exception Do
      Begin
        WriteLn(ErrOutput, 'Bindgen Error: ', E.Message);
        Halt(1);
      End;
    End;
    Halt(0);
  End;

// Check explain command: --explain [E0xxx | list] or explain [E0xxx | list]
If (ParamCount >= 1) And ((LowerCase(ParamStr(1)) = 'explain') Or (LowerCase(ParamStr(1)) = '--explain') Or (Pos('--explain=', LowerCase(ParamStr(1))) = 1)) Then
  Begin
    If Pos('--explain=', LowerCase(ParamStr(1))) = 1 Then
      HandleExplainCommand(Copy(ParamStr(1), 11, Length(ParamStr(1))))
    Else If ParamCount >= 2 Then
      HandleExplainCommand(ParamStr(2))
    Else
      HandleExplainCommand('list');
    Halt(0);
  End;

// Check fix command: fix <file.dels | .> [--dry-run] [--no-color]
If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'fix') Then
  Begin
    Try
      HandleFixCommand;
    Except
      on E: Exception Do
      Begin
        WriteLn(ErrOutput, 'Error during auto-fix: ', E.Message);
        Halt(1);
      End;
    End;
    Halt(0);
  End;

// Check fuzz command: fuzz <file.dels> [--corpus=<dir>] [--time=N] [--runs=N] [--replay]
If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'fuzz') Then
  Begin
    Try
      HandleFuzzCommand;
    Except
      on E: Exception Do
      Begin
        WriteLn(ErrOutput, 'Error during fuzzing: ', E.Message);
        Halt(1);
      End;
    End;
    Halt(0);
  End;

// 3. Check test command: test [filter] [--target=pascal|c|all] [--both] [--diff] [--sanitize=...] [-p <pkg>] [--workspace]
If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'test') Then
  Begin
    PrintBanner;
    FilterName := '';
    OptionTargetPascal := True;
    OptionTargetAll := False;
    OptionDiff := False;
    HasExplicitTarget := False;
    WsPkgFilter := '';
    WsAllFlag := False;
    I := 2;
    While I <= ParamCount Do
      Begin
        Arg := ParamStr(I);
        If (Arg = '-p') Or (Arg = '--package') Then
          Begin
            Inc(I);
            If I <= ParamCount Then WsPkgFilter := ParamStr(I);
          End
        Else If Pos('--package=', Arg) = 1 Then
          WsPkgFilter := Copy(Arg, 11, Length(Arg))
        Else If (Arg = '--workspace') Or (Arg = '--all') Then
          WsAllFlag := True
        Else If (Arg = '--target=pascal') Or (Arg = '--backend=pascal') Or (Arg = '--backend=fpc') Then
          Begin
            OptionTargetPascal := True;
            OptionTargetAll := False;
            HasExplicitTarget := True;
          End
        Else If (Arg = '--target=c') Or (Arg = '--backend=c') Or (Arg = '--backend=c99') Then
          Begin
            OptionTargetPascal := False;
            OptionTargetAll := False;
            HasExplicitTarget := True;
          End
        Else If (Arg = '--target=all') Or (Arg = '--backend=all') Or (Arg = '--both') Then
          Begin
            OptionTargetAll := True;
            HasExplicitTarget := True;
          End
        Else If (Arg = '--diff') Or (Arg = '--differential') Then
          OptionDiff := True
        Else If (Arg = '--no-cache') Or (Arg = '--force') Then
          GlobalTestNoCache := True
        Else If Arg = '--coverage' Then
          GlobalCoverageMode := True
        Else If Pos('--coverage-lcov=', Arg) = 1 Then
          Begin
            GlobalCoverageMode := True;
            GlobalCoverageLcovOut := Copy(Arg, 17, Length(Arg));
          End
        Else If Pos('--coverage-json=', Arg) = 1 Then
          Begin
            GlobalCoverageMode := True;
            GlobalCoverageJsonOut := Copy(Arg, 17, Length(Arg));
          End
        Else If ParsePathFlag(Arg, I) Then
          // Consumed by --sanitize, --cc, -I, -L, etc.
        Else If (Length(Arg) > 0) And (Arg[1] <> '-') And (FilterName = '') Then
          FilterName := Arg;
        Inc(I);
      End;

    If GlobalCoverageMode Then
    Begin
      If HasExplicitTarget And OptionTargetPascal And (Not OptionTargetAll) And (Not OptionDiff) Then
        WriteLn('Note: --coverage uses the C99 backend with #line directives; switching target to C99.');
      If (Not OptionDiff) Then
      Begin
        OptionTargetPascal := False;
        OptionTargetAll := False;
      End;
    End;

    If (GlobalSanitizeMode <> '') And (Not HasExplicitTarget) And (Not OptionDiff) Then
      OptionTargetPascal := False;

    If (GlobalSanitizeMode <> '') And OptionTargetPascal And (Not OptionTargetAll) And (Not OptionDiff) Then
      WriteLn('Warning: --sanitize=', GlobalSanitizeMode, ' only applies to C99 compilation (--target=c).');

    Try
      If LoadProjectConfig(ProjConfig) And ProjConfig.HasWorkspace And
         (Not ((FilterName <> '') And FileExists(FilterName))) Then
      Begin
        GlobalWorkspaceRoot := ProjConfig.RootDir;
        GlobalBuildCacheRoot := ProjConfig.RootDir;
        WsTargetDirs := TStringList.Create;
        Try
          If WsPkgFilter <> '' Then
          Begin
            If Not ResolveWorkspaceMemberByName(ProjConfig, WsPkgFilter, WsMemberDir) Then
              raise Exception.CreateFmt('Workspace member "%s" not found in "%s".', [WsPkgFilter, ProjConfig.ConfigFile]);
            WsTargetDirs.Add(WsMemberDir);
          End
          Else
          Begin
            ResolveWorkspaceMembers(ProjConfig, WsTargetDirs, False);
            If (Not ProjConfig.IsVirtualWorkspace) And DirectoryExists(ProjConfig.RootDir + PathDelim + 'tests') Then
              WsTargetDirs.Add(ProjConfig.RootDir);
          End;

          If WsTargetDirs.Count = 0 Then
            raise Exception.Create('No workspace members resolved for testing.');

          WsPasPassSum := 0; WsPasTotalSum := 0;
          WsCPassSum := 0; WsCTotalSum := 0;
          WsDiffPassSum := 0; WsDiffTotalSum := 0;
          WsMembersTested := 0;
          WsAllPassed := True;
          WsOrigDir := GetCurrentDir;

          For I := 0 To WsTargetDirs.Count - 1 Do
          Begin
            If (WsPkgFilter = '') And (Not DirectoryExists(WsTargetDirs[I] + PathDelim + 'tests')) Then
            Begin
              LoadProjectConfigFromFile(WsTargetDirs[I] + PathDelim + 'delsafe.json', WsMemberCfg);
              WriteLn(Format('[WORKSPACE TEST] Skipping member "%s" (no tests/ directory).', [WsMemberCfg.Name]));
              Continue;
            End;

            LoadProjectConfigFromFile(WsTargetDirs[I] + PathDelim + 'delsafe.json', WsMemberCfg);
            WriteLn('');
            WriteLn(Format('==> [Workspace Test %d/%d] Member: "%s" (%s)',
              [I + 1, WsTargetDirs.Count, WsMemberCfg.Name, WsTargetDirs[I]]));
            Inc(WsMembersTested);

            SetCurrentDir(WsTargetDirs[I]);
            Try
              ResetGlobalPathsForProjectBuild;
              J := 2;
              While J <= ParamCount Do
              Begin
                Arg := ParamStr(J);
                If (Arg = '-p') Or (Arg = '--package') Then Inc(J)
                Else If (Pos('--package=', Arg) = 1) Or (Arg = '--workspace') Or (Arg = '--all') Then
                  // skip
                Else
                  ParsePathFlag(Arg, J);
                Inc(J);
              End;
              GlobalBuildCacheRoot := ProjConfig.RootDir;

              If OptionDiff Then
              Begin
                TestOk := HandleDifferentialTest(FilterName, PasPass, PasFail, PasTotal);
                Inc(WsDiffPassSum, PasPass);
                Inc(WsDiffTotalSum, PasTotal);
                If Not TestOk Then WsAllPassed := False;
              End
              Else If OptionTargetAll Then
              Begin
                OkPas := HandleProjectTest(FilterName, True, PasPass, PasFail, PasTotal);
                WriteLn('');
                OkC := HandleProjectTest(FilterName, False, CPass, CFail, CTotal);
                Inc(WsPasPassSum, PasPass); Inc(WsPasTotalSum, PasTotal);
                Inc(WsCPassSum, CPass); Inc(WsCTotalSum, CTotal);
                If Not (OkPas And OkC) Then WsAllPassed := False;
              End
              Else
              Begin
                TestOk := HandleProjectTest(FilterName, OptionTargetPascal, PasPass, PasFail, PasTotal);
                If OptionTargetPascal Then
                Begin
                  Inc(WsPasPassSum, PasPass); Inc(WsPasTotalSum, PasTotal);
                End
                Else
                Begin
                  Inc(WsCPassSum, PasPass); Inc(WsCTotalSum, PasTotal);
                End;
                If Not TestOk Then WsAllPassed := False;
              End;
            Finally
              SetCurrentDir(WsOrigDir);
            End;
          End;

          If WsMembersTested = 0 Then
          Begin
            WriteLn(ErrOutput, 'Error: No tests found across workspace members.');
            Halt(1);
          End;

          WriteLn('');
          WriteLn('========================================================');
          If OptionDiff Then
            WriteLn(Format('  Workspace Diff Summary (%d member(s)): %d/%d identical',
              [WsMembersTested, WsDiffPassSum, WsDiffTotalSum]))
          Else If OptionTargetAll Then
            WriteLn(Format('  Workspace Summary (%d member(s)): FPC %d/%d | C99 %d/%d',
              [WsMembersTested, WsPasPassSum, WsPasTotalSum, WsCPassSum, WsCTotalSum]))
          Else If OptionTargetPascal Then
            WriteLn(Format('  Workspace Summary (%d member(s)): FPC %d/%d',
              [WsMembersTested, WsPasPassSum, WsPasTotalSum]))
          Else
            WriteLn(Format('  Workspace Summary (%d member(s)): C99 %d/%d',
              [WsMembersTested, WsCPassSum, WsCTotalSum]));
          WriteLn('========================================================');
          If WsAllPassed Then Halt(0) Else Halt(1);
        Finally
          WsTargetDirs.Free;
        End;
      End
      Else If OptionDiff Then
        Begin
          TestOk := HandleDifferentialTest(FilterName, PasPass, PasFail, PasTotal);
          If TestOk Then Halt(0) Else Halt(1);
        End
      Else If OptionTargetAll Then
        Begin
          OkPas := HandleProjectTest(FilterName, True, PasPass, PasFail, PasTotal);
          WriteLn('');
          OkC := HandleProjectTest(FilterName, False, CPass, CFail, CTotal);
          WriteLn('');
          WriteLn('========================================================');
          WriteLn(Format('  Summary (All Backends): FPC %d/%d | C99 %d/%d',
                  [PasPass, PasTotal, CPass, CTotal]));
          WriteLn('========================================================');
          If OkPas And OkC Then Halt(0) Else Halt(1);
        End
      Else
        Begin
          TestOk := HandleProjectTest(FilterName, OptionTargetPascal, PasPass, PasFail, PasTotal);
          If TestOk Then Halt(0) Else Halt(1);
        End;
    Except
      on E: Exception Do
            Begin
              WriteLn(ErrOutput, 'Error during test execution: ', E.Message
              );
              Halt(1);
            End;
  End;
End;

// Check benchmark command: bench [path_or_filter] [func_filter] [--compare] [--json|--format=json] [--iters=N] [--target=pascal|c]
If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'bench') Then
  Begin
    FilterName := '';
    SubFilter := '';
    OptionTargetPascal := True;
    OptionCompare := False;
    OptionJSON := False;
    BenchIters := 100;
    I := 2;
    While I <= ParamCount Do
      Begin
        Arg := ParamStr(I);
        If (Arg = '--target=pascal') Or (Arg = '--backend=pascal') Or (Arg = '--backend=fpc') Then OptionTargetPascal := True
        Else If (Arg = '--target=c') Or (Arg = '--backend=c') Or (Arg = '--backend=c99') Then OptionTargetPascal := False
        Else If (Arg = '--compare') Or (Arg = '--all-targets') Then OptionCompare := True
        Else If (Arg = '--format=json') Or (Arg = '--json') Then OptionJSON := True
        Else If Pos('--iters=', Arg) = 1 Then BenchIters := StrToIntDef(Copy(Arg, 9, Length(Arg)), 100)
        Else If FilterName = '' Then FilterName := Arg
        Else If SubFilter = '' Then SubFilter := Arg;
        Inc(I);
      End;
    If Not OptionJSON Then
      PrintBanner;
    Try
      HandleProjectBench(FilterName, SubFilter, OptionTargetPascal, OptionCompare, OptionJSON, BenchIters);
      Halt(0);
    Except
      on E: Exception Do
        Begin
          WriteLn(ErrOutput, 'Error during benchmark execution: ', E.Message);
          Halt(1);
        End;
    End;
  End;

// Check formal verification command: verify <file.dels> [--solver=auto|z3|cvc5] [--emit-smt] [--timeout=ms] [--overflow-checks=on|off] [--freestanding] [--json]
If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'verify') Then
  Begin
    FilterName := '';
    OptionJSON := False;
    GlobalVerifyContracts := True;
    I := 2;
    While I <= ParamCount Do
      Begin
        Arg := ParamStr(I);
        If (Arg = '--format=json') Or (Arg = '--json') Then
        Begin
          OptionJSON := True;
          GlobalVerifyJSON := True;
        End
        Else If Arg = '--verify' Then
          GlobalVerifyContracts := True
        Else If ParsePathFlag(Arg, I) Then
        Begin
          // handled by ParsePathFlag (-I, --solver=, --emit-smt, --timeout=, --overflow-checks=, --freestanding)
        End
        Else If (Length(Arg) > 0) And (Arg[1] <> '-') And (FilterName = '') Then
          FilterName := Arg;
        Inc(I);
      End;

    If Not OptionJSON Then
      PrintBanner;

    If FilterName = '' Then
      Begin
        WriteLn(ErrOutput, 'Error: No .dels source file specified for verification.');
        WriteLn(ErrOutput, 'Usage: delsafec verify <file.dels> [--solver=auto|z3|cvc5] [--emit-smt] [--timeout=5000] [--overflow-checks=on|off] [--json]');
        Halt(1);
      End;

    Try
      CompileFile(FilterName, GlobalTargetKind, True, False, '', OptionJSON,
                  False, False, False, False, '', '', False, False);
      Halt(0);
    Except
      on E: Exception Do
        Begin
          ReportCLIException(E, FilterName, OptionJSON);
          Halt(1);
        End;
    End;
  End;

// Check profiling command: profile <file.dels> [--runs=N] [--target=pascal|c] [--json]
If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'profile') Then
  Begin
    FilterName := '';
    OptionTargetPascal := True;
    OptionJSON := False;
    ProfileRuns := 3;
    I := 2;
    While I <= ParamCount Do
      Begin
        Arg := ParamStr(I);
        If (Arg = '--target=pascal') Or (Arg = '--backend=pascal') Or (Arg = '--backend=fpc') Then OptionTargetPascal := True
        Else If (Arg = '--target=c') Or (Arg = '--backend=c') Or (Arg = '--backend=c99') Then OptionTargetPascal := False
        Else If (Arg = '--format=json') Or (Arg = '--json') Then OptionJSON := True
        Else If Pos('--runs=', Arg) = 1 Then ProfileRuns := StrToIntDef(Copy(Arg, 8, Length(Arg)), 3)
        Else If FilterName = '' Then FilterName := Arg;
        Inc(I);
      End;

    If FilterName = '' Then
      Begin
        WriteLn(ErrOutput, 'Error: No source file specified for profiling.');
        WriteLn(ErrOutput, 'Usage: delsafec profile <file.dels> [--runs=N] [--target=pascal|c] [--json]');
        Halt(1);
      End;

    Try
      TDelSafeProfiler.HandleProfileCommand(FilterName, OptionTargetPascal, ProfileRuns, OptionJSON);
      Halt(0);
    Except
      on E: Exception Do
        Begin
          WriteLn(ErrOutput, 'Error during profiling execution: ', E.Message);
          Halt(1);
        End;
    End;
  End;

// 2. Check fast check, watch, and doctor commands
If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'check') Then
  Begin
    HandleCheckCommand;
    Halt(0);
  End;

If (ParamCount >= 1) And (LowerCase(ParamStr(1)) = 'watch') Then
  Begin
    HandleWatchCommand;
    Halt(0);
  End;

If (ParamCount >= 1) And ((LowerCase(ParamStr(1)) = 'doctor') Or (LowerCase(ParamStr(1)) = '--doctor')) Then
  Begin
    EmitKind := '';
    OptionCompare := False;
    I := 2;
    While I <= ParamCount Do
    Begin
      Arg := ParamStr(I);
      If Pos('--check-dlls=', Arg) = 1 Then
      Begin
        OptionCompare := True;
        EmitKind := Copy(Arg, 14, Length(Arg));
      End
      Else If Arg = '--check-dlls' Then
      Begin
        OptionCompare := True;
        If (I + 1 <= ParamCount) And (Length(ParamStr(I + 1)) > 0) And (ParamStr(I + 1)[1] <> '-') Then
        Begin
          EmitKind := ParamStr(I + 1);
          Inc(I);
        End;
      End;
      Inc(I);
    End;
    PrintBanner;
    If Not RunDoctorReport(EmitKind, OptionCompare) Then
      Halt(1);
    Halt(0);
  End;

// 2b. Check project commands: build / run
If (ParamCount >= 1) And ((LowerCase(ParamStr(1)) = 'build') Or (LowerCase(
   ParamStr(1)) = 'run')) Then
  Begin
    IsRunCommand := LowerCase(ParamStr(1)) = 'run';
    WsPkgFilter := '';
    WsAllFlag := False;
    WsJsonDiagFlag := False;
    I := 2;
    While I <= ParamCount Do
    Begin
      Arg := ParamStr(I);
      If (Arg = '-p') Or (Arg = '--package') Then
      Begin
        Inc(I);
        If I <= ParamCount Then WsPkgFilter := ParamStr(I);
      End
      Else If Pos('--package=', Arg) = 1 Then
        WsPkgFilter := Copy(Arg, 11, Length(Arg))
      Else If (Arg = '--workspace') Or (Arg = '--all') Then
        WsAllFlag := True
      Else If (Arg = '--emit-json-diag') Or (Arg = '--emit-json-diagnostics') Then
        WsJsonDiagFlag := True;
      Inc(I);
    End;

    If Not LoadProjectConfig(ProjConfig) Then
      Begin
        PrintBanner;
        WriteLn(ErrOutput,
'Error: No "delsafe.json" file found in the current directory or parent folders.'
        );
        WriteLn(ErrOutput,
         'Hint: Run "delsafec init" to initialize a new DelSafe project.'
        );
        Halt(1);
      End;

    If ProjConfig.HasWorkspace Then
    Begin
      GlobalWorkspaceRoot := ProjConfig.RootDir;
      GlobalBuildCacheRoot := ProjConfig.RootDir;
      If Not WsJsonDiagFlag Then PrintBanner;
      WsOrigDir := GetCurrentDir;
      WsMemberDirs := TStringList.Create;
      Try
        Try
          If WsPkgFilter <> '' Then
          Begin
            If Not ResolveWorkspaceMemberByName(ProjConfig, WsPkgFilter, WsMemberDir) Then
              raise Exception.CreateFmt('Workspace member "%s" not found in "%s".', [WsPkgFilter, ProjConfig.ConfigFile]);
            If Not LoadProjectConfigFromFile(WsMemberDir + PathDelim + 'delsafe.json', WsMemberCfg) Then
              raise Exception.CreateFmt('Could not load manifest for workspace member "%s".', [WsPkgFilter]);
            If Not WsJsonDiagFlag Then
              WriteLn(Format('==> [Workspace] Building member "%s" (%s)...', [WsMemberCfg.Name, WsMemberDir]));
            SetCurrentDir(WsMemberDir);
            Try
              ExecuteSingleProjectBuildOrRun(WsMemberCfg, IsRunCommand, False);
            Finally
              SetCurrentDir(WsOrigDir);
            End;
          End
          Else If IsRunCommand Then
          Begin
            If Not ProjConfig.IsVirtualWorkspace Then
              ExecuteSingleProjectBuildOrRun(ProjConfig, True, False)
            Else
            Begin
              ResolveWorkspaceMembers(ProjConfig, WsMemberDirs, False);
              WsRunnableCount := 0;
              WsRunnableList := '';
              WsMemberDir := '';
              For I := 0 To WsMemberDirs.Count - 1 Do
              Begin
                If LoadProjectConfigFromFile(WsMemberDirs[I] + PathDelim + 'delsafe.json', WsMemberCfg) And
                   (WsMemberCfg.ProjectType = 'bin') Then
                Begin
                  Inc(WsRunnableCount);
                  If WsRunnableList <> '' Then WsRunnableList := WsRunnableList + ', ';
                  WsRunnableList := WsRunnableList + WsMemberCfg.Name;
                  If WsRunnableCount = 1 Then
                  Begin
                    WsMemberDir := WsMemberDirs[I];
                    WsRunCfg := WsMemberCfg;
                  End;
                End;
              End;
              If WsRunnableCount = 1 Then
              Begin
                If Not WsJsonDiagFlag Then
                  WriteLn(Format('==> [Workspace] Running binary member "%s"...', [WsRunCfg.Name]));
                SetCurrentDir(WsMemberDir);
                Try
                  ExecuteSingleProjectBuildOrRun(WsRunCfg, True, False);
                Finally
                  SetCurrentDir(WsOrigDir);
                End;
              End
              Else If WsRunnableCount = 0 Then
                raise Exception.Create('No binary workspace members found to run in this workspace.')
              Else
                raise Exception.CreateFmt('Multiple runnable binary members found (%s). Specify one with "delsafec run -p <member>".', [WsRunnableList]);
            End;
          End
          Else
          Begin
            ResolveWorkspaceMembers(ProjConfig, WsMemberDirs,
              (Not WsAllFlag) And (Length(ProjConfig.WorkspaceDefaultMembers) > 0));
            If WsMemberDirs.Count = 0 Then
              raise Exception.Create('No workspace members resolved in "delsafe.json".');
            For I := 0 To WsMemberDirs.Count - 1 Do
            Begin
              If Not LoadProjectConfigFromFile(WsMemberDirs[I] + PathDelim + 'delsafe.json', WsMemberCfg) Then
                Continue;
              If Not WsJsonDiagFlag Then
              Begin
                WriteLn('');
                WriteLn(Format('==> [Workspace %d/%d] Building "%s" (%s)...',
                  [I + 1, WsMemberDirs.Count, WsMemberCfg.Name, WsMemberDirs[I]]));
              End;
              SetCurrentDir(WsMemberDirs[I]);
              Try
                ExecuteSingleProjectBuildOrRun(WsMemberCfg, False, False);
              Finally
                SetCurrentDir(WsOrigDir);
              End;
            End;
            If Not ProjConfig.IsVirtualWorkspace Then
            Begin
              If Not WsJsonDiagFlag Then
              Begin
                WriteLn('');
                WriteLn(Format('==> [Workspace Root] Building "%s"...', [ProjConfig.Name]));
              End;
              ExecuteSingleProjectBuildOrRun(ProjConfig, False, False);
            End;
            If Not WsJsonDiagFlag Then
            Begin
              WriteLn('');
              WriteLn('========================================================');
              WriteLn(Format('  Workspace Build Succeeded (%d member(s))!', [WsMemberDirs.Count]));
              WriteLn('========================================================');
            End;
          End;
          Halt(0);
        Except
          on E: Exception Do
          Begin
            WriteLn(ErrOutput, 'Workspace Error: ', E.Message);
            Halt(1);
          End;
        End;
      Finally
        WsMemberDirs.Free;
      End;
    End;

    GlobalBuildCacheRoot := GetEffectiveBuildCacheRoot(ProjConfig);
    GlobalWorkspaceRoot := ProjConfig.WorkspaceRootDir;
    ExecuteSingleProjectBuildOrRun(ProjConfig, IsRunCommand, True);
    Halt(0);
  End;

I := 1;
While I <= ParamCount Do
  Begin
    Arg := ParamStr(I);
    If ParsePathFlag(Arg, I) Then
      // Consumed by path flag (-I, -Fu, -L, -l, --c-source, --shared-lib)
    Else If (Arg = '-h') Or (Arg = '--help') Then
      Begin
        PrintBanner;
        PrintUsage;
        Halt(0);
      End
    Else If Arg = '--doctor' Then
           Begin
             PrintBanner;
             PrintDoctorReport;
             Halt(0);
           End
    Else If (Arg = '--lsp') Or (Arg = 'lsp') Then
           Begin
             RunDelSafeLSP;
             Halt(0);
           End
    Else If Arg = '--dump-tokens' Then
           OptionDumpTokens := True
    Else If Arg = '--dump-ast' Then
           OptionDumpAST := True
    Else If Arg = '--check-only' Then
           OptionCheckOnly := True
    Else If Arg = '--incremental' Then
           OptionIncremental := True
    Else If Arg = '--no-incremental' Then
           OptionIncremental := False
    Else If Arg = '--force' Then
           OptionForce := True
    Else If (Arg = '--lib') Or (Arg = '--shared') Then
           OptionSharedLib := True
    Else If Arg = '--emit-header' Then
           OptionEmitHeader := True
    Else If Arg = '--release' Then
           Begin
             OptionRelease := True;
             OptionOptimize := True;
           End
    Else If (Arg = '--opt') Or (Arg = '-O') Then
           OptionOptimize := True
    Else If (Arg = '--target=pascal') Or (Arg = '--backend=pascal') Or (Arg = '--backend=fpc') Then
           Begin
             OptionTargetPascal := True;
             GlobalTargetKind := 'pascal';
           End
    Else If (Arg = '--target=c') Or (Arg = '--backend=c') Or (Arg = '--backend=c99') Then
           Begin
             OptionTargetPascal := False;
             GlobalTargetKind := 'c';
           End
    Else If (Arg = '--emit-json-diag') Or (Arg = '--emit-json-diagnostics') Then
           OptionJSONDiag := True
    Else If Arg = '-o' Then
           Begin
             Inc(I);
             If I <= ParamCount Then OutputExe := ParamStr(I);
           End
    Else If (Length(Arg) > 0) And (Arg[1] <> '-') Then
           Begin
             InputFile := Arg;
           End;
    Inc(I);
  End;

If Not OptionJSONDiag Then
  PrintBanner;

If InputFile = '' Then
  Begin
    If OptionJSONDiag Then
      WriteLn(GenerateJSONDiagnostic('', 'Error', 'E0001',
              'No .dels source file specified.', 0, 0))
    Else
      Begin
        WriteLn('Error: No .dels source file specified.');
        WriteLn('');
        PrintUsage;
      End;
    Halt(1);
  End;

Try
  If OptionDumpTokens Then
    DumpTokens(InputFile);

  If GlobalSourceFileDisplay <> '' Then
    DisplaySrcFile := GlobalSourceFileDisplay
  Else
    DisplaySrcFile := InputFile;

  CompileFile(InputFile, GlobalTargetKind, OptionCheckOnly, OptionDumpAST,
              OutputExe, OptionJSONDiag, OptionIncremental, OptionForce,
              OptionRelease, OptionOptimize, GlobalBackendOverride, GlobalCCompiler,
              OptionSharedLib, OptionEmitHeader);
Except
  on E: Exception Do
        Begin
          ReportCLIException(E, DisplaySrcFile, OptionJSONDiag);
          Halt(1);
        End;
End;
End.
