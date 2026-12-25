unit uDelSafeBorrowChecker;

{$mode objfpc}{$H+}

// =============================================================================
// uDelSafeBorrowChecker — Ownership, Borrowing & Provenance Analyzer
// -----------------------------------------------------------------------------
// Purpose:        Enforces single-owner moves (E0382), Aliasing XOR Mutability
//                 (E0499/E0502), Span/ref escape provenance (E0310), and Drop.
// Inputs/Outputs: Type-checked TASTModule -> ownership-verified AST or E0xxx.
// Used by:        delsafec.lpr, uDelSafeLSP, uDelSafeProfiler
// Docs:           docs/compiler-guide/03_SEMANTICS_SAFETY.md
// =============================================================================

interface

uses
  SysUtils, Classes,
  uDelSafeAST,
  uDelSafeSymbols,
  uDelSafeDiagnostics;

type
  TVariableState = (vsUninitialized, vsOwned, vsMoved, vsBorrowedShared, vsBorrowedMut);
  TAccessKind = (accRead, accMove, accBorrowShared, accBorrowMut);

  EDelSafeBorrowError = class(Exception)
  public
    Code: string;
    Line: Integer;
    Col: Integer;
    MovedLine: Integer;
    MovedCol: Integer;
    constructor Create(const ACode, AMsg: string; ALine, ACol: Integer; AMovedLine: Integer = 0; AMovedCol: Integer = 0);
  end;

  TBorrowVarInfo = class
  public
    Name: string;
    TypeName: string;
    State: TVariableState;
    IsPrimitive: Boolean;
    IsLocalStorage: Boolean;
    IsMutOutParam: Boolean;
    BorrowedFromLocal: string;
    InvalidatedBy: string;
    SharedBorrowCount: Integer;
    SharedBorrowFields: TStringList;
    MutBorrowFields: TStringList;
    MovedFields: TStringList;
    MovedLine: Integer;
    MovedCol: Integer;
    DeclLine: Integer;
    DeclCol: Integer;
    constructor Create(const AName, ATypeName: string; AState: TVariableState; ALine, ACol: Integer; AIsPrim: Boolean;
      AIsLocalStorage: Boolean = True; AIsMutOutParam: Boolean = False);
    destructor Destroy; override;
  end;

  TBorrowVarEntrySnap = record
    VarInfo: TBorrowVarInfo;
    State: TVariableState;
    MovedLine: Integer;
    MovedCol: Integer;
    MovedFields: TStringList;
    BorrowedFromLocal: string;
    InvalidatedBy: string;
  end;
  TBorrowSnapshot = array of TBorrowVarEntrySnap;
  TBorrowSnapList = array of TBorrowSnapshot;

  TBorrowOp = record
    VarInfo: TBorrowVarInfo;
    Access: TAccessKind;
    FieldPath: string;
  end;

  TBorrowScope = class
  private
    FParent: TBorrowScope;
    FVars: TFPList;
    function FindIndex(const AName: string): Integer;
  public
    constructor Create(AParent: TBorrowScope = nil);
    destructor Destroy; override;

    procedure AddVar(const AName, ATypeName: string; AState: TVariableState; ALine, ACol: Integer; AIsPrim: Boolean;
      AIsLocalStorage: Boolean = True; AIsMutOutParam: Boolean = False);
    function Resolve(const AName: string): TBorrowVarInfo;
    function ResolveLocal(const AName: string): TBorrowVarInfo;
    procedure ReleaseTemporaryBorrows;
    property Parent: TBorrowScope read FParent;
    property Vars: TFPList read FVars;
  end;

  TDelSafeBorrowChecker = class
  private
    FCurrentScope: TBorrowScope;
    FSymbols: TSymbolTable;
    FModule: TASTModule;
    FCurrentGenericParam: string;
    FCurrentReturnType: string;
    FBorrowOps: array of TBorrowOp;
    FBreakSnapStack: array of TBorrowSnapList;
    FContinueSnapStack: array of TBorrowSnapList;
    FDiagnostics: TDiagnosticsBag;
    FSourceFile: string;
    FSourceText: string;

    procedure EnterScope;
    procedure LeaveScope;
    function CaptureSnapshot: TBorrowSnapshot;
    function CloneSnapshot(const Snap: TBorrowSnapshot): TBorrowSnapshot;
    procedure FreeSnapshot(var Snap: TBorrowSnapshot);
    procedure RestoreSnapshot(const Snap: TBorrowSnapshot);
    procedure MergeSnapshotIntoCurrent(const Snap: TBorrowSnapshot);
    procedure PushLoopFrame;
    procedure PopLoopFrame;
    procedure RecordBreakSnap;
    procedure RecordContinueSnap;
    function IsDivergingCall(Call: TASTCallExpr): Boolean;
    function GetRootVarName(Expr: TASTExpr): string;
    function GetStorageLocalOrigin(Expr: TASTExpr): string;
    function GetExprLocalBorrowOrigin(Expr: TASTExpr): string;
    function IsRecordType(const AType: string): Boolean;
    function IsAutoInitializedType(const AType: string): Boolean;
    function IsExhaustiveMatchStmt(MatchStmt: TASTMatchStmt): Boolean;
    procedure MarkScopeLocalsInitialized;
    function TypeContainsViewOrPtr(const AType: string; Depth: Integer = 0): Boolean;
    procedure MarkViewsInvalidatedBy(const LocalOriginName: string);
    function ResolveAliasType(const AType: string): string;
    function IsPrimitiveType(const AType: string): Boolean;
    function ExtractFieldRoot(Expr: TASTExpr; out RootId: TASTIdentifierExpr; out FieldPath: string): Boolean;
    function GetFieldType(const RecType, FieldPath: string): string;
    function FieldsConflict(const A, B: string): Boolean;
    function HasFieldConflict(List: TStringList; const FieldPath: string): Boolean;
    procedure ClearSubFields(List: TStringList; const FieldPath: string);
    procedure PushBorrowOp(VarInfo: TBorrowVarInfo; Access: TAccessKind; const FieldPath: string);
    procedure ReleaseBorrowsTo(TargetLen: Integer);
    procedure Error(const ACode, AMsg: string; ALine, ACol: Integer; AMovedLine: Integer = 0; AMovedCol: Integer = 0);
    procedure RecordBorrowError(E: EDelSafeBorrowError);

    procedure CheckExpr(Expr: TASTExpr; Access: TAccessKind);
    procedure CheckCallArg(Arg: TASTCallArg; const CalleeName: string = ''; FormalOwn: TOwnershipKind = owNone);
    function CheckStmtFlow(Stmt: TASTStmt): Boolean;
    function CheckStmtList(List: TASTNodeList): Boolean;
    procedure CheckLoopBody(Body: TASTNodeList; CondAfter: TASTExpr; IsRepeatLoop: Boolean; LoopLine, LoopCol: Integer; out OutLoopDiv: Boolean);
    procedure CheckStmt(Stmt: TASTStmt);
    procedure CheckFunction(Func: TASTFunction);
    procedure CheckProgramBlock(Prog: TASTProgramBlock);
  public
    constructor Create(ASymbols: TSymbolTable);
    destructor Destroy; override;
    procedure CheckModule(AModule: TASTModule);
    property Diagnostics: TDiagnosticsBag read FDiagnostics write FDiagnostics;
    property SourceFile: string read FSourceFile write FSourceFile;
    property SourceText: string read FSourceText write FSourceText;
  end;

implementation

{ EDelSafeBorrowError }

constructor EDelSafeBorrowError.Create(const ACode, AMsg: string; ALine, ACol: Integer; AMovedLine, AMovedCol: Integer);
var
  FullMsg: string;
begin
  FullMsg := Format('[Ownership Error %s at %d:%d]: %s', [ACode, ALine, ACol, AMsg]);
  if AMovedLine > 0 then
    FullMsg := FullMsg + LineEnding + Format('  --> Note: Value was previously moved at line %d:%d via "take".', [AMovedLine, AMovedCol]);
  inherited Create(FullMsg);
  Code := ACode;
  Line := ALine;
  Col := ACol;
  MovedLine := AMovedLine;
  MovedCol := AMovedCol;
end;

{ TBorrowVarInfo }

constructor TBorrowVarInfo.Create(const AName, ATypeName: string; AState: TVariableState; ALine, ACol: Integer; AIsPrim: Boolean;
  AIsLocalStorage: Boolean; AIsMutOutParam: Boolean);
begin
  inherited Create;
  Name := AName;
  TypeName := ATypeName;
  State := AState;
  IsPrimitive := AIsPrim;
  IsLocalStorage := AIsLocalStorage;
  IsMutOutParam := AIsMutOutParam;
  BorrowedFromLocal := '';
  InvalidatedBy := '';
  SharedBorrowCount := 0;
  SharedBorrowFields := TStringList.Create;
  MutBorrowFields := TStringList.Create;
  MovedFields := TStringList.Create;
  MovedLine := 0;
  MovedCol := 0;
  DeclLine := ALine;
  DeclCol := ACol;
end;

destructor TBorrowVarInfo.Destroy;
begin
  SharedBorrowFields.Free;
  MutBorrowFields.Free;
  MovedFields.Free;
  inherited Destroy;
end;

{ TBorrowScope }

constructor TBorrowScope.Create(AParent: TBorrowScope);
begin
  inherited Create;
  FParent := AParent;
  FVars := TFPList.Create;
end;

destructor TBorrowScope.Destroy;
var
  I: Integer;
begin
  for I := 0 to FVars.Count - 1 do
    TBorrowVarInfo(FVars[I]).Free;
  FVars.Free;
  inherited Destroy;
end;

function TBorrowScope.FindIndex(const AName: string): Integer;
var
  I: Integer;
begin
  for I := 0 to FVars.Count - 1 do
  begin
    if SameText(TBorrowVarInfo(FVars[I]).Name, AName) then
      Exit(I);
  end;
  Result := -1;
end;

procedure TBorrowScope.AddVar(const AName, ATypeName: string; AState: TVariableState; ALine, ACol: Integer; AIsPrim: Boolean;
  AIsLocalStorage: Boolean; AIsMutOutParam: Boolean);
begin
  FVars.Add(TBorrowVarInfo.Create(AName, ATypeName, AState, ALine, ACol, AIsPrim, AIsLocalStorage, AIsMutOutParam));
end;

function TBorrowScope.ResolveLocal(const AName: string): TBorrowVarInfo;
var
  Idx: Integer;
begin
  Idx := FindIndex(AName);
  if Idx <> -1 then
    Result := TBorrowVarInfo(FVars[Idx])
  else
    Result := nil;
end;

function TBorrowScope.Resolve(const AName: string): TBorrowVarInfo;
var
  Curr: TBorrowScope;
  V: TBorrowVarInfo;
begin
  Curr := Self;
  while Assigned(Curr) do
  begin
    V := Curr.ResolveLocal(AName);
    if Assigned(V) then
      Exit(V);
    Curr := Curr.Parent;
  end;
  Result := nil;
end;

procedure TBorrowScope.ReleaseTemporaryBorrows;
var
  I: Integer;
  V: TBorrowVarInfo;
begin
  for I := 0 to FVars.Count - 1 do
  begin
    V := TBorrowVarInfo(FVars[I]);
    V.SharedBorrowCount := 0;
    V.SharedBorrowFields.Clear;
    V.MutBorrowFields.Clear;
    if V.State = vsBorrowedMut then
      V.State := vsOwned;
  end;
  if Assigned(FParent) then
    FParent.ReleaseTemporaryBorrows;
end;

{ TDelSafeBorrowChecker }

constructor TDelSafeBorrowChecker.Create(ASymbols: TSymbolTable);
begin
  inherited Create;
  FSymbols := ASymbols;
  FModule := nil;
  FCurrentGenericParam := '';
  FDiagnostics := nil;
  FSourceFile := '';
  FSourceText := '';
  SetLength(FBorrowOps, 0);
  SetLength(FBreakSnapStack, 0);
  SetLength(FContinueSnapStack, 0);
  FCurrentScope := TBorrowScope.Create(nil);
end;

destructor TDelSafeBorrowChecker.Destroy;
begin
  while Length(FBreakSnapStack) > 0 do
    PopLoopFrame;
  SetLength(FBorrowOps, 0);
  while Assigned(FCurrentScope) do
    LeaveScope;
  inherited Destroy;
