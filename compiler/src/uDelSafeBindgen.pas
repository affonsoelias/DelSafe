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
    SafeWrapper: Boolean;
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

function StripCAttrNoise(const RawS: string): string;
var
  S, LowerS: string;
  P, Depth, I, EndPos: Integer;
begin
  S := RawS;
  // Strip __attribute__((...))
  repeat
    LowerS := LowerCase(S);
    P := Pos('__attribute__', LowerS);
    if P = 0 then Break;
    I := P + Length('__attribute__');
    while (I <= Length(S)) and (S[I] in [' ', #9]) do Inc(I);
    if (I <= Length(S)) and (S[I] = '(') then
    begin
      Depth := 0;
      EndPos := 0;
      while I <= Length(S) do
      begin
        if S[I] = '(' then Inc(Depth)
        else if S[I] = ')' then
        begin
          Dec(Depth);
          if Depth = 0 then begin EndPos := I; Break; end;
        end;
        Inc(I);
      end;
      if EndPos > 0 then
        S := Copy(S, 1, P - 1) + ' ' + Copy(S, EndPos + 1, Length(S))
      else
        Break;
    end
    else
      Break;
  until False;

  // Strip calling convention keywords as standalone tokens
  S := StringReplace(S, '__cdecl', ' ', [rfReplaceAll, rfIgnoreCase]);
  S := StringReplace(S, '__stdcall', ' ', [rfReplaceAll, rfIgnoreCase]);
  S := StringReplace(S, '__fastcall', ' ', [rfReplaceAll, rfIgnoreCase]);
  S := StringReplace(S, ' __attribute__((cdecl))', ' ', [rfReplaceAll, rfIgnoreCase]);
  S := StringReplace(S, ' cdecl ', ' ', [rfReplaceAll, rfIgnoreCase]);
  S := StringReplace(S, ' stdcall ', ' ', [rfReplaceAll, rfIgnoreCase]);
  // Collapse double spaces
  while Pos('  ', S) > 0 do
    S := StringReplace(S, '  ', ' ', [rfReplaceAll]);
  Result := Trim(S);
end;

function FindFnPtrMarker(const S: string; out MarkerPos, MarkerLen: Integer): Boolean;
var
  I, J, K: Integer;
begin
  Result := False;
  MarkerPos := 0;
  MarkerLen := 0;
  for I := 1 to Length(S) do
  begin
    if S[I] <> '(' then Continue;
    J := I + 1;
    while (J <= Length(S)) and (S[J] in [' ', #9]) do Inc(J);
    if (J > Length(S)) or (S[J] <> '*') then Continue;
    Inc(J);
    while (J <= Length(S)) and (S[J] in [' ', #9]) do Inc(J);
    if (J > Length(S)) or (S[J] <> ')') then Continue;
    K := J + 1;
    while (K <= Length(S)) and (S[K] in [' ', #9]) do Inc(K);
    if (K <= Length(S)) and (S[K] = '(') then
    begin
      MarkerPos := I;
      MarkerLen := (K - I) + 1;
      Exit(True);
    end;
  end;
end;

function MapCQualTypeToDelSafe(const QualType: string): string;
var
  S, RetStr, ParamsRaw, Dims, ElemStr, MappedParams, PType: string;
  PStar, MarkerLen, POpen, PClose, PBrk, I: Integer;
  Depth: Integer;
  Params: TStringList;
  Dummy: Boolean;
begin
  S := StripCAttrNoise(QualType);
  if S = '' then Exit('Void');

  // Remove trailing whitespace around * and []
  S := StringReplace(S, ' *const', '*', [rfReplaceAll]);
  S := StringReplace(S, ' *restrict', '*', [rfReplaceAll]);
  S := StringReplace(S, ' *__restrict', '*', [rfReplaceAll]);
  S := StringReplace(S, ' *volatile', '*', [rfReplaceAll]);

  // Function pointer pattern: Ret (*)(P1, P2) or Ret ( * ) (P1, P2)
  if FindFnPtrMarker(S, PStar, MarkerLen) then
  begin
    RetStr := Trim(Copy(S, 1, PStar - 1));
    ParamsRaw := Copy(S, PStar + MarkerLen, Length(S));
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

function TryEvalDefineIntExpr(const Expr: string; KnownConsts: TStrings; out OutVal: Int64): Boolean;
var
  PosIdx, Len: Integer;
  Ok: Boolean;

  procedure SkipWs;
  begin
    while (PosIdx <= Len) and (Expr[PosIdx] in [' ', #9]) do
      Inc(PosIdx);
  end;

  function ParseBitOr: Int64; forward;

  function ParseCastTypePrefix: Boolean;
  var
    SavePos, ClosePos: Integer;
    Inner, LowInner: string;
  begin
    Result := False;
    SkipWs;
    if (PosIdx > Len) or (Expr[PosIdx] <> '(') then Exit;
    SavePos := PosIdx;
    ClosePos := PosIdx + 1;
    while (ClosePos <= Len) and (Expr[ClosePos] <> ')') do Inc(ClosePos);
    if ClosePos > Len then Exit;
    Inner := Trim(Copy(Expr, PosIdx + 1, ClosePos - PosIdx - 1));
    // Collapse multiple spaces
    while Pos('  ', Inner) > 0 do Inner := StringReplace(Inner, '  ', ' ', [rfReplaceAll]);
    LowInner := LowerCase(Inner);
    if (LowInner = 'int') or (LowInner = 'unsigned') or (LowInner = 'unsigned int') or
       (LowInner = 'signed') or (LowInner = 'signed int') or (LowInner = 'long') or
       (LowInner = 'unsigned long') or (LowInner = 'long long') or (LowInner = 'unsigned long long') or
       (LowInner = 'short') or (LowInner = 'unsigned short') or (LowInner = 'char') or
       (LowInner = 'unsigned char') or (LowInner = 'signed char') or
       (LowInner = 'int8_t') or (LowInner = 'uint8_t') or
       (LowInner = 'int16_t') or (LowInner = 'uint16_t') or
       (LowInner = 'int32_t') or (LowInner = 'uint32_t') or
       (LowInner = 'int64_t') or (LowInner = 'uint64_t') or
       (LowInner = 'size_t') or (LowInner = 'ssize_t') or
       (LowInner = 'intptr_t') or (LowInner = 'uintptr_t') or
       (LowInner = 'sqlite3_int64') or (LowInner = 'sqlite3_uint64') then
    begin
      PosIdx := ClosePos + 1;
      Exit(True);
    end;
    PosIdx := SavePos;
  end;

  function ParseUnary: Int64; forward;

  function ParsePrimary: Int64;
  var
    StartPos, Idx: Integer;
    Tok, Digits, ValStr: string;
    QVal: QWord;
  begin
    Result := 0;
    SkipWs;
    if (not Ok) or (PosIdx > Len) then
    begin
      Ok := False;
      Exit(0);
    end;

    // Parenthesized expression
    if Expr[PosIdx] = '(' then
    begin
      Inc(PosIdx);
      Result := ParseBitOr;
      SkipWs;
      if (PosIdx <= Len) and (Expr[PosIdx] = ')') then
        Inc(PosIdx)
      else
        Ok := False;
      Exit(Result);
    end;

    // Single char literal 'A' or '\n'
    if Expr[PosIdx] = '''' then
    begin
      Inc(PosIdx);
      if PosIdx > Len then begin Ok := False; Exit(0); end;
      if Expr[PosIdx] = '\' then
      begin
        Inc(PosIdx);
        if PosIdx > Len then begin Ok := False; Exit(0); end;
        case Expr[PosIdx] of
          'n': Result := 10;
          'r': Result := 13;
          't': Result := 9;
          '0': Result := 0;
          '\': Result := Ord('\');
          '''': Result := Ord('''');
        else
          Result := Ord(Expr[PosIdx]);
        end;
        Inc(PosIdx);
      end
      else
      begin
        Result := Ord(Expr[PosIdx]);
        Inc(PosIdx);
      end;
      if (PosIdx <= Len) and (Expr[PosIdx] = '''') then
        Inc(PosIdx)
      else
        Ok := False;
      Exit(Result);
    end;

    // Numeric literal (hex 0x, bin 0b, octal 0..., decimal)
    if Expr[PosIdx] in ['0'..'9'] then
    begin
      StartPos := PosIdx;
      while (PosIdx <= Len) and (Expr[PosIdx] in ['0'..'9', 'a'..'f', 'A'..'F', 'x', 'X', 'u', 'U', 'l', 'L']) do
        Inc(PosIdx);
      Tok := Copy(Expr, StartPos, PosIdx - StartPos);
      Digits := Tok;
      while (Length(Digits) > 1) and (UpCase(Digits[Length(Digits)]) in ['U', 'L']) do
        Delete(Digits, Length(Digits), 1);
      if (Length(Digits) > 2) and (Digits[1] = '0') and (UpCase(Digits[2]) = 'X') then
      begin
        if TryStrToQWord('$' + Copy(Digits, 3, Length(Digits)), QVal) then
          Exit(Int64(QVal));
        Ok := False;
        Exit(0);
      end
      else if (Length(Digits) > 2) and (Digits[1] = '0') and (UpCase(Digits[2]) = 'B') then
      begin
        QVal := 0;
        for Idx := 3 to Length(Digits) do
        begin
          if Digits[Idx] = '0' then QVal := QVal shl 1
          else if Digits[Idx] = '1' then QVal := (QVal shl 1) or 1
          else begin Ok := False; Exit(0); end;
        end;
        Exit(Int64(QVal));
      end
      else if (Length(Digits) > 1) and (Digits[1] = '0') then
      begin
        // Octal literal
        QVal := 0;
        for Idx := 2 to Length(Digits) do
        begin
          if Digits[Idx] in ['0'..'7'] then
            QVal := (QVal shl 3) or QWord(Ord(Digits[Idx]) - Ord('0'))
          else
          begin
            // Might be decimal fallback if contains 8/9? In C that's invalid; fail cleanly.
            Ok := False;
            Exit(0);
          end;
        end;
        Exit(Int64(QVal));
      end
      else
      begin
        if TryStrToInt64(Digits, Result) then Exit(Result);
        if TryStrToQWord(Digits, QVal) then Exit(Int64(QVal));
        Ok := False;
        Exit(0);
      end;
    end;

    // Identifier lookup in KnownConsts
    if Expr[PosIdx] in ['a'..'z', 'A'..'Z', '_'] then
    begin
      StartPos := PosIdx;
      while (PosIdx <= Len) and (Expr[PosIdx] in ['a'..'z', 'A'..'Z', '0'..'9', '_']) do
        Inc(PosIdx);
      Tok := Copy(Expr, StartPos, PosIdx - StartPos);
      if Assigned(KnownConsts) then
      begin
        Idx := KnownConsts.IndexOfName(Tok);
        if Idx >= 0 then
        begin
          ValStr := KnownConsts.ValueFromIndex[Idx];
          if TryStrToInt64(ValStr, Result) then
            Exit(Result);
        end;
      end;
      Ok := False;
      Exit(0);
    end;

    Ok := False;
  end;

  function ParseUnary: Int64;
  var
    V: Int64;
  begin
    SkipWs;
    if (not Ok) or (PosIdx > Len) then
    begin
      Ok := False;
      Exit(0);
    end;
    if ParseCastTypePrefix then
      Exit(ParseUnary);
    if Expr[PosIdx] = '+' then
    begin
      Inc(PosIdx);
      Exit(ParseUnary);
    end
    else if Expr[PosIdx] = '-' then
    begin
      Inc(PosIdx);
      Exit(-ParseUnary);
    end
    else if Expr[PosIdx] = '~' then
    begin
      Inc(PosIdx);
      Exit(not ParseUnary);
    end
    else if Expr[PosIdx] = '!' then
    begin
      Inc(PosIdx);
      V := ParseUnary;
      if V = 0 then Exit(1) else Exit(0);
    end;
    Result := ParsePrimary;
  end;

  function ParseMul: Int64;
  var
    Op: Char;
    Rhs: Int64;
  begin
    Result := ParseUnary;
    while Ok do
    begin
      SkipWs;
      if (PosIdx <= Len) and (Expr[PosIdx] in ['*', '/', '%']) then
      begin
        Op := Expr[PosIdx];
        Inc(PosIdx);
        Rhs := ParseUnary;
        if not Ok then Exit(0);
        if Op = '*' then Result := Result * Rhs
        else if Op = '/' then
        begin
          if Rhs = 0 then begin Ok := False; Exit(0); end;
          Result := Result div Rhs;
        end
        else
        begin
          if Rhs = 0 then begin Ok := False; Exit(0); end;
          Result := Result mod Rhs;
        end;
      end
      else
        Break;
    end;
  end;

  function ParseAdd: Int64;
  var
    Op: Char;
    Rhs: Int64;
  begin
    Result := ParseMul;
    while Ok do
    begin
      SkipWs;
      if (PosIdx <= Len) and (Expr[PosIdx] in ['+', '-']) then
      begin
        Op := Expr[PosIdx];
        Inc(PosIdx);
        Rhs := ParseMul;
        if not Ok then Exit(0);
        if Op = '+' then Result := Result + Rhs
        else Result := Result - Rhs;
      end
      else
        Break;
    end;
  end;

  function ParseShift: Int64;
  var
    Rhs: Int64;
  begin
    Result := ParseAdd;
    while Ok do
    begin
      SkipWs;
      if (PosIdx + 1 <= Len) and (Expr[PosIdx] = '<') and (Expr[PosIdx + 1] = '<') then
      begin
        Inc(PosIdx, 2);
        Rhs := ParseAdd;
        if (not Ok) or (Rhs < 0) or (Rhs > 63) then begin Ok := False; Exit(0); end;
        Result := Result shl Rhs;
      end
      else if (PosIdx + 1 <= Len) and (Expr[PosIdx] = '>') and (Expr[PosIdx + 1] = '>') then
      begin
        Inc(PosIdx, 2);
        Rhs := ParseAdd;
        if (not Ok) or (Rhs < 0) or (Rhs > 63) then begin Ok := False; Exit(0); end;
        Result := Result shr Rhs;
      end
      else
        Break;
    end;
  end;

  function ParseBitAnd: Int64;
  var
    Rhs: Int64;
  begin
    Result := ParseShift;
    while Ok do
    begin
      SkipWs;
      if (PosIdx <= Len) and (Expr[PosIdx] = '&') and ((PosIdx = Len) or (Expr[PosIdx + 1] <> '&')) then
      begin
        Inc(PosIdx);
        Rhs := ParseShift;
        if not Ok then Exit(0);
        Result := Result and Rhs;
      end
      else
        Break;
    end;
  end;

  function ParseBitXor: Int64;
  var
    Rhs: Int64;
  begin
    Result := ParseBitAnd;
    while Ok do
    begin
      SkipWs;
      if (PosIdx <= Len) and (Expr[PosIdx] = '^') then
      begin
        Inc(PosIdx);
        Rhs := ParseBitAnd;
        if not Ok then Exit(0);
        Result := Result xor Rhs;
      end
      else
        Break;
    end;
  end;

  function ParseBitOr: Int64;
  var
    Rhs: Int64;
  begin
    Result := ParseBitXor;
    while Ok do
    begin
      SkipWs;
      if (PosIdx <= Len) and (Expr[PosIdx] = '|') and ((PosIdx = Len) or (Expr[PosIdx + 1] <> '|')) then
      begin
        Inc(PosIdx);
        Rhs := ParseBitXor;
        if not Ok then Exit(0);
        Result := Result or Rhs;
      end
      else
        Break;
    end;
  end;

begin
  OutVal := 0;
  Len := Length(Expr);
  if Len = 0 then Exit(False);
  PosIdx := 1;
  Ok := True;
  OutVal := ParseBitOr;
  SkipWs;
  Result := Ok and (PosIdx > Len);
end;

function FormatDefineIntLit(Val: Int64; const RawExpr: string): string;
var
  LowExpr: string;
begin
  LowExpr := LowerCase(RawExpr);
  if (Val >= 0) and ((Pos('0x', LowExpr) > 0) or (Pos('<<', LowExpr) > 0) or
     (Pos('>>', LowExpr) > 0) or (Pos('|', LowExpr) > 0) or
     (Pos('&', LowExpr) > 0) or (Pos('~', LowExpr) > 0)) then
    Result := '$' + IntToHex(QWord(Val), 1)
  else
    Result := IntToStr(Val);
end;

procedure ExtractCDefinesFromFile(const HeaderFile: string; ConstNames, ConstLines,
                                  KnownIntConsts, KnownStrConsts: TStrings);
var
  SL, Joined: TStringList;
  I, P, Sp, StrIdx: Integer;
  Line, AccLine, Rest, RawMacroName, MacroName, MacroVal, DelT, DelL: string;
  InBlockComment, Dummy: Boolean;
  EvalVal: Int64;
begin
  SL := TStringList.Create;
  Joined := TStringList.Create;
  InBlockComment := False;
  try
    SL.LoadFromFile(HeaderFile);
    // Join backslash-continued lines first
    AccLine := '';
    for I := 0 to SL.Count - 1 do
    begin
      Line := TrimRight(SL[I]);
      if (Length(Line) > 0) and (Line[Length(Line)] = '\') then
      begin
        AccLine := AccLine + Copy(Line, 1, Length(Line) - 1) + ' ';
      end
      else
      begin
        Joined.Add(AccLine + Line);
        AccLine := '';
      end;
    end;
    if AccLine <> '' then
      Joined.Add(AccLine);

    for I := 0 to Joined.Count - 1 do
    begin
      Line := Trim(Joined[I]);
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
      RawMacroName := Copy(Rest, 1, Sp - 1);
      // Skip function-like macros: #define FOO(x) ...
      if (Sp <= Length(Rest)) and (Rest[Sp] = '(') then Continue;
      MacroVal := Trim(Copy(Rest, Sp, Length(Rest)));
      if MacroVal = '' then Continue;
      MacroName := SanitizeDelSafeIdent(RawMacroName, Dummy);

      if TryParseDefineLiteral(MacroVal, DelT, DelL) then
      begin
        if (DelT = 'Int64') and Assigned(KnownIntConsts) then
        begin
          if TryEvalDefineIntExpr(MacroVal, KnownIntConsts, EvalVal) then
            KnownIntConsts.Values[RawMacroName] := IntToStr(EvalVal);
        end
        else if (DelT = 'String') and Assigned(KnownStrConsts) then
          KnownStrConsts.Values[RawMacroName] := DelL;

        if ConstNames.IndexOf(MacroName) < 0 then
        begin
          ConstNames.Add(MacroName);
          ConstLines.Add(Format('    %s: %s = %s;', [MacroName, DelT, DelL]));
        end;
      end
      else if Assigned(KnownStrConsts) and (KnownStrConsts.IndexOfName(MacroVal) >= 0) then
      begin
        StrIdx := KnownStrConsts.IndexOfName(MacroVal);
        DelL := KnownStrConsts.ValueFromIndex[StrIdx];
        KnownStrConsts.Values[RawMacroName] := DelL;
        if ConstNames.IndexOf(MacroName) < 0 then
        begin
          ConstNames.Add(MacroName);
          ConstLines.Add(Format('    %s: String = %s;', [MacroName, DelL]));
        end;
      end
      else if TryEvalDefineIntExpr(MacroVal, KnownIntConsts, EvalVal) then
      begin
        if Assigned(KnownIntConsts) then
          KnownIntConsts.Values[RawMacroName] := IntToStr(EvalVal);
        if ConstNames.IndexOf(MacroName) < 0 then
        begin
          ConstNames.Add(MacroName);
          ConstLines.Add(Format('    %s: Int64 = %s;', [MacroName, FormatDefineIntLit(EvalVal, MacroVal)]));
        end;
      end;
    end;
  finally
    Joined.Free;
    SL.Free;
  end;
end;

function EvalClangConstExprNode(Node: TJSONObject; KnownIntConsts: TStrings; out Val: Int64): Boolean;
var
  Kind, ValStr, OpCode, RefName: string;
  InnerArr: TJSONArray;
  D: TJSONData;
  Lhs, Rhs: Int64;
  Idx: Integer;
begin
  Result := False;
  Val := 0;
  if Node = nil then Exit;
  Kind := Node.Get('kind', '');

  if Kind = 'ConstantExpr' then
  begin
    ValStr := Node.Get('value', '');
    if (ValStr <> '') and TryStrToInt64(ValStr, Val) then Exit(True);
    D := Node.Find('inner');
    if (D <> nil) and (D.JSONType = jtArray) and (TJSONArray(D).Count > 0) and (TJSONArray(D)[0].JSONType = jtObject) then
      Exit(EvalClangConstExprNode(TJSONObject(TJSONArray(D)[0]), KnownIntConsts, Val));
    Exit(False);
  end
  else if (Kind = 'ImplicitCastExpr') or (Kind = 'ParenExpr') or (Kind = 'CStyleCastExpr') then
  begin
    D := Node.Find('inner');
    if (D <> nil) and (D.JSONType = jtArray) and (TJSONArray(D).Count > 0) and (TJSONArray(D)[0].JSONType = jtObject) then
      Exit(EvalClangConstExprNode(TJSONObject(TJSONArray(D)[0]), KnownIntConsts, Val));
    Exit(False);
  end
  else if Kind = 'IntegerLiteral' then
  begin
    ValStr := Node.Get('value', '');
    Exit(TryStrToInt64(ValStr, Val));
  end
  else if Kind = 'CharacterLiteral' then
  begin
    Val := Node.Get('value', 0);
    Exit(True);
  end
  else if Kind = 'DeclRefExpr' then
  begin
    D := Node.Find('referencedDecl');
    if (D <> nil) and (D.JSONType = jtObject) then
    begin
      RefName := TJSONObject(D).Get('name', '');
      if (RefName <> '') and Assigned(KnownIntConsts) then
      begin
        Idx := KnownIntConsts.IndexOfName(RefName);
        if Idx >= 0 then
          Exit(TryStrToInt64(KnownIntConsts.ValueFromIndex[Idx], Val));
      end;
    end;
    Exit(False);
  end
  else if Kind = 'UnaryOperator' then
  begin
    OpCode := Node.Get('opcode', '');
    D := Node.Find('inner');
    if (D <> nil) and (D.JSONType = jtArray) and (TJSONArray(D).Count > 0) and (TJSONArray(D)[0].JSONType = jtObject) then
    begin
      if not EvalClangConstExprNode(TJSONObject(TJSONArray(D)[0]), KnownIntConsts, Lhs) then Exit(False);
      if OpCode = '-' then begin Val := -Lhs; Exit(True); end
      else if OpCode = '+' then begin Val := Lhs; Exit(True); end
      else if OpCode = '~' then begin Val := not Lhs; Exit(True); end;
    end;
    Exit(False);
  end
  else if Kind = 'BinaryOperator' then
  begin
    OpCode := Node.Get('opcode', '');
    D := Node.Find('inner');
    if (D <> nil) and (D.JSONType = jtArray) then
    begin
      InnerArr := TJSONArray(D);
      if (InnerArr.Count >= 2) and (InnerArr[0].JSONType = jtObject) and (InnerArr[1].JSONType = jtObject) then
      begin
        if not EvalClangConstExprNode(TJSONObject(InnerArr[0]), KnownIntConsts, Lhs) then Exit(False);
        if not EvalClangConstExprNode(TJSONObject(InnerArr[1]), KnownIntConsts, Rhs) then Exit(False);
        if OpCode = '|' then begin Val := Lhs or Rhs; Exit(True); end
        else if OpCode = '&' then begin Val := Lhs and Rhs; Exit(True); end
        else if OpCode = '^' then begin Val := Lhs xor Rhs; Exit(True); end
        else if (OpCode = '<<') and (Rhs >= 0) and (Rhs <= 63) then begin Val := Lhs shl Rhs; Exit(True); end
        else if (OpCode = '>>') and (Rhs >= 0) and (Rhs <= 63) then begin Val := Lhs shr Rhs; Exit(True); end
        else if OpCode = '+' then begin Val := Lhs + Rhs; Exit(True); end
        else if OpCode = '-' then begin Val := Lhs - Rhs; Exit(True); end
        else if OpCode = '*' then begin Val := Lhs * Rhs; Exit(True); end
        else if (OpCode = '/') and (Rhs <> 0) then begin Val := Lhs div Rhs; Exit(True); end
        else if (OpCode = '%') and (Rhs <> 0) then begin Val := Lhs mod Rhs; Exit(True); end;
      end;
    end;
    Exit(False);
  end;
end;

function ExtractEnumConstIntValue(ECNode: TJSONObject; KnownIntConsts: TStrings; out Val: Int64): Boolean;
var
  InnerArr: TJSONArray;
  D: TJSONData;
  I: Integer;
begin
  Result := False;
  Val := 0;
  D := ECNode.Find('inner');
  if (D = nil) or (D.JSONType <> jtArray) then Exit;
  InnerArr := TJSONArray(D);
  for I := 0 to InnerArr.Count - 1 do
  begin
    if InnerArr[I].JSONType <> jtObject then Continue;
    if EvalClangConstExprNode(TJSONObject(InnerArr[I]), KnownIntConsts, Val) then
      Exit(True);
  end;
end;

type
  TBoundFuncInfo = record
    Name: string;
    RetType: string;
    ParamNames: array of string;
    ParamTypes: array of string;
    IsVariadic: Boolean;
  end;

function GenerateBindingsFromCHeader(const Opts: TBindgenOptions; out GeneratedCode, ErrMsg: string): Boolean;
var
  Info: TToolchainInfo;
  ClangParams, JsonText, ErrText, AbsHeader, NormHeader, HeaderBase, CurFile, NodeFile: string;
  ModName, RecId, RecName, TagUsed, FieldName, OrigFieldName, FieldType, RawQual, RetC, FuncName, OrigFuncName, ParamsStr, ParamName, ParamType, AliasTarget: string;
  Code, I, J, K, POpen, ArgIdx, FIdx: Integer;
  RootData, D, TypeData: TJSONData;
  RootObj, NodeObj, ChildObj, RecObj, RefObj: TJSONObject;
  TopInner, SelectedNodes, RecInner, TypedefInner: TJSONArray;
  AnonIdList, AnonNameList, ConsumedTypedefIds, CompleteRecNames, OpaqueRecNames: TStringList;
  ConstNames, ConstLines, KnownIntConsts, KnownStrConsts, TypeNames, TypeLines, FuncNames, FuncLines: TStringList;
  WrapperDeclLines, WrapperImplLines: TStringList;
  BoundFuncs: array of TBoundFuncInfo;
  ForwardOpaqueNodes: TFPList;
  IsPacked, HasFields, HasCompound, HasVarArgs, WasRenamed, MatchFile, NeedsWrap: Boolean;
  EnumNextVal, ExplicitVal: Int64;
  WrapName, WrapParams, CallArgs, WrapRet, LocalRawDecl: string;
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
  OpaqueRecNames := TStringList.Create;
  ConstNames := TStringList.Create;
  ConstLines := TStringList.Create;
  KnownIntConsts := TStringList.Create;
  KnownIntConsts.CaseSensitive := True;
  KnownStrConsts := TStringList.Create;
  KnownStrConsts.CaseSensitive := True;
  TypeNames := TStringList.Create;
  TypeLines := TStringList.Create;
  FuncNames := TStringList.Create;
  FuncLines := TStringList.Create;
  WrapperDeclLines := TStringList.Create;
  WrapperImplLines := TStringList.Create;
  SetLength(BoundFuncs, 0);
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

    // 3. Extract #define literal and constant-expression macros (pass 1)
    ExtractCDefinesFromFile(AbsHeader, ConstNames, ConstLines, KnownIntConsts, KnownStrConsts);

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
          if RecInner.Count > 0 then
          begin
            if RecName <> '' then
              ConstLines.Add(Format('    // enum %s', [RecName]))
            else
              ConstLines.Add('    // anonymous enum');
          end;
          EnumNextVal := 0;
          for J := 0 to RecInner.Count - 1 do
          begin
            if RecInner[J].JSONType <> jtObject then Continue;
            ChildObj := TJSONObject(RecInner[J]);
            if ChildObj.Get('kind', '') <> 'EnumConstantDecl' then Continue;
            OrigFieldName := ChildObj.Get('name', '');
            FieldName := SanitizeDelSafeIdent(OrigFieldName, WasRenamed);
            if ExtractEnumConstIntValue(ChildObj, KnownIntConsts, ExplicitVal) then
              EnumNextVal := ExplicitVal;
            KnownIntConsts.Values[OrigFieldName] := IntToStr(EnumNextVal);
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

        FIdx := Length(BoundFuncs);
        SetLength(BoundFuncs, FIdx + 1);
        BoundFuncs[FIdx].Name := FuncName;
        BoundFuncs[FIdx].RetType := RetC;
        SetLength(BoundFuncs[FIdx].ParamNames, 0);
        SetLength(BoundFuncs[FIdx].ParamTypes, 0);
        BoundFuncs[FIdx].IsVariadic := False;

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
            SetLength(BoundFuncs[FIdx].ParamNames, ArgIdx + 1);
            SetLength(BoundFuncs[FIdx].ParamTypes, ArgIdx + 1);
            BoundFuncs[FIdx].ParamNames[ArgIdx] := ParamName;
            BoundFuncs[FIdx].ParamTypes[ArgIdx] := ParamType;
            if ParamsStr <> '' then ParamsStr := ParamsStr + '; ';
            ParamsStr := ParamsStr + ParamName + ': ' + ParamType;
            Inc(ArgIdx);
          end;
        end;

        HasVarArgs := NodeObj.Get('variadic', False) and (ArgIdx > 0);
        BoundFuncs[FIdx].IsVariadic := HasVarArgs;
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

    // 4b. Second #define pass so macros referencing enum constants also resolve
    ExtractCDefinesFromFile(AbsHeader, ConstNames, ConstLines, KnownIntConsts, KnownStrConsts);

    // Emit any remaining opaque forward structs that had no complete definition
    for I := 0 to ForwardOpaqueNodes.Count - 1 do
    begin
      RecObj := TJSONObject(ForwardOpaqueNodes[I]);
      RecName := SanitizeDelSafeIdent(RecObj.Get('name', ''), WasRenamed);
      if (RecName <> '') and (TypeNames.IndexOf(RecName) < 0) then
      begin
        TypeNames.Add(RecName);
        OpaqueRecNames.Add(RecName);
        TypeLines.Add('    @repr(C)');
        TypeLines.Add(Format('    %s = record', [RecName]));
        TypeLines.Add('        _opaque: UInt8;');
        TypeLines.Add('    end record;');
      end;
    end;

    // 4c. Optional safe-wrapper scaffolding (--safe-wrapper)
    if Opts.SafeWrapper then
    begin
      if OpaqueRecNames.Count > 0 then
      begin
        WrapperDeclLines.Add('// Opaque C handle types detected: ' + OpaqueRecNames.CommaText);
        WrapperDeclLines.Add('// Tip: Pair create/open calls with close/free via `defer` for deterministic cleanup.');
      end;
      for I := 0 to High(BoundFuncs) do
      begin
        if BoundFuncs[I].IsVariadic then Continue;
        NeedsWrap := (BoundFuncs[I].RetType = 'CStr') or
                     (BoundFuncs[I].RetType = 'Pointer') or
                     ((Length(BoundFuncs[I].RetType) > 1) and (BoundFuncs[I].RetType[1] = '^'));
        if not NeedsWrap then
          for J := 0 to High(BoundFuncs[I].ParamTypes) do
            if BoundFuncs[I].ParamTypes[J] = 'CStr' then
            begin
              NeedsWrap := True;
              Break;
            end;
        if not NeedsWrap then Continue;

        WrapName := 'Safe_' + BoundFuncs[I].Name;
        if (FuncNames.IndexOf(WrapName) >= 0) or (TypeNames.IndexOf(WrapName) >= 0) then Continue;
        FuncNames.Add(WrapName);

        WrapParams := '';
        CallArgs := '';
        for J := 0 to High(BoundFuncs[I].ParamNames) do
        begin
          if WrapParams <> '' then WrapParams := WrapParams + '; ';
          if CallArgs <> '' then CallArgs := CallArgs + ', ';
          if BoundFuncs[I].ParamTypes[J] = 'CStr' then
          begin
            WrapParams := WrapParams + 'borrow ' + BoundFuncs[I].ParamNames[J] + ': String';
            CallArgs := CallArgs + 'StringAsCStr(borrow ' + BoundFuncs[I].ParamNames[J] + ')';
          end
          else
          begin
            WrapParams := WrapParams + BoundFuncs[I].ParamNames[J] + ': ' + BoundFuncs[I].ParamTypes[J];
            CallArgs := CallArgs + BoundFuncs[I].ParamNames[J];
          end;
        end;

        if BoundFuncs[I].RetType = 'CStr' then
        begin
          WrapRet := 'String';
          LocalRawDecl := '    raw: CStr;';
          WrapperDeclLines.Add(Format('function %s(%s) return %s;', [WrapName, WrapParams, WrapRet]));
          WrapperImplLines.Add(Format('function %s(%s) return %s is', [WrapName, WrapParams, WrapRet]));
          WrapperImplLines.Add('var');
          WrapperImplLines.Add(LocalRawDecl);
          WrapperImplLines.Add('begin');
          WrapperImplLines.Add('    unsafe');
          WrapperImplLines.Add(Format('        raw := %s(%s);', [BoundFuncs[I].Name, CallArgs]));
          WrapperImplLines.Add('        if raw = nil then');
          WrapperImplLines.Add('            return "";');
          WrapperImplLines.Add('        end if;');
          WrapperImplLines.Add('        return CStrToString(raw);');
          WrapperImplLines.Add('    end unsafe;');
          WrapperImplLines.Add(Format('end %s;', [WrapName]));
          WrapperImplLines.Add('');
        end
        else if (BoundFuncs[I].RetType = 'Pointer') or
                ((Length(BoundFuncs[I].RetType) > 1) and (BoundFuncs[I].RetType[1] = '^')) then
        begin
          WrapRet := 'Option<' + BoundFuncs[I].RetType + '>';
          LocalRawDecl := '    raw: ' + BoundFuncs[I].RetType + ';';
          WrapperDeclLines.Add(Format('function %s(%s) return %s;', [WrapName, WrapParams, WrapRet]));
          WrapperImplLines.Add(Format('function %s(%s) return %s is', [WrapName, WrapParams, WrapRet]));
          WrapperImplLines.Add('var');
          WrapperImplLines.Add(LocalRawDecl);
          WrapperImplLines.Add('begin');
          WrapperImplLines.Add('    unsafe');
          WrapperImplLines.Add(Format('        raw := %s(%s);', [BoundFuncs[I].Name, CallArgs]));
          WrapperImplLines.Add('    end unsafe;');
          WrapperImplLines.Add('    if raw = nil then');
          WrapperImplLines.Add('        return None;');
          WrapperImplLines.Add('    end if;');
          WrapperImplLines.Add('    return Some(raw);');
          WrapperImplLines.Add(Format('end %s;', [WrapName]));
          WrapperImplLines.Add('');
        end
        else if SameText(BoundFuncs[I].RetType, 'Void') then
        begin
          WrapperDeclLines.Add(Format('procedure %s(%s);', [WrapName, WrapParams]));
          WrapperImplLines.Add(Format('procedure %s(%s) is', [WrapName, WrapParams]));
          WrapperImplLines.Add('begin');
          WrapperImplLines.Add('    unsafe');
          WrapperImplLines.Add(Format('        %s(%s);', [BoundFuncs[I].Name, CallArgs]));
          WrapperImplLines.Add('    end unsafe;');
          WrapperImplLines.Add(Format('end %s;', [WrapName]));
          WrapperImplLines.Add('');
        end
        else
        begin
          WrapRet := BoundFuncs[I].RetType;
          WrapperDeclLines.Add(Format('function %s(%s) return %s;', [WrapName, WrapParams, WrapRet]));
          WrapperImplLines.Add(Format('function %s(%s) return %s is', [WrapName, WrapParams, WrapRet]));
          WrapperImplLines.Add('begin');
          WrapperImplLines.Add('    unsafe');
          WrapperImplLines.Add(Format('        return %s(%s);', [BoundFuncs[I].Name, CallArgs]));
          WrapperImplLines.Add('    end unsafe;');
          WrapperImplLines.Add(Format('end %s;', [WrapName]));
          WrapperImplLines.Add('');
        end;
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

    if WrapperDeclLines.Count > 0 then
    begin
      OutSL.Add('// Safe idiomatic wrappers (--safe-wrapper)');
      for I := 0 to WrapperDeclLines.Count - 1 do
        OutSL.Add(WrapperDeclLines[I]);
      OutSL.Add('');
    end;

    OutSL.Add('implementation');
    OutSL.Add('');

    if WrapperImplLines.Count > 0 then
    begin
      for I := 0 to WrapperImplLines.Count - 1 do
        OutSL.Add(WrapperImplLines[I]);
    end;

    OutSL.Add('end ' + ModName + '.');

    GeneratedCode := OutSL.Text;
    Result := True;
  finally
    OutSL.Free;
    ForwardOpaqueNodes.Free;
    WrapperImplLines.Free;
    WrapperDeclLines.Free;
    FuncLines.Free;
    FuncNames.Free;
    TypeLines.Free;
    TypeNames.Free;
    KnownStrConsts.Free;
    KnownIntConsts.Free;
    ConstLines.Free;
    ConstNames.Free;
    OpaqueRecNames.Free;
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
