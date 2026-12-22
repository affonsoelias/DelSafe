unit uDelSafeRegistry;

{$mode objfpc}{$H+}

// =============================================================================
// uDelSafeRegistry — Ecosystem Registry Search, Publishing & Supply Audit
// -----------------------------------------------------------------------------
// Purpose:        Queries delsafe-ecosystem, computes SHA-256 directory hashes,
//                 audits TLS/lock integrity (`pkg audit`), and publishes packages.
// Inputs/Outputs: Registry index JSON / local package -> verified archive/PR.
// Used by:        delsafec.lpr, uDelSafeProject, uDelSafeUpgrade
// Docs:           docs/compiler-guide/05_TOOLING_ECOSYSTEM.md
// =============================================================================

interface

uses
  SysUtils, Classes, Process, fpjson, jsonparser,
  uDelSafeIncremental, uDelSafeToolchain;

const
  DEFAULT_REGISTRY_INDEX_URL =
    'https://raw.githubusercontent.com/affonsoelias/delsafe-ecosystem/main/registry/index.json';

type
  { Options for automated publishing (delsafec pkg publish) }
  TPublishOptions = record
    RegistryUrl: string;
    DryRun: Boolean;
    LocalMode: Boolean;
    NoVerify: Boolean;
    AllowDirty: Boolean;
    Subdir: string;
    Tag: string;
    EcosystemRepo: string;
    OutEntryFile: string;
  end;

  { Package metadata in the Registry }
  TDelSafePackageInfo = record
    Name: string;
    Version: string;
    Description: string;
    Author: string;
    License: string;
    Entry: string;
    Checksum: string;
    Signature: string;
    GitUrl: string;
    Tag: string;
    Commit: string;
    Subdir: string;
    TarballUrl: string;
    Sha256: string;
    PublishedAt: string;
    Downloads: Integer;
  end;

{ SemVer (Semantic Versioning) functions }
function ParseSemVer(const S: string; out Major, Minor, Patch: Integer): Boolean;
function CompareSemVer(const V1, V2: string): Integer;
function IsVersionCompatible(const Requirement, VersionStr: string): Boolean;
function AreVersionRequirementsCompatible(const ReqA, ReqB: string): Boolean;

{ Central Registry operations }
function GetDelSafeHomeDir: string;
function GetRegistryDir: string;
function GetRegistryPackagesDir: string;
function GetRegistryIndexFile: string;
function GetRegistryCacheIndexFile: string;
function GetEffectiveRegistryUrl(const OptRegistry: string): string;
function ComputePackageChecksum(const PkgDir: string): string;
procedure EnsureRegistryInitialized;
function SyncRegistryIndex(const OptRegistry: string; out IndexFilePath, SourceDesc: string): Boolean;

function FetchPackageFromRegistry(const PkgName, VersionReq: string;
  out ExtractedDir, ResolvedVer, ResolvedSourceUrl, ResolvedCommit, ResolvedChecksum: string;
  const OptRegistry: string = ''): Boolean; overload;
function FetchPackageFromRegistry(const PkgName, VersionReq: string;
  out ExtractedDir, ResolvedVer: string): Boolean; overload;

procedure HandlePkgPublish(const Opts: TPublishOptions); overload;
procedure HandlePkgPublish(const OptRegistry: string; DryRun: Boolean); overload;
procedure HandlePkgSearch(const Query, OptRegistry: string);

implementation

uses
  base64, uDelSafeConfig;

{ SemVer functions }

function ParseSemVer(const S: string; out Major, Minor, Patch: Integer): Boolean;
var
  Parts: TStringArray;
  CleanStr: string;
  I: Integer;
begin
  Major := 0;
  Minor := 0;
  Patch := 0;
  Result := False;

  CleanStr := Trim(S);
  if CleanStr = '' then Exit;
  if CleanStr[1] in ['v', 'V', '^', '~'] then
    CleanStr := Copy(CleanStr, 2, Length(CleanStr));

  // Strip pre-release suffixes like -alpha, -beta, +build
  for I := 1 to Length(CleanStr) do
  begin
    if CleanStr[I] in ['-', '+'] then
    begin
      CleanStr := Copy(CleanStr, 1, I - 1);
      Break;
    end;
  end;

  Parts := CleanStr.Split(['.']);
  if Length(Parts) = 0 then Exit;

  if not TryStrToInt(Parts[0], Major) then Exit;
  if Length(Parts) > 1 then
  begin
    if not TryStrToInt(Parts[1], Minor) then Exit;
  end;
  if Length(Parts) > 2 then
  begin
    if not TryStrToInt(Parts[2], Patch) then Exit;
  end;

  Result := True;
end;

function CompareSemVer(const V1, V2: string): Integer;
var
  Maj1, Min1, Pat1: Integer;
  Maj2, Min2, Pat2: Integer;
begin
  ParseSemVer(V1, Maj1, Min1, Pat1);
  ParseSemVer(V2, Maj2, Min2, Pat2);
  if Maj1 <> Maj2 then Exit(Maj1 - Maj2);
  if Min1 <> Min2 then Exit(Min1 - Min2);
  Exit(Pat1 - Pat2);
end;

type
  TSemVerTriple = record
    Major, Minor, Patch: Integer;
  end;

  TSemVerInterval = record
    HasLow: Boolean;
    Low: TSemVerTriple;
    LowInclusive: Boolean;
    HasHigh: Boolean;
    High: TSemVerTriple;
    HighInclusive: Boolean;
  end;

function MakeTriple(Maj, Min, Pat: Integer): TSemVerTriple;
begin
  Result.Major := Maj;
  Result.Minor := Min;
  Result.Patch := Pat;
end;

function CompareTriple(const A, B: TSemVerTriple): Integer;
begin
  if A.Major <> B.Major then Exit(A.Major - B.Major);
  if A.Minor <> B.Minor then Exit(A.Minor - B.Minor);
  Result := A.Patch - B.Patch;
end;

function ParseSemVerIntervalSingle(const RawClause: string; out Iv: TSemVerInterval): Boolean;
var
  S, NumStr: string;
  Maj, Min, Pat: Integer;
begin
  Result := False;
  Iv.HasLow := False;
  Iv.HasHigh := False;
  Iv.LowInclusive := True;
  Iv.HighInclusive := False;
  Iv.Low := MakeTriple(0, 0, 0);
  Iv.High := MakeTriple(0, 0, 0);

  S := Trim(RawClause);
  if (S = '') or (S = '*') or (LowerCase(S) = 'latest') then
    Exit(True);

  if Pos('^', S) = 1 then
  begin
    NumStr := Trim(Copy(S, 2, Length(S)));
    if not ParseSemVer(NumStr, Maj, Min, Pat) then Exit(False);
    Iv.HasLow := True;
    Iv.Low := MakeTriple(Maj, Min, Pat);
    Iv.LowInclusive := True;
    Iv.HasHigh := True;
    Iv.HighInclusive := False;
    if Maj > 0 then
      Iv.High := MakeTriple(Maj + 1, 0, 0)
    else if Min > 0 then
      Iv.High := MakeTriple(0, Min + 1, 0)
    else
      Iv.High := MakeTriple(0, 0, Pat + 1);
    Exit(True);
  end
  else if Pos('~', S) = 1 then
  begin
    NumStr := Trim(Copy(S, 2, Length(S)));
    if not ParseSemVer(NumStr, Maj, Min, Pat) then Exit(False);
    Iv.HasLow := True;
    Iv.Low := MakeTriple(Maj, Min, Pat);
    Iv.LowInclusive := True;
    Iv.HasHigh := True;
    Iv.HighInclusive := False;
    Iv.High := MakeTriple(Maj, Min + 1, 0);
    Exit(True);
  end
  else if Pos('>=', S) = 1 then
  begin
    NumStr := Trim(Copy(S, 3, Length(S)));
    if not ParseSemVer(NumStr, Maj, Min, Pat) then Exit(False);
    Iv.HasLow := True;
    Iv.Low := MakeTriple(Maj, Min, Pat);
    Iv.LowInclusive := True;
    Exit(True);
  end
  else if Pos('<=', S) = 1 then
  begin
    NumStr := Trim(Copy(S, 3, Length(S)));
    if not ParseSemVer(NumStr, Maj, Min, Pat) then Exit(False);
    Iv.HasHigh := True;
    Iv.High := MakeTriple(Maj, Min, Pat);
    Iv.HighInclusive := True;
    Exit(True);
  end
  else if Pos('>', S) = 1 then
  begin
    NumStr := Trim(Copy(S, 2, Length(S)));
    if not ParseSemVer(NumStr, Maj, Min, Pat) then Exit(False);
    Iv.HasLow := True;
    Iv.Low := MakeTriple(Maj, Min, Pat);
    Iv.LowInclusive := False;
    Exit(True);
  end
  else if Pos('<', S) = 1 then
  begin
    NumStr := Trim(Copy(S, 2, Length(S)));
    if not ParseSemVer(NumStr, Maj, Min, Pat) then Exit(False);
    Iv.HasHigh := True;
    Iv.High := MakeTriple(Maj, Min, Pat);
    Iv.HighInclusive := False;
    Exit(True);
  end
  else
  begin
    if Pos('=', S) = 1 then
      NumStr := Trim(Copy(S, 2, Length(S)))
    else
      NumStr := S;
    if not ParseSemVer(NumStr, Maj, Min, Pat) then Exit(False);
    Iv.HasLow := True;
    Iv.Low := MakeTriple(Maj, Min, Pat);
    Iv.LowInclusive := True;
    Iv.HasHigh := True;
    Iv.High := MakeTriple(Maj, Min, Pat);
    Iv.HighInclusive := True;
    Exit(True);
  end;
end;

function IntersectIntervals(const A, B: TSemVerInterval; out OutIv: TSemVerInterval): Boolean;
var
  Cmp: Integer;
