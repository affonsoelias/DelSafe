unit uDelSafeVerify;

{$mode objfpc}{$H+}

// =============================================================================
// uDelSafeVerify — Optional Formal Contract Verifier (SMT-LIB 2 / Z3 / cvc5)
// -----------------------------------------------------------------------------
// Purpose:        Opt-in static formal verification engine (`delsafec verify`).
//                 Translates pure/bounded DelSafe functions, subranges, and
//                 `contract require` / `ensure` clauses into SMT-LIB 2 (QF_NIA)
//                 and checks proof obligations via Z3 or cvc5 with models.
// Inputs/Outputs: Verified TASTModule + TVerifyOptions -> proof report & exit.
// Used by:        delsafec.lpr (`delsafec verify` and `--verify`)
// Docs:           docs/planning/DEVELOPMENT_ROADMAP.md
// =============================================================================

interface

uses
  SysUtils, Classes, Math,
  uDelSafeAST,
  uDelSafeToolchain;

type
  TVerifyOptions = record
    Solver: string;        // 'auto', 'z3', 'cvc5'
    EmitSMT: Boolean;
    CheckOverflow: Boolean;
    TimeoutMs: Integer;
    OutputJSON: Boolean;
  end;

  TVerifySummary = record
    ProvedFuncs: Integer;
    FailedFuncs: Integer;
    SkippedFuncs: Integer;
    UnknownFuncs: Integer;
    TotalObligations: Integer;
    ProvedObligations: Integer;
    FailedObligations: Integer;
    SolverName: string;
    SolverPath: string;
  end;

function DefaultVerifyOptions: TVerifyOptions;
function DetectSMTSolver(const Preferred: string; out SolverKind, SolverPath: string): Boolean;
function VerifyModuleWithSMT(AModule: TASTModule; const Opts: TVerifyOptions; out Summary: TVerifySummary): Boolean;

implementation

type
  TTypeBoundInfo = record
    Supported: Boolean;
    IsBool: Boolean;
    IsSigned: Boolean;
    IsSubrange: Boolean;
    MinSMT: string;
    MaxSMT: string;
    BitWidth: Integer;
    CanonType: string;
  end;

  TVerifyEnv = record
    Decls: TStringList;
    Asserts: TStringList;
    VarNames: TStringList;
    VarSMT: TStringList;
    VarTypes: TStringList;
    WatchSMT: TStringList;
    WatchDisp: TStringList;
    Counter: PInteger;
    PathCount: PInteger;
    NeedsDiv: PBoolean;
    AbortReason: string;
    FailedCount: PInteger;
    UnknownCount: PInteger;
    ProvedObls: PInteger;
    TotalObls: PInteger;
    FailLines: TStringList;
  end;

function DefaultVerifyOptions: TVerifyOptions;
begin
  Result.Solver := 'auto';
  Result.EmitSMT := False;
  Result.CheckOverflow := True;
  Result.TimeoutMs := 5000;
  Result.OutputJSON := False;
end;

function FindSolverOnPath(const ExeBase: string): string;
var
  PathEnv, Entry, Cand: string;
  Dirs: TStringList;
  I: Integer;
begin
  Result := '';
  if FileExists(ExeBase) then Exit(ExpandFileName(ExeBase));
  {$IFDEF MSWINDOWS}
  if FileExists(ExeBase + '.exe') then Exit(ExpandFileName(ExeBase + '.exe'));
  {$ENDIF}
  PathEnv := GetEnvironmentVariable('PATH');
  if PathEnv = '' then Exit;
  Dirs := TStringList.Create;
  try
    Dirs.Delimiter := PathSeparator;
    Dirs.StrictDelimiter := True;
    Dirs.DelimitedText := PathEnv;
    for I := 0 to Dirs.Count - 1 do
    begin
      Entry := Trim(Dirs[I]);
      if Entry = '' then Continue;
      Entry := IncludeTrailingPathDelimiter(Entry);
      {$IFDEF MSWINDOWS}
      Cand := Entry + ExeBase + '.exe';
      if FileExists(Cand) then Exit(Cand);
      {$ENDIF}
      Cand := Entry + ExeBase;
      if FileExists(Cand) and (not DirectoryExists(Cand)) then Exit(Cand);
    end;
  finally
    Dirs.Free;
  end;
end;

function FindSolverExe(const Env1, Env2, ExeBase: string): string;
var
  Cand: string;
begin
  Result := '';
  if Env1 <> '' then
  begin
    Cand := Trim(GetEnvironmentVariable(Env1));
    if (Cand <> '') and FileExists(Cand) then Exit(Cand);
  end;
  if Env2 <> '' then
  begin
    Cand := Trim(GetEnvironmentVariable(Env2));
    if (Cand <> '') and FileExists(Cand) then Exit(Cand);
  end;
  Result := FindSolverOnPath(ExeBase);
end;

function DetectSMTSolver(const Preferred: string; out SolverKind, SolverPath: string): Boolean;
var
  Pref, P: string;
begin
  Result := False;
  SolverKind := '';
  SolverPath := '';
  Pref := LowerCase(Trim(Preferred));
  if (Pref = '') or (Pref = 'auto') then
  begin
    P := FindSolverExe('DELSAFE_Z3', 'Z3_EXE', 'z3');
    if P <> '' then
    begin
      SolverKind := 'z3';
      SolverPath := P;
      Exit(True);
    end;
    P := FindSolverExe('DELSAFE_CVC5', 'CVC5_EXE', 'cvc5');
    if P <> '' then
    begin
      SolverKind := 'cvc5';
      SolverPath := P;
      Exit(True);
    end;
    Exit(False);
  end
  else if Pref = 'z3' then
  begin
    P := FindSolverExe('DELSAFE_Z3', 'Z3_EXE', 'z3');
    if P <> '' then
    begin
      SolverKind := 'z3';
      SolverPath := P;
      Exit(True);
    end;
    Exit(False);
  end
  else if Pref = 'cvc5' then
  begin
    P := FindSolverExe('DELSAFE_CVC5', 'CVC5_EXE', 'cvc5');
    if P <> '' then
    begin
      SolverKind := 'cvc5';
      SolverPath := P;
      Exit(True);
    end;
    Exit(False);
  end;
end;

function StripNumericUnderscores(const S: string): string;
begin
  Result := StringReplace(Trim(S), '_', '', [rfReplaceAll]);
end;

function ParseIntLiteralToUInt64OrNeg(const Raw: string; out IsNeg: Boolean; out AbsDec: string): Boolean;
var
  S: string;
  V64: Int64;
  VQ: QWord;
  I: Integer;
begin
  Result := False;
  IsNeg := False;
  AbsDec := '';
  S := StripNumericUnderscores(Raw);
  if S = '' then Exit;
  if S[1] = '-' then
  begin
    IsNeg := True;
    Delete(S, 1, 1);
  end
  else if S[1] = '+' then
    Delete(S, 1, 1);
  if S = '' then Exit;

  if (S[1] = '$') or (Pos('0x', LowerCase(S)) = 1) then
  begin
    if Pos('0x', LowerCase(S)) = 1 then
      S := '$' + Copy(S, 3, Length(S));
    if TryStrToQWord(S, VQ) then
    begin
      AbsDec := UIntToStr(VQ);
      Exit(True);
    end;
    Exit(False);
  end;

  if (S[1] = '%') or (Pos('0b', LowerCase(S)) = 1) then
  begin
    if Pos('0b', LowerCase(S)) = 1 then
      S := Copy(S, 3, Length(S))
    else
      S := Copy(S, 2, Length(S));
    if S = '' then Exit(False);
    VQ := 0;
    for I := 1 to Length(S) do
    begin
      if (S[I] <> '0') and (S[I] <> '1') then Exit(False);
      VQ := (VQ shl 1) or QWord(Ord(S[I]) - Ord('0'));
    end;
    AbsDec := UIntToStr(VQ);
    Exit(True);
  end;

  for I := 1 to Length(S) do
    if not (S[I] in ['0'..'9']) then Exit(False);

  if (not IsNeg) and TryStrToQWord(S, VQ) then
  begin
    AbsDec := UIntToStr(VQ);
    Exit(True);
  end;
  if TryStrToInt64('-' + S, V64) then
  begin
    AbsDec := S;
    Exit(True);
  end;
  AbsDec := S;
  Result := True;
