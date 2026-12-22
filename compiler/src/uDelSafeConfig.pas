unit uDelSafeConfig;

{$mode objfpc}{$H+}

// =============================================================================
// uDelSafeConfig — Global & Project Toolchain Configuration (`delsafec config`)
// -----------------------------------------------------------------------------
// Purpose:        Reads and persists channel settings and toolchain path overrides
//                 in ~/.delsafe/config.json and project delsafe.json manifests.
// Inputs/Outputs: CLI keys/env vars/JSON configs -> resolved TConfiguredToolchain.
// Used by:        delsafec.lpr, uDelSafeToolchain, uDelSafeUpgrade
// Docs:           docs/compiler-guide/04_BACKENDS_AND_ABI.md
// =============================================================================

interface

uses
  SysUtils, Classes, fpjson, jsonparser;

type
  TConfiguredToolchain = record
    FPC: string;
    FPCSource: string;
    Pas2JS: string;
    Pas2JSSource: string;
    MSYS2: string;
    MSYS2Source: string;
    MSYS2Subsystem: string;
    MSYS2SubsystemSource: string;
    GCC: string;
    GCCSource: string;
    Clang: string;
    ClangSource: string;
    Zig: string;
    ZigSource: string;
    Docker: string;
    DockerSource: string;
    Vcpkg: string;
    VcpkgSource: string;
    GlobalConfigPath: string;
    ProjectConfigPath: string;
    WorkspaceConfigPath: string;
  end;

function GetUserHomeDir: string;
function GetDelSafeConfigDir: string;
function GetDelSafeConfigFilePath: string;
function FindNearestProjectManifest(const StartDir: string = ''): string;
function FindParentWorkspaceManifest(const MemberManifestPath: string): string;
function ExpandConfigPathValue(const RawVal, BaseDir: string): string;
function NormalizeToolchainKey(const RawKey: string; out CanonKey: string): Boolean;
function LoadEffectiveToolchainConfig(const StartDir: string = ''): TConfiguredToolchain;
function GetToolchainKeyValue(const Cfg: TConfiguredToolchain; const CanonKey: string; out Source: string): string;
function GetRawToolchainKeyFromFile(const FilePath, CanonKey: string): string;
function SetToolchainConfigKey(const FilePath, CanonKey, Value: string; out ErrorMsg: string): Boolean;
function UnsetToolchainConfigKey(const FilePath, CanonKey: string; out ErrorMsg: string): Boolean;
function ReadGlobalChannelSetting(out SourceLabel: string): string;
function SetGlobalChannelSetting(const NewChannel: string; out ErrorMsg: string): Boolean;
function GetCompilerExecutablePath: string;
function GetCompilerStdDir: string;

implementation

{$IFDEF UNIX}
uses
  BaseUnix;

function c_realpath(path: PAnsiChar; resolved_path: PAnsiChar): PAnsiChar; cdecl; external 'c' name 'realpath';
{$IFDEF DARWIN}
function _NSGetExecutablePath(buf: PAnsiChar; bufsize: PCardinal): LongInt; cdecl; external 'c' name '_NSGetExecutablePath';
{$ENDIF}

function ResolveRealPathUnix(const APath: string): string;
var
  Buf: array[0..4095] of AnsiChar;
  Res: PAnsiChar;
begin
  Result := APath;
  if APath = '' then Exit;
  FillChar(Buf[0], SizeOf(Buf), 0);
  Res := c_realpath(PAnsiChar(AnsiString(APath)), @Buf[0]);
  if Res <> nil then
    Result := string(StrPas(@Buf[0]));
end;
{$ENDIF}

function GetCompilerExecutablePath: string;
var
  Raw, Found: string;
  {$IFDEF DARWIN}
  MacBuf: array[0..4095] of AnsiChar;
  MacSize: Cardinal;
  {$ENDIF}
  {$IFDEF LINUX}
  LinuxExe: string;
  {$ENDIF}
