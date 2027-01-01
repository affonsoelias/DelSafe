
Unit uDelSafeEmitterPascal;

{$mode objfpc}{$H+}

// =============================================================================
// uDelSafeEmitterPascal — Free Pascal Code Generator (--target=pascal)
// -----------------------------------------------------------------------------
// Purpose:        Emits clean Object Pascal programs and modular --unit /
//                 --freestanding / BlaiseVue units from a lowered TASTModule.
// Inputs/Outputs: Lowered TASTModule -> Free Pascal .pas source text.
// Used by:        delsafec.lpr, uDelSafeProfiler
// Docs:           docs/compiler-guide/04_BACKENDS_AND_ABI.md
//
// Section Map:
//   - Type & Monad Helpers   : EmitTypeRef, MangleTypeTag, RegisterTask/ChanType
//   - Collections & Monads   : EmitMapRuntime*, EmitPayloadEnumConstructors
//   - Expressions            : EmitExpr (calls, intrinsics, spans, lambdas, match)
//   - Statements & Cleanup   : EmitStmtList, EmitStmt, EmitActiveDefers/Raii
//   - Records, Bitfields     : EmitRecordType (bitpacked record), EmitRecordConstructor
//   - Module Assembly        : EmitModule / runtime helpers / Pascal units (--unit)
// =============================================================================

Interface

Uses 
SysUtils, Classes,
uDelSafeAST, uDelSafeLowering, uDelSafeToolchain;

Type 
  TDelSafeEmitterPascal = Class
    Private 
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
      FGuardBindNames: TStringList;
      FGuardBindExprs: TStringList;
      FMatchBindNames: TStringList;
      FMatchBindTargets: TStringList;
      FMatchBindTypes: TStringList;
      FDynTags: TStringList;
      FDynElems: TStringList;
      FFnTags: TStringList;
      FFnSigs: TStringList;
      FCFnTags: TStringList;
      FCFnSigs: TStringList;
      FEmittedCFnTags: TStringList;
      FSpanTags: TStringList;
      FSpanElems: TStringList;
      FEmittedSpanTags: TStringList;
      FSeparateUnit: Boolean;
      FDirectImports: TStringList;
      FImportedSpanOwners: TStringList;
      FImportedCFnOwners: TStringList;
      FImportedOptOwners: TStringList;
      FImportedResOwners: TStringList;
      FEmittedOptTags: TStringList;
      FEmittedResTags: TStringList;
      FAlignProbeTags: TStringList;
      FAlignProbeTypes: TStringList;
      FEmittedAlignProbes: TStringList;
      FInUnitInterfaceEmit: Boolean;
      FThunkFuncs: TStringList;
      FLambdas: TFPList;
      FTaskTags: TStringList;
      FTaskInners: TStringList;
      FChanTags: TStringList;
      FChanElems: TStringList;
      FSpawns: TFPList;
      FSpawnRefNames: TStringList;
      FSpawnRefTargets: TStringList;
      FToolchain: TToolchainInfo;
      FToolchainLoaded: Boolean;
      FFreestanding: Boolean;
      FSharedRuntime: Boolean;
      FOverflowChecks: Boolean;
      FInConstExpr: Boolean;
      FVolatileReadTypes: TStringList;
      FVolatileWriteTypes: TStringList;
      FEmitSectionsAsm: Boolean;
      FSectionsAsmLines: TStringList;

      Procedure RegisterVolatileType(List: TStringList; Const ElemType: String);
      Procedure EmitVolatileHelpers;
      Function ComputeStaticByteSize(Const ATypeName: String; Depth: Integer = 0): Int64;
      Procedure EmitModuleVarDecl(VarDecl: TASTVarDecl);
      Function SplitCFnType(Const AType: String; ParamTypes: TStringList; out RetType: String): Boolean;
      Function CFnTypeTag(Const AType: String): string;
      Function RegisterCFnType(Const AType: String): string;
      Function CFnUsesPrivateType(Const AType: String): Boolean;
      Function IsSpanType(Const AType: String; out ElemType: String): Boolean;
      Function SpanTypeTag(Const ElemType: String): string;
      Function RegisterSpanType(Const AType: String): string;
      Function RegisterAlignProbe(Const AType: String): string;
      Function SpanUsesPrivateType(Const AType: String): Boolean;
      Function FindDirectImportUnit(Const ModName: String): string;
      Procedure CollectImportedSynthOwners(AModule: TASTModule);
      Function ResolveCrossUnitSynthType(Const AType: String; out SynthTypeName, CanonicalOwner: String): Boolean;
      Function ComputeRecordNaturalAlign(Rec: TASTRecordDecl): Integer;
      Function ExprUsesTypeLayout(Expr: TASTExpr): Boolean;
      Function IsUnionType(Const AType: String): Boolean;
      Procedure EmitAlignProbeTypes;
      Procedure EmitSpanRuntimeHelpers(DeclOnly: Boolean);
      Procedure EmitBitHelpers(DeclOnly: Boolean);
      Function ResolveIntArithTag(Const LType, RType: String): string;
      Procedure EmitOverflowAndWrappingHelpers(Const RefText: String);
      Function AtomicTypeTag(Const AType: String): string;
      Function UsesAtomicHelpers(Const RefText: String): Boolean;
      Procedure EmitAtomicHelpers(Const RefText: String);
      Function IsWholeIdentInText(Const Haystack, Ident: String): Boolean;
      Function DeriveHelperMethodName(Const RecName: String; Func: TASTFunction): string;
      Function BuildHelperMethodSig(Const RecName, AMethodName: String; Func: TASTFunction; IncludeClassPrefix: Boolean): string;
      Procedure EmitPascalRecordHelpers(AModule: TASTModule; Const PubTypeUsed, FuncUsed: Array Of Boolean; IsInterface: Boolean);
      Procedure EmitCAbiTypeDecls(Const RefText: String);
      Procedure EmitStaticLinkLibDirectives;

      Function ResolvePascalExternLib(Const LibName: String): string;

      Procedure Emit(Const Line: String = '');
      Procedure IncIndent;
      Procedure DecIndent;
      Function IndentStr: string;
      Procedure EmitActiveDefers(DownToIndex: Integer = 0);
      Function FindFunction(Const AName: String): TASTFunction;
      Function FindDropFunc(Const ATypeName: String): TASTFunction;
      Function RaiiExprUsesVar(Expr: TASTExpr; Const AVarName: String): Boolean;
      Function IsNonBorrowArgCapture(Call: TASTCallExpr; ArgIdx: Integer):

                                                                         Boolean
      ;
      Function IsVarEscapedInStmts(Const AVarName: String; Stmts: TASTNodeList):

                                                                         Boolean
      ;
      Procedure RegisterRaiiVar(Const AVarName, ATypeName: String; ScopeStmts:
                                TASTNodeList);
      Procedure EmitRaiiCleanupFor(Const AVarName, ATypeName: String);
      Procedure EmitActiveRaii(DownToIndex: Integer = 0);
      Procedure EmitStmtList(List: TASTNodeList; IsLoopBody: Boolean = False);

      Function IsEnumName(Const AName: String): Boolean;
      Function FindEnumDecl(Const AName: String): TASTEnumDecl;
      Function FindEnumVariantUnqualified(Const AName: String; out Enm:
                                          TASTEnumDecl; out VarN:
                                          TASTEnumVariant): Boolean;
      Function IsRecordName(Const AName: String): Boolean;
      Function IsModulePrefixName(Const AName: String): Boolean;
      Function ResolveAliasType(Const AType: String): string;
      Function IsSetType(Const AName: String): Boolean;
      Function IsDynamicArrayType(Const AType: String): Boolean;
      Function IsValueOptionType(Const AType: String): Boolean;
      Function SplitResultTypes(Const AType: String; out ValType, ErrType:
                                String): Boolean;
      Function SplitFnType(Const AType: String; ParamTypes: TStringList; out
                           RetType: String): Boolean;
      Function FnTypeTag(Const AType: String): string;
      Procedure RegisterFnType(Const AType: String);
      Procedure RegisterLambda(Lambda: TASTLambdaExpr);
      Procedure RegisterThunkFunc(Const FuncName: String);
      Procedure EmitFnRuntimeHelpers(DeclOnly: Boolean);
      Procedure EmitLambdaAndThunkDecls(ForwardOnly: Boolean);
      Function RegisterTaskType(Const AType: String): string;
      Function RegisterChanType(Const AType: String; OptTags, OptInners:
                                TStrings): string;
      Procedure RegisterSpawn(Spawn: TASTSpawnExpr);
      Procedure EmitChanRuntimeHelpers(OptTags, OptInners: TStrings; DeclOnly:
                                       Boolean);
      Procedure EmitSpawnDecls(ForwardOnly: Boolean);
      Function MangleTypeTag(Const AType: String): string;
      Function IsCompoundMonadType(Const AType: String): Boolean;
      Function IsTypedValueOption(Const AType: String; out InnerT: String):

                                                                         Boolean
      ;
      Function IsTypedResult(Const AType: String; out ValT, ErrT: String):

                                                                         Boolean
      ;
      Function SafeUnwrapGeneric(Const AType, Prefix: String): string;
      Procedure PushMatchBindings(CaseNode: TASTMatchCase; Const MatchedType:
                                  String);
      Procedure PopMatchBindings(Count: Integer);
      Function GetMatchArmBindingCount(CaseNode: TASTMatchCase): Integer;
      Procedure GetMatchArmBindingInfo(CaseNode: TASTMatchCase; Idx: Integer;
                                       Const MatchedType: String;
                                       out BindName, TargetVar, BindType: String
      );
      Procedure CollectTypedMonadsFromType(Const AType: String; OptTags,
                                           OptInners, ResTags, ResVals, ResErrs:
                                           TStrings);
      Procedure CollectTypedMonadsFromExpr(Expr: TASTExpr; OptTags, OptInners,
                                           ResTags, ResVals, ResErrs: TStrings);
      Procedure CollectTypedMonadsFromStmts(Stmts: TASTNodeList; OptTags,
                                            OptInners, ResTags, ResVals, ResErrs
                                            : TStrings);
      Procedure CollectTypedMonadsFromModule(AModule: TASTModule; OptTags,
                                             OptInners, ResTags, ResVals,
                                             ResErrs: TStrings);
      Procedure EmitTypedOptionDecl(Const Tag, InnerT: String);
      Procedure EmitTypedResultDecl(Const Tag, ValT, ErrT: String);
      Procedure EmitTypedMonadHelpers(OptTags, OptInners, ResTags, ResVals,
                                      ResErrs: TStrings; DeclOnly: Boolean);
      Procedure EmitPayloadEnumConstructors(Enm: TASTEnumDecl; DeclOnly: Boolean
      );
      Procedure EmitTopologicalTypesAndMonads(Const TypeUsed: Array Of Boolean;
                                              OptTags, OptInners: TStrings;
                                              Const OptUsed: Array Of Boolean;
                                              ResTags, ResVals, ResErrs:
                                              TStrings; Const ResUsed: Array Of
                                              Boolean);
      Function IsTypeIdentifier(Const AName: String): Boolean;
      Function IsDefaultCallExpr(Expr: TASTExpr): Boolean;
      Function EmitSizeOfTypeExpr(Const ATypeStr: String): string;
      Function EmitMonadFieldExtract(Const ExprStr, FieldType, NumField,
                                     StrField: String): string;
      Procedure EmitArrayLiteralAssign(Const TargetStr, TargetType: String;
                                       SetLit: TASTSetLiteralExpr);
      Procedure EmitMapLiteralAssign(Const TargetStr, TargetType: String; MapLit
                                     : TASTMapLiteralExpr);
      Function IsMapType(Const AType: String; out KeyType, ValType: String):

                                                                         Boolean
      ;
      Function MapTag(Const K, V: String): string;
      Function NormalizeIntLit(Const Val: String): string;
      Function GetCollectionElemType(Expr: TASTExpr): string;
      Function IsBuiltinMapSideType(Const AType: String): Boolean;
      Function FindInlineVarType(Stmts: TASTNodeList; Const AName: String):

                                                                          string
      ;
      Procedure CollectAutoVarsFromExpr(Expr: TASTExpr; VarNames, VarTypes:
                                        TStrings; Const SkipNames: TStrings);
      Procedure CollectAutoVarsFromStmts(Stmts: TASTNodeList; VarNames, VarTypes
                                         : TStrings; Const SkipNames: TStrings);
      Procedure CollectMapsFromType(Const AType: String; Tags, Keys, Vals:
                                    TStrings);
      Procedure CollectMapsFromExpr(Expr: TASTExpr; Tags, Keys, Vals: TStrings);
      Procedure CollectMapsFromStmts(Stmts: TASTNodeList; Tags, Keys, Vals:
                                     TStrings);
      Procedure CollectMapsFromModule(AModule: TASTModule; Tags, Keys, Vals:
                                      TStrings);
      Procedure EmitMapRuntimeDecls(Tags, Keys, Vals: TStrings; BuiltinOnly:
                                    Boolean);
      Procedure EmitMapRuntimeHelpers(Tags, Keys, Vals: TStrings; DeclOnly:
                                      Boolean);
      Function EscapePascalString(Const S: String): string;
      Function EscapePascalChar(Const S: String): string;
      Function GetExprTypeName(Expr: TASTExpr): string;
      Function IsPointerTarget(Expr: TASTExpr): Boolean;
      Procedure BuildMatchCaseCond(CaseNode: TASTMatchCase; Const ExprStr,
                                   MatchedType: String;
                                   out CondStr, BindStmt, BindVarType: String;
                                   out IsWildcardArm: Boolean);

      Function EmitTypeRef(Const AType: String): string;
      Function IsSelfRefDynArrayType(Const TypeName, OwnerName: String): Boolean;
      Function EmitSelfAwareFieldType(Const TypeName, OwnerName: String): string;
      Function EmitExpr(Expr: TASTExpr): string;
      Procedure EmitStmt(Stmt: TASTStmt);
      Procedure EmitRecordType(Rec: TASTRecordDecl);
      Procedure EmitRecordConstructor(Rec: TASTRecordDecl);
      Procedure EmitEnumDecl(Enm: TASTEnumDecl);
      Procedure EmitArrayDecl(Arr: TASTArrayDecl);
      Procedure EmitSetDecl(SetD: TASTSetDecl);
      Procedure EmitSubrangeDecl(SubR: TASTSubrangeDecl);
      Procedure EmitMapDecl(MapD: TASTMapDecl);
      Procedure EmitTypeAliasDecl(AliasD: TASTTypeAliasDecl);
      Procedure EmitFunction(Func: TASTFunction);
      Procedure EmitProgramBlock(Prog: TASTProgramBlock);

      Function BuildFuncSig(Func: TASTFunction): string;
      Function BuildRecordConstructorSig(Rec: TASTRecordDecl): string;
      Procedure EmitRuntimeTypeDecls(Const RefText: String; MapTags, MapKeys,
                                     MapVals: TStringList; AsUnit: Boolean;
                                     SkipCoreRuntime: Boolean = False);
      Procedure EmitRuntimeHelpersInterface(Const RefText: String);
      Procedure EmitRuntimeHelpersImplementation(Const RefText: String);
    Public 
      constructor Create;
      destructor Destroy;
      override;
      Function Generate(AModule: TASTModule; AsUnit: Boolean = False; AsLibrary:
                        Boolean = False; SharedRuntime: Boolean = False;
                        Freestanding: Boolean = False; PascalHelpers: Boolean = False): string;
      Class Function GenerateRuntimeUnit: string;
      Class Function GenerateLazarusPackageLpk(Const PkgName: String; UnitFiles: TStrings): string;
      Function GetSectionsAsm: string;
      property OverflowChecks: Boolean read FOverflowChecks write FOverflowChecks;
      property EmitSectionsAsm: Boolean read FEmitSectionsAsm write FEmitSectionsAsm;
      End;

      Implementation

      Function EscapePasIdent(Const AName: String): String;
      Var
        Lo: String;
      Begin
        If AName = '' Then Exit('');
        If AName[1] = '&' Then Exit(AName);
        Lo := LowerCase(AName);
        If (Lo = 'packed') Or (Lo = 'unit') Or (Lo = 'uses') Or (Lo = 'label') Or
           (Lo = 'file') Or (Lo = 'object') Or (Lo = 'class') Or (Lo = 'constructor') Or
           (Lo = 'destructor') Or (Lo = 'property') Or (Lo = 'inherited') Or
           (Lo = 'exports') Or (Lo = 'library') Or (Lo = 'goto') Or (Lo = 'with') Or
           (Lo = 'threadvar') Or (Lo = 'resourcestring') Or (Lo = 'inline') Or
           (Lo = 'operator') Or (Lo = 'finalization') Or (Lo = 'initialization') Or
           (Lo = 'absolute') Then
          Result := '&' + AName
        Else
          Result := AName;
      End;

      constructor TDelSafeEmitterPascal.Create;
      Begin
        inherited Create;
        FOutput := TStringList.Create;
        FIndent := 0;
        FActiveDefers := TFPList.Create;
        FLoopDeferBase := 0;
        FRaiiNames := TStringList.Create;
        FRaiiTypes := TStringList.Create;
        FLoopRaiiBase := 0;
        FCurrentScopeList := Nil;
        FGuardBindNames := TStringList.Create;
        FGuardBindExprs := TStringList.Create;
        FMatchBindNames := TStringList.Create;
        FMatchBindTargets := TStringList.Create;
        FMatchBindTypes := TStringList.Create;
        FDynTags := TStringList.Create;
        FDynElems := TStringList.Create;
        FFnTags := TStringList.Create;
        FFnSigs := TStringList.Create;
        FCFnTags := TStringList.Create;
        FCFnSigs := TStringList.Create;
        FEmittedCFnTags := TStringList.Create;
        FSpanTags := TStringList.Create;
        FSpanElems := TStringList.Create;
        FEmittedSpanTags := TStringList.Create;
        FSeparateUnit := False;
        FDirectImports := TStringList.Create;
        FImportedSpanOwners := TStringList.Create;
        FImportedCFnOwners := TStringList.Create;
        FImportedOptOwners := TStringList.Create;
        FImportedResOwners := TStringList.Create;
        FEmittedOptTags := TStringList.Create;
        FEmittedResTags := TStringList.Create;
        FAlignProbeTags := TStringList.Create;
        FAlignProbeTypes := TStringList.Create;
        FEmittedAlignProbes := TStringList.Create;
        FInUnitInterfaceEmit := False;
        FThunkFuncs := TStringList.Create;
        FLambdas := TFPList.Create;
        FTaskTags := TStringList.Create;
        FTaskInners := TStringList.Create;
        FChanTags := TStringList.Create;
        FChanElems := TStringList.Create;
        FSpawns := TFPList.Create;
        FSpawnRefNames := TStringList.Create;
        FSpawnRefTargets := TStringList.Create;
        FToolchainLoaded := False;
        FOverflowChecks := False;
        FInConstExpr := False;
        FVolatileReadTypes := TStringList.Create;
        FVolatileWriteTypes := TStringList.Create;
        FEmitSectionsAsm := False;
        FSectionsAsmLines := TStringList.Create;
      End;

      Function TDelSafeEmitterPascal.ResolvePascalExternLib(Const LibName: String
      ): string;
      Begin
        If Not FToolchainLoaded Then
          Begin
            FToolchain := DetectToolchain;
            FToolchainLoaded := True;
          End;
        Result := ResolveSystemLibDllName(LibName, FToolchain);
      End;

      Function TDelSafeEmitterPascal.SplitCFnType(Const AType: String;
        ParamTypes: TStringList; out RetType: String): Boolean;
      Var
        S, Cur, Rest: String;
        I, Depth, ArrowPos: Integer;
        Ch: Char;
      Begin
        Result := False;
        ParamTypes.Clear;
        RetType := 'Void';
        S := ResolveAliasType(Trim(AType));
        If Pos('cfn(', S) <> 1 Then Exit;
        Depth := 0;
        Cur := '';
        I := 5;
        While I <= Length(S) Do
          Begin
            Ch := S[I];
            If (Ch = ')') And (Depth = 0) Then
              Begin
                If Trim(Cur) <> '' Then
                  ParamTypes.Add(ResolveAliasType(Trim(Cur)));
                Rest := Trim(Copy(S, I + 1, Length(S)));
                ArrowPos := Pos('->', Rest);
                If ArrowPos > 0 Then
                  Begin
                    RetType := ResolveAliasType(Trim(Copy(Rest, ArrowPos + 2, Length(Rest))));
                    If RetType = '' Then RetType := 'Void';
                  End
                Else
                  RetType := 'Void';
                Exit(True);
              End;
            If Ch In ['(', '<', '['] Then Inc(Depth)
            Else If (Ch In [')', '>', ']']) And (Depth > 0) Then Dec(Depth);
            If (Ch = ',') And (Depth = 0) Then
              Begin
                ParamTypes.Add(ResolveAliasType(Trim(Cur)));
                Cur := '';
              End
            Else
              Cur := Cur + Ch;
            Inc(I);
          End;
      End;

      Function TDelSafeEmitterPascal.CFnTypeTag(Const AType: String): string;
      Var
        Params: TStringList;
        RetT, Canon: String;
        I: Integer;
        H: Cardinal;
      Begin
        Params := TStringList.Create;
        Try
          If SplitCFnType(AType, Params, RetT) Then
            Begin
              Canon := 'cfn(';
              For I := 0 To Params.Count - 1 Do
                Begin
                  If I > 0 Then Canon := Canon + ',';
                  Canon := Canon + Params[I];
                End;
              Canon := Canon + ')->' + RetT;
            End
          Else
            Canon := ResolveAliasType(Trim(AType));
          H := 2166136261;
          For I := 1 To Length(Canon) Do
            Begin
              H := H xor Ord(Canon[I]);
              H := Cardinal(QWord(H) * 16777619);
            End;
          Result := Format('P%d_%s', [Params.Count, IntToHex(H, 8)]);
        Finally
          Params.Free;
        End;
      End;

      Function TDelSafeEmitterPascal.RegisterCFnType(Const AType: String): string;
      Var
        S, Tag, RetT: String;
        Params: TStringList;
        I: Integer;
      Begin
        S := ResolveAliasType(Trim(AType));
        If Pos('cfn(', S) <> 1 Then Exit('');
        Tag := CFnTypeTag(S);
        If FCFnTags.IndexOf(Tag) < 0 Then
          Begin
            FCFnTags.Add(Tag);
            FCFnSigs.Add(S);
            Params := TStringList.Create;
            Try
              If SplitCFnType(S, Params, RetT) Then
                Begin
                  For I := 0 To Params.Count - 1 Do
                    If Pos('cfn(', Params[I]) = 1 Then
                      RegisterCFnType(Params[I]);
                  If (RetT <> '') And (Not SameText(RetT, 'Void')) And (Pos('cfn(', RetT) = 1) Then
                    RegisterCFnType(RetT);
                End;
            Finally
              Params.Free;
            End;
          End;
        Result := Tag;
      End;

      Function TDelSafeEmitterPascal.CFnUsesPrivateType(Const AType: String): Boolean;
        Function IsTypeRefPrivate(Const TStr: String): Boolean;
        Var
          T, RetT: String;
          PList: TStringList;
          K, POf: Integer;
          Node: TASTNode;
          TName: String;
        Begin
          Result := False;
          T := ResolveAliasType(Trim(TStr));
          If T = '' Then Exit;
          If Pos('^', T) = 1 Then Exit(IsTypeRefPrivate(Copy(T, 2, Length(T))));
          If Pos('array of ', T) = 1 Then Exit(IsTypeRefPrivate(Copy(T, 10, Length(T))));
          If Pos('array[', T) = 1 Then
            Begin
              POf := Pos(' of ', T);
              If POf > 0 Then Exit(IsTypeRefPrivate(Copy(T, POf + 4, Length(T))));
            End;
          If (Copy(T, 1, 4) = 'Box<') And (T[Length(T)] = '>') Then
            Exit(IsTypeRefPrivate(Copy(T, 5, Length(T) - 5)));
          If Pos('cfn(', T) = 1 Then
            Begin
              PList := TStringList.Create;
              Try
                If SplitCFnType(T, PList, RetT) Then
                  Begin
                    For K := 0 To PList.Count - 1 Do
                      If IsTypeRefPrivate(PList[K]) Then Exit(True);
                    If (RetT <> '') And (Not SameText(RetT, 'Void')) Then
                      If IsTypeRefPrivate(RetT) Then Exit(True);
                  End;
              Finally
                PList.Free;
              End;
              Exit(False);
            End;
          If Assigned(FModule) Then
            For K := 0 To FModule.Types.Count - 1 Do
              Begin
                Node := TASTNode(FModule.Types[K]);
                If Node.IsPublic Then Continue;
                TName := '';
                If Node is TASTRecordDecl Then TName := TASTRecordDecl(Node).Name
                Else If Node is TASTEnumDecl Then TName := TASTEnumDecl(Node).Name
                Else If Node is TASTArrayDecl Then TName := TASTArrayDecl(Node).Name
                Else If Node is TASTSetDecl Then TName := TASTSetDecl(Node).Name
                Else If Node is TASTSubrangeDecl Then TName := TASTSubrangeDecl(Node).Name
                Else If Node is TASTTypeAliasDecl Then TName := TASTTypeAliasDecl(Node).Name;
                If (TName <> '') And SameText(TName, T) Then Exit(True);
              End;
        End;
      Begin
        Result := IsTypeRefPrivate(AType);
      End;

      Function TDelSafeEmitterPascal.IsSpanType(Const AType: String; out
        ElemType: String): Boolean;
      Var
        S: String;
      Begin
        Result := False;
        ElemType := '';
        S := Trim(AType);
        If (Length(S) > 6) And (Copy(S, 1, 5) = 'Span<') And (S[Length(S)] = '>') Then
          Begin
            ElemType := Trim(Copy(S, 6, Length(S) - 6));
            Exit(True);
          End;
        If (Length(S) > 14) And (Copy(S, 1, 13) = 'ReadOnlySpan<') And (S[Length(S)] = '>') Then
          Begin
            ElemType := Trim(Copy(S, 14, Length(S) - 14));
            Exit(True);
          End;
        If (Length(S) > 7) And (Copy(S, 1, 6) = 'Slice<') And (S[Length(S)] = '>') Then
          Begin
            ElemType := Trim(Copy(S, 7, Length(S) - 7));
            Exit(True);
          End;
      End;

      Function TDelSafeEmitterPascal.SpanTypeTag(Const ElemType: String): string;
      Begin
        Result := MangleTypeTag(ResolveAliasType(Trim(ElemType)));
      End;

      Function TDelSafeEmitterPascal.RegisterSpanType(Const AType: String): string;
      Var
        T, InnerT, Tag: String;
      Begin
        T := ResolveAliasType(Trim(AType));
        If Not IsSpanType(T, InnerT) Then Exit('');
        InnerT := ResolveAliasType(Trim(InnerT));
        Tag := SpanTypeTag(InnerT);
        If FSpanTags.IndexOf(Tag) < 0 Then
          Begin
            FSpanTags.Add(Tag);
            FSpanElems.Add(InnerT);
            If IsSpanType(InnerT, T) Then
              RegisterSpanType(InnerT)
            Else If Pos('cfn(', InnerT) = 1 Then
              RegisterCFnType(InnerT);
          End;
        Result := Tag;
      End;

      Function TDelSafeEmitterPascal.RegisterAlignProbe(Const AType: String): string;
      Var
        T, Tag: String;
      Begin
        T := ResolveAliasType(Trim(AType));
        If T = '' Then Exit('');
        Tag := MangleTypeTag(T);
        If FAlignProbeTags.IndexOf(Tag) < 0 Then
          Begin
            FAlignProbeTags.Add(Tag);
            FAlignProbeTypes.Add(T);
          End;
        Result := Tag;
      End;

      Function TDelSafeEmitterPascal.SpanUsesPrivateType(Const AType: String): Boolean;
      Begin
        Result := CFnUsesPrivateType(AType);
      End;

      Function TDelSafeEmitterPascal.FindDirectImportUnit(Const ModName: String): string;
      Var
        I: Integer;
      Begin
        Result := '';
        If Trim(ModName) = '' Then Exit;
        For I := 0 To FDirectImports.Count - 1 Do
          If SameText(FDirectImports[I], ModName) Then
            Exit(FDirectImports[I]);
      End;

      Procedure TDelSafeEmitterPascal.CollectImportedSynthOwners(AModule: TASTModule);
        Procedure ScanImportedType(Const TStr, OwnerUnit: String; Depth: Integer = 0);
        Var
          T, InnerT, VT, ET, Tag, RetT: String;
          POf, K: Integer;
          Params: TStringList;
        Begin
          If (Depth > 16) Or (Trim(TStr) = '') Then Exit;
          T := ResolveAliasType(Trim(TStr));
          If T = '' Then Exit;
          If Pos('^', T) = 1 Then
            Begin
              ScanImportedType(Copy(T, 2, Length(T)), OwnerUnit, Depth + 1);
              Exit;
            End;
          If Pos('array of ', T) = 1 Then
            Begin
              ScanImportedType(Copy(T, 10, Length(T)), OwnerUnit, Depth + 1);
              Exit;
            End;
          If Pos('array[', T) = 1 Then
            Begin
              POf := Pos(' of ', T);
              If POf > 0 Then
                ScanImportedType(Copy(T, POf + 4, Length(T)), OwnerUnit, Depth + 1);
              Exit;
            End;
          If (Copy(T, 1, 4) = 'Box<') And (T[Length(T)] = '>') Then
            Begin
              ScanImportedType(Copy(T, 5, Length(T) - 5), OwnerUnit, Depth + 1);
              Exit;
            End;
          If IsSpanType(T, InnerT) Then
            Begin
              Tag := SpanTypeTag(InnerT);
              If (Tag <> '') And (FImportedSpanOwners.Values[Tag] = '') Then
                FImportedSpanOwners.Values[Tag] := OwnerUnit;
              ScanImportedType(InnerT, OwnerUnit, Depth + 1);
              Exit;
            End;
          If Pos('cfn(', T) = 1 Then
            Begin
              Params := TStringList.Create;
              Try
                If SplitCFnType(T, Params, RetT) Then
                  Begin
                    Tag := CFnTypeTag(T);
                    If (Tag <> '') And (FImportedCFnOwners.Values[Tag] = '') Then
                      FImportedCFnOwners.Values[Tag] := OwnerUnit;
                    For K := 0 To Params.Count - 1 Do
                      ScanImportedType(Params[K], OwnerUnit, Depth + 1);
                    If (RetT <> '') And (Not SameText(RetT, 'Void')) Then
                      ScanImportedType(RetT, OwnerUnit, Depth + 1);
                  End;
              Finally
                Params.Free;
              End;
              Exit;
            End;
          If IsTypedValueOption(T, InnerT) Then
            Begin
              Tag := MangleTypeTag(InnerT);
              If (Tag <> '') And (FImportedOptOwners.Values[Tag] = '') Then
                FImportedOptOwners.Values[Tag] := OwnerUnit;
              ScanImportedType(InnerT, OwnerUnit, Depth + 1);
              Exit;
            End;
          If IsTypedResult(T, VT, ET) Then
            Begin
              Tag := MangleTypeTag(VT) + '__' + MangleTypeTag(ET);
              If (Tag <> '') And (FImportedResOwners.Values[Tag] = '') Then
                FImportedResOwners.Values[Tag] := OwnerUnit;
              ScanImportedType(VT, OwnerUnit, Depth + 1);
              ScanImportedType(ET, OwnerUnit, Depth + 1);
              Exit;
            End;
        End;
      Var
        I, J, ImpIdx, SepPos: Integer;
        ImpName, OwnerUnit: String;
        Node: TASTNode;
        Rec: TASTRecordDecl;
        Enm: TASTEnumDecl;
        VarN: TASTEnumVariant;
        ConstDecl: TASTConstDecl;
        VarDecl: TASTVarDecl;
        Func: TASTFunction;
      Begin
        FDirectImports.Clear;
        FImportedSpanOwners.Clear;
        FImportedCFnOwners.Clear;
        FImportedOptOwners.Clear;
        FImportedResOwners.Clear;
        If Not Assigned(AModule) Then Exit;

        For I := 0 To AModule.Imports.Count - 1 Do
          Begin
            ImpName := Trim(AModule.Imports[I]);
            SepPos := LastDelimiter('./\', ImpName);
            If SepPos > 0 Then
              ImpName := Copy(ImpName, SepPos + 1, Length(ImpName));
            If (ImpName <> '') And (FDirectImports.IndexOf(ImpName) < 0) Then
              FDirectImports.Add(ImpName);
          End;

        For ImpIdx := 0 To FDirectImports.Count - 1 Do
          Begin
            OwnerUnit := FDirectImports[ImpIdx];

            For I := 0 To AModule.Types.Count - 1 Do
              Begin
                Node := TASTNode(AModule.Types[I]);
                If (Not Node.IsPublic) Or (Not SameText(Node.SourceModule, OwnerUnit)) Then Continue;
                If Node is TASTRecordDecl Then
                  Begin
                    Rec := TASTRecordDecl(Node);
                    If Rec.GenericParams.Count > 0 Then Continue;
                    For J := 0 To Rec.Fields.Count - 1 Do
                      ScanImportedType(TASTRecordField(Rec.Fields[J]).TypeName, OwnerUnit);
                  End
                Else If Node is TASTEnumDecl Then
                  Begin
                    Enm := TASTEnumDecl(Node);
                    If Enm.HasPayload Then
                      For J := 0 To Enm.Variants.Count - 1 Do
                        Begin
                          VarN := TASTEnumVariant(Enm.Variants[J]);
                          For SepPos := 0 To VarN.Fields.Count - 1 Do
                            ScanImportedType(TASTRecordField(VarN.Fields[SepPos]).TypeName, OwnerUnit);
                        End;
                  End
                Else If Node is TASTArrayDecl Then
                  ScanImportedType(TASTArrayDecl(Node).ElemType, OwnerUnit)
                Else If Node is TASTTypeAliasDecl Then
                  ScanImportedType(TASTTypeAliasDecl(Node).TargetType, OwnerUnit);
              End;

            For I := 0 To AModule.Constants.Count - 1 Do
              Begin
                ConstDecl := TASTConstDecl(AModule.Constants[I]);
                If ConstDecl.IsPublic And SameText(ConstDecl.SourceModule, OwnerUnit) And
                   (ConstDecl.DeclaredType <> '') Then
                  ScanImportedType(ConstDecl.DeclaredType, OwnerUnit);
              End;

            For I := 0 To AModule.ModuleVars.Count - 1 Do
              Begin
                VarDecl := TASTVarDecl(AModule.ModuleVars[I]);
                If VarDecl.IsPublic And SameText(VarDecl.SourceModule, OwnerUnit) Then
                  ScanImportedType(VarDecl.TypeName, OwnerUnit);
              End;

            For I := 0 To AModule.Functions.Count - 1 Do
              Begin
                Func := TASTFunction(AModule.Functions[I]);
                If (Not Func.IsPublic) Or (Not SameText(Func.SourceModule, OwnerUnit)) Then Continue;
                If (Func.GenericParams.Count > 0) Or (Func.GenericParam <> '') Then Continue;
                For J := 0 To Func.Params.Count - 1 Do
                  ScanImportedType(TASTParam(Func.Params[J]).TypeName, OwnerUnit);
                If (Func.ReturnType <> '') And (Not SameText(Func.ReturnType, 'Void')) Then
                  ScanImportedType(Func.ReturnType, OwnerUnit);
              End;
          End;
      End;

      Function TDelSafeEmitterPascal.ResolveCrossUnitSynthType(Const AType: String;
        out SynthTypeName, CanonicalOwner: String): Boolean;
      Var
        T, InnerT, VT, ET, Tag: String;
      Begin
        Result := False;
        SynthTypeName := '';
        CanonicalOwner := '';
        T := ResolveAliasType(Trim(AType));
        If T = '' Then Exit;
        If IsSpanType(T, InnerT) Then
          Begin
            Tag := SpanTypeTag(InnerT);
            SynthTypeName := 'TDelSafeSpan_' + Tag;
            CanonicalOwner := FImportedSpanOwners.Values[Tag];
            Exit(True);
          End;
        If Pos('cfn(', T) = 1 Then
          Begin
            Tag := CFnTypeTag(T);
            SynthTypeName := 'TDelSafeCFn_' + Tag;
            CanonicalOwner := FImportedCFnOwners.Values[Tag];
            Exit(True);
          End;
        If IsTypedValueOption(T, InnerT) Then
          Begin
            Tag := MangleTypeTag(InnerT);
            SynthTypeName := 'TDelSafeOpt_' + Tag;
            CanonicalOwner := FImportedOptOwners.Values[Tag];
            Exit(True);
          End;
        If IsTypedResult(T, VT, ET) Then
          Begin
            Tag := MangleTypeTag(VT) + '__' + MangleTypeTag(ET);
            SynthTypeName := 'TDelSafeRes_' + Tag;
            CanonicalOwner := FImportedResOwners.Values[Tag];
            Exit(True);
          End;
      End;

      Function TDelSafeEmitterPascal.ComputeRecordNaturalAlign(Rec: TASTRecordDecl): Integer;
        Function TypeAlign(Const AType: String): Integer;
        Var
          T, InnerT: String;
          K, POf, A: Integer;
          SubRec: TASTRecordDecl;
        Begin
          T := ResolveAliasType(Trim(AType));
          If (T = '') Or (T = 'Int8') Or (T = 'UInt8') Or (T = 'Char') Or (T = 'Bool') Then
            Exit(1);
          If (T = 'Int16') Or (T = 'UInt16') Then
            Exit(2);
          If (T = 'Int32') Or (T = 'UInt32') Or (T = 'Float32') Then
            Exit(4);
          If (T = 'Int64') Or (T = 'UInt64') Or (T = 'Float64') Or
             (T = 'USize') Or (T = 'ISize') Or (T = 'Pointer') Or
             (T = 'CStr') Or (T = 'String') Or (Pos('^', T) = 1) Or
             (Pos('cfn(', T) = 1) Or (Pos('fn(', T) = 1) Or
             IsSpanType(T, InnerT) Or (Pos('array of ', T) = 1) Then
            Exit(8);
          If Pos('array[', T) = 1 Then
            Begin
              POf := Pos(' of ', T);
              If POf > 0 Then Exit(TypeAlign(Copy(T, POf + 4, Length(T))));
              Exit(1);
            End;
          If Assigned(FModule) Then
            Begin
              For K := 0 To FModule.Types.Count - 1 Do
                Begin
                  If (FModule.Types[K] is TASTRecordDecl) And SameText(TASTRecordDecl(FModule.Types[K]).Name, T) Then
                    Begin
                      SubRec := TASTRecordDecl(FModule.Types[K]);
                      A := ComputeRecordNaturalAlign(SubRec);
                      If SubRec.AlignBytes > A Then A := SubRec.AlignBytes;
                      Exit(A);
                    End;
                  If (FModule.Types[K] is TASTArrayDecl) And SameText(TASTArrayDecl(FModule.Types[K]).Name, T) Then
                    Exit(TypeAlign(TASTArrayDecl(FModule.Types[K]).ElemType));
                End;
            End;
          Result := 4;
        End;
      Var
        I, MaxA, FA: Integer;
      Begin
        If Rec = nil Then Exit(1);
        If Rec.IsPacked Then
          Begin
            If Rec.AlignBytes > 1 Then Exit(Rec.AlignBytes);
            Exit(1);
          End;
        MaxA := 1;
        For I := 0 To Rec.Fields.Count - 1 Do
          Begin
            FA := TypeAlign(TASTRecordField(Rec.Fields[I]).TypeName);
            If FA > MaxA Then MaxA := FA;
          End;
        If Rec.AlignBytes > MaxA Then MaxA := Rec.AlignBytes;
        Result := MaxA;
      End;

      Function TDelSafeEmitterPascal.ExprUsesTypeLayout(Expr: TASTExpr): Boolean;
      Var
        Call: TASTCallExpr;
        I: Integer;
      Begin
        Result := False;
        If Expr = nil Then Exit;
        If Expr is TASTUnaryExpr Then
          Exit(ExprUsesTypeLayout(TASTUnaryExpr(Expr).Expr));
        If Expr is TASTBinaryExpr Then
          Exit(ExprUsesTypeLayout(TASTBinaryExpr(Expr).Left) Or ExprUsesTypeLayout(TASTBinaryExpr(Expr).Right));
        If Expr is TASTCastExpr Then
          Exit(ExprUsesTypeLayout(TASTCastExpr(Expr).Expr));
        If Expr is TASTMemberAccessExpr Then
          Exit(ExprUsesTypeLayout(TASTMemberAccessExpr(Expr).Target));
        If Expr is TASTIndexExpr Then
          Begin
            If ExprUsesTypeLayout(TASTIndexExpr(Expr).Target) Then Exit(True);
            For I := 0 To TASTIndexExpr(Expr).Indices.Count - 1 Do
              If ExprUsesTypeLayout(TASTExpr(TASTIndexExpr(Expr).Indices[I])) Then Exit(True);
            Exit(False);
          End;
        If Expr is TASTIfExpr Then
          Exit(ExprUsesTypeLayout(TASTIfExpr(Expr).Condition) Or
               ExprUsesTypeLayout(TASTIfExpr(Expr).ThenExpr) Or
               ExprUsesTypeLayout(TASTIfExpr(Expr).ElseExpr));
        If Expr is TASTCallExpr Then
          Begin
            Call := TASTCallExpr(Expr);
            If SameText(Call.Callee, 'SizeOf') Or SameText(Call.Callee, 'AlignOf') Or SameText(Call.Callee, 'OffsetOf') Then
              Exit(True);
            If Assigned(Call.CalleeExpr) And ExprUsesTypeLayout(Call.CalleeExpr) Then Exit(True);
            For I := 0 To Call.Args.Count - 1 Do
              If ExprUsesTypeLayout(TASTCallArg(Call.Args[I]).Expr) Then Exit(True);
            Exit(False);
          End;
      End;

      Procedure TDelSafeEmitterPascal.EmitAlignProbeTypes;
      Var
        I: Integer;
      Begin
        For I := 0 To FAlignProbeTags.Count - 1 Do
          Begin
            If FEmittedAlignProbes.IndexOf(FAlignProbeTags[I]) >= 0 Then Continue;
            If FInUnitInterfaceEmit And SpanUsesPrivateType(FAlignProbeTypes[I]) Then Continue;
            Emit(Format('TDelSafeAlignProbe_%s = record', [FAlignProbeTags[I]]));
            IncIndent;
            Emit('_p: UInt8;');
            Emit(Format('_v: %s;', [EmitTypeRef(FAlignProbeTypes[I])]));
            DecIndent;
            Emit('end;');
            Emit(Format('PDelSafeAlignProbe_%s = ^TDelSafeAlignProbe_%s;', [FAlignProbeTags[I], FAlignProbeTags[I]]));
            Emit('');
            FEmittedAlignProbes.Add(FAlignProbeTags[I]);
          End;
      End;

      Procedure TDelSafeEmitterPascal.EmitSpanRuntimeHelpers(DeclOnly: Boolean);
      Var
        I: Integer;
        Tag, PasT: String;
      Begin
        For I := 0 To FSpanTags.Count - 1 Do
          Begin
            Tag := FSpanTags[I];
            PasT := EmitTypeRef(FSpanElems[I]);
            Emit(Format('function DelSafeMakeSpan_%s(const p: PDelSafeSpanElem_%s; const n: PtrUInt): TDelSafeSpan_%s;', [Tag, Tag, Tag]));
            If Not DeclOnly Then
              Begin
                Emit('begin');
                IncIndent;
                Emit('Result.ptr := p;');
                Emit('Result.len := n;');
                DecIndent;
                Emit('end;');
                Emit('');
              End;
            Emit(Format('function DelSafeSpanAt_%s(const s: TDelSafeSpan_%s; const idx: PtrUInt; const f: PChar; const ln: Int32): PDelSafeSpanElem_%s;', [Tag, Tag, Tag]));
            If Not DeclOnly Then
              Begin
                Emit('begin');
                IncIndent;
                Emit('if idx >= s.len then');
                If FFreestanding Then
                  Emit('  DelSafePanic(PChar(''Span index out of bounds''#0), f, ln);')
                Else
                  Begin
                    Emit('begin');
                    Emit('  {$IFDEF PAS2JS}raise Exception.Create(''Panic: Span index out of bounds at '' + f + '':'' + IntToStr(ln));{$ELSE}');
                    Emit('  WriteLn(ErrOutput, ''Panic: Span index out of bounds at '', f, '':'', ln);');
                    Emit('  Halt(1);');
                    Emit('  {$ENDIF}');
                    Emit('end;');
                  End;
                Emit(Format('Result := PDelSafeSpanElem_%s(PtrUInt(s.ptr) + idx * SizeOf(%s));', [Tag, PasT]));
                DecIndent;
                Emit('end;');
                Emit('');
              End;
            Emit(Format('function DelSafeSubSpan_%s(const s: TDelSafeSpan_%s; const startIdx: Int64; const subLen: Int64; const f: PChar; const ln: Int32): TDelSafeSpan_%s;', [Tag, Tag, Tag]));
            If Not DeclOnly Then
              Begin
                Emit('begin');
                IncIndent;
                Emit('if (startIdx < 0) or (subLen < 0) or (PtrUInt(startIdx) > s.len) or (PtrUInt(subLen) > (s.len - PtrUInt(startIdx))) then');
                If FFreestanding Then
                  Emit('  DelSafePanic(PChar(''SubSpan out of bounds''#0), f, ln);')
                Else
                  Begin
                    Emit('begin');
                    Emit('  {$IFDEF PAS2JS}raise Exception.Create(''Panic: SubSpan out of bounds at '' + f + '':'' + IntToStr(ln));{$ELSE}');
                    Emit('  WriteLn(ErrOutput, ''Panic: SubSpan out of bounds at '', f, '':'', ln);');
                    Emit('  Halt(1);');
                    Emit('  {$ENDIF}');
                    Emit('end;');
                  End;
                Emit('if subLen > 0 then');
                Emit(Format('  Result.ptr := PDelSafeSpanElem_%s(PtrUInt(s.ptr) + PtrUInt(startIdx) * SizeOf(%s))', [Tag, PasT]));
                Emit('else');
                Emit('  Result.ptr := nil;');
                Emit('Result.len := PtrUInt(subLen);');
                DecIndent;
                Emit('end;');
                Emit('');
              End;
          End;
      End;

      Function TDelSafeEmitterPascal.IsUnionType(Const AType: String): Boolean;
      Var
        T: String;
        I: Integer;
      Begin
        Result := False;
        If Not Assigned(FModule) Then Exit;
        T := ResolveAliasType(Trim(AType));
        For I := 0 To FModule.Types.Count - 1 Do
          If (FModule.Types[I] is TASTRecordDecl) And SameText(TASTRecordDecl(FModule.Types[I]).Name, T) Then
            Exit(TASTRecordDecl(FModule.Types[I]).IsUnion);
      End;

      Procedure TDelSafeEmitterPascal.EmitBitHelpers(DeclOnly: Boolean);
      Begin
        Emit('function DelSafeBitMask(const w: UInt32): UInt64;');
        If Not DeclOnly Then
          Begin
            Emit('begin');
            Emit('  if w = 0 then Exit(0);');
            Emit('  if w >= 64 then Exit(not UInt64(0));');
            Emit('  Result := (UInt64(1) shl w) - 1;');
            Emit('end;');
            Emit('');
          End;
        Emit('function DelSafeBitTest(const v: UInt64; const b: UInt32): Boolean;');
        If Not DeclOnly Then
          Begin
            Emit('begin');
            Emit('  if b >= 64 then Exit(False);');
            Emit('  Result := ((v shr b) and UInt64(1)) <> 0;');
            Emit('end;');
            Emit('');
          End;
        Emit('function DelSafeBitSet(const v: UInt64; const b: UInt32): UInt64;');
        If Not DeclOnly Then
          Begin
            Emit('begin');
            Emit('  if b >= 64 then Exit(v);');
            Emit('  Result := v or (UInt64(1) shl b);');
            Emit('end;');
            Emit('');
          End;
        Emit('function DelSafeBitClear(const v: UInt64; const b: UInt32): UInt64;');
        If Not DeclOnly Then
          Begin
            Emit('begin');
            Emit('  if b >= 64 then Exit(v);');
            Emit('  Result := v and (not (UInt64(1) shl b));');
            Emit('end;');
            Emit('');
          End;
        Emit('function DelSafeBitExtract(const v: UInt64; const lsb, w: UInt32): UInt64;');
        If Not DeclOnly Then
          Begin
            Emit('begin');
            Emit('  if (lsb >= 64) or (w = 0) then Exit(0);');
            Emit('  Result := (v shr lsb) and DelSafeBitMask(w);');
            Emit('end;');
            Emit('');
          End;
        Emit('function DelSafeBitInsert(const v: UInt64; const lsb, w: UInt32; const f: UInt64): UInt64;');
        If Not DeclOnly Then
          Begin
            Emit('var');
            Emit('  m: UInt64;');
            Emit('begin');
            Emit('  if (lsb >= 64) or (w = 0) then Exit(v);');
            Emit('  m := DelSafeBitMask(w);');
            Emit('  if w >= 64 then');
            Emit('  begin');
            Emit('    if lsb = 0 then Exit(f);');
            Emit('    Exit((v and (not ((not UInt64(0)) shl lsb))) or (f shl lsb));');
            Emit('  end;');
            Emit('  Result := (v and (not (m shl lsb))) or ((f and m) shl lsb);');
            Emit('end;');
            Emit('');
          End;
      End;

      Function TDelSafeEmitterPascal.ResolveIntArithTag(Const LType, RType: String): string;
      Var
        LT, RT: string;

        Function MapIntTag(Const T: String): string;
        Var
          K: Integer;
        Begin
          If (T = 'Int8') Or (T = 'ShortInt') Or (T = 'CChar') Then Exit('Int8');
          If (T = 'Int16') Or (T = 'SmallInt') Or (T = 'CShort') Then Exit('Int16');
          If (T = 'Int32') Or (T = 'LongInt') Or (T = 'Integer') Or (T = 'CInt') Then Exit('Int32');
          If (T = 'Int64') Or (T = 'CLong') Then Exit('Int64');
          If (T = 'UInt8') Or (T = 'Byte') Then Exit('UInt8');
          If (T = 'UInt16') Or (T = 'Word') Then Exit('UInt16');
          If (T = 'UInt32') Or (T = 'LongWord') Or (T = 'Cardinal') Or (T = 'CUInt') Then Exit('UInt32');
          If (T = 'UInt64') Or (T = 'CULong') Or (T = 'QWord') Then Exit('UInt64');
          If (T = 'ISize') Or (T = 'PtrInt') Or (T = 'SizeInt') Then Exit('ISize');
          If (T = 'USize') Or (T = 'PtrUInt') Or (T = 'SizeUInt') Then Exit('USize');
          If Assigned(FModule) Then
            For K := 0 To FModule.Types.Count - 1 Do
              If (FModule.Types[K] is TASTSubrangeDecl) And
                 SameText(TASTSubrangeDecl(FModule.Types[K]).Name, T) And
                 (TASTSubrangeDecl(FModule.Types[K]).BaseType <> 'Char') Then
                Exit('Int32');
          Result := '';
        End;
      Begin
        Result := '';
        LT := ResolveAliasType(Trim(LType));
        RT := ResolveAliasType(Trim(RType));
        If (LT = '') Or (RT = '') Then Exit('');
        If (LT = 'String') Or (RT = 'String') Or (LT = 'Char') Or (RT = 'Char') Or
           (LT = 'Float32') Or (RT = 'Float32') Or (LT = 'Float64') Or (RT = 'Float64') Or
           (LT = 'FloatLiteral') Or (RT = 'FloatLiteral') Or
           (LT = 'Pointer') Or (RT = 'Pointer') Or (LT = 'CStr') Or (RT = 'CStr') Or
           (Pos('^', LT) = 1) Or (Pos('^', RT) = 1) Or
           IsSetType(LT) Or IsSetType(RT) Then Exit('');
        If (LT = 'IntLiteral') And (RT = 'IntLiteral') Then Exit('');
        If LT = 'IntLiteral' Then Exit(MapIntTag(RT));
        If RT = 'IntLiteral' Then Exit(MapIntTag(LT));
        LT := MapIntTag(LT);
        RT := MapIntTag(RT);
        If (LT = '') Or (RT = '') Then Exit('');
        If (LT = 'UInt64') Or (RT = 'UInt64') Then Exit('UInt64');
        If (LT = 'Int64') Or (RT = 'Int64') Then Exit('Int64');
        If (LT = 'USize') Or (RT = 'USize') Then Exit('USize');
        If (LT = 'ISize') Or (RT = 'ISize') Then Exit('ISize');
        If (LT = 'UInt32') Or (RT = 'UInt32') Then Exit('UInt32');
        If (LT = 'Int32') Or (RT = 'Int32') Then Exit('Int32');
        Result := LT;
      End;

      Procedure TDelSafeEmitterPascal.EmitOverflowAndWrappingHelpers(Const RefText: String);
      Const
        Tags: array[0..9] of string = ('Int8', 'Int16', 'Int32', 'Int64', 'UInt8', 'UInt16', 'UInt32', 'UInt64', 'ISize', 'USize');
        PasTypes: array[0..9] of string = ('Int8', 'Int16', 'Int32', 'Int64', 'UInt8', 'UInt16', 'UInt32', 'UInt64', 'PtrInt', 'PtrUInt');
        WrapCasts: array[0..9] of string = ('UInt8', 'UInt16', 'UInt32', 'UInt64', 'UInt8', 'UInt16', 'UInt32', 'UInt64', 'PtrUInt', 'PtrUInt');
      Var
        I: Integer;
        Tag, PasT, WrapU, PanicCall: string;
        NeedAny: Boolean;
      Begin
        If FFreestanding Then
          PanicCall := '  begin DelSafePanic(PChar(''Integer overflow''#0), PChar(''arithmetic''#0), 0); Exit(0); end;'
        Else
          PanicCall := '  begin {$IFDEF PAS2JS}raise Exception.Create(''DelSafe Panic: integer overflow'');{$ELSE}WriteLn(ErrOutput, ''DelSafe Panic: integer overflow''); Halt(1);{$ENDIF} end;';

        NeedAny := False;
        For I := 0 To High(Tags) Do
        Begin
          Tag := Tags[I];
          PasT := PasTypes[I];
          WrapU := WrapCasts[I];

          If Pos('DelSafeWrapAdd_' + Tag + '(', RefText) > 0 Then
          Begin
            NeedAny := True;
            Emit(Format('function DelSafeWrapAdd_%s(const A, B: %s): %s;', [Tag, PasT, PasT]));
            Emit(Format('begin {$PUSH}{$Q-}{$R-} Result := %s(%s(A) + %s(B)); {$POP} end;', [PasT, WrapU, WrapU]));
          End;
          If Pos('DelSafeWrapSub_' + Tag + '(', RefText) > 0 Then
          Begin
            NeedAny := True;
            Emit(Format('function DelSafeWrapSub_%s(const A, B: %s): %s;', [Tag, PasT, PasT]));
            Emit(Format('begin {$PUSH}{$Q-}{$R-} Result := %s(%s(A) - %s(B)); {$POP} end;', [PasT, WrapU, WrapU]));
          End;
          If Pos('DelSafeWrapMul_' + Tag + '(', RefText) > 0 Then
          Begin
            NeedAny := True;
            Emit(Format('function DelSafeWrapMul_%s(const A, B: %s): %s;', [Tag, PasT, PasT]));
            Emit(Format('begin {$PUSH}{$Q-}{$R-} Result := %s(%s(A) * %s(B)); {$POP} end;', [PasT, WrapU, WrapU]));
          End;

          If (Pos('DelSafeChkAdd_' + Tag + '(', RefText) > 0) Or
             (Pos('DelSafeChkSub_' + Tag + '(', RefText) > 0) Or
             (Pos('DelSafeChkMul_' + Tag + '(', RefText) > 0) Then
          Begin
            NeedAny := True;
            If (Tag = 'Int8') Or (Tag = 'Int16') Or (Tag = 'Int32') Then
            Begin
              If Pos('DelSafeChkAdd_' + Tag + '(', RefText) > 0 Then
              Begin
                Emit(Format('function DelSafeChkAdd_%s(const A, B: %s): %s; var R: Int64;', [Tag, PasT, PasT]));
                Emit('begin');
                Emit('  R := Int64(A) + Int64(B);');
                Emit(Format('  if (R < Low(%s)) or (R > High(%s)) then', [PasT, PasT]));
                Emit(PanicCall);
                Emit(Format('  Result := %s(R);', [PasT]));
                Emit('end;');
              End;
              If Pos('DelSafeChkSub_' + Tag + '(', RefText) > 0 Then
              Begin
                Emit(Format('function DelSafeChkSub_%s(const A, B: %s): %s; var R: Int64;', [Tag, PasT, PasT]));
                Emit('begin');
                Emit('  R := Int64(A) - Int64(B);');
                Emit(Format('  if (R < Low(%s)) or (R > High(%s)) then', [PasT, PasT]));
                Emit(PanicCall);
                Emit(Format('  Result := %s(R);', [PasT]));
                Emit('end;');
              End;
              If Pos('DelSafeChkMul_' + Tag + '(', RefText) > 0 Then
              Begin
                Emit(Format('function DelSafeChkMul_%s(const A, B: %s): %s; var R: Int64;', [Tag, PasT, PasT]));
                Emit('begin');
                Emit('  R := Int64(A) * Int64(B);');
                Emit(Format('  if (R < Low(%s)) or (R > High(%s)) then', [PasT, PasT]));
                Emit(PanicCall);
                Emit(Format('  Result := %s(R);', [PasT]));
                Emit('end;');
              End;
            End
            Else If (Tag = 'Int64') Or (Tag = 'ISize') Then
            Begin
              If Pos('DelSafeChkAdd_' + Tag + '(', RefText) > 0 Then
              Begin
                Emit(Format('function DelSafeChkAdd_%s(const A, B: %s): %s;', [Tag, PasT, PasT]));
                Emit('begin');
                Emit(Format('  if ((B > 0) and (A > High(%s) - B)) or ((B < 0) and (A < Low(%s) - B)) then', [PasT, PasT]));
                Emit(PanicCall);
                Emit('  {$PUSH}{$Q-}{$R-} Result := A + B; {$POP}');
                Emit('end;');
              End;
              If Pos('DelSafeChkSub_' + Tag + '(', RefText) > 0 Then
              Begin
                Emit(Format('function DelSafeChkSub_%s(const A, B: %s): %s;', [Tag, PasT, PasT]));
                Emit('begin');
                Emit(Format('  if ((B < 0) and (A > High(%s) + B)) or ((B > 0) and (A < Low(%s) + B)) then', [PasT, PasT]));
                Emit(PanicCall);
                Emit('  {$PUSH}{$Q-}{$R-} Result := A - B; {$POP}');
                Emit('end;');
              End;
              If Pos('DelSafeChkMul_' + Tag + '(', RefText) > 0 Then
              Begin
                Emit(Format('function DelSafeChkMul_%s(const A, B: %s): %s;', [Tag, PasT, PasT]));
                Emit('begin');
                Emit('  if (A = 0) or (B = 0) then Exit(0);');
                Emit(Format('  if ((A = Low(%s)) and (B <> 1)) or ((B = Low(%s)) and (A <> 1)) then', [PasT, PasT]));
                Emit(PanicCall);
                Emit(Format('  if ((A > 0) and (B > 0) and (A > High(%s) div B)) or ((A > 0) and (B < 0) and (B < Low(%s) div A)) or ((A < 0) and (B > 0) and (A < Low(%s) div B)) or ((A < 0) and (B < 0) and (A < High(%s) div B)) then', [PasT, PasT, PasT, PasT]));
                Emit(PanicCall);
                Emit('  {$PUSH}{$Q-}{$R-} Result := A * B; {$POP}');
                Emit('end;');
              End;
            End
            Else
            Begin
              If Pos('DelSafeChkAdd_' + Tag + '(', RefText) > 0 Then
              Begin
                Emit(Format('function DelSafeChkAdd_%s(const A, B: %s): %s;', [Tag, PasT, PasT]));
                Emit('begin');
                Emit(Format('  if A > High(%s) - B then', [PasT]));
                Emit(PanicCall);
                Emit('  {$PUSH}{$Q-}{$R-} Result := A + B; {$POP}');
                Emit('end;');
              End;
              If Pos('DelSafeChkSub_' + Tag + '(', RefText) > 0 Then
              Begin
                Emit(Format('function DelSafeChkSub_%s(const A, B: %s): %s;', [Tag, PasT, PasT]));
                Emit('begin');
                Emit('  if A < B then');
                Emit(PanicCall);
                Emit('  {$PUSH}{$Q-}{$R-} Result := A - B; {$POP}');
                Emit('end;');
              End;
              If Pos('DelSafeChkMul_' + Tag + '(', RefText) > 0 Then
              Begin
                Emit(Format('function DelSafeChkMul_%s(const A, B: %s): %s;', [Tag, PasT, PasT]));
                Emit('begin');
                Emit(Format('  if (B <> 0) and (A > High(%s) div B) then', [PasT]));
                Emit(PanicCall);
                Emit('  {$PUSH}{$Q-}{$R-} Result := A * B; {$POP}');
                Emit('end;');
              End;
            End;
          End;
        End;
        If NeedAny Then Emit('');
      End;

      Function TDelSafeEmitterPascal.AtomicTypeTag(Const AType: String): string;
      Var
        T: string;
      Begin
        T := ResolveAliasType(Trim(AType));
        If (T = 'Int32') Or (T = 'UInt32') Or (T = 'Int64') Or (T = 'UInt64') Or
           (T = 'ISize') Or (T = 'USize') Then
          Exit(T);
        If (T = 'Pointer') Or (Pos('^', T) = 1) Then
          Exit('Ptr');
        Result := MangleTypeTag(T);
      End;

      Function TDelSafeEmitterPascal.UsesAtomicHelpers(Const RefText: String): Boolean;
      Begin
        Result := (Pos('DelSafeAtomicLoad_', RefText) > 0) Or
                  (Pos('DelSafeAtomicStore_', RefText) > 0) Or
                  (Pos('DelSafeAtomicExchange_', RefText) > 0) Or
                  (Pos('DelSafeAtomicFetchAdd_', RefText) > 0) Or
                  (Pos('DelSafeAtomicFetchSub_', RefText) > 0) Or
                  (Pos('DelSafeAtomicCas_', RefText) > 0) Or
                  (Pos('DelSafeMemoryFence(', RefText) > 0) Or
                  (Pos('DelSafeReadFence(', RefText) > 0) Or
                  (Pos('DelSafeWriteFence(', RefText) > 0) Or
                  (Pos('DelSafeCompilerFence(', RefText) > 0) Or
                  (Pos('DelSafeCpuRelax(', RefText) > 0);
      End;

      Procedure TDelSafeEmitterPascal.EmitAtomicHelpers(Const RefText: String);
      Const
        Tags: array[0..6] of string = ('Int32', 'UInt32', 'Int64', 'UInt64', 'ISize', 'USize', 'Ptr');
        PasTypes: array[0..6] of string = ('Int32', 'UInt32', 'Int64', 'UInt64', 'PtrInt', 'PtrUInt', 'Pointer');
      Var
        I: Integer;
        Tag, PT, RegA, RegB: string;

        Function Used(Const Name: String): Boolean;
        Begin
          Result := Pos(Name + '(', RefText) > 0;
        End;
      Begin
        If Not UsesAtomicHelpers(RefText) Then Exit;
        Emit('{$IFDEF CPUX86_64}{$PUSH}{$ASMMODE INTEL}{$ENDIF}');
        For I := 0 To 6 Do
        Begin
          Tag := Tags[I];
          PT := PasTypes[I];
          If (Tag = 'Int32') Or (Tag = 'UInt32') Then
          Begin
            RegA := 'eax';
            RegB := 'r11d';
          End
          Else
          Begin
            RegA := 'rax';
            RegB := 'r11';
          End;

          If Used('DelSafeAtomicLoad_' + Tag) Then
          Begin
            Emit(Format('function DelSafeAtomicLoad_%s(const P: Pointer): %s;', [Tag, PT]));
            Emit('{$IFDEF CPUX86_64}');
            Emit('begin');
            Emit('  asm');
            Emit('    mov r10, P');
            Emit(Format('    mov %s, [r10]', [RegA]));
            Emit('    lfence');
            Emit(Format('    mov Result, %s', [RegA]));
            Emit('  end [''rax'', ''r10''];');
            Emit('end;');
            Emit('{$ELSE}');
            Emit('begin');
            If Tag = 'Int32' Then
              Emit('  Result := InterlockedExchangeAdd(PLongInt(P)^, 0);')
            Else If Tag = 'UInt32' Then
              Emit('  Result := InterlockedExchangeAdd(PDWord(P)^, 0);')
            Else If Tag = 'Int64' Then
              Emit('  Result := InterlockedExchangeAdd64(PInt64(P)^, 0);')
            Else If Tag = 'UInt64' Then
              Emit('  Result := InterlockedExchangeAdd64(PQWord(P)^, 0);')
            Else If Tag = 'ISize' Then
              Emit('  {$IFDEF CPU64}Result := PtrInt(InterlockedExchangeAdd64(PInt64(P)^, 0));{$ELSE}Result := PtrInt(InterlockedExchangeAdd(PLongInt(P)^, 0));{$ENDIF}')
            Else If Tag = 'USize' Then
              Emit('  {$IFDEF CPU64}Result := PtrUInt(InterlockedExchangeAdd64(PQWord(P)^, 0));{$ELSE}Result := PtrUInt(InterlockedExchangeAdd(PDWord(P)^, 0));{$ENDIF}')
            Else
              Emit('  Result := InterlockedCompareExchange(PPointer(P)^, Pointer(nil), Pointer(nil));');
            Emit('end;');
            Emit('{$ENDIF}');
            Emit('');
          End;

          If Used('DelSafeAtomicStore_' + Tag) Then
          Begin
            Emit(Format('procedure DelSafeAtomicStore_%s(const P: Pointer; const V: %s);', [Tag, PT]));
            Emit('{$IFDEF CPUX86_64}');
            Emit('begin');
            Emit('  asm');
            Emit('    mov r10, P');
            Emit(Format('    mov %s, V', [RegA]));
            Emit(Format('    xchg [r10], %s', [RegA]));
            Emit('  end [''rax'', ''r10''];');
            Emit('end;');
            Emit('{$ELSE}');
            Emit('begin');
            If Tag = 'Int32' Then
              Emit('  InterlockedExchange(PLongInt(P)^, V);')
            Else If Tag = 'UInt32' Then
              Emit('  InterlockedExchange(PDWord(P)^, V);')
            Else If Tag = 'Int64' Then
              Emit('  InterlockedExchange64(PInt64(P)^, V);')
            Else If Tag = 'UInt64' Then
              Emit('  InterlockedExchange64(PQWord(P)^, V);')
            Else If Tag = 'ISize' Then
              Emit('  {$IFDEF CPU64}InterlockedExchange64(PInt64(P)^, Int64(V));{$ELSE}InterlockedExchange(PLongInt(P)^, LongInt(V));{$ENDIF}')
            Else If Tag = 'USize' Then
              Emit('  {$IFDEF CPU64}InterlockedExchange64(PQWord(P)^, QWord(V));{$ELSE}InterlockedExchange(PDWord(P)^, DWord(V));{$ENDIF}')
            Else
              Emit('  InterlockedExchange(PPointer(P)^, V);');
            Emit('end;');
            Emit('{$ENDIF}');
            Emit('');
          End;

          If Used('DelSafeAtomicExchange_' + Tag) Then
          Begin
            Emit(Format('function DelSafeAtomicExchange_%s(const P: Pointer; const V: %s): %s;', [Tag, PT, PT]));
            Emit('{$IFDEF CPUX86_64}');
            Emit('begin');
            Emit('  asm');
            Emit('    mov r10, P');
            Emit(Format('    mov %s, V', [RegA]));
            Emit(Format('    xchg [r10], %s', [RegA]));
            Emit(Format('    mov Result, %s', [RegA]));
            Emit('  end [''rax'', ''r10''];');
            Emit('end;');
            Emit('{$ELSE}');
            Emit('begin');
            If Tag = 'Int32' Then
              Emit('  Result := InterlockedExchange(PLongInt(P)^, V);')
            Else If Tag = 'UInt32' Then
              Emit('  Result := InterlockedExchange(PDWord(P)^, V);')
            Else If Tag = 'Int64' Then
              Emit('  Result := InterlockedExchange64(PInt64(P)^, V);')
            Else If Tag = 'UInt64' Then
              Emit('  Result := InterlockedExchange64(PQWord(P)^, V);')
            Else If Tag = 'ISize' Then
              Emit('  {$IFDEF CPU64}Result := PtrInt(InterlockedExchange64(PInt64(P)^, Int64(V)));{$ELSE}Result := PtrInt(InterlockedExchange(PLongInt(P)^, LongInt(V)));{$ENDIF}')
            Else If Tag = 'USize' Then
              Emit('  {$IFDEF CPU64}Result := PtrUInt(InterlockedExchange64(PQWord(P)^, QWord(V)));{$ELSE}Result := PtrUInt(InterlockedExchange(PDWord(P)^, DWord(V)));{$ENDIF}')
            Else
              Emit('  Result := InterlockedExchange(PPointer(P)^, V);');
            Emit('end;');
            Emit('{$ENDIF}');
            Emit('');
          End;

          If (Tag <> 'Ptr') And Used('DelSafeAtomicFetchAdd_' + Tag) Then
          Begin
            Emit(Format('function DelSafeAtomicFetchAdd_%s(const P: Pointer; const D: %s): %s;', [Tag, PT, PT]));
            Emit('{$IFDEF CPUX86_64}');
            Emit('begin');
            Emit('  asm');
            Emit('    mov r10, P');
            Emit(Format('    mov %s, D', [RegA]));
            Emit(Format('    lock xadd [r10], %s', [RegA]));
            Emit(Format('    mov Result, %s', [RegA]));
            Emit('  end [''rax'', ''r10''];');
            Emit('end;');
            Emit('{$ELSE}');
            Emit('begin');
            If Tag = 'Int32' Then
              Emit('  Result := InterlockedExchangeAdd(PLongInt(P)^, D);')
            Else If Tag = 'UInt32' Then
              Emit('  Result := InterlockedExchangeAdd(PDWord(P)^, D);')
            Else If Tag = 'Int64' Then
              Emit('  Result := InterlockedExchangeAdd64(PInt64(P)^, D);')
            Else If Tag = 'UInt64' Then
              Emit('  Result := InterlockedExchangeAdd64(PQWord(P)^, D);')
            Else If Tag = 'ISize' Then
              Emit('  {$IFDEF CPU64}Result := PtrInt(InterlockedExchangeAdd64(PInt64(P)^, Int64(D)));{$ELSE}Result := PtrInt(InterlockedExchangeAdd(PLongInt(P)^, LongInt(D)));{$ENDIF}')
            Else
              Emit('  {$IFDEF CPU64}Result := PtrUInt(InterlockedExchangeAdd64(PQWord(P)^, QWord(D)));{$ELSE}Result := PtrUInt(InterlockedExchangeAdd(PDWord(P)^, DWord(D)));{$ENDIF}');
            Emit('end;');
            Emit('{$ENDIF}');
            Emit('');
          End;

          If (Tag <> 'Ptr') And Used('DelSafeAtomicFetchSub_' + Tag) Then
          Begin
            Emit(Format('function DelSafeAtomicFetchSub_%s(const P: Pointer; const D: %s): %s;', [Tag, PT, PT]));
            Emit('{$IFDEF CPUX86_64}');
            Emit('begin');
            Emit('  asm');
            Emit('    mov r10, P');
            Emit(Format('    mov %s, D', [RegA]));
            Emit(Format('    neg %s', [RegA]));
            Emit(Format('    lock xadd [r10], %s', [RegA]));
            Emit(Format('    mov Result, %s', [RegA]));
            Emit('  end [''rax'', ''r10''];');
            Emit('end;');
            Emit('{$ELSE}');
            Emit('begin');
            If Tag = 'Int32' Then
              Emit('  Result := InterlockedExchangeAdd(PLongInt(P)^, -D);')
            Else If Tag = 'UInt32' Then
              Emit('  Result := InterlockedExchangeAdd(PDWord(P)^, UInt32(-Int32(D)));')
            Else If Tag = 'Int64' Then
              Emit('  Result := InterlockedExchangeAdd64(PInt64(P)^, -D);')
            Else If Tag = 'UInt64' Then
              Emit('  Result := InterlockedExchangeAdd64(PQWord(P)^, UInt64(-Int64(D)));')
            Else If Tag = 'ISize' Then
              Emit('  {$IFDEF CPU64}Result := PtrInt(InterlockedExchangeAdd64(PInt64(P)^, -Int64(D)));{$ELSE}Result := PtrInt(InterlockedExchangeAdd(PLongInt(P)^, -LongInt(D)));{$ENDIF}')
            Else
              Emit('  {$IFDEF CPU64}Result := PtrUInt(InterlockedExchangeAdd64(PQWord(P)^, UInt64(-Int64(D))));{$ELSE}Result := PtrUInt(InterlockedExchangeAdd(PDWord(P)^, UInt32(-Int32(D))));{$ENDIF}');
            Emit('end;');
            Emit('{$ENDIF}');
            Emit('');
          End;

          If Used('DelSafeAtomicCas_' + Tag) Then
          Begin
            Emit(Format('function DelSafeAtomicCas_%s(const P: Pointer; const Expected, Desired: %s): Boolean;', [Tag, PT]));
            Emit('{$IFDEF CPUX86_64}');
            Emit('var');
            Emit('  Ok: Byte;');
            Emit('begin');
            Emit('  asm');
            Emit('    mov r10, P');
            Emit(Format('    mov %s, Desired', [RegB]));
            Emit(Format('    mov %s, Expected', [RegA]));
            Emit(Format('    lock cmpxchg [r10], %s', [RegB]));
            Emit('    sete Ok');
            Emit('  end [''rax'', ''r10'', ''r11''];');
            Emit('  Result := Ok <> 0;');
            Emit('end;');
            Emit('{$ELSE}');
            Emit('begin');
            If Tag = 'Int32' Then
              Emit('  Result := InterlockedCompareExchange(PLongInt(P)^, Desired, Expected) = Expected;')
            Else If Tag = 'UInt32' Then
              Emit('  Result := InterlockedCompareExchange(PDWord(P)^, Desired, Expected) = Expected;')
            Else If Tag = 'Int64' Then
              Emit('  Result := InterlockedCompareExchange64(PInt64(P)^, Desired, Expected) = Expected;')
            Else If Tag = 'UInt64' Then
              Emit('  Result := InterlockedCompareExchange64(PQWord(P)^, Desired, Expected) = Expected;')
            Else If Tag = 'ISize' Then
              Emit('  {$IFDEF CPU64}Result := InterlockedCompareExchange64(PInt64(P)^, Int64(Desired), Int64(Expected)) = Int64(Expected);{$ELSE}Result := InterlockedCompareExchange(PLongInt(P)^, LongInt(Desired), LongInt(Expected)) = LongInt(Expected);{$ENDIF}')
            Else If Tag = 'USize' Then
              Emit('  {$IFDEF CPU64}Result := InterlockedCompareExchange64(PQWord(P)^, QWord(Desired), QWord(Expected)) = QWord(Expected);{$ELSE}Result := InterlockedCompareExchange(PDWord(P)^, DWord(Desired), DWord(Expected)) = DWord(Expected);{$ENDIF}')
            Else
              Emit('  Result := InterlockedCompareExchange(PPointer(P)^, Desired, Expected) = Expected;');
            Emit('end;');
            Emit('{$ENDIF}');
            Emit('');
          End;
        End;

        If Used('DelSafeMemoryFence') Then
        Begin
          Emit('procedure DelSafeMemoryFence;');
          Emit('{$IFDEF CPUX86_64}begin asm mfence end; end;{$ELSE}begin ReadWriteBarrier; end;{$ENDIF}');
          Emit('');
        End;
        If Used('DelSafeReadFence') Then
        Begin
          Emit('procedure DelSafeReadFence;');
          Emit('{$IFDEF CPUX86_64}begin asm lfence end; end;{$ELSE}begin ReadBarrier; end;{$ENDIF}');
          Emit('');
        End;
        If Used('DelSafeWriteFence') Then
        Begin
          Emit('procedure DelSafeWriteFence;');
          Emit('{$IFDEF CPUX86_64}begin asm sfence end; end;{$ELSE}begin WriteBarrier; end;{$ENDIF}');
          Emit('');
        End;
        If Used('DelSafeCompilerFence') Then
        Begin
          Emit('procedure DelSafeCompilerFence;');
          Emit('{$IFDEF CPUX86_64}begin asm end; end;{$ELSE}begin ReadWriteBarrier; end;{$ENDIF}');
          Emit('');
        End;
        If Used('DelSafeCpuRelax') Then
        Begin
          Emit('procedure DelSafeCpuRelax;');
          Emit('{$IFDEF CPUX86_64}begin asm pause end; end;{$ELSE}begin end;{$ENDIF}');
          Emit('');
        End;
        Emit('{$IFDEF CPUX86_64}{$POP}{$ENDIF}');
        Emit('');
      End;

      Procedure TDelSafeEmitterPascal.EmitCAbiTypeDecls(Const RefText: String);
      Begin
        If (Pos('TDelSafeCLong', RefText) = 0) And (Pos('TDelSafeCULong', RefText) = 0) And
           (Pos('PDelSafeCLong', RefText) = 0) And (Pos('PDelSafeCULong', RefText) = 0) And
           (Pos('PDelSafePtr_CLong', RefText) = 0) And (Pos('PDelSafePtr_CULong', RefText) = 0) Then
          Exit;
        Emit('type');
        Emit('  {$IFDEF CPU64}{$IFNDEF WINDOWS}');
        Emit('  TDelSafeCLong = Int64;');
        Emit('  TDelSafeCULong = UInt64;');
        Emit('  {$ELSE}');
        Emit('  TDelSafeCLong = Int32;');
        Emit('  TDelSafeCULong = UInt32;');
        Emit('  {$ENDIF}{$ELSE}');
        Emit('  TDelSafeCLong = Int32;');
        Emit('  TDelSafeCULong = UInt32;');
        Emit('  {$ENDIF}');
        Emit('  PDelSafeCLong = ^TDelSafeCLong;');
        Emit('  PDelSafeCULong = ^TDelSafeCULong;');
        Emit('  PDelSafePtr_CLong = ^TDelSafeCLong;');
        Emit('  PDelSafePtr_CULong = ^TDelSafeCULong;');
        Emit('');
      End;

      Procedure TDelSafeEmitterPascal.EmitStaticLinkLibDirectives;
      Var
        I: Integer;
        Raw, Ext: string;
        Seen: TStringList;
        Fn: TASTFunction;
      Begin
        If Not Assigned(FModule) Then Exit;
        Seen := TStringList.Create;
        Try
          For I := 0 To FModule.LinkDirectives.Count - 1 Do
          Begin
            Raw := Trim(FModule.LinkDirectives[I]);
            Ext := LowerCase(ExtractFileExt(Raw));
            If ((Ext = '.a') Or (Ext = '.lib')) And (Seen.IndexOf(ExtractFileName(Raw)) < 0) Then
            Begin
              Seen.Add(ExtractFileName(Raw));
              Emit(Format('{$LINKLIB %s}', [ExtractFileName(Raw)]));
            End;
          End;
          For I := 0 To FModule.Functions.Count - 1 Do
          Begin
            Fn := TASTFunction(FModule.Functions[I]);
            If Fn.IsExtern Then
            Begin
              Raw := Trim(Fn.ExternLib);
              Ext := LowerCase(ExtractFileExt(Raw));
              If ((Ext = '.a') Or (Ext = '.lib')) And (Seen.IndexOf(ExtractFileName(Raw)) < 0) Then
              Begin
                Seen.Add(ExtractFileName(Raw));
                Emit(Format('{$LINKLIB %s}', [ExtractFileName(Raw)]));
              End;
            End;
          End;
          If Seen.Count > 0 Then
            Emit('');
        Finally
          Seen.Free;
        End;
      End;

      destructor TDelSafeEmitterPascal.Destroy;
      Begin
        FSectionsAsmLines.Free;
        FVolatileWriteTypes.Free;
        FVolatileReadTypes.Free;
        FSpawnRefTargets.Free;
        FSpawnRefNames.Free;
        FSpawns.Free;
        FChanElems.Free;
        FChanTags.Free;
        FTaskInners.Free;
        FTaskTags.Free;
        FLambdas.Free;
        FThunkFuncs.Free;
        FEmittedAlignProbes.Free;
        FAlignProbeTypes.Free;
        FAlignProbeTags.Free;
        FEmittedSpanTags.Free;
        FEmittedResTags.Free;
        FEmittedOptTags.Free;
        FImportedResOwners.Free;
        FImportedOptOwners.Free;
        FImportedCFnOwners.Free;
        FImportedSpanOwners.Free;
        FDirectImports.Free;
        FSpanElems.Free;
        FSpanTags.Free;
        FEmittedCFnTags.Free;
        FCFnSigs.Free;
        FCFnTags.Free;
        FFnSigs.Free;
        FFnTags.Free;
        FDynElems.Free;
        FDynTags.Free;
        FMatchBindTypes.Free;
        FMatchBindTargets.Free;
        FMatchBindNames.Free;
        FGuardBindExprs.Free;
        FGuardBindNames.Free;
        FRaiiNames.Free;
        FRaiiTypes.Free;
        FActiveDefers.Free;
        FOutput.Free;
        inherited Destroy;
      End;

      Function TDelSafeEmitterPascal.IndentStr: string;
      Begin
        Result := StringOfChar(' ', FIndent * 2);
      End;

      Procedure TDelSafeEmitterPascal.Emit(Const Line: String);
      Begin
        If Line = '' Then
          FOutput.Add('')
        Else
          FOutput.Add(IndentStr + Line);
      End;

      Procedure TDelSafeEmitterPascal.IncIndent;
      Begin
        Inc(FIndent);
      End;

      Procedure TDelSafeEmitterPascal.DecIndent;
      Begin
        If FIndent > 0 Then
          Dec(FIndent);
      End;

      Function TDelSafeEmitterPascal.IsEnumName(Const AName: String): Boolean;
      Begin
        Result := Assigned(FindEnumDecl(AName));
      End;

      Function TDelSafeEmitterPascal.FindEnumDecl(Const AName: String):

                                                                    TASTEnumDecl
      ;

      Var 
        I: Integer;
      Begin
        Result := Nil;
        If Assigned(FModule) Then
          For I := 0 To FModule.Types.Count - 1 Do
            If (TASTNode(FModule.Types[I]) is TASTEnumDecl) And
               SameText(TASTEnumDecl(FModule.Types[I]).Name, AName) Then
              Exit(TASTEnumDecl(FModule.Types[I]));
      End;

      Function TDelSafeEmitterPascal.FindEnumVariantUnqualified(Const AName:
                                                               String; out Enm:
                                                               TASTEnumDecl; out
                                                               VarN:
                                                               TASTEnumVariant):

                                                                         Boolean
      ;

      Var 
        I, J: Integer;
        E: TASTEnumDecl;
        Func: TASTFunction;
      Begin
        Result := False;
        Enm := Nil;
        VarN := Nil;
        If Not Assigned(FModule) Then Exit;
        If Assigned(FCurrentFunc) Then
          Begin
            For I := 0 To FCurrentFunc.Params.Count - 1 Do
              If SameText(TASTParam(FCurrentFunc.Params[I]).Name, AName) Then Exit(False);
            For I := 0 To FCurrentFunc.LocalVars.Count - 1 Do
              If SameText(TASTVarDecl(FCurrentFunc.LocalVars[I]).Name, AName) Then Exit(False);
          End
        Else If Assigned(FProgramBlock) Then
          Begin
            For I := 0 To FProgramBlock.LocalVars.Count - 1 Do
              If SameText(TASTVarDecl(FProgramBlock.LocalVars[I]).Name, AName) Then Exit(False);
          End;
        For I := 0 To FModule.Constants.Count - 1 Do
          If SameText(TASTConstDecl(FModule.Constants[I]).Name, AName) Then Exit(False);
        For I := 0 To FModule.ModuleVars.Count - 1 Do
          If SameText(TASTVarDecl(FModule.ModuleVars[I]).Name, AName) Then Exit(False);
        For I := 0 To FModule.Functions.Count - 1 Do
          Begin
            Func := TASTFunction(FModule.Functions[I]);
            If (Func.GenericParams.Count = 0) And (Func.GenericParam = '') And SameText(Func.Name, AName) Then
              Exit(False);
          End;
        For I := 0 To FModule.Types.Count - 1 Do
          Begin
            If TASTNode(FModule.Types[I]) is TASTEnumDecl Then
              Begin
                E := TASTEnumDecl(FModule.Types[I]);
                For J := 0 To E.Variants.Count - 1 Do
                  If SameText(TASTEnumVariant(E.Variants[J]).Name, AName) Then
                    Begin
                      Enm := E;
                      VarN := TASTEnumVariant(E.Variants[J]);
                      Exit(True);
                    End;
              End;
          End;
      End;

      Function TDelSafeEmitterPascal.IsRecordName(Const AName: String): Boolean;

      Var 
        I: Integer;
      Begin
        Result := False;
        If Assigned(FModule) Then
          For I := 0 To FModule.Types.Count - 1 Do
            If (TASTNode(FModule.Types[I]) is TASTRecordDecl) And
               SameText(TASTRecordDecl(FModule.Types[I]).Name, AName) Then
              Exit(True);
      End;

      Function TDelSafeEmitterPascal.IsModulePrefixName(Const AName: String):

                                                                         Boolean
      ;

      Var 
        I: Integer;
        Imp, LastSeg: string;
      Begin
        Result := False;
        If Assigned(FCurrentFunc) Then
          Begin
            For I := 0 To FCurrentFunc.LocalVars.Count - 1 Do
              If SameText(TASTVarDecl(FCurrentFunc.LocalVars[I]).Name, AName)
                Then Exit(False);
            For I := 0 To FCurrentFunc.Params.Count - 1 Do
              If SameText(TASTParam(FCurrentFunc.Params[I]).Name, AName) Then
                Exit(False);
            If FindInlineVarType(FCurrentFunc.Body, AName) <> '' Then Exit(False
              );
          End;
        If Assigned(FProgramBlock) Then
          Begin
            For I := 0 To FProgramBlock.LocalVars.Count - 1 Do
              If SameText(TASTVarDecl(FProgramBlock.LocalVars[I]).Name, AName)
                Then Exit(False);
            If FindInlineVarType(FProgramBlock.Body, AName) <> '' Then Exit(

                                                                           False
              );
          End;
        If IsEnumName(AName) Then Exit(False);

        If Assigned(FModule) And Assigned(FModule.ImportAliases) And (FModule.
           ImportAliases.Values[AName] <> '') Then
          Exit(True);

        If Assigned(FModule) And Assigned(FModule.Imports) Then
          Begin
            For I := 0 To FModule.Imports.Count - 1 Do
              Begin
                Imp := FModule.Imports[I];
                LastSeg := Imp;
                If Pos('.', LastSeg) > 0 Then
                  LastSeg := Copy(LastSeg, LastDelimiter('.', LastSeg) + 1,
                             Length(LastSeg));
                If SameText(AName, Imp) Or SameText(AName, LastSeg) Then
                  Exit(True);
              End;
          End;

        If Assigned(FModule) And Assigned(FModule.TransitiveImports) Then
          Begin
            For I := 0 To FModule.TransitiveImports.Count - 1 Do
              Begin
                Imp := FModule.TransitiveImports[I];
                LastSeg := Imp;
                If Pos('.', LastSeg) > 0 Then
                  LastSeg := Copy(LastSeg, LastDelimiter('.', LastSeg) + 1,
                             Length(LastSeg));
                If SameText(AName, Imp) Or SameText(AName, LastSeg) Then
                  Exit(True);
              End;
          End;
      End;

      Function TDelSafeEmitterPascal.EscapePascalString(Const S: String): string;

      Var 
        I: Integer;
        InQuotes: Boolean;
      Begin
        Result := '';
        InQuotes := False;
        For I := 1 To Length(S) Do
          Begin
            If S[I] In [#0..#31, #127] Then
              Begin
                If InQuotes Then
                  Begin
                    Result := Result + '''';
                    InQuotes := False;
                  End;
                Result := Result + '#' + IntToStr(Ord(S[I]));
              End
            Else
              Begin
                If Not InQuotes Then
                  Begin
                    Result := Result + '''';
                    InQuotes := True;
                  End;
                If S[I] = '''' Then
                  Result := Result + ''''''
                Else
                  Result := Result + S[I];
              End;
          End;
        If InQuotes Then
          Result := Result + '''';
        If Result = '' Then
          Result := '''''';
      End;

      Function TDelSafeEmitterPascal.EscapePascalChar(Const S: String): string;
      Begin
        If Length(S) = 0 Then Exit('#0');
        If S[1] In [#0..#31, #127] Then
          Result := '#' + IntToStr(Ord(S[1]))
        Else If S[1] = '''' Then
               Result := ''''''''''
        Else
          Result := '''' + S[1] + '''';
      End;

      Function IsIntegerType(Const AType: String): Boolean;
      Begin
        Result := (AType = 'Int8') Or (AType = 'Int16') Or (AType = 'Int32') Or
                  (AType = 'Int64') Or
                  (AType = 'UInt8') Or (AType = 'UInt16') Or (AType = 'UInt32')
                  Or (AType = 'UInt64') Or
                  (AType = 'USize') Or (AType = 'ISize') Or
                  (AType = 'CChar') Or (AType = 'CShort') Or (AType = 'CInt') Or
                  (AType = 'CUInt') Or (AType = 'CLong') Or (AType = 'CULong') Or
                  (AType = 'IntLiteral');
      End;

      Function TDelSafeEmitterPascal.ResolveAliasType(Const AType: String):

                                                                          string
      ;

      Var 
        Cur: string;
        Hops, I: Integer;
      Begin
        Cur := Trim(AType);
        Hops := 0;
        While (Hops < 8) And Assigned(FModule) Do
          Begin
            I := 0;
            While I < FModule.Types.Count Do
              Begin
                If (FModule.Types[I] is TASTTypeAliasDecl) And SameText(
                   TASTTypeAliasDecl(FModule.Types[I]).Name, Cur) Then
                  Begin
                    Cur := Trim(TASTTypeAliasDecl(FModule.Types[I]).TargetType);
                    Inc(Hops);
                    Break;
                  End;
                Inc(I);
              End;
            If I >= FModule.Types.Count Then Break;
          End;
        Result := Cur;
      End;

      Function TDelSafeEmitterPascal.IsSetType(Const AName: String): Boolean;

      Var 
        I: Integer;
        T: string;
      Begin
        T := ResolveAliasType(AName);
        If Pos('set of', T) > 0 Then Exit(True);
        If Assigned(FModule) Then
          For I := 0 To FModule.Types.Count - 1 Do
            If (FModule.Types[I] is TASTSetDecl) And SameText(TASTSetDecl(
               FModule.Types[I]).Name, T) Then
              Exit(True);
        Result := False;
      End;

      Function TDelSafeEmitterPascal.IsDynamicArrayType(Const AType: String):

                                                                         Boolean
      ;

      Var 
        I: Integer;
        T: string;
      Begin
        T := ResolveAliasType(AType);
        If Pos('array of ', T) = 1 Then Exit(True);
        If Assigned(FModule) Then
          For I := 0 To FModule.Types.Count - 1 Do
            If (FModule.Types[I] is TASTArrayDecl) And SameText(TASTArrayDecl(
               FModule.Types[I]).Name, T) And
               (TASTArrayDecl(FModule.Types[I]).Dims.Count = 0) Then
              Exit(True);
        Result := False;
      End;

      Function TDelSafeEmitterPascal.IsValueOptionType(Const AType: String):

                                                                         Boolean
      ;

      Var 
        T, Inner: string;
      Begin
        T := ResolveAliasType(AType);
        If Pos('Option<', T) <> 1 Then Exit(False);
        Inner := ResolveAliasType(Trim(Copy(T, 8, Length(T) - 8)));
        Result := (Inner <> '') And (Pos('Box<', Inner) <> 1) And (Pos('^',
                  Inner) <> 1) And (Inner <> 'Pointer');
      End;

      Function TDelSafeEmitterPascal.SplitResultTypes(Const AType: String; out
                                                     ValType, ErrType: String):

                                                                         Boolean
      ;

      Var 
        T, Inner: string;
        I, Depth, CommaPos: Integer;
      Begin
        ValType := 'Float64';
        ErrType := 'Int32';
        T := ResolveAliasType(AType);
        If Pos('Result<', T) <> 1 Then Exit(False);
        Inner := Copy(T, 8, Length(T) - 8);
        Depth := 0;
        CommaPos := 0;
        For I := 1 To Length(Inner) Do
          Begin
            If Inner[I] = '<' Then Inc(Depth)
            Else If Inner[I] = '>' Then Dec(Depth)
            Else If (Inner[I] = ',') And (Depth = 0) Then
                   Begin
                     CommaPos := I;
                     Break;
                   End;
          End;
        If CommaPos > 0 Then
          Begin
            ValType := Trim(Copy(Inner, 1, CommaPos - 1));
            ErrType := Trim(Copy(Inner, CommaPos + 1, Length(Inner)));
            Exit(True);
          End;
        Result := False;
      End;

      Function TDelSafeEmitterPascal.SafeUnwrapGeneric(Const AType, Prefix:
                                                      String): string;

      Var 
        T, Pre: string;
      Begin
        T := Trim(AType);
        Pre := Prefix + '<';
        If (Pos(Pre, T) = 1) And (Length(T) > Length(Pre)) And (T[Length(T)] =
           '>') Then
          Result := Trim(Copy(T, Length(Pre) + 1, Length(T) - Length(Pre) - 1))
        Else
          Result := '';
      End;

      Function TDelSafeEmitterPascal.SplitFnType(Const AType: String; ParamTypes:
                                                TStringList; out RetType: String
      ): Boolean;

      Var 
        T, Inner, Cur, AfterParen: string;
        I, DepthParen, DepthAngle, DepthBracket, ClosePos: Integer;
      Begin
        Result := False;
        ParamTypes.Clear;
        RetType := 'Void';
        T := Trim(AType);
        If Pos('fn(', T) <> 1 Then Exit;
        DepthParen := 0;
        ClosePos := 0;
        For I := 3 To Length(T) Do
          Begin
            If T[I] = '(' Then Inc(DepthParen)
            Else If T[I] = ')' Then
                   Begin
                     Dec(DepthParen);
                     If DepthParen = 0 Then
                       Begin
                         ClosePos := I;
                         Break;
                       End;
                   End;
          End;
        If ClosePos = 0 Then Exit;
        AfterParen := Trim(Copy(T, ClosePos + 1, Length(T)));
        If Pos('->', AfterParen) <> 1 Then Exit;
        RetType := Trim(Copy(AfterParen, 3, Length(AfterParen)));
        Inner := Trim(Copy(T, 4, ClosePos - 4));
        If Inner <> '' Then
          Begin
            DepthParen := 0;
            DepthAngle := 0;
            DepthBracket := 0;
            Cur := '';
            For I := 1 To Length(Inner) Do
              Begin
                Case Inner[I] Of 
                  '<': Inc(DepthAngle);
                  '>': Dec(DepthAngle);
                  '(': Inc(DepthParen);
                  ')': Dec(DepthParen);
                  '[': Inc(DepthBracket);
                  ']': Dec(DepthBracket);
                End;
                If (Inner[I] = ',') And (DepthAngle = 0) And (DepthParen = 0)
                   And (DepthBracket = 0) Then
                  Begin
                    ParamTypes.Add(Trim(Cur));
                    Cur := '';
                  End
                Else
                  Cur := Cur + Inner[I];
              End;
            If Trim(Cur) <> '' Then ParamTypes.Add(Trim(Cur));
          End;
        Result := RetType <> '';
      End;

      Function TDelSafeEmitterPascal.FnTypeTag(Const AType: String): string;

      Var 
        Params: TStringList;
        RetT: string;
        I: Integer;
      Begin
        Params := TStringList.Create;
        Try
          If SplitFnType(AType, Params, RetT) Then
            Begin
              If Params.Count = 0 Then
                Result := 'void'
              Else
                Begin
                  Result := '';
                  For I := 0 To Params.Count - 1 Do
                    Begin
                      If I > 0 Then Result := Result + '_';
                      Result := Result + MangleTypeTag(Params[I]);
                    End;
                End;
              Result := Result + '__ret__' + MangleTypeTag(RetT);
            End
          Else
            Result := 'unknown';
        Finally
          Params.Free;
      End;
  End;

Procedure TDelSafeEmitterPascal.RegisterFnType(Const AType: String);

Var 
  T, Tag: string;
Begin
  T := ResolveAliasType(Trim(AType));
  If Pos('fn(', T) <> 1 Then Exit;
  Tag := FnTypeTag(T);
  If FFnTags.IndexOf(Tag) < 0 Then
    Begin
      FFnTags.Add(Tag);
      FFnSigs.Add(T);
    End;
End;

Procedure TDelSafeEmitterPascal.RegisterLambda(Lambda: TASTLambdaExpr);
Begin
  If Assigned(Lambda) And (FLambdas.IndexOf(Lambda) < 0) Then
    FLambdas.Add(Lambda);
End;

Procedure TDelSafeEmitterPascal.RegisterThunkFunc(Const FuncName: String);
Begin
  If (FuncName <> '') And (FThunkFuncs.IndexOf(FuncName) < 0) Then
    FThunkFuncs.Add(FuncName);
End;

Function TDelSafeEmitterPascal.RegisterTaskType(Const AType: String): string;

Var 
  T, InnerT, Tag: string;
Begin
  T := ResolveAliasType(Trim(AType));
  If (Copy(T, 1, 5) <> 'Task<') Or (T[Length(T)] <> '>') Then Exit('');
  InnerT := Trim(Copy(T, 6, Length(T) - 6));
  If InnerT = '' Then InnerT := 'Void';
  Tag := MangleTypeTag(InnerT);
  If FTaskTags.IndexOf(Tag) < 0 Then
    Begin
      FTaskTags.Add(Tag);
      FTaskInners.Add(InnerT);
    End;
  Result := Tag;
End;

Function TDelSafeEmitterPascal.RegisterChanType(Const AType: String; OptTags,
                                               OptInners: TStrings): string;

Var 
  T, ElemT, Tag, OptTag: string;
Begin
  T := ResolveAliasType(Trim(AType));
  If (Copy(T, 1, 8) <> 'Channel<') Or (T[Length(T)] <> '>') Then Exit('');
  ElemT := Trim(Copy(T, 9, Length(T) - 9));
  If ElemT = '' Then ElemT := 'Int32';
  Tag := MangleTypeTag(ElemT);
  If FChanTags.IndexOf(Tag) < 0 Then
    Begin
      FChanTags.Add(Tag);
      FChanElems.Add(ElemT);
    End;
  If Assigned(OptTags) And Assigned(OptInners) And IsTypedValueOption('Option<'
     + ElemT + '>', ElemT) Then
    Begin
      OptTag := MangleTypeTag(ElemT);
      If OptTags.IndexOf(OptTag) < 0 Then
        Begin
          OptTags.Add(OptTag);
          OptInners.Add(ElemT);
        End;
    End;
  Result := Tag;
End;

Procedure TDelSafeEmitterPascal.RegisterSpawn(Spawn: TASTSpawnExpr);
Begin
  If Assigned(Spawn) And (FSpawns.IndexOf(Spawn) < 0) Then
    FSpawns.Add(Spawn);
End;

Function TDelSafeEmitterPascal.MangleTypeTag(Const AType: String): string;

Var 
  T, ValT, ErrT, InnerT, Res: string;
  I: Integer;
  Ch: Char;
Begin
  T := ResolveAliasType(Trim(AType));
  If T = '' Then Exit('Void');
  If Pos('fn(', T) = 1 Then
    Exit('Fn__' + FnTypeTag(T));
  If (Copy(T, 1, 5) = 'Task<') And (T[Length(T)] = '>') Then
    Exit('Task__' + MangleTypeTag(Copy(T, 6, Length(T) - 6)));
  If (Copy(T, 1, 8) = 'Channel<') And (T[Length(T)] = '>') Then
    Exit('Chan__' + MangleTypeTag(Copy(T, 9, Length(T) - 9)));
  If Pos('^', T) = 1 Then
    Exit('ptr_' + MangleTypeTag(Copy(T, 2, Length(T))));
  If Pos('array of ', T) = 1 Then
    Exit('arr_' + MangleTypeTag(Copy(T, 10, Length(T))));
  If SplitResultTypes(T, ValT, ErrT) Then
    Exit('Result__' + MangleTypeTag(ValT) + '__' + MangleTypeTag(ErrT));
  If Pos('Option<', T) = 1 Then
    Begin
      InnerT := SafeUnwrapGeneric(T, 'Option');
      If InnerT <> '' Then
        Exit('Option__' + MangleTypeTag(InnerT));
    End;
  If Pos('Box<', T) = 1 Then
    Begin
      InnerT := SafeUnwrapGeneric(T, 'Box');
      If InnerT <> '' Then
        Exit('Box__' + MangleTypeTag(InnerT));
    End;
  Res := '';
  For I := 1 To Length(T) Do
    Begin
      Ch := T[I];
      If Ch In ['A'..'Z', 'a'..'z', '0'..'9', '_'] Then
        Res := Res + Ch
      Else If (Res = '') Or (Res[Length(Res)] <> '_') Then
             Res := Res + '_';
    End;
  Result := Res;
End;

Function TDelSafeEmitterPascal.IsCompoundMonadType(Const AType: String): Boolean;

Var 
  T, K, V: string;
  I: Integer;
  Enm: TASTEnumDecl;
Begin
  T := ResolveAliasType(Trim(AType));
  If (T = '') Or (T = 'IntLiteral') Or (T = 'FloatLiteral') Or
     (T = 'GenericValue') Or (T = 'GenericError') Or (T = 'GenericNone') Or
     (T = 'Int8') Or (T = 'Int16') Or (T = 'Int32') Or
     (T = 'UInt8') Or (T = 'UInt16') Or (T = 'UInt32') Or
     (T = 'Float32') Or (T = 'Float64') Or (T = 'Bool') Or (T = 'Char') Or
     (T = 'String') Or (T = 'Pointer') Or (Pos('^', T) = 1) Or (Pos('Box<', T) =
     1) Then
    Exit(False);

  If SameText(T, 'Int64') Or SameText(T, 'UInt64') Or
     SameText(T, 'ISize') Or SameText(T, 'USize') Then
    Exit(True);

  If (Pos('array of ', T) = 1) Or (Pos('array[', T) = 1) Or (Pos('fn(', T) = 1)
     Or
     (Pos('Task<', T) = 1) Or (Pos('Channel<', T) = 1) Or
     (Pos('Option<', T) = 1) Or (Pos('Result<', T) = 1) Or IsMapType(T, K, V)
    Then
    Exit(True);

  Enm := FindEnumDecl(T);
  If Assigned(Enm) Then
    Exit(Enm.HasPayload);

  If Assigned(FModule) Then
    Begin
      For I := 0 To FModule.Types.Count - 1 Do
        Begin
          If (TASTNode(FModule.Types[I]) is TASTRecordDecl) And SameText(
             TASTRecordDecl(FModule.Types[I]).Name, T) Then
            Exit(True);
          If (TASTNode(FModule.Types[I]) is TASTArrayDecl) And SameText(
             TASTArrayDecl(FModule.Types[I]).Name, T) Then
            Exit(True);
        End;
    End;
  Result := False;
End;

Function TDelSafeEmitterPascal.IsTypedValueOption(Const AType: String; out InnerT
                                                 : String): Boolean;

Var 
  T: string;
Begin
  InnerT := '';
  If Not IsValueOptionType(AType) Then Exit(False);
  T := ResolveAliasType(AType);
  InnerT := ResolveAliasType(SafeUnwrapGeneric(T, 'Option'));
  If (InnerT = '') Or (InnerT = 'GenericNone') Or (InnerT = 'IntLiteral') Or
     (InnerT = 'FloatLiteral') Or (InnerT = 'Void') Then
    Exit(False);
  Result := True;
End;

Function TDelSafeEmitterPascal.IsTypedResult(Const AType: String; out ValT, ErrT:
                                            String): Boolean;
Begin
  If Not SplitResultTypes(AType, ValT, ErrT) Then Exit(False);
  ValT := ResolveAliasType(ValT);
  ErrT := ResolveAliasType(ErrT);
  If (ValT = '') Or (ErrT = '') Or (ValT = 'GenericValue') Or
     (ErrT = 'GenericError') Or (ValT = 'IntLiteral') Or
     (ValT = 'FloatLiteral') Or (ValT = 'Void') Or (ErrT = 'Void') Then
    Exit(False);
  Result := True;
End;

Function TDelSafeEmitterPascal.GetMatchArmBindingCount(CaseNode: TASTMatchCase):

                                                                         Integer
;
Begin
  If CaseNode.Pattern.Bindings.Count > 0 Then
    Result := CaseNode.Pattern.Bindings.Count
  Else If CaseNode.Pattern.IsLet And (CaseNode.Pattern.SubPattern <> '') Then
         Result := 1
  Else
    Result := 0;
End;

Procedure TDelSafeEmitterPascal.GetMatchArmBindingInfo(CaseNode: TASTMatchCase;
                                                      Idx: Integer; Const
                                                      MatchedType: String;
                                                      out BindName, TargetVar,
                                                      BindType: String);

Var 
  PatStr, ValF, ErrF, EnmName, VarName: string;
  PDot: Integer;
  Enm: TASTEnumDecl;
  VarN: TASTEnumVariant;
  J: Integer;
Begin
  If CaseNode.Pattern.Bindings.Count > 0 Then
    BindName := CaseNode.Pattern.Bindings[Idx]
  Else
    BindName := CaseNode.Pattern.SubPattern;

  TargetVar := Format('_mb_%d_%d_%s', [CaseNode.Line, CaseNode.Col, BindName]);
  BindType := MatchedType;
  PatStr := CaseNode.Pattern.Value;

  If PatStr = '_' Then
    BindType := MatchedType
  Else If Pos('Ok', PatStr) = 1 Then
         Begin
           SplitResultTypes(MatchedType, ValF, ErrF);
           BindType := ValF;
         End
  Else If Pos('Err', PatStr) = 1 Then
         Begin
           SplitResultTypes(MatchedType, ValF, ErrF);
           BindType := ErrF;
         End
  Else If PatStr = 'Some' Then
         Begin
           BindType := SafeUnwrapGeneric(MatchedType, 'Option');
           If BindType = '' Then BindType := 'Int32';
         End
  Else
    Begin
      Enm := FindEnumDecl(MatchedType);
      If Assigned(Enm) And Enm.HasPayload Then
        Begin
          EnmName := PatStr;
          PDot := Pos('.', EnmName);
          If PDot > 0 Then VarName := Copy(EnmName, PDot + 1, Length(EnmName))
          Else VarName := EnmName;
          For J := 0 To Enm.Variants.Count - 1 Do
            Begin
              VarN := TASTEnumVariant(Enm.Variants[J]);
              If SameText(VarN.Name, VarName) And (Idx < VarN.Fields.Count) Then
                Begin
                  BindType := TASTRecordField(VarN.Fields[Idx]).TypeName;
                  Break;
                End;
            End;
        End;
    End;
End;

Procedure TDelSafeEmitterPascal.PushMatchBindings(CaseNode: TASTMatchCase; Const
                                                 MatchedType: String);

Var 
  I, Cnt: Integer;
  BName, TVar, BType: string;
Begin
  Cnt := GetMatchArmBindingCount(CaseNode);
  For I := 0 To Cnt - 1 Do
    Begin
      GetMatchArmBindingInfo(CaseNode, I, MatchedType, BName, TVar, BType);
      If (BName <> '') And (BName <> '_') Then
        Begin
          FMatchBindNames.Add(BName);
          FMatchBindTargets.Add(TVar);
          FMatchBindTypes.Add(BType);
        End;
    End;
End;

Procedure TDelSafeEmitterPascal.PopMatchBindings(Count: Integer);

Var 
  I: Integer;
Begin
  For I := 1 To Count Do
    Begin
      If FMatchBindNames.Count > 0 Then
        Begin
          FMatchBindNames.Delete(FMatchBindNames.Count - 1);
          FMatchBindTargets.Delete(FMatchBindTargets.Count - 1);
          FMatchBindTypes.Delete(FMatchBindTypes.Count - 1);
        End;
    End;
End;

Procedure TDelSafeEmitterPascal.CollectTypedMonadsFromType(Const AType: String;
                                                          OptTags, OptInners,
                                                          ResTags, ResVals,
                                                          ResErrs: TStrings);

Var 
  T, InnerT, ValT, ErrT, Tag, KeyT, ValM, RetT: string;
  FnParams: TStringList;
  K: Integer;
Begin
  T := ResolveAliasType(Trim(AType));
  If T = '' Then Exit;
  FnParams := TStringList.Create;
  Try
    If IsSpanType(T, InnerT) Then
      Begin
        RegisterSpanType(T);
        CollectTypedMonadsFromType(InnerT, OptTags, OptInners, ResTags, ResVals, ResErrs);
        Exit;
      End;
    If SplitCFnType(T, FnParams, RetT) Then
      Begin
        For K := 0 To FnParams.Count - 1 Do
          CollectTypedMonadsFromType(FnParams[K], OptTags, OptInners, ResTags,
                                     ResVals, ResErrs);
        If (RetT <> '') And (Not SameText(RetT, 'Void')) Then
          CollectTypedMonadsFromType(RetT, OptTags, OptInners, ResTags, ResVals,
                                     ResErrs);
        RegisterCFnType(T);
        Exit;
      End;
    If SplitFnType(T, FnParams, RetT) Then
      Begin
        For K := 0 To FnParams.Count - 1 Do
          CollectTypedMonadsFromType(FnParams[K], OptTags, OptInners, ResTags,
                                     ResVals, ResErrs);
        If (RetT <> '') And (Not SameText(RetT, 'Void')) Then
          CollectTypedMonadsFromType(RetT, OptTags, OptInners, ResTags, ResVals,
                                     ResErrs);
        RegisterFnType(T);
        Exit;
      End;
  Finally
    FnParams.Free;
End;
If Pos('^', T) = 1 Then
  Begin
    CollectTypedMonadsFromType(Copy(T, 2, Length(T)), OptTags, OptInners,
    ResTags, ResVals, ResErrs);
    Exit;
  End;
If Pos('array of ', T) = 1 Then
  Begin
    InnerT := Trim(Copy(T, 10, Length(T)));
    CollectTypedMonadsFromType(InnerT, OptTags, OptInners, ResTags, ResVals,
                               ResErrs);
    If Not ((InnerT = 'Int8') Or (InnerT = 'Int16') Or (InnerT = 'Int32') Or (
       InnerT = 'Int64') Or
       (InnerT = 'UInt8') Or (InnerT = 'UInt16') Or (InnerT = 'UInt32') Or (
       InnerT = 'UInt64') Or
       (InnerT = 'Float32') Or (InnerT = 'Float64') Or (InnerT = 'Bool') Or (
       InnerT = 'Char') Or
       (InnerT = 'String') Or (InnerT = 'Pointer')) Then
      Begin
        Tag := MangleTypeTag(InnerT);
        If Assigned(FDynTags) And (FDynTags.IndexOf(Tag) = -1) Then
          Begin
            FDynTags.Add(Tag);
            FDynElems.Add(InnerT);
          End;
      End;
    Exit;
  End;
If IsMapType(T, KeyT, ValM) Then
  Begin
    CollectTypedMonadsFromType(KeyT, OptTags, OptInners, ResTags, ResVals,
                               ResErrs);
    CollectTypedMonadsFromType(ValM, OptTags, OptInners, ResTags, ResVals,
                               ResErrs);
    Exit;
  End;
If (Copy(T, 1, 5) = 'Task<') And (T[Length(T)] = '>') Then
  Begin
    InnerT := Trim(Copy(T, 6, Length(T) - 6));
    If InnerT = '' Then InnerT := 'Void';
    If Not SameText(InnerT, 'Void') Then
      CollectTypedMonadsFromType(InnerT, OptTags, OptInners, ResTags, ResVals,
                                 ResErrs);
    RegisterTaskType('Task<' + InnerT + '>');
    Exit;
  End;
If (Copy(T, 1, 8) = 'Channel<') And (T[Length(T)] = '>') Then
  Begin
    InnerT := Trim(Copy(T, 9, Length(T) - 9));
    If InnerT = '' Then InnerT := 'Int32';
    CollectTypedMonadsFromType(InnerT, OptTags, OptInners, ResTags, ResVals,
                               ResErrs);
    CollectTypedMonadsFromType('Option<' + InnerT + '>', OptTags, OptInners,
                               ResTags, ResVals, ResErrs);
    RegisterChanType('Channel<' + InnerT + '>', OptTags, OptInners);
    Exit;
  End;
If IsTypedValueOption(T, InnerT) Then
  Begin
    CollectTypedMonadsFromType(InnerT, OptTags, OptInners, ResTags, ResVals,
                               ResErrs);
    Tag := MangleTypeTag(InnerT);
    If OptTags.IndexOf(Tag) = -1 Then
      Begin
        OptTags.Add(Tag);
        OptInners.Add(InnerT);
      End;
  End
Else If IsTypedResult(T, ValT, ErrT) Then
       Begin
         CollectTypedMonadsFromType(ValT, OptTags, OptInners, ResTags, ResVals,
                                    ResErrs);
         CollectTypedMonadsFromType(ErrT, OptTags, OptInners, ResTags, ResVals,
                                    ResErrs);
         Tag := MangleTypeTag(ValT) + '__' + MangleTypeTag(ErrT);
         If ResTags.IndexOf(Tag) = -1 Then
           Begin
             ResTags.Add(Tag);
             ResVals.Add(ValT);
             ResErrs.Add(ErrT);
           End;
       End;
End;

Procedure TDelSafeEmitterPascal.CollectTypedMonadsFromExpr(Expr: TASTExpr;
                                                          OptTags, OptInners,
                                                          ResTags, ResVals,
                                                          ResErrs: TStrings);

Var 
  I, Cnt, AddedB: Integer;
  Call: TASTCallExpr;
  ME: TASTMatchExpr;
  CaseN: TASTMatchCase;
  MT, BName, TVar, BType: string;
Begin
  If Not Assigned(Expr) Then Exit;
  If Expr is TASTIdentifierExpr Then
    Begin
      If TASTIdentifierExpr(Expr).IsFnValueRef Then
        Begin
          CollectTypedMonadsFromType(TASTIdentifierExpr(Expr).ResolvedFnType,
          OptTags, OptInners, ResTags, ResVals, ResErrs);
          RegisterThunkFunc(TASTIdentifierExpr(Expr).Name);
        End;
      If TASTIdentifierExpr(Expr).ResolvedMonadType <> '' Then
        CollectTypedMonadsFromType(TASTIdentifierExpr(Expr).ResolvedMonadType,
        OptTags, OptInners, ResTags, ResVals, ResErrs);
    End
  Else If Expr is TASTTupleLiteralExpr Then
         Begin
           CollectTypedMonadsFromType(TASTTupleLiteralExpr(Expr).ResolvedType,
           OptTags, OptInners, ResTags, ResVals, ResErrs);
           For I := 0 To TASTTupleLiteralExpr(Expr).Elements.Count - 1 Do
             CollectTypedMonadsFromExpr(TASTExpr(TASTTupleLiteralExpr(Expr).
             Elements[I]), OptTags, OptInners, ResTags, ResVals, ResErrs);
         End
  Else If Expr is TASTLambdaExpr Then
         Begin
           CollectTypedMonadsFromType(TASTLambdaExpr(Expr).ResolvedFnType,
           OptTags, OptInners, ResTags, ResVals, ResErrs);
           RegisterLambda(TASTLambdaExpr(Expr));
           For I := 0 To TASTLambdaExpr(Expr).CaptureTypes.Count - 1 Do
             CollectTypedMonadsFromType(TASTLambdaExpr(Expr).CaptureTypes[I],
             OptTags, OptInners, ResTags, ResVals, ResErrs);
           If Assigned(TASTLambdaExpr(Expr).BodyExpr) Then
             CollectTypedMonadsFromExpr(TASTLambdaExpr(Expr).BodyExpr, OptTags,
             OptInners, ResTags, ResVals, ResErrs)
           Else
             CollectTypedMonadsFromStmts(TASTLambdaExpr(Expr).BodyStmts, OptTags
             , OptInners, ResTags, ResVals, ResErrs);
         End
  Else If Expr is TASTMemberAccessExpr Then
         CollectTypedMonadsFromExpr(TASTMemberAccessExpr(Expr).Target, OptTags,
         OptInners, ResTags, ResVals, ResErrs)
  Else If Expr is TASTBinaryExpr Then
         Begin
           CollectTypedMonadsFromExpr(TASTBinaryExpr(Expr).Left, OptTags,
           OptInners, ResTags, ResVals, ResErrs);
           CollectTypedMonadsFromExpr(TASTBinaryExpr(Expr).Right, OptTags,
           OptInners, ResTags, ResVals, ResErrs);
         End
  Else If Expr is TASTUnaryExpr Then
         Begin
           If TASTUnaryExpr(Expr).Op = '?' Then
             CollectTypedMonadsFromType(GetExprTypeName(TASTUnaryExpr(Expr).Expr
             ), OptTags, OptInners, ResTags, ResVals, ResErrs);
           CollectTypedMonadsFromExpr(TASTUnaryExpr(Expr).Expr, OptTags,
           OptInners, ResTags, ResVals, ResErrs);
         End
  Else If Expr is TASTCastExpr Then
         CollectTypedMonadsFromExpr(TASTCastExpr(Expr).Expr, OptTags,
         OptInners, ResTags, ResVals, ResErrs)
  Else If Expr is TASTAwaitExpr Then
         Begin
           CollectTypedMonadsFromExpr(TASTAwaitExpr(Expr).Expr, OptTags,
           OptInners, ResTags, ResVals, ResErrs);
           CollectTypedMonadsFromType(GetExprTypeName(TASTAwaitExpr(Expr).Expr),
           OptTags, OptInners, ResTags, ResVals, ResErrs);
         End
  Else If Expr is TASTSpawnExpr Then
         Begin
           RegisterSpawn(TASTSpawnExpr(Expr));
           If TASTSpawnExpr(Expr).ResolvedTaskType <> '' Then
             CollectTypedMonadsFromType(TASTSpawnExpr(Expr).ResolvedTaskType,
             OptTags, OptInners, ResTags, ResVals, ResErrs);
           For I := 0 To TASTSpawnExpr(Expr).CaptureTypes.Count - 1 Do
             CollectTypedMonadsFromType(TASTSpawnExpr(Expr).CaptureTypes[I],
             OptTags, OptInners, ResTags, ResVals, ResErrs);
           CollectTypedMonadsFromExpr(TASTSpawnExpr(Expr).CallExpr, OptTags,
           OptInners, ResTags, ResVals, ResErrs);
         End
  Else If Expr is TASTCallExpr Then
         Begin
           Call := TASTCallExpr(Expr);
           If SameText(Call.Callee, 'NewChannel') And (Call.GenericArgs.Count =
              1) Then
             CollectTypedMonadsFromType('Channel<' + Call.GenericArgs[0] + '>',
                                        OptTags, OptInners, ResTags, ResVals,
                                        ResErrs);
           If Assigned(Call.CalleeExpr) Then
             CollectTypedMonadsFromExpr(Call.CalleeExpr, OptTags, OptInners,
                                        ResTags, ResVals, ResErrs);
           If Call.IsIndirectCall And (Call.IndirectFnType <> '') Then
             CollectTypedMonadsFromType(Call.IndirectFnType, OptTags, OptInners,
                                        ResTags, ResVals, ResErrs);
           If Call.ResolvedMonadType <> '' Then
             CollectTypedMonadsFromType(Call.ResolvedMonadType, OptTags,
                                        OptInners, ResTags, ResVals, ResErrs)
           Else If SameText(Call.Callee, 'SpanFromPtr') And (Call.GenericArgs.Count = 1) Then
             CollectTypedMonadsFromType('Span<' + Call.GenericArgs[0] + '>', OptTags,
                                        OptInners, ResTags, ResVals, ResErrs)
           Else If (SameText(Call.Callee, 'SpanFromArray') Or SameText(Call.Callee, 'AsSpan') Or
                    SameText(Call.Callee, 'AsReadOnlySpan') Or SameText(Call.Callee, 'AsBytes') Or
                    SameText(Call.Callee, 'SubSpan')) And
                   (Call.Args.Count >= 1) Then
             CollectTypedMonadsFromType(GetExprTypeName(Call), OptTags,
                                        OptInners, ResTags, ResVals, ResErrs)
           Else If (Call.Callee = 'Some') And (Call.Args.Count >= 1) Then
                  CollectTypedMonadsFromType('Option<' + GetExprTypeName(
                                             TASTCallArg(Call.Args[0]).Expr) +
                  '>', OptTags, OptInners, ResTags, ResVals, ResErrs)
           Else If ((Call.Callee = 'Ok') And (Call.Args.Count >= 1)) Or (Call.Callee = 'Err') Then
                  CollectTypedMonadsFromType(GetExprTypeName(Call), OptTags,
                                             OptInners, ResTags, ResVals, ResErrs)
           Else If SameText(Call.Callee, 'TryStrToInt') Then
                  CollectTypedMonadsFromType('Option<Int32>', OptTags, OptInners, ResTags, ResVals, ResErrs)
           Else If SameText(Call.Callee, 'TryStrToFloat') Then
                  CollectTypedMonadsFromType('Option<Float64>', OptTags, OptInners, ResTags, ResVals, ResErrs);
           For I := 0 To Call.Args.Count - 1 Do
             CollectTypedMonadsFromExpr(TASTCallArg(Call.Args[I]).Expr, OptTags,
             OptInners, ResTags, ResVals, ResErrs);
         End
  Else If Expr is TASTIndexExpr Then
         Begin
           CollectTypedMonadsFromExpr(TASTIndexExpr(Expr).Target, OptTags,
           OptInners, ResTags, ResVals, ResErrs);
           For I := 0 To TASTIndexExpr(Expr).Indices.Count - 1 Do
             CollectTypedMonadsFromExpr(TASTExpr(TASTIndexExpr(Expr).Indices[I])
             , OptTags, OptInners, ResTags, ResVals, ResErrs);
         End
  Else If Expr is TASTSetLiteralExpr Then
         Begin
           For I := 0 To TASTSetLiteralExpr(Expr).Elements.Count - 1 Do
             CollectTypedMonadsFromExpr(TASTExpr(TASTSetLiteralExpr(Expr).
             Elements[I]), OptTags, OptInners, ResTags, ResVals, ResErrs);
         End
  Else If Expr is TASTMapLiteralExpr Then
         Begin
           For I := 0 To TASTMapLiteralExpr(Expr).Keys.Count - 1 Do
             Begin
               CollectTypedMonadsFromExpr(TASTExpr(TASTMapLiteralExpr(Expr).Keys
               [I]), OptTags, OptInners, ResTags, ResVals, ResErrs);
               CollectTypedMonadsFromExpr(TASTExpr(TASTMapLiteralExpr(Expr).
               Values[I]), OptTags, OptInners, ResTags, ResVals, ResErrs);
             End;
         End
  Else If Expr is TASTIfExpr Then
         Begin
           CollectTypedMonadsFromExpr(TASTIfExpr(Expr).Condition, OptTags,
           OptInners, ResTags, ResVals, ResErrs);
           CollectTypedMonadsFromExpr(TASTIfExpr(Expr).ThenExpr, OptTags,
           OptInners, ResTags, ResVals, ResErrs);
           CollectTypedMonadsFromExpr(TASTIfExpr(Expr).ElseExpr, OptTags,
           OptInners, ResTags, ResVals, ResErrs);
         End
  Else If Expr is TASTMatchExpr Then
         Begin
           ME := TASTMatchExpr(Expr);
           CollectTypedMonadsFromExpr(ME.Expr, OptTags, OptInners, ResTags,
                                      ResVals, ResErrs);
           MT := ResolveAliasType(GetExprTypeName(ME.Expr));
           CollectTypedMonadsFromType(MT, OptTags, OptInners, ResTags, ResVals,
                                      ResErrs);
           For I := 0 To ME.Cases.Count - 1 Do
             Begin
               CaseN := TASTMatchCase(ME.Cases[I]);
               Cnt := GetMatchArmBindingCount(CaseN);
               For AddedB := 0 To Cnt - 1 Do
                 Begin
                   GetMatchArmBindingInfo(CaseN, AddedB, MT, BName, TVar, BType)
                   ;
                   If (BName <> '') And (BName <> '_') Then
                     Begin
                       FMatchBindNames.Add(BName);
                       FMatchBindTargets.Add(TVar);
                       FMatchBindTypes.Add(BType);
                     End;
                 End;
               Try
                 CollectTypedMonadsFromExpr(CaseN.Guard, OptTags, OptInners,
                                            ResTags, ResVals, ResErrs);
                 CollectTypedMonadsFromExpr(CaseN.ValueExpr, OptTags, OptInners,
                                            ResTags, ResVals, ResErrs);
               Finally
                 For AddedB := 0 To Cnt - 1 Do
                   Begin
                     GetMatchArmBindingInfo(CaseN, AddedB, MT, BName, TVar,
                                            BType);
                     If (BName <> '') And (BName <> '_') Then PopMatchBindings(1
                       );
                   End;
             End;
         End;
End;
End;

Procedure TDelSafeEmitterPascal.CollectTypedMonadsFromStmts(Stmts: TASTNodeList;
                                                           OptTags, OptInners,
                                                           ResTags, ResVals,
                                                           ResErrs: TStrings);

Var 
  I, J, K, Cnt: Integer;
  S: TASTStmt;
  VD: TASTVarDecl;
  ForS: TASTForStmt;
  MS: TASTMatchStmt;
  CN: TASTMatchCase;
  MT, BName, TVar, BType: string;
Begin
  If Not Assigned(Stmts) Then Exit;
  For I := 0 To Stmts.Count - 1 Do
    Begin
      S := TASTStmt(Stmts[I]);
      If S is TASTVarDeclStmt Then
        Begin
          For K := 0 To TASTVarDeclStmt(S).Decls.Count - 1 Do
            Begin
              VD := TASTVarDecl(TASTVarDeclStmt(S).Decls[K]);
              CollectTypedMonadsFromType(VD.TypeName, OptTags, OptInners,
                                         ResTags, ResVals, ResErrs);
              CollectTypedMonadsFromExpr(VD.InitialExpr, OptTags, OptInners,
                                         ResTags, ResVals, ResErrs);
            End;
        End
      Else If S is TASTAssignStmt Then
             Begin
               CollectTypedMonadsFromExpr(TASTAssignStmt(S).Target, OptTags,
               OptInners, ResTags, ResVals, ResErrs);
               CollectTypedMonadsFromExpr(TASTAssignStmt(S).Expr, OptTags,
               OptInners, ResTags, ResVals, ResErrs);
             End
      Else If S is TASTCallStmt Then
             CollectTypedMonadsFromExpr(TASTCallStmt(S).CallExpr, OptTags,
             OptInners, ResTags, ResVals, ResErrs)
      Else If S is TASTExprStmt Then
             CollectTypedMonadsFromExpr(TASTExprStmt(S).Expr, OptTags, OptInners
             , ResTags, ResVals, ResErrs)
      Else If S is TASTReturnStmt Then
             CollectTypedMonadsFromExpr(TASTReturnStmt(S).Expr, OptTags,
             OptInners, ResTags, ResVals, ResErrs)
      Else If S is TASTIfStmt Then
             Begin
               CollectTypedMonadsFromExpr(TASTIfStmt(S).Condition, OptTags,
               OptInners, ResTags, ResVals, ResErrs);
               CollectTypedMonadsFromStmts(TASTIfStmt(S).ThenBranch, OptTags,
               OptInners, ResTags, ResVals, ResErrs);
               CollectTypedMonadsFromStmts(TASTIfStmt(S).ElseBranch, OptTags,
               OptInners, ResTags, ResVals, ResErrs);
             End
      Else If S is TASTWhileStmt Then
             Begin
               CollectTypedMonadsFromExpr(TASTWhileStmt(S).Condition, OptTags,
               OptInners, ResTags, ResVals, ResErrs);
               CollectTypedMonadsFromStmts(TASTWhileStmt(S).Body, OptTags,
               OptInners, ResTags, ResVals, ResErrs);
             End
      Else If S is TASTForStmt Then
             Begin
               ForS := TASTForStmt(S);
               CollectTypedMonadsFromExpr(ForS.StartExpr, OptTags, OptInners,
                                          ResTags, ResVals, ResErrs);
               CollectTypedMonadsFromExpr(ForS.EndExpr, OptTags, OptInners,
                                          ResTags, ResVals, ResErrs);
               CollectTypedMonadsFromExpr(ForS.CollectionExpr, OptTags,
                                          OptInners, ResTags, ResVals, ResErrs);
               CollectTypedMonadsFromStmts(ForS.Body, OptTags, OptInners,
                                           ResTags, ResVals, ResErrs);
             End
      Else If S is TASTRepeatStmt Then
             Begin
               CollectTypedMonadsFromStmts(TASTRepeatStmt(S).Body, OptTags,
               OptInners, ResTags, ResVals, ResErrs);
               CollectTypedMonadsFromExpr(TASTRepeatStmt(S).Condition, OptTags,
               OptInners, ResTags, ResVals, ResErrs);
             End
      Else If S is TASTUnsafeStmt Then
             CollectTypedMonadsFromStmts(TASTUnsafeStmt(S).Body, OptTags,
             OptInners, ResTags, ResVals, ResErrs)
      Else If S is TASTTryStmt Then
             Begin
               CollectTypedMonadsFromStmts(TASTTryStmt(S).TryBody, OptTags,
               OptInners, ResTags, ResVals, ResErrs);
               CollectTypedMonadsFromStmts(TASTTryStmt(S).ExceptBody, OptTags,
               OptInners, ResTags, ResVals, ResErrs);
             End
      Else If S is TASTMatchStmt Then
             Begin
               MS := TASTMatchStmt(S);
               CollectTypedMonadsFromExpr(MS.Expr, OptTags, OptInners, ResTags,
                                          ResVals, ResErrs);
               MT := ResolveAliasType(GetExprTypeName(MS.Expr));
               CollectTypedMonadsFromType(MT, OptTags, OptInners, ResTags,
                                          ResVals, ResErrs);
               For K := 0 To MS.Cases.Count - 1 Do
                 Begin
                   CN := TASTMatchCase(MS.Cases[K]);
                   Cnt := GetMatchArmBindingCount(CN);
                   For J := 0 To Cnt - 1 Do
                     Begin
                       GetMatchArmBindingInfo(CN, J, MT, BName, TVar, BType);
                       If (BName <> '') And (BName <> '_') Then
                         Begin
                           FMatchBindNames.Add(BName);
                           FMatchBindTargets.Add(TVar);
                           FMatchBindTypes.Add(BType);
                         End;
                     End;
                   Try
                     CollectTypedMonadsFromExpr(CN.Guard, OptTags, OptInners,
                                                ResTags, ResVals, ResErrs);
                     CollectTypedMonadsFromStmts(CN.Body, OptTags, OptInners,
                                                 ResTags, ResVals, ResErrs);
                   Finally
                     For J := 0 To Cnt - 1 Do
                       Begin
                         GetMatchArmBindingInfo(CN, J, MT, BName, TVar, BType);
                         If (BName <> '') And (BName <> '_') Then
                           PopMatchBindings(1);
                       End;
                 End;
             End;
    End;
End;
End;

Procedure TDelSafeEmitterPascal.CollectTypedMonadsFromModule(AModule: TASTModule;
                                                            OptTags, OptInners,
                                                            ResTags, ResVals,
                                                            ResErrs: TStrings);

Var 
  I, J, K: Integer;
  Node: TASTNode;
  Rec: TASTRecordDecl;
  Enm: TASTEnumDecl;
  VarN: TASTEnumVariant;
  Func: TASTFunction;
  OldFunc: TASTFunction;
  OldProg: TASTProgramBlock;
Begin
  For I := 0 To AModule.Types.Count - 1 Do
    Begin
      Node := AModule.Types[I];
      If Node is TASTRecordDecl Then
        Begin
          Rec := TASTRecordDecl(Node);
          If Rec.GenericParams.Count = 0 Then
            For J := 0 To Rec.Fields.Count - 1 Do
              CollectTypedMonadsFromType(TASTRecordField(Rec.Fields[J]).TypeName
              , OptTags, OptInners, ResTags, ResVals, ResErrs);
        End
      Else If Node is TASTEnumDecl Then
             Begin
               Enm := TASTEnumDecl(Node);
               For J := 0 To Enm.Variants.Count - 1 Do
                 Begin
                   VarN := TASTEnumVariant(Enm.Variants[J]);
                   For K := 0 To VarN.Fields.Count - 1 Do
                     CollectTypedMonadsFromType(TASTRecordField(VarN.Fields[K]).
                     TypeName, OptTags, OptInners, ResTags, ResVals, ResErrs);
                 End;
             End
      Else If Node is TASTArrayDecl Then
             CollectTypedMonadsFromType(TASTArrayDecl(Node).ElemType, OptTags,
             OptInners, ResTags, ResVals, ResErrs)
      Else If Node is TASTMapDecl Then
             Begin
               CollectTypedMonadsFromType(TASTMapDecl(Node).KeyType, OptTags,
               OptInners, ResTags, ResVals, ResErrs);
               CollectTypedMonadsFromType(TASTMapDecl(Node).ValType, OptTags,
               OptInners, ResTags, ResVals, ResErrs);
             End
      Else If Node is TASTTypeAliasDecl Then
             CollectTypedMonadsFromType(TASTTypeAliasDecl(Node).TargetType,
             OptTags, OptInners, ResTags, ResVals, ResErrs);
    End;

  For I := 0 To AModule.ModuleVars.Count - 1 Do
    Begin
      CollectTypedMonadsFromType(TASTVarDecl(AModule.ModuleVars[I]).TypeName,
      OptTags, OptInners, ResTags, ResVals, ResErrs);
      CollectTypedMonadsFromExpr(TASTVarDecl(AModule.ModuleVars[I]).InitialExpr,
      OptTags, OptInners, ResTags, ResVals, ResErrs);
    End;

  OldFunc := FCurrentFunc;
  OldProg := FProgramBlock;
  Try
    For I := 0 To AModule.Functions.Count - 1 Do
      Begin
        Func := TASTFunction(AModule.Functions[I]);
        If (Func.GenericParams.Count > 0) Or (Func.GenericParam <> '') Then
          Continue;
        FCurrentFunc := Func;
        FProgramBlock := Nil;
        If Not Func.IsProcedure Then
          CollectTypedMonadsFromType(Func.ReturnType, OptTags, OptInners,
                                     ResTags, ResVals, ResErrs);
        If Func.IsAsync Then
          CollectTypedMonadsFromType('Task<' + Func.ReturnType + '>', OptTags,
                                     OptInners, ResTags, ResVals, ResErrs);
        For J := 0 To Func.Params.Count - 1 Do
          CollectTypedMonadsFromType(TASTParam(Func.Params[J]).TypeName, OptTags
          , OptInners, ResTags, ResVals, ResErrs);
        For J := 0 To Func.LocalVars.Count - 1 Do
          Begin
            CollectTypedMonadsFromType(TASTVarDecl(Func.LocalVars[J]).TypeName,
            OptTags, OptInners, ResTags, ResVals, ResErrs);
            CollectTypedMonadsFromExpr(TASTVarDecl(Func.LocalVars[J]).
            InitialExpr, OptTags, OptInners, ResTags, ResVals, ResErrs);
          End;
        CollectTypedMonadsFromStmts(Func.Body, OptTags, OptInners, ResTags,
                                    ResVals, ResErrs);
      End;

    CollectTypedMonadsFromStmts(AModule.InitBody, OptTags, OptInners, ResTags,
                                ResVals, ResErrs);
    CollectTypedMonadsFromStmts(AModule.FiniBody, OptTags, OptInners, ResTags,
                                ResVals, ResErrs);

    If Assigned(AModule.ProgramBlock) Then
      Begin
        FCurrentFunc := Nil;
        FProgramBlock := AModule.ProgramBlock;
        For J := 0 To AModule.ProgramBlock.LocalVars.Count - 1 Do
          Begin
            CollectTypedMonadsFromType(TASTVarDecl(AModule.ProgramBlock.
                                       LocalVars[J]).TypeName, OptTags,
            OptInners, ResTags, ResVals, ResErrs);
            CollectTypedMonadsFromExpr(TASTVarDecl(AModule.ProgramBlock.
                                       LocalVars[J]).InitialExpr, OptTags,
            OptInners, ResTags, ResVals, ResErrs);
          End;
        CollectTypedMonadsFromStmts(AModule.ProgramBlock.Body, OptTags,
                                    OptInners, ResTags, ResVals, ResErrs);
      End;
  Finally
    FCurrentFunc := OldFunc;
    FProgramBlock := OldProg;
End;
End;

Procedure TDelSafeEmitterPascal.EmitTypedOptionDecl(Const Tag, InnerT: String);
Begin
  Emit(Format('TDelSafeOpt_%s = record', [Tag]));
  IncIndent;
  Emit('is_some: Boolean;');
  Emit('is_none: Boolean;');
  Emit(Format('value: %s;', [EmitTypeRef(InnerT)]));
  DecIndent;
  Emit('end;');
  Emit('');
End;

Procedure TDelSafeEmitterPascal.EmitTypedResultDecl(Const Tag, ValT, ErrT: String
);
Begin
  Emit(Format('TDelSafeRes_%s = record', [Tag]));
  IncIndent;
  Emit('is_ok: Boolean;');
  Emit('is_err: Boolean;');
  Emit(Format('value: %s;', [EmitTypeRef(ValT)]));
  Emit(Format('error: %s;', [EmitTypeRef(ErrT)]));
  DecIndent;
  Emit('end;');
  Emit('');
End;

Procedure TDelSafeEmitterPascal.EmitTypedMonadHelpers(OptTags, OptInners, ResTags
                                                     , ResVals, ResErrs:
                                                     TStrings; DeclOnly: Boolean
);

Var 
  I: Integer;
  T, InnerPas, ValPas, ErrPas: string;
Begin
  For I := 0 To OptTags.Count - 1 Do
    Begin
      T := OptTags[I];
      InnerPas := EmitTypeRef(OptInners[I]);
      Emit(Format('function DelSafeSome_%s(const V: %s): TDelSafeOpt_%s;', [T,
           InnerPas, T]));
      If Not DeclOnly Then
        Begin
          Emit('begin');
          Emit(Format('  Result := Default(TDelSafeOpt_%s);', [T]));
          Emit('  Result.is_some := True;');
          Emit('  Result.is_none := False;');
          Emit('  Result.value := V;');
          Emit('end;');
          Emit('');
        End;
      Emit(Format('function DelSafeNone_%s(): TDelSafeOpt_%s;', [T, T]));
      If Not DeclOnly Then
        Begin
          Emit('begin');
          Emit(Format('  Result := Default(TDelSafeOpt_%s);', [T]));
          Emit('  Result.is_some := False;');
          Emit('  Result.is_none := True;');
          Emit('end;');
          Emit('');
        End;
    End;

  For I := 0 To ResTags.Count - 1 Do
    Begin
      T := ResTags[I];
      ValPas := EmitTypeRef(ResVals[I]);
      ErrPas := EmitTypeRef(ResErrs[I]);
      Emit(Format('function DelSafeOk_%s(const V: %s): TDelSafeRes_%s;', [T,
           ValPas, T]));
      If Not DeclOnly Then
        Begin
          Emit('begin');
          Emit(Format('  Result := Default(TDelSafeRes_%s);', [T]));
          Emit('  Result.is_ok := True;');
          Emit('  Result.is_err := False;');
          Emit('  Result.value := V;');
          Emit('end;');
          Emit('');
        End;
      Emit(Format('function DelSafeErr_%s(const E: %s): TDelSafeRes_%s;', [T,
           ErrPas, T]));
      If Not DeclOnly Then
        Begin
          Emit('begin');
          Emit(Format('  Result := Default(TDelSafeRes_%s);', [T]));
          Emit('  Result.is_ok := False;');
          Emit('  Result.is_err := True;');
          Emit('  Result.error := E;');
          Emit('end;');
          Emit('');
        End;
    End;
End;

Procedure TDelSafeEmitterPascal.EmitPayloadEnumConstructors(Enm: TASTEnumDecl;
                                                           DeclOnly: Boolean);

Var 
  I, J: Integer;
  V: TASTEnumVariant;
  F: TASTRecordField;
  ParamsStr, FnName: string;
Begin
  If Not Enm.HasPayload Then Exit;
  For I := 0 To Enm.Variants.Count - 1 Do
    Begin
      V := TASTEnumVariant(Enm.Variants[I]);
      FnName := Enm.Name + '_' + V.Name;
      ParamsStr := '';
      For J := 0 To V.Fields.Count - 1 Do
        Begin
          F := TASTRecordField(V.Fields[J]);
          If J > 0 Then ParamsStr := ParamsStr + '; ';
          ParamsStr := ParamsStr + Format('const A_%s: %s', [F.Name, EmitTypeRef
                       (F.TypeName)]);
        End;
      Emit(Format('function %s(%s): T%s;', [FnName, ParamsStr, Enm.Name]));
      If Not DeclOnly Then
        Begin
          Emit('begin');
          IncIndent;
          Emit(Format('Result := Default(T%s);', [Enm.Name]));
          Emit(Format('Result.tag := %s_Tag_%s;', [Enm.Name, V.Name]));
          For J := 0 To V.Fields.Count - 1 Do
            Begin
              F := TASTRecordField(V.Fields[J]);
              Emit(Format('Result._v_%s_%s := A_%s;', [V.Name, F.Name, F.Name]))
              ;
            End;
          DecIndent;
          Emit('end;');
          Emit('');
        End;
    End;
End;

Function TDelSafeEmitterPascal.IsTypeIdentifier(Const AName: String): Boolean;

Var 
  I: Integer;
Begin
  If Assigned(FCurrentFunc) Then
    Begin
      For I := 0 To FCurrentFunc.LocalVars.Count - 1 Do
        If SameText(TASTVarDecl(FCurrentFunc.LocalVars[I]).Name, AName) Then
          Exit(False);
      For I := 0 To FCurrentFunc.Params.Count - 1 Do
        If SameText(TASTParam(FCurrentFunc.Params[I]).Name, AName) Then Exit(

                                                                           False
          );
      If FindInlineVarType(FCurrentFunc.Body, AName) <> '' Then Exit(False);
    End;
  If Assigned(FProgramBlock) Then
    Begin
      For I := 0 To FProgramBlock.LocalVars.Count - 1 Do
        If SameText(TASTVarDecl(FProgramBlock.LocalVars[I]).Name, AName) Then
          Exit(False);
      If FindInlineVarType(FProgramBlock.Body, AName) <> '' Then Exit(False);
    End;
  If (AName = 'Int8') Or (AName = 'Int16') Or (AName = 'Int32') Or (AName =
     'Int64') Or
     (AName = 'UInt8') Or (AName = 'UInt16') Or (AName = 'UInt32') Or (AName =
     'UInt64') Or
     (AName = 'USize') Or (AName = 'ISize') Or
     (AName = 'CChar') Or (AName = 'CShort') Or (AName = 'CInt') Or (AName =
     'CUInt') Or (AName = 'CLong') Or (AName = 'CULong') Or
     (AName = 'Float32') Or (AName = 'Float64') Or (AName = 'Bool') Or (AName =
     'Char') Or
     (AName = 'String') Or (AName = 'CStr') Or (AName = 'Pointer') Or
     (Pos('^', Trim(AName)) = 1) Or
     (Pos('array[', LowerCase(Trim(AName))) = 1) Or
     (Pos('Span<', Trim(AName)) = 1) Or
     (Pos('ReadOnlySpan<', Trim(AName)) = 1) Or
     (Pos('Option<', Trim(AName)) = 1) Or
     (Pos('Result<', Trim(AName)) = 1) Then
    Exit(True);
  If Assigned(FModule) Then
    Begin
      For I := 0 To FModule.Types.Count - 1 Do
        Begin
          If ((FModule.Types[I] is TASTRecordDecl) And SameText(TASTRecordDecl(
             FModule.Types[I]).Name, AName)) Or
             ((FModule.Types[I] is TASTEnumDecl) And SameText(TASTEnumDecl(
             FModule.Types[I]).Name, AName)) Or
             ((FModule.Types[I] is TASTArrayDecl) And SameText(TASTArrayDecl(
             FModule.Types[I]).Name, AName)) Or
             ((FModule.Types[I] is TASTSetDecl) And SameText(TASTSetDecl(FModule
             .Types[I]).Name, AName)) Or
             ((FModule.Types[I] is TASTSubrangeDecl) And SameText(
             TASTSubrangeDecl(FModule.Types[I]).Name, AName)) Or
             ((FModule.Types[I] is TASTMapDecl) And SameText(TASTMapDecl(FModule
             .Types[I]).Name, AName)) Or
             ((FModule.Types[I] is TASTTypeAliasDecl) And SameText(
             TASTTypeAliasDecl(FModule.Types[I]).Name, AName)) Then
            Exit(True);
        End;
    End;
  Result := False;
End;

Function TDelSafeEmitterPascal.IsDefaultCallExpr(Expr: TASTExpr): Boolean;
Begin
  Result := (Expr is TASTCallExpr) And SameText(TASTCallExpr(Expr).Callee, 'Default');
End;

Function TDelSafeEmitterPascal.EmitSizeOfTypeExpr(Const ATypeStr: String): string;
Var
  T, DimsPart, ElemPart, DimExpr, Tok: string;
  P1, P2, I: Integer;
  Parts: TStringList;
Begin
  T := Trim(ATypeStr);
  If Pos('^', T) = 1 Then
    Exit('Int32(SizeOf(Pointer))');
  If Pos('array[', LowerCase(T)) = 1 Then
    Begin
      P1 := Pos('[', T);
      P2 := Pos('] of ', LowerCase(T));
      If (P1 > 0) And (P2 > P1) Then
        Begin
          DimsPart := Trim(Copy(T, P1 + 1, P2 - P1 - 1));
          ElemPart := Trim(Copy(T, P2 + 5, Length(T)));
          Parts := TStringList.Create;
          Try
            Parts.StrictDelimiter := True;
            Parts.Delimiter := ',';
            Parts.DelimitedText := DimsPart;
            DimExpr := '';
            For I := 0 To Parts.Count - 1 Do
              Begin
                Tok := Trim(Parts[I]);
                If Tok = '' Then Continue;
                If DimExpr = '' Then
                  DimExpr := Tok
                Else
                  DimExpr := DimExpr + ' * ' + Tok;
              End;
          Finally
            Parts.Free;
          End;
          If DimExpr <> '' Then
            Exit(Format('Int32((%s) * %s)', [DimExpr, EmitSizeOfTypeExpr(ElemPart)]));
        End;
    End;
  Result := 'Int32(SizeOf(' + EmitTypeRef(T) + '))';
End;

Function TDelSafeEmitterPascal.EmitMonadFieldExtract(Const ExprStr, FieldType,
                                                    NumField, StrField: String):

                                                                          string
;

Var 
  R: string;
Begin
  R := ResolveAliasType(FieldType);
  If R = 'String' Then
    Result := ExprStr + '.' + StrField
  Else If R = 'Bool' Then
         Result := Format('(%s.%s <> 0)', [ExprStr, NumField])
  Else If R = 'Char' Then
         Result := Format('Chr(Round(%s.%s))', [ExprStr, NumField])
  Else If IsIntegerType(R) Or IsEnumName(R) Then
         Result := Format('%s(Round(%s.%s))', [EmitTypeRef(FieldType), ExprStr,
                   NumField])
  Else
    Result := ExprStr + '.' + NumField;
End;

Procedure TDelSafeEmitterPascal.EmitArrayLiteralAssign(Const TargetStr,
                                                      TargetType: String; SetLit
                                                      : TASTSetLiteralExpr);

Var 
  I: Integer;
Begin
  If IsDynamicArrayType(TargetType) Then
    Emit(Format('SetLength(%s, %d);', [TargetStr, SetLit.Elements.Count]));
  For I := 0 To SetLit.Elements.Count - 1 Do
    Emit(Format('%s[%d] := %s;', [TargetStr, I, EmitExpr(TASTExpr(SetLit.
         Elements[I]))]));
End;

Procedure TDelSafeEmitterPascal.EmitMapLiteralAssign(Const TargetStr, TargetType:
                                                    String; MapLit:
                                                    TASTMapLiteralExpr);

Var 
  I: Integer;
  K, V, Tag: string;
Begin
  If IsMapType(TargetType, K, V) Then
    Begin
      Tag := MapTag(K, V);
      Emit(Format('%s.count := 0; SetLength(%s.entries, 0);', [TargetStr,
           TargetStr]));
      For I := 0 To MapLit.Keys.Count - 1 Do
        Emit(Format('DelSafeMapSet_%s(%s, %s, %s);',
             [Tag, TargetStr, EmitExpr(TASTExpr(MapLit.Keys[I])), EmitExpr(

                                                                        TASTExpr
                                                                           (

                                                                          MapLit
                                                                           .

                                                                          Values
                                                                           [I]))
        ]));
    End;
End;

Function TDelSafeEmitterPascal.IsMapType(Const AType: String; out KeyType,
                                        ValType: String): Boolean;

Var 
  PClose, I: Integer;
  MapD: TASTMapDecl;
  T: string;
Begin
  KeyType := '';
  ValType := '';
  T := ResolveAliasType(AType);
  If Pos('map[', T) = 1 Then
    Begin
      PClose := Pos(']', T);
      If PClose > 4 Then
        Begin
          KeyType := Trim(Copy(T, 5, PClose - 5));
          ValType := Trim(Copy(T, PClose + 1, Length(T)));
          Exit(True);
        End;
    End;
  If Assigned(FModule) Then
    Begin
      For I := 0 To FModule.Types.Count - 1 Do
        If (FModule.Types[I] is TASTMapDecl) And SameText(TASTMapDecl(FModule.
           Types[I]).Name, T) Then
          Begin
            MapD := TASTMapDecl(FModule.Types[I]);
            KeyType := MapD.KeyType;
            ValType := MapD.ValType;
            Exit(True);
          End;
    End;
  Result := False;
End;

Function SanitizeTagPart(Const S: String): string;

Var 
  I: Integer;
Begin
  Result := '';
  For I := 1 To Length(S) Do
    If S[I] In ['a'..'z', 'A'..'Z', '0'..'9', '_'] Then
      Result := Result + S[I]
    Else If (S[I] = '^') Then
           Result := Result + 'Ptr_'
    Else
      Result := Result + '_';
End;

Function TDelSafeEmitterPascal.MapTag(Const K, V: String): string;
Begin
  Result := SanitizeTagPart(K) + '_' + SanitizeTagPart(V);
End;

Function TDelSafeEmitterPascal.NormalizeIntLit(Const Val: String): string;

Var 
  Prefix, Rest: string;
Begin
  Prefix := '';
  Rest := Val;
  If (Length(Rest) > 1) And (Rest[1] = '-') Then
    Begin
      Prefix := '-';
      Rest := Copy(Rest, 2, Length(Rest));
    End;
  If (Copy(Rest, 1, 2) = '0x') Or (Copy(Rest, 1, 2) = '0X') Then
    Result := Prefix + '$' + Copy(Rest, 3, Length(Rest))
  Else If (Copy(Rest, 1, 2) = '0b') Or (Copy(Rest, 1, 2) = '0B') Then
         Result := Prefix + '%' + Copy(Rest, 3, Length(Rest))
  Else
    Result := Val;
End;

Function TDelSafeEmitterPascal.IsBuiltinMapSideType(Const AType: String): Boolean
;
Begin
  Result := (AType = 'Int8') Or (AType = 'Int16') Or (AType = 'Int32') Or (AType
            = 'Int64') Or
            (AType = 'UInt8') Or (AType = 'UInt16') Or (AType = 'UInt32') Or (
            AType = 'UInt64') Or
            (AType = 'Float32') Or (AType = 'Float64') Or (AType = 'Bool') Or (
            AType = 'Char') Or
            (AType = 'String') Or (AType = 'Pointer');
End;

Function TDelSafeEmitterPascal.GetCollectionElemType(Expr: TASTExpr): string;

Var 
  ColType: string;
  P1, I: Integer;
Begin
  Result := '';
  ColType := GetExprTypeName(Expr);
  If ColType = 'String' Then
    Exit('Char')
  Else If IsSpanType(ColType, Result) Then
         Exit
  Else If Pos('array of ', ColType) = 1 Then
         Exit(Trim(Copy(ColType, 10, Length(ColType))))
  Else If Pos('] of ', ColType) > 0 Then
         Begin
           P1 := Pos('] of ', ColType);
           Exit(Trim(Copy(ColType, P1 + 5, Length(ColType))));
         End
  Else If Assigned(FModule) Then
         Begin
           For I := 0 To FModule.Types.Count - 1 Do
             If (FModule.Types[I] is TASTArrayDecl) And SameText(TASTArrayDecl(
                FModule.Types[I]).Name, ColType) Then
               Exit(TASTArrayDecl(FModule.Types[I]).ElemType);
         End;
End;

Function TDelSafeEmitterPascal.FindInlineVarType(Stmts: TASTNodeList; Const AName
                                                : String): string;

Var 
  I, K: Integer;
  S: TASTStmt;
  VD: TASTVarDecl;
  MatchNode: TASTMatchStmt;
  CaseNode: TASTMatchCase;
Begin
  Result := '';
  If Not Assigned(Stmts) Then Exit;
  For I := 0 To Stmts.Count - 1 Do
    Begin
      S := TASTStmt(Stmts[I]);
      If S is TASTVarDeclStmt Then
        Begin
          For K := 0 To TASTVarDeclStmt(S).Decls.Count - 1 Do
            Begin
              VD := TASTVarDecl(TASTVarDeclStmt(S).Decls[K]);
              If SameText(VD.Name, AName) Then
                Exit(VD.TypeName);
            End;
        End
      Else If S is TASTIfStmt Then
             Begin
               Result := FindInlineVarType(TASTIfStmt(S).ThenBranch, AName);
               If Result <> '' Then Exit;
               Result := FindInlineVarType(TASTIfStmt(S).ElseBranch, AName);
               If Result <> '' Then Exit;
             End
      Else If S is TASTWhileStmt Then
             Begin
               Result := FindInlineVarType(TASTWhileStmt(S).Body, AName);
               If Result <> '' Then Exit;
             End
      Else If S is TASTForStmt Then
             Begin
               Result := FindInlineVarType(TASTForStmt(S).Body, AName);
               If Result <> '' Then Exit;
             End
      Else If S is TASTRepeatStmt Then
             Begin
               Result := FindInlineVarType(TASTRepeatStmt(S).Body, AName);
               If Result <> '' Then Exit;
             End
      Else If S is TASTUnsafeStmt Then
             Begin
               Result := FindInlineVarType(TASTUnsafeStmt(S).Body, AName);
               If Result <> '' Then Exit;
             End
      Else If S is TASTTryStmt Then
             Begin
               Result := FindInlineVarType(TASTTryStmt(S).TryBody, AName);
               If Result <> '' Then Exit;
               Result := FindInlineVarType(TASTTryStmt(S).ExceptBody, AName);
               If Result <> '' Then Exit;
             End
      Else If S is TASTMatchStmt Then
             Begin
               MatchNode := TASTMatchStmt(S);
               For K := 0 To MatchNode.Cases.Count - 1 Do
                 Begin
                   CaseNode := TASTMatchCase(MatchNode.Cases[K]);
                   Result := FindInlineVarType(CaseNode.Body, AName);
                   If Result <> '' Then Exit;
                 End;
             End;
    End;
End;

Procedure TDelSafeEmitterPascal.CollectAutoVarsFromExpr(Expr: TASTExpr; VarNames,
                                                       VarTypes: TStrings; Const
                                                       SkipNames: TStrings);

Var 
  I, K, BIdx: Integer;
  CaseNode: TASTMatchCase;
  MT, DeclType, KeyT, ValT, BName, TVar, BType: string;

Procedure AddAutoVarLocal(Const AName, AType: String);

Var 
  J: Integer;
Begin
  For J := 0 To SkipNames.Count - 1 Do
    If SameText(SkipNames[J], AName) Then Exit;
  For J := 0 To VarNames.Count - 1 Do
    If SameText(VarNames[J], AName) Then Exit;
  VarNames.Add(AName);
  VarTypes.Add(AType);
End;
Begin
  If Not Assigned(Expr) Then Exit;
  If Expr is TASTMemberAccessExpr Then
    CollectAutoVarsFromExpr(TASTMemberAccessExpr(Expr).Target, VarNames,
    VarTypes, SkipNames)
  Else If Expr is TASTBinaryExpr Then
         Begin
           CollectAutoVarsFromExpr(TASTBinaryExpr(Expr).Left, VarNames, VarTypes
           , SkipNames);
           CollectAutoVarsFromExpr(TASTBinaryExpr(Expr).Right, VarNames,
           VarTypes, SkipNames);
         End
  Else If Expr is TASTUnaryExpr Then
         Begin
           If TASTUnaryExpr(Expr).Op = '?' Then
             Begin
               MT := EmitTypeRef(ResolveAliasType(GetExprTypeName(TASTUnaryExpr(
                     Expr).Expr)));
               If MT = '' Then MT := 'TResultDoubleError';
               AddAutoVarLocal(Format('_delsafe_try_%d_%d', [Expr.Line, Expr.Col]
               ), MT);
             End;
           CollectAutoVarsFromExpr(TASTUnaryExpr(Expr).Expr, VarNames, VarTypes,
           SkipNames);
         End
  Else If Expr is TASTCastExpr Then
         CollectAutoVarsFromExpr(TASTCastExpr(Expr).Expr, VarNames, VarTypes,
         SkipNames)
  Else If Expr is TASTAwaitExpr Then
         CollectAutoVarsFromExpr(TASTAwaitExpr(Expr).Expr, VarNames, VarTypes,
         SkipNames)
  Else If Expr is TASTSpawnExpr Then
         CollectAutoVarsFromExpr(TASTSpawnExpr(Expr).CallExpr, VarNames,
         VarTypes, SkipNames)
  Else If Expr is TASTCallExpr Then
         Begin
           If Assigned(TASTCallExpr(Expr).CalleeExpr) Then
             CollectAutoVarsFromExpr(TASTCallExpr(Expr).CalleeExpr, VarNames,
             VarTypes, SkipNames);
           For I := 0 To TASTCallExpr(Expr).Args.Count - 1 Do
             CollectAutoVarsFromExpr(TASTCallArg(TASTCallExpr(Expr).Args[I]).
             Expr, VarNames, VarTypes, SkipNames);
         End
  Else If Expr is TASTTupleLiteralExpr Then
         Begin
           For I := 0 To TASTTupleLiteralExpr(Expr).Elements.Count - 1 Do
             CollectAutoVarsFromExpr(TASTExpr(TASTTupleLiteralExpr(Expr).
             Elements[I]), VarNames, VarTypes, SkipNames);
         End
  Else If Expr is TASTIndexExpr Then
         Begin
           CollectAutoVarsFromExpr(TASTIndexExpr(Expr).Target, VarNames,
           VarTypes, SkipNames);
           For I := 0 To TASTIndexExpr(Expr).Indices.Count - 1 Do
             CollectAutoVarsFromExpr(TASTExpr(TASTIndexExpr(Expr).Indices[I]),
             VarNames, VarTypes, SkipNames);
         End
  Else If Expr is TASTSetLiteralExpr Then
         Begin
           For I := 0 To TASTSetLiteralExpr(Expr).Elements.Count - 1 Do
             CollectAutoVarsFromExpr(TASTExpr(TASTSetLiteralExpr(Expr).Elements[
             I]), VarNames, VarTypes, SkipNames);
         End
  Else If Expr is TASTMapLiteralExpr Then
         Begin
           MT := GetExprTypeName(Expr);
           If IsMapType(MT, KeyT, ValT) Then
             AddAutoVarLocal(Format('_delsafe_mlit_%d_%d', [Expr.Line, Expr.Col])
             , EmitTypeRef(MT));
           For I := 0 To TASTMapLiteralExpr(Expr).Keys.Count - 1 Do
             Begin
               CollectAutoVarsFromExpr(TASTExpr(TASTMapLiteralExpr(Expr).Keys[I]
               ), VarNames, VarTypes, SkipNames);
               CollectAutoVarsFromExpr(TASTExpr(TASTMapLiteralExpr(Expr).Values[
               I]), VarNames, VarTypes, SkipNames);
             End;
         End
  Else If Expr is TASTIfExpr Then
         Begin
           CollectAutoVarsFromExpr(TASTIfExpr(Expr).Condition, VarNames,
           VarTypes, SkipNames);
           CollectAutoVarsFromExpr(TASTIfExpr(Expr).ThenExpr, VarNames, VarTypes
           , SkipNames);
           CollectAutoVarsFromExpr(TASTIfExpr(Expr).ElseExpr, VarNames, VarTypes
           , SkipNames);
         End
  Else If Expr is TASTMatchExpr Then
         Begin
           DeclType := EmitTypeRef(ResolveAliasType(GetExprTypeName(Expr)));
           If DeclType = '' Then DeclType := 'Int32';
           AddAutoVarLocal(Format('_delsafe_mexpr_%d_%d', [Expr.Line, Expr.Col]),
           DeclType);
           CollectAutoVarsFromExpr(TASTMatchExpr(Expr).Expr, VarNames, VarTypes,
           SkipNames);
           MT := ResolveAliasType(GetExprTypeName(TASTMatchExpr(Expr).Expr));
           DeclType := EmitTypeRef(MT);
           If DeclType = '' Then DeclType := 'Int32';
           AddAutoVarLocal(Format('_delsafe_mval_%d_%d', [Expr.Line, Expr.Col]),
           DeclType);
           For K := 0 To TASTMatchExpr(Expr).Cases.Count - 1 Do
             Begin
               CaseNode := TASTMatchCase(TASTMatchExpr(Expr).Cases[K]);
               I := GetMatchArmBindingCount(CaseNode);
               For BIdx := 0 To I - 1 Do
                 Begin
                   GetMatchArmBindingInfo(CaseNode, BIdx, MT, BName, TVar, BType
                   );
                   If (BName <> '') And (BName <> '_') Then
                     Begin
                       DeclType := EmitTypeRef(BType);
                       If DeclType = '' Then DeclType := 'Int32';
                       AddAutoVarLocal(TVar, DeclType);
                     End;
                 End;
               PushMatchBindings(CaseNode, MT);
               Try
                 CollectAutoVarsFromExpr(CaseNode.Guard, VarNames, VarTypes,
                                         SkipNames);
                 CollectAutoVarsFromExpr(CaseNode.ValueExpr, VarNames, VarTypes,
                                         SkipNames);
               Finally
                 For BIdx := 0 To I - 1 Do
                   Begin
                     GetMatchArmBindingInfo(CaseNode, BIdx, MT, BName, TVar,
                                            BType);
                     If (BName <> '') And (BName <> '_') Then PopMatchBindings(1
                       );
                   End;
             End;
         End;
End;
End;

Procedure TDelSafeEmitterPascal.CollectAutoVarsFromStmts(Stmts: TASTNodeList;
                                                        VarNames, VarTypes:
                                                        TStrings; Const
                                                        SkipNames: TStrings);

Var 
  I, K, BIdx, BCount: Integer;
  S: TASTStmt;
  ForStmt: TASTForStmt;
  MatchNode: TASTMatchStmt;
  CaseNode: TASTMatchCase;
  VD: TASTVarDecl;
  ElemT, MT, DeclType, KeyT, ValT, BName, TVar, BType: string;

Procedure AddAutoVar(Const AName, AType: String);

Var 
  J: Integer;
Begin
  For J := 0 To SkipNames.Count - 1 Do
    If SameText(SkipNames[J], AName) Then Exit;
  For J := 0 To VarNames.Count - 1 Do
    If SameText(VarNames[J], AName) Then Exit;
  VarNames.Add(AName);
  VarTypes.Add(AType);
End;
Begin
  If Not Assigned(Stmts) Then Exit;
  For I := 0 To Stmts.Count - 1 Do
    Begin
      S := TASTStmt(Stmts[I]);
      If S is TASTVarDeclStmt Then
        Begin
          For K := 0 To TASTVarDeclStmt(S).Decls.Count - 1 Do
            Begin
              VD := TASTVarDecl(TASTVarDeclStmt(S).Decls[K]);
              AddAutoVar(VD.Name, EmitTypeRef(VD.TypeName));
              If Assigned(VD.InitialExpr) And Not (VD.InitialExpr is
                 TASTMapLiteralExpr) Then
                CollectAutoVarsFromExpr(VD.InitialExpr, VarNames, VarTypes,
                                        SkipNames);
            End;
        End
      Else If S is TASTAssignStmt Then
             Begin
               CollectAutoVarsFromExpr(TASTAssignStmt(S).Target, VarNames,
               VarTypes, SkipNames);
               If Not (TASTAssignStmt(S).Expr is TASTMapLiteralExpr) Then
                 CollectAutoVarsFromExpr(TASTAssignStmt(S).Expr, VarNames,
                 VarTypes, SkipNames);
             End
      Else If S is TASTCallStmt Then
             CollectAutoVarsFromExpr(TASTCallStmt(S).CallExpr, VarNames,
             VarTypes, SkipNames)
      Else If S is TASTExprStmt Then
             CollectAutoVarsFromExpr(TASTExprStmt(S).Expr, VarNames, VarTypes,
             SkipNames)
      Else If S is TASTReturnStmt Then
             CollectAutoVarsFromExpr(TASTReturnStmt(S).Expr, VarNames, VarTypes,
             SkipNames)
      Else If S is TASTDeferStmt Then
             Begin
               If Assigned(TASTDeferStmt(S).Stmt) Then
                 Begin
                   If TASTDeferStmt(S).Stmt is TASTCallStmt Then
                     CollectAutoVarsFromExpr(TASTCallStmt(TASTDeferStmt(S).Stmt)
                     .CallExpr, VarNames, VarTypes, SkipNames)
                   Else If TASTDeferStmt(S).Stmt is TASTAssignStmt Then
                          CollectAutoVarsFromExpr(TASTAssignStmt(TASTDeferStmt(S
                          ).Stmt).Expr, VarNames, VarTypes, SkipNames);
                 End;
             End
      Else If S is TASTForStmt Then
             Begin
               ForStmt := TASTForStmt(S);
               If Assigned(ForStmt.CollectionExpr) Then
                 Begin
                   CollectAutoVarsFromExpr(ForStmt.CollectionExpr, VarNames,
                                           VarTypes, SkipNames);
                   MT := GetExprTypeName(ForStmt.CollectionExpr);
                   If IsMapType(MT, KeyT, ValT) Then
                     Begin
                       AddAutoVar(ForStmt.VarName, EmitTypeRef(KeyT));
                       If ForStmt.ValVarName <> '' Then
                         AddAutoVar(ForStmt.ValVarName, EmitTypeRef(ValT));
                       AddAutoVar(Format('_delsafe_mi_%d_%d', [ForStmt.Line,
                                  ForStmt.Col]), 'Int32');
                     End
                   Else If IsSpanType(ResolveAliasType(MT), ElemT) Then
                     Begin
                       AddAutoVar(ForStmt.VarName, EmitTypeRef(ElemT));
                       AddAutoVar(Format('_delsafe_sp_%d_%d', [ForStmt.Line, ForStmt.Col]), EmitTypeRef(MT));
                       AddAutoVar(Format('_delsafe_si_%d_%d', [ForStmt.Line, ForStmt.Col]), 'PtrUInt');
                     End
                   Else
                     Begin
                       ElemT := GetCollectionElemType(ForStmt.CollectionExpr);
                       If ElemT <> '' Then
                         AddAutoVar(ForStmt.VarName, EmitTypeRef(ElemT))
                       Else
                         AddAutoVar(ForStmt.VarName, 'LongInt');
                     End;
                 End
               Else
                 Begin
                   CollectAutoVarsFromExpr(ForStmt.StartExpr, VarNames, VarTypes
                                           , SkipNames);
                   CollectAutoVarsFromExpr(ForStmt.EndExpr, VarNames, VarTypes,
                                           SkipNames);
                   AddAutoVar(ForStmt.VarName, 'LongInt');
                 End;
               CollectAutoVarsFromStmts(ForStmt.Body, VarNames, VarTypes,
                                        SkipNames);
             End
      Else If S is TASTIfStmt Then
             Begin
               CollectAutoVarsFromExpr(TASTIfStmt(S).Condition, VarNames,
               VarTypes, SkipNames);
               CollectAutoVarsFromStmts(TASTIfStmt(S).ThenBranch, VarNames,
               VarTypes, SkipNames);
               CollectAutoVarsFromStmts(TASTIfStmt(S).ElseBranch, VarNames,
               VarTypes, SkipNames);
             End
      Else If S is TASTWhileStmt Then
             Begin
               CollectAutoVarsFromExpr(TASTWhileStmt(S).Condition, VarNames,
               VarTypes, SkipNames);
               CollectAutoVarsFromStmts(TASTWhileStmt(S).Body, VarNames,
               VarTypes, SkipNames);
             End
      Else If S is TASTRepeatStmt Then
             Begin
               CollectAutoVarsFromStmts(TASTRepeatStmt(S).Body, VarNames,
               VarTypes, SkipNames);
               CollectAutoVarsFromExpr(TASTRepeatStmt(S).Condition, VarNames,
               VarTypes, SkipNames);
             End
      Else If S is TASTUnsafeStmt Then
             CollectAutoVarsFromStmts(TASTUnsafeStmt(S).Body, VarNames, VarTypes
             , SkipNames)
      Else If S is TASTTryStmt Then
             Begin
               CollectAutoVarsFromStmts(TASTTryStmt(S).TryBody, VarNames,
               VarTypes, SkipNames);
               CollectAutoVarsFromStmts(TASTTryStmt(S).ExceptBody, VarNames,
               VarTypes, SkipNames);
             End
      Else If S is TASTMatchStmt Then
             Begin
               MatchNode := TASTMatchStmt(S);
               CollectAutoVarsFromExpr(MatchNode.Expr, VarNames, VarTypes,
                                       SkipNames);
               MT := ResolveAliasType(GetExprTypeName(MatchNode.Expr));
               DeclType := EmitTypeRef(MT);
               If DeclType = '' Then DeclType := 'Int32';
               AddAutoVar(Format('_delsafe_mval_%d_%d', [MatchNode.Line,
                          MatchNode.Col]), DeclType);
               For K := 0 To MatchNode.Cases.Count - 1 Do
                 Begin
                   CaseNode := TASTMatchCase(MatchNode.Cases[K]);
                   BCount := GetMatchArmBindingCount(CaseNode);
                   For BIdx := 0 To BCount - 1 Do
                     Begin
                       GetMatchArmBindingInfo(CaseNode, BIdx, MT, BName, TVar,
                                              BType);
                       If (BName <> '') And (BName <> '_') Then
                         Begin
                           DeclType := EmitTypeRef(BType);
                           If DeclType = '' Then DeclType := 'Int32';
                           AddAutoVar(TVar, DeclType);
                         End;
                     End;
                   PushMatchBindings(CaseNode, MT);
                   Try
                     CollectAutoVarsFromExpr(CaseNode.Guard, VarNames, VarTypes,
                                             SkipNames);
                     CollectAutoVarsFromStmts(CaseNode.Body, VarNames, VarTypes,
                                              SkipNames);
                   Finally
                     For BIdx := 0 To BCount - 1 Do
                       Begin
                         GetMatchArmBindingInfo(CaseNode, BIdx, MT, BName, TVar,
                                                BType);
                         If (BName <> '') And (BName <> '_') Then
                           PopMatchBindings(1);
                       End;
                 End;
             End;
    End;
End;
End;

Procedure TDelSafeEmitterPascal.CollectMapsFromType(Const AType: String; Tags,
                                                   Keys, Vals: TStrings);

Var 
  K, V, Tag: string;
Begin
  If IsMapType(AType, K, V) Then
    Begin
      Tag := MapTag(K, V);
      If Tags.IndexOf(Tag) = -1 Then
        Begin
          Tags.Add(Tag);
          Keys.Add(K);
          Vals.Add(V);
        End;
    End;
End;

Procedure TDelSafeEmitterPascal.CollectMapsFromExpr(Expr: TASTExpr; Tags, Keys,
                                                   Vals: TStrings);

Var 
  I: Integer;
Begin
  If Not Assigned(Expr) Then Exit;
  If Expr is TASTMapLiteralExpr Then
    Begin
      CollectMapsFromType(GetExprTypeName(Expr), Tags, Keys, Vals);
      For I := 0 To TASTMapLiteralExpr(Expr).Keys.Count - 1 Do
        Begin
          CollectMapsFromExpr(TASTExpr(TASTMapLiteralExpr(Expr).Keys[I]), Tags,
          Keys, Vals);
          CollectMapsFromExpr(TASTExpr(TASTMapLiteralExpr(Expr).Values[I]), Tags
          , Keys, Vals);
        End;
    End
  Else If Expr is TASTBinaryExpr Then
         Begin
           CollectMapsFromExpr(TASTBinaryExpr(Expr).Left, Tags, Keys, Vals);
           CollectMapsFromExpr(TASTBinaryExpr(Expr).Right, Tags, Keys, Vals);
         End
  Else If Expr is TASTUnaryExpr Then
         CollectMapsFromExpr(TASTUnaryExpr(Expr).Expr, Tags, Keys, Vals)
  Else If Expr is TASTCastExpr Then
         CollectMapsFromExpr(TASTCastExpr(Expr).Expr, Tags, Keys, Vals)
  Else If Expr is TASTMemberAccessExpr Then
         CollectMapsFromExpr(TASTMemberAccessExpr(Expr).Target, Tags, Keys, Vals
         )
  Else If Expr is TASTCallExpr Then
         Begin
           For I := 0 To TASTCallExpr(Expr).Args.Count - 1 Do
             CollectMapsFromExpr(TASTCallArg(TASTCallExpr(Expr).Args[I]).Expr,
             Tags, Keys, Vals);
         End
  Else If Expr is TASTIndexExpr Then
         Begin
           CollectMapsFromExpr(TASTIndexExpr(Expr).Target, Tags, Keys, Vals);
           For I := 0 To TASTIndexExpr(Expr).Indices.Count - 1 Do
             CollectMapsFromExpr(TASTExpr(TASTIndexExpr(Expr).Indices[I]), Tags,
             Keys, Vals);
         End
  Else If Expr is TASTIfExpr Then
         Begin
           CollectMapsFromExpr(TASTIfExpr(Expr).Condition, Tags, Keys, Vals);
           CollectMapsFromExpr(TASTIfExpr(Expr).ThenExpr, Tags, Keys, Vals);
           CollectMapsFromExpr(TASTIfExpr(Expr).ElseExpr, Tags, Keys, Vals);
         End
  Else If Expr is TASTMatchExpr Then
         Begin
           CollectMapsFromExpr(TASTMatchExpr(Expr).Expr, Tags, Keys, Vals);
           For I := 0 To TASTMatchExpr(Expr).Cases.Count - 1 Do
             Begin
               CollectMapsFromExpr(TASTMatchCase(TASTMatchExpr(Expr).Cases[I]).
               Guard, Tags, Keys, Vals);
               CollectMapsFromExpr(TASTMatchCase(TASTMatchExpr(Expr).Cases[I]).
               ValueExpr, Tags, Keys, Vals);
             End;
         End;
End;

Procedure TDelSafeEmitterPascal.CollectMapsFromStmts(Stmts: TASTNodeList; Tags,
                                                    Keys, Vals: TStrings);

Var 
  I, K: Integer;
  S: TASTStmt;
Begin
  If Not Assigned(Stmts) Then Exit;
  For I := 0 To Stmts.Count - 1 Do
    Begin
      S := TASTStmt(Stmts[I]);
      If S is TASTVarDeclStmt Then
        Begin
          For K := 0 To TASTVarDeclStmt(S).Decls.Count - 1 Do
            Begin
              CollectMapsFromType(TASTVarDecl(TASTVarDeclStmt(S).Decls[K]).
              TypeName, Tags, Keys, Vals);
              CollectMapsFromExpr(TASTVarDecl(TASTVarDeclStmt(S).Decls[K]).
              InitialExpr, Tags, Keys, Vals);
            End;
        End
      Else If S is TASTAssignStmt Then
             Begin
               CollectMapsFromExpr(TASTAssignStmt(S).Target, Tags, Keys, Vals);
               CollectMapsFromExpr(TASTAssignStmt(S).Expr, Tags, Keys, Vals);
             End
      Else If S is TASTCallStmt Then
             CollectMapsFromExpr(TASTCallStmt(S).CallExpr, Tags, Keys, Vals)
      Else If S is TASTReturnStmt Then
             CollectMapsFromExpr(TASTReturnStmt(S).Expr, Tags, Keys, Vals)
      Else If S is TASTIfStmt Then
             Begin
               CollectMapsFromExpr(TASTIfStmt(S).Condition, Tags, Keys, Vals);
               CollectMapsFromStmts(TASTIfStmt(S).ThenBranch, Tags, Keys, Vals);
               CollectMapsFromStmts(TASTIfStmt(S).ElseBranch, Tags, Keys, Vals);
             End
      Else If S is TASTWhileStmt Then
             Begin
               CollectMapsFromExpr(TASTWhileStmt(S).Condition, Tags, Keys, Vals)
               ;
               CollectMapsFromStmts(TASTWhileStmt(S).Body, Tags, Keys, Vals);
             End
      Else If S is TASTForStmt Then
             Begin
               CollectMapsFromExpr(TASTForStmt(S).CollectionExpr, Tags, Keys,
               Vals);
               CollectMapsFromStmts(TASTForStmt(S).Body, Tags, Keys, Vals);
             End
      Else If S is TASTRepeatStmt Then
             Begin
               CollectMapsFromStmts(TASTRepeatStmt(S).Body, Tags, Keys, Vals);
               CollectMapsFromExpr(TASTRepeatStmt(S).Condition, Tags, Keys, Vals
               );
             End
      Else If S is TASTUnsafeStmt Then
             CollectMapsFromStmts(TASTUnsafeStmt(S).Body, Tags, Keys, Vals)
      Else If S is TASTTryStmt Then
             Begin
               CollectMapsFromStmts(TASTTryStmt(S).TryBody, Tags, Keys, Vals);
               CollectMapsFromStmts(TASTTryStmt(S).ExceptBody, Tags, Keys, Vals)
               ;
             End
      Else If S is TASTMatchStmt Then
             Begin
               CollectMapsFromExpr(TASTMatchStmt(S).Expr, Tags, Keys, Vals);
               For K := 0 To TASTMatchStmt(S).Cases.Count - 1 Do
                 Begin
                   CollectMapsFromExpr(TASTMatchCase(TASTMatchStmt(S).Cases[K]).
                   Guard, Tags, Keys, Vals);
                   CollectMapsFromStmts(TASTMatchCase(TASTMatchStmt(S).Cases[K])
                   .Body, Tags, Keys, Vals);
                 End;
             End;
    End;
End;

Procedure TDelSafeEmitterPascal.CollectMapsFromModule(AModule: TASTModule; Tags,
                                                     Keys, Vals: TStrings);

Var 
  I, J: Integer;
  Rec: TASTRecordDecl;
  Func: TASTFunction;
Begin
  For I := 0 To AModule.Types.Count - 1 Do
    Begin
      If AModule.Types[I] is TASTMapDecl Then
        CollectMapsFromType(TASTMapDecl(AModule.Types[I]).Name, Tags, Keys, Vals
        )
      Else If AModule.Types[I] is TASTRecordDecl Then
             Begin
               Rec := TASTRecordDecl(AModule.Types[I]);
               For J := 0 To Rec.Fields.Count - 1 Do
                 CollectMapsFromType(TASTRecordField(Rec.Fields[J]).TypeName,
                 Tags, Keys, Vals);
             End
      Else If AModule.Types[I] is TASTArrayDecl Then
             CollectMapsFromType(TASTArrayDecl(AModule.Types[I]).ElemType, Tags,
             Keys, Vals);
    End;
  For I := 0 To AModule.Functions.Count - 1 Do
    Begin
      Func := TASTFunction(AModule.Functions[I]);
      If (Func.GenericParams.Count > 0) Or (Func.GenericParam <> '') Then
        Continue;
      FCurrentFunc := Func;
      CollectMapsFromType(Func.ReturnType, Tags, Keys, Vals);
      For J := 0 To Func.Params.Count - 1 Do
        CollectMapsFromType(TASTParam(Func.Params[J]).TypeName, Tags, Keys, Vals
        );
      For J := 0 To Func.LocalVars.Count - 1 Do
        Begin
          CollectMapsFromType(TASTVarDecl(Func.LocalVars[J]).TypeName, Tags,
          Keys, Vals);
          CollectMapsFromExpr(TASTVarDecl(Func.LocalVars[J]).InitialExpr, Tags,
          Keys, Vals);
        End;
      CollectMapsFromStmts(Func.Body, Tags, Keys, Vals);
      FCurrentFunc := Nil;
    End;
  For I := 0 To AModule.ModuleVars.Count - 1 Do
    Begin
      CollectMapsFromType(TASTVarDecl(AModule.ModuleVars[I]).TypeName, Tags,
      Keys, Vals);
      CollectMapsFromExpr(TASTVarDecl(AModule.ModuleVars[I]).InitialExpr, Tags,
      Keys, Vals);
    End;
  CollectMapsFromStmts(AModule.InitBody, Tags, Keys, Vals);
  CollectMapsFromStmts(AModule.FiniBody, Tags, Keys, Vals);
  If Assigned(AModule.ProgramBlock) Then
    Begin
      FProgramBlock := AModule.ProgramBlock;
      For I := 0 To AModule.ProgramBlock.LocalVars.Count - 1 Do
        Begin
          CollectMapsFromType(TASTVarDecl(AModule.ProgramBlock.LocalVars[I]).
          TypeName, Tags, Keys, Vals);
          CollectMapsFromExpr(TASTVarDecl(AModule.ProgramBlock.LocalVars[I]).
          InitialExpr, Tags, Keys, Vals);
        End;
      CollectMapsFromStmts(AModule.ProgramBlock.Body, Tags, Keys, Vals);
      FProgramBlock := Nil;
    End;
End;

Procedure TDelSafeEmitterPascal.EmitMapRuntimeDecls(Tags, Keys, Vals: TStrings;
                                                   BuiltinOnly: Boolean);

Var 
  I: Integer;
  IsBuiltin: Boolean;
Begin
  For I := 0 To Tags.Count - 1 Do
    Begin
      IsBuiltin := IsBuiltinMapSideType(Keys[I]) And IsBuiltinMapSideType(Vals[I
                   ]);
      If IsBuiltin = BuiltinOnly Then
        Begin
          Emit(Format('  TDelSafeMapEntry_%s = record', [Tags[I]]));
          Emit(Format('    key: %s;', [EmitTypeRef(Keys[I])]));
          Emit(Format('    val: %s;', [EmitTypeRef(Vals[I])]));
          Emit('  end;');
          Emit(Format('  TDelSafeMap_%s = record', [Tags[I]]));
          Emit(Format('    entries: array of TDelSafeMapEntry_%s;', [Tags[I]]));
          Emit('    count: Int32;');
          Emit('  end;');
        End;
    End;
End;

Procedure TDelSafeEmitterPascal.EmitMapRuntimeHelpers(Tags, Keys, Vals: TStrings;
                                                     DeclOnly: Boolean);

Var 
  I: Integer;
  Tag, PK, PV, DefStmt: string;
Begin
  For I := 0 To Tags.Count - 1 Do
    Begin
      Tag := Tags[I];
      PK := EmitTypeRef(Keys[I]);
      PV := EmitTypeRef(Vals[I]);

      If DeclOnly Then
        Begin
          Emit(Format(

    'procedure DelSafeMapSet_%s(var m: TDelSafeMap_%s; const k: %s; const v: %s);'
               , [Tag, Tag, PK, PV]));
          Emit(Format(

            'function DelSafeMapGet_%s(const m: TDelSafeMap_%s; const k: %s): %s;'
               , [Tag, Tag, PK, PV]));
          Emit(Format(

  'function DelSafeMapContains_%s(const m: TDelSafeMap_%s; const k: %s): Boolean;'
               , [Tag, Tag, PK]));
          Emit(Format(

              'procedure DelSafeMapRemove_%s(var m: TDelSafeMap_%s; const k: %s);'
               , [Tag, Tag, PK]));
        End
      Else
        Begin
          Emit(Format(

    'procedure DelSafeMapSet_%s(var m: TDelSafeMap_%s; const k: %s; const v: %s);'
               , [Tag, Tag, PK, PV]));
          Emit('var i: Int32;');
          Emit('begin');
          Emit('  for i := 0 to m.count - 1 do');
          Emit(

      '    if m.entries[i].key = k then begin m.entries[i].val := v; Exit; end;'
          );
          Emit('  if m.count >= Length(m.entries) then');
          Emit('  begin');
          Emit('    if Length(m.entries) = 0 then SetLength(m.entries, 8)');
          Emit('    else SetLength(m.entries, Length(m.entries) * 2);');
          Emit('  end;');
          Emit('  m.entries[m.count].key := k;');
          Emit('  m.entries[m.count].val := v;');
          Emit('  Inc(m.count);');
          Emit('end;');
          Emit('');

          If Vals[I] = 'String' Then DefStmt := '  Result := '''';'
          Else If Vals[I] = 'Bool' Then DefStmt := '  Result := False;'
          Else If Vals[I] = 'Char' Then DefStmt := '  Result := #0;'
          Else If (Vals[I] = 'Float32') Or (Vals[I] = 'Float64') Then DefStmt :=

                                                              '  Result := 0.0;'
          Else If IsIntegerType(Vals[I]) Then DefStmt := '  Result := 0;'
          Else If (Pos('^', Vals[I]) = 1) Or (Vals[I] = 'Pointer') Or (Pos(
                  'Box<', Vals[I]) > 0) Then DefStmt := '  Result := nil;'
          Else DefStmt := '  FillChar(Result, SizeOf(Result), 0);';

          Emit(Format(

            'function DelSafeMapGet_%s(const m: TDelSafeMap_%s; const k: %s): %s;'
               , [Tag, Tag, PK, PV]));
          Emit('var i: Int32;');
          Emit('begin');
          Emit('  for i := 0 to m.count - 1 do');
          Emit('    if m.entries[i].key = k then Exit(m.entries[i].val);');
          Emit(DefStmt);
          Emit('end;');
          Emit('');

          Emit(Format(

  'function DelSafeMapContains_%s(const m: TDelSafeMap_%s; const k: %s): Boolean;'
               , [Tag, Tag, PK]));
          Emit('var i: Int32;');
          Emit('begin');
          Emit('  for i := 0 to m.count - 1 do');
          Emit('    if m.entries[i].key = k then Exit(True);');
          Emit('  Result := False;');
          Emit('end;');
          Emit('');

          Emit(Format(

              'procedure DelSafeMapRemove_%s(var m: TDelSafeMap_%s; const k: %s);'
               , [Tag, Tag, PK]));
          Emit('var i: Int32;');
          Emit('begin');
          Emit('  for i := 0 to m.count - 1 do');
          Emit('    if m.entries[i].key = k then');
          Emit('    begin');
          Emit('      Dec(m.count);');
          Emit('      m.entries[i] := m.entries[m.count];');
          Emit('      Exit;');
          Emit('    end;');
          Emit('end;');
          Emit('');
        End;
    End;
End;

Function IsPasPolymorphicStdIntrinsic(Func: TASTFunction): Boolean;
Begin
  Result := Assigned(Func) And
    (SameText(Func.Name, 'Abs') Or SameText(Func.Name, 'Min') Or
     SameText(Func.Name, 'Max') Or SameText(Func.Name, 'Clamp') Or
     SameText(Func.Name, 'AtomicLoad') Or SameText(Func.Name, 'AtomicStore') Or
     SameText(Func.Name, 'AtomicFetchAdd') Or SameText(Func.Name, 'AtomicCompareExchange') Or
     (Func.IsExtern And (Func.ExternLib = '') And
      (SameText(Func.Name, 'sin') Or SameText(Func.Name, 'cos') Or SameText(Func.Name, 'sqrt'))));
End;

Function IsUserOverridingFunc(Func: TASTFunction): Boolean;
Begin
  Result := Assigned(Func) And (Not IsPasPolymorphicStdIntrinsic(Func));
End;

Function TDelSafeEmitterPascal.GetExprTypeName(Expr: TASTExpr): string;

Var 
  Id: TASTIdentifierExpr;
  Acc: TASTMemberAccessExpr;
  Call: TASTCallExpr;
  Bin: TASTBinaryExpr;
  TargetType, CleanTarget, KeyType, ValType, LeftType: string;
  I, J, P1, P2: Integer;
  Rec: TASTRecordDecl;
  V: TASTVarDecl;
  P: TASTParam;
  TargetFn: TASTFunction;
  FnParams: TStringList;
Begin
  Result := '';
  If Not Assigned(Expr) Then Exit;

  If Expr is TASTLiteralExpr Then
    Begin
      Case TASTLiteralExpr(Expr).Kind Of 
        lkInt: Exit('Int32');
        lkFloat: Exit('Float64');
        lkBool: Exit('Bool');
        lkString: Exit('String');
        lkChar: Exit('Char');
      End;
    End;

  If Expr is TASTIdentifierExpr Then
    Begin
      Id := TASTIdentifierExpr(Expr);
      If Id.IsFnValueRef And (Id.ResolvedFnType <> '') Then
        Exit(Id.ResolvedFnType);
      If Id.ResolvedMonadType <> '' Then
        Exit(Id.ResolvedMonadType);
      For I := FMatchBindNames.Count - 1 Downto 0 Do
        If SameText(FMatchBindNames[I], Id.Name) Then
          Exit(FMatchBindTypes[I]);
      If Assigned(FCurrentFunc) And SameText(Id.Name, 'result') Then
        Exit(FCurrentFunc.ReturnType);
      If Assigned(FCurrentFunc) Then
        Begin
          For I := 0 To FCurrentFunc.LocalVars.Count - 1 Do
            Begin
              V := TASTVarDecl(FCurrentFunc.LocalVars[I]);
              If SameText(V.Name, Id.Name) Then Exit(V.TypeName);
            End;
          For I := 0 To FCurrentFunc.Params.Count - 1 Do
            Begin
              P := TASTParam(FCurrentFunc.Params[I]);
              If SameText(P.Name, Id.Name) Then Exit(P.TypeName);
            End;
          LeftType := FindInlineVarType(FCurrentFunc.Body, Id.Name);
          If LeftType <> '' Then Exit(LeftType);
        End;
      If Assigned(FProgramBlock) Then
        Begin
          For I := 0 To FProgramBlock.LocalVars.Count - 1 Do
            Begin
              V := TASTVarDecl(FProgramBlock.LocalVars[I]);
              If SameText(V.Name, Id.Name) Then Exit(V.TypeName);
            End;
          LeftType := FindInlineVarType(FProgramBlock.Body, Id.Name);
          If LeftType <> '' Then Exit(LeftType);
        End;
      If Assigned(FModule) Then
        Begin
          For I := 0 To FModule.ModuleVars.Count - 1 Do
            If SameText(TASTVarDecl(FModule.ModuleVars[I]).Name, Id.Name) Then
              Exit(TASTVarDecl(FModule.ModuleVars[I]).TypeName);
          For I := 0 To FModule.Constants.Count - 1 Do
            If SameText(TASTConstDecl(FModule.Constants[I]).Name, Id.Name) Then
              Begin
                If TASTConstDecl(FModule.Constants[I]).TypeName <> '' Then
                  Exit(TASTConstDecl(FModule.Constants[I]).TypeName)
                Else
                  Exit(GetExprTypeName(TASTConstDecl(FModule.Constants[I]).ValueExpr));
              End;
          For I := 0 To FModule.Types.Count - 1 Do
            If FModule.Types[I] is TASTEnumDecl Then
              For J := 0 To TASTEnumDecl(FModule.Types[I]).Variants.Count - 1 Do
                If SameText(TASTEnumVariant(TASTEnumDecl(FModule.Types[I]).
                   Variants[J]).Name, Id.Name) Then
                  Exit(TASTEnumDecl(FModule.Types[I]).Name);
        End;
    End
  Else If Expr is TASTMemberAccessExpr Then
         Begin
           Acc := TASTMemberAccessExpr(Expr);
           If (Acc.Target is TASTIdentifierExpr) And IsEnumName(
              TASTIdentifierExpr(Acc.Target).Name) Then
             Exit(TASTIdentifierExpr(Acc.Target).Name);
           TargetType := ResolveAliasType(GetExprTypeName(Acc.Target));
           If IsSpanType(TargetType, ValType) Then
             Begin
               If SameText(Acc.Member, 'len') Then Exit('USize');
               If SameText(Acc.Member, 'ptr') Then Exit('^' + ValType);
             End;
           If (Pos('Result', TargetType) = 1) Then
             Begin
               If SameText(Acc.Member, 'is_ok') Or SameText(Acc.Member, 'is_err'
                  ) Then Exit('Bool');
               SplitResultTypes(TargetType, KeyType, ValType);
               If SameText(Acc.Member, 'value') Then Exit(KeyType);
               If SameText(Acc.Member, 'error') Then Exit(ValType);
             End;
           If (Pos('Option<', TargetType) = 1) Then
             Begin
               If SameText(Acc.Member, 'is_some') Or SameText(Acc.Member,
                  'is_none') Then Exit('Bool');
               If SameText(Acc.Member, 'value') Then
                 Begin
                   CleanTarget := SafeUnwrapGeneric(TargetType, 'Option');
                   If Pos('Box<', CleanTarget) = 1 Then
                     CleanTarget := SafeUnwrapGeneric(CleanTarget, 'Box');
                   Exit(CleanTarget);
                 End;
             End;
           If Pos('Box<', TargetType) > 0 Then
             Begin
               CleanTarget := TargetType;
               If Pos('Option<', CleanTarget) = 1 Then
                 CleanTarget := SafeUnwrapGeneric(CleanTarget, 'Option');
               If Pos('Box<', CleanTarget) = 1 Then
                 CleanTarget := SafeUnwrapGeneric(CleanTarget, 'Box');
             End
           Else If Pos('Option<', TargetType) = 1 Then
                  Begin
                    CleanTarget := SafeUnwrapGeneric(TargetType, 'Option');
                    If Pos('Box<', CleanTarget) = 1 Then
                      CleanTarget := SafeUnwrapGeneric(CleanTarget, 'Box');
                  End
           Else
             CleanTarget := TargetType;

           If Assigned(FModule) Then
             Begin
               For I := 0 To FModule.Types.Count - 1 Do
                 Begin
                   If (FModule.Types[I] is TASTRecordDecl) And SameText(
                      TASTRecordDecl(FModule.Types[I]).Name, CleanTarget) Then
                     Begin
                       Rec := TASTRecordDecl(FModule.Types[I]);
                       For J := 0 To Rec.Fields.Count - 1 Do
                         Begin
                           If SameText(TASTRecordField(Rec.Fields[J]).Name, Acc.
                              Member) Then
                             Exit(TASTRecordField(Rec.Fields[J]).TypeName);
                         End;
                     End;
                 End;
             End;
         End
  Else If Expr is TASTBinaryExpr Then
         Begin
           Bin := TASTBinaryExpr(Expr);
           If (Bin.Op = '=') Or (Bin.Op = '<>') Or (Bin.Op = '<') Or (Bin.Op =
              '<=') Or
              (Bin.Op = '>') Or (Bin.Op = '>=') Or SameText(Bin.Op, 'implies')
              Or SameText(Bin.Op, 'in') Then
             Exit('Bool');
           If SameText(Bin.Op, 'and') Or SameText(Bin.Op, 'or') Or
              (Bin.Op = '&') Or (Bin.Op = '|') Then
             Begin
               LeftType := GetExprTypeName(Bin.Left);
               If LeftType = 'Bool' Then Exit('Bool');
               If IsIntegerType(LeftType) Then Exit(LeftType);
               Exit('');
             End;
           If Bin.Op = '+' Then
             Begin
               LeftType := GetExprTypeName(Bin.Left);
               If LeftType = 'String' Then Exit('String');
               CleanTarget := GetExprTypeName(Bin.Right);
               If CleanTarget = 'String' Then Exit('String');
               If LeftType <> '' Then Exit(LeftType);
               Exit(CleanTarget);
             End;
           If SameText(Bin.Op, 'shl') Or SameText(Bin.Op, 'shr') Or SameText(Bin
              .Op, 'xor') Or
              SameText(Bin.Op, 'div') Or SameText(Bin.Op, 'mod') Or
              (Bin.Op = '-') Or (Bin.Op = '*') Or (Bin.Op = '/') Then
             Begin
               LeftType := GetExprTypeName(Bin.Left);
               If LeftType <> '' Then Exit(LeftType);
               Exit(GetExprTypeName(Bin.Right));
             End;
         End
  Else If Expr is TASTIndexExpr Then
         Begin
           If TASTIndexExpr(Expr).Target is TASTSetLiteralExpr Then
             Begin
               If TASTSetLiteralExpr(TASTIndexExpr(Expr).Target).Elements.Count
                  > 0 Then
                 Exit(GetExprTypeName(TASTExpr(TASTSetLiteralExpr(TASTIndexExpr(
                      Expr).Target).Elements[0])));
             End;
           TargetType := ResolveAliasType(GetExprTypeName(TASTIndexExpr(Expr).
                         Target));
           If (TargetType = 'String') Or (TargetType = 'CStr') Then
             Exit('Char')
           Else If IsSpanType(TargetType, ValType) Then
                  Exit(ValType)
           Else If Pos('^', TargetType) = 1 Then
                  Exit(Trim(Copy(TargetType, 2, Length(TargetType))))
           Else If IsMapType(TargetType, KeyType, ValType) Then
                  Exit(ValType)
           Else If Pos('array of ', TargetType) = 1 Then
                  Exit(Trim(Copy(TargetType, 10, Length(TargetType))))
           Else If Pos('] of ', TargetType) > 0 Then
                  Exit(Trim(Copy(TargetType, Pos('] of ', TargetType) + 5,
                  Length(TargetType))))
           Else If Assigned(FModule) Then
                  Begin
                    For I := 0 To FModule.Types.Count - 1 Do
                      If (FModule.Types[I] is TASTArrayDecl) And SameText(
                         TASTArrayDecl(FModule.Types[I]).Name, TargetType) Then
                        Exit(TASTArrayDecl(FModule.Types[I]).ElemType);
                  End;
         End
  Else If Expr is TASTUnaryExpr Then
         Begin
           TargetType := ResolveAliasType(GetExprTypeName(TASTUnaryExpr(Expr).
                         Expr));
           If TASTUnaryExpr(Expr).Op = '?' Then
             Begin
               If Pos('Result', TargetType) = 1 Then
                 Begin
                   SplitResultTypes(TargetType, KeyType, ValType);
                   Exit(KeyType);
                 End
               Else If Pos('Option<', TargetType) = 1 Then
                      Exit(Trim(Copy(TargetType, 8, Length(TargetType) - 8)));
             End
           Else If TASTUnaryExpr(Expr).Op = '@' Then
                  Begin
                    If (TASTUnaryExpr(Expr).Expr is TASTIdentifierExpr) And
                       Assigned(FindFunction(TASTIdentifierExpr(TASTUnaryExpr(Expr).Expr).Name)) Then
                      Exit('Pointer');
                    Exit('^' + TargetType);
                  End
           Else If (TASTUnaryExpr(Expr).Op = '^') And (Pos('^', TargetType) = 1)
                  Then
                  Exit(Copy(TargetType, 2, Length(TargetType)))
           Else If SameText(TASTUnaryExpr(Expr).Op, 'not') Or (TASTUnaryExpr(
                   Expr).Op = '-') Then
                  Exit(TargetType);
         End
  Else If Expr is TASTMapLiteralExpr Then
         Begin
           If TASTMapLiteralExpr(Expr).Keys.Count > 0 Then
             Begin
               KeyType := GetExprTypeName(TASTExpr(TASTMapLiteralExpr(Expr).Keys
                          [0]));
               ValType := GetExprTypeName(TASTExpr(TASTMapLiteralExpr(Expr).
                          Values[0]));
               If (KeyType <> '') And (ValType <> '') Then
                 Exit(Format('map[%s]%s', [KeyType, ValType]));
             End;
         End
  Else If Expr is TASTMatchExpr Then
         Begin
           For I := 0 To TASTMatchExpr(Expr).Cases.Count - 1 Do
             Begin
               LeftType := ResolveAliasType(GetExprTypeName(TASTMatchCase(
                           TASTMatchExpr(Expr).Cases[I]).ValueExpr));
               If LeftType <> '' Then Exit(LeftType);
             End;
         End
  Else If Expr is TASTIfExpr Then
         Begin
           LeftType := ResolveAliasType(GetExprTypeName(TASTIfExpr(Expr).
                       ThenExpr));
           CleanTarget := ResolveAliasType(GetExprTypeName(TASTIfExpr(Expr).
                          ElseExpr));
           If (LeftType = 'Float64') Or (CleanTarget = 'Float64') Then Exit(

                                                                       'Float64'
             );
           If (LeftType = 'Float32') Or (CleanTarget = 'Float32') Then Exit(

                                                                       'Float32'
             );
           If (LeftType = 'Int64') Or (CleanTarget = 'Int64') Then Exit('Int64')
           ;
           If (LeftType = 'UInt64') Or (CleanTarget = 'UInt64') Then Exit(

                                                                        'UInt64'
             );
           If (LeftType = 'USize') Or (CleanTarget = 'USize') Then Exit('USize');
           If (LeftType = 'ISize') Or (CleanTarget = 'ISize') Then Exit('ISize');
           If LeftType <> '' Then Exit(LeftType);
           Exit(CleanTarget);
         End
  Else If Expr is TASTCastExpr Then
         Exit(TASTCastExpr(Expr).TargetType)
  Else If Expr is TASTTupleLiteralExpr Then
         Exit(TASTTupleLiteralExpr(Expr).ResolvedType)
  Else If Expr is TASTLambdaExpr Then
         Exit(TASTLambdaExpr(Expr).ResolvedFnType)
  Else If Expr is TASTAwaitExpr Then
         Begin
           If TASTAwaitExpr(Expr).ResolvedInnerType <> '' Then
             Exit(TASTAwaitExpr(Expr).ResolvedInnerType);
           TargetType := ResolveAliasType(GetExprTypeName(TASTAwaitExpr(Expr).
                         Expr));
           If (Copy(TargetType, 1, 5) = 'Task<') And (TargetType[Length(
              TargetType)] = '>') Then
             Exit(Copy(TargetType, 6, Length(TargetType) - 6));
           Exit(TargetType);
         End
  Else If Expr is TASTSpawnExpr Then
         Begin
           If TASTSpawnExpr(Expr).ResolvedTaskType <> '' Then
             Exit(TASTSpawnExpr(Expr).ResolvedTaskType);
           TargetType := GetExprTypeName(TASTSpawnExpr(Expr).CallExpr);
           If (Copy(TargetType, 1, 5) = 'Task<') And (TargetType[Length(
              TargetType)] = '>') Then
             Exit(TargetType);
           Exit('Task<' + TargetType + '>');
         End
  Else If Expr is TASTCallExpr Then
         Begin
           Call := TASTCallExpr(Expr);
           If Call.IsIndirectCall And (Call.IndirectFnType <> '') Then
             Begin
               FnParams := TStringList.Create;
               Try
                 If SplitFnType(Call.IndirectFnType, FnParams, TargetType) Or
                    SplitCFnType(Call.IndirectFnType, FnParams, TargetType) Then
                   Exit(TargetType);
               Finally
                 FnParams.Free;
             End;
         End;
  If Call.ResolvedMonadType <> '' Then Exit(Call.ResolvedMonadType);
  If Call.Callee = 'Box' Then Exit('Box');
  If (Call.Callee = 'Ok') And (Call.Args.Count >= 1) Then
    Begin
      TargetType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).
                    Expr));
      If TargetType = '' Then TargetType := 'Int32';
      Exit('Result<' + TargetType + ', Int32>');
    End;
  If Call.Callee = 'Err' Then
    Begin
      If Call.Args.Count >= 1 Then
        TargetType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0])
                      .Expr))
      Else
        TargetType := 'Int32';
      If TargetType = '' Then TargetType := 'Int32';
      Exit('Result<Int32, ' + TargetType + '>');
    End;
  If Call.Callee = 'Some' Then
    Begin
      If Call.Args.Count >= 1 Then
        TargetType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0])
                      .Expr))
      Else
        TargetType := '';
      If (TargetType <> '') And (TargetType <> 'Box') And (Pos('Box<',
         TargetType) <> 1) And
         (Pos('^', TargetType) <> 1) And (TargetType <> 'Pointer') Then
        Exit('Option<' + TargetType + '>')
      Else
        Exit('Option');
    End;
  If Pos('.', Call.Callee) > 0 Then
    Begin
      LeftType := Copy(Call.Callee, 1, Pos('.', Call.Callee) - 1);
      If IsEnumName(LeftType) Then
        Exit(LeftType);
    End;
  TargetFn := FindFunction(Call.Callee);
  If IsUserOverridingFunc(TargetFn) Then
    Begin
      If TargetFn.IsAsync Then
        Exit('Task<' + TargetFn.ReturnType + '>')
      Else
        Exit(TargetFn.ReturnType);
    End;
  If SameText(Call.Callee, 'Default') And (Call.Args.Count = 1) And (TASTCallArg
     (Call.Args[0]).Expr is TASTIdentifierExpr) Then
    Exit(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
  If (Call.Callee = 'ReadFile') Or (Call.Callee = 'CharAt') Or (Call.Callee =
     'Substring') Or (Call.Callee = 'ToString') Or
     (Call.Callee = 'IntToStr') Or (Call.Callee = 'FloatToStr') Or (Call.Callee
     = 'BoolToStr') Or (Call.Callee = 'CharToStr') Or
     (Call.Callee = '__InterpToStr') Or (Call.Callee = '__JsonGetStr') Or (Call.
     Callee = '__JsonGetObj') Or
     (Call.Callee = 'SocketRecv') Or (Call.Callee = 'SocketRecvHex') Or (Call.
     Callee = 'SocketPeerIP') Or
     (Call.Callee = 'CharFromByte') Or (Call.Callee = 'ParamStr') Or
     SameText(Call.Callee, 'Trim') Or SameText(Call.Callee, 'UpperCase') Or
     SameText(Call.Callee, 'LowerCase') Or SameText(Call.Callee, 'Replace') Or
     SameText(Call.Callee, 'Join') Or SameText(Call.Callee, 'PadLeft') Or
     SameText(Call.Callee, 'PadRight') Or
     SameText(Call.Callee, 'RepeatStr') Or SameText(Call.Callee, 'ReadLn') Or
     SameText(Call.Callee, 'GetEnv') Or SameText(Call.Callee, 'GetCwd') Or
     SameText(Call.Callee, 'GetTempDir') Then Exit('String');
  If SameText(Call.Callee, 'Split') Or SameText(Call.Callee, 'ListDir') Or
     (Call.Callee = 'ExecProcess') Then
    Exit('array of String');
  If (Call.Callee = 'ReadFileBytes') Or (Call.Callee = 'SocketRecvBytes') Or
     (Call.Callee = 'OsRandomBytes') Then
    Exit('array of UInt8');
  If (Call.Callee = 'SocketPollMany') Then
    Exit('array of Int32');
  If SameText(Call.Callee, 'TryStrToInt') Then Exit('Option<Int32>');
  If SameText(Call.Callee, 'TryStrToFloat') Then Exit('Option<Float64>');
  If SameText(Call.Callee, 'NewChannel') And (Call.GenericArgs.Count = 1) Then
    Exit('Channel<' + Call.GenericArgs[0] + '>');
  If (SameText(Call.Callee, 'Recv') Or SameText(Call.Callee, 'TryRecv')) And (
     Call.Args.Count >= 1) Then
    Begin
      TargetType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).
                    Expr));
      If (Copy(TargetType, 1, 8) = 'Channel<') And (TargetType[Length(TargetType
         )] = '>') Then
        Exit('Option<' + Trim(Copy(TargetType, 9, Length(TargetType) - 9)) + '>'
        );
    End;
  If SameText(Call.Callee, 'Send') Or SameText(Call.Callee, 'TrySend') Or
     SameText(Call.Callee, 'IsChannelEmpty') Or SameText(Call.Callee,
     'IsChannelFull') Or
     SameText(Call.Callee, 'IsChannelClosed') Or (Call.Callee =
     '__SyncAtomicCas') Or
     (Call.Callee = '__SyncMutexTryLock') Then Exit('Bool');
  If (Call.Callee = '__SyncAtomicNew') Or (Call.Callee = '__SyncMutexNew') Then
    Exit('Pointer');
  If (Call.Callee = '__SyncAtomicLoad') Or (Call.Callee = '__SyncAtomicAdd') Or
     SameText(Call.Callee, 'ChannelLen') Then Exit('Int32');
  If (Call.Callee = '__SyncAtomicStore') Or (Call.Callee = '__SyncAtomicFree')
     Or
     (Call.Callee = '__SyncMutexLock') Or (Call.Callee = '__SyncMutexUnlock') Or
     (Call.Callee = '__SyncMutexFree') Or SameText(Call.Callee, 'CloseChannel')
     Or
     SameText(Call.Callee, 'DestroyChannel') Then Exit('Void');
  If (Call.Callee = '__JsonGetInt') Then Exit('Int32');
  If (Call.Callee = '__JsonGetFloat') Then Exit('Float64');
  If (Call.Callee = '__JsonGetBool') Or (Call.Callee = '__JsonHasValue') Then
    Exit('Bool');
  If (Call.Callee = '__JsonGetChar') Or SameText(Call.Callee, 'Chr') Or SameText
     (Call.Callee, 'Char') Then Exit('Char');
  If SameText(Call.Callee, 'Slice') And (Call.Args.Count >= 1) Then
    Begin
      TargetType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).
                    Expr));
      Exit(TargetType);
    End;
  If SameText(Call.Callee, 'Abs') And (Call.Args.Count = 1) Then
    Begin
      TargetType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).
                    Expr));
      If TargetType = '' Then Exit('Int32');
      Exit(TargetType);
    End;
  If (SameText(Call.Callee, 'Min') Or SameText(Call.Callee, 'Max') Or SameText(
     Call.Callee, 'Clamp') Or SameText(Call.Callee, 'WrappingAdd') Or
     SameText(Call.Callee, 'WrappingSub') Or SameText(Call.Callee, 'WrappingMul')) And (Call.Args.Count >= 2) Then
    Begin
      LeftType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).
                  Expr));
      CleanTarget := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[1]).
                     Expr));
      If (LeftType = 'Float64') Or (CleanTarget = 'Float64') Then Exit('Float64'
        );
      If (LeftType = 'Float32') Or (CleanTarget = 'Float32') Then Exit('Float32'
        );
      If (LeftType = 'Int64') Or (CleanTarget = 'Int64') Then Exit('Int64');
      If (LeftType = 'UInt64') Or (CleanTarget = 'UInt64') Then Exit('UInt64');
      If LeftType <> '' Then Exit(LeftType);
      Exit(CleanTarget);
    End;
  If SameText(Call.Callee, 'Pop') And (Call.Args.Count = 1) Then
    Begin
      TargetType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).
                    Expr));
      If Pos('array of ', TargetType) = 1 Then
        Exit(Trim(Copy(TargetType, 10, Length(TargetType))));
      If Assigned(FModule) Then
        For I := 0 To FModule.Types.Count - 1 Do
          If (FModule.Types[I] is TASTArrayDecl) And SameText(TASTArrayDecl(
             FModule.Types[I]).Name, TargetType) Then
            Exit(TASTArrayDecl(FModule.Types[I]).ElemType);
    End;
  If SameText(Call.Callee, 'Length') Or SameText(Call.Callee, 'Count') Or
     SameText(Call.Callee, 'Ord') Or SameText(Call.Callee, 'SizeOf') Or
     SameText(Call.Callee, 'IndexOf') Or (Call.Callee = 'StrToInt') Or SameText(
     Call.Callee, 'RandomInt') Or (Call.Callee = 'SocketCreate') Or
     (Call.Callee = 'SocketListen') Or (Call.Callee = 'SocketAccept') Or (Call.
     Callee = 'SocketConnect') Or
     (Call.Callee = 'SocketSend') Or (Call.Callee = 'SocketSendHex') Or
     (Call.Callee = 'SocketSendBytes') Or (Call.Callee = 'ByteAt') Or
     (Call.Callee = 'SocketPoll') Or (Call.Callee = 'SignalLastCode') Or
     (Call.Callee = 'ParamCount') Or (Call.Callee = 'GetLocalUtcOffsetSeconds') Then Exit('Int32');
  If SameText(Call.Callee, 'sin') Or SameText(Call.Callee, 'cos') Or SameText(
     Call.Callee, 'tan') Or
     SameText(Call.Callee, 'sqrt') Or SameText(Call.Callee, 'floor') Or SameText
     (Call.Callee, 'ceil') Or
     SameText(Call.Callee, 'round') Or SameText(Call.Callee, 'pow') Or SameText(
     Call.Callee, 'exp') Or
     SameText(Call.Callee, 'log') Or SameText(Call.Callee, 'atan2') Or SameText(
     Call.Callee, 'RandomFloat') Or
     SameText(Call.Callee, 'StrToFloat') Or (Call.Callee = 'Now') Then Exit(

                                                                       'Float64'
    );
  If (Call.Callee = 'GetTickCount64') Or (Call.Callee = 'GetNanoseconds') Then
    Exit('UInt64');
  If (Call.Callee = 'FileSize') Or (Call.Callee = 'SocketSendFile') Or
     (Call.Callee = 'GetUnixTimestampMs') Then Exit('Int64');
  If SameText(Call.Callee, 'Contains') Or SameText(Call.Callee, 'StartsWith') Or
     SameText(Call.Callee, 'EndsWith') Or SameText(Call.Callee, 'BitTest') Or
     (Call.Callee = 'FileExists') Or (Call.Callee = 'WriteFile') Or
     (Call.Callee = 'WriteFileBytes') Or (Call.Callee = 'CreateDir') Or
     (Call.Callee = 'RemoveDir') Or (Call.Callee = 'DeleteFile') Or
     (Call.Callee = 'DirExists') Or (Call.Callee = 'SocketSetTimeout') Or
     (Call.Callee = 'SocketSetNonBlocking') Or (Call.Callee = 'SignalInstallShutdown') Or
     (Call.Callee = 'SignalHasShutdown') Or
     SameText(Call.Callee, 'SetEnv') Or SameText(Call.Callee, 'HasEnv') Or
     SameText(Call.Callee, 'UnsetEnv') Or SameText(Call.Callee, 'SetCwd') Or
     SameText(Call.Callee, 'CopyFile') Or
     SameText(Call.Callee, 'RenameFile') Then Exit('Bool');
  If SameText(Call.Callee, 'BitMask') Or SameText(Call.Callee, 'BitSet') Or
     SameText(Call.Callee, 'BitClear') Or SameText(Call.Callee, 'BitExtract') Or
     SameText(Call.Callee, 'BitInsert') Then Exit('UInt64');
  If SameText(Call.Callee, 'Clear') Or SameText(Call.Callee, 'Delete') Or
     SameText(Call.Callee, 'Insert') Or
     SameText(Call.Callee, 'Inc') Or SameText(Call.Callee, 'Dec') Or SameText(
     Call.Callee, 'Remove') Or
     (Call.Callee = 'SignalResetShutdown') Or (Call.Callee = 'SignalTriggerShutdown') Or
     SameText(Call.Callee, 'Print') Or (Call.Callee = 'SocketClose') Or (Call.
     Callee = 'Assert') Or (Call.Callee = 'SleepMs') Then Exit('Void');
  If SameText(Call.Callee, 'PtrFromAddr') And (Call.GenericArgs.Count = 1) Then
    Exit('^' + Call.GenericArgs[0]);
  If SameText(Call.Callee, 'AddrOf') Or SameText(Call.Callee, 'AlignOf') Or SameText(Call.Callee, 'OffsetOf') Then
    Exit('USize');
  If SameText(Call.Callee, 'SpanFromPtr') And (Call.GenericArgs.Count = 1) Then
    Exit('Span<' + Call.GenericArgs[0] + '>');
  If (SameText(Call.Callee, 'SpanFromArray') Or SameText(Call.Callee, 'AsSpan')) And (Call.Args.Count >= 1) Then
    Begin
      ValType := GetCollectionElemType(TASTCallArg(Call.Args[0]).Expr);
      If ValType <> '' Then Exit('Span<' + ValType + '>');
    End;
  If SameText(Call.Callee, 'AsReadOnlySpan') And (Call.Args.Count = 1) Then
    Begin
      ValType := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
      If ValType = 'String' Then Exit('ReadOnlySpan<UInt8>');
      If IsSpanType(ValType, ValType) Then Exit('ReadOnlySpan<' + ValType + '>');
      ValType := GetCollectionElemType(TASTCallArg(Call.Args[0]).Expr);
      If ValType <> '' Then Exit('ReadOnlySpan<' + ValType + '>');
    End;
  If SameText(Call.Callee, 'AsBytes') And (Call.Args.Count = 1) Then
    Begin
      If ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr)) = 'String' Then
        Exit('ReadOnlySpan<UInt8>');
    End;
  If SameText(Call.Callee, 'SubSpan') And (Call.Args.Count >= 1) Then
    Exit(ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr)));
  If SameText(Call.Callee, 'VolatileRead') And (Call.GenericArgs.Count = 1) Then
    Exit(Call.GenericArgs[0]);
  If SameText(Call.Callee, 'VolatileWrite') Then
    Exit('Void');
  If (SameText(Call.Callee, 'AtomicLoad') Or SameText(Call.Callee, 'AtomicExchange') Or
      SameText(Call.Callee, 'AtomicFetchAdd') Or SameText(Call.Callee, 'AtomicFetchSub')) And
     (Call.GenericArgs.Count = 1) Then
    Exit(Call.GenericArgs[0]);
  If SameText(Call.Callee, 'AtomicCompareExchange') And (Call.GenericArgs.Count = 1) Then
    Exit('Bool');
  If (SameText(Call.Callee, 'AtomicStore') And (Call.GenericArgs.Count = 1)) Or
     SameText(Call.Callee, 'MemoryFence') Or
     SameText(Call.Callee, 'ReadFence') Or SameText(Call.Callee, 'WriteFence') Or
     SameText(Call.Callee, 'CompilerFence') Or SameText(Call.Callee, 'CpuRelax') Then
    Exit('Void');
  If SameText(Call.Callee, 'CStrToString') Then Exit('String');
  If SameText(Call.Callee, 'StringAsCStr') Then Exit('CStr');
  If IsRecordName(Call.Callee) Or IsTypeIdentifier(Call.Callee) Then Exit(Call.Callee);
  If Assigned(FModule) Then
    Begin
      For I := 0 To FModule.Functions.Count - 1 Do
        If SameText(TASTFunction(FModule.Functions[I]).Name, Call.Callee) Then
          Begin
            If TASTFunction(FModule.Functions[I]).IsAsync Then
              Exit('Task<' + TASTFunction(FModule.Functions[I]).ReturnType + '>'
              )
            Else
              Exit(TASTFunction(FModule.Functions[I]).ReturnType);
          End;
    End;
End;
End;

Function TDelSafeEmitterPascal.IsPointerTarget(Expr: TASTExpr): Boolean;

Var 
  T: string;
Begin
  T := ResolveAliasType(GetExprTypeName(Expr));
  Result := (Pos('Box<', T) = 1) Or (Pos('Option<Box<', T) = 1) Or SameText(T, 'Pointer') Or SameText(T, 'Option<Pointer>') Or (T = 'Box') Or (
            Pos('^', T) = 1);
End;

Function FormatPascalArrayType(Const S: String; Const MappedElem: String = ''): string;

Var 
  P1, P2, I, DimVal: Integer;
  DimsPart, ElemPart, ResultDims: string;
  DimsList: TStringList;
Begin
  P1 := Pos('[', S);
  P2 := Pos('] of ', S);
  If (P1 > 0) And (P2 > P1) Then
    Begin
      DimsPart := Copy(S, P1 + 1, P2 - P1 - 1);
      ElemPart := Copy(S, P2 + 5, Length(S));
      DimsList := TStringList.Create;
      Try
        DimsList.CommaText := DimsPart;
        ResultDims := '';
        For I := 0 To DimsList.Count - 1 Do
          Begin
            DimVal := StrToIntDef(Trim(DimsList[I]), 1);
            If I > 0 Then ResultDims := ResultDims + ', ';
            ResultDims := ResultDims + Format('0..%d', [DimVal - 1]);
          End;
        If MappedElem <> '' Then
          Result := Format('array[%s] of %s', [ResultDims, MappedElem])
        Else
          Result := Format('array[%s] of %s', [ResultDims, Trim(ElemPart)]);
      Finally
        DimsList.Free;
    End;
End
Else
  Result := S;
End;

Function TDelSafeEmitterPascal.EmitTypeRef(Const AType: String): string;

Var 
  Inner, Inner2, ValT, ErrT: string;
  K: Integer;
Begin
  If Assigned(FModule) And Assigned(FModule.ExternClasses) Then
    For K := 0 To FModule.ExternClasses.Count - 1 Do
      If SameText(TASTExternClassDecl(FModule.ExternClasses[K]).Name, AType) Then
        Exit(TASTExternClassDecl(FModule.ExternClasses[K]).Name);
  If AType = 'Bool' Then Result := 'Boolean'
  Else If AType = 'Float32' Then Result := 'Single'
  Else If AType = 'Float64' Then Result := 'Double'
  Else If AType = 'USize' Then Result := 'PtrUInt'
  Else If AType = 'ISize' Then Result := 'PtrInt'
  Else If AType = 'CChar' Then Result := 'ShortInt'
  Else If AType = 'CShort' Then Result := 'SmallInt'
  Else If AType = 'CInt' Then Result := 'LongInt'
  Else If AType = 'CUInt' Then Result := 'LongWord'
  Else If AType = 'CLong' Then Result := 'TDelSafeCLong'
  Else If AType = 'CULong' Then Result := 'TDelSafeCULong'
  Else If AType = 'CStr' Then Result := 'PChar'
  Else If AType = 'Void' Then Result := ''
  Else If (AType = 'Int8') Or (AType = 'Int16') Or (AType = 'Int32') Or (AType =
          'Int64') Or
          (AType = 'UInt8') Or (AType = 'UInt16') Or (AType = 'UInt32') Or (
          AType = 'UInt64') Or
          (AType = 'Char') Or (AType = 'String') Or (AType = 'Pointer') Then
         Result := AType
  Else If Pos('^', AType) = 1 Then
         Begin
           Inner := Trim(Copy(AType, 2, Length(AType)));
           If FFreestanding Then
             Begin
               If Inner = 'Int8' Then Result := 'PInt8'
               Else If Inner = 'Int16' Then Result := 'PInt16'
               Else If Inner = 'Int32' Then Result := 'PInt32'
               Else If Inner = 'Int64' Then Result := 'PInt64'
               Else If Inner = 'UInt8' Then Result := 'PUInt8'
               Else If Inner = 'UInt16' Then Result := 'PUInt16'
               Else If Inner = 'UInt32' Then Result := 'PUInt32'
               Else If Inner = 'UInt64' Then Result := 'PUInt64'
               Else If Inner = 'USize' Then Result := 'PPtrUInt'
               Else If Inner = 'ISize' Then Result := 'PPtrInt'
               Else If Inner = 'CChar' Then Result := 'PShortInt'
               Else If Inner = 'CShort' Then Result := 'PSmallInt'
               Else If Inner = 'CInt' Then Result := 'PLongInt'
               Else If Inner = 'CUInt' Then Result := 'PLongWord'
               Else If Inner = 'CLong' Then Result := 'PDelSafeCLong'
               Else If Inner = 'CULong' Then Result := 'PDelSafeCULong'
               Else If Inner = 'Float32' Then Result := 'PSingle'
               Else If Inner = 'Float64' Then Result := 'PDouble'
               Else If Inner = 'Bool' Then Result := 'PBoolean'
               Else If Inner = 'Char' Then Result := 'PChar'
               Else If Inner = 'CStr' Then Result := 'PPChar'
              Else If Inner = 'Pointer' Then Result := 'PPointer'
               Else If IsRecordName(Inner) Or (Assigned(FindEnumDecl(Inner)) And
                       FindEnumDecl(Inner).HasPayload) Then
                      Result := 'PT' + Inner
               Else
                 Result := '^' + EmitTypeRef(Inner);
             End
           Else
             Begin
               If (Inner = 'Int8') Or (Inner = 'Int16') Or (Inner = 'Int32') Or (
                  Inner = 'Int64') Or
                  (Inner = 'UInt8') Or (Inner = 'UInt16') Or (Inner = 'UInt32') Or (
                  Inner = 'UInt64') Or
                  (Inner = 'USize') Or (Inner = 'ISize') Or
                  (Inner = 'CChar') Or (Inner = 'CShort') Or (Inner = 'CInt') Or
                  (Inner = 'CUInt') Or (Inner = 'CLong') Or (Inner = 'CULong') Or
                  (Inner = 'Float32') Or (Inner = 'Float64') Or (Inner = 'Bool') Or
                  (Inner = 'Char') Or
                  (Inner = 'String') Then
                 Result := 'PDelSafePtr_' + Inner
               Else If Inner = 'Pointer' Then
                 Result := 'PPointer'
               Else If IsRecordName(Inner) Or (Assigned(FindEnumDecl(Inner)) And
                       FindEnumDecl(Inner).HasPayload) Then
                      Result := 'PT' + Inner
               Else
                 Result := '^' + EmitTypeRef(Inner);
             End;
         End
  Else If Pos('array of ', AType) = 1 Then
         Begin
           Inner := Trim(Copy(AType, 10, Length(AType)));
           If (Inner = 'Int8') Or (Inner = 'Int16') Or (Inner = 'Int32') Or (
              Inner = 'Int64') Or
              (Inner = 'UInt8') Or (Inner = 'UInt16') Or (Inner = 'UInt32') Or (
              Inner = 'UInt64') Or
              (Inner = 'Float32') Or (Inner = 'Float64') Or (Inner = 'Bool') Or
              (Inner = 'Char') Or
              (Inner = 'String') Or (Inner = 'Pointer') Then
             Result := 'TDelSafeDyn_' + Inner
           Else
             Result := 'TDelSafeDyn_' + MangleTypeTag(Inner);
         End
  Else If IsTypedResult(AType, ValT, ErrT) Then
         Result := 'TDelSafeRes_' + MangleTypeTag(ValT) + '__' + MangleTypeTag(
                   ErrT)
  Else If Pos('Result', AType) = 1 Then
         Result := 'TResultDoubleError'
  Else If Pos('array[', AType) = 1 Then
  Begin
    If Pos('] of ', AType) > 0 Then
      Result := FormatPascalArrayType(AType, EmitTypeRef(Trim(Copy(AType, Pos('] of ', AType) + 5, Length(AType)))))
    Else
      Result := FormatPascalArrayType(AType);
  End
  Else If Pos('set of ', AType) = 1 Then
         Result := 'set of ' + EmitTypeRef(Trim(Copy(AType, 8, Length(AType))))
  Else If Pos('Box<', AType) > 0 Then
         Begin
           Inner := AType;
           If Pos('Option<', Inner) = 1 Then
             Inner := SafeUnwrapGeneric(Inner, 'Option');
           If Pos('Box<', Inner) = 1 Then
             Inner := SafeUnwrapGeneric(Inner, 'Box');
           Result := 'P' + EmitTypeRef(Inner);
         End
  Else If (Copy(AType, 1, 5) = 'Task<') And (AType[Length(AType)] = '>') Then
         Begin
           Inner := Copy(AType, 6, Length(AType) - 6);
           If Inner = '' Then Inner := 'Void';
           Result := 'TDelSafeTask_' + MangleTypeTag(Inner);
         End
  Else If (Copy(AType, 1, 8) = 'Channel<') And (AType[Length(AType)] = '>') Then
         Begin
           Inner := Copy(AType, 9, Length(AType) - 9);
           If Inner = '' Then Inner := 'Int32';
           Result := 'TDelSafeChan_' + MangleTypeTag(Inner);
         End
  Else If IsTypedValueOption(AType, Inner) Then
         Result := 'TDelSafeOpt_' + MangleTypeTag(Inner)
  Else If Pos('Option<', AType) = 1 Then
         Begin
           If IsValueOptionType(AType) Then
             Result := 'TDelSafeOption'
           Else
             Begin
               Inner := SafeUnwrapGeneric(AType, 'Option');
               Result := EmitTypeRef(Inner);
             End;
         End
  Else If IsMapType(AType, Inner, Inner2) Then
         Result := 'TDelSafeMap_' + MapTag(Inner, Inner2)
  Else If IsSpanType(AType, Inner) Then
         Result := 'TDelSafeSpan_' + RegisterSpanType(AType)
  Else If Pos('cfn(', AType) = 1 Then
         Result := 'TDelSafeCFn_' + RegisterCFnType(AType)
  Else If Pos('fn(', AType) = 1 Then
         Result := 'TDelSafeFn_' + FnTypeTag(AType)
  Else
    Result := 'T' + AType;
End;

Function TDelSafeEmitterPascal.EmitExpr(Expr: TASTExpr): string;

Var 
  Lit: TASTLiteralExpr;
  Id: TASTIdentifierExpr;
  Acc: TASTMemberAccessExpr;
  Bin: TASTBinaryExpr;
  Un: TASTUnaryExpr;
  CastExpr: TASTCastExpr;
  Call: TASTCallExpr;
  Idx: TASTIndexExpr;
  SetLit: TASTSetLiteralExpr;
  ArgsStr, KeyT, ValT, TargetT, ValF, ErrF, RetT, RetValF, RetErrF, MTag,
  RetMTag, ErrValExpr, SrcT, TgtT: string;
  I, J, BindCount, BIdx: Integer;
  TargetStr, ScruVar, BName, TVar, BType: string;
  IsWild, OpTyped, RetTyped: Boolean;
  BindVarT: string;
  Rec: TASTRecordDecl;
  Enm: TASTEnumDecl;
  VarN: TASTEnumVariant;
  MC: TASTMatchCase;
  TargetFn: TASTFunction;
  ArgItemStr, LeftStr, RightStr, CalleeUnit, SynthT, CanonOwner: string;
Begin
  If Not Assigned(Expr) Then Exit('');

  If Expr is TASTLiteralExpr Then
    Begin
      Lit := TASTLiteralExpr(Expr);
      Case Lit.Kind Of 
        lkInt:    Result := NormalizeIntLit(Lit.Value);
        lkString:
          If FFreestanding Then
          Begin
            If Lit.Value = '' Then Result := 'PChar(#0)'
            Else Result := 'PChar(' + EscapePascalString(Lit.Value) + '#0)';
          End
          Else
            Result := EscapePascalString(Lit.Value);
        lkChar:   Result := EscapePascalChar(Lit.Value);
        lkBool:   Result := LowerCase(Lit.Value);
        lkNil:    Result := 'nil';
        Else
          Result := Lit.Value;
      End;
      Exit;
    End;

  If Expr is TASTIdentifierExpr Then
    Begin
      Id := TASTIdentifierExpr(Expr);
      For I := FGuardBindNames.Count - 1 Downto 0 Do
        If SameText(FGuardBindNames[I], Id.Name) Then
          Exit('(' + FGuardBindExprs[I] + ')');
      For I := FSpawnRefNames.Count - 1 Downto 0 Do
        If SameText(FSpawnRefNames[I], Id.Name) Then
          Exit(FSpawnRefTargets[I]);
      For I := FMatchBindNames.Count - 1 Downto 0 Do
        If SameText(FMatchBindNames[I], Id.Name) Then
          Exit(FMatchBindTargets[I]);
      If Id.Name = '__ValueNone' Then
        Begin
          If (Id.ResolvedMonadType <> '') And IsTypedValueOption(Id.
             ResolvedMonadType, ValF) Then
            Result := 'DelSafeNone_' + MangleTypeTag(ValF) + '()'
          Else
            Result := 'DelSafeNone()';
        End
      Else If Id.Name = 'None' Then
             Result := 'nil'
      Else If Id.IsFnValueRef And (Id.ResolvedFnType <> '') Then
             Begin
               If Pos('cfn(', ResolveAliasType(Id.ResolvedFnType)) = 1 Then
                 Result := Format('TDelSafeCFn_%s(@%s)', [
                   RegisterCFnType(ResolveAliasType(Id.ResolvedFnType)), Id.Name])
               Else
                 Result := Format('DelSafeMakeFn_%s(@__delsafe_thunk_%s, nil)', [
                           FnTypeTag(Id.ResolvedFnType), Id.Name]);
             End
      Else If FindEnumVariantUnqualified(Id.Name, Enm, VarN) Then
             Begin
               If Enm.HasPayload Then
                 Result := Enm.Name + '_' + VarN.Name + '()'
               Else
                 Result := Enm.Name + '_' + VarN.Name;
             End
      Else
        Result := EscapePasIdent(Id.Name);
      Exit;
    End;

  If Expr is TASTMemberAccessExpr Then
    Begin
      Acc := TASTMemberAccessExpr(Expr);
      If (Acc.Target is TASTIdentifierExpr) And IsModulePrefixName(
         TASTIdentifierExpr(Acc.Target).Name) Then
        Exit(EscapePasIdent(Acc.Member));
      TargetStr := EmitExpr(Acc.Target);
      TargetT := ResolveAliasType(GetExprTypeName(Acc.Target));
      // Case Enum.Variant or Alias.Enum.Variant
      If ((Acc.Target is TASTIdentifierExpr) And IsEnumName(TASTIdentifierExpr(
         Acc.Target).Name)) Or
         ((Acc.Target is TASTMemberAccessExpr) And IsEnumName(TargetStr)) Then
        Begin
          If Acc.Target is TASTIdentifierExpr Then
            Enm := FindEnumDecl(TASTIdentifierExpr(Acc.Target).Name)
          Else
            Enm := FindEnumDecl(TargetStr);
          If Assigned(Enm) And Enm.HasPayload Then
            Result := TargetStr + '_' + Acc.Member + '()'
          Else
            Result := TargetStr + '_' + Acc.Member;
        End
      Else If IsSpanType(TargetT, ValF) Then
             Result := TargetStr + '.' + LowerCase(Acc.Member)
      Else If IsTypedResult(TargetT, ValF, ErrF) Then
             Result := TargetStr + '.' + Acc.Member
      Else If Pos('Result', TargetT) = 1 Then
             Begin
               If Acc.Member = 'value' Then
                 Begin
                   SplitResultTypes(TargetT, ValF, ErrF);
                   Result := EmitMonadFieldExtract(TargetStr, ValF, 'value',
                             'str_val');
                 End
               Else If Acc.Member = 'error' Then
                      Begin
                        SplitResultTypes(TargetT, ValF, ErrF);
                        If ResolveAliasType(ErrF) = 'String' Then
                          Result := TargetStr + '.err_str'
                        Else
                          Result := Format('%s(%s.error)', [EmitTypeRef(ErrF),
                                    TargetStr]);
                      End
               Else
                 Result := TargetStr + '.' + Acc.Member;
             End
      Else If IsTypedValueOption(TargetT, ValF) Then
             Result := TargetStr + '.' + Acc.Member
      Else If IsValueOptionType(TargetT) Then
             Begin
               If Acc.Member = 'is_some' Then
                 Result := TargetStr + '.is_some'
               Else If Acc.Member = 'is_none' Then
                      Result := TargetStr + '.is_none'
               Else If Acc.Member = 'value' Then
                      Begin
                        ValF := SafeUnwrapGeneric(TargetT, 'Option');
                        Result := EmitMonadFieldExtract(TargetStr, ValF,
                                  'num_val', 'str_val');
                      End
               Else
                 Result := TargetStr + '.' + Acc.Member;
             End
      Else If Acc.Member = 'is_some' Then
             Result := '(' + TargetStr + ' <> nil)'
      Else If Acc.Member = 'is_none' Then
             Result := '(' + TargetStr + ' = nil)'
      Else If IsPointerTarget(Acc.Target) Then
             Begin
               If Acc.Member = 'value' Then
                 Result := TargetStr + '^'
               Else
                 Result := TargetStr + '^.' + EscapePasIdent(Acc.Member);
             End
      Else
        Begin
          If Acc.Member = 'value' Then
            Result := TargetStr
          Else
            Result := TargetStr + '.' + EscapePasIdent(Acc.Member);
        End;
      Exit;
    End;

  If Expr is TASTBinaryExpr Then
    Begin
      Bin := TASTBinaryExpr(Expr);
      If Bin.Op = 'implies' Then
        Result := Format('((not (%s)) or (%s))', [EmitExpr(Bin.Left), EmitExpr(
                  Bin.Right)])
      Else If Bin.Op = '&' Then
        Result := Format('(%s and %s)', [EmitExpr(Bin.Left), EmitExpr(Bin.Right)])
      Else If Bin.Op = '|' Then
        Result := Format('(%s or %s)', [EmitExpr(Bin.Left), EmitExpr(Bin.Right)])
      Else If Bin.Op = '/' Then
             Begin
               If (Bin.Right is TASTLiteralExpr) And (Pos('.', TASTLiteralExpr(
                  Bin.Right).Value) > 0) Then
                 Result := Format('(%s / %s)', [EmitExpr(Bin.Left), EmitExpr(Bin
                           .Right)])
               Else If (Bin.Left is TASTLiteralExpr) And (Pos('.',
                       TASTLiteralExpr(Bin.Left).Value) > 0) Then
                      Result := Format('(%s / %s)', [EmitExpr(Bin.Left),
                                EmitExpr(Bin.Right)])
               Else If IsIntegerType(GetExprTypeName(Bin.Left)) And
                       IsIntegerType(GetExprTypeName(Bin.Right)) Then
                      Result := Format('(%s div %s)', [EmitExpr(Bin.Left),
                                EmitExpr(Bin.Right)])
               Else
                 Result := Format('(%s / %s)', [EmitExpr(Bin.Left), EmitExpr(Bin
                           .Right)]);
             End
      Else If (Bin.Op = '=') Or (Bin.Op = '<>') Or (Bin.Op = '<') Or
              (Bin.Op = '<=') Or (Bin.Op = '>') Or (Bin.Op = '>=') Then
             Begin
               LeftStr := EmitExpr(Bin.Left);
               RightStr := EmitExpr(Bin.Right);
               SrcT := ResolveAliasType(GetExprTypeName(Bin.Left));
               TgtT := ResolveAliasType(GetExprTypeName(Bin.Right));
               If (SrcT = 'UInt64') And (Bin.Right is TASTLiteralExpr) And
                  (TASTLiteralExpr(Bin.Right).Kind = lkInt) And
                  ((TASTLiteralExpr(Bin.Right).Value = '') Or
                  (TASTLiteralExpr(Bin.Right).Value[1] <> '-')) Then
                 RightStr := 'UInt64(' + RightStr + ')'
               Else If (TgtT = 'UInt64') And (Bin.Left is TASTLiteralExpr) And
                       (TASTLiteralExpr(Bin.Left).Kind = lkInt) And
                       ((TASTLiteralExpr(Bin.Left).Value = '') Or
                       (TASTLiteralExpr(Bin.Left).Value[1] <> '-')) Then
                 LeftStr := 'UInt64(' + LeftStr + ')';
               Result := Format('(%s %s %s)', [LeftStr, Bin.Op, RightStr]);
             End
      Else If FOverflowChecks And (Not FInConstExpr) And
              ((Bin.Op = '+') Or (Bin.Op = '-') Or (Bin.Op = '*')) Then
             Begin
               TgtT := ResolveIntArithTag(GetExprTypeName(Bin.Left), GetExprTypeName(Bin.Right));
               If TgtT <> '' Then
                 Begin
                   If Bin.Op = '+' Then SrcT := 'Add'
                   Else If Bin.Op = '-' Then SrcT := 'Sub'
                   Else SrcT := 'Mul';
                   Result := Format('DelSafeChk%s_%s(%s, %s)', [SrcT, TgtT, EmitExpr(Bin.Left), EmitExpr(Bin.Right)]);
                 End
               Else
                 Result := Format('(%s %s %s)', [EmitExpr(Bin.Left), Bin.Op, EmitExpr(Bin.Right)]);
             End
      Else
        Result := Format('(%s %s %s)', [EmitExpr(Bin.Left), Bin.Op, EmitExpr(Bin
                  .Right)]);
      Exit;
    End;

  If Expr is TASTUnaryExpr Then
    Begin
      Un := TASTUnaryExpr(Expr);
      If Un.Op = '?' Then
        Begin
          TargetT := ResolveAliasType(GetExprTypeName(Un.Expr));
          TargetStr := Format('_delsafe_try_%d_%d', [Un.Line, Un.Col]);
          Emit(Format('%s := %s;', [TargetStr, EmitExpr(Un.Expr)]));
          RetT := '';
          If Assigned(FCurrentFunc) Then RetT := ResolveAliasType(FCurrentFunc.
                                                 ReturnType);

          If Pos('Result', TargetT) = 1 Then
            Begin
              SplitResultTypes(TargetT, ValF, ErrF);
              OpTyped := IsTypedResult(TargetT, ValF, ErrF);
              RetTyped := (RetT <> '') And IsTypedResult(RetT, RetValF, RetErrF)
              ;
              Emit(Format('if %s.is_err then', [TargetStr]));
              Emit('begin');
              IncIndent;
              If FActiveDefers.Count > 0 Then EmitActiveDefers(0);
              If Not OpTyped And Not RetTyped Then
                Emit(Format('Exit(%s);', [TargetStr]))
              Else If OpTyped And RetTyped Then
                     Begin
                       MTag := MangleTypeTag(ValF) + '__' + MangleTypeTag(ErrF);
                       RetMTag := MangleTypeTag(RetValF) + '__' + MangleTypeTag(
                                  RetErrF);
                       If MTag = RetMTag Then
                         Emit(Format('Exit(%s);', [TargetStr]))
                       Else
                         Emit(Format('Exit(DelSafeErr_%s(%s.error));', [RetMTag,
                              TargetStr]));
                     End
              Else If (Not OpTyped) And RetTyped Then
                     Begin
                       RetMTag := MangleTypeTag(RetValF) + '__' + MangleTypeTag(
                                  RetErrF);
                       If ResolveAliasType(ErrF) = 'String' Then
                         ErrValExpr := TargetStr + '.err_str'
                       Else
                         ErrValExpr := Format('%s(%s.error)', [EmitTypeRef(ErrF)
                                       , TargetStr]);
                       Emit(Format('Exit(DelSafeErr_%s(%s));', [RetMTag,
                            ErrValExpr]));
                     End
              Else
                Begin
                  If ResolveAliasType(ErrF) = 'String' Then
                    Emit(Format('Exit(DelSafeErr(%s.error));', [TargetStr]))
                  Else
                    Emit(Format('Exit(DelSafeErr(Integer(%s.error)));', [
                         TargetStr]));
                End;
              DecIndent;
              Emit('end;');
              If OpTyped Then
                Result := TargetStr + '.value'
              Else
                Result := EmitMonadFieldExtract(TargetStr, ValF, 'value',
                          'str_val');
            End
          Else If IsValueOptionType(TargetT) Then
                 Begin
                   OpTyped := IsTypedValueOption(TargetT, ValF);
                   If Not OpTyped Then ValF := SafeUnwrapGeneric(TargetT,
                                               'Option');
                   RetTyped := (RetT <> '') And IsTypedValueOption(RetT, RetValF
                               );
                   Emit(Format('if %s.is_none then', [TargetStr]));
                   Emit('begin');
                   IncIndent;
                   If FActiveDefers.Count > 0 Then EmitActiveDefers(0);
                   If RetTyped Then
                     Emit(Format('Exit(DelSafeNone_%s());', [MangleTypeTag(
                          RetValF)]))
                   Else If (RetT = '') Or IsValueOptionType(RetT) Then
                          Emit('Exit(DelSafeNone());')
                   Else
                     Emit('Exit(nil);');
                   DecIndent;
                   Emit('end;');
                   If OpTyped Then
                     Result := TargetStr + '.value'
                   Else
                     Result := EmitMonadFieldExtract(TargetStr, ValF, 'num_val',
                               'str_val');
                 End
          Else
            Begin
              RetTyped := (RetT <> '') And IsTypedValueOption(RetT, RetValF);
              Emit(Format('if %s = nil then', [TargetStr]));
              Emit('begin');
              IncIndent;
              If FActiveDefers.Count > 0 Then EmitActiveDefers(0);
              If RetTyped Then
                Emit(Format('Exit(DelSafeNone_%s());', [MangleTypeTag(RetValF)]))
              Else
                Emit('Exit(nil);');
              DecIndent;
              Emit('end;');
              Result := TargetStr;
            End;
          Exit;
        End;
      If Un.Op = '@' Then
        Begin
          If (Un.Expr is TASTIdentifierExpr) And Assigned(FindFunction(TASTIdentifierExpr(Un.Expr).Name)) Then
            Begin
              If Pos('cfn(', ResolveAliasType(TASTIdentifierExpr(Un.Expr).ResolvedFnType)) = 1 Then
                Result := Format('TDelSafeCFn_%s(@%s)', [
                  RegisterCFnType(ResolveAliasType(TASTIdentifierExpr(Un.Expr).ResolvedFnType)),
                  TASTIdentifierExpr(Un.Expr).Name])
              Else
                Result := 'Pointer(@' + TASTIdentifierExpr(Un.Expr).Name + ')';
            End
          Else
            Result := '(@' + EmitExpr(Un.Expr) + ')';
        End
      Else If Un.Op = '^' Then
             Result := EmitExpr(Un.Expr) + '^'
      Else
        Result := Format('(%s %s)', [Un.Op, EmitExpr(Un.Expr)]);
      Exit;
    End;

  If Expr is TASTCastExpr Then
    Begin
      CastExpr := TASTCastExpr(Expr);
      SrcT := ResolveAliasType(GetExprTypeName(CastExpr.Expr));
      TgtT := ResolveAliasType(CastExpr.TargetType);
      TargetStr := EmitExpr(CastExpr.Expr);
      If Pos('cfn(', TgtT) = 1 Then
        Begin
          If IsIntegerType(SrcT) Then
            Result := EmitTypeRef(TgtT) + '(Pointer(PtrUInt(' + TargetStr + ')))'
          Else
            Result := EmitTypeRef(TgtT) + '(Pointer(' + TargetStr + '))';
        End
      Else If Pos('cfn(', SrcT) = 1 Then
        Begin
          If IsIntegerType(TgtT) Then
            Result := EmitTypeRef(TgtT) + '(PtrUInt(Pointer(' + TargetStr + ')))'
          Else If (Pos('^', TgtT) = 1) Or (TgtT = 'Pointer') Or (TgtT = 'CStr') Then
            Result := EmitTypeRef(TgtT) + '(Pointer(' + TargetStr + '))'
          Else
            Result := EmitTypeRef(TgtT) + '(' + TargetStr + ')';
        End
      Else If (Pos('^', TgtT) = 1) Or (TgtT = 'Pointer') Or (TgtT = 'CStr') Then
        Begin
          If IsIntegerType(SrcT) Then
            Result := EmitTypeRef(TgtT) + '(PtrUInt(' + TargetStr + '))'
          Else
            Result := EmitTypeRef(TgtT) + '(' + TargetStr + ')';
        End
      Else If IsIntegerType(TgtT) And ((Pos('^', SrcT) = 1) Or (SrcT = 'Pointer') Or (SrcT = 'CStr')) Then
        Result := EmitTypeRef(TgtT) + '(PtrUInt(' + TargetStr + '))'
      Else If IsIntegerType(TgtT) And ((SrcT = 'Float32') Or (SrcT = 'Float64') Or (SrcT = 'FloatLiteral')) Then
        Result := EmitTypeRef(TgtT) + '(Trunc(' + TargetStr + '))'
      Else If (TgtT = 'Char') And IsIntegerType(SrcT) Then
        Begin
          If FFreestanding Then
            Result := 'Char(Byte(' + TargetStr + '))'
          Else
            Result := 'Chr(' + TargetStr + ')';
        End
      Else If IsIntegerType(TgtT) And (SrcT = 'Char') Then
        Result := EmitTypeRef(TgtT) + '(Ord(' + TargetStr + '))'
      Else
        Result := EmitTypeRef(TgtT) + '(' + TargetStr + ')';
      Exit;
    End;

  If Expr is TASTAwaitExpr Then
    Begin
      TargetT := ResolveAliasType(GetExprTypeName(TASTAwaitExpr(Expr).Expr));
      If (Copy(TargetT, 1, 5) = 'Task<') And (TargetT[Length(TargetT)] = '>')
        Then
        ValF := Trim(Copy(TargetT, 6, Length(TargetT) - 6))
      Else
        ValF := TASTAwaitExpr(Expr).ResolvedInnerType;
      If ValF = '' Then ValF := 'Void';
      MTag := RegisterTaskType('Task<' + ValF + '>');
      Result := Format('DelSafeAwaitTask_%s(%s)', [MTag, EmitExpr(TASTAwaitExpr(
                Expr).Expr)]);
      Exit;
    End;

  If Expr is TASTSpawnExpr Then
    Begin
      RegisterSpawn(TASTSpawnExpr(Expr));
      If TASTSpawnExpr(Expr).ResolvedTaskType <> '' Then
        RegisterTaskType(TASTSpawnExpr(Expr).ResolvedTaskType);
      ArgsStr := '';
      For I := 0 To TASTSpawnExpr(Expr).CaptureNames.Count - 1 Do
        Begin
          If I > 0 Then ArgsStr := ArgsStr + ', ';
          If (I < TASTSpawnExpr(Expr).CaptureExprs.Count) And Assigned(TASTSpawnExpr(Expr).CaptureExprs[I]) Then
            ArgsStr := ArgsStr + EmitExpr(TASTExpr(TASTSpawnExpr(Expr).CaptureExprs[I]))
          Else
            ArgsStr := ArgsStr + EscapePasIdent(TASTSpawnExpr(Expr).CaptureNames[I]);
        End;
      Result := Format('__delsafe_spawn_%d(%s)', [TASTSpawnExpr(Expr).SpawnId,
                ArgsStr]);
      Exit;
    End;

  If Expr is TASTIndexExpr Then
    Begin
      Idx := TASTIndexExpr(Expr);
      If Idx.Target is TASTSetLiteralExpr Then
        Begin
          ValF := ResolveAliasType(GetExprTypeName(Idx));
          If ValF = '' Then ValF := 'Int32';
          ArgsStr := '';
          For I := 0 To TASTSetLiteralExpr(Idx.Target).Elements.Count - 1 Do
            Begin
              If I > 0 Then ArgsStr := ArgsStr + ', ';
              ArgsStr := ArgsStr + EmitExpr(TASTExpr(TASTSetLiteralExpr(Idx.
                         Target).Elements[I]));
            End;
          TargetStr := EmitTypeRef('array of ' + ValF);
          Result := Format('%s.Create(%s)[%s]', [TargetStr, ArgsStr, EmitExpr(
                    TASTExpr(Idx.Indices[0]))]);
          Exit;
        End;
      TargetT := ResolveAliasType(GetExprTypeName(Idx.Target));
      If IsSpanType(TargetT, ValF) Then
        Begin
          MTag := RegisterSpanType(TargetT);
          Result := Format('DelSafeSpanAt_%s(%s, PtrUInt(%s), PChar(%s#0), %d)^',
            [MTag, EmitExpr(Idx.Target), EmitExpr(TASTExpr(Idx.Indices[0])),
             EscapePascalString(FModule.Name), Idx.Line]);
          Exit;
        End;
      If TargetT = 'String' Then
        Begin
          Result := Format('%s[(%s) + 1]', [EmitExpr(Idx.Target), EmitExpr(
                    TASTExpr(Idx.Indices[0]))]);
          Exit;
        End;
      If TargetT = 'CStr' Then
        Begin
          Result := Format('%s[%s]', [EmitExpr(Idx.Target), EmitExpr(
                    TASTExpr(Idx.Indices[0]))]);
          Exit;
        End;
      If IsMapType(TargetT, KeyT, ValT) Then
        Begin
          Result := Format('DelSafeMapGet_%s(%s, %s)', [MapTag(KeyT, ValT),
                    EmitExpr(Idx.Target), EmitExpr(TASTExpr(Idx.Indices[0]))]);
          Exit;
        End;
      TargetStr := EmitExpr(Idx.Target);
      ArgsStr := '';
      For I := 0 To Idx.Indices.Count - 1 Do
        Begin
          If I > 0 Then ArgsStr := ArgsStr + ', ';
          ArgsStr := ArgsStr + EmitExpr(TASTExpr(Idx.Indices[I]));
        End;
      Result := Format('%s[%s]', [TargetStr, ArgsStr]);
      Exit;
    End;

  If Expr is TASTSetLiteralExpr Then
    Begin
      SetLit := TASTSetLiteralExpr(Expr);
      ArgsStr := '';
      For I := 0 To SetLit.Elements.Count - 1 Do
        Begin
          If I > 0 Then ArgsStr := ArgsStr + ', ';
          ArgsStr := ArgsStr + EmitExpr(TASTExpr(SetLit.Elements[I]));
        End;
      Result := Format('[%s]', [ArgsStr]);
      Exit;
    End;

  If Expr is TASTMapLiteralExpr Then
    Begin
      TargetStr := Format('_delsafe_mlit_%d_%d', [Expr.Line, Expr.Col]);
      EmitMapLiteralAssign(TargetStr, GetExprTypeName(Expr), TASTMapLiteralExpr(

                                                                            Expr
      ));
      Result := TargetStr;
      Exit;
    End;

  If Expr is TASTCallExpr Then
    Begin
      Call := TASTCallExpr(Expr);
      If Call.IsIndirectCall Then
        Begin
          If Assigned(Call.CalleeExpr) Then
            TargetStr := EmitExpr(Call.CalleeExpr)
          Else
            TargetStr := Call.Callee;
          ArgsStr := '';
          For I := 0 To Call.Args.Count - 1 Do
            Begin
              If I > 0 Then ArgsStr := ArgsStr + ', ';
              ArgsStr := ArgsStr + EmitExpr(TASTCallArg(Call.Args[I]).Expr);
            End;
          If Pos('cfn(', Call.IndirectFnType) = 1 Then
            Begin
              RegisterCFnType(Call.IndirectFnType);
              Result := Format('%s(%s)', [TargetStr, ArgsStr]);
            End
          Else If ArgsStr <> '' Then
            Result := Format('DelSafeCallFn_%s(%s, %s)', [FnTypeTag(Call.
                      IndirectFnType), TargetStr, ArgsStr])
          Else
            Result := Format('DelSafeCallFn_%s(%s)', [FnTypeTag(Call.
                      IndirectFnType), TargetStr]);
          Exit;
        End;

      If Call.IsPascalMethodCall And (Call.Args.Count >= 1) Then
        Begin
          ArgsStr := '';
          For I := 1 To Call.Args.Count - 1 Do
            Begin
              ArgsStr := ArgsStr + EmitExpr(TASTCallArg(Call.Args[I]).Expr);
              If I < Call.Args.Count - 1 Then
                ArgsStr := ArgsStr + ', ';
            End;
          Result := EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '.' + Call.Callee + '(' + ArgsStr + ')';
          Exit;
        End;

      If Call.IsPascalClassCall Or (Call.PascalQualifier <> '') Then
        Begin
          ArgsStr := '';
          For I := 0 To Call.Args.Count - 1 Do
            Begin
              ArgsStr := ArgsStr + EmitExpr(TASTCallArg(Call.Args[I]).Expr);
              If I < Call.Args.Count - 1 Then
                ArgsStr := ArgsStr + ', ';
            End;
          Result := Call.PascalQualifier + '.' + Call.Callee + '(' + ArgsStr + ')';
          Exit;
        End;

      If Not IsUserOverridingFunc(FindFunction(Call.Callee)) Then
        Begin
      // PrintLn / Print translates to WriteLn / Write or Format(...)
      If (Call.Callee = 'PrintLn') Or (Call.Callee = 'Print') Then
        Begin
          If Call.Args.Count = 1 Then
            Begin
              If Call.Callee = 'PrintLn' Then
                Result := 'WriteLn(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr)
                          + ')'
              Else
                Result := 'Write(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) +
                          ')';
            End
          Else
            Begin
              ArgsStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', [';
              For I := 1 To Call.Args.Count - 1 Do
                Begin
                  ArgsStr := ArgsStr + EmitExpr(TASTCallArg(Call.Args[I]).Expr);
                  If I < Call.Args.Count - 1 Then
                    ArgsStr := ArgsStr + ', ';
                End;
              ArgsStr := ArgsStr + ']';
              If Call.Callee = 'PrintLn' Then
                Result := 'WriteLn(Format(' + ArgsStr + '))'
              Else
                Result := 'Write(Format(' + ArgsStr + '))';
            End;
          Exit;
        End;

      If (Call.Callee = 'Float64') And (Call.Args.Count = 1) Then
        Begin
          Result := 'Double(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
          Exit;
        End;

      If (Call.Callee = 'Float32') And (Call.Args.Count = 1) Then
        Begin
          Result := 'Single(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
          Exit;
        End;

      // Ok, Err, and Some constructors
      If Call.Callee = 'Ok' Then
        Begin
          MTag := Call.ResolvedMonadType;
          If MTag = '' Then MTag := GetExprTypeName(Call);
          If IsTypedResult(MTag, ValF, ErrF) Then
            Begin
              MTag := MangleTypeTag(ValF) + '__' + MangleTypeTag(ErrF);
              Result := Format('DelSafeOk_%s(%s)', [MTag, EmitExpr(TASTCallArg(
                        Call.Args[0]).Expr)]);
            End
          Else
            Begin
              TargetT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[
                         0]).Expr));
              If TargetT = 'Char' Then
                Result := 'DelSafeOk(Ord(' + EmitExpr(TASTCallArg(Call.Args[0]).
                          Expr) + '))'
              Else
                Result := 'DelSafeOk(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr)
                          + ')';
            End;
          Exit;
        End;

      If Call.Callee = 'Err' Then
        Begin
          MTag := Call.ResolvedMonadType;
          If MTag = '' Then MTag := GetExprTypeName(Call);
          If IsTypedResult(MTag, ValF, ErrF) Then
            Begin
              MTag := MangleTypeTag(ValF) + '__' + MangleTypeTag(ErrF);
              Result := Format('DelSafeErr_%s(%s)', [MTag, EmitExpr(TASTCallArg(
                        Call.Args[0]).Expr)]);
            End
          Else
            Begin
              TargetT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[
                         0]).Expr));
              If TargetT = 'String' Then
                Result := 'DelSafeErr(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr
                          ) + ')'
              Else
                Result := 'DelSafeErr(Integer(' + EmitExpr(TASTCallArg(Call.Args[
                          0]).Expr) + '))';
            End;
          Exit;
        End;

      If Call.Callee = 'Some' Then
        Begin
          If IsPointerTarget(TASTCallArg(Call.Args[0]).Expr) Then
            Result := EmitExpr(TASTCallArg(Call.Args[0]).Expr)
          Else
            Begin
              MTag := Call.ResolvedMonadType;
              If MTag = '' Then
                MTag := 'Option<' + ResolveAliasType(GetExprTypeName(TASTCallArg
                        (Call.Args[0]).Expr)) + '>';
              If IsTypedValueOption(MTag, ValF) Then
                Result := Format('DelSafeSome_%s(%s)', [MangleTypeTag(ValF),
                          EmitExpr(TASTCallArg(Call.Args[0]).Expr)])
              Else
                Begin
                  TargetT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.
                             Args[0]).Expr));
                  If TargetT = 'Char' Then
                    Result := 'DelSafeSome(Ord(' + EmitExpr(TASTCallArg(Call.Args
                              [0]).Expr) + '))'
                  Else
                    Result := 'DelSafeSome(' + EmitExpr(TASTCallArg(Call.Args[0])
                              .Expr) + ')';
                End;
            End;
          Exit;
        End;

      If Call.Callee = 'Box' Then
        Begin
          Result := 'DelSafeBox(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) +
                    ')';
          Exit;
        End;

      If Call.Callee = '__InterpToStr' Then
        Begin
          Result := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
          Exit;
        End;

      If Call.Callee = 'CharToStr' Then
        Begin
          Result := 'String(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
          Exit;
        End;

      If SameText(Call.Callee, 'Length') Or SameText(Call.Callee, 'Count') Then
        Begin
          If IsMapType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr), KeyT,
             ValT) Then
            Result := EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '.count'
          Else If IsSpanType(ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr)), ValF) Then
            Result := Format('Int32((%s).len)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr)])
          Else
            Begin
              TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
              Result := 'Int32(Length(' + TargetStr + '))';
            End;
          Exit;
        End;

      If SameText(Call.Callee, 'Default') Then
        Begin
          TargetT := TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name;
          Result := 'Default(' + EmitTypeRef(TargetT) + ')';
          Exit;
        End;

      If SameText(Call.Callee, 'Contains') Then
        Begin
          TargetT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).
                     Expr));
          If TargetT = 'String' Then
            Result := Format('DelSafeStrContains(%s, %s)', [EmitExpr(TASTCallArg(
                      Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).
                      Expr)])
          Else
            Begin
              IsMapType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr), KeyT,
              ValT);
              Result := Format('DelSafeMapContains_%s(%s, %s)', [MapTag(KeyT,
                        ValT), EmitExpr(TASTCallArg(Call.Args[0]).Expr),
                        EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
            End;
          Exit;
        End;

      If SameText(Call.Callee, 'Trim') Then
        Begin
          Result := Format('DelSafeStrTrim(%s)', [EmitExpr(TASTCallArg(Call.Args[
                    0]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'UpperCase') Then
        Begin
          Result := Format('DelSafeUpperCase(%s)', [EmitExpr(TASTCallArg(Call.
                    Args[0]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'LowerCase') Then
        Begin
          Result := Format('DelSafeLowerCase(%s)', [EmitExpr(TASTCallArg(Call.
                    Args[0]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'StartsWith') Then
        Begin
          Result := Format('DelSafeStartsWith(%s, %s)', [EmitExpr(TASTCallArg(
                    Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr
                    )]);
          Exit;
        End;

      If SameText(Call.Callee, 'EndsWith') Then
        Begin
          Result := Format('DelSafeEndsWith(%s, %s)', [EmitExpr(TASTCallArg(Call.
                    Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'IndexOf') Then
        Begin
          Result := Format('DelSafeIndexOf(%s, %s)', [EmitExpr(TASTCallArg(Call.
                    Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'Replace') Then
        Begin
          Result := Format('DelSafeStrReplace(%s, %s, %s)', [EmitExpr(TASTCallArg
                    (Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).
                    Expr), EmitExpr(TASTCallArg(Call.Args[2]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'Split') Then
        Begin
          Result := Format('DelSafeStrSplit(%s, %s)', [EmitExpr(TASTCallArg(Call.
                    Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'Join') Then
        Begin
          Result := Format('DelSafeStrJoin(%s, %s)', [EmitExpr(TASTCallArg(Call.
                    Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'PadLeft') Or SameText(Call.Callee, 'PadRight')
        Then
        Begin
          If Call.Args.Count = 2 Then
            TargetStr := ''' '''
          Else
            Begin
              TargetT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[
                         2]).Expr));
              If TargetT = 'Char' Then
                TargetStr := 'String(' + EmitExpr(TASTCallArg(Call.Args[2]).Expr
                             ) + ')'
              Else
                TargetStr := EmitExpr(TASTCallArg(Call.Args[2]).Expr);
            End;
          If SameText(Call.Callee, 'PadLeft') Then
            Result := Format('DelSafePadLeft(%s, %s, %s)', [EmitExpr(TASTCallArg(
                      Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).
                      Expr), TargetStr])
          Else
            Result := Format('DelSafePadRight(%s, %s, %s)', [EmitExpr(TASTCallArg
                      (Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).
                      Expr), TargetStr]);
          Exit;
        End;

      If SameText(Call.Callee, 'RepeatStr') Then
        Begin
          Result := Format('DelSafeRepeatStr(%s, %s)', [EmitExpr(TASTCallArg(Call
                    .Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'Sqrt') Then
        Begin
          Result := 'System.Sqrt(Double(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + '))';
          Exit;
        End;

      If SameText(Call.Callee, 'Floor') Then
        Begin
          Result := 'Double(Math.Floor(Double(' + EmitExpr(TASTCallArg(Call.Args
                    [0]).Expr) + ')))';
          Exit;
        End;

      If SameText(Call.Callee, 'Ceil') Then
        Begin
          Result := 'Double(Math.Ceil(Double(' + EmitExpr(TASTCallArg(Call.Args[
                    0]).Expr) + ')))';
          Exit;
        End;

      If SameText(Call.Callee, 'Round') Then
        Begin
          Result := 'DelSafeRound(Double(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + '))';
          Exit;
        End;

      If SameText(Call.Callee, 'Pow') Then
        Begin
          Result := Format('Math.Power(Double(%s), Double(%s))', [EmitExpr(
                    TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.
                    Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'Exp') Then
        Begin
          Result := 'System.Exp(Double(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + '))';
          Exit;
        End;

      If SameText(Call.Callee, 'Log') Then
        Begin
          Result := 'System.Ln(Double(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + '))';
          Exit;
        End;

      If SameText(Call.Callee, 'Sin') Then
        Begin
          Result := 'System.Sin(Double(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + '))';
          Exit;
        End;

      If SameText(Call.Callee, 'Cos') Then
        Begin
          Result := 'System.Cos(Double(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + '))';
          Exit;
        End;

      If SameText(Call.Callee, 'Tan') Then
        Begin
          Result := 'Math.Tan(Double(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr
                    ) + '))';
          Exit;
        End;

      If SameText(Call.Callee, 'Atan2') Then
        Begin
          Result := Format('Math.ArcTan2(Double(%s), Double(%s))', [EmitExpr(
                    TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.
                    Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'RandomInt') Then
        Begin
          Result := Format('DelSafeRandomInt(%s, %s)', [EmitExpr(TASTCallArg(Call
                    .Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'RandomFloat') Then
        Begin
          Result := 'DelSafeRandomFloat()';
          Exit;
        End;

      If SameText(Call.Callee, 'Abs') Then
        Begin
          Result := 'System.Abs(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) +
                    ')';
          Exit;
        End;

      If SameText(Call.Callee, 'Min') Then
        Begin
          TargetT := ResolveAliasType(GetExprTypeName(Call));
          If TargetT = '' Then TargetT := 'Int32';
          Result := Format('specialize DelSafeMin<%s>(%s, %s)', [EmitTypeRef(
                    TargetT), EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr
                    (TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'Max') Then
        Begin
          TargetT := ResolveAliasType(GetExprTypeName(Call));
          If TargetT = '' Then TargetT := 'Int32';
          Result := Format('specialize DelSafeMax<%s>(%s, %s)', [EmitTypeRef(
                    TargetT), EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr
                    (TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'Clamp') Then
        Begin
          TargetT := ResolveAliasType(GetExprTypeName(Call));
          If TargetT = '' Then TargetT := 'Int32';
          Result := Format('specialize DelSafeClamp<%s>(%s, %s, %s)', [
                    EmitTypeRef(TargetT), EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr), EmitExpr(
                    TASTCallArg(Call.Args[2]).Expr)]);
          Exit;
        End;

      If (SameText(Call.Callee, 'WrappingAdd') Or SameText(Call.Callee, 'WrappingSub') Or SameText(Call.Callee, 'WrappingMul')) And (Call.Args.Count = 2) Then
        Begin
          TargetT := ResolveIntArithTag(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr),
                                        GetExprTypeName(TASTCallArg(Call.Args[1]).Expr));
          If TargetT = '' Then TargetT := 'Int32';
          If SameText(Call.Callee, 'WrappingAdd') Then SrcT := 'Add'
          Else If SameText(Call.Callee, 'WrappingSub') Then SrcT := 'Sub'
          Else SrcT := 'Mul';
          Result := Format('DelSafeWrap%s_%s(%s, %s)', [SrcT, TargetT,
            EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'Remove') Then
        Begin
          IsMapType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr), KeyT, ValT)
          ;
          Result := Format('DelSafeMapRemove_%s(%s, %s)', [MapTag(KeyT, ValT),
                    EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(
                    TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'SetLength') Then
        Begin
          Result := Format('SetLength(%s, %s)', [EmitExpr(TASTCallArg(Call.Args[
                    0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'Push') Then
        Begin
          TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
          Result := Format(

                  'begin SetLength(%s, Length(%s) + 1); %s[High(%s)] := %s; end'
                    ,
                    [TargetStr, TargetStr, TargetStr, TargetStr, EmitExpr(
                    TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'Pop') Then
        Begin
          TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
          TargetT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).
                     Expr));
          ValF := 'Int32';
          If Pos('array of ', TargetT) = 1 Then
            ValF := ResolveAliasType(Trim(Copy(TargetT, 10, Length(TargetT))))
          Else If Assigned(FModule) Then
                 For I := 0 To FModule.Types.Count - 1 Do
                   If (FModule.Types[I] is TASTArrayDecl) And SameText(
                      TASTArrayDecl(FModule.Types[I]).Name, TargetT) Then
                     ValF := ResolveAliasType(TASTArrayDecl(FModule.Types[I]).
                             ElemType);
          Result := Format('DelSafeDynPop_%s(%s)', [ValF, TargetStr]);
          Exit;
        End;

      If SameText(Call.Callee, 'Delete') Then
        Begin
          Result := Format('System.Delete(%s, %s, 1)', [EmitExpr(TASTCallArg(
                    Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr
                    )]);
          Exit;
        End;

      If SameText(Call.Callee, 'Insert') Then
        Begin
          Result := Format('System.Insert(%s, %s, %s)', [EmitExpr(TASTCallArg(
                    Call.Args[2]).Expr), EmitExpr(TASTCallArg(Call.Args[0]).Expr
                    ), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'Slice') Then
        Begin
          Result := Format('System.Copy(%s, %s, %s)', [EmitExpr(TASTCallArg(Call
                    .Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr),
                    EmitExpr(TASTCallArg(Call.Args[2]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'Clear') Then
        Begin
          TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
          If IsMapType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr), KeyT,
             ValT) Then
            Result := Format('%s.count := 0', [TargetStr])
          Else
            Result := Format('SetLength(%s, 0)', [TargetStr]);
          Exit;
        End;

      If SameText(Call.Callee, 'Free') Or SameText(Call.Callee, 'Dispose') Then
        Begin
          TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
          TargetT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).
                     Expr));
          IsWild := (TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr) Or
                    (TASTCallArg(Call.Args[0]).Expr is TASTMemberAccessExpr);
          If IsDynamicArrayType(TargetT) Then
            Result := Format('SetLength(%s, 0)', [TargetStr])
          Else If IsMapType(TargetT, KeyT, ValT) Then
                 Result := Format(
                           'begin SetLength(%s.entries, 0); %s.count := 0; end',
                           [TargetStr, TargetStr])
          Else If SameText(TargetT, 'Pointer') Then
                 Begin
                   If IsWild Then
                     Result := Format(

                'begin if %s <> nil then begin FreeMem(%s); %s := nil; end; end'
                               , [TargetStr, TargetStr, TargetStr])
                   Else
                     Result := Format('FreeMem(%s)', [TargetStr]);
                 End
          Else
            Begin
              ArgsStr := '';
              If Pos('Box<', TargetT) = 1 Then
                Begin
                  ValF := Trim(Copy(TargetT, 5, Length(TargetT) - 5));
                  If FindDropFunc(ValF) <> Nil Then
                    ArgsStr := Format('%s(%s^); ', [FindDropFunc(ValF).Name,
                               TargetStr]);
                End;
              If IsWild Then
                Result := Format(

              'begin if %s <> nil then begin %sDispose(%s); %s := nil; end; end'
                          , [TargetStr, ArgsStr, TargetStr, TargetStr])
              Else
                Result := Format('Dispose(%s)', [TargetStr]);
            End;
          Exit;
        End;

      If SameText(Call.Callee, 'Inc') Or SameText(Call.Callee, 'Dec') Then
        Begin
          If Call.Args.Count = 2 Then
            Result := Format('%s(%s, %s)', [Call.Callee, EmitExpr(TASTCallArg(
                      Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).
                      Expr)])
          Else
            Result := Format('%s(%s)', [Call.Callee, EmitExpr(TASTCallArg(Call.
                      Args[0]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'Ord') Then
        Begin
          Result := 'Int32(Ord(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) +
                    '))';
          Exit;
        End;

      If SameText(Call.Callee, 'Chr') Then
        Begin
          If FFreestanding Then
            Result := 'Char(Byte(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))'
          Else
            Result := 'Chr(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
          Exit;
        End;

      If SameText(Call.Callee, 'SizeOf') Then
        Begin
          If (TASTCallArg(Call.Args[0]).Expr is TASTIdentifierExpr) And
             IsTypeIdentifier(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr)
             .Name) Then
            Result := EmitSizeOfTypeExpr(TASTIdentifierExpr(
                      TASTCallArg(Call.Args[0]).Expr).Name)
          Else
            Result := 'Int32(SizeOf(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr)
                      + '))';
          Exit;
        End;

      If SameText(Call.Callee, 'AlignOf') Then
        Begin
          If Call.GenericArgs.Count = 1 Then
            TargetT := Call.GenericArgs[0]
          Else
            TargetT := TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name;
          SrcT := ResolveAliasType(TargetT);
          While (Pos('array[', LowerCase(SrcT)) = 1) And (Pos('] of ', LowerCase(SrcT)) > 0) Do
            SrcT := ResolveAliasType(Trim(Copy(SrcT, Pos('] of ', LowerCase(SrcT)) + 5, Length(SrcT))));
          Rec := Nil;
          If Assigned(FModule) Then
            For I := 0 To FModule.Types.Count - 1 Do
              If (FModule.Types[I] is TASTRecordDecl) And SameText(TASTRecordDecl(FModule.Types[I]).Name, SrcT) Then
                Begin
                  Rec := TASTRecordDecl(FModule.Types[I]);
                  Break;
                End;
          If Assigned(Rec) And (Rec.IsPacked Or (Rec.AlignBytes > 0)) Then
            Begin
              I := ComputeRecordNaturalAlign(Rec);
              If Rec.AlignBytes > I Then I := Rec.AlignBytes;
              Result := Format('PtrUInt(%d)', [I]);
            End
          Else
            Begin
              MTag := RegisterAlignProbe(SrcT);
              Result := Format('PtrUInt(@PDelSafeAlignProbe_%s(nil)^._v)', [MTag]);
            End;
          Exit;
        End;

      If SameText(Call.Callee, 'OffsetOf') Then
        Begin
          TargetT := ResolveAliasType(TASTIdentifierExpr(TASTCallArg(Call.Args[0]).Expr).Name);
          ValF := TASTIdentifierExpr(TASTCallArg(Call.Args[1]).Expr).Name;
          If Assigned(FModule) Then
            For I := 0 To FModule.Types.Count - 1 Do
              If (FModule.Types[I] is TASTRecordDecl) And SameText(TASTRecordDecl(FModule.Types[I]).Name, TargetT) Then
                Begin
                  Rec := TASTRecordDecl(FModule.Types[I]);
                  TargetT := Rec.Name;
                  For J := 0 To Rec.Fields.Count - 1 Do
                    If SameText(TASTRecordField(Rec.Fields[J]).Name, ValF) Then
                      Begin
                        ValF := TASTRecordField(Rec.Fields[J]).Name;
                        Break;
                      End;
                  Break;
                End;
          Result := Format('PtrUInt(@P%s(nil)^.%s)', [TargetT, ValF]);
          Exit;
        End;

      If SameText(Call.Callee, 'SpanFromPtr') And (Call.GenericArgs.Count = 1) Then
        Begin
          ValF := ResolveAliasType(Call.GenericArgs[0]);
          MTag := RegisterSpanType('Span<' + ValF + '>');
          Result := Format('DelSafeMakeSpan_%s(PDelSafeSpanElem_%s(%s), PtrUInt(%s))',
            [MTag, MTag, EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If (SameText(Call.Callee, 'SpanFromArray') Or SameText(Call.Callee, 'AsSpan') Or SameText(Call.Callee, 'AsReadOnlySpan')) And (Call.Args.Count >= 1) Then
        Begin
          SrcT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
          If SameText(Call.Callee, 'AsReadOnlySpan') And IsSpanType(SrcT, ValF) Then
            Begin
              RegisterSpanType(SrcT);
              Exit(EmitExpr(TASTCallArg(Call.Args[0]).Expr));
            End;
          If SameText(Call.Callee, 'AsReadOnlySpan') And (SrcT = 'String') Then
            Begin
              MTag := RegisterSpanType('Span<UInt8>');
              TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
              Result := Format('DelSafeMakeSpan_%s(PDelSafeSpanElem_%s(PAnsiChar(%s)), PtrUInt(Length(%s)))',
                [MTag, MTag, TargetStr, TargetStr]);
              Exit;
            End;
          ValF := GetCollectionElemType(TASTCallArg(Call.Args[0]).Expr);
          MTag := RegisterSpanType('Span<' + ValF + '>');
          TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
          If IsDynamicArrayType(SrcT) Then
            Result := Format('DelSafeMakeSpan_%s(PDelSafeSpanElem_%s(Pointer(%s)), PtrUInt(Length(%s)))',
              [MTag, MTag, TargetStr, TargetStr])
          Else
            Result := Format('DelSafeMakeSpan_%s(@((%s)[0]), PtrUInt(Length(%s)))',
              [MTag, TargetStr, TargetStr]);
          Exit;
        End;

      If SameText(Call.Callee, 'AsBytes') And (Call.Args.Count = 1) And
         (ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr)) = 'String') Then
        Begin
          MTag := RegisterSpanType('Span<UInt8>');
          TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
          Result := Format('DelSafeMakeSpan_%s(PDelSafeSpanElem_%s(PAnsiChar(%s)), PtrUInt(Length(%s)))',
            [MTag, MTag, TargetStr, TargetStr]);
          Exit;
        End;

      If SameText(Call.Callee, 'SubSpan') And (Call.Args.Count = 3) Then
        Begin
          SrcT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).Expr));
          MTag := RegisterSpanType(SrcT);
          Result := Format('DelSafeSubSpan_%s(%s, Int64(%s), Int64(%s), PChar(%s#0), %d)',
            [MTag, EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr),
             EmitExpr(TASTCallArg(Call.Args[2]).Expr), EscapePascalString(FModule.Name), Call.Line]);
          Exit;
        End;

      If SameText(Call.Callee, 'BitMask') Then
        Begin
          Result := Format('DelSafeBitMask(UInt32(%s))', [EmitExpr(TASTCallArg(Call.Args[0]).Expr)]);
          Exit;
        End;
      If SameText(Call.Callee, 'BitTest') Then
        Begin
          Result := Format('DelSafeBitTest(UInt64(%s), UInt32(%s))', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;
      If SameText(Call.Callee, 'BitSet') Then
        Begin
          Result := Format('DelSafeBitSet(UInt64(%s), UInt32(%s))', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;
      If SameText(Call.Callee, 'BitClear') Then
        Begin
          Result := Format('DelSafeBitClear(UInt64(%s), UInt32(%s))', [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;
      If SameText(Call.Callee, 'BitExtract') Then
        Begin
          Result := Format('DelSafeBitExtract(UInt64(%s), UInt32(%s), UInt32(%s))',
            [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr), EmitExpr(TASTCallArg(Call.Args[2]).Expr)]);
          Exit;
        End;
      If SameText(Call.Callee, 'BitInsert') Then
        Begin
          Result := Format('DelSafeBitInsert(UInt64(%s), UInt32(%s), UInt32(%s), UInt64(%s))',
            [EmitExpr(TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr),
             EmitExpr(TASTCallArg(Call.Args[2]).Expr), EmitExpr(TASTCallArg(Call.Args[3]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'PtrFromAddr') And (Call.GenericArgs.Count = 1) Then
        Begin
          Result := EmitTypeRef('^' + Call.GenericArgs[0]) + '(PtrUInt(' +
                    EmitExpr(TASTCallArg(Call.Args[0]).Expr) + '))';
          Exit;
        End;

      If SameText(Call.Callee, 'AddrOf') Then
        Begin
          Result := 'PtrUInt(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
          Exit;
        End;

      If SameText(Call.Callee, 'VolatileRead') And (Call.GenericArgs.Count = 1) Then
        Begin
          RegisterVolatileType(FVolatileReadTypes, Call.GenericArgs[0]);
          Result := Format('DelSafeVolatileRead_%s(%s)', [
            MangleTypeTag(Call.GenericArgs[0]),
            EmitExpr(TASTCallArg(Call.Args[0]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'VolatileWrite') And (Call.GenericArgs.Count = 1) Then
        Begin
          RegisterVolatileType(FVolatileWriteTypes, Call.GenericArgs[0]);
          Result := Format('DelSafeVolatileWrite_%s(%s, %s)', [
            MangleTypeTag(Call.GenericArgs[0]),
            EmitExpr(TASTCallArg(Call.Args[0]).Expr),
            EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'AtomicLoad') And (Call.GenericArgs.Count = 1) Then
        Begin
          TargetT := AtomicTypeTag(Call.GenericArgs[0]);
          Result := Format('DelSafeAtomicLoad_%s(Pointer(%s))', [
            TargetT, EmitExpr(TASTCallArg(Call.Args[0]).Expr)]);
          If (TargetT = 'Ptr') And (ResolveAliasType(Trim(Call.GenericArgs[0])) <> 'Pointer') Then
          Begin
            TargetStr := EmitTypeRef(Call.GenericArgs[0]);
            If Pos('^', TargetStr) = 0 Then
              Result := Format('%s(%s)', [TargetStr, Result]);
          End;
          Exit;
        End;

      If SameText(Call.Callee, 'AtomicStore') And (Call.GenericArgs.Count = 1) Then
        Begin
          TargetT := AtomicTypeTag(Call.GenericArgs[0]);
          If TargetT = 'Ptr' Then
            Result := Format('DelSafeAtomicStore_Ptr(Pointer(%s), Pointer(%s))', [
              EmitExpr(TASTCallArg(Call.Args[0]).Expr),
              EmitExpr(TASTCallArg(Call.Args[1]).Expr)])
          Else
            Result := Format('DelSafeAtomicStore_%s(Pointer(%s), %s(%s))', [
              TargetT,
              EmitExpr(TASTCallArg(Call.Args[0]).Expr),
              EmitTypeRef(Call.GenericArgs[0]),
              EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'AtomicExchange') And (Call.GenericArgs.Count = 1) Then
        Begin
          TargetT := AtomicTypeTag(Call.GenericArgs[0]);
          If TargetT = 'Ptr' Then
          Begin
            Result := Format('DelSafeAtomicExchange_Ptr(Pointer(%s), Pointer(%s))', [
              EmitExpr(TASTCallArg(Call.Args[0]).Expr),
              EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
            If ResolveAliasType(Trim(Call.GenericArgs[0])) <> 'Pointer' Then
            Begin
              TargetStr := EmitTypeRef(Call.GenericArgs[0]);
              If Pos('^', TargetStr) = 0 Then
                Result := Format('%s(%s)', [TargetStr, Result]);
            End;
          End
          Else
            Result := Format('DelSafeAtomicExchange_%s(Pointer(%s), %s(%s))', [
              TargetT,
              EmitExpr(TASTCallArg(Call.Args[0]).Expr),
              EmitTypeRef(Call.GenericArgs[0]),
              EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If (SameText(Call.Callee, 'AtomicFetchAdd') Or SameText(Call.Callee, 'AtomicFetchSub')) And
         (Call.GenericArgs.Count = 1) Then
        Begin
          TargetT := AtomicTypeTag(Call.GenericArgs[0]);
          If SameText(Call.Callee, 'AtomicFetchAdd') Then
            TargetStr := 'DelSafeAtomicFetchAdd_'
          Else
            TargetStr := 'DelSafeAtomicFetchSub_';
          Result := Format('%s%s(Pointer(%s), %s(%s))', [
            TargetStr, TargetT,
            EmitExpr(TASTCallArg(Call.Args[0]).Expr),
            EmitTypeRef(Call.GenericArgs[0]),
            EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'AtomicCompareExchange') And (Call.GenericArgs.Count = 1) Then
        Begin
          TargetT := AtomicTypeTag(Call.GenericArgs[0]);
          If TargetT = 'Ptr' Then
            Result := Format('DelSafeAtomicCas_Ptr(Pointer(%s), Pointer(%s), Pointer(%s))', [
              EmitExpr(TASTCallArg(Call.Args[0]).Expr),
              EmitExpr(TASTCallArg(Call.Args[1]).Expr),
              EmitExpr(TASTCallArg(Call.Args[2]).Expr)])
          Else
            Result := Format('DelSafeAtomicCas_%s(Pointer(%s), %s(%s), %s(%s))', [
              TargetT,
              EmitExpr(TASTCallArg(Call.Args[0]).Expr),
              EmitTypeRef(Call.GenericArgs[0]), EmitExpr(TASTCallArg(Call.Args[1]).Expr),
              EmitTypeRef(Call.GenericArgs[0]), EmitExpr(TASTCallArg(Call.Args[2]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'MemoryFence') Then Exit('DelSafeMemoryFence()');
      If SameText(Call.Callee, 'ReadFence') Then Exit('DelSafeReadFence()');
      If SameText(Call.Callee, 'WriteFence') Then Exit('DelSafeWriteFence()');
      If SameText(Call.Callee, 'CompilerFence') Then Exit('DelSafeCompilerFence()');
      If SameText(Call.Callee, 'CpuRelax') Then Exit('DelSafeCpuRelax()');
      If SameText(Call.Callee, 'CStrToString') Then
        Exit(Format('DelSafeCStrToString(PChar(%s))', [EmitExpr(TASTCallArg(Call.Args[0]).Expr)]));
      If SameText(Call.Callee, 'StringAsCStr') Then
        Exit(Format('PChar(%s)', [EmitExpr(TASTCallArg(Call.Args[0]).Expr)]));

      If (Call.Args.Count = 1) And IsTypeIdentifier(Call.Callee) And Not
         IsEnumName(Call.Callee) And Not IsRecordName(Call.Callee) Then
        Begin
          ValF := ResolveAliasType(Call.Callee);
          TargetT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).
                     Expr));
          If IsIntegerType(ValF) And ((TargetT = 'Float32') Or (TargetT =
             'Float64') Or (TargetT = 'FloatLiteral')) Then
            Result := EmitTypeRef(Call.Callee) + '(Trunc(' + EmitExpr(
                      TASTCallArg(Call.Args[0]).Expr) + '))'
          Else
            Result := EmitTypeRef(Call.Callee) + '(' + EmitExpr(TASTCallArg(Call
                      .Args[0]).Expr) + ')';
          Exit;
        End;

      If Call.Callee = '__JsonGetStr' Then
        Begin
          Result := 'DelSafeJsonGetStr(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ')';
          Exit;
        End;

      If Call.Callee = '__JsonGetInt' Then
        Begin
          Result := 'DelSafeJsonGetInt(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ')';
          Exit;
        End;

      If Call.Callee = '__JsonGetFloat' Then
        Begin
          Result := 'DelSafeJsonGetFloat(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ')';
          Exit;
        End;

      If Call.Callee = '__JsonGetBool' Then
        Begin
          Result := 'DelSafeJsonGetBool(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ')';
          Exit;
        End;

      If Call.Callee = '__JsonGetChar' Then
        Begin
          Result := 'DelSafeJsonGetChar(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ')';
          Exit;
        End;

      If Call.Callee = '__JsonHasValue' Then
        Begin
          Result := 'DelSafeJsonHasValue(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ')';
          Exit;
        End;

      If Call.Callee = '__JsonGetObj' Then
        Begin
          Result := 'DelSafeJsonGetObj(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ')';
          Exit;
        End;

      If Call.Callee = 'CharAt' Then
        Begin
          Result := 'DelSafeCharAt(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) +
                    ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'ByteAt' Then
        Begin
          Result := 'DelSafeByteAt(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) +
                    ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'CharFromByte' Then
        Begin
          Result := 'DelSafeCharFromByte(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'Substring' Then
        Begin
          Result := 'DelSafeSubstring(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr
                    ) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ', ' +
                    EmitExpr(TASTCallArg(Call.Args[2]).Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'FileExists' Then
        Begin
          Result := 'DelSafeFileExists(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'ReadFile' Then
        Begin
          Result := 'DelSafeReadFile(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr)
                    + ')';
          Exit;
        End;

      If Call.Callee = 'WriteFile' Then
        Begin
          Result := 'DelSafeWriteFile(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr
                    ) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'ReadFileBytes' Then
        Begin
          Result := 'DelSafeReadFileBytes(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'WriteFileBytes' Then
        Begin
          Result := 'DelSafeWriteFileBytes(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'OsRandomBytes' Then
        Begin
          Result := 'DelSafeOsRandomBytes(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'ExecProcess' Then
        Begin
          Result := 'DelSafeExecProcess(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[2]).Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'CreateDir' Then
        Begin
          Result := 'DelSafeCreateDir(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr
                    ) + ')';
          Exit;
        End;

      If Call.Callee = 'RemoveDir' Then
        Begin
          Result := 'DelSafeRemoveDir(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr
                    ) + ')';
          Exit;
        End;

      If Call.Callee = 'DeleteFile' Then
        Begin
          Result := 'DelSafeDeleteFile(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'DirExists' Then
        Begin
          Result := 'DelSafeDirExists(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr
                    ) + ')';
          Exit;
        End;

      If Call.Callee = 'FileSize' Then
        Begin
          Result := 'DelSafeFileSize(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr)
                    + ')';
          Exit;
        End;

      If SameText(Call.Callee, 'ListDir') Then
        Begin
          Result := 'DelSafeListDir(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr)
                    + ')';
          Exit;
        End;

      If SameText(Call.Callee, 'CopyFile') Then
        Begin
          Result := Format('DelSafeCopyFile(%s, %s)', [EmitExpr(TASTCallArg(Call.
                    Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'RenameFile') Then
        Begin
          Result := Format('DelSafeRenameFile(%s, %s)', [EmitExpr(TASTCallArg(
                    Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr
                    )]);
          Exit;
        End;

      If SameText(Call.Callee, 'ReadLn') Then
        Begin
          Result := 'DelSafeReadLn()';
          Exit;
        End;

      If SameText(Call.Callee, 'GetEnv') Then
        Begin
          Result := 'DelSafeGetEnv(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) +
                    ')';
          Exit;
        End;

      If SameText(Call.Callee, 'SetEnv') Then
        Begin
          Result := Format('DelSafeSetEnv(%s, %s)', [EmitExpr(TASTCallArg(Call.
                    Args[0]).Expr), EmitExpr(TASTCallArg(Call.Args[1]).Expr)]);
          Exit;
        End;

      If SameText(Call.Callee, 'HasEnv') Then
        Begin
          Result := 'DelSafeHasEnv(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
          Exit;
        End;

      If SameText(Call.Callee, 'UnsetEnv') Then
        Begin
          Result := 'DelSafeUnsetEnv(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
          Exit;
        End;

      If SameText(Call.Callee, 'GetCwd') Then
        Begin
          Result := 'DelSafeGetCwd()';
          Exit;
        End;

      If SameText(Call.Callee, 'SetCwd') Then
        Begin
          Result := 'DelSafeSetCwd(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
          Exit;
        End;

      If SameText(Call.Callee, 'GetTempDir') Then
        Begin
          Result := 'DelSafeGetTempDir()';
          Exit;
        End;

      If Call.Callee = 'GetNanoseconds' Then
        Begin
          Result := 'DelSafeGetNanoseconds()';
          Exit;
        End;

      If Call.Callee = 'GetUnixTimestampMs' Then
        Begin
          Result := 'DelSafeGetUnixTimestampMs()';
          Exit;
        End;

      If Call.Callee = 'GetLocalUtcOffsetSeconds' Then
        Begin
          Result := 'DelSafeGetLocalUtcOffsetSeconds()';
          Exit;
        End;

      If Call.Callee = 'SleepMs' Then
        Begin
          Result := 'DelSafeSleepMs(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr)
                    + ')';
          Exit;
        End;

      If Call.Callee = 'IntToStr' Then
        Begin
          Result := 'IntToStr(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')'
          ;
          Exit;
        End;

      If Call.Callee = 'FloatToStr' Then
        Begin
          Result := 'DelSafeFloatToStr(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'BoolToStr' Then
        Begin
          Result := 'DelSafeBoolToStr(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr
                    ) + ')';
          Exit;
        End;

      If Call.Callee = 'StrToInt' Then
        Begin
          Result := 'StrToIntDef(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) +
                    ', 0)';
          Exit;
        End;

      If SameText(Call.Callee, 'StrToFloat') Then
        Begin
          Result := 'DelSafeStrToFloat(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ')';
          Exit;
        End;

      If SameText(Call.Callee, 'TryStrToInt') Then
        Begin
          Result := 'DelSafeTryStrToInt(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ')';
          Exit;
        End;

      If SameText(Call.Callee, 'TryStrToFloat') Then
        Begin
          Result := 'DelSafeTryStrToFloat(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'ParamCount' Then
        Begin
          Result := 'ParamCount';
          Exit;
        End;

      If Call.Callee = 'ParamStr' Then
        Begin
          Result := 'ParamStr(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')'
          ;
          Exit;
        End;

      If Call.Callee = 'Assert' Then
        Begin
          If FFreestanding Then
            Begin
              If Call.Args.Count = 1 Then
                ArgsStr := 'PChar(''Assertion failed''#0)'
              Else
                ArgsStr := EmitExpr(TASTCallArg(Call.Args[1]).Expr);
              Result := Format('if not (%s) then DelSafePanic(%s, PChar(%s#0), %d)',
                [EmitExpr(TASTCallArg(Call.Args[0]).Expr), ArgsStr,
                 EscapePascalString(FModule.Name), Call.Line]);
            End
          Else
            Begin
              If Call.Args.Count = 1 Then
                Result := 'Assert(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')'
              Else
                Result := 'Assert(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) +
                          ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
            End;
          Exit;
        End;

      If Call.Callee = 'SocketCreate' Then
        Begin
          Result := 'DelSafeSocketCreate()';
          Exit;
        End;

      If Call.Callee = 'SocketListen' Then
        Begin
          Result := 'DelSafeSocketListen(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ')';
          Exit;
        End;

      If Call.Callee = 'SocketAccept' Then
        Begin
          Result := 'DelSafeSocketAccept(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'SocketConnect' Then
        Begin
          Result := 'DelSafeSocketConnect(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ')';
          Exit;
        End;

      If Call.Callee = 'SocketSend' Then
        Begin
          Result := 'DelSafeSocketSend(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ')';
          Exit;
        End;

      If Call.Callee = 'SocketRecv' Then
        Begin
          Result := 'DelSafeSocketRecv(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ')';
          Exit;
        End;

      If Call.Callee = 'SocketClose' Then
        Begin
          Result := 'DelSafeSocketClose(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'SocketSetTimeout' Then
        Begin
          Result := 'DelSafeSocketSetTimeout(' + EmitExpr(TASTCallArg(Call.Args[0
                    ]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ', ' + EmitExpr(TASTCallArg(Call.Args[2]).Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'SocketPeerIP' Then
        Begin
          Result := 'DelSafeSocketPeerIP(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'SocketSendHex' Then
        Begin
          Result := 'DelSafeSocketSendHex(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ')';
          Exit;
        End;

      If Call.Callee = 'SocketRecvHex' Then
        Begin
          Result := 'DelSafeSocketRecvHex(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ')';
          Exit;
        End;

      If Call.Callee = 'SocketSendFile' Then
        Begin
          Result := 'DelSafeSocketSendFile(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ')';
          Exit;
        End;

      If Call.Callee = 'SocketSendBytes' Then
        Begin
          Result := 'DelSafeSocketSendBytes(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'SocketRecvBytes' Then
        Begin
          Result := 'DelSafeSocketRecvBytes(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'SocketSetNonBlocking' Then
        Begin
          Result := 'DelSafeSocketSetNonBlocking(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'SocketPoll' Then
        Begin
          Result := 'DelSafeSocketPoll(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[2]).Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'SocketPollMany' Then
        Begin
          Result := 'DelSafeSocketPollMany(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[2]).Expr) + ')';
          Exit;
        End;

      If Call.Callee = 'SignalInstallShutdown' Then
        Begin
          Result := 'DelSafeSignalInstallShutdown()';
          Exit;
        End;

      If Call.Callee = 'SignalHasShutdown' Then
        Begin
          Result := 'DelSafeSignalHasShutdown()';
          Exit;
        End;

      If Call.Callee = 'SignalLastCode' Then
        Begin
          Result := 'DelSafeSignalLastCode()';
          Exit;
        End;

      If Call.Callee = 'SignalResetShutdown' Then
        Begin
          Result := 'DelSafeSignalResetShutdown()';
          Exit;
        End;

      If Call.Callee = 'SignalTriggerShutdown' Then
        Begin
          Result := 'DelSafeSignalTriggerShutdown(' + EmitExpr(TASTCallArg(Call.Args[0]).Expr) + ')';
          Exit;
        End;

      If Call.Callee = '__SyncAtomicNew' Then
        Begin
          Result := 'DelSafeSyncAtomicNew(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ')';
          Exit;
        End;
      If Call.Callee = '__SyncAtomicLoad' Then
        Begin
          Result := 'DelSafeSyncAtomicLoad(' + EmitExpr(TASTCallArg(Call.Args[0])
                    .Expr) + ')';
          Exit;
        End;
      If Call.Callee = '__SyncAtomicStore' Then
        Begin
          Result := 'DelSafeSyncAtomicStore(' + EmitExpr(TASTCallArg(Call.Args[0]
                    ).Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ')';
          Exit;
        End;
      If Call.Callee = '__SyncAtomicAdd' Then
        Begin
          Result := 'DelSafeSyncAtomicAdd(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ', ' + EmitExpr(TASTCallArg(Call.Args[1]).Expr) +
                    ')';
          Exit;
        End;
      If Call.Callee = '__SyncAtomicCas' Then
        Begin
          Result := 'DelSafeSyncAtomicCas(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ', ' +
                    EmitExpr(TASTCallArg(Call.Args[1]).Expr) + ', ' + EmitExpr(
                    TASTCallArg(Call.Args[2]).Expr) + ')';
          Exit;
        End;
      If Call.Callee = '__SyncAtomicFree' Then
        Begin
          Result := 'DelSafeSyncAtomicFree(' + EmitExpr(TASTCallArg(Call.Args[0])
                    .Expr) + ')';
          Exit;
        End;
      If Call.Callee = '__SyncMutexNew' Then
        Begin
          Result := 'DelSafeSyncMutexNew()';
          Exit;
        End;
      If Call.Callee = '__SyncMutexLock' Then
        Begin
          Result := 'DelSafeSyncMutexLock(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ')';
          Exit;
        End;
      If Call.Callee = '__SyncMutexTryLock' Then
        Begin
          Result := 'DelSafeSyncMutexTryLock(' + EmitExpr(TASTCallArg(Call.Args[0
                    ]).Expr) + ')';
          Exit;
        End;
      If Call.Callee = '__SyncMutexUnlock' Then
        Begin
          Result := 'DelSafeSyncMutexUnlock(' + EmitExpr(TASTCallArg(Call.Args[0]
                    ).Expr) + ')';
          Exit;
        End;
      If Call.Callee = '__SyncMutexFree' Then
        Begin
          Result := 'DelSafeSyncMutexFree(' + EmitExpr(TASTCallArg(Call.Args[0]).
                    Expr) + ')';
          Exit;
        End;

      If SameText(Call.Callee, 'NewChannel') And (Call.GenericArgs.Count = 1)
        Then
        Begin
          MTag := RegisterChanType('Channel<' + Call.GenericArgs[0] + '>', Nil,
                  Nil);
          Result := Format('DelSafeChanNew_%s(%s)', [MTag, EmitExpr(TASTCallArg(
                    Call.Args[0]).Expr)]);
          Exit;
        End;
      If SameText(Call.Callee, 'Send') Or SameText(Call.Callee, 'TrySend') Then
        Begin
          TargetT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).
                     Expr));
          MTag := RegisterChanType(TargetT, Nil, Nil);
          If SameText(Call.Callee, 'TrySend') Then
            Result := Format('DelSafeChanTrySend_%s(%s, %s)', [MTag, EmitExpr(
                      TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call
                      .Args[1]).Expr)])
          Else
            Result := Format('DelSafeChanSend_%s(%s, %s)', [MTag, EmitExpr(
                      TASTCallArg(Call.Args[0]).Expr), EmitExpr(TASTCallArg(Call
                      .Args[1]).Expr)]);
          Exit;
        End;
      If SameText(Call.Callee, 'Recv') Or SameText(Call.Callee, 'TryRecv') Or
         SameText(Call.Callee, 'CloseChannel') Or SameText(Call.Callee,
         'ChannelLen') Or
         SameText(Call.Callee, 'IsChannelEmpty') Or SameText(Call.Callee,
         'IsChannelFull') Or
         SameText(Call.Callee, 'IsChannelClosed') Or SameText(Call.Callee,
         'DestroyChannel') Then
        Begin
          TargetT := ResolveAliasType(GetExprTypeName(TASTCallArg(Call.Args[0]).
                     Expr));
          MTag := RegisterChanType(TargetT, Nil, Nil);
          TargetStr := EmitExpr(TASTCallArg(Call.Args[0]).Expr);
          If SameText(Call.Callee, 'Recv') Then Result := Format(

                                                         'DelSafeChanRecv_%s(%s)'
                                                          , [MTag, TargetStr])
          Else If SameText(Call.Callee, 'TryRecv') Then Result := Format(

                                                      'DelSafeChanTryRecv_%s(%s)'
                                                                  , [MTag,
                                                                  TargetStr])
          Else If SameText(Call.Callee, 'CloseChannel') Then Result := Format(

                                                        'DelSafeChanClose_%s(%s)'
                                                                       , [MTag,
                                                                       TargetStr
                                                                       ])
          Else If SameText(Call.Callee, 'ChannelLen') Then Result := Format(

                                                          'DelSafeChanLen_%s(%s)'
                                                                     , [MTag,
                                                                     TargetStr])
          Else If SameText(Call.Callee, 'IsChannelEmpty') Then Result := Format(

                                                      'DelSafeChanIsEmpty_%s(%s)'
                                                                         , [MTag
                                                                         ,

                                                                       TargetStr
                                                                         ])
          Else If SameText(Call.Callee, 'IsChannelFull') Then Result := Format(

                                                       'DelSafeChanIsFull_%s(%s)'
                                                                        , [MTag,

                                                                       TargetStr
                                                                        ])
          Else If SameText(Call.Callee, 'IsChannelClosed') Then Result := Format
                                                                          (

                                                     'DelSafeChanIsClosed_%s(%s)'
                                                                          , [
                                                                          MTag,

                                                                       TargetStr
                                                                          ])
          Else Result := Format('DelSafeChanDestroy_%s(%s)', [MTag, TargetStr]);
          Exit;
        End;
        End;

      // Normal call, enum variant constructor, or record constructor
      TargetFn := FindFunction(Call.Callee);
      ArgsStr := '';
      For I := 0 To Call.Args.Count - 1 Do
        Begin
          ArgItemStr := EmitExpr(TASTCallArg(Call.Args[I]).Expr);
          If Assigned(TargetFn) And TargetFn.IsExtern And (TargetFn.ExternAbi =
             'c') And
             (I < TargetFn.Params.Count) And
             SameText(TASTParam(TargetFn.Params[I]).TypeName, 'String') And
             (TASTParam(TargetFn.Params[I]).Ownership <> owMutBorrow) And
             (Not ((TASTCallArg(Call.Args[I]).Expr is TASTLiteralExpr) And
             (TASTLiteralExpr(TASTCallArg(Call.Args[I]).Expr).Kind = lkNil)))
            Then
            ArgItemStr := Format('PChar(String(%s))', [ArgItemStr]);
          ArgsStr := ArgsStr + ArgItemStr;
          If I < Call.Args.Count - 1 Then
            ArgsStr := ArgsStr + ', ';
        End;
      If Pos('.', Call.Callee) > 0 Then
        Begin
          ValF := Copy(Call.Callee, 1, Pos('.', Call.Callee) - 1);
          If IsEnumName(ValF) Then
            Exit(StringReplace(Call.Callee, '.', '_', [rfReplaceAll]) + '(' +
            ArgsStr + ')');
        End;
      If Assigned(TargetFn) And TargetFn.IsExtern And (TargetFn.ExternAbi = 'c')
         And
         SameText(TargetFn.ReturnType, 'String') Then
        Result := Format('String(%s(%s))', [Call.Callee, ArgsStr])
      Else
        Begin
          If FSeparateUnit And Assigned(TargetFn) And (TargetFn.SourceModule <> '') Then
            Begin
              CalleeUnit := FindDirectImportUnit(TargetFn.SourceModule);
              If CalleeUnit <> '' Then
                Begin
                  ArgsStr := '';
                  For I := 0 To Call.Args.Count - 1 Do
                    Begin
                      ArgItemStr := EmitExpr(TASTCallArg(Call.Args[I]).Expr);
                      If TargetFn.IsExtern And (TargetFn.ExternAbi = 'c') And
                         (I < TargetFn.Params.Count) And
                         SameText(TASTParam(TargetFn.Params[I]).TypeName, 'String') And
                         (TASTParam(TargetFn.Params[I]).Ownership <> owMutBorrow) And
                         (Not ((TASTCallArg(Call.Args[I]).Expr is TASTLiteralExpr) And
                         (TASTLiteralExpr(TASTCallArg(Call.Args[I]).Expr).Kind = lkNil))) Then
                        ArgItemStr := Format('PChar(String(%s))', [ArgItemStr]);
                      If (I < TargetFn.Params.Count) And
                         ResolveCrossUnitSynthType(TASTParam(TargetFn.Params[I]).TypeName, SynthT, CanonOwner) And
                         (CanonOwner <> '') And (Not SameText(CanonOwner, CalleeUnit)) Then
                        ArgItemStr := Format('%s.%s(%s)', [CalleeUnit, SynthT, ArgItemStr]);
                      ArgsStr := ArgsStr + ArgItemStr;
                      If I < Call.Args.Count - 1 Then
                        ArgsStr := ArgsStr + ', ';
                    End;
                End;
            End;
          Result := Call.Callee + '(' + ArgsStr + ')';
          If FSeparateUnit And Assigned(TargetFn) And (TargetFn.SourceModule <> '') And
             (CalleeUnit <> '') And
             ResolveCrossUnitSynthType(TargetFn.ReturnType, SynthT, CanonOwner) And
             (CanonOwner <> '') And (Not SameText(CanonOwner, CalleeUnit)) Then
            Result := Format('%s(%s)', [SynthT, Result]);
        End;
      Exit;
    End
  Else If Expr is TASTIfExpr Then
         Begin
           TargetT := ResolveAliasType(GetExprTypeName(Expr));
           If TargetT = '' Then TargetT := 'Int32';
           Result := Format('specialize DelSafeIfThen<%s>(%s, %s, %s)',
                     [EmitTypeRef(TargetT), EmitExpr(TASTIfExpr(Expr).Condition)
                     , EmitExpr(TASTIfExpr(Expr).ThenExpr), EmitExpr(TASTIfExpr(
                     Expr).ElseExpr)]);
           Exit;
         End
  Else If Expr is TASTMatchExpr Then
         Begin
           TargetStr := Format('_delsafe_mexpr_%d_%d', [Expr.Line, Expr.Col]);
           ScruVar := Format('_delsafe_mval_%d_%d', [Expr.Line, Expr.Col]);
           Emit(Format('%s := %s;', [ScruVar, EmitExpr(TASTMatchExpr(Expr).Expr)
           ]));
           ErrF := ResolveAliasType(GetExprTypeName(TASTMatchExpr(Expr).Expr));
           For I := 0 To TASTMatchExpr(Expr).Cases.Count - 1 Do
             Begin
               MC := TASTMatchCase(TASTMatchExpr(Expr).Cases[I]);
               BuildMatchCaseCond(MC, ScruVar, ErrF, KeyT, ValT, BindVarT,
                                  IsWild);
               If IsWild Then
                 Begin
                   If I > 0 Then Emit('else');
                 End
               Else
                 Begin
                   If KeyT = '' Then KeyT := 'True';
                   If I = 0 Then Emit('if ' + KeyT + ' then')
                   Else Emit('else if ' + KeyT + ' then');
                 End;
               Emit('begin');
               IncIndent;
               If ValT <> '' Then Emit(ValT);
               BindCount := GetMatchArmBindingCount(MC);
               PushMatchBindings(MC, ErrF);
               Try
                 Emit(Format('%s := %s;', [TargetStr, EmitExpr(MC.ValueExpr)]));
               Finally
                 For BIdx := 0 To BindCount - 1 Do
                   Begin
                     GetMatchArmBindingInfo(MC, BIdx, ErrF, BName, TVar, BType);
                     If (BName <> '') And (BName <> '_') Then PopMatchBindings(1
                       );
                   End;
             End;
           DecIndent;
           If I < TASTMatchExpr(Expr).Cases.Count - 1 Then Emit('end')
           Else Emit('end;');
         End;
  Result := TargetStr;
  Exit;
End
Else If Expr is TASTTupleLiteralExpr Then
       Begin
         ArgsStr := '';
         For I := 0 To TASTTupleLiteralExpr(Expr).Elements.Count - 1 Do
           Begin
             If I > 0 Then ArgsStr := ArgsStr + ', ';
             ArgsStr := ArgsStr + EmitExpr(TASTExpr(TASTTupleLiteralExpr(Expr).
                        Elements[I]));
           End;
         Result := Format('%s(%s)', [TASTTupleLiteralExpr(Expr).ResolvedType,
                   ArgsStr]);
         Exit;
       End
Else If Expr is TASTLambdaExpr Then
       Begin
         With TASTLambdaExpr(Expr) Do
           Begin
             If CaptureNames.Count = 0 Then
               Result := Format('DelSafeMakeFn_%s(@__delsafe_lambda_%d, nil)', [
                         FnTypeTag(ResolvedFnType), LambdaId])
             Else
               Begin
                 ArgsStr := '';
                 For I := 0 To CaptureNames.Count - 1 Do
                   Begin
                     If I > 0 Then ArgsStr := ArgsStr + ', ';
                     ArgsStr := ArgsStr + CaptureNames[I];
                   End;
                 Result := Format('__delsafe_make_lambda_%d(%s)', [LambdaId,
                           ArgsStr]);
               End;
           End;
         Exit;
       End;

Result := '';
End;

Procedure TDelSafeEmitterPascal.EmitActiveDefers(DownToIndex: Integer);

Var 
  I: Integer;
Begin
  For I := FActiveDefers.Count - 1 Downto DownToIndex Do
    EmitStmt(TASTStmt(FActiveDefers[I]));
End;

Function TDelSafeEmitterPascal.FindFunction(Const AName: String): TASTFunction;

Var 
  I: Integer;
Begin
  Result := Nil;
  If Assigned(FModule) Then
    For I := 0 To FModule.Functions.Count - 1 Do
      If SameText(TASTFunction(FModule.Functions[I]).Name, AName) Then
        Exit(TASTFunction(FModule.Functions[I]));
End;

Function TDelSafeEmitterPascal.FindDropFunc(Const ATypeName: String):
                                                                    TASTFunction
;
Begin
  Result := LowerFindDropFunc(FModule, ATypeName);
End;

Function TDelSafeEmitterPascal.RaiiExprUsesVar(Expr: TASTExpr; Const AVarName:
                                              String): Boolean;
Begin
  Result := LowerRaiiExprUsesVar(Expr, AVarName);
End;

Function TDelSafeEmitterPascal.IsNonBorrowArgCapture(Call: TASTCallExpr; ArgIdx:
                                                    Integer): Boolean;
Begin
  Result := LowerIsNonBorrowArgCapture(FModule, Call, ArgIdx);
End;

Function TDelSafeEmitterPascal.IsVarEscapedInStmts(Const AVarName: String; Stmts:
                                                  TASTNodeList): Boolean;
Begin
  Result := LowerIsVarEscapedInStmts(FModule, AVarName, Stmts);
End;

Procedure TDelSafeEmitterPascal.RegisterRaiiVar(Const AVarName, ATypeName: String
                                               ; ScopeStmts: TASTNodeList);

Var 
  BaseT, KeyT, ValT: string;
Begin
  BaseT := ResolveAliasType(ATypeName);
  If (FindDropFunc(BaseT) = Nil) And (Pos('Box<', BaseT) <> 1) And
     (Not IsDynamicArrayType(BaseT)) And (Not IsMapType(BaseT, KeyT, ValT)) Then
    Exit;
  If IsVarEscapedInStmts(AVarName, ScopeStmts) Then
    Exit;
  FRaiiNames.Add(AVarName);
  FRaiiTypes.Add(BaseT);
End;

Procedure TDelSafeEmitterPascal.EmitRaiiCleanupFor(Const AVarName, ATypeName:
                                                  String);

Var 
  BaseT, InnerT, KeyT, ValT, DropCall: string;
  DropFn: TASTFunction;
Begin
  BaseT := ResolveAliasType(ATypeName);
  DropFn := FindDropFunc(BaseT);
  If Assigned(DropFn) Then
    Begin
      Emit(Format('%s(%s);', [DropFn.Name, AVarName]));
      Exit;
    End;
  If Pos('Box<', BaseT) = 1 Then
    Begin
      InnerT := Trim(Copy(BaseT, 5, Length(BaseT) - 5));
      DropFn := FindDropFunc(InnerT);
      DropCall := '';
      If Assigned(DropFn) Then
        DropCall := Format('%s(%s^); ', [DropFn.Name, AVarName]);
      Emit(Format('if %s <> nil then begin %sDispose(%s); %s := nil; end;', [
           AVarName, DropCall, AVarName, AVarName]));
    End
  Else If IsDynamicArrayType(BaseT) Then
         Begin
           Emit(Format('SetLength(%s, 0);', [AVarName]));
         End
  Else If IsMapType(BaseT, KeyT, ValT) Then
         Begin
           Emit(Format('SetLength(%s.entries, 0); %s.count := 0;', [AVarName,
                AVarName]));
         End;
End;

Procedure TDelSafeEmitterPascal.EmitActiveRaii(DownToIndex: Integer);

Var 
  I: Integer;
Begin
  For I := FRaiiNames.Count - 1 Downto DownToIndex Do
    EmitRaiiCleanupFor(FRaiiNames[I], FRaiiTypes[I]);
End;

Procedure TDelSafeEmitterPascal.EmitStmtList(List: TASTNodeList; IsLoopBody:
                                            Boolean);

Var 
  I, SavedBase, OldLoopBase, SavedRaiiBase, OldLoopRaiiBase: Integer;
  OldScopeList: TASTNodeList;
Begin
  SavedBase := FActiveDefers.Count;
  OldLoopBase := FLoopDeferBase;
  SavedRaiiBase := FRaiiNames.Count;
  OldLoopRaiiBase := FLoopRaiiBase;
  OldScopeList := FCurrentScopeList;
  FCurrentScopeList := List;
  If IsLoopBody Then
    Begin
      FLoopDeferBase := SavedBase;
      FLoopRaiiBase := SavedRaiiBase;
    End;
  Try
    For I := 0 To List.Count - 1 Do
      EmitStmt(TASTStmt(List[I]));
    If (List.Count = 0) Or Not (List[List.Count - 1] is TASTReturnStmt) Then
      Begin
        EmitActiveDefers(SavedBase);
        EmitActiveRaii(SavedRaiiBase);
      End;
  Finally
    FCurrentScopeList := OldScopeList;
    FLoopDeferBase := OldLoopBase;
    FLoopRaiiBase := OldLoopRaiiBase;
    While FActiveDefers.Count > SavedBase Do
      FActiveDefers.Delete(FActiveDefers.Count - 1);
    While FRaiiNames.Count > SavedRaiiBase Do
      Begin
        FRaiiNames.Delete(FRaiiNames.Count - 1);
        FRaiiTypes.Delete(FRaiiTypes.Count - 1);
      End;
End;
End;

Procedure TDelSafeEmitterPascal.BuildMatchCaseCond(CaseNode: TASTMatchCase; Const
                                                  ExprStr, MatchedType: String;
                                                  out CondStr, BindStmt,
                                                  BindVarType: String; out
                                                  IsWildcardArm: Boolean);

Var 
  PatStr, ValF, ErrF, PatItem, LoStr, HiStr, LoExpr, HiExpr, ItemCond,
  BindExprStr, GuardStr: string;
  K, P2, BIdx, BCount, GuardAdded, PDot, J: Integer;
  Enm: TASTEnumDecl;
  VarN: TASTEnumVariant;
  VarName, BName, TVar, BType: string;

Function FormatMatchAtom(Const S, MT: String): string;
Begin
  If (Length(S) >= 2) And (S[1] = '''') Then
    Result := EscapePascalChar(Copy(S, 2, Length(S) - 2))
  Else If (S = 'true') Or (S = 'false') Then
         Result := S
  Else If (S <> '') And ((S[1] In ['0'..'9', '$', '%']) Or ((S[1] = '-') And (
          Length(S) > 1))) Then
         Result := NormalizeIntLit(S)
  Else If Pos('.', S) > 0 Then
         Result := StringReplace(S, '.', '_', [rfReplaceAll])
  Else If IsEnumName(MT) Then
         Result := MT + '_' + S
  Else
    Result := S;
End;
Begin
  PatStr := CaseNode.Pattern.Value;
  CondStr := '';
  BindStmt := '';
  BindVarType := MatchedType;
  BindExprStr := ExprStr;
  IsWildcardArm := (PatStr = '_') And (Not Assigned(CaseNode.Guard));
  GuardAdded := 0;

  Enm := FindEnumDecl(MatchedType);

  If PatStr = '_' Then
    Begin
      If CaseNode.Pattern.IsLet And (CaseNode.Pattern.SubPattern <> '') And (
         CaseNode.Pattern.SubPattern <> '_') Then
        Begin
          GetMatchArmBindingInfo(CaseNode, 0, MatchedType, BName, TVar, BType);
          BindStmt := Format('%s := %s;', [TVar, ExprStr]);
          FGuardBindNames.Add(BName);
          FGuardBindExprs.Add(ExprStr);
          Inc(GuardAdded);
        End;
    End
  Else If Pos('Ok', PatStr) = 1 Then
         Begin
           CondStr := Format('%s.is_ok', [ExprStr]);
           If CaseNode.Pattern.IsLet And (CaseNode.Pattern.SubPattern <> '') And
              (CaseNode.Pattern.SubPattern <> '_') Then
             Begin
               SplitResultTypes(MatchedType, ValF, ErrF);
               BindVarType := ValF;
               GetMatchArmBindingInfo(CaseNode, 0, MatchedType, BName, TVar,
                                      BType);
               If IsTypedResult(MatchedType, ValF, ErrF) Then
                 BindExprStr := ExprStr + '.value'
               Else
                 BindExprStr := EmitMonadFieldExtract(ExprStr, ValF, 'value',
                                'str_val');
               BindStmt := Format('%s := %s;', [TVar, BindExprStr]);
               FGuardBindNames.Add(BName);
               FGuardBindExprs.Add(BindExprStr);
               Inc(GuardAdded);
             End;
         End
  Else If Pos('Err', PatStr) = 1 Then
         Begin
           If (CaseNode.Pattern.SubPattern <> '') And (CaseNode.Pattern.
              SubPattern <> '_') Then
             Begin
               SplitResultTypes(MatchedType, ValF, ErrF);
               If CaseNode.Pattern.IsLet Then
                 Begin
                   CondStr := Format('%s.is_err', [ExprStr]);
                   BindVarType := ErrF;
                   GetMatchArmBindingInfo(CaseNode, 0, MatchedType, BName, TVar,
                                          BType);
                   If IsTypedResult(MatchedType, ValF, ErrF) Then
                     BindExprStr := ExprStr + '.error'
                   Else If ResolveAliasType(ErrF) = 'String' Then
                          BindExprStr := ExprStr + '.err_str'
                   Else
                     BindExprStr := Format('%s(%s.error)', [EmitTypeRef(ErrF),
                                    ExprStr]);
                   BindStmt := Format('%s := %s;', [TVar, BindExprStr]);
                   FGuardBindNames.Add(BName);
                   FGuardBindExprs.Add(BindExprStr);
                   Inc(GuardAdded);
                 End
               Else If IsTypedResult(MatchedType, ValF, ErrF) Then
                      Begin
                        If (Length(CaseNode.Pattern.SubPattern) >= 2) And (
                           CaseNode.Pattern.SubPattern[1] = '"') Then
                          CondStr := Format('(%s.is_err) and (%s.error = %s)',
                                     [ExprStr, ExprStr, EscapePascalString(Copy(
                                     CaseNode.Pattern.SubPattern, 2, Length(
                                     CaseNode.Pattern.SubPattern) - 2))])
                        Else
                          CondStr := Format('(%s.is_err) and (%s.error = %s)',
                                     [ExprStr, ExprStr, StringReplace(CaseNode.
                                     Pattern.SubPattern, '.', '_', [rfReplaceAll
                                     ])]);
                      End
               Else If (Length(CaseNode.Pattern.SubPattern) >= 2) And (CaseNode.
                       Pattern.SubPattern[1] = '"') Then
                      CondStr := Format('(%s.is_err) and (%s.err_str = %s)',
                                 [ExprStr, ExprStr, EscapePascalString(Copy(
                                 CaseNode.Pattern.SubPattern, 2, Length(CaseNode
                                 .Pattern.SubPattern) - 2))])
               Else
                 CondStr := Format('(%s.is_err) and (%s.error = Integer(%s))',
                            [ExprStr, ExprStr, StringReplace(CaseNode.Pattern.
                            SubPattern, '.', '_', [rfReplaceAll])]);
             End
           Else
             CondStr := Format('%s.is_err', [ExprStr]);
         End
  Else If PatStr = 'Some' Then
         Begin
           If IsTypedValueOption(MatchedType, ValF) Then
             Begin
               CondStr := Format('%s.is_some', [ExprStr]);
               If CaseNode.Pattern.IsLet And (CaseNode.Pattern.SubPattern <> '')
                  And (CaseNode.Pattern.SubPattern <> '_') Then
                 Begin
                   BindVarType := ValF;
                   GetMatchArmBindingInfo(CaseNode, 0, MatchedType, BName, TVar,
                                          BType);
                   BindExprStr := ExprStr + '.value';
                   BindStmt := Format('%s := %s;', [TVar, BindExprStr]);
                   FGuardBindNames.Add(BName);
                   FGuardBindExprs.Add(BindExprStr);
                   Inc(GuardAdded);
                 End;
             End
           Else If IsValueOptionType(MatchedType) Then
                  Begin
                    CondStr := Format('%s.is_some', [ExprStr]);
                    If CaseNode.Pattern.IsLet And (CaseNode.Pattern.SubPattern
                       <> '') And (CaseNode.Pattern.SubPattern <> '_') Then
                      Begin
                        ValF := SafeUnwrapGeneric(MatchedType, 'Option');
                        BindVarType := ValF;
                        GetMatchArmBindingInfo(CaseNode, 0, MatchedType, BName,
                                               TVar, BType);
                        BindExprStr := EmitMonadFieldExtract(ExprStr, ValF,
                                       'num_val', 'str_val');
                        BindStmt := Format('%s := %s;', [TVar, BindExprStr]);
                        FGuardBindNames.Add(BName);
                        FGuardBindExprs.Add(BindExprStr);
                        Inc(GuardAdded);
                      End;
                  End
           Else
             Begin
               CondStr := Format('(%s <> nil)', [ExprStr]);
               If CaseNode.Pattern.IsLet And (CaseNode.Pattern.SubPattern <> '')
                  And (CaseNode.Pattern.SubPattern <> '_') Then
                 Begin
                   If Pos('Option<', MatchedType) = 1 Then
                     BindVarType := SafeUnwrapGeneric(MatchedType, 'Option');
                   GetMatchArmBindingInfo(CaseNode, 0, MatchedType, BName, TVar,
                                          BType);
                   BindStmt := Format('%s := %s;', [TVar, ExprStr]);
                   FGuardBindNames.Add(BName);
                   FGuardBindExprs.Add(ExprStr);
                   Inc(GuardAdded);
                 End;
             End;
         End
  Else If (CaseNode.Pattern.Items.Count <= 1) And (PatStr = 'None') And (Not
          Assigned(Enm)) Then
         Begin
           If IsValueOptionType(MatchedType) Then
             CondStr := Format('%s.is_none', [ExprStr])
           Else
             CondStr := Format('(%s = nil)', [ExprStr]);
         End
  Else If Assigned(Enm) And Enm.HasPayload Then
         Begin
           VarN := Nil;
           For K := 0 To CaseNode.Pattern.Items.Count - 1 Do
             Begin
               PatItem := Trim(CaseNode.Pattern.Items[K]);
               PDot := Pos('.', PatItem);
               If PDot > 0 Then VarName := Copy(PatItem, PDot + 1, Length(
                                           PatItem))
               Else VarName := PatItem;
               For J := 0 To Enm.Variants.Count - 1 Do
                 If SameText(TASTEnumVariant(Enm.Variants[J]).Name, VarName)
                   Then
                   Begin
                     VarN := TASTEnumVariant(Enm.Variants[J]);
                     VarName := VarN.Name;
                     Break;
                   End;
               ItemCond := Format('(%s.tag = %s_Tag_%s)', [ExprStr, Enm.Name,
                           VarName]);
               If K > 0 Then CondStr := CondStr + ' or ';
               CondStr := CondStr + ItemCond;
             End;
           If CaseNode.Pattern.Items.Count > 1 Then
             CondStr := '(' + CondStr + ')';

           BCount := GetMatchArmBindingCount(CaseNode);
           If Assigned(VarN) And (BCount > 0) Then
             Begin
               For BIdx := 0 To BCount - 1 Do
                 Begin
                   GetMatchArmBindingInfo(CaseNode, BIdx, MatchedType, BName,
                                          TVar, BType);
                   If (BIdx < VarN.Fields.Count) Then
                     Begin
                       BindExprStr := Format('%s._v_%s_%s', [ExprStr, VarN.Name,
                                      TASTRecordField(VarN.Fields[BIdx]).Name]);
                       If (BName <> '') And (BName <> '_') Then
                         Begin
                           BindStmt := BindStmt + Format('%s := %s; ', [TVar,
                                       BindExprStr]);
                           FGuardBindNames.Add(BName);
                           FGuardBindExprs.Add(BindExprStr);
                           Inc(GuardAdded);
                         End;
                     End;
                 End;
             End;
         End
  Else
    Begin
      For K := 0 To CaseNode.Pattern.Items.Count - 1 Do
        Begin
          PatItem := Trim(CaseNode.Pattern.Items[K]);
          If (Pos('..', PatItem) > 0) And (Length(PatItem) > 0) And (PatItem[1]
             <> '"') Then
            Begin
              P2 := Pos('..', PatItem);
              LoStr := Trim(Copy(PatItem, 1, P2 - 1));
              HiStr := Trim(Copy(PatItem, P2 + 2, Length(PatItem)));
              LoExpr := FormatMatchAtom(LoStr, MatchedType);
              HiExpr := FormatMatchAtom(HiStr, MatchedType);
              ItemCond := Format('((%s >= %s) and (%s <= %s))', [ExprStr, LoExpr
                          , ExprStr, HiExpr]);
            End
          Else If (Length(PatItem) >= 2) And (PatItem[1] = '"') Then
                 ItemCond := Format('(%s = %s)', [ExprStr, EscapePascalString(
                             Copy(PatItem, 2, Length(PatItem) - 2))])
          Else
            ItemCond := Format('(%s = %s)', [ExprStr, FormatMatchAtom(PatItem,
                        MatchedType)]);
          If K > 0 Then CondStr := CondStr + ' or ';
          CondStr := CondStr + ItemCond;
        End;
      If CaseNode.Pattern.Items.Count > 1 Then
        CondStr := '(' + CondStr + ')';
    End;

  If Assigned(CaseNode.Guard) Then
    Begin
      Try
        GuardStr := EmitExpr(CaseNode.Guard);
      Finally
        For BIdx := 1 To GuardAdded Do
          If FGuardBindNames.Count > 0 Then
            Begin
              FGuardBindNames.Delete(FGuardBindNames.Count - 1);
              FGuardBindExprs.Delete(FGuardBindExprs.Count - 1);
            End;
    End;
  If CondStr = '' Then
    CondStr := GuardStr
  Else
    CondStr := Format('((%s) and (%s))', [CondStr, GuardStr]);
End
Else
  Begin
    For BIdx := 1 To GuardAdded Do
      If FGuardBindNames.Count > 0 Then
        Begin
          FGuardBindNames.Delete(FGuardBindNames.Count - 1);
          FGuardBindExprs.Delete(FGuardBindExprs.Count - 1);
        End;
  End;
End;

Procedure TDelSafeEmitterPascal.EmitStmt(Stmt: TASTStmt);

Var 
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
  LineStr, ExprStr, MatchedType, Prefix, CondStr, BindStmt, BindVarT,
  OldBindName, OldBindType, KeyT, ValT, TargetT, IdxVar, ElemT: string;
  IsWild: Boolean;
  I, J, Idx: Integer;
Begin
  If Stmt is TASTVarDeclStmt Then
    Begin
      For I := 0 To TASTVarDeclStmt(Stmt).Decls.Count - 1 Do
        Begin
          VD := TASTVarDecl(TASTVarDeclStmt(Stmt).Decls[I]);
          If Assigned(VD.InitialExpr) Then
            Begin
              If VD.InitialExpr is TASTMapLiteralExpr Then
                EmitMapLiteralAssign(EscapePasIdent(VD.Name), VD.TypeName, TASTMapLiteralExpr(VD
                                     .InitialExpr))
              Else If (VD.InitialExpr is TASTSetLiteralExpr) And (Not IsSetType(
                      VD.TypeName)) Then
                     EmitArrayLiteralAssign(EscapePasIdent(VD.Name), VD.TypeName,
                                            TASTSetLiteralExpr(VD.InitialExpr))
              Else If IsDefaultCallExpr(VD.InitialExpr) And
                      (Pos('array[', LowerCase(ResolveAliasType(VD.TypeName))) = 1) Then
                     Emit(Format('FillChar(%s, SizeOf(%s), 0);', [EscapePasIdent(VD.Name), EscapePasIdent(VD.Name)]))
              Else
                Emit(Format('%s := %s;', [EscapePasIdent(VD.Name), EmitExpr(VD.InitialExpr)]));
            End
          Else If (Pos('Box<', ResolveAliasType(VD.TypeName)) = 1) Or (Pos('^',
                  VD.TypeName) = 1) Or SameText(VD.TypeName, 'Pointer') Then
                 Emit(Format('%s := nil;', [EscapePasIdent(VD.Name)]))
          Else If IsMapType(VD.TypeName, KeyT, ValT) Then
                 Emit(Format('%s.count := 0; SetLength(%s.entries, 0);', [EscapePasIdent(VD.
                      Name), EscapePasIdent(VD.Name)]));
          If Not VD.SkipAutoDrop Then
            RegisterRaiiVar(EscapePasIdent(VD.Name), VD.TypeName, FCurrentScopeList);
        End;
    End
  Else If Stmt is TASTAssignStmt Then
         Begin
           Assign := TASTAssignStmt(Stmt);
           If (Assign.Target is TASTIdentifierExpr) And (TASTIdentifierExpr(Assign.Target).Name = '_') Then
             Begin
               If (Assign.Expr is TASTCallExpr) Or (Assign.Expr is TASTAwaitExpr) Or (Assign.Expr is TASTSpawnExpr) Then
                 Emit(EmitExpr(Assign.Expr) + ';')
               Else
                 Emit('// discard: ' + EmitExpr(Assign.Expr));
               Exit;
             End;
           TargetT := GetExprTypeName(Assign.Target);
           If Assign.Expr is TASTMapLiteralExpr Then
             EmitMapLiteralAssign(EmitExpr(Assign.Target), TargetT,
             TASTMapLiteralExpr(Assign.Expr))
           Else If (Assign.Expr is TASTSetLiteralExpr) And (Not IsSetType(
                   TargetT)) Then
                  EmitArrayLiteralAssign(EmitExpr(Assign.Target), TargetT,
                  TASTSetLiteralExpr(Assign.Expr))
           Else If IsDefaultCallExpr(Assign.Expr) And
                   (Pos('array[', LowerCase(ResolveAliasType(TargetT))) = 1) Then
                  Emit(Format('FillChar(%s, SizeOf(%s), 0);',
                       [EmitExpr(Assign.Target), EmitExpr(Assign.Target)]))
           Else If (Assign.Target is TASTIndexExpr) And IsMapType(
                   GetExprTypeName(TASTIndexExpr(Assign.Target).Target), KeyT,
                   ValT) Then
                  Emit(Format('DelSafeMapSet_%s(%s, %s, %s);', [
                       MapTag(KeyT, ValT),
                  EmitExpr(TASTIndexExpr(Assign.Target).Target),
                  EmitExpr(TASTExpr(TASTIndexExpr(Assign.Target).Indices[0])),
                  EmitExpr(Assign.Expr)]))
           Else
             Emit(Format('%s := %s;', [EmitExpr(Assign.Target), EmitExpr(Assign.
                                                                         Expr)])
             );
         End
  Else If Stmt is TASTCallStmt Then
         Begin
           CallStmt := TASTCallStmt(Stmt);
           Emit(EmitExpr(CallStmt.CallExpr) + ';');
         End
  Else If Stmt is TASTExprStmt Then
         Begin
           If Assigned(TASTExprStmt(Stmt).Expr) Then
             Emit(EmitExpr(TASTExprStmt(Stmt).Expr) + ';');
         End
  Else If Stmt is TASTYieldStmt Then
         Begin
           Emit('ThreadSwitch;');
         End
  Else If Stmt is TASTIfStmt Then
         Begin
           IfStmt := TASTIfStmt(Stmt);
           Emit(Format('if %s then', [EmitExpr(IfStmt.Condition)]));
           Emit('begin');
           IncIndent;
           EmitStmtList(IfStmt.ThenBranch);
           DecIndent;
           If IfStmt.ElseBranch.Count > 0 Then
             Begin
               Emit('end');
               Emit('else');
               Emit('begin');
               IncIndent;
               EmitStmtList(IfStmt.ElseBranch);
               DecIndent;
             End;
           Emit('end;');
         End
  Else If Stmt is TASTWhileStmt Then
         Begin
           WhileStmt := TASTWhileStmt(Stmt);
           Emit(Format('while %s do', [EmitExpr(WhileStmt.Condition)]));
           Emit('begin');
           IncIndent;
           EmitStmtList(WhileStmt.Body, True);
           DecIndent;
           Emit('end;');
         End
  Else If Stmt is TASTForStmt Then
         Begin
           ForStmt := TASTForStmt(Stmt);
           If Assigned(ForStmt.CollectionExpr) And IsMapType(GetExprTypeName(
              ForStmt.CollectionExpr), KeyT, ValT) Then
             Begin
               IdxVar := Format('_delsafe_mi_%d_%d', [ForStmt.Line, ForStmt.Col])
               ;
               ExprStr := EmitExpr(ForStmt.CollectionExpr);
               Emit(Format('for %s := 0 to %s.count - 1 do', [IdxVar, ExprStr]))
               ;
               Emit('begin');
               IncIndent;
               Emit(Format('%s := %s.entries[%s].key;', [EscapePasIdent(ForStmt.VarName),
                    ExprStr, IdxVar]));
               If ForStmt.ValVarName <> '' Then
                 Emit(Format('%s := %s.entries[%s].val;', [EscapePasIdent(ForStmt.ValVarName),
                      ExprStr, IdxVar]));
               EmitStmtList(ForStmt.Body, True);
               DecIndent;
               Emit('end;');
             End
           Else If Assigned(ForStmt.CollectionExpr) And IsSpanType(ResolveAliasType(GetExprTypeName(ForStmt.CollectionExpr)), ElemT) Then
             Begin
               ExprStr := Format('_delsafe_sp_%d_%d', [ForStmt.Line, ForStmt.Col]);
               IdxVar := Format('_delsafe_si_%d_%d', [ForStmt.Line, ForStmt.Col]);
               Emit(Format('%s := %s;', [ExprStr, EmitExpr(ForStmt.CollectionExpr)]));
               Emit(Format('if %s.len > 0 then', [ExprStr]));
               Emit(Format('for %s := 0 to %s.len - 1 do', [IdxVar, ExprStr]));
               Emit('begin');
               IncIndent;
               Emit(Format('%s := PDelSafeSpanElem_%s(PtrUInt(%s.ptr) + %s * SizeOf(%s))^;',
                 [EscapePasIdent(ForStmt.VarName), RegisterSpanType(ResolveAliasType(GetExprTypeName(ForStmt.CollectionExpr))),
                  ExprStr, IdxVar, EmitTypeRef(ElemT)]));
               EmitStmtList(ForStmt.Body, True);
               DecIndent;
               Emit('end;');
             End
           Else
             Begin
               If Assigned(ForStmt.CollectionExpr) Then
                 Emit(Format('for %s in %s do', [EscapePasIdent(ForStmt.VarName), EmitExpr(
                      ForStmt.CollectionExpr)]))
               Else If ForStmt.IsDownTo Then
                      Emit(Format('for %s := %s downto %s do', [EscapePasIdent(ForStmt.VarName),
                           EmitExpr(ForStmt.StartExpr), EmitExpr(ForStmt.EndExpr
                      )]))
               Else
                 Emit(Format('for %s := %s to %s do', [EscapePasIdent(ForStmt.VarName), EmitExpr
                      (ForStmt.StartExpr), EmitExpr(ForStmt.EndExpr)]));
               Emit('begin');
               IncIndent;
               EmitStmtList(ForStmt.Body, True);
               DecIndent;
               Emit('end;');
             End;
         End
  Else If Stmt is TASTRepeatStmt Then
         Begin
           RepeatStmt := TASTRepeatStmt(Stmt);
           Emit('repeat');
           IncIndent;
           EmitStmtList(RepeatStmt.Body, True);
           DecIndent;
           Emit(Format('until %s;', [EmitExpr(RepeatStmt.Condition)]));
         End
  Else If Stmt is TASTBreakStmt Then
         Begin
           If FActiveDefers.Count > FLoopDeferBase Then
             EmitActiveDefers(FLoopDeferBase);
           If FRaiiNames.Count > FLoopRaiiBase Then
             EmitActiveRaii(FLoopRaiiBase);
           Emit('break;');
         End
  Else If Stmt is TASTContinueStmt Then
         Begin
           If FActiveDefers.Count > FLoopDeferBase Then
             EmitActiveDefers(FLoopDeferBase);
           If FRaiiNames.Count > FLoopRaiiBase Then
             EmitActiveRaii(FLoopRaiiBase);
           Emit('continue;');
         End
  Else If Stmt is TASTDeferStmt Then
         Begin
           If Assigned(TASTDeferStmt(Stmt).Stmt) Then
             FActiveDefers.Add(TASTDeferStmt(Stmt).Stmt);
         End
  Else If Stmt is TASTTryStmt Then
         Begin
           Emit('try');
           IncIndent;
           EmitStmtList(TASTTryStmt(Stmt).TryBody);
           DecIndent;
           Emit('except');
           IncIndent;
           EmitStmtList(TASTTryStmt(Stmt).ExceptBody);
           DecIndent;
           Emit('end;');
         End
  Else If Stmt is TASTRaiseStmt Then
         Begin
           Emit(Format('raise Exception.Create(%s);', [EmitExpr(TASTRaiseStmt(
                Stmt).Expr)]));
         End
  Else If Stmt is TASTUnsafeStmt Then
         Begin
           Emit('// unsafe block');
           Emit('begin');
           IncIndent;
           EmitStmtList(TASTUnsafeStmt(Stmt).Body);
           DecIndent;
           Emit('end;');
         End
  Else If Stmt is TASTReturnStmt Then
         Begin
           Ret := TASTReturnStmt(Stmt);
           If (FActiveDefers.Count > 0) Or (FRaiiNames.Count > 0) Or (Assigned(
              FCurrentFunc) And (FCurrentFunc.Ensures.Count > 0)) Then
             Begin
               If Assigned(Ret.Expr) Then
                 Begin
                   If Assigned(FCurrentFunc) And FCurrentFunc.IsAsync Then
                     Emit(Format(

'Result := Default(%s); Result.state := nil; Result.is_completed := True; Result.value := %s;'
                          ,
                          [EmitTypeRef('Task<' + FCurrentFunc.ReturnType + '>'),
                     EmitExpr(Ret.Expr)]))
                   Else
                     Emit(Format('Result := %s;', [EmitExpr(Ret.Expr)]));
                   If FActiveDefers.Count > 0 Then
                     EmitActiveDefers(0);
                   If Assigned(FCurrentFunc) Then
                     For J := 0 To FCurrentFunc.Ensures.Count - 1 Do
                       If FFreestanding Then
                         Emit(Format(
                           'if not (%s) then DelSafePanic(PChar(''Post-condition (ensure) violation in %s''#0), PChar(%s#0), %d);',
                           [EmitExpr(TASTExpr(FCurrentFunc.Ensures[J])),
                            FCurrentFunc.Name, EscapePascalString(FModule.Name),
                            TASTExpr(FCurrentFunc.Ensures[J]).Line]))
                       Else
                         Emit(Format(
                           'Assert(%s, ''Post-condition (ensure) violation in function %s'');',
                           [EmitExpr(TASTExpr(FCurrentFunc.Ensures[J])),
                            FCurrentFunc.Name]));
                   If FRaiiNames.Count > 0 Then
                     EmitActiveRaii(0);
                   Emit('Exit(Result);');
                 End
               Else
                 Begin
                   If FActiveDefers.Count > 0 Then
                     EmitActiveDefers(0);
                   If Assigned(FCurrentFunc) Then
                     For J := 0 To FCurrentFunc.Ensures.Count - 1 Do
                       If FFreestanding Then
                         Emit(Format(
                           'if not (%s) then DelSafePanic(PChar(''Post-condition (ensure) violation in %s''#0), PChar(%s#0), %d);',
                           [EmitExpr(TASTExpr(FCurrentFunc.Ensures[J])),
                            FCurrentFunc.Name, EscapePascalString(FModule.Name),
                            TASTExpr(FCurrentFunc.Ensures[J]).Line]))
                       Else
                         Emit(Format(
                           'Assert(%s, ''Post-condition (ensure) violation in function %s'');',
                           [EmitExpr(TASTExpr(FCurrentFunc.Ensures[J])),
                            FCurrentFunc.Name]));
                   If FRaiiNames.Count > 0 Then
                     EmitActiveRaii(0);
                   If Assigned(FCurrentFunc) And FCurrentFunc.IsAsync Then
                     Begin
                       Emit(Format(

'Result := Default(%s); Result.state := nil; Result.is_completed := True; Exit(Result);'
                            ,
                            [EmitTypeRef('Task<' + FCurrentFunc.ReturnType + '>'
                       )]));
                     End
                   Else
                     Emit('Exit;');
                 End;
             End
           Else
             Begin
               If Assigned(Ret.Expr) Then
                 Begin
                   If Assigned(FCurrentFunc) And FCurrentFunc.IsAsync Then
                     Emit(Format(

'begin Result := Default(%s); Result.state := nil; Result.is_completed := True; Result.value := %s; Exit(Result); end;'
                          ,
                          [EmitTypeRef('Task<' + FCurrentFunc.ReturnType + '>'),
                     EmitExpr(Ret.Expr)]))
                   Else
                     Emit(Format('Exit(%s);', [EmitExpr(Ret.Expr)]));
                 End
               Else If Assigned(FCurrentFunc) And FCurrentFunc.IsAsync Then
                      Emit(Format(

'begin Result := Default(%s); Result.state := nil; Result.is_completed := True; Exit(Result); end;'
                           ,
                           [EmitTypeRef('Task<' + FCurrentFunc.ReturnType + '>')
                      ]))
               Else
                 Emit('Exit;');
             End;
         End
  Else If Stmt is TASTAsmStmt Then
         Begin
           Emit('{$IFDEF CPUX86_64}{$ASMMODE INTEL}{$ENDIF}{$IFDEF CPUI386}{$ASMMODE INTEL}{$ENDIF}');
           Emit('asm');
           IncIndent;
           Lines := TStringList.Create;
           Try
             Lines.Text := TASTAsmStmt(Stmt).AsmCode;
             For J := 0 To Lines.Count - 1 Do
               Begin
                 LineStr := Trim(Lines[J]);
                 If LineStr <> '' Then
                   Emit(LineStr);
               End;
           Finally
             Lines.Free;
         End;
  DecIndent;
  Emit('end;');
End
Else If Stmt is TASTMatchStmt Then
       Begin
         MatchStmt := TASTMatchStmt(Stmt);
         TargetT := Format('_delsafe_mval_%d_%d', [MatchStmt.Line, MatchStmt.Col]
                    );
         Emit(Format('%s := %s;', [TargetT, EmitExpr(MatchStmt.Expr)]));
         MatchedType := ResolveAliasType(GetExprTypeName(MatchStmt.Expr));
         Emit('// Match generated by the DelSafe compiler');
         For I := 0 To MatchStmt.Cases.Count - 1 Do
           Begin
             CaseNode := TASTMatchCase(MatchStmt.Cases[I]);
             BuildMatchCaseCond(CaseNode, TargetT, MatchedType, CondStr,
                                BindStmt, BindVarT, IsWild);
             If IsWild Then
               Begin
                 If I > 0 Then Emit('else');
                 Emit('begin');
                 IncIndent;
               End
             Else
               Begin
                 If I = 0 Then Prefix := 'if '
                 Else Prefix := 'else if ';
                 If CondStr = '' Then CondStr := 'True';
                 Emit(Prefix + CondStr + ' then');
                 Emit('begin');
                 IncIndent;
               End;
             If BindStmt <> '' Then Emit(BindStmt);
             J := GetMatchArmBindingCount(CaseNode);
             PushMatchBindings(CaseNode, MatchedType);
             Try
               For Idx := 0 To CaseNode.Body.Count - 1 Do
                 EmitStmt(TASTStmt(CaseNode.Body[Idx]));
             Finally
               For Idx := 0 To J - 1 Do
                 Begin
                   GetMatchArmBindingInfo(CaseNode, Idx, MatchedType, KeyT, ValT
                                          , LineStr);
                   If (KeyT <> '') And (KeyT <> '_') Then PopMatchBindings(1);
                 End;
           End;
         DecIndent;

         If I < MatchStmt.Cases.Count - 1 Then
           Emit('end')
         Else
           Emit('end;');
       End;
End;
End;

Procedure TDelSafeEmitterPascal.RegisterVolatileType(List: TStringList; Const ElemType: String);
Var
  I: Integer;
Begin
  For I := 0 To List.Count - 1 Do
    If SameText(List[I], ElemType) Then Exit;
  List.Add(ElemType);
End;

Procedure TDelSafeEmitterPascal.EmitVolatileHelpers;
Var
  I: Integer;
  ElemT, PtrT, ValT, Tag: string;
Begin
  If (FVolatileReadTypes.Count = 0) And (FVolatileWriteTypes.Count = 0) Then Exit;
  Emit('{$PUSH}{$OPTIMIZATION OFF}');
  For I := 0 To FVolatileReadTypes.Count - 1 Do
    Begin
      ElemT := FVolatileReadTypes[I];
      Tag := MangleTypeTag(ElemT);
      PtrT := EmitTypeRef('^' + ElemT);
      ValT := EmitTypeRef(ElemT);
      Emit(Format('function DelSafeVolatileRead_%s(const P: %s): %s; begin Result := P^; end;', [Tag, PtrT, ValT]));
    End;
  For I := 0 To FVolatileWriteTypes.Count - 1 Do
    Begin
      ElemT := FVolatileWriteTypes[I];
      Tag := MangleTypeTag(ElemT);
      PtrT := EmitTypeRef('^' + ElemT);
      ValT := EmitTypeRef(ElemT);
      Emit(Format('procedure DelSafeVolatileWrite_%s(const P: %s; const V: %s); begin P^ := V; end;', [Tag, PtrT, ValT]));
    End;
  Emit('{$POP}');
  Emit('');
End;

Function TDelSafeEmitterPascal.GetSectionsAsm: string;
Begin
  Result := FSectionsAsmLines.Text;
End;

Function TDelSafeEmitterPascal.ComputeStaticByteSize(Const ATypeName: String; Depth: Integer): Int64;
Var
  T, LowT, DimsStr, ElemT, DimTok: String;
  OpenPos, ClosePos, OfPos, I, CommaPos: Integer;
  DimVal, Prod, ElemSize: Int64;
  SymRec: TASTRecordDecl;
  MaxFieldEnd, Off, FieldSize, FieldAlign: Int64;
  Field: TASTRecordField;
Begin
  Result := 0;
  If Depth > 16 Then Exit;
  T := Trim(ResolveAliasType(ATypeName));
  LowT := LowerCase(T);

  If (LowT = 'bool') Or (LowT = 'char') Or (LowT = 'int8') Or (LowT = 'uint8') Or (LowT = 'byte') Or (LowT = 'cchar') Then
    Exit(1);
  If (LowT = 'int16') Or (LowT = 'uint16') Or (LowT = 'word') Or (LowT = 'cshort') Then
    Exit(2);
  If (LowT = 'int32') Or (LowT = 'uint32') Or (LowT = 'float32') Or (LowT = 'cint') Or (LowT = 'cuint') Then
    Exit(4);
  If (LowT = 'int64') Or (LowT = 'uint64') Or (LowT = 'float64') Or (LowT = 'usize') Or (LowT = 'isize') Or
     (LowT = 'pointer') Or (LowT = 'cstr') Or (LowT = 'clong') Or (LowT = 'culong') Or ((Length(T) > 0) And (T[1] = '^')) Then
    Exit(8);

  // Fixed arrays: array[D1, D2, ...] of ElemT
  If (Pos('array[', LowT) = 1) Then
  Begin
    OpenPos := Pos('[', T);
    ClosePos := Pos(']', T);
    OfPos := Pos(' of ', LowT);
    If (OpenPos > 0) And (ClosePos > OpenPos) And (OfPos > ClosePos) Then
    Begin
      DimsStr := Copy(T, OpenPos + 1, ClosePos - OpenPos - 1);
      ElemT := Trim(Copy(T, OfPos + 4, Length(T)));
      ElemSize := ComputeStaticByteSize(ElemT, Depth + 1);
      If ElemSize <= 0 Then Exit(0);
      Prod := 1;
      While Trim(DimsStr) <> '' Do
      Begin
        CommaPos := Pos(',', DimsStr);
        If CommaPos > 0 Then
        Begin
          DimTok := Trim(Copy(DimsStr, 1, CommaPos - 1));
          DimsStr := Copy(DimsStr, CommaPos + 1, Length(DimsStr));
        End
        Else
        Begin
          DimTok := Trim(DimsStr);
          DimsStr := '';
        End;
        DimTok := StringReplace(DimTok, '_', '', [rfReplaceAll]);
        DimVal := StrToInt64Def(DimTok, 0);
        If DimVal <= 0 Then Exit(0);
        Prod := Prod * DimVal;
      End;
      Exit(Prod * ElemSize);
    End;
    Exit(0);
  End;

  // Fixed records/unions without bitfields
  If Assigned(FModule) Then
  Begin
    For I := 0 To FModule.Types.Count - 1 Do
    Begin
      If (TASTNode(FModule.Types[I]) is TASTRecordDecl) And
         SameText(TASTRecordDecl(FModule.Types[I]).Name, T) Then
      Begin
        SymRec := TASTRecordDecl(FModule.Types[I]);
        If SymRec.HasBitfields Then Exit(0);
        MaxFieldEnd := 0;
        Off := 0;
        For CommaPos := 0 To SymRec.Fields.Count - 1 Do
        Begin
          Field := TASTRecordField(SymRec.Fields[CommaPos]);
          FieldSize := ComputeStaticByteSize(Field.TypeName, Depth + 1);
          If FieldSize <= 0 Then Exit(0);
          If SymRec.IsUnion Then
          Begin
            If FieldSize > MaxFieldEnd Then MaxFieldEnd := FieldSize;
          End
          Else
          Begin
            If SymRec.IsPacked Then
              Off := Off + FieldSize
            Else
            Begin
              FieldAlign := FieldSize;
              If FieldAlign > 8 Then FieldAlign := 8;
              If (FieldAlign > 1) And ((Off mod FieldAlign) <> 0) Then
                Off := Off + (FieldAlign - (Off mod FieldAlign));
              Off := Off + FieldSize;
            End;
          End;
        End;
        If SymRec.IsUnion Then Exit(MaxFieldEnd) Else Exit(Off);
      End;
    End;
  End;
End;

Procedure TDelSafeEmitterPascal.EmitModuleVarDecl(VarDecl: TASTVarDecl);
Var
  ByteSize, AlignVal: Int64;
  SymName, SecName: String;
Begin
  If FEmitSectionsAsm And FFreestanding And
     ((VarDecl.SectionName <> '') Or (VarDecl.AlignBytes > 16)) And
     (Not Assigned(VarDecl.InitialExpr)) Then
  Begin
    ByteSize := ComputeStaticByteSize(VarDecl.TypeName);
    If ByteSize > 0 Then
    Begin
      SymName := '__delsafe_sec_' + LowerCase(FModule.Name) + '_' + VarDecl.Name;
      SecName := VarDecl.SectionName;
      If SecName = '' Then SecName := '.bss';
      AlignVal := VarDecl.AlignBytes;
      If AlignVal <= 0 Then AlignVal := 16;
      Emit(Format('// @section("%s") @align(%d) placed in companion %s_sections.s',
        [SecName, AlignVal, FModule.Name]));
      Emit(Format('%s: %s; external name ''%s'';',
        [EscapePasIdent(VarDecl.Name), EmitTypeRef(VarDecl.TypeName), SymName]));
      FSectionsAsmLines.Add(Format('.section %s, "aw", @nobits', [SecName]));
      FSectionsAsmLines.Add(Format('.balign %d', [AlignVal]));
      FSectionsAsmLines.Add(Format('.globl %s', [SymName]));
      FSectionsAsmLines.Add(Format('.type %s, @object', [SymName]));
      FSectionsAsmLines.Add(Format('.size %s, %d', [SymName, ByteSize]));
      FSectionsAsmLines.Add(Format('%s:', [SymName]));
      FSectionsAsmLines.Add(Format('    .zero %d', [ByteSize]));
      FSectionsAsmLines.Add('');
      Exit;
    End;
  End;

  If VarDecl.SectionName <> '' Then
    Emit(Format('// @section(%s) (honored natively by C99 backend or FPC --emit-sections-asm)', [VarDecl.SectionName]));
  If VarDecl.AlignBytes > 0 Then
    Begin
      If VarDecl.AlignBytes > 16 Then
        Begin
          Emit(Format('// Note: Free Pascal 3.2.2 caps global .bss/.data alignment at 16 bytes; @align(%d) on "%s" requires --emit-sections-asm, --target=c, or linker-script placement for >16B global alignment.',
            [VarDecl.AlignBytes, VarDecl.Name]));
          WriteLn(StdErr, Format('Warning: @align(%d) on global variable "%s" exceeds Free Pascal 3.2.2 .bss alignment limit (16 bytes); use --emit-sections-asm, --target=c, or a linker script section for >16-byte global alignment.',
            [VarDecl.AlignBytes, VarDecl.Name]));
        End;
      Emit(Format('{$PUSH}{$CODEALIGN VARMIN=%d}{$CODEALIGN VARMAX=%d}', [VarDecl.AlignBytes, VarDecl.AlignBytes]));
    End;
  If (VarDecl.SectionName <> '') And Assigned(VarDecl.InitialExpr) Then
  Begin
    Emit('{$IFDEF EMBEDDED}');
    Emit(Format('%s: %s = %s; section ''%s'';', [EscapePasIdent(VarDecl.Name), EmitTypeRef(VarDecl.TypeName), EmitExpr(VarDecl.InitialExpr), VarDecl.SectionName]));
    Emit('{$ELSE}');
    Emit(Format('%s: %s = %s;', [EscapePasIdent(VarDecl.Name), EmitTypeRef(VarDecl.TypeName), EmitExpr(VarDecl.InitialExpr)]));
    Emit('{$ENDIF}');
  End
  Else
    Emit(Format('%s: %s;', [EscapePasIdent(VarDecl.Name), EmitTypeRef(VarDecl.TypeName)]));
  If VarDecl.AlignBytes > 0 Then
    Emit('{$POP}');
End;

Function TDelSafeEmitterPascal.IsSelfRefDynArrayType(Const TypeName, OwnerName: String): Boolean;
Var
  Cur: String;
  SawArrayOf: Boolean;
Begin
  Cur := Trim(TypeName);
  SawArrayOf := False;
  While Pos('array of ', LowerCase(Cur)) = 1 Do
  Begin
    SawArrayOf := True;
    Cur := Trim(Copy(Cur, 10, Length(Cur)));
  End;
  Result := SawArrayOf And SameText(Cur, OwnerName);
End;

Function TDelSafeEmitterPascal.EmitSelfAwareFieldType(Const TypeName, OwnerName: String): string;
Var
  Cur, Prefix: String;
Begin
  If Not IsSelfRefDynArrayType(TypeName, OwnerName) Then
    Exit(EmitTypeRef(TypeName));
  Cur := Trim(TypeName);
  Prefix := '';
  While Pos('array of ', LowerCase(Cur)) = 1 Do
  Begin
    Prefix := Prefix + 'array of ';
    Cur := Trim(Copy(Cur, 10, Length(Cur)));
  End;
  Result := Prefix + 'T' + OwnerName;
End;

Procedure TDelSafeEmitterPascal.EmitRecordType(Rec: TASTRecordDecl);

Var 
  I: Integer;
  Field: TASTRecordField;
  Mask: QWord;
Begin
  If Rec.IsReprC And (Not Rec.IsPacked) Then
    Emit('{$PUSH}{$PACKRECORDS C}');
  If Rec.AlignBytes > 0 Then
    Emit(Format('{$PUSH}{$CODEALIGN RECORDMIN=%d}', [Rec.AlignBytes]));
  If Rec.IsPacked And Rec.HasBitfields Then
    Emit(Format('T%s = bitpacked record', [Rec.Name]))
  Else If Rec.IsPacked Then
    Emit(Format('T%s = packed record', [Rec.Name]))
  Else
    Emit(Format('T%s = record', [Rec.Name]));
  IncIndent;
  If Rec.IsUnion Then
    Begin
      Emit('case Integer of');
      IncIndent;
      For I := 0 To Rec.Fields.Count - 1 Do
        Begin
          Field := TASTRecordField(Rec.Fields[I]);
          Emit(Format('%d: (%s: %s);', [I, EscapePasIdent(Field.Name), EmitSelfAwareFieldType(Field.TypeName, Rec.Name)]));
        End;
      DecIndent;
    End
  Else
    For I := 0 To Rec.Fields.Count - 1 Do
      Begin
        Field := TASTRecordField(Rec.Fields[I]);
        If Rec.IsPacked And Rec.HasBitfields And (Field.BitWidth > 0) Then
          Begin
            If SameText(ResolveAliasType(Field.TypeName), 'Bool') Then
              Emit(Format('%s: Boolean;', [EscapePasIdent(Field.Name)]))
            Else If Field.BitWidth = 64 Then
                   Emit(Format('%s: QWord;', [EscapePasIdent(Field.Name)]))
            Else
              Begin
                Mask := (QWord(1) shl Field.BitWidth) - 1;
                Emit(Format('%s: 0..$%s;', [EscapePasIdent(Field.Name), IntToHex(Mask, 1)]));
              End;
          End
        Else
          Emit(Format('%s: %s;', [EscapePasIdent(Field.Name), EmitSelfAwareFieldType(Field.TypeName, Rec.Name)]));
      End;
  DecIndent;
  Emit('end;');
  If Rec.AlignBytes > 0 Then
    Emit('{$POP}');
  If Rec.IsReprC And (Not Rec.IsPacked) Then
    Emit('{$POP}');
  Emit('');
End;

Function RecordHasInlineArrayField(Rec: TASTRecordDecl): Boolean;
Var
  I: Integer;
Begin
  Result := False;
  For I := 0 To Rec.Fields.Count - 1 Do
    If Pos('array[', LowerCase(Trim(TASTRecordField(Rec.Fields[I]).TypeName))) = 1 Then
      Exit(True);
End;

Procedure TDelSafeEmitterPascal.EmitRecordConstructor(Rec: TASTRecordDecl);

Var 
  I: Integer;
  Field: TASTRecordField;
  CtorParams: string;
Begin
  If Rec.IsUnion Or RecordHasInlineArrayField(Rec) Then Exit;
  CtorParams := '';
  For I := 0 To Rec.Fields.Count - 1 Do
    Begin
      Field := TASTRecordField(Rec.Fields[I]);
      CtorParams := CtorParams + Format('const A_%s: %s', [Field.Name,
                    EmitTypeRef(Field.TypeName)]);
      If I < Rec.Fields.Count - 1 Then
        CtorParams := CtorParams + '; ';
    End;

  Emit(Format('function %s(%s): T%s;', [Rec.Name, CtorParams, Rec.Name]));
  Emit('begin');
  IncIndent;
  For I := 0 To Rec.Fields.Count - 1 Do
    Begin
      Field := TASTRecordField(Rec.Fields[I]);
      Emit(Format('Result.%s := A_%s;', [EscapePasIdent(Field.Name), Field.Name]));
    End;
  DecIndent;
  Emit('end;');
  Emit('');
End;

Procedure TDelSafeEmitterPascal.EmitEnumDecl(Enm: TASTEnumDecl);

Var 
  I, J: Integer;
  VariantName: string;
  V: TASTEnumVariant;
  F: TASTRecordField;
Begin
  If Enm.HasPayload Then
    Begin
      Emit(Format('T%s_Tag = (', [Enm.Name]));
      IncIndent;
      For I := 0 To Enm.Variants.Count - 1 Do
        Begin
          VariantName := Enm.Name + '_Tag_' + TASTEnumVariant(Enm.Variants[I]).
                         Name;
          If I < Enm.Variants.Count - 1 Then
            Emit(VariantName + ',')
          Else
            Emit(VariantName);
        End;
      DecIndent;
      Emit(');');
      Emit(Format('T%s = record', [Enm.Name]));
      IncIndent;
      Emit(Format('tag: T%s_Tag;', [Enm.Name]));
      For I := 0 To Enm.Variants.Count - 1 Do
        Begin
          V := TASTEnumVariant(Enm.Variants[I]);
          For J := 0 To V.Fields.Count - 1 Do
            Begin
              F := TASTRecordField(V.Fields[J]);
              Emit(Format('_v_%s_%s: %s;', [V.Name, F.Name, EmitSelfAwareFieldType(F.
                   TypeName, Enm.Name)]));
            End;
        End;
      DecIndent;
      Emit('end;');
      Emit(Format('%s = T%s;', [Enm.Name, Enm.Name]));
      Emit('');
      Exit;
    End;

  Emit(Format('T%s = (', [Enm.Name]));
  IncIndent;
  For I := 0 To Enm.Variants.Count - 1 Do
    Begin
      VariantName := Enm.Name + '_' + TASTEnumVariant(Enm.Variants[I]).Name;
      If I < Enm.Variants.Count - 1 Then
        Emit(VariantName + ',')
      Else
        Emit(VariantName);
    End;
  DecIndent;
  Emit(');');
  Emit(Format('%s = T%s;', [Enm.Name, Enm.Name]));
  Emit('');
End;

Procedure TDelSafeEmitterPascal.EmitArrayDecl(Arr: TASTArrayDecl);

Var 
  I, DimVal: Integer;
  DimsStr: string;
Begin
  If Arr.Dims.Count = 0 Then
    Begin
      Emit(Format('T%s = array of %s;', [Arr.Name, EmitTypeRef(Arr.ElemType)]));
      Emit(Format('%s = T%s;', [Arr.Name, Arr.Name]));
      Emit('');
      Exit;
    End;
  DimsStr := '';
  For I := 0 To Arr.Dims.Count - 1 Do
    Begin
      DimVal := StrToIntDef(Arr.Dims[I], 1);
      If I > 0 Then DimsStr := DimsStr + ', ';
      DimsStr := DimsStr + Format('0..%d', [DimVal - 1]);
    End;
  Emit(Format('T%s = array[%s] of %s;', [Arr.Name, DimsStr, EmitTypeRef(Arr.
       ElemType)]));
  Emit(Format('%s = T%s;', [Arr.Name, Arr.Name]));
  Emit('');
End;

Procedure TDelSafeEmitterPascal.EmitSetDecl(SetD: TASTSetDecl);

Var 
  I: Integer;
  VarsStr: string;
Begin
  If SetD.Variants.Count > 0 Then
    Begin
      VarsStr := '';
      For I := 0 To SetD.Variants.Count - 1 Do
        Begin
          If I > 0 Then VarsStr := VarsStr + ', ';
          VarsStr := VarsStr + TASTEnumVariant(SetD.Variants[I]).Name;
        End;
      Emit(Format('T%s_Enum = (%s);', [SetD.Name, VarsStr]));
      Emit(Format('T%s = set of T%s_Enum;', [SetD.Name, SetD.Name]));
      Emit(Format('%s = T%s;', [SetD.Name, SetD.Name]));
    End
  Else
    Begin
      Emit(Format('T%s = set of %s;', [SetD.Name, EmitTypeRef(SetD.ElemType)]));
      Emit(Format('%s = T%s;', [SetD.Name, SetD.Name]));
    End;
  Emit('');
End;

Procedure TDelSafeEmitterPascal.EmitSubrangeDecl(SubR: TASTSubrangeDecl);
Begin
  Emit(Format('T%s = %s..%s;', [SubR.Name, SubR.LowBound, SubR.HighBound]));
  Emit(Format('%s = T%s;', [SubR.Name, SubR.Name]));
  Emit('');
End;

Procedure TDelSafeEmitterPascal.EmitMapDecl(MapD: TASTMapDecl);
Begin
  Emit(Format('T%s = TDelSafeMap_%s;', [MapD.Name, MapTag(MapD.KeyType, MapD.
       ValType)]));
  Emit(Format('%s = T%s;', [MapD.Name, MapD.Name]));
  Emit('');
End;

Procedure TDelSafeEmitterPascal.EmitTypeAliasDecl(AliasD: TASTTypeAliasDecl);
Begin
  Emit(Format('T%s = %s;', [AliasD.Name, EmitTypeRef(AliasD.TargetType)]));
  Emit(Format('%s = T%s;', [AliasD.Name, AliasD.Name]));
  Emit('');
End;

Procedure TDelSafeEmitterPascal.EmitFunction(Func: TASTFunction);

Var 
  ParamListStr: string;
  I, J: Integer;
  Param: TASTParam;
  ModStr, ExportClause, LineStr: string;
  VarDecl: TASTVarDecl;
  LibClause, CleanLib, LowLib: string;
  ParamType, KeyT, ValT: string;
  SkipNames, AutoNames, AutoTypes: TStringList;
Begin
  If (Func.GenericParams.Count > 0) Or (Func.GenericParam <> '') Then Exit;
  // Generic template does not emit code directly
  If SameText(Func.Name, 'Abs') Or SameText(Func.Name, 'Min') Or SameText(Func.
     Name, 'Max') Or SameText(Func.Name, 'Clamp') Then Exit;
  FCurrentFunc := Func;
  If Func.IsExtern Then
    Begin
      If Func.ExternAbi = 'pascal' Then
        Begin
          Emit(Format('// Extern Pascal: %s (provided by FPC unit)', [Func.Name]
          ));
          Emit('');
          Exit;
        End;

      // Standard C math functions mapped directly to FPC Math
      If (Func.ExternAbi = 'c') And ((Func.Name = 'sin') Or (Func.Name = 'cos')
         Or (Func.Name = 'sqrt') Or
         (Func.Name = 'tan') Or (Func.Name = 'abs') Or (Func.Name = 'floor') Or
         (Func.Name = 'ceil')) Then
        Begin
          Emit(Format(
               '// Extern C Math: %s (natively provided by FPC System/Math)', [
               Func.Name]));
          Emit('');
          Exit;
        End;

      If Func.ExternAbi = 'asm' Then
        Begin
          If Func.LinkName <> '' Then
            CleanLib := Func.LinkName
          Else If Func.ExternLib <> '' Then
            CleanLib := Func.ExternLib
          Else
            CleanLib := Func.Name;
          LibClause := Format(' external name ''%s'';', [CleanLib]);
        End
      Else If (Func.ExternLib <> '') And
              ((LowerCase(ExtractFileExt(Trim(Func.ExternLib))) = '.a') Or
               (LowerCase(ExtractFileExt(Trim(Func.ExternLib))) = '.lib') Or
               SameText(Trim(Func.ExternLib), 'static')) Then
        Begin
          If Func.LinkName <> '' Then
            LibClause := Format(' external name ''%s'';', [Func.LinkName])
          Else
            LibClause := ' external;';
        End
      Else If Func.ExternLib <> '' Then
        Begin
          CleanLib := ResolvePascalExternLib(Func.ExternLib);
          If Func.LinkName <> '' Then
            LibClause := Format(' external ''%s'' name ''%s'';', [CleanLib, Func.LinkName])
          Else
            LibClause := Format(' external ''%s'';', [CleanLib]);
          LowLib := LowerCase(CleanLib);
          If Copy(LowLib, Length(LowLib) - 5, 6) = '.dylib' Then
            CleanLib := Copy(CleanLib, 1, Length(CleanLib) - 6)
          Else If Copy(LowLib, Length(LowLib) - 2, 3) = '.so' Then
            CleanLib := Copy(CleanLib, 1, Length(CleanLib) - 3)
          Else If Copy(LowLib, Length(LowLib) - 3, 4) = '.dll' Then
            CleanLib := Copy(CleanLib, 1, Length(CleanLib) - 4);
          If (Length(CleanLib) > 3) And SameText(Copy(CleanLib, 1, 3), 'lib') And
             Not SameText(CleanLib, 'libc') Then
            CleanLib := Copy(CleanLib, 4, Length(CleanLib) - 3);
          LowLib := LowerCase(CleanLib);
          If (CleanLib <> '') And (LowLib <> 'msvcrt') And (LowLib <> 'c') And
             (LowLib <> 'libc') Then
            Emit(Format('{$IFDEF DARWIN}{$linklib %s}{$ENDIF}', [CleanLib]));
        End
      Else
        Begin
          If Func.LinkName <> '' Then
            LibClause := Format(' external {$IFDEF WINDOWS}''msvcrt''{$ELSE}''c''{$ENDIF} name ''%s'';', [Func.LinkName])
          Else
            LibClause := ' external {$IFDEF WINDOWS}''msvcrt''{$ELSE}''c''{$ENDIF};';
        End;
      // Standard C runtime on Windows/FPC

      ParamListStr := '';
      For I := 0 To Func.Params.Count - 1 Do
        Begin
          Param := TASTParam(Func.Params[I]);
          Case Param.Ownership Of 
            owMutBorrow: ModStr := 'var ';
            owOut:       ModStr := 'out ';
            owBorrow:    ModStr := 'const ';
            Else
              ModStr := '';
          End;
          ParamType := EmitTypeRef(Param.TypeName);
          If SameText(Param.TypeName, 'String') Then ParamType := 'PChar';
          ParamListStr := ParamListStr + Format('%s%s: %s', [ModStr, EscapePasIdent(Param.Name),
                          ParamType]);
          If I < Func.Params.Count - 1 Then
            ParamListStr := ParamListStr + '; ';
        End;

      If Func.IsVariadic Then LowLib := ' cdecl; varargs;' Else LowLib := ' cdecl;';
      If (Func.ReturnType = 'Void') Or (Func.ReturnType = '') Then
        Begin
          ExportClause := Format('procedure %s(%s);%s%s', [Func.Name, ParamListStr,
                          LowLib, LibClause]);
          If Func.IsNoReturn Then ExportClause := ExportClause + ' noreturn;';
          Emit(ExportClause);
        End
      Else
        Begin
          ParamType := EmitTypeRef(Func.ReturnType);
          If SameText(Func.ReturnType, 'String') Then ParamType := 'PChar';
          ExportClause := Format('function %s(%s): %s;%s%s', [Func.Name, ParamListStr,
                          ParamType, LowLib, LibClause]);
          If Func.IsNoReturn Then ExportClause := ExportClause + ' noreturn;';
          Emit(ExportClause);
        End;
      Emit('');
      Exit;
    End;

  ParamListStr := '';
  For I := 0 To Func.Params.Count - 1 Do
    Begin
      Param := TASTParam(Func.Params[I]);
      Case Param.Ownership Of 
        owMutBorrow: ModStr := 'var ';
        owOut:       ModStr := 'out ';
        owBorrow:    ModStr := 'const ';
        owTake:      ModStr := '';
        Else
          ModStr := 'const ';
      End;
      ParamListStr := ParamListStr + Format('%s%s: %s', [ModStr, EscapePasIdent(Param.Name),
                      EmitTypeRef(Param.TypeName)]);
      If I < Func.Params.Count - 1 Then
        ParamListStr := ParamListStr + '; ';
    End;

  ExportClause := '';
  If SameText(Func.ExportAbi, 'stdcall') Then
    ModStr := '{$IFDEF WINDOWS}stdcall{$ELSE}cdecl{$ENDIF}'
  Else
    ModStr := 'cdecl';
  If Func.IsExport Then
    Begin
      If Func.LinkName <> '' Then CleanLib := Func.LinkName Else CleanLib := Func.Name;
      If FFreestanding Or (Func.LinkName <> '') Then
        ExportClause := Format(' %s; public name ''%s'';', [ModStr, CleanLib])
      Else
        ExportClause := Format(' %s;', [ModStr]);
    End
  Else If Func.IsCdecl Then
    ExportClause := Format(' %s;', [ModStr]);
  If Func.IsNoReturn Then
    ExportClause := ExportClause + ' noreturn;';
  If Func.IsNaked Then
    ExportClause := ExportClause + ' nostackframe; assembler;';
  If Func.InlineMode = 'always' Then
    ExportClause := ExportClause + ' inline;';

  If Func.AlignBytes > 0 Then
    Emit(Format('{$PUSH}{$CODEALIGN PROC=%d}', [Func.AlignBytes]));
  If Func.SectionName <> '' Then
    Emit(Format('// @section(%s) (honored natively by C99 backend)', [Func.SectionName]));

  If Func.IsAsync Then
    Emit(Format('function %s(%s): %s;%s', [Func.Name, ParamListStr, EmitTypeRef(
         'Task<' + Func.ReturnType + '>'), ExportClause]))
  Else If (Func.ReturnType = 'Void') Or (Func.ReturnType = '') Then
         Emit(Format('procedure %s(%s);%s', [Func.Name, ParamListStr,
              ExportClause]))
  Else
    Emit(Format('function %s(%s): %s;%s', [Func.Name, ParamListStr, EmitTypeRef(
         Func.ReturnType), ExportClause]));

  If Func.IsNaked Then
    Begin
      If Not FFreestanding Then
        Emit('{$IFDEF CPUX86_64}{$ASMMODE INTEL}{$ENDIF}{$IFDEF CPUI386}{$ASMMODE INTEL}{$ENDIF}');
      Emit('asm');
      IncIndent;
      SkipNames := TStringList.Create;
      Try
        For I := 0 To Func.Body.Count - 1 Do
          If TASTNode(Func.Body[I]) is TASTAsmStmt Then
            Begin
              SkipNames.Text := TASTAsmStmt(Func.Body[I]).AsmCode;
              For J := 0 To SkipNames.Count - 1 Do
                Begin
                  LineStr := Trim(SkipNames[J]);
                  If LineStr <> '' Then
                    Emit(LineStr);
                End;
            End;
      Finally
        SkipNames.Free;
      End;
      DecIndent;
      Emit('end;');
      If Func.AlignBytes > 0 Then
        Emit('{$POP}');
      Emit('');
      FCurrentFunc := Nil;
      Exit;
    End;

  // Local Variables
  SkipNames := TStringList.Create;
  AutoNames := TStringList.Create;
  AutoTypes := TStringList.Create;
  Try
    For I := 0 To Func.Params.Count - 1 Do
      SkipNames.Add(TASTParam(Func.Params[I]).Name);
    For I := 0 To Func.LocalVars.Count - 1 Do
      Begin
        SkipNames.Add(TASTVarDecl(Func.LocalVars[I]).Name);
        If Assigned(TASTVarDecl(Func.LocalVars[I]).InitialExpr) And
           Not (TASTVarDecl(Func.LocalVars[I]).InitialExpr is TASTMapLiteralExpr
           ) Then
          CollectAutoVarsFromExpr(TASTVarDecl(Func.LocalVars[I]).InitialExpr,
          AutoNames, AutoTypes, SkipNames);
      End;
    CollectAutoVarsFromStmts(Func.Body, AutoNames, AutoTypes, SkipNames);

    If (Func.LocalVars.Count > 0) Or (AutoNames.Count > 0) Then
      Begin
        Emit('var');
        IncIndent;
        For I := 0 To Func.LocalVars.Count - 1 Do
          Begin
            VarDecl := TASTVarDecl(Func.LocalVars[I]);
            Emit(Format('%s: %s;', [EscapePasIdent(VarDecl.Name), EmitTypeRef(VarDecl.TypeName)]
            ));
          End;
        For I := 0 To AutoNames.Count - 1 Do
          Emit(Format('%s: %s;', [EscapePasIdent(AutoNames[I]), AutoTypes[I]]));
        DecIndent;
      End;
  Finally
    SkipNames.Free;
    AutoNames.Free;
    AutoTypes.Free;
End;

Emit('begin');
IncIndent;

For I := 0 To Func.LocalVars.Count - 1 Do
  Begin
    VarDecl := TASTVarDecl(Func.LocalVars[I]);
    If Assigned(VarDecl.InitialExpr) Then
      Begin
        If VarDecl.InitialExpr is TASTMapLiteralExpr Then
          EmitMapLiteralAssign(EscapePasIdent(VarDecl.Name), VarDecl.TypeName,
                               TASTMapLiteralExpr(VarDecl.InitialExpr))
        Else If (VarDecl.InitialExpr is TASTSetLiteralExpr) And (Not IsSetType(
                VarDecl.TypeName)) Then
               EmitArrayLiteralAssign(EscapePasIdent(VarDecl.Name), VarDecl.TypeName,
                                      TASTSetLiteralExpr(VarDecl.InitialExpr))
        Else If IsDefaultCallExpr(VarDecl.InitialExpr) And
                (Pos('array[', LowerCase(ResolveAliasType(VarDecl.TypeName))) = 1) Then
               Emit(Format('FillChar(%s, SizeOf(%s), 0);', [EscapePasIdent(VarDecl.Name), EscapePasIdent(VarDecl.Name)]))
        Else
          Emit(Format('%s := %s;', [EscapePasIdent(VarDecl.Name), EmitExpr(VarDecl.InitialExpr)]
          ));
      End
    Else If (Pos('Box<', ResolveAliasType(VarDecl.TypeName)) = 1) Or (Pos('^',
            VarDecl.TypeName) = 1) Or SameText(VarDecl.TypeName, 'Pointer') Or
            SameText(VarDecl.TypeName, 'CStr') Or
            (Pos('cfn(', ResolveAliasType(VarDecl.TypeName)) = 1) Then
           Emit(Format('%s := nil;', [EscapePasIdent(VarDecl.Name)]))
    Else If IsSpanType(ResolveAliasType(VarDecl.TypeName), ValT) Or IsUnionType(VarDecl.TypeName) Then
           Emit(Format('%s := Default(%s);', [EscapePasIdent(VarDecl.Name), EmitTypeRef(VarDecl.TypeName)]))
    Else If IsMapType(VarDecl.TypeName, KeyT, ValT) Then
           Emit(Format('%s.count := 0; SetLength(%s.entries, 0);', [EscapePasIdent(VarDecl.Name)
                , EscapePasIdent(VarDecl.Name)]));
  End;

// Runtime require contract checks (Asserts)
For I := 0 To Func.Requires.Count - 1 Do
  Begin
    If FFreestanding Then
      Emit(Format(
        'if not (%s) then DelSafePanic(PChar(''Pre-condition (require) violation in %s''#0), PChar(%s#0), %d);',
        [EmitExpr(TASTExpr(Func.Requires[I])), Func.Name,
         EscapePascalString(FModule.Name), TASTExpr(Func.Requires[I]).Line]))
    Else
      Emit(Format(
           'Assert(%s, ''Pre-condition (require) violation in function %s'');', [
           EmitExpr(TASTExpr(Func.Requires[I])), Func.Name]));
  End;

// Body
FActiveDefers.Clear;
FLoopDeferBase := 0;
FRaiiNames.Clear;
FRaiiTypes.Clear;
FLoopRaiiBase := 0;
FCurrentScopeList := Func.Body;
For I := 0 To Func.LocalVars.Count - 1 Do
  If Not TASTVarDecl(Func.LocalVars[I]).SkipAutoDrop Then
    RegisterRaiiVar(TASTVarDecl(Func.LocalVars[I]).Name, TASTVarDecl(Func.
                                                                     LocalVars[I])
    .TypeName, Func.Body);
EmitStmtList(Func.Body);
FActiveDefers.Clear;

If (Func.Body.Count = 0) Or Not (Func.Body[Func.Body.Count - 1] is
   TASTReturnStmt) Then
  Begin
    For I := 0 To Func.Ensures.Count - 1 Do
      If FFreestanding Then
        Emit(Format(
          'if not (%s) then DelSafePanic(PChar(''Post-condition (ensure) violation in %s''#0), PChar(%s#0), %d);',
          [EmitExpr(TASTExpr(Func.Ensures[I])), Func.Name,
           EscapePascalString(FModule.Name), TASTExpr(Func.Ensures[I]).Line]))
      Else
        Emit(Format(
             'Assert(%s, ''Post-condition (ensure) violation in function %s'');',
             [EmitExpr(TASTExpr(Func.Ensures[I])), Func.Name]));
    If FRaiiNames.Count > 0 Then
      EmitActiveRaii(0);
    If Func.IsAsync And (Func.IsProcedure Or (Func.ReturnType = 'Void') Or (Func
       .ReturnType = '')) Then
      Begin
        Emit(Format(

      'Result := Default(%s); Result.state := nil; Result.is_completed := True;'
             ,
             [EmitTypeRef('Task<' + Func.ReturnType + '>')]));
      End;
  End;
FRaiiNames.Clear;
FRaiiTypes.Clear;
FCurrentScopeList := Nil;

DecIndent;
Emit('end;');
If Func.AlignBytes > 0 Then
  Emit('{$POP}');
Emit('');
End;

Procedure TDelSafeEmitterPascal.EmitProgramBlock(Prog: TASTProgramBlock);

Var 
  I: Integer;
  VarDecl: TASTVarDecl;
  KeyT, ValT: string;
  SkipNames, AutoNames, AutoTypes: TStringList;
Begin
  FCurrentFunc := Nil;
  FProgramBlock := Prog;
  SkipNames := TStringList.Create;
  AutoNames := TStringList.Create;
  AutoTypes := TStringList.Create;
  Try
    For I := 0 To Prog.LocalVars.Count - 1 Do
      Begin
        SkipNames.Add(TASTVarDecl(Prog.LocalVars[I]).Name);
        If Assigned(TASTVarDecl(Prog.LocalVars[I]).InitialExpr) And
           Not (TASTVarDecl(Prog.LocalVars[I]).InitialExpr is TASTMapLiteralExpr
           ) Then
          CollectAutoVarsFromExpr(TASTVarDecl(Prog.LocalVars[I]).InitialExpr,
          AutoNames, AutoTypes, SkipNames);
      End;
    CollectAutoVarsFromStmts(Prog.Body, AutoNames, AutoTypes, SkipNames);

    If (Prog.LocalVars.Count > 0) Or (AutoNames.Count > 0) Then
      Begin
        Emit('var');
        IncIndent;
        For I := 0 To Prog.LocalVars.Count - 1 Do
          Begin
            VarDecl := TASTVarDecl(Prog.LocalVars[I]);
            Emit(Format('%s: %s;', [EscapePasIdent(VarDecl.Name), EmitTypeRef(VarDecl.TypeName)]
            ));
          End;
        For I := 0 To AutoNames.Count - 1 Do
          Emit(Format('%s: %s;', [EscapePasIdent(AutoNames[I]), AutoTypes[I]]));
        DecIndent;
      End;
  Finally
    SkipNames.Free;
    AutoNames.Free;
    AutoTypes.Free;
End;

Emit('begin');
IncIndent;
If Not FFreestanding Then
  Begin
    Emit('{$IFNDEF PAS2JS}');
    Emit('SetMultiByteConversionCodePage(CP_UTF8);');
    Emit('SetTextCodePage(Output, CP_UTF8);');
    Emit('SetTextCodePage(Input, CP_UTF8);');
    Emit('{$IFDEF WINDOWS}');
    Emit('DelSafeSetConsoleOutputCP(65001);');
    Emit('DelSafeSetConsoleCP(65001);');
    Emit('{$ENDIF}');
    Emit('{$ENDIF}');
  End;
If Assigned(FModule) Then
  Begin
    For I := 0 To FModule.ModuleVars.Count - 1 Do
      Begin
        VarDecl := TASTVarDecl(FModule.ModuleVars[I]);
        If Assigned(VarDecl.InitialExpr) Then
          Begin
            If VarDecl.InitialExpr is TASTMapLiteralExpr Then
              EmitMapLiteralAssign(EscapePasIdent(VarDecl.Name), VarDecl.TypeName,
                                   TASTMapLiteralExpr(VarDecl.InitialExpr))
            Else If (VarDecl.InitialExpr is TASTSetLiteralExpr) And (Not
                    IsSetType(VarDecl.TypeName)) Then
                   EmitArrayLiteralAssign(EscapePasIdent(VarDecl.Name), VarDecl.TypeName,
                                          TASTSetLiteralExpr(VarDecl.InitialExpr
                   ))
            Else If IsDefaultCallExpr(VarDecl.InitialExpr) And
                    (Pos('array[', LowerCase(ResolveAliasType(VarDecl.TypeName))) = 1) Then
                   Emit(Format('FillChar(%s, SizeOf(%s), 0);', [EscapePasIdent(VarDecl.Name), EscapePasIdent(VarDecl.Name)]))
            Else
              Emit(Format('%s := %s;', [EscapePasIdent(VarDecl.Name), EmitExpr(VarDecl.
                   InitialExpr)]));
          End
        Else If (Pos('Box<', ResolveAliasType(VarDecl.TypeName)) = 1) Or (Pos(
                '^', VarDecl.TypeName) = 1) Or SameText(VarDecl.TypeName,
                'Pointer') Then
               Emit(Format('%s := nil;', [EscapePasIdent(VarDecl.Name)]))
        Else If IsMapType(VarDecl.TypeName, KeyT, ValT) Then
               Emit(Format('%s.count := 0; SetLength(%s.entries, 0);', [EscapePasIdent(VarDecl.
                    Name), EscapePasIdent(VarDecl.Name)]));
      End;
    For I := 0 To FModule.InitProcs.Count - 1 Do
      Emit(Format('%s;', [FModule.InitProcs[I]]));
  End;

For I := 0 To Prog.LocalVars.Count - 1 Do
  Begin
    VarDecl := TASTVarDecl(Prog.LocalVars[I]);
    If Assigned(VarDecl.InitialExpr) Then
      Begin
        If VarDecl.InitialExpr is TASTMapLiteralExpr Then
          EmitMapLiteralAssign(EscapePasIdent(VarDecl.Name), VarDecl.TypeName,
                               TASTMapLiteralExpr(VarDecl.InitialExpr))
        Else If (VarDecl.InitialExpr is TASTSetLiteralExpr) And (Not IsSetType(
                VarDecl.TypeName)) Then
               EmitArrayLiteralAssign(EscapePasIdent(VarDecl.Name), VarDecl.TypeName,
                                      TASTSetLiteralExpr(VarDecl.InitialExpr))
        Else If IsDefaultCallExpr(VarDecl.InitialExpr) And
                (Pos('array[', LowerCase(ResolveAliasType(VarDecl.TypeName))) = 1) Then
               Emit(Format('FillChar(%s, SizeOf(%s), 0);', [EscapePasIdent(VarDecl.Name), EscapePasIdent(VarDecl.Name)]))
        Else
          Emit(Format('%s := %s;', [EscapePasIdent(VarDecl.Name), EmitExpr(VarDecl.InitialExpr)]
          ));
      End
    Else If (Pos('Box<', ResolveAliasType(VarDecl.TypeName)) = 1) Or (Pos('^',
            VarDecl.TypeName) = 1) Or SameText(VarDecl.TypeName, 'Pointer') Or
            SameText(VarDecl.TypeName, 'CStr') Or
            (Pos('cfn(', ResolveAliasType(VarDecl.TypeName)) = 1) Then
           Emit(Format('%s := nil;', [EscapePasIdent(VarDecl.Name)]))
    Else If IsSpanType(ResolveAliasType(VarDecl.TypeName), ValT) Or IsUnionType(VarDecl.TypeName) Then
           Emit(Format('%s := Default(%s);', [EscapePasIdent(VarDecl.Name), EmitTypeRef(VarDecl.TypeName)]))
    Else If IsMapType(VarDecl.TypeName, KeyT, ValT) Then
           Emit(Format('%s.count := 0; SetLength(%s.entries, 0);', [EscapePasIdent(VarDecl.Name)
                , EscapePasIdent(VarDecl.Name)]));
  End;

If Assigned(FModule) And (FModule.FiniProcs.Count > 0) Then
  Begin
    Emit('try');
    IncIndent;
  End;

FActiveDefers.Clear;
FLoopDeferBase := 0;
FRaiiNames.Clear;
FRaiiTypes.Clear;
FLoopRaiiBase := 0;
FCurrentScopeList := Prog.Body;
For I := 0 To Prog.LocalVars.Count - 1 Do
  If Not TASTVarDecl(Prog.LocalVars[I]).SkipAutoDrop Then
    RegisterRaiiVar(TASTVarDecl(Prog.LocalVars[I]).Name, TASTVarDecl(Prog.
                                                                     LocalVars[I])
    .TypeName, Prog.Body);
EmitStmtList(Prog.Body);
FActiveDefers.Clear;
If (Prog.Body.Count = 0) Or Not (Prog.Body[Prog.Body.Count - 1] is
   TASTReturnStmt) Then
  Begin
    If FRaiiNames.Count > 0 Then
      EmitActiveRaii(0);
  End;
FRaiiNames.Clear;
FRaiiTypes.Clear;
FCurrentScopeList := Nil;

If Assigned(FModule) And (FModule.FiniProcs.Count > 0) Then
  Begin
    DecIndent;
    Emit('finally');
    IncIndent;
    For I := FModule.FiniProcs.Count - 1 Downto 0 Do
      Emit(Format('%s;', [FModule.FiniProcs[I]]));
    DecIndent;
    Emit('end;');
  End;

DecIndent;
Emit('end.');
End;

Function TDelSafeEmitterPascal.BuildFuncSig(Func: TASTFunction): string;

Var 
  J: Integer;
  Param: TASTParam;
  ParamListStr, ModStr, LibClause, ParamType, ExportClause: string;
Begin
  If SameText(Func.Name, 'Abs') Or SameText(Func.Name, 'Min') Or SameText(Func.
     Name, 'Max') Or SameText(Func.Name, 'Clamp') Then
    Exit('');
  If Func.IsExtern Then
    Begin
      If (Func.ExternAbi = 'pascal') Or (Func.ExternLib = 'pascal') Or (
         LowerCase(Func.ExternLib) = 'unit') Then
        Exit('');

      If (Func.ExternLib = '') And ((Func.Name = 'sin') Or (Func.Name = 'cos')
         Or (Func.Name = 'sqrt')) Then
        Exit('');

      If Func.ExternAbi = 'asm' Then
        Begin
          If Func.LinkName <> '' Then
            LibClause := Format(' external name ''%s'';', [Func.LinkName])
          Else If Func.ExternLib <> '' Then
            LibClause := Format(' external name ''%s'';', [Func.ExternLib])
          Else
            LibClause := Format(' external name ''%s'';', [Func.Name]);
        End
      Else If (Func.ExternLib <> '') And
              ((LowerCase(ExtractFileExt(Trim(Func.ExternLib))) = '.a') Or
               (LowerCase(ExtractFileExt(Trim(Func.ExternLib))) = '.lib') Or
               SameText(Trim(Func.ExternLib), 'static')) Then
        Begin
          If Func.LinkName <> '' Then
            LibClause := Format(' external name ''%s'';', [Func.LinkName])
          Else
            LibClause := ' external;';
        End
      Else If Func.ExternLib <> '' Then
        Begin
          If Func.LinkName <> '' Then
            LibClause := Format(' external ''%s'' name ''%s'';', [ResolvePascalExternLib(Func.ExternLib), Func.LinkName])
          Else
            LibClause := Format(' external ''%s'';', [ResolvePascalExternLib(Func.ExternLib)]);
        End
      Else
        Begin
          If Func.LinkName <> '' Then
            LibClause := Format(' external {$IFDEF WINDOWS}''msvcrt''{$ELSE}''c''{$ENDIF} name ''%s'';', [Func.LinkName])
          Else
            LibClause := ' external {$IFDEF WINDOWS}''msvcrt''{$ELSE}''c''{$ENDIF};';
        End;

      ParamListStr := '';
      For J := 0 To Func.Params.Count - 1 Do
        Begin
          Param := TASTParam(Func.Params[J]);
          Case Param.Ownership Of 
            owMutBorrow: ModStr := 'var ';
            owOut:       ModStr := 'out ';
            owBorrow:    ModStr := 'const ';
            Else
              ModStr := '';
          End;
          ParamType := EmitTypeRef(Param.TypeName);
          If SameText(Param.TypeName, 'String') Then ParamType := 'PChar';
          ParamListStr := ParamListStr + Format('%s%s: %s', [ModStr, EscapePasIdent(Param.Name),
                          ParamType]);
          If J < Func.Params.Count - 1 Then
            ParamListStr := ParamListStr + '; ';
        End;

      If Func.IsVariadic Then ModStr := ' cdecl; varargs;' Else ModStr := ' cdecl;';
      If (Func.ReturnType = 'Void') Or (Func.ReturnType = '') Then
        Result := Format('procedure %s(%s);%s%s', [Func.Name, ParamListStr, ModStr,
                  LibClause])
      Else
        Begin
          ParamType := EmitTypeRef(Func.ReturnType);
          If SameText(Func.ReturnType, 'String') Then ParamType := 'PChar';
          Result := Format('function %s(%s): %s;%s%s', [Func.Name,
                    ParamListStr, ParamType, ModStr, LibClause]);
        End;
      If Func.IsNoReturn Then Result := Result + ' noreturn;';
      Exit;
    End;

  ParamListStr := '';
  For J := 0 To Func.Params.Count - 1 Do
    Begin
      Param := TASTParam(Func.Params[J]);
      Case Param.Ownership Of 
        owMutBorrow: ModStr := 'var ';
        owOut:       ModStr := 'out ';
        owBorrow:    ModStr := 'const ';
        owTake:      ModStr := '';
        Else
          ModStr := 'const ';
      End;
      ParamListStr := ParamListStr + Format('%s%s: %s', [ModStr, EscapePasIdent(Param.Name),
                      EmitTypeRef(Param.TypeName)]);
      If J < Func.Params.Count - 1 Then
        ParamListStr := ParamListStr + '; ';
    End;

  ExportClause := '';
  If Func.IsExport Or Func.IsCdecl Then
  Begin
    If SameText(Func.ExportAbi, 'stdcall') Then
      ExportClause := ' {$IFDEF WINDOWS}stdcall{$ELSE}cdecl{$ENDIF};'
    Else
      ExportClause := ' cdecl;';
  End;
  If Func.IsNoReturn Then
    ExportClause := ExportClause + ' noreturn;';

  If Func.IsAsync Then
    Result := Format('function %s(%s): %s;%s', [Func.Name, ParamListStr,
              EmitTypeRef('Task<' + Func.ReturnType + '>'), ExportClause])
  Else If (Func.ReturnType = 'Void') Or (Func.ReturnType = '') Then
         Result := Format('procedure %s(%s);%s', [Func.Name, ParamListStr,
                   ExportClause])
  Else
    Result := Format('function %s(%s): %s;%s', [Func.Name, ParamListStr,
              EmitTypeRef(Func.ReturnType), ExportClause]);
End;

Function TDelSafeEmitterPascal.BuildRecordConstructorSig(Rec: TASTRecordDecl):

                                                                          string
;

Var 
  I: Integer;
  Field: TASTRecordField;
  CtorParams: string;
Begin
  If Rec.IsUnion Or RecordHasInlineArrayField(Rec) Then Exit('');
  CtorParams := '';
  For I := 0 To Rec.Fields.Count - 1 Do
    Begin
      Field := TASTRecordField(Rec.Fields[I]);
      CtorParams := CtorParams + Format('const A_%s: %s', [Field.Name,
                    EmitTypeRef(Field.TypeName)]);
      If I < Rec.Fields.Count - 1 Then
        CtorParams := CtorParams + '; ';
    End;
  Result := Format('function %s(%s): T%s;', [Rec.Name, CtorParams, Rec.Name]);
End;

Procedure TDelSafeEmitterPascal.EmitRuntimeTypeDecls(Const RefText: String;
                                                    MapTags, MapKeys, MapVals:
                                                    TStringList; AsUnit: Boolean
                                                    ; SkipCoreRuntime: Boolean);

Var 
  I: Integer;
  NeedFloat64, NeedFloat32, NeedPtr, NeedDyn, NeedResult, NeedTask, NeedOption,
  HasBuiltinMap, HasAnyType: Boolean;
Begin
  NeedFloat64 := (Not SkipCoreRuntime) And (Pos('Float64', RefText) > 0);
  NeedFloat32 := (Not SkipCoreRuntime) And (Pos('Float32', RefText) > 0);
  NeedPtr := (Not SkipCoreRuntime) And ((Pos('PDelSafePtr_', RefText) > 0) Or
             (FVolatileReadTypes.Count > 0) Or (FVolatileWriteTypes.Count > 0));
  NeedDyn := (Not SkipCoreRuntime) And ((Pos('TDelSafeDyn_', RefText) > 0) Or (
             Pos('DelSafeDynPop_', RefText) > 0) Or
             (Pos('DelSafeStrSplit', RefText) > 0) Or (Pos('DelSafeStrJoin',
             RefText) > 0) Or
             (Pos('DelSafeListDir', RefText) > 0) Or
             (Pos('DelSafeReadFileBytes', RefText) > 0) Or
             (Pos('DelSafeWriteFileBytes', RefText) > 0) Or
             (Pos('DelSafeOsRandomBytes', RefText) > 0) Or
             (Pos('DelSafeExecProcess', RefText) > 0) Or
             (Pos('DelSafeSocket', RefText) > 0));
  NeedResult := (Not SkipCoreRuntime) And ((Pos('TDelSafeResult', RefText) > 0)
                Or (Pos('TResultDoubleError', RefText) > 0) Or
                (Pos('DelSafeOk(', RefText) > 0) Or (Pos('DelSafeErr(', RefText) >
                0));
  NeedTask := False;
  NeedOption := (Not SkipCoreRuntime) And ((Pos('TDelSafeOption', RefText) > 0)
                Or (Pos('DelSafeSome(', RefText) > 0) Or
                (Pos('DelSafeNone(', RefText) > 0));
  HasBuiltinMap := False;
  For I := 0 To MapTags.Count - 1 Do
    If IsBuiltinMapSideType(MapKeys[I]) And IsBuiltinMapSideType(MapVals[I])
      Then
      Begin
        HasBuiltinMap := True;
        Break;
      End;
  HasAnyType := NeedFloat64 Or NeedFloat32 Or NeedPtr Or NeedDyn Or NeedResult
                Or NeedTask Or NeedOption Or HasBuiltinMap Or
                (AsUnit And (Not SkipCoreRuntime) And ((Pos('DelSafeTryStrToInt', RefText) > 0) Or (Pos('DelSafeTryStrToFloat', RefText) > 0)));
  If Not HasAnyType Then Exit;

  If AsUnit Then
    Emit('// --- DelSafe Runtime Helpers & Monads ---')
  Else
    Emit('// --- DelSafe Runtime Helpers ---');

  If NeedFloat64 Or NeedFloat32 Or NeedDyn Or NeedResult Then
    Begin
      Emit('type');
      If NeedFloat64 Then Emit('  Float64 = Double;');
      If NeedFloat32 Then Emit('  Float32 = Single;');
      If NeedDyn Then
        Begin
          Emit(

'  TDelSafeDyn_Int8 = array of Int8; TDelSafeDyn_Int16 = array of Int16; TDelSafeDyn_Int32 = array of Int32; TDelSafeDyn_Int64 = array of Int64;'
          );
          Emit(

'  TDelSafeDyn_UInt8 = array of UInt8; TDelSafeDyn_UInt16 = array of UInt16; TDelSafeDyn_UInt32 = array of UInt32; TDelSafeDyn_UInt64 = array of UInt64;'
          );
          Emit(

'  TDelSafeDyn_Float32 = array of Single; TDelSafeDyn_Float64 = array of Double; TDelSafeDyn_Bool = array of Boolean; TDelSafeDyn_Char = array of Char;'
          );
          Emit('  TDelSafeDyn_String = array of String;');
          Emit(

              '  {$IFNDEF PAS2JS}TDelSafeDyn_Pointer = array of Pointer;{$ENDIF}'
          );
        End;
      If NeedResult Then
        Begin
          Emit('  generic TDelSafeResult<TVal, TErr> = record');
          Emit('    is_ok: Boolean;');
          Emit('    is_err: Boolean;');
          Emit('    value: TVal;');
          Emit('    error: TErr;');
          Emit('    str_val: String;');
          Emit('    err_str: String;');
          Emit('  end;');
          Emit(

             '  TResultDoubleError = specialize TDelSafeResult<Double, Integer>;'
          );
        End;
      Emit('');
    End;

  If NeedPtr Then
    Begin
      Emit('{$IFNDEF PAS2JS}');
      Emit('type');
      Emit(

'  PDelSafePtr_Int8 = ^Int8; PDelSafePtr_Int16 = ^Int16; PDelSafePtr_Int32 = ^Int32; PDelSafePtr_Int64 = ^Int64;'
      );
      Emit(

'  PDelSafePtr_UInt8 = ^UInt8; PDelSafePtr_UInt16 = ^UInt16; PDelSafePtr_UInt32 = ^UInt32; PDelSafePtr_UInt64 = ^UInt64; PDelSafePtr_USize = ^PtrUInt; PDelSafePtr_ISize = ^PtrInt;'
      );
      Emit(
'  PDelSafePtr_CChar = ^ShortInt; PDelSafePtr_CShort = ^SmallInt; PDelSafePtr_CInt = ^LongInt; PDelSafePtr_CUInt = ^LongWord;'
      );
      Emit(

'  PDelSafePtr_Float32 = ^Single; PDelSafePtr_Float64 = ^Double; PDelSafePtr_Bool = ^Boolean; PDelSafePtr_Char = ^Char; PDelSafePtr_String = ^String;'
      );
      Emit('{$ENDIF}');
      Emit('');
    End;

  If NeedTask Then
    Begin
      Emit('type');
      Emit('  generic TDelSafeTask<TVal> = record');
      Emit('    is_completed: Boolean;');
      Emit('    value: TVal;');
      Emit('  end;');
      Emit('');
    End;

  If NeedOption Then
    Begin
      Emit('type');
      Emit('  TDelSafeOption = record');
      Emit('    is_some: Boolean;');
      Emit('    is_none: Boolean;');
      Emit('    num_val: Double;');
      Emit('    str_val: String;');
      Emit('  end;');
      Emit('');
    End;

  If HasBuiltinMap Then
    Begin
      Emit('type');
      EmitMapRuntimeDecls(MapTags, MapKeys, MapVals, True);
      Emit('');
    End;

  If AsUnit And (Not SkipCoreRuntime) And ((Pos('DelSafeTryStrToInt', RefText) > 0) Or (Pos('DelSafeTryStrToFloat', RefText) > 0)) Then
    Begin
      Emit('type');
      If Pos('DelSafeTryStrToInt', RefText) > 0 Then
        Begin
          Emit('  TDelSafeOpt_Int32 = record');
          Emit('    is_some: Boolean;');
          Emit('    is_none: Boolean;');
          Emit('    value: Int32;');
          Emit('  end;');
        End;
      If Pos('DelSafeTryStrToFloat', RefText) > 0 Then
        Begin
          Emit('  TDelSafeOpt_Float64 = record');
          Emit('    is_some: Boolean;');
          Emit('    is_none: Boolean;');
          Emit('    value: Double;');
          Emit('  end;');
        End;
      Emit('');
    End;
End;

Procedure TDelSafeEmitterPascal.EmitRuntimeHelpersInterface(Const RefText: String
);

Var 
  NeedResult, NeedOption, NeedFileIO, NeedJson, NeedSockets, NeedSync, NeedSignal,
  EmittedAny: Boolean;
Begin
  EmittedAny := False;
  NeedResult := (Pos('DelSafeOk(', RefText) > 0) Or (Pos('DelSafeErr(', RefText) >
                0);
  NeedOption := (Pos('DelSafeSome(', RefText) > 0) Or (Pos('DelSafeNone(', RefText
                ) > 0);
  NeedFileIO := (Pos('DelSafeFileExists', RefText) > 0) Or (Pos('DelSafeReadFile',
                RefText) > 0) Or
                (Pos('DelSafeWriteFile', RefText) > 0) Or (Pos('DelSafeCreateDir',
                RefText) > 0) Or
                (Pos('DelSafeRemoveDir', RefText) > 0) Or (Pos('DelSafeDeleteFile'
                , RefText) > 0) Or
                (Pos('DelSafeDirExists', RefText) > 0) Or (Pos('DelSafeFileSize',
                RefText) > 0) Or
                (Pos('DelSafeListDir', RefText) > 0) Or (Pos('DelSafeCopyFile',
                RefText) > 0) Or
                (Pos('DelSafeRenameFile', RefText) > 0) Or
                (Pos('DelSafeReadFileBytes', RefText) > 0) Or
                (Pos('DelSafeWriteFileBytes', RefText) > 0);
  NeedJson := (Pos('DelSafeJson', RefText) > 0);
  NeedSockets := (Pos('DelSafeSocket', RefText) > 0);
  NeedSignal := (Pos('DelSafeSignal', RefText) > 0);

  If NeedResult Then
    Begin
      Emit('function DelSafeOk(const V: Double): TResultDoubleError; overload;');
      Emit('function DelSafeOk(const V: String): TResultDoubleError; overload;');
      Emit('function DelSafeOk(const V: Boolean): TResultDoubleError; overload;')
      ;
      Emit('function DelSafeErr(const E: Integer): TResultDoubleError; overload;'
      );
      Emit('function DelSafeErr(const E: String): TResultDoubleError; overload;')
      ;
      EmittedAny := True;
    End;
  If NeedOption Then
    Begin
      Emit('function DelSafeSome(const V: Double): TDelSafeOption; overload;');
      Emit('function DelSafeSome(const V: String): TDelSafeOption; overload;');
      Emit('function DelSafeSome(const V: Boolean): TDelSafeOption; overload;');
      Emit('function DelSafeNone(): TDelSafeOption;');
      EmittedAny := True;
    End;
  If Pos('DelSafeDynPop_Int8', RefText) > 0 Then
    Begin
      Emit('function DelSafeDynPop_Int8(var A: TDelSafeDyn_Int8): Int8;');
      EmittedAny := True;
    End;
  If Pos('DelSafeDynPop_Int16', RefText) > 0 Then
    Begin
      Emit('function DelSafeDynPop_Int16(var A: TDelSafeDyn_Int16): Int16;');
      EmittedAny := True;
    End;
  If Pos('DelSafeDynPop_Int32', RefText) > 0 Then
    Begin
      Emit('function DelSafeDynPop_Int32(var A: TDelSafeDyn_Int32): Int32;');
      EmittedAny := True;
    End;
  If Pos('DelSafeDynPop_Int64', RefText) > 0 Then
    Begin
      Emit('function DelSafeDynPop_Int64(var A: TDelSafeDyn_Int64): Int64;');
      EmittedAny := True;
    End;
  If Pos('DelSafeDynPop_UInt8', RefText) > 0 Then
    Begin
      Emit('function DelSafeDynPop_UInt8(var A: TDelSafeDyn_UInt8): UInt8;');
      EmittedAny := True;
    End;
  If Pos('DelSafeDynPop_UInt16', RefText) > 0 Then
    Begin
      Emit('function DelSafeDynPop_UInt16(var A: TDelSafeDyn_UInt16): UInt16;');
      EmittedAny := True;
    End;
  If Pos('DelSafeDynPop_UInt32', RefText) > 0 Then
    Begin
      Emit('function DelSafeDynPop_UInt32(var A: TDelSafeDyn_UInt32): UInt32;');
      EmittedAny := True;
    End;
  If Pos('DelSafeDynPop_UInt64', RefText) > 0 Then
    Begin
      Emit('function DelSafeDynPop_UInt64(var A: TDelSafeDyn_UInt64): UInt64;');
      EmittedAny := True;
    End;
  If Pos('DelSafeDynPop_Float32', RefText) > 0 Then
    Begin
      Emit('function DelSafeDynPop_Float32(var A: TDelSafeDyn_Float32): Single;');
      EmittedAny := True;
    End;
  If Pos('DelSafeDynPop_Float64', RefText) > 0 Then
    Begin
      Emit('function DelSafeDynPop_Float64(var A: TDelSafeDyn_Float64): Double;');
      EmittedAny := True;
    End;
  If Pos('DelSafeDynPop_Bool', RefText) > 0 Then
    Begin
      Emit('function DelSafeDynPop_Bool(var A: TDelSafeDyn_Bool): Boolean;');
      EmittedAny := True;
    End;
  If Pos('DelSafeDynPop_Char', RefText) > 0 Then
    Begin
      Emit('function DelSafeDynPop_Char(var A: TDelSafeDyn_Char): Char;');
      EmittedAny := True;
    End;
  If Pos('DelSafeDynPop_String', RefText) > 0 Then
    Begin
      Emit('function DelSafeDynPop_String(var A: TDelSafeDyn_String): String;');
      EmittedAny := True;
    End;
  If Pos('DelSafeDynPop_Pointer', RefText) > 0 Then
    Begin
      Emit(

'{$IFNDEF PAS2JS}function DelSafeDynPop_Pointer(var A: TDelSafeDyn_Pointer): Pointer;{$ENDIF}'
      );
      EmittedAny := True;
    End;
  If Pos('DelSafeCharAt', RefText) > 0 Then
    Begin
      Emit('function DelSafeCharAt(const S: string; Index: Cardinal): string;');
      EmittedAny := True;
    End;
  If Pos('DelSafeCStrToString', RefText) > 0 Then
    Begin
      Emit('function DelSafeCStrToString(const P: PChar): String;');
      EmittedAny := True;
    End;
  If Pos('DelSafeByteAt', RefText) > 0 Then
    Begin
      Emit('function DelSafeByteAt(const S: string; Index: LongInt): LongInt;');
      EmittedAny := True;
    End;
  If Pos('DelSafeCharFromByte', RefText) > 0 Then
    Begin
      Emit('function DelSafeCharFromByte(B: LongInt): string;');
      EmittedAny := True;
    End;
  If Pos('DelSafeSubstring', RefText) > 0 Then
    Begin
      Emit(

      'function DelSafeSubstring(const S: string; Start, Len: Cardinal): string;'
      );
      EmittedAny := True;
    End;
  If Pos('DelSafeIfThen', RefText) > 0 Then
    Begin
      Emit('generic function DelSafeIfThen<T>(Cond: Boolean; const A, B: T): T;')
      ;
      EmittedAny := True;
    End;
  If Pos('DelSafeMin', RefText) > 0 Then
    Begin
      Emit('generic function DelSafeMin<T>(const A, B: T): T;');
      EmittedAny := True;
    End;
  If Pos('DelSafeMax', RefText) > 0 Then
    Begin
      Emit('generic function DelSafeMax<T>(const A, B: T): T;');
      EmittedAny := True;
    End;
  If Pos('DelSafeClamp', RefText) > 0 Then
    Begin
      Emit('generic function DelSafeClamp<T>(const V, Lo, Hi: T): T;');
      EmittedAny := True;
    End;
  If Pos('DelSafeStrTrim', RefText) > 0 Then
    Begin
      Emit('function DelSafeStrTrim(const S: string): string;');
      EmittedAny := True;
    End;
  If Pos('DelSafeUpperCase', RefText) > 0 Then
    Begin
      Emit('function DelSafeUpperCase(const S: string): string;');
      EmittedAny := True;
    End;
  If Pos('DelSafeLowerCase', RefText) > 0 Then
    Begin
      Emit('function DelSafeLowerCase(const S: string): string;');
      EmittedAny := True;
    End;
  If Pos('DelSafeStartsWith', RefText) > 0 Then
    Begin
      Emit('function DelSafeStartsWith(const S, Prefix: string): Boolean;');
      EmittedAny := True;
    End;
  If Pos('DelSafeEndsWith', RefText) > 0 Then
    Begin
      Emit('function DelSafeEndsWith(const S, Suffix: string): Boolean;');
      EmittedAny := True;
    End;
  If Pos('DelSafeStrContains', RefText) > 0 Then
    Begin
      Emit('function DelSafeStrContains(const S, Sub: string): Boolean;');
      EmittedAny := True;
    End;
  If Pos('DelSafeIndexOf', RefText) > 0 Then
    Begin
      Emit('function DelSafeIndexOf(const S, Sub: string): Int32;');
      EmittedAny := True;
    End;
  If Pos('DelSafeStrReplace', RefText) > 0 Then
    Begin
      Emit('function DelSafeStrReplace(const S, OldStr, NewStr: string): string;'
      );
      EmittedAny := True;
    End;
  If Pos('DelSafeStrSplit', RefText) > 0 Then
    Begin
      Emit('function DelSafeStrSplit(const S, Sep: string): TDelSafeDyn_String;');
      EmittedAny := True;
    End;
  If Pos('DelSafeStrJoin', RefText) > 0 Then
    Begin
      Emit(

'function DelSafeStrJoin(const Parts: TDelSafeDyn_String; const Sep: string): string;'
      );
      EmittedAny := True;
    End;
  If Pos('DelSafePadLeft', RefText) > 0 Then
    Begin
      Emit(

'function DelSafePadLeft(const S: string; Width: Int32; const Pad: string): string;'
      );
      EmittedAny := True;
    End;
  If Pos('DelSafePadRight', RefText) > 0 Then
    Begin
      Emit(

'function DelSafePadRight(const S: string; Width: Int32; const Pad: string): string;'
      );
      EmittedAny := True;
    End;
  If Pos('DelSafeRepeatStr', RefText) > 0 Then
    Begin
      Emit('function DelSafeRepeatStr(const S: string; Count: Int32): string;');
      EmittedAny := True;
    End;
  If Pos('DelSafeStrToFloat', RefText) > 0 Then
    Begin
      Emit('function DelSafeStrToFloat(const S: string): Double;');
      EmittedAny := True;
    End;
  If Pos('DelSafeTryStrToInt', RefText) > 0 Then
    Begin
      Emit('function DelSafeTryStrToInt(const S: string): TDelSafeOpt_Int32;');
      EmittedAny := True;
    End;
  If Pos('DelSafeTryStrToFloat', RefText) > 0 Then
    Begin
      Emit('function DelSafeTryStrToFloat(const S: string): TDelSafeOpt_Float64;');
      EmittedAny := True;
    End;
  If Pos('DelSafeRound', RefText) > 0 Then
    Begin
      Emit('function DelSafeRound(V: Double): Double;');
      EmittedAny := True;
    End;
  If Pos('DelSafeRandomInt', RefText) > 0 Then
    Begin
      Emit('function DelSafeRandomInt(MinV, MaxV: Int32): Int32;');
      EmittedAny := True;
    End;
  If Pos('DelSafeRandomFloat', RefText) > 0 Then
    Begin
      Emit('function DelSafeRandomFloat(): Double;');
      EmittedAny := True;
    End;
  If Pos('DelSafeReadLn', RefText) > 0 Then
    Begin
      Emit('function DelSafeReadLn(): string;');
      EmittedAny := True;
    End;
  If Pos('DelSafeGetEnv', RefText) > 0 Then
    Begin
      Emit('function DelSafeGetEnv(const AName: string): string;');
      EmittedAny := True;
    End;
  If Pos('DelSafeSetEnv', RefText) > 0 Then
    Begin
      Emit('function DelSafeSetEnv(const AName, AVal: string): Boolean;');
      EmittedAny := True;
    End;
  If Pos('DelSafeHasEnv', RefText) > 0 Then
    Begin
      Emit('function DelSafeHasEnv(const AName: string): Boolean;');
      EmittedAny := True;
    End;
  If Pos('DelSafeUnsetEnv', RefText) > 0 Then
    Begin
      Emit('function DelSafeUnsetEnv(const AName: string): Boolean;');
      EmittedAny := True;
    End;
  If Pos('DelSafeGetCwd', RefText) > 0 Then
    Begin
      Emit('function DelSafeGetCwd(): string;');
      EmittedAny := True;
    End;
  If Pos('DelSafeSetCwd', RefText) > 0 Then
    Begin
      Emit('function DelSafeSetCwd(const APath: string): Boolean;');
      EmittedAny := True;
    End;
  If Pos('DelSafeGetTempDir', RefText) > 0 Then
    Begin
      Emit('function DelSafeGetTempDir(): string;');
      EmittedAny := True;
    End;
  If NeedFileIO Then
    Begin
      Emit('function DelSafeFileExists(const APath: string): Boolean;');
      Emit('function DelSafeReadFile(const APath: string): string;');
      Emit(

'function DelSafeWriteFile(const APath: string; const AContent: string): Boolean;'
      );
      Emit('function DelSafeCreateDir(const APath: string): Boolean;');
      Emit('function DelSafeRemoveDir(const APath: string): Boolean;');
      Emit('function DelSafeDeleteFile(const APath: string): Boolean;');
      Emit('function DelSafeDirExists(const APath: string): Boolean;');
      Emit(

'function DelSafeFileSize(const APath: string): {$IFDEF PAS2JS}NativeInt{$ELSE}Int64{$ENDIF};'
      );
      If Pos('DelSafeListDir', RefText) > 0 Then Emit(

               'function DelSafeListDir(const APath: string): TDelSafeDyn_String;'
        );
      If Pos('DelSafeCopyFile', RefText) > 0 Then Emit(

                   'function DelSafeCopyFile(const ASrc, ADst: string): Boolean;'
        );
      If Pos('DelSafeRenameFile', RefText) > 0 Then Emit(

                 'function DelSafeRenameFile(const AOld, ANew: string): Boolean;'
        );
      If Pos('DelSafeReadFileBytes', RefText) > 0 Then
        Emit('function DelSafeReadFileBytes(const APath: string): TDelSafeDyn_UInt8;');
      If Pos('DelSafeWriteFileBytes', RefText) > 0 Then
        Emit('function DelSafeWriteFileBytes(const APath: string; const AData: TDelSafeDyn_UInt8): Boolean;');
      EmittedAny := True;
    End;
  If Pos('DelSafeOsRandomBytes', RefText) > 0 Then
    Begin
      Emit('function DelSafeOsRandomBytes(ACount: LongInt): TDelSafeDyn_UInt8;');
      EmittedAny := True;
    End;
  If Pos('DelSafeExecProcess', RefText) > 0 Then
    Begin
      Emit('function DelSafeExecProcess(const AProg: string; const AArgs: TDelSafeDyn_String; const ACwd: string): TDelSafeDyn_String;');
      EmittedAny := True;
    End;
  If Pos('DelSafeBoolToStr', RefText) > 0 Then
    Begin
      Emit('function DelSafeBoolToStr(B: Boolean): string;');
      EmittedAny := True;
    End;
  If Pos('DelSafeFloatToStr', RefText) > 0 Then
    Begin
      Emit('function DelSafeFloatToStr(AVal: Double): string;');
      EmittedAny := True;
    End;
  If NeedJson Then
    Begin
      Emit('function DelSafeJsonExtractRaw(const Json, Key: string): string;');
      Emit('function DelSafeJsonGetStr(const Json, Key: string): string;');
      Emit('function DelSafeJsonGetInt(const Json, Key: string): Int32;');
      Emit('function DelSafeJsonGetFloat(const Json, Key: string): Double;');
      Emit('function DelSafeJsonGetBool(const Json, Key: string): Boolean;');
      Emit('function DelSafeJsonGetChar(const Json, Key: string): Char;');
      Emit('function DelSafeJsonHasValue(const Json, Key: string): Boolean;');
      Emit('function DelSafeJsonGetObj(const Json, Key: string): string;');
      EmittedAny := True;
    End;
  If Pos('DelSafeGetNanoseconds', RefText) > 0 Then
    Begin
      Emit(

     'function DelSafeGetNanoseconds: {$IFDEF PAS2JS}Double{$ELSE}QWord{$ENDIF};'
      );
      EmittedAny := True;
    End;
  If Pos('DelSafeGetUnixTimestampMs', RefText) > 0 Then
    Begin
      Emit('function DelSafeGetUnixTimestampMs: Int64;');
      EmittedAny := True;
    End;
  If Pos('DelSafeGetLocalUtcOffsetSeconds', RefText) > 0 Then
    Begin
      Emit('function DelSafeGetLocalUtcOffsetSeconds: LongInt;');
      EmittedAny := True;
    End;
  If Pos('DelSafeSleepMs', RefText) > 0 Then
    Begin
      Emit('procedure DelSafeSleepMs(AMs: Cardinal);');
      EmittedAny := True;
    End;
  NeedSync := (Pos('DelSafeSync', RefText) > 0);
  If NeedSync Then
    Begin
      Emit('{$IFNDEF PAS2JS}');
      Emit('function DelSafeSyncAtomicNew(AInit: Int32): Pointer;');
      Emit('function DelSafeSyncAtomicLoad(P: Pointer): Int32;');
      Emit('procedure DelSafeSyncAtomicStore(P: Pointer; V: Int32);');
      Emit('function DelSafeSyncAtomicAdd(P: Pointer; Delta: Int32): Int32;');
      Emit(

  'function DelSafeSyncAtomicCas(P: Pointer; Expected, Desired: Int32): Boolean;'
      );
      Emit('procedure DelSafeSyncAtomicFree(P: Pointer);');
      Emit('function DelSafeSyncMutexNew(): Pointer;');
      Emit('procedure DelSafeSyncMutexLock(P: Pointer);');
      Emit('function DelSafeSyncMutexTryLock(P: Pointer): Boolean;');
      Emit('procedure DelSafeSyncMutexUnlock(P: Pointer);');
      Emit('procedure DelSafeSyncMutexFree(P: Pointer);');
      Emit('{$ENDIF}');
      EmittedAny := True;
    End;
  If NeedSockets Then
    Begin
      Emit('function DelSafeSocketCreate(): LongInt;');
      Emit('function DelSafeSocketListen(Port: Word; Backlog: LongInt): LongInt;'
      );
      Emit('function DelSafeSocketAccept(ListenFd: LongInt): LongInt;');
      Emit(

        'function DelSafeSocketConnect(const Host: String; Port: Word): LongInt;'
      );
      Emit(

          'function DelSafeSocketSend(Fd: LongInt; const Data: String): LongInt;'
      );
      Emit('function DelSafeSocketRecv(Fd: LongInt; MaxLen: LongInt): String;');
      Emit('procedure DelSafeSocketClose(Fd: LongInt);');
      Emit(

       'function DelSafeSocketSetTimeout(Fd, ReadMs, WriteMs: LongInt): Boolean;'
      );
      Emit('function DelSafeSocketPeerIP(Fd: LongInt): String;');
      Emit(

    'function DelSafeSocketSendHex(Fd: LongInt; const HexData: String): LongInt;'
      );
      Emit('function DelSafeSocketRecvHex(Fd, MaxLen: LongInt): String;');
      Emit('function DelSafeSocketSendBytes(Fd: LongInt; const AData: TDelSafeDyn_UInt8): LongInt;');
      Emit('function DelSafeSocketRecvBytes(Fd, MaxLen: LongInt): TDelSafeDyn_UInt8;');
      Emit('function DelSafeSocketSendFile(Fd: LongInt; const Path: String): Int64;');
      Emit('function DelSafeSocketSetNonBlocking(Fd: LongInt; NonBlocking: Boolean): Boolean;');
      Emit('function DelSafeSocketPoll(Fd, Events, TimeoutMs: LongInt): LongInt;');
      Emit('function DelSafeSocketPollMany(const Fds, Events: TDelSafeDyn_Int32; TimeoutMs: LongInt): TDelSafeDyn_Int32;');
      EmittedAny := True;
    End;
  If NeedSignal Then
    Begin
      Emit('function DelSafeSignalInstallShutdown(): Boolean;');
      Emit('function DelSafeSignalHasShutdown(): Boolean;');
      Emit('function DelSafeSignalLastCode(): LongInt;');
      Emit('procedure DelSafeSignalResetShutdown();');
      Emit('procedure DelSafeSignalTriggerShutdown(Code: LongInt);');
      EmittedAny := True;
    End;
  If EmittedAny Then Emit('');
End;

Procedure TDelSafeEmitterPascal.EmitRuntimeHelpersImplementation(Const RefText:
                                                                String);

Var 
  NeedResult, NeedOption, NeedFileIO, NeedJson, NeedSockets, NeedSignal, HadPop: Boolean;
Begin
  NeedResult := (Pos('DelSafeOk(', RefText) > 0) Or (Pos('DelSafeErr(', RefText) >
                0);
  NeedOption := (Pos('DelSafeSome(', RefText) > 0) Or (Pos('DelSafeNone(', RefText
                ) > 0);
  NeedFileIO := (Pos('DelSafeFileExists', RefText) > 0) Or (Pos('DelSafeReadFile',
                RefText) > 0) Or
                (Pos('DelSafeWriteFile', RefText) > 0) Or (Pos('DelSafeCreateDir',
                RefText) > 0) Or
                (Pos('DelSafeRemoveDir', RefText) > 0) Or (Pos('DelSafeDeleteFile'
                , RefText) > 0) Or
                (Pos('DelSafeDirExists', RefText) > 0) Or (Pos('DelSafeFileSize',
                RefText) > 0) Or
                (Pos('DelSafeListDir', RefText) > 0) Or (Pos('DelSafeCopyFile',
                RefText) > 0) Or
                (Pos('DelSafeRenameFile', RefText) > 0) Or
                (Pos('DelSafeReadFileBytes', RefText) > 0) Or
                (Pos('DelSafeWriteFileBytes', RefText) > 0);
  NeedJson := (Pos('DelSafeJson', RefText) > 0);
  NeedSockets := (Pos('DelSafeSocket', RefText) > 0);
  NeedSignal := (Pos('DelSafeSignal', RefText) > 0);

  If NeedResult Then
    Begin
      Emit('function DelSafeOk(const V: Double): TResultDoubleError; overload;');
      Emit(

'begin Result := Default(TResultDoubleError); Result.is_ok := True; Result.is_err := False; Result.value := V; end;'
      );
      Emit('');
      Emit('function DelSafeOk(const V: String): TResultDoubleError; overload;');
      Emit(

'begin Result := Default(TResultDoubleError); Result.is_ok := True; Result.is_err := False; Result.str_val := V; end;'
      );
      Emit('');
      Emit('function DelSafeOk(const V: Boolean): TResultDoubleError; overload;')
      ;
      Emit(

'begin Result := Default(TResultDoubleError); Result.is_ok := True; Result.is_err := False; if V then Result.value := 1 else Result.value := 0; end;'
      );
      Emit('');
      Emit('function DelSafeErr(const E: Integer): TResultDoubleError; overload;'
      );
      Emit(

'begin Result := Default(TResultDoubleError); Result.is_ok := False; Result.is_err := True; Result.error := E; end;'
      );
      Emit('');
      Emit('function DelSafeErr(const E: String): TResultDoubleError; overload;')
      ;
      Emit(

'begin Result := Default(TResultDoubleError); Result.is_ok := False; Result.is_err := True; Result.err_str := E; end;'
      );
      Emit('');
    End;

  If NeedOption Then
    Begin
      Emit('function DelSafeSome(const V: Double): TDelSafeOption; overload;');
      Emit(

'begin Result.is_some := True; Result.is_none := False; Result.num_val := V; Result.str_val := ''''; end;'
      );
      Emit('');
      Emit('function DelSafeSome(const V: String): TDelSafeOption; overload;');
      Emit(

'begin Result.is_some := True; Result.is_none := False; Result.num_val := 0; Result.str_val := V; end;'
      );
      Emit('');
      Emit('function DelSafeSome(const V: Boolean): TDelSafeOption; overload;');
      Emit(

'begin Result.is_some := True; Result.is_none := False; if V then Result.num_val := 1 else Result.num_val := 0; Result.str_val := ''''; end;'
      );
      Emit('');
      Emit('function DelSafeNone(): TDelSafeOption;');
      Emit(

'begin Result.is_some := False; Result.is_none := True; Result.num_val := 0; Result.str_val := ''''; end;'
      );
      Emit('');
    End;

  HadPop := False;
  If Pos('DelSafeDynPop_Int8', RefText) > 0 Then
    Begin
      Emit(

'function DelSafeDynPop_Int8(var A: TDelSafeDyn_Int8): Int8; begin Result := A[High(A)]; SetLength(A, Length(A) - 1); end;'
      );
      HadPop := True;
    End;
  If Pos('DelSafeDynPop_Int16', RefText) > 0 Then
    Begin
      Emit(

'function DelSafeDynPop_Int16(var A: TDelSafeDyn_Int16): Int16; begin Result := A[High(A)]; SetLength(A, Length(A) - 1); end;'
      );
      HadPop := True;
    End;
  If Pos('DelSafeDynPop_Int32', RefText) > 0 Then
    Begin
      Emit(

'function DelSafeDynPop_Int32(var A: TDelSafeDyn_Int32): Int32; begin Result := A[High(A)]; SetLength(A, Length(A) - 1); end;'
      );
      HadPop := True;
    End;
  If Pos('DelSafeDynPop_Int64', RefText) > 0 Then
    Begin
      Emit(

'function DelSafeDynPop_Int64(var A: TDelSafeDyn_Int64): Int64; begin Result := A[High(A)]; SetLength(A, Length(A) - 1); end;'
      );
      HadPop := True;
    End;
  If Pos('DelSafeDynPop_UInt8', RefText) > 0 Then
    Begin
      Emit(

'function DelSafeDynPop_UInt8(var A: TDelSafeDyn_UInt8): UInt8; begin Result := A[High(A)]; SetLength(A, Length(A) - 1); end;'
      );
      HadPop := True;
    End;
  If Pos('DelSafeDynPop_UInt16', RefText) > 0 Then
    Begin
      Emit(

'function DelSafeDynPop_UInt16(var A: TDelSafeDyn_UInt16): UInt16; begin Result := A[High(A)]; SetLength(A, Length(A) - 1); end;'
      );
      HadPop := True;
    End;
  If Pos('DelSafeDynPop_UInt32', RefText) > 0 Then
    Begin
      Emit(

'function DelSafeDynPop_UInt32(var A: TDelSafeDyn_UInt32): UInt32; begin Result := A[High(A)]; SetLength(A, Length(A) - 1); end;'
      );
      HadPop := True;
    End;
  If Pos('DelSafeDynPop_UInt64', RefText) > 0 Then
    Begin
      Emit(

'function DelSafeDynPop_UInt64(var A: TDelSafeDyn_UInt64): UInt64; begin Result := A[High(A)]; SetLength(A, Length(A) - 1); end;'
      );
      HadPop := True;
    End;
  If Pos('DelSafeDynPop_Float32', RefText) > 0 Then
    Begin
      Emit(

'function DelSafeDynPop_Float32(var A: TDelSafeDyn_Float32): Single; begin Result := A[High(A)]; SetLength(A, Length(A) - 1); end;'
      );
      HadPop := True;
    End;
  If Pos('DelSafeDynPop_Float64', RefText) > 0 Then
    Begin
      Emit(

'function DelSafeDynPop_Float64(var A: TDelSafeDyn_Float64): Double; begin Result := A[High(A)]; SetLength(A, Length(A) - 1); end;'
      );
      HadPop := True;
    End;
  If Pos('DelSafeDynPop_Bool', RefText) > 0 Then
    Begin
      Emit(

'function DelSafeDynPop_Bool(var A: TDelSafeDyn_Bool): Boolean; begin Result := A[High(A)]; SetLength(A, Length(A) - 1); end;'
      );
      HadPop := True;
    End;
  If Pos('DelSafeDynPop_Char', RefText) > 0 Then
    Begin
      Emit(

'function DelSafeDynPop_Char(var A: TDelSafeDyn_Char): Char; begin Result := A[High(A)]; SetLength(A, Length(A) - 1); end;'
      );
      HadPop := True;
    End;
  If Pos('DelSafeDynPop_String', RefText) > 0 Then
    Begin
      Emit(

'function DelSafeDynPop_String(var A: TDelSafeDyn_String): String; begin Result := A[High(A)]; SetLength(A, Length(A) - 1); end;'
      );
      HadPop := True;
    End;
  If Pos('DelSafeDynPop_Pointer', RefText) > 0 Then
    Begin
      Emit(

'{$IFNDEF PAS2JS}function DelSafeDynPop_Pointer(var A: TDelSafeDyn_Pointer): Pointer; begin Result := A[High(A)]; SetLength(A, Length(A) - 1); end;{$ENDIF}'
      );
      HadPop := True;
    End;
  If HadPop Then Emit('');

  If Pos('DelSafeIfThen', RefText) > 0 Then
    Begin
      Emit('generic function DelSafeIfThen<T>(Cond: Boolean; const A, B: T): T;')
      ;
      Emit('begin');
      Emit('  if Cond then Result := A else Result := B;');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeMin', RefText) > 0 Then
    Begin
      Emit('generic function DelSafeMin<T>(const A, B: T): T;');
      Emit('begin');
      Emit('  if A < B then Result := A else Result := B;');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeMax', RefText) > 0 Then
    Begin
      Emit('generic function DelSafeMax<T>(const A, B: T): T;');
      Emit('begin');
      Emit('  if A > B then Result := A else Result := B;');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeClamp', RefText) > 0 Then
    Begin
      Emit('generic function DelSafeClamp<T>(const V, Lo, Hi: T): T;');
      Emit('begin');
      Emit(

'  if V < Lo then Result := Lo else if V > Hi then Result := Hi else Result := V;'
      );
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeStrTrim', RefText) > 0 Then
    Begin
      Emit('function DelSafeStrTrim(const S: string): string;');
      Emit('begin');
      Emit('  Result := SysUtils.Trim(S);');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeUpperCase', RefText) > 0 Then
    Begin
      Emit('function DelSafeUpperCase(const S: string): string;');
      Emit('begin');
      Emit('  Result := SysUtils.UpperCase(S);');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeLowerCase', RefText) > 0 Then
    Begin
      Emit('function DelSafeLowerCase(const S: string): string;');
      Emit('begin');
      Emit('  Result := SysUtils.LowerCase(S);');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeStartsWith', RefText) > 0 Then
    Begin
      Emit('function DelSafeStartsWith(const S, Prefix: string): Boolean;');
      Emit('begin');
      Emit(

'  Result := (Length(Prefix) <= Length(S)) and (Copy(S, 1, Length(Prefix)) = Prefix);'
      );
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeEndsWith', RefText) > 0 Then
    Begin
      Emit('function DelSafeEndsWith(const S, Suffix: string): Boolean;');
      Emit('begin');
      Emit(

'  Result := (Length(Suffix) <= Length(S)) and (Copy(S, Length(S) - Length(Suffix) + 1, Length(Suffix)) = Suffix);'
      );
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeStrContains', RefText) > 0 Then
    Begin
      Emit('function DelSafeStrContains(const S, Sub: string): Boolean;');
      Emit('begin');
      Emit('  if Sub = '''' then Exit(True);');
      Emit('  Result := Pos(Sub, S) > 0;');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeIndexOf', RefText) > 0 Then
    Begin
      Emit('function DelSafeIndexOf(const S, Sub: string): Int32;');
      Emit('begin');
      Emit('  if Sub = '''' then Exit(0);');
      Emit('  Result := Int32(Pos(Sub, S)) - 1;');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeStrReplace', RefText) > 0 Then
    Begin
      Emit('function DelSafeStrReplace(const S, OldStr, NewStr: string): string;'
      );
      Emit('begin');
      Emit('  if OldStr = '''' then Exit(S);');
      Emit(

        '  Result := SysUtils.StringReplace(S, OldStr, NewStr, [rfReplaceAll]);'
      );
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeStrSplit', RefText) > 0 Then
    Begin
      Emit('function DelSafeStrSplit(const S, Sep: string): TDelSafeDyn_String;');
      Emit('var I, StartPos, SepLen, P, CurLen: Integer;');
      Emit('begin');
      Emit('  SetLength(Result, 0);');
      Emit('  if Sep = '''' then');
      Emit('  begin');
      Emit('    SetLength(Result, Length(S));');
      Emit('    for I := 1 to Length(S) do Result[I - 1] := S[I];');
      Emit('    Exit;');
      Emit('  end;');
      Emit('  SepLen := Length(Sep);');
      Emit('  StartPos := 1;');
      Emit('  while True do');
      Emit('  begin');
      Emit('    P := Pos(Sep, Copy(S, StartPos, Length(S) - StartPos + 1));');
      Emit('    CurLen := Length(Result);');
      Emit('    SetLength(Result, CurLen + 1);');
      Emit('    if P = 0 then');
      Emit('    begin');
      Emit(

          '      Result[CurLen] := Copy(S, StartPos, Length(S) - StartPos + 1);'
      );
      Emit('      Break;');
      Emit('    end;');
      Emit('    Result[CurLen] := Copy(S, StartPos, P - 1);');
      Emit('    StartPos := StartPos + P - 1 + SepLen;');
      Emit('  end;');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeStrJoin', RefText) > 0 Then
    Begin
      Emit(

'function DelSafeStrJoin(const Parts: TDelSafeDyn_String; const Sep: string): string;'
      );
      Emit('var I: Integer;');
      Emit('begin');
      Emit('  Result := '''';');
      Emit('  for I := 0 to High(Parts) do');
      Emit('  begin');
      Emit('    if I > 0 then Result := Result + Sep;');
      Emit('    Result := Result + Parts[I];');
      Emit('  end;');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafePadLeft', RefText) > 0 Then
    Begin
      Emit(

'function DelSafePadLeft(const S: string; Width: Int32; const Pad: string): string;'
      );
      Emit('var P, Prefix: string; NeedLen: Integer;');
      Emit('begin');
      Emit('  if Length(S) >= Width then Exit(S);');
      Emit('  if Pad = '''' then P := '' '' else P := Pad;');
      Emit('  NeedLen := Width - Length(S);');
      Emit('  Prefix := '''';');
      Emit('  while Length(Prefix) < NeedLen do Prefix := Prefix + P;');
      Emit(

        '  if Length(Prefix) > NeedLen then Prefix := Copy(Prefix, 1, NeedLen);'
      );
      Emit('  Result := Prefix + S;');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafePadRight', RefText) > 0 Then
    Begin
      Emit(

'function DelSafePadRight(const S: string; Width: Int32; const Pad: string): string;'
      );
      Emit('var P, Suffix: string; NeedLen: Integer;');
      Emit('begin');
      Emit('  if Length(S) >= Width then Exit(S);');
      Emit('  if Pad = '''' then P := '' '' else P := Pad;');
      Emit('  NeedLen := Width - Length(S);');
      Emit('  Suffix := '''';');
      Emit('  while Length(Suffix) < NeedLen do Suffix := Suffix + P;');
      Emit(

        '  if Length(Suffix) > NeedLen then Suffix := Copy(Suffix, 1, NeedLen);'
      );
      Emit('  Result := S + Suffix;');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeRepeatStr', RefText) > 0 Then
    Begin
      Emit('function DelSafeRepeatStr(const S: string; Count: Int32): string;');
      Emit('var I: Integer;');
      Emit('begin');
      Emit('  Result := '''';');
      Emit('  if (Count <= 0) or (S = '''') then Exit;');
      Emit('  for I := 1 to Count do Result := Result + S;');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeStrToFloat', RefText) > 0 Then
    Begin
      Emit('function DelSafeStrToFloat(const S: string): Double;');
      Emit('{$IFNDEF PAS2JS}');
      Emit('var FS: TFormatSettings;');
      Emit('begin');
      Emit('  FS := DefaultFormatSettings;');
      Emit('  FS.DecimalSeparator := ''.'';');
      Emit('  Result := SysUtils.StrToFloatDef(SysUtils.Trim(S), 0.0, FS);');
      Emit('end;');
      Emit('{$ELSE}');
      Emit('begin');
      Emit('  Result := SysUtils.StrToFloatDef(SysUtils.Trim(S), 0.0);');
      Emit('end;');
      Emit('{$ENDIF}');
      Emit('');
    End;

  If Pos('DelSafeTryStrToInt', RefText) > 0 Then
    Begin
      Emit('function DelSafeTryStrToInt(const S: string): TDelSafeOpt_Int32;');
      Emit('var V: LongInt; T: string;');
      Emit('begin');
      Emit('  Result := Default(TDelSafeOpt_Int32);');
      Emit('  T := SysUtils.Trim(S);');
      Emit('  if (T <> '''') and SysUtils.TryStrToInt(T, V) then begin Result.is_some := True; Result.is_none := False; Result.value := V; end');
      Emit('  else begin Result.is_some := False; Result.is_none := True; end;');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeTryStrToFloat', RefText) > 0 Then
    Begin
      Emit('function DelSafeTryStrToFloat(const S: string): TDelSafeOpt_Float64;');
      Emit('{$IFNDEF PAS2JS}');
      Emit('var V: Double; T: string; FS: TFormatSettings;');
      Emit('begin');
      Emit('  Result := Default(TDelSafeOpt_Float64);');
      Emit('  T := SysUtils.Trim(S);');
      Emit('  FS := DefaultFormatSettings;');
      Emit('  FS.DecimalSeparator := ''.'';');
      Emit('  if (T <> '''') and SysUtils.TryStrToFloat(T, V, FS) then begin Result.is_some := True; Result.is_none := False; Result.value := V; end');
      Emit('  else begin Result.is_some := False; Result.is_none := True; end;');
      Emit('end;');
      Emit('{$ELSE}');
      Emit('var V: Double; T: string;');
      Emit('begin');
      Emit('  Result := Default(TDelSafeOpt_Float64);');
      Emit('  T := SysUtils.Trim(S);');
      Emit('  if (T <> '''') and SysUtils.TryStrToFloat(T, V) then begin Result.is_some := True; Result.is_none := False; Result.value := V; end');
      Emit('  else begin Result.is_some := False; Result.is_none := True; end;');
      Emit('end;');
      Emit('{$ENDIF}');
      Emit('');
    End;

  If Pos('DelSafeRound', RefText) > 0 Then
    Begin
      Emit('function DelSafeRound(V: Double): Double;');
      Emit('begin');
      Emit(

      '  if V >= 0.0 then Result := Int(V + 0.5) else Result := -Int(-V + 0.5);'
      );
      Emit('end;');
      Emit('');
    End;

  If (Pos('DelSafeRandomInt', RefText) > 0) Or (Pos('DelSafeRandomFloat', RefText)
     > 0) Then
    Begin
      Emit('var GDelSafeRandSeeded: Boolean = False;');
      Emit('');
    End;

  If Pos('DelSafeRandomInt', RefText) > 0 Then
    Begin
      Emit('function DelSafeRandomInt(MinV, MaxV: Int32): Int32;');
      Emit('{$IFNDEF PAS2JS}');
      Emit('var Lo, Hi: Int32; Span: Int64;');
      Emit('begin');
      Emit(

'  if not GDelSafeRandSeeded then begin System.Randomize; GDelSafeRandSeeded := True; end;'
      );
      Emit(

'  if MinV <= MaxV then begin Lo := MinV; Hi := MaxV; end else begin Lo := MaxV; Hi := MinV; end;'
      );
      Emit('  if Lo = Hi then Exit(Lo);');
      Emit('  Span := Int64(Hi) - Int64(Lo) + 1;');
      Emit('  Result := Lo + Int32(System.Random(Span));');
      Emit('end;');
      Emit('{$ELSE}');
      Emit('var Lo, Hi: Int32;');
      Emit('begin');
      Emit(

'  if MinV <= MaxV then begin Lo := MinV; Hi := MaxV; end else begin Lo := MaxV; Hi := MinV; end;'
      );
      Emit('  if Lo = Hi then Exit(Lo);');
      Emit('  Result := Lo + Trunc(Random * (Hi - Lo + 1));');
      Emit('end;');
      Emit('{$ENDIF}');
      Emit('');
    End;

  If Pos('DelSafeRandomFloat', RefText) > 0 Then
    Begin
      Emit('function DelSafeRandomFloat(): Double;');
      Emit('{$IFNDEF PAS2JS}');
      Emit('begin');
      Emit(

'  if not GDelSafeRandSeeded then begin System.Randomize; GDelSafeRandSeeded := True; end;'
      );
      Emit('  Result := System.Random;');
      Emit('end;');
      Emit('{$ELSE}');
      Emit('begin');
      Emit('  Result := Random;');
      Emit('end;');
      Emit('{$ENDIF}');
      Emit('');
    End;

  If Pos('DelSafeReadLn', RefText) > 0 Then
    Begin
      Emit('function DelSafeReadLn(): string;');
      Emit('begin');
      Emit(

        '  {$IFNDEF PAS2JS}System.ReadLn(Result);{$ELSE}Result := '''';{$ENDIF}'
      );
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeGetEnv', RefText) > 0 Then
    Begin
      Emit('{$IFNDEF PAS2JS}{$IFNDEF WINDOWS}');
      Emit('function delsafe_c_getenv(name: PAnsiChar): PAnsiChar; cdecl; external ''c'' name ''getenv'';');
      Emit('{$ENDIF}{$ENDIF}');
      Emit('function DelSafeGetEnv(const AName: string): string;');
      Emit('{$IFNDEF PAS2JS}{$IFNDEF WINDOWS}');
      Emit('var P: PAnsiChar;');
      Emit('{$ENDIF}{$ENDIF}');
      Emit('begin');
      Emit('  {$IFDEF PAS2JS}Result := '''';');
      Emit('  {$ELSE}{$IFDEF WINDOWS}Result := SysUtils.GetEnvironmentVariable(AName);');
      Emit('  {$ELSE}');
      Emit('  P := delsafe_c_getenv(PAnsiChar(AnsiString(AName)));');
      Emit('  if P <> nil then Result := string(P) else Result := SysUtils.GetEnvironmentVariable(AName);');
      Emit('  {$ENDIF}{$ENDIF}');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeSetEnv', RefText) > 0 Then
    Begin
      Emit('{$IFNDEF PAS2JS}{$IFNDEF WINDOWS}');
      Emit(

'function delsafe_c_setenv(name, val: PAnsiChar; overwrite: LongInt): LongInt; cdecl; external ''c'' name ''setenv'';'
      );
      Emit('{$ENDIF}{$ENDIF}');
      Emit('function DelSafeSetEnv(const AName, AVal: string): Boolean;');
      Emit('begin');
      Emit('  {$IFDEF PAS2JS}Result := False;');
      Emit('  {$ELSE}{$IFDEF WINDOWS}');
      Emit(

'  Result := Windows.SetEnvironmentVariableA(PAnsiChar(AnsiString(AName)), PAnsiChar(AnsiString(AVal)));'
      );
      Emit('  {$ELSE}');
      Emit(

'  Result := delsafe_c_setenv(PAnsiChar(AnsiString(AName)), PAnsiChar(AnsiString(AVal)), 1) = 0;'
      );
      Emit('  {$ENDIF}{$ENDIF}');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeHasEnv', RefText) > 0 Then
    Begin
      Emit('{$IFNDEF PAS2JS}{$IFNDEF WINDOWS}');
      Emit('function delsafe_c_getenv_has(name: PAnsiChar): PAnsiChar; cdecl; external ''c'' name ''getenv'';');
      Emit('{$ENDIF}{$ENDIF}');
      Emit('function DelSafeHasEnv(const AName: string): Boolean;');
      Emit('begin');
      Emit('  if AName = '''' then Exit(False);');
      Emit('  {$IFDEF PAS2JS}Result := False;');
      Emit('  {$ELSE}{$IFDEF WINDOWS}');
      Emit('  Result := (Windows.GetEnvironmentVariableA(PAnsiChar(AnsiString(AName)), nil, 0) > 0) or (Windows.GetLastError <> 203);');
      Emit('  {$ELSE}');
      Emit('  Result := delsafe_c_getenv_has(PAnsiChar(AnsiString(AName))) <> nil;');
      Emit('  {$ENDIF}{$ENDIF}');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeUnsetEnv', RefText) > 0 Then
    Begin
      Emit('{$IFNDEF PAS2JS}{$IFNDEF WINDOWS}');
      Emit('function delsafe_c_unsetenv(name: PAnsiChar): LongInt; cdecl; external ''c'' name ''unsetenv'';');
      Emit('{$ENDIF}{$ENDIF}');
      Emit('function DelSafeUnsetEnv(const AName: string): Boolean;');
      Emit('begin');
      Emit('  if AName = '''' then Exit(False);');
      Emit('  {$IFDEF PAS2JS}Result := False;');
      Emit('  {$ELSE}{$IFDEF WINDOWS}');
      Emit('  Result := Windows.SetEnvironmentVariableA(PAnsiChar(AnsiString(AName)), nil);');
      Emit('  {$ELSE}');
      Emit('  Result := delsafe_c_unsetenv(PAnsiChar(AnsiString(AName))) = 0;');
      Emit('  {$ENDIF}{$ENDIF}');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeGetCwd', RefText) > 0 Then
    Begin
      Emit('function DelSafeGetCwd(): string;');
      Emit('begin');
      Emit('  {$IFDEF PAS2JS}Result := '''';{$ELSE}Result := SysUtils.GetCurrentDir;{$ENDIF}');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeSetCwd', RefText) > 0 Then
    Begin
      Emit('function DelSafeSetCwd(const APath: string): Boolean;');
      Emit('begin');
      Emit('  if APath = '''' then Exit(False);');
      Emit('  {$IFDEF PAS2JS}Result := False;{$ELSE}Result := SysUtils.SetCurrentDir(APath);{$ENDIF}');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeGetTempDir', RefText) > 0 Then
    Begin
      Emit('function DelSafeGetTempDir(): string;');
      Emit('var S: string;');
      Emit('begin');
      Emit('  {$IFDEF PAS2JS}Result := '''';{$ELSE}');
      Emit('  S := SysUtils.GetTempDir(False);');
      Emit('  while (Length(S) > 1) and ((S[Length(S)] = ''\'') or (S[Length(S)] = ''/'')) and not ((Length(S) = 3) and (S[2] = '':'')) do');
      Emit('    Delete(S, Length(S), 1);');
      Emit('  Result := S;');
      Emit('  {$ENDIF}');
      Emit('end;');
      Emit('');
    End;
    Begin
      Emit('function DelSafeCharAt(const S: string; Index: Cardinal): string;');
      Emit('begin');
      Emit(

'  if (Index + 1 <= Cardinal(Length(S))) then Result := S[Index + 1] else Result := '''';'
      );
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeCStrToString', RefText) > 0 Then
    Begin
      Emit('function DelSafeCStrToString(const P: PChar): String;');
      Emit('begin');
      Emit('  if P = nil then Exit('''');');
      Emit('  Result := String(P);');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeByteAt', RefText) > 0 Then
    Begin
      Emit('function DelSafeByteAt(const S: string; Index: LongInt): LongInt;');
      Emit('begin');
      Emit(

'  if (Index >= 0) and (Index < Length(S)) then Result := Ord(S[Index + 1]) and $FF else Result := 0;'
      );
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeCharFromByte', RefText) > 0 Then
    Begin
      Emit('function DelSafeCharFromByte(B: LongInt): string;');
      Emit('begin');
      Emit(

  '  if (B > 0) and (B <= 255) then Result := Chr(Byte(B)) else Result := '''';'
      );
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeSubstring', RefText) > 0 Then
    Begin
      Emit(

      'function DelSafeSubstring(const S: string; Start, Len: Cardinal): string;'
      );
      Emit('begin');
      Emit('  Result := Copy(S, Start + 1, Len);');
      Emit('end;');
      Emit('');
    End;

  If NeedFileIO Then
    Begin
      Emit('{$IFNDEF PAS2JS}');
      Emit('function DelSafeFileExists(const APath: string): Boolean;');
      Emit('begin');
      Emit('  Result := SysUtils.FileExists(APath);');
      Emit('end;');
      Emit('');
      Emit('function DelSafeReadFile(const APath: string): string;');
      Emit('var');
      Emit('  F: TextFile;');
      Emit('  Line, Content: string;');
      Emit('begin');
      Emit('  Content := '''';');
      Emit('  if not SysUtils.FileExists(APath) then Exit('''');');
      Emit('  AssignFile(F, APath);');
      Emit('  {$I-} Reset(F); {$I+}');
      Emit('  if IOResult <> 0 then Exit('''');');
      Emit(

'  while not Eof(F) do begin ReadLn(F, Line); Content := Content + Line + LineEnding; end;'
      );
      Emit('  CloseFile(F);');
      Emit('  Result := Content;');
      Emit('end;');
      Emit('');
      Emit(

'function DelSafeWriteFile(const APath: string; const AContent: string): Boolean;'
      );
      Emit('var');
      Emit('  F: TextFile;');
      Emit('begin');
      Emit('  AssignFile(F, APath);');
      Emit('  {$I-} Rewrite(F); {$I+}');
      Emit('  if IOResult <> 0 then Exit(False);');
      Emit('  Write(F, AContent);');
      Emit('  CloseFile(F);');
      Emit('  Result := True;');
      Emit('end;');
      Emit('');
      Emit('function DelSafeCreateDir(const APath: string): Boolean;');
      Emit('begin Result := SysUtils.CreateDir(APath); end;');
      Emit('');
      Emit('function DelSafeRemoveDir(const APath: string): Boolean;');
      Emit('begin Result := SysUtils.RemoveDir(APath); end;');
      Emit('');
      Emit('function DelSafeDeleteFile(const APath: string): Boolean;');
      Emit('begin Result := SysUtils.DeleteFile(APath); end;');
      Emit('');
      Emit('function DelSafeDirExists(const APath: string): Boolean;');
      Emit('begin Result := SysUtils.DirectoryExists(APath); end;');
      Emit('');
      Emit('function DelSafeFileSize(const APath: string): Int64;');
      Emit('var H: THandle;');
      Emit('begin');
      Emit('  Result := -1;');
      Emit('  H := FileOpen(APath, fmOpenRead or fmShareDenyNone);');
      Emit(

'  if H <> feInvalidHandle then begin Result := FileSeek(H, Int64(0), 2); FileClose(H); end;'
      );
      Emit('end;');
      If Pos('DelSafeListDir', RefText) > 0 Then
        Begin
          Emit('');
          Emit('function DelSafeListDir(const APath: string): TDelSafeDyn_String;'
          );
          Emit('var SR: TSearchRec; Pattern: string; N: Integer;');
          Emit('begin');
          Emit('  SetLength(Result, 0);');
          Emit(

'  if APath = '''' then Pattern := ''*'' else Pattern := SysUtils.IncludeTrailingPathDelimiter(APath) + ''*'';'
          );
          Emit('  if SysUtils.FindFirst(Pattern, faAnyFile, SR) = 0 then');
          Emit('  begin');
          Emit('    repeat');
          Emit('      if (SR.Name <> ''.'') and (SR.Name <> ''..'') then');
          Emit('      begin');
          Emit('        N := Length(Result);');
          Emit('        SetLength(Result, N + 1);');
          Emit('        Result[N] := SR.Name;');
          Emit('      end;');
          Emit('    until SysUtils.FindNext(SR) <> 0;');
          Emit('    SysUtils.FindClose(SR);');
          Emit('  end;');
          Emit('end;');
        End;
      If Pos('DelSafeCopyFile', RefText) > 0 Then
        Begin
          Emit('');
          Emit('function DelSafeCopyFile(const ASrc, ADst: string): Boolean;');
          Emit(

              'var HS, HD: THandle; Buf: array[0..4095] of Byte; R, W: LongInt;'
          );
          Emit('begin');
          Emit('  Result := False;');
          Emit('  HS := FileOpen(ASrc, fmOpenRead or fmShareDenyNone);');
          Emit('  if HS = feInvalidHandle then Exit;');
          Emit('  HD := FileCreate(ADst);');
          Emit('  if HD = feInvalidHandle then begin FileClose(HS); Exit; end;')
          ;
          Emit('  Result := True;');
          Emit('  repeat');
          Emit('    R := FileRead(HS, Buf[0], SizeOf(Buf));');
          Emit('    if R > 0 then');
          Emit('    begin');
          Emit('      W := FileWrite(HD, Buf[0], R);');
          Emit('      if W <> R then begin Result := False; Break; end;');
          Emit('    end;');
          Emit('  until R <= 0;');
          Emit('  FileClose(HD);');
          Emit('  FileClose(HS);');
          Emit('end;');
        End;
      If Pos('DelSafeRenameFile', RefText) > 0 Then
        Begin
          Emit('');
          Emit('function DelSafeRenameFile(const AOld, ANew: string): Boolean;');
          Emit('begin Result := SysUtils.RenameFile(AOld, ANew); end;');
        End;
      If Pos('DelSafeReadFileBytes', RefText) > 0 Then
        Begin
          Emit('');
          Emit('function DelSafeReadFileBytes(const APath: string): TDelSafeDyn_UInt8;');
          Emit('var H: THandle; Sz, Rd: Int64;');
          Emit('begin');
          Emit('  SetLength(Result, 0);');
          Emit('  H := FileOpen(APath, fmOpenRead or fmShareDenyNone);');
          Emit('  if H = feInvalidHandle then Exit;');
          Emit('  try');
          Emit('    Sz := FileSeek(H, Int64(0), 2);');
          Emit('    if Sz > 0 then begin');
          Emit('      FileSeek(H, Int64(0), 0);');
          Emit('      SetLength(Result, Sz);');
          Emit('      Rd := FileRead(H, Result[0], Sz);');
          Emit('      if Rd < 0 then SetLength(Result, 0) else if Rd < Sz then SetLength(Result, Rd);');
          Emit('    end;');
          Emit('  finally');
          Emit('    FileClose(H);');
          Emit('  end;');
          Emit('end;');
        End;
      If Pos('DelSafeWriteFileBytes', RefText) > 0 Then
        Begin
          Emit('');
          Emit('function DelSafeWriteFileBytes(const APath: string; const AData: TDelSafeDyn_UInt8): Boolean;');
          Emit('var H: THandle; N, W: LongInt;');
          Emit('begin');
          Emit('  Result := False;');
          Emit('  H := FileCreate(APath);');
          Emit('  if H = feInvalidHandle then Exit;');
          Emit('  try');
          Emit('    N := Length(AData);');
          Emit('    if N = 0 then Exit(True);');
          Emit('    W := FileWrite(H, AData[0], N);');
          Emit('    Result := (W = N);');
          Emit('  finally');
          Emit('    FileClose(H);');
          Emit('  end;');
          Emit('end;');
        End;
      Emit('{$ELSE}');
      Emit(

'function DelSafeFileExists(const APath: string): Boolean; begin Result := False; end;'
      );
      Emit(

'function DelSafeReadFile(const APath: string): string; begin Result := ''''; end;'
      );
      Emit(

'function DelSafeWriteFile(const APath: string; const AContent: string): Boolean; begin Result := False; end;'
      );
      Emit(

'function DelSafeCreateDir(const APath: string): Boolean; begin Result := False; end;'
      );
      Emit(

'function DelSafeRemoveDir(const APath: string): Boolean; begin Result := False; end;'
      );
      Emit(

'function DelSafeDeleteFile(const APath: string): Boolean; begin Result := False; end;'
      );
      Emit(

'function DelSafeDirExists(const APath: string): Boolean; begin Result := False; end;'
      );
      Emit(

'function DelSafeFileSize(const APath: string): {$IFDEF PAS2JS}NativeInt{$ELSE}Int64{$ENDIF}; begin Result := -1; end;'
      );
      If Pos('DelSafeListDir', RefText) > 0 Then Emit(

'function DelSafeListDir(const APath: string): TDelSafeDyn_String; begin SetLength(Result, 0); end;'
        );
      If Pos('DelSafeCopyFile', RefText) > 0 Then Emit(

'function DelSafeCopyFile(const ASrc, ADst: string): Boolean; begin Result := False; end;'
        );
      If Pos('DelSafeRenameFile', RefText) > 0 Then Emit(

'function DelSafeRenameFile(const AOld, ANew: string): Boolean; begin Result := False; end;'
        );
      If Pos('DelSafeReadFileBytes', RefText) > 0 Then
        Emit('function DelSafeReadFileBytes(const APath: string): TDelSafeDyn_UInt8; begin SetLength(Result, 0); end;');
      If Pos('DelSafeWriteFileBytes', RefText) > 0 Then
        Emit('function DelSafeWriteFileBytes(const APath: string; const AData: TDelSafeDyn_UInt8): Boolean; begin Result := False; end;');
      Emit('{$ENDIF}');
      Emit('');
    End;
  If Pos('DelSafeOsRandomBytes', RefText) > 0 Then
    Begin
      Emit('{$IFNDEF PAS2JS}');
      Emit('function DelSafeOsRandomBytes(ACount: LongInt): TDelSafeDyn_UInt8;');
      Emit('{$IFDEF WINDOWS}');
      Emit('type TRtlGenRandom = function(RandomBuffer: Pointer; RandomBufferLength: Cardinal): ByteBool; stdcall;');
      Emit('var HLib: HMODULE; P: Pointer;');
      Emit('begin');
      Emit('  SetLength(Result, 0);');
      Emit('  if ACount <= 0 then Exit;');
      Emit('  SetLength(Result, ACount);');
      Emit('  HLib := Windows.LoadLibraryA(''advapi32.dll'');');
      Emit('  if HLib <> 0 then begin');
      Emit('    try');
      Emit('      P := Windows.GetProcAddress(HLib, ''SystemFunction036'');');
      Emit('      if (P = nil) or (not TRtlGenRandom(P)(@Result[0], Cardinal(ACount))) then SetLength(Result, 0);');
      Emit('    finally');
      Emit('      Windows.FreeLibrary(HLib);');
      Emit('    end;');
      Emit('  end else SetLength(Result, 0);');
      Emit('end;');
      Emit('{$ELSE}');
      Emit('var H: THandle; Off, Rd: LongInt;');
      Emit('begin');
      Emit('  SetLength(Result, 0);');
      Emit('  if ACount <= 0 then Exit;');
      Emit('  H := FileOpen(''/dev/urandom'', fmOpenRead or fmShareDenyNone);');
      Emit('  if H = feInvalidHandle then Exit;');
      Emit('  try');
      Emit('    SetLength(Result, ACount);');
      Emit('    Off := 0;');
      Emit('    while Off < ACount do begin');
      Emit('      Rd := FileRead(H, Result[Off], ACount - Off);');
      Emit('      if Rd <= 0 then begin SetLength(Result, 0); Break; end;');
      Emit('      Off := Off + Rd;');
      Emit('    end;');
      Emit('  finally');
      Emit('    FileClose(H);');
      Emit('  end;');
      Emit('end;');
      Emit('{$ENDIF}');
      Emit('{$ELSE}');
      Emit('function DelSafeOsRandomBytes(ACount: LongInt): TDelSafeDyn_UInt8; begin SetLength(Result, 0); end;');
      Emit('{$ENDIF}');
      Emit('');
    End;
  If Pos('DelSafeExecProcess', RefText) > 0 Then
    Begin
      Emit('{$IFNDEF PAS2JS}');
      Emit('function DelSafeExecProcess(const AProg: string; const AArgs: TDelSafeDyn_String; const ACwd: string): TDelSafeDyn_String;');
      Emit('var P: Process.TProcess; I, R: Integer; StdOutStr, StdErrStr, Chunk: string; Buf: array[0..4095] of Byte;');
      Emit('  procedure DrainStreams;');
      Emit('  begin');
      Emit('    while P.Output.NumBytesAvailable > 0 do begin');
      Emit('      R := P.Output.Read(Buf[0], SizeOf(Buf));');
      Emit('      if R <= 0 then Break;');
      Emit('      SetString(Chunk, PAnsiChar(@Buf[0]), R); StdOutStr := StdOutStr + Chunk;');
      Emit('    end;');
      Emit('    while P.Stderr.NumBytesAvailable > 0 do begin');
      Emit('      R := P.Stderr.Read(Buf[0], SizeOf(Buf));');
      Emit('      if R <= 0 then Break;');
      Emit('      SetString(Chunk, PAnsiChar(@Buf[0]), R); StdErrStr := StdErrStr + Chunk;');
      Emit('    end;');
      Emit('  end;');
      Emit('begin');
      Emit('  SetLength(Result, 3); Result[0] := ''-1''; Result[1] := ''''; Result[2] := '''';');
      Emit('  StdOutStr := ''''; StdErrStr := '''';');
      Emit('  P := Process.TProcess.Create(nil);');
      Emit('  try');
      Emit('    try');
      Emit('      P.Executable := AProg;');
      Emit('      for I := 0 to High(AArgs) do P.Parameters.Add(AArgs[I]);');
      Emit('      if ACwd <> '''' then P.CurrentDirectory := ACwd;');
      Emit('      P.Options := [Process.poUsePipes];');
      Emit('      P.Execute;');
      Emit('      while P.Running do begin DrainStreams; SysUtils.Sleep(5); end;');
      Emit('      DrainStreams;');
      Emit('      Result[0] := SysUtils.IntToStr(P.ExitStatus); Result[1] := StdOutStr; Result[2] := StdErrStr;');
      Emit('    except on E: Exception do begin Result[0] := ''-1''; Result[1] := StdOutStr; Result[2] := E.Message; end; end;');
      Emit('  finally');
      Emit('    P.Free;');
      Emit('  end;');
      Emit('end;');
      Emit('{$ELSE}');
      Emit('function DelSafeExecProcess(const AProg: string; const AArgs: TDelSafeDyn_String; const ACwd: string): TDelSafeDyn_String; begin SetLength(Result, 3); Result[0] := ''-1''; Result[1] := ''''; Result[2] := ''''; end;');
      Emit('{$ENDIF}');
      Emit('');
    End;

  If Pos('DelSafeBoolToStr', RefText) > 0 Then
    Begin
      Emit('function DelSafeBoolToStr(B: Boolean): string;');
      Emit('begin if B then Result := ''true'' else Result := ''false''; end;');
      Emit('');
    End;

  If Pos('DelSafeFloatToStr', RefText) > 0 Then
    Begin
      Emit('function DelSafeFloatToStr(AVal: Double): string;');
      Emit('{$IFNDEF PAS2JS}');
      Emit('var FS: TFormatSettings;');
      Emit('begin');
      Emit('  FS := DefaultFormatSettings;');
      Emit('  FS.DecimalSeparator := ''.'';');
      Emit('  Result := FloatToStr(AVal, FS);');
      Emit('end;');
      Emit('{$ELSE}');
      Emit('begin');
      Emit('  Result := FloatToStr(AVal);');
      Emit('end;');
      Emit('{$ENDIF}');
      Emit('');
    End;

  If NeedJson Then
    Begin
      Emit('function DelSafeJsonExtractRaw(const Json, Key: string): string;');
      Emit('var');
      Emit('  Pattern: string;');
      Emit('  P, SearchPos, JLen, Depth, StartPos: Integer;');
      Emit('  InStr: Boolean;');
      Emit('begin');
      Emit('  Pattern := ''"'' + Key + ''"'';');
      Emit('  SearchPos := 1;');
      Emit('  JLen := Length(Json);');
      Emit('  while SearchPos <= JLen do');
      Emit('  begin');
      Emit('    P := Pos(Pattern, Copy(Json, SearchPos, JLen - SearchPos + 1));'
      );
      Emit('    if P = 0 then Exit('''');');
      Emit('    P := SearchPos + P - 1 + Length(Pattern);');
      Emit(

       '    while (P <= JLen) and (Json[P] in ['' '', #9, #10, #13]) do Inc(P);'
      );
      Emit('    if (P <= JLen) and (Json[P] = '':'') then');
      Emit('    begin');
      Emit('      Inc(P);');
      Emit(

     '      while (P <= JLen) and (Json[P] in ['' '', #9, #10, #13]) do Inc(P);'
      );
      Emit('      if P > JLen then Exit('''');');
      Emit('      if Json[P] = ''"'' then');
      Emit('      begin');
      Emit('        StartPos := P; Inc(P);');
      Emit('        while P <= JLen do');
      Emit('        begin');
      Emit(

'          if (Json[P] = ''"'') and ((P = StartPos + 1) or (Json[P - 1] <> ''\'')) then'
      );
      Emit('            Exit(Copy(Json, StartPos, P - StartPos + 1));');
      Emit('          Inc(P);');
      Emit('        end;');
      Emit('        Exit(Copy(Json, StartPos, JLen - StartPos + 1));');
      Emit('      end');
      Emit('      else if Json[P] = ''{'' then');
      Emit('      begin');
      Emit('        StartPos := P; Depth := 0; InStr := False;');
      Emit('        while P <= JLen do');
      Emit('        begin');
      Emit(

'          if (Json[P] = ''"'') and ((P = 1) or (Json[P - 1] <> ''\'')) then InStr := not InStr'
      );
      Emit('          else if not InStr then');
      Emit('          begin');
      Emit('            if Json[P] = ''{'' then Inc(Depth)');
      Emit(

'            else if Json[P] = ''}'' then begin Dec(Depth); if Depth = 0 then Exit(Copy(Json, StartPos, P - StartPos + 1)); end;'
      );
      Emit('          end;');
      Emit('          Inc(P);');
      Emit('        end;');
      Emit('        Exit(Copy(Json, StartPos, JLen - StartPos + 1));');
      Emit('      end');
      Emit('      else');
      Emit('      begin');
      Emit('        StartPos := P;');
      Emit(

'        while (P <= JLen) and not (Json[P] in ['','', ''}'', '']'', '' '', #9, #10, #13]) do Inc(P);'
      );
      Emit('        Exit(Copy(Json, StartPos, P - StartPos));');
      Emit('      end;');
      Emit('    end;');
      Emit('    SearchPos := P;');
      Emit('  end;');
      Emit('  Result := '''';');
      Emit('end;');
      Emit('');
      Emit('function DelSafeJsonGetStr(const Json, Key: string): string;');
      Emit('begin');
      Emit('  Result := DelSafeJsonExtractRaw(Json, Key);');
      Emit(

'  if (Length(Result) >= 2) and (Result[1] = ''"'') and (Result[Length(Result)] = ''"'') then'
      );
      Emit('    Result := Copy(Result, 2, Length(Result) - 2);');
      Emit('end;');
      Emit('');
      Emit('function DelSafeJsonGetInt(const Json, Key: string): Int32;');
      Emit('begin');
      Emit('  Result := StrToIntDef(DelSafeJsonExtractRaw(Json, Key), 0);');
      Emit('end;');
      Emit('');
      Emit('function DelSafeJsonGetFloat(const Json, Key: string): Double;');
      Emit('{$IFNDEF PAS2JS}');
      Emit('var FS: TFormatSettings;');
      Emit('begin');
      Emit('  FS := DefaultFormatSettings;');
      Emit('  FS.DecimalSeparator := ''.'';');
      Emit(

          '  Result := StrToFloatDef(DelSafeJsonExtractRaw(Json, Key), 0.0, FS);'
      );
      Emit('end;');
      Emit('{$ELSE}');
      Emit('begin');
      Emit('  Result := StrToFloatDef(DelSafeJsonExtractRaw(Json, Key), 0.0);');
      Emit('end;');
      Emit('{$ENDIF}');
      Emit('');
      Emit('function DelSafeJsonGetBool(const Json, Key: string): Boolean;');
      Emit('begin');
      Emit('  Result := SameText(DelSafeJsonExtractRaw(Json, Key), ''true'');');
      Emit('end;');
      Emit('');
      Emit('function DelSafeJsonGetChar(const Json, Key: string): Char;');
      Emit('var S: string;');
      Emit('begin');
      Emit('  S := DelSafeJsonGetStr(Json, Key);');
      Emit('  if Length(S) > 0 then Result := S[1] else Result := #0;');
      Emit('end;');
      Emit('');
      Emit('function DelSafeJsonHasValue(const Json, Key: string): Boolean;');
      Emit('var Raw: string;');
      Emit('begin');
      Emit('  Raw := DelSafeJsonExtractRaw(Json, Key);');
      Emit('  Result := (Raw <> '''') and (not SameText(Raw, ''null''));');
      Emit('end;');
      Emit('');
      Emit('function DelSafeJsonGetObj(const Json, Key: string): string;');
      Emit('begin');
      Emit('  Result := DelSafeJsonExtractRaw(Json, Key);');
      Emit('end;');
      Emit('');
    End;

  If Pos('DelSafeGetNanoseconds', RefText) > 0 Then
    Begin
      Emit(

     'function DelSafeGetNanoseconds: {$IFDEF PAS2JS}Double{$ELSE}QWord{$ENDIF};'
      );
      Emit('{$IFDEF PAS2JS}');
      Emit('begin Result := 0; end;');
      Emit('{$ELSE}');
      Emit('{$IFDEF WINDOWS}');
      Emit('var Freq, Count: Int64;');
      Emit('begin');
      Emit('  Freq := 0; Count := 0;');
      Emit('  Windows.QueryPerformanceFrequency(Freq);');
      Emit('  Windows.QueryPerformanceCounter(Count);');
      Emit('  if Freq > 0 then Result := QWord((Count * 1000000000) div Freq)');
      Emit('  else Result := QWord(GetTickCount64 * 1000000);');
      Emit('end;');
      Emit('{$ELSE}');
      Emit('begin Result := QWord(GetTickCount64 * 1000000); end;');
      Emit('{$ENDIF}');
      Emit('{$ENDIF}');
      Emit('');
    End;

  If Pos('DelSafeGetUnixTimestampMs', RefText) > 0 Then
    Begin
      Emit('function DelSafeGetUnixTimestampMs: Int64;');
      Emit('{$IFDEF PAS2JS}');
      Emit('begin Result := 0; end;');
      Emit('{$ELSE}');
      Emit('{$IFDEF WINDOWS}');
      Emit('var FT: Windows.TFileTime; U64: QWord;');
      Emit('begin');
      Emit('  FT.dwLowDateTime := 0; FT.dwHighDateTime := 0;');
      Emit('  Windows.GetSystemTimeAsFileTime(FT);');
      Emit('  U64 := (QWord(FT.dwHighDateTime) shl 32) or QWord(FT.dwLowDateTime);');
      Emit('  Result := Int64((U64 - 116444736000000000) div 10000);');
      Emit('end;');
      Emit('{$ELSE}');
      Emit('var TV: BaseUnix.TTimeVal;');
      Emit('begin');
      Emit('  Unix.fpGetTimeOfDay(@TV, nil);');
      Emit('  Result := Int64(TV.tv_sec) * 1000 + Int64(TV.tv_usec div 1000);');
      Emit('end;');
      Emit('{$ENDIF}');
      Emit('{$ENDIF}');
      Emit('');
    End;

  If Pos('DelSafeGetLocalUtcOffsetSeconds', RefText) > 0 Then
    Begin
      Emit('function DelSafeGetLocalUtcOffsetSeconds: LongInt;');
      Emit('{$IFDEF PAS2JS}');
      Emit('begin Result := 0; end;');
      Emit('{$ELSE}');
      Emit('begin Result := -SysUtils.GetLocalTimeOffset * 60; end;');
      Emit('{$ENDIF}');
      Emit('');
    End;

  If Pos('DelSafeSleepMs', RefText) > 0 Then
    Begin
      Emit('procedure DelSafeSleepMs(AMs: Cardinal);');
      Emit('{$IFDEF PAS2JS}');
      Emit('begin end;');
      Emit('{$ELSE}');
      Emit('begin SysUtils.Sleep(AMs); end;');
      Emit('{$ENDIF}');
      Emit('');
    End;

  If NeedSockets Then
    Begin
      Emit('{$IFNDEF PAS2JS}');
      Emit('// Native Sockets via FPC Sockets');
      Emit('function DelSafeSocketCreate(): LongInt;');
      Emit('begin');
      Emit('  Result := Sockets.fpsocket(AF_INET, SOCK_STREAM, 0);');
      Emit('end;');
      Emit('');
      Emit('function DelSafeSocketListen(Port: Word; Backlog: LongInt): LongInt;'
      );
      Emit('var');
      Emit('  Addr: TInetSockAddr;');
      Emit('  Opt: LongInt;');
      Emit('begin');
      Emit('  Result := Sockets.fpsocket(AF_INET, SOCK_STREAM, 0);');
      Emit('  if Result < 0 then Exit(-1);');
      Emit('  Opt := 1;');
      Emit(

  '  Sockets.fpsetsockopt(Result, SOL_SOCKET, SO_REUSEADDR, @Opt, SizeOf(Opt));'
      );
      Emit('  FillChar(Addr, SizeOf(Addr), 0);');
      Emit('  Addr.sin_family := AF_INET;');
      Emit('  Addr.sin_port := Sockets.htons(Port);');
      Emit('  Addr.sin_addr.s_addr := 0; // INADDR_ANY');
      Emit('  if Sockets.fpbind(Result, @Addr, SizeOf(Addr)) <> 0 then');
      Emit('  begin');
      Emit('    Sockets.CloseSocket(Result);');
      Emit('    Exit(-1);');
      Emit('  end;');
      Emit('  if Sockets.fplisten(Result, Backlog) <> 0 then');
      Emit('  begin');
      Emit('    Sockets.CloseSocket(Result);');
      Emit('    Exit(-1);');
      Emit('  end;');
      Emit('end;');
      Emit('');
      Emit('function DelSafeSocketAccept(ListenFd: LongInt): LongInt;');
      Emit('var');
      Emit('  Addr: TInetSockAddr;');
      Emit('  AddrLen: LongInt;');
      Emit('begin');
      Emit('  AddrLen := SizeOf(Addr);');
      Emit('  Result := Sockets.fpaccept(ListenFd, @Addr, @AddrLen);');
      Emit('end;');
      Emit('');
      Emit(

        'function DelSafeSocketConnect(const Host: String; Port: Word): LongInt;'
      );
      Emit('var');
      Emit('  Addr: TInetSockAddr;');
      Emit('begin');
      Emit('  Result := Sockets.fpsocket(AF_INET, SOCK_STREAM, 0);');
      Emit('  if Result < 0 then Exit(-1);');
      Emit('  FillChar(Addr, SizeOf(Addr), 0);');
      Emit('  Addr.sin_family := AF_INET;');
      Emit('  Addr.sin_port := Sockets.htons(Port);');
      Emit('  Addr.sin_addr := Sockets.StrToNetAddr(Host);');
      Emit('  if Sockets.fpconnect(Result, @Addr, SizeOf(Addr)) <> 0 then');
      Emit('  begin');
      Emit('    Sockets.CloseSocket(Result);');
      Emit('    Exit(-1);');
      Emit('  end;');
      Emit('end;');
      Emit('');
      Emit(

          'function DelSafeSocketSend(Fd: LongInt; const Data: String): LongInt;'
      );
      Emit('var Off, Sent, Len: LongInt;');
      Emit('begin');
      Emit('  Len := Length(Data);');
      Emit('  if Len = 0 then Exit(0);');
      Emit('  Off := 0;');
      Emit('  while Off < Len do');
      Emit('  begin');
      Emit('    Sent := Sockets.fpsend(Fd, @Data[Off + 1], Len - Off, 0);');
      Emit('    if Sent <= 0 then begin if Off > 0 then Exit(Off) else Exit(-1); end;');
      Emit('    Off := Off + Sent;');
      Emit('  end;');
      Emit('  Result := Off;');
      Emit('end;');
      Emit('');
      Emit('function DelSafeSocketRecv(Fd: LongInt; MaxLen: LongInt): String;');
      Emit('var');
      Emit('  Buf: array of Char;');
      Emit('  Bytes: LongInt;');
      Emit('begin');
      Emit('  SetLength(Buf, MaxLen);');
      Emit('  Bytes := Sockets.fprecv(Fd, @Buf[0], MaxLen, 0);');
      Emit('  if Bytes > 0 then');
      Emit('    SetString(Result, PChar(@Buf[0]), Bytes)');
      Emit('  else');
      Emit('    Result := '''';');
      Emit('end;');
      Emit('');
      Emit('procedure DelSafeSocketClose(Fd: LongInt);');
      Emit('begin');
      Emit('  if Fd >= 0 then Sockets.CloseSocket(Fd);');
      Emit('end;');
      Emit('');
      Emit(

       'function DelSafeSocketSetTimeout(Fd, ReadMs, WriteMs: LongInt): Boolean;'
      );
      Emit('{$IFDEF WINDOWS}');
      Emit('var MsVal: LongWord;');
      Emit('begin');
      Emit('  Result := True;');
      Emit('  if Fd < 0 then Exit(False);');
      Emit(

'  if ReadMs > 0 then begin MsVal := LongWord(ReadMs); if Sockets.fpsetsockopt(Fd, SOL_SOCKET, $1006, @MsVal, SizeOf(MsVal)) <> 0 then Result := False; end;'
      );
      Emit(

'  if WriteMs > 0 then begin MsVal := LongWord(WriteMs); if Sockets.fpsetsockopt(Fd, SOL_SOCKET, $1005, @MsVal, SizeOf(MsVal)) <> 0 then Result := False; end;'
      );
      Emit('end;');
      Emit('{$ELSE}');
      Emit('type TDelSafeTimeVal = record tv_sec, tv_usec: PtrInt; end;');
      Emit('var TV: TDelSafeTimeVal;');
      Emit('begin');
      Emit('  Result := True;');
      Emit('  if Fd < 0 then Exit(False);');
      Emit(

'  if ReadMs > 0 then begin TV.tv_sec := ReadMs div 1000; TV.tv_usec := (ReadMs mod 1000) * 1000; if Sockets.fpsetsockopt(Fd, SOL_SOCKET, SO_RCVTIMEO, @TV, SizeOf(TV)) <> 0 then Result := False; end;'
      );
      Emit(

'  if WriteMs > 0 then begin TV.tv_sec := WriteMs div 1000; TV.tv_usec := (WriteMs mod 1000) * 1000; if Sockets.fpsetsockopt(Fd, SOL_SOCKET, SO_SNDTIMEO, @TV, SizeOf(TV)) <> 0 then Result := False; end;'
      );
      Emit('end;');
      Emit('{$ENDIF}');
      Emit('');
      Emit('function DelSafeSocketPeerIP(Fd: LongInt): String;');
      Emit('var');
      Emit('  Addr: TInetSockAddr;');
      Emit('  AddrLen: TSockLen;');
      Emit('begin');
      Emit('  AddrLen := SizeOf(Addr);');
      Emit('  FillChar(Addr, SizeOf(Addr), 0);');
      Emit('  if Sockets.fpgetpeername(Fd, @Addr, @AddrLen) = 0 then');
      Emit('  begin');
      Emit('    Result := Sockets.NetAddrToStr(Addr.sin_addr);');
      Emit('    if Result = '''' then Result := ''127.0.0.1'';');
      Emit('  end');
      Emit('  else');
      Emit('    Result := ''127.0.0.1'';');
      Emit('end;');
      Emit('');
      Emit(

    'function DelSafeSocketSendHex(Fd: LongInt; const HexData: String): LongInt;'
      );
      Emit('var');
      Emit('  Buf: array of Byte;');
      Emit('  N, I, Off, Sent: LongInt;');
      Emit('begin');
      Emit('  N := Length(HexData) div 2;');
      Emit('  if N <= 0 then Exit(0);');
      Emit('  SetLength(Buf, N);');
      Emit('  for I := 0 to N - 1 do');
      Emit(

      '    Buf[I] := Byte(StrToIntDef(''$'' + Copy(HexData, I * 2 + 1, 2), 0));'
      );
      Emit('  Off := 0;');
      Emit('  while Off < N do');
      Emit('  begin');
      Emit('    Sent := Sockets.fpsend(Fd, @Buf[Off], N - Off, 0);');
      Emit('    if Sent <= 0 then begin if Off > 0 then Exit(Off) else Exit(-1); end;');
      Emit('    Off := Off + Sent;');
      Emit('  end;');
      Emit('  Result := Off;');
      Emit('end;');
      Emit('');
      Emit('function DelSafeSocketRecvHex(Fd, MaxLen: LongInt): String;');
      Emit('var');
      Emit('  Buf: array of Byte;');
      Emit('  Bytes, I: LongInt;');
      Emit('begin');
      Emit('  Result := '''';');
      Emit('  if MaxLen <= 0 then MaxLen := 4096;');
      Emit('  SetLength(Buf, MaxLen);');
      Emit('  Bytes := Sockets.fprecv(Fd, @Buf[0], MaxLen, 0);');
      Emit('  if Bytes > 0 then');
      Emit('    for I := 0 to Bytes - 1 do');
      Emit('      Result := Result + LowerCase(IntToHex(Buf[I], 2));');
      Emit('end;');
      Emit('');
      Emit('function DelSafeSocketSendBytes(Fd: LongInt; const AData: TDelSafeDyn_UInt8): LongInt;');
      Emit('var N, Off, Sent: LongInt;');
      Emit('begin');
      Emit('  N := Length(AData);');
      Emit('  if (Fd < 0) or (N <= 0) then Exit(0);');
      Emit('  Off := 0;');
      Emit('  while Off < N do begin');
      Emit('    Sent := Sockets.fpsend(Fd, @AData[Off], N - Off, 0);');
      Emit('    if Sent <= 0 then begin if Off > 0 then Exit(Off) else Exit(-1); end;');
      Emit('    Off := Off + Sent;');
      Emit('  end;');
      Emit('  Result := Off;');
      Emit('end;');
      Emit('');
      Emit('function DelSafeSocketRecvBytes(Fd, MaxLen: LongInt): TDelSafeDyn_UInt8;');
      Emit('var Bytes: LongInt;');
      Emit('begin');
      Emit('  SetLength(Result, 0);');
      Emit('  if Fd < 0 then Exit;');
      Emit('  if MaxLen <= 0 then MaxLen := 4096;');
      Emit('  SetLength(Result, MaxLen);');
      Emit('  Bytes := Sockets.fprecv(Fd, @Result[0], MaxLen, 0);');
      Emit('  if Bytes <= 0 then SetLength(Result, 0) else SetLength(Result, Bytes);');
      Emit('end;');
      Emit('');
      Emit('function DelSafeSocketSendFile(Fd: LongInt; const Path: String): Int64;');
      Emit('var');
      Emit('  FH: THandle;');
      Emit('  Buf: array[0..65535] of Byte;');
      Emit('  Rd, Off, Sent: LongInt;');
      Emit('begin');
      Emit('  if (Fd < 0) or (Path = '''') then Exit(-1);');
      Emit('  FH := FileOpen(Path, fmOpenRead or fmShareDenyNone);');
      Emit('  if FH = THandle(-1) then Exit(-1);');
      Emit('  Result := 0;');
      Emit('  try');
      Emit('    Rd := FileRead(FH, Buf[0], SizeOf(Buf));');
      Emit('    while Rd > 0 do');
      Emit('    begin');
      Emit('      Off := 0;');
      Emit('      while Off < Rd do');
      Emit('      begin');
      Emit('        Sent := Sockets.fpsend(Fd, @Buf[Off], Rd - Off, 0);');
      Emit('        if Sent <= 0 then Exit(-1);');
      Emit('        Off := Off + Sent;');
      Emit('        Result := Result + Sent;');
      Emit('      end;');
      Emit('      Rd := FileRead(FH, Buf[0], SizeOf(Buf));');
      Emit('    end;');
      Emit('  finally');
      Emit('    FileClose(FH);');
      Emit('  end;');
      Emit('end;');
      Emit('{$IFDEF WINDOWS}');
      Emit('type');
      Emit('  TDelSafeFdSet = record');
      Emit('    fd_count: LongWord;');
      Emit('    fd_array: array[0..63] of PtrUInt;');
      Emit('  end;');
      Emit('  PDelSafeFdSet = ^TDelSafeFdSet;');
      Emit('  TDelSafeTimeVal = record');
      Emit('    tv_sec: LongInt;');
      Emit('    tv_usec: LongInt;');
      Emit('  end;');
      Emit('  PDelSafeTimeVal = ^TDelSafeTimeVal;');
      Emit('function DelSafeWinIoctlSocket(s: PtrUInt; cmd: LongInt; var argp: LongWord): LongInt; stdcall; external ''ws2_32.dll'' name ''ioctlsocket'';');
      Emit('function DelSafeWinSelect(nfds: LongInt; readfds, writefds, exceptfds: PDelSafeFdSet; timeout: PDelSafeTimeVal): LongInt; stdcall; external ''ws2_32.dll'' name ''select'';');
      Emit('function DelSafeSocketSetNonBlocking(Fd: LongInt; NonBlocking: Boolean): Boolean;');
      Emit('var Mode: LongWord;');
      Emit('begin');
      Emit('  if Fd < 0 then Exit(False);');
      Emit('  if NonBlocking then Mode := 1 else Mode := 0;');
      Emit('  Result := DelSafeWinIoctlSocket(PtrUInt(Fd), LongInt($8004667E), Mode) = 0;');
      Emit('end;');
      Emit('function DelSafeSocketPoll(Fd, Events, TimeoutMs: LongInt): LongInt;');
      Emit('var RFds, WFds, EFds: TDelSafeFdSet; PRF, PWF: PDelSafeFdSet; TV: TDelSafeTimeVal; PTV: PDelSafeTimeVal; Rc, OutMask: LongInt;');
      Emit('begin');
      Emit('  if Fd < 0 then Exit(-1);');
      Emit('  RFds.fd_count := 0; WFds.fd_count := 0; EFds.fd_count := 0; PRF := nil; PWF := nil;');
      Emit('  if (Events and 1) <> 0 then begin RFds.fd_count := 1; RFds.fd_array[0] := PtrUInt(Fd); PRF := @RFds; end;');
      Emit('  if (Events and 2) <> 0 then begin WFds.fd_count := 1; WFds.fd_array[0] := PtrUInt(Fd); PWF := @WFds; end;');
      Emit('  EFds.fd_count := 1; EFds.fd_array[0] := PtrUInt(Fd);');
      Emit('  if TimeoutMs >= 0 then begin TV.tv_sec := TimeoutMs div 1000; TV.tv_usec := (TimeoutMs mod 1000) * 1000; PTV := @TV; end else PTV := nil;');
      Emit('  Rc := DelSafeWinSelect(0, PRF, PWF, @EFds, PTV);');
      Emit('  if Rc < 0 then Exit(-1);');
      Emit('  if Rc = 0 then Exit(0);');
      Emit('  OutMask := 0;');
      Emit('  if (PRF <> nil) and (RFds.fd_count > 0) then OutMask := OutMask or 1;');
      Emit('  if (PWF <> nil) and (WFds.fd_count > 0) then OutMask := OutMask or 2;');
      Emit('  if EFds.fd_count > 0 then OutMask := OutMask or 4;');
      Emit('  Result := OutMask;');
      Emit('end;');
      Emit('function DelSafeSocketPollMany(const Fds, Events: TDelSafeDyn_Int32; TimeoutMs: LongInt): TDelSafeDyn_Int32;');
      Emit('var N, NE, I, J, Offset, ChunkEnd, Ev, Rc, OutMask, ChunkTimeout: LongInt; RFds, WFds, EFds: TDelSafeFdSet; PRF, PWF: PDelSafeFdSet; TV: TDelSafeTimeVal; PTV: PDelSafeTimeVal;');
      Emit('begin');
      Emit('  N := Length(Fds); NE := Length(Events); SetLength(Result, N);');
      Emit('  for I := 0 to N - 1 do Result[I] := 0;');
      Emit('  if N <= 0 then Exit;');
      Emit('  Offset := 0;');
      Emit('  while Offset < N do begin');
      Emit('    ChunkEnd := Offset + 64; if ChunkEnd > N then ChunkEnd := N;');
      Emit('    RFds.fd_count := 0; WFds.fd_count := 0; EFds.fd_count := 0;');
      Emit('    for I := Offset to ChunkEnd - 1 do if Fds[I] >= 0 then begin');
      Emit('      if I < NE then Ev := Events[I] else Ev := 0;');
      Emit('      if (Ev and 1) <> 0 then begin RFds.fd_array[RFds.fd_count] := PtrUInt(Fds[I]); Inc(RFds.fd_count); end;');
      Emit('      if (Ev and 2) <> 0 then begin WFds.fd_array[WFds.fd_count] := PtrUInt(Fds[I]); Inc(WFds.fd_count); end;');
      Emit('      EFds.fd_array[EFds.fd_count] := PtrUInt(Fds[I]); Inc(EFds.fd_count);');
      Emit('    end;');
      Emit('    if (RFds.fd_count = 0) and (WFds.fd_count = 0) and (EFds.fd_count = 0) then begin Offset := ChunkEnd; Continue; end;');
      Emit('    if RFds.fd_count > 0 then PRF := @RFds else PRF := nil;');
      Emit('    if WFds.fd_count > 0 then PWF := @WFds else PWF := nil;');
      Emit('    if Offset = 0 then ChunkTimeout := TimeoutMs else ChunkTimeout := 0;');
      Emit('    if ChunkTimeout >= 0 then begin TV.tv_sec := ChunkTimeout div 1000; TV.tv_usec := (ChunkTimeout mod 1000) * 1000; PTV := @TV; end else PTV := nil;');
      Emit('    Rc := DelSafeWinSelect(0, PRF, PWF, @EFds, PTV);');
      Emit('    if Rc > 0 then for I := Offset to ChunkEnd - 1 do if Fds[I] >= 0 then begin');
      Emit('      OutMask := 0;');
      Emit('      for J := 0 to LongInt(RFds.fd_count) - 1 do if RFds.fd_array[J] = PtrUInt(Fds[I]) then begin OutMask := OutMask or 1; Break; end;');
      Emit('      for J := 0 to LongInt(WFds.fd_count) - 1 do if WFds.fd_array[J] = PtrUInt(Fds[I]) then begin OutMask := OutMask or 2; Break; end;');
      Emit('      for J := 0 to LongInt(EFds.fd_count) - 1 do if EFds.fd_array[J] = PtrUInt(Fds[I]) then begin OutMask := OutMask or 4; Break; end;');
      Emit('      Result[I] := OutMask;');
      Emit('    end;');
      Emit('    Offset := ChunkEnd;');
      Emit('  end;');
      Emit('end;');
      Emit('{$ELSE}');
      Emit('{$IFDEF UNIX}');
      Emit('function DelSafeSocketSetNonBlocking(Fd: LongInt; NonBlocking: Boolean): Boolean;');
      Emit('var Flags: LongInt;');
      Emit('begin');
      Emit('  if Fd < 0 then Exit(False);');
      Emit('  Flags := BaseUnix.FpFcntl(Fd, F_GETFL, 0);');
      Emit('  if Flags < 0 then Exit(False);');
      Emit('  if NonBlocking then Flags := Flags or O_NONBLOCK else Flags := Flags and (not O_NONBLOCK);');
      Emit('  Result := BaseUnix.FpFcntl(Fd, F_SETFL, Flags) = 0;');
      Emit('end;');
      Emit('function DelSafeSocketPoll(Fd, Events, TimeoutMs: LongInt): LongInt;');
      Emit('var PFd: BaseUnix.TPollFd; Rc, OutMask: LongInt;');
      Emit('begin');
      Emit('  if Fd < 0 then Exit(-1);');
      Emit('  PFd.fd := Fd; PFd.events := 0; PFd.revents := 0;');
      Emit('  if (Events and 1) <> 0 then PFd.events := PFd.events or POLLIN;');
      Emit('  if (Events and 2) <> 0 then PFd.events := PFd.events or POLLOUT;');
      Emit('  Rc := BaseUnix.fpPoll(@PFd, 1, TimeoutMs);');
      Emit('  if Rc < 0 then Exit(-1); if Rc = 0 then Exit(0);');
      Emit('  OutMask := 0;');
      Emit('  if (PFd.revents and POLLIN) <> 0 then OutMask := OutMask or 1;');
      Emit('  if (PFd.revents and POLLOUT) <> 0 then OutMask := OutMask or 2;');
      Emit('  if (PFd.revents and (POLLERR or POLLHUP or POLLNVAL)) <> 0 then OutMask := OutMask or 4;');
      Emit('  Result := OutMask;');
      Emit('end;');
      Emit('function DelSafeSocketPollMany(const Fds, Events: TDelSafeDyn_Int32; TimeoutMs: LongInt): TDelSafeDyn_Int32;');
      Emit('var N, NE, I, Rc, OutMask, Ev: LongInt; PFds: array of BaseUnix.TPollFd;');
      Emit('begin');
      Emit('  N := Length(Fds); NE := Length(Events); SetLength(Result, N);');
      Emit('  for I := 0 to N - 1 do Result[I] := 0;');
      Emit('  if N <= 0 then Exit;');
      Emit('  SetLength(PFds, N);');
      Emit('  for I := 0 to N - 1 do begin');
      Emit('    PFds[I].fd := Fds[I]; PFds[I].events := 0; PFds[I].revents := 0;');
      Emit('    if I < NE then Ev := Events[I] else Ev := 0;');
      Emit('    if (Ev and 1) <> 0 then PFds[I].events := PFds[I].events or POLLIN;');
      Emit('    if (Ev and 2) <> 0 then PFds[I].events := PFds[I].events or POLLOUT;');
      Emit('  end;');
      Emit('  Rc := BaseUnix.fpPoll(@PFds[0], N, TimeoutMs);');
      Emit('  if Rc <= 0 then Exit;');
      Emit('  for I := 0 to N - 1 do begin');
      Emit('    OutMask := 0;');
      Emit('    if (PFds[I].revents and POLLIN) <> 0 then OutMask := OutMask or 1;');
      Emit('    if (PFds[I].revents and POLLOUT) <> 0 then OutMask := OutMask or 2;');
      Emit('    if (PFds[I].revents and (POLLERR or POLLHUP or POLLNVAL)) <> 0 then OutMask := OutMask or 4;');
      Emit('    Result[I] := OutMask;');
      Emit('  end;');
      Emit('end;');
      Emit('{$ELSE}');
      Emit('function DelSafeSocketSetNonBlocking(Fd: LongInt; NonBlocking: Boolean): Boolean; begin Result := False; end;');
      Emit('function DelSafeSocketPoll(Fd, Events, TimeoutMs: LongInt): LongInt; begin Result := -1; end;');
      Emit('function DelSafeSocketPollMany(const Fds, Events: TDelSafeDyn_Int32; TimeoutMs: LongInt): TDelSafeDyn_Int32; begin SetLength(Result, 0); end;');
      Emit('{$ENDIF}');
      Emit('{$ENDIF}');
      Emit('{$ELSE}');
      Emit('function DelSafeSocketCreate(): LongInt; begin Result := -1; end;');
      Emit(

'function DelSafeSocketListen(Port: Word; Backlog: LongInt): LongInt; begin Result := -1; end;'
      );
      Emit(

'function DelSafeSocketAccept(ListenFd: LongInt): LongInt; begin Result := -1; end;'
      );
      Emit(

'function DelSafeSocketConnect(const Host: String; Port: Word): LongInt; begin Result := -1; end;'
      );
      Emit(

'function DelSafeSocketSend(Fd: LongInt; const Data: String): LongInt; begin Result := 0; end;'
      );
      Emit(

'function DelSafeSocketRecv(Fd: LongInt; MaxLen: LongInt): String; begin Result := ''''; end;'
      );
      Emit('procedure DelSafeSocketClose(Fd: LongInt); begin end;');
      Emit(

'function DelSafeSocketSetTimeout(Fd, ReadMs, WriteMs: LongInt): Boolean; begin Result := False; end;'
      );
      Emit(

'function DelSafeSocketPeerIP(Fd: LongInt): String; begin Result := ''127.0.0.1''; end;'
      );
      Emit(

'function DelSafeSocketSendHex(Fd: LongInt; const HexData: String): LongInt; begin Result := 0; end;'
      );
      Emit(

'function DelSafeSocketRecvHex(Fd, MaxLen: LongInt): String; begin Result := ''''; end;'
      );
      Emit('function DelSafeSocketSendBytes(Fd: LongInt; const AData: TDelSafeDyn_UInt8): LongInt; begin Result := -1; end;');
      Emit('function DelSafeSocketRecvBytes(Fd, MaxLen: LongInt): TDelSafeDyn_UInt8; begin SetLength(Result, 0); end;');
      Emit(

'function DelSafeSocketSendFile(Fd: LongInt; const Path: String): Int64; begin Result := -1; end;'
      );
      Emit('function DelSafeSocketSetNonBlocking(Fd: LongInt; NonBlocking: Boolean): Boolean; begin Result := False; end;');
      Emit('function DelSafeSocketPoll(Fd, Events, TimeoutMs: LongInt): LongInt; begin Result := -1; end;');
      Emit('function DelSafeSocketPollMany(const Fds, Events: TDelSafeDyn_Int32; TimeoutMs: LongInt): TDelSafeDyn_Int32; begin SetLength(Result, 0); end;');
      Emit('{$ENDIF}');
      Emit('');
    End;

  If NeedSignal Then
    Begin
      Emit('{$IFNDEF PAS2JS}');
      Emit('var');
      Emit('  DelSafeSigFlag: LongInt = 0;');
      Emit('  DelSafeSigCode: LongInt = 0;');
      Emit('{$IFDEF WINDOWS}');
      Emit('function DelSafeWinSetConsoleCtrlHandler(Handler: Pointer; Add: LongBool): LongBool; stdcall; external ''kernel32.dll'' name ''SetConsoleCtrlHandler'';');
      Emit('function DelSafeConsoleCtrlHandler(CtrlType: LongWord): LongBool; stdcall;');
      Emit('begin');
      Emit('  if (CtrlType = 0) or (CtrlType = 1) or (CtrlType = 2) or (CtrlType = 6) then');
      Emit('  begin');
      Emit('    if CtrlType = 0 then InterlockedExchange(DelSafeSigCode, 2)');
      Emit('    else InterlockedExchange(DelSafeSigCode, 15);');
      Emit('    InterlockedExchange(DelSafeSigFlag, 1);');
      Emit('    Result := True;');
      Emit('  end');
      Emit('  else');
      Emit('    Result := False;');
      Emit('end;');
      Emit('function DelSafeSignalInstallShutdown(): Boolean;');
      Emit('begin');
      Emit('  Result := DelSafeWinSetConsoleCtrlHandler(@DelSafeConsoleCtrlHandler, True);');
      Emit('end;');
      Emit('function DelSafeSignalHasShutdown(): Boolean; begin Result := InterlockedCompareExchange(DelSafeSigFlag, 0, 0) <> 0; end;');
      Emit('function DelSafeSignalLastCode(): LongInt; begin Result := InterlockedCompareExchange(DelSafeSigCode, 0, 0); end;');
      Emit('procedure DelSafeSignalResetShutdown(); begin InterlockedExchange(DelSafeSigFlag, 0); InterlockedExchange(DelSafeSigCode, 0); end;');
      Emit('procedure DelSafeSignalTriggerShutdown(Code: LongInt); begin InterlockedExchange(DelSafeSigCode, Code); InterlockedExchange(DelSafeSigFlag, 1); end;');
      Emit('{$ELSE}');
      Emit('{$IFDEF UNIX}');
      Emit('procedure DelSafePosixSigHandler(Sig: LongInt); cdecl;');
      Emit('begin');
      Emit('  DelSafeSigCode := Sig;');
      Emit('  DelSafeSigFlag := 1;');
      Emit('end;');
      Emit('function DelSafeSignalInstallShutdown(): Boolean;');
      Emit('begin');
      Emit('  BaseUnix.FpSignal(SIGINT, SignalHandler(@DelSafePosixSigHandler));');
      Emit('  BaseUnix.FpSignal(SIGTERM, SignalHandler(@DelSafePosixSigHandler));');
      Emit('  Result := True;');
      Emit('end;');
      Emit('{$ELSE}');
      Emit('function DelSafeSignalInstallShutdown(): Boolean; begin Result := False; end;');
      Emit('{$ENDIF}');
      Emit('function DelSafeSignalHasShutdown(): Boolean; begin Result := DelSafeSigFlag <> 0; end;');
      Emit('function DelSafeSignalLastCode(): LongInt; begin Result := DelSafeSigCode; end;');
      Emit('procedure DelSafeSignalResetShutdown(); begin DelSafeSigFlag := 0; DelSafeSigCode := 0; end;');
      Emit('procedure DelSafeSignalTriggerShutdown(Code: LongInt); begin DelSafeSigCode := Code; DelSafeSigFlag := 1; end;');
      Emit('{$ENDIF}');
      Emit('{$ELSE}');
      Emit('function DelSafeSignalInstallShutdown(): Boolean; begin Result := False; end;');
      Emit('function DelSafeSignalHasShutdown(): Boolean; begin Result := False; end;');
      Emit('function DelSafeSignalLastCode(): LongInt; begin Result := 0; end;');
      Emit('procedure DelSafeSignalResetShutdown(); begin end;');
      Emit('procedure DelSafeSignalTriggerShutdown(Code: LongInt); begin end;');
      Emit('{$ENDIF}');
      Emit('');
    End;

  If Pos('DelSafeSync', RefText) > 0 Then
    Begin
      Emit('{$IFNDEF PAS2JS}');
      Emit('function DelSafeSyncAtomicNew(AInit: Int32): Pointer;');
      Emit('var P: PLongInt;');
      Emit('begin');
      Emit('  New(P);');
      Emit('  P^ := AInit;');
      Emit('  Result := P;');
      Emit('end;');
      Emit('');
      Emit('function DelSafeSyncAtomicLoad(P: Pointer): Int32;');
      Emit('begin');
      Emit('  if P = nil then Exit(0);');
      Emit('  Result := InterlockedExchangeAdd(PLongInt(P)^, 0);');
      Emit('end;');
      Emit('');
      Emit('procedure DelSafeSyncAtomicStore(P: Pointer; V: Int32);');
      Emit('begin');
      Emit('  if P <> nil then InterlockedExchange(PLongInt(P)^, V);');
      Emit('end;');
      Emit('');
      Emit('function DelSafeSyncAtomicAdd(P: Pointer; Delta: Int32): Int32;');
      Emit('begin');
      Emit('  if P = nil then Exit(0);');
      Emit('  Result := InterlockedExchangeAdd(PLongInt(P)^, Delta) + Delta;');
      Emit('end;');
      Emit('');
      Emit(

  'function DelSafeSyncAtomicCas(P: Pointer; Expected, Desired: Int32): Boolean;'
      );
      Emit('begin');
      Emit('  if P = nil then Exit(False);');
      Emit(

'  Result := InterlockedCompareExchange(PLongInt(P)^, Desired, Expected) = Expected;'
      );
      Emit('end;');
      Emit('');
      Emit('procedure DelSafeSyncAtomicFree(P: Pointer);');
      Emit('begin');
      Emit('  if P <> nil then Dispose(PLongInt(P));');
      Emit('end;');
      Emit('');
      Emit('function DelSafeSyncMutexNew(): Pointer;');
      Emit('var M: PRTLCriticalSection;');
      Emit('begin');
      Emit('  New(M);');
      Emit('  System.InitCriticalSection(M^);');
      Emit('  Result := M;');
      Emit('end;');
      Emit('');
      Emit('procedure DelSafeSyncMutexLock(P: Pointer);');
      Emit('begin');
      Emit(

      '  if P <> nil then System.EnterCriticalSection(PRTLCriticalSection(P)^);'
      );
      Emit('end;');
      Emit('');
      Emit('function DelSafeSyncMutexTryLock(P: Pointer): Boolean;');
      Emit('begin');
      Emit('  if P = nil then Exit(False);');
      Emit(

     '  Result := System.TryEnterCriticalSection(PRTLCriticalSection(P)^) <> 0;'
      );
      Emit('end;');
      Emit('');
      Emit('procedure DelSafeSyncMutexUnlock(P: Pointer);');
      Emit('begin');
      Emit(

      '  if P <> nil then System.LeaveCriticalSection(PRTLCriticalSection(P)^);'
      );
      Emit('end;');
      Emit('');
      Emit('procedure DelSafeSyncMutexFree(P: Pointer);');
      Emit('begin');
      Emit('  if P <> nil then');
      Emit('  begin');
      Emit('    System.DoneCriticalSection(PRTLCriticalSection(P)^);');
      Emit('    Dispose(PRTLCriticalSection(P));');
      Emit('  end;');
      Emit('end;');
      Emit('{$ENDIF}');
      Emit('');
    End;
End;

Procedure TDelSafeEmitterPascal.EmitTopologicalTypesAndMonads(Const TypeUsed:
                                                             Array Of Boolean;
                                                             OptTags, OptInners:
                                                             TStrings; Const
                                                             OptUsed: Array Of
                                                             Boolean;
                                                             ResTags, ResVals,
                                                             ResErrs: TStrings;
                                                             Const ResUsed:
                                                             Array Of Boolean);

Var 
  ItemKind, ItemIdx: array Of Integer;
  ItemKey: array Of string;
  ItemDeps: array Of TStringList;
  ItemEmitted: array Of Boolean;
  Count, I, J, K, Rem, ReadyIdx: Integer;
  Node: TASTNode;
  Rec: TASTRecordDecl;
  Enm: TASTEnumDecl;
  VarN: TASTEnumVariant;
  FnParams2: TStringList;
  FnRet2, FnPSig: string;
  FIdx: Integer;

Procedure AddDepToList(Deps: TStrings; Const TStr: String);

Var 
  T, InnerT, VT, ET, M, RetT: string;
  POf: Integer;
  FnP: TStringList;
Begin
  T := ResolveAliasType(Trim(TStr));
  If (T = '') Or (Pos('^', T) = 1) Or (Pos('Box<', T) = 1) Or
     (T = 'Int8') Or (T = 'Int16') Or (T = 'Int32') Or (T = 'Int64') Or
     (T = 'UInt8') Or (T = 'UInt16') Or (T = 'UInt32') Or (T = 'UInt64') Or
     (T = 'Float32') Or (T = 'Float64') Or (T = 'Bool') Or (T = 'Char') Or
     (T = 'String') Or (T = 'Pointer') Then
    Exit;
  FnP := TStringList.Create;
  Try
    If IsSpanType(T, InnerT) Then
      Begin
        Deps.Add('__SPAN_' + UpperCase(SpanTypeTag(InnerT)));
        Exit;
      End;
    If SplitCFnType(T, FnP, RetT) Then
      Begin
        Deps.Add('__CFN_' + UpperCase(CFnTypeTag(T)));
        Exit;
      End;
    If SplitFnType(T, FnP, RetT) Then
      Begin
        Deps.Add('__FN_' + UpperCase(FnTypeTag(T)));
        Exit;
      End;
  Finally
    FnP.Free;
End;
If Pos('array of ', T) = 1 Then
  Begin
    InnerT := Trim(Copy(T, 10, Length(T)));
    If Not ((InnerT = 'Int8') Or (InnerT = 'Int16') Or (InnerT = 'Int32') Or (
       InnerT = 'Int64') Or
       (InnerT = 'UInt8') Or (InnerT = 'UInt16') Or (InnerT = 'UInt32') Or (
       InnerT = 'UInt64') Or
       (InnerT = 'Float32') Or (InnerT = 'Float64') Or (InnerT = 'Bool') Or (
       InnerT = 'Char') Or
       (InnerT = 'String') Or (InnerT = 'Pointer')) Then
      Deps.Add('__DYN_' + UpperCase(MangleTypeTag(InnerT)))
    Else
      AddDepToList(Deps, InnerT);
    Exit;
  End;
If Pos('array[', T) = 1 Then
  Begin
    POf := Pos(' of ', T);
    If POf > 0 Then AddDepToList(Deps, Copy(T, POf + 4, Length(T)));
    Exit;
  End;
If IsMapType(T, VT, ET) Then Exit;
If (Copy(T, 1, 5) = 'Task<') And (T[Length(T)] = '>') Then
  Begin
    InnerT := Trim(Copy(T, 6, Length(T) - 6));
    If InnerT = '' Then InnerT := 'Void';
    Deps.Add('__TASK_' + UpperCase(MangleTypeTag(InnerT)));
    Exit;
  End;
If (Copy(T, 1, 8) = 'Channel<') And (T[Length(T)] = '>') Then
  Begin
    InnerT := Trim(Copy(T, 9, Length(T) - 9));
    If InnerT = '' Then InnerT := 'Int32';
    Deps.Add('__CHAN_' + UpperCase(MangleTypeTag(InnerT)));
    Exit;
  End;
If IsTypedValueOption(T, InnerT) Then
  Begin
    Deps.Add('__OPT_' + UpperCase(MangleTypeTag(InnerT)));
    Exit;
  End;
If IsTypedResult(T, VT, ET) Then
  Begin
    M := MangleTypeTag(VT) + '__' + MangleTypeTag(ET);
    Deps.Add('__RES_' + UpperCase(M));
    Exit;
  End;
Deps.Add(UpperCase(T));
End;

Function AllDepsEmitted(Idx: Integer): Boolean;

Var 
  D, M: Integer;
  DepKey: string;
Begin
  Result := True;
  For D := 0 To ItemDeps[Idx].Count - 1 Do
    Begin
      DepKey := ItemDeps[Idx][D];
      If DepKey = ItemKey[Idx] Then Continue;
      For M := 0 To Count - 1 Do
        If (Not ItemEmitted[M]) And (ItemKey[M] = DepKey) Then
          Exit(False);
    End;
End;

Procedure AppendItem(Kind, Idx: Integer; Const Key: String);
Begin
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
End;

Begin
  Count := 0;
  For I := 0 To FModule.Types.Count - 1 Do
    Begin
      If Not TypeUsed[I] Then Continue;
      Node := TASTNode(FModule.Types[I]);
      If (Node is TASTRecordDecl) And (TASTRecordDecl(Node).GenericParams.Count
         > 0) Then Continue;
      If Node is TASTMapDecl Then Continue;
      If Node is TASTRecordDecl Then
        Begin
          Rec := TASTRecordDecl(Node);
          AppendItem(0, I, UpperCase(Rec.Name));
          For J := 0 To Rec.Fields.Count - 1 Do
            If Not IsSelfRefDynArrayType(TASTRecordField(Rec.Fields[J]).TypeName, Rec.Name) Then
              AddDepToList(ItemDeps[Count - 1], TASTRecordField(Rec.Fields[J]).
              TypeName);
        End
      Else If Node is TASTEnumDecl Then
             Begin
               Enm := TASTEnumDecl(Node);
               AppendItem(0, I, UpperCase(Enm.Name));
               If Enm.HasPayload Then
                 For J := 0 To Enm.Variants.Count - 1 Do
                   Begin
                     VarN := TASTEnumVariant(Enm.Variants[J]);
                     For K := 0 To VarN.Fields.Count - 1 Do
                       If Not IsSelfRefDynArrayType(TASTRecordField(VarN.Fields[K]).TypeName, Enm.Name) Then
                         AddDepToList(ItemDeps[Count - 1], TASTRecordField(VarN.
                                      Fields[K]).TypeName);
                   End;
             End
      Else If Node is TASTArrayDecl Then
             Begin
               AppendItem(0, I, UpperCase(TASTArrayDecl(Node).Name));
               AddDepToList(ItemDeps[Count - 1], TASTArrayDecl(Node).ElemType);
             End
      Else If Node is TASTSetDecl Then
             AppendItem(0, I, UpperCase(TASTSetDecl(Node).Name))
      Else If Node is TASTSubrangeDecl Then
             AppendItem(0, I, UpperCase(TASTSubrangeDecl(Node).Name))
      Else If Node is TASTTypeAliasDecl Then
             Begin
               AppendItem(0, I, UpperCase(TASTTypeAliasDecl(Node).Name));
               AddDepToList(ItemDeps[Count - 1], TASTTypeAliasDecl(Node).
               TargetType);
             End;
    End;

  For I := 0 To OptTags.Count - 1 Do
    Begin
      If FEmittedOptTags.IndexOf(OptTags[I]) >= 0 Then Continue;
      If FInUnitInterfaceEmit And SpanUsesPrivateType(OptInners[I]) Then Continue;
      If (I <= High(OptUsed)) And OptUsed[I] And
         (Not (FSharedRuntime And ((OptTags[I] = 'Int32') Or (OptTags[I] = 'Float64')))) Then
        Begin
          AppendItem(1, I, '__OPT_' + UpperCase(OptTags[I]));
          AddDepToList(ItemDeps[Count - 1], OptInners[I]);
        End;
    End;

  For I := 0 To ResTags.Count - 1 Do
    Begin
      If FEmittedResTags.IndexOf(ResTags[I]) >= 0 Then Continue;
      If FInUnitInterfaceEmit And (SpanUsesPrivateType(ResVals[I]) Or SpanUsesPrivateType(ResErrs[I])) Then Continue;
      If (I <= High(ResUsed)) And ResUsed[I] Then
        Begin
          AppendItem(2, I, '__RES_' + UpperCase(ResTags[I]));
          AddDepToList(ItemDeps[Count - 1], ResVals[I]);
          AddDepToList(ItemDeps[Count - 1], ResErrs[I]);
        End;
    End;

  If Assigned(FDynTags) Then
    For I := 0 To FDynTags.Count - 1 Do
      Begin
        AppendItem(3, I, '__DYN_' + UpperCase(FDynTags[I]));
        AddDepToList(ItemDeps[Count - 1], FDynElems[I]);
      End;

  If Assigned(FFnTags) Then
    For I := 0 To FFnTags.Count - 1 Do
      Begin
        AppendItem(4, I, '__FN_' + UpperCase(FFnTags[I]));
        FnParams2 := TStringList.Create;
        Try
          If SplitFnType(FFnSigs[I], FnParams2, FnRet2) Then
            Begin
              For J := 0 To FnParams2.Count - 1 Do
                AddDepToList(ItemDeps[Count - 1], FnParams2[J]);
              If (FnRet2 <> '') And (Not SameText(FnRet2, 'Void')) Then
                AddDepToList(ItemDeps[Count - 1], FnRet2);
            End;
        Finally
          FnParams2.Free;
      End;
End;

If Assigned(FCFnTags) Then
  For I := 0 To FCFnTags.Count - 1 Do
    Begin
      If FEmittedCFnTags.IndexOf(FCFnTags[I]) >= 0 Then Continue;
      If FInUnitInterfaceEmit And CFnUsesPrivateType(FCFnSigs[I]) Then Continue;
      AppendItem(7, I, '__CFN_' + UpperCase(FCFnTags[I]));
      FnParams2 := TStringList.Create;
      Try
        If SplitCFnType(FCFnSigs[I], FnParams2, FnRet2) Then
          Begin
            For J := 0 To FnParams2.Count - 1 Do
              AddDepToList(ItemDeps[Count - 1], FnParams2[J]);
            If (FnRet2 <> '') And (Not SameText(FnRet2, 'Void')) Then
              AddDepToList(ItemDeps[Count - 1], FnRet2);
          End;
      Finally
        FnParams2.Free;
      End;
    End;

If Assigned(FTaskTags) Then
  For I := 0 To FTaskTags.Count - 1 Do
    Begin
      AppendItem(5, I, '__TASK_' + UpperCase(FTaskTags[I]));
      If (FTaskInners[I] <> '') And (Not SameText(FTaskInners[I], 'Void')) Then
        AddDepToList(ItemDeps[Count - 1], FTaskInners[I]);
    End;

If Assigned(FChanTags) Then
  For I := 0 To FChanTags.Count - 1 Do
    Begin
      AppendItem(6, I, '__CHAN_' + UpperCase(FChanTags[I]));
      AddDepToList(ItemDeps[Count - 1], FChanElems[I]);
    End;

If Assigned(FSpanTags) Then
  For I := 0 To FSpanTags.Count - 1 Do
    Begin
      If FEmittedSpanTags.IndexOf(FSpanTags[I]) >= 0 Then Continue;
      If FInUnitInterfaceEmit And SpanUsesPrivateType(FSpanElems[I]) Then Continue;
      AppendItem(8, I, '__SPAN_' + UpperCase(FSpanTags[I]));
      AddDepToList(ItemDeps[Count - 1], FSpanElems[I]);
    End;

Try
  Rem := Count;
  While Rem > 0 Do
    Begin
      ReadyIdx := -1;
      For I := 0 To Count - 1 Do
        If (Not ItemEmitted[I]) And AllDepsEmitted(I) Then
          Begin
            ReadyIdx := I;
            Break;
          End;
      If ReadyIdx = -1 Then
        For I := 0 To Count - 1 Do
          If Not ItemEmitted[I] Then
            Begin
              ReadyIdx := I;
              Break;
            End;
      If ReadyIdx = -1 Then Break;
      ItemEmitted[ReadyIdx] := True;
      Dec(Rem);

      If ItemKind[ReadyIdx] = 0 Then
        Begin
          Node := TASTNode(FModule.Types[ItemIdx[ReadyIdx]]);
          If Node is TASTRecordDecl Then EmitRecordType(TASTRecordDecl(Node))
          Else If Node is TASTEnumDecl Then EmitEnumDecl(TASTEnumDecl(Node))
          Else If Node is TASTArrayDecl Then EmitArrayDecl(TASTArrayDecl(Node))
          Else If Node is TASTSetDecl Then EmitSetDecl(TASTSetDecl(Node))
          Else If Node is TASTSubrangeDecl Then EmitSubrangeDecl(

                                                                TASTSubrangeDecl
                                                                 (Node))
          Else If Node is TASTTypeAliasDecl Then EmitTypeAliasDecl(

                                                               TASTTypeAliasDecl
                                                                   (Node));
        End
      Else If ItemKind[ReadyIdx] = 1 Then
             Begin
               FIdx := ItemIdx[ReadyIdx];
               If FSeparateUnit And (FImportedOptOwners.Values[OptTags[FIdx]] <> '') Then
                 Begin
                   Emit(Format('TDelSafeOpt_%s = %s.TDelSafeOpt_%s;', [
                        OptTags[FIdx], FImportedOptOwners.Values[OptTags[FIdx]], OptTags[FIdx]]));
                   Emit('');
                 End
               Else
                 EmitTypedOptionDecl(OptTags[FIdx], OptInners[FIdx]);
               If FEmittedOptTags.IndexOf(OptTags[FIdx]) < 0 Then
                 FEmittedOptTags.Add(OptTags[FIdx]);
             End
      Else If ItemKind[ReadyIdx] = 2 Then
             Begin
               FIdx := ItemIdx[ReadyIdx];
               If FSeparateUnit And (FImportedResOwners.Values[ResTags[FIdx]] <> '') Then
                 Begin
                   Emit(Format('TDelSafeRes_%s = %s.TDelSafeRes_%s;', [
                        ResTags[FIdx], FImportedResOwners.Values[ResTags[FIdx]], ResTags[FIdx]]));
                   Emit('');
                 End
               Else
                 EmitTypedResultDecl(ResTags[FIdx], ResVals[FIdx], ResErrs[FIdx]);
               If FEmittedResTags.IndexOf(ResTags[FIdx]) < 0 Then
                 FEmittedResTags.Add(ResTags[FIdx]);
             End
      Else If ItemKind[ReadyIdx] = 3 Then
             Begin
               Emit(Format('TDelSafeDyn_%s = array of %s;', [FDynTags[ItemIdx[
                    ReadyIdx]], EmitTypeRef(FDynElems[ItemIdx[ReadyIdx]])]));
               Emit('');
             End
      Else If ItemKind[ReadyIdx] = 4 Then
             Begin
               FIdx := ItemIdx[ReadyIdx];
               FnParams2 := TStringList.Create;
               Try
                 If SplitFnType(FFnSigs[FIdx], FnParams2, FnRet2) Then
                   Begin
                     FnPSig := 'AEnv: Pointer';
                     For J := 0 To FnParams2.Count - 1 Do
                       FnPSig := FnPSig + Format('; const _p%d: %s', [J,
                                 EmitTypeRef(FnParams2[J])]);
                     If (FnRet2 = '') Or SameText(FnRet2, 'Void') Then
                       Emit(Format('TDelSafeFn_%s_Call = procedure(%s);', [
                            FFnTags[FIdx], FnPSig]))
                     Else
                       Emit(Format('TDelSafeFn_%s_Call = function(%s): %s;', [
                            FFnTags[FIdx], FnPSig, EmitTypeRef(FnRet2)]));
                     Emit(Format('TDelSafeFn_%s = record', [FFnTags[FIdx]]));
                     IncIndent;
                     Emit(Format('fn_ptr: TDelSafeFn_%s_Call;', [FFnTags[FIdx]]))
                     ;
                     Emit('env: Pointer;');
                     DecIndent;
                     Emit('end;');
                     Emit('');
                   End;
               Finally
                 FnParams2.Free;
             End;
    End
    Else If ItemKind[ReadyIdx] = 7 Then
           Begin
             FIdx := ItemIdx[ReadyIdx];
             If FSeparateUnit And (FImportedCFnOwners.Values[FCFnTags[FIdx]] <> '') Then
               Begin
                 Emit(Format('TDelSafeCFn_%s = %s.TDelSafeCFn_%s;', [
                      FCFnTags[FIdx], FImportedCFnOwners.Values[FCFnTags[FIdx]], FCFnTags[FIdx]]));
                 Emit('');
                 If FEmittedCFnTags.IndexOf(FCFnTags[FIdx]) < 0 Then
                   FEmittedCFnTags.Add(FCFnTags[FIdx]);
               End
             Else
               Begin
                 FnParams2 := TStringList.Create;
                 Try
                   If SplitCFnType(FCFnSigs[FIdx], FnParams2, FnRet2) Then
                     Begin
                       FnPSig := '';
                       For J := 0 To FnParams2.Count - 1 Do
                         Begin
                           If J > 0 Then FnPSig := FnPSig + '; ';
                           FnPSig := FnPSig + Format('const _p%d: %s', [J,
                                     EmitTypeRef(FnParams2[J])]);
                         End;
                       If (FnRet2 = '') Or SameText(FnRet2, 'Void') Then
                         Begin
                           If FnPSig <> '' Then
                             Emit(Format('TDelSafeCFn_%s = procedure(%s); cdecl;', [
                                  FCFnTags[FIdx], FnPSig]))
                           Else
                             Emit(Format('TDelSafeCFn_%s = procedure; cdecl;', [
                                  FCFnTags[FIdx]]));
                         End
                       Else
                         Begin
                           If FnPSig <> '' Then
                             Emit(Format('TDelSafeCFn_%s = function(%s): %s; cdecl;', [
                                  FCFnTags[FIdx], FnPSig, EmitTypeRef(FnRet2)]))
                           Else
                             Emit(Format('TDelSafeCFn_%s = function: %s; cdecl;', [
                                  FCFnTags[FIdx], EmitTypeRef(FnRet2)]));
                         End;
                       Emit('');
                       If FEmittedCFnTags.IndexOf(FCFnTags[FIdx]) < 0 Then
                         FEmittedCFnTags.Add(FCFnTags[FIdx]);
                     End;
                 Finally
                   FnParams2.Free;
                 End;
               End;
           End
    Else If ItemKind[ReadyIdx] = 8 Then
           Begin
             FIdx := ItemIdx[ReadyIdx];
             If FSeparateUnit And (FImportedSpanOwners.Values[FSpanTags[FIdx]] <> '') Then
               Begin
                 FnRet2 := FImportedSpanOwners.Values[FSpanTags[FIdx]];
                 Emit(Format('PDelSafeSpanElem_%s = %s.PDelSafeSpanElem_%s;', [FSpanTags[FIdx], FnRet2, FSpanTags[FIdx]]));
                 Emit(Format('TDelSafeSpan_%s = %s.TDelSafeSpan_%s;', [FSpanTags[FIdx], FnRet2, FSpanTags[FIdx]]));
                 Emit('');
               End
             Else
               Begin
                 FnRet2 := EmitTypeRef(FSpanElems[FIdx]);
                 Emit(Format('PDelSafeSpanElem_%s = ^%s;', [FSpanTags[FIdx], FnRet2]));
                 Emit(Format('TDelSafeSpan_%s = record', [FSpanTags[FIdx]]));
                 IncIndent;
                 Emit(Format('ptr: PDelSafeSpanElem_%s;', [FSpanTags[FIdx]]));
                 Emit('len: PtrUInt;');
                 DecIndent;
                 Emit('end;');
                 Emit('');
               End;
             If FEmittedSpanTags.IndexOf(FSpanTags[FIdx]) < 0 Then
               FEmittedSpanTags.Add(FSpanTags[FIdx]);
           End
    Else If ItemKind[ReadyIdx] = 5 Then
           Begin
             FIdx := ItemIdx[ReadyIdx];
             FnPSig := FTaskTags[FIdx];
             FnRet2 := FTaskInners[FIdx];
             Emit(Format('PDelSafeTaskState_%s = ^TDelSafeTaskState_%s;', [FnPSig,
                  FnPSig]));
             Emit(Format('TDelSafeTaskState_%s = record', [FnPSig]));
             IncIndent;
             Emit('thread_id: TThreadID;');
             Emit('has_thread: Boolean;');
             Emit('is_completed: Boolean;');
             If (FnRet2 <> '') And (Not SameText(FnRet2, 'Void')) Then
               Emit(Format('value: %s;', [EmitTypeRef(FnRet2)]));
             DecIndent;
             Emit('end;');
             Emit(Format('TDelSafeTask_%s = record', [FnPSig]));
             IncIndent;
             Emit(Format('state: PDelSafeTaskState_%s;', [FnPSig]));
             Emit('is_completed: Boolean;');
             If (FnRet2 <> '') And (Not SameText(FnRet2, 'Void')) Then
               Emit(Format('value: %s;', [EmitTypeRef(FnRet2)]));
             DecIndent;
             Emit('end;');
             Emit('');
           End
    Else If ItemKind[ReadyIdx] = 6 Then
           Begin
             FIdx := ItemIdx[ReadyIdx];
             FnPSig := FChanTags[FIdx];
             FnRet2 := FChanElems[FIdx];
             Emit(Format('PDelSafeChanState_%s = ^TDelSafeChanState_%s;', [FnPSig,
                  FnPSig]));
             Emit(Format('TDelSafeChanState_%s = record', [FnPSig]));
             IncIndent;
             Emit('lock: TRTLCriticalSection;');
             Emit(Format('buf: array of %s;', [EmitTypeRef(FnRet2)]));
             Emit('capacity: Int32;');
             Emit('count: Int32;');
             Emit('head: Int32;');
             Emit('tail: Int32;');
             Emit('is_closed: Boolean;');
             DecIndent;
             Emit('end;');
             Emit(Format('TDelSafeChan_%s = record', [FnPSig]));
             IncIndent;
             Emit(Format('state: PDelSafeChanState_%s;', [FnPSig]));
             DecIndent;
             Emit('end;');
             Emit('');
           End;
End;
Finally
  For I := 0 To Count - 1 Do
    ItemDeps[I].Free;
End;
End;

Procedure TDelSafeEmitterPascal.EmitFnRuntimeHelpers(DeclOnly: Boolean);

Var 
  I, J: Integer;
  Params: TStringList;
  RetT, ParamDecls, CallArgs, Tag: string;
  IsProc: Boolean;
Begin
  Params := TStringList.Create;
  Try
    For I := 0 To FFnTags.Count - 1 Do
      Begin
        Tag := FFnTags[I];
        If Not SplitFnType(FFnSigs[I], Params, RetT) Then Continue;
        IsProc := (RetT = '') Or SameText(RetT, 'Void');

        Emit(Format(

'function DelSafeMakeFn_%s(AFn: TDelSafeFn_%s_Call; AEnv: Pointer): TDelSafeFn_%s;'
             , [Tag, Tag, Tag]));
        If Not DeclOnly Then
          Begin
            Emit('begin');
            IncIndent;
            Emit('Result.fn_ptr := AFn;');
            Emit('Result.env := AEnv;');
            DecIndent;
            Emit('end;');
            Emit('');
          End;

        ParamDecls := Format('const AFn: TDelSafeFn_%s', [Tag]);
        CallArgs := 'AFn.env';
        For J := 0 To Params.Count - 1 Do
          Begin
            ParamDecls := ParamDecls + Format('; const _p%d: %s', [J,
                          EmitTypeRef(Params[J])]);
            CallArgs := CallArgs + Format(', _p%d', [J]);
          End;
        If IsProc Then
          Emit(Format('procedure DelSafeCallFn_%s(%s);', [Tag, ParamDecls]))
        Else
          Emit(Format('function DelSafeCallFn_%s(%s): %s;', [Tag, ParamDecls,
               EmitTypeRef(RetT)]));

        If Not DeclOnly Then
          Begin
            Emit('begin');
            IncIndent;
            If IsProc Then
              Emit(Format('AFn.fn_ptr(%s);', [CallArgs]))
            Else
              Emit(Format('Result := AFn.fn_ptr(%s);', [CallArgs]));
            DecIndent;
            Emit('end;');
            Emit('');
          End;
      End;
  Finally
    Params.Free;
End;
End;

Procedure TDelSafeEmitterPascal.EmitLambdaAndThunkDecls(ForwardOnly: Boolean);

Var 
  I, J: Integer;
  Fn, TempFunc, OldFunc: TASTFunction;
  L: TASTLambdaExpr;
  ParamDecls, CallArgs, Sig, FwdSuffix, Tag, MakeParams: string;
  SkipNames, AutoNames, AutoTypes: TStringList;
  OldProg: TASTProgramBlock;
  OldScopeList, OldBody: TASTNodeList;
  IsProc: Boolean;
Begin
  If ForwardOnly Then FwdSuffix := ' forward;'
  Else FwdSuffix := '';

  // 1. Named function thunks
  For I := 0 To FThunkFuncs.Count - 1 Do
    Begin
      Fn := FindFunction(FThunkFuncs[I]);
      If Not Assigned(Fn) Then Continue;
      ParamDecls := 'AEnv: Pointer';
      CallArgs := '';
      For J := 0 To Fn.Params.Count - 1 Do
        Begin
          If TASTParam(Fn.Params[J]).Ownership = owMutBorrow Then
            ParamDecls := ParamDecls + Format('; var _p%d: %s', [J, EmitTypeRef(
                          TASTParam(Fn.Params[J]).TypeName)])
          Else
            ParamDecls := ParamDecls + Format('; const _p%d: %s', [J,
                          EmitTypeRef(TASTParam(Fn.Params[J]).TypeName)]);
          If J > 0 Then CallArgs := CallArgs + ', ';
          CallArgs := CallArgs + Format('_p%d', [J]);
        End;
      IsProc := Fn.IsProcedure Or (Fn.ReturnType = '') Or SameText(Fn.ReturnType
                , 'Void');
      If IsProc Then
        Sig := Format('procedure __delsafe_thunk_%s(%s);%s', [Fn.Name, ParamDecls
               , FwdSuffix])
      Else
        Sig := Format('function __delsafe_thunk_%s(%s): %s;%s', [Fn.Name,
               ParamDecls, EmitTypeRef(Fn.ReturnType), FwdSuffix]);
      Emit(Sig);
      If Not ForwardOnly Then
        Begin
          Emit('begin');
          IncIndent;
          Emit('if AEnv <> nil then ;');
          If IsProc Then
            Emit(Format('%s(%s);', [Fn.Name, CallArgs]))
          Else
            Emit(Format('Result := %s(%s);', [Fn.Name, CallArgs]));
          DecIndent;
          Emit('end;');
          Emit('');
        End;
    End;

  // 2. Lifted lambdas and env constructors
  For I := 0 To FLambdas.Count - 1 Do
    Begin
      L := TASTLambdaExpr(FLambdas[I]);
      Tag := FnTypeTag(L.ResolvedFnType);
      ParamDecls := 'AEnv: Pointer';
      For J := 0 To L.Params.Count - 1 Do
        Begin
          If TASTParam(L.Params[J]).Ownership = owMutBorrow Then
            ParamDecls := ParamDecls + Format('; var %s: %s', [TASTParam(L.
                          Params[J]).Name, EmitTypeRef(TASTParam(L.Params[J]).
                          TypeName)])
          Else
            ParamDecls := ParamDecls + Format('; const %s: %s', [TASTParam(L.
                          Params[J]).Name, EmitTypeRef(TASTParam(L.Params[J]).
                          TypeName)]);
        End;
      IsProc := (L.ReturnType = '') Or SameText(L.ReturnType, 'Void');
      If IsProc Then
        Sig := Format('procedure __delsafe_lambda_%d(%s);%s', [L.LambdaId,
               ParamDecls, FwdSuffix])
      Else
        Sig := Format('function __delsafe_lambda_%d(%s): %s;%s', [L.LambdaId,
               ParamDecls, EmitTypeRef(L.ReturnType), FwdSuffix]);
      Emit(Sig);

      If Not ForwardOnly Then
        Begin
          OldFunc := FCurrentFunc;
          OldProg := FProgramBlock;
          OldScopeList := FCurrentScopeList;
          TempFunc := TASTFunction.Create(L.Line, L.Col, '__delsafe_lambda_' +
                      IntToStr(L.LambdaId), L.ReturnType);
          TempFunc.IsProcedure := IsProc;
          OldBody := TempFunc.Body;
          If Assigned(L.BodyStmts) Then
            TempFunc.Body := L.BodyStmts;
          For J := 0 To L.Params.Count - 1 Do
            TempFunc.Params.Add(CloneASTNode(TASTParam(L.Params[J])));
          For J := 0 To L.CaptureNames.Count - 1 Do
            TempFunc.LocalVars.Add(TASTVarDecl.Create(L.Line, L.Col, L.
                                   CaptureNames[J], L.CaptureTypes[J], Nil, True
            ));

          FCurrentFunc := TempFunc;
          FProgramBlock := Nil;
          SkipNames := TStringList.Create;
          AutoNames := TStringList.Create;
          AutoTypes := TStringList.Create;
          Try
            For J := 0 To TempFunc.Params.Count - 1 Do
              SkipNames.Add(TASTParam(TempFunc.Params[J]).Name);
            For J := 0 To TempFunc.LocalVars.Count - 1 Do
              SkipNames.Add(TASTVarDecl(TempFunc.LocalVars[J]).Name);
            If Assigned(L.BodyExpr) Then
              CollectAutoVarsFromExpr(L.BodyExpr, AutoNames, AutoTypes,
                                      SkipNames)
            Else
              CollectAutoVarsFromStmts(L.BodyStmts, AutoNames, AutoTypes,
                                       SkipNames);

            If (TempFunc.LocalVars.Count > 0) Or (AutoNames.Count > 0) Then
              Begin
                Emit('var');
                IncIndent;
                For J := 0 To TempFunc.LocalVars.Count - 1 Do
                  Emit(Format('%s: %s;', [EscapePasIdent(TASTVarDecl(TempFunc.LocalVars[J]).
                  Name), EmitTypeRef(TASTVarDecl(TempFunc.LocalVars[J]).TypeName)
                  ]));
                For J := 0 To AutoNames.Count - 1 Do
                  Emit(Format('%s: %s;', [EscapePasIdent(AutoNames[J]), AutoTypes[J]]));
                DecIndent;
              End;

            Emit('begin');
            IncIndent;
            If L.CaptureNames.Count = 0 Then
              Emit('if AEnv <> nil then ;')
            Else
              For J := 0 To L.CaptureNames.Count - 1 Do
                Emit(Format('%s := PDelSafeEnv_lambda_%d(AEnv)^.%s;', [L.
                     CaptureNames[J], L.LambdaId, L.CaptureNames[J]]));

            If Assigned(L.BodyExpr) Then
              Begin
                If IsProc Then
                  Emit(EmitExpr(L.BodyExpr) + ';')
                Else
                  Emit('Result := ' + EmitExpr(L.BodyExpr) + ';');
              End
            Else
              Begin
                FActiveDefers.Clear;
                FLoopDeferBase := 0;
                FRaiiNames.Clear;
                FRaiiTypes.Clear;
                FLoopRaiiBase := 0;
                FCurrentScopeList := L.BodyStmts;
                EmitStmtList(L.BodyStmts);
                If FRaiiNames.Count > 0 Then
                  EmitActiveRaii(0);
                FActiveDefers.Clear;
                FRaiiNames.Clear;
                FRaiiTypes.Clear;
              End;
            DecIndent;
            Emit('end;');
            Emit('');
          Finally
            SkipNames.Free;
            AutoNames.Free;
            AutoTypes.Free;
            FCurrentFunc := OldFunc;
            FProgramBlock := OldProg;
            FCurrentScopeList := OldScopeList;
            TempFunc.Body := OldBody;
            TempFunc.Free;
        End;
    End;

  If L.CaptureNames.Count > 0 Then
    Begin
      MakeParams := '';
      For J := 0 To L.CaptureNames.Count - 1 Do
        Begin
          If J > 0 Then MakeParams := MakeParams + '; ';
          MakeParams := MakeParams + Format('const A_%s: %s', [L.CaptureNames[J]
                        , EmitTypeRef(L.CaptureTypes[J])]);
        End;
      Emit(Format('function __delsafe_make_lambda_%d(%s): TDelSafeFn_%s;%s', [L.
           LambdaId, MakeParams, Tag, FwdSuffix]));
      If Not ForwardOnly Then
        Begin
          Emit('var');
          IncIndent;
          Emit(Format('_env: PDelSafeEnv_lambda_%d;', [L.LambdaId]));
          DecIndent;
          Emit('begin');
          IncIndent;
          Emit('New(_env);');
          For J := 0 To L.CaptureNames.Count - 1 Do
            Emit(Format('_env^.%s := A_%s;', [L.CaptureNames[J], L.CaptureNames[
                 J]]));
          Emit(Format('Result := DelSafeMakeFn_%s(@__delsafe_lambda_%d, _env);', [
               Tag, L.LambdaId]));
          DecIndent;
          Emit('end;');
          Emit('');
        End;
    End;
End;
End;

Procedure TDelSafeEmitterPascal.EmitChanRuntimeHelpers(OptTags, OptInners:
                                                      TStrings; DeclOnly:
                                                      Boolean);

Var 
  I: Integer;
  Tag, InnerT, PasT, OptRet, OptTag, Dummy: string;
  IsVoid, TypedOpt: Boolean;
Begin
  // Task await helpers
  For I := 0 To FTaskTags.Count - 1 Do
    Begin
      Tag := FTaskTags[I];
      InnerT := FTaskInners[I];
      IsVoid := (InnerT = '') Or SameText(InnerT, 'Void');
      If IsVoid Then
        Begin
          Emit(Format('procedure DelSafeAwaitTask_%s(const T: TDelSafeTask_%s);',
               [Tag, Tag]));
          If Not DeclOnly Then
            Begin
              Emit('begin');
              IncIndent;
              Emit('if T.state <> nil then');
              Emit('begin');
              IncIndent;
              Emit('if T.state^.has_thread then');
              Emit('begin');
              IncIndent;
              Emit('WaitForThreadTerminate(T.state^.thread_id, 0);');
              Emit('CloseThread(T.state^.thread_id);');
              DecIndent;
              Emit('end;');
              Emit('Dispose(T.state);');
              DecIndent;
              Emit('end;');
              DecIndent;
              Emit('end;');
              Emit('');
            End;
        End
      Else
        Begin
          PasT := EmitTypeRef(InnerT);
          Emit(Format(
               'function DelSafeAwaitTask_%s(const T: TDelSafeTask_%s): %s;', [Tag
               , Tag, PasT]));
          If Not DeclOnly Then
            Begin
              Emit('begin');
              IncIndent;
              Emit('if T.state <> nil then');
              Emit('begin');
              IncIndent;
              Emit('if T.state^.has_thread then');
              Emit('begin');
              IncIndent;
              Emit('WaitForThreadTerminate(T.state^.thread_id, 0);');
              Emit('CloseThread(T.state^.thread_id);');
              DecIndent;
              Emit('end;');
              Emit('Result := T.state^.value;');
              Emit('Dispose(T.state);');
              DecIndent;
              Emit('end');
              Emit('else');
              Emit('  Result := T.value;');
              DecIndent;
              Emit('end;');
              Emit('');
            End;
        End;
    End;

  // Channel helpers
  For I := 0 To FChanTags.Count - 1 Do
    Begin
      Tag := FChanTags[I];
      InnerT := FChanElems[I];
      PasT := EmitTypeRef(InnerT);
      TypedOpt := IsTypedValueOption('Option<' + InnerT + '>', Dummy);
      If TypedOpt Then
        Begin
          OptTag := MangleTypeTag(InnerT);
          OptRet := 'TDelSafeOpt_' + OptTag;
        End
      Else
        Begin
          OptTag := '';
          OptRet := 'TDelSafeOption';
        End;

      Emit(Format('function DelSafeChanNew_%s(ACap: Int32): TDelSafeChan_%s;', [
           Tag, Tag]));
      If Not DeclOnly Then
        Begin
          Emit('var _st: PDelSafeChanState_' + Tag + '; _cap: Int32;');
          Emit('begin');
          IncIndent;
          Emit('_cap := ACap;');
          Emit('if _cap < 1 then _cap := 1;');
          Emit('New(_st);');
          Emit(Format('_st^ := Default(TDelSafeChanState_%s);', [Tag]));
          Emit('InitCriticalSection(_st^.lock);');
          Emit('SetLength(_st^.buf, _cap);');
          Emit('_st^.capacity := _cap;');
          Emit('Result.state := _st;');
          DecIndent;
          Emit('end;');
          Emit('');
        End;

      Emit(Format(

    'function DelSafeChanSend_%s(const C: TDelSafeChan_%s; const V: %s): Boolean;'
           , [Tag, Tag, PasT]));
      If Not DeclOnly Then
        Begin
          Emit('begin');
          IncIndent;
          Emit('if C.state = nil then Exit(False);');
          Emit('EnterCriticalSection(C.state^.lock);');
          Emit(

   'while (not C.state^.is_closed) and (C.state^.count >= C.state^.capacity) do'
          );
          Emit('begin');
          IncIndent;
          Emit('LeaveCriticalSection(C.state^.lock);');
          Emit('ThreadSwitch;');
          Emit('EnterCriticalSection(C.state^.lock);');
          DecIndent;
          Emit('end;');
          Emit('if C.state^.is_closed then');
          Emit('begin');
          IncIndent;
          Emit('LeaveCriticalSection(C.state^.lock);');
          Emit('Exit(False);');
          DecIndent;
          Emit('end;');
          Emit('C.state^.buf[C.state^.tail] := V;');
          Emit('C.state^.tail := (C.state^.tail + 1) mod C.state^.capacity;');
          Emit('Inc(C.state^.count);');
          Emit('LeaveCriticalSection(C.state^.lock);');
          Emit('Result := True;');
          DecIndent;
          Emit('end;');
          Emit('');
        End;

      Emit(Format(

 'function DelSafeChanTrySend_%s(const C: TDelSafeChan_%s; const V: %s): Boolean;'
           , [Tag, Tag, PasT]));
      If Not DeclOnly Then
        Begin
          Emit('begin');
          IncIndent;
          Emit('if C.state = nil then Exit(False);');
          Emit('EnterCriticalSection(C.state^.lock);');
          Emit(

           'if C.state^.is_closed or (C.state^.count >= C.state^.capacity) then'
          );
          Emit('begin');
          IncIndent;
          Emit('LeaveCriticalSection(C.state^.lock);');
          Emit('Exit(False);');
          DecIndent;
          Emit('end;');
          Emit('C.state^.buf[C.state^.tail] := V;');
          Emit('C.state^.tail := (C.state^.tail + 1) mod C.state^.capacity;');
          Emit('Inc(C.state^.count);');
          Emit('LeaveCriticalSection(C.state^.lock);');
          Emit('Result := True;');
          DecIndent;
          Emit('end;');
          Emit('');
        End;

      Emit(Format('function DelSafeChanRecv_%s(const C: TDelSafeChan_%s): %s;', [
           Tag, Tag, OptRet]));
      If Not DeclOnly Then
        Begin
          Emit('var _item: ' + PasT + ';');
          Emit('begin');
          IncIndent;
          Emit('if C.state = nil then');
          If TypedOpt Then Emit(Format('  Exit(DelSafeNone_%s());', [OptTag]))
          Else Emit('  Exit(DelSafeNone());');
          Emit('EnterCriticalSection(C.state^.lock);');
          Emit('while (C.state^.count = 0) and (not C.state^.is_closed) do');
          Emit('begin');
          IncIndent;
          Emit('LeaveCriticalSection(C.state^.lock);');
          Emit('ThreadSwitch;');
          Emit('EnterCriticalSection(C.state^.lock);');
          DecIndent;
          Emit('end;');
          Emit('if C.state^.count = 0 then');
          Emit('begin');
          IncIndent;
          Emit('LeaveCriticalSection(C.state^.lock);');
          If TypedOpt Then Emit(Format('Exit(DelSafeNone_%s());', [OptTag]))
          Else Emit('Exit(DelSafeNone());');
          DecIndent;
          Emit('end;');
          Emit('_item := C.state^.buf[C.state^.head];');
          Emit(Format('C.state^.buf[C.state^.head] := Default(%s);', [PasT]));
          Emit('C.state^.head := (C.state^.head + 1) mod C.state^.capacity;');
          Emit('Dec(C.state^.count);');
          Emit('LeaveCriticalSection(C.state^.lock);');
          If TypedOpt Then Emit(Format('Result := DelSafeSome_%s(_item);', [
                                OptTag]))
          Else Emit('Result := DelSafeSome(_item);');
          DecIndent;
          Emit('end;');
          Emit('');
        End;

      Emit(Format('function DelSafeChanTryRecv_%s(const C: TDelSafeChan_%s): %s;',
           [Tag, Tag, OptRet]));
      If Not DeclOnly Then
        Begin
          Emit('var _item: ' + PasT + ';');
          Emit('begin');
          IncIndent;
          Emit('if C.state = nil then');
          If TypedOpt Then Emit(Format('  Exit(DelSafeNone_%s());', [OptTag]))
          Else Emit('  Exit(DelSafeNone());');
          Emit('EnterCriticalSection(C.state^.lock);');
          Emit('if C.state^.count = 0 then');
          Emit('begin');
          IncIndent;
          Emit('LeaveCriticalSection(C.state^.lock);');
          If TypedOpt Then Emit(Format('Exit(DelSafeNone_%s());', [OptTag]))
          Else Emit('Exit(DelSafeNone());');
          DecIndent;
          Emit('end;');
          Emit('_item := C.state^.buf[C.state^.head];');
          Emit(Format('C.state^.buf[C.state^.head] := Default(%s);', [PasT]));
          Emit('C.state^.head := (C.state^.head + 1) mod C.state^.capacity;');
          Emit('Dec(C.state^.count);');
          Emit('LeaveCriticalSection(C.state^.lock);');
          If TypedOpt Then Emit(Format('Result := DelSafeSome_%s(_item);', [
                                OptTag]))
          Else Emit('Result := DelSafeSome(_item);');
          DecIndent;
          Emit('end;');
          Emit('');
        End;

      Emit(Format('procedure DelSafeChanClose_%s(const C: TDelSafeChan_%s);', [Tag
           , Tag]));
      If Not DeclOnly Then
        Begin
          Emit('begin');
          IncIndent;
          Emit('if C.state = nil then Exit;');
          Emit('EnterCriticalSection(C.state^.lock);');
          Emit('C.state^.is_closed := True;');
          Emit('LeaveCriticalSection(C.state^.lock);');
          DecIndent;
          Emit('end;');
          Emit('');
        End;

      Emit(Format('function DelSafeChanLen_%s(const C: TDelSafeChan_%s): Int32;',
           [Tag, Tag]));
      If Not DeclOnly Then
        Begin
          Emit('begin');
          IncIndent;
          Emit('if C.state = nil then Exit(0);');
          Emit('EnterCriticalSection(C.state^.lock);');
          Emit('Result := C.state^.count;');
          Emit('LeaveCriticalSection(C.state^.lock);');
          DecIndent;
          Emit('end;');
          Emit('');
        End;

      Emit(Format(
           'function DelSafeChanIsEmpty_%s(const C: TDelSafeChan_%s): Boolean;', [
           Tag, Tag]));
      If Not DeclOnly Then
        Begin
          Emit('begin');
          IncIndent;
          Emit('if C.state = nil then Exit(True);');
          Emit('EnterCriticalSection(C.state^.lock);');
          Emit('Result := (C.state^.count = 0);');
          Emit('LeaveCriticalSection(C.state^.lock);');
          DecIndent;
          Emit('end;');
          Emit('');
        End;

      Emit(Format(
           'function DelSafeChanIsFull_%s(const C: TDelSafeChan_%s): Boolean;', [
           Tag, Tag]));
      If Not DeclOnly Then
        Begin
          Emit('begin');
          IncIndent;
          Emit('if C.state = nil then Exit(False);');
          Emit('EnterCriticalSection(C.state^.lock);');
          Emit('Result := (C.state^.count >= C.state^.capacity);');
          Emit('LeaveCriticalSection(C.state^.lock);');
          DecIndent;
          Emit('end;');
          Emit('');
        End;

      Emit(Format(
           'function DelSafeChanIsClosed_%s(const C: TDelSafeChan_%s): Boolean;',
           [Tag, Tag]));
      If Not DeclOnly Then
        Begin
          Emit('begin');
          IncIndent;
          Emit('if C.state = nil then Exit(True);');
          Emit('EnterCriticalSection(C.state^.lock);');
          Emit('Result := C.state^.is_closed;');
          Emit('LeaveCriticalSection(C.state^.lock);');
          DecIndent;
          Emit('end;');
          Emit('');
        End;

      Emit(Format('procedure DelSafeChanDestroy_%s(const C: TDelSafeChan_%s);', [
           Tag, Tag]));
      If Not DeclOnly Then
        Begin
          Emit('begin');
          IncIndent;
          Emit('if C.state = nil then Exit;');
          Emit('DoneCriticalSection(C.state^.lock);');
          Emit('SetLength(C.state^.buf, 0);');
          Emit('Dispose(C.state);');
          DecIndent;
          Emit('end;');
          Emit('');
        End;
    End;
End;

Procedure TDelSafeEmitterPascal.EmitSpawnDecls(ForwardOnly: Boolean);

Var 
  I, J: Integer;
  S: TASTSpawnExpr;
  TempFunc, OldFunc: TASTFunction;
  OldProg: TASTProgramBlock;
  OldScopeList: TASTNodeList;
  NewV: TASTVarDecl;
  SkipNames, AutoNames, AutoTypes: TStringList;
  TaskTag, InnerT, FwdSuffix, CapParams, CallType, CallExprStr, AwaitTag: string
  ;
  IsVoid: Boolean;
Begin
  If ForwardOnly Then FwdSuffix := ' forward;'
  Else FwdSuffix := '';
  For I := 0 To FSpawns.Count - 1 Do
    Begin
      S := TASTSpawnExpr(FSpawns[I]);
      InnerT := S.InnerReturnType;
      If InnerT = '' Then InnerT := 'Void';
      TaskTag := RegisterTaskType('Task<' + InnerT + '>');
      IsVoid := SameText(InnerT, 'Void');

      Emit(Format('function __delsafe_spawn_worker_%d(_raw: Pointer): PtrInt;%s',
           [S.SpawnId, FwdSuffix]));
      If Not ForwardOnly Then
        Begin
          OldFunc := FCurrentFunc;
          OldProg := FProgramBlock;
          OldScopeList := FCurrentScopeList;
          TempFunc := TASTFunction.Create(S.Line, S.Col, Format(
                      '__delsafe_spawn_worker_%d', [S.SpawnId]), 'Void');
          Try
            For J := 0 To S.CaptureNames.Count - 1 Do
              Begin
                NewV := TASTVarDecl.Create(S.Line, S.Col, S.CaptureNames[J], S.
                        CaptureTypes[J]);
                TempFunc.LocalVars.Add(NewV);
              End;
            FCurrentFunc := TempFunc;
            FProgramBlock := Nil;
            FCurrentScopeList := Nil;
            FSpawnRefNames.Clear;
            FSpawnRefTargets.Clear;

            Emit('var');
            IncIndent;
            Emit(Format('_e: PDelSafeSpawnEnv_%d;', [S.SpawnId]));
            For J := 0 To S.CaptureNames.Count - 1 Do
              If (J >= S.CaptureByRef.Count) Or (S.CaptureByRef[J] <> '1') Then
                Emit(Format('%s: %s;', [EscapePasIdent(S.CaptureNames[J]), EmitTypeRef(S.
                     CaptureTypes[J])]));

            SkipNames := TStringList.Create;
            AutoNames := TStringList.Create;
            AutoTypes := TStringList.Create;
            Try
              For J := 0 To S.CaptureNames.Count - 1 Do
                SkipNames.Add(S.CaptureNames[J]);
              CollectAutoVarsFromExpr(S.CallExpr, AutoNames, AutoTypes,
                                      SkipNames);
              For J := 0 To AutoNames.Count - 1 Do
                Emit(Format('%s: %s;', [AutoNames[J], AutoTypes[J]]));
            Finally
              SkipNames.Free;
              AutoNames.Free;
              AutoTypes.Free;
        End;
      DecIndent;

      Emit('begin');
      IncIndent;
      Emit(Format('_e := PDelSafeSpawnEnv_%d(_raw);', [S.SpawnId]));
      For J := 0 To S.CaptureNames.Count - 1 Do
        Begin
          If (J < S.CaptureByRef.Count) And (S.CaptureByRef[J] = '1') Then
            Begin
              FSpawnRefNames.Add(S.CaptureNames[J]);
              FSpawnRefTargets.Add('_e^.' + EscapePasIdent(S.CaptureNames[J]) + '^');
            End
          Else
            Emit(Format('%s := _e^.%s;', [EscapePasIdent(S.CaptureNames[J]), EscapePasIdent(S.CaptureNames[J])])
            );
        End;

      CallType := ResolveAliasType(GetExprTypeName(S.CallExpr));
      CallExprStr := EmitExpr(S.CallExpr);
      If (Copy(CallType, 1, 5) = 'Task<') And (CallType[Length(CallType)] = '>')
        Then
        Begin
          AwaitTag := RegisterTaskType(CallType);
          CallExprStr := Format('DelSafeAwaitTask_%s(%s)', [AwaitTag, CallExprStr
                         ]);
        End;
      If IsVoid Then
        Emit(CallExprStr + ';')
      Else
        Emit(Format('_e^.state^.value := %s;', [CallExprStr]));
      Emit('_e^.state^.is_completed := True;');
      Emit('Dispose(_e);');
      Emit('Result := 0;');
      DecIndent;
      Emit('end;');
      Emit('');
    Finally
      FSpawnRefNames.Clear;
      FSpawnRefTargets.Clear;
      FCurrentFunc := OldFunc;
      FProgramBlock := OldProg;
      FCurrentScopeList := OldScopeList;
      TempFunc.Free;
End;
End;

CapParams := '';
For J := 0 To S.CaptureNames.Count - 1 Do
  Begin
    If J > 0 Then CapParams := CapParams + '; ';
    If (J < S.CaptureByRef.Count) And (S.CaptureByRef[J] = '1') Then
      CapParams := CapParams + Format('var A_%s: %s', [S.CaptureNames[J],
                   EmitTypeRef(S.CaptureTypes[J])])
    Else
      CapParams := CapParams + Format('const A_%s: %s', [S.CaptureNames[J],
                   EmitTypeRef(S.CaptureTypes[J])]);
  End;
Emit(Format('function __delsafe_spawn_%d(%s): TDelSafeTask_%s;%s', [S.SpawnId,
     CapParams, TaskTag, FwdSuffix]));
If Not ForwardOnly Then
  Begin
    Emit('var');
    IncIndent;
    Emit(Format('_st: PDelSafeTaskState_%s;', [TaskTag]));
    Emit(Format('_env: PDelSafeSpawnEnv_%d;', [S.SpawnId]));
    DecIndent;
    Emit('begin');
    IncIndent;
    Emit('New(_st);');
    Emit(Format('_st^ := Default(TDelSafeTaskState_%s);', [TaskTag]));
    Emit('_st^.has_thread := True;');
    Emit('_st^.is_completed := False;');
    Emit('New(_env);');
    Emit(Format('_env^ := Default(TDelSafeSpawnEnv_%d);', [S.SpawnId]));
    Emit('_env^.state := _st;');
    For J := 0 To S.CaptureNames.Count - 1 Do
      Begin
        If (J < S.CaptureByRef.Count) And (S.CaptureByRef[J] = '1') Then
          Emit(Format('_env^.%s := @A_%s;', [EscapePasIdent(S.CaptureNames[J]), S.CaptureNames[J
               ]]))
        Else
          Emit(Format('_env^.%s := A_%s;', [EscapePasIdent(S.CaptureNames[J]), S.CaptureNames[J]
               ]));
      End;
    Emit(Format(
         '_st^.thread_id := BeginThread(@__delsafe_spawn_worker_%d, _env);', [S.
         SpawnId]));
    Emit(Format('Result := Default(TDelSafeTask_%s);', [TaskTag]));
    Emit('Result.state := _st;');
    Emit('Result.is_completed := False;');
    DecIndent;
    Emit('end;');
    Emit('');
  End;
End;
End;

Function TDelSafeEmitterPascal.IsWholeIdentInText(Const Haystack, Ident: String): Boolean;
Var
  PosIdx, EndIdx, L: Integer;
  LoHay, LoId: string;
  LeftOk, RightOk: Boolean;
Begin
  Result := False;
  If (Ident = '') Or (Haystack = '') Then Exit;
  LoHay := LowerCase(Haystack);
  LoId := LowerCase(Ident);
  L := Length(LoId);
  PosIdx := 1;
  While PosIdx <= Length(LoHay) - L + 1 Do
    Begin
      If Copy(LoHay, PosIdx, L) = LoId Then
        Begin
          LeftOk := (PosIdx = 1) Or (Not (LoHay[PosIdx - 1] In ['a'..'z', '0'..'9', '_']));
          EndIdx := PosIdx + L;
          RightOk := (EndIdx > Length(LoHay)) Or (Not (LoHay[EndIdx] In ['a'..'z', '0'..'9', '_']));
          If LeftOk And RightOk Then Exit(True);
        End;
      Inc(PosIdx);
    End;
End;

Function TDelSafeEmitterPascal.DeriveHelperMethodName(Const RecName: String; Func: TASTFunction): string;
Var
  Pref2, Pref1: string;
Begin
  If Func.OriginalName <> '' Then
    Exit(Func.OriginalName);
  Result := Func.Name;
  Pref2 := RecName + '__';
  Pref1 := RecName + '_';
  If (Length(Result) > Length(Pref2)) And SameText(Copy(Result, 1, Length(Pref2)), Pref2) Then
    Result := Copy(Result, Length(Pref2) + 1, Length(Result))
  Else If (Length(Result) > Length(Pref1)) And SameText(Copy(Result, 1, Length(Pref1)), Pref1) Then
    Result := Copy(Result, Length(Pref1) + 1, Length(Result));
End;

Function TDelSafeEmitterPascal.BuildHelperMethodSig(Const RecName, AMethodName: String; Func: TASTFunction; IncludeClassPrefix: Boolean): string;
Var
  J: Integer;
  Param: TASTParam;
  ParamListStr, ModStr, PrefixName: string;
Begin
  ParamListStr := '';
  For J := 1 To Func.Params.Count - 1 Do
    Begin
      Param := TASTParam(Func.Params[J]);
      Case Param.Ownership Of
        owMutBorrow: ModStr := 'var ';
        owOut:       ModStr := 'out ';
        owBorrow:    ModStr := 'const ';
        owTake:      ModStr := '';
        Else
          ModStr := 'const ';
      End;
      ParamListStr := ParamListStr + Format('%s%s: %s', [ModStr, EscapePasIdent(Param.Name), EmitTypeRef(Param.TypeName)]);
      If J < Func.Params.Count - 1 Then
        ParamListStr := ParamListStr + '; ';
    End;
  If IncludeClassPrefix Then
    PrefixName := Format('T%sHelper.%s', [RecName, AMethodName])
  Else
    PrefixName := AMethodName;
  If Func.IsProcedure Or (Func.ReturnType = '') Or SameText(Func.ReturnType, 'Void') Then
    Result := Format('procedure %s(%s);', [PrefixName, ParamListStr])
  Else
    Result := Format('function %s(%s): %s;', [PrefixName, ParamListStr, EmitTypeRef(Func.ReturnType)]);
End;

Procedure TDelSafeEmitterPascal.EmitPascalRecordHelpers(AModule: TASTModule; Const PubTypeUsed, FuncUsed: Array Of Boolean; IsInterface: Boolean);
Var
  I, J, K: Integer;
  Rec: TASTRecordDecl;
  Func: TASTFunction;
  UsedMeths: TStringList;
  MethName, ForwardArgs, FwdCall: string;
  HasTypeBlock, FieldClash: Boolean;
Begin
  HasTypeBlock := False;
  UsedMeths := TStringList.Create;
  Try
    For I := 0 To AModule.Types.Count - 1 Do
      Begin
        If Not ((I < Length(PubTypeUsed)) And PubTypeUsed[I] And
                (AModule.Types[I] is TASTRecordDecl) And
                (TASTRecordDecl(AModule.Types[I]).GenericParams.Count = 0) And
                (Not TASTRecordDecl(AModule.Types[I]).IsUnion)) Then
          Continue;
        Rec := TASTRecordDecl(AModule.Types[I]);
        UsedMeths.Clear;
        For J := 0 To AModule.Functions.Count - 1 Do
          Begin
            If Not ((J < Length(FuncUsed)) And FuncUsed[J]) Then Continue;
            Func := TASTFunction(AModule.Functions[J]);
            If (Not Func.IsPublic) Or Func.IsExtern Or
               (Func.GenericParams.Count > 0) Or (Func.GenericParam <> '') Or
               (Func.Params.Count = 0) Then
              Continue;
            If Not SameText(TASTParam(Func.Params[0]).TypeName, Rec.Name) Then
              Continue;
            MethName := DeriveHelperMethodName(Rec.Name, Func);
            If (MethName = '') Or (UsedMeths.IndexOf(LowerCase(MethName)) >= 0) Then
              Continue;
            FieldClash := False;
            For K := 0 To Rec.Fields.Count - 1 Do
              If SameText(TASTRecordField(Rec.Fields[K]).Name, MethName) Then
                Begin FieldClash := True; Break; End;
            If FieldClash Then Continue;

            If IsInterface And (UsedMeths.Count = 0) Then
              Begin
                If Not HasTypeBlock Then
                  Begin
                    Emit('type');
                    IncIndent;
                    HasTypeBlock := True;
                  End;
                Emit(Format('T%sHelper = type helper for T%s', [Rec.Name, Rec.Name]));
                IncIndent;
              End;
            UsedMeths.Add(LowerCase(MethName));
            If IsInterface Then
              Emit(BuildHelperMethodSig(Rec.Name, MethName, Func, False))
            Else
              Begin
                Emit(BuildHelperMethodSig(Rec.Name, MethName, Func, True));
                Emit('begin');
                ForwardArgs := 'Self';
                For K := 1 To Func.Params.Count - 1 Do
                  ForwardArgs := ForwardArgs + ', ' + TASTParam(Func.Params[K]).Name;
                FwdCall := Format('%s.%s(%s)', [AModule.Name, Func.Name, ForwardArgs]);
                If Func.IsProcedure Or (Func.ReturnType = '') Or SameText(Func.ReturnType, 'Void') Then
                  Emit('  ' + FwdCall + ';')
                Else
                  Emit('  Result := ' + FwdCall + ';');
                Emit('end;');
                Emit('');
              End;
          End;
        If IsInterface And (UsedMeths.Count > 0) Then
          Begin
            DecIndent;
            Emit('end;');
          End;
      End;
    If IsInterface And HasTypeBlock Then
      Begin
        DecIndent;
        Emit('');
      End;
  Finally
    UsedMeths.Free;
  End;
End;

Function TDelSafeEmitterPascal.Generate(AModule: TASTModule; AsUnit: Boolean;
                                       AsLibrary: Boolean; SharedRuntime:
                                       Boolean; Freestanding: Boolean;
                                       PascalHelpers: Boolean): string;

Var 
  I, J, ExportCount, CurExp, UsedConstCount, UsedTypeCount, UsedOptCount,
  UsedResCount, UsedPubTypeCount: Integer;
  UsesClause, Sig, ReachText, ProgText, MapText, FnHelperText, ImpName: string;
  Func: TASTFunction;
  Rec: TASTRecordDecl;
  ConstDecl: TASTConstDecl;
  VarDecl: TASTVarDecl;
  EffectiveLibrary, KeepAll, SeparateUnit, Changed, NeedBox, HasCustomMap,
  HasVarsBlock, HasEnvTypes, HasPubConst, HasPrivConst, HasPubType, HasPubCFn,
  HasPrivType, HasPubVar, HasPrivVar, HasLocalPanic, NeedPanicExtern: Boolean;
  MapTags, MapKeys, MapVals, ImpList: TStringList;
  OptTags, OptInners, ResTags, ResVals, ResErrs: TStringList;
  UOptTags, UOptInners, UResTags, UResVals, UResErrs: TStringList;
  ConstUsed, TypeUsed, FuncUsed, OptUsed, ResUsed,
  PubTypeUsed, PrivTypeUsed: array Of Boolean;
  ConstBodies, TypeBodies, TypeNames, FuncBodies, FuncSigs: array Of string;
Begin
  FFreestanding := Freestanding;
  FSharedRuntime := SharedRuntime;
  FModule := AModule;
  FOutput.Clear;
  FSectionsAsmLines.Clear;
  FIndent := 0;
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
  Try
    FDynTags.Clear;
    FDynElems.Clear;
    FFnTags.Clear;
    FFnSigs.Clear;
    FCFnTags.Clear;
    FCFnSigs.Clear;
    FEmittedCFnTags.Clear;
    FSpanTags.Clear;
    FSpanElems.Clear;
    FEmittedSpanTags.Clear;
    FEmittedOptTags.Clear;
    FEmittedResTags.Clear;
    FDirectImports.Clear;
    FImportedSpanOwners.Clear;
    FImportedCFnOwners.Clear;
    FImportedOptOwners.Clear;
    FImportedResOwners.Clear;
    FAlignProbeTags.Clear;
    FAlignProbeTypes.Clear;
    FEmittedAlignProbes.Clear;
    FInUnitInterfaceEmit := False;
    FThunkFuncs.Clear;
    FLambdas.Clear;
    FTaskTags.Clear;
    FTaskInners.Clear;
    FChanTags.Clear;
    FChanElems.Clear;
    FSpawns.Clear;
    FSpawnRefNames.Clear;
    FSpawnRefTargets.Clear;
    FVolatileReadTypes.Clear;
    FVolatileWriteTypes.Clear;
    SeparateUnit := AsUnit And FFreestanding;
    FSeparateUnit := SeparateUnit;
    EffectiveLibrary := AsLibrary;
    If (Not EffectiveLibrary) And (Not Assigned(AModule.ProgramBlock)) Then
      Begin
        For I := 0 To AModule.Functions.Count - 1 Do
          Begin
            If TASTFunction(AModule.Functions[I]).IsExport Then
              Begin
                EffectiveLibrary := True;
                Break;
              End;
          End;
      End;

    KeepAll := ((AsUnit Or AModule.IsUnit) And (Not FFreestanding)) Or
               (EffectiveLibrary And (Not SeparateUnit));

    If FSeparateUnit Then
      CollectImportedSynthOwners(AModule);

    CollectMapsFromModule(AModule, MapTags, MapKeys, MapVals);
    CollectTypedMonadsFromModule(AModule, OptTags, OptInners, ResTags, ResVals,
                                 ResErrs);
    HasEnvTypes := (FSpawns.Count > 0);
    For I := 0 To FLambdas.Count - 1 Do
      If TASTLambdaExpr(FLambdas[I]).CaptureNames.Count > 0 Then
        Begin
          HasEnvTypes := True;
          Break;
        End;

    // 1. Pre-render declarations for reachability analysis (Tree-Shaking)
    SetLength(ConstUsed, AModule.Constants.Count);
    SetLength(ConstBodies, AModule.Constants.Count);
    For I := 0 To AModule.Constants.Count - 1 Do
      Begin
        ConstDecl := TASTConstDecl(AModule.Constants[I]);
        If SeparateUnit And (ConstDecl.SourceModule <> '') Then
          Begin
            ConstBodies[I] := '';
            ConstUsed[I] := False;
            Continue;
          End;
        If FFreestanding And (ConstDecl.ValueExpr is TASTLiteralExpr) And
           (TASTLiteralExpr(ConstDecl.ValueExpr).Kind = lkString) Then
          Begin
            If ConstDecl.DeclaredType <> '' Then
              ConstBodies[I] := Format('%s: %s = %s;', [ConstDecl.Name,
                EmitTypeRef(ConstDecl.DeclaredType),
                EscapePascalString(TASTLiteralExpr(ConstDecl.ValueExpr).Value)])
            Else
              ConstBodies[I] := Format('%s: PChar = %s;', [ConstDecl.Name,
                EscapePascalString(TASTLiteralExpr(ConstDecl.ValueExpr).Value)]);
          End
        Else
          Begin
            FInConstExpr := True;
            Try
              If ConstDecl.DeclaredType <> '' Then
                ConstBodies[I] := Format('%s: %s = %s;', [ConstDecl.Name, EmitTypeRef(
                                  ConstDecl.DeclaredType), EmitExpr(ConstDecl.
                                  ValueExpr)])
              Else If ConstDecl.TypeName = 'UInt64' Then
                ConstBodies[I] := Format('%s = UInt64(%s);', [ConstDecl.Name, EmitExpr(
                                  ConstDecl.ValueExpr)])
              Else
                ConstBodies[I] := Format('%s = %s;', [ConstDecl.Name, EmitExpr(
                                  ConstDecl.ValueExpr)]);
            Finally
              FInConstExpr := False;
            End;
          End;
        ConstUsed[I] := KeepAll Or (ConstDecl.SourceModule = '');
      End;

    SetLength(TypeUsed, AModule.Types.Count);
    SetLength(TypeBodies, AModule.Types.Count);
    SetLength(TypeNames, AModule.Types.Count);
    For I := 0 To AModule.Types.Count - 1 Do
      Begin
        FOutput.Clear;
        FIndent := 0;
        TypeNames[I] := '';
        TypeBodies[I] := '';
        If SeparateUnit And (TASTNode(AModule.Types[I]).SourceModule <> '') Then
          Begin
            TypeUsed[I] := False;
            Continue;
          End;
        If AModule.Types[I] is TASTRecordDecl Then
          Begin
            Rec := TASTRecordDecl(AModule.Types[I]);
            If Rec.GenericParams.Count = 0 Then
              Begin
                TypeNames[I] := Rec.Name;
                EmitRecordType(Rec);
                EmitRecordConstructor(Rec);
              End;
          End
        Else If AModule.Types[I] is TASTEnumDecl Then
               Begin
                 TypeNames[I] := TASTEnumDecl(AModule.Types[I]).Name;
                 EmitEnumDecl(TASTEnumDecl(AModule.Types[I]));
                 EmitPayloadEnumConstructors(TASTEnumDecl(AModule.Types[I]),
                 False);
               End
        Else If AModule.Types[I] is TASTArrayDecl Then
               Begin
                 TypeNames[I] := TASTArrayDecl(AModule.Types[I]).Name;
                 EmitArrayDecl(TASTArrayDecl(AModule.Types[I]));
               End
        Else If AModule.Types[I] is TASTSetDecl Then
               Begin
                 TypeNames[I] := TASTSetDecl(AModule.Types[I]).Name;
                 EmitSetDecl(TASTSetDecl(AModule.Types[I]));
               End
        Else If AModule.Types[I] is TASTSubrangeDecl Then
               Begin
                 TypeNames[I] := TASTSubrangeDecl(AModule.Types[I]).Name;
                 EmitSubrangeDecl(TASTSubrangeDecl(AModule.Types[I]));
               End
        Else If AModule.Types[I] is TASTTypeAliasDecl Then
               Begin
                 TypeNames[I] := TASTTypeAliasDecl(AModule.Types[I]).Name;
                 EmitTypeAliasDecl(TASTTypeAliasDecl(AModule.Types[I]));
               End
        Else If AModule.Types[I] is TASTMapDecl Then
               Begin
                 TypeNames[I] := TASTMapDecl(AModule.Types[I]).Name;
                 EmitMapDecl(TASTMapDecl(AModule.Types[I]));
               End;
        TypeBodies[I] := FOutput.Text;
        TypeUsed[I] := KeepAll Or (TASTNode(AModule.Types[I]).SourceModule = '')
        ;
      End;

    SetLength(FuncUsed, AModule.Functions.Count);
    SetLength(FuncBodies, AModule.Functions.Count);
    SetLength(FuncSigs, AModule.Functions.Count);
    For I := 0 To AModule.Functions.Count - 1 Do
      Begin
        Func := TASTFunction(AModule.Functions[I]);
        If SeparateUnit And (Func.SourceModule <> '') Then
          Begin
            FuncSigs[I] := '';
            FuncBodies[I] := '';
            FuncUsed[I] := False;
            Continue;
          End;
        If (Func.GenericParams.Count > 0) Or (Func.GenericParam <> '') Then
          Begin
            FuncSigs[I] := '';
            FuncBodies[I] := '';
            FuncUsed[I] := False;
            Continue;
          End;
        FOutput.Clear;
        FIndent := 0;
        FuncSigs[I] := BuildFuncSig(Func);
        EmitFunction(Func);
        FuncBodies[I] := FOutput.Text;
        FuncUsed[I] := KeepAll Or (Func.SourceModule = '') Or (Func.IsExport And (Not SeparateUnit));
      End;

    FOutput.Clear;
    FIndent := 0;
    EmitMapRuntimeDecls(MapTags, MapKeys, MapVals, False);
    EmitMapRuntimeHelpers(MapTags, MapKeys, MapVals, False);
    MapText := FOutput.Text;

    FOutput.Clear;
    FIndent := 0;
    If Assigned(AModule.ProgramBlock) Then
      Begin
        If AsUnit Then
          Begin
            For I := 0 To AModule.ProgramBlock.Body.Count - 1 Do
              EmitStmt(TASTStmt(AModule.ProgramBlock.Body[I]));
          End
        Else If Not EffectiveLibrary Then
               EmitProgramBlock(AModule.ProgramBlock);
      End;
    If AsUnit Or (Not Assigned(AModule.ProgramBlock)) Then
      Begin
        For I := 0 To AModule.InitBody.Count - 1 Do
          EmitStmt(TASTStmt(AModule.InitBody[I]));
        For I := 0 To AModule.FiniBody.Count - 1 Do
          EmitStmt(TASTStmt(AModule.FiniBody[I]));
      End;
    For I := 0 To AModule.ModuleVars.Count - 1 Do
      If Assigned(TASTVarDecl(AModule.ModuleVars[I]).InitialExpr) Then
        Emit(EmitExpr(TASTVarDecl(AModule.ModuleVars[I]).InitialExpr) + ';');
    ProgText := FOutput.Text;

    FOutput.Clear;
    FIndent := 0;
    EmitFnRuntimeHelpers(False);
    EmitLambdaAndThunkDecls(False);
    EmitChanRuntimeHelpers(OptTags, OptInners, False);
    EmitSpawnDecls(False);
    FnHelperText := FOutput.Text;

    ReachText := ProgText + #10 + MapText + #10 + FnHelperText;
    For I := 0 To AModule.Constants.Count - 1 Do
      If ConstUsed[I] Then ReachText := ReachText + #10 + ConstBodies[I];
    For I := 0 To AModule.ModuleVars.Count - 1 Do
      If (Not SeparateUnit) Or (TASTVarDecl(AModule.ModuleVars[I]).SourceModule = '') Then
        ReachText := ReachText + #10 + TASTVarDecl(AModule.ModuleVars[I]).Name +
                     ': ' + EmitTypeRef(TASTVarDecl(AModule.ModuleVars[I]).
                     TypeName);
    For I := 0 To AModule.Types.Count - 1 Do
      If (TypeBodies[I] <> '') And TypeUsed[I] Then ReachText := ReachText + #10
                                                                 + TypeBodies[I]
    ;
    For I := 0 To AModule.Functions.Count - 1 Do
      If FuncUsed[I] Then ReachText := ReachText + #10 + FuncSigs[I] + #10 +
                                       FuncBodies[I];

    SetLength(OptUsed, OptTags.Count);
    For I := 0 To OptTags.Count - 1 Do
      OptUsed[I] := KeepAll Or (Pos('TDelSafeOpt_' + OptTags[I], ReachText) > 0)
                    Or
                    (Pos('DelSafeSome_' + OptTags[I], ReachText) > 0) Or (Pos(
                    'DelSafeNone_' + OptTags[I], ReachText) > 0) Or
                    ((OptTags[I] = 'Int32') And (Pos('DelSafeTryStrToInt', ReachText) > 0)) Or
                    ((OptTags[I] = 'Float64') And (Pos('DelSafeTryStrToFloat', ReachText) > 0));

    SetLength(ResUsed, ResTags.Count);
    For I := 0 To ResTags.Count - 1 Do
      ResUsed[I] := KeepAll Or (Pos('TDelSafeRes_' + ResTags[I], ReachText) > 0)
                    Or
                    (Pos('DelSafeOk_' + ResTags[I], ReachText) > 0) Or (Pos(
                    'DelSafeErr_' + ResTags[I], ReachText) > 0);

    If (Not KeepAll) And (Not SeparateUnit) Then
      Begin
        Repeat
          Changed := False;
          For I := 0 To AModule.Functions.Count - 1 Do
            Begin
              Func := TASTFunction(AModule.Functions[I]);
              If (Not FuncUsed[I]) And ((FuncBodies[I] <> '') Or (FuncSigs[I] <>
                 '')) And
                 (Pos(Func.Name, ReachText) > 0) Then
                Begin
                  FuncUsed[I] := True;
                  ReachText := ReachText + #10 + FuncSigs[I] + #10 + FuncBodies[
                               I];
                  Changed := True;
                End;
            End;
          For I := 0 To OptTags.Count - 1 Do
            Begin
              If (Not OptUsed[I]) And ((Pos('TDelSafeOpt_' + OptTags[I],
                 ReachText) > 0) Or
                 (Pos('DelSafeSome_' + OptTags[I], ReachText) > 0) Or (Pos(
                 'DelSafeNone_' + OptTags[I], ReachText) > 0) Or
                 ((OptTags[I] = 'Int32') And (Pos('DelSafeTryStrToInt', ReachText) > 0)) Or
                 ((OptTags[I] = 'Float64') And (Pos('DelSafeTryStrToFloat', ReachText) > 0))) Then
                Begin
                  OptUsed[I] := True;
                  ReachText := ReachText + #10 + EmitTypeRef(OptInners[I]);
                  Changed := True;
                End;
            End;
          For I := 0 To ResTags.Count - 1 Do
            Begin
              If (Not ResUsed[I]) And ((Pos('TDelSafeRes_' + ResTags[I],
                 ReachText) > 0) Or
                 (Pos('DelSafeOk_' + ResTags[I], ReachText) > 0) Or (Pos(
                 'DelSafeErr_' + ResTags[I], ReachText) > 0)) Then
                Begin
                  ResUsed[I] := True;
                  ReachText := ReachText + #10 + EmitTypeRef(ResVals[I]) + ' ' +
                               EmitTypeRef(ResErrs[I]);
                  Changed := True;
                End;
            End;
          For I := 0 To AModule.Types.Count - 1 Do
            Begin
              If (Not TypeUsed[I]) And (TypeNames[I] <> '') And
                 (Pos(TypeNames[I], ReachText) > 0) Then
                Begin
                  TypeUsed[I] := True;
                  ReachText := ReachText + #10 + TypeBodies[I];
                  Changed := True;
                End;
            End;
          For I := 0 To AModule.Constants.Count - 1 Do
            Begin
              ConstDecl := TASTConstDecl(AModule.Constants[I]);
              If (Not ConstUsed[I]) And (Pos(ConstDecl.Name, ReachText) > 0)
                Then
                Begin
                  ConstUsed[I] := True;
                  ReachText := ReachText + #10 + ConstBodies[I];
                  Changed := True;
                End;
            End;
          If Assigned(FDynTags) Then
            For I := 0 To FDynTags.Count - 1 Do
              Begin
                If (Pos('TDelSafeDyn_' + FDynTags[I], ReachText) > 0) And
                   (Pos(EmitTypeRef(FDynElems[I]), ReachText) = 0) Then
                  Begin
                    ReachText := ReachText + #10 + EmitTypeRef(FDynElems[I]);
                    Changed := True;
                  End;
              End;
        Until Not Changed;
        If Assigned(FDynTags) Then
          For I := FDynTags.Count - 1 Downto 0 Do
            If Pos('TDelSafeDyn_' + FDynTags[I], ReachText) = 0 Then
              Begin
                FDynTags.Delete(I);
                FDynElems.Delete(I);
              End;
        If Assigned(FSpanTags) Then
          For I := FSpanTags.Count - 1 Downto 0 Do
            If (Pos('TDelSafeSpan_' + FSpanTags[I], ReachText) = 0) And
               (Pos('DelSafeMakeSpan_' + FSpanTags[I], ReachText) = 0) And
               (Pos('DelSafeSpanAt_' + FSpanTags[I], ReachText) = 0) And
               (Pos('DelSafeSubSpan_' + FSpanTags[I], ReachText) = 0) Then
              Begin
                FSpanTags.Delete(I);
                FSpanElems.Delete(I);
              End;
        If Assigned(FCFnTags) Then
          For I := FCFnTags.Count - 1 Downto 0 Do
            If Pos('TDelSafeCFn_' + FCFnTags[I], ReachText) = 0 Then
              Begin
                FCFnTags.Delete(I);
                FCFnSigs.Delete(I);
              End;
      End;

    UsedOptCount := 0;
    For I := 0 To OptTags.Count - 1 Do
      If OptUsed[I] Then
        Begin
          Inc(UsedOptCount);
          UOptTags.Add(OptTags[I]);
          UOptInners.Add(OptInners[I]);
        End;

    UsedResCount := 0;
    For I := 0 To ResTags.Count - 1 Do
      If ResUsed[I] Then
        Begin
          Inc(UsedResCount);
          UResTags.Add(ResTags[I]);
          UResVals.Add(ResVals[I]);
          UResErrs.Add(ResErrs[I]);
        End;

    UsedConstCount := 0;
    For I := 0 To AModule.Constants.Count - 1 Do
      If ConstUsed[I] Then Inc(UsedConstCount);

    UsedTypeCount := 0;
    For I := 0 To AModule.Types.Count - 1 Do
      If TypeUsed[I] And (TypeNames[I] <> '') Then Inc(UsedTypeCount);

    HasCustomMap := False;
    For I := 0 To MapTags.Count - 1 Do
      If Not (IsBuiltinMapSideType(MapKeys[I]) And IsBuiltinMapSideType(MapVals[
         I])) Then
        Begin
          HasCustomMap := True;
          Break;
        End;

    NeedBox := AsUnit Or (Pos('DelSafeBox', ReachText) > 0);

    FOutput.Clear;
    FIndent := 0;

    If FFreestanding Then
      Begin
        ImpList := TStringList.Create;
        Try
          For I := 0 To AModule.Imports.Count - 1 Do
            Begin
              ImpName := Trim(AModule.Imports[I]);
              If LastDelimiter('./\', ImpName) > 0 Then
                ImpName := Copy(ImpName, LastDelimiter('./\', ImpName) + 1, Length(ImpName));
              If (ImpName <> '') And (ImpList.IndexOf(ImpName) < 0) Then
                ImpList.Add(ImpName);
            End;
          For I := 0 To AModule.PascalImports.Count - 1 Do
            Begin
              ImpName := Trim(AModule.PascalImports[I]);
              If (ImpName <> '') And (ImpList.IndexOf(ImpName) < 0) Then
                ImpList.Add(ImpName);
            End;
          UsesClause := '';
          For I := 0 To ImpList.Count - 1 Do
            Begin
              If I > 0 Then UsesClause := UsesClause + ', ';
              UsesClause := UsesClause + ImpList[I];
            End;
          If UsesClause <> '' Then
            UsesClause := '  ' + UsesClause + ';';
        Finally
          ImpList.Free;
        End;
      End
    Else
      Begin
        If (Not AsUnit) And ((FTaskTags.Count > 0) Or (FChanTags.Count > 0) Or (
           FSpawns.Count > 0) Or (Pos('DelSafeSync', ReachText) > 0)) Then
          UsesClause :=
           '  {$IFNDEF PAS2JS}{$IFDEF UNIX}cthreads, {$ENDIF}{$ENDIF}SysUtils, Math'
        Else
          UsesClause := '  SysUtils, Math';
        If AsUnit And SharedRuntime Then
          UsesClause := UsesClause + ', uDelSafeRuntime';
        If Pos('DelSafeSocket', ReachText) > 0 Then
          UsesClause := UsesClause + '{$IFNDEF PAS2JS}, Sockets{$ENDIF}';
        If Pos('DelSafeExecProcess', ReachText) > 0 Then
          UsesClause := UsesClause + '{$IFNDEF PAS2JS}, Process{$ENDIF}';
        If (Pos('DelSafeGetNanoseconds', ReachText) > 0) Or (Pos('DelSafeSetEnv',
           ReachText) > 0) Or (Pos('DelSafeHasEnv', ReachText) > 0) Or
           (Pos('DelSafeUnsetEnv', ReachText) > 0) Or
           (Pos('DelSafeGetUnixTimestampMs', ReachText) > 0) Or
           (Pos('DelSafeOsRandomBytes', ReachText) > 0) Or
           (Pos('DelSafeSocket', ReachText) > 0) Or
           (Pos('DelSafeSignal', ReachText) > 0) Then
          UsesClause := UsesClause +
                        '{$IFNDEF PAS2JS}{$IFDEF WINDOWS}, Windows{$ELSE}{$IFDEF UNIX}, BaseUnix, Unix{$ENDIF}{$ENDIF}{$ENDIF}';
        For I := 0 To AModule.PascalImports.Count - 1 Do
          Begin
            If Pos(LowerCase(AModule.PascalImports[I]), LowerCase(UsesClause)) = 0
              Then
              UsesClause := UsesClause + ', ' + AModule.PascalImports[I];
          End;
        UsesClause := UsesClause + ';';
      End;

    If AsUnit And FFreestanding Then
      Begin
        Emit('// Code automatically generated by the DelSafe Compiler (delsafec)');
        Emit('// Target: Bare-Metal Free Pascal Unit (--freestanding)');
        Emit('unit ' + AModule.Name + ';');
        Emit('');
        Emit('{$mode fpc}{$modeswitch result}{$H-}{$asmmode intel}{$assertions off}{$implicitexceptions off}');
        Emit('');
        Emit('interface');
        Emit('');
        If UsesClause <> '' Then
          Begin
            Emit('uses');
            Emit(UsesClause);
            Emit('');
          End;
        EmitCAbiTypeDecls(ReachText);
        EmitStaticLinkLibDirectives;

        HasPubConst := False;
        For I := 0 To AModule.Constants.Count - 1 Do
          If ConstUsed[I] And TASTConstDecl(AModule.Constants[I]).IsPublic And
             (Not ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr)) Then
            Begin HasPubConst := True; Break; End;
        If HasPubConst Then
          Begin
            Emit('const');
            IncIndent;
            For I := 0 To AModule.Constants.Count - 1 Do
              If ConstUsed[I] And TASTConstDecl(AModule.Constants[I]).IsPublic And
                 (Not ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr)) Then
                Emit(ConstBodies[I]);
            DecIndent;
            Emit('');
          End;

        SetLength(PubTypeUsed, AModule.Types.Count);
        SetLength(PrivTypeUsed, AModule.Types.Count);
        HasPubType := False;
        HasPrivType := False;
        For I := 0 To AModule.Types.Count - 1 Do
          Begin
            PubTypeUsed[I] := TypeUsed[I] And TASTNode(AModule.Types[I]).IsPublic And (TypeNames[I] <> '');
            PrivTypeUsed[I] := TypeUsed[I] And (Not TASTNode(AModule.Types[I]).IsPublic) And (TypeNames[I] <> '');
            If PubTypeUsed[I] Then HasPubType := True;
            If PrivTypeUsed[I] Then HasPrivType := True;
          End;

        HasPubCFn := False;
        For I := 0 To FCFnTags.Count - 1 Do
          If Not CFnUsesPrivateType(FCFnSigs[I]) Then
            Begin HasPubCFn := True; Break; End;
        If Not HasPubCFn Then
          For I := 0 To FSpanTags.Count - 1 Do
            If Not SpanUsesPrivateType(FSpanElems[I]) Then
              Begin HasPubCFn := True; Break; End;
        If Not HasPubCFn Then
          For I := 0 To FAlignProbeTags.Count - 1 Do
            If Not SpanUsesPrivateType(FAlignProbeTypes[I]) Then
              Begin HasPubCFn := True; Break; End;
        If Not HasPubCFn Then
          For I := 0 To OptTags.Count - 1 Do
            If OptUsed[I] And (Not SpanUsesPrivateType(OptInners[I])) Then
              Begin HasPubCFn := True; Break; End;
        If Not HasPubCFn Then
          For I := 0 To ResTags.Count - 1 Do
            If ResUsed[I] And (Not SpanUsesPrivateType(ResVals[I])) And (Not SpanUsesPrivateType(ResErrs[I])) Then
              Begin HasPubCFn := True; Break; End;

        If HasPubType Or HasPubCFn Then
          Begin
            Emit('type');
            IncIndent;
            For I := 0 To AModule.Types.Count - 1 Do
              Begin
                If PubTypeUsed[I] And (AModule.Types[I] is TASTRecordDecl) And
                   (TASTRecordDecl(AModule.Types[I]).GenericParams.Count = 0) Then
                  Begin
                    Emit(Format('P%s = ^T%s;', [TASTRecordDecl(AModule.Types[I]).Name, TASTRecordDecl(AModule.Types[I]).Name]));
                    Emit(Format('PT%s = ^T%s;', [TASTRecordDecl(AModule.Types[I]).Name, TASTRecordDecl(AModule.Types[I]).Name]));
                  End
                Else If PubTypeUsed[I] And (AModule.Types[I] is TASTEnumDecl) And
                        TASTEnumDecl(AModule.Types[I]).HasPayload Then
                  Begin
                    Emit(Format('P%s = ^T%s;', [TASTEnumDecl(AModule.Types[I]).Name, TASTEnumDecl(AModule.Types[I]).Name]));
                    Emit(Format('PT%s = ^T%s;', [TASTEnumDecl(AModule.Types[I]).Name, TASTEnumDecl(AModule.Types[I]).Name]));
                  End;
              End;
            FInUnitInterfaceEmit := True;
            EmitTopologicalTypesAndMonads(PubTypeUsed, OptTags, OptInners, OptUsed, ResTags, ResVals, ResErrs, ResUsed);
            EmitAlignProbeTypes;
            FInUnitInterfaceEmit := False;
            DecIndent;
            Emit('');
            For I := 0 To AModule.Types.Count - 1 Do
              Begin
                If PubTypeUsed[I] And (AModule.Types[I] is TASTRecordDecl) And
                   (TASTRecordDecl(AModule.Types[I]).GenericParams.Count = 0) And
                   (Not TASTRecordDecl(AModule.Types[I]).IsUnion) Then
                  Emit(BuildRecordConstructorSig(TASTRecordDecl(AModule.Types[I])))
                Else If PubTypeUsed[I] And (AModule.Types[I] is TASTEnumDecl) Then
                  EmitPayloadEnumConstructors(TASTEnumDecl(AModule.Types[I]), True);
              End;
            Emit('');
          End;

        HasPubConst := False;
        For I := 0 To AModule.Constants.Count - 1 Do
          If ConstUsed[I] And TASTConstDecl(AModule.Constants[I]).IsPublic And
             ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr) Then
            Begin HasPubConst := True; Break; End;
        If HasPubConst Then
          Begin
            Emit('const');
            IncIndent;
            For I := 0 To AModule.Constants.Count - 1 Do
              If ConstUsed[I] And TASTConstDecl(AModule.Constants[I]).IsPublic And
                 ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr) Then
                Emit(ConstBodies[I]);
            DecIndent;
            Emit('');
          End;

        HasPubVar := False;
        For I := 0 To AModule.ModuleVars.Count - 1 Do
          Begin
            VarDecl := TASTVarDecl(AModule.ModuleVars[I]);
            If (VarDecl.SourceModule = '') And VarDecl.IsPublic Then
              Begin HasPubVar := True; Break; End;
          End;
        If HasPubVar Then
          Begin
            Emit('var');
            IncIndent;
            For I := 0 To AModule.ModuleVars.Count - 1 Do
              Begin
                VarDecl := TASTVarDecl(AModule.ModuleVars[I]);
                If (VarDecl.SourceModule = '') And VarDecl.IsPublic Then
                  EmitModuleVarDecl(VarDecl);
              End;
            DecIndent;
            Emit('');
          End;

        For I := 0 To AModule.Functions.Count - 1 Do
          Begin
            If Not FuncUsed[I] Then Continue;
            Func := TASTFunction(AModule.Functions[I]);
            If Func.IsPublic And (Func.GenericParams.Count = 0) And (Func.GenericParam = '') Then
              Begin
                Sig := FuncSigs[I];
                If Sig <> '' Then Emit(Sig);
              End;
          End;
        Emit('');

        Emit('implementation');
        Emit('');

        HasPrivConst := False;
        For I := 0 To AModule.Constants.Count - 1 Do
          If ConstUsed[I] And (Not TASTConstDecl(AModule.Constants[I]).IsPublic) And
             (Not ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr)) Then
            Begin HasPrivConst := True; Break; End;
        If HasPrivConst Then
          Begin
            Emit('const');
            IncIndent;
            For I := 0 To AModule.Constants.Count - 1 Do
              If ConstUsed[I] And (Not TASTConstDecl(AModule.Constants[I]).IsPublic) And
                 (Not ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr)) Then
                Emit(ConstBodies[I]);
            DecIndent;
            Emit('');
          End;

        If HasPrivType Or (FEmittedCFnTags.Count < FCFnTags.Count) Or
           (FEmittedSpanTags.Count < FSpanTags.Count) Or
           (FEmittedAlignProbes.Count < FAlignProbeTags.Count) Or
           (FEmittedOptTags.Count < UsedOptCount) Or
           (FEmittedResTags.Count < UsedResCount) Then
          Begin
            Emit('type');
            IncIndent;
            For I := 0 To AModule.Types.Count - 1 Do
              Begin
                If PrivTypeUsed[I] And (AModule.Types[I] is TASTRecordDecl) And
                   (TASTRecordDecl(AModule.Types[I]).GenericParams.Count = 0) Then
                  Begin
                    Emit(Format('P%s = ^T%s;', [TASTRecordDecl(AModule.Types[I]).Name, TASTRecordDecl(AModule.Types[I]).Name]));
                    Emit(Format('PT%s = ^T%s;', [TASTRecordDecl(AModule.Types[I]).Name, TASTRecordDecl(AModule.Types[I]).Name]));
                  End
                Else If PrivTypeUsed[I] And (AModule.Types[I] is TASTEnumDecl) And
                        TASTEnumDecl(AModule.Types[I]).HasPayload Then
                  Begin
                    Emit(Format('P%s = ^T%s;', [TASTEnumDecl(AModule.Types[I]).Name, TASTEnumDecl(AModule.Types[I]).Name]));
                    Emit(Format('PT%s = ^T%s;', [TASTEnumDecl(AModule.Types[I]).Name, TASTEnumDecl(AModule.Types[I]).Name]));
                  End;
              End;
            EmitTopologicalTypesAndMonads(PrivTypeUsed, OptTags, OptInners, OptUsed, ResTags, ResVals, ResErrs, ResUsed);
            EmitAlignProbeTypes;
            DecIndent;
            Emit('');
          End;

        HasPrivConst := False;
        For I := 0 To AModule.Constants.Count - 1 Do
          If ConstUsed[I] And (Not TASTConstDecl(AModule.Constants[I]).IsPublic) And
             ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr) Then
            Begin HasPrivConst := True; Break; End;
        If HasPrivConst Then
          Begin
            Emit('const');
            IncIndent;
            For I := 0 To AModule.Constants.Count - 1 Do
              If ConstUsed[I] And (Not TASTConstDecl(AModule.Constants[I]).IsPublic) And
                 ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr) Then
                Emit(ConstBodies[I]);
            DecIndent;
            Emit('');
          End;

        HasPrivVar := False;
        For I := 0 To AModule.ModuleVars.Count - 1 Do
          Begin
            VarDecl := TASTVarDecl(AModule.ModuleVars[I]);
            If (VarDecl.SourceModule = '') And (Not VarDecl.IsPublic) Then
              Begin HasPrivVar := True; Break; End;
          End;
        If HasPrivVar Then
          Begin
            Emit('var');
            IncIndent;
            For I := 0 To AModule.ModuleVars.Count - 1 Do
              Begin
                VarDecl := TASTVarDecl(AModule.ModuleVars[I]);
                If (VarDecl.SourceModule = '') And (Not VarDecl.IsPublic) Then
                  EmitModuleVarDecl(VarDecl);
              End;
            DecIndent;
            Emit('');
          End;

        HasLocalPanic := False;
        For I := 0 To AModule.Functions.Count - 1 Do
          Begin
            If Not FuncUsed[I] Then Continue;
            Func := TASTFunction(AModule.Functions[I]);
            If (Not Func.IsExtern) And SameText(Func.Name, 'DelSafePanic') Then
              Begin HasLocalPanic := True; Break; End;
          End;
        NeedPanicExtern := (Not HasLocalPanic) And ((Pos('DelSafePanic(', ReachText) > 0) Or (FSpanTags.Count > 0) Or (Pos('DelSafeChk', ReachText) > 0));
        If NeedPanicExtern Then
          Begin
            Emit('procedure DelSafePanic(const msg: PChar; const file_name: PChar; const line: Int32); cdecl; external name ''DelSafePanic'';');
            Emit('');
          End;

        // Private extern declarations and forward declarations for private routines
        For I := 0 To AModule.Functions.Count - 1 Do
          Begin
            If Not FuncUsed[I] Then Continue;
            Func := TASTFunction(AModule.Functions[I]);
            If (Not Func.IsPublic) And (Func.GenericParams.Count = 0) And (Func.GenericParam = '') Then
              Begin
                Sig := FuncSigs[I];
                If Sig <> '' Then
                  Begin
                    If Func.IsExtern Then
                      Emit(Sig)
                    Else
                      Emit(Sig + ' forward;');
                  End;
              End;
          End;
        Emit('');

        For I := 0 To AModule.Types.Count - 1 Do
          Begin
            If TypeUsed[I] And (AModule.Types[I] is TASTRecordDecl) And
               (TASTRecordDecl(AModule.Types[I]).GenericParams.Count = 0) Then
              EmitRecordConstructor(TASTRecordDecl(AModule.Types[I]))
            Else If TypeUsed[I] And (AModule.Types[I] is TASTEnumDecl) Then
              EmitPayloadEnumConstructors(TASTEnumDecl(AModule.Types[I]), False);
          End;

        EmitVolatileHelpers;
        EmitSpanRuntimeHelpers(False);
        If Pos('DelSafeBit', ReachText) > 0 Then
          EmitBitHelpers(False);
        EmitOverflowAndWrappingHelpers(ReachText);
        EmitAtomicHelpers(ReachText);

        For I := 0 To AModule.Functions.Count - 1 Do
          If FuncUsed[I] And (Not TASTFunction(AModule.Functions[I]).IsExtern) Then
            EmitFunction(TASTFunction(AModule.Functions[I]));

        Emit('end.');
      End
    Else If AsUnit Then
      Begin
        SetLength(PubTypeUsed, AModule.Types.Count);
        SetLength(PrivTypeUsed, AModule.Types.Count);
        For I := 0 To AModule.Types.Count - 1 Do
          Begin
            PubTypeUsed[I] := TypeUsed[I] And TASTNode(AModule.Types[I]).IsPublic And (TypeNames[I] <> '');
            PrivTypeUsed[I] := TypeUsed[I] And (Not TASTNode(AModule.Types[I]).IsPublic) And (TypeNames[I] <> '');
          End;

        // Promote any private type referenced in public interface signatures, constants, vars, or public types
        Repeat
          Changed := False;
          For I := 0 To AModule.Types.Count - 1 Do
            Begin
              If Not PrivTypeUsed[I] Then Continue;
              For J := 0 To AModule.Constants.Count - 1 Do
                If ConstUsed[J] And TASTConstDecl(AModule.Constants[J]).IsPublic And
                   IsWholeIdentInText(ConstBodies[J], TypeNames[I]) Then
                  Begin
                    PubTypeUsed[I] := True;
                    PrivTypeUsed[I] := False;
                    Changed := True;
                    Break;
                  End;
              If Not PrivTypeUsed[I] Then Continue;
              For J := 0 To AModule.Types.Count - 1 Do
                If PubTypeUsed[J] And IsWholeIdentInText(TypeBodies[J], TypeNames[I]) Then
                  Begin
                    PubTypeUsed[I] := True;
                    PrivTypeUsed[I] := False;
                    Changed := True;
                    Break;
                  End;
              If Not PrivTypeUsed[I] Then Continue;
              For J := 0 To AModule.ModuleVars.Count - 1 Do
                If TASTVarDecl(AModule.ModuleVars[J]).IsPublic And
                   IsWholeIdentInText(EmitTypeRef(TASTVarDecl(AModule.ModuleVars[J]).TypeName), TypeNames[I]) Then
                  Begin
                    PubTypeUsed[I] := True;
                    PrivTypeUsed[I] := False;
                    Changed := True;
                    Break;
                  End;
              If Not PrivTypeUsed[I] Then Continue;
              For J := 0 To AModule.Functions.Count - 1 Do
                If FuncUsed[J] And TASTFunction(AModule.Functions[J]).IsPublic And
                   (Not TASTFunction(AModule.Functions[J]).IsExtern) And
                   IsWholeIdentInText(FuncSigs[J], TypeNames[I]) Then
                  Begin
                    PubTypeUsed[I] := True;
                    PrivTypeUsed[I] := False;
                    Changed := True;
                    Break;
                  End;
            End;
        Until Not Changed;

        UsedPubTypeCount := 0;
        HasPrivType := False;
        For I := 0 To AModule.Types.Count - 1 Do
          Begin
            If PubTypeUsed[I] Then Inc(UsedPubTypeCount);
            If PrivTypeUsed[I] Then HasPrivType := True;
          End;

        Emit('// Code automatically generated by the DelSafe Compiler (delsafec)');
        Emit('// Target: Object Pascal Unit (Free Pascal / BlaiseVue)');
        Emit('unit ' + AModule.Name + ';');
        Emit('');
        Emit('{$mode objfpc}{$H+}{$assertions on}');
        If PascalHelpers Then
          Emit('{$modeswitch typehelpers}');
        Emit('');
        Emit('interface');
        Emit('');
        Emit('uses');
        Emit(UsesClause);
        Emit('');

        EmitRuntimeTypeDecls(ReachText, MapTags, MapKeys, MapVals, True,
                             SharedRuntime);
        EmitCAbiTypeDecls(ReachText);
        EmitStaticLinkLibDirectives;

        HasPubConst := False;
        For I := 0 To AModule.Constants.Count - 1 Do
          If ConstUsed[I] And TASTConstDecl(AModule.Constants[I]).IsPublic And
             (Not ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr)) Then
            Begin HasPubConst := True; Break; End;
        If HasPubConst Then
          Begin
            Emit('const');
            IncIndent;
            For I := 0 To AModule.Constants.Count - 1 Do
              If ConstUsed[I] And TASTConstDecl(AModule.Constants[I]).IsPublic And
                 (Not ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr)) Then
                Emit(ConstBodies[I]);
            DecIndent;
            Emit('');
          End;

        If (UsedPubTypeCount > 0) Or (UsedOptCount > 0) Or (UsedResCount > 0) Or (
           FDynTags.Count > 0) Or HasCustomMap Or (FFnTags.Count > 0) Or (
           FCFnTags.Count > 0) Or (FSpanTags.Count > 0) Or (FAlignProbeTags.Count > 0) Or
           (FTaskTags.Count > 0) Or (FChanTags.Count > 0) Then
          Begin
            Emit('type');
            IncIndent;
            For I := 0 To AModule.Types.Count - 1 Do
              Begin
                If PubTypeUsed[I] And (AModule.Types[I] is TASTRecordDecl) And (
                   TASTRecordDecl(AModule.Types[I]).GenericParams.Count = 0)
                  Then
                  Begin
                    Emit('{$IFNDEF PAS2JS}');
                    Emit(Format('P%s = ^T%s;', [TASTRecordDecl(AModule.Types[I])
                    .Name, TASTRecordDecl(AModule.Types[I]).Name]));
                    Emit(Format('PT%s = ^T%s;', [TASTRecordDecl(AModule.Types[I]
                    ).Name, TASTRecordDecl(AModule.Types[I]).Name]));
                    Emit('{$ENDIF}');
                  End
                Else If PubTypeUsed[I] And (AModule.Types[I] is TASTEnumDecl) And
                        TASTEnumDecl(AModule.Types[I]).HasPayload Then
                       Begin
                         Emit('{$IFNDEF PAS2JS}');
                         Emit(Format('P%s = ^T%s;', [TASTEnumDecl(AModule.Types[
                              I]).Name, TASTEnumDecl(AModule.Types[I]).Name]));
                         Emit(Format('PT%s = ^T%s;', [TASTEnumDecl(AModule.Types
                              [I]).Name, TASTEnumDecl(AModule.Types[I]).Name]));
                         Emit('{$ENDIF}');
                       End;
              End;

            FInUnitInterfaceEmit := True;
            EmitTopologicalTypesAndMonads(PubTypeUsed, OptTags, OptInners, OptUsed,
                                          ResTags, ResVals, ResErrs, ResUsed);
            EmitAlignProbeTypes;
            EmitMapRuntimeDecls(MapTags, MapKeys, MapVals, False);
            For I := 0 To AModule.Types.Count - 1 Do
              If PubTypeUsed[I] And (AModule.Types[I] is TASTMapDecl) Then
                EmitMapDecl(TASTMapDecl(AModule.Types[I]));
            FInUnitInterfaceEmit := False;
            DecIndent;
            Emit('');

            HasPubConst := False;
            For I := 0 To AModule.Constants.Count - 1 Do
              If ConstUsed[I] And TASTConstDecl(AModule.Constants[I]).IsPublic And
                 ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr) Then
                Begin HasPubConst := True; Break; End;
            If HasPubConst Then
              Begin
                Emit('const');
                IncIndent;
                For I := 0 To AModule.Constants.Count - 1 Do
                  If ConstUsed[I] And TASTConstDecl(AModule.Constants[I]).IsPublic And
                     ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr) Then
                    Emit(ConstBodies[I]);
                DecIndent;
                Emit('');
              End;

            For I := 0 To AModule.Types.Count - 1 Do
              Begin
                If PubTypeUsed[I] And (AModule.Types[I] is TASTRecordDecl) And (
                   TASTRecordDecl(AModule.Types[I]).GenericParams.Count = 0)
                  Then
                  Begin
                    Rec := TASTRecordDecl(AModule.Types[I]);
                    Emit(BuildRecordConstructorSig(Rec));
                    If NeedBox Then
                      Begin
                        Emit('{$IFNDEF PAS2JS}');
                        Emit(Format('function DelSafeBox(const V: T%s): P%s;', [
                             Rec.Name, Rec.Name]));
                        Emit('{$ENDIF}');
                      End;
                  End
                Else If PubTypeUsed[I] And (AModule.Types[I] is TASTEnumDecl) Then
                       EmitPayloadEnumConstructors(TASTEnumDecl(AModule.Types[I]
                       ), True);
              End;
            Emit('');
          End;

        If Not SharedRuntime Then
          EmitRuntimeHelpersInterface(ReachText);
        EmitTypedMonadHelpers(UOptTags, UOptInners, UResTags, UResVals, UResErrs
                              , True);
        EmitMapRuntimeHelpers(MapTags, MapKeys, MapVals, True);
        EmitFnRuntimeHelpers(True);
        EmitSpanRuntimeHelpers(True);
        If Pos('DelSafeBit', ReachText) > 0 Then
          EmitBitHelpers(True);
        EmitChanRuntimeHelpers(UOptTags, UOptInners, True);

        HasVarsBlock := False;
        For I := 0 To AModule.ModuleVars.Count - 1 Do
          If TASTVarDecl(AModule.ModuleVars[I]).IsPublic Then
            Begin
              HasVarsBlock := True;
              Break;
            End;
        If HasVarsBlock Then
          Begin
            Emit('var');
            IncIndent;
            For I := 0 To AModule.ModuleVars.Count - 1 Do
              Begin
                VarDecl := TASTVarDecl(AModule.ModuleVars[I]);
                If VarDecl.IsPublic Then
                  EmitModuleVarDecl(VarDecl);
              End;
            DecIndent;
            Emit('');
          End;

        For I := 0 To AModule.Functions.Count - 1 Do
          Begin
            If Not FuncUsed[I] Then Continue;
            Func := TASTFunction(AModule.Functions[I]);
            If Func.IsPublic And (Not Func.IsExtern) And (Func.GenericParams.Count = 0) And (Func.
               GenericParam = '') Then
              Begin
                Sig := FuncSigs[I];
                If Sig <> '' Then
                  Emit(Sig);
              End;
          End;
        Emit('');

        If PascalHelpers Then
          EmitPascalRecordHelpers(AModule, PubTypeUsed, FuncUsed, True);

        Emit('implementation');
        Emit('');

        HasPrivConst := False;
        For I := 0 To AModule.Constants.Count - 1 Do
          If ConstUsed[I] And (Not TASTConstDecl(AModule.Constants[I]).IsPublic) And
             (Not ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr)) Then
            Begin HasPrivConst := True; Break; End;
        If HasPrivConst Then
          Begin
            Emit('const');
            IncIndent;
            For I := 0 To AModule.Constants.Count - 1 Do
              If ConstUsed[I] And (Not TASTConstDecl(AModule.Constants[I]).IsPublic) And
                 (Not ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr)) Then
                Emit(ConstBodies[I]);
            DecIndent;
            Emit('');
          End;

        If HasPrivType Then
          Begin
            Emit('type');
            IncIndent;
            For I := 0 To AModule.Types.Count - 1 Do
              Begin
                If PrivTypeUsed[I] And (AModule.Types[I] is TASTRecordDecl) And
                   (TASTRecordDecl(AModule.Types[I]).GenericParams.Count = 0) Then
                  Begin
                    Emit('{$IFNDEF PAS2JS}');
                    Emit(Format('P%s = ^T%s;', [TASTRecordDecl(AModule.Types[I]).Name, TASTRecordDecl(AModule.Types[I]).Name]));
                    Emit(Format('PT%s = ^T%s;', [TASTRecordDecl(AModule.Types[I]).Name, TASTRecordDecl(AModule.Types[I]).Name]));
                    Emit('{$ENDIF}');
                  End
                Else If PrivTypeUsed[I] And (AModule.Types[I] is TASTEnumDecl) And
                        TASTEnumDecl(AModule.Types[I]).HasPayload Then
                  Begin
                    Emit('{$IFNDEF PAS2JS}');
                    Emit(Format('P%s = ^T%s;', [TASTEnumDecl(AModule.Types[I]).Name, TASTEnumDecl(AModule.Types[I]).Name]));
                    Emit(Format('PT%s = ^T%s;', [TASTEnumDecl(AModule.Types[I]).Name, TASTEnumDecl(AModule.Types[I]).Name]));
                    Emit('{$ENDIF}');
                  End;
              End;
            EmitTopologicalTypesAndMonads(PrivTypeUsed, OptTags, OptInners, OptUsed, ResTags, ResVals, ResErrs, ResUsed);
            For I := 0 To AModule.Types.Count - 1 Do
              If PrivTypeUsed[I] And (AModule.Types[I] is TASTMapDecl) Then
                EmitMapDecl(TASTMapDecl(AModule.Types[I]));
            DecIndent;
            Emit('');
          End;

        HasPrivConst := False;
        For I := 0 To AModule.Constants.Count - 1 Do
          If ConstUsed[I] And (Not TASTConstDecl(AModule.Constants[I]).IsPublic) And
             ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr) Then
            Begin HasPrivConst := True; Break; End;
        If HasPrivConst Then
          Begin
            Emit('const');
            IncIndent;
            For I := 0 To AModule.Constants.Count - 1 Do
              If ConstUsed[I] And (Not TASTConstDecl(AModule.Constants[I]).IsPublic) And
                 ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr) Then
                Emit(ConstBodies[I]);
            DecIndent;
            Emit('');
          End;

        If HasEnvTypes Then
          Begin
            Emit('type');
            IncIndent;
            For I := 0 To FLambdas.Count - 1 Do
              Begin
                If TASTLambdaExpr(FLambdas[I]).CaptureNames.Count > 0 Then
                  Begin
                    Emit(Format('PDelSafeEnv_lambda_%d = ^TDelSafeEnv_lambda_%d;',
                         [TASTLambdaExpr(FLambdas[I]).LambdaId, TASTLambdaExpr(

                                                                        FLambdas
                                                                               [
                                                                               I
                                                                               ]
                    ).LambdaId]));
                    Emit(Format('TDelSafeEnv_lambda_%d = record', [TASTLambdaExpr
                         (FLambdas[I]).LambdaId]));
                    IncIndent;
                    For CurExp := 0 To TASTLambdaExpr(FLambdas[I]).CaptureNames.
                        Count - 1 Do
                      Emit(Format('%s: %s;', [TASTLambdaExpr(FLambdas[I]).
                      CaptureNames[CurExp], EmitTypeRef(TASTLambdaExpr(FLambdas[
                                                        I]).CaptureTypes[CurExp]
                      )]));
                    DecIndent;
                    Emit('end;');
                    Emit('');
                  End;
              End;
            For I := 0 To FSpawns.Count - 1 Do
              Begin
                Emit(Format('PDelSafeSpawnEnv_%d = ^TDelSafeSpawnEnv_%d;', [
                     TASTSpawnExpr(FSpawns[I]).SpawnId, TASTSpawnExpr(FSpawns[I]
                ).SpawnId]));
                Emit(Format('TDelSafeSpawnEnv_%d = record', [TASTSpawnExpr(
                     FSpawns[I]).SpawnId]));
                IncIndent;
                Emit(Format('state: PDelSafeTaskState_%s;', [RegisterTaskType(
                     'Task<' + TASTSpawnExpr(FSpawns[I]).InnerReturnType + '>')]
                ));
                For CurExp := 0 To TASTSpawnExpr(FSpawns[I]).CaptureNames.Count
                    - 1 Do
                  If (CurExp < TASTSpawnExpr(FSpawns[I]).CaptureByRef.Count) And
                     (TASTSpawnExpr(FSpawns[I]).CaptureByRef[CurExp] = '1') Then
                    Emit(Format('%s: ^%s;', [EscapePasIdent(TASTSpawnExpr(FSpawns[I]).
                    CaptureNames[CurExp]), EmitTypeRef(TASTSpawnExpr(FSpawns[I]).
                    CaptureTypes[CurExp])]))
                  Else
                    Emit(Format('%s: %s;', [EscapePasIdent(TASTSpawnExpr(FSpawns[I]).
                    CaptureNames[CurExp]), EmitTypeRef(TASTSpawnExpr(FSpawns[I]).
                    CaptureTypes[CurExp])]));
                DecIndent;
                Emit('end;');
                Emit('');
              End;
            DecIndent;
          End;

        HasVarsBlock := False;
        For I := 0 To AModule.ModuleVars.Count - 1 Do
          If Not TASTVarDecl(AModule.ModuleVars[I]).IsPublic Then
            Begin
              HasVarsBlock := True;
              Break;
            End;
        If HasVarsBlock Then
          Begin
            Emit('var');
            IncIndent;
            For I := 0 To AModule.ModuleVars.Count - 1 Do
              Begin
                VarDecl := TASTVarDecl(AModule.ModuleVars[I]);
                If Not VarDecl.IsPublic Then
                  EmitModuleVarDecl(VarDecl);
              End;
            DecIndent;
            Emit('');
          End;

        If UsedTypeCount > 0 Then
          Begin
            For I := 0 To AModule.Types.Count - 1 Do
              Begin
                If TypeUsed[I] And (AModule.Types[I] is TASTRecordDecl) And (
                   TASTRecordDecl(AModule.Types[I]).GenericParams.Count = 0)
                  Then
                  Begin
                    EmitRecordConstructor(TASTRecordDecl(AModule.Types[I]));
                    If NeedBox Then
                      Begin
                        Emit('{$IFNDEF PAS2JS}');
                        Emit(Format('function DelSafeBox(const V: T%s): P%s;', [
                             TASTRecordDecl(AModule.Types[I]).Name,
                        TASTRecordDecl(AModule.Types[I]).Name]));
                        Emit('begin');
                        Emit('  New(Result);');
                        Emit('  Result^ := V;');
                        Emit('end;');
                        Emit('{$ENDIF}');
                        Emit('');
                      End;
                  End
                Else If TypeUsed[I] And (AModule.Types[I] is TASTEnumDecl) Then
                       EmitPayloadEnumConstructors(TASTEnumDecl(AModule.Types[I]
                       ), False);
              End;
          End;

        If Not SharedRuntime Then
          EmitRuntimeHelpersImplementation(ReachText);
        EmitTypedMonadHelpers(UOptTags, UOptInners, UResTags, UResVals, UResErrs
                              , False);
        EmitMapRuntimeHelpers(MapTags, MapKeys, MapVals, False);
        EmitFnRuntimeHelpers(False);
        EmitChanRuntimeHelpers(UOptTags, UOptInners, False);
        EmitLambdaAndThunkDecls(True);
        EmitSpawnDecls(True);
        EmitVolatileHelpers;
        EmitSpanRuntimeHelpers(False);
        If Pos('DelSafeBit', ReachText) > 0 Then
          EmitBitHelpers(False);
        EmitOverflowAndWrappingHelpers(ReachText);
        EmitAtomicHelpers(ReachText);

        For I := 0 To AModule.Functions.Count - 1 Do
          If FuncUsed[I] And TASTFunction(AModule.Functions[I]).IsExtern Then
            EmitFunction(TASTFunction(AModule.Functions[I]));

        For I := 0 To AModule.Functions.Count - 1 Do
          Begin
            If Not FuncUsed[I] Then Continue;
            Func := TASTFunction(AModule.Functions[I]);
            If (Not Func.IsPublic) And (Not Func.IsExtern) And
               (Func.GenericParams.Count = 0) And (Func.GenericParam = '') Then
              Begin
                Sig := FuncSigs[I];
                If Sig <> '' Then
                  Emit(Sig + ' forward;');
              End;
          End;
        Emit('');

        For I := 0 To AModule.Functions.Count - 1 Do
          If FuncUsed[I] And (Not TASTFunction(AModule.Functions[I]).IsExtern) Then
            EmitFunction(TASTFunction(AModule.Functions[I]));

        If PascalHelpers Then
          EmitPascalRecordHelpers(AModule, PubTypeUsed, FuncUsed, False);

        EmitLambdaAndThunkDecls(False);
        EmitSpawnDecls(False);

        HasVarsBlock := False;
        For I := 0 To AModule.ModuleVars.Count - 1 Do
          If Assigned(TASTVarDecl(AModule.ModuleVars[I]).InitialExpr) Then
            Begin
              HasVarsBlock := True;
              Break;
            End;
        If Assigned(AModule.ProgramBlock) Or (AModule.InitBody.Count > 0) Or
           HasVarsBlock Then
          Begin
            Emit('');
            Emit('initialization');
            IncIndent;
            For I := 0 To AModule.ModuleVars.Count - 1 Do
              Begin
                VarDecl := TASTVarDecl(AModule.ModuleVars[I]);
                If Assigned(VarDecl.InitialExpr) Then
                  Begin
                    If VarDecl.InitialExpr is TASTMapLiteralExpr Then
                      EmitMapLiteralAssign(EscapePasIdent(VarDecl.Name), VarDecl.TypeName,
                                           TASTMapLiteralExpr(VarDecl.
                                           InitialExpr))
                    Else If (VarDecl.InitialExpr is TASTSetLiteralExpr) And (Not
                            IsSetType(VarDecl.TypeName)) Then
                           EmitArrayLiteralAssign(EscapePasIdent(VarDecl.Name), VarDecl.TypeName
                                                  , TASTSetLiteralExpr(VarDecl.
                                                  InitialExpr))
                    Else
                      Emit(Format('%s := %s;', [EscapePasIdent(VarDecl.Name), EmitExpr(VarDecl.
                           InitialExpr)]));
                  End;
              End;
            For I := 0 To AModule.InitBody.Count - 1 Do
              EmitStmt(TASTStmt(AModule.InitBody[I]));
            If Assigned(AModule.ProgramBlock) Then
              For I := 0 To AModule.ProgramBlock.Body.Count - 1 Do
                EmitStmt(TASTStmt(AModule.ProgramBlock.Body[I]));
            DecIndent;
          End;

        If AModule.FiniBody.Count > 0 Then
          Begin
            Emit('');
            Emit('finalization');
            IncIndent;
            For I := 0 To AModule.FiniBody.Count - 1 Do
              EmitStmt(TASTStmt(AModule.FiniBody[I]));
            DecIndent;
          End;

        Emit('end.');
      End
    Else
      Begin
        Emit('// Code automatically generated by the DelSafe Compiler (delsafec)')
        ;
        Emit('// Target: Object Pascal (Free Pascal)');
        If EffectiveLibrary Then
          Emit('library ' + AModule.Name + ';')
        Else
          Emit('program ' + AModule.Name + ';');
        Emit('');
        If FFreestanding Then
          Emit('{$mode fpc}{$modeswitch result}{$H-}{$asmmode intel}{$assertions off}{$implicitexceptions off}')
        Else
          Emit('{$mode objfpc}{$H+}{$assertions on}');
        Emit('');
        If UsesClause <> '' Then
          Begin
            Emit('uses');
            Emit(UsesClause);
            Emit('');
          End;

        If Not FFreestanding Then
          EmitRuntimeTypeDecls(ReachText, MapTags, MapKeys, MapVals, False);
        EmitCAbiTypeDecls(ReachText);
        EmitStaticLinkLibDirectives;

        HasPubConst := False;
        For I := 0 To AModule.Constants.Count - 1 Do
          If ConstUsed[I] And (Not ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr)) Then
            Begin HasPubConst := True; Break; End;
        If HasPubConst Then
          Begin
            Emit('const');
            IncIndent;
            For I := 0 To AModule.Constants.Count - 1 Do
              If ConstUsed[I] And (Not ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr)) Then
                Emit(ConstBodies[I]);
            DecIndent;
            Emit('');
          End;

        If (UsedTypeCount > 0) Or (UsedOptCount > 0) Or (UsedResCount > 0) Or (
           FDynTags.Count > 0) Or HasCustomMap Or (FFnTags.Count > 0) Or (
           FCFnTags.Count > 0) Or (FSpanTags.Count > 0) Or (FAlignProbeTags.Count > 0) Or
           (FTaskTags.Count > 0) Or (FChanTags.Count > 0) Or HasEnvTypes Then
          Begin
            Emit('type');
            IncIndent;
            For I := 0 To AModule.Types.Count - 1 Do
              Begin
                If TypeUsed[I] And (AModule.Types[I] is TASTRecordDecl) And (
                   TASTRecordDecl(AModule.Types[I]).GenericParams.Count = 0)
                  Then
                  Begin
                    Emit(Format('P%s = ^T%s;', [TASTRecordDecl(AModule.Types[I])
                    .Name, TASTRecordDecl(AModule.Types[I]).Name]));
                    Emit(Format('PT%s = ^T%s;', [TASTRecordDecl(AModule.Types[I]
                    ).Name, TASTRecordDecl(AModule.Types[I]).Name]));
                  End
                Else If TypeUsed[I] And (AModule.Types[I] is TASTEnumDecl) And
                        TASTEnumDecl(AModule.Types[I]).HasPayload Then
                       Begin
                         Emit(Format('P%s = ^T%s;', [TASTEnumDecl(AModule.Types[
                              I]).Name, TASTEnumDecl(AModule.Types[I]).Name]));
                         Emit(Format('PT%s = ^T%s;', [TASTEnumDecl(AModule.Types
                              [I]).Name, TASTEnumDecl(AModule.Types[I]).Name]));
                       End;
              End;

            EmitTopologicalTypesAndMonads(TypeUsed, OptTags, OptInners, OptUsed,
                                          ResTags, ResVals, ResErrs, ResUsed);
            EmitAlignProbeTypes;
            EmitMapRuntimeDecls(MapTags, MapKeys, MapVals, False);
            For I := 0 To AModule.Types.Count - 1 Do
              If TypeUsed[I] And (AModule.Types[I] is TASTMapDecl) Then
                EmitMapDecl(TASTMapDecl(AModule.Types[I]));
            For I := 0 To FLambdas.Count - 1 Do
              Begin
                If TASTLambdaExpr(FLambdas[I]).CaptureNames.Count > 0 Then
                  Begin
                    Emit(Format('PDelSafeEnv_lambda_%d = ^TDelSafeEnv_lambda_%d;',
                         [TASTLambdaExpr(FLambdas[I]).LambdaId, TASTLambdaExpr(

                                                                        FLambdas
                                                                               [
                                                                               I
                                                                               ]
                    ).LambdaId]));
                    Emit(Format('TDelSafeEnv_lambda_%d = record', [TASTLambdaExpr
                         (FLambdas[I]).LambdaId]));
                    IncIndent;
                    For CurExp := 0 To TASTLambdaExpr(FLambdas[I]).CaptureNames.
                        Count - 1 Do
                      Emit(Format('%s: %s;', [TASTLambdaExpr(FLambdas[I]).
                      CaptureNames[CurExp], EmitTypeRef(TASTLambdaExpr(FLambdas[
                                                        I]).CaptureTypes[CurExp]
                      )]));
                    DecIndent;
                    Emit('end;');
                    Emit('');
                  End;
              End;
            For I := 0 To FSpawns.Count - 1 Do
              Begin
                Emit(Format('PDelSafeSpawnEnv_%d = ^TDelSafeSpawnEnv_%d;', [
                     TASTSpawnExpr(FSpawns[I]).SpawnId, TASTSpawnExpr(FSpawns[I]
                ).SpawnId]));
                Emit(Format('TDelSafeSpawnEnv_%d = record', [TASTSpawnExpr(
                     FSpawns[I]).SpawnId]));
                IncIndent;
                Emit(Format('state: PDelSafeTaskState_%s;', [RegisterTaskType(
                     'Task<' + TASTSpawnExpr(FSpawns[I]).InnerReturnType + '>')]
                ));
                For CurExp := 0 To TASTSpawnExpr(FSpawns[I]).CaptureNames.Count
                    - 1 Do
                  If (CurExp < TASTSpawnExpr(FSpawns[I]).CaptureByRef.Count) And
                     (TASTSpawnExpr(FSpawns[I]).CaptureByRef[CurExp] = '1') Then
                    Emit(Format('%s: ^%s;', [EscapePasIdent(TASTSpawnExpr(FSpawns[I]).
                    CaptureNames[CurExp]), EmitTypeRef(TASTSpawnExpr(FSpawns[I]).
                    CaptureTypes[CurExp])]))
                  Else
                    Emit(Format('%s: %s;', [EscapePasIdent(TASTSpawnExpr(FSpawns[I]).
                    CaptureNames[CurExp]), EmitTypeRef(TASTSpawnExpr(FSpawns[I]).
                    CaptureTypes[CurExp])]));
                DecIndent;
                Emit('end;');
                Emit('');
              End;
            DecIndent;
            Emit('');

            HasPubConst := False;
            For I := 0 To AModule.Constants.Count - 1 Do
              If ConstUsed[I] And ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr) Then
                Begin HasPubConst := True; Break; End;
            If HasPubConst Then
              Begin
                Emit('const');
                IncIndent;
                For I := 0 To AModule.Constants.Count - 1 Do
                  If ConstUsed[I] And ExprUsesTypeLayout(TASTConstDecl(AModule.Constants[I]).ValueExpr) Then
                    Emit(ConstBodies[I]);
                DecIndent;
                Emit('');
              End;

            For I := 0 To AModule.Types.Count - 1 Do
              Begin
                If TypeUsed[I] And (AModule.Types[I] is TASTRecordDecl) And (
                   TASTRecordDecl(AModule.Types[I]).GenericParams.Count = 0)
                  Then
                  Begin
                    EmitRecordConstructor(TASTRecordDecl(AModule.Types[I]));
                    If NeedBox Then
                      Begin
                        Emit(Format(
                             'function DelSafeBox(const V: T%s): P%s; overload;',
                             [TASTRecordDecl(AModule.Types[I]).Name,
                        TASTRecordDecl(AModule.Types[I]).Name]));
                        Emit('begin');
                        Emit('  New(Result);');
                        Emit('  Result^ := V;');
                        Emit('end;');
                        Emit('');
                      End;
                  End
                Else If TypeUsed[I] And (AModule.Types[I] is TASTEnumDecl) Then
                       EmitPayloadEnumConstructors(TASTEnumDecl(AModule.Types[I]
                       ), False);
              End;
          End;

        EmitRuntimeHelpersImplementation(ReachText);
        EmitTypedMonadHelpers(UOptTags, UOptInners, UResTags, UResVals, UResErrs
                              , False);
        EmitMapRuntimeHelpers(MapTags, MapKeys, MapVals, False);
        EmitFnRuntimeHelpers(False);
        EmitChanRuntimeHelpers(UOptTags, UOptInners, False);

        HasVarsBlock := False;
        For I := 0 To AModule.ModuleVars.Count - 1 Do
          If KeepAll Or (TASTVarDecl(AModule.ModuleVars[I]).SourceModule = '')
             Or
             (Pos(TASTVarDecl(AModule.ModuleVars[I]).Name, ReachText) > 0) Then
            Begin
              HasVarsBlock := True;
              Break;
            End;
        If HasVarsBlock Then
          Begin
            Emit('var');
            IncIndent;
            For I := 0 To AModule.ModuleVars.Count - 1 Do
              Begin
                VarDecl := TASTVarDecl(AModule.ModuleVars[I]);
                If KeepAll Or (VarDecl.SourceModule = '') Or (Pos(VarDecl.Name,
                   ReachText) > 0) Then
                  EmitModuleVarDecl(VarDecl);
              End;
            DecIndent;
            Emit('');
          End;

        For I := 0 To AModule.Functions.Count - 1 Do
          Begin
            If Not FuncUsed[I] Then Continue;
            Func := TASTFunction(AModule.Functions[I]);
            If (Not Func.IsExtern) And (Func.GenericParams.Count = 0) And (Func.
               GenericParam = '') And (Func.InlineMode <> 'always') Then
              Begin
                Sig := FuncSigs[I];
                If Sig <> '' Then
                  Emit(Copy(Sig, 1, Length(Sig) - 1) + ' forward;');
              End;
          End;
        EmitLambdaAndThunkDecls(True);
        EmitSpawnDecls(True);
        Emit('');
        EmitVolatileHelpers;
        EmitSpanRuntimeHelpers(False);
        If Pos('DelSafeBit', ReachText) > 0 Then
          EmitBitHelpers(False);
        EmitOverflowAndWrappingHelpers(ReachText);
        EmitAtomicHelpers(ReachText);

        For I := 0 To AModule.Functions.Count - 1 Do
          If FuncUsed[I] And TASTFunction(AModule.Functions[I]).IsExtern Then
            EmitFunction(TASTFunction(AModule.Functions[I]));

        For I := 0 To AModule.Functions.Count - 1 Do
          If FuncUsed[I] And (Not TASTFunction(AModule.Functions[I]).IsExtern) Then
            EmitFunction(TASTFunction(AModule.Functions[I]));

        EmitLambdaAndThunkDecls(False);
        EmitSpawnDecls(False);

        If EffectiveLibrary Then
          Begin
            ExportCount := 0;
            For I := 0 To AModule.Functions.Count - 1 Do
              If FuncUsed[I] And TASTFunction(AModule.Functions[I]).IsExport
                Then Inc(ExportCount);

            If ExportCount > 0 Then
              Begin
                Emit('');
                Emit('exports');
                IncIndent;
                CurExp := 0;
                For I := 0 To AModule.Functions.Count - 1 Do
                  Begin
                    If Not FuncUsed[I] Then Continue;
                    Func := TASTFunction(AModule.Functions[I]);
                    If Func.IsExport Then
                      Begin
                        Inc(CurExp);
                        If Func.LinkName <> '' Then ImpName := Func.LinkName Else ImpName := Func.Name;
                        If CurExp = ExportCount Then
                          Emit(Format('%s name ''%s'';', [Func.Name, ImpName])
                          )
                        Else
                          Emit(Format('%s name ''%s'',', [Func.Name, ImpName])
                          );
                      End;
                  End;
                DecIndent;
              End;
            Emit('');
            Emit('begin');
            Emit('end.');
          End
        Else If Assigned(AModule.ProgramBlock) Then
               Begin
                 If Not FFreestanding Then
                   Begin
                     Emit('{$IFDEF WINDOWS}{$IFNDEF PAS2JS}');
                     Emit('function DelSafeSetConsoleOutputCP(wCodePageID: LongWord): LongBool; stdcall; external ''kernel32.dll'' name ''SetConsoleOutputCP'';');
                     Emit('function DelSafeSetConsoleCP(wCodePageID: LongWord): LongBool; stdcall; external ''kernel32.dll'' name ''SetConsoleCP'';');
                     Emit('{$ENDIF}{$ENDIF}');
                     Emit('');
                   End;
                 EmitProgramBlock(AModule.ProgramBlock);
               End
        Else
          Begin
            Emit('begin');
            Emit('end.');
          End;
      End;

    Result := FOutput.Text;
  Finally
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
End;
End;

Class Function TDelSafeEmitterPascal.GenerateRuntimeUnit: string;

  Const 
    AllRuntimeRef = 


'Float64 Float32 PDelSafePtr_ TDelSafeDyn_ TDelSafeResult TResultDoubleError TDelSafeTask TDelSafeOption '
                    +
                    'DelSafeOk( DelSafeErr( DelSafeSome( DelSafeNone( ' +


   'DelSafeDynPop_Int8 DelSafeDynPop_Int16 DelSafeDynPop_Int32 DelSafeDynPop_Int64 '
                    +


'DelSafeDynPop_UInt8 DelSafeDynPop_UInt16 DelSafeDynPop_UInt32 DelSafeDynPop_UInt64 '
                    +


'DelSafeDynPop_Float32 DelSafeDynPop_Float64 DelSafeDynPop_Bool DelSafeDynPop_Char '
                    +
                    'DelSafeDynPop_String DelSafeDynPop_Pointer ' +


'DelSafeCharAt DelSafeByteAt DelSafeCharFromByte DelSafeSubstring DelSafeIfThen DelSafeMin DelSafeMax DelSafeClamp '
                    +


'DelSafeStrTrim DelSafeUpperCase DelSafeLowerCase DelSafeStartsWith DelSafeEndsWith '
                    +


'DelSafeStrContains DelSafeIndexOf DelSafeStrReplace DelSafeStrSplit DelSafeStrJoin '
                    +


'DelSafePadLeft DelSafePadRight DelSafeRepeatStr DelSafeStrToFloat DelSafeTryStrToInt '
                    +


'DelSafeTryStrToFloat DelSafeRound DelSafeRandomInt DelSafeRandomFloat DelSafeReadLn '
                    +


    'DelSafeGetEnv DelSafeSetEnv DelSafeHasEnv DelSafeUnsetEnv DelSafeGetCwd DelSafeSetCwd DelSafeGetTempDir DelSafeFileExists DelSafeReadFile DelSafeWriteFile '
                    +


'DelSafeCreateDir DelSafeRemoveDir DelSafeDeleteFile DelSafeDirExists DelSafeFileSize '
                    +


'DelSafeListDir DelSafeCopyFile DelSafeRenameFile DelSafeReadFileBytes DelSafeWriteFileBytes DelSafeBoolToStr DelSafeFloatToStr '
                    +


         'DelSafeJson DelSafeGetNanoseconds DelSafeGetUnixTimestampMs DelSafeGetLocalUtcOffsetSeconds DelSafeSleepMs DelSafeSync DelSafeSocket DelSafeOsRandomBytes DelSafeExecProcess'
    ;

  Var 
    Em: TDelSafeEmitterPascal;
    EmptyTags, EmptyKeys, EmptyVals: TStringList;
  Begin
    Em := TDelSafeEmitterPascal.Create;
    EmptyTags := TStringList.Create;
    EmptyKeys := TStringList.Create;
    EmptyVals := TStringList.Create;
    Try
      Em.Emit('// Code automatically generated by the DelSafe Compiler (delsafec)'
      );
      Em.Emit('// Shared BlaiseVue / Free Pascal / Pas2JS Runtime Unit');
      Em.Emit('unit uDelSafeRuntime;');
      Em.Emit('');
      Em.Emit('{$mode objfpc}{$H+}{$assertions on}');
      Em.Emit('');
      Em.Emit('interface');
      Em.Emit('');
      Em.Emit('uses');
      Em.Emit(

'  SysUtils, Math{$IFNDEF PAS2JS}, Sockets, Process{$IFDEF WINDOWS}, Windows{$ELSE}{$IFDEF UNIX}, BaseUnix, Unix{$ENDIF}{$ENDIF}{$ENDIF};'
      );
      Em.Emit('');
      Em.EmitRuntimeTypeDecls(AllRuntimeRef, EmptyTags, EmptyKeys, EmptyVals,
                              True, False);
      Em.EmitRuntimeHelpersInterface(AllRuntimeRef);
      Em.Emit('implementation');
      Em.Emit('');
      Em.EmitRuntimeHelpersImplementation(AllRuntimeRef);
      Em.Emit('end.');
      Result := Em.FOutput.Text;
    Finally
      EmptyVals.Free;
      EmptyKeys.Free;
      EmptyTags.Free;
      Em.Free;
  End;
End;

Class Function TDelSafeEmitterPascal.GenerateLazarusPackageLpk(Const PkgName: String; UnitFiles: TStrings): string;
Var
  SL: TStringList;
  I: Integer;
  FileNameOnly, UnitNameOnly, CleanPkg: string;
Begin
  CleanPkg := Trim(PkgName);
  If CleanPkg = '' Then CleanPkg := 'DelSafePackage';
  SL := TStringList.Create;
  Try
    SL.Add('<?xml version="1.0" encoding="UTF-8"?>');
    SL.Add('<CONFIG>');
    SL.Add('  <Package Version="5">');
    SL.Add('    <Name Value="' + CleanPkg + '"/>');
    SL.Add('    <Type Value="RunAndDesignTime"/>');
    SL.Add('    <CompilerOptions>');
    SL.Add('      <Version Value="11"/>');
    SL.Add('      <PathDelim Value="\"/>');
    SL.Add('      <SearchPaths>');
    SL.Add('        <IncludeFiles Value="$(PkgOutDir)"/>');
    SL.Add('        <UnitOutputDirectory Value="lib\$(TargetCPU)-$(TargetOS)"/>');
    SL.Add('      </SearchPaths>');
    SL.Add('      <Parsing>');
    SL.Add('        <SyntaxOptions>');
    SL.Add('          <SyntaxMode Value="ObjFPC"/>');
    SL.Add('          <CStyleOperator Value="False"/>');
    SL.Add('          <UseAnsiStrings Value="True"/>');
    SL.Add('        </SyntaxOptions>');
    SL.Add('      </Parsing>');
    SL.Add('      <Other>');
    SL.Add('        <CustomOptions Value="-MObjFPC -Sh"/>');
    SL.Add('      </Other>');
    SL.Add('    </CompilerOptions>');
    SL.Add('    <Files>');
    If Assigned(UnitFiles) Then
      For I := 0 To UnitFiles.Count - 1 Do
        Begin
          FileNameOnly := ExtractFileName(Trim(UnitFiles[I]));
          If FileNameOnly = '' Then Continue;
          UnitNameOnly := ChangeFileExt(FileNameOnly, '');
          SL.Add('      <Item>');
          SL.Add('        <Filename Value="' + FileNameOnly + '"/>');
          SL.Add('        <UnitName Value="' + UnitNameOnly + '"/>');
          SL.Add('      </Item>');
        End;
    SL.Add('    </Files>');
    SL.Add('    <RequiredPkgs>');
    SL.Add('      <Item>');
    SL.Add('        <PackageName Value="FCL"/>');
    SL.Add('      </Item>');
    SL.Add('    </RequiredPkgs>');
    SL.Add('    <UsageOptions>');
    SL.Add('      <UnitPath Value="$(PkgOutDir)"/>');
    SL.Add('    </UsageOptions>');
    SL.Add('  </Package>');
    SL.Add('</CONFIG>');
    Result := SL.Text;
  Finally
    SL.Free;
  End;
End;

End.
