
Unit uDelSafeTokens;

{$mode objfpc}{$H+}

Interface

Uses 
SysUtils;

Type 
  TTokenKind = (
                // Control and Special
                tokEOF,
                tokUnknown,

                // Identifiers and Literals
                tokIdentifier,
                tokIntLiteral,
                tokFloatLiteral,
                tokStringLiteral,
                tokInterpStringLiteral,
                tokCharLiteral,

                // Keywords: Structure
                tokModule,
                tokProgram,
                tokInterface,
                tokImplementation,
                tokInitialization,
                tokFinalization,
                tokImport,
                tokAs,
                tokPub,
                tokPriv,
                tokExtern,
                tokExport,
                tokCdecl,
                tokPascal,

                // Keywords: Types and Type Contracts (Traits)
                tokType,
                tokRecord,
                tokEnum,
                tokTrait,
                tokImpl,
                tokArray,
                tokOf,
                tokSet,
                tokMap,

                // Keywords: Concurrency and Async
                tokAsync,
                tokAwait,
                tokSpawn,
                tokYield,

                // Keywords: Functions, Procedures, and Contracts
                tokFunction,
                tokProcedure,
                tokIs,
                tokContract,
                tokRequire,
                tokEnsure,

                // Keywords: Constants and Variables
                tokConst,
                tokVar,
                tokLet,

                // Keywords: Blocks and Control Flow
                tokBegin,
                tokEnd,
                tokIf,
                tokThen,
                tokElse,
                tokWhile,
                tokDo,
                tokFor,
                tokIn,
                tokTo,
                tokDownto,
                tokRepeat,
                tokUntil,
                tokBreak,
                tokContinue,
                tokMatch,
                tokWith,
                tokCase,
                tokReturn,
                tokAsm,
                tokDefer,
                tokTry,
                tokExcept,
                tokRaise,
                tokUnsafe,

                // Keywords: Ownership and Borrowing
                tokTake,
                tokBorrow,
                tokMut,

                // Keywords: Logic, Bitwise, and Values
                tokAnd,
                tokOr,
                tokNot,
                tokXor,
                tokShl,
                tokShr,
                tokImplies,
                tokTrue,
                tokFalse,
                tokNil,
                tokMod,
                tokDiv,

                // Punctuation and Operators
                tokColon,          // :
                tokSemicolon,      // ;
                tokComma,          // ,
                tokDot,            // .
                tokDotDot,         // ..
                tokEllipsis,       // ...
                tokAssign,         // :=
                tokPlusAssign,     // +=
                tokMinusAssign,    // -=
                tokStarAssign,     // *=
                tokSlashAssign,    // /=
                tokModAssign,      // mod= / %=
                tokBitAndAssign,   // &=
                tokBitOrAssign,    // |=
                tokBitXorAssign,   // ^=
                tokShlAssign,      // <<=
                tokShrAssign,      // >>=
                tokEqual,          // =
                tokFatArrow,       // =>
                tokNotEqual,       // <>
                tokLess,           // <
                tokLessEqual,      // <=
                tokGreater,        // >
                tokGreaterEqual,   // >=
                tokPlus,           // +
                tokMinus,          // -
                tokStar,           // *
                tokSlash,          // /
                tokLParen,         // (
                tokRParen,         // )
                tokLBracket,       // [
                tokRBracket,       // ]
                tokUnderscore,     // _
                tokAt,             // @
                tokCaret,          // ^
                tokQuestion        // ?
               );

  TToken = Record
    Kind: TTokenKind;
    Value: string;
    Line: Integer;
    Col: Integer;
    DocComment: string;
  End;

Function TokenKindToString(Kind: TTokenKind): string;
Function LookupKeyword(Const S: String): TTokenKind;
Function CreateToken(Kind: TTokenKind; Const Value: String; Line, Col: Integer;
                     Const ADocComment: String = ''): TToken;

Implementation

