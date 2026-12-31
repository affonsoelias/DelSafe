unit uDelSafeDiagnostics;

{$mode objfpc}{$H+}
{$codepage utf8}

// =============================================================================
// uDelSafeDiagnostics — Rich Multi-Span Errors, --explain & Auto-Fix Edits
// -----------------------------------------------------------------------------
// Purpose:        Enriches E0xxx diagnostics with source snippets, contextual
//                 helps, MachineApplicable TDiagEdit fixes, and --explain guides.
// Inputs/Outputs: Error code/location/source -> formatted ANSI text & suggestions.
// Used by:        delsafec.lpr, uDelSafeTypeChecker, uDelSafeBorrowChecker, uDelSafeLSP
// Docs:           docs/compiler-guide/03_SEMANTICS_SAFETY.md
// =============================================================================

interface

uses
  SysUtils, Classes, Math,
  uDelSafeAST, uDelSafeSymbols;

type
  TDiagSeverity = (dsError, dsWarning, dsNote, dsHelp);
  TDiagApplicability = (daMachineApplicable, daMaybeIncorrect, daHasPlaceholders);

  TDiagSpan = record
    FilePath: string;
    StartLine: Integer;
    StartCol: Integer;
    EndLine: Integer;
    EndCol: Integer;
    LabelText: string;
    IsPrimary: Boolean;
  end;

  TDiagEdit = record
    FilePath: string;
    StartLine: Integer; // 1-based inclusive
    StartCol: Integer;  // 1-based inclusive
    EndLine: Integer;   // 1-based inclusive
    EndCol: Integer;    // 1-based exclusive
    NewText: string;
  end;

  TDiagSuggestion = record
    Title: string;
    Applicability: TDiagApplicability;
    Edits: array of TDiagEdit;
  end;

  TDelSafeDiagnostic = class
  public
    Severity: TDiagSeverity;
    Code: string;
    Message: string;
    RawMessage: string;
    FilePath: string;
    Line: Integer;
    Col: Integer;
    EndCol: Integer;
    Spans: array of TDiagSpan;
    Notes: TStringList;
    HelpLines: TStringList;
    Suggestions: array of TDiagSuggestion;
    constructor Create(ASeverity: TDiagSeverity; const ACode, AMsg, ARawMsg, AFilePath: string; ALine, ACol, AEndCol: Integer);
    destructor Destroy; override;
    procedure AddSpan(const AFilePath: string; AStartLine, AStartCol, AEndLine, AEndCol: Integer;
                      const ALabel: string; AIsPrimary: Boolean);
    procedure AddNote(const ANote: string);
    procedure AddHelp(const AHelp: string);
    procedure AddSingleEditSuggestion(const ATitle: string; AApp: TDiagApplicability;
                                      const AFilePath: string; AStartLine, AStartCol, AEndLine, AEndCol: Integer;
                                      const ANewText: string);
    function SeverityString: string;
  end;

  TDiagnosticsBag = class
  private
    FItems: TFPList;
    FMaxErrors: Integer;
    function GetCount: Integer;
    function GetItem(Index: Integer): TDelSafeDiagnostic;
  public
    constructor Create(AMaxErrors: Integer = 20);
    destructor Destroy; override;
    procedure Add(Diag: TDelSafeDiagnostic);
    procedure Clear;
    function ErrorCount: Integer;
    function HasErrors: Boolean;
    function IsFull: Boolean;
    function CombinedMessage: string;
    property Count: Integer read GetCount;
    property MaxErrors: Integer read FMaxErrors write FMaxErrors;
    property Items[Index: Integer]: TDelSafeDiagnostic read GetItem; default;
  end;

  EDelSafeDiagnosticBatch = class(Exception);

function ApplicabilityToString(AApp: TDiagApplicability): string;
function LevenshteinDistance(const A, B: string): Integer;
function BuildEnrichedDiagnostic(const ACode, ARawMessage, AFilePath, ASourceText: string;
                                 ALine, ACol: Integer;
                                 AMovedLine: Integer = 0; AMovedCol: Integer = 0;
                                 AModule: TASTModule = nil; ASymbols: TSymbolTable = nil): TDelSafeDiagnostic;
function RenderDiagnostic(Diag: TDelSafeDiagnostic; UseColor: Boolean; const SourceOverride: string = ''): string;
function RenderDiagnosticsBag(Bag: TDiagnosticsBag; UseColor: Boolean; const SourceOverride: string = ''): string;
function ApplyDiagnosticFixes(Bag: TDiagnosticsBag; DryRun: Boolean;
                              out AppliedCount: Integer; out Summary: string): Boolean;
function HasErrorExplanation(const ACode: string): Boolean;
function GetErrorExplanation(const ACode: string): string;
function ListSupportedErrorCodes: string;

implementation

const
  ANSI_RESET  = #27'[0m';
  ANSI_BOLD   = #27'[1m';
  ANSI_RED    = #27'[1;31m';
  ANSI_BLUE   = #27'[1;34m';
  ANSI_CYAN   = #27'[1;36m';
  ANSI_GREEN  = #27'[1;32m';
  ANSI_YELLOW = #27'[1;33m';

function ApplicabilityToString(AApp: TDiagApplicability): string;
begin
  case AApp of
    daMachineApplicable: Result := 'MachineApplicable';
    daMaybeIncorrect: Result := 'MaybeIncorrect';
    daHasPlaceholders: Result := 'HasPlaceholders';
  else
    Result := 'MaybeIncorrect';
  end;
end;

function LevenshteinDistance(const A, B: string): Integer;
var
  LA, LB, I, J, Cost: Integer;
  LA_Str, LB_Str: string;
  PrevRow, CurRow: array of Integer;
begin
  LA_Str := LowerCase(A);
  LB_Str := LowerCase(B);
  LA := Length(LA_Str);
  LB := Length(LB_Str);
  if LA = 0 then Exit(LB);
  if LB = 0 then Exit(LA);

  SetLength(PrevRow, LB + 1);
  SetLength(CurRow, LB + 1);
  for J := 0 to LB do
    PrevRow[J] := J;

  for I := 1 to LA do
  begin
    CurRow[0] := I;
    for J := 1 to LB do
    begin
      if LA_Str[I] = LB_Str[J] then Cost := 0 else Cost := 1;
      CurRow[J] := Min(CurRow[J - 1] + 1, Min(PrevRow[J] + 1, PrevRow[J - 1] + Cost));
    end;
    for J := 0 to LB do
      PrevRow[J] := CurRow[J];
  end;
  Result := PrevRow[LB];
end;

{ TDelSafeDiagnostic }

constructor TDelSafeDiagnostic.Create(ASeverity: TDiagSeverity; const ACode, AMsg, ARawMsg, AFilePath: string;
                                      ALine, ACol, AEndCol: Integer);
begin
  inherited Create;
  Severity := ASeverity;
  Code := ACode;
  Message := AMsg;
  RawMessage := ARawMsg;
  FilePath := AFilePath;
  Line := ALine;
  Col := ACol;
  EndCol := Max(ACol + 1, AEndCol);
  Notes := TStringList.Create;
  HelpLines := TStringList.Create;
end;

destructor TDelSafeDiagnostic.Destroy;
begin
  Notes.Free;
  HelpLines.Free;
  inherited Destroy;
end;

procedure TDelSafeDiagnostic.AddSpan(const AFilePath: string; AStartLine, AStartCol, AEndLine, AEndCol: Integer;
                                     const ALabel: string; AIsPrimary: Boolean);
var
  Idx: Integer;
begin
  Idx := Length(Spans);
  SetLength(Spans, Idx + 1);
  Spans[Idx].FilePath := AFilePath;
  Spans[Idx].StartLine := AStartLine;
  Spans[Idx].StartCol := Max(1, AStartCol);
  Spans[Idx].EndLine := Max(AStartLine, AEndLine);
  Spans[Idx].EndCol := Max(Spans[Idx].StartCol + 1, AEndCol);
  Spans[Idx].LabelText := ALabel;
  Spans[Idx].IsPrimary := AIsPrimary;
end;

procedure TDelSafeDiagnostic.AddNote(const ANote: string);
begin
  if ANote <> '' then Notes.Add(ANote);
end;

procedure TDelSafeDiagnostic.AddHelp(const AHelp: string);
begin
  if AHelp <> '' then HelpLines.Add(AHelp);
end;

procedure TDelSafeDiagnostic.AddSingleEditSuggestion(const ATitle: string; AApp: TDiagApplicability;
                                                       const AFilePath: string; AStartLine, AStartCol, AEndLine, AEndCol: Integer;
                                                       const ANewText: string);
var
  Idx: Integer;
begin
  Idx := Length(Suggestions);
  SetLength(Suggestions, Idx + 1);
  Suggestions[Idx].Title := ATitle;
  Suggestions[Idx].Applicability := AApp;
  SetLength(Suggestions[Idx].Edits, 1);
  Suggestions[Idx].Edits[0].FilePath := AFilePath;
  Suggestions[Idx].Edits[0].StartLine := AStartLine;
  Suggestions[Idx].Edits[0].StartCol := Max(1, AStartCol);
  Suggestions[Idx].Edits[0].EndLine := Max(AStartLine, AEndLine);
  Suggestions[Idx].Edits[0].EndCol := Max(1, AEndCol);
  Suggestions[Idx].Edits[0].NewText := ANewText;
end;

function TDelSafeDiagnostic.SeverityString: string;
begin
  case Severity of
    dsError: Result := 'Error';
    dsWarning: Result := 'Warning';
    dsNote: Result := 'Note';
    dsHelp: Result := 'Help';
  else
    Result := 'Error';
  end;
end;

{ TDiagnosticsBag }

constructor TDiagnosticsBag.Create(AMaxErrors: Integer);
begin
  inherited Create;
  FItems := TFPList.Create;
  if AMaxErrors <= 0 then
    FMaxErrors := 20
  else
    FMaxErrors := AMaxErrors;
end;

destructor TDiagnosticsBag.Destroy;
begin
  Clear;
  FItems.Free;
  inherited Destroy;
end;

function TDiagnosticsBag.GetCount: Integer;
begin
  Result := FItems.Count;
end;

function TDiagnosticsBag.GetItem(Index: Integer): TDelSafeDiagnostic;
begin
  Result := TDelSafeDiagnostic(FItems[Index]);
end;

procedure TDiagnosticsBag.Add(Diag: TDelSafeDiagnostic);
begin
  if not Assigned(Diag) then Exit;
  if IsFull then
  begin
    Diag.Free;
    Exit;
  end;
  FItems.Add(Diag);
end;

procedure TDiagnosticsBag.Clear;
var
  I: Integer;
begin
  for I := 0 to FItems.Count - 1 do
    TDelSafeDiagnostic(FItems[I]).Free;
  FItems.Clear;
end;

function TDiagnosticsBag.ErrorCount: Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to FItems.Count - 1 do
    if TDelSafeDiagnostic(FItems[I]).Severity = dsError then
      Inc(Result);
end;

function TDiagnosticsBag.HasErrors: Boolean;
begin
  Result := ErrorCount > 0;
end;

function TDiagnosticsBag.IsFull: Boolean;
begin
  Result := ErrorCount >= FMaxErrors;
end;

function TDiagnosticsBag.CombinedMessage: string;
var
  I: Integer;
begin
  Result := '';
  for I := 0 to FItems.Count - 1 do
  begin
    if I > 0 then Result := Result + LineEnding;
    Result := Result + TDelSafeDiagnostic(FItems[I]).RawMessage;
  end;
end;

{ Internal Helpers }

function StripBracketPrefix(const RawMsg: string): string;
var
  P: Integer;
begin
  Result := Trim(RawMsg);
  if (Length(Result) > 0) and (Result[1] = '[') then
  begin
    P := Pos(']:', Result);
    if P > 0 then
      Result := Trim(Copy(Result, P + 2, Length(Result)));
  end;
  P := Pos(LineEnding + '  --> Note:', Result);
  if P > 0 then
    Result := Trim(Copy(Result, 1, P - 1));
end;