end;

function FormatSMTIntLiteral(const Raw: string; out OutSMT: string): Boolean;
var
  IsNeg: Boolean;
  AbsDec: string;
begin
  OutSMT := '';
  Result := ParseIntLiteralToUInt64OrNeg(Raw, IsNeg, AbsDec);
  if not Result then Exit;
  if IsNeg and (AbsDec <> '0') then
    OutSMT := '(- ' + AbsDec + ')'
  else
    OutSMT := AbsDec;
end;

function ResolveTypeBounds(AModule: TASTModule; const AType: string; out Info: TTypeBoundInfo): Boolean;
var
  Cur, LowS, HighS: string;
  Hops, I: Integer;
  Node: TASTNode;
  AliasD: TASTTypeAliasDecl;
  SubD: TASTSubrangeDecl;
begin
  Info.Supported := False;
  Info.IsBool := False;
  Info.IsSigned := False;
  Info.IsSubrange := False;
  Info.MinSMT := '';
  Info.MaxSMT := '';
  Info.BitWidth := 0;
  Info.CanonType := '';
  Result := False;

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
        AliasD := TASTTypeAliasDecl(Node);
        Cur := Trim(AliasD.TargetType);
        Inc(Hops);
        Break;
      end
      else if (Node is TASTSubrangeDecl) and SameText(TASTSubrangeDecl(Node).Name, Cur) then
      begin
        SubD := TASTSubrangeDecl(Node);
        if FormatSMTIntLiteral(SubD.LowBound, LowS) and FormatSMTIntLiteral(SubD.HighBound, HighS) then
        begin
          Info.Supported := True;
          Info.IsBool := False;
          Info.IsSigned := True;
          Info.IsSubrange := True;
          Info.MinSMT := LowS;
          Info.MaxSMT := HighS;
          Info.BitWidth := 64;
          Info.CanonType := SubD.Name;
          Exit(True);
        end;
        Exit(False);
      end;
      Inc(I);
    end;
    if I >= AModule.Types.Count then Break;
  end;

  Info.CanonType := Cur;
  if SameText(Cur, 'Bool') then
  begin
    Info.Supported := True;
    Info.IsBool := True;
    Exit(True);
  end
  else if SameText(Cur, 'Int8') then
  begin
    Info.Supported := True; Info.IsSigned := True; Info.BitWidth := 8;
    Info.MinSMT := '(- 128)'; Info.MaxSMT := '127'; Exit(True);
  end
  else if SameText(Cur, 'Int16') then
  begin
    Info.Supported := True; Info.IsSigned := True; Info.BitWidth := 16;
    Info.MinSMT := '(- 32768)'; Info.MaxSMT := '32767'; Exit(True);
  end
  else if SameText(Cur, 'Int32') then
  begin
    Info.Supported := True; Info.IsSigned := True; Info.BitWidth := 32;
    Info.MinSMT := '(- 2147483648)'; Info.MaxSMT := '2147483647'; Exit(True);
  end
  else if SameText(Cur, 'Int64') or SameText(Cur, 'ISize') then
  begin
    Info.Supported := True; Info.IsSigned := True; Info.BitWidth := 64;
    Info.MinSMT := '(- 9223372036854775808)'; Info.MaxSMT := '9223372036854775807'; Exit(True);
  end
  else if SameText(Cur, 'UInt8') or SameText(Cur, 'Byte') then
  begin
    Info.Supported := True; Info.IsSigned := False; Info.BitWidth := 8;
    Info.MinSMT := '0'; Info.MaxSMT := '255'; Exit(True);
  end
  else if SameText(Cur, 'UInt16') or SameText(Cur, 'Word') then
  begin
    Info.Supported := True; Info.IsSigned := False; Info.BitWidth := 16;
    Info.MinSMT := '0'; Info.MaxSMT := '65535'; Exit(True);
  end
  else if SameText(Cur, 'UInt32') then
  begin
    Info.Supported := True; Info.IsSigned := False; Info.BitWidth := 32;
    Info.MinSMT := '0'; Info.MaxSMT := '4294967295'; Exit(True);
  end
  else if SameText(Cur, 'UInt64') or SameText(Cur, 'USize') then
  begin
    Info.Supported := True; Info.IsSigned := False; Info.BitWidth := 64;
    Info.MinSMT := '0'; Info.MaxSMT := '18446744073709551615'; Exit(True);
  end;
end;

function BoundsAssertion(const SMTVar: string; const Info: TTypeBoundInfo): string;
begin
  if (not Info.Supported) or Info.IsBool then
    Result := ''
  else
    Result := Format('(and (>= %s %s) (<= %s %s))', [SMTVar, Info.MinSMT, SMTVar, Info.MaxSMT]);
end;

function CreateVerifyEnv(ACounter, APathCount: PInteger; ANeedsDiv: PBoolean;
  AFailedCount, AUnknownCount, AProvedObls, ATotalObls: PInteger; AFailLines: TStringList): TVerifyEnv;
begin
  Result.Decls := TStringList.Create;
  Result.Asserts := TStringList.Create;
  Result.VarNames := TStringList.Create;
  Result.VarSMT := TStringList.Create;
  Result.VarTypes := TStringList.Create;
  Result.WatchSMT := TStringList.Create;
  Result.WatchDisp := TStringList.Create;
  Result.Counter := ACounter;
  Result.PathCount := APathCount;
  Result.NeedsDiv := ANeedsDiv;
  Result.AbortReason := '';
  Result.FailedCount := AFailedCount;
  Result.UnknownCount := AUnknownCount;
  Result.ProvedObls := AProvedObls;
  Result.TotalObls := ATotalObls;
  Result.FailLines := AFailLines;
end;

function CloneVerifyEnv(const Src: TVerifyEnv): TVerifyEnv;
begin
  Result := CreateVerifyEnv(Src.Counter, Src.PathCount, Src.NeedsDiv,
    Src.FailedCount, Src.UnknownCount, Src.ProvedObls, Src.TotalObls, Src.FailLines);
  Result.Decls.AddStrings(Src.Decls);
  Result.Asserts.AddStrings(Src.Asserts);
  Result.VarNames.AddStrings(Src.VarNames);
  Result.VarSMT.AddStrings(Src.VarSMT);
  Result.VarTypes.AddStrings(Src.VarTypes);
  Result.WatchSMT.AddStrings(Src.WatchSMT);
  Result.WatchDisp.AddStrings(Src.WatchDisp);
  Result.AbortReason := Src.AbortReason;
end;

procedure FreeVerifyEnv(var Env: TVerifyEnv);
begin
  Env.Decls.Free;
  Env.Asserts.Free;
  Env.VarNames.Free;
  Env.VarSMT.Free;
  Env.VarTypes.Free;
  Env.WatchSMT.Free;
  Env.WatchDisp.Free;
end;

