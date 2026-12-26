import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import vm from 'node:vm';
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const require = createRequire(import.meta.url);
const ROOT = path.resolve(__dirname, '..');

function stripFunctionSignatures(code) {
  const re = /(export\s+)?(async\s+)?function\s+(\w+)\s*\(/g;
  let out = '';
  let last = 0;
  let m;
  while ((m = re.exec(code)) !== null) {
    out += code.slice(last, m.index);
    let i = re.lastIndex;
    let depth = 1;
    while (i < code.length && depth > 0) {
      if (code[i] === '(') depth++;
      else if (code[i] === ')') depth--;
      i++;
    }
    const rawParams = code.slice(re.lastIndex, i - 1);
    // Split top-level comma-separated params respecting <> and ().
    const parts = [];
    let pStart = 0;
    let pDepth = 0;
    for (let j = 0; j < rawParams.length; j++) {
      const ch = rawParams[j];
      if (ch === '<' || ch === '(') pDepth++;
      else if ((ch === '>' && rawParams[j - 1] !== '=') || ch === ')') pDepth--;
      else if (ch === ',' && pDepth === 0) {
        parts.push(rawParams.slice(pStart, j));
        pStart = j + 1;
      }
    }
    if (pStart < rawParams.length) parts.push(rawParams.slice(pStart));
    const cleanParams = parts
      .map(p => p.trim())
      .filter(Boolean)
      .map(p => {
        const eqIdx = p.search(/=(?!>)/);
        const left = eqIdx >= 0 ? p.slice(0, eqIdx) : p;
        const right = eqIdx >= 0 ? p.slice(eqIdx) : '';
        return left.replace(/\??\s*:[\s\S]*$/, '').trim() + (right ? ` ${right.trim()}` : '');
      })
      .join(', ');
    const braceIdx = code.indexOf('{', i);
    out += `${m[1] || ''}${m[2] || ''}function ${m[3]}(${cleanParams}) `;
    last = braceIdx >= 0 ? braceIdx : i;
    re.lastIndex = last;
  }
  out += code.slice(last);
  return out;
}

async function loadTsModule(relPath) {
  const fullPath = path.join(ROOT, relPath);
  try {
    return await import(`file://${fullPath}`);
  } catch {
    const src = fs.readFileSync(fullPath, 'utf8');
    const noTypes = src
      .replace(/export\s+type\s+[^;]+;/g, '')
      .replace(/(?:export\s+)?interface\s+\w+\s*\{[^}]*\}/g, '');
    const js = stripFunctionSignatures(noTypes)
      .replace(/(export\s+)?(const|let)\s+(\w+)\s*:\s*[^=]+=/g, '$1$2 $3 =');
    const tmpFile = path.join(__dirname, `._tmp_${path.basename(relPath)}.mjs`);
    fs.writeFileSync(tmpFile, js);
    try {
      return await import(`file://${tmpFile}?t=${Date.now()}`);
    } finally {
      try { fs.unlinkSync(tmpFile); } catch { /* ignore */ }
    }
  }
}

// 1. SecurityUtil & WebDAV redirect/origin logic
const secMod = await loadTsModule('app/entry/src/main/ets/services/SecurityUtil.ts');
const {
  buildRemoteDocId,
  isSafeEntityId,
  sanitizeEntityId,
  normalizeSafeRelPath,
  isSameOrigin,
  isHttpsDowngrade,
  resolveRedirectUrl,
  resolveSameOriginWebDavHref,
  redactUrlSecrets,
  nextUniqueId
} = secMod;

assert.notEqual(
  buildRemoteDocId('gh', 'repo_1', 'docs/笔记一.md'),
  buildRemoteDocId('gh', 'repo_1', 'docs/笔记二.md'),
  'Chinese paths must produce distinct IDs'
);
assert.equal(isSafeEntityId('repo_123'), true);
assert.equal(isSafeEntityId('../evil'), false);
assert.ok(isSafeEntityId(sanitizeEntityId('../../bad', 'repo')));
assert.equal(normalizeSafeRelPath('docs/report..final.md'), 'docs/report..final.md');
assert.equal(normalizeSafeRelPath('../secret.txt'), '');
assert.equal(normalizeSafeRelPath('/etc/passwd'), '');
assert.equal(isSameOrigin('https://dav.example.com/a', 'https://dav.example.com/b'), true);
assert.equal(isSameOrigin('https://dav.example.com/a', 'https://other.example.com/b'), false);
assert.equal(isHttpsDowngrade('https://dav.example.com/a', 'http://dav.example.com/a'), true);
assert.equal(isHttpsDowngrade('http://192.168.1.10/dav', 'http://192.168.1.10/dav/docs'), false);
assert.equal(resolveRedirectUrl('https://a.com/dir/x', '../y'), 'https://a.com/y');
assert.equal(resolveRedirectUrl('https://a.com/x', 'javascript:alert(1)'), '');
assert.equal(resolveSameOriginWebDavHref('https://evil.com/x.md', 'https://dav.example.com/'), '');
assert.equal(resolveSameOriginWebDavHref('/dav/note.md', 'https://dav.example.com/dav/'), 'https://dav.example.com/dav/note.md');
const redacted = redactUrlSecrets('GET https://x.test?access_token=abc123 Authorization: Bearer tok_XYZ');
assert.ok(!redacted.includes('abc123') && !redacted.includes('tok_XYZ'), `secret leaked: ${redacted}`);
assert.notEqual(nextUniqueId('bm'), nextUniqueId('bm'));

