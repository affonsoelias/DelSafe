unit uDelSafeLowering;

{$mode objfpc}{$H+}

// =============================================================================
// uDelSafeLowering — Shared Two-Pass AST Lowering
// -----------------------------------------------------------------------------
// Purpose:        Desugars `?` try-propagation, match expressions, `with (...)`,
//                 `for..in`, `defer`, `errdefer`, and auto-Drop calls before
//                 either backend runs so Pascal and C99 share identical semantics.
// Inputs/Outputs: Mutates TASTModule in-place (Pass A expressions -> Pass B LIFO).
// Used by:        delsafec.lpr, uDelSafeEmitterPascal, uDelSafeEmitterC
// Docs:           docs/compiler-guide/03_SEMANTICS_SAFETY.md
// =============================================================================

interface

uses
  SysUtils, Classes,
  uDelSafeAST;

function LowerResolveAliasType(AModule: TASTModule; const AType: string): string;
function LowerFindFunction(AModule: TASTModule; const AName: string): TASTFunction;
function LowerFindDropFunc(AModule: TASTModule; const ATypeName: string): TASTFunction;
function LowerRaiiExprUsesVar(Expr: TASTExpr; const AVarName: string): Boolean;
function LowerIsNonBorrowArgCapture(AModule: TASTModule; Call: TASTCallExpr; ArgIdx: Integer): Boolean;
function LowerIsVarEscapedInStmts(AModule: TASTModule; const AVarName: string; Stmts: TASTNodeList): Boolean;

type
  TReturnErrKind = (rekSuccess, rekError, rekDynamicResult, rekDynamicOption);

  TCleanupFrame = class
  public
    Defers: TFPList;          // Non-owning during accumulation; cloned before splicing, freed on frame pop
    DeferIsErr: array of Boolean;
    DropVarNames: TStringList;
    DropFuncNames: TStringList;
    DropOwnerships: array of TOwnershipKind;
    IsLoopBoundary: Boolean;
    IsTryBoundary: Boolean;
    constructor Create(AIsLoopBoundary: Boolean = False; AIsTryBoundary: Boolean = False);
    destructor Destroy; override;
    procedure AddDefer(AStmt: TASTStmt; AIsErrDefer: Boolean = False);
    procedure AddDrop(const AVarName, AFuncName: string; AOwnership: TOwnershipKind);
    function HasErrDefers: Boolean;
    function HasCleanups(IncludeErrDefers: Boolean = False): Boolean;
  end;

  TDelSafeLowering = class
  private
    FModule: TASTModule;
    FCurrentFunc: TASTFunction;
    FDeclaredVars: TStringList;
    FFrames: TFPList; // TCleanupFrame
    FCounter: Integer;

    function NextSuffix: string;
    procedure AddDeclaredVar(const AName: string);
    function IsVarDeclared(const AName: string): Boolean;
    procedure DeclareTempVar(DestList: TASTNodeList; const AName, AType: string; ALine, ACol: Integer; AInit: TASTExpr = nil);
    function IsSpliceSafeStmtList(Stmts: TASTNodeList): Boolean;
    function MakeSliceViewNodeList(Stmts: TASTNodeList; StartIdx: Integer): TASTNodeList;
    function IsFixed1DOrDynOrSpan(const CollType: string): Boolean;
    function ShouldHoistReturnExpr(Expr: TASTExpr): Boolean;

    function ClassifyReturnExpr(RetExpr: TASTExpr): TReturnErrKind;

    procedure PushFrame(IsLoop: Boolean = False; IsTry: Boolean = False);
    procedure PopFrame;
    function TopFrame: TCleanupFrame;
    function HasAnyErrDefersTo(BottomFrameIdx: Integer): Boolean;
    function HasAnyCleanupsTo(BottomFrameIdx: Integer; IncludeErrDefers: Boolean = False): Boolean;
    function FindLoopBoundaryFrameIndex: Integer;
    function FindTryBoundaryFrameIndex: Integer;
    procedure SpliceCleanupsRange(OutList: TASTNodeList; InsertAt: Integer; FromFrame, ToFrame: Integer; Line, Col: Integer; ErrMode: TReturnErrKind; const DynRetVar: string; out InsertedCount: Integer);
    procedure RegisterLocalDropIfEligible(VD: TASTVarDecl; RemainingStmts: TASTNodeList);

    procedure LowerExprInPlace(var ExprRef: TASTExpr; PreStmts: TASTNodeList; InNoHoist: Boolean);
    procedure LowerCallArgs(Call: TASTCallExpr; PreStmts: TASTNodeList; InNoHoist: Boolean);
    procedure LowerAssignTargetExpr(Expr: TASTExpr; PreStmts: TASTNodeList);
    procedure LowerForInToIndexed(ForStmt: TASTForStmt; PreStmts: TASTNodeList);
    procedure LowerPassAStmtList(Stmts: TASTNodeList);
    procedure LowerPassBStmtList(Stmts: TASTNodeList; IsLoopBody: Boolean; ExtraLocalVars: TASTNodeList = nil; IsTryBody: Boolean = False);
    procedure LowerFunction(Func: TASTFunction);
    procedure LowerProgramBlock(Prog: TASTProgramBlock);
  public
    constructor Create;
    destructor Destroy; override;
    procedure LowerModule(AModule: TASTModule);
  end;

implementation

function LowerResolveAliasType(AModule: TASTModule; const AType: string): string;
var
  Cur: string;
  Hops, I: Integer;
  Node: TASTNode;
begin
  Cur := Trim(AType);
  Hops := 0;
  while (Hops < 8) and Assigned(AModule) do
  begin
    I := 0;
    while I < AModule.Types.Count do
    begin
      Node := TASTNode(AModule.Types[I]);
      if (Node is TASTTypeAliasDecl) and SameText(TASTTypeAliasDecl(Node).Name, Cur) then
      begin
        Cur := Trim(TASTTypeAliasDecl(Node).TargetType);
        Inc(Hops);
        Break;
      end;
      Inc(I);
    end;
    if I >= AModule.Types.Count then Break;
  end;
  Result := Cur;
end;

function LowerFindFunction(AModule: TASTModule; const AName: string): TASTFunction;
var
  I: Integer;
begin
  Result := nil;
  if not Assigned(AModule) then Exit;
  for I := 0 to AModule.Functions.Count - 1 do
    if SameText(TASTFunction(AModule.Functions[I]).Name, AName) then
      Exit(TASTFunction(AModule.Functions[I]));
end;

function LowerFindDropFunc(AModule: TASTModule; const ATypeName: string): TASTFunction;
var
  BaseT: string;
  Fn: TASTFunction;
begin
  Result := nil;
  BaseT := LowerResolveAliasType(AModule, ATypeName);
  if BaseT = '' then Exit;
  Fn := LowerFindFunction(AModule, BaseT + '_Drop');
  if Assigned(Fn) and (not Fn.IsExtern) and (Fn.GenericParams.Count = 0) and
     (Fn.GenericParam = '') and (Fn.Params.Count = 1) then
    Result := Fn;
end;

function LowerRaiiExprUsesVar(Expr: TASTExpr; const AVarName: string): Boolean;
var
  I: Integer;
  C: TASTCallExpr;
