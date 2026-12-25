unit uDelSafeEmitterC;

{$mode objfpc}{$H+}

// =============================================================================
// uDelSafeEmitterC — Portable C99, Freestanding & WASM Code Generator
// -----------------------------------------------------------------------------
// Purpose:        Emits hosted C99, --freestanding .h/.c units, and WebAssembly
//                 sources with DELSAFE_BITPACKED bitfield parity and #line maps.
// Inputs/Outputs: Lowered TASTModule -> C99 source text (+ companion header).
// Used by:        delsafec.lpr, uDelSafeProfiler
// Docs:           docs/compiler-guide/04_BACKENDS_AND_ABI.md
//
// Section Map:
//   - Type & Span Helpers    : EmitTypeRef, ResolveAliasType, EmitSpanRuntimeHelpers
//   - Runtime & Atomics      : EmitOverflowAndWrappingHelpers, EmitAtomicHelpers
//   - Monads, Maps & Tasks   : EmitTypedMonadHelpers, EmitChanRuntimeHelpers, EmitSpawnDecls
//   - Expressions            : EmitExpr (C99 calls, intrinsics, casts, lambdas, try/?)
//   - Statements & Records   : EmitStmtList, EmitStmt, EmitRecordDecl (DELSAFE_BITPACKED)
//   - Module Assembly        : EmitModule (preamble, freestanding/hosted/WASM runtime)
// =============================================================================

interface

uses
  SysUtils, Classes,
  uDelSafeAST, uDelSafeLowering;

type
  TDelSafeEmitterC = class
  private
    FOutput: TStringList;
    FIndent: Integer;
    FModule: TASTModule;
    FCurrentFunc: TASTFunction;
    FProgramBlock: TASTProgramBlock;
    FActiveDefers: TFPList;
    FLoopDeferBase: Integer;
    FRaiiNames: TStringList;
    FRaiiTypes: TStringList;
    FLoopRaiiBase: Integer;
    FCurrentScopeList: TASTNodeList;
    FTryDepth: Integer;
    FLoopCounter: Integer;
    FGuardBindNames: TStringList;
    FGuardBindExprs: TStringList;
    FMatchBindNames: TStringList;
    FMatchBindTypes: TStringList;
    FNeedCliArgs: Boolean;
    FFnTags: TStringList;
    FFnSigs: TStringList;
    FCFnTags: TStringList;
    FCFnSigs: TStringList;
    FHeaderCFnTags: TStringList;
    FSpanTags: TStringList;
    FSpanElems: TStringList;
    FHeaderSpanTags: TStringList;
    FInHeaderEmit: Boolean;
    FThunkFuncs: TStringList;
    FLambdas: TList;
    FTaskTags: TStringList;
    FTaskInners: TStringList;
    FChanTags: TStringList;
    FChanElems: TStringList;
    FSpawns: TFPList;
    FFreestanding: Boolean;
    FAsUnit: Boolean;
    FOverflowChecks: Boolean;
    FInConstExpr: Boolean;
    FEmitLineDirectives: Boolean;
    FSuppressLineDirectives: Boolean;
    FLastLineDirNum: Integer;
    FLastLineDirFile: string;

    procedure Emit(const Line: string = '');
    function NormalizeLineDirectivePath(const RawPath: string): string;
    function ResolveSourceFileForModule(const ASourceMod: string): string;
    procedure ResetLineDirectiveState;
    procedure EmitLineDirective(ALine: Integer; const ASourceMod: string = '');
    procedure IncIndent;
    procedure DecIndent;
    function IndentStr: string;
    procedure EmitActiveDefers(DownToIndex: Integer = 0);
    function FindDropFunc(const ATypeName: string): TASTFunction;
    function RaiiExprUsesVar(Expr: TASTExpr; const AVarName: string): Boolean;
    function IsNonBorrowArgCapture(Call: TASTCallExpr; ArgIdx: Integer): Boolean;
    function IsVarEscapedInStmts(const AVarName: string; Stmts: TASTNodeList): Boolean;
    procedure RegisterRaiiVar(const AVarName, ATypeName: string; ScopeStmts: TASTNodeList);
    procedure EmitRaiiCleanupFor(const AVarName, ATypeName: string);
    procedure EmitActiveRaii(DownToIndex: Integer = 0);
    procedure EmitStmtList(List: TASTNodeList; IsLoopBody: Boolean = False);

    function IsEnumName(const AName: string): Boolean;
    function FindEnumDecl(const AName: string): TASTEnumDecl;
    function FindEnumVariantUnqualified(const AName: string; out Enm: TASTEnumDecl; out VarN: TASTEnumVariant): Boolean;
    function IsRecordName(const AName: string): Boolean;
    function IsModulePrefixName(const AName: string): Boolean;
    function ResolveAliasType(const AType: string): string;
    function IsSetType(const AName: string): Boolean;
    function IsDynamicArrayType(const AName: string): Boolean;
    function IsFixedArrayType(const AName: string): Boolean;
    function TryGetFixedArrayInfo(const AType: string; out ElemType: string; out ElemCount: Integer): Boolean;
    function IsValueOptionType(const AType: string): Boolean;
    function SplitResultTypes(const AType: string; out ValType, ErrType: string): Boolean;
    function SplitFnType(const AType: string; ParamTypes: TStrings; out RetType: string): Boolean;
    function FnTypeTag(const AType: string): string;
    function RegisterFnType(const AType: string): string;
    function SplitCFnType(const AType: string; ParamTypes: TStrings; out RetType: string): Boolean;
    function CFnTypeTag(const AType: string): string;
    function RegisterCFnType(const AType: string): string;
    procedure CollectCFnsFromType(const AType: string; OutTags: TStrings);
    procedure CollectPubCFnsFromModule(AModule: TASTModule; OutTags: TStrings);
    function IsSpanType(const AType: string; out ElemType: string): Boolean;
    function SpanTypeTag(const ElemType: string): string;
    function RegisterSpanType(const AType: string): string;
    function ExprUsesTypeLayout(Expr: TASTExpr): Boolean;
    function IsUnionType(const AType: string): Boolean;
    procedure EmitSpanRuntimeHelpers;
    procedure EmitBitHelpers;
    function ResolveIntArithTag(const LType, RType: string): string;
    procedure EmitOverflowAndWrappingHelpers(const RefText: string);
    function AtomicTypeTag(const AType: string): string;
    procedure EmitAtomicHelpers(const RefText: string);
    procedure RegisterLambda(L: TASTLambdaExpr);
    procedure RegisterThunkFunc(const AFuncName: string);
    function SafeUnwrapGeneric(const AType, Prefix: string): string;
    function MangleTypeTag(const AType: string): string;
    function IsCompoundMonadType(const AType: string): Boolean;
    function IsTypedValueOption(const AType: string; out InnerT: string): Boolean;
    function IsTypedResult(const AType: string; out ValT, ErrT: string): Boolean;
    function GetMatchArmBindingCount(CaseNode: TASTMatchCase): Integer;
    procedure GetMatchArmBindingInfo(CaseNode: TASTMatchCase; Idx: Integer; const MatchedType: string;
      out BindName, BindType: string);
    procedure PushMatchBindings(CaseNode: TASTMatchCase; const MatchedType: string);
    procedure PopMatchBindings(Count: Integer);
    procedure CollectTypedMonadsFromType(const AType: string; OptTags, OptInners, ResTags, ResVals, ResErrs: TStrings);
    procedure CollectTypedMonadsFromExpr(Expr: TASTExpr; OptTags, OptInners, ResTags, ResVals, ResErrs: TStrings);
    procedure CollectTypedMonadsFromStmts(Stmts: TASTNodeList; OptTags, OptInners, ResTags, ResVals, ResErrs: TStrings);
    procedure CollectTypedMonadsFromModule(AModule: TASTModule; OptTags, OptInners, ResTags, ResVals, ResErrs: TStrings);
    procedure EmitTypedOptionDecl(const Tag, InnerT: string);
    procedure EmitTypedResultDecl(const Tag, ValT, ErrT: string);
    procedure EmitTypedMonadHelpers(OptTags, OptInners, ResTags, ResVals, ResErrs: TStrings);
    procedure EmitTopologicalTypesAndMonads(const TypeUsed: array of Boolean;
      OptTags, OptInners: TStrings; const OptUsed: array of Boolean;
      ResTags, ResVals, ResErrs: TStrings; const ResUsed: array of Boolean);
    procedure EmitFnRuntimeHelpers;
    procedure EmitLambdaAndThunkDecls(ForwardOnly: Boolean);
    function RegisterTaskType(const AType: string): string;
    function RegisterChanType(const AType: string; OptTags, OptInners: TStrings): string;
    procedure RegisterSpawn(Spawn: TASTSpawnExpr);
    procedure EmitChanRuntimeHelpers(OptTags, OptInners: TStrings);
    procedure EmitSpawnDecls(ForwardOnly: Boolean);
    function IsTypeIdentifier(const AName: string): Boolean;
    function EmitMonadFieldExtract(const ExprStr, FieldType, NumField, StrField: string): string;
    procedure EmitArrayLiteralAssign(const TargetStr, TargetType: string; SetLit: TASTSetLiteralExpr);
    procedure EmitMapLiteralAssign(const TargetStr, TargetType: string; MapLit: TASTMapLiteralExpr);
    function IsMapType(const AType: string; out KeyType, ValType: string): Boolean;
    function MapTag(const K, V: string): string;
    function NormalizeIntLit(const Val: string): string;
    function IsIntCType(const AType: string): Boolean;
    function GetCollectionElemType(Expr: TASTExpr): string;
    function IsBuiltinMapSideType(const AType: string): Boolean;
    function FindInlineVarType(Stmts: TASTNodeList; const AName: string): string;
    procedure CollectAutoForVars(Stmts: TASTNodeList; VarNames, VarTypes: TStrings; const SkipNames: TStrings);
    procedure CollectMapsFromType(const AType: string; Tags, Keys, Vals: TStrings);
    procedure CollectMapsFromExpr(Expr: TASTExpr; Tags, Keys, Vals: TStrings);
    procedure CollectMapsFromStmts(Stmts: TASTNodeList; Tags, Keys, Vals: TStrings);
    procedure CollectMapsFromModule(AModule: TASTModule; Tags, Keys, Vals: TStrings);
    procedure EmitMapRuntimeDecls(Tags, Keys, Vals: TStrings; BuiltinOnly: Boolean);
    procedure EmitMapRuntimeHelpers(Tags, Keys, Vals: TStrings);
    function IsVarModifiedInTry(const AVarName: string; Nodes: TASTNodeList; InTry: Boolean = False): Boolean;
    function IsMutBorrowParam(const AName: string): Boolean;
    function FindFunction(const AName: string): TASTFunction;
    function IsCCollidingFuncName(const AName: string): Boolean;
    function CFuncName(Func: TASTFunction): string;
    function EscapeCString(const S: string): string;
    function EscapeCChar(const S: string): string;
    function GetExprTypeName(Expr: TASTExpr): string;
    function IsPointerTarget(Expr: TASTExpr): Boolean;
    function FormatCArrayVar(const AType, AName: string): string;
    procedure BuildMatchCaseCond(CaseNode: TASTMatchCase; const ExprStr, MatchedType: string;
      out CondStr, BindStmt, BindVarType: string; out IsWildcardArm: Boolean);
    procedure EmitLocalVarDecl(VarDecl: TASTVarDecl; InTryBody: TASTNodeList);
    function IsDefaultCallExpr(Expr: TASTExpr): Boolean;
    function EmitSizeOfTypeExpr(const ATypeStr: string): string;

    function EmitTypeRef(const AType: string): string;
    function EmitExpr(Expr: TASTExpr): string;
    procedure EmitStmt(Stmt: TASTStmt);
    procedure EmitRecordDecl(Rec: TASTRecordDecl);
    procedure EmitEnumDecl(Enm: TASTEnumDecl);
    procedure EmitArrayDecl(Arr: TASTArrayDecl);
    procedure EmitSetDecl(SetD: TASTSetDecl);
    procedure EmitSubrangeDecl(SubR: TASTSubrangeDecl);
    procedure EmitMapDecl(MapD: TASTMapDecl);
    procedure EmitTypeAliasDecl(AliasD: TASTTypeAliasDecl);
    procedure EmitFunction(Func: TASTFunction);
    procedure EmitProgramBlock(Prog: TASTProgramBlock);
    procedure EmitFreestandingIntelAsm(AsmStmt: TASTAsmStmt);
    function EmitFreestandingPanicCall(const MsgExpr, FileName: string; LineNum: Integer): string;
  public
    constructor Create;
    destructor Destroy; override;
    function GenerateHeader(AModule: TASTModule; Freestanding: Boolean = False): string;
    function Generate(AModule: TASTModule; Freestanding: Boolean = False; AsUnit: Boolean = False; EmitLineDirectives: Boolean = False): string;
    property OverflowChecks: Boolean read FOverflowChecks write FOverflowChecks;
  end;

implementation

constructor TDelSafeEmitterC.Create;
begin
  inherited Create;
  FOutput := TStringList.Create;
  FIndent := 0;
  FActiveDefers := TFPList.Create;
  FLoopDeferBase := 0;
  FRaiiNames := TStringList.Create;
  FRaiiTypes := TStringList.Create;
  FLoopRaiiBase := 0;
  FCurrentScopeList := nil;
  FTryDepth := 0;
  FLoopCounter := 0;
  FGuardBindNames := TStringList.Create;
  FGuardBindExprs := TStringList.Create;
  FMatchBindNames := TStringList.Create;
  FMatchBindTypes := TStringList.Create;
  FFnTags := TStringList.Create;
  FFnSigs := TStringList.Create;
  FCFnTags := TStringList.Create;
  FCFnSigs := TStringList.Create;
  FHeaderCFnTags := TStringList.Create;
  FSpanTags := TStringList.Create;
  FSpanElems := TStringList.Create;
  FHeaderSpanTags := TStringList.Create;
  FInHeaderEmit := False;
  FThunkFuncs := TStringList.Create;
  FLambdas := TList.Create;
  FTaskTags := TStringList.Create;
  FTaskInners := TStringList.Create;
  FChanTags := TStringList.Create;
  FChanElems := TStringList.Create;
  FSpawns := TFPList.Create;
  FOverflowChecks := False;
  FInConstExpr := False;
  FEmitLineDirectives := False;
  FSuppressLineDirectives := False;
  FLastLineDirNum := -1;
  FLastLineDirFile := '';
end;

destructor TDelSafeEmitterC.Destroy;
begin
  FSpawns.Free;
  FChanElems.Free;
  FChanTags.Free;
  FTaskInners.Free;
  FTaskTags.Free;
  FLambdas.Free;
  FThunkFuncs.Free;
  FHeaderSpanTags.Free;
  FSpanElems.Free;
  FSpanTags.Free;
  FHeaderCFnTags.Free;
  FCFnSigs.Free;
  FCFnTags.Free;
  FFnSigs.Free;
  FFnTags.Free;
  FMatchBindTypes.Free;
  FMatchBindNames.Free;
  FGuardBindExprs.Free;
  FGuardBindNames.Free;
  FRaiiNames.Free;
  FRaiiTypes.Free;
  FActiveDefers.Free;
  FOutput.Free;
  inherited Destroy;
end;

function TDelSafeEmitterC.IndentStr: string;
begin
  Result := StringOfChar(' ', FIndent * 4);
end;

procedure TDelSafeEmitterC.Emit(const Line: string);
begin
  if Line = '' then
    FOutput.Add('')
  else
    FOutput.Add(IndentStr + Line);
end;

procedure TDelSafeEmitterC.IncIndent;
begin
  Inc(FIndent);
end;

procedure TDelSafeEmitterC.DecIndent;
begin
  if FIndent > 0 then
    Dec(FIndent);
end;

function TDelSafeEmitterC.IsEnumName(const AName: string): Boolean;
begin
  Result := Assigned(FindEnumDecl(AName));
end;

function TDelSafeEmitterC.FindEnumDecl(const AName: string): TASTEnumDecl;
var
  I: Integer;
begin
  Result := nil;
  if Assigned(FModule) then
    for I := 0 to FModule.Types.Count - 1 do
      if (TASTNode(FModule.Types[I]) is TASTEnumDecl) and
         SameText(TASTEnumDecl(FModule.Types[I]).Name, AName) then
        Exit(TASTEnumDecl(FModule.Types[I]));
end;

function TDelSafeEmitterC.FindEnumVariantUnqualified(const AName: string; out Enm: TASTEnumDecl; out VarN: TASTEnumVariant): Boolean;
var
  I, J: Integer;
  E: TASTEnumDecl;
  Func: TASTFunction;
begin
  Result := False;
  Enm := nil;
  VarN := nil;
  if not Assigned(FModule) then Exit;
  if Assigned(FCurrentFunc) then
  begin
    for I := 0 to FCurrentFunc.Params.Count - 1 do
      if SameText(TASTParam(FCurrentFunc.Params[I]).Name, AName) then Exit(False);
    for I := 0 to FCurrentFunc.LocalVars.Count - 1 do
      if SameText(TASTVarDecl(FCurrentFunc.LocalVars[I]).Name, AName) then Exit(False);
  end
  else if Assigned(FProgramBlock) then
  begin
    for I := 0 to FProgramBlock.LocalVars.Count - 1 do
      if SameText(TASTVarDecl(FProgramBlock.LocalVars[I]).Name, AName) then Exit(False);
  end;
  for I := 0 to FModule.Constants.Count - 1 do
    if SameText(TASTConstDecl(FModule.Constants[I]).Name, AName) then Exit(False);
  for I := 0 to FModule.ModuleVars.Count - 1 do
    if SameText(TASTVarDecl(FModule.ModuleVars[I]).Name, AName) then Exit(False);
  for I := 0 to FModule.Functions.Count - 1 do
  begin
    Func := TASTFunction(FModule.Functions[I]);
    if (Func.GenericParams.Count = 0) and (Func.GenericParam = '') and SameText(Func.Name, AName) then
      Exit(False);
  end;
  for I := 0 to FModule.Types.Count - 1 do
  begin
    if TASTNode(FModule.Types[I]) is TASTEnumDecl then
    begin
      E := TASTEnumDecl(FModule.Types[I]);
      for J := 0 to E.Variants.Count - 1 do
        if SameText(TASTEnumVariant(E.Variants[J]).Name, AName) then
        begin
          Enm := E;
          VarN := TASTEnumVariant(E.Variants[J]);
          Exit(True);
        end;
    end;
  end;
end;

function TDelSafeEmitterC.IsRecordName(const AName: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  if Assigned(FModule) then
    for I := 0 to FModule.Types.Count - 1 do
      if (TASTNode(FModule.Types[I]) is TASTRecordDecl) and
         SameText(TASTRecordDecl(FModule.Types[I]).Name, AName) then
        Exit(True);
end;

function TDelSafeEmitterC.IsModulePrefixName(const AName: string): Boolean;
var
  I: Integer;
  Imp, LastSeg: string;
begin
  Result := False;
  if Assigned(FCurrentFunc) then
  begin
    for I := 0 to FCurrentFunc.LocalVars.Count - 1 do
      if SameText(TASTVarDecl(FCurrentFunc.LocalVars[I]).Name, AName) then Exit(False);
    for I := 0 to FCurrentFunc.Params.Count - 1 do
      if SameText(TASTParam(FCurrentFunc.Params[I]).Name, AName) then Exit(False);
    if FindInlineVarType(FCurrentFunc.Body, AName) <> '' then Exit(False);
  end;
  if Assigned(FProgramBlock) then
  begin
    for I := 0 to FProgramBlock.LocalVars.Count - 1 do
      if SameText(TASTVarDecl(FProgramBlock.LocalVars[I]).Name, AName) then Exit(False);
    if FindInlineVarType(FProgramBlock.Body, AName) <> '' then Exit(False);
  end;
  if IsEnumName(AName) then Exit(False);

  if Assigned(FModule) and Assigned(FModule.ImportAliases) and (FModule.ImportAliases.Values[AName] <> '') then
    Exit(True);

  if Assigned(FModule) and Assigned(FModule.Imports) then
  begin
    for I := 0 to FModule.Imports.Count - 1 do
    begin
      Imp := FModule.Imports[I];
      LastSeg := Imp;
      if Pos('.', LastSeg) > 0 then
        LastSeg := Copy(LastSeg, LastDelimiter('.', LastSeg) + 1, Length(LastSeg));
      if SameText(AName, Imp) or SameText(AName, LastSeg) then
        Exit(True);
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
      if SameText(AName, Imp) or SameText(AName, LastSeg) then
        Exit(True);
    end;
  end;
end;

function TDelSafeEmitterC.ResolveAliasType(const AType: string): string;
var
  Cur: string;
  Hops, I: Integer;
begin
  Cur := Trim(AType);
  Hops := 0;
  while (Hops < 8) and Assigned(FModule) do
  begin
    I := 0;
    while I < FModule.Types.Count do
    begin
      if (FModule.Types[I] is TASTTypeAliasDecl) and SameText(TASTTypeAliasDecl(FModule.Types[I]).Name, Cur) then
      begin
        Cur := Trim(TASTTypeAliasDecl(FModule.Types[I]).TargetType);
        Inc(Hops);
        Break;
      end;
      Inc(I);
    end;
    if I >= FModule.Types.Count then Break;
  end;
  Result := Cur;
end;

function TDelSafeEmitterC.IsSetType(const AName: string): Boolean;
var
  I: Integer;
  T: string;
begin
  T := ResolveAliasType(AName);
  if (Pos('set of', T) > 0) or (T = 'SetLiteral') then
    Exit(True);
  Result := False;
  if Assigned(FModule) then
    for I := 0 to FModule.Types.Count - 1 do
      if (TASTNode(FModule.Types[I]) is TASTSetDecl) and
         SameText(TASTSetDecl(FModule.Types[I]).Name, T) then
        Exit(True);
end;

function TDelSafeEmitterC.IsDynamicArrayType(const AName: string): Boolean;
var
  I: Integer;
  T: string;
begin
  T := ResolveAliasType(AName);
  if Pos('array of ', T) = 1 then
    Exit(True);
  Result := False;
  if Assigned(FModule) then
    for I := 0 to FModule.Types.Count - 1 do
      if (TASTNode(FModule.Types[I]) is TASTArrayDecl) and
         SameText(TASTArrayDecl(FModule.Types[I]).Name, T) and
         (TASTArrayDecl(FModule.Types[I]).Dims.Count = 0) then
        Exit(True);
end;

function TDelSafeEmitterC.IsFixedArrayType(const AName: string): Boolean;
var
  I: Integer;
  T: string;
begin
  T := ResolveAliasType(AName);
  if Pos('array[', LowerCase(T)) = 1 then
    Exit(True);
  Result := False;
  if Assigned(FModule) then
    for I := 0 to FModule.Types.Count - 1 do
      if (TASTNode(FModule.Types[I]) is TASTArrayDecl) and
         SameText(TASTArrayDecl(FModule.Types[I]).Name, T) and
         (TASTArrayDecl(FModule.Types[I]).Dims.Count > 0) then
        Exit(True);
end;

function TDelSafeEmitterC.TryGetFixedArrayInfo(const AType: string; out ElemType: string; out ElemCount: Integer): Boolean;
var
  T, DimsPart: string;
  P1, P2, I: Integer;
  ArrDecl: TASTArrayDecl;
begin
  Result := False;
  ElemType := '';
  ElemCount := 0;
  T := ResolveAliasType(AType);
  if Pos('array[', LowerCase(T)) = 1 then
  begin
    P1 := Pos('[', T);
    P2 := Pos('] of ', LowerCase(T));
    if P2 > P1 then
    begin
      DimsPart := Trim(Copy(T, P1 + 1, P2 - P1 - 1));
      ElemType := Trim(Copy(T, P2 + 5, Length(T)));
      ElemCount := StrToIntDef(DimsPart, 0);
      Exit(ElemCount > 0);
    end;
  end;
  if Assigned(FModule) then
    for I := 0 to FModule.Types.Count - 1 do
      if (TASTNode(FModule.Types[I]) is TASTArrayDecl) and
         SameText(TASTArrayDecl(FModule.Types[I]).Name, T) and
         (TASTArrayDecl(FModule.Types[I]).Dims.Count = 1) then
      begin
        ArrDecl := TASTArrayDecl(FModule.Types[I]);
        ElemType := ArrDecl.ElemType;
        ElemCount := StrToIntDef(Trim(ArrDecl.Dims[0]), 0);
        Exit(ElemCount > 0);
      end;
end;

function TDelSafeEmitterC.IsValueOptionType(const AType: string): Boolean;
var
  T, Inner: string;
begin
  T := ResolveAliasType(AType);
  if Pos('Option<', T) <> 1 then Exit(False);
  Inner := ResolveAliasType(Trim(Copy(T, 8, Length(T) - 8)));
  Result := (Inner <> '') and (Pos('Box<', Inner) <> 1) and (Pos('^', Inner) <> 1) and (Inner <> 'Pointer');
end;

function TDelSafeEmitterC.SplitResultTypes(const AType: string; out ValType, ErrType: string): Boolean;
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

function TDelSafeEmitterC.SafeUnwrapGeneric(const AType, Prefix: string): string;
var
  T, Pre: string;
begin
  T := Trim(AType);
  Pre := Prefix + '<';
  if (Pos(Pre, T) = 1) and (Length(T) > Length(Pre)) and (T[Length(T)] = '>') then
    Result := Trim(Copy(T, Length(Pre) + 1, Length(T) - Length(Pre) - 1))
  else
    Result := '';
end;

function TDelSafeEmitterC.SplitCFnType(const AType: string; ParamTypes: TStrings; out RetType: string): Boolean;
var
  S, Cur, Rest: string;
  I, Depth, ArrowPos: Integer;
  Ch: Char;
begin
  Result := False;
  ParamTypes.Clear;
  RetType := 'Void';
  S := ResolveAliasType(Trim(AType));
  if Pos('cfn(', S) <> 1 then Exit;
  Depth := 0;
  Cur := '';
  I := 5;
  while I <= Length(S) do
  begin
    Ch := S[I];
    if (Ch = ')') and (Depth = 0) then
    begin
      if Trim(Cur) <> '' then
        ParamTypes.Add(ResolveAliasType(Trim(Cur)));
      Rest := Trim(Copy(S, I + 1, Length(S)));
      ArrowPos := Pos('->', Rest);
      if ArrowPos > 0 then
      begin
        RetType := ResolveAliasType(Trim(Copy(Rest, ArrowPos + 2, Length(Rest))));
        if RetType = '' then RetType := 'Void';
      end
      else
        RetType := 'Void';
      Exit(True);
    end;
    if Ch in ['(', '<', '['] then Inc(Depth)
    else if (Ch in [')', '>', ']']) and (Depth > 0) then Dec(Depth);
    if (Ch = ',') and (Depth = 0) then
    begin
      ParamTypes.Add(ResolveAliasType(Trim(Cur)));
      Cur := '';
    end
    else
      Cur := Cur + Ch;
    Inc(I);
  end;
end;

function TDelSafeEmitterC.CFnTypeTag(const AType: string): string;
var
  Params: TStringList;
  RetT, Canon: string;
  I: Integer;
  H: Cardinal;
begin
  Params := TStringList.Create;
  try
    if SplitCFnType(AType, Params, RetT) then
    begin
      Canon := 'cfn(';
      for I := 0 to Params.Count - 1 do
      begin
        if I > 0 then Canon := Canon + ',';
        Canon := Canon + Params[I];
      end;
      Canon := Canon + ')->' + RetT;
    end
    else
      Canon := ResolveAliasType(Trim(AType));
    H := 2166136261;
    for I := 1 to Length(Canon) do
    begin
      H := H xor Ord(Canon[I]);
      H := Cardinal(QWord(H) * 16777619);
    end;
    Result := Format('P%d_%s', [Params.Count, IntToHex(H, 8)]);
  finally
    Params.Free;
  end;
end;

function TDelSafeEmitterC.RegisterCFnType(const AType: string): string;
var
  S, Tag, RetT: string;
  Params: TStringList;
  I: Integer;
begin
  S := ResolveAliasType(Trim(AType));
  if Pos('cfn(', S) <> 1 then Exit('');
  Tag := CFnTypeTag(S);
  if FCFnTags.IndexOf(Tag) = -1 then
  begin
    FCFnTags.Add(Tag);
    FCFnSigs.Add(S);
    Params := TStringList.Create;
    try
      if SplitCFnType(S, Params, RetT) then
      begin
        for I := 0 to Params.Count - 1 do
          if Pos('cfn(', Params[I]) = 1 then
            RegisterCFnType(Params[I]);
        if (RetT <> '') and (not SameText(RetT, 'Void')) and (Pos('cfn(', RetT) = 1) then
          RegisterCFnType(RetT);
      end;
    finally
      Params.Free;
    end;
  end;
  Result := Tag;
end;

procedure TDelSafeEmitterC.CollectCFnsFromType(const AType: string; OutTags: TStrings);
var
  T, InnerT, RetT, ValT, ErrT, Tag, SpanTag: string;
  Params: TStringList;
  I, POf: Integer;
begin
  T := ResolveAliasType(Trim(AType));
  if T = '' then Exit;
  if IsSpanType(T, InnerT) then
  begin
    SpanTag := RegisterSpanType(T);
    if (OutTags = FHeaderCFnTags) and (SpanTag <> '') and (FHeaderSpanTags.IndexOf(SpanTag) < 0) then
      FHeaderSpanTags.Add(SpanTag);
    CollectCFnsFromType(InnerT, OutTags);
    Exit;
  end;

  if Pos('cfn(', T) = 1 then
  begin
    Tag := RegisterCFnType(T);
    if Assigned(OutTags) and (Tag <> '') and (OutTags.IndexOf(Tag) < 0) then
      OutTags.Add(Tag);
    Params := TStringList.Create;
    try
      if SplitCFnType(T, Params, RetT) then
      begin
        for I := 0 to Params.Count - 1 do
          CollectCFnsFromType(Params[I], OutTags);
        if (RetT <> '') and (not SameText(RetT, 'Void')) then
          CollectCFnsFromType(RetT, OutTags);
      end;
    finally
      Params.Free;
    end;
    Exit;
  end;
  if Pos('^', T) = 1 then
  begin
    CollectCFnsFromType(Copy(T, 2, Length(T)), OutTags);
    Exit;
  end;
  if Pos('array of ', T) = 1 then
  begin
    CollectCFnsFromType(Copy(T, 10, Length(T)), OutTags);
    Exit;
  end;
  if Pos('array[', T) = 1 then
  begin
    POf := Pos(' of ', T);
    if POf > 0 then
      CollectCFnsFromType(Copy(T, POf + 4, Length(T)), OutTags);
    Exit;
  end;
  if (Copy(T, 1, 4) = 'Box<') and (T[Length(T)] = '>') then
  begin
    CollectCFnsFromType(Copy(T, 5, Length(T) - 5), OutTags);
    Exit;
  end;
  if (Copy(T, 1, 7) = 'Option<') and (T[Length(T)] = '>') then
  begin
    InnerT := Trim(Copy(T, 8, Length(T) - 8));
    CollectCFnsFromType(InnerT, OutTags);
    Exit;
  end;
  if (Copy(T, 1, 7) = 'Result<') and (T[Length(T)] = '>') then
  begin
    InnerT := Trim(Copy(T, 8, Length(T) - 8));
    POf := Pos(',', InnerT);
    if POf > 0 then
    begin
      ValT := Trim(Copy(InnerT, 1, POf - 1));
      ErrT := Trim(Copy(InnerT, POf + 1, Length(InnerT)));
      CollectCFnsFromType(ValT, OutTags);
      CollectCFnsFromType(ErrT, OutTags);
    end;
    Exit;
  end;
end;

procedure TDelSafeEmitterC.CollectPubCFnsFromModule(AModule: TASTModule; OutTags: TStrings);
var
  I, J, K: Integer;
  Node: TASTNode;
  Rec: TASTRecordDecl;
  Enm: TASTEnumDecl;
  VarN: TASTEnumVariant;
  VarDecl: TASTVarDecl;
  Func: TASTFunction;
begin
  for I := 0 to AModule.Types.Count - 1 do
  begin
    Node := TASTNode(AModule.Types[I]);
    if (Node.SourceModule <> '') or (not Node.IsPublic) then Continue;
    if Node is TASTRecordDecl then
    begin
      Rec := TASTRecordDecl(Node);
      if Rec.GenericParams.Count = 0 then
        for J := 0 to Rec.Fields.Count - 1 do
          CollectCFnsFromType(TASTRecordField(Rec.Fields[J]).TypeName, OutTags);
    end
    else if Node is TASTEnumDecl then
    begin
      Enm := TASTEnumDecl(Node);
      for J := 0 to Enm.Variants.Count - 1 do
      begin
        VarN := TASTEnumVariant(Enm.Variants[J]);
        for K := 0 to VarN.Fields.Count - 1 do
          CollectCFnsFromType(TASTRecordField(VarN.Fields[K]).TypeName, OutTags);
      end;
    end
    else if Node is TASTArrayDecl then
      CollectCFnsFromType(TASTArrayDecl(Node).ElemType, OutTags)
    else if Node is TASTTypeAliasDecl then
      CollectCFnsFromType(TASTTypeAliasDecl(Node).TargetType, OutTags);
  end;
  for I := 0 to AModule.ModuleVars.Count - 1 do
  begin
    VarDecl := TASTVarDecl(AModule.ModuleVars[I]);
    if (VarDecl.SourceModule = '') and VarDecl.IsPublic then
      CollectCFnsFromType(VarDecl.TypeName, OutTags);
  end;
  for I := 0 to AModule.Functions.Count - 1 do
  begin
    Func := TASTFunction(AModule.Functions[I]);
    if (Func.SourceModule <> '') or Func.IsInterfaceDecl then Continue;
    if not (Func.IsPublic or Func.IsExport) then Continue;
    if (Func.GenericParams.Count > 0) or (Func.GenericParam <> '') then Continue;
    if not Func.IsProcedure then
      CollectCFnsFromType(Func.ReturnType, OutTags);
    for J := 0 to Func.Params.Count - 1 do
      CollectCFnsFromType(TASTParam(Func.Params[J]).TypeName, OutTags);
  end;
  if FFreestanding and FAsUnit then
  begin
    CollectCFnsFromType('', nil); // no-op guard
  end;
end;

function TDelSafeEmitterC.IsSpanType(const AType: string; out ElemType: string): Boolean;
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

function TDelSafeEmitterC.SpanTypeTag(const ElemType: string): string;
begin
  Result := MangleTypeTag(ResolveAliasType(Trim(ElemType)));
end;

function TDelSafeEmitterC.RegisterSpanType(const AType: string): string;
var
  T, InnerT, Tag: string;
begin
  T := ResolveAliasType(Trim(AType));
  if not IsSpanType(T, InnerT) then Exit('');
  InnerT := ResolveAliasType(Trim(InnerT));
  Tag := SpanTypeTag(InnerT);
  if FSpanTags.IndexOf(Tag) < 0 then
  begin
    FSpanTags.Add(Tag);
    FSpanElems.Add(InnerT);
    if IsSpanType(InnerT, T) then
      RegisterSpanType(InnerT)
    else if Pos('cfn(', InnerT) = 1 then
      RegisterCFnType(InnerT);
  end;
  Result := Tag;
end;

function TDelSafeEmitterC.ExprUsesTypeLayout(Expr: TASTExpr): Boolean;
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

procedure TDelSafeEmitterC.EmitSpanRuntimeHelpers;
var
  I: Integer;
  Tag, CT: string;
begin
  for I := 0 to FSpanTags.Count - 1 do
  begin
    Tag := FSpanTags[I];
    CT := EmitTypeRef(FSpanElems[I]);
    Emit(Format('static inline %s* DelSafeSpanAt_%s(DelSafeSpan_%s s, size_t idx, const char* file, int32_t line) {', [CT, Tag, Tag]));
    Emit('    if (idx >= s.len) {');
    if FFreestanding then
      Emit('        DelSafePanic("Span index out of bounds", file, line);')
    else
    begin
      Emit('        fprintf(stderr, "Panic: Span index out of bounds at %s:%d\n", file, line);');
      Emit('        exit(1);');
    end;
    Emit('    }');
    Emit('    return &s.ptr[idx];');
    Emit('}');
    Emit(Format('static inline DelSafeSpan_%s DelSafeSubSpan_%s(DelSafeSpan_%s s, int64_t start, int64_t len, const char* file, int32_t line) {', [Tag, Tag, Tag]));
    Emit('    if (start < 0 || len < 0 || (size_t)start > s.len || (size_t)len > (s.len - (size_t)start)) {');
    if FFreestanding then
      Emit('        DelSafePanic("SubSpan out of bounds", file, line);')
    else
    begin
      Emit('        fprintf(stderr, "Panic: SubSpan out of bounds at %s:%d\n", file, line);');
      Emit('        exit(1);');
    end;
    Emit('    }');
    Emit(Format('    return (DelSafeSpan_%s){ (len > 0) ? (s.ptr + (size_t)start) : NULL, (size_t)len };', [Tag]));
    Emit('}');
  end;
end;

function TDelSafeEmitterC.IsUnionType(const AType: string): Boolean;
var
  T: string;
  I: Integer;
begin
  Result := False;
  if not Assigned(FModule) then Exit;
  T := ResolveAliasType(Trim(AType));
  for I := 0 to FModule.Types.Count - 1 do
    if (FModule.Types[I] is TASTRecordDecl) and SameText(TASTRecordDecl(FModule.Types[I]).Name, T) then
      Exit(TASTRecordDecl(FModule.Types[I]).IsUnion);
end;

procedure TDelSafeEmitterC.EmitBitHelpers;
begin
  Emit('static inline uint64_t DelSafeBitMask(uint32_t width) {');
  Emit('    if (width == 0U) return 0ULL;');
  Emit('    if (width >= 64U) return ~0ULL;');
  Emit('    return (1ULL << width) - 1ULL;');
  Emit('}');
  Emit('static inline bool DelSafeBitTest(uint64_t val, uint32_t bit) {');
  Emit('    if (bit >= 64U) return false;');
  Emit('    return ((val >> bit) & 1ULL) != 0ULL;');
  Emit('}');
  Emit('static inline uint64_t DelSafeBitSet(uint64_t val, uint32_t bit) {');
  Emit('    if (bit >= 64U) return val;');
  Emit('    return val | (1ULL << bit);');
  Emit('}');
  Emit('static inline uint64_t DelSafeBitClear(uint64_t val, uint32_t bit) {');
  Emit('    if (bit >= 64U) return val;');
  Emit('    return val & ~(1ULL << bit);');
  Emit('}');
  Emit('static inline uint64_t DelSafeBitExtract(uint64_t val, uint32_t lsb, uint32_t width) {');
  Emit('    if (lsb >= 64U || width == 0U) return 0ULL;');
  Emit('    return (val >> lsb) & DelSafeBitMask(width);');
  Emit('}');
  Emit('static inline uint64_t DelSafeBitInsert(uint64_t val, uint32_t lsb, uint32_t width, uint64_t fieldVal) {');
  Emit('    if (lsb >= 64U || width == 0U) return val;');
  Emit('    uint64_t m = DelSafeBitMask(width);');
  Emit('    if (width >= 64U) return (lsb == 0U) ? fieldVal : ((val & ~((~0ULL) << lsb)) | (fieldVal << lsb));');
  Emit('    return (val & ~(m << lsb)) | ((fieldVal & m) << lsb);');
  Emit('}');
end;

function TDelSafeEmitterC.ResolveIntArithTag(const LType, RType: string): string;
var
  LT, RT: string;

  function MapIntTag(const T: string): string;
  var
    K: Integer;
  begin
    if (T = 'Int8') or (T = 'ShortInt') or (T = 'CChar') then Exit('Int8');
    if (T = 'Int16') or (T = 'SmallInt') or (T = 'CShort') then Exit('Int16');
    if (T = 'Int32') or (T = 'LongInt') or (T = 'Integer') or (T = 'CInt') then Exit('Int32');
    if (T = 'Int64') or (T = 'CLong') then Exit('Int64');
    if (T = 'UInt8') or (T = 'Byte') then Exit('UInt8');
    if (T = 'UInt16') or (T = 'Word') then Exit('UInt16');
    if (T = 'UInt32') or (T = 'LongWord') or (T = 'Cardinal') or (T = 'CUInt') then Exit('UInt32');
    if (T = 'UInt64') or (T = 'CULong') or (T = 'QWord') then Exit('UInt64');
    if (T = 'ISize') or (T = 'PtrInt') or (T = 'SizeInt') then Exit('ISize');
    if (T = 'USize') or (T = 'PtrUInt') or (T = 'SizeUInt') then Exit('USize');
    if Assigned(FModule) then
      for K := 0 to FModule.Types.Count - 1 do
        if (FModule.Types[K] is TASTSubrangeDecl) and
           SameText(TASTSubrangeDecl(FModule.Types[K]).Name, T) and
           (TASTSubrangeDecl(FModule.Types[K]).BaseType <> 'Char') then
          Exit('Int32');
    Result := '';
  end;
begin
  Result := '';
  LT := ResolveAliasType(Trim(LType));
  RT := ResolveAliasType(Trim(RType));
  if (LT = '') or (RT = '') then Exit('');
  if (LT = 'String') or (RT = 'String') or (LT = 'Char') or (RT = 'Char') or
     (LT = 'Float32') or (RT = 'Float32') or (LT = 'Float64') or (RT = 'Float64') or
     (LT = 'FloatLiteral') or (RT = 'FloatLiteral') or
     (LT = 'Pointer') or (RT = 'Pointer') or (LT = 'CStr') or (RT = 'CStr') or
     (Pos('^', LT) = 1) or (Pos('^', RT) = 1) or
     IsSetType(LT) or IsSetType(RT) then Exit('');
  if (LT = 'IntLiteral') and (RT = 'IntLiteral') then Exit('');
  if LT = 'IntLiteral' then Exit(MapIntTag(RT));
  if RT = 'IntLiteral' then Exit(MapIntTag(LT));
  LT := MapIntTag(LT);
  RT := MapIntTag(RT);
  if (LT = '') or (RT = '') then Exit('');
  if (LT = 'UInt64') or (RT = 'UInt64') then Exit('UInt64');
  if (LT = 'Int64') or (RT = 'Int64') then Exit('Int64');
  if (LT = 'USize') or (RT = 'USize') then Exit('USize');
  if (LT = 'ISize') or (RT = 'ISize') then Exit('ISize');
  if (LT = 'UInt32') or (RT = 'UInt32') then Exit('UInt32');
  if (LT = 'Int32') or (RT = 'Int32') then Exit('Int32');
  Result := LT;
end;

procedure TDelSafeEmitterC.EmitOverflowAndWrappingHelpers(const RefText: string);
const
  Tags: array[0..9] of string = ('Int8', 'Int16', 'Int32', 'Int64', 'UInt8', 'UInt16', 'UInt32', 'UInt64', 'ISize', 'USize');
  CTypes: array[0..9] of string = ('int8_t', 'int16_t', 'int32_t', 'int64_t', 'uint8_t', 'uint16_t', 'uint32_t', 'uint64_t', 'intptr_t', 'uintptr_t');
  UTypes: array[0..9] of string = ('uint8_t', 'uint16_t', 'uint32_t', 'uint64_t', 'uint8_t', 'uint16_t', 'uint32_t', 'uint64_t', 'uintptr_t', 'uintptr_t');
var
  I: Integer;
  Tag, CT, UT, PanicStmt: string;
  NeedAny: Boolean;
begin
  if FFreestanding then
    PanicStmt := 'DelSafePanic("Integer overflow", "arithmetic", 0); return 0;'
  else
    PanicStmt := 'fprintf(stderr, "DelSafe Panic: integer overflow\n"); exit(1);';

  NeedAny := False;
  for I := 0 to High(Tags) do
  begin
    Tag := Tags[I];
    CT := CTypes[I];
    UT := UTypes[I];

    if Pos('DelSafeWrapAdd_' + Tag + '(', RefText) > 0 then
    begin
      NeedAny := True;
      Emit(Format('static inline %s DelSafeWrapAdd_%s(%s a, %s b) { return (%s)((%s)a + (%s)b); }', [CT, Tag, CT, CT, CT, UT, UT]));
    end;
    if Pos('DelSafeWrapSub_' + Tag + '(', RefText) > 0 then
    begin
      NeedAny := True;
      Emit(Format('static inline %s DelSafeWrapSub_%s(%s a, %s b) { return (%s)((%s)a - (%s)b); }', [CT, Tag, CT, CT, CT, UT, UT]));
    end;
    if Pos('DelSafeWrapMul_' + Tag + '(', RefText) > 0 then
    begin
      NeedAny := True;
      Emit(Format('static inline %s DelSafeWrapMul_%s(%s a, %s b) { return (%s)((%s)a * (%s)b); }', [CT, Tag, CT, CT, CT, UT, UT]));
    end;

    if Pos('DelSafeChkAdd_' + Tag + '(', RefText) > 0 then
    begin
      NeedAny := True;
      Emit(Format('static inline %s DelSafeChkAdd_%s(%s a, %s b) { %s r = 0; if (__builtin_add_overflow(a, b, &r)) { %s } return r; }', [CT, Tag, CT, CT, CT, PanicStmt]));
    end;
    if Pos('DelSafeChkSub_' + Tag + '(', RefText) > 0 then
    begin
      NeedAny := True;
      Emit(Format('static inline %s DelSafeChkSub_%s(%s a, %s b) { %s r = 0; if (__builtin_sub_overflow(a, b, &r)) { %s } return r; }', [CT, Tag, CT, CT, CT, PanicStmt]));
    end;
    if Pos('DelSafeChkMul_' + Tag + '(', RefText) > 0 then
    begin
      NeedAny := True;
      if Tag = 'UInt64' then
      begin
        Emit('#if defined(__wasm__)');
        Emit('static inline uint64_t DelSafeChkMul_UInt64(uint64_t a, uint64_t b) { if (a != 0 && b > ((uint64_t)-1) / a) { __builtin_trap(); } return a * b; }');
        Emit('#else');
        Emit(Format('static inline %s DelSafeChkMul_%s(%s a, %s b) { %s r = 0; if (__builtin_mul_overflow(a, b, &r)) { %s } return r; }', [CT, Tag, CT, CT, CT, PanicStmt]));
        Emit('#endif');
      end
      else if Tag = 'Int64' then
      begin
        Emit('#if defined(__wasm__)');
        Emit('static inline int64_t DelSafeChkMul_Int64(int64_t a, int64_t b) { int64_t mn = (int64_t)((uint64_t)1 << 63); int64_t mx = (int64_t)(((uint64_t)1 << 63) - 1); if (a > 0) { if (b > 0) { if (a > mx / b) __builtin_trap(); } else if (b < 0) { if (b < mn / a) __builtin_trap(); } } else if (a < 0) { if (b > 0) { if (a < mn / b) __builtin_trap(); } else if (b < 0) { if (b < mx / a) __builtin_trap(); } } return (int64_t)((uint64_t)a * (uint64_t)b); }');
        Emit('#else');
        Emit(Format('static inline %s DelSafeChkMul_%s(%s a, %s b) { %s r = 0; if (__builtin_mul_overflow(a, b, &r)) { %s } return r; }', [CT, Tag, CT, CT, CT, PanicStmt]));
        Emit('#endif');
      end
      else
        Emit(Format('static inline %s DelSafeChkMul_%s(%s a, %s b) { %s r = 0; if (__builtin_mul_overflow(a, b, &r)) { %s } return r; }', [CT, Tag, CT, CT, CT, PanicStmt]));
    end;
  end;
  if NeedAny then Emit('');
end;

function TDelSafeEmitterC.AtomicTypeTag(const AType: string): string;
var
  T: string;
begin
  T := ResolveAliasType(Trim(AType));
  if (T = 'Int32') or (T = 'UInt32') or (T = 'Int64') or (T = 'UInt64') or
     (T = 'ISize') or (T = 'USize') then
    Exit(T);
  if (T = 'Pointer') or (Pos('^', T) = 1) then
    Exit('Ptr');
  Result := MangleTypeTag(T);
end;

procedure TDelSafeEmitterC.EmitAtomicHelpers(const RefText: string);
const
  IntTags: array[0..5] of string = ('Int32', 'UInt32', 'Int64', 'UInt64', 'ISize', 'USize');
  IntCTypes: array[0..5] of string = ('int32_t', 'uint32_t', 'int64_t', 'uint64_t', 'intptr_t', 'uintptr_t');
var
  I: Integer;
  Tag, CT: string;

  function Used(const Name: string): Boolean;
  begin
    Result := Pos(Name + '(', RefText) > 0;
  end;
begin
  for I := 0 to 5 do
  begin
    Tag := IntTags[I];
    CT := IntCTypes[I];
    if Used('DelSafeAtomicLoad_' + Tag) then
      Emit(Format('static inline %s DelSafeAtomicLoad_%s(void* p) { return __atomic_load_n((%s*)p, __ATOMIC_SEQ_CST); }', [CT, Tag, CT]));
    if Used('DelSafeAtomicStore_' + Tag) then
      Emit(Format('static inline void DelSafeAtomicStore_%s(void* p, %s v) { __atomic_store_n((%s*)p, v, __ATOMIC_SEQ_CST); }', [Tag, CT, CT]));
    if Used('DelSafeAtomicExchange_' + Tag) then
      Emit(Format('static inline %s DelSafeAtomicExchange_%s(void* p, %s v) { return __atomic_exchange_n((%s*)p, v, __ATOMIC_SEQ_CST); }', [CT, Tag, CT, CT]));
    if Used('DelSafeAtomicFetchAdd_' + Tag) then
      Emit(Format('static inline %s DelSafeAtomicFetchAdd_%s(void* p, %s d) { return __atomic_fetch_add((%s*)p, d, __ATOMIC_SEQ_CST); }', [CT, Tag, CT, CT]));
    if Used('DelSafeAtomicFetchSub_' + Tag) then
      Emit(Format('static inline %s DelSafeAtomicFetchSub_%s(void* p, %s d) { return __atomic_fetch_sub((%s*)p, d, __ATOMIC_SEQ_CST); }', [CT, Tag, CT, CT]));
    if Used('DelSafeAtomicCas_' + Tag) then
      Emit(Format('static inline bool DelSafeAtomicCas_%s(void* p, %s expected, %s desired) { return __atomic_compare_exchange_n((%s*)p, &expected, desired, false, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST); }', [Tag, CT, CT, CT]));
  end;
  if Used('DelSafeAtomicLoad_Ptr') then
    Emit('static inline void* DelSafeAtomicLoad_Ptr(void* p) { return __atomic_load_n((void**)p, __ATOMIC_SEQ_CST); }');
  if Used('DelSafeAtomicStore_Ptr') then
    Emit('static inline void DelSafeAtomicStore_Ptr(void* p, void* v) { __atomic_store_n((void**)p, v, __ATOMIC_SEQ_CST); }');
  if Used('DelSafeAtomicExchange_Ptr') then
    Emit('static inline void* DelSafeAtomicExchange_Ptr(void* p, void* v) { return __atomic_exchange_n((void**)p, v, __ATOMIC_SEQ_CST); }');
  if Used('DelSafeAtomicCas_Ptr') then
    Emit('static inline bool DelSafeAtomicCas_Ptr(void* p, void* expected, void* desired) { return __atomic_compare_exchange_n((void**)p, &expected, desired, false, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST); }');
  if Used('DelSafeMemoryFence') then
    Emit('static inline void DelSafeMemoryFence(void) { __atomic_thread_fence(__ATOMIC_SEQ_CST); }');
  if Used('DelSafeReadFence') then
    Emit('static inline void DelSafeReadFence(void) { __atomic_thread_fence(__ATOMIC_ACQUIRE); }');
  if Used('DelSafeWriteFence') then
    Emit('static inline void DelSafeWriteFence(void) { __atomic_thread_fence(__ATOMIC_RELEASE); }');
  if Used('DelSafeCompilerFence') then
    Emit('static inline void DelSafeCompilerFence(void) { __atomic_signal_fence(__ATOMIC_SEQ_CST); }');
  if Used('DelSafeCpuRelax') then
  begin
    Emit('static inline void DelSafeCpuRelax(void) {');
    Emit('#if defined(__x86_64__) || defined(__i386__)');
    Emit('    __asm__ __volatile__("pause" ::: "memory");');
    Emit('#elif defined(__aarch64__) || defined(__arm__)');
    Emit('    __asm__ __volatile__("yield" ::: "memory");');
    Emit('#else');
    Emit('    __atomic_signal_fence(__ATOMIC_SEQ_CST);');
    Emit('#endif');
    Emit('}');
  end;
end;

function TDelSafeEmitterC.SplitFnType(const AType: string; ParamTypes: TStrings; out RetType: string): Boolean;
var
  T, ParamStr, Cur: string;
  P, PArrow, Depth, I: Integer;
begin
  Result := False;
  if Assigned(ParamTypes) then ParamTypes.Clear;
  RetType := '';
  T := ResolveAliasType(Trim(AType));
  if Pos('fn(', T) <> 1 then Exit;
  Depth := 0;
  PArrow := 0;
  P := 3;
  for I := P to Length(T) do
  begin
    if (T[I] = '(') or (T[I] = '<') or (T[I] = '[') then Inc(Depth)
    else if (T[I] = ')') or (T[I] = '>') or (T[I] = ']') then
    begin
      Dec(Depth);
      if Depth = 0 then
      begin
        ParamStr := Trim(Copy(T, P + 1, I - P - 1));
        if Copy(T, I + 1, 4) = ' -> ' then
          PArrow := I + 5
        else if Copy(T, I + 1, 2) = '->' then
          PArrow := I + 3;
        Break;
      end;
    end;
  end;
  if PArrow = 0 then Exit;
  RetType := Trim(Copy(T, PArrow, Length(T)));
  if RetType = '' then RetType := 'Void';
  if Assigned(ParamTypes) and (ParamStr <> '') then
  begin
    Cur := '';
    Depth := 0;
    for I := 1 to Length(ParamStr) do
    begin
      if (ParamStr[I] = '(') or (ParamStr[I] = '<') or (ParamStr[I] = '[') then
      begin
        Inc(Depth);
        Cur := Cur + ParamStr[I];
      end
      else if (ParamStr[I] = ')') or (ParamStr[I] = '>') or (ParamStr[I] = ']') then
      begin
        Dec(Depth);
        Cur := Cur + ParamStr[I];
      end
      else if (ParamStr[I] = ',') and (Depth = 0) then
      begin
        if Trim(Cur) <> '' then ParamTypes.Add(Trim(Cur));
        Cur := '';
      end
      else
        Cur := Cur + ParamStr[I];
    end;
    if Trim(Cur) <> '' then ParamTypes.Add(Trim(Cur));
  end;
  Result := True;
end;

function TDelSafeEmitterC.FnTypeTag(const AType: string): string;
var
  Params: TStringList;
  RetT, S: string;
  I: Integer;
begin
  Params := TStringList.Create;
  try
    if not SplitFnType(AType, Params, RetT) then
    begin
      S := '';
      for I := 1 to Length(AType) do
        if AType[I] in ['a'..'z', 'A'..'Z', '0'..'9', '_'] then
          S := S + AType[I]
        else
          S := S + '_';
      Exit(S);
    end;
    S := 'P' + IntToStr(Params.Count);
    for I := 0 to Params.Count - 1 do
      S := S + '_' + MangleTypeTag(Params[I]);
    S := S + '_R_' + MangleTypeTag(RetT);
    Result := S;
  finally
    Params.Free;
  end;
end;

function TDelSafeEmitterC.RegisterFnType(const AType: string): string;
var
  T, Tag: string;
begin
  T := ResolveAliasType(Trim(AType));
  if Pos('fn(', T) <> 1 then Exit('');
  Tag := FnTypeTag(T);
  if FFnTags.IndexOf(Tag) = -1 then
  begin
    FFnTags.Add(Tag);
    FFnSigs.Add(T);
  end;
  Result := Tag;
end;

procedure TDelSafeEmitterC.RegisterLambda(L: TASTLambdaExpr);
begin
  if Assigned(L) and (FLambdas.IndexOf(L) = -1) then
    FLambdas.Add(L);
end;

procedure TDelSafeEmitterC.RegisterThunkFunc(const AFuncName: string);
begin
  if (AFuncName <> '') and (FThunkFuncs.IndexOf(AFuncName) = -1) then
    FThunkFuncs.Add(AFuncName);
end;

function TDelSafeEmitterC.RegisterTaskType(const AType: string): string;
var
  T, InnerT, Tag: string;
begin
  T := ResolveAliasType(Trim(AType));
  if (Copy(T, 1, 5) <> 'Task<') or (T[Length(T)] <> '>') then Exit('');
  InnerT := Trim(Copy(T, 6, Length(T) - 6));
  if InnerT = '' then InnerT := 'Void';
  Tag := MangleTypeTag(InnerT);
  if FTaskTags.IndexOf(Tag) < 0 then
  begin
    FTaskTags.Add(Tag);
    FTaskInners.Add(InnerT);
  end;
  Result := Tag;
end;

function TDelSafeEmitterC.RegisterChanType(const AType: string; OptTags, OptInners: TStrings): string;
var
  T, ElemT, Tag, OptTag: string;
begin
  T := ResolveAliasType(Trim(AType));
  if (Copy(T, 1, 8) <> 'Channel<') or (T[Length(T)] <> '>') then Exit('');
  ElemT := Trim(Copy(T, 9, Length(T) - 9));
  if ElemT = '' then ElemT := 'Int32';
  Tag := MangleTypeTag(ElemT);
  if FChanTags.IndexOf(Tag) < 0 then
  begin
    FChanTags.Add(Tag);
    FChanElems.Add(ElemT);
  end;
  if Assigned(OptTags) and Assigned(OptInners) and IsTypedValueOption('Option<' + ElemT + '>', ElemT) then
  begin
    OptTag := MangleTypeTag(ElemT);
    if OptTags.IndexOf(OptTag) < 0 then
    begin
      OptTags.Add(OptTag);
      OptInners.Add(ElemT);
    end;
  end;
  Result := Tag;
end;

procedure TDelSafeEmitterC.RegisterSpawn(Spawn: TASTSpawnExpr);
begin
  if Assigned(Spawn) and (FSpawns.IndexOf(Spawn) < 0) then
    FSpawns.Add(Spawn);
end;

function TDelSafeEmitterC.MangleTypeTag(const AType: string): string;
var
  T, ValT, ErrT, InnerT, Res: string;
  I: Integer;
  Ch: Char;
begin
  T := ResolveAliasType(Trim(AType));
  if T = '' then Exit('Void');
  if Pos('fn(', T) = 1 then
    Exit('Fn_' + FnTypeTag(T));
  if (Copy(T, 1, 5) = 'Task<') and (T[Length(T)] = '>') then
    Exit('Task__' + MangleTypeTag(Copy(T, 6, Length(T) - 6)));
  if (Copy(T, 1, 8) = 'Channel<') and (T[Length(T)] = '>') then
    Exit('Chan__' + MangleTypeTag(Copy(T, 9, Length(T) - 9)));
  if Pos('^', T) = 1 then
    Exit('ptr_' + MangleTypeTag(Copy(T, 2, Length(T))));
  if Pos('array of ', T) = 1 then
    Exit('arr_' + MangleTypeTag(Copy(T, 10, Length(T))));
  if SplitResultTypes(T, ValT, ErrT) then
    Exit('Result__' + MangleTypeTag(ValT) + '__' + MangleTypeTag(ErrT));
  if Pos('Option<', T) = 1 then
  begin
    InnerT := SafeUnwrapGeneric(T, 'Option');
    if InnerT <> '' then
      Exit('Option__' + MangleTypeTag(InnerT));
  end;
  if Pos('Box<', T) = 1 then
  begin
    InnerT := SafeUnwrapGeneric(T, 'Box');
    if InnerT <> '' then
      Exit('Box__' + MangleTypeTag(InnerT));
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

function TDelSafeEmitterC.IsCompoundMonadType(const AType: string): Boolean;
var
  T, K, V: string;
  I: Integer;
  Enm: TASTEnumDecl;
begin
  T := ResolveAliasType(Trim(AType));
  if (T = '') or (T = 'IntLiteral') or (T = 'FloatLiteral') or
     (T = 'GenericValue') or (T = 'GenericError') or (T = 'GenericNone') or
     (T = 'Int8') or (T = 'Int16') or (T = 'Int32') or
     (T = 'UInt8') or (T = 'UInt16') or (T = 'UInt32') or
     (T = 'Float32') or (T = 'Float64') or (T = 'Bool') or (T = 'Char') or
     (T = 'String') or (T = 'Pointer') or (Pos('^', T) = 1) or (Pos('Box<', T) = 1) then
    Exit(False);

  if SameText(T, 'Int64') or SameText(T, 'UInt64') or
     SameText(T, 'ISize') or SameText(T, 'USize') then
    Exit(True);

  if (Pos('array of ', T) = 1) or (Pos('array[', T) = 1) or
     (Pos('Option<', T) = 1) or (Pos('Result<', T) = 1) or (Pos('fn(', T) = 1) or
     (Pos('Task<', T) = 1) or (Pos('Channel<', T) = 1) or IsMapType(T, K, V) then
    Exit(True);

  Enm := FindEnumDecl(T);
  if Assigned(Enm) then
    Exit(Enm.HasPayload);

  if Assigned(FModule) then
  begin
    for I := 0 to FModule.Types.Count - 1 do
    begin
      if (TASTNode(FModule.Types[I]) is TASTRecordDecl) and SameText(TASTRecordDecl(FModule.Types[I]).Name, T) then
        Exit(True);
      if (TASTNode(FModule.Types[I]) is TASTArrayDecl) and SameText(TASTArrayDecl(FModule.Types[I]).Name, T) then
        Exit(True);
    end;
  end;
  Result := False;
end;

function TDelSafeEmitterC.IsTypedValueOption(const AType: string; out InnerT: string): Boolean;
var
  T: string;
begin
  InnerT := '';
  if not IsValueOptionType(AType) then Exit(False);
  T := ResolveAliasType(AType);
  InnerT := ResolveAliasType(SafeUnwrapGeneric(T, 'Option'));
  if (InnerT = '') or (InnerT = 'GenericNone') or (InnerT = 'IntLiteral') or
     (InnerT = 'FloatLiteral') or (InnerT = 'Void') then
    Exit(False);
  Result := True;
end;

function TDelSafeEmitterC.IsTypedResult(const AType: string; out ValT, ErrT: string): Boolean;
begin
  if not SplitResultTypes(AType, ValT, ErrT) then Exit(False);
  ValT := ResolveAliasType(ValT);
  ErrT := ResolveAliasType(ErrT);
  if (ValT = '') or (ErrT = '') or (ValT = 'GenericValue') or
     (ErrT = 'GenericError') or (ValT = 'IntLiteral') or
     (ErrT = 'FloatLiteral') or (ValT = 'Void') or (ErrT = 'Void') then
    Exit(False);
  Result := True;
end;

function TDelSafeEmitterC.GetMatchArmBindingCount(CaseNode: TASTMatchCase): Integer;
begin
  if CaseNode.Pattern.Bindings.Count > 0 then
    Result := CaseNode.Pattern.Bindings.Count
  else if CaseNode.Pattern.IsLet and (CaseNode.Pattern.SubPattern <> '') then
    Result := 1
  else
    Result := 0;
end;

procedure TDelSafeEmitterC.GetMatchArmBindingInfo(CaseNode: TASTMatchCase; Idx: Integer; const MatchedType: string;
  out BindName, BindType: string);
var
  PatStr, ValF, ErrF, EnmName, VarName: string;
  PDot, J: Integer;
  Enm: TASTEnumDecl;
  VarN: TASTEnumVariant;
begin
  if CaseNode.Pattern.Bindings.Count > 0 then
    BindName := CaseNode.Pattern.Bindings[Idx]
  else
    BindName := CaseNode.Pattern.SubPattern;

  BindType := MatchedType;
  PatStr := CaseNode.Pattern.Value;

  if PatStr = '_' then
    BindType := MatchedType
  else if Pos('Ok', PatStr) = 1 then
  begin
    SplitResultTypes(MatchedType, ValF, ErrF);
    BindType := ValF;
  end
  else if Pos('Err', PatStr) = 1 then
  begin
    SplitResultTypes(MatchedType, ValF, ErrF);
    BindType := ErrF;
  end
  else if PatStr = 'Some' then
  begin
    BindType := SafeUnwrapGeneric(MatchedType, 'Option');
    if BindType = '' then BindType := 'Int32';
  end
  else
  begin
    Enm := FindEnumDecl(MatchedType);
    if Assigned(Enm) and Enm.HasPayload then
    begin
      EnmName := PatStr;
      PDot := Pos('.', EnmName);
      if PDot > 0 then VarName := Copy(EnmName, PDot + 1, Length(EnmName))
      else VarName := EnmName;
      for J := 0 to Enm.Variants.Count - 1 do
      begin
        VarN := TASTEnumVariant(Enm.Variants[J]);
        if SameText(VarN.Name, VarName) and (Idx < VarN.Fields.Count) then
        begin
          BindType := TASTRecordField(VarN.Fields[Idx]).TypeName;
          Break;
        end;
      end;
    end;
  end;
end;

procedure TDelSafeEmitterC.PushMatchBindings(CaseNode: TASTMatchCase; const MatchedType: string);
var
  I, Cnt: Integer;
  BName, BType: string;
begin
  Cnt := GetMatchArmBindingCount(CaseNode);
  for I := 0 to Cnt - 1 do
  begin
    GetMatchArmBindingInfo(CaseNode, I, MatchedType, BName, BType);
    if (BName <> '') and (BName <> '_') then
    begin
      FMatchBindNames.Add(BName);
      FMatchBindTypes.Add(BType);
    end;
  end;
end;

procedure TDelSafeEmitterC.PopMatchBindings(Count: Integer);
var
  I: Integer;
begin
  for I := 1 to Count do
  begin
    if FMatchBindNames.Count > 0 then
    begin
      FMatchBindNames.Delete(FMatchBindNames.Count - 1);
      FMatchBindTypes.Delete(FMatchBindTypes.Count - 1);
    end;
  end;
end;

procedure TDelSafeEmitterC.CollectTypedMonadsFromType(const AType: string; OptTags, OptInners, ResTags, ResVals, ResErrs: TStrings);
var
  T, InnerT, ValT, ErrT, Tag, KeyT, ValM, RetT: string;
  FnParams: TStringList;
  I: Integer;
begin
  T := ResolveAliasType(Trim(AType));
  if T = '' then Exit;
  if IsSpanType(T, InnerT) then
  begin
    RegisterSpanType(T);
    CollectTypedMonadsFromType(InnerT, OptTags, OptInners, ResTags, ResVals, ResErrs);
    Exit;
  end;

  if Pos('cfn(', T) = 1 then
  begin
    RegisterCFnType(T);
    FnParams := TStringList.Create;
    try
      if SplitCFnType(T, FnParams, RetT) then
      begin
        for I := 0 to FnParams.Count - 1 do
          CollectTypedMonadsFromType(FnParams[I], OptTags, OptInners, ResTags, ResVals, ResErrs);
        if (RetT <> '') and (not SameText(RetT, 'Void')) then
          CollectTypedMonadsFromType(RetT, OptTags, OptInners, ResTags, ResVals, ResErrs);
      end;
    finally
      FnParams.Free;
    end;
    Exit;
  end;

  if Pos('fn(', T) = 1 then
  begin
    RegisterFnType(T);
    FnParams := TStringList.Create;
    try
      if SplitFnType(T, FnParams, RetT) then
      begin
        for I := 0 to FnParams.Count - 1 do
          CollectTypedMonadsFromType(FnParams[I], OptTags, OptInners, ResTags, ResVals, ResErrs);
        CollectTypedMonadsFromType(RetT, OptTags, OptInners, ResTags, ResVals, ResErrs);
      end;
    finally
      FnParams.Free;
    end;
    Exit;
  end;
  if Pos('^', T) = 1 then
  begin
    CollectTypedMonadsFromType(Copy(T, 2, Length(T)), OptTags, OptInners, ResTags, ResVals, ResErrs);
    Exit;
  end;
  if Pos('array of ', T) = 1 then
  begin
    CollectTypedMonadsFromType(Copy(T, 10, Length(T)), OptTags, OptInners, ResTags, ResVals, ResErrs);
    Exit;
  end;
  if IsMapType(T, KeyT, ValM) then
  begin
    CollectTypedMonadsFromType(KeyT, OptTags, OptInners, ResTags, ResVals, ResErrs);
    CollectTypedMonadsFromType(ValM, OptTags, OptInners, ResTags, ResVals, ResErrs);
    Exit;
  end;
  if (Copy(T, 1, 5) = 'Task<') and (T[Length(T)] = '>') then
  begin
    InnerT := Trim(Copy(T, 6, Length(T) - 6));
    if InnerT = '' then InnerT := 'Void';
    if not SameText(InnerT, 'Void') then
      CollectTypedMonadsFromType(InnerT, OptTags, OptInners, ResTags, ResVals, ResErrs);
    RegisterTaskType('Task<' + InnerT + '>');
    Exit;
  end;
  if (Copy(T, 1, 8) = 'Channel<') and (T[Length(T)] = '>') then
  begin
    InnerT := Trim(Copy(T, 9, Length(T) - 9));
    if InnerT = '' then InnerT := 'Int32';
    CollectTypedMonadsFromType(InnerT, OptTags, OptInners, ResTags, ResVals, ResErrs);
    CollectTypedMonadsFromType('Option<' + InnerT + '>', OptTags, OptInners, ResTags, ResVals, ResErrs);
    RegisterChanType('Channel<' + InnerT + '>', OptTags, OptInners);
    Exit;
  end;
  if IsTypedValueOption(T, InnerT) then
  begin
    CollectTypedMonadsFromType(InnerT, OptTags, OptInners, ResTags, ResVals, ResErrs);
    Tag := MangleTypeTag(InnerT);
    if OptTags.IndexOf(Tag) = -1 then
    begin
      OptTags.Add(Tag);
      OptInners.Add(InnerT);
    end;
  end
  else if IsTypedResult(T, ValT, ErrT) then
  begin
    CollectTypedMonadsFromType(ValT, OptTags, OptInners, ResTags, ResVals, ResErrs);
    CollectTypedMonadsFromType(ErrT, OptTags, OptInners, ResTags, ResVals, ResErrs);
    Tag := MangleTypeTag(ValT) + '__' + MangleTypeTag(ErrT);
    if ResTags.IndexOf(Tag) = -1 then
    begin
      ResTags.Add(Tag);
      ResVals.Add(ValT);
      ResErrs.Add(ErrT);
    end;
  end;
end;

procedure TDelSafeEmitterC.CollectTypedMonadsFromExpr(Expr: TASTExpr; OptTags, OptInners, ResTags, ResVals, ResErrs: TStrings);
var
  I, Cnt, AddedB: Integer;
  Call: TASTCallExpr;
  ME: TASTMatchExpr;
  CaseN: TASTMatchCase;
  MT, BName, BType: string;
begin
  if not Assigned(Expr) then Exit;
  if Expr is TASTIdentifierExpr then
  begin
    if TASTIdentifierExpr(Expr).ResolvedMonadType <> '' then
      CollectTypedMonadsFromType(TASTIdentifierExpr(Expr).ResolvedMonadType, OptTags, OptInners, ResTags, ResVals, ResErrs);
    if TASTIdentifierExpr(Expr).IsFnValueRef and (TASTIdentifierExpr(Expr).ResolvedFnType <> '') then
    begin
      CollectTypedMonadsFromType(TASTIdentifierExpr(Expr).ResolvedFnType, OptTags, OptInners, ResTags, ResVals, ResErrs);
      RegisterThunkFunc(TASTIdentifierExpr(Expr).Name);
    end;
  end
  else if Expr is TASTMemberAccessExpr then
    CollectTypedMonadsFromExpr(TASTMemberAccessExpr(Expr).Target, OptTags, OptInners, ResTags, ResVals, ResErrs)
  else if Expr is TASTBinaryExpr then
  begin
    CollectTypedMonadsFromExpr(TASTBinaryExpr(Expr).Left, OptTags, OptInners, ResTags, ResVals, ResErrs);
    CollectTypedMonadsFromExpr(TASTBinaryExpr(Expr).Right, OptTags, OptInners, ResTags, ResVals, ResErrs);
  end
  else if Expr is TASTUnaryExpr then
  begin
    if TASTUnaryExpr(Expr).Op = '?' then
      CollectTypedMonadsFromType(GetExprTypeName(TASTUnaryExpr(Expr).Expr), OptTags, OptInners, ResTags, ResVals, ResErrs);
    CollectTypedMonadsFromExpr(TASTUnaryExpr(Expr).Expr, OptTags, OptInners, ResTags, ResVals, ResErrs);
  end
  else if Expr is TASTCastExpr then
    CollectTypedMonadsFromExpr(TASTCastExpr(Expr).Expr, OptTags, OptInners, ResTags, ResVals, ResErrs)
  else if Expr is TASTAwaitExpr then
  begin
    CollectTypedMonadsFromExpr(TASTAwaitExpr(Expr).Expr, OptTags, OptInners, ResTags, ResVals, ResErrs);
    CollectTypedMonadsFromType(GetExprTypeName(TASTAwaitExpr(Expr).Expr), OptTags, OptInners, ResTags, ResVals, ResErrs);
  end
  else if Expr is TASTSpawnExpr then
  begin
    RegisterSpawn(TASTSpawnExpr(Expr));
    if TASTSpawnExpr(Expr).ResolvedTaskType <> '' then
      CollectTypedMonadsFromType(TASTSpawnExpr(Expr).ResolvedTaskType, OptTags, OptInners, ResTags, ResVals, ResErrs);
    for I := 0 to TASTSpawnExpr(Expr).CaptureTypes.Count - 1 do
      CollectTypedMonadsFromType(TASTSpawnExpr(Expr).CaptureTypes[I], OptTags, OptInners, ResTags, ResVals, ResErrs);
    CollectTypedMonadsFromExpr(TASTSpawnExpr(Expr).CallExpr, OptTags, OptInners, ResTags, ResVals, ResErrs);
  end
  else if Expr is TASTCallExpr then
  begin
    Call := TASTCallExpr(Expr);
    if SameText(Call.Callee, 'NewChannel') and (Call.GenericArgs.Count = 1) then
      CollectTypedMonadsFromType('Channel<' + Call.GenericArgs[0] + '>', OptTags, OptInners, ResTags, ResVals, ResErrs);
    if Assigned(Call.CalleeExpr) then
      CollectTypedMonadsFromExpr(Call.CalleeExpr, OptTags, OptInners, ResTags, ResVals, ResErrs);
    if Call.IsIndirectCall and (Call.IndirectFnType <> '') then
      CollectTypedMonadsFromType(Call.IndirectFnType, OptTags, OptInners, ResTags, ResVals, ResErrs);
    if Call.ResolvedMonadType <> '' then
      CollectTypedMonadsFromType(Call.ResolvedMonadType, OptTags, OptInners, ResTags, ResVals, ResErrs)
    else if SameText(Call.Callee, 'SpanFromPtr') and (Call.GenericArgs.Count = 1) then
      CollectTypedMonadsFromType('Span<' + Call.GenericArgs[0] + '>', OptTags, OptInners, ResTags, ResVals, ResErrs)
    else if (SameText(Call.Callee, 'SpanFromArray') or SameText(Call.Callee, 'AsSpan') or
             SameText(Call.Callee, 'AsReadOnlySpan') or SameText(Call.Callee, 'AsBytes') or
             SameText(Call.Callee, 'SubSpan')) and
            (Call.Args.Count >= 1) then
      CollectTypedMonadsFromType(GetExprTypeName(Call), OptTags, OptInners, ResTags, ResVals, ResErrs)
    else if (Call.Callee = 'Some') and (Call.Args.Count >= 1) then
      CollectTypedMonadsFromType('Option<' + GetExprTypeName(TASTCallArg(Call.Args[0]).Expr) + '>', OptTags, OptInners, ResTags, ResVals, ResErrs)
    else if ((Call.Callee = 'Ok') and (Call.Args.Count >= 1)) or (Call.Callee = 'Err') then
      CollectTypedMonadsFromType(GetExprTypeName(Call), OptTags, OptInners, ResTags, ResVals, ResErrs)
    else if SameText(Call.Callee, 'TryStrToInt') then
      CollectTypedMonadsFromType('Option<Int32>', OptTags, OptInners, ResTags, ResVals, ResErrs)
    else if SameText(Call.Callee, 'TryStrToFloat') then
      CollectTypedMonadsFromType('Option<Float64>', OptTags, OptInners, ResTags, ResVals, ResErrs);
    for I := 0 to Call.Args.Count - 1 do
      CollectTypedMonadsFromExpr(TASTCallArg(Call.Args[I]).Expr, OptTags, OptInners, ResTags, ResVals, ResErrs);
  end
  else if Expr is TASTIndexExpr then
  begin
    CollectTypedMonadsFromExpr(TASTIndexExpr(Expr).Target, OptTags, OptInners, ResTags, ResVals, ResErrs);
    for I := 0 to TASTIndexExpr(Expr).Indices.Count - 1 do
      CollectTypedMonadsFromExpr(TASTExpr(TASTIndexExpr(Expr).Indices[I]), OptTags, OptInners, ResTags, ResVals, ResErrs);
  end
  else if Expr is TASTSetLiteralExpr then
  begin
    for I := 0 to TASTSetLiteralExpr(Expr).Elements.Count - 1 do
      CollectTypedMonadsFromExpr(TASTExpr(TASTSetLiteralExpr(Expr).Elements[I]), OptTags, OptInners, ResTags, ResVals, ResErrs);
  end
  else if Expr is TASTMapLiteralExpr then
  begin
    for I := 0 to TASTMapLiteralExpr(Expr).Keys.Count - 1 do
    begin
      CollectTypedMonadsFromExpr(TASTExpr(TASTMapLiteralExpr(Expr).Keys[I]), OptTags, OptInners, ResTags, ResVals, ResErrs);
      CollectTypedMonadsFromExpr(TASTExpr(TASTMapLiteralExpr(Expr).Values[I]), OptTags, OptInners, ResTags, ResVals, ResErrs);
    end;
  end
  else if Expr is TASTIfExpr then
  begin
    CollectTypedMonadsFromExpr(TASTIfExpr(Expr).Condition, OptTags, OptInners, ResTags, ResVals, ResErrs);
    CollectTypedMonadsFromExpr(TASTIfExpr(Expr).ThenExpr, OptTags, OptInners, ResTags, ResVals, ResErrs);
    CollectTypedMonadsFromExpr(TASTIfExpr(Expr).ElseExpr, OptTags, OptInners, ResTags, ResVals, ResErrs);
  end
  else if Expr is TASTMatchExpr then
  begin
    ME := TASTMatchExpr(Expr);
    CollectTypedMonadsFromExpr(ME.Expr, OptTags, OptInners, ResTags, ResVals, ResErrs);
    MT := ResolveAliasType(GetExprTypeName(ME.Expr));
    CollectTypedMonadsFromType(MT, OptTags, OptInners, ResTags, ResVals, ResErrs);
    for I := 0 to ME.Cases.Count - 1 do
    begin
      CaseN := TASTMatchCase(ME.Cases[I]);
      Cnt := GetMatchArmBindingCount(CaseN);
      for AddedB := 0 to Cnt - 1 do
      begin
        GetMatchArmBindingInfo(CaseN, AddedB, MT, BName, BType);
        if (BName <> '') and (BName <> '_') then
        begin
          FMatchBindNames.Add(BName);
          FMatchBindTypes.Add(BType);
        end;
      end;
      try
        CollectTypedMonadsFromExpr(CaseN.Guard, OptTags, OptInners, ResTags, ResVals, ResErrs);
        CollectTypedMonadsFromExpr(CaseN.ValueExpr, OptTags, OptInners, ResTags, ResVals, ResErrs);
      finally
        for AddedB := 0 to Cnt - 1 do
        begin
          GetMatchArmBindingInfo(CaseN, AddedB, MT, BName, BType);
          if (BName <> '') and (BName <> '_') then PopMatchBindings(1);
        end;
      end;
    end;
  end
  else if Expr is TASTTupleLiteralExpr then
  begin
    if TASTTupleLiteralExpr(Expr).ResolvedType <> '' then
      CollectTypedMonadsFromType(TASTTupleLiteralExpr(Expr).ResolvedType, OptTags, OptInners, ResTags, ResVals, ResErrs);
    for I := 0 to TASTTupleLiteralExpr(Expr).Elements.Count - 1 do
      CollectTypedMonadsFromExpr(TASTExpr(TASTTupleLiteralExpr(Expr).Elements[I]), OptTags, OptInners, ResTags, ResVals, ResErrs);
  end
  else if Expr is TASTLambdaExpr then
  begin
    RegisterLambda(TASTLambdaExpr(Expr));
    if TASTLambdaExpr(Expr).ResolvedFnType <> '' then
      CollectTypedMonadsFromType(TASTLambdaExpr(Expr).ResolvedFnType, OptTags, OptInners, ResTags, ResVals, ResErrs);
    for I := 0 to TASTLambdaExpr(Expr).Params.Count - 1 do
      CollectTypedMonadsFromType(TASTParam(TASTLambdaExpr(Expr).Params[I]).TypeName, OptTags, OptInners, ResTags, ResVals, ResErrs);
    if TASTLambdaExpr(Expr).ReturnType <> '' then
      CollectTypedMonadsFromType(TASTLambdaExpr(Expr).ReturnType, OptTags, OptInners, ResTags, ResVals, ResErrs);
    for I := 0 to TASTLambdaExpr(Expr).CaptureTypes.Count - 1 do
      CollectTypedMonadsFromType(TASTLambdaExpr(Expr).CaptureTypes[I], OptTags, OptInners, ResTags, ResVals, ResErrs);
    CollectTypedMonadsFromExpr(TASTLambdaExpr(Expr).BodyExpr, OptTags, OptInners, ResTags, ResVals, ResErrs);
    CollectTypedMonadsFromStmts(TASTLambdaExpr(Expr).BodyStmts, OptTags, OptInners, ResTags, ResVals, ResErrs);
  end;
end;

procedure TDelSafeEmitterC.CollectTypedMonadsFromStmts(Stmts: TASTNodeList; OptTags, OptInners, ResTags, ResVals, ResErrs: TStrings);
var
  I, J, K, Cnt: Integer;
  S: TASTStmt;
  VD: TASTVarDecl;
  ForS: TASTForStmt;
  MS: TASTMatchStmt;
  CN: TASTMatchCase;
  MT, BName, BType: string;
begin
  if not Assigned(Stmts) then Exit;
  for I := 0 to Stmts.Count - 1 do
  begin
    S := TASTStmt(Stmts[I]);
    if S is TASTVarDeclStmt then
    begin
      for K := 0 to TASTVarDeclStmt(S).Decls.Count - 1 do
      begin
        VD := TASTVarDecl(TASTVarDeclStmt(S).Decls[K]);
        CollectTypedMonadsFromType(VD.TypeName, OptTags, OptInners, ResTags, ResVals, ResErrs);
        CollectTypedMonadsFromExpr(VD.InitialExpr, OptTags, OptInners, ResTags, ResVals, ResErrs);
      end;
    end
    else if S is TASTAssignStmt then
    begin
      CollectTypedMonadsFromExpr(TASTAssignStmt(S).Target, OptTags, OptInners, ResTags, ResVals, ResErrs);
      CollectTypedMonadsFromExpr(TASTAssignStmt(S).Expr, OptTags, OptInners, ResTags, ResVals, ResErrs);
    end
    else if S is TASTCallStmt then
      CollectTypedMonadsFromExpr(TASTCallStmt(S).CallExpr, OptTags, OptInners, ResTags, ResVals, ResErrs)
    else if S is TASTExprStmt then
      CollectTypedMonadsFromExpr(TASTExprStmt(S).Expr, OptTags, OptInners, ResTags, ResVals, ResErrs)
    else if S is TASTReturnStmt then
      CollectTypedMonadsFromExpr(TASTReturnStmt(S).Expr, OptTags, OptInners, ResTags, ResVals, ResErrs)
    else if S is TASTIfStmt then
    begin
      CollectTypedMonadsFromExpr(TASTIfStmt(S).Condition, OptTags, OptInners, ResTags, ResVals, ResErrs);
      CollectTypedMonadsFromStmts(TASTIfStmt(S).ThenBranch, OptTags, OptInners, ResTags, ResVals, ResErrs);
      CollectTypedMonadsFromStmts(TASTIfStmt(S).ElseBranch, OptTags, OptInners, ResTags, ResVals, ResErrs);
    end
    else if S is TASTWhileStmt then
    begin
      CollectTypedMonadsFromExpr(TASTWhileStmt(S).Condition, OptTags, OptInners, ResTags, ResVals, ResErrs);
      CollectTypedMonadsFromStmts(TASTWhileStmt(S).Body, OptTags, OptInners, ResTags, ResVals, ResErrs);
    end
    else if S is TASTForStmt then
    begin
      ForS := TASTForStmt(S);
      CollectTypedMonadsFromExpr(ForS.StartExpr, OptTags, OptInners, ResTags, ResVals, ResErrs);
      CollectTypedMonadsFromExpr(ForS.EndExpr, OptTags, OptInners, ResTags, ResVals, ResErrs);
      CollectTypedMonadsFromExpr(ForS.CollectionExpr, OptTags, OptInners, ResTags, ResVals, ResErrs);
      CollectTypedMonadsFromStmts(ForS.Body, OptTags, OptInners, ResTags, ResVals, ResErrs);
    end
    else if S is TASTRepeatStmt then
    begin
      CollectTypedMonadsFromStmts(TASTRepeatStmt(S).Body, OptTags, OptInners, ResTags, ResVals, ResErrs);
      CollectTypedMonadsFromExpr(TASTRepeatStmt(S).Condition, OptTags, OptInners, ResTags, ResVals, ResErrs);
    end
    else if S is TASTUnsafeStmt then
      CollectTypedMonadsFromStmts(TASTUnsafeStmt(S).Body, OptTags, OptInners, ResTags, ResVals, ResErrs)
    else if S is TASTTryStmt then
    begin
      CollectTypedMonadsFromStmts(TASTTryStmt(S).TryBody, OptTags, OptInners, ResTags, ResVals, ResErrs);
      CollectTypedMonadsFromStmts(TASTTryStmt(S).ExceptBody, OptTags, OptInners, ResTags, ResVals, ResErrs);
    end
    else if S is TASTMatchStmt then
    begin
      MS := TASTMatchStmt(S);
      CollectTypedMonadsFromExpr(MS.Expr, OptTags, OptInners, ResTags, ResVals, ResErrs);
      MT := ResolveAliasType(GetExprTypeName(MS.Expr));
      CollectTypedMonadsFromType(MT, OptTags, OptInners, ResTags, ResVals, ResErrs);
      for K := 0 to MS.Cases.Count - 1 do
      begin
        CN := TASTMatchCase(MS.Cases[K]);
        Cnt := GetMatchArmBindingCount(CN);
        for J := 0 to Cnt - 1 do
        begin
          GetMatchArmBindingInfo(CN, J, MT, BName, BType);
          if (BName <> '') and (BName <> '_') then
          begin
            FMatchBindNames.Add(BName);
            FMatchBindTypes.Add(BType);
          end;
        end;
        try
          CollectTypedMonadsFromExpr(CN.Guard, OptTags, OptInners, ResTags, ResVals, ResErrs);
          CollectTypedMonadsFromStmts(CN.Body, OptTags, OptInners, ResTags, ResVals, ResErrs);
        finally
          for J := 0 to Cnt - 1 do
          begin
            GetMatchArmBindingInfo(CN, J, MT, BName, BType);
            if (BName <> '') and (BName <> '_') then PopMatchBindings(1);
          end;
        end;
      end;
    end;
  end;
end;

procedure TDelSafeEmitterC.CollectTypedMonadsFromModule(AModule: TASTModule; OptTags, OptInners, ResTags, ResVals, ResErrs: TStrings);
var
  I, J, K: Integer;
  Node: TASTNode;
  Rec: TASTRecordDecl;
  Enm: TASTEnumDecl;
  VarN: TASTEnumVariant;
  Func, OldFunc: TASTFunction;
  OldProg: TASTProgramBlock;
begin
  for I := 0 to AModule.Types.Count - 1 do
  begin
    Node := AModule.Types[I];
    if Node is TASTRecordDecl then
    begin
      Rec := TASTRecordDecl(Node);
      if Rec.GenericParams.Count = 0 then
        for J := 0 to Rec.Fields.Count - 1 do
          CollectTypedMonadsFromType(TASTRecordField(Rec.Fields[J]).TypeName, OptTags, OptInners, ResTags, ResVals, ResErrs);
    end
    else if Node is TASTEnumDecl then
    begin
      Enm := TASTEnumDecl(Node);
      for J := 0 to Enm.Variants.Count - 1 do
      begin
        VarN := TASTEnumVariant(Enm.Variants[J]);
        for K := 0 to VarN.Fields.Count - 1 do
          CollectTypedMonadsFromType(TASTRecordField(VarN.Fields[K]).TypeName, OptTags, OptInners, ResTags, ResVals, ResErrs);
      end;
    end
    else if Node is TASTArrayDecl then
      CollectTypedMonadsFromType(TASTArrayDecl(Node).ElemType, OptTags, OptInners, ResTags, ResVals, ResErrs)
    else if Node is TASTMapDecl then
    begin
      CollectTypedMonadsFromType(TASTMapDecl(Node).KeyType, OptTags, OptInners, ResTags, ResVals, ResErrs);
      CollectTypedMonadsFromType(TASTMapDecl(Node).ValType, OptTags, OptInners, ResTags, ResVals, ResErrs);
    end
    else if Node is TASTTypeAliasDecl then
      CollectTypedMonadsFromType(TASTTypeAliasDecl(Node).TargetType, OptTags, OptInners, ResTags, ResVals, ResErrs);
  end;

  for I := 0 to AModule.ModuleVars.Count - 1 do
  begin
    CollectTypedMonadsFromType(TASTVarDecl(AModule.ModuleVars[I]).TypeName, OptTags, OptInners, ResTags, ResVals, ResErrs);
    CollectTypedMonadsFromExpr(TASTVarDecl(AModule.ModuleVars[I]).InitialExpr, OptTags, OptInners, ResTags, ResVals, ResErrs);
  end;

  OldFunc := FCurrentFunc;
  OldProg := FProgramBlock;
  try
    for I := 0 to AModule.Functions.Count - 1 do
    begin
      Func := TASTFunction(AModule.Functions[I]);
      if (Func.GenericParams.Count > 0) or (Func.GenericParam <> '') then Continue;
      FCurrentFunc := Func;
      FProgramBlock := nil;
      if not Func.IsProcedure then
        CollectTypedMonadsFromType(Func.ReturnType, OptTags, OptInners, ResTags, ResVals, ResErrs);
      if Func.IsAsync then
        CollectTypedMonadsFromType('Task<' + Func.ReturnType + '>', OptTags, OptInners, ResTags, ResVals, ResErrs);
      for J := 0 to Func.Params.Count - 1 do
        CollectTypedMonadsFromType(TASTParam(Func.Params[J]).TypeName, OptTags, OptInners, ResTags, ResVals, ResErrs);
      for J := 0 to Func.LocalVars.Count - 1 do
      begin
        CollectTypedMonadsFromType(TASTVarDecl(Func.LocalVars[J]).TypeName, OptTags, OptInners, ResTags, ResVals, ResErrs);
        CollectTypedMonadsFromExpr(TASTVarDecl(Func.LocalVars[J]).InitialExpr, OptTags, OptInners, ResTags, ResVals, ResErrs);
      end;
      CollectTypedMonadsFromStmts(Func.Body, OptTags, OptInners, ResTags, ResVals, ResErrs);
    end;

    CollectTypedMonadsFromStmts(AModule.InitBody, OptTags, OptInners, ResTags, ResVals, ResErrs);
    CollectTypedMonadsFromStmts(AModule.FiniBody, OptTags, OptInners, ResTags, ResVals, ResErrs);

    if Assigned(AModule.ProgramBlock) then
    begin
      FCurrentFunc := nil;
      FProgramBlock := AModule.ProgramBlock;
      for J := 0 to AModule.ProgramBlock.LocalVars.Count - 1 do
      begin
        CollectTypedMonadsFromType(TASTVarDecl(AModule.ProgramBlock.LocalVars[J]).TypeName, OptTags, OptInners, ResTags, ResVals, ResErrs);
        CollectTypedMonadsFromExpr(TASTVarDecl(AModule.ProgramBlock.LocalVars[J]).InitialExpr, OptTags, OptInners, ResTags, ResVals, ResErrs);
      end;
      CollectTypedMonadsFromStmts(AModule.ProgramBlock.Body, OptTags, OptInners, ResTags, ResVals, ResErrs);
    end;
  finally
    FCurrentFunc := OldFunc;
    FProgramBlock := OldProg;
  end;
end;

procedure TDelSafeEmitterC.EmitTypedOptionDecl(const Tag, InnerT: string);
begin
  Emit(Format('typedef struct { bool is_some; bool is_none; %s value; } DelSafeOpt_%s;', [EmitTypeRef(InnerT), Tag]));
end;

procedure TDelSafeEmitterC.EmitTypedResultDecl(const Tag, ValT, ErrT: string);
begin
  Emit(Format('typedef struct { bool is_ok; bool is_err; %s value; %s error; } DelSafeRes_%s;',
    [EmitTypeRef(ValT), EmitTypeRef(ErrT), Tag]));
end;

procedure TDelSafeEmitterC.EmitTypedMonadHelpers(OptTags, OptInners, ResTags, ResVals, ResErrs: TStrings);
var
  I: Integer;
  T, InnerC, ValC, ErrC: string;
begin
  for I := 0 to OptTags.Count - 1 do
  begin
    T := OptTags[I];
    InnerC := EmitTypeRef(OptInners[I]);
    Emit(Format('static inline DelSafeOpt_%s DelSafeSome_%s(%s v) { DelSafeOpt_%s r; memset(&r, 0, sizeof(r)); r.is_some = true; r.value = v; return r; }',
      [T, T, InnerC, T]));
    Emit(Format('static inline DelSafeOpt_%s DelSafeNone_%s(void) { DelSafeOpt_%s r; memset(&r, 0, sizeof(r)); r.is_none = true; return r; }',
      [T, T, T]));
  end;

  for I := 0 to ResTags.Count - 1 do
  begin
    T := ResTags[I];
    ValC := EmitTypeRef(ResVals[I]);
    ErrC := EmitTypeRef(ResErrs[I]);
    Emit(Format('static inline DelSafeRes_%s DelSafeOk_%s(%s v) { DelSafeRes_%s r; memset(&r, 0, sizeof(r)); r.is_ok = true; r.value = v; return r; }',
      [T, T, ValC, T]));
    Emit(Format('static inline DelSafeRes_%s DelSafeErr_%s(%s e) { DelSafeRes_%s r; memset(&r, 0, sizeof(r)); r.is_err = true; r.error = e; return r; }',
      [T, T, ErrC, T]));
  end;
  if (OptTags.Count > 0) or (ResTags.Count > 0) then Emit('');
end;

procedure TDelSafeEmitterC.EmitTopologicalTypesAndMonads(const TypeUsed: array of Boolean;
  OptTags, OptInners: TStrings; const OptUsed: array of Boolean;
  ResTags, ResVals, ResErrs: TStrings; const ResUsed: array of Boolean);
var
  ItemKind, ItemIdx: array of Integer;
  ItemKey: array of string;
  ItemDeps: array of TStringList;
  ItemEmitted: array of Boolean;
  Count, I, J, K, Rem, ReadyIdx: Integer;
  Node: TASTNode;
  Rec: TASTRecordDecl;
  Enm: TASTEnumDecl;
  VarN: TASTEnumVariant;
  FnParams: TStringList;
  FnRet, CRet, ParamList: string;

  procedure AddDepToList(Deps: TStrings; const TStr: string);
  var
    T, InnerT, VT, ET, M: string;
    POf: Integer;
  begin
    T := ResolveAliasType(Trim(TStr));
    if (T = '') or (Pos('^', T) = 1) or (Pos('Box<', T) = 1) or
       (T = 'Int8') or (T = 'Int16') or (T = 'Int32') or (T = 'Int64') or
       (T = 'UInt8') or (T = 'UInt16') or (T = 'UInt32') or (T = 'UInt64') or
       (T = 'Float32') or (T = 'Float64') or (T = 'Bool') or (T = 'Char') or
       (T = 'String') or (T = 'Pointer') then
      Exit;
    if IsSpanType(T, InnerT) then
    begin
      Deps.Add('__SPAN_' + UpperCase(SpanTypeTag(InnerT)));
      Exit;
    end;
    if Pos('cfn(', T) = 1 then
    begin
      Deps.Add('__CFN_' + UpperCase(CFnTypeTag(T)));
      Exit;
    end;
    if Pos('fn(', T) = 1 then
    begin
      Deps.Add('__FN_' + UpperCase(FnTypeTag(T)));
      Exit;
    end;
    if Pos('array of ', T) = 1 then
    begin
      AddDepToList(Deps, Copy(T, 10, Length(T)));
      Exit;
    end;
    if Pos('array[', T) = 1 then
    begin
      POf := Pos(' of ', T);
      if POf > 0 then AddDepToList(Deps, Copy(T, POf + 4, Length(T)));
      Exit;
    end;
    if IsMapType(T, VT, ET) then Exit;
    if (Copy(T, 1, 5) = 'Task<') and (T[Length(T)] = '>') then
    begin
      InnerT := Trim(Copy(T, 6, Length(T) - 6));
      if InnerT = '' then InnerT := 'Void';
      Deps.Add('__TASK_' + UpperCase(MangleTypeTag(InnerT)));
      Exit;
    end;
    if (Copy(T, 1, 8) = 'Channel<') and (T[Length(T)] = '>') then
    begin
      InnerT := Trim(Copy(T, 9, Length(T) - 9));
      if InnerT = '' then InnerT := 'Int32';
      Deps.Add('__CHAN_' + UpperCase(MangleTypeTag(InnerT)));
      Exit;
    end;
    if IsTypedValueOption(T, InnerT) then
    begin
      Deps.Add('__OPT_' + UpperCase(MangleTypeTag(InnerT)));
      Exit;
    end;
    if IsTypedResult(T, VT, ET) then
    begin
      M := MangleTypeTag(VT) + '__' + MangleTypeTag(ET);
      Deps.Add('__RES_' + UpperCase(M));
      Exit;
    end;
    Deps.Add(UpperCase(T));
  end;

  function AllDepsEmitted(Idx: Integer): Boolean;
  var
    D, M: Integer;
    DepKey: string;
  begin
    Result := True;
    for D := 0 to ItemDeps[Idx].Count - 1 do
    begin
      DepKey := ItemDeps[Idx][D];
      if DepKey = ItemKey[Idx] then Continue;
      for M := 0 to Count - 1 do
        if (not ItemEmitted[M]) and (ItemKey[M] = DepKey) then
          Exit(False);
    end;
  end;

  procedure AppendItem(Kind, Idx: Integer; const Key: string);
  begin
    SetLength(ItemKind, Count + 1);
    SetLength(ItemIdx, Count + 1);
    SetLength(ItemKey, Count + 1);
    SetLength(ItemDeps, Count + 1);
    SetLength(ItemEmitted, Count + 1);
    ItemKind[Count] := Kind;
    ItemIdx[Count] := Idx;
    ItemKey[Count] := Key;
    ItemDeps[Count] := TStringList.Create;
    ItemEmitted[Count] := False;
    Inc(Count);
  end;

begin
  Count := 0;
  for I := 0 to FModule.Types.Count - 1 do
  begin
    if not TypeUsed[I] then Continue;
    Node := TASTNode(FModule.Types[I]);
    if (Node is TASTRecordDecl) and (TASTRecordDecl(Node).GenericParams.Count > 0) then Continue;
    if Node is TASTMapDecl then Continue;
    if Node is TASTRecordDecl then
    begin
      Rec := TASTRecordDecl(Node);
      AppendItem(0, I, UpperCase(Rec.Name));
      for J := 0 to Rec.Fields.Count - 1 do
        AddDepToList(ItemDeps[Count - 1], TASTRecordField(Rec.Fields[J]).TypeName);
    end
    else if Node is TASTEnumDecl then
    begin
      Enm := TASTEnumDecl(Node);
      AppendItem(0, I, UpperCase(Enm.Name));
      if Enm.HasPayload then
        for J := 0 to Enm.Variants.Count - 1 do
        begin
          VarN := TASTEnumVariant(Enm.Variants[J]);
          for K := 0 to VarN.Fields.Count - 1 do
            AddDepToList(ItemDeps[Count - 1], TASTRecordField(VarN.Fields[K]).TypeName);
        end;
    end
    else if Node is TASTArrayDecl then
    begin
      AppendItem(0, I, UpperCase(TASTArrayDecl(Node).Name));
      AddDepToList(ItemDeps[Count - 1], TASTArrayDecl(Node).ElemType);
    end
    else if Node is TASTSetDecl then
      AppendItem(0, I, UpperCase(TASTSetDecl(Node).Name))
    else if Node is TASTSubrangeDecl then
      AppendItem(0, I, UpperCase(TASTSubrangeDecl(Node).Name))
    else if Node is TASTTypeAliasDecl then
    begin
      AppendItem(0, I, UpperCase(TASTTypeAliasDecl(Node).Name));
      AddDepToList(ItemDeps[Count - 1], TASTTypeAliasDecl(Node).TargetType);
    end;
  end;

  for I := 0 to OptTags.Count - 1 do
    if (I <= High(OptUsed)) and OptUsed[I] then
    begin
      AppendItem(1, I, '__OPT_' + UpperCase(OptTags[I]));
      AddDepToList(ItemDeps[Count - 1], OptInners[I]);
    end;

  for I := 0 to ResTags.Count - 1 do
    if (I <= High(ResUsed)) and ResUsed[I] then
    begin
      AppendItem(2, I, '__RES_' + UpperCase(ResTags[I]));
      AddDepToList(ItemDeps[Count - 1], ResVals[I]);
      AddDepToList(ItemDeps[Count - 1], ResErrs[I]);
    end;

  FnParams := TStringList.Create;
  try
    for I := 0 to FFnTags.Count - 1 do
    begin
      AppendItem(4, I, '__FN_' + UpperCase(FFnTags[I]));
      if SplitFnType(FFnSigs[I], FnParams, FnRet) then
      begin
        for J := 0 to FnParams.Count - 1 do
          AddDepToList(ItemDeps[Count - 1], FnParams[J]);
        AddDepToList(ItemDeps[Count - 1], FnRet);
      end;
    end;
    for I := 0 to FCFnTags.Count - 1 do
    begin
      if (not FInHeaderEmit) and (FHeaderCFnTags.IndexOf(FCFnTags[I]) >= 0) then
        Continue;
      AppendItem(7, I, '__CFN_' + UpperCase(FCFnTags[I]));
      if SplitCFnType(FCFnSigs[I], FnParams, FnRet) then
      begin
        for J := 0 to FnParams.Count - 1 do
          AddDepToList(ItemDeps[Count - 1], FnParams[J]);
        if (FnRet <> '') and (not SameText(FnRet, 'Void')) then
          AddDepToList(ItemDeps[Count - 1], FnRet);
      end;
    end;
  finally
    FnParams.Free;
  end;

  for I := 0 to FTaskTags.Count - 1 do
  begin
    AppendItem(5, I, '__TASK_' + UpperCase(FTaskTags[I]));
    if (FTaskInners[I] <> '') and (not SameText(FTaskInners[I], 'Void')) then
      AddDepToList(ItemDeps[Count - 1], FTaskInners[I]);
  end;

  for I := 0 to FChanTags.Count - 1 do
  begin
    AppendItem(6, I, '__CHAN_' + UpperCase(FChanTags[I]));
    AddDepToList(ItemDeps[Count - 1], FChanElems[I]);
  end;

  for I := 0 to FSpanTags.Count - 1 do
  begin
    if (not FInHeaderEmit) and (FHeaderSpanTags.IndexOf(FSpanTags[I]) >= 0) then
      Continue;
    AppendItem(8, I, '__SPAN_' + UpperCase(FSpanTags[I]));
    AddDepToList(ItemDeps[Count - 1], FSpanElems[I]);
  end;

  try
    Rem := Count;
    while Rem > 0 do
    begin
      ReadyIdx := -1;
      for I := 0 to Count - 1 do
        if (not ItemEmitted[I]) and AllDepsEmitted(I) then
        begin
          ReadyIdx := I;
          Break;
        end;
      if ReadyIdx = -1 then
        for I := 0 to Count - 1 do
          if not ItemEmitted[I] then
          begin
            ReadyIdx := I;
            Break;
          end;
      if ReadyIdx = -1 then Break;
      ItemEmitted[ReadyIdx] := True;
      Dec(Rem);

      if ItemKind[ReadyIdx] = 0 then
      begin
        Node := TASTNode(FModule.Types[ItemIdx[ReadyIdx]]);
        if Node is TASTRecordDecl then EmitRecordDecl(TASTRecordDecl(Node))
        else if Node is TASTEnumDecl then EmitEnumDecl(TASTEnumDecl(Node))
        else if Node is TASTArrayDecl then EmitArrayDecl(TASTArrayDecl(Node))
        else if Node is TASTSetDecl then EmitSetDecl(TASTSetDecl(Node))
        else if Node is TASTSubrangeDecl then EmitSubrangeDecl(TASTSubrangeDecl(Node))
        else if Node is TASTTypeAliasDecl then EmitTypeAliasDecl(TASTTypeAliasDecl(Node));
      end
      else if ItemKind[ReadyIdx] = 1 then
        EmitTypedOptionDecl(OptTags[ItemIdx[ReadyIdx]], OptInners[ItemIdx[ReadyIdx]])
      else if ItemKind[ReadyIdx] = 2 then
        EmitTypedResultDecl(ResTags[ItemIdx[ReadyIdx]], ResVals[ItemIdx[ReadyIdx]], ResErrs[ItemIdx[ReadyIdx]])
      else if ItemKind[ReadyIdx] = 4 then
      begin
        FnParams := TStringList.Create;
        try
          if SplitFnType(FFnSigs[ItemIdx[ReadyIdx]], FnParams, FnRet) then
          begin
            if (FnRet = '') or (FnRet = 'Void') then CRet := 'void'
            else CRet := EmitTypeRef(FnRet);
            ParamList := 'void* _env';
            for J := 0 to FnParams.Count - 1 do
              ParamList := ParamList + ', ' + EmitTypeRef(FnParams[J]);
            Emit(Format('#ifndef DELSAFE_FN_%s_DEFINED', [FFnTags[ItemIdx[ReadyIdx]]]));
            Emit(Format('#define DELSAFE_FN_%s_DEFINED', [FFnTags[ItemIdx[ReadyIdx]]]));
            Emit(Format('typedef struct { %s (*fn)(%s); void* env; } DelSafeFn_%s;',
              [CRet, ParamList, FFnTags[ItemIdx[ReadyIdx]]]));
            Emit('#endif');
          end;
        finally
          FnParams.Free;
        end;
      end
      else if ItemKind[ReadyIdx] = 7 then
      begin
        if (not FInHeaderEmit) and (FHeaderCFnTags.IndexOf(FCFnTags[ItemIdx[ReadyIdx]]) >= 0) then
          Continue;
        FnParams := TStringList.Create;
        try
          if SplitCFnType(FCFnSigs[ItemIdx[ReadyIdx]], FnParams, FnRet) then
          begin
            if (FnRet = '') or SameText(FnRet, 'Void') then CRet := 'void'
            else CRet := EmitTypeRef(FnRet);
            ParamList := '';
            for J := 0 to FnParams.Count - 1 do
            begin
              if J > 0 then ParamList := ParamList + ', ';
              ParamList := ParamList + EmitTypeRef(FnParams[J]);
            end;
            if ParamList = '' then ParamList := 'void';
            Emit(Format('#ifndef DELSAFE_CFN_%s_DEFINED', [FCFnTags[ItemIdx[ReadyIdx]]]));
            Emit(Format('#define DELSAFE_CFN_%s_DEFINED', [FCFnTags[ItemIdx[ReadyIdx]]]));
            Emit(Format('typedef %s (*DelSafeCFn_%s)(%s);',
              [CRet, FCFnTags[ItemIdx[ReadyIdx]], ParamList]));
            Emit('#endif');
          end;
        finally
          FnParams.Free;
        end;
      end
      else if ItemKind[ReadyIdx] = 8 then
      begin
        if (not FInHeaderEmit) and (FHeaderSpanTags.IndexOf(FSpanTags[ItemIdx[ReadyIdx]]) >= 0) then
          Continue;
        Emit(Format('#ifndef DELSAFE_SPAN_%s_DEFINED', [FSpanTags[ItemIdx[ReadyIdx]]]));
        Emit(Format('#define DELSAFE_SPAN_%s_DEFINED', [FSpanTags[ItemIdx[ReadyIdx]]]));
        Emit(Format('typedef struct { %s* ptr; size_t len; } DelSafeSpan_%s;',
          [EmitTypeRef(FSpanElems[ItemIdx[ReadyIdx]]), FSpanTags[ItemIdx[ReadyIdx]]]));
        Emit('#endif');
      end
      else if ItemKind[ReadyIdx] = 5 then
      begin
        FnRet := FTaskTags[ItemIdx[ReadyIdx]];
        ParamList := FTaskInners[ItemIdx[ReadyIdx]];
        Emit('typedef struct {');
        IncIndent;
        Emit('DelSafeThreadHandle thread;');
        Emit('bool has_thread;');
        Emit('bool is_completed;');
        if (ParamList <> '') and (not SameText(ParamList, 'Void')) then
          Emit(Format('%s value;', [EmitTypeRef(ParamList)]));
        DecIndent;
        Emit(Format('} DelSafeTaskState_%s;', [FnRet]));
        Emit('typedef struct {');
        IncIndent;
        Emit(Format('DelSafeTaskState_%s* state;', [FnRet]));
        Emit('bool is_completed;');
        if (ParamList <> '') and (not SameText(ParamList, 'Void')) then
          Emit(Format('%s value;', [EmitTypeRef(ParamList)]));
        DecIndent;
        Emit(Format('} DelSafeTask_%s;', [FnRet]));
      end
      else if ItemKind[ReadyIdx] = 6 then
      begin
        FnRet := FChanTags[ItemIdx[ReadyIdx]];
        ParamList := FChanElems[ItemIdx[ReadyIdx]];
        Emit('typedef struct {');
        IncIndent;
        Emit('DelSafeOSMutex lock;');
        Emit(Format('%s* buf;', [EmitTypeRef(ParamList)]));
        Emit('int32_t capacity;');
        Emit('int32_t count;');
        Emit('int32_t head;');
        Emit('int32_t tail;');
        Emit('bool is_closed;');
        DecIndent;
        Emit(Format('} DelSafeChanState_%s;', [FnRet]));
        Emit(Format('typedef struct { DelSafeChanState_%s* state; } DelSafeChan_%s;', [FnRet, FnRet]));
      end;
    end;
  finally
    for I := 0 to Count - 1 do
      ItemDeps[I].Free;
  end;
end;

procedure TDelSafeEmitterC.EmitFnRuntimeHelpers;
var
  I, J: Integer;
  FnParams: TStringList;
  FnRet, CRet, DeclParams, CallArgs: string;
  IsVoid: Boolean;
  L: TASTLambdaExpr;
begin
  FnParams := TStringList.Create;
  try
    for I := 0 to FFnTags.Count - 1 do
    begin
      if SplitFnType(FFnSigs[I], FnParams, FnRet) then
      begin
        IsVoid := (FnRet = '') or (FnRet = 'Void');
        if IsVoid then CRet := 'void' else CRet := EmitTypeRef(FnRet);
        DeclParams := Format('DelSafeFn_%s _fn', [FFnTags[I]]);
        CallArgs := '_fn.env';
        for J := 0 to FnParams.Count - 1 do
        begin
          DeclParams := DeclParams + Format(', %s _p%d', [EmitTypeRef(FnParams[J]), J]);
          CallArgs := CallArgs + Format(', _p%d', [J]);
        end;
        if IsVoid then
          Emit(Format('static inline void DelSafeCallFn_%s(%s) { _fn.fn(%s); }',
            [FFnTags[I], DeclParams, CallArgs]))
        else
          Emit(Format('static inline %s DelSafeCallFn_%s(%s) { return _fn.fn(%s); }',
            [CRet, FFnTags[I], DeclParams, CallArgs]));
      end;
    end;
  finally
    FnParams.Free;
  end;

  for I := 0 to FLambdas.Count - 1 do
  begin
    L := TASTLambdaExpr(FLambdas[I]);
    if L.CaptureNames.Count > 0 then
    begin
      Emit('typedef struct {');
      IncIndent;
      for J := 0 to L.CaptureNames.Count - 1 do
        Emit(Format('%s %s;', [EmitTypeRef(L.CaptureTypes[J]), L.CaptureNames[J]]));
      DecIndent;
      Emit(Format('} DelSafeEnv_lambda_%d;', [L.LambdaId]));
    end;
  end;
  for I := 0 to FSpawns.Count - 1 do
  begin
    Emit('typedef struct {');
    IncIndent;
    Emit(Format('DelSafeTaskState_%s* state;', [RegisterTaskType('Task<' + TASTSpawnExpr(FSpawns[I]).InnerReturnType + '>')]));
    for J := 0 to TASTSpawnExpr(FSpawns[I]).CaptureNames.Count - 1 do
      if (J < TASTSpawnExpr(FSpawns[I]).CaptureByRef.Count) and (TASTSpawnExpr(FSpawns[I]).CaptureByRef[J] = '1') then
        Emit(Format('%s* %s;', [EmitTypeRef(TASTSpawnExpr(FSpawns[I]).CaptureTypes[J]), TASTSpawnExpr(FSpawns[I]).CaptureNames[J]]))
      else
        Emit(Format('%s %s;', [EmitTypeRef(TASTSpawnExpr(FSpawns[I]).CaptureTypes[J]), TASTSpawnExpr(FSpawns[I]).CaptureNames[J]]));
    DecIndent;
    Emit(Format('} DelSafeSpawnEnv_%d;', [TASTSpawnExpr(FSpawns[I]).SpawnId]));
  end;
  if (FFnTags.Count > 0) or (FLambdas.Count > 0) or (FSpawns.Count > 0) then Emit('');
end;

procedure TDelSafeEmitterC.EmitChanRuntimeHelpers(OptTags, OptInners: TStrings);
var
  I: Integer;
  Tag, InnerT, CT, OptRet, OptTag, Dummy, NoneLit, SomeLit: string;
  IsVoid, TypedOpt: Boolean;
begin
  for I := 0 to FTaskTags.Count - 1 do
  begin
    Tag := FTaskTags[I];
    InnerT := FTaskInners[I];
    IsVoid := (InnerT = '') or SameText(InnerT, 'Void');
    if IsVoid then
    begin
      Emit(Format('static inline void DelSafeAwaitTask_%s(DelSafeTask_%s _t) {', [Tag, Tag]));
      IncIndent;
      Emit('if (_t.state != NULL) {');
      IncIndent;
      Emit('if (_t.state->has_thread) {');
      IncIndent;
      Emit('#if defined(_WIN32) && !defined(__wasm__)');
      Emit('WaitForSingleObject(_t.state->thread, INFINITE);');
      Emit('CloseHandle(_t.state->thread);');
      Emit('#elif !defined(__wasm__)');
      Emit('pthread_join(_t.state->thread, NULL);');
      Emit('#endif');
      DecIndent;
      Emit('}');
      Emit('free(_t.state);');
      DecIndent;
      Emit('}');
      DecIndent;
      Emit('}');
      Emit('');
    end
    else
    begin
      CT := EmitTypeRef(InnerT);
      Emit(Format('static inline %s DelSafeAwaitTask_%s(DelSafeTask_%s _t) {', [CT, Tag, Tag]));
      IncIndent;
      Emit('if (_t.state != NULL) {');
      IncIndent;
      Emit('if (_t.state->has_thread) {');
      IncIndent;
      Emit('#if defined(_WIN32) && !defined(__wasm__)');
      Emit('WaitForSingleObject(_t.state->thread, INFINITE);');
      Emit('CloseHandle(_t.state->thread);');
      Emit('#elif !defined(__wasm__)');
      Emit('pthread_join(_t.state->thread, NULL);');
      Emit('#endif');
      DecIndent;
      Emit('}');
      Emit(Format('%s _res = _t.state->value;', [CT]));
      Emit('free(_t.state);');
      Emit('return _res;');
      DecIndent;
      Emit('}');
      Emit('return _t.value;');
      DecIndent;
      Emit('}');
      Emit('');
    end;
  end;

  for I := 0 to FChanTags.Count - 1 do
  begin
    Tag := FChanTags[I];
    InnerT := FChanElems[I];
    CT := EmitTypeRef(InnerT);
    TypedOpt := IsTypedValueOption('Option<' + InnerT + '>', Dummy);
    if TypedOpt then
    begin
      OptTag := MangleTypeTag(InnerT);
      OptRet := 'DelSafeOpt_' + OptTag;
      NoneLit := Format('DelSafeNone_%s()', [OptTag]);
      SomeLit := Format('DelSafeSome_%s(_item)', [OptTag]);
    end
    else
    begin
      OptTag := '';
      OptRet := 'DelSafeOption';
      NoneLit := '((DelSafeOption){ .is_some = false, .is_none = true, .num_val = 0, .str_val = "" })';
      if SameText(InnerT, 'String') or SameText(InnerT, 'ConstStr') then
        SomeLit := '((DelSafeOption){ .is_some = true, .is_none = false, .num_val = 0, .str_val = _item })'
      else
        SomeLit := '((DelSafeOption){ .is_some = true, .is_none = false, .num_val = (double)(_item), .str_val = "" })';
    end;

    Emit(Format('static inline DelSafeChan_%s DelSafeChanNew_%s(int32_t cap) {', [Tag, Tag]));
    IncIndent;
    Emit('if (cap < 1) cap = 1;');
    Emit(Format('DelSafeChanState_%s* _st = (DelSafeChanState_%s*)malloc(sizeof(DelSafeChanState_%s));', [Tag, Tag, Tag]));
    Emit('memset(_st, 0, sizeof(*_st));');
    Emit('DelSafeOSMutexInit(&_st->lock);');
    Emit(Format('_st->buf = (%s*)malloc((size_t)cap * sizeof(%s));', [CT, CT]));
    Emit(Format('memset(_st->buf, 0, (size_t)cap * sizeof(%s));', [CT]));
    Emit('_st->capacity = cap;');
    Emit(Format('return (DelSafeChan_%s){ _st };', [Tag]));
    DecIndent;
    Emit('}');
    Emit('');

    Emit(Format('static inline bool DelSafeChanSend_%s(DelSafeChan_%s c, %s v) {', [Tag, Tag, CT]));
    IncIndent;
    Emit('if (!c.state) return false;');
    Emit('DelSafeOSMutexLock(&c.state->lock);');
    Emit('while (!c.state->is_closed && c.state->count >= c.state->capacity) {');
    IncIndent;
    Emit('DelSafeOSMutexUnlock(&c.state->lock);');
    Emit('DelSafeThreadYield();');
    Emit('DelSafeOSMutexLock(&c.state->lock);');
    DecIndent;
    Emit('}');
    Emit('if (c.state->is_closed) { DelSafeOSMutexUnlock(&c.state->lock); return false; }');
    Emit('c.state->buf[c.state->tail] = v;');
    Emit('c.state->tail = (c.state->tail + 1) % c.state->capacity;');
    Emit('c.state->count++;');
    Emit('DelSafeOSMutexUnlock(&c.state->lock);');
    Emit('return true;');
    DecIndent;
    Emit('}');
    Emit('');

    Emit(Format('static inline bool DelSafeChanTrySend_%s(DelSafeChan_%s c, %s v) {', [Tag, Tag, CT]));
    IncIndent;
    Emit('if (!c.state) return false;');
    Emit('DelSafeOSMutexLock(&c.state->lock);');
    Emit('if (c.state->is_closed || c.state->count >= c.state->capacity) { DelSafeOSMutexUnlock(&c.state->lock); return false; }');
    Emit('c.state->buf[c.state->tail] = v;');
    Emit('c.state->tail = (c.state->tail + 1) % c.state->capacity;');
    Emit('c.state->count++;');
    Emit('DelSafeOSMutexUnlock(&c.state->lock);');
    Emit('return true;');
    DecIndent;
    Emit('}');
    Emit('');

    Emit(Format('static inline %s DelSafeChanRecv_%s(DelSafeChan_%s c) {', [OptRet, Tag, Tag]));
    IncIndent;
    Emit(Format('if (!c.state) return %s;', [NoneLit]));
    Emit('DelSafeOSMutexLock(&c.state->lock);');
    Emit('while (c.state->count == 0 && !c.state->is_closed) {');
    IncIndent;
    Emit('DelSafeOSMutexUnlock(&c.state->lock);');
    Emit('DelSafeThreadYield();');
    Emit('DelSafeOSMutexLock(&c.state->lock);');
    DecIndent;
    Emit('}');
    Emit(Format('if (c.state->count == 0) { DelSafeOSMutexUnlock(&c.state->lock); return %s; }', [NoneLit]));
    Emit(Format('%s _item = c.state->buf[c.state->head];', [CT]));
    Emit('c.state->head = (c.state->head + 1) % c.state->capacity;');
    Emit('c.state->count--;');
    Emit('DelSafeOSMutexUnlock(&c.state->lock);');
    Emit(Format('return %s;', [SomeLit]));
    DecIndent;
    Emit('}');
    Emit('');

    Emit(Format('static inline %s DelSafeChanTryRecv_%s(DelSafeChan_%s c) {', [OptRet, Tag, Tag]));
    IncIndent;
    Emit(Format('if (!c.state) return %s;', [NoneLit]));
    Emit('DelSafeOSMutexLock(&c.state->lock);');
    Emit(Format('if (c.state->count == 0) { DelSafeOSMutexUnlock(&c.state->lock); return %s; }', [NoneLit]));
    Emit(Format('%s _item = c.state->buf[c.state->head];', [CT]));
    Emit('c.state->head = (c.state->head + 1) % c.state->capacity;');
    Emit('c.state->count--;');
    Emit('DelSafeOSMutexUnlock(&c.state->lock);');
    Emit(Format('return %s;', [SomeLit]));
    DecIndent;
    Emit('}');
    Emit('');

    Emit(Format('static inline void DelSafeChanClose_%s(DelSafeChan_%s c) {', [Tag, Tag]));
    Emit('    if (!c.state) return; DelSafeOSMutexLock(&c.state->lock); c.state->is_closed = true; DelSafeOSMutexUnlock(&c.state->lock);');
    Emit('}');
    Emit(Format('static inline int32_t DelSafeChanLen_%s(DelSafeChan_%s c) {', [Tag, Tag]));
    Emit('    if (!c.state) return 0; DelSafeOSMutexLock(&c.state->lock); int32_t n = c.state->count; DelSafeOSMutexUnlock(&c.state->lock); return n;');
    Emit('}');
    Emit(Format('static inline bool DelSafeChanIsEmpty_%s(DelSafeChan_%s c) {', [Tag, Tag]));
    Emit('    if (!c.state) return true; DelSafeOSMutexLock(&c.state->lock); bool r = (c.state->count == 0); DelSafeOSMutexUnlock(&c.state->lock); return r;');
    Emit('}');
    Emit(Format('static inline bool DelSafeChanIsFull_%s(DelSafeChan_%s c) {', [Tag, Tag]));
    Emit('    if (!c.state) return false; DelSafeOSMutexLock(&c.state->lock); bool r = (c.state->count >= c.state->capacity); DelSafeOSMutexUnlock(&c.state->lock); return r;');
    Emit('}');
    Emit(Format('static inline bool DelSafeChanIsClosed_%s(DelSafeChan_%s c) {', [Tag, Tag]));
    Emit('    if (!c.state) return true; DelSafeOSMutexLock(&c.state->lock); bool r = c.state->is_closed; DelSafeOSMutexUnlock(&c.state->lock); return r;');
    Emit('}');
    Emit(Format('static inline void DelSafeChanDestroy_%s(DelSafeChan_%s c) {', [Tag, Tag]));
    Emit('    if (!c.state) return; DelSafeOSMutexDestroy(&c.state->lock); free(c.state->buf); free(c.state);');
    Emit('}');
    Emit('');
  end;
end;

procedure TDelSafeEmitterC.EmitSpawnDecls(ForwardOnly: Boolean);
var
  I, J: Integer;
  S: TASTSpawnExpr;
  TempFunc, OldFunc: TASTFunction;
  OldProg: TASTProgramBlock;
  OldScope: TASTNodeList;
  NewP: TASTParam;
  NewV: TASTVarDecl;
  TaskTag, InnerT, CapDecls, CallType, CallExprStr, AwaitTag: string;
  IsVoid: Boolean;
begin
  for I := 0 to FSpawns.Count - 1 do
  begin
    S := TASTSpawnExpr(FSpawns[I]);
    InnerT := S.InnerReturnType;
    if InnerT = '' then InnerT := 'Void';
    TaskTag := RegisterTaskType('Task<' + InnerT + '>');
    IsVoid := SameText(InnerT, 'Void');

    CapDecls := '';
    for J := 0 to S.CaptureNames.Count - 1 do
    begin
      if J > 0 then CapDecls := CapDecls + ', ';
      if (J < S.CaptureByRef.Count) and (S.CaptureByRef[J] = '1') then
        CapDecls := CapDecls + Format('%s* a_%s', [EmitTypeRef(S.CaptureTypes[J]), S.CaptureNames[J]])
      else
        CapDecls := CapDecls + Format('%s a_%s', [EmitTypeRef(S.CaptureTypes[J]), S.CaptureNames[J]]);
    end;
    if CapDecls = '' then CapDecls := 'void';

    if ForwardOnly then
    begin
      Emit(Format('static DelSafeTask_%s __delsafe_spawn_%d(%s);', [TaskTag, S.SpawnId, CapDecls]));
    end
    else
    begin
      Emit(Format('static void __delsafe_spawn_run_%d(DelSafeSpawnEnv_%d* _e) {', [S.SpawnId, S.SpawnId]));
      IncIndent;
      OldFunc := FCurrentFunc;
      OldProg := FProgramBlock;
      OldScope := FCurrentScopeList;
      TempFunc := TASTFunction.Create(S.Line, S.Col, Format('__delsafe_spawn_run_%d', [S.SpawnId]), 'Void');
      try
        for J := 0 to S.CaptureNames.Count - 1 do
        begin
          if (J < S.CaptureByRef.Count) and (S.CaptureByRef[J] = '1') then
          begin
            NewP := TASTParam.Create(S.Line, S.Col, S.CaptureNames[J], S.CaptureTypes[J], owMutBorrow);
            TempFunc.Params.Add(NewP);
            Emit(Format('%s* %s = _e->%s;', [EmitTypeRef(S.CaptureTypes[J]), S.CaptureNames[J], S.CaptureNames[J]]));
          end
          else
          begin
            NewV := TASTVarDecl.Create(S.Line, S.Col, S.CaptureNames[J], S.CaptureTypes[J]);
            TempFunc.LocalVars.Add(NewV);
            Emit(Format('%s %s = _e->%s;', [EmitTypeRef(S.CaptureTypes[J]), S.CaptureNames[J], S.CaptureNames[J]]));
          end;
        end;
        FCurrentFunc := TempFunc;
        FProgramBlock := nil;
        FCurrentScopeList := nil;

        CallType := ResolveAliasType(GetExprTypeName(S.CallExpr));
        CallExprStr := EmitExpr(S.CallExpr);
        if (Copy(CallType, 1, 5) = 'Task<') and (CallType[Length(CallType)] = '>') then
        begin
          AwaitTag := RegisterTaskType(CallType);
          CallExprStr := Format('DelSafeAwaitTask_%s(%s)', [AwaitTag, CallExprStr]);
        end;
        if IsVoid then
          Emit(CallExprStr + ';')
        else
          Emit(Format('_e->state->value = %s;', [CallExprStr]));
        Emit('_e->state->is_completed = true;');
        Emit('free(_e);');
      finally
        FCurrentFunc := OldFunc;
        FProgramBlock := OldProg;
        FCurrentScopeList := OldScope;
        TempFunc.Free;
      end;
      DecIndent;
      Emit('}');
      Emit('#if defined(_WIN32) && !defined(__wasm__)');
      Emit(Format('static DWORD WINAPI __delsafe_spawn_entry_%d(LPVOID _raw) { __delsafe_spawn_run_%d((DelSafeSpawnEnv_%d*)_raw); return 0; }', [S.SpawnId, S.SpawnId, S.SpawnId]));
      Emit('#elif !defined(__wasm__)');
      Emit(Format('static void* __delsafe_spawn_entry_%d(void* _raw) { __delsafe_spawn_run_%d((DelSafeSpawnEnv_%d*)_raw); return NULL; }', [S.SpawnId, S.SpawnId, S.SpawnId]));
      Emit('#endif');
      Emit(Format('static DelSafeTask_%s __delsafe_spawn_%d(%s) {', [TaskTag, S.SpawnId, CapDecls]));
      IncIndent;
      Emit(Format('DelSafeTaskState_%s* _st = (DelSafeTaskState_%s*)malloc(sizeof(DelSafeTaskState_%s));', [TaskTag, TaskTag, TaskTag]));
      Emit('memset(_st, 0, sizeof(*_st));');
      Emit(Format('DelSafeSpawnEnv_%d* _env = (DelSafeSpawnEnv_%d*)malloc(sizeof(DelSafeSpawnEnv_%d));', [S.SpawnId, S.SpawnId, S.SpawnId]));
      Emit('memset(_env, 0, sizeof(*_env));');
      Emit('_env->state = _st;');
      for J := 0 to S.CaptureNames.Count - 1 do
        Emit(Format('_env->%s = a_%s;', [S.CaptureNames[J], S.CaptureNames[J]]));
      Emit('#if defined(__wasm__)');
      Emit('    _st->has_thread = false;');
      Emit(Format('    __delsafe_spawn_run_%d(_env);', [S.SpawnId]));
      Emit('#elif defined(_WIN32)');
      Emit('    _st->has_thread = true;');
      Emit(Format('    _st->thread = CreateThread(NULL, 0, __delsafe_spawn_entry_%d, _env, 0, NULL);', [S.SpawnId]));
      Emit('#else');
      Emit('    _st->has_thread = true;');
      Emit(Format('    pthread_create(&_st->thread, NULL, __delsafe_spawn_entry_%d, _env);', [S.SpawnId]));
      Emit('#endif');
      Emit(Format('DelSafeTask_%s _t; memset(&_t, 0, sizeof(_t)); _t.state = _st; _t.is_completed = false; return _t;', [TaskTag]));
      DecIndent;
      Emit('}');
      Emit('');
    end;
  end;
end;

function TDelSafeEmitterC.NormalizeLineDirectivePath(const RawPath: string): string;
begin
  Result := StringReplace(RawPath, '\', '/', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '\"', [rfReplaceAll]);
end;

function TDelSafeEmitterC.ResolveSourceFileForModule(const ASourceMod: string): string;
begin
  Result := '';
  if Assigned(FModule) then
  begin
    if (ASourceMod <> '') and Assigned(FModule.ModuleFiles) then
      Result := FModule.ModuleFiles.Values[ASourceMod];
    if Result = '' then
      Result := FModule.SourceFile;
    if (Result = '') and (FModule.Name <> '') then
      Result := FModule.Name + '.dels';
  end;
  if Result = '' then
    Result := 'module.dels';
end;

procedure TDelSafeEmitterC.ResetLineDirectiveState;
begin
  FLastLineDirNum := -1;
  FLastLineDirFile := '';
end;

procedure TDelSafeEmitterC.EmitLineDirective(ALine: Integer; const ASourceMod: string = '');
var
  NormPath: string;
begin
  if (not FEmitLineDirectives) or FSuppressLineDirectives or FInHeaderEmit or (ALine <= 0) then
    Exit;
  NormPath := NormalizeLineDirectivePath(ResolveSourceFileForModule(ASourceMod));
  if (ALine = FLastLineDirNum) and (NormPath = FLastLineDirFile) then
    Exit;
  FOutput.Add(Format('#line %d "%s"', [ALine, NormPath]));
  FLastLineDirNum := ALine;
  FLastLineDirFile := NormPath;
end;

procedure TDelSafeEmitterC.EmitLambdaAndThunkDecls(ForwardOnly: Boolean);
var
  I, J: Integer;
  Func, TempFunc, OldFunc: TASTFunction;
  OldProg: TASTProgramBlock;
  OldScope, OldBody: TASTNodeList;
  L: TASTLambdaExpr;
  P, NewP: TASTParam;
  NewV: TASTVarDecl;
  FnParams, SkipNames, AutoNames, AutoTypes: TStringList;
  RetType, CRet, ParamDecls, CallArgs, CapDecls, FnTag: string;
  IsVoid: Boolean;
begin
  for I := 0 to FThunkFuncs.Count - 1 do
  begin
    Func := FindFunction(FThunkFuncs[I]);
    if not Assigned(Func) then Continue;
    IsVoid := (Func.ReturnType = '') or (Func.ReturnType = 'Void');
    if IsVoid then CRet := 'void' else CRet := EmitTypeRef(Func.ReturnType);
    ParamDecls := 'void* _env';
    CallArgs := '';
    for J := 0 to Func.Params.Count - 1 do
    begin
      P := TASTParam(Func.Params[J]);
      ParamDecls := ParamDecls + Format(', %s %s', [EmitTypeRef(P.TypeName), P.Name]);
      if J > 0 then CallArgs := CallArgs + ', ';
      if P.Ownership in [owMutBorrow, owOut] then
        CallArgs := CallArgs + '&' + P.Name
      else
        CallArgs := CallArgs + P.Name;
    end;
    if ForwardOnly then
      Emit(Format('static %s __delsafe_thunk_%s(%s);', [CRet, CFuncName(Func), ParamDecls]))
    else
    begin
      Emit(Format('static %s __delsafe_thunk_%s(%s) {', [CRet, CFuncName(Func), ParamDecls]));
      IncIndent;
      Emit('(void)_env;');
      if IsVoid then
        Emit(Format('%s(%s);', [CFuncName(Func), CallArgs]))
      else
        Emit(Format('return %s(%s);', [CFuncName(Func), CallArgs]));
      DecIndent;
      Emit('}');
      Emit('');
    end;
  end;

  FnParams := TStringList.Create;
  try
    for I := 0 to FLambdas.Count - 1 do
    begin
      L := TASTLambdaExpr(FLambdas[I]);
      RetType := L.ReturnType;
      if (L.ResolvedFnType <> '') and SplitFnType(L.ResolvedFnType, FnParams, RetType) then
      begin
        if RetType = '' then RetType := L.ReturnType;
      end;
      IsVoid := (RetType = '') or (RetType = 'Void');
      if IsVoid then CRet := 'void' else CRet := EmitTypeRef(RetType);

      ParamDecls := 'void* _env';
      for J := 0 to L.Params.Count - 1 do
      begin
        P := TASTParam(L.Params[J]);
        ParamDecls := ParamDecls + Format(', %s %s', [EmitTypeRef(P.TypeName), P.Name]);
      end;

      FnTag := '';
      CapDecls := '';
      if L.CaptureNames.Count > 0 then
      begin
        FnTag := RegisterFnType(L.ResolvedFnType);
        for J := 0 to L.CaptureNames.Count - 1 do
        begin
          if J > 0 then CapDecls := CapDecls + ', ';
          CapDecls := CapDecls + Format('%s %s', [EmitTypeRef(L.CaptureTypes[J]), L.CaptureNames[J]]);
        end;
      end;

      if ForwardOnly then
      begin
        Emit(Format('static %s __delsafe_lambda_%d(%s);', [CRet, L.LambdaId, ParamDecls]));
        if L.CaptureNames.Count > 0 then
          Emit(Format('static DelSafeFn_%s __delsafe_make_lambda_%d(%s);', [FnTag, L.LambdaId, CapDecls]));
      end
      else
      begin
        if L.Line > 0 then
          EmitLineDirective(L.Line, L.SourceModule);
        Emit(Format('static %s __delsafe_lambda_%d(%s) {', [CRet, L.LambdaId, ParamDecls]));
        IncIndent;
        OldFunc := FCurrentFunc;
        OldProg := FProgramBlock;
        OldScope := FCurrentScopeList;
        TempFunc := TASTFunction.Create(L.Line, L.Col, '__delsafe_lambda_' + IntToStr(L.LambdaId), RetType);
        TempFunc.SourceModule := L.SourceModule;
        OldBody := TempFunc.Body;
        try
          for J := 0 to L.Params.Count - 1 do
          begin
            P := TASTParam(L.Params[J]);
            NewP := TASTParam.Create(P.Line, P.Col, P.Name, P.TypeName, owNone);
            TempFunc.Params.Add(NewP);
          end;
          for J := 0 to L.CaptureNames.Count - 1 do
          begin
            NewV := TASTVarDecl.Create(L.Line, L.Col, L.CaptureNames[J], L.CaptureTypes[J]);
            TempFunc.LocalVars.Add(NewV);
          end;
          if Assigned(L.BodyStmts) then
            TempFunc.Body := L.BodyStmts;

          FCurrentFunc := TempFunc;
          FProgramBlock := nil;
          FActiveDefers.Clear;
          FLoopDeferBase := 0;
          FRaiiNames.Clear;
          FRaiiTypes.Clear;
          FLoopRaiiBase := 0;
          FTryDepth := 0;

          if L.CaptureNames.Count > 0 then
          begin
            Emit(Format('DelSafeEnv_lambda_%d* _e = (DelSafeEnv_lambda_%d*)_env;', [L.LambdaId, L.LambdaId]));
            for J := 0 to L.CaptureNames.Count - 1 do
              Emit(Format('%s %s = _e->%s;', [EmitTypeRef(L.CaptureTypes[J]), L.CaptureNames[J], L.CaptureNames[J]]));
          end
          else
            Emit('(void)_env;');

          if Assigned(L.BodyExpr) then
          begin
            if IsVoid then
              Emit(EmitExpr(L.BodyExpr) + ';')
            else
              Emit('return ' + EmitExpr(L.BodyExpr) + ';');
          end
          else if Assigned(L.BodyStmts) then
          begin
            if not IsVoid then
            begin
              Emit(Format('%s result;', [CRet]));
              Emit('memset(&result, 0, sizeof(result));');
            end;
            SkipNames := TStringList.Create;
            AutoNames := TStringList.Create;
            AutoTypes := TStringList.Create;
            try
              for J := 0 to TempFunc.Params.Count - 1 do
                SkipNames.Add(TASTParam(TempFunc.Params[J]).Name);
              for J := 0 to TempFunc.LocalVars.Count - 1 do
                SkipNames.Add(TASTVarDecl(TempFunc.LocalVars[J]).Name);
              CollectAutoForVars(L.BodyStmts, AutoNames, AutoTypes, SkipNames);
              for J := 0 to AutoNames.Count - 1 do
                Emit(Format('%s %s;', [AutoTypes[J], AutoNames[J]]));
            finally
              SkipNames.Free;
              AutoNames.Free;
              AutoTypes.Free;
            end;
            FCurrentScopeList := L.BodyStmts;
            EmitStmtList(L.BodyStmts);
            if (L.BodyStmts.Count = 0) or not (L.BodyStmts[L.BodyStmts.Count - 1] is TASTReturnStmt) then
            begin
              if FRaiiNames.Count > 0 then
                EmitActiveRaii(0);
              if not IsVoid then
                Emit('return result;');
            end;
          end;
        finally
          TempFunc.Body := OldBody;
          TempFunc.Free;
          FCurrentFunc := OldFunc;
          FProgramBlock := OldProg;
          FCurrentScopeList := OldScope;
          FActiveDefers.Clear;
          FRaiiNames.Clear;
          FRaiiTypes.Clear;
        end;
        DecIndent;
        Emit('}');
        Emit('');

        if L.CaptureNames.Count > 0 then
        begin
          Emit(Format('static DelSafeFn_%s __delsafe_make_lambda_%d(%s) {', [FnTag, L.LambdaId, CapDecls]));
          IncIndent;
          Emit(Format('DelSafeEnv_lambda_%d* _env = (DelSafeEnv_lambda_%d*)malloc(sizeof(DelSafeEnv_lambda_%d));',
            [L.LambdaId, L.LambdaId, L.LambdaId]));
          Emit('memset(_env, 0, sizeof(*_env));');
          for J := 0 to L.CaptureNames.Count - 1 do
            Emit(Format('_env->%s = %s;', [L.CaptureNames[J], L.CaptureNames[J]]));
          Emit(Format('return (DelSafeFn_%s){ __delsafe_lambda_%d, _env };', [FnTag, L.LambdaId]));
          DecIndent;
          Emit('}');
          Emit('');
        end;
      end;
    end;
  finally
    FnParams.Free;
  end;
  if ForwardOnly and ((FThunkFuncs.Count > 0) or (FLambdas.Count > 0)) then Emit('');
end;

function TDelSafeEmitterC.IsTypeIdentifier(const AName: string): Boolean;
var
  I: Integer;
begin
  if Assigned(FCurrentFunc) then
  begin
    for I := 0 to FCurrentFunc.LocalVars.Count - 1 do
      if SameText(TASTVarDecl(FCurrentFunc.LocalVars[I]).Name, AName) then Exit(False);
    for I := 0 to FCurrentFunc.Params.Count - 1 do
      if SameText(TASTParam(FCurrentFunc.Params[I]).Name, AName) then Exit(False);
    if FindInlineVarType(FCurrentFunc.Body, AName) <> '' then Exit(False);
  end;
  if Assigned(FProgramBlock) then
  begin
    for I := 0 to FProgramBlock.LocalVars.Count - 1 do
      if SameText(TASTVarDecl(FProgramBlock.LocalVars[I]).Name, AName) then Exit(False);
    if FindInlineVarType(FProgramBlock.Body, AName) <> '' then Exit(False);
  end;
  if (AName = 'Int8') or (AName = 'Int16') or (AName = 'Int32') or (AName = 'Int64') or
     (AName = 'UInt8') or (AName = 'UInt16') or (AName = 'UInt32') or (AName = 'UInt64') or
     (AName = 'USize') or (AName = 'ISize') or
     (AName = 'CChar') or (AName = 'CShort') or (AName = 'CInt') or (AName = 'CUInt') or
     (AName = 'CLong') or (AName = 'CULong') or
     (AName = 'Float32') or (AName = 'Float64') or (AName = 'Bool') or (AName = 'Char') or
     (AName = 'String') or (AName = 'CStr') or (AName = 'Pointer') or
     (Pos('^', Trim(AName)) = 1) or
     (Pos('array[', LowerCase(Trim(AName))) = 1) or
     (Pos('Span<', Trim(AName)) = 1) or
     (Pos('ReadOnlySpan<', Trim(AName)) = 1) or
     (Pos('Option<', Trim(AName)) = 1) or
     (Pos('Result<', Trim(AName)) = 1) then
    Exit(True);
  if Assigned(FModule) then
  begin
    for I := 0 to FModule.Types.Count - 1 do
    begin
      if ((FModule.Types[I] is TASTRecordDecl) and SameText(TASTRecordDecl(FModule.Types[I]).Name, AName)) or
         ((FModule.Types[I] is TASTEnumDecl) and SameText(TASTEnumDecl(FModule.Types[I]).Name, AName)) or
         ((FModule.Types[I] is TASTArrayDecl) and SameText(TASTArrayDecl(FModule.Types[I]).Name, AName)) or
         ((FModule.Types[I] is TASTSetDecl) and SameText(TASTSetDecl(FModule.Types[I]).Name, AName)) or
         ((FModule.Types[I] is TASTSubrangeDecl) and SameText(TASTSubrangeDecl(FModule.Types[I]).Name, AName)) or
         ((FModule.Types[I] is TASTMapDecl) and SameText(TASTMapDecl(FModule.Types[I]).Name, AName)) or
         ((FModule.Types[I] is TASTTypeAliasDecl) and SameText(TASTTypeAliasDecl(FModule.Types[I]).Name, AName)) then
        Exit(True);
    end;
  end;
  Result := False;
end;

function TDelSafeEmitterC.IsDefaultCallExpr(Expr: TASTExpr): Boolean;
begin
  Result := (Expr is TASTCallExpr) and SameText(TASTCallExpr(Expr).Callee, 'Default');
end;

function TDelSafeEmitterC.EmitSizeOfTypeExpr(const ATypeStr: string): string;
var
  T, DimsPart, ElemPart, DimExpr, Tok: string;
  P1, P2, I: Integer;
  Parts: TStringList;
begin
  T := Trim(ATypeStr);
  if Pos('array[', LowerCase(T)) = 1 then
  begin
    P1 := Pos('[', T);
    P2 := Pos('] of ', LowerCase(T));
    if (P1 > 0) and (P2 > P1) then
    begin
      DimsPart := Trim(Copy(T, P1 + 1, P2 - P1 - 1));
      ElemPart := Trim(Copy(T, P2 + 5, Length(T)));
      Parts := TStringList.Create;
      try
        Parts.StrictDelimiter := True;
        Parts.Delimiter := ',';
        Parts.DelimitedText := DimsPart;
        DimExpr := '';
        for I := 0 to Parts.Count - 1 do
        begin
          Tok := Trim(Parts[I]);
          if Tok = '' then Continue;
          if DimExpr = '' then
            DimExpr := Tok
          else
            DimExpr := DimExpr + ' * ' + Tok;
        end;
      finally
        Parts.Free;
      end;
      if DimExpr <> '' then
        Exit(Format('((int32_t)((%s) * %s))', [DimExpr, EmitSizeOfTypeExpr(ElemPart)]));
    end;
  end;
  Result := '((int32_t)sizeof(' + EmitTypeRef(T) + '))';
end;

function TDelSafeEmitterC.EmitMonadFieldExtract(const ExprStr, FieldType, NumField, StrField: string): string;
var
  R: string;
begin
  R := ResolveAliasType(FieldType);
  if R = 'String' then
    Result := ExprStr + '.' + StrField
  else if R = 'Bool' then
    Result := Format('(%s.%s != 0)', [ExprStr, NumField])
  else if R = 'Char' then
    Result := Format('((char)(int)(%s.%s))', [ExprStr, NumField])
  else if IsIntCType(R) or IsEnumName(R) then
    Result := Format('((%s)(%s.%s))', [EmitTypeRef(FieldType), ExprStr, NumField])
  else
    Result := ExprStr + '.' + NumField;
end;

procedure TDelSafeEmitterC.EmitArrayLiteralAssign(const TargetStr, TargetType: string; SetLit: TASTSetLiteralExpr);
var
  I: Integer;
begin
  if IsDynamicArrayType(TargetType) then
    Emit(Format('%s = (__typeof__(%s))DelSafeDynSetLength(%s, sizeof(*(%s)), %d);',
      [TargetStr, TargetStr, TargetStr, TargetStr, SetLit.Elements.Count]));
  for I := 0 to SetLit.Elements.Count - 1 do
    Emit(Format('(%s)[%d] = %s;', [TargetStr, I, EmitExpr(TASTExpr(SetLit.Elements[I]))]));
end;

procedure TDelSafeEmitterC.EmitMapLiteralAssign(const TargetStr, TargetType: string; MapLit: TASTMapLiteralExpr);
var
  I: Integer;
  K, V, Tag: string;
begin
  if IsMapType(TargetType, K, V) then
  begin
    Tag := MapTag(K, V);
    Emit(Format('memset(&(%s), 0, sizeof(%s));', [TargetStr, TargetStr]));
    for I := 0 to MapLit.Keys.Count - 1 do
      Emit(Format('DelSafeMapSet_%s(&(%s), %s, %s);',
        [Tag, TargetStr, EmitExpr(TASTExpr(MapLit.Keys[I])), EmitExpr(TASTExpr(MapLit.Values[I]))]));
  end;
end;

function TDelSafeEmitterC.IsVarModifiedInTry(const AVarName: string; Nodes: TASTNodeList; InTry: Boolean): Boolean;
var
  I, J: Integer;
  S: TASTStmt;
begin
  Result := False;
  if not Assigned(Nodes) then Exit;
  for I := 0 to Nodes.Count - 1 do
  begin
    if not (Nodes[I] is TASTStmt) then Continue;
    S := TASTStmt(Nodes[I]);
    if S is TASTTryStmt then
    begin
      if IsVarModifiedInTry(AVarName, TASTTryStmt(S).TryBody, True) or
         IsVarModifiedInTry(AVarName, TASTTryStmt(S).ExceptBody, InTry) then
        Exit(True);
    end
    else if InTry and (S is TASTAssignStmt) and (TASTAssignStmt(S).Target is TASTIdentifierExpr) and
            SameText(TASTIdentifierExpr(TASTAssignStmt(S).Target).Name, AVarName) then
      Exit(True)
    else if S is TASTIfStmt then
    begin
      if IsVarModifiedInTry(AVarName, TASTIfStmt(S).ThenBranch, InTry) or
         IsVarModifiedInTry(AVarName, TASTIfStmt(S).ElseBranch, InTry) then
        Exit(True);
    end
    else if S is TASTWhileStmt then
    begin
      if IsVarModifiedInTry(AVarName, TASTWhileStmt(S).Body, InTry) then Exit(True);
    end
    else if S is TASTForStmt then
    begin
      if InTry and SameText(TASTForStmt(S).VarName, AVarName) then Exit(True);
      if IsVarModifiedInTry(AVarName, TASTForStmt(S).Body, InTry) then Exit(True);
    end
    else if S is TASTRepeatStmt then
    begin
      if IsVarModifiedInTry(AVarName, TASTRepeatStmt(S).Body, InTry) then Exit(True);
    end
    else if S is TASTUnsafeStmt then
    begin
      if IsVarModifiedInTry(AVarName, TASTUnsafeStmt(S).Body, InTry) then Exit(True);
    end
    else if S is TASTMatchStmt then
    begin
      for J := 0 to TASTMatchStmt(S).Cases.Count - 1 do
        if IsVarModifiedInTry(AVarName, TASTMatchCase(TASTMatchStmt(S).Cases[J]).Body, InTry) then
          Exit(True);
    end;
  end;
end;

function TDelSafeEmitterC.IsMutBorrowParam(const AName: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  if Assigned(FCurrentFunc) then
    for I := 0 to FCurrentFunc.Params.Count - 1 do
      if SameText(TASTParam(FCurrentFunc.Params[I]).Name, AName) and
         (TASTParam(FCurrentFunc.Params[I]).Ownership in [owMutBorrow, owOut]) then
        Exit(True);
end;

function TDelSafeEmitterC.FindFunction(const AName: string): TASTFunction;
var
  I: Integer;
begin
  Result := nil;
  if Assigned(FModule) then
    for I := 0 to FModule.Functions.Count - 1 do
      if SameText(TASTFunction(FModule.Functions[I]).Name, AName) then
        Exit(TASTFunction(FModule.Functions[I]));
end;

function TDelSafeEmitterC.IsCCollidingFuncName(const AName: string): Boolean;
const
  Win32CollidingNames: array[0..95] of string = (
    'Sleep', 'SleepEx', 'Yield', 'GetFileSize', 'GetFileSizeEx',
    'MoveFile', 'MoveFileEx', 'DeleteFile', 'CopyFile', 'CreateFile',
    'ReadFile', 'WriteFile', 'CreateDirectory', 'RemoveDirectory',
    'GetCurrentDirectory', 'SetCurrentDirectory', 'GetTempPath',
    'GetTempFileName', 'GetFullPathName', 'GetFileAttributes',
    'SetFileAttributes', 'GetFileType', 'FlushFileBuffers',
    'SetFilePointer', 'SetEndOfFile', 'LockFile', 'UnlockFile',
    'FindFirstFile', 'FindNextFile', 'FindClose', 'CloseHandle',
    'CreatePipe', 'CreateProcess', 'ExitProcess', 'TerminateProcess',
    'GetExitCodeProcess', 'GetCurrentProcess', 'GetCurrentProcessId',
    'CreateThread', 'TerminateThread', 'ResumeThread', 'SuspendThread',
    'GetCurrentThread', 'GetCurrentThreadId', 'SwitchToThread',
    'WaitForSingleObject', 'WaitForMultipleObjects', 'CreateMutex',
    'OpenMutex', 'CreateEvent', 'OpenEvent', 'SetEvent', 'ResetEvent',
    'CreateSemaphore', 'GetEnvironmentVariable', 'SetEnvironmentVariable',
    'ExpandEnvironmentStrings', 'GetTickCount', 'GetTickCount64',
    'QueryPerformanceCounter', 'QueryPerformanceFrequency',
    'GetSystemTime', 'GetLocalTime', 'GetSystemInfo', 'GetLastError',
    'SetLastError', 'GetStdHandle', 'SetStdHandle', 'GetModuleHandle',
    'GetModuleFileName', 'LoadLibrary', 'FreeLibrary', 'GetProcAddress',
    'FormatMessage', 'OutputDebugString', 'GetCommandLine',
    'GetComputerName', 'GetUserName', 'VirtualAlloc', 'VirtualFree',
    'HeapAlloc', 'HeapFree', 'GetProcessHeap', 'GlobalAlloc',
    'GlobalFree', 'LocalAlloc', 'LocalFree', 'Beep', 'SendMessage',
    'PostMessage', 'GetMessage', 'PeekMessage', 'DispatchMessage',
    'LoadImage', 'PlaySound', 'GetObject'
  );
  ExtraNames: array[0..6] of string = (
    'CompareString', 'SearchPath', 'GetShortPathName', 'GetLongPathName',
    'GetStartupInfo', 'SetTimer', 'KillTimer'
  );
var
  I: Integer;
begin
  Result := False;
  for I := Low(Win32CollidingNames) to High(Win32CollidingNames) do
    if AName = Win32CollidingNames[I] then
      Exit(True);
  for I := Low(ExtraNames) to High(ExtraNames) do
    if AName = ExtraNames[I] then
      Exit(True);
end;

function TDelSafeEmitterC.CFuncName(Func: TASTFunction): string;
begin
  if Func = nil then Exit('');
  if Func.IsExtern or Func.IsExport or (Func.LinkName <> '') or
     SameText(Func.Name, 'main') or SameText(Func.Name, 'DelSafePanic') then
    Exit(Func.Name);
  if IsCCollidingFuncName(Func.Name) then
    Result := 'ds_' + Func.Name
  else
    Result := Func.Name;
end;

function TDelSafeEmitterC.EscapeCString(const S: string): string;
var
  I: Integer;
begin
  Result := '"';
  for I := 1 to Length(S) do
  begin
    case S[I] of
      '\': Result := Result + '\\';
      '"': Result := Result + '\"';
      #0:  Result := Result + '\0';
      #10: Result := Result + '\n';
      #13: Result := Result + '\r';
      #9:  Result := Result + '\t';
    else
      Result := Result + S[I];
    end;
  end;
  Result := Result + '"';
end;

function TDelSafeEmitterC.EscapeCChar(const S: string): string;
begin
  if Length(S) = 0 then Exit('''\0''');
  case S[1] of
    #0:  Result := '''\0''';
    #9:  Result := '''\t''';
    #10: Result := '''\n''';
    #13: Result := '''\r''';
    '\': Result := '''\\''';
    '''': Result := '''\''''';
  else
    if S[1] in [#1..#31, #127] then
      Result := Format('''\x%.2x''', [Ord(S[1])])
    else
      Result := '''' + S[1] + '''';
  end;
end;

function TDelSafeEmitterC.IsMapType(const AType: string; out KeyType, ValType: string): Boolean;
var
  PClose, I: Integer;
  MapD: TASTMapDecl;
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
  if Assigned(FModule) then
  begin
    for I := 0 to FModule.Types.Count - 1 do
      if (FModule.Types[I] is TASTMapDecl) and SameText(TASTMapDecl(FModule.Types[I]).Name, T) then
      begin
        MapD := TASTMapDecl(FModule.Types[I]);
        KeyType := MapD.KeyType;
        ValType := MapD.ValType;
        Exit(True);
      end;
  end;
  Result := False;
end;

function SanitizeCTagPart(const S: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(S) do
    if S[I] in ['a'..'z', 'A'..'Z', '0'..'9', '_'] then
      Result := Result + S[I]
    else if S[I] = '^' then
      Result := Result + 'Ptr_'
    else
      Result := Result + '_';
end;

function TDelSafeEmitterC.MapTag(const K, V: string): string;
begin
  Result := SanitizeCTagPart(K) + '_' + SanitizeCTagPart(V);
end;

function TDelSafeEmitterC.NormalizeIntLit(const Val: string): string;
var
  Prefix, Rest: string;
begin
  Prefix := '';
  Rest := Val;
  if (Length(Rest) > 1) and (Rest[1] = '-') then
  begin
    Prefix := '-';
    Rest := Copy(Rest, 2, Length(Rest));
  end;
  if (Length(Rest) >= 1) and (Rest[1] = '$') then
    Result := Prefix + '0x' + Copy(Rest, 2, Length(Rest))
  else if (Length(Rest) >= 1) and (Rest[1] = '%') then
    Result := Prefix + '0b' + Copy(Rest, 2, Length(Rest))
  else
    Result := Val;
end;

function TDelSafeEmitterC.IsIntCType(const AType: string): Boolean;
var
  I: Integer;
  T: string;
begin
  T := ResolveAliasType(AType);
  Result := (T = 'Int8') or (T = 'Int16') or (T = 'Int32') or (T = 'Int64') or
            (T = 'UInt8') or (T = 'UInt16') or (T = 'UInt32') or (T = 'UInt64') or
            (T = 'USize') or (T = 'ISize') or
            (T = 'CChar') or (T = 'CShort') or (T = 'CInt') or (T = 'CUInt') or
            (T = 'CLong') or (T = 'CULong') or
            (T = 'IntLiteral');
  if (not Result) and Assigned(FModule) then
  begin
    for I := 0 to FModule.Types.Count - 1 do
      if (FModule.Types[I] is TASTSubrangeDecl) and SameText(TASTSubrangeDecl(FModule.Types[I]).Name, T) then
        Exit(TASTSubrangeDecl(FModule.Types[I]).BaseType <> 'Char');
  end;
end;

function TDelSafeEmitterC.IsBuiltinMapSideType(const AType: string): Boolean;
begin
  Result := (AType = 'Int8') or (AType = 'Int16') or (AType = 'Int32') or (AType = 'Int64') or
            (AType = 'UInt8') or (AType = 'UInt16') or (AType = 'UInt32') or (AType = 'UInt64') or
            (AType = 'Float32') or (AType = 'Float64') or (AType = 'Bool') or (AType = 'Char') or
            (AType = 'String') or (AType = 'Pointer');
end;

function TDelSafeEmitterC.GetCollectionElemType(Expr: TASTExpr): string;
var
  ColType: string;
  P1, I: Integer;
begin
  Result := '';
  ColType := GetExprTypeName(Expr);
  if ColType = 'String' then
    Exit('Char')
  else if IsSpanType(ColType, Result) then
    Exit
  else if Pos('array of ', ColType) = 1 then
    Exit(Trim(Copy(ColType, 10, Length(ColType))))
  else if Pos('] of ', ColType) > 0 then
  begin
    P1 := Pos('] of ', ColType);
    Exit(Trim(Copy(ColType, P1 + 5, Length(ColType))));
  end
  else if Assigned(FModule) then
  begin
    for I := 0 to FModule.Types.Count - 1 do
      if (FModule.Types[I] is TASTArrayDecl) and SameText(TASTArrayDecl(FModule.Types[I]).Name, ColType) then
        Exit(TASTArrayDecl(FModule.Types[I]).ElemType);
  end;
end;

function TDelSafeEmitterC.FindInlineVarType(Stmts: TASTNodeList; const AName: string): string;
var
  I, K: Integer;
  S: TASTStmt;
  VD: TASTVarDecl;
  MatchNode: TASTMatchStmt;
  CaseNode: TASTMatchCase;
begin
  Result := '';
  if not Assigned(Stmts) then Exit;
  for I := 0 to Stmts.Count - 1 do
  begin
    S := TASTStmt(Stmts[I]);
    if S is TASTVarDeclStmt then
    begin
      for K := 0 to TASTVarDeclStmt(S).Decls.Count - 1 do
      begin
        VD := TASTVarDecl(TASTVarDeclStmt(S).Decls[K]);
        if SameText(VD.Name, AName) then
          Exit(VD.TypeName);
      end;
    end
    else if S is TASTIfStmt then
    begin
      Result := FindInlineVarType(TASTIfStmt(S).ThenBranch, AName);
      if Result <> '' then Exit;
      Result := FindInlineVarType(TASTIfStmt(S).ElseBranch, AName);
      if Result <> '' then Exit;
    end
    else if S is TASTWhileStmt then
    begin
      Result := FindInlineVarType(TASTWhileStmt(S).Body, AName);
      if Result <> '' then Exit;
    end
    else if S is TASTForStmt then
    begin
      Result := FindInlineVarType(TASTForStmt(S).Body, AName);
      if Result <> '' then Exit;
    end
    else if S is TASTRepeatStmt then
    begin
      Result := FindInlineVarType(TASTRepeatStmt(S).Body, AName);
      if Result <> '' then Exit;
    end
    else if S is TASTUnsafeStmt then
    begin
      Result := FindInlineVarType(TASTUnsafeStmt(S).Body, AName);
      if Result <> '' then Exit;
    end
    else if S is TASTTryStmt then
    begin
      Result := FindInlineVarType(TASTTryStmt(S).TryBody, AName);
      if Result <> '' then Exit;
      Result := FindInlineVarType(TASTTryStmt(S).ExceptBody, AName);
      if Result <> '' then Exit;
    end
    else if S is TASTMatchStmt then
    begin
      MatchNode := TASTMatchStmt(S);
      for K := 0 to MatchNode.Cases.Count - 1 do
      begin
        CaseNode := TASTMatchCase(MatchNode.Cases[K]);
        Result := FindInlineVarType(CaseNode.Body, AName);
        if Result <> '' then Exit;
      end;
    end;
  end;
end;

procedure TDelSafeEmitterC.CollectAutoForVars(Stmts: TASTNodeList; VarNames, VarTypes: TStrings; const SkipNames: TStrings);
var
  I, K: Integer;
  S: TASTStmt;
  ForStmt: TASTForStmt;
  ElemT, KeyT, ValT, ColT: string;

  procedure AddAutoVar(const AName, AType: string);
  var
    J: Integer;
  begin
    for J := 0 to SkipNames.Count - 1 do
      if SameText(SkipNames[J], AName) then Exit;
    for J := 0 to VarNames.Count - 1 do
      if SameText(VarNames[J], AName) then Exit;
    VarNames.Add(AName);
    VarTypes.Add(AType);
  end;
begin
  if not Assigned(Stmts) then Exit;
  for I := 0 to Stmts.Count - 1 do
  begin
    S := TASTStmt(Stmts[I]);
    if S is TASTForStmt then
    begin
      ForStmt := TASTForStmt(S);
      if Assigned(ForStmt.CollectionExpr) then
      begin
        ColT := GetExprTypeName(ForStmt.CollectionExpr);
        if IsMapType(ColT, KeyT, ValT) then
        begin
          AddAutoVar(ForStmt.VarName, EmitTypeRef(KeyT));
          if ForStmt.ValVarName <> '' then
            AddAutoVar(ForStmt.ValVarName, EmitTypeRef(ValT));
        end
        else
        begin
          ElemT := GetCollectionElemType(ForStmt.CollectionExpr);
          if ElemT <> '' then
            AddAutoVar(ForStmt.VarName, EmitTypeRef(ElemT))
          else
            AddAutoVar(ForStmt.VarName, 'int32_t');
        end;
      end
      else
        AddAutoVar(ForStmt.VarName, 'int32_t');
      CollectAutoForVars(ForStmt.Body, VarNames, VarTypes, SkipNames);
    end
    else if S is TASTIfStmt then
    begin
      CollectAutoForVars(TASTIfStmt(S).ThenBranch, VarNames, VarTypes, SkipNames);
      CollectAutoForVars(TASTIfStmt(S).ElseBranch, VarNames, VarTypes, SkipNames);
    end
    else if S is TASTWhileStmt then
      CollectAutoForVars(TASTWhileStmt(S).Body, VarNames, VarTypes, SkipNames)
    else if S is TASTRepeatStmt then
      CollectAutoForVars(TASTRepeatStmt(S).Body, VarNames, VarTypes, SkipNames)
    else if S is TASTUnsafeStmt then
      CollectAutoForVars(TASTUnsafeStmt(S).Body, VarNames, VarTypes, SkipNames)
    else if S is TASTTryStmt then
    begin
      CollectAutoForVars(TASTTryStmt(S).TryBody, VarNames, VarTypes, SkipNames);
      CollectAutoForVars(TASTTryStmt(S).ExceptBody, VarNames, VarTypes, SkipNames);
    end
    else if S is TASTMatchStmt then
    begin
      for K := 0 to TASTMatchStmt(S).Cases.Count - 1 do
        CollectAutoForVars(TASTMatchCase(TASTMatchStmt(S).Cases[K]).Body, VarNames, VarTypes, SkipNames);
    end;
  end;
end;

procedure TDelSafeEmitterC.CollectMapsFromType(const AType: string; Tags, Keys, Vals: TStrings);
var
  K, V, Tag: string;
begin
  if IsMapType(AType, K, V) then
  begin
    Tag := MapTag(K, V);
    if Tags.IndexOf(Tag) = -1 then
    begin
      Tags.Add(Tag);
      Keys.Add(K);
      Vals.Add(V);
    end;
  end;
end;

procedure TDelSafeEmitterC.CollectMapsFromExpr(Expr: TASTExpr; Tags, Keys, Vals: TStrings);
var
  I: Integer;
begin
  if not Assigned(Expr) then Exit;
  if Expr is TASTMapLiteralExpr then
  begin
    CollectMapsFromType(GetExprTypeName(Expr), Tags, Keys, Vals);
    for I := 0 to TASTMapLiteralExpr(Expr).Keys.Count - 1 do
    begin
      CollectMapsFromExpr(TASTExpr(TASTMapLiteralExpr(Expr).Keys[I]), Tags, Keys, Vals);
      CollectMapsFromExpr(TASTExpr(TASTMapLiteralExpr(Expr).Values[I]), Tags, Keys, Vals);
    end;
  end
  else if Expr is TASTBinaryExpr then
  begin
    CollectMapsFromExpr(TASTBinaryExpr(Expr).Left, Tags, Keys, Vals);
    CollectMapsFromExpr(TASTBinaryExpr(Expr).Right, Tags, Keys, Vals);
  end
  else if Expr is TASTUnaryExpr then
    CollectMapsFromExpr(TASTUnaryExpr(Expr).Expr, Tags, Keys, Vals)
  else if Expr is TASTCastExpr then
    CollectMapsFromExpr(TASTCastExpr(Expr).Expr, Tags, Keys, Vals)
  else if Expr is TASTMemberAccessExpr then
    CollectMapsFromExpr(TASTMemberAccessExpr(Expr).Target, Tags, Keys, Vals)
  else if Expr is TASTCallExpr then
  begin
    for I := 0 to TASTCallExpr(Expr).Args.Count - 1 do
      CollectMapsFromExpr(TASTCallArg(TASTCallExpr(Expr).Args[I]).Expr, Tags, Keys, Vals);
  end
  else if Expr is TASTIndexExpr then
  begin
    CollectMapsFromExpr(TASTIndexExpr(Expr).Target, Tags, Keys, Vals);
    for I := 0 to TASTIndexExpr(Expr).Indices.Count - 1 do
      CollectMapsFromExpr(TASTExpr(TASTIndexExpr(Expr).Indices[I]), Tags, Keys, Vals);
  end
  else if Expr is TASTIfExpr then
  begin
    CollectMapsFromExpr(TASTIfExpr(Expr).Condition, Tags, Keys, Vals);
    CollectMapsFromExpr(TASTIfExpr(Expr).ThenExpr, Tags, Keys, Vals);
    CollectMapsFromExpr(TASTIfExpr(Expr).ElseExpr, Tags, Keys, Vals);
  end
  else if Expr is TASTMatchExpr then
  begin
    CollectMapsFromExpr(TASTMatchExpr(Expr).Expr, Tags, Keys, Vals);
    for I := 0 to TASTMatchExpr(Expr).Cases.Count - 1 do
    begin
      CollectMapsFromExpr(TASTMatchCase(TASTMatchExpr(Expr).Cases[I]).Guard, Tags, Keys, Vals);
      CollectMapsFromExpr(TASTMatchCase(TASTMatchExpr(Expr).Cases[I]).ValueExpr, Tags, Keys, Vals);
    end;
  end;
end;

procedure TDelSafeEmitterC.CollectMapsFromStmts(Stmts: TASTNodeList; Tags, Keys, Vals: TStrings);
var
  I, K: Integer;
  S: TASTStmt;
begin
  if not Assigned(Stmts) then Exit;
  for I := 0 to Stmts.Count - 1 do
  begin
    S := TASTStmt(Stmts[I]);
    if S is TASTVarDeclStmt then
    begin
      for K := 0 to TASTVarDeclStmt(S).Decls.Count - 1 do
      begin
        CollectMapsFromType(TASTVarDecl(TASTVarDeclStmt(S).Decls[K]).TypeName, Tags, Keys, Vals);
        CollectMapsFromExpr(TASTVarDecl(TASTVarDeclStmt(S).Decls[K]).InitialExpr, Tags, Keys, Vals);
      end;
    end
    else if S is TASTAssignStmt then
    begin
      CollectMapsFromExpr(TASTAssignStmt(S).Target, Tags, Keys, Vals);
      CollectMapsFromExpr(TASTAssignStmt(S).Expr, Tags, Keys, Vals);
    end
    else if S is TASTCallStmt then
      CollectMapsFromExpr(TASTCallStmt(S).CallExpr, Tags, Keys, Vals)
    else if S is TASTReturnStmt then
      CollectMapsFromExpr(TASTReturnStmt(S).Expr, Tags, Keys, Vals)
    else if S is TASTIfStmt then
    begin
      CollectMapsFromExpr(TASTIfStmt(S).Condition, Tags, Keys, Vals);
      CollectMapsFromStmts(TASTIfStmt(S).ThenBranch, Tags, Keys, Vals);
      CollectMapsFromStmts(TASTIfStmt(S).ElseBranch, Tags, Keys, Vals);
    end
    else if S is TASTWhileStmt then
    begin
      CollectMapsFromExpr(TASTWhileStmt(S).Condition, Tags, Keys, Vals);
      CollectMapsFromStmts(TASTWhileStmt(S).Body, Tags, Keys, Vals);
    end
    else if S is TASTForStmt then
    begin
      CollectMapsFromExpr(TASTForStmt(S).CollectionExpr, Tags, Keys, Vals);
      CollectMapsFromStmts(TASTForStmt(S).Body, Tags, Keys, Vals);
    end
    else if S is TASTRepeatStmt then
    begin
      CollectMapsFromStmts(TASTRepeatStmt(S).Body, Tags, Keys, Vals);
      CollectMapsFromExpr(TASTRepeatStmt(S).Condition, Tags, Keys, Vals);
    end
    else if S is TASTUnsafeStmt then
      CollectMapsFromStmts(TASTUnsafeStmt(S).Body, Tags, Keys, Vals)
    else if S is TASTTryStmt then
    begin
      CollectMapsFromStmts(TASTTryStmt(S).TryBody, Tags, Keys, Vals);
      CollectMapsFromStmts(TASTTryStmt(S).ExceptBody, Tags, Keys, Vals);
    end
    else if S is TASTMatchStmt then
    begin
      CollectMapsFromExpr(TASTMatchStmt(S).Expr, Tags, Keys, Vals);
      for K := 0 to TASTMatchStmt(S).Cases.Count - 1 do
      begin
        CollectMapsFromExpr(TASTMatchCase(TASTMatchStmt(S).Cases[K]).Guard, Tags, Keys, Vals);
        CollectMapsFromStmts(TASTMatchCase(TASTMatchStmt(S).Cases[K]).Body, Tags, Keys, Vals);
      end;
    end;
  end;
end;

procedure TDelSafeEmitterC.CollectMapsFromModule(AModule: TASTModule; Tags, Keys, Vals: TStrings);
var
  I, J: Integer;
  Rec: TASTRecordDecl;
  Func: TASTFunction;
begin
  for I := 0 to AModule.Types.Count - 1 do
  begin
    if AModule.Types[I] is TASTMapDecl then
      CollectMapsFromType(TASTMapDecl(AModule.Types[I]).Name, Tags, Keys, Vals)
    else if AModule.Types[I] is TASTRecordDecl then
    begin
      Rec := TASTRecordDecl(AModule.Types[I]);
      for J := 0 to Rec.Fields.Count - 1 do
        CollectMapsFromType(TASTRecordField(Rec.Fields[J]).TypeName, Tags, Keys, Vals);
    end
    else if AModule.Types[I] is TASTArrayDecl then
      CollectMapsFromType(TASTArrayDecl(AModule.Types[I]).ElemType, Tags, Keys, Vals);
  end;
  for I := 0 to AModule.Functions.Count - 1 do
  begin
    Func := TASTFunction(AModule.Functions[I]);
    FCurrentFunc := Func;
    CollectMapsFromType(Func.ReturnType, Tags, Keys, Vals);
    for J := 0 to Func.Params.Count - 1 do
      CollectMapsFromType(TASTParam(Func.Params[J]).TypeName, Tags, Keys, Vals);
    for J := 0 to Func.LocalVars.Count - 1 do
    begin
      CollectMapsFromType(TASTVarDecl(Func.LocalVars[J]).TypeName, Tags, Keys, Vals);
      CollectMapsFromExpr(TASTVarDecl(Func.LocalVars[J]).InitialExpr, Tags, Keys, Vals);
    end;
    CollectMapsFromStmts(Func.Body, Tags, Keys, Vals);
    FCurrentFunc := nil;
  end;
  for I := 0 to AModule.ModuleVars.Count - 1 do
  begin
    CollectMapsFromType(TASTVarDecl(AModule.ModuleVars[I]).TypeName, Tags, Keys, Vals);
    CollectMapsFromExpr(TASTVarDecl(AModule.ModuleVars[I]).InitialExpr, Tags, Keys, Vals);
  end;
  CollectMapsFromStmts(AModule.InitBody, Tags, Keys, Vals);
  CollectMapsFromStmts(AModule.FiniBody, Tags, Keys, Vals);
  if Assigned(AModule.ProgramBlock) then
  begin
    FProgramBlock := AModule.ProgramBlock;
    for I := 0 to AModule.ProgramBlock.LocalVars.Count - 1 do
    begin
      CollectMapsFromType(TASTVarDecl(AModule.ProgramBlock.LocalVars[I]).TypeName, Tags, Keys, Vals);
      CollectMapsFromExpr(TASTVarDecl(AModule.ProgramBlock.LocalVars[I]).InitialExpr, Tags, Keys, Vals);
    end;
    CollectMapsFromStmts(AModule.ProgramBlock.Body, Tags, Keys, Vals);
    FProgramBlock := nil;
  end;
end;

procedure TDelSafeEmitterC.EmitMapRuntimeDecls(Tags, Keys, Vals: TStrings; BuiltinOnly: Boolean);
var
  I: Integer;
  IsBuiltin: Boolean;
begin
  for I := 0 to Tags.Count - 1 do
  begin
    IsBuiltin := IsBuiltinMapSideType(Keys[I]) and IsBuiltinMapSideType(Vals[I]);
    if IsBuiltin = BuiltinOnly then
    begin
      Emit(Format('typedef struct { %s key; %s val; } TDelSafeMapEntry_%s;', [EmitTypeRef(Keys[I]), EmitTypeRef(Vals[I]), Tags[I]]));
      Emit(Format('typedef struct { TDelSafeMapEntry_%s* entries; int32_t count; int32_t capacity; } TDelSafeMap_%s;', [Tags[I], Tags[I]]));
    end;
  end;
  if Tags.Count > 0 then Emit('');
end;

procedure TDelSafeEmitterC.EmitMapRuntimeHelpers(Tags, Keys, Vals: TStrings);
var
  I: Integer;
  Tag, CK, CV, KeyEq, DefRet: string;
begin
  for I := 0 to Tags.Count - 1 do
  begin
    Tag := Tags[I];
    CK := EmitTypeRef(Keys[I]);
    CV := EmitTypeRef(Vals[I]);
    if Keys[I] = 'String' then
      KeyEq := '(m->entries[i].key == k || (m->entries[i].key && k && strcmp(m->entries[i].key, k) == 0))'
    else
      KeyEq := '(m->entries[i].key == k)';

    if Vals[I] = 'String' then DefRet := 'return "";'
    else if Vals[I] = 'Bool' then DefRet := 'return false;'
    else if Vals[I] = 'Char' then DefRet := 'return ''\0'';'
    else if (Vals[I] = 'Float32') or (Vals[I] = 'Float64') then DefRet := 'return 0.0;'
    else if IsIntCType(Vals[I]) then DefRet := 'return 0;'
    else if (Pos('^', Vals[I]) = 1) or (Vals[I] = 'Pointer') or (Pos('Box<', Vals[I]) > 0) then DefRet := 'return NULL;'
    else DefRet := Format('%s zero; memset(&zero, 0, sizeof(zero)); return zero;', [CV]);

    Emit(Format('static inline void DelSafeMapSet_%s(TDelSafeMap_%s* m, %s k, %s v) {', [Tag, Tag, CK, CV]));
    Emit('    for (int32_t i = 0; i < m->count; i++) {');
    Emit(Format('        if %s { m->entries[i].val = v; return; }', [KeyEq]));
    Emit('    }');
    Emit('    if (m->count >= m->capacity) {');
    Emit('        int32_t nc = (m->capacity == 0) ? 8 : m->capacity * 2;');
    Emit(Format('        m->entries = (TDelSafeMapEntry_%s*)realloc(m->entries, (size_t)nc * sizeof(TDelSafeMapEntry_%s));', [Tag, Tag]));
    Emit('        m->capacity = nc;');
    Emit('    }');
    Emit('    m->entries[m->count].key = k;');
    Emit('    m->entries[m->count].val = v;');
    Emit('    m->count++;');
    Emit('}');

    Emit(Format('static inline %s DelSafeMapGet_%s(const TDelSafeMap_%s* m, %s k) {', [CV, Tag, Tag, CK]));
    Emit('    for (int32_t i = 0; i < m->count; i++) {');
    Emit(Format('        if %s return m->entries[i].val;', [KeyEq]));
    Emit('    }');
    Emit('    ' + DefRet);
    Emit('}');

    Emit(Format('static inline bool DelSafeMapContains_%s(const TDelSafeMap_%s* m, %s k) {', [Tag, Tag, CK]));
    Emit('    for (int32_t i = 0; i < m->count; i++) {');
    Emit(Format('        if %s return true;', [KeyEq]));
    Emit('    }');
    Emit('    return false;');
    Emit('}');

    Emit(Format('static inline void DelSafeMapRemove_%s(TDelSafeMap_%s* m, %s k) {', [Tag, Tag, CK]));
    Emit('    for (int32_t i = 0; i < m->count; i++) {');
    Emit(Format('        if %s { m->count--; m->entries[i] = m->entries[m->count]; return; }', [KeyEq]));
    Emit('    }');
    Emit('}');
    Emit('');
  end;
end;

function IsCPolymorphicStdIntrinsic(Func: TASTFunction): Boolean;
begin
  Result := Assigned(Func) and
    (SameText(Func.Name, 'Abs') or SameText(Func.Name, 'Min') or
     SameText(Func.Name, 'Max') or SameText(Func.Name, 'Clamp') or
     SameText(Func.Name, 'AtomicLoad') or SameText(Func.Name, 'AtomicStore') or
     SameText(Func.Name, 'AtomicFetchAdd') or SameText(Func.Name, 'AtomicCompareExchange') or
     (Func.IsExtern and (Func.ExternLib = '') and
      (SameText(Func.Name, 'sin') or SameText(Func.Name, 'cos') or SameText(Func.Name, 'sqrt'))));
end;

function TDelSafeEmitterC.GetExprTypeName(Expr: TASTExpr): string;
var
  Id: TASTIdentifierExpr;
  Acc: TASTMemberAccessExpr;
  Call: TASTCallExpr;
  Bin: TASTBinaryExpr;
  TargetType, CleanTarget, KeyType, ValType, LeftType: string;
  I, J, P1, P2: Integer;
  Rec: TASTRecordDecl;
  V: TASTVarDecl;
  P: TASTParam;
  UserFn: TASTFunction;
  FnParams: TStringList;
  FnRet: string;
begin
  Result := '';
  if not Assigned(Expr) then Exit;

  if Expr is TASTLiteralExpr then
  begin
    case TASTLiteralExpr(Expr).Kind of
      lkInt: Exit('Int32');
      lkFloat: Exit('Float64');
      lkBool: Exit('Bool');
      lkString: Exit('String');
      lkChar: Exit('Char');
    end;
  end;

  if Expr is TASTIdentifierExpr then
  begin
    Id := TASTIdentifierExpr(Expr);
    if Id.IsFnValueRef and (Id.ResolvedFnType <> '') then
      Exit(Id.ResolvedFnType);
    if Id.ResolvedMonadType <> '' then
      Exit(Id.ResolvedMonadType);
    for I := FMatchBindNames.Count - 1 downto 0 do
      if SameText(FMatchBindNames[I], Id.Name) then
        Exit(FMatchBindTypes[I]);
    if Assigned(FCurrentFunc) and SameText(Id.Name, 'result') then
      Exit(FCurrentFunc.ReturnType);
    if Assigned(FCurrentFunc) then
    begin
      for I := 0 to FCurrentFunc.LocalVars.Count - 1 do
      begin
        V := TASTVarDecl(FCurrentFunc.LocalVars[I]);
        if SameText(V.Name, Id.Name) then Exit(V.TypeName);
      end;
      for I := 0 to FCurrentFunc.Params.Count - 1 do
      begin
        P := TASTParam(FCurrentFunc.Params[I]);
        if SameText(P.Name, Id.Name) then Exit(P.TypeName);
      end;
      LeftType := FindInlineVarType(FCurrentFunc.Body, Id.Name);
      if LeftType <> '' then Exit(LeftType);
    end;
    if Assigned(FProgramBlock) then
    begin
      for I := 0 to FProgramBlock.LocalVars.Count - 1 do
      begin
        V := TASTVarDecl(FProgramBlock.LocalVars[I]);
        if SameText(V.Name, Id.Name) then Exit(V.TypeName);
      end;
      LeftType := FindInlineVarType(FProgramBlock.Body, Id.Name);
      if LeftType <> '' then Exit(LeftType);
    end;
    if Assigned(FModule) then
    begin
      for I := 0 to FModule.ModuleVars.Count - 1 do
        if SameText(TASTVarDecl(FModule.ModuleVars[I]).Name, Id.Name) then
          Exit(TASTVarDecl(FModule.ModuleVars[I]).TypeName);
      for I := 0 to FModule.Constants.Count - 1 do
        if SameText(TASTConstDecl(FModule.Constants[I]).Name, Id.Name) then
        begin
          if TASTConstDecl(FModule.Constants[I]).TypeName <> '' then
            Exit(TASTConstDecl(FModule.Constants[I]).TypeName)
          else
            Exit(GetExprTypeName(TASTConstDecl(FModule.Constants[I]).ValueExpr));
        end;
      for I := 0 to FModule.Types.Count - 1 do
        if FModule.Types[I] is TASTEnumDecl then
          for J := 0 to TASTEnumDecl(FModule.Types[I]).Variants.Count - 1 do
            if SameText(TASTEnumVariant(TASTEnumDecl(FModule.Types[I]).Variants[J]).Name, Id.Name) then
              Exit(TASTEnumDecl(FModule.Types[I]).Name);
    end;
  end
  else if Expr is TASTMemberAccessExpr then
  begin
    Acc := TASTMemberAccessExpr(Expr);
    if (Acc.Target is TASTIdentifierExpr) and IsEnumName(TASTIdentifierExpr(Acc.Target).Name) then
      Exit(TASTIdentifierExpr(Acc.Target).Name);
    TargetType := ResolveAliasType(GetExprTypeName(Acc.Target));
    if IsSpanType(TargetType, ValType) then
    begin
      if SameText(Acc.Member, 'len') then Exit('USize');
      if SameText(Acc.Member, 'ptr') then Exit('^' + ValType);
    end;
    if (Pos('Result', TargetType) = 1) then
    begin
      if SameText(Acc.Member, 'is_ok') or SameText(Acc.Member, 'is_err') then Exit('Bool');
      SplitResultTypes(TargetType, KeyType, ValType);
      if SameText(Acc.Member, 'value') then Exit(KeyType);
      if SameText(Acc.Member, 'error') then Exit(ValType);
    end;
    if (Pos('Option<', TargetType) = 1) then
    begin
      if SameText(Acc.Member, 'is_some') or SameText(Acc.Member, 'is_none') then Exit('Bool');
      if SameText(Acc.Member, 'value') then
      begin
        CleanTarget := SafeUnwrapGeneric(TargetType, 'Option');
        if Pos('Box<', CleanTarget) = 1 then
          CleanTarget := SafeUnwrapGeneric(CleanTarget, 'Box');
        Exit(CleanTarget);
      end;
    end;
    if Pos('Box<', TargetType) > 0 then
    begin
      CleanTarget := TargetType;
      if Pos('Option<', CleanTarget) = 1 then
        CleanTarget := SafeUnwrapGeneric(CleanTarget, 'Option');
      if Pos('Box<', CleanTarget) = 1 then
        CleanTarget := SafeUnwrapGeneric(CleanTarget, 'Box');
    end
    else if Pos('Option<', TargetType) = 1 then
    begin
      CleanTarget := SafeUnwrapGeneric(TargetType, 'Option');
      if Pos('Box<', CleanTarget) = 1 then
        CleanTarget := SafeUnwrapGeneric(CleanTarget, 'Box');
    end
    else
      CleanTarget := TargetType;

    if Assigned(FModule) then
    begin
      for I := 0 to FModule.Types.Count - 1 do
      begin
        if (FModule.Types[I] is TASTRecordDecl) and SameText(TASTRecordDecl(FModule.Types[I]).Name, CleanTarget) then
        begin
          Rec := TASTRecordDecl(FModule.Types[I]);
          for J := 0 to Rec.Fields.Count - 1 do
          begin
            if SameText(TASTRecordField(Rec.Fields[J]).Name, Acc.Member) then
              Exit(TASTRecordField(Rec.Fields[J]).TypeName);
          end;
        end;
      end;
    end;
  end
  else if Expr is TASTBinaryExpr then
  begin
    Bin := TASTBinaryExpr(Expr);
    if (Bin.Op = '=') or (Bin.Op = '<>') or (Bin.Op = '<') or (Bin.Op = '<=') or
       (Bin.Op = '>') or (Bin.Op = '>=') or SameText(Bin.Op, 'implies') or SameText(Bin.Op, 'in') then
      Exit('Bool');
    if SameText(Bin.Op, 'and') or SameText(Bin.Op, 'or') or (Bin.Op = '&') or (Bin.Op = '|') then
    begin
      LeftType := GetExprTypeName(Bin.Left);
      if LeftType = 'Bool' then Exit('Bool');
      if IsIntCType(LeftType) then Exit(LeftType);
      if LeftType = '' then
      begin
        CleanTarget := GetExprTypeName(Bin.Right);
        if CleanTarget = 'Bool' then Exit('Bool');
        if IsIntCType(CleanTarget) then Exit(CleanTarget);
      end;
      Exit('');
    end;
    if Bin.Op = '+' then
    begin
      LeftType := GetExprTypeName(Bin.Left);
      if LeftType = 'String' then Exit('String');
      if (LeftType <> '') and IsSetType(LeftType) then Exit(LeftType);
      CleanTarget := GetExprTypeName(Bin.Right);
      if CleanTarget = 'String' then Exit('String');
      if (CleanTarget <> '') and IsSetType(CleanTarget) then Exit(CleanTarget);
      if LeftType <> '' then Exit(LeftType);
      Exit(CleanTarget);
    end;
    if (Bin.Op = '-') or (Bin.Op = '*') then
    begin
      LeftType := GetExprTypeName(Bin.Left);
      if LeftType <> '' then Exit(LeftType);
      Exit(GetExprTypeName(Bin.Right));
    end;
    if SameText(Bin.Op, 'shl') or SameText(Bin.Op, 'shr') or SameText(Bin.Op, 'xor') or
       SameText(Bin.Op, 'div') or SameText(Bin.Op, 'mod') or (Bin.Op = '/') then
    begin
      LeftType := GetExprTypeName(Bin.Left);
      if LeftType <> '' then Exit(LeftType);
      Exit(GetExprTypeName(Bin.Right));
    end;
  end
  else if Expr is TASTIndexExpr then
  begin
    if TASTIndexExpr(Expr).Target is TASTSetLiteralExpr then
    begin
      if TASTSetLiteralExpr(TASTIndexExpr(Expr).Target).Elements.Count > 0 then
        Exit(GetExprTypeName(TASTExpr(TASTSetLiteralExpr(TASTIndexExpr(Expr).Target).Elements[0])));
    end;
    TargetType := ResolveAliasType(GetExprTypeName(TASTIndexExpr(Expr).Target));
    if TargetType = 'String' then
      Exit('Char')
    else if IsSpanType(TargetType, ValType) then
      Exit(ValType)
    else if IsMapType(TargetType, KeyType, ValType) then
      Exit(ValType)
    else if Pos('array of ', TargetType) = 1 then
      Exit(Trim(Copy(TargetType, 10, Length(TargetType))))
    else if Pos('] of ', TargetType) > 0 then
      Exit(Trim(Copy(TargetType, Pos('] of ', TargetType) + 5, Length(TargetType))))
    else if Assigned(FModule) then
    begin
      for I := 0 to FModule.Types.Count - 1 do
        if (FModule.Types[I] is TASTArrayDecl) and SameText(TASTArrayDecl(FModule.Types[I]).Name, TargetType) then
          Exit(TASTArrayDecl(FModule.Types[I]).ElemType);
    end;
  end
  else if Expr is TASTUnaryExpr then
  begin
    TargetType := ResolveAliasType(GetExprTypeName(TASTUnaryExpr(Expr).Expr));
    if TASTUnaryExpr(Expr).Op = '?' then
    begin
      if Pos('Result', TargetType) = 1 then
      begin
        SplitResultTypes(TargetType, KeyType, ValType);
        Exit(KeyType);
      end
      else if Pos('Option<', TargetType) = 1 then
        Exit(Trim(Copy(TargetType, 8, Length(TargetType) - 8)));
    end
    else if TASTUnaryExpr(Expr).Op = '@' then
    begin
      if (TASTUnaryExpr(Expr).Expr is TASTIdentifierExpr) and Assigned(FindFunction(TASTIdentifierExpr(TASTUnaryExpr(Expr).Expr).Name)) then
        Exit('Pointer');
      Exit('^' + TargetType);
    end
    else if (TASTUnaryExpr(Expr).Op = '^') and (Pos('^', TargetType) = 1) then
      Exit(Copy(TargetType, 2, Length(TargetType)))
    else if SameText(TASTUnaryExpr(Expr).Op, 'not') or (TASTUnaryExpr(Expr).Op = '-') then
      Exit(TargetType);
  end
  else if Expr is TASTMapLiteralExpr then
  begin
    if TASTMapLiteralExpr(Expr).Keys.Count > 0 then
    begin
      KeyType := GetExprTypeName(TASTExpr(TASTMapLiteralExpr(Expr).Keys[0]));
      ValType := GetExprTypeName(TASTExpr(TASTMapLiteralExpr(Expr).Values[0]));
      if (KeyType <> '') and (ValType <> '') then
        Exit(Format('map[%s]%s', [KeyType, ValType]));
    end;
  end
  else if Expr is TASTMatchExpr then
  begin
    for I := 0 to TASTMatchExpr(Expr).Cases.Count - 1 do
    begin
      LeftType := ResolveAliasType(GetExprTypeName(TASTMatchCase(TASTMatchExpr(Expr).Cases[I]).ValueExpr));
      if LeftType <> '' then Exit(LeftType);
    end;
  end
  else if Expr is TASTCastExpr then
    Exit(TASTCastExpr(Expr).TargetType)
  else if Expr is TASTIfExpr then
  begin
    LeftType := ResolveAliasType(GetExprTypeName(TASTIfExpr(Expr).ThenExpr));
    CleanTarget := ResolveAliasType(GetExprTypeName(TASTIfExpr(Expr).ElseExpr));
    if (LeftType = 'Float64') or (CleanTarget = 'Float64') then Exit('Float64');
    if (LeftType = 'Float32') or (CleanTarget = 'Float32') then Exit('Float32');
    if (LeftType = 'Int64') or (CleanTarget = 'Int64') then Exit('Int64');
    if (LeftType = 'UInt64') or (CleanTarget = 'UInt64') then Exit('UInt64');
    if (LeftType = 'USize') or (CleanTarget = 'USize') then Exit('USize');
    if (LeftType = 'ISize') or (CleanTarget = 'ISize') then Exit('ISize');
    if LeftType <> '' then Exit(LeftType);
    Exit(CleanTarget);
  end
  else if Expr is TASTCallExpr then
  begin
    Call := TASTCallExpr(Expr);
    if Call.IsIndirectCall and (Call.IndirectFnType <> '') then
    begin
      FnParams := TStringList.Create;
      try
        if SplitFnType(Call.IndirectFnType, FnParams, FnRet) or
           SplitCFnType(Call.IndirectFnType, FnParams, FnRet) then
          Exit(FnRet);
      finally
        FnParams.Free;
      end;
    end;
    if Call.ResolvedMonadType <> '' then Exit(Call.ResolvedMonadType);
    if Call.Callee = 'Box' then Exit('Box');
    if (Call.Callee = 'Ok') and (Call.Args.Count >= 1) then
    begin
      TargetType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
      if TargetType = '' then TargetType := 'Int32';
      Exit('Result<' + TargetType + ', Int32>');
    end;
    if Call.Callee = 'Err' then
    begin
      if Call.Args.Count >= 1 then
        TargetType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr))
      else
        TargetType := 'Int32';
      if TargetType = '' then TargetType := 'Int32';
      Exit('Result<Int32, ' + TargetType + '>');
    end;
    if Call.Callee = 'Some' then
    begin
      if Call.Args.Count >= 1 then
        TargetType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr))
      else
        TargetType := '';
      if (TargetType <> '') and (TargetType <> 'Box') and (Pos('Box<', TargetType) <> 1) and
         (Pos('^', TargetType) <> 1) and (TargetType <> 'Pointer') then
        Exit('Option<' + TargetType + '>')
      else
        Exit('Option');
    end;
    if Pos('.', Call.Callee) > 0 then
    begin
      LeftType := Copy(Call.Callee, 1, Pos('.', Call.Callee) - 1);
      if IsEnumName(LeftType) then
        Exit(LeftType);
    end;
    UserFn := FindFunction(Call.Callee);
    if Assigned(UserFn) and (not IsCPolymorphicStdIntrinsic(UserFn)) then
    begin
      if UserFn.IsAsync then
        Exit('Task<' + UserFn.ReturnType + '>')
      else
        Exit(UserFn.ReturnType);
    end;
    if SameText(Call.Callee, 'Default') and (Call.Args.Count = 1) and (TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr) then
      Exit(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
    if (Call.Callee = 'ReadFile') or (Call.Callee = 'CharAt') or (Call.Callee = 'Substring') or (Call.Callee = 'ToString') or
       (Call.Callee = 'IntToStr') or (Call.Callee = 'FloatToStr') or (Call.Callee = 'BoolToStr') or (Call.Callee = 'CharToStr') or
       (Call.Callee = '__InterpToStr') or (Call.Callee = '__JsonGetStr') or (Call.Callee = '__JsonGetObj') or
       (Call.Callee = 'SocketRecv') or (Call.Callee = 'SocketRecvHex') or (Call.Callee = 'SocketPeerIP') or
       (Call.Callee = 'CharFromByte') or (Call.Callee = 'ParamStr') or
       SameText(Call.Callee, 'Trim') or SameText(Call.Callee, 'UpperCase') or SameText(Call.Callee, 'LowerCase') or SameText(Call.Callee, 'Replace') or
       SameText(Call.Callee, 'Join') or SameText(Call.Callee, 'PadLeft') or SameText(Call.Callee, 'PadRight') or
       SameText(Call.Callee, 'RepeatStr') or SameText(Call.Callee, 'ReadLn') or SameText(Call.Callee, 'GetEnv') or
       SameText(Call.Callee, 'GetCwd') or SameText(Call.Callee, 'GetTempDir') then Exit('String');
    if SameText(Call.Callee, 'Split') or SameText(Call.Callee, 'ListDir') or (Call.Callee = 'ExecProcess') then Exit('array of String');
    if (Call.Callee = 'ReadFileBytes') or (Call.Callee = 'SocketRecvBytes') or (Call.Callee = 'OsRandomBytes') then Exit('array of UInt8');
    if (Call.Callee = 'SocketPollMany') then Exit('array of Int32');
    if SameText(Call.Callee, 'TryStrToInt') then Exit('Option<Int32>');
    if SameText(Call.Callee, 'TryStrToFloat') then Exit('Option<Float64>');
    if SameText(Call.Callee, 'NewChannel') and (Call.GenericArgs.Count = 1) then
      Exit('Channel<' + Call.GenericArgs[0] + '>');
    if (SameText(Call.Callee, 'Recv') or SameText(Call.Callee, 'TryRecv')) and (Call.Args.Count >= 1) then
    begin
      TargetType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
      if (Copy(TargetType, 1, 8) = 'Channel<') and (TargetType[Length(TargetType)] = '>') then
        Exit('Option<' + Trim(Copy(TargetType, 9, Length(TargetType) - 9)) + '>');
    end;
    if SameText(Call.Callee, 'Send') or SameText(Call.Callee, 'TrySend') or
       SameText(Call.Callee, 'IsChannelEmpty') or SameText(Call.Callee, 'IsChannelFull') or
       SameText(Call.Callee, 'IsChannelClosed') or (Call.Callee = '__SyncAtomicCas') or
       (Call.Callee = '__SyncMutexTryLock') then Exit('Bool');
    if (Call.Callee = '__SyncAtomicNew') or (Call.Callee = '__SyncMutexNew') then Exit('Pointer');
    if (Call.Callee = '__SyncAtomicLoad') or (Call.Callee = '__SyncAtomicAdd') or
       SameText(Call.Callee, 'ChannelLen') then Exit('Int32');
    if (Call.Callee = '__SyncAtomicStore') or (Call.Callee = '__SyncAtomicFree') or
       (Call.Callee = '__SyncMutexLock') or (Call.Callee = '__SyncMutexUnlock') or
       (Call.Callee = '__SyncMutexFree') or SameText(Call.Callee, 'CloseChannel') or
       SameText(Call.Callee, 'DestroyChannel') then Exit('Void');
    if (Call.Callee = '__JsonGetInt') then Exit('Int32');
    if (Call.Callee = '__JsonGetFloat') then Exit('Float64');
    if (Call.Callee = '__JsonGetBool') or (Call.Callee = '__JsonHasValue') then Exit('Bool');
    if (Call.Callee = '__JsonGetChar') or SameText(Call.Callee, 'Chr') or SameText(Call.Callee, 'Char') then Exit('Char');
    if SameText(Call.Callee, 'Slice') and (Call.Args.Count >= 1) then
    begin
      TargetType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
      Exit(TargetType);
    end;
    if SameText(Call.Callee, 'Abs') and (Call.Args.Count = 1) then
    begin
      TargetType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
      if TargetType = '' then Exit('Int32');
      Exit(TargetType);
    end;
    if (SameText(Call.Callee, 'Min') or SameText(Call.Callee, 'Max') or SameText(Call.Callee, 'Clamp') or
        SameText(Call.Callee, 'WrappingAdd') or SameText(Call.Callee, 'WrappingSub') or SameText(Call.Callee, 'WrappingMul')) and (Call.Args.Count >= 2) then
    begin
      LeftType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
      CleanTarget := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[1]).Expr));
      if (LeftType = 'Float64') or (CleanTarget = 'Float64') then Exit('Float64');
      if (LeftType = 'Float32') or (CleanTarget = 'Float32') then Exit('Float32');
      if (LeftType = 'Int64') or (CleanTarget = 'Int64') then Exit('Int64');
      if (LeftType = 'UInt64') or (CleanTarget = 'UInt64') then Exit('UInt64');
      if LeftType <> '' then Exit(LeftType);
      Exit(CleanTarget);
    end;
    if SameText(Call.Callee, 'Pop') and (Call.Args.Count = 1) then
    begin
      TargetType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
      if Pos('array of ', TargetType) = 1 then
        Exit(Trim(Copy(TargetType, 10, Length(TargetType))));
      if Assigned(FModule) then
        for I := 0 to FModule.Types.Count - 1 do
          if (FModule.Types[I] is TASTArrayDecl) and SameText(TASTArrayDecl(FModule.Types[I]).Name, TargetType) then
            Exit(TASTArrayDecl(FModule.Types[I]).ElemType);
    end;
    if SameText(Call.Callee, 'Length') or SameText(Call.Callee, 'Count') or SameText(Call.Callee, 'Ord') or SameText(Call.Callee, 'SizeOf') or
       SameText(Call.Callee, 'IndexOf') or (Call.Callee = 'StrToInt') or SameText(Call.Callee, 'RandomInt') or (Call.Callee = 'SocketCreate') or
       (Call.Callee = 'SocketListen') or (Call.Callee = 'SocketAccept') or (Call.Callee = 'SocketConnect') or
       (Call.Callee = 'SocketSend') or (Call.Callee = 'SocketSendHex') or (Call.Callee = 'SocketSendBytes') or (Call.Callee = 'ByteAt') or (Call.Callee = 'ParamCount') or
       (Call.Callee = 'SocketPoll') or (Call.Callee = 'SignalLastCode') or
       (Call.Callee = 'GetLocalUtcOffsetSeconds') then Exit('Int32');
    if SameText(Call.Callee, 'sin') or SameText(Call.Callee, 'cos') or SameText(Call.Callee, 'tan') or
       SameText(Call.Callee, 'sqrt') or SameText(Call.Callee, 'floor') or SameText(Call.Callee, 'ceil') or
       SameText(Call.Callee, 'round') or SameText(Call.Callee, 'pow') or SameText(Call.Callee, 'exp') or
       SameText(Call.Callee, 'log') or SameText(Call.Callee, 'atan2') or SameText(Call.Callee, 'RandomFloat') or
       SameText(Call.Callee, 'StrToFloat') or (Call.Callee = 'Now') then Exit('Float64');
    if (Call.Callee = 'GetTickCount64') or (Call.Callee = 'GetNanoseconds') then Exit('UInt64');
    if (Call.Callee = 'FileSize') or (Call.Callee = 'SocketSendFile') or (Call.Callee = 'GetUnixTimestampMs') then Exit('Int64');
    if SameText(Call.Callee, 'Contains') or SameText(Call.Callee, 'StartsWith') or SameText(Call.Callee, 'EndsWith') or
       SameText(Call.Callee, 'BitTest') or
       (Call.Callee = 'FileExists') or (Call.Callee = 'WriteFile') or (Call.Callee = 'WriteFileBytes') or (Call.Callee = 'CreateDir') or (Call.Callee = 'RemoveDir') or
       (Call.Callee = 'DeleteFile') or (Call.Callee = 'DirExists') or (Call.Callee = 'SocketSetTimeout') or
       (Call.Callee = 'SocketSetNonBlocking') or (Call.Callee = 'SignalInstallShutdown') or (Call.Callee = 'SignalHasShutdown') or
       SameText(Call.Callee, 'SetEnv') or SameText(Call.Callee, 'HasEnv') or SameText(Call.Callee, 'UnsetEnv') or
       SameText(Call.Callee, 'SetCwd') or SameText(Call.Callee, 'CopyFile') or SameText(Call.Callee, 'RenameFile') then Exit('Bool');
    if SameText(Call.Callee, 'BitMask') or SameText(Call.Callee, 'BitSet') or
       SameText(Call.Callee, 'BitClear') or SameText(Call.Callee, 'BitExtract') or
       SameText(Call.Callee, 'BitInsert') then Exit('UInt64');
    if SameText(Call.Callee, 'Clear') or SameText(Call.Callee, 'Delete') or SameText(Call.Callee, 'Insert') or
       SameText(Call.Callee, 'Inc') or SameText(Call.Callee, 'Dec') or SameText(Call.Callee, 'Remove') or
       SameText(Call.Callee, 'Print') or (Call.Callee = 'SocketClose') or (Call.Callee = 'Assert') or (Call.Callee = 'SleepMs') or
       (Call.Callee = 'SignalResetShutdown') or (Call.Callee = 'SignalTriggerShutdown') then Exit('Void');
    if SameText(Call.Callee, 'PtrFromAddr') and (Call.GenericArgs.Count = 1) then
      Exit('^' + Call.GenericArgs[0]);
    if SameText(Call.Callee, 'AddrOf') or SameText(Call.Callee, 'AlignOf') or SameText(Call.Callee, 'OffsetOf') then
      Exit('USize');
    if SameText(Call.Callee, 'SpanFromPtr') and (Call.GenericArgs.Count = 1) then
      Exit('Span<' + Call.GenericArgs[0] + '>');
    if (SameText(Call.Callee, 'SpanFromArray') or SameText(Call.Callee, 'AsSpan')) and (Call.Args.Count >= 1) then
    begin
      ValType := GetCollectionElemType(TASTCallArg(Call.Args[0]).Expr);
      if ValType <> '' then Exit('Span<' + ValType + '>');
    end;
    if SameText(Call.Callee, 'AsReadOnlySpan') and (Call.Args.Count = 1) then
    begin
      ValType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
      if ValType = 'String' then Exit('ReadOnlySpan<UInt8>');
      if IsSpanType(ValType, ValType) then Exit('ReadOnlySpan<' + ValType + '>');
      ValType := GetCollectionElemType(TASTCallArg(Call.Args[0]).Expr);
      if ValType <> '' then Exit('ReadOnlySpan<' + ValType + '>');
    end;
    if SameText(Call.Callee, 'AsBytes') and (Call.Args.Count = 1) then
    begin
      if ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr)) = 'String' then
        Exit('ReadOnlySpan<UInt8>');
    end;
    if SameText(Call.Callee, 'SubSpan') and (Call.Args.Count >= 1) then
      Exit(ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr)));
    if SameText(Call.Callee, 'VolatileRead') and (Call.GenericArgs.Count = 1) then
      Exit(Call.GenericArgs[0]);
    if SameText(Call.Callee, 'VolatileWrite') then
      Exit('Void');
    if SameText(Call.Callee, 'CStrToString') then Exit('String');
    if SameText(Call.Callee, 'StringAsCStr') then Exit('CStr');
    if (SameText(Call.Callee, 'AtomicLoad') or SameText(Call.Callee, 'AtomicExchange') or
        SameText(Call.Callee, 'AtomicFetchAdd') or SameText(Call.Callee, 'AtomicFetchSub')) and
       (Call.GenericArgs.Count = 1) then
      Exit(Call.GenericArgs[0]);
    if SameText(Call.Callee, 'AtomicCompareExchange') and (Call.GenericArgs.Count = 1) then
      Exit('Bool');
    if (SameText(Call.Callee, 'AtomicStore') and (Call.GenericArgs.Count = 1)) or
       SameText(Call.Callee, 'MemoryFence') or
       SameText(Call.Callee, 'ReadFence') or SameText(Call.Callee, 'WriteFence') or
       SameText(Call.Callee, 'CompilerFence') or SameText(Call.Callee, 'CpuRelax') then
      Exit('Void');
    if IsRecordName(Call.Callee) or IsTypeIdentifier(Call.Callee) then Exit(Call.Callee);
    if Assigned(FModule) then
    begin
      for I := 0 to FModule.Functions.Count - 1 do
        if SameText(TASTFunction(FModule.Functions[I]).Name, Call.Callee) then
        begin
          if TASTFunction(FModule.Functions[I]).IsAsync then
            Exit('Task<' + TASTFunction(FModule.Functions[I]).ReturnType + '>')
          else
            Exit(TASTFunction(FModule.Functions[I]).ReturnType);
        end;
    end;
  end
  else if Expr is TASTTupleLiteralExpr then
    Exit(TASTTupleLiteralExpr(Expr).ResolvedType)
  else if Expr is TASTLambdaExpr then
    Exit(TASTLambdaExpr(Expr).ResolvedFnType)
  else if Expr is TASTAwaitExpr then
  begin
    if TASTAwaitExpr(Expr).ResolvedInnerType <> '' then
      Exit(TASTAwaitExpr(Expr).ResolvedInnerType);
    TargetType := ResolveAliasType(GetExprTypeName(TASTAwaitExpr(Expr).Expr));
    if (Copy(TargetType, 1, 5) = 'Task<') and (TargetType[Length(TargetType)] = '>') then
      Exit(Copy(TargetType, 6, Length(TargetType) - 6))
    else
      Exit(TargetType);
  end
  else if Expr is TASTSpawnExpr then
  begin
    if TASTSpawnExpr(Expr).ResolvedTaskType <> '' then
      Exit(TASTSpawnExpr(Expr).ResolvedTaskType);
    TargetType := GetExprTypeName(TASTSpawnExpr(Expr).CallExpr);
    if (Copy(TargetType, 1, 5) = 'Task<') and (TargetType[Length(TargetType)] = '>') then
      Exit(TargetType)
    else
      Exit('Task<' + TargetType + '>');
  end;
end;

function TDelSafeEmitterC.IsPointerTarget(Expr: TASTExpr): Boolean;
var
  T: string;
begin
  T := ResolveAliasType(GetExprTypeName(Expr));
  Result := (Pos('Box<', T) = 1) or (Pos('Option<Box<', T) = 1) or SameText(T, 'Pointer') or SameText(T, 'Option<Pointer>') or (T = 'Box') or (Pos('^', T) = 1);
end;

function BuildCAttributes(IsPacked: Boolean; AlignBytes: Integer; const SectionName: string): string;
var
  Parts: string;
  procedure AppendPart(const S: string);
  begin
    if Parts <> '' then
      Parts := Parts + ', ';
    Parts := Parts + S;
  end;
begin
  Parts := '';
  if IsPacked then
    AppendPart('packed');
  if AlignBytes > 0 then
    AppendPart(Format('aligned(%d)', [AlignBytes]));
  if SectionName <> '' then
    AppendPart(Format('section("%s")', [SectionName]));
  if Parts <> '' then
    Result := '__attribute__((' + Parts + '))'
  else
    Result := '';
end;

function TDelSafeEmitterC.FormatCArrayVar(const AType, AName: string): string;
var
  P1, P2, I: Integer;
  DimsPart, ElemPart, DimsStr: string;
  DimsList: TStringList;
begin
  P1 := Pos('[', AType);
  P2 := Pos('] of ', AType);
  if (P1 > 0) and (P2 > P1) then
  begin
    DimsPart := Copy(AType, P1 + 1, P2 - P1 - 1);
    ElemPart := Copy(AType, P2 + 5, Length(AType));
    DimsList := TStringList.Create;
    try
      DimsList.CommaText := DimsPart;
      DimsStr := '';
      for I := 0 to DimsList.Count - 1 do
        DimsStr := DimsStr + Format('[%s]', [Trim(DimsList[I])]);
      Result := Format('%s %s%s;', [EmitTypeRef(Trim(ElemPart)), AName, DimsStr]);
    finally
      DimsList.Free;
    end;
  end
  else
    Result := Format('%s %s;', [EmitTypeRef(AType), AName]);
end;

function TDelSafeEmitterC.EmitTypeRef(const AType: string): string;
var
  Inner, Inner2, ValT, ErrT: string;
begin
  if AType = 'Bool' then Result := 'bool'
  else if AType = 'Int8' then Result := 'int8_t'
  else if AType = 'Int16' then Result := 'int16_t'
  else if AType = 'Int32' then Result := 'int32_t'
  else if AType = 'Int64' then Result := 'int64_t'
  else if AType = 'UInt8' then Result := 'uint8_t'
  else if AType = 'UInt16' then Result := 'uint16_t'
  else if AType = 'UInt32' then Result := 'uint32_t'
  else if AType = 'UInt64' then Result := 'uint64_t'
  else if AType = 'USize' then Result := 'uintptr_t'
  else if AType = 'ISize' then Result := 'intptr_t'
  else if AType = 'CChar' then Result := 'char'
  else if AType = 'CShort' then Result := 'short'
  else if AType = 'CInt' then Result := 'int'
  else if AType = 'CUInt' then Result := 'unsigned int'
  else if AType = 'CLong' then Result := 'long'
  else if AType = 'CULong' then Result := 'unsigned long'
  else if AType = 'Float32' then Result := 'float'
  else if AType = 'Float64' then Result := 'double'
  else if AType = 'Char' then Result := 'char'
  else if (AType = 'String') or (AType = 'CStr') then Result := 'const char*'
  else if AType = 'Void' then Result := 'void'
  else if AType = 'Pointer' then Result := 'void*'
  else if Pos('^', AType) = 1 then Result := EmitTypeRef(Copy(AType, 2, Length(AType))) + '*'
  else if Pos('array of ', AType) = 1 then Result := EmitTypeRef(Trim(Copy(AType, 10, Length(AType)))) + '*'
  else if IsTypedResult(AType, ValT, ErrT) then
    Result := 'DelSafeRes_' + MangleTypeTag(ValT) + '__' + MangleTypeTag(ErrT)
  else if Pos('Result', AType) = 1 then Result := 'DelSafeResult'
  else if Pos('set of', AType) = 1 then Result := 'uint32_t'
  else if Pos('Box<', AType) > 0 then
  begin
    Inner := AType;
    if Pos('Option<', Inner) = 1 then Inner := SafeUnwrapGeneric(Inner, 'Option');
    if Pos('Box<', Inner) = 1 then Inner := SafeUnwrapGeneric(Inner, 'Box');
    Result := 'P' + EmitTypeRef(Inner);
  end
  else if (Copy(AType, 1, 5) = 'Task<') and (AType[Length(AType)] = '>') then
  begin
    Inner := Trim(Copy(AType, 6, Length(AType) - 6));
    if Inner = '' then Inner := 'Void';
    Result := 'DelSafeTask_' + MangleTypeTag(Inner);
  end
  else if (Copy(AType, 1, 8) = 'Channel<') and (AType[Length(AType)] = '>') then
  begin
    Inner := Trim(Copy(AType, 9, Length(AType) - 9));
    if Inner = '' then Inner := 'Int32';
    Result := 'DelSafeChan_' + MangleTypeTag(Inner);
  end
  else if IsTypedValueOption(AType, Inner) then
    Result := 'DelSafeOpt_' + MangleTypeTag(Inner)
  else if Pos('Option<', AType) = 1 then
  begin
    if IsValueOptionType(AType) then
      Result := 'DelSafeOption'
    else
    begin
      Inner := SafeUnwrapGeneric(AType, 'Option');
      Result := EmitTypeRef(Inner);
    end;
  end
  else if IsMapType(AType, Inner, Inner2) then
    Result := 'TDelSafeMap_' + MapTag(Inner, Inner2)
  else if IsSpanType(AType, Inner) then
    Result := 'DelSafeSpan_' + RegisterSpanType(AType)
  else if Pos('cfn(', AType) = 1 then
    Result := 'DelSafeCFn_' + RegisterCFnType(AType)
  else if Pos('fn(', AType) = 1 then
    Result := 'DelSafeFn_' + FnTypeTag(AType)
  else Result := 'T' + AType;
end;

function TDelSafeEmitterC.EmitExpr(Expr: TASTExpr): string;
var
  Lit: TASTLiteralExpr;
  Id: TASTIdentifierExpr;
  Acc: TASTMemberAccessExpr;
  Bin: TASTBinaryExpr;
  Un: TASTUnaryExpr;
  Call: TASTCallExpr;
  Idx: TASTIndexExpr;
  SetLit: TASTSetLiteralExpr;
  FuncDecl: TASTFunction;
  CalleeName: string;
  ArgsStr: string;
  ArgVal: string;
  I, J, BindCount, BIdx: Integer;
  OpStr, LType, RType, KeyT, ValT, TargetT, ValF, ErrF, ArgStr: string;
  TargetStr, RetT, RetValF, RetErrF, MTag, RetMTag, ErrValExpr, BName, BType, Tag: string;
  ArgType: string;
  TName: string;
  Rec: TASTRecordDecl;
  MExpr: TASTMatchExpr;
  CaseNode: TASTMatchCase;
  SavedOut, K: Integer;
  IsWild, OpTyped, RetTyped: Boolean;
  DeferStr, TmpName, CType, ExprStr, MatchedType, CondStr, BindStmt, BindVarType, SRet, SRes: string;
  Enm: TASTEnumDecl;
  VarN: TASTEnumVariant;
  TupLit: TASTTupleLiteralExpr;
  Lam: TASTLambdaExpr;
  FnTag: string;
begin
  if not Assigned(Expr) then Exit('');

  if Expr is TASTLiteralExpr then
  begin
    Lit := TASTLiteralExpr(Expr);
    case Lit.Kind of
      lkInt:    Result := NormalizeIntLit(Lit.Value);
      lkString: Result := EscapeCString(Lit.Value);
      lkChar:   Result := EscapeCChar(Lit.Value);
      lkBool:   Result := LowerCase(Lit.Value);
      lkNil:    Result := 'NULL';
    else
      Result := Lit.Value;
    end;
    Exit;
  end;

  if Expr is TASTIdentifierExpr then
  begin
    Id := TASTIdentifierExpr(Expr);
    for I := FGuardBindNames.Count - 1 downto 0 do
      if SameText(FGuardBindNames[I], Id.Name) then
        Exit('(' + FGuardBindExprs[I] + ')');
    if Assigned(FCurrentFunc) and SameText(Id.Name, 'result') then
      Result := 'result'
    else if Id.Name = '__ValueNone' then
    begin
      if (Id.ResolvedMonadType <> '') and IsTypedValueOption(Id.ResolvedMonadType, ValF) then
        Result := 'DelSafeNone_' + MangleTypeTag(ValF) + '()'
      else
        Result := '((DelSafeOption){ .is_some = false, .is_none = true, .num_val = 0, .str_val = "" })';
    end
    else if Id.Name = 'None' then
      Result := 'NULL'
    else if IsMutBorrowParam(Id.Name) then
      Result := '(*' + Id.Name + ')'
    else if Id.IsFnValueRef and (Id.ResolvedFnType <> '') then
    begin
      FuncDecl := FindFunction(Id.Name);
      if Assigned(FuncDecl) then
        CalleeName := CFuncName(FuncDecl)
      else
        CalleeName := Id.Name;
      if Pos('cfn(', Id.ResolvedFnType) = 1 then
      begin
        RegisterCFnType(Id.ResolvedFnType);
        Result := CalleeName;
      end
      else
      begin
        RegisterThunkFunc(Id.Name);
        Result := Format('((DelSafeFn_%s){ __delsafe_thunk_%s, NULL })', [RegisterFnType(Id.ResolvedFnType), CalleeName]);
      end;
    end
    else if FindEnumVariantUnqualified(Id.Name, Enm, VarN) then
    begin
      if Enm.HasPayload then
        Result := Enm.Name + '_' + VarN.Name + '()'
      else
        Result := Enm.Name + '_' + VarN.Name;
    end
    else
      Result := Id.Name;
    Exit;
  end;

  if Expr is TASTMemberAccessExpr then
  begin
    Acc := TASTMemberAccessExpr(Expr);
    if (Acc.Target is TASTIdentifierExpr) and IsModulePrefixName(TASTIdentifierExpr(Acc.Target).Name) then
    begin
      FuncDecl := FindFunction(Acc.Member);
      if Assigned(FuncDecl) then
        Exit(CFuncName(FuncDecl))
      else
        Exit(Acc.Member);
    end;
    TargetStr := EmitExpr(Acc.Target);
    TargetT := ResolveAliasType(GetExprTypeName(Acc.Target));
    if (Acc.Target is TASTIdentifierExpr) and IsEnumName(TASTIdentifierExpr(Acc.Target).Name) then
    begin
      Enm := FindEnumDecl(TASTIdentifierExpr(Acc.Target).Name);
      if Assigned(Enm) and Enm.HasPayload then
        Result := Enm.Name + '_' + Acc.Member + '()'
      else
        Result := TASTIdentifierExpr(Acc.Target).Name + '_' + Acc.Member;
    end
    else if (Acc.Target is TASTMemberAccessExpr) and IsEnumName(TargetStr) then
    begin
      Enm := FindEnumDecl(TargetStr);
      if Assigned(Enm) and Enm.HasPayload then
        Result := TargetStr + '_' + Acc.Member + '()'
      else
        Result := TargetStr + '_' + Acc.Member;
    end
    else if IsSpanType(TargetT, ValF) then
      Result := TargetStr + '.' + LowerCase(Acc.Member)
    else if IsTypedResult(TargetT, ValF, ErrF) then
      Result := TargetStr + '.' + Acc.Member
    else if Pos('Result', TargetT) = 1 then
    begin
      if Acc.Member = 'value' then
      begin
        SplitResultTypes(TargetT, ValF, ErrF);
        Result := EmitMonadFieldExtract(TargetStr, ValF, 'value', 'str_val');
      end
      else if Acc.Member = 'error' then
      begin
        SplitResultTypes(TargetT, ValF, ErrF);
        if ResolveAliasType(ErrF) = 'String' then
          Result := TargetStr + '.err_str'
        else
          Result := Format('((%s)(%s.error))', [EmitTypeRef(ErrF), TargetStr]);
      end
      else
        Result := TargetStr + '.' + Acc.Member;
    end
    else if IsTypedValueOption(TargetT, ValF) then
      Result := TargetStr + '.' + Acc.Member
    else if IsValueOptionType(TargetT) then
    begin
      if Acc.Member = 'is_some' then
        Result := TargetStr + '.is_some'
      else if Acc.Member = 'is_none' then
        Result := TargetStr + '.is_none'
      else if Acc.Member = 'value' then
      begin
        ValF := SafeUnwrapGeneric(TargetT, 'Option');
        Result := EmitMonadFieldExtract(TargetStr, ValF, 'num_val', 'str_val');
      end
      else
        Result := TargetStr + '.' + Acc.Member;
    end
    else if Acc.Member = 'is_some' then
      Result := '(' + TargetStr + ' != NULL)'
    else if Acc.Member = 'is_none' then
      Result := '(' + TargetStr + ' == NULL)'
    else if (Acc.Target is TASTIdentifierExpr) and IsMutBorrowParam(TASTIdentifierExpr(Acc.Target).Name) then
    begin
      if Acc.Member = 'value' then
        Result := '(*' + TASTIdentifierExpr(Acc.Target).Name + ')'
      else
        Result := TASTIdentifierExpr(Acc.Target).Name + '->' + Acc.Member;
    end
    else if IsPointerTarget(Acc.Target) then
    begin
      if Acc.Member = 'value' then
        Result := '(*' + TargetStr + ')'
      else
        Result := TargetStr + '->' + Acc.Member;
    end
    else
    begin
      if Acc.Member = 'value' then
        Result := TargetStr
      else
        Result := TargetStr + '.' + Acc.Member;
    end;
    Exit;
  end;

  if Expr is TASTBinaryExpr then
  begin
    Bin := TASTBinaryExpr(Expr);
    OpStr := Bin.Op;
    LType := '';
    RType := '';
    if (OpStr = '=') or (OpStr = '<>') or (OpStr = '<') or (OpStr = '<=') or
       (OpStr = '>') or (OpStr = '>=') or (OpStr = '+') then
    begin
      LType := ResolveAliasType(GetExprTypeName(Bin.Left));
      RType := ResolveAliasType(GetExprTypeName(Bin.Right));
      if (LType = 'String') or (RType = 'String') then
      begin
        TargetStr := EmitExpr(Bin.Left);
        if LType = 'Char' then
          TargetStr := 'DelSafeCharToStr(' + TargetStr + ')';
        ArgStr := EmitExpr(Bin.Right);
        if RType = 'Char' then
          ArgStr := 'DelSafeCharToStr(' + ArgStr + ')';
        if OpStr = '+' then
          Exit(Format('DelSafeStringConcat(%s, %s)', [TargetStr, ArgStr]))
        else if OpStr = '=' then
          Exit(Format('(strcmp(%s, %s) == 0)', [TargetStr, ArgStr]))
        else if OpStr = '<>' then
          Exit(Format('(strcmp(%s, %s) != 0)', [TargetStr, ArgStr]))
        else
          Exit(Format('(strcmp(%s, %s) %s 0)', [TargetStr, ArgStr, OpStr]));
      end;
    end;
    if OpStr = '=' then
      OpStr := '=='
    else if OpStr = '<>' then
      OpStr := '!='
    else if SameText(OpStr, 'shl') then OpStr := '<<'
    else if SameText(OpStr, 'shr') then OpStr := '>>'
    else if SameText(OpStr, 'xor') then
    begin
      LType := GetExprTypeName(Bin.Left);
      RType := GetExprTypeName(Bin.Right);
      if IsIntCType(LType) or IsIntCType(RType) then
        OpStr := '^'
      else
        OpStr := '!=';
    end
    else if (OpStr = '&') or (OpStr = '|') then
      Exit(Format('(%s %s %s)', [EmitExpr(Bin.Left), OpStr, EmitExpr(Bin.Right)]))
    else if SameText(OpStr, 'and') then
    begin
      LType := GetExprTypeName(Bin.Left);
      RType := GetExprTypeName(Bin.Right);
      if IsIntCType(LType) or IsIntCType(RType) then
        OpStr := '&'
      else
        OpStr := '&&';
    end
    else if SameText(OpStr, 'or') then
    begin
      LType := GetExprTypeName(Bin.Left);
      RType := GetExprTypeName(Bin.Right);
      if IsIntCType(LType) or IsIntCType(RType) then
        OpStr := '|'
      else
        OpStr := '||';
    end
    else if OpStr = 'mod' then OpStr := '%'
    else if OpStr = 'div' then OpStr := '/'
    else if OpStr = 'implies' then
      Exit(Format('(!(%s) || (%s))', [EmitExpr(Bin.Left), EmitExpr(Bin.Right)]))
    else if OpStr = 'in' then
      Exit(Format('(((%s) & (1U << (%s))) != 0)', [EmitExpr(Bin.Right), EmitExpr(Bin.Left)]));

    if (OpStr = '+') or (OpStr = '*') or (OpStr = '-') then
    begin
      if LType = '' then LType := GetExprTypeName(Bin.Left);
      if RType = '' then RType := GetExprTypeName(Bin.Right);
      if IsSetType(LType) or IsSetType(RType) then
      begin
        if OpStr = '+' then Exit(Format('((%s) | (%s))', [EmitExpr(Bin.Left), EmitExpr(Bin.Right)]))
        else if OpStr = '*' then Exit(Format('((%s) & (%s))', [EmitExpr(Bin.Left), EmitExpr(Bin.Right)]))
        else if OpStr = '-' then Exit(Format('((%s) & ~(%s))', [EmitExpr(Bin.Left), EmitExpr(Bin.Right)]));
      end;

      if FOverflowChecks and (not FInConstExpr) then
      begin
        TargetT := ResolveIntArithTag(LType, RType);
        if TargetT <> '' then
        begin
          if OpStr = '+' then ValF := 'Add'
          else if OpStr = '-' then ValF := 'Sub'
          else ValF := 'Mul';
          Exit(Format('DelSafeChk%s_%s(%s, %s)', [ValF, TargetT, EmitExpr(Bin.Left), EmitExpr(Bin.Right)]));
        end;
      end;
    end;

    Result := Format('(%s %s %s)', [EmitExpr(Bin.Left), OpStr, EmitExpr(Bin.Right)]);
    Exit;
  end;

  if Expr is TASTUnaryExpr then
  begin
    Un := TASTUnaryExpr(Expr);
    OpStr := Un.Op;
    if OpStr = '?' then
    begin
      TargetT := ResolveAliasType(GetExprTypeName(Un.Expr));
      TargetStr := Format('_at_%d_%d', [Un.Line, Un.Col]);
      DeferStr := '';
      if FActiveDefers.Count > 0 then
      begin
        SavedOut := FOutput.Count;
        EmitActiveDefers(0);
        for K := SavedOut to FOutput.Count - 1 do
          DeferStr := DeferStr + Trim(FOutput[K]) + ' ';
        while FOutput.Count > SavedOut do
          FOutput.Delete(FOutput.Count - 1);
      end;
      if FTryDepth > 0 then
        DeferStr := DeferStr + Format('g_delsafe_jmp_top -= %d; ', [FTryDepth]);
      RetT := '';
      if Assigned(FCurrentFunc) then RetT := ResolveAliasType(FCurrentFunc.ReturnType);
      if Pos('Result', TargetT) = 1 then
      begin
        SplitResultTypes(TargetT, ValF, ErrF);
        OpTyped := IsTypedResult(TargetT, ValF, ErrF);
        RetTyped := (RetT <> '') and IsTypedResult(RetT, RetValF, RetErrF);
        if not OpTyped and not RetTyped then
          Result := Format('({ DelSafeResult %s = %s; if (%s.is_err) { %sreturn %s; } %s; })',
            [TargetStr, EmitExpr(Un.Expr), TargetStr, DeferStr, TargetStr,
             EmitMonadFieldExtract(TargetStr, ValF, 'value', 'str_val')])
        else if OpTyped and RetTyped then
        begin
          MTag := MangleTypeTag(ValF) + '__' + MangleTypeTag(ErrF);
          RetMTag := MangleTypeTag(RetValF) + '__' + MangleTypeTag(RetErrF);
          if MTag = RetMTag then
            Result := Format('({ DelSafeRes_%s %s = %s; if (%s.is_err) { %sreturn %s; } %s.value; })',
              [MTag, TargetStr, EmitExpr(Un.Expr), TargetStr, DeferStr, TargetStr, TargetStr])
          else
            Result := Format('({ DelSafeRes_%s %s = %s; if (%s.is_err) { %sreturn DelSafeErr_%s(%s.error); } %s.value; })',
              [MTag, TargetStr, EmitExpr(Un.Expr), TargetStr, DeferStr, RetMTag, TargetStr, TargetStr]);
        end
        else if (not OpTyped) and RetTyped then
        begin
          RetMTag := MangleTypeTag(RetValF) + '__' + MangleTypeTag(RetErrF);
          if ResolveAliasType(ErrF) = 'String' then
            ErrValExpr := TargetStr + '.err_str'
          else
            ErrValExpr := Format('((%s)(%s.error))', [EmitTypeRef(ErrF), TargetStr]);
          Result := Format('({ DelSafeResult %s = %s; if (%s.is_err) { %sreturn DelSafeErr_%s(%s); } %s; })',
            [TargetStr, EmitExpr(Un.Expr), TargetStr, DeferStr, RetMTag, ErrValExpr,
             EmitMonadFieldExtract(TargetStr, ValF, 'value', 'str_val')]);
        end
        else
        begin
          MTag := MangleTypeTag(ValF) + '__' + MangleTypeTag(ErrF);
          if ResolveAliasType(ErrF) = 'String' then
            ErrValExpr := Format('((DelSafeResult){ .is_ok = false, .is_err = true, .err_str = %s.error })', [TargetStr])
          else
            ErrValExpr := Format('((DelSafeResult){ .is_ok = false, .is_err = true, .error = (int)(%s.error) })', [TargetStr]);
          Result := Format('({ DelSafeRes_%s %s = %s; if (%s.is_err) { %sreturn %s; } %s.value; })',
            [MTag, TargetStr, EmitExpr(Un.Expr), TargetStr, DeferStr, ErrValExpr, TargetStr]);
        end;
      end
      else if IsValueOptionType(TargetT) then
      begin
        OpTyped := IsTypedValueOption(TargetT, ValF);
        if not OpTyped then ValF := SafeUnwrapGeneric(TargetT, 'Option');
        RetTyped := (RetT <> '') and IsTypedValueOption(RetT, RetValF);
        if RetTyped then
          ErrValExpr := Format('DelSafeNone_%s()', [MangleTypeTag(RetValF)])
        else if (RetT = '') or IsValueOptionType(RetT) then
          ErrValExpr := '((DelSafeOption){ .is_some = false, .is_none = true, .num_val = 0, .str_val = "" })'
        else
          ErrValExpr := 'NULL';
        if OpTyped then
        begin
          MTag := MangleTypeTag(ValF);
          Result := Format('({ DelSafeOpt_%s %s = %s; if (%s.is_none) { %sreturn %s; } %s.value; })',
            [MTag, TargetStr, EmitExpr(Un.Expr), TargetStr, DeferStr, ErrValExpr, TargetStr]);
        end
        else
        begin
          if not RetTyped and IsValueOptionType(RetT) then ErrValExpr := TargetStr;
          Result := Format('({ DelSafeOption %s = %s; if (%s.is_none) { %sreturn %s; } %s; })',
            [TargetStr, EmitExpr(Un.Expr), TargetStr, DeferStr, ErrValExpr,
             EmitMonadFieldExtract(TargetStr, ValF, 'num_val', 'str_val')]);
        end;
      end
      else
      begin
        ValF := SafeUnwrapGeneric(TargetT, 'Option');
        RetTyped := (RetT <> '') and IsTypedValueOption(RetT, RetValF);
        if RetTyped then
          ErrValExpr := Format('DelSafeNone_%s()', [MangleTypeTag(RetValF)])
        else
          ErrValExpr := 'NULL';
        Result := Format('({ %s %s = %s; if (%s == NULL) { %sreturn %s; } %s; })',
          [EmitTypeRef(ValF), TargetStr, EmitExpr(Un.Expr), TargetStr, DeferStr, ErrValExpr, TargetStr]);
      end;
      Exit;
    end
    else if OpStr = '@' then
    begin
      if (Un.Expr is TASTIdentifierExpr) and Assigned(FindFunction(TASTIdentifierExpr(Un.Expr).Name)) then
      begin
        FuncDecl := FindFunction(TASTIdentifierExpr(Un.Expr).Name);
        if Pos('cfn(', ResolveAliasType(TASTIdentifierExpr(Un.Expr).ResolvedFnType)) = 1 then
        begin
          RegisterCFnType(ResolveAliasType(TASTIdentifierExpr(Un.Expr).ResolvedFnType));
          Result := '(&' + CFuncName(FuncDecl) + ')';
        end
        else
          Result := '((void*)&' + CFuncName(FuncDecl) + ')';
      end
      else
        Result := '(&(' + EmitExpr(Un.Expr) + '))';
      Exit;
    end
    else if OpStr = '^' then
    begin
      Result := '(*(' + EmitExpr(Un.Expr) + '))';
      Exit;
    end;
    if SameText(OpStr, 'not') then
    begin
      if IsIntCType(GetExprTypeName(Un.Expr)) then
        OpStr := '~'
      else
        OpStr := '!';
    end;
    Result := Format('(%s%s)', [OpStr, EmitExpr(Un.Expr)]);
    Exit;
  end;

  if Expr is TASTCastExpr then
  begin
    LType := ResolveAliasType(GetExprTypeName(TASTCastExpr(Expr).Expr));
    RType := ResolveAliasType(TASTCastExpr(Expr).TargetType);
    TargetStr := EmitExpr(TASTCastExpr(Expr).Expr);
    if ((Pos('^', RType) = 1) or (RType = 'Pointer') or (RType = 'CStr') or (Pos('cfn(', RType) = 1)) and IsIntCType(LType) then
      Result := Format('((%s)(uintptr_t)(%s))', [EmitTypeRef(RType), TargetStr])
    else if IsIntCType(RType) and ((Pos('^', LType) = 1) or (LType = 'Pointer') or (LType = 'CStr') or (Pos('cfn(', LType) = 1)) then
      Result := Format('((%s)(uintptr_t)(%s))', [EmitTypeRef(RType), TargetStr])
    else
      Result := Format('((%s)(%s))', [EmitTypeRef(RType), TargetStr]);
    Exit;
  end;

  if Expr is TASTAwaitExpr then
  begin
    TName := ResolveAliasType(GetExprTypeName(TASTAwaitExpr(Expr).Expr));
    if (Copy(TName, 1, 5) = 'Task<') and (TName[Length(TName)] = '>') then
      ValF := Trim(Copy(TName, 6, Length(TName) - 6))
    else
      ValF := TASTAwaitExpr(Expr).ResolvedInnerType;
    if ValF = '' then ValF := 'Void';
    MTag := RegisterTaskType('Task<' + ValF + '>');
    Result := Format('DelSafeAwaitTask_%s(%s)', [MTag, EmitExpr(TASTAwaitExpr(Expr).Expr)]);
    Exit;
  end;

  if Expr is TASTSpawnExpr then
  begin
    RegisterSpawn(TASTSpawnExpr(Expr));
    if TASTSpawnExpr(Expr).ResolvedTaskType <> '' then
      RegisterTaskType(TASTSpawnExpr(Expr).ResolvedTaskType);
    ArgsStr := '';
    for I := 0 to TASTSpawnExpr(Expr).CaptureNames.Count - 1 do
    begin
      if I > 0 then ArgsStr := ArgsStr + ', ';
      if (I < TASTSpawnExpr(Expr).CaptureExprs.Count) and Assigned(TASTSpawnExpr(Expr).CaptureExprs[I]) then
      begin
        if (I < TASTSpawnExpr(Expr).CaptureByRef.Count) and (TASTSpawnExpr(Expr).CaptureByRef[I] = '1') then
          ArgsStr := ArgsStr + '&(' + EmitExpr(TASTExpr(TASTSpawnExpr(Expr).CaptureExprs[I])) + ')'
        else
          ArgsStr := ArgsStr + EmitExpr(TASTExpr(TASTSpawnExpr(Expr).CaptureExprs[I]));
      end
      else if (I < TASTSpawnExpr(Expr).CaptureByRef.Count) and (TASTSpawnExpr(Expr).CaptureByRef[I] = '1') then
      begin
        if IsMutBorrowParam(TASTSpawnExpr(Expr).CaptureNames[I]) then
          ArgsStr := ArgsStr + TASTSpawnExpr(Expr).CaptureNames[I]
        else
          ArgsStr := ArgsStr + '&' + TASTSpawnExpr(Expr).CaptureNames[I];
      end
      else if IsMutBorrowParam(TASTSpawnExpr(Expr).CaptureNames[I]) then
        ArgsStr := ArgsStr + '(*' + TASTSpawnExpr(Expr).CaptureNames[I] + ')'
      else
        ArgsStr := ArgsStr + TASTSpawnExpr(Expr).CaptureNames[I];
    end;
    Result := Format('__delsafe_spawn_%d(%s)', [TASTSpawnExpr(Expr).SpawnId, ArgsStr]);
    Exit;
  end;

  if Expr is TASTIndexExpr then
  begin
    Idx := TASTIndexExpr(Expr);
    if Idx.Target is TASTSetLiteralExpr then
    begin
      ValF := ResolveAliasType(GetExprTypeName(Idx));
      if ValF = '' then ValF := 'Int32';
      ArgsStr := '';
      for I := 0 to TASTSetLiteralExpr(Idx.Target).Elements.Count - 1 do
      begin
        if I > 0 then ArgsStr := ArgsStr + ', ';
        ArgsStr := ArgsStr + EmitExpr(TASTExpr(TASTSetLiteralExpr(Idx.Target).Elements[I]));
      end;
      Result := Format('(((%s[]){ %s })[%s])', [EmitTypeRef(ValF), ArgsStr, EmitExpr(TASTExpr(Idx.Indices[0]))]);
      Exit;
    end;
    TargetT := ResolveAliasType(GetExprTypeName(Idx.Target));
    if IsSpanType(TargetT, ValF) then
    begin
      Tag := RegisterSpanType(TargetT);
      Result := Format('(*DelSafeSpanAt_%s(%s, (size_t)(%s), %s, %d))',
        [Tag, EmitExpr(Idx.Target), EmitExpr(TASTExpr(Idx.Indices[0])), EscapeCString(FModule.Name), Idx.Line]);
      Exit;
    end;
    if TargetT = 'String' then
    begin
      Result := Format('(%s)[%s]', [EmitExpr(Idx.Target), EmitExpr(TASTExpr(Idx.Indices[0]))]);
      Exit;
    end;
    if IsMapType(TargetT, KeyT, ValT) then
    begin
      if Idx.Target is TASTMapLiteralExpr then
        Result := Format('({ TDelSafeMap_%s _am_tmp = %s; DelSafeMapGet_%s(&_am_tmp, %s); })',
          [MapTag(KeyT, ValT), EmitExpr(Idx.Target), MapTag(KeyT, ValT), EmitExpr(TASTExpr(Idx.Indices[0]))])
      else
        Result := Format('DelSafeMapGet_%s(&(%s), %s)', [MapTag(KeyT, ValT), EmitExpr(Idx.Target), EmitExpr(TASTExpr(Idx.Indices[0]))]);
      Exit;
    end;
    TargetStr := EmitExpr(Idx.Target);
    ArgsStr := '';
    for I := 0 to Idx.Indices.Count - 1 do
      ArgsStr := ArgsStr + Format('[%s]', [EmitExpr(TASTExpr(Idx.Indices[I]))]);
    Result := Format('%s%s', [TargetStr, ArgsStr]);
    Exit;
  end;

  if Expr is TASTSetLiteralExpr then
  begin
    SetLit := TASTSetLiteralExpr(Expr);
    if SetLit.Elements.Count = 0 then
      Result := '0U'
    else
    begin
      Result := '';
      for I := 0 to SetLit.Elements.Count - 1 do
      begin
        if I > 0 then Result := Result + ' | ';
        Result := Result + Format('(1U << (%s))', [EmitExpr(TASTExpr(SetLit.Elements[I]))]);
      end;
      Result := '(' + Result + ')';
    end;
    Exit;
  end;

  if Expr is TASTMapLiteralExpr then
  begin
    TargetT := GetExprTypeName(Expr);
    if not IsMapType(TargetT, KeyT, ValT) then
      Exit('((void*)0)');
    ValF := MapTag(KeyT, ValT);
    TmpName := Format('_aml_%d_%d', [Expr.Line, Expr.Col]);
    SRes := Format('({ TDelSafeMap_%s %s; memset(&%s, 0, sizeof(%s)); ', [ValF, TmpName, TmpName, TmpName]);
    for I := 0 to TASTMapLiteralExpr(Expr).Keys.Count - 1 do
      SRes := SRes + Format('DelSafeMapSet_%s(&%s, %s, %s); ',
        [ValF, TmpName, EmitExpr(TASTExpr(TASTMapLiteralExpr(Expr).Keys[I])), EmitExpr(TASTExpr(TASTMapLiteralExpr(Expr).Values[I]))]);
    SRes := SRes + TmpName + '; })';
    Result := SRes;
    Exit;
  end;

  if Expr is TASTCallExpr then
  begin
    Call := TASTCallExpr(Expr);
    if Call.IsIndirectCall then
    begin
      if Assigned(Call.CalleeExpr) then
        TargetStr := EmitExpr(Call.CalleeExpr)
      else if IsMutBorrowParam(Call.Callee) then
        TargetStr := '(*' + Call.Callee + ')'
      else
        TargetStr := Call.Callee;
      ArgsStr := '';
      for I := 0 to Call.Args.Count - 1 do
      begin
        if I > 0 then ArgsStr := ArgsStr + ', ';
        ArgsStr := ArgsStr + EmitExpr(TASTCallArg(Call.Args[I]).Expr);
      end;
      if Pos('cfn(', Call.IndirectFnType) = 1 then
      begin
        RegisterCFnType(Call.IndirectFnType);
        if ArgsStr <> '' then
          Result := Format('(%s)(%s)', [TargetStr, ArgsStr])
        else
          Result := Format('(%s)()', [TargetStr]);
      end
      else
      begin
        FnTag := RegisterFnType(Call.IndirectFnType);
        if ArgsStr <> '' then
          Result := Format('DelSafeCallFn_%s(%s, %s)', [FnTag, TargetStr, ArgsStr])
        else
          Result := Format('DelSafeCallFn_%s(%s)', [FnTag, TargetStr]);
      end;
      Exit;
    end;

    FuncDecl := FindFunction(Call.Callee);
    if (not Assigned(FuncDecl)) or IsCPolymorphicStdIntrinsic(FuncDecl) then
    begin
    if (Call.Callee = 'PrintLn') or (Call.Callee = 'WriteLn') or (Call.Callee = 'Print') then
    begin
      if Call.Callee = 'Print' then ValF := '' else ValF := '\n';
      if Call.Args.Count = 1 then
      begin
        ArgType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
        if (ArgType = 'Int32') or (ArgType = 'Int16') or (ArgType = 'Int8') or (ArgType = 'UInt16') or (ArgType = 'UInt8') or
           (ArgType = 'CChar') or (ArgType = 'CShort') or (ArgType = 'CInt') then
          Result := 'printf("%d' + ValF + '", ' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')'
        else if (ArgType = 'Int64') or (ArgType = 'UInt64') or (ArgType = 'UInt32') or
                (ArgType = 'CUInt') or (ArgType = 'CLong') or (ArgType = 'CULong') or
                (ArgType = 'USize') or (ArgType = 'ISize') then
          Result := 'printf("%lld' + ValF + '", (long long)(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))'
        else if (ArgType = 'Float64') or (ArgType = 'Float32') then
          Result := 'printf("%f' + ValF + '", ' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')'
        else if (ArgType = 'Bool') then
          Result := 'printf("%s' + ValF + '", (' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ') ? "true" : "false")'
        else if (ArgType = 'Char') then
          Result := 'printf("%c' + ValF + '", ' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')'
        else
          Result := 'printf("%s' + ValF + '", ' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      end
      else
      begin
        ArgsStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
        if (ValF <> '') and (Length(ArgsStr) >= 2) and (ArgsStr[Length(ArgsStr)] = '"') then
          ArgsStr := Copy(ArgsStr, 1, Length(ArgsStr) - 1) + '\n"';
        for I := 1 to Call.Args.Count - 1 do
        begin
          ArgsStr := ArgsStr + ', ' + EmitExpr(TASTCallArg(Call.Args[I]).Expr);
        end;
        Result := 'printf(' + ArgsStr + ')';
      end;
      Exit;
    end;

    if Call.Callee = 'Ok' then
    begin
      ArgStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
      MTag := Call.ResolvedMonadType;
      if MTag = '' then MTag := GetExprTypeName(Call);
      if IsTypedResult(MTag, ValF, ErrF) then
      begin
        MTag := MangleTypeTag(ValF) + '__' + MangleTypeTag(ErrF);
        Result := Format('DelSafeOk_%s(%s)', [MTag, ArgStr]);
      end
      else
      begin
        ArgType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
        if ArgType = 'String' then
          Result := '((DelSafeResult){ .is_ok = true, .is_err = false, .str_val = ' + ArgStr + ' })'
        else
          Result := '((DelSafeResult){ .is_ok = true, .is_err = false, .value = (double)(' + ArgStr + ') })';
      end;
      Exit;
    end;

    if Call.Callee = 'Err' then
    begin
      ArgStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
      MTag := Call.ResolvedMonadType;
      if MTag = '' then MTag := GetExprTypeName(Call);
      if IsTypedResult(MTag, ValF, ErrF) then
      begin
        MTag := MangleTypeTag(ValF) + '__' + MangleTypeTag(ErrF);
        Result := Format('DelSafeErr_%s(%s)', [MTag, ArgStr]);
      end
      else
      begin
        ArgType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
        if ArgType = 'String' then
          Result := '((DelSafeResult){ .is_ok = false, .is_err = true, .err_str = ' + ArgStr + ' })'
        else
          Result := '((DelSafeResult){ .is_ok = false, .is_err = true, .error = (int)(' + ArgStr + ') })';
      end;
      Exit;
    end;

    if Call.Callee = 'Some' then
    begin
      if IsPointerTarget(TASTCallArg(Call.Args[0]).Expr) then
        Result := EmitExpr(TASTCallArg(Call.Args[0]).Expr)
      else
      begin
        MTag := Call.ResolvedMonadType;
        if MTag = '' then
          MTag := 'Option<' + ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr)) + '>';
        ArgStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
        if IsTypedValueOption(MTag, ValF) then
          Result := Format('DelSafeSome_%s(%s)', [MangleTypeTag(ValF), ArgStr])
        else
        begin
          ArgType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
          if ArgType = 'String' then
            Result := '((DelSafeOption){ .is_some = true, .is_none = false, .str_val = ' + ArgStr + ' })'
          else
            Result := '((DelSafeOption){ .is_some = true, .is_none = false, .num_val = (double)(' + ArgStr + ') })';
        end;
      end;
      Exit;
    end;

    if Call.Callee = 'Box' then
    begin
      CalleeName := GetExprTypeName(TASTCallArg(Call.Args[0]).Expr);
      if (CalleeName = '') and (TASTCallArg(Call.Args[0]).Expr is TASTCallExpr) then
        CalleeName := TASTCallExpr(TASTCallArg(Call.Args[0]).Expr).Callee;
      Result := 'DelSafeBox_T' + CalleeName + '(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = '__InterpToStr' then
    begin
      Result := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
      Exit;
    end;

    if Call.Callee = 'CharToStr' then
    begin
      Result := 'DelSafeCharToStr(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if SameText(Call.Callee, 'SetLength') then
    begin
      TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
      Result := Format('%s = (__typeof__(%s))DelSafeDynSetLength(%s, sizeof(*(%s)), (size_t)(%s))',
        [TargetStr, TargetStr, TargetStr, TargetStr, EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'Push') then
    begin
      TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
      if (not FFreestanding) and (Call.Args.Count >= 2) and
         (Pos('array of ', ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[1]).Expr))) = 1) then
        Result := Format('do { %s = (__typeof__(%s))DelSafeDynSetLength(%s, sizeof(*(%s)), DelSafeDynLen(%s) + 1); (%s)[DelSafeDynLen(%s) - 1] = ((__typeof__(*(%s)))DelSafeDynShare((void*)(%s))); } while (0)',
          [TargetStr, TargetStr, TargetStr, TargetStr, TargetStr, TargetStr, TargetStr, TargetStr, EmitExpr(TASTCallArg(Call.Args[1]).Expr)])
      else
        Result := Format('do { %s = (__typeof__(%s))DelSafeDynSetLength(%s, sizeof(*(%s)), DelSafeDynLen(%s) + 1); (%s)[DelSafeDynLen(%s) - 1] = %s; } while (0)',
          [TargetStr, TargetStr, TargetStr, TargetStr, TargetStr, TargetStr, TargetStr, EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'Pop') then
    begin
      TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
      Result := Format('({ __typeof__(*(%s)) _apop = (%s)[DelSafeDynLen(%s) - 1]; %s = (__typeof__(%s))DelSafeDynSetLength(%s, sizeof(*(%s)), DelSafeDynLen(%s) - 1); _apop; })',
        [TargetStr, TargetStr, TargetStr, TargetStr, TargetStr, TargetStr, TargetStr, TargetStr]);
      Exit;
    end;

    if SameText(Call.Callee, 'Clear') then
    begin
      TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
      if IsMapType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr), KeyT, ValT) then
        Result := Format('(%s).count = 0', [TargetStr])
      else
        Result := Format('%s = (__typeof__(%s))DelSafeDynSetLength(%s, sizeof(*(%s)), 0)',
          [TargetStr, TargetStr, TargetStr, TargetStr]);
      Exit;
    end;

    if SameText(Call.Callee, 'Inc') then
    begin
      if Call.Args.Count = 2 then
        Result := Format('(%s) += (%s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)])
      else
        Result := Format('(%s) += 1', [EmitExpr(TASTCallArg(Call.Args[0]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'Dec') then
    begin
      if Call.Args.Count = 2 then
        Result := Format('(%s) -= (%s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)])
      else
        Result := Format('(%s) -= 1', [EmitExpr(TASTCallArg(Call.Args[0]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'Ord') then
    begin
      Result := '((int32_t)(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))';
      Exit;
    end;

    if SameText(Call.Callee, 'Chr') then
    begin
      Result := '((char)(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))';
      Exit;
    end;

    if SameText(Call.Callee, 'SizeOf') then
    begin
      if (TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr) and IsTypeIdentifier(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name) then
        Result := EmitSizeOfTypeExpr(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name)
      else
      begin
        ArgType := GetExprTypeName(TASTCallArg(Call.Args[0]).Expr);
        if TryGetFixedArrayInfo(ArgType, ValF, J) then
          Result := Format('((int32_t)(%d * sizeof(%s)))', [J, EmitTypeRef(ValF)])
        else
          Result := '((int32_t)sizeof(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))';
      end;
      Exit;
    end;

    if SameText(Call.Callee, 'AlignOf') then
    begin
      if Call.GenericArgs.Count = 1 then
        TargetT := Call.GenericArgs[0]
      else
        TargetT := TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name;
      TargetStr := ResolveAliasType(TargetT);
      while (Pos('array[', LowerCase(TargetStr)) = 1) and (Pos('] of ', LowerCase(TargetStr)) > 0) do
        TargetStr := ResolveAliasType(Trim(Copy(TargetStr, Pos('] of ', LowerCase(TargetStr)) + 5, Length(TargetStr))));
      Result := Format('((size_t)__alignof__(%s))', [EmitTypeRef(TargetStr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'OffsetOf') then
    begin
      TargetT := ResolveAliasType(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
      ValF := TASTIdentifierExpr(TASTCallArg(Call.Args[1]).Expr).Name;
      if Assigned(FModule) then
        for I := 0 to FModule.Types.Count - 1 do
          if (FModule.Types[I] is TASTRecordDecl) and SameText(TASTRecordDecl(FModule.Types[I]).Name, TargetT) then
          begin
            Rec := TASTRecordDecl(FModule.Types[I]);
            for J := 0 to Rec.Fields.Count - 1 do
              if SameText(TASTRecordField(Rec.Fields[J]).Name, ValF) then
              begin
                ValF := TASTRecordField(Rec.Fields[J]).Name;
                Break;
              end;
            Break;
          end;
      Result := Format('((size_t)offsetof(%s, %s))', [EmitTypeRef(TargetT), ValF]);
      Exit;
    end;

    if SameText(Call.Callee, 'SpanFromPtr') and (Call.GenericArgs.Count = 1) then
    begin
      ValF := ResolveAliasType(Call.GenericArgs[0]);
      Tag := RegisterSpanType('Span<' + ValF + '>');
      Result := Format('((DelSafeSpan_%s){ (%s*)(%s), (size_t)(%s) })',
        [Tag, EmitTypeRef(ValF), EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if (SameText(Call.Callee, 'SpanFromArray') or SameText(Call.Callee, 'AsSpan') or SameText(Call.Callee, 'AsReadOnlySpan')) and (Call.Args.Count >= 1) then
    begin
      ArgType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
      if SameText(Call.Callee, 'AsReadOnlySpan') and IsSpanType(ArgType, ValF) then
      begin
        RegisterSpanType(ArgType);
        Exit(EmitExpr(TASTCallArg(Call.Args[0]).Expr));
      end;
      if SameText(Call.Callee, 'AsReadOnlySpan') and (ArgType = 'String') then
      begin
        Tag := RegisterSpanType('Span<UInt8>');
        TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
        Result := Format('((DelSafeSpan_%s){ (uint8_t*)(%s), strlen(%s) })', [Tag, TargetStr, TargetStr]);
        Exit;
      end;
      ValF := GetCollectionElemType(TASTCallArg(Call.Args[0]).Expr);
      Tag := RegisterSpanType('Span<' + ValF + '>');
      TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
      if IsDynamicArrayType(ArgType) then
        Result := Format('((DelSafeSpan_%s){ (%s), DelSafeDynLen(%s) })', [Tag, TargetStr, TargetStr])
      else if TryGetFixedArrayInfo(ArgType, ErrF, J) then
        Result := Format('((DelSafeSpan_%s){ &((%s)[0]), (size_t)%d })', [Tag, TargetStr, J])
      else
        Result := Format('((DelSafeSpan_%s){ &((%s)[0]), (size_t)(sizeof(%s) / sizeof((%s)[0])) })', [Tag, TargetStr, TargetStr, TargetStr]);
      Exit;
    end;

    if SameText(Call.Callee, 'AsBytes') and (Call.Args.Count = 1) and
       (ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr)) = 'String') then
    begin
      Tag := RegisterSpanType('Span<UInt8>');
      TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
      Result := Format('((DelSafeSpan_%s){ (uint8_t*)(%s), strlen(%s) })', [Tag, TargetStr, TargetStr]);
      Exit;
    end;

    if SameText(Call.Callee, 'SubSpan') and (Call.Args.Count = 3) then
    begin
      ArgType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
      Tag := RegisterSpanType(ArgType);
      Result := Format('DelSafeSubSpan_%s(%s, (int64_t)(%s), (int64_t)(%s), %s, %d)',
        [Tag, EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr),
         EmitExpr(TASTCallArg(Call.Args[2]).Expr), EscapeCString(FModule.Name), Call.Line]);
      Exit;
    end;

    if SameText(Call.Callee, 'BitMask') then
    begin
      Result := Format('DelSafeBitMask((uint32_t)(%s))', [EmitExpr(TASTCallArg(Call.Args[0]).Expr)]);
      Exit;
    end;
    if SameText(Call.Callee, 'BitTest') then
    begin
      Result := Format('DelSafeBitTest((uint64_t)(%s), (uint32_t)(%s))', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;
    if SameText(Call.Callee, 'BitSet') then
    begin
      Result := Format('DelSafeBitSet((uint64_t)(%s), (uint32_t)(%s))', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;
    if SameText(Call.Callee, 'BitClear') then
    begin
      Result := Format('DelSafeBitClear((uint64_t)(%s), (uint32_t)(%s))', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;
    if SameText(Call.Callee, 'BitExtract') then
    begin
      Result := Format('DelSafeBitExtract((uint64_t)(%s), (uint32_t)(%s), (uint32_t)(%s))',
        [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr), EmitExpr(TASTCallArg(Call.Args[2]).Expr)]);
      Exit;
    end;
    if SameText(Call.Callee, 'BitInsert') then
    begin
      Result := Format('DelSafeBitInsert((uint64_t)(%s), (uint32_t)(%s), (uint32_t)(%s), (uint64_t)(%s))',
        [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr),
         EmitExpr(TASTCallArg(Call.Args[2]).Expr), EmitExpr(TASTCallArg(Call.Args[3]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'PtrFromAddr') and (Call.GenericArgs.Count = 1) then
    begin
      Result := Format('((%s)(uintptr_t)(%s))', [EmitTypeRef('^' + Call.GenericArgs[0]), EmitExpr(TASTCallArg(Call.Args[0]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'AddrOf') then
    begin
      Result := Format('((uintptr_t)(%s))', [EmitExpr(TASTCallArg(Call.Args[0]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'VolatileRead') and (Call.GenericArgs.Count = 1) then
    begin
      Result := Format('(*(volatile %s*)(%s))', [EmitTypeRef(Call.GenericArgs[0]), EmitExpr(TASTCallArg(Call.Args[0]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'VolatileWrite') and (Call.GenericArgs.Count = 1) then
    begin
      Result := Format('((*(volatile %s*)(%s)) = (%s))', [EmitTypeRef(Call.GenericArgs[0]), EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'AtomicLoad') and (Call.GenericArgs.Count = 1) then
    begin
      Tag := AtomicTypeTag(Call.GenericArgs[0]);
      Result := Format('DelSafeAtomicLoad_%s((void*)(%s))', [Tag, EmitExpr(TASTCallArg(Call.Args[0]).Expr)]);
      if (Tag = 'Ptr') and (ResolveAliasType(Trim(Call.GenericArgs[0])) <> 'Pointer') then
        Result := Format('((%s)%s)', [EmitTypeRef(Call.GenericArgs[0]), Result]);
      Exit;
    end;

    if SameText(Call.Callee, 'AtomicStore') and (Call.GenericArgs.Count = 1) then
    begin
      Tag := AtomicTypeTag(Call.GenericArgs[0]);
      if Tag = 'Ptr' then
        Result := Format('DelSafeAtomicStore_Ptr((void*)(%s), (void*)(%s))',
          [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)])
      else
        Result := Format('DelSafeAtomicStore_%s((void*)(%s), (%s)(%s))',
          [Tag, EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitTypeRef(Call.GenericArgs[0]), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'AtomicExchange') and (Call.GenericArgs.Count = 1) then
    begin
      Tag := AtomicTypeTag(Call.GenericArgs[0]);
      if Tag = 'Ptr' then
      begin
        Result := Format('DelSafeAtomicExchange_Ptr((void*)(%s), (void*)(%s))',
          [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
        if ResolveAliasType(Trim(Call.GenericArgs[0])) <> 'Pointer' then
          Result := Format('((%s)%s)', [EmitTypeRef(Call.GenericArgs[0]), Result]);
      end
      else
        Result := Format('DelSafeAtomicExchange_%s((void*)(%s), (%s)(%s))',
          [Tag, EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitTypeRef(Call.GenericArgs[0]), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if (SameText(Call.Callee, 'AtomicFetchAdd') or SameText(Call.Callee, 'AtomicFetchSub')) and (Call.GenericArgs.Count = 1) then
    begin
      Tag := AtomicTypeTag(Call.GenericArgs[0]);
      if SameText(Call.Callee, 'AtomicFetchAdd') then TName := 'DelSafeAtomicFetchAdd_'
      else TName := 'DelSafeAtomicFetchSub_';
      Result := Format('%s%s((void*)(%s), (%s)(%s))',
        [TName, Tag, EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitTypeRef(Call.GenericArgs[0]), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'AtomicCompareExchange') and (Call.GenericArgs.Count = 1) then
    begin
      Tag := AtomicTypeTag(Call.GenericArgs[0]);
      if Tag = 'Ptr' then
        Result := Format('DelSafeAtomicCas_Ptr((void*)(%s), (void*)(%s), (void*)(%s))',
          [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr), EmitExpr(TASTCallArg(Call.Args[2]).Expr)])
      else
        Result := Format('DelSafeAtomicCas_%s((void*)(%s), (%s)(%s), (%s)(%s))',
          [Tag, EmitExpr(TASTCallArg(Call.Args[0]).Expr),
           EmitTypeRef(Call.GenericArgs[0]), EmitExpr(TASTCallArg(Call.Args[1]).Expr),
           EmitTypeRef(Call.GenericArgs[0]), EmitExpr(TASTCallArg(Call.Args[2]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'MemoryFence') then Exit('DelSafeMemoryFence()');
    if SameText(Call.Callee, 'ReadFence') then Exit('DelSafeReadFence()');
    if SameText(Call.Callee, 'WriteFence') then Exit('DelSafeWriteFence()');
    if SameText(Call.Callee, 'CompilerFence') then Exit('DelSafeCompilerFence()');
    if SameText(Call.Callee, 'CpuRelax') then Exit('DelSafeCpuRelax()');
    if SameText(Call.Callee, 'CStrToString') then
      Exit(Format('DelSafeCStrToString((const char*)(%s))', [EmitExpr(TASTCallArg(Call.Args[0]).Expr)]));
    if SameText(Call.Callee, 'StringAsCStr') then
      Exit(Format('DelSafeStringAsCStr(%s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr)]));

    if (Call.Args.Count = 1) and IsTypeIdentifier(Call.Callee) and not IsEnumName(Call.Callee) and not IsRecordName(Call.Callee) then
    begin
      Result := Format('((%s)(%s))', [EmitTypeRef(Call.Callee), EmitExpr(TASTCallArg(Call.Args[0]).Expr)]);
      Exit;
    end;

    if Call.Callee = '__JsonGetStr' then
    begin
      Result := 'DelSafeJsonGetStr(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = '__JsonGetInt' then
    begin
      Result := 'DelSafeJsonGetInt(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = '__JsonGetFloat' then
    begin
      Result := 'DelSafeJsonGetFloat(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = '__JsonGetBool' then
    begin
      Result := 'DelSafeJsonGetBool(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = '__JsonGetChar' then
    begin
      Result := 'DelSafeJsonGetChar(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = '__JsonHasValue' then
    begin
      Result := 'DelSafeJsonHasValue(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = '__JsonGetObj' then
    begin
      Result := 'DelSafeJsonGetObj(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if SameText(Call.Callee, 'Length') or SameText(Call.Callee, 'Count') then
    begin
      ArgType := GetExprTypeName(TASTCallArg(Call.Args[0]).Expr);
      TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
      if IsMapType(ArgType, KeyT, ValT) then
        Result := Format('(%s).count', [TargetStr])
      else if IsSpanType(ArgType, ValF) then
        Result := Format('((int32_t)(%s).len)', [TargetStr])
      else if IsDynamicArrayType(ArgType) then
        Result := '(int32_t)DelSafeDynLen(' + TargetStr + ')'
      else if TryGetFixedArrayInfo(ArgType, ValF, J) then
        Result := Format('((int32_t)%d)', [J])
      else if (ArgType = 'String') or (ArgType = '') then
        Result := '(int32_t)strlen(' + TargetStr + ')'
      else
        Result := Format('(int32_t)(sizeof(%s) / sizeof((%s)[0]))', [TargetStr, TargetStr]);
      Exit;
    end;

    if SameText(Call.Callee, 'Default') then
    begin
      TargetStr := Trim(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
      TargetT := ResolveAliasType(TargetStr);
      if TargetT = 'String' then
        Result := '((const char*)"")'
      else if TargetT = 'Bool' then
        Result := 'false'
      else if (TargetT = 'Pointer') or (Pos('^', TargetT) = 1) or IsDynamicArrayType(TargetT) then
        Result := Format('((%s)NULL)', [EmitTypeRef(TargetStr)])
      else if (Pos('Result', TargetT) = 1) or (Pos('Option', TargetT) = 1) or IsFixedArrayType(TargetT) or IsSpanType(TargetT, ValF) then
        Result := Format('((%s){0})', [EmitTypeRef(TargetStr)])
      else if (TargetT = 'Int8') or (TargetT = 'Int16') or (TargetT = 'Int32') or (TargetT = 'Int64') or
              (TargetT = 'UInt8') or (TargetT = 'UInt16') or (TargetT = 'UInt32') or (TargetT = 'UInt64') or
              (TargetT = 'Float32') or (TargetT = 'Float64') or (TargetT = 'Char') then
        Result := Format('((%s)0)', [EmitTypeRef(TargetStr)])
      else
      begin
        Rec := nil;
        if Assigned(FModule) then
          for I := 0 to FModule.Types.Count - 1 do
            if (FModule.Types[I] is TASTRecordDecl) and SameText(TASTRecordDecl(FModule.Types[I]).Name, TargetT) then
            begin
              Rec := TASTRecordDecl(FModule.Types[I]);
              Break;
            end;
        if Assigned(Rec) then
        begin
          if Rec.IsUnion then
            Exit(Format('((%s){0})', [EmitTypeRef(TargetStr)]));
          ArgsStr := '';
          for J := 0 to Rec.Fields.Count - 1 do
            if ResolveAliasType(TASTRecordField(Rec.Fields[J]).TypeName) = 'String' then
            begin
              if ArgsStr <> '' then ArgsStr := ArgsStr + ', ';
              ArgsStr := ArgsStr + Format('.%s = ""', [TASTRecordField(Rec.Fields[J]).Name]);
            end;
          if ArgsStr <> '' then
            Result := Format('((%s){ %s })', [EmitTypeRef(TargetStr), ArgsStr])
          else
            Result := Format('((%s){0})', [EmitTypeRef(TargetStr)]);
        end
        else
          Result := Format('((%s)0)', [EmitTypeRef(TargetStr)]);
      end;
      Exit;
    end;

    if SameText(Call.Callee, 'Contains') then
    begin
      TargetT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
      if TargetT = 'String' then
        Result := Format('DelSafeStrContains(%s, %s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)])
      else
      begin
        IsMapType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr), KeyT, ValT);
        Result := Format('DelSafeMapContains_%s(&(%s), %s)', [MapTag(KeyT, ValT), EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      end;
      Exit;
    end;

    if SameText(Call.Callee, 'Trim') then
    begin
      Result := Format('DelSafeStrTrim(%s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'UpperCase') then
    begin
      Result := Format('DelSafeUpperCase(%s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'LowerCase') then
    begin
      Result := Format('DelSafeLowerCase(%s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'StartsWith') then
    begin
      Result := Format('DelSafeStartsWith(%s, %s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'EndsWith') then
    begin
      Result := Format('DelSafeEndsWith(%s, %s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'IndexOf') then
    begin
      Result := Format('DelSafeStrIndexOf(%s, %s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'Replace') then
    begin
      Result := Format('DelSafeStrReplace(%s, %s, %s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr), EmitExpr(TASTCallArg(Call.Args[2]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'Split') then
    begin
      Result := Format('DelSafeStrSplit(%s, %s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'Join') then
    begin
      Result := Format('DelSafeStrJoin(%s, %s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'PadLeft') or SameText(Call.Callee, 'PadRight') then
    begin
      if Call.Args.Count = 2 then
        TargetStr := '" "'
      else
      begin
        TargetT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[2]).Expr));
        if TargetT = 'Char' then
          TargetStr := 'DelSafeCharToStr(' + EmitExpr(TASTCallArg(Call.Args[2]).Expr) + ')'
        else
          TargetStr := EmitExpr(TASTCallArg(Call.Args[2]).Expr);
      end;
      if SameText(Call.Callee, 'PadLeft') then
        Result := Format('DelSafePadLeft(%s, %s, %s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr), TargetStr])
      else
        Result := Format('DelSafePadRight(%s, %s, %s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr), TargetStr]);
      Exit;
    end;

    if SameText(Call.Callee, 'RepeatStr') then
    begin
      Result := Format('DelSafeRepeatStr(%s, %s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'Sqrt') then
    begin
      Result := 'sqrt((double)(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))';
      Exit;
    end;

    if SameText(Call.Callee, 'Floor') then
    begin
      Result := 'floor((double)(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))';
      Exit;
    end;

    if SameText(Call.Callee, 'Ceil') then
    begin
      Result := 'ceil((double)(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))';
      Exit;
    end;

    if SameText(Call.Callee, 'Round') then
    begin
      Result := 'round((double)(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))';
      Exit;
    end;

    if SameText(Call.Callee, 'Pow') then
    begin
      Result := Format('pow((double)(%s), (double)(%s))', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'Exp') then
    begin
      Result := 'exp((double)(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))';
      Exit;
    end;

    if SameText(Call.Callee, 'Log') then
    begin
      Result := 'log((double)(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))';
      Exit;
    end;

    if SameText(Call.Callee, 'Sin') then
    begin
      Result := 'sin((double)(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))';
      Exit;
    end;

    if SameText(Call.Callee, 'Cos') then
    begin
      Result := 'cos((double)(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))';
      Exit;
    end;

    if SameText(Call.Callee, 'Tan') then
    begin
      Result := 'tan((double)(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))';
      Exit;
    end;

    if SameText(Call.Callee, 'Atan2') then
    begin
      Result := Format('atan2((double)(%s), (double)(%s))', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'RandomInt') then
    begin
      Result := Format('DelSafeRandomInt(%s, %s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'RandomFloat') then
    begin
      Result := 'DelSafeRandomFloat()';
      Exit;
    end;

    if SameText(Call.Callee, 'Abs') then
    begin
      TargetT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
      if TargetT = '' then TargetT := 'Int32';
      ValF := EmitTypeRef(TargetT);
      if Pos('UInt', TargetT) = 1 then
        Result := Format('((%s)(%s))', [ValF, EmitExpr(TASTCallArg(Call.Args[0]).Expr)])
      else
        Result := Format('({ %s _ax = (%s); _ax < 0 ? (%s)(-_ax) : _ax; })', [ValF, EmitExpr(TASTCallArg(Call.Args[0]).Expr), ValF]);
      Exit;
    end;

    if SameText(Call.Callee, 'Min') then
    begin
      TargetT := ResolveAliasType(GetExprTypeName(Call));
      if TargetT = '' then TargetT := 'Int32';
      ValF := EmitTypeRef(TargetT);
      Result := Format('({ %s _ma = (%s); %s _mb = (%s); _ma < _mb ? _ma : _mb; })',
        [ValF, EmitExpr(TASTCallArg(Call.Args[0]).Expr), ValF, EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'Max') then
    begin
      TargetT := ResolveAliasType(GetExprTypeName(Call));
      if TargetT = '' then TargetT := 'Int32';
      ValF := EmitTypeRef(TargetT);
      Result := Format('({ %s _ma = (%s); %s _mb = (%s); _ma > _mb ? _ma : _mb; })',
        [ValF, EmitExpr(TASTCallArg(Call.Args[0]).Expr), ValF, EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'Clamp') then
    begin
      TargetT := ResolveAliasType(GetExprTypeName(Call));
      if TargetT = '' then TargetT := 'Int32';
      ValF := EmitTypeRef(TargetT);
      Result := Format('({ %s _cx = (%s); %s _clo = (%s); %s _chi = (%s); _cx < _clo ? _clo : (_cx > _chi ? _chi : _cx); })',
        [ValF, EmitExpr(TASTCallArg(Call.Args[0]).Expr), ValF, EmitExpr(TASTCallArg(Call.Args[1]).Expr), ValF, EmitExpr(TASTCallArg(Call.Args[2]).Expr)]);
      Exit;
    end;

    if (SameText(Call.Callee, 'WrappingAdd') or SameText(Call.Callee, 'WrappingSub') or SameText(Call.Callee, 'WrappingMul')) and (Call.Args.Count = 2) then
    begin
      TargetT := ResolveIntArithTag(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr),
                                    GetExprTypeName(TASTCallArg(Call.Args[1]).Expr));
      if TargetT = '' then TargetT := 'Int32';
      if SameText(Call.Callee, 'WrappingAdd') then ValF := 'Add'
      else if SameText(Call.Callee, 'WrappingSub') then ValF := 'Sub'
      else ValF := 'Mul';
      Result := Format('DelSafeWrap%s_%s(%s, %s)', [ValF, TargetT,
        EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'Delete') then
    begin
      TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
      Result := Format('%s = (__typeof__(%s))DelSafeDynDelete(%s, sizeof(*(%s)), (int64_t)(%s))',
        [TargetStr, TargetStr, TargetStr, TargetStr, EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'Insert') then
    begin
      TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
      Result := Format('do { size_t _len = DelSafeDynLen(%s); int64_t _idx = (int64_t)(%s); __typeof__(*(%s)) _iv = (%s); if (_idx < 0) _idx = 0; if ((size_t)_idx > _len) _idx = (int64_t)_len; %s = (__typeof__(%s))DelSafeDynSetLength(%s, sizeof(*(%s)), _len + 1); for (size_t _k = _len; _k > (size_t)_idx; _k--) (%s)[_k] = (%s)[_k - 1]; (%s)[_idx] = _iv; } while (0)',
        [TargetStr, EmitExpr(TASTCallArg(Call.Args[1]).Expr), TargetStr, EmitExpr(TASTCallArg(Call.Args[2]).Expr),
         TargetStr, TargetStr, TargetStr, TargetStr, TargetStr, TargetStr, TargetStr]);
      Exit;
    end;

    if SameText(Call.Callee, 'Slice') then
    begin
      TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
      Result := Format('((__typeof__(%s))DelSafeDynSlice(%s, sizeof(*(%s)), (int64_t)(%s), (int64_t)(%s)))',
        [TargetStr, TargetStr, TargetStr, EmitExpr(TASTCallArg(Call.Args[1]).Expr), EmitExpr(TASTCallArg(Call.Args[2]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'Remove') then
    begin
      IsMapType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr), KeyT, ValT);
      Result := Format('DelSafeMapRemove_%s(&(%s), %s)', [MapTag(KeyT, ValT), EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'Free') or SameText(Call.Callee, 'Dispose') then
    begin
      TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
      TargetT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
      IsWild := (TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr) or
                (TASTCallArg(Call.Args[0]).Expr is TASTMemberAccessExpr);
      if IsDynamicArrayType(TargetT) then
      begin
        if IsWild then
          Result := Format('do { if (%s) { DelSafeDynFree(%s); %s = NULL; } } while (0)', [TargetStr, TargetStr, TargetStr])
        else
          Result := Format('DelSafeDynFree(%s)', [TargetStr]);
      end
      else if IsMapType(TargetT, KeyT, ValT) then
      begin
        if IsWild then
          Result := Format('do { if ((%s).entries) { free((%s).entries); (%s).entries = NULL; } (%s).count = 0; (%s).capacity = 0; } while (0)',
            [TargetStr, TargetStr, TargetStr, TargetStr, TargetStr])
        else
          Result := Format('free((%s).entries)', [TargetStr]);
      end
      else
      begin
        ArgsStr := '';
        if Pos('Box<', TargetT) = 1 then
        begin
          ValF := Trim(Copy(TargetT, 5, Length(TargetT) - 5));
          if FindDropFunc(ValF) <> nil then
          begin
            if (FindDropFunc(ValF).Params.Count > 0) and (TASTParam(FindDropFunc(ValF).Params[0]).Ownership = owMutBorrow) then
              ArgsStr := Format('%s(%s); ', [FindDropFunc(ValF).Name, TargetStr])
            else
              ArgsStr := Format('%s(*(%s)); ', [FindDropFunc(ValF).Name, TargetStr]);
          end;
        end;
        if IsWild then
          Result := Format('do { if (%s) { %sfree((void*)(%s)); %s = NULL; } } while (0)', [TargetStr, ArgsStr, TargetStr, TargetStr])
        else
          Result := Format('free((void*)(%s))', [TargetStr]);
      end;
      Exit;
    end;

    if Call.Callee = 'CharAt' then
    begin
      Result := 'DelSafeCharAt(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'ByteAt' then
    begin
      Result := 'DelSafeByteAt(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'CharFromByte' then
    begin
      Result := 'DelSafeCharFromByte(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'Substring' then
    begin
      Result := 'DelSafeSubstring(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[2]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'FileExists' then
    begin
      Result := 'DelSafeFileExists(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'ReadFile' then
    begin
      Result := 'DelSafeReadFile(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'WriteFile' then
    begin
      Result := 'DelSafeWriteFile(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'ReadFileBytes' then
    begin
      Result := 'DelSafeReadFileBytes(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'WriteFileBytes' then
    begin
      Result := 'DelSafeWriteFileBytes(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'OsRandomBytes' then
    begin
      Result := 'DelSafeOsRandomBytes(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'ExecProcess' then
    begin
      Result := 'DelSafeExecProcess(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[2]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'CreateDir' then
    begin
      Result := 'DelSafeCreateDir(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'RemoveDir' then
    begin
      Result := 'DelSafeRemoveDir(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'DeleteFile' then
    begin
      Result := 'DelSafeDeleteFile(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'DirExists' then
    begin
      Result := 'DelSafeDirExists(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'FileSize' then
    begin
      Result := 'DelSafeFileSize(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if SameText(Call.Callee, 'ListDir') then
    begin
      Result := 'DelSafeListDir(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if SameText(Call.Callee, 'CopyFile') then
    begin
      Result := Format('DelSafeCopyFile(%s, %s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'RenameFile') then
    begin
      Result := Format('DelSafeRenameFile(%s, %s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'ReadLn') then
    begin
      Result := 'DelSafeReadLn()';
      Exit;
    end;

    if SameText(Call.Callee, 'GetEnv') then
    begin
      Result := 'DelSafeGetEnv(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if SameText(Call.Callee, 'SetEnv') then
    begin
      Result := Format('DelSafeSetEnv(%s, %s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;

    if SameText(Call.Callee, 'HasEnv') then
    begin
      Result := 'DelSafeHasEnv(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if SameText(Call.Callee, 'UnsetEnv') then
    begin
      Result := 'DelSafeUnsetEnv(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if SameText(Call.Callee, 'GetCwd') then
    begin
      Result := 'DelSafeGetCwd()';
      Exit;
    end;

    if SameText(Call.Callee, 'SetCwd') then
    begin
      Result := 'DelSafeSetCwd(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if SameText(Call.Callee, 'GetTempDir') then
    begin
      Result := 'DelSafeGetTempDir()';
      Exit;
    end;

    if Call.Callee = 'GetNanoseconds' then
    begin
      Result := 'DelSafeGetNanoseconds()';
      Exit;
    end;

    if Call.Callee = 'GetUnixTimestampMs' then
    begin
      Result := 'DelSafeGetUnixTimestampMs()';
      Exit;
    end;

    if Call.Callee = 'GetLocalUtcOffsetSeconds' then
    begin
      Result := 'DelSafeGetLocalUtcOffsetSeconds()';
      Exit;
    end;

    if Call.Callee = 'SleepMs' then
    begin
      Result := 'DelSafeSleepMs(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'IntToStr' then
    begin
      Result := 'DelSafeIntToStr(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'FloatToStr' then
    begin
      Result := 'DelSafeFloatToStr(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'BoolToStr' then
    begin
      Result := 'DelSafeBoolToStr(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'StrToInt' then
    begin
      Result := 'DelSafeStrToInt(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if SameText(Call.Callee, 'StrToFloat') then
    begin
      Result := 'DelSafeStrToFloat(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if SameText(Call.Callee, 'TryStrToInt') then
    begin
      Result := 'DelSafeTryStrToInt(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if SameText(Call.Callee, 'TryStrToFloat') then
    begin
      Result := 'DelSafeTryStrToFloat(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'ParamCount' then
    begin
      Result := 'DelSafeParamCount()';
      Exit;
    end;

    if Call.Callee = 'ParamStr' then
    begin
      Result := 'DelSafeParamStr(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'Assert' then
    begin
      if FFreestanding then
      begin
        if Call.Args.Count >= 2 then
          Result := EmitFreestandingPanicCall(EmitExpr(TASTCallArg(Call.Args[1]).Expr), FModule.Name, Call.Line)
        else
          Result := EmitFreestandingPanicCall('"Assertion failed"', FModule.Name, Call.Line);
        Result := Format('do { if (!(%s)) { %s; } } while (0)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), Result]);
      end
      else
        Result := 'assert(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SocketCreate' then
    begin
      Result := 'DelSafeSocketCreate()';
      Exit;
    end;

    if Call.Callee = 'SocketListen' then
    begin
      Result := 'DelSafeSocketListen(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SocketAccept' then
    begin
      Result := 'DelSafeSocketAccept(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SocketConnect' then
    begin
      Result := 'DelSafeSocketConnect(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SocketSend' then
    begin
      Result := 'DelSafeSocketSend(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SocketRecv' then
    begin
      Result := 'DelSafeSocketRecv(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SocketClose' then
    begin
      Result := 'DelSafeSocketClose(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SocketSetTimeout' then
    begin
      Result := 'DelSafeSocketSetTimeout(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[2]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SocketPeerIP' then
    begin
      Result := 'DelSafeSocketPeerIP(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SocketSendHex' then
    begin
      Result := 'DelSafeSocketSendHex(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SocketRecvHex' then
    begin
      Result := 'DelSafeSocketRecvHex(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SocketSendFile' then
    begin
      Result := 'DelSafeSocketSendFile(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SocketSendBytes' then
    begin
      Result := 'DelSafeSocketSendBytes(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SocketRecvBytes' then
    begin
      Result := 'DelSafeSocketRecvBytes(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SocketSetNonBlocking' then
    begin
      Result := 'DelSafeSocketSetNonBlocking(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SocketPoll' then
    begin
      Result := 'DelSafeSocketPoll(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[2]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SocketPollMany' then
    begin
      Result := 'DelSafeSocketPollMany(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[2]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = 'SignalInstallShutdown' then
    begin
      Result := 'DelSafeSignalInstallShutdown()';
      Exit;
    end;

    if Call.Callee = 'SignalHasShutdown' then
    begin
      Result := 'DelSafeSignalHasShutdown()';
      Exit;
    end;

    if Call.Callee = 'SignalLastCode' then
    begin
      Result := 'DelSafeSignalLastCode()';
      Exit;
    end;

    if Call.Callee = 'SignalResetShutdown' then
    begin
      Result := 'DelSafeSignalResetShutdown()';
      Exit;
    end;

    if Call.Callee = 'SignalTriggerShutdown' then
    begin
      Result := 'DelSafeSignalTriggerShutdown(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if Call.Callee = '__SyncAtomicNew' then
    begin
      Result := 'DelSafeSyncAtomicNew(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;
    if Call.Callee = '__SyncAtomicLoad' then
    begin
      Result := 'DelSafeSyncAtomicLoad(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;
    if Call.Callee = '__SyncAtomicStore' then
    begin
      Result := 'DelSafeSyncAtomicStore(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;
    if Call.Callee = '__SyncAtomicAdd' then
    begin
      Result := 'DelSafeSyncAtomicAdd(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
      Exit;
    end;
    if Call.Callee = '__SyncAtomicCas' then
    begin
      Result := 'DelSafeSyncAtomicCas(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' +
                EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[2]).Expr) + ')';
      Exit;
    end;
    if Call.Callee = '__SyncAtomicFree' then
    begin
      Result := 'DelSafeSyncAtomicFree(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;
    if Call.Callee = '__SyncMutexNew' then
    begin
      Result := 'DelSafeSyncMutexNew()';
      Exit;
    end;
    if Call.Callee = '__SyncMutexLock' then
    begin
      Result := 'DelSafeSyncMutexLock(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;
    if Call.Callee = '__SyncMutexTryLock' then
    begin
      Result := 'DelSafeSyncMutexTryLock(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;
    if Call.Callee = '__SyncMutexUnlock' then
    begin
      Result := 'DelSafeSyncMutexUnlock(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;
    if Call.Callee = '__SyncMutexFree' then
    begin
      Result := 'DelSafeSyncMutexFree(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
      Exit;
    end;

    if SameText(Call.Callee, 'NewChannel') and (Call.GenericArgs.Count = 1) then
    begin
      MTag := RegisterChanType('Channel<' + Call.GenericArgs[0] + '>', nil, nil);
      Result := Format('DelSafeChanNew_%s(%s)', [MTag, EmitExpr(TASTCallArg(Call.Args[0]).Expr)]);
      Exit;
    end;
    if SameText(Call.Callee, 'Send') or SameText(Call.Callee, 'TrySend') then
    begin
      TargetT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
      MTag := RegisterChanType(TargetT, nil, nil);
      if SameText(Call.Callee, 'TrySend') then
        Result := Format('DelSafeChanTrySend_%s(%s, %s)', [MTag, EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)])
      else
        Result := Format('DelSafeChanSend_%s(%s, %s)', [MTag, EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
      Exit;
    end;
    if SameText(Call.Callee, 'Recv') or SameText(Call.Callee, 'TryRecv') or
       SameText(Call.Callee, 'CloseChannel') or SameText(Call.Callee, 'ChannelLen') or
       SameText(Call.Callee, 'IsChannelEmpty') or SameText(Call.Callee, 'IsChannelFull') or
       SameText(Call.Callee, 'IsChannelClosed') or SameText(Call.Callee, 'DestroyChannel') then
    begin
      TargetT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
      MTag := RegisterChanType(TargetT, nil, nil);
      TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
      if SameText(Call.Callee, 'Recv') then Result := Format('DelSafeChanRecv_%s(%s)', [MTag, TargetStr])
      else if SameText(Call.Callee, 'TryRecv') then Result := Format('DelSafeChanTryRecv_%s(%s)', [MTag, TargetStr])
      else if SameText(Call.Callee, 'CloseChannel') then Result := Format('DelSafeChanClose_%s(%s)', [MTag, TargetStr])
      else if SameText(Call.Callee, 'ChannelLen') then Result := Format('DelSafeChanLen_%s(%s)', [MTag, TargetStr])
      else if SameText(Call.Callee, 'IsChannelEmpty') then Result := Format('DelSafeChanIsEmpty_%s(%s)', [MTag, TargetStr])
      else if SameText(Call.Callee, 'IsChannelFull') then Result := Format('DelSafeChanIsFull_%s(%s)', [MTag, TargetStr])
      else if SameText(Call.Callee, 'IsChannelClosed') then Result := Format('DelSafeChanIsClosed_%s(%s)', [MTag, TargetStr])
      else Result := Format('DelSafeChanDestroy_%s(%s)', [MTag, TargetStr]);
      Exit;
    end;
    end;

    // Primitive or distinct typecast (e.g., Int32(x), UInt32(x), UserId(x))
    if (Call.Callee = 'Int8') or (Call.Callee = 'Int16') or (Call.Callee = 'Int32') or (Call.Callee = 'Int64') or
       (Call.Callee = 'UInt8') or (Call.Callee = 'UInt16') or (Call.Callee = 'UInt32') or (Call.Callee = 'UInt64') or
       (Call.Callee = 'Float32') or (Call.Callee = 'Float64') or (Call.Callee = 'Bool') then
    begin
      if Call.Args.Count = 1 then
      begin
        Result := '((' + EmitTypeRef(Call.Callee) + ')(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))';
        Exit;
      end;
    end;
    if (Call.Args.Count = 1) and Assigned(FModule) then
    begin
      for I := 0 to FModule.Types.Count - 1 do
        if (FModule.Types[I] is TASTTypeAliasDecl) and
           SameText(TASTTypeAliasDecl(FModule.Types[I]).Name, Call.Callee) then
        begin
          Result := '((' + EmitTypeRef(Call.Callee) + ')(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))';
          Exit;
        end;
    end;

    // Constructor or normal call
    FuncDecl := FindFunction(Call.Callee);
    if Assigned(FuncDecl) then
      CalleeName := CFuncName(FuncDecl)
    else
      CalleeName := Call.Callee;

    ArgsStr := '';
    for I := 0 to Call.Args.Count - 1 do
    begin
      if Assigned(FuncDecl) and (I < FuncDecl.Params.Count) then
      begin
        if TASTParam(FuncDecl.Params[I]).Ownership in [owMutBorrow, owOut] then
        begin
          if (TASTCallArg(Call.Args[I]).Expr is TASTIdentifierExpr) and
             IsMutBorrowParam(TASTIdentifierExpr(TASTCallArg(Call.Args[I]).Expr).Name) then
            ArgVal := TASTIdentifierExpr(TASTCallArg(Call.Args[I]).Expr).Name
          else
            ArgVal := '&' + EmitExpr(TASTCallArg(Call.Args[I]).Expr);
        end
        else
          ArgVal := EmitExpr(TASTCallArg(Call.Args[I]).Expr);
      end
      else
        ArgVal := EmitExpr(TASTCallArg(Call.Args[I]).Expr);
      ArgsStr := ArgsStr + ArgVal;
      if I < Call.Args.Count - 1 then
        ArgsStr := ArgsStr + ', ';
    end;
    if Pos('.', Call.Callee) > 0 then
    begin
      ValF := Copy(Call.Callee, 1, Pos('.', Call.Callee) - 1);
      if IsEnumName(ValF) then
        CalleeName := StringReplace(Call.Callee, '.', '_', [rfReplaceAll]);
    end;
    Result := CalleeName + '(' + ArgsStr + ')';
    Exit;
  end
  else if Expr is TASTIfExpr then
  begin
    Result := Format('((%s) ? (%s) : (%s))',
      [EmitExpr(TASTIfExpr(Expr).Condition), EmitExpr(TASTIfExpr(Expr).ThenExpr), EmitExpr(TASTIfExpr(Expr).ElseExpr)]);
    Exit;
  end
  else if Expr is TASTMatchExpr then
  begin
    MExpr := TASTMatchExpr(Expr);
    SRet := ResolveAliasType(GetExprTypeName(Expr));
    if SRet = '' then SRet := 'Int32';
    CType := EmitTypeRef(SRet);
    TmpName := Format('_am_%d_%d', [MExpr.Line, MExpr.Col]);
    MatchedType := ResolveAliasType(GetExprTypeName(MExpr.Expr));
    if MatchedType = '' then MatchedType := 'Int32';
    ExprStr := Format('_amv_%d_%d', [MExpr.Line, MExpr.Col]);
    SRes := Format('({ %s %s = %s; %s %s; memset(&%s, 0, sizeof(%s)); ',
      [EmitTypeRef(MatchedType), ExprStr, EmitExpr(MExpr.Expr), CType, TmpName, TmpName, TmpName]);
    for I := 0 to MExpr.Cases.Count - 1 do
    begin
      CaseNode := TASTMatchCase(MExpr.Cases[I]);
      BuildMatchCaseCond(CaseNode, ExprStr, MatchedType, CondStr, BindStmt, BindVarType, IsWild);
      if IsWild then
      begin
        if I > 0 then SRes := SRes + 'else { ' else SRes := SRes + '{ ';
      end
      else
      begin
        if CondStr = '' then CondStr := 'true';
        if I = 0 then SRes := SRes + 'if (' + CondStr + ') { '
        else SRes := SRes + 'else if (' + CondStr + ') { ';
      end;
      if BindStmt <> '' then SRes := SRes + BindStmt + ' ';
      BindCount := GetMatchArmBindingCount(CaseNode);
      PushMatchBindings(CaseNode, MatchedType);
      try
        SRes := SRes + TmpName + ' = ' + EmitExpr(CaseNode.ValueExpr) + '; } ';
      finally
        for BIdx := 0 to BindCount - 1 do
        begin
          GetMatchArmBindingInfo(CaseNode, BIdx, MatchedType, BName, BType);
          if (BName <> '') and (BName <> '_') then PopMatchBindings(1);
        end;
      end;
    end;
    SRes := SRes + TmpName + '; })';
    Result := SRes;
    Exit;
  end
  else if Expr is TASTTupleLiteralExpr then
  begin
    TupLit := TASTTupleLiteralExpr(Expr);
    ArgsStr := '';
    for I := 0 to TupLit.Elements.Count - 1 do
    begin
      if I > 0 then ArgsStr := ArgsStr + ', ';
      ArgsStr := ArgsStr + EmitExpr(TASTExpr(TupLit.Elements[I]));
    end;
    Result := Format('%s(%s)', [TupLit.ResolvedType, ArgsStr]);
    Exit;
  end
  else if Expr is TASTLambdaExpr then
  begin
    Lam := TASTLambdaExpr(Expr);
    RegisterLambda(Lam);
    FnTag := RegisterFnType(Lam.ResolvedFnType);
    if Lam.CaptureNames.Count = 0 then
      Result := Format('((DelSafeFn_%s){ __delsafe_lambda_%d, NULL })', [FnTag, Lam.LambdaId])
    else
    begin
      ArgsStr := '';
      for I := 0 to Lam.CaptureNames.Count - 1 do
      begin
        if I > 0 then ArgsStr := ArgsStr + ', ';
        if IsMutBorrowParam(Lam.CaptureNames[I]) then
          ArgsStr := ArgsStr + '(*' + Lam.CaptureNames[I] + ')'
        else
          ArgsStr := ArgsStr + Lam.CaptureNames[I];
      end;
      Result := Format('__delsafe_make_lambda_%d(%s)', [Lam.LambdaId, ArgsStr]);
    end;
    Exit;
  end;

  Result := '';
end;

procedure TDelSafeEmitterC.EmitActiveDefers(DownToIndex: Integer);
var
  I: Integer;
begin
  for I := FActiveDefers.Count - 1 downto DownToIndex do
    EmitStmt(TASTStmt(FActiveDefers[I]));
end;

function TDelSafeEmitterC.FindDropFunc(const ATypeName: string): TASTFunction;
begin
  Result := LowerFindDropFunc(FModule, ATypeName);
end;

function TDelSafeEmitterC.RaiiExprUsesVar(Expr: TASTExpr; const AVarName: string): Boolean;
begin
  Result := LowerRaiiExprUsesVar(Expr, AVarName);
end;

function TDelSafeEmitterC.IsNonBorrowArgCapture(Call: TASTCallExpr; ArgIdx: Integer): Boolean;
begin
  Result := LowerIsNonBorrowArgCapture(FModule, Call, ArgIdx);
end;

function TDelSafeEmitterC.IsVarEscapedInStmts(const AVarName: string; Stmts: TASTNodeList): Boolean;
begin
  Result := LowerIsVarEscapedInStmts(FModule, AVarName, Stmts);
end;

procedure TDelSafeEmitterC.RegisterRaiiVar(const AVarName, ATypeName: string; ScopeStmts: TASTNodeList);
var
  BaseT, KeyT, ValT: string;
begin
  BaseT := ResolveAliasType(ATypeName);
  if (FindDropFunc(BaseT) = nil) and (Pos('Box<', BaseT) <> 1) and
     (not IsDynamicArrayType(BaseT)) and (not IsMapType(BaseT, KeyT, ValT)) then
    Exit;
  if IsVarEscapedInStmts(AVarName, ScopeStmts) then
    Exit;
  FRaiiNames.Add(AVarName);
  FRaiiTypes.Add(BaseT);
end;

procedure TDelSafeEmitterC.EmitRaiiCleanupFor(const AVarName, ATypeName: string);
var
  BaseT, InnerT, KeyT, ValT, DropCall: string;
  DropFn: TASTFunction;
begin
  BaseT := ResolveAliasType(ATypeName);
  DropFn := FindDropFunc(BaseT);
  if Assigned(DropFn) then
  begin
    if (DropFn.Params.Count > 0) and (TASTParam(DropFn.Params[0]).Ownership = owMutBorrow) then
      Emit(Format('%s(&%s);', [DropFn.Name, AVarName]))
    else
      Emit(Format('%s(%s);', [DropFn.Name, AVarName]));
    Exit;
  end;
  if Pos('Box<', BaseT) = 1 then
  begin
    InnerT := Trim(Copy(BaseT, 5, Length(BaseT) - 5));
    DropFn := FindDropFunc(InnerT);
    DropCall := '';
    if Assigned(DropFn) then
    begin
      if (DropFn.Params.Count > 0) and (TASTParam(DropFn.Params[0]).Ownership = owMutBorrow) then
        DropCall := Format('%s(%s); ', [DropFn.Name, AVarName])
      else
        DropCall := Format('%s(*%s); ', [DropFn.Name, AVarName]);
    end;
    Emit(Format('if (%s) { %sfree((void*)%s); %s = NULL; }', [AVarName, DropCall, AVarName, AVarName]));
  end
  else if IsDynamicArrayType(BaseT) then
  begin
    Emit(Format('if (%s) { DelSafeDynFree(%s); %s = NULL; }', [AVarName, AVarName, AVarName]));
  end
  else if IsMapType(BaseT, KeyT, ValT) then
  begin
    Emit(Format('if (%s.entries) { free(%s.entries); %s.entries = NULL; %s.count = 0; %s.capacity = 0; }',
      [AVarName, AVarName, AVarName, AVarName, AVarName]));
  end;
end;

procedure TDelSafeEmitterC.EmitActiveRaii(DownToIndex: Integer);
var
  I: Integer;
begin
  for I := FRaiiNames.Count - 1 downto DownToIndex do
    EmitRaiiCleanupFor(FRaiiNames[I], FRaiiTypes[I]);
end;

procedure TDelSafeEmitterC.EmitStmtList(List: TASTNodeList; IsLoopBody: Boolean);
var
  I, SavedBase, OldLoopBase, SavedRaiiBase, OldLoopRaiiBase: Integer;
  OldScopeList: TASTNodeList;
begin
  SavedBase := FActiveDefers.Count;
  OldLoopBase := FLoopDeferBase;
  SavedRaiiBase := FRaiiNames.Count;
  OldLoopRaiiBase := FLoopRaiiBase;
  OldScopeList := FCurrentScopeList;
  FCurrentScopeList := List;
  if IsLoopBody then
  begin
    FLoopDeferBase := SavedBase;
    FLoopRaiiBase := SavedRaiiBase;
  end;
  try
    for I := 0 to List.Count - 1 do
      EmitStmt(TASTStmt(List[I]));
    if (List.Count = 0) or not (List[List.Count - 1] is TASTReturnStmt) then
    begin
      EmitActiveDefers(SavedBase);
      EmitActiveRaii(SavedRaiiBase);
    end;
  finally
    FCurrentScopeList := OldScopeList;
    FLoopDeferBase := OldLoopBase;
    FLoopRaiiBase := OldLoopRaiiBase;
    while FActiveDefers.Count > SavedBase do
      FActiveDefers.Delete(FActiveDefers.Count - 1);
    while FRaiiNames.Count > SavedRaiiBase do
    begin
      FRaiiNames.Delete(FRaiiNames.Count - 1);
      FRaiiTypes.Delete(FRaiiTypes.Count - 1);
    end;
  end;
end;

procedure TDelSafeEmitterC.BuildMatchCaseCond(CaseNode: TASTMatchCase; const ExprStr, MatchedType: string;
  out CondStr, BindStmt, BindVarType: string; out IsWildcardArm: Boolean);
var
  PatStr, ValF, ErrF, PatItem, LoStr, HiStr, LoExpr, HiExpr, ItemCond, BindExprStr, GuardStr: string;
  K, P2, BIdx, BCount, GuardAdded, PDot, J: Integer;
  Enm: TASTEnumDecl;
  VarN: TASTEnumVariant;
  VarName, BName, BType: string;

  function FormatMatchAtom(const S, MT: string): string;
  begin
    if (Length(S) >= 2) and (S[1] = '''') then
      Result := EscapeCChar(Copy(S, 2, Length(S) - 2))
    else if (S = 'true') or (S = 'false') then
      Result := S
    else if (S <> '') and ((S[1] in ['0'..'9', '$', '%']) or ((S[1] = '-') and (Length(S) > 1))) then
      Result := NormalizeIntLit(S)
    else if Pos('.', S) > 0 then
      Result := StringReplace(S, '.', '_', [rfReplaceAll])
    else if IsEnumName(MT) then
      Result := MT + '_' + S
    else
      Result := S;
  end;
begin
  PatStr := CaseNode.Pattern.Value;
  CondStr := '';
  BindStmt := '';
  BindVarType := MatchedType;
  BindExprStr := ExprStr;
  IsWildcardArm := (PatStr = '_') and (not Assigned(CaseNode.Guard));
  GuardAdded := 0;

  Enm := FindEnumDecl(MatchedType);

  if PatStr = '_' then
  begin
    if CaseNode.Pattern.IsLet and (CaseNode.Pattern.SubPattern <> '') and (CaseNode.Pattern.SubPattern <> '_') then
    begin
      BindStmt := Format('%s %s = %s;', [EmitTypeRef(MatchedType), CaseNode.Pattern.SubPattern, ExprStr]);
      FGuardBindNames.Add(CaseNode.Pattern.SubPattern);
      FGuardBindExprs.Add(ExprStr);
      Inc(GuardAdded);
    end;
  end
  else if Pos('Ok', PatStr) = 1 then
  begin
    CondStr := Format('%s.is_ok', [ExprStr]);
    if CaseNode.Pattern.IsLet and (CaseNode.Pattern.SubPattern <> '') and (CaseNode.Pattern.SubPattern <> '_') then
    begin
      SplitResultTypes(MatchedType, ValF, ErrF);
      BindVarType := ValF;
      if IsTypedResult(MatchedType, ValF, ErrF) then
        BindExprStr := ExprStr + '.value'
      else
        BindExprStr := EmitMonadFieldExtract(ExprStr, ValF, 'value', 'str_val');
      BindStmt := Format('%s %s = %s;', [EmitTypeRef(ValF), CaseNode.Pattern.SubPattern, BindExprStr]);
      FGuardBindNames.Add(CaseNode.Pattern.SubPattern);
      FGuardBindExprs.Add(BindExprStr);
      Inc(GuardAdded);
    end;
  end
  else if Pos('Err', PatStr) = 1 then
  begin
    if (CaseNode.Pattern.SubPattern <> '') and (CaseNode.Pattern.SubPattern <> '_') then
    begin
      SplitResultTypes(MatchedType, ValF, ErrF);
      if CaseNode.Pattern.IsLet then
      begin
        CondStr := Format('%s.is_err', [ExprStr]);
        BindVarType := ErrF;
        if IsTypedResult(MatchedType, ValF, ErrF) then
          BindExprStr := ExprStr + '.error'
        else if ResolveAliasType(ErrF) = 'String' then
          BindExprStr := ExprStr + '.err_str'
        else
          BindExprStr := Format('((%s)(%s.error))', [EmitTypeRef(ErrF), ExprStr]);
        BindStmt := Format('%s %s = %s;', [EmitTypeRef(ErrF), CaseNode.Pattern.SubPattern, BindExprStr]);
        FGuardBindNames.Add(CaseNode.Pattern.SubPattern);
        FGuardBindExprs.Add(BindExprStr);
        Inc(GuardAdded);
      end
      else if IsTypedResult(MatchedType, ValF, ErrF) then
      begin
        if (Length(CaseNode.Pattern.SubPattern) >= 2) and (CaseNode.Pattern.SubPattern[1] = '"') then
          CondStr := Format('%s.is_err && strcmp(%s.error, %s) == 0',
            [ExprStr, ExprStr, EscapeCString(Copy(CaseNode.Pattern.SubPattern, 2, Length(CaseNode.Pattern.SubPattern) - 2))])
        else
          CondStr := Format('%s.is_err && %s.error == %s',
            [ExprStr, ExprStr, StringReplace(CaseNode.Pattern.SubPattern, '.', '_', [rfReplaceAll])]);
      end
      else if (Length(CaseNode.Pattern.SubPattern) >= 2) and (CaseNode.Pattern.SubPattern[1] = '"') then
        CondStr := Format('%s.is_err && strcmp(%s.err_str, %s) == 0',
          [ExprStr, ExprStr, EscapeCString(Copy(CaseNode.Pattern.SubPattern, 2, Length(CaseNode.Pattern.SubPattern) - 2))])
      else
        CondStr := Format('%s.is_err && %s.error == %s',
          [ExprStr, ExprStr, StringReplace(CaseNode.Pattern.SubPattern, '.', '_', [rfReplaceAll])]);
    end
    else
      CondStr := Format('%s.is_err', [ExprStr]);
  end
  else if PatStr = 'Some' then
  begin
    if IsTypedValueOption(MatchedType, ValF) then
    begin
      CondStr := Format('%s.is_some', [ExprStr]);
      if CaseNode.Pattern.IsLet and (CaseNode.Pattern.SubPattern <> '') and (CaseNode.Pattern.SubPattern <> '_') then
      begin
        BindVarType := ValF;
        BindExprStr := ExprStr + '.value';
        BindStmt := Format('%s %s = %s;', [EmitTypeRef(ValF), CaseNode.Pattern.SubPattern, BindExprStr]);
        FGuardBindNames.Add(CaseNode.Pattern.SubPattern);
        FGuardBindExprs.Add(BindExprStr);
        Inc(GuardAdded);
      end;
    end
    else if IsValueOptionType(MatchedType) then
    begin
      CondStr := Format('%s.is_some', [ExprStr]);
      if CaseNode.Pattern.IsLet and (CaseNode.Pattern.SubPattern <> '') and (CaseNode.Pattern.SubPattern <> '_') then
      begin
        ValF := SafeUnwrapGeneric(MatchedType, 'Option');
        BindVarType := ValF;
        BindExprStr := EmitMonadFieldExtract(ExprStr, ValF, 'num_val', 'str_val');
        BindStmt := Format('%s %s = %s;', [EmitTypeRef(ValF), CaseNode.Pattern.SubPattern, BindExprStr]);
        FGuardBindNames.Add(CaseNode.Pattern.SubPattern);
        FGuardBindExprs.Add(BindExprStr);
        Inc(GuardAdded);
      end;
    end
    else
    begin
      CondStr := Format('%s != NULL', [ExprStr]);
      if CaseNode.Pattern.IsLet and (CaseNode.Pattern.SubPattern <> '') and (CaseNode.Pattern.SubPattern <> '_') then
      begin
        if Pos('Option<', MatchedType) = 1 then
        begin
          BindVarType := SafeUnwrapGeneric(MatchedType, 'Option');
          BindStmt := Format('%s %s = %s;', [EmitTypeRef(BindVarType), CaseNode.Pattern.SubPattern, ExprStr]);
        end
        else
          BindStmt := Format('void* %s = %s;', [CaseNode.Pattern.SubPattern, ExprStr]);
        FGuardBindNames.Add(CaseNode.Pattern.SubPattern);
        FGuardBindExprs.Add(ExprStr);
        Inc(GuardAdded);
      end;
    end;
  end
  else if (CaseNode.Pattern.Items.Count <= 1) and (PatStr = 'None') and (not Assigned(Enm)) then
  begin
    if IsValueOptionType(MatchedType) then
      CondStr := Format('%s.is_none', [ExprStr])
    else
      CondStr := Format('%s == NULL', [ExprStr]);
  end
  else if Assigned(Enm) and Enm.HasPayload then
  begin
    VarN := nil;
    for K := 0 to CaseNode.Pattern.Items.Count - 1 do
    begin
      PatItem := Trim(CaseNode.Pattern.Items[K]);
      PDot := Pos('.', PatItem);
      if PDot > 0 then VarName := Copy(PatItem, PDot + 1, Length(PatItem))
      else VarName := PatItem;
      for J := 0 to Enm.Variants.Count - 1 do
        if SameText(TASTEnumVariant(Enm.Variants[J]).Name, VarName) then
        begin
          VarN := TASTEnumVariant(Enm.Variants[J]);
          VarName := VarN.Name;
          Break;
        end;
      ItemCond := Format('%s.tag == %s_Tag_%s', [ExprStr, Enm.Name, VarName]);
      if K > 0 then CondStr := CondStr + ' || ';
      CondStr := CondStr + ItemCond;
    end;
    if CaseNode.Pattern.Items.Count > 1 then
      CondStr := '(' + CondStr + ')';

    BCount := GetMatchArmBindingCount(CaseNode);
    if Assigned(VarN) and (BCount > 0) then
    begin
      for BIdx := 0 to BCount - 1 do
      begin
        GetMatchArmBindingInfo(CaseNode, BIdx, MatchedType, BName, BType);
        if (BIdx < VarN.Fields.Count) then
        begin
          BindExprStr := Format('%s.data.%s.%s', [ExprStr, VarN.Name, TASTRecordField(VarN.Fields[BIdx]).Name]);
          if (BName <> '') and (BName <> '_') then
          begin
            BindStmt := BindStmt + Format('%s %s = %s; ', [EmitTypeRef(BType), BName, BindExprStr]);
            FGuardBindNames.Add(BName);
            FGuardBindExprs.Add(BindExprStr);
            Inc(GuardAdded);
          end;
        end;
      end;
    end;
  end
  else
  begin
    for K := 0 to CaseNode.Pattern.Items.Count - 1 do
    begin
      PatItem := Trim(CaseNode.Pattern.Items[K]);
      if (Pos('..', PatItem) > 0) and (Length(PatItem) > 0) and (PatItem[1] <> '"') then
      begin
        P2 := Pos('..', PatItem);
        LoStr := Trim(Copy(PatItem, 1, P2 - 1));
        HiStr := Trim(Copy(PatItem, P2 + 2, Length(PatItem)));
        LoExpr := FormatMatchAtom(LoStr, MatchedType);
        HiExpr := FormatMatchAtom(HiStr, MatchedType);
        ItemCond := Format('(%s >= %s && %s <= %s)', [ExprStr, LoExpr, ExprStr, HiExpr]);
      end
      else if (Length(PatItem) >= 2) and (PatItem[1] = '"') then
        ItemCond := Format('strcmp(%s, %s) == 0', [ExprStr, EscapeCString(Copy(PatItem, 2, Length(PatItem) - 2))])
      else
        ItemCond := Format('%s == %s', [ExprStr, FormatMatchAtom(PatItem, MatchedType)]);
      if K > 0 then CondStr := CondStr + ' || ';
      CondStr := CondStr + ItemCond;
    end;
    if CaseNode.Pattern.Items.Count > 1 then
      CondStr := '(' + CondStr + ')';
  end;

  if Assigned(CaseNode.Guard) then
  begin
    try
      GuardStr := EmitExpr(CaseNode.Guard);
    finally
      for BIdx := 1 to GuardAdded do
        if FGuardBindNames.Count > 0 then
        begin
          FGuardBindNames.Delete(FGuardBindNames.Count - 1);
          FGuardBindExprs.Delete(FGuardBindExprs.Count - 1);
        end;
    end;
    if CondStr = '' then
      CondStr := GuardStr
    else
      CondStr := Format('((%s) && (%s))', [CondStr, GuardStr]);
  end
  else
  begin
    for BIdx := 1 to GuardAdded do
      if FGuardBindNames.Count > 0 then
      begin
        FGuardBindNames.Delete(FGuardBindNames.Count - 1);
        FGuardBindExprs.Delete(FGuardBindExprs.Count - 1);
      end;
  end;
end;

procedure TDelSafeEmitterC.EmitLocalVarDecl(VarDecl: TASTVarDecl; InTryBody: TASTNodeList);
var
  VolQual, KeyT, ValT, ArrDecl: string;
begin
  if IsMapType(VarDecl.TypeName, KeyT, ValT) then
  begin
    Emit(Format('%s %s;', [EmitTypeRef(VarDecl.TypeName), VarDecl.Name]));
    Emit(Format('memset(&%s, 0, sizeof(%s));', [VarDecl.Name, VarDecl.Name]));
    if Assigned(VarDecl.InitialExpr) then
    begin
      if VarDecl.InitialExpr is TASTMapLiteralExpr then
        EmitMapLiteralAssign(VarDecl.Name, VarDecl.TypeName, TASTMapLiteralExpr(VarDecl.InitialExpr))
      else
        Emit(Format('%s = %s;', [VarDecl.Name, EmitExpr(VarDecl.InitialExpr)]));
    end;
  end
  else if Pos('array[', VarDecl.TypeName) = 1 then
  begin
    if FFreestanding then
    begin
      ArrDecl := Trim(FormatCArrayVar(VarDecl.TypeName, VarDecl.Name));
      if (ArrDecl <> '') and (ArrDecl[Length(ArrDecl)] = ';') then
        Delete(ArrDecl, Length(ArrDecl), 1);
      Emit(ArrDecl + ' = {0};');
    end
    else
    begin
      Emit(FormatCArrayVar(VarDecl.TypeName, VarDecl.Name));
      Emit(Format('memset(&%s, 0, sizeof(%s));', [VarDecl.Name, VarDecl.Name]));
    end;
    if Assigned(VarDecl.InitialExpr) and (not IsDefaultCallExpr(VarDecl.InitialExpr)) then
    begin
      if (VarDecl.InitialExpr is TASTSetLiteralExpr) and (not IsSetType(VarDecl.TypeName)) then
        EmitArrayLiteralAssign(VarDecl.Name, VarDecl.TypeName, TASTSetLiteralExpr(VarDecl.InitialExpr))
      else
        Emit(Format('%s = %s;', [VarDecl.Name, EmitExpr(VarDecl.InitialExpr)]));
    end;
  end
  else
  begin
    VolQual := '';
    if Assigned(InTryBody) and IsVarModifiedInTry(VarDecl.Name, InTryBody) then
      VolQual := 'volatile ';
    if (IsDynamicArrayType(VarDecl.TypeName) or (Pos('Box<', ResolveAliasType(VarDecl.TypeName)) = 1) or
        (Pos('^', VarDecl.TypeName) = 1) or (VarDecl.TypeName = 'Pointer')) and
       ((not Assigned(VarDecl.InitialExpr)) or (VarDecl.InitialExpr is TASTSetLiteralExpr)) then
      Emit(Format('%s %s%s = NULL;', [EmitTypeRef(VarDecl.TypeName), VolQual, VarDecl.Name]))
    else if (ResolveAliasType(VarDecl.TypeName) = 'String') and (not Assigned(VarDecl.InitialExpr)) then
      Emit(Format('%s %s%s = "";', [EmitTypeRef(VarDecl.TypeName), VolQual, VarDecl.Name]))
    else if (IsSpanType(ResolveAliasType(VarDecl.TypeName), ValT) or IsUnionType(VarDecl.TypeName)) and (not Assigned(VarDecl.InitialExpr)) then
      Emit(Format('%s %s%s = {0};', [EmitTypeRef(VarDecl.TypeName), VolQual, VarDecl.Name]))
    else
      Emit(Format('%s %s%s;', [EmitTypeRef(VarDecl.TypeName), VolQual, VarDecl.Name]));
    if Assigned(VarDecl.InitialExpr) then
    begin
      if VarDecl.InitialExpr is TASTMapLiteralExpr then
        EmitMapLiteralAssign(VarDecl.Name, VarDecl.TypeName, TASTMapLiteralExpr(VarDecl.InitialExpr))
      else if (VarDecl.InitialExpr is TASTSetLiteralExpr) and (not IsSetType(VarDecl.TypeName)) then
        EmitArrayLiteralAssign(VarDecl.Name, VarDecl.TypeName, TASTSetLiteralExpr(VarDecl.InitialExpr))
      else if IsDefaultCallExpr(VarDecl.InitialExpr) and IsFixedArrayType(VarDecl.TypeName) then
      begin
        if FFreestanding then
          Emit(Format('{ size_t _zi; for (_zi = 0; _zi < sizeof(%s); _zi++) ((uint8_t*)&%s)[_zi] = 0; }', [VarDecl.Name, VarDecl.Name]))
        else
          Emit(Format('memset(&%s, 0, sizeof(%s));', [VarDecl.Name, VarDecl.Name]));
      end
      else if (not FFreestanding) and (Pos('array of ', ResolveAliasType(VarDecl.TypeName)) = 1) and
              (not IsDefaultCallExpr(VarDecl.InitialExpr)) then
        Emit(Format('%s = ((%s)DelSafeDynShare((void*)(%s)));',
          [VarDecl.Name, EmitTypeRef(VarDecl.TypeName), EmitExpr(VarDecl.InitialExpr)]))
      else
        Emit(Format('%s = %s;', [VarDecl.Name, EmitExpr(VarDecl.InitialExpr)]));
    end;
  end;
end;

procedure TDelSafeEmitterC.EmitStmt(Stmt: TASTStmt);
var
  Assign: TASTAssignStmt;
  CallStmt: TASTCallStmt;
  IfStmt: TASTIfStmt;
  WhileStmt: TASTWhileStmt;
  ForStmt: TASTForStmt;
  RepeatStmt: TASTRepeatStmt;
  MatchStmt: TASTMatchStmt;
  CaseNode: TASTMatchCase;
  Ret: TASTReturnStmt;
  VD: TASTVarDecl;
  Lines: TStringList;
  LineStr: string;
  I, J, BIdx, BCount: Integer;
  TName, KeyT, ValT, ColStr, ColType, ElemT, LoopId, MatchedType, ExprStr, Prefix, CondStr, BindStmt, BindVarType, BName, BType, TargetT, SrcMod: string;
  IsWild: Boolean;
begin
  SrcMod := Stmt.SourceModule;
  if (SrcMod = '') and Assigned(FCurrentFunc) then
    SrcMod := FCurrentFunc.SourceModule;
  EmitLineDirective(Stmt.Line, SrcMod);
  if Stmt is TASTVarDeclStmt then
  begin
    for I := 0 to TASTVarDeclStmt(Stmt).Decls.Count - 1 do
    begin
      VD := TASTVarDecl(TASTVarDeclStmt(Stmt).Decls[I]);
      if Assigned(FCurrentFunc) then
        EmitLocalVarDecl(VD, FCurrentFunc.Body)
      else if Assigned(FProgramBlock) then
        EmitLocalVarDecl(VD, FProgramBlock.Body)
      else
        EmitLocalVarDecl(VD, nil);
      if not VD.SkipAutoDrop then
        RegisterRaiiVar(VD.Name, VD.TypeName, FCurrentScopeList);
    end;
  end
  else if Stmt is TASTAssignStmt then
  begin
    Assign := TASTAssignStmt(Stmt);
    if (Assign.Target is TASTIdentifierExpr) and (TASTIdentifierExpr(Assign.Target).Name = '_') then
    begin
      Emit(Format('(void)(%s);', [EmitExpr(Assign.Expr)]));
      Exit;
    end;
    TargetT := GetExprTypeName(Assign.Target);
    if Assign.Expr is TASTMapLiteralExpr then
      EmitMapLiteralAssign(EmitExpr(Assign.Target), TargetT, TASTMapLiteralExpr(Assign.Expr))
    else if (Assign.Expr is TASTSetLiteralExpr) and (not IsSetType(TargetT)) then
      EmitArrayLiteralAssign(EmitExpr(Assign.Target), TargetT, TASTSetLiteralExpr(Assign.Expr))
    else if IsDefaultCallExpr(Assign.Expr) and (Pos('array[', LowerCase(ResolveAliasType(TargetT))) = 1) then
    begin
      if FFreestanding then
        Emit(Format('{ size_t _zi; for (_zi = 0; _zi < sizeof(%s); _zi++) ((uint8_t*)&(%s))[_zi] = 0; }',
          [EmitExpr(Assign.Target), EmitExpr(Assign.Target)]))
      else
        Emit(Format('memset(&(%s), 0, sizeof(%s));', [EmitExpr(Assign.Target), EmitExpr(Assign.Target)]));
    end
    else if (Assign.Target is TASTIndexExpr) and IsMapType(GetExprTypeName(TASTIndexExpr(Assign.Target).Target), KeyT, ValT) then
      Emit(Format('DelSafeMapSet_%s(&(%s), %s, %s);', [
        MapTag(KeyT, ValT),
        EmitExpr(TASTIndexExpr(Assign.Target).Target),
        EmitExpr(TASTExpr(TASTIndexExpr(Assign.Target).Indices[0])),
        EmitExpr(Assign.Expr)]))
    else if (Assign.Target is TASTIdentifierExpr) and IsMutBorrowParam(TASTIdentifierExpr(Assign.Target).Name) then
    begin
      if (not FFreestanding) and (Pos('array of ', ResolveAliasType(TargetT)) = 1) and
         (not IsDefaultCallExpr(Assign.Expr)) and (not (Assign.Expr is TASTSetLiteralExpr)) then
        Emit(Format('*%s = ((%s)DelSafeDynShare((void*)(%s)));',
          [TASTIdentifierExpr(Assign.Target).Name, EmitTypeRef(TargetT), EmitExpr(Assign.Expr)]))
      else
        Emit(Format('*%s = %s;', [TASTIdentifierExpr(Assign.Target).Name, EmitExpr(Assign.Expr)]));
    end
    else if (not FFreestanding) and (Pos('array of ', ResolveAliasType(TargetT)) = 1) and
            (not IsDefaultCallExpr(Assign.Expr)) and (not (Assign.Expr is TASTSetLiteralExpr)) then
      Emit(Format('%s = ((%s)DelSafeDynShare((void*)(%s)));',
        [EmitExpr(Assign.Target), EmitTypeRef(TargetT), EmitExpr(Assign.Expr)]))
    else
      Emit(Format('%s = %s;', [EmitExpr(Assign.Target), EmitExpr(Assign.Expr)]));
  end
  else if Stmt is TASTCallStmt then
  begin
    CallStmt := TASTCallStmt(Stmt);
    Emit(EmitExpr(CallStmt.CallExpr) + ';');
  end
  else if Stmt is TASTExprStmt then
    Emit(EmitExpr(TASTExprStmt(Stmt).Expr) + ';')
  else if Stmt is TASTYieldStmt then
    Emit('DelSafeThreadYield();')
  else if Stmt is TASTIfStmt then
  begin
    IfStmt := TASTIfStmt(Stmt);
    Emit(Format('if (%s) {', [EmitExpr(IfStmt.Condition)]));
    IncIndent;
    EmitStmtList(IfStmt.ThenBranch);
    DecIndent;
    if IfStmt.ElseBranch.Count > 0 then
    begin
      Emit('} else {');
      IncIndent;
      EmitStmtList(IfStmt.ElseBranch);
      DecIndent;
    end;
    Emit('}');
  end
  else if Stmt is TASTWhileStmt then
  begin
    WhileStmt := TASTWhileStmt(Stmt);
    Emit(Format('while (%s) {', [EmitExpr(WhileStmt.Condition)]));
    IncIndent;
    EmitStmtList(WhileStmt.Body, True);
    DecIndent;
    Emit('}');
  end
  else if Stmt is TASTForStmt then
  begin
    ForStmt := TASTForStmt(Stmt);
    if Assigned(ForStmt.CollectionExpr) then
    begin
      Inc(FLoopCounter);
      LoopId := IntToStr(FLoopCounter);
      ColStr := EmitExpr(ForStmt.CollectionExpr);
      ColType := ResolveAliasType(GetExprTypeName(ForStmt.CollectionExpr));
      if IsMapType(ColType, KeyT, ValT) then
      begin
        Emit('{');
        IncIndent;
        Emit(Format('for (int32_t _delsafe_i_%s = 0; _delsafe_i_%s < (%s).count; _delsafe_i_%s++) {', [LoopId, LoopId, ColStr, LoopId]));
        IncIndent;
        Emit(Format('%s = (%s).entries[_delsafe_i_%s].key;', [ForStmt.VarName, ColStr, LoopId]));
        if ForStmt.ValVarName <> '' then
          Emit(Format('%s = (%s).entries[_delsafe_i_%s].val;', [ForStmt.ValVarName, ColStr, LoopId]));
        EmitStmtList(ForStmt.Body, True);
        DecIndent;
        Emit('}');
        DecIndent;
        Emit('}');
      end
      else if ColType = 'String' then
      begin
        Emit('{');
        IncIndent;
        Emit(Format('const char* _delsafe_col_%s = %s;', [LoopId, ColStr]));
        Emit(Format('size_t _delsafe_len_%s = _delsafe_col_%s ? strlen(_delsafe_col_%s) : 0;', [LoopId, LoopId, LoopId]));
        Emit(Format('for (size_t _delsafe_i_%s = 0; _delsafe_i_%s < _delsafe_len_%s; _delsafe_i_%s++) {', [LoopId, LoopId, LoopId, LoopId]));
        IncIndent;
        Emit(Format('%s = _delsafe_col_%s[_delsafe_i_%s];', [ForStmt.VarName, LoopId, LoopId]));
        EmitStmtList(ForStmt.Body, True);
        DecIndent;
        Emit('}');
        DecIndent;
        Emit('}');
      end
      else if IsSpanType(ColType, ElemT) then
      begin
        Emit('{');
        IncIndent;
        Emit(Format('%s _delsafe_sp_%s = %s;', [EmitTypeRef(ColType), LoopId, ColStr]));
        Emit(Format('for (size_t _delsafe_i_%s = 0; _delsafe_i_%s < _delsafe_sp_%s.len; _delsafe_i_%s++) {', [LoopId, LoopId, LoopId, LoopId]));
        IncIndent;
        Emit(Format('%s = _delsafe_sp_%s.ptr[_delsafe_i_%s];', [ForStmt.VarName, LoopId, LoopId]));
        EmitStmtList(ForStmt.Body, True);
        DecIndent;
        Emit('}');
        DecIndent;
        Emit('}');
      end
      else if IsDynamicArrayType(ColType) then
      begin
        ElemT := GetCollectionElemType(ForStmt.CollectionExpr);
        Emit('{');
        IncIndent;
        Emit(Format('%s* _delsafe_col_%s = %s;', [EmitTypeRef(ElemT), LoopId, ColStr]));
        Emit(Format('size_t _delsafe_len_%s = DelSafeDynLen(_delsafe_col_%s);', [LoopId, LoopId]));
        Emit(Format('for (size_t _delsafe_i_%s = 0; _delsafe_i_%s < _delsafe_len_%s; _delsafe_i_%s++) {', [LoopId, LoopId, LoopId, LoopId]));
        IncIndent;
        Emit(Format('%s = _delsafe_col_%s[_delsafe_i_%s];', [ForStmt.VarName, LoopId, LoopId]));
        EmitStmtList(ForStmt.Body, True);
        DecIndent;
        Emit('}');
        DecIndent;
        Emit('}');
      end
      else
      begin
        Emit(Format('for (size_t _delsafe_i_%s = 0; _delsafe_i_%s < (sizeof(%s) / sizeof((%s)[0])); _delsafe_i_%s++) {', [LoopId, LoopId, ColStr, ColStr, LoopId]));
        IncIndent;
        Emit(Format('%s = (%s)[_delsafe_i_%s];', [ForStmt.VarName, ColStr, LoopId]));
        EmitStmtList(ForStmt.Body, True);
        DecIndent;
        Emit('}');
      end;
    end
    else
    begin
      if ForStmt.IsDownTo then
        Emit(Format('for (%s = %s; %s >= %s; %s--) {', [ForStmt.VarName, EmitExpr(ForStmt.StartExpr), ForStmt.VarName, EmitExpr(ForStmt.EndExpr), ForStmt.VarName]))
      else
        Emit(Format('for (%s = %s; %s <= %s; %s++) {', [ForStmt.VarName, EmitExpr(ForStmt.StartExpr), ForStmt.VarName, EmitExpr(ForStmt.EndExpr), ForStmt.VarName]));
      IncIndent;
      EmitStmtList(ForStmt.Body, True);
      DecIndent;
      Emit('}');
    end;
  end
  else if Stmt is TASTRepeatStmt then
  begin
    RepeatStmt := TASTRepeatStmt(Stmt);
    Emit('do {');
    IncIndent;
    EmitStmtList(RepeatStmt.Body, True);
    DecIndent;
    Emit(Format('} while (!(%s));', [EmitExpr(RepeatStmt.Condition)]));
  end
  else if Stmt is TASTBreakStmt then
  begin
    if FActiveDefers.Count > FLoopDeferBase then
      EmitActiveDefers(FLoopDeferBase);
    if FRaiiNames.Count > FLoopRaiiBase then
      EmitActiveRaii(FLoopRaiiBase);
    Emit('break;');
  end
  else if Stmt is TASTContinueStmt then
  begin
    if FActiveDefers.Count > FLoopDeferBase then
      EmitActiveDefers(FLoopDeferBase);
    if FRaiiNames.Count > FLoopRaiiBase then
      EmitActiveRaii(FLoopRaiiBase);
    Emit('continue;');
  end
  else if Stmt is TASTDeferStmt then
  begin
    if Assigned(TASTDeferStmt(Stmt).Stmt) then
      FActiveDefers.Add(TASTDeferStmt(Stmt).Stmt);
  end
  else if Stmt is TASTTryStmt then
  begin
    Emit('g_delsafe_jmp_top++;');
    Emit('if (setjmp(g_delsafe_jmp_stack[g_delsafe_jmp_top - 1]) == 0) {');
    IncIndent;
    Inc(FTryDepth);
    EmitStmtList(TASTTryStmt(Stmt).TryBody);
    Dec(FTryDepth);
    Emit('g_delsafe_jmp_top--;');
    DecIndent;
    Emit('} else {');
    IncIndent;
    EmitStmtList(TASTTryStmt(Stmt).ExceptBody);
    DecIndent;
    Emit('}');
  end
  else if Stmt is TASTRaiseStmt then
  begin
    Emit(Format('DelSafeRaise(%s);', [EmitExpr(TASTRaiseStmt(Stmt).Expr)]));
  end
  else if Stmt is TASTUnsafeStmt then
  begin
    Emit('// unsafe block');
    Emit('{');
    IncIndent;
    EmitStmtList(TASTUnsafeStmt(Stmt).Body);
    DecIndent;
    Emit('}');
  end
  else if Stmt is TASTReturnStmt then
  begin
    Ret := TASTReturnStmt(Stmt);
    if (FActiveDefers.Count > 0) or (FRaiiNames.Count > 0) or (Assigned(FCurrentFunc) and (FCurrentFunc.Ensures.Count > 0)) then
    begin
      if Assigned(Ret.Expr) then
      begin
        if Assigned(FCurrentFunc) and FCurrentFunc.IsAsync then
        begin
          TName := EmitTypeRef('Task<' + FCurrentFunc.ReturnType + '>');
          Emit(Format('%s __ret_task; memset(&__ret_task, 0, sizeof(__ret_task)); __ret_task.is_completed = true; __ret_task.value = %s;',
            [TName, EmitExpr(Ret.Expr)]));
          if FActiveDefers.Count > 0 then
            EmitActiveDefers(0);
          if Assigned(FCurrentFunc) then
            for J := 0 to FCurrentFunc.Ensures.Count - 1 do
            begin
              EmitLineDirective(TASTExpr(FCurrentFunc.Ensures[J]).Line, FCurrentFunc.SourceModule);
              if FFreestanding then
                Emit(Format('if (!(%s)) { %s; }', [
                  EmitExpr(TASTExpr(FCurrentFunc.Ensures[J])),
                  EmitFreestandingPanicCall(EscapeCString('Post-condition (ensure) violation in ' + FCurrentFunc.Name), FModule.Name, TASTExpr(FCurrentFunc.Ensures[J]).Line)]))
              else
                Emit(Format('assert(%s);', [EmitExpr(TASTExpr(FCurrentFunc.Ensures[J]))]));
            end;
          if FRaiiNames.Count > 0 then
            EmitActiveRaii(0);
          if FTryDepth > 0 then
            Emit(Format('g_delsafe_jmp_top -= %d;', [FTryDepth]));
          Emit('return __ret_task;');
        end
        else
        begin
          Emit(Format('result = %s;', [EmitExpr(Ret.Expr)]));
          if FActiveDefers.Count > 0 then
            EmitActiveDefers(0);
          if Assigned(FCurrentFunc) then
            for J := 0 to FCurrentFunc.Ensures.Count - 1 do
            begin
              EmitLineDirective(TASTExpr(FCurrentFunc.Ensures[J]).Line, FCurrentFunc.SourceModule);
              if FFreestanding then
                Emit(Format('if (!(%s)) { %s; }', [
                  EmitExpr(TASTExpr(FCurrentFunc.Ensures[J])),
                  EmitFreestandingPanicCall(EscapeCString('Post-condition (ensure) violation in ' + FCurrentFunc.Name), FModule.Name, TASTExpr(FCurrentFunc.Ensures[J]).Line)]))
              else
                Emit(Format('assert(%s);', [EmitExpr(TASTExpr(FCurrentFunc.Ensures[J]))]));
            end;
          if FRaiiNames.Count > 0 then
            EmitActiveRaii(0);
          if FTryDepth > 0 then
            Emit(Format('g_delsafe_jmp_top -= %d;', [FTryDepth]));
          Emit('return result;');
        end;
      end
      else
      begin
        if FActiveDefers.Count > 0 then
          EmitActiveDefers(0);
        if Assigned(FCurrentFunc) then
          for J := 0 to FCurrentFunc.Ensures.Count - 1 do
          begin
            EmitLineDirective(TASTExpr(FCurrentFunc.Ensures[J]).Line, FCurrentFunc.SourceModule);
            if FFreestanding then
              Emit(Format('if (!(%s)) { %s; }', [
                EmitExpr(TASTExpr(FCurrentFunc.Ensures[J])),
                EmitFreestandingPanicCall(EscapeCString('Post-condition (ensure) violation in ' + FCurrentFunc.Name), FModule.Name, TASTExpr(FCurrentFunc.Ensures[J]).Line)]))
            else
              Emit(Format('assert(%s);', [EmitExpr(TASTExpr(FCurrentFunc.Ensures[J]))]));
          end;
        if FRaiiNames.Count > 0 then
          EmitActiveRaii(0);
        if FTryDepth > 0 then
          Emit(Format('g_delsafe_jmp_top -= %d;', [FTryDepth]));
        if Assigned(FCurrentFunc) and FCurrentFunc.IsAsync then
        begin
          TName := EmitTypeRef('Task<' + FCurrentFunc.ReturnType + '>');
          Emit(Format('%s __ret_task; memset(&__ret_task, 0, sizeof(__ret_task)); __ret_task.is_completed = true; return __ret_task;', [TName]));
        end
        else
          Emit('return;');
      end;
    end
    else
    begin
      if Assigned(Ret.Expr) then
      begin
        if Assigned(FCurrentFunc) and FCurrentFunc.IsAsync then
        begin
          TName := EmitTypeRef('Task<' + FCurrentFunc.ReturnType + '>');
          if FTryDepth > 0 then
            Emit(Format('do { %s __ret_task; memset(&__ret_task, 0, sizeof(__ret_task)); __ret_task.is_completed = true; __ret_task.value = %s; g_delsafe_jmp_top -= %d; return __ret_task; } while (0);',
              [TName, EmitExpr(Ret.Expr), FTryDepth]))
          else
            Emit(Format('do { %s __ret_task; memset(&__ret_task, 0, sizeof(__ret_task)); __ret_task.is_completed = true; __ret_task.value = %s; return __ret_task; } while (0);',
              [TName, EmitExpr(Ret.Expr)]));
        end
        else if FTryDepth > 0 then
        begin
          if Assigned(FCurrentFunc) and (FCurrentFunc.ReturnType <> '') and (not SameText(FCurrentFunc.ReturnType, 'Void')) then
            TName := EmitTypeRef(FCurrentFunc.ReturnType)
          else
            TName := '';
          if TName <> '' then
            Emit(Format('{ %s __delsafe_ret = %s; g_delsafe_jmp_top -= %d; return __delsafe_ret; }',
              [TName, EmitExpr(Ret.Expr), FTryDepth]))
          else
            Emit(Format('{ __typeof__(%s) __delsafe_ret = %s; g_delsafe_jmp_top -= %d; return __delsafe_ret; }',
              [EmitExpr(Ret.Expr), EmitExpr(Ret.Expr), FTryDepth]));
        end
        else
          Emit(Format('return %s;', [EmitExpr(Ret.Expr)]));
      end
      else if Assigned(FCurrentFunc) and FCurrentFunc.IsAsync then
      begin
        if FTryDepth > 0 then
          Emit(Format('g_delsafe_jmp_top -= %d;', [FTryDepth]));
        TName := EmitTypeRef('Task<' + FCurrentFunc.ReturnType + '>');
        Emit(Format('do { %s __ret_task; memset(&__ret_task, 0, sizeof(__ret_task)); __ret_task.is_completed = true; return __ret_task; } while (0);', [TName]));
      end
      else
      begin
        if FTryDepth > 0 then
          Emit(Format('g_delsafe_jmp_top -= %d;', [FTryDepth]));
        Emit('return;');
      end;
    end;
  end
  else if Stmt is TASTAsmStmt then
  begin
    if FFreestanding and (not (Assigned(FCurrentFunc) and FCurrentFunc.IsNaked)) then
      EmitFreestandingIntelAsm(TASTAsmStmt(Stmt))
    else
    begin
      Lines := TStringList.Create;
      try
        Lines.Text := TASTAsmStmt(Stmt).AsmCode;
        if not FFreestanding then
          Emit('#if defined(__x86_64__) || defined(__i386__)');
        Emit('__asm__ volatile (');
        IncIndent;
        if not FFreestanding then
          Emit('".intel_syntax noprefix\n\t"');
        for J := 0 to Lines.Count - 1 do
        begin
          LineStr := Trim(Lines[J]);
          if LineStr <> '' then
            Emit('"' + StringReplace(StringReplace(LineStr, '\', '\\', [rfReplaceAll]), '"', '\"', [rfReplaceAll]) + '\n\t"');
        end;
        if not FFreestanding then
          Emit('".att_syntax prefix"');
        DecIndent;
        Emit(');');
        if not FFreestanding then
        begin
          Emit('#else');
          Emit('__asm__ volatile (');
          IncIndent;
          for J := 0 to Lines.Count - 1 do
          begin
            LineStr := Trim(Lines[J]);
            if LineStr <> '' then
              Emit('"' + StringReplace(StringReplace(LineStr, '\', '\\', [rfReplaceAll]), '"', '\"', [rfReplaceAll]) + '\n\t"');
          end;
          DecIndent;
          Emit(');');
          Emit('#endif');
        end;
      finally
        Lines.Free;
      end;
    end;
  end
  else if Stmt is TASTMatchStmt then
  begin
    MatchStmt := TASTMatchStmt(Stmt);
    MatchedType := ResolveAliasType(GetExprTypeName(MatchStmt.Expr));
    if MatchedType = '' then MatchedType := 'Int32';
    ExprStr := Format('_amv_%d_%d', [MatchStmt.Line, MatchStmt.Col]);
    Emit('// Match generated by the DelSafe compiler');
    Emit(Format('{ %s %s = %s;', [EmitTypeRef(MatchedType), ExprStr, EmitExpr(MatchStmt.Expr)]));
    for I := 0 to MatchStmt.Cases.Count - 1 do
    begin
      CaseNode := TASTMatchCase(MatchStmt.Cases[I]);
      BuildMatchCaseCond(CaseNode, ExprStr, MatchedType, CondStr, BindStmt, BindVarType, IsWild);
      if IsWild then
      begin
        if I > 0 then
          Emit('} else {')
        else
          Emit('{');
      end
      else
      begin
        if I = 0 then Prefix := 'if (' else Prefix := '} else if (';
        if CondStr = '' then CondStr := 'true';
        Emit(Prefix + CondStr + ') {');
      end;
      IncIndent;
      if BindStmt <> '' then Emit(BindStmt);
      BCount := GetMatchArmBindingCount(CaseNode);
      PushMatchBindings(CaseNode, MatchedType);
      try
        for J := 0 to CaseNode.Body.Count - 1 do
          EmitStmt(TASTStmt(CaseNode.Body[J]));
      finally
        for BIdx := 0 to BCount - 1 do
        begin
          GetMatchArmBindingInfo(CaseNode, BIdx, MatchedType, BName, BType);
          if (BName <> '') and (BName <> '_') then PopMatchBindings(1);
        end;
      end;
      DecIndent;
    end;
    if MatchStmt.Cases.Count > 0 then
      Emit('}');
    Emit('}');
  end;
end;

procedure TDelSafeEmitterC.EmitRecordDecl(Rec: TASTRecordDecl);
var
  I: Integer;
  Field: TASTRecordField;
  CtorParams, CtorInit, RecAttr, Keyword: string;
  HasFixedArr: Boolean;
begin
  if Rec.IsUnion then Keyword := 'union' else Keyword := 'struct';
  if Rec.IsPacked and Rec.HasBitfields then
  begin
    RecAttr := BuildCAttributes(False, Rec.AlignBytes, '');
    if RecAttr <> '' then
      RecAttr := 'DELSAFE_BITPACKED ' + RecAttr
    else
      RecAttr := 'DELSAFE_BITPACKED';
  end
  else
    RecAttr := BuildCAttributes(Rec.IsPacked, Rec.AlignBytes, '');
  if RecAttr <> '' then
    Emit(Format('%s %s T%s {', [Keyword, RecAttr, Rec.Name]))
  else
    Emit(Format('%s T%s {', [Keyword, Rec.Name]));
  IncIndent;
  for I := 0 to Rec.Fields.Count - 1 do
  begin
    Field := TASTRecordField(Rec.Fields[I]);
    if Field.BitWidth > 0 then
      Emit(Format('%s %s : %d;', [EmitTypeRef(Field.TypeName), Field.Name, Field.BitWidth]))
    else if Pos('array[', Field.TypeName) = 1 then
      Emit(Trim(FormatCArrayVar(Field.TypeName, Field.Name)))
    else
      Emit(Format('%s %s;', [EmitTypeRef(Field.TypeName), Field.Name]));
  end;
  DecIndent;
  Emit('};');
  Emit('');

  if Rec.IsUnion then Exit;

  // DataBuffer(id, size)-style constructor
  CtorParams := '';
  CtorInit := '';
  HasFixedArr := False;
  for I := 0 to Rec.Fields.Count - 1 do
  begin
    Field := TASTRecordField(Rec.Fields[I]);
    if IsFixedArrayType(Field.TypeName) then
      HasFixedArr := True;
    if Pos('array[', LowerCase(Trim(Field.TypeName))) = 1 then
      CtorParams := CtorParams + Format('const void* a_%s', [Field.Name])
    else
      CtorParams := CtorParams + Format('%s a_%s', [EmitTypeRef(Field.TypeName), Field.Name]);
    if (not FFreestanding) and (Pos('array of ', ResolveAliasType(Field.TypeName)) = 1) then
      CtorInit := CtorInit + Format('.%s = (%s)DelSafeDynShare((void*)a_%s)', [Field.Name, EmitTypeRef(Field.TypeName), Field.Name])
    else
      CtorInit := CtorInit + Format('.%s = a_%s', [Field.Name, Field.Name]);
    if I < Rec.Fields.Count - 1 then
    begin
      CtorParams := CtorParams + ', ';
      CtorInit := CtorInit + ', ';
    end;
  end;
  if not HasFixedArr then
    Emit(Format('static inline T%s %s(%s) { return (T%s){ %s }; }', [Rec.Name, Rec.Name, CtorParams, Rec.Name, CtorInit]))
  else
  begin
    Emit(Format('static inline T%s %s(%s) {', [Rec.Name, Rec.Name, CtorParams]));
    Emit(Format('    T%s _r = {0};', [Rec.Name]));
    for I := 0 to Rec.Fields.Count - 1 do
    begin
      Field := TASTRecordField(Rec.Fields[I]);
      if IsFixedArrayType(Field.TypeName) then
      begin
        Emit(Format('    if (a_%s) {', [Field.Name]));
        Emit(Format('        size_t _n = sizeof(_r.%s);', [Field.Name]));
        Emit(Format('        for (size_t _fi = 0; _fi < _n; _fi++) ((uint8_t*)&_r.%s)[_fi] = ((const uint8_t*)a_%s)[_fi];', [Field.Name, Field.Name]));
        Emit('    }');
      end
      else if (not FFreestanding) and (Pos('array of ', ResolveAliasType(Field.TypeName)) = 1) then
        Emit(Format('    _r.%s = (%s)DelSafeDynShare((void*)a_%s);', [Field.Name, EmitTypeRef(Field.TypeName), Field.Name]))
      else
        Emit(Format('    _r.%s = a_%s;', [Field.Name, Field.Name]));
    end;
    Emit('    return _r;');
    Emit('}');
  end;
  Emit('');
end;

procedure TDelSafeEmitterC.EmitEnumDecl(Enm: TASTEnumDecl);
var
  I, J: Integer;
  V: TASTEnumVariant;
  F: TASTRecordField;
  VariantName, ParamsStr, AssignStr: string;
  HasAnyFields: Boolean;
begin
  if Enm.HasPayload then
  begin
    Emit('typedef enum {');
    IncIndent;
    for I := 0 to Enm.Variants.Count - 1 do
    begin
      VariantName := Enm.Name + '_Tag_' + TASTEnumVariant(Enm.Variants[I]).Name;
      if I < Enm.Variants.Count - 1 then Emit(VariantName + ',')
      else Emit(VariantName);
    end;
    DecIndent;
    Emit(Format('} T%s_Tag;', [Enm.Name]));
    Emit(Format('struct T%s {', [Enm.Name]));
    IncIndent;
    Emit(Format('T%s_Tag tag;', [Enm.Name]));
    HasAnyFields := False;
    for I := 0 to Enm.Variants.Count - 1 do
      if TASTEnumVariant(Enm.Variants[I]).Fields.Count > 0 then
      begin
        HasAnyFields := True;
        Break;
      end;
    if HasAnyFields then
    begin
      Emit('union {');
      IncIndent;
      for I := 0 to Enm.Variants.Count - 1 do
      begin
        V := TASTEnumVariant(Enm.Variants[I]);
        if V.Fields.Count = 0 then Continue;
        Emit('struct {');
        IncIndent;
        for J := 0 to V.Fields.Count - 1 do
        begin
          F := TASTRecordField(V.Fields[J]);
          Emit(Format('%s %s;', [EmitTypeRef(F.TypeName), F.Name]));
        end;
        DecIndent;
        Emit(Format('} %s;', [V.Name]));
      end;
      DecIndent;
      Emit('} data;');
    end;
    DecIndent;
    Emit('};');
    Emit(Format('typedef T%s %s;', [Enm.Name, Enm.Name]));
    for I := 0 to Enm.Variants.Count - 1 do
    begin
      V := TASTEnumVariant(Enm.Variants[I]);
      ParamsStr := '';
      AssignStr := Format('_r.tag = %s_Tag_%s; ', [Enm.Name, V.Name]);
      if V.Fields.Count = 0 then
        ParamsStr := 'void'
      else
        for J := 0 to V.Fields.Count - 1 do
        begin
          F := TASTRecordField(V.Fields[J]);
          if J > 0 then ParamsStr := ParamsStr + ', ';
          ParamsStr := ParamsStr + Format('%s a_%s', [EmitTypeRef(F.TypeName), F.Name]);
          AssignStr := AssignStr + Format('_r.data.%s.%s = a_%s; ', [V.Name, F.Name, F.Name]);
        end;
      Emit(Format('static inline T%s %s_%s(%s) { T%s _r; memset(&_r, 0, sizeof(_r)); %sreturn _r; }',
        [Enm.Name, Enm.Name, V.Name, ParamsStr, Enm.Name, AssignStr]));
    end;
    Emit('');
    Exit;
  end;

  Emit('typedef enum {');
  IncIndent;
  for I := 0 to Enm.Variants.Count - 1 do
  begin
    VariantName := Enm.Name + '_' + TASTEnumVariant(Enm.Variants[I]).Name;
    if I < Enm.Variants.Count - 1 then
      Emit(VariantName + ',')
    else
      Emit(VariantName);
  end;
  DecIndent;
  Emit(Format('} T%s;', [Enm.Name]));
  Emit(Format('typedef T%s %s;', [Enm.Name, Enm.Name]));
  Emit('');
end;

procedure TDelSafeEmitterC.EmitArrayDecl(Arr: TASTArrayDecl);
var
  I: Integer;
  DimsStr: string;
begin
  if Arr.Dims.Count = 0 then
  begin
    Emit(Format('typedef %s* T%s;', [EmitTypeRef(Arr.ElemType), Arr.Name]));
    Emit(Format('typedef T%s %s;', [Arr.Name, Arr.Name]));
    Emit('');
    Exit;
  end;
  DimsStr := '';
  for I := 0 to Arr.Dims.Count - 1 do
    DimsStr := DimsStr + Format('[%s]', [Arr.Dims[I]]);
  Emit(Format('typedef %s T%s%s;', [EmitTypeRef(Arr.ElemType), Arr.Name, DimsStr]));
  Emit(Format('typedef T%s %s;', [Arr.Name, Arr.Name]));
  Emit('');
end;

procedure TDelSafeEmitterC.EmitSetDecl(SetD: TASTSetDecl);
var
  I: Integer;
  VName: string;
begin
  if SetD.Variants.Count > 0 then
  begin
    Emit('typedef enum {');
    IncIndent;
    for I := 0 to SetD.Variants.Count - 1 do
    begin
      VName := TASTEnumVariant(SetD.Variants[I]).Name;
      if I < SetD.Variants.Count - 1 then
        Emit(Format('DELSAFE_SET_%s_%s = %d,', [SetD.Name, VName, I]))
      else
        Emit(Format('DELSAFE_SET_%s_%s = %d', [SetD.Name, VName, I]));
    end;
    DecIndent;
    Emit(Format('} T%s_Enum;', [SetD.Name]));
    for I := 0 to SetD.Variants.Count - 1 do
    begin
      VName := TASTEnumVariant(SetD.Variants[I]).Name;
      Emit(Format('#define %s %d', [VName, I]));
    end;
  end;
  Emit(Format('typedef uint32_t T%s;', [SetD.Name]));
  Emit(Format('typedef T%s %s;', [SetD.Name, SetD.Name]));
  Emit('');
end;

procedure TDelSafeEmitterC.EmitSubrangeDecl(SubR: TASTSubrangeDecl);
begin
  if SubR.BaseType = 'Char' then
  begin
    Emit(Format('typedef char T%s;', [SubR.Name]));
    Emit(Format('typedef T%s %s;', [SubR.Name, SubR.Name]));
  end
  else
  begin
    Emit(Format('typedef int32_t T%s;', [SubR.Name]));
    Emit(Format('typedef T%s %s;', [SubR.Name, SubR.Name]));
  end;
  Emit('');
end;

procedure TDelSafeEmitterC.EmitMapDecl(MapD: TASTMapDecl);
begin
  Emit(Format('typedef TDelSafeMap_%s T%s;', [MapTag(MapD.KeyType, MapD.ValType), MapD.Name]));
  Emit(Format('typedef T%s %s;', [MapD.Name, MapD.Name]));
  Emit('');
end;

procedure TDelSafeEmitterC.EmitTypeAliasDecl(AliasD: TASTTypeAliasDecl);
begin
  Emit(Format('typedef %s T%s;', [EmitTypeRef(AliasD.TargetType), AliasD.Name]));
  Emit(Format('typedef T%s %s;', [AliasD.Name, AliasD.Name]));
  Emit('');
end;

function TDelSafeEmitterC.EmitFreestandingPanicCall(const MsgExpr, FileName: string; LineNum: Integer): string;
begin
  Result := Format('DelSafePanic(%s, %s, %d)', [MsgExpr, EscapeCString(FileName), LineNum]);
end;

procedure TDelSafeEmitterC.EmitFreestandingIntelAsm(AsmStmt: TASTAsmStmt);
type
  TOpRole = (orNone, orRead, orWrite, orReadWrite);
var
  Lines, ScopeVars, ScopeCNames, OpList, Clobbers, InstrLines: TStringList;
  VarRead, VarWrite: array of Boolean;
  I, J, K, BracketDepth, OpCount, VIdx: Integer;
  RawLine, LineStr, Mnemonic, OpsPart, CurOp, NewOp, Tok, LowerOp, HexDigits: string;
  Op0Role, Op1Role: TOpRole;
  NeedMemClobber, NeedCcClobber, HasOutputs, HasInputs, HasLockPrefix: Boolean;
  OutParts, InParts, ClobParts, EmitPrefix: string;

  function IsAsmReservedKeyword(const Ident: string): Boolean;
  var
    R: string;
  begin
    R := LowerCase(Ident);
    Result := (R = 'byte') or (R = 'word') or (R = 'dword') or (R = 'qword') or
              (R = 'xmmword') or (R = 'ymmword') or (R = 'tbyte') or (R = 'ptr') or
              (R = 'offset') or (R = 'rel') or (R = 'rip') or (R = 'eip') or
              (R = 'short') or (R = 'near') or (R = 'far');
  end;

  procedure AddClobber(const CName: string);
  begin
    if Clobbers.IndexOf(CName) < 0 then
      Clobbers.Add(CName);
  end;

  procedure CheckRegClobber(const RegTok: string; IsWrite: Boolean);
  var
    R: string;
  begin
    if not IsWrite then Exit;
    R := LowerCase(RegTok);
    if (R = 'al') or (R = 'ah') or (R = 'ax') or (R = 'eax') or (R = 'rax') then AddClobber('rax')
    else if (R = 'bl') or (R = 'bh') or (R = 'bx') or (R = 'ebx') or (R = 'rbx') then AddClobber('rbx')
    else if (R = 'cl') or (R = 'ch') or (R = 'cx') or (R = 'ecx') or (R = 'rcx') then AddClobber('rcx')
    else if (R = 'dl') or (R = 'dh') or (R = 'dx') or (R = 'edx') or (R = 'rdx') then AddClobber('rdx')
    else if (R = 'sil') or (R = 'si') or (R = 'esi') or (R = 'rsi') then AddClobber('rsi')
    else if (R = 'dil') or (R = 'di') or (R = 'edi') or (R = 'rdi') then AddClobber('rdi')
    else if (R = 'bpl') or (R = 'bp') or (R = 'ebp') or (R = 'rbp') then AddClobber('rbp')
    else if (R = 'spl') or (R = 'sp') or (R = 'esp') or (R = 'rsp') then AddClobber('rsp')
    else if (Length(R) >= 2) and (R[1] = 'r') and (R[2] in ['8', '9']) then
    begin
      if R[2] = '8' then AddClobber('r8') else AddClobber('r9');
    end
    else if (Length(R) >= 3) and (R[1] = 'r') and (R[2] = '1') and (R[3] in ['0'..'5']) then
      AddClobber(Copy(R, 1, 3))
    else if (R = 'cr0') or (R = 'cr2') or (R = 'cr3') or (R = 'cr4') or (R = 'cr8') or
            (R = 'ds') or (R = 'es') or (R = 'fs') or (R = 'gs') or (R = 'ss') then
      NeedMemClobber := True;
  end;

  function FindScopeVar(const Ident: string): Integer;
  var
    Idx: Integer;
  begin
    for Idx := 0 to ScopeVars.Count - 1 do
      if SameText(ScopeVars[Idx], Ident) then Exit(Idx);
    Result := -1;
  end;

  function ProcessOperand(const OpRaw: string; Role: TOpRole): string;
  var
    P, StartPos: Integer;
    Ch: Char;
    S, Ident, OutStr: string;
    InMem, IsBareVar, IsWriteRole: Boolean;
  begin
    // Strip optional inline comment already handled at line level
    S := Trim(OpRaw);
    // Convert DelSafe $HEX to 0xHEX
    OutStr := '';
    P := 1;
    while P <= Length(S) do
    begin
      if (S[P] = '$') and (P < Length(S)) and (S[P + 1] in ['0'..'9', 'a'..'f', 'A'..'F']) then
      begin
        Inc(P);
        HexDigits := '';
        while (P <= Length(S)) and (S[P] in ['0'..'9', 'a'..'f', 'A'..'F']) do
        begin
          HexDigits := HexDigits + S[P];
          Inc(P);
        end;
        OutStr := OutStr + '0x' + HexDigits;
      end
      else
      begin
        OutStr := OutStr + S[P];
        Inc(P);
      end;
    end;
    S := OutStr;

    IsWriteRole := (Role = orWrite) or (Role = orReadWrite);
    InMem := (Pos('[', S) > 0);
    if InMem and IsWriteRole then
      NeedMemClobber := True;

    OutStr := '';
    BracketDepth := 0;
    P := 1;
    while P <= Length(S) do
    begin
      Ch := S[P];
      if Ch = '[' then
      begin
        Inc(BracketDepth);
        OutStr := OutStr + Ch;
        Inc(P);
        Continue;
      end
      else if (Ch = ']') and (BracketDepth > 0) then
      begin
        Dec(BracketDepth);
        OutStr := OutStr + Ch;
        Inc(P);
        Continue;
      end;

      if Ch in ['A'..'Z', 'a'..'z', '_'] then
      begin
        // Do not treat 0x... hex digits as identifiers
        StartPos := P;
        while (P <= Length(S)) and (S[P] in ['A'..'Z', 'a'..'z', '0'..'9', '_']) do
          Inc(P);
        Ident := Copy(S, StartPos, P - StartPos);
        // Outside [...], Intel size/addressing qualifiers (byte/word/dword/qword/ptr/offset/rel)
        // must never be shadowed by local variables with the same name.
        if (BracketDepth = 0) and InMem and IsAsmReservedKeyword(Ident) then
        begin
          OutStr := OutStr + Ident;
          Continue;
        end;
        VIdx := FindScopeVar(Ident);
        if VIdx >= 0 then
        begin
          IsBareVar := (not InMem) and SameText(Trim(S), Ident);
          if IsBareVar then
          begin
            if (Role = orRead) or (Role = orReadWrite) then VarRead[VIdx] := True;
            if (Role = orWrite) or (Role = orReadWrite) then VarWrite[VIdx] := True;
          end
          else
            VarRead[VIdx] := True;
          OutStr := OutStr + '%[' + ScopeCNames[VIdx] + ']';
        end
        else
        begin
          if (not InMem) and IsWriteRole and SameText(Trim(S), Ident) then
            CheckRegClobber(Ident, True);
          OutStr := OutStr + Ident;
        end;
      end
      else if (Ch = '0') and (P < Length(S)) and ((S[P + 1] = 'x') or (S[P + 1] = 'X')) then
      begin
        StartPos := P;
        Inc(P, 2);
        while (P <= Length(S)) and (S[P] in ['0'..'9', 'a'..'f', 'A'..'F']) do
          Inc(P);
        OutStr := OutStr + Copy(S, StartPos, P - StartPos);
      end
      else
      begin
        OutStr := OutStr + Ch;
        Inc(P);
      end;
    end;
    Result := OutStr;
  end;

  function ClassifyMnemonic(const M: string; out R0, R1: TOpRole; out ExpOps: Integer): Boolean;
  begin
    R0 := orNone;
    R1 := orNone;
    ExpOps := 0;
    Result := True;
    if (M = 'cli') or (M = 'sti') or (M = 'hlt') or (M = 'nop') or (M = 'pause') or
       (M = 'wbinvd') or (M = 'mfence') or (M = 'lfence') or (M = 'sfence') or
       (M = 'cld') or (M = 'std') or (M = 'iretq') or (M = 'iretd') or
       (M = 'ret') or (M = 'retq') or (M = 'sysret') or (M = 'sysretq') or
       (M = 'swapgs') or (M = 'wrmsr') or (M = 'xsetbv') or
       (M = 'pushfq') or (M = 'pushfd') or (M = 'pushf') or
       (M = 'ud2') or (M = 'stac') or (M = 'clac') then
    begin
      NeedMemClobber := True;
      ExpOps := 0;
    end
    else if (M = 'rdmsr') or (M = 'xgetbv') then
    begin
      AddClobber('rax');
      AddClobber('rdx');
      NeedMemClobber := True;
      ExpOps := 0;
    end
    else if M = 'rdtsc' then
    begin
      AddClobber('rax');
      AddClobber('rdx');
      ExpOps := 0;
    end
    else if M = 'rdtscp' then
    begin
      AddClobber('rax');
      AddClobber('rdx');
      AddClobber('rcx');
      ExpOps := 0;
    end
    else if (M = 'popfq') or (M = 'popfd') or (M = 'popf') then
    begin
      NeedCcClobber := True;
      NeedMemClobber := True;
      ExpOps := 0;
    end
    else if (M = 'lgdt') or (M = 'lidt') or (M = 'ltr') or (M = 'lldt') or
            (M = 'invlpg') or (M = 'push') or (M = 'lmsw') or (M = 'verr') or (M = 'verw') or
            (M = 'wrfsbase') or (M = 'wrgsbase') or (M = 'clflush') or
            (M = 'prefetcht0') or (M = 'prefetcht1') or (M = 'prefetcht2') or (M = 'prefetchnta') or
            (M = 'fxsave') or (M = 'fxrstor') or (M = 'xsave') or (M = 'xrstor') then
    begin
      R0 := orRead;
      NeedMemClobber := True;
      ExpOps := 1;
    end
    else if M = 'int' then
    begin
      R0 := orRead;
      NeedCcClobber := True;
      NeedMemClobber := True;
      ExpOps := 1;
    end
    else if (M = 'mul') or (M = 'div') or (M = 'idiv') then
    begin
      R0 := orRead;
      AddClobber('rax');
      AddClobber('rdx');
      NeedCcClobber := True;
      ExpOps := 1;
    end
    else if M = 'bswap' then
    begin
      R0 := orReadWrite;
      ExpOps := 1;
    end
    else if (M = 'rdfsbase') or (M = 'rdgsbase') then
    begin
      R0 := orWrite;
      ExpOps := 1;
    end
    else if (M = 'sgdt') or (M = 'sidt') or (M = 'str') or (M = 'pop') then
    begin
      R0 := orWrite;
      NeedMemClobber := True;
      ExpOps := 1;
    end
    else if (M = 'inc') or (M = 'dec') or (M = 'not') or (M = 'neg') then
    begin
      R0 := orReadWrite;
      NeedCcClobber := True;
      ExpOps := 1;
    end
    else if (M = 'mov') or (M = 'movzx') or (M = 'movsx') or (M = 'movsxd') or (M = 'lea') then
    begin
      R0 := orWrite;
      R1 := orRead;
      ExpOps := 2;
    end
    else if (M = 'bsf') or (M = 'bsr') or (M = 'lzcnt') or (M = 'tzcnt') or (M = 'popcnt') then
    begin
      R0 := orWrite;
      R1 := orRead;
      NeedCcClobber := True;
      ExpOps := 2;
    end
    else if M = 'bt' then
    begin
      R0 := orRead;
      R1 := orRead;
      NeedCcClobber := True;
      ExpOps := 2;
    end
    else if (M = 'bts') or (M = 'btr') or (M = 'btc') then
    begin
      R0 := orReadWrite;
      R1 := orRead;
      NeedCcClobber := True;
      NeedMemClobber := True;
      ExpOps := 2;
    end
    else if M = 'cmpxchg' then
    begin
      R0 := orReadWrite;
      R1 := orRead;
      AddClobber('rax');
      NeedCcClobber := True;
      NeedMemClobber := True;
      ExpOps := 2;
    end
    else if M = 'in' then
    begin
      R0 := orWrite;
      R1 := orRead;
      NeedMemClobber := True;
      ExpOps := 2;
    end
    else if M = 'out' then
    begin
      R0 := orRead;
      R1 := orRead;
      NeedMemClobber := True;
      ExpOps := 2;
    end
    else if (M = 'add') or (M = 'sub') or (M = 'and') or (M = 'or') or (M = 'xor') or
            (M = 'imul') or (M = 'shl') or (M = 'shr') or (M = 'sar') or (M = 'rol') or (M = 'ror') then
    begin
      R0 := orReadWrite;
      R1 := orRead;
      NeedCcClobber := True;
      ExpOps := 2;
    end
    else if (M = 'cmp') or (M = 'test') then
    begin
      R0 := orRead;
      R1 := orRead;
      NeedCcClobber := True;
      ExpOps := 2;
    end
    else if M = 'xchg' then
    begin
      R0 := orReadWrite;
      R1 := orReadWrite;
      NeedMemClobber := True;
      ExpOps := 2;
    end
    else
      Result := False;
  end;

begin
  Lines := TStringList.Create;
  ScopeVars := TStringList.Create;
  ScopeCNames := TStringList.Create;
  OpList := TStringList.Create;
  Clobbers := TStringList.Create;
  InstrLines := TStringList.Create;
  try
    if Assigned(FCurrentFunc) then
    begin
      for I := 0 to FCurrentFunc.Params.Count - 1 do
      begin
        ScopeVars.Add(TASTParam(FCurrentFunc.Params[I]).Name);
        ScopeCNames.Add(TASTParam(FCurrentFunc.Params[I]).Name);
      end;
      for I := 0 to FCurrentFunc.LocalVars.Count - 1 do
      begin
        ScopeVars.Add(TASTVarDecl(FCurrentFunc.LocalVars[I]).Name);
        ScopeCNames.Add(TASTVarDecl(FCurrentFunc.LocalVars[I]).Name);
      end;
      if (FCurrentFunc.ReturnType <> 'Void') and (FCurrentFunc.ReturnType <> '') and (not FCurrentFunc.IsAsync) then
      begin
        ScopeVars.Add('Result');
        ScopeCNames.Add('result');
      end;
    end;

    SetLength(VarRead, ScopeVars.Count);
    SetLength(VarWrite, ScopeVars.Count);
    for I := 0 to ScopeVars.Count - 1 do
    begin
      VarRead[I] := False;
      VarWrite[I] := False;
    end;

    NeedMemClobber := False;
    NeedCcClobber := False;

    Lines.Text := AsmStmt.AsmCode;
    for I := 0 to Lines.Count - 1 do
    begin
      RawLine := Lines[I];
      J := Pos(';', RawLine);
      if J > 0 then RawLine := Copy(RawLine, 1, J - 1);
      J := Pos('//', RawLine);
      if J > 0 then RawLine := Copy(RawLine, 1, J - 1);
      LineStr := Trim(RawLine);
      if LineStr = '' then Continue;

      if LineStr[Length(LineStr)] = ':' then
      begin
        InstrLines.Add(LineStr);
        Continue;
      end;

      J := 1;
      while (J <= Length(LineStr)) and not (LineStr[J] in [' ', #9]) do
        Inc(J);
      Mnemonic := LowerCase(Copy(LineStr, 1, J - 1));
      OpsPart := Trim(Copy(LineStr, J, Length(LineStr)));

      HasLockPrefix := False;
      if (Mnemonic = 'lock') and (OpsPart <> '') then
      begin
        HasLockPrefix := True;
        NeedMemClobber := True;
        LineStr := OpsPart;
        J := 1;
        while (J <= Length(LineStr)) and not (LineStr[J] in [' ', #9]) do
          Inc(J);
        Mnemonic := LowerCase(Copy(LineStr, 1, J - 1));
        OpsPart := Trim(Copy(LineStr, J, Length(LineStr)));
      end;

      if not ClassifyMnemonic(Mnemonic, Op0Role, Op1Role, OpCount) then
        raise Exception.CreateFmt(
          '[Codegen Error E0951 at %d:%d]: Instruction "%s" is not in the C99 freestanding inline-asm safe allowlist. Move complex assembly to an external ".s" file using "extern asm".',
          [AsmStmt.Line, AsmStmt.Col, Mnemonic]);

      OpList.Clear;
      if OpsPart <> '' then
      begin
        BracketDepth := 0;
        CurOp := '';
        for K := 1 to Length(OpsPart) do
        begin
          if OpsPart[K] = '[' then Inc(BracketDepth)
          else if (OpsPart[K] = ']') and (BracketDepth > 0) then Dec(BracketDepth);
          if (OpsPart[K] = ',') and (BracketDepth = 0) then
          begin
            OpList.Add(Trim(CurOp));
            CurOp := '';
          end
          else
            CurOp := CurOp + OpsPart[K];
        end;
        if Trim(CurOp) <> '' then
          OpList.Add(Trim(CurOp));
      end;

      if OpList.Count <> OpCount then
        raise Exception.CreateFmt(
          '[Codegen Error E0951 at %d:%d]: Instruction "%s" expects %d operand(s) in C99 freestanding inline-asm, got %d.',
          [AsmStmt.Line, AsmStmt.Col, Mnemonic, OpCount, OpList.Count]);

      if HasLockPrefix then
        EmitPrefix := 'lock '
      else
        EmitPrefix := '';

      if OpCount = 0 then
        InstrLines.Add(EmitPrefix + Mnemonic)
      else if OpCount = 1 then
      begin
        NewOp := ProcessOperand(OpList[0], Op0Role);
        InstrLines.Add(EmitPrefix + Mnemonic + ' ' + NewOp);
      end
      else
      begin
        NewOp := ProcessOperand(OpList[0], Op0Role) + ', ' + ProcessOperand(OpList[1], Op1Role);
        InstrLines.Add(EmitPrefix + Mnemonic + ' ' + NewOp);
      end;
    end;

    if NeedCcClobber then AddClobber('cc');
    if NeedMemClobber then AddClobber('memory');

    OutParts := '';
    InParts := '';
    HasOutputs := False;
    HasInputs := False;
    for I := 0 to ScopeVars.Count - 1 do
    begin
      if VarWrite[I] and VarRead[I] then
      begin
        if HasOutputs then OutParts := OutParts + ', ';
        OutParts := OutParts + Format('[%s] "+r"(%s)', [ScopeCNames[I], ScopeCNames[I]]);
        HasOutputs := True;
      end
      else if VarWrite[I] then
      begin
        if HasOutputs then OutParts := OutParts + ', ';
        OutParts := OutParts + Format('[%s] "=&r"(%s)', [ScopeCNames[I], ScopeCNames[I]]);
        HasOutputs := True;
      end
      else if VarRead[I] then
      begin
        if HasInputs then InParts := InParts + ', ';
        InParts := InParts + Format('[%s] "r"(%s)', [ScopeCNames[I], ScopeCNames[I]]);
        HasInputs := True;
      end;
    end;

    ClobParts := '';
    for I := 0 to Clobbers.Count - 1 do
    begin
      if I > 0 then ClobParts := ClobParts + ', ';
      ClobParts := ClobParts + '"' + Clobbers[I] + '"';
    end;

    Emit('__asm__ volatile (');
    IncIndent;
    if InstrLines.Count = 0 then
      Emit('""')
    else
      for I := 0 to InstrLines.Count - 1 do
      begin
        LineStr := EscapeCString(InstrLines[I]);
        if (Length(LineStr) >= 2) and (LineStr[1] = '"') and (LineStr[Length(LineStr)] = '"') then
          LineStr := Copy(LineStr, 2, Length(LineStr) - 2);
        if I < InstrLines.Count - 1 then
          Emit('"' + LineStr + '\n\t"')
        else
          Emit('"' + LineStr + '"');
      end;
    if HasOutputs or HasInputs or (ClobParts <> '') then
    begin
      Emit(': ' + OutParts);
      Emit(': ' + InParts);
      if ClobParts <> '' then
        Emit(': ' + ClobParts);
    end;
    DecIndent;
    Emit(');');
  finally
    InstrLines.Free;
    Clobbers.Free;
    OpList.Free;
    ScopeCNames.Free;
    ScopeVars.Free;
    Lines.Free;
  end;
end;

procedure TDelSafeEmitterC.EmitFunction(Func: TASTFunction);
var
  ParamListStr, ExportPrefix: string;
  I: Integer;
  Param: TASTParam;
  ModStr, VolQual, KeyT, ValT: string;
  VarDecl: TASTVarDecl;
  SkipNames, AutoNames, AutoTypes: TStringList;
begin
  if Func.IsInterfaceDecl then Exit;
  if (Func.GenericParams.Count > 0) or (Func.GenericParam <> '') then Exit; // Generic template does not emit code directly
  if SameText(Func.Name, 'Abs') or SameText(Func.Name, 'Min') or SameText(Func.Name, 'Max') or SameText(Func.Name, 'Clamp') then Exit;
  if Func.IsExtern then
  begin
    if Func.ExternAbi = 'pascal' then
    begin
      if Func.Name = 'Now' then
      begin
        Emit('static inline double Now(void) { return DelSafePascalNow(); }');
        Emit('');
        Exit;
      end
      else if Func.Name = 'GetTickCount64' then
      begin
        Emit('#ifndef _WIN32');
        Emit('static inline uint64_t GetTickCount64(void) { return DelSafePascalGetTickCount64(); }');
        Emit('#endif');
        Emit('');
        Exit;
      end;
    end;

    // Functions from math.h must not be redeclared with plain extern to avoid conflicting with GCC attributes
    if (Func.ExternAbi = 'c') and ((Func.Name = 'sin') or (Func.Name = 'cos') or (Func.Name = 'sqrt') or
       (Func.Name = 'tan') or (Func.Name = 'abs') or (Func.Name = 'floor') or (Func.Name = 'ceil')) then
    begin
      Emit(Format('// Extern C Math: %s (provided by <math.h>)', [Func.Name]));
      Emit('');
      Exit;
    end;

    ParamListStr := '';
    for I := 0 to Func.Params.Count - 1 do
    begin
      Param := TASTParam(Func.Params[I]);
      ModStr := '';
      if Param.Ownership in [owMutBorrow, owOut] then
        ModStr := '*'
      else if Param.Ownership = owBorrow then
        ModStr := '';
      ParamListStr := ParamListStr + Format('%s %s%s', [EmitTypeRef(Param.TypeName), ModStr, Param.Name]);
      if I < Func.Params.Count - 1 then
        ParamListStr := ParamListStr + ', ';
    end;
    if ParamListStr = '' then ParamListStr := 'void';
    if Func.IsVariadic then
      ParamListStr := ParamListStr + ', ...';
    ExportPrefix := '';
    if Func.IsNoReturn then ExportPrefix := '__attribute__((noreturn)) ';
    if (Func.ExternAbi = 'asm') then
    begin
      if Func.LinkName <> '' then ModStr := Func.LinkName else ModStr := Func.ExternLib;
      if ModStr <> '' then
        Emit(Format('%sextern %s %s(%s) __asm__("%s");', [ExportPrefix, EmitTypeRef(Func.ReturnType), Func.Name, ParamListStr, ModStr]))
      else
        Emit(Format('%sextern %s %s(%s);', [ExportPrefix, EmitTypeRef(Func.ReturnType), Func.Name, ParamListStr]));
    end
    else if Func.LinkName <> '' then
    begin
      Emit('#ifdef __APPLE__');
      Emit(Format('%sextern %s %s(%s) __asm__("_%s");', [ExportPrefix, EmitTypeRef(Func.ReturnType), Func.Name, ParamListStr, Func.LinkName]));
      Emit('#else');
      Emit(Format('%sextern %s %s(%s) __asm__("%s");', [ExportPrefix, EmitTypeRef(Func.ReturnType), Func.Name, ParamListStr, Func.LinkName]));
      Emit('#endif');
    end
    else
      Emit(Format('%sextern %s %s(%s);', [ExportPrefix, EmitTypeRef(Func.ReturnType), Func.Name, ParamListStr]));
    Emit('');
    Exit;
  end;

  FCurrentFunc := Func;
  ParamListStr := '';
  for I := 0 to Func.Params.Count - 1 do
  begin
    Param := TASTParam(Func.Params[I]);
    ModStr := '';
    if Param.Ownership in [owMutBorrow, owOut] then
      ModStr := '*'
    else if Param.Ownership = owBorrow then
      ModStr := ''; // Passed by value or const pointer if record

    ParamListStr := ParamListStr + Format('%s %s%s', [EmitTypeRef(Param.TypeName), ModStr, Param.Name]);
    if I < Func.Params.Count - 1 then
      ParamListStr := ParamListStr + ', ';
  end;

  if ParamListStr = '' then ParamListStr := 'void';

  ExportPrefix := '';
  if FFreestanding and FAsUnit and (not Func.IsPublic) and (not Func.IsExport) and (Func.InlineMode <> 'always') then
    ExportPrefix := 'static ';
  if Func.InlineMode = 'always' then
    ExportPrefix := ExportPrefix + 'static inline __attribute__((always_inline)) '
  else if Func.InlineMode = 'never' then
    ExportPrefix := ExportPrefix + '__attribute__((noinline)) ';

  if Func.IsCold then
    ExportPrefix := ExportPrefix + '__attribute__((cold)) ';
  if Func.IsNoReturn then
    ExportPrefix := ExportPrefix + '__attribute__((noreturn)) ';
  if Func.IsNaked then
    ExportPrefix := ExportPrefix + '__attribute__((naked)) ';

  ModStr := BuildCAttributes(False, Func.AlignBytes, Func.SectionName);
  if ModStr <> '' then
    ExportPrefix := ExportPrefix + ModStr + ' ';

  if Func.IsExport then
    ExportPrefix := ExportPrefix + 'DELSAFE_EXPORT ';

  ModStr := '';
  if Func.IsExport and SameText(Func.ExportAbi, 'stdcall') then
    ModStr := 'DELSAFE_STDCALL ';

  EmitLineDirective(Func.Line, Func.SourceModule);
  if Func.IsAsync then
    Emit(Format('%s%s %s%s(%s) {', [ExportPrefix, EmitTypeRef('Task<' + Func.ReturnType + '>'), ModStr, CFuncName(Func), ParamListStr]))
  else if (Func.ReturnType = 'Void') or (Func.ReturnType = '') then
    Emit(Format('%svoid %s%s(%s) {', [ExportPrefix, ModStr, CFuncName(Func), ParamListStr]))
  else
    Emit(Format('%s%s %s%s(%s) {', [ExportPrefix, EmitTypeRef(Func.ReturnType), ModStr, CFuncName(Func), ParamListStr]));
  IncIndent;

  if Func.IsNaked then
  begin
    EmitStmtList(Func.Body);
    DecIndent;
    Emit('}');
    Emit('');
    FCurrentFunc := nil;
    Exit;
  end;

  // Pre-condition Asserts
  for I := 0 to Func.Requires.Count - 1 do
  begin
    EmitLineDirective(TASTExpr(Func.Requires[I]).Line, Func.SourceModule);
    if FFreestanding then
      Emit(Format('if (!(%s)) { %s; }', [
        EmitExpr(TASTExpr(Func.Requires[I])),
        EmitFreestandingPanicCall(EscapeCString('Pre-condition (require) violation in ' + Func.Name), FModule.Name, TASTExpr(Func.Requires[I]).Line)]))
    else
      Emit(Format('assert(%s);', [EmitExpr(TASTExpr(Func.Requires[I]))]));
  end;

  // Local Variables
  if (Func.ReturnType <> 'Void') and (Func.ReturnType <> '') and (not Func.IsAsync) then
  begin
    if FFreestanding then
      Emit(Format('%s result = {0};', [EmitTypeRef(Func.ReturnType)]))
    else
    begin
      Emit(Format('%s result;', [EmitTypeRef(Func.ReturnType)]));
      Emit('memset(&result, 0, sizeof(result));');
    end;
  end;

  for I := 0 to Func.LocalVars.Count - 1 do
    EmitLocalVarDecl(TASTVarDecl(Func.LocalVars[I]), Func.Body);

  SkipNames := TStringList.Create;
  AutoNames := TStringList.Create;
  AutoTypes := TStringList.Create;
  try
    for I := 0 to Func.Params.Count - 1 do
      SkipNames.Add(TASTParam(Func.Params[I]).Name);
    for I := 0 to Func.LocalVars.Count - 1 do
      SkipNames.Add(TASTVarDecl(Func.LocalVars[I]).Name);
    CollectAutoForVars(Func.Body, AutoNames, AutoTypes, SkipNames);
    for I := 0 to AutoNames.Count - 1 do
      Emit(Format('%s %s;', [AutoTypes[I], AutoNames[I]]));
  finally
    SkipNames.Free;
    AutoNames.Free;
    AutoTypes.Free;
  end;

  // Body
  FActiveDefers.Clear;
  FLoopDeferBase := 0;
  FRaiiNames.Clear;
  FRaiiTypes.Clear;
  FLoopRaiiBase := 0;
  FCurrentScopeList := Func.Body;
  FTryDepth := 0;
  for I := 0 to Func.LocalVars.Count - 1 do
    if not TASTVarDecl(Func.LocalVars[I]).SkipAutoDrop then
      RegisterRaiiVar(TASTVarDecl(Func.LocalVars[I]).Name, TASTVarDecl(Func.LocalVars[I]).TypeName, Func.Body);
  EmitStmtList(Func.Body);
  FActiveDefers.Clear;

  if (Func.Body.Count = 0) or not (Func.Body[Func.Body.Count - 1] is TASTReturnStmt) then
  begin
    for I := 0 to Func.Ensures.Count - 1 do
    begin
      EmitLineDirective(TASTExpr(Func.Ensures[I]).Line, Func.SourceModule);
      if FFreestanding then
        Emit(Format('if (!(%s)) { %s; }', [
          EmitExpr(TASTExpr(Func.Ensures[I])),
          EmitFreestandingPanicCall(EscapeCString('Post-condition (ensure) violation in ' + Func.Name), FModule.Name, TASTExpr(Func.Ensures[I]).Line)]))
      else
        Emit(Format('assert(%s);', [EmitExpr(TASTExpr(Func.Ensures[I]))]));
    end;
    if FRaiiNames.Count > 0 then
      EmitActiveRaii(0);
  end;
  FRaiiNames.Clear;
  FRaiiTypes.Clear;
  FCurrentScopeList := nil;

  if (Func.ReturnType <> 'Void') and (Func.ReturnType <> '') and (not Func.IsAsync) then
  begin
    Emit('return result;');
  end
  else if Func.IsAsync and (Func.IsProcedure or (Func.ReturnType = 'Void') or (Func.ReturnType = '')) then
  begin
    Emit(Format('return (%s){ .state = NULL, .is_completed = true };', [EmitTypeRef('Task<' + Func.ReturnType + '>')]));
  end;

  DecIndent;
  Emit('}');
  Emit('');
  FCurrentFunc := nil;
end;

procedure TDelSafeEmitterC.EmitProgramBlock(Prog: TASTProgramBlock);
var
  I: Integer;
  VarDecl: TASTVarDecl;
  VolQual, KeyT, ValT: string;
  SkipNames, AutoNames, AutoTypes: TStringList;
begin
  FCurrentFunc := nil;
  FProgramBlock := Prog;
  EmitLineDirective(Prog.Line, Prog.SourceModule);
  Emit('int main(int argc, char* argv[]) {');
  IncIndent;
  if (not FFreestanding) and (not FAsUnit) then
  begin
    Emit('#if defined(_WIN32) && !defined(__wasm__)');
    Emit('#ifndef _WINDOWS_');
    Emit('__declspec(dllimport) int __stdcall SetConsoleOutputCP(unsigned int wCodePageID);');
    Emit('__declspec(dllimport) int __stdcall SetConsoleCP(unsigned int wCodePageID);');
    Emit('#endif');
    Emit('SetConsoleOutputCP(65001);');
    Emit('SetConsoleCP(65001);');
    Emit('#endif');
  end;
  if FNeedCliArgs then
  begin
    Emit('g_delsafe_argc = argc;');
    Emit('g_delsafe_argv = argv;');
  end
  else
  begin
    Emit('(void)argc; (void)argv;');
  end;
  if Assigned(FModule) then
  begin
    for I := 0 to FModule.ModuleVars.Count - 1 do
    begin
      VarDecl := TASTVarDecl(FModule.ModuleVars[I]);
      if Assigned(VarDecl.InitialExpr) then
      begin
        if VarDecl.InitialExpr is TASTMapLiteralExpr then
          EmitMapLiteralAssign(VarDecl.Name, VarDecl.TypeName, TASTMapLiteralExpr(VarDecl.InitialExpr))
        else if (VarDecl.InitialExpr is TASTSetLiteralExpr) and (not IsSetType(VarDecl.TypeName)) then
          EmitArrayLiteralAssign(VarDecl.Name, VarDecl.TypeName, TASTSetLiteralExpr(VarDecl.InitialExpr))
        else
          Emit(Format('%s = %s;', [VarDecl.Name, EmitExpr(VarDecl.InitialExpr)]));
      end;
    end;
    for I := 0 to FModule.InitProcs.Count - 1 do
      Emit(Format('%s();', [FModule.InitProcs[I]]));
    if FModule.FiniProcs.Count > 0 then
    begin
      Emit('#ifndef __wasm__');
      for I := 0 to FModule.FiniProcs.Count - 1 do
        Emit(Format('atexit(%s);', [FModule.FiniProcs[I]]));
      Emit('#endif');
    end;
  end;

  for I := 0 to Prog.LocalVars.Count - 1 do
    EmitLocalVarDecl(TASTVarDecl(Prog.LocalVars[I]), Prog.Body);

  SkipNames := TStringList.Create;
  AutoNames := TStringList.Create;
  AutoTypes := TStringList.Create;
  try
    for I := 0 to Prog.LocalVars.Count - 1 do
      SkipNames.Add(TASTVarDecl(Prog.LocalVars[I]).Name);
    CollectAutoForVars(Prog.Body, AutoNames, AutoTypes, SkipNames);
    for I := 0 to AutoNames.Count - 1 do
      Emit(Format('%s %s;', [AutoTypes[I], AutoNames[I]]));
  finally
    SkipNames.Free;
    AutoNames.Free;
    AutoTypes.Free;
  end;

  FActiveDefers.Clear;
  FLoopDeferBase := 0;
  FRaiiNames.Clear;
  FRaiiTypes.Clear;
  FLoopRaiiBase := 0;
  FCurrentScopeList := Prog.Body;
  FTryDepth := 0;
  for I := 0 to Prog.LocalVars.Count - 1 do
    if not TASTVarDecl(Prog.LocalVars[I]).SkipAutoDrop then
      RegisterRaiiVar(TASTVarDecl(Prog.LocalVars[I]).Name, TASTVarDecl(Prog.LocalVars[I]).TypeName, Prog.Body);
  EmitStmtList(Prog.Body);
  FActiveDefers.Clear;
  if (Prog.Body.Count = 0) or not (Prog.Body[Prog.Body.Count - 1] is TASTReturnStmt) then
  begin
    if FRaiiNames.Count > 0 then
      EmitActiveRaii(0);
  end;
  FRaiiNames.Clear;
  FRaiiTypes.Clear;
  FCurrentScopeList := nil;

  if Assigned(FModule) and (FModule.FiniProcs.Count > 0) then
  begin
    Emit('#ifdef __wasm__');
    for I := FModule.FiniProcs.Count - 1 downto 0 do
      Emit(Format('%s();', [FModule.FiniProcs[I]]));
    Emit('#endif');
  end;

  Emit('return 0;');
  DecIndent;
  Emit('}');
end;

function TDelSafeEmitterC.GenerateHeader(AModule: TASTModule; Freestanding: Boolean): string;
var
  I, J: Integer;
  ConstDecl: TASTConstDecl;
  VarDecl: TASTVarDecl;
  Func: TASTFunction;
  Rec: TASTRecordDecl;
  Param: TASTParam;
  ImpName, GuardName, ParamListStr, ModStr, ExportPrefix, CallConvStr: string;
  HasPublicExports, HasPubConst, HasPubType, HasPubVar, HasPubFunc: Boolean;
  ImpList: TStringList;
  TypeUsed, OptUsed, ResUsed: array of Boolean;
  EmptyList: TStringList;
begin
  FFreestanding := Freestanding;
  FAsUnit := True;
  FModule := AModule;
  FOutput.Clear;
  FIndent := 0;
  FLoopCounter := 0;
  FSuppressLineDirectives := False;
  ResetLineDirectiveState;

  GuardName := 'DELSAFE_' + UpperCase(AModule.Name) + '_H';
  Emit('// Code automatically generated by the DelSafe Compiler (delsafec)');
  if FFreestanding then
    Emit('// Target: Bare-Metal C99 Header (--freestanding)')
  else
    Emit('// Target: C99 Header');
  Emit('#ifndef ' + GuardName);
  Emit('#define ' + GuardName);
  Emit('');
  Emit('#include <stdint.h>');
  Emit('#include <stdbool.h>');
  Emit('#include <stddef.h>');

  ImpList := TStringList.Create;
  EmptyList := TStringList.Create;
  try
    FCFnTags.Clear;
    FCFnSigs.Clear;
    FHeaderCFnTags.Clear;
    FSpanTags.Clear;
    FSpanElems.Clear;
    FHeaderSpanTags.Clear;
    FInHeaderEmit := True;
    CollectPubCFnsFromModule(AModule, nil);
    for I := 0 to AModule.Imports.Count - 1 do
    begin
      ImpName := Trim(AModule.Imports[I]);
      if SameText(ImpName, 'system') or SameText(ImpName, 'sysutils') or SameText(ImpName, 'math') or
         (Pos('std/', ImpName) = 1) or (Pos('std\', ImpName) = 1) then
        Continue;
      if Pos('.', ImpName) > 0 then
        ImpName := Copy(ImpName, LastDelimiter('.', ImpName) + 1, Length(ImpName));
      if Pos('/', ImpName) > 0 then
        ImpName := Copy(ImpName, LastDelimiter('/', ImpName) + 1, Length(ImpName));
      if Pos('\', ImpName) > 0 then
        ImpName := Copy(ImpName, LastDelimiter('\', ImpName) + 1, Length(ImpName));
      if (ImpName <> '') and (ImpList.IndexOf(ImpName) < 0) then
        ImpList.Add(ImpName);
    end;
    for I := 0 to ImpList.Count - 1 do
      Emit('#include "' + ImpList[I] + '.h"');

    if Assigned(AModule.CImports) then
    begin
      for I := 0 to AModule.CImports.Count - 1 do
      begin
        if (Pos('<', AModule.CImports[I]) = 1) or (Pos('"', AModule.CImports[I]) = 1) then
          Emit('#include ' + AModule.CImports[I])
        else
          Emit('#include "' + AModule.CImports[I] + '"');
      end;
    end;
    Emit('');

    HasPublicExports := False;
    for I := 0 to AModule.Functions.Count - 1 do
    begin
      Func := TASTFunction(AModule.Functions[I]);
      if (Func.SourceModule = '') and (not Func.IsInterfaceDecl) and Func.IsExport then
      begin
        HasPublicExports := True;
        Break;
      end;
    end;

    if HasPublicExports then
    begin
      Emit('#ifndef DELSAFE_EXPORT');
      Emit('#if defined(__ELF__) || defined(__wasm__) || !defined(_WIN32)');
      Emit('  #define DELSAFE_EXPORT __attribute__((visibility("default")))');
      Emit('#else');
      Emit('  #define DELSAFE_EXPORT __declspec(dllexport)');
      Emit('#endif');
      Emit('#endif');
      Emit('');
      Emit('#ifndef DELSAFE_STDCALL');
      Emit('#if defined(_WIN32) || defined(__CYGWIN__)');
      Emit('  #define DELSAFE_STDCALL __stdcall');
      Emit('#else');
      Emit('  #define DELSAFE_STDCALL');
      Emit('#endif');
      Emit('#endif');
      Emit('');
    end;

    Emit('#ifndef DELSAFE_BITPACKED');
    Emit('#if defined(_WIN32) && defined(__GNUC__) && !defined(__clang__)');
    Emit('  #define DELSAFE_BITPACKED __attribute__((packed, gcc_struct))');
    Emit('#elif defined(__GNUC__) || defined(__clang__)');
    Emit('  #define DELSAFE_BITPACKED __attribute__((packed))');
    Emit('#else');
    Emit('  #define DELSAFE_BITPACKED');
    Emit('#endif');
    Emit('#endif');
    Emit('');

    HasPubConst := False;
    for I := 0 to AModule.Constants.Count - 1 do
    begin
      ConstDecl := TASTConstDecl(AModule.Constants[I]);
      if (ConstDecl.SourceModule = '') and ConstDecl.IsPublic and (not ExprUsesTypeLayout(ConstDecl.ValueExpr)) then
      begin
        FInConstExpr := True;
        try
          if (ConstDecl.TypeName = 'String') or (ConstDecl.TypeName = 'CStr') or (GetExprTypeName(ConstDecl.ValueExpr) = 'String') then
            Emit(Format('static const char* const %s = %s;', [ConstDecl.Name, EmitExpr(ConstDecl.ValueExpr)]))
          else
            Emit(Format('static const %s %s = %s;', [EmitTypeRef(ConstDecl.TypeName), ConstDecl.Name, EmitExpr(ConstDecl.ValueExpr)]));
        finally
          FInConstExpr := False;
        end;
        HasPubConst := True;
      end;
    end;
    if HasPubConst then Emit('');

    HasPubType := False;
    SetLength(TypeUsed, AModule.Types.Count);
    for I := 0 to AModule.Types.Count - 1 do
    begin
      TypeUsed[I] := (TASTNode(AModule.Types[I]).SourceModule = '') and TASTNode(AModule.Types[I]).IsPublic;
      if TypeUsed[I] then HasPubType := True;
    end;
    if HasPubType or (FCFnTags.Count > 0) or (FSpanTags.Count > 0) then
    begin
      for I := 0 to AModule.Types.Count - 1 do
      begin
        if TypeUsed[I] and (AModule.Types[I] is TASTRecordDecl) and (TASTRecordDecl(AModule.Types[I]).GenericParams.Count = 0) then
        begin
          Rec := TASTRecordDecl(AModule.Types[I]);
          if Rec.IsUnion then
            Emit(Format('typedef union T%s T%s;', [Rec.Name, Rec.Name]))
          else
            Emit(Format('typedef struct T%s T%s;', [Rec.Name, Rec.Name]));
          Emit(Format('typedef T%s* PT%s;', [Rec.Name, Rec.Name]));
        end
        else if TypeUsed[I] and (AModule.Types[I] is TASTEnumDecl) and TASTEnumDecl(AModule.Types[I]).HasPayload then
        begin
          Emit(Format('typedef struct T%s T%s;', [TASTEnumDecl(AModule.Types[I]).Name, TASTEnumDecl(AModule.Types[I]).Name]));
          Emit(Format('typedef T%s* PT%s;', [TASTEnumDecl(AModule.Types[I]).Name, TASTEnumDecl(AModule.Types[I]).Name]));
        end;
      end;
      SetLength(OptUsed, 0);
      SetLength(ResUsed, 0);
      EmitTopologicalTypesAndMonads(TypeUsed, EmptyList, EmptyList, OptUsed, EmptyList, EmptyList, EmptyList, ResUsed);
      if (not HasPubType) and ((FCFnTags.Count > 0) or (FSpanTags.Count > 0)) then Emit('');
    end;

    HasPubConst := False;
    for I := 0 to AModule.Constants.Count - 1 do
    begin
      ConstDecl := TASTConstDecl(AModule.Constants[I]);
      if (ConstDecl.SourceModule = '') and ConstDecl.IsPublic and ExprUsesTypeLayout(ConstDecl.ValueExpr) then
      begin
        FInConstExpr := True;
        try
          if (ConstDecl.TypeName = 'String') or (ConstDecl.TypeName = 'CStr') or (GetExprTypeName(ConstDecl.ValueExpr) = 'String') then
            Emit(Format('static const char* const %s = %s;', [ConstDecl.Name, EmitExpr(ConstDecl.ValueExpr)]))
          else
            Emit(Format('static const %s %s = %s;', [EmitTypeRef(ConstDecl.TypeName), ConstDecl.Name, EmitExpr(ConstDecl.ValueExpr)]));
        finally
          FInConstExpr := False;
        end;
        HasPubConst := True;
      end;
    end;
    if HasPubConst then Emit('');

    HasPubVar := False;
    for I := 0 to AModule.ModuleVars.Count - 1 do
    begin
      VarDecl := TASTVarDecl(AModule.ModuleVars[I]);
      if (VarDecl.SourceModule = '') and VarDecl.IsPublic then
      begin
        if Pos('array[', VarDecl.TypeName) = 1 then
          Emit('extern ' + FormatCArrayVar(VarDecl.TypeName, VarDecl.Name))
        else
          Emit(Format('extern %s %s;', [EmitTypeRef(VarDecl.TypeName), VarDecl.Name]));
        HasPubVar := True;
      end;
    end;
    if HasPubVar then Emit('');

    HasPubFunc := False;
    for I := 0 to AModule.Functions.Count - 1 do
    begin
      Func := TASTFunction(AModule.Functions[I]);
      if (Func.SourceModule <> '') or Func.IsInterfaceDecl then Continue;
      if not (Func.IsPublic or Func.IsExport) then Continue;
      if (Func.GenericParams.Count > 0) or (Func.GenericParam <> '') then Continue;
      if SameText(Func.Name, 'Abs') or SameText(Func.Name, 'Min') or SameText(Func.Name, 'Max') or SameText(Func.Name, 'Clamp') then Continue;

      ParamListStr := '';
      for J := 0 to Func.Params.Count - 1 do
      begin
        Param := TASTParam(Func.Params[J]);
        ModStr := '';
        if Param.Ownership in [owMutBorrow, owOut] then ModStr := '*';
        ParamListStr := ParamListStr + Format('%s %s%s', [EmitTypeRef(Param.TypeName), ModStr, Param.Name]);
        if J < Func.Params.Count - 1 then ParamListStr := ParamListStr + ', ';
      end;
      if ParamListStr = '' then ParamListStr := 'void';
      if Func.IsVariadic then
        ParamListStr := ParamListStr + ', ...';

      ExportPrefix := '';
      if Func.IsNoReturn then ExportPrefix := '__attribute__((noreturn)) ';
      if Func.IsExtern then
      begin
        if Func.ExternAbi = 'asm' then
        begin
          if Func.LinkName <> '' then ModStr := Func.LinkName else ModStr := Func.ExternLib;
          if ModStr <> '' then
            Emit(Format('%sextern %s %s(%s) __asm__("%s");', [ExportPrefix, EmitTypeRef(Func.ReturnType), Func.Name, ParamListStr, ModStr]))
          else
            Emit(Format('%sextern %s %s(%s);', [ExportPrefix, EmitTypeRef(Func.ReturnType), Func.Name, ParamListStr]));
        end
        else if Func.LinkName <> '' then
        begin
          Emit('#ifdef __APPLE__');
          Emit(Format('%sextern %s %s(%s) __asm__("_%s");', [ExportPrefix, EmitTypeRef(Func.ReturnType), Func.Name, ParamListStr, Func.LinkName]));
          Emit('#else');
          Emit(Format('%sextern %s %s(%s) __asm__("%s");', [ExportPrefix, EmitTypeRef(Func.ReturnType), Func.Name, ParamListStr, Func.LinkName]));
          Emit('#endif');
        end
        else
          Emit(Format('%sextern %s %s(%s);', [ExportPrefix, EmitTypeRef(Func.ReturnType), Func.Name, ParamListStr]));
      end
      else
      begin
        if Func.IsExport then
          ExportPrefix := ExportPrefix + 'DELSAFE_EXPORT ';
        if Func.IsExport and SameText(Func.ExportAbi, 'stdcall') then
          CallConvStr := 'DELSAFE_STDCALL '
        else
          CallConvStr := '';
        if (Func.ReturnType = 'Void') or (Func.ReturnType = '') then
          ModStr := Format('%svoid %s%s(%s)', [ExportPrefix, CallConvStr, CFuncName(Func), ParamListStr])
        else
          ModStr := Format('%s%s %s%s(%s)', [ExportPrefix, EmitTypeRef(Func.ReturnType), CallConvStr, CFuncName(Func), ParamListStr]);
        if Func.LinkName <> '' then
        begin
          Emit('#ifdef __APPLE__');
          Emit(Format('%s __asm__("_%s");', [ModStr, Func.LinkName]));
          Emit('#else');
          Emit(Format('%s __asm__("%s");', [ModStr, Func.LinkName]));
          Emit('#endif');
        end
        else
          Emit(ModStr + ';');
      end;
      HasPubFunc := True;
    end;
    if HasPubFunc then Emit('');

    Emit('#endif // ' + GuardName);
    Result := FOutput.Text;
  finally
    FInHeaderEmit := False;
    EmptyList.Free;
    ImpList.Free;
  end;
end;

function TDelSafeEmitterC.Generate(AModule: TASTModule; Freestanding: Boolean; AsUnit: Boolean; EmitLineDirectives: Boolean): string;
var
  I, J, UsedConstCount, UsedTypeCount, UsedOptCount, UsedResCount: Integer;
  Func: TASTFunction;
  Rec: TASTRecordDecl;
  Param: TASTParam;
  ConstDecl: TASTConstDecl;
  VarDecl: TASTVarDecl;
  ParamListStr, ModStr, ExportPrefix, CallConvStr, ReachText, ProgText, MapText, FnHelperText, VarDeclStr: string;
  HasExports, KeepAll, Changed, HasLocalPanic, NeedPanicExtern: Boolean;
  NeedSockets, NeedFileIO, NeedJson, NeedDyn, NeedRaise, NeedTime, NeedResult, NeedOption, NeedTask, NeedSync, NeedSignal: Boolean;
  MapTags, MapKeys, MapVals: TStringList;
  OptTags, OptInners, ResTags, ResVals, ResErrs: TStringList;
  UOptTags, UOptInners, UResTags, UResVals, UResErrs: TStringList;
  ConstUsed, TypeUsed, FuncUsed, OptUsed, ResUsed: array of Boolean;
  ConstBodies, TypeBodies, TypeNames, FuncBodies, FuncProtos: array of string;
begin
  FFreestanding := Freestanding;
  FAsUnit := AsUnit;
  FModule := AModule;
  FEmitLineDirectives := EmitLineDirectives;
  FSuppressLineDirectives := True;
  ResetLineDirectiveState;
  FOutput.Clear;
  FIndent := 0;
  FLoopCounter := 0;
  FSuppressLineDirectives := False;
  ResetLineDirectiveState;
  FNeedCliArgs := False;
  MapTags := TStringList.Create;
  MapKeys := TStringList.Create;
  MapVals := TStringList.Create;
  OptTags := TStringList.Create;
  OptInners := TStringList.Create;
  ResTags := TStringList.Create;
  ResVals := TStringList.Create;
  ResErrs := TStringList.Create;
  UOptTags := TStringList.Create;
  UOptInners := TStringList.Create;
  UResTags := TStringList.Create;
  UResVals := TStringList.Create;
  UResErrs := TStringList.Create;
  try
  FFnTags.Clear;
  FFnSigs.Clear;
  FCFnTags.Clear;
  FCFnSigs.Clear;
  FHeaderCFnTags.Clear;
  FSpanTags.Clear;
  FSpanElems.Clear;
  FHeaderSpanTags.Clear;
  FInHeaderEmit := False;
  if FFreestanding and FAsUnit then
  begin
    CollectPubCFnsFromModule(AModule, FHeaderCFnTags);
    FCFnTags.Clear;
    FCFnSigs.Clear;
    FSpanTags.Clear;
    FSpanElems.Clear;
  end;
  FTaskTags.Clear;
  FTaskInners.Clear;
  FChanTags.Clear;
  FChanElems.Clear;
  FSpawns.Clear;
  FThunkFuncs.Clear;
  FLambdas.Clear;
  CollectMapsFromModule(AModule, MapTags, MapKeys, MapVals);
  CollectTypedMonadsFromModule(AModule, OptTags, OptInners, ResTags, ResVals, ResErrs);

  HasExports := False;
  for I := 0 to AModule.Functions.Count - 1 do
  begin
    Func := TASTFunction(AModule.Functions[I]);
    if (not (FFreestanding and FAsUnit) or ((Func.SourceModule = '') and (not Func.IsInterfaceDecl))) and Func.IsExport then
    begin
      HasExports := True;
      Break;
    end;
  end;

  KeepAll := (HasExports or AModule.IsUnit or FAsUnit) and (not (FFreestanding and FAsUnit));

  // 1. Pre-render declarations for reachability analysis (Tree-Shaking)
  SetLength(ConstUsed, AModule.Constants.Count);
  SetLength(ConstBodies, AModule.Constants.Count);
  for I := 0 to AModule.Constants.Count - 1 do
  begin
    ConstDecl := TASTConstDecl(AModule.Constants[I]);
    FInConstExpr := True;
    try
      if (ConstDecl.TypeName = 'String') or (ConstDecl.TypeName = 'CStr') or (GetExprTypeName(ConstDecl.ValueExpr) = 'String') then
        ConstBodies[I] := Format('static const char* const %s = %s;', [ConstDecl.Name, EmitExpr(ConstDecl.ValueExpr)])
      else
        ConstBodies[I] := Format('static const %s %s = %s;', [EmitTypeRef(ConstDecl.TypeName), ConstDecl.Name, EmitExpr(ConstDecl.ValueExpr)]);
    finally
      FInConstExpr := False;
    end;
    if FFreestanding and FAsUnit then
      ConstUsed[I] := (ConstDecl.SourceModule = '') and (not ConstDecl.IsPublic)
    else
      ConstUsed[I] := KeepAll or (ConstDecl.SourceModule = '');
  end;

  SetLength(TypeUsed, AModule.Types.Count);
  SetLength(TypeBodies, AModule.Types.Count);
  SetLength(TypeNames, AModule.Types.Count);
  for I := 0 to AModule.Types.Count - 1 do
  begin
    FOutput.Clear;
    FIndent := 0;
    TypeNames[I] := '';
    if FFreestanding and FAsUnit and ((TASTNode(AModule.Types[I]).SourceModule <> '') or TASTNode(AModule.Types[I]).IsPublic) then
    begin
      TypeBodies[I] := '';
      TypeUsed[I] := False;
      Continue;
    end;
    if AModule.Types[I] is TASTRecordDecl then
    begin
      Rec := TASTRecordDecl(AModule.Types[I]);
      if Rec.GenericParams.Count = 0 then
      begin
        TypeNames[I] := Rec.Name;
        EmitRecordDecl(Rec);
      end;
    end
    else if AModule.Types[I] is TASTEnumDecl then
    begin
      TypeNames[I] := TASTEnumDecl(AModule.Types[I]).Name;
      EmitEnumDecl(TASTEnumDecl(AModule.Types[I]));
    end
    else if AModule.Types[I] is TASTArrayDecl then
    begin
      TypeNames[I] := TASTArrayDecl(AModule.Types[I]).Name;
      EmitArrayDecl(TASTArrayDecl(AModule.Types[I]));
    end
    else if AModule.Types[I] is TASTSetDecl then
    begin
      TypeNames[I] := TASTSetDecl(AModule.Types[I]).Name;
      EmitSetDecl(TASTSetDecl(AModule.Types[I]));
    end
    else if AModule.Types[I] is TASTSubrangeDecl then
    begin
      TypeNames[I] := TASTSubrangeDecl(AModule.Types[I]).Name;
      EmitSubrangeDecl(TASTSubrangeDecl(AModule.Types[I]));
    end
    else if AModule.Types[I] is TASTTypeAliasDecl then
    begin
      TypeNames[I] := TASTTypeAliasDecl(AModule.Types[I]).Name;
      EmitTypeAliasDecl(TASTTypeAliasDecl(AModule.Types[I]));
    end
    else if AModule.Types[I] is TASTMapDecl then
    begin
      TypeNames[I] := TASTMapDecl(AModule.Types[I]).Name;
      EmitMapDecl(TASTMapDecl(AModule.Types[I]));
    end;
    TypeBodies[I] := FOutput.Text;
    if FFreestanding and FAsUnit then
      TypeUsed[I] := (TASTNode(AModule.Types[I]).SourceModule = '') and (not TASTNode(AModule.Types[I]).IsPublic)
    else
      TypeUsed[I] := KeepAll or (TASTNode(AModule.Types[I]).SourceModule = '');
  end;

  SetLength(FuncUsed, AModule.Functions.Count);
  SetLength(FuncBodies, AModule.Functions.Count);
  SetLength(FuncProtos, AModule.Functions.Count);
  for I := 0 to AModule.Functions.Count - 1 do
  begin
    Func := TASTFunction(AModule.Functions[I]);
    FuncProtos[I] := '';
    if Func.IsInterfaceDecl or (FFreestanding and FAsUnit and (Func.SourceModule <> '')) then
    begin
      FuncBodies[I] := '';
      FuncUsed[I] := False;
      Continue;
    end;
    if not (SameText(Func.Name, 'Abs') or SameText(Func.Name, 'Min') or SameText(Func.Name, 'Max') or SameText(Func.Name, 'Clamp')) and
       (not Func.IsExtern) and (Func.GenericParams.Count = 0) and (Func.GenericParam = '') then
    begin
      ParamListStr := '';
      for J := 0 to Func.Params.Count - 1 do
      begin
        Param := TASTParam(Func.Params[J]);
        ModStr := '';
        if Param.Ownership in [owMutBorrow, owOut] then ModStr := '*';
        ParamListStr := ParamListStr + Format('%s %s%s', [EmitTypeRef(Param.TypeName), ModStr, Param.Name]);
        if J < Func.Params.Count - 1 then ParamListStr := ParamListStr + ', ';
      end;
      if ParamListStr = '' then ParamListStr := 'void';
      ExportPrefix := '';
      if FFreestanding and FAsUnit and (not Func.IsPublic) and (not Func.IsExport) and (Func.InlineMode <> 'always') then
        ExportPrefix := 'static ';
      if Func.InlineMode = 'always' then ExportPrefix := ExportPrefix + 'static inline __attribute__((always_inline)) '
      else if Func.InlineMode = 'never' then ExportPrefix := ExportPrefix + '__attribute__((noinline)) ';
      if Func.IsCold then ExportPrefix := ExportPrefix + '__attribute__((cold)) ';
      if Func.IsNoReturn then ExportPrefix := ExportPrefix + '__attribute__((noreturn)) ';
      if Func.IsNaked then ExportPrefix := ExportPrefix + '__attribute__((naked)) ';
      ModStr := BuildCAttributes(False, Func.AlignBytes, Func.SectionName);
      if ModStr <> '' then ExportPrefix := ExportPrefix + ModStr + ' ';
      if Func.IsExport then
        ExportPrefix := ExportPrefix + 'DELSAFE_EXPORT ';
      if Func.IsExport and SameText(Func.ExportAbi, 'stdcall') then
        CallConvStr := 'DELSAFE_STDCALL '
      else
        CallConvStr := '';
      if Func.IsAsync then
        ModStr := Format('%s%s %s%s(%s)', [ExportPrefix, EmitTypeRef('Task<' + Func.ReturnType + '>'), CallConvStr, CFuncName(Func), ParamListStr])
      else if (Func.ReturnType = 'Void') or (Func.ReturnType = '') then
        ModStr := Format('%svoid %s%s(%s)', [ExportPrefix, CallConvStr, CFuncName(Func), ParamListStr])
      else
        ModStr := Format('%s%s %s%s(%s)', [ExportPrefix, EmitTypeRef(Func.ReturnType), CallConvStr, CFuncName(Func), ParamListStr]);
      if Func.LinkName <> '' then
        FuncProtos[I] := Format('#ifdef __APPLE__'#10'%s __asm__("_%s");'#10'#else'#10'%s __asm__("%s");'#10'#endif', [ModStr, Func.LinkName, ModStr, Func.LinkName])
      else
        FuncProtos[I] := ModStr + ';';
    end;
    FOutput.Clear;
    FIndent := 0;
    if not (FFreestanding and FAsUnit and Func.IsExtern and Func.IsPublic) then
      EmitFunction(Func);
    FuncBodies[I] := FOutput.Text;
    if FFreestanding and FAsUnit then
      FuncUsed[I] := (Func.SourceModule = '') and (not Func.IsInterfaceDecl) and (not (Func.IsExtern and Func.IsPublic))
    else
      FuncUsed[I] := KeepAll or (Func.SourceModule = '') or Func.IsExport;
  end;

  FOutput.Clear;
  FIndent := 0;
  EmitMapRuntimeDecls(MapTags, MapKeys, MapVals, False);
  EmitMapRuntimeHelpers(MapTags, MapKeys, MapVals);
  MapText := FOutput.Text;

  FOutput.Clear;
  FIndent := 0;
  EmitFnRuntimeHelpers;
  EmitChanRuntimeHelpers(OptTags, OptInners);
  EmitLambdaAndThunkDecls(False);
  EmitSpawnDecls(False);
  FnHelperText := FOutput.Text;

  FOutput.Clear;
  FIndent := 0;
  if Assigned(AModule.ProgramBlock) then
    EmitProgramBlock(AModule.ProgramBlock)
  else
  begin
    if AModule.ModuleVars.Count > 0 then
    begin
      for I := 0 to AModule.ModuleVars.Count - 1 do
        if Assigned(TASTVarDecl(AModule.ModuleVars[I]).InitialExpr) then
          Emit(EmitExpr(TASTVarDecl(AModule.ModuleVars[I]).InitialExpr) + ';');
    end;
    if AModule.InitBody.Count > 0 then
      EmitStmtList(AModule.InitBody);
    if AModule.FiniBody.Count > 0 then
      EmitStmtList(AModule.FiniBody);
  end;
  ProgText := FOutput.Text;

  ReachText := ProgText + #10 + MapText + #10 + FnHelperText;
  for I := 0 to AModule.Constants.Count - 1 do
    if ConstUsed[I] then ReachText := ReachText + #10 + ConstBodies[I];
  for I := 0 to AModule.ModuleVars.Count - 1 do
    ReachText := ReachText + #10 + EmitTypeRef(TASTVarDecl(AModule.ModuleVars[I]).TypeName) + ' ' + TASTVarDecl(AModule.ModuleVars[I]).Name;
  for I := 0 to AModule.Types.Count - 1 do
    if (TypeBodies[I] <> '') and TypeUsed[I] then ReachText := ReachText + #10 + TypeBodies[I];
  for I := 0 to AModule.Functions.Count - 1 do
    if FuncUsed[I] then ReachText := ReachText + #10 + FuncProtos[I] + #10 + FuncBodies[I];

  SetLength(OptUsed, OptTags.Count);
  for I := 0 to OptTags.Count - 1 do
    OptUsed[I] := KeepAll or (Pos('DelSafeOpt_' + OptTags[I], ReachText) > 0) or
      (Pos('DelSafeSome_' + OptTags[I], ReachText) > 0) or (Pos('DelSafeNone_' + OptTags[I], ReachText) > 0) or
      ((OptTags[I] = 'Int32') and (Pos('DelSafeTryStrToInt', ReachText) > 0)) or
      ((OptTags[I] = 'Float64') and (Pos('DelSafeTryStrToFloat', ReachText) > 0));

  SetLength(ResUsed, ResTags.Count);
  for I := 0 to ResTags.Count - 1 do
    ResUsed[I] := KeepAll or (Pos('DelSafeRes_' + ResTags[I], ReachText) > 0) or
      (Pos('DelSafeOk_' + ResTags[I], ReachText) > 0) or (Pos('DelSafeErr_' + ResTags[I], ReachText) > 0);

  if (not KeepAll) and (not (FFreestanding and FAsUnit)) then
  begin
    repeat
      Changed := False;
      for I := 0 to AModule.Functions.Count - 1 do
      begin
        Func := TASTFunction(AModule.Functions[I]);
        if (not FuncUsed[I]) and ((FuncBodies[I] <> '') or (FuncProtos[I] <> '')) and
           (Pos(CFuncName(Func), ReachText) > 0) then
        begin
          FuncUsed[I] := True;
          ReachText := ReachText + #10 + FuncProtos[I] + #10 + FuncBodies[I];
          Changed := True;
        end;
      end;
      for I := 0 to OptTags.Count - 1 do
      begin
        if (not OptUsed[I]) and ((Pos('DelSafeOpt_' + OptTags[I], ReachText) > 0) or
           (Pos('DelSafeSome_' + OptTags[I], ReachText) > 0) or (Pos('DelSafeNone_' + OptTags[I], ReachText) > 0) or
           ((OptTags[I] = 'Int32') and (Pos('DelSafeTryStrToInt', ReachText) > 0)) or
           ((OptTags[I] = 'Float64') and (Pos('DelSafeTryStrToFloat', ReachText) > 0))) then
        begin
          OptUsed[I] := True;
          ReachText := ReachText + #10 + EmitTypeRef(OptInners[I]);
          Changed := True;
        end;
      end;
      for I := 0 to ResTags.Count - 1 do
      begin
        if (not ResUsed[I]) and ((Pos('DelSafeRes_' + ResTags[I], ReachText) > 0) or
           (Pos('DelSafeOk_' + ResTags[I], ReachText) > 0) or (Pos('DelSafeErr_' + ResTags[I], ReachText) > 0)) then
        begin
          ResUsed[I] := True;
          ReachText := ReachText + #10 + EmitTypeRef(ResVals[I]) + ' ' + EmitTypeRef(ResErrs[I]);
          Changed := True;
        end;
      end;
      for I := 0 to AModule.Types.Count - 1 do
      begin
        if (not TypeUsed[I]) and (TypeNames[I] <> '') and
           (Pos(TypeNames[I], ReachText) > 0) then
        begin
          TypeUsed[I] := True;
          ReachText := ReachText + #10 + TypeBodies[I];
          Changed := True;
        end;
      end;
      for I := 0 to AModule.Constants.Count - 1 do
      begin
        ConstDecl := TASTConstDecl(AModule.Constants[I]);
        if (not ConstUsed[I]) and (Pos(ConstDecl.Name, ReachText) > 0) then
        begin
          ConstUsed[I] := True;
          ReachText := ReachText + #10 + ConstBodies[I];
          Changed := True;
        end;
      end;
    until not Changed;
  end;

  UsedOptCount := 0;
  for I := 0 to OptTags.Count - 1 do
    if OptUsed[I] then
    begin
      Inc(UsedOptCount);
      UOptTags.Add(OptTags[I]);
      UOptInners.Add(OptInners[I]);
    end;

  UsedResCount := 0;
  for I := 0 to ResTags.Count - 1 do
    if ResUsed[I] then
    begin
      Inc(UsedResCount);
      UResTags.Add(ResTags[I]);
      UResVals.Add(ResVals[I]);
      UResErrs.Add(ResErrs[I]);
    end;

  UsedConstCount := 0;
  for I := 0 to AModule.Constants.Count - 1 do
    if ConstUsed[I] then Inc(UsedConstCount);

  UsedTypeCount := 0;
  for I := 0 to AModule.Types.Count - 1 do
    if TypeUsed[I] and (TypeNames[I] <> '') then Inc(UsedTypeCount);

  NeedSockets := (Pos('DelSafeSocket', ReachText) > 0);
  NeedSignal := (Pos('DelSafeSignal', ReachText) > 0);
  NeedFileIO := (Pos('DelSafeFileExists', ReachText) > 0) or (Pos('DelSafeReadFile', ReachText) > 0) or
                (Pos('DelSafeWriteFile', ReachText) > 0) or (Pos('DelSafeCreateDir', ReachText) > 0) or
                (Pos('DelSafeRemoveDir', ReachText) > 0) or (Pos('DelSafeDeleteFile', ReachText) > 0) or
                (Pos('DelSafeDirExists', ReachText) > 0) or (Pos('DelSafeFileSize', ReachText) > 0) or
                (Pos('DelSafeListDir', ReachText) > 0) or (Pos('DelSafeCopyFile', ReachText) > 0) or
                (Pos('DelSafeRenameFile', ReachText) > 0) or (Pos('DelSafeReadFileBytes', ReachText) > 0) or
                (Pos('DelSafeWriteFileBytes', ReachText) > 0);
  NeedJson := (Pos('DelSafeJson', ReachText) > 0);
  NeedDyn := (Pos('DelSafeDyn', ReachText) > 0) or (Pos('DelSafeStrSplit', ReachText) > 0) or
             (Pos('DelSafeStrJoin', ReachText) > 0) or (Pos('DelSafeListDir', ReachText) > 0) or
             (Pos('DelSafeReadFileBytes', ReachText) > 0) or (Pos('DelSafeWriteFileBytes', ReachText) > 0) or
             (Pos('DelSafeOsRandomBytes', ReachText) > 0) or (Pos('DelSafeExecProcess', ReachText) > 0) or
             NeedSockets;
  NeedRaise := (Pos('DelSafeRaise', ReachText) > 0) or (Pos('g_delsafe_jmp_', ReachText) > 0);
  NeedTime := (Pos('DelSafeGetNanoseconds', ReachText) > 0) or (Pos('DelSafeSleepMs', ReachText) > 0) or
              (Pos('DelSafeGetUnixTimestampMs', ReachText) > 0) or (Pos('DelSafeGetLocalUtcOffsetSeconds', ReachText) > 0) or
              (Pos('DelSafePascalNow', ReachText) > 0) or (Pos('DelSafePascalGetTickCount64', ReachText) > 0) or
              (Pos('DelSafeRandomInt', ReachText) > 0) or (Pos('DelSafeRandomFloat', ReachText) > 0);
  NeedResult := (Pos('DelSafeResult', ReachText) > 0);
  NeedOption := (Pos('DelSafeOption', ReachText) > 0);
  NeedTask := (Pos('DelSafeTask', ReachText) > 0) or (FTaskTags.Count > 0) or (FChanTags.Count > 0) or (FSpawns.Count > 0);
  NeedSync := (Pos('DelSafeSync', ReachText) > 0) or (Pos('DelSafeOSMutex', ReachText) > 0) or (Pos('DelSafeThreadYield', ReachText) > 0);
  FNeedCliArgs := (Pos('DelSafeParamCount', ReachText) > 0) or (Pos('DelSafeParamStr', ReachText) > 0);

  FOutput.Clear;
  FIndent := 0;
  FLoopCounter := 0;
  FSuppressLineDirectives := False;
  ResetLineDirectiveState;

  Emit('// Code automatically generated by the DelSafe Compiler (delsafec)');
  if FFreestanding and FAsUnit then
  begin
    Emit('// Target: Bare-Metal C99 Unit (--freestanding)');
    Emit('#include "' + AModule.Name + '.h"');
    Emit('');
  end
  else if FFreestanding then
  begin
    Emit('// Target: Bare-Metal C99 (--freestanding)');
    Emit('#include <stdint.h>');
    Emit('#include <stdbool.h>');
    Emit('#include <stddef.h>');
    Emit('');
  end
  else
  begin
  Emit('// Target: C99 / GCC (MSYS2)');
  Emit('#if defined(__wasm__)');
  Emit('// WebAssembly Standalone Environment');
  Emit('typedef unsigned long size_t;');
  Emit('typedef signed char int8_t;');
  Emit('typedef unsigned char uint8_t;');
  Emit('typedef signed short int16_t;');
  Emit('typedef unsigned short uint16_t;');
  Emit('typedef signed int int32_t;');
  Emit('typedef unsigned int uint32_t;');
  Emit('typedef signed long long int64_t;');
  Emit('typedef unsigned long long uint64_t;');
  Emit('#define NULL ((void*)0)');
  Emit('#define true 1');
  Emit('#define false 0');
  Emit('typedef _Bool bool;');
  Emit('static unsigned char __wasm_heap[262144];');
  Emit('static unsigned long __wasm_heap_ptr = 0;');
  Emit('static inline void* malloc(size_t sz) {');
  Emit('    size_t aligned = (sz + 7) & ~(size_t)7;');
  Emit('    size_t total = aligned + 8;');
  Emit('    if (total < sz || total > sizeof(__wasm_heap) - __wasm_heap_ptr) return NULL;');
  Emit('    unsigned char* raw = &__wasm_heap[__wasm_heap_ptr];');
  Emit('    *(uint64_t*)raw = (uint64_t)sz;');
  Emit('    __wasm_heap_ptr += total;');
  Emit('    return (void*)(raw + 8);');
  Emit('}');
  Emit('static inline void* calloc(size_t n, size_t sz) {');
  Emit('    if (n != 0 && sz > sizeof(__wasm_heap) / n) return NULL;');
  Emit('    size_t total = n * sz;');
  Emit('    void* p = malloc(total);');
  Emit('    if (p) { unsigned char* d = (unsigned char*)p; for (size_t i = 0; i < total; i++) d[i] = 0; }');
  Emit('    return p;');
  Emit('}');
  Emit('static inline void* realloc(void* p, size_t sz) {');
  Emit('    if (!p) return malloc(sz);');
  Emit('    uint64_t old_sz = *(uint64_t*)((unsigned char*)p - 8);');
  Emit('    if (sz <= (size_t)old_sz) return p;');
  Emit('    void* np = malloc(sz);');
  Emit('    if (!np) return NULL;');
  Emit('    unsigned char* d = (unsigned char*)np; const unsigned char* s = (const unsigned char*)p;');
  Emit('    for (size_t i = 0; i < (size_t)old_sz; i++) d[i] = s[i];');
  Emit('    return np;');
  Emit('}');
  Emit('static inline void free(void* p) { (void)p; }');
  Emit('static inline size_t strlen(const char* s) {');
  Emit('    size_t l = 0; if (!s) return 0; while (s[l]) l++; return l;');
  Emit('}');
  Emit('static inline void* memcpy(void* dst, const void* src, size_t n) {');
  Emit('    char* d = (char*)dst; const char* s = (const char*)src;');
  Emit('    for (size_t i = 0; i < n; i++) d[i] = s[i]; return dst;');
  Emit('}');
  Emit('static inline void* memmove(void* dst, const void* src, size_t n) {');
  Emit('    char* d = (char*)dst; const char* s = (const char*)src;');
  Emit('    if (d < s) { for (size_t i = 0; i < n; i++) d[i] = s[i]; }');
  Emit('    else if (d > s) { for (size_t i = n; i > 0; i--) d[i - 1] = s[i - 1]; }');
  Emit('    return dst;');
  Emit('}');
  Emit('static inline void* memset(void* dst, int c, size_t n) {');
  Emit('    unsigned char* d = (unsigned char*)dst;');
  Emit('    for (size_t i = 0; i < n; i++) d[i] = (unsigned char)c; return dst;');
  Emit('}');
  Emit('static inline int strcmp(const char* a, const char* b) {');
  Emit('    if (a == b) return 0; if (!a) return -1; if (!b) return 1;');
  Emit('    while (*a && (*a == *b)) { a++; b++; }');
  Emit('    return (int)(unsigned char)(*a) - (int)(unsigned char)(*b);');
  Emit('}');
  Emit('static inline int strncmp(const char* a, const char* b, size_t n) {');
  Emit('    for (size_t i = 0; i < n; i++) {');
  Emit('        if (a[i] != b[i] || a[i] == 0) return (int)(unsigned char)a[i] - (int)(unsigned char)b[i];');
  Emit('    }');
  Emit('    return 0;');
  Emit('}');
  Emit('#ifndef fabs');
  Emit('static inline double fabs(double x) { return __builtin_fabs(x); }');
  Emit('#endif');
  Emit('#ifndef floor');
  Emit('static inline double floor(double x) { return __builtin_floor(x); }');
  Emit('#endif');
  Emit('#ifndef ceil');
  Emit('static inline double ceil(double x) { return __builtin_ceil(x); }');
  Emit('#endif');
  Emit('#ifndef sqrt');
  Emit('static inline double sqrt(double x) { return __builtin_sqrt(x); }');
  Emit('#endif');
  Emit('__attribute__((visibility("default"))) void* delsafe_wasm_alloc(size_t sz) { return malloc(sz); }');
  Emit('__attribute__((visibility("default"))) void delsafe_wasm_reset_heap(void) { __wasm_heap_ptr = 0; }');
  Emit('static inline int printf(const char* fmt, ...) { (void)fmt; return 0; }');
  Emit('typedef void FILE;');
  Emit('static FILE* const stderr = (FILE*)0;');
  Emit('#define fprintf(...) ((void)0)');
  Emit('static inline __attribute__((noreturn)) void exit(int code) { (void)code; __builtin_trap(); }');
  Emit('static inline __attribute__((noreturn)) void abort(void) { __builtin_trap(); }');
  Emit('int puts(const char* s) { (void)s; return 0; }');
  Emit('#define assert(x) ((void)0)');
  Emit('#else');
  Emit('#include <stdio.h>');
  Emit('#include <stdlib.h>');
  Emit('#include <stdint.h>');
  Emit('#include <stdbool.h>');
  Emit('#include <stddef.h>');
  Emit('#include <string.h>');
  Emit('#include <assert.h>');
  Emit('#include <math.h>');
  if NeedTime then Emit('#include <time.h>');
  if NeedSignal then Emit('#include <signal.h>');
  if NeedFileIO then Emit('#include <sys/stat.h>');
  if NeedRaise then Emit('#include <setjmp.h>');
  if NeedSockets or NeedFileIO or NeedTime or NeedTask or NeedSync or NeedSignal or
     (Pos('DelSafeOsRandomBytes', ReachText) > 0) or (Pos('DelSafeExecProcess', ReachText) > 0) or
     (Pos('DelSafeGetCwd', ReachText) > 0) or (Pos('DelSafeSetCwd', ReachText) > 0) or
     (Pos('DelSafeGetTempDir', ReachText) > 0) then
  begin
    Emit('#ifdef _WIN32');
    Emit('#define WIN32_LEAN_AND_MEAN');
    Emit('#define NOGDI');
    if NeedSockets then
    begin
      Emit('#include <winsock2.h>');
      Emit('#include <ws2tcpip.h>');
    end;
    Emit('#include <windows.h>');
    if NeedFileIO then
    begin
      Emit('#include <direct.h>');
      Emit('#include <io.h>');
    end;
    Emit('#undef Rectangle');
    if NeedSockets then Emit('typedef int socklen_t;');
    Emit('#else');
    if NeedSockets then
    begin
      Emit('#include <sys/socket.h>');
      Emit('#include <netinet/in.h>');
      Emit('#include <arpa/inet.h>');
    end;
    if NeedFileIO then
      Emit('#include <dirent.h>');
    if NeedTask or NeedSync then
    begin
      Emit('#include <pthread.h>');
      Emit('#include <sched.h>');
    end;
    if Pos('DelSafeExecProcess', ReachText) > 0 then
      Emit('#include <sys/wait.h>');
    if NeedSockets or (Pos('DelSafeExecProcess', ReachText) > 0) then
    begin
      Emit('#include <poll.h>');
      Emit('#include <errno.h>');
    end;
    if NeedSockets or (Pos('DelSafeOsRandomBytes', ReachText) > 0) or (Pos('DelSafeExecProcess', ReachText) > 0) then
      Emit('#include <fcntl.h>');
    Emit('#include <unistd.h>');
    Emit('#endif');
  end;
  Emit('#endif');
  Emit('');

  if NeedTask or NeedSync then
  begin
    Emit('// OS Concurrency & Synchronization Runtime');
    Emit('#if defined(__wasm__)');
    Emit('typedef void* DelSafeThreadHandle;');
    Emit('typedef int DelSafeOSMutex;');
    Emit('static inline void DelSafeOSMutexInit(DelSafeOSMutex* m) { *m = 0; }');
    Emit('static inline void DelSafeOSMutexLock(DelSafeOSMutex* m) { (void)m; }');
    Emit('static inline bool DelSafeOSMutexTryLock(DelSafeOSMutex* m) { (void)m; return true; }');
    Emit('static inline void DelSafeOSMutexUnlock(DelSafeOSMutex* m) { (void)m; }');
    Emit('static inline void DelSafeOSMutexDestroy(DelSafeOSMutex* m) { (void)m; }');
    Emit('static inline void DelSafeThreadYield(void) { }');
    Emit('#elif defined(_WIN32)');
    Emit('typedef HANDLE DelSafeThreadHandle;');
    Emit('typedef CRITICAL_SECTION DelSafeOSMutex;');
    Emit('static inline void DelSafeOSMutexInit(DelSafeOSMutex* m) { InitializeCriticalSection(m); }');
    Emit('static inline void DelSafeOSMutexLock(DelSafeOSMutex* m) { EnterCriticalSection(m); }');
    Emit('static inline bool DelSafeOSMutexTryLock(DelSafeOSMutex* m) { return TryEnterCriticalSection(m) != 0; }');
    Emit('static inline void DelSafeOSMutexUnlock(DelSafeOSMutex* m) { LeaveCriticalSection(m); }');
    Emit('static inline void DelSafeOSMutexDestroy(DelSafeOSMutex* m) { DeleteCriticalSection(m); }');
    Emit('static inline void DelSafeThreadYield(void) { SwitchToThread(); }');
    Emit('#else');
    Emit('typedef pthread_t DelSafeThreadHandle;');
    Emit('typedef pthread_mutex_t DelSafeOSMutex;');
    Emit('static inline void DelSafeOSMutexInit(DelSafeOSMutex* m) { pthread_mutex_init(m, NULL); }');
    Emit('static inline void DelSafeOSMutexLock(DelSafeOSMutex* m) { pthread_mutex_lock(m); }');
    Emit('static inline bool DelSafeOSMutexTryLock(DelSafeOSMutex* m) { return pthread_mutex_trylock(m) == 0; }');
    Emit('static inline void DelSafeOSMutexUnlock(DelSafeOSMutex* m) { pthread_mutex_unlock(m); }');
    Emit('static inline void DelSafeOSMutexDestroy(DelSafeOSMutex* m) { pthread_mutex_destroy(m); }');
    Emit('static inline void DelSafeThreadYield(void) { sched_yield(); }');
    Emit('#endif');
    Emit('');
  end;

  if Pos('DelSafeSync', ReachText) > 0 then
  begin
    Emit('// AtomicInt32 and Mutex OS Intrinsics (std/sync.dels)');
    Emit('static inline void* DelSafeSyncAtomicNew(int32_t v) {');
    Emit('    int32_t* p = (int32_t*)malloc(sizeof(int32_t));');
    Emit('    if (p) *p = v;');
    Emit('    return (void*)p;');
    Emit('}');
    Emit('static inline int32_t DelSafeSyncAtomicLoad(void* h) {');
    Emit('    if (!h) return 0;');
    Emit('#if defined(__wasm__)');
    Emit('    return *(volatile int32_t*)h;');
    Emit('#else');
    Emit('    return __atomic_load_n((int32_t*)h, __ATOMIC_SEQ_CST);');
    Emit('#endif');
    Emit('}');
    Emit('static inline void DelSafeSyncAtomicStore(void* h, int32_t v) {');
    Emit('    if (!h) return;');
    Emit('#if defined(__wasm__)');
    Emit('    *(volatile int32_t*)h = v;');
    Emit('#else');
    Emit('    __atomic_store_n((int32_t*)h, v, __ATOMIC_SEQ_CST);');
    Emit('#endif');
    Emit('}');
    Emit('static inline int32_t DelSafeSyncAtomicAdd(void* h, int32_t delta) {');
    Emit('    if (!h) return 0;');
    Emit('#if defined(__wasm__)');
    Emit('    *(volatile int32_t*)h += delta;');
    Emit('    return *(volatile int32_t*)h;');
    Emit('#else');
    Emit('    return __atomic_add_fetch((int32_t*)h, delta, __ATOMIC_SEQ_CST);');
    Emit('#endif');
    Emit('}');
    Emit('static inline bool DelSafeSyncAtomicCas(void* h, int32_t expected, int32_t desired) {');
    Emit('    if (!h) return false;');
    Emit('#if defined(__wasm__)');
    Emit('    if (*(volatile int32_t*)h == expected) { *(volatile int32_t*)h = desired; return true; }');
    Emit('    return false;');
    Emit('#else');
    Emit('    int32_t exp_val = expected;');
    Emit('    return __atomic_compare_exchange_n((int32_t*)h, &exp_val, desired, false, __ATOMIC_SEQ_CST, __ATOMIC_SEQ_CST);');
    Emit('#endif');
    Emit('}');
    Emit('static inline void DelSafeSyncAtomicFree(void* h) { if (h) free(h); }');
    Emit('static inline void* DelSafeSyncMutexNew(void) {');
    Emit('    DelSafeOSMutex* m = (DelSafeOSMutex*)malloc(sizeof(DelSafeOSMutex));');
    Emit('    if (m) DelSafeOSMutexInit(m);');
    Emit('    return (void*)m;');
    Emit('}');
    Emit('static inline void DelSafeSyncMutexLock(void* h) { if (h) DelSafeOSMutexLock((DelSafeOSMutex*)h); }');
    Emit('static inline bool DelSafeSyncMutexTryLock(void* h) { return h ? DelSafeOSMutexTryLock((DelSafeOSMutex*)h) : false; }');
    Emit('static inline void DelSafeSyncMutexUnlock(void* h) { if (h) DelSafeOSMutexUnlock((DelSafeOSMutex*)h); }');
    Emit('static inline void DelSafeSyncMutexFree(void* h) {');
    Emit('    if (h) { DelSafeOSMutexDestroy((DelSafeOSMutex*)h); free(h); }');
    Emit('}');
    Emit('');
  end;
  end; // not FFreestanding

  Emit('#ifndef DELSAFE_BITPACKED');
  Emit('#if defined(_WIN32) && defined(__GNUC__) && !defined(__clang__)');
  Emit('  #define DELSAFE_BITPACKED __attribute__((packed, gcc_struct))');
  Emit('#elif defined(__GNUC__) || defined(__clang__)');
  Emit('  #define DELSAFE_BITPACKED __attribute__((packed))');
  Emit('#else');
  Emit('  #define DELSAFE_BITPACKED');
  Emit('#endif');
  Emit('#endif');
  Emit('');

  if (not (FFreestanding and FAsUnit)) and (HasExports or (Pos('DELSAFE_EXPORT', ReachText) > 0)) then
  begin
    if FFreestanding then
    begin
      Emit('#ifndef DELSAFE_EXPORT');
      Emit('#if defined(__ELF__) || defined(__wasm__) || !defined(_WIN32)');
      Emit('  #define DELSAFE_EXPORT __attribute__((visibility("default")))');
      Emit('#else');
      Emit('  #define DELSAFE_EXPORT __declspec(dllexport)');
      Emit('#endif');
      Emit('#endif');
      Emit('');
    end
    else
    begin
      Emit('#if defined(__wasm__)');
      Emit('  #define DELSAFE_EXPORT __attribute__((visibility("default")))');
      Emit('#elif defined(_WIN32) || defined(__CYGWIN__)');
      Emit('  #define DELSAFE_EXPORT __declspec(dllexport)');
      Emit('#else');
      Emit('  #define DELSAFE_EXPORT __attribute__((visibility("default")))');
      Emit('#endif');
      Emit('');
    end;
  end;

  if (not (FFreestanding and FAsUnit)) and (Pos('DELSAFE_STDCALL', ReachText) > 0) then
  begin
    Emit('#ifndef DELSAFE_STDCALL');
    Emit('#if defined(_WIN32) || defined(__CYGWIN__)');
    Emit('  #define DELSAFE_STDCALL __stdcall');
    Emit('#else');
    Emit('  #define DELSAFE_STDCALL');
    Emit('#endif');
    Emit('#endif');
    Emit('');
  end;

  // Additional C headers (import c)
  if (not (FFreestanding and FAsUnit)) and Assigned(AModule.CImports) then
  begin
    for I := 0 to AModule.CImports.Count - 1 do
    begin
      if (Pos('<', AModule.CImports[I]) = 1) or (Pos('"', AModule.CImports[I]) = 1) then
        Emit('#include ' + AModule.CImports[I])
      else
        Emit('#include "' + AModule.CImports[I] + '"');
    end;
    if AModule.CImports.Count > 0 then
      Emit('');
  end;

  if FFreestanding then
  begin
    HasLocalPanic := False;
    for I := 0 to AModule.Functions.Count - 1 do
    begin
      Func := TASTFunction(AModule.Functions[I]);
      if (Func.SourceModule = '') and (not Func.IsExtern) and (not Func.IsInterfaceDecl) and SameText(Func.Name, 'DelSafePanic') then
      begin
        HasLocalPanic := True;
        Break;
      end;
    end;
    NeedPanicExtern := (not HasLocalPanic) and ((Pos('DelSafePanic(', ReachText) > 0) or (FSpanTags.Count > 0) or (Pos('DelSafeChk', ReachText) > 0));
    if NeedPanicExtern then
    begin
      Emit('extern void DelSafePanic(const char* msg, const char* fileName, int32_t line);');
      Emit('');
    end;
  end;

  // Pascal compatibility helpers in the C backend (on demand)
  if Pos('DelSafePascalNow', ReachText) > 0 then
  begin
    Emit('static inline double DelSafePascalNow(void) {');
    Emit('#if defined(__wasm__)');
    Emit('    return 0.0;');
    Emit('#else');
    Emit('    return (double)time(NULL);');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;
  if Pos('DelSafePascalGetTickCount64', ReachText) > 0 then
  begin
    Emit('static inline uint64_t DelSafePascalGetTickCount64(void) {');
    Emit('#if defined(__wasm__)');
    Emit('    return 0;');
    Emit('#elif defined(_WIN32)');
    Emit('    return (uint64_t)GetTickCount64();');
    Emit('#else');
    Emit('    struct timespec ts;');
    Emit('    clock_gettime(CLOCK_MONOTONIC, &ts);');
    Emit('    return (uint64_t)(ts.tv_sec * 1000 + ts.tv_nsec / 1000000);');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  // DelSafe Runtime Helpers (on demand)
  if Pos('DelSafeCStrToString', ReachText) > 0 then
  begin
    Emit('static inline const char* DelSafeCStrToString(const char* p) {');
    Emit('    if (!p) return "";');
    Emit('    size_t len = strlen(p);');
    Emit('    char* res = (char*)malloc(len + 1);');
    Emit('    if (!res) return "";');
    Emit('    memcpy(res, p, len + 1);');
    Emit('    return res;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeStringAsCStr', ReachText) > 0 then
  begin
    Emit('static inline const char* DelSafeStringAsCStr(const char* s) {');
    Emit('    return s ? s : "";');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeStringConcat', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeStringConcat(const char* a, const char* b) {');
    Emit('    size_t la = a ? strlen(a) : 0;');
    Emit('    size_t lb = b ? strlen(b) : 0;');
    Emit('    char* res = (char*)malloc(la + lb + 1);');
    Emit('    if (la) memcpy(res, a, la);');
    Emit('    if (lb) memcpy(res + la, b, lb);');
    Emit('    res[la + lb] = ''\0'';');
    Emit('    return res;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeCharAt', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeCharAt(const char* s, uint32_t index) {');
    Emit('    uint32_t slen = s ? (uint32_t)strlen(s) : 0;');
    Emit('    char* res = (char*)malloc(2);');
    Emit('    if (index < slen) { res[0] = s[index]; res[1] = ''\0''; }');
    Emit('    else { res[0] = ''\0''; }');
    Emit('    return res;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeByteAt', ReachText) > 0 then
  begin
    Emit('static inline int32_t DelSafeByteAt(const char* s, int32_t index) {');
    Emit('    if (!s || index < 0) return 0;');
    Emit('    int32_t slen = (int32_t)strlen(s);');
    Emit('    if (index >= slen) return 0;');
    Emit('    return (int32_t)(unsigned char)s[index];');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeCharFromByte', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeCharFromByte(int32_t b) {');
    Emit('    if (b <= 0 || b > 255) { char* e = (char*)malloc(1); if (e) e[0] = ''\0''; return e; }');
    Emit('    char* res = (char*)malloc(2);');
    Emit('    if (res) { res[0] = (char)b; res[1] = ''\0''; }');
    Emit('    return res;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeSubstring', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeSubstring(const char* s, uint32_t start, uint32_t len) {');
    Emit('    uint32_t slen = s ? (uint32_t)strlen(s) : 0;');
    Emit('    if (start >= slen) {');
    Emit('        char* empty = (char*)malloc(1);');
    Emit('        empty[0] = ''\0'';');
    Emit('        return empty;');
    Emit('    }');
    Emit('    if (start + len > slen) len = slen - start;');
    Emit('    char* res = (char*)malloc(len + 1);');
    Emit('    memcpy(res, s + start, len);');
    Emit('    res[len] = ''\0'';');
    Emit('    return res;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeStrTrim', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeStrTrim(const char* s) {');
    Emit('    if (!s) { char* e = (char*)malloc(1); e[0] = ''\0''; return e; }');
    Emit('    size_t start = 0; size_t len = strlen(s);');
    Emit('    while (start < len && (s[start] == '' '' || s[start] == ''\t'' || s[start] == ''\n'' || s[start] == ''\r'')) start++;');
    Emit('    while (len > start && (s[len - 1] == '' '' || s[len - 1] == ''\t'' || s[len - 1] == ''\n'' || s[len - 1] == ''\r'')) len--;');
    Emit('    size_t out_len = len - start;');
    Emit('    char* res = (char*)malloc(out_len + 1);');
    Emit('    if (out_len > 0) memcpy(res, s + start, out_len);');
    Emit('    res[out_len] = ''\0'';');
    Emit('    return res;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeUpperCase', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeUpperCase(const char* s) {');
    Emit('    if (!s) { char* e = (char*)malloc(1); e[0] = ''\0''; return e; }');
    Emit('    size_t len = strlen(s);');
    Emit('    char* res = (char*)malloc(len + 1);');
    Emit('    for (size_t i = 0; i < len; i++) {');
    Emit('        char c = s[i];');
    Emit('        res[i] = (c >= ''a'' && c <= ''z'') ? (char)(c - 32) : c;');
    Emit('    }');
    Emit('    res[len] = ''\0'';');
    Emit('    return res;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeLowerCase', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeLowerCase(const char* s) {');
    Emit('    if (!s) { char* e = (char*)malloc(1); e[0] = ''\0''; return e; }');
    Emit('    size_t len = strlen(s);');
    Emit('    char* res = (char*)malloc(len + 1);');
    Emit('    for (size_t i = 0; i < len; i++) {');
    Emit('        char c = s[i];');
    Emit('        res[i] = (c >= ''A'' && c <= ''Z'') ? (char)(c + 32) : c;');
    Emit('    }');
    Emit('    res[len] = ''\0'';');
    Emit('    return res;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeStartsWith', ReachText) > 0 then
  begin
    Emit('static inline bool DelSafeStartsWith(const char* s, const char* prefix) {');
    Emit('    if (!s || !prefix) return false;');
    Emit('    size_t sl = strlen(s), pl = strlen(prefix);');
    Emit('    if (pl > sl) return false;');
    Emit('    for (size_t i = 0; i < pl; i++) if (s[i] != prefix[i]) return false;');
    Emit('    return true;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeEndsWith', ReachText) > 0 then
  begin
    Emit('static inline bool DelSafeEndsWith(const char* s, const char* suffix) {');
    Emit('    if (!s || !suffix) return false;');
    Emit('    size_t sl = strlen(s), sufl = strlen(suffix);');
    Emit('    if (sufl > sl) return false;');
    Emit('    for (size_t i = 0; i < sufl; i++) if (s[sl - sufl + i] != suffix[i]) return false;');
    Emit('    return true;');
    Emit('}');
    Emit('');
  end;

  if (Pos('DelSafeStrIndexOf', ReachText) > 0) or (Pos('DelSafeStrContains', ReachText) > 0) then
  begin
    Emit('static inline int32_t DelSafeStrIndexOf(const char* s, const char* sub) {');
    Emit('    if (!s || !sub) return -1;');
    Emit('    size_t sl = strlen(s), subl = strlen(sub);');
    Emit('    if (subl == 0) return 0;');
    Emit('    if (subl > sl) return -1;');
    Emit('    for (size_t i = 0; i <= sl - subl; i++) {');
    Emit('        bool ok = true;');
    Emit('        for (size_t j = 0; j < subl; j++) {');
    Emit('            if (s[i + j] != sub[j]) { ok = false; break; }');
    Emit('        }');
    Emit('        if (ok) return (int32_t)i;');
    Emit('    }');
    Emit('    return -1;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeStrContains', ReachText) > 0 then
  begin
    Emit('static inline bool DelSafeStrContains(const char* s, const char* sub) {');
    Emit('    return DelSafeStrIndexOf(s, sub) >= 0;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeStrReplace', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeStrReplace(const char* s, const char* old_s, const char* new_s) {');
    Emit('    if (!s) { char* e = (char*)malloc(1); e[0] = ''\0''; return e; }');
    Emit('    size_t sl = strlen(s);');
    Emit('    if (!old_s || old_s[0] == ''\0'') {');
    Emit('        char* cp = (char*)malloc(sl + 1); memcpy(cp, s, sl + 1); return cp;');
    Emit('    }');
    Emit('    const char* rep = new_s ? new_s : "";');
    Emit('    size_t oldl = strlen(old_s), repl = strlen(rep), count = 0;');
    Emit('    for (size_t i = 0; i + oldl <= sl; ) {');
    Emit('        bool m = true;');
    Emit('        for (size_t j = 0; j < oldl; j++) if (s[i + j] != old_s[j]) { m = false; break; }');
    Emit('        if (m) { count++; i += oldl; } else i++;');
    Emit('    }');
    Emit('    size_t out_len = sl + count * repl - count * oldl;');
    Emit('    char* res = (char*)malloc(out_len + 1);');
    Emit('    size_t pos = 0;');
    Emit('    for (size_t i = 0; i < sl; ) {');
    Emit('        bool m = (i + oldl <= sl);');
    Emit('        if (m) for (size_t j = 0; j < oldl; j++) if (s[i + j] != old_s[j]) { m = false; break; }');
    Emit('        if (m) { if (repl > 0) { memcpy(res + pos, rep, repl); pos += repl; } i += oldl; }');
    Emit('        else { res[pos++] = s[i++]; }');
    Emit('    }');
    Emit('    res[pos] = ''\0'';');
    Emit('    return res;');
    Emit('}');
    Emit('');
  end;

  if NeedFileIO then
  begin
    Emit('#if defined(__wasm__)');
    Emit('static inline bool DelSafeFileExists(const char* path) { (void)path; return false; }');
    Emit('static inline char* DelSafeReadFile(const char* path) { (void)path; char* empty = (char*)malloc(1); if (empty) empty[0] = ''\0''; return empty; }');
    Emit('static inline bool DelSafeWriteFile(const char* path, const char* content) { (void)path; (void)content; return false; }');
    Emit('static inline bool DelSafeCreateDir(const char* path) { (void)path; return false; }');
    Emit('static inline bool DelSafeRemoveDir(const char* path) { (void)path; return false; }');
    Emit('static inline bool DelSafeDeleteFile(const char* path) { (void)path; return false; }');
    Emit('static inline bool DelSafeDirExists(const char* path) { (void)path; return false; }');
    Emit('static inline int64_t DelSafeFileSize(const char* path) { (void)path; return -1; }');
    Emit('#else');
    Emit('static inline bool DelSafeFileExists(const char* path) {');
    Emit('    FILE* f = fopen(path, "rb");');
    Emit('    if (f) { fclose(f); return true; }');
    Emit('    return false;');
    Emit('}');
    Emit('');
    Emit('static inline char* DelSafeReadFile(const char* path) {');
    Emit('    FILE* f = fopen(path, "rb");');
    Emit('    if (!f) { char* empty = (char*)malloc(1); empty[0] = ''\0''; return empty; }');
    Emit('    fseek(f, 0, SEEK_END);');
    Emit('    long sz = ftell(f);');
    Emit('    fseek(f, 0, SEEK_SET);');
    Emit('    char* buf = (char*)malloc(sz + 1);');
    Emit('    size_t read_bytes = fread(buf, 1, sz, f);');
    Emit('    buf[read_bytes] = ''\0'';');
    Emit('    fclose(f);');
    Emit('    return buf;');
    Emit('}');
    Emit('');
    Emit('static inline bool DelSafeWriteFile(const char* path, const char* content) {');
    Emit('    FILE* f = fopen(path, "wb");');
    Emit('    if (!f) return false;');
    Emit('    if (content) fputs(content, f);');
    Emit('    fclose(f);');
    Emit('    return true;');
    Emit('}');
    Emit('');
    Emit('static inline bool DelSafeCreateDir(const char* path) {');
    Emit('#ifdef _WIN32');
    Emit('    return _mkdir(path) == 0;');
    Emit('#else');
    Emit('    return mkdir(path, 0755) == 0;');
    Emit('#endif');
    Emit('}');
    Emit('');
    Emit('static inline bool DelSafeRemoveDir(const char* path) {');
    Emit('#ifdef _WIN32');
    Emit('    return _rmdir(path) == 0;');
    Emit('#else');
    Emit('    return rmdir(path) == 0;');
    Emit('#endif');
    Emit('}');
    Emit('');
    Emit('static inline bool DelSafeDeleteFile(const char* path) {');
    Emit('    return remove(path) == 0;');
    Emit('}');
    Emit('');
    Emit('static inline bool DelSafeDirExists(const char* path) {');
    Emit('#ifdef _WIN32');
    Emit('    DWORD attr = GetFileAttributesA(path);');
    Emit('    return (attr != INVALID_FILE_ATTRIBUTES) && ((attr & FILE_ATTRIBUTE_DIRECTORY) != 0);');
    Emit('#else');
    Emit('    struct stat st;');
    Emit('    if (stat(path, &st) == 0 && S_ISDIR(st.st_mode)) return true;');
    Emit('    return false;');
    Emit('#endif');
    Emit('}');
    Emit('');
    Emit('static inline int64_t DelSafeFileSize(const char* path) {');
    Emit('#ifdef _WIN32');
    Emit('    struct _stat64 st;');
    Emit('    if (_stat64(path, &st) == 0) return (int64_t)st.st_size;');
    Emit('    return -1;');
    Emit('#else');
    Emit('    struct stat st;');
    Emit('    if (stat(path, &st) == 0) return (int64_t)st.st_size;');
    Emit('    return -1;');
    Emit('#endif');
    Emit('}');
    Emit('#endif');
    Emit('');
  end;

  if Pos('DelSafeGetNanoseconds', ReachText) > 0 then
  begin
    Emit('static inline uint64_t DelSafeGetNanoseconds(void) {');
    Emit('#if defined(__wasm__)');
    Emit('    return 0;');
    Emit('#elif defined(_WIN32)');
    Emit('    LARGE_INTEGER freq, count;');
    Emit('    QueryPerformanceFrequency(&freq);');
    Emit('    QueryPerformanceCounter(&count);');
    Emit('    if (freq.QuadPart > 0) {');
    Emit('        return (uint64_t)((count.QuadPart * 1000000000ULL) / freq.QuadPart);');
    Emit('    }');
    Emit('    return (uint64_t)GetTickCount64() * 1000000ULL;');
    Emit('#else');
    Emit('    struct timespec ts;');
    Emit('    clock_gettime(CLOCK_MONOTONIC, &ts);');
    Emit('    return (uint64_t)ts.tv_sec * 1000000000ULL + (uint64_t)ts.tv_nsec;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeGetUnixTimestampMs', ReachText) > 0 then
  begin
    Emit('static inline int64_t DelSafeGetUnixTimestampMs(void) {');
    Emit('#if defined(__wasm__)');
    Emit('    return 0;');
    Emit('#elif defined(_WIN32)');
    Emit('    FILETIME ft;');
    Emit('    GetSystemTimeAsFileTime(&ft);');
    Emit('    ULARGE_INTEGER uli;');
    Emit('    uli.LowPart = ft.dwLowDateTime;');
    Emit('    uli.HighPart = ft.dwHighDateTime;');
    Emit('    return (int64_t)((uli.QuadPart - 116444736000000000ULL) / 10000ULL);');
    Emit('#else');
    Emit('    struct timespec ts;');
    Emit('    clock_gettime(CLOCK_REALTIME, &ts);');
    Emit('    return (int64_t)ts.tv_sec * 1000LL + (int64_t)(ts.tv_nsec / 1000000LL);');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeGetLocalUtcOffsetSeconds', ReachText) > 0 then
  begin
    Emit('static inline int32_t DelSafeGetLocalUtcOffsetSeconds(void) {');
    Emit('#if defined(__wasm__)');
    Emit('    return 0;');
    Emit('#elif defined(_WIN32)');
    Emit('    TIME_ZONE_INFORMATION tzi;');
    Emit('    DWORD r = GetTimeZoneInformation(&tzi);');
    Emit('    LONG bias = tzi.Bias;');
    Emit('    if (r == TIME_ZONE_ID_DAYLIGHT) bias += tzi.DaylightBias;');
    Emit('    else if (r == TIME_ZONE_ID_STANDARD) bias += tzi.StandardBias;');
    Emit('    return (int32_t)(-bias * 60);');
    Emit('#else');
    Emit('    time_t now_t = time(NULL);');
    Emit('    struct tm lt, gt;');
    Emit('    localtime_r(&now_t, &lt);');
    Emit('    gmtime_r(&now_t, &gt);');
    Emit('    int64_t y1 = (int64_t)lt.tm_year + 1900; int64_t m1 = (int64_t)lt.tm_mon + 1; int64_t d1 = (int64_t)lt.tm_mday;');
    Emit('    y1 -= (m1 <= 2 ? 1 : 0);');
    Emit('    int64_t era1 = (y1 >= 0 ? y1 : y1 - 399) / 400; int64_t yoe1 = y1 - era1 * 400;');
    Emit('    int64_t doy1 = (153 * (m1 + (m1 > 2 ? -3 : 9)) + 2) / 5 + d1 - 1;');
    Emit('    int64_t doe1 = yoe1 * 365 + yoe1 / 4 - yoe1 / 100 + doy1;');
    Emit('    int64_t ld = era1 * 146097 + doe1 - 719468;');
    Emit('    int64_t y2 = (int64_t)gt.tm_year + 1900; int64_t m2 = (int64_t)gt.tm_mon + 1; int64_t d2 = (int64_t)gt.tm_mday;');
    Emit('    y2 -= (m2 <= 2 ? 1 : 0);');
    Emit('    int64_t era2 = (y2 >= 0 ? y2 : y2 - 399) / 400; int64_t yoe2 = y2 - era2 * 400;');
    Emit('    int64_t doy2 = (153 * (m2 + (m2 > 2 ? -3 : 9)) + 2) / 5 + d2 - 1;');
    Emit('    int64_t doe2 = yoe2 * 365 + yoe2 / 4 - yoe2 / 100 + doy2;');
    Emit('    int64_t gd = era2 * 146097 + doe2 - 719468;');
    Emit('    int64_t diff_s = (ld - gd) * 86400LL + (int64_t)(lt.tm_hour - gt.tm_hour) * 3600LL + (int64_t)(lt.tm_min - gt.tm_min) * 60LL + (int64_t)(lt.tm_sec - gt.tm_sec);');
    Emit('    return (int32_t)diff_s;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeSleepMs', ReachText) > 0 then
  begin
    Emit('static inline void DelSafeSleepMs(uint32_t ms) {');
    Emit('#if defined(__wasm__)');
    Emit('    (void)ms;');
    Emit('#elif defined(_WIN32)');
    Emit('    Sleep(ms);');
    Emit('#else');
    Emit('    usleep((useconds_t)ms * 1000);');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeIntToStr', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeIntToStr(int64_t val) {');
    Emit('#if defined(__wasm__)');
    Emit('    char* buf = (char*)malloc(32);');
    Emit('    if (!buf) return (char*)"";');
    Emit('    int idx = 0;');
    Emit('    uint64_t uval;');
    Emit('    if (val < 0) { buf[idx++] = ''-''; uval = (uint64_t)(-val); } else uval = (uint64_t)val;');
    Emit('    char tmp[32]; int t = 0;');
    Emit('    do { tmp[t++] = ''0'' + (uval % 10); uval /= 10; } while (uval > 0);');
    Emit('    while (t > 0) buf[idx++] = tmp[--t];');
    Emit('    buf[idx] = ''\0'';');
    Emit('    return buf;');
    Emit('#else');
    Emit('    char* buf = (char*)malloc(32);');
    Emit('    snprintf(buf, 32, "%lld", (long long)val);');
    Emit('    return buf;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeCharToStr', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeCharToStr(char c) {');
    Emit('    char* buf = (char*)malloc(2);');
    Emit('    buf[0] = c; buf[1] = ''\0'';');
    Emit('    return buf;');
    Emit('}');
    Emit('');
  end;

  if NeedDyn then
  begin
    Emit('typedef struct {');
    Emit('    size_t len;');
    Emit('    size_t cap;');
    Emit('    size_t shared;');
    Emit('} DelSafeDynHeader;');
    Emit('');
    Emit('static inline void* DelSafeDynShare(void* arr) {');
    Emit('    if (arr) ((DelSafeDynHeader*)arr - 1)->shared = 1;');
    Emit('    return arr;');
    Emit('}');
    Emit('');
    Emit('static inline size_t DelSafeDynLen(const void* arr) {');
    Emit('    if (!arr) return 0;');
    Emit('    return ((const DelSafeDynHeader*)arr - 1)->len;');
    Emit('}');
    Emit('');
    Emit('static inline void* DelSafeDynSetLength(void* arr, size_t elem_size, size_t new_len) {');
    Emit('    DelSafeDynHeader* hdr = arr ? ((DelSafeDynHeader*)arr - 1) : NULL;');
    Emit('    size_t old_cap = hdr ? hdr->cap : 0;');
    Emit('    size_t old_len = hdr ? hdr->len : 0;');
    Emit('    if (!hdr || new_len == 0 || hdr->shared) {');
    Emit('        size_t new_cap = 8;');
    Emit('        while (new_cap < new_len) new_cap *= 2;');
    Emit('        DelSafeDynHeader* new_hdr = (DelSafeDynHeader*)malloc(sizeof(DelSafeDynHeader) + new_cap * elem_size);');
    Emit('        size_t copy_len = (hdr && new_len > 0) ? (new_len < old_len ? new_len : old_len) : 0;');
    Emit('        if (copy_len > 0) memcpy(new_hdr + 1, hdr + 1, copy_len * elem_size);');
    Emit('        if (new_len > copy_len) memset((char*)(new_hdr + 1) + copy_len * elem_size, 0, (new_len - copy_len) * elem_size);');
    Emit('        new_hdr->len = new_len;');
    Emit('        new_hdr->cap = new_cap;');
    Emit('        new_hdr->shared = 0;');
    Emit('        return (void*)(new_hdr + 1);');
    Emit('    }');
    Emit('    if (new_len > old_cap) {');
    Emit('        size_t new_cap = old_cap == 0 ? 8 : old_cap;');
    Emit('        while (new_cap < new_len) new_cap *= 2;');
    Emit('        DelSafeDynHeader* new_hdr = (DelSafeDynHeader*)realloc(hdr, sizeof(DelSafeDynHeader) + new_cap * elem_size);');
    Emit('        new_hdr->cap = new_cap;');
    Emit('        hdr = new_hdr;');
    Emit('    }');
    Emit('    if (new_len > old_len) {');
    Emit('        memset((char*)(hdr + 1) + old_len * elem_size, 0, (new_len - old_len) * elem_size);');
    Emit('    }');
    Emit('    hdr->len = new_len;');
    Emit('    return (void*)(hdr + 1);');
    Emit('}');
    Emit('');
    Emit('static inline void DelSafeDynFree(void* arr) {');
    Emit('    if (!arr) return;');
    Emit('    if (((DelSafeDynHeader*)arr - 1)->shared) return;');
    Emit('    free((DelSafeDynHeader*)arr - 1);');
    Emit('}');
    Emit('');
    if Pos('DelSafeDynDelete', ReachText) > 0 then
    begin
      Emit('static inline void* DelSafeDynDelete(void* arr, size_t elem_size, int64_t idx) {');
      Emit('    size_t n = DelSafeDynLen(arr);');
      Emit('    if (!arr || idx < 0 || (size_t)idx >= n) return arr;');
      Emit('    if (((DelSafeDynHeader*)arr - 1)->shared) arr = DelSafeDynSetLength(arr, elem_size, n);');
      Emit('    char* p = (char*)arr;');
      Emit('    size_t tail = (n - 1 - (size_t)idx) * elem_size;');
      Emit('    char* dst = p + (size_t)idx * elem_size;');
      Emit('    char* src = dst + elem_size;');
      Emit('    for (size_t i = 0; i < tail; i++) dst[i] = src[i];');
      Emit('    return DelSafeDynSetLength(arr, elem_size, n - 1);');
      Emit('}');
      Emit('');
    end;
    if Pos('DelSafeDynSlice', ReachText) > 0 then
    begin
      Emit('static inline void* DelSafeDynSlice(const void* arr, size_t elem_size, int64_t start, int64_t count) {');
      Emit('    size_t n = DelSafeDynLen(arr);');
      Emit('    if (!arr || count <= 0 || start >= (int64_t)n) {');
      Emit('        return DelSafeDynSetLength(NULL, elem_size, 0);');
      Emit('    }');
      Emit('    if (start < 0) { count += start; start = 0; }');
      Emit('    if (count <= 0) return DelSafeDynSetLength(NULL, elem_size, 0);');
      Emit('    size_t actual = (size_t)count;');
      Emit('    if ((size_t)start + actual > n) actual = n - (size_t)start;');
      Emit('    void* res = DelSafeDynSetLength(NULL, elem_size, actual);');
      Emit('    memcpy(res, (const char*)arr + (size_t)start * elem_size, actual * elem_size);');
      Emit('    return res;');
      Emit('}');
      Emit('');
    end;
  end;

  if NeedRaise then
  begin
    Emit('#if defined(__wasm__)');
    Emit('static inline void DelSafeRaise(const char* msg) { (void)msg; }');
    Emit('#else');
    Emit('static jmp_buf g_delsafe_jmp_stack[32];');
    Emit('static int g_delsafe_jmp_top = 0;');
    Emit('static const char* g_delsafe_last_exception = "";');
    Emit('static __attribute__((noinline, noreturn)) void DelSafeRaise(const char* msg) {');
    Emit('    g_delsafe_last_exception = msg ? msg : "Exception";');
    Emit('    if (g_delsafe_jmp_top > 0) {');
    Emit('        longjmp(g_delsafe_jmp_stack[--g_delsafe_jmp_top], 1);');
    Emit('    } else {');
    Emit('        fprintf(stderr, "Unhandled Exception: %s\n", g_delsafe_last_exception);');
    Emit('        exit(1);');
    Emit('    }');
    Emit('}');
    Emit('#endif');
    Emit('');
  end;

  if Pos('DelSafeFloatToStr', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeFloatToStr(double val) {');
    Emit('    char* buf = (char*)malloc(32);');
    Emit('    snprintf(buf, 32, "%g", val);');
    Emit('    return buf;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeBoolToStr', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeBoolToStr(bool val) {');
    Emit('    return val ? (char*)"true" : (char*)"false";');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeStrToInt', ReachText) > 0 then
  begin
    Emit('static inline int32_t DelSafeStrToInt(const char* s) {');
    Emit('#if defined(__wasm__)');
    Emit('    if (!s) return 0;');
    Emit('    int32_t res = 0; int sign = 1; size_t i = 0;');
    Emit('    if (s[0] == ''-'') { sign = -1; i = 1; }');
    Emit('    for (; s[i] >= ''0'' && s[i] <= ''9''; i++) { res = res * 10 + (s[i] - ''0''); }');
    Emit('    return res * sign;');
    Emit('#else');
    Emit('    if (!s) return 0;');
    Emit('    return (int32_t)atoi(s);');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if NeedJson then
  begin
    Emit('static inline char* DelSafeJsonExtractRaw(const char* json, const char* key) {');
    Emit('    if (!json || !key) { char* e = (char*)malloc(1); e[0] = ''\0''; return e; }');
    Emit('    size_t klen = strlen(key);');
    Emit('    size_t jlen = strlen(json);');
    Emit('    for (size_t i = 0; i + klen + 2 <= jlen; i++) {');
    Emit('        if (json[i] == ''"'' && strncmp(json + i + 1, key, klen) == 0 && json[i + 1 + klen] == ''"'') {');
    Emit('            size_t p = i + 2 + klen;');
    Emit('            while (p < jlen && (json[p] == '' '' || json[p] == ''\t'' || json[p] == ''\n'' || json[p] == ''\r'')) p++;');
    Emit('            if (p < jlen && json[p] == '':'') {');
    Emit('                p++;');
    Emit('                while (p < jlen && (json[p] == '' '' || json[p] == ''\t'' || json[p] == ''\n'' || json[p] == ''\r'')) p++;');
    Emit('                size_t start = p;');
    Emit('                if (p < jlen && json[p] == ''"'') {');
    Emit('                    p++;');
    Emit('                    while (p < jlen) {');
    Emit('                        if (json[p] == ''"'' && json[p - 1] != ''\\'') { p++; break; }');
    Emit('                        p++;');
    Emit('                    }');
    Emit('                } else if (p < jlen && json[p] == ''{'') {');
    Emit('                    int depth = 0;');
    Emit('                    bool in_str = false;');
    Emit('                    while (p < jlen) {');
    Emit('                        if (json[p] == ''"'' && (p == 0 || json[p - 1] != ''\\'')) in_str = !in_str;');
    Emit('                        else if (!in_str) {');
    Emit('                            if (json[p] == ''{'') depth++;');
    Emit('                            else if (json[p] == ''}'') { depth--; if (depth == 0) { p++; break; } }');
    Emit('                        }');
    Emit('                        p++;');
    Emit('                    }');
    Emit('                } else {');
    Emit('                    while (p < jlen && json[p] != '','' && json[p] != ''}'' && json[p] != '']'' &&');
    Emit('                           json[p] != '' '' && json[p] != ''\t'' && json[p] != ''\n'' && json[p] != ''\r'') p++;');
    Emit('                }');
    Emit('                size_t rlen = p - start;');
    Emit('                char* res = (char*)malloc(rlen + 1);');
    Emit('                if (rlen > 0) memcpy(res, json + start, rlen);');
    Emit('                res[rlen] = ''\0'';');
    Emit('                return res;');
    Emit('            }');
    Emit('        }');
    Emit('    }');
    Emit('    char* empty = (char*)malloc(1);');
    Emit('    empty[0] = ''\0'';');
    Emit('    return empty;');
    Emit('}');
    Emit('');
    Emit('static inline char* DelSafeJsonGetStr(const char* json, const char* key) {');
    Emit('    char* raw = DelSafeJsonExtractRaw(json, key);');
    Emit('    size_t len = strlen(raw);');
    Emit('    if (len >= 2 && raw[0] == ''"'' && raw[len - 1] == ''"'') {');
    Emit('        memmove(raw, raw + 1, len - 2);');
    Emit('        raw[len - 2] = ''\0'';');
    Emit('    }');
    Emit('    return raw;');
    Emit('}');
    Emit('');
    Emit('static inline int32_t DelSafeJsonGetInt(const char* json, const char* key) {');
    Emit('    char* raw = DelSafeJsonExtractRaw(json, key);');
    Emit('    int32_t val = raw[0] ? (int32_t)strtoll(raw, NULL, 10) : 0;');
    Emit('    free(raw);');
    Emit('    return val;');
    Emit('}');
    Emit('');
    Emit('static inline double DelSafeJsonGetFloat(const char* json, const char* key) {');
    Emit('    char* raw = DelSafeJsonExtractRaw(json, key);');
    Emit('    double val = raw[0] ? strtod(raw, NULL) : 0.0;');
    Emit('    free(raw);');
    Emit('    return val;');
    Emit('}');
    Emit('');
    Emit('static inline bool DelSafeJsonGetBool(const char* json, const char* key) {');
    Emit('    char* raw = DelSafeJsonExtractRaw(json, key);');
    Emit('    bool val = (strcmp(raw, "true") == 0);');
    Emit('    free(raw);');
    Emit('    return val;');
    Emit('}');
    Emit('');
    Emit('static inline char DelSafeJsonGetChar(const char* json, const char* key) {');
    Emit('    char* raw = DelSafeJsonGetStr(json, key);');
    Emit('    char c = raw[0];');
    Emit('    free(raw);');
    Emit('    return c;');
    Emit('}');
    Emit('');
    Emit('static inline bool DelSafeJsonHasValue(const char* json, const char* key) {');
    Emit('    char* raw = DelSafeJsonExtractRaw(json, key);');
    Emit('    bool ok = (raw[0] != ''\0'') && (strcmp(raw, "null") != 0);');
    Emit('    free(raw);');
    Emit('    return ok;');
    Emit('}');
    Emit('');
    Emit('static inline char* DelSafeJsonGetObj(const char* json, const char* key) {');
    Emit('    return DelSafeJsonExtractRaw(json, key);');
    Emit('}');
    Emit('');
  end;

  if FNeedCliArgs then
  begin
    Emit('// Command-Line Helpers');
    Emit('static int g_delsafe_argc = 0;');
    Emit('static char** g_delsafe_argv = NULL;');
    Emit('');
    Emit('static inline int32_t DelSafeParamCount(void) {');
    Emit('    return g_delsafe_argc > 0 ? (int32_t)(g_delsafe_argc - 1) : 0;');
    Emit('}');
    Emit('');
    Emit('static inline char* DelSafeParamStr(int32_t idx) {');
    Emit('    if (idx < 0 || idx >= g_delsafe_argc || !g_delsafe_argv) {');
    Emit('        char* empty = (char*)malloc(1);');
    Emit('        empty[0] = ''\0'';');
    Emit('        return empty;');
    Emit('    }');
    Emit('    size_t len = strlen(g_delsafe_argv[idx]);');
    Emit('    char* copy = (char*)malloc(len + 1);');
    Emit('    memcpy(copy, g_delsafe_argv[idx], len);');
    Emit('    copy[len] = ''\0'';');
    Emit('    return copy;');
    Emit('}');
    Emit('');
  end;

  if NeedSockets then
  begin
    Emit('// DelSafe Socket Helpers');
    Emit('#if defined(__wasm__)');
    Emit('static inline int32_t DelSafeSocketCreate(void) { return -1; }');
    Emit('static inline int32_t DelSafeSocketListen(uint16_t port, int32_t backlog) { (void)port; (void)backlog; return -1; }');
    Emit('static inline int32_t DelSafeSocketAccept(int32_t listen_fd) { (void)listen_fd; return -1; }');
    Emit('static inline int32_t DelSafeSocketConnect(const char* host, uint16_t port) { (void)host; (void)port; return -1; }');
    Emit('static inline int32_t DelSafeSocketSend(int32_t fd, const char* data) { (void)fd; (void)data; return 0; }');
    Emit('static inline char* DelSafeSocketRecv(int32_t fd, int32_t max_len) { (void)fd; (void)max_len; char* b = (char*)malloc(1); if (b) b[0] = ''\0''; return b; }');
    Emit('static inline void DelSafeSocketClose(int32_t fd) { (void)fd; }');
    Emit('static inline bool DelSafeSocketSetTimeout(int32_t fd, int32_t r, int32_t w) { (void)fd; (void)r; (void)w; return false; }');
    Emit('static inline char* DelSafeSocketPeerIP(int32_t fd) { (void)fd; char* b = (char*)malloc(10); if (b) memcpy(b, "127.0.0.1", 10); return b; }');
    Emit('static inline int32_t DelSafeSocketSendHex(int32_t fd, const char* h) { (void)fd; (void)h; return 0; }');
    Emit('static inline char* DelSafeSocketRecvHex(int32_t fd, int32_t m) { (void)fd; (void)m; char* b = (char*)malloc(1); if (b) b[0] = ''\0''; return b; }');
    Emit('static inline int32_t DelSafeSocketSendBytes(int32_t fd, const uint8_t* data) { (void)fd; (void)data; return -1; }');
    Emit('static inline uint8_t* DelSafeSocketRecvBytes(int32_t fd, int32_t max_len) { (void)fd; (void)max_len; return (uint8_t*)DelSafeDynSetLength(NULL, sizeof(uint8_t), 0); }');
    Emit('static inline int64_t DelSafeSocketSendFile(int32_t fd, const char* path) { (void)fd; (void)path; return -1; }');
    Emit('static inline bool DelSafeSocketSetNonBlocking(int32_t fd, bool non_blocking) { (void)fd; (void)non_blocking; return false; }');
    Emit('static inline int32_t DelSafeSocketPoll(int32_t fd, int32_t events, int32_t timeout_ms) { (void)fd; (void)events; (void)timeout_ms; return -1; }');
    Emit('static inline int32_t* DelSafeSocketPollMany(const int32_t* fds, const int32_t* events, int32_t timeout_ms) { (void)fds; (void)events; (void)timeout_ms; return (int32_t*)DelSafeDynSetLength(NULL, sizeof(int32_t), 0); }');
    Emit('#else');
    Emit('#ifdef _WIN32');
    Emit('static inline void DelSafeSocketInit(void) {');
    Emit('    static int wsa_init = 0;');
    Emit('    if (!wsa_init) {');
    Emit('        WSADATA wsa;');
    Emit('        WSAStartup(MAKEWORD(2, 2), &wsa);');
    Emit('        wsa_init = 1;');
    Emit('    }');
    Emit('}');
    Emit('#endif');
    Emit('');
    Emit('static inline int32_t DelSafeSocketCreate(void) {');
    Emit('#ifdef _WIN32');
    Emit('    DelSafeSocketInit();');
    Emit('#endif');
    Emit('    return (int32_t)socket(AF_INET, SOCK_STREAM, 0);');
    Emit('}');
    Emit('');
    Emit('static inline int32_t DelSafeSocketListen(uint16_t port, int32_t backlog) {');
    Emit('#ifdef _WIN32');
    Emit('    DelSafeSocketInit();');
    Emit('#endif');
    Emit('    int fd = socket(AF_INET, SOCK_STREAM, 0);');
    Emit('    if (fd < 0) return -1;');
    Emit('    int opt = 1;');
    Emit('    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, (const char*)&opt, sizeof(opt));');
    Emit('    struct sockaddr_in addr;');
    Emit('    memset(&addr, 0, sizeof(addr));');
    Emit('    addr.sin_family = AF_INET;');
    Emit('    addr.sin_port = htons(port);');
    Emit('    addr.sin_addr.s_addr = INADDR_ANY;');
    Emit('    if (bind(fd, (struct sockaddr*)&addr, sizeof(addr)) != 0) {');
    Emit('#ifdef _WIN32');
    Emit('        closesocket(fd);');
    Emit('#else');
    Emit('        close(fd);');
    Emit('#endif');
    Emit('        return -1;');
    Emit('    }');
    Emit('    if (listen(fd, backlog) != 0) {');
    Emit('#ifdef _WIN32');
    Emit('        closesocket(fd);');
    Emit('#else');
    Emit('        close(fd);');
    Emit('#endif');
    Emit('        return -1;');
    Emit('    }');
    Emit('    return (int32_t)fd;');
    Emit('}');
    Emit('');
    Emit('static inline int32_t DelSafeSocketAccept(int32_t listen_fd) {');
    Emit('    struct sockaddr_in addr;');
    Emit('    socklen_t len = sizeof(addr);');
    Emit('    int client_fd = accept(listen_fd, (struct sockaddr*)&addr, &len);');
    Emit('    return (int32_t)client_fd;');
    Emit('}');
    Emit('');
    Emit('static inline int32_t DelSafeSocketConnect(const char* host, uint16_t port) {');
    Emit('#ifdef _WIN32');
    Emit('    DelSafeSocketInit();');
    Emit('#endif');
    Emit('    int fd = socket(AF_INET, SOCK_STREAM, 0);');
    Emit('    if (fd < 0) return -1;');
    Emit('    struct sockaddr_in addr;');
    Emit('    memset(&addr, 0, sizeof(addr));');
    Emit('    addr.sin_family = AF_INET;');
    Emit('    addr.sin_port = htons(port);');
    Emit('    addr.sin_addr.s_addr = inet_addr(host ? host : "127.0.0.1");');
    Emit('    if (connect(fd, (struct sockaddr*)&addr, sizeof(addr)) != 0) {');
    Emit('#ifdef _WIN32');
    Emit('        closesocket(fd);');
    Emit('#else');
    Emit('        close(fd);');
    Emit('#endif');
    Emit('        return -1;');
    Emit('    }');
    Emit('    return (int32_t)fd;');
    Emit('}');
    Emit('');
    Emit('static inline int32_t DelSafeSocketSend(int32_t fd, const char* data) {');
    Emit('    if (fd < 0 || !data) return 0;');
    Emit('    size_t len = strlen(data);');
    Emit('    size_t off = 0;');
    Emit('    while (off < len) {');
    Emit('        int sent = send(fd, data + off, (int)(len - off), 0);');
    Emit('        if (sent <= 0) return (off > 0) ? (int32_t)off : -1;');
    Emit('        off += (size_t)sent;');
    Emit('    }');
    Emit('    return (int32_t)off;');
    Emit('}');
    Emit('');
    Emit('static inline char* DelSafeSocketRecv(int32_t fd, int32_t max_len) {');
    Emit('    if (max_len <= 0) max_len = 4096;');
    Emit('    char* buf = (char*)malloc(max_len + 1);');
    Emit('    int bytes = recv(fd, buf, max_len, 0);');
    Emit('    if (bytes > 0) {');
    Emit('        buf[bytes] = ''\0'';');
    Emit('        return buf;');
    Emit('    } else {');
    Emit('        buf[0] = ''\0'';');
    Emit('        return buf;');
    Emit('    }');
    Emit('}');
    Emit('');
    Emit('static inline void DelSafeSocketClose(int32_t fd) {');
    Emit('    if (fd >= 0) {');
    Emit('#ifdef _WIN32');
    Emit('        closesocket(fd);');
    Emit('#else');
    Emit('        close(fd);');
    Emit('#endif');
    Emit('    }');
    Emit('}');
    Emit('');
    Emit('static inline bool DelSafeSocketSetTimeout(int32_t fd, int32_t read_ms, int32_t write_ms) {');
    Emit('    if (fd < 0) return false;');
    Emit('    bool ok = true;');
    Emit('#ifdef _WIN32');
    Emit('    if (read_ms > 0) { DWORD tv = (DWORD)read_ms; if (setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, (const char*)&tv, sizeof(tv)) != 0) ok = false; }');
    Emit('    if (write_ms > 0) { DWORD tv = (DWORD)write_ms; if (setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, (const char*)&tv, sizeof(tv)) != 0) ok = false; }');
    Emit('#else');
    Emit('    if (read_ms > 0) { struct timeval tv; tv.tv_sec = read_ms / 1000; tv.tv_usec = (read_ms % 1000) * 1000; if (setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv)) != 0) ok = false; }');
    Emit('    if (write_ms > 0) { struct timeval tv; tv.tv_sec = write_ms / 1000; tv.tv_usec = (write_ms % 1000) * 1000; if (setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv)) != 0) ok = false; }');
    Emit('#endif');
    Emit('    return ok;');
    Emit('}');
    Emit('');
    Emit('static inline char* DelSafeSocketPeerIP(int32_t fd) {');
    Emit('    struct sockaddr_in addr;');
    Emit('    socklen_t len = sizeof(addr);');
    Emit('    memset(&addr, 0, sizeof(addr));');
    Emit('    if (fd >= 0 && getpeername(fd, (struct sockaddr*)&addr, &len) == 0) {');
    Emit('        const char* ip = inet_ntoa(addr.sin_addr);');
    Emit('        if (ip && ip[0]) {');
    Emit('            size_t l = strlen(ip);');
    Emit('            char* out = (char*)malloc(l + 1);');
    Emit('            if (out) { memcpy(out, ip, l + 1); return out; }');
    Emit('        }');
    Emit('    }');
    Emit('    char* def = (char*)malloc(10);');
    Emit('    if (def) memcpy(def, "127.0.0.1", 10);');
    Emit('    return def;');
    Emit('}');
    Emit('');
    Emit('static inline int32_t DelSafeSocketSendHex(int32_t fd, const char* hex_data) {');
    Emit('    if (fd < 0 || !hex_data) return 0;');
    Emit('    size_t hlen = strlen(hex_data);');
    Emit('    size_t blen = hlen / 2;');
    Emit('    if (blen == 0) return 0;');
    Emit('    uint8_t* buf = (uint8_t*)malloc(blen);');
    Emit('    if (!buf) return -1;');
    Emit('    for (size_t i = 0; i < blen; i++) {');
    Emit('        unsigned int v = 0;');
    Emit('        char c1 = hex_data[i * 2], c2 = hex_data[i * 2 + 1];');
    Emit('        unsigned int hi = (c1 >= ''0'' && c1 <= ''9'') ? (unsigned)(c1 - ''0'') : ((c1 >= ''a'' && c1 <= ''f'') ? (unsigned)(c1 - ''a'' + 10) : ((c1 >= ''A'' && c1 <= ''F'') ? (unsigned)(c1 - ''A'' + 10) : 0));');
    Emit('        unsigned int lo = (c2 >= ''0'' && c2 <= ''9'') ? (unsigned)(c2 - ''0'') : ((c2 >= ''a'' && c2 <= ''f'') ? (unsigned)(c2 - ''a'' + 10) : ((c2 >= ''A'' && c2 <= ''F'') ? (unsigned)(c2 - ''A'' + 10) : 0));');
    Emit('        v = (hi << 4) | lo;');
    Emit('        buf[i] = (uint8_t)v;');
    Emit('    }');
    Emit('    size_t off = 0;');
    Emit('    while (off < blen) {');
    Emit('        int32_t sent = (int32_t)send(fd, (const char*)(buf + off), (int)(blen - off), 0);');
    Emit('        if (sent <= 0) { free(buf); return (off > 0) ? (int32_t)off : -1; }');
    Emit('        off += (size_t)sent;');
    Emit('    }');
    Emit('    free(buf);');
    Emit('    return (int32_t)off;');
    Emit('}');
    Emit('');
    Emit('static inline char* DelSafeSocketRecvHex(int32_t fd, int32_t max_len) {');
    Emit('    if (fd < 0) { char* e = (char*)malloc(1); if (e) e[0] = ''\0''; return e; }');
    Emit('    if (max_len <= 0) max_len = 4096;');
    Emit('    uint8_t* buf = (uint8_t*)malloc((size_t)max_len);');
    Emit('    if (!buf) { char* e = (char*)malloc(1); if (e) e[0] = ''\0''; return e; }');
    Emit('    int bytes = recv(fd, (char*)buf, max_len, 0);');
    Emit('    if (bytes <= 0) { free(buf); char* e = (char*)malloc(1); if (e) e[0] = ''\0''; return e; }');
    Emit('    static const char hx[] = "0123456789abcdef";');
    Emit('    char* out = (char*)malloc((size_t)bytes * 2 + 1);');
    Emit('    if (out) {');
    Emit('        for (int i = 0; i < bytes; i++) {');
    Emit('            out[i * 2] = hx[(buf[i] >> 4) & 0xF];');
    Emit('            out[i * 2 + 1] = hx[buf[i] & 0xF];');
    Emit('        }');
    Emit('        out[bytes * 2] = ''\0'';');
    Emit('    }');
    Emit('    free(buf);');
    Emit('    return out;');
    Emit('}');
    Emit('');
    Emit('static inline int32_t DelSafeSocketSendBytes(int32_t fd, const uint8_t* data) {');
    Emit('    if (fd < 0) return -1;');
    Emit('    size_t n = DelSafeDynLen(data);');
    Emit('    if (n == 0) return 0;');
    Emit('    size_t off = 0;');
    Emit('    while (off < n) {');
    Emit('        int sent = send(fd, (const char*)(data + off), (int)(n - off), 0);');
    Emit('        if (sent <= 0) return (off > 0) ? (int32_t)off : -1;');
    Emit('        off += (size_t)sent;');
    Emit('    }');
    Emit('    return (int32_t)off;');
    Emit('}');
    Emit('');
    Emit('static inline uint8_t* DelSafeSocketRecvBytes(int32_t fd, int32_t max_len) {');
    Emit('    if (fd < 0) return (uint8_t*)DelSafeDynSetLength(NULL, sizeof(uint8_t), 0);');
    Emit('    if (max_len <= 0) max_len = 4096;');
    Emit('    uint8_t* res = (uint8_t*)DelSafeDynSetLength(NULL, sizeof(uint8_t), (size_t)max_len);');
    Emit('    int got = recv(fd, (char*)res, max_len, 0);');
    Emit('    if (got <= 0) return (uint8_t*)DelSafeDynSetLength(res, sizeof(uint8_t), 0);');
    Emit('    return (uint8_t*)DelSafeDynSetLength(res, sizeof(uint8_t), (size_t)got);');
    Emit('}');
    Emit('');
    Emit('static inline int64_t DelSafeSocketSendFile(int32_t fd, const char* path) {');
    Emit('    if (fd < 0 || !path || !path[0]) return -1;');
    Emit('    FILE* f = fopen(path, "rb");');
    Emit('    if (!f) return -1;');
    Emit('    uint8_t buf[65536];');
    Emit('    int64_t total = 0;');
    Emit('    size_t rd = 0;');
    Emit('    while ((rd = fread(buf, 1, sizeof(buf), f)) > 0) {');
    Emit('        size_t off = 0;');
    Emit('        while (off < rd) {');
    Emit('            int sent = send(fd, (const char*)(buf + off), (int)(rd - off), 0);');
    Emit('            if (sent <= 0) {');
    Emit('                fclose(f);');
    Emit('                return -1;');
    Emit('            }');
    Emit('            off += (size_t)sent;');
    Emit('            total += (int64_t)sent;');
    Emit('        }');
    Emit('    }');
    Emit('    fclose(f);');
    Emit('    return total;');
    Emit('}');
    Emit('');
    Emit('static inline bool DelSafeSocketSetNonBlocking(int32_t fd, bool non_blocking) {');
    Emit('    if (fd < 0) return false;');
    Emit('#ifdef _WIN32');
    Emit('    u_long mode = non_blocking ? 1UL : 0UL;');
    Emit('    return ioctlsocket((SOCKET)fd, FIONBIO, &mode) == 0;');
    Emit('#else');
    Emit('    int flags = fcntl(fd, F_GETFL, 0);');
    Emit('    if (flags < 0) return false;');
    Emit('    if (non_blocking) flags |= O_NONBLOCK; else flags &= ~O_NONBLOCK;');
    Emit('    return fcntl(fd, F_SETFL, flags) == 0;');
    Emit('#endif');
    Emit('}');
    Emit('');
    Emit('static inline int32_t DelSafeSocketPoll(int32_t fd, int32_t events, int32_t timeout_ms) {');
    Emit('    if (fd < 0) return -1;');
    Emit('#ifdef _WIN32');
    Emit('    fd_set rfds, wfds, efds;');
    Emit('    FD_ZERO(&rfds); FD_ZERO(&wfds); FD_ZERO(&efds);');
    Emit('    if (events & 1) FD_SET((SOCKET)fd, &rfds);');
    Emit('    if (events & 2) FD_SET((SOCKET)fd, &wfds);');
    Emit('    FD_SET((SOCKET)fd, &efds);');
    Emit('    struct timeval tv;');
    Emit('    struct timeval* ptv = NULL;');
    Emit('    if (timeout_ms >= 0) { tv.tv_sec = timeout_ms / 1000; tv.tv_usec = (timeout_ms % 1000) * 1000; ptv = &tv; }');
    Emit('    int rc = select(0, (events & 1) ? &rfds : NULL, (events & 2) ? &wfds : NULL, &efds, ptv);');
    Emit('    if (rc < 0) return -1;');
    Emit('    if (rc == 0) return 0;');
    Emit('    int32_t out = 0;');
    Emit('    if ((events & 1) && FD_ISSET((SOCKET)fd, &rfds)) out |= 1;');
    Emit('    if ((events & 2) && FD_ISSET((SOCKET)fd, &wfds)) out |= 2;');
    Emit('    if (FD_ISSET((SOCKET)fd, &efds)) out |= 4;');
    Emit('    return out;');
    Emit('#else');
    Emit('    struct pollfd pfd;');
    Emit('    pfd.fd = fd; pfd.events = 0; pfd.revents = 0;');
    Emit('    if (events & 1) pfd.events |= POLLIN;');
    Emit('    if (events & 2) pfd.events |= POLLOUT;');
    Emit('    int rc = poll(&pfd, 1, timeout_ms);');
    Emit('    if (rc < 0) return -1;');
    Emit('    if (rc == 0) return 0;');
    Emit('    int32_t out = 0;');
    Emit('    if (pfd.revents & POLLIN) out |= 1;');
    Emit('    if (pfd.revents & POLLOUT) out |= 2;');
    Emit('    if (pfd.revents & (POLLERR | POLLHUP | POLLNVAL)) out |= 4;');
    Emit('    return out;');
    Emit('#endif');
    Emit('}');
    Emit('');
    Emit('static inline int32_t* DelSafeSocketPollMany(const int32_t* fds, const int32_t* events, int32_t timeout_ms) {');
    Emit('    size_t n = DelSafeDynLen(fds);');
    Emit('    size_t ne = DelSafeDynLen(events);');
    Emit('    int32_t* res = (int32_t*)DelSafeDynSetLength(NULL, sizeof(int32_t), n);');
    Emit('    if (!res || n == 0) return res;');
    Emit('    for (size_t i = 0; i < n; i++) res[i] = 0;');
    Emit('#ifdef _WIN32');
    Emit('    size_t offset = 0;');
    Emit('    while (offset < n) {');
    Emit('        size_t chunk_end = offset + (size_t)FD_SETSIZE;');
    Emit('        if (chunk_end > n) chunk_end = n;');
    Emit('        fd_set rfds, wfds, efds;');
    Emit('        FD_ZERO(&rfds); FD_ZERO(&wfds); FD_ZERO(&efds);');
    Emit('        int has_r = 0, has_w = 0, has_e = 0;');
    Emit('        for (size_t i = offset; i < chunk_end; i++) {');
    Emit('            if (fds[i] >= 0) {');
    Emit('                int32_t ev = (i < ne) ? events[i] : 0;');
    Emit('                if (ev & 1) { FD_SET((SOCKET)fds[i], &rfds); has_r = 1; }');
    Emit('                if (ev & 2) { FD_SET((SOCKET)fds[i], &wfds); has_w = 1; }');
    Emit('                FD_SET((SOCKET)fds[i], &efds); has_e = 1;');
    Emit('            }');
    Emit('        }');
    Emit('        if (has_r || has_w || has_e) {');
    Emit('            int32_t c_timeout = (offset == 0) ? timeout_ms : 0;');
    Emit('            struct timeval tv; struct timeval* ptv = NULL;');
    Emit('            if (c_timeout >= 0) { tv.tv_sec = c_timeout / 1000; tv.tv_usec = (c_timeout % 1000) * 1000; ptv = &tv; }');
    Emit('            int rc = select(0, has_r ? &rfds : NULL, has_w ? &wfds : NULL, &efds, ptv);');
    Emit('            if (rc > 0) {');
    Emit('                for (size_t i = offset; i < chunk_end; i++) {');
    Emit('                    if (fds[i] >= 0) {');
    Emit('                        int32_t out = 0;');
    Emit('                        if (has_r && FD_ISSET((SOCKET)fds[i], &rfds)) out |= 1;');
    Emit('                        if (has_w && FD_ISSET((SOCKET)fds[i], &wfds)) out |= 2;');
    Emit('                        if (FD_ISSET((SOCKET)fds[i], &efds)) out |= 4;');
    Emit('                        res[i] = out;');
    Emit('                    }');
    Emit('                }');
    Emit('            }');
    Emit('        }');
    Emit('        offset = chunk_end;');
    Emit('    }');
    Emit('#else');
    Emit('    struct pollfd* pfds = (struct pollfd*)calloc(n, sizeof(struct pollfd));');
    Emit('    if (!pfds) return res;');
    Emit('    for (size_t i = 0; i < n; i++) {');
    Emit('        pfds[i].fd = fds[i];');
    Emit('        int32_t ev = (i < ne) ? events[i] : 0;');
    Emit('        if (ev & 1) pfds[i].events |= POLLIN;');
    Emit('        if (ev & 2) pfds[i].events |= POLLOUT;');
    Emit('    }');
    Emit('    int rc = poll(pfds, (nfds_t)n, timeout_ms);');
    Emit('    if (rc > 0) {');
    Emit('        for (size_t i = 0; i < n; i++) {');
    Emit('            int32_t out = 0;');
    Emit('            if (pfds[i].revents & POLLIN) out |= 1;');
    Emit('            if (pfds[i].revents & POLLOUT) out |= 2;');
    Emit('            if (pfds[i].revents & (POLLERR | POLLHUP | POLLNVAL)) out |= 4;');
    Emit('            res[i] = out;');
    Emit('        }');
    Emit('    }');
    Emit('    free(pfds);');
    Emit('#endif');
    Emit('    return res;');
    Emit('}');
    Emit('#endif // !__wasm__');
    Emit('');
  end;

  if NeedSignal then
  begin
    Emit('// DelSafe Portable Shutdown Signal Helpers');
    Emit('#if defined(__wasm__)');
    Emit('static inline bool DelSafeSignalInstallShutdown(void) { return false; }');
    Emit('static inline bool DelSafeSignalHasShutdown(void) { return false; }');
    Emit('static inline int32_t DelSafeSignalLastCode(void) { return 0; }');
    Emit('static inline void DelSafeSignalResetShutdown(void) {}');
    Emit('static inline void DelSafeSignalTriggerShutdown(int32_t code) { (void)code; }');
    Emit('#else');
    Emit('#ifdef _WIN32');
    Emit('static volatile LONG g_delsafe_sig_flag = 0;');
    Emit('static volatile LONG g_delsafe_sig_code = 0;');
    Emit('static BOOL WINAPI DelSafeConsoleCtrlHandler(DWORD ctrl_type) {');
    Emit('    if (ctrl_type == CTRL_C_EVENT || ctrl_type == CTRL_BREAK_EVENT || ctrl_type == CTRL_CLOSE_EVENT || ctrl_type == CTRL_SHUTDOWN_EVENT) {');
    Emit('        InterlockedExchange(&g_delsafe_sig_code, (ctrl_type == CTRL_C_EVENT) ? 2 : 15);');
    Emit('        InterlockedExchange(&g_delsafe_sig_flag, 1);');
    Emit('        return TRUE;');
    Emit('    }');
    Emit('    return FALSE;');
    Emit('}');
    Emit('static void DelSafeWinSigHandler(int sig) {');
    Emit('    InterlockedExchange(&g_delsafe_sig_code, (LONG)sig);');
    Emit('    InterlockedExchange(&g_delsafe_sig_flag, 1);');
    Emit('}');
    Emit('static inline bool DelSafeSignalInstallShutdown(void) {');
    Emit('    signal(SIGINT, DelSafeWinSigHandler);');
    Emit('    signal(SIGTERM, DelSafeWinSigHandler);');
    Emit('    return SetConsoleCtrlHandler(DelSafeConsoleCtrlHandler, TRUE) != 0;');
    Emit('}');
    Emit('static inline bool DelSafeSignalHasShutdown(void) { return InterlockedCompareExchange(&g_delsafe_sig_flag, 0, 0) != 0; }');
    Emit('static inline int32_t DelSafeSignalLastCode(void) { return (int32_t)InterlockedCompareExchange(&g_delsafe_sig_code, 0, 0); }');
    Emit('static inline void DelSafeSignalResetShutdown(void) { InterlockedExchange(&g_delsafe_sig_flag, 0); InterlockedExchange(&g_delsafe_sig_code, 0); }');
    Emit('static inline void DelSafeSignalTriggerShutdown(int32_t code) { InterlockedExchange(&g_delsafe_sig_code, (LONG)code); InterlockedExchange(&g_delsafe_sig_flag, 1); }');
    Emit('#else');
    Emit('static volatile sig_atomic_t g_delsafe_sig_flag = 0;');
    Emit('static volatile sig_atomic_t g_delsafe_sig_code = 0;');
    Emit('static void DelSafePosixSigHandler(int sig) {');
    Emit('    g_delsafe_sig_code = (sig_atomic_t)sig;');
    Emit('    g_delsafe_sig_flag = 1;');
    Emit('}');
    Emit('static inline bool DelSafeSignalInstallShutdown(void) {');
    Emit('    signal(SIGINT, DelSafePosixSigHandler);');
    Emit('    signal(SIGTERM, DelSafePosixSigHandler);');
    Emit('    return true;');
    Emit('}');
    Emit('static inline bool DelSafeSignalHasShutdown(void) { return g_delsafe_sig_flag != 0; }');
    Emit('static inline int32_t DelSafeSignalLastCode(void) { return (int32_t)g_delsafe_sig_code; }');
    Emit('static inline void DelSafeSignalResetShutdown(void) { g_delsafe_sig_flag = 0; g_delsafe_sig_code = 0; }');
    Emit('static inline void DelSafeSignalTriggerShutdown(int32_t code) { g_delsafe_sig_code = (sig_atomic_t)code; g_delsafe_sig_flag = 1; }');
    Emit('#endif');
    Emit('#endif // !__wasm__');
    Emit('');
  end;

  if NeedResult then
  begin
    Emit('typedef struct {');
    Emit('    bool is_ok;');
    Emit('    bool is_err;');
    Emit('    double value;');
    Emit('    int error;');
    Emit('    const char* str_val;');
    Emit('    const char* err_str;');
    Emit('} DelSafeResult;');
    Emit('');
  end;

  if Pos('DelSafeOption', ReachText) > 0 then begin end; // keep anchor
  if NeedOption then
  begin
    Emit('typedef struct {');
    Emit('    bool is_some;');
    Emit('    bool is_none;');
    Emit('    double num_val;');
    Emit('    const char* str_val;');
    Emit('} DelSafeOption;');
    Emit('');
  end;

  if Pos('DelSafePadLeft', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafePadLeft(const char* s, int32_t width, const char* pad) {');
    Emit('    const char* src = s ? s : "";');
    Emit('    size_t sl = strlen(src);');
    Emit('    if ((int32_t)sl >= width) { char* c = (char*)malloc(sl + 1); memcpy(c, src, sl + 1); return c; }');
    Emit('    const char* p = (pad && pad[0]) ? pad : " ";');
    Emit('    size_t pl = strlen(p);');
    Emit('    size_t need = (size_t)width - sl;');
    Emit('    char* res = (char*)malloc((size_t)width + 1);');
    Emit('    for (size_t i = 0; i < need; i++) res[i] = p[i % pl];');
    Emit('    memcpy(res + need, src, sl + 1);');
    Emit('    return res;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafePadRight', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafePadRight(const char* s, int32_t width, const char* pad) {');
    Emit('    const char* src = s ? s : "";');
    Emit('    size_t sl = strlen(src);');
    Emit('    if ((int32_t)sl >= width) { char* c = (char*)malloc(sl + 1); memcpy(c, src, sl + 1); return c; }');
    Emit('    const char* p = (pad && pad[0]) ? pad : " ";');
    Emit('    size_t pl = strlen(p);');
    Emit('    size_t need = (size_t)width - sl;');
    Emit('    char* res = (char*)malloc((size_t)width + 1);');
    Emit('    memcpy(res, src, sl);');
    Emit('    for (size_t i = 0; i < need; i++) res[sl + i] = p[i % pl];');
    Emit('    res[sl + need] = ''\0'';');
    Emit('    return res;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeRepeatStr', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeRepeatStr(const char* s, int32_t count) {');
    Emit('    if (!s || s[0] == ''\0'' || count <= 0) { char* e = (char*)malloc(1); e[0] = ''\0''; return e; }');
    Emit('    size_t sl = strlen(s);');
    Emit('    size_t total = sl * (size_t)count;');
    Emit('    char* res = (char*)malloc(total + 1);');
    Emit('    for (int32_t i = 0; i < count; i++) memcpy(res + (size_t)i * sl, s, sl);');
    Emit('    res[total] = ''\0'';');
    Emit('    return res;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeStrToFloat', ReachText) > 0 then
  begin
    Emit('static inline double DelSafeStrToFloat(const char* s) {');
    Emit('    if (!s) return 0.0;');
    Emit('    while (*s == '' '' || *s == ''\t'' || *s == ''\n'' || *s == ''\r'') s++;');
    Emit('    if (*s == ''\0'') return 0.0;');
    Emit('    char* endp = NULL;');
    Emit('    double v = strtod(s, &endp);');
    Emit('    if (endp == s) return 0.0;');
    Emit('    return v;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeStrSplit', ReachText) > 0 then
  begin
    Emit('static inline const char** DelSafeStrSplit(const char* s, const char* sep) {');
    Emit('    const char* src = s ? s : "";');
    Emit('    const char* sp = sep ? sep : "";');
    Emit('    const char** res = (const char**)DelSafeDynSetLength(NULL, sizeof(const char*), 0);');
    Emit('    size_t sl = strlen(src), spl = strlen(sp);');
    Emit('    if (spl == 0) {');
    Emit('        res = (const char**)DelSafeDynSetLength((void*)res, sizeof(const char*), sl);');
    Emit('        for (size_t i = 0; i < sl; i++) {');
    Emit('            char* c = (char*)malloc(2); c[0] = src[i]; c[1] = ''\0''; res[i] = c;');
    Emit('        }');
    Emit('        return res;');
    Emit('    }');
    Emit('    const char* cur = src;');
    Emit('    while (1) {');
    Emit('        const char* found = strstr(cur, sp);');
    Emit('        size_t part_len = found ? (size_t)(found - cur) : strlen(cur);');
    Emit('        char* part = (char*)malloc(part_len + 1);');
    Emit('        if (part_len > 0) memcpy(part, cur, part_len);');
    Emit('        part[part_len] = ''\0'';');
    Emit('        size_t n = DelSafeDynLen(res);');
    Emit('        res = (const char**)DelSafeDynSetLength((void*)res, sizeof(const char*), n + 1);');
    Emit('        res[n] = part;');
    Emit('        if (!found) break;');
    Emit('        cur = found + spl;');
    Emit('    }');
    Emit('    return res;');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeStrJoin', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeStrJoin(const char** parts, const char* sep) {');
    Emit('    size_t n = DelSafeDynLen(parts);');
    Emit('    if (n == 0) { char* e = (char*)malloc(1); e[0] = ''\0''; return e; }');
    Emit('    const char* sp = sep ? sep : "";');
    Emit('    size_t spl = strlen(sp);');
    Emit('    size_t total = (n - 1) * spl;');
    Emit('    for (size_t i = 0; i < n; i++) total += strlen(parts[i] ? parts[i] : "");');
    Emit('    char* res = (char*)malloc(total + 1);');
    Emit('    size_t pos = 0;');
    Emit('    for (size_t i = 0; i < n; i++) {');
    Emit('        if (i > 0 && spl > 0) { memcpy(res + pos, sp, spl); pos += spl; }');
    Emit('        const char* p = parts[i] ? parts[i] : "";');
    Emit('        size_t pl = strlen(p);');
    Emit('        if (pl > 0) { memcpy(res + pos, p, pl); pos += pl; }');
    Emit('    }');
    Emit('    res[pos] = ''\0'';');
    Emit('    return res;');
    Emit('}');
    Emit('');
  end;

  if (Pos('DelSafeRandomInt', ReachText) > 0) or (Pos('DelSafeRandomFloat', ReachText) > 0) then
  begin
    Emit('static bool g_delsafe_rand_seeded = false;');
    Emit('static inline void DelSafeEnsureRandSeed(void) {');
    Emit('    if (!g_delsafe_rand_seeded) { srand((unsigned int)time(NULL)); g_delsafe_rand_seeded = true; }');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeRandomInt', ReachText) > 0 then
  begin
    Emit('static inline int32_t DelSafeRandomInt(int32_t min_v, int32_t max_v) {');
    Emit('    DelSafeEnsureRandSeed();');
    Emit('    int32_t lo = min_v <= max_v ? min_v : max_v;');
    Emit('    int32_t hi = min_v <= max_v ? max_v : min_v;');
    Emit('    if (lo == hi) return lo;');
    Emit('    uint64_t span = (uint64_t)((int64_t)hi - (int64_t)lo + 1);');
    Emit('    uint64_t r = ((uint64_t)rand() << 15) ^ (uint64_t)rand();');
    Emit('    return lo + (int32_t)(r % span);');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeRandomFloat', ReachText) > 0 then
  begin
    Emit('static inline double DelSafeRandomFloat(void) {');
    Emit('    DelSafeEnsureRandSeed();');
    Emit('    return (double)rand() / ((double)RAND_MAX + 1.0);');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeReadLn', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeReadLn(void) {');
    Emit('#if defined(__wasm__)');
    Emit('    char* e = (char*)malloc(1); e[0] = ''\0''; return e;');
    Emit('#else');
    Emit('    char buf[4096];');
    Emit('    if (!fgets(buf, sizeof(buf), stdin)) { char* e = (char*)malloc(1); e[0] = ''\0''; return e; }');
    Emit('    size_t l = strlen(buf);');
    Emit('    while (l > 0 && (buf[l - 1] == ''\n'' || buf[l - 1] == ''\r'')) l--;');
    Emit('    char* out = (char*)malloc(l + 1);');
    Emit('    if (l > 0) memcpy(out, buf, l);');
    Emit('    out[l] = ''\0'';');
    Emit('    return out;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeGetEnv', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeGetEnv(const char* name) {');
    Emit('#if defined(__wasm__)');
    Emit('    (void)name; char* e = (char*)malloc(1); e[0] = ''\0''; return e;');
    Emit('#else');
    Emit('    const char* v = name ? getenv(name) : NULL;');
    Emit('    if (!v) { char* e = (char*)malloc(1); e[0] = ''\0''; return e; }');
    Emit('    size_t l = strlen(v); char* copy = (char*)malloc(l + 1); memcpy(copy, v, l + 1); return copy;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeSetEnv', ReachText) > 0 then
  begin
    Emit('static inline bool DelSafeSetEnv(const char* name, const char* val) {');
    Emit('#if defined(__wasm__)');
    Emit('    (void)name; (void)val; return false;');
    Emit('#elif defined(_WIN32)');
    Emit('    return (name && val) ? (_putenv_s(name, val) == 0) : false;');
    Emit('#else');
    Emit('    return (name && val) ? (setenv(name, val, 1) == 0) : false;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeHasEnv', ReachText) > 0 then
  begin
    Emit('static inline bool DelSafeHasEnv(const char* name) {');
    Emit('#if defined(__wasm__)');
    Emit('    (void)name; return false;');
    Emit('#else');
    Emit('    return (name && name[0]) ? (getenv(name) != NULL) : false;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeUnsetEnv', ReachText) > 0 then
  begin
    Emit('static inline bool DelSafeUnsetEnv(const char* name) {');
    Emit('#if defined(__wasm__)');
    Emit('    (void)name; return false;');
    Emit('#elif defined(_WIN32)');
    Emit('    return (name && name[0]) ? (_putenv_s(name, "") == 0) : false;');
    Emit('#else');
    Emit('    return (name && name[0]) ? (unsetenv(name) == 0) : false;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeGetCwd', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeGetCwd(void) {');
    Emit('#if defined(__wasm__)');
    Emit('    char* e = (char*)malloc(1); e[0] = ''\0''; return e;');
    Emit('#elif defined(_WIN32)');
    Emit('    char buf[4096];');
    Emit('    DWORD n = GetCurrentDirectoryA((DWORD)sizeof(buf), buf);');
    Emit('    if (n == 0 || n >= sizeof(buf)) { char* e = (char*)malloc(1); e[0] = ''\0''; return e; }');
    Emit('    char* c = (char*)malloc((size_t)n + 1); memcpy(c, buf, (size_t)n + 1); return c;');
    Emit('#else');
    Emit('    char buf[4096];');
    Emit('    if (!getcwd(buf, sizeof(buf))) { char* e = (char*)malloc(1); e[0] = ''\0''; return e; }');
    Emit('    size_t n = strlen(buf);');
    Emit('    char* c = (char*)malloc(n + 1); memcpy(c, buf, n + 1); return c;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeSetCwd', ReachText) > 0 then
  begin
    Emit('static inline bool DelSafeSetCwd(const char* path) {');
    Emit('#if defined(__wasm__)');
    Emit('    (void)path; return false;');
    Emit('#elif defined(_WIN32)');
    Emit('    return (path && path[0]) ? (SetCurrentDirectoryA(path) != 0) : false;');
    Emit('#else');
    Emit('    return (path && path[0]) ? (chdir(path) == 0) : false;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeGetTempDir', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeGetTempDir(void) {');
    Emit('#if defined(__wasm__)');
    Emit('    char* e = (char*)malloc(1); e[0] = ''\0''; return e;');
    Emit('#elif defined(_WIN32)');
    Emit('    char buf[4096];');
    Emit('    DWORD n = GetTempPathA((DWORD)sizeof(buf), buf);');
    Emit('    if (n == 0 || n >= sizeof(buf)) { char* e = (char*)malloc(1); e[0] = ''\0''; return e; }');
    Emit('    size_t l = (size_t)n;');
    Emit('    while (l > 1 && (buf[l - 1] == ''\\'' || buf[l - 1] == ''/'') && !(l == 3 && buf[1] == '':'')) { buf[--l] = ''\0''; }');
    Emit('    char* c = (char*)malloc(l + 1); memcpy(c, buf, l + 1); return c;');
    Emit('#else');
    Emit('    const char* t = getenv("TMPDIR");');
    Emit('    if (!t || !t[0]) t = "/tmp";');
    Emit('    size_t l = strlen(t);');
    Emit('    char* c = (char*)malloc(l + 1); memcpy(c, t, l + 1);');
    Emit('    while (l > 1 && c[l - 1] == ''/'') { c[--l] = ''\0''; }');
    Emit('    return c;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeListDir', ReachText) > 0 then
  begin
    Emit('static inline const char** DelSafeListDir(const char* path) {');
    Emit('    const char** res = (const char**)DelSafeDynSetLength(NULL, sizeof(const char*), 0);');
    Emit('#if defined(__wasm__)');
    Emit('    (void)path; return res;');
    Emit('#elif defined(_WIN32)');
    Emit('    const char* p = (path && path[0]) ? path : ".";');
    Emit('    size_t pl = strlen(p);');
    Emit('    bool has_sep = (p[pl - 1] == ''\\'' || p[pl - 1] == ''/'');');
    Emit('    char* pat = (char*)malloc(pl + 3);');
    Emit('    memcpy(pat, p, pl);');
    Emit('    if (!has_sep) pat[pl++] = ''\\'';');
    Emit('    pat[pl++] = ''*''; pat[pl] = ''\0'';');
    Emit('    WIN32_FIND_DATAA ffd;');
    Emit('    HANDLE h = FindFirstFileA(pat, &ffd);');
    Emit('    free(pat);');
    Emit('    if (h != INVALID_HANDLE_VALUE) {');
    Emit('        do {');
    Emit('            if (strcmp(ffd.cFileName, ".") != 0 && strcmp(ffd.cFileName, "..") != 0) {');
    Emit('                size_t nl = strlen(ffd.cFileName);');
    Emit('                char* item = (char*)malloc(nl + 1);');
    Emit('                memcpy(item, ffd.cFileName, nl + 1);');
    Emit('                size_t n = DelSafeDynLen(res);');
    Emit('                res = (const char**)DelSafeDynSetLength((void*)res, sizeof(const char*), n + 1);');
    Emit('                res[n] = item;');
    Emit('            }');
    Emit('        } while (FindNextFileA(h, &ffd));');
    Emit('        FindClose(h);');
    Emit('    }');
    Emit('    return res;');
    Emit('#else');
    Emit('    DIR* d = opendir((path && path[0]) ? path : ".");');
    Emit('    if (d) {');
    Emit('        struct dirent* ent;');
    Emit('        while ((ent = readdir(d)) != NULL) {');
    Emit('            if (strcmp(ent->d_name, ".") != 0 && strcmp(ent->d_name, "..") != 0) {');
    Emit('                size_t nl = strlen(ent->d_name);');
    Emit('                char* item = (char*)malloc(nl + 1);');
    Emit('                memcpy(item, ent->d_name, nl + 1);');
    Emit('                size_t n = DelSafeDynLen(res);');
    Emit('                res = (const char**)DelSafeDynSetLength((void*)res, sizeof(const char*), n + 1);');
    Emit('                res[n] = item;');
    Emit('            }');
    Emit('        }');
    Emit('        closedir(d);');
    Emit('    }');
    Emit('    return res;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeCopyFile', ReachText) > 0 then
  begin
    Emit('static inline bool DelSafeCopyFile(const char* src, const char* dst) {');
    Emit('#if defined(__wasm__)');
    Emit('    (void)src; (void)dst; return false;');
    Emit('#else');
    Emit('    FILE* fs = fopen(src, "rb");');
    Emit('    if (!fs) return false;');
    Emit('    FILE* fd = fopen(dst, "wb");');
    Emit('    if (!fd) { fclose(fs); return false; }');
    Emit('    char buf[4096]; size_t r; bool ok = true;');
    Emit('    while ((r = fread(buf, 1, sizeof(buf), fs)) > 0) {');
    Emit('        if (fwrite(buf, 1, r, fd) != r) { ok = false; break; }');
    Emit('    }');
    Emit('    if (ferror(fs) || ferror(fd)) ok = false;');
    Emit('    fclose(fd); fclose(fs);');
    Emit('    return ok;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeRenameFile', ReachText) > 0 then
  begin
    Emit('static inline bool DelSafeRenameFile(const char* oldp, const char* newp) {');
    Emit('#if defined(__wasm__)');
    Emit('    (void)oldp; (void)newp; return false;');
    Emit('#else');
    Emit('    return (oldp && newp) ? (rename(oldp, newp) == 0) : false;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeReadFileBytes', ReachText) > 0 then
  begin
    Emit('static inline uint8_t* DelSafeReadFileBytes(const char* path) {');
    Emit('    uint8_t* res = (uint8_t*)DelSafeDynSetLength(NULL, sizeof(uint8_t), 0);');
    Emit('#if defined(__wasm__)');
    Emit('    (void)path; return res;');
    Emit('#else');
    Emit('    if (!path || !path[0]) return res;');
    Emit('    FILE* f = fopen(path, "rb");');
    Emit('    if (!f) return res;');
    Emit('    if (fseek(f, 0, SEEK_END) == 0) {');
    Emit('        long sz = ftell(f);');
    Emit('        if (sz > 0 && fseek(f, 0, SEEK_SET) == 0) {');
    Emit('            res = (uint8_t*)DelSafeDynSetLength(res, sizeof(uint8_t), (size_t)sz);');
    Emit('            size_t rd = fread(res, 1, (size_t)sz, f);');
    Emit('            if (rd < (size_t)sz) res = (uint8_t*)DelSafeDynSetLength(res, sizeof(uint8_t), rd);');
    Emit('        }');
    Emit('    }');
    Emit('    fclose(f);');
    Emit('    return res;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeWriteFileBytes', ReachText) > 0 then
  begin
    Emit('static inline bool DelSafeWriteFileBytes(const char* path, const uint8_t* data) {');
    Emit('#if defined(__wasm__)');
    Emit('    (void)path; (void)data; return false;');
    Emit('#else');
    Emit('    if (!path || !path[0]) return false;');
    Emit('    FILE* f = fopen(path, "wb");');
    Emit('    if (!f) return false;');
    Emit('    size_t n = DelSafeDynLen(data);');
    Emit('    bool ok = true;');
    Emit('    if (n > 0) ok = (fwrite(data, 1, n, f) == n);');
    Emit('    if (ferror(f)) ok = false;');
    Emit('    fclose(f);');
    Emit('    return ok;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeOsRandomBytes', ReachText) > 0 then
  begin
    Emit('static inline uint8_t* DelSafeOsRandomBytes(int32_t count) {');
    Emit('    uint8_t* res = (uint8_t*)DelSafeDynSetLength(NULL, sizeof(uint8_t), 0);');
    Emit('#if defined(__wasm__)');
    Emit('    (void)count; return res;');
    Emit('#elif defined(_WIN32)');
    Emit('    if (count <= 0) return res;');
    Emit('    res = (uint8_t*)DelSafeDynSetLength(res, sizeof(uint8_t), (size_t)count);');
    Emit('    HMODULE hLib = LoadLibraryA("advapi32.dll");');
    Emit('    if (!hLib) return (uint8_t*)DelSafeDynSetLength(res, sizeof(uint8_t), 0);');
    Emit('    typedef BOOLEAN (WINAPI *PFnRtlGenRandom)(PVOID, ULONG);');
    Emit('    PFnRtlGenRandom fn = (PFnRtlGenRandom)(void*)GetProcAddress(hLib, "SystemFunction036");');
    Emit('    bool ok = fn ? (fn(res, (ULONG)count) != 0) : false;');
    Emit('    FreeLibrary(hLib);');
    Emit('    if (!ok) return (uint8_t*)DelSafeDynSetLength(res, sizeof(uint8_t), 0);');
    Emit('    return res;');
    Emit('#else');
    Emit('    if (count <= 0) return res;');
    Emit('    int fd = open("/dev/urandom", O_RDONLY);');
    Emit('    if (fd < 0) return res;');
    Emit('    res = (uint8_t*)DelSafeDynSetLength(res, sizeof(uint8_t), (size_t)count);');
    Emit('    size_t off = 0;');
    Emit('    while (off < (size_t)count) {');
    Emit('        ssize_t r = read(fd, res + off, (size_t)count - off);');
    Emit('        if (r <= 0) { close(fd); return (uint8_t*)DelSafeDynSetLength(res, sizeof(uint8_t), 0); }');
    Emit('        off += (size_t)r;');
    Emit('    }');
    Emit('    close(fd);');
    Emit('    return res;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  if Pos('DelSafeExecProcess', ReachText) > 0 then
  begin
    Emit('static inline char* DelSafeBufDupN(const char* buf, size_t len) {');
    Emit('    char* s = (char*)malloc(len + 1);');
    Emit('    if (!s) return NULL;');
    Emit('    if (len > 0 && buf) memcpy(s, buf, len);');
    Emit('    s[len] = ''\0'';');
    Emit('    return s;');
    Emit('}');
    Emit('static inline void DelSafeBufAppend(char** buf, size_t* len, size_t* cap, const char* data, size_t n) {');
    Emit('    if (*len + n + 1 > *cap) {');
    Emit('        size_t nc = (*cap == 0) ? 4096 : *cap;');
    Emit('        while (nc < *len + n + 1) nc *= 2;');
    Emit('        *buf = (char*)realloc(*buf, nc);');
    Emit('        *cap = nc;');
    Emit('    }');
    Emit('    memcpy(*buf + *len, data, n);');
    Emit('    *len += n;');
    Emit('    (*buf)[*len] = ''\0'';');
    Emit('}');
    Emit('static inline const char** DelSafeExecProcess(const char* prog, const char* const* args, const char* cwd) {');
    Emit('    const char** res = (const char**)DelSafeDynSetLength(NULL, sizeof(const char*), 3);');
    Emit('    res[0] = DelSafeBufDupN("-1", 2); res[1] = DelSafeBufDupN("", 0); res[2] = DelSafeBufDupN("", 0);');
    Emit('#if defined(__wasm__)');
    Emit('    (void)prog; (void)args; (void)cwd; return res;');
    Emit('#elif defined(_WIN32)');
    Emit('    if (!prog || !prog[0]) return res;');
    Emit('    char* cmd = NULL; size_t clen = 0, ccap = 0;');
    Emit('    size_t argc = DelSafeDynLen(args);');
    Emit('    for (size_t a = 0; a <= argc; a++) {');
    Emit('        const char* item = (a == 0) ? prog : (args[a - 1] ? args[a - 1] : "");');
    Emit('        if (a > 0) DelSafeBufAppend(&cmd, &clen, &ccap, " ", 1);');
    Emit('        DelSafeBufAppend(&cmd, &clen, &ccap, "\"", 1);');
    Emit('        size_t il = strlen(item), bs = 0;');
    Emit('        for (size_t j = 0; j < il; j++) {');
    Emit('            char ch = item[j];');
    Emit('            if (ch == ''\\'') { bs++; }');
    Emit('            else if (ch == ''"'') {');
    Emit('                for (size_t k = 0; k < bs * 2 + 1; k++) DelSafeBufAppend(&cmd, &clen, &ccap, "\\", 1);');
    Emit('                DelSafeBufAppend(&cmd, &clen, &ccap, "\"", 1); bs = 0;');
    Emit('            } else {');
    Emit('                for (size_t k = 0; k < bs; k++) DelSafeBufAppend(&cmd, &clen, &ccap, "\\", 1);');
    Emit('                bs = 0; DelSafeBufAppend(&cmd, &clen, &ccap, &ch, 1);');
    Emit('            }');
    Emit('        }');
    Emit('        for (size_t k = 0; k < bs * 2; k++) DelSafeBufAppend(&cmd, &clen, &ccap, "\\", 1);');
    Emit('        DelSafeBufAppend(&cmd, &clen, &ccap, "\"", 1);');
    Emit('    }');
    Emit('    SECURITY_ATTRIBUTES sa; memset(&sa, 0, sizeof(sa)); sa.nLength = sizeof(sa); sa.bInheritHandle = TRUE;');
    Emit('    HANDLE outR = NULL, outW = NULL, errR = NULL, errW = NULL;');
    Emit('    if (!CreatePipe(&outR, &outW, &sa, 0) || !CreatePipe(&errR, &errW, &sa, 0)) {');
    Emit('        if (outR) CloseHandle(outR); if (outW) CloseHandle(outW); if (errR) CloseHandle(errR); if (errW) CloseHandle(errW);');
    Emit('        free(cmd); return res;');
    Emit('    }');
    Emit('    SetHandleInformation(outR, HANDLE_FLAG_INHERIT, 0); SetHandleInformation(errR, HANDLE_FLAG_INHERIT, 0);');
    Emit('    STARTUPINFOA si; memset(&si, 0, sizeof(si)); si.cb = sizeof(si);');
    Emit('    si.dwFlags = STARTF_USESTDHANDLES; si.hStdInput = GetStdHandle(STD_INPUT_HANDLE); si.hStdOutput = outW; si.hStdError = errW;');
    Emit('    PROCESS_INFORMATION pi; memset(&pi, 0, sizeof(pi));');
    Emit('    const char* wd = (cwd && cwd[0]) ? cwd : NULL;');
    Emit('    BOOL spawned = CreateProcessA(NULL, cmd, NULL, NULL, TRUE, 0, NULL, wd, &si, &pi);');
    Emit('    free(cmd); CloseHandle(outW); CloseHandle(errW);');
    Emit('    if (!spawned) { CloseHandle(outR); CloseHandle(errR); res[2] = DelSafeBufDupN("Failed to spawn process", 23); return res; }');
    Emit('    char* outB = NULL; size_t outL = 0, outC = 0; char* errB = NULL; size_t errL = 0, errC = 0;');
    Emit('    char tmp[4096]; DWORD avail = 0, rd = 0;');
    Emit('    for (;;) {');
    Emit('        bool did = false;');
    Emit('        while (PeekNamedPipe(outR, NULL, 0, NULL, &avail, NULL) && avail > 0) {');
    Emit('            if (ReadFile(outR, tmp, sizeof(tmp), &rd, NULL) && rd > 0) { DelSafeBufAppend(&outB, &outL, &outC, tmp, rd); did = true; } else break;');
    Emit('        }');
    Emit('        while (PeekNamedPipe(errR, NULL, 0, NULL, &avail, NULL) && avail > 0) {');
    Emit('            if (ReadFile(errR, tmp, sizeof(tmp), &rd, NULL) && rd > 0) { DelSafeBufAppend(&errB, &errL, &errC, tmp, rd); did = true; } else break;');
    Emit('        }');
    Emit('        DWORD wr = WaitForSingleObject(pi.hProcess, did ? 0 : 5);');
    Emit('        if (wr == WAIT_OBJECT_0) {');
    Emit('            while (PeekNamedPipe(outR, NULL, 0, NULL, &avail, NULL) && avail > 0 && ReadFile(outR, tmp, sizeof(tmp), &rd, NULL) && rd > 0) DelSafeBufAppend(&outB, &outL, &outC, tmp, rd);');
    Emit('            while (PeekNamedPipe(errR, NULL, 0, NULL, &avail, NULL) && avail > 0 && ReadFile(errR, tmp, sizeof(tmp), &rd, NULL) && rd > 0) DelSafeBufAppend(&errB, &errL, &errC, tmp, rd);');
    Emit('            break;');
    Emit('        }');
    Emit('    }');
    Emit('    DWORD ec = 0; GetExitCodeProcess(pi.hProcess, &ec);');
    Emit('    CloseHandle(outR); CloseHandle(errR); CloseHandle(pi.hProcess); CloseHandle(pi.hThread);');
    Emit('    char ebuf[32]; sprintf(ebuf, "%d", (int32_t)ec);');
    Emit('    free((void*)res[0]); free((void*)res[1]); free((void*)res[2]);');
    Emit('    res[0] = DelSafeBufDupN(ebuf, strlen(ebuf));');
    Emit('    res[1] = outB ? outB : DelSafeBufDupN("", 0); res[2] = errB ? errB : DelSafeBufDupN("", 0);');
    Emit('    return res;');
    Emit('#else');
    Emit('    if (!prog || !prog[0]) return res;');
    Emit('    int outP[2], errP[2], execP[2];');
    Emit('    if (pipe(outP) != 0) return res;');
    Emit('    if (pipe(errP) != 0) { close(outP[0]); close(outP[1]); return res; }');
    Emit('    if (pipe(execP) != 0) { close(outP[0]); close(outP[1]); close(errP[0]); close(errP[1]); return res; }');
    Emit('    fcntl(execP[0], F_SETFD, FD_CLOEXEC);');
    Emit('    fcntl(execP[1], F_SETFD, FD_CLOEXEC);');
    Emit('    pid_t pid = fork();');
    Emit('    if (pid < 0) { close(outP[0]); close(outP[1]); close(errP[0]); close(errP[1]); close(execP[0]); close(execP[1]); return res; }');
    Emit('    if (pid == 0) {');
    Emit('        close(execP[0]);');
    Emit('        if (cwd && cwd[0]) { if (chdir(cwd) != 0) { int e = errno ? errno : 1; ssize_t _wr = write(execP[1], &e, sizeof(e)); (void)_wr; close(execP[1]); _exit(127); } }');
    Emit('        dup2(outP[1], STDOUT_FILENO); dup2(errP[1], STDERR_FILENO);');
    Emit('        close(outP[0]); close(outP[1]); close(errP[0]); close(errP[1]);');
    Emit('        size_t argc = DelSafeDynLen(args);');
    Emit('        char** argv = (char**)malloc((argc + 2) * sizeof(char*));');
    Emit('        argv[0] = (char*)prog;');
    Emit('        for (size_t i = 0; i < argc; i++) argv[i + 1] = (char*)(args[i] ? args[i] : "");');
    Emit('        argv[argc + 1] = NULL;');
    Emit('        execvp(prog, argv);');
    Emit('        int e = errno ? errno : 1; ssize_t _wr = write(execP[1], &e, sizeof(e)); (void)_wr; close(execP[1]);');
    Emit('        _exit(127);');
    Emit('    }');
    Emit('    close(outP[1]); close(errP[1]); close(execP[1]);');
    Emit('    int spawn_err = 0; ssize_t er;');
    Emit('    do { er = read(execP[0], &spawn_err, sizeof(spawn_err)); } while (er < 0 && errno == EINTR);');
    Emit('    close(execP[0]);');
    Emit('    if (er > 0) {');
    Emit('        close(outP[0]); close(errP[0]);');
    Emit('        int st = 0; waitpid(pid, &st, 0);');
    Emit('        free((void*)res[2]); res[2] = DelSafeBufDupN("Failed to spawn process", 23);');
    Emit('        return res;');
    Emit('    }');
    Emit('    char* outB = NULL; size_t outL = 0, outC = 0; char* errB = NULL; size_t errL = 0, errC = 0;');
    Emit('    bool oOpen = true, eOpen = true; char tmp[4096];');
    Emit('    while (oOpen || eOpen) {');
    Emit('        struct pollfd fds[2]; nfds_t nf = 0;');
    Emit('        if (oOpen) { fds[nf].fd = outP[0]; fds[nf].events = POLLIN; fds[nf].revents = 0; nf++; }');
    Emit('        if (eOpen) { fds[nf].fd = errP[0]; fds[nf].events = POLLIN; fds[nf].revents = 0; nf++; }');
    Emit('        if (poll(fds, nf, 50) > 0) {');
    Emit('            for (nfds_t i = 0; i < nf; i++) {');
    Emit('                if (fds[i].revents & (POLLIN | POLLHUP | POLLERR)) {');
    Emit('                    ssize_t r = read(fds[i].fd, tmp, sizeof(tmp));');
    Emit('                    if (r > 0) {');
    Emit('                        if (fds[i].fd == outP[0]) DelSafeBufAppend(&outB, &outL, &outC, tmp, (size_t)r);');
    Emit('                        else DelSafeBufAppend(&errB, &errL, &errC, tmp, (size_t)r);');
    Emit('                    } else {');
    Emit('                        if (fds[i].fd == outP[0]) { oOpen = false; close(outP[0]); }');
    Emit('                        else { eOpen = false; close(errP[0]); }');
    Emit('                    }');
    Emit('                }');
    Emit('            }');
    Emit('        }');
    Emit('    }');
    Emit('    int st = 0; waitpid(pid, &st, 0);');
    Emit('    int ec = WIFEXITED(st) ? WEXITSTATUS(st) : -1;');
    Emit('    char ebuf[32]; snprintf(ebuf, sizeof(ebuf), "%d", ec);');
    Emit('    free((void*)res[0]); free((void*)res[1]); free((void*)res[2]);');
    Emit('    res[0] = DelSafeBufDupN(ebuf, strlen(ebuf));');
    Emit('    res[1] = outB ? outB : DelSafeBufDupN("", 0); res[2] = errB ? errB : DelSafeBufDupN("", 0);');
    Emit('    return res;');
    Emit('#endif');
    Emit('}');
    Emit('');
  end;

  EmitMapRuntimeDecls(MapTags, MapKeys, MapVals, True);

  // Constants (non-layout first; layout constants after types)
  for I := 0 to AModule.Constants.Count - 1 do
    if ConstUsed[I] and (not ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr)) then
      Emit(ConstBodies[I]);
  if UsedConstCount > 0 then Emit('');

  // Forward typedefs to allow recursive records and payload enums
  if UsedTypeCount > 0 then
  begin
    for I := 0 to AModule.Types.Count - 1 do
    begin
      if TypeUsed[I] and (AModule.Types[I] is TASTRecordDecl) and (TASTRecordDecl(AModule.Types[I]).GenericParams.Count = 0) then
      begin
        if TASTRecordDecl(AModule.Types[I]).IsUnion then
          Emit(Format('typedef union T%s T%s;', [TASTRecordDecl(AModule.Types[I]).Name, TASTRecordDecl(AModule.Types[I]).Name]))
        else
          Emit(Format('typedef struct T%s T%s;', [TASTRecordDecl(AModule.Types[I]).Name, TASTRecordDecl(AModule.Types[I]).Name]));
        Emit(Format('typedef T%s* PT%s;', [TASTRecordDecl(AModule.Types[I]).Name, TASTRecordDecl(AModule.Types[I]).Name]));
      end
      else if TypeUsed[I] and (AModule.Types[I] is TASTEnumDecl) and TASTEnumDecl(AModule.Types[I]).HasPayload then
      begin
        Emit(Format('typedef struct T%s T%s;', [TASTEnumDecl(AModule.Types[I]).Name, TASTEnumDecl(AModule.Types[I]).Name]));
        Emit(Format('typedef T%s* PT%s;', [TASTEnumDecl(AModule.Types[I]).Name, TASTEnumDecl(AModule.Types[I]).Name]));
      end;
    end;
    Emit('');
  end;

  // Types and typed monad structs in topological order
  EmitTopologicalTypesAndMonads(TypeUsed, OptTags, OptInners, OptUsed, ResTags, ResVals, ResErrs, ResUsed);
  for I := 0 to AModule.Constants.Count - 1 do
    if ConstUsed[I] and ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr) then
      Emit(ConstBodies[I]);
  EmitMapRuntimeDecls(MapTags, MapKeys, MapVals, False);
  for I := 0 to AModule.Types.Count - 1 do
    if TypeUsed[I] and (AModule.Types[I] is TASTMapDecl) then
      EmitMapDecl(TASTMapDecl(AModule.Types[I]));
  EmitFnRuntimeHelpers;
  EmitSpanRuntimeHelpers;
  if Pos('DelSafeBit', ReachText) > 0 then
    EmitBitHelpers;
  EmitOverflowAndWrappingHelpers(ReachText);
  EmitAtomicHelpers(ReachText);
  if (UsedTypeCount > 0) or (UsedOptCount > 0) or (UsedResCount > 0) or (MapTags.Count > 0) or (FFnTags.Count > 0) or
     (FCFnTags.Count > 0) or (FSpanTags.Count > 0) or (Pos('DelSafeBit', ReachText) > 0) or (Pos('DelSafeAtomic', ReachText) > 0) or
     (Pos('Fence(', ReachText) > 0) or (Pos('DelSafeCpuRelax(', ReachText) > 0) or (FTaskTags.Count > 0) or (FChanTags.Count > 0) or (FSpawns.Count > 0) then Emit('');

  // DelSafeBox constructors for Records (on demand)
  for I := 0 to AModule.Types.Count - 1 do
  begin
    if TypeUsed[I] and (AModule.Types[I] is TASTRecordDecl) and (TASTRecordDecl(AModule.Types[I]).GenericParams.Count = 0) and
       (Pos('DelSafeBox_T' + TASTRecordDecl(AModule.Types[I]).Name, ReachText) > 0) then
    begin
      Emit(Format('static inline PT%s DelSafeBox_T%s(T%s V) {', [TASTRecordDecl(AModule.Types[I]).Name, TASTRecordDecl(AModule.Types[I]).Name, TASTRecordDecl(AModule.Types[I]).Name]));
      Emit(Format('    PT%s p = (PT%s)malloc(sizeof(T%s));', [TASTRecordDecl(AModule.Types[I]).Name, TASTRecordDecl(AModule.Types[I]).Name, TASTRecordDecl(AModule.Types[I]).Name]));
      Emit('    *p = V;');
      Emit('    return p;');
      Emit('}');
      Emit('');
    end;
  end;

  EmitTypedMonadHelpers(UOptTags, UOptInners, UResTags, UResVals, UResErrs);
  if Pos('DelSafeTryStrToInt', ReachText) > 0 then
  begin
    Emit('static inline DelSafeOpt_Int32 DelSafeTryStrToInt(const char* s) {');
    Emit('    DelSafeOpt_Int32 r; memset(&r, 0, sizeof(r)); r.is_none = true;');
    Emit('    if (!s) return r;');
    Emit('    while (*s == '' '' || *s == ''\t'' || *s == ''\n'' || *s == ''\r'') s++;');
    Emit('    if (*s == ''\0'') return r;');
    Emit('    char* endp = NULL;');
    Emit('    long long v = strtoll(s, &endp, 10);');
    Emit('    if (endp == s) return r;');
    Emit('    while (*endp == '' '' || *endp == ''\t'' || *endp == ''\n'' || *endp == ''\r'') endp++;');
    Emit('    if (*endp != ''\0'' || v < (-2147483647LL - 1LL) || v > 2147483647LL) return r;');
    Emit('    r.is_some = true; r.is_none = false; r.value = (int32_t)v; return r;');
    Emit('}');
    Emit('');
  end;
  if Pos('DelSafeTryStrToFloat', ReachText) > 0 then
  begin
    Emit('static inline DelSafeOpt_Float64 DelSafeTryStrToFloat(const char* s) {');
    Emit('    DelSafeOpt_Float64 r; memset(&r, 0, sizeof(r)); r.is_none = true;');
    Emit('    if (!s) return r;');
    Emit('    while (*s == '' '' || *s == ''\t'' || *s == ''\n'' || *s == ''\r'') s++;');
    Emit('    if (*s == ''\0'') return r;');
    Emit('    char* endp = NULL;');
    Emit('    double v = strtod(s, &endp);');
    Emit('    if (endp == s) return r;');
    Emit('    while (*endp == '' '' || *endp == ''\t'' || *endp == ''\n'' || *endp == ''\r'') endp++;');
    Emit('    if (*endp != ''\0'') return r;');
    Emit('    r.is_some = true; r.is_none = false; r.value = v; return r;');
    Emit('}');
    Emit('');
  end;
  EmitMapRuntimeHelpers(MapTags, MapKeys, MapVals);
  EmitChanRuntimeHelpers(UOptTags, UOptInners);

  // Module / Unit Variables
  HasLocalPanic := False; // reuse flag to emit blank line only if any module var emitted
  for I := 0 to AModule.ModuleVars.Count - 1 do
  begin
    VarDecl := TASTVarDecl(AModule.ModuleVars[I]);
    if FFreestanding and FAsUnit then
    begin
      if VarDecl.SourceModule <> '' then Continue;
      VarDeclStr := '';
      if not VarDecl.IsPublic then VarDeclStr := 'static ';
      if Pos('array[', VarDecl.TypeName) = 1 then
        VarDeclStr := VarDeclStr + Trim(FormatCArrayVar(VarDecl.TypeName, VarDecl.Name))
      else
        VarDeclStr := Format('%s%s %s;', [VarDeclStr, EmitTypeRef(VarDecl.TypeName), VarDecl.Name]);
      ModStr := BuildCAttributes(False, VarDecl.AlignBytes, VarDecl.SectionName);
      if ModStr <> '' then
      begin
        if (VarDeclStr <> '') and (VarDeclStr[Length(VarDeclStr)] = ';') then
          Delete(VarDeclStr, Length(VarDeclStr), 1);
        VarDeclStr := VarDeclStr + ' ' + ModStr + ';';
      end;
      Emit(VarDeclStr);
      HasLocalPanic := True;
    end
    else if KeepAll or (VarDecl.SourceModule = '') or (Pos(VarDecl.Name, ReachText) > 0) then
    begin
      if Pos('array[', VarDecl.TypeName) = 1 then
        VarDeclStr := Trim(FormatCArrayVar(VarDecl.TypeName, VarDecl.Name))
      else
        VarDeclStr := Format('%s %s;', [EmitTypeRef(VarDecl.TypeName), VarDecl.Name]);
      ModStr := BuildCAttributes(False, VarDecl.AlignBytes, VarDecl.SectionName);
      if ModStr <> '' then
      begin
        if (VarDeclStr <> '') and (VarDeclStr[Length(VarDeclStr)] = ';') then
          Delete(VarDeclStr, Length(VarDeclStr), 1);
        VarDeclStr := VarDeclStr + ' ' + ModStr + ';';
      end;
      Emit(VarDeclStr);
      HasLocalPanic := True;
    end;
  end;
  if HasLocalPanic then Emit('');

  // Forward prototypes of all used functions
  HasLocalPanic := False;
  for I := 0 to AModule.Functions.Count - 1 do
  begin
    Func := TASTFunction(AModule.Functions[I]);
    if FuncUsed[I] and (FuncProtos[I] <> '') then
    begin
      if FFreestanding and FAsUnit and ((Func.SourceModule <> '') or Func.IsPublic or Func.IsExport) then
        Continue;
      Emit(FuncProtos[I]);
      HasLocalPanic := True;
    end;
  end;
  EmitLambdaAndThunkDecls(True);
  EmitSpawnDecls(True);
  if HasLocalPanic or (FLambdas.Count > 0) or (FSpawns.Count > 0) then Emit('');

  // External declarations first (so functions can call private extern / extern asm routines)
  for I := 0 to AModule.Functions.Count - 1 do
    if FuncUsed[I] and TASTFunction(AModule.Functions[I]).IsExtern then
      EmitFunction(TASTFunction(AModule.Functions[I]));

  // Functions
  for I := 0 to AModule.Functions.Count - 1 do
    if FuncUsed[I] and (not TASTFunction(AModule.Functions[I]).IsExtern) then
      EmitFunction(TASTFunction(AModule.Functions[I]));
  EmitLambdaAndThunkDecls(False);
  EmitSpawnDecls(False);

  if (not Assigned(AModule.ProgramBlock)) and (AModule.InitBody.Count > 0) then
  begin
    Emit(Format('void _delsafe_init_%s(void) {', [AModule.Name]));
    IncIndent;
    FActiveDefers.Clear;
    FLoopDeferBase := 0;
    FRaiiNames.Clear;
    FRaiiTypes.Clear;
    FLoopRaiiBase := 0;
    EmitStmtList(AModule.InitBody);
    DecIndent;
    Emit('}');
    Emit('');
  end;
  if (not Assigned(AModule.ProgramBlock)) and (AModule.FiniBody.Count > 0) then
  begin
    Emit(Format('void _delsafe_fini_%s(void) {', [AModule.Name]));
    IncIndent;
    FActiveDefers.Clear;
    FLoopDeferBase := 0;
    FRaiiNames.Clear;
    FRaiiTypes.Clear;
    FLoopRaiiBase := 0;
    EmitStmtList(AModule.FiniBody);
    DecIndent;
    Emit('}');
    Emit('');
  end;

  // Program Block
  if Assigned(AModule.ProgramBlock) then
    EmitProgramBlock(AModule.ProgramBlock)
  else if (not HasExports) and (not FFreestanding) and (not FAsUnit) then
  begin
    Emit('#ifndef __wasm__');
    Emit('int main(int argc, char** argv) {');
    Emit('    (void)argc; (void)argv;');
    Emit('    return 0;');
    Emit('}');
    Emit('#endif');
  end;

  Result := FOutput.Text;
  finally
    UResErrs.Free;
    UResVals.Free;
    UResTags.Free;
    UOptInners.Free;
    UOptTags.Free;
    ResErrs.Free;
    ResVals.Free;
    ResTags.Free;
    OptInners.Free;
    OptTags.Free;
    MapTags.Free;
    MapKeys.Free;
    MapVals.Free;
  end;
end;

end.