end;

function TDelSafeBorrowChecker.CaptureSnapshot: TBorrowSnapshot;
var
  Scope: TBorrowScope;
  I, N: Integer;
  V: TBorrowVarInfo;
begin
  SetLength(Result, 0);
  Scope := FCurrentScope;
  while Assigned(Scope) do
  begin
    for I := 0 to Scope.Vars.Count - 1 do
    begin
      V := TBorrowVarInfo(Scope.Vars[I]);
      N := Length(Result);
      SetLength(Result, N + 1);
      Result[N].VarInfo := V;
      Result[N].State := V.State;
      Result[N].MovedLine := V.MovedLine;
      Result[N].MovedCol := V.MovedCol;
      Result[N].MovedFields := TStringList.Create;
      Result[N].MovedFields.Assign(V.MovedFields);
      Result[N].BorrowedFromLocal := V.BorrowedFromLocal;
      Result[N].InvalidatedBy := V.InvalidatedBy;
    end;
    Scope := Scope.Parent;
  end;
end;

function TDelSafeBorrowChecker.CloneSnapshot(const Snap: TBorrowSnapshot): TBorrowSnapshot;
var
  I: Integer;
begin
  SetLength(Result, Length(Snap));
  for I := 0 to High(Snap) do
  begin
    Result[I].VarInfo := Snap[I].VarInfo;
    Result[I].State := Snap[I].State;
    Result[I].MovedLine := Snap[I].MovedLine;
    Result[I].MovedCol := Snap[I].MovedCol;
    Result[I].MovedFields := TStringList.Create;
    if Assigned(Snap[I].MovedFields) then
      Result[I].MovedFields.Assign(Snap[I].MovedFields);
    Result[I].BorrowedFromLocal := Snap[I].BorrowedFromLocal;
    Result[I].InvalidatedBy := Snap[I].InvalidatedBy;
  end;
end;

procedure TDelSafeBorrowChecker.FreeSnapshot(var Snap: TBorrowSnapshot);
var
  I: Integer;
begin
  for I := 0 to High(Snap) do
    if Assigned(Snap[I].MovedFields) then
    begin
      Snap[I].MovedFields.Free;
      Snap[I].MovedFields := nil;
    end;
  SetLength(Snap, 0);
end;

procedure TDelSafeBorrowChecker.RestoreSnapshot(const Snap: TBorrowSnapshot);
var
  I: Integer;
  V: TBorrowVarInfo;
begin
  for I := 0 to High(Snap) do
  begin
    V := Snap[I].VarInfo;
    if Assigned(V) then
    begin
      V.State := Snap[I].State;
      V.MovedLine := Snap[I].MovedLine;
      V.MovedCol := Snap[I].MovedCol;
      if Assigned(Snap[I].MovedFields) then
        V.MovedFields.Assign(Snap[I].MovedFields);
      V.BorrowedFromLocal := Snap[I].BorrowedFromLocal;
      V.InvalidatedBy := Snap[I].InvalidatedBy;
    end;
  end;
end;

procedure TDelSafeBorrowChecker.MergeSnapshotIntoCurrent(const Snap: TBorrowSnapshot);
var
  I, J: Integer;
  V: TBorrowVarInfo;
begin
  for I := 0 to High(Snap) do
  begin
    V := Snap[I].VarInfo;
    if not Assigned(V) then Continue;
    if (Snap[I].State = vsMoved) and (V.State <> vsMoved) then
    begin
      V.State := vsMoved;
      V.MovedLine := Snap[I].MovedLine;
      V.MovedCol := Snap[I].MovedCol;
    end
    else if (Snap[I].State = vsUninitialized) and (V.State = vsOwned) then
      V.State := vsUninitialized;
    if Assigned(Snap[I].MovedFields) then
    begin
      for J := 0 to Snap[I].MovedFields.Count - 1 do
        if V.MovedFields.IndexOf(Snap[I].MovedFields[J]) < 0 then
          V.MovedFields.Add(Snap[I].MovedFields[J]);
      if (V.MovedLine = 0) and (Snap[I].MovedLine <> 0) then
      begin
        V.MovedLine := Snap[I].MovedLine;
        V.MovedCol := Snap[I].MovedCol;
      end;
    end;
    if (Snap[I].BorrowedFromLocal <> '') and (V.BorrowedFromLocal = '') then
      V.BorrowedFromLocal := Snap[I].BorrowedFromLocal;
    if (Snap[I].InvalidatedBy <> '') and (V.InvalidatedBy = '') then
      V.InvalidatedBy := Snap[I].InvalidatedBy;
  end;
end;

procedure TDelSafeBorrowChecker.PushLoopFrame;
var
  N: Integer;
begin
  N := Length(FBreakSnapStack);
  SetLength(FBreakSnapStack, N + 1);
  SetLength(FBreakSnapStack[N], 0);
  SetLength(FContinueSnapStack, N + 1);
  SetLength(FContinueSnapStack[N], 0);
end;

procedure TDelSafeBorrowChecker.PopLoopFrame;
var
  TopIdx, I: Integer;
begin
  TopIdx := High(FBreakSnapStack);
  if TopIdx < 0 then Exit;
  for I := 0 to High(FBreakSnapStack[TopIdx]) do
    FreeSnapshot(FBreakSnapStack[TopIdx][I]);
  SetLength(FBreakSnapStack, TopIdx);

  if TopIdx <= High(FContinueSnapStack) then
  begin
    for I := 0 to High(FContinueSnapStack[TopIdx]) do
      FreeSnapshot(FContinueSnapStack[TopIdx][I]);
    SetLength(FContinueSnapStack, TopIdx);
  end;
end;

procedure TDelSafeBorrowChecker.RecordBreakSnap;
var
  TopIdx, N: Integer;
begin
  TopIdx := High(FBreakSnapStack);
  if TopIdx < 0 then Exit;
  N := Length(FBreakSnapStack[TopIdx]);
  SetLength(FBreakSnapStack[TopIdx], N + 1);
  FBreakSnapStack[TopIdx][N] := CaptureSnapshot;
end;

procedure TDelSafeBorrowChecker.RecordContinueSnap;
var
  TopIdx, N: Integer;
begin
  TopIdx := High(FContinueSnapStack);
  if TopIdx < 0 then Exit;
  N := Length(FContinueSnapStack[TopIdx]);
  SetLength(FContinueSnapStack[TopIdx], N + 1);
  FContinueSnapStack[TopIdx][N] := CaptureSnapshot;
end;

function TDelSafeBorrowChecker.IsDivergingCall(Call: TASTCallExpr): Boolean;
var
  Sym: TSymbol;
begin
  Result := False;
  if not Assigned(Call) then Exit;
  if SameText(Call.Callee, 'Panic') or SameText(Call.Callee, 'Abort') or SameText(Call.Callee, 'Halt') then
    Exit(True);
  if Assigned(FSymbols) and (Call.Callee <> '') then
  begin
    Sym := FSymbols.Resolve(Call.Callee);
    if Assigned(Sym) and (Sym.Node is TASTFunction) and TASTFunction(Sym.Node).IsNoReturn then
      Exit(True);
  end;
end;

function TDelSafeBorrowChecker.GetRootVarName(Expr: TASTExpr): string;
var
  Cur: TASTExpr;
begin
  Result := '';
  Cur := Expr;
  while Assigned(Cur) do
  begin
    if Cur is TASTIdentifierExpr then
      Exit(TASTIdentifierExpr(Cur).Name)
    else if Cur is TASTMemberAccessExpr then
      Cur := TASTMemberAccessExpr(Cur).Target
    else if Cur is TASTIndexExpr then
      Cur := TASTIndexExpr(Cur).Target
    else
      Exit('');
  end;
end;

function TDelSafeBorrowChecker.GetStorageLocalOrigin(Expr: TASTExpr): string;
var
  RootName: string;
  V: TBorrowVarInfo;
begin
  Result := '';
  if not Assigned(Expr) then Exit;
  if (Expr is TASTUnaryExpr) and (TASTUnaryExpr(Expr).Op = '^') then
    Exit(GetExprLocalBorrowOrigin(TASTUnaryExpr(Expr).Expr));
  RootName := GetRootVarName(Expr);
  if (RootName = '') or (not Assigned(FCurrentScope)) then Exit;
  V := FCurrentScope.Resolve(RootName);
  if not Assigned(V) then Exit;
  if V.IsLocalStorage then
    Exit(V.Name);
  if V.BorrowedFromLocal <> '' then
    Exit(V.BorrowedFromLocal);
end;

function TDelSafeBorrowChecker.IsRecordType(const AType: string): Boolean;
var
  T: string;
  Sym: TSymbol;
  I: Integer;
begin
  Result := False;
  T := ResolveAliasType(Trim(AType));
  if T = '' then Exit;
  if Assigned(FSymbols) then
  begin
    Sym := FSymbols.ResolveTypeSymbol(T);
    if Assigned(Sym) and (Sym.Node is TASTRecordDecl) then
      Exit(True);
  end;
  if Assigned(FModule) then
    for I := 0 to FModule.Types.Count - 1 do
      if (TASTNode(FModule.Types[I]) is TASTRecordDecl) and
         SameText(TASTRecordDecl(FModule.Types[I]).Name, T) then
        Exit(True);
end;

function TDelSafeBorrowChecker.TypeContainsViewOrPtr(const AType: string; Depth: Integer): Boolean;
var
  T, Inner, Elem: string;
  Sym: TSymbol;
  Rec: TASTRecordDecl;
  I, PStart: Integer;
begin
  Result := False;
  if Depth > 12 then Exit(False);
  T := ResolveAliasType(Trim(AType));
  if T = '' then Exit(False);
  if (Pos('Span<', T) = 1) or (Pos('ReadOnlySpan<', T) = 1) or (T = 'Pointer') or (T = 'CStr') or (Pos('^', T) = 1) then
    Exit(True);
  if (Pos('Option<', T) = 1) and (T[Length(T)] = '>') then
    Exit(TypeContainsViewOrPtr(Copy(T, 8, Length(T) - 8), Depth + 1));
  if (Pos('Result<', T) = 1) and (T[Length(T)] = '>') then
  begin
    Inner := Copy(T, 8, Length(T) - 8);
    PStart := Pos(',', Inner);
    if PStart > 0 then
    begin
      if TypeContainsViewOrPtr(Copy(Inner, 1, PStart - 1), Depth + 1) then Exit(True);
      Exit(TypeContainsViewOrPtr(Copy(Inner, PStart + 1, Length(Inner)), Depth + 1));
    end;
  end;
  if (Pos('Tuple', T) = 1) or IsRecordType(T) then
  begin
    Rec := nil;
    if Assigned(FSymbols) then
    begin
      Sym := FSymbols.ResolveTypeSymbol(T);
      if Assigned(Sym) and (Sym.Node is TASTRecordDecl) then
        Rec := TASTRecordDecl(Sym.Node);
    end;
    if (not Assigned(Rec)) and Assigned(FModule) then
      for I := 0 to FModule.Types.Count - 1 do
        if (TASTNode(FModule.Types[I]) is TASTRecordDecl) and
           SameText(TASTRecordDecl(FModule.Types[I]).Name, T) then
        begin
          Rec := TASTRecordDecl(FModule.Types[I]);
          Break;
        end;
    if Assigned(Rec) then
      for I := 0 to Rec.Fields.Count - 1 do
        if TypeContainsViewOrPtr(TASTRecordField(Rec.Fields[I]).TypeName, Depth + 1) then
          Exit(True);
  end;
  if (Length(T) >= 2) and (T[1] = '(') and (T[Length(T)] = ')') then
  begin
    Inner := Copy(T, 2, Length(T) - 2);
    PStart := 1;
    for I := 1 to Length(Inner) do
      if Inner[I] = ',' then
      begin
        Elem := Trim(Copy(Inner, PStart, I - PStart));
        if TypeContainsViewOrPtr(Elem, Depth + 1) then Exit(True);
        PStart := I + 1;
      end;
    Elem := Trim(Copy(Inner, PStart, Length(Inner)));
    Exit(TypeContainsViewOrPtr(Elem, Depth + 1));
  end;
end;

