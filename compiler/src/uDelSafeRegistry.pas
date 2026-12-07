unit uDelSafeRegistry;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, Process, fpjson, jsonparser,
  uDelSafeIncremental, uDelSafeToolchain;

const
  DEFAULT_REGISTRY_INDEX_URL =
    'https://raw.githubusercontent.com/affonsoelias/delsafe-ecosystem/main/registry/index.json';

type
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

procedure HandlePkgPublish(const OptRegistry: string; DryRun: Boolean);
procedure HandlePkgSearch(const Query, OptRegistry: string);

implementation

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
           (SR.Name = 'bin') or (SR.Name = 'build') or (SR.Name = '.delsafe') then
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

function ComputePackageChecksum(const PkgDir: string): string;
var
  FilesList: TStringList;
  I: Integer;
  CombinedHashes, RelPath: string;

  procedure Scan(const Dir: string);
  var
    SR: TSearchRec;
    Item: string;
  begin
    if FindFirst(Dir + PathDelim + '*', faAnyFile, SR) = 0 then
    begin
      repeat
        if (SR.Name <> '.') and (SR.Name <> '..') and (SR.Name <> '.git') and
           (SR.Name <> 'bin') and (SR.Name <> 'build') and (SR.Name <> '.delsafe') then
        begin
          Item := Dir + PathDelim + SR.Name;
          if (SR.Attr and faDirectory) <> 0 then
            Scan(Item)
          else
            FilesList.Add(Item);
        end;
      until FindNext(SR) <> 0;
      FindClose(SR);
    end;
  end;

begin
  FilesList := TStringList.Create;
  try
    Scan(PkgDir);
    FilesList.Sort;
    CombinedHashes := '';
    for I := 0 to FilesList.Count - 1 do
    begin
      RelPath := ExtractRelativePath(PkgDir + PathDelim, FilesList[I]);
      CombinedHashes := CombinedHashes + RelPath + ':' + SHA256File(FilesList[I]) + ';';
    end;
    Result := SHA256String(CombinedHashes);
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

procedure HandlePkgPublish(const OptRegistry: string; DryRun: Boolean);
var
  CurDir, ConfigFile, JsonStr: string;
  FS: TFileStream;
  SS: TStringStream;
  JSON, PkgData: TJSONData;
  Obj, IdxObj, NewPkgObj: TJSONObject;
  PackagesArr: TJSONArray;
  PkgName, PkgVer, PkgDesc, PkgAuthor, PkgLicense, PkgEntry: string;
  Checksum, Signature, TargetVerDir: string;
  Major, Minor, Patch, I: Integer;
  IdxFile: string;
  F: TextFile;
