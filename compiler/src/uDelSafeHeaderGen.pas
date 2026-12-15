unit uDelSafeHeaderGen;

{$mode objfpc}{$H+}

// =============================================================================
// uDelSafeHeaderGen — ANSI C / C++ FFI Header Generator (emit-header)
// -----------------------------------------------------------------------------
// Purpose:        Generates extern "C" .h headers for exported cdecl/stdcall
//                 libraries, structs, unions, bitfields, enums, spans, and cfn.
// Inputs/Outputs: TASTModule -> portable C header with DELSAFE_API/BITPACKED.
// Used by:        delsafec.lpr, uDelSafeEmitterC
// Docs:           docs/compiler-guide/04_BACKENDS_AND_ABI.md
// =============================================================================

interface

uses
  SysUtils, Classes,
  uDelSafeAST;

type
  TDelSafeHeaderGenerator = class
  private
    FModule: TASTModule;
    FOutput: TStringList;
    FSpanTags: TStringList;
    FSpanElems: TStringList;
    FUserTypeNames: TStringList;

    procedure Emit(const Line: string = '');
    function MapTypeToC(const AType: string): string;
    function SplitCFnType(const AType: string; ParamTypes: TStrings; out RetType: string): Boolean;
    function IsSpanType(const AType: string; out ElemType: string): Boolean;
    function MangleSpanTag(const ElemType: string): string;
    function RegisterSpanType(const AType: string): string;
    procedure CollectSpansFromType(const AType: string);
    function FormatCDeclarator(const AType, AName: string): string;
    function FormatLiteralForC(Expr: TASTExpr; out OutCExpr: string): Boolean;
    function BuildFuncPrototype(Func: TASTFunction): string;
    procedure EmitRecordTypeDef(Rec: TASTRecordDecl);
    procedure EmitSpanTypedefs(EmitUserTypedSpans: Boolean);
  public
    constructor Create;
    destructor Destroy; override;
    function Generate(AModule: TASTModule): string;
  end;

function GenerateCHeader(AModule: TASTModule): string;
procedure SaveCHeaderToFile(AModule: TASTModule; const FilePath: string);

implementation

constructor TDelSafeHeaderGenerator.Create;
begin
  inherited Create;
  FOutput := TStringList.Create;
  FSpanTags := TStringList.Create;
  FSpanElems := TStringList.Create;
  FUserTypeNames := TStringList.Create;
end;

destructor TDelSafeHeaderGenerator.Destroy;
begin
  FUserTypeNames.Free;
  FSpanElems.Free;
  FSpanTags.Free;
  FOutput.Free;
  inherited Destroy;
end;

procedure TDelSafeHeaderGenerator.Emit(const Line: string);
begin
  FOutput.Add(Line);
end;

function TDelSafeHeaderGenerator.MapTypeToC(const AType: string): string;
var
  T: string;
begin
  T := Trim(AType);
  if (T = 'Int32') or (T = 'Integer') or (T = 'Int') then Exit('int32_t');
  if (T = 'UInt32') or (T = 'Cardinal') or (T = 'DWord') then Exit('uint32_t');
  if (T = 'Int64') then Exit('int64_t');
  if (T = 'UInt64') or (T = 'QWord') then Exit('uint64_t');
  if (T = 'Int16') or (T = 'SmallInt') then Exit('int16_t');
  if (T = 'UInt16') or (T = 'Word') then Exit('uint16_t');
  if (T = 'Int8') or (T = 'ShortInt') then Exit('int8_t');
  if (T = 'UInt8') or (T = 'Byte') then Exit('uint8_t');
  if (T = 'USize') then Exit('size_t');
  if (T = 'ISize') then Exit('intptr_t');
  if (T = 'CChar') then Exit('char');
  if (T = 'CShort') then Exit('short');
  if (T = 'CInt') then Exit('int');
  if (T = 'CUInt') then Exit('unsigned int');
  if (T = 'CLong') then Exit('long');
  if (T = 'CULong') then Exit('unsigned long');
  if (T = 'CStr') then Exit('const char*');
  if (T = 'Float32') or (T = 'Single') then Exit('float');
  if (T = 'Float64') or (T = 'Float') or (T = 'Double') or (T = 'Real') then Exit('double');
  if (T = 'Boolean') or (T = 'Bool') then Exit('bool');
  if (T = 'Char') then Exit('char');
  if (T = 'String') then Exit('const char*');
  if (T = 'Pointer') then Exit('void*');
  if (T = 'Void') or (T = '') then Exit('void');

  // Explicit pointers ^T
  if (Length(T) > 1) and (T[1] = '^') then
    Exit(MapTypeToC(Copy(T, 2, Length(T))) + '*');

  // Dynamic arrays: array of T -> Elem*
  if Pos('array of ', LowerCase(T)) = 1 then
    Exit(MapTypeToC(Trim(Copy(T, 10, Length(T)))) + '*');

  // User-defined types (Records / Structs)
  Result := T;