begin
  Result := False;
  if not Assigned(Expr) then Exit;
  if Expr is TASTIdentifierExpr then
    Exit(SameText(TASTIdentifierExpr(Expr).Name, AVarName));
  if Expr is TASTUnaryExpr then
    Exit(LowerRaiiExprUsesVar(TASTUnaryExpr(Expr).Expr, AVarName));
  if Expr is TASTCastExpr then
    Exit(LowerRaiiExprUsesVar(TASTCastExpr(Expr).Expr, AVarName));
  if Expr is TASTBinaryExpr then
    Exit(LowerRaiiExprUsesVar(TASTBinaryExpr(Expr).Left, AVarName) or
         LowerRaiiExprUsesVar(TASTBinaryExpr(Expr).Right, AVarName));
  if Expr is TASTMemberAccessExpr then
    Exit(LowerRaiiExprUsesVar(TASTMemberAccessExpr(Expr).Target, AVarName));
  if Expr is TASTIndexExpr then
  begin
    if LowerRaiiExprUsesVar(TASTIndexExpr(Expr).Target, AVarName) then Exit(True);
    for I := 0 to TASTIndexExpr(Expr).Indices.Count - 1 do
      if LowerRaiiExprUsesVar(TASTExpr(TASTIndexExpr(Expr).Indices[I]), AVarName) then Exit(True);
  end;
  if Expr is TASTAwaitExpr then
    Exit(LowerRaiiExprUsesVar(TASTAwaitExpr(Expr).Expr, AVarName));
  if Expr is TASTSpawnExpr then
    Exit(LowerRaiiExprUsesVar(TASTSpawnExpr(Expr).CallExpr, AVarName));
  if Expr is TASTCallExpr then
  begin
    C := TASTCallExpr(Expr);
    if Assigned(C.CalleeExpr) and LowerRaiiExprUsesVar(C.CalleeExpr, AVarName) then Exit(True);
    for I := 0 to C.Args.Count - 1 do
      if LowerRaiiExprUsesVar(TASTCallArg(C.Args[I]).Expr, AVarName) then Exit(True);
  end;
  if Expr is TASTTupleLiteralExpr then
  begin
    for I := 0 to TASTTupleLiteralExpr(Expr).Elements.Count - 1 do
      if LowerRaiiExprUsesVar(TASTExpr(TASTTupleLiteralExpr(Expr).Elements[I]), AVarName) then Exit(True);
  end;
  if Expr is TASTRecordWithExpr then
  begin
    if LowerRaiiExprUsesVar(TASTRecordWithExpr(Expr).BaseExpr, AVarName) then Exit(True);
    for I := 0 to TASTRecordWithExpr(Expr).FieldExprs.Count - 1 do
      if LowerRaiiExprUsesVar(TASTExpr(TASTRecordWithExpr(Expr).FieldExprs[I]), AVarName) then Exit(True);
  end;
  if Expr is TASTLambdaExpr then
  begin
    for I := 0 to TASTLambdaExpr(Expr).CaptureNames.Count - 1 do
      if SameText(TASTLambdaExpr(Expr).CaptureNames[I], AVarName) then Exit(True);
    if LowerRaiiExprUsesVar(TASTLambdaExpr(Expr).BodyExpr, AVarName) then Exit(True);
  end;
  if Expr is TASTSetLiteralExpr then
  begin
    for I := 0 to TASTSetLiteralExpr(Expr).Elements.Count - 1 do
      if LowerRaiiExprUsesVar(TASTExpr(TASTSetLiteralExpr(Expr).Elements[I]), AVarName) then Exit(True);
  end;
  if Expr is TASTMapLiteralExpr then
  begin
    for I := 0 to TASTMapLiteralExpr(Expr).Keys.Count - 1 do
      if LowerRaiiExprUsesVar(TASTExpr(TASTMapLiteralExpr(Expr).Keys[I]), AVarName) or
         LowerRaiiExprUsesVar(TASTExpr(TASTMapLiteralExpr(Expr).Values[I]), AVarName) then Exit(True);
  end;
  if Expr is TASTIfExpr then
    Exit(LowerRaiiExprUsesVar(TASTIfExpr(Expr).Condition, AVarName) or
         LowerRaiiExprUsesVar(TASTIfExpr(Expr).ThenExpr, AVarName) or
         LowerRaiiExprUsesVar(TASTIfExpr(Expr).ElseExpr, AVarName));
  if Expr is TASTMatchExpr then
  begin
    if LowerRaiiExprUsesVar(TASTMatchExpr(Expr).Expr, AVarName) then Exit(True);
    for I := 0 to TASTMatchExpr(Expr).Cases.Count - 1 do
      if LowerRaiiExprUsesVar(TASTMatchCase(TASTMatchExpr(Expr).Cases[I]).ValueExpr, AVarName) then Exit(True);
  end;
end;

function LowerIsNonBorrowArgCapture(AModule: TASTModule; Call: TASTCallExpr; ArgIdx: Integer): Boolean;
var
  Fn: TASTFunction;
begin
  if Call.IsPascalMethodCall or Call.IsPascalClassCall then
    Exit(False);
  if SameText(Call.Callee, 'PrintLn') or SameText(Call.Callee, 'Print') or
     SameText(Call.Callee, 'WriteLn') or SameText(Call.Callee, 'Assert') or
     SameText(Call.Callee, 'Length') or SameText(Call.Callee, 'Count') or
     SameText(Call.Callee, 'Contains') or
     SameText(Call.Callee, 'High') or SameText(Call.Callee, 'Low') or SameText(Call.Callee, 'Pop') or
     SameText(Call.Callee, 'Clear') or SameText(Call.Callee, 'Remove') or SameText(Call.Callee, 'Delete') or
     SameText(Call.Callee, 'Slice') or SameText(Call.Callee, 'SetLength') or SameText(Call.Callee, 'Free') or
     SameText(Call.Callee, 'Dispose') or SameText(Call.Callee, 'Addr') or
     SameText(Call.Callee, 'Split') or SameText(Call.Callee, 'Join') or SameText(Call.Callee, 'PadLeft') or
     SameText(Call.Callee, 'PadRight') or SameText(Call.Callee, 'RepeatStr') or SameText(Call.Callee, 'StrToFloat') or
     SameText(Call.Callee, 'TryStrToInt') or SameText(Call.Callee, 'TryStrToFloat') or SameText(Call.Callee, 'GetEnv') or
     SameText(Call.Callee, 'SetEnv') or SameText(Call.Callee, 'HasEnv') or SameText(Call.Callee, 'UnsetEnv') or
     SameText(Call.Callee, 'GetCwd') or SameText(Call.Callee, 'SetCwd') or SameText(Call.Callee, 'GetTempDir') or
     SameText(Call.Callee, 'ListDir') or SameText(Call.Callee, 'CopyFile') or
     SameText(Call.Callee, 'RenameFile') then
    Exit(False);
  if SameText(Call.Callee, 'Push') then
    Exit(ArgIdx = 1);
  if SameText(Call.Callee, 'Insert') then
    Exit(ArgIdx = 2);
  if SameText(Call.Callee, 'Some') or SameText(Call.Callee, 'Ok') or SameText(Call.Callee, 'Err') or
     SameText(Call.Callee, 'Box') then
    Exit(True);
  Fn := LowerFindFunction(AModule, Call.Callee);
  if Assigned(Fn) and (ArgIdx < Fn.Params.Count) then
    Exit(not (TASTParam(Fn.Params[ArgIdx]).Ownership in [owBorrow, owMutBorrow, owOut]));
  Result := True;
end;

function LowerIsVarEscapedInStmts(AModule: TASTModule; const AVarName: string; Stmts: TASTNodeList): Boolean;
  function ExprCapturesDirectVar(Expr: TASTExpr): Boolean;
  var
    I: Integer;
  begin
    Result := False;
    if not Assigned(Expr) then Exit;
    if Expr is TASTIdentifierExpr then
      Exit(SameText(TASTIdentifierExpr(Expr).Name, AVarName));
    if Expr is TASTIfExpr then
      Exit(ExprCapturesDirectVar(TASTIfExpr(Expr).ThenExpr) or
           ExprCapturesDirectVar(TASTIfExpr(Expr).ElseExpr));
    if Expr is TASTMatchExpr then
      for I := 0 to TASTMatchExpr(Expr).Cases.Count - 1 do
        if ExprCapturesDirectVar(TASTMatchCase(TASTMatchExpr(Expr).Cases[I]).ValueExpr) then Exit(True);
  end;

  function CheckExprEscape(Expr: TASTExpr): Boolean;
  var
    I: Integer;
    C: TASTCallExpr;
    U: TASTUnaryExpr;
    Arg: TASTCallArg;
  begin
    Result := False;
    if not Assigned(Expr) then Exit;
    if Expr is TASTUnaryExpr then
    begin
      U := TASTUnaryExpr(Expr);
      if (U.Op = '@') and LowerRaiiExprUsesVar(U.Expr, AVarName) then Exit(True);
      Exit(CheckExprEscape(U.Expr));
    end;
    if Expr is TASTCastExpr then
      Exit(CheckExprEscape(TASTCastExpr(Expr).Expr));
    if Expr is TASTBinaryExpr then
      Exit(CheckExprEscape(TASTBinaryExpr(Expr).Left) or CheckExprEscape(TASTBinaryExpr(Expr).Right));
    if Expr is TASTMemberAccessExpr then
      Exit(CheckExprEscape(TASTMemberAccessExpr(Expr).Target));
    if Expr is TASTIndexExpr then
    begin
      if CheckExprEscape(TASTIndexExpr(Expr).Target) then Exit(True);
      for I := 0 to TASTIndexExpr(Expr).Indices.Count - 1 do
        if CheckExprEscape(TASTExpr(TASTIndexExpr(Expr).Indices[I])) then Exit(True);
    end;
    if Expr is TASTCallExpr then
    begin
      C := TASTCallExpr(Expr);
      for I := 0 to C.Args.Count - 1 do
      begin
        Arg := TASTCallArg(C.Args[I]);
        if (Arg.Ownership = owTake) and ExprCapturesDirectVar(Arg.Expr) then Exit(True);
        if (Arg.Expr is TASTIdentifierExpr) and SameText(TASTIdentifierExpr(Arg.Expr).Name, AVarName) then
        begin
          if LowerIsNonBorrowArgCapture(AModule, C, I) then Exit(True);
        end
        else if CheckExprEscape(Arg.Expr) then
          Exit(True);
      end;
    end;
    if Expr is TASTSetLiteralExpr then
    begin
      for I := 0 to TASTSetLiteralExpr(Expr).Elements.Count - 1 do
        if ExprCapturesDirectVar(TASTExpr(TASTSetLiteralExpr(Expr).Elements[I])) or
           CheckExprEscape(TASTExpr(TASTSetLiteralExpr(Expr).Elements[I])) then Exit(True);
    end;
    if Expr is TASTMapLiteralExpr then
    begin
      for I := 0 to TASTMapLiteralExpr(Expr).Keys.Count - 1 do
        if ExprCapturesDirectVar(TASTExpr(TASTMapLiteralExpr(Expr).Keys[I])) or
           ExprCapturesDirectVar(TASTExpr(TASTMapLiteralExpr(Expr).Values[I])) or
           CheckExprEscape(TASTExpr(TASTMapLiteralExpr(Expr).Keys[I])) or
           CheckExprEscape(TASTExpr(TASTMapLiteralExpr(Expr).Values[I])) then Exit(True);
    end;
    if Expr is TASTIfExpr then
      Exit(CheckExprEscape(TASTIfExpr(Expr).Condition) or
           CheckExprEscape(TASTIfExpr(Expr).ThenExpr) or
           CheckExprEscape(TASTIfExpr(Expr).ElseExpr));
    if Expr is TASTMatchExpr then
    begin
      if CheckExprEscape(TASTMatchExpr(Expr).Expr) then Exit(True);
      for I := 0 to TASTMatchExpr(Expr).Cases.Count - 1 do
        if CheckExprEscape(TASTMatchCase(TASTMatchExpr(Expr).Cases[I]).ValueExpr) then Exit(True);
    end;
  end;
