unit uDelSafeToolchain;

{$mode objfpc}{$H+}

// =============================================================================
// uDelSafeToolchain — Native Compiler, Cross-Target & FFI Linker Driver
// -----------------------------------------------------------------------------
// Purpose:        Locates and invokes fpc, gcc, clang, pas2js, zig cc, lld, and
//                 docker; resolves pkg-config, vcpkg, .lpk/Boss; runs --doctor.
// Inputs/Outputs: Target spec + generated .pas/.c files -> native binary + DLLs.
// Used by:        delsafec.lpr, uDelSafeRegistry, uDelSafeFuzzer, uDelSafeBindgen
// Docs:           docs/compiler-guide/04_BACKENDS_AND_ABI.md
// =============================================================================

interface

uses
  SysUtils, Classes, Process, fpjson, jsonparser,
  uDelSafeConfig
  {$IFDEF MSWINDOWS}
  , Windows
  {$ENDIF}
  ;

type
  TToolchainInfo = record
    FPCFound: Boolean;
    FPCPath: string;
    FPCVersion: string;

    GCCFound: Boolean;
    GCCPath: string;
    GCCVersion: string;
    MSYS2BinDir: string;
    MSYS2RootDir: string;
    MSYS2Subsystem: string;
    PacmanFound: Boolean;
    PacmanPath: string;
    PkgConfigFound: Boolean;
    PkgConfigPath: string;
    ObjdumpFound: Boolean;
    ObjdumpPath: string;
    DlltoolFound: Boolean;
    DlltoolPath: string;

    ClangFound: Boolean;
    ClangPath: string;
    ClangVersion: string;

    Pas2JSFound: Boolean;
    Pas2JSPath: string;
    Pas2JSVersion: string;

    FppkgFound: Boolean;
    FppkgPath: string;
    FpcUnitsDir: string;
    FppkgUnitsDir: string;
    LazarusOpmDir: string;

    LLDFound: Boolean;
    LLDPath: string;
    ZigFound: Boolean;
    ZigPath: string;
    ZigVersion: string;
    DockerFound: Boolean;
    DockerPath: string;
    DockerVersion: string;

    VcpkgFound: Boolean;
    VcpkgPath: string;
    VcpkgRootDir: string;
    VcpkgVersion: string;
    VcpkgTriplet: string;
    VcpkgInstalledDir: string;

    FPCSource: string;
    GCCSource: string;
    ClangSource: string;
    MSYS2Source: string;
    Pas2JSSource: string;
    ZigSource: string;
    DockerSource: string;
    VcpkgSource: string;
    GlobalConfigPath: string;
    ProjectConfigPath: string;
    ConfigWarnings: string;
  end;

  TCrossTargetSpec = record
    OS: string;          // 'linux', 'windows', 'macos'
    Arch: string;        // 'x86_64', 'aarch64'
    Libc: string;        // 'musl', 'gnu', ''
    Triple: string;      // e.g. 'x86_64-linux-musl', 'aarch64-linux-gnu'
    ZigTarget: string;   // e.g. 'x86_64-linux-musl', 'aarch64-macos'
    Sysroot: string;
    CrossTool: string;   // 'auto', 'zig', 'clang', 'docker'
    StaticLink: Boolean;
    DockerImage: string;
    IsForeign: Boolean;  // Target differs from host OS or host Arch
    UseCross: Boolean;   // Foreign target or explicit cross-compiler options
  end;

function GetHostOSName: string;
function GetHostArchName: string;
function ResolveCrossTargetSpec(const RawOS, RawArch, RawTriple, RawLibc, RawSysroot, RawCrossTool: string;
                                StaticLink: Boolean; const RawDockerImage: string;
                                out Spec: TCrossTargetSpec; out ErrMsg: string): Boolean;
function DetectToolchain: TToolchainInfo;
procedure PrintDoctorReport;
function RunDoctorReport(const CheckDllTarget: string = ''; DeepCheckDlls: Boolean = False): Boolean;
function InspectBinaryDllDependencies(const TargetBinary: string; const Info: TToolchainInfo;
                                      const ExtraBinDir: string; ExtraDllNames: TStrings;
                                      OutResolved, OutMissing, OutHints: TStrings;
                                      out ScannedCount: Integer): Boolean;
procedure DiagnoseMissingDllsForBinary(const TargetBinary: string; const Info: TToolchainInfo;
                                       const ExtraBinDir: string = '');
function ResolveConfiguredFpcExe(const RawPath: string): string;
function ResolveConfiguredPas2JsExe(const RawPath: string): string;
function ResolveConfiguredMsys2BinDir(const RawPath, PreferredSubsystem: string; out OutRoot, OutSubsystem: string): string;
function ResolveConfiguredToolExe(const RawPath: string; const ExeNames: array of string): string;
function HandleConfigCommand(Args: TStrings): Integer;
function RunCommandCapture(const ExePath, Params: string; const ExtraPathDir: string; var OutText: string): Integer;
function RunCommandCaptureWithEnv(const ExePath, Params, ExtraPathDir, EnvName, EnvVal: string;
                                  var OutText: string): Integer;
function RunProcessCaptureExact(const ExePath, Params: string; const ExtraPathDir: string; out OutText: string;
                                NormalizeCRLF: Boolean = True; CaptureStdErr: Boolean = False;
                                const ExtraEnvName: string = ''; const ExtraEnvVal: string = ''): Integer;
function ProbeSanitizerFlags(const CompilerType, SanitizeMode: string; const Info: TToolchainInfo;
                             OutFlags: TStrings; out NoteOrErr: string): Boolean;
function ProbeLibFuzzerSupport(const Info: TToolchainInfo; out ErrMsg: string): Boolean;
function FindGcovTool(const CCompiler: string; const Info: TToolchainInfo;
                      out ToolExe, ExtraPrefix: string): Boolean;
function GetMSYS2PackagePrefix(const Subsystem: string): string;
function MapLibToMSYS2Package(const LibName, Subsystem: string): string;
function GetDefaultVcpkgTriplet(const Info: TToolchainInfo): string;
function ResolveVcpkgPrefix(const ProjectDir, ExplicitTriplet: string; const Info: TToolchainInfo;
                            out ResolvedTriplet: string): string;
function InstallVcpkgSystemLib(const LibName, ProjectDir, Triplet: string; ManifestMode: Boolean;
                               const Info: TToolchainInfo; out EffectiveTriplet, OutputLog: string): Boolean;
function ResolvePkgConfigLib(const LibName: string; const Info: TToolchainInfo;
                             IncludeDirs, ExtraCFlags, LibDirs, Libs: TStrings;
                             out ErrorMsg, InstallHint: string;
                             const VcpkgPrefix: string = ''): Boolean;
function ResolveSystemLibDllName(const LibName: string; const Info: TToolchainInfo;
                                 const VcpkgPrefix: string = ''): string;
function BundleMSYS2Dlls(const TargetBinary: string; const Info: TToolchainInfo;
                         Silent: Boolean = False; ExtraDllNames: TStrings = nil;
                         const ExtraBinDir: string = ''; OutMissing: TStrings = nil): Integer;
function InstallMSYS2SystemLib(const LibName: string; const Info: TToolchainInfo;
                               out InstalledPkg, OutputLog: string): Boolean;
function ParseLazarusLpkManifest(const LpkPath: string; OutUnitPaths, OutIncludePaths, OutRequiredPkgs: TStrings): Boolean;
function ResolvePascalPackagePaths(const PkgName: string; const Info: TToolchainInfo;
                                   OutUnitPaths: TStrings; out ErrorMsg: string;
                                   OutIncludePaths: TStrings = nil; const BaseDir: string = ''): Boolean;
function InstallFpcPackage(const PkgName: string; const Info: TToolchainInfo; var OutputLog: string): Boolean;
function CompileWithFPC(const PascalSource, OutExe: string; var OutputLog: string; ReleaseMode: Boolean = False;
                        UnitPaths: TStrings = nil; LibDirs: TStrings = nil; const UnitOutputDir: string = '';
                        CompileUnitOnly: Boolean = False; DebugMode: Boolean = False;
                        IncludePaths: TStrings = nil;
                        const TargetOS: string = ''; const TargetArch: string = ''): Boolean;
function CompileWithGCC(const CSource, OutExe: string; var OutputLog: string; ReleaseMode: Boolean = False;
                        IncludePaths: TStrings = nil; ExtraCSources: TStrings = nil;
                        LibDirs: TStrings = nil; Libs: TStrings = nil; ExtraCFlags: TStrings = nil;
                        DebugMode: Boolean = False): Boolean;
function CompileWithClang(const CSource, OutExe: string; var OutputLog: string; ReleaseMode: Boolean = False;
                          IncludePaths: TStrings = nil; ExtraCSources: TStrings = nil;
                          LibDirs: TStrings = nil; Libs: TStrings = nil; ExtraCFlags: TStrings = nil;
                          DebugMode: Boolean = False): Boolean;
function CompileWithC(const CompilerType: string; const CSource, OutExe: string; var OutputLog: string; ReleaseMode: Boolean = False;
                      IncludePaths: TStrings = nil; ExtraCSources: TStrings = nil;
                      LibDirs: TStrings = nil; Libs: TStrings = nil; ExtraCFlags: TStrings = nil): Boolean;
function CompileWithCrossC(const Spec: TCrossTargetSpec; const CSource, OutExe: string;
                           var OutputLog: string; ReleaseMode: Boolean = False;
                           IncludePaths: TStrings = nil; ExtraCSources: TStrings = nil;
                           LibDirs: TStrings = nil; Libs: TStrings = nil;
                           ExtraCFlags: TStrings = nil; DebugMode: Boolean = False;
                           Freestanding: Boolean = False): Boolean;
function CompileWithClangWasm(const CSource, OutWasm: string; var OutputLog: string; ReleaseMode: Boolean = False): Boolean;
function CompileWithPas2JS(const PascalSource, OutJS: string; var OutputLog: string; ReleaseMode: Boolean = False;
                           UnitPaths: TStrings = nil): Boolean;
function GenerateWasmHtmlWrapper(const WasmFileName, OutHtmlFile: string): Boolean;
function GenerateJSHtmlWrapper(const JSFileName, OutHtmlFile: string): Boolean;

procedure SplitCmdParams(const Params: string; List: TStrings);

implementation

procedure SplitCmdParams(const Params: string; List: TStrings);
var
  I: Integer;
  CurToken: string;
  InQuote, HadQuote: Boolean;
  QuoteChar: Char;
  Ch: Char;