end;

function TDelSafeHeaderGenerator.SplitCFnType(const AType: string; ParamTypes: TStrings; out RetType: string): Boolean;
var
  S, Cur, Rest: string;
  I, Depth, ArrowPos: Integer;
  Ch: Char;
begin
  Result := False;
  ParamTypes.Clear;
  RetType := 'Void';
  S := Trim(AType);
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
        ParamTypes.Add(Trim(Cur));
      Rest := Trim(Copy(S, I + 1, Length(S)));
      ArrowPos := Pos('->', Rest);
      if ArrowPos > 0 then
      begin
        RetType := Trim(Copy(Rest, ArrowPos + 2, Length(Rest)));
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
      ParamTypes.Add(Trim(Cur));
      Cur := '';
    end
    else
      Cur := Cur + Ch;
    Inc(I);
  end;
end;

function TDelSafeHeaderGenerator.IsSpanType(const AType: string; out ElemType: string): Boolean;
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

function TDelSafeHeaderGenerator.MangleSpanTag(const ElemType: string): string;
var
  S: string;
  I: Integer;
begin
  S := Trim(ElemType);
  Result := '';
  for I := 1 to Length(S) do
  begin
    if S[I] in ['a'..'z', 'A'..'Z', '0'..'9', '_'] then
      Result := Result + S[I]
    else if S[I] = '^' then
      Result := Result + 'Ptr_'
    else if (S[I] = '>') or (S[I] = ' ') then
      Continue
    else
      Result := Result + '_';
  end;
  if Result = '' then Result := 'Item';
end;

function TDelSafeHeaderGenerator.RegisterSpanType(const AType: string): string;
var
  T, InnerT, NestedInner, Tag: string;
begin
  T := Trim(AType);
  if not IsSpanType(T, InnerT) then Exit('');
  Tag := MangleSpanTag(InnerT);
  if FSpanTags.IndexOf(Tag) < 0 then
  begin
    if IsSpanType(InnerT, NestedInner) then
      RegisterSpanType(InnerT);
    FSpanTags.Add(Tag);
    FSpanElems.Add(InnerT);
  end;
  Result := Tag;
end;

procedure TDelSafeHeaderGenerator.CollectSpansFromType(const AType: string);
var
  T, InnerT, RetT: string;
  Params: TStringList;
  I, POf: Integer;
begin
  T := Trim(AType);
  if T = '' then Exit;
  if IsSpanType(T, InnerT) then
  begin
    RegisterSpanType(T);
    CollectSpansFromType(InnerT);
    Exit;
  end;
  if Pos('cfn(', T) = 1 then
  begin
    Params := TStringList.Create;
    try
      if SplitCFnType(T, Params, RetT) then
      begin
        for I := 0 to Params.Count - 1 do
          CollectSpansFromType(Params[I]);
        if (RetT <> '') and (not SameText(RetT, 'Void')) then
          CollectSpansFromType(RetT);
      end;
    finally
      Params.Free;
    end;
    Exit;
  end;
  if Pos('^', T) = 1 then
  begin
    CollectSpansFromType(Copy(T, 2, Length(T)));
    Exit;
  end;
  if Pos('array of ', LowerCase(T)) = 1 then
  begin
    CollectSpansFromType(Trim(Copy(T, 10, Length(T))));
    Exit;
  end;
  if Pos('array[', LowerCase(T)) = 1 then
  begin
    POf := Pos(' of ', T);
    if POf > 0 then
      CollectSpansFromType(Trim(Copy(T, POf + 4, Length(T))));
    Exit;
  end;
end;