// 2. ClipboardUtil intent parsing
const clipMod = await loadTsModule('app/entry/src/main/ets/services/ClipboardUtil.ts');
assert.equal(clipMod.classifyClipboardText('https://github.com/org/repo')?.kind, 'git_repo');
assert.equal(clipMod.classifyClipboardText('https://example.com/post')?.kind, 'web_url');
assert.equal(clipMod.classifyClipboardText('# Title\nbody')?.kind, 'markdown');
assert.equal(clipMod.classifyClipboardText('   '), null);

// 3. reader.js sanitizer regression (SVG + CSS + HTML allowlist)
const readerJs = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/resources/rawfile/reader/reader.js'), 'utf8');
const indexHtml = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/resources/rawfile/reader/index.html'), 'utf8');
assert.ok(!/script-src\s+'none'/i.test(indexHtml), 'index.html must not add script-src none');
assert.ok(readerJs.includes('function clearSearchHighlights'), 'clearSearchHighlights present');
assert.ok(readerJs.includes('createDocumentFragment'), 'clearSearchHighlights preserves nested marks');
assert.ok(readerJs.includes('window.crGetHeadingRatio'), 'crGetHeadingRatio exported');

// Execute extracted pure sanitizer helpers in a vm sandbox with minimal fake DOM
function extractFn(name) {
  const start = readerJs.indexOf(`function ${name}(`);
  assert.ok(start >= 0, `missing ${name}`);
  let depth = 0;
  let began = false;
  for (let i = start; i < readerJs.length; i++) {
    if (readerJs[i] === '{') { depth++; began = true; }
    else if (readerJs[i] === '}') {
      depth--;
      if (began && depth === 0) return readerJs.slice(start, i + 1);
    }
  }
  throw new Error(`unclosed ${name}`);
}

const cssStart = readerJs.indexOf('var ALLOWED_HTML_TAGS =');
const cssEnd = readerJs.indexOf('function sanitizeHtmlDocument(');
assert.ok(cssStart >= 0 && cssEnd > cssStart, 'HTML allowlist definitions present');
const sandbox = {
  currentDocRelPath: 'dir/page.html',
  URL,
  console
};
const helperCode = [
  extractFn('resolveRelativeUrl'),
  extractFn('sanitizeUrlAttr'),
  extractFn('sanitizeCssText'),
  extractFn('isUnsafeExternalSvgHref'),
  extractFn('sanitizeSvgElementTree'),
  readerJs.slice(cssStart, cssEnd)
].join('\n');
vm.createContext(sandbox);
vm.runInContext(helperCode, sandbox);

assert.equal(sandbox.sanitizeUrlAttr('java\tscript:alert(1)'), '');
assert.equal(sandbox.sanitizeUrlAttr('data:image/svg+xml,<svg/>'), '');
assert.ok(sandbox.sanitizeUrlAttr('data:image/png;base64,AAAA').startsWith('data:image/png'));
assert.ok(!/import/i.test(sandbox.sanitizeCssText('@\\69 mport "https://evil.test/x.css";')));
assert.ok(!/evil\.test/.test(sandbox.sanitizeCssText('body { background: url("https://evil.test/t.png"); }')));
assert.ok(sandbox.scopeHtmlCss('body { color: red; } p { margin: 0; }').includes('.html-sandbox-body p'));
assert.ok(!/@font-face/i.test(sandbox.scopeHtmlCss('@font-face { font-family: X; } p { color: blue; }')));

// Verify minimal fake DOM through sanitizeHtmlNodeTree + sanitizeSvgElementTree
function makeEl(tag, attrs = {}, children = []) {
  const el = {
    nodeType: 1,
    tagName: tag.toUpperCase(),
    localName: tag.toLowerCase(),
    parentNode: null,
    childNodes: [],
    get children() { return this.childNodes.filter(c => c.nodeType === 1); },
    get firstChild() { return this.childNodes[0] || null; },
    attributes: Object.entries(attrs).map(([name, value]) => ({ name, value })),
    getAttribute(n) { const f = this.attributes.find(a => a.name === n); return f ? f.value : null; },
    setAttribute(n, v) {
      const f = this.attributes.find(a => a.name === n);
      if (f) f.value = v; else this.attributes.push({ name: n, value: v });
    },
    removeAttribute(n) { this.attributes = this.attributes.filter(a => a.name !== n); },
    removeChild(c) { this.childNodes = this.childNodes.filter(x => x !== c); c.parentNode = null; },
    insertBefore(newNode, ref) {
      if (newNode.parentNode) newNode.parentNode.removeChild(newNode);
      const idx = this.childNodes.indexOf(ref);
      this.childNodes.splice(idx >= 0 ? idx : this.childNodes.length, 0, newNode);
      newNode.parentNode = this;
    }
  };
  for (const c of children) {
    c.parentNode = el;
    el.childNodes.push(c);
  }
  return el;
}

const textNode = { nodeType: 3, textContent: 'safe', parentNode: null };
const root = makeEl('body', {}, [
  makeEl('script', {}, [{ nodeType: 3, textContent: 'alert(1)', parentNode: null }]),
  makeEl('svg', { onclick: 'x()' }, [
    makeEl('foreignObject', {}, [makeEl('div')]),
    makeEl('animate', { attributeName: 'x' }),
    makeEl('circle', { r: '5', 'xlink:href': 'https://evil.test/x' })
  ]),
  makeEl('img', {
    src: 'https://tracker.example/p.png',
    srcset: 'https://tracker.example/p2.png 2x',
    onerror: 'alert(1)',
    poster: 'https://tracker.example/v.png',
    alt: 'pic'
  }),
  makeEl('a', {
    id: 'cloudReadBridge',
    href: 'https://example.com',
    ping: 'https://tracker.example/ping'
  }, [textNode]),
  makeEl('marquee', {}, [{ nodeType: 3, textContent: 'kept', parentNode: null }]),
  makeEl('img', { src: 'pic/local.png', alt: 'local' })
]);
sandbox.sanitizeHtmlNodeTree(root, true);

