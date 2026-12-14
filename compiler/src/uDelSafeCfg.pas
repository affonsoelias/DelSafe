unit uDelSafeCfg;

{$mode objfpc}{$H+}
{$codepage utf8}

// =============================================================================
// uDelSafeCfg — Conditional Compilation (@cfg) Evaluator
// -----------------------------------------------------------------------------
// Purpose:        Evaluates @cfg(...) predicates (OS, arch, target, freestanding)
//                 and prunes inactive declarations before semantic checks.
// Inputs/Outputs: TASTModule + target OS/arch/backend -> filtered TASTModule.
// Used by:        delsafec.lpr, uDelSafeLSP
// Docs:           docs/compiler-guide/02_FRONTEND_LEXER_AST.md
// =============================================================================

interface

uses
  SysUtils, Classes, uDelSafeAST;

function GetCurrentOSName: string;
function GetCurrentArchName: string;
function EvaluateCfgCondition(const CondStr, TargetOS, TargetBackend: string; IsRelease: Boolean; IsFreestanding: Boolean = False; const TargetArch: string = ''): Boolean;
procedure ApplyCfgToModule(AModule: TASTModule; const TargetOS, TargetBackend: string; IsRelease: Boolean; IsFreestanding: Boolean = False; const TargetArch: string = '');

implementation

function GetCurrentOSName: string;
begin
  {$IFDEF WINDOWS}
  Result := 'windows';
  {$ELSE}
    {$IFDEF DARWIN}
    Result := 'darwin';
    {$ELSE}
    Result := 'linux';
    {$ENDIF}
  {$ENDIF}
end;

function GetCurrentArchName: string;
begin
  {$IFDEF CPUAARCH64}
  Result := 'aarch64';
  {$ELSE}
    {$IFDEF CPUARM64}
    Result := 'aarch64';
    {$ELSE}
    Result := 'x86_64';
    {$ENDIF}
  {$ENDIF}
end;

function NormalizeCfgOS(const OSName: string): string;
begin
  Result := LowerCase(Trim(OSName));
  if (Result = 'darwin') or (Result = 'macos') then
    Result := 'macos';
end;

function NormalizeCfgArch(const ArchName: string): string;
begin
  Result := LowerCase(Trim(ArchName));
  if (Result = 'amd64') or (Result = 'x64') then
    Result := 'x86_64'
  else if (Result = 'arm64') then
    Result := 'aarch64';
end;

function EvaluateCfgCondition(const CondStr, TargetOS, TargetBackend: string; IsRelease: Boolean; IsFreestanding: Boolean = False; const TargetArch: string = ''): Boolean;
var
  CleanCond, Key, Val, EffOS, EffArch: string;
  PosEq: Integer;
  IsNegated: Boolean;