function TDelSafeHeaderGenerator.FormatCDeclarator(const AType, AName: string): string;
var
  T, CleanName, DimsPart, ElemT, Brackets, DimTok, InnerT, RetT, ParamsC, ArgDecl: string;
  Params: TStringList;
  PClose, POf, PComma, I: Integer;
begin
  T := Trim(AType);
  CleanName := Trim(AName);

  // Fixed arrays: array[N] of ElemT or array[N, M] of ElemT
  if Pos('array[', LowerCase(T)) = 1 then
  begin
    PClose := Pos(']', T);
    POf := Pos(' of ', T);
    if (PClose > 6) and (POf > PClose) then
    begin
      DimsPart := Trim(Copy(T, 7, PClose - 7));
      ElemT := Trim(Copy(T, POf + 4, Length(T)));
      Brackets := '';
      while DimsPart <> '' do
      begin
        PComma := Pos(',', DimsPart);
        if PComma > 0 then
        begin
          DimTok := Trim(Copy(DimsPart, 1, PComma - 1));
          DimsPart := Trim(Copy(DimsPart, PComma + 1, Length(DimsPart)));
        end
        else
        begin
          DimTok := Trim(DimsPart);
          DimsPart := '';
        end;
        if DimTok <> '' then
          Brackets := Brackets + '[' + DimTok + ']';
      end;
      Exit(FormatCDeclarator(ElemT, CleanName + Brackets));
    end;
  end;

  // C function pointer: cfn(A, B) -> R
  if Pos('cfn(', T) = 1 then
  begin
    Params := TStringList.Create;
    try
      if SplitCFnType(T, Params, RetT) then
      begin
        ParamsC := '';
        for I := 0 to Params.Count - 1 do
        begin
          ArgDecl := FormatCDeclarator(Params[I], '');
          if I > 0 then ParamsC := ParamsC + ', ';
          ParamsC := ParamsC + ArgDecl;
        end;
        if ParamsC = '' then ParamsC := 'void';
        Exit(Format('%s (*%s)(%s)', [MapTypeToC(RetT), CleanName, ParamsC]));
      end;
    finally
      Params.Free;
    end;
  end;

  // Span<T> / Slice<T>
  if IsSpanType(T, InnerT) then
  begin
    Result := 'DelSafeSpan_' + RegisterSpanType(T);
    if CleanName <> '' then
      Result := Result + ' ' + CleanName;
    Exit;
  end;

  // Default scalar / pointer / named record
  Result := MapTypeToC(T);
  if CleanName <> '' then
    Result := Result + ' ' + CleanName;
end;

function TDelSafeHeaderGenerator.FormatLiteralForC(Expr: TASTExpr; out OutCExpr: string): Boolean;
var
  Lit: TASTLiteralExpr;
  Un: TASTUnaryExpr;
  S, Res: string;
  I: Integer;
