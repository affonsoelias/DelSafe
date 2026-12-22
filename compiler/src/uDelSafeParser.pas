unit uDelSafeParser;

{$mode objfpc}{$H+}

// =============================================================================
// uDelSafeParser — Recursive-Descent Grammar Parser
// -----------------------------------------------------------------------------
// Purpose:        Parses tokens into a TASTModule tree, enforcing typed block
//                 closers (`end if;`, `end record;`), bitfields, and `with (...)`.
// Inputs/Outputs: TDelSafeLexer tokens -> validated TASTModule AST.
// Used by:        delsafec.lpr, uDelSafeLinter, uDelSafeDoc, uDelSafeLSP
// Docs:           docs/compiler-guide/02_FRONTEND_LEXER_AST.md
//
// Section Map:
//   - Attributes & Helpers    : TParsedAttributes, Expect / Match / SaveState
//   - Type & Record Parsing   : ParseTypeRef, ParseRecordDecl, ParseEnumDecl
//   - Top-Level Declarations  : ParseImport, ParseFunction, ParseModule
//   - Statements              : ParseStatement, ParseIf/While/For/Match/Defer
//   - Expressions & Strings   : ParseExpr, ParsePrimaryExpr, ParseInterpolatedString
// =============================================================================

interface

uses
  SysUtils, Classes,
  uDelSafeTokens,
  uDelSafeLexer,
  uDelSafeAST,
  uDelSafeDerives;

type
  TParsedAttributes = record
    Derives: TStringList;
    LintAllows: TStringList;
    CfgCondition: string;
    InlineMode: string;
    IsCold: Boolean;
    IsNoReturn: Boolean;
    IsNaked: Boolean;
    IsPacked: Boolean;
    IsReprC: Boolean;
    IsMustUse: Boolean;
    MustUseReason: string;
    AlignBytes: Integer;
    SectionName: string;
    IsUninit: Boolean;
    LinkName: string;
    HasVis: Boolean;
    IsPublic: Boolean;
  end;

procedure InitAttributes(out Attrs: TParsedAttributes);
procedure ClearAttributes(var Attrs: TParsedAttributes);
procedure FreeAttributes(var Attrs: TParsedAttributes);
procedure CopyAttributes(const Src: TParsedAttributes; var Dst: TParsedAttributes);

type
  TParserState = record
    LexState: TLexerState;
    CurTok: TToken;
    PeekTok: TToken;
  end;

  EDelSafeParserError = class(Exception)
  public
    Line: Integer;
    Col: Integer;
    constructor Create(const Msg: string; ALine, ACol: Integer);
  end;

  TDelSafeParser = class
  private
    FLexer: TDelSafeLexer;
    FCurTok: TToken;
    FPeekTok: TToken;
    FTupleTempCounter: Integer;

    procedure Advance;
    function Check(Kind: TTokenKind): Boolean;
    function Match(Kind: TTokenKind): Boolean;
    function Expect(Kind: TTokenKind; const Msg: string = ''): TToken;
    procedure CheckObsoleteVisibilityModifier;
    function SaveParserState: TParserState;
    procedure RestoreParserState(const AState: TParserState);

    function ParseTypeRef: string;
    function LookaheadIsTupleTypeDecl(AModule: TASTModule): Boolean;
    procedure ParseTupleDestruct(IsMut: Boolean; DestList: TASTNodeList; ForcePublic: Boolean = True; HasExplicitVis: Boolean = False);
    procedure ParseCallArgs(CallExpr: TASTCallExpr);
    procedure ParseAttribute(var Attrs: TParsedAttributes);
    procedure ParseImport(AModule: TASTModule; const ACfgCond: string = '');
    function LookaheadIsExternClass: Boolean;
    function LookaheadIsLambda: Boolean;
    function ParseExternPascalClass(const Attrs: TParsedAttributes; FIsPub, FHasVis: Boolean): TASTExternClassDecl;
    procedure ParseConstSection(AModule: TASTModule; var SectionAttrs: TParsedAttributes); overload;
    procedure ParseConstSection(AModule: TASTModule); overload;
    procedure ParseTypeSection(AModule: TASTModule; var SectionAttrs: TParsedAttributes); overload;
    procedure ParseTypeSection(AModule: TASTModule); overload;
    function ParseRecordDecl(const AName: string; ALine, ACol: Integer; IsUnion: Boolean = False): TASTRecordDecl;
    function ParseEnumDecl(const AName: string; ALine, ACol: Integer): TASTEnumDecl;
    function ParseTraitDecl(const AName: string; ALine, ACol: Integer): TASTTraitDecl;
    function ParseImplDecl: TASTImplDecl;
    function ParseFunction(IsSignatureOnly: Boolean; const Attrs: TParsedAttributes; AllowInterfaceContracts: Boolean = False): TASTFunction; overload;
    function ParseFunction(IsSignatureOnly: Boolean = False; AllowInterfaceContracts: Boolean = False): TASTFunction; overload;
    function ParseProgramBlock(const AModuleName: string): TASTProgramBlock;
    procedure ParseVarSection(ALocalVars: TASTNodeList; var SectionAttrs: TParsedAttributes; ForcePublic: Boolean = True; HasExplicitVis: Boolean = False); overload;
    procedure ParseVarSection(ALocalVars: TASTNodeList; ForcePublic: Boolean = True; HasExplicitVis: Boolean = False); overload;

    function IsShorthandMatchCaseStart(AllowBareLet: Boolean = False): Boolean;
    function ParseSingleMatchPatternItem: string;
    function ParseMatchCaseHead: TASTMatchCase;

    function ParseStatement: TASTStmt;
    function ParseInlineVarStmt(AIsUninit: Boolean = False): TASTVarDeclStmt;
    function ParseIfStmt(RequireClosingEnd: Boolean = True): TASTIfStmt;
    function ParseWhileStmt: TASTWhileStmt;
    function ParseForStmt: TASTForStmt;
    function ParseRepeatStmt: TASTRepeatStmt;
    function ParseMatchStmt: TASTMatchStmt;
    function ParseMatchExpr: TASTMatchExpr;
    function ParseReturnStmt: TASTReturnStmt;
    function ParseAsmStmt: TASTStmt;
    function ParseDeferStmt: TASTDeferStmt;
    function ParseTryStmt: TASTTryStmt;
    function ParseRaiseStmt: TASTRaiseStmt;
    function ParseUnsafeStmt: TASTUnsafeStmt;
    function ParseAssignOrCallStmt: TASTStmt;

    function ParseExpr: TASTExpr;
    function ParseLogicalExpr: TASTExpr;
    function ParseLogicalOrExpr: TASTExpr;
    function ParseLogicalAndExpr: TASTExpr;
    function ParseRelationalExpr: TASTExpr;
    function ParseBitwiseOrExpr: TASTExpr;
    function ParseBitwiseAndExpr: TASTExpr;
    function ParseAdditiveExpr: TASTExpr;
    function ParseMultiplicativeExpr: TASTExpr;
    function ParseCastExpr: TASTExpr;
    function ParseUnaryExpr: TASTExpr;
    function ParsePrimaryExpr: TASTExpr;
    function ParseInterpolatedString(const RawStr: string; ALine, ACol: Integer): TASTExpr;
  public
    constructor Create(ALexer: TDelSafeLexer);
    function ParseModule: TASTModule;
  end;

implementation

constructor EDelSafeParserError.Create(const Msg: string; ALine, ACol: Integer);
begin
  inherited Create(Format('[Syntax Error at %d:%d]: %s', [ALine, ACol, Msg]));
  Line := ALine;
  Col := ACol;
end;

constructor TDelSafeParser.Create(ALexer: TDelSafeLexer);
begin
  inherited Create;
  FLexer := ALexer;
  FTupleTempCounter := 0;
  Advance;
  Advance;
end;

procedure TDelSafeParser.Advance;
begin
  FCurTok := FPeekTok;
  FPeekTok := FLexer.NextToken;
end;

procedure TDelSafeParser.CheckObsoleteVisibilityModifier;
begin
  if Check(tokIdentifier) and
     (FPeekTok.Kind in [tokFunction, tokProcedure, tokConst, tokType, tokVar, tokLet,
                        tokTrait, tokExtern, tokExport, tokAsync, tokCdecl,
                        tokIdentifier, tokLParen, tokLBracket, tokAt]) then
  begin
    if SameText(FCurTok.Value, 'pub') then
      raise EDelSafeParserError.Create('Keyword "pub" is no longer supported; use "public" instead', FCurTok.Line, FCurTok.Col);
    if SameText(FCurTok.Value, 'priv') then
      raise EDelSafeParserError.Create('Keyword "priv" is no longer supported; use "private" instead', FCurTok.Line, FCurTok.Col);
  end;
end;

function TDelSafeParser.SaveParserState: TParserState;
begin
  Result.LexState := FLexer.SaveState;
  Result.CurTok := FCurTok;
  Result.PeekTok := FPeekTok;
end;

procedure TDelSafeParser.RestoreParserState(const AState: TParserState);
begin
  FLexer.RestoreState(AState.LexState);
  FCurTok := AState.CurTok;
  FPeekTok := AState.PeekTok;
end;

function TDelSafeParser.Check(Kind: TTokenKind): Boolean;
begin
  Result := FCurTok.Kind = Kind;
end;

function TDelSafeParser.Match(Kind: TTokenKind): Boolean;
begin
  if Check(Kind) then
  begin
    Advance;
    Result := True;
  end
  else
    Result := False;
end;

function TDelSafeParser.Expect(Kind: TTokenKind; const Msg: string): TToken;
begin
  if Check(Kind) then
  begin
    Result := FCurTok;
    Advance;
  end
  else
  begin
    if Msg <> '' then
      raise EDelSafeParserError.Create(Msg, FCurTok.Line, FCurTok.Col)
    else
      raise EDelSafeParserError.Create(
        Format('Expected token "%s", but found "%s" ("%s")',
          [TokenKindToString(Kind), TokenKindToString(FCurTok.Kind), FCurTok.Value]),
        FCurTok.Line, FCurTok.Col);
  end;
end;

function TDelSafeParser.ParseTypeRef: string;
var
  BaseType, ParamsStr, RetT: string;
  ElemCount: Integer;

  function ConsumeGenericClose: Boolean;
  begin
    if Match(tokGreater) then
      Exit(True);
    if Check(tokShr) then
    begin
      FCurTok := CreateToken(tokGreater, '>', FCurTok.Line, FCurTok.Col + 1);
      Exit(True);
    end;
    Result := False;
  end;

  function ParseFnTypeParamList: string;
  var
    PType: string;
  begin
    Result := '';
    if Check(tokRParen) then Exit;
    repeat
      if Match(tokTake) or Match(tokBorrow) then
        // consume ownership modifier if present
      else if Match(tokMut) then
        Expect(tokBorrow, 'Expected "borrow" after "mut"');

      if Check(tokIdentifier) and (FPeekTok.Kind = tokColon) then
      begin
        Advance; // param name
        Advance; // ':'
      end;
      PType := ParseTypeRef();
      if Result <> '' then Result := Result + ', ';
      Result := Result + PType;
    until (not Match(tokComma)) and (not Match(tokSemicolon));
  end;
begin
  if Match(tokLParen) then
  begin
    BaseType := ParseTypeRef();
    ElemCount := 1;
    if Match(tokComma) then
    begin
      BaseType := '(' + BaseType + ', ' + ParseTypeRef();
      Inc(ElemCount);
      while Match(tokComma) do
      begin
        BaseType := BaseType + ', ' + ParseTypeRef();
        Inc(ElemCount);
      end;
      Expect(tokRParen, 'Expected ")" to close tuple type');
      Result := BaseType + ')';
    end
    else
    begin
      Expect(tokRParen, 'Expected ")" to close parenthesized type');
      Result := BaseType;
    end;
    Exit;
  end;
  if Match(tokCdecl) then
    raise EDelSafeParserError.Create('Keyword "cdecl" is no longer supported; use "extern c function/procedure(...)" instead', FCurTok.Line, FCurTok.Col);
  if Check(tokExtern) and (FPeekTok.Kind = tokIdentifier) and SameText(FPeekTok.Value, 'c') then
  begin
    Advance; // consume 'extern'
    Advance; // consume 'c'
    if Match(tokFunction) then
    begin
      Expect(tokLParen, 'Expected "(" after "function" in C-ABI function pointer type');
      ParamsStr := ParseFnTypeParamList;
      Expect(tokRParen, 'Expected ")" to close C-ABI function pointer parameters');
      if Match(tokColon) then
        raise EDelSafeParserError.Create('Expected "return <Type>" instead of ": <Type>" in C-ABI function pointer type', FCurTok.Line, FCurTok.Col);
      Expect(tokReturn, 'Expected "return <Type>" in C-ABI function pointer type');
      RetT := ParseTypeRef();
      Result := 'cfn(' + ParamsStr + ') -> ' + RetT;
      Exit;
    end
    else if Match(tokProcedure) then
    begin
      ParamsStr := '';
      if Match(tokLParen) then
      begin
        ParamsStr := ParseFnTypeParamList;
        Expect(tokRParen, 'Expected ")" to close C-ABI procedure pointer parameters');
      end;
      Result := 'cfn(' + ParamsStr + ') -> Void';
      Exit;
    end
    else
      raise EDelSafeParserError.Create('Expected "function" or "procedure" after "extern c" in type', FCurTok.Line, FCurTok.Col);
  end;
  if Match(tokFunction) then
  begin
    Expect(tokLParen, 'Expected "(" after "function" in function type');
    ParamsStr := ParseFnTypeParamList;
    Expect(tokRParen, 'Expected ")" to close function type parameters');
    if Match(tokColon) then
      raise EDelSafeParserError.Create('Expected "return <Type>" instead of ": <Type>" in function type', FCurTok.Line, FCurTok.Col);
    Expect(tokReturn, 'Expected "return <Type>" in function type');
    RetT := ParseTypeRef();
    Result := 'fn(' + ParamsStr + ') -> ' + RetT;
    Exit;
  end;
  if Match(tokProcedure) then
  begin
    ParamsStr := '';
    if Match(tokLParen) then
    begin
      ParamsStr := ParseFnTypeParamList;
      Expect(tokRParen, 'Expected ")" to close procedure type parameters');
    end;
    Result := 'fn(' + ParamsStr + ') -> Void';
    Exit;
  end;
  if Match(tokCaret) then
  begin
    Result := '^' + ParseTypeRef();
    Exit;
  end;
  if Match(tokArray) then
  begin
    if Match(tokOf) then
    begin
      Result := 'array of ' + ParseTypeRef();
      Exit;
    end;
    Expect(tokLBracket, 'Expected "[" in array dimensions specification');
    BaseType := 'array[';
    BaseType := BaseType + Expect(tokIntLiteral, 'Expected integer array dimension').Value;
    while Match(tokComma) do
      BaseType := BaseType + ', ' + Expect(tokIntLiteral, 'Expected integer array dimension').Value;
    Expect(tokRBracket, 'Expected "]" to close array dimensions');
    Expect(tokOf, 'Expected "of" after array dimensions');
    BaseType := BaseType + '] of ' + ParseTypeRef();
    Result := BaseType;
    Exit;
  end;
  if Match(tokSet) then
  begin
    Expect(tokOf, 'Expected "of" after "set"');
    Result := 'set of ' + ParseTypeRef();
    Exit;
  end;
  if Match(tokMap) then
  begin
    Expect(tokLBracket, 'Expected "[" after "map"');
    BaseType := 'map[' + ParseTypeRef() + ']';
    Expect(tokRBracket, 'Expected "]" after map key type');
    Result := BaseType + ParseTypeRef();
    Exit;
  end;

  BaseType := Expect(tokIdentifier, 'Expected type identifier').Value;
  while Match(tokDot) do
    BaseType := Expect(tokIdentifier, 'Expected type identifier after "."').Value;
  if Match(tokLess) then
  begin
    BaseType := BaseType + '<' + ParseTypeRef();
    while Match(tokComma) do
      BaseType := BaseType + ', ' + ParseTypeRef();
    if not ConsumeGenericClose then
      Expect(tokGreater, 'Expected ">" to close generic type');
    BaseType := BaseType + '>';
  end;
  Result := BaseType;
end;

procedure TDelSafeParser.ParseImport(AModule: TASTModule; const ACfgCond: string = '');
var
  ImportName, AliasName: string;
  ImpLine, ImpCol: Integer;
  IsPascal, IsC, IsLink: Boolean;
begin
  ImpLine := FCurTok.Line;
  ImpCol := FCurTok.Col;
  Expect(tokImport);
  IsPascal := False;
  IsC := False;
  IsLink := False;
  AliasName := '';

  if Match(tokPascal) then
    IsPascal := True
  else if Check(tokIdentifier) and SameText(FCurTok.Value, 'c') then
  begin
    Advance;
    IsC := True;
  end
  else if Check(tokIdentifier) and SameText(FCurTok.Value, 'link') then
  begin
    Advance;
    IsLink := True;
  end;

  if IsPascal then
  begin
    if Check(tokStringLiteral) then
      ImportName := Expect(tokStringLiteral).Value
    else
    begin
      ImportName := Expect(tokIdentifier, 'Expected Free Pascal unit name').Value;
      while Match(tokDot) do
        ImportName := ImportName + '.' + Expect(tokIdentifier, 'Expected identifier after "." in Pascal unit name').Value;
    end;
    if Match(tokAs) then
    begin
      AliasName := Expect(tokIdentifier, 'Expected alias after "as"').Value;
      AModule.PascalImportAliases.Values[AliasName] := ImportName;
    end;
  end
  else if IsC or IsLink then
  begin
    if Check(tokStringLiteral) then
      ImportName := Expect(tokStringLiteral).Value
    else
      ImportName := Expect(tokIdentifier).Value;
  end
  else
  begin
    ImportName := Expect(tokIdentifier, 'Expected imported module name').Value;
    while Match(tokDot) do
      ImportName := ImportName + '.' + Expect(tokIdentifier, 'Expected identifier after "." in imported module name').Value;
    if Match(tokAs) then
    begin
      AliasName := Expect(tokIdentifier, 'Expected alias after "as"').Value;
      AModule.ImportAliases.Values[AliasName] := ImportName;
    end;
  end;
  Expect(tokSemicolon);

  if IsPascal then
  begin
    AModule.PascalImports.Add(ImportName);
    AModule.PascalImportCfgs.Add(ACfgCond);
    AModule.PascalImportLines.Add(Format('%d:%d', [ImpLine, ImpCol]));
  end
  else if IsC then
    AModule.CImports.Add(ImportName)
  else if IsLink then
    AModule.LinkDirectives.Add(ImportName)
  else
    AModule.Imports.Add(ImportName);
end;

function TDelSafeParser.LookaheadIsExternClass: Boolean;
var
  S: TParserState;
begin
  Result := False;
  if not Check(tokExtern) then Exit;
  S := SaveParserState;
  try
    Advance; // extern
    if Match(tokPascal) and Check(tokIdentifier) and SameText(FCurTok.Value, 'class') then
      Result := True;
  finally
    RestoreParserState(S);
  end;
end;

function TDelSafeParser.LookaheadIsLambda: Boolean;
var
  S: TParserState;
  Depth: Integer;
begin
  Result := False;
  if not (Check(tokIdentifier) and SameText(FCurTok.Value, 'fn') and (FPeekTok.Kind = tokLParen)) then
    Exit;
  S := SaveParserState;
  try
    Advance; // 'fn'
    Advance; // '('
    Depth := 1;
    while (Depth > 0) and (not Check(tokEOF)) do
    begin
      if Check(tokLParen) then
        Inc(Depth)
      else if Check(tokRParen) then
        Dec(Depth);
      Advance;
    end;
    if Depth <> 0 then Exit(False);
    if Check(tokFatArrow) or Check(tokBegin) or Check(tokIs) or Check(tokReturn) or Check(tokVar) or Check(tokLet) then
      Exit(True);
    if Match(tokColon) then
    begin
      try
        ParseTypeRef;
        Result := Check(tokFatArrow) or Check(tokBegin) or Check(tokIs) or Check(tokVar) or Check(tokLet);
      except
        Result := False;
      end;
    end;
  finally
    RestoreParserState(S);
  end;