var
  I, J: Integer;
  S: TASTStmt;
  VD: TASTVarDecl;
begin
  Result := False;
  if not Assigned(Stmts) then Exit;
  for I := 0 to Stmts.Count - 1 do
  begin
    S := TASTStmt(Stmts[I]);
    if S is TASTReturnStmt then
    begin
      if ExprCapturesDirectVar(TASTReturnStmt(S).Expr) or CheckExprEscape(TASTReturnStmt(S).Expr) then Exit(True);
    end
    else if S is TASTVarDeclStmt then
    begin
      for J := 0 to TASTVarDeclStmt(S).Decls.Count - 1 do
      begin
        VD := TASTVarDecl(TASTVarDeclStmt(S).Decls[J]);
        if Assigned(VD.InitialExpr) and
           (ExprCapturesDirectVar(VD.InitialExpr) or CheckExprEscape(VD.InitialExpr)) then Exit(True);
      end;
    end
    else if S is TASTAssignStmt then
    begin
      if not ((TASTAssignStmt(S).Target is TASTIdentifierExpr) and
              SameText(TASTIdentifierExpr(TASTAssignStmt(S).Target).Name, AVarName)) then
      begin
        if ExprCapturesDirectVar(TASTAssignStmt(S).Expr) or CheckExprEscape(TASTAssignStmt(S).Expr) then Exit(True);
      end
      else if CheckExprEscape(TASTAssignStmt(S).Expr) then
        Exit(True);
    end
    else if S is TASTCallStmt then
    begin
      if CheckExprEscape(TASTCallStmt(S).CallExpr) then Exit(True);
    end
    else if S is TASTIfStmt then
    begin
      if CheckExprEscape(TASTIfStmt(S).Condition) or
         LowerIsVarEscapedInStmts(AModule, AVarName, TASTIfStmt(S).ThenBranch) or
         LowerIsVarEscapedInStmts(AModule, AVarName, TASTIfStmt(S).ElseBranch) then Exit(True);
    end
    else if S is TASTWhileStmt then
    begin
      if CheckExprEscape(TASTWhileStmt(S).Condition) or
         LowerIsVarEscapedInStmts(AModule, AVarName, TASTWhileStmt(S).Body) then Exit(True);
    end
    else if S is TASTForStmt then
    begin
      if CheckExprEscape(TASTForStmt(S).CollectionExpr) or
         LowerIsVarEscapedInStmts(AModule, AVarName, TASTForStmt(S).Body) then Exit(True);
    end
    else if S is TASTRepeatStmt then
    begin
      if LowerIsVarEscapedInStmts(AModule, AVarName, TASTRepeatStmt(S).Body) or
         CheckExprEscape(TASTRepeatStmt(S).Condition) then Exit(True);
    end
    else if S is TASTUnsafeStmt then
    begin
      if LowerIsVarEscapedInStmts(AModule, AVarName, TASTUnsafeStmt(S).Body) then Exit(True);
    end
    else if S is TASTTryStmt then
    begin
      if LowerIsVarEscapedInStmts(AModule, AVarName, TASTTryStmt(S).TryBody) or
         LowerIsVarEscapedInStmts(AModule, AVarName, TASTTryStmt(S).ExceptBody) then Exit(True);
    end
    else if S is TASTMatchStmt then
    begin
      if CheckExprEscape(TASTMatchStmt(S).Expr) then Exit(True);
      for J := 0 to TASTMatchStmt(S).Cases.Count - 1 do
        if LowerIsVarEscapedInStmts(AModule, AVarName, TASTMatchCase(TASTMatchStmt(S).Cases[J]).Body) then Exit(True);
    end;
  end;
end;

{ TCleanupFrame }

constructor TCleanupFrame.Create(AIsLoopBoundary: Boolean; AIsTryBoundary: Boolean);
begin
  inherited Create;
  Defers := TFPList.Create;
  SetLength(DeferIsErr, 0);
  DropVarNames := TStringList.Create;
  DropFuncNames := TStringList.Create;
  SetLength(DropOwnerships, 0);
  IsLoopBoundary := AIsLoopBoundary;
  IsTryBoundary := AIsTryBoundary;
end;

destructor TCleanupFrame.Destroy;
var
  I: Integer;
begin
  for I := 0 to Defers.Count - 1 do
    TObject(Defers[I]).Free;
  Defers.Free;
  SetLength(DeferIsErr, 0);
  DropVarNames.Free;
  DropFuncNames.Free;
  SetLength(DropOwnerships, 0);
  inherited Destroy;
end;

procedure TCleanupFrame.AddDefer(AStmt: TASTStmt; AIsErrDefer: Boolean);
var
  N: Integer;
begin
  if Assigned(AStmt) then
  begin
    Defers.Add(AStmt);
    N := Length(DeferIsErr);
    SetLength(DeferIsErr, N + 1);
    DeferIsErr[N] := AIsErrDefer;
  end;
end;

procedure TCleanupFrame.AddDrop(const AVarName, AFuncName: string; AOwnership: TOwnershipKind);
var
  N: Integer;
begin
  DropVarNames.Add(AVarName);
  DropFuncNames.Add(AFuncName);
  N := Length(DropOwnerships);
  SetLength(DropOwnerships, N + 1);
  DropOwnerships[N] := AOwnership;
end;

function TCleanupFrame.HasErrDefers: Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(DeferIsErr) do
    if DeferIsErr[I] then
      Exit(True);
end;

function TCleanupFrame.HasCleanups(IncludeErrDefers: Boolean): Boolean;
var
  I: Integer;
begin
  if DropVarNames.Count > 0 then Exit(True);
  if IncludeErrDefers then Exit(Defers.Count > 0);
  for I := 0 to High(DeferIsErr) do
    if not DeferIsErr[I] then
      Exit(True);
  Result := False;
end;

{ TDelSafeLowering }

constructor TDelSafeLowering.Create;
begin
  inherited Create;
  FModule := nil;
  FCurrentFunc := nil;
  FDeclaredVars := TStringList.Create;
  FFrames := TFPList.Create;
  FCounter := 0;
end;

destructor TDelSafeLowering.Destroy;
begin
  while FFrames.Count > 0 do
    PopFrame;
  FFrames.Free;
  FDeclaredVars.Free;
  inherited Destroy;
end;

function TDelSafeLowering.NextSuffix: string;
begin
  Inc(FCounter);
  Result := IntToStr(FCounter);
end;

procedure TDelSafeLowering.AddDeclaredVar(const AName: string);
begin
  if (AName <> '') and (FDeclaredVars.IndexOf(AName) < 0) then
    FDeclaredVars.Add(AName);
end;

function TDelSafeLowering.IsVarDeclared(const AName: string): Boolean;
begin
  Result := FDeclaredVars.IndexOf(AName) >= 0;
end;

procedure TDelSafeLowering.DeclareTempVar(DestList: TASTNodeList; const AName, AType: string;
  ALine, ACol: Integer; AInit: TASTExpr);
var
  Decl: TASTVarDecl;
  Stmt: TASTVarDeclStmt;
begin
  Decl := TASTVarDecl.Create(ALine, ACol, AName, AType, AInit, True);
  Decl.HasExplicitType := True;
  Decl.SkipAutoDrop := True;
  Stmt := TASTVarDeclStmt.Create(ALine, ACol);
  Stmt.Decls.Add(Decl);
  DestList.Add(Stmt);
  AddDeclaredVar(AName);
