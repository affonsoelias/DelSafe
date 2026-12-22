unit uDelSafeLinter;

{$mode objfpc}{$H+}
{$codepage utf8}

// =============================================================================
// uDelSafeLinter — Static Code Quality Analyzer (`delsafec lint`, L001–L008)
// -----------------------------------------------------------------------------
// Purpose:        Detects unused imports/variables and style violations (L001-L008),
//                 honoring @allow(...) attributes and optional `--fix` rewrites.
// Inputs/Outputs: Source file / directory -> lint findings & auto-fixes.
// Used by:        delsafec.lpr
// Docs:           docs/compiler-guide/05_TOOLING_ECOSYSTEM.md
// =============================================================================

interface

uses
  SysUtils, Classes,
  uDelSafeTokens, uDelSafeLexer, uDelSafeAST, uDelSafeParser;

type
  TLintSeverity = (lsHint, lsWarning, lsError);

  TLintOverrideRule = record
    Files: array of string;
    PtrFromAddrStyle: string;
    PtrFromAddrSeverity: string;
  end;

  TLintOptions = record
    ProjectRoot: string;
    CliPtrFromAddrStyle: string;
    PtrFromAddrStyle: string;
    PtrFromAddrSeverity: string;
    Overrides: array of TLintOverrideRule;
    SearchPaths: array of string;
  end;

  TLintIssue = record
    RuleId: string;
    RuleCode: string;
    Message: string;
    FileName: string;
    Line: Integer;
    Col: Integer;
    Severity: TLintSeverity;
    Fixable: Boolean;
    ExtraInfo: string;
  end;

  TLintResult = record
    FileName: string;
    Issues: array of TLintIssue;
    IssueCount: Integer;
    HasErrors: Boolean;
    HasWarnings: Boolean;
    FixedCount: Integer;
  end;

  TLintArrayResult = array of TLintResult;

  { TDelSafeLinter: Official Static Code Quality Analyzer for DelSafe }
  TDelSafeLinter = class
  private
    class procedure CollectIdentifiersInExpr(Expr: TASTExpr; IdentList: TStringList);
    class procedure CollectIdentifiersInStmt(Stmt: TASTStmt; IdentList: TStringList);
    class procedure CollectIdentifiersInNodeList(Nodes: TASTNodeList; IdentList: TStringList);
    class procedure CollectTypeIdentTokens(const TypeExpr: string; IdentList: TStringList);
    class function FindImportedModuleFileForLint(const ImpName, BaseDir: string; const Options: TLintOptions): string;
    class function ImportDefinesAnyUsedSymbol(const ImpFile: string; UsedIdents: TStringList): Boolean;
    class function IsPascalCase(const S: string): Boolean;
    class function FixUnusedImports(const FilePath: string; UnusedImports: TStringList): Integer;
    class function FixPtrFromAddrStyle(const FilePath: string; const Issues: array of TLintIssue): Integer;
    class function WildcardMatch(const S, Pat: string): Boolean;
    class function MatchesFileGlob(const FilePath, ProjectRoot, Pattern: string): Boolean;
    class procedure ResolvePtrRuleForFile(const FilePath: string; const Options: TLintOptions;
      out EffStyle: string; out EffSev: TLintSeverity);
    class function HasPtrAllow(Allows: TStringList): Boolean;
    class function HasMixedLogicalAllow(Allows: TStringList): Boolean;
  public
    class function DefaultOptions: TLintOptions;
    class function AddIssue(var Res: TLintResult; const ARuleId, ARuleCode, AMessage, AFileName: string;
      ALine, ACol: Integer; ASeverity: TLintSeverity; AFixable: Boolean = False; const AExtra: string = ''): Integer;
    class function LintModule(const FilePath: string; AModule: TASTModule; Fix: Boolean = False): TLintResult; overload;
    class function LintModule(const FilePath: string; AModule: TASTModule; Fix: Boolean; const Options: TLintOptions): TLintResult; overload;
    class function LintSource(const Source: string; const FileName: string = 'input.dels'; Fix: Boolean = False): TLintResult; overload;
    class function LintSource(const Source, FileName: string; Fix: Boolean; const Options: TLintOptions): TLintResult; overload;
    class function LintFile(const FilePath: string; Fix: Boolean = False): TLintResult; overload;
    class function LintFile(const FilePath: string; Fix: Boolean; const Options: TLintOptions): TLintResult; overload;
    class procedure LintDirectory(const DirPath: string; Fix: Boolean; var TotalFiles, CleanFiles, IssueFiles, TotalIssues, TotalFixed: Integer; var Results: TLintArrayResult); overload;
    class procedure LintDirectory(const DirPath: string; Fix: Boolean; const Options: TLintOptions; var TotalFiles, CleanFiles, IssueFiles, TotalIssues, TotalFixed: Integer; var Results: TLintArrayResult); overload;
    class function FormatIssue(const Issue: TLintIssue): string;
    class function FormatJSON(const Results: array of TLintResult): string;
  end;

implementation

uses
  uDelSafeConfig;

{ TDelSafeLinter }

class function TDelSafeLinter.AddIssue(var Res: TLintResult; const ARuleId, ARuleCode, AMessage, AFileName: string;
  ALine, ACol: Integer; ASeverity: TLintSeverity; AFixable: Boolean; const AExtra: string): Integer;
var
  Idx: Integer;
begin
  Idx := Length(Res.Issues);
  SetLength(Res.Issues, Idx + 1);
  Res.Issues[Idx].RuleId := ARuleId;
  Res.Issues[Idx].RuleCode := ARuleCode;
  Res.Issues[Idx].Message := AMessage;
  Res.Issues[Idx].FileName := AFileName;
  Res.Issues[Idx].Line := ALine;
  Res.Issues[Idx].Col := ACol;
  Res.Issues[Idx].Severity := ASeverity;
  Res.Issues[Idx].Fixable := AFixable;
  Res.Issues[Idx].ExtraInfo := AExtra;

  Inc(Res.IssueCount);
  if ASeverity = lsError then
    Res.HasErrors := True
  else
    Res.HasWarnings := True;

  Result := Idx;
end;

class function TDelSafeLinter.IsPascalCase(const S: string): Boolean;
begin
  if Length(S) = 0 then Exit(False);
  Result := S[1] in ['A'..'Z'];
end;

class procedure TDelSafeLinter.CollectIdentifiersInExpr(Expr: TASTExpr; IdentList: TStringList);
var
  I: Integer;
  CallExpr: TASTCallExpr;
  BinExpr: TASTBinaryExpr;
  UnExpr: TASTUnaryExpr;
  MemExpr: TASTMemberAccessExpr;
begin
  if not Assigned(Expr) then Exit;

  if Expr is TASTIdentifierExpr then
  begin
    IdentList.Add(TASTIdentifierExpr(Expr).Name);
  end
  else if Expr is TASTCallExpr then
  begin
    CallExpr := TASTCallExpr(Expr);
    if Assigned(CallExpr.CalleeExpr) then
      CollectIdentifiersInExpr(CallExpr.CalleeExpr, IdentList)
    else if CallExpr.Callee <> '' then
      IdentList.Add(CallExpr.Callee);
    if Assigned(CallExpr.GenericArgs) then
      for I := 0 to CallExpr.GenericArgs.Count - 1 do
        CollectTypeIdentTokens(CallExpr.GenericArgs[I], IdentList);
    for I := 0 to CallExpr.Args.Count - 1 do
      CollectIdentifiersInExpr(TASTCallArg(CallExpr.Args[I]).Expr, IdentList);
  end
  else if Expr is TASTBinaryExpr then
  begin
    BinExpr := TASTBinaryExpr(Expr);
    CollectIdentifiersInExpr(BinExpr.Left, IdentList);
    CollectIdentifiersInExpr(BinExpr.Right, IdentList);
  end
  else if Expr is TASTUnaryExpr then
  begin
    UnExpr := TASTUnaryExpr(Expr);
    CollectIdentifiersInExpr(UnExpr.Expr, IdentList);
  end
  else if Expr is TASTCastExpr then
  begin
    CollectIdentifiersInExpr(TASTCastExpr(Expr).Expr, IdentList);
    CollectTypeIdentTokens(TASTCastExpr(Expr).TargetType, IdentList);
  end
  else if Expr is TASTMemberAccessExpr then
  begin
    MemExpr := TASTMemberAccessExpr(Expr);
    CollectIdentifiersInExpr(MemExpr.Target, IdentList);
    IdentList.Add(MemExpr.Member);
  end
  else if Expr is TASTAwaitExpr then
  begin
    CollectIdentifiersInExpr(TASTAwaitExpr(Expr).Expr, IdentList);
  end
  else if Expr is TASTSpawnExpr then
  begin
    CollectIdentifiersInExpr(TASTSpawnExpr(Expr).CallExpr, IdentList);
  end
  else if Expr is TASTIndexExpr then
  begin
    CollectIdentifiersInExpr(TASTIndexExpr(Expr).Target, IdentList);
    for I := 0 to TASTIndexExpr(Expr).Indices.Count - 1 do
      CollectIdentifiersInExpr(TASTExpr(TASTIndexExpr(Expr).Indices[I]), IdentList);
  end
  else if Expr is TASTSetLiteralExpr then
  begin
    for I := 0 to TASTSetLiteralExpr(Expr).Elements.Count - 1 do
      CollectIdentifiersInExpr(TASTExpr(TASTSetLiteralExpr(Expr).Elements[I]), IdentList);
  end
  else if Expr is TASTMapLiteralExpr then
  begin
    for I := 0 to TASTMapLiteralExpr(Expr).Keys.Count - 1 do
    begin
      CollectIdentifiersInExpr(TASTExpr(TASTMapLiteralExpr(Expr).Keys[I]), IdentList);
      CollectIdentifiersInExpr(TASTExpr(TASTMapLiteralExpr(Expr).Values[I]), IdentList);
    end;
  end
  else if Expr is TASTIfExpr then
  begin
    CollectIdentifiersInExpr(TASTIfExpr(Expr).Condition, IdentList);
    CollectIdentifiersInExpr(TASTIfExpr(Expr).ThenExpr, IdentList);
    CollectIdentifiersInExpr(TASTIfExpr(Expr).ElseExpr, IdentList);
  end
  else if Expr is TASTMatchExpr then
  begin
    CollectIdentifiersInExpr(TASTMatchExpr(Expr).Expr, IdentList);
    for I := 0 to TASTMatchExpr(Expr).Cases.Count - 1 do
    begin
      if TASTMatchCase(TASTMatchExpr(Expr).Cases[I]).Pattern.SubPattern <> '' then
        IdentList.Add(TASTMatchCase(TASTMatchExpr(Expr).Cases[I]).Pattern.SubPattern);
      if Assigned(TASTMatchCase(TASTMatchExpr(Expr).Cases[I]).Guard) then
        CollectIdentifiersInExpr(TASTMatchCase(TASTMatchExpr(Expr).Cases[I]).Guard, IdentList);
      CollectIdentifiersInExpr(TASTMatchCase(TASTMatchExpr(Expr).Cases[I]).ValueExpr, IdentList);
    end;
  end
  else if Expr is TASTTupleLiteralExpr then
  begin
    for I := 0 to TASTTupleLiteralExpr(Expr).Elements.Count - 1 do
      CollectIdentifiersInExpr(TASTExpr(TASTTupleLiteralExpr(Expr).Elements[I]), IdentList);
  end
  else if Expr is TASTRecordWithExpr then
  begin
    CollectIdentifiersInExpr(TASTRecordWithExpr(Expr).BaseExpr, IdentList);
    for I := 0 to TASTRecordWithExpr(Expr).FieldExprs.Count - 1 do
      CollectIdentifiersInExpr(TASTExpr(TASTRecordWithExpr(Expr).FieldExprs[I]), IdentList);
  end
  else if Expr is TASTLambdaExpr then
  begin
    CollectIdentifiersInExpr(TASTLambdaExpr(Expr).BodyExpr, IdentList);
    CollectIdentifiersInNodeList(TASTLambdaExpr(Expr).BodyStmts, IdentList);
  end;