begin
  {$IFDEF DARWIN}
  FillChar(MacBuf[0], SizeOf(MacBuf), 0);
  MacSize := SizeOf(MacBuf);
  if _NSGetExecutablePath(@MacBuf[0], @MacSize) = 0 then
  begin
    Raw := string(StrPas(@MacBuf[0]));
    if (Raw <> '') and FileExists(Raw) then
      Exit(ResolveRealPathUnix(Raw));
  end;
  {$ENDIF}

  {$IFDEF LINUX}
  LinuxExe := fpReadLink('/proc/self/exe');
  if (LinuxExe <> '') and FileExists(LinuxExe) then
    Exit(ResolveRealPathUnix(LinuxExe));
  {$ENDIF}

  Raw := ParamStr(0);
  if (Raw <> '') and (Pos(PathDelim, Raw) = 0) and (Pos('/', Raw) = 0) then
  begin
    Found := FileSearch(Raw, SysUtils.GetEnvironmentVariable('PATH'));
    if Found <> '' then
      Raw := Found;
  end;

  if (Raw <> '') and FileExists(Raw) then
  begin
    {$IFDEF UNIX}
    Result := ResolveRealPathUnix(ExpandFileName(Raw));
    {$ELSE}
    Result := ExpandFileName(Raw);
    {$ENDIF}
  end
  else
    Result := ExpandFileName(ParamStr(0));
end;

function GetCompilerStdDir: string;
var
  EnvDir, ExeDir, Cand: string;
begin
  EnvDir := Trim(SysUtils.GetEnvironmentVariable('DELSAFE_STD_DIR'));
  if (EnvDir <> '') and DirectoryExists(EnvDir) then
    Exit(ExpandFileName(EnvDir));

  ExeDir := ExtractFileDir(GetCompilerExecutablePath);

  Cand := ExpandFileName(ExeDir + PathDelim + '..' + PathDelim + 'std');
  if DirectoryExists(Cand) then
    Exit(Cand);

  Cand := ExpandFileName(ExeDir + PathDelim + 'std');
  if DirectoryExists(Cand) then
    Exit(Cand);

  Cand := GetDelSafeConfigDir;
  if Cand <> '' then
  begin
    Cand := ExpandFileName(Cand + PathDelim + 'std');
    if DirectoryExists(Cand) then
      Exit(Cand);
  end;

  Result := ExpandFileName(ExeDir + PathDelim + '..' + PathDelim + 'std');
end;

function GetUserHomeDir: string;
begin
  {$IFDEF MSWINDOWS}
  Result := Trim(SysUtils.GetEnvironmentVariable('USERPROFILE'));
  if Result = '' then
    Result := Trim(SysUtils.GetEnvironmentVariable('APPDATA'));
  {$ELSE}
  Result := Trim(SysUtils.GetEnvironmentVariable('HOME'));
  {$ENDIF}
end;

function GetDelSafeConfigDir: string;
var
  EnvDir, HomeDir: string;
begin
  EnvDir := Trim(SysUtils.GetEnvironmentVariable('DELSAFE_CONFIG_DIR'));
  if EnvDir <> '' then
    Exit(ExcludeTrailingPathDelimiter(ExpandFileName(EnvDir)));

  HomeDir := GetUserHomeDir;
  if HomeDir = '' then
    Result := ''
  else
    Result := IncludeTrailingPathDelimiter(HomeDir) + '.delsafe';
end;

function GetDelSafeConfigFilePath: string;
var
  ConfigDir: string;
begin
  ConfigDir := GetDelSafeConfigDir;
  if ConfigDir = '' then
    Result := ''
  else
    Result := ConfigDir + PathDelim + 'config.json';
end;

function FindNearestProjectManifest(const StartDir: string): string;
var
  Cur, Parent, Cand: string;