end;

function TDelSafeLowering.IsSpliceSafeStmtList(Stmts: TASTNodeList): Boolean;
begin
  Result := Assigned(Stmts);
end;

function TDelSafeLowering.MakeSliceViewNodeList(Stmts: TASTNodeList; StartIdx: Integer): TASTNodeList;
var
  I: Integer;
begin
  Result := TASTNodeList.Create;
  if not Assigned(Stmts) then Exit;
  for I := StartIdx to Stmts.Count - 1 do
    Result.Add(Stmts[I]);
end;

function TDelSafeLowering.IsFixed1DOrDynOrSpan(const CollType: string): Boolean;
var
  Resolved: string;
  I: Integer;
  Node: TASTNode;
begin
  Resolved := LowerResolveAliasType(FModule, CollType);
  if Resolved = '' then Exit(False);
  if (Pos('Span<', Resolved) = 1) or (Pos('ReadOnlySpan<', Resolved) = 1) then Exit(True);
  if Pos('array of ', Resolved) = 1 then Exit(True);
  if (Pos('array[', Resolved) = 1) and (Pos(',', Resolved) = 0) then Exit(True);
  if Assigned(FModule) then
  begin
    for I := 0 to FModule.Types.Count - 1 do
    begin
      Node := TASTNode(FModule.Types[I]);
      if (Node is TASTArrayDecl) and SameText(TASTArrayDecl(Node).Name, Resolved) then
        Exit(TASTArrayDecl(Node).Dims.Count = 1);
    end;
  end;
  Result := False;
end;

function TDelSafeLowering.ShouldHoistReturnExpr(Expr: TASTExpr): Boolean;
begin
  if not Assigned(Expr) then Exit(False);
  if Expr is TASTLiteralExpr then Exit(False);
  Result := True;
end;

function TDelSafeLowering.ClassifyReturnExpr(RetExpr: TASTExpr): TReturnErrKind;
var
  ResolvedRet: string;
begin
  Result := rekSuccess;
  if (not Assigned(FCurrentFunc)) or FCurrentFunc.IsProcedure or
     (FCurrentFunc.ReturnType = '') or SameText(FCurrentFunc.ReturnType, 'Void') then
    Exit;
  if RetExpr is TASTCallExpr then
  begin
    if SameText(TASTCallExpr(RetExpr).Callee, 'Err') then Exit(rekError);
    if SameText(TASTCallExpr(RetExpr).Callee, 'Ok') or SameText(TASTCallExpr(RetExpr).Callee, 'Some') then
      Exit(rekSuccess);
  end;
  if RetExpr is TASTIdentifierExpr then
  begin
    if SameText(TASTIdentifierExpr(RetExpr).Name, 'None') or
       SameText(TASTIdentifierExpr(RetExpr).Name, '__ValueNone') then
      Exit(rekError);
  end;
  ResolvedRet := LowerResolveAliasType(FModule, FCurrentFunc.ReturnType);
  if Pos('Result<', ResolvedRet) = 1 then
    Exit(rekDynamicResult);
  if Pos('Option<', ResolvedRet) = 1 then
    Exit(rekDynamicOption);
end;

procedure TDelSafeLowering.PushFrame(IsLoop: Boolean; IsTry: Boolean);
begin
  FFrames.Add(TCleanupFrame.Create(IsLoop, IsTry));
end;

procedure TDelSafeLowering.PopFrame;
var
  Frame: TCleanupFrame;
begin
  if FFrames.Count = 0 then Exit;
  Frame := TCleanupFrame(FFrames[FFrames.Count - 1]);
  FFrames.Delete(FFrames.Count - 1);
  Frame.Free;
end;

function TDelSafeLowering.TopFrame: TCleanupFrame;
begin
  if FFrames.Count > 0 then
    Result := TCleanupFrame(FFrames[FFrames.Count - 1])
  else
    Result := nil;
end;

function TDelSafeLowering.HasAnyErrDefersTo(BottomFrameIdx: Integer): Boolean;
var
  I: Integer;
begin
  Result := False;
  if BottomFrameIdx < 0 then BottomFrameIdx := 0;
  for I := FFrames.Count - 1 downto BottomFrameIdx do
    if TCleanupFrame(FFrames[I]).HasErrDefers then
      Exit(True);
end;

function TDelSafeLowering.HasAnyCleanupsTo(BottomFrameIdx: Integer; IncludeErrDefers: Boolean): Boolean;
var
  I: Integer;
begin
  Result := False;
  if BottomFrameIdx < 0 then BottomFrameIdx := 0;
  for I := FFrames.Count - 1 downto BottomFrameIdx do
    if TCleanupFrame(FFrames[I]).HasCleanups(IncludeErrDefers) then
      Exit(True);
end;

function TDelSafeLowering.FindLoopBoundaryFrameIndex: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := FFrames.Count - 1 downto 0 do
    if TCleanupFrame(FFrames[I]).IsLoopBoundary then
      Exit(I);
end;

function TDelSafeLowering.FindTryBoundaryFrameIndex: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := FFrames.Count - 1 downto 0 do
    if TCleanupFrame(FFrames[I]).IsTryBoundary then
      Exit(I);
end;

procedure TDelSafeLowering.SpliceCleanupsRange(OutList: TASTNodeList; InsertAt: Integer;
  FromFrame, ToFrame: Integer; Line, Col: Integer; ErrMode: TReturnErrKind; const DynRetVar: string;
  out InsertedCount: Integer);
var
  FIdx, I, CurPos: Integer;
  Frame: TCleanupFrame;
  ClonedStmt: TASTStmt;
  CallExpr: TASTCallExpr;
  IfStmt: TASTIfStmt;
  RetIdExpr: TASTIdentifierExpr;
  CheckMember: string;
begin
  InsertedCount := 0;
  CurPos := InsertAt;
  if FromFrame < 0 then FromFrame := 0;
  if ToFrame < FromFrame then Exit;
  for FIdx := ToFrame downto FromFrame do
  begin
    Frame := TCleanupFrame(FFrames[FIdx]);
    for I := Frame.Defers.Count - 1 downto 0 do
    begin
      if Frame.DeferIsErr[I] then
      begin
        if ErrMode = rekSuccess then
          Continue;
        ClonedStmt := TASTStmt(CloneASTNode(TASTStmt(Frame.Defers[I])));
        if Assigned(ClonedStmt) then
        begin
          if (ErrMode = rekDynamicResult) or (ErrMode = rekDynamicOption) then
          begin
            if ErrMode = rekDynamicResult then CheckMember := 'is_err' else CheckMember := 'is_none';
            RetIdExpr := TASTIdentifierExpr.Create(Line, Col, DynRetVar);
            if Assigned(FCurrentFunc) then
              RetIdExpr.ResolvedMonadType := FCurrentFunc.ReturnType;
            IfStmt := TASTIfStmt.Create(Line, Col,
              TASTMemberAccessExpr.Create(Line, Col, RetIdExpr, CheckMember));
            IfStmt.ThenBranch.Add(ClonedStmt);
            OutList.Insert(CurPos, IfStmt);
          end
          else
            OutList.Insert(CurPos, ClonedStmt);
          Inc(CurPos);
          Inc(InsertedCount);
        end;
      end
      else
      begin
        ClonedStmt := TASTStmt(CloneASTNode(TASTStmt(Frame.Defers[I])));
        if Assigned(ClonedStmt) then
        begin
          OutList.Insert(CurPos, ClonedStmt);
          Inc(CurPos);
          Inc(InsertedCount);
        end;
      end;
    end;
    for I := Frame.DropVarNames.Count - 1 downto 0 do
    begin
      CallExpr := TASTCallExpr.Create(Line, Col, Frame.DropFuncNames[I]);
      CallExpr.Args.Add(TASTCallArg.Create(Line, Col, Frame.DropOwnerships[I],
        TASTIdentifierExpr.Create(Line, Col, Frame.DropVarNames[I])));
      OutList.Insert(CurPos, TASTCallStmt.Create(Line, Col, CallExpr));
      Inc(CurPos);
      Inc(InsertedCount);
    end;
  end;
end;

procedure TDelSafeLowering.RegisterLocalDropIfEligible(VD: TASTVarDecl; RemainingStmts: TASTNodeList);
var
  DropFn: TASTFunction;
  OwnKind: TOwnershipKind;
begin
  if (not Assigned(VD)) or VD.SkipAutoDrop then Exit;
  if not Assigned(TopFrame) then Exit;
  DropFn := LowerFindDropFunc(FModule, VD.TypeName);
  if not Assigned(DropFn) then Exit;
  if LowerIsVarEscapedInStmts(FModule, VD.Name, RemainingStmts) then Exit;

  VD.SkipAutoDrop := True;
  OwnKind := owNone;
  if DropFn.Params.Count > 0 then
    OwnKind := TASTParam(DropFn.Params[0]).Ownership;
  TopFrame.AddDrop(VD.Name, DropFn.Name, OwnKind);