begin
  EnsureRegistryInitialized;

  CurDir := GetCurrentDir;
  ConfigFile := CurDir + PathDelim + 'delsafe.json';
  if not FileExists(ConfigFile) then
    raise Exception.Create('No "delsafe.json" manifest found in the current directory to publish.');

  FS := TFileStream.Create(ConfigFile, fmOpenRead or fmShareDenyNone);
  SS := TStringStream.Create('');
  try
    SS.CopyFrom(FS, FS.Size);
    JsonStr := SS.DataString;
  finally
    SS.Free;
    FS.Free;
  end;

  JSON := GetJSON(JsonStr);
  try
    if not (JSON is TJSONObject) then
      raise Exception.Create('Corrupted or invalid "delsafe.json" manifest.');
    Obj := TJSONObject(JSON);

    PkgName := LowerCase(Trim(Obj.Get('name', '')));
    PkgVer := Trim(Obj.Get('version', ''));
    PkgDesc := Trim(Obj.Get('description', ''));
    PkgAuthor := Trim(Obj.Get('author', 'DelSafe Developer'));
    PkgLicense := Trim(Obj.Get('license', 'MIT'));
    PkgEntry := Trim(Obj.Get('entry', 'src/' + PkgName + '.dels'));

    if PkgName = '' then
      raise Exception.Create('Required field "name" missing in delsafe.json.');
    if PkgVer = '' then
      raise Exception.Create('Required field "version" missing in delsafe.json.');

    if not ParseSemVer(PkgVer, Major, Minor, Patch) then
      raise Exception.CreateFmt('Invalid version "%s". DelSafe Registry requires valid SemVer format (e.g., 1.0.0).', [PkgVer]);

    WriteLn('========================================================');
    WriteLn('  DelSafe Package Publisher - Registry Publishing        ');
    WriteLn('========================================================');
    WriteLn(Format('  Package:       %s', [PkgName]));
    WriteLn(Format('  SemVer Version:%s', [PkgVer]));
    WriteLn(Format('  Author:        %s', [PkgAuthor]));
    WriteLn(Format('  License:       %s', [PkgLicense]));
    WriteLn(Format('  Description:   %s', [PkgDesc]));
    WriteLn('--------------------------------------------------------');

    // 1. Compute cryptographic integrity
    Checksum := ComputePackageChecksum(CurDir);
    Signature := SHA256String('delsafe-registry-pkg:' + PkgName + '@' + PkgVer + ':' + Checksum + ':' + PkgAuthor);

    WriteLn(Format('  SHA-256 Checksum : %s', [Checksum]));
    WriteLn(Format('  Digital Signature: %s', [Copy(Signature, 1, 32) + '...']));
    WriteLn('--------------------------------------------------------');

    if DryRun then
    begin
      WriteLn('[DRY-RUN] Validation succeeded! Package is ready for publishing.');
      WriteLn('[DRY-RUN] No changes were written to the Registry.');
      Exit;
    end;

    // 2. Validate against Registry index
    IdxFile := GetRegistryIndexFile;
    FS := TFileStream.Create(IdxFile, fmOpenRead or fmShareDenyNone);
    SS := TStringStream.Create('');
    try
      SS.CopyFrom(FS, FS.Size);
      JsonStr := SS.DataString;
    finally
      SS.Free;
      FS.Free;
    end;

    JSON := GetJSON(JsonStr);
    try
      IdxObj := TJSONObject(JSON);
      PkgData := IdxObj.Find('packages');
      if (PkgData <> nil) and (PkgData is TJSONArray) then
        PackagesArr := TJSONArray(PkgData)
      else
      begin
        PackagesArr := TJSONArray.Create;
        IdxObj.Add('packages', PackagesArr);
      end;

      // Check whether the same version already exists
      for I := 0 to PackagesArr.Count - 1 do
      begin
        if (PackagesArr.Items[I] is TJSONObject) then
        begin
          if (LowerCase(TJSONObject(PackagesArr.Items[I]).Get('name', '')) = PkgName) and
             (TJSONObject(PackagesArr.Items[I]).Get('version', '') = PkgVer) then
            raise Exception.CreateFmt('Version "%s" of package "%s" is already published in the Registry. Bump the SemVer version before publishing.', [PkgVer, PkgName]);
        end;
      end;

      // 3. Copy files to Registry storage
      TargetVerDir := GetRegistryPackagesDir + PathDelim + PkgName + PathDelim + PkgVer;
      ForceDirectories(TargetVerDir);
      CopyDirRecursive(CurDir, TargetVerDir);

      // 4. Record in index
      NewPkgObj := TJSONObject.Create;
      NewPkgObj.Add('name', PkgName);
      NewPkgObj.Add('version', PkgVer);
      NewPkgObj.Add('description', PkgDesc);
      NewPkgObj.Add('author', PkgAuthor);
      NewPkgObj.Add('license', PkgLicense);
      NewPkgObj.Add('entry', PkgEntry);
      NewPkgObj.Add('checksum', Checksum);
      NewPkgObj.Add('signature', Signature);
      NewPkgObj.Add('downloads', 1);

      PackagesArr.Add(NewPkgObj);

      AssignFile(F, IdxFile);
      Rewrite(F);
      WriteLn(F, IdxObj.FormatJSON);
      CloseFile(F);

      WriteLn('');
      WriteLn(Format('SUCCESS! Package "%s@%s" published to the official DelSafe Registry!', [PkgName, PkgVer]));
      WriteLn(Format('Other developers can now install it by running: "delsafec add %s"', [PkgName]));
      WriteLn('========================================================');
    finally
      JSON.Free;
    end;
  finally
    // Obj already freed
  end;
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
          DeleteFile(ItemPath);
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
      if DirectoryExists(RepoDir + PathDelim + '.git') then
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