begin
  Result := False;
  OutCExpr := '';
  if Expr = nil then Exit;

  if Expr is TASTUnaryExpr then
  begin
    Un := TASTUnaryExpr(Expr);
    if (Un.Op = '-') and (Un.Expr is TASTLiteralExpr) and
       (TASTLiteralExpr(Un.Expr).Kind in [lkInt, lkFloat]) then
    begin
      if FormatLiteralForC(Un.Expr, Res) then
      begin
        OutCExpr := '-' + Res;
        Exit(True);
      end;
    end;
    Exit(False);
  end;

  if not (Expr is TASTLiteralExpr) then Exit;
  Lit := TASTLiteralExpr(Expr);
  case Lit.Kind of
    lkInt:
    begin
      S := Trim(Lit.Value);
      if (Length(S) > 1) and (S[1] = '$') then
        OutCExpr := '0x' + Copy(S, 2, Length(S))
      else if (Length(S) > 1) and (S[1] = '%') then
        OutCExpr := '0b' + Copy(S, 2, Length(S))
      else
        OutCExpr := S;
      Result := (OutCExpr <> '');
    end;
    lkFloat:
    begin
      OutCExpr := Trim(Lit.Value);
      Result := (OutCExpr <> '');
    end;
    lkBool:
    begin
      OutCExpr := LowerCase(Trim(Lit.Value));
      Result := (OutCExpr = 'true') or (OutCExpr = 'false');
    end;
    lkString:
    begin
      S := Lit.Value;
      Res := '"';
      for I := 1 to Length(S) do
      begin
        case S[I] of
          '\': Res := Res + '\\';
          '"': Res := Res + '\"';
          #0:  Res := Res + '\0';
          #10: Res := Res + '\n';
          #13: Res := Res + '\r';
          #9:  Res := Res + '\t';
        else
          Res := Res + S[I];
        end;
      end;
      OutCExpr := Res + '"';
      Result := True;
    end;
    lkChar:
    begin
      S := Lit.Value;
      if Length(S) = 0 then
        OutCExpr := '''\0'''
      else
      begin
        case S[1] of
          #0:   OutCExpr := '''\0''';
          #9:   OutCExpr := '''\t''';
          #10:  OutCExpr := '''\n''';
          #13:  OutCExpr := '''\r''';
          '\':  OutCExpr := '''\\''';
          '''': OutCExpr := '''\''''';
        else
          OutCExpr := '''' + S[1] + '''';
        end;
      end;
      Result := True;
    end;
  end;
end;

procedure TDelSafeHeaderGenerator.EmitSpanTypedefs(EmitUserTypedSpans: Boolean);
var
  I: Integer;
  ElemT, CleanElem, Line: string;
  IsUserType, EmittedAny: Boolean;
begin
  EmittedAny := False;
  for I := 0 to FSpanTags.Count - 1 do
  begin
    ElemT := FSpanElems[I];
    CleanElem := ElemT;
    while Pos('^', CleanElem) = 1 do
      Delete(CleanElem, 1, 1);
    IsUserType := FUserTypeNames.IndexOf(Trim(CleanElem)) >= 0;
    if IsUserType = EmitUserTypedSpans then
    begin
      Emit(Format('#ifndef DELSAFE_SPAN_%s_DEFINED', [FSpanTags[I]]));
      Emit(Format('#define DELSAFE_SPAN_%s_DEFINED', [FSpanTags[I]]));
      Line := Format('typedef struct { %s* ptr; size_t len; } DelSafeSpan_%s;',
        [MapTypeToC(ElemT), FSpanTags[I]]);
      Emit(Line);
      Emit('#endif');
      EmittedAny := True;
    end;
  end;
  if EmittedAny then Emit('');
end;

procedure TDelSafeHeaderGenerator.EmitRecordTypeDef(Rec: TASTRecordDecl);
var
  I: Integer;
  Field: TASTRecordField;
  Keyword, AttrStr: string;
begin
  if Rec.GenericParams.Count > 0 then Exit;

  if Rec.DocComment <> '' then
  begin
    Emit('/*');
    Emit(' * ' + StringReplace(Rec.DocComment, sLineBreak, sLineBreak + ' * ', [rfReplaceAll]));
    Emit(' */');
  end;

  if Rec.IsUnion then Keyword := 'union' else Keyword := 'struct';
  AttrStr := '';
  if Rec.IsPacked and Rec.HasBitfields then
    AttrStr := AttrStr + ' DELSAFE_BITPACKED'
  else if Rec.IsPacked then
    AttrStr := AttrStr + ' DELSAFE_PACKED';
  if Rec.AlignBytes > 0 then
    AttrStr := AttrStr + Format(' DELSAFE_ALIGNED(%d)', [Rec.AlignBytes]);

  Emit('typedef ' + Keyword + ' {');
  for I := 0 to Rec.Fields.Count - 1 do
  begin
    Field := TASTRecordField(Rec.Fields[I]);
    if Field.BitWidth > 0 then
      Emit('    ' + FormatCDeclarator(Field.TypeName, Field.Name) + Format(' : %d;', [Field.BitWidth]))
    else
      Emit('    ' + FormatCDeclarator(Field.TypeName, Field.Name) + ';');
  end;
  if AttrStr <> '' then
    Emit(Format('}%s %s;', [AttrStr, Rec.Name]))
  else
    Emit(Format('} %s;', [Rec.Name]));
  Emit('');
end;

function TDelSafeHeaderGenerator.BuildFuncPrototype(Func: TASTFunction): string;
var
  I: Integer;
  Param: TASTParam;
  ParamsStr, ParamDecl, SymName, Prefix, CallConv: string;
begin
  ParamsStr := '';
  for I := 0 to Func.Params.Count - 1 do
  begin
    Param := TASTParam(Func.Params[I]);
    if Param.Ownership = owMutBorrow then
    begin
      if Pos('cfn(', Trim(Param.TypeName)) = 1 then
        ParamDecl := FormatCDeclarator(Param.TypeName, '*' + Param.Name)
      else
        ParamDecl := MapTypeToC(Param.TypeName) + '* ' + Param.Name;
    end
    else
      ParamDecl := FormatCDeclarator(Param.TypeName, Param.Name);

    if ParamsStr <> '' then
      ParamsStr := ParamsStr + ', ';
    ParamsStr := ParamsStr + ParamDecl;
  end;

  if Func.IsVariadic and (ParamsStr <> '') then
    ParamsStr := ParamsStr + ', ...'
  else if ParamsStr = '' then
    ParamsStr := 'void';

  SymName := Trim(Func.LinkName);
  if SymName = '' then
    SymName := Func.Name;

  Prefix := 'DELSAFE_API ';
  if Func.IsNoReturn then
    Prefix := Prefix + 'DELSAFE_NORETURN ';

  CallConv := '';
  if SameText(Func.ExportAbi, 'stdcall') then
    CallConv := 'DELSAFE_STDCALL ';

  Result := Format('%s%s %s%s(%s);', [Prefix, MapTypeToC(Func.ReturnType), CallConv, SymName, ParamsStr]);
end;

function TDelSafeHeaderGenerator.Generate(AModule: TASTModule): string;
var
  GuardName, VarItem, DimsStr, ConstCVal: string;
  I, VIdx, DIdx: Integer;
  Func: TASTFunction;
  Rec: TASTRecordDecl;
  Field: TASTRecordField;
  ConstDecl: TASTConstDecl;
  HasExports, HasConsts: Boolean;
begin
  FModule := AModule;
  FOutput.Clear;
  FSpanTags.Clear;
  FSpanElems.Clear;
  FUserTypeNames.Clear;

  // Collect module-defined user type names for span ordering
  for I := 0 to AModule.Types.Count - 1 do
  begin
    if AModule.Types[I] is TASTRecordDecl then
      FUserTypeNames.Add(TASTRecordDecl(AModule.Types[I]).Name)
    else if AModule.Types[I] is TASTEnumDecl then
      FUserTypeNames.Add(TASTEnumDecl(AModule.Types[I]).Name)
    else if AModule.Types[I] is TASTTypeAliasDecl then
      FUserTypeNames.Add(TASTTypeAliasDecl(AModule.Types[I]).Name)
    else if AModule.Types[I] is TASTSubrangeDecl then
      FUserTypeNames.Add(TASTSubrangeDecl(AModule.Types[I]).Name)
    else if AModule.Types[I] is TASTArrayDecl then
      FUserTypeNames.Add(TASTArrayDecl(AModule.Types[I]).Name);
  end;

  // Determine whether module has explicit export functions
  HasExports := False;
  for I := 0 to AModule.Functions.Count - 1 do
  begin
    Func := TASTFunction(AModule.Functions[I]);
    if Func.IsExport and (Func.GenericParams.Count = 0) then
    begin
      HasExports := True;
      Break;
    end;
  end;

  // Pre-collect Span<T> / Slice<T> types from non-generic types and exported functions
  for I := 0 to AModule.Types.Count - 1 do
  begin
    if AModule.Types[I] is TASTRecordDecl then
    begin
      Rec := TASTRecordDecl(AModule.Types[I]);
      if Rec.GenericParams.Count = 0 then
        for VIdx := 0 to Rec.Fields.Count - 1 do
        begin
          Field := TASTRecordField(Rec.Fields[VIdx]);
          CollectSpansFromType(Field.TypeName);
        end;
    end
    else if AModule.Types[I] is TASTTypeAliasDecl then
      CollectSpansFromType(TASTTypeAliasDecl(AModule.Types[I]).TargetType)
    else if AModule.Types[I] is TASTArrayDecl then
      CollectSpansFromType(TASTArrayDecl(AModule.Types[I]).ElemType);
  end;

  for I := 0 to AModule.Functions.Count - 1 do
  begin
    Func := TASTFunction(AModule.Functions[I]);
    if Func.GenericParams.Count > 0 then Continue;
    if (HasExports and Func.IsExport) or ((not HasExports) and (not Func.IsExtern)) then
    begin
      CollectSpansFromType(Func.ReturnType);
      for VIdx := 0 to Func.Params.Count - 1 do
        CollectSpansFromType(TASTParam(Func.Params[VIdx]).TypeName);
    end;
  end;

  GuardName := 'DELSAFE_' + UpperCase(StringReplace(AModule.Name, '-', '_', [rfReplaceAll])) + '_H';

  Emit('/* ========================================================================== */');
  Emit('/*  C Header automatically generated by the DelSafe Compiler (delsafec)       */');
  Emit(Format('/*  Module: %s                                                         */', [AModule.Name]));
  Emit('/*  Standard: C99 / C++ compatible with native binary ABI                   */');
  Emit('/* ========================================================================== */');
  Emit('');
  Emit(Format('#ifndef %s', [GuardName]));
  Emit(Format('#define %s', [GuardName]));
  Emit('');
  Emit('#include <stdint.h>');
  Emit('#include <stdbool.h>');
  Emit('#include <stddef.h>');
  Emit('');
  Emit('#ifdef __cplusplus');
  Emit('extern "C" {');
  Emit('#endif');
  Emit('');
  Emit('#if defined(_WIN32) || defined(__CYGWIN__)');
  Emit('  #if defined(DELSAFE_BUILD_DLL)');
  Emit('    #define DELSAFE_API __declspec(dllexport)');
  Emit('  #else');
  Emit('    #define DELSAFE_API __declspec(dllimport)');
  Emit('  #endif');
  Emit('  #define DELSAFE_STDCALL __stdcall');
  Emit('#else');
  Emit('  #if defined(DELSAFE_BUILD_DLL)');
  Emit('    #define DELSAFE_API __attribute__((visibility("default")))');
  Emit('  #else');
  Emit('    #define DELSAFE_API');
  Emit('  #endif');
  Emit('  #define DELSAFE_STDCALL');
  Emit('#endif');
  Emit('');
  Emit('#if defined(__GNUC__) || defined(__clang__)');
  Emit('  #define DELSAFE_PACKED __attribute__((packed))');
  Emit('  #define DELSAFE_ALIGNED(n) __attribute__((aligned(n)))');
  Emit('  #define DELSAFE_NORETURN __attribute__((noreturn))');
  Emit('#elif defined(_MSC_VER)');
  Emit('  #define DELSAFE_PACKED');
  Emit('  #define DELSAFE_ALIGNED(n) __declspec(align(n))');
  Emit('  #define DELSAFE_NORETURN __declspec(noreturn)');
  Emit('#else');
  Emit('  #define DELSAFE_PACKED');
  Emit('  #define DELSAFE_ALIGNED(n)');
  Emit('  #define DELSAFE_NORETURN');
  Emit('#endif');
  Emit('#if defined(_WIN32) && defined(__GNUC__) && !defined(__clang__)');
  Emit('  #define DELSAFE_BITPACKED __attribute__((packed, gcc_struct))');
  Emit('#elif defined(__GNUC__) || defined(__clang__)');
  Emit('  #define DELSAFE_BITPACKED __attribute__((packed))');
  Emit('#else');
  Emit('  #define DELSAFE_BITPACKED');
  Emit('#endif');
  Emit('');

  // Exported compile-time constants
  HasConsts := False;
  for I := 0 to AModule.Constants.Count - 1 do
  begin
    ConstDecl := TASTConstDecl(AModule.Constants[I]);
    if (ConstDecl.SourceModule = '') and
       (ConstDecl.IsPublic or (not AModule.HasExplicitPub)) and
       FormatLiteralForC(ConstDecl.ValueExpr, ConstCVal) then
    begin
      if not HasConsts then
      begin
        Emit('/* --- Exported Constants --- */');
        HasConsts := True;
      end;
      Emit(Format('#define %s %s', [ConstDecl.Name, ConstCVal]));
    end;
  end;
  if HasConsts then Emit('');

  // Span<T> typedefs for primitive / pointer elements (needed by records)
  EmitSpanTypedefs(False);

  // Declare types/records/enums/aliases/subranges/arrays
  if AModule.Types.Count > 0 then
  begin
    Emit('/* --- Exported Types and Records --- */');
    for I := 0 to AModule.Types.Count - 1 do
    begin
      if AModule.Types[I] is TASTRecordDecl then
        EmitRecordTypeDef(TASTRecordDecl(AModule.Types[I]))
      else if AModule.Types[I] is TASTEnumDecl then
      begin
        Emit('typedef enum {');
        for VIdx := 0 to TASTEnumDecl(AModule.Types[I]).Variants.Count - 1 do
        begin
          VarItem := TASTEnumDecl(AModule.Types[I]).Name + '_' +
            TASTEnumVariant(TASTEnumDecl(AModule.Types[I]).Variants[VIdx]).Name;
          if VIdx < TASTEnumDecl(AModule.Types[I]).Variants.Count - 1 then
            Emit('    ' + VarItem + ',')
          else
            Emit('    ' + VarItem);
        end;
        Emit(Format('} %s;', [TASTEnumDecl(AModule.Types[I]).Name]));
        Emit('');
      end
      else if AModule.Types[I] is TASTTypeAliasDecl then
      begin
        Emit('typedef ' + FormatCDeclarator(
          TASTTypeAliasDecl(AModule.Types[I]).TargetType,
          TASTTypeAliasDecl(AModule.Types[I]).Name) + ';');
        Emit('');
      end
      else if AModule.Types[I] is TASTSubrangeDecl then
      begin
        if SameText(TASTSubrangeDecl(AModule.Types[I]).BaseType, 'Char') then
          Emit(Format('typedef char %s;', [TASTSubrangeDecl(AModule.Types[I]).Name]))
        else
          Emit(Format('typedef int32_t %s;', [TASTSubrangeDecl(AModule.Types[I]).Name]));
        Emit('');
      end
      else if AModule.Types[I] is TASTArrayDecl then
      begin
        if TASTArrayDecl(AModule.Types[I]).Dims.Count = 0 then
          Emit(Format('typedef %s* %s;', [
            MapTypeToC(TASTArrayDecl(AModule.Types[I]).ElemType),
            TASTArrayDecl(AModule.Types[I]).Name]))
        else
        begin
          DimsStr := '';
          for DIdx := 0 to TASTArrayDecl(AModule.Types[I]).Dims.Count - 1 do
            DimsStr := DimsStr + '[' + TASTArrayDecl(AModule.Types[I]).Dims[DIdx] + ']';
          Emit(Format('typedef %s %s%s;', [
            MapTypeToC(TASTArrayDecl(AModule.Types[I]).ElemType),
            TASTArrayDecl(AModule.Types[I]).Name,
            DimsStr]));
        end;
        Emit('');
      end;
    end;
  end;

  // Span<T> typedefs for user-defined record/enum/alias elements
  EmitSpanTypedefs(True);

  // Declare exported functions
  Emit('/* --- Exported Functions with C Calling Convention (cdecl) --- */');
  for I := 0 to AModule.Functions.Count - 1 do
  begin
    Func := TASTFunction(AModule.Functions[I]);
    if Func.GenericParams.Count > 0 then Continue;
    if (HasExports and Func.IsExport) or ((not HasExports) and (not Func.IsExtern)) then
    begin
      if Func.DocComment <> '' then
      begin
        Emit('/*');
        Emit(' * ' + StringReplace(Func.DocComment, sLineBreak, sLineBreak + ' * ', [rfReplaceAll]));
        Emit(' */');
      end;
      Emit(BuildFuncPrototype(Func));
      Emit('');
    end;
  end;

  Emit('#ifdef __cplusplus');
  Emit('}');
  Emit('#endif');
  Emit('');
  Emit(Format('#endif /* %s */', [GuardName]));

  Result := FOutput.Text;
end;

function GenerateCHeader(AModule: TASTModule): string;
var
  Gen: TDelSafeHeaderGenerator;
begin
  Gen := TDelSafeHeaderGenerator.Create;
  try
    Result := Gen.Generate(AModule);
  finally
    Gen.Free;
  end;
end;

procedure SaveCHeaderToFile(AModule: TASTModule; const FilePath: string);
var
  HeaderCode: string;
  SL: TStringList;
begin
  HeaderCode := GenerateCHeader(AModule);
  SL := TStringList.Create;
  try
    SL.Text := HeaderCode;
    ForceDirectories(ExtractFileDir(FilePath));
    SL.SaveToFile(FilePath);
  finally
    SL.Free;
  end;
end;

end.
