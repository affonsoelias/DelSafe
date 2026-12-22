unit uDelSafeAST;

{$mode objfpc}{$H+}

// =============================================================================
// uDelSafeAST — Abstract Syntax Tree (AST) Node Definitions
// -----------------------------------------------------------------------------
// Purpose:        Defines all AST node classes (expressions, statements, types,
//                 bitfield records, routines, and modules) plus CloneASTNode.
// Inputs/Outputs: Constructed by parser/derives and rewritten by lowering.
// Used by:        Every compiler stage from uDelSafeParser through backends.
// Docs:           docs/compiler-guide/02_FRONTEND_LEXER_AST.md
// =============================================================================

interface

uses
  SysUtils, Classes;

type
  TOwnershipKind = (owNone, owTake, owBorrow, owMutBorrow, owOut);

  // Base class for all AST nodes
  TASTNode = class
  public
    Line: Integer;
    Col: Integer;
    EndLine: Integer;
    IsPublic: Boolean;
    HasExplicitVis: Boolean;
    SourceModule: string;
    constructor Create(ALine, ACol: Integer);
    function Dump(Indent: Integer = 0): string; virtual; abstract;
  end;

  // Typed node list with automatic memory management on Free
  TASTNodeList = class
  private
    FItems: TFPList;
    function GetCount: Integer;
    function GetItem(Index: Integer): TASTNode;
    procedure SetItem(Index: Integer; Node: TASTNode);
  public
    constructor Create;
    destructor Destroy; override;
    procedure Add(Node: TASTNode);
    procedure Insert(Index: Integer; Node: TASTNode);
    procedure Delete(Index: Integer);
    function Extract(Node: TASTNode): TASTNode;
    function ExtractIndex(Index: Integer): TASTNode;
    property Count: Integer read GetCount;
    property Items[Index: Integer]: TASTNode read GetItem write SetItem; default;
  end;

  // --- Expressions ---
  TASTExpr = class(TASTNode);

  TASTLiteralKind = (lkInt, lkFloat, lkString, lkChar, lkBool, lkNil);

  TASTLiteralExpr = class(TASTExpr)
  public
    Kind: TASTLiteralKind;
    Value: string;
    constructor Create(ALine, ACol: Integer; AKind: TASTLiteralKind; const AVal: string);
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTIdentifierExpr = class(TASTExpr)
  public
    Name: string;
    ResolvedMonadType: string;
    IsFnValueRef: Boolean;
    ResolvedFnType: string;
    constructor Create(ALine, ACol: Integer; const AName: string);
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTMemberAccessExpr = class(TASTExpr)
  public
    Target: TASTExpr;
    Member: string;
    constructor Create(ALine, ACol: Integer; ATarget: TASTExpr; const AMember: string);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTBinaryExpr = class(TASTExpr)
  public
    Left: TASTExpr;
    Op: string;
    Right: TASTExpr;
    IsParenthesized: Boolean;
    constructor Create(ALine, ACol: Integer; ALeft: TASTExpr; const AOp: string; ARight: TASTExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTUnaryExpr = class(TASTExpr)
  public
    Op: string;
    Expr: TASTExpr;
    ResolvedType: string;
    ResolvedMonadType: string;
    constructor Create(ALine, ACol: Integer; const AOp: string; AExpr: TASTExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTCastExpr = class(TASTExpr)
  public
    Expr: TASTExpr;
    TargetType: string;
    constructor Create(ALine, ACol: Integer; AExpr: TASTExpr; const ATargetType: string);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTAwaitExpr = class(TASTExpr)
  public
    Expr: TASTExpr;
    ResolvedInnerType: string;
    constructor Create(ALine, ACol: Integer; AExpr: TASTExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTSpawnExpr = class(TASTExpr)
  public
    CallExpr: TASTExpr;
    SpawnId: Integer;
    ResolvedTaskType: string;
    InnerReturnType: string;
    CaptureNames: TStringList;
    CaptureTypes: TStringList;
    CaptureByRef: TStringList;
    CaptureExprs: TFPList;
    constructor Create(ALine, ACol: Integer; ACallExpr: TASTExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTCallArg = class(TASTNode)
  public
    FieldName: string;
    Ownership: TOwnershipKind;
    Expr: TASTExpr;
    constructor Create(ALine, ACol: Integer; AOwnership: TOwnershipKind; AExpr: TASTExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTCallExpr = class(TASTExpr)
  public
    Callee: string;
    CalleeExpr: TASTExpr;
    IsIndirectCall: Boolean;
    IndirectFnType: string;
    IsQualified: Boolean;
    PascalQualifier: string;
    IsPascalClassCall: Boolean;
    IsPascalMethodCall: Boolean;
    GenericArgs: TStringList;
    ResolvedMonadType: string;
    Args: TASTNodeList; // list of TASTCallArg
    constructor Create(ALine, ACol: Integer; const ACallee: string);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTIndexExpr = class(TASTExpr)
  public
    Target: TASTExpr;
    Indices: TASTNodeList; // list of TASTExpr
    constructor Create(ALine, ACol: Integer; ATarget: TASTExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTSetLiteralExpr = class(TASTExpr)
  public
    Elements: TASTNodeList; // list of TASTExpr
    constructor Create(ALine, ACol: Integer);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTMapLiteralExpr = class(TASTExpr)
  public
    Keys: TASTNodeList;   // list of TASTExpr
    Values: TASTNodeList; // list of TASTExpr
    constructor Create(ALine, ACol: Integer);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTIfExpr = class(TASTExpr)
  public
    Condition: TASTExpr;
    ThenExpr: TASTExpr;
    ElseExpr: TASTExpr;
    ResolvedType: string;
    constructor Create(ALine, ACol: Integer; ACond, AThen, AElse: TASTExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTMatchExpr = class(TASTExpr)
  public
    Expr: TASTExpr;
    Cases: TASTNodeList; // TASTMatchCase
    ResolvedType: string;
    constructor Create(ALine, ACol: Integer; AExpr: TASTExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTTupleLiteralExpr = class(TASTExpr)
  public
    Elements: TASTNodeList; // TASTExpr
    ResolvedType: string;
    constructor Create(ALine, ACol: Integer);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTRecordWithExpr = class(TASTExpr)
  public
    BaseExpr: TASTExpr;
    FieldNames: TStringList;
    FieldExprs: TASTNodeList; // TASTExpr
    ResolvedType: string;
    constructor Create(ALine, ACol: Integer; ABaseExpr: TASTExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTLambdaExpr = class(TASTExpr)
  public
    LambdaId: Integer;
    Params: TASTNodeList;      // TASTParam
    ReturnType: string;
    BodyExpr: TASTExpr;
    BodyStmts: TASTNodeList;   // TASTStmt
    CaptureNames: TStringList;
    CaptureTypes: TStringList;
    ResolvedFnType: string;
    constructor Create(ALine, ACol: Integer);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  // --- Statements ---
  TASTStmt = class(TASTNode);

  TASTAssignStmt = class(TASTStmt)
  public
    Target: TASTExpr;
    Expr: TASTExpr;
    constructor Create(ALine, ACol: Integer; ATarget, AExpr: TASTExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTCallStmt = class(TASTStmt)
  public
    CallExpr: TASTCallExpr;
    constructor Create(ALine, ACol: Integer; ACall: TASTCallExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTIfStmt = class(TASTStmt)
  public
    Condition: TASTExpr;
    ThenBranch: TASTNodeList; // TASTStmt
    ElseBranch: TASTNodeList; // TASTStmt
    constructor Create(ALine, ACol: Integer; ACond: TASTExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTWhileStmt = class(TASTStmt)
  public
    Condition: TASTExpr;
    Body: TASTNodeList;
    constructor Create(ALine, ACol: Integer; ACond: TASTExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTForStmt = class(TASTStmt)
  public
    VarName: string;
    ValVarName: string;
    StartExpr: TASTExpr;
    EndExpr: TASTExpr;
    CollectionExpr: TASTExpr;
    ResolvedCollType: string;
    ResolvedElemType: string;
    IsDownTo: Boolean;
    Body: TASTNodeList;
    constructor Create(ALine, ACol: Integer; const AVarName: string; AStart, AEnd: TASTExpr; AIsDownTo: Boolean = False);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTRepeatStmt = class(TASTStmt)
  public
    Condition: TASTExpr;
    Body: TASTNodeList;
    constructor Create(ALine, ACol: Integer; ACond: TASTExpr = nil);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTBreakStmt = class(TASTStmt)
  public
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTContinueStmt = class(TASTStmt)
  public
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTPattern = class(TASTNode)
  public
    Value: string;
    SubPattern: string;
    IsLet: Boolean;
    Items: TStringList;
    Bindings: TStringList; // Multi-field payload destructuring bindings (e.g. w, h)
    constructor Create(ALine, ACol: Integer; const AValue: string; const ASub: string = ''; AIsLet: Boolean = False);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTMatchCase = class(TASTNode)
  public
    Pattern: TASTPattern;
    Guard: TASTExpr;
    ValueExpr: TASTExpr;
    Body: TASTNodeList; // TASTStmt
    constructor Create(ALine, ACol: Integer; APattern: TASTPattern);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTMatchStmt = class(TASTStmt)
  public
    Expr: TASTExpr;
    Cases: TASTNodeList; // TASTMatchCase
    constructor Create(ALine, ACol: Integer; AExpr: TASTExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTReturnStmt = class(TASTStmt)
  public
    Expr: TASTExpr;
    constructor Create(ALine, ACol: Integer; AExpr: TASTExpr = nil);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTAsmStmt = class(TASTStmt)
  public
    AsmCode: string;
    constructor Create(ALine, ACol: Integer; const ACode: string);
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTDeferStmt = class(TASTStmt)
  public
    Stmt: TASTStmt;
    IsErrDefer: Boolean;
    constructor Create(ALine, ACol: Integer; AStmt: TASTStmt; AIsErrDefer: Boolean = False);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTYieldStmt = class(TASTStmt)
  public
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTExprStmt = class(TASTStmt)
  public
    Expr: TASTExpr;
    constructor Create(ALine, ACol: Integer; AExpr: TASTExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTTryStmt = class(TASTStmt)
  public
    TryBody: TASTNodeList;
    ExceptBody: TASTNodeList;
    constructor Create(ALine, ACol: Integer);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTRaiseStmt = class(TASTStmt)
  public
    Expr: TASTExpr;
    constructor Create(ALine, ACol: Integer; AExpr: TASTExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTUnsafeStmt = class(TASTStmt)
  public
    Body: TASTNodeList;
    constructor Create(ALine, ACol: Integer);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTVarDeclStmt = class(TASTStmt)
  public
    Decls: TASTNodeList; // TASTVarDecl
    constructor Create(ALine, ACol: Integer);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  // --- Constant, Variable, and Type Declarations ---
  TASTConstDecl = class(TASTNode)
  public
    Name: string;
    TypeName: string;
    DeclaredType: string;
    ValueExpr: TASTExpr;
    DocComment: string;
    CfgCondition: string;
    constructor Create(ALine, ACol: Integer; const AName, ATypeName: string; AVal: TASTExpr);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTVarDecl = class(TASTNode)
  public
    Name: string;
    TypeName: string;
    HasExplicitType: Boolean;
    InitialExpr: TASTExpr;
    IsMutable: Boolean;
    SkipAutoDrop: Boolean;
    ExpectedTupleArity: Integer;
    AlignBytes: Integer;
    SectionName: string;
    IsUninit: Boolean;
    constructor Create(ALine, ACol: Integer; const AName, ATypeName: string; AInit: TASTExpr = nil; AMut: Boolean = True);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTRecordField = class(TASTNode)
  public
    Name: string;
    TypeName: string;
    DocComment: string;
    BitWidth: Integer;
    constructor Create(ALine, ACol: Integer; const AName, AType: string; ABitWidth: Integer = 0);
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTRecordDecl = class(TASTNode)
  public
    Name: string;
    DocComment: string;
    Fields: TASTNodeList; // TASTRecordField
    Derives: TStringList;
    GenericParams: TStringList;
    TemplateName: string;
    ConcreteGenericArgs: TStringList;
    CfgCondition: string;
    IsPacked: Boolean;
    HasBitfields: Boolean;
    IsUnion: Boolean;
    IsReprC: Boolean;
    IsMustUse: Boolean;
    MustUseReason: string;
    AlignBytes: Integer;
    constructor Create(ALine, ACol: Integer; const AName: string);
    destructor Destroy; override;
    function HasDerive(const ADerive: string): Boolean;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTEnumVariant = class(TASTNode)
  public
    Name: string;
    DocComment: string;
    Fields: TASTNodeList; // TASTRecordField (optional payload)
    constructor Create(ALine, ACol: Integer; const AName: string);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTEnumDecl = class(TASTNode)
  public
    Name: string;
    DocComment: string;
    Variants: TASTNodeList; // TASTEnumVariant
    Derives: TStringList;
    CfgCondition: string;
    IsMustUse: Boolean;
    MustUseReason: string;
    constructor Create(ALine, ACol: Integer; const AName: string);
    destructor Destroy; override;
    function HasDerive(const ADerive: string): Boolean;
    function HasPayload: Boolean;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTArrayDecl = class(TASTNode)
  public
    Name: string;
    ElemType: string;
    Dims: TStringList;
    DocComment: string;
    CfgCondition: string;
    constructor Create(ALine, ACol: Integer; const AName, AElemType: string);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTSetDecl = class(TASTNode)
  public
    Name: string;
    ElemType: string;
    Variants: TASTNodeList; // TASTEnumVariant
    DocComment: string;
    CfgCondition: string;
    constructor Create(ALine, ACol: Integer; const AName: string; const AElemType: string = '');
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTSubrangeDecl = class(TASTNode)
  public
    Name: string;
    LowBound: string;
    HighBound: string;
    BaseType: string;
    DocComment: string;
    CfgCondition: string;
    constructor Create(ALine, ACol: Integer; const AName, ALow, AHigh, ABase: string);
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTMapDecl = class(TASTNode)
  public
    Name: string;
    KeyType: string;
    ValType: string;
    DocComment: string;
    CfgCondition: string;
    constructor Create(ALine, ACol: Integer; const AName, AKeyType, AValType: string);
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTTypeAliasDecl = class(TASTNode)
  public
    Name: string;
    TargetType: string;
    DocComment: string;
    CfgCondition: string;
    IsDistinct: Boolean;
    IsMustUse: Boolean;
    MustUseReason: string;
    constructor Create(ALine, ACol: Integer; const AName, ATargetType: string);
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTParam = class(TASTNode)
  public
    Name: string;
    TypeName: string;
    Ownership: TOwnershipKind;
    constructor Create(ALine, ACol: Integer; const AName, AType: string; AOwnership: TOwnershipKind);
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTFunction = class(TASTNode)
  public
    Name: string;
    GenericParam: string;      // Generic parameter (e.g., 'T')
    TraitBound: string;        // Trait bound (e.g., 'Printable')
    GenericParams: TStringList;
    TraitBounds: TStringList;
    OriginalName: string;      // Original method name (e.g., 'ToString')
    IsProcedure: Boolean;      // True for procedure (no return), False for function
    IsInterfaceDecl: Boolean;  // True for header declared in the interface section
    Params: TASTNodeList;      // TASTParam
    ReturnType: string;
    Requires: TASTNodeList;    // TASTExpr
    Ensures: TASTNodeList;     // TASTExpr
    LocalVars: TASTNodeList;   // TASTVarDecl
    Body: TASTNodeList;        // TASTStmt
    IsExtern: Boolean;
    IsAsync: Boolean;
    IsExport: Boolean;
    IsCdecl: Boolean;
    IsConstructor: Boolean;
    IsVariadic: Boolean;
    IsNoReturn: Boolean;
    IsNaked: Boolean;
    InlineMode: string;        // 'always', 'never', ''
    IsCold: Boolean;
    IsMustUse: Boolean;
    MustUseReason: string;
    AlignBytes: Integer;
    SectionName: string;
    LinkName: string;
    CfgCondition: string;
    LintAllows: TStringList;
    ExternAbi: string;
    ExternLib: string;
    ExportAbi: string;
    DocComment: string;
    constructor Create(ALine, ACol: Integer; const AName, AReturnType: string);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTTraitDecl = class(TASTNode)
  public
    Name: string;
    DocComment: string;
    Methods: TASTNodeList;      // TASTFunction (signatures)
    constructor Create(ALine, ACol: Integer; const AName: string);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTImplDecl = class(TASTNode)
  public
    TraitName: string;
    TargetTypeName: string;
    Methods: TASTNodeList;      // TASTFunction (concrete implementations)
    constructor Create(ALine, ACol: Integer; const ATraitName, ATargetTypeName: string);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTExternClassDecl = class(TASTNode)
  public
    Name: string;
    PascalUnitName: string;
    CfgCondition: string;
    DocComment: string;
    Methods: TASTNodeList; // list of TASTFunction
    constructor Create(ALine, ACol: Integer; const AName, AUnitName: string);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTProgramBlock = class(TASTNode)
  public
    Name: string;
    LocalVars: TASTNodeList;   // TASTVarDecl
    Body: TASTNodeList;        // TASTStmt
    constructor Create(ALine, ACol: Integer; const AName: string);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

  TASTModule = class(TASTNode)
  public
    Name: string;
    DocComment: string;
    HasExplicitPub: Boolean;
    IsUnit: Boolean;
    Imports: TStringList;
    TransitiveImports: TStringList;
    ImportAliases: TStringList;
    PascalImports: TStringList;
    PascalImportAliases: TStringList;
    PascalImportCfgs: TStringList;
    PascalImportLines: TStringList;
    CImports: TStringList;
    LinkDirectives: TStringList;
    LintAllows: TStringList;
    SourceFile: string;
    ModuleFiles: TStringList;
    Constants: TASTNodeList;   // TASTConstDecl
    ModuleVars: TASTNodeList;  // Module/unit-level TASTVarDecl
    Types: TASTNodeList;       // TASTRecordDecl, TASTEnumDecl
    ExternClasses: TASTNodeList; // TASTExternClassDecl
    Traits: TASTNodeList;      // TASTTraitDecl
    Impls: TASTNodeList;       // TASTImplDecl
    Functions: TASTNodeList;   // TASTFunction
    InitBody: TASTNodeList;    // Initialization TASTStmt (Units)
    FiniBody: TASTNodeList;    // Finalization TASTStmt (Units)
    InitProcs: TStringList;    // _delsafe_init_<Unit> procedures to call at the start of Main
    FiniProcs: TStringList;    // _delsafe_fini_<Unit> procedures to call at the end of Main
    ProgramBlock: TASTProgramBlock;
    constructor Create(ALine, ACol: Integer; const AName: string);
    destructor Destroy; override;
    function Dump(Indent: Integer = 0): string; override;
  end;

function OwnershipToString(O: TOwnershipKind): string;
function MakeIndent(Level: Integer): string;
function CloneASTNode(Node: TASTNode): TASTNode;

implementation

function OwnershipToString(O: TOwnershipKind): string;
begin
  case O of
    owTake: Result := 'take ';
    owBorrow: Result := 'borrow ';
    owMutBorrow: Result := 'mut borrow ';
    owOut: Result := 'out ';
  else
    Result := '';
  end;
end;

function MakeIndent(Level: Integer): string;
begin
  Result := StringOfChar(' ', Level * 2);
end;

{ TASTNode }

constructor TASTNode.Create(ALine, ACol: Integer);
begin
  inherited Create;
  Line := ALine;
  Col := ACol;
  EndLine := ALine;
  IsPublic := True;
  HasExplicitVis := False;
  SourceModule := '';
end;

{ TASTNodeList }

constructor TASTNodeList.Create;
begin
  inherited Create;
  FItems := TFPList.Create;
end;

destructor TASTNodeList.Destroy;
var
  I: Integer;
begin
  for I := 0 to FItems.Count - 1 do
    TASTNode(FItems[I]).Free;
  FItems.Free;
  inherited Destroy;
end;

procedure TASTNodeList.Add(Node: TASTNode);
begin
  FItems.Add(Node);
end;

procedure TASTNodeList.Insert(Index: Integer; Node: TASTNode);
begin
  FItems.Insert(Index, Node);
end;

function TASTNodeList.Extract(Node: TASTNode): TASTNode;
begin
  Result := TASTNode(FItems.Extract(Node));
end;

function TASTNodeList.GetCount: Integer;
begin
  Result := FItems.Count;
end;

function TASTNodeList.GetItem(Index: Integer): TASTNode;
begin
  Result := TASTNode(FItems[Index]);
end;

procedure TASTNodeList.SetItem(Index: Integer; Node: TASTNode);
begin
  if (Index >= 0) and (Index < FItems.Count) then
  begin
    if TASTNode(FItems[Index]) <> Node then
    begin
      TASTNode(FItems[Index]).Free;
      FItems[Index] := Node;
    end;
  end;
end;

procedure TASTNodeList.Delete(Index: Integer);
begin
  if (Index >= 0) and (Index < FItems.Count) then
  begin
    TASTNode(FItems[Index]).Free;
    FItems.Delete(Index);
  end;
end;

function TASTNodeList.ExtractIndex(Index: Integer): TASTNode;
begin
  if (Index >= 0) and (Index < FItems.Count) then
  begin
    Result := TASTNode(FItems[Index]);
    FItems.Delete(Index);
  end
  else
    Result := nil;
end;

{ TASTLiteralExpr }

constructor TASTLiteralExpr.Create(ALine, ACol: Integer; AKind: TASTLiteralKind; const AVal: string);
begin
  inherited Create(ALine, ACol);
  Kind := AKind;
  Value := AVal;
end;

function TASTLiteralExpr.Dump(Indent: Integer): string;
begin
  case Kind of
    lkString: Result := MakeIndent(Indent) + Format('String Literal: "%s"', [Value]);
    lkChar:   Result := MakeIndent(Indent) + Format('Char Literal: ''%s''', [Value]);
    lkInt:    Result := MakeIndent(Indent) + Format('Int Literal: %s', [Value]);
    lkFloat:  Result := MakeIndent(Indent) + Format('Float Literal: %s', [Value]);
    lkBool:   Result := MakeIndent(Indent) + Format('Bool Literal: %s', [Value]);
    lkNil:    Result := MakeIndent(Indent) + 'Nil Literal: nil';
  end;
end;

{ TASTIdentifierExpr }

constructor TASTIdentifierExpr.Create(ALine, ACol: Integer; const AName: string);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  ResolvedMonadType := '';
  IsFnValueRef := False;
  ResolvedFnType := '';
end;

function TASTIdentifierExpr.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + Format('Identifier: %s', [Name]);
end;

{ TASTMemberAccessExpr }

constructor TASTMemberAccessExpr.Create(ALine, ACol: Integer; ATarget: TASTExpr; const AMember: string);
begin
  inherited Create(ALine, ACol);
  Target := ATarget;
  Member := AMember;
end;

destructor TASTMemberAccessExpr.Destroy;
begin
  Target.Free;
  inherited Destroy;
end;

function TASTMemberAccessExpr.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + Format('Member Access: .%s' + LineEnding, [Member]) +
            Target.Dump(Indent + 1);
end;

{ TASTBinaryExpr }

constructor TASTBinaryExpr.Create(ALine, ACol: Integer; ALeft: TASTExpr; const AOp: string; ARight: TASTExpr);
begin
  inherited Create(ALine, ACol);
  Left := ALeft;
  Op := AOp;
  Right := ARight;
  IsParenthesized := False;
end;

destructor TASTBinaryExpr.Destroy;
begin
  Left.Free;
  Right.Free;
  inherited Destroy;
end;

function TASTBinaryExpr.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + Format('Binary Operation (%s):' + LineEnding, [Op]) +
            Left.Dump(Indent + 1) + LineEnding +
            Right.Dump(Indent + 1);
end;

{ TASTUnaryExpr }

constructor TASTUnaryExpr.Create(ALine, ACol: Integer; const AOp: string; AExpr: TASTExpr);
begin
  inherited Create(ALine, ACol);
  Op := AOp;
  Expr := AExpr;
  ResolvedType := '';
  ResolvedMonadType := '';
end;

destructor TASTUnaryExpr.Destroy;
begin
  Expr.Free;
  inherited Destroy;
end;

function TASTUnaryExpr.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + Format('Unary Operation (%s):' + LineEnding, [Op]) +
            Expr.Dump(Indent + 1);
end;

{ TASTCastExpr }

constructor TASTCastExpr.Create(ALine, ACol: Integer; AExpr: TASTExpr; const ATargetType: string);
begin
  inherited Create(ALine, ACol);
  Expr := AExpr;
  TargetType := ATargetType;
end;

destructor TASTCastExpr.Destroy;
begin
  Expr.Free;
  inherited Destroy;
end;

function TASTCastExpr.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + Format('Cast (as %s):' + LineEnding, [TargetType]) +
            Expr.Dump(Indent + 1);
end;

{ TASTAwaitExpr }

constructor TASTAwaitExpr.Create(ALine, ACol: Integer; AExpr: TASTExpr);
begin
  inherited Create(ALine, ACol);
  Expr := AExpr;
  ResolvedInnerType := '';
end;

destructor TASTAwaitExpr.Destroy;
begin
  Expr.Free;
  inherited Destroy;
end;

function TASTAwaitExpr.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + 'Await:' + LineEnding + Expr.Dump(Indent + 1);
end;

{ TASTSpawnExpr }

constructor TASTSpawnExpr.Create(ALine, ACol: Integer; ACallExpr: TASTExpr);
begin
  inherited Create(ALine, ACol);
  CallExpr := ACallExpr;
  SpawnId := 0;
  ResolvedTaskType := '';
  InnerReturnType := '';
  CaptureNames := TStringList.Create;
  CaptureTypes := TStringList.Create;
  CaptureByRef := TStringList.Create;
  CaptureExprs := TFPList.Create;
end;

destructor TASTSpawnExpr.Destroy;
var
  I: Integer;
begin
  for I := 0 to CaptureExprs.Count - 1 do
    if Assigned(CaptureExprs[I]) then
      TASTExpr(CaptureExprs[I]).Free;
  CaptureExprs.Free;
  CaptureByRef.Free;
  CaptureTypes.Free;
  CaptureNames.Free;
  CallExpr.Free;
  inherited Destroy;
end;

function TASTSpawnExpr.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + 'Spawn:' + LineEnding + CallExpr.Dump(Indent + 1);
end;

{ TASTCallArg }

constructor TASTCallArg.Create(ALine, ACol: Integer; AOwnership: TOwnershipKind; AExpr: TASTExpr);
begin
  inherited Create(ALine, ACol);
  FieldName := '';
  Ownership := AOwnership;
  Expr := AExpr;
end;

destructor TASTCallArg.Destroy;
begin
  Expr.Free;
  inherited Destroy;
end;

function TASTCallArg.Dump(Indent: Integer): string;
begin
  if FieldName <> '' then
    Result := MakeIndent(Indent) + Format('Argument [%s] (%s):' + LineEnding, [Trim(OwnershipToString(Ownership)), FieldName]) +
              Expr.Dump(Indent + 1)
  else
    Result := MakeIndent(Indent) + Format('Argument [%s]:' + LineEnding, [Trim(OwnershipToString(Ownership))]) +
              Expr.Dump(Indent + 1);
end;

{ TASTCallExpr }

constructor TASTCallExpr.Create(ALine, ACol: Integer; const ACallee: string);
begin
  inherited Create(ALine, ACol);
  Callee := ACallee;
  CalleeExpr := nil;
  IsIndirectCall := False;
  IndirectFnType := '';
  IsQualified := False;
  PascalQualifier := '';
  IsPascalClassCall := False;
  IsPascalMethodCall := False;
  GenericArgs := TStringList.Create;
  ResolvedMonadType := '';
  Args := TASTNodeList.Create;
end;

destructor TASTCallExpr.Destroy;
begin
  CalleeExpr.Free;
  GenericArgs.Free;
  Args.Free;
  inherited Destroy;
end;

function TASTCallExpr.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + Format('Function Call: %s()', [Callee]);
  if Args.Count > 0 then
  begin
    Result := Result + LineEnding;
    for I := 0 to Args.Count - 1 do
    begin
      Result := Result + Args[I].Dump(Indent + 1);
      if I < Args.Count - 1 then
        Result := Result + LineEnding;
    end;
  end;
end;

{ TASTIndexExpr }

constructor TASTIndexExpr.Create(ALine, ACol: Integer; ATarget: TASTExpr);
begin
  inherited Create(ALine, ACol);
  Target := ATarget;
  Indices := TASTNodeList.Create;
end;

destructor TASTIndexExpr.Destroy;
begin
  Target.Free;
  Indices.Free;
  inherited Destroy;
end;

function TASTIndexExpr.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + 'Array Index: Target =' + LineEnding +
            Target.Dump(Indent + 1) + LineEnding +
            MakeIndent(Indent) + 'Indices:';
  for I := 0 to Indices.Count - 1 do
    Result := Result + LineEnding + Indices[I].Dump(Indent + 1);
end;

{ TASTSetLiteralExpr }

constructor TASTSetLiteralExpr.Create(ALine, ACol: Integer);
begin
  inherited Create(ALine, ACol);
  Elements := TASTNodeList.Create;
end;

destructor TASTSetLiteralExpr.Destroy;
begin
  Elements.Free;
  inherited Destroy;
end;

function TASTSetLiteralExpr.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + 'Set Literal: [';
  for I := 0 to Elements.Count - 1 do
  begin
    if I > 0 then Result := Result + ', ';
    Result := Result + Elements[I].Dump(0);
  end;
  Result := Result + ']';
end;

{ TASTMapLiteralExpr }

constructor TASTMapLiteralExpr.Create(ALine, ACol: Integer);
begin
  inherited Create(ALine, ACol);
  Keys := TASTNodeList.Create;
  Values := TASTNodeList.Create;
end;

destructor TASTMapLiteralExpr.Destroy;
begin
  Keys.Free;
  Values.Free;
  inherited Destroy;
end;

function TASTMapLiteralExpr.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + 'Map Literal: [';
  for I := 0 to Keys.Count - 1 do
  begin
    if I > 0 then Result := Result + ', ';
    Result := Result + Keys[I].Dump(0) + ': ' + Values[I].Dump(0);
  end;
  Result := Result + ']';
end;

{ TASTIfExpr }

constructor TASTIfExpr.Create(ALine, ACol: Integer; ACond, AThen, AElse: TASTExpr);
begin
  inherited Create(ALine, ACol);
  Condition := ACond;
  ThenExpr := AThen;
  ElseExpr := AElse;
  ResolvedType := '';
end;

destructor TASTIfExpr.Destroy;
begin
  Condition.Free;
  ThenExpr.Free;
  ElseExpr.Free;
  inherited Destroy;
end;

function TASTIfExpr.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + 'Conditional Expression (if..then..else):' + LineEnding +
            Condition.Dump(Indent + 1) + LineEnding +
            ThenExpr.Dump(Indent + 1) + LineEnding +
            ElseExpr.Dump(Indent + 1);
end;

{ TASTMatchExpr }

constructor TASTMatchExpr.Create(ALine, ACol: Integer; AExpr: TASTExpr);
begin
  inherited Create(ALine, ACol);
  Expr := AExpr;
  Cases := TASTNodeList.Create;
  ResolvedType := '';
end;

destructor TASTMatchExpr.Destroy;
begin
  Expr.Free;
  Cases.Free;
  inherited Destroy;
end;

function TASTMatchExpr.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + 'Match Expression:' + LineEnding + Expr.Dump(Indent + 1);
  for I := 0 to Cases.Count - 1 do
    Result := Result + LineEnding + Cases[I].Dump(Indent + 1);
end;

{ TASTTupleLiteralExpr }

constructor TASTTupleLiteralExpr.Create(ALine, ACol: Integer);
begin
  inherited Create(ALine, ACol);
  Elements := TASTNodeList.Create;
  ResolvedType := '';
end;

destructor TASTTupleLiteralExpr.Destroy;
begin
  Elements.Free;
  inherited Destroy;
end;

function TASTTupleLiteralExpr.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + 'Tuple Literal: (';
  for I := 0 to Elements.Count - 1 do
  begin
    if I > 0 then Result := Result + ', ';
    Result := Result + Elements[I].Dump(0);
  end;
  Result := Result + ')';
end;

{ TASTLambdaExpr }

constructor TASTLambdaExpr.Create(ALine, ACol: Integer);
begin
  inherited Create(ALine, ACol);
  LambdaId := 0;
  Params := TASTNodeList.Create;
  ReturnType := '';
  BodyExpr := nil;
  BodyStmts := TASTNodeList.Create;
  CaptureNames := TStringList.Create;
  CaptureTypes := TStringList.Create;
  ResolvedFnType := '';
end;

destructor TASTLambdaExpr.Destroy;
begin
  Params.Free;
  BodyExpr.Free;
  BodyStmts.Free;
  CaptureNames.Free;
  CaptureTypes.Free;
  inherited Destroy;
end;

function TASTLambdaExpr.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + Format('Lambda (%d params):', [Params.Count]);
  if Assigned(BodyExpr) then
    Result := Result + LineEnding + BodyExpr.Dump(Indent + 1)
  else
    for I := 0 to BodyStmts.Count - 1 do
      Result := Result + LineEnding + BodyStmts[I].Dump(Indent + 1);
end;

{ TASTRecordWithExpr }

constructor TASTRecordWithExpr.Create(ALine, ACol: Integer; ABaseExpr: TASTExpr);
begin
  inherited Create(ALine, ACol);
  BaseExpr := ABaseExpr;
  FieldNames := TStringList.Create;
  FieldExprs := TASTNodeList.Create;
  ResolvedType := '';
end;

destructor TASTRecordWithExpr.Destroy;
begin
  BaseExpr.Free;
  FieldNames.Free;
  FieldExprs.Free;
  inherited Destroy;
end;

function TASTRecordWithExpr.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + 'RecordWith:';
  if Assigned(BaseExpr) then
    Result := Result + LineEnding + BaseExpr.Dump(Indent + 1);
  for I := 0 to FieldNames.Count - 1 do
    if I < FieldExprs.Count then
      Result := Result + LineEnding + MakeIndent(Indent + 1) + FieldNames[I] + ':' + LineEnding + FieldExprs[I].Dump(Indent + 2);
end;

{ TASTAssignStmt }

constructor TASTAssignStmt.Create(ALine, ACol: Integer; ATarget, AExpr: TASTExpr);
begin
  inherited Create(ALine, ACol);
  Target := ATarget;
  Expr := AExpr;
end;

destructor TASTAssignStmt.Destroy;
begin
  Target.Free;
  Expr.Free;
  inherited Destroy;
end;

function TASTAssignStmt.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + 'Assignment :=' + LineEnding +
            Target.Dump(Indent + 1) + LineEnding +
            Expr.Dump(Indent + 1);
end;

{ TASTCallStmt }

constructor TASTCallStmt.Create(ALine, ACol: Integer; ACall: TASTCallExpr);
begin
  inherited Create(ALine, ACol);
  CallExpr := ACall;
end;

destructor TASTCallStmt.Destroy;
begin
  CallExpr.Free;
  inherited Destroy;
end;

function TASTCallStmt.Dump(Indent: Integer): string;
begin
  Result := CallExpr.Dump(Indent);
end;

{ TASTYieldStmt }

function TASTYieldStmt.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + 'YieldStmt';
end;

{ TASTExprStmt }

constructor TASTExprStmt.Create(ALine, ACol: Integer; AExpr: TASTExpr);
begin
  inherited Create(ALine, ACol);
  Expr := AExpr;
end;

destructor TASTExprStmt.Destroy;
begin
  Expr.Free;
  inherited Destroy;
end;

function TASTExprStmt.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + 'ExprStmt:' + LineEnding + Expr.Dump(Indent + 1);
end;

{ TASTIfStmt }

constructor TASTIfStmt.Create(ALine, ACol: Integer; ACond: TASTExpr);
begin
  inherited Create(ALine, ACol);
  Condition := ACond;
  ThenBranch := TASTNodeList.Create;
  ElseBranch := TASTNodeList.Create;
end;

destructor TASTIfStmt.Destroy;
begin
  Condition.Free;
  ThenBranch.Free;
  ElseBranch.Free;
  inherited Destroy;
end;

function TASTIfStmt.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + 'If:' + LineEnding +
            Condition.Dump(Indent + 1) + LineEnding +
            MakeIndent(Indent) + 'Then:';
  for I := 0 to ThenBranch.Count - 1 do
    Result := Result + LineEnding + ThenBranch[I].Dump(Indent + 1);

  if ElseBranch.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent) + 'Else:';
    for I := 0 to ElseBranch.Count - 1 do
      Result := Result + LineEnding + ElseBranch[I].Dump(Indent + 1);
  end;
end;

{ TASTWhileStmt }

constructor TASTWhileStmt.Create(ALine, ACol: Integer; ACond: TASTExpr);
begin
  inherited Create(ALine, ACol);
  Condition := ACond;
  Body := TASTNodeList.Create;
end;

destructor TASTWhileStmt.Destroy;
begin
  Condition.Free;
  Body.Free;
  inherited Destroy;
end;

function TASTWhileStmt.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + 'While:' + LineEnding +
            Condition.Dump(Indent + 1) + LineEnding +
            MakeIndent(Indent) + 'Do:';
  for I := 0 to Body.Count - 1 do
    Result := Result + LineEnding + Body[I].Dump(Indent + 1);
end;

{ TASTForStmt }

constructor TASTForStmt.Create(ALine, ACol: Integer; const AVarName: string; AStart, AEnd: TASTExpr; AIsDownTo: Boolean);
begin
  inherited Create(ALine, ACol);
  VarName := AVarName;
  ValVarName := '';
  StartExpr := AStart;
  EndExpr := AEnd;
  CollectionExpr := nil;
  ResolvedCollType := '';
  ResolvedElemType := '';
  IsDownTo := AIsDownTo;
  Body := TASTNodeList.Create;
end;

destructor TASTForStmt.Destroy;
begin
  StartExpr.Free;
  EndExpr.Free;
  CollectionExpr.Free;
  Body.Free;
  inherited Destroy;
end;

function TASTForStmt.Dump(Indent: Integer): string;
var
  I: Integer;
  DirStr: string;
begin
  if Assigned(CollectionExpr) then
  begin
    if ValVarName <> '' then
      Result := MakeIndent(Indent) + Format('For-In %s, %s in:', [VarName, ValVarName]) + LineEnding +
                CollectionExpr.Dump(Indent + 1) + LineEnding +
                MakeIndent(Indent) + 'Do:'
    else
      Result := MakeIndent(Indent) + Format('For-In %s in:', [VarName]) + LineEnding +
                CollectionExpr.Dump(Indent + 1) + LineEnding +
                MakeIndent(Indent) + 'Do:';
  end
  else
  begin
    if IsDownTo then DirStr := 'downto' else DirStr := 'to';
    Result := MakeIndent(Indent) + Format('For %s := ', [VarName]) + LineEnding +
              StartExpr.Dump(Indent + 1) + LineEnding +
              MakeIndent(Indent) + DirStr + LineEnding +
              EndExpr.Dump(Indent + 1) + LineEnding +
              MakeIndent(Indent) + 'Do:';
  end;
  for I := 0 to Body.Count - 1 do
    Result := Result + LineEnding + Body[I].Dump(Indent + 1);
end;

{ TASTRepeatStmt }

constructor TASTRepeatStmt.Create(ALine, ACol: Integer; ACond: TASTExpr);
begin
  inherited Create(ALine, ACol);
  Condition := ACond;
  Body := TASTNodeList.Create;
end;

destructor TASTRepeatStmt.Destroy;
begin
  Condition.Free;
  Body.Free;
  inherited Destroy;
end;

function TASTRepeatStmt.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + 'Repeat:' + LineEnding;
  for I := 0 to Body.Count - 1 do
    Result := Result + Body[I].Dump(Indent + 1) + LineEnding;
  Result := Result + MakeIndent(Indent) + 'Until:' + LineEnding;
  if Assigned(Condition) then
    Result := Result + Condition.Dump(Indent + 1);
end;

{ TASTBreakStmt }

function TASTBreakStmt.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + 'Break;';
end;

{ TASTContinueStmt }

function TASTContinueStmt.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + 'Continue;';
end;

{ TASTPattern }

constructor TASTPattern.Create(ALine, ACol: Integer; const AValue: string; const ASub: string; AIsLet: Boolean);
begin
  inherited Create(ALine, ACol);
  Value := AValue;
  SubPattern := ASub;
  IsLet := AIsLet;
  Items := TStringList.Create;
  Bindings := TStringList.Create;
  if AValue <> '' then
    Items.Add(AValue);
  if ASub <> '' then
    Bindings.Add(ASub);
end;

destructor TASTPattern.Destroy;
begin
  Items.Free;
  Bindings.Free;
  inherited Destroy;
end;

function TASTPattern.Dump(Indent: Integer): string;
begin
  if SubPattern <> '' then
  begin
    if IsLet then
      Result := MakeIndent(Indent) + Format('Pattern: %s(let %s)', [Value, SubPattern])
    else
      Result := MakeIndent(Indent) + Format('Pattern: %s(%s)', [Value, SubPattern]);
  end
  else if (Assigned(Items)) and (Items.Count > 1) then
    Result := MakeIndent(Indent) + Format('Pattern: %s', [Items.CommaText])
  else
    Result := MakeIndent(Indent) + Format('Pattern: %s', [Value]);
end;

{ TASTMatchCase }

constructor TASTMatchCase.Create(ALine, ACol: Integer; APattern: TASTPattern);
begin
  inherited Create(ALine, ACol);
  Pattern := APattern;
  Guard := nil;
  ValueExpr := nil;
  Body := TASTNodeList.Create;
end;

destructor TASTMatchCase.Destroy;
begin
  Pattern.Free;
  Guard.Free;
  ValueExpr.Free;
  Body.Free;
  inherited Destroy;
end;

function TASTMatchCase.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + 'Case:' + LineEnding +
            Pattern.Dump(Indent + 1);
  if Assigned(Guard) then
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Guard:' + LineEnding + Guard.Dump(Indent + 2);
  if Assigned(ValueExpr) then
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Value:' + LineEnding + ValueExpr.Dump(Indent + 2);
  for I := 0 to Body.Count - 1 do
    Result := Result + LineEnding + Body[I].Dump(Indent + 1);
end;

{ TASTMatchStmt }

constructor TASTMatchStmt.Create(ALine, ACol: Integer; AExpr: TASTExpr);
begin
  inherited Create(ALine, ACol);
  Expr := AExpr;
  Cases := TASTNodeList.Create;
end;

destructor TASTMatchStmt.Destroy;
begin
  Expr.Free;
  Cases.Free;
  inherited Destroy;
end;

function TASTMatchStmt.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + 'Match:' + LineEnding +
            Expr.Dump(Indent + 1);
  for I := 0 to Cases.Count - 1 do
    Result := Result + LineEnding + Cases[I].Dump(Indent + 1);
end;

{ TASTReturnStmt }

constructor TASTReturnStmt.Create(ALine, ACol: Integer; AExpr: TASTExpr);
begin
  inherited Create(ALine, ACol);
  Expr := AExpr;
end;

destructor TASTReturnStmt.Destroy;
begin
  Expr.Free;
  inherited Destroy;
end;

function TASTReturnStmt.Dump(Indent: Integer): string;
begin
  if Assigned(Expr) then
    Result := MakeIndent(Indent) + 'Return:' + LineEnding + Expr.Dump(Indent + 1)
  else
    Result := MakeIndent(Indent) + 'Return (Void)';
end;

{ TASTAsmStmt }

constructor TASTAsmStmt.Create(ALine, ACol: Integer; const ACode: string);
begin
  inherited Create(ALine, ACol);
  AsmCode := ACode;
end;

function TASTAsmStmt.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + 'Asm:' + LineEnding + MakeIndent(Indent + 1) + AsmCode;
end;

{ TASTDeferStmt }

constructor TASTDeferStmt.Create(ALine, ACol: Integer; AStmt: TASTStmt; AIsErrDefer: Boolean);
begin
  inherited Create(ALine, ACol);
  Stmt := AStmt;
  IsErrDefer := AIsErrDefer;
end;

destructor TASTDeferStmt.Destroy;
begin
  Stmt.Free;
  inherited Destroy;
end;

function TASTDeferStmt.Dump(Indent: Integer): string;
begin
  if IsErrDefer then
    Result := MakeIndent(Indent) + 'ErrDefer:'
  else
    Result := MakeIndent(Indent) + 'Defer:';
  if Assigned(Stmt) then
    Result := Result + LineEnding + Stmt.Dump(Indent + 1);
end;

{ TASTTryStmt }

constructor TASTTryStmt.Create(ALine, ACol: Integer);
begin
  inherited Create(ALine, ACol);
  TryBody := TASTNodeList.Create;
  ExceptBody := TASTNodeList.Create;
end;

destructor TASTTryStmt.Destroy;
begin
  TryBody.Free;
  ExceptBody.Free;
  inherited Destroy;
end;

function TASTTryStmt.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + 'Try:';
  for I := 0 to TryBody.Count - 1 do
    Result := Result + LineEnding + TryBody[I].Dump(Indent + 1);
  Result := Result + LineEnding + MakeIndent(Indent) + 'Except:';
  for I := 0 to ExceptBody.Count - 1 do
    Result := Result + LineEnding + ExceptBody[I].Dump(Indent + 1);
end;

{ TASTRaiseStmt }

constructor TASTRaiseStmt.Create(ALine, ACol: Integer; AExpr: TASTExpr);
begin
  inherited Create(ALine, ACol);
  Expr := AExpr;
end;

destructor TASTRaiseStmt.Destroy;
begin
  Expr.Free;
  inherited Destroy;
end;

function TASTRaiseStmt.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + 'Raise:';
  if Assigned(Expr) then
    Result := Result + LineEnding + Expr.Dump(Indent + 1);
end;

{ TASTUnsafeStmt }

constructor TASTUnsafeStmt.Create(ALine, ACol: Integer);
begin
  inherited Create(ALine, ACol);
  Body := TASTNodeList.Create;
end;

destructor TASTUnsafeStmt.Destroy;
begin
  Body.Free;
  inherited Destroy;
end;

function TASTUnsafeStmt.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + 'Unsafe:';
  for I := 0 to Body.Count - 1 do
    Result := Result + LineEnding + Body[I].Dump(Indent + 1);
end;

{ TASTVarDeclStmt }

constructor TASTVarDeclStmt.Create(ALine, ACol: Integer);
begin
  inherited Create(ALine, ACol);
  Decls := TASTNodeList.Create;
end;

destructor TASTVarDeclStmt.Destroy;
begin
  Decls.Free;
  inherited Destroy;
end;

function TASTVarDeclStmt.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + 'InlineVarDecl:';
  for I := 0 to Decls.Count - 1 do
    Result := Result + LineEnding + Decls[I].Dump(Indent + 1);
end;

{ TASTConstDecl }

constructor TASTConstDecl.Create(ALine, ACol: Integer; const AName, ATypeName: string; AVal: TASTExpr);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  TypeName := ATypeName;
  DeclaredType := ATypeName;
  ValueExpr := AVal;
  DocComment := '';
  CfgCondition := '';
end;

destructor TASTConstDecl.Destroy;
begin
  ValueExpr.Free;
  inherited Destroy;
end;

function TASTConstDecl.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + Format('Constant: %s: %s', [Name, TypeName]);
  if Assigned(ValueExpr) then
    Result := Result + ' =' + LineEnding + ValueExpr.Dump(Indent + 1);
end;

{ TASTVarDecl }

constructor TASTVarDecl.Create(ALine, ACol: Integer; const AName, ATypeName: string; AInit: TASTExpr; AMut: Boolean);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  TypeName := ATypeName;
  HasExplicitType := ATypeName <> '';
  InitialExpr := AInit;
  IsMutable := AMut;
  SkipAutoDrop := False;
  ExpectedTupleArity := 0;
  AlignBytes := 0;
  SectionName := '';
  IsUninit := False;
end;

destructor TASTVarDecl.Destroy;
begin
  InitialExpr.Free;
  inherited Destroy;
end;

function TASTVarDecl.Dump(Indent: Integer): string;
var
  KindStr: string;
begin
  if IsMutable then KindStr := 'var' else KindStr := 'let';
  Result := MakeIndent(Indent) + Format('Local Declaration (%s): %s: %s', [KindStr, Name, TypeName]);
  if Assigned(InitialExpr) then
    Result := Result + ' :=' + LineEnding + InitialExpr.Dump(Indent + 1);
end;

{ TASTRecordField }

constructor TASTRecordField.Create(ALine, ACol: Integer; const AName, AType: string; ABitWidth: Integer);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  TypeName := AType;
  BitWidth := ABitWidth;
end;

function TASTRecordField.Dump(Indent: Integer): string;
begin
  if BitWidth > 0 then
    Result := MakeIndent(Indent) + Format('Field: %s : %s : %d', [Name, TypeName, BitWidth])
  else
    Result := MakeIndent(Indent) + Format('Field: %s : %s', [Name, TypeName]);
end;

{ TASTRecordDecl }

constructor TASTRecordDecl.Create(ALine, ACol: Integer; const AName: string);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  Fields := TASTNodeList.Create;
  Derives := TStringList.Create;
  GenericParams := TStringList.Create;
  TemplateName := '';
  ConcreteGenericArgs := TStringList.Create;
  CfgCondition := '';
  IsPacked := False;
  HasBitfields := False;
  IsUnion := False;
  IsReprC := False;
  IsMustUse := False;
  MustUseReason := '';
  AlignBytes := 0;
end;

destructor TASTRecordDecl.Destroy;
begin
  Derives.Free;
  GenericParams.Free;
  ConcreteGenericArgs.Free;
  Fields.Free;
  inherited Destroy;
end;

function TASTRecordDecl.HasDerive(const ADerive: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to Derives.Count - 1 do
    if SameText(Derives[I], ADerive) then
      Exit(True);
end;

function TASTRecordDecl.Dump(Indent: Integer): string;
var
  I: Integer;
  PackedTag: string;
begin
  if IsPacked then PackedTag := ' [packed]' else PackedTag := '';
  if IsUnion then PackedTag := PackedTag + ' [union]';
  if Derives.Count > 0 then
    Result := MakeIndent(Indent) + Format('Record Type: %s%s [derive(%s)]', [Name, PackedTag, Derives.CommaText])
  else
    Result := MakeIndent(Indent) + Format('Record Type: %s%s', [Name, PackedTag]);
  for I := 0 to Fields.Count - 1 do
    Result := Result + LineEnding + Fields[I].Dump(Indent + 1);
end;

{ TASTEnumVariant }

constructor TASTEnumVariant.Create(ALine, ACol: Integer; const AName: string);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  Fields := TASTNodeList.Create;
end;

destructor TASTEnumVariant.Destroy;
begin
  Fields.Free;
  inherited Destroy;
end;

function TASTEnumVariant.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + Format('Variant: %s', [Name]);
  for I := 0 to Fields.Count - 1 do
    Result := Result + LineEnding + Fields[I].Dump(Indent + 1);
end;

{ TASTEnumDecl }

constructor TASTEnumDecl.Create(ALine, ACol: Integer; const AName: string);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  Variants := TASTNodeList.Create;
  Derives := TStringList.Create;
  CfgCondition := '';
  IsMustUse := False;
  MustUseReason := '';
end;

destructor TASTEnumDecl.Destroy;
begin
  Derives.Free;
  Variants.Free;
  inherited Destroy;
end;

function TASTEnumDecl.HasDerive(const ADerive: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to Derives.Count - 1 do
    if SameText(Derives[I], ADerive) then
      Exit(True);
end;

function TASTEnumDecl.HasPayload: Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to Variants.Count - 1 do
    if TASTEnumVariant(Variants[I]).Fields.Count > 0 then
      Exit(True);
end;

function TASTEnumDecl.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  if Derives.Count > 0 then
    Result := MakeIndent(Indent) + Format('Enum Type: %s [derive(%s)]', [Name, Derives.CommaText])
  else
    Result := MakeIndent(Indent) + Format('Enum Type: %s', [Name]);
  for I := 0 to Variants.Count - 1 do
    Result := Result + LineEnding + Variants[I].Dump(Indent + 1);
end;

{ TASTArrayDecl }

constructor TASTArrayDecl.Create(ALine, ACol: Integer; const AName, AElemType: string);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  ElemType := AElemType;
  Dims := TStringList.Create;
  DocComment := '';
  CfgCondition := '';
end;

destructor TASTArrayDecl.Destroy;
begin
  Dims.Free;
  inherited Destroy;
end;

function TASTArrayDecl.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + Format('Array Type: %s = array[%s] of %s', [Name, Dims.CommaText, ElemType]);
end;

{ TASTSetDecl }

constructor TASTSetDecl.Create(ALine, ACol: Integer; const AName: string; const AElemType: string);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  ElemType := AElemType;
  Variants := TASTNodeList.Create;
  DocComment := '';
  CfgCondition := '';
end;

destructor TASTSetDecl.Destroy;
begin
  Variants.Free;
  inherited Destroy;
end;

function TASTSetDecl.Dump(Indent: Integer): string;
begin
  if Variants.Count > 0 then
    Result := MakeIndent(Indent) + Format('Set Type: %s = set of (variants)', [Name])
  else
    Result := MakeIndent(Indent) + Format('Set Type: %s = set of %s', [Name, ElemType]);
end;

{ TASTSubrangeDecl }

constructor TASTSubrangeDecl.Create(ALine, ACol: Integer; const AName, ALow, AHigh, ABase: string);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  LowBound := ALow;
  HighBound := AHigh;
  BaseType := ABase;
  DocComment := '';
  CfgCondition := '';
end;

function TASTSubrangeDecl.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + Format('Subrange Type: %s = %s..%s (base: %s)', [Name, LowBound, HighBound, BaseType]);
end;

{ TASTMapDecl }

constructor TASTMapDecl.Create(ALine, ACol: Integer; const AName, AKeyType, AValType: string);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  KeyType := AKeyType;
  ValType := AValType;
  DocComment := '';
  CfgCondition := '';
end;

function TASTMapDecl.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + Format('Map Type: %s = map[%s]%s', [Name, KeyType, ValType]);
end;

{ TASTTypeAliasDecl }

constructor TASTTypeAliasDecl.Create(ALine, ACol: Integer; const AName, ATargetType: string);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  TargetType := ATargetType;
  DocComment := '';
  CfgCondition := '';
  IsDistinct := False;
  IsMustUse := False;
  MustUseReason := '';
end;

function TASTTypeAliasDecl.Dump(Indent: Integer): string;
begin
  if IsDistinct then
    Result := MakeIndent(Indent) + Format('Distinct Type: %s = distinct %s', [Name, TargetType])
  else
    Result := MakeIndent(Indent) + Format('Alias Type: %s = %s', [Name, TargetType]);
end;

{ TASTParam }

constructor TASTParam.Create(ALine, ACol: Integer; const AName, AType: string; AOwnership: TOwnershipKind);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  TypeName := AType;
  Ownership := AOwnership;
end;

function TASTParam.Dump(Indent: Integer): string;
begin
  Result := MakeIndent(Indent) + Format('Parameter [%s%s: %s]', [OwnershipToString(Ownership), Name, TypeName]);
end;

{ TASTFunction }

constructor TASTFunction.Create(ALine, ACol: Integer; const AName, AReturnType: string);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  ReturnType := AReturnType;
  GenericParam := '';
  TraitBound := '';
  GenericParams := TStringList.Create;
  TraitBounds := TStringList.Create;
  OriginalName := '';
  Params := TASTNodeList.Create;
  Requires := TASTNodeList.Create;
  Ensures := TASTNodeList.Create;
  LocalVars := TASTNodeList.Create;
  Body := TASTNodeList.Create;
  IsProcedure := False;
  IsInterfaceDecl := False;
  IsExtern := False;
  IsAsync := False;
  IsExport := False;
  IsCdecl := False;
  IsConstructor := False;
  IsVariadic := False;
  IsNoReturn := False;
  IsNaked := False;
  InlineMode := '';
  IsCold := False;
  IsMustUse := False;
  MustUseReason := '';
  AlignBytes := 0;
  SectionName := '';
  LinkName := '';
  CfgCondition := '';
  LintAllows := TStringList.Create;
  ExternAbi := 'c';
  ExportAbi := 'cdecl';
  ExternLib := '';
end;

destructor TASTFunction.Destroy;
begin
  GenericParams.Free;
  TraitBounds.Free;
  Params.Free;
  Requires.Free;
  Ensures.Free;
  LocalVars.Free;
  Body.Free;
  LintAllows.Free;
  inherited Destroy;
end;

function TASTFunction.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + Format('Function: %s(): %s', [Name, ReturnType]);
  if Params.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Parameters:';
    for I := 0 to Params.Count - 1 do
      Result := Result + LineEnding + Params[I].Dump(Indent + 2);
  end;

  if Requires.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Contract (Require):';
    for I := 0 to Requires.Count - 1 do
      Result := Result + LineEnding + Requires[I].Dump(Indent + 2);
  end;

  if Ensures.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Contract (Ensure):';
    for I := 0 to Ensures.Count - 1 do
      Result := Result + LineEnding + Ensures[I].Dump(Indent + 2);
  end;

  if LocalVars.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Local Variables:';
    for I := 0 to LocalVars.Count - 1 do
      Result := Result + LineEnding + LocalVars[I].Dump(Indent + 2);
  end;

  if Body.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Body:';
    for I := 0 to Body.Count - 1 do
      Result := Result + LineEnding + Body[I].Dump(Indent + 2);
  end;
end;

{ TASTProgramBlock }

constructor TASTProgramBlock.Create(ALine, ACol: Integer; const AName: string);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  LocalVars := TASTNodeList.Create;
  Body := TASTNodeList.Create;
end;

destructor TASTProgramBlock.Destroy;
begin
  LocalVars.Free;
  Body.Free;
  inherited Destroy;
end;

function TASTProgramBlock.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + Format('Main Program: %s', [Name]);
  if LocalVars.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Local Variables:';
    for I := 0 to LocalVars.Count - 1 do
      Result := Result + LineEnding + LocalVars[I].Dump(Indent + 2);
  end;

  if Body.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Body:';
    for I := 0 to Body.Count - 1 do
      Result := Result + LineEnding + Body[I].Dump(Indent + 2);
  end;
end;

{ TASTTraitDecl }

constructor TASTTraitDecl.Create(ALine, ACol: Integer; const AName: string);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  Methods := TASTNodeList.Create;
end;

destructor TASTTraitDecl.Destroy;
begin
  Methods.Free;
  inherited Destroy;
end;

function TASTTraitDecl.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + Format('Trait: %s', [Name]);
  if Methods.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Methods:';
    for I := 0 to Methods.Count - 1 do
      Result := Result + LineEnding + Methods[I].Dump(Indent + 2);
  end;
end;

{ TASTImplDecl }

constructor TASTImplDecl.Create(ALine, ACol: Integer; const ATraitName, ATargetTypeName: string);
begin
  inherited Create(ALine, ACol);
  TraitName := ATraitName;
  TargetTypeName := ATargetTypeName;
  Methods := TASTNodeList.Create;
end;

destructor TASTImplDecl.Destroy;
begin
  Methods.Free;
  inherited Destroy;
end;

function TASTImplDecl.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + Format('Impl: %s for %s', [TraitName, TargetTypeName]);
  if Methods.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Implemented Methods:';
    for I := 0 to Methods.Count - 1 do
      Result := Result + LineEnding + Methods[I].Dump(Indent + 2);
  end;
end;

{ TASTExternClassDecl }

constructor TASTExternClassDecl.Create(ALine, ACol: Integer; const AName, AUnitName: string);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  PascalUnitName := AUnitName;
  CfgCondition := '';
  DocComment := '';
  Methods := TASTNodeList.Create;
end;

destructor TASTExternClassDecl.Destroy;
begin
  Methods.Free;
  inherited Destroy;
end;

function TASTExternClassDecl.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + Format('ExternPascalClass: %s (from "%s")', [Name, PascalUnitName]);
  for I := 0 to Methods.Count - 1 do
    Result := Result + LineEnding + Methods[I].Dump(Indent + 1);
end;

{ TASTModule }

constructor TASTModule.Create(ALine, ACol: Integer; const AName: string);
begin
  inherited Create(ALine, ACol);
  Name := AName;
  HasExplicitPub := False;
  IsUnit := False;
  Imports := TStringList.Create;
  TransitiveImports := TStringList.Create;
  ImportAliases := TStringList.Create;
  PascalImports := TStringList.Create;
  PascalImportAliases := TStringList.Create;
  PascalImportCfgs := TStringList.Create;
  PascalImportLines := TStringList.Create;
  CImports := TStringList.Create;
  LinkDirectives := TStringList.Create;
  LintAllows := TStringList.Create;
  SourceFile := '';
  ModuleFiles := TStringList.Create;
  Constants := TASTNodeList.Create;
  ModuleVars := TASTNodeList.Create;
  Types := TASTNodeList.Create;
  ExternClasses := TASTNodeList.Create;
  Traits := TASTNodeList.Create;
  Impls := TASTNodeList.Create;
  Functions := TASTNodeList.Create;
  InitBody := TASTNodeList.Create;
  FiniBody := TASTNodeList.Create;
  InitProcs := TStringList.Create;
  FiniProcs := TStringList.Create;
  ProgramBlock := nil;
end;

destructor TASTModule.Destroy;
begin
  Imports.Free;
  TransitiveImports.Free;
  ImportAliases.Free;
  PascalImports.Free;
  PascalImportAliases.Free;
  PascalImportCfgs.Free;
  PascalImportLines.Free;
  CImports.Free;
  LinkDirectives.Free;
  LintAllows.Free;
  ModuleFiles.Free;
  Constants.Free;
  ModuleVars.Free;
  Types.Free;
  ExternClasses.Free;
  Traits.Free;
  Impls.Free;
  Functions.Free;
  InitBody.Free;
  FiniBody.Free;
  InitProcs.Free;
  FiniProcs.Free;
  ProgramBlock.Free;
  inherited Destroy;
end;

function TASTModule.Dump(Indent: Integer): string;
var
  I: Integer;
begin
  Result := MakeIndent(Indent) + Format('Module: %s', [Name]);
  if Imports.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Imports: ' + Imports.CommaText;
  end;

  if Constants.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Declared Constants:';
    for I := 0 to Constants.Count - 1 do
      Result := Result + LineEnding + Constants[I].Dump(Indent + 2);
  end;

  if ModuleVars.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Module Variables:';
    for I := 0 to ModuleVars.Count - 1 do
      Result := Result + LineEnding + ModuleVars[I].Dump(Indent + 2);
  end;

  if Types.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Declared Types:';
    for I := 0 to Types.Count - 1 do
      Result := Result + LineEnding + Types[I].Dump(Indent + 2);
  end;

  if Traits.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Declared Traits:';
    for I := 0 to Traits.Count - 1 do
      Result := Result + LineEnding + Traits[I].Dump(Indent + 2);
  end;

  if Impls.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Implementations (Impls):';
    for I := 0 to Impls.Count - 1 do
      Result := Result + LineEnding + Impls[I].Dump(Indent + 2);
  end;

  if Functions.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Functions:';
    for I := 0 to Functions.Count - 1 do
      Result := Result + LineEnding + Functions[I].Dump(Indent + 2);
  end;

  if InitBody.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Initialization:';
    for I := 0 to InitBody.Count - 1 do
      Result := Result + LineEnding + InitBody[I].Dump(Indent + 2);
  end;

  if FiniBody.Count > 0 then
  begin
    Result := Result + LineEnding + MakeIndent(Indent + 1) + 'Finalization:';
    for I := 0 to FiniBody.Count - 1 do
      Result := Result + LineEnding + FiniBody[I].Dump(Indent + 2);
  end;

  if Assigned(ProgramBlock) then
  begin
    Result := Result + LineEnding + ProgramBlock.Dump(Indent + 1);
  end;
end;

function CloneASTNode(Node: TASTNode): TASTNode;
var
  I: Integer;
  InitNode: TASTExpr;
  ConstNode: TASTConstDecl;
begin
  if not Assigned(Node) then Exit(nil);

  // Literals and Identifiers
  if Node is TASTLiteralExpr then
    Exit(TASTLiteralExpr.Create(Node.Line, Node.Col, TASTLiteralExpr(Node).Kind, TASTLiteralExpr(Node).Value))
  else if Node is TASTIdentifierExpr then
  begin
    Result := TASTIdentifierExpr.Create(Node.Line, Node.Col, TASTIdentifierExpr(Node).Name);
    TASTIdentifierExpr(Result).ResolvedMonadType := TASTIdentifierExpr(Node).ResolvedMonadType;
    TASTIdentifierExpr(Result).IsFnValueRef := TASTIdentifierExpr(Node).IsFnValueRef;
    TASTIdentifierExpr(Result).ResolvedFnType := TASTIdentifierExpr(Node).ResolvedFnType;
    Exit;
  end
  else if Node is TASTMemberAccessExpr then
    Exit(TASTMemberAccessExpr.Create(Node.Line, Node.Col, TASTExpr(CloneASTNode(TASTMemberAccessExpr(Node).Target)), TASTMemberAccessExpr(Node).Member))
  else if Node is TASTBinaryExpr then
  begin
    Result := TASTBinaryExpr.Create(Node.Line, Node.Col, TASTExpr(CloneASTNode(TASTBinaryExpr(Node).Left)), TASTBinaryExpr(Node).Op, TASTExpr(CloneASTNode(TASTBinaryExpr(Node).Right)));
    TASTBinaryExpr(Result).IsParenthesized := TASTBinaryExpr(Node).IsParenthesized;
    Exit;
  end
  else if Node is TASTUnaryExpr then
  begin
    Result := TASTUnaryExpr.Create(Node.Line, Node.Col, TASTUnaryExpr(Node).Op, TASTExpr(CloneASTNode(TASTUnaryExpr(Node).Expr)));
    TASTUnaryExpr(Result).ResolvedType := TASTUnaryExpr(Node).ResolvedType;
    TASTUnaryExpr(Result).ResolvedMonadType := TASTUnaryExpr(Node).ResolvedMonadType;
    Exit;
  end
  else if Node is TASTCastExpr then
    Exit(TASTCastExpr.Create(Node.Line, Node.Col, TASTExpr(CloneASTNode(TASTCastExpr(Node).Expr)), TASTCastExpr(Node).TargetType))
  else if Node is TASTAwaitExpr then
  begin
    Result := TASTAwaitExpr.Create(Node.Line, Node.Col, TASTExpr(CloneASTNode(TASTAwaitExpr(Node).Expr)));
    TASTAwaitExpr(Result).ResolvedInnerType := TASTAwaitExpr(Node).ResolvedInnerType;
    Exit;
  end
  else if Node is TASTSpawnExpr then
  begin
    Result := TASTSpawnExpr.Create(Node.Line, Node.Col, TASTExpr(CloneASTNode(TASTSpawnExpr(Node).CallExpr)));
    TASTSpawnExpr(Result).SpawnId := TASTSpawnExpr(Node).SpawnId;
    TASTSpawnExpr(Result).ResolvedTaskType := TASTSpawnExpr(Node).ResolvedTaskType;
    TASTSpawnExpr(Result).InnerReturnType := TASTSpawnExpr(Node).InnerReturnType;
    TASTSpawnExpr(Result).CaptureNames.AddStrings(TASTSpawnExpr(Node).CaptureNames);
    TASTSpawnExpr(Result).CaptureTypes.AddStrings(TASTSpawnExpr(Node).CaptureTypes);
    TASTSpawnExpr(Result).CaptureByRef.AddStrings(TASTSpawnExpr(Node).CaptureByRef);
    for I := 0 to TASTSpawnExpr(Node).CaptureExprs.Count - 1 do
      if Assigned(TASTSpawnExpr(Node).CaptureExprs[I]) then
        TASTSpawnExpr(Result).CaptureExprs.Add(CloneASTNode(TASTNode(TASTSpawnExpr(Node).CaptureExprs[I])))
      else
        TASTSpawnExpr(Result).CaptureExprs.Add(nil);
    Exit;
  end
  else if Node is TASTCallArg then
  begin
    Result := TASTCallArg.Create(Node.Line, Node.Col, TASTCallArg(Node).Ownership, TASTExpr(CloneASTNode(TASTCallArg(Node).Expr)));
    TASTCallArg(Result).FieldName := TASTCallArg(Node).FieldName;
    Exit;
  end
  else if Node is TASTCallExpr then
  begin
    Result := TASTCallExpr.Create(Node.Line, Node.Col, TASTCallExpr(Node).Callee);
    if Assigned(TASTCallExpr(Node).CalleeExpr) then
      TASTCallExpr(Result).CalleeExpr := TASTExpr(CloneASTNode(TASTCallExpr(Node).CalleeExpr));
    TASTCallExpr(Result).IsIndirectCall := TASTCallExpr(Node).IsIndirectCall;
    TASTCallExpr(Result).IndirectFnType := TASTCallExpr(Node).IndirectFnType;
    TASTCallExpr(Result).IsQualified := TASTCallExpr(Node).IsQualified;
    TASTCallExpr(Result).PascalQualifier := TASTCallExpr(Node).PascalQualifier;
    TASTCallExpr(Result).IsPascalClassCall := TASTCallExpr(Node).IsPascalClassCall;
    TASTCallExpr(Result).IsPascalMethodCall := TASTCallExpr(Node).IsPascalMethodCall;
    TASTCallExpr(Result).ResolvedMonadType := TASTCallExpr(Node).ResolvedMonadType;
    TASTCallExpr(Result).GenericArgs.AddStrings(TASTCallExpr(Node).GenericArgs);
    for I := 0 to TASTCallExpr(Node).Args.Count - 1 do
      TASTCallExpr(Result).Args.Add(CloneASTNode(TASTCallExpr(Node).Args[I]));
    Exit;
  end
  else if Node is TASTIndexExpr then
  begin
    Result := TASTIndexExpr.Create(Node.Line, Node.Col, TASTExpr(CloneASTNode(TASTIndexExpr(Node).Target)));
    for I := 0 to TASTIndexExpr(Node).Indices.Count - 1 do
      TASTIndexExpr(Result).Indices.Add(CloneASTNode(TASTIndexExpr(Node).Indices[I]));
    Exit;
  end
  else if Node is TASTSetLiteralExpr then
  begin
    Result := TASTSetLiteralExpr.Create(Node.Line, Node.Col);
    for I := 0 to TASTSetLiteralExpr(Node).Elements.Count - 1 do
      TASTSetLiteralExpr(Result).Elements.Add(CloneASTNode(TASTSetLiteralExpr(Node).Elements[I]));
    Exit;
  end
  else if Node is TASTMapLiteralExpr then
  begin
    Result := TASTMapLiteralExpr.Create(Node.Line, Node.Col);
    for I := 0 to TASTMapLiteralExpr(Node).Keys.Count - 1 do
    begin
      TASTMapLiteralExpr(Result).Keys.Add(CloneASTNode(TASTMapLiteralExpr(Node).Keys[I]));
      TASTMapLiteralExpr(Result).Values.Add(CloneASTNode(TASTMapLiteralExpr(Node).Values[I]));
    end;
    Exit;
  end
  else if Node is TASTIfExpr then
  begin
    Result := TASTIfExpr.Create(Node.Line, Node.Col,
      TASTExpr(CloneASTNode(TASTIfExpr(Node).Condition)),
      TASTExpr(CloneASTNode(TASTIfExpr(Node).ThenExpr)),
      TASTExpr(CloneASTNode(TASTIfExpr(Node).ElseExpr)));
    TASTIfExpr(Result).ResolvedType := TASTIfExpr(Node).ResolvedType;
    Exit;
  end
  else if Node is TASTMatchExpr then
  begin
    Result := TASTMatchExpr.Create(Node.Line, Node.Col, TASTExpr(CloneASTNode(TASTMatchExpr(Node).Expr)));
    TASTMatchExpr(Result).ResolvedType := TASTMatchExpr(Node).ResolvedType;
    for I := 0 to TASTMatchExpr(Node).Cases.Count - 1 do
      TASTMatchExpr(Result).Cases.Add(CloneASTNode(TASTMatchExpr(Node).Cases[I]));
    Exit;
  end
  else if Node is TASTTupleLiteralExpr then
  begin
    Result := TASTTupleLiteralExpr.Create(Node.Line, Node.Col);
    TASTTupleLiteralExpr(Result).ResolvedType := TASTTupleLiteralExpr(Node).ResolvedType;
    for I := 0 to TASTTupleLiteralExpr(Node).Elements.Count - 1 do
      TASTTupleLiteralExpr(Result).Elements.Add(CloneASTNode(TASTTupleLiteralExpr(Node).Elements[I]));
    Exit;
  end
  else if Node is TASTRecordWithExpr then
  begin
    Result := TASTRecordWithExpr.Create(Node.Line, Node.Col, TASTExpr(CloneASTNode(TASTRecordWithExpr(Node).BaseExpr)));
    TASTRecordWithExpr(Result).ResolvedType := TASTRecordWithExpr(Node).ResolvedType;
    TASTRecordWithExpr(Result).FieldNames.AddStrings(TASTRecordWithExpr(Node).FieldNames);
    for I := 0 to TASTRecordWithExpr(Node).FieldExprs.Count - 1 do
      TASTRecordWithExpr(Result).FieldExprs.Add(CloneASTNode(TASTRecordWithExpr(Node).FieldExprs[I]));
    Exit;
  end
  else if Node is TASTLambdaExpr then
  begin
    Result := TASTLambdaExpr.Create(Node.Line, Node.Col);
    TASTLambdaExpr(Result).LambdaId := TASTLambdaExpr(Node).LambdaId;
    TASTLambdaExpr(Result).ReturnType := TASTLambdaExpr(Node).ReturnType;
    TASTLambdaExpr(Result).ResolvedFnType := TASTLambdaExpr(Node).ResolvedFnType;
    TASTLambdaExpr(Result).CaptureNames.AddStrings(TASTLambdaExpr(Node).CaptureNames);
    TASTLambdaExpr(Result).CaptureTypes.AddStrings(TASTLambdaExpr(Node).CaptureTypes);
    for I := 0 to TASTLambdaExpr(Node).Params.Count - 1 do
      TASTLambdaExpr(Result).Params.Add(CloneASTNode(TASTLambdaExpr(Node).Params[I]));
    if Assigned(TASTLambdaExpr(Node).BodyExpr) then
      TASTLambdaExpr(Result).BodyExpr := TASTExpr(CloneASTNode(TASTLambdaExpr(Node).BodyExpr));
    for I := 0 to TASTLambdaExpr(Node).BodyStmts.Count - 1 do
      TASTLambdaExpr(Result).BodyStmts.Add(CloneASTNode(TASTLambdaExpr(Node).BodyStmts[I]));
    Exit;
  end

  // Statements
  else if Node is TASTAssignStmt then
    Exit(TASTAssignStmt.Create(Node.Line, Node.Col, TASTExpr(CloneASTNode(TASTAssignStmt(Node).Target)), TASTExpr(CloneASTNode(TASTAssignStmt(Node).Expr))))
  else if Node is TASTCallStmt then
    Exit(TASTCallStmt.Create(Node.Line, Node.Col, TASTCallExpr(CloneASTNode(TASTCallStmt(Node).CallExpr))))
  else if Node is TASTIfStmt then
  begin
    Result := TASTIfStmt.Create(Node.Line, Node.Col, TASTExpr(CloneASTNode(TASTIfStmt(Node).Condition)));
    for I := 0 to TASTIfStmt(Node).ThenBranch.Count - 1 do
      TASTIfStmt(Result).ThenBranch.Add(CloneASTNode(TASTIfStmt(Node).ThenBranch[I]));
    for I := 0 to TASTIfStmt(Node).ElseBranch.Count - 1 do
      TASTIfStmt(Result).ElseBranch.Add(CloneASTNode(TASTIfStmt(Node).ElseBranch[I]));
    Exit;
  end
  else if Node is TASTWhileStmt then
  begin
    Result := TASTWhileStmt.Create(Node.Line, Node.Col, TASTExpr(CloneASTNode(TASTWhileStmt(Node).Condition)));
    for I := 0 to TASTWhileStmt(Node).Body.Count - 1 do
      TASTWhileStmt(Result).Body.Add(CloneASTNode(TASTWhileStmt(Node).Body[I]));
    Exit;
  end
  else if Node is TASTForStmt then
  begin
    Result := TASTForStmt.Create(Node.Line, Node.Col, TASTForStmt(Node).VarName,
                                 TASTExpr(CloneASTNode(TASTForStmt(Node).StartExpr)),
                                 TASTExpr(CloneASTNode(TASTForStmt(Node).EndExpr)),
                                 TASTForStmt(Node).IsDownTo);
    if Assigned(TASTForStmt(Node).CollectionExpr) then
      TASTForStmt(Result).CollectionExpr := TASTExpr(CloneASTNode(TASTForStmt(Node).CollectionExpr));
    TASTForStmt(Result).ValVarName := TASTForStmt(Node).ValVarName;
    TASTForStmt(Result).ResolvedCollType := TASTForStmt(Node).ResolvedCollType;
    TASTForStmt(Result).ResolvedElemType := TASTForStmt(Node).ResolvedElemType;
    for I := 0 to TASTForStmt(Node).Body.Count - 1 do
      TASTForStmt(Result).Body.Add(CloneASTNode(TASTForStmt(Node).Body[I]));
    Exit;
  end
  else if Node is TASTRepeatStmt then
  begin
    Result := TASTRepeatStmt.Create(Node.Line, Node.Col, TASTExpr(CloneASTNode(TASTRepeatStmt(Node).Condition)));
    for I := 0 to TASTRepeatStmt(Node).Body.Count - 1 do
      TASTRepeatStmt(Result).Body.Add(CloneASTNode(TASTRepeatStmt(Node).Body[I]));
    Exit;
  end
  else if Node is TASTBreakStmt then
    Exit(TASTBreakStmt.Create(Node.Line, Node.Col))
  else if Node is TASTContinueStmt then
    Exit(TASTContinueStmt.Create(Node.Line, Node.Col))
  else if Node is TASTPattern then
  begin
    Result := TASTPattern.Create(Node.Line, Node.Col, TASTPattern(Node).Value, TASTPattern(Node).SubPattern, TASTPattern(Node).IsLet);
    if Assigned(TASTPattern(Node).Items) then
    begin
      TASTPattern(Result).Items.Clear;
      for I := 0 to TASTPattern(Node).Items.Count - 1 do
        TASTPattern(Result).Items.Add(TASTPattern(Node).Items[I]);
    end;
    if Assigned(TASTPattern(Node).Bindings) then
    begin
      TASTPattern(Result).Bindings.Clear;
      for I := 0 to TASTPattern(Node).Bindings.Count - 1 do
        TASTPattern(Result).Bindings.Add(TASTPattern(Node).Bindings[I]);
    end;
    Exit;
  end
  else if Node is TASTMatchCase then
  begin
    Result := TASTMatchCase.Create(Node.Line, Node.Col, TASTPattern(CloneASTNode(TASTMatchCase(Node).Pattern)));
    if Assigned(TASTMatchCase(Node).Guard) then
      TASTMatchCase(Result).Guard := TASTExpr(CloneASTNode(TASTMatchCase(Node).Guard));
    if Assigned(TASTMatchCase(Node).ValueExpr) then
      TASTMatchCase(Result).ValueExpr := TASTExpr(CloneASTNode(TASTMatchCase(Node).ValueExpr));
    for I := 0 to TASTMatchCase(Node).Body.Count - 1 do
      TASTMatchCase(Result).Body.Add(CloneASTNode(TASTMatchCase(Node).Body[I]));
    Exit;
  end
  else if Node is TASTMatchStmt then
  begin
    Result := TASTMatchStmt.Create(Node.Line, Node.Col, TASTExpr(CloneASTNode(TASTMatchStmt(Node).Expr)));
    for I := 0 to TASTMatchStmt(Node).Cases.Count - 1 do
      TASTMatchStmt(Result).Cases.Add(CloneASTNode(TASTMatchStmt(Node).Cases[I]));
    Exit;
  end
  else if Node is TASTReturnStmt then
  begin
    if Assigned(TASTReturnStmt(Node).Expr) then
      Exit(TASTReturnStmt.Create(Node.Line, Node.Col, TASTExpr(CloneASTNode(TASTReturnStmt(Node).Expr))))
    else
      Exit(TASTReturnStmt.Create(Node.Line, Node.Col, nil));
  end
  else if Node is TASTAsmStmt then
    Exit(TASTAsmStmt.Create(Node.Line, Node.Col, TASTAsmStmt(Node).AsmCode))
  else if Node is TASTDeferStmt then
    Exit(TASTDeferStmt.Create(Node.Line, Node.Col, TASTStmt(CloneASTNode(TASTDeferStmt(Node).Stmt)), TASTDeferStmt(Node).IsErrDefer))
  else if Node is TASTYieldStmt then
    Exit(TASTYieldStmt.Create(Node.Line, Node.Col))
  else if Node is TASTExprStmt then
    Exit(TASTExprStmt.Create(Node.Line, Node.Col, TASTExpr(CloneASTNode(TASTExprStmt(Node).Expr))))
  else if Node is TASTTryStmt then
  begin
    Result := TASTTryStmt.Create(Node.Line, Node.Col);
    for I := 0 to TASTTryStmt(Node).TryBody.Count - 1 do
      TASTTryStmt(Result).TryBody.Add(CloneASTNode(TASTTryStmt(Node).TryBody[I]));
    for I := 0 to TASTTryStmt(Node).ExceptBody.Count - 1 do
      TASTTryStmt(Result).ExceptBody.Add(CloneASTNode(TASTTryStmt(Node).ExceptBody[I]));
    Exit;
  end
  else if Node is TASTRaiseStmt then
    Exit(TASTRaiseStmt.Create(Node.Line, Node.Col, TASTExpr(CloneASTNode(TASTRaiseStmt(Node).Expr))))
  else if Node is TASTUnsafeStmt then
  begin
    Result := TASTUnsafeStmt.Create(Node.Line, Node.Col);
    for I := 0 to TASTUnsafeStmt(Node).Body.Count - 1 do
      TASTUnsafeStmt(Result).Body.Add(CloneASTNode(TASTUnsafeStmt(Node).Body[I]));
    Exit;
  end
  else if Node is TASTVarDeclStmt then
  begin
    Result := TASTVarDeclStmt.Create(Node.Line, Node.Col);
    for I := 0 to TASTVarDeclStmt(Node).Decls.Count - 1 do
      TASTVarDeclStmt(Result).Decls.Add(CloneASTNode(TASTVarDeclStmt(Node).Decls[I]));
    Exit;
  end
  else if Node is TASTParam then
    Exit(TASTParam.Create(Node.Line, Node.Col, TASTParam(Node).Name, TASTParam(Node).TypeName, TASTParam(Node).Ownership))
  else if Node is TASTConstDecl then
  begin
    InitNode := nil;
    if Assigned(TASTConstDecl(Node).ValueExpr) then
      InitNode := TASTExpr(CloneASTNode(TASTConstDecl(Node).ValueExpr));
    ConstNode := TASTConstDecl.Create(Node.Line, Node.Col, TASTConstDecl(Node).Name, TASTConstDecl(Node).TypeName, InitNode);
    ConstNode.DeclaredType := TASTConstDecl(Node).DeclaredType;
    ConstNode.DocComment := TASTConstDecl(Node).DocComment;
    ConstNode.CfgCondition := TASTConstDecl(Node).CfgCondition;
    Exit(ConstNode);
  end
  else if Node is TASTVarDecl then
  begin
    InitNode := nil;
    if Assigned(TASTVarDecl(Node).InitialExpr) then
      InitNode := TASTExpr(CloneASTNode(TASTVarDecl(Node).InitialExpr));
    Result := TASTVarDecl.Create(Node.Line, Node.Col, TASTVarDecl(Node).Name, TASTVarDecl(Node).TypeName, InitNode, TASTVarDecl(Node).IsMutable);
    TASTVarDecl(Result).HasExplicitType := TASTVarDecl(Node).HasExplicitType;
    TASTVarDecl(Result).SkipAutoDrop := TASTVarDecl(Node).SkipAutoDrop;
    TASTVarDecl(Result).ExpectedTupleArity := TASTVarDecl(Node).ExpectedTupleArity;
    TASTVarDecl(Result).AlignBytes := TASTVarDecl(Node).AlignBytes;
    TASTVarDecl(Result).SectionName := TASTVarDecl(Node).SectionName;
    TASTVarDecl(Result).IsUninit := TASTVarDecl(Node).IsUninit;
    Exit;
  end;

  Result := nil;
end;

end.
