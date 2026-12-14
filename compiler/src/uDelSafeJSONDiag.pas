unit uDelSafeJSONDiag;

{$mode objfpc}{$H+}

// =============================================================================
// uDelSafeJSONDiag — Structured JSON Diagnostic Serializer (Schema v2.0)
// -----------------------------------------------------------------------------
// Purpose:        Serializes enriched TDelSafeDiagnostic objects into JSON for
//                 AI agents, CI pipelines, and `--emit-json-diag` tooling.
// Inputs/Outputs: TDiagnosticsBag / error fields -> JSON string.
// Used by:        delsafec.lpr
// Docs:           docs/compiler-guide/03_SEMANTICS_SAFETY.md
// =============================================================================

interface

uses
  SysUtils, Classes, uDelSafeDiagnostics;

function EscapeJSONString(const S: string): string;
function GenerateJSONDiagnostic(const AFile, ASeverity, ACode, AMessage: string;
  Line, Col: Integer; MovedLine: Integer = 0; MovedCol: Integer = 0;
  const FixStrategy: string = ''; const FixDesc: string = ''; const FixReplacement: string = ''): string;
function GenerateJSONDiagnosticsBag(Bag: TDiagnosticsBag): string;

implementation

function EscapeJSONString(const S: string): string;
var
  I: Integer;
  C: Char;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    C := S[I];
    case C of
      '"': Result := Result + '\"';
      '\': Result := Result + '\\';
      #10: Result := Result + '\n';
      #13: Result := Result + '\r';
      #9:  Result := Result + '\t';
    else
      Result := Result + C;
    end;
  end;
end;

function GenerateJSONDiagnostic(const AFile, ASeverity, ACode, AMessage: string;
  Line, Col: Integer; MovedLine: Integer; MovedCol: Integer;
  const FixStrategy: string; const FixDesc: string; const FixReplacement: string): string;
var
  Lines: TStringList;
begin
  Lines := TStringList.Create;
  try
    Lines.Add('{');
    Lines.Add('  "schema_version": "1.0",');
    Lines.Add('  "diagnostics": [');
    Lines.Add('    {');
    Lines.Add(Format('      "severity": "%s",', [EscapeJSONString(ASeverity)]));
    Lines.Add(Format('      "code": "%s",', [EscapeJSONString(ACode)]));
    Lines.Add(Format('      "file": "%s",', [EscapeJSONString(AFile)]));
    Lines.Add('      "range": {');
    Lines.Add(Format('        "start": { "line": %d, "col": %d },', [Line, Col]));
    Lines.Add(Format('        "end": { "line": %d, "col": %d }', [Line, Col + 5]));
    Lines.Add('      },');
    Lines.Add(Format('      "message": "%s"', [EscapeJSONString(AMessage)]));

    if MovedLine > 0 then
    begin
      Lines[Lines.Count - 1] := Lines[Lines.Count - 1] + ',';
      Lines.Add('      "context": {');
      Lines.Add(Format('        "moved_at": { "line": %d, "col": %d, "note": "Value previously moved via \"take\"" }', [MovedLine, MovedCol]));
      Lines.Add('      }');
    end;

    if FixStrategy <> '' then
    begin
      Lines[Lines.Count - 1] := Lines[Lines.Count - 1] + ',';
      Lines.Add('      "suggested_fix": {');
      Lines.Add(Format('        "strategy": "%s",', [EscapeJSONString(FixStrategy)]));
      Lines.Add(Format('        "description": "%s",', [EscapeJSONString(FixDesc)]));
      Lines.Add(Format('        "replacement": "%s"', [EscapeJSONString(FixReplacement)]));
      Lines.Add('      }');
    end;

    Lines.Add('    }');
    Lines.Add('  ]');
    Lines.Add('}');
    Result := Lines.Text;
  finally
    Lines.Free;
  end;
end;

function GenerateJSONDiagnosticsBag(Bag: TDiagnosticsBag): string;
var
  Lines: TStringList;
  I, J, K: Integer;
  D: TDelSafeDiagnostic;
  Sp: TDiagSpan;
  Sug: TDiagSuggestion;
  Ed: TDiagEdit;
  CommaDiag, CommaSpan, CommaNote, CommaSug, CommaEdit: string;
  BoolStr: string;
