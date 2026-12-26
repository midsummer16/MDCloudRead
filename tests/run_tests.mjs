import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import vm from 'node:vm';
import { fileURLToPath } from 'node:url';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const ROOT = path.resolve(__dirname, '..');

async function loadTsModule(relPath) {
  const fullPath = path.join(ROOT, relPath);
  try {
    return await import(`file://${fullPath}`);
  } catch {
    const src = fs.readFileSync(fullPath, 'utf8');
    const js = src
      .replace(/export\s+type\s+[^;]+;/g, '')
      .replace(/export\s+interface\s+\w+\s*\{[^}]*\}/g, '')
      .replace(/export\s+function\s+(\w+)\s*\(([^)]*)\)\s*:\s*[^{]+/g, (_, name, params) => {
        const cleanParams = params.replace(/\s*:\s*[^,=)]+/g, '').replace(/\?/g, '');
        return `export function ${name}(${cleanParams})`;
      })
      .replace(/function\s+(\w+)\s*\(([^)]*)\)\s*:\s*[^{]+/g, (_, name, params) => {
        const cleanParams = params.replace(/\s*:\s*[^,=)]+/g, '').replace(/\?/g, '');
        return `function ${name}(${cleanParams})`;
      })
      .replace(/(const|let)\s+(\w+)\s*:\s*[^=]+=/g, '$1 $2 =');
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
