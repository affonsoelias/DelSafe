unit uDelSafeLSP;

{$mode objfpc}{$H+}
{$codepage utf8}

// =============================================================================
// uDelSafeLSP — Embedded Language Server Protocol (`delsafec lsp`)
// -----------------------------------------------------------------------------
// Purpose:        Provides live IDE diagnostics, completions, hover docs, F12
//                 definitions, references, inlay hints, signature help, outline,
//                 semantic tokens, formatting, and quick-fix code actions.
// Inputs/Outputs: JSON-RPC stdin messages <-> LSP responses/notifications.
// Used by:        delsafec.lpr (`--lsp` / `lsp`) & VS Code extension
// Docs:           docs/compiler-guide/05_TOOLING_ECOSYSTEM.md
//
// Section Map:
//   - Doc Store & JSON-RPC    : FindDocIndex, ReadLSPMessage, SendLSPMessage
//   - Workspace & Buffers     : FindLSPProjectConfig, CollectWorkspaceDelsFiles
//   - Intelligence Handlers   : HandleCompletion, HandleHover, HandleDefinition
//   - Refactor & Navigation   : HandleRename, HandleCodeAction, HandleReferences
//   - Rich Editor Signals     : HandleInlayHint, HandleSignatureHelp, SemanticTokens
//   - Main Event Loop         : RunDelSafeLSP
// =============================================================================

interface

uses
  SysUtils, Classes, Math, fpjson, jsonparser,
  uDelSafeTokens, uDelSafeLexer, uDelSafeAST, uDelSafeParser,
  uDelSafeTypeChecker, uDelSafeBorrowChecker, uDelSafeFormatter,
  uDelSafeCfg, uDelSafeProject, uDelSafeDiagnostics;

procedure RunDelSafeLSP;

implementation

type
  TDocumentRecord = record
    URI: string;
    Text: string;
    Version: Integer;
    AST: TASTModule;
    Diagnostics: TDiagnosticsBag;
  end;

var
  FDocuments: array of TDocumentRecord;
  FWorkspaceRoots: TStringList = nil;

function FindDocIndex(const AURI: string): Integer;
var
  I: Integer;
begin
  Result := -1;
  for I := 0 to High(FDocuments) do
    if FDocuments[I].URI = AURI then
      Exit(I);
end;

procedure SetDoc(const AURI, AText: string; AVersion: Integer);
var
  Idx: Integer;
begin
  Idx := FindDocIndex(AURI);
  if Idx < 0 then
  begin
    SetLength(FDocuments, Length(FDocuments) + 1);
    Idx := High(FDocuments);
    FDocuments[Idx].URI := AURI;
    FDocuments[Idx].AST := nil;
    FDocuments[Idx].Diagnostics := nil;
  end;
  FDocuments[Idx].Text := AText;
  FDocuments[Idx].Version := AVersion;
end;

procedure RemoveDoc(const AURI: string);
var
  Idx, I: Integer;
begin
  Idx := FindDocIndex(AURI);
  if Idx >= 0 then
  begin
    if Assigned(FDocuments[Idx].AST) then
      FreeAndNil(FDocuments[Idx].AST);
    if Assigned(FDocuments[Idx].Diagnostics) then
      FreeAndNil(FDocuments[Idx].Diagnostics);

    for I := Idx to High(FDocuments) - 1 do
      FDocuments[I] := FDocuments[I + 1];
    SetLength(FDocuments, Length(FDocuments) - 1);
  end;
end;

function ReadLSPMessage: RawByteString;
var
  HeaderBuf: string;
  C: Char;
  BytesRead: Integer;
  ContentLength, SepPos, Code, LineEndPos: Integer;
  LenStr: string;
  Payload: RawByteString;
