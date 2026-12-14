const vscode = require('vscode');
const { spawn } = require('child_process');
const path = require('path');
const fs = require('fs');

/** @type {vscode.DiagnosticCollection} */
let diagnosticCollection;

/** @type {import('child_process').ChildProcessWithoutNullStreams | null} */
let lspProcess = null;

let reqId = 1;
const pendingRequests = new Map();
let incomingBuffer = Buffer.alloc(0);

/**
 * Finds the path to the delsafec compiler executable.
 */
function getCompilerPath() {
    const config = vscode.workspace.getConfiguration('delsafe');
    const customPath = config.get('compilerPath');
    if (customPath && fs.existsSync(customPath)) {
        return customPath;
    }

    const workspaceFolders = vscode.workspace.workspaceFolders;
    if (workspaceFolders && workspaceFolders.length > 0) {
        const root = workspaceFolders[0].uri.fsPath;
        const localBin = path.join(root, 'bin', process.platform === 'win32' ? 'delsafec.exe' : 'delsafec');
        if (fs.existsSync(localBin)) {
            return localBin;
        }
    }

    return 'delsafec';
}

/**
 * Sends a JSON-RPC message formatted per the LSP protocol.
 */
function sendLSP(msg) {
    if (!lspProcess || !lspProcess.stdin || !lspProcess.stdin.writable) return;
    const json = JSON.stringify(msg);
    const data = `Content-Length: ${Buffer.byteLength(json, 'utf8')}\r\n\r\n${json}`;
    lspProcess.stdin.write(data, 'utf8');
}

/**
 * Sends an LSP request and awaits the response.
 */
function requestLSP(method, params) {
    return new Promise(resolve => {
        if (!lspProcess) return resolve(null);
        const id = reqId++;
        const timer = setTimeout(() => {
            if (pendingRequests.has(id)) {
                pendingRequests.delete(id);
                resolve(null);
            }
        }, 3000);

        pendingRequests.set(id, (res) => {
            clearTimeout(timer);
            resolve(res);
        });

        sendLSP({ jsonrpc: '2.0', id, method, params });
    });
}

/**
 * Handles the byte stream received from the LSP server.
 */
function handleIncomingData(chunk) {
    incomingBuffer = Buffer.concat([incomingBuffer, chunk]);

    while (true) {
        const headerEnd = incomingBuffer.indexOf('\r\n\r\n');
        if (headerEnd === -1) break;

        const headerStr = incomingBuffer.subarray(0, headerEnd).toString('utf8');
        const match = headerStr.match(/Content-Length:\s*(\d+)/i);
        if (!match) {
            incomingBuffer = incomingBuffer.subarray(headerEnd + 4);
            continue;
        }

        const length = parseInt(match[1], 10);
        const bodyStart = headerEnd + 4;
        if (incomingBuffer.length < bodyStart + length) {
            break; // Wait for full payload
        }

        const bodyBuf = incomingBuffer.subarray(bodyStart, bodyStart + length);
        incomingBuffer = incomingBuffer.subarray(bodyStart + length);

        try {
            const msg = JSON.parse(bodyBuf.toString('utf8'));
            if (msg.id !== undefined && pendingRequests.has(msg.id)) {
                const resolve = pendingRequests.get(msg.id);
                pendingRequests.delete(msg.id);
                resolve(msg.result);
            } else if (msg.method === 'textDocument/publishDiagnostics') {
                handlePublishDiagnostics(msg.params);
            }
        } catch (e) {
            console.error('[DelSafe LSP] Failed to parse JSON payload:', e);
        }
    }
}

/**
 * Publishes real-time diagnostics in VS Code / Antigravity IDE.
 */
function handlePublishDiagnostics(params) {
    if (!diagnosticCollection || !params || !params.uri) return;
    const uri = vscode.Uri.parse(params.uri);
    const diags = (params.diagnostics || []).map(d => {
        const startLine = Math.max(0, d.range.start.line);
        const startChar = Math.max(0, d.range.start.character);
        const endLine = Math.max(0, d.range.end.line);
        const endChar = Math.max(startChar + 1, d.range.end.character);

        const diag = new vscode.Diagnostic(
            new vscode.Range(startLine, startChar, endLine, endChar),
            d.message,
            vscode.DiagnosticSeverity.Error
        );
        diag.code = d.code;
        diag.source = d.source || 'delsafe-lsp';
        return diag;
    });

    diagnosticCollection.set(uri, diags);
}

