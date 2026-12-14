unit uDelSafeFuzzer;

{$mode objfpc}{$H+}

// =============================================================================
// uDelSafeFuzzer — LibFuzzer & Replay Test Harness (`delsafec fuzz`)
// -----------------------------------------------------------------------------
// Purpose:        Wraps user fuzz entrypoints into Clang libFuzzer or corpus
//                 --replay harnesses compiled under ASan/UBSan sanitizers.
// Inputs/Outputs: Fuzz target .dels -> instrumented native fuzzing executable.
// Used by:        delsafec.lpr
// Docs:           docs/compiler-guide/05_TOOLING_ECOSYSTEM.md
// =============================================================================

interface

uses
  SysUtils, Classes, uDelSafeToolchain;

type
  TFuzzEntryKind = (fekSpanUInt8, fekPtrLen, fekStringOrCStr);

function BuildFuzzDriverC(const BaseCCode, EntryName: string; EntryKind: TFuzzEntryKind; ReplayMode: Boolean): string;
function RunFuzzHarness(const BaseCCode, ModuleName, EntryName, BaseOutDir: string;
                        EntryKind: TFuzzEntryKind; const CorpusDir: string;
                        ReplayMode: Boolean; TimeSec, MaxRuns: Integer;
                        const SanitizeMode, CompilerChoice: string;
                        IncludePaths, ExtraCSources, LibDirs, Libs, ExtraCFlags: TStrings): Boolean;

implementation

procedure CollectFilesRecursive(const Dir: string; OutFiles: TStrings);
var
  SR: TSearchRec;
  Path: string;
begin
  Path := IncludeTrailingPathDelimiter(Dir);
  if FindFirst(Path + '*', faAnyFile, SR) = 0 then
  begin
    try
      repeat
        if (SR.Name = '.') or (SR.Name = '..') then Continue;
        if (SR.Attr and faDirectory) <> 0 then
          CollectFilesRecursive(Path + SR.Name, OutFiles)
        else
          OutFiles.Add(Path + SR.Name);
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
  end;
end;

function BuildInvokeStmt(const EntryName: string; EntryKind: TFuzzEntryKind; const BufVar, SizeVar: string): string;
begin
  case EntryKind of
    fekSpanUInt8:
      Result :=
        '    DelSafeSpan_UInt8 _delsafe_sp;' + LineEnding +
        Format('    _delsafe_sp.ptr = (uint8_t*)%s;', [BufVar]) + LineEnding +
        Format('    _delsafe_sp.len = (size_t)%s;', [SizeVar]) + LineEnding +
        Format('    %s(_delsafe_sp);', [EntryName]);
    fekPtrLen:
      Result := Format('    %s((uint8_t*)%s, (uintptr_t)%s);', [EntryName, BufVar, SizeVar]);
    fekStringOrCStr:
      Result :=
        Format('    char* _delsafe_str = (char*)malloc((size_t)%s + 1);', [SizeVar]) + LineEnding +
        '    if (_delsafe_str) {' + LineEnding +
        Format('        if (%s > 0) memcpy(_delsafe_str, %s, (size_t)%s);', [SizeVar, BufVar, SizeVar]) + LineEnding +
        Format('        _delsafe_str[%s] = ''\0'';', [SizeVar]) + LineEnding +
        Format('        %s((const char*)_delsafe_str);', [EntryName]) + LineEnding +
        '        free(_delsafe_str);' + LineEnding +
        '    }';
  end;
end;

function BuildFuzzDriverC(const BaseCCode, EntryName: string; EntryKind: TFuzzEntryKind; ReplayMode: Boolean): string;
var
  SL: TStringList;
  I, Depth, WasmEndifLine, LastIncludeLine, InsertIdx: Integer;
  TrimL,TrackerCode, Driver, ModifiedBase: string;
  InWasmIf: Boolean;