begin
  Lines := TStringList.Create;
  try
    Lines.Add('{');
    Lines.Add('  "schema_version": "2.0",');
    Lines.Add('  "diagnostics": [');
    if Assigned(Bag) then
    begin
      for I := 0 to Bag.Count - 1 do
      begin
        D := Bag[I];
        if I < Bag.Count - 1 then CommaDiag := ',' else CommaDiag := '';
        Lines.Add('    {');
        Lines.Add(Format('      "severity": "%s",', [EscapeJSONString(D.SeverityString)]));
        Lines.Add(Format('      "code": "%s",', [EscapeJSONString(D.Code)]));
        Lines.Add(Format('      "file": "%s",', [EscapeJSONString(D.FilePath)]));
        Lines.Add('      "range": {');
        Lines.Add(Format('        "start": { "line": %d, "col": %d },', [D.Line, D.Col]));
        Lines.Add(Format('        "end": { "line": %d, "col": %d }', [D.Line, D.EndCol]));
        Lines.Add('      },');
        Lines.Add(Format('      "message": "%s",', [EscapeJSONString(D.Message)]));

        // Spans
        Lines.Add('      "spans": [');
        for J := 0 to High(D.Spans) do
        begin
          Sp := D.Spans[J];
          if J < High(D.Spans) then CommaSpan := ',' else CommaSpan := '';
          if Sp.IsPrimary then BoolStr := 'true' else BoolStr := 'false';
          Lines.Add(Format('        { "file": "%s", "start_line": %d, "start_col": %d, "end_line": %d, "end_col": %d, "label": "%s", "is_primary": %s }%s',
            [EscapeJSONString(Sp.FilePath), Sp.StartLine, Sp.StartCol, Sp.EndLine, Sp.EndCol,
             EscapeJSONString(Sp.LabelText), BoolStr, CommaSpan]));
        end;
        Lines.Add('      ],');

        // Notes
        Lines.Add('      "notes": [');
        for J := 0 to D.Notes.Count - 1 do
        begin
          if J < D.Notes.Count - 1 then CommaNote := ',' else CommaNote := '';
          Lines.Add(Format('        "%s"%s', [EscapeJSONString(D.Notes[J]), CommaNote]));
        end;
        Lines.Add('      ],');

        // Help
        Lines.Add('      "help": [');
        for J := 0 to D.HelpLines.Count - 1 do
        begin
          if J < D.HelpLines.Count - 1 then CommaNote := ',' else CommaNote := '';
          Lines.Add(Format('        "%s"%s', [EscapeJSONString(D.HelpLines[J]), CommaNote]));
        end;
        Lines.Add('      ],');

        // Structured suggestions
        Lines.Add('      "suggestions": [');
        for J := 0 to High(D.Suggestions) do
        begin
          Sug := D.Suggestions[J];
          if J < High(D.Suggestions) then CommaSug := ',' else CommaSug := '';
          Lines.Add('        {');
          Lines.Add(Format('          "title": "%s",', [EscapeJSONString(Sug.Title)]));
          Lines.Add(Format('          "applicability": "%s",', [EscapeJSONString(ApplicabilityToString(Sug.Applicability))]));
          Lines.Add('          "edits": [');
          for K := 0 to High(Sug.Edits) do
          begin
            Ed := Sug.Edits[K];
            if K < High(Sug.Edits) then CommaEdit := ',' else CommaEdit := '';
            Lines.Add(Format('            { "file": "%s", "start_line": %d, "start_col": %d, "end_line": %d, "end_col": %d, "new_text": "%s" }%s',
              [EscapeJSONString(Ed.FilePath), Ed.StartLine, Ed.StartCol, Ed.EndLine, Ed.EndCol,
               EscapeJSONString(Ed.NewText), CommaEdit]));
          end;
          Lines.Add('          ]');
          Lines.Add(Format('        }%s', [CommaSug]));
        end;
        Lines.Add('      ]');
        Lines.Add(Format('    }%s', [CommaDiag]));
      end;
    end;
    Lines.Add('  ]');
    Lines.Add('}');
    Result := Lines.Text;
  finally
    Lines.Free;
  end;
end;

end.