end;

function LowerIsLValueExpr(E: TASTExpr): Boolean;
begin
  if not Assigned(E) then Exit(False);
  if E is TASTIdentifierExpr then
    Result := (not SameText(TASTIdentifierExpr(E).Name, 'nil')) and
              (not SameText(TASTIdentifierExpr(E).Name, 'None')) and
              (TASTIdentifierExpr(E).Name <> '__ValueNone')
  else if E is TASTMemberAccessExpr then
    Result := LowerIsLValueExpr(TASTMemberAccessExpr(E).Target)
  else if E is TASTIndexExpr then
    Result := LowerIsLValueExpr(TASTIndexExpr(E).Target)
  else if (E is TASTUnaryExpr) and (TASTUnaryExpr(E).Op = '^') then
    Result := True
  else
    Result := False;
end;

procedure TDelSafeLowering.LowerCallArgs(Call: TASTCallExpr; PreStmts: TASTNodeList; InNoHoist: Boolean);
var
  I: Integer;
  Arg: TASTCallArg;
  Fn: TASTFunction;
  Param: TASTParam;
  TmpName: string;
begin
  if not Assigned(Call) then Exit;
  if Assigned(Call.CalleeExpr) then
    LowerExprInPlace(Call.CalleeExpr, PreStmts, InNoHoist);
  Fn := nil;
  if (not Call.IsIndirectCall) and (Call.Callee <> '') then
    Fn := LowerFindFunction(FModule, Call.Callee);
  for I := 0 to Call.Args.Count - 1 do
  begin
    Arg := TASTCallArg(Call.Args[I]);
    LowerExprInPlace(Arg.Expr, PreStmts, InNoHoist);
    if (not InNoHoist) and Assigned(PreStmts) and Assigned(Fn) and (I < Fn.Params.Count) then
    begin
      Param := TASTParam(Fn.Params[I]);
      if (Param.Ownership in [owMutBorrow, owOut]) and (not LowerIsLValueExpr(Arg.Expr)) and
         (Param.TypeName <> '') and (not SameText(Param.TypeName, 'Any')) then
      begin
        TmpName := '__l_muttmp_' + NextSuffix;
        DeclareTempVar(PreStmts, TmpName, Param.TypeName, Arg.Expr.Line, Arg.Expr.Col, Arg.Expr);
        Arg.Expr := TASTIdentifierExpr.Create(Arg.Line, Arg.Col, TmpName);
      end;
    end;
  end;
end;

procedure TDelSafeLowering.LowerAssignTargetExpr(Expr: TASTExpr; PreStmts: TASTNodeList);
var
  Idx: TASTIndexExpr;
  SubExpr: TASTExpr;
  I: Integer;
begin
  if not Assigned(Expr) then Exit;
  if Expr is TASTMemberAccessExpr then
    LowerAssignTargetExpr(TASTMemberAccessExpr(Expr).Target, PreStmts)
  else if Expr is TASTUnaryExpr then
  begin
    if TASTUnaryExpr(Expr).Op = '^' then
      LowerExprInPlace(TASTUnaryExpr(Expr).Expr, PreStmts, False);
  end
  else if Expr is TASTIndexExpr then
  begin
    Idx := TASTIndexExpr(Expr);
    LowerAssignTargetExpr(Idx.Target, PreStmts);
    for I := 0 to Idx.Indices.Count - 1 do
    begin
      SubExpr := TASTExpr(Idx.Indices.ExtractIndex(I));
      LowerExprInPlace(SubExpr, PreStmts, False);
      Idx.Indices.Insert(I, SubExpr);
    end;
  end;
end;

procedure TDelSafeLowering.LowerExprInPlace(var ExprRef: TASTExpr; PreStmts: TASTNodeList; InNoHoist: Boolean);
var
  Un: TASTUnaryExpr;
  Bin: TASTBinaryExpr;
  Idx: TASTIndexExpr;
  SetLit: TASTSetLiteralExpr;
  MapLit: TASTMapLiteralExpr;
  TupLit: TASTTupleLiteralExpr;
  RWExpr: TASTRecordWithExpr;
  IfExpr: TASTIfExpr;
  MatchExpr: TASTMatchExpr;
  Lam: TASTLambdaExpr;
  SavedFunc: TASTFunction;
  CaseNode: TASTMatchCase;
  IfStmt: TASTIfStmt;
  MatchStmt: TASTMatchStmt;
  OkCase, ErrCase, SomeCase, NoneCase: TASTMatchCase;
  ErrCall: TASTCallExpr;
  NoneId: TASTIdentifierExpr;
  SubExpr: TASTExpr;
  TmpName, IdTag, SrcVar, ValVar, BindVar, ErrBind: string;
  I, L, C: Integer;
