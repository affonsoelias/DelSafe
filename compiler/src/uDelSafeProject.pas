unit uDelSafeProject;

{$mode objfpc}{$H+}
{$codepage utf8}

interface

uses
  SysUtils, Classes, fpjson, jsonparser, Process, uDelSafeRegistry;

type
  TDelSafeDependency = record
    Name: string;
    Path: string;
    GitUrl: string;
    Version: string;
  end;

  TStringArray = array of string;

  TDelSafeProjectOutputs = record
    BinDir: string;
    PascalSrcDir: string;
    PascalUnitDir: string;
    CSrcDir: string;
    AsUnit: Boolean;
  end;

  TDelSafeTargetConfig = record
    Name: string;
    Entry: string;
    Target: string;    // 'pascal', 'c', 'wasm', 'js'
    Backend: string;   // 'clang', 'fpc', 'gcc', 'pas2js'
    TargetType: string; // 'bin', 'lib', 'cdylib'
    Output: string;
    TargetOS: string;
    TargetArch: string;
    TargetTriple: string;
    TargetLibc: string;
    Sysroot: string;
    CrossTool: string;
    StaticLink: Boolean;
    DockerImage: string;
  end;
  TDelSafeTargetArray = array of TDelSafeTargetConfig;

  TDelSafeLintOverride = record
    Files: TStringArray;
    PtrFromAddrStyle: string;    // '', 'both', 'intrinsic', 'cast'
    PtrFromAddrSeverity: string; // '', 'hint', 'warning', 'error'
  end;

  TDelSafeLintConfig = record
    PtrFromAddrStyle: string;    // 'both' (default), 'intrinsic', 'cast'
    PtrFromAddrSeverity: string; // 'warning' (default), 'hint', 'error'
    Overrides: array of TDelSafeLintOverride;
  end;

  TDelSafeProjectConfig = record
    Name: string;
    Version: string;
    Description: string;
    ProjectType: string; // 'bin' (default), 'lib', 'cdylib'
    Backend: string;
    Profile: string;   // 'hosted' (default) or 'freestanding'
    CCompiler: string; // 'gcc' or 'clang'
    Entry: string;
    Output: string;
    HasExplicitOutput: Boolean;
    TargetOS: string;
    TargetArch: string;
    TargetTriple: string;
    TargetLibc: string;
    Sysroot: string;
    CrossTool: string;
    StaticLink: Boolean;
    DockerImage: string;
    VcpkgTriplet: string;
    RootDir: string;
    ConfigFile: string;
    Dependencies: array of TDelSafeDependency;
    PathsDelSafe: TStringArray;
    PathsCIncludes: TStringArray;
    PathsCSources: TStringArray;
    PathsPascalUnits: TStringArray;
    PathsLibDirs: TStringArray;
    PathsLibs: TStringArray;
    PathsSharedLibs: TStringArray;
    SystemLibs: TStringArray;
    PascalPackages: TStringArray;
    BundleDlls: Boolean;
    Outputs: TDelSafeProjectOutputs;
    Lint: TDelSafeLintConfig;
    Targets: TDelSafeTargetArray;
  end;

function FindProjectRoot(out RootDir, ConfigFile: string): Boolean;
function LoadProjectConfig(out Config: TDelSafeProjectConfig): Boolean;
function LoadProjectConfigFromFile(const ConfigFilePath: string; out Config: TDelSafeProjectConfig): Boolean;
procedure CollectTransitiveNativeDeps(const Config: TDelSafeProjectConfig;
                                      OutSysLibs, OutPasPkgs, OutDelSafePaths, OutCIncludes,
                                      OutCSources, OutPasUnits, OutLibDirs, OutLibs,
                                      OutSharedLibs: TStrings);
procedure CopySharedLibraries(const RootDir, OutExe: string; const SharedLibs: TStringArray);
procedure CopySharedLibraries(const RootDir, OutExe: string; SharedLibsList: TStrings);
function GetDelSafeCacheDir: string;
function ExtractPackageNameFromGitUrl(const Url: string): string;
function SyncGitPackage(const PkgName, GitUrl, Version: string; out CacheDir: string; Visited: TStringList = nil): Boolean;
procedure RestoreProjectDependencies(const Config: TDelSafeProjectConfig; const OptRegistry: string = '');
function CheckTransitiveSemVerConflicts(const Config: TDelSafeProjectConfig; Conflicts: TStrings): Boolean;
procedure HandleProjectInit(const ProjectName: string; AsLibrary: Boolean = False;
                            const Author: string = ''; const LicenseName: string = '';
                            const RepoUrl: string = '');
procedure HandleProjectAdd(const PkgName: string; const OptPath, OptGit, OptVer: string;
                           const OptRegistry: string = '');
procedure HandleProjectAddSys(const LibName: string; SkipInstall: Boolean = False;
                              UseVcpkg: Boolean = False; const VcpkgTriplet: string = '';
                              VcpkgManifest: Boolean = False);
procedure HandleProjectAddFpc(const PkgName: string; SkipInstall: Boolean = False);
procedure HandleProjectRemove(const PkgName: string);
procedure HandleProjectUpdate(const PkgName: string);
procedure HandleProjectAudit();
procedure HandleProjectList();
procedure HandleProjectCleanCache();
procedure HandleProjectClean();

implementation

uses
  uDelSafeToolchain;

function RunGitProcess(const Params: string; var OutputLog: string): Integer;
var
  Proc: TProcess;
  Buffer: array[0..2047] of Byte;
  BytesRead: LongInt;
  StringStream: TStringStream;
begin
  Result := -1;
  OutputLog := '';
  Proc := TProcess.Create(nil);
  StringStream := TStringStream.Create('');
  try
    Proc.Executable := 'git';
    Proc.CommandLine := 'git ' + Params;
    Proc.Options := [poUsePipes, poStderrToOutPut];
    Proc.ShowWindow := swoNone;
    try
      Proc.Execute;
      while Proc.Running or (Proc.Output.NumBytesAvailable > 0) do
      begin
        if Proc.Output.NumBytesAvailable > 0 then
        begin
          BytesRead := Proc.Output.Read(Buffer[0], SizeOf(Buffer));
          if BytesRead > 0 then
            StringStream.WriteBuffer(Buffer[0], BytesRead);
        end
        else
          Sleep(10);
      end;
      Result := Proc.ExitStatus;
      OutputLog := Trim(StringStream.DataString);
    except
      on E: Exception do
      begin
        OutputLog := E.Message;
        Result := -1;
      end;
    end;
  finally
    StringStream.Free;
    Proc.Free;
  end;
end;

function ExtractPackageNameFromGitUrl(const Url: string): string;
var
  CleanUrl: string;
  LastSlash: Integer;