/**
 * Spawns the native DelSafe LSP server process (delsafec --lsp).
 */
function startLSPServer(context) {
    const compiler = getCompilerPath();
    const cwd = vscode.workspace.workspaceFolders && vscode.workspace.workspaceFolders.length > 0
        ? vscode.workspace.workspaceFolders[0].uri.fsPath
        : undefined;

    try {
        lspProcess = spawn(compiler, ['--lsp'], { cwd });

        lspProcess.stdout.on('data', chunk => {
            handleIncomingData(chunk);
        });

        lspProcess.stderr.on('data', data => {
            console.log(`[DelSafe LSP Log]: ${data.toString()}`);
        });

        lspProcess.on('error', err => {
            console.error('[DelSafe LSP] Process error:', err);
        });

        lspProcess.on('exit', code => {
            console.log(`[DelSafe LSP] Server exited with code ${code}`);
            lspProcess = null;
        });

        // Send 'initialize' request
        const folders = (vscode.workspace.workspaceFolders || []).map(f => ({
            uri: f.uri.toString(),
            name: f.name
        }));
        sendLSP({
            jsonrpc: '2.0',
            id: reqId++,
            method: 'initialize',
            params: {
                processId: process.pid,
                rootUri: folders.length > 0 ? folders[0].uri : null,
                workspaceFolders: folders,
                capabilities: {
                    workspace: {
                        symbol: { dynamicRegistration: false }
                    },
                    textDocument: {
                        completion: {},
                        hover: {},
                        definition: {},
                        references: {},
                        inlayHint: {},
                        signatureHelp: {
                            signatureInformation: {
                                parameterInformation: { labelOffsetSupport: false }
                            }
                        },
                        semanticTokens: {
                            requests: { full: true }
                        },
                        documentSymbol: { hierarchicalDocumentSymbolSupport: true }
                    }
                }
            }
        });

        // Send didOpen immediately for any already-open DelSafe documents
        vscode.workspace.textDocuments.forEach(doc => {
            if (doc.languageId === 'delsafe') {
                sendLSP({
                    jsonrpc: '2.0',
                    method: 'textDocument/didOpen',
                    params: {
                        textDocument: {
                            uri: doc.uri.toString(),
                            text: doc.getText(),
                            version: doc.version
                        }
                    }
                });
            }
        });

    } catch (e) {
        console.error('[DelSafe LSP] Failed to start server process:', e);
    }
}

/**
 * Converts a 1-based LSP DocumentSymbol recursively into a VS Code DocumentSymbol.
 */
function toVSCodeDocumentSymbol(sym) {
    const startLine = Math.max(0, (sym.range && sym.range.start && sym.range.start.line) || 0);
    const startChar = Math.max(0, (sym.range && sym.range.start && sym.range.start.character) || 0);
    const endLine = Math.max(startLine, (sym.range && sym.range.end && sym.range.end.line) || startLine);
    const endChar = Math.max(
        endLine === startLine ? startChar + 1 : 0,
        (sym.range && sym.range.end && sym.range.end.character) || 0
    );
    const fullRange = new vscode.Range(startLine, startChar, endLine, endChar);

    const selRaw = sym.selectionRange || sym.range;
    let selStartLine = Math.max(startLine, (selRaw && selRaw.start && selRaw.start.line) || startLine);
    let selStartChar = Math.max(0, (selRaw && selRaw.start && selRaw.start.character) || startChar);
    if (selStartLine > endLine) selStartLine = endLine;
    if (selStartLine === startLine && selStartChar < startChar) selStartChar = startChar;

    let selEndLine = Math.max(selStartLine, (selRaw && selRaw.end && selRaw.end.line) || selStartLine);
    if (selEndLine > endLine) selEndLine = endLine;
    let selEndChar = Math.max(
        selEndLine === selStartLine ? selStartChar + 1 : 0,
        (selRaw && selRaw.end && selRaw.end.character) || selStartChar + 1
    );
    if (selEndLine === endLine && selEndChar > endChar) selEndChar = endChar;
    if (selEndLine === selStartLine && selEndChar < selStartChar) selStartChar = selEndChar;

    const selRange = new vscode.Range(selStartLine, selStartChar, selEndLine, selEndChar);
    // LSP SymbolKind is 1-based; vscode.SymbolKind is 0-based.
    const kind = Math.max(0, Math.min(25, ((sym.kind || 13) - 1)));
    const ds = new vscode.DocumentSymbol(
        sym.name || '<anonymous>',
        sym.detail || '',
        kind,
        fullRange,
        selRange
    );
    if (Array.isArray(sym.children) && sym.children.length > 0) {
        ds.children = sym.children.map(toVSCodeDocumentSymbol);
    }
    return ds;
}