begin
  Result := '';
  HeaderBuf := '';
  ContentLength := 0;

  // Read headers until empty CRLF CRLF sequence
  while True do
  begin
    BytesRead := FileRead(StdInputHandle, C, 1);
    if BytesRead <= 0 then Exit(''); // Stream closed
    HeaderBuf := HeaderBuf + C;
    if (Length(HeaderBuf) >= 4) and (Copy(HeaderBuf, Length(HeaderBuf) - 3, 4) = #13#10#13#10) then
      Break;
    if (Length(HeaderBuf) >= 2) and (Copy(HeaderBuf, Length(HeaderBuf) - 1, 2) = #10#10) then
      Break;
  end;

  SepPos := Pos('Content-Length:', HeaderBuf);
  if SepPos > 0 then
  begin
    LenStr := Copy(HeaderBuf, SepPos + 15, Length(HeaderBuf));
    LineEndPos := Pos(#13, LenStr);
    if LineEndPos = 0 then LineEndPos := Pos(#10, LenStr);
    if LineEndPos > 0 then
      LenStr := Copy(LenStr, 1, LineEndPos - 1);
    Val(Trim(LenStr), ContentLength, Code);
  end;

  if ContentLength <= 0 then Exit('');

  SetLength(Payload, ContentLength);
  BytesRead := 0;
  while BytesRead < ContentLength do
  begin
    Code := FileRead(StdInputHandle, Payload[BytesRead + 1], ContentLength - BytesRead);
    if Code <= 0 then Break;
    Inc(BytesRead, Code);
  end;

  SetCodePage(Payload, CP_UTF8, False);
  Result := Payload;
end;

procedure SendLSPMessage(const Payload: RawByteString);
var
  Header: RawByteString;
  Msg: RawByteString;
  Written, Total, Res: Integer;
begin
  Header := RawByteString(Format('Content-Length: %d'#13#10#13#10, [Length(Payload)]));
  Msg := Header + Payload;
  Total := Length(Msg);
  Written := 0;
  while Written < Total do
  begin
    Res := FileWrite(StdOutputHandle, Msg[Written + 1], Total - Written);
    if Res <= 0 then Break;
    Inc(Written, Res);
  end;
end;

procedure SendLSPResponse(Id: TJSONData; ResultData: TJSONData; ErrorData: TJSONData = nil);
var
  Resp: TJSONObject;
begin
  Resp := TJSONObject.Create;
  try
    Resp.Add('jsonrpc', '2.0');
    if Assigned(Id) then
      Resp.Add('id', Id.Clone)
    else
      Resp.Add('id', TJSONNull.Create);

    if Assigned(ErrorData) then
      Resp.Add('error', ErrorData)
    else if Assigned(ResultData) then
      Resp.Add('result', ResultData)
    else
      Resp.Add('result', TJSONNull.Create);

    SendLSPMessage(Resp.AsJSON);
  finally
    Resp.Free;
  end;
end;

procedure SendLSPNotification(const Method: string; Params: TJSONData);
var
  Notif: TJSONObject;
begin
  Notif := TJSONObject.Create;
  try
    Notif.Add('jsonrpc', '2.0');
    Notif.Add('method', Method);
    if Assigned(Params) then
      Notif.Add('params', Params);
    SendLSPMessage(Notif.AsJSON);
  finally
    Notif.Free;
  end;
end;

function URIToFilePath(const AURI: string): string;
var
  S: string;
  I, HexVal: Integer;
begin
  S := Trim(AURI);
  if Pos('file://', LowerCase(S)) = 1 then
    Delete(S, 1, 7);

  Result := '';
  I := 1;
  while I <= Length(S) do
  begin
    if (S[I] = '%') and (I + 2 <= Length(S)) then
    begin
      HexVal := StrToIntDef('$' + Copy(S, I + 1, 2), -1);
      if HexVal >= 0 then
      begin
        Result := Result + Chr(HexVal);
        Inc(I, 3);
        Continue;
      end;
    end;
    Result := Result + S[I];
    Inc(I);
  end;

  {$IFDEF WINDOWS}
  if (Length(Result) >= 3) and (Result[1] = '/') and (Result[3] = ':') then
    Delete(Result, 1, 1);
  Result := StringReplace(Result, '/', '\', [rfReplaceAll]);
  {$ENDIF}
end;

function FilePathToURI(const APath: string): string;
var
  Norm: string;
begin
  if Trim(APath) = '' then Exit('');
  Norm := StringReplace(ExpandFileName(APath), '\', '/', [rfReplaceAll]);
  {$IFDEF WINDOWS}
  if (Length(Norm) >= 2) and (Norm[2] = ':') then
    Result := 'file:///' + Norm
  else
    Result := 'file://' + Norm;
  {$ELSE}
  Result := 'file://' + Norm;
  {$ENDIF}
end;

function LSPCamelToSnake(const S: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    if (S[I] in ['A'..'Z']) and (I > 1) and (S[I - 1] <> '.') and
       (S[I - 1] <> '_') and (S[I - 1] <> '/') and (S[I - 1] <> '\') then
      Result := Result + '_' + LowerCase(S[I])
    else
      Result := Result + LowerCase(S[I]);
  end;
end;

function LSPExtractLastSegment(const S: string): string;
var
  I: Integer;
begin
  for I := Length(S) downto 1 do
    if S[I] = '.' then
      Exit(Copy(S, I + 1, Length(S)));
  Result := S;
end;

function FindLSPProjectConfig(const StartDir: string; out ProjConfig: TDelSafeProjectConfig): Boolean;
var
  Cur, Parent, Cand: string;
  I: Integer;
begin
  Result := False;
  Cur := ExcludeTrailingPathDelimiter(StartDir);
  while Cur <> '' do
  begin
    Cand := Cur + PathDelim + 'delsafe.json';
    if FileExists(Cand) then
      Exit(LoadProjectConfigFromFile(Cand, ProjConfig));
    Parent := ExcludeTrailingPathDelimiter(ExtractFileDir(Cur));
    if (Parent = '') or SameText(Parent, Cur) then Break;
    Cur := Parent;
  end;
  if Assigned(FWorkspaceRoots) then
  begin
    for I := 0 to FWorkspaceRoots.Count - 1 do
    begin
      Cand := ExcludeTrailingPathDelimiter(FWorkspaceRoots[I]) + PathDelim + 'delsafe.json';
      if FileExists(Cand) then
        Exit(LoadProjectConfigFromFile(Cand, ProjConfig));
    end;
  end;
  Result := LoadProjectConfig(ProjConfig);
end;

procedure AddWorkspaceRootPath(const DirPath: string);
var
  NormDir: string;
  I: Integer;
begin
  if not Assigned(FWorkspaceRoots) then Exit;
  if Trim(DirPath) = '' then Exit;
  NormDir := ExcludeTrailingPathDelimiter(ExpandFileName(DirPath));
  if not DirectoryExists(NormDir) then Exit;
  for I := 0 to FWorkspaceRoots.Count - 1 do
    if SameText(FWorkspaceRoots[I], NormDir) then Exit;
  FWorkspaceRoots.Add(NormDir);
end;

procedure CollectWorkspaceDelsFiles(OutFiles: TStringList);
const
  MaxFiles = 500;
var
  SeenDirs: TStringList;
  I: Integer;
  DocPath, NormFile: string;

  function HasFile(const P: string): Boolean;
  var
    K: Integer;
  begin
    Result := False;
    for K := 0 to OutFiles.Count - 1 do
      if SameText(OutFiles[K], P) then Exit(True);
  end;

  procedure ScanDir(const Dir: string);
  var
    SR: TSearchRec;
    SubDir, FilePath: string;
  begin
    if OutFiles.Count >= MaxFiles then Exit;
    if not DirectoryExists(Dir) then Exit;
    if FindFirst(IncludeTrailingPathDelimiter(Dir) + '*', faAnyFile, SR) = 0 then
    begin
      try
        repeat
          if OutFiles.Count >= MaxFiles then Break;
          if (SR.Name = '.') or (SR.Name = '..') then Continue;
          if (SR.Attr and faDirectory) <> 0 then
          begin
            if SameText(SR.Name, '.git') or SameText(SR.Name, '.delsafe') or
               SameText(SR.Name, 'bin') or SameText(SR.Name, 'generated') or
               SameText(SR.Name, 'node_modules') or SameText(SR.Name, 'vcpkg_installed') or
               SameText(SR.Name, 'build') or SameText(SR.Name, 'target') then
              Continue;
            SubDir := IncludeTrailingPathDelimiter(Dir) + SR.Name;
            ScanDir(SubDir);
          end
          else if SameText(ExtractFileExt(SR.Name), '.dels') then
          begin
            FilePath := ExpandFileName(IncludeTrailingPathDelimiter(Dir) + SR.Name);
            if not HasFile(FilePath) then
              OutFiles.Add(FilePath);
          end;
        until FindNext(SR) <> 0;
      finally
        FindClose(SR);
      end;
    end;
  end;
begin
  OutFiles.Clear;
  SeenDirs := TStringList.Create;
  try
    for I := 0 to High(FDocuments) do
    begin
      DocPath := URIToFilePath(FDocuments[I].URI);
      if (DocPath <> '') and FileExists(DocPath) then
      begin
        NormFile := ExpandFileName(DocPath);
        if not HasFile(NormFile) then
          OutFiles.Add(NormFile);
      end;
    end;

    if Assigned(FWorkspaceRoots) then
    begin
      for I := 0 to FWorkspaceRoots.Count - 1 do
        ScanDir(FWorkspaceRoots[I]);
    end;

    if (OutFiles.Count = 0) and (DirectoryExists(GetCurrentDir)) then
      ScanDir(GetCurrentDir);
  finally
    SeenDirs.Free;
  end;
  OutFiles.Sort;
end;

function FindLSPModuleFile(const ModName, BaseDir: string): string;
var
  Candidate, ExeDir, StdDir, DepDir, CacheDir, NormBase: string;
  RelPath, RelPathLower, RelPathSnake: string;
  CleanRelPath, CleanRelPathLower, CleanRelPathSnake: string;
  MemberDirs: TStringList;
  WsCfg: TDelSafeProjectConfig;
  ProjConfig: TDelSafeProjectConfig;
  I: Integer;

  function TryDirVariants(const Dir: string; UseClean: Boolean): string;
  var
    D, R1, R2, R3: string;
  begin
    Result := '';
    if Dir = '' then Exit;
    D := IncludeTrailingPathDelimiter(Dir);
    if UseClean then
    begin
      R1 := CleanRelPath;
      R2 := CleanRelPathLower;
      R3 := CleanRelPathSnake;
    end
    else
    begin
      R1 := RelPath;
      R2 := RelPathLower;
      R3 := RelPathSnake;
    end;
    if FileExists(D + R1 + '.dels') then Exit(D + R1 + '.dels');
    if FileExists(D + R2 + '.dels') then Exit(D + R2 + '.dels');
    if FileExists(D + R3 + '.dels') then Exit(D + R3 + '.dels');
  end;
begin
  Result := '';
  RelPath := StringReplace(ModName, '.', PathDelim, [rfReplaceAll]);
  RelPathLower := LowerCase(RelPath);
  RelPathSnake := StringReplace(LSPCamelToSnake(ModName), '.', PathDelim, [rfReplaceAll]);

  CleanRelPath := RelPath;
  CleanRelPathLower := RelPathLower;
  CleanRelPathSnake := RelPathSnake;
  if Pos('std' + PathDelim, RelPathLower) = 1 then
  begin
    CleanRelPath := Copy(RelPath, 5, Length(RelPath) - 4);
    CleanRelPathLower := Copy(RelPathLower, 5, Length(RelPathLower) - 4);
    CleanRelPathSnake := Copy(RelPathSnake, 5, Length(RelPathSnake) - 4);
  end;

  NormBase := BaseDir;
  if NormBase <> '' then NormBase := IncludeTrailingPathDelimiter(NormBase);

  // 1. Open document's directory & sibling std/
  Result := TryDirVariants(NormBase, False);
  if Result <> '' then Exit;
  if NormBase <> '' then
  begin
    Result := TryDirVariants(NormBase + 'std', True);
    if Result <> '' then Exit;
  end;

  // 2. Compiler std/ folder (bin/../std)
  ExeDir := ExtractFilePath(ParamStr(0));
  StdDir := ExpandFileName(ExeDir + '..' + PathDelim + 'std');
  Result := TryDirVariants(StdDir, True);
  if Result <> '' then Exit;

  // 3. Current working directory & cwd/std
  Result := TryDirVariants(GetCurrentDir, False);
  if Result <> '' then Exit;
  Result := TryDirVariants(GetCurrentDir + PathDelim + 'std', True);
  if Result <> '' then Exit;

  // 4. Nearest delsafe.json project paths, dependencies & global cache
  if FindLSPProjectConfig(NormBase, ProjConfig) then
  begin
    for I := 0 to High(ProjConfig.PathsDelSafe) do
    begin
      if Trim(ProjConfig.PathsDelSafe[I]) <> '' then
      begin
        Candidate := ExpandFileName(ProjConfig.RootDir + PathDelim + Trim(ProjConfig.PathsDelSafe[I]));
        Result := TryDirVariants(Candidate, False);
        if Result <> '' then Exit;
      end;
    end;

    Result := TryDirVariants(ProjConfig.RootDir + PathDelim + 'src', False);
    if Result <> '' then Exit;
    Result := TryDirVariants(ProjConfig.RootDir + PathDelim + 'std', True);
    if Result <> '' then Exit;

    for I := 0 to High(ProjConfig.Dependencies) do
    begin
      if ProjConfig.Dependencies[I].Path <> '' then
        DepDir := ExpandFileName(ProjConfig.RootDir + PathDelim + ProjConfig.Dependencies[I].Path)
      else
        DepDir := GetEffectiveDepsDir(ProjConfig, ProjConfig.Dependencies[I].Name);

      Result := TryDirVariants(DepDir, False);
      if Result <> '' then Exit;
      Result := TryDirVariants(DepDir + PathDelim + 'src', False);
      if Result <> '' then Exit;

      CacheDir := GetDelSafeCacheDir + PathDelim + ProjConfig.Dependencies[I].Name;
      Result := TryDirVariants(CacheDir, False);
      if Result <> '' then Exit;
      Result := TryDirVariants(CacheDir + PathDelim + 'src', False);
      if Result <> '' then Exit;
    end;

    if ProjConfig.HasWorkspace or (ProjConfig.WorkspaceRootDir <> '') then
    begin
      if ProjConfig.HasWorkspace then
        WsCfg := ProjConfig
      else if not LoadProjectConfigFromFile(ProjConfig.WorkspaceRootDir + PathDelim + 'delsafe.json', WsCfg, False) then
        WsCfg.HasWorkspace := False;

      if WsCfg.HasWorkspace then
      begin
        MemberDirs := TStringList.Create;
        try
          if ResolveWorkspaceMembers(WsCfg, MemberDirs, False) then
          begin
            for I := 0 to MemberDirs.Count - 1 do
            begin
              Result := TryDirVariants(MemberDirs[I], False);
              if Result <> '' then Exit;
              Result := TryDirVariants(MemberDirs[I] + PathDelim + 'src', False);
              if Result <> '' then Exit;
            end;
          end;
        finally
          MemberDirs.Free;
        end;
      end;
    end;
  end;
end;

function LoadLSPFileOrOpenBuffer(const FilePath: string): string;
var
  I: Integer;
  AbsPath, DocPath: string;
  SL: TStringList;
begin
  AbsPath := ExpandFileName(FilePath);
  for I := 0 to High(FDocuments) do
  begin
    DocPath := URIToFilePath(FDocuments[I].URI);
    if (DocPath <> '') and SameText(ExpandFileName(DocPath), AbsPath) then
      Exit(FDocuments[I].Text);
  end;
  SL := TStringList.Create;
  try
    SL.LoadFromFile(AbsPath);
    Result := SL.Text;
  finally
    SL.Free;
  end;
end;

procedure CollectLSPImports(TargetMod: TASTModule; const BaseDir: string;
                            Visited: TStringList; AllConsts, AllModVars,
                            AllTypes, AllTraits, AllImpls, AllFuncs: TFPList;
                            PascalImports: TStringList; ModuleFiles: TStringList);
var
  I, J, K: Integer;
  ModName, ModPath, ModSource, ExpectedName, LastSeg: string;
  SubLexer: TDelSafeLexer;
  SubParser: TDelSafeParser;
  SubMod: TASTModule;
  RecDecl: TASTRecordDecl;
  ImplDecl: TASTImplDecl;
begin
  for I := 0 to TargetMod.Imports.Count - 1 do
  begin
    ModName := TargetMod.Imports[I];
    if Visited.IndexOf(LowerCase(ModName)) >= 0 then Continue;

    ModPath := FindLSPModuleFile(ModName, BaseDir);
    if ModPath = '' then Continue;
    if Visited.IndexOf(LowerCase(ModPath)) >= 0 then Continue;

    Visited.Add(LowerCase(ModName));
    Visited.Add(LowerCase(ModPath));
    Visited.Add(LowerCase(LSPExtractLastSegment(ModName)));

    try
      ModSource := LoadLSPFileOrOpenBuffer(ModPath);
      SubLexer := TDelSafeLexer.Create(ModSource);
      SubParser := TDelSafeParser.Create(SubLexer);
      try
        SubMod := SubParser.ParseModule;
        if Assigned(ModuleFiles) and (SubMod.Name <> '') then
          ModuleFiles.Values[SubMod.Name] := ExpandFileName(ModPath);
        ApplyCfgToModule(SubMod, GetCurrentOSName, 'pascal', False, False);
        try
          CollectLSPImports(SubMod, ExtractFilePath(ModPath), Visited,
                            AllConsts, AllModVars, AllTypes, AllTraits, AllImpls, AllFuncs,
                            PascalImports, ModuleFiles);

          ExpectedName := ModName;
          LastSeg := LSPExtractLastSegment(ExpectedName);
          if (not SameText(SubMod.Name, ExpectedName)) and (not SameText(SubMod.Name, LastSeg)) then
            Continue;

          for J := 0 to SubMod.PascalImports.Count - 1 do
            if PascalImports.IndexOf(SubMod.PascalImports[J]) < 0 then
              PascalImports.Add(SubMod.PascalImports[J]);
          for J := 0 to SubMod.CImports.Count - 1 do
            if TargetMod.CImports.IndexOf(SubMod.CImports[J]) < 0 then
              TargetMod.CImports.Add(SubMod.CImports[J]);
          for J := 0 to SubMod.LinkDirectives.Count - 1 do
            if TargetMod.LinkDirectives.IndexOf(SubMod.LinkDirectives[J]) < 0 then
              TargetMod.LinkDirectives.Add(SubMod.LinkDirectives[J]);

          if SubMod.HasExplicitPub then
          begin
            for J := 0 to SubMod.Constants.Count - 1 do
              if not SubMod.Constants[J].HasExplicitVis then SubMod.Constants[J].IsPublic := False;
            for J := 0 to SubMod.ModuleVars.Count - 1 do
              if not SubMod.ModuleVars[J].HasExplicitVis then SubMod.ModuleVars[J].IsPublic := False;
            for J := 0 to SubMod.Types.Count - 1 do
              if not SubMod.Types[J].HasExplicitVis then SubMod.Types[J].IsPublic := False;
            for J := 0 to SubMod.Traits.Count - 1 do
              if not SubMod.Traits[J].HasExplicitVis then SubMod.Traits[J].IsPublic := False;
            for J := 0 to SubMod.Functions.Count - 1 do
              if not SubMod.Functions[J].HasExplicitVis then SubMod.Functions[J].IsPublic := False;
          end;

          for J := 0 to SubMod.Constants.Count - 1 do
            if SubMod.Constants[J].SourceModule = '' then SubMod.Constants[J].SourceModule := SubMod.Name;
          for J := 0 to SubMod.ModuleVars.Count - 1 do
            if SubMod.ModuleVars[J].SourceModule = '' then SubMod.ModuleVars[J].SourceModule := SubMod.Name;
          for J := 0 to SubMod.Types.Count - 1 do
          begin
            if SubMod.Types[J].SourceModule = '' then SubMod.Types[J].SourceModule := SubMod.Name;
            if SubMod.Types[J] is TASTRecordDecl then
            begin
              RecDecl := TASTRecordDecl(SubMod.Types[J]);
              for K := 0 to RecDecl.Fields.Count - 1 do
                if RecDecl.Fields[K].SourceModule = '' then
                  RecDecl.Fields[K].SourceModule := SubMod.Name;
            end;
          end;
          for J := 0 to SubMod.Traits.Count - 1 do
            if SubMod.Traits[J].SourceModule = '' then SubMod.Traits[J].SourceModule := SubMod.Name;
          for J := 0 to SubMod.Impls.Count - 1 do
          begin
            ImplDecl := TASTImplDecl(SubMod.Impls[J]);
            if ImplDecl.SourceModule = '' then ImplDecl.SourceModule := SubMod.Name;
            for K := 0 to ImplDecl.Methods.Count - 1 do
              if ImplDecl.Methods[K].SourceModule = '' then
                ImplDecl.Methods[K].SourceModule := SubMod.Name;
          end;
          for J := 0 to SubMod.Functions.Count - 1 do
            if SubMod.Functions[J].SourceModule = '' then SubMod.Functions[J].SourceModule := SubMod.Name;

          while SubMod.Constants.Count > 0 do
            AllConsts.Add(SubMod.Constants.Extract(SubMod.Constants[0]));
          while SubMod.ModuleVars.Count > 0 do
            AllModVars.Add(SubMod.ModuleVars.Extract(SubMod.ModuleVars[0]));
          while SubMod.Types.Count > 0 do
            AllTypes.Add(SubMod.Types.Extract(SubMod.Types[0]));
          while SubMod.Traits.Count > 0 do
            AllTraits.Add(SubMod.Traits.Extract(SubMod.Traits[0]));
          while SubMod.Impls.Count > 0 do
            AllImpls.Add(SubMod.Impls.Extract(SubMod.Impls[0]));
          while SubMod.Functions.Count > 0 do
            AllFuncs.Add(SubMod.Functions.Extract(SubMod.Functions[0]));
        finally
          SubMod.Free;
        end;
      finally
        SubParser.Free;
        SubLexer.Free;
      end;
    except
      // Ignore transient parse errors inside imported dependencies while typing
    end;
  end;
end;

procedure ResolveLSPImports(TargetMod: TASTModule; const BaseDir: string);
var
  Visited: TStringList;
  AllConsts, AllModVars, AllTypes, AllTraits, AllImpls, AllFuncs: TFPList;
  I: Integer;
begin
  if not Assigned(TargetMod) or (TargetMod.Imports.Count = 0) then Exit;
  Visited := TStringList.Create;
  AllConsts := TFPList.Create;
  AllModVars := TFPList.Create;
  AllTypes := TFPList.Create;
  AllTraits := TFPList.Create;
  AllImpls := TFPList.Create;
  AllFuncs := TFPList.Create;
  try
    if TargetMod.Name <> '' then
      Visited.Add(LowerCase(TargetMod.Name));
    if TargetMod.SourceFile <> '' then
      Visited.Add(LowerCase(ExpandFileName(TargetMod.SourceFile)));

    CollectLSPImports(TargetMod, BaseDir, Visited, AllConsts, AllModVars, AllTypes,
                      AllTraits, AllImpls, AllFuncs, TargetMod.PascalImports, TargetMod.ModuleFiles);

    for I := AllConsts.Count - 1 downto 0 do
      TargetMod.Constants.Insert(0, TASTNode(AllConsts[I]));
    for I := AllModVars.Count - 1 downto 0 do
      TargetMod.ModuleVars.Insert(0, TASTNode(AllModVars[I]));
    for I := AllTypes.Count - 1 downto 0 do
      TargetMod.Types.Insert(0, TASTNode(AllTypes[I]));
    for I := AllTraits.Count - 1 downto 0 do
      TargetMod.Traits.Insert(0, TASTNode(AllTraits[I]));
    for I := AllImpls.Count - 1 downto 0 do
      TargetMod.Impls.Insert(0, TASTNode(AllImpls[I]));
    for I := AllFuncs.Count - 1 downto 0 do
      TargetMod.Functions.Insert(0, TASTFunction(AllFuncs[I]));
  finally
    AllFuncs.Free;
    AllImpls.Free;
    AllTraits.Free;
    AllTypes.Free;
    AllModVars.Free;
    AllConsts.Free;
    Visited.Free;
  end;
end;

procedure ValidateAndPublishDiagnostics(const URI, SourceText: string);
var
  Lexer: TDelSafeLexer;
  Parser: TDelSafeParser;
  TypeChecker: TDelSafeTypeChecker;
  BorrowChecker: TDelSafeBorrowChecker;
  ModuleNode, ActiveAST: TASTModule;
  Bag: TDiagnosticsBag;
  Diag: TDelSafeDiagnostic;
  DiagsArr: TJSONArray;
  ParamsObj, DiagObj, RangeObj, StartPos, EndPos: TJSONObject;
  Idx, I, J: Integer;
  ErrLine, ErrCol, ErrEndCol: Integer;
  ErrMsg, ErrCode, DocPath, BaseDir: string;
begin
  DiagsArr := TJSONArray.Create;
  ModuleNode := nil;
  Bag := TDiagnosticsBag.Create(20);
  DocPath := URIToFilePath(URI);
  if DocPath <> '' then
    BaseDir := ExtractFilePath(DocPath)
  else
    BaseDir := IncludeTrailingPathDelimiter(GetCurrentDir);
  Idx := FindDocIndex(URI);

  try
    try
      Lexer := TDelSafeLexer.Create(SourceText);
      Parser := TDelSafeParser.Create(Lexer);
      try
        ModuleNode := Parser.ParseModule;
        if DocPath <> '' then
          ModuleNode.SourceFile := ExpandFileName(DocPath);
        ApplyCfgToModule(ModuleNode, GetCurrentOSName, 'pascal', False, False);
        ResolveLSPImports(ModuleNode, BaseDir);
      finally
        Parser.Free;
        Lexer.Free;
      end;

      // Cache AST in memory immediately for completion, hover, and go-to-definition
      if Idx >= 0 then
      begin
        if Assigned(FDocuments[Idx].AST) then FDocuments[Idx].AST.Free;
        FDocuments[Idx].AST := ModuleNode;
        ModuleNode := nil; // Ownership transferred to FDocuments
        ActiveAST := FDocuments[Idx].AST;
      end
      else
        ActiveAST := ModuleNode;

      TypeChecker := TDelSafeTypeChecker.Create;
      try
        TypeChecker.Diagnostics := Bag;
        TypeChecker.SourceFile := DocPath;
        TypeChecker.SourceText := SourceText;
        if Assigned(ActiveAST) then
        begin
          TypeChecker.CheckModule(ActiveAST);
          BorrowChecker := TDelSafeBorrowChecker.Create(TypeChecker.Symbols);
          try
            BorrowChecker.Diagnostics := Bag;
            BorrowChecker.SourceFile := DocPath;
            BorrowChecker.SourceText := SourceText;
            if not Bag.IsFull then
              BorrowChecker.CheckModule(ActiveAST);
          finally
            BorrowChecker.Free;
          end;
        end;
      finally
        TypeChecker.Free;
      end;

    except
      on E: EDelSafeBorrowError do
      begin
        Bag.Add(BuildEnrichedDiagnostic(E.Code, E.Message, DocPath, SourceText,
          Math.Max(1, E.Line), Math.Max(1, E.Col), E.MovedLine, E.MovedCol));
      end;
      on E: EDelSafeTypeError do
      begin
        Bag.Add(BuildEnrichedDiagnostic(E.Code, E.Message, DocPath, SourceText,
          Math.Max(1, E.Line), Math.Max(1, E.Col)));
      end;
      on E: EDelSafeParserError do
      begin
        Bag.Add(BuildEnrichedDiagnostic('E0001', E.Message, DocPath, SourceText,
          Math.Max(1, E.Line), Math.Max(1, E.Col)));
      end;
      on E: EDelSafeLexerError do
      begin
        Bag.Add(BuildEnrichedDiagnostic('E0000', E.Message, DocPath, SourceText,
          Math.Max(1, E.Line), Math.Max(1, E.Col)));
      end;
      on E: Exception do
      begin
        // Generic error
      end;
    end;

    for I := 0 to Bag.Count - 1 do
    begin
      Diag := Bag[I];
      ErrLine := Math.Max(1, Diag.Line);
      ErrCol := Math.Max(1, Diag.Col);
      ErrEndCol := Math.Max(ErrCol + 1, Diag.EndCol);
      ErrCode := Diag.Code;
      ErrMsg := Diag.Message;
      if (Diag.HelpLines <> nil) and (Diag.HelpLines.Count > 0) then
      begin
        for J := 0 to Math.Min(Diag.HelpLines.Count - 1, 1) do
          ErrMsg := ErrMsg + #10 + 'help: ' + Diag.HelpLines[J];
      end;

      DiagObj := TJSONObject.Create;
      RangeObj := TJSONObject.Create;
      StartPos := TJSONObject.Create(['line', ErrLine - 1, 'character', ErrCol - 1]);
      EndPos := TJSONObject.Create(['line', ErrLine - 1, 'character', ErrEndCol - 1]);
      RangeObj.Add('start', StartPos);
      RangeObj.Add('end', EndPos);
      DiagObj.Add('range', RangeObj);
      DiagObj.Add('severity', 1); // 1 = Error
      DiagObj.Add('code', ErrCode);
      DiagObj.Add('source', 'delsafe-lsp');
      DiagObj.Add('message', ErrMsg);
      DiagsArr.Add(DiagObj);
    end;

    if Idx >= 0 then
    begin
      if Assigned(FDocuments[Idx].Diagnostics) then
        FDocuments[Idx].Diagnostics.Free;
      FDocuments[Idx].Diagnostics := Bag;
      Bag := nil; // Ownership transferred to FDocuments
    end;
  finally
    if Assigned(Bag) then
      Bag.Free;
    if Assigned(ModuleNode) then
      ModuleNode.Free;
  end;

  ParamsObj := TJSONObject.Create;
  ParamsObj.Add('uri', URI);
  ParamsObj.Add('diagnostics', DiagsArr);
  SendLSPNotification('textDocument/publishDiagnostics', ParamsObj);
end;

function FormatFunctionSignature(Func: TASTFunction): string;
var
  I: Integer;
  ParamsStr: string;
  P: TASTParam;
begin
  ParamsStr := '';
  for I := 0 to Func.Params.Count - 1 do
  begin
    P := TASTParam(Func.Params[I]);
    if I > 0 then ParamsStr := ParamsStr + '; ';
    ParamsStr := ParamsStr + OwnershipToString(P.Ownership) + P.Name + ': ' + P.TypeName;
  end;
  if Func.IsProcedure then
    Result := Format('procedure %s(%s)', [Func.Name, ParamsStr])
  else
    Result := Format('function %s(%s) return %s', [Func.Name, ParamsStr, Func.ReturnType]);
end;

function HandleCompletion(Params: TJSONObject): TJSONArray;
var
  Items: TJSONArray;
  procedure AddItem(const LabelStr: string; Kind: Integer; const DetailStr: string = '');
  var
    Item: TJSONObject;
  begin
    Item := TJSONObject.Create;
    Item.Add('label', LabelStr);
    Item.Add('kind', Kind); // 14 = Keyword, 7 = Class/Type, 3 = Function, 8 = Interface/Trait
    if DetailStr <> '' then
      Item.Add('detail', DetailStr);
    Items.Add(Item);
  end;
var
  URI: string;
  Idx, I, J: Integer;
  ModNode: TASTModule;
  Func: TASTFunction;
  Rec: TASTRecordDecl;
  Enm: TASTEnumDecl;
  TraitDecl: TASTTraitDecl;
  ImplDecl: TASTImplDecl;
begin
  Items := TJSONArray.Create;

  // Fundamental keywords
  AddItem('module', 14, 'Module Declaration');
  AddItem('program', 14, 'Main Program Block');
  AddItem('interface', 14, 'Unit Public Interface Section');
  AddItem('implementation', 14, 'Unit Implementation Section');
  AddItem('initialization', 14, 'Unit Initialization Block');
  AddItem('finalization', 14, 'Unit Finalization Block');
  AddItem('import', 14, 'Import DelSafe Module');
  AddItem('extern', 14, 'Declare External C Function');
  AddItem('function', 14, 'Function Declaration (with return)');
  AddItem('procedure', 14, 'Procedure Declaration (no return)');
  AddItem('is', 14, 'Ada-style routine definition start');
  AddItem('contract', 14, 'Contracts Block (require / ensure)');
  AddItem('require', 14, 'Contract Pre-condition');
  AddItem('ensure', 14, 'Contract Post-condition');
  AddItem('type', 14, 'Types Section');
  AddItem('record', 14, 'Record Struct Type');
  AddItem('enum', 14, 'Algebraic Enum Type');
  AddItem('trait', 14, 'Trait / Interface Declaration');
  AddItem('impl', 14, 'Trait Implementation for Type');
  AddItem('for', 14, 'Association Clause (impl Trait for Type)');
  AddItem('var', 14, 'Mutable Variable');
  AddItem('let', 14, 'Immutable Binding');
  AddItem('begin', 14, 'Block Start');
  AddItem('end', 14, 'Block End');
  AddItem('if', 14, 'Conditional Branch');
  AddItem('then', 14, 'Then Clause');
  AddItem('else', 14, 'Else Clause');
  AddItem('while', 14, 'While Loop');
  AddItem('match', 14, 'Exhaustive Pattern Match');
  AddItem('case', 14, 'Match Case Arm');
  AddItem('return', 14, 'Function Return');

  // Ownership & Borrowing
  AddItem('borrow', 14, 'Immutable Borrow (Read-Only)');
  AddItem('take', 14, 'Ownership Transfer (Move)');
  AddItem('mut borrow', 14, 'Exclusive Mutable Borrow');
  AddItem('own', 14, 'Exclusive Ownership Modifier');

  // Primitive Types
  AddItem('Int8', 7, '8-bit signed integer');
  AddItem('Int16', 7, '16-bit signed integer');
  AddItem('Int32', 7, '32-bit signed integer');
  AddItem('Int64', 7, '64-bit signed integer');
  AddItem('UInt8', 7, '8-bit unsigned integer');
  AddItem('UInt16', 7, '16-bit unsigned integer');
  AddItem('UInt32', 7, '32-bit unsigned integer');
  AddItem('UInt64', 7, '64-bit unsigned integer');
  AddItem('Float32', 7, '32-bit floating-point');
  AddItem('Float64', 7, '64-bit floating-point');
  AddItem('Bool', 7, 'Boolean (true/false)');
  AddItem('String', 7, 'UTF-8 String');
  AddItem('Char', 7, 'Unicode Character');

  // Monads
  AddItem('Result', 7, 'Result<T, E> Monad');
  AddItem('Option', 7, 'Option<T> Monad');
  AddItem('Ok', 3, 'Success Constructor: Ok(value)');
  AddItem('Err', 3, 'Error Constructor: Err(error)');
  AddItem('Some', 3, 'Present Optional Constructor: Some(value)');
  AddItem('None', 14, 'Absent Value: None');
  AddItem('PrintLn', 3, 'Prints a formatted line to the console');

  // Symbols from current document
  if Assigned(Params) and Assigned(Params.Find('textDocument')) then
  begin
    URI := (Params.Find('textDocument') as TJSONObject).Get('uri', '');
    Idx := FindDocIndex(URI);
    if (Idx >= 0) and Assigned(FDocuments[Idx].AST) then
    begin
      ModNode := FDocuments[Idx].AST;

      // Records and Enums
      for I := 0 to ModNode.Types.Count - 1 do
      begin
        if ModNode.Types[I] is TASTRecordDecl then
        begin
          Rec := TASTRecordDecl(ModNode.Types[I]);
          AddItem(Rec.Name, 7, 'Module Record Type');
        end
        else if ModNode.Types[I] is TASTEnumDecl then
        begin
          Enm := TASTEnumDecl(ModNode.Types[I]);
          AddItem(Enm.Name, 7, 'Module Algebraic Enum');
        end;
      end;

      // Declared Traits
      for I := 0 to ModNode.Traits.Count - 1 do
      begin
        TraitDecl := TASTTraitDecl(ModNode.Traits[I]);
        AddItem(TraitDecl.Name, 8, 'Module Trait Declaration');
      end;

      // Module functions with full signatures
      for I := 0 to ModNode.Functions.Count - 1 do
      begin
        Func := TASTFunction(ModNode.Functions[I]);
        AddItem(Func.Name, 3, FormatFunctionSignature(Func));
      end;

      // Methods implemented in Impls (UFCS / Trait Methods)
      for I := 0 to ModNode.Impls.Count - 1 do
      begin
        ImplDecl := TASTImplDecl(ModNode.Impls[I]);
        for J := 0 to ImplDecl.Methods.Count - 1 do
        begin
          Func := TASTFunction(ImplDecl.Methods[J]);
          AddItem(Func.Name, 3, Format('%s (impl %s for %s)', [FormatFunctionSignature(Func), ImplDecl.TraitName, ImplDecl.TargetTypeName]));
        end;
      end;
    end;
  end;

  Result := Items;
end;

function GetWordAt(const Text: string; Line, Col: Integer): string;
var
  Lines: TStringList;
  L: string;
  StartPos, EndPos: Integer;
begin
  Result := '';
  Lines := TStringList.Create;
  try
    Lines.Text := Text;
    if (Line < 0) or (Line >= Lines.Count) then Exit('');
    L := Lines[Line];
    if (Col < 0) or (Col >= Length(L)) then Exit('');

    StartPos := Col + 1;
    while (StartPos > 1) and (L[StartPos - 1] in ['a'..'z', 'A'..'Z', '0'..'9', '_']) do
      Dec(StartPos);

    EndPos := Col + 1;
    while (EndPos <= Length(L)) and (L[EndPos] in ['a'..'z', 'A'..'Z', '0'..'9', '_']) do
      Inc(EndPos);

    Result := Copy(L, StartPos, EndPos - StartPos);
  finally
    Lines.Free;
  end;
end;

function HandleHover(Params: TJSONObject): TJSONObject;
var
  URI: string;
  PosObj: TJSONObject;
  Line, Col, Idx, I, J: Integer;
  Word: string;
  ModNode: TASTModule;
  Func: TASTFunction;
  Rec: TASTRecordDecl;
  Enm: TASTEnumDecl;
  TraitDecl: TASTTraitDecl;
  ImplDecl: TASTImplDecl;
  ParamNode: TASTParam;
  VarNode: TASTVarDecl;
  ContentsObj: TJSONObject;
  InfoText, SubText: string;
begin
  Result := nil;
  if not Assigned(Params) then Exit;
  URI := (Params.Find('textDocument') as TJSONObject).Get('uri', '');
  PosObj := Params.Find('position') as TJSONObject;
  if not Assigned(PosObj) then Exit;
  Line := PosObj.Get('line', 0);
  Col := PosObj.Get('character', 0);

  Idx := FindDocIndex(URI);
  if Idx < 0 then Exit;

  Word := GetWordAt(FDocuments[Idx].Text, Line, Col);
  if Word = '' then Exit;

  InfoText := '';

  // 1. Ownership and Concurrency Keywords
  if LowerCase(Word) = 'borrow' then
    InfoText := '**borrow (Immutable Borrow)**'#10#10 +
                'Grants read-only access to data without transferring ownership. Multiple concurrent readers allowed.'
  else if LowerCase(Word) = 'take' then
    InfoText := '**take (Ownership Transfer / Move)**'#10#10 +
                'Transfers ownership permanently. The source variable becomes invalid (*Use-After-Move* is prevented).'
  else if LowerCase(Word) = 'mut' then
    InfoText := '**mut (Exclusive Mutability)**'#10#10 +
                'When combined with `mut borrow`, enforces a single active writer at a time, preventing data races.'
  else if LowerCase(Word) = 'own' then
    InfoText := '**own (Memory Ownership)**'#10#10 +
                'Modifier that explicitly denotes ownership over a resource or memory pointer.'
  else if LowerCase(Word) = 'trait' then
    InfoText := '**trait (Interface / Type Contract)**'#10#10 +
                'Defines a set of method signatures and contractual rules that concrete types can implement via `impl Trait for Type`.'
  else if LowerCase(Word) = 'impl' then
    InfoText := '**impl (Trait Implementation)**'#10#10 +
                'Implements the methods and behavior required by a `trait` for a specific record type.'
  else if LowerCase(Word) = 'contract' then
    InfoText := '**contract (Formal Contract)**'#10#10 +
                'Specifies pre-conditions (`require`) and post-conditions (`ensure`) validated by the DelSafe compiler.'
  else if LowerCase(Word) = 'result' then
    InfoText := '**Result<T, E> (Success/Failure Monad)**'#10#10 +
                'Canonical type for fallible operations. Handle exhaustively with `match` (`Ok(v)` or `Err(e)`).'
  else if LowerCase(Word) = 'option' then
    InfoText := '**Option<T> (Optional Monad)**'#10#10 +
                'Eliminates null pointers (`nil`/`null`). Holds `Some(v)` when present or `None` when absent.';

  // 2. Search in current document AST
  if (InfoText = '') and Assigned(FDocuments[Idx].AST) then
  begin
    ModNode := FDocuments[Idx].AST;

    // Module functions
    for I := 0 to ModNode.Functions.Count - 1 do
    begin
      Func := TASTFunction(ModNode.Functions[I]);
      if SameText(Func.Name, Word) then
      begin
        InfoText := Format('```delsafe'#10'%s'#10'```', [FormatFunctionSignature(Func)]);
        if Func.Requires.Count > 0 then
          InfoText := InfoText + #10#10'**Contract (require):** Active validation pre-conditions.';
        if Func.Ensures.Count > 0 then
          InfoText := InfoText + #10#10'**Contract (ensure):** Active validation post-conditions.';
        Break;
      end;

      // Function parameters
      for J := 0 to Func.Params.Count - 1 do
      begin
        ParamNode := TASTParam(Func.Params[J]);
        if SameText(ParamNode.Name, Word) then
        begin
          InfoText := Format('```delsafe'#10'param %s%s: %s'#10'```'#10#10'*Parameter of function `%s`*',
            [OwnershipToString(ParamNode.Ownership), ParamNode.Name, ParamNode.TypeName, Func.Name]);
          Break;
        end;
      end;
      if InfoText <> '' then Break;

      // Local variables of function
      for J := 0 to Func.LocalVars.Count - 1 do
      begin
        VarNode := TASTVarDecl(Func.LocalVars[J]);
        if SameText(VarNode.Name, Word) then
        begin
          InfoText := Format('```delsafe'#10'var %s: %s'#10'```'#10#10'*Local variable of function `%s`*',
            [VarNode.Name, VarNode.TypeName, Func.Name]);
          Break;
        end;
      end;
      if InfoText <> '' then Break;
    end;

    // Module traits
    if InfoText = '' then
    begin
      for I := 0 to ModNode.Traits.Count - 1 do
      begin
        TraitDecl := TASTTraitDecl(ModNode.Traits[I]);
        if SameText(TraitDecl.Name, Word) then
        begin
          SubText := '';
          for J := 0 to TraitDecl.Methods.Count - 1 do
            SubText := SubText + '    ' + FormatFunctionSignature(TASTFunction(TraitDecl.Methods[J])) + ';'#10;
          InfoText := Format('```delsafe'#10'trait %s'#10'%send trait;'#10'```', [TraitDecl.Name, SubText]);
          Break;
        end;
      end;
    end;

    // Methods in Impls
    if InfoText = '' then
    begin
      for I := 0 to ModNode.Impls.Count - 1 do
      begin
        ImplDecl := TASTImplDecl(ModNode.Impls[I]);
        for J := 0 to ImplDecl.Methods.Count - 1 do
        begin
          Func := TASTFunction(ImplDecl.Methods[J]);
          if SameText(Func.Name, Word) then
          begin
            InfoText := Format('```delsafe'#10'%s'#10'```'#10#10'*Implementation of trait `%s` for type `%s`*',
              [FormatFunctionSignature(Func), ImplDecl.TraitName, ImplDecl.TargetTypeName]);
            Break;
          end;
        end;
        if InfoText <> '' then Break;
      end;
    end;

    // Records and Enums
    if InfoText = '' then
    begin
      for I := 0 to ModNode.Types.Count - 1 do
      begin
        if ModNode.Types[I] is TASTRecordDecl then
        begin
          Rec := TASTRecordDecl(ModNode.Types[I]);
          if SameText(Rec.Name, Word) then
          begin
            SubText := '';
            for J := 0 to Rec.Fields.Count - 1 do
              SubText := SubText + Format('    %s: %s;'#10, [TASTRecordField(Rec.Fields[J]).Name, TASTRecordField(Rec.Fields[J]).TypeName]);
            InfoText := Format('```delsafe'#10'type %s = record'#10'%send record;'#10'```', [Rec.Name, SubText]);
            Break;
          end;
        end
        else if ModNode.Types[I] is TASTEnumDecl then
        begin
          Enm := TASTEnumDecl(ModNode.Types[I]);
          if SameText(Enm.Name, Word) then
          begin
            SubText := '';
            for J := 0 to Enm.Variants.Count - 1 do
            begin
              if J > 0 then SubText := SubText + ','#10;
              SubText := SubText + '    ' + TASTEnumVariant(Enm.Variants[J]).Name;
            end;
            InfoText := Format('```delsafe'#10'type %s = enum'#10'%s'#10'end enum;'#10'```', [Enm.Name, SubText]);
            Break;
          end;
        end;
      end;
    end;

    // Main program variables
    if (InfoText = '') and Assigned(ModNode.ProgramBlock) then
    begin
      for I := 0 to ModNode.ProgramBlock.LocalVars.Count - 1 do
      begin
        VarNode := TASTVarDecl(ModNode.ProgramBlock.LocalVars[I]);
        if SameText(VarNode.Name, Word) then
        begin
          InfoText := Format('```delsafe'#10'var %s: %s'#10'```'#10#10'*Main program variable*',
            [VarNode.Name, VarNode.TypeName]);
          Break;
        end;
      end;
    end;
  end;

  if InfoText <> '' then
  begin
    Result := TJSONObject.Create;
    ContentsObj := TJSONObject.Create(['kind', 'markdown', 'value', InfoText]);
    Result.Add('contents', ContentsObj);
  end;
end;

function HandleDefinition(Params: TJSONObject): TJSONObject;
var
  URI: string;
  PosObj: TJSONObject;
  Line, Col, Idx, I, J, Pass: Integer;
  Word, DefSourceMod, TargetURI, MappedPath: string;
  ModNode: TASTModule;
  Func: TASTFunction;
  Rec: TASTRecordDecl;
  Enm: TASTEnumDecl;
  TraitDecl: TASTTraitDecl;
  ImplDecl: TASTImplDecl;
  DefLine, DefCol: Integer;
  RangeObj, StartPos, EndPos: TJSONObject;
begin
  Result := nil;
  if not Assigned(Params) or not Assigned(Params.Find('textDocument')) or not Assigned(Params.Find('position')) then Exit;
  URI := (Params.Find('textDocument') as TJSONObject).Get('uri', '');
  PosObj := Params.Find('position') as TJSONObject;
  if not Assigned(PosObj) then Exit;
  Line := PosObj.Get('line', 0);
  Col := PosObj.Get('character', 0);

  Idx := FindDocIndex(URI);
  if (Idx < 0) or not Assigned(FDocuments[Idx].AST) then Exit;

  Word := GetWordAt(FDocuments[Idx].Text, Line, Col);
  if Word = '' then Exit;

  DefLine := -1;
  DefCol := -1;
  DefSourceMod := '';
  ModNode := FDocuments[Idx].AST;

  // Pass 0 prefers definitions in the active module; Pass 1 falls back to imported modules
  for Pass := 0 to 1 do
  begin
    if DefLine >= 0 then Break;

    // 1. Search module functions
    for I := 0 to ModNode.Functions.Count - 1 do
    begin
      Func := TASTFunction(ModNode.Functions[I]);
      if ((Pass = 0) and (Func.SourceModule <> '')) or ((Pass = 1) and (Func.SourceModule = '')) then Continue;
      if SameText(Func.Name, Word) then
      begin
        DefLine := Func.Line - 1;
        DefCol := Func.Col - 1;
        DefSourceMod := Func.SourceModule;
        Break;
      end;
    end;

    // 2. Search Traits
    if DefLine < 0 then
    begin
      for I := 0 to ModNode.Traits.Count - 1 do
      begin
        TraitDecl := TASTTraitDecl(ModNode.Traits[I]);
        if ((Pass = 0) and (TraitDecl.SourceModule <> '')) or ((Pass = 1) and (TraitDecl.SourceModule = '')) then Continue;
        if SameText(TraitDecl.Name, Word) then
        begin
          DefLine := TraitDecl.Line - 1;
          DefCol := TraitDecl.Col - 1;
          DefSourceMod := TraitDecl.SourceModule;
          Break;
        end;
      end;
    end;

    // 3. Search Impl methods
    if DefLine < 0 then
    begin
      for I := 0 to ModNode.Impls.Count - 1 do
      begin
        ImplDecl := TASTImplDecl(ModNode.Impls[I]);
        for J := 0 to ImplDecl.Methods.Count - 1 do
        begin
          Func := TASTFunction(ImplDecl.Methods[J]);
          if ((Pass = 0) and (Func.SourceModule <> '')) or ((Pass = 1) and (Func.SourceModule = '')) then Continue;
          if SameText(Func.Name, Word) then
          begin
            DefLine := Func.Line - 1;
            DefCol := Func.Col - 1;
            DefSourceMod := Func.SourceModule;
            Break;
          end;
        end;
        if DefLine >= 0 then Break;
      end;
    end;

    // 4. Search Types (Records and Enums)
    if DefLine < 0 then
    begin
      for I := 0 to ModNode.Types.Count - 1 do
      begin
        if ModNode.Types[I] is TASTRecordDecl then
        begin
          Rec := TASTRecordDecl(ModNode.Types[I]);
          if ((Pass = 0) and (Rec.SourceModule <> '')) or ((Pass = 1) and (Rec.SourceModule = '')) then Continue;
          if SameText(Rec.Name, Word) then
          begin
            DefLine := Rec.Line - 1;
            DefCol := Rec.Col - 1;
            DefSourceMod := Rec.SourceModule;
            Break;
          end;
        end
        else if ModNode.Types[I] is TASTEnumDecl then
        begin
          Enm := TASTEnumDecl(ModNode.Types[I]);
          if ((Pass = 0) and (Enm.SourceModule <> '')) or ((Pass = 1) and (Enm.SourceModule = '')) then Continue;
          if SameText(Enm.Name, Word) then
          begin
            DefLine := Enm.Line - 1;
            DefCol := Enm.Col - 1;
            DefSourceMod := Enm.SourceModule;
            Break;
          end;
        end;
      end;
    end;
  end;

  if DefLine >= 0 then
  begin
    TargetURI := URI;
    if (DefSourceMod <> '') and Assigned(ModNode.ModuleFiles) then
    begin
      MappedPath := ModNode.ModuleFiles.Values[DefSourceMod];
      if MappedPath <> '' then
        TargetURI := FilePathToURI(MappedPath);
    end;
    Result := TJSONObject.Create;
    Result.Add('uri', TargetURI);
    RangeObj := TJSONObject.Create;
    StartPos := TJSONObject.Create(['line', DefLine, 'character', DefCol]);
    EndPos := TJSONObject.Create(['line', DefLine, 'character', DefCol + Length(Word)]);
    RangeObj.Add('start', StartPos);
    RangeObj.Add('end', EndPos);
    Result.Add('range', RangeObj);
  end;
end;

function HandleFormatting(Params: TJSONObject): TJSONArray;
var
  URI, SourceText, FormattedText: string;
  Idx, TotalLines, LastLineLen: Integer;
  Lines: TStringList;
  Item, RangeObj, StartPos, EndPos: TJSONObject;
begin
  Result := TJSONArray.Create;
  if not Assigned(Params) or not Assigned(Params.Find('textDocument')) then Exit;
  URI := (Params.Find('textDocument') as TJSONObject).Get('uri', '');
  Idx := FindDocIndex(URI);
  if Idx < 0 then Exit;

  SourceText := FDocuments[Idx].Text;
  FormattedText := TDelSafeFormatter.FormatSource(SourceText);
  if FormattedText = SourceText then Exit;

  Lines := TStringList.Create;
  try
    Lines.Text := SourceText;
    TotalLines := Math.Max(0, Lines.Count - 1);
    if Lines.Count > 0 then
      LastLineLen := Length(Lines[Lines.Count - 1])
    else
      LastLineLen := 0;
  finally
    Lines.Free;
  end;

  Item := TJSONObject.Create;
  RangeObj := TJSONObject.Create;
  StartPos := TJSONObject.Create(['line', 0, 'character', 0]);
  EndPos := TJSONObject.Create(['line', TotalLines, 'character', LastLineLen]);
  RangeObj.Add('start', StartPos);
  RangeObj.Add('end', EndPos);
  Item.Add('range', RangeObj);
  Item.Add('newText', FormattedText);
  Result.Add(Item);
end;

function HandleRename(Params: TJSONObject): TJSONObject;
var
  URI, SourceText, NewName, OldName: string;
  Line, CharPos, Idx: Integer;
  PosObj: TJSONObject;
  Lexer: TDelSafeLexer;
  Tok: TToken;
  ChangesObj, EditObj, RangeObj, StartPos, EndPos: TJSONObject;
  Arr: TJSONArray;
begin
  Result := nil;
  if not Assigned(Params) or not Assigned(Params.Find('textDocument')) then Exit;
  URI := (Params.Find('textDocument') as TJSONObject).Get('uri', '');
  NewName := Params.Get('newName', '');
  if NewName = '' then Exit;

  PosObj := Params.Find('position') as TJSONObject;
  if not Assigned(PosObj) then Exit;
  Line := PosObj.Get('line', 0);
  CharPos := PosObj.Get('character', 0);

  Idx := FindDocIndex(URI);
  if Idx < 0 then Exit;
  SourceText := FDocuments[Idx].Text;

  OldName := GetWordAt(SourceText, Line, CharPos);
  if OldName = '' then Exit;

  Arr := TJSONArray.Create;
  Lexer := TDelSafeLexer.Create(SourceText);
  try
    while True do
    begin
      Tok := Lexer.NextToken;
      if Tok.Kind = tokEOF then Break;
      if (Tok.Kind = tokIdentifier) and SameText(Tok.Value, OldName) then
      begin
        EditObj := TJSONObject.Create;
        RangeObj := TJSONObject.Create;
        StartPos := TJSONObject.Create(['line', Tok.Line - 1, 'character', Tok.Col - 1]);
        EndPos := TJSONObject.Create(['line', Tok.Line - 1, 'character', Tok.Col - 1 + Length(OldName)]);
        RangeObj.Add('start', StartPos);
        RangeObj.Add('end', EndPos);
        EditObj.Add('range', RangeObj);
        EditObj.Add('newText', NewName);
        Arr.Add(EditObj);
      end;
    end;
  finally
    Lexer.Free;
  end;

  ChangesObj := TJSONObject.Create;
  ChangesObj.Add(URI, Arr);
  Result := TJSONObject.Create;
  Result.Add('changes', ChangesObj);
end;

function HandleCodeAction(Params: TJSONObject): TJSONArray;
var
  URI, DiagMsg, DiagCode, TargetFile, TargetURI, SeenKey, LocalDocPath: string;
  ContextObj, DiagObj, ActionObj, EditObj, ChangesObj, TextEditObj, RangeObj, ParamRangeObj, PosObj, MatchedDiagObj: TJSONObject;
  DiagsArr, EditsArr: TJSONArray;
  DocIdx, I, J, K, LineStart0, LineEnd0, DiagLine0, CtxDiagLine0: Integer;
  Bag: TDiagnosticsBag;
  Diag: TDelSafeDiagnostic;
  Sug: TDiagSuggestion;
  EditItem: TDiagEdit;
  Matched, HasBorrowFallback: Boolean;
  SeenTitles: TStringList;
begin
  Result := TJSONArray.Create;
  if not Assigned(Params) or not Assigned(Params.Find('textDocument')) then Exit;
  URI := (Params.Find('textDocument') as TJSONObject).Get('uri', '');
  ContextObj := Params.Find('context') as TJSONObject;
  if not Assigned(ContextObj) then Exit;

  DiagsArr := ContextObj.Find('diagnostics') as TJSONArray;
  ParamRangeObj := Params.Find('range') as TJSONObject;
  LineStart0 := 0;
  LineEnd0 := 0;
  if Assigned(ParamRangeObj) then
  begin
    PosObj := ParamRangeObj.Find('start') as TJSONObject;
    if Assigned(PosObj) then LineStart0 := PosObj.Get('line', 0);
    PosObj := ParamRangeObj.Find('end') as TJSONObject;
    if Assigned(PosObj) then LineEnd0 := PosObj.Get('line', LineStart0);
  end;

  LocalDocPath := URIToFilePath(URI);
  DocIdx := FindDocIndex(URI);
  if (DocIdx >= 0) and Assigned(FDocuments[DocIdx].Diagnostics) then
  begin
    Bag := FDocuments[DocIdx].Diagnostics;
    SeenTitles := TStringList.Create;
    try
      for I := 0 to Bag.Count - 1 do
      begin
        Diag := Bag[I];
        if Length(Diag.Suggestions) = 0 then Continue;

        DiagLine0 := Math.Max(0, Diag.Line - 1);
        Matched := False;
        MatchedDiagObj := nil;

        if Assigned(DiagsArr) and (DiagsArr.Count > 0) then
        begin
          for J := 0 to DiagsArr.Count - 1 do
          begin
            if not (DiagsArr[J] is TJSONObject) then Continue;
            DiagObj := TJSONObject(DiagsArr[J]);
            DiagCode := DiagObj.Get('code', '');
            CtxDiagLine0 := DiagLine0;
            RangeObj := DiagObj.Find('range') as TJSONObject;
            if Assigned(RangeObj) then
            begin
              PosObj := RangeObj.Find('start') as TJSONObject;
              if Assigned(PosObj) then
                CtxDiagLine0 := PosObj.Get('line', DiagLine0);
            end;
            if (CtxDiagLine0 = DiagLine0) and ((DiagCode = '') or (DiagCode = Diag.Code)) then
            begin
              Matched := True;
              MatchedDiagObj := DiagObj;
              Break;
            end;
          end;
        end
        else if Assigned(ParamRangeObj) then
        begin
          if (DiagLine0 >= LineStart0) and (DiagLine0 <= LineEnd0) then
            Matched := True;
        end;

        if not Matched then Continue;

        for J := 0 to High(Diag.Suggestions) do
        begin
          Sug := Diag.Suggestions[J];
          if Length(Sug.Edits) = 0 then Continue;
          SeenKey := IntToStr(Diag.Line) + '|' + Sug.Title;
          if SeenTitles.IndexOf(SeenKey) >= 0 then Continue;
          SeenTitles.Add(SeenKey);

          ActionObj := TJSONObject.Create;
          ActionObj.Add('title', Sug.Title);
          ActionObj.Add('kind', 'quickfix');
          ActionObj.Add('isPreferred', Sug.Applicability = daMachineApplicable);
          if Assigned(MatchedDiagObj) then
            ActionObj.Add('diagnostics', TJSONArray.Create([MatchedDiagObj.Clone]));

          EditObj := TJSONObject.Create;
          ChangesObj := TJSONObject.Create;

          for K := 0 to High(Sug.Edits) do
          begin
            EditItem := Sug.Edits[K];
            TargetFile := EditItem.FilePath;
            if (TargetFile = '') or (LocalDocPath = '') or
               SameText(ExpandFileName(TargetFile), ExpandFileName(LocalDocPath)) then
              TargetURI := URI
            else
              TargetURI := FilePathToURI(TargetFile);

            if Assigned(ChangesObj.Find(TargetURI)) and (ChangesObj.Find(TargetURI) is TJSONArray) then
              EditsArr := TJSONArray(ChangesObj.Find(TargetURI))
            else
            begin
              EditsArr := TJSONArray.Create;
              ChangesObj.Add(TargetURI, EditsArr);
            end;

            TextEditObj := TJSONObject.Create;
            RangeObj := TJSONObject.Create;
            RangeObj.Add('start', TJSONObject.Create([
              'line', Math.Max(0, EditItem.StartLine - 1),
              'character', Math.Max(0, EditItem.StartCol - 1)]));
            RangeObj.Add('end', TJSONObject.Create([
              'line', Math.Max(0, EditItem.EndLine - 1),
              'character', Math.Max(0, EditItem.EndCol - 1)]));
            TextEditObj.Add('range', RangeObj);
            TextEditObj.Add('newText', EditItem.NewText);
            EditsArr.Add(TextEditObj);
          end;

          EditObj.Add('changes', ChangesObj);
          ActionObj.Add('edit', EditObj);
          Result.Add(ActionObj);
        end;
      end;
    finally
      SeenTitles.Free;
    end;
  end;

  if (Result.Count = 0) and Assigned(DiagsArr) then
  begin
    HasBorrowFallback := False;
    for I := 0 to DiagsArr.Count - 1 do
    begin
      if not (DiagsArr[I] is TJSONObject) then Continue;
      DiagObj := TJSONObject(DiagsArr[I]);
      DiagMsg := DiagObj.Get('message', '');
      DiagCode := DiagObj.Get('code', '');
      if (not HasBorrowFallback) and
         ((DiagCode = 'E0382') or (DiagCode = 'E0499') or (DiagCode = 'E0502') or (DiagCode = 'E0505') or
          (Pos('ownership', LowerCase(DiagMsg)) > 0) or (Pos('borrow', LowerCase(DiagMsg)) > 0)) then
      begin
        HasBorrowFallback := True;
        ActionObj := TJSONObject.Create;
        ActionObj.Add('title', 'Replace argument with "borrow" (Immutable Borrow)');
        ActionObj.Add('kind', 'quickfix');
        ActionObj.Add('isPreferred', True);
        Result.Add(ActionObj);
      end;
    end;
  end;
end;

function FormatOutlineRoutineDetail(Func: TASTFunction): string;
var
  I: Integer;
  ParamsStr, Prefix: string;
  P: TASTParam;
begin
  ParamsStr := '';
  for I := 0 to Func.Params.Count - 1 do
  begin
    P := TASTParam(Func.Params[I]);
    if I > 0 then ParamsStr := ParamsStr + '; ';
    ParamsStr := ParamsStr + OwnershipToString(P.Ownership) + P.Name + ': ' + P.TypeName;
  end;
  Prefix := '';
  if Func.IsExtern then Prefix := Prefix + 'extern ';
  if Func.IsAsync then Prefix := Prefix + 'async ';
  if Func.IsProcedure then
    Result := Format('%sprocedure(%s)', [Prefix, ParamsStr])
  else
    Result := Format('%sfunction(%s) -> %s', [Prefix, ParamsStr, Func.ReturnType]);
end;

function MakeLSPDocumentSymbol(const SymName, Detail: string; Kind: Integer;
                               StartLine1, StartCol1, EndLine1: Integer;
                               Children: TJSONArray; Lines: TStringList): TJSONObject;
var
  SelLine, StartC, SelEndC, StartL, EndL, EndChar, I: Integer;
  ChildObj, ChildRange, ChildStart, ChildEnd: TJSONObject;
  ChildStartL, ChildEndL, ChildEndC: Integer;
  RangeObj, SelRangeObj: TJSONObject;
begin
  SelLine := Math.Max(0, StartLine1 - 1);
  StartC := Math.Max(0, StartCol1 - 1);
  SelEndC := StartC + Math.Max(1, Length(SymName));
  StartL := SelLine;
  EndL := Math.Max(SelLine, EndLine1 - 1);

  if (EndL >= 0) and (EndL < Lines.Count) then
    EndChar := Length(Lines[EndL])
  else
    EndChar := SelEndC;

  if Assigned(Children) then
  begin
    for I := 0 to Children.Count - 1 do
    begin
      if not (Children[I] is TJSONObject) then Continue;
      ChildObj := TJSONObject(Children[I]);
      ChildRange := ChildObj.Find('range') as TJSONObject;
      if not Assigned(ChildRange) then Continue;
      ChildStart := ChildRange.Find('start') as TJSONObject;
      ChildEnd := ChildRange.Find('end') as TJSONObject;
      if Assigned(ChildStart) then
      begin
        ChildStartL := ChildStart.Get('line', StartL);
        if ChildStartL < StartL then
          StartL := ChildStartL;
      end;
      if Assigned(ChildEnd) then
      begin
        ChildEndL := ChildEnd.Get('line', EndL);
        ChildEndC := ChildEnd.Get('character', 0);
        if ChildEndL > EndL then
        begin
          EndL := ChildEndL;
          if (EndL >= 0) and (EndL < Lines.Count) then
            EndChar := Math.Max(Length(Lines[EndL]), ChildEndC)
          else
            EndChar := ChildEndC;
        end
        else if ChildEndL = EndL then
          EndChar := Math.Max(EndChar, ChildEndC);
      end;
    end;
  end;

  if EndL = SelLine then
    EndChar := Math.Max(EndChar, SelEndC);

  RangeObj := TJSONObject.Create;
  RangeObj.Add('start', TJSONObject.Create(['line', StartL, 'character', 0]));
  RangeObj.Add('end', TJSONObject.Create(['line', EndL, 'character', EndChar]));

  SelRangeObj := TJSONObject.Create;
  SelRangeObj.Add('start', TJSONObject.Create(['line', SelLine, 'character', StartC]));
  SelRangeObj.Add('end', TJSONObject.Create(['line', SelLine, 'character', SelEndC]));

  Result := TJSONObject.Create;
  Result.Add('name', SymName);
  if Detail <> '' then
    Result.Add('detail', Detail);
  Result.Add('kind', Kind);
  Result.Add('range', RangeObj);
  Result.Add('selectionRange', SelRangeObj);
  if Assigned(Children) then
  begin
    if Children.Count > 0 then
      Result.Add('children', Children)
    else
      Children.Free;
  end;
end;

procedure AddVarDeclSymbol(VD: TASTVarDecl; Dest: TJSONArray; Lines: TStringList);
var
  DetailStr: string;
begin
  if (not Assigned(VD)) or (Pos('__', VD.Name) = 1) then Exit;
  if not VD.IsMutable then
  begin
    if VD.TypeName <> '' then
      DetailStr := 'let: ' + VD.TypeName
    else
      DetailStr := 'let';
  end
  else
    DetailStr := VD.TypeName;

  Dest.Add(MakeLSPDocumentSymbol(VD.Name, DetailStr, 13, VD.Line, VD.Col, VD.EndLine, nil, Lines));
end;

procedure CollectStmtVarSymbols(Stmts: TASTNodeList; Dest: TJSONArray; Lines: TStringList);
var
  I, J: Integer;
  Node: TASTNode;
  VDS: TASTVarDeclStmt;
  IfS: TASTIfStmt;
  MS: TASTMatchStmt;
  MC: TASTMatchCase;
  TS: TASTTryStmt;
begin
  if not Assigned(Stmts) then Exit;
  for I := 0 to Stmts.Count - 1 do
  begin
    Node := Stmts[I];
    if Node is TASTVarDeclStmt then
    begin
      VDS := TASTVarDeclStmt(Node);
      for J := 0 to VDS.Decls.Count - 1 do
        AddVarDeclSymbol(TASTVarDecl(VDS.Decls[J]), Dest, Lines);
    end
    else if Node is TASTIfStmt then
    begin
      IfS := TASTIfStmt(Node);
      CollectStmtVarSymbols(IfS.ThenBranch, Dest, Lines);
      CollectStmtVarSymbols(IfS.ElseBranch, Dest, Lines);
    end
    else if Node is TASTWhileStmt then
      CollectStmtVarSymbols(TASTWhileStmt(Node).Body, Dest, Lines)
    else if Node is TASTForStmt then
      CollectStmtVarSymbols(TASTForStmt(Node).Body, Dest, Lines)
    else if Node is TASTRepeatStmt then
      CollectStmtVarSymbols(TASTRepeatStmt(Node).Body, Dest, Lines)
    else if Node is TASTMatchStmt then
    begin
      MS := TASTMatchStmt(Node);
      for J := 0 to MS.Cases.Count - 1 do
      begin
        MC := TASTMatchCase(MS.Cases[J]);
        CollectStmtVarSymbols(MC.Body, Dest, Lines);
      end;
    end
    else if Node is TASTTryStmt then
    begin
      TS := TASTTryStmt(Node);
      CollectStmtVarSymbols(TS.TryBody, Dest, Lines);
      CollectStmtVarSymbols(TS.ExceptBody, Dest, Lines);
    end
    else if Node is TASTUnsafeStmt then
      CollectStmtVarSymbols(TASTUnsafeStmt(Node).Body, Dest, Lines);
  end;
end;

function HandleDocumentSymbol(Params: TJSONObject): TJSONArray;
var
  URI, DocPath, DocText, DetailStr, ImplName, MethodName: string;
  Idx, I, J, K: Integer;
  ModNode, TempMod: TASTModule;
  Lexer: TDelSafeLexer;
  Parser: TDelSafeParser;
  SL, Lines: TStringList;
  TopSyms: TFPList;
  TopLines: array of Integer;
  TmpObj: TJSONObject;
  TmpLine: Integer;
  ChildArr, GrandChildren: TJSONArray;
  ConstDecl: TASTConstDecl;
  VarDecl: TASTVarDecl;
  RecDecl: TASTRecordDecl;
  RecField: TASTRecordField;
  EnumDecl: TASTEnumDecl;
  EnumVar: TASTEnumVariant;
  ArrDecl: TASTArrayDecl;
  SetDecl: TASTSetDecl;
  SubDecl: TASTSubrangeDecl;
  MapDecl: TASTMapDecl;
  AliasDecl: TASTTypeAliasDecl;
  TraitDecl: TASTTraitDecl;
  ImplDecl: TASTImplDecl;
  Func, MethodNode: TASTFunction;
  ProgBlock: TASTProgramBlock;

  procedure PushTopSym(Sym: TJSONObject);
  var
    R, S: TJSONObject;
    N: Integer;
  begin
    N := TopSyms.Count;
    TopSyms.Add(Sym);
    SetLength(TopLines, N + 1);
    R := Sym.Find('range') as TJSONObject;
    if Assigned(R) then
    begin
      S := R.Find('start') as TJSONObject;
      if Assigned(S) then
        TopLines[N] := S.Get('line', 0)
      else
        TopLines[N] := 0;
    end
    else
      TopLines[N] := 0;
  end;

  procedure AppendRoutineChildren(F: TASTFunction; Dest: TJSONArray);
  var
    VI: Integer;
  begin
    for VI := 0 to F.LocalVars.Count - 1 do
      AddVarDeclSymbol(TASTVarDecl(F.LocalVars[VI]), Dest, Lines);
    CollectStmtVarSymbols(F.Body, Dest, Lines);
  end;
begin
  Result := TJSONArray.Create;
  if not Assigned(Params) or not Assigned(Params.Find('textDocument')) then Exit;
  URI := (Params.Find('textDocument') as TJSONObject).Get('uri', '');
  if URI = '' then Exit;

  TempMod := nil;
  ModNode := nil;
  DocText := '';
  Idx := FindDocIndex(URI);
  if Idx >= 0 then
    DocText := FDocuments[Idx].Text
  else
  begin
    DocPath := URIToFilePath(URI);
    if (DocPath <> '') and FileExists(DocPath) then
    begin
      SL := TStringList.Create;
      try
        SL.LoadFromFile(DocPath);
        DocText := SL.Text;
      finally
        SL.Free;
      end;
    end;
  end;

  if DocText <> '' then
  begin
    Lexer := TDelSafeLexer.Create(DocText);
    Parser := TDelSafeParser.Create(Lexer);
    try
      try
        TempMod := Parser.ParseModule;
        ApplyCfgToModule(TempMod, GetCurrentOSName, 'pascal', False, False);
        ModNode := TempMod;
      except
        FreeAndNil(TempMod);
        ModNode := nil;
      end;
    finally
      Parser.Free;
      Lexer.Free;
    end;
  end;

  if (not Assigned(ModNode)) and (Idx >= 0) then
    ModNode := FDocuments[Idx].AST;

  if not Assigned(ModNode) then Exit;

  Lines := TStringList.Create;
  TopSyms := TFPList.Create;
  try
    Lines.Text := DocText;

    // 1. Constants
    for I := 0 to ModNode.Constants.Count - 1 do
    begin
      ConstDecl := TASTConstDecl(ModNode.Constants[I]);
      if ConstDecl.SourceModule <> '' then Continue;
      DetailStr := ConstDecl.DeclaredType;
      if DetailStr = '' then DetailStr := ConstDecl.TypeName;
      PushTopSym(MakeLSPDocumentSymbol(ConstDecl.Name, DetailStr, 14, ConstDecl.Line, ConstDecl.Col, ConstDecl.EndLine, nil, Lines));
    end;

    // 2. Module variables
    for I := 0 to ModNode.ModuleVars.Count - 1 do
    begin
      VarDecl := TASTVarDecl(ModNode.ModuleVars[I]);
      if (VarDecl.SourceModule <> '') or (Pos('__', VarDecl.Name) = 1) then Continue;
      if not VarDecl.IsMutable then
      begin
        if VarDecl.TypeName <> '' then DetailStr := 'let: ' + VarDecl.TypeName
        else DetailStr := 'let';
      end
      else
        DetailStr := VarDecl.TypeName;
      PushTopSym(MakeLSPDocumentSymbol(VarDecl.Name, DetailStr, 13, VarDecl.Line, VarDecl.Col, VarDecl.EndLine, nil, Lines));
    end;

    // 3. Type declarations
    for I := 0 to ModNode.Types.Count - 1 do
    begin
      if ModNode.Types[I].SourceModule <> '' then Continue;

      if ModNode.Types[I] is TASTRecordDecl then
      begin
        RecDecl := TASTRecordDecl(ModNode.Types[I]);
        ChildArr := TJSONArray.Create;
        for J := 0 to RecDecl.Fields.Count - 1 do
        begin
          RecField := TASTRecordField(RecDecl.Fields[J]);
          ChildArr.Add(MakeLSPDocumentSymbol(RecField.Name, RecField.TypeName, 8, RecField.Line, RecField.Col, RecField.EndLine, nil, Lines));
        end;
        if RecDecl.IsUnion then DetailStr := 'union' else DetailStr := 'record';
        PushTopSym(MakeLSPDocumentSymbol(RecDecl.Name, DetailStr, 23, RecDecl.Line, RecDecl.Col, RecDecl.EndLine, ChildArr, Lines));
      end
      else if ModNode.Types[I] is TASTEnumDecl then
      begin
        EnumDecl := TASTEnumDecl(ModNode.Types[I]);
        ChildArr := TJSONArray.Create;
        for J := 0 to EnumDecl.Variants.Count - 1 do
        begin
          EnumVar := TASTEnumVariant(EnumDecl.Variants[J]);
          DetailStr := '';
          if EnumVar.Fields.Count > 0 then
          begin
            DetailStr := '(';
            for K := 0 to EnumVar.Fields.Count - 1 do
            begin
              RecField := TASTRecordField(EnumVar.Fields[K]);
              if K > 0 then DetailStr := DetailStr + ', ';
              DetailStr := DetailStr + RecField.Name + ': ' + RecField.TypeName;
            end;
            DetailStr := DetailStr + ')';
          end;
          ChildArr.Add(MakeLSPDocumentSymbol(EnumVar.Name, DetailStr, 22, EnumVar.Line, EnumVar.Col, EnumVar.EndLine, nil, Lines));
        end;
        PushTopSym(MakeLSPDocumentSymbol(EnumDecl.Name, 'enum', 10, EnumDecl.Line, EnumDecl.Col, EnumDecl.EndLine, ChildArr, Lines));
      end
      else if ModNode.Types[I] is TASTArrayDecl then
      begin
        ArrDecl := TASTArrayDecl(ModNode.Types[I]);
        PushTopSym(MakeLSPDocumentSymbol(ArrDecl.Name, 'array of ' + ArrDecl.ElemType, 18, ArrDecl.Line, ArrDecl.Col, ArrDecl.EndLine, nil, Lines));
      end
      else if ModNode.Types[I] is TASTSetDecl then
      begin
        SetDecl := TASTSetDecl(ModNode.Types[I]);
        PushTopSym(MakeLSPDocumentSymbol(SetDecl.Name, 'set', 10, SetDecl.Line, SetDecl.Col, SetDecl.EndLine, nil, Lines));
      end
      else if ModNode.Types[I] is TASTSubrangeDecl then
      begin
        SubDecl := TASTSubrangeDecl(ModNode.Types[I]);
        PushTopSym(MakeLSPDocumentSymbol(SubDecl.Name, SubDecl.LowBound + '..' + SubDecl.HighBound, 5, SubDecl.Line, SubDecl.Col, SubDecl.EndLine, nil, Lines));
      end
      else if ModNode.Types[I] is TASTMapDecl then
      begin
        MapDecl := TASTMapDecl(ModNode.Types[I]);
        PushTopSym(MakeLSPDocumentSymbol(MapDecl.Name, 'map<' + MapDecl.KeyType + ', ' + MapDecl.ValType + '>', 19, MapDecl.Line, MapDecl.Col, MapDecl.EndLine, nil, Lines));
      end
      else if ModNode.Types[I] is TASTTypeAliasDecl then
      begin
        AliasDecl := TASTTypeAliasDecl(ModNode.Types[I]);
        PushTopSym(MakeLSPDocumentSymbol(AliasDecl.Name, '= ' + AliasDecl.TargetType, 5, AliasDecl.Line, AliasDecl.Col, AliasDecl.EndLine, nil, Lines));
      end;
    end;

    // 4. Traits
    for I := 0 to ModNode.Traits.Count - 1 do
    begin
      TraitDecl := TASTTraitDecl(ModNode.Traits[I]);
      if TraitDecl.SourceModule <> '' then Continue;
      ChildArr := TJSONArray.Create;
      for J := 0 to TraitDecl.Methods.Count - 1 do
      begin
        MethodNode := TASTFunction(TraitDecl.Methods[J]);
        ChildArr.Add(MakeLSPDocumentSymbol(MethodNode.Name, FormatOutlineRoutineDetail(MethodNode), 6, MethodNode.Line, MethodNode.Col, MethodNode.EndLine, nil, Lines));
      end;
      PushTopSym(MakeLSPDocumentSymbol(TraitDecl.Name, 'trait', 11, TraitDecl.Line, TraitDecl.Col, TraitDecl.EndLine, ChildArr, Lines));
    end;

    // 5. Impls
    for I := 0 to ModNode.Impls.Count - 1 do
    begin
      ImplDecl := TASTImplDecl(ModNode.Impls[I]);
      if ImplDecl.SourceModule <> '' then Continue;
      if ImplDecl.TraitName <> '' then
        ImplName := 'impl ' + ImplDecl.TraitName + ' for ' + ImplDecl.TargetTypeName
      else
        ImplName := 'impl ' + ImplDecl.TargetTypeName;
      ChildArr := TJSONArray.Create;
      if ImplDecl.Methods.Count > 0 then
      begin
        for J := 0 to ImplDecl.Methods.Count - 1 do
        begin
          MethodNode := TASTFunction(ImplDecl.Methods[J]);
          MethodName := MethodNode.OriginalName;
          if MethodName = '' then MethodName := MethodNode.Name;
          GrandChildren := TJSONArray.Create;
          AppendRoutineChildren(MethodNode, GrandChildren);
          ChildArr.Add(MakeLSPDocumentSymbol(MethodName, FormatOutlineRoutineDetail(MethodNode), 6, MethodNode.Line, MethodNode.Col, MethodNode.EndLine, GrandChildren, Lines));
        end;
      end
      else
      begin
        // Fallback if using a TypeChecker-mutated AST where Impl methods were moved into Functions
        for J := 0 to ModNode.Functions.Count - 1 do
        begin
          MethodNode := TASTFunction(ModNode.Functions[J]);
          if (MethodNode.SourceModule = '') and (MethodNode.OriginalName <> '') and
             (MethodNode.Line >= ImplDecl.Line) and (MethodNode.Line <= ImplDecl.EndLine) then
          begin
            GrandChildren := TJSONArray.Create;
            AppendRoutineChildren(MethodNode, GrandChildren);
            ChildArr.Add(MakeLSPDocumentSymbol(MethodNode.OriginalName, FormatOutlineRoutineDetail(MethodNode), 6, MethodNode.Line, MethodNode.Col, MethodNode.EndLine, GrandChildren, Lines));
          end;
        end;
      end;
      PushTopSym(MakeLSPDocumentSymbol(ImplName, '', 5, ImplDecl.Line, ImplDecl.Col, ImplDecl.EndLine, ChildArr, Lines));
    end;

    // 6. Functions & Procedures
    for I := 0 to ModNode.Functions.Count - 1 do
    begin
      Func := TASTFunction(ModNode.Functions[I]);
      if (Func.SourceModule <> '') or (Func.OriginalName <> '') then Continue;
      ChildArr := TJSONArray.Create;
      AppendRoutineChildren(Func, ChildArr);
      PushTopSym(MakeLSPDocumentSymbol(Func.Name, FormatOutlineRoutineDetail(Func), 12, Func.Line, Func.Col, Func.EndLine, ChildArr, Lines));
    end;

    // 7. Program Main block
    if Assigned(ModNode.ProgramBlock) and (ModNode.ProgramBlock.SourceModule = '') then
    begin
      ProgBlock := ModNode.ProgramBlock;
      ChildArr := TJSONArray.Create;
      for I := 0 to ProgBlock.LocalVars.Count - 1 do
        AddVarDeclSymbol(TASTVarDecl(ProgBlock.LocalVars[I]), ChildArr, Lines);
      CollectStmtVarSymbols(ProgBlock.Body, ChildArr, Lines);
      PushTopSym(MakeLSPDocumentSymbol('program ' + ProgBlock.Name, 'program', 2, ProgBlock.Line, ProgBlock.Col, ProgBlock.EndLine, ChildArr, Lines));
    end;

    // Sort top-level symbols in ascending source line order
    for I := 0 to TopSyms.Count - 2 do
      for J := I + 1 to TopSyms.Count - 1 do
        if TopLines[J] < TopLines[I] then
        begin
          TmpLine := TopLines[I];
          TopLines[I] := TopLines[J];
          TopLines[J] := TmpLine;
          TmpObj := TJSONObject(TopSyms[I]);
          TopSyms[I] := TopSyms[J];
          TopSyms[J] := TmpObj;
        end;

    for I := 0 to TopSyms.Count - 1 do
      Result.Add(TJSONObject(TopSyms[I]));
    TopSyms.Clear;
  finally
    for I := 0 to TopSyms.Count - 1 do
      TJSONObject(TopSyms[I]).Free;
    TopSyms.Free;
    Lines.Free;
    if Assigned(TempMod) then TempMod.Free;
  end;
end;

function MakeLSPRange(StartLine0, StartCol0, EndLine0, EndCol0: Integer): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('start', TJSONObject.Create(['line', Math.Max(0, StartLine0), 'character', Math.Max(0, StartCol0)]));
  Result.Add('end', TJSONObject.Create(['line', Math.Max(0, EndLine0), 'character', Math.Max(0, EndCol0)]));
end;

function MakeLSPLocation(const TargetURI: string; StartLine0, StartCol0, EndLine0, EndCol0: Integer): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('uri', TargetURI);
  Result.Add('range', MakeLSPRange(StartLine0, StartCol0, EndLine0, EndCol0));
end;

function OffsetForLSPPosition(const Text: string; TargetLine0, TargetCol0: Integer): Integer;
var
  I, CurLine, CurCol, Len: Integer;
begin
  Len := Length(Text);
  CurLine := 0;
  CurCol := 0;
  I := 1;
  while I <= Len do
  begin
    if (CurLine = TargetLine0) and (CurCol >= TargetCol0) then
      Exit(I);
    if Text[I] = #10 then
    begin
      if CurLine = TargetLine0 then
        Exit(I);
      Inc(CurLine);
      CurCol := 0;
    end
    else if Text[I] <> #13 then
      Inc(CurCol);
    Inc(I);
  end;
  Result := Len + 1;
end;

function FindLocalDeclInStmts(Stmts: TASTNodeList; const Word: string; out DeclLine1: Integer): Boolean;
var
  I, J: Integer;
  Node: TASTNode;
  VDS: TASTVarDeclStmt;
  VD: TASTVarDecl;
  IfS: TASTIfStmt;
  MS: TASTMatchStmt;
  MC: TASTMatchCase;
  TS: TASTTryStmt;
begin
  Result := False;
  DeclLine1 := -1;
  if not Assigned(Stmts) then Exit;
  for I := 0 to Stmts.Count - 1 do
  begin
    Node := Stmts[I];
    if Node is TASTVarDeclStmt then
    begin
      VDS := TASTVarDeclStmt(Node);
      for J := 0 to VDS.Decls.Count - 1 do
      begin
        VD := TASTVarDecl(VDS.Decls[J]);
        if SameText(VD.Name, Word) then
        begin
          DeclLine1 := VD.Line;
          Exit(True);
        end;
      end;
    end
    else if Node is TASTIfStmt then
    begin
      IfS := TASTIfStmt(Node);
      if FindLocalDeclInStmts(IfS.ThenBranch, Word, DeclLine1) then Exit(True);
      if FindLocalDeclInStmts(IfS.ElseBranch, Word, DeclLine1) then Exit(True);
    end
    else if Node is TASTWhileStmt then
    begin
      if FindLocalDeclInStmts(TASTWhileStmt(Node).Body, Word, DeclLine1) then Exit(True);
    end
    else if Node is TASTForStmt then
    begin
      if SameText(TASTForStmt(Node).VarName, Word) or
         ((TASTForStmt(Node).ValVarName <> '') and SameText(TASTForStmt(Node).ValVarName, Word)) then
      begin
        DeclLine1 := TASTForStmt(Node).Line;
        Exit(True);
      end;
      if FindLocalDeclInStmts(TASTForStmt(Node).Body, Word, DeclLine1) then Exit(True);
    end
    else if Node is TASTRepeatStmt then
    begin
      if FindLocalDeclInStmts(TASTRepeatStmt(Node).Body, Word, DeclLine1) then Exit(True);
    end
    else if Node is TASTMatchStmt then
    begin
      MS := TASTMatchStmt(Node);
      for J := 0 to MS.Cases.Count - 1 do
      begin
        MC := TASTMatchCase(MS.Cases[J]);
        if FindLocalDeclInStmts(MC.Body, Word, DeclLine1) then Exit(True);
      end;
    end
    else if Node is TASTTryStmt then
    begin
      TS := TASTTryStmt(Node);
      if FindLocalDeclInStmts(TS.TryBody, Word, DeclLine1) then Exit(True);
      if FindLocalDeclInStmts(TS.ExceptBody, Word, DeclLine1) then Exit(True);
    end
    else if Node is TASTUnsafeStmt then
    begin
      if FindLocalDeclInStmts(TASTUnsafeStmt(Node).Body, Word, DeclLine1) then Exit(True);
    end;
  end;
end;

function HandleReferences(Params: TJSONObject): TJSONArray;
var
  URI, DocPath, Word, FilePath, FileText, FileURI, DeclFile: string;
  Line0, Col0, Line1, Idx, I, J: Integer;
  PosObj, CtxObj: TJSONObject;
  IncludeDecl, IsLocal, SkippedDecl: Boolean;
  ScopeStartLine, ScopeEndLine, DeclLine1: Integer;
  ModNode: TASTModule;
  Func: TASTFunction;
  ImplDecl: TASTImplDecl;
  TraitDecl: TASTTraitDecl;
  Rec: TASTRecordDecl;
  Enm: TASTEnumDecl;
  ConstDecl: TASTConstDecl;
  VarDecl: TASTVarDecl;
  ParamNode: TASTParam;
  ProgBlock: TASTProgramBlock;
  WsFiles: TStringList;
  Lexer: TDelSafeLexer;
  Tok: TToken;

  function CheckRoutineLocal(F: TASTFunction): Boolean;
  var
    K: Integer;
  begin
    Result := False;
    if (F.SourceModule <> '') or (Line1 < F.Line) or ((F.EndLine > 0) and (Line1 > F.EndLine)) then Exit;
    for K := 0 to F.Params.Count - 1 do
    begin
      ParamNode := TASTParam(F.Params[K]);
      if SameText(ParamNode.Name, Word) then
      begin
        IsLocal := True;
        ScopeStartLine := F.Line;
        if F.EndLine > 0 then ScopeEndLine := F.EndLine else ScopeEndLine := MaxInt;
        DeclLine1 := ParamNode.Line;
        Exit(True);
      end;
    end;
    for K := 0 to F.LocalVars.Count - 1 do
    begin
      VarDecl := TASTVarDecl(F.LocalVars[K]);
      if SameText(VarDecl.Name, Word) then
      begin
        IsLocal := True;
        ScopeStartLine := F.Line;
        if F.EndLine > 0 then ScopeEndLine := F.EndLine else ScopeEndLine := MaxInt;
        DeclLine1 := VarDecl.Line;
        Exit(True);
      end;
    end;
    if FindLocalDeclInStmts(F.Body, Word, DeclLine1) then
    begin
      IsLocal := True;
      ScopeStartLine := F.Line;
      if F.EndLine > 0 then ScopeEndLine := F.EndLine else ScopeEndLine := MaxInt;
      Exit(True);
    end;
  end;

  function ResolveDeclFile(const SrcMod: string): string;
  var
    MP: string;
  begin
    Result := ExpandFileName(DocPath);
    if (SrcMod <> '') and Assigned(ModNode) and Assigned(ModNode.ModuleFiles) then
    begin
      MP := ModNode.ModuleFiles.Values[SrcMod];
      if MP <> '' then Result := ExpandFileName(MP);
    end;
  end;
begin
  Result := TJSONArray.Create;
  if not Assigned(Params) or not Assigned(Params.Find('textDocument')) or not Assigned(Params.Find('position')) then Exit;
  URI := (Params.Find('textDocument') as TJSONObject).Get('uri', '');
  PosObj := Params.Find('position') as TJSONObject;
  if not Assigned(PosObj) then Exit;
  Line0 := PosObj.Get('line', 0);
  Col0 := PosObj.Get('character', 0);
  Line1 := Line0 + 1;

  IncludeDecl := True;
  CtxObj := Params.Find('context') as TJSONObject;
  if Assigned(CtxObj) then
    IncludeDecl := CtxObj.Get('includeDeclaration', True);

  Idx := FindDocIndex(URI);
  if Idx < 0 then Exit;
  DocPath := URIToFilePath(URI);

  Word := GetWordAt(FDocuments[Idx].Text, Line0, Col0);
  if Word = '' then Exit;

  ModNode := FDocuments[Idx].AST;
  IsLocal := False;
  ScopeStartLine := 1;
  ScopeEndLine := MaxInt;
  DeclFile := '';
  DeclLine1 := -1;

  if Assigned(ModNode) then
  begin
    for I := 0 to ModNode.Functions.Count - 1 do
      if CheckRoutineLocal(TASTFunction(ModNode.Functions[I])) then Break;

    if not IsLocal then
    begin
      for I := 0 to ModNode.Impls.Count - 1 do
      begin
        ImplDecl := TASTImplDecl(ModNode.Impls[I]);
        if ImplDecl.SourceModule <> '' then Continue;
        for J := 0 to ImplDecl.Methods.Count - 1 do
          if CheckRoutineLocal(TASTFunction(ImplDecl.Methods[J])) then Break;
        if IsLocal then Break;
      end;
    end;

    if (not IsLocal) and Assigned(ModNode.ProgramBlock) then
    begin
      ProgBlock := ModNode.ProgramBlock;
      if (Line1 >= ProgBlock.Line) and ((ProgBlock.EndLine <= 0) or (Line1 <= ProgBlock.EndLine)) then
      begin
        for I := 0 to ProgBlock.LocalVars.Count - 1 do
        begin
          VarDecl := TASTVarDecl(ProgBlock.LocalVars[I]);
          if SameText(VarDecl.Name, Word) then
          begin
            IsLocal := True;
            ScopeStartLine := ProgBlock.Line;
            if ProgBlock.EndLine > 0 then ScopeEndLine := ProgBlock.EndLine else ScopeEndLine := MaxInt;
            DeclLine1 := VarDecl.Line;
            Break;
          end;
        end;
        if (not IsLocal) and FindLocalDeclInStmts(ProgBlock.Body, Word, DeclLine1) then
        begin
          IsLocal := True;
          ScopeStartLine := ProgBlock.Line;
          if ProgBlock.EndLine > 0 then ScopeEndLine := ProgBlock.EndLine else ScopeEndLine := MaxInt;
        end;
      end;
    end;
  end;

  if IsLocal then
  begin
    SkippedDecl := False;
    Lexer := TDelSafeLexer.Create(FDocuments[Idx].Text);
    try
      try
        while True do
        begin
          Tok := Lexer.NextToken;
          if Tok.Kind = tokEOF then Break;
          if (Tok.Line < ScopeStartLine) or (Tok.Line > ScopeEndLine) then Continue;
          if (Tok.Kind = tokIdentifier) and SameText(Tok.Value, Word) then
          begin
            if (not IncludeDecl) and (not SkippedDecl) and (Tok.Line = DeclLine1) then
            begin
              SkippedDecl := True;
              Continue;
            end;
            Result.Add(MakeLSPLocation(URI, Tok.Line - 1, Tok.Col - 1, Tok.Line - 1, Tok.Col - 1 + Length(Tok.Value)));
          end;
        end;
      except
      end;
    finally
      Lexer.Free;
    end;
    Exit;
  end;

  // Global / module-level declaration lookup for optional exclude of declaration
  if Assigned(ModNode) then
  begin
    for I := 0 to ModNode.Functions.Count - 1 do
    begin
      Func := TASTFunction(ModNode.Functions[I]);
      if SameText(Func.Name, Word) or ((Func.OriginalName <> '') and SameText(Func.OriginalName, Word)) then
      begin
        DeclLine1 := Func.Line;
        DeclFile := ResolveDeclFile(Func.SourceModule);
        Break;
      end;
    end;
    if DeclLine1 < 0 then
    begin
      for I := 0 to ModNode.Types.Count - 1 do
      begin
        if (ModNode.Types[I] is TASTRecordDecl) and SameText(TASTRecordDecl(ModNode.Types[I]).Name, Word) then
        begin
          Rec := TASTRecordDecl(ModNode.Types[I]);
          DeclLine1 := Rec.Line;
          DeclFile := ResolveDeclFile(Rec.SourceModule);
          Break;
        end
        else if (ModNode.Types[I] is TASTEnumDecl) and SameText(TASTEnumDecl(ModNode.Types[I]).Name, Word) then
        begin
          Enm := TASTEnumDecl(ModNode.Types[I]);
          DeclLine1 := Enm.Line;
          DeclFile := ResolveDeclFile(Enm.SourceModule);
          Break;
        end;
      end;
    end;
    if DeclLine1 < 0 then
    begin
      for I := 0 to ModNode.Traits.Count - 1 do
      begin
        TraitDecl := TASTTraitDecl(ModNode.Traits[I]);
        if SameText(TraitDecl.Name, Word) then
        begin
          DeclLine1 := TraitDecl.Line;
          DeclFile := ResolveDeclFile(TraitDecl.SourceModule);
          Break;
        end;
      end;
    end;
    if DeclLine1 < 0 then
    begin
      for I := 0 to ModNode.Constants.Count - 1 do
      begin
        ConstDecl := TASTConstDecl(ModNode.Constants[I]);
        if SameText(ConstDecl.Name, Word) then
        begin
          DeclLine1 := ConstDecl.Line;
          DeclFile := ResolveDeclFile(ConstDecl.SourceModule);
          Break;
        end;
      end;
    end;
  end;

  WsFiles := TStringList.Create;
  try
    CollectWorkspaceDelsFiles(WsFiles);
    if (DocPath <> '') and (WsFiles.IndexOf(ExpandFileName(DocPath)) < 0) then
      WsFiles.Add(ExpandFileName(DocPath));

    for I := 0 to WsFiles.Count - 1 do
    begin
      FilePath := WsFiles[I];
      try
        FileText := LoadLSPFileOrOpenBuffer(FilePath);
      except
        Continue;
      end;
      FileURI := FilePathToURI(FilePath);
      SkippedDecl := False;
      Lexer := TDelSafeLexer.Create(FileText);
      try
        try
          while True do
          begin
            Tok := Lexer.NextToken;
            if Tok.Kind = tokEOF then Break;
            if (Tok.Kind = tokIdentifier) and SameText(Tok.Value, Word) then
            begin
              if (not IncludeDecl) and (not SkippedDecl) and (DeclLine1 > 0) and
                 SameText(ExpandFileName(FilePath), DeclFile) and (Tok.Line = DeclLine1) then
              begin
                SkippedDecl := True;
                Continue;
              end;
              Result.Add(MakeLSPLocation(FileURI, Tok.Line - 1, Tok.Col - 1, Tok.Line - 1, Tok.Col - 1 + Length(Tok.Value)));
            end;
          end;
        except
        end;
      finally
        Lexer.Free;
      end;
    end;
  finally
    WsFiles.Free;
  end;
end;

function ResolveLSPCallee(ModNode: TASTModule; const Callee: string; ArgCount: Integer): TASTFunction;
var
  I, J: Integer;
  F, Fallback: TASTFunction;
  ImplDecl: TASTImplDecl;
  LastSeg: string;
begin
  Result := nil;
  Fallback := nil;
  if not Assigned(ModNode) then Exit;
  LastSeg := LSPExtractLastSegment(Callee);

  for I := 0 to ModNode.Functions.Count - 1 do
  begin
    F := TASTFunction(ModNode.Functions[I]);
    if SameText(F.Name, Callee) or
       ((F.OriginalName <> '') and SameText(F.OriginalName, Callee)) or
       SameText(F.Name, LastSeg) then
    begin
      if F.Params.Count = ArgCount then Exit(F);
      if Fallback = nil then Fallback := F;
    end;
  end;

  for I := 0 to ModNode.Impls.Count - 1 do
  begin
    ImplDecl := TASTImplDecl(ModNode.Impls[I]);
    for J := 0 to ImplDecl.Methods.Count - 1 do
    begin
      F := TASTFunction(ImplDecl.Methods[J]);
      if SameText(F.Name, Callee) or
         ((F.OriginalName <> '') and SameText(F.OriginalName, Callee)) or
         SameText(F.Name, LastSeg) then
      begin
        if F.Params.Count = ArgCount then Exit(F);
        if Fallback = nil then Fallback := F;
      end;
    end;
  end;

  Result := Fallback;
end;

function HandleInlayHint(Params: TJSONObject): TJSONArray;
var
  URI: string;
  Idx, I, J, RangeStart0, RangeEnd0: Integer;
  RangeObj, StartObj, EndObj: TJSONObject;
  ModNode: TASTModule;
  SeenKeys: TStringList;
  Func: TASTFunction;
  ImplDecl: TASTImplDecl;
  ProgBlock: TASTProgramBlock;

  procedure EmitHint(Line0, Col0: Integer; const LabelStr: string; Kind: Integer;
                     PadLeft, PadRight: Boolean; const KeyTag: string; const TooltipStr: string = '');
  var
    Key: string;
    HintObj, PosObj: TJSONObject;
  begin
    if (Line0 < RangeStart0) or (Line0 > RangeEnd0) or (Line0 < 0) or (Col0 < 0) then Exit;
    Key := KeyTag + ':' + IntToStr(Line0) + ':' + IntToStr(Col0) + ':' + LabelStr;
    if SeenKeys.IndexOf(Key) >= 0 then Exit;
    SeenKeys.Add(Key);

    HintObj := TJSONObject.Create;
    PosObj := TJSONObject.Create(['line', Line0, 'character', Col0]);
    HintObj.Add('position', PosObj);
    HintObj.Add('label', LabelStr);
    HintObj.Add('kind', Kind);
    HintObj.Add('paddingLeft', PadLeft);
    HintObj.Add('paddingRight', PadRight);
    if TooltipStr <> '' then
      HintObj.Add('tooltip', TJSONObject.Create(['kind', 'markdown', 'value', TooltipStr]));
    Result.Add(HintObj);
  end;

  procedure CheckVarDeclHint(VD: TASTVarDecl);
  begin
    if (not Assigned(VD)) or (VD.SourceModule <> '') or (Pos('__', VD.Name) = 1) then Exit;
    if (not VD.HasExplicitType) and (VD.TypeName <> '') and (VD.Line > 0) and (VD.Col > 0) then
      EmitHint(VD.Line - 1, VD.Col - 1 + Length(VD.Name), ': ' + VD.TypeName, 1, False, False,
               'type', 'Inferred type: `' + VD.TypeName + '`');
  end;

  procedure WalkExpr(E: TASTExpr);
  var
    K: Integer;
    CE: TASTCallExpr;
    BE: TASTBinaryExpr;
    ME: TASTMemberAccessExpr;
    IE: TASTIndexExpr;
    SE: TASTSetLiteralExpr;
    MPE: TASTMapLiteralExpr;
    IFE: TASTIfExpr;
    MAE: TASTMatchExpr;
    MC: TASTMatchCase;
    TPE: TASTTupleLiteralExpr;
    LE: TASTLambdaExpr;
    TargetFn: TASTFunction;
    CallArg: TASTCallArg;
    ParamNode: TASTParam;
    HasUfcsReceiver: Boolean;
    OwnCue, HintLbl: string;
  begin
    if not Assigned(E) then Exit;
    if E is TASTCallExpr then
    begin
      CE := TASTCallExpr(E);
      WalkExpr(CE.CalleeExpr);
      HasUfcsReceiver := CE.IsQualified and (CE.Args.Count > 0) and
                         ((TASTCallArg(CE.Args[0]).Line < CE.Line) or
                          ((TASTCallArg(CE.Args[0]).Line = CE.Line) and (TASTCallArg(CE.Args[0]).Col <= CE.Col)));
      TargetFn := ResolveLSPCallee(ModNode, CE.Callee, CE.Args.Count);
      if Assigned(TargetFn) and (TargetFn.Params.Count = CE.Args.Count) then
      begin
        for K := 0 to CE.Args.Count - 1 do
        begin
          CallArg := TASTCallArg(CE.Args[K]);
          ParamNode := TASTParam(TargetFn.Params[K]);
          if (K = 0) and HasUfcsReceiver then Continue;
          if (CallArg.FieldName <> '') or (CallArg.Line <= 0) or (CallArg.Col <= 0) then Continue;

          HintLbl := '';
          if ParamNode.Ownership <> owNone then
          begin
            OwnCue := Trim(OwnershipToString(ParamNode.Ownership));
            if CallArg.Ownership = owNone then
              HintLbl := OwnCue + ' ' + ParamNode.Name + ':'
            else
              HintLbl := ParamNode.Name + ':';
          end
          else if (CE.Args.Count >= 2) and
                  (not ((CallArg.Expr is TASTIdentifierExpr) and
                        SameText(TASTIdentifierExpr(CallArg.Expr).Name, ParamNode.Name))) then
          begin
            HintLbl := ParamNode.Name + ':';
          end;

          if HintLbl <> '' then
            EmitHint(CallArg.Line - 1, CallArg.Col - 1, HintLbl, 2, False, True, 'param',
                     Format('Parameter `%s%s: %s`', [OwnershipToString(ParamNode.Ownership), ParamNode.Name, ParamNode.TypeName]));
        end;
      end;

      for K := 0 to CE.Args.Count - 1 do
        WalkExpr(TASTCallArg(CE.Args[K]).Expr);
    end
    else if E is TASTBinaryExpr then
    begin
      BE := TASTBinaryExpr(E);
      WalkExpr(BE.Left);
      WalkExpr(BE.Right);
    end
    else if E is TASTUnaryExpr then
      WalkExpr(TASTUnaryExpr(E).Expr)
    else if E is TASTCastExpr then
      WalkExpr(TASTCastExpr(E).Expr)
    else if E is TASTAwaitExpr then
      WalkExpr(TASTAwaitExpr(E).Expr)
    else if E is TASTSpawnExpr then
      WalkExpr(TASTSpawnExpr(E).CallExpr)
    else if E is TASTMemberAccessExpr then
    begin
      ME := TASTMemberAccessExpr(E);
      WalkExpr(ME.Target);
    end
    else if E is TASTIndexExpr then
    begin
      IE := TASTIndexExpr(E);
      WalkExpr(IE.Target);
      for K := 0 to IE.Indices.Count - 1 do
        WalkExpr(TASTExpr(IE.Indices[K]));
    end
    else if E is TASTSetLiteralExpr then
    begin
      SE := TASTSetLiteralExpr(E);
      for K := 0 to SE.Elements.Count - 1 do
        WalkExpr(TASTExpr(SE.Elements[K]));
    end
    else if E is TASTMapLiteralExpr then
    begin
      MPE := TASTMapLiteralExpr(E);
      for K := 0 to MPE.Keys.Count - 1 do
      begin
        WalkExpr(TASTExpr(MPE.Keys[K]));
        WalkExpr(TASTExpr(MPE.Values[K]));
      end;
    end
    else if E is TASTIfExpr then
    begin
      IFE := TASTIfExpr(E);
      WalkExpr(IFE.Condition);
      WalkExpr(IFE.ThenExpr);
      WalkExpr(IFE.ElseExpr);
    end
    else if E is TASTMatchExpr then
    begin
      MAE := TASTMatchExpr(E);
      WalkExpr(MAE.Expr);
      for K := 0 to MAE.Cases.Count - 1 do
      begin
        MC := TASTMatchCase(MAE.Cases[K]);
        WalkExpr(MC.Guard);
        WalkExpr(MC.ValueExpr);
      end;
    end
    else if E is TASTTupleLiteralExpr then
    begin
      TPE := TASTTupleLiteralExpr(E);
      for K := 0 to TPE.Elements.Count - 1 do
        WalkExpr(TASTExpr(TPE.Elements[K]));
    end
    else if E is TASTLambdaExpr then
    begin
      LE := TASTLambdaExpr(E);
      WalkExpr(LE.BodyExpr);
    end;
  end;

  procedure WalkStmts(Stmts: TASTNodeList);
  var
    K, M: Integer;
    N: TASTNode;
    VDS: TASTVarDeclStmt;
    VD: TASTVarDecl;
    IfS: TASTIfStmt;
    WS: TASTWhileStmt;
    FS: TASTForStmt;
    RS: TASTRepeatStmt;
    MS: TASTMatchStmt;
    MC: TASTMatchCase;
    TS: TASTTryStmt;
  begin
    if not Assigned(Stmts) then Exit;
    for K := 0 to Stmts.Count - 1 do
    begin
      N := Stmts[K];
      if N is TASTVarDeclStmt then
      begin
        VDS := TASTVarDeclStmt(N);
        for M := 0 to VDS.Decls.Count - 1 do
        begin
          VD := TASTVarDecl(VDS.Decls[M]);
          CheckVarDeclHint(VD);
          WalkExpr(VD.InitialExpr);
        end;
      end
      else if N is TASTAssignStmt then
      begin
        WalkExpr(TASTAssignStmt(N).Target);
        WalkExpr(TASTAssignStmt(N).Expr);
      end
      else if N is TASTCallStmt then
        WalkExpr(TASTCallStmt(N).CallExpr)
      else if N is TASTExprStmt then
        WalkExpr(TASTExprStmt(N).Expr)
      else if N is TASTReturnStmt then
        WalkExpr(TASTReturnStmt(N).Expr)
      else if N is TASTRaiseStmt then
        WalkExpr(TASTRaiseStmt(N).Expr)
      else if N is TASTIfStmt then
      begin
        IfS := TASTIfStmt(N);
        WalkExpr(IfS.Condition);
        WalkStmts(IfS.ThenBranch);
        WalkStmts(IfS.ElseBranch);
      end
      else if N is TASTWhileStmt then
      begin
        WS := TASTWhileStmt(N);
        WalkExpr(WS.Condition);
        WalkStmts(WS.Body);
      end
      else if N is TASTForStmt then
      begin
        FS := TASTForStmt(N);
        WalkExpr(FS.StartExpr);
        WalkExpr(FS.EndExpr);
        WalkExpr(FS.CollectionExpr);
        WalkStmts(FS.Body);
      end
      else if N is TASTRepeatStmt then
      begin
        RS := TASTRepeatStmt(N);
        WalkExpr(RS.Condition);
        WalkStmts(RS.Body);
      end
      else if N is TASTMatchStmt then
      begin
        MS := TASTMatchStmt(N);
        WalkExpr(MS.Expr);
        for M := 0 to MS.Cases.Count - 1 do
        begin
          MC := TASTMatchCase(MS.Cases[M]);
          WalkExpr(MC.Guard);
          WalkExpr(MC.ValueExpr);
          WalkStmts(MC.Body);
        end;
      end
      else if N is TASTTryStmt then
      begin
        TS := TASTTryStmt(N);
        WalkStmts(TS.TryBody);
        WalkStmts(TS.ExceptBody);
      end
      else if N is TASTUnsafeStmt then
        WalkStmts(TASTUnsafeStmt(N).Body)
      else if N is TASTDeferStmt then
      begin
        if TASTDeferStmt(N).Stmt is TASTCallStmt then
          WalkExpr(TASTCallStmt(TASTDeferStmt(N).Stmt).CallExpr);
      end;
    end;
  end;

  procedure WalkRoutine(F: TASTFunction);
  var
    K: Integer;
  begin
    if (not Assigned(F)) or (F.SourceModule <> '') then Exit;
    for K := 0 to F.LocalVars.Count - 1 do
      CheckVarDeclHint(TASTVarDecl(F.LocalVars[K]));
    WalkStmts(F.Body);
  end;
begin
  Result := TJSONArray.Create;
  if not Assigned(Params) or not Assigned(Params.Find('textDocument')) then Exit;
  URI := (Params.Find('textDocument') as TJSONObject).Get('uri', '');
  Idx := FindDocIndex(URI);
  if (Idx < 0) or (not Assigned(FDocuments[Idx].AST)) then Exit;

  RangeStart0 := 0;
  RangeEnd0 := MaxInt;
  RangeObj := Params.Find('range') as TJSONObject;
  if Assigned(RangeObj) then
  begin
    StartObj := RangeObj.Find('start') as TJSONObject;
    EndObj := RangeObj.Find('end') as TJSONObject;
    if Assigned(StartObj) then RangeStart0 := StartObj.Get('line', 0);
    if Assigned(EndObj) then RangeEnd0 := EndObj.Get('line', MaxInt);
  end;

  ModNode := FDocuments[Idx].AST;
  SeenKeys := TStringList.Create;
  SeenKeys.Sorted := True;
  SeenKeys.Duplicates := dupIgnore;
  try
    for I := 0 to ModNode.ModuleVars.Count - 1 do
      CheckVarDeclHint(TASTVarDecl(ModNode.ModuleVars[I]));
    for I := 0 to ModNode.Functions.Count - 1 do
      WalkRoutine(TASTFunction(ModNode.Functions[I]));
    for I := 0 to ModNode.Impls.Count - 1 do
    begin
      ImplDecl := TASTImplDecl(ModNode.Impls[I]);
      if ImplDecl.SourceModule <> '' then Continue;
      for J := 0 to ImplDecl.Methods.Count - 1 do
        WalkRoutine(TASTFunction(ImplDecl.Methods[J]));
    end;
    if Assigned(ModNode.ProgramBlock) and (ModNode.ProgramBlock.SourceModule = '') then
    begin
      ProgBlock := ModNode.ProgramBlock;
      for I := 0 to ProgBlock.LocalVars.Count - 1 do
        CheckVarDeclHint(TASTVarDecl(ProgBlock.LocalVars[I]));
      WalkStmts(ProgBlock.Body);
    end;
  finally
    SeenKeys.Free;
  end;
end;

function HandleSignatureHelp(Params: TJSONObject): TJSONObject;
type
  TOpenFrame = record
    IsParen: Boolean;
    PosOffset: Integer;
    CommaCount: Integer;
  end;
var
  URI, TextStr, CalleeName, QualName: string;
  Line0, Col0, Idx, CursorOff, I, J, Depth, ScanP, WordEnd, ParenPos, ActiveParam: Integer;
  PosObj, SigObj, ParamObj: TJSONObject;
  SigsArr, ParamsArr: TJSONArray;
  ModNode: TASTModule;
  Func: TASTFunction;
  ImplDecl: TASTImplDecl;
  TraitDecl: TASTTraitDecl;
  P: TASTParam;
  Stack: array of TOpenFrame;
  InStr, InChar, InLineComment, InBlockComment, InBraceComment, Escaped, IsModuleOrType: Boolean;
  C, NextC: Char;

  procedure PushFrame(IsP: Boolean; Off: Integer);
  var
    N: Integer;
  begin
    N := Length(Stack);
    SetLength(Stack, N + 1);
    Stack[N].IsParen := IsP;
    Stack[N].PosOffset := Off;
    Stack[N].CommaCount := 0;
  end;

  procedure PopFrame(IsP: Boolean);
  var
    N: Integer;
  begin
    N := Length(Stack) - 1;
    while (N >= 0) and (Stack[N].IsParen <> IsP) do
      Dec(N);
    if N >= 0 then
      SetLength(Stack, N);
  end;

  function MakeBuiltinSig(const Lbl, DocStr: string; const ParamLbls: array of string): TJSONObject;
  var
    K: Integer;
    PA: TJSONArray;
  begin
    Result := TJSONObject.Create;
    Result.Add('label', Lbl);
    if DocStr <> '' then
      Result.Add('documentation', TJSONObject.Create(['kind', 'markdown', 'value', DocStr]));
    PA := TJSONArray.Create;
    for K := 0 to High(ParamLbls) do
      PA.Add(TJSONObject.Create(['label', ParamLbls[K]]));
    Result.Add('parameters', PA);
  end;
begin
  Result := nil;
  if not Assigned(Params) or not Assigned(Params.Find('textDocument')) or not Assigned(Params.Find('position')) then Exit;
  URI := (Params.Find('textDocument') as TJSONObject).Get('uri', '');
  PosObj := Params.Find('position') as TJSONObject;
  if not Assigned(PosObj) then Exit;
  Line0 := PosObj.Get('line', 0);
  Col0 := PosObj.Get('character', 0);

  Idx := FindDocIndex(URI);
  if Idx < 0 then Exit;
  TextStr := FDocuments[Idx].Text;
  CursorOff := OffsetForLSPPosition(TextStr, Line0, Col0);

  SetLength(Stack, 0);
  InStr := False;
  InChar := False;
  InLineComment := False;
  InBlockComment := False;
  InBraceComment := False;
  Escaped := False;
  I := 1;
  while (I <= Length(TextStr)) and (I < CursorOff) do
  begin
    C := TextStr[I];
    if I < Length(TextStr) then NextC := TextStr[I + 1] else NextC := #0;

    if InLineComment then
    begin
      if C = #10 then InLineComment := False;
    end
    else if InBlockComment then
    begin
      if (C = '*') and (NextC = '/') then
      begin
        InBlockComment := False;
        Inc(I);
      end;
    end
    else if InBraceComment then
    begin
      if C = '}' then InBraceComment := False;
    end
    else if InStr then
    begin
      if Escaped then Escaped := False
      else if C = '\' then Escaped := True
      else if C = '"' then InStr := False;
    end
    else if InChar then
    begin
      if Escaped then Escaped := False
      else if C = '\' then Escaped := True
      else if C = '''' then InChar := False;
    end
    else
    begin
      if (C = '/') and (NextC = '/') then
      begin
        InLineComment := True;
        Inc(I);
      end
      else if (C = '/') and (NextC = '*') then
      begin
        InBlockComment := True;
        Inc(I);
      end
      else if C = '{' then
        InBraceComment := True
      else if C = '"' then
        InStr := True
      else if C = '''' then
        InChar := True
      else if C = '(' then
        PushFrame(True, I)
      else if C = ')' then
        PopFrame(True)
      else if C = '[' then
        PushFrame(False, I)
      else if C = ']' then
        PopFrame(False)
      else if (C = ',') and (Length(Stack) > 0) then
        Inc(Stack[High(Stack)].CommaCount);
    end;
    Inc(I);
  end;

  ParenPos := -1;
  ActiveParam := 0;
  for Depth := High(Stack) downto 0 do
  begin
    if Stack[Depth].IsParen then
    begin
      ParenPos := Stack[Depth].PosOffset;
      ActiveParam := Stack[Depth].CommaCount;
      Break;
    end;
  end;
  if ParenPos <= 1 then Exit;

  // Read callee identifier right before '('
  ScanP := ParenPos - 1;
  while (ScanP >= 1) and (TextStr[ScanP] in [' ', #9, #10, #13]) do Dec(ScanP);
  WordEnd := ScanP;
  while (ScanP >= 1) and (TextStr[ScanP] in ['a'..'z', 'A'..'Z', '0'..'9', '_']) do Dec(ScanP);
  CalleeName := Copy(TextStr, ScanP + 1, WordEnd - ScanP);
  if CalleeName = '' then Exit;

  // Check optional qualifier before '.'
  QualName := '';
  while (ScanP >= 1) and (TextStr[ScanP] in [' ', #9, #10, #13]) do Dec(ScanP);
  if (ScanP >= 1) and (TextStr[ScanP] = '.') then
  begin
    Dec(ScanP);
    while (ScanP >= 1) and (TextStr[ScanP] in [' ', #9, #10, #13]) do Dec(ScanP);
    WordEnd := ScanP;
    while (ScanP >= 1) and (TextStr[ScanP] in ['a'..'z', 'A'..'Z', '0'..'9', '_']) do Dec(ScanP);
    QualName := Copy(TextStr, ScanP + 1, WordEnd - ScanP);
  end;

  SigsArr := TJSONArray.Create;
  ModNode := FDocuments[Idx].AST;
  IsModuleOrType := False;

  if Assigned(ModNode) then
  begin
    if QualName <> '' then
    begin
      for I := 0 to ModNode.Imports.Count - 1 do
        if SameText(LSPExtractLastSegment(ModNode.Imports[I]), QualName) then
        begin
          IsModuleOrType := True;
          Break;
        end;
      if not IsModuleOrType then
      begin
        for I := 0 to ModNode.Types.Count - 1 do
          if ((ModNode.Types[I] is TASTRecordDecl) and SameText(TASTRecordDecl(ModNode.Types[I]).Name, QualName)) or
             ((ModNode.Types[I] is TASTEnumDecl) and SameText(TASTEnumDecl(ModNode.Types[I]).Name, QualName)) then
          begin
            IsModuleOrType := True;
            Break;
          end;
      end;
    end;

    for I := 0 to ModNode.Functions.Count - 1 do
    begin
      Func := TASTFunction(ModNode.Functions[I]);
      if SameText(Func.Name, CalleeName) or
         ((Func.OriginalName <> '') and SameText(Func.OriginalName, CalleeName)) then
      begin
        SigObj := TJSONObject.Create;
        SigObj.Add('label', FormatFunctionSignature(Func));
        ParamsArr := TJSONArray.Create;
        for J := 0 to Func.Params.Count - 1 do
        begin
          P := TASTParam(Func.Params[J]);
          ParamObj := TJSONObject.Create;
          ParamObj.Add('label', OwnershipToString(P.Ownership) + P.Name + ': ' + P.TypeName);
          ParamsArr.Add(ParamObj);
        end;
        SigObj.Add('parameters', ParamsArr);
        SigsArr.Add(SigObj);
      end;
    end;

    for I := 0 to ModNode.Impls.Count - 1 do
    begin
      ImplDecl := TASTImplDecl(ModNode.Impls[I]);
      for J := 0 to ImplDecl.Methods.Count - 1 do
      begin
        Func := TASTFunction(ImplDecl.Methods[J]);
        if SameText(Func.Name, CalleeName) or
           ((Func.OriginalName <> '') and SameText(Func.OriginalName, CalleeName)) then
        begin
          SigObj := TJSONObject.Create;
          SigObj.Add('label', FormatFunctionSignature(Func));
          ParamsArr := TJSONArray.Create;
          for ScanP := 0 to Func.Params.Count - 1 do
          begin
            P := TASTParam(Func.Params[ScanP]);
            ParamObj := TJSONObject.Create;
            ParamObj.Add('label', OwnershipToString(P.Ownership) + P.Name + ': ' + P.TypeName);
            ParamsArr.Add(ParamObj);
          end;
          SigObj.Add('parameters', ParamsArr);
          SigsArr.Add(SigObj);
        end;
      end;
    end;

    for I := 0 to ModNode.Traits.Count - 1 do
    begin
      TraitDecl := TASTTraitDecl(ModNode.Traits[I]);
      for J := 0 to TraitDecl.Methods.Count - 1 do
      begin
        Func := TASTFunction(TraitDecl.Methods[J]);
        if SameText(Func.Name, CalleeName) then
        begin
          SigObj := TJSONObject.Create;
          SigObj.Add('label', FormatFunctionSignature(Func));
          ParamsArr := TJSONArray.Create;
          for ScanP := 0 to Func.Params.Count - 1 do
          begin
            P := TASTParam(Func.Params[ScanP]);
            ParamObj := TJSONObject.Create;
            ParamObj.Add('label', OwnershipToString(P.Ownership) + P.Name + ': ' + P.TypeName);
            ParamsArr.Add(ParamObj);
          end;
          SigObj.Add('parameters', ParamsArr);
          SigsArr.Add(SigObj);
        end;
      end;
    end;
  end;

  if SigsArr.Count = 0 then
  begin
    if SameText(CalleeName, 'PrintLn') then
      SigsArr.Add(MakeBuiltinSig('procedure PrintLn(value: Any)', 'Prints a value followed by a newline.', ['value: Any']))
    else if SameText(CalleeName, 'Print') then
      SigsArr.Add(MakeBuiltinSig('procedure Print(value: Any)', 'Prints a value to stdout.', ['value: Any']))
    else if SameText(CalleeName, 'Length') then
      SigsArr.Add(MakeBuiltinSig('function Length(borrow seq: Any) return Int32', 'Returns the length of a string or array.', ['borrow seq: Any']))
    else if SameText(CalleeName, 'Ok') then
      SigsArr.Add(MakeBuiltinSig('function Ok(value: T) return Result<T, E>', 'Constructs a successful Result value.', ['value: T']))
    else if SameText(CalleeName, 'Err') then
      SigsArr.Add(MakeBuiltinSig('function Err(err: E) return Result<T, E>', 'Constructs an error Result value.', ['err: E']))
    else if SameText(CalleeName, 'Some') then
      SigsArr.Add(MakeBuiltinSig('function Some(value: T) return Option<T>', 'Constructs a present Option value.', ['value: T']));
  end;

  if SigsArr.Count = 0 then
  begin
    SigsArr.Free;
    Exit(nil);
  end;

  // Shift activeParameter by +1 when invoked via UFCS receiver syntax (expr.Fn(...))
  if (QualName <> '') and (not IsModuleOrType) then
    Inc(ActiveParam);

  if (SigsArr[0] is TJSONObject) and Assigned(TJSONObject(SigsArr[0]).Find('parameters')) then
  begin
    ParamsArr := TJSONObject(SigsArr[0]).Find('parameters') as TJSONArray;
    if ParamsArr.Count > 0 then
      ActiveParam := Math.Max(0, Math.Min(ActiveParam, ParamsArr.Count - 1))
    else
      ActiveParam := 0;
  end;

  Result := TJSONObject.Create;
  Result.Add('signatures', SigsArr);
  Result.Add('activeSignature', 0);
  Result.Add('activeParameter', ActiveParam);
end;

function HandleSemanticTokensFull(Params: TJSONObject): TJSONObject;
const
  TT_KEYWORD = 0;
  TT_TYPE = 1;
  TT_STRUCT = 2;
  TT_ENUM = 3;
  TT_ENUM_MEMBER = 4;
  TT_INTERFACE = 5;
  TT_FUNCTION = 6;
  TT_METHOD = 7;
  TT_PARAMETER = 8;
  TT_VARIABLE = 9;
  TT_PROPERTY = 10;
  TT_NUMBER = 11;
  TT_STRING = 12;
  TT_OPERATOR = 13;
  TT_NAMESPACE = 14;
  TT_MODIFIER = 15;

  TM_DECLARATION = 1;
  TM_READONLY = 2;
  TM_DEFAULTLIB = 4;
var
  URI, DocText, LVal: string;
  Idx, I, J, K: Integer;
  ModNode: TASTModule;
  DataArr: TJSONArray;
  RecNames, EnumNames, VariantNames, TraitNames, OtherTypeNames: TStringList;
  FuncNames, MethodNames, ConstNames, FieldNames, ParamNames, ReadOnlyVarNames, MutVarNames, ModNames: TStringList;
  Lexer: TDelSafeLexer;
  Tok: TToken;
  Lines: TStringList;
  Line0, Col0, TokLen, TokenTypeIdx, TokenModMask, PrevLine, PrevCol, DeltaLine, DeltaCol: Integer;
  RecDecl: TASTRecordDecl;
  EnmDecl: TASTEnumDecl;
  TraitDecl: TASTTraitDecl;
  ImplDecl: TASTImplDecl;
  Func: TASTFunction;
  VarDecl: TASTVarDecl;

  function MakeSet: TStringList;
  begin
    Result := TStringList.Create;
    Result.Sorted := True;
    Result.Duplicates := dupIgnore;
  end;

  procedure AddSetItem(SL: TStringList; const NameStr: string);
  begin
    if Trim(NameStr) <> '' then
      SL.Add(LowerCase(NameStr));
  end;

  procedure CollectStmtVarsSet(Stmts: TASTNodeList);
  var
    A, B: Integer;
    N: TASTNode;
    VDS: TASTVarDeclStmt;
    VD: TASTVarDecl;
  begin
    if not Assigned(Stmts) then Exit;
    for A := 0 to Stmts.Count - 1 do
    begin
      N := Stmts[A];
      if N is TASTVarDeclStmt then
      begin
        VDS := TASTVarDeclStmt(N);
        for B := 0 to VDS.Decls.Count - 1 do
        begin
          VD := TASTVarDecl(VDS.Decls[B]);
          if VD.IsMutable then AddSetItem(MutVarNames, VD.Name)
          else AddSetItem(ReadOnlyVarNames, VD.Name);
        end;
      end
      else if N is TASTIfStmt then
      begin
        CollectStmtVarsSet(TASTIfStmt(N).ThenBranch);
        CollectStmtVarsSet(TASTIfStmt(N).ElseBranch);
      end
      else if N is TASTWhileStmt then CollectStmtVarsSet(TASTWhileStmt(N).Body)
      else if N is TASTForStmt then
      begin
        AddSetItem(ReadOnlyVarNames, TASTForStmt(N).VarName);
        if TASTForStmt(N).ValVarName <> '' then
          AddSetItem(ReadOnlyVarNames, TASTForStmt(N).ValVarName);
        CollectStmtVarsSet(TASTForStmt(N).Body);
      end
      else if N is TASTRepeatStmt then CollectStmtVarsSet(TASTRepeatStmt(N).Body)
      else if N is TASTMatchStmt then
      begin
        for B := 0 to TASTMatchStmt(N).Cases.Count - 1 do
          CollectStmtVarsSet(TASTMatchCase(TASTMatchStmt(N).Cases[B]).Body);
      end
      else if N is TASTTryStmt then
      begin
        CollectStmtVarsSet(TASTTryStmt(N).TryBody);
        CollectStmtVarsSet(TASTTryStmt(N).ExceptBody);
      end
      else if N is TASTUnsafeStmt then
        CollectStmtVarsSet(TASTUnsafeStmt(N).Body);
    end;
  end;

  function IsBuiltinTypeName(const S: string): Boolean;
  begin
    Result := (S = 'int8') or (S = 'int16') or (S = 'int32') or (S = 'int64') or
              (S = 'uint8') or (S = 'uint16') or (S = 'uint32') or (S = 'uint64') or
              (S = 'isize') or (S = 'usize') or (S = 'float32') or (S = 'float64') or
              (S = 'bool') or (S = 'string') or (S = 'char') or (S = 'cstr') or
              (S = 'pointer') or (S = 'result') or (S = 'option') or (S = 'box') or
              (S = 'span') or (S = 'slice') or (S = 'task') or (S = 'byte');
  end;

  function IsBuiltinFuncName(const S: string): Boolean;
  begin
    Result := (S = 'println') or (S = 'print') or (S = 'length') or
              (S = 'ok') or (S = 'err') or (S = 'some') or (S = 'none') or
              (S = 'sizeof') or (S = 'alignof');
  end;
begin
  Result := TJSONObject.Create;
  DataArr := TJSONArray.Create;
  Result.Add('data', DataArr);
  if not Assigned(Params) or not Assigned(Params.Find('textDocument')) then Exit;
  URI := (Params.Find('textDocument') as TJSONObject).Get('uri', '');
  Idx := FindDocIndex(URI);
  if Idx < 0 then Exit;
  DocText := FDocuments[Idx].Text;
  ModNode := FDocuments[Idx].AST;

  RecNames := MakeSet;
  EnumNames := MakeSet;
  VariantNames := MakeSet;
  TraitNames := MakeSet;
  OtherTypeNames := MakeSet;
  FuncNames := MakeSet;
  MethodNames := MakeSet;
  ConstNames := MakeSet;
  FieldNames := MakeSet;
  ParamNames := MakeSet;
  ReadOnlyVarNames := MakeSet;
  MutVarNames := MakeSet;
  ModNames := MakeSet;
  Lines := TStringList.Create;
  try
    Lines.Text := DocText;
    if Assigned(ModNode) then
    begin
      AddSetItem(ModNames, ModNode.Name);
      for I := 0 to ModNode.Imports.Count - 1 do
      begin
        AddSetItem(ModNames, ModNode.Imports[I]);
        AddSetItem(ModNames, LSPExtractLastSegment(ModNode.Imports[I]));
      end;
      for I := 0 to ModNode.Constants.Count - 1 do
        AddSetItem(ConstNames, TASTConstDecl(ModNode.Constants[I]).Name);
      for I := 0 to ModNode.ModuleVars.Count - 1 do
      begin
        VarDecl := TASTVarDecl(ModNode.ModuleVars[I]);
        if VarDecl.IsMutable then AddSetItem(MutVarNames, VarDecl.Name)
        else AddSetItem(ReadOnlyVarNames, VarDecl.Name);
      end;
      for I := 0 to ModNode.Types.Count - 1 do
      begin
        if ModNode.Types[I] is TASTRecordDecl then
        begin
          RecDecl := TASTRecordDecl(ModNode.Types[I]);
          AddSetItem(RecNames, RecDecl.Name);
          for J := 0 to RecDecl.Fields.Count - 1 do
            AddSetItem(FieldNames, TASTRecordField(RecDecl.Fields[J]).Name);
        end
        else if ModNode.Types[I] is TASTEnumDecl then
        begin
          EnmDecl := TASTEnumDecl(ModNode.Types[I]);
          AddSetItem(EnumNames, EnmDecl.Name);
          for J := 0 to EnmDecl.Variants.Count - 1 do
            AddSetItem(VariantNames, TASTEnumVariant(EnmDecl.Variants[J]).Name);
        end
        else if ModNode.Types[I] is TASTArrayDecl then
          AddSetItem(OtherTypeNames, TASTArrayDecl(ModNode.Types[I]).Name)
        else if ModNode.Types[I] is TASTSetDecl then
          AddSetItem(OtherTypeNames, TASTSetDecl(ModNode.Types[I]).Name)
        else if ModNode.Types[I] is TASTSubrangeDecl then
          AddSetItem(OtherTypeNames, TASTSubrangeDecl(ModNode.Types[I]).Name)
        else if ModNode.Types[I] is TASTMapDecl then
          AddSetItem(OtherTypeNames, TASTMapDecl(ModNode.Types[I]).Name)
        else if ModNode.Types[I] is TASTTypeAliasDecl then
          AddSetItem(OtherTypeNames, TASTTypeAliasDecl(ModNode.Types[I]).Name);
      end;
      for I := 0 to ModNode.Traits.Count - 1 do
      begin
        TraitDecl := TASTTraitDecl(ModNode.Traits[I]);
        AddSetItem(TraitNames, TraitDecl.Name);
        for J := 0 to TraitDecl.Methods.Count - 1 do
          AddSetItem(MethodNames, TASTFunction(TraitDecl.Methods[J]).Name);
      end;
      for I := 0 to ModNode.Impls.Count - 1 do
      begin
        ImplDecl := TASTImplDecl(ModNode.Impls[I]);
        for J := 0 to ImplDecl.Methods.Count - 1 do
        begin
          Func := TASTFunction(ImplDecl.Methods[J]);
          AddSetItem(MethodNames, Func.Name);
          if Func.OriginalName <> '' then AddSetItem(MethodNames, Func.OriginalName);
          for K := 0 to Func.Params.Count - 1 do
            AddSetItem(ParamNames, TASTParam(Func.Params[K]).Name);
          CollectStmtVarsSet(Func.Body);
        end;
      end;
      for I := 0 to ModNode.Functions.Count - 1 do
      begin
        Func := TASTFunction(ModNode.Functions[I]);
        if Func.OriginalName <> '' then
        begin
          AddSetItem(MethodNames, Func.OriginalName);
          AddSetItem(MethodNames, Func.Name);
        end
        else
          AddSetItem(FuncNames, Func.Name);
        for K := 0 to Func.Params.Count - 1 do
          AddSetItem(ParamNames, TASTParam(Func.Params[K]).Name);
        for K := 0 to Func.LocalVars.Count - 1 do
        begin
          VarDecl := TASTVarDecl(Func.LocalVars[K]);
          if VarDecl.IsMutable then AddSetItem(MutVarNames, VarDecl.Name)
          else AddSetItem(ReadOnlyVarNames, VarDecl.Name);
        end;
        CollectStmtVarsSet(Func.Body);
      end;
      if Assigned(ModNode.ProgramBlock) then
      begin
        for K := 0 to ModNode.ProgramBlock.LocalVars.Count - 1 do
        begin
          VarDecl := TASTVarDecl(ModNode.ProgramBlock.LocalVars[K]);
          if VarDecl.IsMutable then AddSetItem(MutVarNames, VarDecl.Name)
          else AddSetItem(ReadOnlyVarNames, VarDecl.Name);
        end;
        CollectStmtVarsSet(ModNode.ProgramBlock.Body);
      end;
    end;

    PrevLine := 0;
    PrevCol := 0;
    Lexer := TDelSafeLexer.Create(DocText);
    try
      try
        while True do
        begin
          Tok := Lexer.NextToken;
          if Tok.Kind = tokEOF then Break;

        Line0 := Tok.Line - 1;
        Col0 := Tok.Col - 1;
        if (Line0 < 0) or (Col0 < 0) then Continue;
        if (Line0 < PrevLine) or ((Line0 = PrevLine) and (Col0 < PrevCol)) then Continue;

        if Lexer.Line = Tok.Line then
          TokLen := Math.Max(1, Lexer.Col - Tok.Col)
        else if (Line0 < Lines.Count) and (Length(Lines[Line0]) > Col0) then
          TokLen := Length(Lines[Line0]) - Col0
        else
          TokLen := Math.Max(1, Length(Tok.Value));

        TokenTypeIdx := -1;
        TokenModMask := 0;

        case Tok.Kind of
          tokTake, tokBorrow, tokMut, tokPub, tokPriv, tokExtern, tokExport, tokCdecl, tokPascal:
            TokenTypeIdx := TT_MODIFIER;
          tokIntLiteral, tokFloatLiteral:
            TokenTypeIdx := TT_NUMBER;
          tokStringLiteral, tokInterpStringLiteral, tokCharLiteral:
            TokenTypeIdx := TT_STRING;
          tokAssign, tokPlusAssign, tokMinusAssign, tokStarAssign, tokSlashAssign,
          tokModAssign, tokBitAndAssign, tokBitOrAssign, tokBitXorAssign, tokShlAssign, tokShrAssign,
          tokEqual, tokFatArrow, tokNotEqual, tokLess, tokLessEqual, tokGreater, tokGreaterEqual,
          tokPlus, tokMinus, tokStar, tokSlash, tokCaret, tokQuestion, tokAnd, tokOr, tokNot,
          tokXor, tokShl, tokShr, tokImplies, tokDiv, tokMod:
            TokenTypeIdx := TT_OPERATOR;
          tokModule..tokAs, uDelSafeTokens.tokType..tokUnsafe, tokTrue..tokNil:
            TokenTypeIdx := TT_KEYWORD;
          tokIdentifier:
            begin
              LVal := LowerCase(Tok.Value);
              if IsBuiltinTypeName(LVal) then
              begin
                TokenTypeIdx := TT_TYPE;
                TokenModMask := TM_DEFAULTLIB;
              end
              else if IsBuiltinFuncName(LVal) then
              begin
                TokenTypeIdx := TT_FUNCTION;
                TokenModMask := TM_DEFAULTLIB;
              end
              else if RecNames.IndexOf(LVal) >= 0 then TokenTypeIdx := TT_STRUCT
              else if EnumNames.IndexOf(LVal) >= 0 then TokenTypeIdx := TT_ENUM
              else if TraitNames.IndexOf(LVal) >= 0 then TokenTypeIdx := TT_INTERFACE
              else if OtherTypeNames.IndexOf(LVal) >= 0 then TokenTypeIdx := TT_TYPE
              else if VariantNames.IndexOf(LVal) >= 0 then
              begin
                TokenTypeIdx := TT_ENUM_MEMBER;
                TokenModMask := TM_READONLY;
              end
              else if ConstNames.IndexOf(LVal) >= 0 then
              begin
                TokenTypeIdx := TT_VARIABLE;
                TokenModMask := TM_READONLY;
              end
              else if MethodNames.IndexOf(LVal) >= 0 then TokenTypeIdx := TT_METHOD
              else if FuncNames.IndexOf(LVal) >= 0 then TokenTypeIdx := TT_FUNCTION
              else if ParamNames.IndexOf(LVal) >= 0 then TokenTypeIdx := TT_PARAMETER
              else if FieldNames.IndexOf(LVal) >= 0 then TokenTypeIdx := TT_PROPERTY
              else if ReadOnlyVarNames.IndexOf(LVal) >= 0 then
              begin
                TokenTypeIdx := TT_VARIABLE;
                TokenModMask := TM_READONLY;
              end
              else if MutVarNames.IndexOf(LVal) >= 0 then TokenTypeIdx := TT_VARIABLE
              else if ModNames.IndexOf(LVal) >= 0 then TokenTypeIdx := TT_NAMESPACE
              else TokenTypeIdx := TT_VARIABLE;
            end;
        end;

        if TokenTypeIdx >= 0 then
        begin
          DeltaLine := Line0 - PrevLine;
          if DeltaLine = 0 then
            DeltaCol := Col0 - PrevCol
          else
            DeltaCol := Col0;

          DataArr.Add(DeltaLine);
          DataArr.Add(DeltaCol);
          DataArr.Add(TokLen);
          DataArr.Add(TokenTypeIdx);
          DataArr.Add(TokenModMask);

          PrevLine := Line0;
          PrevCol := Col0;
        end;
      end;
      except
      end;
    finally
      Lexer.Free;
    end;
  finally
    Lines.Free;
    ModNames.Free;
    MutVarNames.Free;
    ReadOnlyVarNames.Free;
    ParamNames.Free;
    FieldNames.Free;
    ConstNames.Free;
    MethodNames.Free;
    FuncNames.Free;
    OtherTypeNames.Free;
    TraitNames.Free;
    VariantNames.Free;
    EnumNames.Free;
    RecNames.Free;
  end;
end;

function HandleWorkspaceSymbol(Params: TJSONObject): TJSONArray;
const
  MaxResults = 500;
var
  Query, FilePath, FileText, FileURI: string;
  WsFiles: TStringList;
  I, J, K, DocIdx: Integer;
  ModNode, TempMod: TASTModule;
  Lexer: TDelSafeLexer;
  Parser: TDelSafeParser;
  Func: TASTFunction;
  RecDecl: TASTRecordDecl;
  EnmDecl: TASTEnumDecl;
  TraitDecl: TASTTraitDecl;
  ImplDecl: TASTImplDecl;
  ConstDecl: TASTConstDecl;
  VarDecl: TASTVarDecl;

  function MatchesQuery(const SymName: string): Boolean;
  begin
    Result := (Query = '') or (Pos(Query, LowerCase(SymName)) > 0);
  end;

  procedure PushSym(const SymName, Container: string; Kind, Line1, Col1: Integer);
  var
    Obj: TJSONObject;
  begin
    if (Result.Count >= MaxResults) or (SymName = '') or (not MatchesQuery(SymName)) then Exit;
    Obj := TJSONObject.Create;
    Obj.Add('name', SymName);
    Obj.Add('kind', Kind);
    if Container <> '' then
      Obj.Add('containerName', Container);
    Obj.Add('location', MakeLSPLocation(FileURI, Line1 - 1, Col1 - 1, Line1 - 1, Col1 - 1 + Length(SymName)));
    Result.Add(Obj);
  end;
begin
  Result := TJSONArray.Create;
  if Assigned(Params) then
    Query := LowerCase(Trim(Params.Get('query', '')))
  else
    Query := '';

  WsFiles := TStringList.Create;
  try
    CollectWorkspaceDelsFiles(WsFiles);
    for I := 0 to WsFiles.Count - 1 do
    begin
      if Result.Count >= MaxResults then Break;
      FilePath := WsFiles[I];
      FileURI := FilePathToURI(FilePath);

      ModNode := nil;
      TempMod := nil;
      DocIdx := FindDocIndex(FileURI);
      if (DocIdx >= 0) and Assigned(FDocuments[DocIdx].AST) then
        ModNode := FDocuments[DocIdx].AST
      else
      begin
        try
          FileText := LoadLSPFileOrOpenBuffer(FilePath);
          Lexer := TDelSafeLexer.Create(FileText);
          Parser := TDelSafeParser.Create(Lexer);
          try
            try
              TempMod := Parser.ParseModule;
              ModNode := TempMod;
            except
              FreeAndNil(TempMod);
              ModNode := nil;
            end;
          finally
            Parser.Free;
            Lexer.Free;
          end;
        except
          ModNode := nil;
        end;
      end;

      if Assigned(ModNode) then
      begin
        try
          for J := 0 to ModNode.Constants.Count - 1 do
          begin
            ConstDecl := TASTConstDecl(ModNode.Constants[J]);
            if ConstDecl.SourceModule <> '' then Continue;
            PushSym(ConstDecl.Name, ModNode.Name, 14, ConstDecl.Line, ConstDecl.Col);
          end;
          for J := 0 to ModNode.ModuleVars.Count - 1 do
          begin
            VarDecl := TASTVarDecl(ModNode.ModuleVars[J]);
            if (VarDecl.SourceModule <> '') or (Pos('__', VarDecl.Name) = 1) then Continue;
            PushSym(VarDecl.Name, ModNode.Name, 13, VarDecl.Line, VarDecl.Col);
          end;
          for J := 0 to ModNode.Types.Count - 1 do
          begin
            if ModNode.Types[J].SourceModule <> '' then Continue;
            if ModNode.Types[J] is TASTRecordDecl then
            begin
              RecDecl := TASTRecordDecl(ModNode.Types[J]);
              PushSym(RecDecl.Name, ModNode.Name, 23, RecDecl.Line, RecDecl.Col);
              for K := 0 to RecDecl.Fields.Count - 1 do
                PushSym(TASTRecordField(RecDecl.Fields[K]).Name, RecDecl.Name, 8,
                        TASTRecordField(RecDecl.Fields[K]).Line, TASTRecordField(RecDecl.Fields[K]).Col);
            end
            else if ModNode.Types[J] is TASTEnumDecl then
            begin
              EnmDecl := TASTEnumDecl(ModNode.Types[J]);
              PushSym(EnmDecl.Name, ModNode.Name, 10, EnmDecl.Line, EnmDecl.Col);
              for K := 0 to EnmDecl.Variants.Count - 1 do
                PushSym(TASTEnumVariant(EnmDecl.Variants[K]).Name, EnmDecl.Name, 22,
                        TASTEnumVariant(EnmDecl.Variants[K]).Line, TASTEnumVariant(EnmDecl.Variants[K]).Col);
            end
            else if ModNode.Types[J] is TASTTypeAliasDecl then
              PushSym(TASTTypeAliasDecl(ModNode.Types[J]).Name, ModNode.Name, 5,
                      ModNode.Types[J].Line, ModNode.Types[J].Col);
          end;
          for J := 0 to ModNode.Traits.Count - 1 do
          begin
            TraitDecl := TASTTraitDecl(ModNode.Traits[J]);
            if TraitDecl.SourceModule <> '' then Continue;
            PushSym(TraitDecl.Name, ModNode.Name, 11, TraitDecl.Line, TraitDecl.Col);
            for K := 0 to TraitDecl.Methods.Count - 1 do
            begin
              Func := TASTFunction(TraitDecl.Methods[K]);
              PushSym(Func.Name, TraitDecl.Name, 6, Func.Line, Func.Col);
            end;
          end;
          for J := 0 to ModNode.Impls.Count - 1 do
          begin
            ImplDecl := TASTImplDecl(ModNode.Impls[J]);
            if ImplDecl.SourceModule <> '' then Continue;
            for K := 0 to ImplDecl.Methods.Count - 1 do
            begin
              Func := TASTFunction(ImplDecl.Methods[K]);
              PushSym(Func.Name, ImplDecl.TargetTypeName, 6, Func.Line, Func.Col);
            end;
          end;
          for J := 0 to ModNode.Functions.Count - 1 do
          begin
            Func := TASTFunction(ModNode.Functions[J]);
            if Func.SourceModule <> '' then Continue;
            if Func.OriginalName <> '' then
              PushSym(Func.OriginalName, ModNode.Name, 6, Func.Line, Func.Col)
            else
              PushSym(Func.Name, ModNode.Name, 12, Func.Line, Func.Col);
          end;
        finally
          if Assigned(TempMod) then FreeAndNil(TempMod);
        end;
      end;
    end;
  finally
    WsFiles.Free;
  end;
end;

procedure RunDelSafeLSP;
var
  RawMsg: RawByteString;
  JSON: TJSONData;
  Req: TJSONObject;
  Method: string;
  Id: TJSONData;
  Params: TJSONObject;
  ResultData: TJSONData;
  Caps, CompCaps, SigCaps, SemCaps, LegendObj: TJSONObject;
  DocObj, FolderObj: TJSONObject;
  URI, Text, RootUriStr, RootPathStr: string;
  Ver, I: Integer;
  ChangesArr, FoldersArr: TJSONArray;
begin
  SetMultiByteConversionCodePage(CP_UTF8);
  FWorkspaceRoots := TStringList.Create;
  try
    while True do
    begin
      RawMsg := ReadLSPMessage;
      if RawMsg = '' then Break;

      Id := nil;
      try
        JSON := GetJSON(RawMsg);
        try
          if not (JSON is TJSONObject) then Continue;
          Req := TJSONObject(JSON);

          Method := Req.Get('method', '');
          Id := Req.Find('id');
          Params := Req.Find('params') as TJSONObject;
          WriteLn(ErrOutput, '[LSP Server] Processing: ', Method);

          try
            if Method = 'initialize' then
            begin
            FWorkspaceRoots.Clear;
            if Assigned(Params) then
            begin
              FoldersArr := Params.Find('workspaceFolders') as TJSONArray;
              if Assigned(FoldersArr) then
              begin
                for I := 0 to FoldersArr.Count - 1 do
                begin
                  if FoldersArr[I] is TJSONObject then
                  begin
                    FolderObj := TJSONObject(FoldersArr[I]);
                    AddWorkspaceRootPath(URIToFilePath(FolderObj.Get('uri', '')));
                  end;
                end;
              end;
              RootUriStr := Params.Get('rootUri', '');
              if RootUriStr <> '' then
                AddWorkspaceRootPath(URIToFilePath(RootUriStr));
              RootPathStr := Params.Get('rootPath', '');
              if RootPathStr <> '' then
                AddWorkspaceRootPath(RootPathStr);
            end;
            if FWorkspaceRoots.Count = 0 then
              AddWorkspaceRootPath(GetCurrentDir);

            Caps := TJSONObject.Create;
            // textDocumentSync: 1 (Full)
            Caps.Add('textDocumentSync', 1);

            CompCaps := TJSONObject.Create;
            CompCaps.Add('resolveProvider', False);
            CompCaps.Add('triggerCharacters', TJSONArray.Create(['.', ':']));
            Caps.Add('completionProvider', CompCaps);

            Caps.Add('hoverProvider', True);
            Caps.Add('definitionProvider', True);
            Caps.Add('referencesProvider', True);
            Caps.Add('inlayHintProvider', True);
            Caps.Add('documentSymbolProvider', True);
            Caps.Add('workspaceSymbolProvider', True);
            Caps.Add('documentFormattingProvider', True);
            Caps.Add('renameProvider', True);
            Caps.Add('codeActionProvider', True);

            SigCaps := TJSONObject.Create;
            SigCaps.Add('triggerCharacters', TJSONArray.Create(['(', ',']));
            SigCaps.Add('retriggerCharacters', TJSONArray.Create([',']));
            Caps.Add('signatureHelpProvider', SigCaps);

            LegendObj := TJSONObject.Create;
            LegendObj.Add('tokenTypes', TJSONArray.Create([
              'keyword', 'type', 'struct', 'enum', 'enumMember', 'interface',
              'function', 'method', 'parameter', 'variable', 'property',
              'number', 'string', 'operator', 'namespace', 'modifier'
            ]));
            LegendObj.Add('tokenModifiers', TJSONArray.Create([
              'declaration', 'readonly', 'defaultLibrary', 'modification'
            ]));
            SemCaps := TJSONObject.Create;
            SemCaps.Add('legend', LegendObj);
            SemCaps.Add('full', True);
            Caps.Add('semanticTokensProvider', SemCaps);

            ResultData := TJSONObject.Create;
            TJSONObject(ResultData).Add('capabilities', Caps);
            SendLSPResponse(Id, ResultData);
          end
          else if Method = 'initialized' then
          begin
            // Handshake completion notification
          end
          else if Method = 'textDocument/didOpen' then
          begin
            if Assigned(Params) and Assigned(Params.Find('textDocument')) then
            begin
              DocObj := Params.Find('textDocument') as TJSONObject;
              URI := DocObj.Get('uri', '');
              Text := DocObj.Get('text', '');
              Ver := DocObj.Get('version', 1);
              SetDoc(URI, Text, Ver);
              ValidateAndPublishDiagnostics(URI, Text);
            end;
          end
          else if Method = 'textDocument/didChange' then
          begin
            if Assigned(Params) and Assigned(Params.Find('textDocument')) then
            begin
              DocObj := Params.Find('textDocument') as TJSONObject;
              URI := DocObj.Get('uri', '');
              Ver := DocObj.Get('version', 1);
              ChangesArr := Params.Find('contentChanges') as TJSONArray;
              if Assigned(ChangesArr) and (ChangesArr.Count > 0) then
              begin
                Text := (ChangesArr[0] as TJSONObject).Get('text', '');
                SetDoc(URI, Text, Ver);
                ValidateAndPublishDiagnostics(URI, Text);
              end;
            end;
          end
          else if Method = 'textDocument/didClose' then
          begin
            if Assigned(Params) and Assigned(Params.Find('textDocument')) then
            begin
              DocObj := Params.Find('textDocument') as TJSONObject;
              URI := DocObj.Get('uri', '');
              RemoveDoc(URI);
            end;
          end
          else if Method = 'textDocument/completion' then
          begin
            ResultData := HandleCompletion(Params);
            SendLSPResponse(Id, ResultData);
          end
          else if Method = 'textDocument/hover' then
          begin
            ResultData := HandleHover(Params);
            SendLSPResponse(Id, ResultData);
          end
          else if Method = 'textDocument/definition' then
          begin
            ResultData := HandleDefinition(Params);
            SendLSPResponse(Id, ResultData);
          end
          else if Method = 'textDocument/references' then
          begin
            ResultData := HandleReferences(Params);
            SendLSPResponse(Id, ResultData);
          end
          else if Method = 'textDocument/inlayHint' then
          begin
            ResultData := HandleInlayHint(Params);
            SendLSPResponse(Id, ResultData);
          end
          else if Method = 'textDocument/signatureHelp' then
          begin
            ResultData := HandleSignatureHelp(Params);
            SendLSPResponse(Id, ResultData);
          end
          else if Method = 'textDocument/semanticTokens/full' then
          begin
            ResultData := HandleSemanticTokensFull(Params);
            SendLSPResponse(Id, ResultData);
          end
          else if Method = 'workspace/symbol' then
          begin
            ResultData := HandleWorkspaceSymbol(Params);
            SendLSPResponse(Id, ResultData);
          end
          else if Method = 'textDocument/documentSymbol' then
          begin
            ResultData := HandleDocumentSymbol(Params);
            SendLSPResponse(Id, ResultData);
          end
          else if Method = 'textDocument/formatting' then
          begin
            ResultData := HandleFormatting(Params);
            SendLSPResponse(Id, ResultData);
          end
          else if Method = 'textDocument/rename' then
          begin
            ResultData := HandleRename(Params);
            if Assigned(ResultData) then
              SendLSPResponse(Id, ResultData)
            else
              SendLSPResponse(Id, TJSONNull.Create);
          end
          else if Method = 'textDocument/codeAction' then
          begin
            ResultData := HandleCodeAction(Params);
            SendLSPResponse(Id, ResultData);
          end
          else if Method = 'shutdown' then
          begin
            SendLSPResponse(Id, TJSONNull.Create);
          end
            else if Method = 'exit' then
            begin
              Break;
            end
            else if Assigned(Id) then
            begin
              // Unknown method responds with null
              SendLSPResponse(Id, TJSONNull.Create);
            end;
          except
            on E: Exception do
            begin
              WriteLn(ErrOutput, '[LSP Server Error] ', E.ClassName, ': ', E.Message);
              if Assigned(Id) then
                SendLSPResponse(Id, nil, TJSONObject.Create(['code', -32603, 'message', E.Message]));
            end;
          end;

        finally
          JSON.Free;
        end;
      except
        on E: Exception do
          WriteLn(ErrOutput, '[LSP Server JSON Error] ', E.ClassName, ': ', E.Message);
      end;
    end;
  finally
    FreeAndNil(FWorkspaceRoots);
  end;
end;

end.
