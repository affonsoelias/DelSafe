unit uDelSafeBindgen;

{$mode objfpc}{$H+}

// =============================================================================
// uDelSafeBindgen — Automatic C Header & Pascal Unit FFI Generator
// -----------------------------------------------------------------------------
// Purpose:        Generates typed DelSafe wrapper modules from C .h headers
//                 (via Clang AST JSON) or Free Pascal .pas unit interfaces.
// Inputs/Outputs: .h / .pas file -> .dels FFI binding module (`delsafec bindgen`).
// Used by:        delsafec.lpr
// Docs:           docs/compiler-guide/05_TOOLING_ECOSYSTEM.md
// =============================================================================

interface

uses
  SysUtils, Classes, fpjson, jsonparser, uDelSafeToolchain;

type
  TBindgenOptions = record
    InputFile: string;
    OutputFile: string;
    ModuleName: string;
    LibName: string;
    IsPascal: Boolean;
    ToStdout: Boolean;
    IncludePaths: TStringList;
  end;

function GenerateBindingsFromCHeader(const Opts: TBindgenOptions; out GeneratedCode, ErrMsg: string): Boolean;
function GenerateBindingsFromPascalUnit(const Opts: TBindgenOptions; out GeneratedCode, ErrMsg: string): Boolean;
function HandleBindgen(const Opts: TBindgenOptions; out ErrMsg: string): Boolean;

implementation

const
  DELSAFE_KEYWORDS: array[0..65] of string = (
    'module', 'program', 'interface', 'implementation', 'initialization', 'finalization',
    'import', 'as', 'public', 'private', 'extern', 'export', 'cdecl', 'pascal',
    'type', 'record', 'union', 'enum', 'trait', 'impl', 'array', 'of', 'set', 'map',
    'function', 'procedure', 'is', 'contract', 'require', 'ensure',
    'const', 'var', 'let',
    'begin', 'end', 'if', 'then', 'else', 'while', 'do', 'for', 'in', 'to', 'downto',
    'repeat', 'until', 'break', 'continue', 'match', 'with', 'case', 'return', 'asm',
    'defer', 'try', 'except', 'raise', 'unsafe', 'async', 'await', 'spawn', 'yield',
    'take', 'borrow', 'mut', 'and'
  );
  DELSAFE_KEYWORDS_2: array[0..11] of string = (
    'or', 'not', 'xor', 'shl', 'shr', 'implies', 'true', 'false', 'nil', 'mod', 'div', 'result'
  );

function IsDelSafeKeyword(const S: string): Boolean;
var
  LowS: string;
  I: Integer;
begin
  LowS := LowerCase(S);
  for I := Low(DELSAFE_KEYWORDS) to High(DELSAFE_KEYWORDS) do
    if LowS = DELSAFE_KEYWORDS[I] then Exit(True);
  for I := Low(DELSAFE_KEYWORDS_2) to High(DELSAFE_KEYWORDS_2) do
    if LowS = DELSAFE_KEYWORDS_2[I] then Exit(True);
  Result := False;
end;

function SanitizeDelSafeIdent(const RawName: string; out WasRenamed: Boolean): string;
var
  I: Integer;
  S: string;
begin
  S := Trim(RawName);
  Result := '';
  for I := 1 to Length(S) do
  begin
    if S[I] in ['a'..'z', 'A'..'Z', '0'..'9', '_'] then
      Result := Result + S[I]
    else
      Result := Result + '_';
  end;
  if Result = '' then
    Result := '_unnamed';
  if Result[1] in ['0'..'9'] then
    Result := '_' + Result;
  if IsDelSafeKeyword(Result) then
    Result := Result + '_';
  WasRenamed := (Result <> Trim(RawName));
end;

function DeriveBindgenModuleName(const InputFile, OutputFile, ExplicitMod: string): string;
var
  Base: string;
  Dummy: Boolean;
begin
  if Trim(ExplicitMod) <> '' then
    Exit(SanitizeDelSafeIdent(Trim(ExplicitMod), Dummy));
  if Trim(OutputFile) <> '' then
  begin
    Base := ChangeFileExt(ExtractFileName(OutputFile), '');
    if Base <> '' then
      Exit(SanitizeDelSafeIdent(Base, Dummy));
  end;
  Base := ChangeFileExt(ExtractFileName(InputFile), '') + '_bindings';
  Result := SanitizeDelSafeIdent(Base, Dummy);
end;