function LookupEnvVar(const Env: TVerifyEnv; const Name: string; out SMTName, VarType: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  SMTName := '';
  VarType := '';
  for I := Env.VarNames.Count - 1 downto 0 do
    if SameText(Env.VarNames[I], Name) then
    begin
      SMTName := Env.VarSMT[I];
      VarType := Env.VarTypes[I];
      Exit(True);
    end;
end;

procedure SetEnvVar(var Env: TVerifyEnv; const Name, SMTName, VarType: string);
var
  I: Integer;
begin
  for I := 0 to Env.VarNames.Count - 1 do
    if SameText(Env.VarNames[I], Name) then
    begin
      Env.VarSMT[I] := SMTName;
      Env.VarTypes[I] := VarType;
      Exit;
    end;
  Env.VarNames.Add(Name);
  Env.VarSMT.Add(SMTName);
  Env.VarTypes.Add(VarType);
end;

function NextVerifyId(var Env: TVerifyEnv; const Prefix: string): string;
begin
  Inc(Env.Counter^);
  Result := Prefix + '_' + IntToStr(Env.Counter^);
end;

function FindModuleFunction(AModule: TASTModule; const AName: string): TASTFunction;
var
  I: Integer;
  F: TASTFunction;
begin
  Result := nil;
  if not Assigned(AModule) then Exit;
  for I := 0 to AModule.Functions.Count - 1 do
  begin
    F := TASTFunction(AModule.Functions[I]);
    if SameText(F.Name, AName) and (not F.IsInterfaceDecl) then
      Exit(F);
  end;
  for I := 0 to AModule.Functions.Count - 1 do
  begin
    F := TASTFunction(AModule.Functions[I]);
    if SameText(F.Name, AName) then
      Exit(F);
  end;
end;

function FindModuleConstant(AModule: TASTModule; const AName: string): TASTConstDecl;
var
  I: Integer;
begin
  Result := nil;
  if not Assigned(AModule) then Exit;
  for I := 0 to AModule.Constants.Count - 1 do
    if SameText(TASTConstDecl(AModule.Constants[I]).Name, AName) then
      Exit(TASTConstDecl(AModule.Constants[I]));
end;

function BuildSMTQueryText(const Env: TVerifyEnv; const CheckExprSMT, RetExprSMT, RetSort: string;
  WithModel: Boolean): string;
var
  SL: TStringList;
  I: Integer;
  VarsLine: string;
begin
  SL := TStringList.Create;
  try
    SL.Add('(set-logic QF_NIA)');
    if Env.NeedsDiv^ then
    begin
      SL.Add('(define-fun ds_tdiv ((a Int) (b Int)) Int (ite (>= a 0) (ite (> b 0) (div a b) (- (div a (- b)))) (ite (> b 0) (- (div (- a) b)) (div (- a) (- b)))))');
      SL.Add('(define-fun ds_tmod ((a Int) (b Int)) Int (- a (* (ds_tdiv a b) b)))');
    end;
    for I := 0 to Env.Decls.Count - 1 do
      SL.Add(Env.Decls[I]);
    for I := 0 to Env.Asserts.Count - 1 do
      SL.Add(Env.Asserts[I]);
    if (RetExprSMT <> '') and (RetSort <> '') then
    begin
      SL.Add(Format('(declare-const __ret %s)', [RetSort]));
      SL.Add(Format('(assert (= __ret %s))', [RetExprSMT]));
    end;
    SL.Add(Format('(assert (not %s))', [CheckExprSMT]));
    SL.Add('(check-sat)');
    if WithModel and ((Env.WatchSMT.Count > 0) or ((RetExprSMT <> '') and (RetSort <> ''))) then
    begin
      VarsLine := '';
      for I := 0 to Env.WatchSMT.Count - 1 do
      begin
        if VarsLine <> '' then VarsLine := VarsLine + ' ';
        VarsLine := VarsLine + Env.WatchSMT[I];
      end;
      if (RetExprSMT <> '') and (RetSort <> '') then
      begin
        if VarsLine <> '' then VarsLine := VarsLine + ' ';
        VarsLine := VarsLine + '__ret';
      end;
      SL.Add('(get-value (' + VarsLine + '))');
    end;
    Result := SL.Text;
  finally
    SL.Free;
  end;
end;

function RunSMTScript(const SolverKind, SolverPath: string; TimeoutMs: Integer;
  const ScriptText: string; WantModel: Boolean; out RawOut: string): string;
var
  TmpFile, Params, L, Word1: string;
  SL: TStringList;
  TimeoutSec, I: Integer;
begin
  Result := 'error';
  RawOut := '';
  TmpFile := IncludeTrailingPathDelimiter(GetTempDir) + 'delsafe_verify_' + IntToStr(Random(999999)) + '.smt2';
  SL := TStringList.Create;
  try
    SL.Text := ScriptText;
    SL.SaveToFile(TmpFile);
    try
      TimeoutSec := Max(1, (TimeoutMs + 999) div 1000);
      if SolverKind = 'z3' then
        Params := Format('-T:%d "%s"', [TimeoutSec, TmpFile])
      else if WantModel then
        Params := Format('--lang smt2 --produce-models --tlimit=%d "%s"', [TimeoutMs, TmpFile])
      else
        Params := Format('--lang smt2 --tlimit=%d "%s"', [TimeoutMs, TmpFile]);

      RunCommandCapture(SolverPath, Params, '', RawOut);
      SL.Text := StringReplace(RawOut, #13, '', [rfReplaceAll]);
      for I := 0 to SL.Count - 1 do
      begin
        L := Trim(SL[I]);
        if L = '' then Continue;
        Word1 := LowerCase(L);
        if (Word1 = 'unsat') or (Pos('unsat', Word1) = 1) then Exit('unsat');
        if (Word1 = 'sat') or (Pos('sat', Word1) = 1) then Exit('sat');
        if (Word1 = 'unknown') or (Pos('unknown', Word1) = 1) then Exit('unknown');
        if Pos('error', Word1) > 0 then Exit('error');
      end;
      Result := 'unknown';
    finally
      if FileExists(TmpFile) then
        DeleteFile(TmpFile);
    end;
  finally
    SL.Free;
  end;
end;

function ParseGetValuePairs(const RawOut: string; WatchSMT, WatchDisp: TStringList; HasRet: Boolean): string;
var
  S, Tok, Name, ValStr: string;
  I, N, Depth: Integer;
  Pairs: TStringList;

  function ReadSexps(var Idx: Integer): string;
  var
    StartP, D: Integer;
  begin
    while (Idx <= N) and (S[Idx] in [' ', #9, #10, #13]) do Inc(Idx);
    if Idx > N then Exit('');
    if S[Idx] = '(' then
    begin
      StartP := Idx;
      D := 0;
      while Idx <= N do
      begin
        if S[Idx] = '(' then Inc(D)
        else if S[Idx] = ')' then Dec(D);
        Inc(Idx);
        if D = 0 then Break;
      end;
      Result := Copy(S, StartP, Idx - StartP);
    end
    else
    begin
      StartP := Idx;
      while (Idx <= N) and not (S[Idx] in [' ', #9, #10, #13, '(', ')']) do
        Inc(Idx);
      Result := Copy(S, StartP, Idx - StartP);
    end;
  end;

  function NormalizeSMTVal(const V: string): string;
  var
    Inner: string;
  begin
    Inner := Trim(V);
    if (Length(Inner) >= 4) and (Copy(Inner, 1, 2) = '(-') and (Inner[Length(Inner)] = ')') then
      Result := '-' + Trim(Copy(Inner, 3, Length(Inner) - 3))
    else
      Result := Inner;
  end;

  function PrettyVarName(const SMTN: string): string;
  var
    K: Integer;
  begin
    if SMTN = '__ret' then Exit('result');
    for K := 0 to WatchSMT.Count - 1 do
      if WatchSMT[K] = SMTN then
        Exit(WatchDisp[K]);
    Result := SMTN;
  end;

var
  PairSexp, RetPart: string;
  J: Integer;
begin
  Result := '';
  RetPart := '';
  S := RawOut;
  // Find second line / outer '((' list
  I := Pos('((', S);
  if I <= 0 then Exit;
  Delete(S, 1, I); // skip outer '(' so we read inner '(name val)' items
  N := Length(S);
  I := 1;
  Pairs := TStringList.Create;
  try
    while I <= N do
    begin
      while (I <= N) and (S[I] in [' ', #9, #10, #13]) do Inc(I);
      if (I > N) or (S[I] = ')') then Break;
      if S[I] <> '(' then
      begin
        Inc(I);
        Continue;
      end;
      PairSexp := ReadSexps(I);
      // Parse inside PairSexp: '(name val)'
      Tok := Copy(PairSexp, 2, Length(PairSexp) - 2);
      Depth := Length(Tok);
      J := 1;
      while (J <= Depth) and (Tok[J] in [' ', #9, #10, #13]) do Inc(J);
      Name := '';
      while (J <= Depth) and not (Tok[J] in [' ', #9, #10, #13]) do
      begin
        Name := Name + Tok[J];
        Inc(J);
      end;
      ValStr := NormalizeSMTVal(Copy(Tok, J, Depth));
      if (Name <> '') and (ValStr <> '') then
      begin
        if (Name = '__ret') and HasRet then
          RetPart := ' -> result = ' + ValStr
        else
          Pairs.Add(PrettyVarName(Name) + ' = ' + ValStr);
      end;
    end;
    for I := 0 to Pairs.Count - 1 do
    begin
      if Result <> '' then Result := Result + ', ';
      Result := Result + Pairs[I];
    end;
    Result := Result + RetPart;
  finally
    Pairs.Free;
  end;
end;

function VerifyObligation(AModule: TASTModule; const Opts: TVerifyOptions;
  const SolverKind, SolverPath, FuncName: string; var Env: TVerifyEnv;
  const OblKind, OblDesc, CheckExprSMT, RetExprSMT, RetSort: string;
  Line, Col: Integer): Boolean;
var
  Script, Status, RawOut, ModelStr, Msg: string;
begin
  Result := True;
  if Env.AbortReason <> '' then Exit;
  Inc(Env.TotalObls^);

  Script := BuildSMTQueryText(Env, CheckExprSMT, RetExprSMT, RetSort, False);
  if Opts.EmitSMT then
  begin
    WriteLn(Format('--- SMT-LIB 2 [%s :: %s @ %d:%d] ---', [FuncName, OblKind, Line, Col]));
    WriteLn(Script);
  end;

  Status := RunSMTScript(SolverKind, SolverPath, Opts.TimeoutMs, Script, False, RawOut);
  if Status = 'unsat' then
  begin
    Inc(Env.ProvedObls^);
    Exit(True);
  end
  else if Status = 'sat' then
  begin
    Inc(Env.FailedCount^);
    Script := BuildSMTQueryText(Env, CheckExprSMT, RetExprSMT, RetSort, True);
    RunSMTScript(SolverKind, SolverPath, Opts.TimeoutMs, Script, True, RawOut);
    ModelStr := ParseGetValuePairs(RawOut, Env.WatchSMT, Env.WatchDisp, (RetExprSMT <> '') and (RetSort <> ''));
    Msg := Format('            %s violation at line %d:%d (%s)', [OblKind, Line, Col, OblDesc]);
    if ModelStr <> '' then
      Msg := Msg + LineEnding + Format('            Counterexample: %s', [ModelStr]);
    Env.FailLines.Add(Msg);
    Exit(False);
  end
  else
  begin
    Inc(Env.UnknownCount^);
    Env.FailLines.Add(Format('            %s inconclusive (%s) at line %d:%d (%s)',
      [OblKind, Status, Line, Col, OblDesc]));
    Exit(False);
  end;
end;

function InferVerifyExprType(AModule: TASTModule; const Env: TVerifyEnv; Expr: TASTExpr;
  const FallbackType: string): string;
var
  T1, T2: string;
  CDecl: TASTConstDecl;
  CalleeFn: TASTFunction;
  B1, B2: TTypeBoundInfo;
begin
  Result := FallbackType;
  if not Assigned(Expr) then Exit;
  if Expr is TASTLiteralExpr then
  begin
    if TASTLiteralExpr(Expr).Kind = lkBool then Exit('Bool');
    if TASTLiteralExpr(Expr).Kind = lkInt then Exit('Int64');
  end
  else if Expr is TASTIdentifierExpr then
  begin
    if LookupEnvVar(Env, TASTIdentifierExpr(Expr).Name, T1, T2) then Exit(T2);
    CDecl := FindModuleConstant(AModule, TASTIdentifierExpr(Expr).Name);
    if Assigned(CDecl) then
    begin
      if CDecl.TypeName <> '' then Exit(CDecl.TypeName);
      Exit(InferVerifyExprType(AModule, Env, CDecl.ValueExpr, FallbackType));
    end;
  end
  else if Expr is TASTCastExpr then
    Exit(TASTCastExpr(Expr).TargetType)
  else if Expr is TASTUnaryExpr then
  begin
    if SameText(TASTUnaryExpr(Expr).Op, 'not') then Exit('Bool');
    Exit(InferVerifyExprType(AModule, Env, TASTUnaryExpr(Expr).Expr, FallbackType));
  end
  else if Expr is TASTBinaryExpr then
  begin
    T1 := LowerCase(Trim(TASTBinaryExpr(Expr).Op));
    if (T1 = '=') or (T1 = '<>') or (T1 = '<') or (T1 = '<=') or (T1 = '>') or (T1 = '>=') or
       (T1 = 'and') or (T1 = 'or') or (T1 = 'xor') or (T1 = 'implies') then
      Exit('Bool');
    T1 := InferVerifyExprType(AModule, Env, TASTBinaryExpr(Expr).Left, FallbackType);
    T2 := InferVerifyExprType(AModule, Env, TASTBinaryExpr(Expr).Right, FallbackType);
    if ResolveTypeBounds(AModule, T1, B1) and ResolveTypeBounds(AModule, T2, B2) and
       B1.Supported and B2.Supported and (not B1.IsBool) and (not B2.IsBool) then
    begin
      if (B1.BitWidth > B2.BitWidth) and (not B1.IsSubrange) then Exit(T1);
      if (B2.BitWidth > B1.BitWidth) and (not B2.IsSubrange) then Exit(T2);
    end;
    Exit(T1);
  end
  else if Expr is TASTIfExpr then
    Exit(InferVerifyExprType(AModule, Env, TASTIfExpr(Expr).ThenExpr, FallbackType))
  else if Expr is TASTCallExpr then
  begin
    if SameText(TASTCallExpr(Expr).Callee, 'Abs') or SameText(TASTCallExpr(Expr).Callee, 'Min') or
       SameText(TASTCallExpr(Expr).Callee, 'Max') or SameText(TASTCallExpr(Expr).Callee, 'Clamp') then
    begin
      if TASTCallExpr(Expr).Args.Count > 0 then
        Exit(InferVerifyExprType(AModule, Env, TASTCallArg(TASTCallExpr(Expr).Args[0]).Expr, FallbackType));
    end;
    CalleeFn := FindModuleFunction(AModule, TASTCallExpr(Expr).Callee);
    if Assigned(CalleeFn) and (CalleeFn.ReturnType <> '') then
      Exit(CalleeFn.ReturnType);
  end;
end;

function TranslateExprToSMT(AModule: TASTModule; const Opts: TVerifyOptions;
  const SolverKind, SolverPath, FuncName: string; var Env: TVerifyEnv;
  Expr: TASTExpr; const ExpectedType: string; const ResultSMT, ResultType: string;
  EmitObligations: Boolean): string;
var
  Lit: TASTLiteralExpr;
  Id: TASTIdentifierExpr;
  Un: TASTUnaryExpr;
  Bin: TASTBinaryExpr;
  CastE: TASTCastExpr;
  IfE: TASTIfExpr;
  CallE: TASTCallExpr;
  LStr, RStr, CondStr, TStr, EStr, OpL, OpType, CallRetVar, BndAssert: string;
  CDecl: TASTConstDecl;
  CalleeFn: TASTFunction;
  SubEnv: TVerifyEnv;
  ArgSMTs, ArgTypes: array of string;
  BInfo: TTypeBoundInfo;
  I: Integer;
begin
  Result := '';
  if Env.AbortReason <> '' then Exit;
  if not Assigned(Expr) then
  begin
    Env.AbortReason := 'nil expression encountered';
    Exit;
  end;

  if Expr is TASTLiteralExpr then
  begin
    Lit := TASTLiteralExpr(Expr);
    if Lit.Kind = lkBool then
    begin
      if SameText(Lit.Value, 'true') then Exit('true') else Exit('false');
    end
    else if Lit.Kind = lkInt then
    begin
      if FormatSMTIntLiteral(Lit.Value, Result) then Exit;
      Env.AbortReason := 'unsupported integer literal "' + Lit.Value + '"';
      Exit('');
    end
    else
    begin
      Env.AbortReason := 'non-integer/bool literal outside verifiable subset';
      Exit('');
    end;
  end;

  if Expr is TASTIdentifierExpr then
  begin
    Id := TASTIdentifierExpr(Expr);
    if SameText(Id.Name, 'result') and (ResultSMT <> '') then
      Exit(ResultSMT);
    if LookupEnvVar(Env, Id.Name, LStr, OpType) then
      Exit(LStr);
    CDecl := FindModuleConstant(AModule, Id.Name);
    if Assigned(CDecl) and Assigned(CDecl.ValueExpr) then
      Exit(TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
        CDecl.ValueExpr, CDecl.TypeName, ResultSMT, ResultType, False));
    Env.AbortReason := 'unsupported identifier "' + Id.Name + '"';
    Exit('');
  end;

  if Expr is TASTCastExpr then
  begin
    CastE := TASTCastExpr(Expr);
    if not ResolveTypeBounds(AModule, CastE.TargetType, BInfo) or (not BInfo.Supported) then
    begin
      Env.AbortReason := 'unsupported cast target "' + CastE.TargetType + '"';
      Exit('');
    end;
    LStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
      CastE.Expr, CastE.TargetType, ResultSMT, ResultType, EmitObligations);
    if Env.AbortReason <> '' then Exit('');
    if EmitObligations and (not BInfo.IsBool) then
    begin
      BndAssert := BoundsAssertion(LStr, BInfo);
      VerifyObligation(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
        'cast-range', Format('value fits in "%s"', [CastE.TargetType]), BndAssert, '', '', CastE.Line, CastE.Col);
    end;
    Exit(LStr);
  end;

  if Expr is TASTUnaryExpr then
  begin
    Un := TASTUnaryExpr(Expr);
    LStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
      Un.Expr, ExpectedType, ResultSMT, ResultType, EmitObligations);
    if Env.AbortReason <> '' then Exit('');
    if SameText(Un.Op, 'not') then Exit('(not ' + LStr + ')')
    else if Un.Op = '+' then Exit(LStr)
    else if Un.Op = '-' then
    begin
      Result := '(- ' + LStr + ')';
      OpType := InferVerifyExprType(AModule, Env, Un.Expr, ExpectedType);
      if EmitObligations and Opts.CheckOverflow and
         ResolveTypeBounds(AModule, OpType, BInfo) and BInfo.Supported and (not BInfo.IsBool) and
         (not BInfo.IsSubrange) then
      begin
        VerifyObligation(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
          'overflow', Format('unary negation fits in "%s"', [BInfo.CanonType]),
          BoundsAssertion(Result, BInfo), '', '', Un.Line, Un.Col);
      end;
      Exit;
    end
    else
    begin
      Env.AbortReason := 'unsupported unary operator "' + Un.Op + '"';
      Exit('');
    end;
  end;

  if Expr is TASTBinaryExpr then
  begin
    Bin := TASTBinaryExpr(Expr);
    OpL := LowerCase(Trim(Bin.Op));
    LStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
      Bin.Left, ExpectedType, ResultSMT, ResultType, EmitObligations);
    if Env.AbortReason <> '' then Exit('');
    RStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
      Bin.Right, ExpectedType, ResultSMT, ResultType, EmitObligations);
    if Env.AbortReason <> '' then Exit('');

    if OpL = '=' then Exit(Format('(= %s %s)', [LStr, RStr]))
    else if OpL = '<>' then Exit(Format('(not (= %s %s))', [LStr, RStr]))
    else if (OpL = '<') or (OpL = '<=') or (OpL = '>') or (OpL = '>=') then
      Exit(Format('(%s %s %s)', [OpL, LStr, RStr]))
    else if (OpL = 'and') or (OpL = 'or') or (OpL = 'xor') then
      Exit(Format('(%s %s %s)', [OpL, LStr, RStr]))
    else if OpL = 'implies' then
      Exit(Format('(=> %s %s)', [LStr, RStr]))
    else if (OpL = '+') or (OpL = '-') or (OpL = '*') then
    begin
      Result := Format('(%s %s %s)', [OpL, LStr, RStr]);
      OpType := ExpectedType;
      if OpType = '' then OpType := InferVerifyExprType(AModule, Env, Bin, 'Int32');
      if EmitObligations and Opts.CheckOverflow and
         ResolveTypeBounds(AModule, OpType, BInfo) and BInfo.Supported and (not BInfo.IsBool) and
         (not BInfo.IsSubrange) then
      begin
        VerifyObligation(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
          'overflow', Format('"%s" result fits in "%s"', [OpL, BInfo.CanonType]),
          BoundsAssertion(Result, BInfo), '', '', Bin.Line, Bin.Col);
      end;
      Exit;
    end
    else if (OpL = 'div') or (OpL = 'mod') then
    begin
      Env.NeedsDiv^ := True;
      if EmitObligations then
        VerifyObligation(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
          'div-by-zero', Format('divisor <> 0 for "%s"', [OpL]),
          Format('(not (= %s 0))', [RStr]), '', '', Bin.Line, Bin.Col);
      if OpL = 'div' then
        Exit(Format('(ds_tdiv %s %s)', [LStr, RStr]))
      else
        Exit(Format('(ds_tmod %s %s)', [LStr, RStr]));
    end
    else
    begin
      Env.AbortReason := 'unsupported binary operator "' + Bin.Op + '"';
      Exit('');
    end;
  end;

  if Expr is TASTIfExpr then
  begin
    IfE := TASTIfExpr(Expr);
    CondStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
      IfE.Condition, 'Bool', ResultSMT, ResultType, EmitObligations);
    if Env.AbortReason <> '' then Exit('');
    TStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
      IfE.ThenExpr, ExpectedType, ResultSMT, ResultType, EmitObligations);
    if Env.AbortReason <> '' then Exit('');
    EStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
      IfE.ElseExpr, ExpectedType, ResultSMT, ResultType, EmitObligations);
    if Env.AbortReason <> '' then Exit('');
    Exit(Format('(ite %s %s %s)', [CondStr, TStr, EStr]));
  end;

  if Expr is TASTCallExpr then
  begin
    CallE := TASTCallExpr(Expr);
    if CallE.IsIndirectCall or Assigned(CallE.CalleeExpr) or CallE.IsQualified then
    begin
      Env.AbortReason := 'indirect/qualified call "' + CallE.Callee + '" unsupported in verifier MVP';
      Exit('');
    end;

    if SameText(CallE.Callee, 'Abs') and (CallE.Args.Count = 1) then
    begin
      LStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
        TASTCallArg(CallE.Args[0]).Expr, ExpectedType, ResultSMT, ResultType, EmitObligations);
      if Env.AbortReason <> '' then Exit('');
      Exit(Format('(ite (>= %s 0) %s (- %s))', [LStr, LStr, LStr]));
    end;
    if SameText(CallE.Callee, 'Min') and (CallE.Args.Count = 2) then
    begin
      LStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
        TASTCallArg(CallE.Args[0]).Expr, ExpectedType, ResultSMT, ResultType, EmitObligations);
      RStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
        TASTCallArg(CallE.Args[1]).Expr, ExpectedType, ResultSMT, ResultType, EmitObligations);
      if Env.AbortReason <> '' then Exit('');
      Exit(Format('(ite (<= %s %s) %s %s)', [LStr, RStr, LStr, RStr]));
    end;
    if SameText(CallE.Callee, 'Max') and (CallE.Args.Count = 2) then
    begin
      LStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
        TASTCallArg(CallE.Args[0]).Expr, ExpectedType, ResultSMT, ResultType, EmitObligations);
      RStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
        TASTCallArg(CallE.Args[1]).Expr, ExpectedType, ResultSMT, ResultType, EmitObligations);
      if Env.AbortReason <> '' then Exit('');
      Exit(Format('(ite (>= %s %s) %s %s)', [LStr, RStr, LStr, RStr]));
    end;
    if SameText(CallE.Callee, 'Clamp') and (CallE.Args.Count = 3) then
    begin
      CondStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
        TASTCallArg(CallE.Args[0]).Expr, ExpectedType, ResultSMT, ResultType, EmitObligations);
      LStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
        TASTCallArg(CallE.Args[1]).Expr, ExpectedType, ResultSMT, ResultType, EmitObligations);
      RStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
        TASTCallArg(CallE.Args[2]).Expr, ExpectedType, ResultSMT, ResultType, EmitObligations);
      if Env.AbortReason <> '' then Exit('');
      Exit(Format('(ite (< %s %s) %s (ite (> %s %s) %s %s))', [CondStr, LStr, LStr, CondStr, RStr, RStr, CondStr]));
    end;

    CalleeFn := FindModuleFunction(AModule, CallE.Callee);
    if (not Assigned(CalleeFn)) or CalleeFn.IsExtern or CalleeFn.IsProcedure or
       (CalleeFn.Params.Count <> CallE.Args.Count) then
    begin
      Env.AbortReason := 'call "' + CallE.Callee + '" is external, I/O, or unsupported in verifier MVP';
      Exit('');
    end;
    if not ResolveTypeBounds(AModule, CalleeFn.ReturnType, BInfo) or (not BInfo.Supported) then
    begin
      Env.AbortReason := 'callee "' + CalleeFn.Name + '" returns unsupported type "' + CalleeFn.ReturnType + '"';
      Exit('');
    end;

    SetLength(ArgSMTs, CallE.Args.Count);
    SetLength(ArgTypes, CallE.Args.Count);
    for I := 0 to CallE.Args.Count - 1 do
    begin
      ArgTypes[I] := TASTParam(CalleeFn.Params[I]).TypeName;
      ArgSMTs[I] := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
        TASTCallArg(CallE.Args[I]).Expr, ArgTypes[I], ResultSMT, ResultType, EmitObligations);
      if Env.AbortReason <> '' then Exit('');
    end;

    SubEnv := CloneVerifyEnv(Env);
    try
      for I := 0 to CalleeFn.Params.Count - 1 do
        SetEnvVar(SubEnv, TASTParam(CalleeFn.Params[I]).Name, ArgSMTs[I], ArgTypes[I]);

      if EmitObligations then
      begin
        for I := 0 to CalleeFn.Requires.Count - 1 do
        begin
          TStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, SubEnv,
            TASTExpr(CalleeFn.Requires[I]), 'Bool', '', '', False);
          if SubEnv.AbortReason <> '' then
          begin
            Env.AbortReason := SubEnv.AbortReason;
            Exit('');
          end;
          VerifyObligation(AModule, Opts, SolverKind, SolverPath, FuncName, Env,
            'callee-require', Format('precondition #%d of "%s"', [I + 1, CalleeFn.Name]),
            TStr, '', '', CallE.Line, CallE.Col);
        end;
      end;

      CallRetVar := NextVerifyId(Env, '__call');
      if BInfo.IsBool then
        Env.Decls.Add(Format('(declare-const %s Bool)', [CallRetVar]))
      else
      begin
        Env.Decls.Add(Format('(declare-const %s Int)', [CallRetVar]));
        BndAssert := BoundsAssertion(CallRetVar, BInfo);
        if BndAssert <> '' then
          Env.Asserts.Add('(assert ' + BndAssert + ')');
      end;

      for I := 0 to CalleeFn.Ensures.Count - 1 do
      begin
        TStr := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, FuncName, SubEnv,
          TASTExpr(CalleeFn.Ensures[I]), 'Bool', CallRetVar, CalleeFn.ReturnType, False);
        if SubEnv.AbortReason <> '' then
        begin
          Env.AbortReason := SubEnv.AbortReason;
          Exit('');
        end;
        Env.Asserts.Add('(assert ' + TStr + ')');
      end;
      Result := CallRetVar;
    finally
      FreeVerifyEnv(SubEnv);
    end;
    Exit;
  end;

  Env.AbortReason := 'unsupported expression node "' + Expr.ClassName + '"';