/**
 * Extension activation
 * @param {vscode.ExtensionContext} context 
 */
function activate(context) {
    diagnosticCollection = vscode.languages.createDiagnosticCollection('delsafe');
    context.subscriptions.push(diagnosticCollection);

    // Start native DelSafe LSP server
    startLSPServer(context);

    // Real-time document synchronization (didOpen, didChange, didClose)
    context.subscriptions.push(
        vscode.workspace.onDidOpenTextDocument(doc => {
            if (doc.languageId === 'delsafe') {
                sendLSP({
                    jsonrpc: '2.0',
                    method: 'textDocument/didOpen',
                    params: {
                        textDocument: {
                            uri: doc.uri.toString(),
                            text: doc.getText(),
                            version: doc.version
                        }
                    }
                });
            }
        }),

        vscode.workspace.onDidChangeTextDocument(e => {
            if (e.document.languageId === 'delsafe') {
                sendLSP({
                    jsonrpc: '2.0',
                    method: 'textDocument/didChange',
                    params: {
                        textDocument: {
                            uri: e.document.uri.toString(),
                            version: e.document.version
                        },
                        contentChanges: [
                            { text: e.document.getText() }
                        ]
                    }
                });
            }
        }),

        vscode.workspace.onDidCloseTextDocument(doc => {
            if (doc.languageId === 'delsafe') {
                diagnosticCollection.delete(doc.uri);
                sendLSP({
                    jsonrpc: '2.0',
                    method: 'textDocument/didClose',
                    params: {
                        textDocument: {
                            uri: doc.uri.toString()
                        }
                    }
                });
            }
        })
    );

    // Smart Autocompletion provider (CompletionItemProvider)
    context.subscriptions.push(
        vscode.languages.registerCompletionItemProvider('delsafe', {
            async provideCompletionItems(document, position) {
                const res = await requestLSP('textDocument/completion', {
                    textDocument: { uri: document.uri.toString() },
                    position: { line: position.line, character: position.character }
                });

                if (!Array.isArray(res)) return [];

                return res.map(item => {
                    let kind = vscode.CompletionItemKind.Keyword;
                    if (item.kind === 3) kind = vscode.CompletionItemKind.Function;
                    else if (item.kind === 7) kind = vscode.CompletionItemKind.Class;
                    else if (item.kind === 14) kind = vscode.CompletionItemKind.Keyword;

                    const ci = new vscode.CompletionItem(item.label, kind);
                    if (item.detail) ci.detail = item.detail;
                    return ci;
                });
            }
        }, '.', ':')
    );

    // Hover Documentation provider (HoverProvider)
    context.subscriptions.push(
        vscode.languages.registerHoverProvider('delsafe', {
            async provideHover(document, position) {
                const res = await requestLSP('textDocument/hover', {
                    textDocument: { uri: document.uri.toString() },
                    position: { line: position.line, character: position.character }
                });

                if (!res || !res.contents) return null;
                return new vscode.Hover(new vscode.MarkdownString(res.contents.value));
            }
        })
    );

    // Go-to-Definition provider (DefinitionProvider)
    context.subscriptions.push(
        vscode.languages.registerDefinitionProvider('delsafe', {
            async provideDefinition(document, position) {
                const res = await requestLSP('textDocument/definition', {
                    textDocument: { uri: document.uri.toString() },
                    position: { line: position.line, character: position.character }
                });

                if (!res || !res.range) return null;
                return new vscode.Location(
                    vscode.Uri.parse(res.uri),
                    new vscode.Range(
                        res.range.start.line,
                        res.range.start.character,
                        res.range.end.line,
                        res.range.end.character
                    )
                );
            }
        }),

        // Outline / Breadcrumbs / Go-to-Symbol provider (DocumentSymbolProvider)
        vscode.languages.registerDocumentSymbolProvider('delsafe', {
            async provideDocumentSymbols(document) {
                const res = await requestLSP('textDocument/documentSymbol', {
                    textDocument: { uri: document.uri.toString() }
                });

                if (!Array.isArray(res)) return [];
                return res.map(toVSCodeDocumentSymbol);
            }
        }),

        // Document Formatting provider (Shift+Alt+F / formatOnSave)
        vscode.languages.registerDocumentFormattingEditProvider('delsafe', {
            async provideDocumentFormattingEdits(document) {
                const res = await requestLSP('textDocument/formatting', {
                    textDocument: { uri: document.uri.toString() },
                    options: { tabSize: 4, insertSpaces: true }
                });

                if (!Array.isArray(res)) return [];
                return res.map(e => new vscode.TextEdit(
                    new vscode.Range(
                        e.range.start.line,
                        e.range.start.character,
                        e.range.end.line,
                        e.range.end.character
                    ),
                    e.newText
                ));
            }
        }),

        // Safe Refactoring provider (Rename / F2)
        vscode.languages.registerRenameProvider('delsafe', {
            async provideRenameEdits(document, position, newName) {
                const res = await requestLSP('textDocument/rename', {
                    textDocument: { uri: document.uri.toString() },
                    position: { line: position.line, character: position.character },
                    newName
                });

                if (!res || !res.changes) return null;
                const we = new vscode.WorkspaceEdit();
                for (const [uriStr, edits] of Object.entries(res.changes)) {
                    const uri = vscode.Uri.parse(uriStr);
                    for (const e of edits) {
                        we.replace(
                            uri,
                            new vscode.Range(
                                e.range.start.line,
                                e.range.start.character,
                                e.range.end.line,
                                e.range.end.character
                            ),
                            e.newText
                        );
                    }
                }
                return we;
            }
        }),

        // Quick-Fix Code Actions provider (Ctrl+.)
        vscode.languages.registerCodeActionsProvider('delsafe', {
            async provideCodeActions(document, range, context) {
                const res = await requestLSP('textDocument/codeAction', {
                    textDocument: { uri: document.uri.toString() },
                    range: {
                        start: { line: range.start.line, character: range.start.character },
                        end: { line: range.end.line, character: range.end.character }
                    },
                    context: {
                        diagnostics: context.diagnostics.map(d => ({
                            message: d.message,
                            code: d.code,
                            range: {
                                start: { line: d.range.start.line, character: d.range.start.character },
                                end: { line: d.range.end.line, character: d.range.end.character }
                            }
                        }))
                    }
                });

                if (!Array.isArray(res)) return [];
                return res.map(ca => {
                    const action = new vscode.CodeAction(ca.title, vscode.CodeActionKind.QuickFix);
                    action.isPreferred = ca.isPreferred || false;
                    if (ca.edit && ca.edit.changes) {
                        action.edit = new vscode.WorkspaceEdit();
                        for (const [uriStr, edits] of Object.entries(ca.edit.changes)) {
                            const uri = vscode.Uri.parse(uriStr);
                            for (const e of edits) {
                                action.edit.replace(
                                    uri,
                                    new vscode.Range(
                                        e.range.start.line,
                                        e.range.start.character,
                                        e.range.end.line,
                                        e.range.end.character
                                    ),
                                    e.newText
                                );
                            }
                        }
                    }
                    return action;
                });
            }
        }),

        // Find All References provider (Shift+F12)
        vscode.languages.registerReferenceProvider('delsafe', {
            async provideReferences(document, position, context) {
                const res = await requestLSP('textDocument/references', {
                    textDocument: { uri: document.uri.toString() },
                    position: { line: position.line, character: position.character },
                    context: { includeDeclaration: context ? context.includeDeclaration : true }
                });

                if (!Array.isArray(res)) return [];
                return res.map(loc => new vscode.Location(
                    vscode.Uri.parse(loc.uri),
                    new vscode.Range(
                        loc.range.start.line,
                        loc.range.start.character,
                        loc.range.end.line,
                        loc.range.end.character
                    )
                ));
            }
        }),

        // Inlay Hints provider (inferred types and borrow/take parameter hints)
        vscode.languages.registerInlayHintsProvider('delsafe', {
            async provideInlayHints(document, range) {
                const res = await requestLSP('textDocument/inlayHint', {
                    textDocument: { uri: document.uri.toString() },
                    range: {
                        start: { line: range.start.line, character: range.start.character },
                        end: { line: range.end.line, character: range.end.character }
                    }
                });

                if (!Array.isArray(res)) return [];
                return res.map(h => {
                    const kind = h.kind === 1
                        ? vscode.InlayHintKind.Type
                        : vscode.InlayHintKind.Parameter;
                    const ih = new vscode.InlayHint(
                        new vscode.Position(h.position.line, h.position.character),
                        typeof h.label === 'string' ? h.label : String(h.label || ''),
                        kind
                    );
                    ih.paddingLeft = Boolean(h.paddingLeft);
                    ih.paddingRight = Boolean(h.paddingRight);
                    if (h.tooltip && h.tooltip.value) {
                        ih.tooltip = new vscode.MarkdownString(h.tooltip.value);
                    }
                    return ih;
                });
            }
        }),

        // Signature Help provider (Ctrl+Shift+Space / parameter hints)
        vscode.languages.registerSignatureHelpProvider('delsafe', {
            async provideSignatureHelp(document, position) {
                const res = await requestLSP('textDocument/signatureHelp', {
                    textDocument: { uri: document.uri.toString() },
                    position: { line: position.line, character: position.character }
                });

                if (!res || !Array.isArray(res.signatures) || res.signatures.length === 0) return null;
                const sh = new vscode.SignatureHelp();
                sh.activeSignature = res.activeSignature || 0;
                sh.activeParameter = res.activeParameter || 0;
                sh.signatures = res.signatures.map(s => {
                    const si = new vscode.SignatureInformation(
                        s.label,
                        s.documentation && s.documentation.value
                            ? new vscode.MarkdownString(s.documentation.value)
                            : undefined
                    );
                    si.parameters = (s.parameters || []).map(p => new vscode.ParameterInformation(p.label));
                    return si;
                });
                return sh;
            }
        }, '(', ','),

        // Semantic Tokens provider (full-document compiler-backed highlighting)
        vscode.languages.registerDocumentSemanticTokensProvider('delsafe', {
            async provideDocumentSemanticTokens(document) {
                const res = await requestLSP('textDocument/semanticTokens/full', {
                    textDocument: { uri: document.uri.toString() }
                });

                if (!res || !Array.isArray(res.data)) return new vscode.SemanticTokens(new Uint32Array(0));
                return new vscode.SemanticTokens(new Uint32Array(res.data));
            }
        }, new vscode.SemanticTokensLegend(
            [
                'keyword', 'type', 'struct', 'enum', 'enumMember', 'interface',
                'function', 'method', 'parameter', 'variable', 'property',
                'number', 'string', 'operator', 'namespace', 'modifier'
            ],
            ['declaration', 'readonly', 'defaultLibrary', 'modification']
        )),

        // Workspace Symbol provider (Ctrl+T)
        vscode.languages.registerWorkspaceSymbolProvider({
            async provideWorkspaceSymbols(query) {
                const res = await requestLSP('workspace/symbol', { query: query || '' });
                if (!Array.isArray(res)) return [];
                return res.map(sym => {
                    const kind = Math.max(0, Math.min(25, ((sym.kind || 13) - 1)));
                    const loc = sym.location && sym.location.range
                        ? new vscode.Location(
                            vscode.Uri.parse(sym.location.uri),
                            new vscode.Range(
                                sym.location.range.start.line,
                                sym.location.range.start.character,
                                sym.location.range.end.line,
                                sym.location.range.end.character
                            )
                        )
                        : undefined;
                    return new vscode.SymbolInformation(sym.name, kind, sym.containerName || '', loc);
                });
            }
        })
    );

    // Command: Initialize DelSafe Project
    context.subscriptions.push(
        vscode.commands.registerCommand('delsafe.initProject', async () => {
            const name = await vscode.window.showInputBox({
                prompt: 'Name of the new DelSafe project (leave blank to initialize in the current folder):',
                placeHolder: 'my_project'
            });
            if (name === undefined) return; // Cancelled

            const compiler = getCompilerPath();
            const term = vscode.window.createTerminal('DelSafe (Init)');
            term.show();
            term.sendText(`"${compiler}" init ${name.trim()}`);
        })
    );

    // Command: Build Project
    context.subscriptions.push(
        vscode.commands.registerCommand('delsafe.buildProject', () => {
            const compiler = getCompilerPath();
            const term = vscode.window.createTerminal('DelSafe Build');
            term.show();
            term.sendText(`"${compiler}" build`);
        })
    );

    // Command: Run Project
    context.subscriptions.push(
        vscode.commands.registerCommand('delsafe.runProject', () => {
            const compiler = getCompilerPath();
            const term = vscode.window.createTerminal('DelSafe Run');
            term.show();
            term.sendText(`"${compiler}" run`);
        })
    );

    // Command: Compile via Pascal
    context.subscriptions.push(
        vscode.commands.registerCommand('delsafe.compilePascal', () => {
            const editor = vscode.window.activeTextEditor;
            if (!editor) {
                vscode.window.showWarningMessage('No DelSafe file is currently open in the editor.');
                return;
            }
            const compiler = getCompilerPath();
            const term = vscode.window.createTerminal('DelSafe Build (Pascal)');
            term.show();
            term.sendText(`"${compiler}" "${editor.document.uri.fsPath}"`);
        })
    );

    // Command: Compile via C99 / GCC
    context.subscriptions.push(
        vscode.commands.registerCommand('delsafe.compileC', () => {
            const editor = vscode.window.activeTextEditor;
            if (!editor) {
                vscode.window.showWarningMessage('No DelSafe file is currently open in the editor.');
                return;
            }
            const compiler = getCompilerPath();
            const term = vscode.window.createTerminal('DelSafe Build (C99)');
            term.show();
            term.sendText(`"${compiler}" "${editor.document.uri.fsPath}" --target=c`);
        }),

        // Command: Format Document
        vscode.commands.registerCommand('delsafe.formatDocument', () => {
            vscode.commands.executeCommand('editor.action.formatDocument');
        }),

        // Command: Run Project Tests (All Backends)
        vscode.commands.registerCommand('delsafe.runTests', () => {
            const compiler = getCompilerPath();
            const term = vscode.window.createTerminal('DelSafe Tests');
            term.show();
            term.sendText(`"${compiler}" test --target=all`);
        }),

        // Command: Auto-Fix Current File
        vscode.commands.registerCommand('delsafe.fixFile', () => {
            const editor = vscode.window.activeTextEditor;
            if (!editor) {
                vscode.window.showWarningMessage('No DelSafe file is currently open in the editor.');
                return;
            }
            const compiler = getCompilerPath();
            const term = vscode.window.createTerminal('DelSafe Fix');
            term.show();
            term.sendText(`"${compiler}" fix "${editor.document.uri.fsPath}"`);
        }),

        // Command: Verify Contracts (SMT / Z3)
        vscode.commands.registerCommand('delsafe.verifyFile', () => {
            const editor = vscode.window.activeTextEditor;
            if (!editor) {
                vscode.window.showWarningMessage('No DelSafe file is currently open in the editor.');
                return;
            }
            const compiler = getCompilerPath();
            const term = vscode.window.createTerminal('DelSafe Verify');
            term.show();
            term.sendText(`"${compiler}" verify "${editor.document.uri.fsPath}"`);
        })
    );
}

function deactivate() {
    if (lspProcess) {
        sendLSP({ jsonrpc: '2.0', id: reqId++, method: 'shutdown', params: {} });
        sendLSP({ jsonrpc: '2.0', method: 'exit', params: {} });
        lspProcess.kill();
        lspProcess = null;
    }
    if (diagnosticCollection) {
        diagnosticCollection.clear();
    }
}

module.exports = {
    activate,
    deactivate
};