begin
  Result := '';
  Cur := Trim(StartDir);
  if Cur = '' then
    Cur := GetCurrentDir;
  Cur := ExcludeTrailingPathDelimiter(ExpandFileName(Cur));

  while Cur <> '' do
  begin
    Cand := Cur + PathDelim + 'delsafe.json';
    if FileExists(Cand) then
      Exit(Cand);
    Parent := ExcludeTrailingPathDelimiter(ExtractFileDir(Cur));
    if (Parent = '') or (Parent = Cur) then
      Break;
    Cur := Parent;
  end;
end;

function ManifestHasWorkspaceBlock(const ManifestPath: string): Boolean;
var
  SL: TStringList;
  JSON: TJSONData;
  Obj: TJSONObject;
  WsData: TJSONData;
begin
  Result := False;
  if (ManifestPath = '') or (not FileExists(ManifestPath)) then Exit;
  SL := TStringList.Create;
  JSON := nil;
  try
    try
      SL.LoadFromFile(ManifestPath);
      JSON := GetJSON(SL.Text);
      if (JSON <> nil) and (JSON.JSONType = jtObject) then
      begin
        Obj := TJSONObject(JSON);
        WsData := Obj.Find('workspace');
        Result := Assigned(WsData) and (WsData is TJSONObject);
      end;
    except
      Result := False;
    end;
  finally
    JSON.Free;
    SL.Free;
  end;
end;

function FindParentWorkspaceManifest(const MemberManifestPath: string): string;
var
  Cur, Parent, Cand: string;
begin
  Result := '';
  if Trim(MemberManifestPath) = '' then Exit;
  Cur := ExcludeTrailingPathDelimiter(ExtractFileDir(ExpandFileName(MemberManifestPath)));
  Parent := ExcludeTrailingPathDelimiter(ExtractFileDir(Cur));
  while (Parent <> '') and (Parent <> Cur) do
  begin
    Cand := Parent + PathDelim + 'delsafe.json';
    if FileExists(Cand) and ManifestHasWorkspaceBlock(Cand) then
      Exit(Cand);
    Cur := Parent;
    Parent := ExcludeTrailingPathDelimiter(ExtractFileDir(Cur));
  end;
end;

function ExpandConfigPathValue(const RawVal, BaseDir: string): string;
var
  S, HomeDir: string;
  IsRel: Boolean;