end;

procedure VerifyPath(AModule: TASTModule; const Opts: TVerifyOptions;
  const SolverKind, SolverPath: string; Func: TASTFunction;
  var Env: TVerifyEnv; Stmts: TASTNodeList; Idx: Integer;
  ContList: TASTNodeList; ContIdx: Integer);
var
  S: TASTStmt;
  VDStmt: TASTVarDeclStmt;
  VD: TASTVarDecl;
  Ass: TASTAssignStmt;
  IfS: TASTIfStmt;
  RetS: TASTReturnStmt;
  CallS: TASTCallStmt;
  I: Integer;
  NewSMT, RhsSMT, CondSMT, BndAssert, LHSName, LHSType: string;
  BInfo, RetBInfo: TTypeBoundInfo;
  ThenEnv, ElseEnv: TVerifyEnv;
begin
  if Env.AbortReason <> '' then Exit;

  if (not Assigned(Stmts)) or (Idx >= Stmts.Count) then
  begin
    if Assigned(ContList) and (ContIdx < ContList.Count) then
      VerifyPath(AModule, Opts, SolverKind, SolverPath, Func, Env, ContList, ContIdx, nil, 0);
    Exit;
  end;

  S := TASTStmt(Stmts[Idx]);

  if S is TASTVarDeclStmt then
  begin
    VDStmt := TASTVarDeclStmt(S);
    for I := 0 to VDStmt.Decls.Count - 1 do
    begin
      VD := TASTVarDecl(VDStmt.Decls[I]);
      if not ResolveTypeBounds(AModule, VD.TypeName, BInfo) or (not BInfo.Supported) then
      begin
        Env.AbortReason := 'local var "' + VD.Name + '" has unsupported type "' + VD.TypeName + '"';
        Exit;
      end;
      NewSMT := NextVerifyId(Env, VD.Name);
      if BInfo.IsBool then
        Env.Decls.Add(Format('(declare-const %s Bool)', [NewSMT]))
      else
      begin
        Env.Decls.Add(Format('(declare-const %s Int)', [NewSMT]));
        BndAssert := BoundsAssertion(NewSMT, BInfo);
        if BndAssert <> '' then
          Env.Asserts.Add('(assert ' + BndAssert + ')');
      end;
      if Assigned(VD.InitialExpr) then
      begin
        RhsSMT := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, Func.Name, Env,
          VD.InitialExpr, VD.TypeName, '', '', True);
        if Env.AbortReason <> '' then Exit;
        if BInfo.IsSubrange then
          VerifyObligation(AModule, Opts, SolverKind, SolverPath, Func.Name, Env,
            'subrange', Format('initializer fits "%s" [%s..%s]', [VD.TypeName, BInfo.MinSMT, BInfo.MaxSMT]),
            BoundsAssertion(RhsSMT, BInfo), '', '', VD.Line, VD.Col);
        Env.Asserts.Add(Format('(assert (= %s %s))', [NewSMT, RhsSMT]));
      end;
      SetEnvVar(Env, VD.Name, NewSMT, VD.TypeName);
    end;
    VerifyPath(AModule, Opts, SolverKind, SolverPath, Func, Env, Stmts, Idx + 1, ContList, ContIdx);
    Exit;
  end;

  if S is TASTAssignStmt then
  begin
    Ass := TASTAssignStmt(S);
    if not (Ass.Target is TASTIdentifierExpr) then
    begin
      Env.AbortReason := 'non-identifier assignment unsupported in verifier MVP';
      Exit;
    end;
    LHSName := TASTIdentifierExpr(Ass.Target).Name;
    if not LookupEnvVar(Env, LHSName, NewSMT, LHSType) then
    begin
      Env.AbortReason := 'assignment to module/non-local variable "' + LHSName + '"';
      Exit;
    end;
    if not ResolveTypeBounds(AModule, LHSType, BInfo) or (not BInfo.Supported) then
    begin
      Env.AbortReason := 'unsupported assignment type "' + LHSType + '"';
      Exit;
    end;
    RhsSMT := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, Func.Name, Env,
      Ass.Expr, LHSType, '', '', True);
    if Env.AbortReason <> '' then Exit;
    if BInfo.IsSubrange then
      VerifyObligation(AModule, Opts, SolverKind, SolverPath, Func.Name, Env,
        'subrange', Format('assignment fits "%s" [%s..%s]', [LHSType, BInfo.MinSMT, BInfo.MaxSMT]),
        BoundsAssertion(RhsSMT, BInfo), '', '', Ass.Line, Ass.Col);
    NewSMT := NextVerifyId(Env, LHSName);
    if BInfo.IsBool then
      Env.Decls.Add(Format('(declare-const %s Bool)', [NewSMT]))
    else
    begin
      Env.Decls.Add(Format('(declare-const %s Int)', [NewSMT]));
      BndAssert := BoundsAssertion(NewSMT, BInfo);
      if BndAssert <> '' then
        Env.Asserts.Add('(assert ' + BndAssert + ')');
    end;
    Env.Asserts.Add(Format('(assert (= %s %s))', [NewSMT, RhsSMT]));
    SetEnvVar(Env, LHSName, NewSMT, LHSType);
    VerifyPath(AModule, Opts, SolverKind, SolverPath, Func, Env, Stmts, Idx + 1, ContList, ContIdx);
    Exit;
  end;

  if S is TASTIfStmt then
  begin
    IfS := TASTIfStmt(S);
    Inc(Env.PathCount^);
    if Env.PathCount^ > 64 then
    begin
      Env.AbortReason := 'path limit exceeded (> 64 paths)';
      Exit;
    end;
    CondSMT := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, Func.Name, Env,
      IfS.Condition, 'Bool', '', '', True);
    if Env.AbortReason <> '' then Exit;

    ThenEnv := CloneVerifyEnv(Env);
    ElseEnv := CloneVerifyEnv(Env);
    try
      ThenEnv.Asserts.Add(Format('(assert %s)', [CondSMT]));
      VerifyPath(AModule, Opts, SolverKind, SolverPath, Func, ThenEnv, IfS.ThenBranch, 0, Stmts, Idx + 1);
      if ThenEnv.AbortReason <> '' then Env.AbortReason := ThenEnv.AbortReason;

      if Env.AbortReason = '' then
      begin
        ElseEnv.Asserts.Add(Format('(assert (not %s))', [CondSMT]));
        if IfS.ElseBranch.Count > 0 then
          VerifyPath(AModule, Opts, SolverKind, SolverPath, Func, ElseEnv, IfS.ElseBranch, 0, Stmts, Idx + 1)
        else
          VerifyPath(AModule, Opts, SolverKind, SolverPath, Func, ElseEnv, Stmts, Idx + 1, ContList, ContIdx);
        if ElseEnv.AbortReason <> '' then Env.AbortReason := ElseEnv.AbortReason;
      end;
    finally
      FreeVerifyEnv(ThenEnv);
      FreeVerifyEnv(ElseEnv);
    end;
    Exit;
  end;

  if S is TASTCallStmt then
  begin
    CallS := TASTCallStmt(S);
    TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, Func.Name, Env,
      CallS.CallExpr, '', '', '', True);
    if Env.AbortReason <> '' then Exit;
    VerifyPath(AModule, Opts, SolverKind, SolverPath, Func, Env, Stmts, Idx + 1, ContList, ContIdx);
    Exit;
  end;

  if S is TASTReturnStmt then
  begin
    RetS := TASTReturnStmt(S);
    if Func.IsProcedure or SameText(Func.ReturnType, 'Void') or (Func.ReturnType = '') then
    begin
      for I := 0 to Func.Ensures.Count - 1 do
      begin
        RhsSMT := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, Func.Name, Env,
          TASTExpr(Func.Ensures[I]), 'Bool', '', '', False);
        if Env.AbortReason <> '' then Exit;
        VerifyObligation(AModule, Opts, SolverKind, SolverPath, Func.Name, Env,
          'ensure', Format('postcondition #%d holds', [I + 1]), RhsSMT, '', '', RetS.Line, RetS.Col);
      end;
      Exit;
    end;

    if not Assigned(RetS.Expr) then Exit;
    if not ResolveTypeBounds(AModule, Func.ReturnType, RetBInfo) or (not RetBInfo.Supported) then
    begin
      Env.AbortReason := 'unsupported return type "' + Func.ReturnType + '"';
      Exit;
    end;
    RhsSMT := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, Func.Name, Env,
      RetS.Expr, Func.ReturnType, '', '', True);
    if Env.AbortReason <> '' then Exit;

    if RetBInfo.IsSubrange then
    begin
      if RetBInfo.IsBool then LHSName := 'Bool' else LHSName := 'Int';
      VerifyObligation(AModule, Opts, SolverKind, SolverPath, Func.Name, Env,
        'subrange', Format('return fits "%s" [%s..%s]', [Func.ReturnType, RetBInfo.MinSMT, RetBInfo.MaxSMT]),
        BoundsAssertion(RhsSMT, RetBInfo), RhsSMT, LHSName, RetS.Line, RetS.Col);
    end;

    for I := 0 to Func.Ensures.Count - 1 do
    begin
      if RetBInfo.IsBool then LHSName := 'Bool' else LHSName := 'Int';
      CondSMT := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, Func.Name, Env,
        TASTExpr(Func.Ensures[I]), 'Bool', RhsSMT, Func.ReturnType, False);
      if Env.AbortReason <> '' then Exit;
      VerifyObligation(AModule, Opts, SolverKind, SolverPath, Func.Name, Env,
        'ensure', Format('postcondition #%d holds', [I + 1]),
        CondSMT, RhsSMT, LHSName, RetS.Line, RetS.Col);
    end;
    Exit;
  end;

  Env.AbortReason := 'unsupported statement "' + S.ClassName + '" (loops/unsafe/IO skipped in MVP)';