end;

function TDelSafeParser.ParseExternPascalClass(const Attrs: TParsedAttributes; FIsPub, FHasVis: Boolean): TASTExternClassDecl;
var
  CLine, CCol, MLine, MCol, PLine, PCol, I: Integer;
  ExtClassName, ExtUnitName, MName, ReturnType, ParamType, CloseKw: string;
  MethodNode: TASTFunction;
  IsProc, IsCtor: Boolean;
  Ownership: TOwnershipKind;
  ParamNames: TStringList;
begin
  CLine := FCurTok.Line;
  CCol := FCurTok.Col;
  Expect(tokExtern);
  Expect(tokPascal, 'Expected "pascal" after "extern"');
  if not (Check(tokIdentifier) and SameText(FCurTok.Value, 'class')) then
    raise EDelSafeParserError.Create('Expected "class" after "extern pascal"', FCurTok.Line, FCurTok.Col);
  Advance; // class

  ExtClassName := Expect(tokIdentifier, 'Expected external Pascal class name').Value;
  ExtUnitName := '';
  if Check(tokIdentifier) and SameText(FCurTok.Value, 'from') then
  begin
    Advance;
    if Check(tokStringLiteral) then
      ExtUnitName := Expect(tokStringLiteral).Value
    else
    begin
      ExtUnitName := Expect(tokIdentifier, 'Expected unit name after "from"').Value;
      while Match(tokDot) do
        ExtUnitName := ExtUnitName + '.' + Expect(tokIdentifier, 'Expected identifier after "."').Value;
    end;
  end
  else if Check(tokStringLiteral) then
    ExtUnitName := Expect(tokStringLiteral).Value;

  Match(tokIs);

  Result := TASTExternClassDecl.Create(CLine, CCol, ExtClassName, ExtUnitName);
  Result.CfgCondition := Attrs.CfgCondition;
  Result.IsPublic := (not FHasVis) or FIsPub;
  Result.HasExplicitVis := FHasVis;
  ParamNames := TStringList.Create;
  try
    while (not Check(tokEnd)) and (not Check(tokEOF)) do
    begin
      MLine := FCurTok.Line;
      MCol := FCurTok.Col;
      IsProc := False;
      IsCtor := False;
      if Check(tokIdentifier) and SameText(FCurTok.Value, 'constructor') then
      begin
        Advance;
        IsCtor := True;
      end
      else if Match(tokProcedure) then
        IsProc := True
      else
        Expect(tokFunction, 'Expected "constructor", "procedure", or "function" inside extern pascal class');

      MName := Expect(tokIdentifier, 'Expected method name inside extern pascal class').Value;
      MethodNode := TASTFunction.Create(MLine, MCol, MName, '');
      MethodNode.IsExtern := True;
      MethodNode.ExternAbi := 'pascal';
      MethodNode.ExternLib := ExtUnitName;
      MethodNode.IsProcedure := IsProc;
      MethodNode.IsConstructor := IsCtor;
      MethodNode.IsPublic := Result.IsPublic;
      MethodNode.CfgCondition := Attrs.CfgCondition;

      if Match(tokLParen) then
      begin
        if not Check(tokRParen) then
        begin
          repeat
            Ownership := owNone;
            if Match(tokTake) then Ownership := owTake
            else if Match(tokBorrow) then Ownership := owBorrow
            else if Match(tokMut) then
            begin
              Expect(tokBorrow, 'Expected "borrow" after "mut"');
              Ownership := owMutBorrow;
            end
            else if Check(tokIdentifier) and SameText(FCurTok.Value, 'out') and (FPeekTok.Kind = tokIdentifier) then
            begin
              Advance;
              Ownership := owOut;
            end;

            ParamNames.Clear;
            PLine := FCurTok.Line;
            PCol := FCurTok.Col;
            ParamNames.Add(Expect(tokIdentifier, 'Expected parameter name').Value);
            while Match(tokComma) do
              ParamNames.Add(Expect(tokIdentifier, 'Expected parameter name after ","').Value);
            Expect(tokColon, 'Expected ":" after parameter name');
            ParamType := ParseTypeRef;
            for I := 0 to ParamNames.Count - 1 do
              MethodNode.Params.Add(TASTParam.Create(PLine, PCol, ParamNames[I], ParamType, Ownership));
          until (not Match(tokSemicolon)) and (not Match(tokComma));
        end;
        Expect(tokRParen, 'Expected ")" to close method parameters');
      end;

      if IsCtor then
      begin
        if Match(tokReturn) then
          ReturnType := ParseTypeRef
        else
          ReturnType := ExtClassName;
        MethodNode.ReturnType := ReturnType;
      end
      else if IsProc then
        MethodNode.ReturnType := 'Void'
      else
      begin
        Expect(tokReturn, 'Expected "return <Type>" in extern pascal class function');
        MethodNode.ReturnType := ParseTypeRef;
      end;

      Expect(tokSemicolon, 'Expected ";" after extern pascal class method declaration');
      Result.Methods.Add(MethodNode);
    end;

    Expect(tokEnd, 'Expected "end class;" to close extern pascal class');
    CloseKw := Expect(tokIdentifier, 'Expected "class" after "end"').Value;
    if not SameText(CloseKw, 'class') then
      raise EDelSafeParserError.Create(Format('Expected "end class;" to close extern pascal class, found "end %s"', [CloseKw]), FCurTok.Line, FCurTok.Col);
    Expect(tokSemicolon, 'Expected ";" after "end class"');
  except
    ParamNames.Free;
    Result.Free;
    raise;
  end;
  ParamNames.Free;
end;

function TDelSafeParser.ParseRecordDecl(const AName: string; ALine, ACol: Integer; IsUnion: Boolean): TASTRecordDecl;
var
  FieldName, FieldType, FDoc: string;
  FLine, FCol, FieldBitWidth: Integer;
  FieldNode: TASTRecordField;
  FHasVis, FIsPub: Boolean;
  WidthTok: TToken;
begin
  if IsUnion then
  begin
    if not (Check(tokIdentifier) and SameText(FCurTok.Value, 'union')) then
      Expect(tokRecord, 'Expected "union" declaration');
    Advance;
  end
  else
    Expect(tokRecord);
  Result := TASTRecordDecl.Create(ALine, ACol, AName);
  Result.IsUnion := IsUnion;
  try
    while not Check(tokEnd) and not Check(tokEOF) do
    begin
      FHasVis := False;
      FIsPub := True;
      CheckObsoleteVisibilityModifier;
      if Match(tokPub) then
      begin
        FHasVis := True;
        FIsPub := True;
      end
      else if Match(tokPriv) then
      begin
        FHasVis := True;
        FIsPub := False;
      end;

      FLine := FCurTok.Line;
      FCol := FCurTok.Col;
      FDoc := FCurTok.DocComment;
      FieldName := Expect(tokIdentifier, 'Expected record field name').Value;
      Expect(tokColon, 'Expected ":" after field name');
      FieldType := ParseTypeRef;
      FieldBitWidth := 0;
      if Check(tokColon) then
      begin
        Advance;
        if not Check(tokIntLiteral) then
          raise EDelSafeParserError.Create('Expected positive integer bitfield width after ":"', FCurTok.Line, FCurTok.Col);
        WidthTok := Expect(tokIntLiteral, 'Expected bitfield width integer literal');
        FieldBitWidth := StrToIntDef(WidthTok.Value, -1);
        if FieldBitWidth <= 0 then
          raise EDelSafeParserError.Create(Format('Bitfield "%s" width must be a positive integer literal, got "%s"', [FieldName, WidthTok.Value]), WidthTok.Line, WidthTok.Col);
        Result.HasBitfields := True;
      end;
      Expect(tokSemicolon, 'Expected ";" after field definition');
      FieldNode := TASTRecordField.Create(FLine, FCol, FieldName, FieldType, FieldBitWidth);
      FieldNode.DocComment := FDoc;
      FieldNode.HasExplicitVis := FHasVis;
      FieldNode.IsPublic := FIsPub;
      Result.Fields.Add(FieldNode);
    end;
    if IsUnion then
    begin
      Result.EndLine := FCurTok.Line;
      Expect(tokEnd, 'Expected "end union;" to close union');
      if not (Check(tokIdentifier) and SameText(FCurTok.Value, 'union')) then
        Expect(tokIdentifier, 'Expected "union" after "end" to close union');
      Advance;
    end
    else
    begin
      Result.EndLine := FCurTok.Line;
      Expect(tokEnd, 'Expected "end record;" to close record');
      Expect(tokRecord, 'Expected "record" after "end" to close record');
    end;
  except
    Result.Free;
    raise;
  end;
end;

function TDelSafeParser.ParseEnumDecl(const AName: string; ALine, ACol: Integer): TASTEnumDecl;
var
  VariantNode: TASTEnumVariant;
  VName, FName, FType, VDoc: string;
  VLine, VCol: Integer;
begin
  Expect(tokEnum);
  Result := TASTEnumDecl.Create(ALine, ACol, AName);
  try
    while not Check(tokEnd) and not Check(tokEOF) do
    begin
      VLine := FCurTok.Line;
      VCol := FCurTok.Col;
      VDoc := FCurTok.DocComment;
      VName := Expect(tokIdentifier, 'Expected enum variant name').Value;
      VariantNode := TASTEnumVariant.Create(VLine, VCol, VName);
      VariantNode.DocComment := VDoc;
      Result.Variants.Add(VariantNode);

      // Optional payload: Variant(field: Type, ...)
      if Match(tokLParen) then
      begin
        while not Check(tokRParen) and not Check(tokEOF) do
        begin
          FName := Expect(tokIdentifier, 'Expected enum field name').Value;
          Expect(tokColon);
          FType := ParseTypeRef;
          VariantNode.Fields.Add(TASTRecordField.Create(VLine, VCol, FName, FType));
          if not Match(tokComma) then
            Break;
        end;
        Expect(tokRParen, 'Expected ")" after enum fields');
      end;

      if not Match(tokComma) then
        Break;
    end;
    Result.EndLine := FCurTok.Line;
    Expect(tokEnd, 'Expected "end enum;" to close enum');
    Expect(tokEnum, 'Expected "enum" after "end" to close enum');
  except
    Result.Free;
    raise;
  end;
end;

procedure InitAttributes(out Attrs: TParsedAttributes);
begin
  Attrs.Derives := TStringList.Create;
  Attrs.LintAllows := TStringList.Create;
  Attrs.CfgCondition := '';
  Attrs.InlineMode := '';
  Attrs.IsCold := False;
  Attrs.IsNoReturn := False;
  Attrs.IsNaked := False;
  Attrs.IsPacked := False;
  Attrs.IsReprC := False;
  Attrs.IsMustUse := False;
  Attrs.MustUseReason := '';
  Attrs.AlignBytes := 0;
  Attrs.SectionName := '';
  Attrs.IsUninit := False;
  Attrs.LinkName := '';
  Attrs.HasVis := False;
  Attrs.IsPublic := True;
end;

procedure ClearAttributes(var Attrs: TParsedAttributes);
begin
  if Assigned(Attrs.Derives) then
    Attrs.Derives.Clear;
  if Assigned(Attrs.LintAllows) then
    Attrs.LintAllows.Clear;
  Attrs.CfgCondition := '';
  Attrs.InlineMode := '';
  Attrs.IsCold := False;
  Attrs.IsNoReturn := False;
  Attrs.IsNaked := False;
  Attrs.IsPacked := False;
  Attrs.IsReprC := False;
  Attrs.IsMustUse := False;
  Attrs.MustUseReason := '';
  Attrs.AlignBytes := 0;
  Attrs.SectionName := '';
  Attrs.IsUninit := False;
  Attrs.LinkName := '';
  Attrs.HasVis := False;
  Attrs.IsPublic := True;
end;

procedure FreeAttributes(var Attrs: TParsedAttributes);
begin
  if Assigned(Attrs.Derives) then
  begin
    Attrs.Derives.Free;
    Attrs.Derives := nil;
  end;
  if Assigned(Attrs.LintAllows) then
  begin
    Attrs.LintAllows.Free;
    Attrs.LintAllows := nil;
  end;
end;

procedure CopyAttributes(const Src: TParsedAttributes; var Dst: TParsedAttributes);
begin
  if Assigned(Src.Derives) and Assigned(Dst.Derives) then
    Dst.Derives.AddStrings(Src.Derives);
  if Assigned(Src.LintAllows) and Assigned(Dst.LintAllows) then
    Dst.LintAllows.AddStrings(Src.LintAllows);
  if Src.CfgCondition <> '' then
    Dst.CfgCondition := Src.CfgCondition;
  if Src.InlineMode <> '' then
    Dst.InlineMode := Src.InlineMode;
  if Src.IsCold then
    Dst.IsCold := True;
  if Src.IsNoReturn then
    Dst.IsNoReturn := True;
  if Src.IsNaked then
    Dst.IsNaked := True;
  if Src.IsPacked then
    Dst.IsPacked := True;
  if Src.IsReprC then
    Dst.IsReprC := True;
  if Src.IsMustUse then
    Dst.IsMustUse := True;
  if Src.MustUseReason <> '' then
    Dst.MustUseReason := Src.MustUseReason;
  if Src.AlignBytes > 0 then
    Dst.AlignBytes := Src.AlignBytes;
  if Src.SectionName <> '' then
    Dst.SectionName := Src.SectionName;
  if Src.IsUninit then
    Dst.IsUninit := True;
  if Src.LinkName <> '' then
    Dst.LinkName := Src.LinkName;
  if Src.HasVis then
  begin
    Dst.HasVis := True;
    Dst.IsPublic := Src.IsPublic;
  end;
end;

procedure TDelSafeParser.ParseAttribute(var Attrs: TParsedAttributes);
var
  AttrId, DeriveItem, CondStr, InlineVal: string;
  IsBracket: Boolean;
  ParenDepth: Integer;
begin
  IsBracket := Check(tokLBracket);
  if IsBracket then
    Advance
  else if Check(tokAt) then
    Advance
  else
    Exit;

  AttrId := Expect(tokIdentifier, 'Expected attribute identifier (e.g., derive, cfg, inline, cold)').Value;

  if SameText(AttrId, 'derive') then
  begin
    if not IsBracket then
      raise EDelSafeParserError.Create('Use "[derive(...)]" instead of "@derive(...)" for type derivations', FCurTok.Line, FCurTok.Col);
    Expect(tokLParen, 'Expected "(" after derive');
    repeat
      DeriveItem := Expect(tokIdentifier, 'Expected trait name to derive (e.g., Debug, JSON, Clone, Equals)').Value;
      if Assigned(Attrs.Derives) and (Attrs.Derives.IndexOf(DeriveItem) < 0) then
        Attrs.Derives.Add(DeriveItem);
    until not Match(tokComma);
    Expect(tokRParen, 'Expected ")" to close derive');
  end
  else if SameText(AttrId, 'cfg') then
  begin
    Expect(tokLParen, 'Expected "(" after cfg');
    CondStr := '';
    ParenDepth := 1;
    while (ParenDepth > 0) and not Check(tokEOF) do
    begin
      if Check(tokLParen) then
      begin
        Inc(ParenDepth);
        CondStr := CondStr + '(';
        Advance;
      end
      else if Check(tokRParen) then
      begin
        Dec(ParenDepth);
        if ParenDepth > 0 then
        begin
          CondStr := CondStr + ')';
          Advance;
        end;
      end
      else
      begin
        if FCurTok.Kind = tokStringLiteral then
          CondStr := CondStr + '"' + FCurTok.Value + '"'
        else
          CondStr := CondStr + FCurTok.Value;
        Advance;
      end;
    end;
    Expect(tokRParen, 'Expected ")" to close cfg');
    Attrs.CfgCondition := Trim(CondStr);
  end
  else if SameText(AttrId, 'inline') then
  begin
    if Match(tokLParen) then
    begin
      InlineVal := Expect(tokIdentifier, 'Expected "always" or "never" in inline(...)').Value;
      Attrs.InlineMode := LowerCase(InlineVal);
      Expect(tokRParen, 'Expected ")" to close inline');
    end
    else
      Attrs.InlineMode := 'always';
  end
  else if SameText(AttrId, 'cold') then
  begin
    Attrs.IsCold := True;
    if Match(tokLParen) then
    begin
      while not Check(tokRParen) and not Check(tokEOF) do
        Advance;
      Expect(tokRParen, 'Expected ")" to close cold');
    end;
  end
  else if SameText(AttrId, 'noreturn') then
  begin
    Attrs.IsNoReturn := True;
  end
  else if SameText(AttrId, 'naked') then
  begin
    Attrs.IsNaked := True;
  end
  else if SameText(AttrId, 'packed') then
  begin
    Attrs.IsPacked := True;
  end
  else if SameText(AttrId, 'must_use') then
  begin
    Attrs.IsMustUse := True;
    if Match(tokLParen) then
    begin
      Attrs.MustUseReason := Trim(Expect(tokStringLiteral, 'Expected reason string in @must_use("...")').Value);
      Expect(tokRParen, 'Expected ")" to close must_use');
    end;
  end
  else if SameText(AttrId, 'repr') then
  begin
    Expect(tokLParen, 'Expected "(" after repr');
    repeat
      InlineVal := Expect(tokIdentifier, 'Expected layout mode inside @repr(...) (e.g., C, packed)').Value;
      if SameText(InlineVal, 'C') then
        Attrs.IsReprC := True
      else if SameText(InlineVal, 'packed') then
        Attrs.IsPacked := True
      else
        raise EDelSafeParserError.Create(Format('Unsupported @repr(...) argument "%s" (expected C or packed)', [InlineVal]), FCurTok.Line, FCurTok.Col);
    until not Match(tokComma);
    Expect(tokRParen, 'Expected ")" to close repr');
  end
  else if SameText(AttrId, 'link_name') then
  begin
    Expect(tokLParen, 'Expected "(" after link_name');
    CondStr := Trim(Expect(tokStringLiteral, 'Expected symbol name string in @link_name("...")').Value);
    if CondStr = '' then
      raise EDelSafeParserError.Create('Symbol name in @link_name("...") cannot be empty', FCurTok.Line, FCurTok.Col);
    Expect(tokRParen, 'Expected ")" to close link_name');
    Attrs.LinkName := CondStr;
  end
  else if SameText(AttrId, 'align') then
  begin
    Expect(tokLParen, 'Expected "(" after align');
    CondStr := Trim(Expect(tokIntLiteral, 'Expected positive power-of-two alignment in @align(...)').Value);
    CondStr := StringReplace(CondStr, '_', '', [rfReplaceAll]);
    if (Copy(LowerCase(CondStr), 1, 2) = '0x') then
      CondStr := '$' + Copy(CondStr, 3, Length(CondStr));
    ParenDepth := StrToIntDef(CondStr, 0);
    if (ParenDepth <= 0) or ((ParenDepth and (ParenDepth - 1)) <> 0) then
      raise EDelSafeParserError.Create(Format('Alignment in @align(%s) must be a positive power of two (e.g. 4, 16, 4096)', [CondStr]), FCurTok.Line, FCurTok.Col);
    Expect(tokRParen, 'Expected ")" to close align');
    Attrs.AlignBytes := ParenDepth;
  end
  else if SameText(AttrId, 'section') then
  begin
    Expect(tokLParen, 'Expected "(" after section');
    CondStr := Trim(Expect(tokStringLiteral, 'Expected section name string in @section("...")').Value);
    if CondStr = '' then
      raise EDelSafeParserError.Create('Section name in @section("...") cannot be empty', FCurTok.Line, FCurTok.Col);
    Expect(tokRParen, 'Expected ")" to close section');
    Attrs.SectionName := CondStr;
  end
  else if SameText(AttrId, 'uninit') then
  begin
    if Check(tokLParen) then
      raise EDelSafeParserError.Create('@uninit does not take arguments', FCurTok.Line, FCurTok.Col);
    Attrs.IsUninit := True;
  end
  else if SameText(AttrId, 'allow') then
  begin
    Expect(tokLParen, 'Expected "(" after allow');
    while (not Check(tokRParen)) and (not Check(tokEOF)) do
    begin
      InlineVal := '';
      while (not Check(tokComma)) and (not Check(tokRParen)) and (not Check(tokEOF)) do
      begin
        InlineVal := InlineVal + FCurTok.Value;
        Advance;
      end;
      InlineVal := LowerCase(Trim(InlineVal));
      if (InlineVal <> '') and Assigned(Attrs.LintAllows) and (Attrs.LintAllows.IndexOf(InlineVal) < 0) then
        Attrs.LintAllows.Add(InlineVal);
      if not Match(tokComma) then
        Break;
    end;
    Expect(tokRParen, 'Expected ")" to close allow');
  end
  else
  begin
    // Unknown / future attribute
    if Check(tokLParen) then
    begin
      Advance;
      ParenDepth := 1;
      while (ParenDepth > 0) and not Check(tokEOF) do
      begin
        if Check(tokLParen) then Inc(ParenDepth)
        else if Check(tokRParen) then Dec(ParenDepth);
        if ParenDepth > 0 then Advance;
      end;
      if Check(tokRParen) then Advance;
    end;
  end;

  if IsBracket then
    Expect(tokRBracket, 'Expected "]" to close attribute');