procedure TDelSafeBorrowChecker.MarkViewsInvalidatedBy(const LocalOriginName: string);
var
  Scope: TBorrowScope;
  I: Integer;
  V: TBorrowVarInfo;
begin
  if LocalOriginName = '' then Exit;
  Scope := FCurrentScope;
  while Assigned(Scope) do
  begin
    for I := 0 to Scope.Vars.Count - 1 do
    begin
      V := TBorrowVarInfo(Scope.Vars[I]);
      if SameText(V.BorrowedFromLocal, LocalOriginName) then
        V.InvalidatedBy := LocalOriginName;
    end;
    Scope := Scope.Parent;
  end;
end;

function TDelSafeBorrowChecker.GetExprLocalBorrowOrigin(Expr: TASTExpr): string;
var
  V: TBorrowVarInfo;
  Call: TASTCallExpr;
  I: Integer;
  FuncSym: TSymbol;
  RetT, ArgType, FieldPath: string;
  RootId: TASTIdentifierExpr;
begin
  Result := '';
  if not Assigned(Expr) then Exit;
  if Expr is TASTIdentifierExpr then
  begin
    if Assigned(FCurrentScope) then
    begin
      V := FCurrentScope.Resolve(TASTIdentifierExpr(Expr).Name);
      if Assigned(V) then
        Exit(V.BorrowedFromLocal);
    end;
    Exit('');
  end;
  if Expr is TASTUnaryExpr then
  begin
    if TASTUnaryExpr(Expr).Op = '@' then
      Exit(GetStorageLocalOrigin(TASTUnaryExpr(Expr).Expr));
    Exit('');
  end;
  if Expr is TASTCastExpr then
    Exit(GetExprLocalBorrowOrigin(TASTCastExpr(Expr).Expr));
  if Expr is TASTMemberAccessExpr then
    Exit(GetExprLocalBorrowOrigin(TASTMemberAccessExpr(Expr).Target));
  if Expr is TASTIndexExpr then
    Exit(GetExprLocalBorrowOrigin(TASTIndexExpr(Expr).Target));
  if Expr is TASTTupleLiteralExpr then
  begin
    for I := 0 to TASTTupleLiteralExpr(Expr).Elements.Count - 1 do
    begin
      Result := GetExprLocalBorrowOrigin(TASTExpr(TASTTupleLiteralExpr(Expr).Elements[I]));
      if Result <> '' then Exit;
    end;
    Exit('');
  end;
  if Expr is TASTRecordWithExpr then
  begin
    Result := GetExprLocalBorrowOrigin(TASTRecordWithExpr(Expr).BaseExpr);
    if Result <> '' then Exit;
    for I := 0 to TASTRecordWithExpr(Expr).FieldExprs.Count - 1 do
    begin
      Result := GetExprLocalBorrowOrigin(TASTExpr(TASTRecordWithExpr(Expr).FieldExprs[I]));
      if Result <> '' then Exit;
    end;
    Exit('');
  end;
  if Expr is TASTSetLiteralExpr then
  begin
    for I := 0 to TASTSetLiteralExpr(Expr).Elements.Count - 1 do
    begin
      Result := GetExprLocalBorrowOrigin(TASTExpr(TASTSetLiteralExpr(Expr).Elements[I]));
      if Result <> '' then Exit;
    end;
    Exit('');
  end;
  if Expr is TASTCallExpr then
  begin
    Call := TASTCallExpr(Expr);
    if (SameText(Call.Callee, 'SpanFromArray') or SameText(Call.Callee, 'AsSpan') or
        SameText(Call.Callee, 'AsReadOnlySpan') or
        SameText(Call.Callee, 'StringAsCStr')) and (Call.Args.Count >= 1) then
      Exit(GetStorageLocalOrigin(TASTCallArg(Call.Args[0]).Expr));
    if SameText(Call.Callee, 'AsBytes') and (Call.Args.Count >= 1) then
    begin
      ArgType := '';
      if (TASTCallArg(Call.Args[0]).Expr is TASTLiteralExpr) and
         (TASTLiteralExpr(TASTCallArg(Call.Args[0]).Expr).Kind = lkString) then
        ArgType := 'String'
      else if ExtractFieldRoot(TASTCallArg(Call.Args[0]).Expr, RootId, FieldPath) and
              Assigned(FCurrentScope) then
      begin
        V := FCurrentScope.Resolve(RootId.Name);
        if Assigned(V) then
        begin
          if FieldPath = '' then
            ArgType := ResolveAliasType(V.TypeName)
          else
            ArgType := ResolveAliasType(GetFieldType(V.TypeName, FieldPath));
        end;
      end;
      if ArgType = 'String' then
        Exit(GetStorageLocalOrigin(TASTCallArg(Call.Args[0]).Expr));
      if Assigned(FSymbols) then
      begin
        FuncSym := FSymbols.Resolve(Call.Callee);
        if Assigned(FuncSym) and (FuncSym.Kind = skFunction) and
           Assigned(FuncSym.Node) and (FuncSym.Node is TASTFunction) then
        begin
          RetT := TASTFunction(FuncSym.Node).ReturnType;
          if TypeContainsViewOrPtr(RetT) then
          begin
            for I := 0 to Call.Args.Count - 1 do
            begin
              Result := GetExprLocalBorrowOrigin(TASTCallArg(Call.Args[I]).Expr);
              if Result <> '' then Exit;
            end;
          end;
        end;
      end;
      Exit('');
    end;
    if (SameText(Call.Callee, 'SubSpan') or SameText(Call.Callee, 'SpanFromPtr')) and
       (Call.Args.Count >= 1) then
      Exit(GetExprLocalBorrowOrigin(TASTCallArg(Call.Args[0]).Expr));
    if (SameText(Call.Callee, 'Ok') or SameText(Call.Callee, 'Some') or
        SameText(Call.Callee, 'Err') or SameText(Call.Callee, 'Box')) and
       (Call.Args.Count >= 1) then
      Exit(GetExprLocalBorrowOrigin(TASTCallArg(Call.Args[0]).Expr));
    if IsRecordType(Call.Callee) then
    begin
      for I := 0 to Call.Args.Count - 1 do
      begin
        Result := GetExprLocalBorrowOrigin(TASTCallArg(Call.Args[I]).Expr);
        if Result <> '' then Exit;
      end;
      Exit('');
    end;
    if (Call.Callee <> '') and Assigned(FSymbols) then
    begin
      FuncSym := FSymbols.Resolve(Call.Callee);
      if Assigned(FuncSym) and (FuncSym.Kind = skFunction) and
         Assigned(FuncSym.Node) and (FuncSym.Node is TASTFunction) then
      begin
        RetT := TASTFunction(FuncSym.Node).ReturnType;
        if TypeContainsViewOrPtr(RetT) then
        begin
          for I := 0 to Call.Args.Count - 1 do
          begin
            Result := GetExprLocalBorrowOrigin(TASTCallArg(Call.Args[I]).Expr);
            if Result <> '' then Exit;
          end;
        end;
      end;
    end;
    Exit('');
  end;
  if Expr is TASTIfExpr then
  begin
    Result := GetExprLocalBorrowOrigin(TASTIfExpr(Expr).ThenExpr);
    if Result = '' then
      Result := GetExprLocalBorrowOrigin(TASTIfExpr(Expr).ElseExpr);
    Exit;
  end;
  if Expr is TASTMatchExpr then
  begin
    for I := 0 to TASTMatchExpr(Expr).Cases.Count - 1 do
    begin
      Result := GetExprLocalBorrowOrigin(TASTMatchCase(TASTMatchExpr(Expr).Cases[I]).ValueExpr);
      if Result <> '' then Exit;
    end;
    Exit('');
  end;
end;

procedure TDelSafeBorrowChecker.EnterScope;
begin
  FCurrentScope := TBorrowScope.Create(FCurrentScope);
end;

procedure TDelSafeBorrowChecker.LeaveScope;
var
  Old: TBorrowScope;
  I: Integer;
  NewLen: Integer;
begin
  if Assigned(FCurrentScope) then
  begin
    Old := FCurrentScope;
    // Remove any pending borrows belonging to variables in this scope
    NewLen := 0;
    for I := 0 to High(FBorrowOps) do
    begin
      if Old.FVars.IndexOf(FBorrowOps[I].VarInfo) < 0 then
      begin
        if NewLen <> I then
          FBorrowOps[NewLen] := FBorrowOps[I];
        Inc(NewLen);
      end;
    end;
    SetLength(FBorrowOps, NewLen);
    FCurrentScope := FCurrentScope.Parent;
    Old.Free;
  end;
end;

function TDelSafeBorrowChecker.ResolveAliasType(const AType: string): string;
var
  Cur: string;
  Hops, I: Integer;
  Sym: TSymbol;
begin
  Cur := Trim(AType);
  Hops := 0;
  while Hops < 8 do
  begin
    if Assigned(FSymbols) then
    begin
      Sym := FSymbols.ResolveTypeSymbol(Cur);
      if Assigned(Sym) and (Sym.Kind = skType) and (Sym.Node is TASTTypeAliasDecl) then
      begin
        Cur := Trim(TASTTypeAliasDecl(Sym.Node).TargetType);
        Inc(Hops);
        Continue;
      end;
    end;
    if Assigned(FModule) then
    begin
      I := 0;
      while I < FModule.Types.Count do
      begin
        if (TASTNode(FModule.Types[I]) is TASTTypeAliasDecl) and
           SameText(TASTTypeAliasDecl(FModule.Types[I]).Name, Cur) then
        begin
          Cur := Trim(TASTTypeAliasDecl(FModule.Types[I]).TargetType);
          Inc(Hops);
          Break;
        end;
        Inc(I);
      end;
      if I < FModule.Types.Count then Continue;
    end;
    Break;
  end;
  Result := Cur;
end;

function TDelSafeBorrowChecker.IsAutoInitializedType(const AType: string): Boolean;
var
  T: string;
  Sym: TSymbol;
begin
  T := ResolveAliasType(Trim(AType));
  if (T = 'String') or (Pos('array of ', T) = 1) or (Pos('map[', T) = 1) or (Pos('set of ', T) = 1) then
    Exit(True);
  if Assigned(FSymbols) then
  begin
    Sym := FSymbols.ResolveTypeSymbol(T);
    if Assigned(Sym) and (Sym.Kind = skType) and Assigned(Sym.Node) then
    begin
      if (Sym.Node is TASTSetDecl) or (Sym.Node is TASTMapDecl) then
        Exit(True);
      if (Sym.Node is TASTArrayDecl) and (TASTArrayDecl(Sym.Node).Dims.Count = 0) then
        Exit(True);
    end;
  end;
  Result := False;
end;

function TDelSafeBorrowChecker.IsExhaustiveMatchStmt(MatchStmt: TASTMatchStmt): Boolean;
var
  I, J: Integer;
  C: TASTMatchCase;
  HasTrue, HasFalse, HasSome, HasNone, HasOk, HasErr, AllCovered: Boolean;
  Pats: TStringList;
  ArmVal, NormPat: string;
  EnumDecl: TASTEnumDecl;
begin
  Result := False;
  if not Assigned(MatchStmt) then Exit;
  HasTrue := False; HasFalse := False;
  HasSome := False; HasNone := False;
  HasOk := False; HasErr := False;
  Pats := TStringList.Create;
  try
    for I := 0 to MatchStmt.Cases.Count - 1 do
    begin
      C := TASTMatchCase(MatchStmt.Cases[I]);
      if Assigned(C.Guard) then Continue;
      ArmVal := Trim(C.Pattern.Value);
      if ArmVal = '_' then Exit(True);
      if SameText(ArmVal, 'true') then HasTrue := True
      else if SameText(ArmVal, 'false') then HasFalse := True
      else if SameText(ArmVal, 'Some') then HasSome := True
      else if SameText(ArmVal, 'None') then HasNone := True
      else if SameText(ArmVal, 'Ok') then HasOk := True
      else if SameText(ArmVal, 'Err') then HasErr := True;
      NormPat := LowerCase(ArmVal);
      if Pos('.', NormPat) > 0 then
        NormPat := Copy(NormPat, LastDelimiter('.', NormPat) + 1, Length(NormPat));
      if (NormPat <> '') and (Pats.IndexOf(NormPat) < 0) then
        Pats.Add(NormPat);
    end;
    if (HasTrue and HasFalse) or (HasSome and HasNone) or (HasOk and HasErr) then
      Exit(True);
    if Assigned(FModule) and (Pats.Count > 0) then
    begin
      for I := 0 to FModule.Types.Count - 1 do
      begin
        if TASTNode(FModule.Types[I]) is TASTEnumDecl then
        begin
          EnumDecl := TASTEnumDecl(FModule.Types[I]);
          if EnumDecl.Variants.Count > 0 then
          begin
            AllCovered := True;
            for J := 0 to EnumDecl.Variants.Count - 1 do
              if Pats.IndexOf(LowerCase(TASTEnumVariant(EnumDecl.Variants[J]).Name)) < 0 then
              begin
                AllCovered := False;
                Break;
              end;
            if AllCovered then
              Exit(True);
          end;
        end;
      end;
    end;
  finally
    Pats.Free;
  end;
