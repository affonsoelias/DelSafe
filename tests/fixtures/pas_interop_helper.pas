unit pas_interop_helper;

{$mode objfpc}{$H+}

interface

type
  TPasCounter = class
  private
    FVal: Int32;
  public
    constructor Create(const Initial: Int32);
    procedure Add(const Delta: Int32);
    function GetAndReset(): Int32;
    function Value(): Int32;
  end;

function PasAdd(const A, B: Int32): Int32;
procedure PasDivMod(const A, B: Int32; out Q, R: Int32);

implementation

function PasAdd(const A, B: Int32): Int32;
begin
  Result := A + B;
end;

procedure PasDivMod(const A, B: Int32; out Q, R: Int32);
begin
  Q := A div B;
  R := A mod B;
end;

constructor TPasCounter.Create(const Initial: Int32);
begin
  inherited Create;
  FVal := Initial;
end;

procedure TPasCounter.Add(const Delta: Int32);
begin
  Inc(FVal, Delta);
end;

function TPasCounter.GetAndReset(): Int32;
begin
  Result := FVal;
  FVal := 0;
end;

function TPasCounter.Value(): Int32;
begin
  Result := FVal;
end;

end.