procedure LoadSourceLinesFromFileOrText(const FilePath, SourceText: string; Lines: TStringList);
begin
  Lines.Clear;
  if SourceText <> '' then
    Lines.Text := SourceText
  else if (FilePath <> '') and FileExists(FilePath) then
  begin
    try
      Lines.LoadFromFile(FilePath);
    except
      Lines.Clear;
    end;
  end;
  if (Lines.Count > 0) and (Length(Lines[0]) >= 3) and
     (Lines[0][1] = #$EF) and (Lines[0][2] = #$BB) and (Lines[0][3] = #$BF) then
    Lines[0] := Copy(Lines[0], 4, Length(Lines[0]) - 3);
end;

function IsIdentChar(C: Char): Boolean;
begin
  Result := C in ['A'..'Z', 'a'..'z', '0'..'9', '_'];
end;

function InferTokenSpanOnLine(Lines: TStringList; Line1, Col1: Integer; out OutStartCol, OutEndCol: Integer): Boolean;
var
  LineText: string;
  P, Len: Integer;
  QuoteCh: Char;
begin
  OutStartCol := Max(1, Col1);
  OutEndCol := OutStartCol + 1;
  Result := False;
  if (Line1 < 1) or (Line1 > Lines.Count) then Exit;

  LineText := Lines[Line1 - 1];
  Len := Length(LineText);
  if Len = 0 then Exit;
  if OutStartCol > Len then OutStartCol := Len;

  P := OutStartCol;
  if LineText[P] in ['"', ''''] then
  begin
    QuoteCh := LineText[P];
    Inc(P);
    while P <= Len do
    begin
      if (LineText[P] = '\') and (P < Len) then
        Inc(P, 2)
      else if LineText[P] = QuoteCh then
      begin
        Inc(P);
        Break;
      end
      else
        Inc(P);
    end;
    OutEndCol := Max(OutStartCol + 1, P);
    Exit(True);
  end
  else if LineText[P] in ['0'..'9'] then
  begin
    while (P <= Len) and (LineText[P] in ['0'..'9', '_']) do
      Inc(P);
    if (P < Len) and (LineText[P] = '.') and (LineText[P + 1] in ['0'..'9']) then
    begin
      Inc(P);
      while (P <= Len) and (LineText[P] in ['0'..'9', '_']) do
        Inc(P);
    end;
    OutEndCol := Max(OutStartCol + 1, P);
    Exit(True);
  end
  else if IsIdentChar(LineText[P]) then
  begin
    while (P <= Len) and IsIdentChar(LineText[P]) do
      Inc(P);
    OutEndCol := Max(OutStartCol + 1, P);
    Exit(True);
  end
  else if (OutStartCol + 1 <= Len) and IsIdentChar(LineText[OutStartCol + 1]) then
  begin
    OutStartCol := OutStartCol + 1;
    P := OutStartCol;
    while (P <= Len) and IsIdentChar(LineText[P]) do
      Inc(P);
    OutEndCol := Max(OutStartCol + 1, P);
    Exit(True);
  end
  else
  begin
    // Advance until whitespace or delimiter
    while (P <= Len) and (not (LineText[P] in [' ', #9, ';', ',', ')', ']', ':'])) do
      Inc(P);
    OutEndCol := Max(OutStartCol + 1, P);
    Result := True;
  end;
end;

function FindWordColumnOnLine(const LineText, Word: string; PreferFromCol: Integer = 1): Integer;
var
  P, Len, WLen: Integer;
  LeftOk, RightOk: Boolean;
begin
  Result := 0;
  if (Word = '') or (LineText = '') then Exit;
  Len := Length(LineText);
  WLen := Length(Word);
  P := Max(1, PreferFromCol);
  while P <= Len - WLen + 1 do
  begin
    if SameText(Copy(LineText, P, WLen), Word) then
    begin
      LeftOk := (P = 1) or (not IsIdentChar(LineText[P - 1]));
      RightOk := (P + WLen > Len) or (not IsIdentChar(LineText[P + WLen]));
      if LeftOk and RightOk then Exit(P);
    end;
    Inc(P);
  end;
  // Retry from column 1 if PreferFromCol missed
  if PreferFromCol > 1 then
    Result := FindWordColumnOnLine(LineText, Word, 1);
end;

procedure ExtractQuotedTokens(const Msg: string; Quotes: TStringList);
var
  I, StartIdx: Integer;
  InQ: Boolean;
begin
  Quotes.Clear;
  InQ := False;
  StartIdx := 0;
  for I := 1 to Length(Msg) do
  begin
    if Msg[I] = '"' then
    begin
      if not InQ then
      begin
        InQ := True;
        StartIdx := I + 1;
      end
      else
      begin
        Quotes.Add(Copy(Msg, StartIdx, I - StartIdx));
        InQ := False;
      end;
    end;
  end;
end;

function ExtractQuotedAfter(const Msg, Marker: string): string;
var
  P, StartIdx, EndIdx: Integer;
begin
  Result := '';
  P := Pos(Marker, Msg);
  if P <= 0 then Exit;
  StartIdx := P + Length(Marker);
  if (Marker <> '') and (Marker[Length(Marker)] <> '"') then
  begin
    while (StartIdx <= Length(Msg)) and (Msg[StartIdx] in [' ', #9, ':']) do
      Inc(StartIdx);
    if (StartIdx > Length(Msg)) or (Msg[StartIdx] <> '"') then Exit;
    Inc(StartIdx);
  end;
  EndIdx := StartIdx;
  while (EndIdx <= Length(Msg)) and (Msg[EndIdx] <> '"') do
    Inc(EndIdx);
  if EndIdx <= Length(Msg) then
    Result := Copy(Msg, StartIdx, EndIdx - StartIdx);
end;

function IsIntDiagType(const T: string): Boolean;
begin
  Result :=
    SameText(T, 'Int8') or SameText(T, 'Int16') or SameText(T, 'Int32') or SameText(T, 'Int64') or
    SameText(T, 'UInt8') or SameText(T, 'UInt16') or SameText(T, 'UInt32') or SameText(T, 'UInt64') or
    SameText(T, 'ISize') or SameText(T, 'USize') or
    SameText(T, 'CChar') or SameText(T, 'CShort') or SameText(T, 'CInt') or SameText(T, 'CUInt') or
    SameText(T, 'CLong') or SameText(T, 'CULong') or SameText(T, 'CSizeT') or
    SameText(T, 'IntLiteral');
end;

function IsFloatDiagType(const T: string): Boolean;
begin
  Result :=
    SameText(T, 'Float32') or SameText(T, 'Float64') or
    SameText(T, 'CFloat') or SameText(T, 'CDouble') or
    SameText(T, 'FloatLiteral');
end;

function IsCastableScalarType(const T: string): Boolean;
begin
  Result := IsIntDiagType(T) or IsFloatDiagType(T) or SameText(T, 'Char') or SameText(T, 'Bool');
end;

procedure AddCandidateUnique(Cands: TStringList; const S: string);
begin
  if (S <> '') and (Pos('__', S) <> 1) and (Cands.IndexOf(S) < 0) then
    Cands.Add(S);
end;

procedure CollectSymbolCandidates(AModule: TASTModule; ASymbols: TSymbolTable;
                                  IncludeTypes, IncludeValues: Boolean;
                                  const TargetRecName: string; Cands: TStringList);
var
  I, J: Integer;
  Node: TASTNode;
  Rec: TASTRecordDecl;
  Enm: TASTEnumDecl;
  Func: TASTFunction;
  ConstD: TASTConstDecl;
  VarD: TASTVarDecl;
  TraitD: TASTTraitDecl;
  CurScope: TScope;
begin
  if IncludeTypes then
  begin
    AddCandidateUnique(Cands, 'Int8');
    AddCandidateUnique(Cands, 'Int16');
    AddCandidateUnique(Cands, 'Int32');
    AddCandidateUnique(Cands, 'Int64');
    AddCandidateUnique(Cands, 'UInt8');
    AddCandidateUnique(Cands, 'UInt16');
    AddCandidateUnique(Cands, 'UInt32');
    AddCandidateUnique(Cands, 'UInt64');
    AddCandidateUnique(Cands, 'Float32');
    AddCandidateUnique(Cands, 'Float64');
    AddCandidateUnique(Cands, 'Bool');
    AddCandidateUnique(Cands, 'Char');
    AddCandidateUnique(Cands, 'String');
    AddCandidateUnique(Cands, 'CStr');
    AddCandidateUnique(Cands, 'Pointer');
    AddCandidateUnique(Cands, 'ISize');
    AddCandidateUnique(Cands, 'USize');
    AddCandidateUnique(Cands, 'Result');
    AddCandidateUnique(Cands, 'Option');
  end;

  if IncludeValues then
  begin
    AddCandidateUnique(Cands, 'PrintLn');
    AddCandidateUnique(Cands, 'Print');
    AddCandidateUnique(Cands, 'ReadLn');
    AddCandidateUnique(Cands, 'Length');
    AddCandidateUnique(Cands, 'IntToStr');
    AddCandidateUnique(Cands, 'StrToInt');
    AddCandidateUnique(Cands, 'Ok');
    AddCandidateUnique(Cands, 'Err');
    AddCandidateUnique(Cands, 'Some');
    AddCandidateUnique(Cands, 'None');
    AddCandidateUnique(Cands, 'CStrToString');
    AddCandidateUnique(Cands, 'StringAsCStr');
  end;

  if Assigned(AModule) then
  begin
    for I := 0 to AModule.Types.Count - 1 do
    begin
      Node := AModule.Types[I];
      if Node is TASTRecordDecl then
      begin
        Rec := TASTRecordDecl(Node);
        if (TargetRecName <> '') and SameText(Rec.Name, TargetRecName) then
        begin
          for J := 0 to Rec.Fields.Count - 1 do
            AddCandidateUnique(Cands, TASTRecordField(Rec.Fields[J]).Name);
        end
        else if IncludeTypes then
          AddCandidateUnique(Cands, Rec.Name);
      end
      else if Node is TASTEnumDecl then
      begin
        Enm := TASTEnumDecl(Node);
        if (TargetRecName <> '') and SameText(Enm.Name, TargetRecName) then
        begin
          for J := 0 to Enm.Variants.Count - 1 do
            AddCandidateUnique(Cands, TASTEnumVariant(Enm.Variants[J]).Name);
        end
        else
        begin
          if IncludeTypes then AddCandidateUnique(Cands, Enm.Name);
          if IncludeValues and (TargetRecName = '') then
            for J := 0 to Enm.Variants.Count - 1 do
              AddCandidateUnique(Cands, TASTEnumVariant(Enm.Variants[J]).Name);
        end;
      end
      else if IncludeTypes then
      begin
        if Node is TASTArrayDecl then AddCandidateUnique(Cands, TASTArrayDecl(Node).Name)
        else if Node is TASTSetDecl then AddCandidateUnique(Cands, TASTSetDecl(Node).Name)
        else if Node is TASTSubrangeDecl then AddCandidateUnique(Cands, TASTSubrangeDecl(Node).Name)
        else if Node is TASTMapDecl then AddCandidateUnique(Cands, TASTMapDecl(Node).Name)
        else if Node is TASTTypeAliasDecl then AddCandidateUnique(Cands, TASTTypeAliasDecl(Node).Name);
      end;
    end;

    if IncludeValues and (TargetRecName = '') then
    begin
      for I := 0 to AModule.Constants.Count - 1 do
      begin
        ConstD := TASTConstDecl(AModule.Constants[I]);
        AddCandidateUnique(Cands, ConstD.Name);
      end;
      for I := 0 to AModule.ModuleVars.Count - 1 do
      begin
        VarD := TASTVarDecl(AModule.ModuleVars[I]);
        AddCandidateUnique(Cands, VarD.Name);
      end;
      for I := 0 to AModule.Functions.Count - 1 do
      begin
        Func := TASTFunction(AModule.Functions[I]);
        AddCandidateUnique(Cands, Func.Name);
        for J := 0 to Func.Params.Count - 1 do
          AddCandidateUnique(Cands, TASTParam(Func.Params[J]).Name);
        for J := 0 to Func.LocalVars.Count - 1 do
          AddCandidateUnique(Cands, TASTVarDecl(Func.LocalVars[J]).Name);
      end;
      if Assigned(AModule.ProgramBlock) then
      begin
        for I := 0 to AModule.ProgramBlock.LocalVars.Count - 1 do
          AddCandidateUnique(Cands, TASTVarDecl(AModule.ProgramBlock.LocalVars[I]).Name);
      end;
    end;

    if IncludeTypes then
    begin
      for I := 0 to AModule.Traits.Count - 1 do
      begin
        TraitD := TASTTraitDecl(AModule.Traits[I]);
        AddCandidateUnique(Cands, TraitD.Name);
      end;
    end;
  end;

  if Assigned(ASymbols) and (TargetRecName = '') then
  begin
    CurScope := ASymbols.CurrentScope;
    while Assigned(CurScope) do
    begin
      if Assigned(CurScope.Symbols) then
      begin
        for I := 0 to CurScope.Symbols.Count - 1 do
        begin
          if TSymbol(CurScope.Symbols[I]).Kind = skType then
          begin
            if IncludeTypes then
              AddCandidateUnique(Cands, TSymbol(CurScope.Symbols[I]).Name);
          end
          else if IncludeValues then
            AddCandidateUnique(Cands, TSymbol(CurScope.Symbols[I]).Name);
        end;
      end;
      CurScope := CurScope.Parent;
    end;
    if Assigned(ASymbols.GlobalScope) and (ASymbols.GlobalScope <> ASymbols.CurrentScope) and Assigned(ASymbols.GlobalScope.Symbols) then
    begin
      for I := 0 to ASymbols.GlobalScope.Symbols.Count - 1 do
      begin
        if TSymbol(ASymbols.GlobalScope.Symbols[I]).Kind = skType then
        begin
          if IncludeTypes then
            AddCandidateUnique(Cands, TSymbol(ASymbols.GlobalScope.Symbols[I]).Name);
        end
        else if IncludeValues then
          AddCandidateUnique(Cands, TSymbol(ASymbols.GlobalScope.Symbols[I]).Name);
      end;
    end;
  end;
end;

function FindClosestCandidate(const Target: string; Cands: TStringList; MaxDist: Integer = 2): string;
var
  I, D, BestDist: Integer;
  T: string;
begin
  Result := '';
  if (Target = '') or (not Assigned(Cands)) then Exit;
  BestDist := MaxDist + 1;
  T := LowerCase(Target);
  for I := 0 to Cands.Count - 1 do
  begin
    if SameText(Cands[I], Target) then Continue;
    D := LevenshteinDistance(T, LowerCase(Cands[I]));
    if D < BestDist then
    begin
      BestDist := D;
      Result := Cands[I];
    end;
  end;
end;

function LookupStdlibModuleForSymbol(const SymName: string): string;
begin
  Result := '';
  if SameText(SymName, 'Trim') or SameText(SymName, 'TrimLeft') or SameText(SymName, 'TrimRight') or
     SameText(SymName, 'ToUpper') or SameText(SymName, 'ToLower') or SameText(SymName, 'StartsWith') or
     SameText(SymName, 'EndsWith') or SameText(SymName, 'Contains') or SameText(SymName, 'ReplaceAll') or
     SameText(SymName, 'Split') or SameText(SymName, 'Join') or SameText(SymName, 'IndexOfStr') or
     SameText(SymName, 'PadLeft') or SameText(SymName, 'PadRight') or SameText(SymName, 'RepeatStr') then
    Exit('std.strings')
  else if SameText(SymName, 'ByteBuffer') or SameText(SymName, 'NewByteBuffer') or SameText(SymName, 'HexEncode') or
          SameText(SymName, 'HexDecode') or SameText(SymName, 'Base64Encode') or SameText(SymName, 'Base64Decode') or
          SameText(SymName, 'Base64UrlEncode') or SameText(SymName, 'Base64UrlDecode') then
    Exit('std.bytes')
  else if SameText(SymName, 'PathJoin') or SameText(SymName, 'PathNormalize') or SameText(SymName, 'PathDir') or
          SameText(SymName, 'PathBase') or SameText(SymName, 'PathExt') or SameText(SymName, 'PathIsAbsolute') then
    Exit('std.path')
  else if SameText(SymName, 'EnvGet') or SameText(SymName, 'EnvSet') or SameText(SymName, 'EnvHas') or
          SameText(SymName, 'EnvRemove') or SameText(SymName, 'EnvAll') then
    Exit('std.env')
  else if SameText(SymName, 'Url') or SameText(SymName, 'ParseUrl') or SameText(SymName, 'ParseQuery') or
          SameText(SymName, 'QueryGet') or SameText(SymName, 'QueryGetAll') or SameText(SymName, 'PercentEncode') or
          SameText(SymName, 'PercentDecode') then
    Exit('std.url')
  else if SameText(SymName, 'ProcessResult') or SameText(SymName, 'RunCommand') or SameText(SymName, 'RunShell') or
          SameText(SymName, 'ExecCapture') then
    Exit('std.process')
  else if SameText(SymName, 'CliArgs') or SameText(SymName, 'ParseArgs') or SameText(SymName, 'HasFlag') or
          SameText(SymName, 'GetFlagValue') then
    Exit('std.cli')
  else if SameText(SymName, 'Logger') or SameText(SymName, 'LogInfo') or SameText(SymName, 'LogWarn') or
          SameText(SymName, 'LogError') or SameText(SymName, 'LogDebug') or SameText(SymName, 'NewLogger') then
    Exit('std.log')
  else if SameText(SymName, 'AssertEq') or SameText(SymName, 'AssertNe') or SameText(SymName, 'AssertTrue') or
          SameText(SymName, 'AssertFalse') or SameText(SymName, 'AssertApprox') then
    Exit('std.testing')
  else if SameText(SymName, 'Mutex') or SameText(SymName, 'NewMutex') or SameText(SymName, 'AtomicInt32') or
          SameText(SymName, 'AtomicInt64') or SameText(SymName, 'WaitGroup') then
    Exit('std.sync')
  else if SameText(SymName, 'ReadAllStdin') or SameText(SymName, 'WriteStdout') or SameText(SymName, 'WriteStderr') then
    Exit('std.io')
  else if SameText(SymName, 'Rng') or SameText(SymName, 'NewRng') or SameText(SymName, 'RandRange') or
          SameText(SymName, 'RandFloat') then
    Exit('std.random')
  else if SameText(SymName, 'OnShutdownSignal') or SameText(SymName, 'SignalRequested') or
          SameText(SymName, 'ClearShutdownSignal') then
    Exit('std.signal')
  else if SameText(SymName, 'FileInfo') or SameText(SymName, 'CreateDir') or SameText(SymName, 'HasDir') or
     SameText(SymName, 'GetFileInfo') or SameText(SymName, 'FileExists') or SameText(SymName, 'ReadFileToString') or
     SameText(SymName, 'WriteStringToFile') then
    Exit('std.fs')
  else if SameText(SymName, 'Timer') or SameText(SymName, 'NewTimer') or SameText(SymName, 'GetNanoseconds') or
          SameText(SymName, 'SleepMs') or SameText(SymName, 'CurrentTimeMs') then
    Exit('std.time')
  else if SameText(SymName, 'DateTime') or SameText(SymName, 'Duration') or SameText(SymName, 'NowUtc') or
          SameText(SymName, 'NowLocal') or SameText(SymName, 'ParseIso8601') or SameText(SymName, 'FormatIso8601') or
          SameText(SymName, 'FromUnixSeconds') or SameText(SymName, 'FromUnixMillis') then
    Exit('std.datetime')
  else if SameText(SymName, 'Utf8DecodeResult') or SameText(SymName, 'CharCount') or SameText(SymName, 'SliceChars') or
          SameText(SymName, 'EncodeCodepoint') or SameText(SymName, 'TruncateChars') or SameText(SymName, 'LossyToString') then
    Exit('std.utf8')
  else if SameText(SymName, 'Client') or SameText(SymName, 'Server') or SameText(SymName, 'NewClient') or
          SameText(SymName, 'NewServer') or SameText(SymName, 'HttpRequest') or SameText(SymName, 'HttpResponse') or
          SameText(SymName, 'AcceptRequest') or SameText(SymName, 'SendResponse') or SameText(SymName, 'StopServer') or
          SameText(SymName, 'HttpsOptions') or SameText(SymName, 'HttpsResponse') or SameText(SymName, 'DefaultHttpsOptions') or
          SameText(SymName, 'HttpsGet') or SameText(SymName, 'HttpsPost') or SameText(SymName, 'HttpsGetJson') or
          SameText(SymName, 'HttpsPostJson') or SameText(SymName, 'HttpsRequest') or SameText(SymName, 'GetResponseHeader') then
    Exit('std.http')
  else if SameText(SymName, 'JsonBuilder') or SameText(SymName, 'ParseJson') or SameText(SymName, 'JsonValue') then
    Exit('std.json')
  else if SameText(SymName, 'Socket') or SameText(SymName, 'SocketConnectClient') or SameText(SymName, 'SocketListenServer') or
          SameText(SymName, 'SocketAcceptClient') or SameText(SymName, 'SocketSendString') or SameText(SymName, 'SocketRecvString') or
          SameText(SymName, 'SocketPoll') or SameText(SymName, 'SocketPollReady') or SameText(SymName, 'SocketPollFds') or
          SameText(SymName, 'POLL_READ') or SameText(SymName, 'POLL_WRITE') then
    Exit('std.net')
  else if SameText(SymName, 'List') or SameText(SymName, 'Vec') or SameText(SymName, 'HashMap') then
    Exit('std.collections')
  else if SameText(SymName, 'Sin') or SameText(SymName, 'Cos') or SameText(SymName, 'Sqrt') or
          SameText(SymName, 'Pow') or SameText(SymName, 'Floor') or SameText(SymName, 'Ceil') then
    Exit('std.math')
  else if SameText(SymName, 'Regex') or SameText(SymName, 'RegexMatch') then
    Exit('std.regex')
  else if SameText(SymName, 'Sha256') or SameText(SymName, 'Sha256Str') or SameText(SymName, 'Sha512Str') or
          SameText(SymName, 'Md5') or SameText(SymName, 'HmacSha256') or SameText(SymName, 'RandomHex') or
          SameText(SymName, 'Pbkdf2Sha256') then
    Exit('std.crypto');
end;

function FindImportInsertLine(Lines: TStringList; out AlreadyHasImport: Boolean; const StdModName: string): Integer;
var
  I, LastImportLine, ModuleLine: Integer;
  T, ShortMod: string;
begin
  AlreadyHasImport := False;
  LastImportLine := 0;
  ModuleLine := 0;
  ShortMod := StdModName;
  if Pos('std.', LowerCase(ShortMod)) = 1 then
    ShortMod := Copy(ShortMod, 5, Length(ShortMod));

  for I := 0 to Lines.Count - 1 do
  begin
    T := LowerCase(Trim(Lines[I]));
    if (Pos('import ', T) = 1) then
    begin
      LastImportLine := I + 1;
      if (Pos(LowerCase(StdModName), T) > 0) or (Pos(LowerCase(ShortMod), T) > 0) then
        AlreadyHasImport := True;
    end
    else if (ModuleLine = 0) and (Pos('module ', T) = 1) then
      ModuleLine := I + 1;
  end;

  if LastImportLine > 0 then
    Result := LastImportLine + 1
  else if ModuleLine > 0 then
    Result := ModuleLine + 1
  else
    Result := 1;
end;

procedure FindLetDeclaration(Lines: TStringList; const VarName: string; BeforeLine: Integer;
                             out OutLine, OutLetCol, OutVarEndCol: Integer);
var
  I, Limit, LetPos, NamePos: Integer;
  L, LowerL: string;
begin
  OutLine := 0;
  OutLetCol := 0;
  OutVarEndCol := 0;
  if (VarName = '') or (Lines.Count = 0) then Exit;
  if (BeforeLine <= 0) or (BeforeLine > Lines.Count) then Limit := Lines.Count else Limit := BeforeLine;

  for I := Limit - 1 downto 0 do
  begin
    L := Lines[I];
    LowerL := LowerCase(L);
    LetPos := FindWordColumnOnLine(L, 'let');
    NamePos := FindWordColumnOnLine(L, VarName);
    if (NamePos > 0) and (LetPos > 0) and (LetPos < NamePos) then
    begin
      OutLine := I + 1;
      OutLetCol := LetPos;
      OutVarEndCol := LetPos + 3;
      Exit;
    end
    else if (NamePos > 0) and (Pos('let ', Trim(LowerL)) = 1) then
    begin
      OutLine := I + 1;
      OutLetCol := Pos('let', LowerL);
      OutVarEndCol := OutLetCol + 3;
      Exit;
    end;
  end;

  // Also detect multi-line `let\n  x: Int32 = 1;` block
  for I := Limit - 1 downto 0 do
  begin
    L := Lines[I];
    NamePos := FindWordColumnOnLine(L, VarName);
    if (NamePos > 0) and (Pos(':', Copy(L, NamePos, Length(L))) > 0) then
    begin
      // Scan upwards for `let` keyword line before `var`/`begin`
      LetPos := I - 1;
      while LetPos >= 0 do
      begin
        LowerL := LowerCase(Trim(Lines[LetPos]));
        if LowerL = 'let' then
        begin
          OutLine := LetPos + 1;
          OutLetCol := FindWordColumnOnLine(Lines[LetPos], 'let');
          OutVarEndCol := OutLetCol + 3;
          Exit;
        end
        else if (LowerL = 'var') or (LowerL = 'begin') or (Pos('procedure ', LowerL) = 1) or (Pos('function ', LowerL) = 1) then
          Break;
        Dec(LetPos);
      end;
    end;
  end;
end;

function BuildEnrichedDiagnostic(const ACode, ARawMessage, AFilePath, ASourceText: string;
                                 ALine, ACol: Integer;
                                 AMovedLine, AMovedCol: Integer;
                                 AModule: TASTModule; ASymbols: TSymbolTable): TDelSafeDiagnostic;
var
  Lines, Quotes, Cands: TStringList;
  CleanMsg, SymName, OwnerRec, Closest, StdMod, CloserText, LineText, DeclType: string;
  ExpectedT, ActualT: string;
  SCol, ECol, TokCol, TakeCol, LetLine, LetStartCol, LetEndCol, InsLine: Integer;
  MovedEndCol, I, ColonPos, SemiPos: Integer;
  AlreadyImported: Boolean;
begin
  CleanMsg := StripBracketPrefix(ARawMessage);
  Lines := TStringList.Create;
  Quotes := TStringList.Create;
  Cands := TStringList.Create;
  try
    LoadSourceLinesFromFileOrText(AFilePath, ASourceText, Lines);
    ALine := Max(1, ALine);
    ACol := Max(1, ACol);

    SCol := ACol;
    ECol := ACol + 1;
    InferTokenSpanOnLine(Lines, ALine, ACol, SCol, ECol);

    ExtractQuotedTokens(CleanMsg, Quotes);

    // If first quoted token appears on the error line near ACol, prefer tightening the span to it
    if (Quotes.Count > 0) and (ALine >= 1) and (ALine <= Lines.Count) and (Quotes[0] <> '') then
    begin
      TokCol := FindWordColumnOnLine(Lines[ALine - 1], Quotes[0], ACol);
      if (TokCol > 0) and (Abs(TokCol - ACol) <= 2) then
      begin
        SCol := TokCol;
        ECol := TokCol + Length(Quotes[0]);
      end;
    end;

    Result := TDelSafeDiagnostic.Create(dsError, ACode, CleanMsg, ARawMessage, AFilePath, ALine, SCol, ECol);
    Result.AddSpan(AFilePath, ALine, SCol, ALine, ECol, CleanMsg, True);

    // --- 73.2 Context-Aware Fix Suggestions ---

    // 1. Borrow Checker (`E0382`, `E0502`, `E0499`, `E0505`)
    if (ACode = 'E0382') or (ACode = 'E0502') or (ACode = 'E0499') or (ACode = 'E0505') then
    begin
      if (AMovedLine > 0) and (AMovedLine <= Lines.Count) then
      begin
        LineText := Lines[AMovedLine - 1];
        MovedEndCol := Max(2, AMovedCol + 4);
        if ACode = 'E0382' then
        begin
          TakeCol := FindWordColumnOnLine(LineText, 'take');
          if TakeCol > 0 then
          begin
            MovedEndCol := TakeCol + 4;
            Result.AddSpan(AFilePath, AMovedLine, TakeCol, AMovedLine, MovedEndCol,
                           'value moved here via "take"', False);
            Result.AddSingleEditSuggestion(
              'borrow instead of moving with "take"',
              daMachineApplicable,
              AFilePath, AMovedLine, TakeCol, AMovedLine, TakeCol + 4, 'borrow');
          end
          else
          begin
            InferTokenSpanOnLine(Lines, AMovedLine, Max(1, AMovedCol), TakeCol, MovedEndCol);
            Result.AddSpan(AFilePath, AMovedLine, TakeCol, AMovedLine, MovedEndCol,
                           'value moved here', False);
            if Quotes.Count >= 1 then
            begin
              SymName := Quotes[0];
              TokCol := FindWordColumnOnLine(LineText, SymName, Max(1, AMovedCol));
              if TokCol > 1 then
              begin
                OwnerRec := TrimRight(Copy(LineText, 1, TokCol - 1));
                if (OwnerRec <> '') and (OwnerRec[Length(OwnerRec)] in ['(', ',']) and
                   (Pos('borrow', LowerCase(OwnerRec)) = 0) then
                  Result.AddSingleEditSuggestion(
                    Format('Insert "borrow " to avoid moving "%s"', [SymName]),
                    daMaybeIncorrect,
                    AFilePath, AMovedLine, TokCol, AMovedLine, TokCol, 'borrow ');
              end;
            end;
          end;
          Result.AddNote('Variables passed with "take" transfer ownership and cannot be read or moved again.');
          Result.AddHelp('Pass as "borrow" to read without moving, or call ".Clone()" if you need an independent owned copy.');
        end
        else
        begin
          InferTokenSpanOnLine(Lines, AMovedLine, Max(1, AMovedCol), TakeCol, MovedEndCol);
          Result.AddSpan(AFilePath, AMovedLine, TakeCol, AMovedLine, MovedEndCol,
                         'active borrow starts here', False);
          Result.AddHelp('End the active "mut borrow" or "borrow" scope before re-borrowing or mutating, or borrow disjoint struct fields.');
        end;
      end
      else if ACode = 'E0382' then
      begin
        Result.AddHelp('Change "take" to "borrow" at the earlier call site, or clone the value with ".Clone()".');
      end
      else
      begin
        Result.AddHelp('DelSafe allows either multiple immutable "borrow"s OR a single exclusive "mut borrow" at a time.');
      end;
    end
    // 2. Undefined Identifier / Type / Field / Member (`E0425`, `E0412`, `E0609`, `E0599`)
    else if (ACode = 'E0425') or (ACode = 'E0412') or (ACode = 'E0609') or (ACode = 'E0599') then
    begin
      SymName := '';
      OwnerRec := '';
      if (ACode = 'E0609') and (Quotes.Count >= 3) then
      begin
        // e.g. record "Foo" has no field named "bar" OR Field "bar" does not exist on record "Foo"
        if Pos('no field named', CleanMsg) > 0 then
        begin
          OwnerRec := Quotes[1];
          SymName := Quotes[2];
        end
        else
        begin
          SymName := Quotes[0];
          OwnerRec := Quotes[1];
        end;
      end
      else if (ACode = 'E0599') and (Quotes.Count >= 2) then
      begin
        if Pos('does not belong to enum', CleanMsg) > 0 then
        begin
          SymName := Quotes[0];
          OwnerRec := Quotes[1];
        end
        else
        begin
          OwnerRec := Quotes[0];
          SymName := Quotes[1];
        end;
      end
      else if Quotes.Count >= 1 then
        SymName := Quotes[0];

      if SymName <> '' then
      begin
        // Tighten underline on SymName when present on target line
        if (ALine >= 1) and (ALine <= Lines.Count) then
        begin
          TokCol := FindWordColumnOnLine(Lines[ALine - 1], SymName, ACol);
          if TokCol > 0 then
          begin
            SCol := TokCol;
            ECol := TokCol + Length(SymName);
            Result.Col := SCol;
            Result.EndCol := ECol;
            if Length(Result.Spans) > 0 then
            begin
              Result.Spans[0].StartCol := SCol;
              Result.Spans[0].EndCol := ECol;
            end;
          end;
        end;

        CollectSymbolCandidates(AModule, ASymbols,
          (ACode = 'E0412') or (ACode = 'E0425'),
          (ACode <> 'E0412'),
          OwnerRec, Cands);

        Closest := FindClosestCandidate(SymName, Cands, 2);
        if Closest <> '' then
        begin
          Result.AddSingleEditSuggestion(
            Format('a similar name exists: "%s"', [Closest]),
            daMachineApplicable,
            AFilePath, ALine, SCol, ALine, ECol, Closest);
        end;

        StdMod := LookupStdlibModuleForSymbol(SymName);
        if StdMod <> '' then
        begin
          InsLine := FindImportInsertLine(Lines, AlreadyImported, StdMod);
          if not AlreadyImported then
          begin
            Result.AddSingleEditSuggestion(
              Format('import "%s" for "%s"', [StdMod, SymName]),
              daMachineApplicable,
              AFilePath, InsLine, 1, InsLine, 1, Format('import %s;' + LineEnding, [StdMod]));
          end;
        end;

        if (Closest = '') and (StdMod = '') then
          Result.AddHelp(Format('Ensure "%s" is declared in scope or imported from another module.', [SymName]));
      end;
    end
    // 3. Immutable Binding Mutation (`E0384`)
    else if ACode = 'E0384' then
    begin
      if Pos('ReadOnlySpan', CleanMsg) > 0 then
        Result.AddHelp('ReadOnlySpan<T> is an immutable read-only view; use a mutable Span<T> (via AsSpan / SpanFromArray) if element mutation is intended.')
      else
      begin
        SymName := '';
        if (Quotes.Count >= 2) and SameText(Quotes[0], 'let') then
          SymName := Quotes[Quotes.Count - 1]
        else if Quotes.Count >= 1 then
          SymName := Quotes[0];
        if SymName <> '' then
        begin
          FindLetDeclaration(Lines, SymName, ALine, LetLine, LetStartCol, LetEndCol);
          if LetLine > 0 then
          begin
            Result.AddSpan(AFilePath, LetLine, LetStartCol, LetLine, LetEndCol,
                           Format('"%s" was declared immutable with "let"', [SymName]), False);
            Result.AddSingleEditSuggestion(
              Format('consider making "%s" mutable with "var"', [SymName]),
              daMachineApplicable,
              AFilePath, LetLine, LetStartCol, LetLine, LetEndCol, 'var');
          end
          else
          begin
            // Check if SymName is an immutable `borrow` parameter that can become `mut borrow`
            LetLine := 0;
            for I := Min(Lines.Count, ALine - 1) downto Max(1, ALine - 80) do
            begin
              LineText := Lines[I - 1];
              TokCol := FindWordColumnOnLine(LineText, SymName);
              if TokCol > 1 then
              begin
                OwnerRec := TrimLeft(Copy(LineText, TokCol + Length(SymName), Length(LineText)));
                Closest := TrimRight(Copy(LineText, 1, TokCol - 1));
                if (Length(OwnerRec) > 0) and (OwnerRec[1] = ':') and
                   (Length(Closest) >= 6) and SameText(Copy(Closest, Length(Closest) - 5, 6), 'borrow') and
                   ((Length(Closest) = 6) or (not IsIdentChar(Closest[Length(Closest) - 6]))) and
                   (Pos('mut borrow', LowerCase(Copy(Closest, Max(1, Length(Closest) - 10), 11))) = 0) then
                begin
                  TakeCol := Length(Closest) - 5;
                  LetLine := I;
                  Result.AddSpan(AFilePath, LetLine, TakeCol, LetLine, TakeCol + 6,
                                 Format('"%s" is borrowed immutably here', [SymName]), False);
                  Result.AddSingleEditSuggestion(
                    Format('change "borrow %s" to "mut borrow %s"', [SymName, SymName]),
                    daMachineApplicable,
                    AFilePath, LetLine, TakeCol, LetLine, TakeCol + 6, 'mut borrow');
                  Break;
                end;
              end;
            end;
            if LetLine = 0 then
              Result.AddHelp(Format('Replace "let %s" with "var %s" (or "borrow" with "mut borrow") to allow mutation.', [SymName, SymName]));
          end;
        end;
      end;
    end
    // 4. Type Mismatch (`E0308`)
    else if ACode = 'E0308' then
    begin
      ExpectedT := ExtractQuotedAfter(CleanMsg, 'expects return type "');
      if ExpectedT = '' then ExpectedT := ExtractQuotedAfter(CleanMsg, 'expects type "');
      if ExpectedT = '' then ExpectedT := ExtractQuotedAfter(CleanMsg, 'expects "');
      if ExpectedT = '' then ExpectedT := ExtractQuotedAfter(CleanMsg, 'expected "');
      if ExpectedT = '' then ExpectedT := ExtractQuotedAfter(CleanMsg, 'to variable of type "');
      if ExpectedT = '' then ExpectedT := ExtractQuotedAfter(CleanMsg, 'declared as "');

      ActualT := ExtractQuotedAfter(CleanMsg, 'but got "');
      if ActualT = '' then ActualT := ExtractQuotedAfter(CleanMsg, 'got: "');
      if ActualT = '' then ActualT := ExtractQuotedAfter(CleanMsg, 'got "');
      if ActualT = '' then ActualT := ExtractQuotedAfter(CleanMsg, 'statement returned "');
      if ActualT = '' then ActualT := ExtractQuotedAfter(CleanMsg, 'body returned "');
      if ActualT = '' then ActualT := ExtractQuotedAfter(CleanMsg, 'Cannot assign "');
      if ActualT = '' then ActualT := ExtractQuotedAfter(CleanMsg, 'value has type "');
      if ActualT = '' then ActualT := ExtractQuotedAfter(CleanMsg, 'found: "');

      if (Pos('ReadOnlySpan', CleanMsg) > 0) and (Pos('Span<', CleanMsg) > 0) then
        Result.AddHelp('Span<T> implicitly converts to ReadOnlySpan<T>, but ReadOnlySpan<T> cannot convert back to mutable Span<T>.')
      else if (Pos('distinct', LowerCase(CleanMsg)) > 0) and ((ExpectedT <> '') or (Quotes.Count >= 1)) then
      begin
        if ExpectedT <> '' then
          Result.AddHelp(Format('Nominal "distinct" types do not implicitly coerce; convert explicitly with "as %s" or "%s(...)".', [ExpectedT, ExpectedT]))
        else
          Result.AddHelp(Format('Nominal "distinct" types do not implicitly coerce; convert explicitly with "as %s" or "%s(...)".', [Quotes[0], Quotes[0]]));
      end
      else if (Pos('CStr', CleanMsg) > 0) and (Pos('String', CleanMsg) > 0) then
      begin
        if (Pos('expected "String"', CleanMsg) > 0) or (Pos('expects "String"', CleanMsg) > 0) or
           (Pos('found: CStr', CleanMsg) > 0) or (Pos('got "CStr"', CleanMsg) > 0) then
        begin
          Result.AddHelp('Convert CStr to an owned String using "CStrToString(expr)".');
          if (ALine >= 1) and (ALine <= Lines.Count) and (ECol > SCol) then
          begin
            LineText := Copy(Lines[ALine - 1], SCol, ECol - SCol);
            if (LineText <> '') and (LineText[1] in ['a'..'z', 'A'..'Z', '_']) then
              Result.AddSingleEditSuggestion(
                Format('Convert "%s" using CStrToString(%s)', [LineText, LineText]),
                daMaybeIncorrect,
                AFilePath, ALine, SCol, ALine, ECol, Format('CStrToString(%s)', [LineText]));
          end;
        end
        else
        begin
          Result.AddHelp('Borrow a String as a C pointer using "StringAsCStr(borrow s)".');
          if (ALine >= 1) and (ALine <= Lines.Count) and (ECol > SCol) then
          begin
            LineText := Copy(Lines[ALine - 1], SCol, ECol - SCol);
            if (LineText <> '') and (LineText[1] in ['a'..'z', 'A'..'Z', '_']) then
              Result.AddSingleEditSuggestion(
                Format('Borrow "%s" as CStr using StringAsCStr(borrow %s)', [LineText, LineText]),
                daMaybeIncorrect,
                AFilePath, ALine, SCol, ALine, ECol, Format('StringAsCStr(borrow %s)', [LineText]));
          end;
        end;
      end
      else if (Pos('cdecl', LowerCase(CleanMsg)) > 0) or (Pos('extern c', LowerCase(CleanMsg)) > 0) then
        Result.AddHelp('Mark the callback routine with "extern c" (or "export extern c") so it matches the C-ABI signature.')
      else if (ExpectedT <> '') and (ActualT <> '') then
      begin
        if IsCastableScalarType(ExpectedT) and IsCastableScalarType(ActualT) then
          Result.AddHelp(Format('If a numeric/scalar conversion is intended, cast explicitly with "as %s".', [ExpectedT]))
        else if SameText(ActualT, 'String') and IsIntDiagType(ExpectedT) then
          Result.AddHelp(Format('Cannot implicitly convert "String" to "%s"; parse explicitly with "TryStrToInt(expr)" (or "StrToInt(expr)").', [ExpectedT]))
        else if SameText(ActualT, 'String') and IsFloatDiagType(ExpectedT) then
          Result.AddHelp(Format('Cannot implicitly convert "String" to "%s"; parse explicitly with "TryStrToFloat(expr)" (or "StrToFloat(expr)").', [ExpectedT]))
        else if SameText(ExpectedT, 'String') and IsCastableScalarType(ActualT) then
          Result.AddHelp(Format('Convert "%s" to "String" explicitly with "ToString(expr)" (or string interpolation $"...").', [ActualT]));
      end;
    end
    // 5. Unsafe Block Required (`E0312`)
    else if ACode = 'E0312' then
    begin
      Result.AddHelp('Wrap the low-level operation in an explicit "unsafe ... end unsafe;" block after auditing invariants.');
    end
    // 6. Non-Exhaustive Match (`E0004`)
    else if ACode = 'E0004' then
    begin
      Result.AddHelp('Handle every missing variant or add a wildcard fallback arm "case _: ...".');
    end
    // 6b. Pascal-only FFI on non-Pascal target (`E0701`)
    else if ACode = 'E0701' then
    begin
      Result.AddHelp('Guard Pascal-only declarations with "@cfg(target = "pascal")" or compile with "--target=pascal".');
    end
    // 6c. Thread-isolation violation across spawn (`E0965`)
    else if ACode = 'E0965' then
    begin
      Result.AddHelp('Pass Send-safe owned values, wrap shared state in Mutex / Atomic / Channel, or use an explicit "unsafe ... end unsafe;" block after auditing thread safety.');
    end
    // 6d. Ignored @must_use / Result / Task return value (`E0966`)
    else if ACode = 'E0966' then
    begin
      Result.AddHelp('Handle Result (`?`, `match`), await Task (`await ...`), bind to a variable, or explicitly discard with `_ := ...`.');
      Result.AddSingleEditSuggestion(
        'Explicitly discard the return value with "_ := ..."',
        daMaybeIncorrect,
        AFilePath, ALine, SCol, ALine, SCol, '_ := ');
    end
    // 6e. Definite initialization check (`E0381`)
    else if ACode = 'E0381' then
    begin
      SymName := '';
      if Quotes.Count >= 1 then SymName := Quotes[0];
      Result.AddHelp(Format('Assign "%s" on every control-flow path before reading it, or initialize at declaration with `:= Default(...)`.', [SymName]));
      if SymName <> '' then
      begin
        for I := Min(Lines.Count, ALine - 1) downto Max(1, ALine - 120) do
        begin
          LineText := Lines[I - 1];
          TokCol := FindWordColumnOnLine(LineText, SymName);
          if TokCol > 0 then
          begin
            // Skip function/procedure signatures and parameter lists
            if (Pos('function ', LowerCase(Copy(LineText, 1, TokCol))) > 0) or
               (Pos('procedure ', LowerCase(Copy(LineText, 1, TokCol))) > 0) then
              Continue;
            if (Pos('(', Copy(LineText, 1, TokCol)) > 0) and (Pos(')', Copy(LineText, TokCol, Length(LineText))) > 0) then
              Continue;
            ColonPos := Pos(':', Copy(LineText, TokCol + Length(SymName), Length(LineText)));
            SemiPos := Pos(';', Copy(LineText, TokCol + Length(SymName), Length(LineText)));
            if (ColonPos > 0) and (SemiPos > ColonPos) and (Pos(':=', LineText) = 0) and (Pos('=', LineText) = 0) then
            begin
              ColonPos := TokCol + Length(SymName) + ColonPos - 1;
              SemiPos := TokCol + Length(SymName) + SemiPos - 1;
              DeclType := Trim(Copy(LineText, ColonPos + 1, SemiPos - ColonPos - 1));
              if DeclType <> '' then
              begin
                Result.AddSingleEditSuggestion(
                  Format('Initialize "%s" with Default(%s)', [SymName, DeclType]),
                  daMachineApplicable,
                  AFilePath, I, SemiPos, I, SemiPos, Format(' := Default(%s)', [DeclType]));
                Break;
              end;
            end;
          end;
        end;
      end;
    end
    // 6f. Packed bitfield layout / width / addressability error (`E0967`)
    else if ACode = 'E0967' then
    begin
      if Pos('mark "', CleanMsg) > 0 then
      begin
        Result.AddHelp('Declare the record as `packed record` (or `@packed type ... = record`) so bitfields have exact byte/bit layout across FPC and C99.');
        if (ALine >= 1) and (ALine <= Lines.Count) then
        begin
          LineText := Lines[ALine - 1];
          TokCol := FindWordColumnOnLine(LineText, 'record');
          if TokCol > 0 then
            Result.AddSingleEditSuggestion(
              'Mark record as "packed record"',
              daMachineApplicable,
              AFilePath, ALine, TokCol, ALine, TokCol + Length('record'), 'packed record');
        end;
      end
      else if Pos('multiple of 8', CleanMsg) > 0 then
        Result.AddHelp('Add explicit reserved padding bitfields (e.g., `_reserved: UInt8 : <bits>;`) so total bit width is a multiple of 8.')
      else
        Result.AddHelp('Bitfields require `packed record` with unsigned integer (`UInt8`..`UInt64`) or `Bool : 1` fields and cannot have their address taken with `@`.');
    end
    // 6g. errdefer scope / control-flow violation (`E0968`)
    else if ACode = 'E0968' then
    begin
      Result.AddHelp('Keep `errdefer` cleanup statements self-contained: do not use `return`, `?`, or escaping `break`/`continue` inside `errdefer` or `defer`.');
    end
    // 6h. Lexer Errors (`E0000`)
    else if ACode = 'E0000' then
    begin
      if Pos('Operator "!=" is not supported', CleanMsg) > 0 then
      begin
        if (ALine >= 1) and (ALine <= Lines.Count) then
        begin
          LineText := Lines[ALine - 1];
          if (ACol >= 1) and (Copy(LineText, ACol, 2) = '!=') then
            TokCol := ACol
          else
            TokCol := Pos('!=', LineText);
          if TokCol > 0 then
            Result.AddSingleEditSuggestion(
              'Replace obsolete "!=" with "<>"',
              daMachineApplicable,
              AFilePath, ALine, TokCol, ALine, TokCol + 2, '<>');
        end;
      end
      else if Pos('Operator "&&" is not supported', CleanMsg) > 0 then
        Result.AddHelp('Use "and" for boolean logic or "&" for bitwise integer AND.')
      else if Pos('Operator "||" is not supported', CleanMsg) > 0 then
        Result.AddHelp('Use "or" for boolean logic or "|" for bitwise integer OR.');
    end
    // 7. Syntax Errors (`E0001`)
    else if ACode = 'E0001' then
    begin
      CloserText := '';
      if (Pos('Expected "end if;"', CleanMsg) > 0) or (Pos('Expected "if" after "end"', CleanMsg) > 0) then CloserText := 'end if;'
      else if (Pos('Expected "end while;"', CleanMsg) > 0) or (Pos('Expected "while" after "end"', CleanMsg) > 0) then CloserText := 'end while;'
      else if (Pos('Expected "end for;"', CleanMsg) > 0) or (Pos('Expected "for" after "end"', CleanMsg) > 0) then CloserText := 'end for;'
      else if (Pos('Expected "end match;"', CleanMsg) > 0) or (Pos('Expected "match" after "end"', CleanMsg) > 0) then CloserText := 'end match;'
      else if (Pos('Expected "end unsafe;"', CleanMsg) > 0) or (Pos('Expected "unsafe" after "end"', CleanMsg) > 0) then CloserText := 'end unsafe;'
      else if (Pos('Expected "end try;"', CleanMsg) > 0) or (Pos('Expected "try" after "end"', CleanMsg) > 0) then CloserText := 'end try;'
      else if (Pos('Expected "end record;"', CleanMsg) > 0) or (Pos('Expected "record" after "end"', CleanMsg) > 0) then CloserText := 'end record;'
      else if (Pos('Expected "end union;"', CleanMsg) > 0) or (Pos('Expected "union" after "end"', CleanMsg) > 0) then CloserText := 'end union;'
      else if (Pos('Expected "end enum;"', CleanMsg) > 0) or (Pos('Expected "enum" after "end"', CleanMsg) > 0) then CloserText := 'end enum;'
      else if (Pos('Expected "end trait;"', CleanMsg) > 0) or (Pos('Expected "trait" after "end"', CleanMsg) > 0) then CloserText := 'end trait;'
      else if (Pos('Expected "end impl;"', CleanMsg) > 0) or (Pos('Expected "impl" after "end"', CleanMsg) > 0) then CloserText := 'end impl;'
      else if (Pos('Expected "end asm;"', CleanMsg) > 0) or (Pos('Expected "asm" after "end"', CleanMsg) > 0) then CloserText := 'end asm;'
      else if (Pos('after "end"', CleanMsg) > 0) and (Quotes.Count > 0) and (Quotes[0] <> '') then
        CloserText := 'end ' + Quotes[0] + ';';

      if CloserText <> '' then
      begin
        // Look at current line or previous line for bare `end;`
        for I := ALine downto Max(1, ALine - 1) do
        begin
          if I <= Lines.Count then
          begin
            TokCol := FindWordColumnOnLine(Lines[I - 1], 'end');
            if (TokCol > 0) and (Pos('end;', LowerCase(Lines[I - 1])) > 0) then
            begin
              Result.AddSingleEditSuggestion(
                Format('DelSafe requires typed block closers; replace "end;" with "%s"', [CloserText]),
                daMachineApplicable,
                AFilePath, I, TokCol, I, Pos('end;', LowerCase(Lines[I - 1])) + 4, CloserText);
              Break;
            end;
          end;
        end;
        if Length(Result.Suggestions) = 0 then
          Result.AddHelp(Format('Close the block explicitly with "%s".', [CloserText]));
      end
      else if Pos('Keyword "pub" is no longer supported', CleanMsg) > 0 then
      begin
        if (ALine >= 1) and (ALine <= Lines.Count) then
        begin
          TokCol := FindWordColumnOnLine(Lines[ALine - 1], 'pub', Max(1, ACol - 2));
          if TokCol > 0 then
            Result.AddSingleEditSuggestion(
              'Replace obsolete "pub" with "public"',
              daMachineApplicable,
              AFilePath, ALine, TokCol, ALine, TokCol + 3, 'public');
        end;
      end
      else if Pos('Keyword "priv" is no longer supported', CleanMsg) > 0 then
      begin
        if (ALine >= 1) and (ALine <= Lines.Count) then
        begin
          TokCol := FindWordColumnOnLine(Lines[ALine - 1], 'priv', Max(1, ACol - 2));
          if TokCol > 0 then
            Result.AddSingleEditSuggestion(
              'Replace obsolete "priv" with "private"',
              daMachineApplicable,
              AFilePath, ALine, TokCol, ALine, TokCol + 4, 'private');
        end;
      end
      else if Pos('instead of "@derive(...)"', CleanMsg) > 0 then
      begin
        if (ALine >= 1) and (ALine <= Lines.Count) then
        begin
          LineText := Lines[ALine - 1];
          TokCol := Pos('@derive(', LowerCase(LineText));
          if TokCol > 0 then
          begin
            SemiPos := Pos(')', Copy(LineText, TokCol + 8, Length(LineText)));
            if SemiPos > 0 then
            begin
              DeclType := Copy(LineText, TokCol + 8, SemiPos - 1);
              Result.AddSingleEditSuggestion(
                Format('Replace "@derive(%s)" with "[derive(%s)]"', [DeclType, DeclType]),
                daMachineApplicable,
                AFilePath, ALine, TokCol, ALine, TokCol + 8 + SemiPos, Format('[derive(%s)]', [DeclType]));
            end;
          end;
        end;
      end
      else if Pos('"match ... with" is no longer supported', CleanMsg) > 0 then
      begin
        for I := ALine downto Max(1, ALine - 1) do
        begin
          if I <= Lines.Count then
          begin
            LineText := Lines[I - 1];
            if Pos('match', LowerCase(LineText)) > 0 then
            begin
              TokCol := FindWordColumnOnLine(LineText, 'with');
              if TokCol > 0 then
              begin
                Result.AddSingleEditSuggestion(
                  'Replace "match ... with" with "match ... do"',
                  daMachineApplicable,
                  AFilePath, I, TokCol, I, TokCol + 4, 'do');
                Break;
              end;
            end;
          end;
        end;
      end
      else if Pos('Match guard "when" is no longer supported', CleanMsg) > 0 then
      begin
        if (ALine >= 1) and (ALine <= Lines.Count) then
        begin
          TokCol := FindWordColumnOnLine(Lines[ALine - 1], 'when', Max(1, ACol - 2));
          if TokCol > 0 then
            Result.AddSingleEditSuggestion(
              'Replace obsolete match guard "when" with "if"',
              daMachineApplicable,
              AFilePath, ALine, TokCol, ALine, TokCol + 4, 'if');
        end;
      end
      else if Pos('Keyword "export cdecl" is no longer supported', CleanMsg) > 0 then
      begin
        if (ALine >= 1) and (ALine <= Lines.Count) then
        begin
          LineText := Lines[ALine - 1];
          TokCol := Pos('export cdecl', LowerCase(LineText));
          if TokCol > 0 then
            Result.AddSingleEditSuggestion(
              'Replace "export cdecl" with "export extern c"',
              daMachineApplicable,
              AFilePath, ALine, TokCol, ALine, TokCol + Length('export cdecl'), 'export extern c');
        end;
      end
      else if (Pos('Keyword "cdecl" is no longer supported', CleanMsg) > 0) and
              (Pos('Trailing "cdecl"', CleanMsg) = 0) then
      begin
        if (ALine >= 1) and (ALine <= Lines.Count) then
        begin
          TokCol := FindWordColumnOnLine(Lines[ALine - 1], 'cdecl', Max(1, ACol - 2));
          if TokCol > 0 then
            Result.AddSingleEditSuggestion(
              'Replace obsolete "cdecl" with "extern c"',
              daMachineApplicable,
              AFilePath, ALine, TokCol, ALine, TokCol + 5, 'extern c');
        end;
      end
      else if (Pos('Expected "return Type" instead of ": Type"', CleanMsg) > 0) or
              (Pos('Use "return <Type>" instead of ": <Type>"', CleanMsg) > 0) then
      begin
        if (ALine >= 1) and (ALine <= Lines.Count) then
        begin
          LineText := Lines[ALine - 1];
          TokCol := Pos(')', LineText);
          if TokCol > 0 then
          begin
            ColonPos := Pos(':', Copy(LineText, TokCol + 1, Length(LineText)));
            if ColonPos > 0 then
            begin
              ColonPos := TokCol + ColonPos;
              Result.AddSingleEditSuggestion(
                'Replace ": Type" with " return Type"',
                daMachineApplicable,
                AFilePath, ALine, ColonPos, ALine, ColonPos + 1, ' return');
            end;
          end;
        end;
      end
      else if Pos('return <Type>', CleanMsg) > 0 then
        Result.AddHelp('Functions declare their return type using "function Name(... ) return RetType is".')
      else if Pos('Expected ";"', CleanMsg) > 0 then
        Result.AddHelp('Add a terminating ";" at the end of the preceding declaration or statement.');
    end;
  finally
    Cands.Free;
    Quotes.Free;
    Lines.Free;
  end;
end;

{ Renderer }

function RenderEditDiffPreview(Lines: TStringList; const Edit: TDiagEdit; GutterWidth: Integer;
                               const CRed, CGreen, CBlue, CReset: string): string;
var
  OutSL: TStringList;
  OldLine, PatchedLine, AddedLine: string;
  GutterPad: string;
  NLPos: Integer;
begin
  OutSL := TStringList.Create;
  try
    GutterPad := StringOfChar(' ', GutterWidth);
    if (Edit.StartLine >= 1) and (Edit.StartLine <= Lines.Count) then
    begin
      OldLine := Lines[Edit.StartLine - 1];
      if (Edit.StartLine = Edit.EndLine) and (Edit.StartCol >= 1) and (Edit.EndCol >= Edit.StartCol) then
      begin
        if (Pos(#10, Edit.NewText) > 0) and (Edit.StartCol = 1) and (Edit.EndCol = 1) then
        begin
          AddedLine := StringReplace(Edit.NewText, #13#10, '', [rfReplaceAll]);
          AddedLine := StringReplace(AddedLine, #10, '', [rfReplaceAll]);
          OutSL.Add(Format('%s%s +%s %s%s%s',
            [CBlue, GutterPad, CReset, CGreen, AddedLine, CReset]));
        end
        else
        begin
          PatchedLine := Copy(OldLine, 1, Edit.StartCol - 1) + Edit.NewText + Copy(OldLine, Edit.EndCol, Length(OldLine));
          OutSL.Add(Format('%s%*d -%s %s%s%s',
            [CRed, GutterWidth, Edit.StartLine, CReset, CRed, OldLine, CReset]));
          OutSL.Add(Format('%s%*d +%s %s%s%s',
            [CGreen, GutterWidth, Edit.StartLine, CReset, CGreen, PatchedLine, CReset]));
        end;
      end
      else
      begin
        NLPos := Pos(#10, Edit.NewText);
        if NLPos > 0 then
          AddedLine := TrimRight(Copy(Edit.NewText, 1, NLPos - 1))
        else
          AddedLine := Edit.NewText;
        OutSL.Add(Format('%s%s +%s %s%s%s', [CBlue, GutterPad, CReset, CGreen, AddedLine, CReset]));
      end;
    end;
    Result := OutSL.Text;
  finally
    OutSL.Free;
  end;
end;

function RenderDiagnostic(Diag: TDelSafeDiagnostic; UseColor: Boolean; const SourceOverride: string): string;
var
  Lines: TStringList;
  OutSL: TStringList;
  CRed, CBlue, CCyan, CGreen, CBold, CReset: string;
  I, MaxLine, GutterWidth, SpanLen: Integer;
  SrcLine, Carets, GutterPad, PreviewStr: string;
  ShownLines: array of Integer;
  AlreadyShown: Boolean;
  J: Integer;

  procedure AddShownLine(L: Integer);
  var
    K: Integer;
  begin
    if L <= 0 then Exit;
    for K := 0 to High(ShownLines) do
      if ShownLines[K] = L then Exit;
    K := Length(ShownLines);
    SetLength(ShownLines, K + 1);
    ShownLines[K] := L;
  end;

  procedure EmitSpanLine(const Sp: TDiagSpan);
  var
    MarkerChar: Char;
    MarkerColor: string;
    J: Integer;
  begin
    if (Sp.StartLine < 1) or (Sp.StartLine > Lines.Count) then Exit;
    SrcLine := Lines[Sp.StartLine - 1];
    SpanLen := Max(1, Sp.EndCol - Sp.StartCol);
    if Sp.IsPrimary then
    begin
      MarkerChar := '^';
      MarkerColor := CRed;
    end
    else
    begin
      MarkerChar := '-';
      MarkerColor := CBlue;
    end;
    Carets := StringOfChar(' ', Max(0, Sp.StartCol - 1)) + StringOfChar(MarkerChar, SpanLen);

    AlreadyShown := False;
    for J := 0 to High(ShownLines) do
      if ShownLines[J] = Sp.StartLine then AlreadyShown := True;

    if not AlreadyShown then
    begin
      AddShownLine(Sp.StartLine);
      OutSL.Add(Format('%s%*d |%s %s', [CBlue, GutterWidth, Sp.StartLine, CReset, SrcLine]));
    end;

    if Sp.LabelText <> '' then
      OutSL.Add(Format('%s%s |%s %s%s %s%s', [CBlue, GutterPad, CReset, MarkerColor, Carets, Sp.LabelText, CReset]))
    else
      OutSL.Add(Format('%s%s |%s %s%s%s', [CBlue, GutterPad, CReset, MarkerColor, Carets, CReset]));
  end;

begin
  if not Assigned(Diag) then Exit('');
  if UseColor then
  begin
    CRed := ANSI_RED;
    CBlue := ANSI_BLUE;
    CCyan := ANSI_CYAN;
    CGreen := ANSI_GREEN;
    CBold := ANSI_BOLD;
    CReset := ANSI_RESET;
  end
  else
  begin
    CRed := ''; CBlue := ''; CCyan := ''; CGreen := ''; CBold := ''; CReset := '';
  end;

  Lines := TStringList.Create;
  OutSL := TStringList.Create;
  try
    LoadSourceLinesFromFileOrText(Diag.FilePath, SourceOverride, Lines);

    MaxLine := Max(1, Diag.Line);
    for I := 0 to High(Diag.Spans) do
      MaxLine := Max(MaxLine, Diag.Spans[I].EndLine);
    for I := 0 to High(Diag.Suggestions) do
      if Length(Diag.Suggestions[I].Edits) > 0 then
        MaxLine := Max(MaxLine, Diag.Suggestions[I].Edits[0].EndLine);

    GutterWidth := Max(2, Length(IntToStr(MaxLine)));
    GutterPad := StringOfChar(' ', GutterWidth);

    // Header: error[E0xxx]: <message>
    if Diag.Code <> '' then
      OutSL.Add(Format('%serror[%s]%s%s: %s%s',
        [CRed, Diag.Code, CReset, CBold, Diag.Message, CReset]))
    else
      OutSL.Add(Format('%serror%s%s: %s%s', [CRed, CReset, CBold, Diag.Message, CReset]));

    // Location: --> file:line:col
    if Diag.FilePath <> '' then
      OutSL.Add(Format('%s%s-->%s %s:%d:%d', [CBlue, GutterPad, CReset, Diag.FilePath, Diag.Line, Diag.Col]))
    else
      OutSL.Add(Format('%s%s-->%s <input>:%d:%d', [CBlue, GutterPad, CReset, Diag.Line, Diag.Col]));

    if Lines.Count > 0 then
    begin
      OutSL.Add(Format('%s%s |%s', [CBlue, GutterPad, CReset]));
      SetLength(ShownLines, 0);

      // Emit secondary spans first when they precede the primary span
      for I := 0 to High(Diag.Spans) do
        if (not Diag.Spans[I].IsPrimary) and (Diag.Spans[I].StartLine <= Diag.Line) then
        begin
          EmitSpanLine(Diag.Spans[I]);
          if Diag.Spans[I].StartLine < Diag.Line - 1 then
            OutSL.Add(Format('%s%s...%s', [CBlue, StringOfChar(' ', Max(0, GutterWidth - 1)), CReset]));
        end;

      // Primary spans
      for I := 0 to High(Diag.Spans) do
        if Diag.Spans[I].IsPrimary then
          EmitSpanLine(Diag.Spans[I]);

      // Secondary spans after primary
      for I := 0 to High(Diag.Spans) do
        if (not Diag.Spans[I].IsPrimary) and (Diag.Spans[I].StartLine > Diag.Line) then
          EmitSpanLine(Diag.Spans[I]);

      OutSL.Add(Format('%s%s |%s', [CBlue, GutterPad, CReset]));
    end;

    for I := 0 to Diag.Notes.Count - 1 do
      OutSL.Add(Format('%s%s =%s %snote:%s %s', [CBlue, GutterPad, CReset, CBold, CReset, Diag.Notes[I]]));

    for I := 0 to Diag.HelpLines.Count - 1 do
      OutSL.Add(Format('%s%s =%s %shelp:%s %s', [CBlue, GutterPad, CReset, CCyan, CReset, Diag.HelpLines[I]]));

    for I := 0 to High(Diag.Suggestions) do
    begin
      OutSL.Add(Format('%s%s =%s %shelp:%s %s', [CBlue, GutterPad, CReset, CCyan, CReset, Diag.Suggestions[I].Title]));
      if (Lines.Count > 0) and (Length(Diag.Suggestions[I].Edits) > 0) then
      begin
        PreviewStr := TrimRight(RenderEditDiffPreview(Lines, Diag.Suggestions[I].Edits[0], GutterWidth, CRed, CGreen, CBlue, CReset));
        if PreviewStr <> '' then
          OutSL.Add(PreviewStr);
      end;
    end;

    if HasErrorExplanation(Diag.Code) then
      OutSL.Add(Format('For more information about this error, try `delsafec --explain %s`.', [Diag.Code]));

    Result := OutSL.Text;
  finally
    OutSL.Free;
    Lines.Free;
  end;
end;

function RenderDiagnosticsBag(Bag: TDiagnosticsBag; UseColor: Boolean; const SourceOverride: string): string;
var
  I, ErrCnt: Integer;
  OutStr: string;
begin
  Result := '';
  if not Assigned(Bag) then Exit;
  OutStr := '';
  for I := 0 to Bag.Count - 1 do
  begin
    OutStr := OutStr + RenderDiagnostic(Bag[I], UseColor, SourceOverride);
    if I < Bag.Count - 1 then
      OutStr := OutStr + LineEnding;
  end;
  ErrCnt := Bag.ErrorCount;
  if ErrCnt > 1 then
    OutStr := OutStr + LineEnding + Format('error: aborting due to %d previous errors', [ErrCnt]) + LineEnding;
  Result := OutStr;
end;

{ Auto-fix engine }

function CompareEditsDesc(const A, B: TDiagEdit): Integer;
begin
  if A.StartLine <> B.StartLine then
    Exit(B.StartLine - A.StartLine); // Higher line first
  Result := B.StartCol - A.StartCol;  // Higher col first
end;

function EditsOverlap(const Newer, Earlier: TDiagEdit): Boolean;
begin
  // Remember Newer is strictly >= Earlier in descending order
  if (Newer.EndLine < Earlier.StartLine) or (Earlier.EndLine < Newer.StartLine) then
    Exit(False);
  if (Newer.StartLine = Earlier.EndLine) and (Newer.StartCol >= Earlier.EndCol) then
    Exit(False);
  if (Earlier.StartLine = Newer.EndLine) and (Earlier.StartCol >= Newer.EndCol) then
    Exit(False);
  Result := True;
end;

function ApplyDiagnosticFixes(Bag: TDiagnosticsBag; DryRun: Boolean;
                              out AppliedCount: Integer; out Summary: string): Boolean;
var
  Files: TStringList;
  FileIdx, I, J, K, EdIdx: Integer;
  Diag: TDelSafeDiagnostic;
  Sug: TDiagSuggestion;
  Ed, Tmp: TDiagEdit;
  FileEdits: array of TDiagEdit;
  Lines, OutSummary: TStringList;
  TargetFile, LineText, Patched, LeftPart, RightPart: string;
  LastApplied: TDiagEdit;
  HasLast, SkippedOverlap: Boolean;
begin
  AppliedCount := 0;
  Summary := '';
  Result := False;
  if not Assigned(Bag) then Exit;

  Files := TStringList.Create;
  OutSummary := TStringList.Create;
  try
    for I := 0 to Bag.Count - 1 do
    begin
      Diag := Bag[I];
      for J := 0 to High(Diag.Suggestions) do
      begin
        Sug := Diag.Suggestions[J];
        if Sug.Applicability <> daMachineApplicable then Continue;
        for K := 0 to High(Sug.Edits) do
        begin
          TargetFile := Sug.Edits[K].FilePath;
          if (TargetFile <> '') and FileExists(TargetFile) and (Files.IndexOf(TargetFile) < 0) then
            Files.Add(TargetFile);
        end;
      end;
    end;

    for FileIdx := 0 to Files.Count - 1 do
    begin
      TargetFile := Files[FileIdx];
      SetLength(FileEdits, 0);

      for I := 0 to Bag.Count - 1 do
      begin
        Diag := Bag[I];
        for J := 0 to High(Diag.Suggestions) do
        begin
          Sug := Diag.Suggestions[J];
          if Sug.Applicability <> daMachineApplicable then Continue;
          for K := 0 to High(Sug.Edits) do
          begin
            Ed := Sug.Edits[K];
            if SameText(Ed.FilePath, TargetFile) then
            begin
              EdIdx := Length(FileEdits);
              SetLength(FileEdits, EdIdx + 1);
              FileEdits[EdIdx] := Ed;
            end;
          end;
        end;
      end;

      // Sort descending so earlier lines keep exact coordinates after edits below
      for I := 0 to High(FileEdits) - 1 do
        for J := I + 1 to High(FileEdits) do
          if CompareEditsDesc(FileEdits[I], FileEdits[J]) > 0 then
          begin
            Tmp := FileEdits[I];
            FileEdits[I] := FileEdits[J];
            FileEdits[J] := Tmp;
          end;

      Lines := TStringList.Create;
      try
        Lines.LoadFromFile(TargetFile);
        HasLast := False;
        LastApplied := Default(TDiagEdit);
        for I := 0 to High(FileEdits) do
        begin
          Ed := FileEdits[I];
          SkippedOverlap := False;
          if HasLast and EditsOverlap(LastApplied, Ed) then
            SkippedOverlap := True;
          if SkippedOverlap then Continue;
          if (Ed.StartLine < 1) or (Ed.StartLine > Lines.Count) or (Ed.StartLine <> Ed.EndLine) then Continue;

          LineText := Lines[Ed.StartLine - 1];
          if (Ed.StartCol = 1) and (Ed.EndCol = 1) and (Pos(#10, Ed.NewText) > 0) then
          begin
            Patched := StringReplace(Ed.NewText, #13#10, '', [rfReplaceAll]);
            Patched := StringReplace(Patched, #10, '', [rfReplaceAll]);
            Lines.Insert(Ed.StartLine - 1, Patched);
            OutSummary.Add(Format('  [+] %s:%d: insert "%s"', [TargetFile, Ed.StartLine, Patched]));
          end
          else
          begin
            LeftPart := Copy(LineText, 1, Ed.StartCol - 1);
            RightPart := Copy(LineText, Ed.EndCol, Length(LineText));
            Patched := LeftPart + Ed.NewText + RightPart;
            Lines[Ed.StartLine - 1] := Patched;
            OutSummary.Add(Format('  [~] %s:%d:%d: "%s" -> "%s"',
              [TargetFile, Ed.StartLine, Ed.StartCol,
               Copy(LineText, Ed.StartCol, Ed.EndCol - Ed.StartCol), Ed.NewText]));
          end;

          LastApplied := Ed;
          HasLast := True;
          Inc(AppliedCount);
        end;

        if (AppliedCount > 0) and (not DryRun) then
          Lines.SaveToFile(TargetFile);
      finally
        Lines.Free;
      end;
    end;

    Summary := OutSummary.Text;
    Result := AppliedCount > 0;
  finally
    OutSummary.Free;
    Files.Free;
  end;
end;

{ Built-in Error Explanations (`delsafec --explain`) }

function GetErrorExplanation(const ACode: string): string;
var
  C: string;
begin
  C := UpperCase(Trim(ACode));
  if C = 'E0000' then
    Result :=
      'E0000: Lexical Error (Invalid Character or Unterminated Literal)' + LineEnding + LineEnding +
      'The lexer encountered an unrecognized character, malformed number literal, or unterminated string/comment.' + LineEnding + LineEnding +
      'Failing example:' + LineEnding +
      '  var s: String := "unterminated;' + LineEnding + LineEnding +
      'Fixed example:' + LineEnding +
      '  var s: String := "terminated";'
  else if C = 'E0001' then
    Result :=
      'E0001: Syntax / Parser Error' + LineEnding + LineEnding +
      'DelSafe uses explicit typed block closers (Ada/Pascal style): end if;, end while;, end for;, end match;, end Name;.' + LineEnding + LineEnding +
      'Failing example:' + LineEnding +
      '  if ok then' + LineEnding +
      '      PrintLn("ok");' + LineEnding +
      '  end;' + LineEnding + LineEnding +
      'Fixed example:' + LineEnding +
      '  if ok then' + LineEnding +
      '      PrintLn("ok");' + LineEnding +
      '  end if;'
  else if C = 'E0004' then
    Result :=
      'E0004: Non-Exhaustive "match" Pattern' + LineEnding + LineEnding +
      'Every possible enum variant or value must be covered by a match arm.' + LineEnding + LineEnding +
      'Fixed example:' + LineEnding +
      '  match color do' + LineEnding +
      '      case Color.Red: PrintLn("red");' + LineEnding +
      '      case _: PrintLn("other");' + LineEnding +
      '  end match;'
  else if C = 'E0005' then
    Result :=
      'E0005: Module Name Mismatch' + LineEnding + LineEnding +
      'The name in `module Foo;` must match the filename `Foo.dels` (case-insensitive).'
  else if (C = 'E0046') or (C = 'E0053') or (C = 'E0277') then
    Result :=
      C + ': Trait Implementation Contract Violation' + LineEnding + LineEnding +
      'Ensure all methods declared in the trait are implemented in `impl Trait for Type` with exact parameter, ownership, and return types.'
  else if (C = 'E0061') or (C = 'E0107') then
    Result :=
      C + ': Wrong Number of Arguments or Generic Parameters' + LineEnding + LineEnding +
      'The call or type instantiation provided fewer or more arguments than declared.'
  else if C = 'E0133' then
    Result :=
      'E0133: Compile-Time Contract or Subrange Invariant Violation' + LineEnding + LineEnding +
      'Preconditions/postconditions (`require`/`ensure`) must evaluate to Bool, and statically provable constant/interval/subrange or division-by-zero violations fail at compile time.' + LineEnding + LineEnding +
      'Common causes:' + LineEnding +
      '  - Calling a function with values or narrowed intervals that violate its `contract require` clause' + LineEnding +
      '  - Returning a constant or narrowed interval expression that violates `contract ensure`' + LineEnding +
      '  - Assigning or passing a value/interval outside a declared subrange type (`0..100`), or dividing/modding by zero' + LineEnding + LineEnding +
      'Fixed example:' + LineEnding +
      '  function ClampPercent(v: Int32) return Int32 is' + LineEnding +
      '  contract require (v >= 0) and (v <= 100); ensure result >= 0;' + LineEnding +
      '  begin return v; end ClampPercent;'
  else if C = 'E0282' then
    Result :=
      'E0282: Type Annotation Needed' + LineEnding + LineEnding +
      'The compiler could not infer the concrete type from context (e.g., empty collection or `None`/`Err`). Add an explicit `: Type`.'
  else if C = 'E0301' then
    Result :=
      'E0301: Unreachable Code or Invalid Flow Control' + LineEnding + LineEnding +
      'Statements such as `break` or `continue` may only appear inside a loop body.'
  else if C = 'E0308' then
    Result :=
      'E0308: Type Mismatch' + LineEnding + LineEnding +
      'The expression type does not match the expected target/return/parameter type. DelSafe requires explicit casts (`x as Int64`), explicit `distinct` conversions (`UserId(x)` or `x as UserId`), and explicit CStr conversions (`CStrToString`, `StringAsCStr`).' + LineEnding + LineEnding +
      'Failing example:' + LineEnding +
      '  var s: String := c_ptr; // CStr' + LineEnding + LineEnding +
      'Fixed example:' + LineEnding +
      '  var s: String := CStrToString(c_ptr);'
  else if (C = 'E0309') or (C = 'E0310') then
    Result :=
      C + ': Lifetime or Returned Borrow Violation' + LineEnding + LineEnding +
      'A borrowed reference, pointer (`@localVar`), `Span<T>` (including one stored inside a record/tuple), or `CStr` derived from a local stack variable cannot escape its scope or be read after its backing container is mutated/reallocated (`Push`/`Pop`/`SetLength`/`Clear`).' + LineEnding + LineEnding +
      'Failing example:' + LineEnding +
      '  function BadSpan() return Span<Int32> is' + LineEnding +
      '  var buf: array[4] of Int32;' + LineEnding +
      '  begin return SpanFromArray(buf); end BadSpan; // E0310!' + LineEnding + LineEnding +
      'Fixed example:' + LineEnding +
      '  function SliceParam(borrow buf: array[4] of Int32) return Span<Int32> is' + LineEnding +
      '  begin return SpanFromArray(buf); end SliceParam;'
  else if C = 'E0312' then
    Result :=
      'E0312: Operation Requires "unsafe" Block' + LineEnding + LineEnding +
      'Raw pointer dereference (`^`), address-from-int (`PtrFromAddr`), MMIO (`VolatileRead`/`VolatileWrite`), freestanding atomics, and reading union fields require `unsafe ... end unsafe;`.' + LineEnding + LineEnding +
      'Fixed example:' + LineEnding +
      '  unsafe' + LineEnding +
      '      x := VolatileRead<UInt32>(ptr);' + LineEnding +
      '  end unsafe;'
  else if C = 'E0369' then
    Result :=
      'E0369: Invalid Binary Operator for Operand Types' + LineEnding + LineEnding +
      'Check that both operands support the operator (numeric, String concatenation, or Bool logic). Note that `distinct` nominal types do not expose base arithmetic (`+`, `-`, `*`) directly unless converted explicitly.'
  else if C = 'E0381' then
    Result :=
      'E0381: Use of Possibly-Uninitialized Variable (Definite Initialization)' + LineEnding + LineEnding +
      'Local scalar, record, pointer, array, Option, Result, or Task variables without an initializer must be assigned on every reachable path before they are read.' + LineEnding + LineEnding +
      'Failing example:' + LineEnding +
      '  var total: Int32;' + LineEnding +
      '  if flag then total := 10; end if;' + LineEnding +
      '  PrintLn("%d", total); // E0381!' + LineEnding + LineEnding +
      'Fixed example:' + LineEnding +
      '  var total: Int32 := Default(Int32);' + LineEnding +
      '  if flag then total := 10; end if;' + LineEnding +
      '  PrintLn("%d", total);' + LineEnding + LineEnding +
      'Note: For large unmanaged/DMA/page buffers overwritten in a loop, opt in explicitly with `@uninit var pageBuf: array[4096] of UInt8;`.'
  else if C = 'E0382' then
    Result :=
      'E0382: Use of Moved Value (Ownership Transferred via "take")' + LineEnding + LineEnding +
      'Non-Copy values passed with `take` transfer ownership to the callee and become invalid afterwards.' + LineEnding + LineEnding +
      'Failing example:' + LineEnding +
      '  Consume(take buf);' + LineEnding +
      '  PrintLn(borrow buf); // E0382!' + LineEnding + LineEnding +
      'Fixed example:' + LineEnding +
      '  Inspect(borrow buf);' + LineEnding +
      '  PrintLn(borrow buf);'
  else if C = 'E0384' then
    Result :=
      'E0384: Cannot Mutate Immutable Binding (`let`) or `ReadOnlySpan<T>`' + LineEnding + LineEnding +
      'Bindings declared with `let` and elements viewed through `ReadOnlySpan<T>` or `CStr` cannot be mutated. Use `var` or a mutable `Span<T>` if mutation is intended.' + LineEnding + LineEnding +
      'Failing example:' + LineEnding +
      '  let count: Int32 = 1;' + LineEnding +
      '  count := 2; // E0384!' + LineEnding + LineEnding +
      'Fixed example:' + LineEnding +
      '  var count: Int32 = 1;' + LineEnding +
      '  count := 2;'
  else if C = 'E0412' then
    Result :=
      'E0412: Cannot Find Type in Scope' + LineEnding + LineEnding +
      'The named record, enum, trait, or type alias is not declared in this module or any imported module. Check spelling or add `import <Module>;`.'
  else if C = 'E0425' then
    Result :=
      'E0425: Cannot Find Identifier / Symbol in Scope' + LineEnding + LineEnding +
      'The variable, constant, or routine name is undeclared in the current scope. Check for typos or missing module imports.'
  else if C = 'E0428' then
    Result :=
      'E0428: Case-Insensitive Identifier Collision (Free Pascal Parity)' + LineEnding + LineEnding +
      'DelSafe targets Free Pascal (which is case-insensitive) as well as C99. Two identifiers in the same scope, ' +
      'record, or program block that differ only by letter case (for example, type `Acc` and variable `acc`) collide in Free Pascal.' + LineEnding + LineEnding +
      'Failing example:' + LineEnding +
      '  type Acc = record total: Int32; end record;' + LineEnding +
      '  program Main; var acc: Acc; // E0428!' + LineEnding + LineEnding +
      'Fixed example:' + LineEnding +
      '  type Accum = record total: Int32; end record;' + LineEnding +
      '  program Main; var acc: Accum;'
  else if (C = 'E0499') or (C = 'E0502') or (C = 'E0505') then
    Result :=
      C + ': Conflicting Borrow (Aliasing + Mutability Violation)' + LineEnding + LineEnding +
      'A variable may have EITHER any number of immutable `borrow`s OR one exclusive `mut borrow` at a time, and cannot be moved while borrowed.' + LineEnding + LineEnding +
      'Fixed pattern: Finish using the borrow before starting a `mut borrow` or moving with `take`, or borrow disjoint record fields.'
  else if C = 'E0572' then
    Result :=
      'E0572: Return Statement Outside Function or Procedure'
  else if (C = 'E0599') or (C = 'E0603') or (C = 'E0609') or (C = 'E0618') then
    Result :=
      C + ': Member, Method, Variant, Visibility, or Call Error' + LineEnding + LineEnding +
      'The referenced method/field/enum variant does not exist on the target type, is `private`, or the callee is not callable.'
  else if C = 'E0701' then
    Result :=
      'E0701: Pascal-Only FFI Used on Non-Pascal Target' + LineEnding + LineEnding +
      '`import pascal`, `extern pascal`, and `extern pascal class` directly depend on the Free Pascal / Lazarus ABI and RTL, ' +
      'so they cannot be compiled with `--target=c` or `--target=wasm` unless guarded with `@cfg(target = "pascal")`.' + LineEnding +
      LineEnding +
      'Fix: Guard the declaration with `@cfg(target = "pascal")` or compile using `--target=pascal`.'
  else if (C = 'E0950') or (C = 'E0951') then
    Result :=
      C + ': Freestanding / Bare-Metal Constraint Violation' + LineEnding + LineEnding +
      'Managed heap types (`String`, dynamic `array of T`, `map[...]`, `Box<T>`, closures) and OS libraries are forbidden under `--freestanding`. Use `CStr`, fixed arrays `array[N] of T`, and `Span<T>`.'
  else if C = 'E0960' then
    Result :=
      'E0960: Non-C-ABI Type Across C FFI Boundary' + LineEnding + LineEnding +
      'Compiler-internal managed/runtime types (`map[...]`, capturing closures `fn(...)`, `Task<T>`, `Channel<T>`, `Box<T>`, and dynamic `array of T`) do not have a stable C ABI layout and cannot appear in `export extern c`, `export stdcall`, or `extern c` signatures.' + LineEnding +
      LineEnding +
      'Fix: Pass C-ABI primitives, `@repr(C)`/`packed` records, `union`, `CStr`, pointers `^T`, `Span<T>`, or `extern c` function pointers (`cfn`).'
  else if C = 'E0965' then
    Result :=
      'E0965: Non-Send / Unsynchronized Type Crossing spawn Thread Boundary' + LineEnding + LineEnding +
      'Values sent into `spawn ...` run concurrently on another OS thread. Raw pointers (`^T`, `Pointer`, `CStr`), non-owning `Span<T>` views, capturing closures, and unsynchronized `mut borrow`/`out` references can cause data races or dangling memory.' + LineEnding + LineEnding +
      'Failing example:' + LineEnding +
      '  t := spawn WorkerMut(mut borrow counter); // unsynchronized E0965!' + LineEnding + LineEnding +
      'Fixed examples:' + LineEnding +
      '  t := spawn WorkerMut(mtx, mut borrow counter); // protected by Mutex' + LineEnding +
      '  t := spawn WorkerVal(counter);                 // pass by value'
  else if C = 'E0966' then
    Result :=
      'E0966: Unused @must_use, Result<T, E>, or Task<T> Return Value' + LineEnding + LineEnding +
      'Values returned as `Result<T, E>`, `Task<T>`, or types/functions annotated with `@must_use` must not be silently dropped.' + LineEnding + LineEnding +
      'Failing example:' + LineEnding +
      '  TryConnect(); // E0966 if TryConnect returns Result or is @must_use' + LineEnding + LineEnding +
      'Fixed examples:' + LineEnding +
      '  let res := TryConnect();' + LineEnding +
      '  _ := TryConnect(); // explicit intentional discard'
  else if C = 'E0967' then
    Result :=
      'E0967: Packed Bitfield Layout, Width, or Addressability Error' + LineEnding + LineEnding +
      'Typed bitfields (`field: Type : Width;`) are allowed only inside `packed record` (not regular `record` or `union`), ' +
      'must use `Bool` (`: 1`) or unsigned fixed-width integers (`UInt8`, `UInt16`, `UInt32`, `UInt64`), ' +
      'cannot exceed base type width, and the total bit width of the record must be a multiple of 8 bits so Free Pascal and C99 match bit-for-bit.' + LineEnding + LineEnding +
      'Failing example:' + LineEnding +
      '  type Flags = record' + LineEnding +
      '      ready: Bool : 1;' + LineEnding +
      '      mode: UInt8 : 3;' + LineEnding +
      '  end record; // E0967: not packed and total bits = 4 (not multiple of 8)' + LineEnding + LineEnding +
      'Fixed example:' + LineEnding +
      '  type Flags = packed record' + LineEnding +
      '      ready: Bool : 1;' + LineEnding +
      '      mode: UInt8 : 3;' + LineEnding +
      '      _resv: UInt8 : 4;' + LineEnding +
      '  end record;'
  else if C = 'E0968' then
    Result :=
      'E0968: Invalid Control Flow in `errdefer` / `defer` Cleanup Statement' + LineEnding + LineEnding +
      '`errdefer` runs cleanup only when a routine exits with an error (`Err(...)`, `None`, `?`, or `raise`), whereas `defer` runs on every exit. ' +
      'Cleanup statements cannot transfer control outward via `return`, `?`, or unenclosed `break`/`continue`, ' +
      'and in `--freestanding` mode `errdefer` requires a routine returning `Result<T, E>` or `Option<T>`.' + LineEnding + LineEnding +
      'Failing example:' + LineEnding +
      '  errdefer return Err("aborted"); // E0968!' + LineEnding + LineEnding +
      'Fixed example:' + LineEnding +
      '  errdefer FreeBuffer(buf);'
  else
    Result := '';
end;

function HasErrorExplanation(const ACode: string): Boolean;
begin
  Result := GetErrorExplanation(ACode) <> '';
end;

function ListSupportedErrorCodes: string;
begin
  Result :=
    'Supported error codes for `delsafec --explain <CODE>`:' + LineEnding +
    '  E0000  Lexical error / unterminated string' + LineEnding +
    '  E0001  Syntax error (missing semicolon or typed closer)' + LineEnding +
    '  E0004  Non-exhaustive pattern match' + LineEnding +
    '  E0005  Module name mismatch with filename' + LineEnding +
    '  E0046  Missing trait method in impl' + LineEnding +
    '  E0053  Trait / interface method signature mismatch' + LineEnding +
    '  E0061  Wrong number of function arguments' + LineEnding +
    '  E0107  Wrong number of generic type arguments' + LineEnding +
    '  E0133  Contract or static subrange violation' + LineEnding +
    '  E0277  Trait bound not satisfied' + LineEnding +
    '  E0282  Type annotation needed' + LineEnding +
    '  E0301  Invalid control flow (break/continue outside loop)' + LineEnding +
    '  E0308  Type mismatch / CStr <-> String / cast needed' + LineEnding +
    '  E0309  Lifetime parameter mismatch' + LineEnding +
    '  E0310  Borrowed reference escapes lifetime' + LineEnding +
    '  E0312  Operation requires "unsafe ... end unsafe;"' + LineEnding +
    '  E0369  Binary operator unsupported for types' + LineEnding +
    '  E0381  Use of possibly-uninitialized variable' + LineEnding +
    '  E0382  Use of moved value ("take")' + LineEnding +
    '  E0384  Cannot mutate immutable "let" binding' + LineEnding +
    '  E0412  Undefined type in scope' + LineEnding +
    '  E0425  Undefined identifier in scope' + LineEnding +
    '  E0428  Case-insensitive identifier collision (Free Pascal parity)' + LineEnding +
    '  E0499  Cannot borrow mutably more than once' + LineEnding +
    '  E0502  Cannot borrow mutably while immutably borrowed' + LineEnding +
    '  E0505  Cannot move out of borrowed value' + LineEnding +
    '  E0572  Return statement outside routine' + LineEnding +
    '  E0599  No method or enum variant on type' + LineEnding +
    '  E0603  Private symbol inaccessible across modules' + LineEnding +
    '  E0609  No field on record type' + LineEnding +
    '  E0618  Expected function, found non-callable value' + LineEnding +
    '  E0701  Pascal-only FFI unavailable on C/WASM targets' + LineEnding +
    '  E0950  Managed heap/OS feature forbidden in --freestanding' + LineEnding +
    '  E0951  Unsupported inline assembly in --freestanding' + LineEnding +
    '  E0960  Non-C-ABI type crossing export extern c / extern c boundary' + LineEnding +
    '  E0965  Non-Send or unsynchronized capture crossing spawn thread boundary' + LineEnding +
    '  E0966  Unused @must_use, Result<T, E>, or Task<T> return value' + LineEnding +
    '  E0967  Packed bitfield layout, width, or addressability error' + LineEnding +
    '  E0968  Invalid control flow or scope in errdefer / defer';
end;

end.