end;

procedure TDelSafeBorrowChecker.MarkScopeLocalsInitialized;
var
  S: TBorrowScope;
  I: Integer;
  V: TBorrowVarInfo;
begin
  S := FCurrentScope;
  while Assigned(S) do
  begin
    for I := 0 to S.FVars.Count - 1 do
    begin
      V := TBorrowVarInfo(S.FVars[I]);
      if Assigned(V) and V.IsLocalStorage and (V.State = vsUninitialized) then
        V.State := vsOwned;
    end;
    S := S.FParent;
  end;
end;

function TDelSafeBorrowChecker.IsPrimitiveType(const AType: string): Boolean;
var
  T: string;
  Sym: TSymbol;
  I, OfPos: Integer;
begin
  T := ResolveAliasType(AType);
  if (FCurrentGenericParam <> '') and SameText(T, FCurrentGenericParam) then
    Exit(False);
  if (T = 'Int8') or (T = 'Int16') or (T = 'Int32') or (T = 'Int64') or
     (T = 'UInt8') or (T = 'UInt16') or (T = 'UInt32') or (T = 'UInt64') or
     (T = 'USize') or (T = 'ISize') or
     (T = 'CChar') or (T = 'CShort') or (T = 'CInt') or (T = 'CUInt') or
     (T = 'CLong') or (T = 'CULong') or
     (T = 'Float32') or (T = 'Float64') or (T = 'Bool') or (T = 'Char') or
     (T = 'Pointer') or (T = 'CStr') or (Pos('^', T) = 1) or (Pos('fn(', T) = 1) or
     (Pos('cfn(', T) = 1) or (Pos('Span<', T) = 1) or (Pos('ReadOnlySpan<', T) = 1) or (Pos('Slice<', T) = 1) or
     (T = 'IntLiteral') or (T = 'FloatLiteral') then
    Exit(True);

  if (Pos('Task<', T) = 1) or (Pos('Channel<', T) = 1) then
    Exit(True);

  if (Pos('Box<', T) = 1) or (Pos('array of ', T) = 1) or (Pos('map[', T) = 1) or (T = 'String') then
    Exit(False);

  if Pos('array[', LowerCase(T)) = 1 then
  begin
    OfPos := Pos(' of ', LowerCase(T));
    if OfPos > 0 then
      Exit(IsPrimitiveType(Trim(Copy(T, OfPos + 4, Length(T)))));
  end;

  if Assigned(FSymbols) then
  begin
    Sym := FSymbols.ResolveTypeSymbol(T);
    if Assigned(Sym) and (Sym.Kind = skType) and Assigned(Sym.Node) then
    begin
      if (Sym.Node is TASTEnumDecl) then
        Exit(not TASTEnumDecl(Sym.Node).HasPayload);
      if (Sym.Node is TASTSubrangeDecl) or (Sym.Node is TASTSetDecl) then
        Exit(True);
      if (Sym.Node is TASTRecordDecl) then
        Exit(TASTRecordDecl(Sym.Node).IsUnion);
      if (Sym.Node is TASTMapDecl) then
        Exit(False);
      if (Sym.Node is TASTArrayDecl) then
        Exit(TASTArrayDecl(Sym.Node).Dims.Count > 0);
    end;
  end;

  if Assigned(FModule) then
  begin
    for I := 0 to FModule.Types.Count - 1 do
    begin
      if (TASTNode(FModule.Types[I]) is TASTEnumDecl) and SameText(TASTEnumDecl(FModule.Types[I]).Name, T) then
        Exit(not TASTEnumDecl(FModule.Types[I]).HasPayload);
      if (TASTNode(FModule.Types[I]) is TASTSubrangeDecl) and SameText(TASTSubrangeDecl(FModule.Types[I]).Name, T) then
        Exit(True);
      if (TASTNode(FModule.Types[I]) is TASTSetDecl) and SameText(TASTSetDecl(FModule.Types[I]).Name, T) then
        Exit(True);
      if (TASTNode(FModule.Types[I]) is TASTRecordDecl) and SameText(TASTRecordDecl(FModule.Types[I]).Name, T) then
        Exit(TASTRecordDecl(FModule.Types[I]).IsUnion);
    end;
  end;

  Result := False;
end;

function TDelSafeBorrowChecker.ExtractFieldRoot(Expr: TASTExpr; out RootId: TASTIdentifierExpr; out FieldPath: string): Boolean;
var
  Cur: TASTExpr;
  Acc: TASTMemberAccessExpr;
begin
  Result := False;
  RootId := nil;
  FieldPath := '';
  if not (Expr is TASTMemberAccessExpr) then Exit;

  Cur := Expr;
  while Cur is TASTMemberAccessExpr do
  begin
    Acc := TASTMemberAccessExpr(Cur);
    if FieldPath = '' then
      FieldPath := Acc.Member
    else
      FieldPath := Acc.Member + '.' + FieldPath;
    Cur := Acc.Target;
  end;

  if Cur is TASTIdentifierExpr then
  begin
    RootId := TASTIdentifierExpr(Cur);
    Result := True;
  end;
end;

function TDelSafeBorrowChecker.GetFieldType(const RecType, FieldPath: string): string;
var
  CurType, Seg, Rest: string;
  P, I: Integer;
  Sym: TSymbol;
  RecDecl: TASTRecordDecl;
begin
  Result := '';
  CurType := ResolveAliasType(RecType);
  Rest := FieldPath;
  while (Rest <> '') and (CurType <> '') do
  begin
    P := Pos('.', Rest);
    if P > 0 then
    begin
      Seg := Copy(Rest, 1, P - 1);
      Rest := Copy(Rest, P + 1, Length(Rest));
    end
    else
    begin
      Seg := Rest;
      Rest := '';
    end;

    RecDecl := nil;
    if Assigned(FSymbols) then
    begin
      Sym := FSymbols.ResolveTypeSymbol(CurType);
      if Assigned(Sym) and (Sym.Node is TASTRecordDecl) then
        RecDecl := TASTRecordDecl(Sym.Node);
    end;
    if (not Assigned(RecDecl)) and Assigned(FModule) then
    begin
      for I := 0 to FModule.Types.Count - 1 do
        if (TASTNode(FModule.Types[I]) is TASTRecordDecl) and
           SameText(TASTRecordDecl(FModule.Types[I]).Name, CurType) then
        begin
          RecDecl := TASTRecordDecl(FModule.Types[I]);
          Break;
        end;
    end;

    if not Assigned(RecDecl) then Exit('');
    CurType := '';
    for I := 0 to RecDecl.Fields.Count - 1 do
    begin
      if SameText(TASTRecordField(RecDecl.Fields[I]).Name, Seg) then
      begin
        CurType := ResolveAliasType(TASTRecordField(RecDecl.Fields[I]).TypeName);
        Break;
      end;
    end;
  end;
  Result := CurType;
end;

function TDelSafeBorrowChecker.FieldsConflict(const A, B: string): Boolean;
var
  LA, LB: string;
begin
  if (A = '') or (B = '') then Exit(True);
  LA := LowerCase(A);
  LB := LowerCase(B);
  if LA = LB then Exit(True);
  Result := (Pos(LA + '.', LB) = 1) or (Pos(LB + '.', LA) = 1);
end;