begin
  List.Clear;
  CurToken := '';
  InQuote := False;
  HadQuote := False;
  QuoteChar := #0;
  I := 1;
  while I <= Length(Params) do
  begin
    Ch := Params[I];
    if InQuote then
    begin
      if Ch = QuoteChar then
      begin
        InQuote := False;
        QuoteChar := #0;
      end
      else
        CurToken := CurToken + Ch;
    end
    else
    begin
      if (Ch = '"') or (Ch = '''') then
      begin
        InQuote := True;
        HadQuote := True;
        QuoteChar := Ch;
      end
      else if Ch in [' ', #9, #10, #13] then
      begin
        if (CurToken <> '') or HadQuote then
        begin
          List.Add(CurToken);
          CurToken := '';
          HadQuote := False;
        end;
      end
      else
        CurToken := CurToken + Ch;
    end;
    Inc(I);
  end;
  if (CurToken <> '') or HadQuote then
    List.Add(CurToken);
end;

function RunCommandCaptureRaw(const ExePath, Params: string; const ExtraPathDir: string;
                              CaptureStdErr, TrimOut, NormalizeCRLF: Boolean; out OutText: string;
                              const ExtraEnvName: string = ''; const ExtraEnvVal: string = '';
                              OverrideEnv: Boolean = False): Integer;
var
  Proc: TProcess;
  Buffer: array[0..16383] of Byte;
  BytesRead: LongInt;
  StringStream: TStringStream;
  I, EqPos, EnvCnt: Integer;
  EnvLine, EnvKey, RawOut: string;
  {$IFDEF MSWINDOWS}
  OldPath: string;
  PathChanged: Boolean;
  {$ENDIF}
begin
  Result := -1;
  OutText := '';
  Proc := TProcess.Create(nil);
  StringStream := TStringStream.Create('');
  {$IFDEF MSWINDOWS}
  OldPath := '';
  PathChanged := False;
  {$ENDIF}
  try
    Proc.Executable := ExePath;
    Proc.Parameters.Clear;
    SplitCmdParams(Params, Proc.Parameters);
    if CaptureStdErr then
      Proc.Options := [poUsePipes, poStderrToOutPut]
    else
      Proc.Options := [poUsePipes];
    Proc.ShowWindow := swoNone;

    {$IFDEF MSWINDOWS}
    if ExtraPathDir <> '' then
    begin
      OldPath := SysUtils.GetEnvironmentVariable('PATH');
      Windows.SetEnvironmentVariableA(PAnsiChar('PATH'), PAnsiChar(ExtraPathDir + ';' + OldPath));
      PathChanged := True;
    end;
    {$ENDIF}

    if (ExtraEnvName <> '') and (OverrideEnv or (SysUtils.GetEnvironmentVariable(ExtraEnvName) = '')) then
    begin
      EnvCnt := SysUtils.GetEnvironmentVariableCount;
      for I := 1 to EnvCnt do
      begin
        EnvLine := SysUtils.GetEnvironmentString(I);
        if EnvLine = '' then Continue;
        if OverrideEnv then
        begin
          EqPos := Pos('=', EnvLine);
          if EqPos > 1 then
          begin
            EnvKey := Copy(EnvLine, 1, EqPos - 1);
            {$IFDEF MSWINDOWS}
            if SameText(EnvKey, ExtraEnvName) then Continue;
            {$ELSE}
            if EnvKey = ExtraEnvName then Continue;
            {$ENDIF}
          end;
        end;
        Proc.Environment.Add(EnvLine);
      end;
      Proc.Environment.Add(ExtraEnvName + '=' + ExtraEnvVal);
    end;

    try
      Proc.Execute;

      while Proc.Running or (Proc.Output.NumBytesAvailable > 0) or
            ((not CaptureStdErr) and Assigned(Proc.Stderr) and (Proc.Stderr.NumBytesAvailable > 0)) do
      begin
        if Proc.Output.NumBytesAvailable > 0 then
        begin
          BytesRead := Proc.Output.Read(Buffer[0], SizeOf(Buffer));
          if BytesRead > 0 then
            StringStream.WriteBuffer(Buffer[0], BytesRead);
        end
        else if (not CaptureStdErr) and Assigned(Proc.Stderr) and (Proc.Stderr.NumBytesAvailable > 0) then
          Proc.Stderr.Read(Buffer[0], SizeOf(Buffer))
        else
          Sleep(10);
      end;

      Result := Proc.ExitStatus;
      RawOut := StringStream.DataString;
      if NormalizeCRLF then
        RawOut := StringReplace(RawOut, #13#10, #10, [rfReplaceAll]);
      if TrimOut then
        OutText := Trim(RawOut)
      else
        OutText := RawOut;
    except
      on E: Exception do
      begin
        Result := -1;
        OutText := E.Message;
      end;
    end;
  finally
    {$IFDEF MSWINDOWS}
    if PathChanged then
      Windows.SetEnvironmentVariableA(PAnsiChar('PATH'), PAnsiChar(OldPath));
    {$ENDIF}
    StringStream.Free;
    Proc.Free;
  end;
end;

function RunCommandCapture(const ExePath, Params: string; const ExtraPathDir: string; var OutText: string): Integer;
begin
  Result := RunCommandCaptureRaw(ExePath, Params, ExtraPathDir, True, True, False, OutText);
end;

function RunCommandCaptureWithEnv(const ExePath, Params, ExtraPathDir, EnvName, EnvVal: string;
                                  var OutText: string): Integer;
begin
  Result := RunCommandCaptureRaw(ExePath, Params, ExtraPathDir, True, True, False, OutText,
                                 EnvName, EnvVal, EnvName <> '');
end;

function RunProcessCaptureExact(const ExePath, Params: string; const ExtraPathDir: string; out OutText: string;
                                NormalizeCRLF: Boolean = True; CaptureStdErr: Boolean = False;
                                const ExtraEnvName: string = ''; const ExtraEnvVal: string = ''): Integer;
begin
  Result := RunCommandCaptureRaw(ExePath, Params, ExtraPathDir, CaptureStdErr, False, NormalizeCRLF, OutText, ExtraEnvName, ExtraEnvVal);
end;

function GetHostOSName: string;
begin
  {$IFDEF MSWINDOWS}
  Result := 'windows';
  {$ELSE}
    {$IFDEF DARWIN}
    Result := 'macos';
    {$ELSE}
    Result := 'linux';
    {$ENDIF}
  {$ENDIF}
end;

function GetHostArchName: string;
begin
  {$IFDEF CPUAARCH64}
  Result := 'aarch64';
  {$ELSE}
    {$IFDEF CPUARM64}
    Result := 'aarch64';
    {$ELSE}
    Result := 'x86_64';
    {$ENDIF}
  {$ENDIF}
end;

function NormalizeTargetOS(const Raw: string; out NormOS: string): Boolean;
var
  S: string;
begin
  S := LowerCase(Trim(Raw));
  if S = '' then
  begin
    NormOS := '';
    Exit(True);
  end;
  if (S = 'linux') or (S = 'linux-gnu') or (S = 'linux-musl') then
    NormOS := 'linux'
  else if (S = 'windows') or (S = 'win') or (S = 'win64') or (S = 'win32') then
    NormOS := 'windows'
  else if (S = 'macos') or (S = 'darwin') or (S = 'osx') then
    NormOS := 'macos'
  else
  begin
    NormOS := '';
    Exit(False);
  end;
  Result := True;
end;

function NormalizeTargetArch(const Raw: string; out NormArch: string): Boolean;
var
  S: string;
begin
  S := LowerCase(Trim(Raw));
  if S = '' then
  begin
    NormArch := '';
    Exit(True);
  end;
  if (S = 'x86_64') or (S = 'amd64') or (S = 'x64') then
    NormArch := 'x86_64'
  else if (S = 'aarch64') or (S = 'arm64') then
    NormArch := 'aarch64'
  else
  begin
    NormArch := '';
    Exit(False);
  end;
  Result := True;
end;

function NormalizeTargetLibc(const Raw: string; out NormLibc: string): Boolean;
var
  S: string;
begin
  S := LowerCase(Trim(Raw));
  if S = '' then
  begin
    NormLibc := '';
    Exit(True);
  end;
  if (S = 'musl') then
    NormLibc := 'musl'
  else if (S = 'gnu') or (S = 'glibc') then
    NormLibc := 'gnu'
  else if (S = 'mingw') or (S = 'msvc') then
    NormLibc := 'gnu'
  else
  begin
    NormLibc := '';
    Exit(False);
  end;
  Result := True;
end;

function ResolveCrossTargetSpec(const RawOS, RawArch, RawTriple, RawLibc, RawSysroot, RawCrossTool: string;
                                StaticLink: Boolean; const RawDockerImage: string;
                                out Spec: TCrossTargetSpec; out ErrMsg: string): Boolean;
var
  HostOS, HostArch, ParsedOS, ParsedArch, ParsedLibc, Part, CleanTriple: string;
  Parts: TStringList;
  I: Integer;
begin
  Result := False;
  ErrMsg := '';
  FillChar(Spec, SizeOf(Spec), 0);
  HostOS := GetHostOSName;
  HostArch := GetHostArchName;

  Spec.OS := '';
  Spec.Arch := '';
  Spec.Libc := '';
  Spec.Sysroot := Trim(RawSysroot);
  Spec.StaticLink := StaticLink;
  Spec.DockerImage := Trim(RawDockerImage);
  Spec.CrossTool := LowerCase(Trim(RawCrossTool));
  if Spec.CrossTool = '' then Spec.CrossTool := 'auto';

  if (Spec.CrossTool <> 'auto') and (Spec.CrossTool <> 'zig') and
     (Spec.CrossTool <> 'clang') and (Spec.CrossTool <> 'docker') then
  begin
    ErrMsg := Format('Unsupported --cross-tool "%s". Supported drivers: auto, zig, clang, docker.', [RawCrossTool]);
    Exit(False);
  end;

  CleanTriple := LowerCase(Trim(RawTriple));
  if CleanTriple <> '' then
  begin
    Parts := TStringList.Create;
    try
      Parts.Delimiter := '-';
      Parts.StrictDelimiter := True;
      Parts.DelimitedText := CleanTriple;
      if Parts.Count < 2 then
      begin
        ErrMsg := Format('Invalid --target-triple "%s". Expected format like "x86_64-linux-musl" or "aarch64-linux-gnu".', [RawTriple]);
        Exit(False);
      end;

      if not NormalizeTargetArch(Parts[0], ParsedArch) then
      begin
        ErrMsg := Format('Unsupported architecture "%s" in target triple "%s". Supported: x86_64, aarch64.', [Parts[0], RawTriple]);
        Exit(False);
      end;
      Spec.Arch := ParsedArch;

      ParsedOS := '';
      ParsedLibc := '';
      for I := 1 to Parts.Count - 1 do
      begin
        Part := Trim(Parts[I]);
        if (Part = 'unknown') or (Part = 'pc') or (Part = 'apple') or (Part = 'none') then
          Continue;
        if (ParsedOS = '') and NormalizeTargetOS(Part, ParsedOS) then
          Continue;
        if (ParsedLibc = '') and NormalizeTargetLibc(Part, ParsedLibc) then
          Continue;
        ErrMsg := Format('Unrecognized segment "%s" in target triple "%s".', [Part, RawTriple]);
        Exit(False);
      end;
      if ParsedOS = '' then
      begin
        ErrMsg := Format('Missing OS in target triple "%s". Expected linux, windows, or macos/darwin.', [RawTriple]);
        Exit(False);
      end;
      Spec.OS := ParsedOS;
      Spec.Libc := ParsedLibc;
    finally
      Parts.Free;
    end;
  end;

  if Trim(RawOS) <> '' then
  begin
    if not NormalizeTargetOS(RawOS, ParsedOS) then
    begin
      ErrMsg := Format('Unsupported target OS "%s". Supported: linux, windows, macos.', [RawOS]);
      Exit(False);
    end;
    Spec.OS := ParsedOS;
  end;

  if Trim(RawArch) <> '' then
  begin
    if not NormalizeTargetArch(RawArch, ParsedArch) then
    begin
      ErrMsg := Format('Unsupported target architecture "%s". Supported: x86_64, aarch64.', [RawArch]);
      Exit(False);
    end;
    Spec.Arch := ParsedArch;
  end;

  if Trim(RawLibc) <> '' then
  begin
    if not NormalizeTargetLibc(RawLibc, ParsedLibc) then
    begin
      ErrMsg := Format('Unsupported --libc "%s". Supported: musl, gnu.', [RawLibc]);
      Exit(False);
    end;
    Spec.Libc := ParsedLibc;
  end;

  if Spec.OS = '' then Spec.OS := HostOS;
  if Spec.Arch = '' then Spec.Arch := HostArch;

  if Spec.OS = 'linux' then
  begin
    if Spec.Libc = '' then
    begin
      if Spec.StaticLink then
        Spec.Libc := 'musl'
      else
        Spec.Libc := 'gnu';
    end;
    Spec.Triple := Spec.Arch + '-linux-' + Spec.Libc;
    Spec.ZigTarget := Spec.Triple;
  end
  else if Spec.OS = 'windows' then
  begin
    if Spec.Libc = '' then Spec.Libc := 'gnu';
    Spec.Triple := Spec.Arch + '-w64-windows-gnu';
    Spec.ZigTarget := Spec.Arch + '-windows-gnu';
  end
  else // macos
  begin
    Spec.Libc := '';
    Spec.Triple := Spec.Arch + '-apple-darwin';
    Spec.ZigTarget := Spec.Arch + '-macos';
  end;

  Spec.IsForeign := (Spec.OS <> HostOS) or (Spec.Arch <> HostArch);
  Spec.UseCross := Spec.IsForeign or (RawTriple <> '') or (RawOS <> '') or (RawArch <> '') or
                   (Spec.Sysroot <> '') or (Spec.CrossTool <> 'auto') or Spec.StaticLink or
                   ((Spec.OS = 'linux') and (Spec.Libc = 'musl'));
  Result := True;
end;

function FindExeFullOnPath(const ExeName: string): string;
var
  EnvPath, Dir, Cand: string;
  Dirs: TStringList;
  I: Integer;
begin
  Result := '';
  if ExeName = '' then Exit;
  if (Pos('/', ExeName) > 0) or (Pos('\', ExeName) > 0) then
  begin
    if FileExists(ExeName) then
      Result := ExpandFileName(ExeName);
    Exit;
  end;
  EnvPath := SysUtils.GetEnvironmentVariable('PATH');
  if EnvPath = '' then Exit;
  Dirs := TStringList.Create;
  try
    Dirs.Delimiter := {$IFDEF MSWINDOWS}';'{$ELSE}':'{$ENDIF};
    Dirs.StrictDelimiter := True;
    Dirs.DelimitedText := EnvPath;
    for I := 0 to Dirs.Count - 1 do
    begin
      Dir := Trim(Dirs[I]);
      if Dir = '' then Continue;
      Cand := IncludeTrailingPathDelimiter(Dir) + ExeName;
      if FileExists(Cand) then
        Exit(ExpandFileName(Cand));
    end;
  finally
    Dirs.Free;
  end;
end;

function GetDefaultVcpkgTriplet(const Info: TToolchainInfo): string;
var
  EnvTriplet: string;
begin
  EnvTriplet := Trim(SysUtils.GetEnvironmentVariable('VCPKG_DEFAULT_TRIPLET'));
  if EnvTriplet <> '' then
    Exit(EnvTriplet);
  {$IFDEF MSWINDOWS}
  if Info.MSYS2BinDir <> '' then
    Result := 'x64-mingw-dynamic'
  else
    Result := 'x64-windows';
  {$ELSE}
  {$IFDEF DARWIN}
  if GetHostArchName = 'aarch64' then
    Result := 'arm64-osx'
  else
    Result := 'x64-osx';
  {$ELSE}
  if GetHostArchName = 'aarch64' then
    Result := 'arm64-linux'
  else
    Result := 'x64-linux';
  {$ENDIF}
  {$ENDIF}
end;

function ResolveVcpkgPrefix(const ProjectDir, ExplicitTriplet: string; const Info: TToolchainInfo;
                            out ResolvedTriplet: string): string;
var
  Cands: TStringList;
  CleanExp, EnvTriplet, Triplet, CandDir, NormProj, NormRoot: string;
  I: Integer;
begin
  Result := '';
  CleanExp := Trim(ExplicitTriplet);
  ResolvedTriplet := '';

  Cands := TStringList.Create;
  try
    if CleanExp <> '' then
      Cands.Add(CleanExp)
    else
    begin
      EnvTriplet := Trim(SysUtils.GetEnvironmentVariable('VCPKG_DEFAULT_TRIPLET'));
      if EnvTriplet <> '' then
        Cands.Add(EnvTriplet);
      {$IFDEF MSWINDOWS}
      if Cands.IndexOf('x64-mingw-dynamic') < 0 then Cands.Add('x64-mingw-dynamic');
      if Cands.IndexOf('x64-mingw-static') < 0 then Cands.Add('x64-mingw-static');
      if Cands.IndexOf('x64-windows') < 0 then Cands.Add('x64-windows');
      if Cands.IndexOf('x64-windows-static') < 0 then Cands.Add('x64-windows-static');
      {$ELSE}
      {$IFDEF DARWIN}
      if GetHostArchName = 'aarch64' then
      begin
        if Cands.IndexOf('arm64-osx') < 0 then Cands.Add('arm64-osx');
        if Cands.IndexOf('x64-osx') < 0 then Cands.Add('x64-osx');
      end
      else
      begin
        if Cands.IndexOf('x64-osx') < 0 then Cands.Add('x64-osx');
        if Cands.IndexOf('arm64-osx') < 0 then Cands.Add('arm64-osx');
      end;
      {$ELSE}
      if GetHostArchName = 'aarch64' then
      begin
        if Cands.IndexOf('arm64-linux') < 0 then Cands.Add('arm64-linux');
        if Cands.IndexOf('x64-linux') < 0 then Cands.Add('x64-linux');
      end
      else
      begin
        if Cands.IndexOf('x64-linux') < 0 then Cands.Add('x64-linux');
        if Cands.IndexOf('arm64-linux') < 0 then Cands.Add('arm64-linux');
      end;
      {$ENDIF}
      {$ENDIF}
    end;

    NormProj := ExcludeTrailingPathDelimiter(Trim(ProjectDir));
    NormRoot := ExcludeTrailingPathDelimiter(Trim(Info.VcpkgRootDir));
    if (NormRoot = '') and DirectoryExists(SysUtils.GetEnvironmentVariable('VCPKG_ROOT')) then
      NormRoot := ExcludeTrailingPathDelimiter(Trim(SysUtils.GetEnvironmentVariable('VCPKG_ROOT')));

    for I := 0 to Cands.Count - 1 do
    begin
      Triplet := Cands[I];
      if NormProj <> '' then
      begin
        CandDir := NormProj + PathDelim + 'vcpkg_installed' + PathDelim + Triplet;
        if DirectoryExists(CandDir) then
        begin
          ResolvedTriplet := Triplet;
          Exit(ExpandFileName(CandDir));
        end;
      end;
      if NormRoot <> '' then
      begin
        CandDir := NormRoot + PathDelim + 'installed' + PathDelim + Triplet;
        if DirectoryExists(CandDir) then
        begin
          ResolvedTriplet := Triplet;
          Exit(ExpandFileName(CandDir));
        end;
      end;
    end;
  finally
    Cands.Free;
  end;

  if CleanExp <> '' then
    ResolvedTriplet := CleanExp
  else
    ResolvedTriplet := GetDefaultVcpkgTriplet(Info);
end;

function ResolveConfiguredFpcExe(const RawPath: string): string;
var
  Clean, SubDir: string;
  SR: TSearchRec;
begin
  Result := '';
  Clean := ExcludeTrailingPathDelimiter(Trim(RawPath));
  if Clean = '' then Exit;
  if FileExists(Clean) and (not DirectoryExists(Clean)) then
    Exit(ExpandFileName(Clean));
  if not DirectoryExists(Clean) then Exit;

  {$IFDEF MSWINDOWS}
  if FileExists(Clean + '\fpc.exe') then Exit(ExpandFileName(Clean + '\fpc.exe'));
  if FileExists(Clean + '\bin\x86_64-win64\fpc.exe') then Exit(ExpandFileName(Clean + '\bin\x86_64-win64\fpc.exe'));
  if FileExists(Clean + '\bin\i386-win32\fpc.exe') then Exit(ExpandFileName(Clean + '\bin\i386-win32\fpc.exe'));
  if FileExists(Clean + '\bin\fpc.exe') then Exit(ExpandFileName(Clean + '\bin\fpc.exe'));
  if FileExists(Clean + '\x86_64-win64\fpc.exe') then Exit(ExpandFileName(Clean + '\x86_64-win64\fpc.exe'));
  if FileExists(Clean + '\i386-win32\fpc.exe') then Exit(ExpandFileName(Clean + '\i386-win32\fpc.exe'));
  if DirectoryExists(Clean + '\fpc') then
  begin
    if FindFirst(Clean + '\fpc\*', faDirectory, SR) = 0 then
    try
      repeat
        if ((SR.Attr and faDirectory) <> 0) and (SR.Name <> '.') and (SR.Name <> '..') then
        begin
          SubDir := Clean + '\fpc\' + SR.Name;
          if FileExists(SubDir + '\bin\x86_64-win64\fpc.exe') then
            Exit(ExpandFileName(SubDir + '\bin\x86_64-win64\fpc.exe'));
          if FileExists(SubDir + '\bin\i386-win32\fpc.exe') then
            Exit(ExpandFileName(SubDir + '\bin\i386-win32\fpc.exe'));
        end;
      until FindNext(SR) <> 0;
    finally
      SysUtils.FindClose(SR);
    end;
  end;
  {$ELSE}
  if FileExists(Clean + '/fpc') then Exit(ExpandFileName(Clean + '/fpc'));
  if FileExists(Clean + '/bin/fpc') then Exit(ExpandFileName(Clean + '/bin/fpc'));
  {$ENDIF}
end;

function ResolveConfiguredPas2JsExe(const RawPath: string): string;
var
  Clean: string;
begin
  Result := '';
  Clean := ExcludeTrailingPathDelimiter(Trim(RawPath));
  if Clean = '' then Exit;
  if FileExists(Clean) and (not DirectoryExists(Clean)) then
    Exit(ExpandFileName(Clean));
  if not DirectoryExists(Clean) then Exit;

  {$IFDEF MSWINDOWS}
  if FileExists(Clean + '\pas2js.exe') then Exit(ExpandFileName(Clean + '\pas2js.exe'));
  if FileExists(Clean + '\bin\pas2js.exe') then Exit(ExpandFileName(Clean + '\bin\pas2js.exe'));
  if FileExists(Clean + '\bin\x86_64-win64\pas2js.exe') then Exit(ExpandFileName(Clean + '\bin\x86_64-win64\pas2js.exe'));
  if FileExists(Clean + '\x86_64-win64\pas2js.exe') then Exit(ExpandFileName(Clean + '\x86_64-win64\pas2js.exe'));
  if FileExists(Clean + '\bin\i386-win32\pas2js.exe') then Exit(ExpandFileName(Clean + '\bin\i386-win32\pas2js.exe'));
  {$ELSE}
  if FileExists(Clean + '/pas2js') then Exit(ExpandFileName(Clean + '/pas2js'));
  if FileExists(Clean + '/bin/pas2js') then Exit(ExpandFileName(Clean + '/bin/pas2js'));
  if FileExists(Clean + '/bin/x86_64-linux/pas2js') then Exit(ExpandFileName(Clean + '/bin/x86_64-linux/pas2js'));
  {$ENDIF}
end;

function HasMsys2BinTools(const Dir: string): Boolean;
begin
  {$IFDEF MSWINDOWS}
  Result := FileExists(Dir + '\gcc.exe') or FileExists(Dir + '\clang.exe') or FileExists(Dir + '\pkg-config.exe');
  {$ELSE}
  Result := FileExists(Dir + '/gcc') or FileExists(Dir + '/clang') or FileExists(Dir + '/pkg-config');
  {$ENDIF}
end;

function ResolveConfiguredMsys2BinDir(const RawPath, PreferredSubsystem: string; out OutRoot, OutSubsystem: string): string;
var
  Clean, Pref, Sub, Cand: string;
  Subs: array of string;
  I: Integer;
begin
  Result := '';
  OutRoot := '';
  OutSubsystem := '';
  Clean := ExcludeTrailingPathDelimiter(Trim(RawPath));
  if Clean = '' then Exit;
  if FileExists(Clean) and (not DirectoryExists(Clean)) then
    Clean := ExcludeTrailingPathDelimiter(ExtractFileDir(Clean));
  if not DirectoryExists(Clean) then Exit;

  if HasMsys2BinTools(Clean) then
  begin
    Result := ExpandFileName(Clean);
    OutSubsystem := LowerCase(ExtractFileName(ExcludeTrailingPathDelimiter(ExtractFileDir(Result))));
    OutRoot := ExcludeTrailingPathDelimiter(ExtractFileDir(ExtractFileDir(Result)));
    Exit;
  end;

  if DirectoryExists(Clean + PathDelim + 'bin') and HasMsys2BinTools(Clean + PathDelim + 'bin') then
  begin
    Result := ExpandFileName(Clean + PathDelim + 'bin');
    OutSubsystem := LowerCase(ExtractFileName(Clean));
    OutRoot := ExcludeTrailingPathDelimiter(ExtractFileDir(Clean));
    Exit;
  end;

  Pref := LowerCase(Trim(PreferredSubsystem));
  SetLength(Subs, 0);
  if Pref <> '' then
  begin
    SetLength(Subs, 5);
    Subs[0] := Pref;
    Subs[1] := 'ucrt64';
    Subs[2] := 'mingw64';
    Subs[3] := 'clang64';
    Subs[4] := 'mingw32';
  end
  else
  begin
    SetLength(Subs, 4);
    Subs[0] := 'ucrt64';
    Subs[1] := 'mingw64';
    Subs[2] := 'clang64';
    Subs[3] := 'mingw32';
  end;

  for I := 0 to High(Subs) do
  begin
    Sub := Subs[I];
    Cand := Clean + PathDelim + Sub + PathDelim + 'bin';
    if DirectoryExists(Cand) and HasMsys2BinTools(Cand) then
    begin
      Result := ExpandFileName(Cand);
      OutRoot := ExpandFileName(Clean);
      OutSubsystem := Sub;
      Exit;
    end;
  end;
end;

function ResolveConfiguredToolExe(const RawPath: string; const ExeNames: array of string): string;
var
  Clean, Cand: string;
  I: Integer;
begin
  Result := '';
  Clean := ExcludeTrailingPathDelimiter(Trim(RawPath));
  if Clean = '' then Exit;
  if FileExists(Clean) and (not DirectoryExists(Clean)) then
    Exit(ExpandFileName(Clean));
  if not DirectoryExists(Clean) then Exit;

  for I := 0 to High(ExeNames) do
  begin
    Cand := Clean + PathDelim + ExeNames[I];
    if FileExists(Cand) then Exit(ExpandFileName(Cand));
    Cand := Clean + PathDelim + 'bin' + PathDelim + ExeNames[I];
    if FileExists(Cand) then Exit(ExpandFileName(Cand));
  end;
end;

function FormatSourceTag(const Src: string): string;
var
  V: string;
begin
  V := Trim(Src);
  if (V = '') or SameText(V, 'auto') then
    Exit('[auto]');
  if Pos('env (', V) = 1 then
  begin
    V := Copy(V, 6, Length(V) - 5);
    if (Length(V) > 0) and (V[Length(V)] = ')') then
      V := Copy(V, 1, Length(V) - 1);
    Exit('[env: ' + V + ']');
  end;
  if Pos('project (', V) = 1 then
    Exit('[project]');
  if Pos('config (', V) = 1 then
    Exit('[config]');
  Result := '[' + V + ']';
end;

procedure AppendConfigWarning(var Info: TToolchainInfo; const Msg: string);
begin
  if Trim(Msg) = '' then Exit;
  if Info.ConfigWarnings = '' then
    Info.ConfigWarnings := Msg
  else
    Info.ConfigWarnings := Info.ConfigWarnings + LineEnding + Msg;
end;

function DetectToolchain: TToolchainInfo;
var
  CandidatePaths: array of string;
  Cfg: TConfiguredToolchain;
  P, VcpkgRootEnv, OutText, ResolvedPath, CfgMsysRoot, CfgMsysSub, PasFpcSibling: string;
  Code, NewLinePos: Integer;
  HasConfiguredMsys2: Boolean;
begin
  Result := Default(TToolchainInfo);
  Cfg := LoadEffectiveToolchainConfig;
  Result.GlobalConfigPath := Cfg.GlobalConfigPath;
  Result.ProjectConfigPath := Cfg.ProjectConfigPath;
  HasConfiguredMsys2 := False;

  // --- 0. Pre-resolve configured MSYS2 root/subsystem (on Windows) ---
  {$IFDEF MSWINDOWS}
  if Cfg.MSYS2 <> '' then
  begin
    P := ResolveConfiguredMsys2BinDir(Cfg.MSYS2, Cfg.MSYS2Subsystem, CfgMsysRoot, CfgMsysSub);
    if P <> '' then
    begin
      Result.MSYS2BinDir := P;
      Result.MSYS2RootDir := CfgMsysRoot;
      Result.MSYS2Subsystem := CfgMsysSub;
      Result.MSYS2Source := Cfg.MSYS2Source;
      HasConfiguredMsys2 := True;
    end
    else
      AppendConfigWarning(Result, Format('[WARN] Configured toolchain.msys2 ("%s", %s) not found; falling back to [auto].',
        [Cfg.MSYS2, FormatSourceTag(Cfg.MSYS2Source)]));
  end;
  {$ENDIF}

  // --- 1. Free Pascal (FPC) Detection ---
  if Cfg.FPC <> '' then
  begin
    P := ResolveConfiguredFpcExe(Cfg.FPC);
    if (P <> '') and (RunCommandCapture(P, '-iV', '', OutText) = 0) then
    begin
      Result.FPCFound := True;
      Result.FPCPath := P;
      Result.FPCVersion := OutText;
      Result.FPCSource := Cfg.FPCSource;
    end
    else
      AppendConfigWarning(Result, Format('[WARN] Configured toolchain.fpc ("%s", %s) not found or invalid; falling back to [auto].',
        [Cfg.FPC, FormatSourceTag(Cfg.FPCSource)]));
  end;

  if not Result.FPCFound then
  begin
    {$IFDEF MSWINDOWS}
    SetLength(CandidatePaths, 3);
    CandidatePaths[0] := 'fpc.exe'; // System PATH
    CandidatePaths[1] := 'C:\lazarus\fpc\3.2.2\bin\x86_64-win64\fpc.exe';
    CandidatePaths[2] := 'C:\fpc\3.2.2\bin\i386-win32\fpc.exe';
    {$ELSE}
    SetLength(CandidatePaths, 3);
    CandidatePaths[0] := 'fpc'; // Linux/macOS System PATH
    CandidatePaths[1] := '/usr/bin/fpc';
    CandidatePaths[2] := '/usr/local/bin/fpc';
    {$ENDIF}

    for P in CandidatePaths do
    begin
      if (P = 'fpc.exe') or (P = 'fpc') or FileExists(P) then
      begin
        Code := RunCommandCapture(P, '-iV', '', OutText);
        if Code = 0 then
        begin
          Result.FPCFound := True;
          Result.FPCPath := P;
          Result.FPCVersion := OutText;
          Result.FPCSource := 'auto';
          Break;
        end;
      end;
    end;
  end;

  // --- 2. GCC Detection (MSYS2 on Windows / Native on Linux and macOS) ---
  if Cfg.GCC <> '' then
  begin
    P := ResolveConfiguredToolExe(Cfg.GCC, [{$IFDEF MSWINDOWS}'gcc.exe'{$ELSE}'gcc'{$ENDIF}]);
    if P <> '' then
    begin
      {$IFDEF MSWINDOWS}
      if (Result.MSYS2BinDir = '') and (Pos('msys', LowerCase(P)) > 0) then
        Result.MSYS2BinDir := ExtractFileDir(P);
      {$ENDIF}
      Code := RunCommandCapture(P, '--version', Result.MSYS2BinDir, OutText);
      if (Code = 0) and (Pos('2.95', OutText) = 0) then
      begin
        Result.GCCFound := True;
        Result.GCCPath := P;
        Result.GCCSource := Cfg.GCCSource;
        if Length(OutText) > 60 then
          Result.GCCVersion := Copy(OutText, 1, Pos(#10, OutText) - 1)
        else
          Result.GCCVersion := OutText;
      end
      else
        AppendConfigWarning(Result, Format('[WARN] Configured toolchain.gcc ("%s", %s) failed version check; falling back to [auto].',
          [Cfg.GCC, FormatSourceTag(Cfg.GCCSource)]));
    end
    else
      AppendConfigWarning(Result, Format('[WARN] Configured toolchain.gcc ("%s", %s) not found; falling back to [auto].',
        [Cfg.GCC, FormatSourceTag(Cfg.GCCSource)]));
  end;

  if not Result.GCCFound then
  begin
    {$IFDEF MSWINDOWS}
    SetLength(CandidatePaths, 0);
    if Result.MSYS2BinDir <> '' then
    begin
      SetLength(CandidatePaths, Length(CandidatePaths) + 1);
      CandidatePaths[High(CandidatePaths)] := IncludeTrailingPathDelimiter(Result.MSYS2BinDir) + 'gcc.exe';
    end;
    if (Cfg.MSYS2Subsystem <> '') and DirectoryExists('C:\msys64\' + Cfg.MSYS2Subsystem + '\bin') then
    begin
      SetLength(CandidatePaths, Length(CandidatePaths) + 1);
      CandidatePaths[High(CandidatePaths)] := 'C:\msys64\' + Cfg.MSYS2Subsystem + '\bin\gcc.exe';
    end;
    SetLength(CandidatePaths, Length(CandidatePaths) + 5);
    CandidatePaths[High(CandidatePaths) - 4] := 'C:\msys64\ucrt64\bin\gcc.exe';
    CandidatePaths[High(CandidatePaths) - 3] := 'C:\msys64\mingw64\bin\gcc.exe';
    CandidatePaths[High(CandidatePaths) - 2] := 'C:\msys64\clang64\bin\gcc.exe';
    CandidatePaths[High(CandidatePaths) - 1] := 'C:\msys2\mingw64\bin\gcc.exe';
    CandidatePaths[High(CandidatePaths)] := 'gcc.exe';
    {$ELSE}
    SetLength(CandidatePaths, 5);
    CandidatePaths[0] := 'gcc';
    CandidatePaths[1] := '/usr/bin/gcc';
    CandidatePaths[2] := '/usr/local/bin/gcc';
    CandidatePaths[3] := 'clang';
    CandidatePaths[4] := '/usr/bin/clang';
    {$ENDIF}

    for P in CandidatePaths do
    begin
      if (P = 'gcc.exe') or (P = 'gcc') or (P = 'clang') or FileExists(P) then
      begin
        {$IFDEF MSWINDOWS}
        if not HasConfiguredMsys2 then
        begin
          if Pos('msys', LowerCase(P)) > 0 then
            Result.MSYS2BinDir := ExtractFileDir(P)
          else
            Result.MSYS2BinDir := '';
        end;
        {$ELSE}
        Result.MSYS2BinDir := '';
        {$ENDIF}

        Code := RunCommandCapture(P, '--version', Result.MSYS2BinDir, OutText);
        // Ignore FPC legacy 2.95 stub
        if (Code = 0) and (Pos('2.95', OutText) = 0) then
        begin
          Result.GCCFound := True;
          Result.GCCPath := P;
          if HasConfiguredMsys2 and SameText(ExtractFileDir(P), Result.MSYS2BinDir) then
            Result.GCCSource := Result.MSYS2Source
          else
            Result.GCCSource := 'auto';
          if Length(OutText) > 60 then
            Result.GCCVersion := Copy(OutText, 1, Pos(#10, OutText) - 1)
          else
            Result.GCCVersion := OutText;
          Break;
        end;
      end;
    end;
  end;

  // --- 3. Clang Detection (LLVM / WebAssembly wasm32) ---
  if Cfg.Clang <> '' then
  begin
    P := ResolveConfiguredToolExe(Cfg.Clang, [{$IFDEF MSWINDOWS}'clang.exe'{$ELSE}'clang'{$ENDIF}]);
    if (P <> '') and (RunCommandCapture(P, '--version', Result.MSYS2BinDir, OutText) = 0) then
    begin
      Result.ClangFound := True;
      Result.ClangPath := P;
      Result.ClangSource := Cfg.ClangSource;
      if Pos(#10, OutText) > 0 then
        Result.ClangVersion := Trim(Copy(OutText, 1, Pos(#10, OutText) - 1))
      else
        Result.ClangVersion := Trim(OutText);
    end
    else
      AppendConfigWarning(Result, Format('[WARN] Configured toolchain.clang ("%s", %s) not found or invalid; falling back to [auto].',
        [Cfg.Clang, FormatSourceTag(Cfg.ClangSource)]));
  end;

  if not Result.ClangFound then
  begin
    {$IFDEF MSWINDOWS}
    SetLength(CandidatePaths, 0);
    if Result.MSYS2BinDir <> '' then
    begin
      SetLength(CandidatePaths, 1);
      CandidatePaths[0] := IncludeTrailingPathDelimiter(Result.MSYS2BinDir) + 'clang.exe';
    end;
    SetLength(CandidatePaths, Length(CandidatePaths) + 5);
    CandidatePaths[High(CandidatePaths) - 4] := 'C:\msys64\ucrt64\bin\clang.exe';
    CandidatePaths[High(CandidatePaths) - 3] := 'C:\msys64\clang64\bin\clang.exe';
    CandidatePaths[High(CandidatePaths) - 2] := 'C:\tools\msys64\ucrt64\bin\clang.exe';
    CandidatePaths[High(CandidatePaths) - 1] := 'C:\msys2\ucrt64\bin\clang.exe';
    CandidatePaths[High(CandidatePaths)] := 'clang.exe';
    {$ELSE}
    SetLength(CandidatePaths, 3);
    CandidatePaths[0] := 'clang';
    CandidatePaths[1] := '/usr/bin/clang';
    CandidatePaths[2] := '/usr/local/bin/clang';
    {$ENDIF}

    for P in CandidatePaths do
    begin
      if (P = 'clang.exe') or (P = 'clang') or FileExists(P) then
      begin
        Code := RunCommandCapture(P, '--version', Result.MSYS2BinDir, OutText);
        if Code = 0 then
        begin
          Result.ClangFound := True;
          Result.ClangPath := P;
          if HasConfiguredMsys2 and SameText(ExtractFileDir(P), Result.MSYS2BinDir) then
            Result.ClangSource := Result.MSYS2Source
          else
            Result.ClangSource := 'auto';
          if Pos(#10, OutText) > 0 then
            Result.ClangVersion := Trim(Copy(OutText, 1, Pos(#10, OutText) - 1))
          else
            Result.ClangVersion := Trim(OutText);
          Break;
        end;
      end;
    end;
  end;

  // --- 4. Pas2JS Detection (Free Pascal Web JavaScript Compiler) ---
  if Cfg.Pas2JS <> '' then
  begin
    P := ResolveConfiguredPas2JsExe(Cfg.Pas2JS);
    if (P <> '') and (RunCommandCapture(P, '-iV', '', OutText) = 0) then
    begin
      Result.Pas2JSFound := True;
      Result.Pas2JSPath := P;
      Result.Pas2JSVersion := Trim(OutText);
      Result.Pas2JSSource := Cfg.Pas2JSSource;
    end
    else
      AppendConfigWarning(Result, Format('[WARN] Configured toolchain.pas2js ("%s", %s) not found or invalid; falling back to [auto].',
        [Cfg.Pas2JS, FormatSourceTag(Cfg.Pas2JSSource)]));
  end;

  if not Result.Pas2JSFound then
  begin
    {$IFDEF MSWINDOWS}
    PasFpcSibling := '';
    if Result.FPCFound and (ExtractFileDir(Result.FPCPath) <> '') then
      PasFpcSibling := IncludeTrailingPathDelimiter(ExtractFileDir(Result.FPCPath)) + 'pas2js.exe';
    SetLength(CandidatePaths, 3);
    CandidatePaths[0] := 'pas2js.exe';
    CandidatePaths[1] := PasFpcSibling;
    CandidatePaths[2] := 'C:\lazarus\fpc\3.2.2\bin\x86_64-win64\pas2js.exe';
    {$ELSE}
    PasFpcSibling := '';
    if Result.FPCFound and (ExtractFileDir(Result.FPCPath) <> '') then
      PasFpcSibling := IncludeTrailingPathDelimiter(ExtractFileDir(Result.FPCPath)) + 'pas2js';
    SetLength(CandidatePaths, 4);
    CandidatePaths[0] := 'pas2js';
    CandidatePaths[1] := PasFpcSibling;
    CandidatePaths[2] := '/usr/bin/pas2js';
    CandidatePaths[3] := '/usr/local/bin/pas2js';
    {$ENDIF}

    for P in CandidatePaths do
    begin
      if (P = 'pas2js.exe') or (P = 'pas2js') or ((P <> '') and FileExists(P)) then
      begin
        Code := RunCommandCapture(P, '-iV', '', OutText);
        if Code = 0 then
        begin
          Result.Pas2JSFound := True;
          Result.Pas2JSPath := P;
          Result.Pas2JSVersion := Trim(OutText);
          Result.Pas2JSSource := 'auto';
          Break;
        end;
      end;
    end;
  end;

  // --- 5. MSYS2 Ecosystem (pkg-config, pacman, objdump, dlltool) ---
  {$IFDEF MSWINDOWS}
  if Result.MSYS2BinDir <> '' then
  begin
    if Result.MSYS2Source = '' then
      Result.MSYS2Source := 'auto';
    P := ExcludeTrailingPathDelimiter(Result.MSYS2BinDir);
    if Result.MSYS2Subsystem = '' then
      Result.MSYS2Subsystem := LowerCase(ExtractFileName(ExtractFileDir(P)));
    if Result.MSYS2RootDir = '' then
      Result.MSYS2RootDir := ExtractFileDir(ExtractFileDir(P));
    if FileExists(Result.MSYS2RootDir + '\usr\bin\pacman.exe') then
    begin
      Result.PacmanFound := True;
      Result.PacmanPath := Result.MSYS2RootDir + '\usr\bin\pacman.exe';
    end;
    if FileExists(P + '\pkg-config.exe') then
    begin
      Result.PkgConfigFound := True;
      Result.PkgConfigPath := P + '\pkg-config.exe';
    end;
    if FileExists(P + '\objdump.exe') then
    begin
      Result.ObjdumpFound := True;
      Result.ObjdumpPath := P + '\objdump.exe';
    end;
    if FileExists(P + '\dlltool.exe') then
    begin
      Result.DlltoolFound := True;
      Result.DlltoolPath := P + '\dlltool.exe';
    end;
  end;
  if not Result.PkgConfigFound then
  begin
    SetLength(CandidatePaths, 3);
    CandidatePaths[0] := 'C:\msys64\ucrt64\bin\pkg-config.exe';
    CandidatePaths[1] := 'C:\msys64\mingw64\bin\pkg-config.exe';
    CandidatePaths[2] := 'pkg-config.exe';
    for P in CandidatePaths do
    begin
      if (P = 'pkg-config.exe') or FileExists(P) then
      begin
        if RunCommandCapture(P, '--version', Result.MSYS2BinDir, OutText) = 0 then
        begin
          Result.PkgConfigFound := True;
          Result.PkgConfigPath := P;
          if (Result.MSYS2BinDir = '') and (Pos('msys', LowerCase(P)) > 0) then
          begin
            Result.MSYS2BinDir := ExtractFileDir(P);
            Result.MSYS2Subsystem := LowerCase(ExtractFileName(ExtractFileDir(Result.MSYS2BinDir)));
            Result.MSYS2RootDir := ExtractFileDir(ExtractFileDir(Result.MSYS2BinDir));
          end;
          Break;
        end;
      end;
    end;
  end;
  if (not Result.PacmanFound) and FileExists('C:\msys64\usr\bin\pacman.exe') then
  begin
    Result.PacmanFound := True;
    Result.PacmanPath := 'C:\msys64\usr\bin\pacman.exe';
    if Result.MSYS2RootDir = '' then Result.MSYS2RootDir := 'C:\msys64';
    if Result.MSYS2Subsystem = '' then Result.MSYS2Subsystem := 'ucrt64';
  end;
  if not Result.ObjdumpFound then
  begin
    SetLength(CandidatePaths, 3);
    CandidatePaths[0] := 'C:\msys64\ucrt64\bin\objdump.exe';
    CandidatePaths[1] := 'C:\msys64\mingw64\bin\objdump.exe';
    CandidatePaths[2] := 'objdump.exe';
    for P in CandidatePaths do
      if (P = 'objdump.exe') or FileExists(P) then
        if RunCommandCapture(P, '--version', Result.MSYS2BinDir, OutText) = 0 then
        begin
          Result.ObjdumpFound := True;
          Result.ObjdumpPath := P;
          Break;
        end;
  end;
  if not Result.DlltoolFound then
  begin
    SetLength(CandidatePaths, 3);
    CandidatePaths[0] := 'C:\msys64\ucrt64\bin\dlltool.exe';
    CandidatePaths[1] := 'C:\msys64\mingw64\bin\dlltool.exe';
    CandidatePaths[2] := 'dlltool.exe';
    for P in CandidatePaths do
      if (P = 'dlltool.exe') or FileExists(P) then
        if RunCommandCapture(P, '--version', Result.MSYS2BinDir, OutText) = 0 then
        begin
          Result.DlltoolFound := True;
          Result.DlltoolPath := P;
          Break;
        end;
  end;
  {$ELSE}
  SetLength(CandidatePaths, 3);
  CandidatePaths[0] := 'pkg-config';
  CandidatePaths[1] := '/usr/bin/pkg-config';
  CandidatePaths[2] := '/usr/local/bin/pkg-config';
  for P in CandidatePaths do
    if (P = 'pkg-config') or FileExists(P) then
      if RunCommandCapture(P, '--version', '', OutText) = 0 then
      begin
        Result.PkgConfigFound := True;
        Result.PkgConfigPath := P;
        Break;
      end;
  {$ENDIF}

  // --- 6. Free Pascal Ecosystem (fppkg, FPC units, Lazarus OPM) ---
  SetLength(CandidatePaths, 2);
  if Result.FPCFound and (ExtractFileDir(Result.FPCPath) <> '') then
    CandidatePaths[0] := IncludeTrailingPathDelimiter(ExtractFileDir(Result.FPCPath)) +
                         {$IFDEF MSWINDOWS}'fppkg.exe'{$ELSE}'fppkg'{$ENDIF}
  else
    CandidatePaths[0] := {$IFDEF MSWINDOWS}'fppkg.exe'{$ELSE}'fppkg'{$ENDIF};
  CandidatePaths[1] := {$IFDEF MSWINDOWS}'fppkg.exe'{$ELSE}'fppkg'{$ENDIF};
  for P in CandidatePaths do
  begin
    if (P = 'fppkg.exe') or (P = 'fppkg') or FileExists(P) then
    begin
      if RunCommandCapture(P, '--version', '', OutText) = 0 then
      begin
        Result.FppkgFound := True;
        Result.FppkgPath := P;
        Break;
      end;
    end;
  end;

  {$IFDEF MSWINDOWS}
  if Result.FPCFound and (Pos('bin\', LowerCase(Result.FPCPath)) > 0) then
  begin
    P := ExpandFileName(ExtractFileDir(Result.FPCPath) + '\..\..\units\x86_64-win64');
    if DirectoryExists(P) then
      Result.FpcUnitsDir := P;
  end;
  if (Result.FpcUnitsDir = '') and DirectoryExists('C:\lazarus\fpc\3.2.2\units\x86_64-win64') then
    Result.FpcUnitsDir := 'C:\lazarus\fpc\3.2.2\units\x86_64-win64';

  P := SysUtils.GetEnvironmentVariable('LOCALAPPDATA');
  if P <> '' then
  begin
    if DirectoryExists(P + '\FreePascal\fppkg') then
      Result.FppkgUnitsDir := P + '\FreePascal\fppkg';
    if DirectoryExists(P + '\lazarus\onlinepackagemanager\packages') then
      Result.LazarusOpmDir := P + '\lazarus\onlinepackagemanager\packages';
  end;
  {$ELSE}
  P := SysUtils.GetEnvironmentVariable('HOME');
  if P <> '' then
  begin
    if DirectoryExists(P + '/.fppkg') then
      Result.FppkgUnitsDir := P + '/.fppkg';
    if DirectoryExists(P + '/.lazarus/onlinepackagemanager/packages') then
      Result.LazarusOpmDir := P + '/.lazarus/onlinepackagemanager/packages';
  end;
  if DirectoryExists('/usr/lib/fpc') then
    Result.FpcUnitsDir := '/usr/lib/fpc';
  {$ENDIF}

  // --- 7. Cross-Compilation Tools (ld.lld, zig cc, docker/podman) ---
  {$IFDEF MSWINDOWS}
  SetLength(CandidatePaths, 4);
  if Result.MSYS2BinDir <> '' then
    CandidatePaths[0] := IncludeTrailingPathDelimiter(Result.MSYS2BinDir) + 'ld.lld.exe'
  else
    CandidatePaths[0] := 'ld.lld.exe';
  CandidatePaths[1] := 'C:\msys64\ucrt64\bin\ld.lld.exe';
  CandidatePaths[2] := 'C:\msys64\clang64\bin\ld.lld.exe';
  CandidatePaths[3] := 'ld.lld.exe';
  {$ELSE}
  SetLength(CandidatePaths, 3);
  CandidatePaths[0] := 'ld.lld';
  CandidatePaths[1] := '/usr/bin/ld.lld';
  CandidatePaths[2] := '/usr/local/bin/ld.lld';
  {$ENDIF}
  for P in CandidatePaths do
  begin
    if (P = 'ld.lld.exe') or (P = 'ld.lld') or FileExists(P) then
      if RunCommandCapture(P, '--version', Result.MSYS2BinDir, OutText) = 0 then
      begin
        Result.LLDFound := True;
        Result.LLDPath := P;
        Break;
      end;
  end;

  if Cfg.Zig <> '' then
  begin
    P := ResolveConfiguredToolExe(Cfg.Zig, [{$IFDEF MSWINDOWS}'zig.exe'{$ELSE}'zig'{$ENDIF}]);
    if (P <> '') and (RunCommandCapture(P, 'version', Result.MSYS2BinDir, OutText) = 0) then
    begin
      Result.ZigFound := True;
      Result.ZigPath := P;
      Result.ZigVersion := Trim(OutText);
      Result.ZigSource := Cfg.ZigSource;
    end
    else
      AppendConfigWarning(Result, Format('[WARN] Configured toolchain.zig ("%s", %s) not found or invalid; falling back to [auto].',
        [Cfg.Zig, FormatSourceTag(Cfg.ZigSource)]));
  end;
  if not Result.ZigFound then
  begin
    {$IFDEF MSWINDOWS}
    SetLength(CandidatePaths, 6);
    CandidatePaths[0] := 'zig.exe';
    CandidatePaths[1] := 'C:\zig\zig.exe';
    CandidatePaths[2] := SysUtils.GetEnvironmentVariable('LOCALAPPDATA') + '\Programs\zig\zig.exe';
    CandidatePaths[3] := SysUtils.GetEnvironmentVariable('USERPROFILE') + '\scoop\shims\zig.exe';
    CandidatePaths[4] := 'C:\ProgramData\chocolatey\bin\zig.exe';
    if Result.MSYS2BinDir <> '' then
      CandidatePaths[5] := IncludeTrailingPathDelimiter(Result.MSYS2BinDir) + 'zig.exe'
    else
      CandidatePaths[5] := 'C:\msys64\ucrt64\bin\zig.exe';
    {$ELSE}
    SetLength(CandidatePaths, 4);
    CandidatePaths[0] := 'zig';
    CandidatePaths[1] := '/usr/bin/zig';
    CandidatePaths[2] := '/usr/local/bin/zig';
    CandidatePaths[3] := '/opt/zig/zig';
    {$ENDIF}
    for P in CandidatePaths do
    begin
      if (P = 'zig.exe') or (P = 'zig') or FileExists(P) then
      begin
        Code := RunCommandCapture(P, 'version', Result.MSYS2BinDir, OutText);
        if Code = 0 then
        begin
          Result.ZigFound := True;
          Result.ZigPath := P;
          Result.ZigVersion := Trim(OutText);
          Result.ZigSource := 'auto';
          Break;
        end;
      end;
    end;
  end;

  if Cfg.Docker <> '' then
  begin
    P := ResolveConfiguredToolExe(Cfg.Docker, [{$IFDEF MSWINDOWS}'docker.exe', 'podman.exe'{$ELSE}'docker', 'podman'{$ENDIF}]);
    if (P <> '') and (RunCommandCapture(P, '--version', '', OutText) = 0) then
    begin
      Result.DockerFound := True;
      Result.DockerPath := P;
      Result.DockerVersion := Trim(OutText);
      Result.DockerSource := Cfg.DockerSource;
    end
    else
      AppendConfigWarning(Result, Format('[WARN] Configured toolchain.docker ("%s", %s) not found or invalid; falling back to [auto].',
        [Cfg.Docker, FormatSourceTag(Cfg.DockerSource)]));
  end;
  if not Result.DockerFound then
  begin
    SetLength(CandidatePaths, 2);
    {$IFDEF MSWINDOWS}
    CandidatePaths[0] := 'docker.exe';
    CandidatePaths[1] := 'podman.exe';
    {$ELSE}
    CandidatePaths[0] := 'docker';
    CandidatePaths[1] := 'podman';
    {$ENDIF}
    for P in CandidatePaths do
    begin
      Code := RunCommandCapture(P, '--version', '', OutText);
      if Code = 0 then
      begin
        Result.DockerFound := True;
        Result.DockerPath := P;
        Result.DockerVersion := Trim(OutText);
        Result.DockerSource := 'auto';
        Break;
      end;
    end;
  end;

  // --- 8. vcpkg Detection (cfg, VCPKG_EXE, VCPKG_ROOT, PATH, standard locations) ---
  VcpkgRootEnv := ExcludeTrailingPathDelimiter(Trim(SysUtils.GetEnvironmentVariable('VCPKG_ROOT')));
  if Cfg.Vcpkg <> '' then
  begin
    P := ResolveConfiguredToolExe(Cfg.Vcpkg, [{$IFDEF MSWINDOWS}'vcpkg.exe'{$ELSE}'vcpkg'{$ENDIF}]);
    if (P <> '') and (RunCommandCapture(P, 'version', '', OutText) = 0) then
    begin
      Result.VcpkgFound := True;
      Result.VcpkgPath := P;
      Result.VcpkgVersion := Trim(OutText);
      Result.VcpkgSource := Cfg.VcpkgSource;
      if DirectoryExists(Cfg.Vcpkg) then
        VcpkgRootEnv := ExcludeTrailingPathDelimiter(ExpandFileName(Cfg.Vcpkg));
    end
    else
      AppendConfigWarning(Result, Format('[WARN] Configured toolchain.vcpkg ("%s", %s) not found or invalid; falling back to [auto].',
        [Cfg.Vcpkg, FormatSourceTag(Cfg.VcpkgSource)]));
  end;
  if not Result.VcpkgFound then
  begin
    {$IFDEF MSWINDOWS}
    SetLength(CandidatePaths, 7);
    if VcpkgRootEnv <> '' then
      CandidatePaths[0] := VcpkgRootEnv + '\vcpkg.exe'
    else
      CandidatePaths[0] := '';
    CandidatePaths[1] := FindExeFullOnPath('vcpkg.exe');
    CandidatePaths[2] := 'C:\vcpkg\vcpkg.exe';
    CandidatePaths[3] := 'C:\src\vcpkg\vcpkg.exe';
    CandidatePaths[4] := 'C:\tools\vcpkg\vcpkg.exe';
    CandidatePaths[5] := SysUtils.GetEnvironmentVariable('USERPROFILE') + '\vcpkg\vcpkg.exe';
    CandidatePaths[6] := SysUtils.GetEnvironmentVariable('LOCALAPPDATA') + '\vcpkg\vcpkg.exe';
    {$ELSE}
    SetLength(CandidatePaths, 5);
    if VcpkgRootEnv <> '' then
      CandidatePaths[0] := VcpkgRootEnv + '/vcpkg'
    else
      CandidatePaths[0] := '';
    CandidatePaths[1] := FindExeFullOnPath('vcpkg');
    CandidatePaths[2] := SysUtils.GetEnvironmentVariable('HOME') + '/vcpkg/vcpkg';
    CandidatePaths[3] := '/usr/local/share/vcpkg/vcpkg';
    CandidatePaths[4] := '/opt/vcpkg/vcpkg';
    {$ENDIF}
    for P in CandidatePaths do
    begin
      if (P <> '') and FileExists(P) then
      begin
        Code := RunCommandCapture(P, 'version', '', OutText);
        if Code = 0 then
        begin
          Result.VcpkgFound := True;
          Result.VcpkgPath := ExpandFileName(P);
          Result.VcpkgVersion := Trim(OutText);
          Result.VcpkgSource := 'auto';
          Break;
        end;
      end;
    end;
  end;
  if Result.VcpkgFound then
  begin
    NewLinePos := Pos(#10, Result.VcpkgVersion);
    if NewLinePos > 0 then
      Result.VcpkgVersion := Trim(Copy(Result.VcpkgVersion, 1, NewLinePos - 1));
    if (VcpkgRootEnv <> '') and DirectoryExists(VcpkgRootEnv) then
      Result.VcpkgRootDir := ExpandFileName(VcpkgRootEnv)
    else
    begin
      ResolvedPath := ExtractFileDir(Result.VcpkgPath);
      if DirectoryExists(ResolvedPath) then
        Result.VcpkgRootDir := ExcludeTrailingPathDelimiter(ResolvedPath);
    end;
  end
  else if (VcpkgRootEnv <> '') and DirectoryExists(VcpkgRootEnv) then
    Result.VcpkgRootDir := ExpandFileName(VcpkgRootEnv);

  Result.VcpkgInstalledDir := ResolveVcpkgPrefix(GetCurrentDir, '', Result, Result.VcpkgTriplet);
end;

procedure AddUniqueStr(List: TStrings; const Val: string);
var
  Trimmed: string;
  I: Integer;
begin
  if not Assigned(List) then Exit;
  Trimmed := Trim(Val);
  if Trimmed = '' then Exit;
  for I := 0 to List.Count - 1 do
    if SameText(List[I], Trimmed) then Exit;
  List.Add(Trimmed);
end;

function FindGcovTool(const CCompiler: string; const Info: TToolchainInfo;
                      out ToolExe, ExtraPrefix: string): Boolean;
  function ProbeExe(const BaseDir, ExeBase: string): string;
  var
    Cand: string;
  begin
    Result := '';
    if BaseDir = '' then Exit;
    {$IFDEF MSWINDOWS}
    Cand := IncludeTrailingPathDelimiter(BaseDir) + ExeBase + '.exe';
    if FileExists(Cand) and (not DirectoryExists(Cand)) then Exit(Cand);
    {$ENDIF}
    Cand := IncludeTrailingPathDelimiter(BaseDir) + ExeBase;
    if FileExists(Cand) and (not DirectoryExists(Cand)) then Exit(Cand);
  end;

  function FindOnPath(const ExeBase: string): string;
  var
    PathEnv, Entry, Cand: string;
    Dirs: TStringList;
    I: Integer;
  begin
    Result := '';
    PathEnv := SysUtils.GetEnvironmentVariable('PATH');
    if PathEnv = '' then Exit;
    Dirs := TStringList.Create;
    try
      Dirs.Delimiter := PathSeparator;
      Dirs.StrictDelimiter := True;
      Dirs.DelimitedText := PathEnv;
      for I := 0 to Dirs.Count - 1 do
      begin
        Entry := Trim(Dirs[I]);
        if Entry = '' then Continue;
        Cand := ProbeExe(Entry, ExeBase);
        if Cand <> '' then Exit(Cand);
      end;
    finally
      Dirs.Free;
    end;
  end;

var
  Cand: string;
begin
  Result := False;
  ToolExe := '';
  ExtraPrefix := '';

  if SameText(CCompiler, 'clang') then
  begin
    if Info.ClangFound and (Info.ClangPath <> '') then
    begin
      Cand := ProbeExe(ExtractFileDir(Info.ClangPath), 'llvm-cov');
      if Cand <> '' then begin ToolExe := Cand; ExtraPrefix := 'gcov'; Exit(True); end;
    end;
    if Info.MSYS2BinDir <> '' then
    begin
      Cand := ProbeExe(Info.MSYS2BinDir, 'llvm-cov');
      if Cand <> '' then begin ToolExe := Cand; ExtraPrefix := 'gcov'; Exit(True); end;
    end;
    Cand := FindOnPath('llvm-cov');
    if Cand <> '' then begin ToolExe := Cand; ExtraPrefix := 'gcov'; Exit(True); end;
    if Info.GCCFound and (Info.GCCPath <> '') then
    begin
      Cand := ProbeExe(ExtractFileDir(Info.GCCPath), 'gcov');
      if Cand <> '' then begin ToolExe := Cand; Exit(True); end;
    end;
    Cand := FindOnPath('gcov');
    if Cand <> '' then begin ToolExe := Cand; Exit(True); end;
  end
  else
  begin
    if Info.GCCFound and (Info.GCCPath <> '') then
    begin
      Cand := ProbeExe(ExtractFileDir(Info.GCCPath), 'gcov');
      if Cand <> '' then begin ToolExe := Cand; Exit(True); end;
    end;
    if Info.MSYS2BinDir <> '' then
    begin
      Cand := ProbeExe(Info.MSYS2BinDir, 'gcov');
      if Cand <> '' then begin ToolExe := Cand; Exit(True); end;
    end;
    Cand := FindOnPath('gcov');
    if Cand <> '' then begin ToolExe := Cand; Exit(True); end;
    if Info.ClangFound and (Info.ClangPath <> '') then
    begin
      Cand := ProbeExe(ExtractFileDir(Info.ClangPath), 'llvm-cov');
      if Cand <> '' then begin ToolExe := Cand; ExtraPrefix := 'gcov'; Exit(True); end;
    end;
    Cand := FindOnPath('llvm-cov');
    if Cand <> '' then begin ToolExe := Cand; ExtraPrefix := 'gcov'; Exit(True); end;
  end;
end;

function GetMSYS2PackagePrefix(const Subsystem: string): string;
var
  LowSub: string;
begin
  LowSub := LowerCase(Trim(Subsystem));
  if LowSub = 'mingw64' then
    Result := 'mingw-w64-x86_64-'
  else if LowSub = 'clang64' then
    Result := 'mingw-w64-clang-x86_64-'
  else if LowSub = 'clangarm64' then
    Result := 'mingw-w64-clang-aarch64-'
  else if LowSub = 'mingw32' then
    Result := 'mingw-w64-i686-'
  else
    Result := 'mingw-w64-ucrt-x86_64-';
end;

function MapLibToMSYS2Package(const LibName, Subsystem: string): string;
var
  LowName, PkgBase: string;
begin
  LowName := LowerCase(Trim(LibName));
  if Pos('mingw-w64-', LowName) = 1 then
    Exit(LowName);
  if (LowName = 'z') or (LowName = 'zlib') then PkgBase := 'zlib'
  else if (LowName = 'curl') or (LowName = 'libcurl') then PkgBase := 'curl'
  else if (LowName = 'png') or (LowName = 'libpng') or (LowName = 'libpng16') then PkgBase := 'libpng'
  else if (LowName = 'ssl') or (LowName = 'crypto') or (LowName = 'openssl') then PkgBase := 'openssl'
  else if (LowName = 'zstd') or (LowName = 'libzstd') then PkgBase := 'zstd'
  else if (LowName = 'bz2') or (LowName = 'bzip2') then PkgBase := 'bzip2'
  else if (LowName = 'sqlite') or (LowName = 'sqlite3') then PkgBase := 'sqlite3'
  else if (LowName = 'raylib') then PkgBase := 'raylib'
  else if (LowName = 'sdl2') then PkgBase := 'SDL2'
  else if (LowName = 'sdl3') then PkgBase := 'SDL3'
  else PkgBase := Trim(LibName);
  Result := GetMSYS2PackagePrefix(Subsystem) + PkgBase;
end;

procedure TokenizePkgConfigOutput(const Raw: string; Tokens: TStrings);
var
  I, N: Integer;
  Cur: string;
  QuoteCh: Char;
begin
  Tokens.Clear;
  Cur := '';
  QuoteCh := #0;
  N := Length(Raw);
  I := 1;
  while I <= N do
  begin
    if QuoteCh <> #0 then
    begin
      if Raw[I] = QuoteCh then
        QuoteCh := #0
      else if (Raw[I] = '\') and (I < N) and (Raw[I + 1] = QuoteCh) then
      begin
        Cur := Cur + QuoteCh;
        Inc(I);
      end
      else
        Cur := Cur + Raw[I];
    end
    else
    begin
      if (Raw[I] = '"') or (Raw[I] = '''') then
        QuoteCh := Raw[I]
      else if Raw[I] in [' ', #9, #10, #13] then
      begin
        if Cur <> '' then
        begin
          Tokens.Add(Cur);
          Cur := '';
        end;
      end
      else
        Cur := Cur + Raw[I];
    end;
    Inc(I);
  end;
  if Cur <> '' then
    Tokens.Add(Cur);
end;

function BuildPkgConfigPathEnv(const VcpkgPrefix: string): string;
var
  Sep, CleanPrefix, LibPc, SharePc, CurEnv: string;
  Parts: TStringList;
  I: Integer;
begin
  Result := '';
  CleanPrefix := ExcludeTrailingPathDelimiter(Trim(VcpkgPrefix));
  if CleanPrefix = '' then Exit;
  Sep := {$IFDEF MSWINDOWS}';'{$ELSE}':'{$ENDIF};
  Parts := TStringList.Create;
  try
    LibPc := CleanPrefix + PathDelim + 'lib' + PathDelim + 'pkgconfig';
    SharePc := CleanPrefix + PathDelim + 'share' + PathDelim + 'pkgconfig';
    if DirectoryExists(LibPc) then Parts.Add(LibPc);
    if DirectoryExists(SharePc) then Parts.Add(SharePc);
    if Parts.Count = 0 then Exit;
    for I := 0 to Parts.Count - 1 do
    begin
      if Result <> '' then Result := Result + Sep;
      Result := Result + Parts[I];
    end;
    CurEnv := Trim(SysUtils.GetEnvironmentVariable('PKG_CONFIG_PATH'));
    if CurEnv <> '' then
      Result := Result + Sep + CurEnv;
  finally
    Parts.Free;
  end;
end;

function VcpkgJsonHasDep(DepsArr: TJSONArray; const LibName: string): Boolean;
var
  I: Integer;
  Item: TJSONData;
begin
  Result := False;
  if not Assigned(DepsArr) then Exit;
  for I := 0 to DepsArr.Count - 1 do
  begin
    Item := DepsArr.Items[I];
    if (Item.JSONType = jtString) and SameText(Trim(Item.AsString), LibName) then
      Exit(True)
    else if (Item is TJSONObject) and SameText(Trim(TJSONObject(Item).Get('name', '')), LibName) then
      Exit(True);
  end;
end;

function InstallVcpkgSystemLib(const LibName, ProjectDir, Triplet: string; ManifestMode: Boolean;
                               const Info: TToolchainInfo; out EffectiveTriplet, OutputLog: string): Boolean;
var
  CleanLib, NormProj, ManifestPath, JsonText, InstallRoot, Params: string;
  FS: TFileStream;
  SS: TStringStream;
  JSON: TJSONData;
  Obj: TJSONObject;
  DepsData: TJSONData;
  DepsArr: TJSONArray;
  UseManifest: Boolean;
  Code: Integer;
begin
  Result := False;
  OutputLog := '';
  CleanLib := Trim(LibName);
  EffectiveTriplet := Trim(Triplet);
  if EffectiveTriplet = '' then
    EffectiveTriplet := GetDefaultVcpkgTriplet(Info);

  if CleanLib = '' then
  begin
    OutputLog := 'Library name is empty.';
    Exit(False);
  end;
  if not Info.VcpkgFound then
  begin
    OutputLog := 'vcpkg executable not found. Install vcpkg or set VCPKG_ROOT / VCPKG_EXE.';
    Exit(False);
  end;

  NormProj := ExcludeTrailingPathDelimiter(Trim(ProjectDir));
  ManifestPath := '';
  if NormProj <> '' then
    ManifestPath := NormProj + PathDelim + 'vcpkg.json';
  UseManifest := ManifestMode or ((ManifestPath <> '') and FileExists(ManifestPath));

  if UseManifest and (ManifestPath <> '') then
  begin
    Obj := nil;
    if FileExists(ManifestPath) then
    begin
      FS := TFileStream.Create(ManifestPath, fmOpenRead or fmShareDenyWrite);
      SS := TStringStream.Create('');
      try
        SS.CopyFrom(FS, FS.Size);
        JsonText := SS.DataString;
      finally
        SS.Free;
        FS.Free;
      end;
      JSON := GetJSON(JsonText);
      if JSON is TJSONObject then
        Obj := TJSONObject(JSON)
      else
      begin
        if Assigned(JSON) then JSON.Free;
        OutputLog := 'Invalid vcpkg.json manifest at ' + ManifestPath;
        Exit(False);
      end;
    end
    else
    begin
      Obj := TJSONObject.Create;
      Obj.Add('name', LowerCase(StringReplace(ExtractFileName(NormProj), ' ', '-', [rfReplaceAll])));
      Obj.Add('version-string', '0.1.0');
    end;

    try
      DepsData := Obj.Find('dependencies');
      if Assigned(DepsData) and (DepsData is TJSONArray) then
        DepsArr := TJSONArray(DepsData)
      else
      begin
        if Assigned(DepsData) then Obj.Delete('dependencies');
        DepsArr := TJSONArray.Create;
        Obj.Add('dependencies', DepsArr);
      end;
      if not VcpkgJsonHasDep(DepsArr, CleanLib) then
        DepsArr.Add(CleanLib);

      SS := TStringStream.Create(Obj.FormatJSON);
      try
        FS := TFileStream.Create(ManifestPath, fmCreate);
        try
          FS.CopyFrom(SS, SS.Size);
        finally
          FS.Free;
        end;
      finally
        SS.Free;
      end;
    finally
      Obj.Free;
    end;

    InstallRoot := NormProj + PathDelim + 'vcpkg_installed';
    Params := Format('install --x-manifest-root="%s" --x-install-root="%s" --triplet=%s',
                     [NormProj, InstallRoot, EffectiveTriplet]);
    Code := RunCommandCapture(Info.VcpkgPath, Params, Info.MSYS2BinDir, OutputLog);
    Result := (Code = 0);
  end
  else
  begin
    Params := Format('install %s:%s', [CleanLib, EffectiveTriplet]);
    Code := RunCommandCapture(Info.VcpkgPath, Params, Info.MSYS2BinDir, OutputLog);
    Result := (Code = 0);
  end;
end;

function ResolveVcpkgFallbackLib(const LibName, VcpkgPrefix: string;
                                  IncludeDirs, LibDirs, Libs: TStrings): Boolean;
var
  CleanPrefix, IncDir, LibDir, ShareDir, CleanLib: string;
begin
  Result := False;
  CleanPrefix := ExcludeTrailingPathDelimiter(Trim(VcpkgPrefix));
  CleanLib := Trim(LibName);
  if (CleanPrefix = '') or (CleanLib = '') or (not DirectoryExists(CleanPrefix)) then Exit;

  IncDir := CleanPrefix + PathDelim + 'include';
  LibDir := CleanPrefix + PathDelim + 'lib';
  ShareDir := CleanPrefix + PathDelim + 'share' + PathDelim + CleanLib;

  if DirectoryExists(LibDir) then
  begin
    if FileExists(LibDir + PathDelim + 'lib' + CleanLib + '.a') or
       FileExists(LibDir + PathDelim + 'lib' + CleanLib + '.dll.a') or
       FileExists(LibDir + PathDelim + CleanLib + '.lib') or
       FileExists(LibDir + PathDelim + 'lib' + CleanLib + '.so') or
       FileExists(LibDir + PathDelim + 'lib' + CleanLib + '.dylib') then
    begin
      if DirectoryExists(IncDir) then AddUniqueStr(IncludeDirs, IncDir);
      AddUniqueStr(LibDirs, LibDir);
      AddUniqueStr(Libs, CleanLib);
      Exit(True);
    end;
    if FileExists(LibDir + PathDelim + CleanLib + 'dll.lib') then
    begin
      if DirectoryExists(IncDir) then AddUniqueStr(IncludeDirs, IncDir);
      AddUniqueStr(LibDirs, LibDir);
      AddUniqueStr(Libs, CleanLib + 'dll');
      Exit(True);
    end;
  end;

  // Header-only vcpkg port
  if DirectoryExists(ShareDir) or
     DirectoryExists(IncDir + PathDelim + CleanLib) or
     FileExists(IncDir + PathDelim + CleanLib + '.h') then
  begin
    if DirectoryExists(IncDir) then AddUniqueStr(IncludeDirs, IncDir);
    Exit(True);
  end;
end;

function ResolvePkgConfigLib(const LibName: string; const Info: TToolchainInfo;
                             IncludeDirs, ExtraCFlags, LibDirs, Libs: TStrings;
                             out ErrorMsg, InstallHint: string;
                             const VcpkgPrefix: string = ''): Boolean;
var
  OutText, Tok, NextTok, NormPath, PkgName, PkgCfgEnv: string;
  Code, I: Integer;
  Tokens: TStringList;
begin
  Result := False;
  ErrorMsg := '';
  {$IFDEF MSWINDOWS}
  PkgName := MapLibToMSYS2Package(LibName, Info.MSYS2Subsystem);
  InstallHint := Format('Install in MSYS2 with: pacman -S %s (or run: delsafec pkg add-sys %s)', [PkgName, LibName]);
  {$ELSE}
  {$IFDEF DARWIN}
  InstallHint := Format('Install with Homebrew: brew install %s', [LibName]);
  {$ELSE}
  InstallHint := Format('Install development package via OS package manager (e.g. sudo apt install lib%s-dev)', [LibName]);
  {$ENDIF}
  {$ENDIF}
  if Info.VcpkgFound then
    InstallHint := InstallHint + Format(' (or via vcpkg: delsafec pkg add-sys %s --vcpkg)', [LibName]);

  if not Info.PkgConfigFound then
  begin
    if ResolveVcpkgFallbackLib(LibName, VcpkgPrefix, IncludeDirs, LibDirs, Libs) then
      Exit(True);
    ErrorMsg := Format('pkg-config was not found while resolving system library "%s".', [LibName]);
    Exit(False);
  end;

  PkgCfgEnv := BuildPkgConfigPathEnv(VcpkgPrefix);
  if PkgCfgEnv <> '' then
    Code := RunCommandCaptureWithEnv(Info.PkgConfigPath, '--cflags --libs "' + LibName + '"', Info.MSYS2BinDir, 'PKG_CONFIG_PATH', PkgCfgEnv, OutText)
  else
    Code := RunCommandCapture(Info.PkgConfigPath, '--cflags --libs "' + LibName + '"', Info.MSYS2BinDir, OutText);

  if Code <> 0 then
  begin
    if SameText(Trim(LibName), 'curl') then
    begin
      if PkgCfgEnv <> '' then
        Code := RunCommandCaptureWithEnv(Info.PkgConfigPath, '--cflags --libs "libcurl"', Info.MSYS2BinDir, 'PKG_CONFIG_PATH', PkgCfgEnv, OutText)
      else
        Code := RunCommandCapture(Info.PkgConfigPath, '--cflags --libs "libcurl"', Info.MSYS2BinDir, OutText);
    end
    else if SameText(Trim(LibName), 'ssl') then
    begin
      if PkgCfgEnv <> '' then
        Code := RunCommandCaptureWithEnv(Info.PkgConfigPath, '--cflags --libs "libssl"', Info.MSYS2BinDir, 'PKG_CONFIG_PATH', PkgCfgEnv, OutText)
      else
        Code := RunCommandCapture(Info.PkgConfigPath, '--cflags --libs "libssl"', Info.MSYS2BinDir, OutText);
    end
    else if SameText(Trim(LibName), 'z') then
    begin
      if PkgCfgEnv <> '' then
        Code := RunCommandCaptureWithEnv(Info.PkgConfigPath, '--cflags --libs "zlib"', Info.MSYS2BinDir, 'PKG_CONFIG_PATH', PkgCfgEnv, OutText)
      else
        Code := RunCommandCapture(Info.PkgConfigPath, '--cflags --libs "zlib"', Info.MSYS2BinDir, OutText);
    end;
  end;
  if Code <> 0 then
  begin
    if ResolveVcpkgFallbackLib(LibName, VcpkgPrefix, IncludeDirs, LibDirs, Libs) then
      Exit(True);
    ErrorMsg := Format('System library "%s" was not found via pkg-config (%s).', [LibName, Trim(OutText)]);
    Exit(False);
  end;

  Tokens := TStringList.Create;
  try
    TokenizePkgConfigOutput(OutText, Tokens);
    I := 0;
    while I < Tokens.Count do
    begin
      Tok := Tokens[I];
      if (Tok = '-I') and (I + 1 < Tokens.Count) then
      begin
        Inc(I);
        NextTok := Tokens[I];
        if Pos('..', NextTok) > 0 then NextTok := ExpandFileName(NextTok);
        AddUniqueStr(IncludeDirs, NextTok);
      end
      else if (Copy(Tok, 1, 2) = '-I') and (Length(Tok) > 2) then
      begin
        NormPath := Copy(Tok, 3, Length(Tok));
        if Pos('..', NormPath) > 0 then NormPath := ExpandFileName(NormPath);
        AddUniqueStr(IncludeDirs, NormPath);
      end
      else if (Tok = '-L') and (I + 1 < Tokens.Count) then
      begin
        Inc(I);
        NextTok := Tokens[I];
        if Pos('..', NextTok) > 0 then NextTok := ExpandFileName(NextTok);
        AddUniqueStr(LibDirs, NextTok);
      end
      else if (Copy(Tok, 1, 2) = '-L') and (Length(Tok) > 2) then
      begin
        NormPath := Copy(Tok, 3, Length(Tok));
        if Pos('..', NormPath) > 0 then NormPath := ExpandFileName(NormPath);
        AddUniqueStr(LibDirs, NormPath);
      end
      else if (Tok = '-l') and (I + 1 < Tokens.Count) then
      begin
        Inc(I);
        AddUniqueStr(Libs, Tokens[I]);
      end
      else if (Copy(Tok, 1, 2) = '-l') and (Length(Tok) > 2) then
      begin
        AddUniqueStr(Libs, Copy(Tok, 3, Length(Tok)));
      end
      else if Tok <> '' then
      begin
        AddUniqueStr(ExtraCFlags, Tok);
      end;
      Inc(I);
    end;
  finally
    Tokens.Free;
  end;

  Result := True;
end;

function IsBuiltinWin32Lib(const LowLib: string): Boolean;
begin
  Result := (LowLib = 'msvcrt') or (LowLib = 'kernel32') or (LowLib = 'user32') or
            (LowLib = 'gdi32') or (LowLib = 'advapi32') or (LowLib = 'ws2_32') or
            (LowLib = 'shell32') or (LowLib = 'ole32') or (LowLib = 'comdlg32') or
            (LowLib = 'winmm') or (LowLib = 'opengl32') or (LowLib = 'c') or
            (LowLib = 'libc') or (LowLib = 'm');
end;

function ResolveSystemLibDllName(const LibName: string; const Info: TToolchainInfo;
                                 const VcpkgPrefix: string = ''): string;
var
  CleanName, LowName, SubRoot, VcpkgDir, VcpkgLibDir, VcpkgBinDir, PkgCfgEnv, ImpLib, OutText, Line, BinDir: string;
  Cands, Tokens, BinDirs: TStringList;
  I, B, PcCode: Integer;
  SR: TSearchRec;

  function TryDlltoolImpLib(const ImpLibPath: string; out ResolvedDll: string): Boolean;
  begin
    Result := False;
    ResolvedDll := '';
    if (not Info.DlltoolFound) or (not FileExists(ImpLibPath)) then Exit;
    if RunCommandCapture(Info.DlltoolPath, '-I "' + ImpLibPath + '"', Info.MSYS2BinDir, OutText) = 0 then
    begin
      Line := Trim(OutText);
      if Pos(#10, Line) > 0 then Line := Trim(Copy(Line, 1, Pos(#10, Line) - 1));
      if Line <> '' then
      begin
        ResolvedDll := Line;
        Result := True;
      end;
    end;
  end;

begin
  CleanName := Trim(LibName);
  Result := CleanName;
  if CleanName = '' then Exit;

  LowName := LowerCase(CleanName);
  if (Pos('.dll', LowName) > 0) or (Pos('.so', LowName) > 0) or (Pos('.dylib', LowName) > 0) then
    Exit(CleanName);
  if IsBuiltinWin32Lib(LowName) then
    Exit(CleanName);

  {$IFDEF MSWINDOWS}
  VcpkgDir := ExcludeTrailingPathDelimiter(Trim(VcpkgPrefix));
  if (Info.MSYS2BinDir = '') and (VcpkgDir = '') then Exit(CleanName);
  if Info.MSYS2BinDir <> '' then
    SubRoot := ExtractFileDir(ExcludeTrailingPathDelimiter(Info.MSYS2BinDir))
  else
    SubRoot := '';
  if VcpkgDir <> '' then
  begin
    VcpkgLibDir := VcpkgDir + '\lib';
    VcpkgBinDir := VcpkgDir + '\bin';
  end
  else
  begin
    VcpkgLibDir := '';
    VcpkgBinDir := '';
  end;

  Cands := TStringList.Create;
  Tokens := TStringList.Create;
  BinDirs := TStringList.Create;
  try
    if VcpkgBinDir <> '' then AddUniqueStr(BinDirs, VcpkgBinDir);
    if Info.MSYS2BinDir <> '' then AddUniqueStr(BinDirs, Info.MSYS2BinDir);

    if Info.PkgConfigFound then
    begin
      PkgCfgEnv := BuildPkgConfigPathEnv(VcpkgDir);
      if PkgCfgEnv <> '' then
        PcCode := RunCommandCaptureWithEnv(Info.PkgConfigPath, '--libs-only-l "' + CleanName + '"', Info.MSYS2BinDir, 'PKG_CONFIG_PATH', PkgCfgEnv, OutText)
      else
        PcCode := RunCommandCapture(Info.PkgConfigPath, '--libs-only-l "' + CleanName + '"', Info.MSYS2BinDir, OutText);
      if PcCode <> 0 then
      begin
        if SameText(CleanName, 'curl') then
        begin
          if PkgCfgEnv <> '' then
            PcCode := RunCommandCaptureWithEnv(Info.PkgConfigPath, '--libs-only-l "libcurl"', Info.MSYS2BinDir, 'PKG_CONFIG_PATH', PkgCfgEnv, OutText)
          else
            PcCode := RunCommandCapture(Info.PkgConfigPath, '--libs-only-l "libcurl"', Info.MSYS2BinDir, OutText);
        end
        else if SameText(CleanName, 'ssl') then
        begin
          if PkgCfgEnv <> '' then
            PcCode := RunCommandCaptureWithEnv(Info.PkgConfigPath, '--libs-only-l "libssl"', Info.MSYS2BinDir, 'PKG_CONFIG_PATH', PkgCfgEnv, OutText)
          else
            PcCode := RunCommandCapture(Info.PkgConfigPath, '--libs-only-l "libssl"', Info.MSYS2BinDir, OutText);
        end;
      end;
      if PcCode = 0 then
      begin
        TokenizePkgConfigOutput(OutText, Tokens);
        for I := 0 to Tokens.Count - 1 do
          if (Copy(Tokens[I], 1, 2) = '-l') and (Length(Tokens[I]) > 2) then
            AddUniqueStr(Cands, Copy(Tokens[I], 3, Length(Tokens[I])));
      end;
    end;
    AddUniqueStr(Cands, CleanName);
    if LowName = 'zlib' then AddUniqueStr(Cands, 'z');
    if LowName = 'libcurl' then AddUniqueStr(Cands, 'curl');

    if Info.DlltoolFound then
    begin
      for I := 0 to Cands.Count - 1 do
      begin
        if VcpkgLibDir <> '' then
        begin
          if TryDlltoolImpLib(VcpkgLibDir + '\lib' + Cands[I] + '.dll.a', ImpLib) then Exit(ImpLib);
          if TryDlltoolImpLib(VcpkgLibDir + '\' + Cands[I] + '.lib', ImpLib) then Exit(ImpLib);
          if TryDlltoolImpLib(VcpkgLibDir + '\' + Cands[I] + 'dll.lib', ImpLib) then Exit(ImpLib);
        end;
        if SubRoot <> '' then
        begin
          if TryDlltoolImpLib(SubRoot + '\lib\lib' + Cands[I] + '.dll.a', ImpLib) then Exit(ImpLib);
        end;
      end;
    end;

    // Fallback: match vcpkg / MSYS2 bin DLL pattern
    for B := 0 to BinDirs.Count - 1 do
    begin
      BinDir := BinDirs[B];
      for I := 0 to Cands.Count - 1 do
      begin
        if FileExists(BinDir + '\lib' + Cands[I] + '.dll') then
          Exit('lib' + Cands[I] + '.dll');
        if FileExists(BinDir + '\' + Cands[I] + '.dll') then
          Exit(Cands[I] + '.dll');
        if FindFirst(BinDir + '\lib' + Cands[I] + '-*.dll', faAnyFile, SR) = 0 then
        begin
          try
            Exit(SR.Name);
          finally
            SysUtils.FindClose(SR);
          end;
        end;
        if FindFirst(BinDir + '\' + Cands[I] + '-*.dll', faAnyFile, SR) = 0 then
        begin
          try
            Exit(SR.Name);
          finally
            SysUtils.FindClose(SR);
          end;
        end;
      end;
    end;
  finally
    BinDirs.Free;
    Tokens.Free;
    Cands.Free;
  end;
  {$ELSE}
  if LowName = 'libcurl' then Exit('curl');
  {$ENDIF}
end;

function SafeCopyBinaryFile(const Src, Dst: string): Boolean;
var
  FSrc, FDst: TFileStream;
begin
  Result := False;
  try
    FSrc := TFileStream.Create(Src, fmOpenRead or fmShareDenyWrite);
    try
      FDst := TFileStream.Create(Dst, fmCreate);
      try
        FDst.CopyFrom(FSrc, FSrc.Size);
        Result := True;
      finally
        FDst.Free;
      end;
    finally
      FSrc.Free;
    end;
  except
    Result := False;
  end;
end;

{$IFDEF MSWINDOWS}
function IsWindowsSystemDll(const DllName: string): Boolean;
var
  LowName, SysDir, WinDir: string;
  Buf: array[0..MAX_PATH] of Char;
  Len: DWORD;
begin
  LowName := LowerCase(Trim(DllName));
  if LowName = '' then Exit(True);
  if (Pos('api-ms-win-', LowName) = 1) or (Pos('ext-ms-win-', LowName) = 1) then
    Exit(True);

  case LowName of
    'kernel32.dll', 'ntdll.dll', 'user32.dll', 'gdi32.dll', 'advapi32.dll',
    'ws2_32.dll', 'msvcrt.dll', 'ucrtbase.dll', 'shell32.dll', 'ole32.dll',
    'oleaut32.dll', 'bcrypt.dll', 'crypt32.dll', 'secur32.dll', 'shlwapi.dll',
    'winmm.dll', 'opengl32.dll', 'comdlg32.dll', 'comctl32.dll', 'imm32.dll',
    'version.dll', 'rpcrt4.dll', 'iphlpapi.dll', 'dnsapi.dll', 'wldap32.dll',
    'normaliz.dll', 'psapi.dll', 'dbghelp.dll', 'netapi32.dll', 'userenv.dll',
    'winhttp.dll', 'wininet.dll', 'mswsock.dll', 'oleacc.dll', 'uxtheme.dll',
    'dwmapi.dll', 'dxgi.dll', 'd3d11.dll', 'setupapi.dll', 'cfgmgr32.dll',
    'powrprof.dll', 'avrt.dll', 'dinput8.dll', 'xinput1_4.dll',
    'xinput9_1_0.dll', 'vcruntime140.dll':
      Exit(True);
  end;

  Buf[0] := #0;
  Len := GetSystemDirectory(@Buf[0], MAX_PATH);
  if Len > 0 then
  begin
    SysDir := IncludeTrailingPathDelimiter(string(Buf));
    if FileExists(SysDir + DllName) then Exit(True);
  end;

  Buf[0] := #0;
  Len := GetWindowsDirectory(@Buf[0], MAX_PATH);
  if Len > 0 then
  begin
    WinDir := IncludeTrailingPathDelimiter(string(Buf));
    if FileExists(WinDir + DllName) then Exit(True);
  end;

  Result := False;
end;

function FindPEInspectorTool(const Info: TToolchainInfo; out ToolExe, ToolArgsPrefix: string): Boolean;
var
  LlvmObjdump: string;
begin
  Result := False;
  ToolExe := '';
  ToolArgsPrefix := '-p';
  if Info.ObjdumpFound and (Info.ObjdumpPath <> '') and FileExists(Info.ObjdumpPath) then
  begin
    ToolExe := Info.ObjdumpPath;
    Exit(True);
  end;
  if Info.ClangFound and (Info.ClangPath <> '') then
  begin
    LlvmObjdump := IncludeTrailingPathDelimiter(ExtractFileDir(Info.ClangPath)) + 'llvm-objdump.exe';
    if FileExists(LlvmObjdump) then
    begin
      ToolExe := LlvmObjdump;
      Exit(True);
    end;
  end;
end;

function FindDllOnPath(const DllName: string): string;
var
  PathEnv, Entry, Cand: string;
  Dirs: TStringList;
  I: Integer;
begin
  Result := '';
  PathEnv := SysUtils.GetEnvironmentVariable('PATH');
  if PathEnv = '' then Exit;
  Dirs := TStringList.Create;
  try
    Dirs.Delimiter := ';';
    Dirs.StrictDelimiter := True;
    Dirs.DelimitedText := PathEnv;
    for I := 0 to Dirs.Count - 1 do
    begin
      Entry := Trim(Dirs[I]);
      if Entry = '' then Continue;
      Cand := IncludeTrailingPathDelimiter(Entry) + DllName;
      if FileExists(Cand) and (not DirectoryExists(Cand)) then
        Exit(Cand);
    end;
  finally
    Dirs.Free;
  end;
end;

function BuildMissingDllHint(const MissingDll, SearchBinDir, ExtraBinDir: string;
                             const Info: TToolchainInfo): string;
var
  LowMissing, Stem, DirPath, Pattern: string;
  CutPos, P, D: Integer;
  Dirs: array[0..1] of string;
  SR: TSearchRec;
begin
  LowMissing := LowerCase(Trim(MissingDll));
  CutPos := Pos('-', LowMissing);
  P := Pos('.', LowMissing);
  if (CutPos = 0) or ((P > 0) and (P < CutPos)) then
    CutPos := P;
  if CutPos > 1 then
    Stem := Copy(LowMissing, 1, CutPos - 1)
  else
    Stem := ChangeFileExt(LowMissing, '');

  Dirs[0] := ExcludeTrailingPathDelimiter(Trim(SearchBinDir));
  Dirs[1] := ExcludeTrailingPathDelimiter(Trim(ExtraBinDir));

  for D := 0 to 1 do
  begin
    DirPath := Dirs[D];
    if (DirPath = '') or (not DirectoryExists(DirPath)) or (Stem = '') then Continue;

    Pattern := DirPath + PathDelim + Stem + '-*.dll';
    if FindFirst(Pattern, faAnyFile, SR) = 0 then
    begin
      try
        repeat
          if (SR.Attr and faDirectory) = 0 then
            if not SameText(SR.Name, MissingDll) then
            begin
              if (Info.MSYS2BinDir <> '') and SameText(DirPath, ExcludeTrailingPathDelimiter(Info.MSYS2BinDir)) then
                Exit(Format('Version mismatch: found "%s" in %s. Run "pacman -Syu" in MSYS2 to synchronize DLL ABI versions.', [SR.Name, DirPath]))
              else
                Exit(Format('Version mismatch: found "%s" in %s. Rebuild or align package versions so DLL ABI versions match.', [SR.Name, DirPath]));
            end;
        until FindNext(SR) <> 0;
      finally
        SysUtils.FindClose(SR);
      end;
    end;

    if Length(Stem) >= 4 then
    begin
      Pattern := DirPath + PathDelim + Stem + '*.dll';
      if FindFirst(Pattern, faAnyFile, SR) = 0 then
      begin
        try
          repeat
            if (SR.Attr and faDirectory) = 0 then
              if not SameText(SR.Name, MissingDll) then
              begin
                if (Info.MSYS2BinDir <> '') and SameText(DirPath, ExcludeTrailingPathDelimiter(Info.MSYS2BinDir)) then
                  Exit(Format('Version mismatch: found "%s" in %s. Run "pacman -Syu" in MSYS2 to synchronize DLL ABI versions.', [SR.Name, DirPath]))
                else
                  Exit(Format('Version mismatch: found "%s" in %s. Rebuild or align package versions so DLL ABI versions match.', [SR.Name, DirPath]));
              end;
          until FindNext(SR) <> 0;
        finally
          SysUtils.FindClose(SR);
        end;
      end;
    end;
  end;

  if Info.MSYS2BinDir <> '' then
    Result := Format('Install the MSYS2/vcpkg package providing "%s", or place it next to the executable.', [MissingDll])
  else
    Result := Format('Locate "%s" and place it next to the executable or add its directory to PATH.', [MissingDll]);
end;

function ReadPEImportedDlls(const FilePath: string; OutDlls: TStrings): Boolean;
type
  TPESectionInfo = record
    VirtualSize: LongWord;
    VirtualAddress: LongWord;
    SizeOfRawData: LongWord;
    PointerToRawData: LongWord;
  end;
var
  FS: TFileStream;
  FileSize, OptOff, NumRvaOff, DataDirOff, SecTableOff, DescOff, CurDescOff, NameOff: Int64;
  DosMagic, NumSections, SizeOfOptHdr, OptMagic: Word;
  PeSig, PeHeaderOff, NumRva, ImportRVA, ImportSize: LongWord;
  OrigFirstThunk, TimeDateStamp, ForwarderChain, NameRVA, FirstThunk: LongWord;
  Sections: array of TPESectionInfo;
  I, Idx: Integer;
  SecBuf: array[0..39] of Byte;
  NameBuf: array[0..259] of Byte;
  ReadCnt, B: Integer;
  DllName: string;
  Seen: TStringList;

  function ReadU32At(Offset: Int64; out Val: LongWord): Boolean;
  begin
    Val := 0;
    if (Offset < 0) or (Offset + 4 > FileSize) then Exit(False);
    FS.Position := Offset;
    Result := FS.Read(Val, 4) = 4;
  end;

  function ReadU16At(Offset: Int64; out Val: Word): Boolean;
  begin
    Val := 0;
    if (Offset < 0) or (Offset + 2 > FileSize) then Exit(False);
    FS.Position := Offset;
    Result := FS.Read(Val, 2) = 2;
  end;

  function RvaToFileOff(RVA: LongWord; out OutOff: Int64): Boolean;
  var
    K: Integer;
    Span, Delta: LongWord;
  begin
    OutOff := 0;
    for K := 0 to High(Sections) do
    begin
      Span := Sections[K].VirtualSize;
      if Sections[K].SizeOfRawData > Span then
        Span := Sections[K].SizeOfRawData;
      if (RVA >= Sections[K].VirtualAddress) and (Int64(RVA) < Int64(Sections[K].VirtualAddress) + Int64(Span)) then
      begin
        Delta := RVA - Sections[K].VirtualAddress;
        if Delta < Sections[K].SizeOfRawData then
        begin
          OutOff := Int64(Sections[K].PointerToRawData) + Int64(Delta);
          Exit((OutOff >= 0) and (OutOff < FileSize));
        end;
      end;
    end;
    Result := False;
  end;

begin
  Result := False;
  OutDlls.Clear;
  if not FileExists(FilePath) then Exit;

  Seen := TStringList.Create;
  Seen.CaseSensitive := False;
  try
    try
      FS := TFileStream.Create(FilePath, fmOpenRead or fmShareDenyNone);
    except
      Exit(False);
    end;
    try
      FileSize := FS.Size;
      if FileSize < 64 then Exit(False);
      if (not ReadU16At(0, DosMagic)) or (DosMagic <> $5A4D) then Exit(False);
      if not ReadU32At($3C, PeHeaderOff) then Exit(False);
      if Int64(PeHeaderOff) + 24 > FileSize then Exit(False);
      if (not ReadU32At(Int64(PeHeaderOff), PeSig)) or (PeSig <> $00004550) then Exit(False);

      if not ReadU16At(Int64(PeHeaderOff) + 6, NumSections) then Exit(False);
      if not ReadU16At(Int64(PeHeaderOff) + 20, SizeOfOptHdr) then Exit(False);
      OptOff := Int64(PeHeaderOff) + 24;
      if not ReadU16At(OptOff, OptMagic) then Exit(False);

      if OptMagic = $010B then
      begin
        NumRvaOff := OptOff + 92;
        DataDirOff := OptOff + 96;
      end
      else if OptMagic = $020B then
      begin
        NumRvaOff := OptOff + 108;
        DataDirOff := OptOff + 112;
      end
      else
        Exit(False);

      if not ReadU32At(NumRvaOff, NumRva) then Exit(False);
      if NumRva < 2 then Exit(True);
      if not ReadU32At(DataDirOff + 8, ImportRVA) then Exit(False);
      if not ReadU32At(DataDirOff + 12, ImportSize) then Exit(False);
      if (ImportRVA = 0) or (ImportSize = 0) then Exit(True);

      SecTableOff := OptOff + Int64(SizeOfOptHdr);
      if (NumSections > 256) or (SecTableOff + Int64(NumSections) * 40 > FileSize) then
        Exit(False);

      SetLength(Sections, NumSections);
      for I := 0 to NumSections - 1 do
      begin
        FS.Position := SecTableOff + Int64(I) * 40;
        if FS.Read(SecBuf[0], 40) <> 40 then Exit(False);
        Move(SecBuf[8], Sections[I].VirtualSize, 4);
        Move(SecBuf[12], Sections[I].VirtualAddress, 4);
        Move(SecBuf[16], Sections[I].SizeOfRawData, 4);
        Move(SecBuf[20], Sections[I].PointerToRawData, 4);
      end;

      if not RvaToFileOff(ImportRVA, DescOff) then Exit(False);

      for Idx := 0 to 4095 do
      begin
        CurDescOff := DescOff + Int64(Idx) * 20;
        if CurDescOff + 20 > FileSize then Break;
        FS.Position := CurDescOff;
        if FS.Read(OrigFirstThunk, 4) <> 4 then Break;
        if FS.Read(TimeDateStamp, 4) <> 4 then Break;
        if FS.Read(ForwarderChain, 4) <> 4 then Break;
        if FS.Read(NameRVA, 4) <> 4 then Break;
        if FS.Read(FirstThunk, 4) <> 4 then Break;

        if (OrigFirstThunk = 0) and (TimeDateStamp = 0) and (ForwarderChain = 0) and
           (NameRVA = 0) and (FirstThunk = 0) then
          Break;

        if (NameRVA <> 0) and RvaToFileOff(NameRVA, NameOff) then
        begin
          FS.Position := NameOff;
          ReadCnt := FS.Read(NameBuf[0], SizeOf(NameBuf));
          DllName := '';
          for B := 0 to ReadCnt - 1 do
          begin
            if NameBuf[B] = 0 then Break;
            if (NameBuf[B] >= 32) and (NameBuf[B] <= 126) then
              DllName := DllName + Chr(NameBuf[B]);
          end;
          DllName := Trim(DllName);
          if (DllName <> '') and (Seen.IndexOf(DllName) < 0) then
          begin
            Seen.Add(DllName);
            OutDlls.Add(DllName);
          end;
        end;
      end;
      Result := True;
    finally
      FS.Free;
    end;
  finally
    Seen.Free;
  end;
end;

function ExtractPEImportedDllsWithFallback(const FilePath: string; const Info: TToolchainInfo;
                                            OutDlls: TStrings): Boolean;
var
  ToolExe, ToolArgs, OutText, Line, DllName: string;
  Lines: TStringList;
  I, P: Integer;
begin
  if ReadPEImportedDlls(FilePath, OutDlls) then
    Exit(True);
  OutDlls.Clear;
  if not FindPEInspectorTool(Info, ToolExe, ToolArgs) then
    Exit(False);
  if RunCommandCapture(ToolExe, ToolArgs + ' "' + FilePath + '"', Info.MSYS2BinDir, OutText) <> 0 then
    Exit(False);
  Lines := TStringList.Create;
  try
    Lines.Text := OutText;
    for I := 0 to Lines.Count - 1 do
    begin
      Line := Lines[I];
      P := Pos('DLL Name:', Line);
      if P > 0 then
      begin
        DllName := Trim(Copy(Line, P + 9, Length(Line)));
        if (DllName <> '') and (OutDlls.IndexOf(DllName) < 0) then
          OutDlls.Add(DllName);
      end;
    end;
    Result := True;
  finally
    Lines.Free;
  end;
end;
{$ENDIF}

function InspectBinaryDllDependencies(const TargetBinary: string; const Info: TToolchainInfo;
                                      const ExtraBinDir: string; ExtraDllNames: TStrings;
                                      OutResolved, OutMissing, OutHints: TStrings;
                                      out ScannedCount: Integer): Boolean;
{$IFDEF MSWINDOWS}
var
  DestDir, CleanExtraBin, CurBin, CurChain, DllName, FoundPath: string;
  MissingKey, HintStr, FullTarget: string;
  QueuePaths, QueueChains, Visited, MissingKeys, ImportedDlls: TStringList;
  I: Integer;

  function LocateDll(const Name: string; out FullPath: string): Boolean;
  begin
    Result := False;
    FullPath := '';
    if FileExists(DestDir + PathDelim + Name) then
    begin
      FullPath := DestDir + PathDelim + Name;
      Exit(True);
    end;
    if (CleanExtraBin <> '') and FileExists(CleanExtraBin + PathDelim + Name) then
    begin
      FullPath := CleanExtraBin + PathDelim + Name;
      Exit(True);
    end;
    if (Info.MSYS2BinDir <> '') and FileExists(Info.MSYS2BinDir + PathDelim + Name) then
    begin
      FullPath := Info.MSYS2BinDir + PathDelim + Name;
      Exit(True);
    end;
    FullPath := FindDllOnPath(Name);
    if FullPath <> '' then
      Exit(True);
  end;

  procedure RecordMissing(const Name, Chain: string);
  var
    LowKey: string;
  begin
    LowKey := LowerCase(Trim(Name));
    if MissingKeys.IndexOf(LowKey) >= 0 then Exit;
    MissingKeys.Add(LowKey);
    MissingKey := Format('%s (chain: %s -> %s)', [Name, Chain, Name]);
    HintStr := BuildMissingDllHint(Name, Info.MSYS2BinDir, CleanExtraBin, Info);
    if Assigned(OutMissing) then OutMissing.Add(MissingKey);
    if Assigned(OutHints) then OutHints.Add(HintStr);
  end;

begin
  Result := False;
  ScannedCount := 0;
  if Assigned(OutResolved) then OutResolved.Clear;
  if Assigned(OutMissing) then OutMissing.Clear;
  if Assigned(OutHints) then OutHints.Clear;

  if not FileExists(TargetBinary) then Exit;

  FullTarget := ExpandFileName(TargetBinary);
  DestDir := ExtractFileDir(FullTarget);
  if DestDir = '' then DestDir := '.';
  CleanExtraBin := ExcludeTrailingPathDelimiter(Trim(ExtraBinDir));

  QueuePaths := TStringList.Create;
  QueueChains := TStringList.Create;
  Visited := TStringList.Create;
  MissingKeys := TStringList.Create;
  ImportedDlls := TStringList.Create;
  Visited.CaseSensitive := False;
  MissingKeys.CaseSensitive := False;
  ImportedDlls.CaseSensitive := False;
  try
    QueuePaths.Add(FullTarget);
    QueueChains.Add(ExtractFileName(FullTarget));
    Visited.Add(FullTarget);

    if Assigned(ExtraDllNames) then
    begin
      for I := 0 to ExtraDllNames.Count - 1 do
      begin
        DllName := Trim(ExtraDllNames[I]);
        if DllName = '' then Continue;
        if LocateDll(DllName, FoundPath) then
        begin
          if Assigned(OutResolved) and (OutResolved.IndexOfName(DllName) < 0) then
            OutResolved.Add(DllName + '=' + FoundPath);
          if Visited.IndexOf(FoundPath) < 0 then
          begin
            Visited.Add(FoundPath);
            QueuePaths.Add(FoundPath);
            QueueChains.Add(ExtractFileName(FullTarget) + ' -> ' + DllName);
          end;
        end
        else if not IsWindowsSystemDll(DllName) then
          RecordMissing(DllName, ExtractFileName(FullTarget));
      end;
    end;

    while QueuePaths.Count > 0 do
    begin
      CurBin := QueuePaths[0];
      CurChain := QueueChains[0];
      QueuePaths.Delete(0);
      QueueChains.Delete(0);
      Inc(ScannedCount);

      if not ExtractPEImportedDllsWithFallback(CurBin, Info, ImportedDlls) then
        Continue;
      for I := 0 to ImportedDlls.Count - 1 do
      begin
        DllName := Trim(ImportedDlls[I]);
        if DllName = '' then Continue;
        if LocateDll(DllName, FoundPath) then
        begin
          if Assigned(OutResolved) and (OutResolved.IndexOfName(DllName) < 0) then
            OutResolved.Add(DllName + '=' + FoundPath);
          // Skip recursing into Windows OS system DLLs to keep inspection fast and relevant
          if (not IsWindowsSystemDll(DllName)) and (Visited.IndexOf(FoundPath) < 0) then
          begin
            Visited.Add(FoundPath);
            QueuePaths.Add(FoundPath);
            QueueChains.Add(CurChain + ' -> ' + DllName);
          end;
        end
        else if not IsWindowsSystemDll(DllName) then
          RecordMissing(DllName, CurChain);
      end;
    end;
    Result := True;
  finally
    ImportedDlls.Free;
    MissingKeys.Free;
    Visited.Free;
    QueueChains.Free;
    QueuePaths.Free;
  end;
end;
{$ELSE}
begin
  Result := False;
  ScannedCount := 0;
  if Assigned(OutResolved) then OutResolved.Clear;
  if Assigned(OutMissing) then OutMissing.Clear;
  if Assigned(OutHints) then OutHints.Clear;
end;
{$ENDIF}

procedure DiagnoseMissingDllsForBinary(const TargetBinary: string; const Info: TToolchainInfo;
                                       const ExtraBinDir: string = '');
{$IFDEF MSWINDOWS}
var
  Resolved, Missing, Hints: TStringList;
  Scanned, I: Integer;
begin
  Resolved := TStringList.Create;
  Missing := TStringList.Create;
  Hints := TStringList.Create;
  try
    WriteLn(ErrOutput, '');
    WriteLn(ErrOutput, Format('   [DLL ERROR] Windows failed to start "%s": ExitCode -1073741515 (STATUS_DLL_NOT_FOUND).', [ExtractFileName(TargetBinary)]));
    if InspectBinaryDllDependencies(TargetBinary, Info, ExtraBinDir, nil, Resolved, Missing, Hints, Scanned) then
    begin
      if Missing.Count > 0 then
      begin
        WriteLn(ErrOutput, '   Missing transitive DLL dependencies detected:');
        for I := 0 to Missing.Count - 1 do
        begin
          WriteLn(ErrOutput, '     - ' + Missing[I]);
          if (I < Hints.Count) and (Hints[I] <> '') then
            WriteLn(ErrOutput, '       Hint: ' + Hints[I]);
        end;
      end
      else
        WriteLn(ErrOutput, Format('   Scanned %d binary/DLL file(s); no missing PE imports found on PATH/MSYS2.', [Scanned]));
    end
    else
      WriteLn(ErrOutput, '   Hint: Install objdump (MSYS2 binutils) or run "delsafec doctor --check-dlls=' + TargetBinary + '" to inspect imports.');
  finally
    Hints.Free;
    Missing.Free;
    Resolved.Free;
  end;
end;
{$ELSE}
begin
end;
{$ENDIF}

function BundleMSYS2Dlls(const TargetBinary: string; const Info: TToolchainInfo;
                         Silent: Boolean = False; ExtraDllNames: TStrings = nil;
                         const ExtraBinDir: string = ''; OutMissing: TStrings = nil): Integer;
{$IFDEF MSWINDOWS}
var
  DestDir, CurBin, CurChain, DllName, SrcDll, DstDll, CleanExtraBin, OriginTag: string;
  PathDll, MissingEntry, HintStr: string;
  Queue, QueueChains, Visited, MissingKeys, MissingMsgs, MissingHints, ImportedDlls: TStringList;
  I: Integer;

  function FindBundledDllSource(const Name: string; out FoundPath, Tag: string): Boolean;
  begin
    Result := False;
    FoundPath := '';
    Tag := '';
    if (CleanExtraBin <> '') and FileExists(CleanExtraBin + PathDelim + Name) then
    begin
      FoundPath := CleanExtraBin + PathDelim + Name;
      Tag := 'vcpkg';
      Exit(True);
    end;
    if (Info.MSYS2BinDir <> '') and FileExists(Info.MSYS2BinDir + PathDelim + Name) then
    begin
      FoundPath := Info.MSYS2BinDir + PathDelim + Name;
      Tag := 'MSYS2';
      Exit(True);
    end;
  end;

  procedure RecordMissing(const Name, Chain: string);
  var
    LowKey: string;
  begin
    LowKey := LowerCase(Trim(Name));
    if MissingKeys.IndexOf(LowKey) >= 0 then Exit;
    MissingKeys.Add(LowKey);
    MissingEntry := Format('%s (chain: %s -> %s)', [Name, Chain, Name]);
    HintStr := BuildMissingDllHint(Name, Info.MSYS2BinDir, CleanExtraBin, Info);
    MissingMsgs.Add(MissingEntry);
    MissingHints.Add(HintStr);
    if Assigned(OutMissing) then
      OutMissing.Add(MissingEntry);
  end;

begin
  Result := 0;
  if Assigned(OutMissing) then OutMissing.Clear;
  CleanExtraBin := ExcludeTrailingPathDelimiter(Trim(ExtraBinDir));
  if ((Info.MSYS2BinDir = '') and (CleanExtraBin = '')) or (not FileExists(TargetBinary)) then Exit;

  DestDir := ExtractFileDir(ExpandFileName(TargetBinary));
  if DestDir = '' then DestDir := '.';
  ForceDirectories(DestDir);

  Queue := TStringList.Create;
  QueueChains := TStringList.Create;
  Visited := TStringList.Create;
  MissingKeys := TStringList.Create;
  MissingMsgs := TStringList.Create;
  MissingHints := TStringList.Create;
  ImportedDlls := TStringList.Create;
  Visited.CaseSensitive := False;
  MissingKeys.CaseSensitive := False;
  ImportedDlls.CaseSensitive := False;
  try
    Queue.Add(ExpandFileName(TargetBinary));
    QueueChains.Add(ExtractFileName(TargetBinary));
    Visited.Add(ExpandFileName(TargetBinary));

    if Assigned(ExtraDllNames) then
    begin
      for I := 0 to ExtraDllNames.Count - 1 do
      begin
        DllName := Trim(ExtraDllNames[I]);
        if DllName = '' then Continue;
        if FindBundledDllSource(DllName, SrcDll, OriginTag) then
        begin
          DstDll := DestDir + PathDelim + ExtractFileName(SrcDll);
          if (not FileExists(DstDll)) or (FileAge(SrcDll) > FileAge(DstDll)) then
          begin
            if SafeCopyBinaryFile(SrcDll, DstDll) then
            begin
              Inc(Result);
              if not Silent then
                WriteLn(Format('   [BUNDLE] %s DLL copied: %s -> %s', [OriginTag, ExtractFileName(SrcDll), DestDir]));
            end;
          end;
          if Visited.IndexOf(SrcDll) < 0 then
          begin
            Visited.Add(SrcDll);
            Queue.Add(SrcDll);
            QueueChains.Add(ExtractFileName(TargetBinary) + ' -> ' + ExtractFileName(SrcDll));
          end;
        end
        else if FileExists(DestDir + PathDelim + DllName) then
        begin
          SrcDll := DestDir + PathDelim + DllName;
          if Visited.IndexOf(SrcDll) < 0 then
          begin
            Visited.Add(SrcDll);
            Queue.Add(SrcDll);
            QueueChains.Add(ExtractFileName(TargetBinary) + ' -> ' + DllName);
          end;
        end
        else if not IsWindowsSystemDll(DllName) then
          RecordMissing(DllName, ExtractFileName(TargetBinary));
      end;
    end;

    while Queue.Count > 0 do
    begin
      CurBin := Queue[0];
      CurChain := QueueChains[0];
      Queue.Delete(0);
      QueueChains.Delete(0);
      if not ExtractPEImportedDllsWithFallback(CurBin, Info, ImportedDlls) then
        Continue;
      for I := 0 to ImportedDlls.Count - 1 do
      begin
        DllName := Trim(ImportedDlls[I]);
        if DllName = '' then Continue;
        // Copy only DLLs originating from vcpkg or MSYS2BinDir (ignores Windows OS system DLLs)
        if FindBundledDllSource(DllName, SrcDll, OriginTag) then
        begin
          DstDll := DestDir + PathDelim + DllName;
          if (not FileExists(DstDll)) or (FileAge(SrcDll) > FileAge(DstDll)) then
          begin
            if SafeCopyBinaryFile(SrcDll, DstDll) then
            begin
              Inc(Result);
              if not Silent then
                WriteLn(Format('   [BUNDLE] %s DLL copied: %s -> %s', [OriginTag, DllName, DestDir]));
            end;
          end;
          if Visited.IndexOf(SrcDll) < 0 then
          begin
            Visited.Add(SrcDll);
            Queue.Add(SrcDll);
            QueueChains.Add(CurChain + ' -> ' + DllName);
          end;
        end
        else if FileExists(DestDir + PathDelim + DllName) then
        begin
          SrcDll := DestDir + PathDelim + DllName;
          if (not IsWindowsSystemDll(DllName)) and (Visited.IndexOf(SrcDll) < 0) then
          begin
            Visited.Add(SrcDll);
            Queue.Add(SrcDll);
            QueueChains.Add(CurChain + ' -> ' + DllName);
          end;
        end
        else if not IsWindowsSystemDll(DllName) then
        begin
          PathDll := FindDllOnPath(DllName);
          if PathDll <> '' then
          begin
            if Visited.IndexOf(PathDll) < 0 then
            begin
              Visited.Add(PathDll);
              Queue.Add(PathDll);
              QueueChains.Add(CurChain + ' -> ' + DllName);
            end;
          end
          else
            RecordMissing(DllName, CurChain);
        end;
      end;
    end;

    if (MissingMsgs.Count > 0) and (not Silent) then
    begin
      WriteLn(ErrOutput, '   [WARNING] Missing transitive DLL dependency detected (may fail at startup with ExitCode -1073741515 / STATUS_DLL_NOT_FOUND):');
      for I := 0 to MissingMsgs.Count - 1 do
      begin
        WriteLn(ErrOutput, '     - ' + MissingMsgs[I]);
        if (I < MissingHints.Count) and (MissingHints[I] <> '') then
          WriteLn(ErrOutput, '       Hint: ' + MissingHints[I]);
      end;
    end;
  finally
    ImportedDlls.Free;
    MissingHints.Free;
    MissingMsgs.Free;
    MissingKeys.Free;
    Visited.Free;
    QueueChains.Free;
    Queue.Free;
  end;
end;
{$ELSE}
begin
  Result := 0;
  if Assigned(OutMissing) then OutMissing.Clear;
end;
{$ENDIF}

function InstallMSYS2SystemLib(const LibName: string; const Info: TToolchainInfo;
                               out InstalledPkg, OutputLog: string): Boolean;
var
  PacmanBinDir: string;
  Code: Integer;
begin
  InstalledPkg := MapLibToMSYS2Package(LibName, Info.MSYS2Subsystem);
  OutputLog := '';
  if not Info.PacmanFound then
  begin
    OutputLog := 'MSYS2 pacman.exe not found on this system.';
    Exit(False);
  end;
  PacmanBinDir := ExtractFileDir(Info.PacmanPath);
  Code := RunCommandCapture(Info.PacmanPath, '-S --needed --noconfirm "' + InstalledPkg + '"', PacmanBinDir, OutputLog);
  Result := (Code = 0);
end;

procedure ExtractXmlTagValueAttrs(const XmlText, TagName: string; ValuesOut: TStrings);
var
  LowerXml, OpenTag, CloseQuote: string;
  SearchPos, TagPos, EndPos, ValPos, QStart, QEnd: Integer;
begin
  if not Assigned(ValuesOut) then Exit;
  LowerXml := LowerCase(XmlText);
  OpenTag := '<' + LowerCase(TagName);
  SearchPos := 1;
  while SearchPos <= Length(LowerXml) do
  begin
    TagPos := Pos(OpenTag, Copy(LowerXml, SearchPos, Length(LowerXml)));
    if TagPos = 0 then Break;
    TagPos := SearchPos + TagPos - 1;
    // Ensure tag boundary (<TagName followed by space, >, or /)
    if (TagPos + Length(OpenTag) <= Length(LowerXml)) and
       (not (LowerXml[TagPos + Length(OpenTag)] in [' ', #9, #10, #13, '>', '/'])) then
    begin
      SearchPos := TagPos + Length(OpenTag);
      Continue;
    end;
    EndPos := Pos('>', Copy(XmlText, TagPos, Length(XmlText)));
    if EndPos = 0 then Break;
    EndPos := TagPos + EndPos - 1;
    ValPos := Pos('value="', Copy(LowerXml, TagPos, EndPos - TagPos + 1));
    if ValPos = 0 then
      ValPos := Pos('value=''', Copy(LowerXml, TagPos, EndPos - TagPos + 1));
    if ValPos > 0 then
    begin
      ValPos := TagPos + ValPos - 1;
      CloseQuote := LowerXml[ValPos + 6];
      QStart := ValPos + 7;
      QEnd := Pos(CloseQuote, Copy(XmlText, QStart, EndPos - QStart + 1));
      if QEnd > 0 then
      begin
        QEnd := QStart + QEnd - 1;
        ValuesOut.Add(Copy(XmlText, QStart, QEnd - QStart));
      end;
    end;
    SearchPos := EndPos + 1;
  end;
end;

procedure ExpandLpkSearchList(const RawList, PkgDir: string; OutDirs: TStrings);
var
  Parts: TStringList;
  I: Integer;
  Item, CpuName, OsName, Candidate: string;
begin
  if (not Assigned(OutDirs)) or (Trim(RawList) = '') then Exit;
  {$IFDEF CPUX86_64}
  CpuName := 'x86_64';
  {$ELSE}
    {$IFDEF CPUAARCH64}
    CpuName := 'aarch64';
    {$ELSE}
    CpuName := 'i386';
    {$ENDIF}
  {$ENDIF}
  {$IFDEF MSWINDOWS}
    {$IFDEF CPU64}
    OsName := 'win64';
    {$ELSE}
    OsName := 'win32';
    {$ENDIF}
  {$ELSE}
    {$IFDEF DARWIN}
    OsName := 'darwin';
    {$ELSE}
    OsName := 'linux';
    {$ENDIF}
  {$ENDIF}

  Parts := TStringList.Create;
  try
    Parts.Delimiter := ';';
    Parts.StrictDelimiter := True;
    Parts.DelimitedText := RawList;
    for I := 0 to Parts.Count - 1 do
    begin
      Item := Trim(Parts[I]);
      if Item = '' then Continue;
      Item := StringReplace(Item, '$(PkgDir)', PkgDir, [rfReplaceAll, rfIgnoreCase]);
      Item := StringReplace(Item, '$PkgDir', PkgDir, [rfReplaceAll, rfIgnoreCase]);
      Item := StringReplace(Item, '$(TargetCPU)', CpuName, [rfReplaceAll, rfIgnoreCase]);
      Item := StringReplace(Item, '$TargetCPU', CpuName, [rfReplaceAll, rfIgnoreCase]);
      Item := StringReplace(Item, '$(TargetOS)', OsName, [rfReplaceAll, rfIgnoreCase]);
      Item := StringReplace(Item, '$TargetOS', OsName, [rfReplaceAll, rfIgnoreCase]);
      Item := StringReplace(Item, '/', PathDelim, [rfReplaceAll]);
      Item := StringReplace(Item, '\', PathDelim, [rfReplaceAll]);

      if (Length(Item) >= 2) and (Item[2] = ':') then
        Candidate := ExpandFileName(Item)
      else if (Length(Item) >= 1) and ((Item[1] = '\') or (Item[1] = '/')) then
        Candidate := ExpandFileName(Item)
      else
        Candidate := ExpandFileName(IncludeTrailingPathDelimiter(PkgDir) + Item);

      if DirectoryExists(Candidate) then
        AddUniqueStr(OutDirs, ExcludeTrailingPathDelimiter(Candidate));
    end;
  finally
    Parts.Free;
  end;
end;

function ParseLazarusLpkManifest(const LpkPath: string; OutUnitPaths, OutIncludePaths, OutRequiredPkgs: TStrings): Boolean;
var
  SL, Vals: TStringList;
  FullLpk, PkgDir, XmlText: string;
  I: Integer;
begin
  Result := False;
  if not FileExists(LpkPath) then Exit(False);
  FullLpk := ExpandFileName(LpkPath);
  PkgDir := ExcludeTrailingPathDelimiter(ExtractFileDir(FullLpk));
  SL := TStringList.Create;
  Vals := TStringList.Create;
  try
    SL.LoadFromFile(FullLpk);
    XmlText := SL.Text;
    if Pos('<package', LowerCase(XmlText)) = 0 then Exit(False);

    if Assigned(OutUnitPaths) and DirectoryExists(PkgDir) then
      AddUniqueStr(OutUnitPaths, PkgDir);

    Vals.Clear;
    ExtractXmlTagValueAttrs(XmlText, 'OtherUnitFiles', Vals);
    for I := 0 to Vals.Count - 1 do
      ExpandLpkSearchList(Vals[I], PkgDir, OutUnitPaths);

    Vals.Clear;
    ExtractXmlTagValueAttrs(XmlText, 'UnitOutputDirectory', Vals);
    for I := 0 to Vals.Count - 1 do
      ExpandLpkSearchList(Vals[I], PkgDir, OutUnitPaths);

    if Assigned(OutIncludePaths) then
    begin
      Vals.Clear;
      ExtractXmlTagValueAttrs(XmlText, 'IncludeFiles', Vals);
      for I := 0 to Vals.Count - 1 do
        ExpandLpkSearchList(Vals[I], PkgDir, OutIncludePaths);
    end;

    if Assigned(OutRequiredPkgs) then
    begin
      Vals.Clear;
      ExtractXmlTagValueAttrs(XmlText, 'PackageName', Vals);
      for I := 0 to Vals.Count - 1 do
        if Trim(Vals[I]) <> '' then
          AddUniqueStr(OutRequiredPkgs, Trim(Vals[I]));
    end;

    Result := True;
  finally
    Vals.Free;
    SL.Free;
  end;
end;

procedure CollectLpkFilesInDir(const DirPath, PreferPkg: string; OutUnitPaths, OutIncludePaths, OutRequiredPkgs: TStrings);
var
  SR: TSearchRec;
  FullLpk: string;
begin
  if (DirPath = '') or (not DirectoryExists(DirPath)) then Exit;
  if FindFirst(IncludeTrailingPathDelimiter(DirPath) + '*.lpk', faAnyFile, SR) = 0 then
  begin
    try
      repeat
        if (SR.Attr and faDirectory) <> 0 then Continue;
        FullLpk := IncludeTrailingPathDelimiter(DirPath) + SR.Name;
        if (PreferPkg = '') or
           SameText(ChangeFileExt(SR.Name, ''), PreferPkg) or
           (Pos(LowerCase(PreferPkg), LowerCase(SR.Name)) > 0) then
          ParseLazarusLpkManifest(FullLpk, OutUnitPaths, OutIncludePaths, OutRequiredPkgs)
        else
          ParseLazarusLpkManifest(FullLpk, OutUnitPaths, OutIncludePaths, OutRequiredPkgs);
      until FindNext(SR) <> 0;
    finally
      SysUtils.FindClose(SR);
    end;
  end;
end;

procedure ScanPackageDirMatches(const BaseDir, PkgName: string; Depth: Integer;
                                OutUnitPaths: TStrings; OutIncludePaths: TStrings = nil;
                                OutRequiredPkgs: TStrings = nil);
var
  SR: TSearchRec;
  SubDir, TargetSub: string;
  FoundSub: Boolean;
begin
  if (BaseDir = '') or (not DirectoryExists(BaseDir)) or (Depth > 3) then Exit;
  if FindFirst(IncludeTrailingPathDelimiter(BaseDir) + '*', faDirectory, SR) = 0 then
  begin
    try
      repeat
        if (SR.Name = '.') or (SR.Name = '..') or ((SR.Attr and faDirectory) = 0) then Continue;
        SubDir := IncludeTrailingPathDelimiter(BaseDir) + SR.Name;
        if SameText(SR.Name, PkgName) then
        begin
          CollectLpkFilesInDir(SubDir, PkgName, OutUnitPaths, OutIncludePaths, OutRequiredPkgs);
          FoundSub := False;
          for TargetSub in ['units', 'lib', 'src', 'source', 'include', 'inc'] do
          begin
            if DirectoryExists(SubDir + PathDelim + TargetSub) then
            begin
              if SameText(TargetSub, 'include') or SameText(TargetSub, 'inc') then
              begin
                if Assigned(OutIncludePaths) then
                  AddUniqueStr(OutIncludePaths, SubDir + PathDelim + TargetSub);
              end
              else
              begin
                AddUniqueStr(OutUnitPaths, SubDir + PathDelim + TargetSub);
                ScanPackageDirMatches(SubDir + PathDelim + TargetSub, '', Depth + 1, OutUnitPaths, OutIncludePaths, OutRequiredPkgs);
              end;
              FoundSub := True;
            end;
          end;
          if not FoundSub then
            AddUniqueStr(OutUnitPaths, SubDir)
          else
            AddUniqueStr(OutUnitPaths, SubDir);
        end
        else if PkgName = '' then
        begin
          // Subdirectories such as lib/x86_64-win64 inside an OPM package
          AddUniqueStr(OutUnitPaths, SubDir);
        end
        else if Depth < 2 then
          ScanPackageDirMatches(SubDir, PkgName, Depth + 1, OutUnitPaths, OutIncludePaths, OutRequiredPkgs);
      until FindNext(SR) <> 0;
    finally
      SysUtils.FindClose(SR);
    end;
  end;
end;

function FindBossModulesDir(const StartDir: string): string;
var
  Cur: string;
  Steps: Integer;
begin
  Result := '';
  if StartDir <> '' then Cur := ExcludeTrailingPathDelimiter(ExpandFileName(StartDir))
  else Cur := ExcludeTrailingPathDelimiter(GetCurrentDir);
  Steps := 0;
  while (Cur <> '') and (Steps < 4) do
  begin
    if DirectoryExists(Cur + PathDelim + 'modules') then
      Exit(Cur + PathDelim + 'modules');
    if FileExists(Cur + PathDelim + 'boss.json') and DirectoryExists(Cur + PathDelim + 'modules') then
      Exit(Cur + PathDelim + 'modules');
    Cur := ExtractFileDir(Cur);
    Inc(Steps);
  end;
end;

function ExtractBossMainSrc(const PkgDir: string): string;
var
  BossFile: string;
  SL: TStringList;
  JData: TJSONData;
  Obj: TJSONObject;
begin
  Result := 'src';
  BossFile := IncludeTrailingPathDelimiter(PkgDir) + 'boss.json';
  if not FileExists(BossFile) then Exit;
  SL := TStringList.Create;
  try
    SL.LoadFromFile(BossFile);
    JData := GetJSON(SL.Text);
    try
      if JData is TJSONObject then
      begin
        Obj := TJSONObject(JData);
        if Obj.Find('mainsrc') <> nil then
          Result := Trim(Obj.Get('mainsrc', 'src'));
      end;
    finally
      JData.Free;
    end;
  except
    Result := 'src';
  end;
  SL.Free;
  if Result = '' then Result := 'src';
end;

function ResolveBossPackages(const BaseDir, PkgName: string;
                             OutUnitPaths, OutIncludePaths, OutRequiredPkgs: TStrings): Boolean;
var
  ModulesDir, ShortPkg, SubDir, MainSrc, MainPath, ExtraSub: string;
  SR: TSearchRec;
  BeforeCount: Integer;
  MatchAll: Boolean;
begin
  Result := False;
  BeforeCount := OutUnitPaths.Count;
  ModulesDir := FindBossModulesDir(BaseDir);
  if (ModulesDir = '') and (BaseDir <> '') then
    ModulesDir := FindBossModulesDir(GetCurrentDir);
  if (ModulesDir = '') or (not DirectoryExists(ModulesDir)) then Exit(False);

  ShortPkg := Trim(PkgName);
  if Pos('/', ShortPkg) > 0 then
    ShortPkg := Copy(ShortPkg, LastDelimiter('/', ShortPkg) + 1, Length(ShortPkg));
  if Pos('\', ShortPkg) > 0 then
    ShortPkg := Copy(ShortPkg, LastDelimiter('\', ShortPkg) + 1, Length(ShortPkg));
  MatchAll := SameText(ShortPkg, 'boss') or SameText(ShortPkg, 'boss.json');

  if FindFirst(IncludeTrailingPathDelimiter(ModulesDir) + '*', faDirectory, SR) = 0 then
  begin
    try
      repeat
        if (SR.Name = '.') or (SR.Name = '..') or ((SR.Attr and faDirectory) = 0) then Continue;
        SubDir := IncludeTrailingPathDelimiter(ModulesDir) + SR.Name;
        if MatchAll or SameText(SR.Name, PkgName) or SameText(SR.Name, ShortPkg) then
        begin
          AddUniqueStr(OutUnitPaths, SubDir);
          MainSrc := ExtractBossMainSrc(SubDir);
          MainSrc := StringReplace(MainSrc, '/', PathDelim, [rfReplaceAll]);
          MainSrc := StringReplace(MainSrc, '\', PathDelim, [rfReplaceAll]);
          MainPath := ExcludeTrailingPathDelimiter(ExpandFileName(IncludeTrailingPathDelimiter(SubDir) + MainSrc));
          if DirectoryExists(MainPath) then
          begin
            AddUniqueStr(OutUnitPaths, MainPath);
            if Assigned(OutIncludePaths) then
              AddUniqueStr(OutIncludePaths, MainPath);
          end;
          for ExtraSub in ['src', 'source', 'units', 'lib'] do
          begin
            if DirectoryExists(SubDir + PathDelim + ExtraSub) then
              AddUniqueStr(OutUnitPaths, SubDir + PathDelim + ExtraSub);
          end;
          if Assigned(OutIncludePaths) and DirectoryExists(SubDir + PathDelim + 'include') then
            AddUniqueStr(OutIncludePaths, SubDir + PathDelim + 'include');
          CollectLpkFilesInDir(SubDir, ShortPkg, OutUnitPaths, OutIncludePaths, OutRequiredPkgs);
        end;
      until FindNext(SR) <> 0;
    finally
      SysUtils.FindClose(SR);
    end;
  end;
  Result := (OutUnitPaths.Count > BeforeCount);
end;

function IsBuiltinFpcMetaPkg(const Name: string): Boolean;
begin
  Result := SameText(Name, 'FCL') or SameText(Name, 'LCL') or
            SameText(Name, 'LCLBase') or SameText(Name, 'LazUtils') or
            SameText(Name, 'IDEIntf');
end;

function ResolvePascalPackageInternal(const PkgName: string; const Info: TToolchainInfo;
                                      OutUnitPaths, OutIncludePaths, Visited: TStrings;
                                      const BaseDir: string): Boolean;
var
  CleanPkg, CandidateLpk, EffBase, VendorDir: string;
  BeforeCount, I: Integer;
  ReqPkgs: TStringList;
begin
  CleanPkg := Trim(PkgName);
  if CleanPkg = '' then Exit(False);
  if Visited.IndexOf(CleanPkg) >= 0 then Exit(True);
  Visited.Add(CleanPkg);

  if BaseDir <> '' then EffBase := BaseDir else EffBase := GetCurrentDir;
  BeforeCount := OutUnitPaths.Count;
  ReqPkgs := TStringList.Create;
  try
    // 1. Direct .lpk manifest path (absolute or relative to project/source directory)
    if SameText(ExtractFileExt(CleanPkg), '.lpk') then
    begin
      CandidateLpk := CleanPkg;
      if (not FileExists(CandidateLpk)) and (EffBase <> '') then
        CandidateLpk := IncludeTrailingPathDelimiter(EffBase) + CleanPkg;
      if FileExists(CandidateLpk) then
        ParseLazarusLpkManifest(CandidateLpk, OutUnitPaths, OutIncludePaths, ReqPkgs);
    end;

    // 2. Boss (boss.json / modules/)
    ResolveBossPackages(EffBase, CleanPkg, OutUnitPaths, OutIncludePaths, ReqPkgs);

    // 3. Local packages/ or vendor/ directories
    for VendorDir in ['packages', 'vendor', 'third_party'] do
    begin
      CandidateLpk := IncludeTrailingPathDelimiter(EffBase) + VendorDir;
      if DirectoryExists(CandidateLpk) then
        ScanPackageDirMatches(CandidateLpk, CleanPkg, 0, OutUnitPaths, OutIncludePaths, ReqPkgs);
    end;

    // 4. System-wide fppkg / Lazarus OPM / FPC units directories
    if Info.FppkgUnitsDir <> '' then
      ScanPackageDirMatches(Info.FppkgUnitsDir, CleanPkg, 0, OutUnitPaths, OutIncludePaths, ReqPkgs);
    if Info.LazarusOpmDir <> '' then
      ScanPackageDirMatches(Info.LazarusOpmDir, CleanPkg, 0, OutUnitPaths, OutIncludePaths, ReqPkgs);
    if Info.FpcUnitsDir <> '' then
      ScanPackageDirMatches(Info.FpcUnitsDir, CleanPkg, 0, OutUnitPaths, OutIncludePaths, ReqPkgs);

    for I := 0 to ReqPkgs.Count - 1 do
    begin
      if not IsBuiltinFpcMetaPkg(ReqPkgs[I]) then
        ResolvePascalPackageInternal(ReqPkgs[I], Info, OutUnitPaths, OutIncludePaths, Visited, EffBase);
    end;
  finally
    ReqPkgs.Free;
  end;

  Result := (OutUnitPaths.Count > BeforeCount);
end;

function ResolvePascalPackagePaths(const PkgName: string; const Info: TToolchainInfo;
                                   OutUnitPaths: TStrings; out ErrorMsg: string;
                                   OutIncludePaths: TStrings = nil; const BaseDir: string = ''): Boolean;
var
  Visited: TStringList;
begin
  ErrorMsg := '';
  Visited := TStringList.Create;
  Visited.CaseSensitive := False;
  try
    Result := ResolvePascalPackageInternal(PkgName, Info, OutUnitPaths, OutIncludePaths, Visited, BaseDir);
  finally
    Visited.Free;
  end;
  if not Result then
    ErrorMsg := Format('Free Pascal / Lazarus / Boss package "%s" not found (checked .lpk, boss modules/, OPM, fppkg, and FPC units). Run "delsafec pkg add-fpc %s" or "fppkg install %s".', [PkgName, PkgName, PkgName]);
end;

function InstallFpcPackage(const PkgName: string; const Info: TToolchainInfo; var OutputLog: string): Boolean;
var
  Code: Integer;
begin
  OutputLog := '';
  if not Info.FppkgFound then
  begin
    OutputLog := 'fppkg was not found on this system.';
    Exit(False);
  end;
  Code := RunCommandCapture(Info.FppkgPath, 'install ' + PkgName, '', OutputLog);
  Result := (Code = 0);
end;

function RunDoctorReport(const CheckDllTarget: string = ''; DeepCheckDlls: Boolean = False): Boolean;
  function FindBinaryOnPath(const ExeBase: string): string;
  var
    PathEnv, Entry, Cand: string;
    Dirs: TStringList;
    I: Integer;
  begin
    Result := '';
    PathEnv := SysUtils.GetEnvironmentVariable('PATH');
    if PathEnv = '' then Exit;
    Dirs := TStringList.Create;
    try
      Dirs.Delimiter := PathSeparator;
      Dirs.StrictDelimiter := True;
      Dirs.DelimitedText := PathEnv;
      for I := 0 to Dirs.Count - 1 do
      begin
        Entry := Trim(Dirs[I]);
        if Entry = '' then Continue;
        Entry := IncludeTrailingPathDelimiter(Entry);
        {$IFDEF MSWINDOWS}
        Cand := Entry + ExeBase + '.exe';
        if FileExists(Cand) and (not DirectoryExists(Cand)) then Exit(Cand);
        {$ENDIF}
        Cand := Entry + ExeBase;
        if FileExists(Cand) and (not DirectoryExists(Cand)) then Exit(Cand);
      end;
    finally
      Dirs.Free;
    end;
  end;

  function FirstLineOf(const Text: string): string;
  var
    SL: TStringList;
    I: Integer;
  begin
    Result := '';
    SL := TStringList.Create;
    try
      SL.Text := Text;
      for I := 0 to SL.Count - 1 do
        if Trim(SL[I]) <> '' then
          Exit(Trim(SL[I]));
    finally
      SL.Free;
    end;
  end;

  function ProbeSmtSolver(const Env1, Env2, ExeBase: string;
    out FoundPath, VersionLine, SourceTag: string): Boolean;
  var
    Cand, OutText: string;
    Code: Integer;
  begin
    Result := False;
    FoundPath := '';
    VersionLine := '';
    SourceTag := '';
    Cand := Trim(SysUtils.GetEnvironmentVariable(Env1));
    if (Cand <> '') and FileExists(Cand) and (not DirectoryExists(Cand)) then
    begin
      FoundPath := Cand;
      SourceTag := 'env:' + Env1;
    end;
    if FoundPath = '' then
    begin
      Cand := Trim(SysUtils.GetEnvironmentVariable(Env2));
      if (Cand <> '') and FileExists(Cand) and (not DirectoryExists(Cand)) then
      begin
        FoundPath := Cand;
        SourceTag := 'env:' + Env2;
      end;
    end;
    if FoundPath = '' then
    begin
      FoundPath := FindBinaryOnPath(ExeBase);
      if FoundPath <> '' then
        SourceTag := 'auto';
    end;
    if FoundPath = '' then Exit(False);

    OutText := '';
    Code := RunCommandCapture(FoundPath, '--version', '', OutText);
    if Code = 0 then
    begin
      VersionLine := FirstLineOf(OutText);
      Exit(True);
    end;
  end;

var
  Info: TToolchainInfo;
  SmtPath, SmtVer, SmtSrc: string;
  {$IFDEF MSWINDOWS}
  ResolvedDlls, MissingDlls, DllHints: TStringList;
  ScannedDlls, DllIdx, BinCheckCount: Integer;
  ProbeDllPath: string;
  CommonDlls: array[0..4] of string = ('libsqlite3-0.dll', 'libcurl-4.dll', 'libpq.dll', 'libraylib.dll', 'SDL2.dll');
  SRBin: TSearchRec;
  {$ENDIF}
begin
  Result := True;
  WriteLn('--------------------------------------------------------');
  WriteLn('   DelSafe Environment Diagnostics (delsafec --doctor)     ');
  WriteLn('--------------------------------------------------------');

  Info := DetectToolchain;

  if Info.GlobalConfigPath <> '' then
    WriteLn('Global Config  : ', Info.GlobalConfigPath);
  if Info.ProjectConfigPath <> '' then
    WriteLn('Project Config : ', Info.ProjectConfigPath);
  if Info.ConfigWarnings <> '' then
  begin
    WriteLn('');
    WriteLn(Info.ConfigWarnings);
  end;
  if (Info.GlobalConfigPath <> '') or (Info.ProjectConfigPath <> '') or (Info.ConfigWarnings <> '') then
    WriteLn('');

  // FPC Report
  if Info.FPCFound then
  begin
    WriteLn(Format('[OK] Free Pascal (FPC) Found %s:', [FormatSourceTag(Info.FPCSource)]));
    WriteLn('     Path    : ', Info.FPCPath);
    WriteLn('     Version : ', Info.FPCVersion);
  end
  else
  begin
    WriteLn('[FAIL] Free Pascal (FPC) was not found on the system.');
    {$IFDEF MSWINDOWS}
    WriteLn('       Install Lazarus or Free Pascal from: https://www.lazarus-ide.org/');
    {$ELSE}
    WriteLn('       Install Free Pascal via package manager (e.g., sudo apt install fpc)');
    {$ENDIF}
  end;

  WriteLn('');

  // GCC / C Compiler Report
  if Info.GCCFound then
  begin
    {$IFDEF MSWINDOWS}
    WriteLn(Format('[OK] C Compiler (GCC / MSYS2) Found %s:', [FormatSourceTag(Info.GCCSource)]));
    {$ELSE}
    WriteLn(Format('[OK] C Compiler (GCC) Found %s:', [FormatSourceTag(Info.GCCSource)]));
    {$ENDIF}
    WriteLn('     Path    : ', Info.GCCPath);
    WriteLn('     Version : ', Trim(Info.GCCVersion));
    if Info.MSYS2BinDir <> '' then
      WriteLn(Format('     Env     : Active MSYS2 %s (%s) %s', [UpperCase(Info.MSYS2Subsystem), Info.MSYS2BinDir, FormatSourceTag(Info.MSYS2Source)]));
    if Info.PkgConfigFound then
      WriteLn('     pkg-cfg : ', Info.PkgConfigPath)
    else
      WriteLn('     pkg-cfg : not found (install pkgconf in MSYS2 for auto C library resolution)');
    {$IFDEF MSWINDOWS}
    if Info.ObjdumpFound then
      WriteLn('     objdump : ', Info.ObjdumpPath)
    else
      WriteLn('     objdump : not found (install binutils in MSYS2 for recursive DLL diagnostics)');
    {$ENDIF}
    if Info.PacmanFound then
      WriteLn('     pacman  : ', Info.PacmanPath);
  end
  else
  begin
    {$IFDEF MSWINDOWS}
    WriteLn('[WARNING] Modern GCC (MSYS2) was not detected on Windows.');
    WriteLn('          To enable C compilation via MSYS2:');
    WriteLn('          1. Install MSYS2 (https://www.msys2.org/)');
    WriteLn('          2. In MSYS2 terminal run: pacman -S mingw-w64-ucrt-x86_64-gcc');
    {$ELSE}
    WriteLn('[WARNING] Native GCC was not detected on the system.');
    WriteLn('          Install the standard build toolchain (e.g., sudo apt install build-essential).');
    {$ENDIF}
  end;

  WriteLn('');

  // Clang (LLVM / Wasm) Report
  if Info.ClangFound then
  begin
    WriteLn(Format('[OK] Clang Compiler (LLVM / WebAssembly) Found %s:', [FormatSourceTag(Info.ClangSource)]));
    WriteLn('     Path    : ', Info.ClangPath);
    WriteLn('     Version : ', Trim(Info.ClangVersion));
    WriteLn('     Support : Native x86_64 and WebAssembly (wasm32)');
  end
  else
  begin
    WriteLn('[WARNING] Clang not detected on the system.');
    WriteLn('          Required for WebAssembly generation (--target=wasm).');
    {$IFDEF MSWINDOWS}
    WriteLn('          In MSYS2 run: pacman -S mingw-w64-ucrt-x86_64-clang');
    {$ENDIF}
  end;

  WriteLn('');

  // Pas2JS (JavaScript) Report
  if Info.Pas2JSFound then
  begin
    WriteLn(Format('[OK] Pas2JS Compiler (Free Pascal JavaScript) Found %s:', [FormatSourceTag(Info.Pas2JSSource)]));
    WriteLn('     Path    : ', Info.Pas2JSPath);
    WriteLn('     Version : ', Trim(Info.Pas2JSVersion));
    WriteLn('     Support : Web JavaScript (ECMAScript 5/6)');
  end
  else
  begin
    WriteLn('[WARNING] Pas2JS not detected on the system.');
    WriteLn('          Required for JavaScript generation (--target=js).');
    WriteLn('          Tip: delsafec config set toolchain.pas2js "<path>"');
  end;

  WriteLn('');
  WriteLn('[INFO] Native Package Ecosystems:');
  if Info.FppkgFound then
    WriteLn('     fppkg   : ', Info.FppkgPath)
  else
    WriteLn('     fppkg   : not found');
  if Info.FpcUnitsDir <> '' then
    WriteLn('     FPC Lib : ', Info.FpcUnitsDir);
  if Info.FppkgUnitsDir <> '' then
    WriteLn('     fppkgDir: ', Info.FppkgUnitsDir);
  if Info.LazarusOpmDir <> '' then
    WriteLn('     Laz OPM : ', Info.LazarusOpmDir);
  if Info.VcpkgFound then
  begin
    WriteLn(Format('     vcpkg   : %s (%s) %s', [Info.VcpkgPath, Info.VcpkgVersion, FormatSourceTag(Info.VcpkgSource)]));
    if Info.VcpkgInstalledDir <> '' then
      WriteLn(Format('     vcpkgDir: %s (triplet: %s)', [Info.VcpkgInstalledDir, Info.VcpkgTriplet]))
    else
      WriteLn(Format('     vcpkgDir: <none installed> (default triplet: %s)', [Info.VcpkgTriplet]));
  end
  else
    WriteLn('     vcpkg   : not found (optional: install vcpkg or configure toolchain.vcpkg)');

  WriteLn('');
  WriteLn('[INFO] Cross-Compilation Toolchains (--os / --arch / --target-triple):');
  if Info.ZigFound then
    WriteLn(Format('     zig cc  : %s (%s) %s', [Info.ZigPath, Info.ZigVersion, FormatSourceTag(Info.ZigSource)]))
  else
    WriteLn('     zig cc  : not found (recommended for zero-sysroot Linux cross-builds: winget install zig.zig)');
  if Info.ClangFound and Info.LLDFound then
    WriteLn(Format('     clang+lld: %s + %s (requires --sysroot or --freestanding)', [Info.ClangPath, Info.LLDPath]))
  else if Info.ClangFound then
    WriteLn(Format('     clang   : %s (use --freestanding or --sysroot=<dir>)', [Info.ClangPath]));
  if Info.DockerFound then
    WriteLn(Format('     docker  : %s (%s) %s', [Info.DockerPath, Info.DockerVersion, FormatSourceTag(Info.DockerSource)]))
  else
    WriteLn('     docker  : not found');

  WriteLn('');
  WriteLn('[INFO] Formal Verification Solvers (delsafec verify / --verify):');
  if ProbeSmtSolver('DELSAFE_Z3', 'Z3_EXE', 'z3', SmtPath, SmtVer, SmtSrc) then
    WriteLn(Format('     z3      : %s (%s) %s', [SmtPath, SmtVer, FormatSourceTag(SmtSrc)]))
  else
    WriteLn('     z3      : not found (optional: winget install Microsoft.Z3 / brew install z3 / apt install z3, or set DELSAFE_Z3)');
  if ProbeSmtSolver('DELSAFE_CVC5', 'CVC5_EXE', 'cvc5', SmtPath, SmtVer, SmtSrc) then
    WriteLn(Format('     cvc5    : %s (%s) %s', [SmtPath, SmtVer, FormatSourceTag(SmtSrc)]))
  else
    WriteLn('     cvc5    : not found (optional: install cvc5 from https://cvc5.github.io/, or set DELSAFE_CVC5)');

  WriteLn('');
  {$IFDEF MSWINDOWS}
  WriteLn('[INFO] Native DLL Health Check (Windows PE Transitive Imports):');
  begin
    ResolvedDlls := TStringList.Create;
    MissingDlls := TStringList.Create;
    DllHints := TStringList.Create;
    try
      if CheckDllTarget <> '' then
      begin
        if not FileExists(CheckDllTarget) then
        begin
          WriteLn('     [FAIL] Target binary not found: ', CheckDllTarget);
          Result := False;
        end
        else if InspectBinaryDllDependencies(CheckDllTarget, Info, '', nil, ResolvedDlls, MissingDlls, DllHints, ScannedDlls) then
        begin
          if MissingDlls.Count = 0 then
            WriteLn(Format('     [OK] %s (%d binary/DLL scanned, %d import(s) resolved; all transitive DLL dependencies resolved)',
              [CheckDllTarget, ScannedDlls, ResolvedDlls.Count]))
          else
          begin
            Result := False;
            WriteLn(Format('     [FAIL] %s (%d missing transitive DLL(s); may fail with ExitCode -1073741515):',
              [CheckDllTarget, MissingDlls.Count]));
            for DllIdx := 0 to MissingDlls.Count - 1 do
            begin
              WriteLn('            - ' + MissingDlls[DllIdx]);
              if (DllIdx < DllHints.Count) and (DllHints[DllIdx] <> '') then
                WriteLn('              Hint: ' + DllHints[DllIdx]);
            end;
          end;
        end
        else
        begin
          WriteLn('     [FAIL] Could not inspect PE imports for: ', CheckDllTarget);
          Result := False;
        end;
      end
      else
      begin
        BinCheckCount := 0;
        if Info.MSYS2BinDir <> '' then
        begin
          for DllIdx := Low(CommonDlls) to High(CommonDlls) do
          begin
            ProbeDllPath := IncludeTrailingPathDelimiter(Info.MSYS2BinDir) + CommonDlls[DllIdx];
            if FileExists(ProbeDllPath) then
            begin
              Inc(BinCheckCount);
              if InspectBinaryDllDependencies(ProbeDllPath, Info, '', nil, ResolvedDlls, MissingDlls, DllHints, ScannedDlls) then
              begin
                if MissingDlls.Count = 0 then
                  WriteLn(Format('     [OK] %s (%d import(s) resolved)', [CommonDlls[DllIdx], ResolvedDlls.Count]))
                else
                begin
                  WriteLn(Format('     [WARNING] %s has %d missing transitive DLL(s):', [CommonDlls[DllIdx], MissingDlls.Count]));
                  for ScannedDlls := 0 to MissingDlls.Count - 1 do
                  begin
                    WriteLn('               - ' + MissingDlls[ScannedDlls]);
                    if (ScannedDlls < DllHints.Count) and (DllHints[ScannedDlls] <> '') then
                      WriteLn('                 Hint: ' + DllHints[ScannedDlls]);
                  end;
                end;
              end;
            end;
          end;
        end;

        if DeepCheckDlls and DirectoryExists('bin') then
        begin
          if FindFirst('bin' + PathDelim + '*', faAnyFile, SRBin) = 0 then
          begin
            try
              repeat
                if (SRBin.Attr and faDirectory) <> 0 then Continue;
                if (LowerCase(ExtractFileExt(SRBin.Name)) <> '.exe') and
                   (LowerCase(ExtractFileExt(SRBin.Name)) <> '.dll') then Continue;
                ProbeDllPath := 'bin' + PathDelim + SRBin.Name;
                Inc(BinCheckCount);
                if InspectBinaryDllDependencies(ProbeDllPath, Info, '', nil, ResolvedDlls, MissingDlls, DllHints, ScannedDlls) then
                begin
                  if MissingDlls.Count = 0 then
                    WriteLn(Format('     [OK] %s (%d import(s) resolved)', [ProbeDllPath, ResolvedDlls.Count]))
                  else
                  begin
                    Result := False;
                    WriteLn(Format('     [FAIL] %s has %d missing transitive DLL(s):', [ProbeDllPath, MissingDlls.Count]));
                    for ScannedDlls := 0 to MissingDlls.Count - 1 do
                    begin
                      WriteLn('            - ' + MissingDlls[ScannedDlls]);
                      if (ScannedDlls < DllHints.Count) and (DllHints[ScannedDlls] <> '') then
                        WriteLn('              Hint: ' + DllHints[ScannedDlls]);
                    end;
                  end;
                end;
              until FindNext(SRBin) <> 0;
            finally
              SysUtils.FindClose(SRBin);
            end;
          end;
        end;

        if BinCheckCount = 0 then
          WriteLn('     [INFO] No common MSYS2 FFI DLLs found to inspect (pass --check-dlls=<file.exe|dll> to check a specific binary).');
      end;
    finally
      DllHints.Free;
      MissingDlls.Free;
      ResolvedDlls.Free;
    end;
  end;
  {$ELSE}
  if (CheckDllTarget <> '') or DeepCheckDlls then
    WriteLn('[INFO] --check-dlls inspects Windows PE DLL chains; on Linux/macOS use "ldd" or "otool -L".');
  {$ENDIF}

  WriteLn('--------------------------------------------------------');
  if Info.FPCFound and Info.GCCFound and Info.ClangFound and Info.Pas2JSFound then
    WriteLn('Overall Status: Perfect! All 4 backends (Pascal, C, Wasm, and JS) are 100% operational.')
  else if Info.FPCFound and Info.GCCFound then
    WriteLn('Overall Status: Great! Native backends (Pascal and C) are operational.')
  else if Info.FPCFound then
    WriteLn('Overall Status: Operational for Pascal backend (Default).')
  else
    WriteLn('Overall Status: Attention! No native compiler configured.');
  WriteLn('--------------------------------------------------------');
end;

procedure PrintDoctorReport;
begin
  RunDoctorReport('', False);
end;

procedure PrintConfigHelp;
begin
  WriteLn('Usage: delsafec config <subcommand> [args] [--project] [--force]');
  WriteLn('');
  WriteLn('Manage DelSafe global (~/.delsafe/config.json) and project (delsafe.json) settings.');
  WriteLn('');
  WriteLn('Subcommands:');
  WriteLn('  (none), list, show           List configured keys, effective values, and provenance');
  WriteLn('  get <key>                    Print the effective configured value (or <auto>)');
  WriteLn('  set <key> <val> [--project]  Validate and save a configuration value');
  WriteLn('  unset <key> [--project]      Remove an override and revert to fallback / auto-detect');
  WriteLn('  path [--project]             Print the active global or project config file path');
  WriteLn('');
  WriteLn('Supported Keys:');
  WriteLn('  channel                      stable | nightly (global only)');
  WriteLn('  toolchain.fpc                FPC root dir, bin dir, or fpc executable');
  WriteLn('  toolchain.pas2js             Pas2JS root dir, bin dir, or pas2js executable');
  WriteLn('  toolchain.msys2              MSYS2 root dir (e.g. C:\msys64), subsystem, or bin dir');
  WriteLn('  toolchain.msys2_subsystem    ucrt64 | mingw64 | clang64 | mingw32');
  WriteLn('  toolchain.gcc                GCC executable or bin/root dir');
  WriteLn('  toolchain.clang              Clang executable or bin/root dir');
  WriteLn('  toolchain.zig                Zig executable or root dir');
  WriteLn('  toolchain.docker             Docker/Podman executable or root dir');
  WriteLn('  toolchain.vcpkg              vcpkg root dir or executable');
  WriteLn('');
  WriteLn('Precedence: env (DELSAFE_*) > project (delsafe.json) > global (~/.delsafe/config.json) > auto');
  WriteLn('Use --force with "set" to save a path even if binary probing fails.');
end;

function ValidateConfiguredPathKey(const CanonKey, ExpandedPath: string; out ResolvedBin, DetectedVer, ErrMsg: string): Boolean;
var
  OutText, TmpRoot, TmpSub, VerFlag: string;
begin
  Result := False;
  ResolvedBin := '';
  DetectedVer := '';
  ErrMsg := '';

  if CanonKey = 'fpc' then
  begin
    ResolvedBin := ResolveConfiguredFpcExe(ExpandedPath);
    if ResolvedBin = '' then
      ErrMsg := Format('Could not locate Free Pascal (fpc) executable inside "%s".', [ExpandedPath])
    else if RunCommandCapture(ResolvedBin, '-iV', '', OutText) = 0 then
    begin
      DetectedVer := Trim(OutText);
      Result := True;
    end
    else
      ErrMsg := Format('Executable "%s" failed "fpc -iV".', [ResolvedBin]);
  end
  else if CanonKey = 'pas2js' then
  begin
    ResolvedBin := ResolveConfiguredPas2JsExe(ExpandedPath);
    if ResolvedBin = '' then
      ErrMsg := Format('Could not locate pas2js executable inside "%s".', [ExpandedPath])
    else if RunCommandCapture(ResolvedBin, '-iV', '', OutText) = 0 then
    begin
      DetectedVer := Trim(OutText);
      Result := True;
    end
    else
      ErrMsg := Format('Executable "%s" failed "pas2js -iV".', [ResolvedBin]);
  end
  else if CanonKey = 'msys2' then
  begin
    ResolvedBin := ResolveConfiguredMsys2BinDir(ExpandedPath, '', TmpRoot, TmpSub);
    if ResolvedBin = '' then
      ErrMsg := Format('Could not locate an MSYS2 subsystem bin directory (gcc/clang/pkg-config) inside "%s".', [ExpandedPath])
    else
    begin
      DetectedVer := UpperCase(TmpSub);
      Result := True;
    end;
  end
  else
  begin
    if CanonKey = 'gcc' then
    begin
      ResolvedBin := ResolveConfiguredToolExe(ExpandedPath, [{$IFDEF MSWINDOWS}'gcc.exe'{$ELSE}'gcc'{$ENDIF}]);
      VerFlag := '--version';
    end
    else if CanonKey = 'clang' then
    begin
      ResolvedBin := ResolveConfiguredToolExe(ExpandedPath, [{$IFDEF MSWINDOWS}'clang.exe'{$ELSE}'clang'{$ENDIF}]);
      VerFlag := '--version';
    end
    else if CanonKey = 'zig' then
    begin
      ResolvedBin := ResolveConfiguredToolExe(ExpandedPath, [{$IFDEF MSWINDOWS}'zig.exe'{$ELSE}'zig'{$ENDIF}]);
      VerFlag := 'version';
    end
    else if CanonKey = 'docker' then
    begin
      ResolvedBin := ResolveConfiguredToolExe(ExpandedPath, [{$IFDEF MSWINDOWS}'docker.exe', 'podman.exe'{$ELSE}'docker', 'podman'{$ENDIF}]);
      VerFlag := '--version';
    end
    else if CanonKey = 'vcpkg' then
    begin
      ResolvedBin := ResolveConfiguredToolExe(ExpandedPath, [{$IFDEF MSWINDOWS}'vcpkg.exe'{$ELSE}'vcpkg'{$ENDIF}]);
      VerFlag := 'version';
    end;

    if ResolvedBin = '' then
      ErrMsg := Format('Could not locate executable for toolchain.%s inside "%s".', [CanonKey, ExpandedPath])
    else if RunCommandCapture(ResolvedBin, VerFlag, ExtractFileDir(ResolvedBin), OutText) = 0 then
    begin
      if (CanonKey = 'gcc') and (Pos('2.95', OutText) > 0) then
        ErrMsg := Format('"%s" appears to be legacy FPC 2.95 gcc stub, not modern GCC.', [ResolvedBin])
      else
      begin
        if Pos(#10, OutText) > 0 then
          DetectedVer := Trim(Copy(OutText, 1, Pos(#10, OutText) - 1))
        else
          DetectedVer := Trim(OutText);
        Result := True;
      end;
    end
    else
      ErrMsg := Format('Executable "%s" failed "%s".', [ResolvedBin, VerFlag]);
  end;
end;

function HandleConfigCommand(Args: TStrings): Integer;
const
  TOOL_KEYS: array[0..8] of string = (
    'fpc', 'pas2js', 'msys2', 'msys2_subsystem', 'gcc', 'clang', 'zig', 'docker', 'vcpkg'
  );
var
  Positional: TStringList;
  I: Integer;
  A, SubCmd, KeyArg, ValArg, CanonKey, TargetFile, BaseDir, ExpandedVal: string;
  ResolvedBin, DetectedVer, ErrMsg, ChanVal, ChanSrc, ValStr, SrcStr, ResolvedPath: string;
  ProjectMode, ForceMode, HelpMode: Boolean;
  Cfg: TConfiguredToolchain;
  Info: TToolchainInfo;
  SubNorm: string;
begin
  Result := 0;
  ProjectMode := False;
  ForceMode := False;
  HelpMode := False;
  Positional := TStringList.Create;
  try
    if Assigned(Args) then
    begin
      for I := 0 to Args.Count - 1 do
      begin
        A := Trim(Args[I]);
        if A = '' then Continue;
        if (A = '--project') or (A = '-p') then
          ProjectMode := True
        else if A = '--force' then
          ForceMode := True
        else if (A = '--help') or (A = '-h') or SameText(A, 'help') then
          HelpMode := True
        else
          Positional.Add(A);
      end;
    end;

    if HelpMode then
    begin
      PrintConfigHelp;
      Exit(0);
    end;

    if Positional.Count = 0 then
      SubCmd := 'list'
    else
      SubCmd := LowerCase(Positional[0]);

    if Positional.Count >= 2 then KeyArg := Positional[1] else KeyArg := '';
    if Positional.Count >= 3 then ValArg := Positional[2] else ValArg := '';

    if SubCmd = 'path' then
    begin
      if ProjectMode then
      begin
        TargetFile := FindNearestProjectManifest;
        if TargetFile = '' then
        begin
          WriteLn(ErrOutput, 'Error: No delsafe.json found in the current directory or parent directories.');
          Exit(1);
        end;
        WriteLn(TargetFile);
      end
      else
      begin
        TargetFile := GetDelSafeConfigFilePath;
        if TargetFile = '' then
        begin
          WriteLn(ErrOutput, 'Error: Could not resolve global DelSafe configuration path.');
          Exit(1);
        end;
        WriteLn(TargetFile);
      end;
      Exit(0);
    end
    else if (SubCmd = 'list') or (SubCmd = 'show') then
    begin
      Cfg := LoadEffectiveToolchainConfig;
      Info := DetectToolchain;
      ChanVal := ReadGlobalChannelSetting(ChanSrc);

      WriteLn('--------------------------------------------------------');
      WriteLn('  DelSafe Configuration (delsafec config)');
      WriteLn('--------------------------------------------------------');
      WriteLn('Global config  : ', Cfg.GlobalConfigPath);
      if Cfg.ProjectConfigPath <> '' then
        WriteLn('Project config : ', Cfg.ProjectConfigPath);
      if Cfg.WorkspaceConfigPath <> '' then
        WriteLn('Workspace cfg  : ', Cfg.WorkspaceConfigPath);
      if Info.ConfigWarnings <> '' then
      begin
        WriteLn('');
        WriteLn(Info.ConfigWarnings);
      end;
      WriteLn('');
      WriteLn(Format('  %-28s = %-36s (%s)', ['channel', ChanVal, ChanSrc]));
      for I := 0 to High(TOOL_KEYS) do
      begin
        CanonKey := TOOL_KEYS[I];
        ValStr := GetToolchainKeyValue(Cfg, CanonKey, SrcStr);
        ResolvedPath := '';
        if CanonKey = 'fpc' then begin if Info.FPCFound then ResolvedPath := Info.FPCPath; end
        else if CanonKey = 'pas2js' then begin if Info.Pas2JSFound then ResolvedPath := Info.Pas2JSPath; end
        else if CanonKey = 'msys2' then begin ResolvedPath := Info.MSYS2BinDir; end
        else if CanonKey = 'msys2_subsystem' then begin ResolvedPath := Info.MSYS2Subsystem; end
        else if CanonKey = 'gcc' then begin if Info.GCCFound then ResolvedPath := Info.GCCPath; end
        else if CanonKey = 'clang' then begin if Info.ClangFound then ResolvedPath := Info.ClangPath; end
        else if CanonKey = 'zig' then begin if Info.ZigFound then ResolvedPath := Info.ZigPath; end
        else if CanonKey = 'docker' then begin if Info.DockerFound then ResolvedPath := Info.DockerPath; end
        else if CanonKey = 'vcpkg' then begin if Info.VcpkgFound then ResolvedPath := Info.VcpkgPath; end;

        if ValStr = '' then
        begin
          if ResolvedPath <> '' then
            WriteLn(Format('  %-28s = %-36s [auto -> %s]', ['toolchain.' + CanonKey, '<auto>', ResolvedPath]))
          else
            WriteLn(Format('  %-28s = %-36s [auto: not found]', ['toolchain.' + CanonKey, '<auto>']));
        end
        else
        begin
          if ResolvedPath <> '' then
            WriteLn(Format('  %-28s = %-36s %s -> %s', ['toolchain.' + CanonKey, ValStr, FormatSourceTag(SrcStr), ResolvedPath]))
          else
            WriteLn(Format('  %-28s = %-36s %s', ['toolchain.' + CanonKey, ValStr, FormatSourceTag(SrcStr)]));
        end;
      end;
      Exit(0);
    end
    else if SubCmd = 'get' then
    begin
      if KeyArg = '' then
      begin
        WriteLn(ErrOutput, 'Error: Missing configuration key. Usage: delsafec config get <key>');
        Exit(1);
      end;
      if SameText(KeyArg, 'channel') then
      begin
        WriteLn(ReadGlobalChannelSetting(ChanSrc));
        Exit(0);
      end;
      if not NormalizeToolchainKey(KeyArg, CanonKey) then
      begin
        WriteLn(ErrOutput, Format('Error: Unknown configuration key "%s". Run "delsafec config --help" for valid keys.', [KeyArg]));
        Exit(1);
      end;
      Cfg := LoadEffectiveToolchainConfig;
      ValStr := GetToolchainKeyValue(Cfg, CanonKey, SrcStr);
      if ValStr = '' then
        WriteLn('<auto>')
      else
        WriteLn(ValStr);
      Exit(0);
    end
    else if SubCmd = 'set' then
    begin
      if (KeyArg = '') or (ValArg = '') then
      begin
        WriteLn(ErrOutput, 'Error: Missing key or value. Usage: delsafec config set <key> <value> [--project]');
        Exit(1);
      end;
      if SameText(KeyArg, 'channel') then
      begin
        if ProjectMode then
        begin
          WriteLn(ErrOutput, 'Error: "channel" is a global setting (~/.delsafe/config.json) and does not support --project.');
          Exit(1);
        end;
        if not SetGlobalChannelSetting(ValArg, ErrMsg) then
        begin
          WriteLn(ErrOutput, 'Error: ', ErrMsg);
          Exit(1);
        end;
        WriteLn(Format('[OK] Set channel = %s in %s', [LowerCase(Trim(ValArg)), GetDelSafeConfigFilePath]));
        Exit(0);
      end;

      if not NormalizeToolchainKey(KeyArg, CanonKey) then
      begin
        WriteLn(ErrOutput, Format('Error: Unknown configuration key "%s". Run "delsafec config --help" for valid keys.', [KeyArg]));
        Exit(1);
      end;

      if ProjectMode then
      begin
        TargetFile := FindNearestProjectManifest;
        if TargetFile = '' then
        begin
          WriteLn(ErrOutput, 'Error: --project specified, but no delsafe.json was found in current or parent directories.');
          Exit(1);
        end;
        BaseDir := ExtractFileDir(ExpandFileName(TargetFile));
      end
      else
      begin
        TargetFile := GetDelSafeConfigFilePath;
        BaseDir := '';
      end;

      if CanonKey = 'msys2_subsystem' then
      begin
        SubNorm := LowerCase(Trim(ValArg));
        if (not ForceMode) and (SubNorm <> 'ucrt64') and (SubNorm <> 'mingw64') and
           (SubNorm <> 'clang64') and (SubNorm <> 'mingw32') then
        begin
          WriteLn(ErrOutput, Format('Error: Invalid msys2_subsystem "%s". Expected: ucrt64, mingw64, clang64, or mingw32 (or pass --force).', [ValArg]));
          Exit(1);
        end;
        if not SetToolchainConfigKey(TargetFile, CanonKey, SubNorm, ErrMsg) then
        begin
          WriteLn(ErrOutput, 'Error: ', ErrMsg);
          Exit(1);
        end;
        WriteLn(Format('[OK] Set toolchain.%s = %s in %s', [CanonKey, SubNorm, TargetFile]));
        Exit(0);
      end;

      ExpandedVal := ExpandConfigPathValue(ValArg, BaseDir);
      if (not ValidateConfiguredPathKey(CanonKey, ExpandedVal, ResolvedBin, DetectedVer, ErrMsg)) and (not ForceMode) then
      begin
        WriteLn(ErrOutput, 'Error: ', ErrMsg);
        WriteLn(ErrOutput, '       Pass --force to save the value without validation.');
        Exit(1);
      end;

      if not SetToolchainConfigKey(TargetFile, CanonKey, Trim(ValArg), ErrMsg) then
      begin
        WriteLn(ErrOutput, 'Error: ', ErrMsg);
        Exit(1);
      end;

      WriteLn(Format('[OK] Set toolchain.%s = "%s" in %s', [CanonKey, Trim(ValArg), TargetFile]));
      if ResolvedBin <> '' then
        WriteLn(Format('     Resolved: %s (%s)', [ResolvedBin, DetectedVer]))
      else if ForceMode then
        WriteLn('     Note: Saved with --force without verified executable.');
      Exit(0);
    end
    else if SubCmd = 'unset' then
    begin
      if KeyArg = '' then
      begin
        WriteLn(ErrOutput, 'Error: Missing configuration key. Usage: delsafec config unset <key> [--project]');
        Exit(1);
      end;
      if SameText(KeyArg, 'channel') then
      begin
        if ProjectMode then
        begin
          WriteLn(ErrOutput, 'Error: "channel" is a global setting and does not support --project.');
          Exit(1);
        end;
        if not SetGlobalChannelSetting('stable', ErrMsg) then
        begin
          WriteLn(ErrOutput, 'Error: ', ErrMsg);
          Exit(1);
        end;
        WriteLn('[OK] Reset channel to default ("stable").');
        Exit(0);
      end;
      if not NormalizeToolchainKey(KeyArg, CanonKey) then
      begin
        WriteLn(ErrOutput, Format('Error: Unknown configuration key "%s". Run "delsafec config --help" for valid keys.', [KeyArg]));
        Exit(1);
      end;
      if ProjectMode then
      begin
        TargetFile := FindNearestProjectManifest;
        if TargetFile = '' then
        begin
          WriteLn(ErrOutput, 'Error: --project specified, but no delsafe.json was found in current or parent directories.');
          Exit(1);
        end;
      end
      else
        TargetFile := GetDelSafeConfigFilePath;

      if not UnsetToolchainConfigKey(TargetFile, CanonKey, ErrMsg) then
      begin
        WriteLn(ErrOutput, 'Error: ', ErrMsg);
        Exit(1);
      end;
      WriteLn(Format('[OK] Unset toolchain.%s in %s (will use fallback / auto-detect).', [CanonKey, TargetFile]));
      Exit(0);
    end
    else
    begin
      WriteLn(ErrOutput, Format('Error: Unknown config subcommand "%s".', [Positional[0]]));
      PrintConfigHelp;
      Exit(1);
    end;
  finally
    Positional.Free;
  end;
end;

function CompileWithFPC(const PascalSource, OutExe: string; var OutputLog: string; ReleaseMode: Boolean = False;
                        UnitPaths: TStrings = nil; LibDirs: TStrings = nil; const UnitOutputDir: string = '';
                        CompileUnitOnly: Boolean = False; DebugMode: Boolean = False;
                        IncludePaths: TStrings = nil;
                        const TargetOS: string = ''; const TargetArch: string = ''): Boolean;
var
  Info: TToolchainInfo;
  Params, ExtraFlags, CleanTOS, CleanTArch, FpcOS, FpcArch: string;
  Code, I: Integer;
begin
  Info := DetectToolchain;
  if not Info.FPCFound then
  begin
    OutputLog := 'Free Pascal Compiler (fpc) not found on the system.';
    Exit(False);
  end;

  ExtraFlags := '';
  CleanTOS := LowerCase(Trim(TargetOS));
  CleanTArch := LowerCase(Trim(TargetArch));
  if (CleanTOS <> '') and (CleanTOS <> GetHostOSName) then
  begin
    if CleanTOS = 'windows' then FpcOS := 'win64'
    else if CleanTOS = 'macos' then FpcOS := 'darwin'
    else FpcOS := CleanTOS;
    ExtraFlags := ExtraFlags + ' -T' + FpcOS;
  end;
  if (CleanTArch <> '') and (CleanTArch <> GetHostArchName) then
  begin
    if CleanTArch = 'arm64' then FpcArch := 'aarch64'
    else FpcArch := CleanTArch;
    ExtraFlags := ExtraFlags + ' -P' + FpcArch;
  end;
  if Assigned(UnitPaths) then
  begin
    for I := 0 to UnitPaths.Count - 1 do
      if Trim(UnitPaths[I]) <> '' then
        ExtraFlags := ExtraFlags + Format(' -Fu"%s"', [Trim(UnitPaths[I])]);
  end;

  if Assigned(IncludePaths) then
  begin
    for I := 0 to IncludePaths.Count - 1 do
      if Trim(IncludePaths[I]) <> '' then
        ExtraFlags := ExtraFlags + Format(' -Fi"%s"', [Trim(IncludePaths[I])]);
  end;

  if Assigned(LibDirs) then
  begin
    for I := 0 to LibDirs.Count - 1 do
      if Trim(LibDirs[I]) <> '' then
        ExtraFlags := ExtraFlags + Format(' -Fl"%s"', [Trim(LibDirs[I])]);
  end;

  if Trim(UnitOutputDir) <> '' then
  begin
    ForceDirectories(Trim(UnitOutputDir));
    ExtraFlags := ExtraFlags + Format(' -FU"%s"', [Trim(UnitOutputDir)]);
  end;

  if ExtractFileDir(OutExe) <> '' then
    ForceDirectories(ExtractFileDir(OutExe));

  if CompileUnitOnly then
  begin
    if DebugMode and ReleaseMode then
      Params := Format('-O2 -gw -gl -Cn%s "%s"', [ExtraFlags, PascalSource])
    else if DebugMode then
      Params := Format('-O- -gw -gl -Cn%s "%s"', [ExtraFlags, PascalSource])
    else if ReleaseMode then
      Params := Format('-O3 -XX -Xs -Cn%s "%s"', [ExtraFlags, PascalSource])
    else
      Params := Format('-O2 -Cn%s "%s"', [ExtraFlags, PascalSource]);
    Code := RunCommandCapture(Info.FPCPath, Params, '', OutputLog);
    Result := (Code = 0);
  end
  else
  begin
    if DebugMode and ReleaseMode then
      Params := Format('-O2 -gw -gl -FE"%s" -o"%s"%s "%s"', [ExtractFileDir(OutExe), ExtractFileName(OutExe), ExtraFlags, PascalSource])
    else if DebugMode then
      Params := Format('-O- -gw -gl -FE"%s" -o"%s"%s "%s"', [ExtractFileDir(OutExe), ExtractFileName(OutExe), ExtraFlags, PascalSource])
    else if ReleaseMode then
      Params := Format('-O3 -XX -Xs -FE"%s" -o"%s"%s "%s"', [ExtractFileDir(OutExe), ExtractFileName(OutExe), ExtraFlags, PascalSource])
    else
      Params := Format('-O2 -FE"%s" -o"%s"%s "%s"', [ExtractFileDir(OutExe), ExtractFileName(OutExe), ExtraFlags, PascalSource]);

    Code := RunCommandCapture(Info.FPCPath, Params, '', OutputLog);
    Result := (Code = 0) and FileExists(OutExe);
  end;
end;

var
  SanProbeCacheKeys: array of string;
  SanProbeCacheFlags: array of string;
  SanProbeCacheNotes: array of string;
  SanProbeCacheOk: array of Boolean;

function HasSanitizerFlags(Flags: TStrings): Boolean;
var
  I: Integer;
begin
  Result := False;
  if not Assigned(Flags) then Exit;
  for I := 0 to Flags.Count - 1 do
    if Pos('-fsanitize=', LowerCase(Trim(Flags[I]))) > 0 then
      Exit(True);
end;

procedure AppendSpaceFlags(Dest: TStrings; const FlagsStr: string);
var
  Tokens: TStringList;
  I: Integer;
begin
  if not Assigned(Dest) then Exit;
  Tokens := TStringList.Create;
  try
    SplitCmdParams(FlagsStr, Tokens);
    for I := 0 to Tokens.Count - 1 do
      if (Tokens[I] <> '') and (Dest.IndexOf(Tokens[I]) < 0) then
        Dest.Add(Tokens[I]);
  finally
    Tokens.Free;
  end;
end;

function ProbeCompileTempC(const CompilerExe, ExtraPathDir, CCode, FlagsStr: string; out OutLog: string): Boolean;
var
  TmpSrc, TmpExe, Params: string;
  SL: TStringList;
  Code: Integer;
begin
  Result := False;
  OutLog := '';
  if CompilerExe = '' then Exit;
  TmpSrc := IncludeTrailingPathDelimiter(GetTempDir(False)) + 'delsafe_probe_' + IntToStr(Random(999999)) + '.c';
  TmpExe := ChangeFileExt(TmpSrc, {$IFDEF MSWINDOWS}'.exe'{$ELSE}'.out'{$ENDIF});
  SL := TStringList.Create;
  try
    SL.Text := CCode;
    SL.SaveToFile(TmpSrc);
    Params := Format('%s "%s" -o "%s"', [FlagsStr, TmpSrc, TmpExe]);
    Code := RunCommandCapture(CompilerExe, Params, ExtraPathDir, OutLog);
    Result := (Code = 0) and FileExists(TmpExe);
  finally
    SL.Free;
    if FileExists(TmpSrc) then SysUtils.DeleteFile(TmpSrc);
    if FileExists(TmpExe) then SysUtils.DeleteFile(TmpExe);
  end;
end;

function ProbeSanitizerFlags(const CompilerType, SanitizeMode: string; const Info: TToolchainInfo;
                             OutFlags: TStrings; out NoteOrErr: string): Boolean;
var
  CompNorm, ModeNorm, CacheKey, CompilerExe, CandFlags, TrapFlags, ProbeLog: string;
  I: Integer;
  Ok: Boolean;
begin
  NoteOrErr := '';
  CompNorm := LowerCase(Trim(CompilerType));
  if CompNorm <> 'clang' then CompNorm := 'gcc';
  ModeNorm := LowerCase(Trim(SanitizeMode));
  if (ModeNorm = 'asan') then ModeNorm := 'address'
  else if (ModeNorm = 'ubsan') then ModeNorm := 'undefined'
  else if (ModeNorm = 'tsan') then ModeNorm := 'thread'
  else if (ModeNorm = 'address,undefined') or (ModeNorm = 'undefined,address') then ModeNorm := 'all';

  if (ModeNorm <> 'address') and (ModeNorm <> 'undefined') and (ModeNorm <> 'thread') and (ModeNorm <> 'all') then
  begin
    NoteOrErr := Format('Invalid sanitizer mode "%s". Expected: address, undefined, thread, or all.', [SanitizeMode]);
    Exit(False);
  end;

  CacheKey := CompNorm + '|' + ModeNorm;
  for I := 0 to Length(SanProbeCacheKeys) - 1 do
  begin
    if SanProbeCacheKeys[I] = CacheKey then
    begin
      NoteOrErr := SanProbeCacheNotes[I];
      if SanProbeCacheOk[I] then
        AppendSpaceFlags(OutFlags, SanProbeCacheFlags[I]);
      Exit(SanProbeCacheOk[I]);
    end;
  end;

  if CompNorm = 'clang' then
    CompilerExe := Info.ClangPath
  else
    CompilerExe := Info.GCCPath;

  if CompilerExe = '' then
  begin
    NoteOrErr := Format('C compiler "%s" was not found on PATH for --sanitize=%s.', [CompNorm, ModeNorm]);
    Exit(False);
  end;

  if ModeNorm = 'address' then
    CandFlags := '-fsanitize=address -fno-omit-frame-pointer -g'
  else if ModeNorm = 'undefined' then
    CandFlags := '-fsanitize=undefined -fno-omit-frame-pointer -g'
  else if ModeNorm = 'thread' then
    CandFlags := '-fsanitize=thread -fno-omit-frame-pointer -g'
  else
    CandFlags := '-fsanitize=address,undefined -fno-omit-frame-pointer -g';

  Ok := ProbeCompileTempC(CompilerExe, Info.MSYS2BinDir,
    'int main(void) { volatile int x = 1; return x - 1; }', CandFlags, ProbeLog);

  if (not Ok) and (ModeNorm = 'undefined') then
  begin
    {$IFDEF MSWINDOWS}
    if CompNorm = 'clang' then
      TrapFlags := '-fsanitize=undefined -fsanitize-trap=undefined -fno-omit-frame-pointer -g'
    else
      TrapFlags := '-fsanitize=undefined -fsanitize-undefined-trap-on-error -fno-omit-frame-pointer -g';
    if ProbeCompileTempC(CompilerExe, Info.MSYS2BinDir,
         'int main(void) { volatile int x = 1; return x - 1; }', TrapFlags, ProbeLog) then
    begin
      CandFlags := TrapFlags;
      Ok := True;
      NoteOrErr := 'Windows MinGW lacks libubsan runtime; using trap-mode UBSan';
    end;
    {$ENDIF}
  end;

  if not Ok then
  begin
    {$IFDEF MSWINDOWS}
    NoteOrErr := Format('Host compiler "%s" does not support --sanitize=%s (%s). On Windows MinGW use --sanitize=undefined (trap-mode UBSan), or run --sanitize=all on Linux/macOS.', [CompNorm, ModeNorm, Trim(ProbeLog)]);
    {$ELSE}
    NoteOrErr := Format('Host compiler "%s" failed sanitizer probe for --sanitize=%s: %s', [CompNorm, ModeNorm, Trim(ProbeLog)]);
    {$ENDIF}
  end;

  I := Length(SanProbeCacheKeys);
  SetLength(SanProbeCacheKeys, I + 1);
  SetLength(SanProbeCacheFlags, I + 1);
  SetLength(SanProbeCacheNotes, I + 1);
  SetLength(SanProbeCacheOk, I + 1);
  SanProbeCacheKeys[I] := CacheKey;
  if Ok then SanProbeCacheFlags[I] := CandFlags else SanProbeCacheFlags[I] := '';
  SanProbeCacheNotes[I] := NoteOrErr;
  SanProbeCacheOk[I] := Ok;

  if Ok then
    AppendSpaceFlags(OutFlags, CandFlags);
  Result := Ok;
end;

function ProbeLibFuzzerSupport(const Info: TToolchainInfo; out ErrMsg: string): Boolean;
var
  ProbeLog: string;
begin
  ErrMsg := '';
  if not Info.ClangFound then
  begin
    ErrMsg := 'Clang is required for libFuzzer fuzzing (use --replay to run corpus replay with UBSan).';
    Exit(False);
  end;
  Result := ProbeCompileTempC(Info.ClangPath, Info.MSYS2BinDir,
    '#include <stddef.h>' + LineEnding +
    '#include <stdint.h>' + LineEnding +
    'int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size) { (void)data; (void)size; return 0; }',
    '-O1 -g -fno-omit-frame-pointer -fsanitize=fuzzer,address,undefined', ProbeLog);
  if not Result then
    ErrMsg := 'Host Clang does not include libFuzzer runtime (-fsanitize=fuzzer). Pass --replay for deterministic corpus replay under sanitizers, or run live fuzzing on Linux/macOS.' + LineEnding + 'Probe details: ' + Trim(ProbeLog);
end;

function FormatCLibFlags(Libs: TStrings): string;
var
  I: Integer;
  Item, Ext: string;
begin
  Result := '';
  if not Assigned(Libs) then Exit;
  for I := 0 to Libs.Count - 1 do
  begin
    Item := Trim(Libs[I]);
    if Item = '' then Continue;
    Ext := LowerCase(ExtractFileExt(Item));
    if (Ext = '.a') or (Ext = '.lib') then
      Result := Result + Format(' "%s"', [Item])
    else
      Result := Result + Format(' -l%s', [Item]);
  end;
end;

function CompileWithGCC(const CSource, OutExe: string; var OutputLog: string; ReleaseMode: Boolean = False;
                        IncludePaths: TStrings = nil; ExtraCSources: TStrings = nil;
                        LibDirs: TStrings = nil; Libs: TStrings = nil; ExtraCFlags: TStrings = nil;
                        DebugMode: Boolean = False): Boolean;
var
  Info: TToolchainInfo;
  Params, ExtraIncludes, ExtraSources, ExtraLibs, ExtraFlags, SharedFlag: string;
  Code, I: Integer;
begin
  Info := DetectToolchain;
  if not Info.GCCFound then
  begin
    OutputLog := 'C Compiler (GCC) not found on the system.';
    Exit(False);
  end;

  SharedFlag := '';
  if (LowerCase(ExtractFileExt(OutExe)) = '.dll') or
     (LowerCase(ExtractFileExt(OutExe)) = '.so') or
     (LowerCase(ExtractFileExt(OutExe)) = '.dylib') then
    SharedFlag := ' -shared -fPIC';

  ExtraIncludes := '';
  if Assigned(IncludePaths) then
  begin
    for I := 0 to IncludePaths.Count - 1 do
      if Trim(IncludePaths[I]) <> '' then
        ExtraIncludes := ExtraIncludes + Format(' -I"%s"', [Trim(IncludePaths[I])]);
  end;

  ExtraFlags := '';
  if Assigned(ExtraCFlags) then
  begin
    for I := 0 to ExtraCFlags.Count - 1 do
      if Trim(ExtraCFlags[I]) <> '' then
        ExtraFlags := ExtraFlags + ' ' + Trim(ExtraCFlags[I]);
  end;

  ExtraSources := '';
  if Assigned(ExtraCSources) then
  begin
    for I := 0 to ExtraCSources.Count - 1 do
      if Trim(ExtraCSources[I]) <> '' then
        ExtraSources := ExtraSources + Format(' "%s"', [Trim(ExtraCSources[I])]);
  end;

  ExtraLibs := '';
  if Assigned(LibDirs) then
  begin
    for I := 0 to LibDirs.Count - 1 do
      if Trim(LibDirs[I]) <> '' then
        ExtraLibs := ExtraLibs + Format(' -L"%s"', [Trim(LibDirs[I])]);
  end;

  ExtraLibs := ExtraLibs + FormatCLibFlags(Libs);

  if HasSanitizerFlags(ExtraCFlags) then
  begin
    if DebugMode and (Pos(' -g', ' ' + ExtraFlags) = 0) then
      ExtraFlags := ' -g' + ExtraFlags;
    {$IFDEF MSWINDOWS}
    Params := Format('-O1%s%s%s "%s"%s -o "%s"%s -lws2_32 -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ELSE}
    Params := Format('-O1%s%s%s "%s"%s -o "%s"%s -pthread -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ENDIF}
  end
  else if DebugMode and ReleaseMode then
  begin
    {$IFDEF MSWINDOWS}
    Params := Format('-O2 -g%s%s%s "%s"%s -o "%s"%s -lws2_32 -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ELSE}
    Params := Format('-O2 -g%s%s%s "%s"%s -o "%s"%s -pthread -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ENDIF}
  end
  else if DebugMode then
  begin
    {$IFDEF MSWINDOWS}
    Params := Format('-O0 -g%s%s%s "%s"%s -o "%s"%s -lws2_32 -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ELSE}
    Params := Format('-O0 -g%s%s%s "%s"%s -o "%s"%s -pthread -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ENDIF}
  end
  else if ReleaseMode then
  begin
    {$IFDEF MSWINDOWS}
    Params := Format('-O3 -flto -s%s%s%s "%s"%s -o "%s"%s -lws2_32 -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ELSE}
    Params := Format('-O3 -flto -s%s%s%s "%s"%s -o "%s"%s -pthread -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ENDIF}
  end
  else
  begin
    {$IFDEF MSWINDOWS}
    Params := Format('-O2%s%s%s "%s"%s -o "%s"%s -lws2_32 -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ELSE}
    Params := Format('-O2%s%s%s "%s"%s -o "%s"%s -pthread -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ENDIF}
  end;
  Code := RunCommandCapture(Info.GCCPath, Params, Info.MSYS2BinDir, OutputLog);
  Result := (Code = 0) and FileExists(OutExe);
end;

function CompileWithClang(const CSource, OutExe: string; var OutputLog: string; ReleaseMode: Boolean = False;
                          IncludePaths: TStrings = nil; ExtraCSources: TStrings = nil;
                          LibDirs: TStrings = nil; Libs: TStrings = nil; ExtraCFlags: TStrings = nil;
                          DebugMode: Boolean = False): Boolean;
var
  Info: TToolchainInfo;
  Params, ExtraIncludes, ExtraSources, ExtraLibs, ExtraFlags, SharedFlag: string;
  Code, I: Integer;
begin
  Info := DetectToolchain;
  if not Info.ClangFound then
  begin
    OutputLog := 'Clang compiler not found on the system.';
    Exit(False);
  end;

  SharedFlag := '';
  if (LowerCase(ExtractFileExt(OutExe)) = '.dll') or
     (LowerCase(ExtractFileExt(OutExe)) = '.so') or
     (LowerCase(ExtractFileExt(OutExe)) = '.dylib') then
    SharedFlag := ' -shared -fPIC';

  if ExtractFileDir(OutExe) <> '' then
    ForceDirectories(ExtractFileDir(OutExe));

  ExtraIncludes := '';
  if Assigned(IncludePaths) then
  begin
    for I := 0 to IncludePaths.Count - 1 do
      if Trim(IncludePaths[I]) <> '' then
        ExtraIncludes := ExtraIncludes + Format(' -I"%s"', [Trim(IncludePaths[I])]);
  end;

  ExtraFlags := '';
  if Assigned(ExtraCFlags) then
  begin
    for I := 0 to ExtraCFlags.Count - 1 do
      if Trim(ExtraCFlags[I]) <> '' then
        ExtraFlags := ExtraFlags + ' ' + Trim(ExtraCFlags[I]);
  end;

  ExtraSources := '';
  if Assigned(ExtraCSources) then
  begin
    for I := 0 to ExtraCSources.Count - 1 do
      if Trim(ExtraCSources[I]) <> '' then
        ExtraSources := ExtraSources + Format(' "%s"', [Trim(ExtraCSources[I])]);
  end;

  ExtraLibs := '';
  if Assigned(LibDirs) then
  begin
    for I := 0 to LibDirs.Count - 1 do
      if Trim(LibDirs[I]) <> '' then
        ExtraLibs := ExtraLibs + Format(' -L"%s"', [Trim(LibDirs[I])]);
  end;

  ExtraLibs := ExtraLibs + FormatCLibFlags(Libs);

  if HasSanitizerFlags(ExtraCFlags) then
  begin
    if DebugMode and (Pos(' -g', ' ' + ExtraFlags) = 0) then
      ExtraFlags := ' -g' + ExtraFlags;
    {$IFDEF MSWINDOWS}
    Params := Format('-O1%s%s%s "%s"%s -o "%s"%s -lws2_32 -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ELSE}
    Params := Format('-O1%s%s%s "%s"%s -o "%s"%s -pthread -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ENDIF}
  end
  else if DebugMode and ReleaseMode then
  begin
    {$IFDEF MSWINDOWS}
    Params := Format('-O2 -g%s%s%s "%s"%s -o "%s"%s -lws2_32 -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ELSE}
    Params := Format('-O2 -g%s%s%s "%s"%s -o "%s"%s -pthread -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ENDIF}
  end
  else if DebugMode then
  begin
    {$IFDEF MSWINDOWS}
    Params := Format('-O0 -g%s%s%s "%s"%s -o "%s"%s -lws2_32 -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ELSE}
    Params := Format('-O0 -g%s%s%s "%s"%s -o "%s"%s -pthread -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ENDIF}
  end
  else if ReleaseMode then
  begin
    {$IFDEF MSWINDOWS}
    Params := Format('-O3 -flto -s%s%s%s "%s"%s -o "%s"%s -lws2_32 -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ELSE}
    Params := Format('-O3 -flto -s%s%s%s "%s"%s -o "%s"%s -pthread -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ENDIF}
  end
  else
  begin
    {$IFDEF MSWINDOWS}
    Params := Format('-O2%s%s%s "%s"%s -o "%s"%s -lws2_32 -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ELSE}
    Params := Format('-O2%s%s%s "%s"%s -o "%s"%s -pthread -lm', [SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs]);
    {$ENDIF}
  end;
  Code := RunCommandCapture(Info.ClangPath, Params, Info.MSYS2BinDir, OutputLog);
  Result := (Code = 0) and FileExists(OutExe);
end;

function CompileWithC(const CompilerType: string; const CSource, OutExe: string; var OutputLog: string; ReleaseMode: Boolean = False;
                      IncludePaths: TStrings = nil; ExtraCSources: TStrings = nil;
                      LibDirs: TStrings = nil; Libs: TStrings = nil; ExtraCFlags: TStrings = nil): Boolean;
begin
  if SameText(CompilerType, 'clang') then
    Result := CompileWithClang(CSource, OutExe, OutputLog, ReleaseMode, IncludePaths, ExtraCSources, LibDirs, Libs, ExtraCFlags)
  else
    Result := CompileWithGCC(CSource, OutExe, OutputLog, ReleaseMode, IncludePaths, ExtraCSources, LibDirs, Libs, ExtraCFlags);
end;

function FindCommonWorkRoot(const PathA, PathB: string): string;
var
  DirA, DirB, Cur: string;
begin
  DirA := ExcludeTrailingPathDelimiter(ExtractFileDir(ExpandFileName(PathA)));
  DirB := ExcludeTrailingPathDelimiter(ExtractFileDir(ExpandFileName(PathB)));
  if (DirA = '') then Exit(DirB);
  if (DirB = '') then Exit(DirA);
  Cur := DirA;
  while Cur <> '' do
  begin
    if (SameText(Cur, DirB)) or
       (Pos(LowerCase(IncludeTrailingPathDelimiter(Cur)), LowerCase(IncludeTrailingPathDelimiter(DirB))) = 1) then
      Exit(Cur);
    if ExtractFileDir(Cur) = Cur then Break;
    Cur := ExtractFileDir(Cur);
  end;
  Result := DirA;
end;

function ToContainerWorkPath(const WorkRoot, HostPath: string): string;
var
  ExpRoot, ExpPath, Rel: string;
begin
  ExpRoot := IncludeTrailingPathDelimiter(ExpandFileName(WorkRoot));
  ExpPath := ExpandFileName(HostPath);
  if Pos(LowerCase(ExpRoot), LowerCase(ExpPath)) = 1 then
  begin
    Rel := Copy(ExpPath, Length(ExpRoot) + 1, Length(ExpPath));
    Result := '/work/' + StringReplace(Rel, '\', '/', [rfReplaceAll]);
  end
  else
    Result := StringReplace(ExpPath, '\', '/', [rfReplaceAll]);
end;

function CompileWithCrossC(const Spec: TCrossTargetSpec; const CSource, OutExe: string;
                           var OutputLog: string; ReleaseMode: Boolean = False;
                           IncludePaths: TStrings = nil; ExtraCSources: TStrings = nil;
                           LibDirs: TStrings = nil; Libs: TStrings = nil;
                           ExtraCFlags: TStrings = nil; DebugMode: Boolean = False;
                           Freestanding: Boolean = False): Boolean;
var
  Info: TToolchainInfo;
  ChosenTool, Ext, SharedFlag, OptFlags, ExtraIncludes, ExtraFlags, ExtraSources, ExtraLibs: string;
  OSLibs, StaticStr, SysrootStr, LldStr, Params, WorkRoot, PlatformStr, ImageStr, InnerCmd: string;
  Code, I: Integer;
  ObjectOnly: Boolean;
begin
  Result := False;
  OutputLog := '';
  Info := DetectToolchain;

  if ExtractFileDir(OutExe) <> '' then
    ForceDirectories(ExtractFileDir(OutExe));

  Ext := LowerCase(ExtractFileExt(OutExe));
  ObjectOnly := Freestanding or (Ext = '.o') or (Ext = '.obj');

  ChosenTool := LowerCase(Trim(Spec.CrossTool));
  if (ChosenTool = '') or (ChosenTool = 'auto') then
  begin
    if Info.ZigFound then
      ChosenTool := 'zig'
    else if Info.ClangFound and (ObjectOnly or (Spec.Sysroot <> '') or (not Spec.IsForeign)) then
      ChosenTool := 'clang'
    else if Info.DockerFound and (Spec.OS = 'linux') then
      ChosenTool := 'docker'
    else if Info.ClangFound then
      ChosenTool := 'clang'
    else
    begin
      OutputLog := Format(
        'No cross-compilation toolchain available for target "%s".' + LineEnding +
        'Install one of the following options:' + LineEnding +
        '  1. Zig C cross-compiler (recommended, zero sysroot): winget install zig.zig' + LineEnding +
        '  2. Clang + lld with a Linux sysroot: pass --sysroot=<path> (or use --freestanding for ELF .o)' + LineEnding +
        '  3. Docker Desktop / Podman (--cross-tool=docker)',
        [Spec.Triple]);
      Exit(False);
    end;
  end;

  SharedFlag := '';
  if (not ObjectOnly) and ((Ext = '.dll') or (Ext = '.so') or (Ext = '.dylib')) then
    SharedFlag := ' -shared -fPIC';

  ExtraIncludes := '';
  if Assigned(IncludePaths) then
    for I := 0 to IncludePaths.Count - 1 do
      if Trim(IncludePaths[I]) <> '' then
        ExtraIncludes := ExtraIncludes + Format(' -I"%s"', [Trim(IncludePaths[I])]);

  ExtraFlags := '';
  if Assigned(ExtraCFlags) then
    for I := 0 to ExtraCFlags.Count - 1 do
      if Trim(ExtraCFlags[I]) <> '' then
        ExtraFlags := ExtraFlags + ' ' + Trim(ExtraCFlags[I]);

  ExtraSources := '';
  if Assigned(ExtraCSources) then
    for I := 0 to ExtraCSources.Count - 1 do
      if Trim(ExtraCSources[I]) <> '' then
        ExtraSources := ExtraSources + Format(' "%s"', [Trim(ExtraCSources[I])]);

  ExtraLibs := '';
  if not ObjectOnly then
  begin
    if Assigned(LibDirs) then
      for I := 0 to LibDirs.Count - 1 do
        if Trim(LibDirs[I]) <> '' then
          ExtraLibs := ExtraLibs + Format(' -L"%s"', [Trim(LibDirs[I])]);
    ExtraLibs := ExtraLibs + FormatCLibFlags(Libs);
  end;

  if ObjectOnly then
  begin
    if DebugMode then OptFlags := '-O0 -g -ffreestanding -c'
    else if ReleaseMode then OptFlags := '-O3 -ffreestanding -c'
    else OptFlags := '-O2 -ffreestanding -c';
    OSLibs := '';
  end
  else
  begin
    if HasSanitizerFlags(ExtraCFlags) then
    begin
      OptFlags := '-O1';
      if DebugMode and (Pos(' -g', ' ' + ExtraFlags) = 0) then
        OptFlags := OptFlags + ' -g';
    end
    else if DebugMode and ReleaseMode then
      OptFlags := '-O2 -g'
    else if DebugMode then
      OptFlags := '-O0 -g'
    else if ReleaseMode then
      OptFlags := '-O3 -s'
    else
      OptFlags := '-O2';

    if Spec.OS = 'linux' then
      OSLibs := ' -pthread -lm'
    else if Spec.OS = 'windows' then
      OSLibs := ' -lws2_32 -lm'
    else
      OSLibs := ' -lm';
  end;

  StaticStr := '';
  if Spec.StaticLink and (not ObjectOnly) then
    StaticStr := ' -static';

  if ChosenTool = 'zig' then
  begin
    if not Info.ZigFound then
    begin
      OutputLog := 'Zig ("zig") was requested via --cross-tool=zig but was not found on PATH.';
      Exit(False);
    end;
    Params := Format('cc -target %s%s %s%s%s%s "%s"%s -o "%s"%s%s',
      [Spec.ZigTarget, StaticStr, OptFlags, SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs, OSLibs]);
    Code := RunCommandCapture(Info.ZigPath, Params, '', OutputLog);
    Exit((Code = 0) and FileExists(OutExe));
  end;

  if ChosenTool = 'clang' then
  begin
    if not Info.ClangFound then
    begin
      OutputLog := 'Clang was requested via --cross-tool=clang but was not found on the system.';
      Exit(False);
    end;
    if Spec.IsForeign and (not ObjectOnly) and (Spec.Sysroot = '') then
    begin
      OutputLog := Format(
        'Cannot link hosted binary for foreign target "%s" with Clang alone without a target sysroot.' + LineEnding +
        'Options:' + LineEnding +
        '  - Install zig and use "--cross-tool=zig" (or default "auto"): winget install zig.zig' + LineEnding +
        '  - Provide a target sysroot via "--sysroot=<path>"' + LineEnding +
        '  - Use container cross-compilation via "--cross-tool=docker"' + LineEnding +
        '  - Pass "--freestanding" to emit a relocatable ELF object (.o) via Clang + LLD.',
        [Spec.Triple]);
      Exit(False);
    end;
    SysrootStr := '';
    if Spec.Sysroot <> '' then
      SysrootStr := Format(' --sysroot="%s"', [Spec.Sysroot]);
    LldStr := '';
    if Info.LLDFound and (not ObjectOnly) then
      LldStr := ' -fuse-ld=lld';
    Params := Format('--target=%s%s%s%s %s%s%s%s "%s"%s -o "%s"%s%s',
      [Spec.Triple, SysrootStr, LldStr, StaticStr, OptFlags, SharedFlag, ExtraIncludes, ExtraFlags, CSource, ExtraSources, OutExe, ExtraLibs, OSLibs]);
    Code := RunCommandCapture(Info.ClangPath, Params, Info.MSYS2BinDir, OutputLog);
    Exit((Code = 0) and FileExists(OutExe));
  end;

  if ChosenTool = 'docker' then
  begin
    if not Info.DockerFound then
    begin
      OutputLog := 'Docker/Podman was requested via --cross-tool=docker but was not found on PATH.';
      Exit(False);
    end;
    if Spec.OS <> 'linux' then
    begin
      OutputLog := Format('Docker cross-compilation supports Linux targets (got OS="%s").', [Spec.OS]);
      Exit(False);
    end;
    if Spec.Arch = 'aarch64' then PlatformStr := 'linux/arm64' else PlatformStr := 'linux/amd64';
    ImageStr := Spec.DockerImage;
    if ImageStr = '' then
    begin
      if Spec.Libc = 'musl' then ImageStr := 'alpine:3.20'
      else ImageStr := 'gcc:14';
    end;
    WorkRoot := FindCommonWorkRoot(CSource, OutExe);
    ExtraIncludes := '';
    if Assigned(IncludePaths) then
      for I := 0 to IncludePaths.Count - 1 do
        if Trim(IncludePaths[I]) <> '' then
          ExtraIncludes := ExtraIncludes + Format(' -I"%s"', [ToContainerWorkPath(WorkRoot, Trim(IncludePaths[I]))]);
    ExtraSources := '';
    if Assigned(ExtraCSources) then
      for I := 0 to ExtraCSources.Count - 1 do
        if Trim(ExtraCSources[I]) <> '' then
          ExtraSources := ExtraSources + Format(' "%s"', [ToContainerWorkPath(WorkRoot, Trim(ExtraCSources[I]))]);
    InnerCmd := Format('cc%s %s%s%s%s "%s"%s -o "%s"%s',
      [StaticStr, OptFlags, SharedFlag, ExtraIncludes, ExtraFlags,
       ToContainerWorkPath(WorkRoot, CSource), ExtraSources, ToContainerWorkPath(WorkRoot, OutExe), OSLibs]);
    Params := Format('run --rm --platform %s -v "%s:/work" -w /work %s sh -c ''%s''',
      [PlatformStr, WorkRoot, ImageStr, InnerCmd]);
    Code := RunCommandCapture(Info.DockerPath, Params, '', OutputLog);
    Exit((Code = 0) and FileExists(OutExe));
  end;

  OutputLog := Format('Unknown cross tool "%s".', [ChosenTool]);
end;

function CompileWithClangWasm(const CSource, OutWasm: string; var OutputLog: string; ReleaseMode: Boolean = False): Boolean;
var
  Info: TToolchainInfo;
  Params: string;
  Code: Integer;
begin
  Info := DetectToolchain;
  if not Info.ClangFound then
  begin
    OutputLog := 'Clang compiler not found on the system. Required to compile WebAssembly (wasm32).' + LineEnding +
                 'Install Clang in MSYS2 with: pacman -S mingw-w64-ucrt-x86_64-clang mingw-w64-ucrt-x86_64-lld';
    Exit(False);
  end;

  if ExtractFileDir(OutWasm) <> '' then
    ForceDirectories(ExtractFileDir(OutWasm));

  if ReleaseMode then
    Params := Format('--target=wasm32 -O3 -flto -nostdlib -Wl,--no-entry -Wl,--export-all -o "%s" "%s"', [OutWasm, CSource])
  else
    Params := Format('--target=wasm32 -O2 -nostdlib -Wl,--no-entry -Wl,--export-all -o "%s" "%s"', [OutWasm, CSource]);

  Code := RunCommandCapture(Info.ClangPath, Params, Info.MSYS2BinDir, OutputLog);
  Result := (Code = 0) and FileExists(OutWasm);
end;

function CompileWithPas2JS(const PascalSource, OutJS: string; var OutputLog: string; ReleaseMode: Boolean = False;
                           UnitPaths: TStrings = nil): Boolean;
var
  Info: TToolchainInfo;
  Params, ExtraFlags, Pas2JSRtlSrc, DestRtl: string;
  Code, I: Integer;
  SrcStream, DstStream: TFileStream;
begin
  Info := DetectToolchain;
  if not Info.Pas2JSFound then
  begin
    OutputLog := 'Pas2JS compiler not found on the system. Required to compile to JavaScript.';
    Exit(False);
  end;

  if ExtractFileDir(OutJS) <> '' then
    ForceDirectories(ExtractFileDir(OutJS));

  ExtraFlags := '';
  if Assigned(UnitPaths) then
  begin
    for I := 0 to UnitPaths.Count - 1 do
      if Trim(UnitPaths[I]) <> '' then
        ExtraFlags := ExtraFlags + Format(' -Fu"%s"', [Trim(UnitPaths[I])]);
  end;

  if ReleaseMode then
    Params := Format('-Jc -O1%s -o"%s" "%s"', [ExtraFlags, OutJS, PascalSource])
  else
    Params := Format('-Jc%s -o"%s" "%s"', [ExtraFlags, OutJS, PascalSource]);

  Code := RunCommandCapture(Info.Pas2JSPath, Params, '', OutputLog);
  Result := (Code = 0) and FileExists(OutJS);

  if Result then
  begin
    Pas2JSRtlSrc := ExtractFileDir(ExtractFileDir(Info.Pas2JSPath)) + PathDelim + 'packages' + PathDelim + 'rtl' + PathDelim + 'src' + PathDelim + 'rtl.js';
    if FileExists(Pas2JSRtlSrc) then
    begin
      DestRtl := ExtractFileDir(OutJS);
      if DestRtl <> '' then
        DestRtl := DestRtl + PathDelim + 'rtl.js'
      else
        DestRtl := 'rtl.js';
      if not FileExists(DestRtl) then
      begin
        try
          SrcStream := TFileStream.Create(Pas2JSRtlSrc, fmOpenRead or fmShareDenyNone);
          try
            DstStream := TFileStream.Create(DestRtl, fmCreate);
            try
              DstStream.CopyFrom(SrcStream, SrcStream.Size);
            finally
              DstStream.Free;
            end;
          finally
            SrcStream.Free;
          end;
        except
          // Do not abort if copying rtl.js fails
        end;
      end;
    end;
  end;
end;

function GenerateWasmHtmlWrapper(const WasmFileName, OutHtmlFile: string): Boolean;
var
  Lines: TStringList;
  WasmBase: string;
begin
  Result := False;
  WasmBase := ExtractFileName(WasmFileName);
  Lines := TStringList.Create;
  try
    Lines.Add('<!DOCTYPE html>');
    Lines.Add('<html lang="en">');
    Lines.Add('<head>');
    Lines.Add('  <meta charset="UTF-8">');
    Lines.Add('  <title>DelSafe WebAssembly Runner</title>');
    Lines.Add('  <style>');
    Lines.Add('    body { font-family: monospace; background: #1e1e2e; color: #cdd6f4; padding: 25px; line-height: 1.5; }');
    Lines.Add('    h1 { color: #89b4fa; }');
    Lines.Add('    pre { background: #11111b; padding: 15px; border-radius: 8px; border: 1px solid #313244; color: #a6e3a1; overflow-x: auto; }');
    Lines.Add('  </style>');
    Lines.Add('</head>');
    Lines.Add('<body>');
    Lines.Add('  <h1>DelSafe WebAssembly (Wasm) Runner</h1>');
    Lines.Add('  <p>Wasm Module: <b>' + WasmBase + '</b></p>');
    Lines.Add('  <pre id="output">Initializing WebAssembly...</pre>');
    Lines.Add('  <script>');
    Lines.Add('    const log = (msg) => {');
    Lines.Add('      document.getElementById("output").textContent += "\n" + msg;');
    Lines.Add('      console.log(msg);');
    Lines.Add('    };');
    Lines.Add('    WebAssembly.instantiateStreaming(fetch("' + WasmBase + '"))');
    Lines.Add('      .then(obj => {');
    Lines.Add('        log("[OK] WebAssembly module loaded successfully!");');
    Lines.Add('        const exp = Object.keys(obj.instance.exports);');
    Lines.Add('        log("Available exports: " + exp.join(", "));');
    Lines.Add('        window.delsafeWasm = obj.instance.exports;');
    Lines.Add('        log("Object available in console at: window.delsafeWasm");');
    Lines.Add('      })');
    Lines.Add('      .catch(err => log("[ERROR] Failed to instantiate WebAssembly: " + err));');
    Lines.Add('  </script>');
    Lines.Add('</body>');
    Lines.Add('</html>');
    if ExtractFileDir(OutHtmlFile) <> '' then
      ForceDirectories(ExtractFileDir(OutHtmlFile));
    Lines.SaveToFile(OutHtmlFile);
    Result := True;
  finally
    Lines.Free;
  end;
end;

function GenerateJSHtmlWrapper(const JSFileName, OutHtmlFile: string): Boolean;
var
  Lines: TStringList;
  JSBase: string;
begin
  Result := False;
  JSBase := ExtractFileName(JSFileName);
  Lines := TStringList.Create;
  try
    Lines.Add('<!DOCTYPE html>');
    Lines.Add('<html lang="en">');
    Lines.Add('<head>');
    Lines.Add('  <meta charset="UTF-8">');
    Lines.Add('  <title>DelSafe JavaScript (Pas2JS) Runner</title>');
    Lines.Add('  <style>');
    Lines.Add('    body { font-family: monospace; background: #1e1e2e; color: #cdd6f4; padding: 25px; line-height: 1.5; }');
    Lines.Add('    h1 { color: #a6e3a1; }');
    Lines.Add('    pre { background: #11111b; padding: 15px; border-radius: 8px; border: 1px solid #313244; color: #89b4fa; }');
    Lines.Add('  </style>');
    Lines.Add('</head>');
    Lines.Add('<body>');
    Lines.Add('  <h1>DelSafe JavaScript (Pas2JS) Runner</h1>');
    Lines.Add('  <p>Script: <b>' + JSBase + '</b></p>');
    Lines.Add('  <pre id="output">Initializing JavaScript (Pas2JS)...</pre>');
    Lines.Add('  <script src="rtl.js"></script>');
    Lines.Add('  <script src="' + JSBase + '"></script>');
    Lines.Add('  <script>');
    Lines.Add('    const outElem = document.getElementById("output");');
    Lines.Add('    if (typeof rtl !== ''undefined'') {');
    Lines.Add('      try { rtl.run(); } catch (e) { console.warn("rtl.run warning:", e); }');
    Lines.Add('    }');
    Lines.Add('    if (window.pas) {');
    Lines.Add('      const mods = Object.keys(window.pas);');
    Lines.Add('      outElem.textContent = "[OK] Script loaded successfully!\nModules available in window.pas: " + mods.join(", ");');
    Lines.Add('      console.log("Pas2JS modules available in window.pas:", window.pas);');
    Lines.Add('    } else {');
    Lines.Add('      outElem.textContent = "[OK] Script loaded. Open DevTools (F12) to interact.";');
    Lines.Add('    }');
    Lines.Add('  </script>');
    Lines.Add('</body>');
    Lines.Add('</html>');
    if ExtractFileDir(OutHtmlFile) <> '' then
      ForceDirectories(ExtractFileDir(OutHtmlFile));
    Lines.SaveToFile(OutHtmlFile);
    Result := True;
  finally
    Lines.Free;
  end;
end;

end.
