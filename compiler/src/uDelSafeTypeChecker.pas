unit uDelSafeTypeChecker;

{$mode objfpc}{$H+}

// =============================================================================
// uDelSafeTypeChecker — Static Types, Contracts, Generics & Safety Rules
// -----------------------------------------------------------------------------
// Purpose:        Verifies types, contracts, definite init (E0381), @must_use
//                 (E0966), Send/Sync spawn (E0965), packed bitfields (E0967),
//                 errdefer rules (E0968), FFI ABI (E0960), and generics.
// Inputs/Outputs: TASTModule -> type-annotated/monomorphized TASTModule + Errors.
// Used by:        delsafec.lpr, uDelSafeLSP, uDelSafeProfiler
// Docs:           docs/compiler-guide/03_SEMANTICS_SAFETY.md
//
// Section Map:
//   - Intervals & Static Eval : TryEvalConstInt, TryEvalIntInterval, narrowing
//   - Layout, ABI & Bitfields : IsUnionPodType, CheckCAbiBoundaryType, FindBitfieldMember
//   - Generics & Traits       : MonomorphizeFunction, InstantiateGenericRecord
//   - Expression Checking     : CheckExpr, CheckCall, CheckBinary/Unary/Match/Spawn
//   - Stmt & Module Checking  : CheckStmt, CheckAssign, RegisterTypes, CheckModule
// =============================================================================

interface

uses
  SysUtils, Classes,
  uDelSafeAST,
  uDelSafeSymbols,
  uDelSafeDiagnostics;

type
  TIntInterval = record
    HasBounds: Boolean;
    MinVal: Int64;
    MaxVal: Int64;
  end;

  TVarIntervalEntry = record
    Name: string;
    Iv: TIntInterval;
  end;
  TVarIntervalArray = array of TVarIntervalEntry;

  TConstBinding = record
    Name: string;
    IsKnown: Boolean;
    IsBool: Boolean;
    IntVal: Int64;
    BoolVal: Boolean;
    HasInterval: Boolean;
    MinVal: Int64;
    MaxVal: Int64;
  end;
  TConstBindingArray = array of TConstBinding;

  PTraitImplInfo = ^TTraitImplInfo;
  TTraitImplInfo = record
    TargetType: string;
    TraitName: string;
    OriginalMethod: string;
    MangledMethod: string;
  end;

  EDelSafeTypeError = class(Exception)
  public
    Line: Integer;
    Col: Integer;
    Code: string;
    constructor Create(const ACode, AMsg: string; ALine, ACol: Integer);
  end;

  TDelSafeTypeChecker = class
  private
    FSymbols: TSymbolTable;
    FCurrentFunction: TASTFunction;
    FCurrentSourceModule: string;
    FModule: TASTModule;
    FTraitImpls: TFPList;
    FLoopDepth: Integer;
    FUnsafeDepth: Integer;
    FLambdaCounter: Integer;
    FSpawnCounter: Integer;
    FFreestanding: Boolean;
    FTargetBackend: string;
    FInDirectUnionAssignTarget: Boolean;
    FDiagnostics: TDiagnosticsBag;
    FSourceFile: string;
    FSourceText: string;
    FVarIntervals: TVarIntervalArray;

    procedure Error(const ACode, AMsg: string; ALine, ACol: Integer);
    procedure RecordTypeError(E: EDelSafeTypeError);
    procedure CheckFreestandingType(const AType: string; ALine, ACol: Integer);
    procedure CheckCAbiBoundaryType(const AType, RoutineName: string; ALine, ACol: Integer);
    function IsSendSafeType(const AType: string; out Reason: string; Depth: Integer = 0): Boolean;
    function ContainsSyncPrimitiveType(const AType: string; Depth: Integer = 0): Boolean;
    procedure IntersectVarInterval(const AName: string; const Iv: TIntInterval);
    procedure SetVarInterval(const AName: string; const Iv: TIntInterval);
    procedure InvalidateVarInterval(const AName: string);
    procedure ClearMutatedIntervalsInStmts(Stmts: TASTNodeList);
    function TryGetVarInterval(const AName: string; out Iv: TIntInterval): Boolean;
    function CaptureVarIntervals: TVarIntervalArray;
    procedure RestoreVarIntervals(const Snap: TVarIntervalArray);
    procedure ApplyConditionNarrowing(Cond: TASTExpr; Negate: Boolean);
    function IsSpanType(const AType: string; out ElemType: string): Boolean;
    function IsReadOnlySpanType(const AType: string; out ElemType: string): Boolean;
    function ExprUsesTypeLayout(Expr: TASTExpr): Boolean;
    function IsUnionPodType(const AType: string; Depth: Integer = 0): Boolean;
    function IsFreestandingAllowedBuiltin(const AName: string): Boolean;
    function ResolveAliasType(const AType: string): string;
    function ResolveUnderlyingType(const AType: string): string;
    function IsDistinctType(const AType: string; out BaseType: string): Boolean;
    function DistinctHintSuffix(const T1, T2: string): string;
    procedure CheckMustUseDiscarded(Expr: TASTExpr; const RetType: string; ALine, ACol: Integer);
    function IsNumericType(const AType: string): Boolean;
    function IsIntegerType(const AType: string): Boolean;
    function IsAtomicIntType(const AType: string): Boolean;
    function IsAtomicType(const AType: string): Boolean;
    function IsSetType(const AType: string): Boolean;
    function IsDynamicArrayType(const AType: string; out ElemType: string): Boolean;
    function IsArrayType(const AType: string; out ElemType: string; out IsFixed: Boolean; out FirstDim: Integer): Boolean;
    function InferArrayLiteralElemType(SetLit: TASTSetLiteralExpr): string;
    function IsValueOptionType(const AType: string): Boolean;
    function SplitResultTypes(const AType: string; out ValType, ErrType: string): Boolean;
    function IsMapType(const AType: string; out KeyType, ValType: string): Boolean;
    function SplitGenericType(const AType: string; out BaseName: string; Args: TStringList): Boolean;
    function SplitTupleTypes(const AType: string; Elems: TStringList): Boolean;
    function SplitFnType(const AType: string; ParamTypes: TStringList; out RetType: string): Boolean;
    function SplitCFnType(const AType: string; ParamTypes: TStringList; out RetType: string): Boolean;
    function EnsureTupleRecord(ElemTypes: TStringList; ALine, ACol: Integer): string;
    function BuildFuncSignatureType(Func: TASTFunction): string;
    function BuildCFuncSignatureType(Func: TASTFunction): string;
    function MangleTypeName(const AType: string): string;
    function SubstituteGenericType(const AType: string; GenericParams, ConcreteArgs: TStringList): string;
    function NormalizeTypeName(const AType: string): string;
    function InstantiateGenericRecord(RecDecl: TASTRecordDecl; TypeArgs: TStringList; ALine, ACol: Integer): string;
    function UnifyGenericTypes(const FormalType, ActualType: string; GenericParams, Inferred: TStringList): Boolean;
    procedure AnnotateMonadExpr(Expr: TASTExpr; const ExpectedType: string);
    function MergeInferredMonadTypes(const T1, T2: string): string;
    procedure ReorderAndCheckFields(const KindLabel, TargetName: string; Fields: TASTNodeList; Call: TASTCallExpr);
    function TypesAreCompatible(const TargetType, SourceType: string): Boolean;

    function CheckExpr(Expr: TASTExpr): string;
    function CheckLiteral(Lit: TASTLiteralExpr): string;
    function CheckIdentifier(Id: TASTIdentifierExpr): string;
    function CheckMemberAccess(Acc: TASTMemberAccessExpr): string;
    function CheckBinary(Bin: TASTBinaryExpr): string;
    function CheckUnary(Un: TASTUnaryExpr): string;
    function CheckCast(Cast: TASTCastExpr): string;
    function CheckAwait(AwaitExpr: TASTAwaitExpr): string;
    function CheckSpawn(SpawnExpr: TASTSpawnExpr): string;
    procedure CollectSpawnCaptures(SpawnExpr: TASTSpawnExpr);
    function CheckCall(Call: TASTCallExpr): string;
    function CheckIndexExpr(Idx: TASTIndexExpr): string;
    function CheckSetLiteral(SetLit: TASTSetLiteralExpr): string;
    function CheckMapLiteral(MapLit: TASTMapLiteralExpr): string;
    function CheckTupleLiteral(Tup: TASTTupleLiteralExpr): string;
    function CheckRecordWith(RW: TASTRecordWithExpr): string;
    function CheckLambda(Lambda: TASTLambdaExpr): string;
    procedure CollectLambdaCaptures(Lambda: TASTLambdaExpr; OuterScope: TScope);
    function CheckMatchExpr(MatchExpr: TASTMatchExpr): string;
    function CheckMatchInternal(MatchTarget: TASTExpr; Cases: TASTNodeList; IsExpr: Boolean; MLine, MCol: Integer): string;

    procedure CheckStmt(Stmt: TASTStmt);
    procedure CheckAssign(Assign: TASTAssignStmt);
    procedure CheckIf(IfStmt: TASTIfStmt);
    procedure CheckWhile(WhileStmt: TASTWhileStmt);
    procedure CheckFor(ForStmt: TASTForStmt);
    procedure CheckRepeat(RepeatStmt: TASTRepeatStmt);
    procedure CheckBreak(BreakStmt: TASTBreakStmt);
    procedure CheckContinue(ContStmt: TASTContinueStmt);
    procedure CheckReturn(Ret: TASTReturnStmt);
    procedure CheckMatch(MatchStmt: TASTMatchStmt);

    procedure RegisterConstants(AModule: TASTModule; LayoutOnly: Boolean = False);
    procedure RegisterTypes(AModule: TASTModule);
    procedure RegisterTraits(AModule: TASTModule);
    procedure RegisterImpls(AModule: TASTModule);
    procedure RegisterFunctions(AModule: TASTModule);
    procedure NormalizeModuleSignatures(AModule: TASTModule);
    function TypeImplementsTrait(const ATypeName, ATraitName: string): Boolean;
    function FindTraitMethod(const ATypeName, AMethodName: string): string;
    function HasAnyTraitMethodNamed(const AMethodName: string): Boolean;
    function MonomorphizeFunction(OriginalFunc: TASTFunction; ConcreteArgs: TStringList): TASTFunction;
    procedure SubstituteGenericInExpr(Expr: TASTExpr; GenericParams, ConcreteArgs: TStringList);
    procedure SubstituteGenericInStmts(Stmts: TASTNodeList; GenericParams, ConcreteArgs: TStringList);
    function HasForeignImports: Boolean;
    procedure CheckVisibility(AIsPublic: Boolean; const ASrcMod, ASymName: string; ALine, ACol: Integer);
    function TryParseSubrangeBound(const S: string; out Val: Int64): Boolean;
    function TryGetTypeInterval(const AType: string; out Iv: TIntInterval): Boolean;
    function TryEvalConstInt(Expr: TASTExpr; out Val: Int64; const Bindings: TConstBindingArray; Depth: Integer = 0): Boolean;
    function TryEvalIntInterval(Expr: TASTExpr; out Iv: TIntInterval; const Bindings: TConstBindingArray; Depth: Integer = 0): Boolean;
    function TryEvalConstBool(Expr: TASTExpr; out Val: Boolean; const Bindings: TConstBindingArray; Depth: Integer = 0): Boolean;
    procedure CheckSubrangeBounds(const TargetType: string; Expr: TASTExpr; ALine, ACol: Integer);
    function FindBitfieldMember(Expr: TASTExpr; out RecName, FieldName: string; out BitWidth: Integer): Boolean;
    procedure CheckBitfieldConstBounds(const RecName, FieldName: string; BitWidth: Integer; Expr: TASTExpr; ALine, ACol: Integer);
    procedure CheckDeferBodyControlFlow(Stmt: TASTStmt; InNestedLoop: Boolean);
    function FinalizeResolvedExprType(const AType: string): string;
    function IsImportedModuleName(const APrefix: string; out AModName: string): Boolean;
    function IsModulePrefix(const APrefix: string; out AModName: string): Boolean;
    function IsPascalUnitPrefix(const APrefix: string; out AUnitName: string): Boolean;
    function MatchesModuleName(const AImpName, ASrcMod: string): Boolean;
    procedure CheckFunction(Func: TASTFunction);
    procedure CheckProgramBlock(Prog: TASTProgramBlock);
    function IsUninitSafeType(const ATypeName: string; Depth: Integer = 0): Boolean;
    procedure CheckVarDecl(VarDecl: TASTVarDecl);
  public
    constructor Create;
    destructor Destroy; override;
    procedure CheckModule(AModule: TASTModule);
    property Symbols: TSymbolTable read FSymbols;
    property Freestanding: Boolean read FFreestanding write FFreestanding;
    property TargetBackend: string read FTargetBackend write FTargetBackend;
    property Diagnostics: TDiagnosticsBag read FDiagnostics write FDiagnostics;
    property SourceFile: string read FSourceFile write FSourceFile;
    property SourceText: string read FSourceText write FSourceText;
  end;

implementation

function StmtListAlwaysReturns(Stmts: TASTNodeList): Boolean; forward;

constructor EDelSafeTypeError.Create(const ACode, AMsg: string; ALine, ACol: Integer);
begin
  inherited Create(Format('[Semantic Error %s at %d:%d]: %s', [ACode, ALine, ACol, AMsg]));
  Code := ACode;
  Line := ALine;
  Col := ACol;
end;

constructor TDelSafeTypeChecker.Create;
begin
  inherited Create;
  FSymbols := TSymbolTable.Create;
  FCurrentFunction := nil;
  FModule := nil;
  FTraitImpls := TFPList.Create;
  FLoopDepth := 0;
  FUnsafeDepth := 0;
  FLambdaCounter := 0;
  FSpawnCounter := 0;
  FFreestanding := False;
  FTargetBackend := 'pascal';
  FInDirectUnionAssignTarget := False;
  FDiagnostics := nil;
  FSourceFile := '';
  FSourceText := '';
  SetLength(FVarIntervals, 0);
end;

destructor TDelSafeTypeChecker.Destroy;
var
  I: Integer;
begin
  for I := 0 to FTraitImpls.Count - 1 do
    Dispose(PTraitImplInfo(FTraitImpls[I]));
  FTraitImpls.Free;
  FSymbols.Free;
  inherited Destroy;
end;

procedure TDelSafeTypeChecker.Error(const ACode, AMsg: string; ALine, ACol: Integer);
begin
  raise EDelSafeTypeError.Create(ACode, AMsg, ALine, ACol);
end;

procedure TDelSafeTypeChecker.RecordTypeError(E: EDelSafeTypeError);
var
  ErrFile, SrcText: string;
begin
  if (not Assigned(FDiagnostics)) or FDiagnostics.IsFull then Exit;
  ErrFile := FSourceFile;
  SrcText := FSourceText;
  if (FCurrentSourceModule <> '') and Assigned(FModule) and Assigned(FModule.ModuleFiles) then
  begin
    if FModule.ModuleFiles.Values[FCurrentSourceModule] <> '' then
    begin
      ErrFile := FModule.ModuleFiles.Values[FCurrentSourceModule];
      SrcText := '';
    end;
  end;
  FDiagnostics.Add(BuildEnrichedDiagnostic(E.Code, E.Message, ErrFile, SrcText, E.Line, E.Col, 0, 0, FModule, FSymbols));
end;

function TDelSafeTypeChecker.FinalizeResolvedExprType(const AType: string): string;
begin
  Result := NormalizeTypeName(AType);
  if Result = 'IntLiteral' then
    Result := 'Int32'
  else if Result = 'FloatLiteral' then
    Result := 'Float64';
end;

function TDelSafeTypeChecker.TryParseSubrangeBound(const S: string; out Val: Int64): Boolean;
var
  Clean, BinDigits: string;
  I: Integer;
begin
  Val := 0;
  Clean := Trim(S);
  if Clean = '' then Exit(False);
  if (Length(Clean) = 3) and (Clean[1] = '''') and (Clean[3] = '''') then
  begin
    Val := Ord(Clean[2]);
    Exit(True);
  end;
  Clean := StringReplace(Clean, '_', '', [rfReplaceAll]);
  if (Length(Clean) > 2) and ((Copy(Clean, 1, 2) = '0x') or (Copy(Clean, 1, 2) = '0X')) then
    Clean := '$' + Copy(Clean, 3, Length(Clean))
  else if (Length(Clean) > 2) and ((Copy(Clean, 1, 2) = '0b') or (Copy(Clean, 1, 2) = '0B')) then
  begin
    BinDigits := Copy(Clean, 3, Length(Clean));
    if BinDigits = '' then Exit(False);
    Val := 0;
    for I := 1 to Length(BinDigits) do
    begin
      if (BinDigits[I] <> '0') and (BinDigits[I] <> '1') then Exit(False);
      if Val > (High(Int64) - 1) div 2 then Exit(False);
      Val := (Val shl 1) + (Ord(BinDigits[I]) - Ord('0'));
    end;
    Exit(True);
  end;
  Result := TryStrToInt64(Clean, Val);
end;

function TDelSafeTypeChecker.TryGetTypeInterval(const AType: string; out Iv: TIntInterval): Boolean;
var
  T: string;
  Sym: TSymbol;
  SubR: TASTSubrangeDecl;
  LowV, HighV: Int64;
begin
  Iv.HasBounds := False;
  Iv.MinVal := 0;
  Iv.MaxVal := 0;
  T := NormalizeTypeName(ResolveAliasType(AType));
  if T = '' then Exit(False);

  Sym := FSymbols.ResolveTypeSymbol(T);
  if Assigned(Sym) and (Sym.Node is TASTSubrangeDecl) then
  begin
    SubR := TASTSubrangeDecl(Sym.Node);
    if TryParseSubrangeBound(SubR.LowBound, LowV) and TryParseSubrangeBound(SubR.HighBound, HighV) then
    begin
      Iv.HasBounds := True;
      Iv.MinVal := LowV;
      Iv.MaxVal := HighV;
      Exit(True);
    end;
  end;

  if T = 'Int8' then begin Iv.HasBounds := True; Iv.MinVal := -128; Iv.MaxVal := 127; Exit(True); end;
  if T = 'UInt8' then begin Iv.HasBounds := True; Iv.MinVal := 0; Iv.MaxVal := 255; Exit(True); end;
  if T = 'Int16' then begin Iv.HasBounds := True; Iv.MinVal := -32768; Iv.MaxVal := 32767; Exit(True); end;
  if T = 'UInt16' then begin Iv.HasBounds := True; Iv.MinVal := 0; Iv.MaxVal := 65535; Exit(True); end;
  if T = 'UInt32' then begin Iv.HasBounds := True; Iv.MinVal := 0; Iv.MaxVal := 4294967295; Exit(True); end;
  Result := False;
end;

function TDelSafeTypeChecker.TryEvalConstInt(Expr: TASTExpr; out Val: Int64; const Bindings: TConstBindingArray; Depth: Integer): Boolean;
var
  Lit: TASTLiteralExpr;
  Id: TASTIdentifierExpr;
  Un: TASTUnaryExpr;
  Bin: TASTBinaryExpr;
  Cast: TASTCastExpr;
  Sym: TSymbol;
  I: Integer;
  LVal, RVal: Int64;
  Tgt: string;
begin
  Result := False;
  Val := 0;
  if (not Assigned(Expr)) or (Depth > 16) then Exit(False);

  if Expr is TASTLiteralExpr then
  begin
    Lit := TASTLiteralExpr(Expr);
    if Lit.Kind = lkInt then
      Exit(TryParseSubrangeBound(Lit.Value, Val))
    else if (Lit.Kind = lkChar) and (Length(Lit.Value) >= 1) then
    begin
      Val := Ord(Lit.Value[1]);
      Exit(True);
    end;
    Exit(False);
  end;

  if Expr is TASTIdentifierExpr then
  begin
    Id := TASTIdentifierExpr(Expr);
    for I := 0 to High(Bindings) do
    begin
      if SameText(Bindings[I].Name, Id.Name) then
      begin
        if Bindings[I].IsKnown and (not Bindings[I].IsBool) then
        begin
          Val := Bindings[I].IntVal;
          Exit(True);
        end;
        Exit(False);
      end;
    end;
    Sym := FSymbols.Resolve(Id.Name);
    if Assigned(Sym) and (Sym.Kind = skConstant) and Assigned(Sym.Node) and (Sym.Node is TASTConstDecl) and
       Assigned(TASTConstDecl(Sym.Node).ValueExpr) then
      Exit(TryEvalConstInt(TASTConstDecl(Sym.Node).ValueExpr, Val, Bindings, Depth + 1));
    Exit(False);
  end;

  if Expr is TASTUnaryExpr then
  begin
    Un := TASTUnaryExpr(Expr);
    if Un.Op = '-' then
    begin
      if TryEvalConstInt(Un.Expr, LVal, Bindings, Depth + 1) then
      begin
        if LVal <> Low(Int64) then
        begin
          Val := -LVal;
          Exit(True);
        end;
      end;
    end
    else if Un.Op = '+' then
      Exit(TryEvalConstInt(Un.Expr, Val, Bindings, Depth + 1))
    else if SameText(Un.Op, 'not') then
    begin
      if TryEvalConstInt(Un.Expr, LVal, Bindings, Depth + 1) then
      begin
        Val := not LVal;
        Exit(True);
      end;
    end;
    Exit(False);
  end;

  if Expr is TASTCastExpr then
  begin
    Cast := TASTCastExpr(Expr);
    Tgt := NormalizeTypeName(ResolveAliasType(Cast.TargetType));
    if IsIntegerType(Tgt) then
      Exit(TryEvalConstInt(Cast.Expr, Val, Bindings, Depth + 1));
    Exit(False);
  end;

  if Expr is TASTBinaryExpr then
  begin
    Bin := TASTBinaryExpr(Expr);
    if (not TryEvalConstInt(Bin.Left, LVal, Bindings, Depth + 1)) or
       (not TryEvalConstInt(Bin.Right, RVal, Bindings, Depth + 1)) then
      Exit(False);
    if Bin.Op = '+' then
    begin
      if ((RVal > 0) and (LVal > High(Int64) - RVal)) or ((RVal < 0) and (LVal < Low(Int64) - RVal)) then
        Exit(False);
      Val := LVal + RVal;
      Exit(True);
    end
    else if Bin.Op = '-' then
    begin
      if ((RVal < 0) and (LVal > High(Int64) + RVal)) or ((RVal > 0) and (LVal < Low(Int64) + RVal)) then
        Exit(False);
      Val := LVal - RVal;
      Exit(True);
    end
    else if Bin.Op = '*' then
    begin
      if (LVal <> 0) and (RVal <> 0) and (Abs(LVal) > (High(Int64) div 2) div Abs(RVal)) then
        Exit(False);
      Val := LVal * RVal;
      Exit(True);
    end
    else if SameText(Bin.Op, 'div') then
    begin
      if (RVal = 0) or ((LVal = Low(Int64)) and (RVal = -1)) then Exit(False);
      Val := LVal div RVal;
      Exit(True);
    end
    else if SameText(Bin.Op, 'mod') or (Bin.Op = '%') then
    begin
      if (RVal = 0) or ((LVal = Low(Int64)) and (RVal = -1)) then Exit(False);
      Val := LVal mod RVal;
      Exit(True);
    end
    else if SameText(Bin.Op, 'shl') then
    begin
      if (RVal < 0) or (RVal >= 63) then Exit(False);
      Val := LVal shl RVal;
      Exit(True);
    end
    else if SameText(Bin.Op, 'shr') then
    begin
      if (RVal < 0) or (RVal >= 63) then Exit(False);
      Val := LVal shr RVal;
      Exit(True);
    end
    else if SameText(Bin.Op, 'and') or (Bin.Op = '&') then
    begin
      Val := LVal and RVal;
      Exit(True);
    end
    else if SameText(Bin.Op, 'or') or (Bin.Op = '|') then
    begin
      Val := LVal or RVal;
      Exit(True);
    end
    else if SameText(Bin.Op, 'xor') then
    begin
      Val := LVal xor RVal;
      Exit(True);
    end;
  end;
  Result := False;
end;

function TDelSafeTypeChecker.TryGetVarInterval(const AName: string; out Iv: TIntInterval): Boolean;
var
  I: Integer;
begin
  Iv.HasBounds := False;
  Iv.MinVal := 0;
  Iv.MaxVal := 0;
  for I := 0 to High(FVarIntervals) do
  begin
    if SameText(FVarIntervals[I].Name, AName) and FVarIntervals[I].Iv.HasBounds then
    begin
      Iv := FVarIntervals[I].Iv;
      Exit(True);
    end;
  end;
  Result := False;
end;

procedure TDelSafeTypeChecker.SetVarInterval(const AName: string; const Iv: TIntInterval);
var
  I, N: Integer;
begin
  if not Iv.HasBounds then
  begin
    InvalidateVarInterval(AName);
    Exit;
  end;
  for I := 0 to High(FVarIntervals) do
  begin
    if SameText(FVarIntervals[I].Name, AName) then
    begin
      FVarIntervals[I].Iv := Iv;
      Exit;
    end;
  end;
  N := Length(FVarIntervals);
  SetLength(FVarIntervals, N + 1);
  FVarIntervals[N].Name := AName;
  FVarIntervals[N].Iv := Iv;
end;

procedure TDelSafeTypeChecker.IntersectVarInterval(const AName: string; const Iv: TIntInterval);
var
  Cur: TIntInterval;
begin
  if not Iv.HasBounds then Exit;
  if TryGetVarInterval(AName, Cur) then
  begin
    if Iv.MinVal > Cur.MinVal then Cur.MinVal := Iv.MinVal;
    if Iv.MaxVal < Cur.MaxVal then Cur.MaxVal := Iv.MaxVal;
    if Cur.MinVal <= Cur.MaxVal then
      SetVarInterval(AName, Cur)
    else
      SetVarInterval(AName, Iv);
  end
  else
    SetVarInterval(AName, Iv);
end;

procedure TDelSafeTypeChecker.InvalidateVarInterval(const AName: string);
var
  I, LastIdx: Integer;
begin
  for I := High(FVarIntervals) downto 0 do
  begin
    if SameText(FVarIntervals[I].Name, AName) then
    begin
      LastIdx := High(FVarIntervals);
      if I <> LastIdx then
        FVarIntervals[I] := FVarIntervals[LastIdx];
      SetLength(FVarIntervals, LastIdx);
    end;
  end;
end;

procedure TDelSafeTypeChecker.ClearMutatedIntervalsInStmts(Stmts: TASTNodeList);

  procedure ScanExpr(E: TASTExpr);
  var
    K: Integer;
    C: TASTCallExpr;
    Arg: TASTCallArg;
    Tgt: TASTExpr;
  begin
    if not Assigned(E) then Exit;
    if E is TASTCallExpr then
    begin
      C := TASTCallExpr(E);
      if Assigned(C.CalleeExpr) then ScanExpr(C.CalleeExpr);
      for K := 0 to C.Args.Count - 1 do
      begin
        Arg := TASTCallArg(C.Args[K]);
        if (Arg.Ownership in [owMutBorrow, owOut]) or SameText(C.Callee, 'Inc') or SameText(C.Callee, 'Dec') then
        begin
          Tgt := Arg.Expr;
          while (Tgt is TASTMemberAccessExpr) or (Tgt is TASTIndexExpr) do
          begin
            if Tgt is TASTMemberAccessExpr then Tgt := TASTMemberAccessExpr(Tgt).Target
            else Tgt := TASTIndexExpr(Tgt).Target;
          end;
          if Tgt is TASTIdentifierExpr then
            InvalidateVarInterval(TASTIdentifierExpr(Tgt).Name);
        end;
        ScanExpr(Arg.Expr);
      end;
    end
    else if E is TASTBinaryExpr then
    begin
      ScanExpr(TASTBinaryExpr(E).Left);
      ScanExpr(TASTBinaryExpr(E).Right);
    end
    else if E is TASTUnaryExpr then
      ScanExpr(TASTUnaryExpr(E).Expr)
    else if E is TASTIfExpr then
    begin
      ScanExpr(TASTIfExpr(E).Condition);
      ScanExpr(TASTIfExpr(E).ThenExpr);
      ScanExpr(TASTIfExpr(E).ElseExpr);
    end;
  end;

  procedure ScanList(List: TASTNodeList);
  var
    J, K: Integer;
    S: TASTStmt;
    Tgt: TASTExpr;
  begin
    if not Assigned(List) then Exit;
    for J := 0 to List.Count - 1 do
    begin
      S := TASTStmt(List[J]);
      if S is TASTAssignStmt then
      begin
        Tgt := TASTAssignStmt(S).Target;
        while (Tgt is TASTMemberAccessExpr) or (Tgt is TASTIndexExpr) do
        begin
          if Tgt is TASTMemberAccessExpr then Tgt := TASTMemberAccessExpr(Tgt).Target
          else Tgt := TASTIndexExpr(Tgt).Target;
        end;
        if Tgt is TASTIdentifierExpr then
          InvalidateVarInterval(TASTIdentifierExpr(Tgt).Name);
        ScanExpr(TASTAssignStmt(S).Expr);
      end
      else if S is TASTCallStmt then
        ScanExpr(TASTCallStmt(S).CallExpr)
      else if S is TASTExprStmt then
        ScanExpr(TASTExprStmt(S).Expr)
      else if S is TASTIfStmt then
      begin
        ScanExpr(TASTIfStmt(S).Condition);
        ScanList(TASTIfStmt(S).ThenBranch);
        ScanList(TASTIfStmt(S).ElseBranch);
      end
      else if S is TASTWhileStmt then
      begin
        ScanExpr(TASTWhileStmt(S).Condition);
        ScanList(TASTWhileStmt(S).Body);
      end
      else if S is TASTForStmt then
      begin
        InvalidateVarInterval(TASTForStmt(S).VarName);
        ScanList(TASTForStmt(S).Body);
      end
      else if S is TASTRepeatStmt then
      begin
        ScanList(TASTRepeatStmt(S).Body);
        ScanExpr(TASTRepeatStmt(S).Condition);
      end
      else if S is TASTMatchStmt then
      begin
        for K := 0 to TASTMatchStmt(S).Cases.Count - 1 do
          ScanList(TASTMatchCase(TASTMatchStmt(S).Cases[K]).Body);
      end
      else if S is TASTUnsafeStmt then
        ScanList(TASTUnsafeStmt(S).Body)
      else if S is TASTTryStmt then
      begin
        ScanList(TASTTryStmt(S).TryBody);
        ScanList(TASTTryStmt(S).ExceptBody);
      end;
    end;
  end;
begin
  ScanList(Stmts);
end;

function TDelSafeTypeChecker.CaptureVarIntervals: TVarIntervalArray;
var
  I: Integer;
begin
  Result := nil;
  SetLength(Result, Length(FVarIntervals));
  for I := 0 to High(FVarIntervals) do
    Result[I] := FVarIntervals[I];
end;

procedure TDelSafeTypeChecker.RestoreVarIntervals(const Snap: TVarIntervalArray);
var
  I: Integer;
begin
  SetLength(FVarIntervals, Length(Snap));
  for I := 0 to High(Snap) do
    FVarIntervals[I] := Snap[I];
end;

procedure TDelSafeTypeChecker.ApplyConditionNarrowing(Cond: TASTExpr; Negate: Boolean);
var
  Bin: TASTBinaryExpr;
  Un: TASTUnaryExpr;
  Op: string;
  EmptyB: TConstBindingArray;
  CIv, NewIv, CurIv: TIntInterval;
  VarName: string;
  ConstVal: Int64;

  function FlipOp(const AOp: string): string;
  begin
    if AOp = '<' then Exit('>');
    if AOp = '<=' then Exit('>=');
    if AOp = '>' then Exit('<');
    if AOp = '>=' then Exit('<=');
    Result := AOp;
  end;

  function NegateRelOp(const AOp: string): string;
  begin
    if AOp = '<' then Exit('>=');
    if AOp = '<=' then Exit('>');
    if AOp = '>' then Exit('<=');
    if AOp = '>=' then Exit('<');
    if AOp = '=' then Exit('<>');
    if AOp = '<>' then Exit('=');
    Result := AOp;
  end;
begin
  if not Assigned(Cond) then Exit;
  if Cond is TASTUnaryExpr then
  begin
    Un := TASTUnaryExpr(Cond);
    if SameText(Un.Op, 'not') then
      ApplyConditionNarrowing(Un.Expr, not Negate);
    Exit;
  end;
  if not (Cond is TASTBinaryExpr) then Exit;
  Bin := TASTBinaryExpr(Cond);

  if (not Negate) and SameText(Bin.Op, 'and') then
  begin
    ApplyConditionNarrowing(Bin.Left, False);
    ApplyConditionNarrowing(Bin.Right, False);
    Exit;
  end;
  if Negate and SameText(Bin.Op, 'or') then
  begin
    ApplyConditionNarrowing(Bin.Left, True);
    ApplyConditionNarrowing(Bin.Right, True);
    Exit;
  end;

  Op := Bin.Op;
  if (Op <> '<') and (Op <> '<=') and (Op <> '>') and (Op <> '>=') and (Op <> '=') and (Op <> '<>') then
    Exit;
  if Negate then
    Op := NegateRelOp(Op);

  SetLength(EmptyB, 0);
  VarName := '';
  CIv.HasBounds := False;
  if (Bin.Left is TASTIdentifierExpr) and TryEvalIntInterval(Bin.Right, CIv, EmptyB) and CIv.HasBounds then
    VarName := TASTIdentifierExpr(Bin.Left).Name
  else if (Bin.Right is TASTIdentifierExpr) and TryEvalIntInterval(Bin.Left, CIv, EmptyB) and CIv.HasBounds then
  begin
    VarName := TASTIdentifierExpr(Bin.Right).Name;
    Op := FlipOp(Op);
  end
  else
    Exit;

  NewIv.HasBounds := False;
  NewIv.MinVal := Low(Int64) + 1;
  NewIv.MaxVal := High(Int64);
  if Op = '<' then
  begin
    if CIv.MaxVal > Low(Int64) + 1 then
    begin
      NewIv.HasBounds := True;
      NewIv.MaxVal := CIv.MaxVal - 1;
    end;
  end
  else if Op = '<=' then
  begin
    NewIv.HasBounds := True;
    NewIv.MaxVal := CIv.MaxVal;
  end
  else if Op = '>' then
  begin
    if CIv.MinVal < High(Int64) then
    begin
      NewIv.HasBounds := True;
      NewIv.MinVal := CIv.MinVal + 1;
    end;
  end
  else if Op = '>=' then
  begin
    NewIv.HasBounds := True;
    NewIv.MinVal := CIv.MinVal;
  end
  else if Op = '=' then
  begin
    NewIv.HasBounds := True;
    NewIv.MinVal := CIv.MinVal;
    NewIv.MaxVal := CIv.MaxVal;
  end
  else if (Op = '<>') and (CIv.MinVal = CIv.MaxVal) then
  begin
    ConstVal := CIv.MinVal;
    if TryGetVarInterval(VarName, CurIv) and CurIv.HasBounds then
    begin
      if (ConstVal = CurIv.MinVal) and (CurIv.MinVal < High(Int64)) then
      begin
        NewIv := CurIv;
        NewIv.MinVal := CurIv.MinVal + 1;
      end
      else if (ConstVal = CurIv.MaxVal) and (CurIv.MaxVal > Low(Int64) + 1) then
      begin
        NewIv := CurIv;
        NewIv.MaxVal := CurIv.MaxVal - 1;
      end;
    end;
  end;

  if NewIv.HasBounds then
    IntersectVarInterval(VarName, NewIv);
end;

function TDelSafeTypeChecker.TryEvalIntInterval(Expr: TASTExpr; out Iv: TIntInterval; const Bindings: TConstBindingArray; Depth: Integer): Boolean;
var
  ExactVal: Int64;
  Id: TASTIdentifierExpr;
  Sym: TSymbol;
  Bin: TASTBinaryExpr;
  Un: TASTUnaryExpr;
  Cast: TASTCastExpr;
  Call: TASTCallExpr;
  IvL, IvR, NarrowIv: TIntInterval;
  I: Integer;
  Tgt: string;
  P1, P2, P3, P4, MinP, MaxP: Int64;

  function SatAdd(A, B: Int64): Int64;
  begin
    if (B > 0) and (A > High(Int64) - B) then Exit(High(Int64));
    if (B < 0) and (A < (Low(Int64) + 1) - B) then Exit(Low(Int64) + 1);
    Result := A + B;
  end;

  function SatSub(A, B: Int64): Int64;
  begin
    if B = Low(Int64) then Exit(High(Int64));
    Result := SatAdd(A, -B);
  end;

  function Min2(A, B: Int64): Int64; begin if A < B then Result := A else Result := B; end;
  function Max2(A, B: Int64): Int64; begin if A > B then Result := A else Result := B; end;
begin
  Iv.HasBounds := False;
  Iv.MinVal := 0;
  Iv.MaxVal := 0;
  if (not Assigned(Expr)) or (Depth > 16) then Exit(False);

  if TryEvalConstInt(Expr, ExactVal, Bindings, Depth) then
  begin
    Iv.HasBounds := True;
    Iv.MinVal := ExactVal;
    Iv.MaxVal := ExactVal;
    Exit(True);
  end;

  if Expr is TASTIdentifierExpr then
  begin
    Id := TASTIdentifierExpr(Expr);
    for I := 0 to High(Bindings) do
    begin
      if SameText(Bindings[I].Name, Id.Name) then
      begin
        if Bindings[I].HasInterval then
        begin
          Iv.HasBounds := True;
          Iv.MinVal := Bindings[I].MinVal;
          Iv.MaxVal := Bindings[I].MaxVal;
          Exit(True);
        end;
        Exit(False);
      end;
    end;
    Sym := FSymbols.Resolve(Id.Name);
    if Assigned(Sym) and ((Sym.Kind = skVariable) or (Sym.Kind = skConstant)) then
    begin
      Result := TryGetTypeInterval(Sym.TypeName, Iv);
      if (Sym.Kind = skVariable) and TryGetVarInterval(Sym.Name, NarrowIv) and NarrowIv.HasBounds then
      begin
        if Result then
        begin
          Iv.MinVal := Max2(Iv.MinVal, NarrowIv.MinVal);
          Iv.MaxVal := Min2(Iv.MaxVal, NarrowIv.MaxVal);
        end
        else
        begin
          Iv := NarrowIv;
          Result := True;
        end;
      end;
      Exit(Result);
    end;
    Exit(False);
  end;

  if Expr is TASTUnaryExpr then
  begin
    Un := TASTUnaryExpr(Expr);
    if (Un.Op = '-') and TryEvalIntInterval(Un.Expr, IvL, Bindings, Depth + 1) and IvL.HasBounds then
    begin
      Iv.HasBounds := True;
      if IvL.MaxVal = Low(Int64) then Iv.MinVal := High(Int64) else Iv.MinVal := -IvL.MaxVal;
      if IvL.MinVal = Low(Int64) then Iv.MaxVal := High(Int64) else Iv.MaxVal := -IvL.MinVal;
      Exit(True);
    end;
    Exit(False);
  end;

  if Expr is TASTCastExpr then
  begin
    Cast := TASTCastExpr(Expr);
    Tgt := NormalizeTypeName(ResolveAliasType(Cast.TargetType));
    if IsIntegerType(Tgt) then
    begin
      Result := TryGetTypeInterval(Tgt, NarrowIv);
      if not Result and (Tgt = 'Int32') then
      begin
        NarrowIv.HasBounds := True;
        NarrowIv.MinVal := -2147483648;
        NarrowIv.MaxVal := 2147483647;
        Result := True;
      end;
      if TryEvalIntInterval(Cast.Expr, IvL, Bindings, Depth + 1) and IvL.HasBounds then
      begin
        Iv := IvL;
        if Result then
        begin
          Iv.MinVal := Max2(Iv.MinVal, NarrowIv.MinVal);
          Iv.MaxVal := Min2(Iv.MaxVal, NarrowIv.MaxVal);
          if Iv.MinVal > Iv.MaxVal then Iv := NarrowIv;
        end;
        Exit(True);
      end
      else if Result then
      begin
        Iv := NarrowIv;
        Exit(True);
      end;
    end;
    Exit(False);
  end;

  if Expr is TASTCallExpr then
  begin
    Call := TASTCallExpr(Expr);
    if (SameText(Call.Callee, 'Length') or SameText(Call.Callee, 'Count')) and (Call.Args.Count = 1) then
    begin
      Iv.HasBounds := True;
      Iv.MinVal := 0;
      Iv.MaxVal := 2147483647;
      Exit(True);
    end;
    if SameText(Call.Callee, 'Abs') and (Call.Args.Count = 1) and
       TryEvalIntInterval(TASTCallArg(Call.Args[0]).Expr, IvL, Bindings, Depth + 1) and IvL.HasBounds then
    begin
      Iv.HasBounds := True;
      if IvL.MinVal >= 0 then
      begin
        Iv.MinVal := IvL.MinVal;
        Iv.MaxVal := IvL.MaxVal;
      end
      else if IvL.MaxVal <= 0 then
      begin
        Iv.MinVal := -IvL.MaxVal;
        if IvL.MinVal <= Low(Int64) + 1 then Iv.MaxVal := High(Int64) else Iv.MaxVal := -IvL.MinVal;
      end
      else
      begin
        Iv.MinVal := 0;
        if IvL.MinVal <= Low(Int64) + 1 then P1 := High(Int64) else P1 := -IvL.MinVal;
        Iv.MaxVal := Max2(P1, IvL.MaxVal);
      end;
      Exit(True);
    end;
    if (SameText(Call.Callee, 'Min') or SameText(Call.Callee, 'Max')) and (Call.Args.Count = 2) and
       TryEvalIntInterval(TASTCallArg(Call.Args[0]).Expr, IvL, Bindings, Depth + 1) and IvL.HasBounds and
       TryEvalIntInterval(TASTCallArg(Call.Args[1]).Expr, IvR, Bindings, Depth + 1) and IvR.HasBounds then
    begin
      Iv.HasBounds := True;
      if SameText(Call.Callee, 'Min') then
      begin
        Iv.MinVal := Min2(IvL.MinVal, IvR.MinVal);
        Iv.MaxVal := Min2(IvL.MaxVal, IvR.MaxVal);
      end
      else
      begin
        Iv.MinVal := Max2(IvL.MinVal, IvR.MinVal);
        Iv.MaxVal := Max2(IvL.MaxVal, IvR.MaxVal);
      end;
      Exit(True);
    end;
    Exit(False);
  end;

  if Expr is TASTBinaryExpr then
  begin
    Bin := TASTBinaryExpr(Expr);
    if (Bin.Op = '+') or (Bin.Op = '-') or (Bin.Op = '*') or SameText(Bin.Op, 'div') or SameText(Bin.Op, 'mod') then
    begin
      if TryEvalIntInterval(Bin.Left, IvL, Bindings, Depth + 1) and
         TryEvalIntInterval(Bin.Right, IvR, Bindings, Depth + 1) and
         IvL.HasBounds and IvR.HasBounds then
      begin
        if Bin.Op = '+' then
        begin
          Iv.HasBounds := True;
          Iv.MinVal := SatAdd(IvL.MinVal, IvR.MinVal);
          Iv.MaxVal := SatAdd(IvL.MaxVal, IvR.MaxVal);
          Exit(True);
        end
        else if Bin.Op = '-' then
        begin
          Iv.HasBounds := True;
          Iv.MinVal := SatSub(IvL.MinVal, IvR.MaxVal);
          Iv.MaxVal := SatSub(IvL.MaxVal, IvR.MinVal);
          Exit(True);
        end
        else if Bin.Op = '*' then
        begin
          if (Abs(IvL.MinVal) <= 1000000000) and (Abs(IvL.MaxVal) <= 1000000000) and
             (Abs(IvR.MinVal) <= 1000000000) and (Abs(IvR.MaxVal) <= 1000000000) then
          begin
            P1 := IvL.MinVal * IvR.MinVal;
            P2 := IvL.MinVal * IvR.MaxVal;
            P3 := IvL.MaxVal * IvR.MinVal;
            P4 := IvL.MaxVal * IvR.MaxVal;
            MinP := Min2(Min2(P1, P2), Min2(P3, P4));
            MaxP := Max2(Max2(P1, P2), Max2(P3, P4));
            Iv.HasBounds := True;
            Iv.MinVal := MinP;
            Iv.MaxVal := MaxP;
            Exit(True);
          end;
        end
        else if SameText(Bin.Op, 'div') then
        begin
          if (IvR.MinVal > 0) or (IvR.MaxVal < 0) then
          begin
            P1 := IvL.MinVal div IvR.MinVal;
            P2 := IvL.MinVal div IvR.MaxVal;
            P3 := IvL.MaxVal div IvR.MinVal;
            P4 := IvL.MaxVal div IvR.MaxVal;
            Iv.HasBounds := True;
            Iv.MinVal := Min2(Min2(P1, P2), Min2(P3, P4));
            Iv.MaxVal := Max2(Max2(P1, P2), Max2(P3, P4));
            Exit(True);
          end;
        end
        else if SameText(Bin.Op, 'mod') then
        begin
          if (IvR.MinVal = IvR.MaxVal) and (IvR.MinVal > 0) then
          begin
            Iv.HasBounds := True;
            if IvL.MinVal >= 0 then
              Iv.MinVal := 0
            else
              Iv.MinVal := -(IvR.MinVal - 1);
            Iv.MaxVal := IvR.MinVal - 1;
            Exit(True);
          end;
        end;
      end;
    end;
  end;
  Result := False;
end;

function TDelSafeTypeChecker.TryEvalConstBool(Expr: TASTExpr; out Val: Boolean; const Bindings: TConstBindingArray; Depth: Integer): Boolean;
var
  Lit: TASTLiteralExpr;
  Id: TASTIdentifierExpr;
  Un: TASTUnaryExpr;
  Bin: TASTBinaryExpr;
  Sym: TSymbol;
  I: Integer;
  HasL, HasR, LB, RB: Boolean;
  LI, RI: Int64;
  IvL, IvR: TIntInterval;
begin
  Val := False;
  if (not Assigned(Expr)) or (Depth > 16) then Exit(False);

  if Expr is TASTLiteralExpr then
  begin
    Lit := TASTLiteralExpr(Expr);
    if Lit.Kind = lkBool then
    begin
      if SameText(Lit.Value, 'true') then begin Val := True; Exit(True); end;
      if SameText(Lit.Value, 'false') then begin Val := False; Exit(True); end;
    end;
    Exit(False);
  end;

  if Expr is TASTIdentifierExpr then
  begin
    Id := TASTIdentifierExpr(Expr);
    for I := 0 to High(Bindings) do
    begin
      if SameText(Bindings[I].Name, Id.Name) then
      begin
        if Bindings[I].IsKnown and Bindings[I].IsBool then
        begin
          Val := Bindings[I].BoolVal;
          Exit(True);
        end;
        Exit(False);
      end;
    end;
    Sym := FSymbols.Resolve(Id.Name);
    if Assigned(Sym) and (Sym.Kind = skConstant) and Assigned(Sym.Node) and (Sym.Node is TASTConstDecl) and
       Assigned(TASTConstDecl(Sym.Node).ValueExpr) then
      Exit(TryEvalConstBool(TASTConstDecl(Sym.Node).ValueExpr, Val, Bindings, Depth + 1));
    Exit(False);
  end;

  if Expr is TASTUnaryExpr then
  begin
    Un := TASTUnaryExpr(Expr);
    if SameText(Un.Op, 'not') then
    begin
      if TryEvalConstBool(Un.Expr, LB, Bindings, Depth + 1) then
      begin
        Val := not LB;
        Exit(True);
      end;
    end;
    Exit(False);
  end;

  if Expr is TASTBinaryExpr then
  begin
    Bin := TASTBinaryExpr(Expr);
    if SameText(Bin.Op, 'and') then
    begin
      HasL := TryEvalConstBool(Bin.Left, LB, Bindings, Depth + 1);
      if HasL and (not LB) then begin Val := False; Exit(True); end;
      HasR := TryEvalConstBool(Bin.Right, RB, Bindings, Depth + 1);
      if HasR and (not RB) then begin Val := False; Exit(True); end;
      if HasL and HasR then begin Val := LB and RB; Exit(True); end;
      Exit(False);
    end
    else if SameText(Bin.Op, 'or') then
    begin
      HasL := TryEvalConstBool(Bin.Left, LB, Bindings, Depth + 1);
      if HasL and LB then begin Val := True; Exit(True); end;
      HasR := TryEvalConstBool(Bin.Right, RB, Bindings, Depth + 1);
      if HasR and RB then begin Val := True; Exit(True); end;
      if HasL and HasR then begin Val := LB or RB; Exit(True); end;
      Exit(False);
    end
    else if SameText(Bin.Op, 'implies') then
    begin
      HasL := TryEvalConstBool(Bin.Left, LB, Bindings, Depth + 1);
      if HasL and (not LB) then begin Val := True; Exit(True); end;
      HasR := TryEvalConstBool(Bin.Right, RB, Bindings, Depth + 1);
      if HasR and RB then begin Val := True; Exit(True); end;
      if HasL and HasR then begin Val := (not LB) or RB; Exit(True); end;
      Exit(False);
    end
    else if SameText(Bin.Op, 'xor') then
    begin
      if TryEvalConstBool(Bin.Left, LB, Bindings, Depth + 1) and
         TryEvalConstBool(Bin.Right, RB, Bindings, Depth + 1) then
      begin
        Val := LB xor RB;
        Exit(True);
      end;
      Exit(False);
    end
    else if (Bin.Op = '=') or (Bin.Op = '<>') or (Bin.Op = '<') or (Bin.Op = '<=') or (Bin.Op = '>') or (Bin.Op = '>=') then
    begin
      if TryEvalConstInt(Bin.Left, LI, Bindings, Depth + 1) and
         TryEvalConstInt(Bin.Right, RI, Bindings, Depth + 1) then
      begin
        if Bin.Op = '=' then Val := LI = RI
        else if Bin.Op = '<>' then Val := LI <> RI
        else if Bin.Op = '<' then Val := LI < RI
        else if Bin.Op = '<=' then Val := LI <= RI
        else if Bin.Op = '>' then Val := LI > RI
        else Val := LI >= RI;
        Exit(True);
      end;
      if ((Bin.Op = '=') or (Bin.Op = '<>')) and
         TryEvalConstBool(Bin.Left, LB, Bindings, Depth + 1) and
         TryEvalConstBool(Bin.Right, RB, Bindings, Depth + 1) then
      begin
        if Bin.Op = '=' then Val := LB = RB else Val := LB <> RB;
        Exit(True);
      end;
      if TryEvalIntInterval(Bin.Left, IvL, Bindings, Depth + 1) and
         TryEvalIntInterval(Bin.Right, IvR, Bindings, Depth + 1) and
         IvL.HasBounds and IvR.HasBounds then
      begin
        if Bin.Op = '<' then
        begin
          if IvL.MaxVal < IvR.MinVal then begin Val := True; Exit(True); end;
          if IvL.MinVal >= IvR.MaxVal then begin Val := False; Exit(True); end;
        end
        else if Bin.Op = '<=' then
        begin
          if IvL.MaxVal <= IvR.MinVal then begin Val := True; Exit(True); end;
          if IvL.MinVal > IvR.MaxVal then begin Val := False; Exit(True); end;
        end
        else if Bin.Op = '>' then
        begin
          if IvL.MinVal > IvR.MaxVal then begin Val := True; Exit(True); end;
          if IvL.MaxVal <= IvR.MinVal then begin Val := False; Exit(True); end;
        end
        else if Bin.Op = '>=' then
        begin
          if IvL.MinVal >= IvR.MaxVal then begin Val := True; Exit(True); end;
          if IvL.MaxVal < IvR.MinVal then begin Val := False; Exit(True); end;
        end
        else if Bin.Op = '=' then
        begin
          if (IvL.MaxVal < IvR.MinVal) or (IvR.MaxVal < IvL.MinVal) then begin Val := False; Exit(True); end;
          if (IvL.MinVal = IvL.MaxVal) and (IvR.MinVal = IvR.MaxVal) and (IvL.MinVal = IvR.MinVal) then begin Val := True; Exit(True); end;
        end
        else if Bin.Op = '<>' then
        begin
          if (IvL.MaxVal < IvR.MinVal) or (IvR.MaxVal < IvL.MinVal) then begin Val := True; Exit(True); end;
          if (IvL.MinVal = IvL.MaxVal) and (IvR.MinVal = IvR.MaxVal) and (IvL.MinVal = IvR.MinVal) then begin Val := False; Exit(True); end;
        end;
      end;
    end;
  end;
  Result := False;
end;

procedure TDelSafeTypeChecker.CheckSubrangeBounds(const TargetType: string; Expr: TASTExpr; ALine, ACol: Integer);
var
  TgtNorm: string;
  Sym: TSymbol;
  SubR: TASTSubrangeDecl;
  EmptyBindings: TConstBindingArray;
  LowV, HighV, ConstV: Int64;
  Iv: TIntInterval;
begin
  if not Assigned(Expr) then Exit;
  TgtNorm := NormalizeTypeName(ResolveAliasType(TargetType));
  if TgtNorm = '' then Exit;
  Sym := FSymbols.ResolveTypeSymbol(TgtNorm);
  if (not Assigned(Sym)) or (not (Sym.Node is TASTSubrangeDecl)) then Exit;
  SubR := TASTSubrangeDecl(Sym.Node);
  if (not TryParseSubrangeBound(SubR.LowBound, LowV)) or (not TryParseSubrangeBound(SubR.HighBound, HighV)) then Exit;

  SetLength(EmptyBindings, 0);
  if TryEvalConstInt(Expr, ConstV, EmptyBindings) then
  begin
    if (ConstV < LowV) or (ConstV > HighV) then
      Error('E0133', Format('Compile-time subrange violation: value %d is outside "%s" (%s..%s)',
        [ConstV, SubR.Name, SubR.LowBound, SubR.HighBound]), ALine, ACol);
  end
  else if TryEvalIntInterval(Expr, Iv, EmptyBindings) and Iv.HasBounds then
  begin
    if (Iv.MaxVal < LowV) or (Iv.MinVal > HighV) then
      Error('E0133', Format('Compile-time subrange violation: range [%d..%d] is disjoint from "%s" (%s..%s)',
        [Iv.MinVal, Iv.MaxVal, SubR.Name, SubR.LowBound, SubR.HighBound]), ALine, ACol);
  end;
end;

procedure TDelSafeTypeChecker.CheckFreestandingType(const AType: string; ALine, ACol: Integer);
var
  T, InnerT: string;
begin
  if not FFreestanding then Exit;
  T := NormalizeTypeName(ResolveUnderlyingType(AType));
  if T = '' then Exit;
  if IsSpanType(T, InnerT) then
  begin
    CheckFreestandingType(InnerT, ALine, ACol);
    Exit;
  end;
  if T = 'String' then
    Error('E0950', 'Managed "String" requires heap/RTL and is forbidden in --freestanding mode (use "CStr" or fixed "array[N] of Char")', ALine, ACol);
  if Pos('array of ', T) = 1 then
    Error('E0950', Format('Dynamic array "%s" requires heap/RTL and is forbidden in --freestanding mode (use fixed "array[N] of T")', [T]), ALine, ACol);
  if Pos('map[', T) = 1 then
    Error('E0950', Format('Associative map "%s" requires heap/RTL and is forbidden in --freestanding mode', [T]), ALine, ACol);
  if Pos('Box<', T) = 1 then
    Error('E0950', Format('Heap-allocated "%s" requires heap/RTL and is forbidden in --freestanding mode', [T]), ALine, ACol);
  if (Pos('Task<', T) = 1) or (Pos('Channel<', T) = 1) then
    Error('E0950', Format('OS concurrency type "%s" is forbidden in --freestanding mode', [T]), ALine, ACol);
  if Pos('fn(', T) = 1 then
    Error('E0950', 'Closure "fn(...)" requires heap/runtime and is forbidden in --freestanding mode (use "cdecl procedure/function")', ALine, ACol);
end;

procedure TDelSafeTypeChecker.CheckCAbiBoundaryType(const AType, RoutineName: string; ALine, ACol: Integer);
var
  T, InnerT: string;
begin
  T := NormalizeTypeName(ResolveUnderlyingType(AType));
  if T = '' then Exit;
  if IsSpanType(T, InnerT) then
  begin
    CheckCAbiBoundaryType(InnerT, RoutineName, ALine, ACol);
    Exit;
  end;
  if Pos('map[', T) = 1 then
    Error('E0960', Format('Associative map "%s" cannot cross C-ABI boundary in "%s"', [T, RoutineName]), ALine, ACol);
  if Pos('fn(', T) = 1 then
    Error('E0960', Format('Capturing closure "%s" cannot cross C-ABI boundary in "%s" (use "cdecl" / "extern c" callback)', [T, RoutineName]), ALine, ACol);
  if (Pos('Task<', T) = 1) or (Pos('Channel<', T) = 1) then
    Error('E0960', Format('Concurrency runtime type "%s" cannot cross C-ABI boundary in "%s"', [T, RoutineName]), ALine, ACol);
  if Pos('Box<', T) = 1 then
    Error('E0960', Format('Heap wrapper "%s" cannot cross C-ABI boundary in "%s" (pass raw pointer ^T instead)', [T, RoutineName]), ALine, ACol);
  if Pos('array of ', T) = 1 then
    Error('E0960', Format('Dynamic array "%s" cannot cross C-ABI boundary in "%s" (use Span<T> or ^T + length instead)', [T, RoutineName]), ALine, ACol);
end;

function TDelSafeTypeChecker.ContainsSyncPrimitiveType(const AType: string; Depth: Integer): Boolean;
var
  T, Inner, BaseName: string;
  Args: TStringList;
  Sym: TSymbol;
  Rec: TASTRecordDecl;
  I: Integer;
begin
  Result := False;
  if Depth > 12 then Exit(False);
  T := NormalizeTypeName(ResolveAliasType(Trim(AType)));
  if T = '' then Exit(False);
  if SameText(T, 'Mutex') or SameText(T, 'AtomicInt32') or SameText(T, 'AtomicInt64') or
     SameText(T, 'AtomicBool') or (Pos('Channel<', T) = 1) then
    Exit(True);
  Args := TStringList.Create;
  try
    if SplitGenericType(T, BaseName, Args) and (Args.Count = 1) then
    begin
      if SameText(BaseName, 'Box') or SameText(BaseName, 'Option') or SameText(BaseName, 'Task') then
        Exit(ContainsSyncPrimitiveType(Args[0], Depth + 1));
    end;
    Args.Clear;
    if SplitTupleTypes(T, Args) then
    begin
      for I := 0 to Args.Count - 1 do
        if ContainsSyncPrimitiveType(Args[I], Depth + 1) then
          Exit(True);
    end;
  finally
    Args.Free;
  end;
  if Assigned(FSymbols) then
  begin
    Sym := FSymbols.ResolveTypeSymbol(T);
    if Assigned(Sym) and (Sym.Node is TASTRecordDecl) then
    begin
      Rec := TASTRecordDecl(Sym.Node);
      for I := 0 to Rec.Fields.Count - 1 do
        if ContainsSyncPrimitiveType(TASTRecordField(Rec.Fields[I]).TypeName, Depth + 1) then
          Exit(True);
    end;
  end;
end;

function TDelSafeTypeChecker.IsSendSafeType(const AType: string; out Reason: string; Depth: Integer): Boolean;
var
  T, Inner, BaseName, KType, VType, RetT: string;
  Args: TStringList;
  Sym: TSymbol;
  Rec: TASTRecordDecl;
  POf, I: Integer;
begin
  Reason := '';
  if Depth > 12 then Exit(True);
  T := NormalizeTypeName(ResolveUnderlyingType(Trim(AType)));
  if (T = '') or SameText(T, 'Void') then Exit(True);

  if (T = 'Pointer') or (Pos('^', T) = 1) then
  begin
    Reason := 'raw pointers (`' + T + '`) are not thread-safe (Send)';
    Exit(False);
  end;
  if T = 'CStr' then
  begin
    Reason := '`CStr` is an unmanaged raw pointer and cannot cross thread boundaries';
    Exit(False);
  end;
  if IsSpanType(T, Inner) then
  begin
    Reason := 'non-owning `Span<T>` views cannot outlive their caller stack frame across threads';
    Exit(False);
  end;
  if (Pos('fn(', T) = 1) or (Pos('function(', T) = 1) or (Pos('procedure(', T) = 1) then
  begin
    Reason := 'closures may capture non-thread-safe state (use `cdecl` function pointers or pass values)';
    Exit(False);
  end;

  if IsNumericType(T) or (T = 'Bool') or (T = 'Char') or (T = 'String') or
     SameText(T, 'Mutex') or SameText(T, 'AtomicInt32') or
     SameText(T, 'AtomicInt64') or SameText(T, 'AtomicBool') or (T = 'IOError') or
     (T = 'IntLiteral') or (T = 'FloatLiteral') or (T = 'NilLiteral') then
    Exit(True);

  Args := TStringList.Create;
  try
    if SplitCFnType(T, Args, RetT) then
      Exit(True);
    Args.Clear;
    if IsMapType(T, KType, VType) then
    begin
      if not IsSendSafeType(KType, Reason, Depth + 1) then Exit(False);
      Exit(IsSendSafeType(VType, Reason, Depth + 1));
    end;
    if IsDynamicArrayType(T, Inner) then
      Exit(IsSendSafeType(Inner, Reason, Depth + 1));
    if (Pos('array[', T) = 1) and (Pos('] of ', T) > 0) then
    begin
      POf := Pos('] of ', T);
      Exit(IsSendSafeType(Copy(T, POf + 5, Length(T)), Reason, Depth + 1));
    end;
    if SplitResultTypes(T, KType, VType) then
    begin
      if not IsSendSafeType(KType, Reason, Depth + 1) then Exit(False);
      Exit(IsSendSafeType(VType, Reason, Depth + 1));
    end;
    if SplitGenericType(T, BaseName, Args) and (Args.Count = 1) then
    begin
      if SameText(BaseName, 'Option') or SameText(BaseName, 'Box') or
         SameText(BaseName, 'Channel') or SameText(BaseName, 'Task') then
        Exit(IsSendSafeType(Args[0], Reason, Depth + 1));
    end;
    Args.Clear;
    if SplitTupleTypes(T, Args) then
    begin
      for I := 0 to Args.Count - 1 do
        if not IsSendSafeType(Args[I], Reason, Depth + 1) then Exit(False);
      Exit(True);
    end;
  finally
    Args.Free;
  end;

  if Assigned(FSymbols) then
  begin
    Sym := FSymbols.ResolveTypeSymbol(T);
    if Assigned(Sym) and Assigned(Sym.Node) then
    begin
      if (Sym.Node is TASTEnumDecl) or (Sym.Node is TASTSubrangeDecl) or (Sym.Node is TASTSetDecl) then
        Exit(True);
      if Sym.Node is TASTArrayDecl then
        Exit(IsSendSafeType(TASTArrayDecl(Sym.Node).ElemType, Reason, Depth + 1));
      if Sym.Node is TASTRecordDecl then
      begin
        Rec := TASTRecordDecl(Sym.Node);
        for I := 0 to Rec.Fields.Count - 1 do
          if not IsSendSafeType(TASTRecordField(Rec.Fields[I]).TypeName, Reason, Depth + 1) then
            Exit(False);
        Exit(True);
      end;
    end;
  end;
  Result := True;
end;

function TDelSafeTypeChecker.IsFreestandingAllowedBuiltin(const AName: string): Boolean;
begin
  Result := SameText(AName, 'Ord') or SameText(AName, 'Chr') or SameText(AName, 'SizeOf') or
            SameText(AName, 'Inc') or SameText(AName, 'Dec') or SameText(AName, 'Abs') or
            SameText(AName, 'Min') or SameText(AName, 'Max') or SameText(AName, 'Clamp') or
            SameText(AName, 'WrappingAdd') or SameText(AName, 'WrappingSub') or SameText(AName, 'WrappingMul') or
            SameText(AName, 'Assert') or SameText(AName, 'PtrFromAddr') or SameText(AName, 'AddrOf') or
            SameText(AName, 'VolatileRead') or SameText(AName, 'VolatileWrite') or
            SameText(AName, 'AlignOf') or SameText(AName, 'OffsetOf') or
            SameText(AName, 'SpanFromPtr') or SameText(AName, 'SpanFromArray') or
            SameText(AName, 'AsSpan') or SameText(AName, 'AsReadOnlySpan') or
            SameText(AName, 'AsBytes') or SameText(AName, 'SubSpan') or
            SameText(AName, 'BitMask') or SameText(AName, 'BitTest') or
            SameText(AName, 'BitSet') or SameText(AName, 'BitClear') or
            SameText(AName, 'BitExtract') or SameText(AName, 'BitInsert') or
            SameText(AName, 'AtomicLoad') or SameText(AName, 'AtomicStore') or
            SameText(AName, 'AtomicExchange') or SameText(AName, 'AtomicFetchAdd') or
            SameText(AName, 'AtomicFetchSub') or SameText(AName, 'AtomicCompareExchange') or
            SameText(AName, 'MemoryFence') or SameText(AName, 'ReadFence') or
            SameText(AName, 'WriteFence') or SameText(AName, 'CompilerFence') or
            SameText(AName, 'CpuRelax') or
            SameText(AName, 'Length') or SameText(AName, 'Count') or SameText(AName, 'Default');
end;

function TDelSafeTypeChecker.IsUnionPodType(const AType: string; Depth: Integer): Boolean;
var
  T, Inner: string;
  Sym: TSymbol;
  Rec: TASTRecordDecl;
  I, POf: Integer;
begin
  if Depth > 16 then Exit(False);
  T := NormalizeTypeName(ResolveAliasType(Trim(AType)));
  if T = '' then Exit(False);
  if (T = 'Int8') or (T = 'Int16') or (T = 'Int32') or (T = 'Int64') or
     (T = 'UInt8') or (T = 'UInt16') or (T = 'UInt32') or (T = 'UInt64') or
     (T = 'USize') or (T = 'ISize') or
     (T = 'CChar') or (T = 'CShort') or (T = 'CInt') or (T = 'CUInt') or
     (T = 'CLong') or (T = 'CULong') or
     (T = 'Float32') or (T = 'Float64') or (T = 'Bool') or (T = 'Char') or
     (T = 'Pointer') or (T = 'CStr') or (Pos('^', T) = 1) or (Pos('cfn(', T) = 1) then
    Exit(True);
  if IsSpanType(T, Inner) then
    Exit(IsUnionPodType(Inner, Depth + 1));
  if (Pos('array[', T) = 1) and (Pos('] of ', T) > 0) then
  begin
    POf := Pos('] of ', T);
    Exit(IsUnionPodType(Copy(T, POf + 5, Length(T)), Depth + 1));
  end;
  if (T = 'String') or (Pos('array of ', T) = 1) or (Pos('map[', T) = 1) or
     (Pos('Box<', T) = 1) or (Pos('Task<', T) = 1) or (Pos('Channel<', T) = 1) or
     (Pos('fn(', T) = 1) or (Pos('Result<', T) = 1) or (Pos('Option<', T) = 1) then
    Exit(False);
  if Assigned(FSymbols) then
  begin
    Sym := FSymbols.ResolveTypeSymbol(T);
    if Assigned(Sym) and (Sym.Kind = skType) and Assigned(Sym.Node) then
    begin
      if Sym.Node is TASTEnumDecl then
        Exit(not TASTEnumDecl(Sym.Node).HasPayload);
      if (Sym.Node is TASTSubrangeDecl) or (Sym.Node is TASTSetDecl) then
        Exit(True);
      if Sym.Node is TASTArrayDecl then
        Exit((TASTArrayDecl(Sym.Node).Dims.Count > 0) and
             IsUnionPodType(TASTArrayDecl(Sym.Node).ElemType, Depth + 1));
      if Sym.Node is TASTRecordDecl then
      begin
        Rec := TASTRecordDecl(Sym.Node);
        for I := 0 to Rec.Fields.Count - 1 do
          if not IsUnionPodType(TASTRecordField(Rec.Fields[I]).TypeName, Depth + 1) then
            Exit(False);
        Exit(True);
      end;
    end;
  end;
  Result := False;
end;

function TDelSafeTypeChecker.IsSpanType(const AType: string; out ElemType: string): Boolean;
var
  S: string;
begin
  Result := False;
  ElemType := '';
  S := Trim(AType);
  if (Length(S) > 6) and (Copy(S, 1, 5) = 'Span<') and (S[Length(S)] = '>') then
  begin
    ElemType := Trim(Copy(S, 6, Length(S) - 6));
    Exit(True);
  end;
  if (Length(S) > 14) and (Copy(S, 1, 13) = 'ReadOnlySpan<') and (S[Length(S)] = '>') then
  begin
    ElemType := Trim(Copy(S, 14, Length(S) - 14));
    Exit(True);
  end;
  if (Length(S) > 7) and (Copy(S, 1, 6) = 'Slice<') and (S[Length(S)] = '>') then
  begin
    ElemType := Trim(Copy(S, 7, Length(S) - 7));
    Exit(True);
  end;
end;

function TDelSafeTypeChecker.IsReadOnlySpanType(const AType: string; out ElemType: string): Boolean;
var
  S: string;
begin
  Result := False;
  ElemType := '';
  S := NormalizeTypeName(ResolveAliasType(Trim(AType)));
  if (Length(S) > 14) and (Copy(S, 1, 13) = 'ReadOnlySpan<') and (S[Length(S)] = '>') then
  begin
    ElemType := Trim(Copy(S, 14, Length(S) - 14));
    Exit(True);
  end;
end;

function TDelSafeTypeChecker.ExprUsesTypeLayout(Expr: TASTExpr): Boolean;
var
  Call: TASTCallExpr;
  I: Integer;
begin
  Result := False;
  if Expr = nil then Exit;
  if Expr is TASTUnaryExpr then
    Exit(ExprUsesTypeLayout(TASTUnaryExpr(Expr).Expr));
  if Expr is TASTBinaryExpr then
    Exit(ExprUsesTypeLayout(TASTBinaryExpr(Expr).Left) or ExprUsesTypeLayout(TASTBinaryExpr(Expr).Right));
  if Expr is TASTCastExpr then
    Exit(ExprUsesTypeLayout(TASTCastExpr(Expr).Expr));
  if Expr is TASTMemberAccessExpr then
    Exit(ExprUsesTypeLayout(TASTMemberAccessExpr(Expr).Target));
  if Expr is TASTIndexExpr then
  begin
    if ExprUsesTypeLayout(TASTIndexExpr(Expr).Target) then Exit(True);
    for I := 0 to TASTIndexExpr(Expr).Indices.Count - 1 do
      if ExprUsesTypeLayout(TASTExpr(TASTIndexExpr(Expr).Indices[I])) then Exit(True);
    Exit(False);
  end;
  if Expr is TASTIfExpr then
    Exit(ExprUsesTypeLayout(TASTIfExpr(Expr).Condition) or
         ExprUsesTypeLayout(TASTIfExpr(Expr).ThenExpr) or
         ExprUsesTypeLayout(TASTIfExpr(Expr).ElseExpr));
  if Expr is TASTRecordWithExpr then
  begin
    if ExprUsesTypeLayout(TASTRecordWithExpr(Expr).BaseExpr) then Exit(True);
    for I := 0 to TASTRecordWithExpr(Expr).FieldExprs.Count - 1 do
      if ExprUsesTypeLayout(TASTExpr(TASTRecordWithExpr(Expr).FieldExprs[I])) then Exit(True);
    Exit(False);
  end;
  if Expr is TASTCallExpr then
  begin
    Call := TASTCallExpr(Expr);
    if SameText(Call.Callee, 'SizeOf') or SameText(Call.Callee, 'AlignOf') or SameText(Call.Callee, 'OffsetOf') then
      Exit(True);
    if Assigned(Call.CalleeExpr) and ExprUsesTypeLayout(Call.CalleeExpr) then Exit(True);
    for I := 0 to Call.Args.Count - 1 do
      if ExprUsesTypeLayout(TASTCallArg(Call.Args[I]).Expr) then Exit(True);
    Exit(False);
  end;
end;

function TDelSafeTypeChecker.ResolveAliasType(const AType: string): string;
var
  Cur: string;
  Sym: TSymbol;
  Hops: Integer;
begin
  Cur := Trim(AType);
  Hops := 0;
  while (Hops < 8) and Assigned(FSymbols) do
  begin
    Sym := FSymbols.ResolveTypeSymbol(Cur);
    if Assigned(Sym) and (Sym.Kind = skType) and (Sym.Node is TASTTypeAliasDecl) then
    begin
      if TASTTypeAliasDecl(Sym.Node).IsDistinct then
        Break;
      Cur := Trim(TASTTypeAliasDecl(Sym.Node).TargetType);
      Inc(Hops);
    end
    else
      Break;
  end;
  Result := Cur;
end;

function TDelSafeTypeChecker.ResolveUnderlyingType(const AType: string): string;
var
  Cur: string;
  Sym: TSymbol;
  Hops: Integer;
begin
  Cur := Trim(AType);
  Hops := 0;
  while (Hops < 8) and Assigned(FSymbols) do
  begin
    Sym := FSymbols.ResolveTypeSymbol(Cur);
    if Assigned(Sym) and (Sym.Kind = skType) and (Sym.Node is TASTTypeAliasDecl) then
    begin
      Cur := Trim(TASTTypeAliasDecl(Sym.Node).TargetType);
      Inc(Hops);
    end
    else
      Break;
  end;
  Result := Cur;
end;

function TDelSafeTypeChecker.IsDistinctType(const AType: string; out BaseType: string): Boolean;
var
  Cur: string;
  Sym: TSymbol;
begin
  Result := False;
  BaseType := '';
  Cur := NormalizeTypeName(ResolveAliasType(AType));
  if (Cur <> '') and Assigned(FSymbols) then
  begin
    Sym := FSymbols.ResolveTypeSymbol(Cur);
    if Assigned(Sym) and (Sym.Kind = skType) and (Sym.Node is TASTTypeAliasDecl) and
       TASTTypeAliasDecl(Sym.Node).IsDistinct then
    begin
      BaseType := TASTTypeAliasDecl(Sym.Node).TargetType;
      Exit(True);
    end;
  end;
end;

function TDelSafeTypeChecker.DistinctHintSuffix(const T1, T2: string): string;
var
  UnusedBase: string;
begin
  if IsDistinctType(T1, UnusedBase) or IsDistinctType(T2, UnusedBase) then
    Result := ' (distinct nominal type — convert explicitly with "as ..." or "TypeName(...)")'
  else
    Result := '';
end;

procedure TDelSafeTypeChecker.CheckMustUseDiscarded(Expr: TASTExpr; const RetType: string; ALine, ACol: Integer);
var
  NormRet, BaseAlias, Reason: string;
  Call: TASTCallExpr;
  Sym: TSymbol;
  FuncNode: TASTFunction;
begin
  NormRet := NormalizeTypeName(ResolveAliasType(RetType));
  if (NormRet = '') or SameText(NormRet, 'Void') or SameText(NormRet, 'Unknown') then
    Exit;

  if Pos('Result<', NormRet) = 1 then
    Error('E0966', Format('Unused "%s" value must be handled (use "?", "match", assign to a variable, or explicitly discard with "_ := ...")',
      [NormRet]), ALine, ACol);

  if Pos('Task<', NormRet) = 1 then
    Error('E0966', Format('Unused "%s" handle must be awaited or stored (use "await ...", assign to a variable, or explicitly discard with "_ := ...")',
      [NormRet]), ALine, ACol);

  if Expr is TASTCallExpr then
  begin
    Call := TASTCallExpr(Expr);
    if (Call.Callee <> '') and Assigned(FSymbols) then
    begin
      Sym := FSymbols.Resolve(Call.Callee);
      if Assigned(Sym) and (Sym.Kind = skFunction) and Assigned(Sym.Node) and (Sym.Node is TASTFunction) then
      begin
        FuncNode := TASTFunction(Sym.Node);
        if FuncNode.IsMustUse then
        begin
          Reason := FuncNode.MustUseReason;
          if Reason <> '' then
            Error('E0966', Format('Unused return value of @must_use function "%s": %s (assign or discard with "_ := ...")',
              [FuncNode.Name, Reason]), ALine, ACol)
          else
            Error('E0966', Format('Unused return value of @must_use function "%s" (assign to a variable or explicitly discard with "_ := ...")',
              [FuncNode.Name]), ALine, ACol);
        end;
      end;
    end;
  end;

  if Assigned(FSymbols) then
  begin
    BaseAlias := NormalizeTypeName(ResolveAliasType(RetType));
    Sym := FSymbols.ResolveTypeSymbol(BaseAlias);
    if Assigned(Sym) and (Sym.Kind = skType) and Assigned(Sym.Node) then
    begin
      if (Sym.Node is TASTRecordDecl) and TASTRecordDecl(Sym.Node).IsMustUse then
      begin
        Reason := TASTRecordDecl(Sym.Node).MustUseReason;
        if Reason <> '' then
          Error('E0966', Format('Unused @must_use value of type "%s": %s (assign or discard with "_ := ...")',
            [BaseAlias, Reason]), ALine, ACol)
        else
          Error('E0966', Format('Unused @must_use value of type "%s" (assign to a variable or explicitly discard with "_ := ...")',
            [BaseAlias]), ALine, ACol);
      end
      else if (Sym.Node is TASTEnumDecl) and TASTEnumDecl(Sym.Node).IsMustUse then
      begin
        Reason := TASTEnumDecl(Sym.Node).MustUseReason;
        if Reason <> '' then
          Error('E0966', Format('Unused @must_use value of type "%s": %s (assign or discard with "_ := ...")',
            [BaseAlias, Reason]), ALine, ACol)
        else
          Error('E0966', Format('Unused @must_use value of type "%s" (assign to a variable or explicitly discard with "_ := ...")',
            [BaseAlias]), ALine, ACol);
      end
      else if (Sym.Node is TASTTypeAliasDecl) and TASTTypeAliasDecl(Sym.Node).IsMustUse then
      begin
        Reason := TASTTypeAliasDecl(Sym.Node).MustUseReason;
        if Reason <> '' then
          Error('E0966', Format('Unused @must_use value of type "%s": %s (assign or discard with "_ := ...")',
            [BaseAlias, Reason]), ALine, ACol)
        else
          Error('E0966', Format('Unused @must_use value of type "%s" (assign to a variable or explicitly discard with "_ := ...")',
            [BaseAlias]), ALine, ACol);
      end;
    end;
  end;
end;

function TDelSafeTypeChecker.IsNumericType(const AType: string): Boolean;
var
  T: string;
begin
  T := ResolveAliasType(AType);
  Result := (T = 'Int8') or (T = 'Int16') or (T = 'Int32') or (T = 'Int64') or
            (T = 'UInt8') or (T = 'UInt16') or (T = 'UInt32') or (T = 'UInt64') or
            (T = 'USize') or (T = 'ISize') or
            (T = 'CChar') or (T = 'CShort') or (T = 'CInt') or (T = 'CUInt') or
            (T = 'CLong') or (T = 'CULong') or
            (T = 'Float32') or (T = 'Float64');
end;

function TDelSafeTypeChecker.IsIntegerType(const AType: string): Boolean;
var
  T: string;
begin
  T := ResolveAliasType(AType);
  Result := (T = 'Int8') or (T = 'Int16') or (T = 'Int32') or (T = 'Int64') or
            (T = 'UInt8') or (T = 'UInt16') or (T = 'UInt32') or (T = 'UInt64') or
            (T = 'USize') or (T = 'ISize') or
            (T = 'CChar') or (T = 'CShort') or (T = 'CInt') or (T = 'CUInt') or
            (T = 'CLong') or (T = 'CULong') or
            (T = 'IntLiteral');
end;

function TDelSafeTypeChecker.IsAtomicIntType(const AType: string): Boolean;
var
  T: string;
begin
  T := NormalizeTypeName(ResolveAliasType(AType));
  Result := (T = 'Int32') or (T = 'UInt32') or (T = 'Int64') or (T = 'UInt64') or
            (T = 'ISize') or (T = 'USize');
end;

function TDelSafeTypeChecker.IsAtomicType(const AType: string): Boolean;
var
  T: string;
begin
  T := NormalizeTypeName(ResolveAliasType(AType));
  Result := IsAtomicIntType(T) or (T = 'Pointer') or ((Length(T) > 1) and (T[1] = '^'));
end;

function TDelSafeTypeChecker.IsSetType(const AType: string): Boolean;
var
  Sym: TSymbol;
  T: string;
begin
  T := ResolveAliasType(AType);
  if (Pos('set of', T) > 0) or (T = 'SetLiteral') then
    Exit(True);
  if Assigned(FSymbols) then
  begin
    Sym := FSymbols.ResolveTypeSymbol(T);
    if (Sym <> nil) and (Sym.Kind = skType) and (Sym.Node is TASTSetDecl) then
      Exit(True);
  end;
  Result := False;
end;

function TDelSafeTypeChecker.IsDynamicArrayType(const AType: string; out ElemType: string): Boolean;
var
  Sym: TSymbol;
  ArrDecl: TASTArrayDecl;
  T: string;
begin
  ElemType := '';
  T := ResolveAliasType(AType);
  if Pos('array of ', T) = 1 then
  begin
    ElemType := Trim(Copy(T, 10, Length(T)));
    Exit(True);
  end;
  if Assigned(FSymbols) then
  begin
    Sym := FSymbols.ResolveTypeSymbol(T);
    if (Sym <> nil) and (Sym.Kind = skType) and (Sym.Node is TASTArrayDecl) then
    begin
      ArrDecl := TASTArrayDecl(Sym.Node);
      if ArrDecl.Dims.Count = 0 then
      begin
        ElemType := ArrDecl.ElemType;
        Exit(True);
      end;
    end;
  end;
  Result := False;
end;

function TDelSafeTypeChecker.IsArrayType(const AType: string; out ElemType: string; out IsFixed: Boolean; out FirstDim: Integer): Boolean;
var
  T, DimsPart: string;
  P1, P2: Integer;
  Sym: TSymbol;
  ArrDecl: TASTArrayDecl;
begin
  ElemType := '';
  IsFixed := False;
  FirstDim := 0;
  T := ResolveAliasType(AType);
  if IsDynamicArrayType(T, ElemType) then
    Exit(True);
  if Pos('array[', T) = 1 then
  begin
    P1 := Pos('[', T);
    P2 := Pos('] of ', T);
    if P2 > P1 then
    begin
      DimsPart := Trim(Copy(T, P1 + 1, P2 - P1 - 1));
      ElemType := Trim(Copy(T, P2 + 5, Length(T)));
      IsFixed := True;
      FirstDim := StrToIntDef(DimsPart, 0);
      Exit(True);
    end;
  end;
  if Assigned(FSymbols) then
  begin
    Sym := FSymbols.ResolveTypeSymbol(T);
    if Assigned(Sym) and (Sym.Kind = skType) and (Sym.Node is TASTArrayDecl) then
    begin
      ArrDecl := TASTArrayDecl(Sym.Node);
      ElemType := ArrDecl.ElemType;
      IsFixed := ArrDecl.Dims.Count > 0;
      if IsFixed then
        FirstDim := StrToIntDef(ArrDecl.Dims[0], 0);
      Exit(True);
    end;
  end;
  Result := False;
end;

function TDelSafeTypeChecker.InferArrayLiteralElemType(SetLit: TASTSetLiteralExpr): string;
var
  I: Integer;
  ET: string;
begin
  if (not Assigned(SetLit)) or (SetLit.Elements.Count = 0) then
    Exit('Int32');
  Result := '';
  for I := 0 to SetLit.Elements.Count - 1 do
  begin
    ET := CheckExpr(TASTExpr(SetLit.Elements[I]));
    if ET = 'IntLiteral' then ET := 'Int32'
    else if ET = 'FloatLiteral' then ET := 'Float64';
    if Result = '' then
      Result := ET
    else if not TypesAreCompatible(Result, ET) then
      Error('E0308', Format('Array literal element %d (%s) is incompatible with type "%s"', [I + 1, ET, Result]), SetLit.Line, SetLit.Col);
  end;
  if Result = '' then Result := 'Int32';
end;

function TDelSafeTypeChecker.IsValueOptionType(const AType: string): Boolean;
var
  T, Inner: string;
begin
  T := ResolveAliasType(AType);
  if Pos('Option<', T) <> 1 then Exit(False);
  Inner := ResolveAliasType(Trim(Copy(T, 8, Length(T) - 8)));
  Result := (Inner <> '') and (Pos('Box<', Inner) <> 1) and (Pos('^', Inner) <> 1) and (Inner <> 'Pointer');
end;

function TDelSafeTypeChecker.SplitResultTypes(const AType: string; out ValType, ErrType: string): Boolean;
var
  T, Inner: string;
  I, Depth, CommaPos: Integer;
begin
  ValType := 'Float64';
  ErrType := 'Int32';
  T := ResolveAliasType(AType);
  if Pos('Result<', T) <> 1 then Exit(False);
  Inner := Copy(T, 8, Length(T) - 8);
  Depth := 0;
  CommaPos := 0;
  for I := 1 to Length(Inner) do
  begin
    if Inner[I] = '<' then Inc(Depth)
    else if Inner[I] = '>' then Dec(Depth)
    else if (Inner[I] = ',') and (Depth = 0) then
    begin
      CommaPos := I;
      Break;
    end;
  end;
  if CommaPos > 0 then
  begin
    ValType := Trim(Copy(Inner, 1, CommaPos - 1));
    ErrType := Trim(Copy(Inner, CommaPos + 1, Length(Inner)));
    Exit(True);
  end;
  Result := False;
end;

function TDelSafeTypeChecker.SplitGenericType(const AType: string; out BaseName: string; Args: TStringList): Boolean;
var
  T, Inner, Cur: string;
  PStart, PEnd, I, DepthAngle, DepthParen, DepthBracket: Integer;
begin
  Result := False;
  BaseName := '';
  Args.Clear;
  T := Trim(AType);
  PStart := Pos('<', T);
  if (PStart <= 1) or (T[Length(T)] <> '>') then Exit;
  PEnd := Length(T);
  BaseName := Trim(Copy(T, 1, PStart - 1));
  Inner := Copy(T, PStart + 1, PEnd - PStart - 1);
  if Trim(Inner) = '' then Exit;

  DepthAngle := 0;
  DepthParen := 0;
  DepthBracket := 0;
  Cur := '';
  for I := 1 to Length(Inner) do
  begin
    case Inner[I] of
      '<': Inc(DepthAngle);
      '>': Dec(DepthAngle);
      '(': Inc(DepthParen);
      ')': Dec(DepthParen);
      '[': Inc(DepthBracket);
      ']': Dec(DepthBracket);
    end;
    if (Inner[I] = ',') and (DepthAngle = 0) and (DepthParen = 0) and (DepthBracket = 0) then
    begin
      Args.Add(Trim(Cur));
      Cur := '';
    end
    else
      Cur := Cur + Inner[I];
  end;
  if Trim(Cur) <> '' then
    Args.Add(Trim(Cur));
  Result := (BaseName <> '') and (Args.Count > 0);
end;

function TDelSafeTypeChecker.SplitTupleTypes(const AType: string; Elems: TStringList): Boolean;
var
  T, Inner, Cur: string;
  I, DepthAngle, DepthParen, DepthBracket: Integer;
begin
  Result := False;
  Elems.Clear;
  T := Trim(AType);
  if (Length(T) < 5) or (T[1] <> '(') or (T[Length(T)] <> ')') then Exit;
  Inner := Copy(T, 2, Length(T) - 2);
  DepthAngle := 0;
  DepthParen := 0;
  DepthBracket := 0;
  Cur := '';
  for I := 1 to Length(Inner) do
  begin
    case Inner[I] of
      '<': Inc(DepthAngle);
      '>': Dec(DepthAngle);
      '(': Inc(DepthParen);
      ')': Dec(DepthParen);
      '[': Inc(DepthBracket);
      ']': Dec(DepthBracket);
    end;
    if (Inner[I] = ',') and (DepthAngle = 0) and (DepthParen = 0) and (DepthBracket = 0) then
    begin
      Elems.Add(Trim(Cur));
      Cur := '';
    end
    else
      Cur := Cur + Inner[I];
  end;
  if Trim(Cur) <> '' then
    Elems.Add(Trim(Cur));
  Result := (DepthAngle = 0) and (DepthParen = 0) and (DepthBracket = 0) and (Elems.Count >= 2);
end;

function TDelSafeTypeChecker.SplitFnType(const AType: string; ParamTypes: TStringList; out RetType: string): Boolean;
var
  T, Inner, Cur, AfterParen: string;
  I, DepthParen, DepthAngle, DepthBracket, ClosePos, ArrowPos: Integer;
begin
  Result := False;
  ParamTypes.Clear;
  RetType := 'Void';
  T := Trim(AType);
  if Pos('fn(', T) <> 1 then Exit;

  DepthParen := 0;
  DepthAngle := 0;
  DepthBracket := 0;
  ClosePos := 0;
  for I := 3 to Length(T) do
  begin
    case T[I] of
      '(': Inc(DepthParen);
      ')':
        begin
          Dec(DepthParen);
          if DepthParen = 0 then
          begin
            ClosePos := I;
            Break;
          end;
        end;
    end;
  end;
  if ClosePos = 0 then Exit;

  AfterParen := Trim(Copy(T, ClosePos + 1, Length(T)));
  ArrowPos := Pos('->', AfterParen);
  if ArrowPos <> 1 then Exit;
  RetType := Trim(Copy(AfterParen, 3, Length(AfterParen)));

  Inner := Trim(Copy(T, 4, ClosePos - 4));
  if Inner <> '' then
  begin
    DepthParen := 0;
    DepthAngle := 0;
    DepthBracket := 0;
    Cur := '';
    for I := 1 to Length(Inner) do
    begin
      case Inner[I] of
        '<': Inc(DepthAngle);
        '>': Dec(DepthAngle);
        '(': Inc(DepthParen);
        ')': Dec(DepthParen);
        '[': Inc(DepthBracket);
        ']': Dec(DepthBracket);
      end;
      if (Inner[I] = ',') and (DepthAngle = 0) and (DepthParen = 0) and (DepthBracket = 0) then
      begin
        ParamTypes.Add(Trim(Cur));
        Cur := '';
      end
      else
        Cur := Cur + Inner[I];
    end;
    if Trim(Cur) <> '' then
      ParamTypes.Add(Trim(Cur));
  end;
  Result := RetType <> '';
end;

function TDelSafeTypeChecker.SplitCFnType(const AType: string; ParamTypes: TStringList; out RetType: string): Boolean;
var
  T, Inner, Cur, AfterParen: string;
  I, DepthParen, DepthAngle, DepthBracket, ClosePos, ArrowPos: Integer;
begin
  Result := False;
  ParamTypes.Clear;
  RetType := 'Void';
  T := Trim(AType);
  if Pos('cfn(', T) <> 1 then Exit;

  DepthParen := 0;
  ClosePos := 0;
  for I := 4 to Length(T) do
  begin
    case T[I] of
      '(': Inc(DepthParen);
      ')':
        begin
          Dec(DepthParen);
          if DepthParen = 0 then
          begin
            ClosePos := I;
            Break;
          end;
        end;
    end;
  end;
  if ClosePos = 0 then Exit;

  AfterParen := Trim(Copy(T, ClosePos + 1, Length(T)));
  ArrowPos := Pos('->', AfterParen);
  if ArrowPos <> 1 then Exit;
  RetType := Trim(Copy(AfterParen, 3, Length(AfterParen)));

  Inner := Trim(Copy(T, 5, ClosePos - 5));
  if Inner <> '' then
  begin
    DepthParen := 0;
    DepthAngle := 0;
    DepthBracket := 0;
    Cur := '';
    for I := 1 to Length(Inner) do
    begin
      case Inner[I] of
        '<': Inc(DepthAngle);
        '>': Dec(DepthAngle);
        '(': Inc(DepthParen);
        ')': Dec(DepthParen);
        '[': Inc(DepthBracket);
        ']': Dec(DepthBracket);
      end;
      if (Inner[I] = ',') and (DepthAngle = 0) and (DepthParen = 0) and (DepthBracket = 0) then
      begin
        ParamTypes.Add(Trim(Cur));
        Cur := '';
      end
      else
        Cur := Cur + Inner[I];
    end;
    if Trim(Cur) <> '' then
      ParamTypes.Add(Trim(Cur));
  end;
  Result := RetType <> '';
end;

function TDelSafeTypeChecker.EnsureTupleRecord(ElemTypes: TStringList; ALine, ACol: Integer): string;
var
  I: Integer;
  NormT, RecName: string;
  ExistingSym, NewSym: TSymbol;
  RecDecl: TASTRecordDecl;
  FieldNode: TASTRecordField;
begin
  RecName := 'Tuple' + IntToStr(ElemTypes.Count);
  for I := 0 to ElemTypes.Count - 1 do
  begin
    NormT := NormalizeTypeName(ElemTypes[I]);
    ElemTypes[I] := NormT;
    if not FSymbols.ResolveType(NormT) then
      Error('E0412', Format('Unknown type "%s" in tuple type', [NormT]), ALine, ACol);
    RecName := RecName + '__' + MangleTypeName(NormT);
  end;

  ExistingSym := FSymbols.GlobalScope.ResolveType(RecName);
  if not Assigned(ExistingSym) then
    ExistingSym := FSymbols.ResolveTypeSymbol(RecName);
  if Assigned(ExistingSym) then
    Exit(RecName);

  RecDecl := TASTRecordDecl.Create(ALine, ACol, RecName);
  RecDecl.IsPublic := True;
  for I := 0 to ElemTypes.Count - 1 do
  begin
    FieldNode := TASTRecordField.Create(ALine, ACol, 'item' + IntToStr(I), ElemTypes[I]);
    FieldNode.IsPublic := True;
    RecDecl.Fields.Add(FieldNode);
  end;

  NewSym := TSymbol.Create(RecName, skType, RecName, ALine, ACol, True, owNone, RecDecl);
  NewSym.IsPublic := True;
  FSymbols.GlobalScope.Define(NewSym);
  if Assigned(FModule) then
    FModule.Types.Add(RecDecl);
  Result := RecName;
end;

function TDelSafeTypeChecker.BuildFuncSignatureType(Func: TASTFunction): string;
var
  I: Integer;
  PList, RetT: string;
begin
  PList := '';
  for I := 0 to Func.Params.Count - 1 do
  begin
    if I > 0 then PList := PList + ', ';
    PList := PList + NormalizeTypeName(TASTParam(Func.Params[I]).TypeName);
  end;
  if Func.IsProcedure then
    RetT := 'Void'
  else
    RetT := NormalizeTypeName(Func.ReturnType);
  Result := 'fn(' + PList + ') -> ' + RetT;
end;

function TDelSafeTypeChecker.BuildCFuncSignatureType(Func: TASTFunction): string;
var
  I: Integer;
  PList, RetT: string;
begin
  PList := '';
  for I := 0 to Func.Params.Count - 1 do
  begin
    if I > 0 then PList := PList + ', ';
    PList := PList + NormalizeTypeName(TASTParam(Func.Params[I]).TypeName);
  end;
  if Func.IsProcedure then
    RetT := 'Void'
  else
    RetT := NormalizeTypeName(Func.ReturnType);
  Result := 'cfn(' + PList + ') -> ' + RetT;
end;

function TDelSafeTypeChecker.MangleTypeName(const AType: string): string;
var
  T, BaseName, Res, RetT: string;
  Args: TStringList;
  I: Integer;
  Ch: Char;
begin
  T := Trim(AType);
  if T = '' then Exit('');
  if Pos('^', T) = 1 then
    Exit('ptr_' + MangleTypeName(Copy(T, 2, Length(T))));
  if Pos('array of ', T) = 1 then
    Exit('arr_' + MangleTypeName(Copy(T, 10, Length(T))));
  if IsReadOnlySpanType(T, BaseName) then
    Exit('ROSpan_' + MangleTypeName(BaseName));
  if IsSpanType(T, BaseName) then
    Exit('Span_' + MangleTypeName(BaseName));

  Args := TStringList.Create;
  try
    if SplitFnType(T, Args, RetT) then
    begin
      if Args.Count = 0 then
        Res := 'Fn__void'
      else
      begin
        Res := 'Fn';
        for I := 0 to Args.Count - 1 do
          Res := Res + '__' + MangleTypeName(Args[I]);
      end;
      Exit(Res + '__ret__' + MangleTypeName(RetT));
    end;
    if SplitCFnType(T, Args, RetT) then
    begin
      if Args.Count = 0 then
        Res := 'CFn__void'
      else
      begin
        Res := 'CFn';
        for I := 0 to Args.Count - 1 do
          Res := Res + '__' + MangleTypeName(Args[I]);
      end;
      Exit(Res + '__ret__' + MangleTypeName(RetT));
    end;
    if SplitTupleTypes(T, Args) then
    begin
      Res := 'Tuple' + IntToStr(Args.Count);
      for I := 0 to Args.Count - 1 do
        Res := Res + '__' + MangleTypeName(Args[I]);
      Exit(Res);
    end;
    if SplitGenericType(T, BaseName, Args) then
    begin
      Res := BaseName;
      for I := 0 to Args.Count - 1 do
        Res := Res + '__' + MangleTypeName(Args[I]);
      Exit(Res);
    end;
  finally
    Args.Free;
  end;

  Res := '';
  for I := 1 to Length(T) do
  begin
    Ch := T[I];
    if Ch in ['A'..'Z', 'a'..'z', '0'..'9', '_'] then
      Res := Res + Ch
    else if (Res = '') or (Res[Length(Res)] <> '_') then
      Res := Res + '_';
  end;
  Result := Res;
end;

function TDelSafeTypeChecker.SubstituteGenericType(const AType: string; GenericParams, ConcreteArgs: TStringList): string;
var
  T, BaseName, ElemType, Prefix, KeyT, ValT, RetT: string;
  Args: TStringList;
  I, POf, PClose: Integer;
begin
  T := Trim(AType);
  if T = '' then Exit('');
  for I := 0 to GenericParams.Count - 1 do
  begin
    if (I < ConcreteArgs.Count) and SameText(T, GenericParams[I]) then
      Exit(ConcreteArgs[I]);
  end;

  if Pos('^', T) = 1 then
    Exit('^' + SubstituteGenericType(Copy(T, 2, Length(T)), GenericParams, ConcreteArgs));

  if Pos('array of ', T) = 1 then
    Exit('array of ' + SubstituteGenericType(Trim(Copy(T, 10, Length(T))), GenericParams, ConcreteArgs));

  if Pos('array[', T) = 1 then
  begin
    POf := Pos(' of ', T);
    if POf > 0 then
    begin
      Prefix := Copy(T, 1, POf + 3);
      ElemType := Trim(Copy(T, POf + 4, Length(T)));
      Exit(Prefix + SubstituteGenericType(ElemType, GenericParams, ConcreteArgs));
    end;
  end;

  if Pos('map[', T) = 1 then
  begin
    PClose := Pos(']', T);
    if PClose > 4 then
    begin
      KeyT := Trim(Copy(T, 5, PClose - 5));
      ValT := Trim(Copy(T, PClose + 1, Length(T)));
      Exit('map[' + SubstituteGenericType(KeyT, GenericParams, ConcreteArgs) + '] ' +
        SubstituteGenericType(ValT, GenericParams, ConcreteArgs));
    end;
  end;

  if IsReadOnlySpanType(T, ElemType) then
    Exit('ReadOnlySpan<' + NormalizeTypeName(SubstituteGenericType(ElemType, GenericParams, ConcreteArgs)) + '>');
  if IsSpanType(T, ElemType) then
    Exit('Span<' + NormalizeTypeName(SubstituteGenericType(ElemType, GenericParams, ConcreteArgs)) + '>');

  Args := TStringList.Create;
  try
    if SplitFnType(T, Args, RetT) then
    begin
      Result := 'fn(';
      for I := 0 to Args.Count - 1 do
      begin
        if I > 0 then Result := Result + ', ';
        Result := Result + SubstituteGenericType(Args[I], GenericParams, ConcreteArgs);
      end;
      Result := Result + ') -> ' + SubstituteGenericType(RetT, GenericParams, ConcreteArgs);
      Exit;
    end;
    if SplitCFnType(T, Args, RetT) then
    begin
      Result := 'cfn(';
      for I := 0 to Args.Count - 1 do
      begin
        if I > 0 then Result := Result + ', ';
        Result := Result + SubstituteGenericType(Args[I], GenericParams, ConcreteArgs);
      end;
      Result := Result + ') -> ' + SubstituteGenericType(RetT, GenericParams, ConcreteArgs);
      Exit;
    end;
    if SplitTupleTypes(T, Args) then
    begin
      Result := '(';
      for I := 0 to Args.Count - 1 do
      begin
        if I > 0 then Result := Result + ', ';
        Result := Result + SubstituteGenericType(Args[I], GenericParams, ConcreteArgs);
      end;
      Result := Result + ')';
      Exit;
    end;
    if SplitGenericType(T, BaseName, Args) then
    begin
      Result := BaseName + '<';
      for I := 0 to Args.Count - 1 do
      begin
        if I > 0 then Result := Result + ', ';
        Result := Result + SubstituteGenericType(Args[I], GenericParams, ConcreteArgs);
      end;
      Result := Result + '>';
      Exit;
    end;
  finally
    Args.Free;
  end;

  Result := T;
end;

function TDelSafeTypeChecker.InstantiateGenericRecord(RecDecl: TASTRecordDecl; TypeArgs: TStringList; ALine, ACol: Integer): string;
var
  I: Integer;
  NormArgs: TStringList;
  Mangled, FieldType: string;
  ExistingSym, NewSym: TSymbol;
  MonoRec: TASTRecordDecl;
  SrcField, NewField: TASTRecordField;
begin
  if RecDecl.GenericParams.Count <> TypeArgs.Count then
    Error('E0061', Format('Generic record "%s" expects %d type argument(s), but got %d',
      [RecDecl.Name, RecDecl.GenericParams.Count, TypeArgs.Count]), ALine, ACol);

  NormArgs := TStringList.Create;
  try
    Mangled := RecDecl.Name;
    for I := 0 to TypeArgs.Count - 1 do
    begin
      NormArgs.Add(NormalizeTypeName(TypeArgs[I]));
      Mangled := Mangled + '__' + MangleTypeName(NormArgs[I]);
    end;

    ExistingSym := FSymbols.GlobalScope.ResolveType(Mangled);
    if not Assigned(ExistingSym) then
      ExistingSym := FSymbols.ResolveTypeSymbol(Mangled);
    if Assigned(ExistingSym) then
      Exit(Mangled);

    MonoRec := TASTRecordDecl.Create(RecDecl.Line, RecDecl.Col, Mangled);
    MonoRec.TemplateName := RecDecl.Name;
    MonoRec.ConcreteGenericArgs.AddStrings(NormArgs);
    MonoRec.IsPublic := RecDecl.IsPublic;
    MonoRec.SourceModule := RecDecl.SourceModule;
    MonoRec.IsPacked := RecDecl.IsPacked;
    MonoRec.HasBitfields := RecDecl.HasBitfields;
    MonoRec.IsUnion := RecDecl.IsUnion;
    MonoRec.IsReprC := RecDecl.IsReprC;
    MonoRec.AlignBytes := RecDecl.AlignBytes;

    // Define symbol in global scope before field normalization to break pointer self-cycles
    NewSym := TSymbol.Create(Mangled, skType, Mangled, RecDecl.Line, RecDecl.Col, True, owNone, MonoRec);
    NewSym.IsPublic := RecDecl.IsPublic;
    NewSym.SourceModule := RecDecl.SourceModule;
    FSymbols.GlobalScope.Define(NewSym);

    for I := 0 to RecDecl.Fields.Count - 1 do
    begin
      SrcField := TASTRecordField(RecDecl.Fields[I]);
      FieldType := NormalizeTypeName(SubstituteGenericType(SrcField.TypeName, RecDecl.GenericParams, NormArgs));
      if not FSymbols.ResolveType(FieldType) then
        Error('E0412', Format('Unknown type "%s" while instantiating "%s"', [FieldType, Mangled]), ALine, ACol);
      NewField := TASTRecordField.Create(SrcField.Line, SrcField.Col, SrcField.Name, FieldType, SrcField.BitWidth);
      NewField.IsPublic := SrcField.IsPublic;
      NewField.HasExplicitVis := SrcField.HasExplicitVis;
      NewField.SourceModule := SrcField.SourceModule;
      MonoRec.Fields.Add(NewField);
    end;

    if Assigned(FModule) then
      FModule.Types.Add(MonoRec);
    Result := Mangled;
  finally
    NormArgs.Free;
  end;
end;

function TDelSafeTypeChecker.NormalizeTypeName(const AType: string): string;
var
  T, BaseName, Prefix, ElemType, KeyT, ValT, Joined, RetT: string;
  Args: TStringList;
  I, POf, PClose: Integer;
  Sym: TSymbol;
  RecDecl: TASTRecordDecl;
  AllResolved: Boolean;
begin
  T := Trim(AType);
  if T = '' then Exit('');

  if Pos('^', T) = 1 then
    Exit('^' + NormalizeTypeName(Copy(T, 2, Length(T))));

  if Pos('array of ', T) = 1 then
    Exit('array of ' + NormalizeTypeName(Trim(Copy(T, 10, Length(T)))));

  if Pos('array[', T) = 1 then
  begin
    POf := Pos(' of ', T);
    if POf > 0 then
    begin
      Prefix := Copy(T, 1, POf + 3);
      ElemType := Trim(Copy(T, POf + 4, Length(T)));
      Exit(Prefix + NormalizeTypeName(ElemType));
    end;
  end;

  if Pos('map[', T) = 1 then
  begin
    PClose := Pos(']', T);
    if PClose > 4 then
    begin
      KeyT := Trim(Copy(T, 5, PClose - 5));
      ValT := Trim(Copy(T, PClose + 1, Length(T)));
      Exit('map[' + NormalizeTypeName(KeyT) + '] ' + NormalizeTypeName(ValT));
    end;
  end;

  Args := TStringList.Create;
  try
    if SplitFnType(T, Args, RetT) then
    begin
      Joined := 'fn(';
      for I := 0 to Args.Count - 1 do
      begin
        Args[I] := NormalizeTypeName(Args[I]);
        if I > 0 then Joined := Joined + ', ';
        Joined := Joined + Args[I];
      end;
      RetT := NormalizeTypeName(RetT);
      Exit(Joined + ') -> ' + RetT);
    end;

    if SplitCFnType(T, Args, RetT) then
    begin
      Joined := 'cfn(';
      for I := 0 to Args.Count - 1 do
      begin
        Args[I] := NormalizeTypeName(Args[I]);
        if I > 0 then Joined := Joined + ', ';
        Joined := Joined + Args[I];
      end;
      RetT := NormalizeTypeName(RetT);
      Exit(Joined + ') -> ' + RetT);
    end;

    if SplitTupleTypes(T, Args) then
    begin
      AllResolved := Assigned(FSymbols);
      for I := 0 to Args.Count - 1 do
      begin
        Args[I] := NormalizeTypeName(Args[I]);
        if AllResolved and (not FSymbols.ResolveType(Args[I])) then
          AllResolved := False;
      end;
      if AllResolved then
        Exit(EnsureTupleRecord(Args, 0, 0));
      Joined := '(';
      for I := 0 to Args.Count - 1 do
      begin
        if I > 0 then Joined := Joined + ', ';
        Joined := Joined + Args[I];
      end;
      Exit(Joined + ')');
    end;

    if SplitGenericType(T, BaseName, Args) then
    begin
      for I := 0 to Args.Count - 1 do
        Args[I] := NormalizeTypeName(Args[I]);

      Joined := BaseName + '<';
      for I := 0 to Args.Count - 1 do
      begin
        if I > 0 then Joined := Joined + ', ';
        Joined := Joined + Args[I];
      end;
      Joined := Joined + '>';

      if SameText(BaseName, 'Span') or SameText(BaseName, 'Slice') then
        Exit('Span<' + Args[0] + '>');

      if SameText(BaseName, 'Option') or SameText(BaseName, 'Result') or
         SameText(BaseName, 'Box') or SameText(BaseName, 'Task') then
        Exit(Joined);

      if Assigned(FSymbols) then
      begin
        Sym := FSymbols.ResolveTypeSymbol(BaseName);
        if Assigned(Sym) and (Sym.Node is TASTRecordDecl) and (TASTRecordDecl(Sym.Node).GenericParams.Count > 0) then
        begin
          RecDecl := TASTRecordDecl(Sym.Node);
          for I := 0 to Args.Count - 1 do
            if not FSymbols.ResolveType(Args[I]) then
              Exit(Joined);
          Exit(InstantiateGenericRecord(RecDecl, Args, RecDecl.Line, RecDecl.Col));
        end;
      end;
      Exit(Joined);
    end;
  finally
    Args.Free;
  end;

  Result := T;
end;

function TDelSafeTypeChecker.UnifyGenericTypes(const FormalType, ActualType: string; GenericParams, Inferred: TStringList): Boolean;
var
  F, A, FormalBase, ActualBase, FormalElem, ActualElem, FormalKey, FormalVal, ActualKey, ActualVal: string;
  FormalRet, ActualRet: string;
  FArgs, AArgs: TStringList;
  I: Integer;
  Sym: TSymbol;
  RecDecl: TASTRecordDecl;
begin
  F := Trim(FormalType);
  A := NormalizeTypeName(ResolveAliasType(Trim(ActualType)));

  for I := 0 to GenericParams.Count - 1 do
  begin
    if SameText(F, GenericParams[I]) then
    begin
      if (Inferred[I] = '') or (Inferred[I] = 'IntLiteral') or (Inferred[I] = 'FloatLiteral') then
        Inferred[I] := A;
      Exit(True);
    end;
  end;

  if (Pos('^', F) = 1) and (Pos('^', A) = 1) then
    Exit(UnifyGenericTypes(Copy(F, 2, Length(F)), Copy(A, 2, Length(A)), GenericParams, Inferred));

  if IsDynamicArrayType(F, FormalElem) and IsDynamicArrayType(A, ActualElem) then
    Exit(UnifyGenericTypes(FormalElem, ActualElem, GenericParams, Inferred));

  if IsSpanType(F, FormalElem) and IsSpanType(A, ActualElem) then
    Exit(UnifyGenericTypes(FormalElem, ActualElem, GenericParams, Inferred));

  if IsMapType(F, FormalKey, FormalVal) and IsMapType(A, ActualKey, ActualVal) then
    Exit(UnifyGenericTypes(FormalKey, ActualKey, GenericParams, Inferred) and
         UnifyGenericTypes(FormalVal, ActualVal, GenericParams, Inferred));

  FArgs := TStringList.Create;
  AArgs := TStringList.Create;
  try
    if (SplitFnType(F, FArgs, FormalRet) and SplitFnType(A, AArgs, ActualRet) and (FArgs.Count = AArgs.Count)) or
       (SplitCFnType(F, FArgs, FormalRet) and SplitCFnType(A, AArgs, ActualRet) and (FArgs.Count = AArgs.Count)) then
    begin
      Result := True;
      for I := 0 to FArgs.Count - 1 do
        if not UnifyGenericTypes(FArgs[I], AArgs[I], GenericParams, Inferred) then
          Result := False;
      if not UnifyGenericTypes(FormalRet, ActualRet, GenericParams, Inferred) then
        Result := False;
      Exit;
    end;

    if SplitTupleTypes(F, FArgs) then
    begin
      if SplitTupleTypes(A, AArgs) and (FArgs.Count = AArgs.Count) then
      begin
        Result := True;
        for I := 0 to FArgs.Count - 1 do
          if not UnifyGenericTypes(FArgs[I], AArgs[I], GenericParams, Inferred) then
            Result := False;
        Exit;
      end;
      if Assigned(FSymbols) then
      begin
        Sym := FSymbols.ResolveTypeSymbol(A);
        if Assigned(Sym) and (Sym.Node is TASTRecordDecl) and (Pos('Tuple', TASTRecordDecl(Sym.Node).Name) = 1) and
           (TASTRecordDecl(Sym.Node).Fields.Count = FArgs.Count) then
        begin
          RecDecl := TASTRecordDecl(Sym.Node);
          Result := True;
          for I := 0 to FArgs.Count - 1 do
            if not UnifyGenericTypes(FArgs[I], TASTRecordField(RecDecl.Fields[I]).TypeName, GenericParams, Inferred) then
              Result := False;
          Exit;
        end;
      end;
    end;

    if SplitGenericType(F, FormalBase, FArgs) then
    begin
      if SplitGenericType(A, ActualBase, AArgs) and SameText(FormalBase, ActualBase) and (FArgs.Count = AArgs.Count) then
      begin
        Result := True;
        for I := 0 to FArgs.Count - 1 do
          if not UnifyGenericTypes(FArgs[I], AArgs[I], GenericParams, Inferred) then
            Result := False;
        Exit;
      end;
      if Assigned(FSymbols) then
      begin
        Sym := FSymbols.ResolveTypeSymbol(A);
        if Assigned(Sym) and (Sym.Node is TASTRecordDecl) then
        begin
          RecDecl := TASTRecordDecl(Sym.Node);
          if (RecDecl.TemplateName <> '') and SameText(RecDecl.TemplateName, FormalBase) and
             (RecDecl.ConcreteGenericArgs.Count = FArgs.Count) then
          begin
            Result := True;
            for I := 0 to FArgs.Count - 1 do
              if not UnifyGenericTypes(FArgs[I], RecDecl.ConcreteGenericArgs[I], GenericParams, Inferred) then
                Result := False;
            Exit;
          end;
        end;
      end;
    end;
  finally
    FArgs.Free;
    AArgs.Free;
  end;

  Result := True;
end;

procedure TDelSafeTypeChecker.AnnotateMonadExpr(Expr: TASTExpr; const ExpectedType: string);
var
  T, ExpRet, ElemT, BaseName: string;
  Call: TASTCallExpr;
  IfE: TASTIfExpr;
  ME: TASTMatchExpr;
  Tup: TASTTupleLiteralExpr;
  Lam: TASTLambdaExpr;
  UnE: TASTUnaryExpr;
  SetL: TASTSetLiteralExpr;
  RecDecl: TASTRecordDecl;
  Sym: TSymbol;
  FnNode: TASTFunction;
  ExpParams, GArgs: TStringList;
  I, FirstD: Integer;
  IsFixArr: Boolean;
begin
  if not Assigned(Expr) then Exit;
  T := NormalizeTypeName(ResolveAliasType(ExpectedType));
  if T = '' then Exit;

  if Expr is TASTIdentifierExpr then
  begin
    if (SameText(TASTIdentifierExpr(Expr).Name, 'None') or (TASTIdentifierExpr(Expr).Name = '__ValueNone')) and
       IsValueOptionType(T) then
    begin
      TASTIdentifierExpr(Expr).Name := '__ValueNone';
      TASTIdentifierExpr(Expr).ResolvedMonadType := T;
    end
    else if (Pos('cfn(', T) = 1) and Assigned(FSymbols) then
    begin
      Sym := FSymbols.Resolve(TASTIdentifierExpr(Expr).Name);
      if Assigned(Sym) and (Sym.Kind = skFunction) and (Sym.Node is TASTFunction) then
      begin
        FnNode := TASTFunction(Sym.Node);
        if (FnNode.GenericParams.Count > 0) or (FnNode.GenericParam <> '') then
          Error('E0308', Format('Generic routine "%s" cannot be used as C-ABI function pointer "%s"', [FnNode.Name, T]), Expr.Line, Expr.Col);
        if FnNode.IsAsync then
          Error('E0308', Format('Async routine "%s" cannot be used as C-ABI function pointer "%s"', [FnNode.Name, T]), Expr.Line, Expr.Col);
        if not (FnNode.IsCdecl or FnNode.IsExport or (FnNode.IsExtern and ((FnNode.ExternAbi = 'c') or (FnNode.ExternAbi = 'asm')))) then
          Error('E0308', Format('Routine "%s" must be marked "extern c" (or "export extern c") to convert to C-ABI function pointer "%s"',
            [FnNode.Name, T]), Expr.Line, Expr.Col);
        TASTIdentifierExpr(Expr).IsFnValueRef := True;
        TASTIdentifierExpr(Expr).ResolvedFnType := BuildCFuncSignatureType(FnNode);
      end;
    end;
  end
  else if (Expr is TASTUnaryExpr) and (TASTUnaryExpr(Expr).Op = '@') then
  begin
    UnE := TASTUnaryExpr(Expr);
    if (Pos('cfn(', T) = 1) and (UnE.Expr is TASTIdentifierExpr) and Assigned(FSymbols) then
    begin
      Sym := FSymbols.Resolve(TASTIdentifierExpr(UnE.Expr).Name);
      if Assigned(Sym) and (Sym.Kind = skFunction) and (Sym.Node is TASTFunction) then
      begin
        FnNode := TASTFunction(Sym.Node);
        if (FnNode.GenericParams.Count > 0) or (FnNode.GenericParam <> '') then
          Error('E0308', Format('Generic routine "%s" cannot be used as C-ABI function pointer "%s"', [FnNode.Name, T]), Expr.Line, Expr.Col);
        if FnNode.IsAsync then
          Error('E0308', Format('Async routine "%s" cannot be used as C-ABI function pointer "%s"', [FnNode.Name, T]), Expr.Line, Expr.Col);
        if not (FnNode.IsCdecl or FnNode.IsExport or (FnNode.IsExtern and ((FnNode.ExternAbi = 'c') or (FnNode.ExternAbi = 'asm')))) then
          Error('E0308', Format('Routine "%s" must be marked "extern c" (or "export extern c") to convert to C-ABI function pointer "%s"',
            [FnNode.Name, T]), Expr.Line, Expr.Col);
        TASTIdentifierExpr(UnE.Expr).IsFnValueRef := True;
        TASTIdentifierExpr(UnE.Expr).ResolvedFnType := BuildCFuncSignatureType(FnNode);
      end;
    end;
  end
  else if Expr is TASTSetLiteralExpr then
  begin
    SetL := TASTSetLiteralExpr(Expr);
    if (not IsSetType(T)) and IsArrayType(T, ElemT, IsFixArr, FirstD) then
    begin
      for I := 0 to SetL.Elements.Count - 1 do
        AnnotateMonadExpr(TASTExpr(SetL.Elements[I]), ElemT);
    end;
  end
  else if Expr is TASTTupleLiteralExpr then
  begin
    Tup := TASTTupleLiteralExpr(Expr);
    if Assigned(FSymbols) then
    begin
      Sym := FSymbols.ResolveTypeSymbol(T);
      if Assigned(Sym) and (Sym.Node is TASTRecordDecl) and (Pos('Tuple', TASTRecordDecl(Sym.Node).Name) = 1) then
      begin
        RecDecl := TASTRecordDecl(Sym.Node);
        if RecDecl.Fields.Count = Tup.Elements.Count then
        begin
          Tup.ResolvedType := RecDecl.Name;
          for I := 0 to Tup.Elements.Count - 1 do
            AnnotateMonadExpr(TASTExpr(Tup.Elements[I]), TASTRecordField(RecDecl.Fields[I]).TypeName);
        end;
      end;
    end;
  end
  else if Expr is TASTLambdaExpr then
  begin
    Lam := TASTLambdaExpr(Expr);
    ExpParams := TStringList.Create;
    try
      if SplitFnType(T, ExpParams, ExpRet) then
      begin
        for I := 0 to Lam.Params.Count - 1 do
          if (TASTParam(Lam.Params[I]).TypeName = '') and (I < ExpParams.Count) then
            TASTParam(Lam.Params[I]).TypeName := ExpParams[I];
        if Lam.ReturnType = '' then
          Lam.ReturnType := ExpRet;
        if Assigned(Lam.BodyExpr) then
          AnnotateMonadExpr(Lam.BodyExpr, ExpRet);
      end;
    finally
      ExpParams.Free;
    end;
  end
  else if Expr is TASTCallExpr then
  begin
    Call := TASTCallExpr(Expr);
    if (Call.Callee = 'Some') and (Pos('Option<', T) = 1) then
    begin
      Call.ResolvedMonadType := T;
      if Call.Args.Count = 1 then
      begin
        GArgs := TStringList.Create;
        try
          if SplitGenericType(T, BaseName, GArgs) and (GArgs.Count = 1) then
            AnnotateMonadExpr(TASTCallArg(Call.Args[0]).Expr, GArgs[0]);
        finally
          GArgs.Free;
        end;
      end;
    end
    else if ((Call.Callee = 'Ok') or (Call.Callee = 'Err')) and (Pos('Result<', T) = 1) then
    begin
      Call.ResolvedMonadType := T;
      if Call.Args.Count = 1 then
      begin
        GArgs := TStringList.Create;
        try
          if SplitGenericType(T, BaseName, GArgs) and (GArgs.Count = 2) then
          begin
            if Call.Callee = 'Ok' then
              AnnotateMonadExpr(TASTCallArg(Call.Args[0]).Expr, GArgs[0])
            else
              AnnotateMonadExpr(TASTCallArg(Call.Args[0]).Expr, GArgs[1]);
          end;
        finally
          GArgs.Free;
        end;
      end;
    end;
  end
  else if Expr is TASTIfExpr then
  begin
    IfE := TASTIfExpr(Expr);
    AnnotateMonadExpr(IfE.ThenExpr, T);
    AnnotateMonadExpr(IfE.ElseExpr, T);
  end
  else if Expr is TASTMatchExpr then
  begin
    ME := TASTMatchExpr(Expr);
    for I := 0 to ME.Cases.Count - 1 do
      AnnotateMonadExpr(TASTMatchCase(ME.Cases[I]).ValueExpr, T);
  end;
end;

function TDelSafeTypeChecker.MergeInferredMonadTypes(const T1, T2: string): string;
var
  A1, A2, V1, E1, V2, E2, V, E: string;
  B1, B2: string;
  Args1, Args2: TStringList;
begin
  A1 := ResolveAliasType(T1);
  A2 := ResolveAliasType(T2);
  if A1 = '' then Exit(A2);
  if A2 = '' then Exit(A1);

  if (Pos('Option<', A1) = 1) and (Pos('Option<', A2) = 1) then
  begin
    if A1 = 'Option<GenericNone>' then Exit(A2);
    if A2 = 'Option<GenericNone>' then Exit(A1);
    Args1 := TStringList.Create;
    Args2 := TStringList.Create;
    try
      if SplitGenericType(A1, B1, Args1) and SplitGenericType(A2, B2, Args2) then
      begin
        V := Args1[0];
        if (V = 'IntLiteral') and (Args2[0] <> 'IntLiteral') then V := Args2[0]
        else if (V = 'FloatLiteral') and (Args2[0] <> 'FloatLiteral') then V := Args2[0];
        if V = 'IntLiteral' then V := 'Int32'
        else if V = 'FloatLiteral' then V := 'Float64';
        Exit('Option<' + NormalizeTypeName(V) + '>');
      end;
    finally
      Args1.Free;
      Args2.Free;
    end;
  end;

  if (Pos('Result<', A1) = 1) and (Pos('Result<', A2) = 1) then
  begin
    SplitResultTypes(A1, V1, E1);
    SplitResultTypes(A2, V2, E2);
    if (V1 = 'GenericValue') or (V1 = 'IntLiteral') or (V1 = 'FloatLiteral') then
    begin
      if V2 <> 'GenericValue' then V := V2 else V := V1;
    end
    else
      V := V1;
    if (E1 = 'GenericError') or (E1 = 'IntLiteral') or (E1 = 'FloatLiteral') then
    begin
      if E2 <> 'GenericError' then E := E2 else E := E1;
    end
    else
      E := E1;
    if V = 'IntLiteral' then V := 'Int32' else if V = 'FloatLiteral' then V := 'Float64';
    if E = 'IntLiteral' then E := 'Int32' else if E = 'FloatLiteral' then E := 'Float64';
    Exit('Result<' + NormalizeTypeName(V) + ', ' + NormalizeTypeName(E) + '>');
  end;

  if A1 = 'Option<GenericNone>' then Exit(A2);
  if A2 = 'Option<GenericNone>' then Exit(A1);
  if A1 = 'IntLiteral' then Exit(A2);
  if A2 = 'IntLiteral' then Exit(A1);
  if A1 = 'FloatLiteral' then Exit(A2);
  if A2 = 'FloatLiteral' then Exit(A1);
  Result := A1;
end;

procedure TDelSafeTypeChecker.ReorderAndCheckFields(const KindLabel, TargetName: string; Fields: TASTNodeList; Call: TASTCallExpr);
var
  I, K: Integer;
  Arg: TASTCallArg;
  HasNamed, HasPositional, FoundField: Boolean;
  ReorderedArgs: array of TASTCallArg;
  ArgType, ExpectedType: string;
begin
  HasNamed := False;
  HasPositional := False;
  for I := 0 to Call.Args.Count - 1 do
    if TASTCallArg(Call.Args[I]).FieldName <> '' then
      HasNamed := True
    else
      HasPositional := True;

  if HasNamed and HasPositional then
    Error('E0061', Format('%s "%s" constructor cannot mix positional and named arguments',
      [KindLabel, TargetName]), Call.Line, Call.Col);

  if Call.Args.Count <> Fields.Count then
    Error('E0061', Format('%s "%s" constructor expects %d fields, but got %d',
      [KindLabel, TargetName, Fields.Count, Call.Args.Count]), Call.Line, Call.Col);

  if HasNamed and (Fields.Count > 0) then
  begin
    SetLength(ReorderedArgs, Fields.Count);
    for K := 0 to High(ReorderedArgs) do
      ReorderedArgs[K] := nil;
    for I := 0 to Call.Args.Count - 1 do
    begin
      Arg := TASTCallArg(Call.Args[I]);
      FoundField := False;
      for K := 0 to Fields.Count - 1 do
      begin
        if SameText(TASTRecordField(Fields[K]).Name, Arg.FieldName) then
        begin
          FoundField := True;
          if ReorderedArgs[K] <> nil then
            Error('E0061', Format('Duplicate field "%s" in constructor for %s "%s"',
              [Arg.FieldName, LowerCase(KindLabel), TargetName]), Arg.Line, Arg.Col);
          ReorderedArgs[K] := Arg;
          Break;
        end;
      end;
      if not FoundField then
        Error('E0609', Format('%s "%s" has no field named "%s"',
          [KindLabel, TargetName, Arg.FieldName]), Arg.Line, Arg.Col);
    end;
    FoundField := True;
    for K := 0 to High(ReorderedArgs) do
      if ReorderedArgs[K] = nil then
        FoundField := False;
    if FoundField then
    begin
      while Call.Args.Count > 0 do
        Call.Args.ExtractIndex(0);
      for K := 0 to High(ReorderedArgs) do
      begin
        ReorderedArgs[K].FieldName := '';
        Call.Args.Add(ReorderedArgs[K]);
      end;
    end;
  end;

  for I := 0 to Call.Args.Count - 1 do
  begin
    Arg := TASTCallArg(Call.Args[I]);
    ExpectedType := NormalizeTypeName(TASTRecordField(Fields[I]).TypeName);
    AnnotateMonadExpr(Arg.Expr, ExpectedType);
    ArgType := CheckExpr(Arg.Expr);
    AnnotateMonadExpr(Arg.Expr, ExpectedType);
    if not TypesAreCompatible(ExpectedType, ArgType) then
      Error('E0308', Format('Field "%s" of %s "%s" expects "%s", but got "%s"',
        [TASTRecordField(Fields[I]).Name, LowerCase(KindLabel), TargetName, ExpectedType, ArgType]), Arg.Line, Arg.Col);
    if TASTRecordField(Fields[I]).BitWidth > 0 then
      CheckBitfieldConstBounds(TargetName, TASTRecordField(Fields[I]).Name,
        TASTRecordField(Fields[I]).BitWidth, Arg.Expr, Arg.Line, Arg.Col);
  end;
end;

function TDelSafeTypeChecker.IsMapType(const AType: string; out KeyType, ValType: string): Boolean;
var
  Sym: TSymbol;
  MapDecl: TASTMapDecl;
  PClose: Integer;
  T: string;
begin
  KeyType := '';
  ValType := '';
  T := ResolveAliasType(AType);
  if Pos('map[', T) = 1 then
  begin
    PClose := Pos(']', T);
    if PClose > 4 then
    begin
      KeyType := Trim(Copy(T, 5, PClose - 5));
      ValType := Trim(Copy(T, PClose + 1, Length(T)));
      Exit(True);
    end;
  end;
  if Assigned(FSymbols) then
  begin
    Sym := FSymbols.Resolve(T);
    if (Sym <> nil) and (Sym.Kind = skType) and (Sym.Node is TASTMapDecl) then
    begin
      MapDecl := TASTMapDecl(Sym.Node);
      KeyType := MapDecl.KeyType;
      ValType := MapDecl.ValType;
      Exit(True);
    end;
  end;
  Result := False;
end;

function TDelSafeTypeChecker.TypesAreCompatible(const TargetType, SourceType: string): Boolean;
var
  TargetElem, SourceElem, TargetKey, TargetVal, SourceKey, SourceVal, T, S: string;
  TBase, SBase, TV, TE, SV, SE, TRet, SRet: string;
  TArgs, SArgs: TStringList;
  IsFix: Boolean;
  DimN, I: Integer;
  SymT, SymS: TSymbol;
begin
  T := NormalizeTypeName(ResolveAliasType(TargetType));
  S := NormalizeTypeName(ResolveAliasType(SourceType));
  if T = S then Exit(True);
  // Function types
  TArgs := TStringList.Create;
  SArgs := TStringList.Create;
  try
    if (SplitFnType(T, TArgs, TRet) and SplitFnType(S, SArgs, SRet) and (TArgs.Count = SArgs.Count)) or
       (SplitCFnType(T, TArgs, TRet) and SplitCFnType(S, SArgs, SRet) and (TArgs.Count = SArgs.Count)) then
    begin
      for I := 0 to TArgs.Count - 1 do
        if not TypesAreCompatible(TArgs[I], SArgs[I]) then Exit(False);
      if SameText(TRet, 'Void') or SameText(SRet, 'Void') then
        Exit(SameText(TRet, SRet));
      Exit(TypesAreCompatible(TRet, SRet));
    end;
  finally
    TArgs.Free;
    SArgs.Free;
  end;
  // Anonymous tuple records (element-wise compatibility, e.g. IntLiteral promoted in literal)
  if (Pos('Tuple', T) = 1) and (Pos('Tuple', S) = 1) and Assigned(FSymbols) then
  begin
    SymT := FSymbols.ResolveTypeSymbol(T);
    SymS := FSymbols.ResolveTypeSymbol(S);
    if Assigned(SymT) and Assigned(SymS) and (SymT.Node is TASTRecordDecl) and (SymS.Node is TASTRecordDecl) and
       (TASTRecordDecl(SymT.Node).Fields.Count = TASTRecordDecl(SymS.Node).Fields.Count) then
    begin
      Result := True;
      for I := 0 to TASTRecordDecl(SymT.Node).Fields.Count - 1 do
        if not TypesAreCompatible(TASTRecordField(TASTRecordDecl(SymT.Node).Fields[I]).TypeName,
                                  TASTRecordField(TASTRecordDecl(SymS.Node).Fields[I]).TypeName) then
        begin
          Result := False;
          Break;
        end;
      if Result then Exit(True);
    end;
  end;
  // Associative maps
  if IsMapType(T, TargetKey, TargetVal) and IsMapType(S, SourceKey, SourceVal) then
    Exit(TypesAreCompatible(TargetKey, SourceKey) and TypesAreCompatible(TargetVal, SourceVal));
  // Pointers, CStr, C-ABI function pointers, extern pascal classes, and nil
  if (S = 'NilLiteral') and ((Pos('^', T) = 1) or (T = 'Pointer') or (T = 'CStr') or (Pos('cfn(', T) = 1)) then Exit(True);
  if (T = 'NilLiteral') and ((Pos('^', S) = 1) or (S = 'Pointer') or (S = 'CStr') or (Pos('cfn(', S) = 1)) then Exit(True);
  if (S = 'NilLiteral') and Assigned(FSymbols) and Assigned(FSymbols.ResolveTypeSymbol(T)) and (FSymbols.ResolveTypeSymbol(T).Node is TASTExternClassDecl) then Exit(True);
  if (T = 'NilLiteral') and Assigned(FSymbols) and Assigned(FSymbols.ResolveTypeSymbol(S)) and (FSymbols.ResolveTypeSymbol(S).Node is TASTExternClassDecl) then Exit(True);
  if (T = 'CStr') and ((S = 'CStr') or (S = '^Char') or (S = 'String')) then Exit(True);
  if ((T = 'Pointer') and ((Pos('^', S) = 1) or (S = 'CStr'))) or ((S = 'Pointer') and ((Pos('^', T) = 1) or (T = 'CStr'))) then Exit(True);
  if (Pos('^', T) = 1) and (Pos('^', S) = 1) then
    Exit(TypesAreCompatible(Copy(T, 2, Length(T)), Copy(S, 2, Length(S))));
  // Dynamic arrays and Spans
  if IsDynamicArrayType(T, TargetElem) and IsDynamicArrayType(S, SourceElem) then
    Exit(TypesAreCompatible(TargetElem, SourceElem));
  if IsSpanType(T, TargetElem) and IsSpanType(S, SourceElem) then
  begin
    if IsReadOnlySpanType(S, TBase) and (not IsReadOnlySpanType(T, SBase)) then
      Exit(False);
    Exit(TypesAreCompatible(TargetElem, SourceElem));
  end;
  // Generic integer literals are compatible with any integer type
  if (S = 'IntLiteral') and IsIntegerType(T) then Exit(True);
  // Compatibility between integer types (Int32, UInt32, etc.)
  if IsIntegerType(T) and IsIntegerType(S) then Exit(True);
  // Generic float literals are compatible with Float32 or Float64
  if (S = 'FloatLiteral') and (Pos('Float', T) > 0) then Exit(True);
  // Generic Result / Option / Box / Task
  if (Pos('Result<', T) = 1) and (Pos('Result<', S) = 1) then
  begin
    if SplitResultTypes(T, TV, TE) and SplitResultTypes(S, SV, SE) then
      Exit(((TV = 'GenericValue') or (SV = 'GenericValue') or TypesAreCompatible(TV, SV)) and
           ((TE = 'GenericError') or (SE = 'GenericError') or TypesAreCompatible(TE, SE)));
    Exit(True);
  end;
  if (Pos('Option<', T) = 1) and (Pos('Option<', S) = 1) then
  begin
    if (S = 'Option<GenericNone>') or (T = 'Option<GenericNone>') then Exit(True);
    TArgs := TStringList.Create;
    SArgs := TStringList.Create;
    try
      if SplitGenericType(T, TBase, TArgs) and SplitGenericType(S, SBase, SArgs) then
        Exit(TypesAreCompatible(TArgs[0], SArgs[0]));
    finally
      TArgs.Free;
      SArgs.Free;
    end;
    Exit(True);
  end;
  if (Pos('Option<Box<', T) = 1) and ((Pos('Box<', S) = 1) or (S = 'Option<GenericNone>')) then Exit(True);
  if (Pos('Box<', T) = 1) and (Pos('Box<', S) = 1) then
  begin
    TArgs := TStringList.Create;
    SArgs := TStringList.Create;
    try
      if SplitGenericType(T, TBase, TArgs) and SplitGenericType(S, SBase, SArgs) then
        Exit(TypesAreCompatible(TArgs[0], SArgs[0]));
    finally
      TArgs.Free;
      SArgs.Free;
    end;
    Exit(True);
  end;
  if ((Pos('Task<', T) = 1) and (Pos('Task<', S) = 1)) or
     ((Pos('Channel<', T) = 1) and (Pos('Channel<', S) = 1)) then
  begin
    TArgs := TStringList.Create;
    SArgs := TStringList.Create;
    try
      if SplitGenericType(T, TBase, TArgs) and SplitGenericType(S, SBase, SArgs) then
        Exit(TypesAreCompatible(TArgs[0], SArgs[0]));
    finally
      TArgs.Free;
      SArgs.Free;
    end;
    Exit(True);
  end;
  // Set literals, array literals, and map literals
  if (S = 'MapLiteral') and IsMapType(T, TargetKey, TargetVal) then Exit(True);
  if (S = 'SetLiteral') and (IsSetType(T) or IsArrayType(T, TargetElem, IsFix, DimN)) then Exit(True);
  if (T = 'SetLiteral') and IsSetType(S) then Exit(True);
  if IsSetType(T) and IsSetType(S) then Exit(True);
  // Compatibility with subranges and user-defined types
  if Assigned(FSymbols) then
  begin
    if Assigned(FSymbols.ResolveTypeSymbol(T)) and (FSymbols.ResolveTypeSymbol(T).Node is TASTSubrangeDecl) then
    begin
      if TypesAreCompatible(TASTSubrangeDecl(FSymbols.ResolveTypeSymbol(T).Node).BaseType, S) then Exit(True);
    end;
    if Assigned(FSymbols.ResolveTypeSymbol(S)) and (FSymbols.ResolveTypeSymbol(S).Node is TASTSubrangeDecl) then
    begin
      if TypesAreCompatible(T, TASTSubrangeDecl(FSymbols.ResolveTypeSymbol(S).Node).BaseType) then Exit(True);
    end;
  end;
  Result := False;
end;

function TDelSafeTypeChecker.CheckLiteral(Lit: TASTLiteralExpr): string;
begin
  case Lit.Kind of
    lkInt:    Result := 'IntLiteral';
    lkFloat:  Result := 'FloatLiteral';
    lkString: if FFreestanding then Result := 'CStr' else Result := 'String';
    lkChar:   Result := 'Char';
    lkBool:   Result := 'Bool';
    lkNil:    Result := 'NilLiteral';
  else
    Result := 'Unknown';
  end;
end;

function TDelSafeTypeChecker.CheckIdentifier(Id: TASTIdentifierExpr): string;
var
  Sym: TSymbol;
begin
  // Special case: 'None' (empty Option)
  if SameText(Id.Name, 'None') then
    Exit('Option<GenericNone>');
  if Id.Name = '__ValueNone' then
  begin
    if Id.ResolvedMonadType <> '' then
      Exit(Id.ResolvedMonadType)
    else
      Exit('Option<GenericNone>');
  end;

  // Special case: 'result' inside contracts
  if SameText(Id.Name, 'result') and Assigned(FCurrentFunction) then
    Exit(FCurrentFunction.ReturnType);

  Sym := FSymbols.Resolve(Id.Name);
  if not Assigned(Sym) then
    Error('E0425', Format('Identifier not found: "%s"', [Id.Name]), Id.Line, Id.Col);

  CheckVisibility(Sym.IsPublic, Sym.SourceModule, Sym.Name, Id.Line, Id.Col);
  if (Sym.Kind = skFunction) and (Sym.Node is TASTFunction) then
  begin
    Id.IsFnValueRef := True;
    if Pos('cfn(', Id.ResolvedFnType) = 1 then
      Exit(Id.ResolvedFnType);
    if TASTFunction(Sym.Node).IsCdecl and (not TASTFunction(Sym.Node).IsExport) then
      Id.ResolvedFnType := BuildCFuncSignatureType(TASTFunction(Sym.Node))
    else
      Id.ResolvedFnType := BuildFuncSignatureType(TASTFunction(Sym.Node));
    Exit(Id.ResolvedFnType);
  end;
  if (Sym.Kind = skEnumVariant) and (Sym.Node is TASTEnumVariant) and
     (TASTEnumVariant(Sym.Node).Fields.Count > 0) then
    Error('E0061', Format('Enum variant "%s" expects %d field argument(s)',
      [Sym.Name, TASTEnumVariant(Sym.Node).Fields.Count]), Id.Line, Id.Col);
  Result := NormalizeTypeName(Sym.TypeName);
end;

function TDelSafeTypeChecker.CheckMemberAccess(Acc: TASTMemberAccessExpr): string;
var
  TargetType, ModName: string;
  Sym: TSymbol;
  I: Integer;
  RecDecl: TASTRecordDecl;
  EnumDecl: TASTEnumDecl;
  Field: TASTRecordField;
  InnerRecName, ResVal, ResErr, BaseG: string;
  GArgs: TStringList;
  AllowUnionRead: Boolean;
begin
  AllowUnionRead := FInDirectUnionAssignTarget;
  FInDirectUnionAssignTarget := False;
  // If target is an Identifier or Module.Enum, it may be a Module/Alias, Enum, or variable
  if (Acc.Target is TASTMemberAccessExpr) and
     (TASTMemberAccessExpr(Acc.Target).Target is TASTIdentifierExpr) and
     IsModulePrefix(TASTIdentifierExpr(TASTMemberAccessExpr(Acc.Target).Target).Name, ModName) then
  begin
    Sym := FSymbols.Resolve(TASTMemberAccessExpr(Acc.Target).Member);
    if Assigned(Sym) and (Sym.Kind = skType) and (Sym.Node is TASTEnumDecl) and
       ((Sym.SourceModule = '') or MatchesModuleName(ModName, Sym.SourceModule)) then
    begin
      CheckVisibility(Sym.IsPublic, Sym.SourceModule, Sym.Name, Acc.Line, Acc.Col);
      EnumDecl := TASTEnumDecl(Sym.Node);
      for I := 0 to EnumDecl.Variants.Count - 1 do
      begin
        if SameText(TASTEnumVariant(EnumDecl.Variants[I]).Name, Acc.Member) then
        begin
          if TASTEnumVariant(EnumDecl.Variants[I]).Fields.Count > 0 then
            Error('E0061', Format('Enum variant "%s.%s" expects %d field argument(s)',
              [EnumDecl.Name, TASTEnumVariant(EnumDecl.Variants[I]).Name, TASTEnumVariant(EnumDecl.Variants[I]).Fields.Count]),
              Acc.Line, Acc.Col);
          Exit(EnumDecl.Name);
        end;
      end;
      Error('E0599', Format('Variant "%s" does not belong to enum "%s"', [Acc.Member, EnumDecl.Name]), Acc.Line, Acc.Col);
    end;
  end;

  if Acc.Target is TASTIdentifierExpr then
  begin
    if IsModulePrefix(TASTIdentifierExpr(Acc.Target).Name, ModName) then
    begin
      Sym := FSymbols.Resolve(Acc.Member);
      if (not Assigned(Sym)) or ((Sym.SourceModule <> '') and (not MatchesModuleName(ModName, Sym.SourceModule))) then
        Error('E0425', Format('Symbol "%s" not found in module "%s"', [Acc.Member, TASTIdentifierExpr(Acc.Target).Name]), Acc.Line, Acc.Col);
      CheckVisibility(Sym.IsPublic, Sym.SourceModule, Sym.Name, Acc.Line, Acc.Col);
      Exit(NormalizeTypeName(Sym.TypeName));
    end;

    Sym := FSymbols.ResolveTypeSymbol(TASTIdentifierExpr(Acc.Target).Name);
    if Assigned(Sym) then
    begin
      // Case Enum.Variant (e.g., MathError.DivisionByZero)
      if (Sym.Kind = skType) and (Sym.Node is TASTEnumDecl) then
      begin
        CheckVisibility(Sym.IsPublic, Sym.SourceModule, Sym.Name, Acc.Line, Acc.Col);
        EnumDecl := TASTEnumDecl(Sym.Node);
        for I := 0 to EnumDecl.Variants.Count - 1 do
        begin
          if SameText(TASTEnumVariant(EnumDecl.Variants[I]).Name, Acc.Member) then
          begin
            if TASTEnumVariant(EnumDecl.Variants[I]).Fields.Count > 0 then
              Error('E0061', Format('Enum variant "%s.%s" expects %d field argument(s)',
                [EnumDecl.Name, TASTEnumVariant(EnumDecl.Variants[I]).Name, TASTEnumVariant(EnumDecl.Variants[I]).Fields.Count]),
                Acc.Line, Acc.Col);
            Exit(EnumDecl.Name);
          end;
        end;
        Error('E0599', Format('Variant "%s" does not belong to enum "%s"', [Acc.Member, EnumDecl.Name]), Acc.Line, Acc.Col);
      end
      else if ((not Assigned(FSymbols.Resolve(TASTIdentifierExpr(Acc.Target).Name))) or
               (FSymbols.Resolve(TASTIdentifierExpr(Acc.Target).Name).Kind = skType)) and
              IsImportedModuleName(TASTIdentifierExpr(Acc.Target).Name, ModName) then
      begin
        Sym := FSymbols.Resolve(Acc.Member);
        if (not Assigned(Sym)) or ((Sym.SourceModule <> '') and (not MatchesModuleName(ModName, Sym.SourceModule))) then
          Error('E0425', Format('Symbol "%s" not found in module "%s"', [Acc.Member, TASTIdentifierExpr(Acc.Target).Name]), Acc.Line, Acc.Col);
        CheckVisibility(Sym.IsPublic, Sym.SourceModule, Sym.Name, Acc.Line, Acc.Col);
        Exit(NormalizeTypeName(Sym.TypeName));
      end;
    end;
  end;

  TargetType := NormalizeTypeName(ResolveAliasType(CheckExpr(Acc.Target)));

  // Intrinsic Result properties (e.g., result.is_ok, result.value, result.error)
  if Pos('Result<', TargetType) = 1 then
  begin
    if SameText(Acc.Member, 'is_ok') or SameText(Acc.Member, 'is_err') then
      Exit('Bool');
    if SameText(Acc.Member, 'value') then
    begin
      SplitResultTypes(TargetType, ResVal, ResErr);
      Exit(NormalizeTypeName(ResVal));
    end;
    if SameText(Acc.Member, 'error') then
    begin
      SplitResultTypes(TargetType, ResVal, ResErr);
      Exit(NormalizeTypeName(ResErr));
    end;
  end;

  // Intrinsic Span<T> / Slice<T> properties (read-only .len and .ptr)
  if IsSpanType(TargetType, InnerRecName) then
  begin
    if SameText(Acc.Member, 'len') then
      Exit('USize');
    if SameText(Acc.Member, 'ptr') then
      Exit('^' + InnerRecName);
    Error('E0599', Format('Type "%s" has no member named "%s"', [TargetType, Acc.Member]), Acc.Line, Acc.Col);
  end;

  // Intrinsic Option properties (e.g., opt.is_some, opt.is_none, opt.value)
  if Pos('Option<', TargetType) = 1 then
  begin
    if SameText(Acc.Member, 'is_some') or SameText(Acc.Member, 'is_none') then
      Exit('Bool');

    if SameText(Acc.Member, 'value') then
    begin
      GArgs := TStringList.Create;
      try
        if SplitGenericType(TargetType, BaseG, GArgs) then
          InnerRecName := GArgs[0]
        else
          InnerRecName := Trim(Copy(TargetType, 8, Length(TargetType) - 8));
        if Pos('Box<', InnerRecName) = 1 then
        begin
          GArgs.Clear;
          if SplitGenericType(InnerRecName, BaseG, GArgs) then
            InnerRecName := GArgs[0];
        end;
      finally
        GArgs.Free;
      end;
      Exit(NormalizeTypeName(InnerRecName));
    end;
  end;

  // Auto-deref of Box<Record> or Option<Box<Record>>
  if Pos('Box<', TargetType) > 0 then
  begin
    InnerRecName := TargetType;
    GArgs := TStringList.Create;
    try
      if Pos('Option<', InnerRecName) = 1 then
      begin
        if SplitGenericType(InnerRecName, BaseG, GArgs) then
          InnerRecName := GArgs[0];
      end;
      GArgs.Clear;
      if SplitGenericType(InnerRecName, BaseG, GArgs) and SameText(BaseG, 'Box') then
        InnerRecName := NormalizeTypeName(GArgs[0]);
    finally
      GArgs.Free;
    end;

    if SameText(Acc.Member, 'value') then
      Exit(InnerRecName);

    Sym := FSymbols.ResolveTypeSymbol(InnerRecName);
    if Assigned(Sym) and (Sym.Node is TASTRecordDecl) then
    begin
      RecDecl := TASTRecordDecl(Sym.Node);
      for I := 0 to RecDecl.Fields.Count - 1 do
      begin
        Field := TASTRecordField(RecDecl.Fields[I]);
        if SameText(Field.Name, Acc.Member) then
          Exit(NormalizeTypeName(Field.TypeName));
      end;
    end;
  end;

  // Record / Union member
  Sym := FSymbols.ResolveTypeSymbol(TargetType);
  if Assigned(Sym) and (Sym.Node is TASTRecordDecl) then
  begin
    RecDecl := TASTRecordDecl(Sym.Node);
    for I := 0 to RecDecl.Fields.Count - 1 do
    begin
      Field := TASTRecordField(RecDecl.Fields[I]);
      if SameText(Field.Name, Acc.Member) then
      begin
        CheckVisibility(Field.IsPublic, Field.SourceModule, RecDecl.Name + '.' + Field.Name, Acc.Line, Acc.Col);
        if RecDecl.IsUnion and (not AllowUnionRead) and (FUnsafeDepth <= 0) then
          Error('E0312', Format('Reading field "%s" of union "%s" requires an "unsafe ... end unsafe;" block', [Field.Name, RecDecl.Name]), Acc.Line, Acc.Col);
        Exit(Field.TypeName);
      end;
    end;
    Error('E0609', Format('Field "%s" does not exist on record "%s"', [Acc.Member, TargetType]), Acc.Line, Acc.Col);
  end;

  Error('E0609', Format('Cannot access member "%s" on type "%s"', [Acc.Member, TargetType]), Acc.Line, Acc.Col);
  Result := 'Unknown';
end;

function TDelSafeTypeChecker.CheckBinary(Bin: TASTBinaryExpr): string;
var
  LeftType, RightType: string;
  EmptyB: TConstBindingArray;
  DivIv: TIntInterval;
begin
  LeftType := CheckExpr(Bin.Left);
  RightType := CheckExpr(Bin.Right);

  // Arithmetic operations: +, -, *, /, mod, div, %
  if (Bin.Op = '+') or (Bin.Op = '-') or (Bin.Op = '*') or (Bin.Op = '/') or (Bin.Op = 'mod') or (Bin.Op = 'div') or (Bin.Op = '%') then
  begin
    // Set operations: union (+), intersection (*), difference (-)
    if (Bin.Op = '+') or (Bin.Op = '-') or (Bin.Op = '*') then
    begin
      if IsSetType(LeftType) or IsSetType(RightType) then
      begin
        if LeftType <> 'SetLiteral' then Exit(LeftType)
        else Exit(RightType);
      end;
    end;

    // String concatenation with +
    if (Bin.Op = '+') and ((LeftType = 'String') or (RightType = 'String')) then
      Exit('String');

    if not IsNumericType(LeftType) and (LeftType <> 'IntLiteral') and (LeftType <> 'FloatLiteral') then
      Error('E0369', Format('Left operand of "%s" must be numeric, found: "%s"', [Bin.Op, LeftType]), Bin.Line, Bin.Col);

    if not IsNumericType(RightType) and (RightType <> 'IntLiteral') and (RightType <> 'FloatLiteral') then
      Error('E0369', Format('Right operand of "%s" must be numeric, found: "%s"', [Bin.Op, RightType]), Bin.Line, Bin.Col);

    // Compile-time division-by-zero detection (comptime / const eval)
    if (Bin.Op = '/') or (Bin.Op = 'mod') or (Bin.Op = 'div') or (Bin.Op = '%') then
    begin
      if (Bin.Right is TASTLiteralExpr) and
         (((TASTLiteralExpr(Bin.Right).Kind = lkInt) and (TASTLiteralExpr(Bin.Right).Value = '0')) or
          ((TASTLiteralExpr(Bin.Right).Kind = lkFloat) and (StrToFloatDef(TASTLiteralExpr(Bin.Right).Value, 1.0) = 0.0))) then
      begin
        Error('E0301', 'Division by zero detected at compile time (comptime)', Bin.Line, Bin.Col);
      end
      else if SameText(Bin.Op, 'div') or SameText(Bin.Op, 'mod') then
      begin
        SetLength(EmptyB, 0);
        if TryEvalIntInterval(Bin.Right, DivIv, EmptyB) and DivIv.HasBounds and
           (DivIv.MinVal = 0) and (DivIv.MaxVal = 0) then
          Error('E0133', 'Compile-time division/modulo by zero proved via interval analysis', Bin.Line, Bin.Col);
      end;
    end;

    if SameText(Bin.Op, 'div') or SameText(Bin.Op, 'mod') then
    begin
      if not IsIntegerType(LeftType) or not IsIntegerType(RightType) then
        Error('E0369', Format('Operator "%s" requires integer operands, found: "%s" and "%s"', [Bin.Op, LeftType, RightType]), Bin.Line, Bin.Col);
      if LeftType = 'IntLiteral' then Exit('Int32')
      else Exit(LeftType);
    end;

    if (LeftType = 'Float64') or (RightType = 'Float64') or (LeftType = 'FloatLiteral') or (RightType = 'FloatLiteral') then
      Exit('Float64')
    else
      Exit(LeftType);
  end;

  // Relational operations: =, <>, <, <=, >, >=
  if (Bin.Op = '=') or (Bin.Op = '<>') or (Bin.Op = '<') or (Bin.Op = '<=') or (Bin.Op = '>') or (Bin.Op = '>=') then
  begin
    if not TypesAreCompatible(LeftType, RightType) and not TypesAreCompatible(RightType, LeftType) then
      Error('E0308', Format('Comparison between incompatible types: "%s" and "%s"%s',
        [LeftType, RightType, DistinctHintSuffix(LeftType, RightType)]), Bin.Line, Bin.Col);
    Exit('Bool');
  end;

  // Bit-shift operations: shl, shr
  if SameText(Bin.Op, 'shl') or SameText(Bin.Op, 'shr') then
  begin
    if not IsIntegerType(LeftType) then
      Error('E0369', Format('Left operand of "%s" must be integer, found: "%s"', [Bin.Op, LeftType]), Bin.Line, Bin.Col);
    if not IsIntegerType(RightType) then
      Error('E0369', Format('Right operand of "%s" must be integer, found: "%s"', [Bin.Op, RightType]), Bin.Line, Bin.Col);
    if LeftType = 'IntLiteral' then Exit('Int32')
    else Exit(LeftType);
  end;

  // Pure bitwise operators: & and | (integers only; reject Bool with didactic error)
  if (Bin.Op = '&') or (Bin.Op = '|') then
  begin
    if (LeftType = 'Bool') or (RightType = 'Bool') then
    begin
      if Bin.Op = '&' then
        Error('E0308', 'Bitwise operator "&" cannot be used with Bool; use "and" for boolean logic', Bin.Line, Bin.Col)
      else
        Error('E0308', 'Bitwise operator "|" cannot be used with Bool; use "or" for boolean logic', Bin.Line, Bin.Col);
    end;
    if (not IsIntegerType(LeftType)) or (not IsIntegerType(RightType)) then
      Error('E0369', Format('Bitwise operator "%s" requires integer operands, found: "%s" and "%s"', [Bin.Op, LeftType, RightType]), Bin.Line, Bin.Col);
    if LeftType = 'IntLiteral' then
    begin
      if RightType = 'IntLiteral' then Exit('Int32')
      else Exit(RightType);
    end;
    Exit(LeftType);
  end;

  // Logical and bitwise operations: and, or, xor, implies
  if SameText(Bin.Op, 'and') or SameText(Bin.Op, 'or') or SameText(Bin.Op, 'xor') or SameText(Bin.Op, 'implies') then
  begin
    if (not SameText(Bin.Op, 'implies')) and IsIntegerType(LeftType) and IsIntegerType(RightType) then
    begin
      if LeftType = 'IntLiteral' then
      begin
        if RightType = 'IntLiteral' then Exit('Int32')
        else Exit(RightType);
      end;
      Exit(LeftType);
    end;
    if (LeftType <> 'Bool') then
      Error('E0308', Format('Operand of "%s" must be Bool, found: "%s"', [Bin.Op, LeftType]), Bin.Line, Bin.Col);
    if (RightType <> 'Bool') then
      Error('E0308', Format('Operand of "%s" must be Bool, found: "%s"', [Bin.Op, RightType]), Bin.Line, Bin.Col);
    Exit('Bool');
  end;

  // Set membership operator: in
  if Bin.Op = 'in' then
  begin
    Exit('Bool');
  end;

  Result := 'Unknown';
end;

function TDelSafeTypeChecker.CheckUnary(Un: TASTUnaryExpr): string;
var
  OperandType, FuncRet, ValType, ErrType, FuncValType, FuncErrType: string;
  BfRec, BfField: string;
  BfWidth: Integer;
  Sym: TSymbol;
begin
  if Un.Op = '?' then
  begin
    if not Assigned(FCurrentFunction) then
      Error('E0572', 'Propagation operator "?" / "try" can only be used inside a function', Un.Line, Un.Col);
    OperandType := NormalizeTypeName(ResolveAliasType(CheckExpr(Un.Expr)));
    FuncRet := NormalizeTypeName(ResolveAliasType(FCurrentFunction.ReturnType));
    if Pos('Result<', OperandType) = 1 then
    begin
      SplitResultTypes(OperandType, ValType, ErrType);
      if Pos('Result<', FuncRet) <> 1 then
        Error('E0308', Format('Operator "?" on "%s" requires function "%s" to return Result, but it returns "%s"',
          [OperandType, FCurrentFunction.Name, FCurrentFunction.ReturnType]), Un.Line, Un.Col);
      SplitResultTypes(FuncRet, FuncValType, FuncErrType);
      if not TypesAreCompatible(FuncErrType, ErrType) then
        Error('E0308', Format('Error type "%s" in "?" is incompatible with error "%s" in return type of "%s"',
          [ErrType, FuncErrType, FCurrentFunction.Name]), Un.Line, Un.Col);
      Un.ResolvedMonadType := OperandType;
      Un.ResolvedType := NormalizeTypeName(ValType);
      Exit(Un.ResolvedType);
    end
    else if Pos('Option<', OperandType) = 1 then
    begin
      ValType := Trim(Copy(OperandType, 8, Length(OperandType) - 8));
      if Pos('Option<', FuncRet) <> 1 then
        Error('E0308', Format('Operator "?" on "%s" requires function "%s" to return Option, but it returns "%s"',
          [OperandType, FCurrentFunction.Name, FCurrentFunction.ReturnType]), Un.Line, Un.Col);
      Un.ResolvedMonadType := OperandType;
      Un.ResolvedType := NormalizeTypeName(ValType);
      Exit(Un.ResolvedType);
    end
    else
      Error('E0308', Format('Operator "?" / "try" requires a Result<T, E> or Option<T> expression, got "%s"', [OperandType]), Un.Line, Un.Col);
  end;

  if Un.Op = '@' then
  begin
    if Un.Expr is TASTIdentifierExpr then
    begin
      Sym := FSymbols.Resolve(TASTIdentifierExpr(Un.Expr).Name);
      if Assigned(Sym) and (Sym.Kind = skFunction) then
      begin
        CheckVisibility(Sym.IsPublic, Sym.SourceModule, Sym.Name, Un.Line, Un.Col);
        if Pos('cfn(', TASTIdentifierExpr(Un.Expr).ResolvedFnType) = 1 then
          Exit(TASTIdentifierExpr(Un.Expr).ResolvedFnType);
        TASTIdentifierExpr(Un.Expr).IsFnValueRef := False;
        TASTIdentifierExpr(Un.Expr).ResolvedFnType := '';
        Exit('Pointer');
      end;
    end;
    if FindBitfieldMember(Un.Expr, BfRec, BfField, BfWidth) then
      Error('E0967', Format('Cannot take the address ("@") of packed bitfield "%s.%s"', [BfRec, BfField]), Un.Line, Un.Col);
    OperandType := CheckExpr(Un.Expr);
    Exit('^' + OperandType);
  end
  else if Un.Op = '^' then
  begin
    if FUnsafeDepth <= 0 then
      Error('E0312', 'Raw pointer dereference ("^") requires an "unsafe ... end unsafe;" block', Un.Line, Un.Col);
    OperandType := ResolveAliasType(CheckExpr(Un.Expr));
    if Pos('^', OperandType) = 1 then
      Exit(Copy(OperandType, 2, Length(OperandType)));
    Error('E0308', Format('Cannot dereference non-pointer type: "%s"', [OperandType]), Un.Line, Un.Col);
  end;

  OperandType := CheckExpr(Un.Expr);
  if Un.Op = '-' then
  begin
    if not IsNumericType(OperandType) and (OperandType <> 'IntLiteral') and (OperandType <> 'FloatLiteral') then
      Error('E0369', Format('Unary "-" operator requires numeric type, found: "%s"', [OperandType]), Un.Line, Un.Col);
    Exit(OperandType);
  end
  else if SameText(Un.Op, 'not') then
  begin
    if IsIntegerType(OperandType) then
    begin
      if OperandType = 'IntLiteral' then Exit('Int32')
      else Exit(OperandType);
    end;
    if OperandType <> 'Bool' then
      Error('E0308', Format('Operator "not" requires Bool or integer type, found: "%s"', [OperandType]), Un.Line, Un.Col);
    Exit('Bool');
  end;
  Result := OperandType;
end;

function TDelSafeTypeChecker.CheckCast(Cast: TASTCastExpr): string;
var
  SrcType, TgtType, SrcBase, TgtBase: string;
  IsSrcPtr, IsTgtPtr, IsSrcScalar, IsTgtScalar: Boolean;
  SrcSym: TSymbol;
begin
  SrcType := NormalizeTypeName(ResolveAliasType(CheckExpr(Cast.Expr)));
  TgtType := NormalizeTypeName(ResolveAliasType(Cast.TargetType));
  SrcBase := NormalizeTypeName(ResolveUnderlyingType(SrcType));
  TgtBase := NormalizeTypeName(ResolveUnderlyingType(TgtType));
  if not FSymbols.ResolveType(Cast.TargetType) then
    Error('E0412', Format('Target type "%s" in "as" cast not found', [Cast.TargetType]), Cast.Line, Cast.Col);
  CheckFreestandingType(TgtType, Cast.Line, Cast.Col);

  if (SrcType = TgtType) or (SrcBase = TgtBase) then
    Exit(TgtType);

  IsSrcPtr := (Pos('^', SrcBase) = 1) or (SrcBase = 'Pointer') or (SrcBase = 'CStr') or (Pos('cfn(', SrcBase) = 1);
  IsTgtPtr := (Pos('^', TgtBase) = 1) or (TgtBase = 'Pointer') or (TgtBase = 'CStr') or (Pos('cfn(', TgtBase) = 1);

  SrcSym := FSymbols.ResolveTypeSymbol(SrcBase);
  IsSrcScalar := IsNumericType(SrcBase) or (SrcBase = 'IntLiteral') or (SrcBase = 'FloatLiteral') or
                 (SrcBase = 'Char') or (SrcBase = 'Bool') or
                 (Assigned(SrcSym) and ((SrcSym.Node is TASTEnumDecl) or (SrcSym.Node is TASTSubrangeDecl)));
  IsTgtScalar := IsNumericType(TgtBase) or (TgtBase = 'Char') or (TgtBase = 'Bool');

  // Scalar numeric / char / bool / enum -> scalar
  if IsSrcScalar and IsTgtScalar then
    Exit(TgtType);

  // Pointer / CStr -> integer address (safe, e.g., @kmain as USize)
  if IsSrcPtr and IsIntegerType(TgtBase) then
    Exit(TgtType);

  // Safe pointer widenings (^T -> Pointer, ^Char -> CStr, String -> CStr, CStr -> Pointer, nil -> ptr)
  if ((SrcBase = '^Char') and (TgtBase = 'CStr')) or
     ((SrcBase = 'String') and (TgtBase = 'CStr')) or
     ((Pos('^', SrcBase) = 1) and (TgtBase = 'Pointer')) or
     ((SrcBase = 'CStr') and (TgtBase = 'Pointer')) or
     ((SrcBase = 'NilLiteral') and IsTgtPtr) then
    Exit(TgtType);

  // Integer -> Pointer / ^T / CStr (requires unsafe!)
  if (IsIntegerType(SrcBase) or (SrcBase = 'IntLiteral')) and IsTgtPtr then
  begin
    if FUnsafeDepth <= 0 then
      Error('E0312', 'Raw pointer cast ("as") from integer requires an "unsafe ... end unsafe;" block', Cast.Line, Cast.Col);
    Exit(TgtType);
  end;

  // Cross-pointer / Pointer -> ^T / CStr -> ^T (requires unsafe!)
  if IsSrcPtr and IsTgtPtr then
  begin
    if FUnsafeDepth <= 0 then
      Error('E0312', 'Raw pointer cast ("as") requires an "unsafe ... end unsafe;" block', Cast.Line, Cast.Col);
    Exit(TgtType);
  end;

  Error('E0308', Format('Cannot cast type "%s" to "%s"', [SrcType, TgtType]), Cast.Line, Cast.Col);
  Result := TgtType;
end;

function TDelSafeTypeChecker.CheckAwait(AwaitExpr: TASTAwaitExpr): string;
var
  InnerType: string;
begin
  if FFreestanding then
    Error('E0950', '"await" requires OS threading/runtime and is forbidden in --freestanding mode', AwaitExpr.Line, AwaitExpr.Col);
  InnerType := ResolveAliasType(CheckExpr(AwaitExpr.Expr));
  if (Copy(InnerType, 1, 5) <> 'Task<') or (InnerType[Length(InnerType)] <> '>') then
    Error('E0308', Format('Cannot await non-Task type "%s"', [InnerType]), AwaitExpr.Line, AwaitExpr.Col);
  Result := NormalizeTypeName(Copy(InnerType, 6, Length(InnerType) - 6));
  if Result = '' then Result := 'Void';
  AwaitExpr.ResolvedInnerType := Result;
end;

procedure TDelSafeTypeChecker.CollectSpawnCaptures(SpawnExpr: TASTSpawnExpr);
var
  CapKeys: TStringList;
  CapSeq: Integer;

  procedure TryCapture(const IdName: string; IsRef: Boolean);
  var
    Sym: TSymbol;
    CType: string;
    Idx: Integer;
  begin
    if (IdName = '') or SameText(IdName, 'None') or SameText(IdName, 'result') then Exit;
    if not Assigned(FSymbols) then Exit;
    Sym := FSymbols.Resolve(IdName);
    if Assigned(Sym) and (Sym.Kind = skVariable) then
    begin
      if Assigned(FSymbols.GlobalScope.ResolveLocal(Sym.Name)) then
        Exit; // module variable is globally accessible
      Idx := SpawnExpr.CaptureNames.IndexOf(Sym.Name);
      if Idx < 0 then
      begin
        CType := NormalizeTypeName(Sym.TypeName);
        SpawnExpr.CaptureNames.Add(Sym.Name);
        SpawnExpr.CaptureTypes.Add(CType);
        SpawnExpr.CaptureExprs.Add(nil);
        CapKeys.Add(Sym.Name);
        if IsRef then
          SpawnExpr.CaptureByRef.Add('1')
        else
          SpawnExpr.CaptureByRef.Add('0');
      end
      else if IsRef then
        SpawnExpr.CaptureByRef[Idx] := '1';
    end;
  end;

  function BuildMemberChainKey(E: TASTExpr; out Key: string): Boolean;
  var
    Cur: TASTExpr;
    Sym: TSymbol;
  begin
    Key := '';
    Cur := E;
    while Cur is TASTMemberAccessExpr do
    begin
      if Key = '' then
        Key := TASTMemberAccessExpr(Cur).Member
      else
        Key := TASTMemberAccessExpr(Cur).Member + '.' + Key;
      Cur := TASTMemberAccessExpr(Cur).Target;
    end;
    if not (Cur is TASTIdentifierExpr) then
      Exit(False);
    if not Assigned(FSymbols) then
      Exit(False);
    Sym := FSymbols.Resolve(TASTIdentifierExpr(Cur).Name);
    if (Sym = nil) or (Sym.Kind <> skVariable) then
      Exit(False);
    if Assigned(FSymbols.GlobalScope.ResolveLocal(Sym.Name)) then
    begin
      Key := '';
      Exit(True); // root is module global, no capture needed
    end;
    Key := Sym.Name + '.' + Key;
    Result := True;
  end;

  function TryCaptureMemberAccess(var ExprSlot: TASTExpr; IsRef: Boolean): Boolean;
  var
    Key, CType, CapName: string;
    Idx: Integer;
    OldExpr: TASTExpr;
  begin
    if not (ExprSlot is TASTMemberAccessExpr) then
      Exit(False);
    if not BuildMemberChainKey(ExprSlot, Key) then
      Exit(False);
    if Key = '' then
      Exit(True);
    Idx := CapKeys.IndexOf(Key);
    if Idx < 0 then
    begin
      CType := NormalizeTypeName(CheckExpr(ExprSlot));
      CapName := Format('__delsafe_scap_%d', [CapSeq]);
      Inc(CapSeq);
      SpawnExpr.CaptureNames.Add(CapName);
      SpawnExpr.CaptureTypes.Add(CType);
      SpawnExpr.CaptureExprs.Add(ExprSlot);
      CapKeys.Add(Key);
      if IsRef then
        SpawnExpr.CaptureByRef.Add('1')
      else
        SpawnExpr.CaptureByRef.Add('0');
      ExprSlot := TASTIdentifierExpr.Create(ExprSlot.Line, ExprSlot.Col, CapName);
    end
    else
    begin
      if IsRef then
        SpawnExpr.CaptureByRef[Idx] := '1';
      OldExpr := ExprSlot;
      ExprSlot := TASTIdentifierExpr.Create(OldExpr.Line, OldExpr.Col, SpawnExpr.CaptureNames[Idx]);
      OldExpr.Free;
    end;
    Result := True;
  end;

  procedure WalkExpr(E: TASTExpr); forward;

  procedure WalkSlot(var Slot: TASTExpr; IsRef: Boolean = False);
  begin
    if not Assigned(Slot) then Exit;
    if (Slot is TASTMemberAccessExpr) and TryCaptureMemberAccess(Slot, IsRef) then
      Exit;
    WalkExpr(Slot);
  end;

  procedure WalkExpr(E: TASTExpr);
  var
    I: Integer;
    C: TASTCallExpr;
    Arg: TASTCallArg;
    FuncSym: TSymbol;
    ArgIsMut: Boolean;
    ME: TASTMatchExpr;
  begin
    if not Assigned(E) then Exit;
    if E is TASTIdentifierExpr then
      TryCapture(TASTIdentifierExpr(E).Name, False)
    else if E is TASTMemberAccessExpr then
      WalkExpr(TASTMemberAccessExpr(E).Target)
    else if E is TASTBinaryExpr then
    begin
      WalkSlot(TASTBinaryExpr(E).Left);
      WalkSlot(TASTBinaryExpr(E).Right);
    end
    else if E is TASTUnaryExpr then
      WalkSlot(TASTUnaryExpr(E).Expr)
    else if E is TASTCastExpr then
      WalkSlot(TASTCastExpr(E).Expr)
    else if E is TASTAwaitExpr then
      WalkSlot(TASTAwaitExpr(E).Expr)
    else if E is TASTSpawnExpr then
      WalkExpr(TASTSpawnExpr(E).CallExpr)
    else if E is TASTCallExpr then
    begin
      C := TASTCallExpr(E);
      if Assigned(C.CalleeExpr) then
        WalkSlot(C.CalleeExpr)
      else if C.IsIndirectCall and (C.Callee <> '') then
        TryCapture(C.Callee, False);
      FuncSym := nil;
      if (C.Callee <> '') and Assigned(FSymbols) then
        FuncSym := FSymbols.Resolve(C.Callee);
      for I := 0 to C.Args.Count - 1 do
      begin
        Arg := TASTCallArg(C.Args[I]);
        ArgIsMut := (Arg.Ownership in [owMutBorrow, owOut]);
        if (not ArgIsMut) and Assigned(FuncSym) and (FuncSym.Kind = skFunction) and
           Assigned(FuncSym.Node) and (FuncSym.Node is TASTFunction) and
           (I < TASTFunction(FuncSym.Node).Params.Count) and
           (TASTParam(TASTFunction(FuncSym.Node).Params[I]).Ownership in [owMutBorrow, owOut]) then
          ArgIsMut := True;
        if ArgIsMut and (Arg.Expr is TASTIdentifierExpr) then
          TryCapture(TASTIdentifierExpr(Arg.Expr).Name, True)
        else
          WalkSlot(Arg.Expr, ArgIsMut);
      end;
    end
    else if E is TASTIndexExpr then
    begin
      WalkSlot(TASTIndexExpr(E).Target);
      for I := 0 to TASTIndexExpr(E).Indices.Count - 1 do
        WalkExpr(TASTExpr(TASTIndexExpr(E).Indices[I]));
    end
    else if E is TASTSetLiteralExpr then
      for I := 0 to TASTSetLiteralExpr(E).Elements.Count - 1 do
        WalkExpr(TASTExpr(TASTSetLiteralExpr(E).Elements[I]))
    else if E is TASTMapLiteralExpr then
      for I := 0 to TASTMapLiteralExpr(E).Keys.Count - 1 do
      begin
        WalkExpr(TASTExpr(TASTMapLiteralExpr(E).Keys[I]));
        WalkExpr(TASTExpr(TASTMapLiteralExpr(E).Values[I]));
      end
    else if E is TASTTupleLiteralExpr then
      for I := 0 to TASTTupleLiteralExpr(E).Elements.Count - 1 do
        WalkExpr(TASTExpr(TASTTupleLiteralExpr(E).Elements[I]))
    else if E is TASTRecordWithExpr then
    begin
      WalkSlot(TASTRecordWithExpr(E).BaseExpr);
      for I := 0 to TASTRecordWithExpr(E).FieldExprs.Count - 1 do
        WalkExpr(TASTExpr(TASTRecordWithExpr(E).FieldExprs[I]));
    end
    else if E is TASTLambdaExpr then
    begin
      for I := 0 to TASTLambdaExpr(E).CaptureNames.Count - 1 do
        TryCapture(TASTLambdaExpr(E).CaptureNames[I], False);
    end
    else if E is TASTIfExpr then
    begin
      WalkSlot(TASTIfExpr(E).Condition);
      WalkSlot(TASTIfExpr(E).ThenExpr);
      WalkSlot(TASTIfExpr(E).ElseExpr);
    end
    else if E is TASTMatchExpr then
    begin
      ME := TASTMatchExpr(E);
      WalkSlot(ME.Expr);
      for I := 0 to ME.Cases.Count - 1 do
      begin
        WalkSlot(TASTMatchCase(ME.Cases[I]).Guard);
        WalkSlot(TASTMatchCase(ME.Cases[I]).ValueExpr);
      end;
    end;
  end;
begin
  SpawnExpr.CaptureNames.Clear;
  SpawnExpr.CaptureTypes.Clear;
  SpawnExpr.CaptureByRef.Clear;
  SpawnExpr.CaptureExprs.Clear;
  CapKeys := TStringList.Create;
  CapSeq := 0;
  try
    WalkExpr(SpawnExpr.CallExpr);
  finally
    CapKeys.Free;
  end;
end;

function TDelSafeTypeChecker.CheckSpawn(SpawnExpr: TASTSpawnExpr): string;
var
  CallType, InnerT, SendReason, ArgT: string;
  HasSyncPrimitive: Boolean;
  I: Integer;
  Call: TASTCallExpr;
  Arg: TASTCallArg;
  FuncSym: TSymbol;
  ArgIsMut: Boolean;

  function GetSpawnArgType(AExpr: TASTExpr): string;
  var
    CapI: Integer;
  begin
    if AExpr is TASTIdentifierExpr then
    begin
      CapI := SpawnExpr.CaptureNames.IndexOf(TASTIdentifierExpr(AExpr).Name);
      if CapI >= 0 then
        Exit(SpawnExpr.CaptureTypes[CapI]);
    end;
    Result := NormalizeTypeName(CheckExpr(AExpr));
  end;
begin
  if FFreestanding then
    Error('E0950', '"spawn" requires OS threading/runtime and is forbidden in --freestanding mode', SpawnExpr.Line, SpawnExpr.Col);
  if (SpawnExpr.SpawnId <> 0) and (SpawnExpr.ResolvedTaskType <> '') then
    Exit(SpawnExpr.ResolvedTaskType);
  CallType := NormalizeTypeName(CheckExpr(SpawnExpr.CallExpr));
  if (Copy(CallType, 1, 5) = 'Task<') and (CallType[Length(CallType)] = '>') then
    InnerT := NormalizeTypeName(Copy(CallType, 6, Length(CallType) - 6))
  else
    InnerT := CallType;
  if InnerT = 'IntLiteral' then InnerT := 'Int32'
  else if InnerT = 'FloatLiteral' then InnerT := 'Float64'
  else if InnerT = '' then InnerT := 'Void';

  if SpawnExpr.SpawnId = 0 then
  begin
    Inc(FSpawnCounter);
    SpawnExpr.SpawnId := FSpawnCounter;
  end;
  SpawnExpr.InnerReturnType := InnerT;
  SpawnExpr.ResolvedTaskType := 'Task<' + InnerT + '>';
  CollectSpawnCaptures(SpawnExpr);

  if FUnsafeDepth = 0 then
  begin
    HasSyncPrimitive := False;
    for I := 0 to SpawnExpr.CaptureTypes.Count - 1 do
    begin
      if ContainsSyncPrimitiveType(SpawnExpr.CaptureTypes[I]) then
      begin
        HasSyncPrimitive := True;
        Break;
      end;
    end;

    if (not HasSyncPrimitive) and (SpawnExpr.CallExpr is TASTCallExpr) then
    begin
      Call := TASTCallExpr(SpawnExpr.CallExpr);
      for I := 0 to Call.Args.Count - 1 do
      begin
        Arg := TASTCallArg(Call.Args[I]);
        if (not (Arg.Expr is TASTLambdaExpr)) and (not (Arg.Expr is TASTSpawnExpr)) and
           ContainsSyncPrimitiveType(GetSpawnArgType(Arg.Expr)) then
        begin
          HasSyncPrimitive := True;
          Break;
        end;
      end;
    end;

    for I := 0 to SpawnExpr.CaptureNames.Count - 1 do
    begin
      if (SpawnExpr.CaptureByRef[I] = '1') and (not HasSyncPrimitive) and
         (not ContainsSyncPrimitiveType(SpawnExpr.CaptureTypes[I])) then
        Error('E0965', Format('Unsynchronized mutable borrow of "%s" (%s) cannot cross "spawn" thread boundary without a Mutex, Channel, or Atomic',
          [SpawnExpr.CaptureNames[I], SpawnExpr.CaptureTypes[I]]), SpawnExpr.Line, SpawnExpr.Col);

      if not IsSendSafeType(SpawnExpr.CaptureTypes[I], SendReason) then
        Error('E0965', Format('Non-Send variable "%s" (%s) cannot cross "spawn" thread boundary: %s',
          [SpawnExpr.CaptureNames[I], SpawnExpr.CaptureTypes[I], SendReason]), SpawnExpr.Line, SpawnExpr.Col);
    end;

    if SpawnExpr.CallExpr is TASTCallExpr then
    begin
      Call := TASTCallExpr(SpawnExpr.CallExpr);
      FuncSym := nil;
      if (Call.Callee <> '') and Assigned(FSymbols) then
        FuncSym := FSymbols.Resolve(Call.Callee);
      for I := 0 to Call.Args.Count - 1 do
      begin
        Arg := TASTCallArg(Call.Args[I]);
        if (Arg.Expr is TASTUnaryExpr) and (TASTUnaryExpr(Arg.Expr).Op = '@') then
          Error('E0965', 'Address-of raw pointer (`@var`) cannot cross "spawn" thread boundary outside `unsafe`',
            Arg.Expr.Line, Arg.Expr.Col);
        if (Arg.Expr is TASTCallExpr) and
           (SameText(TASTCallExpr(Arg.Expr).Callee, 'SpanFromArray') or
            SameText(TASTCallExpr(Arg.Expr).Callee, 'AsSpan') or
            SameText(TASTCallExpr(Arg.Expr).Callee, 'AsReadOnlySpan') or
            SameText(TASTCallExpr(Arg.Expr).Callee, 'AsBytes') or
            SameText(TASTCallExpr(Arg.Expr).Callee, 'SubSpan') or
            SameText(TASTCallExpr(Arg.Expr).Callee, 'SpanFromPtr') or
            SameText(TASTCallExpr(Arg.Expr).Callee, 'StringAsCStr')) then
          Error('E0965', Format('Non-owning view from "%s(...)" cannot cross "spawn" thread boundary outside `unsafe`',
            [TASTCallExpr(Arg.Expr).Callee]), Arg.Expr.Line, Arg.Expr.Col);
        if (Arg.Expr is TASTLambdaExpr) and (TASTLambdaExpr(Arg.Expr).CaptureNames.Count > 0) then
          Error('E0965', 'Capturing closure cannot cross "spawn" thread boundary (pass values directly or wrap in `unsafe`)',
            Arg.Expr.Line, Arg.Expr.Col);
        if (not (Arg.Expr is TASTLambdaExpr)) and (not (Arg.Expr is TASTSpawnExpr)) then
        begin
          ArgT := GetSpawnArgType(Arg.Expr);
          ArgIsMut := (Arg.Ownership in [owMutBorrow, owOut]);
          if (not ArgIsMut) and Assigned(FuncSym) and (FuncSym.Kind = skFunction) and
             Assigned(FuncSym.Node) and (FuncSym.Node is TASTFunction) and
             (I < TASTFunction(FuncSym.Node).Params.Count) and
             (TASTParam(TASTFunction(FuncSym.Node).Params[I]).Ownership in [owMutBorrow, owOut]) then
            ArgIsMut := True;
          if ArgIsMut and (not HasSyncPrimitive) and (not ContainsSyncPrimitiveType(ArgT)) and
             not ((Arg.Expr is TASTIdentifierExpr) and (SpawnExpr.CaptureNames.IndexOf(TASTIdentifierExpr(Arg.Expr).Name) >= 0)) then
            Error('E0965', Format('Unsynchronized mutable borrow argument of type "%s" cannot cross "spawn" thread boundary without a Mutex, Channel, or Atomic',
              [ArgT]), Arg.Expr.Line, Arg.Expr.Col);
          if not IsSendSafeType(ArgT, SendReason) then
            Error('E0965', Format('Non-Send argument of type "%s" cannot cross "spawn" thread boundary: %s',
              [ArgT, SendReason]), Arg.Expr.Line, Arg.Expr.Col);
        end;
      end;
    end;
  end;

  Result := SpawnExpr.ResolvedTaskType;
end;

function TDelSafeTypeChecker.HasForeignImports: Boolean;
begin
  Result := Assigned(FModule) and
            (((FModule.PascalImports <> nil) and (FModule.PascalImports.Count > 0)) or
             ((FModule.CImports <> nil) and (FModule.CImports.Count > 0)));
end;

procedure TDelSafeTypeChecker.CheckVisibility(AIsPublic: Boolean; const ASrcMod, ASymName: string; ALine, ACol: Integer);
var
  CurMod: string;
begin
  if AIsPublic or (ASrcMod = '') then Exit;
  CurMod := '';
  if Assigned(FCurrentFunction) and (FCurrentFunction.SourceModule <> '') then
    CurMod := FCurrentFunction.SourceModule
  else if FCurrentSourceModule <> '' then
    CurMod := FCurrentSourceModule
  else if Assigned(FModule) then
    CurMod := FModule.Name;

  if (CurMod <> '') and (not MatchesModuleName(CurMod, ASrcMod)) then
    Error('E0603', Format('Private symbol "%s" from module "%s" is not accessible outside it (mark as "pub")',
      [ASymName, ASrcMod]), ALine, ACol);
end;

function TDelSafeTypeChecker.MatchesModuleName(const AImpName, ASrcMod: string): Boolean;
var
  LastSeg, CleanA, CleanB: string;
begin
  if SameText(AImpName, ASrcMod) then Exit(True);
  LastSeg := AImpName;
  if Pos('.', LastSeg) > 0 then
    LastSeg := Copy(LastSeg, LastDelimiter('.', LastSeg) + 1, Length(LastSeg));
  if SameText(LastSeg, ASrcMod) then Exit(True);
  CleanA := StringReplace(LastSeg, '_', '', [rfReplaceAll]);
  CleanB := StringReplace(ASrcMod, '_', '', [rfReplaceAll]);
  Result := SameText(CleanA, CleanB);
end;

function TDelSafeTypeChecker.IsImportedModuleName(const APrefix: string; out AModName: string): Boolean;
var
  I: Integer;
  Imp, LastSeg: string;
begin
  AModName := '';
  Result := False;

  if Assigned(FModule) and Assigned(FModule.ImportAliases) then
  begin
    AModName := FModule.ImportAliases.Values[APrefix];
    if AModName <> '' then
      Exit(True);
  end;

  if Assigned(FModule) and Assigned(FModule.Imports) then
  begin
    for I := 0 to FModule.Imports.Count - 1 do
    begin
      Imp := FModule.Imports[I];
      LastSeg := Imp;
      if Pos('.', LastSeg) > 0 then
        LastSeg := Copy(LastSeg, LastDelimiter('.', LastSeg) + 1, Length(LastSeg));
      if SameText(APrefix, Imp) or SameText(APrefix, LastSeg) then
      begin
        AModName := Imp;
        Exit(True);
      end;
    end;
  end;

  if Assigned(FModule) and Assigned(FModule.TransitiveImports) then
  begin
    for I := 0 to FModule.TransitiveImports.Count - 1 do
    begin
      Imp := FModule.TransitiveImports[I];
      LastSeg := Imp;
      if Pos('.', LastSeg) > 0 then
        LastSeg := Copy(LastSeg, LastDelimiter('.', LastSeg) + 1, Length(LastSeg));
      if SameText(APrefix, Imp) or SameText(APrefix, LastSeg) then
      begin
        AModName := Imp;
        Exit(True);
      end;
    end;
  end;
end;

function TDelSafeTypeChecker.IsModulePrefix(const APrefix: string; out AModName: string): Boolean;
begin
  AModName := '';
  if Assigned(FSymbols) and Assigned(FSymbols.Resolve(APrefix)) then
    Exit(False);
  Result := IsImportedModuleName(APrefix, AModName);
end;

function TDelSafeTypeChecker.IsPascalUnitPrefix(const APrefix: string; out AUnitName: string): Boolean;
var
  I: Integer;
  Imp, LastSeg: string;
begin
  AUnitName := '';
  Result := False;
  if Assigned(FSymbols) and Assigned(FSymbols.Resolve(APrefix)) then
    Exit(False);

  if Assigned(FModule) and Assigned(FModule.PascalImportAliases) then
  begin
    AUnitName := FModule.PascalImportAliases.Values[APrefix];
    if AUnitName <> '' then
      Exit(True);
  end;

  if Assigned(FModule) and Assigned(FModule.PascalImports) then
  begin
    for I := 0 to FModule.PascalImports.Count - 1 do
    begin
      Imp := FModule.PascalImports[I];
      LastSeg := Imp;
      if Pos('.', LastSeg) > 0 then
        LastSeg := Copy(LastSeg, LastDelimiter('.', LastSeg) + 1, Length(LastSeg));
      if SameText(APrefix, Imp) or SameText(APrefix, LastSeg) then
      begin
        AUnitName := Imp;
        Exit(True);
      end;
    end;
  end;
end;

function TDelSafeTypeChecker.CheckCall(Call: TASTCallExpr): string;
var
  Sym, SymMono, TypeSym, MutSym: TSymbol;
  FuncNode, MonoFunc, SavedCurFunc, ExtMethod: TASTFunction;
  ExtClass: TASTExternClassDecl;
  RecDecl: TASTRecordDecl;
  EnumDecl: TASTEnumDecl;
  VariantNode: TASTEnumVariant;
  AliasDecl: TASTTypeAliasDecl;
  SubSym: TSymbol;
  I, K, G: Integer;
  Arg: TASTCallArg;
  HasNamed, HasPositional, FoundField, WasModuleQualified: Boolean;
  ArgType, ExpectedType, Mangled, MonomorphedName, ElemType, KeyType, ValType, PasUnit: string;
  T1, T2, T3, NormArg, FieldNameTarget, FnRet, CalleeT, ChanBase, ChanElem: string;
  ConcreteArgs, Inferred, FnParams, ChanArgs: TStringList;
  RecExpr: TASTExpr;
  ReqBindings, EmptyBindings: TConstBindingArray;
  ConstIntVal: Int64;
  ConstBoolVal: Boolean;
  ArgIv: TIntInterval;
begin
  WasModuleQualified := False;
  if Assigned(Call.CalleeExpr) then
  begin
    CalleeT := NormalizeTypeName(ResolveAliasType(CheckExpr(Call.CalleeExpr)));
    FnParams := TStringList.Create;
    try
      if (not SplitFnType(CalleeT, FnParams, FnRet)) and (not SplitCFnType(CalleeT, FnParams, FnRet)) then
        Error('E0618', Format('Expression of type "%s" is not callable', [CalleeT]), Call.Line, Call.Col);
      if Call.Args.Count <> FnParams.Count then
        Error('E0061', Format('Callable of type "%s" expects %d arguments, but got %d',
          [CalleeT, FnParams.Count, Call.Args.Count]), Call.Line, Call.Col);
      for I := 0 to Call.Args.Count - 1 do
      begin
        Arg := TASTCallArg(Call.Args[I]);
        ExpectedType := NormalizeTypeName(FnParams[I]);
        AnnotateMonadExpr(Arg.Expr, ExpectedType);
        ArgType := CheckExpr(Arg.Expr);
        if not TypesAreCompatible(ExpectedType, ArgType) then
          Error('E0308', Format('Argument %d expects "%s", but got "%s"',
            [I + 1, ExpectedType, ArgType]), Arg.Line, Arg.Col);
      end;
      Call.IsIndirectCall := True;
      Call.IndirectFnType := CalleeT;
      Exit(FnRet);
    finally
      FnParams.Free;
    end;
  end;
  if Call.Callee = '__InterpToStr' then
  begin
    if Call.Args.Count <> 1 then
      Error('E0061', 'String interpolation expects 1 expression per "{...}" block', Call.Line, Call.Col);
    ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
    SubSym := FSymbols.ResolveTypeSymbol(ArgType);
    if IsIntegerType(ArgType) or
       (Assigned(SubSym) and (SubSym.Node is TASTSubrangeDecl) and (TASTSubrangeDecl(SubSym.Node).BaseType <> 'Char')) then
      Call.Callee := 'IntToStr'
    else if (ArgType = 'Float32') or (ArgType = 'Float64') or (ArgType = 'FloatLiteral') then
      Call.Callee := 'FloatToStr'
    else if ArgType = 'Bool' then
      Call.Callee := 'BoolToStr'
    else if (ArgType = 'Char') or
            (Assigned(SubSym) and (SubSym.Node is TASTSubrangeDecl) and (TASTSubrangeDecl(SubSym.Node).BaseType = 'Char')) then
      Call.Callee := 'CharToStr';
    Exit('String');
  end;

  if Call.Callee = 'CharToStr' then
  begin
    if Call.Args.Count <> 1 then
      Error('E0061', 'Function "CharToStr" expects 1 argument (Char)', Call.Line, Call.Col);
    CheckExpr(TASTCallArg(Call.Args[0]).Expr);
    Exit('String');
  end;

  // Built-in Ok() and Err() shortcuts
  if Call.Callee = 'Ok' then
  begin
    if FFreestanding then
      Error('E0950', 'Managed "Ok()" Result helper requires hosted runtime and is forbidden in --freestanding mode', Call.Line, Call.Col);
    if Call.Args.Count <> 1 then
      Error('E0061', 'Ok() requires exactly 1 argument', Call.Line, Call.Col);
    ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
    Exit('Result<' + ArgType + ', GenericError>');
  end;

  if Call.Callee = 'Err' then
  begin
    if FFreestanding then
      Error('E0950', 'Managed "Err()" Result helper requires hosted runtime and is forbidden in --freestanding mode', Call.Line, Call.Col);
    if Call.Args.Count <> 1 then
      Error('E0061', 'Err() requires exactly 1 argument', Call.Line, Call.Col);
    ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
    Exit('Result<GenericValue, ' + ArgType + '>');
  end;

  if Call.Callee = 'Some' then
  begin
    if FFreestanding then
      Error('E0950', 'Managed "Some()" Option helper requires hosted runtime and is forbidden in --freestanding mode', Call.Line, Call.Col);
    if Call.Args.Count <> 1 then
      Error('E0061', 'Some() requires exactly 1 argument', Call.Line, Call.Col);
    ArgType := NormalizeTypeName(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
    NormArg := ArgType;
    if NormArg = 'IntLiteral' then NormArg := 'Int32'
    else if NormArg = 'FloatLiteral' then NormArg := 'Float64';
    Call.ResolvedMonadType := 'Option<' + NormArg + '>';
    Exit('Option<' + ArgType + '>');
  end;

  if Call.Callee = 'Box' then
  begin
    if FFreestanding then
      Error('E0950', 'Heap-allocated "Box()" requires RTL/heap and is forbidden in --freestanding mode', Call.Line, Call.Col);
    if Call.Args.Count <> 1 then
      Error('E0061', 'Box() requires exactly 1 argument', Call.Line, Call.Col);
    ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
    Exit('Box<' + ArgType + '>');
  end;

  if (Call.Callee = '__JsonGetStr') or (Call.Callee = '__JsonGetInt') or
     (Call.Callee = '__JsonGetFloat') or (Call.Callee = '__JsonGetBool') or
     (Call.Callee = '__JsonGetChar') or (Call.Callee = '__JsonHasValue') or
     (Call.Callee = '__JsonGetObj') then
  begin
    if Call.Args.Count <> 2 then
      Error('E0061', Format('Function "%s" expects 2 arguments (json, key)', [Call.Callee]), Call.Line, Call.Col);
    CheckExpr(TASTCallArg(Call.Args[0]).Expr);
    CheckExpr(TASTCallArg(Call.Args[1]).Expr);
    if Call.Callee = '__JsonGetInt' then Exit('Int32')
    else if Call.Callee = '__JsonGetFloat' then Exit('Float64')
    else if (Call.Callee = '__JsonGetBool') or (Call.Callee = '__JsonHasValue') then Exit('Bool')
    else if Call.Callee = '__JsonGetChar' then Exit('Char')
    else Exit('String');
  end;

  if (Pos('.', Call.Callee) > 0) then
  begin
    T1 := Copy(Call.Callee, 1, Pos('.', Call.Callee) - 1);
    T2 := Copy(Call.Callee, Pos('.', Call.Callee) + 1, Length(Call.Callee));
    TypeSym := FSymbols.ResolveTypeSymbol(T1);
    if Assigned(TypeSym) and (TypeSym.Kind = skType) and (TypeSym.Node is TASTEnumDecl) then
    begin
      EnumDecl := TASTEnumDecl(TypeSym.Node);
      VariantNode := nil;
      for I := 0 to EnumDecl.Variants.Count - 1 do
        if SameText(TASTEnumVariant(EnumDecl.Variants[I]).Name, T2) then
        begin
          VariantNode := TASTEnumVariant(EnumDecl.Variants[I]);
          Break;
        end;
      if Assigned(VariantNode) then
      begin
        ReorderAndCheckFields('Enum variant', Call.Callee, VariantNode.Fields, Call);
        Exit(EnumDecl.Name);
      end;
    end;
  end;

  // Qualified resolution via Alias/Module (e.g., math.Sin(x), hmod.Type.New(x)) or Associated Method (e.g., Point.New(x, y))
  if Call.IsQualified and (Call.Args.Count > 0) then
  begin
    if TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr then
    begin
      T1 := TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name;
      if IsModulePrefix(T1, T2) then
      begin
        Call.Args.Delete(0);
        Call.IsQualified := False;
        WasModuleQualified := True;
        Sym := FSymbols.Resolve(Call.Callee);
        if (not Assigned(Sym)) or ((Sym.SourceModule <> '') and (not MatchesModuleName(T2, Sym.SourceModule))) then
          Error('E0425', Format('Function or type "%s" not found in module "%s"', [Call.Callee, T1]), Call.Line, Call.Col);
        CheckVisibility(Sym.IsPublic, Sym.SourceModule, Sym.Name, Call.Line, Call.Col);
      end
      else if IsPascalUnitPrefix(T1, PasUnit) then
      begin
        Call.Args.Delete(0);
        Call.IsQualified := False;
        Call.PascalQualifier := PasUnit;
      end
      else
      begin
        TypeSym := FSymbols.Resolve(T1);
        if (not Assigned(TypeSym)) or (TypeSym.Kind <> skType) then
        begin
          SubSym := FSymbols.ResolveTypeSymbol(T1);
          if Assigned(SubSym) and (SubSym.Kind = skType) and
             ((SubSym.Node is TASTEnumDecl) or (SubSym.Node is TASTExternClassDecl)) then
            TypeSym := SubSym;
        end;
        if Assigned(TypeSym) and (TypeSym.Kind = skType) then
        begin
          CheckVisibility(TypeSym.IsPublic, TypeSym.SourceModule, TypeSym.Name, Call.Line, Call.Col);
          if TypeSym.Node is TASTEnumDecl then
          begin
            EnumDecl := TASTEnumDecl(TypeSym.Node);
            VariantNode := nil;
            for I := 0 to EnumDecl.Variants.Count - 1 do
              if SameText(TASTEnumVariant(EnumDecl.Variants[I]).Name, Call.Callee) then
              begin
                VariantNode := TASTEnumVariant(EnumDecl.Variants[I]);
                Break;
              end;
            if not Assigned(VariantNode) then
              Error('E0599', Format('Variant "%s" does not belong to enum "%s"', [Call.Callee, EnumDecl.Name]), Call.Line, Call.Col);
            Call.Args.Delete(0);
            Call.IsQualified := False;
            Call.Callee := EnumDecl.Name + '.' + VariantNode.Name;
            ReorderAndCheckFields('Enum variant', Call.Callee, VariantNode.Fields, Call);
            Exit(EnumDecl.Name);
          end;
          if TypeSym.Node is TASTExternClassDecl then
          begin
            ExtClass := TASTExternClassDecl(TypeSym.Node);
            ExtMethod := nil;
            for I := 0 to ExtClass.Methods.Count - 1 do
              if SameText(TASTFunction(ExtClass.Methods[I]).Name, Call.Callee) then
              begin
                ExtMethod := TASTFunction(ExtClass.Methods[I]);
                Break;
              end;
            if not Assigned(ExtMethod) then
              Error('E0599', Format('Extern class "%s" has no constructor or class method "%s"', [ExtClass.Name, Call.Callee]), Call.Line, Call.Col);
            Call.Args.Delete(0);
            Call.IsQualified := False;
            Call.IsPascalClassCall := True;
            if ExtClass.PascalUnitName <> '' then
              Call.PascalQualifier := ExtClass.PascalUnitName + '.' + ExtClass.Name
            else
              Call.PascalQualifier := ExtClass.Name;
            Call.Callee := ExtMethod.Name;
            if Call.Args.Count <> ExtMethod.Params.Count then
              Error('E0061', Format('Method "%s.%s" expects %d argument(s), but got %d',
                [ExtClass.Name, ExtMethod.Name, ExtMethod.Params.Count, Call.Args.Count]), Call.Line, Call.Col);
            for I := 0 to Call.Args.Count - 1 do
            begin
              Arg := TASTCallArg(Call.Args[I]);
              ExpectedType := NormalizeTypeName(TASTParam(ExtMethod.Params[I]).TypeName);
              AnnotateMonadExpr(Arg.Expr, ExpectedType);
              ArgType := CheckExpr(Arg.Expr);
              if (TASTParam(ExtMethod.Params[I]).Ownership in [owMutBorrow, owOut]) and
                 (Arg.Expr is TASTIdentifierExpr) then
              begin
                MutSym := FSymbols.Resolve(TASTIdentifierExpr(Arg.Expr).Name);
                if Assigned(MutSym) and (MutSym.Kind = skVariable) and (not MutSym.IsMutable) then
                  Error('E0384', Format('Cannot pass immutable variable "%s" to "mut borrow"/"out" parameter %d of "%s.%s"',
                    [MutSym.Name, I + 1, ExtClass.Name, ExtMethod.Name]), Arg.Line, Arg.Col);
              end;
              if not TypesAreCompatible(ExpectedType, ArgType) then
                Error('E0308', Format('Argument %d of "%s.%s" expects "%s", but got "%s"',
                  [I + 1, ExtClass.Name, ExtMethod.Name, ExpectedType, ArgType]), Arg.Line, Arg.Col);
            end;
            if ExtMethod.IsConstructor then
              Exit(ExtClass.Name)
            else if ExtMethod.IsProcedure then
              Exit('Void')
            else
              Exit(NormalizeTypeName(ExtMethod.ReturnType));
          end;
          Mangled := FindTraitMethod(T1, Call.Callee);
          if Mangled <> '' then
          begin
            Call.Args.Delete(0);
            Call.Callee := Mangled;
          end
          else if IsImportedModuleName(T1, T2) then
          begin
            Call.Args.Delete(0);
            Call.IsQualified := False;
            WasModuleQualified := True;
            Sym := FSymbols.Resolve(Call.Callee);
            if (not Assigned(Sym)) or ((Sym.SourceModule <> '') and (not MatchesModuleName(T2, Sym.SourceModule))) then
              Error('E0425', Format('Function or type "%s" not found in module "%s"', [Call.Callee, T1]), Call.Line, Call.Col);
            CheckVisibility(Sym.IsPublic, Sym.SourceModule, Sym.Name, Call.Line, Call.Col);
          end
          else
            Error('E0425', Format('Associated method "%s" not found for type "%s"', [Call.Callee, T1]), Call.Line, Call.Col);
        end;
      end;
    end
    else if (TASTCallArg(Call.Args[0]).Expr is TASTMemberAccessExpr) and
            (TASTMemberAccessExpr(TASTCallArg(Call.Args[0]).Expr).Target is TASTIdentifierExpr) and
            IsModulePrefix(TASTIdentifierExpr(TASTMemberAccessExpr(TASTCallArg(Call.Args[0]).Expr).Target).Name, T2) then
    begin
      T1 := TASTMemberAccessExpr(TASTCallArg(Call.Args[0]).Expr).Member;
      TypeSym := FSymbols.ResolveTypeSymbol(T1);
      if (not Assigned(TypeSym)) or (TypeSym.Kind <> skType) or
         ((TypeSym.SourceModule <> '') and (not MatchesModuleName(T2, TypeSym.SourceModule))) then
        Error('E0425', Format('Type "%s" not found in module "%s"',
          [T1, TASTIdentifierExpr(TASTMemberAccessExpr(TASTCallArg(Call.Args[0]).Expr).Target).Name]), Call.Line, Call.Col);
      CheckVisibility(TypeSym.IsPublic, TypeSym.SourceModule, TypeSym.Name, Call.Line, Call.Col);
      if TypeSym.Node is TASTEnumDecl then
      begin
        EnumDecl := TASTEnumDecl(TypeSym.Node);
        VariantNode := nil;
        for I := 0 to EnumDecl.Variants.Count - 1 do
          if SameText(TASTEnumVariant(EnumDecl.Variants[I]).Name, Call.Callee) then
          begin
            VariantNode := TASTEnumVariant(EnumDecl.Variants[I]);
            Break;
          end;
        if not Assigned(VariantNode) then
          Error('E0599', Format('Variant "%s" does not belong to enum "%s"', [Call.Callee, EnumDecl.Name]), Call.Line, Call.Col);
        Call.Args.Delete(0);
        Call.IsQualified := False;
        Call.Callee := EnumDecl.Name + '.' + VariantNode.Name;
        ReorderAndCheckFields('Enum variant', Call.Callee, VariantNode.Fields, Call);
        Exit(EnumDecl.Name);
      end;
      Mangled := FindTraitMethod(T1, Call.Callee);
      if Mangled <> '' then
      begin
        Call.Args.Delete(0);
        Call.Callee := Mangled;
      end
      else
        Error('E0425', Format('Associated method "%s" not found for type "%s"', [Call.Callee, T1]), Call.Line, Call.Col);
    end
    else if (TASTCallArg(Call.Args[0]).Expr is TASTMemberAccessExpr) and
            (TASTMemberAccessExpr(TASTCallArg(Call.Args[0]).Expr).Target is TASTIdentifierExpr) and
            IsPascalUnitPrefix(TASTIdentifierExpr(TASTMemberAccessExpr(TASTCallArg(Call.Args[0]).Expr).Target).Name, PasUnit) then
    begin
      T1 := TASTMemberAccessExpr(TASTCallArg(Call.Args[0]).Expr).Member;
      TypeSym := FSymbols.ResolveTypeSymbol(T1);
      if (not Assigned(TypeSym)) or (TypeSym.Kind <> skType) or (not (TypeSym.Node is TASTExternClassDecl)) then
        Error('E0425', Format('Extern Pascal class "%s" not found in unit "%s"', [T1, PasUnit]), Call.Line, Call.Col);
      CheckVisibility(TypeSym.IsPublic, TypeSym.SourceModule, TypeSym.Name, Call.Line, Call.Col);
      ExtClass := TASTExternClassDecl(TypeSym.Node);
      ExtMethod := nil;
      for I := 0 to ExtClass.Methods.Count - 1 do
        if SameText(TASTFunction(ExtClass.Methods[I]).Name, Call.Callee) then
        begin
          ExtMethod := TASTFunction(ExtClass.Methods[I]);
          Break;
        end;
      if not Assigned(ExtMethod) then
        Error('E0599', Format('Extern class "%s" has no constructor or class method "%s"', [ExtClass.Name, Call.Callee]), Call.Line, Call.Col);
      Call.Args.Delete(0);
      Call.IsQualified := False;
      Call.IsPascalClassCall := True;
      Call.PascalQualifier := PasUnit + '.' + ExtClass.Name;
      Call.Callee := ExtMethod.Name;
      if Call.Args.Count <> ExtMethod.Params.Count then
        Error('E0061', Format('Method "%s.%s" expects %d argument(s), but got %d',
          [ExtClass.Name, ExtMethod.Name, ExtMethod.Params.Count, Call.Args.Count]), Call.Line, Call.Col);
      for I := 0 to Call.Args.Count - 1 do
      begin
        Arg := TASTCallArg(Call.Args[I]);
        ExpectedType := NormalizeTypeName(TASTParam(ExtMethod.Params[I]).TypeName);
        AnnotateMonadExpr(Arg.Expr, ExpectedType);
        ArgType := CheckExpr(Arg.Expr);
        if (TASTParam(ExtMethod.Params[I]).Ownership in [owMutBorrow, owOut]) and
           (Arg.Expr is TASTIdentifierExpr) then
        begin
          MutSym := FSymbols.Resolve(TASTIdentifierExpr(Arg.Expr).Name);
          if Assigned(MutSym) and (MutSym.Kind = skVariable) and (not MutSym.IsMutable) then
            Error('E0384', Format('Cannot pass immutable variable "%s" to "mut borrow"/"out" parameter %d of "%s.%s"',
              [MutSym.Name, I + 1, ExtClass.Name, ExtMethod.Name]), Arg.Line, Arg.Col);
        end;
        if not TypesAreCompatible(ExpectedType, ArgType) then
          Error('E0308', Format('Argument %d of "%s.%s" expects "%s", but got "%s"',
            [I + 1, ExtClass.Name, ExtMethod.Name, ExpectedType, ArgType]), Arg.Line, Arg.Col);
      end;
      if ExtMethod.IsConstructor then
        Exit(ExtClass.Name)
      else if ExtMethod.IsProcedure then
        Exit('Void')
      else
        Exit(NormalizeTypeName(ExtMethod.ReturnType));
    end;
  end;

  // Record field callback via UFCS syntax or Extern Pascal Class instance call: obj.method(arg)
  if Call.IsQualified and (Call.Args.Count >= 1) then
  begin
    RecExpr := TASTCallArg(Call.Args[0]).Expr;
    if not ((RecExpr is TASTIdentifierExpr) and
            Assigned(FSymbols.Resolve(TASTIdentifierExpr(RecExpr).Name)) and
            (FSymbols.Resolve(TASTIdentifierExpr(RecExpr).Name).Kind = skType)) then
    begin
      ArgType := NormalizeTypeName(ResolveAliasType(CheckExpr(RecExpr)));
      TypeSym := FSymbols.ResolveTypeSymbol(ArgType);
      if Assigned(TypeSym) and (TypeSym.Node is TASTExternClassDecl) then
      begin
        ExtClass := TASTExternClassDecl(TypeSym.Node);
        ExtMethod := nil;
        for I := 0 to ExtClass.Methods.Count - 1 do
          if SameText(TASTFunction(ExtClass.Methods[I]).Name, Call.Callee) then
          begin
            ExtMethod := TASTFunction(ExtClass.Methods[I]);
            Break;
          end;
        if not Assigned(ExtMethod) then
        begin
          if SameText(Call.Callee, 'Free') and (Call.Args.Count = 1) then
          begin
            Call.IsQualified := False;
            Call.IsPascalMethodCall := True;
            Call.Callee := 'Free';
            Exit('Void');
          end;
          Error('E0599', Format('Extern class "%s" has no method named "%s"', [ExtClass.Name, Call.Callee]), Call.Line, Call.Col);
        end;
        if (Call.Args.Count - 1) <> ExtMethod.Params.Count then
          Error('E0061', Format('Method "%s.%s" expects %d argument(s), but got %d',
            [ExtClass.Name, ExtMethod.Name, ExtMethod.Params.Count, Call.Args.Count - 1]), Call.Line, Call.Col);
        for I := 1 to Call.Args.Count - 1 do
        begin
          Arg := TASTCallArg(Call.Args[I]);
          ExpectedType := NormalizeTypeName(TASTParam(ExtMethod.Params[I - 1]).TypeName);
          AnnotateMonadExpr(Arg.Expr, ExpectedType);
          ArgType := CheckExpr(Arg.Expr);
          if (TASTParam(ExtMethod.Params[I - 1]).Ownership in [owMutBorrow, owOut]) and
             (Arg.Expr is TASTIdentifierExpr) then
          begin
            MutSym := FSymbols.Resolve(TASTIdentifierExpr(Arg.Expr).Name);
            if Assigned(MutSym) and (MutSym.Kind = skVariable) and (not MutSym.IsMutable) then
              Error('E0384', Format('Cannot pass immutable variable "%s" to "mut borrow"/"out" parameter %d of "%s.%s"',
                [MutSym.Name, I, ExtClass.Name, ExtMethod.Name]), Arg.Line, Arg.Col);
          end;
          if not TypesAreCompatible(ExpectedType, ArgType) then
            Error('E0308', Format('Argument %d of "%s.%s" expects "%s", but got "%s"',
              [I, ExtClass.Name, ExtMethod.Name, ExpectedType, ArgType]), Arg.Line, Arg.Col);
        end;
        Call.IsQualified := False;
        Call.IsPascalMethodCall := True;
        Call.Callee := ExtMethod.Name;
        if ExtMethod.IsProcedure then
          Exit('Void')
        else
          Exit(NormalizeTypeName(ExtMethod.ReturnType));
      end;
      if Assigned(TypeSym) and (TypeSym.Node is TASTRecordDecl) then
      begin
        RecDecl := TASTRecordDecl(TypeSym.Node);
        for I := 0 to RecDecl.Fields.Count - 1 do
        begin
          if SameText(TASTRecordField(RecDecl.Fields[I]).Name, Call.Callee) then
          begin
            CalleeT := NormalizeTypeName(ResolveAliasType(TASTRecordField(RecDecl.Fields[I]).TypeName));
            FnParams := TStringList.Create;
            try
              if SplitFnType(CalleeT, FnParams, FnRet) or SplitCFnType(CalleeT, FnParams, FnRet) then
              begin
                CheckVisibility(TASTRecordField(RecDecl.Fields[I]).IsPublic, RecDecl.SourceModule, RecDecl.Name + '.' + Call.Callee, Call.Line, Call.Col);
                TASTCallArg(Call.Args[0]).Expr := nil;
                Call.Args.Delete(0);
                Call.IsQualified := False;
                Call.CalleeExpr := TASTMemberAccessExpr.Create(Call.Line, Call.Col, RecExpr, Call.Callee);
                Call.Callee := '';
                if Call.Args.Count <> FnParams.Count then
                  Error('E0061', Format('Callback "%s" expects %d arguments, but got %d',
                    [TASTRecordField(RecDecl.Fields[I]).Name, FnParams.Count, Call.Args.Count]), Call.Line, Call.Col);
                for K := 0 to Call.Args.Count - 1 do
                begin
                  Arg := TASTCallArg(Call.Args[K]);
                  ExpectedType := NormalizeTypeName(FnParams[K]);
                  AnnotateMonadExpr(Arg.Expr, ExpectedType);
                  T3 := CheckExpr(Arg.Expr);
                  if not TypesAreCompatible(ExpectedType, T3) then
                    Error('E0308', Format('Argument %d expects "%s", but got "%s"',
                      [K + 1, ExpectedType, T3]), Arg.Line, Arg.Col);
                end;
                Call.IsIndirectCall := True;
                Call.IndirectFnType := CalleeT;
                Exit(FnRet);
              end;
            finally
              FnParams.Free;
            end;
          end;
        end;
      end;
    end;
  end;

  if SameText(Call.Callee, 'AsBytes') and (Call.Args.Count = 1) then
  begin
    ArgType := NormalizeTypeName(ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr)));
    if ArgType = 'String' then
    begin
      Call.IsQualified := False;
      CheckFreestandingType('UInt8', Call.Line, Call.Col);
      Exit('ReadOnlySpan<UInt8>');
    end;
  end;

  Sym := FSymbols.Resolve(Call.Callee);
  if Assigned(Sym) and (Sym.Kind = skVariable) then
  begin
    CalleeT := NormalizeTypeName(ResolveAliasType(Sym.TypeName));
    FnParams := TStringList.Create;
    try
      if SplitFnType(CalleeT, FnParams, FnRet) or SplitCFnType(CalleeT, FnParams, FnRet) then
      begin
        if Call.Args.Count <> FnParams.Count then
          Error('E0061', Format('Callable "%s" expects %d arguments, but got %d',
            [Call.Callee, FnParams.Count, Call.Args.Count]), Call.Line, Call.Col);
        for I := 0 to Call.Args.Count - 1 do
        begin
          Arg := TASTCallArg(Call.Args[I]);
          ExpectedType := NormalizeTypeName(FnParams[I]);
          AnnotateMonadExpr(Arg.Expr, ExpectedType);
          ArgType := CheckExpr(Arg.Expr);
          if not TypesAreCompatible(ExpectedType, ArgType) then
            Error('E0308', Format('Argument %d of callable "%s" expects "%s", but got "%s"',
              [I + 1, Call.Callee, ExpectedType, ArgType]), Arg.Line, Arg.Col);
        end;
        Call.IsIndirectCall := True;
        Call.IndirectFnType := CalleeT;
        Exit(FnRet);
      end;
    finally
      FnParams.Free;
    end;
  end;

  if (not Assigned(Sym)) or (Sym.Kind = skVariable) or (Sym.Kind = skTrait) then
  begin
    TypeSym := FSymbols.ResolveTypeSymbol(Call.Callee);
    if Assigned(Sym) and (Sym.Kind = skVariable) and Assigned(TypeSym) and
       (TypeSym.Node is TASTRecordDecl) then
      Error('E0428', Format('Cannot call record constructor "%s(...)" because local variable/parameter "%s" (line %d) collides with it case-insensitively in Free Pascal; rename the variable or the record',
        [TASTRecordDecl(TypeSym.Node).Name, Sym.Name, Sym.Line]), Call.Line, Call.Col);
    if Assigned(TypeSym) and (TypeSym.Kind <> skTrait) then
      Sym := TypeSym
    else
      Sym := nil;
  end;

  if Assigned(Sym) and (not WasModuleQualified) and
     (((Sym.Kind = skFunction) and (Call.IsQualified or ((Sym.Line = 0) and (Sym.Node = nil)) or (Sym.SourceModule <> ''))) or
      ((Sym.Kind = skType) and Call.IsQualified)) and
     (Call.Args.Count > 0) and HasAnyTraitMethodNamed(Call.Callee) and
     (not SameText(Call.Callee, 'Default')) and (not SameText(Call.Callee, 'SizeOf')) and
     (not SameText(Call.Callee, 'AlignOf')) and (not SameText(Call.Callee, 'OffsetOf')) and
     (not SameText(Call.Callee, 'PtrFromAddr')) and (not SameText(Call.Callee, 'VolatileRead')) and
     (not SameText(Call.Callee, 'VolatileWrite')) then
  begin
    ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
    if ArgType = 'IntLiteral' then ArgType := 'Int32'
    else if ArgType = 'FloatLiteral' then ArgType := 'Float64';
    if Pos('Box<', ArgType) = 1 then
    begin
      ArgType := Copy(ArgType, 5, Length(ArgType) - 5);
      if (Length(ArgType) > 0) and (ArgType[Length(ArgType)] = '>') then
        ArgType := Copy(ArgType, 1, Length(ArgType) - 1);
    end;
    Mangled := FindTraitMethod(ArgType, Call.Callee);
    if Mangled <> '' then
    begin
      Call.Callee := Mangled;
      Call.IsQualified := False;
      Sym := FSymbols.Resolve(Call.Callee);
    end;
  end;

  if not Assigned(Sym) then
  begin
    // Trait method resolution via first argument (UFCS)
    if Call.Args.Count > 0 then
    begin
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if ArgType = 'IntLiteral' then ArgType := 'Int32'
      else if ArgType = 'FloatLiteral' then ArgType := 'Float64';
      if Pos('Box<', ArgType) = 1 then
      begin
        ArgType := Copy(ArgType, 5, Length(ArgType) - 5);
        if (Length(ArgType) > 0) and (ArgType[Length(ArgType)] = '>') then
          ArgType := Copy(ArgType, 1, Length(ArgType) - 1);
      end;

      Mangled := FindTraitMethod(ArgType, Call.Callee);
      if Mangled <> '' then
      begin
        Call.Callee := Mangled;
        Sym := FSymbols.Resolve(Call.Callee);
      end;
    end;

    if not Assigned(Sym) then
    begin
      if HasForeignImports then
        Error('E0425', Format('Undeclared foreign function "%s": declare its typed signature with "extern c" or "extern pascal"', [Call.Callee]), Call.Line, Call.Col);

      Error('E0425', Format('Function or type not found: "%s"', [Call.Callee]), Call.Line, Call.Col);
    end;
  end;

  CheckVisibility(Sym.IsPublic, Sym.SourceModule, Sym.Name, Call.Line, Call.Col);

  // Unqualified Enum Variant Constructor: Circle(5.0), Rect(width: 3.0, height: 4.0)
  if (Sym.Kind = skEnumVariant) and (Sym.Node is TASTEnumVariant) then
  begin
    VariantNode := TASTEnumVariant(Sym.Node);
    Call.Callee := Sym.TypeName + '.' + VariantNode.Name;
    ReorderAndCheckFields('Enum variant', Call.Callee, VariantNode.Fields, Call);
    Exit(Sym.TypeName);
  end;

  // Distinct Type Constructor: UserId(42)
  if (Sym.Kind = skType) and (Sym.Node is TASTTypeAliasDecl) and TASTTypeAliasDecl(Sym.Node).IsDistinct then
  begin
    AliasDecl := TASTTypeAliasDecl(Sym.Node);
    if Call.Args.Count <> 1 then
      Error('E0061', Format('Distinct type "%s" constructor expects 1 argument, but got %d',
        [AliasDecl.Name, Call.Args.Count]), Call.Line, Call.Col);
    ExpectedType := NormalizeTypeName(AliasDecl.TargetType);
    Arg := TASTCallArg(Call.Args[0]);
    AnnotateMonadExpr(Arg.Expr, ExpectedType);
    ArgType := CheckExpr(Arg.Expr);
    if (not TypesAreCompatible(ExpectedType, ArgType)) and
       (NormalizeTypeName(ResolveUnderlyingType(ExpectedType)) <> NormalizeTypeName(ResolveUnderlyingType(ArgType))) then
      Error('E0308', Format('Argument to distinct type constructor "%s(...)" expects "%s", but got "%s"',
        [AliasDecl.Name, ExpectedType, ArgType]), Arg.Line, Arg.Col);
    Call.Callee := AliasDecl.Name;
    Exit(AliasDecl.Name);
  end;

  // Record Constructor: DataBuffer(id: 101, size: 2048), Pair<Int32, String>(1, "a"), or Pair(1, "a")
  if (Sym.Kind = skType) and (Sym.Node is TASTRecordDecl) then
  begin
    RecDecl := TASTRecordDecl(Sym.Node);
    if Call.GenericArgs.Count > 0 then
    begin
      if RecDecl.GenericParams.Count = 0 then
        Error('E0107', Format('Record "%s" does not take generic type arguments', [RecDecl.Name]), Call.Line, Call.Col);
      Mangled := InstantiateGenericRecord(RecDecl, Call.GenericArgs, Call.Line, Call.Col);
      TypeSym := FSymbols.ResolveTypeSymbol(Mangled);
      RecDecl := TASTRecordDecl(TypeSym.Node);
      Call.Callee := Mangled;
    end
    else if RecDecl.GenericParams.Count > 0 then
    begin
      HasNamed := False;
      HasPositional := False;
      for I := 0 to Call.Args.Count - 1 do
        if TASTCallArg(Call.Args[I]).FieldName <> '' then HasNamed := True
        else HasPositional := True;
      if HasNamed and HasPositional then
        Error('E0061', Format('Record "%s" constructor cannot mix positional and named arguments', [RecDecl.Name]), Call.Line, Call.Col);
      if Call.Args.Count <> RecDecl.Fields.Count then
        Error('E0061', Format('Record "%s" constructor expects %d fields, but got %d',
          [RecDecl.Name, RecDecl.Fields.Count, Call.Args.Count]), Call.Line, Call.Col);

      Inferred := TStringList.Create;
      try
        for G := 0 to RecDecl.GenericParams.Count - 1 do
          Inferred.Add('');
        for I := 0 to Call.Args.Count - 1 do
        begin
          Arg := TASTCallArg(Call.Args[I]);
          ArgType := CheckExpr(Arg.Expr);
          if HasNamed then
          begin
            FieldNameTarget := Arg.FieldName;
            FoundField := False;
            for K := 0 to RecDecl.Fields.Count - 1 do
              if SameText(TASTRecordField(RecDecl.Fields[K]).Name, FieldNameTarget) then
              begin
                UnifyGenericTypes(TASTRecordField(RecDecl.Fields[K]).TypeName, ArgType, RecDecl.GenericParams, Inferred);
                FoundField := True;
                Break;
              end;
            if not FoundField then
              Error('E0609', Format('Record "%s" has no field named "%s"', [RecDecl.Name, FieldNameTarget]), Arg.Line, Arg.Col);
          end
          else
            UnifyGenericTypes(TASTRecordField(RecDecl.Fields[I]).TypeName, ArgType, RecDecl.GenericParams, Inferred);
        end;
        for G := 0 to RecDecl.GenericParams.Count - 1 do
        begin
          if Inferred[G] = '' then
            Error('E0282', Format('Cannot infer generic type parameter "%s" for record "%s"; specify "<...>" explicitly',
              [RecDecl.GenericParams[G], RecDecl.Name]), Call.Line, Call.Col);
          if Inferred[G] = 'IntLiteral' then Inferred[G] := 'Int32'
          else if Inferred[G] = 'FloatLiteral' then Inferred[G] := 'Float64'
          else Inferred[G] := NormalizeTypeName(Inferred[G]);
        end;
        Mangled := InstantiateGenericRecord(RecDecl, Inferred, Call.Line, Call.Col);
        TypeSym := FSymbols.ResolveTypeSymbol(Mangled);
        RecDecl := TASTRecordDecl(TypeSym.Node);
        Call.Callee := Mangled;
      finally
        Inferred.Free;
      end;
    end;

    if RecDecl.IsUnion then
      Error('E0308', Format('Union "%s" cannot be constructed with positional field arguments; use Default(%s) or assign a field', [RecDecl.Name, RecDecl.Name]), Call.Line, Call.Col);
    ReorderAndCheckFields('Record', RecDecl.Name, RecDecl.Fields, Call);
    Exit(RecDecl.Name);
  end;

  // Explicit primitive type cast (Int32(x), UInt32(x), Float64(x), etc.)
  if (Sym.Kind = skType) and (not Assigned(Sym.Node) or not (Sym.Node is TASTRecordDecl)) then
  begin
    if Call.Args.Count <> 1 then
      Error('E0061', Format('Type cast "%s" expects exactly 1 argument', [Call.Callee]), Call.Line, Call.Col);
    if Call.Args.Count > 0 then
      CheckExpr(TASTCallArg(Call.Args[0]).Expr);
    Exit(Call.Callee);
  end;

  // Normal or Generic Function Call
  if Sym.Kind = skFunction then
  begin
    if FFreestanding and (Sym.Line = 0) and (Sym.Node = nil) and (not IsFreestandingAllowedBuiltin(Call.Callee)) then
      Error('E0950', Format('Built-in "%s" requires hosted OS/RTL runtime and is forbidden in --freestanding mode', [Call.Callee]), Call.Line, Call.Col);
    FuncNode := TASTFunction(Sym.Node);

    // If generic function (<T> or <T, U: Trait>), resolve/infer arguments and monomorphize
    if Assigned(FuncNode) and ((FuncNode.GenericParams.Count > 0) or (FuncNode.GenericParam <> '')) then
    begin
      if FuncNode.GenericParams.Count = 0 then
      begin
        FuncNode.GenericParams.Add(FuncNode.GenericParam);
        FuncNode.TraitBounds.Add(FuncNode.TraitBound);
      end;

      ConcreteArgs := TStringList.Create;
      try
        if Call.GenericArgs.Count > 0 then
        begin
          if Call.GenericArgs.Count <> FuncNode.GenericParams.Count then
            Error('E0061', Format('Generic function "%s" expects %d type argument(s), but got %d',
              [FuncNode.Name, FuncNode.GenericParams.Count, Call.GenericArgs.Count]), Call.Line, Call.Col);
          for G := 0 to Call.GenericArgs.Count - 1 do
            ConcreteArgs.Add(NormalizeTypeName(Call.GenericArgs[G]));
        end
        else
        begin
          if Call.Args.Count <> FuncNode.Params.Count then
            Error('E0061', Format('Generic function "%s" expects %d arguments, but got %d',
              [FuncNode.Name, FuncNode.Params.Count, Call.Args.Count]), Call.Line, Call.Col);
          for G := 0 to FuncNode.GenericParams.Count - 1 do
            ConcreteArgs.Add('');
          for I := 0 to Call.Args.Count - 1 do
          begin
            ArgType := CheckExpr(TASTCallArg(Call.Args[I]).Expr);
            ExpectedType := TASTParam(FuncNode.Params[I]).TypeName;
            // Preserve Box<Record> unwrapping for single-param trait-bounded generics
            if (FuncNode.GenericParams.Count = 1) and (FuncNode.TraitBounds.Count > 0) and
               (FuncNode.TraitBounds[0] <> '') and SameText(ExpectedType, FuncNode.GenericParams[0]) and
               (Pos('Box<', ArgType) = 1) then
              ArgType := Trim(Copy(ArgType, 5, Length(ArgType) - 5));
            UnifyGenericTypes(ExpectedType, ArgType, FuncNode.GenericParams, ConcreteArgs);
          end;
          for G := 0 to FuncNode.GenericParams.Count - 1 do
          begin
            if ConcreteArgs[G] = '' then
              Error('E0282', Format('Cannot infer type parameter "%s" for generic function "%s"',
                [FuncNode.GenericParams[G], FuncNode.Name]), Call.Line, Call.Col);
            if ConcreteArgs[G] = 'IntLiteral' then ConcreteArgs[G] := 'Int32'
            else if ConcreteArgs[G] = 'FloatLiteral' then ConcreteArgs[G] := 'Float64'
            else ConcreteArgs[G] := NormalizeTypeName(ConcreteArgs[G]);
          end;
        end;

        for G := 0 to FuncNode.GenericParams.Count - 1 do
        begin
          if (G < FuncNode.TraitBounds.Count) and (FuncNode.TraitBounds[G] <> '') then
          begin
            if not TypeImplementsTrait(ConcreteArgs[G], FuncNode.TraitBounds[G]) then
              Error('E0277', Format('Type "%s" does not implement trait "%s"',
                [ConcreteArgs[G], FuncNode.TraitBounds[G]]), Call.Line, Call.Col);
          end;
        end;

        if ConcreteArgs.Count = 1 then
          MonomorphedName := FuncNode.Name + '_' + MangleTypeName(ConcreteArgs[0])
        else
        begin
          MonomorphedName := FuncNode.Name;
          for G := 0 to ConcreteArgs.Count - 1 do
            MonomorphedName := MonomorphedName + '__' + MangleTypeName(ConcreteArgs[G]);
        end;

        SymMono := FSymbols.GlobalScope.Resolve(MonomorphedName);
        if not Assigned(SymMono) then
          SymMono := FSymbols.Resolve(MonomorphedName);
        if not Assigned(SymMono) then
        begin
          MonoFunc := MonomorphizeFunction(FuncNode, ConcreteArgs);
          MonoFunc.Name := MonomorphedName;
          FModule.Functions.Add(MonoFunc);
          SymMono := TSymbol.Create(MonoFunc.Name, skFunction, MonoFunc.ReturnType, MonoFunc.Line, MonoFunc.Col, False, owNone, MonoFunc);
          SymMono.IsPublic := MonoFunc.IsPublic;
          SymMono.SourceModule := MonoFunc.SourceModule;
          FSymbols.GlobalScope.Define(SymMono);
          SavedCurFunc := FCurrentFunction;
          try
            CheckFunction(MonoFunc);
          finally
            FCurrentFunction := SavedCurFunc;
          end;
        end;

        Call.Callee := MonomorphedName;
        Sym := SymMono;
        FuncNode := TASTFunction(Sym.Node);
      finally
        ConcreteArgs.Free;
      end;
    end;

    if not Assigned(FuncNode) then
    begin
    // Built-in PrintLn with variadic parameters
    if (Call.Callee = 'PrintLn') or (Call.Callee = 'Print') then
    begin
      for I := 0 to Call.Args.Count - 1 do
        CheckExpr(TASTCallArg(Call.Args[I]).Expr);
      Exit('Void');
    end;

    if SameText(Call.Callee, 'Length') or SameText(Call.Callee, 'Count') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', Format('Function "%s" expects 1 argument (String, Array, or Map)', [Call.Callee]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if (ArgType = 'String') and SameText(Call.Callee, 'Length') then
        Exit('UInt32')
      else if IsDynamicArrayType(ArgType, ElemType) or IsSpanType(ArgType, ElemType) or
              IsMapType(ArgType, KeyType, ValType) or (Pos('array[', ArgType) = 1) or
              (Assigned(FSymbols.ResolveTypeSymbol(ArgType)) and (FSymbols.ResolveTypeSymbol(ArgType).Node is TASTArrayDecl)) then
        Exit('Int32')
      else
        Error('E0308', Format('Function "%s" expects String, Array, or Map, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
    end;

    if SameText(Call.Callee, 'Default') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "Default" expects 1 argument (TypeName)', Call.Line, Call.Col);
      if not (TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr) then
        Error('E0308', 'Argument to "Default" must be a valid type name', Call.Line, Call.Col);
      ExpectedType := NormalizeTypeName(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
      if not FSymbols.ResolveType(ExpectedType) then
        Error('E0412', Format('Unknown type in "Default": "%s"', [ExpectedType]), Call.Line, Call.Col);
      Exit(ExpectedType);
    end;

    if SameText(Call.Callee, 'Trim') or SameText(Call.Callee, 'UpperCase') or SameText(Call.Callee, 'LowerCase') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', Format('Function "%s" expects 1 argument (String)', [Call.Callee]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('Argument to "%s" must be String, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      Exit('String');
    end;

    if SameText(Call.Callee, 'StartsWith') or SameText(Call.Callee, 'EndsWith') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', Format('Function "%s" expects 2 arguments (String, String)', [Call.Callee]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('First argument to "%s" must be String, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('Second argument to "%s" must be String, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      Exit('Bool');
    end;

    if SameText(Call.Callee, 'IndexOf') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "IndexOf" expects 2 arguments (String, Substring)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('First argument to "IndexOf" must be String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('Second argument to "IndexOf" must be String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Int32');
    end;

    if SameText(Call.Callee, 'Replace') then
    begin
      if Call.Args.Count <> 3 then
        Error('E0061', 'Function "Replace" expects 3 arguments (String, Old, New)', Call.Line, Call.Col);
      for K := 0 to 2 do
      begin
        ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[K]).Expr));
        if ArgType <> 'String' then
          Error('E0308', Format('Argument %d to "Replace" must be String, got: "%s"', [K + 1, ArgType]), Call.Line, Call.Col);
      end;
      Exit('String');
    end;

    if SameText(Call.Callee, 'Split') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "Split" expects 2 arguments (String, Separator)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('First argument to "Split" must be String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('Second argument to "Split" must be String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('array of String');
    end;

    if SameText(Call.Callee, 'Join') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "Join" expects 2 arguments (String Array, Separator)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if (not IsDynamicArrayType(ArgType, ElemType)) or (ResolveAliasType(ElemType) <> 'String') then
        Error('E0308', Format('First argument to "Join" must be array of String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('Second argument to "Join" must be String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('String');
    end;

    if SameText(Call.Callee, 'PadLeft') or SameText(Call.Callee, 'PadRight') then
    begin
      if (Call.Args.Count < 2) or (Call.Args.Count > 3) then
        Error('E0061', Format('Function "%s" expects 2 or 3 arguments (String, Width [, Fill])', [Call.Callee]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('First argument to "%s" must be String, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if (not IsIntegerType(ArgType)) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Second argument to "%s" must be integer, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      if Call.Args.Count = 3 then
      begin
        ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[2]).Expr));
        if (ArgType <> 'String') and (ArgType <> 'Char') then
          Error('E0308', Format('Third argument to "%s" must be Char or String, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      end;
      Exit('String');
    end;

    if SameText(Call.Callee, 'RepeatStr') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "RepeatStr" expects 2 arguments (String, Count)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('First argument to "RepeatStr" must be String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if (not IsIntegerType(ArgType)) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Second argument to "RepeatStr" must be integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('String');
    end;

    if SameText(Call.Callee, 'StrToFloat') or SameText(Call.Callee, 'TryStrToInt') or SameText(Call.Callee, 'TryStrToFloat') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', Format('Function "%s" expects 1 argument (String)', [Call.Callee]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('Argument to "%s" must be String, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      if SameText(Call.Callee, 'StrToFloat') then Exit('Float64')
      else if SameText(Call.Callee, 'TryStrToInt') then Exit('Option<Int32>')
      else Exit('Option<Float64>');
    end;

    if SameText(Call.Callee, 'Abs') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "Abs" expects 1 numeric argument', Call.Line, Call.Col);
      T1 := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if (not IsNumericType(T1)) and (T1 <> 'IntLiteral') and (T1 <> 'FloatLiteral') then
        Error('E0308', Format('Argument to "Abs" must be numeric, got: "%s"', [T1]), Call.Line, Call.Col);
      if T1 = 'IntLiteral' then Exit('Int32')
      else if T1 = 'FloatLiteral' then Exit('Float64')
      else Exit(T1);
    end;

    if SameText(Call.Callee, 'Min') or SameText(Call.Callee, 'Max') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', Format('Function "%s" expects 2 numeric arguments', [Call.Callee]), Call.Line, Call.Col);
      T1 := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      T2 := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if (not IsNumericType(T1)) and (T1 <> 'IntLiteral') and (T1 <> 'FloatLiteral') then
        Error('E0308', Format('First argument to "%s" must be numeric, got: "%s"', [Call.Callee, T1]), Call.Line, Call.Col);
      if (not IsNumericType(T2)) and (T2 <> 'IntLiteral') and (T2 <> 'FloatLiteral') then
        Error('E0308', Format('Second argument to "%s" must be numeric, got: "%s"', [Call.Callee, T2]), Call.Line, Call.Col);
      if (not TypesAreCompatible(T1, T2)) and (not TypesAreCompatible(T2, T1)) then
        Error('E0308', Format('Incompatible arguments in "%s": "%s" and "%s"', [Call.Callee, T1, T2]), Call.Line, Call.Col);
      if (T1 = 'Float64') or (T2 = 'Float64') then Exit('Float64')
      else if (T1 = 'Float32') or (T2 = 'Float32') then Exit('Float32')
      else if (T1 = 'FloatLiteral') or (T2 = 'FloatLiteral') then Exit('Float64')
      else if (T1 = 'Int64') or (T2 = 'Int64') then Exit('Int64')
      else if (T1 = 'UInt64') or (T2 = 'UInt64') then Exit('UInt64')
      else if T1 = 'IntLiteral' then
      begin
        if T2 = 'IntLiteral' then Exit('Int32')
        else Exit(T2);
      end
      else Exit(T1);
    end;

    if SameText(Call.Callee, 'WrappingAdd') or SameText(Call.Callee, 'WrappingSub') or SameText(Call.Callee, 'WrappingMul') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', Format('Function "%s" expects 2 integer arguments', [Call.Callee]), Call.Line, Call.Col);
      T1 := NormalizeTypeName(ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr)));
      T2 := NormalizeTypeName(ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr)));
      if (not IsIntegerType(T1)) and (T1 <> 'IntLiteral') then
        Error('E0308', Format('First argument to "%s" must be integer, got: "%s"', [Call.Callee, T1]), Call.Line, Call.Col);
      if (not IsIntegerType(T2)) and (T2 <> 'IntLiteral') then
        Error('E0308', Format('Second argument to "%s" must be integer, got: "%s"', [Call.Callee, T2]), Call.Line, Call.Col);
      if (T1 <> 'IntLiteral') and (T2 <> 'IntLiteral') and
         (not TypesAreCompatible(T1, T2)) and (not TypesAreCompatible(T2, T1)) then
        Error('E0308', Format('Incompatible integer types in "%s": "%s" and "%s"', [Call.Callee, T1, T2]), Call.Line, Call.Col);
      if (T1 = 'IntLiteral') and (T2 = 'IntLiteral') then Exit('Int32')
      else if T1 = 'IntLiteral' then Exit(T2)
      else if T2 = 'IntLiteral' then Exit(T1)
      else if (T1 = 'UInt64') or (T2 = 'UInt64') then Exit('UInt64')
      else if (T1 = 'Int64') or (T2 = 'Int64') then Exit('Int64')
      else Exit(T1);
    end;

    if SameText(Call.Callee, 'Clamp') then
    begin
      if Call.Args.Count <> 3 then
        Error('E0061', 'Function "Clamp" expects 3 numeric arguments (Value, Min, Max)', Call.Line, Call.Col);
      T1 := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      T2 := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      T3 := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[2]).Expr));
      if ((not IsNumericType(T1)) and (T1 <> 'IntLiteral') and (T1 <> 'FloatLiteral')) or
         ((not IsNumericType(T2)) and (T2 <> 'IntLiteral') and (T2 <> 'FloatLiteral')) or
         ((not IsNumericType(T3)) and (T3 <> 'IntLiteral') and (T3 <> 'FloatLiteral')) then
        Error('E0308', 'All arguments to "Clamp" must be numeric', Call.Line, Call.Col);
      if ((not TypesAreCompatible(T1, T2)) and (not TypesAreCompatible(T2, T1))) or
         ((not TypesAreCompatible(T1, T3)) and (not TypesAreCompatible(T3, T1))) then
        Error('E0308', Format('Incompatible types in "Clamp": "%s", "%s", "%s"', [T1, T2, T3]), Call.Line, Call.Col);
      if (T1 = 'Float64') or (T2 = 'Float64') or (T3 = 'Float64') then Exit('Float64')
      else if (T1 = 'Float32') or (T2 = 'Float32') or (T3 = 'Float32') then Exit('Float32')
      else if (T1 = 'FloatLiteral') or (T2 = 'FloatLiteral') or (T3 = 'FloatLiteral') then Exit('Float64')
      else if (T1 = 'Int64') or (T2 = 'Int64') or (T3 = 'Int64') then Exit('Int64')
      else if (T1 = 'UInt64') or (T2 = 'UInt64') or (T3 = 'UInt64') then Exit('UInt64')
      else if T1 <> 'IntLiteral' then Exit(T1)
      else if T2 <> 'IntLiteral' then Exit(T2)
      else if T3 <> 'IntLiteral' then Exit(T3)
      else Exit('Int32');
    end;

    if SameText(Call.Callee, 'Sqrt') or SameText(Call.Callee, 'Floor') or SameText(Call.Callee, 'Ceil') or
       SameText(Call.Callee, 'Round') or SameText(Call.Callee, 'Exp') or SameText(Call.Callee, 'Log') or
       SameText(Call.Callee, 'Sin') or SameText(Call.Callee, 'Cos') or SameText(Call.Callee, 'Tan') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', Format('Function "%s" expects 1 numeric argument', [Call.Callee]), Call.Line, Call.Col);
      T1 := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if (not IsNumericType(T1)) and (T1 <> 'IntLiteral') and (T1 <> 'FloatLiteral') then
        Error('E0308', Format('Argument to "%s" must be numeric, got: "%s"', [Call.Callee, T1]), Call.Line, Call.Col);
      Exit('Float64');
    end;

    if SameText(Call.Callee, 'Pow') or SameText(Call.Callee, 'Atan2') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', Format('Function "%s" expects 2 numeric arguments', [Call.Callee]), Call.Line, Call.Col);
      T1 := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      T2 := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if ((not IsNumericType(T1)) and (T1 <> 'IntLiteral') and (T1 <> 'FloatLiteral')) or
         ((not IsNumericType(T2)) and (T2 <> 'IntLiteral') and (T2 <> 'FloatLiteral')) then
        Error('E0308', Format('Arguments to "%s" must be numeric, got: "%s", "%s"', [Call.Callee, T1, T2]), Call.Line, Call.Col);
      Exit('Float64');
    end;

    if SameText(Call.Callee, 'RandomInt') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "RandomInt" expects 2 integer arguments (Min, Max)', Call.Line, Call.Col);
      T1 := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      T2 := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if ((not IsIntegerType(T1)) and (T1 <> 'IntLiteral')) or ((not IsIntegerType(T2)) and (T2 <> 'IntLiteral')) then
        Error('E0308', Format('Arguments to "RandomInt" must be integers, got: "%s", "%s"', [T1, T2]), Call.Line, Call.Col);
      Exit('Int32');
    end;

    if SameText(Call.Callee, 'RandomFloat') then
    begin
      if Call.Args.Count <> 0 then
        Error('E0061', 'Function "RandomFloat" expects no arguments', Call.Line, Call.Col);
      Exit('Float64');
    end;

    if SameText(Call.Callee, 'Delete') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "Delete" expects 2 arguments (DynamicArray, Index)', Call.Line, Call.Col);
      if TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr then
      begin
        SubSym := FSymbols.Resolve(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
        if Assigned(SubSym) and (not SubSym.IsMutable) then
          Error('E0384', Format('Cannot pop element from immutable array (declared with "let"): "%s"', [SubSym.Name]), Call.Line, Call.Col);
      end;
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if not IsDynamicArrayType(ArgType, ElemType) then
        Error('E0308', Format('First argument to "Delete" must be a Dynamic Array, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[1]).Expr);
      if not IsIntegerType(ArgType) then
        Error('E0308', Format('Second argument to "Delete" (index) must be integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Void');
    end;

    if SameText(Call.Callee, 'Insert') then
    begin
      if Call.Args.Count <> 3 then
        Error('E0061', 'Function "Insert" expects 3 arguments (DynamicArray, Index, Value)', Call.Line, Call.Col);
      if TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr then
      begin
        SubSym := FSymbols.Resolve(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
        if Assigned(SubSym) and (not SubSym.IsMutable) then
          Error('E0384', Format('Cannot insert element into immutable array (declared with "let"): "%s"', [SubSym.Name]), Call.Line, Call.Col);
      end;
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if not IsDynamicArrayType(ArgType, ElemType) then
        Error('E0308', Format('First argument to "Insert" must be a Dynamic Array, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[1]).Expr);
      if not IsIntegerType(ArgType) then
        Error('E0308', Format('Second argument to "Insert" (index) must be integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[2]).Expr);
      if not TypesAreCompatible(ElemType, ArgType) then
        Error('E0308', Format('Element type mismatch in "Insert": expected "%s", got "%s"', [ElemType, ArgType]), Call.Line, Call.Col);
      Exit('Void');
    end;

    if SameText(Call.Callee, 'Slice') then
    begin
      if Call.Args.Count <> 3 then
        Error('E0061', 'Function "Slice" expects 3 arguments (DynamicArray, Start, Length)', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if not IsDynamicArrayType(ArgType, ElemType) then
        Error('E0308', Format('First argument to "Slice" must be a Dynamic Array, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[1]).Expr);
      if not IsIntegerType(ArgType) then
        Error('E0308', Format('Second argument to "Slice" (start) must be integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[2]).Expr);
      if not IsIntegerType(ArgType) then
        Error('E0308', Format('Third argument to "Slice" (length) must be integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('array of ' + ElemType);
    end;

    if SameText(Call.Callee, 'Contains') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "Contains" expects 2 arguments', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if ResolveAliasType(ArgType) = 'String' then
      begin
        ArgType := CheckExpr(TASTCallArg(Call.Args[1]).Expr);
        if ResolveAliasType(ArgType) <> 'String' then
          Error('E0308', Format('Second argument to "Contains" on String must be String, got: "%s"', [ArgType]), Call.Line, Call.Col);
        Exit('Bool');
      end;
      if not IsMapType(ArgType, KeyType, ValType) then
        Error('E0308', Format('First argument to "Contains" must be Map or String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[1]).Expr);
      if not TypesAreCompatible(KeyType, ArgType) then
        Error('E0308', Format('Key type mismatch in "Contains": expected "%s", got "%s"', [KeyType, ArgType]), Call.Line, Call.Col);
      Exit('Bool');
    end;

    if SameText(Call.Callee, 'Remove') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "Remove" expects 2 arguments (Map, Key)', Call.Line, Call.Col);
      if TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr then
      begin
        SubSym := FSymbols.Resolve(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
        if Assigned(SubSym) and (not SubSym.IsMutable) then
          Error('E0384', Format('Cannot remove key from immutable map (declared with "let"): "%s"', [SubSym.Name]), Call.Line, Call.Col);
      end;
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if not IsMapType(ArgType, KeyType, ValType) then
        Error('E0308', Format('First argument to "Remove" must be Map, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[1]).Expr);
      if not TypesAreCompatible(KeyType, ArgType) then
        Error('E0308', Format('Key type mismatch in "Remove": expected "%s", got "%s"', [KeyType, ArgType]), Call.Line, Call.Col);
      Exit('Void');
    end;

    if SameText(Call.Callee, 'SetLength') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "SetLength" expects 2 arguments (DynamicArray, Length)', Call.Line, Call.Col);
      if TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr then
      begin
        SubSym := FSymbols.Resolve(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
        if Assigned(SubSym) and (not SubSym.IsMutable) then
          Error('E0384', Format('Cannot resize immutable array (declared with "let"): "%s"', [SubSym.Name]), Call.Line, Call.Col);
      end;
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if not IsDynamicArrayType(ArgType, ElemType) and (ArgType <> 'String') then
        Error('E0308', Format('First argument to "SetLength" must be a Dynamic Array, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[1]).Expr);
      if not IsIntegerType(ArgType) then
        Error('E0308', Format('Second argument to "SetLength" must be integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Void');
    end;

    if SameText(Call.Callee, 'Push') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "Push" expects 2 arguments (DynamicArray, Element)', Call.Line, Call.Col);
      if TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr then
      begin
        SubSym := FSymbols.Resolve(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
        if Assigned(SubSym) and (not SubSym.IsMutable) then
          Error('E0384', Format('Cannot push element to immutable array (declared with "let"): "%s"', [SubSym.Name]), Call.Line, Call.Col);
      end;
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if not IsDynamicArrayType(ArgType, ElemType) then
        Error('E0308', Format('First argument to "Push" must be a Dynamic Array, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[1]).Expr);
      if not TypesAreCompatible(ElemType, ArgType) then
        Error('E0308', Format('Element type mismatch in "Push": expected "%s", got "%s"', [ElemType, ArgType]), Call.Line, Call.Col);
      Exit('Void');
    end;

    if SameText(Call.Callee, 'Pop') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "Pop" expects 1 argument (DynamicArray)', Call.Line, Call.Col);
      if TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr then
      begin
        SubSym := FSymbols.Resolve(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
        if Assigned(SubSym) and (not SubSym.IsMutable) then
          Error('E0384', Format('Cannot pop element from immutable array (declared with "let"): "%s"', [SubSym.Name]), Call.Line, Call.Col);
      end;
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if not IsDynamicArrayType(ArgType, ElemType) then
        Error('E0308', Format('Argument to "Pop" must be a Dynamic Array, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit(ElemType);
    end;

    if SameText(Call.Callee, 'Clear') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "Clear" expects 1 argument (DynamicArray or Map)', Call.Line, Call.Col);
      if TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr then
      begin
        SubSym := FSymbols.Resolve(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
        if Assigned(SubSym) and (not SubSym.IsMutable) then
          Error('E0384', Format('Cannot clear immutable collection (declared with "let"): "%s"', [SubSym.Name]), Call.Line, Call.Col);
      end;
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if (not IsDynamicArrayType(ArgType, ElemType)) and (not IsMapType(ArgType, KeyType, ValType)) then
        Error('E0308', Format('Argument to "Clear" must be a Dynamic Array or Map, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Void');
    end;

    if SameText(Call.Callee, 'Inc') or SameText(Call.Callee, 'Dec') then
    begin
      if (Call.Args.Count < 1) or (Call.Args.Count > 2) then
        Error('E0061', Format('Function "%s" expects 1 or 2 arguments (integer variable[, delta])', [Call.Callee]), Call.Line, Call.Col);
      if TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr then
      begin
        SubSym := FSymbols.Resolve(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
        if Assigned(SubSym) and (not SubSym.IsMutable) then
          Error('E0384', Format('Cannot modify immutable variable with "%s": "%s"', [Call.Callee, SubSym.Name]), Call.Line, Call.Col);
        InvalidateVarInterval(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
      end;
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if not IsIntegerType(ArgType) then
        Error('E0308', Format('First argument to "%s" must be integer, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      if Call.Args.Count = 2 then
      begin
        ArgType := CheckExpr(TASTCallArg(Call.Args[1]).Expr);
        if not IsIntegerType(ArgType) then
          Error('E0308', Format('Increment/decrement delta for "%s" must be integer, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      end;
      Exit('Void');
    end;

    if SameText(Call.Callee, 'Ord') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "Ord" expects 1 argument (Char, Bool, Integer, or Enum)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      SubSym := FSymbols.Resolve(ArgType);
      if (ArgType <> 'Char') and (ArgType <> 'Bool') and (not IsIntegerType(ArgType)) and
         not (Assigned(SubSym) and (SubSym.Node is TASTEnumDecl)) then
        Error('E0308', Format('Invalid argument to "Ord": "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Int32');
    end;

    if SameText(Call.Callee, 'Chr') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "Chr" expects 1 integer argument', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if not IsIntegerType(ArgType) then
        Error('E0308', Format('Argument to "Chr" must be integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Char');
    end;

    if SameText(Call.Callee, 'SizeOf') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "SizeOf" expects 1 argument (Type or Expression)', Call.Line, Call.Col);
      if (TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr) and
         FSymbols.ResolveType(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name) then
        Exit('Int32');
      CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      Exit('Int32');
    end;

    if SameText(Call.Callee, 'AlignOf') then
    begin
      if Call.GenericArgs.Count = 1 then
      begin
        if Call.Args.Count <> 0 then
          Error('E0061', 'AlignOf<T>() takes no value arguments', Call.Line, Call.Col);
        ExpectedType := NormalizeTypeName(Call.GenericArgs[0]);
      end
      else
      begin
        if Call.Args.Count <> 1 then
          Error('E0061', 'AlignOf expects 1 type argument: AlignOf(TypeName) or AlignOf<T>()', Call.Line, Call.Col);
        if not (TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr) then
          Error('E0308', 'Argument to "AlignOf" must be a valid type name', Call.Line, Call.Col);
        ExpectedType := NormalizeTypeName(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
      end;
      if not FSymbols.ResolveType(ExpectedType) then
        Error('E0412', Format('Unknown type "%s" in AlignOf', [ExpectedType]), Call.Line, Call.Col);
      CheckFreestandingType(ExpectedType, Call.Line, Call.Col);
      Exit('USize');
    end;

    if SameText(Call.Callee, 'OffsetOf') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "OffsetOf" expects 2 arguments (RecordType, fieldName)', Call.Line, Call.Col);
      if not (TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr) then
        Error('E0308', 'First argument to "OffsetOf" must be a record type name', Call.Line, Call.Col);
      if not (TASTCallArg(Call.Args[1]).Expr is TASTIdentifierExpr) then
        Error('E0308', 'Second argument to "OffsetOf" must be a field identifier', Call.Line, Call.Col);
      ExpectedType := NormalizeTypeName(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
      if not FSymbols.ResolveType(ExpectedType) then
        Error('E0412', Format('Unknown record type "%s" in OffsetOf', [ExpectedType]), Call.Line, Call.Col);
      CheckFreestandingType(ExpectedType, Call.Line, Call.Col);
      Sym := FSymbols.ResolveTypeSymbol(ResolveAliasType(ExpectedType));
      if (not Assigned(Sym)) or (Sym.Kind <> skType) or (not (Sym.Node is TASTRecordDecl)) then
        Error('E0308', Format('First argument to "OffsetOf" must be a record type, got "%s"', [ExpectedType]), Call.Line, Call.Col);
      ArgType := TASTIdentifierExpr(TASTCallArg(Call.Args[1]).Expr).Name;
      ValType := '';
      for I := 0 to TASTRecordDecl(Sym.Node).Fields.Count - 1 do
      begin
        if SameText(TASTRecordField(TASTRecordDecl(Sym.Node).Fields[I]).Name, ArgType) then
        begin
          ValType := TASTRecordField(TASTRecordDecl(Sym.Node).Fields[I]).Name;
          Break;
        end;
      end;
      if ValType = '' then
        Error('E0599', Format('Record "%s" has no field named "%s"', [TASTRecordDecl(Sym.Node).Name, ArgType]), Call.Line, Call.Col);
      if TASTRecordField(TASTRecordDecl(Sym.Node).Fields[I]).BitWidth > 0 then
        Error('E0967', Format('Cannot compute byte OffsetOf on packed bitfield "%s.%s" (%d bits)',
          [TASTRecordDecl(Sym.Node).Name, ValType, TASTRecordField(TASTRecordDecl(Sym.Node).Fields[I]).BitWidth]), Call.Line, Call.Col);
      Exit('USize');
    end;

    if SameText(Call.Callee, 'SpanFromPtr') then
    begin
      if FUnsafeDepth <= 0 then
        Error('E0312', 'SpanFromPtr<T>(ptr, len) requires an "unsafe ... end unsafe;" block', Call.Line, Call.Col);
      if Call.GenericArgs.Count <> 1 then
        Error('E0061', 'SpanFromPtr requires 1 generic type argument, e.g. SpanFromPtr<UInt8>(ptr, len)', Call.Line, Call.Col);
      if Call.Args.Count <> 2 then
        Error('E0061', 'SpanFromPtr expects 2 arguments (ptr, len)', Call.Line, Call.Col);
      ExpectedType := NormalizeTypeName(Call.GenericArgs[0]);
      if not FSymbols.ResolveType(ExpectedType) then
        Error('E0412', Format('Unknown element type "%s" in SpanFromPtr', [ExpectedType]), Call.Line, Call.Col);
      CheckFreestandingType(ExpectedType, Call.Line, Call.Col);
      ArgType := NormalizeTypeName(ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr)));
      if (ArgType <> '^' + ExpectedType) and (ArgType <> '^' + NormalizeTypeName(ResolveAliasType(ExpectedType))) and
         (ArgType <> 'Pointer') and (ArgType <> 'NilLiteral') then
        Error('E0308', Format('Pointer argument to "SpanFromPtr<%s>" must have type "^%s" or Pointer, got: "%s"', [ExpectedType, ExpectedType, ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if not (IsIntegerType(ArgType) or (ArgType = 'IntLiteral')) then
        Error('E0308', Format('Length argument to "SpanFromPtr" must be an integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Span<' + ExpectedType + '>');
    end;

    if SameText(Call.Callee, 'SpanFromArray') or SameText(Call.Callee, 'AsSpan') or
       SameText(Call.Callee, 'AsReadOnlySpan') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', Format('Function "%s" expects 1 argument (array or String)', [Call.Callee]), Call.Line, Call.Col);
      ArgType := NormalizeTypeName(ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr)));
      ElemType := '';
      if SameText(Call.Callee, 'AsReadOnlySpan') and (ArgType = 'String') then
      begin
        CheckFreestandingType('UInt8', Call.Line, Call.Col);
        Exit('ReadOnlySpan<UInt8>');
      end
      else if SameText(Call.Callee, 'AsReadOnlySpan') and IsSpanType(ArgType, ElemType) then
      begin
        ElemType := NormalizeTypeName(ElemType);
        CheckFreestandingType(ElemType, Call.Line, Call.Col);
        Exit('ReadOnlySpan<' + ElemType + '>');
      end
      else if IsDynamicArrayType(ArgType, ElemType) then
      begin
        // ElemType populated
      end
      else if (Pos('array[', ArgType) = 1) and (Pos('] of ', ArgType) > 0) then
        ElemType := Trim(Copy(ArgType, Pos('] of ', ArgType) + 5, Length(ArgType)))
      else
      begin
        Sym := FSymbols.Resolve(ArgType);
        if Assigned(Sym) and (Sym.Kind = skType) and (Sym.Node is TASTArrayDecl) then
          ElemType := TASTArrayDecl(Sym.Node).ElemType;
      end;
      if ElemType = '' then
        Error('E0308', Format('Argument to "%s" must be a fixed or dynamic array, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      ElemType := NormalizeTypeName(ElemType);
      CheckFreestandingType(ElemType, Call.Line, Call.Col);
      if SameText(Call.Callee, 'AsReadOnlySpan') then
        Exit('ReadOnlySpan<' + ElemType + '>')
      else
        Exit('Span<' + ElemType + '>');
    end;

    if SameText(Call.Callee, 'SubSpan') then
    begin
      if Call.Args.Count <> 3 then
        Error('E0061', Format('Function "%s" expects 3 arguments (span, start, len)', [Call.Callee]), Call.Line, Call.Col);
      CalleeT := NormalizeTypeName(ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr)));
      if not IsSpanType(CalleeT, ElemType) then
        Error('E0308', Format('First argument to "SubSpan" must be a Span<T> or ReadOnlySpan<T>, got: "%s"', [CalleeT]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if not (IsIntegerType(ArgType) or (ArgType = 'IntLiteral')) then
        Error('E0308', Format('Second argument to "SubSpan" (start) must be integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[2]).Expr));
      if not (IsIntegerType(ArgType) or (ArgType = 'IntLiteral')) then
        Error('E0308', Format('Third argument to "SubSpan" (len) must be integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      if IsReadOnlySpanType(CalleeT, ValType) then
        Exit('ReadOnlySpan<' + ElemType + '>')
      else
        Exit('Span<' + ElemType + '>');
    end;

    if SameText(Call.Callee, 'BitMask') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "BitMask" expects 1 argument (width)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if not (IsIntegerType(ArgType) or (ArgType = 'IntLiteral')) then
        Error('E0308', Format('Argument to "BitMask" must be an integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('UInt64');
    end;

    if SameText(Call.Callee, 'BitTest') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "BitTest" expects 2 arguments (val, bit)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if not (IsIntegerType(ArgType) or (ArgType = 'IntLiteral')) then
        Error('E0308', Format('First argument to "BitTest" must be an integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if not (IsIntegerType(ArgType) or (ArgType = 'IntLiteral')) then
        Error('E0308', Format('Second argument to "BitTest" must be an integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Bool');
    end;

    if SameText(Call.Callee, 'BitSet') or SameText(Call.Callee, 'BitClear') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', Format('Function "%s" expects 2 arguments (val, bit)', [Call.Callee]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if not (IsIntegerType(ArgType) or (ArgType = 'IntLiteral')) then
        Error('E0308', Format('First argument to "%s" must be an integer, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if not (IsIntegerType(ArgType) or (ArgType = 'IntLiteral')) then
        Error('E0308', Format('Second argument to "%s" must be an integer, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      Exit('UInt64');
    end;

    if SameText(Call.Callee, 'BitExtract') then
    begin
      if Call.Args.Count <> 3 then
        Error('E0061', 'Function "BitExtract" expects 3 arguments (val, lsb, width)', Call.Line, Call.Col);
      for I := 0 to 2 do
      begin
        ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[I]).Expr));
        if not (IsIntegerType(ArgType) or (ArgType = 'IntLiteral')) then
          Error('E0308', Format('Argument %d to "BitExtract" must be an integer, got: "%s"', [I + 1, ArgType]), Call.Line, Call.Col);
      end;
      Exit('UInt64');
    end;

    if SameText(Call.Callee, 'BitInsert') then
    begin
      if Call.Args.Count <> 4 then
        Error('E0061', 'Function "BitInsert" expects 4 arguments (val, lsb, width, fieldVal)', Call.Line, Call.Col);
      for I := 0 to 3 do
      begin
        ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[I]).Expr));
        if not (IsIntegerType(ArgType) or (ArgType = 'IntLiteral')) then
          Error('E0308', Format('Argument %d to "BitInsert" must be an integer, got: "%s"', [I + 1, ArgType]), Call.Line, Call.Col);
      end;
      Exit('UInt64');
    end;

    if SameText(Call.Callee, 'PtrFromAddr') then
    begin
      if FUnsafeDepth <= 0 then
        Error('E0312', 'PtrFromAddr<T>(addr) requires an "unsafe ... end unsafe;" block', Call.Line, Call.Col);
      if Call.GenericArgs.Count <> 1 then
        Error('E0061', 'PtrFromAddr requires 1 generic type argument, e.g. PtrFromAddr<UInt16>(addr)', Call.Line, Call.Col);
      if Call.Args.Count <> 1 then
        Error('E0061', 'PtrFromAddr expects 1 integer address argument', Call.Line, Call.Col);
      ExpectedType := NormalizeTypeName(Call.GenericArgs[0]);
      if not FSymbols.ResolveType(ExpectedType) then
        Error('E0412', Format('Unknown target type "%s" in PtrFromAddr', [ExpectedType]), Call.Line, Call.Col);
      CheckFreestandingType(ExpectedType, Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if not IsIntegerType(ArgType) then
        Error('E0308', Format('Address argument to "PtrFromAddr" must be an integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('^' + ExpectedType);
    end;

    if SameText(Call.Callee, 'AddrOf') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'AddrOf expects 1 pointer argument', Call.Line, Call.Col);
      if FindBitfieldMember(TASTCallArg(Call.Args[0]).Expr, T1, T2, K) then
        Error('E0967', Format('Cannot take the address of packed bitfield "%s.%s"', [T1, T2]), Call.Line, Call.Col);
      ArgType := NormalizeTypeName(ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr)));
      if (Pos('^', ArgType) <> 1) and (ArgType <> 'Pointer') and (ArgType <> 'CStr') and (ArgType <> 'NilLiteral') then
        Error('E0308', Format('Argument to "AddrOf" must be a pointer or CStr, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('USize');
    end;

    if SameText(Call.Callee, 'VolatileRead') then
    begin
      if FUnsafeDepth <= 0 then
        Error('E0312', 'VolatileRead<T>(ptr) requires an "unsafe ... end unsafe;" block', Call.Line, Call.Col);
      if Call.GenericArgs.Count <> 1 then
        Error('E0061', 'VolatileRead requires 1 generic type argument, e.g. VolatileRead<UInt16>(ptr)', Call.Line, Call.Col);
      if Call.Args.Count <> 1 then
        Error('E0061', 'VolatileRead expects 1 pointer argument', Call.Line, Call.Col);
      ExpectedType := NormalizeTypeName(Call.GenericArgs[0]);
      if not FSymbols.ResolveType(ExpectedType) then
        Error('E0412', Format('Unknown target type "%s" in VolatileRead', [ExpectedType]), Call.Line, Call.Col);
      CheckFreestandingType(ExpectedType, Call.Line, Call.Col);
      ArgType := NormalizeTypeName(ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr)));
      if (ArgType <> '^' + ExpectedType) and (ArgType <> '^' + NormalizeTypeName(ResolveAliasType(ExpectedType))) then
        Error('E0308', Format('Pointer argument to "VolatileRead<%s>" must have type "^%s", got: "%s"', [ExpectedType, ExpectedType, ArgType]), Call.Line, Call.Col);
      Exit(ExpectedType);
    end;

    if SameText(Call.Callee, 'VolatileWrite') then
    begin
      if FUnsafeDepth <= 0 then
        Error('E0312', 'VolatileWrite<T>(ptr, val) requires an "unsafe ... end unsafe;" block', Call.Line, Call.Col);
      if Call.GenericArgs.Count <> 1 then
        Error('E0061', 'VolatileWrite requires 1 generic type argument, e.g. VolatileWrite<UInt16>(ptr, val)', Call.Line, Call.Col);
      if Call.Args.Count <> 2 then
        Error('E0061', 'VolatileWrite expects 2 arguments (ptr, value)', Call.Line, Call.Col);
      ExpectedType := NormalizeTypeName(Call.GenericArgs[0]);
      if not FSymbols.ResolveType(ExpectedType) then
        Error('E0412', Format('Unknown target type "%s" in VolatileWrite', [ExpectedType]), Call.Line, Call.Col);
      CheckFreestandingType(ExpectedType, Call.Line, Call.Col);
      ArgType := NormalizeTypeName(ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr)));
      if (ArgType <> '^' + ExpectedType) and (ArgType <> '^' + NormalizeTypeName(ResolveAliasType(ExpectedType))) then
        Error('E0308', Format('Pointer argument to "VolatileWrite<%s>" must have type "^%s", got: "%s"', [ExpectedType, ExpectedType, ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if not TypesAreCompatible(ExpectedType, ArgType) then
        Error('E0308', Format('Value argument to "VolatileWrite<%s>" must be compatible with "%s", got: "%s"', [ExpectedType, ExpectedType, ArgType]), Call.Line, Call.Col);
      Exit('Void');
    end;

    if (SameText(Call.Callee, 'AtomicLoad') or SameText(Call.Callee, 'AtomicStore') or
        SameText(Call.Callee, 'AtomicExchange') or SameText(Call.Callee, 'AtomicFetchAdd') or
        SameText(Call.Callee, 'AtomicFetchSub') or SameText(Call.Callee, 'AtomicCompareExchange')) then
    begin
      if (Call.GenericArgs.Count = 0) and Assigned(FModule) then
      begin
        FuncNode := nil;
        for I := 0 to FModule.Functions.Count - 1 do
          if SameText(TASTFunction(FModule.Functions[I]).Name, Call.Callee) then
          begin
            FuncNode := TASTFunction(FModule.Functions[I]);
            if not FuncNode.IsInterfaceDecl then Break;
          end;
        if Assigned(FuncNode) then
        begin
          if Call.Args.Count <> FuncNode.Params.Count then
            Error('E0061', Format('Function "%s" expects %d arguments, but got %d',
              [FuncNode.Name, FuncNode.Params.Count, Call.Args.Count]), Call.Line, Call.Col);
          for I := 0 to Call.Args.Count - 1 do
          begin
            Arg := TASTCallArg(Call.Args[I]);
            ExpectedType := NormalizeTypeName(TASTParam(FuncNode.Params[I]).TypeName);
            AnnotateMonadExpr(Arg.Expr, ExpectedType);
            ArgType := CheckExpr(Arg.Expr);
            AnnotateMonadExpr(Arg.Expr, ExpectedType);
            if not TypesAreCompatible(ExpectedType, ArgType) then
              Error('E0308', Format('Argument %d of function "%s" expects "%s", but got "%s"',
                [I + 1, FuncNode.Name, ExpectedType, ArgType]), Arg.Line, Arg.Col);
          end;
          if FuncNode.IsAsync then
            Exit('Task<' + NormalizeTypeName(FuncNode.ReturnType) + '>');
          Exit(NormalizeTypeName(FuncNode.ReturnType));
        end;
      end;
      if FUnsafeDepth <= 0 then
        Error('E0312', Format('%s<T>(...) requires an "unsafe ... end unsafe;" block', [Call.Callee]), Call.Line, Call.Col);
      if Call.GenericArgs.Count <> 1 then
        Error('E0061', Format('%s requires 1 generic type argument, e.g. %s<UInt32>(...)', [Call.Callee, Call.Callee]), Call.Line, Call.Col);
      if SameText(Call.Callee, 'AtomicLoad') then K := 1
      else if SameText(Call.Callee, 'AtomicCompareExchange') then K := 3
      else K := 2;
      if Call.Args.Count <> K then
        Error('E0061', Format('%s expects %d argument(s)', [Call.Callee, K]), Call.Line, Call.Col);
      ExpectedType := NormalizeTypeName(Call.GenericArgs[0]);
      if not FSymbols.ResolveType(ExpectedType) then
        Error('E0412', Format('Unknown target type "%s" in %s', [ExpectedType, Call.Callee]), Call.Line, Call.Col);
      CheckFreestandingType(ExpectedType, Call.Line, Call.Col);
      if SameText(Call.Callee, 'AtomicFetchAdd') or SameText(Call.Callee, 'AtomicFetchSub') then
      begin
        if not IsAtomicIntType(ExpectedType) then
          Error('E0308', Format('"%s" only supports atomic integer types (Int32, UInt32, Int64, UInt64, ISize, USize), got: "%s"', [Call.Callee, ExpectedType]), Call.Line, Call.Col);
      end
      else if not IsAtomicType(ExpectedType) then
        Error('E0308', Format('"%s" does not support type "%s" (expected Int32, UInt32, Int64, UInt64, ISize, USize, Pointer, or ^T)', [Call.Callee, ExpectedType]), Call.Line, Call.Col);

      ArgType := NormalizeTypeName(ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr)));
      if (ArgType <> '^' + ExpectedType) and (ArgType <> '^' + NormalizeTypeName(ResolveAliasType(ExpectedType))) then
        Error('E0308', Format('Pointer argument to "%s<%s>" must have type "^%s", got: "%s"', [Call.Callee, ExpectedType, ExpectedType, ArgType]), Call.Line, Call.Col);

      for I := 1 to K - 1 do
      begin
        ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[I]).Expr));
        if not TypesAreCompatible(ExpectedType, ArgType) then
          Error('E0308', Format('Argument %d to "%s<%s>" must be compatible with "%s", got: "%s"', [I + 1, Call.Callee, ExpectedType, ExpectedType, ArgType]), Call.Line, Call.Col);
      end;

      if SameText(Call.Callee, 'AtomicStore') then Exit('Void')
      else if SameText(Call.Callee, 'AtomicCompareExchange') then Exit('Bool')
      else Exit(ExpectedType);
    end;

    if SameText(Call.Callee, 'MemoryFence') or SameText(Call.Callee, 'ReadFence') or
       SameText(Call.Callee, 'WriteFence') or SameText(Call.Callee, 'CompilerFence') or
       SameText(Call.Callee, 'CpuRelax') then
    begin
      if Call.GenericArgs.Count <> 0 then
        Error('E0061', Format('"%s" does not take generic type arguments', [Call.Callee]), Call.Line, Call.Col);
      if Call.Args.Count <> 0 then
        Error('E0061', Format('Function "%s" expects 0 arguments', [Call.Callee]), Call.Line, Call.Col);
      Exit('Void');
    end;

    if Call.Callee = 'CharAt' then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "CharAt" expects 2 arguments (String, UInt32)', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if ArgType <> 'String' then
        Error('E0308', Format('First argument to "CharAt" must be String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[1]).Expr);
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Second argument to "CharAt" must be integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('String');
    end;

    if Call.Callee = 'ByteAt' then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "ByteAt" expects 2 arguments (String, Int32)', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if ArgType <> 'String' then
        Error('E0308', Format('First argument to "ByteAt" must be String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[1]).Expr);
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Second argument to "ByteAt" must be integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Int32');
    end;

    if Call.Callee = 'CharFromByte' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "CharFromByte" expects 1 argument (Int32)', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Argument to "CharFromByte" must be integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('String');
    end;

    if Call.Callee = 'Substring' then
    begin
      if Call.Args.Count <> 3 then
        Error('E0061', 'Function "Substring" expects 3 arguments (String, UInt32, UInt32)', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if ArgType <> 'String' then
        Error('E0308', Format('First argument to "Substring" must be String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[1]).Expr);
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Second argument (start) to "Substring" must be integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[2]).Expr);
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Third argument (len) to "Substring" must be integer, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('String');
    end;

    if Call.Callee = 'FileExists' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "FileExists" expects 1 argument (String)', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if ArgType <> 'String' then
        Error('E0308', Format('Function "FileExists" expects String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Bool');
    end;

    if Call.Callee = 'ReadFile' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "ReadFile" expects 1 argument (String)', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if ArgType <> 'String' then
        Error('E0308', Format('Function "ReadFile" expects String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('String');
    end;

    if Call.Callee = 'WriteFile' then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "WriteFile" expects 2 arguments (String, String)', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if ArgType <> 'String' then
        Error('E0308', Format('First argument to "WriteFile" must be String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[1]).Expr);
      if ArgType <> 'String' then
        Error('E0308', Format('Second argument to "WriteFile" must be String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Bool');
    end;

    if Call.Callee = 'ReadFileBytes' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "ReadFileBytes" expects 1 argument (String)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('Function "ReadFileBytes" expects String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('array of UInt8');
    end;

    if Call.Callee = 'WriteFileBytes' then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "WriteFileBytes" expects 2 arguments (String, array of UInt8)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('First argument to "WriteFileBytes" must be String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if (not IsDynamicArrayType(ArgType, ElemType)) or ((ElemType <> 'UInt8') and (ElemType <> 'Byte')) then
        Error('E0308', Format('Second argument to "WriteFileBytes" must be array of UInt8, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Bool');
    end;

    if Call.Callee = 'OsRandomBytes' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "OsRandomBytes" expects 1 argument (count: Int32)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Function "OsRandomBytes" expects integer type, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('array of UInt8');
    end;

    if Call.Callee = 'ExecProcess' then
    begin
      if Call.Args.Count <> 3 then
        Error('E0061', 'Function "ExecProcess" expects 3 arguments (prog: String, args: array of String, cwd: String)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('First argument to "ExecProcess" must be String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if (not IsDynamicArrayType(ArgType, ElemType)) or (ElemType <> 'String') then
        Error('E0308', Format('Second argument to "ExecProcess" must be array of String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[2]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('Third argument to "ExecProcess" must be String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('array of String');
    end;

    if (Call.Callee = 'CreateDir') or (Call.Callee = 'RemoveDir') or (Call.Callee = 'DeleteFile') or (Call.Callee = 'DirExists') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', Format('Function "%s" expects 1 argument (String)', [Call.Callee]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if ArgType <> 'String' then
        Error('E0308', Format('Function "%s" expects String, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      Exit('Bool');
    end;

    if Call.Callee = 'FileSize' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "FileSize" expects 1 argument (String)', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if ArgType <> 'String' then
        Error('E0308', Format('Function "FileSize" expects String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Int64');
    end;

    if SameText(Call.Callee, 'ReadLn') then
    begin
      if Call.Args.Count <> 0 then
        Error('E0061', 'Function "ReadLn" expects no arguments', Call.Line, Call.Col);
      Exit('String');
    end;

    if SameText(Call.Callee, 'GetEnv') or SameText(Call.Callee, 'ListDir') or
       SameText(Call.Callee, 'HasEnv') or SameText(Call.Callee, 'UnsetEnv') or
       SameText(Call.Callee, 'SetCwd') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', Format('Function "%s" expects 1 argument (String)', [Call.Callee]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('Argument to "%s" must be String, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      if SameText(Call.Callee, 'ListDir') then Exit('array of String')
      else if SameText(Call.Callee, 'GetEnv') then Exit('String')
      else Exit('Bool');
    end;

    if SameText(Call.Callee, 'GetCwd') or SameText(Call.Callee, 'GetTempDir') then
    begin
      if Call.Args.Count <> 0 then
        Error('E0061', Format('Function "%s" expects no arguments', [Call.Callee]), Call.Line, Call.Col);
      Exit('String');
    end;

    if SameText(Call.Callee, 'SetEnv') or SameText(Call.Callee, 'CopyFile') or SameText(Call.Callee, 'RenameFile') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', Format('Function "%s" expects 2 arguments (String, String)', [Call.Callee]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('First argument to "%s" must be String, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if ArgType <> 'String' then
        Error('E0308', Format('Second argument to "%s" must be String, got: "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      Exit('Bool');
    end;

    if Call.Callee = 'GetNanoseconds' then
    begin
      if Call.Args.Count <> 0 then
        Error('E0061', 'Function "GetNanoseconds" expects no arguments', Call.Line, Call.Col);
      Exit('UInt64');
    end;

    if Call.Callee = 'GetUnixTimestampMs' then
    begin
      if Call.Args.Count <> 0 then
        Error('E0061', 'Function "GetUnixTimestampMs" expects no arguments', Call.Line, Call.Col);
      Exit('Int64');
    end;

    if Call.Callee = 'GetLocalUtcOffsetSeconds' then
    begin
      if Call.Args.Count <> 0 then
        Error('E0061', 'Function "GetLocalUtcOffsetSeconds" expects no arguments', Call.Line, Call.Col);
      Exit('Int32');
    end;

    if Call.Callee = 'SleepMs' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "SleepMs" expects 1 argument (UInt32)', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Function "SleepMs" expects integer type, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Void');
    end;

    if Call.Callee = 'IntToStr' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "IntToStr" expects 1 argument (Int32)', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Function "IntToStr" expects integer type, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('String');
    end;

    if Call.Callee = 'FloatToStr' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "FloatToStr" expects 1 argument (Float64)', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if not IsNumericType(ArgType) and (ArgType <> 'FloatLiteral') and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Function "FloatToStr" expects numeric type, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('String');
    end;

    if Call.Callee = 'BoolToStr' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "BoolToStr" expects 1 argument (Bool)', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if (ArgType <> 'Bool') then
        Error('E0308', Format('Function "BoolToStr" expects Bool, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('String');
    end;

    if Call.Callee = 'StrToInt' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "StrToInt" expects 1 argument (String)', Call.Line, Call.Col);
      Exit('Int32');
    end;

    if Call.Callee = 'ParamCount' then
    begin
      if Call.Args.Count <> 0 then
        Error('E0061', 'Function "ParamCount" expects no arguments', Call.Line, Call.Col);
      Exit('Int32');
    end;

    if Call.Callee = 'ParamStr' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "ParamStr" expects 1 argument (Int32)', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Function "ParamStr" expects Int32, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('String');
    end;

    if Call.Callee = 'Assert' then
    begin
      if (Call.Args.Count < 1) or (Call.Args.Count > 2) then
        Error('E0061', 'Function "Assert" expects 1 or 2 arguments (Condition: Bool [, Message: String])', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if ArgType <> 'Bool' then
        Error('E0308', Format('First argument to "Assert" must be Bool, got: "%s"', [ArgType]), Call.Line, Call.Col);
      if Call.Args.Count = 2 then
      begin
        ArgType := CheckExpr(TASTCallArg(Call.Args[1]).Expr);
        if (ArgType <> 'String') and (ArgType <> 'CStr') then
          Error('E0308', Format('Second argument to "Assert" must be String or CStr, got: "%s"', [ArgType]), Call.Line, Call.Col);
      end;
      Exit('Void');
    end;

    if SameText(Call.Callee, 'CStrToString') then
    begin
      if Call.GenericArgs.Count <> 0 then
        Error('E0061', 'Function "CStrToString" does not take generic type arguments', Call.Line, Call.Col);
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "CStrToString" expects 1 argument (CStr)', Call.Line, Call.Col);
      ArgType := NormalizeTypeName(ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr)));
      if (ArgType <> 'CStr') and (ArgType <> '^Char') and (ArgType <> '^CChar') and (ArgType <> 'NilLiteral') then
        Error('E0308', Format('Function "CStrToString" expects CStr (or ^Char / ^CChar / nil), got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('String');
    end;

    if SameText(Call.Callee, 'StringAsCStr') then
    begin
      if Call.GenericArgs.Count <> 0 then
        Error('E0061', 'Function "StringAsCStr" does not take generic type arguments', Call.Line, Call.Col);
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "StringAsCStr" expects 1 argument (String)', Call.Line, Call.Col);
      ArgType := NormalizeTypeName(ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr)));
      if ArgType <> 'String' then
        Error('E0308', Format('Function "StringAsCStr" expects String, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('CStr');
    end;

    if Call.Callee = 'SocketCreate' then
    begin
      if Call.Args.Count <> 0 then
        Error('E0061', 'Function "SocketCreate" expects no arguments', Call.Line, Call.Col);
      Exit('Int32');
    end;

    if Call.Callee = 'SocketListen' then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "SocketListen" expects 2 arguments (Port: UInt32, Backlog: Int32)', Call.Line, Call.Col);
      Exit('Int32');
    end;

    if Call.Callee = 'SocketAccept' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "SocketAccept" expects 1 argument (ListenFd: Int32)', Call.Line, Call.Col);
      Exit('Int32');
    end;

    if Call.Callee = 'SocketConnect' then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "SocketConnect" expects 2 arguments (Host: String, Port: UInt32)', Call.Line, Call.Col);
      Exit('Int32');
    end;

    if Call.Callee = 'SocketSend' then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "SocketSend" expects 2 arguments (Fd: Int32, Data: String)', Call.Line, Call.Col);
      Exit('Int32');
    end;

    if Call.Callee = 'SocketRecv' then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "SocketRecv" expects 2 arguments (Fd: Int32, MaxLen: Int32)', Call.Line, Call.Col);
      Exit('String');
    end;

    if Call.Callee = 'SocketClose' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "SocketClose" expects 1 argument (Fd: Int32)', Call.Line, Call.Col);
      Exit('Void');
    end;

    if Call.Callee = 'SocketSetTimeout' then
    begin
      if Call.Args.Count <> 3 then
        Error('E0061', 'Function "SocketSetTimeout" expects 3 arguments (Fd: Int32, ReadMs: Int32, WriteMs: Int32)', Call.Line, Call.Col);
      CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      CheckExpr(TASTCallArg(Call.Args[1]).Expr);
      CheckExpr(TASTCallArg(Call.Args[2]).Expr);
      Exit('Bool');
    end;

    if Call.Callee = 'SocketPeerIP' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "SocketPeerIP" expects 1 argument (Fd: Int32)', Call.Line, Call.Col);
      CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      Exit('String');
    end;

    if Call.Callee = 'SocketSendHex' then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "SocketSendHex" expects 2 arguments (Fd: Int32, HexData: String)', Call.Line, Call.Col);
      CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      CheckExpr(TASTCallArg(Call.Args[1]).Expr);
      Exit('Int32');
    end;

    if Call.Callee = 'SocketRecvHex' then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "SocketRecvHex" expects 2 arguments (Fd: Int32, MaxLen: Int32)', Call.Line, Call.Col);
      CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      CheckExpr(TASTCallArg(Call.Args[1]).Expr);
      Exit('String');
    end;

    if Call.Callee = 'SocketSendFile' then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "SocketSendFile" expects 2 arguments (Fd: Int32, Path: String)', Call.Line, Call.Col);
      CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      CheckExpr(TASTCallArg(Call.Args[1]).Expr);
      Exit('Int64');
    end;

    if Call.Callee = 'SocketSendBytes' then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "SocketSendBytes" expects 2 arguments (Fd: Int32, Data: array of UInt8)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('First argument to "SocketSendBytes" must be integer type, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if (not IsDynamicArrayType(ArgType, ElemType)) or ((ElemType <> 'UInt8') and (ElemType <> 'Byte')) then
        Error('E0308', Format('Second argument to "SocketSendBytes" must be array of UInt8, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Int32');
    end;

    if Call.Callee = 'SocketRecvBytes' then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "SocketRecvBytes" expects 2 arguments (Fd: Int32, MaxLen: Int32)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('First argument to "SocketRecvBytes" must be integer type, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Second argument to "SocketRecvBytes" must be integer type, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('array of UInt8');
    end;

    if Call.Callee = 'SocketSetNonBlocking' then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', 'Function "SocketSetNonBlocking" expects 2 arguments (Fd: Int32, NonBlocking: Bool)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('First argument to "SocketSetNonBlocking" must be integer type, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if ArgType <> 'Bool' then
        Error('E0308', Format('Second argument to "SocketSetNonBlocking" must be Bool, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Bool');
    end;

    if Call.Callee = 'SocketPoll' then
    begin
      if Call.Args.Count <> 3 then
        Error('E0061', 'Function "SocketPoll" expects 3 arguments (Fd: Int32, Events: Int32, TimeoutMs: Int32)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('First argument to "SocketPoll" must be integer type, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Second argument to "SocketPoll" must be integer type, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[2]).Expr));
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Third argument to "SocketPoll" must be integer type, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Int32');
    end;

    if Call.Callee = 'SocketPollMany' then
    begin
      if Call.Args.Count <> 3 then
        Error('E0061', 'Function "SocketPollMany" expects 3 arguments (Fds: array of Int32, Events: array of Int32, TimeoutMs: Int32)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if (not IsDynamicArrayType(ArgType, ElemType)) or (ElemType <> 'Int32') then
        Error('E0308', Format('First argument to "SocketPollMany" must be array of Int32, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[1]).Expr));
      if (not IsDynamicArrayType(ArgType, ElemType)) or (ElemType <> 'Int32') then
        Error('E0308', Format('Second argument to "SocketPollMany" must be array of Int32, got: "%s"', [ArgType]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[2]).Expr));
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Third argument to "SocketPollMany" must be integer type, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('array of Int32');
    end;

    if Call.Callee = 'SignalInstallShutdown' then
    begin
      if Call.Args.Count <> 0 then
        Error('E0061', 'Function "SignalInstallShutdown" expects no arguments', Call.Line, Call.Col);
      Exit('Bool');
    end;

    if Call.Callee = 'SignalHasShutdown' then
    begin
      if Call.Args.Count <> 0 then
        Error('E0061', 'Function "SignalHasShutdown" expects no arguments', Call.Line, Call.Col);
      Exit('Bool');
    end;

    if Call.Callee = 'SignalLastCode' then
    begin
      if Call.Args.Count <> 0 then
        Error('E0061', 'Function "SignalLastCode" expects no arguments', Call.Line, Call.Col);
      Exit('Int32');
    end;

    if Call.Callee = 'SignalResetShutdown' then
    begin
      if Call.Args.Count <> 0 then
        Error('E0061', 'Function "SignalResetShutdown" expects no arguments', Call.Line, Call.Col);
      Exit('Void');
    end;

    if Call.Callee = 'SignalTriggerShutdown' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "SignalTriggerShutdown" expects 1 argument (Code: Int32)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('Argument to "SignalTriggerShutdown" must be integer type, got: "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Void');
    end;

    if SameText(Call.Callee, 'Free') or SameText(Call.Callee, 'Dispose') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', Format('Function "%s" expects 1 argument', [Call.Callee]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if (Pos('^', ArgType) = 1) or SameText(ArgType, 'Pointer') then
      begin
        if FUnsafeDepth <= 0 then
          Error('E0133', Format('Calling "%s" on raw pointer ("%s") requires an unsafe block', [Call.Callee, ArgType]), Call.Line, Call.Col);
      end
      else if (Pos('Box<', ArgType) = 1) or IsDynamicArrayType(ArgType, ElemType) or IsMapType(ArgType, KeyType, ValType) then
      begin
        // Safe management for Box<T>, dynamic array, and map
      end
      else
        Error('E0308', Format('"%s" expects Box<T>, dynamic array, map, or raw pointer, got "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      Exit('Void');
    end;

    // Phase 53: Low-level OS Sync Intrinsics & Generic Channels
    if Call.Callee = '__SyncAtomicNew' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "__SyncAtomicNew" expects 1 argument (initial: Int32)', Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('"__SyncAtomicNew" expects Int32, got "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Pointer');
    end;
    if Call.Callee = '__SyncAtomicLoad' then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "__SyncAtomicLoad" expects 1 argument (handle: Pointer)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if ArgType <> 'Pointer' then
        Error('E0308', Format('"__SyncAtomicLoad" expects Pointer, got "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Int32');
    end;
    if (Call.Callee = '__SyncAtomicStore') or (Call.Callee = '__SyncAtomicAdd') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', Format('Function "%s" expects 2 arguments (handle: Pointer, val: Int32)', [Call.Callee]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if ArgType <> 'Pointer' then
        Error('E0308', Format('"%s" first arg must be Pointer, got "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[1]).Expr);
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('"%s" second arg must be Int32, got "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      if Call.Callee = '__SyncAtomicAdd' then Exit('Int32') else Exit('Void');
    end;
    if Call.Callee = '__SyncAtomicCas' then
    begin
      if Call.Args.Count <> 3 then
        Error('E0061', 'Function "__SyncAtomicCas" expects 3 arguments (handle, expected, desired)', Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if ArgType <> 'Pointer' then
        Error('E0308', Format('"__SyncAtomicCas" first arg must be Pointer, got "%s"', [ArgType]), Call.Line, Call.Col);
      for K := 1 to 2 do
      begin
        ArgType := CheckExpr(TASTCallArg(Call.Args[K]).Expr);
        if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
          Error('E0308', Format('"__SyncAtomicCas" argument %d must be Int32, got "%s"', [K + 1, ArgType]), Call.Line, Call.Col);
      end;
      Exit('Bool');
    end;
    if (Call.Callee = '__SyncAtomicFree') or (Call.Callee = '__SyncMutexLock') or
       (Call.Callee = '__SyncMutexTryLock') or (Call.Callee = '__SyncMutexUnlock') or
       (Call.Callee = '__SyncMutexFree') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', Format('Function "%s" expects 1 argument (handle: Pointer)', [Call.Callee]), Call.Line, Call.Col);
      ArgType := ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr));
      if ArgType <> 'Pointer' then
        Error('E0308', Format('"%s" expects Pointer, got "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      if Call.Callee = '__SyncMutexTryLock' then Exit('Bool') else Exit('Void');
    end;
    if Call.Callee = '__SyncMutexNew' then
    begin
      if Call.Args.Count <> 0 then
        Error('E0061', 'Function "__SyncMutexNew" expects 0 arguments', Call.Line, Call.Col);
      Exit('Pointer');
    end;

    if SameText(Call.Callee, 'NewChannel') then
    begin
      if Call.GenericArgs.Count <> 1 then
        Error('E0061', 'Function "NewChannel" requires 1 generic type argument, e.g. NewChannel<Int32>(cap)', Call.Line, Call.Col);
      if Call.Args.Count <> 1 then
        Error('E0061', 'Function "NewChannel" expects 1 argument (capacity: Int32)', Call.Line, Call.Col);
      ChanElem := NormalizeTypeName(Call.GenericArgs[0]);
      if not FSymbols.ResolveType(ChanElem) then
        Error('E0412', Format('Channel element type "%s" not found', [ChanElem]), Call.Line, Call.Col);
      ArgType := CheckExpr(TASTCallArg(Call.Args[0]).Expr);
      if not IsIntegerType(ArgType) and (ArgType <> 'IntLiteral') then
        Error('E0308', Format('"NewChannel" capacity must be integer, got "%s"', [ArgType]), Call.Line, Call.Col);
      Exit('Channel<' + ChanElem + '>');
    end;

    if SameText(Call.Callee, 'Send') or SameText(Call.Callee, 'TrySend') then
    begin
      if Call.Args.Count <> 2 then
        Error('E0061', Format('Function "%s" expects 2 arguments (channel, value)', [Call.Callee]), Call.Line, Call.Col);
      ArgType := NormalizeTypeName(ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr)));
      ChanArgs := TStringList.Create;
      try
        if (not SplitGenericType(ArgType, ChanBase, ChanArgs)) or (ChanBase <> 'Channel') or (ChanArgs.Count <> 1) then
          Error('E0308', Format('"%s" first argument must be Channel<T>, got "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
        ChanElem := NormalizeTypeName(ChanArgs[0]);
      finally
        ChanArgs.Free;
      end;
      Arg := TASTCallArg(Call.Args[1]);
      AnnotateMonadExpr(Arg.Expr, ChanElem);
      ArgType := CheckExpr(Arg.Expr);
      AnnotateMonadExpr(Arg.Expr, ChanElem);
      if not TypesAreCompatible(ChanElem, ArgType) then
        Error('E0308', Format('"%s" value expects "%s", but got "%s"', [Call.Callee, ChanElem, ArgType]), Arg.Line, Arg.Col);
      Exit('Bool');
    end;

    if SameText(Call.Callee, 'Recv') or SameText(Call.Callee, 'TryRecv') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', Format('Function "%s" expects 1 argument (channel)', [Call.Callee]), Call.Line, Call.Col);
      ArgType := NormalizeTypeName(ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr)));
      ChanArgs := TStringList.Create;
      try
        if (not SplitGenericType(ArgType, ChanBase, ChanArgs)) or (ChanBase <> 'Channel') or (ChanArgs.Count <> 1) then
          Error('E0308', Format('"%s" argument must be Channel<T>, got "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
        ChanElem := NormalizeTypeName(ChanArgs[0]);
      finally
        ChanArgs.Free;
      end;
      Call.ResolvedMonadType := 'Option<' + ChanElem + '>';
      Exit(Call.ResolvedMonadType);
    end;

    if SameText(Call.Callee, 'CloseChannel') or SameText(Call.Callee, 'DestroyChannel') or
       SameText(Call.Callee, 'ChannelLen') or SameText(Call.Callee, 'IsChannelEmpty') or
       SameText(Call.Callee, 'IsChannelFull') or SameText(Call.Callee, 'IsChannelClosed') then
    begin
      if Call.Args.Count <> 1 then
        Error('E0061', Format('Function "%s" expects 1 argument (channel)', [Call.Callee]), Call.Line, Call.Col);
      ArgType := NormalizeTypeName(ResolveAliasType(CheckExpr(TASTCallArg(Call.Args[0]).Expr)));
      ChanArgs := TStringList.Create;
      try
        if (not SplitGenericType(ArgType, ChanBase, ChanArgs)) or (ChanBase <> 'Channel') or (ChanArgs.Count <> 1) then
          Error('E0308', Format('"%s" argument must be Channel<T>, got "%s"', [Call.Callee, ArgType]), Call.Line, Call.Col);
      finally
        ChanArgs.Free;
      end;
      if SameText(Call.Callee, 'CloseChannel') or SameText(Call.Callee, 'DestroyChannel') then
        Exit('Void')
      else if SameText(Call.Callee, 'ChannelLen') then
        Exit('Int32')
      else
        Exit('Bool');
    end;
    end;

    if Assigned(Sym.Node) and (Sym.Node is TASTFunction) then
    begin
      FuncNode := TASTFunction(Sym.Node);
      if FuncNode.IsVariadic then
      begin
        if Call.Args.Count < FuncNode.Params.Count then
          Error('E0061', Format('Variadic function "%s" expects at least %d argument(s), but got %d',
            [FuncNode.Name, FuncNode.Params.Count, Call.Args.Count]), Call.Line, Call.Col);
      end
      else if Call.Args.Count <> FuncNode.Params.Count then
        Error('E0061', Format('Function "%s" expects %d arguments, but got %d',
          [FuncNode.Name, FuncNode.Params.Count, Call.Args.Count]), Call.Line, Call.Col);

      for I := 0 to Call.Args.Count - 1 do
      begin
        Arg := TASTCallArg(Call.Args[I]);
        if I < FuncNode.Params.Count then
        begin
          ExpectedType := NormalizeTypeName(TASTParam(FuncNode.Params[I]).TypeName);
          AnnotateMonadExpr(Arg.Expr, ExpectedType);
          ArgType := CheckExpr(Arg.Expr);
          AnnotateMonadExpr(Arg.Expr, ExpectedType);
          if (TASTParam(FuncNode.Params[I]).Ownership in [owMutBorrow, owOut]) or
             (Arg.Ownership in [owMutBorrow, owOut]) then
          begin
            if FindBitfieldMember(Arg.Expr, T1, T2, G) then
              Error('E0967', Format('Cannot pass packed bitfield "%s.%s" by "mut borrow" or "out" reference',
                [T1, T2]), Arg.Line, Arg.Col);
          end;
          if (TASTParam(FuncNode.Params[I]).Ownership in [owMutBorrow, owOut]) and
             (Arg.Expr is TASTIdentifierExpr) then
          begin
            MutSym := FSymbols.Resolve(TASTIdentifierExpr(Arg.Expr).Name);
            if Assigned(MutSym) and (MutSym.Kind = skVariable) and (not MutSym.IsMutable) then
              Error('E0384', Format('Cannot pass immutable variable "%s" to "mut borrow"/"out" parameter %d of "%s"',
                [MutSym.Name, I + 1, FuncNode.Name]), Arg.Line, Arg.Col);
            InvalidateVarInterval(TASTIdentifierExpr(Arg.Expr).Name);
          end;
          if not TypesAreCompatible(ExpectedType, ArgType) then
            Error('E0308', Format('Argument %d of function "%s" expects "%s", but got "%s"%s',
              [I + 1, FuncNode.Name, ExpectedType, ArgType, DistinctHintSuffix(ExpectedType, ArgType)]), Arg.Line, Arg.Col);
          if (FuncNode.GenericParams.Count = 0) and (FuncNode.GenericParam = '') then
            CheckSubrangeBounds(ExpectedType, Arg.Expr, Arg.Line, Arg.Col);
        end
        else
        begin
          ArgType := CheckExpr(Arg.Expr);
          if FFreestanding then
            CheckFreestandingType(ArgType, Arg.Line, Arg.Col);
        end;
      end;
      if (FuncNode.GenericParams.Count = 0) and (FuncNode.GenericParam = '') and (FuncNode.Requires.Count > 0) then
      begin
        // Build static argument bindings for compile-time precondition verification
        SetLength(ReqBindings, FuncNode.Params.Count);
        SetLength(EmptyBindings, 0);
        for I := 0 to FuncNode.Params.Count - 1 do
        begin
          ReqBindings[I].Name := TASTParam(FuncNode.Params[I]).Name;
          ReqBindings[I].IsKnown := False;
          ReqBindings[I].IsBool := False;
          ReqBindings[I].IntVal := 0;
          ReqBindings[I].BoolVal := False;
          ReqBindings[I].HasInterval := False;
          ReqBindings[I].MinVal := 0;
          ReqBindings[I].MaxVal := 0;
          if I < Call.Args.Count then
          begin
            Arg := TASTCallArg(Call.Args[I]);
            if TryEvalConstInt(Arg.Expr, ConstIntVal, EmptyBindings) then
            begin
              ReqBindings[I].IsKnown := True;
              ReqBindings[I].IsBool := False;
              ReqBindings[I].IntVal := ConstIntVal;
              ReqBindings[I].HasInterval := True;
              ReqBindings[I].MinVal := ConstIntVal;
              ReqBindings[I].MaxVal := ConstIntVal;
            end
            else if TryEvalConstBool(Arg.Expr, ConstBoolVal, EmptyBindings) then
            begin
              ReqBindings[I].IsKnown := True;
              ReqBindings[I].IsBool := True;
              ReqBindings[I].BoolVal := ConstBoolVal;
            end
            else if TryEvalIntInterval(Arg.Expr, ArgIv, EmptyBindings) and ArgIv.HasBounds then
            begin
              ReqBindings[I].HasInterval := True;
              ReqBindings[I].MinVal := ArgIv.MinVal;
              ReqBindings[I].MaxVal := ArgIv.MaxVal;
            end;
          end;
        end;
        for I := 0 to FuncNode.Requires.Count - 1 do
        begin
          if TryEvalConstBool(TASTExpr(FuncNode.Requires[I]), ConstBoolVal, ReqBindings) and (not ConstBoolVal) then
            Error('E0133', Format('Compile-time contract violation: call to "%s" violates "require" precondition',
              [FuncNode.Name]), Call.Line, Call.Col);
        end;
      end;
      if FuncNode.IsAsync then
        Exit('Task<' + NormalizeTypeName(FuncNode.ReturnType) + '>');
    end;
    Exit(NormalizeTypeName(Sym.TypeName));
  end;

  Error('E0618', Format('"%s" is neither a function nor a constructor', [Call.Callee]), Call.Line, Call.Col);
  Result := 'Unknown';
end;

function TDelSafeTypeChecker.CheckTupleLiteral(Tup: TASTTupleLiteralExpr): string;
var
  I: Integer;
  ET, ExistingType: string;
  ElemTypes: TStringList;
  Sym: TSymbol;
  RecDecl: TASTRecordDecl;
begin
  ExistingType := ResolveAliasType(Tup.ResolvedType);
  ElemTypes := TStringList.Create;
  try
    for I := 0 to Tup.Elements.Count - 1 do
    begin
      ET := NormalizeTypeName(CheckExpr(TASTExpr(Tup.Elements[I])));
      if ET = 'IntLiteral' then ET := 'Int32'
      else if ET = 'FloatLiteral' then ET := 'Float64';
      ElemTypes.Add(ET);
    end;

    if (ExistingType <> '') and Assigned(FSymbols) then
    begin
      Sym := FSymbols.ResolveTypeSymbol(ExistingType);
      if Assigned(Sym) and (Sym.Node is TASTRecordDecl) and (Pos('Tuple', TASTRecordDecl(Sym.Node).Name) = 1) and
         (TASTRecordDecl(Sym.Node).Fields.Count = Tup.Elements.Count) then
      begin
        RecDecl := TASTRecordDecl(Sym.Node);
        Result := RecDecl.Name;
        for I := 0 to RecDecl.Fields.Count - 1 do
          if not TypesAreCompatible(TASTRecordField(RecDecl.Fields[I]).TypeName, ElemTypes[I]) then
          begin
            Result := '';
            Break;
          end;
        if Result <> '' then
        begin
          Tup.ResolvedType := Result;
          Exit;
        end;
      end;
    end;

    Result := EnsureTupleRecord(ElemTypes, Tup.Line, Tup.Col);
    Tup.ResolvedType := Result;
  finally
    ElemTypes.Free;
  end;
end;

procedure TDelSafeTypeChecker.CollectLambdaCaptures(Lambda: TASTLambdaExpr; OuterScope: TScope);
var
  Bound: TStringList;

  procedure AddBound(const S: string);
  begin
    if (S <> '') and (S <> '_') and (Bound.IndexOf(S) < 0) then
      Bound.Add(S);
  end;

  procedure TryCapture(const IdName: string);
  var
    Sym: TSymbol;
    CType: string;
  begin
    if (IdName = '') or SameText(IdName, 'None') or SameText(IdName, 'result') or
       (Bound.IndexOf(IdName) >= 0) then
      Exit;
    if not Assigned(OuterScope) then Exit;
    Sym := OuterScope.Resolve(IdName);
    if Assigned(Sym) and (Sym.Kind = skVariable) then
    begin
      if Assigned(FSymbols) and Assigned(FSymbols.GlobalScope.ResolveLocal(Sym.Name)) then
        Exit; // module variable is globally visible
      if Lambda.CaptureNames.IndexOf(Sym.Name) < 0 then
      begin
        CType := NormalizeTypeName(Sym.TypeName);
        Lambda.CaptureNames.Add(Sym.Name);
        Lambda.CaptureTypes.Add(CType);
      end;
    end;
  end;

  procedure WalkExpr(E: TASTExpr);
  var
    I, K: Integer;
    C: TASTCallExpr;
    ME: TASTMatchExpr;
    CaseN: TASTMatchCase;
    NestedL: TASTLambdaExpr;
  begin
    if not Assigned(E) then Exit;
    if E is TASTIdentifierExpr then
      TryCapture(TASTIdentifierExpr(E).Name)
    else if E is TASTMemberAccessExpr then
      WalkExpr(TASTMemberAccessExpr(E).Target)
    else if E is TASTBinaryExpr then
    begin
      WalkExpr(TASTBinaryExpr(E).Left);
      WalkExpr(TASTBinaryExpr(E).Right);
    end
    else if E is TASTUnaryExpr then
      WalkExpr(TASTUnaryExpr(E).Expr)
    else if E is TASTCastExpr then
      WalkExpr(TASTCastExpr(E).Expr)
    else if E is TASTAwaitExpr then
      WalkExpr(TASTAwaitExpr(E).Expr)
    else if E is TASTSpawnExpr then
      WalkExpr(TASTSpawnExpr(E).CallExpr)
    else if E is TASTCallExpr then
    begin
      C := TASTCallExpr(E);
      if Assigned(C.CalleeExpr) then
        WalkExpr(C.CalleeExpr)
      else if C.IsIndirectCall and (C.Callee <> '') then
        TryCapture(C.Callee);
      for I := 0 to C.Args.Count - 1 do
        WalkExpr(TASTCallArg(C.Args[I]).Expr);
    end
    else if E is TASTIndexExpr then
    begin
      WalkExpr(TASTIndexExpr(E).Target);
      for I := 0 to TASTIndexExpr(E).Indices.Count - 1 do
        WalkExpr(TASTExpr(TASTIndexExpr(E).Indices[I]));
    end
    else if E is TASTSetLiteralExpr then
      for I := 0 to TASTSetLiteralExpr(E).Elements.Count - 1 do
        WalkExpr(TASTExpr(TASTSetLiteralExpr(E).Elements[I]))
    else if E is TASTMapLiteralExpr then
      for I := 0 to TASTMapLiteralExpr(E).Keys.Count - 1 do
      begin
        WalkExpr(TASTExpr(TASTMapLiteralExpr(E).Keys[I]));
        WalkExpr(TASTExpr(TASTMapLiteralExpr(E).Values[I]));
      end
    else if E is TASTTupleLiteralExpr then
      for I := 0 to TASTTupleLiteralExpr(E).Elements.Count - 1 do
        WalkExpr(TASTExpr(TASTTupleLiteralExpr(E).Elements[I]))
    else if E is TASTRecordWithExpr then
    begin
      WalkExpr(TASTRecordWithExpr(E).BaseExpr);
      for I := 0 to TASTRecordWithExpr(E).FieldExprs.Count - 1 do
        WalkExpr(TASTExpr(TASTRecordWithExpr(E).FieldExprs[I]));
    end
    else if E is TASTIfExpr then
    begin
      WalkExpr(TASTIfExpr(E).Condition);
      WalkExpr(TASTIfExpr(E).ThenExpr);
      WalkExpr(TASTIfExpr(E).ElseExpr);
    end
    else if E is TASTMatchExpr then
    begin
      ME := TASTMatchExpr(E);
      WalkExpr(ME.Expr);
      for I := 0 to ME.Cases.Count - 1 do
      begin
        CaseN := TASTMatchCase(ME.Cases[I]);
        if Assigned(CaseN.Pattern.Bindings) then
          for K := 0 to CaseN.Pattern.Bindings.Count - 1 do
            AddBound(CaseN.Pattern.Bindings[K]);
        if CaseN.Pattern.SubPattern <> '' then
          AddBound(CaseN.Pattern.SubPattern);
        WalkExpr(CaseN.Guard);
        WalkExpr(CaseN.ValueExpr);
      end;
    end
    else if E is TASTLambdaExpr then
    begin
      NestedL := TASTLambdaExpr(E);
      for I := 0 to NestedL.CaptureNames.Count - 1 do
        TryCapture(NestedL.CaptureNames[I]);
    end;
  end;

  procedure WalkStmts(Stmts: TASTNodeList);
  var
    I, J, K: Integer;
    S: TASTStmt;
    VD: TASTVarDecl;
    MS: TASTMatchStmt;
    CN: TASTMatchCase;
  begin
    if not Assigned(Stmts) then Exit;
    for I := 0 to Stmts.Count - 1 do
    begin
      S := TASTStmt(Stmts[I]);
      if S is TASTVarDeclStmt then
      begin
        for J := 0 to TASTVarDeclStmt(S).Decls.Count - 1 do
        begin
          VD := TASTVarDecl(TASTVarDeclStmt(S).Decls[J]);
          WalkExpr(VD.InitialExpr);
          AddBound(VD.Name);
        end;
      end
      else if S is TASTAssignStmt then
      begin
        WalkExpr(TASTAssignStmt(S).Target);
        WalkExpr(TASTAssignStmt(S).Expr);
      end
      else if S is TASTCallStmt then
        WalkExpr(TASTCallStmt(S).CallExpr)
      else if S is TASTReturnStmt then
        WalkExpr(TASTReturnStmt(S).Expr)
      else if S is TASTIfStmt then
      begin
        WalkExpr(TASTIfStmt(S).Condition);
        WalkStmts(TASTIfStmt(S).ThenBranch);
        WalkStmts(TASTIfStmt(S).ElseBranch);
      end
      else if S is TASTWhileStmt then
      begin
        WalkExpr(TASTWhileStmt(S).Condition);
        WalkStmts(TASTWhileStmt(S).Body);
      end
      else if S is TASTForStmt then
      begin
        WalkExpr(TASTForStmt(S).StartExpr);
        WalkExpr(TASTForStmt(S).EndExpr);
        WalkExpr(TASTForStmt(S).CollectionExpr);
        AddBound(TASTForStmt(S).VarName);
        if TASTForStmt(S).ValVarName <> '' then
          AddBound(TASTForStmt(S).ValVarName);
        WalkStmts(TASTForStmt(S).Body);
      end
      else if S is TASTRepeatStmt then
      begin
        WalkStmts(TASTRepeatStmt(S).Body);
        WalkExpr(TASTRepeatStmt(S).Condition);
      end
      else if S is TASTMatchStmt then
      begin
        MS := TASTMatchStmt(S);
        WalkExpr(MS.Expr);
        for J := 0 to MS.Cases.Count - 1 do
        begin
          CN := TASTMatchCase(MS.Cases[J]);
          if Assigned(CN.Pattern.Bindings) then
            for K := 0 to CN.Pattern.Bindings.Count - 1 do
              AddBound(CN.Pattern.Bindings[K]);
          if CN.Pattern.SubPattern <> '' then
            AddBound(CN.Pattern.SubPattern);
          WalkExpr(CN.Guard);
          WalkStmts(CN.Body);
        end;
      end
      else if S is TASTUnsafeStmt then
        WalkStmts(TASTUnsafeStmt(S).Body)
      else if S is TASTTryStmt then
      begin
        WalkStmts(TASTTryStmt(S).TryBody);
        WalkStmts(TASTTryStmt(S).ExceptBody);
      end
      else if S is TASTRaiseStmt then
        WalkExpr(TASTRaiseStmt(S).Expr)
      else if S is TASTDeferStmt then
      begin
        if TASTDeferStmt(S).Stmt is TASTCallStmt then
          WalkExpr(TASTCallStmt(TASTDeferStmt(S).Stmt).CallExpr);
      end;
    end;
  end;

var
  I: Integer;
begin
  Lambda.CaptureNames.Clear;
  Lambda.CaptureTypes.Clear;
  Bound := TStringList.Create;
  Bound.CaseSensitive := False;
  try
    for I := 0 to Lambda.Params.Count - 1 do
      AddBound(TASTParam(Lambda.Params[I]).Name);
    if Assigned(Lambda.BodyExpr) then
      WalkExpr(Lambda.BodyExpr)
    else
      WalkStmts(Lambda.BodyStmts);
  finally
    Bound.Free;
  end;
end;

function TDelSafeTypeChecker.CheckLambda(Lambda: TASTLambdaExpr): string;
var
  OuterScope: TScope;
  SavedCurFunc, TempFunc: TASTFunction;
  I: Integer;
  Param: TASTParam;
  BodyT, PList, DeclRetT: string;
begin
  OuterScope := FSymbols.CurrentScope;
  SavedCurFunc := FCurrentFunction;
  FSymbols.EnterScope;
  TempFunc := nil;
  try
    for I := 0 to Lambda.Params.Count - 1 do
    begin
      Param := TASTParam(Lambda.Params[I]);
      if Param.TypeName = '' then
        Error('E0282', Format('Cannot infer type for lambda parameter "%s"; add explicit type annotation', [Param.Name]), Param.Line, Param.Col);
      Param.TypeName := NormalizeTypeName(Param.TypeName);
      if not FSymbols.ResolveType(Param.TypeName) then
        Error('E0412', Format('Type "%s" of lambda parameter "%s" not found', [Param.TypeName, Param.Name]), Param.Line, Param.Col);
      FSymbols.Define(TSymbol.Create(Param.Name, skVariable, Param.TypeName, Param.Line, Param.Col, Param.Ownership in [owMutBorrow, owOut], Param.Ownership));
    end;

    DeclRetT := '';
    if Lambda.ReturnType <> '' then
      DeclRetT := NormalizeTypeName(Lambda.ReturnType);

    if Assigned(Lambda.BodyExpr) then
    begin
      if DeclRetT <> '' then
        AnnotateMonadExpr(Lambda.BodyExpr, DeclRetT);
      BodyT := NormalizeTypeName(CheckExpr(Lambda.BodyExpr));
      if BodyT = 'IntLiteral' then BodyT := 'Int32'
      else if BodyT = 'FloatLiteral' then BodyT := 'Float64';
      if DeclRetT = '' then
        Lambda.ReturnType := BodyT
      else
      begin
        if not TypesAreCompatible(DeclRetT, BodyT) then
          Error('E0308', Format('Lambda return type expects "%s", but body returned "%s"', [DeclRetT, BodyT]), Lambda.Line, Lambda.Col);
        Lambda.ReturnType := DeclRetT;
      end;
    end
    else
    begin
      TempFunc := TASTFunction.Create(Lambda.Line, Lambda.Col, '__lambda', DeclRetT);
      TempFunc.IsProcedure := SameText(DeclRetT, 'Void');
      FCurrentFunction := TempFunc;
      for I := 0 to Lambda.BodyStmts.Count - 1 do
        CheckStmt(TASTStmt(Lambda.BodyStmts[I]));
      if TempFunc.ReturnType = '' then
        Lambda.ReturnType := 'Void'
      else
      begin
        Lambda.ReturnType := NormalizeTypeName(TempFunc.ReturnType);
        if (not TempFunc.IsProcedure) and (not StmtListAlwaysReturns(Lambda.BodyStmts)) then
          Error('E0308', Format('Not all code paths in lambda return a value of type "%s"', [Lambda.ReturnType]), Lambda.Line, Lambda.Col);
      end;
    end;
  finally
    FCurrentFunction := SavedCurFunc;
    TempFunc.Free;
    FSymbols.LeaveScope;
  end;

  CollectLambdaCaptures(Lambda, OuterScope);
  if FFreestanding and (Lambda.CaptureNames.Count > 0) then
    Error('E0950', 'Capturing closures require heap/runtime allocation and are forbidden in --freestanding mode', Lambda.Line, Lambda.Col);
  if Lambda.LambdaId = 0 then
  begin
    Inc(FLambdaCounter);
    Lambda.LambdaId := FLambdaCounter;
  end;

  PList := '';
  for I := 0 to Lambda.Params.Count - 1 do
  begin
    if I > 0 then PList := PList + ', ';
    PList := PList + TASTParam(Lambda.Params[I]).TypeName;
  end;
  Lambda.ResolvedFnType := 'fn(' + PList + ') -> ' + Lambda.ReturnType;
  Result := Lambda.ResolvedFnType;
end;

function TDelSafeTypeChecker.CheckRecordWith(RW: TASTRecordWithExpr): string;
var
  BaseT, ValT: string;
  Sym: TSymbol;
  RecDecl: TASTRecordDecl;
  SeenFields: TStringList;
  I, J: Integer;
  Field: TASTRecordField;
  Found: Boolean;
  FieldExpr: TASTExpr;
begin
  BaseT := NormalizeTypeName(ResolveAliasType(CheckExpr(RW.BaseExpr)));
  Sym := FSymbols.ResolveTypeSymbol(BaseT);
  if (not Assigned(Sym)) or (Sym.Kind <> skType) or (not Assigned(Sym.Node)) or
     (not (Sym.Node is TASTRecordDecl)) or TASTRecordDecl(Sym.Node).IsUnion then
  begin
    Error('E0308', Format('Record copy-update "with (...)" requires a record expression, got: "%s"', [BaseT]), RW.Line, RW.Col);
    Exit('Unknown');
  end;

  RecDecl := TASTRecordDecl(Sym.Node);
  SeenFields := TStringList.Create;
  try
    for I := 0 to RW.FieldNames.Count - 1 do
    begin
      if SeenFields.IndexOf(LowerCase(RW.FieldNames[I])) >= 0 then
        Error('E0061', Format('Duplicate field "%s" in record copy-update "%s with (...)"', [RW.FieldNames[I], RecDecl.Name]), RW.Line, RW.Col);
      SeenFields.Add(LowerCase(RW.FieldNames[I]));

      Found := False;
      Field := nil;
      for J := 0 to RecDecl.Fields.Count - 1 do
      begin
        if SameText(TASTRecordField(RecDecl.Fields[J]).Name, RW.FieldNames[I]) then
        begin
          Field := TASTRecordField(RecDecl.Fields[J]);
          Found := True;
          Break;
        end;
      end;
      if not Found then
        Error('E0609', Format('Record "%s" has no field named "%s"', [RecDecl.Name, RW.FieldNames[I]]), RW.Line, RW.Col);

      RW.FieldNames[I] := Field.Name;
      CheckVisibility(Field.IsPublic, RecDecl.SourceModule, RecDecl.Name + '.' + Field.Name, RW.Line, RW.Col);

      FieldExpr := TASTExpr(RW.FieldExprs[I]);
      AnnotateMonadExpr(FieldExpr, Field.TypeName);
      ValT := CheckExpr(FieldExpr);
      AnnotateMonadExpr(FieldExpr, Field.TypeName);
      if not TypesAreCompatible(Field.TypeName, ValT) then
        Error('E0308', Format('Field "%s.%s" expects "%s", got "%s"%s',
          [RecDecl.Name, Field.Name, Field.TypeName, ValT, DistinctHintSuffix(Field.TypeName, ValT)]), FieldExpr.Line, FieldExpr.Col);
      if (not Assigned(FCurrentFunction)) or ((FCurrentFunction.GenericParams.Count = 0) and (FCurrentFunction.GenericParam = '')) then
        CheckSubrangeBounds(Field.TypeName, FieldExpr, FieldExpr.Line, FieldExpr.Col);
      if Field.BitWidth > 0 then
        CheckBitfieldConstBounds(RecDecl.Name, Field.Name, Field.BitWidth, FieldExpr, FieldExpr.Line, FieldExpr.Col);
    end;
  finally
    SeenFields.Free;
  end;

  RW.ResolvedType := RecDecl.Name;
  Result := RecDecl.Name;
end;

function TDelSafeTypeChecker.CheckExpr(Expr: TASTExpr): string;
var
  IfExpr: TASTIfExpr;
  CondT, T1, T2: string;
begin
  if Expr is TASTLiteralExpr then
    Result := CheckLiteral(TASTLiteralExpr(Expr))
  else if Expr is TASTIdentifierExpr then
    Result := CheckIdentifier(TASTIdentifierExpr(Expr))
  else if Expr is TASTMemberAccessExpr then
    Result := CheckMemberAccess(TASTMemberAccessExpr(Expr))
  else if Expr is TASTBinaryExpr then
    Result := CheckBinary(TASTBinaryExpr(Expr))
  else if Expr is TASTUnaryExpr then
    Result := CheckUnary(TASTUnaryExpr(Expr))
  else if Expr is TASTCastExpr then
    Result := CheckCast(TASTCastExpr(Expr))
  else if Expr is TASTAwaitExpr then
    Result := CheckAwait(TASTAwaitExpr(Expr))
  else if Expr is TASTSpawnExpr then
    Result := CheckSpawn(TASTSpawnExpr(Expr))
  else if Expr is TASTCallExpr then
    Result := CheckCall(TASTCallExpr(Expr))
  else if Expr is TASTIndexExpr then
    Result := CheckIndexExpr(TASTIndexExpr(Expr))
  else if Expr is TASTSetLiteralExpr then
    Result := CheckSetLiteral(TASTSetLiteralExpr(Expr))
  else if Expr is TASTMapLiteralExpr then
    Result := CheckMapLiteral(TASTMapLiteralExpr(Expr))
  else if Expr is TASTTupleLiteralExpr then
    Result := CheckTupleLiteral(TASTTupleLiteralExpr(Expr))
  else if Expr is TASTRecordWithExpr then
    Result := CheckRecordWith(TASTRecordWithExpr(Expr))
  else if Expr is TASTLambdaExpr then
    Result := CheckLambda(TASTLambdaExpr(Expr))
  else if Expr is TASTMatchExpr then
    Result := CheckMatchExpr(TASTMatchExpr(Expr))
  else if Expr is TASTIfExpr then
  begin
    IfExpr := TASTIfExpr(Expr);
    CondT := ResolveAliasType(CheckExpr(IfExpr.Condition));
    if CondT <> 'Bool' then
      Error('E0308', Format('Condition of "if..then..else" expression must be Bool, got: "%s"', [CondT]),
        IfExpr.Line, IfExpr.Col);
    T1 := ResolveAliasType(CheckExpr(IfExpr.ThenExpr));
    T2 := ResolveAliasType(CheckExpr(IfExpr.ElseExpr));
    if (not TypesAreCompatible(T1, T2)) and (not TypesAreCompatible(T2, T1)) then
      Error('E0308', Format('Branches of "if..then..else" have incompatible types: "%s" and "%s"', [T1, T2]),
        IfExpr.Line, IfExpr.Col);
    CondT := MergeInferredMonadTypes(T1, T2);
    AnnotateMonadExpr(IfExpr.ThenExpr, CondT);
    AnnotateMonadExpr(IfExpr.ElseExpr, CondT);
    if (T1 = 'NilLiteral') then Result := T2
    else if (T2 = 'NilLiteral') then Result := T1
    else if (T1 = 'Option<GenericNone>') then Result := T2
    else if (T2 = 'Option<GenericNone>') then Result := T1
    else if (Pos('Result<', CondT) = 1) or (Pos('Option<', CondT) = 1) then Result := CondT
    else if (T1 = 'Float64') or (T2 = 'Float64') then Result := 'Float64'
    else if (T1 = 'Float32') or (T2 = 'Float32') then Result := 'Float32'
    else if (T1 = 'FloatLiteral') and (T2 = 'FloatLiteral') then Result := 'FloatLiteral'
    else if T1 = 'FloatLiteral' then Result := T2
    else if T2 = 'FloatLiteral' then Result := T1
    else if (T1 = 'Int64') or (T2 = 'Int64') then Result := 'Int64'
    else if (T1 = 'UInt64') or (T2 = 'UInt64') then Result := 'UInt64'
    else if (T1 = 'USize') or (T2 = 'USize') then Result := 'USize'
    else if (T1 = 'ISize') or (T2 = 'ISize') then Result := 'ISize'
    else if (T1 = 'CULong') or (T2 = 'CULong') then Result := 'CULong'
    else if (T1 = 'CLong') or (T2 = 'CLong') then Result := 'CLong'
    else if (T1 = 'IntLiteral') and (T2 = 'IntLiteral') then Result := 'IntLiteral'
    else if T1 = 'IntLiteral' then Result := T2
    else if T2 = 'IntLiteral' then Result := T1
    else Result := T1;
    IfExpr.ResolvedType := FinalizeResolvedExprType(Result);
    Exit(Result);
  end
  else
    Result := 'Unknown';
end;

function TDelSafeTypeChecker.CheckIndexExpr(Idx: TASTIndexExpr): string;
var
  TargetType, IdxType, ElemType, KeyType, ValType: string;
  I, DimSize, ValInt: Integer;
  Sym: TSymbol;
  ArrDecl: TASTArrayDecl;
  P1: Integer;
begin
  TargetType := ResolveAliasType(CheckExpr(Idx.Target));
  ElemType := 'Int32';

  if TargetType = 'String' then
  begin
    if Idx.Indices.Count <> 1 then
      Error('E0061', Format('String indexing expects exactly 1 index, found %d', [Idx.Indices.Count]), Idx.Line, Idx.Col);
    IdxType := CheckExpr(TASTExpr(Idx.Indices[0]));
    if not IsIntegerType(IdxType) then
      Error('E0308', Format('String index must be integer, found: "%s"', [IdxType]), Idx.Line, Idx.Col);
    Exit('Char');
  end;

  if TargetType = 'CStr' then
  begin
    if Idx.Indices.Count <> 1 then
      Error('E0061', Format('CStr indexing expects exactly 1 index, found %d', [Idx.Indices.Count]), Idx.Line, Idx.Col);
    IdxType := CheckExpr(TASTExpr(Idx.Indices[0]));
    if not IsIntegerType(IdxType) then
      Error('E0308', Format('CStr index must be integer, found: "%s"', [IdxType]), Idx.Line, Idx.Col);
    Exit('Char');
  end;

  if Pos('^', TargetType) = 1 then
  begin
    if FUnsafeDepth <= 0 then
      Error('E0312', 'Raw pointer indexing ("[]") requires an "unsafe ... end unsafe;" block', Idx.Line, Idx.Col);
    if Idx.Indices.Count <> 1 then
      Error('E0061', Format('Pointer indexing expects exactly 1 index, found %d', [Idx.Indices.Count]), Idx.Line, Idx.Col);
    IdxType := CheckExpr(TASTExpr(Idx.Indices[0]));
    if not IsIntegerType(IdxType) then
      Error('E0308', Format('Pointer index must be integer, found: "%s"', [IdxType]), Idx.Line, Idx.Col);
    Exit(Copy(TargetType, 2, Length(TargetType)));
  end;

  if IsSpanType(TargetType, ElemType) then
  begin
    if Idx.Indices.Count <> 1 then
      Error('E0061', Format('Span indexing expects exactly 1 index, found %d', [Idx.Indices.Count]), Idx.Line, Idx.Col);
    IdxType := CheckExpr(TASTExpr(Idx.Indices[0]));
    if not (IsIntegerType(IdxType) or (IdxType = 'IntLiteral')) then
      Error('E0308', Format('Span index must be integer, found: "%s"', [IdxType]), Idx.Line, Idx.Col);
    Exit(ElemType);
  end;

  if IsMapType(TargetType, KeyType, ValType) then
  begin
    if Idx.Indices.Count <> 1 then
      Error('E0061', Format('Map lookup expects exactly 1 key, found %d', [Idx.Indices.Count]), Idx.Line, Idx.Col);
    IdxType := CheckExpr(TASTExpr(Idx.Indices[0]));
    if not TypesAreCompatible(KeyType, IdxType) then
      Error('E0308', Format('Map key expects type "%s", but got "%s"', [KeyType, IdxType]), Idx.Line, Idx.Col);
    Exit(ValType);
  end;

  ArrDecl := nil;
  if (TargetType = 'SetLiteral') and (Idx.Target is TASTSetLiteralExpr) then
    ElemType := InferArrayLiteralElemType(TASTSetLiteralExpr(Idx.Target))
  else
  begin
    Sym := FSymbols.Resolve(TargetType);
    if Assigned(Sym) and (Sym.Kind = skType) and (Sym.Node is TASTArrayDecl) then
      ArrDecl := TASTArrayDecl(Sym.Node);

    if Assigned(ArrDecl) then
      ElemType := ArrDecl.ElemType
    else if Pos('array of ', TargetType) = 1 then
      ElemType := Trim(Copy(TargetType, 10, Length(TargetType)))
    else if Pos('array[', TargetType) = 1 then
    begin
      P1 := Pos('] of ', TargetType);
      if P1 > 0 then
        ElemType := Copy(TargetType, P1 + 5, Length(TargetType))
      else
        ElemType := 'Int32';
    end;
  end;

  for I := 0 to Idx.Indices.Count - 1 do
  begin
    IdxType := CheckExpr(TASTExpr(Idx.Indices[I]));
    if not IsIntegerType(IdxType) and (IdxType <> 'IntLiteral') then
      Error('E0308', Format('Array index must be integer, found: "%s"', [IdxType]), Idx.Line, Idx.Col);

    if Assigned(ArrDecl) and (I < ArrDecl.Dims.Count) then
    begin
      DimSize := StrToIntDef(ArrDecl.Dims[I], 0);
      if (Idx.Indices[I] is TASTLiteralExpr) and (TASTLiteralExpr(Idx.Indices[I]).Kind = lkInt) then
      begin
        ValInt := StrToIntDef(TASTLiteralExpr(Idx.Indices[I]).Value, 0);
        if (ValInt < 0) or ((DimSize > 0) and (ValInt >= DimSize)) then
          Error('E0309', Format('Array index out of bounds: %d (declared size: %d)', [ValInt, DimSize]), Idx.Line, Idx.Col);
      end;
    end;
  end;

  Result := ElemType;
end;

function TDelSafeTypeChecker.CheckSetLiteral(SetLit: TASTSetLiteralExpr): string;
var
  I: Integer;
begin
  for I := 0 to SetLit.Elements.Count - 1 do
    CheckExpr(TASTExpr(SetLit.Elements[I]));
  Result := 'SetLiteral';
end;

function TDelSafeTypeChecker.CheckMapLiteral(MapLit: TASTMapLiteralExpr): string;
var
  I: Integer;
  KeyT, ValT, NextK, NextV: string;
begin
  if MapLit.Keys.Count = 0 then
    Exit('MapLiteral');

  KeyT := ResolveAliasType(CheckExpr(TASTExpr(MapLit.Keys[0])));
  if KeyT = 'IntLiteral' then KeyT := 'Int32'
  else if KeyT = 'FloatLiteral' then KeyT := 'Float64';

  ValT := ResolveAliasType(CheckExpr(TASTExpr(MapLit.Values[0])));
  if ValT = 'IntLiteral' then ValT := 'Int32'
  else if ValT = 'FloatLiteral' then ValT := 'Float64';

  for I := 1 to MapLit.Keys.Count - 1 do
  begin
    NextK := ResolveAliasType(CheckExpr(TASTExpr(MapLit.Keys[I])));
    NextV := ResolveAliasType(CheckExpr(TASTExpr(MapLit.Values[I])));
    if not TypesAreCompatible(KeyT, NextK) then
      Error('E0308', Format('Map literal key %d (%s) is incompatible with type "%s"', [I + 1, NextK, KeyT]), MapLit.Line, MapLit.Col);
    if not TypesAreCompatible(ValT, NextV) then
      Error('E0308', Format('Map literal value %d (%s) is incompatible with type "%s"', [I + 1, NextV, ValT]), MapLit.Line, MapLit.Col);
  end;

  Result := Format('map[%s]%s', [KeyT, ValT]);
end;

procedure TDelSafeTypeChecker.CheckAssign(Assign: TASTAssignStmt);
var
  TargetType, ValueType, ElemType: string;
  Sym: TSymbol;
  IsFixed: Boolean;
  DimN, I: Integer;
  EmptyB: TConstBindingArray;
  RhsIv: TIntInterval;
begin
  if (Assign.Target is TASTIdentifierExpr) and (TASTIdentifierExpr(Assign.Target).Name = '_') then
  begin
    CheckExpr(Assign.Expr);
    Exit;
  end;
  if Assign.Target is TASTMemberAccessExpr then
    FInDirectUnionAssignTarget := True;
  try
    TargetType := NormalizeTypeName(CheckExpr(Assign.Target));
  finally
    FInDirectUnionAssignTarget := False;
  end;
  AnnotateMonadExpr(Assign.Expr, TargetType);
  ValueType := CheckExpr(Assign.Expr);
  AnnotateMonadExpr(Assign.Expr, TargetType);

  if (Assign.Expr is TASTSetLiteralExpr) and (not IsSetType(TargetType)) and IsArrayType(TargetType, ElemType, IsFixed, DimN) then
  begin
    for I := 0 to TASTSetLiteralExpr(Assign.Expr).Elements.Count - 1 do
    begin
      AnnotateMonadExpr(TASTExpr(TASTSetLiteralExpr(Assign.Expr).Elements[I]), ElemType);
      if not TypesAreCompatible(ElemType, CheckExpr(TASTExpr(TASTSetLiteralExpr(Assign.Expr).Elements[I]))) then
        Error('E0308', Format('Array literal element %d is incompatible with "%s"', [I + 1, ElemType]), Assign.Line, Assign.Col);
    end;
  end
  else if not TypesAreCompatible(TargetType, ValueType) then
  begin
    if Assigned(Assign.Expr) and (Assign.Expr.Line > 0) then
      Error('E0308', Format('Cannot assign "%s" to variable of type "%s"%s',
        [ValueType, TargetType, DistinctHintSuffix(TargetType, ValueType)]), Assign.Expr.Line, Assign.Expr.Col)
    else
      Error('E0308', Format('Cannot assign "%s" to variable of type "%s"%s',
        [ValueType, TargetType, DistinctHintSuffix(TargetType, ValueType)]), Assign.Line, Assign.Col);
  end;
  if (not Assigned(FCurrentFunction)) or ((FCurrentFunction.GenericParams.Count = 0) and (FCurrentFunction.GenericParam = '')) then
    CheckSubrangeBounds(TargetType, Assign.Expr, Assign.Line, Assign.Col);

  if Assign.Target is TASTIdentifierExpr then
  begin
    Sym := FSymbols.Resolve(TASTIdentifierExpr(Assign.Target).Name);
    if Assigned(Sym) then
    begin
      if Sym.Kind = skConstant then
        Error('E0384', Format('Cannot assign a value to constant: "%s"', [Sym.Name]), Assign.Line, Assign.Col)
      else if not Sym.IsMutable then
        Error('E0384', Format('Cannot mutate immutable variable (declared with "let"): "%s"', [Sym.Name]), Assign.Line, Assign.Col);
      SetLength(EmptyB, 0);
      if IsIntegerType(TargetType) and TryEvalIntInterval(Assign.Expr, RhsIv, EmptyB) and RhsIv.HasBounds then
        SetVarInterval(Sym.Name, RhsIv)
      else
        InvalidateVarInterval(Sym.Name);
    end;
  end
  else if Assign.Target is TASTIndexExpr then
  begin
    ElemType := NormalizeTypeName(ResolveAliasType(CheckExpr(TASTIndexExpr(Assign.Target).Target)));
    if ElemType = 'CStr' then
      Error('E0384', 'Cannot mutate read-only CStr element', Assign.Line, Assign.Col)
    else if IsReadOnlySpanType(ElemType, TargetType) then
      Error('E0384', Format('Cannot mutate element of immutable "%s"', [ElemType]), Assign.Line, Assign.Col);
  end
  else if Assign.Target is TASTMemberAccessExpr then
  begin
    if IsSpanType(NormalizeTypeName(ResolveAliasType(CheckExpr(TASTMemberAccessExpr(Assign.Target).Target))), ElemType) then
      Error('E0308', Format('Span fields "ptr" and "len" are read-only (cannot assign to "%s")', [TASTMemberAccessExpr(Assign.Target).Member]), Assign.Line, Assign.Col);
    if FindBitfieldMember(Assign.Target, TargetType, ValueType, DimN) then
      CheckBitfieldConstBounds(TargetType, ValueType, DimN, Assign.Expr, Assign.Line, Assign.Col);
  end;
end;

procedure TDelSafeTypeChecker.CheckIf(IfStmt: TASTIfStmt);
var
  CondType: string;
  I: Integer;
  SavedIv: TVarIntervalArray;
begin
  CondType := CheckExpr(IfStmt.Condition);
  if CondType <> 'Bool' then
    Error('E0308', Format('Condition of "if" statement must be Bool, found: "%s"', [CondType]), IfStmt.Line, IfStmt.Col);

  SavedIv := CaptureVarIntervals;
  FSymbols.EnterScope;
  try
    ApplyConditionNarrowing(IfStmt.Condition, False);
    for I := 0 to IfStmt.ThenBranch.Count - 1 do
      CheckStmt(TASTStmt(IfStmt.ThenBranch[I]));
  finally
    FSymbols.LeaveScope;
  end;

  RestoreVarIntervals(SavedIv);
  FSymbols.EnterScope;
  try
    ApplyConditionNarrowing(IfStmt.Condition, True);
    for I := 0 to IfStmt.ElseBranch.Count - 1 do
      CheckStmt(TASTStmt(IfStmt.ElseBranch[I]));
  finally
    FSymbols.LeaveScope;
    RestoreVarIntervals(SavedIv);
    ClearMutatedIntervalsInStmts(IfStmt.ThenBranch);
    ClearMutatedIntervalsInStmts(IfStmt.ElseBranch);
  end;
end;

procedure TDelSafeTypeChecker.CheckWhile(WhileStmt: TASTWhileStmt);
var
  CondType: string;
  I: Integer;
  SavedIv: TVarIntervalArray;
begin
  CondType := CheckExpr(WhileStmt.Condition);
  if CondType <> 'Bool' then
    Error('E0308', Format('Condition of "while" loop must be Bool, found: "%s"', [CondType]), WhileStmt.Line, WhileStmt.Col);

  SavedIv := CaptureVarIntervals;
  Inc(FLoopDepth);
  FSymbols.EnterScope;
  try
    ClearMutatedIntervalsInStmts(WhileStmt.Body);
    for I := 0 to WhileStmt.Body.Count - 1 do
      CheckStmt(TASTStmt(WhileStmt.Body[I]));
  finally
    FSymbols.LeaveScope;
    Dec(FLoopDepth);
    RestoreVarIntervals(SavedIv);
    ClearMutatedIntervalsInStmts(WhileStmt.Body);
  end;
end;

procedure TDelSafeTypeChecker.CheckFor(ForStmt: TASTForStmt);
var
  VarSym, ValSym, ColSym: TSymbol;
  StartType, EndType, ColType, ElemType, KeyType, ValType: string;
  ArrDecl: TASTArrayDecl;
  P1, I: Integer;
  SavedIv: TVarIntervalArray;
  EmptyB: TConstBindingArray;
  LowIv, HighIv, LoopIv: TIntInterval;
begin
  SavedIv := CaptureVarIntervals;
  try
  if Assigned(ForStmt.CollectionExpr) then
  begin
    ColType := ResolveAliasType(CheckExpr(ForStmt.CollectionExpr));
    if IsMapType(ColType, KeyType, ValType) then
    begin
      VarSym := FSymbols.Resolve(ForStmt.VarName);
      if not Assigned(VarSym) then
        FSymbols.Define(TSymbol.Create(ForStmt.VarName, skVariable, KeyType, ForStmt.Line, ForStmt.Col, True))
      else if not TypesAreCompatible(VarSym.TypeName, KeyType) then
        Error('E0308', Format('Key variable "%s" in "for..in" loop has type "%s", incompatible with "%s"',
          [ForStmt.VarName, VarSym.TypeName, KeyType]), ForStmt.Line, ForStmt.Col);

      if ForStmt.ValVarName <> '' then
      begin
        ValSym := FSymbols.Resolve(ForStmt.ValVarName);
        if not Assigned(ValSym) then
          FSymbols.Define(TSymbol.Create(ForStmt.ValVarName, skVariable, ValType, ForStmt.Line, ForStmt.Col, True))
        else if not TypesAreCompatible(ValSym.TypeName, ValType) then
          Error('E0308', Format('Value variable "%s" in "for..in" loop has type "%s", incompatible with "%s"',
            [ForStmt.ValVarName, ValSym.TypeName, ValType]), ForStmt.Line, ForStmt.Col);
      end;
    end
    else
    begin
      if ForStmt.ValVarName <> '' then
        Error('E0308', Format('Key-value iteration ("for k, v in ...") is only supported on maps, got: "%s"', [ColType]), ForStmt.Line, ForStmt.Col);

      ElemType := '';
      if IsDynamicArrayType(ColType, ElemType) then
      begin
        // ElemType populated
      end
      else if IsSpanType(ColType, ElemType) then
      begin
        // ElemType populated
      end
      else if ColType = 'String' then
        ElemType := 'Char'
      else if Pos('array[', ColType) = 1 then
      begin
        P1 := Pos('] of ', ColType);
        if P1 > 0 then
          ElemType := Trim(Copy(ColType, P1 + 5, Length(ColType)));
      end
      else
      begin
        ColSym := FSymbols.Resolve(ColType);
        if Assigned(ColSym) and (ColSym.Kind = skType) and (ColSym.Node is TASTArrayDecl) then
        begin
          ArrDecl := TASTArrayDecl(ColSym.Node);
          ElemType := ArrDecl.ElemType;
        end;
      end;

      if ElemType = '' then
        Error('E0308', Format('Type "%s" is not iterable in a "for..in" loop', [ColType]), ForStmt.Line, ForStmt.Col);

      ForStmt.ResolvedCollType := ColType;
      ForStmt.ResolvedElemType := NormalizeTypeName(ElemType);

      VarSym := FSymbols.Resolve(ForStmt.VarName);
      if not Assigned(VarSym) then
        FSymbols.Define(TSymbol.Create(ForStmt.VarName, skVariable, ElemType, ForStmt.Line, ForStmt.Col, True))
      else if not TypesAreCompatible(VarSym.TypeName, ElemType) then
        Error('E0308', Format('Loop variable "%s" in "for..in" has type "%s", incompatible with "%s"',
          [ForStmt.VarName, VarSym.TypeName, ElemType]), ForStmt.Line, ForStmt.Col);
    end;
  end
  else
  begin
    VarSym := FSymbols.Resolve(ForStmt.VarName);
    if not Assigned(VarSym) then
    begin
      FSymbols.Define(TSymbol.Create(ForStmt.VarName, skVariable, 'Int32', ForStmt.Line, ForStmt.Col, True));
    end;

    StartType := CheckExpr(ForStmt.StartExpr);
    EndType := CheckExpr(ForStmt.EndExpr);

    if not IsIntegerType(StartType) and (StartType <> 'IntLiteral') then
      Error('E0308', Format('Start bound of "for" loop must be integer, found: "%s"', [StartType]), ForStmt.Line, ForStmt.Col);

    if not IsIntegerType(EndType) and (EndType <> 'IntLiteral') then
      Error('E0308', Format('End bound of "for" loop must be integer, found: "%s"', [EndType]), ForStmt.Line, ForStmt.Col);

    SetLength(EmptyB, 0);
    if TryEvalIntInterval(ForStmt.StartExpr, LowIv, EmptyB) and LowIv.HasBounds and
       TryEvalIntInterval(ForStmt.EndExpr, HighIv, EmptyB) and HighIv.HasBounds and
       (LowIv.MinVal <= HighIv.MaxVal) then
    begin
      LoopIv.HasBounds := True;
      LoopIv.MinVal := LowIv.MinVal;
      LoopIv.MaxVal := HighIv.MaxVal;
      SetVarInterval(ForStmt.VarName, LoopIv);
    end;
  end;

  ClearMutatedIntervalsInStmts(ForStmt.Body);
  Inc(FLoopDepth);
  try
    for I := 0 to ForStmt.Body.Count - 1 do
      CheckStmt(TASTStmt(ForStmt.Body[I]));
  finally
    Dec(FLoopDepth);
    RestoreVarIntervals(SavedIv);
    ClearMutatedIntervalsInStmts(ForStmt.Body);
  end;
  finally
    RestoreVarIntervals(SavedIv);
  end;
end;

procedure TDelSafeTypeChecker.CheckReturn(Ret: TASTReturnStmt);
var
  RetType: string;
  EnsBindings, EmptyBindings: TConstBindingArray;
  ConstIntVal: Int64;
  ConstBoolVal: Boolean;
  RetIv: TIntInterval;
  I: Integer;
begin
  if not Assigned(FCurrentFunction) then
    Error('E0572', '"return" statement outside of a function body', Ret.Line, Ret.Col);

  if FCurrentFunction.IsNoReturn then
    Error('E0308', Format('"@noreturn" procedure "%s" cannot contain a "return" statement', [FCurrentFunction.Name]), Ret.Line, Ret.Col);

  if FCurrentFunction.IsProcedure then
  begin
    if Assigned(Ret.Expr) then
      Error('E0308', Format('Procedure "%s" cannot return a value; use bare "return;"', [FCurrentFunction.Name]), Ret.Line, Ret.Col);
    Exit;
  end;

  if not Assigned(Ret.Expr) then
    Error('E0308', Format('Function "%s" expects return type "%s", but found empty "return;"',
      [FCurrentFunction.Name, FCurrentFunction.ReturnType]), Ret.Line, Ret.Col);

  if FCurrentFunction.ReturnType <> '' then
    AnnotateMonadExpr(Ret.Expr, FCurrentFunction.ReturnType);
  RetType := CheckExpr(Ret.Expr);
  if (FCurrentFunction.Name = '__lambda') and (FCurrentFunction.ReturnType = '') then
  begin
    RetType := NormalizeTypeName(RetType);
    if RetType = 'IntLiteral' then RetType := 'Int32'
    else if RetType = 'FloatLiteral' then RetType := 'Float64';
    FCurrentFunction.ReturnType := RetType;
  end;
  AnnotateMonadExpr(Ret.Expr, FCurrentFunction.ReturnType);

  if not TypesAreCompatible(FCurrentFunction.ReturnType, RetType) then
    Error('E0308', Format('Function "%s" expects return type "%s", but statement returned "%s"%s',
      [FCurrentFunction.Name, FCurrentFunction.ReturnType, RetType, DistinctHintSuffix(FCurrentFunction.ReturnType, RetType)]), Ret.Line, Ret.Col);

  if (FCurrentFunction.GenericParams.Count = 0) and (FCurrentFunction.GenericParam = '') then
  begin
    CheckSubrangeBounds(FCurrentFunction.ReturnType, Ret.Expr, Ret.Line, Ret.Col);
    if FCurrentFunction.Ensures.Count > 0 then
    begin
      SetLength(EmptyBindings, 0);
      SetLength(EnsBindings, 1);
      EnsBindings[0].Name := 'result';
      EnsBindings[0].IsKnown := False;
      EnsBindings[0].IsBool := False;
      EnsBindings[0].IntVal := 0;
      EnsBindings[0].BoolVal := False;
      EnsBindings[0].HasInterval := False;
      EnsBindings[0].MinVal := 0;
      EnsBindings[0].MaxVal := 0;
      if TryEvalConstInt(Ret.Expr, ConstIntVal, EmptyBindings) then
      begin
        EnsBindings[0].IsKnown := True;
        EnsBindings[0].IsBool := False;
        EnsBindings[0].IntVal := ConstIntVal;
        EnsBindings[0].HasInterval := True;
        EnsBindings[0].MinVal := ConstIntVal;
        EnsBindings[0].MaxVal := ConstIntVal;
      end
      else if TryEvalConstBool(Ret.Expr, ConstBoolVal, EmptyBindings) then
      begin
        EnsBindings[0].IsKnown := True;
        EnsBindings[0].IsBool := True;
        EnsBindings[0].BoolVal := ConstBoolVal;
      end
      else if TryEvalIntInterval(Ret.Expr, RetIv, EmptyBindings) and RetIv.HasBounds then
      begin
        EnsBindings[0].HasInterval := True;
        EnsBindings[0].MinVal := RetIv.MinVal;
        EnsBindings[0].MaxVal := RetIv.MaxVal;
      end;
      for I := 0 to FCurrentFunction.Ensures.Count - 1 do
      begin
        if TryEvalConstBool(TASTExpr(FCurrentFunction.Ensures[I]), ConstBoolVal, EnsBindings) and (not ConstBoolVal) then
          Error('E0133', Format('Compile-time contract violation: return value in "%s" violates "ensure" postcondition',
            [FCurrentFunction.Name]), Ret.Line, Ret.Col);
      end;
    end;
  end;
end;

function TDelSafeTypeChecker.CheckMatchInternal(MatchTarget: TASTExpr; Cases: TASTNodeList; IsExpr: Boolean; MLine, MCol: Integer): string;
var
  MatchedType: string;
  Sym: TSymbol;
  EnumDecl: TASTEnumDecl;
  MatchedVariant: TASTEnumVariant;
  I, J, K, B, PDot, P2: Integer;
  CaseNode: TASTMatchCase;
  PatternVal, Prefix, InnerType, ErrType, PatType, PatItem, LoStr, HiStr, LoT, HiT, BindType: string;
  HasWildcard, FoundVariant: Boolean;
  CoveredVariants: TStringList;
  VariantName, MissingVariant: string;
  HasOk, HasErr, HasSome, HasNone: Boolean;

  function ClassifyMatchAtomType(const S: string; ALine, ACol: Integer): string;
  var
    TempId: TASTIdentifierExpr;
  begin
    if (Length(S) >= 2) and (S[1] = '"') then
      Result := 'String'
    else if (Length(S) >= 2) and (S[1] = '''') then
      Result := 'Char'
    else if (S = 'true') or (S = 'false') then
      Result := 'Bool'
    else if (S <> '') and ((S[1] in ['0'..'9', '$', '%']) or ((S[1] = '-') and (Length(S) > 1))) then
      Result := 'IntLiteral'
    else
    begin
      TempId := TASTIdentifierExpr.Create(ALine, ACol, S);
      try
        Result := CheckIdentifier(TempId);
      finally
        TempId.Free;
      end;
    end;
  end;

  procedure CheckCaseArm(ACase: TASTMatchCase);
  var
    ArmT: string;
    SIdx: Integer;
  begin
    if Assigned(ACase.Guard) then
    begin
      if ResolveAliasType(CheckExpr(ACase.Guard)) <> 'Bool' then
        Error('E0308', 'Match case guard condition must be of type Bool', ACase.Line, ACase.Col);
    end;

    if IsExpr then
    begin
      if not Assigned(ACase.ValueExpr) then
        Error('E0308', 'Arm of "match" expression must return an expression', ACase.Line, ACase.Col);
      ArmT := ResolveAliasType(CheckExpr(ACase.ValueExpr));
      if ArmT = 'IntLiteral' then ArmT := 'Int32'
      else if ArmT = 'FloatLiteral' then ArmT := 'Float64';
      if Result = '' then
        Result := ArmT
      else if TypesAreCompatible(Result, ArmT) or TypesAreCompatible(ArmT, Result) then
        Result := MergeInferredMonadTypes(Result, ArmT)
      else
        Error('E0308', Format('Arms of "match" expression have incompatible types: "%s" and "%s"', [Result, ArmT]), ACase.Line, ACase.Col);
    end
    else
    begin
      for SIdx := 0 to ACase.Body.Count - 1 do
        CheckStmt(TASTStmt(ACase.Body[SIdx]));
    end;
  end;

begin
  Result := '';
  MatchedType := NormalizeTypeName(ResolveAliasType(CheckExpr(MatchTarget)));
  if MatchedType = 'IntLiteral' then MatchedType := 'Int32'
  else if MatchedType = 'FloatLiteral' then MatchedType := 'Float64';
  HasWildcard := False;

  if IsExpr and (Cases.Count = 0) then
    Error('E0004', '"match" expression must have at least one arm', MLine, MCol);

  // Exhaustiveness Check for Enum (simple and payload ADTs)
  Sym := FSymbols.ResolveTypeSymbol(MatchedType);
  if not Assigned(Sym) then
    Sym := FSymbols.Resolve(MatchedType);
  if Assigned(Sym) and (Sym.Node is TASTEnumDecl) then
  begin
    EnumDecl := TASTEnumDecl(Sym.Node);
    CoveredVariants := TStringList.Create;
    try
      for I := 0 to Cases.Count - 1 do
      begin
        CaseNode := TASTMatchCase(Cases[I]);
        MatchedVariant := nil;
        if CaseNode.Pattern.Value = '_' then
        begin
          if not Assigned(CaseNode.Guard) then
            HasWildcard := True;
        end
        else
        begin
          for K := 0 to CaseNode.Pattern.Items.Count - 1 do
          begin
            PatternVal := Trim(CaseNode.Pattern.Items[K]);
            if PatternVal = '_' then
            begin
              if not Assigned(CaseNode.Guard) then
                HasWildcard := True;
              Continue;
            end;
            PDot := Pos('.', PatternVal);
            if PDot > 0 then
            begin
              Prefix := Copy(PatternVal, 1, PDot - 1);
              if not SameText(Prefix, EnumDecl.Name) then
                Error('E0308', Format('Pattern "%s" does not belong to enum "%s"', [PatternVal, EnumDecl.Name]), CaseNode.Line, CaseNode.Col);
              PatternVal := Copy(PatternVal, PDot + 1, Length(PatternVal));
            end;
            FoundVariant := False;
            for J := 0 to EnumDecl.Variants.Count - 1 do
              if SameText(TASTEnumVariant(EnumDecl.Variants[J]).Name, PatternVal) then
              begin
                FoundVariant := True;
                MatchedVariant := TASTEnumVariant(EnumDecl.Variants[J]);
                Break;
              end;
            if not FoundVariant then
              Error('E0425', Format('Variant "%s" does not exist in enum "%s"', [PatternVal, EnumDecl.Name]), CaseNode.Line, CaseNode.Col);
            if not Assigned(CaseNode.Guard) then
              CoveredVariants.Add(UpperCase(PatternVal));
          end;
        end;

        FSymbols.EnterScope;
        try
          if CaseNode.Pattern.Bindings.Count > 0 then
          begin
            if Assigned(MatchedVariant) and (CaseNode.Pattern.Items.Count = 1) then
            begin
              if CaseNode.Pattern.Bindings.Count <> MatchedVariant.Fields.Count then
                Error('E0061', Format('Pattern "%s.%s" binds %d variable(s), but variant has %d field(s)',
                  [EnumDecl.Name, MatchedVariant.Name, CaseNode.Pattern.Bindings.Count, MatchedVariant.Fields.Count]),
                  CaseNode.Line, CaseNode.Col);
              for B := 0 to CaseNode.Pattern.Bindings.Count - 1 do
              begin
                if CaseNode.Pattern.Bindings[B] <> '_' then
                begin
                  BindType := NormalizeTypeName(TASTRecordField(MatchedVariant.Fields[B]).TypeName);
                  FSymbols.Define(TSymbol.Create(CaseNode.Pattern.Bindings[B], skVariable, BindType, CaseNode.Line, CaseNode.Col, False));
                end;
              end;
            end
            else if CaseNode.Pattern.Value = '_' then
            begin
              for B := 0 to CaseNode.Pattern.Bindings.Count - 1 do
                if CaseNode.Pattern.Bindings[B] <> '_' then
                  FSymbols.Define(TSymbol.Create(CaseNode.Pattern.Bindings[B], skVariable, EnumDecl.Name, CaseNode.Line, CaseNode.Col, False));
            end
            else
              Error('E0308', 'Cannot destructure payload fields inside multi-variant "|" pattern', CaseNode.Line, CaseNode.Col);
          end
          else if (CaseNode.Pattern.SubPattern <> '') and (CaseNode.Pattern.SubPattern <> '_') then
          begin
            if CaseNode.Pattern.Value = '_' then
              FSymbols.Define(TSymbol.Create(CaseNode.Pattern.SubPattern, skVariable, EnumDecl.Name, CaseNode.Line, CaseNode.Col, False))
            else if Assigned(MatchedVariant) and (MatchedVariant.Fields.Count = 1) then
            begin
              BindType := NormalizeTypeName(TASTRecordField(MatchedVariant.Fields[0]).TypeName);
              FSymbols.Define(TSymbol.Create(CaseNode.Pattern.SubPattern, skVariable, BindType, CaseNode.Line, CaseNode.Col, False));
            end
            else
              FSymbols.Define(TSymbol.Create(CaseNode.Pattern.SubPattern, skVariable, 'Any', CaseNode.Line, CaseNode.Col, False));
          end;
          CheckCaseArm(CaseNode);
        finally
          FSymbols.LeaveScope;
        end;
      end;

      if not HasWildcard then
      begin
        for I := 0 to EnumDecl.Variants.Count - 1 do
        begin
          VariantName := TASTEnumVariant(EnumDecl.Variants[I]).Name;
          if CoveredVariants.IndexOf(UpperCase(VariantName)) = -1 then
          begin
            MissingVariant := VariantName;
            Error('E0004', Format('Non-exhaustive match on enum "%s". Missing variant "%s" (or add wildcard "_:")',
              [EnumDecl.Name, MissingVariant]), MLine, MCol);
          end;
        end;
      end;

      if IsExpr then
        for I := 0 to Cases.Count - 1 do
          AnnotateMonadExpr(TASTMatchCase(Cases[I]).ValueExpr, Result);
    finally
      CoveredVariants.Free;
    end;
    Exit;
  end;

  // Exhaustiveness Check for Result<T, E>
  if Pos('Result<', MatchedType) = 1 then
  begin
    SplitResultTypes(MatchedType, InnerType, ErrType);
    InnerType := NormalizeTypeName(InnerType);
    ErrType := NormalizeTypeName(ErrType);
    HasOk := False;
    HasErr := False;
    for I := 0 to Cases.Count - 1 do
    begin
      CaseNode := TASTMatchCase(Cases[I]);
      PatternVal := CaseNode.Pattern.Value;
      if not Assigned(CaseNode.Guard) then
      begin
        if (PatternVal = 'Ok') or (Pos('Ok', PatternVal) = 1) then HasOk := True;
        if (PatternVal = 'Err') or (Pos('Err', PatternVal) = 1) then HasErr := True;
        if PatternVal = '_' then HasWildcard := True;
      end;

      FSymbols.EnterScope;
      try
        if (CaseNode.Pattern.SubPattern <> '') and (CaseNode.Pattern.SubPattern <> '_') then
        begin
          if (PatternVal = 'Ok') or (Pos('Ok', PatternVal) = 1) then
            FSymbols.Define(TSymbol.Create(CaseNode.Pattern.SubPattern, skVariable, InnerType, CaseNode.Line, CaseNode.Col, False))
          else if (PatternVal = 'Err') or (Pos('Err', PatternVal) = 1) then
            FSymbols.Define(TSymbol.Create(CaseNode.Pattern.SubPattern, skVariable, ErrType, CaseNode.Line, CaseNode.Col, False))
          else
            FSymbols.Define(TSymbol.Create(CaseNode.Pattern.SubPattern, skVariable, MatchedType, CaseNode.Line, CaseNode.Col, False));
        end;
        CheckCaseArm(CaseNode);
      finally
        FSymbols.LeaveScope;
      end;
    end;

    if not HasWildcard and (not HasOk or not HasErr) then
      Error('E0004', 'Non-exhaustive match on Result. Both "Ok" and "Err" must be covered (or add "_:")',
        MLine, MCol);
    if IsExpr then
      for I := 0 to Cases.Count - 1 do
        AnnotateMonadExpr(TASTMatchCase(Cases[I]).ValueExpr, Result);
    Exit;
  end;

  // Exhaustiveness Check for Option<T>
  if Pos('Option<', MatchedType) = 1 then
  begin
    InnerType := NormalizeTypeName(Trim(Copy(MatchedType, 8, Length(MatchedType) - 8)));
    HasSome := False;
    HasNone := False;
    for I := 0 to Cases.Count - 1 do
    begin
      CaseNode := TASTMatchCase(Cases[I]);
      PatternVal := CaseNode.Pattern.Value;
      if PatternVal = 'Some' then
      begin
        if not Assigned(CaseNode.Guard) then HasSome := True;
      end
      else if PatternVal = 'None' then
      begin
        if not Assigned(CaseNode.Guard) then HasNone := True;
      end
      else if PatternVal = '_' then
      begin
        if not Assigned(CaseNode.Guard) then HasWildcard := True;
      end
      else
        Error('E0308', Format('Invalid pattern "%s" for type "%s"; expected Some, None, or _', [PatternVal, MatchedType]), CaseNode.Line, CaseNode.Col);

      FSymbols.EnterScope;
      try
        if (CaseNode.Pattern.SubPattern <> '') and (CaseNode.Pattern.SubPattern <> '_') then
        begin
          if PatternVal = 'Some' then
            FSymbols.Define(TSymbol.Create(CaseNode.Pattern.SubPattern, skVariable, InnerType, CaseNode.Line, CaseNode.Col, False))
          else
            FSymbols.Define(TSymbol.Create(CaseNode.Pattern.SubPattern, skVariable, MatchedType, CaseNode.Line, CaseNode.Col, False));
        end;
        CheckCaseArm(CaseNode);
      finally
        FSymbols.LeaveScope;
      end;
    end;

    if not HasWildcard and (not HasSome or not HasNone) then
      Error('E0004', Format('Non-exhaustive match on "%s". Cover both "Some" and "None" (or add "_:")', [MatchedType]),
        MLine, MCol);
    if IsExpr then
      for I := 0 to Cases.Count - 1 do
        AnnotateMonadExpr(TASTMatchCase(Cases[I]).ValueExpr, Result);
    Exit;
  end;

  // For scalar types (Int, String, Char, Bool), validate multi-patterns, ranges, guards, and bodies
  for I := 0 to Cases.Count - 1 do
  begin
    CaseNode := TASTMatchCase(Cases[I]);
    if CaseNode.Pattern.Value <> '_' then
    begin
      for K := 0 to CaseNode.Pattern.Items.Count - 1 do
      begin
        PatItem := Trim(CaseNode.Pattern.Items[K]);
        if PatItem = '_' then Continue;
        if (Pos('..', PatItem) > 0) and (PatItem[1] <> '"') then
        begin
          P2 := Pos('..', PatItem);
          LoStr := Trim(Copy(PatItem, 1, P2 - 1));
          HiStr := Trim(Copy(PatItem, P2 + 2, Length(PatItem)));
          if (MatchedType <> 'Char') and (not IsIntegerType(MatchedType)) then
            Error('E0308', Format('Range pattern "%s" requires integer or Char expression, got "%s"', [PatItem, MatchedType]), CaseNode.Line, CaseNode.Col);
          LoT := ClassifyMatchAtomType(LoStr, CaseNode.Line, CaseNode.Col);
          HiT := ClassifyMatchAtomType(HiStr, CaseNode.Line, CaseNode.Col);
          if (not TypesAreCompatible(MatchedType, LoT)) or (not TypesAreCompatible(MatchedType, HiT)) then
            Error('E0308', Format('Range bounds "%s" (%s..%s) are incompatible with type "%s"', [PatItem, LoT, HiT, MatchedType]), CaseNode.Line, CaseNode.Col);
        end
        else
        begin
          PatType := ClassifyMatchAtomType(PatItem, CaseNode.Line, CaseNode.Col);
          if not TypesAreCompatible(MatchedType, PatType) then
            Error('E0308', Format('Pattern "%s" (%s) is incompatible with expression of type "%s"', [PatItem, PatType, MatchedType]), CaseNode.Line, CaseNode.Col);
        end;
      end;
    end;

    FSymbols.EnterScope;
    try
      if CaseNode.Pattern.IsLet and (CaseNode.Pattern.SubPattern <> '') and (CaseNode.Pattern.SubPattern <> '_') then
        FSymbols.Define(TSymbol.Create(CaseNode.Pattern.SubPattern, skVariable, MatchedType, CaseNode.Line, CaseNode.Col, False));
      CheckCaseArm(CaseNode);
    finally
      FSymbols.LeaveScope;
    end;
  end;
end;

function TDelSafeTypeChecker.CheckMatchExpr(MatchExpr: TASTMatchExpr): string;
begin
  Result := CheckMatchInternal(MatchExpr.Expr, MatchExpr.Cases, True, MatchExpr.Line, MatchExpr.Col);
  MatchExpr.ResolvedType := FinalizeResolvedExprType(Result);
end;

procedure TDelSafeTypeChecker.CheckMatch(MatchStmt: TASTMatchStmt);
begin
  CheckMatchInternal(MatchStmt.Expr, MatchStmt.Cases, False, MatchStmt.Line, MatchStmt.Col);
end;

function TDelSafeTypeChecker.FindBitfieldMember(Expr: TASTExpr; out RecName, FieldName: string; out BitWidth: Integer): Boolean;
var
  Acc: TASTMemberAccessExpr;
  TgtT: string;
  Sym: TSymbol;
  RecDecl: TASTRecordDecl;
  I: Integer;
  F: TASTRecordField;
begin
  Result := False;
  RecName := '';
  FieldName := '';
  BitWidth := 0;
  if not (Expr is TASTMemberAccessExpr) then Exit;
  Acc := TASTMemberAccessExpr(Expr);
  TgtT := NormalizeTypeName(ResolveAliasType(CheckExpr(Acc.Target)));
  if Pos('^', TgtT) = 1 then
    TgtT := NormalizeTypeName(ResolveAliasType(Copy(TgtT, 2, Length(TgtT))));
  Sym := FSymbols.ResolveTypeSymbol(TgtT);
  if (not Assigned(Sym)) or (Sym.Kind <> skType) or (not (Sym.Node is TASTRecordDecl)) then Exit;
  RecDecl := TASTRecordDecl(Sym.Node);
  if not RecDecl.HasBitfields then Exit;
  for I := 0 to RecDecl.Fields.Count - 1 do
  begin
    F := TASTRecordField(RecDecl.Fields[I]);
    if SameText(F.Name, Acc.Member) and (F.BitWidth > 0) then
    begin
      RecName := RecDecl.Name;
      FieldName := F.Name;
      BitWidth := F.BitWidth;
      Exit(True);
    end;
  end;
end;

procedure TDelSafeTypeChecker.CheckBitfieldConstBounds(const RecName, FieldName: string; BitWidth: Integer;
  Expr: TASTExpr; ALine, ACol: Integer);
var
  EmptyB: TConstBindingArray;
  ConstV: Int64;
  MaxV: QWord;
begin
  if (BitWidth <= 0) or (BitWidth >= 64) or (not Assigned(Expr)) then Exit;
  SetLength(EmptyB, 0);
  if TryEvalConstInt(Expr, ConstV, EmptyB) then
  begin
    MaxV := (QWord(1) shl BitWidth) - 1;
    if (ConstV < 0) or (QWord(ConstV) > MaxV) then
      Error('E0967', Format('Constant value %d overflows %d-bit field "%s.%s" (valid range: 0..%u)',
        [ConstV, BitWidth, RecName, FieldName, MaxV]), ALine, ACol);
  end;
end;

procedure TDelSafeTypeChecker.CheckDeferBodyControlFlow(Stmt: TASTStmt; InNestedLoop: Boolean);

  function ExprContainsTryOp(E: TASTExpr): Boolean;
  var
    K: Integer;
  begin
    Result := False;
    if not Assigned(E) then Exit;
    if E is TASTUnaryExpr then
    begin
      if TASTUnaryExpr(E).Op = '?' then Exit(True);
      Exit(ExprContainsTryOp(TASTUnaryExpr(E).Expr));
    end;
    if E is TASTBinaryExpr then
      Exit(ExprContainsTryOp(TASTBinaryExpr(E).Left) or ExprContainsTryOp(TASTBinaryExpr(E).Right));
    if E is TASTCastExpr then
      Exit(ExprContainsTryOp(TASTCastExpr(E).Expr));
    if E is TASTMemberAccessExpr then
      Exit(ExprContainsTryOp(TASTMemberAccessExpr(E).Target));
    if E is TASTCallExpr then
    begin
      if ExprContainsTryOp(TASTCallExpr(E).CalleeExpr) then Exit(True);
      for K := 0 to TASTCallExpr(E).Args.Count - 1 do
        if ExprContainsTryOp(TASTCallArg(TASTCallExpr(E).Args[K]).Expr) then Exit(True);
    end;
    if E is TASTIndexExpr then
    begin
      if ExprContainsTryOp(TASTIndexExpr(E).Target) then Exit(True);
      for K := 0 to TASTIndexExpr(E).Indices.Count - 1 do
        if ExprContainsTryOp(TASTExpr(TASTIndexExpr(E).Indices[K])) then Exit(True);
    end;
    if E is TASTIfExpr then
      Exit(ExprContainsTryOp(TASTIfExpr(E).Condition) or
           ExprContainsTryOp(TASTIfExpr(E).ThenExpr) or
           ExprContainsTryOp(TASTIfExpr(E).ElseExpr));
  end;

var
  K, J: Integer;
  CaseN: TASTMatchCase;
begin
  if not Assigned(Stmt) then Exit;
  if Stmt is TASTReturnStmt then
    Error('E0968', '"return" is not allowed inside "errdefer"/"defer" cleanup statement', Stmt.Line, Stmt.Col)
  else if ((Stmt is TASTBreakStmt) or (Stmt is TASTContinueStmt)) and (not InNestedLoop) then
    Error('E0968', '"break"/"continue" cannot escape an "errdefer"/"defer" cleanup statement', Stmt.Line, Stmt.Col)
  else if Stmt is TASTAssignStmt then
  begin
    if ExprContainsTryOp(TASTAssignStmt(Stmt).Target) or ExprContainsTryOp(TASTAssignStmt(Stmt).Expr) then
      Error('E0968', 'Error-propagation operator "?" is not allowed inside "errdefer"/"defer" cleanup statement', Stmt.Line, Stmt.Col);
  end
  else if Stmt is TASTCallStmt then
  begin
    if ExprContainsTryOp(TASTCallStmt(Stmt).CallExpr) then
      Error('E0968', 'Error-propagation operator "?" is not allowed inside "errdefer"/"defer" cleanup statement', Stmt.Line, Stmt.Col);
  end
  else if Stmt is TASTExprStmt then
  begin
    if ExprContainsTryOp(TASTExprStmt(Stmt).Expr) then
      Error('E0968', 'Error-propagation operator "?" is not allowed inside "errdefer"/"defer" cleanup statement', Stmt.Line, Stmt.Col);
  end
  else if Stmt is TASTIfStmt then
  begin
    if ExprContainsTryOp(TASTIfStmt(Stmt).Condition) then
      Error('E0968', 'Error-propagation operator "?" is not allowed inside "errdefer"/"defer" cleanup statement', Stmt.Line, Stmt.Col);
    for K := 0 to TASTIfStmt(Stmt).ThenBranch.Count - 1 do
      CheckDeferBodyControlFlow(TASTStmt(TASTIfStmt(Stmt).ThenBranch[K]), InNestedLoop);
    for K := 0 to TASTIfStmt(Stmt).ElseBranch.Count - 1 do
      CheckDeferBodyControlFlow(TASTStmt(TASTIfStmt(Stmt).ElseBranch[K]), InNestedLoop);
  end
  else if Stmt is TASTWhileStmt then
  begin
    for K := 0 to TASTWhileStmt(Stmt).Body.Count - 1 do
      CheckDeferBodyControlFlow(TASTStmt(TASTWhileStmt(Stmt).Body[K]), True);
  end
  else if Stmt is TASTForStmt then
  begin
    for K := 0 to TASTForStmt(Stmt).Body.Count - 1 do
      CheckDeferBodyControlFlow(TASTStmt(TASTForStmt(Stmt).Body[K]), True);
  end
  else if Stmt is TASTRepeatStmt then
  begin
    for K := 0 to TASTRepeatStmt(Stmt).Body.Count - 1 do
      CheckDeferBodyControlFlow(TASTStmt(TASTRepeatStmt(Stmt).Body[K]), True);
  end
  else if Stmt is TASTUnsafeStmt then
  begin
    for K := 0 to TASTUnsafeStmt(Stmt).Body.Count - 1 do
      CheckDeferBodyControlFlow(TASTStmt(TASTUnsafeStmt(Stmt).Body[K]), InNestedLoop);
  end
  else if Stmt is TASTTryStmt then
  begin
    for K := 0 to TASTTryStmt(Stmt).TryBody.Count - 1 do
      CheckDeferBodyControlFlow(TASTStmt(TASTTryStmt(Stmt).TryBody[K]), InNestedLoop);
    for K := 0 to TASTTryStmt(Stmt).ExceptBody.Count - 1 do
      CheckDeferBodyControlFlow(TASTStmt(TASTTryStmt(Stmt).ExceptBody[K]), InNestedLoop);
  end
  else if Stmt is TASTMatchStmt then
  begin
    for K := 0 to TASTMatchStmt(Stmt).Cases.Count - 1 do
    begin
      CaseN := TASTMatchCase(TASTMatchStmt(Stmt).Cases[K]);
      for J := 0 to CaseN.Body.Count - 1 do
        CheckDeferBodyControlFlow(TASTStmt(CaseN.Body[J]), InNestedLoop);
    end;
  end
  else if Stmt is TASTDeferStmt then
    CheckDeferBodyControlFlow(TASTDeferStmt(Stmt).Stmt, InNestedLoop);
end;

procedure TDelSafeTypeChecker.CheckStmt(Stmt: TASTStmt);
var
  I: Integer;
  CallRetT: string;
begin
  if Stmt is TASTAssignStmt then
    CheckAssign(TASTAssignStmt(Stmt))
  else if Stmt is TASTCallStmt then
  begin
    CallRetT := CheckExpr(TASTCallStmt(Stmt).CallExpr);
    CheckMustUseDiscarded(TASTCallStmt(Stmt).CallExpr, CallRetT, Stmt.Line, Stmt.Col);
  end
  else if Stmt is TASTExprStmt then
  begin
    if Assigned(TASTExprStmt(Stmt).Expr) then
    begin
      CallRetT := CheckExpr(TASTExprStmt(Stmt).Expr);
      CheckMustUseDiscarded(TASTExprStmt(Stmt).Expr, CallRetT, Stmt.Line, Stmt.Col);
    end;
  end
  else if Stmt is TASTYieldStmt then
  begin
    if FFreestanding then
      Error('E0950', '"yield" requires OS threading/runtime and is forbidden in --freestanding mode', Stmt.Line, Stmt.Col);
  end
  else if Stmt is TASTIfStmt then
    CheckIf(TASTIfStmt(Stmt))
  else if Stmt is TASTWhileStmt then
    CheckWhile(TASTWhileStmt(Stmt))
  else if Stmt is TASTForStmt then
    CheckFor(TASTForStmt(Stmt))
  else if Stmt is TASTRepeatStmt then
    CheckRepeat(TASTRepeatStmt(Stmt))
  else if Stmt is TASTBreakStmt then
    CheckBreak(TASTBreakStmt(Stmt))
  else if Stmt is TASTContinueStmt then
    CheckContinue(TASTContinueStmt(Stmt))
  else if Stmt is TASTReturnStmt then
    CheckReturn(TASTReturnStmt(Stmt))
  else if Stmt is TASTMatchStmt then
    CheckMatch(TASTMatchStmt(Stmt))
  else if Stmt is TASTAsmStmt then
    // Low-level assembly block: accepted without semantic type checking
  else if Stmt is TASTDeferStmt then
  begin
    if TASTDeferStmt(Stmt).IsErrDefer and FFreestanding then
    begin
      if (not Assigned(FCurrentFunction)) or
         ((Pos('Result<', NormalizeTypeName(ResolveAliasType(FCurrentFunction.ReturnType))) <> 1) and
          (Pos('Option<', NormalizeTypeName(ResolveAliasType(FCurrentFunction.ReturnType))) <> 1)) then
        Error('E0968', '"errdefer" in --freestanding mode requires a function returning Result<T, E> or Option<T> (exceptions are unavailable in freestanding mode)', Stmt.Line, Stmt.Col);
    end;
    if Assigned(TASTDeferStmt(Stmt).Stmt) then
    begin
      CheckDeferBodyControlFlow(TASTDeferStmt(Stmt).Stmt, False);
      CheckStmt(TASTDeferStmt(Stmt).Stmt);
    end;
  end
  else if Stmt is TASTTryStmt then
  begin
    if FFreestanding then
      Error('E0950', '"try..except" requires exception runtime and is forbidden in --freestanding mode', Stmt.Line, Stmt.Col);
    for I := 0 to TASTTryStmt(Stmt).TryBody.Count - 1 do
      CheckStmt(TASTStmt(TASTTryStmt(Stmt).TryBody[I]));
    for I := 0 to TASTTryStmt(Stmt).ExceptBody.Count - 1 do
      CheckStmt(TASTStmt(TASTTryStmt(Stmt).ExceptBody[I]));
  end
  else if Stmt is TASTRaiseStmt then
  begin
    if FFreestanding then
      Error('E0950', '"raise" requires exception runtime and is forbidden in --freestanding mode', Stmt.Line, Stmt.Col);
    if Assigned(TASTRaiseStmt(Stmt).Expr) then
    begin
      if CheckExpr(TASTRaiseStmt(Stmt).Expr) <> 'String' then
        Error('E0308', '"raise" statement expects a String message', Stmt.Line, Stmt.Col);
    end;
  end
  else if Stmt is TASTVarDeclStmt then
  begin
    for I := 0 to TASTVarDeclStmt(Stmt).Decls.Count - 1 do
      CheckVarDecl(TASTVarDecl(TASTVarDeclStmt(Stmt).Decls[I]));
  end
  else if Stmt is TASTUnsafeStmt then
  begin
    Inc(FUnsafeDepth);
    FSymbols.EnterScope;
    try
      for I := 0 to TASTUnsafeStmt(Stmt).Body.Count - 1 do
        CheckStmt(TASTStmt(TASTUnsafeStmt(Stmt).Body[I]));
    finally
      FSymbols.LeaveScope;
      Dec(FUnsafeDepth);
    end;
  end;
end;

procedure TDelSafeTypeChecker.CheckRepeat(RepeatStmt: TASTRepeatStmt);
var
  I: Integer;
  CondType: string;
  SavedIv: TVarIntervalArray;
begin
  SavedIv := CaptureVarIntervals;
  ClearMutatedIntervalsInStmts(RepeatStmt.Body);
  Inc(FLoopDepth);
  try
    for I := 0 to RepeatStmt.Body.Count - 1 do
      CheckStmt(TASTStmt(RepeatStmt.Body[I]));
  finally
    Dec(FLoopDepth);
    RestoreVarIntervals(SavedIv);
    ClearMutatedIntervalsInStmts(RepeatStmt.Body);
  end;
  if Assigned(RepeatStmt.Condition) then
  begin
    CondType := CheckExpr(RepeatStmt.Condition);
    if CondType <> 'Bool' then
      Error('E0308', Format('"repeat...until" condition must be of type Bool, found: "%s"', [CondType]), RepeatStmt.Line, RepeatStmt.Col);
  end;
end;

procedure TDelSafeTypeChecker.CheckBreak(BreakStmt: TASTBreakStmt);
begin
  if FLoopDepth <= 0 then
    Error('E0310', '"break" can only be used inside a loop (for, while, repeat)', BreakStmt.Line, BreakStmt.Col);
end;

procedure TDelSafeTypeChecker.CheckContinue(ContStmt: TASTContinueStmt);
begin
  if FLoopDepth <= 0 then
    Error('E0310', '"continue" can only be used inside a loop (for, while, repeat)', ContStmt.Line, ContStmt.Col);
end;

procedure TDelSafeTypeChecker.RegisterConstants(AModule: TASTModule; LayoutOnly: Boolean);
const
  MIN_I32: Int64 = -2147483648;
  MAX_I32: Int64 = 2147483647;
  MAX_U32: Int64 = 4294967295;
var
  I: Integer;
  ConstDecl: TASTConstDecl;
  ValType, CleanLit: string;
  Sym: TSymbol;
  ConstVal: Int64;
  ConstUVal: QWord;
  EmptyB: TConstBindingArray;
  UnExpr: TASTUnaryExpr;
begin
  for I := 0 to AModule.Constants.Count - 1 do
  begin
    ConstDecl := TASTConstDecl(AModule.Constants[I]);
    if ExprUsesTypeLayout(ConstDecl.ValueExpr) <> LayoutOnly then Continue;
    ValType := CheckExpr(ConstDecl.ValueExpr);
    if ConstDecl.DeclaredType <> '' then
    begin
      CheckFreestandingType(ConstDecl.DeclaredType, ConstDecl.Line, ConstDecl.Col);
      if not TypesAreCompatible(ConstDecl.DeclaredType, ValType) then
      begin
        if Assigned(ConstDecl.ValueExpr) and (ConstDecl.ValueExpr.Line > 0) then
          Error('E0308', Format('Constant "%s" is declared as "%s", but its value has type "%s"',
            [ConstDecl.Name, ConstDecl.DeclaredType, ValType]), ConstDecl.ValueExpr.Line, ConstDecl.ValueExpr.Col)
        else
          Error('E0308', Format('Constant "%s" is declared as "%s", but its value has type "%s"',
            [ConstDecl.Name, ConstDecl.DeclaredType, ValType]), ConstDecl.Line, ConstDecl.Col);
      end;
      ConstDecl.TypeName := ConstDecl.DeclaredType;
    end
    else
    begin
      if ValType = 'IntLiteral' then
      begin
        ConstDecl.TypeName := 'Int32';
        SetLength(EmptyB, 0);
        if (ConstDecl.ValueExpr is TASTLiteralExpr) and (TASTLiteralExpr(ConstDecl.ValueExpr).Kind = lkInt) then
        begin
          CleanLit := StringReplace(Trim(TASTLiteralExpr(ConstDecl.ValueExpr).Value), '_', '', [rfReplaceAll]);
          if (Length(CleanLit) > 2) and ((Copy(CleanLit, 1, 2) = '0x') or (Copy(CleanLit, 1, 2) = '0X')) then
            CleanLit := '$' + Copy(CleanLit, 3, Length(CleanLit))
          else if (Length(CleanLit) > 2) and ((Copy(CleanLit, 1, 2) = '0b') or (Copy(CleanLit, 1, 2) = '0B')) then
            CleanLit := '%' + Copy(CleanLit, 3, Length(CleanLit));
          if (CleanLit <> '') and (CleanLit[1] <> '-') and TryStrToQWord(CleanLit, ConstUVal) then
          begin
            if ConstUVal <= QWord(2147483647) then
              ConstDecl.TypeName := 'Int32'
            else if ConstUVal <= QWord(4294967295) then
              ConstDecl.TypeName := 'UInt32'
            else if ConstUVal <= QWord(9223372036854775807) then
              ConstDecl.TypeName := 'Int64'
            else
              ConstDecl.TypeName := 'UInt64';
          end
          else if TryEvalConstInt(ConstDecl.ValueExpr, ConstVal, EmptyB) then
          begin
            if (ConstVal >= MIN_I32) and (ConstVal <= MAX_I32) then
              ConstDecl.TypeName := 'Int32'
            else if (ConstVal > MAX_I32) and (ConstVal <= MAX_U32) then
              ConstDecl.TypeName := 'UInt32'
            else
              ConstDecl.TypeName := 'Int64';
          end;
        end
        else if (ConstDecl.ValueExpr is TASTUnaryExpr) and (TASTUnaryExpr(ConstDecl.ValueExpr).Op = '-') and
                (TASTUnaryExpr(ConstDecl.ValueExpr).Expr is TASTLiteralExpr) and
                (TASTLiteralExpr(TASTUnaryExpr(ConstDecl.ValueExpr).Expr).Kind = lkInt) then
        begin
          UnExpr := TASTUnaryExpr(ConstDecl.ValueExpr);
          CleanLit := StringReplace(Trim(TASTLiteralExpr(UnExpr.Expr).Value), '_', '', [rfReplaceAll]);
          if (Length(CleanLit) > 2) and ((Copy(CleanLit, 1, 2) = '0x') or (Copy(CleanLit, 1, 2) = '0X')) then
            CleanLit := '$' + Copy(CleanLit, 3, Length(CleanLit))
          else if (Length(CleanLit) > 2) and ((Copy(CleanLit, 1, 2) = '0b') or (Copy(CleanLit, 1, 2) = '0B')) then
            CleanLit := '%' + Copy(CleanLit, 3, Length(CleanLit));
          if (CleanLit <> '') and TryStrToQWord(CleanLit, ConstUVal) then
          begin
            if ConstUVal <= QWord(2147483648) then
              ConstDecl.TypeName := 'Int32'
            else
              ConstDecl.TypeName := 'Int64';
          end
          else if TryEvalConstInt(ConstDecl.ValueExpr, ConstVal, EmptyB) then
          begin
            if (ConstVal >= MIN_I32) and (ConstVal <= MAX_I32) then
              ConstDecl.TypeName := 'Int32'
            else if (ConstVal > MAX_I32) and (ConstVal <= MAX_U32) then
              ConstDecl.TypeName := 'UInt32'
            else
              ConstDecl.TypeName := 'Int64';
          end;
        end
        else if TryEvalConstInt(ConstDecl.ValueExpr, ConstVal, EmptyB) then
        begin
          if (ConstVal >= MIN_I32) and (ConstVal <= MAX_I32) then
            ConstDecl.TypeName := 'Int32'
          else if (ConstVal > MAX_I32) and (ConstVal <= MAX_U32) then
            ConstDecl.TypeName := 'UInt32'
          else
            ConstDecl.TypeName := 'Int64';
        end;
      end
      else if ValType = 'FloatLiteral' then ConstDecl.TypeName := 'Float64'
      else ConstDecl.TypeName := ValType;
    end;

    Sym := TSymbol.Create(ConstDecl.Name, skConstant, ConstDecl.TypeName, ConstDecl.Line, ConstDecl.Col, False, owNone, ConstDecl);
    Sym.IsPublic := ConstDecl.IsPublic;
    Sym.SourceModule := ConstDecl.SourceModule;
    FSymbols.Define(Sym);
  end;
end;

procedure TDelSafeTypeChecker.RegisterTypes(AModule: TASTModule);
var
  I, J: Integer;
  Node: TASTNode;
  Rec: TASTRecordDecl;
  Fld: TASTRecordField;
  BaseT: string;
  TotalBits, MaxTypeBits, FieldBits: Integer;
  HasBf: Boolean;
  Enm: TASTEnumDecl;
  Arr: TASTArrayDecl;
  SetD: TASTSetDecl;
  SubR: TASTSubrangeDecl;
  MapD: TASTMapDecl;
  ExtC: TASTExternClassDecl;
  VariantNode: TASTEnumVariant;
  Sym: TSymbol;
begin
  for I := 0 to AModule.Types.Count - 1 do
  begin
    Node := AModule.Types[I];
    if Node is TASTRecordDecl then
    begin
      Rec := TASTRecordDecl(Node);
      if Rec.IsUnion then
      begin
        for J := 0 to Rec.Fields.Count - 1 do
          if TASTRecordField(Rec.Fields[J]).BitWidth > 0 then
            Error('E0967', Format('Bitfields are not allowed in union "%s"; wrap a packed bitfield record inside the union instead', [Rec.Name]),
              TASTRecordField(Rec.Fields[J]).Line, TASTRecordField(Rec.Fields[J]).Col);
        if Rec.Fields.Count = 0 then
          Error('E0308', Format('Union "%s" must declare at least one field', [Rec.Name]), Rec.Line, Rec.Col);
        if Rec.Derives.Count > 0 then
          Error('E0308', Format('"[derive]" is not supported on union "%s"', [Rec.Name]), Rec.Line, Rec.Col);
        for J := 0 to Rec.Fields.Count - 1 do
          if not IsUnionPodType(TASTRecordField(Rec.Fields[J]).TypeName) then
            Error('E0308', Format('Union "%s" field "%s" has non-POD/managed type "%s"',
              [Rec.Name, TASTRecordField(Rec.Fields[J]).Name, TASTRecordField(Rec.Fields[J]).TypeName]),
              TASTRecordField(Rec.Fields[J]).Line, TASTRecordField(Rec.Fields[J]).Col);
      end;
      HasBf := False;
      for J := 0 to Rec.Fields.Count - 1 do
        if TASTRecordField(Rec.Fields[J]).BitWidth > 0 then
        begin
          HasBf := True;
          Break;
        end;
      Rec.HasBitfields := HasBf;
      if Rec.HasBitfields then
      begin
        if not Rec.IsPacked then
          Error('E0967', Format('Bitfields are only allowed in "packed record" declarations; mark "%s" as "packed record"', [Rec.Name]), Rec.Line, Rec.Col);
        TotalBits := 0;
        for J := 0 to Rec.Fields.Count - 1 do
        begin
          Fld := TASTRecordField(Rec.Fields[J]);
          BaseT := NormalizeTypeName(ResolveAliasType(Fld.TypeName));
          if Fld.BitWidth > 0 then
          begin
            if SameText(BaseT, 'Bool') then MaxTypeBits := 1
            else if SameText(BaseT, 'UInt8') or SameText(BaseT, 'Byte') then MaxTypeBits := 8
            else if SameText(BaseT, 'UInt16') then MaxTypeBits := 16
            else if SameText(BaseT, 'UInt32') then MaxTypeBits := 32
            else if SameText(BaseT, 'UInt64') then MaxTypeBits := 64
            else
            begin
              MaxTypeBits := 0;
              Error('E0967', Format('Bitfield "%s.%s" has unsupported type "%s"; bitfields must use Bool, UInt8, UInt16, UInt32, or UInt64',
                [Rec.Name, Fld.Name, Fld.TypeName]), Fld.Line, Fld.Col);
            end;
            if (Fld.BitWidth < 1) or (Fld.BitWidth > MaxTypeBits) then
              Error('E0967', Format('Bitfield "%s.%s" width %d exceeds base type "%s" capacity (%d bits)',
                [Rec.Name, Fld.Name, Fld.BitWidth, BaseT, MaxTypeBits]), Fld.Line, Fld.Col);
            if (Fld.BitWidth = 62) or (Fld.BitWidth = 63) then
              Error('E0967', Format('Bitfield "%s.%s" width %d is not supported for FPC/C99 ABI parity (valid UInt64 bitfield widths are 1..61 or 64); split into two smaller fields',
                [Rec.Name, Fld.Name, Fld.BitWidth]), Fld.Line, Fld.Col);
            Inc(TotalBits, Fld.BitWidth);
          end
          else
          begin
            if SameText(BaseT, 'Bool') then
              Error('E0967', Format('Field "%s.%s" of type Bool inside a bitfield packed record must specify ": 1" for FPC/C99 layout parity',
                [Rec.Name, Fld.Name]), Fld.Line, Fld.Col);
            if (TotalBits mod 8) <> 0 then
              Error('E0967', Format('Non-bitfield "%s.%s" starts at bit offset %d (not byte-aligned); add ": <width>" or %d padding bit(s) before it for FPC/C99 layout parity',
                [Rec.Name, Fld.Name, TotalBits, 8 - (TotalBits mod 8)]), Fld.Line, Fld.Col);
            if SameText(BaseT, 'UInt8') or SameText(BaseT, 'Byte') or SameText(BaseT, 'Int8') then FieldBits := 8
            else if SameText(BaseT, 'UInt16') or SameText(BaseT, 'Int16') then FieldBits := 16
            else if SameText(BaseT, 'UInt32') or SameText(BaseT, 'Int32') then FieldBits := 32
            else if SameText(BaseT, 'UInt64') or SameText(BaseT, 'Int64') then FieldBits := 64
            else
            begin
              FieldBits := 0;
              Error('E0967', Format('Non-bitfield "%s.%s" inside a bitfield packed record has unsupported type "%s"; use fixed-width integers (UInt8..UInt64, Int8..Int64)',
                [Rec.Name, Fld.Name, Fld.TypeName]), Fld.Line, Fld.Col);
            end;
            Inc(TotalBits, FieldBits);
          end;
        end;
        if (TotalBits = 0) or ((TotalBits mod 8) <> 0) then
          Error('E0967', Format('Packed bitfield record "%s" total width is %d bits (not a multiple of 8); add %d reserved padding bit(s) to reach %d bits (%d bytes)',
            [Rec.Name, TotalBits, 8 - (TotalBits mod 8), TotalBits + (8 - (TotalBits mod 8)), (TotalBits + (8 - (TotalBits mod 8))) div 8]), Rec.Line, Rec.Col);
      end;
      if FFreestanding then
        for J := 0 to Rec.Fields.Count - 1 do
          CheckFreestandingType(TASTRecordField(Rec.Fields[J]).TypeName, TASTRecordField(Rec.Fields[J]).Line, TASTRecordField(Rec.Fields[J]).Col);
      Sym := TSymbol.Create(Rec.Name, skType, Rec.Name, Rec.Line, Rec.Col, True, owNone, Rec);
      Sym.IsPublic := Rec.IsPublic;
      Sym.SourceModule := Rec.SourceModule;
      FSymbols.Define(Sym);
    end
    else if Node is TASTEnumDecl then
    begin
      Enm := TASTEnumDecl(Node);
      Sym := TSymbol.Create(Enm.Name, skType, Enm.Name, Enm.Line, Enm.Col, True, owNone, Enm);
      Sym.IsPublic := Enm.IsPublic;
      Sym.SourceModule := Enm.SourceModule;
      FSymbols.Define(Sym);
      for J := 0 to Enm.Variants.Count - 1 do
      begin
        VariantNode := TASTEnumVariant(Enm.Variants[J]);
        FSymbols.Define(TSymbol.Create(VariantNode.Name, skEnumVariant, Enm.Name, VariantNode.Line, VariantNode.Col, False, owNone, VariantNode));
      end;
    end
    else if Node is TASTArrayDecl then
    begin
      Arr := TASTArrayDecl(Node);
      if FFreestanding then
      begin
        if Arr.Dims.Count = 0 then
          Error('E0950', Format('Dynamic array type "%s" requires heap/RTL and is forbidden in --freestanding mode', [Arr.Name]), Arr.Line, Arr.Col);
        CheckFreestandingType(Arr.ElemType, Arr.Line, Arr.Col);
      end;
      Sym := TSymbol.Create(Arr.Name, skType, Arr.Name, Arr.Line, Arr.Col, True, owNone, Arr);
      Sym.IsPublic := Arr.IsPublic;
      Sym.SourceModule := Arr.SourceModule;
      FSymbols.Define(Sym);
    end
    else if Node is TASTSetDecl then
    begin
      SetD := TASTSetDecl(Node);
      Sym := TSymbol.Create(SetD.Name, skType, SetD.Name, SetD.Line, SetD.Col, True, owNone, SetD);
      Sym.IsPublic := SetD.IsPublic;
      Sym.SourceModule := SetD.SourceModule;
      FSymbols.Define(Sym);
      for J := 0 to SetD.Variants.Count - 1 do
      begin
        VariantNode := TASTEnumVariant(SetD.Variants[J]);
        FSymbols.Define(TSymbol.Create(VariantNode.Name, skEnumVariant, SetD.Name, VariantNode.Line, VariantNode.Col, False, owNone, VariantNode));
      end;
    end
    else if Node is TASTSubrangeDecl then
    begin
      SubR := TASTSubrangeDecl(Node);
      Sym := TSymbol.Create(SubR.Name, skType, SubR.Name, SubR.Line, SubR.Col, True, owNone, SubR);
      Sym.IsPublic := SubR.IsPublic;
      Sym.SourceModule := SubR.SourceModule;
      FSymbols.Define(Sym);
    end
    else if Node is TASTMapDecl then
    begin
      MapD := TASTMapDecl(Node);
      if FFreestanding then
        Error('E0950', Format('Map type "%s" requires heap/RTL and is forbidden in --freestanding mode', [MapD.Name]), MapD.Line, MapD.Col);
      Sym := TSymbol.Create(MapD.Name, skType, MapD.Name, MapD.Line, MapD.Col, True, owNone, MapD);
      Sym.IsPublic := MapD.IsPublic;
      Sym.SourceModule := MapD.SourceModule;
      FSymbols.Define(Sym);
    end
    else if Node is TASTTypeAliasDecl then
    begin
      if FFreestanding then
        CheckFreestandingType(TASTTypeAliasDecl(Node).TargetType, Node.Line, Node.Col);
      Sym := TSymbol.Create(TASTTypeAliasDecl(Node).Name, skType, TASTTypeAliasDecl(Node).Name, Node.Line, Node.Col, True, owNone, Node);
      Sym.IsPublic := Node.IsPublic;
      Sym.SourceModule := Node.SourceModule;
      FSymbols.Define(Sym);
    end;
  end;

  for I := 0 to AModule.ExternClasses.Count - 1 do
  begin
    ExtC := TASTExternClassDecl(AModule.ExternClasses[I]);
    Sym := TSymbol.Create(ExtC.Name, skType, ExtC.Name, ExtC.Line, ExtC.Col, True, owNone, ExtC);
    Sym.IsPublic := ExtC.IsPublic;
    Sym.SourceModule := ExtC.SourceModule;
    FSymbols.Define(Sym);
  end;
end;

function IsPolymorphicStdIntrinsic(Func: TASTFunction): Boolean;
begin
  Result := Assigned(Func) and
    (SameText(Func.Name, 'Abs') or SameText(Func.Name, 'Min') or
     SameText(Func.Name, 'Max') or SameText(Func.Name, 'Clamp') or
     SameText(Func.Name, 'AtomicLoad') or SameText(Func.Name, 'AtomicStore') or
     SameText(Func.Name, 'AtomicFetchAdd') or SameText(Func.Name, 'AtomicCompareExchange') or
     (Func.IsExtern and (Func.ExternLib = '') and
      (SameText(Func.Name, 'sin') or SameText(Func.Name, 'cos') or SameText(Func.Name, 'sqrt'))));
end;

procedure TDelSafeTypeChecker.RegisterFunctions(AModule: TASTModule);
var
  I: Integer;
  Func: TASTFunction;
  Sym, ExistingSym: TSymbol;
begin
  for I := 0 to AModule.Functions.Count - 1 do
  begin
    Func := TASTFunction(AModule.Functions[I]);
    ExistingSym := FSymbols.Resolve(Func.Name);
    // Preserve polymorphic built-in intrinsics in SymbolTable (Line = 0, Node = nil)
    if Assigned(ExistingSym) and (ExistingSym.Kind = skFunction) and
       (ExistingSym.Line = 0) and (ExistingSym.Node = nil) and
       IsPolymorphicStdIntrinsic(Func) then
      Continue;
    Sym := TSymbol.Create(Func.Name, skFunction, Func.ReturnType, Func.Line, Func.Col, False, owNone, Func);
    Sym.IsPublic := Func.IsPublic;
    Sym.SourceModule := Func.SourceModule;
    FSymbols.Define(Sym);
  end;
end;

function TDelSafeTypeChecker.IsUninitSafeType(const ATypeName: string; Depth: Integer): Boolean;
var
  T, LowT, ElemT: string;
  IsFixed: Boolean;
  DimN, I: Integer;
  Sym: TSymbol;
  RecDecl: TASTRecordDecl;
  EnmDecl: TASTEnumDecl;
  VariantNode: TASTEnumVariant;
begin
  Result := False;
  if Depth > 16 then Exit;
  T := Trim(ResolveAliasType(ATypeName));
  LowT := LowerCase(T);

  // Reject managed, Drop, or tagged-union types whose bits must be initialized
  if (LowT = 'string') or (Pos('box<', LowT) = 1) or (Pos('array of ', LowT) = 1) or
     (Pos('map[', LowT) = 1) or (Pos('task<', LowT) = 1) or (Pos('channel<', LowT) = 1) or
     (Pos('mutex<', LowT) = 1) or (Pos('option<', LowT) = 1) or (Pos('result<', LowT) = 1) or
     (Pos('atomic', LowT) = 1) then
    Exit(False);

  // Scalars, pointers, spans, sets, subranges
  if (LowT = 'int8') or (LowT = 'int16') or (LowT = 'int32') or (LowT = 'int64') or
     (LowT = 'uint8') or (LowT = 'uint16') or (LowT = 'uint32') or (LowT = 'uint64') or
     (LowT = 'byte') or (LowT = 'word') or (LowT = 'isize') or (LowT = 'usize') or
     (LowT = 'float32') or (LowT = 'float64') or (LowT = 'bool') or (LowT = 'char') or
     (LowT = 'cchar') or (LowT = 'cshort') or (LowT = 'cint') or (LowT = 'cuint') or
     (LowT = 'clong') or (LowT = 'culong') or (LowT = 'pointer') or (LowT = 'cstr') or
     ((Length(T) > 0) and (T[1] = '^')) or (Pos('span<', LowT) = 1) or
     (Pos('readonlyspan<', LowT) = 1) or (Pos('set of ', LowT) = 1) then
    Exit(True);

  // Fixed arrays
  if IsArrayType(T, ElemT, IsFixed, DimN) and IsFixed then
    Exit(IsUninitSafeType(ElemT, Depth + 1));

  Sym := FSymbols.ResolveTypeSymbol(T);
  if not Assigned(Sym) then Exit(False);

  if Sym.Node is TASTSubrangeDecl then
    Exit(True);
  if Sym.Node is TASTSetDecl then
    Exit(True);
  if Sym.Node is TASTEnumDecl then
  begin
    EnmDecl := TASTEnumDecl(Sym.Node);
    for I := 0 to EnmDecl.Variants.Count - 1 do
    begin
      VariantNode := TASTEnumVariant(EnmDecl.Variants[I]);
      if VariantNode.Fields.Count > 0 then
        Exit(False);
    end;
    Exit(True);
  end;
  if Sym.Node is TASTRecordDecl then
  begin
    RecDecl := TASTRecordDecl(Sym.Node);
    if TypeImplementsTrait(RecDecl.Name, 'Drop') then
      Exit(False);
    for I := 0 to RecDecl.Fields.Count - 1 do
      if not IsUninitSafeType(TASTRecordField(RecDecl.Fields[I]).TypeName, Depth + 1) then
        Exit(False);
    Exit(True);
  end;
end;

procedure TDelSafeTypeChecker.CheckVarDecl(VarDecl: TASTVarDecl);
var
  VarInitType, ElemType, KindLabel: string;
  IsFixed: Boolean;
  DimN, I: Integer;
  Sym, GlobalSym: TSymbol;
  RecDecl: TASTRecordDecl;
  EmptyB: TConstBindingArray;
  InitIv: TIntInterval;
begin
  if VarDecl.TypeName = '' then
  begin
    if not Assigned(VarDecl.InitialExpr) then
      Error('E0282', Format('Variable "%s" requires an explicit type or an initializer expression', [VarDecl.Name]), VarDecl.Line, VarDecl.Col);
    VarInitType := CheckExpr(VarDecl.InitialExpr);
    if VarDecl.InitialExpr is TASTSetLiteralExpr then
      VarDecl.TypeName := 'array of ' + InferArrayLiteralElemType(TASTSetLiteralExpr(VarDecl.InitialExpr))
    else if VarDecl.InitialExpr is TASTMapLiteralExpr then
    begin
      if VarInitType = 'MapLiteral' then
        Error('E0282', Format('Cannot infer types for empty map "[:]" on "%s"; declare "map[K]V" explicitly', [VarDecl.Name]), VarDecl.Line, VarDecl.Col);
      VarDecl.TypeName := VarInitType;
    end
    else if VarInitType = 'IntLiteral' then
      VarDecl.TypeName := 'Int32'
    else if VarInitType = 'FloatLiteral' then
      VarDecl.TypeName := 'Float64'
    else if VarInitType = 'Option<IntLiteral>' then
      VarDecl.TypeName := 'Option<Int32>'
    else if VarInitType = 'Option<FloatLiteral>' then
      VarDecl.TypeName := 'Option<Float64>'
    else if VarInitType = 'NilLiteral' then
      Error('E0282', Format('Cannot infer type of "%s" from "nil" alone; declare the type explicitly', [VarDecl.Name]), VarDecl.Line, VarDecl.Col)
    else
      VarDecl.TypeName := VarInitType;
  end
  else
    VarInitType := '';

  VarDecl.TypeName := NormalizeTypeName(VarDecl.TypeName);

  if not FSymbols.ResolveType(VarDecl.TypeName) then
    Error('E0412', Format('Type "%s" of variable "%s" not found', [VarDecl.TypeName, VarDecl.Name]), VarDecl.Line, VarDecl.Col);
  CheckFreestandingType(VarDecl.TypeName, VarDecl.Line, VarDecl.Col);

  if VarDecl.IsUninit and (not IsUninitSafeType(VarDecl.TypeName)) then
    Error('E0308', Format('@uninit cannot be applied to managed or Drop type "%s" on variable "%s"; initialize it explicitly instead', [VarDecl.TypeName, VarDecl.Name]), VarDecl.Line, VarDecl.Col);

  if VarDecl.ExpectedTupleArity > 0 then
  begin
    Sym := FSymbols.ResolveTypeSymbol(ResolveAliasType(VarDecl.TypeName));
    if (not Assigned(Sym)) or (not (Sym.Node is TASTRecordDecl)) or (Pos('Tuple', TASTRecordDecl(Sym.Node).Name) <> 1) then
      Error('E0308', Format('Cannot destructure non-tuple type "%s"', [VarDecl.TypeName]), VarDecl.Line, VarDecl.Col);
    RecDecl := TASTRecordDecl(Sym.Node);
    if RecDecl.Fields.Count <> VarDecl.ExpectedTupleArity then
      Error('E0308', Format('Tuple destructuring expects %d element(s), but tuple has %d',
        [VarDecl.ExpectedTupleArity, RecDecl.Fields.Count]), VarDecl.Line, VarDecl.Col);
  end;

  if Assigned(VarDecl.InitialExpr) then
  begin
    AnnotateMonadExpr(VarDecl.InitialExpr, VarDecl.TypeName);
    if VarInitType = '' then
      VarInitType := CheckExpr(VarDecl.InitialExpr);
    AnnotateMonadExpr(VarDecl.InitialExpr, VarDecl.TypeName);
    if (VarDecl.InitialExpr is TASTSetLiteralExpr) and (not IsSetType(VarDecl.TypeName)) and
       IsArrayType(VarDecl.TypeName, ElemType, IsFixed, DimN) then
    begin
      for I := 0 to TASTSetLiteralExpr(VarDecl.InitialExpr).Elements.Count - 1 do
      begin
        AnnotateMonadExpr(TASTExpr(TASTSetLiteralExpr(VarDecl.InitialExpr).Elements[I]), ElemType);
        if not TypesAreCompatible(ElemType, CheckExpr(TASTExpr(TASTSetLiteralExpr(VarDecl.InitialExpr).Elements[I]))) then
          Error('E0308', Format('Array literal element %d is incompatible with "%s"', [I + 1, ElemType]), VarDecl.Line, VarDecl.Col);
      end;
    end
    else if not TypesAreCompatible(VarDecl.TypeName, VarInitType) then
    begin
      if Assigned(VarDecl.InitialExpr) and (VarDecl.InitialExpr.Line > 0) then
        Error('E0308', Format('Initializer for "%s" expects "%s", but got "%s"',
          [VarDecl.Name, VarDecl.TypeName, VarInitType]), VarDecl.InitialExpr.Line, VarDecl.InitialExpr.Col)
      else
        Error('E0308', Format('Initializer for "%s" expects "%s", but got "%s"',
          [VarDecl.Name, VarDecl.TypeName, VarInitType]), VarDecl.Line, VarDecl.Col);
    end;
    if (not Assigned(FCurrentFunction)) or ((FCurrentFunction.GenericParams.Count = 0) and (FCurrentFunction.GenericParam = '')) then
      CheckSubrangeBounds(VarDecl.TypeName, VarDecl.InitialExpr, VarDecl.Line, VarDecl.Col);
    if IsIntegerType(VarDecl.TypeName) then
    begin
      SetLength(EmptyB, 0);
      if TryEvalIntInterval(VarDecl.InitialExpr, InitIv, EmptyB) and InitIv.HasBounds then
        SetVarInterval(VarDecl.Name, InitIv);
    end;
  end;

  if (FCurrentFunction = nil) and (FSymbols.CurrentScope <> FSymbols.GlobalScope) then
  begin
    GlobalSym := FSymbols.GlobalScope.ResolveLocal(VarDecl.Name);
    if Assigned(GlobalSym) and (GlobalSym.SourceModule = '') and
       ((GlobalSym.Line > 0) or Assigned(GlobalSym.Node)) and
       (GlobalSym.Kind in [skType, skFunction, skConstant, skVariable]) then
    begin
      case GlobalSym.Kind of
        skType:     KindLabel := 'type';
        skFunction: KindLabel := 'routine';
        skConstant: KindLabel := 'constant';
        skVariable: KindLabel := 'module variable';
      else
        KindLabel := 'symbol';
      end;
      Error('E0428', Format('Identifier "%s" in program block collides case-insensitively with %s "%s" declared at line %d (rename one of them for Free Pascal backend compatibility)',
        [VarDecl.Name, KindLabel, GlobalSym.Name, GlobalSym.Line]), VarDecl.Line, VarDecl.Col);
    end;
  end;

  Sym := TSymbol.Create(VarDecl.Name, skVariable, VarDecl.TypeName, VarDecl.Line, VarDecl.Col, VarDecl.IsMutable);
  Sym.IsPublic := VarDecl.IsPublic;
  Sym.SourceModule := VarDecl.SourceModule;
  FSymbols.Define(Sym);
end;

function StmtListAlwaysReturns(Stmts: TASTNodeList): Boolean;
var
  I, K: Integer;
  S: TASTStmt;
  IfS: TASTIfStmt;
  MS: TASTMatchStmt;
  AllCasesRet: Boolean;
begin
  Result := False;
  if not Assigned(Stmts) then Exit;
  for I := 0 to Stmts.Count - 1 do
  begin
    S := TASTStmt(Stmts[I]);
    if (S is TASTReturnStmt) or (S is TASTRaiseStmt) then
      Exit(True)
    else if S is TASTIfStmt then
    begin
      IfS := TASTIfStmt(S);
      if (IfS.ElseBranch.Count > 0) and
         StmtListAlwaysReturns(IfS.ThenBranch) and
         StmtListAlwaysReturns(IfS.ElseBranch) then
        Exit(True);
    end
    else if S is TASTMatchStmt then
    begin
      MS := TASTMatchStmt(S);
      if MS.Cases.Count > 0 then
      begin
        AllCasesRet := True;
        for K := 0 to MS.Cases.Count - 1 do
        begin
          if not StmtListAlwaysReturns(TASTMatchCase(MS.Cases[K]).Body) then
          begin
            AllCasesRet := False;
            Break;
          end;
        end;
        if AllCasesRet then Exit(True);
      end;
    end
    else if S is TASTUnsafeStmt then
    begin
      if StmtListAlwaysReturns(TASTUnsafeStmt(S).Body) then Exit(True);
    end
    else if S is TASTTryStmt then
    begin
      if StmtListAlwaysReturns(TASTTryStmt(S).TryBody) and
         ((TASTTryStmt(S).ExceptBody.Count = 0) or StmtListAlwaysReturns(TASTTryStmt(S).ExceptBody)) then
        Exit(True);
    end;
  end;
end;

procedure TDelSafeTypeChecker.CheckFunction(Func: TASTFunction);
var
  I, J: Integer;
  Param: TASTParam;
  EmptyReqBindings: TConstBindingArray;
  ParamIv: TIntInterval;
  ReqConstBool: Boolean;
begin
  FCurrentFunction := Func;
  if FFreestanding and Func.IsAsync then
    Error('E0950', Format('"async" routine "%s" requires OS threading/runtime and is forbidden in --freestanding mode', [Func.Name]), Func.Line, Func.Col);
  if FFreestanding and Func.IsExtern and (Func.ExternLib <> '') and (Func.ExternAbi <> 'asm') and
     (LowerCase(ExtractFileExt(Func.ExternLib)) <> '.a') and (LowerCase(ExtractFileExt(Func.ExternLib)) <> '.lib') and
     (not SameText(Func.ExternLib, 'static')) then
    Error('E0950', Format('External dynamic library "%s" on "%s" is forbidden in --freestanding mode', [Func.ExternLib, Func.Name]), Func.Line, Func.Col);
  if Func.IsVariadic then
  begin
    if not (Func.IsExtern and (Func.ExternAbi = 'c')) then
      Error('E0308', Format('Variadic "..." parameters are only supported on "extern c" declarations (routine "%s")', [Func.Name]), Func.Line, Func.Col);
    if Func.Params.Count = 0 then
      Error('E0061', Format('Variadic "extern c" declaration "%s" requires at least one fixed parameter before "..."', [Func.Name]), Func.Line, Func.Col);
  end;
  if Func.IsNoReturn and (not Func.IsProcedure) and (not SameText(Func.ReturnType, 'Void')) then
    Error('E0308', Format('"@noreturn" can only be applied to procedures (got return type "%s" on "%s")', [Func.ReturnType, Func.Name]), Func.Line, Func.Col);
  if Func.IsNaked then
  begin
    if Func.IsAsync then
      Error('E0308', Format('"@naked" cannot be combined with "async" on "%s"', [Func.Name]), Func.Line, Func.Col);
    if Func.LocalVars.Count > 0 then
      Error('E0308', Format('"@naked" routine "%s" cannot declare local variables', [Func.Name]), Func.Line, Func.Col);
    if (Func.Requires.Count > 0) or (Func.Ensures.Count > 0) then
      Error('E0308', Format('"@naked" routine "%s" cannot declare contracts', [Func.Name]), Func.Line, Func.Col);
    if not Func.IsExtern then
    begin
      for I := 0 to Func.Body.Count - 1 do
        if not (TObject(Func.Body[I]) is TASTAsmStmt) then
          Error('E0308', Format('"@naked" routine "%s" may only contain inline "asm ... end asm;" blocks', [Func.Name]),
            TASTNode(Func.Body[I]).Line, TASTNode(Func.Body[I]).Col);
    end;
  end;
  FSymbols.EnterScope;
  SetLength(FVarIntervals, 0);
  try
    if (Func.GenericParams.Count = 0) and (Func.GenericParam = '') then
      Func.ReturnType := NormalizeTypeName(Func.ReturnType);
    if (not Func.IsProcedure) and (Func.GenericParams.Count = 0) and (Func.GenericParam = '') then
    begin
      CheckFreestandingType(Func.ReturnType, Func.Line, Func.Col);
      if Func.IsExport or (Func.IsExtern and (Func.ExternAbi = 'c')) or Func.IsCdecl then
        CheckCAbiBoundaryType(Func.ReturnType, Func.Name, Func.Line, Func.Col);
    end;

    if (not Func.IsProcedure) and ((Func.ReturnType = '') or SameText(Func.ReturnType, 'Void')) then
      Error('E0308', Format('Function "%s" must declare a non-Void return type (use "procedure" instead)', [Func.Name]), Func.Line, Func.Col);

    // Register parameters in function scope
    for I := 0 to Func.Params.Count - 1 do
    begin
      try
        Param := TASTParam(Func.Params[I]);
        if (Func.GenericParams.Count = 0) and (Func.GenericParam = '') then
          Param.TypeName := NormalizeTypeName(Param.TypeName);
        if not FSymbols.ResolveType(Param.TypeName) then
          Error('E0412', Format('Type "%s" of parameter "%s" not found', [Param.TypeName, Param.Name]), Param.Line, Param.Col);
        if (Func.GenericParams.Count = 0) and (Func.GenericParam = '') then
        begin
          CheckFreestandingType(Param.TypeName, Param.Line, Param.Col);
          if Func.IsExport or (Func.IsExtern and (Func.ExternAbi = 'c')) or Func.IsCdecl then
            CheckCAbiBoundaryType(Param.TypeName, Func.Name, Param.Line, Param.Col);
        end;
        FSymbols.Define(TSymbol.Create(Param.Name, skVariable, Param.TypeName, Param.Line, Param.Col, Param.Ownership in [owMutBorrow, owOut], Param.Ownership));
      except
        on E: EDelSafeTypeError do
        begin
          if not Assigned(FDiagnostics) then raise;
          RecordTypeError(E);
          if FDiagnostics.IsFull then Exit;
        end;
      end;
    end;

    // Require contracts
    for I := 0 to Func.Requires.Count - 1 do
    begin
      try
        if CheckExpr(TASTExpr(Func.Requires[I])) <> 'Bool' then
          Error('E0308', '"require" contract expression must be of type Bool', Func.Line, Func.Col);
        if (Func.GenericParams.Count = 0) and (Func.GenericParam = '') then
        begin
          SetLength(EmptyReqBindings, Func.Params.Count);
          for J := 0 to Func.Params.Count - 1 do
          begin
            EmptyReqBindings[J].Name := TASTParam(Func.Params[J]).Name;
            EmptyReqBindings[J].IsKnown := False;
            EmptyReqBindings[J].IsBool := False;
            EmptyReqBindings[J].IntVal := 0;
            EmptyReqBindings[J].BoolVal := False;
            EmptyReqBindings[J].HasInterval := TryGetTypeInterval(TASTParam(Func.Params[J]).TypeName, ParamIv);
            EmptyReqBindings[J].MinVal := ParamIv.MinVal;
            EmptyReqBindings[J].MaxVal := ParamIv.MaxVal;
          end;
          if TryEvalConstBool(TASTExpr(Func.Requires[I]), ReqConstBool, EmptyReqBindings) and (not ReqConstBool) then
            Error('E0133', Format('Unsatisfiable contract "require" on "%s": condition is statically always false',
              [Func.Name]), TASTExpr(Func.Requires[I]).Line, TASTExpr(Func.Requires[I]).Col);
          ApplyConditionNarrowing(TASTExpr(Func.Requires[I]), False);
        end;
      except
        on E: EDelSafeTypeError do
        begin
          if not Assigned(FDiagnostics) then raise;
          RecordTypeError(E);
          if FDiagnostics.IsFull then Exit;
        end;
      end;
    end;

    // Ensure contracts (with access to special "result" variable when non-Void)
    if Func.Ensures.Count > 0 then
    begin
      FSymbols.EnterScope;
      try
        if (not Func.IsProcedure) and (Func.ReturnType <> '') and (not SameText(Func.ReturnType, 'Void')) then
          FSymbols.Define(TSymbol.Create('result', skVariable, Func.ReturnType, Func.Line, Func.Col, False));
        for I := 0 to Func.Ensures.Count - 1 do
        begin
          try
            if CheckExpr(TASTExpr(Func.Ensures[I])) <> 'Bool' then
              Error('E0308', '"ensure" contract expression must be of type Bool', Func.Line, Func.Col);
          except
            on E: EDelSafeTypeError do
            begin
              if not Assigned(FDiagnostics) then raise;
              RecordTypeError(E);
              if FDiagnostics.IsFull then Exit;
            end;
          end;
        end;
      finally
        FSymbols.LeaveScope;
      end;
    end;

    // Extern functions have no body or local variables
    if Func.IsExtern then
      Exit;

    // Register local variables
    for I := 0 to Func.LocalVars.Count - 1 do
    begin
      try
        CheckVarDecl(TASTVarDecl(Func.LocalVars[I]));
      except
        on E: EDelSafeTypeError do
        begin
          if not Assigned(FDiagnostics) then raise;
          RecordTypeError(E);
          if FDiagnostics.IsFull then Exit;
        end;
      end;
    end;

    // Type-check function body
    for I := 0 to Func.Body.Count - 1 do
    begin
      try
        CheckStmt(TASTStmt(Func.Body[I]));
      except
        on E: EDelSafeTypeError do
        begin
          if not Assigned(FDiagnostics) then raise;
          RecordTypeError(E);
          if FDiagnostics.IsFull then Exit;
        end;
      end;
    end;

    // Verify guaranteed return on all paths for functions (not procedures / templates)
    if (not Func.IsProcedure) and (Func.GenericParams.Count = 0) and (Func.GenericParam = '') and (not StmtListAlwaysReturns(Func.Body)) then
    begin
      try
        Error('E0308', Format('Not all code paths in function "%s" return a value of type "%s"',
          [Func.Name, Func.ReturnType]), Func.Line, Func.Col);
      except
        on E: EDelSafeTypeError do
        begin
          if not Assigned(FDiagnostics) then raise;
          RecordTypeError(E);
        end;
      end;
    end;
  finally
    SetLength(FVarIntervals, 0);
    FSymbols.LeaveScope;
    FCurrentFunction := nil;
  end;
end;

procedure TDelSafeTypeChecker.CheckProgramBlock(Prog: TASTProgramBlock);
var
  I: Integer;
begin
  FSymbols.EnterScope;
  SetLength(FVarIntervals, 0);
  try
    for I := 0 to Prog.LocalVars.Count - 1 do
    begin
      try
        CheckVarDecl(TASTVarDecl(Prog.LocalVars[I]));
      except
        on E: EDelSafeTypeError do
        begin
          if not Assigned(FDiagnostics) then raise;
          RecordTypeError(E);
          if FDiagnostics.IsFull then Exit;
        end;
      end;
    end;

    for I := 0 to Prog.Body.Count - 1 do
    begin
      try
        CheckStmt(TASTStmt(Prog.Body[I]));
      except
        on E: EDelSafeTypeError do
        begin
          if not Assigned(FDiagnostics) then raise;
          RecordTypeError(E);
          if FDiagnostics.IsFull then Exit;
        end;
      end;
    end;
  finally
    SetLength(FVarIntervals, 0);
    FSymbols.LeaveScope;
  end;
end;

procedure TDelSafeTypeChecker.RegisterTraits(AModule: TASTModule);
var
  I: Integer;
  Trait: TASTTraitDecl;
  Sym, ExistingSym: TSymbol;
begin
  for I := 0 to AModule.Traits.Count - 1 do
  begin
    Trait := TASTTraitDecl(AModule.Traits[I]);
    ExistingSym := FSymbols.ResolveTrait(Trait.Name);
    if Assigned(ExistingSym) and (ExistingSym.Kind = skTrait) then
      Continue;
    Sym := TSymbol.Create(Trait.Name, skTrait, Trait.Name, Trait.Line, Trait.Col, False, owNone, Trait);
    Sym.IsPublic := Trait.IsPublic;
    Sym.SourceModule := Trait.SourceModule;
    FSymbols.Define(Sym);
  end;
end;

procedure TDelSafeTypeChecker.RegisterImpls(AModule: TASTModule);
var
  I, TM, IM, P: Integer;
  Impl: TASTImplDecl;
  SymTrait, SymType: TSymbol;
  TraitDecl: TASTTraitDecl;
  TraitMethod, ImplMethod: TASTFunction;
  Found: Boolean;
  ExpectedParamType, ExpectedRetType: string;
  MangledName: string;
  Info: PTraitImplInfo;
begin
  for I := 0 to AModule.Impls.Count - 1 do
  begin
    Impl := TASTImplDecl(AModule.Impls[I]);

    SymType := FSymbols.Resolve(Impl.TargetTypeName);
    if (not Assigned(SymType)) or (SymType.Kind <> skType) then
      Error('E0425', Format('Type "%s" not found', [Impl.TargetTypeName]), Impl.Line, Impl.Col);

    TraitDecl := nil;
    if Impl.TraitName <> '' then
    begin
      SymTrait := FSymbols.ResolveTrait(Impl.TraitName);
      if (not Assigned(SymTrait)) or (SymTrait.Kind <> skTrait) then
      begin
        if SameText(Impl.TraitName, 'Drop') then
        begin
          Found := False;
          for IM := 0 to Impl.Methods.Count - 1 do
          begin
            ImplMethod := TASTFunction(Impl.Methods[IM]);
            if SameText(ImplMethod.Name, 'Drop') then
            begin
              Found := True;
              if ImplMethod.Params.Count <> 1 then
                Error('E0053', Format('Method "Drop" on "%s" must take exactly 1 parameter (self)', [Impl.TargetTypeName]), ImplMethod.Line, ImplMethod.Col);
              if (ImplMethod.ReturnType <> '') and (not SameText(ImplMethod.ReturnType, 'Void')) then
                Error('E0053', Format('Method "Drop" on "%s" must not return a value', [Impl.TargetTypeName]), ImplMethod.Line, ImplMethod.Col);
            end;
          end;
          if not Found then
            Error('E0046', Format('Type "%s" does not implement required method "Drop" of trait "Drop"', [Impl.TargetTypeName]), Impl.Line, Impl.Col);
        end
        else
          Error('E0425', Format('Trait "%s" not found', [Impl.TraitName]), Impl.Line, Impl.Col);
      end
      else
      begin
        TraitDecl := TASTTraitDecl(SymTrait.Node);

        // Completeness check: were all trait methods implemented?
        for TM := 0 to TraitDecl.Methods.Count - 1 do
        begin
          TraitMethod := TASTFunction(TraitDecl.Methods[TM]);
          Found := False;
          for IM := 0 to Impl.Methods.Count - 1 do
          begin
            if SameText(TASTFunction(Impl.Methods[IM]).Name, TraitMethod.Name) then
            begin
              Found := True;
              Break;
            end;
          end;
          if not Found then
            Error('E0046', Format('Type "%s" does not implement required method "%s" of trait "%s"',
              [Impl.TargetTypeName, TraitMethod.Name, Impl.TraitName]), Impl.Line, Impl.Col);
        end;
      end;
    end;

    // Signature validation and method registration
    for IM := 0 to Impl.Methods.Count - 1 do
    begin
      ImplMethod := TASTFunction(Impl.Methods[IM]);
      if SameText(ImplMethod.ReturnType, 'Self') then
        ImplMethod.ReturnType := Impl.TargetTypeName;

      if Assigned(TraitDecl) then
      begin
        TraitMethod := nil;
        for TM := 0 to TraitDecl.Methods.Count - 1 do
        begin
          if SameText(TASTFunction(TraitDecl.Methods[TM]).Name, ImplMethod.Name) then
          begin
            TraitMethod := TASTFunction(TraitDecl.Methods[TM]);
            Break;
          end;
        end;

        if Assigned(TraitMethod) then
        begin
          // Check parameters
          if ImplMethod.Params.Count <> TraitMethod.Params.Count then
            Error('E0053', Format('Method "%s" signature on "%s" mismatches trait "%s" definition (parameter count mismatch: expected %d, got %d)',
              [ImplMethod.Name, Impl.TargetTypeName, Impl.TraitName, TraitMethod.Params.Count, ImplMethod.Params.Count]), ImplMethod.Line, ImplMethod.Col);

          // Check return type
          ExpectedRetType := TraitMethod.ReturnType;
          if SameText(ExpectedRetType, 'Self') then
            ExpectedRetType := Impl.TargetTypeName;

          if not SameText(ImplMethod.ReturnType, ExpectedRetType) then
            Error('E0053', Format('Method "%s" signature on "%s" mismatches trait "%s" definition (return type mismatch: expected "%s", got "%s")',
              [ImplMethod.Name, Impl.TargetTypeName, Impl.TraitName, ExpectedRetType, ImplMethod.ReturnType]), ImplMethod.Line, ImplMethod.Col);

          for P := 0 to TraitMethod.Params.Count - 1 do
          begin
            ExpectedParamType := TASTParam(TraitMethod.Params[P]).TypeName;
            if SameText(ExpectedParamType, 'Self') then
              ExpectedParamType := Impl.TargetTypeName;

            if not SameText(ExpectedParamType, TASTParam(ImplMethod.Params[P]).TypeName) then
              Error('E0053', Format('Method "%s" signature on "%s" mismatches trait "%s" definition for parameter "%s" (expected "%s", got "%s")',
                [ImplMethod.Name, Impl.TargetTypeName, Impl.TraitName, TASTParam(ImplMethod.Params[P]).Name, ExpectedParamType, TASTParam(ImplMethod.Params[P]).TypeName]), ImplMethod.Line, ImplMethod.Col);
          end;
        end;
      end;

      // Canonical method name mangling for static dispatch
      MangledName := Impl.TargetTypeName + '_' + ImplMethod.Name;
      ImplMethod.OriginalName := ImplMethod.Name;
      ImplMethod.Name := MangledName;

      // Register trait (or inherent impl) implementation for lookup
      New(Info);
      Info^.TargetType := Impl.TargetTypeName;
      Info^.TraitName := Impl.TraitName;
      Info^.OriginalMethod := ImplMethod.OriginalName;
      Info^.MangledMethod := MangledName;
      FTraitImpls.Add(Info);

      // Add method to AModule.Functions for checking and emission (registered by RegisterFunctions)
      AModule.Functions.Add(ImplMethod);
    end;

    // Detach nodes from Impl.Methods to avoid double-free when freeing the module
    while Impl.Methods.Count > 0 do
      Impl.Methods.Extract(Impl.Methods[0]);
  end;
end;

function TDelSafeTypeChecker.TypeImplementsTrait(const ATypeName, ATraitName: string): Boolean;
var
  I: Integer;
  Info: PTraitImplInfo;
begin
  for I := 0 to FTraitImpls.Count - 1 do
  begin
    Info := PTraitImplInfo(FTraitImpls[I]);
    if SameText(Info^.TargetType, ATypeName) and SameText(Info^.TraitName, ATraitName) then
      Exit(True);
  end;
  Result := False;
end;

function TDelSafeTypeChecker.FindTraitMethod(const ATypeName, AMethodName: string): string;
var
  I: Integer;
  Info: PTraitImplInfo;
begin
  for I := 0 to FTraitImpls.Count - 1 do
  begin
    Info := PTraitImplInfo(FTraitImpls[I]);
    if SameText(Info^.TargetType, ATypeName) and SameText(Info^.OriginalMethod, AMethodName) then
      Exit(Info^.MangledMethod);
  end;
  Result := '';
end;

function TDelSafeTypeChecker.HasAnyTraitMethodNamed(const AMethodName: string): Boolean;
var
  I: Integer;
  Info: PTraitImplInfo;
begin
  for I := 0 to FTraitImpls.Count - 1 do
  begin
    Info := PTraitImplInfo(FTraitImpls[I]);
    if SameText(Info^.OriginalMethod, AMethodName) then
      Exit(True);
  end;
  Result := False;
end;

procedure TDelSafeTypeChecker.SubstituteGenericInExpr(Expr: TASTExpr; GenericParams, ConcreteArgs: TStringList);
var
  I: Integer;
  CallE: TASTCallExpr;
  ME: TASTMatchExpr;
  CaseN: TASTMatchCase;
begin
  if not Assigned(Expr) then Exit;
  if Expr is TASTMemberAccessExpr then
    SubstituteGenericInExpr(TASTMemberAccessExpr(Expr).Target, GenericParams, ConcreteArgs)
  else if Expr is TASTBinaryExpr then
  begin
    SubstituteGenericInExpr(TASTBinaryExpr(Expr).Left, GenericParams, ConcreteArgs);
    SubstituteGenericInExpr(TASTBinaryExpr(Expr).Right, GenericParams, ConcreteArgs);
  end
  else if Expr is TASTUnaryExpr then
    SubstituteGenericInExpr(TASTUnaryExpr(Expr).Expr, GenericParams, ConcreteArgs)
  else if Expr is TASTCastExpr then
  begin
    SubstituteGenericInExpr(TASTCastExpr(Expr).Expr, GenericParams, ConcreteArgs);
    TASTCastExpr(Expr).TargetType := NormalizeTypeName(SubstituteGenericType(TASTCastExpr(Expr).TargetType, GenericParams, ConcreteArgs));
  end
  else if Expr is TASTAwaitExpr then
    SubstituteGenericInExpr(TASTAwaitExpr(Expr).Expr, GenericParams, ConcreteArgs)
  else if Expr is TASTSpawnExpr then
    SubstituteGenericInExpr(TASTSpawnExpr(Expr).CallExpr, GenericParams, ConcreteArgs)
  else if Expr is TASTCallExpr then
  begin
    CallE := TASTCallExpr(Expr);
    if Assigned(CallE.CalleeExpr) then
      SubstituteGenericInExpr(CallE.CalleeExpr, GenericParams, ConcreteArgs);
    for I := 0 to CallE.GenericArgs.Count - 1 do
      CallE.GenericArgs[I] := NormalizeTypeName(SubstituteGenericType(CallE.GenericArgs[I], GenericParams, ConcreteArgs));
    if (SameText(CallE.Callee, 'Default') or SameText(CallE.Callee, 'SizeOf') or
        SameText(CallE.Callee, 'AlignOf') or SameText(CallE.Callee, 'OffsetOf')) and
       (CallE.Args.Count > 0) and (TASTCallArg(CallE.Args[0]).Expr is TASTIdentifierExpr) then
    begin
      TASTIdentifierExpr(TASTCallArg(CallE.Args[0]).Expr).Name :=
        NormalizeTypeName(SubstituteGenericType(TASTIdentifierExpr(TASTCallArg(CallE.Args[0]).Expr).Name, GenericParams, ConcreteArgs));
    end;
    for I := 0 to CallE.Args.Count - 1 do
      SubstituteGenericInExpr(TASTCallArg(CallE.Args[I]).Expr, GenericParams, ConcreteArgs);
  end
  else if Expr is TASTIndexExpr then
  begin
    SubstituteGenericInExpr(TASTIndexExpr(Expr).Target, GenericParams, ConcreteArgs);
    for I := 0 to TASTIndexExpr(Expr).Indices.Count - 1 do
      SubstituteGenericInExpr(TASTExpr(TASTIndexExpr(Expr).Indices[I]), GenericParams, ConcreteArgs);
  end
  else if Expr is TASTSetLiteralExpr then
  begin
    for I := 0 to TASTSetLiteralExpr(Expr).Elements.Count - 1 do
      SubstituteGenericInExpr(TASTExpr(TASTSetLiteralExpr(Expr).Elements[I]), GenericParams, ConcreteArgs);
  end
  else if Expr is TASTMapLiteralExpr then
  begin
    for I := 0 to TASTMapLiteralExpr(Expr).Keys.Count - 1 do
    begin
      SubstituteGenericInExpr(TASTExpr(TASTMapLiteralExpr(Expr).Keys[I]), GenericParams, ConcreteArgs);
      SubstituteGenericInExpr(TASTExpr(TASTMapLiteralExpr(Expr).Values[I]), GenericParams, ConcreteArgs);
    end;
  end
  else if Expr is TASTIfExpr then
  begin
    SubstituteGenericInExpr(TASTIfExpr(Expr).Condition, GenericParams, ConcreteArgs);
    SubstituteGenericInExpr(TASTIfExpr(Expr).ThenExpr, GenericParams, ConcreteArgs);
    SubstituteGenericInExpr(TASTIfExpr(Expr).ElseExpr, GenericParams, ConcreteArgs);
  end
  else if Expr is TASTMatchExpr then
  begin
    ME := TASTMatchExpr(Expr);
    SubstituteGenericInExpr(ME.Expr, GenericParams, ConcreteArgs);
    for I := 0 to ME.Cases.Count - 1 do
    begin
      CaseN := TASTMatchCase(ME.Cases[I]);
      SubstituteGenericInExpr(CaseN.Guard, GenericParams, ConcreteArgs);
      SubstituteGenericInExpr(CaseN.ValueExpr, GenericParams, ConcreteArgs);
    end;
  end
  else if Expr is TASTTupleLiteralExpr then
  begin
    for I := 0 to TASTTupleLiteralExpr(Expr).Elements.Count - 1 do
      SubstituteGenericInExpr(TASTExpr(TASTTupleLiteralExpr(Expr).Elements[I]), GenericParams, ConcreteArgs);
  end
  else if Expr is TASTRecordWithExpr then
  begin
    SubstituteGenericInExpr(TASTRecordWithExpr(Expr).BaseExpr, GenericParams, ConcreteArgs);
    for I := 0 to TASTRecordWithExpr(Expr).FieldExprs.Count - 1 do
      SubstituteGenericInExpr(TASTExpr(TASTRecordWithExpr(Expr).FieldExprs[I]), GenericParams, ConcreteArgs);
  end
  else if Expr is TASTLambdaExpr then
  begin
    with TASTLambdaExpr(Expr) do
    begin
      for I := 0 to Params.Count - 1 do
        if TASTParam(Params[I]).TypeName <> '' then
          TASTParam(Params[I]).TypeName := NormalizeTypeName(SubstituteGenericType(TASTParam(Params[I]).TypeName, GenericParams, ConcreteArgs));
      if ReturnType <> '' then
        ReturnType := NormalizeTypeName(SubstituteGenericType(ReturnType, GenericParams, ConcreteArgs));
      if Assigned(BodyExpr) then
        SubstituteGenericInExpr(BodyExpr, GenericParams, ConcreteArgs)
      else
        SubstituteGenericInStmts(BodyStmts, GenericParams, ConcreteArgs);
    end;
  end;
end;

procedure TDelSafeTypeChecker.SubstituteGenericInStmts(Stmts: TASTNodeList; GenericParams, ConcreteArgs: TStringList);
var
  I, J: Integer;
  S: TASTStmt;
  VD: TASTVarDecl;
  IfS: TASTIfStmt;
  MS: TASTMatchStmt;
  CN: TASTMatchCase;
begin
  if not Assigned(Stmts) then Exit;
  for I := 0 to Stmts.Count - 1 do
  begin
    S := TASTStmt(Stmts[I]);
    if S is TASTVarDeclStmt then
    begin
      for J := 0 to TASTVarDeclStmt(S).Decls.Count - 1 do
      begin
        VD := TASTVarDecl(TASTVarDeclStmt(S).Decls[J]);
        if VD.TypeName <> '' then
          VD.TypeName := NormalizeTypeName(SubstituteGenericType(VD.TypeName, GenericParams, ConcreteArgs));
        SubstituteGenericInExpr(VD.InitialExpr, GenericParams, ConcreteArgs);
      end;
    end
    else if S is TASTAssignStmt then
    begin
      SubstituteGenericInExpr(TASTAssignStmt(S).Target, GenericParams, ConcreteArgs);
      SubstituteGenericInExpr(TASTAssignStmt(S).Expr, GenericParams, ConcreteArgs);
    end
    else if S is TASTCallStmt then
      SubstituteGenericInExpr(TASTCallStmt(S).CallExpr, GenericParams, ConcreteArgs)
    else if S is TASTExprStmt then
      SubstituteGenericInExpr(TASTExprStmt(S).Expr, GenericParams, ConcreteArgs)
    else if S is TASTReturnStmt then
      SubstituteGenericInExpr(TASTReturnStmt(S).Expr, GenericParams, ConcreteArgs)
    else if S is TASTIfStmt then
    begin
      IfS := TASTIfStmt(S);
      SubstituteGenericInExpr(IfS.Condition, GenericParams, ConcreteArgs);
      SubstituteGenericInStmts(IfS.ThenBranch, GenericParams, ConcreteArgs);
      SubstituteGenericInStmts(IfS.ElseBranch, GenericParams, ConcreteArgs);
    end
    else if S is TASTWhileStmt then
    begin
      SubstituteGenericInExpr(TASTWhileStmt(S).Condition, GenericParams, ConcreteArgs);
      SubstituteGenericInStmts(TASTWhileStmt(S).Body, GenericParams, ConcreteArgs);
    end
    else if S is TASTForStmt then
    begin
      SubstituteGenericInExpr(TASTForStmt(S).StartExpr, GenericParams, ConcreteArgs);
      SubstituteGenericInExpr(TASTForStmt(S).EndExpr, GenericParams, ConcreteArgs);
      SubstituteGenericInExpr(TASTForStmt(S).CollectionExpr, GenericParams, ConcreteArgs);
      SubstituteGenericInStmts(TASTForStmt(S).Body, GenericParams, ConcreteArgs);
    end
    else if S is TASTRepeatStmt then
    begin
      SubstituteGenericInStmts(TASTRepeatStmt(S).Body, GenericParams, ConcreteArgs);
      SubstituteGenericInExpr(TASTRepeatStmt(S).Condition, GenericParams, ConcreteArgs);
    end
    else if S is TASTMatchStmt then
    begin
      MS := TASTMatchStmt(S);
      SubstituteGenericInExpr(MS.Expr, GenericParams, ConcreteArgs);
      for J := 0 to MS.Cases.Count - 1 do
      begin
        CN := TASTMatchCase(MS.Cases[J]);
        SubstituteGenericInExpr(CN.Guard, GenericParams, ConcreteArgs);
        SubstituteGenericInStmts(CN.Body, GenericParams, ConcreteArgs);
      end;
    end
    else if S is TASTUnsafeStmt then
      SubstituteGenericInStmts(TASTUnsafeStmt(S).Body, GenericParams, ConcreteArgs)
    else if S is TASTDeferStmt then
    begin
      if Assigned(TASTDeferStmt(S).Stmt) then
      begin
        // Defer holds a single stmt; wrap check cleanly via local handling
        if TASTDeferStmt(S).Stmt is TASTCallStmt then
          SubstituteGenericInExpr(TASTCallStmt(TASTDeferStmt(S).Stmt).CallExpr, GenericParams, ConcreteArgs)
        else if TASTDeferStmt(S).Stmt is TASTAssignStmt then
        begin
          SubstituteGenericInExpr(TASTAssignStmt(TASTDeferStmt(S).Stmt).Target, GenericParams, ConcreteArgs);
          SubstituteGenericInExpr(TASTAssignStmt(TASTDeferStmt(S).Stmt).Expr, GenericParams, ConcreteArgs);
        end;
      end;
    end
    else if S is TASTTryStmt then
    begin
      SubstituteGenericInStmts(TASTTryStmt(S).TryBody, GenericParams, ConcreteArgs);
      SubstituteGenericInStmts(TASTTryStmt(S).ExceptBody, GenericParams, ConcreteArgs);
    end
    else if S is TASTRaiseStmt then
      SubstituteGenericInExpr(TASTRaiseStmt(S).Expr, GenericParams, ConcreteArgs);
  end;
end;

function TDelSafeTypeChecker.MonomorphizeFunction(OriginalFunc: TASTFunction; ConcreteArgs: TStringList): TASTFunction;
var
  I: Integer;
  Param: TASTParam;
  PType, MangledName: string;
  VarDecl: TASTVarDecl;
  VType: string;
  ReqExpr, EnsExpr: TASTExpr;
begin
  if ConcreteArgs.Count = 1 then
    MangledName := OriginalFunc.Name + '_' + MangleTypeName(ConcreteArgs[0])
  else
  begin
    MangledName := OriginalFunc.Name;
    for I := 0 to ConcreteArgs.Count - 1 do
      MangledName := MangledName + '__' + MangleTypeName(ConcreteArgs[I]);
  end;

  Result := TASTFunction.Create(OriginalFunc.Line, OriginalFunc.Col, MangledName, OriginalFunc.ReturnType);
  Result.IsProcedure := OriginalFunc.IsProcedure;
  Result.IsAsync := OriginalFunc.IsAsync;
  Result.IsPublic := OriginalFunc.IsPublic;
  Result.SourceModule := OriginalFunc.SourceModule;
  if not Result.IsProcedure then
    Result.ReturnType := NormalizeTypeName(SubstituteGenericType(Result.ReturnType, OriginalFunc.GenericParams, ConcreteArgs));

  for I := 0 to OriginalFunc.Params.Count - 1 do
  begin
    Param := TASTParam(OriginalFunc.Params[I]);
    PType := NormalizeTypeName(SubstituteGenericType(Param.TypeName, OriginalFunc.GenericParams, ConcreteArgs));
    Result.Params.Add(TASTParam.Create(Param.Line, Param.Col, Param.Name, PType, Param.Ownership));
  end;

  for I := 0 to OriginalFunc.LocalVars.Count - 1 do
  begin
    VarDecl := TASTVarDecl(OriginalFunc.LocalVars[I]);
    VType := '';
    if VarDecl.TypeName <> '' then
      VType := NormalizeTypeName(SubstituteGenericType(VarDecl.TypeName, OriginalFunc.GenericParams, ConcreteArgs));
    Result.LocalVars.Add(TASTVarDecl.Create(VarDecl.Line, VarDecl.Col, VarDecl.Name, VType, TASTExpr(CloneASTNode(VarDecl.InitialExpr)), VarDecl.IsMutable));
    SubstituteGenericInExpr(TASTVarDecl(Result.LocalVars[Result.LocalVars.Count - 1]).InitialExpr, OriginalFunc.GenericParams, ConcreteArgs);
  end;

  for I := 0 to OriginalFunc.Requires.Count - 1 do
  begin
    ReqExpr := TASTExpr(CloneASTNode(TASTExpr(OriginalFunc.Requires[I])));
    SubstituteGenericInExpr(ReqExpr, OriginalFunc.GenericParams, ConcreteArgs);
    Result.Requires.Add(ReqExpr);
  end;

  for I := 0 to OriginalFunc.Ensures.Count - 1 do
  begin
    EnsExpr := TASTExpr(CloneASTNode(TASTExpr(OriginalFunc.Ensures[I])));
    SubstituteGenericInExpr(EnsExpr, OriginalFunc.GenericParams, ConcreteArgs);
    Result.Ensures.Add(EnsExpr);
  end;

  for I := 0 to OriginalFunc.Body.Count - 1 do
    Result.Body.Add(CloneASTNode(TASTStmt(OriginalFunc.Body[I])));
  SubstituteGenericInStmts(Result.Body, OriginalFunc.GenericParams, ConcreteArgs);
end;

procedure TDelSafeTypeChecker.NormalizeModuleSignatures(AModule: TASTModule);
var
  I, J, K: Integer;
  Node: TASTNode;
  Rec: TASTRecordDecl;
  Enm: TASTEnumDecl;
  VarNode: TASTEnumVariant;
  Func: TASTFunction;
  TraitD: TASTTraitDecl;
  ImplD: TASTImplDecl;
  F1, F2: TASTRecordField;
begin
  for I := 0 to AModule.Types.Count - 1 do
  begin
    Node := AModule.Types[I];
    if Node is TASTRecordDecl then
    begin
      Rec := TASTRecordDecl(Node);
      if Rec.SourceModule = '' then
        for J := 0 to Rec.Fields.Count - 1 do
        begin
          F1 := TASTRecordField(Rec.Fields[J]);
          for K := J + 1 to Rec.Fields.Count - 1 do
          begin
            F2 := TASTRecordField(Rec.Fields[K]);
            if SameText(F1.Name, F2.Name) then
              Error('E0428', Format('Duplicate field "%s" in record "%s" collides case-insensitively with "%s" at line %d',
                [F2.Name, Rec.Name, F1.Name, F1.Line]), F2.Line, F2.Col);
          end;
        end;
      if Rec.GenericParams.Count = 0 then
        for J := 0 to Rec.Fields.Count - 1 do
          TASTRecordField(Rec.Fields[J]).TypeName := NormalizeTypeName(TASTRecordField(Rec.Fields[J]).TypeName);
    end
    else if Node is TASTEnumDecl then
    begin
      Enm := TASTEnumDecl(Node);
      for J := 0 to Enm.Variants.Count - 1 do
      begin
        VarNode := TASTEnumVariant(Enm.Variants[J]);
        for K := 0 to VarNode.Fields.Count - 1 do
          TASTRecordField(VarNode.Fields[K]).TypeName := NormalizeTypeName(TASTRecordField(VarNode.Fields[K]).TypeName);
      end;
    end
    else if Node is TASTArrayDecl then
      TASTArrayDecl(Node).ElemType := NormalizeTypeName(TASTArrayDecl(Node).ElemType)
    else if Node is TASTMapDecl then
    begin
      TASTMapDecl(Node).KeyType := NormalizeTypeName(TASTMapDecl(Node).KeyType);
      TASTMapDecl(Node).ValType := NormalizeTypeName(TASTMapDecl(Node).ValType);
    end
    else if Node is TASTTypeAliasDecl then
      TASTTypeAliasDecl(Node).TargetType := NormalizeTypeName(TASTTypeAliasDecl(Node).TargetType);
  end;

  for I := 0 to AModule.Traits.Count - 1 do
  begin
    TraitD := TASTTraitDecl(AModule.Traits[I]);
    for J := 0 to TraitD.Methods.Count - 1 do
    begin
      Func := TASTFunction(TraitD.Methods[J]);
      if not Func.IsProcedure then
        Func.ReturnType := NormalizeTypeName(Func.ReturnType);
      for K := 0 to Func.Params.Count - 1 do
        TASTParam(Func.Params[K]).TypeName := NormalizeTypeName(TASTParam(Func.Params[K]).TypeName);
    end;
  end;

  for I := 0 to AModule.Impls.Count - 1 do
  begin
    ImplD := TASTImplDecl(AModule.Impls[I]);
    ImplD.TargetTypeName := NormalizeTypeName(ImplD.TargetTypeName);
    for J := 0 to ImplD.Methods.Count - 1 do
    begin
      Func := TASTFunction(ImplD.Methods[J]);
      if not Func.IsProcedure then
        Func.ReturnType := NormalizeTypeName(Func.ReturnType);
      for K := 0 to Func.Params.Count - 1 do
        TASTParam(Func.Params[K]).TypeName := NormalizeTypeName(TASTParam(Func.Params[K]).TypeName);
    end;
  end;

  for I := 0 to AModule.Functions.Count - 1 do
  begin
    Func := TASTFunction(AModule.Functions[I]);
    if (Func.GenericParams.Count = 0) and (Func.GenericParam = '') then
    begin
      if not Func.IsProcedure then
        Func.ReturnType := NormalizeTypeName(Func.ReturnType);
      for K := 0 to Func.Params.Count - 1 do
        TASTParam(Func.Params[K]).TypeName := NormalizeTypeName(TASTParam(Func.Params[K]).TypeName);
    end;
  end;

  for I := 0 to AModule.ExternClasses.Count - 1 do
  begin
    for J := 0 to TASTExternClassDecl(AModule.ExternClasses[I]).Methods.Count - 1 do
    begin
      Func := TASTFunction(TASTExternClassDecl(AModule.ExternClasses[I]).Methods[J]);
      if (not Func.IsProcedure) and (not Func.IsConstructor) then
        Func.ReturnType := NormalizeTypeName(Func.ReturnType);
      for K := 0 to Func.Params.Count - 1 do
        TASTParam(Func.Params[K]).TypeName := NormalizeTypeName(TASTParam(Func.Params[K]).TypeName);
    end;
  end;
end;

procedure TDelSafeTypeChecker.CheckModule(AModule: TASTModule);
var
  I, ErrL, ErrC, ColonP: Integer;
  Func: TASTFunction;
  VD: TASTVarDecl;
  ExtC: TASTExternClassDecl;
  LocStr: string;
begin
  FModule := AModule;
  FCurrentSourceModule := '';
  if (FSourceFile = '') and Assigned(AModule) and (AModule.SourceFile <> '') then
    FSourceFile := AModule.SourceFile;
  try
    RegisterConstants(AModule, False);
    RegisterTypes(AModule);
    RegisterConstants(AModule, True);
    NormalizeModuleSignatures(AModule);
    RegisterTraits(AModule);
    RegisterImpls(AModule);
    RegisterFunctions(AModule);

    if SameText(FTargetBackend, 'c') or SameText(FTargetBackend, 'wasm') then
    begin
      if AModule.PascalImports.Count > 0 then
      begin
        ErrL := AModule.Line;
        ErrC := AModule.Col;
        if (0 < AModule.PascalImportLines.Count) then
        begin
          LocStr := AModule.PascalImportLines[0];
          ColonP := Pos(':', LocStr);
          if ColonP > 0 then
          begin
            ErrL := StrToIntDef(Copy(LocStr, 1, ColonP - 1), ErrL);
            ErrC := StrToIntDef(Copy(LocStr, ColonP + 1, Length(LocStr)), ErrC);
          end;
        end;
        Error('E0701', Format('"import pascal %s" is only supported when targeting Pascal; wrap with @cfg(target = "pascal") or compile with --target=pascal',
          [AModule.PascalImports[0]]), ErrL, ErrC);
      end;
      if AModule.ExternClasses.Count > 0 then
      begin
        ExtC := TASTExternClassDecl(AModule.ExternClasses[0]);
        Error('E0701', Format('"extern pascal class %s" is only supported when targeting Pascal; wrap with @cfg(target = "pascal") or compile with --target=pascal',
          [ExtC.Name]), ExtC.Line, ExtC.Col);
      end;
      for I := 0 to AModule.Functions.Count - 1 do
      begin
        Func := TASTFunction(AModule.Functions[I]);
        if Func.IsExtern and SameText(Func.ExternAbi, 'pascal') then
          Error('E0701', Format('"extern pascal" declaration "%s" is only supported when targeting Pascal; wrap with @cfg(target = "pascal") or compile with --target=pascal',
            [Func.Name]), Func.Line, Func.Col);
      end;
    end;
  except
    on E: EDelSafeTypeError do
    begin
      if not Assigned(FDiagnostics) then raise;
      RecordTypeError(E);
      if FDiagnostics.IsFull then Exit;
    end;
  end;

  for I := 0 to AModule.ModuleVars.Count - 1 do
  begin
    VD := TASTVarDecl(AModule.ModuleVars[I]);
    try
      if FFreestanding and (VD.SourceModule = '') and Assigned(VD.InitialExpr) then
        Error('E0950', Format('Module-level variable initializer on "%s" requires runtime initialization; initialize inside an explicit Init procedure in --freestanding mode', [VD.Name]), VD.Line, VD.Col);
      FCurrentSourceModule := VD.SourceModule;
      CheckVarDecl(VD);
    except
      on E: EDelSafeTypeError do
      begin
        if not Assigned(FDiagnostics) then raise;
        RecordTypeError(E);
        if FDiagnostics.IsFull then Exit;
      end;
    end;
  end;
  FCurrentSourceModule := '';

  I := 0;
  while I < AModule.Functions.Count do
  begin
    Func := TASTFunction(AModule.Functions[I]);
    if (Func.GenericParams.Count = 0) and (Func.GenericParam = '') and (not Func.IsInterfaceDecl) then
    begin
      try
        CheckFunction(Func);
      except
        on E: EDelSafeTypeError do
        begin
          if not Assigned(FDiagnostics) then raise;
          RecordTypeError(E);
          if FDiagnostics.IsFull then Exit;
        end;
      end;
    end;
    Inc(I);
  end;

  if (AModule.InitBody.Count > 0) or (AModule.FiniBody.Count > 0) then
  begin
    if FFreestanding then
    begin
      try
        Error('E0950', '"initialization"/"finalization" sections require FPC unit initialization and are forbidden in --freestanding mode', AModule.Line, AModule.Col);
      except
        on E: EDelSafeTypeError do
        begin
          if not Assigned(FDiagnostics) then raise;
          RecordTypeError(E);
          if FDiagnostics.IsFull then Exit;
        end;
      end;
    end;
    FCurrentSourceModule := AModule.Name;
    FSymbols.EnterScope;
    try
      for I := 0 to AModule.InitBody.Count - 1 do
      begin
        try
          CheckStmt(TASTStmt(AModule.InitBody[I]));
        except
          on E: EDelSafeTypeError do
          begin
            if not Assigned(FDiagnostics) then raise;
            RecordTypeError(E);
            if FDiagnostics.IsFull then Exit;
          end;
        end;
      end;
      for I := 0 to AModule.FiniBody.Count - 1 do
      begin
        try
          CheckStmt(TASTStmt(AModule.FiniBody[I]));
        except
          on E: EDelSafeTypeError do
          begin
            if not Assigned(FDiagnostics) then raise;
            RecordTypeError(E);
            if FDiagnostics.IsFull then Exit;
          end;
        end;
      end;
    finally
      FSymbols.LeaveScope;
      FCurrentSourceModule := '';
    end;
  end;

  if Assigned(AModule.ProgramBlock) then
  begin
    try
      CheckProgramBlock(AModule.ProgramBlock);
    except
      on E: EDelSafeTypeError do
      begin
        if not Assigned(FDiagnostics) then raise;
        RecordTypeError(E);
      end;
    end;
  end;
end;

end.