begin
  if not Assigned(ExprRef) then Exit;

  if ExprRef is TASTUnaryExpr then
  begin
    Un := TASTUnaryExpr(ExprRef);
    LowerExprInPlace(Un.Expr, PreStmts, InNoHoist);
    if (Un.Op = '?') and (not InNoHoist) and Assigned(FCurrentFunc) and
       (not FCurrentFunc.IsAsync) and (not FCurrentFunc.IsProcedure) and
       (Un.ResolvedType <> '') and (Un.ResolvedType <> 'Unknown') and
       (Un.ResolvedType <> 'Void') and (Un.ResolvedType <> 'NilLiteral') and
       (Un.ResolvedType <> 'Option<GenericNone>') and
       ((Pos('Option<', Un.ResolvedMonadType) = 1) or (Pos('Result<', Un.ResolvedMonadType) = 1)) and
       (LowerFindDropFunc(FModule, Un.ResolvedMonadType) = nil) and
       (LowerFindDropFunc(FModule, Un.ResolvedType) = nil) then
    begin
      L := Un.Line;
      C := Un.Col;
      IdTag := NextSuffix;
      SrcVar := '__l_try_src_' + IdTag;
      ValVar := '__l_try_val_' + IdTag;
      BindVar := '__l_try_ok_' + IdTag;
      DeclareTempVar(PreStmts, SrcVar, Un.ResolvedMonadType, L, C, Un.Expr);
      Un.Expr := nil;
      DeclareTempVar(PreStmts, ValVar, Un.ResolvedType, L, C, nil);

      MatchStmt := TASTMatchStmt.Create(L, 10000 + FCounter, TASTIdentifierExpr.Create(L, C, SrcVar));
      if Pos('Option<', Un.ResolvedMonadType) = 1 then
      begin
        SomeCase := TASTMatchCase.Create(L, C, TASTPattern.Create(L, C, 'Some', BindVar, True));
        SomeCase.Body.Add(TASTAssignStmt.Create(L, C,
          TASTIdentifierExpr.Create(L, C, ValVar),
          TASTIdentifierExpr.Create(L, C, BindVar)));
        MatchStmt.Cases.Add(SomeCase);

        NoneId := TASTIdentifierExpr.Create(L, C, '__ValueNone');
        NoneId.ResolvedMonadType := FCurrentFunc.ReturnType;
        NoneCase := TASTMatchCase.Create(L, C, TASTPattern.Create(L, C, 'None', '', False));
        NoneCase.Body.Add(TASTReturnStmt.Create(L, C, NoneId));
        MatchStmt.Cases.Add(NoneCase);
      end
      else
      begin
        ErrBind := '__l_try_err_' + IdTag;
        OkCase := TASTMatchCase.Create(L, C, TASTPattern.Create(L, C, 'Ok', BindVar, True));
        OkCase.Body.Add(TASTAssignStmt.Create(L, C,
          TASTIdentifierExpr.Create(L, C, ValVar),
          TASTIdentifierExpr.Create(L, C, BindVar)));
        MatchStmt.Cases.Add(OkCase);

        ErrCall := TASTCallExpr.Create(L, C, 'Err');
        ErrCall.ResolvedMonadType := FCurrentFunc.ReturnType;
        ErrCall.Args.Add(TASTCallArg.Create(L, C, owNone, TASTIdentifierExpr.Create(L, C, ErrBind)));
        ErrCase := TASTMatchCase.Create(L, C, TASTPattern.Create(L, C, 'Err', ErrBind, True));
        ErrCase.Body.Add(TASTReturnStmt.Create(L, C, ErrCall));
        MatchStmt.Cases.Add(ErrCase);
      end;

      PreStmts.Add(MatchStmt);
      Un.Free;
      ExprRef := TASTIdentifierExpr.Create(L, C, ValVar);
    end;
    Exit;
  end;

  if ExprRef is TASTBinaryExpr then
  begin
    Bin := TASTBinaryExpr(ExprRef);
    LowerExprInPlace(Bin.Left, PreStmts, InNoHoist);
    if SameText(Bin.Op, 'and') or SameText(Bin.Op, 'or') or SameText(Bin.Op, 'implies') then
      LowerExprInPlace(Bin.Right, PreStmts, True)
    else
      LowerExprInPlace(Bin.Right, PreStmts, InNoHoist);
    Exit;
  end;

  if ExprRef is TASTCastExpr then
  begin
    LowerExprInPlace(TASTCastExpr(ExprRef).Expr, PreStmts, InNoHoist);
    Exit;
  end;

  if ExprRef is TASTMemberAccessExpr then
  begin
    LowerExprInPlace(TASTMemberAccessExpr(ExprRef).Target, PreStmts, InNoHoist);
    Exit;
  end;

  if ExprRef is TASTAwaitExpr then
  begin
    LowerExprInPlace(TASTAwaitExpr(ExprRef).Expr, PreStmts, InNoHoist);
    Exit;
  end;

  if ExprRef is TASTSpawnExpr then
  begin
    LowerExprInPlace(TASTSpawnExpr(ExprRef).CallExpr, PreStmts, InNoHoist);
    Exit;
  end;

  if ExprRef is TASTCallExpr then
  begin
    LowerCallArgs(TASTCallExpr(ExprRef), PreStmts, InNoHoist);
    Exit;
  end;

  if ExprRef is TASTLambdaExpr then
  begin
    Lam := TASTLambdaExpr(ExprRef);
    SavedFunc := FCurrentFunc;
    FCurrentFunc := nil;
    try
      if Assigned(Lam.BodyExpr) then
        LowerExprInPlace(Lam.BodyExpr, PreStmts, True);
      if Assigned(Lam.BodyStmts) then
        LowerPassAStmtList(Lam.BodyStmts);
    finally
      FCurrentFunc := SavedFunc;
    end;
    Exit;
  end;

  if ExprRef is TASTIndexExpr then
  begin
    Idx := TASTIndexExpr(ExprRef);
    LowerExprInPlace(Idx.Target, PreStmts, InNoHoist);
    for I := 0 to Idx.Indices.Count - 1 do
    begin
      SubExpr := TASTExpr(Idx.Indices.ExtractIndex(I));
      LowerExprInPlace(SubExpr, PreStmts, InNoHoist);
      Idx.Indices.Insert(I, SubExpr);
    end;
    Exit;
  end;

  if ExprRef is TASTSetLiteralExpr then
  begin
    SetLit := TASTSetLiteralExpr(ExprRef);
    for I := 0 to SetLit.Elements.Count - 1 do
    begin
      SubExpr := TASTExpr(SetLit.Elements.ExtractIndex(I));
      LowerExprInPlace(SubExpr, PreStmts, InNoHoist);
      SetLit.Elements.Insert(I, SubExpr);
    end;
    Exit;
  end;

  if ExprRef is TASTMapLiteralExpr then
  begin
    MapLit := TASTMapLiteralExpr(ExprRef);
    for I := 0 to MapLit.Keys.Count - 1 do
    begin
      SubExpr := TASTExpr(MapLit.Keys.ExtractIndex(I));
      LowerExprInPlace(SubExpr, PreStmts, InNoHoist);
      MapLit.Keys.Insert(I, SubExpr);
      SubExpr := TASTExpr(MapLit.Values.ExtractIndex(I));
      LowerExprInPlace(SubExpr, PreStmts, InNoHoist);
      MapLit.Values.Insert(I, SubExpr);
    end;
    Exit;
  end;

  if ExprRef is TASTTupleLiteralExpr then
  begin
    TupLit := TASTTupleLiteralExpr(ExprRef);
    for I := 0 to TupLit.Elements.Count - 1 do
    begin
      SubExpr := TASTExpr(TupLit.Elements.ExtractIndex(I));
      LowerExprInPlace(SubExpr, PreStmts, InNoHoist);
      TupLit.Elements.Insert(I, SubExpr);
    end;
    Exit;
  end;

  if ExprRef is TASTRecordWithExpr then
  begin
    RWExpr := TASTRecordWithExpr(ExprRef);
    LowerExprInPlace(RWExpr.BaseExpr, PreStmts, False);
    for I := 0 to RWExpr.FieldExprs.Count - 1 do
    begin
      SubExpr := TASTExpr(RWExpr.FieldExprs.ExtractIndex(I));
      LowerExprInPlace(SubExpr, PreStmts, False);
      RWExpr.FieldExprs.Insert(I, SubExpr);
    end;
    L := RWExpr.Line;
    C := RWExpr.Col;
    TmpName := '__l_with_' + NextSuffix;
    DeclareTempVar(PreStmts, TmpName, RWExpr.ResolvedType, L, C, nil);
    PreStmts.Add(TASTAssignStmt.Create(L, C,
      TASTIdentifierExpr.Create(L, C, TmpName), RWExpr.BaseExpr));
    RWExpr.BaseExpr := nil;
    for I := 0 to RWExpr.FieldNames.Count - 1 do
    begin
      SubExpr := TASTExpr(RWExpr.FieldExprs.ExtractIndex(0));
      PreStmts.Add(TASTAssignStmt.Create(L, C,
        TASTMemberAccessExpr.Create(L, C, TASTIdentifierExpr.Create(L, C, TmpName), RWExpr.FieldNames[I]),
        SubExpr));
    end;
    RWExpr.Free;
    ExprRef := TASTIdentifierExpr.Create(L, C, TmpName);
    Exit;
  end;

  if ExprRef is TASTIfExpr then
  begin
    IfExpr := TASTIfExpr(ExprRef);
    LowerExprInPlace(IfExpr.Condition, PreStmts, InNoHoist);
    if (not InNoHoist) and (IfExpr.ResolvedType <> '') and
       (IfExpr.ResolvedType <> 'Void') and (IfExpr.ResolvedType <> 'Unknown') and
       (IfExpr.ResolvedType <> 'NilLiteral') and (IfExpr.ResolvedType <> 'Option<GenericNone>') then
    begin
      L := IfExpr.Line;
      C := IfExpr.Col;
      TmpName := '__l_if_' + NextSuffix;
      DeclareTempVar(PreStmts, TmpName, IfExpr.ResolvedType, L, C, nil);
      IfStmt := TASTIfStmt.Create(L, C, IfExpr.Condition);
      IfExpr.Condition := nil;
      IfStmt.ThenBranch.Add(TASTAssignStmt.Create(L, C,
        TASTIdentifierExpr.Create(L, C, TmpName), IfExpr.ThenExpr));
      IfExpr.ThenExpr := nil;
      IfStmt.ElseBranch.Add(TASTAssignStmt.Create(L, C,
        TASTIdentifierExpr.Create(L, C, TmpName), IfExpr.ElseExpr));
      IfExpr.ElseExpr := nil;
      LowerPassAStmtList(IfStmt.ThenBranch);
      LowerPassAStmtList(IfStmt.ElseBranch);
      PreStmts.Add(IfStmt);
      IfExpr.Free;
      ExprRef := TASTIdentifierExpr.Create(L, C, TmpName);
    end
    else
    begin
      LowerExprInPlace(IfExpr.ThenExpr, PreStmts, True);
      LowerExprInPlace(IfExpr.ElseExpr, PreStmts, True);
    end;
    Exit;
  end;

  if ExprRef is TASTMatchExpr then
  begin
    MatchExpr := TASTMatchExpr(ExprRef);
    LowerExprInPlace(MatchExpr.Expr, PreStmts, InNoHoist);
    if (not InNoHoist) and (MatchExpr.ResolvedType <> '') and
       (MatchExpr.ResolvedType <> 'Void') and (MatchExpr.ResolvedType <> 'Unknown') and
       (MatchExpr.ResolvedType <> 'NilLiteral') and (MatchExpr.ResolvedType <> 'Option<GenericNone>') then
    begin
      L := MatchExpr.Line;
      C := MatchExpr.Col;
      TmpName := '__l_match_' + NextSuffix;
      DeclareTempVar(PreStmts, TmpName, MatchExpr.ResolvedType, L, C, nil);
      MatchStmt := TASTMatchStmt.Create(L, 10000 + FCounter, MatchExpr.Expr);
      MatchExpr.Expr := nil;
      while MatchExpr.Cases.Count > 0 do
      begin
        CaseNode := TASTMatchCase(MatchExpr.Cases.ExtractIndex(0));
        if Assigned(CaseNode.ValueExpr) then
        begin
          CaseNode.Body.Add(TASTAssignStmt.Create(CaseNode.Line, CaseNode.Col,
            TASTIdentifierExpr.Create(CaseNode.Line, CaseNode.Col, TmpName), CaseNode.ValueExpr));
          CaseNode.ValueExpr := nil;
        end;
        LowerPassAStmtList(CaseNode.Body);
        MatchStmt.Cases.Add(CaseNode);
      end;
      PreStmts.Add(MatchStmt);
      MatchExpr.Free;
      ExprRef := TASTIdentifierExpr.Create(L, C, TmpName);
    end
    else
    begin
      for I := 0 to MatchExpr.Cases.Count - 1 do
      begin
        CaseNode := TASTMatchCase(MatchExpr.Cases[I]);
        LowerExprInPlace(CaseNode.Guard, PreStmts, True);
        LowerExprInPlace(CaseNode.ValueExpr, PreStmts, True);
      end;
    end;
    Exit;
  end;