end;

function VerifySingleFunction(AModule: TASTModule; const Opts: TVerifyOptions;
  const SolverKind, SolverPath: string; Func: TASTFunction;
  out StatusTag, StatusDetail: string; FailLines: TStringList;
  out FuncProvedObls, FuncTotalObls, FuncFailed, FuncUnknown: Integer): Boolean;
var
  I, CounterVal, PathCnt: Integer;
  NeedsDivFlag: Boolean;
  Env: TVerifyEnv;
  P: TASTParam;
  VD: TASTVarDecl;
  BInfo: TTypeBoundInfo;
  ReqSMT, BndAssert, InitSMT, NewSMT: string;
begin
  Result := True;
  StatusTag := 'PROVED';
  StatusDetail := '';
  FuncProvedObls := 0;
  FuncTotalObls := 0;
  FuncFailed := 0;
  FuncUnknown := 0;
  CounterVal := 0;
  PathCnt := 0;
  NeedsDivFlag := False;

  if (not Func.IsProcedure) and (Func.ReturnType <> '') and (not SameText(Func.ReturnType, 'Void')) then
  begin
    if not ResolveTypeBounds(AModule, Func.ReturnType, BInfo) or (not BInfo.Supported) then
    begin
      StatusTag := 'SKIPPED';
      StatusDetail := 'unsupported return type "' + Func.ReturnType + '"';
      Exit(True);
    end;
  end;

  Env := CreateVerifyEnv(@CounterVal, @PathCnt, @NeedsDivFlag,
    @FuncFailed, @FuncUnknown, @FuncProvedObls, @FuncTotalObls, FailLines);
  try
    for I := 0 to Func.Params.Count - 1 do
    begin
      P := TASTParam(Func.Params[I]);
      if P.Ownership in [owMutBorrow, owOut] then
      begin
        Env.AbortReason := 'mut borrow / out parameter "' + P.Name + '" unsupported in pure MVP';
        Break;
      end;
      if not ResolveTypeBounds(AModule, P.TypeName, BInfo) or (not BInfo.Supported) then
      begin
        Env.AbortReason := 'unsupported param type "' + P.TypeName + '"';
        Break;
      end;
      if BInfo.IsBool then
        Env.Decls.Add(Format('(declare-const %s Bool)', [P.Name]))
      else
      begin
        Env.Decls.Add(Format('(declare-const %s Int)', [P.Name]));
        BndAssert := BoundsAssertion(P.Name, BInfo);
        if BndAssert <> '' then
          Env.Asserts.Add('(assert ' + BndAssert + ')');
      end;
      SetEnvVar(Env, P.Name, P.Name, P.TypeName);
      Env.WatchSMT.Add(P.Name);
      Env.WatchDisp.Add(P.Name);
    end;

    if Env.AbortReason = '' then
    begin
      for I := 0 to Func.Requires.Count - 1 do
      begin
        ReqSMT := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, Func.Name, Env,
          TASTExpr(Func.Requires[I]), 'Bool', '', '', False);
        if Env.AbortReason <> '' then Break;
        Env.Asserts.Add('(assert ' + ReqSMT + ')');
      end;
    end;

    if Env.AbortReason = '' then
    begin
      for I := 0 to Func.LocalVars.Count - 1 do
      begin
        VD := TASTVarDecl(Func.LocalVars[I]);
        if not ResolveTypeBounds(AModule, VD.TypeName, BInfo) or (not BInfo.Supported) then
        begin
          Env.AbortReason := 'unsupported local var type "' + VD.TypeName + '"';
          Break;
        end;
        NewSMT := NextVerifyId(Env, VD.Name);
        if BInfo.IsBool then
          Env.Decls.Add(Format('(declare-const %s Bool)', [NewSMT]))
        else
        begin
          Env.Decls.Add(Format('(declare-const %s Int)', [NewSMT]));
          BndAssert := BoundsAssertion(NewSMT, BInfo);
          if BndAssert <> '' then
            Env.Asserts.Add('(assert ' + BndAssert + ')');
        end;
        if Assigned(VD.InitialExpr) then
        begin
          InitSMT := TranslateExprToSMT(AModule, Opts, SolverKind, SolverPath, Func.Name, Env,
            VD.InitialExpr, VD.TypeName, '', '', True);
          if Env.AbortReason <> '' then Break;
          Env.Asserts.Add(Format('(assert (= %s %s))', [NewSMT, InitSMT]));
        end;
        SetEnvVar(Env, VD.Name, NewSMT, VD.TypeName);
      end;
    end;

    if Env.AbortReason = '' then
      VerifyPath(AModule, Opts, SolverKind, SolverPath, Func, Env, Func.Body, 0, nil, 0);

    if Env.AbortReason <> '' then
    begin
      StatusTag := 'SKIPPED';
      StatusDetail := Env.AbortReason;
      FuncTotalObls := 0;
      FuncProvedObls := 0;
      FuncFailed := 0;
      FuncUnknown := 0;
      FailLines.Clear;
      Exit(True);
    end;

    if FuncFailed > 0 then
    begin
      StatusTag := 'FAILED';
      Result := False;
    end
    else if FuncUnknown > 0 then
    begin
      StatusTag := 'UNKNOWN';
      Result := False;
    end
    else if FuncTotalObls = 0 then
    begin
      StatusTag := 'PROVED';
      StatusDetail := '0 obligations';
    end
    else
    begin
      StatusTag := 'PROVED';
      StatusDetail := Format('%d/%d obligations', [FuncProvedObls, FuncTotalObls]);
    end;
  finally
    FreeVerifyEnv(Env);
  end;