begin
  OutIv.HasLow := False;
  OutIv.Low := MakeTriple(0, 0, 0);
  OutIv.LowInclusive := True;
  OutIv.HasHigh := False;
  OutIv.High := MakeTriple(0, 0, 0);
  OutIv.HighInclusive := False;

  if A.HasLow and B.HasLow then
  begin
    Cmp := CompareTriple(A.Low, B.Low);
    OutIv.HasLow := True;
    if Cmp > 0 then
    begin
      OutIv.Low := A.Low;
      OutIv.LowInclusive := A.LowInclusive;
    end
    else if Cmp < 0 then
    begin
      OutIv.Low := B.Low;
      OutIv.LowInclusive := B.LowInclusive;
    end
    else
    begin
      OutIv.Low := A.Low;
      OutIv.LowInclusive := A.LowInclusive and B.LowInclusive;
    end;
  end
  else if A.HasLow then
  begin
    OutIv.HasLow := True;
    OutIv.Low := A.Low;
    OutIv.LowInclusive := A.LowInclusive;
  end
  else if B.HasLow then
  begin
    OutIv.HasLow := True;
    OutIv.Low := B.Low;
    OutIv.LowInclusive := B.LowInclusive;
  end;

  if A.HasHigh and B.HasHigh then
  begin
    Cmp := CompareTriple(A.High, B.High);
    OutIv.HasHigh := True;
    if Cmp < 0 then
    begin
      OutIv.High := A.High;
      OutIv.HighInclusive := A.HighInclusive;
    end
    else if Cmp > 0 then
    begin
      OutIv.High := B.High;
      OutIv.HighInclusive := B.HighInclusive;
    end
    else
    begin
      OutIv.High := A.High;
      OutIv.HighInclusive := A.HighInclusive and B.HighInclusive;
    end;
  end
  else if A.HasHigh then
  begin
    OutIv.HasHigh := True;
    OutIv.High := A.High;
    OutIv.HighInclusive := A.HighInclusive;
  end
  else if B.HasHigh then
  begin
    OutIv.HasHigh := True;
    OutIv.High := B.High;
    OutIv.HighInclusive := B.HighInclusive;
  end;

  if OutIv.HasLow and OutIv.HasHigh then
  begin
    Cmp := CompareTriple(OutIv.Low, OutIv.High);
    if Cmp > 0 then Exit(False);
    if (Cmp = 0) and (not (OutIv.LowInclusive and OutIv.HighInclusive)) then Exit(False);
  end;
  Result := True;
end;

function ParseSemVerInterval(const Requirement: string; out OutIv: TSemVerInterval): Boolean;
var
  Parts: TStringArray;
  ClauseIv, NextIv: TSemVerInterval;
  I: Integer;
  TrimReq: string;
begin
  OutIv.HasLow := False;
  OutIv.Low := MakeTriple(0, 0, 0);
  OutIv.LowInclusive := True;
  OutIv.HasHigh := False;
  OutIv.High := MakeTriple(0, 0, 0);
  OutIv.HighInclusive := False;

  TrimReq := Trim(Requirement);
  if (TrimReq = '') or (TrimReq = '*') or (LowerCase(TrimReq) = 'latest') then
    Exit(True);

  Parts := TrimReq.Split([',']);
  for I := 0 to High(Parts) do
  begin
    if not ParseSemVerIntervalSingle(Parts[I], ClauseIv) then
      Exit(False);
    if not IntersectIntervals(OutIv, ClauseIv, NextIv) then
      Exit(False);
    OutIv := NextIv;
  end;
  Result := True;
end;

function IsVersionCompatible(const Requirement, VersionStr: string): Boolean;
var
  Iv: TSemVerInterval;
  VerMaj, VerMin, VerPat, CmpLow, CmpHigh: Integer;
  V: TSemVerTriple;
  TrimReq, TrimVer: string;
begin
  TrimReq := Trim(Requirement);
  TrimVer := Trim(VersionStr);
  if (TrimReq = '*') or (TrimReq = '') or (LowerCase(TrimReq) = 'latest') then
    Exit(True);

  if not ParseSemVerInterval(TrimReq, Iv) then
    Exit(SameText(TrimReq, TrimVer));

  if not ParseSemVer(TrimVer, VerMaj, VerMin, VerPat) then
    Exit(SameText(TrimReq, TrimVer));

  V := MakeTriple(VerMaj, VerMin, VerPat);
  if Iv.HasLow then
  begin
    CmpLow := CompareTriple(V, Iv.Low);
    if CmpLow < 0 then Exit(False);
    if (CmpLow = 0) and (not Iv.LowInclusive) then Exit(False);
  end;
  if Iv.HasHigh then
  begin
    CmpHigh := CompareTriple(V, Iv.High);
    if CmpHigh > 0 then Exit(False);
    if (CmpHigh = 0) and (not Iv.HighInclusive) then Exit(False);
  end;
  Result := True;
end;

function AreVersionRequirementsCompatible(const ReqA, ReqB: string): Boolean;
var
  IvA, IvB, Combined: TSemVerInterval;
  CleanA, CleanB: string;
begin
  CleanA := Trim(ReqA);
  CleanB := Trim(ReqB);
  if (CleanA = '') or (CleanA = '*') or (LowerCase(CleanA) = 'latest') or
     (CleanB = '') or (CleanB = '*') or (LowerCase(CleanB) = 'latest') then
    Exit(True);

  if ParseSemVerInterval(CleanA, IvA) and ParseSemVerInterval(CleanB, IvB) then
    Result := IntersectIntervals(IvA, IvB, Combined)
  else
    Result := SameText(CleanA, CleanB);
end;

{ Registry directory operations }

function GetDelSafeHomeDir: string;
var
  HomeDir: string;
begin
  {$IFDEF MSWINDOWS}
  HomeDir := SysUtils.GetEnvironmentVariable('USERPROFILE');
  if HomeDir = '' then HomeDir := SysUtils.GetEnvironmentVariable('APPDATA');
  {$ELSE}
  HomeDir := SysUtils.GetEnvironmentVariable('HOME');
  {$ENDIF}
  if HomeDir = '' then HomeDir := GetCurrentDir;
  Result := HomeDir + PathDelim + '.delsafe';
end;

function GetRegistryDir: string;
begin
  Result := GetDelSafeHomeDir + PathDelim + 'registry';
end;

function GetRegistryPackagesDir: string;
begin
  Result := GetRegistryDir + PathDelim + 'packages';
end;

function GetRegistryIndexFile: string;
begin
  Result := GetRegistryDir + PathDelim + 'index.json';
end;

function GetRegistryCacheIndexFile: string;
begin
  Result := GetRegistryDir + PathDelim + 'remote_index_cache.json';
end;

function GetEffectiveRegistryUrl(const OptRegistry: string): string;
var
  Cand: string;
begin
  Cand := Trim(OptRegistry);
  if Cand = '' then
    Cand := Trim(SysUtils.GetEnvironmentVariable('DELSAFE_REGISTRY_URL'));
  if Cand = '' then
    Exit(DEFAULT_REGISTRY_INDEX_URL);
  if DirectoryExists(Cand) and FileExists(IncludeTrailingPathDelimiter(Cand) + 'index.json') then
    Exit(IncludeTrailingPathDelimiter(Cand) + 'index.json');
  Result := Cand;
end;

function FileUrlToLocalPathReg(const Url: string): string;
var
  P: string;