end;

procedure TDelSafeLowering.LowerForInToIndexed(ForStmt: TASTForStmt; PreStmts: TASTNodeList);
var
  CollName, OrigVar, ElemType, IdxVar: string;
  LenCall: TASTCallExpr;
  EndExpr: TASTBinaryExpr;
  IdxExpr: TASTIndexExpr;
  L, C: Integer;
begin
  CollName := TASTIdentifierExpr(ForStmt.CollectionExpr).Name;
  OrigVar := ForStmt.VarName;
  ElemType := ForStmt.ResolvedElemType;
  L := ForStmt.Line;
  C := ForStmt.Col;
  IdxVar := '__l_idx_' + NextSuffix;

  // Ensure the loop element variable is declared in the enclosing function scope once
  if not IsVarDeclared(OrigVar) then
    DeclareTempVar(PreStmts, OrigVar, ElemType, L, C, nil);

  LenCall := TASTCallExpr.Create(L, C, 'Length');
  LenCall.Args.Add(TASTCallArg.Create(L, C, owNone, TASTIdentifierExpr.Create(L, C, CollName)));
  EndExpr := TASTBinaryExpr.Create(L, C, LenCall, '-', TASTLiteralExpr.Create(L, C, lkInt, '1'));

  IdxExpr := TASTIndexExpr.Create(L, C, TASTIdentifierExpr.Create(L, C, CollName));
  IdxExpr.Indices.Add(TASTIdentifierExpr.Create(L, C, IdxVar));

  ForStmt.CollectionExpr.Free;
  ForStmt.CollectionExpr := nil;
  ForStmt.VarName := IdxVar;
  ForStmt.StartExpr := TASTLiteralExpr.Create(L, C, lkInt, '0');
  ForStmt.EndExpr := EndExpr;
  ForStmt.IsDownTo := False;
  ForStmt.Body.Insert(0, TASTAssignStmt.Create(L, C,
    TASTIdentifierExpr.Create(L, C, OrigVar), IdxExpr));
end;

procedure TDelSafeLowering.LowerPassAStmtList(Stmts: TASTNodeList);
var
  I, J, K: Integer;
  S: TASTStmt;
  PreStmts: TASTNodeList;
  VD: TASTVarDecl;
  ForStmt: TASTForStmt;
  CaseNode: TASTMatchCase;
begin
  if not Assigned(Stmts) then Exit;
  I := 0;
  while I < Stmts.Count do
  begin
    S := TASTStmt(Stmts[I]);
    PreStmts := TASTNodeList.Create;
    try
      if S is TASTVarDeclStmt then
      begin
        for J := 0 to TASTVarDeclStmt(S).Decls.Count - 1 do
        begin
          VD := TASTVarDecl(TASTVarDeclStmt(S).Decls[J]);
          AddDeclaredVar(VD.Name);
          if Assigned(VD.InitialExpr) then
            LowerExprInPlace(VD.InitialExpr, PreStmts, False);
        end;
      end
      else if S is TASTAssignStmt then
      begin
        LowerAssignTargetExpr(TASTAssignStmt(S).Target, PreStmts);
        LowerExprInPlace(TASTAssignStmt(S).Expr, PreStmts, False);
      end
      else if S is TASTCallStmt then
      begin
        LowerCallArgs(TASTCallStmt(S).CallExpr, PreStmts, False);
      end
      else if S is TASTExprStmt then
      begin
        LowerExprInPlace(TASTExprStmt(S).Expr, PreStmts, False);
      end
      else if S is TASTReturnStmt then
      begin
        if Assigned(TASTReturnStmt(S).Expr) then
          LowerExprInPlace(TASTReturnStmt(S).Expr, PreStmts, False);
      end
      else if S is TASTRaiseStmt then
      begin
        if Assigned(TASTRaiseStmt(S).Expr) then
          LowerExprInPlace(TASTRaiseStmt(S).Expr, PreStmts, False);
      end
      else if S is TASTIfStmt then
      begin
        LowerExprInPlace(TASTIfStmt(S).Condition, PreStmts, False);
        LowerPassAStmtList(TASTIfStmt(S).ThenBranch);
        LowerPassAStmtList(TASTIfStmt(S).ElseBranch);
      end
      else if S is TASTWhileStmt then
      begin
        LowerExprInPlace(TASTWhileStmt(S).Condition, PreStmts, True);
        LowerPassAStmtList(TASTWhileStmt(S).Body);
      end
      else if S is TASTRepeatStmt then
      begin
        LowerPassAStmtList(TASTRepeatStmt(S).Body);
        LowerExprInPlace(TASTRepeatStmt(S).Condition, PreStmts, True);
      end
      else if S is TASTForStmt then
      begin
        ForStmt := TASTForStmt(S);
        if Assigned(ForStmt.CollectionExpr) then
        begin
          LowerExprInPlace(ForStmt.CollectionExpr, PreStmts, False);
          if (ForStmt.ValVarName = '') and (ForStmt.ResolvedElemType <> '') and
             (ForStmt.CollectionExpr is TASTIdentifierExpr) and
             IsFixed1DOrDynOrSpan(ForStmt.ResolvedCollType) then
            LowerForInToIndexed(ForStmt, PreStmts);
        end
        else
        begin
          LowerExprInPlace(ForStmt.StartExpr, PreStmts, False);
          LowerExprInPlace(ForStmt.EndExpr, PreStmts, False);
        end;
        LowerPassAStmtList(ForStmt.Body);
      end
      else if S is TASTUnsafeStmt then
      begin
        LowerPassAStmtList(TASTUnsafeStmt(S).Body);
      end
      else if S is TASTTryStmt then
      begin
        LowerPassAStmtList(TASTTryStmt(S).TryBody);
        LowerPassAStmtList(TASTTryStmt(S).ExceptBody);
      end
      else if S is TASTMatchStmt then
      begin
        LowerExprInPlace(TASTMatchStmt(S).Expr, PreStmts, False);
        for J := 0 to TASTMatchStmt(S).Cases.Count - 1 do
        begin
          CaseNode := TASTMatchCase(TASTMatchStmt(S).Cases[J]);
          LowerExprInPlace(CaseNode.Guard, PreStmts, True);
          LowerPassAStmtList(CaseNode.Body);
        end;
      end;

      if PreStmts.Count > 0 then
      begin
        K := 0;
        while PreStmts.Count > 0 do
        begin
          Stmts.Insert(I + K, PreStmts.ExtractIndex(0));
          Inc(K);
        end;
        Inc(I, K + 1);
      end
      else
        Inc(I);
    finally
      while PreStmts.Count > 0 do
        PreStmts.ExtractIndex(0).Free;
      PreStmts.Free;
    end;
  end;
end;

procedure TDelSafeLowering.LowerPassBStmtList(Stmts: TASTNodeList; IsLoopBody: Boolean; ExtraLocalVars: TASTNodeList; IsTryBody: Boolean);
var
  I, J, K, Inserted, LoopBaseIdx, TryBaseIdx, EndLine, EndCol: Integer;
  S, DeferredInner: TASTStmt;
  DeferNode: TASTDeferStmt;
  RetNode: TASTReturnStmt;
  RestView, HoistTmp: TASTNodeList;
  VD: TASTVarDecl;
  RetTmpName: string;
  RetIdExpr: TASTIdentifierExpr;
  ErrKind: TReturnErrKind;
  NeedErrHoist, EndsWithDivergence: Boolean;