begin
  WasmEndifLine := -1;
  LastIncludeLine := -1;
  Depth := 0;
  InWasmIf := False;

  SL := TStringList.Create;
  try
    SL.Text := BaseCCode;
    for I := 0 to SL.Count - 1 do
    begin
      TrimL := Trim(SL[I]);
      if Pos('#include ', TrimL) = 1 then
        LastIncludeLine := I;
      if (not InWasmIf) and (Pos('#if defined(__wasm__)', TrimL) = 1) then
      begin
        InWasmIf := True;
        Depth := 1;
      end
      else if InWasmIf then
      begin
        if (Pos('#if', TrimL) = 1) then
          Inc(Depth)
        else if (Pos('#endif', TrimL) = 1) then
        begin
          Dec(Depth);
          if Depth <= 0 then
          begin
            WasmEndifLine := I;
            InWasmIf := False;
            Break;
          end;
        end;
      end;
    end;

    if WasmEndifLine >= 0 then
      InsertIdx := WasmEndifLine + 1
    else if LastIncludeLine >= 0 then
      InsertIdx := LastIncludeLine + 1
    else
      InsertIdx := 0;
    if InsertIdx > SL.Count then InsertIdx := SL.Count;

    TrackerCode :=
      '/* === DelSafe Per-Iteration Fuzz Allocation Tracker === */' + LineEnding +
      'static void** _delsafe_fuzz_ptrs = NULL;' + LineEnding +
      'static size_t _delsafe_fuzz_cnt = 0;' + LineEnding +
      'static size_t _delsafe_fuzz_cap = 0;' + LineEnding +
      'static int _delsafe_fuzz_tracking = 0;' + LineEnding +
      'static void _delsafe_fuzz_record(void* p) {' + LineEnding +
      '    if (!p || !_delsafe_fuzz_tracking) return;' + LineEnding +
      '    if (_delsafe_fuzz_cnt >= _delsafe_fuzz_cap) {' + LineEnding +
      '        size_t nc = _delsafe_fuzz_cap ? (_delsafe_fuzz_cap * 2) : 256;' + LineEnding +
      '        void** np = (void**)realloc(_delsafe_fuzz_ptrs, nc * sizeof(void*));' + LineEnding +
      '        if (!np) return;' + LineEnding +
      '        _delsafe_fuzz_ptrs = np;' + LineEnding +
      '        _delsafe_fuzz_cap = nc;' + LineEnding +
      '    }' + LineEnding +
      '    _delsafe_fuzz_ptrs[_delsafe_fuzz_cnt++] = p;' + LineEnding +
      '}' + LineEnding +
      'static void _delsafe_fuzz_unrecord(void* p) {' + LineEnding +
      '    if (!p || !_delsafe_fuzz_tracking) return;' + LineEnding +
      '    for (size_t i = _delsafe_fuzz_cnt; i > 0; i--) {' + LineEnding +
      '        if (_delsafe_fuzz_ptrs[i - 1] == p) {' + LineEnding +
      '            _delsafe_fuzz_ptrs[i - 1] = _delsafe_fuzz_ptrs[--_delsafe_fuzz_cnt];' + LineEnding +
      '            return;' + LineEnding +
      '        }' + LineEnding +
      '    }' + LineEnding +
      '}' + LineEnding +
      'static void* _delsafe_fuzz_malloc(size_t sz) {' + LineEnding +
      '    void* p = malloc(sz);' + LineEnding +
      '    _delsafe_fuzz_record(p);' + LineEnding +
      '    return p;' + LineEnding +
      '}' + LineEnding +
      'static void* _delsafe_fuzz_calloc(size_t n, size_t sz) {' + LineEnding +
      '    void* p = calloc(n, sz);' + LineEnding +
      '    _delsafe_fuzz_record(p);' + LineEnding +
      '    return p;' + LineEnding +
      '}' + LineEnding +
      'static void* _delsafe_fuzz_realloc(void* p, size_t sz) {' + LineEnding +
      '    if (sz == 0) { _delsafe_fuzz_unrecord(p); return realloc(p, 0); }' + LineEnding +
      '    void* np = realloc(p, sz);' + LineEnding +
      '    if (np) {' + LineEnding +
      '        if (p) _delsafe_fuzz_unrecord(p);' + LineEnding +
      '        _delsafe_fuzz_record(np);' + LineEnding +
      '    }' + LineEnding +
      '    return np;' + LineEnding +
      '}' + LineEnding +
      'static void _delsafe_fuzz_free(void* p) {' + LineEnding +
      '    if (!p) return;' + LineEnding +
      '    _delsafe_fuzz_unrecord(p);' + LineEnding +
      '    free(p);' + LineEnding +
      '}' + LineEnding +
      'static void _delsafe_fuzz_begin_iter(void) {' + LineEnding +
      '    _delsafe_fuzz_cnt = 0;' + LineEnding +
      '    _delsafe_fuzz_tracking = 1;' + LineEnding +
      '}' + LineEnding +
      'static void _delsafe_fuzz_end_iter(void) {' + LineEnding +
      '    _delsafe_fuzz_tracking = 0;' + LineEnding +
      '    for (size_t i = 0; i < _delsafe_fuzz_cnt; i++) {' + LineEnding +
      '        free(_delsafe_fuzz_ptrs[i]);' + LineEnding +
      '    }' + LineEnding +
      '    _delsafe_fuzz_cnt = 0;' + LineEnding +
      '}' + LineEnding +
      '#define malloc(sz) _delsafe_fuzz_malloc(sz)' + LineEnding +
      '#define calloc(n, sz) _delsafe_fuzz_calloc((n), (sz))' + LineEnding +
      '#define realloc(p, sz) _delsafe_fuzz_realloc((p), (sz))' + LineEnding +
      '#define free(p) _delsafe_fuzz_free(p)';

    SL.Insert(InsertIdx, TrackerCode);
    ModifiedBase := SL.Text;
  finally
    SL.Free;
  end;

  Driver := LineEnding +
    '/* === DelSafe Integrated Fuzz Harness === */' + LineEnding +
    '#undef malloc' + LineEnding +
    '#undef calloc' + LineEnding +
    '#undef realloc' + LineEnding +
    '#undef free' + LineEnding +
    '#include <stddef.h>' + LineEnding +
    '#include <stdint.h>' + LineEnding +
    '#include <stdio.h>' + LineEnding +
    '#include <stdlib.h>' + LineEnding +
    '#include <string.h>' + LineEnding + LineEnding;

  if ReplayMode then
  begin
    Driver := Driver +
      'static int _delsafe_replay_file(const char* path) {' + LineEnding +
      '    FILE* f = fopen(path, "rb");' + LineEnding +
      '    if (!f) { fprintf(stderr, "fuzz replay: cannot open %s\n", path); return 1; }' + LineEnding +
      '    if (fseek(f, 0, SEEK_END) != 0) { fclose(f); return 1; }' + LineEnding +
      '    long sz = ftell(f);' + LineEnding +
      '    if (sz < 0) sz = 0;' + LineEnding +
      '    if (fseek(f, 0, SEEK_SET) != 0) { fclose(f); return 1; }' + LineEnding +
      '    size_t n = (size_t)sz;' + LineEnding +
      '    uint8_t* buf = (uint8_t*)malloc(n > 0 ? n : 1);' + LineEnding +
      '    if (!buf) { fclose(f); return 1; }' + LineEnding +
      '    if (n > 0) {' + LineEnding +
      '        size_t got = fread(buf, 1, n, f);' + LineEnding +
      '        if (got < n) n = got;' + LineEnding +
      '    }' + LineEnding +
      '    fclose(f);' + LineEnding +
      '    _delsafe_fuzz_begin_iter();' + LineEnding +
      BuildInvokeStmt(EntryName, EntryKind, 'buf', 'n') + LineEnding +
      '    _delsafe_fuzz_end_iter();' + LineEnding +
      '    free(buf);' + LineEnding +
      '    return 0;' + LineEnding +
      '}' + LineEnding + LineEnding +
      'int main(int argc, char** argv) {' + LineEnding +
      '    int i;' + LineEnding +
      '    for (i = 1; i < argc; i++) {' + LineEnding +
      '        if (_delsafe_replay_file(argv[i]) != 0) return 1;' + LineEnding +
      '    }' + LineEnding +
      '    printf("Replayed %d corpus inputs (0 crashes)\n", argc > 1 ? (argc - 1) : 0);' + LineEnding +
      '    return 0;' + LineEnding +
      '}' + LineEnding;
  end
  else
  begin
    Driver := Driver +
      'int LLVMFuzzerTestOneInput(const uint8_t* data, size_t size) {' + LineEnding +
      '    if (!data && size > 0) return 0;' + LineEnding +
      '    _delsafe_fuzz_begin_iter();' + LineEnding +
      BuildInvokeStmt(EntryName, EntryKind, 'data', 'size') + LineEnding +
      '    _delsafe_fuzz_end_iter();' + LineEnding +
      '    return 0;' + LineEnding +
      '}' + LineEnding;
  end;

  Result := ModifiedBase + Driver;