Function TokenKindToString(Kind: TTokenKind): string;
Begin
  Case Kind Of 
    tokEOF:           Result := 'EOF';
    tokUnknown:       Result := 'Unknown';
    tokIdentifier:    Result := 'Identifier';
    tokIntLiteral:    Result := 'IntLiteral';
    tokFloatLiteral:  Result := 'FloatLiteral';
    tokStringLiteral: Result := 'StringLiteral';
    tokInterpStringLiteral: Result := 'InterpStringLiteral';
    tokCharLiteral:   Result := 'CharLiteral';

    tokModule:        Result := 'module';
    tokProgram:       Result := 'program';
    tokInterface:     Result := 'interface';
    tokImplementation: Result := 'implementation';
    tokInitialization: Result := 'initialization';
    tokFinalization:  Result := 'finalization';
    tokImport:        Result := 'import';
    tokAs:            Result := 'as';
    tokPub:           Result := 'pub';
    tokPriv:          Result := 'priv';
    tokExtern:        Result := 'extern';
    tokExport:        Result := 'export';
    tokCdecl:         Result := 'cdecl';
    tokPascal:        Result := 'pascal';
    tokType:          Result := 'type';
    tokRecord:        Result := 'record';
    tokEnum:          Result := 'enum';
    tokTrait:         Result := 'trait';
    tokImpl:          Result := 'impl';
    tokArray:         Result := 'array';
    tokOf:            Result := 'of';
    tokSet:           Result := 'set';
    tokMap:           Result := 'map';
    tokFunction:      Result := 'function';
    tokProcedure:     Result := 'procedure';
    tokIs:            Result := 'is';
    tokContract:      Result := 'contract';
    tokRequire:       Result := 'require';
    tokEnsure:        Result := 'ensure';
    tokConst:         Result := 'const';
    tokVar:           Result := 'var';
    tokLet:           Result := 'let';
    tokBegin:         Result := 'begin';
    tokEnd:           Result := 'end';
    tokIf:            Result := 'if';
    tokThen:          Result := 'then';
    tokElse:          Result := 'else';
    tokWhile:         Result := 'while';
    tokDo:            Result := 'do';
    tokFor:           Result := 'for';
    tokIn:            Result := 'in';
    tokTo:            Result := 'to';
    tokDownto:        Result := 'downto';
    tokRepeat:        Result := 'repeat';
    tokUntil:         Result := 'until';
    tokBreak:         Result := 'break';
    tokContinue:      Result := 'continue';
    tokMatch:         Result := 'match';
    tokWith:          Result := 'with';
    tokCase:          Result := 'case';
    tokReturn:        Result := 'return';
    tokAsm:           Result := 'asm';
    tokDefer:         Result := 'defer';
    tokTry:           Result := 'try';
    tokExcept:        Result := 'except';
    tokRaise:         Result := 'raise';
    tokUnsafe:        Result := 'unsafe';
    tokAsync:         Result := 'async';
    tokAwait:         Result := 'await';
    tokSpawn:         Result := 'spawn';
    tokYield:         Result := 'yield';
    tokTake:          Result := 'take';
    tokBorrow:        Result := 'borrow';
    tokMut:           Result := 'mut';
    tokAnd:           Result := 'and';
    tokOr:            Result := 'or';
    tokNot:           Result := 'not';
    tokXor:           Result := 'xor';
    tokShl:           Result := 'shl';
    tokShr:           Result := 'shr';
    tokImplies:       Result := 'implies';
    tokTrue:          Result := 'true';
    tokFalse:         Result := 'false';
    tokNil:           Result := 'nil';
    tokMod:           Result := 'mod';
    tokDiv:           Result := 'div';

    tokColon:         Result := ':';
    tokSemicolon:     Result := ';';
    tokComma:         Result := ',';
    tokDot:           Result := '.';
    tokDotDot:        Result := '..';
    tokEllipsis:      Result := '...';
    tokDotDot:        Result := '..';
    tokAssign:        Result := ':=';
    tokPlusAssign:    Result := '+=';
    tokMinusAssign:   Result := '-=';
    tokStarAssign:    Result := '*=';
    tokSlashAssign:   Result := '/=';
    tokModAssign:     Result := 'mod=';
    tokBitAndAssign:  Result := '&=';
    tokBitOrAssign:   Result := '|=';
    tokBitXorAssign:  Result := '^=';
    tokShlAssign:     Result := '<<=';
    tokShrAssign:     Result := '>>=';
    tokEqual:         Result := '=';
    tokFatArrow:      Result := '=>';
    tokNotEqual:      Result := '<>';
    tokLess:          Result := '<';
    tokLessEqual:     Result := '<=';
    tokGreater:       Result := '>';
    tokGreaterEqual:  Result := '>=';
    tokPlus:          Result := '+';
    tokMinus:         Result := '-';
    tokStar:          Result := '*';
    tokSlash:         Result := '/';
    tokLParen:        Result := '(';
    tokRParen:        Result := ')';
    tokLBracket:      Result := '[';
    tokRBracket:      Result := ']';
    tokUnderscore:    Result := '_';
    tokAt:            Result := '@';
    tokCaret:         Result := '^';
    tokQuestion:      Result := '?';
    Else
      Result := 'Unknown';
  End;
End;

Function LookupKeyword(Const S: String): TTokenKind;

Var 
  Lower: string;