begin
  if not Assigned(Stmts) then Exit;
  EndsWithDivergence := False;
  EndLine := 0;
  EndCol := 0;
  if Assigned(FCurrentFunc) then
  begin
    EndLine := FCurrentFunc.Line;
    EndCol := FCurrentFunc.Col;
  end;

  PushFrame(IsLoopBody, IsTryBody);
  try
    if Assigned(ExtraLocalVars) then
      for I := 0 to ExtraLocalVars.Count - 1 do
        RegisterLocalDropIfEligible(TASTVarDecl(ExtraLocalVars[I]), Stmts);
    I := 0;
    while I < Stmts.Count do
    begin
      S := TASTStmt(Stmts[I]);
      EndLine := S.Line;
      EndCol := S.Col;

      if S is TASTVarDeclStmt then
      begin
        RestView := MakeSliceViewNodeList(Stmts, I + 1);
        try
          for J := 0 to TASTVarDeclStmt(S).Decls.Count - 1 do
          begin
            VD := TASTVarDecl(TASTVarDeclStmt(S).Decls[J]);
            RegisterLocalDropIfEligible(VD, RestView);
          end;
        finally
          while RestView.Count > 0 do
            RestView.ExtractIndex(0);
          RestView.Free;
        end;
        EndsWithDivergence := False;
        Inc(I);
      end
      else if S is TASTDeferStmt then
      begin
        DeferNode := TASTDeferStmt(S);
        DeferredInner := DeferNode.Stmt;
        DeferNode.Stmt := nil;
        if Assigned(DeferredInner) and Assigned(TopFrame) then
          TopFrame.AddDefer(DeferredInner, DeferNode.IsErrDefer)
        else
          DeferredInner.Free;
        Stmts.Delete(I);
      end
      else if S is TASTReturnStmt then
      begin
        RetNode := TASTReturnStmt(S);
        ErrKind := ClassifyReturnExpr(RetNode.Expr);
        NeedErrHoist := (ErrKind in [rekDynamicResult, rekDynamicOption]) and HasAnyErrDefersTo(0);
        if HasAnyCleanupsTo(0, ErrKind <> rekSuccess) then
        begin
          RetTmpName := '';
          if Assigned(RetNode.Expr) and Assigned(FCurrentFunc) and
             (not FCurrentFunc.IsProcedure) and (FCurrentFunc.ReturnType <> '') and
             (not SameText(FCurrentFunc.ReturnType, 'Void')) and
             (ShouldHoistReturnExpr(RetNode.Expr) or NeedErrHoist) then
          begin
            RetTmpName := '__l_ret_' + NextSuffix;
            HoistTmp := TASTNodeList.Create;
            try
              DeclareTempVar(HoistTmp, RetTmpName, FCurrentFunc.ReturnType, RetNode.Line, RetNode.Col, RetNode.Expr);
              RetIdExpr := TASTIdentifierExpr.Create(RetNode.Line, RetNode.Col, RetTmpName);
              RetIdExpr.ResolvedMonadType := FCurrentFunc.ReturnType;
              RetNode.Expr := RetIdExpr;
              K := 0;
              while HoistTmp.Count > 0 do
              begin
                Stmts.Insert(I + K, HoistTmp.ExtractIndex(0));
                Inc(K);
              end;
              Inc(I, K);
            finally
              HoistTmp.Free;
            end;
          end;
          SpliceCleanupsRange(Stmts, I, 0, FFrames.Count - 1, RetNode.Line, RetNode.Col, ErrKind, RetTmpName, Inserted);
          Inc(I, Inserted);
        end;
        EndsWithDivergence := True;
        Inc(I);
      end
      else if (S is TASTBreakStmt) or (S is TASTContinueStmt) then
      begin
        LoopBaseIdx := FindLoopBoundaryFrameIndex;
        if HasAnyCleanupsTo(LoopBaseIdx, False) then
        begin
          SpliceCleanupsRange(Stmts, I, LoopBaseIdx, FFrames.Count - 1, S.Line, S.Col, rekSuccess, '', Inserted);
          Inc(I, Inserted);
        end;
        EndsWithDivergence := (I = Stmts.Count - 1);
        Inc(I);
      end
      else if S is TASTRaiseStmt then
      begin
        TryBaseIdx := FindTryBoundaryFrameIndex;
        if HasAnyCleanupsTo(TryBaseIdx, True) then
        begin
          SpliceCleanupsRange(Stmts, I, TryBaseIdx, FFrames.Count - 1, S.Line, S.Col, rekError, '', Inserted);
          Inc(I, Inserted);
        end;
        EndsWithDivergence := (I = Stmts.Count - 1);
        Inc(I);
      end
      else if S is TASTIfStmt then
      begin
        LowerPassBStmtList(TASTIfStmt(S).ThenBranch, False);
        LowerPassBStmtList(TASTIfStmt(S).ElseBranch, False);
        EndsWithDivergence := False;
        Inc(I);
      end
      else if S is TASTWhileStmt then
      begin
        LowerPassBStmtList(TASTWhileStmt(S).Body, True);
        EndsWithDivergence := False;
        Inc(I);
      end
      else if S is TASTForStmt then
      begin
        LowerPassBStmtList(TASTForStmt(S).Body, True);
        EndsWithDivergence := False;
        Inc(I);
      end
      else if S is TASTRepeatStmt then
      begin
        LowerPassBStmtList(TASTRepeatStmt(S).Body, True);
        EndsWithDivergence := False;
        Inc(I);
      end
      else if S is TASTUnsafeStmt then
      begin
        LowerPassBStmtList(TASTUnsafeStmt(S).Body, False);
        EndsWithDivergence := False;
        Inc(I);
      end
      else if S is TASTTryStmt then
      begin
        LowerPassBStmtList(TASTTryStmt(S).TryBody, False, nil, True);
        LowerPassBStmtList(TASTTryStmt(S).ExceptBody, False, nil, False);
        EndsWithDivergence := False;
        Inc(I);
      end
      else if S is TASTMatchStmt then
      begin
        for J := 0 to TASTMatchStmt(S).Cases.Count - 1 do
          LowerPassBStmtList(TASTMatchCase(TASTMatchStmt(S).Cases[J]).Body, False);
        EndsWithDivergence := False;
        Inc(I);
      end
      else
      begin
        EndsWithDivergence := False;
        Inc(I);
      end;
    end;

    if (not EndsWithDivergence) and Assigned(TopFrame) and TopFrame.HasCleanups(False) then
      SpliceCleanupsRange(Stmts, Stmts.Count, FFrames.Count - 1, FFrames.Count - 1, EndLine, EndCol, rekSuccess, '', Inserted);
  finally
    PopFrame;
  end;
end;

procedure TDelSafeLowering.LowerFunction(Func: TASTFunction);
var
  I: Integer;
  VD: TASTVarDecl;
  TmpPre: TASTNodeList;
begin
  if (not Assigned(Func)) or Func.IsExtern or Func.IsInterfaceDecl then Exit;
  if (Func.GenericParams.Count > 0) or (Func.GenericParam <> '') then Exit;

  FCurrentFunc := Func;
  FDeclaredVars.Clear;
  if Assigned(FModule) then
    for I := 0 to FModule.ModuleVars.Count - 1 do
      AddDeclaredVar(TASTVarDecl(FModule.ModuleVars[I]).Name);
  for I := 0 to Func.Params.Count - 1 do
    AddDeclaredVar(TASTParam(Func.Params[I]).Name);
  for I := 0 to Func.LocalVars.Count - 1 do
  begin
    VD := TASTVarDecl(Func.LocalVars[I]);
    AddDeclaredVar(VD.Name);
    if Assigned(VD.InitialExpr) then
    begin
      TmpPre := TASTNodeList.Create;
      try
        LowerExprInPlace(VD.InitialExpr, TmpPre, True);
      finally
        TmpPre.Free;
      end;
    end;
  end;

  LowerPassAStmtList(Func.Body);

  try
    LowerPassBStmtList(Func.Body, False, Func.LocalVars);
  finally
    FCurrentFunc := nil;
  end;
end;

procedure TDelSafeLowering.LowerProgramBlock(Prog: TASTProgramBlock);
var
  I: Integer;
  VD: TASTVarDecl;
  TmpPre: TASTNodeList;
begin
  if not Assigned(Prog) then Exit;
  FCurrentFunc := nil;
  FDeclaredVars.Clear;
  if Assigned(FModule) then
    for I := 0 to FModule.ModuleVars.Count - 1 do
      AddDeclaredVar(TASTVarDecl(FModule.ModuleVars[I]).Name);
  for I := 0 to Prog.LocalVars.Count - 1 do
  begin
    VD := TASTVarDecl(Prog.LocalVars[I]);
    AddDeclaredVar(VD.Name);
    if Assigned(VD.InitialExpr) then
    begin
      TmpPre := TASTNodeList.Create;
      try
        LowerExprInPlace(VD.InitialExpr, TmpPre, True);
      finally
        TmpPre.Free;
      end;
    end;
  end;

  LowerPassAStmtList(Prog.Body);
  LowerPassBStmtList(Prog.Body, False, Prog.LocalVars);
end;

procedure TDelSafeLowering.LowerModule(AModule: TASTModule);
var
  I: Integer;
begin
  if not Assigned(AModule) then Exit;
  FModule := AModule;

  for I := 0 to AModule.Functions.Count - 1 do
    LowerFunction(TASTFunction(AModule.Functions[I]));

  if Assigned(AModule.ProgramBlock) then
    LowerProgramBlock(AModule.ProgramBlock);

  if AModule.InitBody.Count > 0 then
  begin
    FCurrentFunc := nil;
    FDeclaredVars.Clear;
    LowerPassAStmtList(AModule.InitBody);
    LowerPassBStmtList(AModule.InitBody, False);
  end;
  if AModule.FiniBody.Count > 0 then
  begin
    FCurrentFunc := nil;
    FDeclaredVars.Clear;
    LowerPassAStmtList(AModule.FiniBody);
    LowerPassBStmtList(AModule.FiniBody, False);
  end;
end;

end.