end;

procedure TDelSafeParser.ParseConstSection(AModule: TASTModule; var SectionAttrs: TParsedAttributes);
var
  ConstName, ConstType, ConstDoc, EffectiveCfg: string;
  CLine, CCol: Integer;
  ValExpr: TASTExpr;
  ConstNode: TASTConstDecl;
  CurrentAttrs: TParsedAttributes;
  SecHasVis, SecIsPub, ItemHasVis, ItemIsPub, MatchedItemVis: Boolean;
begin
  Expect(tokConst);
  SecHasVis := SectionAttrs.HasVis;
  SecIsPub := SectionAttrs.IsPublic;
  InitAttributes(CurrentAttrs);
  try
    while not Check(tokEOF) do
    begin
      ClearAttributes(CurrentAttrs);
      while Check(tokLBracket) or Check(tokAt) do
        ParseAttribute(CurrentAttrs);

      ItemHasVis := SecHasVis;
      ItemIsPub := SecIsPub;
      MatchedItemVis := False;
      CheckObsoleteVisibilityModifier;
      if (Check(tokPub) or Check(tokPriv)) and (FPeekTok.Kind in [tokIdentifier, tokLBracket, tokAt]) then
      begin
        if Match(tokPub) then
        begin
          ItemHasVis := True;
          ItemIsPub := True;
          MatchedItemVis := True;
          AModule.HasExplicitPub := True;
        end
        else if Match(tokPriv) then
        begin
          ItemHasVis := True;
          ItemIsPub := False;
          MatchedItemVis := True;
          AModule.HasExplicitPub := True;
        end;
      end;

      if Check(tokIdentifier) then
      begin
        CLine := FCurTok.Line;
        CCol := FCurTok.Col;
        ConstDoc := FCurTok.DocComment;
        ConstName := Expect(tokIdentifier, 'Expected constant name').Value;
        ConstType := '';
        if Match(tokColon) then
          ConstType := ParseTypeRef;
        Expect(tokEqual, 'Expected "=" in constant definition');
        ValExpr := ParseExpr;
        Expect(tokSemicolon, 'Expected ";" after constant definition');

        EffectiveCfg := CurrentAttrs.CfgCondition;
        if EffectiveCfg = '' then
          EffectiveCfg := SectionAttrs.CfgCondition;

        ConstNode := TASTConstDecl.Create(CLine, CCol, ConstName, ConstType, ValExpr);
        ConstNode.DocComment := ConstDoc;
        ConstNode.CfgCondition := EffectiveCfg;
        ConstNode.HasExplicitVis := ItemHasVis;
        ConstNode.IsPublic := ItemIsPub;
        AModule.Constants.Add(ConstNode);
        ClearAttributes(SectionAttrs);
      end
      else
      begin
        if MatchedItemVis then
        begin
          SectionAttrs.HasVis := ItemHasVis;
          SectionAttrs.IsPublic := ItemIsPub;
        end;
        CopyAttributes(CurrentAttrs, SectionAttrs);
        Break;
      end;
    end;
  finally
    FreeAttributes(CurrentAttrs);
  end;
end;

procedure TDelSafeParser.ParseConstSection(AModule: TASTModule);
var
  EmptyAttrs: TParsedAttributes;
begin
  InitAttributes(EmptyAttrs);
  try
    ParseConstSection(AModule, EmptyAttrs);
  finally
    FreeAttributes(EmptyAttrs);
  end;
end;

function TDelSafeParser.LookaheadIsTupleTypeDecl(AModule: TASTModule): Boolean;
var
  Saved: TParserState;
  Id: string;
  ItemCount: Integer;
  Node: TASTNode;

  function IsKnownTypeIdent(const N: string): Boolean;
  var
    K: Integer;
    Nd: TASTNode;
  begin
    if SameText(N, 'Int8') or SameText(N, 'Int16') or SameText(N, 'Int32') or SameText(N, 'Int64') or
       SameText(N, 'UInt8') or SameText(N, 'UInt16') or SameText(N, 'UInt32') or SameText(N, 'UInt64') or
       SameText(N, 'Float32') or SameText(N, 'Float64') or SameText(N, 'Bool') or SameText(N, 'Char') or
       SameText(N, 'String') or SameText(N, 'Pointer') or SameText(N, 'Option') or SameText(N, 'Result') or
       SameText(N, 'Box') or SameText(N, 'Task') then
      Exit(True);
    if Assigned(AModule) then
      for K := 0 to AModule.Types.Count - 1 do
      begin
        Nd := TASTNode(AModule.Types[K]);
        if (Nd is TASTRecordDecl) and SameText(TASTRecordDecl(Nd).Name, N) then Exit(True);
        if (Nd is TASTEnumDecl) and SameText(TASTEnumDecl(Nd).Name, N) then Exit(True);
        if (Nd is TASTArrayDecl) and SameText(TASTArrayDecl(Nd).Name, N) then Exit(True);
        if (Nd is TASTSetDecl) and SameText(TASTSetDecl(Nd).Name, N) then Exit(True);
        if (Nd is TASTSubrangeDecl) and SameText(TASTSubrangeDecl(Nd).Name, N) then Exit(True);
        if (Nd is TASTMapDecl) and SameText(TASTMapDecl(Nd).Name, N) then Exit(True);
        if (Nd is TASTTypeAliasDecl) and SameText(TASTTypeAliasDecl(Nd).Name, N) then Exit(True);
      end;
    Result := False;
  end;
begin
  Result := False;
  Saved := SaveParserState;
  try
    if not Match(tokLParen) then Exit;
    ItemCount := 0;
    while not Check(tokRParen) and not Check(tokEOF) do
    begin
      Inc(ItemCount);
      if not Check(tokIdentifier) then
      begin
        Result := True;
        Exit;
      end;
      Id := Expect(tokIdentifier).Value;
      if Check(tokLess) or Check(tokDot) or IsKnownTypeIdent(Id) then
      begin
        Result := True;
        Exit;
      end;
      if not Match(tokComma) then
      begin
        if not Check(tokRParen) then
          Result := True;
        Exit;
      end;
    end;
    Node := nil;
    if Assigned(Node) then;
  finally
    RestoreParserState(Saved);
  end;
end;

procedure TDelSafeParser.ParseTypeSection(AModule: TASTModule; var SectionAttrs: TParsedAttributes);
var
  TypeName, TypeDoc, EffectiveCfg, LowBound, HighBound, BaseType, KeyType, ValType, AliasTarget: string;
  TLine, TCol: Integer;
  RecDecl: TASTRecordDecl;
  EnumDecl: TASTEnumDecl;
  TraitDecl: TASTTraitDecl;
  ArrDecl: TASTArrayDecl;
  SetDecl: TASTSetDecl;
  SubDecl: TASTSubrangeDecl;
  MapDecl: TASTMapDecl;
  AliasDecl: TASTTypeAliasDecl;
  CurrentAttrs: TParsedAttributes;
  SecHasVis, SecIsPub, ItemHasVis, ItemIsPub, RecIsPacked, RecIsUnion, IsDistinctAlias: Boolean;
  GenParams: TStringList;