Begin
  Lower := LowerCase(S);
  If Lower = 'module' Then Result := tokModule
  Else If Lower = 'program' Then Result := tokProgram
  Else If Lower = 'interface' Then Result := tokInterface
  Else If Lower = 'implementation' Then Result := tokImplementation
  Else If Lower = 'initialization' Then Result := tokInitialization
  Else If Lower = 'finalization' Then Result := tokFinalization
  Else If Lower = 'import' Then Result := tokImport
  Else If Lower = 'as' Then Result := tokAs
  Else If Lower = 'pub' Then Result := tokPub
  Else If (Lower = 'priv') Or (Lower = 'private') Then Result := tokPriv
  Else If Lower = 'extern' Then Result := tokExtern
  Else If Lower = 'export' Then Result := tokExport
  Else If Lower = 'cdecl' Then Result := tokCdecl
  Else If Lower = 'pascal' Then Result := tokPascal
  Else If Lower = 'type' Then Result := tokType
  Else If Lower = 'record' Then Result := tokRecord
  Else If Lower = 'enum' Then Result := tokEnum
  Else If Lower = 'trait' Then Result := tokTrait
  Else If Lower = 'impl' Then Result := tokImpl
  Else If Lower = 'array' Then Result := tokArray
  Else If Lower = 'of' Then Result := tokOf
  Else If Lower = 'set' Then Result := tokSet
  Else If Lower = 'map' Then Result := tokMap
  Else If Lower = 'function' Then Result := tokFunction
  Else If Lower = 'procedure' Then Result := tokProcedure
  Else If Lower = 'is' Then Result := tokIs
  Else If Lower = 'contract' Then Result := tokContract
  Else If Lower = 'require' Then Result := tokRequire
  Else If Lower = 'ensure' Then Result := tokEnsure
  Else If Lower = 'const' Then Result := tokConst
  Else If Lower = 'var' Then Result := tokVar
  Else If Lower = 'let' Then Result := tokLet
  Else If Lower = 'begin' Then Result := tokBegin
  Else If Lower = 'end' Then Result := tokEnd
  Else If Lower = 'if' Then Result := tokIf
  Else If Lower = 'then' Then Result := tokThen
  Else If Lower = 'else' Then Result := tokElse
  Else If Lower = 'while' Then Result := tokWhile
  Else If Lower = 'do' Then Result := tokDo
  Else If Lower = 'for' Then Result := tokFor
  Else If Lower = 'in' Then Result := tokIn
  Else If Lower = 'to' Then Result := tokTo
  Else If Lower = 'downto' Then Result := tokDownto
  Else If Lower = 'repeat' Then Result := tokRepeat
  Else If Lower = 'until' Then Result := tokUntil
  Else If Lower = 'break' Then Result := tokBreak
  Else If Lower = 'continue' Then Result := tokContinue
  Else If Lower = 'match' Then Result := tokMatch
  Else If Lower = 'with' Then Result := tokWith
  Else If Lower = 'case' Then Result := tokCase
  Else If Lower = 'return' Then Result := tokReturn
  Else If Lower = 'asm' Then Result := tokAsm
  Else If Lower = 'defer' Then Result := tokDefer
  Else If Lower = 'try' Then Result := tokTry
  Else If Lower = 'except' Then Result := tokExcept
  Else If Lower = 'raise' Then Result := tokRaise
  Else If Lower = 'unsafe' Then Result := tokUnsafe
  Else If Lower = 'async' Then Result := tokAsync
  Else If Lower = 'await' Then Result := tokAwait
  Else If Lower = 'spawn' Then Result := tokSpawn
  Else If Lower = 'yield' Then Result := tokYield
  Else If Lower = 'take' Then Result := tokTake
  Else If Lower = 'borrow' Then Result := tokBorrow
  Else If Lower = 'mut' Then Result := tokMut
  Else If Lower = 'and' Then Result := tokAnd
  Else If Lower = 'or' Then Result := tokOr
  Else If Lower = 'not' Then Result := tokNot
  Else If Lower = 'xor' Then Result := tokXor
  Else If Lower = 'shl' Then Result := tokShl
  Else If Lower = 'shr' Then Result := tokShr
  Else If Lower = 'implies' Then Result := tokImplies
  Else If Lower = 'true' Then Result := tokTrue
  Else If Lower = 'false' Then Result := tokFalse
  Else If Lower = 'nil' Then Result := tokNil
  Else If Lower = 'mod' Then Result := tokMod
  Else If Lower = 'div' Then Result := tokDiv
  Else Result := tokIdentifier;
End;

Function CreateToken(Kind: TTokenKind; Const Value: String; Line, Col: Integer;
                     Const ADocComment: String = ''): TToken;
Begin
  Result.Kind := Kind;
  Result.Value := Value;
  Result.Line := Line;
  Result.Col := Col;
  Result.DocComment := ADocComment;
End;

End.