begin
  CleanUrl := Url;
  while (Length(CleanUrl) > 0) and (CleanUrl[Length(CleanUrl)] in ['/', '\']) do
    Delete(CleanUrl, Length(CleanUrl), 1);
  if (Length(CleanUrl) > 4) and SameText(Copy(CleanUrl, Length(CleanUrl) - 3, 4), '.git') then
    Delete(CleanUrl, Length(CleanUrl) - 3, 4);
  LastSlash := LastDelimiter('/:\', CleanUrl);
  if LastSlash > 0 then
    Result := Copy(CleanUrl, LastSlash + 1, Length(CleanUrl))
  else
    Result := CleanUrl;
end;

procedure CopyDirectoryTree(const SrcDir, DstDir: string);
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
        if (SR.Name = '.') or (SR.Name = '..') or (SR.Name = '.git') then
          Continue;

        SrcItem := SrcDir + PathDelim + SR.Name;
        DstItem := DstDir + PathDelim + SR.Name;

        if (SR.Attr and faDirectory) <> 0 then
          CopyDirectoryTree(SrcItem, DstItem)
        else
        begin
          try
            SrcStream := TFileStream.Create(SrcItem, fmOpenRead or fmShareDenyWrite);
            try
              DstStream := TFileStream.Create(DstItem, fmCreate);
              try
                DstStream.CopyFrom(SrcStream, SrcStream.Size);
              finally
                DstStream.Free;
              end;
            finally
              SrcStream.Free;
            end;
          except
            // Ignore locked files
          end;
        end;
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
  end;
end;

procedure DeleteDirectoryTree(const DirPath: string);
var
  Info: TSearchRec;
  CurrentExe: string;
begin
  if not DirectoryExists(DirPath) then Exit;
  CurrentExe := ExpandFileName(ParamStr(0));
  if FindFirst(DirPath + PathDelim + '*', faAnyFile, Info) = 0 then
  begin
    try
      repeat
        if (Info.Name <> '.') and (Info.Name <> '..') then
        begin
          if (Info.Attr and faDirectory) <> 0 then
            DeleteDirectoryTree(DirPath + PathDelim + Info.Name)
          else
          begin
            if not SameText(ExpandFileName(DirPath + PathDelim + Info.Name), CurrentExe) then
              DeleteFile(DirPath + PathDelim + Info.Name);
          end;
        end;
      until FindNext(Info) <> 0;
    finally
      FindClose(Info);
    end;
  end;
  RemoveDir(DirPath);
end;

function GetGitCommitHash(const RepoDir: string): string;
var
  OutputLog: string;
begin
  Result := '';
  if DirectoryExists(RepoDir + PathDelim + '.git') or FileExists(RepoDir + PathDelim + '.git') then
  begin
    if RunGitProcess('-C "' + RepoDir + '" rev-parse HEAD', OutputLog) = 0 then
      Result := Trim(OutputLog);
  end;
  if Result = '' then
    Result := 'local-uncommitted';
end;

procedure WriteStringToFile(const FileName, Content: string);
var
  SL: TStringList;
begin
  SL := TStringList.Create;
  try
    SL.Text := Content;
    SL.SaveToFile(FileName);
  finally
    SL.Free;
  end;
end;

function LoadLockfile(const RootDir: string): TJSONObject;
var
  LockFile, JsonStr: string;
  FileStream: TFileStream;
  StringStream: TStringStream;
  JSON: TJSONData;
begin
  LockFile := RootDir + PathDelim + 'delsafe.lock';
  if FileExists(LockFile) then
  begin
    try
      FileStream := TFileStream.Create(LockFile, fmOpenRead or fmShareDenyWrite);
      StringStream := TStringStream.Create('');
      try
        StringStream.CopyFrom(FileStream, FileStream.Size);
        JsonStr := StringStream.DataString;
      finally
        StringStream.Free;
        FileStream.Free;
      end;
      JSON := GetJSON(JsonStr);
      if JSON is TJSONObject then
        Exit(TJSONObject(JSON));
    except
    end;
  end;
  Result := TJSONObject.Create;
  Result.Add('lockfile_version', 1);
  Result.Add('generator', 'delsafec');
  Result.Add('packages', TJSONObject.Create);
end;

procedure SaveLockfile(const RootDir: string; LockObj: TJSONObject);
var
  LockFile: string;
begin
  LockFile := RootDir + PathDelim + 'delsafe.lock';
  WriteStringToFile(LockFile, LockObj.FormatJSON);
end;

procedure UpdateLockfile(const RootDir, PkgName, SourceType, SourceUrl, Version, CommitHash: string;
                         const IntegritySha256: string = '');
var
  LockObj, PkgsObj, ItemObj: TJSONObject;
  PkgsData, ItemData: TJSONData;
  IsTls: Boolean;
  EffIntegrity: string;
begin
  LockObj := LoadLockfile(RootDir);
  try
    PkgsData := LockObj.Find('packages');
    if Assigned(PkgsData) and (PkgsData is TJSONObject) then
      PkgsObj := TJSONObject(PkgsData)
    else
    begin
      PkgsObj := TJSONObject.Create;
      LockObj.Add('packages', PkgsObj);
    end;

    ItemData := PkgsObj.Find(PkgName);
    if Assigned(ItemData) and (ItemData is TJSONObject) then
      ItemObj := TJSONObject(ItemData)
    else
    begin
      ItemObj := TJSONObject.Create;
      PkgsObj.Add(PkgName, ItemObj);
    end;

    IsTls := (Pos('https://', LowerCase(SourceUrl)) = 1) or
             (Pos('git@', LowerCase(SourceUrl)) = 1) or
             (SourceType = 'path');

    EffIntegrity := LowerCase(Trim(IntegritySha256));
    if (EffIntegrity <> '') and (Pos('sha256-', EffIntegrity) <> 1) then
      EffIntegrity := 'sha256-' + EffIntegrity;
    if EffIntegrity = '' then
      EffIntegrity := 'uncomputed';

    if ItemObj.IndexOfName('source') >= 0 then ItemObj.Delete(ItemObj.IndexOfName('source'));
    ItemObj.Add('source', SourceType);

    if ItemObj.IndexOfName('url') >= 0 then ItemObj.Delete(ItemObj.IndexOfName('url'));
    ItemObj.Add('url', SourceUrl);

    if ItemObj.IndexOfName('version') >= 0 then ItemObj.Delete(ItemObj.IndexOfName('version'));
    ItemObj.Add('version', Version);

    if ItemObj.IndexOfName('commit') >= 0 then ItemObj.Delete(ItemObj.IndexOfName('commit'));
    ItemObj.Add('commit', CommitHash);

    if ItemObj.IndexOfName('tls_secure') >= 0 then ItemObj.Delete(ItemObj.IndexOfName('tls_secure'));
    ItemObj.Add('tls_secure', IsTls);

    if ItemObj.IndexOfName('integrity') >= 0 then ItemObj.Delete(ItemObj.IndexOfName('integrity'));
    ItemObj.Add('integrity', EffIntegrity);

    SaveLockfile(RootDir, LockObj);
  finally
    LockObj.Free;
  end;
end;

procedure RemoveFromLockfile(const RootDir, PkgName: string);
var
  LockObj, PkgsObj: TJSONObject;
  PkgsData: TJSONData;
  Idx: Integer;
begin
  LockObj := LoadLockfile(RootDir);
  try
    PkgsData := LockObj.Find('packages');
    if Assigned(PkgsData) and (PkgsData is TJSONObject) then
    begin
      PkgsObj := TJSONObject(PkgsData);
      Idx := PkgsObj.IndexOfName(PkgName);
      if Idx >= 0 then
      begin
        PkgsObj.Delete(Idx);
        SaveLockfile(RootDir, LockObj);
      end;
    end;
  finally
    LockObj.Free;
  end;
end;

function SyncGitPackage(const PkgName, GitUrl, Version: string; out CacheDir: string; Visited: TStringList = nil): Boolean;
var
  OwnsVisited: Boolean;
  CmdArgs, OutputLog: string;
  ExitCode: Integer;
  SubConfigFile: string;
  SubConfig: TDelSafeProjectConfig;
  I: Integer;
  SubCacheDir: string;
begin
  Result := False;
  CacheDir := GetDelSafeCacheDir + PathDelim + PkgName;

  OwnsVisited := False;
  if not Assigned(Visited) then
  begin
    Visited := TStringList.Create;
    OwnsVisited := True;
  end;

  try
    if Visited.IndexOf(PkgName) >= 0 then
      Exit(True); // Prevent circular dependency
    Visited.Add(PkgName);

    WriteLn(Format('-> Syncing Git package "%s"...', [PkgName]));

    // If repository already exists in cache, try updating via checkout/pull
    if DirectoryExists(CacheDir + PathDelim + '.git') then
    begin
      WriteLn(Format('   Existing cache at "%s"', [CacheDir]));
      if (Version <> '') and (Version <> '*') and (Version <> 'main') then
        CmdArgs := Format('-C "%s" checkout %s', [CacheDir, Version])
      else
        CmdArgs := Format('-C "%s" pull --quiet', [CacheDir]);

      ExitCode := RunGitProcess(CmdArgs, OutputLog);
      if ExitCode <> 0 then
        WriteLn(Format('   Warning: Could not update local repository via Git (%s). Using cached version.', [OutputLog]));
      Result := True;
    end
    else
    begin
      // Clone repository for the first time
      if not DirectoryExists(CacheDir) then
        ForceDirectories(CacheDir);

      if (Version <> '') and (Version <> '*') and (Version <> 'main') then
        CmdArgs := Format('clone --depth 1 --branch %s %s "%s"', [Version, GitUrl, CacheDir])
      else
        CmdArgs := Format('clone --depth 1 %s "%s"', [GitUrl, CacheDir]);

      WriteLn(Format('   Cloning from "%s"...', [GitUrl]));
      ExitCode := RunGitProcess(CmdArgs, OutputLog);
      if ExitCode = 0 then
      begin
        WriteLn(Format('   [OK] Package "%s" cloned into cache successfully.', [PkgName]));
        Result := True;
      end
      else
      begin
        // Retry clone without --branch on failure
        CmdArgs := Format('clone --depth 1 %s "%s"', [GitUrl, CacheDir]);
        ExitCode := RunGitProcess(CmdArgs, OutputLog);
        if ExitCode = 0 then
        begin
          WriteLn(Format('   [OK] Package "%s" cloned (default branch).', [PkgName]));
          Result := True;
        end
        else
        begin
          WriteLn(Format('   [Git Error]: %s', [OutputLog]));
          Exit(False);
        end;
      end;
    end;

    // Transitive (nested) dependency resolution
    SubConfigFile := CacheDir + PathDelim + 'delsafe.json';
    if FileExists(SubConfigFile) then
    begin
      WriteLn(Format('   Checking nested dependencies in "%s/delsafe.json"...', [PkgName]));
      try
        // Load subpackage manifest
        if LoadProjectConfigFromFile(SubConfigFile, SubConfig) then
        begin
          for I := 0 to High(SubConfig.Dependencies) do
          begin
            if SubConfig.Dependencies[I].GitUrl <> '' then
            begin
              SyncGitPackage(SubConfig.Dependencies[I].Name,
                             SubConfig.Dependencies[I].GitUrl,
                             SubConfig.Dependencies[I].Version,
                             SubCacheDir, Visited);
            end;
          end;
        end;
      except
        // Ignore errors in child dependency delsafe.json files
      end;
    end;

  finally
    if OwnsVisited then
      Visited.Free;
  end;
end;

procedure RestoreProjectDependencies(const Config: TDelSafeProjectConfig; const OptRegistry: string = '');
var
  I: Integer;
  CacheDir, LocalDepDir, ResolvedVer, ResolvedUrl, ResolvedCommit, ResolvedSha: string;
  Conflicts: TStringList;
begin
  if Length(Config.Dependencies) = 0 then Exit;

  WriteLn('Restoring project dependencies ("delsafe.json")...');
  for I := 0 to High(Config.Dependencies) do
  begin
    LocalDepDir := Config.RootDir + PathDelim + '.delsafe' + PathDelim + 'deps' + PathDelim + Config.Dependencies[I].Name;
    if Config.Dependencies[I].GitUrl <> '' then
    begin
      if SyncGitPackage(Config.Dependencies[I].Name,
                        Config.Dependencies[I].GitUrl,
                        Config.Dependencies[I].Version,
                        CacheDir) then
      begin
        if not DirectoryExists(LocalDepDir) then
        begin
          WriteLn(Format('   Installing "%s" into ".delsafe/deps/%s"...', [Config.Dependencies[I].Name, Config.Dependencies[I].Name]));
          CopyDirectoryTree(CacheDir, LocalDepDir);
        end;
      end;
    end
    else if Config.Dependencies[I].Path = '' then
    begin
      if not DirectoryExists(LocalDepDir) then
      begin
        if FetchPackageFromRegistry(Config.Dependencies[I].Name,
                                    Config.Dependencies[I].Version,
                                    CacheDir, ResolvedVer, ResolvedUrl, ResolvedCommit, ResolvedSha, OptRegistry) then
        begin
          WriteLn(Format('   Installing "%s@%s" from Registry into ".delsafe/deps/%s"...',
            [Config.Dependencies[I].Name, ResolvedVer, Config.Dependencies[I].Name]));
          CopyDirectoryTree(CacheDir, LocalDepDir);
          if ResolvedSha = '' then
            ResolvedSha := ComputePackageChecksum(LocalDepDir);
          UpdateLockfile(Config.RootDir, Config.Dependencies[I].Name, 'registry', ResolvedUrl, ResolvedVer, ResolvedCommit, ResolvedSha);
        end;
      end;
    end;
  end;

  Conflicts := TStringList.Create;
  try
    if CheckTransitiveSemVerConflicts(Config, Conflicts) then
      raise Exception.Create('Dependency SemVer conflict detected:' + LineEnding + Conflicts.Text);
  finally
    Conflicts.Free;
  end;

  WriteLn('All dependencies are synchronized and ready.');
end;

function GetDelSafeCacheDir: string;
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
  Result := HomeDir + PathDelim + '.delsafe' + PathDelim + 'cache';
  if not DirectoryExists(Result) then
    ForceDirectories(Result);
end;

function FindProjectRoot(out RootDir, ConfigFile: string): Boolean;
var
  CurDir, ParentDir: string;
begin
  Result := False;
  RootDir := '';
  ConfigFile := '';

  CurDir := ExpandFileName(GetCurrentDir);
  while CurDir <> '' do
  begin
    if FileExists(CurDir + PathDelim + 'delsafe.json') then
    begin
      RootDir := CurDir;
      ConfigFile := CurDir + PathDelim + 'delsafe.json';
      Exit(True);
    end;

    ParentDir := ExtractFileDir(CurDir);
    if (ParentDir = '') or (ParentDir = CurDir) then
      Break;
    CurDir := ParentDir;
  end;
end;

procedure ReadJsonStringArray(ParentObj: TJSONObject; const PropName: string; out Dest: TStringArray);
var
  Data: TJSONData;
  Arr: TJSONArray;
  I: Integer;
begin
  SetLength(Dest, 0);
  if not Assigned(ParentObj) then Exit;
  Data := ParentObj.Find(PropName);
  if Assigned(Data) and (Data is TJSONArray) then
  begin
    Arr := TJSONArray(Data);
    SetLength(Dest, Arr.Count);
    for I := 0 to Arr.Count - 1 do
      Dest[I] := Arr.Strings[I];
  end;
end;

function SafeCopyFile(const Src, Dst: string): Boolean;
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

procedure CopySharedLibraries(const RootDir, OutExe: string; const SharedLibs: TStringArray);
var
  I: Integer;
  SrcLib, DestDir, DestLib: string;
begin
  DestDir := ExtractFileDir(OutExe);
  if DestDir = '' then DestDir := '.';
  ForceDirectories(DestDir);
  for I := 0 to High(SharedLibs) do
  begin
    if Trim(SharedLibs[I]) = '' then Continue;
    SrcLib := Trim(SharedLibs[I]);
    if not ((Length(SrcLib) >= 2) and (SrcLib[2] = ':')) and not (Pos(PathDelim, SrcLib) = 1) and not (Pos('/', SrcLib) = 1) then
      SrcLib := RootDir + PathDelim + SrcLib;
    SrcLib := ExpandFileName(SrcLib);
    if FileExists(SrcLib) then
    begin
      DestLib := DestDir + PathDelim + ExtractFileName(SrcLib);
      if (not FileExists(DestLib)) or (FileAge(SrcLib) > FileAge(DestLib)) then
      begin
        if SafeCopyFile(SrcLib, DestLib) then
          WriteLn(Format('   [DEPLOY] Shared library copied: %s -> %s', [ExtractFileName(SrcLib), DestDir]))
        else
          WriteLn(Format('   [WARNING] Failed to copy shared library: %s', [SrcLib]));
      end;
    end
    else
      WriteLn(Format('   [WARNING] Library in shared_libs not found: "%s"', [SharedLibs[I]]));
  end;
end;

procedure CopySharedLibraries(const RootDir, OutExe: string; SharedLibsList: TStrings);
var
  Arr: array of string;
  I: Integer;
begin
  if not Assigned(SharedLibsList) or (SharedLibsList.Count = 0) then Exit;
  SetLength(Arr, SharedLibsList.Count);
  for I := 0 to SharedLibsList.Count - 1 do
    Arr[I] := SharedLibsList[I];
  CopySharedLibraries(RootDir, OutExe, Arr);
end;

function LoadProjectConfigFromFile(const ConfigFilePath: string; out Config: TDelSafeProjectConfig): Boolean;
var
  RootDir, JsonStr: string;
  FileStream: TFileStream;
  StringStream: TStringStream;
  JSON, DepsData, ItemData, PathsData, OutputsData, TargetsData, LintData, OverridesData, CrossData: TJSONData;
  Obj, DepsObj, ItemObj, PathsObj, OutputsObj, LintObj, CrossObj: TJSONObject;
  TargetsArr, OverridesArr: TJSONArray;
  I: Integer;
begin
  Result := False;
  SetLength(Config.Dependencies, 0);
  SetLength(Config.PathsDelSafe, 0);
  SetLength(Config.PathsCIncludes, 0);
  SetLength(Config.PathsCSources, 0);
  SetLength(Config.PathsPascalUnits, 0);
  SetLength(Config.PathsLibDirs, 0);
  SetLength(Config.PathsLibs, 0);
  SetLength(Config.PathsSharedLibs, 0);
  SetLength(Config.SystemLibs, 0);
  SetLength(Config.PascalPackages, 0);
  Config.BundleDlls := True;
  SetLength(Config.Targets, 0);
  Config.Profile := 'hosted';
  Config.CCompiler := 'gcc';
  Config.Outputs.BinDir := '';
  Config.Outputs.PascalSrcDir := '';
  Config.Outputs.PascalUnitDir := '';
  Config.Outputs.CSrcDir := '';
  Config.Outputs.AsUnit := False;
  Config.HasExplicitOutput := False;
  Config.TargetOS := '';
  Config.TargetArch := '';
  Config.TargetTriple := '';
  Config.TargetLibc := '';
  Config.Sysroot := '';
  Config.CrossTool := '';
  Config.StaticLink := False;
  Config.DockerImage := '';
  Config.VcpkgTriplet := '';
  Config.Lint.PtrFromAddrStyle := 'both';
  Config.Lint.PtrFromAddrSeverity := 'warning';
  SetLength(Config.Lint.Overrides, 0);
  if not FileExists(ConfigFilePath) then
    Exit(False);

  Config.ConfigFile := ExpandFileName(ConfigFilePath);
  RootDir := ExtractFileDir(Config.ConfigFile);
  if RootDir = '' then RootDir := GetCurrentDir;
  Config.RootDir := RootDir;

  FileStream := TFileStream.Create(Config.ConfigFile, fmOpenRead or fmShareDenyWrite);
  StringStream := TStringStream.Create('');
  try
    StringStream.CopyFrom(FileStream, FileStream.Size);
    JsonStr := StringStream.DataString;
  finally
    StringStream.Free;
    FileStream.Free;
  end;

  try
    JSON := GetJSON(JsonStr);
    try
      if JSON is TJSONObject then
      begin
        Obj := TJSONObject(JSON);
        Config.Name := Obj.Get('name', ExtractFileName(RootDir));
        Config.Version := Obj.Get('version', '0.1.0');
        Config.Description := Obj.Get('description', '');
        Config.ProjectType := LowerCase(Obj.Get('type', 'bin'));
        Config.Backend := LowerCase(Obj.Get('backend', 'pascal'));
        Config.Profile := LowerCase(Obj.Get('profile', 'hosted'));
        Config.CCompiler := LowerCase(Obj.Get('c_compiler', 'gcc'));
        Config.Entry := Obj.Get('entry', 'src' + PathDelim + 'main.dels');
        Config.HasExplicitOutput := Assigned(Obj.Find('output'));
        if (Config.ProjectType = 'cdylib') or (Config.ProjectType = 'lib') then
        begin
          {$IFDEF MSWINDOWS}
          Config.Output := Obj.Get('output', 'bin' + PathDelim + Config.Name + '.dll');
          {$ELSE}
          Config.Output := Obj.Get('output', 'bin' + PathDelim + 'lib' + Config.Name + '.so');
          {$ENDIF}
        end
        else
          Config.Output := Obj.Get('output', 'bin' + PathDelim + Config.Name + '.exe');

        Config.TargetOS := LowerCase(Trim(Obj.Get('os', Obj.Get('target_os', ''))));
        Config.TargetArch := LowerCase(Trim(Obj.Get('arch', Obj.Get('target_arch', ''))));
        Config.TargetTriple := LowerCase(Trim(Obj.Get('target_triple', '')));
        Config.TargetLibc := LowerCase(Trim(Obj.Get('libc', '')));
        Config.Sysroot := Trim(Obj.Get('sysroot', ''));
        Config.CrossTool := LowerCase(Trim(Obj.Get('cross_tool', '')));
        Config.StaticLink := Obj.Get('static', False);
        Config.DockerImage := Trim(Obj.Get('docker_image', ''));
        Config.VcpkgTriplet := Trim(Obj.Get('vcpkg_triplet', ''));

        CrossData := Obj.Find('cross');
        if Assigned(CrossData) and (CrossData is TJSONObject) then
        begin
          CrossObj := TJSONObject(CrossData);
          if Config.TargetOS = '' then Config.TargetOS := LowerCase(Trim(CrossObj.Get('os', CrossObj.Get('target_os', ''))));
          if Config.TargetArch = '' then Config.TargetArch := LowerCase(Trim(CrossObj.Get('arch', CrossObj.Get('target_arch', ''))));
          if Config.TargetTriple = '' then Config.TargetTriple := LowerCase(Trim(CrossObj.Get('target_triple', CrossObj.Get('triple', ''))));
          if Config.TargetLibc = '' then Config.TargetLibc := LowerCase(Trim(CrossObj.Get('libc', '')));
          if Config.Sysroot = '' then Config.Sysroot := Trim(CrossObj.Get('sysroot', ''));
          if Config.CrossTool = '' then Config.CrossTool := LowerCase(Trim(CrossObj.Get('tool', CrossObj.Get('cross_tool', ''))));
          if not Config.StaticLink then Config.StaticLink := CrossObj.Get('static', False);
          if Config.DockerImage = '' then Config.DockerImage := Trim(CrossObj.Get('docker_image', CrossObj.Get('image', '')));
        end;

        CrossData := Obj.Find('vcpkg');
        if Assigned(CrossData) and (CrossData is TJSONObject) then
        begin
          CrossObj := TJSONObject(CrossData);
          if Config.VcpkgTriplet = '' then
            Config.VcpkgTriplet := Trim(CrossObj.Get('triplet', ''));
        end;

        ReadJsonStringArray(Obj, 'system_libs', Config.SystemLibs);
        ReadJsonStringArray(Obj, 'pascal_packages', Config.PascalPackages);
        Config.BundleDlls := Obj.Get('bundle_dlls', True);

        DepsData := Obj.Find('dependencies');
        if Assigned(DepsData) and (DepsData is TJSONObject) then
        begin
          DepsObj := TJSONObject(DepsData);
          SetLength(Config.Dependencies, DepsObj.Count);
          for I := 0 to DepsObj.Count - 1 do
          begin
            Config.Dependencies[I].Name := DepsObj.Names[I];
            Config.Dependencies[I].Path := '';
            Config.Dependencies[I].GitUrl := '';
            Config.Dependencies[I].Version := '';

            ItemData := DepsObj.Items[I];
            if ItemData is TJSONObject then
            begin
              ItemObj := TJSONObject(ItemData);
              Config.Dependencies[I].Path := ItemObj.Get('path', '');
              Config.Dependencies[I].GitUrl := ItemObj.Get('git', '');
              Config.Dependencies[I].Version := ItemObj.Get('version', '');
            end
            else if ItemData is TJSONString then
            begin
              Config.Dependencies[I].Version := ItemData.AsString;
            end;
          end;
        end;

        PathsData := Obj.Find('paths');
        if Assigned(PathsData) and (PathsData is TJSONObject) then
        begin
          PathsObj := TJSONObject(PathsData);
          ReadJsonStringArray(PathsObj, 'delsafe', Config.PathsDelSafe);
          ReadJsonStringArray(PathsObj, 'c_includes', Config.PathsCIncludes);
          ReadJsonStringArray(PathsObj, 'c_sources', Config.PathsCSources);
          ReadJsonStringArray(PathsObj, 'pascal_units', Config.PathsPascalUnits);
          ReadJsonStringArray(PathsObj, 'lib_dirs', Config.PathsLibDirs);
          ReadJsonStringArray(PathsObj, 'libs', Config.PathsLibs);
          ReadJsonStringArray(PathsObj, 'shared_libs', Config.PathsSharedLibs);
        end;

        OutputsData := Obj.Find('outputs');
        if Assigned(OutputsData) and (OutputsData is TJSONObject) then
        begin
          OutputsObj := TJSONObject(OutputsData);
          Config.Outputs.BinDir := OutputsObj.Get('bin_dir', '');
          Config.Outputs.PascalSrcDir := OutputsObj.Get('pascal_src_dir', '');
          Config.Outputs.PascalUnitDir := OutputsObj.Get('pascal_unit_dir', '');
          Config.Outputs.CSrcDir := OutputsObj.Get('c_src_dir', '');
          Config.Outputs.AsUnit := OutputsObj.Get('as_unit', False);
        end;

        LintData := Obj.Find('lint');
        if Assigned(LintData) and (LintData is TJSONObject) then
        begin
          LintObj := TJSONObject(LintData);
          Config.Lint.PtrFromAddrStyle := LowerCase(Trim(LintObj.Get('ptr_from_addr_style', 'both')));
          Config.Lint.PtrFromAddrSeverity := LowerCase(Trim(LintObj.Get('ptr_from_addr_severity', 'warning')));
          OverridesData := LintObj.Find('overrides');
          if Assigned(OverridesData) and (OverridesData is TJSONArray) then
          begin
            OverridesArr := TJSONArray(OverridesData);
            SetLength(Config.Lint.Overrides, OverridesArr.Count);
            for I := 0 to OverridesArr.Count - 1 do
            begin
              SetLength(Config.Lint.Overrides[I].Files, 0);
              Config.Lint.Overrides[I].PtrFromAddrStyle := '';
              Config.Lint.Overrides[I].PtrFromAddrSeverity := '';
              ItemData := OverridesArr.Items[I];
              if ItemData is TJSONObject then
              begin
                ItemObj := TJSONObject(ItemData);
                ReadJsonStringArray(ItemObj, 'files', Config.Lint.Overrides[I].Files);
                Config.Lint.Overrides[I].PtrFromAddrStyle := LowerCase(Trim(ItemObj.Get('ptr_from_addr_style', '')));
                Config.Lint.Overrides[I].PtrFromAddrSeverity := LowerCase(Trim(ItemObj.Get('ptr_from_addr_severity', '')));
              end;
            end;
          end;
        end;

        TargetsData := Obj.Find('targets');
        if Assigned(TargetsData) and (TargetsData is TJSONArray) then
        begin
          TargetsArr := TJSONArray(TargetsData);
          SetLength(Config.Targets, TargetsArr.Count);
          for I := 0 to TargetsArr.Count - 1 do
          begin
            ItemData := TargetsArr.Items[I];
            if ItemData is TJSONObject then
            begin
              ItemObj := TJSONObject(ItemData);
              Config.Targets[I].Name := ItemObj.Get('name', '');
              Config.Targets[I].Entry := ItemObj.Get('entry', '');
              Config.Targets[I].Target := LowerCase(ItemObj.Get('target', 'pascal'));
              Config.Targets[I].Backend := LowerCase(ItemObj.Get('backend', ''));
              Config.Targets[I].TargetType := LowerCase(ItemObj.Get('type', ''));
              Config.Targets[I].Output := ItemObj.Get('output', '');
              Config.Targets[I].TargetOS := LowerCase(Trim(ItemObj.Get('os', ItemObj.Get('target_os', Config.TargetOS))));
              Config.Targets[I].TargetArch := LowerCase(Trim(ItemObj.Get('arch', ItemObj.Get('target_arch', Config.TargetArch))));
              Config.Targets[I].TargetTriple := LowerCase(Trim(ItemObj.Get('target_triple', ItemObj.Get('triple', Config.TargetTriple))));
              Config.Targets[I].TargetLibc := LowerCase(Trim(ItemObj.Get('libc', Config.TargetLibc)));
              Config.Targets[I].Sysroot := Trim(ItemObj.Get('sysroot', Config.Sysroot));
              Config.Targets[I].CrossTool := LowerCase(Trim(ItemObj.Get('cross_tool', ItemObj.Get('tool', Config.CrossTool))));
              Config.Targets[I].StaticLink := ItemObj.Get('static', Config.StaticLink);
              Config.Targets[I].DockerImage := Trim(ItemObj.Get('docker_image', Config.DockerImage));
            end;
          end;
        end;

        Result := True;
      end;
    finally
      JSON.Free;
    end;
  except
    on E: Exception do
      raise Exception.CreateFmt('Error reading manifest "delsafe.json": %s', [E.Message]);
  end;
end;

function LoadProjectConfig(out Config: TDelSafeProjectConfig): Boolean;
var
  RootDir, ConfigFile: string;
begin
  Config.Lint.PtrFromAddrStyle := 'both';
  Config.Lint.PtrFromAddrSeverity := 'warning';
  SetLength(Config.Lint.Overrides, 0);
  if not FindProjectRoot(RootDir, ConfigFile) then
  begin
    SetLength(Config.Dependencies, 0);
    SetLength(Config.SystemLibs, 0);
    SetLength(Config.PascalPackages, 0);
    Exit(False);
  end;
  Result := LoadProjectConfigFromFile(ConfigFile, Config);
end;

procedure AddUniqueProjStr(List: TStrings; const Val: string);
var
  T: string;
  I: Integer;
begin
  if not Assigned(List) then Exit;
  T := Trim(Val);
  if T = '' then Exit;
  for I := 0 to List.Count - 1 do
    if SameText(List[I], T) then Exit;
  List.Add(T);
end;

procedure CollectTransitiveNativeDepsRec(const Config: TDelSafeProjectConfig; Visited: TStrings;
                                         OutSysLibs, OutPasPkgs, OutDelSafePaths, OutCIncludes,
                                         OutCSources, OutPasUnits, OutLibDirs, OutLibs,
                                         OutSharedLibs: TStrings);
var
  I, J: Integer;
  DepDir, SubManifest, RelP, FullP: string;
  SubConfig: TDelSafeProjectConfig;
begin
  for I := 0 to High(Config.Dependencies) do
  begin
    if Visited.IndexOf(LowerCase(Config.Dependencies[I].Name)) >= 0 then Continue;
    Visited.Add(LowerCase(Config.Dependencies[I].Name));

    if Config.Dependencies[I].Path <> '' then
      DepDir := ExpandFileName(Config.RootDir + PathDelim +
                  StringReplace(Config.Dependencies[I].Path, '/', PathDelim, [rfReplaceAll]))
    else
    begin
      DepDir := ExpandFileName(Config.RootDir + PathDelim + '.delsafe' + PathDelim + 'deps' +
                  PathDelim + Config.Dependencies[I].Name);
      if not DirectoryExists(DepDir) then
        DepDir := GetDelSafeCacheDir + PathDelim + Config.Dependencies[I].Name;
    end;

    SubManifest := DepDir + PathDelim + 'delsafe.json';
    if not FileExists(SubManifest) then Continue;

    if LoadProjectConfigFromFile(SubManifest, SubConfig) then
    begin
      for J := 0 to High(SubConfig.SystemLibs) do
        AddUniqueProjStr(OutSysLibs, SubConfig.SystemLibs[J]);
      for J := 0 to High(SubConfig.PascalPackages) do
        AddUniqueProjStr(OutPasPkgs, SubConfig.PascalPackages[J]);
      for J := 0 to High(SubConfig.PathsDelSafe) do
      begin
        RelP := Trim(SubConfig.PathsDelSafe[J]);
        if RelP <> '' then
        begin
          FullP := ExpandFileName(DepDir + PathDelim + StringReplace(RelP, '/', PathDelim, [rfReplaceAll]));
          AddUniqueProjStr(OutDelSafePaths, FullP);
        end;
      end;
      for J := 0 to High(SubConfig.PathsCIncludes) do
      begin
        RelP := Trim(SubConfig.PathsCIncludes[J]);
        if RelP <> '' then
          AddUniqueProjStr(OutCIncludes, ExpandFileName(DepDir + PathDelim + StringReplace(RelP, '/', PathDelim, [rfReplaceAll])));
      end;
      for J := 0 to High(SubConfig.PathsCSources) do
      begin
        RelP := Trim(SubConfig.PathsCSources[J]);
        if RelP <> '' then
          AddUniqueProjStr(OutCSources, ExpandFileName(DepDir + PathDelim + StringReplace(RelP, '/', PathDelim, [rfReplaceAll])));
      end;
      for J := 0 to High(SubConfig.PathsPascalUnits) do
      begin
        RelP := Trim(SubConfig.PathsPascalUnits[J]);
        if RelP <> '' then
          AddUniqueProjStr(OutPasUnits, ExpandFileName(DepDir + PathDelim + StringReplace(RelP, '/', PathDelim, [rfReplaceAll])));
      end;
      for J := 0 to High(SubConfig.PathsLibDirs) do
      begin
        RelP := Trim(SubConfig.PathsLibDirs[J]);
        if RelP <> '' then
          AddUniqueProjStr(OutLibDirs, ExpandFileName(DepDir + PathDelim + StringReplace(RelP, '/', PathDelim, [rfReplaceAll])));
      end;
      for J := 0 to High(SubConfig.PathsLibs) do
        AddUniqueProjStr(OutLibs, SubConfig.PathsLibs[J]);
      for J := 0 to High(SubConfig.PathsSharedLibs) do
      begin
        RelP := Trim(SubConfig.PathsSharedLibs[J]);
        if RelP <> '' then
          AddUniqueProjStr(OutSharedLibs, ExpandFileName(DepDir + PathDelim + StringReplace(RelP, '/', PathDelim, [rfReplaceAll])));
      end;

      CollectTransitiveNativeDepsRec(SubConfig, Visited, OutSysLibs, OutPasPkgs, OutDelSafePaths,
                                     OutCIncludes, OutCSources, OutPasUnits, OutLibDirs, OutLibs, OutSharedLibs);
    end;
  end;
end;

procedure CollectTransitiveNativeDeps(const Config: TDelSafeProjectConfig;
                                      OutSysLibs, OutPasPkgs, OutDelSafePaths, OutCIncludes,
                                      OutCSources, OutPasUnits, OutLibDirs, OutLibs,
                                      OutSharedLibs: TStrings);
var
  Visited: TStringList;
begin
  Visited := TStringList.Create;
  try
    Visited.Add(LowerCase(Config.Name));
    CollectTransitiveNativeDepsRec(Config, Visited, OutSysLibs, OutPasPkgs, OutDelSafePaths,
                                   OutCIncludes, OutCSources, OutPasUnits, OutLibDirs, OutLibs, OutSharedLibs);
  finally
    Visited.Free;
  end;
end;

procedure SanitizeProjectIdent(const RawName: string; out FileBase, ModName: string);
var
  I: Integer;
  C: Char;
  Clean: string;
  HasLetter: Boolean;
begin
  Clean := '';
  HasLetter := False;
  for I := 1 to Length(RawName) do
  begin
    C := RawName[I];
    if C in ['a'..'z', 'A'..'Z'] then
    begin
      Clean := Clean + LowerCase(C);
      HasLetter := True;
    end
    else if C in ['0'..'9', '_'] then
      Clean := Clean + C
    else
      Clean := Clean + '_';
  end;

  if (Clean = '') or (not HasLetter) then
    Clean := 'delsafe_app'
  else if Clean[1] in ['0'..'9'] then
    Clean := 'app_' + Clean;

  FileBase := Clean;
  ModName := UpCase(FileBase[1]) + Copy(FileBase, 2, Length(FileBase));
end;

type
  TSemVerConstraint = record
    PkgName: string;
    Requester: string;
    Requirement: string;
    InstalledVer: string;
  end;

function CheckTransitiveSemVerConflicts(const Config: TDelSafeProjectConfig; Conflicts: TStrings): Boolean;
var
  Constraints: array of TSemVerConstraint;
  Visited: TStringList;
  I, J: Integer;

  procedure AddConstraint(const Pkg, ReqBy, ReqVer, InstVer: string);
  var
    Idx: Integer;
  begin
    Idx := Length(Constraints);
    SetLength(Constraints, Idx + 1);
    Constraints[Idx].PkgName := LowerCase(Trim(Pkg));
    Constraints[Idx].Requester := ReqBy;
    Constraints[Idx].Requirement := Trim(ReqVer);
    Constraints[Idx].InstalledVer := Trim(InstVer);
  end;

  procedure Traverse(const CurCfg: TDelSafeProjectConfig; const OwnerName: string);
  var
    K: Integer;
    DepDir, SubManifest, ConcreteVer: string;
    SubCfg: TDelSafeProjectConfig;
  begin
    for K := 0 to High(CurCfg.Dependencies) do
    begin
      if CurCfg.Dependencies[K].Path <> '' then
        DepDir := ExpandFileName(CurCfg.RootDir + PathDelim +
                    StringReplace(CurCfg.Dependencies[K].Path, '/', PathDelim, [rfReplaceAll]))
      else
        DepDir := ExpandFileName(Config.RootDir + PathDelim + '.delsafe' + PathDelim + 'deps' +
                    PathDelim + CurCfg.Dependencies[K].Name);

      ConcreteVer := '';
      SubManifest := DepDir + PathDelim + 'delsafe.json';
      if FileExists(SubManifest) and LoadProjectConfigFromFile(SubManifest, SubCfg) then
        ConcreteVer := Trim(SubCfg.Version)
      else
        SubManifest := '';

      AddConstraint(CurCfg.Dependencies[K].Name, OwnerName, CurCfg.Dependencies[K].Version, ConcreteVer);

      if (SubManifest <> '') and (Visited.IndexOf(LowerCase(CurCfg.Dependencies[K].Name)) < 0) then
      begin
        Visited.Add(LowerCase(CurCfg.Dependencies[K].Name));
        Traverse(SubCfg, CurCfg.Dependencies[K].Name);
      end;
    end;
  end;

begin
  SetLength(Constraints, 0);
  if Assigned(Conflicts) then Conflicts.Clear;
  Visited := TStringList.Create;
  try
    Visited.Add(LowerCase(Config.Name));
    Traverse(Config, Config.Name);
  finally
    Visited.Free;
  end;

  for I := 0 to High(Constraints) do
  begin
    if (Constraints[I].InstalledVer <> '') and
       (not IsVersionCompatible(Constraints[I].Requirement, Constraints[I].InstalledVer)) then
    begin
      if Assigned(Conflicts) then
        AddUniqueProjStr(Conflicts, Format('Package "%s" installed version "%s" does not satisfy "%s" required by "%s".',
          [Constraints[I].PkgName, Constraints[I].InstalledVer, Constraints[I].Requirement, Constraints[I].Requester]));
    end;

    for J := I + 1 to High(Constraints) do
    begin
      if Constraints[I].PkgName <> Constraints[J].PkgName then Continue;
      if not AreVersionRequirementsCompatible(Constraints[I].Requirement, Constraints[J].Requirement) then
      begin
        if Assigned(Conflicts) then
          AddUniqueProjStr(Conflicts, Format('Incompatible SemVer requirements for "%s": "%s" requires "%s", while "%s" requires "%s".',
            [Constraints[I].PkgName, Constraints[I].Requester, Constraints[I].Requirement,
             Constraints[J].Requester, Constraints[J].Requirement]));
      end;
    end;
  end;

  Result := Assigned(Conflicts) and (Conflicts.Count > 0);
end;

procedure HandleProjectInit(const ProjectName: string; AsLibrary: Boolean = False;
                            const Author: string = ''; const LicenseName: string = '';
                            const RepoUrl: string = '');
var
  TargetDir, EffectiveName, FileBase, ModName, EffAuthor, EffLicense: string;
  SrcDir, TestsDir, BinDir: string;
  ConfigFile, MainFile, TestFile, GitignoreFile, ReadmeFile, ChangelogFile, LicenseFile: string;
  ConfigObj, PathsObj, OutputsObj: TJSONObject;
  ArrDelSafe: TJSONArray;
begin
  if (ProjectName <> '') and (ProjectName <> '.') then
  begin
    TargetDir := ExpandFileName(GetCurrentDir + PathDelim + ProjectName);
    if not DirectoryExists(TargetDir) then
    begin
      if not ForceDirectories(TargetDir) then
        raise Exception.CreateFmt('Could not create directory "%s"', [TargetDir]);
    end;
    EffectiveName := ExtractFileName(ExcludeTrailingPathDelimiter(TargetDir));
    if EffectiveName = '' then
      EffectiveName := ProjectName;
  end
  else
  begin
    TargetDir := ExpandFileName(GetCurrentDir);
    EffectiveName := ExtractFileName(ExcludeTrailingPathDelimiter(TargetDir));
    if EffectiveName = '' then
      EffectiveName := 'delsafe_app';
  end;

  SanitizeProjectIdent(EffectiveName, FileBase, ModName);
  EffAuthor := Trim(Author);
  if EffAuthor = '' then EffAuthor := 'DelSafe Developer';
  EffLicense := Trim(LicenseName);
  if EffLicense = '' then EffLicense := 'MIT';

  ConfigFile := TargetDir + PathDelim + 'delsafe.json';
  if FileExists(ConfigFile) then
    raise Exception.CreateFmt('Directory "%s" already contains a DelSafe project ("delsafe.json").', [TargetDir]);

  SrcDir := TargetDir + PathDelim + 'src';
  TestsDir := TargetDir + PathDelim + 'tests';
  BinDir := TargetDir + PathDelim + 'bin';

  ForceDirectories(SrcDir);
  ForceDirectories(TestsDir);
  ForceDirectories(BinDir);

  // 1. Generate delsafe.json
  ConfigObj := TJSONObject.Create;
  try
    ConfigObj.Add('name', FileBase);
    ConfigObj.Add('version', '0.1.0');
    if AsLibrary then
    begin
      ConfigObj.Add('description', 'Reusable DelSafe library package (' + FileBase + ')');
      ConfigObj.Add('type', 'lib');
      ConfigObj.Add('author', EffAuthor);
      ConfigObj.Add('license', EffLicense);
      ConfigObj.Add('repository', Trim(RepoUrl));
    end
    else
      ConfigObj.Add('description', 'Project developed in the DelSafe systems programming language');
    ConfigObj.Add('backend', 'pascal');
    ConfigObj.Add('entry', 'src/' + FileBase + '.dels');
    if not AsLibrary then
      ConfigObj.Add('output', 'bin/' + EffectiveName + '.exe');

    // 'paths' section for code organization and C / Pascal / DLL interop
    PathsObj := TJSONObject.Create;
    ArrDelSafe := TJSONArray.Create;
    ArrDelSafe.Add('src');
    PathsObj.Add('delsafe', ArrDelSafe);
    PathsObj.Add('c_includes', TJSONArray.Create);
    PathsObj.Add('c_sources', TJSONArray.Create);
    PathsObj.Add('pascal_units', TJSONArray.Create);
    PathsObj.Add('lib_dirs', TJSONArray.Create);
    PathsObj.Add('libs', TJSONArray.Create);
    PathsObj.Add('shared_libs', TJSONArray.Create);
    ConfigObj.Add('paths', PathsObj);
    ConfigObj.Add('system_libs', TJSONArray.Create);
    ConfigObj.Add('pascal_packages', TJSONArray.Create);

    // 'outputs' section for project output directories configuration
    OutputsObj := TJSONObject.Create;
    OutputsObj.Add('bin_dir', 'bin');
    OutputsObj.Add('pascal_src_dir', 'build/pascal');
    OutputsObj.Add('pascal_unit_dir', 'build/units');
    OutputsObj.Add('c_src_dir', 'build/c');
    OutputsObj.Add('as_unit', AsLibrary);
    ConfigObj.Add('outputs', OutputsObj);

    WriteStringToFile(ConfigFile, ConfigObj.FormatJSON);
  finally
    ConfigObj.Free;
  end;

  // 2. Generate src/<FileBase>.dels (Library Unit vs. Program)
  MainFile := SrcDir + PathDelim + FileBase + '.dels';
  if AsLibrary then
  begin
    WriteStringToFile(MainFile,
      '/// Public DelSafe library module: ' + FileBase + LineEnding +
      'module ' + FileBase + ';' + LineEnding +
      '' + LineEnding +
      'interface' + LineEnding +
      '' + LineEnding +
      'pub function Add(a, b: Int32) return Int32;' + LineEnding +
      'pub function Version() return String;' + LineEnding +
      '' + LineEnding +
      'implementation' + LineEnding +
      '' + LineEnding +
      'pub function Add(a, b: Int32) return Int32 is' + LineEnding +
      'begin' + LineEnding +
      '    return a + b;' + LineEnding +
      'end Add;' + LineEnding +
      '' + LineEnding +
      'pub function Version() return String is' + LineEnding +
      'begin' + LineEnding +
      '    return "0.1.0";' + LineEnding +
      'end Version;' + LineEnding +
      '' + LineEnding +
      'end ' + FileBase + '.' + LineEnding
    );
  end
  else
  begin
    WriteStringToFile(MainFile,
      'module ' + ModName + ';' + LineEnding +
      '' + LineEnding +
      'import Math;' + LineEnding +
      '' + LineEnding +
      'program Main;' + LineEnding +
      'var' + LineEnding +
      '    val_max: Float64;' + LineEnding +
      '    val_abs: Float64;' + LineEnding +
      'begin' + LineEnding +
      '    PrintLn("========================================");' + LineEnding +
      '    PrintLn("  Welcome to Project: %s", "' + EffectiveName + '");' + LineEnding +
      '    PrintLn("  DelSafe: Pascal Structure + Rust Safety  ");' + LineEnding +
      '    PrintLn("========================================");' + LineEnding +
      '    PrintLn("");' + LineEnding +
      '    val_max := Max(borrow 10.5, borrow 42.0);' + LineEnding +
      '    val_abs := Abs(borrow -99.0);' + LineEnding +
      '    PrintLn("Testing safe math via std/math:");' + LineEnding +
      '    PrintLn("  Max(10.5, 42.0) = %f", val_max);' + LineEnding +
      '    PrintLn("  Abs(-99.0)      = %f", val_abs);' + LineEnding +
      '    PrintLn("");' + LineEnding +
      '    PrintLn("Project compiled and executed successfully!");' + LineEnding +
      'end ' + ModName + '.' + LineEnding
    );
  end;

  // 3. Generate tests/<FileBase>_test.dels
  TestFile := TestsDir + PathDelim + FileBase + '_test.dels';
  if AsLibrary then
  begin
    WriteStringToFile(TestFile,
      'module ' + FileBase + '_test;' + LineEnding +
      '' + LineEnding +
      'import ' + FileBase + ';' + LineEnding +
      '' + LineEnding +
      'program Main;' + LineEnding +
      'var' + LineEnding +
      '    sum: Int32;' + LineEnding +
      '    ver: String;' + LineEnding +
      'begin' + LineEnding +
      '    sum := Add(20, 22);' + LineEnding +
      '    ver := Version();' + LineEnding +
      '    Assert(sum = 42, "Expected Add(20, 22) = 42");' + LineEnding +
      '    Assert(ver = "0.1.0", "Expected library version 0.1.0");' + LineEnding +
      '    PrintLn("[PASS] ' + FileBase + ' library tests passed!");' + LineEnding +
      'end ' + FileBase + '_test.' + LineEnding
    );
  end
  else
  begin
    WriteStringToFile(TestFile,
      'module ' + ModName + 'Test;' + LineEnding +
      '' + LineEnding +
      'import Math;' + LineEnding +
      '' + LineEnding +
      'program Main;' + LineEnding +
      'var' + LineEnding +
      '    res: Float64;' + LineEnding +
      'begin' + LineEnding +
      '    PrintLn("[TEST] Running test suite for ' + EffectiveName + '...");' + LineEnding +
      '    res := Abs(borrow -50.0);' + LineEnding +
      '    if res = 50.0 then' + LineEnding +
      '        PrintLn("  [PASS] Abs test passed successfully!");' + LineEnding +
      '    end if;' + LineEnding +
      '    PrintLn("[SUCCESS] All tests passed!");' + LineEnding +
      'end ' + ModName + 'Test.' + LineEnding
    );
  end;

  // 4. Generate LICENSE (for library packages)
  if AsLibrary then
  begin
    LicenseFile := TargetDir + PathDelim + 'LICENSE';
    if not FileExists(LicenseFile) then
      WriteStringToFile(LicenseFile,
        EffLicense + ' License' + LineEnding +
        '' + LineEnding +
        'Copyright (c) ' + FormatDateTime('yyyy', Now) + ' ' + EffAuthor + LineEnding +
        '' + LineEnding +
        'Permission is hereby granted, free of charge, to any person obtaining a copy' + LineEnding +
        'of this software and associated documentation files (the "Software"), to deal' + LineEnding +
        'in the Software without restriction, including without limitation the rights' + LineEnding +
        'to use, copy, modify, merge, publish, distribute, sublicense, and/or sell' + LineEnding +
        'copies of the Software, and to permit persons to whom the Software is' + LineEnding +
        'furnished to do so, subject to the following conditions:' + LineEnding +
        '' + LineEnding +
        'The above copyright notice and this permission notice shall be included in all' + LineEnding +
        'copies or substantial portions of the Software.' + LineEnding +
        '' + LineEnding +
        'THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR' + LineEnding +
        'IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,' + LineEnding +
        'FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE' + LineEnding +
        'AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER' + LineEnding +
        'LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,' + LineEnding +
        'OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE' + LineEnding +
        'SOFTWARE.' + LineEnding
      );
  end;

  // 5. Generate .gitignore
  GitignoreFile := TargetDir + PathDelim + '.gitignore';
  WriteStringToFile(GitignoreFile,
    'bin/' + LineEnding +
    'build/' + LineEnding +
    'generated/' + LineEnding +
    '.delsafe/' + LineEnding +
    '*.exe' + LineEnding +
    '*.o' + LineEnding +
    '*.ppu' + LineEnding +
    '*.vsix' + LineEnding
  );

  // 6. Generate README.md
  ReadmeFile := TargetDir + PathDelim + 'README.md';
  if AsLibrary then
  begin
    WriteStringToFile(ReadmeFile,
      '# ' + FileBase + LineEnding +
      '' + LineEnding +
      'Reusable **DelSafe** library unit package.' + LineEnding +
      '' + LineEnding +
      '## Usage' + LineEnding +
      '```delsafe' + LineEnding +
      'import ' + FileBase + ';' + LineEnding +
      '```' + LineEnding +
      '' + LineEnding +
      '## Testing' + LineEnding +
      '```bash' + LineEnding +
      'delsafec test --target=all' + LineEnding +
      '```' + LineEnding
    );
  end
  else
  begin
    WriteStringToFile(ReadmeFile,
      '# ' + EffectiveName + LineEnding +
      '' + LineEnding +
      'Project built with the **DelSafe Programming Language**.' + LineEnding +
      '' + LineEnding +
      '## Project Structure' + LineEnding +
      '- `delsafe.json`: Project configuration manifest.' + LineEnding +
      '- `src/' + FileBase + '.dels`: Main application source code.' + LineEnding +
      '- `tests/' + FileBase + '_test.dels`: Project unit tests.' + LineEnding +
      '- `CHANGELOG.md`: Project release history.' + LineEnding +
      '' + LineEnding +
      '## Quick Commands' + LineEnding +
      '- **Build the project:**' + LineEnding +
      '  ```bash' + LineEnding +
      '  delsafec build' + LineEnding +
      '  ```' + LineEnding +
      '- **Build and run immediately:**' + LineEnding +
      '  ```bash' + LineEnding +
      '  delsafec run' + LineEnding +
      '  ```' + LineEnding +
      '- **Build using the C99/GCC backend:**' + LineEnding +
      '  ```bash' + LineEnding +
      '  delsafec build --target=c' + LineEnding +
      '  ```' + LineEnding
    );
  end;

  // 7. Generate CHANGELOG.md
  ChangelogFile := TargetDir + PathDelim + 'CHANGELOG.md';
  if not FileExists(ChangelogFile) then
    WriteStringToFile(ChangelogFile,
      '# Changelog' + LineEnding +
      '' + LineEnding +
      'All notable changes to **' + EffectiveName + '** will be documented in this file.' + LineEnding +
      '' + LineEnding +
      'The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),' + LineEnding +
      'and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).' + LineEnding +
      '' + LineEnding +
      '## [Unreleased]' + LineEnding +
      '' + LineEnding +
      '## [0.1.0] - ' + FormatDateTime('yyyy-mm-dd', Now) + LineEnding +
      '' + LineEnding +
      '### Added' + LineEnding +
      '- Initial project scaffold generated by DelSafe (`delsafec new`).' + LineEnding
    );

  WriteLn('--------------------------------------------------------');
  if AsLibrary then
    WriteLn(Format(' DelSafe library "%s" created successfully!', [FileBase]))
  else
    WriteLn(Format(' DelSafe project "%s" created successfully!', [EffectiveName]));
  WriteLn('--------------------------------------------------------');
  WriteLn(' Directory: ' + TargetDir);
  WriteLn(' Initialized layout:');
  WriteLn('   ├── delsafe.json');
  if AsLibrary then
    WriteLn('   ├── src/' + FileBase + '.dels (Unit)')
  else
    WriteLn('   ├── src/' + FileBase + '.dels');
  WriteLn('   ├── tests/' + FileBase + '_test.dels');
  if AsLibrary then
    WriteLn('   ├── LICENSE');
  WriteLn('   ├── .gitignore');
  WriteLn('   ├── README.md');
  WriteLn('   └── CHANGELOG.md');
  WriteLn('');
  WriteLn(' Next steps:');
  if (ProjectName <> '') and (ProjectName <> '.') then
    WriteLn(Format('   cd %s', [ProjectName]));
  if AsLibrary then
    WriteLn('   delsafec test --target=all')
  else
    WriteLn('   delsafec run');
  WriteLn('--------------------------------------------------------');
end;

procedure HandleProjectAdd(const PkgName: string; const OptPath, OptGit, OptVer: string;
                           const OptRegistry: string = '');
var
  RootDir, ConfigFile, JsonStr: string;
  FileStream: TFileStream;
  StringStream: TStringStream;
  JSON, DepsData: TJSONData;
  Obj, DepsObj, SubObj: TJSONObject;
  CachePkgDir, LocalDepDir, ResolvedVer, ResolvedUrl, ResolvedCommit, ResolvedSha, CheckDir: string;
  EffectivePkg, EffectiveGit, EffectiveVer: string;
  Idx, AtPos, HashPos, StartIdx, P: Integer;
  UpdatedCfg: TDelSafeProjectConfig;
  Conflicts: TStringList;
begin
  if PkgName = '' then
    raise Exception.Create('Package name not provided. Usage: delsafec pkg add <package_name[@version] | git_url[@tag]> [--version=version]');

  EffectivePkg := PkgName;
  EffectiveGit := OptGit;
  EffectiveVer := OptVer;
  ResolvedUrl := '';
  ResolvedCommit := '';
  ResolvedSha := '';

  // 1. Support inline version specification via "@version" or "#tag"
  // E.g.: "delsafe-horse@1.0.0", "https://github.com/org/repo@v2.0.0", "repo#v1.0"
  AtPos := 0;
  StartIdx := 1;
  if Pos('git@', EffectivePkg) = 1 then StartIdx := 5;
  for P := StartIdx to Length(EffectivePkg) do
  begin
    if EffectivePkg[P] = '@' then
    begin
      AtPos := P;
      Break;
    end;
  end;

  if (EffectiveVer = '') and (AtPos > 0) then
  begin
    EffectiveVer := Copy(EffectivePkg, AtPos + 1, Length(EffectivePkg));
    EffectivePkg := Copy(EffectivePkg, 1, AtPos - 1);
  end;

  HashPos := Pos('#', EffectivePkg);
  if (EffectiveVer = '') and (HashPos > 0) then
  begin
    EffectiveVer := Copy(EffectivePkg, HashPos + 1, Length(EffectivePkg));
    EffectivePkg := Copy(EffectivePkg, 1, HashPos - 1);
  end;

  // Detect whether the first argument is a Git URL
  if (EffectiveGit = '') and
     ((Pos('http://', EffectivePkg) = 1) or (Pos('https://', EffectivePkg) = 1) or
      (Pos('git@', EffectivePkg) = 1) or (Copy(EffectivePkg, Length(EffectivePkg) - 3, 4) = '.git')) then
  begin
    EffectiveGit := EffectivePkg;
    EffectivePkg := ExtractPackageNameFromGitUrl(EffectiveGit);
  end;

  if not FindProjectRoot(RootDir, ConfigFile) then
    raise Exception.Create('No DelSafe project ("delsafe.json") found in the current directory. Run "delsafec init" first.');

  FileStream := TFileStream.Create(ConfigFile, fmOpenRead or fmShareDenyWrite);
  StringStream := TStringStream.Create('');
  try
    StringStream.CopyFrom(FileStream, FileStream.Size);
    JsonStr := StringStream.DataString;
  finally
    StringStream.Free;
    FileStream.Free;
  end;

  JSON := GetJSON(JsonStr);
  try
    if not (JSON is TJSONObject) then
      raise Exception.Create('Invalid "delsafe.json" manifest.');

    Obj := TJSONObject(JSON);
    DepsData := Obj.Find('dependencies');
    if not Assigned(DepsData) then
    begin
      DepsObj := TJSONObject.Create;
      Obj.Add('dependencies', DepsObj);
    end
    else if DepsData is TJSONObject then
      DepsObj := TJSONObject(DepsData)
    else
      raise Exception.Create('"dependencies" section in delsafe.json must be a JSON object.');

    // Remove previous dependency entry if already present
    Idx := DepsObj.IndexOfName(EffectivePkg);
    if Idx >= 0 then
      DepsObj.Delete(Idx);

    if OptPath <> '' then
    begin
      if not DirectoryExists(ExpandFileName(RootDir + PathDelim + OptPath)) and
         not DirectoryExists(ExpandFileName(OptPath)) then
        WriteLn(Format('Warning: Local directory "%s" was not found yet.', [OptPath]));

      SubObj := TJSONObject.Create;
      SubObj.Add('path', StringReplace(OptPath, '\', '/', [rfReplaceAll]));
      if EffectiveVer <> '' then SubObj.Add('version', EffectiveVer);
      DepsObj.Add(EffectivePkg, SubObj);

      CheckDir := ExpandFileName(RootDir + PathDelim + StringReplace(OptPath, '/', PathDelim, [rfReplaceAll]));
      if DirectoryExists(CheckDir) then
        ResolvedSha := ComputePackageChecksum(CheckDir);
    end
    else if EffectiveGit <> '' then
    begin
      SubObj := TJSONObject.Create;
      SubObj.Add('git', EffectiveGit);
      if EffectiveVer <> '' then
        SubObj.Add('version', EffectiveVer)
      else
        SubObj.Add('version', 'main');
      DepsObj.Add(EffectivePkg, SubObj);

      // Clone/sync the repository immediately
      if SyncGitPackage(EffectivePkg, EffectiveGit, EffectiveVer, CachePkgDir) then
      begin
        LocalDepDir := RootDir + PathDelim + '.delsafe' + PathDelim + 'deps' + PathDelim + EffectivePkg;
        if DirectoryExists(LocalDepDir) then
          DeleteDirectoryTree(LocalDepDir);
        CopyDirectoryTree(CachePkgDir, LocalDepDir);
        ResolvedCommit := GetGitCommitHash(CachePkgDir);
        ResolvedSha := ComputePackageChecksum(LocalDepDir);
      end;
    end
    else
    begin
      ResolvedVer := EffectiveVer;
      // Search and install from Central Registry (remote or local cache)
      if FetchPackageFromRegistry(EffectivePkg, EffectiveVer, CachePkgDir, ResolvedVer,
                                  ResolvedUrl, ResolvedCommit, ResolvedSha, OptRegistry) then
      begin
        LocalDepDir := RootDir + PathDelim + '.delsafe' + PathDelim + 'deps' + PathDelim + EffectivePkg;
        if DirectoryExists(LocalDepDir) then
          DeleteDirectoryTree(LocalDepDir);
        CopyDirectoryTree(CachePkgDir, LocalDepDir);
        if ResolvedSha = '' then
          ResolvedSha := ComputePackageChecksum(LocalDepDir);
        if EffectiveVer <> '' then
          DepsObj.Add(EffectivePkg, EffectiveVer)
        else
          DepsObj.Add(EffectivePkg, '^' + ResolvedVer);
        WriteLn(Format('   Package "%s@%s" installed successfully from Registry!', [EffectivePkg, ResolvedVer]));
      end
      else
      begin
        if EffectiveVer <> '' then
          DepsObj.Add(EffectivePkg, EffectiveVer)
        else
          DepsObj.Add(EffectivePkg, '*');
      end;
    end;

    WriteStringToFile(ConfigFile, Obj.FormatJSON);

    // Update security lockfile (delsafe.lock) with real digest & commit SHA
    if OptPath <> '' then
      UpdateLockfile(RootDir, EffectivePkg, 'path', OptPath, EffectiveVer, 'local-link', ResolvedSha)
    else if EffectiveGit <> '' then
      UpdateLockfile(RootDir, EffectivePkg, 'git', EffectiveGit, EffectiveVer, ResolvedCommit, ResolvedSha)
    else
      UpdateLockfile(RootDir, EffectivePkg, 'registry', ResolvedUrl, ResolvedVer, ResolvedCommit, ResolvedSha);
  finally
    JSON.Free;
  end;

  if LoadProjectConfigFromFile(ConfigFile, UpdatedCfg) then
  begin
    Conflicts := TStringList.Create;
    try
      if CheckTransitiveSemVerConflicts(UpdatedCfg, Conflicts) then
        raise Exception.Create('Transitive SemVer conflict detected after adding "' + EffectivePkg + '":' +
                               LineEnding + Conflicts.Text);
    finally
      Conflicts.Free;
    end;
  end;

  WriteLn('--------------------------------------------------------');
  WriteLn(Format(' Package "%s" added to "delsafe.json" successfully!', [EffectivePkg]));
  WriteLn('--------------------------------------------------------');
  if OptPath <> '' then
    WriteLn(' Source: ' + OptPath)
  else if EffectiveGit <> '' then
    WriteLn(' Git Repository: ' + EffectiveGit)
  else
    WriteLn(' Version: ' + ResolvedVer + ' (SHA-256: ' + Copy(ResolvedSha, 1, 16) + '...)');
  WriteLn(' [OK] Integrity recorded in "delsafe.lock"');
  WriteLn(' Ready to import in your project:');
  WriteLn(Format('   import %s;', [EffectivePkg]));
  WriteLn('--------------------------------------------------------');
end;

function AddUniqueStringToJsonArray(Obj: TJSONObject; const ArrayProp, ItemVal: string): Boolean;
var
  Data: TJSONData;
  Arr: TJSONArray;
  I: Integer;
begin
  Result := False;
  Data := Obj.Find(ArrayProp);
  if Assigned(Data) and (Data is TJSONArray) then
    Arr := TJSONArray(Data)
  else
  begin
    Arr := TJSONArray.Create;
    if Assigned(Data) then Obj.Delete(Obj.IndexOfName(ArrayProp));
    Obj.Add(ArrayProp, Arr);
  end;
  for I := 0 to Arr.Count - 1 do
    if SameText(Arr.Strings[I], ItemVal) then Exit(False);
  Arr.Add(ItemVal);
  Result := True;
end;

procedure HandleProjectAddSys(const LibName: string; SkipInstall: Boolean = False;
                              UseVcpkg: Boolean = False; const VcpkgTriplet: string = '';
                              VcpkgManifest: Boolean = False);
var
  RootDir, ConfigFile, JsonStr, ErrMsg, InstallHint, InstalledPkg, OutLog: string;
  EffTriplet, ResolvedTriplet, ActiveVcpkgPrefix: string;
  FileStream: TFileStream;
  StringStream: TStringStream;
  JSON: TJSONData;
  Obj: TJSONObject;
  ProjCfg: TDelSafeProjectConfig;
  Info: TToolchainInfo;
  IncDirs, ExtraFlags, LibDirs, Libs: TStringList;
  Found: Boolean;
begin
  if Trim(LibName) = '' then
    raise Exception.Create('System library name not provided. Usage: delsafec pkg add-sys <lib_name> [--vcpkg] [--manifest] [--vcpkg-triplet=<t>]');

  if not FindProjectRoot(RootDir, ConfigFile) then
    raise Exception.Create('No DelSafe project ("delsafe.json") found in the current directory. Run "delsafec new" first.');

  Info := DetectToolchain;
  EffTriplet := Trim(VcpkgTriplet);
  if (EffTriplet = '') and LoadProjectConfigFromFile(ConfigFile, ProjCfg) then
    EffTriplet := Trim(ProjCfg.VcpkgTriplet);
  ActiveVcpkgPrefix := ResolveVcpkgPrefix(RootDir, EffTriplet, Info, ResolvedTriplet);

  IncDirs := TStringList.Create;
  ExtraFlags := TStringList.Create;
  LibDirs := TStringList.Create;
  Libs := TStringList.Create;
  try
    Found := ResolvePkgConfigLib(LibName, Info, IncDirs, ExtraFlags, LibDirs, Libs, ErrMsg, InstallHint, ActiveVcpkgPrefix);
    if (not Found) and (not SkipInstall) then
    begin
      if UseVcpkg then
      begin
        WriteLn(Format('-> Installing vcpkg package "%s" (triplet: %s)...', [Trim(LibName), ResolvedTriplet]));
        if not InstallVcpkgSystemLib(LibName, RootDir, EffTriplet, VcpkgManifest, Info, ResolvedTriplet, OutLog) then
          raise Exception.CreateFmt('Failed to install vcpkg package "%s": %s', [Trim(LibName), OutLog]);
        WriteLn(Format('   [OK] Installed vcpkg package "%s" (%s).', [Trim(LibName), ResolvedTriplet]));
        ActiveVcpkgPrefix := ResolveVcpkgPrefix(RootDir, ResolvedTriplet, Info, ResolvedTriplet);
        Found := ResolvePkgConfigLib(LibName, Info, IncDirs, ExtraFlags, LibDirs, Libs, ErrMsg, InstallHint, ActiveVcpkgPrefix);
        if (not Found) and (ActiveVcpkgPrefix <> '') then
          WriteLn(Format('   [INFO] "%s" installed under "%s" (no pkg-config .pc file; fallback header/lib paths will be used).', [Trim(LibName), ActiveVcpkgPrefix]))
        else if not Found then
          raise Exception.Create(ErrMsg + LineEnding + InstallHint);
      end
      else
      begin
        {$IFDEF MSWINDOWS}
        if Info.PacmanFound then
        begin
          WriteLn(Format('-> Installing MSYS2 package "%s" via pacman...', [MapLibToMSYS2Package(LibName, Info.MSYS2Subsystem)]));
          if not InstallMSYS2SystemLib(LibName, Info, InstalledPkg, OutLog) then
            raise Exception.CreateFmt('Failed to install MSYS2 package "%s": %s%s%s', [InstalledPkg, OutLog, LineEnding, InstallHint]);
          WriteLn(Format('   [OK] Installed MSYS2 package "%s".', [InstalledPkg]));
          Found := ResolvePkgConfigLib(LibName, Info, IncDirs, ExtraFlags, LibDirs, Libs, ErrMsg, InstallHint, ActiveVcpkgPrefix);
        end;
        {$ENDIF}
        if not Found then
          raise Exception.Create(ErrMsg + LineEnding + InstallHint);
      end;
    end
    else if (not Found) and SkipInstall then
      WriteLn(Format('   [WARNING] "%s" not currently resolved by pkg-config (%s); adding to manifest anyway.', [LibName, ErrMsg]));
  finally
    Libs.Free;
    LibDirs.Free;
    ExtraFlags.Free;
    IncDirs.Free;
  end;

  FileStream := TFileStream.Create(ConfigFile, fmOpenRead or fmShareDenyWrite);
  StringStream := TStringStream.Create('');
  try
    StringStream.CopyFrom(FileStream, FileStream.Size);
    JsonStr := StringStream.DataString;
  finally
    StringStream.Free;
    FileStream.Free;
  end;

  JSON := GetJSON(JsonStr);
  try
    if not (JSON is TJSONObject) then
      raise Exception.Create('Invalid "delsafe.json" manifest.');
    Obj := TJSONObject(JSON);
    AddUniqueStringToJsonArray(Obj, 'system_libs', Trim(LibName));
    if Trim(VcpkgTriplet) <> '' then
    begin
      if Assigned(Obj.Find('vcpkg_triplet')) then
        Obj.Delete('vcpkg_triplet');
      Obj.Add('vcpkg_triplet', Trim(VcpkgTriplet));
    end;
    WriteStringToFile(ConfigFile, Obj.FormatJSON);
  finally
    JSON.Free;
  end;

  WriteLn('--------------------------------------------------------');
  WriteLn(Format(' System library "%s" registered in "delsafe.json"!', [Trim(LibName)]));
  if ActiveVcpkgPrefix <> '' then
    WriteLn(Format(' vcpkg prefix "%s" (triplet: %s) will be resolved on build.', [ActiveVcpkgPrefix, ResolvedTriplet]))
  else
    WriteLn(' pkg-config flags and native DLLs will be resolved automatically on build.');
  WriteLn('--------------------------------------------------------');
end;

procedure HandleProjectAddFpc(const PkgName: string; SkipInstall: Boolean = False);
var
  RootDir, ConfigFile, JsonStr, ErrMsg, OutLog: string;
  FileStream: TFileStream;
  StringStream: TStringStream;
  JSON: TJSONData;
  Obj: TJSONObject;
  Info: TToolchainInfo;
  UnitDirs: TStringList;
  Found: Boolean;
begin
  if Trim(PkgName) = '' then
    raise Exception.Create('Free Pascal package name not provided. Usage: delsafec pkg add-fpc <package_name>');

  if not FindProjectRoot(RootDir, ConfigFile) then
    raise Exception.Create('No DelSafe project ("delsafe.json") found in the current directory. Run "delsafec new" first.');

  Info := DetectToolchain;
  UnitDirs := TStringList.Create;
  try
    Found := ResolvePascalPackagePaths(PkgName, Info, UnitDirs, ErrMsg, nil, RootDir);
    if (not Found) and (not SkipInstall) then
    begin
      if Info.FppkgFound then
      begin
        WriteLn(Format('-> Installing Free Pascal package "%s" via fppkg...', [PkgName]));
        if InstallFpcPackage(PkgName, Info, OutLog) then
        begin
          WriteLn(Format('   [OK] Installed fppkg package "%s".', [PkgName]));
          Found := ResolvePascalPackagePaths(PkgName, Info, UnitDirs, ErrMsg);
        end
        else
          WriteLn(Format('   [WARNING] fppkg install returned: %s', [OutLog]));
      end;
      if not Found then
        raise Exception.Create(ErrMsg);
    end
    else if (not Found) and SkipInstall then
      WriteLn(Format('   [WARNING] "%s" not found locally; adding to manifest anyway.', [PkgName]));
  finally
    UnitDirs.Free;
  end;

  FileStream := TFileStream.Create(ConfigFile, fmOpenRead or fmShareDenyWrite);
  StringStream := TStringStream.Create('');
  try
    StringStream.CopyFrom(FileStream, FileStream.Size);
    JsonStr := StringStream.DataString;
  finally
    StringStream.Free;
    FileStream.Free;
  end;

  JSON := GetJSON(JsonStr);
  try
    if not (JSON is TJSONObject) then
      raise Exception.Create('Invalid "delsafe.json" manifest.');
    Obj := TJSONObject(JSON);
    AddUniqueStringToJsonArray(Obj, 'pascal_packages', Trim(PkgName));
    WriteStringToFile(ConfigFile, Obj.FormatJSON);
  finally
    JSON.Free;
  end;

  WriteLn('--------------------------------------------------------');
  WriteLn(Format(' Free Pascal package "%s" registered in "delsafe.json"!', [Trim(PkgName)]));
  WriteLn('--------------------------------------------------------');
end;

procedure HandleProjectRemove(const PkgName: string);
var
  RootDir, ConfigFile, JsonStr: string;
  FileStream: TFileStream;
  StringStream: TStringStream;
  JSON, DepsData: TJSONData;
  Obj, DepsObj: TJSONObject;
  LocalDepDir: string;
  Idx: Integer;
begin
  if PkgName = '' then
    raise Exception.Create('Package name not provided. Usage: delsafec remove <package_name>');

  if not FindProjectRoot(RootDir, ConfigFile) then
    raise Exception.Create('No DelSafe project ("delsafe.json") found in the current directory.');

  FileStream := TFileStream.Create(ConfigFile, fmOpenRead or fmShareDenyWrite);
  StringStream := TStringStream.Create('');
  try
    StringStream.CopyFrom(FileStream, FileStream.Size);
    JsonStr := StringStream.DataString;
  finally
    StringStream.Free;
    FileStream.Free;
  end;

  JSON := GetJSON(JsonStr);
  try
    if not (JSON is TJSONObject) then
      raise Exception.Create('Invalid "delsafe.json" manifest.');

    Obj := TJSONObject(JSON);
    DepsData := Obj.Find('dependencies');
    if Assigned(DepsData) and (DepsData is TJSONObject) then
    begin
      DepsObj := TJSONObject(DepsData);
      Idx := DepsObj.IndexOfName(PkgName);
      if Idx >= 0 then
        DepsObj.Delete(Idx)
      else
        raise Exception.CreateFmt('Package "%s" was not found in "delsafe.json" dependencies.', [PkgName]);
    end
    else
      raise Exception.Create('No dependencies found in "delsafe.json".');

    WriteStringToFile(ConfigFile, Obj.FormatJSON);
  finally
    JSON.Free;
  end;

  // Remove local folder under .delsafe/deps/<pkg>
  LocalDepDir := RootDir + PathDelim + '.delsafe' + PathDelim + 'deps' + PathDelim + PkgName;
  if DirectoryExists(LocalDepDir) then
    DeleteDirectoryTree(LocalDepDir);

  // Sync delsafe.lock
  RemoveFromLockfile(RootDir, PkgName);

  WriteLn('--------------------------------------------------------');
  WriteLn(Format(' Package "%s" removed from "delsafe.json" successfully!', [PkgName]));
  WriteLn('--------------------------------------------------------');
  WriteLn(' [OK] Local folder .delsafe/deps/' + PkgName + ' deleted.');
  WriteLn(' [OK] Lockfile "delsafe.lock" synchronized.');
  WriteLn('--------------------------------------------------------');
end;

procedure HandleProjectUpdate(const PkgName: string);
var
  Config: TDelSafeProjectConfig;
  CacheDir, LocalDepDir, CommitHash, Checksum, ResolvedVer, ResolvedUrl, OutputLog: string;
  I: Integer;
  Found: Boolean;
  Dep: TDelSafeDependency;
begin
  if not LoadProjectConfig(Config) then
    raise Exception.Create('No DelSafe project ("delsafe.json") found in the current directory.');

  WriteLn('========================================================');
  WriteLn('  DelSafe Package Manager (delsafec update)               ');
  WriteLn('========================================================');

  Found := False;
  for I := 0 to High(Config.Dependencies) do
  begin
    Dep := Config.Dependencies[I];
    if (PkgName <> '') and (Dep.Name <> PkgName) then
      Continue;

    Found := True;
    WriteLn(Format('-> Updating package "%s"...', [Dep.Name]));

    if Dep.GitUrl <> '' then
    begin
      CacheDir := GetDelSafeCacheDir + PathDelim + Dep.Name;
      if DirectoryExists(CacheDir + PathDelim + '.git') then
      begin
        RunGitProcess('-C "' + CacheDir + '" fetch --all --quiet', OutputLog);
        if (Dep.Version <> '') and (Dep.Version <> '*') and (Dep.Version <> 'main') then
          RunGitProcess('-C "' + CacheDir + '" checkout ' + Dep.Version, OutputLog)
        else
          RunGitProcess('-C "' + CacheDir + '" pull --quiet', OutputLog);
      end
      else
        SyncGitPackage(Dep.Name, Dep.GitUrl, Dep.Version, CacheDir);

      CommitHash := GetGitCommitHash(CacheDir);
      LocalDepDir := Config.RootDir + PathDelim + '.delsafe' + PathDelim + 'deps' + PathDelim + Dep.Name;
      if DirectoryExists(LocalDepDir) then
        DeleteDirectoryTree(LocalDepDir);
      CopyDirectoryTree(CacheDir, LocalDepDir);
      Checksum := ComputePackageChecksum(LocalDepDir);

      UpdateLockfile(Config.RootDir, Dep.Name, 'git', Dep.GitUrl, Dep.Version, CommitHash, Checksum);
      WriteLn(Format('   [OK] Updated to commit: %s (sha256-%s...)', [Copy(CommitHash, 1, 10), Copy(Checksum, 1, 12)]));
    end
    else if Dep.Path <> '' then
    begin
      LocalDepDir := ExpandFileName(Config.RootDir + PathDelim + StringReplace(Dep.Path, '/', PathDelim, [rfReplaceAll]));
      if DirectoryExists(LocalDepDir) then
        Checksum := ComputePackageChecksum(LocalDepDir)
      else
        Checksum := '';
      UpdateLockfile(Config.RootDir, Dep.Name, 'path', Dep.Path, Dep.Version, 'local-link', Checksum);
      WriteLn('   [OK] Local dependency re-synced.');
    end
    else
    begin
      if FetchPackageFromRegistry(Dep.Name, Dep.Version, CacheDir, ResolvedVer,
                                  ResolvedUrl, CommitHash, Checksum, '') then
      begin
        LocalDepDir := Config.RootDir + PathDelim + '.delsafe' + PathDelim + 'deps' + PathDelim + Dep.Name;
        if DirectoryExists(LocalDepDir) then
          DeleteDirectoryTree(LocalDepDir);
        CopyDirectoryTree(CacheDir, LocalDepDir);
        if Checksum = '' then
          Checksum := ComputePackageChecksum(LocalDepDir);
        UpdateLockfile(Config.RootDir, Dep.Name, 'registry', ResolvedUrl, ResolvedVer, CommitHash, Checksum);
        WriteLn(Format('   [OK] Updated registry package to %s (sha256-%s...)', [ResolvedVer, Copy(Checksum, 1, 12)]));
      end;
    end;
  end;

  if (PkgName <> '') and not Found then
    raise Exception.CreateFmt('Package "%s" not found in manifest "delsafe.json".', [PkgName]);

  WriteLn('--------------------------------------------------------');
  WriteLn(' All dependencies have been updated and locked!');
  WriteLn(' Lockfile "delsafe.lock" updated successfully.');
  WriteLn('========================================================');
end;

procedure HandleProjectAudit();
var
  Config: TDelSafeProjectConfig;
  LockObj, PkgsObj, ItemObj: TJSONObject;
  PkgsData, ItemData: TJSONData;
  Dep: TDelSafeDependency;
  I, WarningsCount, TamperCount: Integer;
  IsTls, HasLock: Boolean;
  LockCommit, LockIntegrity, ActualIntegrity, CurrentCommit, CacheDir, LocalDepDir: string;
  Conflicts: TStringList;
begin
  if not LoadProjectConfig(Config) then
    raise Exception.Create('No DelSafe project ("delsafe.json") found in the current directory.');

  WriteLn('========================================================');
  WriteLn('  DelSafe Security Audit (delsafec audit)                 ');
  WriteLn('  Integrity & Supply Chain Protection (DelSafe Guard)    ');
  WriteLn('========================================================');

  LockObj := LoadLockfile(Config.RootDir);
  try
    PkgsData := LockObj.Find('packages');
    if Assigned(PkgsData) and (PkgsData is TJSONObject) then
      PkgsObj := TJSONObject(PkgsData)
    else
      PkgsObj := nil;

    WarningsCount := 0;
    TamperCount := 0;

    WriteLn(Format('[AUDIT] Scanning %d dependencies of project "%s"...', [Length(Config.Dependencies), Config.Name]));
    WriteLn('');

    for I := 0 to High(Config.Dependencies) do
    begin
      Dep := Config.Dependencies[I];
      HasLock := False;
      LockCommit := '';
      LockIntegrity := '';

      if Assigned(PkgsObj) then
      begin
        ItemData := PkgsObj.Find(Dep.Name);
        if Assigned(ItemData) and (ItemData is TJSONObject) then
        begin
          ItemObj := TJSONObject(ItemData);
          HasLock := True;
          LockCommit := Trim(ItemObj.Get('commit', ''));
          LockIntegrity := LowerCase(Trim(ItemObj.Get('integrity', '')));
        end;
      end;

      LocalDepDir := Config.RootDir + PathDelim + '.delsafe' + PathDelim + 'deps' + PathDelim + Dep.Name;

      // 1. TLS Protocol Check
      IsTls := True;
      if Dep.GitUrl <> '' then
      begin
        if Pos('http://', LowerCase(Dep.GitUrl)) = 1 then
        begin
          IsTls := False;
          Inc(WarningsCount);
          WriteLn(Format('  [SECURITY ALERT] Package "%s" uses an insecure non-TLS connection (http://): "%s"', [Dep.Name, Dep.GitUrl]));
          WriteLn('                   Recommendation: Use "https://" or "git@" to prevent man-in-the-middle attacks.');
        end;
      end;

      // 2. Lockfile Integrity & Anti-Tampering Check
      if Dep.GitUrl <> '' then
      begin
        CacheDir := GetDelSafeCacheDir + PathDelim + Dep.Name;
        CurrentCommit := GetGitCommitHash(CacheDir);

        if not HasLock then
        begin
          Inc(WarningsCount);
          WriteLn(Format('  [WARNING] Package "%s" is not recorded in "delsafe.lock". Run "delsafec pkg update" to generate it.', [Dep.Name]));
        end
        else if (LockCommit <> '') and (CurrentCommit <> '') and (LockCommit <> CurrentCommit) then
        begin
          Inc(TamperCount);
          WriteLn(Format('  [DANGER - TAMPERING DETECTED] Package "%s" commit has been modified!', [Dep.Name]));
          WriteLn(Format('    Commit recorded in lockfile: %s', [Copy(LockCommit, 1, 10)]));
          WriteLn(Format('    Commit found on disk:       %s', [Copy(CurrentCommit, 1, 10)]));
        end
        else if (Pos('sha256-', LockIntegrity) = 1) and DirectoryExists(LocalDepDir) then
        begin
          ActualIntegrity := 'sha256-' + LowerCase(ComputePackageChecksum(LocalDepDir));
          if ActualIntegrity <> LockIntegrity then
          begin
            Inc(TamperCount);
            WriteLn(Format('  [DANGER - TAMPERING DETECTED] Package "%s" files modified on disk!', [Dep.Name]));
            WriteLn(Format('    Expected: %s', [LockIntegrity]));
            WriteLn(Format('    Got:      %s', [ActualIntegrity]));
          end
          else
            WriteLn(Format('  [OK] %s: Commit %s + SHA-256 intact (Secure TLS: %s)', [Dep.Name, Copy(CurrentCommit, 1, 10), BoolToStr(IsTls, 'Yes', 'No')]));
        end
        else
          WriteLn(Format('  [OK] %s: Commit %s verified intact (Secure TLS: %s)', [Dep.Name, Copy(CurrentCommit, 1, 10), BoolToStr(IsTls, 'Yes', 'No')]));
      end
      else if Dep.Path <> '' then
      begin
        WriteLn(Format('  [OK] %s: Local dependency at "%s" (Trusted local source)', [Dep.Name, Dep.Path]));
      end
      else
      begin
        if not HasLock then
        begin
          Inc(WarningsCount);
          WriteLn(Format('  [WARNING] Registry package "%s" is not recorded in "delsafe.lock".', [Dep.Name]));
        end
        else if not DirectoryExists(LocalDepDir) then
        begin
          Inc(WarningsCount);
          WriteLn(Format('  [WARNING] Registry package "%s" is not installed under ".delsafe/deps/%s". Run "delsafec build" to restore.', [Dep.Name, Dep.Name]));
        end
        else if (Pos('sha256-', LockIntegrity) <> 1) then
        begin
          Inc(WarningsCount);
          WriteLn(Format('  [WARNING] Registry package "%s" has placeholder/missing integrity ("%s"). Run "delsafec pkg update".', [Dep.Name, LockIntegrity]));
        end
        else
        begin
          ActualIntegrity := 'sha256-' + LowerCase(ComputePackageChecksum(LocalDepDir));
          if ActualIntegrity <> LockIntegrity then
          begin
            Inc(TamperCount);
            WriteLn(Format('  [DANGER - TAMPERING DETECTED] Registry package "%s" files modified on disk!', [Dep.Name]));
            WriteLn(Format('    Expected: %s', [LockIntegrity]));
            WriteLn(Format('    Got:      %s', [ActualIntegrity]));
          end
          else
            WriteLn(Format('  [OK] %s@%s: %s verified intact', [Dep.Name, LockCommit, Copy(LockIntegrity, 1, 23) + '...']));
        end;
      end;
    end;

    // 3. Transitive SemVer conflict detection
    Conflicts := TStringList.Create;
    try
      if CheckTransitiveSemVerConflicts(Config, Conflicts) then
      begin
        WriteLn('');
        for I := 0 to Conflicts.Count - 1 do
        begin
          Inc(TamperCount);
          WriteLn('  [SEMVER CONFLICT] ' + Conflicts[I]);
        end;
      end;
    finally
      Conflicts.Free;
    end;

    WriteLn('');
    WriteLn('--------------------------------------------------------');
    WriteLn(Format(' Results: %d packages audited | %d security/conflict issues | %d warnings', [Length(Config.Dependencies), TamperCount, WarningsCount]));
    if (TamperCount = 0) and (WarningsCount = 0) then
      WriteLn(' Status: SECURE ENVIRONMENT (DelSafe Verified)')
    else if TamperCount > 0 then
      WriteLn(' Status: AUDIT FAILED - TAMPERING OR SEMVER CONFLICT DETECTED!')
    else
      WriteLn(' Status: ATTENTION - WARNINGS DETECTED');
    WriteLn('========================================================');

    if TamperCount > 0 then
      raise Exception.CreateFmt('Security/compatibility audit failed with %d issue(s).', [TamperCount]);
  finally
    LockObj.Free;
  end;
end;

procedure HandleProjectList();
var
  Config: TDelSafeProjectConfig;
  I: Integer;
  Dep: TDelSafeDependency;
  Origem: string;
begin
  if not LoadProjectConfig(Config) then
    raise Exception.Create('No DelSafe project ("delsafe.json") found in the current directory.');

  WriteLn('========================================================');
  WriteLn(Format('  Project Dependencies: "%s" (v%s)', [Config.Name, Config.Version]));
  WriteLn('========================================================');
  if Length(Config.Dependencies) = 0 then
  begin
    WriteLn('  No dependencies installed.');
    WriteLn('  Tip: Use "delsafec pkg add <package>" to add one.');
  end
  else
  begin
    for I := 0 to High(Config.Dependencies) do
    begin
      Dep := Config.Dependencies[I];
      if Dep.GitUrl <> '' then
        Origem := 'Git: ' + Dep.GitUrl + ' (' + Dep.Version + ')'
      else if Dep.Path <> '' then
        Origem := 'Local: ' + Dep.Path
      else
        Origem := 'Version: ' + Dep.Version;

      WriteLn(Format('  • %-18s -> %s', [Dep.Name, Origem]));
    end;
  end;
  if Length(Config.SystemLibs) > 0 then
  begin
    WriteLn('');
    WriteLn('System C Libraries (pkg-config / MSYS2 / vcpkg):');
    for I := 0 to High(Config.SystemLibs) do
      WriteLn('  • ', Config.SystemLibs[I]);
    if Config.VcpkgTriplet <> '' then
      WriteLn('  vcpkg_triplet: ', Config.VcpkgTriplet);
  end;
  if Length(Config.PascalPackages) > 0 then
  begin
    WriteLn('');
    WriteLn('Free Pascal Packages (fppkg / Lazarus OPM):');
    for I := 0 to High(Config.PascalPackages) do
      WriteLn('  • ', Config.PascalPackages[I]);
  end;
  WriteLn('========================================================');
end;

procedure HandleProjectCleanCache();
var
  CacheDir: string;
begin
  CacheDir := GetDelSafeCacheDir;
  WriteLn('========================================================');
  WriteLn('  DelSafe Package Manager (delsafec pkg clean)            ');
  WriteLn('========================================================');
  WriteLn('Cleaning global package cache at: ' + CacheDir);
  if DirectoryExists(CacheDir) then
  begin
    DeleteDirectoryTree(CacheDir);
    ForceDirectories(CacheDir);
    WriteLn('[OK] Global cache cleaned successfully.');
  end
  else
    WriteLn('[OK] Cache was already empty.');
  WriteLn('========================================================');
end;

procedure HandleProjectClean();
var
  RootDir, Dummy: string;
  GenDir, BinDir, BuildCacheDir, CustomDir: string;
  Config: TDelSafeProjectConfig;
  HasConfig: Boolean;
begin
  if not FindProjectRoot(RootDir, Dummy) then
    RootDir := GetCurrentDir;

  HasConfig := LoadProjectConfig(Config);

  WriteLn('========================================================');
  WriteLn('  DelSafe Project Cleaner (delsafec clean)                ');
  WriteLn('========================================================');
  WriteLn('Cleaning build artifacts in: ' + RootDir);

  GenDir := RootDir + PathDelim + 'generated';
  if DirectoryExists(GenDir) then
  begin
    DeleteDirectoryTree(GenDir);
    WriteLn('  - generated/ ... [REMOVED]');
  end
  else
    WriteLn('  - generated/ ... [ALREADY CLEAN]');

  BinDir := RootDir + PathDelim + 'bin';
  if DirectoryExists(BinDir) then
  begin
    DeleteDirectoryTree(BinDir);
    WriteLn('  - bin/       ... [REMOVED]');
  end
  else
    WriteLn('  - bin/       ... [ALREADY CLEAN]');

  if HasConfig then
  begin
    if (Config.Outputs.PascalSrcDir <> '') and (Pos('src', LowerCase(Config.Outputs.PascalSrcDir)) = 0) then
    begin
      CustomDir := RootDir + PathDelim + Config.Outputs.PascalSrcDir;
      if DirectoryExists(CustomDir) then
      begin
        DeleteDirectoryTree(CustomDir);
        WriteLn('  • ' + Config.Outputs.PascalSrcDir + ' ... [REMOVED]');
      end;
    end;

    if (Config.Outputs.PascalUnitDir <> '') and (Pos('src', LowerCase(Config.Outputs.PascalUnitDir)) = 0) then
    begin
      CustomDir := RootDir + PathDelim + Config.Outputs.PascalUnitDir;
      if DirectoryExists(CustomDir) then
      begin
        DeleteDirectoryTree(CustomDir);
        WriteLn('  • ' + Config.Outputs.PascalUnitDir + ' ... [REMOVED]');
      end;
    end;

    if (Config.Outputs.CSrcDir <> '') and (Pos('src', LowerCase(Config.Outputs.CSrcDir)) = 0) then
    begin
      CustomDir := RootDir + PathDelim + Config.Outputs.CSrcDir;
      if DirectoryExists(CustomDir) then
      begin
        DeleteDirectoryTree(CustomDir);
        WriteLn('  • ' + Config.Outputs.CSrcDir + ' ... [REMOVED]');
      end;
    end;

    if (Config.Outputs.BinDir <> '') and (Config.Outputs.BinDir <> 'bin') and (Pos('src', LowerCase(Config.Outputs.BinDir)) = 0) then
    begin
      CustomDir := RootDir + PathDelim + Config.Outputs.BinDir;
      if DirectoryExists(CustomDir) then
      begin
        DeleteDirectoryTree(CustomDir);
        WriteLn('  • ' + Config.Outputs.BinDir + ' ... [REMOVED]');
      end;
    end;
  end;

  BuildCacheDir := RootDir + PathDelim + '.delsafe' + PathDelim + 'cache' + PathDelim + 'build';
  if DirectoryExists(BuildCacheDir) then
  begin
    DeleteDirectoryTree(BuildCacheDir);
    WriteLn('  - .delsafe/cache/build/ ... [REMOVED]');
  end;

  WriteLn('');
  WriteLn('SUCCESS! Project cleaned.');
  WriteLn('========================================================');
end;

end.