end;

function VerifyModuleWithSMT(AModule: TASTModule; const Opts: TVerifyOptions; out Summary: TVerifySummary): Boolean;
var
  SolverKind, SolverPath, Tag, Detail: string;
  I, K, FProved, FTotal, FFail, FUnk: Integer;
  Func: TASTFunction;
  FailLines: TStringList;
begin
  Summary.ProvedFuncs := 0;
  Summary.FailedFuncs := 0;
  Summary.SkippedFuncs := 0;
  Summary.UnknownFuncs := 0;
  Summary.TotalObligations := 0;
  Summary.ProvedObligations := 0;
  Summary.FailedObligations := 0;
  Summary.SolverName := '';
  Summary.SolverPath := '';

  if not Assigned(AModule) then Exit(False);
  if not DetectSMTSolver(Opts.Solver, SolverKind, SolverPath) then
  begin
    if Opts.OutputJSON then
      WriteLn('{"error":"no_smt_solver","message":"Could not locate z3 or cvc5 in PATH or DELSAFE_Z3/DELSAFE_CVC5"}')
    else
    begin
      WriteLn(ErrOutput, 'Error: No supported SMT solver found (tried: ', Opts.Solver, ').');
      WriteLn(ErrOutput, 'Install Z3 (`winget install Microsoft.Z3`) or cvc5, or set DELSAFE_Z3 / DELSAFE_CVC5.');
    end;
    Exit(False);
  end;

  Summary.SolverName := SolverKind;
  Summary.SolverPath := SolverPath;

  if not Opts.OutputJSON then
  begin
    WriteLn('========================================================');
    WriteLn(Format('  DelSafe Formal Contract Verifier (%s)', [UpperCase(SolverKind)]));
    WriteLn(Format('  Module: %s | Overflow Checks: %s', [AModule.Name, BoolToStr(Opts.CheckOverflow, 'on', 'off')]));
    WriteLn('========================================================');
  end;

  FailLines := TStringList.Create;
  try
    for I := 0 to AModule.Functions.Count - 1 do
    begin
      Func := TASTFunction(AModule.Functions[I]);
      if (Func.SourceModule <> '') or Func.IsExtern or Func.IsInterfaceDecl or
         (Func.GenericParams.Count > 0) or (Func.GenericParam <> '') then
        Continue;

      FailLines.Clear;
      VerifySingleFunction(AModule, Opts, SolverKind, SolverPath, Func,
        Tag, Detail, FailLines, FProved, FTotal, FFail, FUnk);

      if Tag = 'PROVED' then Inc(Summary.ProvedFuncs)
      else if Tag = 'FAILED' then Inc(Summary.FailedFuncs)
      else if Tag = 'UNKNOWN' then Inc(Summary.UnknownFuncs)
      else Inc(Summary.SkippedFuncs);

      Inc(Summary.TotalObligations, FTotal);
      Inc(Summary.ProvedObligations, FProved);
      Inc(Summary.FailedObligations, FFail);

      if not Opts.OutputJSON then
      begin
        if Detail <> '' then
          WriteLn(Format('  [%-7s] %-22s (%s)', [Tag, Func.Name, Detail]))
        else
          WriteLn(Format('  [%-7s] %-22s', [Tag, Func.Name]));
        for K := 0 to FailLines.Count - 1 do
          WriteLn(FailLines[K]);
      end;
    end;
  finally
    FailLines.Free;
  end;

  if Opts.OutputJSON then
  begin
    WriteLn(Format('{"solver":"%s","module":"%s","proved_funcs":%d,"failed_funcs":%d,"unknown_funcs":%d,"skipped_funcs":%d,"proved_obligations":%d,"total_obligations":%d,"failed_obligations":%d}',
      [SolverKind, AModule.Name, Summary.ProvedFuncs, Summary.FailedFuncs, Summary.UnknownFuncs,
       Summary.SkippedFuncs, Summary.ProvedObligations, Summary.TotalObligations, Summary.FailedObligations]));
  end
  else
  begin
    WriteLn('--------------------------------------------------------');
    WriteLn(Format('  Summary: %d proved | %d failed | %d unknown | %d skipped (%d/%d obligations)',
      [Summary.ProvedFuncs, Summary.FailedFuncs, Summary.UnknownFuncs, Summary.SkippedFuncs,
       Summary.ProvedObligations, Summary.TotalObligations]));
    WriteLn('========================================================');
  end;

  Result := (Summary.FailedFuncs = 0) and (Summary.UnknownFuncs = 0);
end;

end.
