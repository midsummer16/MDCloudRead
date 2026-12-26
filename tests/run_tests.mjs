import assert from 'node:assert/strict';
import crypto from 'node:crypto';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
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
      else if (ch === '>' || ch === ')') pDepth--;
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
  verifyStagedRestoreOps,
  commitFileOpsWithRollback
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
  assert.throws(() => {
    commitFileOpsWithRollback(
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
  }, /SIMULATED_IO_ERROR/);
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

  // Simulated Preferences error after ALL file moves succeed
  resetStageFiles();
  assert.throws(() => {
    commitFileOpsWithRollback(baseOps, rollbackDir, realFsOps, () => {
      throw new Error('SIMULATED_PREFS_ERROR');
    });
  }, /SIMULATED_PREFS_ERROR/);
  assert.equal(fs.readFileSync(lDoc, 'utf8'), 'OLD DOC', 'doc rolled back after prefs error');
  assert.equal(fs.readFileSync(lImg, 'utf8'), 'OLD IMG', 'img rolled back after prefs error');
  assert.equal(fs.readFileSync(lFont, 'utf8'), 'OLD FONT', 'font rolled back after prefs error');
  assert.equal(fs.existsSync(lNew), false, 'newly added file removed on rollback');

  // Successful commit overwrites and creates new file + calls afterFilesCommit
  resetStageFiles();
  let committed = false;
  commitFileOpsWithRollback(baseOps, rollbackDir, realFsOps, () => { committed = true; });
  assert.equal(committed, true);
  assert.equal(fs.readFileSync(lDoc, 'utf8'), 'NEW DOC');
  assert.equal(fs.readFileSync(lImg, 'utf8'), 'NEW IMG');
  assert.equal(fs.readFileSync(lFont, 'utf8'), 'NEW FONT');
  assert.equal(fs.readFileSync(lNew, 'utf8'), 'BRAND NEW');
} finally {
  fs.rmSync(tmpRoot, { recursive: true, force: true });
}

// Static guardrails for archive pre-check, GitHub quota, backup contract, and async UDMF drop
const importSvc = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/ets/services/ImportService.ets'), 'utf8');
const impPre = importSvc.indexOf('await validateZipBeforeExtractAsync(');
const impDec = importSvc.indexOf('await zlib.decompressFile(');
const impPost = importSvc.indexOf('await validateExtractedDirQuotaAsync(', impDec);
assert.ok(impPre > 0 && impDec > impPre && impPost > impDec, 'ImportService must pre-check and post-check ZIP');

const backupSvc = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/ets/services/BackupService.ets'), 'utf8');
const bkPre = backupSvc.indexOf('await validateZipBeforeExtractAsync(');
const bkDec = backupSvc.indexOf('await zlib.decompressFile(');
const bkPost = backupSvc.indexOf('await validateExtractedDirQuotaAsync(extractDir,', bkDec);
assert.ok(bkPre > 0 && bkDec > bkPre && bkPost > bkDec, 'BackupService must pre-check and post-check ZIP');
assert.ok(backupSvc.includes("sourceType === 'webdav'") && backupSvc.includes('localModified === true'), 'BackupService must warn on pending WebDAV edits');
assert.ok(backupSvc.includes('zipSize > BACKUP_ZIP_QUOTA.maxZipBytes'), 'BackupService export must enforce matching maxZipBytes');
const bkVerify = backupSvc.indexOf('await verifyStagedRestoreOps(');
const bkCommit = backupSvc.indexOf('commitFileOpsWithRollback(');
assert.ok(bkVerify > 0 && bkCommit > bkVerify, 'BackupService must verify staged files before commit');

const ghSvc = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/ets/services/GitHubSyncService.ets'), 'utf8');
const ghPre = ghSvc.indexOf('await validateZipBeforeExtractAsync(');
const ghDec = ghSvc.indexOf('await zlib.decompressFile(');
const ghPost = ghSvc.indexOf('await validateExtractedDirQuotaAsync(tmpExtract,', ghDec);
const ghSwap = ghSvc.indexOf('fileIo.renameSync(sourceContentDir, repoRoot)');
assert.ok(ghPre > 0 && ghDec > ghPre && ghPost > ghDec && ghSwap > ghPost, 'GitHubSyncService must pre-check, extract, quota-check, then swap repoRoot');

const shelfTab = fs.readFileSync(path.join(ROOT, 'app/entry/src/main/ets/views/BookshelfTab.ets'), 'utf8');
assert.ok(shelfTab.includes('ImportService.importExternalUriAsync('), 'BookshelfTab must use async UDMF import');
assert.ok(!shelfTab.includes('ImportService.importExternalUri('), 'BookshelfTab must not call synchronous importExternalUri');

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