function TDelSafeBorrowChecker.HasFieldConflict(List: TStringList; const FieldPath: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  if not Assigned(List) then Exit;
  for I := 0 to List.Count - 1 do
    if FieldsConflict(List[I], FieldPath) then
      Exit(True);
end;

procedure TDelSafeBorrowChecker.ClearSubFields(List: TStringList; const FieldPath: string);
var
  I: Integer;
begin
  if not Assigned(List) then Exit;
  for I := List.Count - 1 downto 0 do
    if FieldsConflict(List[I], FieldPath) and
       (SameText(List[I], FieldPath) or (Pos(LowerCase(FieldPath) + '.', LowerCase(List[I])) = 1)) then
      List.Delete(I);
end;

procedure TDelSafeBorrowChecker.PushBorrowOp(VarInfo: TBorrowVarInfo; Access: TAccessKind; const FieldPath: string);
var
  N: Integer;
begin
  N := Length(FBorrowOps);
  SetLength(FBorrowOps, N + 1);
  FBorrowOps[N].VarInfo := VarInfo;
  FBorrowOps[N].Access := Access;
  FBorrowOps[N].FieldPath := FieldPath;
end;

procedure TDelSafeBorrowChecker.ReleaseBorrowsTo(TargetLen: Integer);
var
  I, Idx: Integer;
  Op: TBorrowOp;
begin
  while Length(FBorrowOps) > TargetLen do
  begin
    I := High(FBorrowOps);
    Op := FBorrowOps[I];
    SetLength(FBorrowOps, I);
    if Assigned(Op.VarInfo) then
    begin
      if Op.FieldPath = '' then
      begin
        if Op.Access = accBorrowShared then
        begin
          if Op.VarInfo.SharedBorrowCount > 0 then
            Dec(Op.VarInfo.SharedBorrowCount);
        end
        else if Op.Access = accBorrowMut then
        begin
          if Op.VarInfo.State = vsBorrowedMut then
            Op.VarInfo.State := vsOwned;
        end;
      end
      else
      begin
        if Op.Access = accBorrowShared then
        begin
          Idx := Op.VarInfo.SharedBorrowFields.IndexOf(Op.FieldPath);
          if Idx >= 0 then Op.VarInfo.SharedBorrowFields.Delete(Idx);
        end
        else if Op.Access = accBorrowMut then
        begin
          Idx := Op.VarInfo.MutBorrowFields.IndexOf(Op.FieldPath);
          if Idx >= 0 then Op.VarInfo.MutBorrowFields.Delete(Idx);
        end;
      end;
    end;
  end;
end;

procedure TDelSafeBorrowChecker.Error(const ACode, AMsg: string; ALine, ACol: Integer; AMovedLine, AMovedCol: Integer);
begin
  raise EDelSafeBorrowError.Create(ACode, AMsg, ALine, ACol, AMovedLine, AMovedCol);
end;

procedure TDelSafeBorrowChecker.RecordBorrowError(E: EDelSafeBorrowError);
begin
  if (not Assigned(FDiagnostics)) or FDiagnostics.IsFull then Exit;
  FDiagnostics.Add(BuildEnrichedDiagnostic(E.Code, E.Message, FSourceFile, FSourceText,
    E.Line, E.Col, E.MovedLine, E.MovedCol, FModule, FSymbols));
end;

procedure TDelSafeBorrowChecker.CheckExpr(Expr: TASTExpr; Access: TAccessKind);
var
  Id, RootId: TASTIdentifierExpr;
  VarInfo: TBorrowVarInfo;
  MemAcc: TASTMemberAccessExpr;
  Bin: TASTBinaryExpr;
  Un: TASTUnaryExpr;
  Call: TASTCallExpr;
  MExpr: TASTMatchExpr;
  CaseNode: TASTMatchCase;
  FieldPath, FieldType, MutRoot, BorrowOrigin, RetT: string;
  I, J, K, SavedBorrowTop: Integer;
  TgtInfo: TBorrowVarInfo;
  CalleeSym: TSymbol;
  CalleeFunc: TASTFunction;
  FormalOwn: TOwnershipKind;
  PreSnap, ArmSnap, MergedSnap: TBorrowSnapshot;
  HasMergedSnap: Boolean;
begin
  if not Assigned(Expr) then Exit;

  // Simple identifier (variable)
  if Expr is TASTIdentifierExpr then
  begin
    Id := TASTIdentifierExpr(Expr);
    VarInfo := FCurrentScope.Resolve(Id.Name);

    if Assigned(VarInfo) then
    begin
      if VarInfo.InvalidatedBy <> '' then
        Error('E0310', Format('Borrowed view/Span derived from "%s" was invalidated when "%s" was mutated or reallocated',
          [VarInfo.BorrowedFromLocal, VarInfo.InvalidatedBy]), Id.Line, Id.Col);
      if VarInfo.State = vsUninitialized then
        Error('E0381', Format('Use of possibly-uninitialized variable "%s" (assign on all paths or initialize with ":= Default(%s)")',
          [VarInfo.Name, VarInfo.TypeName]), Id.Line, Id.Col);
      // Primitives (Copy trait) are never moved, but mut/shared borrow still checks aliasing
      if VarInfo.IsPrimitive then
      begin
        if Access = accBorrowMut then
        begin
          if VarInfo.State = vsBorrowedMut then
            Error('E0499', Format('Cannot borrow "%s" as mutable more than once at a time', [VarInfo.Name]), Id.Line, Id.Col);
          if VarInfo.SharedBorrowCount > 0 then
            Error('E0502', Format('Cannot borrow "%s" as mutable because it is already borrowed as immutable', [VarInfo.Name]), Id.Line, Id.Col);
          VarInfo.State := vsBorrowedMut;
          PushBorrowOp(VarInfo, accBorrowMut, '');
        end
        else if Access = accBorrowShared then
        begin
          if VarInfo.State = vsBorrowedMut then
            Error('E0502', Format('Cannot borrow "%s" as immutable because it is already borrowed as mutable', [VarInfo.Name]), Id.Line, Id.Col);
          Inc(VarInfo.SharedBorrowCount);
          PushBorrowOp(VarInfo, accBorrowShared, '');
        end;
        Exit;
      end;

      // If the variable (or any non-primitive field of it) was already MOVED, report error E0382
      if (VarInfo.State = vsMoved) or (VarInfo.MovedFields.Count > 0) then
      begin
        Error('E0382', Format('Use of moved value: "%s"', [VarInfo.Name]),
          Id.Line, Id.Col, VarInfo.MovedLine, VarInfo.MovedCol);
      end;

      // Perform state transition according to access kind
      case Access of
        accMove:
          begin
            if (VarInfo.State = vsBorrowedMut) or (VarInfo.SharedBorrowCount > 0) or
               (VarInfo.SharedBorrowFields.Count > 0) or (VarInfo.MutBorrowFields.Count > 0) then
              Error('E0505', Format('Cannot move out of "%s" because it is currently borrowed', [VarInfo.Name]), Id.Line, Id.Col);
            VarInfo.State := vsMoved;
            VarInfo.MovedLine := Id.Line;
            VarInfo.MovedCol := Id.Col;
          end;
        accBorrowShared:
          begin
            if (VarInfo.State = vsBorrowedMut) or (VarInfo.MutBorrowFields.Count > 0) then
              Error('E0502', Format('Cannot borrow "%s" as immutable because it is already borrowed as mutable', [VarInfo.Name]), Id.Line, Id.Col);
            Inc(VarInfo.SharedBorrowCount);
            PushBorrowOp(VarInfo, accBorrowShared, '');
          end;
        accBorrowMut:
          begin
            if (VarInfo.State = vsBorrowedMut) or (VarInfo.MutBorrowFields.Count > 0) then
              Error('E0499', Format('Cannot borrow "%s" as mutable more than once at a time', [VarInfo.Name]), Id.Line, Id.Col);
            if (VarInfo.SharedBorrowCount > 0) or (VarInfo.SharedBorrowFields.Count > 0) then
              Error('E0502', Format('Cannot borrow "%s" as mutable because it is already borrowed as immutable', [VarInfo.Name]), Id.Line, Id.Col);
            VarInfo.State := vsBorrowedMut;
            PushBorrowOp(VarInfo, accBorrowMut, '');
          end;
        accRead:
          begin
            // Plain read
          end;
      end;
    end;
    Exit;
  end;

  // Member access: obj.field (with disjoint field tracking)
  if Expr is TASTMemberAccessExpr then
  begin
    MemAcc := TASTMemberAccessExpr(Expr);
    if ExtractFieldRoot(MemAcc, RootId, FieldPath) then
    begin
      VarInfo := FCurrentScope.Resolve(RootId.Name);
      if Assigned(VarInfo) then
      begin
        if VarInfo.InvalidatedBy <> '' then
          Error('E0310', Format('Borrowed view/Span derived from "%s" was invalidated when "%s" was mutated or reallocated',
            [VarInfo.BorrowedFromLocal, VarInfo.InvalidatedBy]), MemAcc.Line, MemAcc.Col);
        if VarInfo.State = vsUninitialized then
          Error('E0381', Format('Use of possibly-uninitialized variable "%s" before reading "%s.%s" (assign on all paths or initialize with ":= Default(%s)")',
            [VarInfo.Name, VarInfo.Name, FieldPath, VarInfo.TypeName]), MemAcc.Line, MemAcc.Col);
        if VarInfo.State = vsMoved then
          Error('E0382', Format('Use of field "%s.%s" after move of variable "%s"', [VarInfo.Name, FieldPath, VarInfo.Name]),
            MemAcc.Line, MemAcc.Col, VarInfo.MovedLine, VarInfo.MovedCol);
        if HasFieldConflict(VarInfo.MovedFields, FieldPath) then
          Error('E0382', Format('Use of moved field: "%s.%s"', [VarInfo.Name, FieldPath]),
            MemAcc.Line, MemAcc.Col, VarInfo.MovedLine, VarInfo.MovedCol);

        case Access of
          accMove:
            begin
              if (VarInfo.State = vsBorrowedMut) or (VarInfo.SharedBorrowCount > 0) or
                 HasFieldConflict(VarInfo.MutBorrowFields, FieldPath) or
                 HasFieldConflict(VarInfo.SharedBorrowFields, FieldPath) then
                Error('E0505', Format('Cannot move out of "%s.%s" because it is currently borrowed', [VarInfo.Name, FieldPath]), MemAcc.Line, MemAcc.Col);
              FieldType := GetFieldType(VarInfo.TypeName, FieldPath);
              if (FieldType <> '') and (not IsPrimitiveType(FieldType)) then
              begin
                VarInfo.MovedFields.Add(FieldPath);
                if VarInfo.MovedLine = 0 then
                begin
                  VarInfo.MovedLine := MemAcc.Line;
                  VarInfo.MovedCol := MemAcc.Col;
                end;
              end;
            end;
          accBorrowShared:
            begin
              if (VarInfo.State = vsBorrowedMut) or HasFieldConflict(VarInfo.MutBorrowFields, FieldPath) then
                Error('E0502', Format('Cannot borrow "%s.%s" as immutable because it conflicts with an active mutable borrow', [VarInfo.Name, FieldPath]), MemAcc.Line, MemAcc.Col);
              VarInfo.SharedBorrowFields.Add(FieldPath);
              PushBorrowOp(VarInfo, accBorrowShared, FieldPath);
            end;
          accBorrowMut:
            begin
              if (VarInfo.State = vsBorrowedMut) or HasFieldConflict(VarInfo.MutBorrowFields, FieldPath) then
                Error('E0499', Format('Cannot borrow "%s.%s" as mutable more than once at a time', [VarInfo.Name, FieldPath]), MemAcc.Line, MemAcc.Col);
              if (VarInfo.SharedBorrowCount > 0) or HasFieldConflict(VarInfo.SharedBorrowFields, FieldPath) then
                Error('E0502', Format('Cannot borrow "%s.%s" as mutable because it conflicts with an active immutable borrow', [VarInfo.Name, FieldPath]), MemAcc.Line, MemAcc.Col);
              VarInfo.MutBorrowFields.Add(FieldPath);
              PushBorrowOp(VarInfo, accBorrowMut, FieldPath);
            end;
          accRead:
            begin
              if (VarInfo.State = vsBorrowedMut) or HasFieldConflict(VarInfo.MutBorrowFields, FieldPath) then
                Error('E0502', Format('Cannot read "%s.%s" while a mutable borrow is active', [VarInfo.Name, FieldPath]), MemAcc.Line, MemAcc.Col);
            end;
        end;
        Exit;
      end;
    end;
    CheckExpr(MemAcc.Target, accRead);
    Exit;
  end;

  // Function Call
  if Expr is TASTCallExpr then
  begin
    Call := TASTCallExpr(Expr);
    SavedBorrowTop := Length(FBorrowOps);
    try
      if Assigned(Call.CalleeExpr) then
        CheckExpr(Call.CalleeExpr, accRead);
      if (SameText(Call.Callee, 'Free') or SameText(Call.Callee, 'Dispose')) and (Call.Args.Count = 1) then
      begin
        CheckExpr(TASTCallArg(Call.Args[0]).Expr, accMove);
        MarkViewsInvalidatedBy(GetRootVarName(TASTCallArg(Call.Args[0]).Expr));
      end
      else
      begin
        CalleeFunc := nil;
        if (Call.Callee <> '') and Assigned(FSymbols) then
        begin
          CalleeSym := FSymbols.Resolve(Call.Callee);
          if Assigned(CalleeSym) and (CalleeSym.Kind = skFunction) and
             Assigned(CalleeSym.Node) and (CalleeSym.Node is TASTFunction) then
            CalleeFunc := TASTFunction(CalleeSym.Node);
        end;
        for I := 0 to Call.Args.Count - 1 do
        begin
          FormalOwn := owNone;
          if Assigned(CalleeFunc) and (I < CalleeFunc.Params.Count) then
            FormalOwn := TASTParam(CalleeFunc.Params[I]).Ownership;
          CheckCallArg(TASTCallArg(Call.Args[I]), Call.Callee, FormalOwn);
        end;
        if (SameText(Call.Callee, 'Push') or SameText(Call.Callee, 'Pop') or
            SameText(Call.Callee, 'Clear') or SameText(Call.Callee, 'Insert') or
            SameText(Call.Callee, 'Delete') or SameText(Call.Callee, 'SetLength')) and
           (Call.Args.Count >= 1) then
          MarkViewsInvalidatedBy(GetRootVarName(TASTCallArg(Call.Args[0]).Expr));
        for J := 0 to Call.Args.Count - 1 do
        begin
          FormalOwn := TASTCallArg(Call.Args[J]).Ownership;
          if (FormalOwn = owNone) and Assigned(CalleeFunc) and (J < CalleeFunc.Params.Count) then
            FormalOwn := TASTParam(CalleeFunc.Params[J]).Ownership;
          if FormalOwn in [owMutBorrow, owOut] then
          begin
            MutRoot := GetRootVarName(TASTCallArg(Call.Args[J]).Expr);
            if MutRoot <> '' then
            begin
              TgtInfo := FCurrentScope.Resolve(MutRoot);
              if Assigned(TgtInfo) and (not TgtInfo.IsLocalStorage) and TypeContainsViewOrPtr(TgtInfo.TypeName) then
              begin
                for K := 0 to Call.Args.Count - 1 do
                begin
                  if K = J then Continue;
                  BorrowOrigin := GetExprLocalBorrowOrigin(TASTCallArg(Call.Args[K]).Expr);
                  if BorrowOrigin <> '' then
                    Error('E0310', Format('Borrowed view derived from local variable "%s" cannot escape through non-local parameter "%s"',
                      [BorrowOrigin, TgtInfo.Name]), Call.Line, Call.Col);
                end;
              end;
            end;
          end;
        end;
      end;
    finally
      ReleaseBorrowsTo(SavedBorrowTop);
    end;
    Exit;
  end;

  if Expr is TASTTupleLiteralExpr then
  begin
    for I := 0 to TASTTupleLiteralExpr(Expr).Elements.Count - 1 do
      CheckExpr(TASTExpr(TASTTupleLiteralExpr(Expr).Elements[I]), accRead);
    Exit;
  end;
  if Expr is TASTRecordWithExpr then
  begin
    CheckExpr(TASTRecordWithExpr(Expr).BaseExpr, accRead);
    for I := 0 to TASTRecordWithExpr(Expr).FieldExprs.Count - 1 do
      CheckExpr(TASTExpr(TASTRecordWithExpr(Expr).FieldExprs[I]), accRead);
    Exit;
  end;

  if Expr is TASTLambdaExpr then
  begin
    RetT := FCurrentReturnType;
    FCurrentReturnType := TASTLambdaExpr(Expr).ReturnType;
    EnterScope;
    try
      for I := 0 to TASTLambdaExpr(Expr).Params.Count - 1 do
      begin
        with TASTParam(TASTLambdaExpr(Expr).Params[I]) do
          FCurrentScope.AddVar(Name, TypeName, vsOwned, Line, Col, IsPrimitiveType(TypeName));
      end;
      if Assigned(TASTLambdaExpr(Expr).BodyExpr) then
        CheckExpr(TASTLambdaExpr(Expr).BodyExpr, accRead)
      else
        for I := 0 to TASTLambdaExpr(Expr).BodyStmts.Count - 1 do
          CheckStmt(TASTStmt(TASTLambdaExpr(Expr).BodyStmts[I]));
    finally
      LeaveScope;
      FCurrentReturnType := RetT;
    end;
    Exit;
  end;

  // Binary Operation
  if Expr is TASTBinaryExpr then
  begin
    Bin := TASTBinaryExpr(Expr);
    CheckExpr(Bin.Left, accRead);
    CheckExpr(Bin.Right, accRead);
    Exit;
  end;

  // Unary Operation
  if Expr is TASTUnaryExpr then
  begin
    Un := TASTUnaryExpr(Expr);
    if Un.Op = '@' then
    begin
      MutRoot := GetRootVarName(Un.Expr);
      if MutRoot <> '' then
      begin
        TgtInfo := FCurrentScope.Resolve(MutRoot);
        if Assigned(TgtInfo) and (TgtInfo.State = vsUninitialized) then
          TgtInfo.State := vsOwned;
      end;
    end;
    CheckExpr(Un.Expr, accRead);
    Exit;
  end;

  // Type Cast ("as")
  if Expr is TASTCastExpr then
  begin
    CheckExpr(TASTCastExpr(Expr).Expr, accRead);
    Exit;
  end;

  // Await and Spawn
  if Expr is TASTAwaitExpr then
  begin
    CheckExpr(TASTAwaitExpr(Expr).Expr, accRead);
    Exit;
  end;
  if Expr is TASTSpawnExpr then
  begin
    for I := 0 to TASTSpawnExpr(Expr).CaptureExprs.Count - 1 do
      if Assigned(TASTSpawnExpr(Expr).CaptureExprs[I]) then
      begin
        if (I < TASTSpawnExpr(Expr).CaptureByRef.Count) and (TASTSpawnExpr(Expr).CaptureByRef[I] = '1') then
          CheckExpr(TASTExpr(TASTSpawnExpr(Expr).CaptureExprs[I]), accBorrowMut)
        else
          CheckExpr(TASTExpr(TASTSpawnExpr(Expr).CaptureExprs[I]), accRead);
      end;
    CheckExpr(TASTSpawnExpr(Expr).CallExpr, accRead);
    Exit;
  end;

  // Array Indexing
  if Expr is TASTIndexExpr then
  begin
    if Access = accMove then
      CheckExpr(TASTIndexExpr(Expr).Target, accRead)
    else
      CheckExpr(TASTIndexExpr(Expr).Target, Access);
    for I := 0 to TASTIndexExpr(Expr).Indices.Count - 1 do
      CheckExpr(TASTExpr(TASTIndexExpr(Expr).Indices[I]), accRead);
    Exit;
  end;

  // Set Literal
  if Expr is TASTSetLiteralExpr then
  begin
    for I := 0 to TASTSetLiteralExpr(Expr).Elements.Count - 1 do
      CheckExpr(TASTExpr(TASTSetLiteralExpr(Expr).Elements[I]), accRead);
    Exit;
  end;

  // Map Literal
  if Expr is TASTMapLiteralExpr then
  begin
    for I := 0 to TASTMapLiteralExpr(Expr).Keys.Count - 1 do
    begin
      CheckExpr(TASTExpr(TASTMapLiteralExpr(Expr).Keys[I]), accRead);
      CheckExpr(TASTExpr(TASTMapLiteralExpr(Expr).Values[I]), accRead);
    end;
    Exit;
  end;

  if Expr is TASTIfExpr then
  begin
    CheckExpr(TASTIfExpr(Expr).Condition, accRead);
    PreSnap := CaptureSnapshot;
    SetLength(ArmSnap, 0);
    try
      CheckExpr(TASTIfExpr(Expr).ThenExpr, Access);
      ArmSnap := CaptureSnapshot;
      RestoreSnapshot(PreSnap);
      CheckExpr(TASTIfExpr(Expr).ElseExpr, Access);
      MergeSnapshotIntoCurrent(ArmSnap);
    finally
      FreeSnapshot(ArmSnap);
      FreeSnapshot(PreSnap);
    end;
    Exit;
  end;

  if Expr is TASTMatchExpr then
  begin
    MExpr := TASTMatchExpr(Expr);
    CheckExpr(MExpr.Expr, accBorrowShared);
    PreSnap := CaptureSnapshot;
    SetLength(MergedSnap, 0);
    SetLength(ArmSnap, 0);
    HasMergedSnap := False;
    try
      for I := 0 to MExpr.Cases.Count - 1 do
      begin
        CaseNode := TASTMatchCase(MExpr.Cases[I]);
        RestoreSnapshot(PreSnap);
        EnterScope;
        try
          if CaseNode.Pattern.Bindings.Count > 0 then
          begin
            for SavedBorrowTop := 0 to CaseNode.Pattern.Bindings.Count - 1 do
              if CaseNode.Pattern.Bindings[SavedBorrowTop] <> '_' then
                FCurrentScope.AddVar(CaseNode.Pattern.Bindings[SavedBorrowTop], '', vsOwned, CaseNode.Line, CaseNode.Col, False, True, False);
          end
          else if (CaseNode.Pattern.SubPattern <> '') and (CaseNode.Pattern.SubPattern <> '_') then
            FCurrentScope.AddVar(CaseNode.Pattern.SubPattern, '', vsOwned, CaseNode.Line, CaseNode.Col, False, True, False);
          if Assigned(CaseNode.Guard) then
            CheckExpr(CaseNode.Guard, accRead);
          if Assigned(CaseNode.ValueExpr) then
            CheckExpr(CaseNode.ValueExpr, Access);
        finally
          LeaveScope;
        end;
        ArmSnap := CaptureSnapshot;
        try
          if not HasMergedSnap then
          begin
            MergedSnap := CloneSnapshot(ArmSnap);
            HasMergedSnap := True;
          end
          else
          begin
            RestoreSnapshot(MergedSnap);
            MergeSnapshotIntoCurrent(ArmSnap);
            FreeSnapshot(MergedSnap);
            MergedSnap := CaptureSnapshot;
          end;
        finally
          FreeSnapshot(ArmSnap);
        end;
      end;
      if HasMergedSnap then
        RestoreSnapshot(MergedSnap);
    finally
      FreeSnapshot(MergedSnap);
      FreeSnapshot(PreSnap);
    end;
    Exit;
  end;
end;

procedure TDelSafeBorrowChecker.CheckCallArg(Arg: TASTCallArg; const CalleeName: string; FormalOwn: TOwnershipKind);
var
  Access: TAccessKind;
  EffOwn: TOwnershipKind;
  RootN: string;
  V: TBorrowVarInfo;
begin
  EffOwn := Arg.Ownership;
  if EffOwn = owNone then
    EffOwn := FormalOwn;

  case EffOwn of
    owTake: Access := accMove;
    owBorrow: Access := accBorrowShared;
    owMutBorrow, owOut: Access := accBorrowMut;
  else
    Access := accRead;
  end;

  if (EffOwn = owOut) or
     ((EffOwn = owMutBorrow) and
      (SameText(CalleeName, 'SetLength') or SameText(CalleeName, 'Push') or
       SameText(CalleeName, 'Insert') or SameText(CalleeName, 'MutexDestroy') or
       SameText(CalleeName, 'AtomicDestroy'))) then
  begin
    RootN := GetRootVarName(Arg.Expr);
    if RootN <> '' then
    begin
      V := FCurrentScope.Resolve(RootN);
      if Assigned(V) and (V.State = vsUninitialized) then
        V.State := vsOwned;
    end;
  end
  else if EffOwn = owMutBorrow then
  begin
    RootN := GetRootVarName(Arg.Expr);
    if RootN <> '' then
    begin
      V := FCurrentScope.Resolve(RootN);
      if Assigned(V) and (not V.IsPrimitive) and (V.State = vsUninitialized) then
        V.State := vsOwned;
    end;
  end;

  CheckExpr(Arg.Expr, Access);
end;

function TDelSafeBorrowChecker.CheckStmtList(List: TASTNodeList): Boolean;
var
  I: Integer;
begin
  Result := False;
  if not Assigned(List) then Exit;
  for I := 0 to List.Count - 1 do
  begin
    if CheckStmtFlow(TASTStmt(List[I])) then
    begin
      Result := True;
      Exit;
    end;
  end;
end;

procedure TDelSafeBorrowChecker.CheckLoopBody(Body: TASTNodeList; CondAfter: TASTExpr; IsRepeatLoop: Boolean;
  LoopLine, LoopCol: Integer; out OutLoopDiv: Boolean);
var
  PreLoopSnap: TBorrowSnapshot;
  BodyDiv: Boolean;
  I, K, TopIdx, ErrL, ErrC: Integer;
  V: TBorrowVarInfo;
  MovedOnIter: Boolean;
begin
  OutLoopDiv := False;
  PreLoopSnap := CaptureSnapshot;
  PushLoopFrame;
  try
    BodyDiv := CheckStmtList(Body);
    if (not BodyDiv) and Assigned(CondAfter) then
    begin
      CheckExpr(CondAfter, accRead);
      ReleaseBorrowsTo(0);
      if Assigned(FCurrentScope) then
        FCurrentScope.ReleaseTemporaryBorrows;
    end;

    TopIdx := High(FBreakSnapStack);
    // Soundness check: outer non-primitive variable moved along back-edge (normal body end or continue)
    for I := 0 to High(PreLoopSnap) do
    begin
      V := PreLoopSnap[I].VarInfo;
      if (PreLoopSnap[I].State <> vsOwned) or (not Assigned(V)) or V.IsPrimitive then
        Continue;
      MovedOnIter := False;
      ErrL := LoopLine;
      ErrC := LoopCol;
      if (not BodyDiv) and ((V.State = vsMoved) or (V.MovedFields.Count > 0)) then
      begin
        MovedOnIter := True;
        if V.MovedLine > 0 then
        begin
          ErrL := V.MovedLine;
          ErrC := V.MovedCol;
        end;
      end;
      if (not MovedOnIter) and (TopIdx >= 0) and (TopIdx <= High(FContinueSnapStack)) then
      begin
        for K := 0 to High(FContinueSnapStack[TopIdx]) do
        begin
          if (I <= High(FContinueSnapStack[TopIdx][K])) and
             (FContinueSnapStack[TopIdx][K][I].VarInfo = V) and
             ((FContinueSnapStack[TopIdx][K][I].State = vsMoved) or
              (Assigned(FContinueSnapStack[TopIdx][K][I].MovedFields) and (FContinueSnapStack[TopIdx][K][I].MovedFields.Count > 0))) then
          begin
            MovedOnIter := True;
            if FContinueSnapStack[TopIdx][K][I].MovedLine > 0 then
            begin
              ErrL := FContinueSnapStack[TopIdx][K][I].MovedLine;
              ErrC := FContinueSnapStack[TopIdx][K][I].MovedCol;
            end;
            Break;
          end;
        end;
      end;
      if MovedOnIter then
        Error('E0382', Format('Variable "%s" moved inside loop body may be used again on the next iteration', [V.Name]),
          ErrL, ErrC, ErrL, ErrC);
    end;

    // Post-loop borrow state: restore pre-loop state (unless repeat..until ran to normal condition exit) and merge break paths
    if IsRepeatLoop and (not BodyDiv) then
    begin
      // Keep end-of-body state and merge any break snapshots
    end
    else
    begin
      RestoreSnapshot(PreLoopSnap);
      if IsRepeatLoop and BodyDiv and ((TopIdx < 0) or (Length(FBreakSnapStack[TopIdx]) = 0)) then
        OutLoopDiv := True;
    end;

    if TopIdx >= 0 then
      for K := 0 to High(FBreakSnapStack[TopIdx]) do
        MergeSnapshotIntoCurrent(FBreakSnapStack[TopIdx][K]);
  finally
    PopLoopFrame;
    FreeSnapshot(PreLoopSnap);
  end;
end;

function TDelSafeBorrowChecker.CheckStmtFlow(Stmt: TASTStmt): Boolean;
var
  Assign: TASTAssignStmt;
  IfStmt: TASTIfStmt;
  WhileStmt: TASTWhileStmt;
  ForStmt: TASTForStmt;
  RepeatStmt: TASTRepeatStmt;
  MatchStmt: TASTMatchStmt;
  CaseNode: TASTMatchCase;
  Ret: TASTReturnStmt;
  CallStmt: TASTCallStmt;
  VarDecl: TASTVarDecl;
  VarInfo: TBorrowVarInfo;
  RootId: TASTIdentifierExpr;
  RootName, FieldPath, BorrowOrigin: string;
  I, J: Integer;
  PreSnap, ThenSnap, ElseSnap, ArmSnap, MergedSnap, TrySnap, ExceptSnap: TBorrowSnapshot;
  ThenDiv, ElseDiv, TryDiv, ExceptDiv, CaseDiv, HasWildcard, AnyNonDiv, LoopDiv: Boolean;
begin
  Result := False;
  if not Assigned(Stmt) then Exit;

  if Stmt is TASTAssignStmt then
  begin
    Assign := TASTAssignStmt(Stmt);
    if (Assign.Target is TASTIdentifierExpr) and (TASTIdentifierExpr(Assign.Target).Name = '_') then
    begin
      CheckExpr(Assign.Expr, accRead);
      Exit;
    end;
    CheckExpr(Assign.Expr, accRead);
    BorrowOrigin := GetExprLocalBorrowOrigin(Assign.Expr);
    if BorrowOrigin <> '' then
    begin
      RootName := GetRootVarName(Assign.Target);
      if RootName <> '' then
      begin
        VarInfo := FCurrentScope.Resolve(RootName);
        if Assigned(VarInfo) and (not VarInfo.IsLocalStorage) then
          Error('E0310', Format('Borrowed reference derived from local variable "%s" escapes via "%s"', [BorrowOrigin, VarInfo.Name]),
            Assign.Line, Assign.Col);
      end;
    end;
    // Assigning to a variable or field reinitializes ownership if previously moved
    if Assign.Target is TASTIdentifierExpr then
    begin
      VarInfo := FCurrentScope.Resolve(TASTIdentifierExpr(Assign.Target).Name);
      if Assigned(VarInfo) then
      begin
        if (Pos('array of ', VarInfo.TypeName) = 1) or (VarInfo.TypeName = 'String') then
          MarkViewsInvalidatedBy(VarInfo.Name);
        VarInfo.State := vsOwned;
        VarInfo.MovedFields.Clear;
        VarInfo.BorrowedFromLocal := BorrowOrigin;
        VarInfo.InvalidatedBy := '';
      end;
    end
    else if ExtractFieldRoot(Assign.Target, RootId, FieldPath) then
    begin
      VarInfo := FCurrentScope.Resolve(RootId.Name);
      if Assigned(VarInfo) then
      begin
        if VarInfo.State = vsUninitialized then
          VarInfo.State := vsOwned;
        if VarInfo.State <> vsMoved then
          ClearSubFields(VarInfo.MovedFields, FieldPath);
        if (BorrowOrigin <> '') and (VarInfo.BorrowedFromLocal = '') then
          VarInfo.BorrowedFromLocal := BorrowOrigin;
      end;
    end
    else
    begin
      if Assign.Target is TASTIndexExpr then
      begin
        RootName := GetRootVarName(Assign.Target);
        if RootName <> '' then
        begin
          VarInfo := FCurrentScope.Resolve(RootName);
          if Assigned(VarInfo) and (VarInfo.State = vsUninitialized) then
            VarInfo.State := vsOwned;
        end;
      end;
      CheckExpr(Assign.Target, accRead);
      if BorrowOrigin <> '' then
      begin
        RootName := GetRootVarName(Assign.Target);
        if RootName <> '' then
        begin
          VarInfo := FCurrentScope.Resolve(RootName);
          if Assigned(VarInfo) and (VarInfo.BorrowedFromLocal = '') then
            VarInfo.BorrowedFromLocal := BorrowOrigin;
        end;
      end;
    end;
  end
  else if Stmt is TASTCallStmt then
  begin
    CallStmt := TASTCallStmt(Stmt);
    CheckExpr(CallStmt.CallExpr, accRead);
    Result := IsDivergingCall(CallStmt.CallExpr);
  end
  else if Stmt is TASTIfStmt then
  begin
    IfStmt := TASTIfStmt(Stmt);
    CheckExpr(IfStmt.Condition, accRead);
    ReleaseBorrowsTo(0);
    if Assigned(FCurrentScope) then
      FCurrentScope.ReleaseTemporaryBorrows;

    PreSnap := CaptureSnapshot;
    SetLength(ThenSnap, 0);
    SetLength(ElseSnap, 0);
    try
      EnterScope;
      try
        ThenDiv := CheckStmtList(IfStmt.ThenBranch);
      finally
        LeaveScope;
      end;
      ThenSnap := CaptureSnapshot;

      RestoreSnapshot(PreSnap);
      if IfStmt.ElseBranch.Count > 0 then
      begin
        EnterScope;
        try
          ElseDiv := CheckStmtList(IfStmt.ElseBranch);
        finally
          LeaveScope;
        end;
        ElseSnap := CaptureSnapshot;

        if ThenDiv and ElseDiv then
        begin
          RestoreSnapshot(PreSnap);
          Result := True;
        end
        else if ThenDiv and (not ElseDiv) then
        begin
          RestoreSnapshot(ElseSnap);
        end
        else if (not ThenDiv) and ElseDiv then
        begin
          RestoreSnapshot(ThenSnap);
        end
        else
        begin
          RestoreSnapshot(ThenSnap);
          MergeSnapshotIntoCurrent(ElseSnap);
        end;
      end
      else
      begin
        if ThenDiv then
          RestoreSnapshot(PreSnap)
        else
        begin
          RestoreSnapshot(PreSnap);
          MergeSnapshotIntoCurrent(ThenSnap);
        end;
      end;
    finally
      FreeSnapshot(ElseSnap);
      FreeSnapshot(ThenSnap);
      FreeSnapshot(PreSnap);
    end;
  end
  else if Stmt is TASTWhileStmt then
  begin
    WhileStmt := TASTWhileStmt(Stmt);
    CheckExpr(WhileStmt.Condition, accRead);
    ReleaseBorrowsTo(0);
    if Assigned(FCurrentScope) then
      FCurrentScope.ReleaseTemporaryBorrows;
    EnterScope;
    try
      CheckLoopBody(WhileStmt.Body, nil, False, WhileStmt.Line, WhileStmt.Col, LoopDiv);
    finally
      LeaveScope;
    end;
  end
  else if Stmt is TASTForStmt then
  begin
    ForStmt := TASTForStmt(Stmt);
    if Assigned(ForStmt.CollectionExpr) then
      CheckExpr(ForStmt.CollectionExpr, accBorrowShared)
    else
    begin
      CheckExpr(ForStmt.StartExpr, accRead);
      CheckExpr(ForStmt.EndExpr, accRead);
    end;
    ReleaseBorrowsTo(0);
    if Assigned(FCurrentScope) then
      FCurrentScope.ReleaseTemporaryBorrows;
    EnterScope;
    try
      if Assigned(ForStmt.CollectionExpr) then
      begin
        FCurrentScope.AddVar(ForStmt.VarName, '', vsOwned, ForStmt.Line, ForStmt.Col, True);
        if ForStmt.ValVarName <> '' then
          FCurrentScope.AddVar(ForStmt.ValVarName, '', vsOwned, ForStmt.Line, ForStmt.Col, True);
      end
      else
      begin
        VarInfo := FCurrentScope.Resolve(ForStmt.VarName);
        if Assigned(VarInfo) and (VarInfo.State = vsUninitialized) then
          VarInfo.State := vsOwned;
      end;
      CheckLoopBody(ForStmt.Body, nil, False, ForStmt.Line, ForStmt.Col, LoopDiv);
    finally
      LeaveScope;
    end;
  end
  else if Stmt is TASTRepeatStmt then
  begin
    RepeatStmt := TASTRepeatStmt(Stmt);
    EnterScope;
    try
      CheckLoopBody(RepeatStmt.Body, RepeatStmt.Condition, True, RepeatStmt.Line, RepeatStmt.Col, LoopDiv);
    finally
      LeaveScope;
    end;
    if LoopDiv then Result := True;
  end
  else if Stmt is TASTBreakStmt then
  begin
    RecordBreakSnap;
    Result := True;
  end
  else if Stmt is TASTContinueStmt then
  begin
    RecordContinueSnap;
    Result := True;
  end
  else if Stmt is TASTYieldStmt then
  begin
    // Thread yield: no borrow state transition
  end
  else if Stmt is TASTExprStmt then
  begin
    if Assigned(TASTExprStmt(Stmt).Expr) then
    begin
      CheckExpr(TASTExprStmt(Stmt).Expr, accRead);
      if TASTExprStmt(Stmt).Expr is TASTCallExpr then
        Result := IsDivergingCall(TASTCallExpr(TASTExprStmt(Stmt).Expr));
    end;
  end
  else if Stmt is TASTReturnStmt then
  begin
    Ret := TASTReturnStmt(Stmt);
    if Assigned(Ret.Expr) then
    begin
      CheckExpr(Ret.Expr, accMove);
      if (FCurrentReturnType = '') or TypeContainsViewOrPtr(FCurrentReturnType) then
      begin
        BorrowOrigin := GetExprLocalBorrowOrigin(Ret.Expr);
        if BorrowOrigin <> '' then
          Error('E0310', Format('Cannot return borrowed reference/pointer/Span derived from local variable "%s" — it would dangle after return', [BorrowOrigin]),
            Ret.Line, Ret.Col);
      end;
    end;
    Result := True;
  end
  else if Stmt is TASTAsmStmt then
  begin
    // Assembly block: low-level instructions may write any local variables
    MarkScopeLocalsInitialized;
  end
  else if Stmt is TASTDeferStmt then
  begin
    if Assigned(TASTDeferStmt(Stmt).Stmt) then
      CheckStmtFlow(TASTDeferStmt(Stmt).Stmt);
  end
  else if Stmt is TASTTryStmt then
  begin
    PreSnap := CaptureSnapshot;
    SetLength(TrySnap, 0);
    SetLength(ExceptSnap, 0);
    try
      EnterScope;
      try
        TryDiv := CheckStmtList(TASTTryStmt(Stmt).TryBody);
      finally
        LeaveScope;
      end;
      TrySnap := CaptureSnapshot;

      RestoreSnapshot(PreSnap);
      EnterScope;
      try
        ExceptDiv := CheckStmtList(TASTTryStmt(Stmt).ExceptBody);
      finally
        LeaveScope;
      end;
      ExceptSnap := CaptureSnapshot;

      if TryDiv and ExceptDiv then
      begin
        RestoreSnapshot(PreSnap);
        Result := True;
      end
      else if TryDiv and (not ExceptDiv) then
        RestoreSnapshot(ExceptSnap)
      else if (not TryDiv) and ExceptDiv then
        RestoreSnapshot(TrySnap)
      else
      begin
        RestoreSnapshot(TrySnap);
        MergeSnapshotIntoCurrent(ExceptSnap);
      end;
    finally
      FreeSnapshot(ExceptSnap);
      FreeSnapshot(TrySnap);
      FreeSnapshot(PreSnap);
    end;
  end
  else if Stmt is TASTRaiseStmt then
  begin
    if Assigned(TASTRaiseStmt(Stmt).Expr) then
      CheckExpr(TASTRaiseStmt(Stmt).Expr, accRead);
    Result := True;
  end
  else if Stmt is TASTVarDeclStmt then
  begin
    for I := 0 to TASTVarDeclStmt(Stmt).Decls.Count - 1 do
    begin
      VarDecl := TASTVarDecl(TASTVarDeclStmt(Stmt).Decls[I]);
      BorrowOrigin := '';
      if Assigned(VarDecl.InitialExpr) then
      begin
        CheckExpr(VarDecl.InitialExpr, accRead);
        BorrowOrigin := GetExprLocalBorrowOrigin(VarDecl.InitialExpr);
      end;
      if Assigned(VarDecl.InitialExpr) or VarDecl.IsUninit or IsAutoInitializedType(VarDecl.TypeName) then
        FCurrentScope.AddVar(VarDecl.Name, VarDecl.TypeName, vsOwned, VarDecl.Line, VarDecl.Col, IsPrimitiveType(VarDecl.TypeName), True, False)
      else
        FCurrentScope.AddVar(VarDecl.Name, VarDecl.TypeName, vsUninitialized, VarDecl.Line, VarDecl.Col, IsPrimitiveType(VarDecl.TypeName), True, False);
      if BorrowOrigin <> '' then
      begin
        VarInfo := FCurrentScope.ResolveLocal(VarDecl.Name);
        if Assigned(VarInfo) then
          VarInfo.BorrowedFromLocal := BorrowOrigin;
      end;
    end;
  end
  else if Stmt is TASTUnsafeStmt then
  begin
    EnterScope;
    try
      Result := CheckStmtList(TASTUnsafeStmt(Stmt).Body);
    finally
      LeaveScope;
    end;
  end
  else if Stmt is TASTMatchStmt then
  begin
    MatchStmt := TASTMatchStmt(Stmt);
    CheckExpr(MatchStmt.Expr, accBorrowShared);
    ReleaseBorrowsTo(0);
    if Assigned(FCurrentScope) then
      FCurrentScope.ReleaseTemporaryBorrows;

    PreSnap := CaptureSnapshot;
    SetLength(MergedSnap, 0);
    SetLength(ArmSnap, 0);
    HasWildcard := False;
    AnyNonDiv := False;
    try
      for I := 0 to MatchStmt.Cases.Count - 1 do
      begin
        CaseNode := TASTMatchCase(MatchStmt.Cases[I]);
        RestoreSnapshot(PreSnap);
        if (CaseNode.Pattern.Value = '_') and (not Assigned(CaseNode.Guard)) then
          HasWildcard := True;
        EnterScope;
        try
          if CaseNode.Pattern.Bindings.Count > 0 then
          begin
            for J := 0 to CaseNode.Pattern.Bindings.Count - 1 do
              if CaseNode.Pattern.Bindings[J] <> '_' then
                FCurrentScope.AddVar(CaseNode.Pattern.Bindings[J], '', vsOwned, CaseNode.Line, CaseNode.Col, False, True, False);
          end
          else if (CaseNode.Pattern.SubPattern <> '') and (CaseNode.Pattern.SubPattern <> '_') then
            FCurrentScope.AddVar(CaseNode.Pattern.SubPattern, '', vsOwned, CaseNode.Line, CaseNode.Col, False, True, False);
          if Assigned(CaseNode.Guard) then
            CheckExpr(CaseNode.Guard, accRead);
          CaseDiv := CheckStmtList(CaseNode.Body);
        finally
          LeaveScope;
        end;
        if not CaseDiv then
        begin
          ArmSnap := CaptureSnapshot;
          try
            if not AnyNonDiv then
            begin
              MergedSnap := CloneSnapshot(ArmSnap);
              AnyNonDiv := True;
            end
            else
            begin
              RestoreSnapshot(MergedSnap);
              MergeSnapshotIntoCurrent(ArmSnap);
              FreeSnapshot(MergedSnap);
              MergedSnap := CaptureSnapshot;
            end;
          finally
            FreeSnapshot(ArmSnap);
          end;
        end;
      end;

      if HasWildcard and (not AnyNonDiv) then
      begin
        RestoreSnapshot(PreSnap);
        Result := True;
      end
      else if AnyNonDiv then
      begin
        RestoreSnapshot(MergedSnap);
        if (not HasWildcard) and (not IsExhaustiveMatchStmt(MatchStmt)) then
          MergeSnapshotIntoCurrent(PreSnap);
      end
      else
        RestoreSnapshot(PreSnap);
    finally
      FreeSnapshot(MergedSnap);
      FreeSnapshot(PreSnap);
    end;
  end;

  ReleaseBorrowsTo(0);
  if Assigned(FCurrentScope) then
    FCurrentScope.ReleaseTemporaryBorrows;
end;

procedure TDelSafeBorrowChecker.CheckStmt(Stmt: TASTStmt);
begin
  CheckStmtFlow(Stmt);
end;

procedure TDelSafeBorrowChecker.CheckFunction(Func: TASTFunction);
var
  I: Integer;
  Param: TASTParam;
  VarDecl: TASTVarDecl;
  VarInfo: TBorrowVarInfo;
  OldGenericParam, OldReturnType, BorrowOrigin: string;
begin
  OldGenericParam := FCurrentGenericParam;
  OldReturnType := FCurrentReturnType;
  FCurrentGenericParam := Func.GenericParam;
  FCurrentReturnType := Func.ReturnType;
  EnterScope;
  try
    // Function parameters
    for I := 0 to Func.Params.Count - 1 do
    begin
      Param := TASTParam(Func.Params[I]);
      FCurrentScope.AddVar(Param.Name, Param.TypeName, vsOwned, Param.Line, Param.Col,
        IsPrimitiveType(Param.TypeName),
        not (Param.Ownership in [owBorrow, owMutBorrow, owOut]),
        Param.Ownership in [owMutBorrow, owOut]);
    end;

    // Extern functions have no statement body
    if Func.IsExtern then
      Exit;

    // Local variables
    for I := 0 to Func.LocalVars.Count - 1 do
    begin
      VarDecl := TASTVarDecl(Func.LocalVars[I]);
      BorrowOrigin := '';
      if Assigned(VarDecl.InitialExpr) then
      begin
        CheckExpr(VarDecl.InitialExpr, accRead);
        BorrowOrigin := GetExprLocalBorrowOrigin(VarDecl.InitialExpr);
      end;
      if Assigned(VarDecl.InitialExpr) or VarDecl.IsUninit or IsAutoInitializedType(VarDecl.TypeName) then
        FCurrentScope.AddVar(VarDecl.Name, VarDecl.TypeName, vsOwned, VarDecl.Line, VarDecl.Col, IsPrimitiveType(VarDecl.TypeName), True, False)
      else
        FCurrentScope.AddVar(VarDecl.Name, VarDecl.TypeName, vsUninitialized, VarDecl.Line, VarDecl.Col, IsPrimitiveType(VarDecl.TypeName), True, False);
      if BorrowOrigin <> '' then
      begin
        VarInfo := FCurrentScope.ResolveLocal(VarDecl.Name);
        if Assigned(VarInfo) then
          VarInfo.BorrowedFromLocal := BorrowOrigin;
      end;
    end;

    // Body statements
    for I := 0 to Func.Body.Count - 1 do
    begin
      try
        if CheckStmtFlow(TASTStmt(Func.Body[I])) then
          Break;
      except
        on E: EDelSafeBorrowError do
        begin
          if not Assigned(FDiagnostics) then raise;
          RecordBorrowError(E);
          if FDiagnostics.IsFull then Exit;
        end;
      end;
    end;
  finally
    LeaveScope;
    FCurrentGenericParam := OldGenericParam;
    FCurrentReturnType := OldReturnType;
  end;
end;

procedure TDelSafeBorrowChecker.CheckProgramBlock(Prog: TASTProgramBlock);
var
  I: Integer;
  VarDecl: TASTVarDecl;
begin
  EnterScope;
  try
    for I := 0 to Prog.LocalVars.Count - 1 do
    begin
      VarDecl := TASTVarDecl(Prog.LocalVars[I]);
      if Assigned(VarDecl.InitialExpr) then
      begin
        try
          CheckExpr(VarDecl.InitialExpr, accRead);
        except
          on E: EDelSafeBorrowError do
          begin
            if not Assigned(FDiagnostics) then raise;
            RecordBorrowError(E);
            if FDiagnostics.IsFull then Exit;
          end;
        end;
      end;
      if Assigned(VarDecl.InitialExpr) or VarDecl.IsUninit or IsAutoInitializedType(VarDecl.TypeName) then
        FCurrentScope.AddVar(VarDecl.Name, VarDecl.TypeName, vsOwned, VarDecl.Line, VarDecl.Col, IsPrimitiveType(VarDecl.TypeName), True, False)
      else
        FCurrentScope.AddVar(VarDecl.Name, VarDecl.TypeName, vsUninitialized, VarDecl.Line, VarDecl.Col, IsPrimitiveType(VarDecl.TypeName), True, False);
    end;

    for I := 0 to Prog.Body.Count - 1 do
    begin
      try
        if CheckStmtFlow(TASTStmt(Prog.Body[I])) then
          Break;
      except
        on E: EDelSafeBorrowError do
        begin
          if not Assigned(FDiagnostics) then raise;
          RecordBorrowError(E);
          if FDiagnostics.IsFull then Exit;
        end;
      end;
    end;
  finally
    LeaveScope;
  end;
end;

procedure TDelSafeBorrowChecker.CheckModule(AModule: TASTModule);
var
  I: Integer;
  Func: TASTFunction;
  VarDecl: TASTVarDecl;
  ModSnap: TBorrowSnapshot;
begin
  FModule := AModule;
  if (FSourceFile = '') and Assigned(AModule) and (AModule.SourceFile <> '') then
    FSourceFile := AModule.SourceFile;
  EnterScope;
  try
    for I := 0 to AModule.ModuleVars.Count - 1 do
    begin
      VarDecl := TASTVarDecl(AModule.ModuleVars[I]);
      if Assigned(VarDecl.InitialExpr) then
      begin
        try
          CheckExpr(VarDecl.InitialExpr, accRead);
        except
          on E: EDelSafeBorrowError do
          begin
            if not Assigned(FDiagnostics) then raise;
            RecordBorrowError(E);
            if FDiagnostics.IsFull then Exit;
          end;
        end;
      end;
      FCurrentScope.AddVar(VarDecl.Name, VarDecl.TypeName, vsOwned, VarDecl.Line, VarDecl.Col, IsPrimitiveType(VarDecl.TypeName), False, False);
    end;

    ModSnap := CaptureSnapshot;
    try
      for I := 0 to AModule.Functions.Count - 1 do
      begin
        Func := TASTFunction(AModule.Functions[I]);
        if (Func.GenericParams.Count = 0) and (Func.GenericParam = '') and (not Func.IsInterfaceDecl) then
        begin
          RestoreSnapshot(ModSnap);
          try
            CheckFunction(Func);
          except
            on E: EDelSafeBorrowError do
            begin
              if not Assigned(FDiagnostics) then raise;
              RecordBorrowError(E);
              if FDiagnostics.IsFull then Exit;
            end;
          end;
        end;
      end;

      RestoreSnapshot(ModSnap);
      for I := 0 to AModule.InitBody.Count - 1 do
      begin
        try
          CheckStmt(TASTStmt(AModule.InitBody[I]));
        except
          on E: EDelSafeBorrowError do
          begin
            if not Assigned(FDiagnostics) then raise;
            RecordBorrowError(E);
            if FDiagnostics.IsFull then Exit;
          end;
        end;
      end;

      for I := 0 to AModule.FiniBody.Count - 1 do
      begin
        try
          CheckStmt(TASTStmt(AModule.FiniBody[I]));
        except
          on E: EDelSafeBorrowError do
          begin
            if not Assigned(FDiagnostics) then raise;
            RecordBorrowError(E);
            if FDiagnostics.IsFull then Exit;
          end;
        end;
      end;

      if Assigned(AModule.ProgramBlock) then
      begin
        RestoreSnapshot(ModSnap);
        try
          CheckProgramBlock(AModule.ProgramBlock);
        except
          on E: EDelSafeBorrowError do
          begin
            if not Assigned(FDiagnostics) then raise;
            RecordBorrowError(E);
          end;
        end;
      end;
    finally
      FreeSnapshot(ModSnap);
    end;
  finally
    LeaveScope;
  end;
end;

end.