end;

class procedure TDelSafeLinter.CollectIdentifiersInStmt(Stmt: TASTStmt; IdentList: TStringList);
var
  AssignStmt: TASTAssignStmt;
  CallStmt: TASTCallStmt;
  IfStmt: TASTIfStmt;
  WhileStmt: TASTWhileStmt;
  ForStmt: TASTForStmt;
  RepeatStmt: TASTRepeatStmt;
  MatchStmt: TASTMatchStmt;
  ReturnStmt: TASTReturnStmt;
  CaseNode: TASTMatchCase;
  I: Integer;
begin
  if not Assigned(Stmt) then Exit;

  if Stmt is TASTAssignStmt then
  begin
    AssignStmt := TASTAssignStmt(Stmt);
    CollectIdentifiersInExpr(AssignStmt.Target, IdentList);
    CollectIdentifiersInExpr(AssignStmt.Expr, IdentList);
  end
  else if Stmt is TASTCallStmt then
  begin
    CallStmt := TASTCallStmt(Stmt);
    CollectIdentifiersInExpr(CallStmt.CallExpr, IdentList);
  end
  else if Stmt is TASTExprStmt then
  begin
    CollectIdentifiersInExpr(TASTExprStmt(Stmt).Expr, IdentList);
  end
  else if Stmt is TASTYieldStmt then
  begin
    // Thread yield statement: no identifiers
  end
  else if Stmt is TASTIfStmt then
  begin
    IfStmt := TASTIfStmt(Stmt);
    CollectIdentifiersInExpr(IfStmt.Condition, IdentList);
    CollectIdentifiersInNodeList(IfStmt.ThenBranch, IdentList);
    CollectIdentifiersInNodeList(IfStmt.ElseBranch, IdentList);
  end
  else if Stmt is TASTWhileStmt then
  begin
    WhileStmt := TASTWhileStmt(Stmt);
    CollectIdentifiersInExpr(WhileStmt.Condition, IdentList);
    CollectIdentifiersInNodeList(WhileStmt.Body, IdentList);
  end
  else if Stmt is TASTForStmt then
  begin
    ForStmt := TASTForStmt(Stmt);
    IdentList.Add(ForStmt.VarName);
    if ForStmt.ValVarName <> '' then
      IdentList.Add(ForStmt.ValVarName);
    if Assigned(ForStmt.CollectionExpr) then
      CollectIdentifiersInExpr(ForStmt.CollectionExpr, IdentList)
    else
    begin
      CollectIdentifiersInExpr(ForStmt.StartExpr, IdentList);
      CollectIdentifiersInExpr(ForStmt.EndExpr, IdentList);
    end;
    CollectIdentifiersInNodeList(ForStmt.Body, IdentList);
  end
  else if Stmt is TASTRepeatStmt then
  begin
    RepeatStmt := TASTRepeatStmt(Stmt);
    CollectIdentifiersInNodeList(RepeatStmt.Body, IdentList);
    if Assigned(RepeatStmt.Condition) then
      CollectIdentifiersInExpr(RepeatStmt.Condition, IdentList);
  end
  else if Stmt is TASTMatchStmt then
  begin
    MatchStmt := TASTMatchStmt(Stmt);
    CollectIdentifiersInExpr(MatchStmt.Expr, IdentList);
    for I := 0 to MatchStmt.Cases.Count - 1 do
    begin
      CaseNode := TASTMatchCase(MatchStmt.Cases[I]);
      if CaseNode.Pattern.SubPattern <> '' then
        IdentList.Add(CaseNode.Pattern.SubPattern);
      if Assigned(CaseNode.Guard) then
        CollectIdentifiersInExpr(CaseNode.Guard, IdentList);
      CollectIdentifiersInNodeList(CaseNode.Body, IdentList);
    end;
  end
  else if Stmt is TASTReturnStmt then
  begin
    ReturnStmt := TASTReturnStmt(Stmt);
    CollectIdentifiersInExpr(ReturnStmt.Expr, IdentList);
  end
  else if Stmt is TASTDeferStmt then
  begin
    CollectIdentifiersInStmt(TASTDeferStmt(Stmt).Stmt, IdentList);
  end
  else if Stmt is TASTTryStmt then
  begin
    CollectIdentifiersInNodeList(TASTTryStmt(Stmt).TryBody, IdentList);
    CollectIdentifiersInNodeList(TASTTryStmt(Stmt).ExceptBody, IdentList);
  end
  else if Stmt is TASTRaiseStmt then
  begin
    CollectIdentifiersInExpr(TASTRaiseStmt(Stmt).Expr, IdentList);
  end
  else if Stmt is TASTVarDeclStmt then
  begin
    for I := 0 to TASTVarDeclStmt(Stmt).Decls.Count - 1 do
    begin
      CollectTypeIdentTokens(TASTVarDecl(TASTVarDeclStmt(Stmt).Decls[I]).TypeName, IdentList);
      CollectIdentifiersInExpr(TASTVarDecl(TASTVarDeclStmt(Stmt).Decls[I]).InitialExpr, IdentList);
    end;
  end
  else if Stmt is TASTUnsafeStmt then
  begin
    CollectIdentifiersInNodeList(TASTUnsafeStmt(Stmt).Body, IdentList);
  end;
end;

class procedure TDelSafeLinter.CollectIdentifiersInNodeList(Nodes: TASTNodeList; IdentList: TStringList);
var
  I: Integer;
begin
  if not Assigned(Nodes) then Exit;
  for I := 0 to Nodes.Count - 1 do
  begin
    if Nodes[I] is TASTStmt then
      CollectIdentifiersInStmt(TASTStmt(Nodes[I]), IdentList)
    else if Nodes[I] is TASTExpr then
      CollectIdentifiersInExpr(TASTExpr(Nodes[I]), IdentList);
  end;
end;

class procedure TDelSafeLinter.CollectTypeIdentTokens(const TypeExpr: string; IdentList: TStringList);
var
  I, Len, StartIdx: Integer;
  Tok: string;
begin
  Len := Length(TypeExpr);
  I := 1;
  while I <= Len do
  begin
    if TypeExpr[I] in ['a'..'z', 'A'..'Z', '_'] then
    begin
      StartIdx := I;
      while (I <= Len) and (TypeExpr[I] in ['a'..'z', 'A'..'Z', '0'..'9', '_']) do
        Inc(I);
      Tok := Copy(TypeExpr, StartIdx, I - StartIdx);
      if Tok <> '' then
        IdentList.Add(Tok);
    end
    else
      Inc(I);
  end;
end;