function NormalizePathCompare(const P: string): string;
begin
  Result := LowerCase(StringReplace(Trim(P), '\', '/', [rfReplaceAll]));
end;

function StripCQualifiers(const RawT: string): string;
var
  S: string;
  Changed: Boolean;
begin
  S := Trim(RawT);
  repeat
    Changed := False;
    if Pos('const ', S) = 1 then begin S := Trim(Copy(S, 7, Length(S))); Changed := True; end
    else if Pos('volatile ', S) = 1 then begin S := Trim(Copy(S, 10, Length(S))); Changed := True; end
    else if Pos('restrict ', S) = 1 then begin S := Trim(Copy(S, 10, Length(S))); Changed := True; end
    else if Pos('__restrict ', S) = 1 then begin S := Trim(Copy(S, 12, Length(S))); Changed := True; end
    else if Pos('struct ', S) = 1 then begin S := Trim(Copy(S, 8, Length(S))); Changed := True; end
    else if Pos('union ', S) = 1 then begin S := Trim(Copy(S, 7, Length(S))); Changed := True; end
    else if Pos('enum ', S) = 1 then begin S := Trim(Copy(S, 6, Length(S))); Changed := True; end;
  until not Changed;
  Result := S;
end;

function SplitCParamList(const S: string; OutList: TStrings): Boolean;
var
  I, Depth: Integer;
  Cur: string;
  Ch: Char;
begin
  OutList.Clear;
  Cur := '';
  Depth := 0;
  for I := 1 to Length(S) do
  begin
    Ch := S[I];
    if Ch in ['(', '[', '<'] then Inc(Depth)
    else if (Ch in [')', ']', '>']) and (Depth > 0) then Dec(Depth);
    if (Ch = ',') and (Depth = 0) then
    begin
      if Trim(Cur) <> '' then OutList.Add(Trim(Cur));
      Cur := '';
    end
    else
      Cur := Cur + Ch;
  end;
  if Trim(Cur) <> '' then OutList.Add(Trim(Cur));
  Result := True;
end;

function MapCQualTypeToDelSafe(const QualType: string): string;
var
  S, RetStr, ParamsRaw, Dims, ElemStr, MappedParams, PType: string;
  PStar, POpen, PClose, PBrk, I: Integer;
  Depth: Integer;
  Params: TStringList;
  Dummy: Boolean;
begin
  S := Trim(QualType);
  if S = '' then Exit('Void');

  // Remove trailing whitespace around * and []
  S := StringReplace(S, ' *const', '*', [rfReplaceAll]);
  S := StringReplace(S, ' *restrict', '*', [rfReplaceAll]);
  S := StringReplace(S, ' *__restrict', '*', [rfReplaceAll]);
  S := StringReplace(S, ' *volatile', '*', [rfReplaceAll]);

  // Function pointer pattern: Ret (*)(P1, P2)
  PStar := Pos('(*)(', S);
  if PStar > 0 then
  begin
    RetStr := Trim(Copy(S, 1, PStar - 1));
    ParamsRaw := Copy(S, PStar + 4, Length(S));
    // Find matching ')' for parameter list
    Depth := 1;
    PClose := 0;
    for I := 1 to Length(ParamsRaw) do
    begin
      if ParamsRaw[I] = '(' then Inc(Depth)
      else if ParamsRaw[I] = ')' then
      begin
        Dec(Depth);
        if Depth = 0 then
        begin
          PClose := I;
          Break;
        end;
      end;
    end;
    if PClose > 0 then
      ParamsRaw := Trim(Copy(ParamsRaw, 1, PClose - 1));

    Params := TStringList.Create;
    try
      SplitCParamList(ParamsRaw, Params);
      MappedParams := '';
      for I := 0 to Params.Count - 1 do
      begin
        PType := Trim(Params[I]);
        if (Params.Count = 1) and SameText(PType, 'void') then Break;
        if PType = '...' then Continue;
        if MappedParams <> '' then MappedParams := MappedParams + ', ';
        MappedParams := MappedParams + MapCQualTypeToDelSafe(PType);
      end;
      RetStr := MapCQualTypeToDelSafe(RetStr);
      if SameText(RetStr, 'Void') then
        Exit('extern c procedure(' + MappedParams + ')')
      else
        Exit('extern c function(' + MappedParams + ') return ' + RetStr);
    finally
      Params.Free;
    end;
  end;

  // Fixed arrays: Elem [N] or Elem [N][M]
  PBrk := Pos('[', S);
  if (PBrk > 0) and (S[Length(S)] = ']') then
  begin
    // Ensure '[' is not inside function pointer parentheses
    POpen := Pos('(', S);
    if (POpen = 0) or (PBrk < POpen) then
    begin
      ElemStr := Trim(Copy(S, 1, PBrk - 1));
      ParamsRaw := Trim(Copy(S, PBrk, Length(S)));
      Dims := '';
      while (Length(ParamsRaw) >= 2) and (ParamsRaw[1] = '[') do
      begin
        PClose := Pos(']', ParamsRaw);
        if PClose <= 1 then Break;
        RetStr := Trim(Copy(ParamsRaw, 2, PClose - 2));
        if RetStr = '' then Break;
        if Dims <> '' then Dims := Dims + ', ';
        Dims := Dims + RetStr;
        ParamsRaw := Trim(Copy(ParamsRaw, PClose + 1, Length(ParamsRaw)));
      end;
      if (Dims <> '') and (ParamsRaw = '') then
        Exit('array[' + Dims + '] of ' + MapCQualTypeToDelSafe(ElemStr));
    end;
  end;

  // Pointer types
  S := StripCQualifiers(S);
  if (Length(S) > 0) and (S[Length(S)] = '*') then
  begin
    ElemStr := Trim(Copy(S, 1, Length(S) - 1));
    // Preserve const char* check before stripping qualifiers
    if (LowerCase(Trim(StripCQualifiers(ElemStr))) = 'char') and (Pos('const ', Trim(QualType)) = 1) then
      Exit('CStr');
    if (Pos('const char', QualType) > 0) and (LowerCase(Trim(StripCQualifiers(ElemStr))) = 'char') then
      Exit('CStr');
    ElemStr := StripCQualifiers(ElemStr);
    if LowerCase(ElemStr) = 'void' then
      Exit('Pointer');
    if LowerCase(ElemStr) = 'char' then
      Exit('^CChar');
    Exit('^' + MapCQualTypeToDelSafe(ElemStr));
  end;

  // Scalar normalization
  if S = 'void' then Exit('Void');
  if (S = 'char') or (S = 'signed char') then Exit('CChar');
  if (S = 'unsigned char') or (S = 'uint8_t') then Exit('UInt8');
  if (S = 'int8_t') then Exit('Int8');
  if (S = 'short') or (S = 'short int') or (S = 'signed short') or (S = 'signed short int') then Exit('CShort');
  if (S = 'unsigned short') or (S = 'unsigned short int') or (S = 'uint16_t') then Exit('UInt16');
  if (S = 'int16_t') then Exit('Int16');
  if (S = 'int') or (S = 'signed int') or (S = 'signed') then Exit('CInt');
  if (S = 'unsigned int') or (S = 'unsigned') then Exit('CUInt');
  if (S = 'int32_t') then Exit('Int32');
  if (S = 'uint32_t') then Exit('UInt32');
  if (S = 'long') or (S = 'long int') or (S = 'signed long') or (S = 'signed long int') then Exit('CLong');
  if (S = 'unsigned long') or (S = 'unsigned long int') then Exit('CULong');
  if (S = 'long long') or (S = 'long long int') or (S = 'signed long long') or (S = 'signed long long int') or (S = 'int64_t') then Exit('Int64');
  if (S = 'unsigned long long') or (S = 'unsigned long long int') or (S = 'uint64_t') then Exit('UInt64');
  if (S = 'size_t') or (S = 'uintptr_t') then Exit('USize');
  if (S = 'ssize_t') or (S = 'ptrdiff_t') or (S = 'intptr_t') then Exit('ISize');
  if (S = 'float') then Exit('Float32');
  if (S = 'double') or (S = 'long double') then Exit('Float64');
  if (S = '_Bool') or (S = 'bool') then Exit('Bool');
  if (S = 'va_list') or (S = '__gnuc_va_list') or (S = '__builtin_va_list') then Exit('Pointer');

  // Remove any remaining "const" inside typedef sugar like "const MyType"
  S := StripCQualifiers(S);
  Result := SanitizeDelSafeIdent(S, Dummy);
end;

function GetNodeFilePath(Node: TJSONObject): string;
var
  LocObj, SubObj, RangeObj: TJSONObject;
  D: TJSONData;
begin
  Result := '';
  if Node = nil then Exit;
  D := Node.Find('loc');
  if (D <> nil) and (D.JSONType = jtObject) then
  begin
    LocObj := TJSONObject(D);
    Result := LocObj.Get('file', '');
    if Result <> '' then Exit;
    D := LocObj.Find('expansionLoc');
    if (D <> nil) and (D.JSONType = jtObject) then
    begin
      SubObj := TJSONObject(D);
      Result := SubObj.Get('file', '');
      if Result <> '' then Exit;
    end;
    D := LocObj.Find('spellingLoc');
    if (D <> nil) and (D.JSONType = jtObject) then
    begin
      SubObj := TJSONObject(D);
      Result := SubObj.Get('file', '');
      if Result <> '' then Exit;
    end;
  end;
  D := Node.Find('range');
  if (D <> nil) and (D.JSONType = jtObject) then
  begin
    RangeObj := TJSONObject(D);
    D := RangeObj.Find('begin');
    if (D <> nil) and (D.JSONType = jtObject) then
      Result := TJSONObject(D).Get('file', '');
  end;
end;

function TryParseDefineLiteral(const RawVal: string; out DelType, DelLit: string): Boolean;
var
  V, LowV, HexDigits: string;
  I: Integer;
  HasDot, IsInt: Boolean;
begin
  Result := False;
  DelType := '';
  DelLit := '';
  V := Trim(RawVal);
  // Strip single balanced outer parens like (-1) or (0x10)
  while (Length(V) >= 2) and (V[1] = '(') and (V[Length(V)] = ')') do
    V := Trim(Copy(V, 2, Length(V) - 2));
  if V = '' then Exit;

  // String literal
  if (Length(V) >= 2) and (V[1] = '"') and (V[Length(V)] = '"') then
  begin
    DelType := 'String';
    DelLit := V;
    Exit(True);
  end;

  // Char literal
  if (Length(V) >= 3) and (V[1] = '''') and (V[Length(V)] = '''') then
  begin
    DelType := 'Char';
    DelLit := V;
    Exit(True);
  end;

  // Strip C integer/float suffixes (u, U, l, L, f, F) carefully
  LowV := LowerCase(V);
  if (Pos('0x', LowV) = 1) or (Pos('-0x', LowV) = 1) then
  begin
    if Pos('-0x', LowV) = 1 then
      HexDigits := Copy(V, 4, Length(V))
    else
      HexDigits := Copy(V, 3, Length(V));
    while (Length(HexDigits) > 0) and (UpCase(HexDigits[Length(HexDigits)]) in ['U', 'L']) do
      Delete(HexDigits, Length(HexDigits), 1);
    if HexDigits = '' then Exit;
    for I := 1 to Length(HexDigits) do
      if not (HexDigits[I] in ['0'..'9', 'a'..'f', 'A'..'F']) then Exit;
    if Pos('-0x', LowV) = 1 then
      DelLit := '-$' + HexDigits
    else
      DelLit := '$' + HexDigits;
    DelType := 'Int64';
    Exit(True);
  end;

  // Decimal int or float
  while (Length(V) > 1) and (UpCase(V[Length(V)]) in ['U', 'L', 'F']) do
    Delete(V, Length(V), 1);

  I := 1;
  if V[1] = '-' then I := 2;
  if I > Length(V) then Exit;
  HasDot := False;
  IsInt := True;
  while I <= Length(V) do
  begin
    if V[I] in ['0'..'9'] then
      Inc(I)
    else if (V[I] = '.') and (not HasDot) then
    begin
      HasDot := True;
      IsInt := False;
      Inc(I);
    end
    else
      Exit;
  end;
  if HasDot then
  begin
    DelType := 'Float64';
    DelLit := V;
    Exit(True);
  end;
  if IsInt then
  begin
    DelType := 'Int64';
    DelLit := V;
    Exit(True);
  end;
end;

procedure ExtractCDefinesFromFile(const HeaderFile: string; ConstNames, ConstLines: TStrings);
var
  SL: TStringList;
  I, P, Sp: Integer;
  Line, Rest, MacroName, MacroVal, DelT, DelL: string;
  InBlockComment, Dummy: Boolean;
begin
  SL := TStringList.Create;
  InBlockComment := False;
  try
    SL.LoadFromFile(HeaderFile);
    for I := 0 to SL.Count - 1 do
    begin
      Line := Trim(SL[I]);
      if InBlockComment then
      begin
        P := Pos('*/', Line);
        if P > 0 then
        begin
          InBlockComment := False;
          Line := Trim(Copy(Line, P + 2, Length(Line)));
        end
        else
          Continue;
      end;
      // Strip inline // comment and /* ... */ if closed
      P := Pos('/*', Line);
      while P > 0 do
      begin
        Sp := Pos('*/', Copy(Line, P + 2, Length(Line)));
        if Sp > 0 then
        begin
          Line := Copy(Line, 1, P - 1) + ' ' + Copy(Line, P + 2 + Sp + 1, Length(Line));
          P := Pos('/*', Line);
        end
        else
        begin
          Line := Trim(Copy(Line, 1, P - 1));
          InBlockComment := True;
          Break;
        end;
      end;
      P := Pos('//', Line);
      if P > 0 then
        Line := Trim(Copy(Line, 1, P - 1));
      Line := Trim(Line);

      if Pos('#define', Line) <> 1 then Continue;
      Rest := Trim(Copy(Line, 8, Length(Line)));
      if Rest = '' then Continue;
      // Extract macro name up to first whitespace or '('
      Sp := 1;
      while (Sp <= Length(Rest)) and (Rest[Sp] in ['a'..'z', 'A'..'Z', '0'..'9', '_']) do
        Inc(Sp);
      if Sp <= 1 then Continue;
      MacroName := Copy(Rest, 1, Sp - 1);
      // Skip function-like macros: #define FOO(x) ...
      if (Sp <= Length(Rest)) and (Rest[Sp] = '(') then Continue;
      MacroVal := Trim(Copy(Rest, Sp, Length(Rest)));
      if TryParseDefineLiteral(MacroVal, DelT, DelL) then
      begin
        MacroName := SanitizeDelSafeIdent(MacroName, Dummy);
        if ConstNames.IndexOf(MacroName) < 0 then
        begin
          ConstNames.Add(MacroName);
          ConstLines.Add(Format('    %s: %s = %s;', [MacroName, DelT, DelL]));
        end;
      end;
    end;
  finally
    SL.Free;
  end;
end;

function ExtractEnumConstIntValue(ECNode: TJSONObject; out Val: Int64): Boolean;
var
  InnerArr: TJSONArray;
  Child, UnChild: TJSONObject;
  ChildInner: TJSONArray;
  D: TJSONData;
  I: Integer;
  ValStr: string;
begin
  Result := False;
  Val := 0;
  D := ECNode.Find('inner');
  if (D = nil) or (D.JSONType <> jtArray) then Exit;
  InnerArr := TJSONArray(D);
  for I := 0 to InnerArr.Count - 1 do
  begin
    if InnerArr[I].JSONType <> jtObject then Continue;
    Child := TJSONObject(InnerArr[I]);
    if Child.Get('kind', '') = 'ConstantExpr' then
    begin
      ValStr := Child.Get('value', '');
      if (ValStr <> '') and TryStrToInt64(ValStr, Val) then Exit(True);
      D := Child.Find('inner');
      if (D <> nil) and (D.JSONType = jtArray) and (TJSONArray(D).Count > 0) and (TJSONArray(D)[0].JSONType = jtObject) then
        Child := TJSONObject(TJSONArray(D)[0]);
    end;
    if Child.Get('kind', '') = 'IntegerLiteral' then
    begin
      ValStr := Child.Get('value', '');
      if TryStrToInt64(ValStr, Val) then Exit(True);
    end
    else if (Child.Get('kind', '') = 'UnaryOperator') and (Child.Get('opcode', '') = '-') then
    begin
      D := Child.Find('inner');
      if (D <> nil) and (D.JSONType = jtArray) then
      begin
        ChildInner := TJSONArray(D);
        if (ChildInner.Count > 0) and (ChildInner[0].JSONType = jtObject) then
        begin
          UnChild := TJSONObject(ChildInner[0]);
          if (UnChild.Get('kind', '') = 'IntegerLiteral') and TryStrToInt64(UnChild.Get('value', ''), Val) then
          begin
            Val := -Val;
            Exit(True);
          end;
        end;
      end;
    end;
  end;
end;

function GenerateBindingsFromCHeader(const Opts: TBindgenOptions; out GeneratedCode, ErrMsg: string): Boolean;
var
  Info: TToolchainInfo;
  ClangParams, JsonText, ErrText, AbsHeader, NormHeader, HeaderBase, CurFile, NodeFile: string;
  ModName, RecId, RecName, TagUsed, FieldName, FieldType, RawQual, RetC, FuncName, OrigFuncName, ParamsStr, ParamName, ParamType, AliasTarget: string;
  Code, I, J, K, POpen, ArgIdx: Integer;
  RootData, D, TypeData: TJSONData;
  RootObj, NodeObj, ChildObj, RecObj, RefObj: TJSONObject;
  TopInner, SelectedNodes, RecInner, TypedefInner: TJSONArray;
  AnonIdList, AnonNameList, ConsumedTypedefIds, CompleteRecNames: TStringList;
  ConstNames, ConstLines, TypeNames, TypeLines, FuncNames, FuncLines: TStringList;
  ForwardOpaqueNodes: TFPList;
  IsPacked, HasFields, HasCompound, HasVarArgs, WasRenamed, MatchFile: Boolean;
  EnumNextVal, ExplicitVal: Int64;
  OutSL: TStringList;
begin
  Result := False;
  GeneratedCode := '';
  ErrMsg := '';

  if not FileExists(Opts.InputFile) then
  begin
    ErrMsg := Format('Input header file not found: "%s"', [Opts.InputFile]);
    Exit(False);
  end;

  Info := DetectToolchain;
  if not Info.ClangFound then
  begin
    ErrMsg := 'Clang is required for C header bindgen ("clang -Xclang -ast-dump=json"). Run "delsafec --doctor" to check your toolchain.';
    Exit(False);
  end;

  AbsHeader := ExpandFileName(Opts.InputFile);
  NormHeader := NormalizePathCompare(AbsHeader);
  HeaderBase := LowerCase(ExtractFileName(AbsHeader));
  ModName := DeriveBindgenModuleName(AbsHeader, Opts.OutputFile, Opts.ModuleName);

  ClangParams := '-Xclang -ast-dump=json -fsyntax-only';
  if Assigned(Opts.IncludePaths) then
    for I := 0 to Opts.IncludePaths.Count - 1 do
      if Trim(Opts.IncludePaths[I]) <> '' then
        ClangParams := ClangParams + Format(' -I"%s"', [Trim(Opts.IncludePaths[I])]);
  ClangParams := ClangParams + Format(' -I"%s" "%s"', [ExtractFileDir(AbsHeader), AbsHeader]);

  Code := RunProcessCaptureExact(Info.ClangPath, ClangParams, Info.MSYS2BinDir, JsonText, False, False);
  if (Code <> 0) or (Trim(JsonText) = '') then
  begin
    RunProcessCaptureExact(Info.ClangPath, ClangParams, Info.MSYS2BinDir, ErrText, True, True);
    ErrMsg := 'Clang failed to parse C header "' + Opts.InputFile + '":' + LineEnding + Trim(ErrText);
    Exit(False);
  end;

  RootData := nil;
  SelectedNodes := TJSONArray.Create;
  AnonIdList := TStringList.Create;
  AnonNameList := TStringList.Create;
  ConsumedTypedefIds := TStringList.Create;
  CompleteRecNames := TStringList.Create;
  ConstNames := TStringList.Create;
  ConstLines := TStringList.Create;
  TypeNames := TStringList.Create;
  TypeLines := TStringList.Create;
  FuncNames := TStringList.Create;
  FuncLines := TStringList.Create;
  ForwardOpaqueNodes := TFPList.Create;
  OutSL := TStringList.Create;
  try
    try
      RootData := GetJSON(JsonText);
    except
      on E: Exception do
      begin
        ErrMsg := 'Failed to parse Clang AST JSON output: ' + E.Message;
        Exit(False);
      end;
    end;

    if (RootData = nil) or (RootData.JSONType <> jtObject) then
    begin
      ErrMsg := 'Unexpected Clang AST JSON root format.';
      Exit(False);
    end;

    RootObj := TJSONObject(RootData);
    D := RootObj.Find('inner');
    if (D = nil) or (D.JSONType <> jtArray) then
    begin
      ErrMsg := 'Clang AST JSON missing top-level "inner" array.';
      Exit(False);
    end;
    TopInner := TJSONArray(D);

    // 1. Collect declarations belonging to the target header
    CurFile := '';
    for I := 0 to TopInner.Count - 1 do
    begin
      if TopInner[I].JSONType <> jtObject then Continue;
      NodeObj := TJSONObject(TopInner[I]);
      NodeFile := GetNodeFilePath(NodeObj);
      if NodeFile <> '' then
        CurFile := NodeFile;
      if CurFile = '' then Continue;
      MatchFile := (NormalizePathCompare(CurFile) = NormHeader) or
                   (LowerCase(ExtractFileName(CurFile)) = HeaderBase);
      if MatchFile and (not NodeObj.Get('isImplicit', False)) then
        SelectedNodes.Add(NodeObj.Clone);
    end;

    // 2. Map anonymous typedefs: typedef struct { ... } Name;
    for I := 0 to SelectedNodes.Count - 1 do
    begin
      NodeObj := TJSONObject(SelectedNodes[I]);
      if NodeObj.Get('kind', '') = 'TypedefDecl' then
      begin
        D := NodeObj.Find('inner');
        if (D <> nil) and (D.JSONType = jtArray) then
        begin
          TypedefInner := TJSONArray(D);
          if (TypedefInner.Count > 0) and (TypedefInner[0].JSONType = jtObject) then
          begin
            ChildObj := TJSONObject(TypedefInner[0]);
            if (ChildObj.Get('kind', '') = 'RecordType') or (ChildObj.Get('kind', '') = 'EnumType') then
            begin
              D := ChildObj.Find('decl');
              if (D <> nil) and (D.JSONType = jtObject) then
              begin
                RefObj := TJSONObject(D);
                RecId := RefObj.Get('id', '');
                RecName := NodeObj.Get('name', '');
                if (RecId <> '') and (RecName <> '') then
                begin
                  if RefObj.Get('name', '') = '' then
                  begin
                    AnonIdList.Add(RecId);
                    AnonNameList.Add(RecName);
                    ConsumedTypedefIds.Add(NodeObj.Get('id', ''));
                  end
                  else if RefObj.Get('name', '') = RecName then
                  begin
                    // typedef struct Foo Foo; -> avoid redundant self-alias Foo = Foo;
                    ConsumedTypedefIds.Add(NodeObj.Get('id', ''));
                  end;
                end;
              end;
            end;
          end;
        end;
      end;
    end;

    // Track which RecordDecl names have complete definitions
    for I := 0 to SelectedNodes.Count - 1 do
    begin
      NodeObj := TJSONObject(SelectedNodes[I]);
      if (NodeObj.Get('kind', '') = 'RecordDecl') and NodeObj.Get('completeDefinition', False) then
      begin
        RecName := NodeObj.Get('name', '');
        if RecName = '' then
        begin
          J := AnonIdList.IndexOf(NodeObj.Get('id', ''));
          if J >= 0 then RecName := AnonNameList[J];
        end;
        if RecName <> '' then
          CompleteRecNames.Add(RecName);
      end;
    end;

    // 3. Extract #define literal macros
    ExtractCDefinesFromFile(AbsHeader, ConstNames, ConstLines);

    // 4. Process selected AST nodes
    for I := 0 to SelectedNodes.Count - 1 do
    begin
      NodeObj := TJSONObject(SelectedNodes[I]);
      NodeFile := NodeObj.Get('kind', '');

      if NodeFile = 'EnumDecl' then
      begin
        RecName := NodeObj.Get('name', '');
        if RecName = '' then
        begin
          J := AnonIdList.IndexOf(NodeObj.Get('id', ''));
          if J >= 0 then RecName := AnonNameList[J];
        end;
        if RecName <> '' then
        begin
          RecName := SanitizeDelSafeIdent(RecName, WasRenamed);
          if TypeNames.IndexOf(RecName) < 0 then
          begin
            TypeNames.Add(RecName);
            TypeLines.Add(Format('    %s = CInt;', [RecName]));
          end;
        end;

        D := NodeObj.Find('inner');
        if (D <> nil) and (D.JSONType = jtArray) then
        begin
          RecInner := TJSONArray(D);
          EnumNextVal := 0;
          for J := 0 to RecInner.Count - 1 do
          begin
            if RecInner[J].JSONType <> jtObject then Continue;
            ChildObj := TJSONObject(RecInner[J]);
            if ChildObj.Get('kind', '') <> 'EnumConstantDecl' then Continue;
            FieldName := SanitizeDelSafeIdent(ChildObj.Get('name', ''), WasRenamed);
            if ExtractEnumConstIntValue(ChildObj, ExplicitVal) then
              EnumNextVal := ExplicitVal;
            if ConstNames.IndexOf(FieldName) < 0 then
            begin
              ConstNames.Add(FieldName);
              ConstLines.Add(Format('    %s: CInt = %d;', [FieldName, EnumNextVal]));
            end;
            Inc(EnumNextVal);
          end;
        end;
      end
      else if NodeFile = 'RecordDecl' then
      begin
        RecName := NodeObj.Get('name', '');
        if RecName = '' then
        begin
          J := AnonIdList.IndexOf(NodeObj.Get('id', ''));
          if J >= 0 then RecName := AnonNameList[J];
        end;
        if RecName = '' then Continue;
        RecName := SanitizeDelSafeIdent(RecName, WasRenamed);

        if not NodeObj.Get('completeDefinition', False) then
        begin
          if CompleteRecNames.IndexOf(NodeObj.Get('name', '')) < 0 then
            ForwardOpaqueNodes.Add(NodeObj);
          Continue;
        end;

        if TypeNames.IndexOf(RecName) >= 0 then Continue;
        TypeNames.Add(RecName);

        TagUsed := NodeObj.Get('tagUsed', 'struct');
        IsPacked := False;
        HasFields := False;
        D := NodeObj.Find('inner');
        if (D <> nil) and (D.JSONType = jtArray) then
        begin
          RecInner := TJSONArray(D);
          for J := 0 to RecInner.Count - 1 do
            if (RecInner[J].JSONType = jtObject) and (TJSONObject(RecInner[J]).Get('kind', '') = 'PackedAttr') then
              IsPacked := True;

          if TagUsed = 'union' then
          begin
            if IsPacked then
              TypeLines.Add(Format('    %s = packed union', [RecName]))
            else
              TypeLines.Add(Format('    %s = union', [RecName]));
          end
          else
          begin
            if IsPacked then
              TypeLines.Add('    @repr(C, packed)')
            else
              TypeLines.Add('    @repr(C)');
            TypeLines.Add(Format('    %s = record', [RecName]));
          end;

          for J := 0 to RecInner.Count - 1 do
          begin
            if RecInner[J].JSONType <> jtObject then Continue;
            ChildObj := TJSONObject(RecInner[J]);
            if ChildObj.Get('kind', '') <> 'FieldDecl' then Continue;
            FieldName := ChildObj.Get('name', '');
            if FieldName = '' then
              FieldName := '_anon_' + IntToStr(J)
            else
              FieldName := SanitizeDelSafeIdent(FieldName, WasRenamed);
            RawQual := '';
            TypeData := ChildObj.Find('type');
            if (TypeData <> nil) and (TypeData.JSONType = jtObject) then
              RawQual := TJSONObject(TypeData).Get('qualType', '');
            FieldType := MapCQualTypeToDelSafe(RawQual);
            TypeLines.Add(Format('        %s: %s;', [FieldName, FieldType]));
            HasFields := True;
          end;

          if not HasFields then
            TypeLines.Add('        _opaque: UInt8;');
          if TagUsed = 'union' then
            TypeLines.Add('    end union;')
          else
            TypeLines.Add('    end record;');
        end;
      end
      else if NodeFile = 'TypedefDecl' then
      begin
        if ConsumedTypedefIds.IndexOf(NodeObj.Get('id', '')) >= 0 then Continue;
        RecName := SanitizeDelSafeIdent(NodeObj.Get('name', ''), WasRenamed);
        if TypeNames.IndexOf(RecName) >= 0 then Continue;
        RawQual := '';
        TypeData := NodeObj.Find('type');
        if (TypeData <> nil) and (TypeData.JSONType = jtObject) then
          RawQual := TJSONObject(TypeData).Get('qualType', '');
        AliasTarget := MapCQualTypeToDelSafe(RawQual);
        if SameText(AliasTarget, RecName) then Continue;
        TypeNames.Add(RecName);
        TypeLines.Add(Format('    %s = %s;', [RecName, AliasTarget]));
      end
      else if NodeFile = 'FunctionDecl' then
      begin
        if SameText(NodeObj.Get('storageClass', ''), 'static') then Continue;
        HasCompound := False;
        D := NodeObj.Find('inner');
        if (D <> nil) and (D.JSONType = jtArray) then
        begin
          RecInner := TJSONArray(D);
          for J := 0 to RecInner.Count - 1 do
            if (RecInner[J].JSONType = jtObject) and (TJSONObject(RecInner[J]).Get('kind', '') = 'CompoundStmt') then
            begin
              HasCompound := True;
              Break;
            end;
        end;
        if HasCompound then Continue;

        OrigFuncName := NodeObj.Get('name', '');
        if OrigFuncName = '' then Continue;
        FuncName := SanitizeDelSafeIdent(OrigFuncName, WasRenamed);
        if FuncNames.IndexOf(FuncName) >= 0 then Continue;
        FuncNames.Add(FuncName);

        // Return type comes from qualType before '(' (unless returning fn ptr, fallback cleanly)
        RawQual := '';
        TypeData := NodeObj.Find('type');
        if (TypeData <> nil) and (TypeData.JSONType = jtObject) then
          RawQual := TJSONObject(TypeData).Get('qualType', '');
        POpen := Pos('(', RawQual);
        if POpen > 1 then
          RetC := MapCQualTypeToDelSafe(Trim(Copy(RawQual, 1, POpen - 1)))
        else
          RetC := 'Void';

        ParamsStr := '';
        ArgIdx := 0;
        if (D <> nil) and (D.JSONType = jtArray) then
        begin
          RecInner := TJSONArray(D);
          for J := 0 to RecInner.Count - 1 do
          begin
            if RecInner[J].JSONType <> jtObject then Continue;
            ChildObj := TJSONObject(RecInner[J]);
            if ChildObj.Get('kind', '') <> 'ParmVarDecl' then Continue;
            ParamName := ChildObj.Get('name', '');
            if ParamName = '' then
              ParamName := 'arg' + IntToStr(ArgIdx)
            else
              ParamName := SanitizeDelSafeIdent(ParamName, WasRenamed);
            RawQual := '';
            TypeData := ChildObj.Find('type');
            if (TypeData <> nil) and (TypeData.JSONType = jtObject) then
              RawQual := TJSONObject(TypeData).Get('qualType', '');
            ParamType := MapCQualTypeToDelSafe(RawQual);
            if ParamsStr <> '' then ParamsStr := ParamsStr + '; ';
            ParamsStr := ParamsStr + ParamName + ': ' + ParamType;
            Inc(ArgIdx);
          end;
        end;

        HasVarArgs := NodeObj.Get('variadic', False) and (ArgIdx > 0);
        if HasVarArgs then
          ParamsStr := ParamsStr + '; ...';

        if WasRenamed then
          FuncLines.Add(Format('@link_name("%s")', [OrigFuncName]));

        if Opts.LibName <> '' then
          AliasTarget := Format('extern c "%s" ', [Opts.LibName])
        else
          AliasTarget := 'extern c ';

        if SameText(RetC, 'Void') then
        begin
          if ParamsStr <> '' then
            FuncLines.Add(Format('%sprocedure %s(%s);', [AliasTarget, FuncName, ParamsStr]))
          else
            FuncLines.Add(Format('%sprocedure %s;', [AliasTarget, FuncName]));
        end
        else
        begin
          FuncLines.Add(Format('%sfunction %s(%s) return %s;', [AliasTarget, FuncName, ParamsStr, RetC]));
        end;
      end;
    end;

    // Emit any remaining opaque forward structs that had no complete definition
    for I := 0 to ForwardOpaqueNodes.Count - 1 do
    begin
      RecObj := TJSONObject(ForwardOpaqueNodes[I]);
      RecName := SanitizeDelSafeIdent(RecObj.Get('name', ''), WasRenamed);
      if (RecName <> '') and (TypeNames.IndexOf(RecName) < 0) then
      begin
        TypeNames.Add(RecName);
        TypeLines.Add('    @repr(C)');
        TypeLines.Add(Format('    %s = record', [RecName]));
        TypeLines.Add('        _opaque: UInt8;');
        TypeLines.Add('    end record;');
      end;
    end;

    // Build DelSafe Unit
    OutSL.Add('// Auto-generated by delsafec bindgen from "' + ExtractFileName(AbsHeader) + '"');
    OutSL.Add('module ' + ModName + ';');
    OutSL.Add('');
    if Opts.LibName <> '' then
    begin
      OutSL.Add('import link "' + Opts.LibName + '";');
      OutSL.Add('');
    end;
    OutSL.Add('interface');
    OutSL.Add('');

    if ConstLines.Count > 0 then
    begin
      OutSL.Add('const');
      for I := 0 to ConstLines.Count - 1 do
        OutSL.Add(ConstLines[I]);
      OutSL.Add('');
    end;

    if TypeLines.Count > 0 then
    begin
      OutSL.Add('type');
      for I := 0 to TypeLines.Count - 1 do
        OutSL.Add(TypeLines[I]);
      OutSL.Add('');
    end;

    if FuncLines.Count > 0 then
    begin
      for I := 0 to FuncLines.Count - 1 do
        OutSL.Add(FuncLines[I]);
      OutSL.Add('');
    end;

    OutSL.Add('implementation');
    OutSL.Add('');
    OutSL.Add('end ' + ModName + '.');

    GeneratedCode := OutSL.Text;
    Result := True;
  finally
    OutSL.Free;
    ForwardOpaqueNodes.Free;
    FuncLines.Free;
    FuncNames.Free;
    TypeLines.Free;
    TypeNames.Free;
    ConstLines.Free;
    ConstNames.Free;
    CompleteRecNames.Free;
    ConsumedTypedefIds.Free;
    AnonNameList.Free;
    AnonIdList.Free;
    SelectedNodes.Free;
    if Assigned(RootData) then RootData.Free;
  end;
end;

{ --- Pascal Unit Interface Lexer & Binding Generator (Phase 66.2) --- }

type
  TPasTokKind = (ptEOF, ptIdent, ptNumber, ptString, ptSymbol);
  TPasToken = record
    Kind: TPasTokKind;
    Val: string;
    LowVal: string;
  end;
  TPasTokenArray = array of TPasToken;

function TokenizePascalUnit(const Source: string): TPasTokenArray;
var
  I, N, Cap, Len: Integer;
  Ch: Char;
  Tok: TPasToken;
  S: string;

  procedure PushTok(K: TPasTokKind; const V: string);
  begin
    if Len >= Cap then
    begin
      if Cap = 0 then Cap := 256 else Cap := Cap * 2;
      SetLength(Result, Cap);
    end;
    Tok.Kind := K;
    Tok.Val := V;
    Tok.LowVal := LowerCase(V);
    Result[Len] := Tok;
    Inc(Len);
  end;

begin
  Result := nil;
  Len := 0;
  Cap := 0;
  N := Length(Source);
  I := 1;
  while I <= N do
  begin
    Ch := Source[I];
    if Ch in [' ', #9, #10, #13] then
    begin
      Inc(I);
      Continue;
    end;
    // // line comment
    if (Ch = '/') and (I < N) and (Source[I + 1] = '/') then
    begin
      while (I <= N) and not (Source[I] in [#10, #13]) do Inc(I);
      Continue;
    end;
    // { ... } comment (treat {$ ...} directives as comments too)
    if Ch = '{' then
    begin
      Inc(I);
      while (I <= N) and (Source[I] <> '}') do Inc(I);
      if I <= N then Inc(I);
      Continue;
    end;
    // (* ... *) comment
    if (Ch = '(') and (I < N) and (Source[I + 1] = '*') then
    begin
      Inc(I, 2);
      while (I < N) and not ((Source[I] = '*') and (Source[I + 1] = ')')) do Inc(I);
      if I < N then Inc(I, 2) else Inc(I);
      Continue;
    end;
    // String literal '...'
    if Ch = '''' then
    begin
      S := '';
      Inc(I);
      while I <= N do
      begin
        if Source[I] = '''' then
        begin
          if (I < N) and (Source[I + 1] = '''') then
          begin
            S := S + '''';
            Inc(I, 2);
          end
          else
          begin
            Inc(I);
            Break;
          end;
        end
        else
        begin
          S := S + Source[I];
          Inc(I);
        end;
      end;
      PushTok(ptString, S);
      Continue;
    end;
    // Identifier
    if Ch in ['a'..'z', 'A'..'Z', '_'] then
    begin
      S := '';
      while (I <= N) and (Source[I] in ['a'..'z', 'A'..'Z', '0'..'9', '_']) do
      begin
        S := S + Source[I];
        Inc(I);
      end;
      PushTok(ptIdent, S);
      Continue;
    end;
    // Numbers & $HEX
    if (Ch in ['0'..'9', '$']) then
    begin
      S := Ch;
      Inc(I);
      while (I <= N) and ((Source[I] in ['0'..'9', 'a'..'f', 'A'..'F']) or
            ((S[1] <> '$') and (Source[I] = '.') and (I < N) and (Source[I + 1] <> '.'))) do
      begin
        S := S + Source[I];
        Inc(I);
      end;
      PushTok(ptNumber, S);
      Continue;
    end;
    // Multi-char symbols
    if (I < N) and (((Ch = '.') and (Source[I + 1] = '.')) or
                    ((Ch = ':') and (Source[I + 1] = '=')) or
                    ((Ch = '<') and (Source[I + 1] = '=')) or
                    ((Ch = '>') and (Source[I + 1] = '=')) or
                    ((Ch = '<') and (Source[I + 1] = '>'))) then
    begin
      PushTok(ptSymbol, Ch + Source[I + 1]);
      Inc(I, 2);
      Continue;
    end;
    PushTok(ptSymbol, Ch);
    Inc(I);
  end;
  SetLength(Result, Len);
end;

function MapPascalTypeToDelSafe(const PasType: string): string;
var
  S, LowS, LowBnd, HighBnd, ElemT: string;
  P, POf, LowNum, HighNum: Integer;
  Dummy: Boolean;
begin
  S := Trim(PasType);
  LowS := LowerCase(S);
  if (LowS = 'integer') or (LowS = 'longint') or (LowS = 'int32') then Exit('Int32');
  if (LowS = 'cardinal') or (LowS = 'longword') or (LowS = 'dword') or (LowS = 'uint32') then Exit('UInt32');
  if (LowS = 'smallint') or (LowS = 'int16') then Exit('Int16');
  if (LowS = 'word') or (LowS = 'uint16') then Exit('UInt16');
  if (LowS = 'shortint') or (LowS = 'int8') then Exit('Int8');
  if (LowS = 'byte') or (LowS = 'uint8') then Exit('UInt8');
  if (LowS = 'int64') then Exit('Int64');
  if (LowS = 'qword') or (LowS = 'uint64') then Exit('UInt64');
  if (LowS = 'ptruint') or (LowS = 'sizeuint') or (LowS = 'nativeuint') then Exit('USize');
  if (LowS = 'ptrint') or (LowS = 'sizeint') or (LowS = 'nativeint') then Exit('ISize');
  if (LowS = 'single') or (LowS = 'float32') then Exit('Float32');
  if (LowS = 'double') or (LowS = 'real') or (LowS = 'extended') or (LowS = 'float64') then Exit('Float64');
  if (LowS = 'boolean') or (LowS = 'bool') or (LowS = 'longbool') or (LowS = 'bytebool') then Exit('Bool');
  if (LowS = 'char') or (LowS = 'ansichar') then Exit('Char');
  if (LowS = 'string') or (LowS = 'ansistring') or (LowS = 'shortstring') then Exit('String');
  if (LowS = 'pchar') or (LowS = 'pansichar') then Exit('CStr');
  if (LowS = 'pointer') then Exit('Pointer');
  if (LowS = 'cchar') then Exit('CChar');
  if (LowS = 'cint') then Exit('CInt');
  if (LowS = 'cuint') then Exit('CUInt');
  if (LowS = 'clong') then Exit('CLong');
  if (LowS = 'culong') then Exit('CULong');

  if (Length(S) > 1) and (S[1] = '^') then
    Exit('^' + MapPascalTypeToDelSafe(Copy(S, 2, Length(S))));

  if Pos('array of ', LowS) = 1 then
    Exit('array of ' + MapPascalTypeToDelSafe(Trim(Copy(S, 10, Length(S)))));

  if Pos('array[', LowS) = 1 then
  begin
    P := Pos(']', S);
    POf := Pos(' of ', LowS);
    if (P > 6) and (POf > P) then
    begin
      ElemT := Trim(Copy(S, POf + 4, Length(S)));
      S := Trim(Copy(S, 7, P - 7));
      P := Pos('..', S);
      if P > 0 then
      begin
        LowBnd := Trim(Copy(S, 1, P - 1));
        HighBnd := Trim(Copy(S, P + 2, Length(S)));
        if TryStrToInt(LowBnd, LowNum) and TryStrToInt(HighBnd, HighNum) and (HighNum >= LowNum) then
          Exit(Format('array[%d] of %s', [HighNum - LowNum + 1, MapPascalTypeToDelSafe(ElemT)]));
      end;
    end;
  end;

  Result := SanitizeDelSafeIdent(S, Dummy);
end;

function GenerateBindingsFromPascalUnit(const Opts: TBindgenOptions; out GeneratedCode, ErrMsg: string): Boolean;
var
  SL, ConstLines, TypeLines, FuncNames, FuncLines, OutSL, GroupNames, EnumItems: TStringList;
  Toks: TPasTokenArray;
  Idx, N, Depth, I: Integer;
  SrcUnitName, ModName, DeclName, ItemType, LitVal, FieldType, RetType, ModMode, ParamsStr, ProcKind, OrigName: string;
  IsPacked, HasFields, WasRenamed, HasExplicitEnumVals, InInterface: Boolean;

  function CurKind: TPasTokKind;
  begin
    if Idx < N then Result := Toks[Idx].Kind else Result := ptEOF;
  end;

  function CurVal: string;
  begin
    if Idx < N then Result := Toks[Idx].Val else Result := '';
  end;

  function CurLow: string;
  begin
    if Idx < N then Result := Toks[Idx].LowVal else Result := '';
  end;

  function IsSectionKeyword(const L: string): Boolean;
  begin
    Result := (L = 'const') or (L = 'type') or (L = 'var') or
              (L = 'resourcestring') or (L = 'function') or (L = 'procedure') or
              (L = 'implementation') or (L = 'uses') or (L = 'end');
  end;

  function ReadTypeUntil(Stop1, Stop2: string): string;
  var
    ParDepth, BrkDepth: Integer;
  begin
    Result := '';
    ParDepth := 0;
    BrkDepth := 0;
    while Idx < N do
    begin
      if (ParDepth = 0) and (BrkDepth = 0) and ((CurLow = Stop1) or ((Stop2 <> '') and (CurLow = Stop2))) then
        Break;
      if CurVal = '(' then Inc(ParDepth)
      else if (CurVal = ')') and (ParDepth > 0) then Dec(ParDepth)
      else if CurVal = '[' then Inc(BrkDepth)
      else if (CurVal = ']') and (BrkDepth > 0) then Dec(BrkDepth);

      if (Result <> '') and (CurVal <> '[') and (CurVal <> ']') and (CurVal <> ')') and
         (CurVal <> '..') and (CurVal <> ',') and (CurVal <> ';') and
         (Result[Length(Result)] <> '^') and (Result[Length(Result)] <> '[') and
         (Result[Length(Result)] <> '(') and (Result[Length(Result)] <> '.') then
        Result := Result + ' ';
      Result := Result + CurVal;
      Inc(Idx);
    end;
    Result := Trim(Result);
  end;

  function ParseRoutineParamSection(out OutParamsStr: string): Boolean;
  var
    FirstSection: Boolean;
    J: Integer;
  begin
    Result := True;
    OutParamsStr := '';
    if CurVal <> '(' then Exit(True);
    Inc(Idx);
    FirstSection := True;
    while (Idx < N) and (CurVal <> ')') do
    begin
      ModMode := '';
      if (CurLow = 'const') or (CurLow = 'constref') then
      begin
        ModMode := 'borrow ';
        Inc(Idx);
      end
      else if (CurLow = 'var') or (CurLow = 'out') then
      begin
        ModMode := 'mut borrow ';
        Inc(Idx);
      end;

      GroupNames.Clear;
      while (Idx < N) and (CurKind = ptIdent) do
      begin
        GroupNames.Add(SanitizeDelSafeIdent(CurVal, WasRenamed));
        Inc(Idx);
        if CurVal = ',' then Inc(Idx) else Break;
      end;

      ItemType := 'Pointer';
      if CurVal = ':' then
      begin
        Inc(Idx);
        ItemType := MapPascalTypeToDelSafe(ReadTypeUntil(';', ')'));
        if Pos('=', ItemType) > 0 then
          ItemType := Trim(Copy(ItemType, 1, Pos('=', ItemType) - 1));
      end;

      for J := 0 to GroupNames.Count - 1 do
      begin
        if not FirstSection then OutParamsStr := OutParamsStr + '; ';
        OutParamsStr := OutParamsStr + ModMode + GroupNames[J] + ': ' + ItemType;
        FirstSection := False;
      end;
      if CurVal = ';' then Inc(Idx) else Break;
    end;
    if CurVal = ')' then Inc(Idx);
  end;

  procedure SkipBalancedToEndSemicolon;
  var
    D: Integer;
  begin
    D := 1;
    while (Idx < N) and (D > 0) do
    begin
      if (CurLow = 'record') or (CurLow = 'object') or (CurLow = 'case') or (CurLow = 'begin') then
        Inc(D)
      else if CurLow = 'end' then
      begin
        Dec(D);
        Inc(Idx);
        if D = 0 then
        begin
          if CurVal = ';' then Inc(Idx);
          Break;
        end;
        Continue;
      end;
      Inc(Idx);
    end;
  end;

  procedure SkipRoutineTrailingModifiers;
  begin
    while Idx < N do
    begin
      if (CurLow = 'cdecl') or (CurLow = 'stdcall') or (CurLow = 'overload') or
         (CurLow = 'inline') or (CurLow = 'register') or (CurLow = 'pascal') or
         (CurLow = 'safecall') or (CurLow = 'platform') or (CurLow = 'deprecated') or
         (CurLow = 'varargs') then
      begin
        Inc(Idx);
        if CurVal = ';' then Inc(Idx);
      end
      else if CurLow = 'external' then
      begin
        Inc(Idx);
        while (Idx < N) and (CurVal <> ';') do Inc(Idx);
        if CurVal = ';' then Inc(Idx);
      end
      else
        Break;
    end;
  end;

begin
  Result := False;
  GeneratedCode := '';
  ErrMsg := '';

  if not FileExists(Opts.InputFile) then
  begin
    ErrMsg := Format('Input Pascal unit not found: "%s"', [Opts.InputFile]);
    Exit(False);
  end;

  SL := TStringList.Create;
  ConstLines := TStringList.Create;
  TypeLines := TStringList.Create;
  FuncNames := TStringList.Create;
  FuncLines := TStringList.Create;
  OutSL := TStringList.Create;
  GroupNames := TStringList.Create;
  EnumItems := TStringList.Create;
  try
    SL.LoadFromFile(Opts.InputFile);
    Toks := TokenizePascalUnit(SL.Text);
    N := Length(Toks);
    Idx := 0;

    SrcUnitName := ChangeFileExt(ExtractFileName(Opts.InputFile), '');
    ModName := DeriveBindgenModuleName(Opts.InputFile, Opts.OutputFile, Opts.ModuleName);

    InInterface := False;
    while Idx < N do
    begin
      if CurLow = 'unit' then
      begin
        Inc(Idx);
        if CurKind = ptIdent then
          SrcUnitName := CurVal;
        while (Idx < N) and (CurVal <> ';') do Inc(Idx);
        if CurVal = ';' then Inc(Idx);
      end
      else if CurLow = 'interface' then
      begin
        InInterface := True;
        Inc(Idx);
        Break;
      end
      else
        Inc(Idx);
    end;

    if not InInterface then
    begin
      ErrMsg := Format('No "interface" section found in Pascal unit "%s".', [Opts.InputFile]);
      Exit(False);
    end;

    while (Idx < N) and (CurLow <> 'implementation') and (CurLow <> 'end') do
    begin
      if CurLow = 'uses' then
      begin
        Inc(Idx);
        while (Idx < N) and (CurVal <> ';') do Inc(Idx);
        if CurVal = ';' then Inc(Idx);
      end
      else if CurLow = 'const' then
      begin
        Inc(Idx);
        while (Idx < N) and (not IsSectionKeyword(CurLow)) and (CurKind = ptIdent) do
        begin
          DeclName := SanitizeDelSafeIdent(CurVal, WasRenamed);
          Inc(Idx);
          ItemType := '';
          if CurVal = ':' then
          begin
            Inc(Idx);
            ItemType := MapPascalTypeToDelSafe(ReadTypeUntil('=', ';'));
          end;
          if CurVal = '=' then
          begin
            Inc(Idx);
            LitVal := '';
            while (Idx < N) and (CurVal <> ';') do
            begin
              if CurKind = ptString then
                LitVal := LitVal + '"' + StringReplace(CurVal, '"', '\"', [rfReplaceAll]) + '"'
              else if CurLow = 'true' then LitVal := LitVal + 'true'
              else if CurLow = 'false' then LitVal := LitVal + 'false'
              else
              begin
                if (LitVal <> '') and (LitVal[Length(LitVal)] <> '-') then LitVal := LitVal + ' ';
                LitVal := LitVal + CurVal;
              end;
              Inc(Idx);
            end;
            if CurVal = ';' then Inc(Idx);
            LitVal := Trim(LitVal);
            if ItemType <> '' then
              ConstLines.Add(Format('    %s: %s = %s;', [DeclName, ItemType, LitVal]))
            else if (LitVal <> '') and (LitVal[1] = '"') then
              ConstLines.Add(Format('    %s: String = %s;', [DeclName, LitVal]))
            else if (LitVal = 'true') or (LitVal = 'false') then
              ConstLines.Add(Format('    %s: Bool = %s;', [DeclName, LitVal]))
            else if Pos('.', LitVal) > 0 then
              ConstLines.Add(Format('    %s: Float64 = %s;', [DeclName, LitVal]))
            else if LitVal <> '' then
              ConstLines.Add(Format('    %s: Int64 = %s;', [DeclName, LitVal]));
          end
          else
          begin
            while (Idx < N) and (CurVal <> ';') do Inc(Idx);
            if CurVal = ';' then Inc(Idx);
          end;
        end;
      end
      else if CurLow = 'type' then
      begin
        Inc(Idx);
        while (Idx < N) and (not IsSectionKeyword(CurLow)) and (CurKind = ptIdent) do
        begin
          DeclName := SanitizeDelSafeIdent(CurVal, WasRenamed);
          Inc(Idx);
          if CurVal <> '=' then
          begin
            while (Idx < N) and (CurVal <> ';') do Inc(Idx);
            if CurVal = ';' then Inc(Idx);
            Continue;
          end;
          Inc(Idx); // consume '='

          IsPacked := False;
          if CurLow = 'packed' then
          begin
            IsPacked := True;
            Inc(Idx);
          end;

          if CurLow = 'record' then
          begin
            Inc(Idx);
            if IsPacked then
              TypeLines.Add('    @repr(C, packed)')
            else
              TypeLines.Add('    @repr(C)');
            TypeLines.Add(Format('    %s = record', [DeclName]));
            HasFields := False;
            while (Idx < N) and (CurLow <> 'end') do
            begin
              if CurLow = 'case' then
              begin
                while (Idx < N) and (CurLow <> 'end') do Inc(Idx);
                Break;
              end;
              if (CurLow = 'private') or (CurLow = 'public') or (CurLow = 'strict') then
              begin
                Inc(Idx);
                Continue;
              end;
              if (CurLow = 'procedure') or (CurLow = 'function') or (CurLow = 'class') or (CurLow = 'constructor') then
              begin
                while (Idx < N) and (CurVal <> ';') do Inc(Idx);
                if CurVal = ';' then Inc(Idx);
                Continue;
              end;
              GroupNames.Clear;
              while (Idx < N) and (CurKind = ptIdent) do
              begin
                GroupNames.Add(SanitizeDelSafeIdent(CurVal, WasRenamed));
                Inc(Idx);
                if CurVal = ',' then Inc(Idx) else Break;
              end;
              if CurVal = ':' then
              begin
                Inc(Idx);
                FieldType := MapPascalTypeToDelSafe(ReadTypeUntil(';', 'end'));
                for I := 0 to GroupNames.Count - 1 do
                begin
                  TypeLines.Add(Format('        %s: %s;', [GroupNames[I], FieldType]));
                  HasFields := True;
                end;
                if CurVal = ';' then Inc(Idx);
              end
              else
              begin
                while (Idx < N) and (CurVal <> ';') and (CurLow <> 'end') do Inc(Idx);
                if CurVal = ';' then Inc(Idx);
              end;
            end;
            if not HasFields then
              TypeLines.Add('        _dummy: UInt8;');
            TypeLines.Add('    end record;');
            if CurLow = 'end' then Inc(Idx);
            if CurVal = ';' then Inc(Idx);
          end
          else if (CurLow = 'class') or (CurLow = 'interface') or (CurLow = 'object') then
          begin
            Inc(Idx);
            if (CurLow = 'of') or (CurVal = ';') then
            begin
              while (Idx < N) and (CurVal <> ';') do Inc(Idx);
              if CurVal = ';' then Inc(Idx);
              TypeLines.Add(Format('    // skipped class reference %s', [DeclName]));
            end
            else
            begin
              // Check forward decl e.g. TMyClass = class;
              if CurVal = '(' then
              begin
                while (Idx < N) and (CurVal <> ')') do Inc(Idx);
                if CurVal = ')' then Inc(Idx);
              end;
              if CurVal = ';' then
                Inc(Idx)
              else
                SkipBalancedToEndSemicolon;
              TypeLines.Add(Format('    // skipped OOP class/interface %s', [DeclName]));
            end;
          end
          else if CurVal = '(' then
          begin
            Inc(Idx);
            EnumItems.Clear;
            HasExplicitEnumVals := False;
            while (Idx < N) and (CurVal <> ')') do
            begin
              if CurKind = ptIdent then
              begin
                ItemType := SanitizeDelSafeIdent(CurVal, WasRenamed);
                Inc(Idx);
                if CurVal = '=' then
                begin
                  HasExplicitEnumVals := True;
                  Inc(Idx);
                  LitVal := '';
                  while (Idx < N) and (CurVal <> ',') and (CurVal <> ')') do
                  begin
                    LitVal := LitVal + CurVal;
                    Inc(Idx);
                  end;
                  EnumItems.Add(ItemType + '=' + Trim(LitVal));
                end
                else
                  EnumItems.Add(ItemType);
              end
              else
                Inc(Idx);
              if CurVal = ',' then Inc(Idx);
            end;
            if CurVal = ')' then Inc(Idx);
            if CurVal = ';' then Inc(Idx);

            if HasExplicitEnumVals then
            begin
              TypeLines.Add(Format('    %s = Int32;', [DeclName]));
              for I := 0 to EnumItems.Count - 1 do
              begin
                Depth := Pos('=', EnumItems[I]);
                if Depth > 0 then
                  ConstLines.Add(Format('    %s: Int32 = %s;', [Copy(EnumItems[I], 1, Depth - 1), Copy(EnumItems[I], Depth + 1, Length(EnumItems[I]))]));
              end;
            end
            else if EnumItems.Count > 0 then
            begin
              TypeLines.Add(Format('    %s = enum', [DeclName]));
              for I := 0 to EnumItems.Count - 1 do
                if I < EnumItems.Count - 1 then
                  TypeLines.Add('        ' + EnumItems[I] + ',')
                else
                  TypeLines.Add('        ' + EnumItems[I]);
              TypeLines.Add('    end enum;');
            end;
          end
          else if (CurLow = 'function') or (CurLow = 'procedure') then
          begin
            ProcKind := CurLow;
            Inc(Idx);
            ParseRoutineParamSection(ParamsStr);
            RetType := '';
            if (ProcKind = 'function') and (CurVal = ':') then
            begin
              Inc(Idx);
              RetType := MapPascalTypeToDelSafe(ReadTypeUntil(';', ''));
            end;
            if CurVal = ';' then Inc(Idx);
            SkipRoutineTrailingModifiers;
            if ProcKind = 'procedure' then
              TypeLines.Add(Format('    %s = extern c procedure(%s);', [DeclName, ParamsStr]))
            else
              TypeLines.Add(Format('    %s = extern c function(%s) return %s;', [DeclName, ParamsStr, RetType]));
          end
          else
          begin
            ItemType := MapPascalTypeToDelSafe(ReadTypeUntil(';', ''));
            if CurVal = ';' then Inc(Idx);
            if (ItemType <> '') and (not SameText(ItemType, DeclName)) then
              TypeLines.Add(Format('    %s = %s;', [DeclName, ItemType]));
          end;
        end;
      end
      else if (CurLow = 'function') or (CurLow = 'procedure') then
      begin
        ProcKind := CurLow;
        Inc(Idx);
        if CurKind <> ptIdent then
        begin
          while (Idx < N) and (CurVal <> ';') do Inc(Idx);
          if CurVal = ';' then Inc(Idx);
          Continue;
        end;
        OrigName := CurVal;
        DeclName := SanitizeDelSafeIdent(OrigName, WasRenamed);
        Inc(Idx);

        ParamsStr := '';
        if CurVal = '(' then
          ParseRoutineParamSection(ParamsStr);

        RetType := '';
        if (ProcKind = 'function') and (CurVal = ':') then
        begin
          Inc(Idx);
          RetType := MapPascalTypeToDelSafe(ReadTypeUntil(';', ''));
        end;
        if CurVal = ';' then Inc(Idx);
        SkipRoutineTrailingModifiers;

        if FuncNames.IndexOf(DeclName) >= 0 then
        begin
          FuncLines.Add(Format('// skipped duplicate overload: %s', [OrigName]));
          Continue;
        end;
        FuncNames.Add(DeclName);

        if ProcKind = 'procedure' then
        begin
          if ParamsStr <> '' then
            FuncLines.Add(Format('extern pascal procedure %s(%s);', [DeclName, ParamsStr]))
          else
            FuncLines.Add(Format('extern pascal procedure %s;', [DeclName]));
        end
        else
        begin
          FuncLines.Add(Format('extern pascal function %s(%s) return %s;', [DeclName, ParamsStr, RetType]));
        end;
      end
      else if CurLow = 'var' then
      begin
        Inc(Idx);
        while (Idx < N) and (not IsSectionKeyword(CurLow)) do
        begin
          while (Idx < N) and (CurVal <> ';') do Inc(Idx);
          if CurVal = ';' then Inc(Idx);
        end;
      end
      else
        Inc(Idx);
    end;

    OutSL.Add('// Auto-generated by delsafec bindgen --pascal from "' + ExtractFileName(Opts.InputFile) + '"');
    OutSL.Add('module ' + ModName + ';');
    OutSL.Add('');
    OutSL.Add('import pascal ' + SrcUnitName + ';');
    OutSL.Add('');
    OutSL.Add('interface');
    OutSL.Add('');

    if ConstLines.Count > 0 then
    begin
      OutSL.Add('const');
      for I := 0 to ConstLines.Count - 1 do
        OutSL.Add(ConstLines[I]);
      OutSL.Add('');
    end;

    if TypeLines.Count > 0 then
    begin
      OutSL.Add('type');
      for I := 0 to TypeLines.Count - 1 do
        OutSL.Add(TypeLines[I]);
      OutSL.Add('');
    end;

    if FuncLines.Count > 0 then
    begin
      for I := 0 to FuncLines.Count - 1 do
        OutSL.Add(FuncLines[I]);
      OutSL.Add('');
    end;

    OutSL.Add('implementation');
    OutSL.Add('');
    OutSL.Add('end ' + ModName + '.');

    GeneratedCode := OutSL.Text;
    Result := True;
  finally
    EnumItems.Free;
    GroupNames.Free;
    OutSL.Free;
    FuncLines.Free;
    FuncNames.Free;
    TypeLines.Free;
    ConstLines.Free;
    SL.Free;
  end;
end;

function HandleBindgen(const Opts: TBindgenOptions; out ErrMsg: string): Boolean;
var
  GenCode, OutPath: string;
  SL: TStringList;
begin
  Result := False;
  ErrMsg := '';
  if Opts.IsPascal then
    Result := GenerateBindingsFromPascalUnit(Opts, GenCode, ErrMsg)
  else
    Result := GenerateBindingsFromCHeader(Opts, GenCode, ErrMsg);

  if not Result then Exit(False);

  if Opts.ToStdout then
  begin
    Write(GenCode);
    Exit(True);
  end;

  OutPath := Trim(Opts.OutputFile);
  if OutPath = '' then
    OutPath := ChangeFileExt(ExtractFileName(Opts.InputFile), '_bindings.dels');
  if ExtractFileDir(OutPath) <> '' then
    ForceDirectories(ExtractFileDir(OutPath));

  SL := TStringList.Create;
  try
    SL.Text := GenCode;
    SL.SaveToFile(OutPath);
  finally
    SL.Free;
  end;
  WriteLn('Generated DelSafe bindings successfully:');
  WriteLn('  --> ' + OutPath);
end;

end.