begin
  Result := True;
  CleanCond := Trim(CondStr);
  if CleanCond = '' then Exit(True);

  EffOS := NormalizeCfgOS(TargetOS);
  if EffOS = '' then EffOS := NormalizeCfgOS(GetCurrentOSName);
  if Trim(TargetArch) <> '' then
    EffArch := NormalizeCfgArch(TargetArch)
  else
    EffArch := GetCurrentArchName;

  IsNegated := False;
  if (Copy(CleanCond, 1, 4) = 'not(') and (CleanCond[Length(CleanCond)] = ')') then
  begin
    IsNegated := True;
    CleanCond := Trim(Copy(CleanCond, 5, Length(CleanCond) - 5));
  end
  else if (Copy(CleanCond, 1, 4) = 'not ') then
  begin
    IsNegated := True;
    CleanCond := Trim(Copy(CleanCond, 5, Length(CleanCond) - 4));
  end;

  if SameText(CleanCond, 'debug') then
    Result := not IsRelease
  else if SameText(CleanCond, 'release') then
    Result := IsRelease
  else if SameText(CleanCond, 'freestanding') then
    Result := IsFreestanding
  else if SameText(CleanCond, 'hosted') then
    Result := not IsFreestanding
  else if SameText(CleanCond, 'windows') then
    Result := (EffOS = 'windows')
  else if SameText(CleanCond, 'linux') then
    Result := (EffOS = 'linux')
  else if SameText(CleanCond, 'darwin') or SameText(CleanCond, 'macos') then
    Result := (EffOS = 'macos')
  else if SameText(CleanCond, 'x86_64') or SameText(CleanCond, 'amd64') then
    Result := (EffArch = 'x86_64')
  else if SameText(CleanCond, 'aarch64') or SameText(CleanCond, 'arm64') then
    Result := (EffArch = 'aarch64')
  else
  begin
    PosEq := Pos('=', CleanCond);
    if PosEq > 0 then
    begin
      Key := LowerCase(Trim(Copy(CleanCond, 1, PosEq - 1)));
      Val := Trim(Copy(CleanCond, PosEq + 1, Length(CleanCond)));
      if (Length(Val) >= 2) and (((Val[1] = '"') and (Val[Length(Val)] = '"')) or ((Val[1] = '''') and (Val[Length(Val)] = ''''))) then
        Val := Copy(Val, 2, Length(Val) - 2);
      Val := LowerCase(Trim(Val));

      if (Key = 'target_os') or (Key = 'os') then
        Result := (NormalizeCfgOS(Val) = EffOS)
      else if (Key = 'target_arch') or (Key = 'arch') then
        Result := (NormalizeCfgArch(Val) = EffArch)
      else if (Key = 'target') or (Key = 'backend') then
        Result := (Val = LowerCase(TargetBackend))
      else if Key = 'profile' then
        Result := ((Val = 'freestanding') and IsFreestanding) or ((Val = 'hosted') and (not IsFreestanding))
      else
        Result := True;
    end
    else
      Result := True;
  end;

  if IsNegated then
    Result := not Result;
end;

procedure ApplyCfgToModule(AModule: TASTModule; const TargetOS, TargetBackend: string; IsRelease: Boolean; IsFreestanding: Boolean = False; const TargetArch: string = '');
var
  I: Integer;
  Func: TASTFunction;
  TypeNode: TASTNode;
  RecDecl: TASTRecordDecl;
  EnumDecl: TASTEnumDecl;
  ConstDecl: TASTConstDecl;
  ExtClass: TASTExternClassDecl;
  RemovedPasUnit, EffArch: string;
  J: Integer;
begin
  if not Assigned(AModule) then Exit;
  if Trim(TargetArch) <> '' then
    EffArch := NormalizeCfgArch(TargetArch)
  else
    EffArch := GetCurrentArchName;

  // 0. Filter @cfg-guarded Pascal imports & aliases
  if Assigned(AModule.PascalImports) and Assigned(AModule.PascalImportCfgs) then
  begin
    I := AModule.PascalImports.Count - 1;
    while I >= 0 do
    begin
      if (I < AModule.PascalImportCfgs.Count) and (AModule.PascalImportCfgs[I] <> '') and
         (not EvaluateCfgCondition(AModule.PascalImportCfgs[I], TargetOS, TargetBackend, IsRelease, IsFreestanding, EffArch)) then
      begin
        RemovedPasUnit := AModule.PascalImports[I];
        AModule.PascalImports.Delete(I);
        AModule.PascalImportCfgs.Delete(I);
        if (Assigned(AModule.PascalImportLines)) and (I < AModule.PascalImportLines.Count) then
          AModule.PascalImportLines.Delete(I);
        if Assigned(AModule.PascalImportAliases) then
        begin
          for J := AModule.PascalImportAliases.Count - 1 downto 0 do
            if SameText(AModule.PascalImportAliases.ValueFromIndex[J], RemovedPasUnit) then
              AModule.PascalImportAliases.Delete(J);
        end;
      end;
      Dec(I);
    end;
  end;

  // 0b. Filter extern pascal classes
  if Assigned(AModule.ExternClasses) then
  begin
    I := AModule.ExternClasses.Count - 1;
    while I >= 0 do
    begin
      ExtClass := TASTExternClassDecl(AModule.ExternClasses[I]);
      if (ExtClass.CfgCondition <> '') and not EvaluateCfgCondition(ExtClass.CfgCondition, TargetOS, TargetBackend, IsRelease, IsFreestanding, EffArch) then
        AModule.ExternClasses.Delete(I);
      Dec(I);
    end;
  end;

  // 1. Filter constants
  I := AModule.Constants.Count - 1;
  while I >= 0 do
  begin
    ConstDecl := TASTConstDecl(AModule.Constants[I]);
    if (ConstDecl.CfgCondition <> '') and not EvaluateCfgCondition(ConstDecl.CfgCondition, TargetOS, TargetBackend, IsRelease, IsFreestanding, EffArch) then
    begin
      AModule.Constants.Delete(I);
    end;
    Dec(I);
  end;

  // 2. Filter functions
  I := AModule.Functions.Count - 1;
  while I >= 0 do
  begin
    Func := TASTFunction(AModule.Functions[I]);
    if (Func.CfgCondition <> '') and not EvaluateCfgCondition(Func.CfgCondition, TargetOS, TargetBackend, IsRelease, IsFreestanding, EffArch) then
    begin
      AModule.Functions.Delete(I);
    end;
    Dec(I);
  end;

  // 2. Filter types
  I := AModule.Types.Count - 1;
  while I >= 0 do
  begin
    TypeNode := AModule.Types[I];
    if TypeNode is TASTRecordDecl then
    begin
      RecDecl := TASTRecordDecl(TypeNode);
      if (RecDecl.CfgCondition <> '') and not EvaluateCfgCondition(RecDecl.CfgCondition, TargetOS, TargetBackend, IsRelease, IsFreestanding, EffArch) then
        AModule.Types.Delete(I);
    end
    else if TypeNode is TASTEnumDecl then
    begin
      EnumDecl := TASTEnumDecl(TypeNode);
      if (EnumDecl.CfgCondition <> '') and not EvaluateCfgCondition(EnumDecl.CfgCondition, TargetOS, TargetBackend, IsRelease, IsFreestanding, EffArch) then
        AModule.Types.Delete(I);
    end
    else if TypeNode is TASTArrayDecl then
    begin
      if (TASTArrayDecl(TypeNode).CfgCondition <> '') and not EvaluateCfgCondition(TASTArrayDecl(TypeNode).CfgCondition, TargetOS, TargetBackend, IsRelease, IsFreestanding, EffArch) then
        AModule.Types.Delete(I);
    end
    else if TypeNode is TASTSetDecl then
    begin
      if (TASTSetDecl(TypeNode).CfgCondition <> '') and not EvaluateCfgCondition(TASTSetDecl(TypeNode).CfgCondition, TargetOS, TargetBackend, IsRelease, IsFreestanding, EffArch) then
        AModule.Types.Delete(I);
    end
    else if TypeNode is TASTSubrangeDecl then
    begin
      if (TASTSubrangeDecl(TypeNode).CfgCondition <> '') and not EvaluateCfgCondition(TASTSubrangeDecl(TypeNode).CfgCondition, TargetOS, TargetBackend, IsRelease, IsFreestanding, EffArch) then
        AModule.Types.Delete(I);
    end
    else if TypeNode is TASTMapDecl then
    begin
      if (TASTMapDecl(TypeNode).CfgCondition <> '') and not EvaluateCfgCondition(TASTMapDecl(TypeNode).CfgCondition, TargetOS, TargetBackend, IsRelease, IsFreestanding, EffArch) then
        AModule.Types.Delete(I);
    end
    else if TypeNode is TASTTypeAliasDecl then
    begin
      if (TASTTypeAliasDecl(TypeNode).CfgCondition <> '') and not EvaluateCfgCondition(TASTTypeAliasDecl(TypeNode).CfgCondition, TargetOS, TargetBackend, IsRelease, IsFreestanding, EffArch) then
        AModule.Types.Delete(I);
    end;
    Dec(I);
  end;
end;

end.