class function TDelSafeLinter.FindImportedModuleFileForLint(const ImpName, BaseDir: string; const Options: TLintOptions): string;
  function CamelToSnakeLocal(const S: string): string;
  var
    K: Integer;
  begin
    Result := '';
    for K := 1 to Length(S) do
    begin
      if (S[K] in ['A'..'Z']) and (K > 1) and (S[K - 1] <> '.') and (S[K - 1] <> '_') and
         (S[K - 1] <> '/') and (S[K - 1] <> '\') then
        Result := Result + '_' + LowerCase(S[K])
      else
        Result := Result + LowerCase(S[K]);
    end;
  end;

  function TryDir(const Dir: string; const Rel, RelLower, RelSnake, ShortName, ShortLower, ShortSnake: string): string;
  var
    CleanDir, Cand: string;
  begin
    Result := '';
    CleanDir := Trim(Dir);
    if (CleanDir = '') or (not DirectoryExists(CleanDir)) then Exit;
    CleanDir := IncludeTrailingPathDelimiter(CleanDir);
    Cand := CleanDir + Rel + '.dels'; if FileExists(Cand) then Exit(Cand);
    Cand := CleanDir + RelLower + '.dels'; if FileExists(Cand) then Exit(Cand);
    Cand := CleanDir + RelSnake + '.dels'; if FileExists(Cand) then Exit(Cand);
    if ShortName <> Rel then
    begin
      Cand := CleanDir + ShortName + '.dels'; if FileExists(Cand) then Exit(Cand);
      Cand := CleanDir + ShortLower + '.dels'; if FileExists(Cand) then Exit(Cand);
      Cand := CleanDir + ShortSnake + '.dels'; if FileExists(Cand) then Exit(Cand);
    end;
  end;

var
  Rel, RelLower, RelSnake, ShortName, ShortLower, ShortSnake, ExeDir, CleanBase: string;
  I: Integer;
begin
  Result := '';
  Rel := StringReplace(ImpName, '.', PathDelim, [rfReplaceAll]);
  RelLower := LowerCase(Rel);
  RelSnake := StringReplace(CamelToSnakeLocal(ImpName), '.', PathDelim, [rfReplaceAll]);
  ShortName := ImpName;
  if Pos('.', ShortName) > 0 then
    ShortName := Copy(ShortName, LastDelimiter('.', ShortName) + 1, Length(ShortName));
  ShortLower := LowerCase(ShortName);
  ShortSnake := CamelToSnakeLocal(ShortName);

  // 1. Same directory as linted file
  Result := TryDir(BaseDir, Rel, RelLower, RelSnake, ShortName, ShortLower, ShortSnake);
  if Result <> '' then Exit;

  // 2. Search paths from delsafe.json (paths.delsafe) and -I flags
  for I := 0 to High(Options.SearchPaths) do
  begin
    Result := TryDir(Options.SearchPaths[I], Rel, RelLower, RelSnake, ShortName, ShortLower, ShortSnake);
    if Result <> '' then Exit;
  end;

  // 3. Project root and project root/src
  if Options.ProjectRoot <> '' then
  begin
    Result := TryDir(Options.ProjectRoot, Rel, RelLower, RelSnake, ShortName, ShortLower, ShortSnake);
    if Result <> '' then Exit;
    Result := TryDir(IncludeTrailingPathDelimiter(Options.ProjectRoot) + 'src', Rel, RelLower, RelSnake, ShortName, ShortLower, ShortSnake);
    if Result <> '' then Exit;
  end;

  // 4. Built-in stdlib directories relative to compiler executable
  Result := TryDir(GetCompilerStdDir, Rel, RelLower, RelSnake, ShortName, ShortLower, ShortSnake);
  if Result <> '' then Exit;
  ExeDir := ExtractFileDir(GetCompilerExecutablePath);
  CleanBase := ExcludeTrailingPathDelimiter(ExeDir);
  Result := TryDir(CleanBase + PathDelim + '..' + PathDelim + 'std', Rel, RelLower, RelSnake, ShortName, ShortLower, ShortSnake);
  if Result <> '' then Exit;
  Result := TryDir(CleanBase + PathDelim + 'std', Rel, RelLower, RelSnake, ShortName, ShortLower, ShortSnake);
  if Result <> '' then Exit;
  Result := TryDir(CleanBase + PathDelim + '..', Rel, RelLower, RelSnake, ShortName, ShortLower, ShortSnake);
end;

class function TDelSafeLinter.ImportDefinesAnyUsedSymbol(const ImpFile: string; UsedIdents: TStringList): Boolean;
var
  SL: TStringList;
  Src: string;
  Lex: TDelSafeLexer;
  Prs: TDelSafeParser;
  ImpMod: TASTModule;
  I, J: Integer;
  TNode: TASTNode;
  Enm: TASTEnumDecl;
  SetD: TASTSetDecl;
begin
  Result := False;
  if (ImpFile = '') or (not FileExists(ImpFile)) or (not Assigned(UsedIdents)) then Exit;

  SL := TStringList.Create;
  Lex := nil;
  Prs := nil;
  ImpMod := nil;
  try
    try
      SL.LoadFromFile(ImpFile);
      Src := SL.Text;
      Lex := TDelSafeLexer.Create(Src, 1);
      Prs := TDelSafeParser.Create(Lex);
      ImpMod := Prs.ParseModule;
      if not Assigned(ImpMod) then Exit(False);

      for I := 0 to ImpMod.Functions.Count - 1 do
        if UsedIdents.IndexOf(TASTFunction(ImpMod.Functions[I]).Name) >= 0 then
          Exit(True);

      for I := 0 to ImpMod.Constants.Count - 1 do
        if UsedIdents.IndexOf(TASTConstDecl(ImpMod.Constants[I]).Name) >= 0 then
          Exit(True);

      for I := 0 to ImpMod.ModuleVars.Count - 1 do
        if UsedIdents.IndexOf(TASTVarDecl(ImpMod.ModuleVars[I]).Name) >= 0 then
          Exit(True);

      for I := 0 to ImpMod.Traits.Count - 1 do
        if UsedIdents.IndexOf(TASTTraitDecl(ImpMod.Traits[I]).Name) >= 0 then
          Exit(True);

      for I := 0 to ImpMod.ExternClasses.Count - 1 do
        if UsedIdents.IndexOf(TASTExternClassDecl(ImpMod.ExternClasses[I]).Name) >= 0 then
          Exit(True);

      for I := 0 to ImpMod.Types.Count - 1 do
      begin
        TNode := ImpMod.Types[I];
        if TNode is TASTRecordDecl then
        begin
          if UsedIdents.IndexOf(TASTRecordDecl(TNode).Name) >= 0 then Exit(True);
        end
        else if TNode is TASTEnumDecl then
        begin
          Enm := TASTEnumDecl(TNode);
          if UsedIdents.IndexOf(Enm.Name) >= 0 then Exit(True);
          for J := 0 to Enm.Variants.Count - 1 do
            if UsedIdents.IndexOf(TASTEnumVariant(Enm.Variants[J]).Name) >= 0 then Exit(True);
        end
        else if TNode is TASTSetDecl then
        begin
          SetD := TASTSetDecl(TNode);
          if UsedIdents.IndexOf(SetD.Name) >= 0 then Exit(True);
          for J := 0 to SetD.Variants.Count - 1 do
            if UsedIdents.IndexOf(TASTEnumVariant(SetD.Variants[J]).Name) >= 0 then Exit(True);
        end
        else if TNode is TASTArrayDecl then
        begin
          if UsedIdents.IndexOf(TASTArrayDecl(TNode).Name) >= 0 then Exit(True);
        end
        else if TNode is TASTSubrangeDecl then
        begin
          if UsedIdents.IndexOf(TASTSubrangeDecl(TNode).Name) >= 0 then Exit(True);
        end
        else if TNode is TASTMapDecl then
        begin
          if UsedIdents.IndexOf(TASTMapDecl(TNode).Name) >= 0 then Exit(True);
        end
        else if TNode is TASTTypeAliasDecl then
        begin
          if UsedIdents.IndexOf(TASTTypeAliasDecl(TNode).Name) >= 0 then Exit(True);
        end;
      end;
    except
      Result := False;
    end;
  finally
    if Assigned(ImpMod) then ImpMod.Free;
    if Assigned(Prs) then Prs.Free;
    if Assigned(Lex) then Lex.Free;
    SL.Free;
  end;
end;

class function TDelSafeLinter.DefaultOptions: TLintOptions;
begin
  Result.ProjectRoot := '';
  Result.CliPtrFromAddrStyle := '';
  Result.PtrFromAddrStyle := 'both';
  Result.PtrFromAddrSeverity := 'warning';
  SetLength(Result.Overrides, 0);
  SetLength(Result.SearchPaths, 0);
end;

class function TDelSafeLinter.HasPtrAllow(Allows: TStringList): Boolean;
var
  I: Integer;
  S: string;
begin
  Result := False;
  if not Assigned(Allows) then Exit;
  for I := 0 to Allows.Count - 1 do
  begin
    S := LowerCase(Trim(Allows[I]));
    if (S = 'ptr-from-addr-style') or (S = 'ptr_from_addr_style') or (S = 'l007') or (S = 'all') then
      Exit(True);
  end;
end;

class function TDelSafeLinter.HasMixedLogicalAllow(Allows: TStringList): Boolean;
var
  I: Integer;
  S: string;
begin
  Result := False;
  if not Assigned(Allows) then Exit;
  for I := 0 to Allows.Count - 1 do
  begin
    S := LowerCase(Trim(Allows[I]));
    if (S = 'mixed-logical-precedence') or (S = 'mixed_logical_precedence') or (S = 'l008') or (S = 'all') then
      Exit(True);
  end;
end;

class function TDelSafeLinter.WildcardMatch(const S, Pat: string): Boolean;
  function MatchHere(SI, PI: Integer): Boolean;
  begin
    if PI > Length(Pat) then
      Exit(SI > Length(S));
    if (Pat[PI] = '*') and (PI < Length(Pat)) and (Pat[PI + 1] = '*') then
    begin
      while (PI + 1 <= Length(Pat)) and (Pat[PI + 1] = '*') do
        Inc(PI);
      if (PI < Length(Pat)) and (Pat[PI + 1] = '/') then
      begin
        // '**/' matches zero or more path segments
        if MatchHere(SI, PI + 2) then Exit(True);
      end;
      if MatchHere(SI, PI + 1) then Exit(True);
      while SI <= Length(S) do
      begin
        Inc(SI);
        if MatchHere(SI, PI + 1) then Exit(True);
        if (PI < Length(Pat)) and (Pat[PI + 1] = '/') and (S[SI] = '/') and MatchHere(SI + 1, PI + 2) then
          Exit(True);
      end;
      Exit(False);
    end;
    if Pat[PI] = '*' then
    begin
      if MatchHere(SI, PI + 1) then Exit(True);
      while (SI <= Length(S)) and (S[SI] <> '/') do
      begin
        Inc(SI);
        if MatchHere(SI, PI + 1) then Exit(True);
      end;
      Exit(False);
    end;
    if SI > Length(S) then
      Exit(False);
    if (Pat[PI] = '?') and (S[SI] <> '/') then
      Exit(MatchHere(SI + 1, PI + 1));
    {$IFDEF WINDOWS}
    if LowerCase(Pat[PI]) = LowerCase(S[SI]) then
    {$ELSE}
    if Pat[PI] = S[SI] then
    {$ENDIF}
      Exit(MatchHere(SI + 1, PI + 1));
    Result := False;
  end;
begin
  Result := MatchHere(1, 1);
end;

class function TDelSafeLinter.MatchesFileGlob(const FilePath, ProjectRoot, Pattern: string): Boolean;
var
  NormFile, NormRoot, RelPath, NormPat, BaseName: string;
begin
  NormPat := StringReplace(Trim(Pattern), '\', '/', [rfReplaceAll]);
  if NormPat = '' then Exit(False);
  while Pos('./', NormPat) = 1 do
    Delete(NormPat, 1, 2);

  NormFile := StringReplace(ExpandFileName(FilePath), '\', '/', [rfReplaceAll]);
  BaseName := ExtractFileName(NormFile);
  RelPath := NormFile;
  if ProjectRoot <> '' then
  begin
    NormRoot := ExcludeTrailingPathDelimiter(ProjectRoot);
    NormRoot := StringReplace(ExpandFileName(NormRoot), '\', '/', [rfReplaceAll]);
    {$IFDEF WINDOWS}
    if Pos(LowerCase(NormRoot + '/'), LowerCase(NormFile)) = 1 then
      RelPath := Copy(NormFile, Length(NormRoot) + 2, Length(NormFile));
    {$ELSE}
    if Pos(NormRoot + '/', NormFile) = 1 then
      RelPath := Copy(NormFile, Length(NormRoot) + 2, Length(NormFile));
    {$ENDIF}
  end;

  if Pos('/', NormPat) > 0 then
    Result := WildcardMatch(RelPath, NormPat) or WildcardMatch(NormFile, '*/' + NormPat)
  else
    Result := WildcardMatch(BaseName, NormPat) or WildcardMatch(RelPath, NormPat);
end;

class procedure TDelSafeLinter.ResolvePtrRuleForFile(const FilePath: string; const Options: TLintOptions;
  out EffStyle: string; out EffSev: TLintSeverity);
var
  I, J: Integer;
  SevStr: string;
  Matched: Boolean;
begin
  EffStyle := LowerCase(Trim(Options.PtrFromAddrStyle));
  if (EffStyle <> 'intrinsic') and (EffStyle <> 'cast') then
    EffStyle := 'both';
  SevStr := LowerCase(Trim(Options.PtrFromAddrSeverity));

  for I := 0 to High(Options.Overrides) do
  begin
    Matched := False;
    for J := 0 to High(Options.Overrides[I].Files) do
    begin
      if MatchesFileGlob(FilePath, Options.ProjectRoot, Options.Overrides[I].Files[J]) then
      begin
        Matched := True;
        Break;
      end;
    end;
    if Matched then
    begin
      if Trim(Options.Overrides[I].PtrFromAddrStyle) <> '' then
        EffStyle := LowerCase(Trim(Options.Overrides[I].PtrFromAddrStyle));
      if Trim(Options.Overrides[I].PtrFromAddrSeverity) <> '' then
        SevStr := LowerCase(Trim(Options.Overrides[I].PtrFromAddrSeverity));
    end;
  end;

  if Trim(Options.CliPtrFromAddrStyle) <> '' then
    EffStyle := LowerCase(Trim(Options.CliPtrFromAddrStyle));
  if (EffStyle <> 'intrinsic') and (EffStyle <> 'cast') then
    EffStyle := 'both';

  if SevStr = 'error' then EffSev := lsError
  else if SevStr = 'hint' then EffSev := lsHint
  else EffSev := lsWarning;
end;

class function TDelSafeLinter.FixPtrFromAddrStyle(const FilePath: string; const Issues: array of TLintIssue): Integer;
var
  Lines: TStringList;
  I, LineIdx, P, TypeStart, TypeEnd, ArgStart, ArgEnd, Depth, IdentEnd, ExprStart, OpenP: Integer;
  LineStr, TargetType, ArgExpr, Replacement, NewLine, LowerLine: string;
  Modified, NeedsParens: Boolean;

  function FindPtrFromAddrCall(const S: string; out CallPos, GenStart, GenEnd, OpenParen, CloseParen: Integer): Boolean;
  var
    K, Q: Integer;
    LowerS: string;
    InStr: Boolean;
    QuoteCh: Char;
  begin
    Result := False;
    LowerS := LowerCase(S);
    K := 1;
    InStr := False;
    QuoteCh := #0;
    while K <= Length(S) do
    begin
      if InStr then
      begin
        if (S[K] = '\') and (K < Length(S)) then Inc(K, 2)
        else begin if S[K] = QuoteCh then InStr := False; Inc(K); end;
        Continue;
      end;
      if (S[K] = '"') or (S[K] = '''') then begin InStr := True; QuoteCh := S[K]; Inc(K); Continue; end;
      if Copy(LowerS, K, 12) = 'ptrfromaddr<' then
      begin
        if (K = 1) or not (S[K - 1] in ['A'..'Z', 'a'..'z', '0'..'9', '_']) then
        begin
          CallPos := K;
          GenStart := K + 12;
          Q := GenStart;
          Depth := 1;
          while (Q <= Length(S)) and (Depth > 0) do
          begin
            if S[Q] = '<' then Inc(Depth)
            else if S[Q] = '>' then Dec(Depth);
            if Depth > 0 then Inc(Q);
          end;
          if Depth <> 0 then Exit(False);
          GenEnd := Q;
          Inc(Q);
          while (Q <= Length(S)) and (S[Q] in [' ', #9]) do Inc(Q);
          if (Q > Length(S)) or (S[Q] <> '(') then Exit(False);
          OpenParen := Q;
          Inc(Q);
          Depth := 1;
          while (Q <= Length(S)) and (Depth > 0) do
          begin
            if (S[Q] = '"') or (S[Q] = '''') then
            begin
              QuoteCh := S[Q]; Inc(Q);
              while Q <= Length(S) do
              begin
                if (S[Q] = '\') and (Q < Length(S)) then Inc(Q, 2)
                else if S[Q] = QuoteCh then begin Inc(Q); Break; end
                else Inc(Q);
              end;
              Continue;
            end;
            if S[Q] = '(' then Inc(Depth)
            else if S[Q] = ')' then Dec(Depth);
            if Depth > 0 then Inc(Q);
          end;
          if Depth <> 0 then Exit(False);
          CloseParen := Q;
          Exit(True);
        end;
      end;
      Inc(K);
    end;
  end;

  function FindAsPtrCast(const S: string; StartCol: Integer; out ExprS, CastEnd: Integer; out BaseType: string): Boolean;
  var
    K, AsPos, CaretPos, Q, D: Integer;
    LowerS: string;
    InStr: Boolean;
    QuoteCh: Char;
  begin
    Result := False;
    LowerS := LowerCase(S);
    K := 1;
    InStr := False;
    QuoteCh := #0;
    while K <= Length(S) - 4 do
    begin
      if InStr then
      begin
        if (S[K] = '\') and (K < Length(S)) then Inc(K, 2)
        else begin if S[K] = QuoteCh then InStr := False; Inc(K); end;
        Continue;
      end;
      if (S[K] = '"') or (S[K] = '''') then begin InStr := True; QuoteCh := S[K]; Inc(K); Continue; end;
      if (Copy(LowerS, K, 2) = 'as') and
         (K > 1) and (not (S[K - 1] in ['A'..'Z', 'a'..'z', '0'..'9', '_'])) and
         (K + 2 <= Length(S)) and (not (S[K + 2] in ['A'..'Z', 'a'..'z', '0'..'9', '_'])) then
      begin
        Q := K + 2;
        while (Q <= Length(S)) and (S[Q] in [' ', #9]) do Inc(Q);
        if (Q <= Length(S)) and (S[Q] = '^') then
        begin
          AsPos := K;
          CaretPos := Q;
          Inc(Q);
          while (Q <= Length(S)) and (S[Q] in ['A'..'Z', 'a'..'z', '0'..'9', '_']) do Inc(Q);
          if Q > CaretPos + 1 then
          begin
            BaseType := Copy(S, CaretPos + 1, Q - (CaretPos + 1));
            CastEnd := Q - 1;
            // Scan backwards from AsPos to find start of LHS expression
            Q := AsPos - 1;
            while (Q >= 1) and (S[Q] in [' ', #9]) do Dec(Q);
            if Q < 1 then Exit(False);
            if S[Q] = ')' then
            begin
              D := 1; Dec(Q);
              while (Q >= 1) and (D > 0) do
              begin
                if S[Q] = ')' then Inc(D)
                else if S[Q] = '(' then Dec(D);
                if D > 0 then Dec(Q);
              end;
              if D <> 0 then Exit(False);
              // Include callee name if function call like Foo(x)
              while (Q > 1) and (S[Q - 1] in ['A'..'Z', 'a'..'z', '0'..'9', '_', '.', '@', '$', '%']) do
                Dec(Q);
              ExprS := Q;
            end
            else if S[Q] = ']' then
            begin
              D := 1; Dec(Q);
              while (Q >= 1) and (D > 0) do
              begin
                if S[Q] = ']' then Inc(D)
                else if S[Q] = '[' then Dec(D);
                if D > 0 then Dec(Q);
              end;
              if D <> 0 then Exit(False);
              while (Q > 1) and (S[Q - 1] in ['A'..'Z', 'a'..'z', '0'..'9', '_', '.', '@']) do
                Dec(Q);
              ExprS := Q;
            end
            else
            begin
              while (Q >= 1) and (S[Q] in ['A'..'Z', 'a'..'z', '0'..'9', '_', '.', '@', '$', '%']) do
                Dec(Q);
              ExprS := Q + 1;
            end;
            if (StartCol <= 1) or (ExprS <= AsPos) then
              Exit(True);
          end;
        end;
      end;
      Inc(K);
    end;
  end;

  function NeedsArgParens(const S: string): Boolean;
  var
    Idx, D: Integer;
  begin
    Result := False;
    if S = '' then Exit(False);
    if (S[1] = '(') and (S[Length(S)] = ')') then
    begin
      D := 0;
      for Idx := 1 to Length(S) do
      begin
        if S[Idx] = '(' then Inc(D)
        else if S[Idx] = ')' then
        begin
          Dec(D);
          if (D = 0) and (Idx < Length(S)) then Break;
        end;
      end;
      if (D = 0) and (Idx = Length(S)) then Exit(False);
    end;
    for Idx := 1 to Length(S) do
      if S[Idx] in [' ', #9, '+', '-', '*', '/', '<', '>', '='] then
        Exit(True);
  end;

begin
  Result := 0;
  if not FileExists(FilePath) then Exit;
  Modified := False;
  for I := 0 to High(Issues) do
    if (Issues[I].RuleCode = 'L007') and Issues[I].Fixable then
    begin
      Modified := True;
      Break;
    end;
  if not Modified then Exit;

  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(FilePath);
    Modified := False;
    for I := 0 to High(Issues) do
    begin
      if (Issues[I].RuleCode <> 'L007') or (not Issues[I].Fixable) then Continue;
      LineIdx := Issues[I].Line - 1;
      if (LineIdx < 0) or (LineIdx >= Lines.Count) then Continue;
      LineStr := Lines[LineIdx];

      if Issues[I].ExtraInfo = 'to-cast' then
      begin
        if FindPtrFromAddrCall(LineStr, P, TypeStart, TypeEnd, OpenP, ArgEnd) then
        begin
          TargetType := Trim(Copy(LineStr, TypeStart, TypeEnd - TypeStart));
          ArgStart := OpenP + 1;
          ArgExpr := Trim(Copy(LineStr, ArgStart, ArgEnd - ArgStart));
          NeedsParens := NeedsArgParens(ArgExpr);
          if NeedsParens then
            Replacement := '(' + ArgExpr + ') as ^' + TargetType
          else
            Replacement := ArgExpr + ' as ^' + TargetType;
          NewLine := Copy(LineStr, 1, P - 1) + Replacement + Copy(LineStr, ArgEnd + 1, Length(LineStr));
          Lines[LineIdx] := NewLine;
          Inc(Result);
          Modified := True;
        end;
      end
      else if Issues[I].ExtraInfo = 'to-intrinsic' then
      begin
        if FindAsPtrCast(LineStr, Issues[I].Col, ExprStart, IdentEnd, TargetType) then
        begin
          ArgExpr := Trim(Copy(LineStr, ExprStart, IdentEnd - ExprStart + 1));
          // Strip " as ^TargetType" suffix cleanly from ArgExpr
          LowerLine := LowerCase(ArgExpr);
          P := LastDelimiter('s', LowerLine);
          // Rescan from ExprStart up to the 'as' keyword inside LineStr
          P := ExprStart;
          while P <= IdentEnd do
          begin
            if (Copy(LowerCase(LineStr), P, 2) = 'as') and
               (P > 1) and (not (LineStr[P - 1] in ['A'..'Z', 'a'..'z', '0'..'9', '_'])) and
               (not (LineStr[P + 2] in ['A'..'Z', 'a'..'z', '0'..'9', '_'])) then
            begin
              ArgExpr := Trim(Copy(LineStr, ExprStart, P - ExprStart));
              Break;
            end;
            Inc(P);
          end;
          if (Length(ArgExpr) >= 2) and (ArgExpr[1] = '(') and (ArgExpr[Length(ArgExpr)] = ')') then
          begin
            // Unwrap a single balanced outer parenthesized group
            Depth := 0;
            for P := 1 to Length(ArgExpr) do
            begin
              if ArgExpr[P] = '(' then Inc(Depth)
              else if ArgExpr[P] = ')' then
              begin
                Dec(Depth);
                if (Depth = 0) and (P < Length(ArgExpr)) then Break;
              end;
            end;
            if (Depth = 0) and (P = Length(ArgExpr)) then
              ArgExpr := Trim(Copy(ArgExpr, 2, Length(ArgExpr) - 2));
          end;
          Replacement := Format('PtrFromAddr<%s>(%s)', [TargetType, ArgExpr]);
          NewLine := Copy(LineStr, 1, ExprStart - 1) + Replacement + Copy(LineStr, IdentEnd + 1, Length(LineStr));
          Lines[LineIdx] := NewLine;
          Inc(Result);
          Modified := True;
        end;
      end;
    end;
    if Modified then
      Lines.SaveToFile(FilePath);
  finally
    Lines.Free;
  end;
end;

class function TDelSafeLinter.FixUnusedImports(const FilePath: string; UnusedImports: TStringList): Integer;
var
  Lines, NewLines: TStringList;
  I, J: Integer;
  LineTrimmed: string;
  ShouldRemove: Boolean;
  TargetImport: string;
begin
  Result := 0;
  if not FileExists(FilePath) or (UnusedImports.Count = 0) then Exit;

  Lines := TStringList.Create;
  NewLines := TStringList.Create;
  try
    Lines.LoadFromFile(FilePath);
    for I := 0 to Lines.Count - 1 do
    begin
      LineTrimmed := Trim(Lines[I]);
      ShouldRemove := False;

      for J := 0 to UnusedImports.Count - 1 do
      begin
        TargetImport := UnusedImports[J];
        if (Pos('import ' + TargetImport + ';', LineTrimmed) = 1) or
           (Pos('import pascal ' + TargetImport + ';', LineTrimmed) = 1) or
           (Pos('import c ' + TargetImport + ';', LineTrimmed) = 1) or
           (LineTrimmed = 'import ' + TargetImport) then
        begin
          ShouldRemove := True;
          Inc(Result);
          Break;
        end;
      end;

      if not ShouldRemove then
        NewLines.Add(Lines[I]);
    end;

    if Result > 0 then
      NewLines.SaveToFile(FilePath);
  finally
    Lines.Free;
    NewLines.Free;
  end;
end;

class function TDelSafeLinter.LintModule(const FilePath: string; AModule: TASTModule; Fix: Boolean): TLintResult;
begin
  Result := LintModule(FilePath, AModule, Fix, DefaultOptions);
end;

class function TDelSafeLinter.LintModule(const FilePath: string; AModule: TASTModule; Fix: Boolean; const Options: TLintOptions): TLintResult;
var
  AllModuleIdents: TStringList;
  BodyIdents: TStringList;
  UnusedImports: TStringList;
  ScopeVarNames, ScopeVarTypes: TStringList;
  I, J, K: Integer;
  ImpName, SubName, ImpFile, EffPtrStyle: string;
  EffPtrSev: TLintSeverity;
  ModuleAllowPtr, ModuleAllowMixedLog, AllowMixedLog, IsImpUsed: Boolean;
  Func: TASTFunction;
  ImplNode: TASTImplDecl;
  ParamNode: TASTParam;
  VarNode: TASTVarDecl;
  TypeNode: TASTNode;
  BinExpr: TASTBinaryExpr;

  procedure AddScopeVar(const AName, AType: string);
  var
    Idx: Integer;
  begin
    for Idx := ScopeVarNames.Count - 1 downto 0 do
      if SameText(ScopeVarNames[Idx], AName) then
      begin
        ScopeVarTypes[Idx] := AType;
        Exit;
      end;
    ScopeVarNames.Add(AName);
    ScopeVarTypes.Add(AType);
  end;

  function LookupScopeVarType(const AName: string): string;
  var
    Idx: Integer;
  begin
    for Idx := ScopeVarNames.Count - 1 downto 0 do
      if SameText(ScopeVarNames[Idx], AName) then
        Exit(ScopeVarTypes[Idx]);
    Result := '';
  end;

  function IsPointerTypeStr(const T: string): Boolean;
  var
    S: string;
  begin
    S := Trim(T);
    Result := (S <> '') and ((S[1] = '^') or SameText(S, 'Pointer') or SameText(S, 'CStr') or SameText(S, 'String'));
  end;

  function IsPointerSourceExpr(Expr: TASTExpr): Boolean;
  var
    U: TASTUnaryExpr;
    C: TASTCallExpr;
  begin
    Result := False;
    if not Assigned(Expr) then Exit;
    if Expr is TASTUnaryExpr then
    begin
      U := TASTUnaryExpr(Expr);
      if U.Op = '@' then Exit(True);
      Exit(False);
    end
    else if Expr is TASTLiteralExpr then
      Exit(TASTLiteralExpr(Expr).Kind in [lkString, lkNil])
    else if Expr is TASTIdentifierExpr then
      Exit(TASTIdentifierExpr(Expr).IsFnValueRef or IsPointerTypeStr(LookupScopeVarType(TASTIdentifierExpr(Expr).Name)))
    else if Expr is TASTCastExpr then
      Exit(IsPointerTypeStr(TASTCastExpr(Expr).TargetType))
    else if Expr is TASTCallExpr then
    begin
      C := TASTCallExpr(Expr);
      Exit(SameText(C.Callee, 'PtrFromAddr') or SameText(C.Callee, 'Ptr'));
    end;
  end;

  procedure CheckExprForPtrStyle(Expr: TASTExpr; AllowPtr: Boolean);
  var
    CastE: TASTCastExpr;
    CallE: TASTCallExpr;
    BinE: TASTBinaryExpr;
    SubI: Integer;
    BaseT: string;
  begin
    if (not Assigned(Expr)) or AllowPtr or (EffPtrStyle = 'both') then Exit;
    if Expr is TASTCastExpr then
    begin
      CastE := TASTCastExpr(Expr);
      if (EffPtrStyle = 'intrinsic') and
         (Length(Trim(CastE.TargetType)) > 1) and
         (Trim(CastE.TargetType)[1] = '^') and
         (not IsPointerSourceExpr(CastE.Expr)) then
      begin
        BaseT := Copy(Trim(CastE.TargetType), 2, Length(Trim(CastE.TargetType)));
        AddIssue(Result, 'ptr-from-addr-style', 'L007',
          Format('Prefer "PtrFromAddr<%s>(...)" instead of integer-to-pointer cast "as ^%s" under active lint rules.', [BaseT, BaseT]),
          FilePath, CastE.Line, CastE.Col, EffPtrSev, True, 'to-intrinsic');
      end;
      CheckExprForPtrStyle(CastE.Expr, AllowPtr);
    end
    else if Expr is TASTCallExpr then
    begin
      CallE := TASTCallExpr(Expr);
      if (EffPtrStyle = 'cast') and
         SameText(CallE.Callee, 'PtrFromAddr') and
         (CallE.GenericArgs.Count = 1) and
         (CallE.Args.Count = 1) then
      begin
        BaseT := Trim(CallE.GenericArgs[0]);
        AddIssue(Result, 'ptr-from-addr-style', 'L007',
          Format('Prefer "... as ^%s" cast instead of "PtrFromAddr<%s>(...)" under active lint rules.', [BaseT, BaseT]),
          FilePath, CallE.Line, CallE.Col, EffPtrSev, True, 'to-cast');
      end;
      if Assigned(CallE.CalleeExpr) then
        CheckExprForPtrStyle(CallE.CalleeExpr, AllowPtr);
      for SubI := 0 to CallE.Args.Count - 1 do
        CheckExprForPtrStyle(TASTCallArg(CallE.Args[SubI]).Expr, AllowPtr);
    end
    else if Expr is TASTBinaryExpr then
    begin
      BinE := TASTBinaryExpr(Expr);
      CheckExprForPtrStyle(BinE.Left, AllowPtr);
      CheckExprForPtrStyle(BinE.Right, AllowPtr);
    end
    else if Expr is TASTUnaryExpr then
      CheckExprForPtrStyle(TASTUnaryExpr(Expr).Expr, AllowPtr)
    else if Expr is TASTMemberAccessExpr then
      CheckExprForPtrStyle(TASTMemberAccessExpr(Expr).Target, AllowPtr)
    else if Expr is TASTIndexExpr then
    begin
      CheckExprForPtrStyle(TASTIndexExpr(Expr).Target, AllowPtr);
      for SubI := 0 to TASTIndexExpr(Expr).Indices.Count - 1 do
        CheckExprForPtrStyle(TASTExpr(TASTIndexExpr(Expr).Indices[SubI]), AllowPtr);
    end
    else if Expr is TASTIfExpr then
    begin
      CheckExprForPtrStyle(TASTIfExpr(Expr).Condition, AllowPtr);
      CheckExprForPtrStyle(TASTIfExpr(Expr).ThenExpr, AllowPtr);
      CheckExprForPtrStyle(TASTIfExpr(Expr).ElseExpr, AllowPtr);
    end
    else if Expr is TASTSetLiteralExpr then
    begin
      for SubI := 0 to TASTSetLiteralExpr(Expr).Elements.Count - 1 do
        CheckExprForPtrStyle(TASTExpr(TASTSetLiteralExpr(Expr).Elements[SubI]), AllowPtr);
    end
    else if Expr is TASTTupleLiteralExpr then
    begin
      for SubI := 0 to TASTTupleLiteralExpr(Expr).Elements.Count - 1 do
        CheckExprForPtrStyle(TASTExpr(TASTTupleLiteralExpr(Expr).Elements[SubI]), AllowPtr);
    end;
  end;

  procedure CheckStmtListForPtrStyle(List: TASTNodeList; AllowPtr: Boolean);
    procedure CheckSingleStmtForPtrStyle(St: TASTStmt);
    var
      KIdx: Integer;
      VDNode: TASTVarDecl;
    begin
      if (not Assigned(St)) or AllowPtr or (EffPtrStyle = 'both') then Exit;
      if St is TASTAssignStmt then
      begin
        CheckExprForPtrStyle(TASTAssignStmt(St).Target, AllowPtr);
        CheckExprForPtrStyle(TASTAssignStmt(St).Expr, AllowPtr);
      end
      else if St is TASTCallStmt then
        CheckExprForPtrStyle(TASTCallStmt(St).CallExpr, AllowPtr)
      else if St is TASTExprStmt then
        CheckExprForPtrStyle(TASTExprStmt(St).Expr, AllowPtr)
      else if St is TASTReturnStmt then
        CheckExprForPtrStyle(TASTReturnStmt(St).Expr, AllowPtr)
      else if St is TASTVarDeclStmt then
      begin
        for KIdx := 0 to TASTVarDeclStmt(St).Decls.Count - 1 do
        begin
          VDNode := TASTVarDecl(TASTVarDeclStmt(St).Decls[KIdx]);
          AddScopeVar(VDNode.Name, VDNode.TypeName);
          CheckExprForPtrStyle(VDNode.InitialExpr, AllowPtr);
        end;
      end
      else if St is TASTIfStmt then
      begin
        CheckExprForPtrStyle(TASTIfStmt(St).Condition, AllowPtr);
        CheckStmtListForPtrStyle(TASTIfStmt(St).ThenBranch, AllowPtr);
        CheckStmtListForPtrStyle(TASTIfStmt(St).ElseBranch, AllowPtr);
      end
      else if St is TASTWhileStmt then
      begin
        CheckExprForPtrStyle(TASTWhileStmt(St).Condition, AllowPtr);
        CheckStmtListForPtrStyle(TASTWhileStmt(St).Body, AllowPtr);
      end
      else if St is TASTForStmt then
      begin
        CheckExprForPtrStyle(TASTForStmt(St).StartExpr, AllowPtr);
        CheckExprForPtrStyle(TASTForStmt(St).EndExpr, AllowPtr);
        CheckExprForPtrStyle(TASTForStmt(St).CollectionExpr, AllowPtr);
        CheckStmtListForPtrStyle(TASTForStmt(St).Body, AllowPtr);
      end
      else if St is TASTRepeatStmt then
      begin
        CheckStmtListForPtrStyle(TASTRepeatStmt(St).Body, AllowPtr);
        CheckExprForPtrStyle(TASTRepeatStmt(St).Condition, AllowPtr);
      end
      else if St is TASTUnsafeStmt then
        CheckStmtListForPtrStyle(TASTUnsafeStmt(St).Body, AllowPtr)
      else if St is TASTTryStmt then
      begin
        CheckStmtListForPtrStyle(TASTTryStmt(St).TryBody, AllowPtr);
        CheckStmtListForPtrStyle(TASTTryStmt(St).ExceptBody, AllowPtr);
      end
      else if St is TASTDeferStmt then
        CheckSingleStmtForPtrStyle(TASTDeferStmt(St).Stmt)
      else if St is TASTMatchStmt then
      begin
        CheckExprForPtrStyle(TASTMatchStmt(St).Expr, AllowPtr);
        for KIdx := 0 to TASTMatchStmt(St).Cases.Count - 1 do
        begin
          CheckExprForPtrStyle(TASTMatchCase(TASTMatchStmt(St).Cases[KIdx]).Guard, AllowPtr);
          CheckStmtListForPtrStyle(TASTMatchCase(TASTMatchStmt(St).Cases[KIdx]).Body, AllowPtr);
        end;
      end;
    end;
  var
    SIdx: Integer;
  begin
    if (not Assigned(List)) or AllowPtr or (EffPtrStyle = 'both') then Exit;
    for SIdx := 0 to List.Count - 1 do
      if List[SIdx] is TASTStmt then
        CheckSingleStmtForPtrStyle(TASTStmt(List[SIdx]));
  end;

  procedure CheckExprForRedundancies(Expr: TASTExpr);
  var
    CallNode: TASTCallExpr;
    SubI: Integer;
  begin
    if not Assigned(Expr) then Exit;
    if Expr is TASTBinaryExpr then
    begin
      BinExpr := TASTBinaryExpr(Expr);
      // Check redundant boolean comparisons: x = true, x = false, etc.
      if (BinExpr.Op = '=') or (BinExpr.Op = '<>') then
      begin
        if (BinExpr.Left is TASTLiteralExpr) and (TASTLiteralExpr(BinExpr.Left).Kind = lkBool) then
          AddIssue(Result, 'redundant-boolean', 'L005',
            Format('Redundant boolean comparison with literal "%s". Simplify the condition.', [TASTLiteralExpr(BinExpr.Left).Value]),
            FilePath, BinExpr.Line, BinExpr.Col, lsHint)
        else if (BinExpr.Right is TASTLiteralExpr) and (TASTLiteralExpr(BinExpr.Right).Kind = lkBool) then
          AddIssue(Result, 'redundant-boolean', 'L005',
            Format('Redundant boolean comparison with literal "%s". Simplify the condition.', [TASTLiteralExpr(BinExpr.Right).Value]),
            FilePath, BinExpr.Line, BinExpr.Col, lsHint);
      end;
      // L008: Unparenthesized mixed "and" inside "or"/"xor"
      if (not AllowMixedLog) and (SameText(BinExpr.Op, 'or') or SameText(BinExpr.Op, 'xor')) then
      begin
        if (BinExpr.Left is TASTBinaryExpr) and SameText(TASTBinaryExpr(BinExpr.Left).Op, 'and') and
           (not TASTBinaryExpr(BinExpr.Left).IsParenthesized) then
          AddIssue(Result, 'mixed-logical-precedence', 'L008',
            'Mixed "and" and "or"/"xor" without parentheses; add parentheses to clarify precedence (e.g., "(a and b) or c").',
            FilePath, BinExpr.Line, BinExpr.Col, lsWarning)
        else if (BinExpr.Right is TASTBinaryExpr) and SameText(TASTBinaryExpr(BinExpr.Right).Op, 'and') and
                (not TASTBinaryExpr(BinExpr.Right).IsParenthesized) then
          AddIssue(Result, 'mixed-logical-precedence', 'L008',
            'Mixed "and" and "or"/"xor" without parentheses; add parentheses to clarify precedence (e.g., "a or (b and c)").',
            FilePath, BinExpr.Line, BinExpr.Col, lsWarning);
      end;
      CheckExprForRedundancies(BinExpr.Left);
      CheckExprForRedundancies(BinExpr.Right);
    end
    else if Expr is TASTUnaryExpr then
      CheckExprForRedundancies(TASTUnaryExpr(Expr).Expr)
    else if Expr is TASTCastExpr then
      CheckExprForRedundancies(TASTCastExpr(Expr).Expr)
    else if Expr is TASTCallExpr then
    begin
      CallNode := TASTCallExpr(Expr);
      for SubI := 0 to CallNode.Args.Count - 1 do
        CheckExprForRedundancies(TASTCallArg(CallNode.Args[SubI]).Expr);
    end
    else if Expr is TASTMemberAccessExpr then
      CheckExprForRedundancies(TASTMemberAccessExpr(Expr).Target)
    else if Expr is TASTIfExpr then
    begin
      CheckExprForRedundancies(TASTIfExpr(Expr).Condition);
      CheckExprForRedundancies(TASTIfExpr(Expr).ThenExpr);
      CheckExprForRedundancies(TASTIfExpr(Expr).ElseExpr);
    end
    else if Expr is TASTMapLiteralExpr then
    begin
      for SubI := 0 to TASTMapLiteralExpr(Expr).Keys.Count - 1 do
      begin
        CheckExprForRedundancies(TASTExpr(TASTMapLiteralExpr(Expr).Keys[SubI]));
        CheckExprForRedundancies(TASTExpr(TASTMapLiteralExpr(Expr).Values[SubI]));
      end;
    end
    else if Expr is TASTMatchExpr then
    begin
      CheckExprForRedundancies(TASTMatchExpr(Expr).Expr);
      for SubI := 0 to TASTMatchExpr(Expr).Cases.Count - 1 do
      begin
        if Assigned(TASTMatchCase(TASTMatchExpr(Expr).Cases[SubI]).Guard) then
          CheckExprForRedundancies(TASTMatchCase(TASTMatchExpr(Expr).Cases[SubI]).Guard);
        CheckExprForRedundancies(TASTMatchCase(TASTMatchExpr(Expr).Cases[SubI]).ValueExpr);
      end;
    end;
  end;

  procedure CheckStmtListForDeadCode(List: TASTNodeList);
  var
    SIdx, K: Integer;
    CurStmt: TASTStmt;
    LocalReturnFound: Boolean;
    LocRetLine, LocRetCol: Integer;
  begin
    if not Assigned(List) then Exit;
    LocalReturnFound := False;
    LocRetLine := 0;
    LocRetCol := 0;

    for SIdx := 0 to List.Count - 1 do
    begin
      if not (List[SIdx] is TASTStmt) then Continue;
      CurStmt := TASTStmt(List[SIdx]);

      if LocalReturnFound then
      begin
        AddIssue(Result, 'unreachable-code', 'L003',
          Format('Unreachable statement (dead code) after return statement at line %d:%d.', [LocRetLine, LocRetCol]),
          FilePath, CurStmt.Line, CurStmt.Col, lsWarning);
      end
      else if CurStmt is TASTReturnStmt then
      begin
        LocalReturnFound := True;
        LocRetLine := CurStmt.Line;
        LocRetCol := CurStmt.Col;
      end;

      // Inspect sub-blocks
      if CurStmt is TASTIfStmt then
      begin
        CheckExprForRedundancies(TASTIfStmt(CurStmt).Condition);
        CheckStmtListForDeadCode(TASTIfStmt(CurStmt).ThenBranch);
        CheckStmtListForDeadCode(TASTIfStmt(CurStmt).ElseBranch);
      end
      else if CurStmt is TASTWhileStmt then
      begin
        CheckExprForRedundancies(TASTWhileStmt(CurStmt).Condition);
        CheckStmtListForDeadCode(TASTWhileStmt(CurStmt).Body);
      end
      else if CurStmt is TASTForStmt then
      begin
        CheckExprForRedundancies(TASTForStmt(CurStmt).StartExpr);
        CheckExprForRedundancies(TASTForStmt(CurStmt).EndExpr);
        CheckStmtListForDeadCode(TASTForStmt(CurStmt).Body);
      end
      else if CurStmt is TASTRepeatStmt then
      begin
        CheckStmtListForDeadCode(TASTRepeatStmt(CurStmt).Body);
        if Assigned(TASTRepeatStmt(CurStmt).Condition) then
          CheckExprForRedundancies(TASTRepeatStmt(CurStmt).Condition);
      end
      else if CurStmt is TASTAssignStmt then
        CheckExprForRedundancies(TASTAssignStmt(CurStmt).Expr)
      else if CurStmt is TASTCallStmt then
        CheckExprForRedundancies(TASTCallStmt(CurStmt).CallExpr)
      else if CurStmt is TASTReturnStmt then
        CheckExprForRedundancies(TASTReturnStmt(CurStmt).Expr)
      else if CurStmt is TASTTryStmt then
      begin
        CheckStmtListForDeadCode(TASTTryStmt(CurStmt).TryBody);
        CheckStmtListForDeadCode(TASTTryStmt(CurStmt).ExceptBody);
      end
      else if CurStmt is TASTUnsafeStmt then
        CheckStmtListForDeadCode(TASTUnsafeStmt(CurStmt).Body)
      else if CurStmt is TASTRaiseStmt then
        CheckExprForRedundancies(TASTRaiseStmt(CurStmt).Expr)
      else if CurStmt is TASTVarDeclStmt then
      begin
        for K := 0 to TASTVarDeclStmt(CurStmt).Decls.Count - 1 do
          CheckExprForRedundancies(TASTVarDecl(TASTVarDeclStmt(CurStmt).Decls[K]).InitialExpr);
      end
      else if CurStmt is TASTMatchStmt then
      begin
        CheckExprForRedundancies(TASTMatchStmt(CurStmt).Expr);
        for K := 0 to TASTMatchStmt(CurStmt).Cases.Count - 1 do
        begin
          if Assigned(TASTMatchCase(TASTMatchStmt(CurStmt).Cases[K]).Guard) then
            CheckExprForRedundancies(TASTMatchCase(TASTMatchStmt(CurStmt).Cases[K]).Guard);
          CheckStmtListForDeadCode(TASTMatchCase(TASTMatchStmt(CurStmt).Cases[K]).Body);
        end;
      end;
    end;
  end;

begin
  Result.FileName := FilePath;
  Result.IssueCount := 0;
  Result.HasErrors := False;
  Result.HasWarnings := False;
  Result.FixedCount := 0;
  SetLength(Result.Issues, 0);

  if not Assigned(AModule) then Exit;

  AllModuleIdents := TStringList.Create;
  BodyIdents := TStringList.Create;
  UnusedImports := TStringList.Create;
  ScopeVarNames := TStringList.Create;
  ScopeVarTypes := TStringList.Create;
  try
    ResolvePtrRuleForFile(FilePath, Options, EffPtrStyle, EffPtrSev);
    ModuleAllowPtr := HasPtrAllow(AModule.LintAllows);
    ModuleAllowMixedLog := HasMixedLogicalAllow(AModule.LintAllows);
    AllowMixedLog := ModuleAllowMixedLog;
    AllModuleIdents.Duplicates := dupIgnore;
    AllModuleIdents.Sorted := True;
    AllModuleIdents.CaseSensitive := False;

    // 1. Collect all global identifiers and type names referenced in the module
    for I := 0 to AModule.Constants.Count - 1 do
    begin
      CollectTypeIdentTokens(TASTConstDecl(AModule.Constants[I]).TypeName, AllModuleIdents);
      CollectIdentifiersInExpr(TASTConstDecl(AModule.Constants[I]).ValueExpr, AllModuleIdents);
    end;

    for I := 0 to AModule.ModuleVars.Count - 1 do
    begin
      CollectTypeIdentTokens(TASTVarDecl(AModule.ModuleVars[I]).TypeName, AllModuleIdents);
      CollectIdentifiersInExpr(TASTVarDecl(AModule.ModuleVars[I]).InitialExpr, AllModuleIdents);
      CheckExprForRedundancies(TASTVarDecl(AModule.ModuleVars[I]).InitialExpr);
    end;

    for I := 0 to AModule.Types.Count - 1 do
    begin
      TypeNode := AModule.Types[I];
      if TypeNode is TASTRecordDecl then
      begin
        for K := 0 to TASTRecordDecl(TypeNode).Fields.Count - 1 do
          CollectTypeIdentTokens(TASTRecordField(TASTRecordDecl(TypeNode).Fields[K]).TypeName, AllModuleIdents);
      end
      else if TypeNode is TASTTypeAliasDecl then
        CollectTypeIdentTokens(TASTTypeAliasDecl(TypeNode).TargetType, AllModuleIdents)
      else if TypeNode is TASTArrayDecl then
        CollectTypeIdentTokens(TASTArrayDecl(TypeNode).ElemType, AllModuleIdents)
      else if TypeNode is TASTEnumDecl then
      begin
        for K := 0 to TASTEnumDecl(TypeNode).Variants.Count - 1 do
          for J := 0 to TASTEnumVariant(TASTEnumDecl(TypeNode).Variants[K]).Fields.Count - 1 do
            CollectTypeIdentTokens(TASTRecordField(TASTEnumVariant(TASTEnumDecl(TypeNode).Variants[K]).Fields[J]).TypeName, AllModuleIdents);
      end;
    end;

    for I := 0 to AModule.Functions.Count - 1 do
    begin
      Func := TASTFunction(AModule.Functions[I]);
      for K := 0 to Func.Params.Count - 1 do
        CollectTypeIdentTokens(TASTParam(Func.Params[K]).TypeName, AllModuleIdents);
      CollectTypeIdentTokens(Func.ReturnType, AllModuleIdents);
      for K := 0 to Func.LocalVars.Count - 1 do
      begin
        CollectTypeIdentTokens(TASTVarDecl(Func.LocalVars[K]).TypeName, AllModuleIdents);
        CollectIdentifiersInExpr(TASTVarDecl(Func.LocalVars[K]).InitialExpr, AllModuleIdents);
      end;
      CollectIdentifiersInNodeList(Func.Body, AllModuleIdents);
      CollectIdentifiersInNodeList(Func.Requires, AllModuleIdents);
      CollectIdentifiersInNodeList(Func.Ensures, AllModuleIdents);
    end;

    for I := 0 to AModule.Impls.Count - 1 do
    begin
      CollectTypeIdentTokens(TASTImplDecl(AModule.Impls[I]).TargetTypeName, AllModuleIdents);
      CollectTypeIdentTokens(TASTImplDecl(AModule.Impls[I]).TraitName, AllModuleIdents);
      for K := 0 to TASTImplDecl(AModule.Impls[I]).Methods.Count - 1 do
      begin
        Func := TASTFunction(TASTImplDecl(AModule.Impls[I]).Methods[K]);
        for J := 0 to Func.Params.Count - 1 do
          CollectTypeIdentTokens(TASTParam(Func.Params[J]).TypeName, AllModuleIdents);
        CollectTypeIdentTokens(Func.ReturnType, AllModuleIdents);
        for J := 0 to Func.LocalVars.Count - 1 do
        begin
          CollectTypeIdentTokens(TASTVarDecl(Func.LocalVars[J]).TypeName, AllModuleIdents);
          CollectIdentifiersInExpr(TASTVarDecl(Func.LocalVars[J]).InitialExpr, AllModuleIdents);
        end;
        CollectIdentifiersInNodeList(Func.Body, AllModuleIdents);
        CollectIdentifiersInNodeList(Func.Requires, AllModuleIdents);
        CollectIdentifiersInNodeList(Func.Ensures, AllModuleIdents);
      end;
    end;

    CollectIdentifiersInNodeList(AModule.InitBody, AllModuleIdents);
    CollectIdentifiersInNodeList(AModule.FiniBody, AllModuleIdents);

    if Assigned(AModule.ProgramBlock) then
    begin
      for K := 0 to AModule.ProgramBlock.LocalVars.Count - 1 do
      begin
        CollectTypeIdentTokens(TASTVarDecl(AModule.ProgramBlock.LocalVars[K]).TypeName, AllModuleIdents);
        CollectIdentifiersInExpr(TASTVarDecl(AModule.ProgramBlock.LocalVars[K]).InitialExpr, AllModuleIdents);
      end;
      CollectIdentifiersInNodeList(AModule.ProgramBlock.Body, AllModuleIdents);
    end;

    // 2. Rule L002: Unused Imports Check
    for I := 0 to AModule.Imports.Count - 1 do
    begin
      ImpName := AModule.Imports[I];
      // For imports like 'std.math', extract trailing segment 'math'
      SubName := ImpName;
      if Pos('.', SubName) > 0 then
        SubName := Copy(SubName, LastDelimiter('.', SubName) + 1, Length(SubName));

      IsImpUsed := (AllModuleIdents.IndexOf(ImpName) >= 0) or (AllModuleIdents.IndexOf(SubName) >= 0);
      if (not IsImpUsed) and Assigned(AModule.ImportAliases) then
      begin
        for K := 0 to AModule.ImportAliases.Count - 1 do
        begin
          if SameText(AModule.ImportAliases.ValueFromIndex[K], ImpName) and
             (AllModuleIdents.IndexOf(AModule.ImportAliases.Names[K]) >= 0) then
          begin
            IsImpUsed := True;
            Break;
          end;
        end;
      end;

      // Resolve imported module to check unqualified calls, types, constants, and enum variants
      if not IsImpUsed then
      begin
        ImpFile := FindImportedModuleFileForLint(ImpName, ExtractFileDir(ExpandFileName(FilePath)), Options);
        if (ImpFile <> '') and ImportDefinesAnyUsedSymbol(ImpFile, AllModuleIdents) then
          IsImpUsed := True;
      end;

      if not IsImpUsed then
      begin
        UnusedImports.Add(ImpName);
        AddIssue(Result, 'unused-import', 'L002',
          Format('Imported module "%s" is never referenced in code.', [ImpName]),
          FilePath, 1, 1, lsWarning, True, ImpName);
      end;
    end;

    // 3. Rule L006: Type Naming Convention Check (PascalCase)
    for I := 0 to AModule.Types.Count - 1 do
    begin
      TypeNode := AModule.Types[I];
      if TypeNode is TASTRecordDecl then
      begin
        if not IsPascalCase(TASTRecordDecl(TypeNode).Name) then
          AddIssue(Result, 'naming-convention', 'L006',
            Format('Record type "%s" should follow PascalCase (start with an uppercase letter).', [TASTRecordDecl(TypeNode).Name]),
            FilePath, TypeNode.Line, TypeNode.Col, lsHint);
      end
      else if TypeNode is TASTEnumDecl then
      begin
        if not IsPascalCase(TASTEnumDecl(TypeNode).Name) then
          AddIssue(Result, 'naming-convention', 'L006',
            Format('Enum type "%s" should follow PascalCase (start with an uppercase letter).', [TASTEnumDecl(TypeNode).Name]),
            FilePath, TypeNode.Line, TypeNode.Col, lsHint);
      end;
    end;

    // 4. Rules L001 (Unused Variables), L004 (Unused Params), L003 (Dead Code) in Functions
    for I := 0 to AModule.Functions.Count - 1 do
    begin
      Func := TASTFunction(AModule.Functions[I]);
      BodyIdents.Clear;
      BodyIdents.Sorted := True;
      CollectIdentifiersInNodeList(Func.Body, BodyIdents);
      CollectIdentifiersInNodeList(Func.Requires, BodyIdents);
      CollectIdentifiersInNodeList(Func.Ensures, BodyIdents);

      // L004: Unused parameters
      for J := 0 to Func.Params.Count - 1 do
      begin
        ParamNode := TASTParam(Func.Params[J]);
        if (ParamNode.Name <> 'self') and (Length(ParamNode.Name) > 0) and (ParamNode.Name[1] <> '_') then
        begin
          if BodyIdents.IndexOf(ParamNode.Name) < 0 then
            AddIssue(Result, 'unused-param', 'L004',
              Format('Parameter "%s" is never used in function "%s". (Hint: prefix with "_" if intentional).', [ParamNode.Name, Func.Name]),
              FilePath, ParamNode.Line, ParamNode.Col, lsWarning);
        end;
      end;

      // L001: Unused local variables
      for J := 0 to Func.LocalVars.Count - 1 do
      begin
        VarNode := TASTVarDecl(Func.LocalVars[J]);
        if (Length(VarNode.Name) > 0) and (VarNode.Name[1] <> '_') then
        begin
          if BodyIdents.IndexOf(VarNode.Name) < 0 then
            AddIssue(Result, 'unused-variable', 'L001',
              Format('Local variable "%s" is never used in function "%s". (Hint: prefix with "_" if intentional).', [VarNode.Name, Func.Name]),
              FilePath, VarNode.Line, VarNode.Col, lsWarning);
        end;
      end;

      // L003: Dead code and Redundancies (includes L008 mixed logical check)
      AllowMixedLog := ModuleAllowMixedLog or HasMixedLogicalAllow(Func.LintAllows);
      CheckStmtListForDeadCode(Func.Body);
      AllowMixedLog := ModuleAllowMixedLog;

      // L007: PtrFromAddr<T> vs as ^T style check
      ScopeVarNames.Clear;
      ScopeVarTypes.Clear;
      for J := 0 to AModule.ModuleVars.Count - 1 do
        AddScopeVar(TASTVarDecl(AModule.ModuleVars[J]).Name, TASTVarDecl(AModule.ModuleVars[J]).TypeName);
      for J := 0 to Func.Params.Count - 1 do
        AddScopeVar(TASTParam(Func.Params[J]).Name, TASTParam(Func.Params[J]).TypeName);
      for J := 0 to Func.LocalVars.Count - 1 do
        AddScopeVar(TASTVarDecl(Func.LocalVars[J]).Name, TASTVarDecl(Func.LocalVars[J]).TypeName);
      CheckStmtListForPtrStyle(Func.Body, ModuleAllowPtr or HasPtrAllow(Func.LintAllows));
    end;

    // 5. Inspect ProgramBlock
    if Assigned(AModule.ProgramBlock) then
    begin
      BodyIdents.Clear;
      BodyIdents.Sorted := True;
      CollectIdentifiersInNodeList(AModule.ProgramBlock.Body, BodyIdents);

      for J := 0 to AModule.ProgramBlock.LocalVars.Count - 1 do
      begin
        VarNode := TASTVarDecl(AModule.ProgramBlock.LocalVars[J]);
        if (Length(VarNode.Name) > 0) and (VarNode.Name[1] <> '_') then
        begin
          if BodyIdents.IndexOf(VarNode.Name) < 0 then
            AddIssue(Result, 'unused-variable', 'L001',
              Format('Global variable "%s" is never used in main program block. (Hint: prefix with "_" if intentional).', [VarNode.Name]),
              FilePath, VarNode.Line, VarNode.Col, lsWarning);
        end;
      end;

      AllowMixedLog := ModuleAllowMixedLog;
      CheckStmtListForDeadCode(AModule.ProgramBlock.Body);

      ScopeVarNames.Clear;
      ScopeVarTypes.Clear;
      for J := 0 to AModule.ModuleVars.Count - 1 do
        AddScopeVar(TASTVarDecl(AModule.ModuleVars[J]).Name, TASTVarDecl(AModule.ModuleVars[J]).TypeName);
      for J := 0 to AModule.ProgramBlock.LocalVars.Count - 1 do
        AddScopeVar(TASTVarDecl(AModule.ProgramBlock.LocalVars[J]).Name, TASTVarDecl(AModule.ProgramBlock.LocalVars[J]).TypeName);
      CheckStmtListForPtrStyle(AModule.ProgramBlock.Body, ModuleAllowPtr);
    end;

    // 5b. Inspect impl methods for L003/L005/L008
    for I := 0 to AModule.Impls.Count - 1 do
    begin
      ImplNode := TASTImplDecl(AModule.Impls[I]);
      for J := 0 to ImplNode.Methods.Count - 1 do
      begin
        Func := TASTFunction(ImplNode.Methods[J]);
        AllowMixedLog := ModuleAllowMixedLog or HasMixedLogicalAllow(Func.LintAllows);
        CheckStmtListForDeadCode(Func.Body);
        AllowMixedLog := ModuleAllowMixedLog;
      end;
    end;

    // If Fix flag was requested, apply safe fixes (ptr style first so line numbers remain exact)
    if Fix then
    begin
      Result.FixedCount := FixPtrFromAddrStyle(FilePath, Result.Issues);
      if UnusedImports.Count > 0 then
        Inc(Result.FixedCount, FixUnusedImports(FilePath, UnusedImports));
    end;

  finally
    ScopeVarNames.Free;
    ScopeVarTypes.Free;
    AllModuleIdents.Free;
    BodyIdents.Free;
    UnusedImports.Free;
  end;
end;

class function TDelSafeLinter.LintSource(const Source, FileName: string; Fix: Boolean): TLintResult;
begin
  Result := LintSource(Source, FileName, Fix, DefaultOptions);
end;

class function TDelSafeLinter.LintSource(const Source, FileName: string; Fix: Boolean; const Options: TLintOptions): TLintResult;
var
  Lexer: TDelSafeLexer;
  Parser: TDelSafeParser;
  AModule: TASTModule;
begin
  Lexer := TDelSafeLexer.Create(Source);
  try
    Parser := TDelSafeParser.Create(Lexer);
    try
      AModule := Parser.ParseModule;
      try
        Result := LintModule(FileName, AModule, Fix, Options);
      finally
        AModule.Free;
      end;
    finally
      Parser.Free;
    end;
  finally
    Lexer.Free;
  end;
end;

class function TDelSafeLinter.LintFile(const FilePath: string; Fix: Boolean): TLintResult;
begin
  Result := LintFile(FilePath, Fix, DefaultOptions);
end;

class function TDelSafeLinter.LintFile(const FilePath: string; Fix: Boolean; const Options: TLintOptions): TLintResult;
var
  Src: string;
  Lines: TStringList;
begin
  if not FileExists(FilePath) then
  begin
    Result.FileName := FilePath;
    Result.IssueCount := 0;
    Result.HasErrors := True;
    Result.HasWarnings := False;
    Result.FixedCount := 0;
    SetLength(Result.Issues, 0);
    AddIssue(Result, 'file-not-found', 'E0001', 'Source file not found: ' + FilePath, FilePath, 1, 1, lsError);
    Exit;
  end;

  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(FilePath);
    Src := Lines.Text;
  finally
    Lines.Free;
  end;

  Result := LintSource(Src, FilePath, Fix, Options);
end;

class procedure TDelSafeLinter.LintDirectory(const DirPath: string; Fix: Boolean;
  var TotalFiles, CleanFiles, IssueFiles, TotalIssues, TotalFixed: Integer;
  var Results: TLintArrayResult);
begin
  LintDirectory(DirPath, Fix, DefaultOptions, TotalFiles, CleanFiles, IssueFiles, TotalIssues, TotalFixed, Results);
end;

class procedure TDelSafeLinter.LintDirectory(const DirPath: string; Fix: Boolean; const Options: TLintOptions;
  var TotalFiles, CleanFiles, IssueFiles, TotalIssues, TotalFixed: Integer;
  var Results: TLintArrayResult);
var
  Rec: TSearchRec;
  CleanDir, FullPath: string;
  CurRes: TLintResult;
  Idx: Integer;
begin
  CleanDir := ExcludeTrailingPathDelimiter(DirPath);
  if FindFirst(CleanDir + PathDelim + '*.dels', faAnyFile, Rec) = 0 then
  begin
    repeat
      if (Rec.Attr and faDirectory) = 0 then
      begin
        FullPath := CleanDir + PathDelim + Rec.Name;
        Inc(TotalFiles);
        CurRes := LintFile(FullPath, Fix, Options);
        Inc(TotalIssues, CurRes.IssueCount);
        Inc(TotalFixed, CurRes.FixedCount);

        if CurRes.IssueCount = 0 then
          Inc(CleanFiles)
        else
          Inc(IssueFiles);

        Idx := Length(Results);
        SetLength(Results, Idx + 1);
        Results[Idx] := CurRes;
      end;
    until FindNext(Rec) <> 0;
    FindClose(Rec);
  end;

  // Recurse into subdirectories (skipping build/generated/VCS folders)
  if FindFirst(CleanDir + PathDelim + '*', faDirectory, Rec) = 0 then
  begin
    repeat
      if ((Rec.Attr and faDirectory) <> 0) and (Rec.Name <> '.') and (Rec.Name <> '..') and
         (not SameText(Rec.Name, '.git')) and (not SameText(Rec.Name, '.delsafe')) and
         (not SameText(Rec.Name, 'build')) and (not SameText(Rec.Name, 'bin')) and
         (not SameText(Rec.Name, 'generated')) and (not SameText(Rec.Name, 'generated_c')) and
         (not SameText(Rec.Name, 'node_modules')) then
      begin
        LintDirectory(CleanDir + PathDelim + Rec.Name, Fix, Options,
          TotalFiles, CleanFiles, IssueFiles, TotalIssues, TotalFixed, Results);
      end;
    until FindNext(Rec) <> 0;
    FindClose(Rec);
  end;
end;

class function TDelSafeLinter.FormatIssue(const Issue: TLintIssue): string;
var
  SevStr: string;
begin
  case Issue.Severity of
    lsHint:    SevStr := '[HINT]';
    lsWarning: SevStr := '[WARN]';
    lsError:   SevStr := '[ERROR]';
  end;

  Result := Format('  %s %s:%d:%d (%s - %s)' + LineEnding + '         %s',
    [SevStr, Issue.FileName, Issue.Line, Issue.Col, Issue.RuleCode, Issue.RuleId, Issue.Message]);
end;

class function TDelSafeLinter.FormatJSON(const Results: array of TLintResult): string;
var
  I, J: Integer;
  Issue: TLintIssue;
  First: Boolean;
  SevName: string;
begin
  Result := '{' + LineEnding;
  Result := Result + '  "version": "1.0",' + LineEnding;
  Result := Result + '  "issues": [' + LineEnding;
  First := True;

  for I := 0 to High(Results) do
  begin
    for J := 0 to Results[I].IssueCount - 1 do
    begin
      Issue := Results[I].Issues[J];
      if not First then
        Result := Result + ',' + LineEnding;
      First := False;

      case Issue.Severity of
        lsHint:    SevName := 'hint';
        lsWarning: SevName := 'warning';
        lsError:   SevName := 'error';
      end;

      Result := Result + '    {' + LineEnding;
      Result := Result + Format('      "file": "%s",', [StringReplace(Issue.FileName, '\', '\\', [rfReplaceAll])]) + LineEnding;
      Result := Result + Format('      "line": %d,', [Issue.Line]) + LineEnding;
      Result := Result + Format('      "col": %d,', [Issue.Col]) + LineEnding;
      Result := Result + Format('      "code": "%s",', [Issue.RuleCode]) + LineEnding;
      Result := Result + Format('      "rule": "%s",', [Issue.RuleId]) + LineEnding;
      Result := Result + Format('      "severity": "%s",', [SevName]) + LineEnding;
      Result := Result + Format('      "message": "%s"', [StringReplace(Issue.Message, '"', '\"', [rfReplaceAll])]) + LineEnding;
      Result := Result + '    }';
    end;
  end;

  Result := Result + LineEnding + '  ]' + LineEnding;
  Result := Result + '}';
end;

end.