const tags = root.children.map(c => c.localName);
assert.ok(!tags.includes('script'), 'script dropped');
assert.ok(!tags.includes('marquee'), 'disallowed tag unwrapped');
const svg = root.children.find(c => c.localName === 'svg');
assert.ok(svg, 'svg kept');
assert.equal(svg.getAttribute('onclick'), null, 'svg onclick stripped');
assert.deepEqual(svg.children.map(c => c.localName), ['circle'], 'svg forbidden children removed');
assert.equal(svg.children[0].getAttribute('xlink:href'), null, 'svg external xlink:href removed');
const remoteImg = root.children.find(c => c.localName === 'img' && c.getAttribute('alt') === 'pic');
assert.equal(remoteImg.getAttribute('src'), null, 'remote img src blocked in offline html');
assert.equal(remoteImg.getAttribute('srcset'), null, 'srcset removed');
assert.equal(remoteImg.getAttribute('onerror'), null, 'onerror removed');
assert.equal(remoteImg.getAttribute('poster'), null, 'poster removed');
const localImg = root.children.find(c => c.localName === 'img' && c.getAttribute('alt') === 'local');
assert.equal(localImg.getAttribute('src'), 'https://cloudread.local/pkg/dir/pic/local.png');
const anchor = root.children.find(c => c.localName === 'a');
assert.equal(anchor.getAttribute('id'), null, 'DOM-clobbering id removed');
assert.equal(anchor.getAttribute('ping'), null, 'ping attribute removed');
assert.equal(anchor.getAttribute('href'), 'https://example.com');
assert.ok(root.childNodes.some(n => n.nodeType === 3 && n.textContent === 'kept'), 'unwrapped text preserved');

// 4. Static architecture/security guardrails
const entryAbility = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/ets/entryability/EntryAbility.ets'), 'utf8');
const secIdx = entryAbility.indexOf('webview.WebviewController.enableAdvancedSecurityMode(');
const initIdx = entryAbility.indexOf('webview.WebviewController.initializeWebEngine(');
assert.ok(secIdx > 0 && initIdx > 0 && secIdx < initIdx, 'enableAdvancedSecurityMode must run before initializeWebEngine');

const webDav = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/ets/services/WebDavSyncService.ets'), 'utf8');
assert.ok(webDav.includes('autoRedirect: false'), 'WebDAV must disable autoRedirect');
assert.ok(webDav.includes('isHttpsDowngrade'), 'WebDAV must block HTTPS downgrade');

const themeHelper = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/ets/views/ThemeHelper.ets'), 'utf8');
assert.ok(themeHelper.includes('DragResult.DRAG_SUCCESSFUL'), 'UDMF must set DragResult.DRAG_SUCCESSFUL');

const moduleJson = JSON.parse(fs.readFileSync(path.join(ROOT, 'app/entry/src/main/module.json5'), 'utf8'));
assert.ok(moduleJson.module.extensionAbilities.some(e => e.name === 'CloudReadBackupExtension'), 'Backup extension registered');
assert.equal(moduleJson.module.abilities[0].continuable, true, 'EntryAbility continuable enabled');
assert.ok(moduleJson.module.deviceTypes.includes('tablet'), 'tablet deviceType enabled');

// 4b. v1.12.4 Archive quota & transactional backup restore tests
const txMod = await loadTsModule('app/entry/src/main/ets/services/BackupTransactionUtil.ts');
const {
  LOCAL_ZIP_QUOTA,
  BACKUP_ZIP_QUOTA,
  GITHUB_ZIP_QUOTA,
  checkZipPreExtractSize,
  inspectZipCentralDirectory,
  verifyStagedRestoreOps,
  commitFileOpsWithRollback,
  applyAtomicPrefsWrites
} = txMod;

assert.equal(LOCAL_ZIP_QUOTA.maxZipBytes, 50 * 1024 * 1024);
assert.equal(LOCAL_ZIP_QUOTA.maxTotalBytes, 200 * 1024 * 1024);
assert.equal(BACKUP_ZIP_QUOTA.maxZipBytes, 200 * 1024 * 1024);
assert.equal(BACKUP_ZIP_QUOTA.maxTotalBytes, 400 * 1024 * 1024);
assert.equal(BACKUP_ZIP_QUOTA.maxFiles, 2000);
assert.equal(GITHUB_ZIP_QUOTA.maxZipBytes, 50 * 1024 * 1024);
assert.equal(GITHUB_ZIP_QUOTA.maxTotalBytes, 200 * 1024 * 1024);
assert.equal(GITHUB_ZIP_QUOTA.maxFiles, 10000);
assert.equal(GITHUB_ZIP_QUOTA.maxDepth, 20);
assert.equal(GITHUB_ZIP_QUOTA.maxSingleBytes, 50 * 1024 * 1024);

assert.equal(checkZipPreExtractSize(1024, LOCAL_ZIP_QUOTA), '');
assert.equal(checkZipPreExtractSize(LOCAL_ZIP_QUOTA.maxTotalBytes, LOCAL_ZIP_QUOTA), '');
assert.equal(checkZipPreExtractSize(LOCAL_ZIP_QUOTA.maxTotalBytes + 1, LOCAL_ZIP_QUOTA), 'total');
assert.equal(checkZipPreExtractSize(BACKUP_ZIP_QUOTA.maxTotalBytes, BACKUP_ZIP_QUOTA), '');
assert.equal(checkZipPreExtractSize(BACKUP_ZIP_QUOTA.maxTotalBytes + 1, BACKUP_ZIP_QUOTA), 'total');
assert.equal(checkZipPreExtractSize(-1, LOCAL_ZIP_QUOTA), 'invalid');
assert.equal(checkZipPreExtractSize(Number.NaN, LOCAL_ZIP_QUOTA), 'invalid');