begin
  Result := '';
  P := Trim(Url);
  if Pos('file://', LowerCase(P)) = 1 then
  begin
    P := Copy(P, 8, Length(P));
    if Pos('localhost/', LowerCase(P)) = 1 then
      P := Copy(P, 10, Length(P))
    else if (Length(P) > 2) and (P[1] = '/') and (P[3] = ':') then
      P := Copy(P, 2, Length(P));
    P := StringReplace(P, '%20', ' ', [rfReplaceAll]);
    {$IFDEF MSWINDOWS}
    P := StringReplace(P, '/', '\', [rfReplaceAll]);
    {$ENDIF}
    Exit(P);
  end;
  Result := P;
end;

function ReadTextFileReg(const FilePath: string): string;
var
  FS: TFileStream;
  SS: TStringStream;
begin
  Result := '';
  FS := TFileStream.Create(FilePath, fmOpenRead or fmShareDenyNone);
  SS := TStringStream.Create('');
  try
    SS.CopyFrom(FS, FS.Size);
    Result := SS.DataString;
  finally
    SS.Free;
    FS.Free;
  end;
end;

procedure WriteTextFileReg(const FilePath, TextContent: string);
var
  FS: TFileStream;
  SS: TStringStream;
begin
  if ExtractFileDir(FilePath) <> '' then
    ForceDirectories(ExtractFileDir(FilePath));
  FS := TFileStream.Create(FilePath, fmCreate);
  SS := TStringStream.Create(TextContent);
  try
    FS.CopyFrom(SS, SS.Size);
  finally
    SS.Free;
    FS.Free;
  end;
end;

function ValidateRegistryIndexJson(const JsonText: string): Boolean;
var
  J: TJSONData;
  Obj: TJSONObject;
  Pkgs: TJSONData;
begin
  Result := False;
  if Trim(JsonText) = '' then Exit;
  try
    J := GetJSON(JsonText);
    try
      if J is TJSONObject then
      begin
        Obj := TJSONObject(J);
        Pkgs := Obj.Find('packages');
        Result := Assigned(Pkgs) and (Pkgs is TJSONArray);
      end;
    finally
      J.Free;
    end;
  except
    Result := False;
  end;
end;

function DownloadUrlToFileReg(const Url, DstFile: string; out ErrMsg: string): Boolean;
var
  LocalSrc, CurlExe, OutLog: string;
  FS, FD: TFileStream;
  Code: Integer;
begin
  Result := False;
  ErrMsg := '';
  if ExtractFileDir(DstFile) <> '' then
    ForceDirectories(ExtractFileDir(DstFile));

  if (Pos('file://', LowerCase(Url)) = 1) or FileExists(Url) then
  begin
    LocalSrc := FileUrlToLocalPathReg(Url);
    if not FileExists(LocalSrc) then
    begin
      ErrMsg := 'Local registry resource not found: ' + LocalSrc;
      Exit(False);
    end;
    FS := TFileStream.Create(LocalSrc, fmOpenRead or fmShareDenyNone);
    FD := TFileStream.Create(DstFile, fmCreate);
    try
      FD.CopyFrom(FS, FS.Size);
      Exit(True);
    finally
      FD.Free;
      FS.Free;
    end;
  end;

  CurlExe := {$IFDEF MSWINDOWS}'curl.exe'{$ELSE}'curl'{$ENDIF};
  Code := RunCommandCapture(CurlExe, '-fsSL --connect-timeout 8 --max-time 30 "' + Url + '" -o "' + DstFile + '"', '', OutLog);
  if (Code = 0) and FileExists(DstFile) then
    Exit(True);
  ErrMsg := Trim(OutLog);
  if ErrMsg = '' then ErrMsg := Format('curl exited with code %d', [Code]);
end;

function SyncRegistryIndex(const OptRegistry: string; out IndexFilePath, SourceDesc: string): Boolean;
var
  EffUrl, CacheFile, TmpFile, ErrMsg, JsonText: string;
begin
  EnsureRegistryInitialized;
  CacheFile := GetRegistryCacheIndexFile;
  EffUrl := GetEffectiveRegistryUrl(OptRegistry);

  if SameText(EffUrl, 'local') then
  begin
    IndexFilePath := GetRegistryIndexFile;
    SourceDesc := 'Local registry (' + IndexFilePath + ')';
    Exit(True);
  end;

  TmpFile := CacheFile + '.tmp';
  if FileExists(TmpFile) then DeleteFile(TmpFile);

  if DownloadUrlToFileReg(EffUrl, TmpFile, ErrMsg) then
  begin
    JsonText := ReadTextFileReg(TmpFile);
    if ValidateRegistryIndexJson(JsonText) then
    begin
      WriteTextFileReg(CacheFile, JsonText);
      DeleteFile(TmpFile);
      IndexFilePath := CacheFile;
      SourceDesc := EffUrl;
      Exit(True);
    end
    else
      ErrMsg := 'Invalid registry index JSON schema (expected object with "packages" array).';
    if FileExists(TmpFile) then DeleteFile(TmpFile);
  end;

  // Offline / unreachable fallback to previously synced remote cache, then local index
  if FileExists(CacheFile) and ValidateRegistryIndexJson(ReadTextFileReg(CacheFile)) then
  begin
    WriteLn(Format('Warning: Could not reach remote registry "%s" (%s). Using cached index.', [EffUrl, ErrMsg]));
    IndexFilePath := CacheFile;
    SourceDesc := CacheFile + ' (offline cache)';
    Exit(True);
  end;

  WriteLn(Format('Warning: Could not sync remote registry "%s" (%s). Using local registry index.', [EffUrl, ErrMsg]));
  IndexFilePath := GetRegistryIndexFile;
  SourceDesc := IndexFilePath + ' (local fallback)';
  Result := FileExists(IndexFilePath);
end;

procedure CopyDirRecursive(const SrcDir, DstDir: string);
var
  SR: TSearchRec;
  SrcItem, DstItem: string;
  SrcStream, DstStream: TFileStream;
begin
  if not DirectoryExists(DstDir) then
    ForceDirectories(DstDir);

  if FindFirst(SrcDir + PathDelim + '*', faAnyFile, SR) = 0 then
  begin
    try
      repeat
        if (SR.Name = '.') or (SR.Name = '..') or (SR.Name = '.git') or
           (SR.Name = 'bin') or (SR.Name = 'build') or (SR.Name = 'generated') or
           (SR.Name = '.delsafe') then
          Continue;

        SrcItem := SrcDir + PathDelim + SR.Name;
        DstItem := DstDir + PathDelim + SR.Name;

        if (SR.Attr and faDirectory) <> 0 then
          CopyDirRecursive(SrcItem, DstItem)
        else
        begin
          SrcStream := TFileStream.Create(SrcItem, fmOpenRead or fmShareDenyWrite);
          DstStream := TFileStream.Create(DstItem, fmCreate);
          try
            DstStream.CopyFrom(SrcStream, SrcStream.Size);
          finally
            DstStream.Free;
            SrcStream.Free;
          end;
        end;
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
  end;
end;

function CompareChecksumEntriesOrdinal(List: TStringList; Index1, Index2: Integer): Integer;
var
  S1, S2: string;
  P1, P2, I, MinLen: Integer;
begin
  S1 := List[Index1];
  S2 := List[Index2];
  P1 := Pos(#9, S1);
  if P1 > 0 then S1 := Copy(S1, 1, P1 - 1);
  P2 := Pos(#9, S2);
  if P2 > 0 then S2 := Copy(S2, 1, P2 - 1);
  MinLen := Length(S1);
  if Length(S2) < MinLen then MinLen := Length(S2);
  for I := 1 to MinLen do
    if S1[I] <> S2[I] then
      Exit(Ord(S1[I]) - Ord(S2[I]));
  Result := Length(S1) - Length(S2);
end;

{ Canonical LF-normalized SHA-256 for text files so package checksums match across Windows CRLF and POSIX LF }
function SHA256FileCanonical(const FilePath: string): string;
var
  FS: TFileStream;
  RawBytesStr, NormStr: RawByteString;
  SizeBytes, I, OutLen: SizeInt;
  HasNull: Boolean;
begin
  if not FileExists(FilePath) then
    Exit('');
  FS := TFileStream.Create(FilePath, fmOpenRead or fmShareDenyWrite);
  try
    SizeBytes := FS.Size;
    SetLength(RawBytesStr, SizeBytes);
    if SizeBytes > 0 then
      FS.ReadBuffer(RawBytesStr[1], SizeBytes);
  finally
    FS.Free;
  end;

  HasNull := False;
  for I := 1 to SizeBytes do
  begin
    if RawBytesStr[I] = #0 then
    begin
      HasNull := True;
      Break;
    end;
  end;

  if HasNull then
    Exit(LowerCase(SHA256String(RawBytesStr)));

  SetLength(NormStr, SizeBytes);
  OutLen := 0;
  for I := 1 to SizeBytes do
  begin
    if (RawBytesStr[I] = #13) and (I < SizeBytes) and (RawBytesStr[I + 1] = #10) then
      Continue;
    Inc(OutLen);
    NormStr[OutLen] := RawBytesStr[I];
  end;
  SetLength(NormStr, OutLen);
  Result := LowerCase(SHA256String(NormStr));
end;

function ComputePackageChecksum(const PkgDir: string): string;
var
  FilesList: TStringList;
  I, SepPos: Integer;
  BaseRoot, CombinedHashes, RelPath, FullPath, Entry: string;

  procedure Scan(const Dir: string);
  var
    SR: TSearchRec;
    Item, NormRel: string;
  begin
    if FindFirst(Dir + PathDelim + '*', faAnyFile, SR) = 0 then
    begin
      try
        repeat
          if (SR.Name <> '.') and (SR.Name <> '..') and (SR.Name <> '.git') and
             (SR.Name <> 'bin') and (SR.Name <> 'build') and (SR.Name <> 'generated') and
             (SR.Name <> '.delsafe') then
          begin
            Item := Dir + PathDelim + SR.Name;
            if (SR.Attr and faDirectory) <> 0 then
              Scan(Item)
            else
            begin
              NormRel := StringReplace(ExtractRelativePath(BaseRoot, Item), '\', '/', [rfReplaceAll]);
              FilesList.Add(NormRel + #9 + Item);
            end;
          end;
        until FindNext(SR) <> 0;
      finally
        FindClose(SR);
      end;
    end;
  end;

begin
  BaseRoot := IncludeTrailingPathDelimiter(ExpandFileName(PkgDir));
  FilesList := TStringList.Create;
  try
    Scan(ExcludeTrailingPathDelimiter(BaseRoot));
    FilesList.CustomSort(@CompareChecksumEntriesOrdinal);
    CombinedHashes := '';
    for I := 0 to FilesList.Count - 1 do
    begin
      Entry := FilesList[I];
      SepPos := Pos(#9, Entry);
      if SepPos > 0 then
      begin
        RelPath := Copy(Entry, 1, SepPos - 1);
        FullPath := Copy(Entry, SepPos + 1, Length(Entry));
        CombinedHashes := CombinedHashes + RelPath + ':' + LowerCase(SHA256FileCanonical(FullPath)) + ';';
      end;
    end;
    Result := LowerCase(SHA256String(CombinedHashes));
  finally
    FilesList.Free;
  end;
end;

procedure EnsureRegistryInitialized;
var
  IdxFile: string;
begin
  ForceDirectories(GetRegistryPackagesDir);
  IdxFile := GetRegistryIndexFile;
  if not FileExists(IdxFile) then
  begin
    WriteTextFileReg(IdxFile,
      '{' + LineEnding +
      '  "schema_version": "1.0",' + LineEnding +
      '  "updated_at": "2026-12-06T00:00:00Z",' + LineEnding +
      '  "packages": []' + LineEnding +
      '}' + LineEnding
    );
  end;
end;

function IsSafeRelativeSubdir(const Subdir: string): Boolean; forward;

function RunExeArgsInDir(const ExePath: string; const Args: array of string;
                         const WorkDir: string; out OutText: string): Integer;
var
  Proc: TProcess;
  Buf: array[0..2047] of Byte;
  BytesRead: LongInt;
  SS: TStringStream;
  I: Integer;
begin
  Result := -1;
  OutText := '';
  Proc := TProcess.Create(nil);
  SS := TStringStream.Create('');
  try
    Proc.Executable := ExePath;
    for I := Low(Args) to High(Args) do
      Proc.Parameters.Add(Args[I]);
    if Trim(WorkDir) <> '' then
      Proc.CurrentDirectory := WorkDir;
    Proc.Options := [poUsePipes, poStderrToOutPut];
    Proc.ShowWindow := swoNone;
    try
      Proc.Execute;
      while Proc.Running or (Proc.Output.NumBytesAvailable > 0) do
      begin
        if Proc.Output.NumBytesAvailable > 0 then
        begin
          BytesRead := Proc.Output.Read(Buf[0], SizeOf(Buf));
          if BytesRead > 0 then SS.WriteBuffer(Buf[0], BytesRead);
        end
        else
          Sleep(10);
      end;
      Result := Proc.ExitStatus;
      OutText := Trim(SS.DataString);
    except
      on E: Exception do
      begin
        Result := -1;
        OutText := E.Message;
      end;
    end;
  finally
    SS.Free;
    Proc.Free;
  end;
end;

function HasDirTestFiles(const TestsDir: string): Boolean;
var
  SR: TSearchRec;
  Item: string;
begin
  Result := False;
  if not DirectoryExists(TestsDir) then Exit;
  if SysUtils.FindFirst(IncludeTrailingPathDelimiter(TestsDir) + '*', faAnyFile, SR) = 0 then
  begin
    try
      repeat
        if (SR.Name = '.') or (SR.Name = '..') then Continue;
        Item := IncludeTrailingPathDelimiter(TestsDir) + SR.Name;
        if (SR.Attr and faDirectory) <> 0 then
        begin
          if HasDirTestFiles(Item) then Exit(True);
        end
        else if Copy(LowerCase(SR.Name), Length(SR.Name) - 9, 10) = '_test.dels' then
          Exit(True);
      until SysUtils.FindNext(SR) <> 0;
    finally
      SysUtils.FindClose(SR);
    end;
  end;
end;

function FindGhCliExecutable: string;
var
  EnvGh, DummyOut: string;
  Cands: array of string;
  C: string;
begin
  Result := '';
  EnvGh := Trim(SysUtils.GetEnvironmentVariable('GH_EXE'));
  if (EnvGh <> '') and FileExists(EnvGh) then
    Exit(ExpandFileName(EnvGh));
  {$IFDEF MSWINDOWS}
  SetLength(Cands, 3);
  Cands[0] := 'gh.exe';
  Cands[1] := 'C:\Program Files\GitHub CLI\gh.exe';
  Cands[2] := 'C:\Program Files (x86)\GitHub CLI\gh.exe';
  {$ELSE}
  SetLength(Cands, 3);
  Cands[0] := 'gh';
  Cands[1] := '/usr/bin/gh';
  Cands[2] := '/usr/local/bin/gh';
  {$ENDIF}
  for C in Cands do
  begin
    if (C = 'gh.exe') or (C = 'gh') or FileExists(C) then
      if RunExeArgsInDir(C, ['--version'], '', DummyOut) = 0 then
        Exit(C);
  end;
end;

function ParseLsRemoteTagCommit(const LsRemoteOut, TagName: string): string;
var
  Lines: TStringList;
  I, TabPos: Integer;
  Line, Sha, RefName, PeelRef, DirectRef: string;
begin
  Result := '';
  DirectRef := 'refs/tags/' + TagName;
  PeelRef := DirectRef + '^{}';
  Lines := TStringList.Create;
  try
    Lines.Text := LsRemoteOut;
    for I := 0 to Lines.Count - 1 do
    begin
      Line := Trim(Lines[I]);
      TabPos := Pos(#9, Line);
      if TabPos <= 1 then TabPos := Pos(' ', Line);
      if TabPos > 1 then
      begin
        Sha := Trim(Copy(Line, 1, TabPos - 1));
        RefName := Trim(Copy(Line, TabPos + 1, Length(Line)));
        if RefName = PeelRef then Exit(Sha);
        if (RefName = DirectRef) and (Result = '') then Result := Sha;
      end;
    end;
  finally
    Lines.Free;
  end;
end;

function InsertPackageEntryIntoIndexFile(const IndexFilePath, PkgName, PkgVer: string;
                                          NewPkgObj: TJSONObject): Boolean;
var
  JsonText: string;
  JSON, PkgData: TJSONData;
  IdxObj: TJSONObject;
  PackagesArr: TJSONArray;
  I: Integer;
  CloneObj: TJSONObject;
begin
  Result := False;
  if not FileExists(IndexFilePath) then
    raise Exception.Create('Registry index file not found: ' + IndexFilePath);
  JsonText := ReadTextFileReg(IndexFilePath);
  JSON := GetJSON(JsonText);
  try
    if not (JSON is TJSONObject) then
      raise Exception.Create('Invalid registry index JSON: ' + IndexFilePath);
    IdxObj := TJSONObject(JSON);
    PkgData := IdxObj.Find('packages');
    if (PkgData <> nil) and (PkgData is TJSONArray) then
      PackagesArr := TJSONArray(PkgData)
    else
    begin
      PackagesArr := TJSONArray.Create;
      IdxObj.Add('packages', PackagesArr);
    end;

    for I := 0 to PackagesArr.Count - 1 do
    begin
      if (PackagesArr.Items[I] is TJSONObject) and
         (LowerCase(TJSONObject(PackagesArr.Items[I]).Get('name', '')) = PkgName) and
         (TJSONObject(PackagesArr.Items[I]).Get('version', '') = PkgVer) then
        raise Exception.CreateFmt('Version "%s" of package "%s" is already published in the Registry. Bump the SemVer version before publishing.',
          [PkgVer, PkgName]);
    end;

    CloneObj := TJSONObject(NewPkgObj.Clone);
    PackagesArr.Add(CloneObj);
    if Assigned(IdxObj.Find('updated_at')) then
      IdxObj.Delete('updated_at');
    IdxObj.Add('updated_at', FormatDateTime('yyyy"-"mm"-"dd"T"hh":"nn":"ss"Z"', Now));
    WriteTextFileReg(IndexFilePath, IdxObj.FormatJSON);
    Result := True;
  finally
    JSON.Free;
  end;
end;

function SubmitRemotePublishViaGhOrGit(const GhExe, EcoRepo, LocalEcoRepo, PkgName, PkgVer: string;
                                       NewPkgObj: TJSONObject; out PrUrl: string): Boolean;
var
  WorkRoot, CloneUrl, BranchName, EcoIdxFile, OutLog, TitleStr, BodyStr: string;
  Code: Integer;
  IsLocalEco: Boolean;
begin
  Result := False;
  PrUrl := '';
  BranchName := 'publish/' + PkgName + '-' + PkgVer;
  IsLocalEco := Trim(LocalEcoRepo) <> '';
  if IsLocalEco then
    CloneUrl := Trim(LocalEcoRepo)
  else
    CloneUrl := 'https://github.com/' + EcoRepo + '.git';

  WorkRoot := GetDelSafeHomeDir + PathDelim + 'cache' + PathDelim + 'publish_pr' + PathDelim + PkgName + '-' + PkgVer;
  if DirectoryExists(WorkRoot) then
  begin
    // Remove previous workdir cleanly using helper declared below or git overwrite
    Code := RunExeArgsInDir('cmd', ['/c', 'rmdir', '/s', '/q', WorkRoot], '', OutLog);
    {$IFNDEF MSWINDOWS}
    Code := RunExeArgsInDir('rm', ['-rf', WorkRoot], '', OutLog);
    {$ENDIF}
  end;
  ForceDirectories(ExtractFileDir(WorkRoot));

  Code := RunExeArgsInDir('git', ['clone', '--depth', '1', CloneUrl, WorkRoot], '', OutLog);
  if Code <> 0 then
    raise Exception.CreateFmt('Failed to clone ecosystem repository "%s": %s', [CloneUrl, OutLog]);

  Code := RunExeArgsInDir('git', ['-C', WorkRoot, 'checkout', '-B', BranchName], '', OutLog);
  if Code <> 0 then
    raise Exception.CreateFmt('Failed to create publish branch "%s": %s', [BranchName, OutLog]);

  EcoIdxFile := WorkRoot + PathDelim + 'registry' + PathDelim + 'index.json';
  InsertPackageEntryIntoIndexFile(EcoIdxFile, PkgName, PkgVer, NewPkgObj);

  RunExeArgsInDir('git', ['-C', WorkRoot, 'config', 'user.email', 'delsafec-bot@delsafe-lang.org'], '', OutLog);
  RunExeArgsInDir('git', ['-C', WorkRoot, 'config', 'user.name', 'DelSafe Publisher'], '', OutLog);
  Code := RunExeArgsInDir('git', ['-C', WorkRoot, 'add', 'registry/index.json'], '', OutLog);
  if Code <> 0 then
    raise Exception.CreateFmt('Failed to stage registry/index.json: %s', [OutLog]);
  Code := RunExeArgsInDir('git', ['-C', WorkRoot, 'commit', '-m', Format('publish(%s): add %s@%s', [PkgName, PkgName, PkgVer])], '', OutLog);
  if Code <> 0 then
    raise Exception.CreateFmt('Failed to commit registry update: %s', [OutLog]);

  if IsLocalEco then
  begin
    Code := RunExeArgsInDir('git', ['-C', WorkRoot, 'push', '-u', 'origin', BranchName, '--force'], '', OutLog);
    if Code <> 0 then
      raise Exception.CreateFmt('Failed to push publish branch to "%s": %s', [CloneUrl, OutLog]);
  end
  else
  begin
    Code := RunExeArgsInDir(GhExe, ['repo', 'fork', EcoRepo, '--remote=false', '--clone=false'], WorkRoot, OutLog);
    Code := RunExeArgsInDir('git', ['-C', WorkRoot, 'push', '-u', 'origin', BranchName, '--force'], '', OutLog);
    if Code <> 0 then
      raise Exception.CreateFmt('Failed to push branch "%s" for PR creation: %s', [BranchName, OutLog]);
  end;

  TitleStr := Format('publish(%s): add %s@%s', [PkgName, PkgName, PkgVer]);
  BodyStr := Format('Automated registry submission via `delsafec pkg publish`.' + LineEnding + LineEnding +
                    '- Package: `%s`' + LineEnding +
                    '- Version: `%s`' + LineEnding +
                    '- Checksum: `%s`',
                    [PkgName, PkgVer, NewPkgObj.Get('checksum', '')]);

  Code := RunExeArgsInDir(GhExe, [
    'pr', 'create',
    '--repo', EcoRepo,
    '--head', BranchName,
    '--title', TitleStr,
    '--body', BodyStr
  ], WorkRoot, OutLog);
  if Code <> 0 then
    raise Exception.CreateFmt('Failed to create Pull Request via gh CLI: %s', [OutLog]);

  PrUrl := Trim(OutLog);
  Result := True;
end;

function SubmitRemotePublishViaToken(const Token, EcoRepo, PkgName, PkgVer: string;
                                     NewPkgObj: TJSONObject; out PrUrl: string): Boolean;
var
  CurlExe, ApiBase, AuthHdr, OutLog, RespText, DefBranch, BaseSha, IndexSha, B64Content: string;
  BranchName, RefBodyFile, PutBodyFile, PrBodyFile, CurIdxJson, RawIdxText: string;
  JSON, TreeData: TJSONData;
  Obj, PutObj, PrObj, RefObj: TJSONObject;
  TmpDir, LocalIdxCopy: string;
  Code: Integer;
begin
  Result := False;
  PrUrl := '';
  CurlExe := {$IFDEF MSWINDOWS}'curl.exe'{$ELSE}'curl'{$ENDIF};
  ApiBase := 'https://api.github.com/repos/' + EcoRepo;
  AuthHdr := 'Authorization: Bearer ' + Token;
  BranchName := 'publish/' + PkgName + '-' + PkgVer;
  TmpDir := GetDelSafeHomeDir + PathDelim + 'cache' + PathDelim + 'publish_api' + PathDelim + PkgName + '-' + PkgVer;
  ForceDirectories(TmpDir);

  // 1. Query repo default branch
  Code := RunExeArgsInDir(CurlExe, ['-fsSL', '-H', AuthHdr, '-H', 'Accept: application/vnd.github+json', ApiBase], '', RespText);
  if Code <> 0 then
    raise Exception.CreateFmt('GitHub API request to "%s" failed: %s', [ApiBase, RespText]);
  JSON := GetJSON(RespText);
  try
    if not (JSON is TJSONObject) then raise Exception.Create('Unexpected GitHub repo API response.');
    DefBranch := TJSONObject(JSON).Get('default_branch', 'main');
  finally
    JSON.Free;
  end;

  // 2. Get base ref SHA
  Code := RunExeArgsInDir(CurlExe, ['-fsSL', '-H', AuthHdr, '-H', 'Accept: application/vnd.github+json', ApiBase + '/git/ref/heads/' + DefBranch], '', RespText);
  if Code <> 0 then
    raise Exception.CreateFmt('Failed to resolve Git ref for "%s": %s', [DefBranch, RespText]);
  JSON := GetJSON(RespText);
  try
    TreeData := TJSONObject(JSON).Find('object');
    if not (TreeData is TJSONObject) then raise Exception.Create('Invalid GitHub ref object.');
    BaseSha := TJSONObject(TreeData).Get('sha', '');
  finally
    JSON.Free;
  end;

  // 3. Create branch refs/heads/<BranchName>
  RefBodyFile := TmpDir + PathDelim + 'ref.json';
  RefObj := TJSONObject.Create;
  try
    RefObj.Add('ref', 'refs/heads/' + BranchName);
    RefObj.Add('sha', BaseSha);
    WriteTextFileReg(RefBodyFile, RefObj.FormatJSON);
  finally
    RefObj.Free;
  end;
  RunExeArgsInDir(CurlExe, ['-fsSL', '-X', 'POST', '-H', AuthHdr, '-H', 'Accept: application/vnd.github+json',
                            '-H', 'Content-Type: application/json', '--data-binary', '@' + RefBodyFile, ApiBase + '/git/refs'], '', OutLog);

  // 4. Fetch registry/index.json blob SHA & content
  Code := RunExeArgsInDir(CurlExe, ['-fsSL', '-H', AuthHdr, '-H', 'Accept: application/vnd.github+json',
                                    ApiBase + '/contents/registry/index.json?ref=' + DefBranch], '', RespText);
  if Code <> 0 then
    raise Exception.CreateFmt('Failed to fetch remote registry/index.json: %s', [RespText]);
  JSON := GetJSON(RespText);
  try
    Obj := TJSONObject(JSON);
    IndexSha := Obj.Get('sha', '');
    CurIdxJson := DecodeStringBase64(StringReplace(Obj.Get('content', ''), #10, '', [rfReplaceAll]));
  finally
    JSON.Free;
  end;

  LocalIdxCopy := TmpDir + PathDelim + 'index.json';
  WriteTextFileReg(LocalIdxCopy, CurIdxJson);
  InsertPackageEntryIntoIndexFile(LocalIdxCopy, PkgName, PkgVer, NewPkgObj);
  RawIdxText := ReadTextFileReg(LocalIdxCopy);
  B64Content := EncodeStringBase64(RawIdxText);

  // 5. Commit updated registry/index.json via Contents API
  PutBodyFile := TmpDir + PathDelim + 'put.json';
  PutObj := TJSONObject.Create;
  try
    PutObj.Add('message', Format('publish(%s): add %s@%s', [PkgName, PkgName, PkgVer]));
    PutObj.Add('content', B64Content);
    PutObj.Add('sha', IndexSha);
    PutObj.Add('branch', BranchName);
    WriteTextFileReg(PutBodyFile, PutObj.FormatJSON);
  finally
    PutObj.Free;
  end;
  Code := RunExeArgsInDir(CurlExe, ['-fsSL', '-X', 'PUT', '-H', AuthHdr, '-H', 'Accept: application/vnd.github+json',
                                    '-H', 'Content-Type: application/json', '--data-binary', '@' + PutBodyFile,
                                    ApiBase + '/contents/registry/index.json'], '', OutLog);
  if Code <> 0 then
    raise Exception.CreateFmt('Failed to commit registry/index.json via GitHub API: %s', [OutLog]);

  // 6. Open Pull Request
  PrBodyFile := TmpDir + PathDelim + 'pr.json';
  PrObj := TJSONObject.Create;
  try
    PrObj.Add('title', Format('publish(%s): add %s@%s', [PkgName, PkgName, PkgVer]));
    PrObj.Add('head', BranchName);
    PrObj.Add('base', DefBranch);
    PrObj.Add('body', Format('Automated submission via `delsafec pkg publish`.' + LineEnding + '- Checksum: `%s`',
                             [NewPkgObj.Get('checksum', '')]));
    WriteTextFileReg(PrBodyFile, PrObj.FormatJSON);
  finally
    PrObj.Free;
  end;
  Code := RunExeArgsInDir(CurlExe, ['-fsSL', '-X', 'POST', '-H', AuthHdr, '-H', 'Accept: application/vnd.github+json',
                                    '-H', 'Content-Type: application/json', '--data-binary', '@' + PrBodyFile,
                                    ApiBase + '/pulls'], '', RespText);
  if Code <> 0 then
    raise Exception.CreateFmt('Failed to open Pull Request via GitHub API: %s', [RespText]);

  JSON := GetJSON(RespText);
  try
    if JSON is TJSONObject then
      PrUrl := TJSONObject(JSON).Get('html_url', '');
  finally
    JSON.Free;
  end;
  Result := True;
end;

procedure HandlePkgPublish(const Opts: TPublishOptions);
var
  CurDir, ConfigFile, JsonStr, SelfExe, OutLog: string;
  ManifestJson, IndexJson, PkgData: TJSONData;
  Obj, IdxObj, NewPkgObj: TJSONObject;
  PackagesArr: TJSONArray;
  PkgName, PkgVer, PkgDesc, PkgAuthor, PkgLicense, PkgEntry, PkgRepo, LowEntrySrc, FullEntryPath: string;
  Checksum, Signature, TargetVerDir, TargetIdxFile, SrcDesc, EntryBackupPath, EffectiveTag: string;
  RemoteTagCommit, LocalHeadCommit, EcoRepo, LocalEcoRepo, GhExe, RegToken, PrUrl: string;
  Major, Minor, Patch, I, Code: Integer;
  IdxFileForDup: string;
begin
  EnsureRegistryInitialized;

  CurDir := ExcludeTrailingPathDelimiter(ExpandFileName(GetCurrentDir));
  ConfigFile := CurDir + PathDelim + 'delsafe.json';
  if not FileExists(ConfigFile) then
    raise Exception.Create('No "delsafe.json" manifest found in the current directory to publish.');

  JsonStr := ReadTextFileReg(ConfigFile);
  ManifestJson := GetJSON(JsonStr);
  NewPkgObj := nil;
  try
    if not (ManifestJson is TJSONObject) then
      raise Exception.Create('Corrupted or invalid "delsafe.json" manifest.');
    Obj := TJSONObject(ManifestJson);

    PkgName := LowerCase(Trim(Obj.Get('name', '')));
    PkgVer := Trim(Obj.Get('version', ''));
    PkgDesc := Trim(Obj.Get('description', ''));
    PkgAuthor := Trim(Obj.Get('author', 'DelSafe Developer'));
    PkgLicense := Trim(Obj.Get('license', ''));
    PkgEntry := Trim(Obj.Get('entry', 'src/' + PkgName + '.dels'));
    PkgRepo := Trim(Obj.Get('repository', Obj.Get('git', '')));

    // --- 64.1 Pre-Publish Validation Gate ---
    if PkgName = '' then
      raise Exception.Create('Pre-publish validation failed: required field "name" missing in delsafe.json.');
    if PkgVer = '' then
      raise Exception.Create('Pre-publish validation failed: required field "version" missing in delsafe.json.');
    if not ParseSemVer(PkgVer, Major, Minor, Patch) then
      raise Exception.CreateFmt('Pre-publish validation failed: invalid version "%s" (expected SemVer e.g. 1.0.0).', [PkgVer]);
    if PkgDesc = '' then
      raise Exception.Create('Pre-publish validation failed: required field "description" missing in delsafe.json.');
    if PkgLicense = '' then
      raise Exception.Create('Pre-publish validation failed: required field "license" missing in delsafe.json (e.g. "MIT").');
    if (not Opts.LocalMode) and (PkgRepo = '') then
      raise Exception.Create('Pre-publish validation failed: remote publish requires "repository" (Git URL) in delsafe.json (or pass --local).');

    FullEntryPath := ExpandFileName(CurDir + PathDelim + StringReplace(PkgEntry, '/', PathDelim, [rfReplaceAll]));
    if (PkgEntry = '') or (not FileExists(FullEntryPath)) then
      raise Exception.CreateFmt('Pre-publish validation failed: entry file "%s" does not exist.', [PkgEntry]);

    LowEntrySrc := LowerCase(ReadTextFileReg(FullEntryPath));
    if (Pos('interface', LowEntrySrc) = 0) or (Pos('implementation', LowEntrySrc) = 0) then
      raise Exception.CreateFmt('Pre-publish validation failed: library entry "%s" must be a DelSafe Unit (interface ... implementation ...). Use "delsafec new --lib".', [PkgEntry]);

    if not IsSafeRelativeSubdir(Opts.Subdir) then
      raise Exception.CreateFmt('Pre-publish validation failed: invalid --subdir "%s".', [Opts.Subdir]);

    EffectiveTag := Trim(Opts.Tag);
    if EffectiveTag = '' then
    begin
      if Trim(Opts.Subdir) <> '' then
        EffectiveTag := PkgName + '-v' + PkgVer
      else
        EffectiveTag := 'v' + PkgVer;
    end;

    // Clean git tree & pushed tag checks (in remote mode)
    RemoteTagCommit := '';
    LocalHeadCommit := '';
    if not Opts.LocalMode then
    begin
      if not Opts.AllowDirty then
      begin
        if Trim(Opts.Subdir) <> '' then
          Code := RunExeArgsInDir('git', ['-C', CurDir, 'status', '--porcelain', '--', '.'], '', OutLog)
        else
          Code := RunExeArgsInDir('git', ['-C', CurDir, 'status', '--porcelain'], '', OutLog);
        if Code <> 0 then
          raise Exception.CreateFmt('Pre-publish validation failed: "%s" is not a valid Git repository (use --local for offline testing).', [CurDir]);
        if Trim(OutLog) <> '' then
          raise Exception.Create('Pre-publish validation failed: Git working tree has uncommitted changes. Commit or stash before publishing (or pass --allow-dirty).');
      end;

      if not Opts.NoVerify then
      begin
        Code := RunExeArgsInDir('git', ['-C', CurDir, 'ls-remote', '--tags', PkgRepo, 'refs/tags/' + EffectiveTag, 'refs/tags/' + EffectiveTag + '^{}'], '', OutLog);
        if Code <> 0 then
          raise Exception.CreateFmt('Pre-publish validation failed: could not query remote repository "%s": %s', [PkgRepo, OutLog]);
        RemoteTagCommit := ParseLsRemoteTagCommit(OutLog, EffectiveTag);
        if RemoteTagCommit = '' then
          raise Exception.CreateFmt('Pre-publish validation failed: pushed tag "%s" not found on "%s". Run "git tag %s && git push origin %s".', [EffectiveTag, PkgRepo, EffectiveTag, EffectiveTag]);
      end;
    end;

    if RunExeArgsInDir('git', ['-C', CurDir, 'rev-parse', 'HEAD'], '', OutLog) = 0 then
      LocalHeadCommit := Trim(OutLog);

    if not Opts.NoVerify then
    begin
      SelfExe := GetCompilerExecutablePath;
      WriteLn(Format('[GATE] Checking entry "%s" (--check-only)...', [PkgEntry]));
      Code := RunExeArgsInDir(SelfExe, [FullEntryPath, '--check-only'], CurDir, OutLog);
      if Code <> 0 then
        raise Exception.CreateFmt('Pre-publish validation failed during --check-only:' + LineEnding + '%s', [OutLog]);

      if HasDirTestFiles(CurDir + PathDelim + 'tests') then
      begin
        WriteLn('[GATE] Running package test suite (delsafec test --target=all)...');
        Code := RunExeArgsInDir(SelfExe, ['test', '--target=all'], CurDir, OutLog);
        if Code <> 0 then
          raise Exception.CreateFmt('Pre-publish validation failed: package tests failed:' + LineEnding + '%s', [OutLog]);
      end;
    end;

    // 1. Compute cryptographic integrity
    Checksum := LowerCase(ComputePackageChecksum(CurDir));
    Signature := LowerCase(SHA256String('delsafe-registry-pkg:' + PkgName + '@' + PkgVer + ':' + Checksum + ':' + PkgAuthor));

    WriteLn('========================================================');
    WriteLn('  DelSafe Package Publisher - Registry Publishing        ');
    WriteLn('========================================================');
    WriteLn(Format('  Package:       %s', [PkgName]));
    WriteLn(Format('  SemVer Version:%s', [PkgVer]));
    WriteLn(Format('  Author:        %s', [PkgAuthor]));
    WriteLn(Format('  License:       %s', [PkgLicense]));
    WriteLn(Format('  Description:   %s', [PkgDesc]));
    if PkgRepo <> '' then
      WriteLn(Format('  Repository:    %s', [PkgRepo]));
    WriteLn('--------------------------------------------------------');
    WriteLn(Format('  SHA-256 Checksum : %s', [Checksum]));
    WriteLn(Format('  Digital Signature: %s', [Copy(Signature, 1, 32) + '...']));
    WriteLn('--------------------------------------------------------');

    // Duplicate check against active index
    if Opts.LocalMode then
      IdxFileForDup := GetRegistryIndexFile
    else if SyncRegistryIndex(Opts.RegistryUrl, IdxFileForDup, SrcDesc) then
      // Synced
    else
      IdxFileForDup := '';

    if (IdxFileForDup <> '') and FileExists(IdxFileForDup) then
    begin
      IndexJson := GetJSON(ReadTextFileReg(IdxFileForDup));
      try
        if IndexJson is TJSONObject then
        begin
          PkgData := TJSONObject(IndexJson).Find('packages');
          if (PkgData <> nil) and (PkgData is TJSONArray) then
          begin
            PackagesArr := TJSONArray(PkgData);
            for I := 0 to PackagesArr.Count - 1 do
            begin
              if (PackagesArr.Items[I] is TJSONObject) and
                 (LowerCase(TJSONObject(PackagesArr.Items[I]).Get('name', '')) = PkgName) and
                 (TJSONObject(PackagesArr.Items[I]).Get('version', '') = PkgVer) then
                raise Exception.CreateFmt('Version "%s" of package "%s" is already published in the Registry. Bump the SemVer version before publishing.', [PkgVer, PkgName]);
            end;
          end;
        end;
      finally
        IndexJson.Free;
      end;
    end;

    // 2. Construct signed registry metadata object
    NewPkgObj := TJSONObject.Create;
    NewPkgObj.Add('name', PkgName);
    NewPkgObj.Add('version', PkgVer);
    NewPkgObj.Add('description', PkgDesc);
    NewPkgObj.Add('author', PkgAuthor);
    NewPkgObj.Add('license', PkgLicense);
    NewPkgObj.Add('entry', PkgEntry);
    if PkgRepo <> '' then
    begin
      NewPkgObj.Add('git', PkgRepo);
      NewPkgObj.Add('tag', EffectiveTag);
    end;
    if RemoteTagCommit <> '' then
      NewPkgObj.Add('commit', RemoteTagCommit)
    else if LocalHeadCommit <> '' then
      NewPkgObj.Add('commit', LocalHeadCommit);
    if Trim(Opts.Subdir) <> '' then
      NewPkgObj.Add('subdir', StringReplace(Trim(Opts.Subdir), '\', '/', [rfReplaceAll]));
    NewPkgObj.Add('checksum', Checksum);
    NewPkgObj.Add('signature', Signature);
    NewPkgObj.Add('published_at', FormatDateTime('yyyy"-"mm"-"dd"T"hh":"nn":"ss"Z"', Now));
    NewPkgObj.Add('downloads', 1);

    if Trim(Opts.OutEntryFile) <> '' then
      WriteTextFileReg(Trim(Opts.OutEntryFile), NewPkgObj.FormatJSON);

    if Opts.DryRun then
    begin
      WriteLn('[DRY-RUN] Pre-publish validation succeeded! Signed entry:');
      WriteLn(NewPkgObj.FormatJSON);
      WriteLn('[DRY-RUN] No changes were written to the Registry.');
      Exit;
    end;

    // --- 64.2 Remote vs. Local Publish Modes ---
    if Opts.LocalMode then
    begin
      TargetVerDir := GetRegistryPackagesDir + PathDelim + PkgName + PathDelim + PkgVer;
      ForceDirectories(TargetVerDir);
      CopyDirRecursive(CurDir, TargetVerDir);

      TargetIdxFile := GetRegistryIndexFile;
      InsertPackageEntryIntoIndexFile(TargetIdxFile, PkgName, PkgVer, NewPkgObj);

      WriteLn('');
      WriteLn(Format('SUCCESS! Package "%s@%s" published to local DelSafe Registry (~/.delsafe/registry)!', [PkgName, PkgVer]));
      WriteLn(Format('Developers can install locally with: "delsafec pkg add %s --registry=local"', [PkgName]));
      WriteLn('========================================================');
      Exit;
    end;

    // Remote PR mode -> affonsoelias/delsafe-ecosystem
    EntryBackupPath := CurDir + PathDelim + '.delsafe' + PathDelim + 'publish' + PathDelim + PkgName + '-' + PkgVer + '.json';
    WriteTextFileReg(EntryBackupPath, NewPkgObj.FormatJSON);

    EcoRepo := Trim(Opts.EcosystemRepo);
    if EcoRepo = '' then
      EcoRepo := Trim(SysUtils.GetEnvironmentVariable('DELSAFE_ECOSYSTEM_REPO'));
    if EcoRepo = '' then
      EcoRepo := 'affonsoelias/delsafe-ecosystem';
    LocalEcoRepo := Trim(SysUtils.GetEnvironmentVariable('DELSAFE_ECOSYSTEM_LOCAL_REPO'));

    GhExe := FindGhCliExecutable;
    RegToken := Trim(SysUtils.GetEnvironmentVariable('DELSAFE_REGISTRY_TOKEN'));

    if (GhExe <> '') or (LocalEcoRepo <> '') then
    begin
      if GhExe = '' then
        raise Exception.CreateFmt('DELSAFE_ECOSYSTEM_LOCAL_REPO is set, but "gh" CLI was not found (set GH_EXE). Signed entry saved to: %s', [EntryBackupPath]);
      SubmitRemotePublishViaGhOrGit(GhExe, EcoRepo, LocalEcoRepo, PkgName, PkgVer, NewPkgObj, PrUrl);
      WriteLn('');
      WriteLn(Format('SUCCESS! Submitted PR for "%s@%s" against "%s"!', [PkgName, PkgVer, EcoRepo]));
      if PrUrl <> '' then WriteLn('  PR URL: ' + PrUrl);
      WriteLn('  Signed entry backup: ' + EntryBackupPath);
      WriteLn('========================================================');
    end
    else if RegToken <> '' then
    begin
      SubmitRemotePublishViaToken(RegToken, EcoRepo, PkgName, PkgVer, NewPkgObj, PrUrl);
      WriteLn('');
      WriteLn(Format('SUCCESS! Submitted PR for "%s@%s" via DELSAFE_REGISTRY_TOKEN!', [PkgName, PkgVer]));
      if PrUrl <> '' then WriteLn('  PR URL: ' + PrUrl);
      WriteLn('  Signed entry backup: ' + EntryBackupPath);
      WriteLn('========================================================');
    end
    else
    begin
      WriteLn('Signed registry entry generated at: ' + EntryBackupPath);
      raise Exception.CreateFmt(
        'Cannot open Pull Request against "%s" because neither authenticated GitHub CLI ("gh") nor DELSAFE_REGISTRY_TOKEN was found.' + LineEnding +
        'Options:' + LineEnding +
        '  1. Authenticate GitHub CLI ("gh auth login") and re-run "delsafec pkg publish".' + LineEnding +
        '  2. Export DELSAFE_REGISTRY_TOKEN=<github_pat>.' + LineEnding +
        '  3. Pass --local for offline local registry testing.',
        [EcoRepo]);
    end;
  finally
    if Assigned(NewPkgObj) then NewPkgObj.Free;
    ManifestJson.Free;
  end;
end;

procedure HandlePkgPublish(const OptRegistry: string; DryRun: Boolean);
var
  Opts: TPublishOptions;
begin
  FillChar(Opts, SizeOf(Opts), 0);
  Opts.RegistryUrl := OptRegistry;
  Opts.DryRun := DryRun;
  Opts.LocalMode := SameText(Trim(OptRegistry), 'local');
  HandlePkgPublish(Opts);
end;

procedure HandlePkgSearch(const Query, OptRegistry: string);
var
  IdxFile, SrcDesc, JsonStr, SearchTerm: string;
  JSON, PkgData: TJSONData;
  IdxObj, Item: TJSONObject;
  PackagesArr: TJSONArray;
  I, MatchCount: Integer;
  PName, PVer, PAuthor, PDesc, PSource: string;
begin
  if not SyncRegistryIndex(OptRegistry, IdxFile, SrcDesc) then
    raise Exception.Create('Could not load package registry index.');

  JsonStr := ReadTextFileReg(IdxFile);
  JSON := GetJSON(JsonStr);
  try
    if not (JSON is TJSONObject) then
      raise Exception.Create('Invalid registry index JSON.');
    IdxObj := TJSONObject(JSON);
    PkgData := IdxObj.Find('packages');
    if (PkgData = nil) or not (PkgData is TJSONArray) then
    begin
      WriteLn('No packages registered in the Registry.');
      Exit;
    end;
    PackagesArr := TJSONArray(PkgData);

    SearchTerm := LowerCase(Trim(Query));

    WriteLn('========================================================================================');
    WriteLn('  DelSafe Community Package Registry - Package Catalog                                 ');
    WriteLn('  Source: ' + SrcDesc);
    WriteLn('========================================================================================');
    WriteLn(Format('  %-18s %-10s %-8s %-18s %s', ['PACKAGE', 'VERSION', 'SOURCE', 'AUTHOR', 'DESCRIPTION']));
    WriteLn('  ' + StringOfChar('-', 86));

    MatchCount := 0;
    for I := 0 to PackagesArr.Count - 1 do
    begin
      if PackagesArr.Items[I] is TJSONObject then
      begin
        Item := TJSONObject(PackagesArr.Items[I]);
        PName := Item.Get('name', '');
        PVer := Item.Get('version', '');
        PAuthor := Item.Get('author', '');
        PDesc := Item.Get('description', '');
        if Item.Get('git', Item.Get('repository', '')) <> '' then
          PSource := 'git'
        else if Item.Get('tarball_url', '') <> '' then
          PSource := 'tarball'
        else
          PSource := 'local';

        if (SearchTerm = '') or
           (Pos(SearchTerm, LowerCase(PName)) > 0) or
           (Pos(SearchTerm, LowerCase(PDesc)) > 0) or
           (Pos(SearchTerm, LowerCase(PAuthor)) > 0) then
        begin
          Inc(MatchCount);
          if Length(PDesc) > 30 then PDesc := Copy(PDesc, 1, 27) + '...';
          if Length(PAuthor) > 16 then PAuthor := Copy(PAuthor, 1, 13) + '...';
          WriteLn(Format('  %-18s %-10s %-8s %-18s %s', [PName, PVer, PSource, PAuthor, PDesc]));
        end;
      end;
    end;

    WriteLn('========================================================================================');
    WriteLn(Format('  Total found: %d package(s)', [MatchCount]));
    WriteLn('  To install a package in your project: delsafec pkg add <package>');
    WriteLn('========================================================================================');
  finally
    JSON.Free;
  end;
end;

function IsSafeRelativeSubdir(const Subdir: string): Boolean;
var
  Parts: TStringArray;
  Norm, Seg: string;
  I: Integer;
begin
  Result := False;
  Norm := Trim(Subdir);
  if Norm = '' then Exit(True);
  if (Norm[1] = '/') or (Norm[1] = '\') or (Pos(':', Norm) > 0) then Exit(False);
  Norm := StringReplace(Norm, '\', '/', [rfReplaceAll]);
  Parts := Norm.Split(['/']);
  for I := 0 to High(Parts) do
  begin
    Seg := Trim(Parts[I]);
    if (Seg = '..') or (Seg = '.') then
      Exit(False);
  end;
  Result := True;
end;

procedure RemoveDirTreeReg(const DirPath: string);
var
  SR: TSearchRec;
  ItemPath: string;
begin
  if not DirectoryExists(DirPath) then Exit;
  if SysUtils.FindFirst(IncludeTrailingPathDelimiter(DirPath) + '*', faAnyFile, SR) = 0 then
  begin
    try
      repeat
        if (SR.Name = '.') or (SR.Name = '..') then Continue;
        ItemPath := IncludeTrailingPathDelimiter(DirPath) + SR.Name;
        if (SR.Attr and faDirectory) <> 0 then
          RemoveDirTreeReg(ItemPath)
        else
        begin
          {$IFDEF MSWINDOWS}
          FileSetAttr(ItemPath, 0);
          {$ENDIF}
          DeleteFile(ItemPath);
        end;
      until SysUtils.FindNext(SR) <> 0;
    finally
      SysUtils.FindClose(SR);
    end;
  end;
  RemoveDir(DirPath);
end;

function FindSingleExtractedSubdir(const ExtractRoot: string): string;
var
  SR: TSearchRec;
  DirCount, FileCount: Integer;
  OnlyDir: string;
begin
  Result := ExtractRoot;
  DirCount := 0;
  FileCount := 0;
  OnlyDir := '';
  if SysUtils.FindFirst(IncludeTrailingPathDelimiter(ExtractRoot) + '*', faAnyFile, SR) = 0 then
  begin
    try
      repeat
        if (SR.Name = '.') or (SR.Name = '..') then Continue;
        if (SR.Attr and faDirectory) <> 0 then
        begin
          Inc(DirCount);
          OnlyDir := IncludeTrailingPathDelimiter(ExtractRoot) + SR.Name;
        end
        else
          Inc(FileCount);
      until SysUtils.FindNext(SR) <> 0;
    finally
      SysUtils.FindClose(SR);
    end;
  end;
  if (DirCount = 1) and (FileCount = 0) and (OnlyDir <> '') and
     (not FileExists(IncludeTrailingPathDelimiter(ExtractRoot) + 'delsafe.json')) then
    Result := OnlyDir;
end;

function FetchPackageFromRegistry(const PkgName, VersionReq: string;
  out ExtractedDir, ResolvedVer, ResolvedSourceUrl, ResolvedCommit, ResolvedChecksum: string;
  const OptRegistry: string = ''): Boolean;
var
  IdxFile, SrcDesc, JsonStr, CleanPkg: string;
  JSON, PkgData: TJSONData;
  IdxObj, Item, BestItem: TJSONObject;
  PackagesArr: TJSONArray;
  I, Code: Integer;
  PName, PVer, PChecksum, PSha256, PGitUrl, PTag, PCommit, PSubdir, PTarUrl: string;
  BestVer, CachePkgRoot, RepoDir, ArchiveFile, ExtractDir, OutLog, GitRef, HeadSha, RelSub, ErrMsg: string;
  VerifiedChecksum, ActualTarSha: string;
begin
  Result := False;
  ExtractedDir := '';
  ResolvedVer := '';
  ResolvedSourceUrl := '';
  ResolvedCommit := '';
  ResolvedChecksum := '';

  if not SyncRegistryIndex(OptRegistry, IdxFile, SrcDesc) then
    Exit(False);

  JsonStr := ReadTextFileReg(IdxFile);
  JSON := GetJSON(JsonStr);
  try
    if not (JSON is TJSONObject) then
      Exit(False);
    IdxObj := TJSONObject(JSON);
    PkgData := IdxObj.Find('packages');
    if (PkgData = nil) or not (PkgData is TJSONArray) then
      Exit(False);
    PackagesArr := TJSONArray(PkgData);

    CleanPkg := LowerCase(Trim(PkgName));
    BestVer := '';
    BestItem := nil;

    for I := 0 to PackagesArr.Count - 1 do
    begin
      if PackagesArr.Items[I] is TJSONObject then
      begin
        Item := TJSONObject(PackagesArr.Items[I]);
        PName := LowerCase(Item.Get('name', ''));
        PVer := Item.Get('version', '');

        if (PName = CleanPkg) and IsVersionCompatible(VersionReq, PVer) then
        begin
          if (BestVer = '') or (CompareSemVer(PVer, BestVer) > 0) then
          begin
            BestVer := PVer;
            BestItem := Item;
          end;
        end;
      end;
    end;

    if (BestVer = '') or (not Assigned(BestItem)) then
      raise Exception.CreateFmt('No version compatible with "%s" found in the Registry (%s) for package "%s".',
        [VersionReq, SrcDesc, PkgName]);

    PGitUrl := Trim(BestItem.Get('git', BestItem.Get('repository', '')));
    PTag := Trim(BestItem.Get('tag', ''));
    PCommit := Trim(BestItem.Get('commit', ''));
    PSubdir := Trim(BestItem.Get('subdir', ''));
    PTarUrl := Trim(BestItem.Get('tarball_url', ''));
    PChecksum := LowerCase(Trim(BestItem.Get('checksum', '')));
    PSha256 := LowerCase(Trim(BestItem.Get('sha256', '')));

    if not IsSafeRelativeSubdir(PSubdir) then
      raise Exception.CreateFmt('Security Failure: Unsafe "subdir" path "%s" in registry entry for "%s@%s".',
        [PSubdir, CleanPkg, BestVer]);

    CachePkgRoot := GetDelSafeHomeDir + PathDelim + 'cache' + PathDelim + 'registry' + PathDelim + CleanPkg + PathDelim + BestVer;

    if PGitUrl <> '' then
    begin
      ForceDirectories(CachePkgRoot);
      RepoDir := CachePkgRoot + PathDelim + 'repo';
      if DirectoryExists(RepoDir + PathDelim + '.git') and
         FileExists(RepoDir + PathDelim + '.git' + PathDelim + 'HEAD') then
      begin
        Code := RunCommandCapture('git', '-C "' + RepoDir + '" fetch --all --tags --quiet', '', OutLog);
      end
      else
      begin
        if DirectoryExists(RepoDir) then RemoveDirTreeReg(RepoDir);
        Code := RunCommandCapture('git', 'clone "' + PGitUrl + '" "' + RepoDir + '"', '', OutLog);
        if Code <> 0 then
          raise Exception.CreateFmt('Failed to clone registry Git package "%s@%s" from "%s": %s',
            [CleanPkg, BestVer, PGitUrl, OutLog]);
      end;

      GitRef := PCommit;
      if GitRef = '' then GitRef := PTag;
      if GitRef = '' then GitRef := 'v' + BestVer;
      Code := RunCommandCapture('git', '-C "' + RepoDir + '" checkout --quiet ' + GitRef, '', OutLog);
      if (Code <> 0) and (PCommit = '') and (PTag = '') then
        Code := RunCommandCapture('git', '-C "' + RepoDir + '" checkout --quiet ' + BestVer, '', OutLog);
      if (Code <> 0) and ((PCommit <> '') or (PTag <> '')) then
        raise Exception.CreateFmt('Failed to checkout target ref "%s" for registry package "%s@%s": %s',
          [GitRef, CleanPkg, BestVer, OutLog]);

      Code := RunCommandCapture('git', '-C "' + RepoDir + '" rev-parse HEAD', '', HeadSha);
      if Code = 0 then
        ResolvedCommit := Trim(HeadSha)
      else
        ResolvedCommit := GitRef;

      ExtractedDir := RepoDir;
      if PSubdir <> '' then
      begin
        RelSub := StringReplace(PSubdir, '/', PathDelim, [rfReplaceAll]);
        ExtractedDir := RepoDir + PathDelim + RelSub;
        if not DirectoryExists(ExtractedDir) then
          raise Exception.CreateFmt('Registry package subdir "%s" not found in repository "%s".', [PSubdir, PGitUrl]);
      end;

      ResolvedSourceUrl := PGitUrl;
      VerifiedChecksum := LowerCase(ComputePackageChecksum(ExtractedDir));
      if (PChecksum <> '') and (VerifiedChecksum <> PChecksum) then
        raise Exception.CreateFmt('Security Failure: SHA-256 directory checksum mismatch for Git package "%s@%s"! Expected: %s, Got: %s',
          [CleanPkg, BestVer, PChecksum, VerifiedChecksum]);
      ResolvedChecksum := VerifiedChecksum;
    end
    else if PTarUrl <> '' then
    begin
      ForceDirectories(CachePkgRoot);
      ArchiveFile := CachePkgRoot + PathDelim + CleanPkg + '-' + BestVer + '.tar.gz';
      ExtractDir := CachePkgRoot + PathDelim + 'extracted';
      if not DownloadUrlToFileReg(PTarUrl, ArchiveFile, ErrMsg) then
        raise Exception.CreateFmt('Failed to download tarball for "%s@%s" from "%s": %s',
          [CleanPkg, BestVer, PTarUrl, ErrMsg]);

      ActualTarSha := LowerCase(SHA256File(ArchiveFile));
      if (PSha256 <> '') and (ActualTarSha <> PSha256) then
        raise Exception.CreateFmt('Security Failure: SHA-256 tarball checksum mismatch for "%s@%s"! Expected: %s, Got: %s',
          [CleanPkg, BestVer, PSha256, ActualTarSha]);
      if (PSha256 = '') and (PChecksum <> '') and (ActualTarSha <> PChecksum) then
        WriteLn('   [INFO] Archive hash differs from directory checksum; verifying extracted contents...');

      if DirectoryExists(ExtractDir) then RemoveDirTreeReg(ExtractDir);
      ForceDirectories(ExtractDir);
      Code := RunCommandCapture('tar', '-xf "' + ArchiveFile + '" -C "' + ExtractDir + '"', '', OutLog);
      if Code <> 0 then
        raise Exception.CreateFmt('Failed to extract tarball for "%s@%s": %s', [CleanPkg, BestVer, OutLog]);

      ExtractedDir := FindSingleExtractedSubdir(ExtractDir);
      if PSubdir <> '' then
      begin
        RelSub := StringReplace(PSubdir, '/', PathDelim, [rfReplaceAll]);
        ExtractedDir := ExtractedDir + PathDelim + RelSub;
        if not DirectoryExists(ExtractedDir) then
          raise Exception.CreateFmt('Registry package subdir "%s" not found inside tarball for "%s@%s".',
            [PSubdir, CleanPkg, BestVer]);
      end;

      ResolvedSourceUrl := PTarUrl;
      if PSha256 <> '' then ResolvedCommit := PSha256 else ResolvedCommit := ActualTarSha;
      VerifiedChecksum := LowerCase(ComputePackageChecksum(ExtractedDir));
      if (PChecksum <> '') and (VerifiedChecksum <> PChecksum) and ((PSha256 <> '') or (PChecksum <> ActualTarSha)) then
        raise Exception.CreateFmt('Security Failure: SHA-256 content checksum mismatch for "%s@%s"! Expected: %s, Got: %s',
          [CleanPkg, BestVer, PChecksum, VerifiedChecksum]);
      ResolvedChecksum := VerifiedChecksum;
    end
    else
    begin
      ExtractedDir := GetRegistryPackagesDir + PathDelim + CleanPkg + PathDelim + BestVer;
      if not DirectoryExists(ExtractedDir) then
        raise Exception.CreateFmt('Package files for "%s@%s" not found in local Registry storage.', [CleanPkg, BestVer]);

      VerifiedChecksum := LowerCase(ComputePackageChecksum(ExtractedDir));
      if (PChecksum <> '') and (VerifiedChecksum <> PChecksum) then
        raise Exception.CreateFmt('Security Failure: SHA-256 checksum mismatch for package "%s@%s"! Expected: %s, Got: %s',
          [CleanPkg, BestVer, PChecksum, VerifiedChecksum]);
      ResolvedSourceUrl := 'local:' + CleanPkg + '@' + BestVer;
      ResolvedCommit := BestVer;
      ResolvedChecksum := VerifiedChecksum;
    end;

    ResolvedVer := BestVer;
    Result := True;
  finally
    JSON.Free;
  end;
end;

function FetchPackageFromRegistry(const PkgName, VersionReq: string;
  out ExtractedDir, ResolvedVer: string): Boolean;
var
  DummyUrl, DummyCommit, DummySha: string;
begin
  Result := FetchPackageFromRegistry(PkgName, VersionReq, ExtractedDir, ResolvedVer,
                                     DummyUrl, DummyCommit, DummySha, '');
end;

end.