begin
  S := Trim(RawVal);
  if S = '' then Exit('');

  if (Length(S) >= 2) and (S[1] = '~') and ((S[2] = '/') or (S[2] = '\')) then
  begin
    HomeDir := GetUserHomeDir;
    if HomeDir <> '' then
      S := IncludeTrailingPathDelimiter(HomeDir) + Copy(S, 3, Length(S));
  end
  else if S = '~' then
  begin
    HomeDir := GetUserHomeDir;
    if HomeDir <> '' then
      S := HomeDir;
  end;

  IsRel := True;
  if (S[1] = '/') or (S[1] = '\') then
    IsRel := False
  else if (Length(S) >= 2) and (S[2] = ':') and (UpCase(S[1]) in ['A'..'Z']) then
    IsRel := False;

  if IsRel and (Trim(BaseDir) <> '') then
    Result := ExpandFileName(IncludeTrailingPathDelimiter(BaseDir) + S)
  else
    Result := ExpandFileName(S);
end;

function NormalizeToolchainKey(const RawKey: string; out CanonKey: string): Boolean;
var
  K: string;
begin
  CanonKey := '';
  K := LowerCase(Trim(RawKey));
  if Pos('toolchain.', K) = 1 then
    K := Copy(K, Length('toolchain.') + 1, Length(K));

  if (K = 'fpc') or (K = 'pas2js') or (K = 'msys2') or (K = 'msys2_subsystem') or
     (K = 'gcc') or (K = 'clang') or (K = 'zig') or (K = 'docker') or (K = 'vcpkg') then
  begin
    CanonKey := K;
    Exit(True);
  end;
  Result := False;
end;

procedure ApplyJsonToolchainObject(const JsonPath, SourcePrefix: string; var Cfg: TConfiguredToolchain);
var
  SL: TStringList;
  JSON: TJSONData;
  Obj, TcObj: TJSONObject;
  TcData: TJSONData;
  BaseDir: string;

  procedure ApplyField(const JsonKey: string; var DestVal, DestSrc: string; IsPath: Boolean);
  var
    RawVal, Expanded: string;
  begin
    if DestVal <> '' then Exit;
    RawVal := Trim(TcObj.Get(JsonKey, ''));
    if RawVal = '' then Exit;
    if IsPath then
      Expanded := ExpandConfigPathValue(RawVal, BaseDir)
    else
      Expanded := LowerCase(RawVal);
    if Expanded <> '' then
    begin
      DestVal := Expanded;
      DestSrc := SourcePrefix + ' (' + JsonPath + ')';
    end;
  end;
begin
  if (JsonPath = '') or (not FileExists(JsonPath)) then Exit;
  if SourcePrefix = 'project' then
    BaseDir := ExtractFileDir(ExpandFileName(JsonPath))
  else
    BaseDir := '';

  SL := TStringList.Create;
  JSON := nil;
  try
    try
      SL.LoadFromFile(JsonPath);
      JSON := GetJSON(SL.Text);
      if (JSON <> nil) and (JSON.JSONType = jtObject) then
      begin
        Obj := TJSONObject(JSON);
        TcData := Obj.Find('toolchain');
        if Assigned(TcData) and (TcData is TJSONObject) then
        begin
          TcObj := TJSONObject(TcData);
          ApplyField('fpc', Cfg.FPC, Cfg.FPCSource, True);
          ApplyField('pas2js', Cfg.Pas2JS, Cfg.Pas2JSSource, True);
          ApplyField('msys2', Cfg.MSYS2, Cfg.MSYS2Source, True);
          ApplyField('msys2_subsystem', Cfg.MSYS2Subsystem, Cfg.MSYS2SubsystemSource, False);
          ApplyField('gcc', Cfg.GCC, Cfg.GCCSource, True);
          ApplyField('clang', Cfg.Clang, Cfg.ClangSource, True);
          ApplyField('zig', Cfg.Zig, Cfg.ZigSource, True);
          ApplyField('docker', Cfg.Docker, Cfg.DockerSource, True);
          ApplyField('vcpkg', Cfg.Vcpkg, Cfg.VcpkgSource, True);
        end;
      end;
    except
      // Malformed JSON falls back gracefully
    end;
  finally
    JSON.Free;
    SL.Free;
  end;
end;

procedure ApplyEnvVarOverride(const EnvNames: array of string; IsPath: Boolean;
  var DestVal, DestSrc: string);
var
  I: Integer;
  Val: string;
begin
  if DestVal <> '' then Exit;
  for I := 0 to High(EnvNames) do
  begin
    Val := Trim(SysUtils.GetEnvironmentVariable(EnvNames[I]));
    if Val <> '' then
    begin
      if IsPath then
        DestVal := ExpandConfigPathValue(Val, '')
      else
        DestVal := LowerCase(Val);
      DestSrc := 'env (' + EnvNames[I] + ')';
      Exit;
    end;
  end;
end;

function LoadEffectiveToolchainConfig(const StartDir: string): TConfiguredToolchain;
begin
  Result := Default(TConfiguredToolchain);
  Result.GlobalConfigPath := GetDelSafeConfigFilePath;
  Result.ProjectConfigPath := FindNearestProjectManifest(StartDir);
  if Result.ProjectConfigPath <> '' then
    Result.WorkspaceConfigPath := FindParentWorkspaceManifest(Result.ProjectConfigPath);

  // 1. Environment variable overrides (highest priority)
  ApplyEnvVarOverride(['DELSAFE_FPC', 'FPC_EXE'], True, Result.FPC, Result.FPCSource);
  ApplyEnvVarOverride(['DELSAFE_PAS2JS', 'PAS2JS_EXE'], True, Result.Pas2JS, Result.Pas2JSSource);
  ApplyEnvVarOverride(['DELSAFE_MSYS2', 'MSYS2_ROOT'], True, Result.MSYS2, Result.MSYS2Source);
  ApplyEnvVarOverride(['DELSAFE_MSYS2_SUBSYSTEM'], False, Result.MSYS2Subsystem, Result.MSYS2SubsystemSource);
  ApplyEnvVarOverride(['DELSAFE_GCC', 'GCC_EXE'], True, Result.GCC, Result.GCCSource);
  ApplyEnvVarOverride(['DELSAFE_CLANG', 'CLANG_EXE'], True, Result.Clang, Result.ClangSource);
  ApplyEnvVarOverride(['DELSAFE_ZIG', 'ZIG_EXE'], True, Result.Zig, Result.ZigSource);
  ApplyEnvVarOverride(['DELSAFE_DOCKER', 'DOCKER_EXE'], True, Result.Docker, Result.DockerSource);
  ApplyEnvVarOverride(['DELSAFE_VCPKG', 'VCPKG_EXE', 'VCPKG_ROOT'], True, Result.Vcpkg, Result.VcpkgSource);

  // 2. Nearest project delsafe.json
  if Result.ProjectConfigPath <> '' then
    ApplyJsonToolchainObject(Result.ProjectConfigPath, 'project', Result);

  // 3. Enclosing workspace delsafe.json (if member project omitted keys)
  if Result.WorkspaceConfigPath <> '' then
    ApplyJsonToolchainObject(Result.WorkspaceConfigPath, 'project', Result);

  // 4. Global user config (~/.delsafe/config.json)
  if Result.GlobalConfigPath <> '' then
    ApplyJsonToolchainObject(Result.GlobalConfigPath, 'config', Result);
end;

function GetToolchainKeyValue(const Cfg: TConfiguredToolchain; const CanonKey: string; out Source: string): string;
begin
  Source := '';
  if CanonKey = 'fpc' then begin Result := Cfg.FPC; Source := Cfg.FPCSource; end
  else if CanonKey = 'pas2js' then begin Result := Cfg.Pas2JS; Source := Cfg.Pas2JSSource; end
  else if CanonKey = 'msys2' then begin Result := Cfg.MSYS2; Source := Cfg.MSYS2Source; end
  else if CanonKey = 'msys2_subsystem' then begin Result := Cfg.MSYS2Subsystem; Source := Cfg.MSYS2SubsystemSource; end
  else if CanonKey = 'gcc' then begin Result := Cfg.GCC; Source := Cfg.GCCSource; end
  else if CanonKey = 'clang' then begin Result := Cfg.Clang; Source := Cfg.ClangSource; end
  else if CanonKey = 'zig' then begin Result := Cfg.Zig; Source := Cfg.ZigSource; end
  else if CanonKey = 'docker' then begin Result := Cfg.Docker; Source := Cfg.DockerSource; end
  else if CanonKey = 'vcpkg' then begin Result := Cfg.Vcpkg; Source := Cfg.VcpkgSource; end
  else Result := '';
end;

function GetRawToolchainKeyFromFile(const FilePath, CanonKey: string): string;
var
  SL: TStringList;
  JSON: TJSONData;
  Obj, TcObj: TJSONObject;
  TcData: TJSONData;
begin
  Result := '';
  if (FilePath = '') or (not FileExists(FilePath)) then Exit;
  SL := TStringList.Create;
  JSON := nil;
  try
    try
      SL.LoadFromFile(FilePath);
      JSON := GetJSON(SL.Text);
      if (JSON <> nil) and (JSON.JSONType = jtObject) then
      begin
        Obj := TJSONObject(JSON);
        TcData := Obj.Find('toolchain');
        if Assigned(TcData) and (TcData is TJSONObject) then
        begin
          TcObj := TJSONObject(TcData);
          Result := Trim(TcObj.Get(CanonKey, ''));
        end;
      end;
    except
      Result := '';
    end;
  finally
    JSON.Free;
    SL.Free;
  end;
end;

function SetToolchainConfigKey(const FilePath, CanonKey, Value: string; out ErrorMsg: string): Boolean;
var
  Dir: string;
  SL: TStringList;
  JSON: TJSONData;
  Obj, TcObj: TJSONObject;
  TcData: TJSONData;
  Idx: Integer;
begin
  Result := False;
  ErrorMsg := '';
  if Trim(FilePath) = '' then
  begin
    ErrorMsg := 'Configuration file path could not be resolved.';
    Exit;
  end;
  Dir := ExtractFileDir(FilePath);
  if (Dir <> '') and (not DirectoryExists(Dir)) and (not ForceDirectories(Dir)) then
  begin
    ErrorMsg := Format('Could not create configuration directory "%s".', [Dir]);
    Exit;
  end;

  Obj := nil;
  JSON := nil;
  SL := TStringList.Create;
  try
    if FileExists(FilePath) then
    begin
      try
        SL.LoadFromFile(FilePath);
        JSON := GetJSON(SL.Text);
        if (JSON <> nil) and (JSON.JSONType = jtObject) then
          Obj := TJSONObject(JSON)
        else
        begin
          JSON.Free;
          JSON := nil;
        end;
      except
        JSON.Free;
        JSON := nil;
      end;
    end;
    if Obj = nil then
      Obj := TJSONObject.Create;

    TcData := Obj.Find('toolchain');
    if Assigned(TcData) and (TcData is TJSONObject) then
      TcObj := TJSONObject(TcData)
    else
    begin
      if Assigned(TcData) then
        Obj.Delete('toolchain');
      TcObj := TJSONObject.Create;
      Obj.Add('toolchain', TcObj);
    end;

    Idx := TcObj.IndexOfName(CanonKey);
    if Idx >= 0 then
      TcObj.Delete(Idx);
    TcObj.Add(CanonKey, Value);

    SL.Text := Obj.FormatJSON;
    SL.SaveToFile(FilePath);
    Result := True;
  except
    on E: Exception do
    begin
      ErrorMsg := E.Message;
      Result := False;
    end;
  end;
  if JSON <> nil then
    JSON.Free
  else if Obj <> nil then
    Obj.Free;
  SL.Free;
end;

function UnsetToolchainConfigKey(const FilePath, CanonKey: string; out ErrorMsg: string): Boolean;
var
  SL: TStringList;
  JSON: TJSONData;
  Obj, TcObj: TJSONObject;
  TcData: TJSONData;
  Idx: Integer;
begin
  Result := False;
  ErrorMsg := '';
  if (Trim(FilePath) = '') or (not FileExists(FilePath)) then
    Exit(True);

  Obj := nil;
  JSON := nil;
  SL := TStringList.Create;
  try
    SL.LoadFromFile(FilePath);
    JSON := GetJSON(SL.Text);
    if (JSON = nil) or (JSON.JSONType <> jtObject) then
    begin
      JSON.Free;
      SL.Free;
      Exit(True);
    end;
    Obj := TJSONObject(JSON);
    TcData := Obj.Find('toolchain');
    if Assigned(TcData) and (TcData is TJSONObject) then
    begin
      TcObj := TJSONObject(TcData);
      Idx := TcObj.IndexOfName(CanonKey);
      if Idx >= 0 then
      begin
        TcObj.Delete(Idx);
        if TcObj.Count = 0 then
          Obj.Delete('toolchain');
        SL.Text := Obj.FormatJSON;
        SL.SaveToFile(FilePath);
      end;
    end;
    Result := True;
  except
    on E: Exception do
    begin
      ErrorMsg := E.Message;
      Result := False;
    end;
  end;
  if JSON <> nil then
    JSON.Free
  else if Obj <> nil then
    Obj.Free;
  SL.Free;
end;

function ReadGlobalChannelSetting(out SourceLabel: string): string;
var
  EnvVal, ConfigPath, FileVal: string;
  SL: TStringList;
  JSON: TJSONData;
  Obj: TJSONObject;
begin
  Result := 'stable';
  SourceLabel := 'default';

  EnvVal := LowerCase(Trim(SysUtils.GetEnvironmentVariable('DELSAFE_CHANNEL')));
  if (EnvVal = 'stable') or (EnvVal = 'nightly') then
  begin
    Result := EnvVal;
    SourceLabel := 'env (DELSAFE_CHANNEL)';
    Exit;
  end;

  ConfigPath := GetDelSafeConfigFilePath;
  if (ConfigPath <> '') and FileExists(ConfigPath) then
  begin
    SL := TStringList.Create;
    JSON := nil;
    try
      try
        SL.LoadFromFile(ConfigPath);
        JSON := GetJSON(SL.Text);
        if (JSON <> nil) and (JSON.JSONType = jtObject) then
        begin
          Obj := TJSONObject(JSON);
          FileVal := LowerCase(Trim(Obj.Get('channel', '')));
          if (FileVal = 'stable') or (FileVal = 'nightly') then
          begin
            Result := FileVal;
            SourceLabel := ConfigPath;
          end;
        end;
      except
      end;
    finally
      JSON.Free;
      SL.Free;
    end;
  end;
end;

function SetGlobalChannelSetting(const NewChannel: string; out ErrorMsg: string): Boolean;
var
  Norm, ConfigDir, ConfigPath: string;
  SL: TStringList;
  JSON: TJSONData;
  Obj: TJSONObject;
  Idx: Integer;
begin
  Result := False;
  ErrorMsg := '';
  Norm := LowerCase(Trim(NewChannel));

  if (Norm <> 'stable') and (Norm <> 'nightly') then
  begin
    ErrorMsg := Format('Invalid channel "%s". Valid channels: stable, nightly.', [NewChannel]);
    Exit;
  end;

  ConfigDir := GetDelSafeConfigDir;
  ConfigPath := GetDelSafeConfigFilePath;
  if (ConfigDir = '') or (ConfigPath = '') then
  begin
    ErrorMsg := 'Could not determine user home directory for ~/.delsafe/config.json.';
    Exit;
  end;

  if not ForceDirectories(ConfigDir) then
  begin
    ErrorMsg := Format('Could not create configuration directory "%s".', [ConfigDir]);
    Exit;
  end;

  Obj := nil;
  JSON := nil;
  SL := TStringList.Create;
  try
    if FileExists(ConfigPath) then
    begin
      try
        SL.LoadFromFile(ConfigPath);
        JSON := GetJSON(SL.Text);
        if (JSON <> nil) and (JSON.JSONType = jtObject) then
          Obj := TJSONObject(JSON)
        else
        begin
          JSON.Free;
          JSON := nil;
        end;
      except
        JSON.Free;
        JSON := nil;
      end;
    end;

    if Obj = nil then
      Obj := TJSONObject.Create;

    Idx := Obj.IndexOfName('channel');
    if Idx >= 0 then
      Obj.Delete(Idx);
    Obj.Add('channel', Norm);

    SL.Text := Obj.FormatJSON;
    SL.SaveToFile(ConfigPath);
    Result := True;
  except
    on E: Exception do
    begin
      ErrorMsg := E.Message;
      Result := False;
    end;
  end;
  if JSON <> nil then
    JSON.Free
  else if Obj <> nil then
    Obj.Free;
  SL.Free;
end;

end.