const sha256File = async (p) => crypto.createHash('sha256').update(fs.readFileSync(p)).digest('hex');
const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'cloudread_tx_'));
try {
  const stageDir = path.join(tmpRoot, 'stage');
  const liveDir = path.join(tmpRoot, 'live');
  const rollbackDir = path.join(tmpRoot, 'rollback');
  fs.mkdirSync(path.join(stageDir, 'local_docs/a/images'), { recursive: true });
  fs.mkdirSync(path.join(stageDir, 'fonts'), { recursive: true });
  fs.mkdirSync(path.join(liveDir, 'local_docs/a/images'), { recursive: true });
  fs.mkdirSync(path.join(liveDir, 'fonts'), { recursive: true });

  const sDoc = path.join(stageDir, 'local_docs/a/doc.md');
  const sImg = path.join(stageDir, 'local_docs/a/images/pic.png');
  const sFont = path.join(stageDir, 'fonts/custom.ttf');
  const sNew = path.join(stageDir, 'local_docs/a/new.md');
  fs.writeFileSync(sDoc, 'NEW DOC');
  fs.writeFileSync(sImg, 'NEW IMG');
  fs.writeFileSync(sFont, 'NEW FONT');
  fs.writeFileSync(sNew, 'BRAND NEW');

  const lDoc = path.join(liveDir, 'local_docs/a/doc.md');
  const lImg = path.join(liveDir, 'local_docs/a/images/pic.png');
  const lFont = path.join(liveDir, 'fonts/custom.ttf');
  const lNew = path.join(liveDir, 'local_docs/a/new.md');
  fs.writeFileSync(lDoc, 'OLD DOC');
  fs.writeFileSync(lImg, 'OLD IMG');
  fs.writeFileSync(lFont, 'OLD FONT');

  const verifyFs = {
    exists: (p) => fs.existsSync(p),
    fileSize: (p) => fs.statSync(p).size,
    sha256: sha256File
  };
  const baseOps = [
    { src: sDoc, dst: lDoc, key: 'local_docs/a/doc.md' },
    { src: sImg, dst: lImg, key: 'local_docs/a/images/pic.png' },
    { src: sFont, dst: lFont, key: 'fonts/custom.ttf' },
    { src: sNew, dst: lNew, key: 'local_docs/a/new.md' }
  ];
  const entrySizes = {};
  const entryChecksums = {};
  for (const op of baseOps) {
    entrySizes[op.key] = fs.statSync(op.src).size;
    entryChecksums[op.key] = await sha256File(op.src);
  }
  const v4Manifest = { schemaVersion: 4, entrySizes, entryChecksums };

  assert.equal(await verifyStagedRestoreOps(baseOps, v4Manifest, verifyFs), '', 'v4 valid staged ops pass');

  // Corrupt doc hash
  assert.equal(
    await verifyStagedRestoreOps(baseOps, {
      schemaVersion: 4,
      entrySizes,
      entryChecksums: { ...entryChecksums, 'local_docs/a/doc.md': '0'.repeat(64) }
    }, verifyFs),
    'checksum',
    'v4 corrupt doc checksum rejected'
  );
  // Corrupt image or font hash
  assert.equal(
    await verifyStagedRestoreOps(baseOps, {
      schemaVersion: 4,
      entrySizes,
      entryChecksums: { ...entryChecksums, 'local_docs/a/images/pic.png': 'f'.repeat(64) }
    }, verifyFs),
    'checksum',
    'v4 corrupt image checksum rejected'
  );
  assert.equal(
    await verifyStagedRestoreOps(baseOps, {
      schemaVersion: 4,
      entrySizes,
      entryChecksums: { ...entryChecksums, 'fonts/custom.ttf': 'a'.repeat(64) }
    }, verifyFs),
    'checksum',
    'v4 corrupt font checksum rejected'
  );
  // Size mismatch
  assert.equal(
    await verifyStagedRestoreOps(baseOps, {
      schemaVersion: 4,
      entrySizes: { ...entrySizes, 'local_docs/a/doc.md': 999 },
      entryChecksums
    }, verifyFs),
    'size',
    'v4 size mismatch rejected'
  );
  // Missing checksum entry in v4
  const strippedChecksums = { ...entryChecksums };
  delete strippedChecksums['fonts/custom.ttf'];
  assert.equal(
    await verifyStagedRestoreOps(baseOps, {
      schemaVersion: 4,
      entrySizes,
      entryChecksums: strippedChecksums
    }, verifyFs),
    'missing_checksum',
    'v4 missing checksum rejected'
  );
  // Missing staged file
  assert.equal(
    await verifyStagedRestoreOps([{ src: path.join(stageDir, 'missing.md'), dst: lDoc, key: 'local_docs/missing.md' }], v4Manifest, verifyFs),
    'missing',
    'missing staged file rejected'
  );
  // v3 legacy doc-only checksum fallback
  const v3Manifest = {
    schemaVersion: 3,
    fileSizes: { 'a/doc.md': entrySizes['local_docs/a/doc.md'] },
    fileChecksums: { 'a/doc.md': entryChecksums['local_docs/a/doc.md'] }
  };
  assert.equal(await verifyStagedRestoreOps([baseOps[0], baseOps[2]], v3Manifest, verifyFs), '', 'v3 legacy doc+font passes');
  assert.equal(
    await verifyStagedRestoreOps([baseOps[0]], {
      schemaVersion: 3,
      fileSizes: { 'a/doc.md': entrySizes['local_docs/a/doc.md'] },
      fileChecksums: { 'a/doc.md': '1'.repeat(64) }
    }, verifyFs),
    'checksum',
    'v3 legacy bad doc hash rejected'
  );
  // v2 legacy without checksums passes
  assert.equal(await verifyStagedRestoreOps(baseOps, { schemaVersion: 2 }, verifyFs), '', 'v2 without checksums allowed');

  // Verify live files were never modified by verifyStagedRestoreOps failures
  assert.equal(fs.readFileSync(lDoc, 'utf8'), 'OLD DOC');
  assert.equal(fs.readFileSync(lImg, 'utf8'), 'OLD IMG');
  assert.equal(fs.readFileSync(lFont, 'utf8'), 'OLD FONT');
  assert.equal(fs.existsSync(lNew), false);

  const realFsOps = {
    exists: (p) => fs.existsSync(p),
    ensureParentDir: (p) => fs.mkdirSync(path.dirname(p), { recursive: true }),
    moveFile: (src, dst) => fs.renameSync(src, dst),
    removeFile: (p) => fs.unlinkSync(p)
  };

  // Simulated mid-commit I/O error on 2nd move (image)
  let moveCalls = 0;
  let prefsCalled = false;
  const ioFailOutcome = commitFileOpsWithRollback(
    baseOps,
    rollbackDir,
    {
      ...realFsOps,
      moveFile: (src, dst) => {
        if (src === sImg) {
          moveCalls += 1;
          throw new Error('SIMULATED_IO_ERROR');
        }
        fs.renameSync(src, dst);
      }
    },
    () => { prefsCalled = true; }
  );
  assert.equal(ioFailOutcome.ok, false);
  assert.equal(ioFailOutcome.rollbackComplete, true);
  assert.match(ioFailOutcome.errorMessage, /SIMULATED_IO_ERROR/);
  assert.equal(moveCalls, 1);
  assert.equal(prefsCalled, false, 'afterFilesCommit must not run on file move error');
  assert.equal(fs.readFileSync(lDoc, 'utf8'), 'OLD DOC', 'first file rolled back');
  assert.equal(fs.readFileSync(lImg, 'utf8'), 'OLD IMG', 'failing file preserved');
  assert.equal(fs.readFileSync(lFont, 'utf8'), 'OLD FONT');
  assert.equal(fs.existsSync(lNew), false);

  const resetStageFiles = () => {
    fs.writeFileSync(sDoc, 'NEW DOC');
    fs.writeFileSync(sImg, 'NEW IMG');
    fs.writeFileSync(sFont, 'NEW FONT');
    fs.writeFileSync(sNew, 'BRAND NEW');
  };

  // Simulated rollback-itself-fails (P1-1): rollbackDir MUST preserve old file copy
  resetStageFiles();
  const incompleteOutcome = commitFileOpsWithRollback(
    baseOps,
    rollbackDir,
    {
      ...realFsOps,
      moveFile: (src, dst) => {
        if (src === sImg) {
          throw new Error('COMMIT_FAIL_IMG');
        }
        if (src.startsWith(rollbackDir) && dst === lDoc) {
          throw new Error('ROLLBACK_FAIL_DOC');
        }
        fs.renameSync(src, dst);
      }
    },
    () => { /* unreachable */ }
  );
  assert.equal(incompleteOutcome.ok, false);
  assert.equal(incompleteOutcome.rollbackComplete, false, 'incomplete rollback must be flagged');
  assert.ok(incompleteOutcome.failedRollbackPaths.includes(lDoc), 'failed rollback path recorded');
  assert.equal(fs.readFileSync(path.join(rollbackDir, 'bak_0'), 'utf8'), 'OLD DOC', 'old backup copy retained in rollbackDir');
  // Restore lDoc manually before continuing fixture tests
  fs.renameSync(path.join(rollbackDir, 'bak_0'), lDoc);

  // Simulated Preferences error after ALL file moves succeed
  resetStageFiles();
  const prefsFailOutcome = commitFileOpsWithRollback(baseOps, rollbackDir, realFsOps, () => {
    throw new Error('SIMULATED_PREFS_ERROR');
  });
  assert.equal(prefsFailOutcome.ok, false);
  assert.equal(prefsFailOutcome.rollbackComplete, true);
  assert.match(prefsFailOutcome.errorMessage, /SIMULATED_PREFS_ERROR/);
  assert.equal(fs.readFileSync(lDoc, 'utf8'), 'OLD DOC', 'doc rolled back after prefs error');
  assert.equal(fs.readFileSync(lImg, 'utf8'), 'OLD IMG', 'img rolled back after prefs error');
  assert.equal(fs.readFileSync(lFont, 'utf8'), 'OLD FONT', 'font rolled back after prefs error');
  assert.equal(fs.existsSync(lNew), false, 'newly added file removed on rollback');

  // Successful commit overwrites and creates new file + calls afterFilesCommit
  resetStageFiles();
  let committed = false;
  const okOutcome = commitFileOpsWithRollback(baseOps, rollbackDir, realFsOps, () => { committed = true; });
  assert.equal(okOutcome.ok, true);
  assert.equal(okOutcome.rollbackComplete, true);
  assert.equal(committed, true);
  assert.equal(fs.readFileSync(lDoc, 'utf8'), 'NEW DOC');
  assert.equal(fs.readFileSync(lImg, 'utf8'), 'NEW IMG');
  assert.equal(fs.readFileSync(lFont, 'utf8'), 'NEW FONT');
  assert.equal(fs.readFileSync(lNew, 'utf8'), 'BRAND NEW');

  // Atomic multi-key Preferences rollback tests (P1-2)
  const makeFakeStore = (initial, failPutKey = '', failFlush = false) => {
    const map = new Map(Object.entries(initial));
    let flushCount = 0;
    return {
      map,
      getFlushCount: () => flushCount,
      has: (k) => map.has(k),
      getString: (k) => map.get(k) ?? '',
      putString: (k, v) => {
        if (failPutKey && k === failPutKey && flushCount === 0) {
          failPutKey = '';
          throw new Error(`FAIL_PUT_${k}`);
        }
        map.set(k, v);
      },
      deleteKey: (k) => { map.delete(k); },
      flushSync: () => {
        flushCount += 1;
        if (failFlush && flushCount === 1) {
          throw new Error('FAIL_FLUSH');
        }
      }
    };
  };
  const prefsWrites = [
    { key: 'docs_index', value: 'NEW_DOCS' },
    { key: 'repos_index', value: 'NEW_REPOS' },
    { key: 'doc_bookmarks', value: 'NEW_BMS' }
  ];
  const stFail1 = makeFakeStore({ docs_index: 'OLD_DOCS', repos_index: 'OLD_REPOS' }, 'docs_index');
  assert.throws(() => applyAtomicPrefsWrites(prefsWrites, stFail1), /FAIL_PUT_docs_index/);
  assert.equal(stFail1.map.get('docs_index'), 'OLD_DOCS');
  assert.equal(stFail1.map.get('repos_index'), 'OLD_REPOS');
  assert.equal(stFail1.map.has('doc_bookmarks'), false);

  const stFail3 = makeFakeStore({ docs_index: 'OLD_DOCS', repos_index: 'OLD_REPOS' }, 'doc_bookmarks');
  assert.throws(() => applyAtomicPrefsWrites(prefsWrites, stFail3), /FAIL_PUT_doc_bookmarks/);
  assert.equal(stFail3.map.get('docs_index'), 'OLD_DOCS', 'earlier key reverted on 3rd key failure');
  assert.equal(stFail3.map.get('repos_index'), 'OLD_REPOS');
  assert.equal(stFail3.map.has('doc_bookmarks'), false, 'new key deleted on rollback');

  const stFailFlush = makeFakeStore({ docs_index: 'OLD_DOCS', repos_index: 'OLD_REPOS' }, '', true);
  assert.throws(() => applyAtomicPrefsWrites(prefsWrites, stFailFlush), /FAIL_FLUSH/);
  assert.equal(stFailFlush.map.get('docs_index'), 'OLD_DOCS', 'reverted after flush failure');
  assert.equal(stFailFlush.map.get('repos_index'), 'OLD_REPOS');
  assert.equal(stFailFlush.map.has('doc_bookmarks'), false);

  const stOk = makeFakeStore({ docs_index: 'OLD_DOCS', repos_index: 'OLD_REPOS' });
  applyAtomicPrefsWrites(prefsWrites, stOk);
  assert.equal(stOk.map.get('docs_index'), 'NEW_DOCS');
  assert.equal(stOk.map.get('doc_bookmarks'), 'NEW_BMS');
  assert.equal(stOk.getFlushCount(), 1);

  // Synthetic ZIP Central Directory pre-extract tests (P2-5)
  const buildSyntheticZip = (entries, forceZip64Count = false) => {
    const cdChunks = [];
    for (const e of entries) {
      const nameBuf = Buffer.from(e.name, 'utf8');
      const rec = Buffer.alloc(46 + nameBuf.length);
      rec.writeUInt32LE(0x02014b50, 0);
      rec.writeUInt32LE(e.size, 24);
      rec.writeUInt16LE(nameBuf.length, 28);
      rec.writeUInt16LE(0, 30);
      rec.writeUInt16LE(0, 32);
      nameBuf.copy(rec, 46);
      cdChunks.push(rec);
    }
    const cdBuf = Buffer.concat(cdChunks);
    const eocd = Buffer.alloc(22);
    eocd.writeUInt32LE(0x06054b50, 0);
    eocd.writeUInt16LE(forceZip64Count ? 0xffff : entries.length, 10);
    eocd.writeUInt32LE(cdBuf.length, 12);
    eocd.writeUInt32LE(0, 16);
    eocd.writeUInt16LE(0, 20);
    return Buffer.concat([cdBuf, eocd]);
  };
  const readFromBuf = (buf) => (offset, length) => new Uint8Array(buf.subarray(offset, offset + length));
  const tinyQuota = { maxZipBytes: 1024, maxTotalBytes: 100, maxFiles: 2, maxDepth: 2, maxSingleBytes: 60 };
  const okZip = buildSyntheticZip([{ name: 'a/b/ok.md', size: 40 }, { name: 'c.md', size: 50 }]);
  assert.equal(inspectZipCentralDirectory(okZip.length, readFromBuf(okZip), tinyQuota), '');
  const tooManyZip = buildSyntheticZip([{ name: '1.md', size: 1 }, { name: '2.md', size: 1 }, { name: '3.md', size: 1 }]);
  assert.equal(inspectZipCentralDirectory(tooManyZip.length, readFromBuf(tooManyZip), tinyQuota), 'files');
  const deepZip = buildSyntheticZip([{ name: 'a/b/c/deep.md', size: 1 }]);
  assert.equal(inspectZipCentralDirectory(deepZip.length, readFromBuf(deepZip), tinyQuota), 'depth');
  const singleZip = buildSyntheticZip([{ name: 'big.bin', size: 61 }]);
  assert.equal(inspectZipCentralDirectory(singleZip.length, readFromBuf(singleZip), tinyQuota), 'single');
  const totalZip = buildSyntheticZip([{ name: 'a.bin', size: 55 }, { name: 'b.bin', size: 55 }]);
  assert.equal(inspectZipCentralDirectory(totalZip.length, readFromBuf(totalZip), tinyQuota), 'total');
  const evilZip = buildSyntheticZip([{ name: '../evil.md', size: 1 }]);
  assert.equal(inspectZipCentralDirectory(evilZip.length, readFromBuf(evilZip), tinyQuota), 'invalid');
  const zip64Buf = buildSyntheticZip([{ name: 'ok.md', size: 1 }], true);
  assert.equal(inspectZipCentralDirectory(zip64Buf.length, readFromBuf(zip64Buf), tinyQuota), 'zip64');
} finally {
  fs.rmSync(tmpRoot, { recursive: true, force: true });
}

  const toHeadingSlugCode = extractFn('toHeadingSlug');
  assert.ok(toHeadingSlugCode.includes('toLowerCase'), 'toHeadingSlug present');
  const slugCtx = {};
  vm.createContext(slugCtx);
  vm.runInContext(toHeadingSlugCode, slugCtx);
  assert.equal(slugCtx.toHeadingSlug('1. Quick Start'), '1-quick-start', 'toHeadingSlug matches TOC regex');
  assert.ok(readerJs.includes('if ((wikiTarget || wikiAnchor) &&'), 'same-doc [[#Heading]] clicks must fire');

  // Code placeholder isolation & roundtrip regression tests (CRCODE leak fix)
  assert.ok(!readerJs.includes('\\u0000CRCODE_'), 'reader.js must not use NUL-delimited CRCODE placeholders');
  const codeCtxVm = {};
  vm.createContext(codeCtxVm);
  for (const fnName of ['protectInlineCode', 'protectCodeSegments', 'restoreCodeSegments']) {
    vm.runInContext(extractFn(fnName), codeCtxVm);
  }
  const mdit = require(path.join(ROOT, 'app/entry/src/main/resources/rawfile/reader/vendor/markdown-it.min.js'));
  const mdEngine = mdit({ html: false });
  const codeRoundtripCases = [
    '> 本文既是 **MD云阅读** 全功能指南，`\n```\n\n```\n`也是一份完整的 **渲染与编辑测试文档**。',
    'a `\n```\ncode\n```\n` b',
    'a `` b\n```\ncode\n```\nc `` d',
    'a ` b\n```js\n$x=1$\n```\n`c`',
    'normal `code` and ``a ` b`` and ```\n$not math$\n``` and $x^2$',
    'empty fence\n```\n```\nnext',
    'crlf\r\n```ts\r\nconst x = 1;\r\n```\r\nafter `ok`',
    'literal @@CRCODE_0@@ and `code` and ```\nfence\n```',
    '```inline triple``` and `single`',
    'unclosed `backtick\n\n[[WikiLink]] and $x^2$ and `real code`',
    'blockquote fence:\n> ```\n> code\n> ```\n> `ok`'
  ];
  for (const sample of codeRoundtripCases) {
    const protectedRes = codeCtxVm.protectCodeSegments(sample);
    assert.equal(protectedRes.text.includes('\u0000'), false, 'protected text must not contain NUL byte');
    const restoredRes = codeCtxVm.restoreCodeSegments(protectedRes.text, protectedRes);
    assert.equal(restoredRes, sample, `code segment roundtrip mismatch for: ${sample}`);
    const renderedHtml = mdEngine.render(restoredRes);
    if (!sample.includes('CRCODE_')) {
      assert.equal(renderedHtml.includes('CRCODE_'), false, `CRCODE placeholder leaked in HTML for: ${sample}`);
    }
  }
  const unclosedProse = codeCtxVm.protectCodeSegments('unclosed `backtick\n\n[[WikiLink]] and $x^2$ and `real code`');
  assert.ok(unclosedProse.text.includes('[[WikiLink]]') && unclosedProse.text.includes('$x^2$'), 'unclosed backtick must not swallow later paragraphs');
  const codeShield = codeCtxVm.protectCodeSegments('`[[NotWiki]] $notMath$`\n```js\n[[NotWiki2]] $notMath2$\n```\n[[RealWiki]] $x^2$');
  assert.ok(!codeShield.text.includes('NotWiki') && !codeShield.text.includes('notMath') && codeShield.text.includes('[[RealWiki]]'), 'inline and fenced code must be protected');

  // Static guardrails for archive pre-check, GitHub/Gitee quota & cache swap, backup contract, prefs atomicity, lock bypass, WebDAV, and async UDMF drop
  const importSvc = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/ets/services/ImportService.ets'), 'utf8');
  const impCd = importSvc.indexOf('inspectZipCentralDirectory(');
  const impPre = importSvc.indexOf('await validateZipBeforeExtractAsync(');
  const impDec = importSvc.indexOf('await zlib.decompressFile(');
  const impPost = importSvc.indexOf('await validateExtractedDirQuotaAsync(', impDec);
  assert.ok(impCd > 0 && impCd < impDec, 'ImportService must inspect ZIP Central Directory before decompress');
  assert.ok(impPre > 0 && impDec > impPre && impPost > impDec, 'ImportService must pre-check and post-check ZIP');

  const backupSvc = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/ets/services/BackupService.ets'), 'utf8');
  const bkPre = backupSvc.indexOf('await validateZipBeforeExtractAsync(');
  const bkDec = backupSvc.indexOf('await zlib.decompressFile(');
  const bkPost = backupSvc.indexOf('await validateExtractedDirQuotaAsync(extractDir,', bkDec);
  assert.ok(bkPre > 0 && bkDec > bkPre && bkPost > bkDec, 'BackupService must pre-check and post-check ZIP');
  assert.ok(backupSvc.includes("sourceType === 'webdav'") && backupSvc.includes('localModified === true'), 'BackupService must warn on pending WebDAV edits');
  assert.ok(backupSvc.includes('zipSize > BACKUP_ZIP_QUOTA.maxZipBytes'), 'BackupService export must enforce matching maxZipBytes');
  assert.ok(backupSvc.includes('!outcome.rollbackComplete') && backupSvc.includes('if (!preserveRollbackDir)'), 'BackupService must preserve rollbackDir on incomplete rollback');
  const bkVerify = backupSvc.indexOf('await verifyStagedRestoreOps(');
  const bkCommit = backupSvc.indexOf('commitFileOpsWithRollback(');
  assert.ok(bkVerify > 0 && bkCommit > bkVerify, 'BackupService must verify staged files before commit');

  const storageSvc = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/ets/services/StorageService.ets'), 'utf8');
  assert.ok(storageSvc.includes('applyAtomicPrefsWrites('), 'StorageService.importBackupSnapshot must use atomic prefs writes');

  const ghSvc = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/ets/services/GitHubSyncService.ets'), 'utf8');
  const ghPre = ghSvc.indexOf('await validateZipBeforeExtractAsync(');
  const ghDec = ghSvc.indexOf('await zlib.decompressFile(');
  const ghPost = ghSvc.indexOf('await validateExtractedDirQuotaAsync(tmpExtract,', ghDec);
  const ghSwapZip = ghSvc.indexOf('GitHubSyncService.commitRepoDirSwap(', ghPost);
  assert.ok(ghPre > 0 && ghDec > ghPre && ghPost > ghDec && ghSwapZip > ghPost, 'GitHubSyncService ZIP must pre-check, extract, quota-check, then commitRepoDirSwap');
  assert.ok(ghSvc.includes('totalDownloadedBytes + res.binaryData.byteLength > GITHUB_ZIP_QUOTA.maxTotalBytes'), 'Gitee must enforce cumulative download byte budget');
  assert.ok(ghSvc.indexOf('commitRepoDirSwap(') < ghSvc.indexOf('syncGiteeViaApiTree(') || (ghSvc.match(/GitHubSyncService\.commitRepoDirSwap\(/g) || []).length >= 2, 'Both Git ZIP and Gitee paths must use commitRepoDirSwap');
  assert.ok(!ghSvc.includes('storage.removeDirRecursive(repoRoot);\n    fileIo.renameSync(tmpExtract, repoRoot)'), 'Gitee must not delete old repoRoot before swap');

  const webDavSvc = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/ets/services/WebDavSyncService.ets'), 'utf8');
  assert.ok(webDavSvc.includes('d.localModified || collectState.truncated'), 'WebDavSyncService must preserve unpushed localModified docs even if absent from PROPFIND');

  const shelfTab = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/ets/views/BookshelfTab.ets'), 'utf8');
  assert.ok(shelfTab.includes('ImportService.importExternalUriAsync('), 'BookshelfTab must use async UDMF import');
  assert.ok(!shelfTab.includes('ImportService.importExternalUri('), 'BookshelfTab must not call synchronous importExternalUri');
  assert.ok(shelfTab.includes("AppStorage.get<boolean>('isAppLocked')"), 'BookshelfTab must respect privacy lock for pendingNewDoc');

  const settingsTab = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/ets/views/SettingsTab.ets'), 'utf8');
  assert.ok(!/\}\)\s*\.bindSheet\(/.test(settingsTab), 'SettingsTab must not chain two bindSheet modifiers on the same node');
  const readerPage = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/ets/views/ReaderPage.ets'), 'utf8');
  assert.ok(readerPage.includes("this.doc?.isFavorite ? '取消收藏' : '收藏'"), 'ReaderPage menu must toggle favorite label');
  assert.ok(readerPage.includes('.bindSheet($$this.showStyleSheet, this.styleSheetBuilder(), {\n          height: SheetSize.LARGE,'), 'ReaderPage style sheet must use SheetSize.LARGE');
  const pdfReaderPage = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/ets/views/PdfReaderPage.ets'), 'utf8');
  assert.ok(pdfReaderPage.includes("this.doc?.isFavorite ? '取消收藏' : '收藏'"), 'PdfReaderPage menu must toggle favorite label');

// 5. i18n parity & placeholder consistency
const locales = ['zh-Hant', 'en', 'ja', 'ko', 'ar', 'de', 'it', 'fr'];
const i18nDir = path.join(ROOT, 'app/entry/src/main/resources/rawfile/i18n');
const maps = locales.map(l => [l, JSON.parse(fs.readFileSync(path.join(i18nDir, `${l}.json`), 'utf8'))]);
const baseKeys = Object.keys(maps[0][1]).sort();
for (const [loc, dict] of maps) {
  const keys = Object.keys(dict).sort();
  assert.deepEqual(keys, baseKeys, `i18n key mismatch in ${loc}`);
  for (const k of keys) {
    const srcPh = (k.match(/\{\d+\}/g) || []).join(',');
    const dstPh = (String(dict[k]).match(/\{\d+\}/g) || []).join(',');
    assert.equal(dstPh, srcPh, `placeholder mismatch in ${loc} for key: ${k}`);
  }
}

console.log(`ALL TESTS PASSED (i18n=${baseKeys.length} keys x ${locales.length} locales)`);