end;

function RunFuzzHarness(const BaseCCode, ModuleName, EntryName, BaseOutDir: string;
                        EntryKind: TFuzzEntryKind; const CorpusDir: string;
                        ReplayMode: Boolean; TimeSec, MaxRuns: Integer;
                        const SanitizeMode, CompilerChoice: string;
                        IncludePaths, ExtraCSources, LibDirs, Libs, ExtraCFlags: TStrings): Boolean;
var
  Info: TToolchainInfo;
  GenDir, BinDir, CFile, ExeFile, CompileLog, EffSanMode, EffComp, NoteOrErr, RunParams, RunOut: string;
  CombinedSL, CorpusFiles, FlagsList: TStringList;
  I, RunCode: Integer;
begin
  Result := False;
  Info := DetectToolchain;

  GenDir := IncludeTrailingPathDelimiter(BaseOutDir) + 'generated' + PathDelim + 'fuzz';
  BinDir := IncludeTrailingPathDelimiter(BaseOutDir) + 'bin' + PathDelim + 'fuzz';
  ForceDirectories(GenDir);
  ForceDirectories(BinDir);

  CFile := GenDir + PathDelim + ModuleName + '_fuzz.c';
  ExeFile := BinDir + PathDelim + ModuleName + '_fuzz' + {$IFDEF MSWINDOWS}'.exe'{$ELSE}''{$ENDIF};

  CombinedSL := TStringList.Create;
  CorpusFiles := TStringList.Create;
  FlagsList := TStringList.Create;
  try
    if Assigned(ExtraCFlags) then
      FlagsList.AddStrings(ExtraCFlags);

    if ReplayMode then
    begin
      if (CorpusDir = '') or (not DirectoryExists(CorpusDir)) then
      begin
        WriteLn(ErrOutput, 'Error: Fuzz corpus directory not found: ', CorpusDir);
        Exit(False);
      end;
      CollectFilesRecursive(CorpusDir, CorpusFiles);
      CorpusFiles.Sort;
      if CorpusFiles.Count = 0 then
      begin
        WriteLn(ErrOutput, 'Error: No seed corpus files found in: ', CorpusDir);
        Exit(False);
      end;

      EffSanMode := Trim(SanitizeMode);
      if EffSanMode = '' then
      begin
        {$IFDEF MSWINDOWS}
        EffSanMode := 'undefined';
        {$ELSE}
        EffSanMode := 'all';
        {$ENDIF}
      end;

      EffComp := LowerCase(Trim(CompilerChoice));
      if (EffComp <> 'clang') and (EffComp <> 'gcc') then EffComp := 'gcc';

      if not ProbeSanitizerFlags(EffComp, EffSanMode, Info, FlagsList, NoteOrErr) then
      begin
        WriteLn(ErrOutput, 'Fuzz Replay Error: ', NoteOrErr);
        Exit(False);
      end;
      if NoteOrErr <> '' then
        WriteLn('  [fuzz] Note: ', NoteOrErr);
    end
    else
    begin
      if not ProbeLibFuzzerSupport(Info, NoteOrErr) then
      begin
        WriteLn(ErrOutput, 'Fuzzing Error: ', NoteOrErr);
        Exit(False);
      end;
      EffComp := 'clang';
      EffSanMode := Trim(SanitizeMode);
      if (EffSanMode = '') or (LowerCase(EffSanMode) = 'all') then
        FlagsList.Add('-fsanitize=fuzzer,address,undefined')
      else
        FlagsList.Add('-fsanitize=fuzzer,' + LowerCase(EffSanMode));
      FlagsList.Add('-fno-omit-frame-pointer');
      FlagsList.Add('-g');
      if CorpusDir <> '' then
        ForceDirectories(CorpusDir);
    end;

    CombinedSL.Text := BuildFuzzDriverC(BaseCCode, EntryName, EntryKind, ReplayMode);
    CombinedSL.SaveToFile(CFile);

    CompileLog := '';
    if not CompileWithC(EffComp, CFile, ExeFile, CompileLog, False,
                        IncludePaths, ExtraCSources, LibDirs, Libs, FlagsList) then
    begin
      WriteLn(ErrOutput, 'Fuzz harness C compilation failed:');
      WriteLn(ErrOutput, CompileLog);
      Exit(False);
    end;

    if ReplayMode then
    begin
      RunParams := '';
      for I := 0 to CorpusFiles.Count - 1 do
      begin
        if I > 0 then RunParams := RunParams + ' ';
        RunParams := RunParams + '"' + CorpusFiles[I] + '"';
      end;
      WriteLn(Format('  [fuzz-replay] %s (%s, %d seed inputs)...', [ModuleName, EffSanMode, CorpusFiles.Count]));
    end
    else
    begin
      RunParams := '"' + CorpusDir + '"';
      if MaxRuns > 0 then
        RunParams := RunParams + Format(' -runs=%d', [MaxRuns])
      else
        RunParams := RunParams + Format(' -max_total_time=%d', [TimeSec]);
      RunParams := RunParams + ' -rss_limit_mb=1024 -max_len=4096';
      WriteLn(Format('  [libFuzzer] %s (%ds max)...', [ModuleName, TimeSec]));
    end;

    RunCode := RunProcessCaptureExact(ExeFile, RunParams, Info.MSYS2BinDir, RunOut, True, True, 'ASAN_OPTIONS', 'detect_leaks=0');
    if Trim(RunOut) <> '' then
      WriteLn(TrimRight(RunOut));
    Result := (RunCode = 0);
  finally
    FlagsList.Free;
    CorpusFiles.Free;
    CombinedSL.Free;
  end;
end;

end.