begin
  Expect(tokType);
  SecHasVis := SectionAttrs.HasVis;
  SecIsPub := SectionAttrs.IsPublic;
  InitAttributes(CurrentAttrs);
  GenParams := TStringList.Create;
  try
    while not Check(tokEOF) do
    begin
      ClearAttributes(CurrentAttrs);
      GenParams.Clear;
      while Check(tokLBracket) or Check(tokAt) do
        ParseAttribute(CurrentAttrs);

      ItemHasVis := SecHasVis;
      ItemIsPub := SecIsPub;
      CheckObsoleteVisibilityModifier;
      if (Check(tokPub) or Check(tokPriv)) and (FPeekTok.Kind in [tokIdentifier, tokLBracket, tokAt]) then
      begin
        if Match(tokPub) then
        begin
          ItemHasVis := True;
          ItemIsPub := True;
          AModule.HasExplicitPub := True;
        end
        else if Match(tokPriv) then
        begin
          ItemHasVis := True;
          ItemIsPub := False;
          AModule.HasExplicitPub := True;
        end;
      end;

      if Check(tokIdentifier) and (FPeekTok.Kind in [tokEqual, tokLess]) then
      begin
        TLine := FCurTok.Line;
        TCol := FCurTok.Col;
        TypeDoc := FCurTok.DocComment;
        TypeName := Expect(tokIdentifier).Value;
        if Match(tokLess) then
        begin
          repeat
            GenParams.Add(Expect(tokIdentifier, 'Expected generic type parameter').Value);
          until not Match(tokComma);
          Expect(tokGreater, 'Expected ">" after record generic parameters');
        end;
        Expect(tokEqual, 'Expected "=" in type declaration');

        EffectiveCfg := CurrentAttrs.CfgCondition;
        if EffectiveCfg = '' then
          EffectiveCfg := SectionAttrs.CfgCondition;

        if (Check(tokIdentifier) and SameText(FCurTok.Value, 'packed') and
            ((FPeekTok.Kind = tokRecord) or ((FPeekTok.Kind = tokIdentifier) and SameText(FPeekTok.Value, 'union')))) or
           Check(tokRecord) or
           (Check(tokIdentifier) and SameText(FCurTok.Value, 'union')) then
        begin
          RecIsPacked := CurrentAttrs.IsPacked or SectionAttrs.IsPacked;
          if Check(tokIdentifier) and SameText(FCurTok.Value, 'packed') then
          begin
            RecIsPacked := True;
            Advance;
          end;
          RecIsUnion := Check(tokIdentifier) and SameText(FCurTok.Value, 'union');
          RecDecl := ParseRecordDecl(TypeName, TLine, TCol, RecIsUnion);
          RecDecl.IsPacked := RecIsPacked;
          RecDecl.IsReprC := CurrentAttrs.IsReprC or SectionAttrs.IsReprC;
          RecDecl.IsMustUse := CurrentAttrs.IsMustUse or SectionAttrs.IsMustUse;
          if CurrentAttrs.MustUseReason <> '' then
            RecDecl.MustUseReason := CurrentAttrs.MustUseReason
          else
            RecDecl.MustUseReason := SectionAttrs.MustUseReason;
          if CurrentAttrs.AlignBytes > 0 then
            RecDecl.AlignBytes := CurrentAttrs.AlignBytes
          else
            RecDecl.AlignBytes := SectionAttrs.AlignBytes;
          RecDecl.DocComment := TypeDoc;
          RecDecl.Derives.AddStrings(CurrentAttrs.Derives);
          RecDecl.Derives.AddStrings(SectionAttrs.Derives);
          RecDecl.GenericParams.AddStrings(GenParams);
          RecDecl.CfgCondition := EffectiveCfg;
          RecDecl.HasExplicitVis := ItemHasVis;
          RecDecl.IsPublic := ItemIsPub;
          AModule.Types.Add(RecDecl);
        end
        else if Check(tokEnum) then
        begin
          EnumDecl := ParseEnumDecl(TypeName, TLine, TCol);
          EnumDecl.DocComment := TypeDoc;
          EnumDecl.IsMustUse := CurrentAttrs.IsMustUse or SectionAttrs.IsMustUse;
          if CurrentAttrs.MustUseReason <> '' then
            EnumDecl.MustUseReason := CurrentAttrs.MustUseReason
          else
            EnumDecl.MustUseReason := SectionAttrs.MustUseReason;
          EnumDecl.Derives.AddStrings(CurrentAttrs.Derives);
          EnumDecl.Derives.AddStrings(SectionAttrs.Derives);
          EnumDecl.CfgCondition := EffectiveCfg;
          EnumDecl.HasExplicitVis := ItemHasVis;
          EnumDecl.IsPublic := ItemIsPub;
          AModule.Types.Add(EnumDecl);
        end
        else if Check(tokTrait) then
        begin
          TraitDecl := ParseTraitDecl(TypeName, TLine, TCol);
          TraitDecl.DocComment := TypeDoc;
          TraitDecl.HasExplicitVis := ItemHasVis;
          TraitDecl.IsPublic := ItemIsPub;
          AModule.Traits.Add(TraitDecl);
        end
        else if Check(tokArray) then
        begin
          Advance; // consume 'array'
          if Match(tokOf) then
          begin
            ArrDecl := TASTArrayDecl.Create(TLine, TCol, TypeName, ParseTypeRef);
            ArrDecl.DocComment := TypeDoc;
            ArrDecl.CfgCondition := EffectiveCfg;
            ArrDecl.HasExplicitVis := ItemHasVis;
            ArrDecl.IsPublic := ItemIsPub;
            AModule.Types.Add(ArrDecl);
          end
          else
          begin
            Expect(tokLBracket, 'Expected "[" in array dimensions declaration');
            ArrDecl := TASTArrayDecl.Create(TLine, TCol, TypeName, '');
            ArrDecl.Dims.Add(Expect(tokIntLiteral, 'Expected integer array dimension').Value);
            while Match(tokComma) do
              ArrDecl.Dims.Add(Expect(tokIntLiteral, 'Expected integer array dimension').Value);
            Expect(tokRBracket, 'Expected "]" after array dimensions');
            Expect(tokOf, 'Expected "of" after array dimensions');
            ArrDecl.ElemType := ParseTypeRef;
            ArrDecl.DocComment := TypeDoc;
            ArrDecl.CfgCondition := EffectiveCfg;
            ArrDecl.HasExplicitVis := ItemHasVis;
            ArrDecl.IsPublic := ItemIsPub;
            AModule.Types.Add(ArrDecl);
          end;
        end
        else if Check(tokSet) then
        begin
          Advance; // consume 'set'
          Expect(tokOf, 'Expected "of" after "set"');
          SetDecl := TASTSetDecl.Create(TLine, TCol, TypeName);
          if Match(tokLParen) then
          begin
            while not Check(tokRParen) and not Check(tokEOF) do
            begin
              SetDecl.Variants.Add(TASTEnumVariant.Create(FCurTok.Line, FCurTok.Col, Expect(tokIdentifier, 'Expected set variant identifier').Value));
              if not Match(tokComma) then Break;
            end;
            Expect(tokRParen, 'Expected ")" to close set variants');
          end
          else
            SetDecl.ElemType := ParseTypeRef;
          SetDecl.DocComment := TypeDoc;
          SetDecl.CfgCondition := EffectiveCfg;
          SetDecl.HasExplicitVis := ItemHasVis;
          SetDecl.IsPublic := ItemIsPub;
          AModule.Types.Add(SetDecl);
        end
        else if Check(tokMap) then
        begin
          Advance; // consume 'map'
          Expect(tokLBracket, 'Expected "[" after "map"');
          KeyType := ParseTypeRef();
          Expect(tokRBracket, 'Expected "]" after map key type');
          ValType := ParseTypeRef();
          MapDecl := TASTMapDecl.Create(TLine, TCol, TypeName, KeyType, ValType);
          MapDecl.DocComment := TypeDoc;
          MapDecl.CfgCondition := EffectiveCfg;
          MapDecl.HasExplicitVis := ItemHasVis;
          MapDecl.IsPublic := ItemIsPub;
          AModule.Types.Add(MapDecl);
        end
        else if (Check(tokIntLiteral) or Check(tokCharLiteral)) and (FPeekTok.Kind = tokDotDot) then
        begin
          LowBound := FCurTok.Value;
          Advance;
          Expect(tokDotDot, 'Expected ".." in subrange bounds');
          HighBound := FCurTok.Value;
          Advance;
          if (Length(LowBound) > 0) and (LowBound[1] = '''') then
            BaseType := 'Char'
          else
            BaseType := 'Int32';
          SubDecl := TASTSubrangeDecl.Create(TLine, TCol, TypeName, LowBound, HighBound, BaseType);
          SubDecl.DocComment := TypeDoc;
          SubDecl.CfgCondition := EffectiveCfg;
          SubDecl.HasExplicitVis := ItemHasVis;
          SubDecl.IsPublic := ItemIsPub;
          AModule.Types.Add(SubDecl);
        end
        else if Check(tokLParen) and (not LookaheadIsTupleTypeDecl(AModule)) then
        begin
          Advance; // consume '('
          EnumDecl := TASTEnumDecl.Create(TLine, TCol, TypeName);
          while not Check(tokRParen) and not Check(tokEOF) do
          begin
            EnumDecl.Variants.Add(TASTEnumVariant.Create(FCurTok.Line, FCurTok.Col, Expect(tokIdentifier, 'Expected enum variant name').Value));
            if not Match(tokComma) then Break;
          end;
          EnumDecl.EndLine := FCurTok.Line;
          Expect(tokRParen, 'Expected ")" to close enum variants');
          EnumDecl.DocComment := TypeDoc;
          EnumDecl.Derives.AddStrings(CurrentAttrs.Derives);
          EnumDecl.Derives.AddStrings(SectionAttrs.Derives);
          EnumDecl.CfgCondition := EffectiveCfg;
          EnumDecl.HasExplicitVis := ItemHasVis;
          EnumDecl.IsPublic := ItemIsPub;
          AModule.Types.Add(EnumDecl);
        end
        else
        begin
          IsDistinctAlias := Check(tokIdentifier) and SameText(FCurTok.Value, 'distinct');
          if IsDistinctAlias then Advance;
          AliasTarget := ParseTypeRef();
          AliasDecl := TASTTypeAliasDecl.Create(TLine, TCol, TypeName, AliasTarget);
          AliasDecl.IsDistinct := IsDistinctAlias;
          AliasDecl.IsMustUse := CurrentAttrs.IsMustUse or SectionAttrs.IsMustUse;
          if CurrentAttrs.MustUseReason <> '' then
            AliasDecl.MustUseReason := CurrentAttrs.MustUseReason
          else
            AliasDecl.MustUseReason := SectionAttrs.MustUseReason;
          AliasDecl.DocComment := TypeDoc;
          AliasDecl.CfgCondition := EffectiveCfg;
          AliasDecl.HasExplicitVis := ItemHasVis;
          AliasDecl.IsPublic := ItemIsPub;
          AModule.Types.Add(AliasDecl);
        end;

        ClearAttributes(SectionAttrs);
        Expect(tokSemicolon, 'Expected ";" after type declaration');
      end
      else
      begin
        if ItemHasVis then
        begin
          SectionAttrs.HasVis := ItemHasVis;
          SectionAttrs.IsPublic := ItemIsPub;
        end;
        CopyAttributes(CurrentAttrs, SectionAttrs);
        Break;
      end;
    end;
  finally
    GenParams.Free;
    FreeAttributes(CurrentAttrs);
  end;
end;

procedure TDelSafeParser.ParseTypeSection(AModule: TASTModule);
var
  EmptyAttrs: TParsedAttributes;
begin
  InitAttributes(EmptyAttrs);
  try
    ParseTypeSection(AModule, EmptyAttrs);
  finally
    FreeAttributes(EmptyAttrs);
  end;
end;

function TDelSafeParser.ParseTraitDecl(const AName: string; ALine, ACol: Integer): TASTTraitDecl;
var
  TraitName, TraitDoc: string;
begin
  TraitDoc := FCurTok.DocComment;
  Expect(tokTrait);
  if AName <> '' then
    TraitName := AName
  else
    TraitName := Expect(tokIdentifier, 'Expected trait name identifier').Value;

  Result := TASTTraitDecl.Create(ALine, ACol, TraitName);
  Result.DocComment := TraitDoc;
  try
    while not Check(tokEnd) and not Check(tokEOF) do
    begin
      if Check(tokFunction) or Check(tokProcedure) or Check(tokAsync) then
        Result.Methods.Add(ParseFunction(True))
      else
        raise EDelSafeParserError.Create('Expected "function" or "procedure" in trait declaration', FCurTok.Line, FCurTok.Col);
    end;
    Result.EndLine := FCurTok.Line;
    Expect(tokEnd, 'Expected "end trait;" to close trait');
    Expect(tokTrait, 'Expected "trait" after "end" to close trait');
    if AName = '' then
      Expect(tokSemicolon, 'Expected ";" after "end trait"');
  except
    Result.Free;
    raise;
  end;
end;

function TDelSafeParser.ParseImplDecl: TASTImplDecl;
var
  FirstName, TraitName, TargetName: string;
  ILine, ICol, J: Integer;
  FuncNode: TASTFunction;
  MHasVis, MIsPub: Boolean;
begin
  ILine := FCurTok.Line;
  ICol := FCurTok.Col;
  Expect(tokImpl);
  FirstName := Expect(tokIdentifier, 'Expected trait or type name after "impl"').Value;
  if Match(tokFor) then
  begin
    TraitName := FirstName;
    TargetName := Expect(tokIdentifier, 'Expected type name after "for"').Value;
  end
  else
  begin
    TraitName := '';
    TargetName := FirstName;
  end;

  Result := TASTImplDecl.Create(ILine, ICol, TraitName, TargetName);
  try
    while not Check(tokEnd) and not Check(tokEOF) do
    begin
      MHasVis := False;
      MIsPub := True;
      CheckObsoleteVisibilityModifier;
      if Match(tokPub) then
      begin
        MHasVis := True;
        MIsPub := True;
      end
      else if Match(tokPriv) then
      begin
        MHasVis := True;
        MIsPub := False;
      end;

      if Check(tokFunction) or Check(tokProcedure) or Check(tokAsync) then
      begin
        FuncNode := ParseFunction(False);
        if MHasVis then
        begin
          FuncNode.HasExplicitVis := True;
          FuncNode.IsPublic := MIsPub;
        end;
        for J := 0 to FuncNode.Params.Count - 1 do
        begin
          if SameText(TASTParam(FuncNode.Params[J]).TypeName, 'Self') then
            TASTParam(FuncNode.Params[J]).TypeName := TargetName;
        end;
        if SameText(FuncNode.ReturnType, 'Self') then
          FuncNode.ReturnType := TargetName
        else if Pos('Self', FuncNode.ReturnType) > 0 then
          FuncNode.ReturnType := StringReplace(FuncNode.ReturnType, '<Self>', '<' + TargetName + '>', [rfReplaceAll, rfIgnoreCase]);
        Result.Methods.Add(FuncNode);
      end
      else
        raise EDelSafeParserError.Create('Expected "function" or "procedure" in impl block', FCurTok.Line, FCurTok.Col);
    end;
    Result.EndLine := FCurTok.Line;
    Expect(tokEnd, 'Expected "end impl;" to close impl block');
    Expect(tokImpl, 'Expected "impl" after "end" to close impl block');
    Expect(tokSemicolon, 'Expected ";" after "end impl"');
  except
    Result.Free;
    raise;
  end;
end;

procedure TDelSafeParser.ParseTupleDestruct(IsMut: Boolean; DestList: TASTNodeList; ForcePublic, HasExplicitVis: Boolean);
var
  Names: TStringList;
  VarType, TempName: string;
  InitExpr, ItemExpr: TASTExpr;
  VLine, VCol, I: Integer;
  TempVD, ElemVD: TASTVarDecl;
begin
  VLine := FCurTok.Line;
  VCol := FCurTok.Col;
  Expect(tokLParen, 'Expected "(" in tuple destructuring');
  Names := TStringList.Create;
  try
    if not Check(tokRParen) then
    begin
      repeat
        if Match(tokUnderscore) then
          Names.Add('_')
        else
          Names.Add(Expect(tokIdentifier, 'Expected identifier or "_" in tuple destructuring').Value);
      until not Match(tokComma);
    end;
    if Names.Count < 1 then
      raise EDelSafeParserError.Create('Tuple destructuring pattern cannot be empty', VLine, VCol);
    Expect(tokRParen, 'Expected ")" to close tuple destructuring pattern');

    VarType := '';
    if Match(tokColon) then
      VarType := ParseTypeRef();

    if (not Match(tokAssign)) and (not Match(tokEqual)) then
      raise EDelSafeParserError.Create('Expected ":=" or "=" in tuple destructuring declaration', FCurTok.Line, FCurTok.Col);
    InitExpr := ParseExpr;

    Inc(FTupleTempCounter);
    TempName := '__delsafe_tup_' + IntToStr(FTupleTempCounter);
    TempVD := TASTVarDecl.Create(VLine, VCol, TempName, VarType, InitExpr, False);
    TempVD.ExpectedTupleArity := Names.Count;
    TempVD.HasExplicitVis := HasExplicitVis;
    TempVD.IsPublic := ForcePublic;
    DestList.Add(TempVD);

    for I := 0 to Names.Count - 1 do
    begin
      if Names[I] = '_' then Continue;
      ItemExpr := TASTMemberAccessExpr.Create(VLine, VCol,
        TASTIdentifierExpr.Create(VLine, VCol, TempName), 'item' + IntToStr(I));
      ElemVD := TASTVarDecl.Create(VLine, VCol, Names[I], '', ItemExpr, IsMut);
      ElemVD.HasExplicitVis := HasExplicitVis;
      ElemVD.IsPublic := ForcePublic;
      DestList.Add(ElemVD);
    end;
  finally
    Names.Free;
  end;
end;

procedure TDelSafeParser.ParseVarSection(ALocalVars: TASTNodeList; var SectionAttrs: TParsedAttributes; ForcePublic: Boolean; HasExplicitVis: Boolean);
var
  VarNames: TStringList;
  VarType: string;
  InitExpr, ClonedInit: TASTExpr;
  VLine, VCol, I, EffAlign: Integer;
  IsMut, SecHasVis, SecIsPub, ItemHasVis, ItemIsPub, MatchedItemVis: Boolean;
  EffSection: string;
  VD: TASTVarDecl;
  CurrentAttrs: TParsedAttributes;
begin
  IsMut := Check(tokVar);
  Advance; // consume 'var' or 'let'

  SecHasVis := HasExplicitVis or SectionAttrs.HasVis;
  if HasExplicitVis then
    SecIsPub := ForcePublic
  else if SectionAttrs.HasVis then
    SecIsPub := SectionAttrs.IsPublic
  else
    SecIsPub := ForcePublic;

  VarNames := TStringList.Create;
  InitAttributes(CurrentAttrs);
  try
    while not Check(tokEOF) do
    begin
      ClearAttributes(CurrentAttrs);
      while Check(tokLBracket) or Check(tokAt) do
        ParseAttribute(CurrentAttrs);

      ItemHasVis := SecHasVis;
      ItemIsPub := SecIsPub;
      MatchedItemVis := False;
      CheckObsoleteVisibilityModifier;
      if (Check(tokPub) or Check(tokPriv)) and (FPeekTok.Kind in [tokIdentifier, tokLParen, tokLBracket, tokAt]) then
      begin
        if Match(tokPub) then
        begin
          ItemHasVis := True;
          ItemIsPub := True;
          MatchedItemVis := True;
        end
        else if Match(tokPriv) then
        begin
          ItemHasVis := True;
          ItemIsPub := False;
          MatchedItemVis := True;
        end;
      end;

      if not (Check(tokIdentifier) or Check(tokLParen)) then
      begin
        if MatchedItemVis then
        begin
          SectionAttrs.HasVis := ItemHasVis;
          SectionAttrs.IsPublic := ItemIsPub;
        end;
        CopyAttributes(CurrentAttrs, SectionAttrs);
        Break;
      end;

      if Check(tokLParen) then
      begin
        ParseTupleDestruct(IsMut, ALocalVars, ItemIsPub, ItemHasVis);
        Expect(tokSemicolon, 'Expected ";" after tuple destructuring');
        ClearAttributes(SectionAttrs);
        Continue;
      end;

      VarNames.Clear;
      VLine := FCurTok.Line;
      VCol := FCurTok.Col;
      VarNames.Add(Expect(tokIdentifier).Value);
      while Match(tokComma) do
        VarNames.Add(Expect(tokIdentifier, 'Expected identifier after "," in variable declaration').Value);

      VarType := '';
      if Match(tokColon) then
        VarType := ParseTypeRef();

      InitExpr := nil;
      if Match(tokAssign) or Match(tokEqual) then
        InitExpr := ParseExpr;

      if (VarType = '') and not Assigned(InitExpr) then
        raise EDelSafeParserError.Create('Expected ": <Type>" or ":= <Value>" in variable declaration', FCurTok.Line, FCurTok.Col);

      Expect(tokSemicolon, 'Expected ";" after variable declaration');

      EffAlign := CurrentAttrs.AlignBytes;
      if EffAlign = 0 then EffAlign := SectionAttrs.AlignBytes;
      EffSection := CurrentAttrs.SectionName;
      if EffSection = '' then EffSection := SectionAttrs.SectionName;
      if CurrentAttrs.IsUninit or SectionAttrs.IsUninit then
      begin
        if not IsMut then
          raise EDelSafeParserError.Create('@uninit can only be applied to mutable "var" declarations, not "let"', VLine, VCol);
        if Assigned(InitExpr) then
          raise EDelSafeParserError.Create('@uninit cannot be combined with an initializer expression', VLine, VCol);
      end;

      for I := 0 to VarNames.Count - 1 do
      begin
        if I = 0 then
          ClonedInit := InitExpr
        else if Assigned(InitExpr) then
          ClonedInit := TASTExpr(CloneASTNode(InitExpr))
        else
          ClonedInit := nil;
        VD := TASTVarDecl.Create(VLine, VCol, VarNames[I], VarType, ClonedInit, IsMut);
        VD.HasExplicitVis := ItemHasVis;
        VD.IsPublic := ItemIsPub;
        VD.AlignBytes := EffAlign;
        VD.SectionName := EffSection;
        VD.IsUninit := CurrentAttrs.IsUninit or SectionAttrs.IsUninit;
        ALocalVars.Add(VD);
      end;
      ClearAttributes(SectionAttrs);
    end;
  finally
    FreeAttributes(CurrentAttrs);
    VarNames.Free;
  end;
end;

procedure TDelSafeParser.ParseVarSection(ALocalVars: TASTNodeList; ForcePublic: Boolean; HasExplicitVis: Boolean);
var
  EmptyAttrs: TParsedAttributes;
begin
  InitAttributes(EmptyAttrs);
  try
    ParseVarSection(ALocalVars, EmptyAttrs, ForcePublic, HasExplicitVis);
  finally
    FreeAttributes(EmptyAttrs);
  end;
end;

function TDelSafeParser.ParseFunction(IsSignatureOnly: Boolean; const Attrs: TParsedAttributes; AllowInterfaceContracts: Boolean): TASTFunction;
var
  FuncName, ReturnType, ParamType, FDoc, CloseName: string;
  FLine, FCol, I, PLine, PCol: Integer;
  Ownership: TOwnershipKind;
  IsProc, IsExt, IsAsyncFunc, IsExportFunc, IsCdeclFunc, HasContracts: Boolean;
  FHasVis, FIsPub: Boolean;
  ExtLib, ExtAbi, ExportAbi: string;
  ParamNames: TStringList;

  procedure ParseOptionalContracts;
    function AtContractBoundary: Boolean;
    begin
      Result := Check(tokVar) or Check(tokLet) or Check(tokBegin) or Check(tokEnd) or
                Check(tokFunction) or Check(tokProcedure) or Check(tokType) or Check(tokConst) or
                Check(tokTrait) or Check(tokImplementation) or Check(tokProgram) or Check(tokExtern) or
                Check(tokExport) or Check(tokCdecl) or Check(tokAsync) or Check(tokPub) or Check(tokPriv) or
                Check(tokImpl) or Check(tokSemicolon) or Check(tokAt) or Check(tokLBracket) or
                Check(tokEOF);
    end;
  begin
    if Match(tokContract) or Check(tokRequire) or Check(tokEnsure) then
    begin
      if Match(tokRequire) then
      begin
        while (not Check(tokEnsure)) and (not AtContractBoundary) do
        begin
          Result.Requires.Add(ParseExpr);
          Expect(tokSemicolon, 'Expected ";" after require expression');
        end;
      end;

      if Match(tokEnsure) then
      begin
        while not AtContractBoundary do
        begin
          Result.Ensures.Add(ParseExpr);
          Expect(tokSemicolon, 'Expected ";" after ensure expression');
        end;
      end;
    end;
  end;
begin
  FLine := FCurTok.Line;
  FCol := FCurTok.Col;
  FDoc := FCurTok.DocComment;
  IsExt := False;
  IsAsyncFunc := False;
  IsExportFunc := False;
  IsCdeclFunc := False;
  FHasVis := Attrs.HasVis;
  FIsPub := Attrs.IsPublic;
  ExtLib := '';
  ExtAbi := 'c';
  ExportAbi := 'cdecl';

  CheckObsoleteVisibilityModifier;
  while Check(tokAsync) or Check(tokExtern) or Check(tokExport) or Check(tokCdecl) or Check(tokPub) or Check(tokPriv) do
  begin
    if Match(tokPub) then
    begin
      FHasVis := True;
      FIsPub := True;
      if (FDoc = '') and (FCurTok.DocComment <> '') then
        FDoc := FCurTok.DocComment;
    end
    else if Match(tokPriv) then
    begin
      FHasVis := True;
      FIsPub := False;
      if (FDoc = '') and (FCurTok.DocComment <> '') then
        FDoc := FCurTok.DocComment;
    end
    else if Match(tokAsync) then
    begin
      IsAsyncFunc := True;
      if (FDoc = '') and (FCurTok.DocComment <> '') then
        FDoc := FCurTok.DocComment;
    end
    else if Match(tokCdecl) then
      raise EDelSafeParserError.Create('Keyword "cdecl" is no longer supported; use "extern c function/procedure ..." (or "export extern c ...") instead', FCurTok.Line, FCurTok.Col)
    else if Match(tokExport) then
    begin
      IsExportFunc := True;
      if (FDoc = '') and (FCurTok.DocComment <> '') then
        FDoc := FCurTok.DocComment;
      if Match(tokCdecl) or (Check(tokIdentifier) and SameText(FCurTok.Value, 'cdecl')) then
        raise EDelSafeParserError.Create('Keyword "export cdecl" is no longer supported; use "export extern c" instead', FCurTok.Line, FCurTok.Col)
      else if Check(tokExtern) and (FPeekTok.Kind = tokIdentifier) and SameText(FPeekTok.Value, 'c') then
      begin
        Advance; // consume 'extern'
        Advance; // consume 'c'
        IsCdeclFunc := True;
        ExportAbi := 'cdecl';
      end
      else if Check(tokIdentifier) and SameText(FCurTok.Value, 'stdcall') then
      begin
        Advance;
        ExportAbi := 'stdcall';
      end
      else
        IsCdeclFunc := True;
    end
    else if Match(tokExtern) then
    begin
      IsExt := True;
      if (FDoc = '') and (FCurTok.DocComment <> '') then
        FDoc := FCurTok.DocComment;
      if Match(tokPascal) then
        ExtAbi := 'pascal'
      else if Match(tokAsm) then
        ExtAbi := 'asm'
      else if Check(tokIdentifier) and SameText(FCurTok.Value, 'c') then
      begin
        Advance;
        ExtAbi := 'c';
      end;

      if Check(tokStringLiteral) then
        ExtLib := Expect(tokStringLiteral).Value;
    end;
  end;

  if (FDoc = '') and (FCurTok.DocComment <> '') then
    FDoc := FCurTok.DocComment;

  IsProc := Match(tokProcedure);
  if not IsProc then
    Expect(tokFunction, 'Expected "function" or "procedure"');
  if Check(tokMap) then
  begin
    FuncName := FCurTok.Value;
    Advance;
  end
  else
    FuncName := Expect(tokIdentifier, 'Expected routine name').Value;

  Result := TASTFunction.Create(FLine, FCol, FuncName, '');
  Result.IsProcedure := IsProc;
  Result.DocComment := FDoc;
  Result.IsAsync := IsAsyncFunc;
  Result.IsExtern := IsExt;
  Result.IsExport := IsExportFunc;
  Result.IsCdecl := IsCdeclFunc;
  Result.IsNoReturn := Attrs.IsNoReturn;
  Result.IsNaked := Attrs.IsNaked;
  Result.ExternLib := ExtLib;
  Result.ExternAbi := ExtAbi;
  Result.ExportAbi := ExportAbi;
  Result.InlineMode := Attrs.InlineMode;
  Result.IsCold := Attrs.IsCold;
  Result.IsMustUse := Attrs.IsMustUse;
  Result.MustUseReason := Attrs.MustUseReason;
  Result.AlignBytes := Attrs.AlignBytes;
  Result.SectionName := Attrs.SectionName;
  Result.LinkName := Attrs.LinkName;
  Result.CfgCondition := Attrs.CfgCondition;
  if Assigned(Attrs.LintAllows) then
    Result.LintAllows.AddStrings(Attrs.LintAllows);
  Result.HasExplicitVis := FHasVis;
  Result.IsPublic := FIsPub;
  ParamNames := TStringList.Create;
  try
    // Generic parameters with optional trait bounds: function F<T, U: Printable>(...)
    if Match(tokLess) then
    begin
      repeat
        Result.GenericParams.Add(Expect(tokIdentifier, 'Expected generic parameter name').Value);
        if Match(tokColon) then
          Result.TraitBounds.Add(Expect(tokIdentifier, 'Expected trait name in bound').Value)
        else
          Result.TraitBounds.Add('');
      until not Match(tokComma);
      Expect(tokGreater, 'Expected ">" to close generic parameters');
      if Result.GenericParams.Count > 0 then
      begin
        Result.GenericParam := Result.GenericParams[0];
        Result.TraitBound := Result.TraitBounds[0];
      end;
    end;

    // Optional parentheses when there are no parameters
    if Match(tokLParen) then
    begin
      if not Check(tokRParen) then
      begin
        repeat
          if Match(tokEllipsis) then
          begin
            Result.IsVariadic := True;
            Break;
          end;
          Ownership := owNone;
          if Match(tokTake) then
            Ownership := owTake
          else if Match(tokBorrow) then
            Ownership := owBorrow
          else if Match(tokMut) then
          begin
            Expect(tokBorrow, 'Expected "borrow" after "mut"');
            Ownership := owMutBorrow;
          end
          else if Check(tokIdentifier) and SameText(FCurTok.Value, 'out') and (FPeekTok.Kind = tokIdentifier) then
          begin
            Advance;
            Ownership := owOut;
          end;

          ParamNames.Clear;
          PLine := FCurTok.Line;
          PCol := FCurTok.Col;
          ParamNames.Add(Expect(tokIdentifier, 'Expected parameter name').Value);
          while Match(tokComma) do
            ParamNames.Add(Expect(tokIdentifier, 'Expected parameter name after ","').Value);

          if Match(tokColon) then
            ParamType := ParseTypeRef
          else if (ParamNames.Count = 1) and SameText(ParamNames[0], 'self') then
            ParamType := 'Self'
          else
            raise EDelSafeParserError.Create('Expected ":" after parameter name', FCurTok.Line, FCurTok.Col);

          for I := 0 to ParamNames.Count - 1 do
            Result.Params.Add(TASTParam.Create(PLine, PCol, ParamNames[I], ParamType, Ownership));
        until (not Match(tokSemicolon)) and (not Match(tokComma));
      end;
      Expect(tokRParen, 'Expected ")" to close parameters');
    end;

    // Return clause (hard cutover: procedure has no return; function requires "return <Type>")
    if IsProc then
    begin
      if Check(tokReturn) or Check(tokColon) then
        raise EDelSafeParserError.Create('Procedures cannot have a return type; use "function ... return <Type>"', FCurTok.Line, FCurTok.Col);
      Result.ReturnType := 'Void';
    end
    else
    begin
      if Check(tokColon) then
        raise EDelSafeParserError.Create('Legacy ": Type" syntax removed. Use "return <Type>" in function declaration', FCurTok.Line, FCurTok.Col);
      Expect(tokReturn, 'Expected "return <Type>" after function parameters');
      ReturnType := ParseTypeRef;
      if SameText(ReturnType, 'Void') then
        raise EDelSafeParserError.Create('Functions cannot return "Void". Use "procedure"', FCurTok.Line, FCurTok.Col);
      Result.ReturnType := ReturnType;
    end;

    // Optional modifiers after return/signature (on the same line): export; cdecl; stdcall;
    while Check(tokExport) or Check(tokCdecl) or
          (Check(tokIdentifier) and (SameText(FCurTok.Value, 'export') or SameText(FCurTok.Value, 'cdecl') or SameText(FCurTok.Value, 'stdcall'))) or
          (Check(tokSemicolon) and (FPeekTok.Line = FCurTok.Line) and ((FPeekTok.Kind in [tokExport, tokCdecl]) or
            ((FPeekTok.Kind = tokIdentifier) and (SameText(FPeekTok.Value, 'export') or SameText(FPeekTok.Value, 'cdecl') or SameText(FPeekTok.Value, 'stdcall'))))) do
    begin
      if Match(tokSemicolon) then
        Continue
      else if Match(tokExport) or (Check(tokIdentifier) and SameText(FCurTok.Value, 'export')) then
      begin
        if not Match(tokExport) then Advance;
        Result.IsExport := True;
        Result.IsCdecl := True;
      end
      else if Match(tokCdecl) or (Check(tokIdentifier) and SameText(FCurTok.Value, 'cdecl')) then
        raise EDelSafeParserError.Create('Trailing "cdecl" modifier is no longer supported; prefix the routine with "extern c" or "export extern c"', FCurTok.Line, FCurTok.Col)
      else if Check(tokIdentifier) and SameText(FCurTok.Value, 'stdcall') then
      begin
        Advance;
        Result.ExportAbi := 'stdcall';
      end;
    end;

    // DelSafe-implemented C-ABI callback/export: `extern c function/procedure ... is ... end`
    if IsExt and (ExtAbi = 'c') and (ExtLib = '') and
       ((not IsSignatureOnly and Check(tokIs)) or (IsExportFunc and not Check(tokSemicolon))) then
    begin
      IsExt := False;
      Result.IsExtern := False;
      Result.IsCdecl := True;
      Result.ExportAbi := 'cdecl';
    end;

    // If extern, it has no "is" or body (may have contract before ";")
    if IsExt then
    begin
      if Check(tokContract) or Check(tokRequire) or Check(tokEnsure) then
        ParseOptionalContracts;
      if Check(tokSemicolon) then
        Match(tokSemicolon);
      Result.EndLine := FCurTok.Line;
      Exit;
    end;

    // If signature (trait or unit interface section)
    if IsSignatureOnly then
    begin
      if AllowInterfaceContracts then
      begin
        HasContracts := Check(tokContract) or Check(tokRequire) or Check(tokEnsure);
        if HasContracts then
          ParseOptionalContracts
        else
        begin
          Expect(tokSemicolon, 'Expected ";" after signature in interface section');
          if Check(tokContract) or Check(tokRequire) or Check(tokEnsure) then
            ParseOptionalContracts;
        end;
      end
      else
        Expect(tokSemicolon, 'Expected ";" after trait method signature');
      Result.EndLine := FCurTok.Line;
      Exit;
    end;

    // Full Ada-style definition: ... is [contract] [var/let] begin ... end Name;
    Expect(tokIs, Format('Expected "is" in definition of "%s"', [FuncName]));

    ParseOptionalContracts;

    // Local Variables
    while Check(tokVar) or Check(tokLet) do
      ParseVarSection(Result.LocalVars);

    // Body begin...end <Name>;
    Expect(tokBegin, 'Expected "begin" to start routine body');
    while not Check(tokEnd) and not Check(tokEOF) do
    begin
      Result.Body.Add(ParseStatement);
      Expect(tokSemicolon, 'Expected ";" after statement');
    end;
    Result.EndLine := FCurTok.Line;
    Expect(tokEnd, Format('Expected "end %s;" to close routine', [FuncName]));
    if Check(tokMap) then
    begin
      CloseName := FCurTok.Value;
      Advance;
    end
    else
      CloseName := Expect(tokIdentifier, Format('Expected name "%s" after "end"', [FuncName])).Value;
    if not SameText(CloseName, FuncName) then
      raise EDelSafeParserError.Create(Format('Mismatched closing name: expected "end %s;", but found "end %s"', [FuncName, CloseName]), FCurTok.Line, FCurTok.Col);
    Expect(tokSemicolon, Format('Expected ";" after "end %s"', [FuncName]));
  except
    ParamNames.Free;
    Result.Free;
    raise;
  end;
  ParamNames.Free;
end;

function TDelSafeParser.ParseFunction(IsSignatureOnly: Boolean; AllowInterfaceContracts: Boolean): TASTFunction;
var
  EmptyAttrs: TParsedAttributes;
begin
  InitAttributes(EmptyAttrs);
  try
    Result := ParseFunction(IsSignatureOnly, EmptyAttrs, AllowInterfaceContracts);
  finally
    FreeAttributes(EmptyAttrs);
  end;
end;

function TDelSafeParser.ParseProgramBlock(const AModuleName: string): TASTProgramBlock;
var
  ProgName, CloseMod: string;
  PLine, PCol: Integer;
begin
  PLine := FCurTok.Line;
  PCol := FCurTok.Col;
  Expect(tokProgram);
  ProgName := Expect(tokIdentifier, 'Expected "Main" after "program" keyword').Value;
  if not SameText(ProgName, 'Main') then
    raise EDelSafeParserError.CreateFmt('Error E0002: The executable block must be "program Main;", but found "program %s;" at line %d, column %d', [ProgName, PLine, PCol]);
  Expect(tokSemicolon, 'Expected ";" after "program Main" declaration');

  Result := TASTProgramBlock.Create(PLine, PCol, ProgName);
  try
    while Check(tokVar) or Check(tokLet) do
      ParseVarSection(Result.LocalVars);

    Expect(tokBegin, 'Expected "begin" to start program block');
    while not Check(tokEnd) and not Check(tokEOF) do
    begin
      Result.Body.Add(ParseStatement);
      Expect(tokSemicolon, 'Expected ";" after statement');
    end;
    Result.EndLine := FCurTok.Line;
    Expect(tokEnd, Format('Expected "end %s." to end program', [AModuleName]));
    CloseMod := Expect(tokIdentifier, Format('Expected module name "%s" after "end"', [AModuleName])).Value;
    if not SameText(CloseMod, AModuleName) then
      raise EDelSafeParserError.Create(Format('Mismatched module closing: expected "end %s.", but found "end %s."', [AModuleName, CloseMod]), FCurTok.Line, FCurTok.Col);
    Expect(tokDot, Format('Expected "." after "end %s"', [AModuleName]));
  except
    Result.Free;
    raise;
  end;
end;

function TDelSafeParser.ParseIfStmt(RequireClosingEnd: Boolean): TASTIfStmt;
var
  Cond: TASTExpr;
  ILine, ICol, ElseLine: Integer;
begin
  ILine := FCurTok.Line;
  ICol := FCurTok.Col;
  Expect(tokIf);
  Cond := ParseExpr;
  Expect(tokThen, 'Expected "then" after if condition');

  Result := TASTIfStmt.Create(ILine, ICol, Cond);
  try
    while not Check(tokElse) and not Check(tokEnd) and not Check(tokEOF) do
    begin
      Result.ThenBranch.Add(ParseStatement);
      Expect(tokSemicolon, 'Expected ";" after statement in then branch');
    end;

    if Check(tokElse) then
    begin
      ElseLine := FCurTok.Line;
      Advance;
      if Check(tokIf) and (FCurTok.Line = ElseLine) then
      begin
        // Flattened "else if ... then ..." chain: "end if;" closes only the outermost if
        Result.ElseBranch.Add(ParseIfStmt(False));
      end
      else
      begin
        while not Check(tokEnd) and not Check(tokEOF) do
        begin
          Result.ElseBranch.Add(ParseStatement);
          Expect(tokSemicolon, 'Expected ";" after statement in else branch');
        end;
      end;
    end;

    if RequireClosingEnd then
    begin
      Expect(tokEnd, 'Expected "end if;" to close if');
      Expect(tokIf, 'Expected "if" after "end" to close if');
    end;
  except
    Result.Free;
    raise;
  end;
end;

function TDelSafeParser.ParseWhileStmt: TASTWhileStmt;
var
  Cond: TASTExpr;
  WLine, WCol: Integer;
begin
  WLine := FCurTok.Line;
  WCol := FCurTok.Col;
  Expect(tokWhile);
  Cond := ParseExpr;
  Expect(tokDo, 'Expected "do" after while condition');

  Result := TASTWhileStmt.Create(WLine, WCol, Cond);
  try
    while not Check(tokEnd) and not Check(tokEOF) do
    begin
      Result.Body.Add(ParseStatement);
      Expect(tokSemicolon, 'Expected ";" after while statement');
    end;
    Expect(tokEnd, 'Expected "end while;" to close while');
    Expect(tokWhile, 'Expected "while" after "end" to close while');
  except
    Result.Free;
    raise;
  end;
end;

function TDelSafeParser.ParseForStmt: TASTForStmt;
var
  VarName, ValVarName: string;
  StartExpr, EndExpr, ColExpr: TASTExpr;
  FLine, FCol: Integer;
  IsDownTo: Boolean;
begin
  FLine := FCurTok.Line;
  FCol := FCurTok.Col;
  Expect(tokFor);
  VarName := Expect(tokIdentifier, 'Expected for loop counter variable name').Value;
  ValVarName := '';
  if Match(tokComma) then
    ValVarName := Expect(tokIdentifier, 'Expected value identifier after "," in for..in loop').Value;

  if Match(tokIn) then
  begin
    ColExpr := ParseExpr;
    Expect(tokDo, 'Expected "do" after collection in for..in loop');
    Result := TASTForStmt.Create(FLine, FCol, VarName, nil, nil, False);
    Result.ValVarName := ValVarName;
    Result.CollectionExpr := ColExpr;
    try
      while not Check(tokEnd) and not Check(tokEOF) do
      begin
        Result.Body.Add(ParseStatement);
        Expect(tokSemicolon, 'Expected ";" after for statement');
      end;
      Expect(tokEnd, 'Expected "end for;" to close for');
      Expect(tokFor, 'Expected "for" after "end" to close for');
    except
      Result.Free;
      raise;
    end;
    Exit;
  end;

  if ValVarName <> '' then
    raise EDelSafeParserError.Create('Expected "in" after key, value pair in for..in loop', FCurTok.Line, FCurTok.Col);

  Expect(tokAssign, 'Expected ":=" or "in" after variable name in for');
  StartExpr := ParseExpr;
  IsDownTo := False;
  if Match(tokTo) then
    IsDownTo := False
  else if Match(tokDownto) then
    IsDownTo := True
  else
    raise EDelSafeParserError.CreateFmt('Expected "to" or "downto" in for loop at line %d, column %d', [FCurTok.Line, FCurTok.Col]);

  EndExpr := ParseExpr;
  Expect(tokDo, 'Expected "do" after for loop bounds');

  Result := TASTForStmt.Create(FLine, FCol, VarName, StartExpr, EndExpr, IsDownTo);
  try
    while not Check(tokEnd) and not Check(tokEOF) do
    begin
      Result.Body.Add(ParseStatement);
      Expect(tokSemicolon, 'Expected ";" after for statement');
    end;
    Expect(tokEnd, 'Expected "end for;" to close for');
    Expect(tokFor, 'Expected "for" after "end" to close for');
  except
    Result.Free;
    raise;
  end;
end;

function TDelSafeParser.ParseRepeatStmt: TASTRepeatStmt;
var
  RLine, RCol: Integer;
  Cond: TASTExpr;
begin
  RLine := FCurTok.Line;
  RCol := FCurTok.Col;
  Expect(tokRepeat);
  Result := TASTRepeatStmt.Create(RLine, RCol, nil);
  try
    while not Check(tokUntil) and not Check(tokEOF) do
    begin
      Result.Body.Add(ParseStatement);
      Expect(tokSemicolon, 'Expected ";" after statement in repeat block');
    end;
    Expect(tokUntil, 'Expected "until" to close repeat block');
    Cond := ParseExpr;
    Result.Condition := Cond;
  except
    Result.Free;
    raise;
  end;
end;

function TDelSafeParser.IsShorthandMatchCaseStart(AllowBareLet: Boolean): Boolean;
var
  S: TParserState;
  TmpCase: TASTMatchCase;
begin
  if Check(tokCase) then Exit(True);
  if Check(tokEnd) or Check(tokEOF) then Exit(False);
  if AllowBareLet and Check(tokLet) then Exit(True);
  if Check(tokUnderscore) or Check(tokIntLiteral) or Check(tokStringLiteral) or
     Check(tokCharLiteral) or Check(tokTrue) or Check(tokFalse) then
    Exit(True);
  if Check(tokMinus) and (FPeekTok.Kind = tokIntLiteral) then
    Exit(True);
  if Check(tokIdentifier) and
     ((FPeekTok.Kind = tokColon) or (FPeekTok.Kind = tokComma) or
      (FPeekTok.Kind = tokDot) or (FPeekTok.Kind = tokDotDot) or (FPeekTok.Kind = tokLParen) or
      (FPeekTok.Kind = tokIf)) then
  begin
    // Disambiguate statements such as `PrintLn("OK");` or `obj.Run();` from
    // shorthand case patterns such as `Some(let v):` or `Mode.Fast:` by
    // speculatively parsing a full case head (pattern + optional guard + ":").
    S := SaveParserState;
    try
      try
        TmpCase := ParseMatchCaseHead;
        TmpCase.Free;
        Result := True;
      except
        Result := False;
      end;
    finally
      RestoreParserState(S);
    end;
    Exit;
  end;
  Result := False;
end;

function TDelSafeParser.ParseSingleMatchPatternItem: string;
var
  HiVal: string;
begin
  if Match(tokUnderscore) then
    Result := '_'
  else if Check(tokIntLiteral) then
  begin
    Result := FCurTok.Value;
    Advance;
  end
  else if Match(tokMinus) then
    Result := '-' + Expect(tokIntLiteral, 'Expected integer literal after "-" in case').Value
  else if Check(tokStringLiteral) then
  begin
    Result := '"' + FCurTok.Value + '"';
    Advance;
  end
  else if Check(tokCharLiteral) then
  begin
    Result := '''' + FCurTok.Value + '''';
    Advance;
  end
  else if Match(tokTrue) then
    Result := 'true'
  else if Match(tokFalse) then
    Result := 'false'
  else
  begin
    Result := Expect(tokIdentifier, 'Expected pattern in case').Value;
    if Match(tokDot) then
      Result := Result + '.' + Expect(tokIdentifier).Value;
  end;

  if Match(tokDotDot) then
  begin
    if Check(tokIntLiteral) then
    begin
      HiVal := FCurTok.Value;
      Advance;
    end
    else if Match(tokMinus) then
      HiVal := '-' + Expect(tokIntLiteral, 'Expected integer literal after "-" in range').Value
    else if Check(tokCharLiteral) then
    begin
      HiVal := '''' + FCurTok.Value + '''';
      Advance;
    end
    else
    begin
      HiVal := Expect(tokIdentifier, 'Expected upper range bound in case').Value;
      if Match(tokDot) then
        HiVal := HiVal + '.' + Expect(tokIdentifier).Value;
    end;
    Result := Result + '..' + HiVal;
  end;
end;

function TDelSafeParser.ParseMatchCaseHead: TASTMatchCase;
var
  PatternNode: TASTPattern;
  PatVal, SubVal, ArgBind: string;
  IsLet: Boolean;
  PLine, PCol: Integer;
begin
  PLine := FCurTok.Line;
  PCol := FCurTok.Col;
  SubVal := '';
  IsLet := False;

  if Match(tokLet) then
  begin
    PatVal := '_';
    SubVal := Expect(tokIdentifier, 'Expected identifier after "let" in case pattern').Value;
    IsLet := True;
    PatternNode := TASTPattern.Create(PLine, PCol, PatVal, SubVal, IsLet);
  end
  else
  begin
    PatVal := ParseSingleMatchPatternItem;
    PatternNode := TASTPattern.Create(PLine, PCol, PatVal, '', False);
    if Match(tokLParen) then
    begin
      if not Check(tokRParen) then
      begin
        repeat
          ArgBind := '';
          if Match(tokLet) then
          begin
            IsLet := True;
            ArgBind := Expect(tokIdentifier, 'Expected identifier after "let" in match pattern').Value;
          end
          else if Match(tokUnderscore) then
            ArgBind := '_'
          else if Check(tokIntLiteral) or Check(tokStringLiteral) or Check(tokCharLiteral) then
          begin
            ArgBind := FCurTok.Value;
            Advance;
          end
          else if Match(tokTrue) then
            ArgBind := 'true'
          else if Match(tokFalse) then
            ArgBind := 'false'
          else if Check(tokIdentifier) then
          begin
            if FPeekTok.Kind = tokDot then
              ArgBind := Expect(tokIdentifier).Value
            else
              raise EDelSafeParserError.Create(Format('Match pattern binding "%s" requires explicit "let" (use "%s(let %s)" or "_" to ignore)',
                [FCurTok.Value, PatVal, FCurTok.Value]), FCurTok.Line, FCurTok.Col);
          end;

          if Match(tokDot) then
            ArgBind := ArgBind + '.' + Expect(tokIdentifier).Value;

          PatternNode.Bindings.Add(ArgBind);
        until not Match(tokComma);
      end;
      PatternNode.IsLet := IsLet;
      if PatternNode.Bindings.Count > 0 then
        PatternNode.SubPattern := PatternNode.Bindings[0];
      Expect(tokRParen, 'Expected ")" after pattern argument');
    end;

    while Match(tokComma) do
      PatternNode.Items.Add(ParseSingleMatchPatternItem);
  end;

  Result := TASTMatchCase.Create(PLine, PCol, PatternNode);
  try
    if Check(tokIdentifier) and SameText(FCurTok.Value, 'when') then
      raise EDelSafeParserError.Create('Match guard "when" is no longer supported; use "if" instead', FCurTok.Line, FCurTok.Col);
    if Match(tokIf) then
      Result.Guard := ParseExpr;

    if Match(tokFatArrow) then
      raise EDelSafeParserError.Create('"=>" is no longer used in match arms; use Delphi-style ":" instead', FCurTok.Line, FCurTok.Col);
    Expect(tokColon, 'Expected ":" after match case pattern');
  except
    Result.Free;
    raise;
  end;
end;

function TDelSafeParser.ParseMatchStmt: TASTMatchStmt;
var
  MatchExpr: TASTExpr;
  CaseNode: TASTMatchCase;
  UseCaseKeyword: Boolean;
  MLine, MCol: Integer;
begin
  MLine := FCurTok.Line;
  MCol := FCurTok.Col;
  Expect(tokMatch);
  MatchExpr := ParseExpr;
  if Match(tokWith) then
    raise EDelSafeParserError.Create('"match ... with" is no longer supported; use "match <expr> do" instead', FCurTok.Line, FCurTok.Col);
  Expect(tokDo, 'Expected "do" after match expression');

  Result := TASTMatchStmt.Create(MLine, MCol, MatchExpr);
  try
    UseCaseKeyword := Check(tokCase);
    while (UseCaseKeyword and Match(tokCase)) or ((not UseCaseKeyword) and IsShorthandMatchCaseStart(False)) do
    begin
      CaseNode := ParseMatchCaseHead;
      Result.Cases.Add(CaseNode);

      if Check(tokBegin) then
        raise EDelSafeParserError.Create('Optional "begin ... end;" blocks are not supported in match arms; write statements directly under the arm', FCurTok.Line, FCurTok.Col);

      while ((UseCaseKeyword and not Check(tokCase)) or ((not UseCaseKeyword) and not IsShorthandMatchCaseStart(False))) and
            not Check(tokEnd) and not Check(tokEOF) do
      begin
        CaseNode.Body.Add(ParseStatement);
        Expect(tokSemicolon, 'Expected ";" after case statement');
      end;
    end;
    Expect(tokEnd, 'Expected "end match;" to close match');
    Expect(tokMatch, 'Expected "match" after "end" to close match');
  except
    Result.Free;
    raise;
  end;
end;

function TDelSafeParser.ParseMatchExpr: TASTMatchExpr;
var
  TargetExpr: TASTExpr;
  CaseNode: TASTMatchCase;
  UseCaseKeyword: Boolean;
  MLine, MCol: Integer;
begin
  MLine := FCurTok.Line;
  MCol := FCurTok.Col;
  Expect(tokMatch);
  TargetExpr := ParseExpr;
  if Match(tokWith) then
    raise EDelSafeParserError.Create('"match ... with" is no longer supported; use "match <expr> do" instead', FCurTok.Line, FCurTok.Col);
  Expect(tokDo, 'Expected "do" after match expression');

  Result := TASTMatchExpr.Create(MLine, MCol, TargetExpr);
  try
    UseCaseKeyword := Check(tokCase);
    while Check(tokCase) or ((not UseCaseKeyword) and IsShorthandMatchCaseStart(True)) do
    begin
      if Check(tokCase) then
      begin
        UseCaseKeyword := True;
        Advance;
      end;
      CaseNode := ParseMatchCaseHead;
      Result.Cases.Add(CaseNode);
      CaseNode.ValueExpr := ParseExpr;
      if Match(tokComma) then
        raise EDelSafeParserError.Create('Use ";" instead of "," to terminate match expression arms', FCurTok.Line, FCurTok.Col);
      Expect(tokSemicolon, 'Expected ";" after match expression arm');
    end;
    Expect(tokEnd, 'Expected "end match" to close match expression');
    Expect(tokMatch, 'Expected "match" after "end" to close match expression');
  except
    Result.Free;
    raise;
  end;
end;

function TDelSafeParser.ParseReturnStmt: TASTReturnStmt;
var
  RetExpr: TASTExpr;
  RLine, RCol: Integer;
begin
  RLine := FCurTok.Line;
  RCol := FCurTok.Col;
  Expect(tokReturn);
  RetExpr := nil;
  if not Check(tokSemicolon) and not Check(tokEnd) then
    RetExpr := ParseExpr;
  Result := TASTReturnStmt.Create(RLine, RCol, RetExpr);
end;

function TDelSafeParser.ParseAsmStmt: TASTStmt;
var
  AsmTok: TToken;
begin
  AsmTok := Expect(tokAsm);
  Result := TASTAsmStmt.Create(AsmTok.Line, AsmTok.Col, AsmTok.Value);
  Expect(tokEnd, 'Expected "end asm;" to close asm block');
  Expect(tokAsm, 'Expected "asm" after "end" to close asm block');
end;

function TDelSafeParser.ParseDeferStmt: TASTDeferStmt;
var
  DLine, DCol: Integer;
  IsErr: Boolean;
begin
  DLine := FCurTok.Line;
  DCol := FCurTok.Col;
  IsErr := Check(tokErrDefer);
  if IsErr then
    Expect(tokErrDefer)
  else
    Expect(tokDefer);
  Result := TASTDeferStmt.Create(DLine, DCol, ParseStatement, IsErr);
end;

function TDelSafeParser.ParseTryStmt: TASTTryStmt;
var
  TLine, TCol: Integer;
begin
  TLine := FCurTok.Line;
  TCol := FCurTok.Col;
  Expect(tokTry);
  Result := TASTTryStmt.Create(TLine, TCol);
  try
    while not Check(tokExcept) and not Check(tokEnd) and not Check(tokEOF) do
    begin
      Result.TryBody.Add(ParseStatement);
      Expect(tokSemicolon, 'Expected ";" after statement in try block');
    end;
    Expect(tokExcept, 'Expected "except" in try..except block');
    while not Check(tokEnd) and not Check(tokEOF) do
    begin
      Result.ExceptBody.Add(ParseStatement);
      Expect(tokSemicolon, 'Expected ";" after statement in except block');
    end;
    Expect(tokEnd, 'Expected "end try;" to close try..except block');
    Expect(tokTry, 'Expected "try" after "end" to close try..except block');
  except
    Result.Free;
    raise;
  end;
end;

function TDelSafeParser.ParseRaiseStmt: TASTRaiseStmt;
var
  RLine, RCol: Integer;
begin
  RLine := FCurTok.Line;
  RCol := FCurTok.Col;
  Expect(tokRaise);
  Result := TASTRaiseStmt.Create(RLine, RCol, ParseExpr);
end;

function TDelSafeParser.ParseUnsafeStmt: TASTUnsafeStmt;
var
  ULine, UCol: Integer;
begin
  ULine := FCurTok.Line;
  UCol := FCurTok.Col;
  Expect(tokUnsafe);
  Result := TASTUnsafeStmt.Create(ULine, UCol);
  try
    while not Check(tokEnd) and not Check(tokEOF) do
    begin
      Result.Body.Add(ParseStatement);
      Expect(tokSemicolon, 'Expected ";" after statement in unsafe block');
    end;
    Expect(tokEnd, 'Expected "end unsafe;" to close unsafe block');
    Expect(tokUnsafe, 'Expected "unsafe" after "end" to close unsafe block');
  except
    Result.Free;
    raise;
  end;
end;

function TDelSafeParser.ParseInlineVarStmt(AIsUninit: Boolean): TASTVarDeclStmt;
var
  VarNames: TStringList;
  VarType: string;
  InitExpr, ClonedInit: TASTExpr;
  VLine, VCol, I: Integer;
  IsMut: Boolean;
  VD: TASTVarDecl;
begin
  VLine := FCurTok.Line;
  VCol := FCurTok.Col;
  IsMut := Check(tokVar);
  Advance; // consume 'var' or 'let'

  if AIsUninit and (not IsMut) then
    raise EDelSafeParserError.Create('@uninit can only be applied to mutable "var" declarations, not "let"', VLine, VCol);

  Result := TASTVarDeclStmt.Create(VLine, VCol);
  if Check(tokLParen) then
  begin
    try
      if AIsUninit then
        raise EDelSafeParserError.Create('@uninit cannot be applied to tuple destructuring', VLine, VCol);
      ParseTupleDestruct(IsMut, Result.Decls, True, False);
    except
      Result.Free;
      raise;
    end;
    Exit;
  end;

  VarNames := TStringList.Create;
  try
    try
      VarNames.Add(Expect(tokIdentifier, 'Expected variable name after "var" or "let"').Value);
      while Match(tokComma) do
        VarNames.Add(Expect(tokIdentifier, 'Expected identifier after "," in variable declaration').Value);

      VarType := '';
      if Match(tokColon) then
        VarType := ParseTypeRef();

      InitExpr := nil;
      if Match(tokAssign) or Match(tokEqual) then
        InitExpr := ParseExpr;

      if AIsUninit and Assigned(InitExpr) then
        raise EDelSafeParserError.Create('@uninit cannot be combined with an initializer expression', VLine, VCol);

      if (VarType = '') and not Assigned(InitExpr) then
        raise EDelSafeParserError.Create('Expected ": <Type>" or ":= <Value>" in variable declaration', FCurTok.Line, FCurTok.Col);

      for I := 0 to VarNames.Count - 1 do
      begin
        if I = 0 then
          ClonedInit := InitExpr
        else if Assigned(InitExpr) then
          ClonedInit := TASTExpr(CloneASTNode(InitExpr))
        else
          ClonedInit := nil;
        VD := TASTVarDecl.Create(VLine, VCol, VarNames[I], VarType, ClonedInit, IsMut);
        VD.IsUninit := AIsUninit;
        Result.Decls.Add(VD);
      end;
    except
      Result.Free;
      raise;
    end;
  finally
    VarNames.Free;
  end;
end;

function TDelSafeParser.ParseAssignOrCallStmt: TASTStmt;
var
  Expr: TASTExpr;
  TargetExpr: TASTExpr;
  OpStr: string;
begin
  if Check(tokUnderscore) and (FPeekTok.Kind = tokAssign) then
  begin
    TargetExpr := TASTIdentifierExpr.Create(FCurTok.Line, FCurTok.Col, '_');
    Advance; // consume '_'
    Advance; // consume ':='
    Expr := ParseExpr;
    Result := TASTAssignStmt.Create(TargetExpr.Line, TargetExpr.Col, TargetExpr, Expr);
    Exit;
  end;
  Expr := ParseExpr;
  if Match(tokAssign) then
  begin
    TargetExpr := Expr;
    Result := TASTAssignStmt.Create(TargetExpr.Line, TargetExpr.Col, TargetExpr, ParseExpr);
  end
  else if Check(tokPlusAssign) or Check(tokMinusAssign) or Check(tokStarAssign) or
          Check(tokSlashAssign) or Check(tokModAssign) or Check(tokBitAndAssign) or
          Check(tokBitOrAssign) or Check(tokBitXorAssign) or Check(tokShlAssign) or
          Check(tokShrAssign) then
  begin
    if Check(tokPlusAssign) then OpStr := '+'
    else if Check(tokMinusAssign) then OpStr := '-'
    else if Check(tokStarAssign) then OpStr := '*'
    else if Check(tokSlashAssign) then OpStr := '/'
    else if Check(tokModAssign) then OpStr := 'mod'
    else if Check(tokBitAndAssign) then OpStr := 'and'
    else if Check(tokBitOrAssign) then OpStr := 'or'
    else if Check(tokBitXorAssign) then OpStr := 'xor'
    else if Check(tokShlAssign) then OpStr := 'shl'
    else OpStr := 'shr';
    Advance;
    TargetExpr := Expr;
    Result := TASTAssignStmt.Create(TargetExpr.Line, TargetExpr.Col, TargetExpr,
      TASTBinaryExpr.Create(TargetExpr.Line, TargetExpr.Col, TASTExpr(CloneASTNode(TargetExpr)), OpStr, ParseExpr));
  end
  else if Expr is TASTCallExpr then
  begin
    Result := TASTCallStmt.Create(Expr.Line, Expr.Col, TASTCallExpr(Expr));
  end
  else if (Expr is TASTAwaitExpr) or (Expr is TASTSpawnExpr) then
  begin
    Result := TASTExprStmt.Create(Expr.Line, Expr.Col, Expr);
  end
  else
    raise EDelSafeParserError.Create('Invalid statement (expected assignment or function call)', Expr.Line, Expr.Col);
end;

function TDelSafeParser.ParseStatement: TASTStmt;
var
  StmtAttrs: TParsedAttributes;
begin
  if Check(tokAt) then
  begin
    InitAttributes(StmtAttrs);
    try
      while Check(tokAt) do
        ParseAttribute(StmtAttrs);
      if Check(tokVar) or Check(tokLet) then
        Result := ParseInlineVarStmt(StmtAttrs.IsUninit)
      else
        raise EDelSafeParserError.Create('Expected "var" declaration after statement attribute', FCurTok.Line, FCurTok.Col);
    finally
      FreeAttributes(StmtAttrs);
    end;
  end
  else if Check(tokVar) or Check(tokLet) then
    Result := ParseInlineVarStmt(False)
  else if Check(tokIf) then
    Result := ParseIfStmt
  else if Check(tokWhile) then
    Result := ParseWhileStmt
  else if Check(tokFor) then
    Result := ParseForStmt
  else if Check(tokRepeat) then
    Result := ParseRepeatStmt
  else if Check(tokBreak) then
  begin
    Result := TASTBreakStmt.Create(FCurTok.Line, FCurTok.Col);
    Advance;
  end
  else if Check(tokContinue) then
  begin
    Result := TASTContinueStmt.Create(FCurTok.Line, FCurTok.Col);
    Advance;
  end
  else if Check(tokYield) then
  begin
    Result := TASTYieldStmt.Create(FCurTok.Line, FCurTok.Col);
    Advance;
  end
  else if Check(tokMatch) then
    Result := ParseMatchStmt
  else if Check(tokReturn) then
    Result := ParseReturnStmt
  else if Check(tokAsm) then
    Result := ParseAsmStmt
  else if Check(tokDefer) or Check(tokErrDefer) then
    Result := ParseDeferStmt
  else if Check(tokTry) then
    Result := ParseTryStmt
  else if Check(tokRaise) then
    Result := ParseRaiseStmt
  else if Check(tokUnsafe) then
    Result := ParseUnsafeStmt
  else
    Result := ParseAssignOrCallStmt;
end;

function TDelSafeParser.ParseInterpolatedString(const RawStr: string; ALine, ACol: Integer): TASTExpr;
var
  I, Len, BraceDepth, StartPos: Integer;
  LiteralBuf, InnerCode: string;
  InnerExpr: TASTExpr;
  SubLexer: TDelSafeLexer;
  SubParser: TDelSafeParser;
  CallExpr: TASTCallExpr;

  procedure AppendPart(Part: TASTExpr);
  begin
    if not Assigned(Result) then
      Result := Part
    else
      Result := TASTBinaryExpr.Create(ALine, ACol, Result, '+', Part);
  end;
begin
  Result := nil;
  LiteralBuf := '';
  I := 1;
  Len := Length(RawStr);
  while I <= Len do
  begin
    if (RawStr[I] = '{') and (I + 1 <= Len) and (RawStr[I + 1] = '{') then
    begin
      LiteralBuf := LiteralBuf + '{';
      Inc(I, 2);
    end
    else if (RawStr[I] = '}') and (I + 1 <= Len) and (RawStr[I + 1] = '}') then
    begin
      LiteralBuf := LiteralBuf + '}';
      Inc(I, 2);
    end
    else if RawStr[I] = '{' then
    begin
      if LiteralBuf <> '' then
      begin
        AppendPart(TASTLiteralExpr.Create(ALine, ACol, lkString, LiteralBuf));
        LiteralBuf := '';
      end;
      Inc(I);
      StartPos := I;
      BraceDepth := 1;
      while (I <= Len) and (BraceDepth > 0) do
      begin
        if RawStr[I] = '{' then Inc(BraceDepth)
        else if RawStr[I] = '}' then Dec(BraceDepth);
        if BraceDepth > 0 then Inc(I);
      end;
      if BraceDepth > 0 then
        raise EDelSafeParserError.Create('Unclosed "{" brace in interpolated string', ALine, ACol);
      InnerCode := Trim(Copy(RawStr, StartPos, I - StartPos));
      Inc(I);
      if InnerCode = '' then
        raise EDelSafeParserError.Create('Empty expression inside "{}" interpolation', ALine, ACol);

      SubLexer := TDelSafeLexer.Create(InnerCode);
      try
        SubParser := TDelSafeParser.Create(SubLexer);
        try
          InnerExpr := SubParser.ParseExpr;
          InnerExpr.Line := ALine;
          InnerExpr.Col := ACol;
        finally
          SubParser.Free;
        end;
      finally
        SubLexer.Free;
      end;

      CallExpr := TASTCallExpr.Create(ALine, ACol, '__InterpToStr');
      CallExpr.Args.Add(TASTCallArg.Create(ALine, ACol, owNone, InnerExpr));
      AppendPart(CallExpr);
    end
    else
    begin
      LiteralBuf := LiteralBuf + RawStr[I];
      Inc(I);
    end;
  end;

  if LiteralBuf <> '' then
    AppendPart(TASTLiteralExpr.Create(ALine, ACol, lkString, LiteralBuf));

  if not Assigned(Result) then
    Result := TASTLiteralExpr.Create(ALine, ACol, lkString, '');
end;

procedure TDelSafeParser.ParseCallArgs(CallExpr: TASTCallExpr);
var
  ArgLine, ArgCol: Integer;
  ArgOwn: TOwnershipKind;
  ArgFieldName: string;
  ArgExpr: TASTExpr;
  CallArg: TASTCallArg;
begin
  if Check(tokRParen) then Exit;
  repeat
    ArgLine := FCurTok.Line;
    ArgCol := FCurTok.Col;
    ArgOwn := owNone;
    if Match(tokTake) then
      ArgOwn := owTake
    else if Match(tokBorrow) then
      ArgOwn := owBorrow
    else if Match(tokMut) then
    begin
      Expect(tokBorrow);
      ArgOwn := owMutBorrow;
    end
    else if Check(tokIdentifier) and SameText(FCurTok.Value, 'out') and (FPeekTok.Kind = tokIdentifier) then
    begin
      Advance;
      ArgOwn := owOut;
    end;

    ArgFieldName := '';
    if Check(tokIdentifier) and (FPeekTok.Kind = tokColon) then
    begin
      ArgFieldName := FCurTok.Value;
      Advance; // consume field name
      Advance; // consume ':'
    end;

    ArgExpr := ParseExpr;
    CallArg := TASTCallArg.Create(ArgLine, ArgCol, ArgOwn, ArgExpr);
    CallArg.FieldName := ArgFieldName;
    CallExpr.Args.Add(CallArg);
  until not Match(tokComma);
end;

function TDelSafeParser.ParsePrimaryExpr: TASTExpr;
var
  Id, PartA, PartB, FloatVal, PName, PType, CloseKw, FieldNameW, TypeStr: string;
  Line, Col, DotPos, I, PLine, PCol, ArgLine, ArgCol: Integer;
  CallExpr: TASTCallExpr;
  RWExpr: TASTRecordWithExpr;
  ArgExpr, CondExpr, ThenExpr, ElseExpr: TASTExpr;
  IdxExpr: TASTIndexExpr;
  TupExpr: TASTTupleLiteralExpr;
  LambdaExpr: TASTLambdaExpr;
  LambdaVarStmt: TASTVarDeclStmt;
  POwn: TOwnershipKind;
  ParamNames, GenArgs: TStringList;
  SavedState: TParserState;
  TryGenOk: Boolean;
begin
  Line := FCurTok.Line;
  Col := FCurTok.Col;

  // Inline conditional expression: if cond then a else b
  if Match(tokIf) then
  begin
    CondExpr := ParseExpr;
    Expect(tokThen, 'Expected "then" in "if" conditional expression');
    ThenExpr := ParseExpr;
    Expect(tokElse, 'Expected "else" in "if" conditional expression');
    ElseExpr := ParseExpr;
    Exit(TASTIfExpr.Create(Line, Col, CondExpr, ThenExpr, ElseExpr));
  end;

  if Check(tokMatch) then
    Exit(ParseMatchExpr);

  // Lambda / closure expression: fn(params) [return Type | : Type] => expr  OR  begin ... end fn
  if Check(tokIdentifier) and SameText(FCurTok.Value, 'fn') and (FPeekTok.Kind = tokLParen) and LookaheadIsLambda then
  begin
    Advance; // consume 'fn'
    Expect(tokLParen, 'Expected "(" after "fn"');
    LambdaExpr := TASTLambdaExpr.Create(Line, Col);
    ParamNames := TStringList.Create;
    try
      if not Check(tokRParen) then
      begin
        repeat
          POwn := owNone;
          if Match(tokTake) then POwn := owTake
          else if Match(tokBorrow) then POwn := owBorrow
          else if Match(tokMut) then
          begin
            Expect(tokBorrow, 'Expected "borrow" after "mut"');
            POwn := owMutBorrow;
          end;

          ParamNames.Clear;
          PLine := FCurTok.Line;
          PCol := FCurTok.Col;
          PName := Expect(tokIdentifier, 'Expected lambda parameter name').Value;
          ParamNames.Add(PName);
          while Match(tokComma) do
          begin
            // Peek ahead: if next looks like another bare param in a group (e.g. a, b: Int32), group it; else break if annotated/different
            if Check(tokIdentifier) and ((FPeekTok.Kind = tokComma) or (FPeekTok.Kind = tokColon) or (FPeekTok.Kind = tokRParen)) then
              ParamNames.Add(Expect(tokIdentifier).Value)
            else
              Break;
          end;

          PType := '';
          if Match(tokColon) then
            PType := ParseTypeRef();

          for I := 0 to ParamNames.Count - 1 do
            LambdaExpr.Params.Add(TASTParam.Create(PLine, PCol, ParamNames[I], PType, POwn));
        until (not Match(tokSemicolon)) and (not Match(tokComma));
      end;
      Expect(tokRParen, 'Expected ")" to close lambda parameters');

      if Match(tokColon) then
        raise EDelSafeParserError.Create('Expected "return <Type>" instead of ": <Type>" for lambda return type', FCurTok.Line, FCurTok.Col);
      if Match(tokReturn) then
        LambdaExpr.ReturnType := ParseTypeRef();

      if Match(tokFatArrow) then
      begin
        LambdaExpr.BodyExpr := ParseExpr;
      end
      else
      begin
        if not Match(tokIs) then
          raise EDelSafeParserError.Create('Expected "is" before block lambda body (or "=>" for expression lambda)', FCurTok.Line, FCurTok.Col);
        while Check(tokVar) or Check(tokLet) do
        begin
          LambdaVarStmt := TASTVarDeclStmt.Create(FCurTok.Line, FCurTok.Col);
          ParseVarSection(LambdaVarStmt.Decls);
          LambdaExpr.BodyStmts.Add(LambdaVarStmt);
        end;
        Expect(tokBegin, 'Expected "=>" or "begin" in lambda body');
        while not Check(tokEnd) and not Check(tokEOF) do
        begin
          LambdaExpr.BodyStmts.Add(ParseStatement);
          Expect(tokSemicolon, 'Expected ";" after statement in lambda body');
        end;
        Expect(tokEnd, 'Expected "end fn" to close lambda block');
        CloseKw := Expect(tokIdentifier, 'Expected "fn" after "end" to close lambda block').Value;
        if not SameText(CloseKw, 'fn') then
          raise EDelSafeParserError.Create(Format('Expected "end fn" to close lambda block, found "end %s"', [CloseKw]), FCurTok.Line, FCurTok.Col);
      end;
      Result := LambdaExpr;
    except
      ParamNames.Free;
      LambdaExpr.Free;
      raise;
    end;
    ParamNames.Free;
  end
  // Literals, arrays/sets, parenthesized grouping / tuple literals, or identifiers/calls
  else if Check(tokIntLiteral) then
  begin
    Result := TASTLiteralExpr.Create(Line, Col, lkInt, FCurTok.Value);
    Advance;
  end
  else if Check(tokFloatLiteral) then
  begin
    Result := TASTLiteralExpr.Create(Line, Col, lkFloat, FCurTok.Value);
    Advance;
  end
  else if Check(tokStringLiteral) then
  begin
    Result := TASTLiteralExpr.Create(Line, Col, lkString, FCurTok.Value);
    Advance;
  end
  else if Check(tokInterpStringLiteral) then
  begin
    Result := ParseInterpolatedString(FCurTok.Value, Line, Col);
    Advance;
  end
  else if Check(tokCharLiteral) then
  begin
    Result := TASTLiteralExpr.Create(Line, Col, lkChar, FCurTok.Value);
    Advance;
  end
  else if Match(tokTrue) then
    Result := TASTLiteralExpr.Create(Line, Col, lkBool, 'true')
  else if Match(tokFalse) then
    Result := TASTLiteralExpr.Create(Line, Col, lkBool, 'false')
  else if Match(tokNil) then
    Result := TASTLiteralExpr.Create(Line, Col, lkNil, 'nil')
  else if Match(tokLBracket) then
  begin
    // Empty Map literal [:], Map [k: v, ...], or Set/Array [e1, e2, ...] / []
    if Match(tokColon) then
    begin
      Expect(tokRBracket, 'Expected "]" after "[:" in empty map literal');
      Result := TASTMapLiteralExpr.Create(Line, Col);
    end
    else if Check(tokRBracket) then
    begin
      Advance;
      Result := TASTSetLiteralExpr.Create(Line, Col);
    end
    else
    begin
      ArgExpr := ParseExpr;
      if Match(tokColon) then
      begin
        Result := TASTMapLiteralExpr.Create(Line, Col);
        TASTMapLiteralExpr(Result).Keys.Add(ArgExpr);
        TASTMapLiteralExpr(Result).Values.Add(ParseExpr);
        while Match(tokComma) do
        begin
          if Check(tokRBracket) then Break;
          TASTMapLiteralExpr(Result).Keys.Add(ParseExpr);
          Expect(tokColon, 'Expected ":" between key and value in map literal');
          TASTMapLiteralExpr(Result).Values.Add(ParseExpr);
        end;
        Expect(tokRBracket, 'Expected "]" to close map literal');
      end
      else
      begin
        Result := TASTSetLiteralExpr.Create(Line, Col);
        TASTSetLiteralExpr(Result).Elements.Add(ArgExpr);
        while Match(tokComma) do
        begin
          if Check(tokRBracket) then Break;
          TASTSetLiteralExpr(Result).Elements.Add(ParseExpr);
        end;
        Expect(tokRBracket, 'Expected "]" to close set literal');
      end;
    end;
  end
  else if Match(tokLParen) then
  begin
    // Parenthesized expression (Expr) or Tuple Literal (e0, e1, ...)
    ArgExpr := ParseExpr;
    if Match(tokComma) then
    begin
      TupExpr := TASTTupleLiteralExpr.Create(Line, Col);
      try
        TupExpr.Elements.Add(ArgExpr);
        if not Check(tokRParen) then
        begin
          TupExpr.Elements.Add(ParseExpr);
          while Match(tokComma) do
          begin
            if Check(tokRParen) then Break;
            TupExpr.Elements.Add(ParseExpr);
          end;
        end;
        Expect(tokRParen, 'Expected ")" to close tuple literal');
      except
        TupExpr.Free;
        raise;
      end;
      Result := TupExpr;
    end
    else
    begin
      Expect(tokRParen, 'Expected ")" to close expression');
      if ArgExpr is TASTBinaryExpr then
        TASTBinaryExpr(ArgExpr).IsParenthesized := True;
      Result := ArgExpr;
    end;
  end
  else if Check(tokIdentifier) or (Check(tokMap) and (FPeekTok.Kind in [tokLParen, tokLess])) then
  begin
    Id := FCurTok.Value;
    Advance;
    GenArgs := TStringList.Create;
    try
      TryGenOk := False;
      if Check(tokLess) then
      begin
        SavedState := SaveParserState;
        try
          Advance; // consume '<'
          repeat
            GenArgs.Add(ParseTypeRef);
          until not Match(tokComma);
          if Match(tokGreater) and Check(tokLParen) then
            TryGenOk := True
          else
          begin
            GenArgs.Clear;
            RestoreParserState(SavedState);
          end;
        except
          GenArgs.Clear;
          RestoreParserState(SavedState);
          TryGenOk := False;
        end;
      end;

      // Function Call or Record Constructor (with optional <TypeArgs>)
      if Match(tokLParen) then
      begin
        CallExpr := TASTCallExpr.Create(Line, Col, Id);
        if TryGenOk then
          CallExpr.GenericArgs.AddStrings(GenArgs);
        if SameText(Id, 'Default') and (not Check(tokRParen)) then
        begin
          ArgLine := FCurTok.Line;
          ArgCol := FCurTok.Col;
          TypeStr := ParseTypeRef;
          CallExpr.Args.Add(TASTCallArg.Create(ArgLine, ArgCol, owNone, TASTIdentifierExpr.Create(ArgLine, ArgCol, TypeStr)));
          if Match(tokComma) then
            ParseCallArgs(CallExpr);
        end
        else if (SameText(Id, 'SizeOf') or SameText(Id, 'AlignOf')) and (not Check(tokRParen)) then
        begin
          if Check(tokArray) or Check(tokCaret) or Check(tokMap) then
          begin
            ArgLine := FCurTok.Line;
            ArgCol := FCurTok.Col;
            TypeStr := ParseTypeRef;
            CallExpr.Args.Add(TASTCallArg.Create(ArgLine, ArgCol, owNone, TASTIdentifierExpr.Create(ArgLine, ArgCol, TypeStr)));
            if Match(tokComma) then
              ParseCallArgs(CallExpr);
          end
          else if Check(tokIdentifier) and (FPeekTok.Kind = tokLess) then
          begin
            SavedState := SaveParserState;
            ArgLine := FCurTok.Line;
            ArgCol := FCurTok.Col;
            TryGenOk := False;
            try
              TypeStr := ParseTypeRef;
              if Check(tokRParen) then
              begin
                CallExpr.Args.Add(TASTCallArg.Create(ArgLine, ArgCol, owNone, TASTIdentifierExpr.Create(ArgLine, ArgCol, TypeStr)));
                TryGenOk := True;
              end
              else
                RestoreParserState(SavedState);
            except
              RestoreParserState(SavedState);
              TryGenOk := False;
            end;
            if not TryGenOk then
              ParseCallArgs(CallExpr);
          end
          else
            ParseCallArgs(CallExpr);
        end
        else
          ParseCallArgs(CallExpr);
        Expect(tokRParen, 'Expected ")" to close arguments');
        Result := CallExpr;
      end
      else
      begin
        Result := TASTIdentifierExpr.Create(Line, Col, Id);
      end;
    finally
      GenArgs.Free;
    end;
  end
  else
    raise EDelSafeParserError.Create(Format('Unexpected expression: "%s"', [FCurTok.Value]), Line, Col);

  // Postfix access on any primary expression: member, tuple .N, UFCS, indexing [i], dereference ^, propagation ?, chained call (args), or record with (...)
  while Check(tokDot) or Check(tokLBracket) or Check(tokCaret) or Check(tokQuestion) or Check(tokLParen) or
        (Check(tokWith) and (FPeekTok.Kind = tokLParen)) do
  begin
    if Check(tokWith) and (FPeekTok.Kind = tokLParen) then
    begin
      Advance; // consume 'with'
      Advance; // consume '('
      if Check(tokRParen) then
        raise EDelSafeParserError.Create('Expected at least one "field: value" override inside "with (...)"', FCurTok.Line, FCurTok.Col);
      RWExpr := TASTRecordWithExpr.Create(Line, Col, Result);
      try
        repeat
          if Check(tokRParen) then Break;
          FieldNameW := Expect(tokIdentifier, 'Expected field name inside "with (...)"').Value;
          Expect(tokColon, 'Expected ":" after field name in "with (...)"');
          RWExpr.FieldNames.Add(FieldNameW);
          RWExpr.FieldExprs.Add(ParseExpr);
        until not Match(tokComma);
        Expect(tokRParen, 'Expected ")" to close "with (...)"');
      except
        RWExpr.BaseExpr := nil; // keep original AST valid if error unwinds
        RWExpr.Free;
        raise;
      end;
      Result := RWExpr;
    end
    else if Check(tokQuestion) then
    begin
      Result := TASTUnaryExpr.Create(FCurTok.Line, FCurTok.Col, '?', Result);
      Advance;
    end
    else if Match(tokCaret) then
    begin
      Result := TASTUnaryExpr.Create(Line, Col, '^', Result);
    end
    else if Match(tokLParen) then
    begin
      CallExpr := TASTCallExpr.Create(Line, Col, '');
      CallExpr.CalleeExpr := Result;
      CallExpr.IsIndirectCall := True;
      ParseCallArgs(CallExpr);
      Expect(tokRParen, 'Expected ")" to close arguments');
      Result := CallExpr;
    end
    else if Match(tokDot) then
    begin
      if Check(tokIntLiteral) then
      begin
        Result := TASTMemberAccessExpr.Create(Line, Col, Result, 'item' + FCurTok.Value);
        Advance;
      end
      else if Check(tokFloatLiteral) and (Pos('.', FCurTok.Value) > 0) then
      begin
        FloatVal := FCurTok.Value;
        DotPos := Pos('.', FloatVal);
        PartA := Copy(FloatVal, 1, DotPos - 1);
        PartB := Copy(FloatVal, DotPos + 1, Length(FloatVal));
        Advance;
        Result := TASTMemberAccessExpr.Create(Line, Col, Result, 'item' + PartA);
        Result := TASTMemberAccessExpr.Create(Line, Col, Result, 'item' + PartB);
      end
      else
      begin
        if Check(tokMap) then
        begin
          Id := FCurTok.Value;
          Advance;
        end
        else
          Id := Expect(tokIdentifier, 'Expected identifier after "."').Value;
        GenArgs := TStringList.Create;
        try
          TryGenOk := False;
          if Check(tokLess) then
          begin
            SavedState := SaveParserState;
            try
              Advance; // consume '<'
              repeat
                GenArgs.Add(ParseTypeRef);
              until not Match(tokComma);
              if Match(tokGreater) and Check(tokLParen) then
                TryGenOk := True
              else
              begin
                GenArgs.Clear;
                RestoreParserState(SavedState);
              end;
            except
              GenArgs.Clear;
              RestoreParserState(SavedState);
              TryGenOk := False;
            end;
          end;

          if Match(tokLParen) then
          begin
            // UFCS / qualified call: expr.Method<T>(args...) is lowered to Method<T>(borrow expr, args...)
            CallExpr := TASTCallExpr.Create(Line, Col, Id);
            CallExpr.IsQualified := True;
            if TryGenOk then
              CallExpr.GenericArgs.AddStrings(GenArgs);
            CallExpr.Args.Add(TASTCallArg.Create(Line, Col, owBorrow, Result));
            ParseCallArgs(CallExpr);
            Expect(tokRParen, 'Expected ")" to close arguments');
            Result := CallExpr;
          end
          else
          begin
            Result := TASTMemberAccessExpr.Create(Line, Col, Result, Id);
          end;
        finally
          GenArgs.Free;
        end;
      end;
    end
    else if Match(tokLBracket) then
    begin
      IdxExpr := TASTIndexExpr.Create(Line, Col, Result);
      if not Check(tokRBracket) then
      begin
        repeat
          IdxExpr.Indices.Add(ParseExpr);
        until not Match(tokComma);
      end;
      Expect(tokRBracket, 'Expected "]" to close array indexer');
      Result := IdxExpr;
    end;
  end;
end;

function TDelSafeParser.ParseUnaryExpr: TASTExpr;
var
  Line, Col: Integer;
begin
  Line := FCurTok.Line;
  Col := FCurTok.Col;
  if Match(tokMinus) then
    Result := TASTUnaryExpr.Create(Line, Col, '-', ParseUnaryExpr())
  else if Match(tokNot) then
    Result := TASTUnaryExpr.Create(Line, Col, 'not', ParseUnaryExpr())
  else if Match(tokAt) then
    Result := TASTUnaryExpr.Create(Line, Col, '@', ParseUnaryExpr())
  else if Match(tokAwait) then
    Result := TASTAwaitExpr.Create(Line, Col, ParseUnaryExpr())
  else if Match(tokSpawn) then
    Result := TASTSpawnExpr.Create(Line, Col, ParseUnaryExpr())
  else if Match(tokTry) then
    Result := TASTUnaryExpr.Create(Line, Col, '?', ParseUnaryExpr())
  else
    Result := ParsePrimaryExpr();
end;

function TDelSafeParser.ParseCastExpr: TASTExpr;
var
  Left: TASTExpr;
  Line, Col: Integer;
  TargetT: string;
begin
  Left := ParseUnaryExpr;
  while Check(tokAs) do
  begin
    Line := FCurTok.Line;
    Col := FCurTok.Col;
    Advance; // consume 'as'
    TargetT := ParseTypeRef;
    Left := TASTCastExpr.Create(Line, Col, Left, TargetT);
  end;
  Result := Left;
end;

function TDelSafeParser.ParseMultiplicativeExpr: TASTExpr;
var
  Left: TASTExpr;
  Op: string;
  Line, Col: Integer;
begin
  Left := ParseCastExpr;
  while Check(tokStar) or Check(tokSlash) or Check(tokDiv) or Check(tokMod) or Check(tokShl) or Check(tokShr) do
  begin
    Line := FCurTok.Line;
    Col := FCurTok.Col;
    Op := FCurTok.Value;
    Advance;
    Left := TASTBinaryExpr.Create(Line, Col, Left, Op, ParseCastExpr);
  end;
  Result := Left;
end;

function TDelSafeParser.ParseAdditiveExpr: TASTExpr;
var
  Left: TASTExpr;
  Op: string;
  Line, Col: Integer;
begin
  Left := ParseMultiplicativeExpr;
  while Check(tokPlus) or Check(tokMinus) do
  begin
    Line := FCurTok.Line;
    Col := FCurTok.Col;
    Op := FCurTok.Value;
    Advance;
    Left := TASTBinaryExpr.Create(Line, Col, Left, Op, ParseMultiplicativeExpr);
  end;
  Result := Left;
end;

function TDelSafeParser.ParseBitwiseAndExpr: TASTExpr;
var
  Left: TASTExpr;
  Op: string;
  Line, Col: Integer;
begin
  Left := ParseAdditiveExpr;
  while Check(tokBitAnd) do
  begin
    Line := FCurTok.Line;
    Col := FCurTok.Col;
    Op := FCurTok.Value;
    Advance;
    Left := TASTBinaryExpr.Create(Line, Col, Left, Op, ParseAdditiveExpr);
  end;
  Result := Left;
end;

function TDelSafeParser.ParseBitwiseOrExpr: TASTExpr;
var
  Left: TASTExpr;
  Op: string;
  Line, Col: Integer;
begin
  Left := ParseBitwiseAndExpr;
  while Check(tokBitOr) do
  begin
    Line := FCurTok.Line;
    Col := FCurTok.Col;
    Op := FCurTok.Value;
    Advance;
    Left := TASTBinaryExpr.Create(Line, Col, Left, Op, ParseBitwiseAndExpr);
  end;
  Result := Left;
end;

function TDelSafeParser.ParseRelationalExpr: TASTExpr;
var
  Left: TASTExpr;
  Op: string;
  Line, Col: Integer;
begin
  Left := ParseBitwiseOrExpr;
  while Check(tokEqual) or Check(tokNotEqual) or Check(tokLess) or
        Check(tokLessEqual) or Check(tokGreater) or Check(tokGreaterEqual) or Check(tokIn) do
  begin
    Line := FCurTok.Line;
    Col := FCurTok.Col;
    Op := FCurTok.Value;
    Advance;
    Left := TASTBinaryExpr.Create(Line, Col, Left, Op, ParseBitwiseOrExpr);
  end;
  Result := Left;
end;

function TDelSafeParser.ParseLogicalAndExpr: TASTExpr;
var
  Left: TASTExpr;
  Op: string;
  Line, Col: Integer;
begin
  Left := ParseRelationalExpr;
  while Check(tokAnd) do
  begin
    Line := FCurTok.Line;
    Col := FCurTok.Col;
    Op := FCurTok.Value;
    Advance;
    Left := TASTBinaryExpr.Create(Line, Col, Left, Op, ParseRelationalExpr);
  end;
  Result := Left;
end;

function TDelSafeParser.ParseLogicalOrExpr: TASTExpr;
var
  Left: TASTExpr;
  Op: string;
  Line, Col: Integer;
begin
  Left := ParseLogicalAndExpr;
  while Check(tokOr) or Check(tokXor) do
  begin
    Line := FCurTok.Line;
    Col := FCurTok.Col;
    Op := FCurTok.Value;
    Advance;
    Left := TASTBinaryExpr.Create(Line, Col, Left, Op, ParseLogicalAndExpr);
  end;
  Result := Left;
end;

function TDelSafeParser.ParseLogicalExpr: TASTExpr;
var
  Left: TASTExpr;
  Op: string;
  Line, Col: Integer;
begin
  Left := ParseLogicalOrExpr;
  while Check(tokImplies) do
  begin
    Line := FCurTok.Line;
    Col := FCurTok.Col;
    Op := FCurTok.Value;
    Advance;
    Left := TASTBinaryExpr.Create(Line, Col, Left, Op, ParseLogicalOrExpr);
  end;
  Result := Left;
end;

function TDelSafeParser.ParseExpr: TASTExpr;
begin
  Result := ParseLogicalExpr;
end;

function TDelSafeParser.ParseModule: TASTModule;
var
  ModName, ModDoc, CloseMod: string;
  MLine, MCol, I, J, StubIdx: Integer;
  PendingAttrs: TParsedAttributes;
  ImplFunc, StubFunc: TASTFunction;
  TraitNode: TASTTraitDecl;
begin
  InitAttributes(PendingAttrs);
  Result := nil;
  try
    while Check(tokLBracket) or Check(tokAt) do
      ParseAttribute(PendingAttrs);

    MLine := FCurTok.Line;
    MCol := FCurTok.Col;
    ModDoc := FCurTok.DocComment;
    Expect(tokModule, 'Every DelSafe file must start with "module <Name>;"');
    ModName := Expect(tokIdentifier, 'Expected module name').Value;
    Expect(tokSemicolon, 'Expected ";" after module name');

    Result := TASTModule.Create(MLine, MCol, ModName);
    Result.DocComment := ModDoc;
    if Assigned(PendingAttrs.LintAllows) then
      Result.LintAllows.AddStrings(PendingAttrs.LintAllows);
    ClearAttributes(PendingAttrs);
    // Initial imports (supporting optional @cfg(...) / [cfg(...)])
    while Check(tokImport) or Check(tokLBracket) or Check(tokAt) do
    begin
      if Check(tokImport) then
      begin
        ParseImport(Result, PendingAttrs.CfgCondition);
        ClearAttributes(PendingAttrs);
      end
      else
      begin
        while Check(tokLBracket) or Check(tokAt) do
          ParseAttribute(PendingAttrs);
        if Check(tokImport) then
        begin
          ParseImport(Result, PendingAttrs.CfgCondition);
          ClearAttributes(PendingAttrs);
        end
        else
          Break;
      end;
    end;

    if Check(tokInterface) then
    begin
      // Object Pascal Unit structure: interface ... implementation ... [initialization] [finalization] end <ModName>.
      Result.IsUnit := True;
      Result.HasExplicitPub := True;
      Advance; // consume 'interface'

      while Check(tokImport) or Check(tokLBracket) or Check(tokAt) do
      begin
        if Check(tokImport) then
        begin
          ParseImport(Result, PendingAttrs.CfgCondition);
          ClearAttributes(PendingAttrs);
        end
        else
        begin
          while Check(tokLBracket) or Check(tokAt) do
            ParseAttribute(PendingAttrs);
          if Check(tokImport) then
          begin
            ParseImport(Result, PendingAttrs.CfgCondition);
            ClearAttributes(PendingAttrs);
          end
          else
            Break;
        end;
      end;

      while not Check(tokImplementation) and not Check(tokEOF) do
      begin
        CheckObsoleteVisibilityModifier;
        while Check(tokLBracket) or Check(tokAt) or Check(tokPub) or Check(tokPriv) do
        begin
          if Match(tokPub) then
          begin
            PendingAttrs.HasVis := True;
            PendingAttrs.IsPublic := True;
          end
          else if Match(tokPriv) then
            raise EDelSafeParserError.Create('Private declarations ("private") must be in the "implementation" section, not "interface"', FCurTok.Line, FCurTok.Col)
          else
            ParseAttribute(PendingAttrs);
          CheckObsoleteVisibilityModifier;
        end;

        if Check(tokConst) then
        begin
          PendingAttrs.HasVis := True;
          PendingAttrs.IsPublic := True;
          ParseConstSection(Result, PendingAttrs);
        end
        else if Check(tokType) then
        begin
          PendingAttrs.HasVis := True;
          PendingAttrs.IsPublic := True;
          ParseTypeSection(Result, PendingAttrs);
        end
        else if Check(tokVar) or Check(tokLet) then
        begin
          ParseVarSection(Result.ModuleVars, PendingAttrs, True, True);
        end
        else if Check(tokTrait) then
        begin
          TraitNode := ParseTraitDecl('', FCurTok.Line, FCurTok.Col);
          TraitNode.HasExplicitVis := True;
          TraitNode.IsPublic := True;
          Result.Traits.Add(TraitNode);
          ClearAttributes(PendingAttrs);
        end
        else if LookaheadIsExternClass then
        begin
          Result.ExternClasses.Add(ParseExternPascalClass(PendingAttrs, True, True));
          ClearAttributes(PendingAttrs);
        end
        else if Check(tokFunction) or Check(tokProcedure) or Check(tokExtern) or Check(tokAsync) or Check(tokExport) or Check(tokCdecl) then
        begin
          PendingAttrs.HasVis := True;
          PendingAttrs.IsPublic := True;
          StubFunc := ParseFunction(True, PendingAttrs, True);
          if not StubFunc.IsExtern then
            StubFunc.IsInterfaceDecl := True;
          Result.Functions.Add(StubFunc);
          ClearAttributes(PendingAttrs);
        end
        else
          raise EDelSafeParserError.Create(Format('Unexpected declaration in "interface" section: "%s"', [FCurTok.Value]), FCurTok.Line, FCurTok.Col);
      end;

      Expect(tokImplementation, Format('Expected "implementation" in unit "%s"', [ModName]));

      while Check(tokImport) or Check(tokLBracket) or Check(tokAt) do
      begin
        if Check(tokImport) then
        begin
          ParseImport(Result, PendingAttrs.CfgCondition);
          ClearAttributes(PendingAttrs);
        end
        else
        begin
          while Check(tokLBracket) or Check(tokAt) do
            ParseAttribute(PendingAttrs);
          if Check(tokImport) then
          begin
            ParseImport(Result, PendingAttrs.CfgCondition);
            ClearAttributes(PendingAttrs);
          end
          else
            Break;
        end;
      end;

      while not Check(tokInitialization) and not Check(tokFinalization) and not Check(tokEnd) and not Check(tokEOF) do
      begin
        CheckObsoleteVisibilityModifier;
        while Check(tokLBracket) or Check(tokAt) or Check(tokPub) or Check(tokPriv) do
        begin
          if Match(tokPub) then
          begin
            PendingAttrs.HasVis := True;
            PendingAttrs.IsPublic := True;
          end
          else if Match(tokPriv) then
          begin
            PendingAttrs.HasVis := True;
            PendingAttrs.IsPublic := False;
          end
          else
            ParseAttribute(PendingAttrs);
          CheckObsoleteVisibilityModifier;
        end;

        if Check(tokConst) then
        begin
          if not PendingAttrs.HasVis then
          begin
            PendingAttrs.HasVis := True;
            PendingAttrs.IsPublic := False;
          end;
          ParseConstSection(Result, PendingAttrs);
        end
        else if Check(tokType) then
        begin
          if not PendingAttrs.HasVis then
          begin
            PendingAttrs.HasVis := True;
            PendingAttrs.IsPublic := False;
          end;
          ParseTypeSection(Result, PendingAttrs);
        end
        else if Check(tokVar) or Check(tokLet) then
        begin
          ParseVarSection(Result.ModuleVars, PendingAttrs, PendingAttrs.HasVis and PendingAttrs.IsPublic, True);
        end
        else if Check(tokTrait) then
        begin
          TraitNode := ParseTraitDecl('', FCurTok.Line, FCurTok.Col);
          TraitNode.HasExplicitVis := True;
          TraitNode.IsPublic := PendingAttrs.HasVis and PendingAttrs.IsPublic;
          Result.Traits.Add(TraitNode);
          ClearAttributes(PendingAttrs);
        end
        else if Check(tokImpl) then
        begin
          Result.Impls.Add(ParseImplDecl);
          ClearAttributes(PendingAttrs);
        end
        else if LookaheadIsExternClass then
        begin
          Result.ExternClasses.Add(ParseExternPascalClass(PendingAttrs, PendingAttrs.HasVis and PendingAttrs.IsPublic, True));
          ClearAttributes(PendingAttrs);
        end
        else if Check(tokFunction) or Check(tokProcedure) or Check(tokExtern) or Check(tokAsync) or Check(tokExport) or Check(tokCdecl) then
        begin
          ImplFunc := ParseFunction(False, PendingAttrs, False);
          ClearAttributes(PendingAttrs);

          StubIdx := -1;
          for I := 0 to Result.Functions.Count - 1 do
          begin
            StubFunc := TASTFunction(Result.Functions[I]);
            if (StubFunc.IsInterfaceDecl or
                (StubFunc.IsExtern and (StubFunc.ExternAbi = 'c') and (StubFunc.ExternLib = '') and (not ImplFunc.IsExtern))) and
               SameText(StubFunc.Name, ImplFunc.Name) then
            begin
              StubIdx := I;
              Break;
            end;
          end;

          if StubIdx >= 0 then
          begin
            StubFunc := TASTFunction(Result.Functions[StubIdx]);
            if StubFunc.IsProcedure <> ImplFunc.IsProcedure then
              raise EDelSafeParserError.Create(Format('Mismatched signature in implementation for "%s" (function/procedure)', [ImplFunc.Name]), ImplFunc.Line, ImplFunc.Col);
            if (not SameText(StubFunc.GenericParams.CommaText, ImplFunc.GenericParams.CommaText)) or
               (not SameText(StubFunc.TraitBounds.CommaText, ImplFunc.TraitBounds.CommaText)) then
              raise EDelSafeParserError.Create(Format('Mismatched generic parameter in implementation for "%s"', [ImplFunc.Name]), ImplFunc.Line, ImplFunc.Col);
            if not SameText(StubFunc.ReturnType, ImplFunc.ReturnType) then
              raise EDelSafeParserError.Create(Format('Mismatched return type in implementation for "%s": expected "%s", found "%s"',
                [ImplFunc.Name, StubFunc.ReturnType, ImplFunc.ReturnType]), ImplFunc.Line, ImplFunc.Col);
            if StubFunc.Params.Count <> ImplFunc.Params.Count then
              raise EDelSafeParserError.Create(Format('Mismatched parameter count in implementation for "%s": expected %d, found %d',
                [ImplFunc.Name, StubFunc.Params.Count, ImplFunc.Params.Count]), ImplFunc.Line, ImplFunc.Col);
            for J := 0 to StubFunc.Params.Count - 1 do
            begin
              if (TASTParam(StubFunc.Params[J]).Ownership <> TASTParam(ImplFunc.Params[J]).Ownership) or
                 (not SameText(TASTParam(StubFunc.Params[J]).TypeName, TASTParam(ImplFunc.Params[J]).TypeName)) then
                raise EDelSafeParserError.Create(Format('Parameter %d of "%s" in implementation differs from interface signature',
                  [J + 1, ImplFunc.Name]), ImplFunc.Line, ImplFunc.Col);
            end;

            if (StubFunc.Requires.Count > 0) or (StubFunc.Ensures.Count > 0) then
            begin
              if (ImplFunc.Requires.Count > 0) or (ImplFunc.Ensures.Count > 0) then
                raise EDelSafeParserError.Create(Format('Contracts for "%s" must be declared only in the "interface" section, without duplication in "implementation"',
                  [ImplFunc.Name]), ImplFunc.Line, ImplFunc.Col);
              while StubFunc.Requires.Count > 0 do
                ImplFunc.Requires.Add(StubFunc.Requires.Extract(StubFunc.Requires[0]));
              while StubFunc.Ensures.Count > 0 do
                ImplFunc.Ensures.Add(StubFunc.Ensures.Extract(StubFunc.Ensures[0]));
            end;

            if ImplFunc.DocComment = '' then
              ImplFunc.DocComment := StubFunc.DocComment;
            if StubFunc.IsExport then ImplFunc.IsExport := True;
            if StubFunc.IsCdecl then ImplFunc.IsCdecl := True;
            if StubFunc.IsExtern and (StubFunc.ExternAbi = 'c') then
              ImplFunc.IsCdecl := True;
            if ImplFunc.InlineMode = '' then ImplFunc.InlineMode := StubFunc.InlineMode;
            if StubFunc.IsCold then ImplFunc.IsCold := True;
            if StubFunc.IsMustUse then ImplFunc.IsMustUse := True;
            if (ImplFunc.MustUseReason = '') and (StubFunc.MustUseReason <> '') then
              ImplFunc.MustUseReason := StubFunc.MustUseReason;
            if StubFunc.IsNoReturn then ImplFunc.IsNoReturn := True;
            if StubFunc.IsNaked then ImplFunc.IsNaked := True;
            if ImplFunc.AlignBytes = 0 then ImplFunc.AlignBytes := StubFunc.AlignBytes;
            if ImplFunc.SectionName = '' then ImplFunc.SectionName := StubFunc.SectionName;
            if ImplFunc.CfgCondition = '' then ImplFunc.CfgCondition := StubFunc.CfgCondition;
            for J := 0 to StubFunc.LintAllows.Count - 1 do
              if ImplFunc.LintAllows.IndexOf(StubFunc.LintAllows[J]) < 0 then
                ImplFunc.LintAllows.Add(StubFunc.LintAllows[J]);

            ImplFunc.HasExplicitVis := True;
            ImplFunc.IsPublic := True;
            ImplFunc.IsInterfaceDecl := False;
            Result.Functions[StubIdx] := ImplFunc;
          end
          else
          begin
            if not ImplFunc.HasExplicitVis then
            begin
              ImplFunc.HasExplicitVis := True;
              ImplFunc.IsPublic := False;
            end;
            Result.Functions.Add(ImplFunc);
          end;
        end
        else
          raise EDelSafeParserError.Create(Format('Unexpected declaration in "implementation" section: "%s"', [FCurTok.Value]), FCurTok.Line, FCurTok.Col);
      end;

      // Ensure every signature declared in interface was implemented
      for I := 0 to Result.Functions.Count - 1 do
      begin
        StubFunc := TASTFunction(Result.Functions[I]);
        if StubFunc.IsInterfaceDecl and (not StubFunc.IsExtern) then
          raise EDelSafeParserError.Create(Format('Routine "%s" declared in "interface" section was not implemented in "implementation" section',
            [StubFunc.Name]), StubFunc.Line, StubFunc.Col);
      end;

      if Match(tokInitialization) then
      begin
        while not Check(tokFinalization) and not Check(tokEnd) and not Check(tokEOF) do
        begin
          Result.InitBody.Add(ParseStatement);
          Expect(tokSemicolon, 'Expected ";" after statement in initialization section');
        end;
      end;

      if Match(tokFinalization) then
      begin
        while not Check(tokEnd) and not Check(tokEOF) do
        begin
          Result.FiniBody.Add(ParseStatement);
          Expect(tokSemicolon, 'Expected ";" after statement in finalization section');
        end;
      end;

      Expect(tokEnd, Format('Expected "end %s." to close unit', [ModName]));
      CloseMod := Expect(tokIdentifier, Format('Expected name "%s" after "end"', [ModName])).Value;
      if not SameText(CloseMod, ModName) then
        raise EDelSafeParserError.Create(Format('Mismatched unit closing: expected "end %s.", but found "end %s."', [ModName, CloseMod]), FCurTok.Line, FCurTok.Col);
      Expect(tokDot, Format('Expected "." after "end %s"', [ModName]));
    end
    else
    begin
      // Executable module with "program Main;"
      while not Check(tokEOF) do
      begin
        CheckObsoleteVisibilityModifier;
        while Check(tokLBracket) or Check(tokAt) or Check(tokPub) or Check(tokPriv) do
        begin
          if Match(tokPub) then
          begin
            PendingAttrs.HasVis := True;
            PendingAttrs.IsPublic := True;
            Result.HasExplicitPub := True;
          end
          else if Match(tokPriv) then
          begin
            PendingAttrs.HasVis := True;
            PendingAttrs.IsPublic := False;
            Result.HasExplicitPub := True;
          end
          else
            ParseAttribute(PendingAttrs);
          CheckObsoleteVisibilityModifier;
        end;

        if Check(tokConst) then
        begin
          ParseConstSection(Result, PendingAttrs);
        end
        else if Check(tokType) then
        begin
          ParseTypeSection(Result, PendingAttrs);
        end
        else if Check(tokVar) or Check(tokLet) then
        begin
          ParseVarSection(Result.ModuleVars, PendingAttrs, not (PendingAttrs.HasVis and (not PendingAttrs.IsPublic)), PendingAttrs.HasVis);
        end
        else if Check(tokTrait) then
        begin
          Result.Traits.Add(ParseTraitDecl('', FCurTok.Line, FCurTok.Col));
          if PendingAttrs.HasVis then
          begin
            TASTNode(Result.Traits[Result.Traits.Count - 1]).HasExplicitVis := True;
            TASTNode(Result.Traits[Result.Traits.Count - 1]).IsPublic := PendingAttrs.IsPublic;
          end;
          ClearAttributes(PendingAttrs);
        end
        else if Check(tokImpl) then
        begin
          Result.Impls.Add(ParseImplDecl);
          ClearAttributes(PendingAttrs);
        end
        else if LookaheadIsExternClass then
        begin
          Result.ExternClasses.Add(ParseExternPascalClass(PendingAttrs, not (PendingAttrs.HasVis and (not PendingAttrs.IsPublic)), PendingAttrs.HasVis));
          ClearAttributes(PendingAttrs);
        end
        else if Check(tokFunction) or Check(tokProcedure) or Check(tokExtern) or Check(tokAsync) or Check(tokExport) or Check(tokCdecl) then
        begin
          Result.Functions.Add(ParseFunction(False, PendingAttrs, False));
          ClearAttributes(PendingAttrs);
        end
        else if Check(tokProgram) then
        begin
          Result.ProgramBlock := ParseProgramBlock(ModName);
          Break;
        end
        else
          raise EDelSafeParserError.Create(Format('Unexpected declaration in module: "%s"', [FCurTok.Value]), FCurTok.Line, FCurTok.Col);
      end;

      if not Assigned(Result.ProgramBlock) then
        raise EDelSafeParserError.Create(Format('Module "%s" without "program Main;" must declare the Object Pascal Unit structure ("interface" ... "implementation" ... end %s.)',
          [ModName, ModName]), FCurTok.Line, FCurTok.Col);
    end;

    // Expand automatic derivations (Debug, JSON, Clone, Equals)
    ExpandDerives(Result);
  except
    FreeAttributes(PendingAttrs);
    Result.Free;
    raise;
  end;
  FreeAttributes(PendingAttrs);
end;

end.
