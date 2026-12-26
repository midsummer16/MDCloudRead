(function () {
  'use strict';

  var currentTheme = 'light';
  var currentLang = 'zh-Hans';
  var i18nMap = {};
  function rL(key) {
    return (i18nMap && i18nMap[key]) ? i18nMap[key] : key;
  }
  function rLf(key, args) {
    var txt = rL(key);
    for (var i = 0; i < args.length; i++) {
      txt = txt.replace('{' + i + '}', String(args[i]));
    }
    return txt;
  }
  function applyLangAttr(lang) {
    currentLang = lang || 'zh-Hans';
    document.documentElement.setAttribute('lang', currentLang);
    document.documentElement.setAttribute('data-dir', currentLang === 'ar' ? 'rtl' : 'ltr');
  }
  var searchHits = [];
  var activeHitIndex = -1;
  var lastScrollReport = 0;
  var suppressScrollReport = false;
  var lastStableRatio = 0;
  var lastViewportWidth = window.innerWidth || 0;
  var resizeTimer = null;
  var tocList = [];
  var slugMap = {};
  var currentStats = { charCount: 0, wordCount: 0, readMinutes: 1, headingCount: 0 };
  var mermaidCount = 0;
  var currentDocRelPath = 'index.md';
  var currentFormat = 'md';
  var currentFileName = 'index.md';
  var currentRawText = '';
  var currentAnnotations = [];
  var selTimer = null;
  var pendingSelData = null;
  var codeLineNumbersEnabled = true;
  var codeAutoCollapseEnabled = true;
  var panguSpacingEnabled = false;
  var zoomState = { scale: 1, tx: 0, ty: 0 };
  var svgState = {
    sanitizedMarkup: '',
    bg: 'checker',
    viewMode: 'preview',
    scale: 1,
    tx: 0,
    ty: 0,
    natW: 0,
    natH: 0,
    elCount: 0
  };
  var codeState = {
    wrap: false,
    viewMode: 'code',
    lang: 'plaintext',
    isJson: false,
    parsedJson: null,
    jsonValid: false
  };
  var txtState = {
    mode: 'prose'
  };
  var htmlState = {
    mode: 'reader',
    rawHtml: ''
  };
  var csvState = {
    headers: [],
    rows: [],
    filteredIndices: [],
    sortCol: -1,
    sortDir: 0,
    filterText: '',
    visibleLimit: 500
  };

  function bridge() {
    return window.cloudReadBridge || null;
  }

  function decodeBase64Utf8(b64) {
    var bin = atob(b64);
    var bytes = new Uint8Array(bin.length);
    for (var i = 0; i < bin.length; i++) {
      bytes[i] = bin.charCodeAt(i);
    }
    return new TextDecoder('utf-8').decode(bytes);
  }

  function encodeBase64Utf8(str) {
    var bytes = new TextEncoder().encode(str);
    var bin = '';
    for (var i = 0; i < bytes.length; i++) {
      bin += String.fromCharCode(bytes[i]);
    }
    return btoa(bin);
  }

  function escapeHtml(s) {
    return String(s)
      .replace(/&/g, '&amp;')
      .replace(/</g, '&lt;')
      .replace(/>/g, '&gt;')
      .replace(/"/g, '&quot;');
  }

  function resolveRelativeUrl(raw) {
    var cleaned = (raw || '').trim();
    if (!cleaned) return '';
    try {
      var relBase = (currentDocRelPath || 'index.md').replace(/^\/+/, '');
      if (cleaned.charAt(0) === '/') {
        var rootUrl = new URL('.' + cleaned, 'https://cloudread.local/pkg/');
        if (rootUrl.pathname.indexOf('/pkg/') !== 0) return '';
        return rootUrl.href;
      }
      var resolved = new URL(cleaned, 'https://cloudread.local/pkg/' + relBase);
      if (resolved.pathname.indexOf('/pkg/') !== 0) return '';
      return resolved.href;
    } catch (e) {
      return '';
    }
  }

  function extractRelativePkgPath(raw) {
    var href = resolveRelativeUrl(raw);
    if (!href) return '';
    try {
      var u = new URL(href);
      var prefix = '/pkg/';
      if (u.pathname.indexOf(prefix) === 0) {
        return decodeURIComponent(u.pathname.slice(prefix.length));
      }
    } catch (e) {
      // ignore
    }
    return '';
  }

  function applyStyleInternal(style) {
    if (!style) return;
    var root = document.documentElement;
    if (style.theme) {
      currentTheme = style.theme;
      root.setAttribute('data-theme', currentTheme);
      var lightLink = document.getElementById('hljs-light');
      var darkLink = document.getElementById('hljs-dark');
      var isDarkVariant = (currentTheme === 'dark' || currentTheme === 'oled');
      if (lightLink && darkLink) {
        lightLink.disabled = isDarkVariant;
        darkLink.disabled = !isDarkVariant;
      }
    }
    if (style.accentColor) {
      root.style.setProperty('--cr-accent', String(style.accentColor));
    }
    if (style.customFontUrl !== undefined) {
      var fontStyleEl = document.getElementById('cr-custom-font-style');
      if (!fontStyleEl) {
        fontStyleEl = document.createElement('style');
        fontStyleEl.id = 'cr-custom-font-style';
        document.head.appendChild(fontStyleEl);
      }
      var fUrl = String(style.customFontUrl || '').trim();
      if (fUrl) {
        fontStyleEl.textContent = '@font-face { font-family: "CRCustomFont"; src: url("' + fUrl.replace(/"/g, '') + '"); font-display: swap; }';
        root.style.setProperty('--cr-font-family', '"CRCustomFont", "HarmonyOS Sans SC", "HarmonyOS Sans", sans-serif');
      } else {
        fontStyleEl.textContent = '';
        root.style.setProperty('--cr-font-family', '"HarmonyOS Sans SC", "HarmonyOS Sans", -apple-system, BlinkMacSystemFont, "Segoe UI", sans-serif');
      }
    }
    if (style.codeLineNumbers !== undefined) codeLineNumbersEnabled = !!style.codeLineNumbers;
    if (style.codeAutoCollapse !== undefined) codeAutoCollapseEnabled = !!style.codeAutoCollapse;
    if (style.panguSpacing !== undefined) panguSpacingEnabled = !!style.panguSpacing;
    if (style.fontSize) root.style.setProperty('--cr-font-size', style.fontSize + 'px');
    if (style.lineHeight) root.style.setProperty('--cr-line-height', String(style.lineHeight));
    if (style.marginX !== undefined) {
      if (style.leftPad === undefined) root.style.setProperty('--cr-pad-left', style.marginX + 'px');
      if (style.rightPad === undefined) root.style.setProperty('--cr-pad-right', style.marginX + 'px');
    }
    if (style.leftPad !== undefined) root.style.setProperty('--cr-pad-left', style.leftPad + 'px');
    if (style.rightPad !== undefined) root.style.setProperty('--cr-pad-right', style.rightPad + 'px');
    if (style.topPad !== undefined) root.style.setProperty('--cr-top-pad', style.topPad + 'px');
    if (style.bottomPad !== undefined) root.style.setProperty('--cr-bottom-pad', style.bottomPad + 'px');
  }

  function protectInlineCode(segment, codeTokens, sentinel) {
    var out = '';
    var i = 0;
    var len = segment.length;
    while (i < len) {
      if (segment.charAt(i) !== '`') {
        var next = segment.indexOf('`', i);
        if (next < 0) {
          out += segment.slice(i);
          break;
        }
        out += segment.slice(i, next);
        i = next;
      }
      var openEnd = i;
      while (openEnd < len && segment.charAt(openEnd) === '`') openEnd++;
      var tickCount = openEnd - i;
      var closePos = -1;
      var j = openEnd;
      while (j < len) {
        if (segment.charAt(j) !== '`') {
          var nt = segment.indexOf('`', j);
          if (nt < 0) break;
          j = nt;
        }
        var runEnd = j;
        while (runEnd < len && segment.charAt(runEnd) === '`') runEnd++;
        if (runEnd - j === tickCount) {
          closePos = runEnd;
          break;
        }
        j = runEnd;
      }
      if (closePos > 0) {
        var idx = codeTokens.length;
        codeTokens.push(segment.slice(i, closePos));
        out += sentinel + idx + '@@';
        i = closePos;
      } else {
        out += segment.slice(i, openEnd);
        i = openEnd;
      }
    }
    return out;
  }

  function protectCodeSegments(src) {
    var sentinel = '@@CRCODE_';
    while (src.indexOf(sentinel) >= 0) sentinel += 'X';
    var codeTokens = [];
    var fenceRe = /(^|\n)( {0,3}(`{3,})[^`\r\n]*\r?\n(?:[\s\S]*?\r?\n)? {0,3}\3`*[ \t]*\r?(?=\n|$)| {0,3}(~{3,})[^\r\n]*\r?\n(?:[\s\S]*?\r?\n)? {0,3}\4~*[ \t]*\r?(?=\n|$))/g;
    var text = src.replace(fenceRe, function (_, lead, fence) {
      var idx = codeTokens.length;
      codeTokens.push(fence);
      return lead + sentinel + idx + '@@';
    });
    // Keep inline code scanning isolated from fenced placeholders and paragraph breaks.
    var splitRe = new RegExp('(' + sentinel + '\\d+@@|\\r?\\n[ \\t]*\\r?\\n)', 'g');
    var parts = text.split(splitRe);
    for (var p = 0; p < parts.length; p++) {
      if (p % 2 === 0 && parts[p].indexOf('`') >= 0) {
        parts[p] = protectInlineCode(parts[p], codeTokens, sentinel);
      }
    }
    return { text: parts.join(''), codeTokens: codeTokens, sentinel: sentinel };
  }

  function restoreCodeSegments(text, codeCtx) {
    if (!codeCtx) return text;
    var codeTokens = Array.isArray(codeCtx) ? codeCtx : codeCtx.codeTokens;
    if (!codeTokens || codeTokens.length === 0) return text;
    var sentinel = (!Array.isArray(codeCtx) && codeCtx.sentinel) ? codeCtx.sentinel : '@@CRCODE_';
    var re = new RegExp(sentinel + '(\\d+)@@', 'g');
    var out = text;
    for (var pass = 0; pass < 4 && out.indexOf(sentinel) >= 0; pass++) {
      var next = out.replace(re, function (_, n) {
        return codeTokens[Number(n)] || '';
      });
      if (next === out) break;
      out = next;
    }
    return out;
  }

  function extractFrontmatter(src) {
    var m = src.match(/^(?:\uFEFF)?---\r?\n([\s\S]*?)\r?\n---(?:\r?\n|$)/);
    if (!m) {
      return { body: src, entries: [] };
    }
    var block = m[1];
    var lines = block.split(/\r?\n/);
    if (lines.length === 0 || lines.length > 80) {
      return { body: src, entries: [] };
    }
    var hasKeyLine = false;
    for (var i = 0; i < lines.length; i++) {
      if (/^[A-Za-z0-9_\-\u4e00-\u9fa5]+\s*:/.test(lines[i])) {
        hasKeyLine = true;
        break;
      }
    }
    if (!hasKeyLine) {
      return { body: src, entries: [] };
    }

    var entries = [];
    var current = null;
    for (var j = 0; j < lines.length; j++) {
      var line = lines[j];
      var trimmed = line.trim();
      if (!trimmed || trimmed.charAt(0) === '#') continue;
      var kv = line.match(/^([A-Za-z0-9_\-\u4e00-\u9fa5]+)\s*:\s*(.*)$/);
      if (kv) {
        var key = kv[1].trim();
        var val = kv[2].trim();
        if (val.charAt(0) === '[' && val.charAt(val.length - 1) === ']') {
          val = val.slice(1, -1).split(',').map(function (s) {
            return s.trim().replace(/^["']|["']$/g, '');
          }).filter(Boolean).join(' · ');
        } else {
          val = val.replace(/^["']|["']$/g, '');
        }
        current = { key: key, values: val ? [val] : [] };
        entries.push(current);
      } else if (current && /^\s*-\s+(.+)$/.test(line)) {
        var itemMatch = line.match(/^\s*-\s+(.+)$/);
        if (itemMatch) {
          current.values.push(itemMatch[1].trim().replace(/^["']|["']$/g, ''));
        }
      }
    }

    var cleanEntries = [];
    for (var k = 0; k < entries.length; k++) {
      var joined = entries[k].values.join(' · ').trim();
      if (joined) {
        cleanEntries.push({ key: entries[k].key, value: joined });
      }
    }
    if (cleanEntries.length === 0) {
      return { body: src, entries: [] };
    }
    return {
      body: src.slice(m[0].length),
      entries: cleanEntries
    };
  }

  function renderFrontmatterCard(entries) {
    if (!entries || entries.length === 0) return '';
    var rows = '';
    for (var i = 0; i < entries.length; i++) {
      rows += '<div class="frontmatter-row">' +
        '<span class="frontmatter-key">' + escapeHtml(entries[i].key) + '</span>' +
        '<span class="frontmatter-val">' + escapeHtml(entries[i].value) + '</span>' +
        '</div>';
    }
    return '<section class="frontmatter-card" aria-label="' + escapeHtml(rL('文档元数据')) + '">' + rows + '</section>\n';
  }

  function preprocessDetails(protectedText, codeCtx) {
    var detailTokens = [];
    var text = protectedText.replace(/<details\b([^>]*)>(?:\s*<summary\b[^>]*>([\s\S]*?)<\/summary>)?/gi, function (_, attrs, summary) {
      var idx = detailTokens.length;
      var isOpen = /\bopen\b/i.test(attrs || '');
      var restoredSummary = summary ? restoreCodeSegments(summary, codeCtx) : '';
      var cleanSummary = restoredSummary ? restoredSummary.replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim() : rL('点击展开详情');
      detailTokens.push({ open: isOpen, summary: cleanSummary || rL('点击展开详情') });
      return '\n\n@@CRDETAILS_OPEN_' + idx + '@@\n\n';
    });
    text = text.replace(/<\/details>/gi, '\n\n@@CRDETAILS_CLOSE@@\n\n');
    return { text: text, tokens: detailTokens };
  }

  function restoreDetailsHtml(html, detailTokens) {
    if (!detailTokens || detailTokens.length === 0) return html;
    var out = html.replace(/(?:<p>\s*)?@@CRDETAILS_OPEN_(\d+)@@(?:\s*<\/p>)?/g, function (_, n) {
      var info = detailTokens[Number(n)];
      if (!info) return '';
      var openAttr = info.open ? ' open' : '';
      return '<details class="cr-details"' + openAttr + '><summary>' + escapeHtml(info.summary) + '</summary><div class="cr-details-body">';
    });
    out = out.replace(/(?:<p>\s*)?@@CRDETAILS_CLOSE@@(?:\s*<\/p>)?/g, '</div></details>');
    return out;
  }

  function preprocessFootnotes(protectedText, codeCtx) {
    var defs = {};
    var lines = protectedText.split(/\r?\n/);
    var keptLines = [];
    var i = 0;
    while (i < lines.length) {
      var defMatch = lines[i].match(/^\[\^([^\]\s]+)\]:[ \t]*(.*)$/);
      if (defMatch) {
        var defId = defMatch[1];
        var bodyParts = [defMatch[2]];
        i++;
        while (i < lines.length && (/^(?:[ ]{2,}|\t)(.+)$/.test(lines[i]) || lines[i].trim() === '')) {
          if (lines[i].trim() === '') {
            if (i + 1 < lines.length && /^(?:[ ]{2,}|\t)/.test(lines[i + 1])) {
              bodyParts.push('');
              i++;
              continue;
            }
            break;
          }
          bodyParts.push(lines[i].replace(/^(?:[ ]{2,}|\t)/, ''));
          i++;
        }
        defs[defId] = restoreCodeSegments(bodyParts.join(' ').trim(), codeCtx);
        continue;
      }
      keptLines.push(lines[i]);
      i++;
    }

    var usedOrder = [];
    var idToNumber = {};
    var text = keptLines.join('\n').replace(/\[\^([^\]\s]+)\]/g, function (m, id) {
      if (!Object.prototype.hasOwnProperty.call(defs, id)) {
        return m;
      }
      if (!Object.prototype.hasOwnProperty.call(idToNumber, id)) {
        usedOrder.push(id);
        idToNumber[id] = usedOrder.length;
      }
      return '@@CRFN_REF_' + idToNumber[id] + '@@';
    });

    return { text: text, defs: defs, usedOrder: usedOrder };
  }

  function restoreFootnotesHtml(html, fnCtx, md, mathTokens) {
    if (!fnCtx || !fnCtx.usedOrder || fnCtx.usedOrder.length === 0) {
      return html;
    }
    var out = html.replace(/@@CRFN_REF_(\d+)@@/g, function (_, numStr) {
      return '<sup class="cr-fn-ref" id="cr-fnref-' + numStr + '"><a href="#cr-fn-' + numStr + '">[' + numStr + ']</a></sup>';
    });

    var listHtml = '';
    for (var i = 0; i < fnCtx.usedOrder.length; i++) {
      var id = fnCtx.usedOrder[i];
      var num = i + 1;
      var rawBody = fnCtx.defs[id] || '';
      var mathRes = renderMathInMarkdown(rawBody);
      var renderedBody = md.renderInline(mathRes.text);
      renderedBody = renderedBody.replace(/@@CRMATH_(\d+)@@/g, function (_, n) {
        return mathRes.tokens[Number(n)] || '';
      });
      if (mathTokens && mathTokens.length > 0) {
        renderedBody = renderedBody.replace(/@@CRMATH_(\d+)@@/g, function (_, n) {
          return mathTokens[Number(n)] || '';
        });
      }
      listHtml += '<li id="cr-fn-' + num + '">' + renderedBody +
        ' <a class="cr-fn-back" href="#cr-fnref-' + num + '" aria-label="' + escapeHtml(rL('返回正文')) + '">↩</a></li>';
    }
    out += '\n<section class="cr-footnotes"><hr/><ol>' + listHtml + '</ol></section>';
    return out;
  }

  function renderMathInMarkdown(src) {
    if (!window.katex) {
      return { text: src, tokens: [] };
    }
    var codeCtx = protectCodeSegments(src);
    var text = codeCtx.text;
    var mathTokens = [];

    text = text.replace(/\$\$([\s\S]+?)\$\$/g, function (m, expr) {
      var idx = mathTokens.length;
      var html;
      try {
        html = '<div class="katex-display">' + window.katex.renderToString(expr.trim(), { displayMode: true, throwOnError: false }) + '</div>';
      } catch (e) {
        html = '<pre class="katex-error">' + escapeHtml(expr) + '</pre>';
      }
      mathTokens.push(html);
      return '\n\n@@CRMATH_' + idx + '@@\n\n';
    });

    text = text.replace(/(^|[^\\$])\$([^\n$]+?)\$/g, function (m, prefix, expr) {
      if (/^\s/.test(expr) || /\s$/.test(expr)) {
        return m;
      }
      var idx = mathTokens.length;
      var html;
      try {
        html = window.katex.renderToString(expr.trim(), { displayMode: false, throwOnError: false });
      } catch (e) {
        html = '<code class="katex-error">' + escapeHtml(expr) + '</code>';
      }
      mathTokens.push(html);
      return prefix + '@@CRMATH_' + idx + '@@';
    });

    text = restoreCodeSegments(text, codeCtx);
    return { text: text, tokens: mathTokens };
  }

  function createMarkdownEngine() {
    var md = window.markdownit({
      html: false,
      linkify: true,
      typographer: false,
      breaks: false
    });

    md.renderer.rules.fence = function (tokens, idx) {
      var token = tokens[idx];
      var info = (token.info || '').trim();
      var lang = info.split(/\s+/)[0].toLowerCase();
      var code = token.content || '';

      if (lang === 'mermaid') {
        var mid = 'cr-mermaid-' + (++mermaidCount);
        return '<div class="mermaid-wrap"><div class="mermaid" id="' + mid + '" data-src="' + encodeBase64Utf8(code) + '">' + escapeHtml(code) + '</div></div>\n';
      }

      var label = lang ? escapeHtml(lang) : 'TEXT';
      var b64Code = encodeBase64Utf8(code);
      var rawLines = code.replace(/\r\n/g, '\n').split('\n');
      if (rawLines.length > 1 && rawLines[rawLines.length - 1] === '') rawLines.pop();
      var lineCount = rawLines.length;
      var shouldCollapse = codeAutoCollapseEnabled && lineCount > 25;
      var bodyCodeHtml = '';
      if (codeLineNumbersEnabled && lineCount >= 2) {
        bodyCodeHtml = buildNumberedCodeHtml(code, lang);
      } else {
        bodyCodeHtml = '<pre><code class="hljs">' + highlightCodeText(code, lang) + '</code></pre>';
      }
      var toggleHtml = shouldCollapse
        ? '<button type="button" class="code-collapse-btn" data-total-lines="' + lineCount + '">' + escapeHtml(rLf('展开全部 {0} 行', [lineCount])) + '</button>'
        : '';
      return (
        '<div class="code-wrap' + (shouldCollapse ? ' is-collapsed' : '') + '">' +
        '<div class="code-header">' +
        '<span class="code-lang">' + label + (lineCount >= 2 ? (' · ' + escapeHtml(rLf('{0} 行', [lineCount]))) : '') + '</span>' +
        '<button type="button" class="copy-btn" data-code="' + b64Code + '">' + escapeHtml(rL('复制')) + '</button>' +
        '</div>' +
        bodyCodeHtml +
        toggleHtml +
        '</div>\n'
      );
    };

    md.renderer.rules.table_open = function () {
      return '<div class="table-wrap"><table>\n';
    };
    md.renderer.rules.table_close = function () {
      return '</table></div>\n';
    };

    var defaultImage = md.renderer.rules.image || function (tokens, idx, options, env, self) {
      return self.renderToken(tokens, idx, options);
    };
    md.renderer.rules.image = function (tokens, idx, options, env, self) {
      var token = tokens[idx];
      var src = token.attrGet('src') || '';
      if (src && !/^(https?:|data:|blob:)/i.test(src)) {
        var resolved = resolveRelativeUrl(src);
        if (resolved) {
          token.attrSet('src', resolved);
        }
      }
      token.attrSet('loading', 'lazy');
      return defaultImage(tokens, idx, options, env, self);
    };

    return md;
  }

  function enhanceTaskLists(container) {
    var items = container.querySelectorAll('li');
    for (var i = 0; i < items.length; i++) {
      var li = items[i];
      var firstChild = li.firstChild;
      var targetTextNode = null;
      if (firstChild && firstChild.nodeType === Node.TEXT_NODE) {
        targetTextNode = firstChild;
      } else if (firstChild && firstChild.tagName === 'P' && firstChild.firstChild && firstChild.firstChild.nodeType === Node.TEXT_NODE) {
        targetTextNode = firstChild.firstChild;
      }
      if (!targetTextNode) continue;
      var m = targetTextNode.nodeValue.match(/^\[([ xX])\]\s+/);
      if (m) {
        li.classList.add('task-list-item');
        targetTextNode.nodeValue = targetTextNode.nodeValue.slice(m[0].length);
        var cb = document.createElement('input');
        cb.type = 'checkbox';
        cb.className = 'task-checkbox';
        cb.disabled = true;
        cb.checked = m[1].toLowerCase() === 'x';
        targetTextNode.parentNode.insertBefore(cb, targetTextNode);
      }
    }
  }

  function enhanceAlerts(container) {
    var labels = {
      note: rL('说明 · NOTE'),
      tip: rL('提示 · TIP'),
      important: rL('重要 · IMPORTANT'),
      warning: rL('警告 · WARNING'),
      caution: rL('注意 · CAUTION')
    };
    var blockquotes = container.querySelectorAll('blockquote');
    for (var i = 0; i < blockquotes.length; i++) {
      var bq = blockquotes[i];
      var firstP = bq.firstElementChild;
      if (!firstP || firstP.tagName !== 'P') continue;
      var firstNode = firstP.firstChild;
      if (!firstNode || firstNode.nodeType !== Node.TEXT_NODE) continue;
      var m = firstNode.nodeValue.match(/^\s*\[!(NOTE|TIP|IMPORTANT|WARNING|CAUTION)\](?:\r?\n|\s+|$)/i);
      if (!m) continue;

      var typeLower = m[1].toLowerCase();
      firstNode.nodeValue = firstNode.nodeValue.slice(m[0].length);
      if (!firstNode.nodeValue) {
        firstP.removeChild(firstNode);
      }
      while (firstP.firstChild && firstP.firstChild.tagName === 'BR') {
        firstP.removeChild(firstP.firstChild);
      }
      if (!firstP.textContent.trim() && firstP.children.length === 0) {
        bq.removeChild(firstP);
      }

      bq.classList.add('cr-alert', 'cr-alert-' + typeLower);
      var titleEl = document.createElement('div');
      titleEl.className = 'cr-alert-title';
      titleEl.innerHTML = '<span class="cr-alert-dot"></span><span>' + escapeHtml(labels[typeLower] || typeLower.toUpperCase()) + '</span>';
      bq.insertBefore(titleEl, bq.firstChild);
    }
  }

  function toHeadingSlug(raw) {
    return String(raw || '').toLowerCase().replace(/[^\w\u4e00-\u9fa5\s-]/g, '').trim().replace(/\s+/g, '-');
  }

  function buildTocFromDom(container) {
    tocList = [];
    slugMap = {};
    var headings = container.querySelectorAll('h1, h2, h3, h4, h5, h6');
    for (var i = 0; i < headings.length; i++) {
      var h = headings[i];
      if (h.closest('.frontmatter-card, .cr-footnotes, .cr-alert-title')) continue;
      var title = (h.textContent || '').replace(/\s+/g, ' ').trim();
      var hid = 'cr-h-' + tocList.length;
      h.id = hid;
      var slug = toHeadingSlug(title);
      if (slug && !Object.prototype.hasOwnProperty.call(slugMap, slug)) {
        slugMap[slug] = hid;
      }
      tocList.push({
        id: hid,
        level: Number(h.tagName.slice(1)),
        text: title || rLf('章节 {0}', [tocList.length + 1])
      });
    }
  }

  function computeDocStats(container) {
    var clone = container.cloneNode(true);
    var ignoreNodes = clone.querySelectorAll('.frontmatter-card, .code-header, .katex-mathml, .mermaid-wrap, script, style');
    for (var i = 0; i < ignoreNodes.length; i++) {
      if (ignoreNodes[i].parentNode) {
        ignoreNodes[i].parentNode.removeChild(ignoreNodes[i]);
      }
    }
    var rawText = clone.textContent || '';
    var charCount = rawText.replace(/\s+/g, '').length;
    var cjkMatches = rawText.match(/[\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]/g);
    var cjkCount = cjkMatches ? cjkMatches.length : 0;
    var nonCjk = rawText.replace(/[\u4e00-\u9fff\u3040-\u30ff\uac00-\ud7af]/g, ' ');
    var latinMatches = nonCjk.match(/[A-Za-z0-9_]+/g);
    var latinCount = latinMatches ? latinMatches.length : 0;
    var wordCount = cjkCount + latinCount;
    var readMinutes = wordCount > 0 ? Math.max(1, Math.ceil((cjkCount / 380) + (latinCount / 220))) : 1;
    currentStats = {
      charCount: charCount,
      wordCount: wordCount,
      readMinutes: readMinutes,
      headingCount: tocList.length
    };
  }

  function getActiveHeadingId() {
    if (!tocList || tocList.length === 0) return '';
    var active = tocList[0].id;
    for (var i = 0; i < tocList.length; i++) {
      var el = document.getElementById(tocList[i].id);
      if (!el) continue;
      if (el.getBoundingClientRect().top <= 96) {
        active = tocList[i].id;
      } else {
        break;
      }
    }
    return active;
  }

  function parseSvgPixelAttr(raw) {
    if (!raw) return 0;
    var s = String(raw).trim().toLowerCase();
    if (!s || s === 'auto' || s.charAt(s.length - 1) === '%') return 0;
    var n = parseFloat(s);
    return (!isNaN(n) && n > 0) ? n : 0;
  }

  function computeFitDimensions(natW, natH, maxW, maxH) {
    var w = (natW > 0 && isFinite(natW)) ? natW : 600;
    var h = (natH > 0 && isFinite(natH)) ? natH : 400;
    var availW = Math.max(120, maxW || 360);
    var availH = Math.max(120, maxH || 400);
    var scale = Math.min(availW / w, availH / h);
    if (!isFinite(scale) || scale <= 0) scale = 1;
    return {
      width: Math.max(1, Math.round(w * scale)),
      height: Math.max(1, Math.round(h * scale))
    };
  }

  function escapeRegExpStr(str) {
    return String(str).replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  }

  function rewriteSvgCloneIds(svgClone, suffix) {
    var idMap = {};
    var oldIds = [];
    var allEls = [svgClone];
    var descendants = svgClone.querySelectorAll ? svgClone.querySelectorAll('*') : [];
    for (var i = 0; i < descendants.length; i++) {
      allEls.push(descendants[i]);
    }
    for (var j = 0; j < allEls.length; j++) {
      var el = allEls[j];
      var oid = el.getAttribute ? el.getAttribute('id') : '';
      if (oid && !Object.prototype.hasOwnProperty.call(idMap, oid)) {
        var nid = oid + suffix;
        idMap[oid] = nid;
        oldIds.push(oid);
      }
    }
    if (oldIds.length === 0) return;
    // Sort longest-first so prefix IDs never corrupt longer sibling IDs
    oldIds.sort(function (a, b) { return b.length - a.length; });
    for (var k = 0; k < allEls.length; k++) {
      var node = allEls[k];
      if (!node.getAttribute) continue;
      var curId = node.getAttribute('id');
      if (curId && Object.prototype.hasOwnProperty.call(idMap, curId)) {
        node.setAttribute('id', idMap[curId]);
      }
      var tagName = (node.localName || node.tagName || '').toLowerCase();
      if (tagName === 'style' && node.textContent) {
        var css = node.textContent;
        for (var s = 0; s < oldIds.length; s++) {
          var key = oldIds[s];
          css = css.replace(new RegExp('#' + escapeRegExpStr(key) + '(?![A-Za-z0-9_-])', 'g'), '#' + idMap[key]);
        }
        node.textContent = css;
      }
      var refAttrs = ['style', 'marker-start', 'marker-mid', 'marker-end', 'clip-path', 'mask', 'fill', 'stroke', 'filter'];
      for (var r = 0; r < refAttrs.length; r++) {
        var attrName = refAttrs[r];
        var val = node.getAttribute(attrName);
        if (!val || val.indexOf('url(') < 0) continue;
        var nextVal = val;
        for (var u = 0; u < oldIds.length; u++) {
          var uk = oldIds[u];
          nextVal = nextVal.replace(
            new RegExp('url\\(([\'"]?)#' + escapeRegExpStr(uk) + '\\1\\)', 'g'),
            'url($1#' + idMap[uk] + '$1)'
          );
        }
        if (nextVal !== val) node.setAttribute(attrName, nextVal);
      }
      var hrefAttrs = ['href', 'xlink:href'];
      for (var h = 0; h < hrefAttrs.length; h++) {
        var hn = hrefAttrs[h];
        var hv = node.getAttribute(hn);
        if (hv && hv.charAt(0) === '#') {
          var hk = hv.slice(1);
          if (Object.prototype.hasOwnProperty.call(idMap, hk)) {
            node.setAttribute(hn, '#' + idMap[hk]);
          }
        }
      }
    }
  }

  function prepareSvgCloneForZoom(svgEl, availW, availH) {
    var clone = svgEl.cloneNode(true);
    rewriteSvgCloneIds(clone, '-zm' + Date.now().toString(36));
    var vb = svgEl.getAttribute('viewBox') || clone.getAttribute('viewBox');
    var natW = 0;
    var natH = 0;
    if (vb) {
      var parts = vb.trim().split(/[\s,]+/);
      if (parts.length === 4) {
        var vw = parseFloat(parts[2]);
        var vh = parseFloat(parts[3]);
        if (vw > 0) natW = vw;
        if (vh > 0) natH = vh;
      }
    }
    if (!natW) natW = parseSvgPixelAttr(svgEl.getAttribute('width'));
    if (!natH) natH = parseSvgPixelAttr(svgEl.getAttribute('height'));
    if ((!natW || !natH) && svgEl.getBoundingClientRect) {
      var rect = svgEl.getBoundingClientRect();
      if (!natW && rect.width > 0) natW = rect.width;
      if (!natH && rect.height > 0) natH = rect.height;
    }
    if (!natW) natW = 600;
    if (!natH) natH = 400;
    if (!clone.getAttribute('viewBox')) {
      clone.setAttribute('viewBox', '0 0 ' + natW + ' ' + natH);
    }
    if (!clone.getAttribute('xmlns')) {
      clone.setAttribute('xmlns', 'http://www.w3.org/2000/svg');
    }
    var fit = computeFitDimensions(natW, natH, Math.max(240, availW * 0.92), Math.max(200, availH * 0.86));
    clone.setAttribute('width', String(fit.width));
    clone.setAttribute('height', String(fit.height));
    clone.style.width = fit.width + 'px';
    clone.style.height = fit.height + 'px';
    clone.style.maxWidth = 'none';
    clone.style.maxHeight = 'none';
    clone.style.display = 'block';
    return clone;
  }

  function renderMermaidBlocks() {
    if (!window.mermaid) return;
    var nodes = document.querySelectorAll('#md-content .mermaid');
    if (!nodes || nodes.length === 0) return;

    window.mermaid.initialize({
      startOnLoad: false,
      securityLevel: 'strict',
      theme: (currentTheme === 'dark' || currentTheme === 'oled') ? 'dark' : 'default'
    });

    for (var i = 0; i < nodes.length; i++) {
      (function (el) {
        var b64 = el.getAttribute('data-src');
        if (!b64) return;
        var code = decodeBase64Utf8(b64);
        var id = 'mmd-' + Math.random().toString(36).slice(2, 9);
        window.mermaid.render(id, code).then(function (res) {
          el.innerHTML = res.svg;
        }).catch(function () {
          el.innerHTML = '<pre>' + escapeHtml(code) + '</pre>';
          var wrap = el.closest ? el.closest('.mermaid-wrap') : null;
          var expBtn = wrap ? wrap.querySelector('.cr-expand-btn') : null;
          if (expBtn) expBtn.style.display = 'none';
        });
      })(nodes[i]);
    }
  }

  function bindInteractions(container) {
    var copyBtns = container.querySelectorAll('.copy-btn');
    for (var i = 0; i < copyBtns.length; i++) {
      copyBtns[i].addEventListener('click', function () {
        var btn = this;
        var b64 = btn.getAttribute('data-code') || '';
        var text = decodeBase64Utf8(b64);
        if (bridge() && typeof bridge().copyCode === 'function') {
          bridge().copyCode(text);
        }
        var old = btn.textContent;
        btn.textContent = rL('已复制');
        setTimeout(function () {
          btn.textContent = old;
        }, 1200);
      });
    }

    var collapseBtns = container.querySelectorAll('.code-collapse-btn');
    for (var cb = 0; cb < collapseBtns.length; cb++) {
      collapseBtns[cb].addEventListener('click', function (ev) {
        ev.stopPropagation();
        var wrap = this.closest('.code-wrap');
        if (!wrap) return;
        var nowCollapsed = wrap.classList.toggle('is-collapsed');
        var total = this.getAttribute('data-total-lines') || '';
        this.textContent = nowCollapsed ? rLf('展开全部 {0} 行', [total]) : rL('收起代码');
      });
    }

    enhanceZoomableBlocks(container);

    var imgs = container.querySelectorAll('img');
    for (var j = 0; j < imgs.length; j++) {
      imgs[j].addEventListener('click', function () {
        var src = this.getAttribute('src') || '';
        var alt = this.getAttribute('alt') || '';
        if (bridge() && typeof bridge().openImage === 'function') {
          bridge().openImage(src, alt);
        }
      });
    }

    var wikiLinks = container.querySelectorAll('a.cr-wikilink');
    for (var w = 0; w < wikiLinks.length; w++) {
      wikiLinks[w].addEventListener('click', function (ev) {
        ev.preventDefault();
        var wikiTarget = this.getAttribute('data-wiki') || '';
        var wikiAnchor = this.getAttribute('data-anchor') || '';
        if ((wikiTarget || wikiAnchor) && bridge() && typeof bridge().openWikiLink === 'function') {
          bridge().openWikiLink(wikiTarget, wikiAnchor);
        }
      });
    }

    var links = container.querySelectorAll('a:not(.cr-wikilink)');
    for (var k = 0; k < links.length; k++) {
      links[k].addEventListener('click', function (ev) {
        var href = this.getAttribute('href') || '';
        if (!href) return;
        ev.preventDefault();
        if (href.charAt(0) === '#') {
          var anchorRaw = href.slice(1);
          var target = document.getElementById(anchorRaw);
          if (!target) {
            try {
              var decoded = toHeadingSlug(decodeURIComponent(anchorRaw));
              if (Object.prototype.hasOwnProperty.call(slugMap, decoded)) {
                target = document.getElementById(slugMap[decoded]);
              }
            } catch (e) {
              // ignore invalid URI encoding
            }
          }
          if (target) target.scrollIntoView({ behavior: 'smooth', block: 'start' });
          return;
        }
        if (/^https?:\/\//i.test(href)) {
          if (bridge() && typeof bridge().openExternalUrl === 'function') {
            bridge().openExternalUrl(href);
          }
          return;
        }
        if (/\.(md|markdown|svg|pdf|csv|tsv|html|htm|txt|log|json|xml|yaml|yml)(#.*)?$/i.test(href)) {
          var relDoc = extractRelativePkgPath(href.split('#')[0]);
          if (relDoc && bridge() && typeof bridge().openRelativeDoc === 'function') {
            bridge().openRelativeDoc(relDoc);
          }
        }
      });
    }
  }

  function clearSearchHighlights() {
    var marks = document.querySelectorAll('#md-content mark.cr-hit');
    for (var i = 0; i < marks.length; i++) {
      var mark = marks[i];
      var parent = mark.parentNode;
      if (!parent) continue;
      var frag = document.createDocumentFragment();
      while (mark.firstChild) {
        frag.appendChild(mark.firstChild);
      }
      parent.replaceChild(frag, mark);
      parent.normalize();
    }
    searchHits = [];
    activeHitIndex = -1;
  }

  function highlightActiveHit(scrollIntoViewFlag) {
    for (var i = 0; i < searchHits.length; i++) {
      searchHits[i].classList.toggle('active', i === activeHitIndex);
    }
    if (scrollIntoViewFlag && activeHitIndex >= 0 && searchHits[activeHitIndex]) {
      searchHits[activeHitIndex].scrollIntoView({ behavior: 'smooth', block: 'center' });
    }
    if (bridge() && typeof bridge().onSearchResult === 'function') {
      bridge().onSearchResult(searchHits.length > 0 ? activeHitIndex + 1 : 0, searchHits.length);
    }
  }

  window.crSearch = function (query) {
    clearSearchHighlights();
    var q = (query || '').trim();
    if (!q) {
      if (bridge() && typeof bridge().onSearchResult === 'function') {
        bridge().onSearchResult(0, 0);
      }
      return;
    }

    var container = document.getElementById('md-content');
    var lowerQ = q.toLowerCase();
    var walker = document.createTreeWalker(container, NodeFilter.SHOW_TEXT, {
      acceptNode: function (node) {
        if (!node.nodeValue || !node.nodeValue.trim()) return NodeFilter.FILTER_REJECT;
        var p = node.parentElement;
        if (!p) return NodeFilter.FILTER_REJECT;
        if (p.closest('.code-header, .katex-mathml, .mermaid-wrap, .fmt-toolbar, .cr-gutter, script, style')) {
          return NodeFilter.FILTER_REJECT;
        }
        return NodeFilter.FILTER_ACCEPT;
      }
    });

    var textNodes = [];
    var n;
    while ((n = walker.nextNode())) {
      textNodes.push(n);
    }

    for (var i = 0; i < textNodes.length; i++) {
      var tn = textNodes[i];
      var val = tn.nodeValue;
      var lower = val.toLowerCase();
      var start = 0;
      var pos = lower.indexOf(lowerQ, start);
      if (pos === -1) continue;

      var frag = document.createDocumentFragment();
      while (pos !== -1) {
        if (pos > start) {
          frag.appendChild(document.createTextNode(val.slice(start, pos)));
        }
        var mark = document.createElement('mark');
        mark.className = 'cr-hit';
        mark.textContent = val.slice(pos, pos + q.length);
        frag.appendChild(mark);
        searchHits.push(mark);
        start = pos + q.length;
        pos = lower.indexOf(lowerQ, start);
      }
      if (start < val.length) {
        frag.appendChild(document.createTextNode(val.slice(start)));
      }
      tn.parentNode.replaceChild(frag, tn);
    }

    activeHitIndex = searchHits.length > 0 ? 0 : -1;
    highlightActiveHit(true);
  };

  window.crSearchNav = function (delta) {
    if (searchHits.length === 0) return;
    activeHitIndex = (activeHitIndex + delta + searchHits.length) % searchHits.length;
    highlightActiveHit(true);
  };

  window.crApplyStyle = function (styleJson) {
    try {
      var style = typeof styleJson === 'string' ? JSON.parse(styleJson) : styleJson;
      var oldTheme = currentTheme;
      applyStyleInternal(style);
      if (currentFormat === 'md' && style && style.theme && style.theme !== oldTheme) {
        renderMermaidBlocks();
      }
    } catch (e) {
      // ignore invalid style JSON
    }
  };

  window.crScrollToHeading = function (id) {
    var key = String(id || '').trim();
    if (!key) return;
    var slug = toHeadingSlug(key);
    var el = document.getElementById(key) ||
      (Object.prototype.hasOwnProperty.call(slugMap, slug) ? document.getElementById(slugMap[slug]) : null);
    if (el) {
      el.scrollIntoView({ behavior: 'smooth', block: 'start' });
    }
  };

  window.crScrollToTop = function () {
    window.scrollTo({ top: 0, behavior: 'smooth' });
  };

  window.crGetTocState = function () {
    return JSON.stringify({
      toc: tocList,
      activeId: getActiveHeadingId(),
      stats: currentStats
    });
  };

  window.crGetSpeechParagraphs = function () {
    var container = document.getElementById('md-content');
    if (!container) {
      return '[]';
    }
    var clone = container.cloneNode(true);
    var skipNodes = clone.querySelectorAll('.frontmatter-card, .code-header, pre, .katex-mathml, .mermaid-wrap, script, style, .cr-fn-back, .fmt-toolbar, .csv-toolbar');
    for (var i = 0; i < skipNodes.length; i++) {
      if (skipNodes[i].parentNode) {
        skipNodes[i].parentNode.removeChild(skipNodes[i]);
      }
    }
    var blocks = clone.querySelectorAll('h1, h2, h3, h4, h5, h6, p, li, blockquote, summary, td, th');
    var paragraphs = [];
    for (var j = 0; j < blocks.length; j++) {
      var el = blocks[j];
      var tag = el.tagName;
      if (tag === 'BLOCKQUOTE' && el.querySelector('p')) {
        continue;
      }
      if (tag === 'LI' && el.querySelector('p, ul, ol')) {
        continue;
      }
      var txt = (el.textContent || '').replace(/\s+/g, ' ').trim();
      if (txt) {
        paragraphs.push(txt);
      }
    }
    if (paragraphs.length === 0) {
      var fallbackLines = (clone.textContent || '').split(/\r?\n/);
      for (var k = 0; k < fallbackLines.length; k++) {
        var lineTxt = fallbackLines[k].replace(/\s+/g, ' ').trim();
        if (lineTxt) {
          paragraphs.push(lineTxt);
        }
      }
    }
    return JSON.stringify(paragraphs);
  };

  window.crScrollToRatio = function (ratio) {
    var clamped = Math.max(0, Math.min(1, ratio));
    lastStableRatio = clamped;
    var maxScroll = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
    if (maxScroll <= 0) return;
    suppressScrollReport = true;
    window.scrollTo({ top: Math.round(maxScroll * clamped), behavior: 'auto' });
    setTimeout(function () {
      suppressScrollReport = false;
    }, 250);
  };

  function setBodyFormatMode(fmt) {
    var classes = ['mode-md', 'mode-svg', 'mode-code', 'mode-txt', 'mode-csv', 'mode-html', 'mode-wide'];
    for (var i = 0; i < classes.length; i++) {
      document.body.classList.remove(classes[i]);
    }
    document.body.classList.add('mode-' + fmt);
    if (fmt === 'svg' || fmt === 'csv' || fmt === 'code') {
      document.body.classList.add('mode-wide');
    }
  }

  function formatByteCount(len) {
    if (len < 1024) return len + ' B';
    if (len < 1024 * 1024) return (len / 1024).toFixed(1) + ' KB';
    return (len / (1024 * 1024)).toFixed(2) + ' MB';
  }

  function notifyMetaReady() {
    if (bridge() && typeof bridge().onTocReady === 'function') {
      bridge().onTocReady(JSON.stringify(tocList));
    }
    if (bridge() && typeof bridge().onDocStats === 'function') {
      bridge().onDocStats(JSON.stringify(currentStats));
    }
  }

  function highlightCodeText(codeText, langName) {
    if (window.hljs) {
      try {
        if (langName && window.hljs.getLanguage(langName)) {
          return window.hljs.highlight(codeText, { language: langName, ignoreIllegals: true }).value;
        }
        return window.hljs.highlightAuto(codeText).value;
      } catch (e) {
        return escapeHtml(codeText);
      }
    }
    return escapeHtml(codeText);
  }

  function buildNumberedCodeHtml(codeText, langName) {
    var highlighted = highlightCodeText(codeText, langName);
    var rawLines = codeText.replace(/\r\n/g, '\n').split('\n');
    if (rawLines.length > 1 && rawLines[rawLines.length - 1] === '') {
      rawLines.pop();
    }
    var hlLines = highlighted.replace(/\r\n/g, '\n').split('\n');
    if (hlLines.length > 1 && hlLines[hlLines.length - 1] === '') {
      hlLines.pop();
    }
    var numHtml = '';
    var codeHtml = '';
    var count = Math.max(rawLines.length, hlLines.length);
    for (var i = 0; i < count; i++) {
      numHtml += '<span class="ln" id="cr-ln-' + (i + 1) + '">' + (i + 1) + '</span>';
      codeHtml += '<span class="cl">' + (hlLines[i] !== undefined ? hlLines[i] : '') + '</span>';
    }
    return '<div class="cr-code-grid">' +
      '<div class="cr-gutter" aria-hidden="true">' + numHtml + '</div>' +
      '<pre class="cr-code-pre"><code class="hljs">' + codeHtml + '</code></pre>' +
      '</div>';
  }

  function sanitizeUrlAttr(val) {
    var trimmed = (val || '').replace(/[\u0000-\u0020]+/g, '');
    if (!trimmed) return '';
    if (/^(javascript|vbscript|file):/i.test(trimmed)) return '';
    if (/^data:/i.test(trimmed) && !/^data:image\/(png|jpe?g|gif|webp|bmp);/i.test(trimmed)) return '';
    return trimmed;
  }

  function sanitizeCssText(css) {
    var out = (css || '').replace(/\/\*[\s\S]*?\*\//g, '');
    out = out.replace(/\\([0-9a-fA-F]{1,6})[\t\r\n\f ]?/g, function (_m, hex) {
      var code = parseInt(hex, 16);
      return (!isNaN(code) && code > 0 && code <= 0x10ffff) ? String.fromCodePoint(code) : '';
    });
    out = out.replace(/\\([^\r\n\f0-9a-fA-F])/g, '$1');
    out = out.replace(/@import\b[^;{}]*;?/gi, '');
    out = out.replace(/expression\s*\(/gi, 'none(');
    out = out.replace(/url\s*\(\s*([^)]*)\)/gi, function (_m, inner) {
      var raw = (inner || '').trim().replace(/^['"]|['"]$/g, '').replace(/[\u0000-\u0020]+/g, '');
      if (raw.charAt(0) === '#' || /^https:\/\/cloudread\.local\//i.test(raw) ||
        /^data:image\/(png|jpe?g|gif|webp|bmp);/i.test(raw)) {
        return 'url(' + inner + ')';
      }
      return 'none';
    });
    return out;
  }

  function isUnsafeExternalSvgHref(val) {
    return /^https?:\/\//i.test(val) || /^\/\//.test(val);
  }

  function sanitizeSvgElementTree(el) {
    var forbidden = ['script', 'iframe', 'object', 'embed', 'link', 'audio', 'video', 'form', 'input', 'button', 'meta',
      'animate', 'animatetransform', 'animatemotion', 'set', 'foreignobject', 'handler', 'discard'];
    var children = el.children ? Array.prototype.slice.call(el.children) : [];
    for (var i = 0; i < children.length; i++) {
      var child = children[i];
      var tag = (child.localName || child.tagName || '').toLowerCase();
      if (forbidden.indexOf(tag) >= 0) {
        if (child.parentNode) child.parentNode.removeChild(child);
        continue;
      }
      sanitizeSvgElementTree(child);
    }
    if (el.attributes) {
      var attrs = Array.prototype.slice.call(el.attributes);
      for (var j = 0; j < attrs.length; j++) {
        var attr = attrs[j];
        var name = attr.name.toLowerCase();
        var value = attr.value || '';
        if (name.indexOf('on') === 0) {
          el.removeAttribute(attr.name);
        } else if (name === 'href' || name === 'xlink:href' || name === 'src' || name === 'action' || name === 'formaction') {
          var cleanUrl = sanitizeUrlAttr(value);
          if (!cleanUrl || isUnsafeExternalSvgHref(cleanUrl)) {
            el.removeAttribute(attr.name);
          }
        } else if (name === 'style') {
          var cleanSvgStyle = sanitizeCssText(value).trim();
          if (!cleanSvgStyle) {
            el.removeAttribute(attr.name);
          } else {
            el.setAttribute(attr.name, cleanSvgStyle);
          }
        }
      }
    }
  }

  function sanitizeSvgMarkup(rawSvg) {
    var parser = new DOMParser();
    var doc = parser.parseFromString(rawSvg || '', 'image/svg+xml');
    var parseErr = doc.querySelector('parsererror');
    var svgEl = doc.documentElement;
    if (parseErr || !svgEl || (svgEl.localName || svgEl.tagName || '').toLowerCase() !== 'svg') {
      return { ok: false, markup: '', natW: 0, natH: 0, elCount: 0, error: parseErr ? (parseErr.textContent || rL('XML 解析失败')).slice(0, 160) : rL('非有效 SVG 根节点') };
    }
    sanitizeSvgElementTree(svgEl);
    var styleTags = svgEl.querySelectorAll('style');
    for (var i = 0; i < styleTags.length; i++) {
      styleTags[i].textContent = sanitizeCssText(styleTags[i].textContent || '');
    }
    var vb = svgEl.getAttribute('viewBox');
    var natW = parseSvgPixelAttr(svgEl.getAttribute('width'));
    var natH = parseSvgPixelAttr(svgEl.getAttribute('height'));
    if (vb) {
      var parts = vb.trim().split(/[\s,]+/);
      if (parts.length === 4) {
        var vw = parseFloat(parts[2]);
        var vh = parseFloat(parts[3]);
        if (!natW && vw > 0) natW = vw;
        if (!natH && vh > 0) natH = vh;
      }
    } else if (natW > 0 && natH > 0) {
      svgEl.setAttribute('viewBox', '0 0 ' + natW + ' ' + natH);
    }
    if (!svgEl.getAttribute('xmlns')) {
      svgEl.setAttribute('xmlns', 'http://www.w3.org/2000/svg');
    }
    var elCount = svgEl.querySelectorAll('*').length + 1;
    var serialized = new XMLSerializer().serializeToString(svgEl);
    return {
      ok: true,
      markup: serialized,
      natW: Math.round(natW),
      natH: Math.round(natH),
      elCount: elCount,
      error: ''
    };
  }

  function applySvgTransform() {
    var inner = document.getElementById('cr-svg-inner');
    var pctEl = document.getElementById('cr-svg-zoom-pct');
    if (inner) {
      inner.style.transform = 'translate(' + svgState.tx.toFixed(1) + 'px,' + svgState.ty.toFixed(1) + 'px) scale(' + svgState.scale.toFixed(3) + ')';
    }
    if (pctEl) {
      pctEl.textContent = Math.round(svgState.scale * 100) + '%';
    }
  }

  function renderSvgView(container) {
    var info = sanitizeSvgMarkup(currentRawText);
    svgState.sanitizedMarkup = info.markup;
    svgState.natW = info.natW;
    svgState.natH = info.natH;
    svgState.elCount = info.elCount;

    var sizeText = (info.natW > 0 && info.natH > 0) ? (info.natW + ' × ' + info.natH) : rL('自适应尺寸');
    var byteText = formatByteCount(new TextEncoder().encode(currentRawText).length);

    var toolbarHtml = '<div class="fmt-toolbar svg-toolbar">' +
      '<div class="fmt-seg">' +
      '<button type="button" class="fmt-chip' + (svgState.viewMode === 'preview' ? ' active' : '') + '" data-svg-mode="preview">' + escapeHtml(rL('图形预览')) + '</button>' +
      '<button type="button" class="fmt-chip' + (svgState.viewMode === 'source' ? ' active' : '') + '" data-svg-mode="source">' + escapeHtml(rL('SVG 源码')) + '</button>' +
      '</div>' +
      (svgState.viewMode === 'preview'
        ? '<div class="fmt-seg">' +
          '<button type="button" class="svg-bg-dot bg-checker' + (svgState.bg === 'checker' ? ' active' : '') + '" data-svg-bg="checker" title="' + escapeHtml(rL('透明棋盘格')) + '"></button>' +
          '<button type="button" class="svg-bg-dot bg-light' + (svgState.bg === 'light' ? ' active' : '') + '" data-svg-bg="light" title="' + escapeHtml(rL('纯白')) + '"></button>' +
          '<button type="button" class="svg-bg-dot bg-slate' + (svgState.bg === 'slate' ? ' active' : '') + '" data-svg-bg="slate" title="' + escapeHtml(rL('深灰')) + '"></button>' +
          '<button type="button" class="svg-bg-dot bg-dark' + (svgState.bg === 'dark' ? ' active' : '') + '" data-svg-bg="dark" title="' + escapeHtml(rL('纯黑')) + '"></button>' +
          '</div>' +
          '<div class="fmt-seg">' +
          '<button type="button" class="fmt-btn" id="cr-svg-out">−</button>' +
          '<span class="fmt-meta" id="cr-svg-zoom-pct">' + Math.round(svgState.scale * 100) + '%</span>' +
          '<button type="button" class="fmt-btn" id="cr-svg-in">+</button>' +
          '<button type="button" class="fmt-btn" id="cr-svg-fit">' + escapeHtml(rL('适应')) + '</button>' +
          '</div>'
        : '<button type="button" class="fmt-btn primary" id="cr-copy-raw-btn">' + escapeHtml(rL('复制源码')) + '</button>') +
      '<span class="fmt-meta">' + escapeHtml(sizeText) + (info.ok ? (' · ' + escapeHtml(rLf('{0} 元素', [info.elCount]))) : '') + ' · ' + escapeHtml(byteText) + '</span>' +
      '</div>';

    if (svgState.viewMode === 'source') {
      container.innerHTML = toolbarHtml +
        '<div class="code-viewer-card">' + buildNumberedCodeHtml(currentRawText, 'xml') + '</div>';
      var copyBtn = document.getElementById('cr-copy-raw-btn');
      if (copyBtn) {
        copyBtn.addEventListener('click', function () {
          if (bridge() && typeof bridge().copyCode === 'function') bridge().copyCode(currentRawText);
        });
      }
    } else if (!info.ok) {
      container.innerHTML = toolbarHtml +
        '<div class="fmt-error-box">' + escapeHtml(rLf('SVG 解析失败：{0}', [info.error])) + '</div>' +
        '<div class="code-viewer-card">' + buildNumberedCodeHtml(currentRawText, 'xml') + '</div>';
    } else {
      container.innerHTML = toolbarHtml +
        '<div class="svg-stage bg-' + svgState.bg + '" id="cr-svg-stage">' +
        '<div class="svg-inner" id="cr-svg-inner">' + info.markup + '</div>' +
        '</div>' +
        '<div class="svg-hint">' + escapeHtml(rL('双指无损缩放 · 单指拖动平移 · 双击放大 / 复位')) + '</div>';
      var stageEl = document.getElementById('cr-svg-stage');
      var svgNode = document.querySelector('#cr-svg-inner > svg');
      if (svgNode) {
        var stageW = (stageEl && stageEl.clientWidth > 0) ? stageEl.clientWidth : Math.max(240, (window.innerWidth || 360) - 32);
        var stageH = (stageEl && stageEl.clientHeight > 0) ? stageEl.clientHeight : Math.max(240, (window.innerHeight || 640) - 180);
        var svgFit = computeFitDimensions(info.natW || 600, info.natH || 400, stageW * 0.92, stageH * 0.92);
        svgNode.style.width = svgFit.width + 'px';
        svgNode.style.height = svgFit.height + 'px';
        svgNode.style.maxWidth = 'none';
        svgNode.style.maxHeight = 'none';
        svgNode.style.display = 'block';
      }
      applySvgTransform();
      bindSvgStageGestures();
    }

    var modeBtns = container.querySelectorAll('[data-svg-mode]');
    for (var i = 0; i < modeBtns.length; i++) {
      modeBtns[i].addEventListener('click', function () {
        svgState.viewMode = this.getAttribute('data-svg-mode') || 'preview';
        renderSvgView(container);
      });
    }
    var bgBtns = container.querySelectorAll('[data-svg-bg]');
    for (var j = 0; j < bgBtns.length; j++) {
      bgBtns[j].addEventListener('click', function () {
        svgState.bg = this.getAttribute('data-svg-bg') || 'checker';
        var stage = document.getElementById('cr-svg-stage');
        if (stage) {
          stage.className = 'svg-stage bg-' + svgState.bg;
        }
        var all = container.querySelectorAll('[data-svg-bg]');
        for (var k = 0; k < all.length; k++) {
          all[k].classList.toggle('active', all[k].getAttribute('data-svg-bg') === svgState.bg);
        }
      });
    }
    var zoomInBtn = document.getElementById('cr-svg-in');
    var zoomOutBtn = document.getElementById('cr-svg-out');
    var fitBtn = document.getElementById('cr-svg-fit');
    if (zoomInBtn) {
      zoomInBtn.addEventListener('click', function () {
        svgState.scale = Math.min(12, svgState.scale * 1.25);
        applySvgTransform();
      });
    }
    if (zoomOutBtn) {
      zoomOutBtn.addEventListener('click', function () {
        svgState.scale = Math.max(0.2, svgState.scale / 1.25);
        applySvgTransform();
      });
    }
    if (fitBtn) {
      fitBtn.addEventListener('click', function () {
        svgState.scale = 1;
        svgState.tx = 0;
        svgState.ty = 0;
        applySvgTransform();
      });
    }

    tocList = [];
    currentStats = { charCount: currentRawText.length, wordCount: info.elCount, readMinutes: 1, headingCount: 0 };
    notifyMetaReady();
  }

  function bindPanZoomGestures(stage, state, opts) {
    var activePointers = {};
    var lastTapTime = 0;
    var startPinchDist = 0;
    var startPinchScale = 1;
    var lastPanX = 0;
    var lastPanY = 0;

    function getPointers() {
      var keys = Object.keys(activePointers);
      var out = [];
      for (var i = 0; i < keys.length; i++) out.push(activePointers[keys[i]]);
      return out;
    }

    stage.addEventListener('pointerdown', function (ev) {
      try { stage.setPointerCapture(ev.pointerId); } catch (e) { /* ignore */ }
      activePointers[ev.pointerId] = { x: ev.clientX, y: ev.clientY };
      var pts = getPointers();
      if (pts.length === 1) {
        lastPanX = ev.clientX;
        lastPanY = ev.clientY;
        var now = Date.now();
        if (now - lastTapTime < 280) {
          if (state.scale > opts.doubleTapThreshold) {
            state.scale = opts.baseScale;
            state.tx = 0;
            state.ty = 0;
          } else {
            state.scale = opts.doubleTapScale;
            if (opts.resetPanOnZoomIn) {
              state.tx = 0;
              state.ty = 0;
            }
          }
          opts.onApply();
          lastTapTime = 0;
        } else {
          lastTapTime = now;
        }
      } else if (pts.length === 2) {
        var dx = pts[0].x - pts[1].x;
        var dy = pts[0].y - pts[1].y;
        startPinchDist = Math.max(10, Math.sqrt(dx * dx + dy * dy));
        startPinchScale = state.scale;
      }
    });

    stage.addEventListener('pointermove', function (ev) {
      if (!Object.prototype.hasOwnProperty.call(activePointers, ev.pointerId)) return;
      activePointers[ev.pointerId] = { x: ev.clientX, y: ev.clientY };
      var pts = getPointers();
      if (pts.length === 1) {
        state.tx += ev.clientX - lastPanX;
        state.ty += ev.clientY - lastPanY;
        lastPanX = ev.clientX;
        lastPanY = ev.clientY;
        opts.onApply();
      } else if (pts.length >= 2 && startPinchDist > 0) {
        var dx = pts[0].x - pts[1].x;
        var dy = pts[0].y - pts[1].y;
        state.scale = Math.max(opts.minScale, Math.min(opts.maxScale, startPinchScale * (Math.sqrt(dx * dx + dy * dy) / startPinchDist)));
        opts.onApply();
      }
    });

    function endPointer(ev) {
      delete activePointers[ev.pointerId];
      var pts = getPointers();
      if (pts.length === 1) {
        lastPanX = pts[0].x;
        lastPanY = pts[0].y;
      }
    }

    stage.addEventListener('pointerup', endPointer);
    stage.addEventListener('pointercancel', endPointer);
  }

  function bindSvgStageGestures() {
    var stage = document.getElementById('cr-svg-stage');
    if (!stage) return;
    bindPanZoomGestures(stage, svgState, {
      minScale: 0.2,
      maxScale: 12,
      baseScale: 1,
      doubleTapThreshold: 1.2,
      doubleTapScale: 2.5,
      resetPanOnZoomIn: false,
      onApply: applySvgTransform
    });
  }

  window.crRequestSvgPng = function (scale, mode) {
    try {
      var markup = svgState.sanitizedMarkup || sanitizeSvgMarkup(currentRawText).markup;
      if (!markup) {
        if (bridge() && typeof bridge().onSvgPngError === 'function') {
          bridge().onSvgPngError(rL('SVG 内容为空或解析失败'));
        }
        return;
      }
      var baseW = svgState.natW > 0 ? svgState.natW : 800;
      var baseH = svgState.natH > 0 ? svgState.natH : 600;
      var reqScale = (typeof scale === 'number' && scale > 0) ? scale : 2;
      var outW = Math.round(baseW * reqScale);
      var outH = Math.round(baseH * reqScale);
      var maxSide = 3072;
      if (outW > maxSide || outH > maxSide) {
        var ratio = maxSide / Math.max(outW, outH);
        outW = Math.max(1, Math.round(outW * ratio));
        outH = Math.max(1, Math.round(outH * ratio));
      }

      var exportMarkup = markup;
      try {
        var expDoc = new DOMParser().parseFromString(markup, 'image/svg+xml');
        var expSvg = expDoc.documentElement;
        if (expSvg && (expSvg.localName || expSvg.tagName || '').toLowerCase() === 'svg') {
          if (!expSvg.getAttribute('viewBox')) {
            expSvg.setAttribute('viewBox', '0 0 ' + baseW + ' ' + baseH);
          }
          if (!expSvg.getAttribute('xmlns')) {
            expSvg.setAttribute('xmlns', 'http://www.w3.org/2000/svg');
          }
          expSvg.setAttribute('width', String(outW));
          expSvg.setAttribute('height', String(outH));
          exportMarkup = new XMLSerializer().serializeToString(expSvg);
        }
      } catch (serErr) {
        exportMarkup = markup;
      }
      var b64Svg = encodeBase64Utf8(exportMarkup);
      var img = new Image();
      img.onload = function () {
        try {
          var canvas = document.createElement('canvas');
          canvas.width = outW;
          canvas.height = outH;
          var ctx = canvas.getContext('2d');
          if (svgState.bg === 'light') {
            ctx.fillStyle = '#ffffff';
            ctx.fillRect(0, 0, outW, outH);
          } else if (svgState.bg === 'slate') {
            ctx.fillStyle = '#2d333b';
            ctx.fillRect(0, 0, outW, outH);
          } else if (svgState.bg === 'dark') {
            ctx.fillStyle = '#0f1115';
            ctx.fillRect(0, 0, outW, outH);
          }
          ctx.drawImage(img, 0, 0, outW, outH);
          var dataUrl = canvas.toDataURL('image/png');
          var prefix = 'data:image/png;base64,';
          var pureB64 = dataUrl.indexOf(prefix) === 0 ? dataUrl.slice(prefix.length) : dataUrl;
          if (bridge() && typeof bridge().onSvgPngReady === 'function') {
            bridge().onSvgPngReady(pureB64, mode || 'save');
          }
        } catch (err) {
          if (bridge() && typeof bridge().onSvgPngError === 'function') {
            bridge().onSvgPngError(rLf('绘制 PNG 失败: {0}', [String(err)]));
          }
        }
      };
      img.onerror = function () {
        if (bridge() && typeof bridge().onSvgPngError === 'function') {
          bridge().onSvgPngError(rL('SVG 转光栅图像失败'));
        }
      };
      img.src = 'data:image/svg+xml;base64,' + b64Svg;
    } catch (e) {
      if (bridge() && typeof bridge().onSvgPngError === 'function') {
        bridge().onSvgPngError(String(e));
      }
    }
  };

  function detectHighlightLangFromName(fileName) {
    var lower = (fileName || '').toLowerCase();
    var dot = lower.lastIndexOf('.');
    var ext = dot >= 0 ? lower.slice(dot) : '';
    var map = {
      '.ts': 'typescript', '.tsx': 'typescript', '.ets': 'typescript',
      '.js': 'javascript', '.jsx': 'javascript', '.mjs': 'javascript', '.cjs': 'javascript',
      '.json': 'json', '.xml': 'xml', '.svg': 'xml', '.html': 'xml', '.htm': 'xml',
      '.yaml': 'yaml', '.yml': 'yaml',
      '.toml': 'ini', '.ini': 'ini', '.conf': 'ini', '.cfg': 'ini', '.env': 'ini', '.properties': 'ini',
      '.py': 'python', '.java': 'java', '.kt': 'kotlin',
      '.c': 'c', '.h': 'cpp', '.hpp': 'cpp', '.cc': 'cpp', '.cpp': 'cpp',
      '.cs': 'csharp', '.go': 'go', '.rs': 'rust', '.swift': 'swift',
      '.rb': 'ruby', '.php': 'php',
      '.sh': 'bash', '.bash': 'bash', '.zsh': 'bash',
      '.sql': 'sql', '.css': 'css', '.scss': 'scss', '.less': 'less',
      '.diff': 'diff', '.patch': 'diff', '.lua': 'lua', '.r': 'r', '.graphql': 'graphql'
    };
    return map[ext] || 'plaintext';
  }

  function buildJsonTreeHtml(value, keyLabel, depth) {
    if (value !== null && typeof value === 'object') {
      var isArr = Array.isArray(value);
      var keys = isArr ? value : Object.keys(value);
      var len = keys.length;
      var openAttr = depth < 2 ? ' open' : '';
      var labelPart = keyLabel !== null ? ('<span class="jt-key">' + escapeHtml(JSON.stringify(keyLabel)) + '</span><span class="jt-colon">: </span>') : '';
      var summaryMeta = isArr ? ('Array[' + len + ']') : ('Object{' + len + '}');
      if (len === 0) {
        return '<div class="jt-leaf">' + labelPart + '<span class="jt-brace">' + (isArr ? '[]' : '{}') + '</span></div>';
      }
      var inner = '';
      var maxChildren = Math.min(len, 200);
      for (var i = 0; i < maxChildren; i++) {
        if (isArr) {
          inner += buildJsonTreeHtml(value[i], String(i), depth + 1);
        } else {
          var k = keys[i];
          inner += buildJsonTreeHtml(value[k], k, depth + 1);
        }
      }
      if (len > maxChildren) {
        inner += '<div class="jt-more">' + escapeHtml(rLf('... 其余 {0} 项已省略', [len - maxChildren])) + '</div>';
      }
      return '<details class="jt-node"' + openAttr + '><summary>' + labelPart +
        '<span class="jt-meta">' + escapeHtml(summaryMeta) + '</span></summary>' +
        '<div class="jt-children">' + inner + '</div></details>';
    }
    var valHtml = '';
    if (typeof value === 'string') {
      valHtml = '<span class="jt-str">' + escapeHtml(JSON.stringify(value)) + '</span>';
    } else if (typeof value === 'number') {
      valHtml = '<span class="jt-num">' + escapeHtml(String(value)) + '</span>';
    } else if (typeof value === 'boolean') {
      valHtml = '<span class="jt-bool">' + (value ? 'true' : 'false') + '</span>';
    } else {
      valHtml = '<span class="jt-null">null</span>';
    }
    return '<div class="jt-leaf">' +
      (keyLabel !== null ? ('<span class="jt-key">' + escapeHtml(JSON.stringify(keyLabel)) + '</span><span class="jt-colon">: </span>') : '') +
      valHtml + '</div>';
  }

  function extractCodeOutline(text, lang) {
    tocList = [];
    if (lang === 'json' && codeState.jsonValid && codeState.parsedJson && typeof codeState.parsedJson === 'object' && !Array.isArray(codeState.parsedJson)) {
      var topKeys = Object.keys(codeState.parsedJson);
      for (var k = 0; k < Math.min(topKeys.length, 80); k++) {
        tocList.push({ id: 'cr-jkey-' + k, level: 1, text: topKeys[k] });
      }
      return;
    }
    var lines = text.replace(/\r\n/g, '\n').split('\n');
    for (var i = 0; i < lines.length && tocList.length < 120; i++) {
      var line = lines[i];
      var m = null;
      if (lang === 'yaml') {
        m = line.match(/^([A-Za-z0-9_.-]+):\s*(?:$|\S)/);
      } else {
        m = line.match(/^\s*(?:export\s+)?(?:default\s+)?(?:async\s+)?(?:class|interface|struct|enum|function|def|fn|func|type)\s+([A-Za-z_$][A-Za-z0-9_$]*)/);
      }
      if (m) {
        tocList.push({ id: 'cr-ln-' + (i + 1), level: 1, text: (i + 1) + ': ' + m[1] });
      }
    }
  }

  function renderCodeView(container) {
    var lang = codeState.lang;
    var displayText = currentRawText;
    if (codeState.isJson && codeState.jsonValid && codeState.viewMode === 'formatted') {
      try {
        displayText = JSON.stringify(codeState.parsedJson, null, 2);
      } catch (e) {
        displayText = currentRawText;
      }
    }
    var linesCount = displayText.replace(/\r\n/g, '\n').split('\n').length;
    var byteText = formatByteCount(new TextEncoder().encode(currentRawText).length);

    var toolbar = '<div class="fmt-toolbar">' +
      '<span class="fmt-badge">' + escapeHtml(lang.toUpperCase()) + '</span>' +
      '<span class="fmt-meta">' + escapeHtml(rLf('{0} 行', [linesCount])) + ' · ' + escapeHtml(byteText) + '</span>' +
      '<div class="fmt-spacer"></div>' +
      (codeState.isJson && codeState.jsonValid
        ? '<div class="fmt-seg">' +
          '<button type="button" class="fmt-chip' + (codeState.viewMode === 'code' ? ' active' : '') + '" data-code-mode="code">' + escapeHtml(rL('原源码')) + '</button>' +
          '<button type="button" class="fmt-chip' + (codeState.viewMode === 'formatted' ? ' active' : '') + '" data-code-mode="formatted">' + escapeHtml(rL('格式化')) + '</button>' +
          '<button type="button" class="fmt-chip' + (codeState.viewMode === 'tree' ? ' active' : '') + '" data-code-mode="tree">' + escapeHtml(rL('折叠树')) + '</button>' +
          '</div>'
        : '') +
      (codeState.viewMode !== 'tree'
        ? '<button type="button" class="fmt-btn' + (codeState.wrap ? ' active' : '') + '" id="cr-code-wrap">' + escapeHtml(rL(codeState.wrap ? '取消换行' : '自动换行')) + '</button>'
        : '<button type="button" class="fmt-btn" id="cr-jt-expand">' + escapeHtml(rL('全展开')) + '</button><button type="button" class="fmt-btn" id="cr-jt-collapse">' + escapeHtml(rL('全收起')) + '</button>') +
      '<button type="button" class="fmt-btn primary" id="cr-copy-raw-btn">' + escapeHtml(rL('复制')) + '</button>' +
      '</div>';

    var bodyHtml = '';
    if (codeState.viewMode === 'tree' && codeState.jsonValid) {
      bodyHtml = '<div class="json-tree-card">' + buildJsonTreeHtml(codeState.parsedJson, null, 0) + '</div>';
    } else {
      bodyHtml = '<div class="code-viewer-card' + (codeState.wrap ? ' wrap-lines' : '') + '">' +
        buildNumberedCodeHtml(displayText, lang) + '</div>';
    }
    container.innerHTML = toolbar + bodyHtml;

    if (codeState.viewMode === 'tree') {
      var nodes = container.querySelectorAll('.json-tree-card > .jt-node > .jt-children > details, .json-tree-card > .jt-node > .jt-children > .jt-leaf');
      for (var n = 0; n < Math.min(nodes.length, 80); n++) {
        nodes[n].id = 'cr-jkey-' + n;
      }
    }

    extractCodeOutline(displayText, lang);
    currentStats = { charCount: currentRawText.length, wordCount: linesCount, readMinutes: Math.max(1, Math.ceil(linesCount / 180)), headingCount: tocList.length };
    notifyMetaReady();

    var copyBtn = document.getElementById('cr-copy-raw-btn');
    if (copyBtn) {
      copyBtn.addEventListener('click', function () {
        if (bridge() && typeof bridge().copyCode === 'function') bridge().copyCode(displayText);
      });
    }
    var wrapBtn = document.getElementById('cr-code-wrap');
    if (wrapBtn) {
      wrapBtn.addEventListener('click', function () {
        codeState.wrap = !codeState.wrap;
        renderCodeView(container);
      });
    }
    var modeBtns = container.querySelectorAll('[data-code-mode]');
    for (var i = 0; i < modeBtns.length; i++) {
      modeBtns[i].addEventListener('click', function () {
        codeState.viewMode = this.getAttribute('data-code-mode') || 'code';
        renderCodeView(container);
      });
    }
    var expBtn = document.getElementById('cr-jt-expand');
    var colBtn = document.getElementById('cr-jt-collapse');
    if (expBtn) {
      expBtn.addEventListener('click', function () {
        var all = container.querySelectorAll('.json-tree-card details.jt-node');
        for (var j = 0; j < all.length; j++) all[j].open = true;
      });
    }
    if (colBtn) {
      colBtn.addEventListener('click', function () {
        var all = container.querySelectorAll('.json-tree-card details.jt-node');
        for (var j = 0; j < all.length; j++) all[j].open = (j === 0);
      });
    }
  }

  function renderTxtView(container) {
    var lines = currentRawText.replace(/\r\n/g, '\n').split('\n');
    tocList = [];
    var byteText = formatByteCount(new TextEncoder().encode(currentRawText).length);

    var toolbar = '<div class="fmt-toolbar">' +
      '<div class="fmt-seg">' +
      '<button type="button" class="fmt-chip' + (txtState.mode === 'prose' ? ' active' : '') + '" data-txt-mode="prose">' + escapeHtml(rL('长文排版')) + '</button>' +
      '<button type="button" class="fmt-chip' + (txtState.mode === 'mono' ? ' active' : '') + '" data-txt-mode="mono">' + escapeHtml(rL('等宽行号')) + '</button>' +
      '</div>' +
      '<span class="fmt-meta">' + escapeHtml(rLf('{0} 行', [lines.length])) + ' · ' + escapeHtml(byteText) + '</span>' +
      '<div class="fmt-spacer"></div>' +
      '<button type="button" class="fmt-btn primary" id="cr-copy-raw-btn">' + escapeHtml(rL('复制全文')) + '</button>' +
      '</div>';

    if (txtState.mode === 'mono') {
      container.innerHTML = toolbar + '<div class="code-viewer-card wrap-lines">' + buildNumberedCodeHtml(currentRawText, 'plaintext') + '</div>';
      for (var m = 0; m < lines.length && tocList.length < 100; m++) {
        var lm = lines[m].trim();
        if (/^(第[零一二三四五六七八九十百千万0-9]+[章节回卷篇]|Chapter\s+\d+|Part\s+\d+|={3,}\s*\S+)/i.test(lm) && lm.length <= 60) {
          tocList.push({ id: 'cr-ln-' + (m + 1), level: 1, text: lm });
        }
      }
    } else {
      var body = '';
      for (var i = 0; i < lines.length; i++) {
        var line = lines[i].trim();
        if (!line) continue;
        if (/^(第[零一二三四五六七八九十百千万0-9]+[章节回卷篇]|Chapter\s+\d+|Part\s+\d+)/i.test(line) && line.length <= 60 && tocList.length < 150) {
          var hid = 'cr-h-' + tocList.length;
          tocList.push({ id: hid, level: 2, text: line });
          body += '<h2 id="' + hid + '" class="txt-heading">' + escapeHtml(line) + '</h2>';
        } else {
          body += '<p class="txt-para">' + escapeHtml(line) + '</p>';
        }
      }
      container.innerHTML = toolbar + '<div class="txt-prose">' + (body || '<div class="loading-tip">' + escapeHtml(rL('（空文本）')) + '</div>') + '</div>';
    }

    computeDocStats(container);
    notifyMetaReady();

    var modeBtns = container.querySelectorAll('[data-txt-mode]');
    for (var j = 0; j < modeBtns.length; j++) {
      modeBtns[j].addEventListener('click', function () {
        txtState.mode = this.getAttribute('data-txt-mode') || 'prose';
        renderTxtView(container);
      });
    }
    var copyBtn = document.getElementById('cr-copy-raw-btn');
    if (copyBtn) {
      copyBtn.addEventListener('click', function () {
        if (bridge() && typeof bridge().copyCode === 'function') bridge().copyCode(currentRawText);
      });
    }
  }

  function parseDelimitedText(text, delimiter) {
    var src = (text || '').replace(/^\uFEFF/, '');
    var rows = [];
    var row = [];
    var field = '';
    var inQuotes = false;
    var i = 0;
    while (i < src.length) {
      var ch = src.charAt(i);
      if (inQuotes) {
        if (ch === '"') {
          if (i + 1 < src.length && src.charAt(i + 1) === '"') {
            field += '"';
            i += 2;
          } else {
            inQuotes = false;
            i++;
          }
        } else {
          field += ch;
          i++;
        }
      } else {
        if (ch === '"' && field.length === 0) {
          inQuotes = true;
          i++;
        } else if (ch === delimiter) {
          row.push(field);
          field = '';
          i++;
        } else if (ch === '\r') {
          row.push(field);
          rows.push(row);
          row = [];
          field = '';
          i += (i + 1 < src.length && src.charAt(i + 1) === '\n') ? 2 : 1;
        } else if (ch === '\n') {
          row.push(field);
          rows.push(row);
          row = [];
          field = '';
          i++;
        } else {
          field += ch;
          i++;
        }
      }
    }
    if (field.length > 0 || row.length > 0) {
      row.push(field);
      rows.push(row);
    }
    return rows.filter(function (r) {
      return r.length > 1 || (r.length === 1 && r[0].trim() !== '');
    });
  }

  function rebuildCsvFilterAndSort() {
    var kw = (csvState.filterText || '').trim().toLowerCase();
    var indices = [];
    for (var i = 0; i < csvState.rows.length; i++) {
      if (!kw) {
        indices.push(i);
      } else {
        var r = csvState.rows[i];
        var matched = false;
        for (var c = 0; c < r.length; c++) {
          if (String(r[c] || '').toLowerCase().indexOf(kw) >= 0) {
            matched = true;
            break;
          }
        }
        if (matched) indices.push(i);
      }
    }
    if (csvState.sortCol >= 0 && csvState.sortDir !== 0) {
      var col = csvState.sortCol;
      var dir = csvState.sortDir;
      indices.sort(function (ia, ib) {
        var va = String((csvState.rows[ia] && csvState.rows[ia][col]) || '').trim();
        var vb = String((csvState.rows[ib] && csvState.rows[ib][col]) || '').trim();
        var na = Number(va.replace(/,/g, ''));
        var nb = Number(vb.replace(/,/g, ''));
        if (va !== '' && vb !== '' && !isNaN(na) && !isNaN(nb)) {
          return (na - nb) * dir;
        }
        return va.localeCompare(vb, 'zh-Hans-CN') * dir;
      });
    }
    csvState.filteredIndices = indices;
  }

  function updateCsvTableBody() {
    var host = document.getElementById('cr-csv-table-host');
    var statEl = document.getElementById('cr-csv-stat');
    if (!host) return;
    var headers = csvState.headers;
    var totalCols = headers.length;
    var indices = csvState.filteredIndices;
    var showCount = Math.min(indices.length, csvState.visibleLimit);

    if (statEl) {
      statEl.textContent = rLf('{0} / {1} 行 · {2} 列', [indices.length, csvState.rows.length, totalCols]);
    }

    var thead = '<thead><tr><th class="csv-idx-col">#</th>';
    for (var c = 0; c < totalCols; c++) {
      var indicator = '';
      if (csvState.sortCol === c && csvState.sortDir === 1) indicator = ' ▲';
      if (csvState.sortCol === c && csvState.sortDir === -1) indicator = ' ▼';
      thead += '<th class="csv-sortable" data-csv-col="' + c + '">' + escapeHtml(headers[c] || rLf('列 {0}', [c + 1])) + '<span class="csv-sort-ind">' + indicator + '</span></th>';
    }
    thead += '</tr></thead>';

    var tbody = '<tbody>';
    for (var i = 0; i < showCount; i++) {
      var row = csvState.rows[indices[i]] || [];
      tbody += '<tr><td class="csv-idx-col">' + (indices[i] + 1) + '</td>';
      for (var k = 0; k < totalCols; k++) {
        tbody += '<td>' + escapeHtml(row[k] !== undefined ? row[k] : '') + '</td>';
      }
      tbody += '</tr>';
    }
    tbody += '</tbody>';

    var moreBtn = showCount < indices.length
      ? '<div class="csv-more-wrap"><button type="button" class="fmt-btn primary" id="cr-csv-more">' + escapeHtml(rLf('加载更多 (+500 行，剩余 {0} 行)', [indices.length - showCount])) + '</button></div>'
      : '';

    host.innerHTML = '<div class="csv-scroll"><table class="csv-table">' + thead + tbody + '</table></div>' + moreBtn;

    var ths = host.querySelectorAll('th.csv-sortable');
    for (var t = 0; t < ths.length; t++) {
      ths[t].addEventListener('click', function () {
        var colIdx = Number(this.getAttribute('data-csv-col'));
        if (csvState.sortCol === colIdx) {
          csvState.sortDir = csvState.sortDir === 1 ? -1 : (csvState.sortDir === -1 ? 0 : 1);
          if (csvState.sortDir === 0) csvState.sortCol = -1;
        } else {
          csvState.sortCol = colIdx;
          csvState.sortDir = 1;
        }
        rebuildCsvFilterAndSort();
        updateCsvTableBody();
      });
    }
    var moreEl = document.getElementById('cr-csv-more');
    if (moreEl) {
      moreEl.addEventListener('click', function () {
        csvState.visibleLimit += 500;
        updateCsvTableBody();
      });
    }
  }

  function renderCsvView(container) {
    var isTsv = /\.tsv$/i.test(currentFileName || '');
    var parsed = parseDelimitedText(currentRawText, isTsv ? '\t' : ',');
    if (parsed.length === 0) {
      container.innerHTML = '<div class="loading-tip">' + escapeHtml(rL('（空表格）')) + '</div>';
      tocList = [];
      currentStats = { charCount: 0, wordCount: 0, readMinutes: 1, headingCount: 0 };
      notifyMetaReady();
      return;
    }
    var maxCols = 0;
    for (var i = 0; i < parsed.length; i++) {
      if (parsed[i].length > maxCols) maxCols = parsed[i].length;
    }
    var headers = [];
    for (var c = 0; c < maxCols; c++) {
      headers.push(parsed[0][c] !== undefined ? parsed[0][c] : rLf('列 {0}', [c + 1]));
    }
    csvState.headers = headers;
    csvState.rows = parsed.slice(1);
    csvState.sortCol = -1;
    csvState.sortDir = 0;
    csvState.filterText = '';
    csvState.visibleLimit = 500;
    rebuildCsvFilterAndSort();

    container.innerHTML = '<div class="fmt-toolbar csv-toolbar">' +
      '<span class="fmt-badge">' + (isTsv ? 'TSV' : 'CSV') + '</span>' +
      '<span class="fmt-meta" id="cr-csv-stat"></span>' +
      '<input type="search" id="cr-csv-filter" class="csv-filter-input" placeholder="' + escapeHtml(rL('筛选表格行关键字...')) + '" />' +
      '<button type="button" class="fmt-btn" id="cr-csv-reset">' + escapeHtml(rL('重置排序')) + '</button>' +
      '</div>' +
      '<div id="cr-csv-table-host"></div>';

    updateCsvTableBody();

    var filterEl = document.getElementById('cr-csv-filter');
    if (filterEl) {
      filterEl.addEventListener('input', function () {
        csvState.filterText = this.value || '';
        csvState.visibleLimit = 500;
        rebuildCsvFilterAndSort();
        updateCsvTableBody();
      });
    }
    var resetBtn = document.getElementById('cr-csv-reset');
    if (resetBtn) {
      resetBtn.addEventListener('click', function () {
        csvState.sortCol = -1;
        csvState.sortDir = 0;
        csvState.filterText = '';
        if (filterEl) filterEl.value = '';
        rebuildCsvFilterAndSort();
        updateCsvTableBody();
      });
    }

    tocList = [];
    currentStats = { charCount: currentRawText.length, wordCount: csvState.rows.length, readMinutes: 1, headingCount: 0 };
    notifyMetaReady();
  }

  var ALLOWED_HTML_TAGS = {
    a: 1, abbr: 1, address: 1, article: 1, aside: 1, b: 1, bdi: 1, bdo: 1,
    blockquote: 1, br: 1, caption: 1, cite: 1, code: 1, col: 1, colgroup: 1,
    data: 1, dd: 1, del: 1, details: 1, dfn: 1, div: 1, dl: 1, dt: 1, em: 1,
    figcaption: 1, figure: 1, footer: 1, h1: 1, h2: 1, h3: 1, h4: 1, h5: 1,
    h6: 1, header: 1, hr: 1, i: 1, img: 1, ins: 1, kbd: 1, li: 1, main: 1,
    mark: 1, nav: 1, ol: 1, p: 1, pre: 1, q: 1, rp: 1, rt: 1, ruby: 1, s: 1,
    samp: 1, section: 1, small: 1, span: 1, strong: 1, sub: 1, summary: 1,
    sup: 1, table: 1, tbody: 1, td: 1, tfoot: 1, th: 1, thead: 1, time: 1,
    tr: 1, u: 1, ul: 1, var: 1, wbr: 1
  };
  var DROP_HTML_SUBTREE_TAGS = {
    script: 1, style: 1, iframe: 1, object: 1, embed: 1, form: 1, input: 1,
    button: 1, textarea: 1, select: 1, option: 1, base: 1, link: 1, meta: 1,
    noscript: 1, template: 1, math: 1, portal: 1, frame: 1, frameset: 1,
    audio: 1, video: 1, source: 1, track: 1
  };
  var ALLOWED_HTML_ATTRS = {
    href: 1, src: 1, alt: 1, title: 1, colspan: 1, rowspan: 1, scope: 1,
    start: 1, reversed: 1, type: 1, align: 1, valign: 1, width: 1, height: 1,
    lang: 1, dir: 1, open: 1, datetime: 1, cite: 1, class: 1, id: 1, style: 1
  };
  var RESERVED_DOM_IDS = {
    window: 1, document: 1, location: 1, top: 1, self: 1, parent: 1,
    frames: 1, history: 1, navigator: 1, cloudReadBridge: 1, body: 1, head: 1
  };

  function scopeHtmlCss(css) {
    var cleaned = sanitizeCssText(css || '').replace(/@font-face\s*\{[^}]*\}/gi, '');
    return cleaned.replace(/([^{}]+)\{([^{}]*)\}/g, function (full, selGroup, body) {
      var trimmedSel = String(selGroup || '').trim();
      if (!trimmedSel || trimmedSel.charAt(0) === '@') {
        return '';
      }
      var scoped = trimmedSel.split(',').map(function (s) {
        var part = s.trim();
        if (!part) return '';
        if (/^(html|body|:root)$/i.test(part)) return '.html-sandbox-body';
        return '.html-sandbox-body ' + part;
      }).filter(Boolean).join(', ');
      return scoped ? (scoped + ' {' + body + '}') : '';
    });
  }

  function sanitizeHtmlNodeTree(parent, keepStyles) {
    if (!parent || !parent.childNodes) return;
    var nodes = Array.prototype.slice.call(parent.childNodes);
    for (var i = 0; i < nodes.length; i++) {
      var node = nodes[i];
      if (!node) continue;
      if (node.nodeType === 8) {
        if (node.parentNode) node.parentNode.removeChild(node);
        continue;
      }
      if (node.nodeType !== 1) continue;
      var tag = (node.localName || node.tagName || '').toLowerCase();
      if (DROP_HTML_SUBTREE_TAGS[tag]) {
        if (node.parentNode) node.parentNode.removeChild(node);
        continue;
      }
      if (tag === 'svg') {
        sanitizeSvgElementTree(node);
        continue;
      }
      sanitizeHtmlNodeTree(node, keepStyles);
      if (!ALLOWED_HTML_TAGS[tag]) {
        while (node.firstChild) {
          parent.insertBefore(node.firstChild, node);
        }
        if (node.parentNode) node.parentNode.removeChild(node);
        continue;
      }
      var attrs = node.attributes ? Array.prototype.slice.call(node.attributes) : [];
      for (var a = 0; a < attrs.length; a++) {
        var rawName = attrs[a].name;
        var attrName = rawName.toLowerCase();
        var attrVal = attrs[a].value || '';
        if (!ALLOWED_HTML_ATTRS[attrName]) {
          node.removeAttribute(rawName);
        } else if (attrName === 'id') {
          if (!/^[A-Za-z][A-Za-z0-9_:-]{0,63}$/.test(attrVal) || RESERVED_DOM_IDS[attrVal]) {
            node.removeAttribute(rawName);
          }
        } else if (attrName === 'href') {
          var safeHref = sanitizeUrlAttr(attrVal);
          if (!safeHref || (!/^(https?:|mailto:|#)/i.test(safeHref) && /^[a-z][a-z0-9+.-]*:/i.test(safeHref))) {
            node.removeAttribute(rawName);
          } else {
            node.setAttribute('href', safeHref);
          }
        } else if (attrName === 'src') {
          var safeSrc = sanitizeUrlAttr(attrVal);
          if (!safeSrc || /^https?:\/\//i.test(safeSrc) || /^\/\//.test(safeSrc)) {
            node.removeAttribute(rawName);
          } else if (/^data:image\/(png|jpe?g|gif|webp|bmp);/i.test(safeSrc)) {
            node.setAttribute('src', safeSrc);
          } else if (/^https:\/\/cloudread\.local\/pkg\//i.test(safeSrc)) {
            node.setAttribute('src', safeSrc);
          } else if (!/^[a-z][a-z0-9+.-]*:/i.test(safeSrc)) {
            var resolved = resolveRelativeUrl(safeSrc);
            if (resolved) {
              node.setAttribute('src', resolved);
            } else {
              node.removeAttribute(rawName);
            }
          } else {
            node.removeAttribute(rawName);
          }
        } else if (attrName === 'style') {
          if (!keepStyles) {
            node.removeAttribute(rawName);
          } else {
            var cleanedInline = sanitizeCssText(attrVal).trim();
            if (!cleanedInline) {
              node.removeAttribute(rawName);
            } else {
              node.setAttribute(rawName, cleanedInline);
            }
          }
        }
      }
    }
  }

  function sanitizeHtmlDocument(rawHtml, keepStyles) {
    var parser = new DOMParser();
    var doc = parser.parseFromString(rawHtml || '', 'text/html');
    var extractedStyles = '';
    var styles = doc.querySelectorAll('style');
    for (var s = 0; s < styles.length; s++) {
      if (keepStyles) {
        extractedStyles += scopeHtmlCss(styles[s].textContent || '') + '\n';
      }
      if (styles[s].parentNode) styles[s].parentNode.removeChild(styles[s]);
    }
    if (doc.body) {
      sanitizeHtmlNodeTree(doc.body, keepStyles);
    }
    return {
      bodyHtml: doc.body ? doc.body.innerHTML : '',
      styleCss: extractedStyles
    };
  }

  function renderHtmlView(container) {
    var sanitized = sanitizeHtmlDocument(htmlState.rawHtml, htmlState.mode === 'styled');
    var toolbar = '<div class="fmt-toolbar">' +
      '<span class="fmt-badge">' + escapeHtml(rL('离线安全模式 · 已禁用脚本')) + '</span>' +
      '<div class="fmt-spacer"></div>' +
      '<div class="fmt-seg">' +
      '<button type="button" class="fmt-chip' + (htmlState.mode === 'reader' ? ' active' : '') + '" data-html-mode="reader">' + escapeHtml(rL('阅读排版')) + '</button>' +
      '<button type="button" class="fmt-chip' + (htmlState.mode === 'styled' ? ' active' : '') + '" data-html-mode="styled">' + escapeHtml(rL('保留原样式')) + '</button>' +
      '</div>' +
      '</div>';

    var styleBlock = sanitized.styleCss ? ('<style class="cr-scoped-html-style">' + sanitized.styleCss + '</style>') : '';
    container.innerHTML = toolbar + styleBlock + '<div class="html-sandbox-body">' + (sanitized.bodyHtml || '<div class="loading-tip">' + escapeHtml(rL('（空网页）')) + '</div>') + '</div>';
    buildTocFromDom(container);
    computeDocStats(container);
    bindInteractions(container);
    notifyMetaReady();

    var modeBtns = container.querySelectorAll('[data-html-mode]');
    for (var i = 0; i < modeBtns.length; i++) {
      modeBtns[i].addEventListener('click', function () {
        htmlState.mode = this.getAttribute('data-html-mode') || 'reader';
        renderHtmlView(container);
      });
    }
  }

  function preprocessWikilinks(protectedText) {
    var wikiTokens = [];
    var text = protectedText.replace(/\[\[([^\]\n]+)\]\]/g, function (m, inner) {
      var trimmed = (inner || '').trim();
      if (!trimmed) return m;
      var alias = '';
      var targetPart = trimmed;
      var pipeIdx = trimmed.indexOf('|');
      if (pipeIdx >= 0) {
        targetPart = trimmed.slice(0, pipeIdx).trim();
        alias = trimmed.slice(pipeIdx + 1).trim();
      }
      var anchor = '';
      var hashIdx = targetPart.indexOf('#');
      if (hashIdx >= 0) {
        anchor = targetPart.slice(hashIdx + 1).trim();
        targetPart = targetPart.slice(0, hashIdx).trim();
      }
      if (!targetPart && !anchor) return m;
      var display = alias || (anchor ? (targetPart ? (targetPart + ' #' + anchor) : ('#' + anchor)) : targetPart);
      var idx = wikiTokens.length;
      wikiTokens.push({ target: targetPart, anchor: anchor, display: display });
      return '@@CRWIKI_' + idx + '@@';
    });
    return { text: text, tokens: wikiTokens };
  }

  function restoreWikilinksHtml(html, wikiTokens) {
    if (!wikiTokens || wikiTokens.length === 0) return html;
    return html.replace(/@@CRWIKI_(\d+)@@/g, function (_, n) {
      var info = wikiTokens[Number(n)];
      if (!info) return '';
      return '<a href="#wiki" class="cr-wikilink" data-wiki="' + escapeHtml(info.target) + '" data-anchor="' + escapeHtml(info.anchor) + '">' + escapeHtml(info.display) + '</a>';
    });
  }

  function clearAnnotationMarks() {
    var marks = document.querySelectorAll('#md-content mark.cr-hl');
    for (var i = 0; i < marks.length; i++) {
      var mark = marks[i];
      var parent = mark.parentNode;
      if (!parent) continue;
      parent.replaceChild(document.createTextNode(mark.textContent || ''), mark);
      parent.normalize();
    }
  }

  function wrapTextRangeAsAnnotation(textNodes, mapEntries, startOffset, endOffset, ann) {
    var validColors = { yellow: 1, green: 1, blue: 1, pink: 1 };
    var color = validColors[ann.color] ? ann.color : 'yellow';
    var targets = [];
    for (var i = 0; i < mapEntries.length; i++) {
      var entry = mapEntries[i];
      var overlapStart = Math.max(startOffset, entry.start);
      var overlapEnd = Math.min(endOffset, entry.end);
      if (overlapEnd > overlapStart) {
        targets.push({ node: textNodes[i], localStart: overlapStart - entry.start, localEnd: overlapEnd - entry.start });
      }
    }
    // Wrap from last node backwards to keep earlier nodes intact
    for (var j = targets.length - 1; j >= 0; j--) {
      var t = targets[j];
      var val = t.node.nodeValue || '';
      var before = val.slice(0, t.localStart);
      var mid = val.slice(t.localStart, t.localEnd);
      var after = val.slice(t.localEnd);
      if (!mid) continue;
      var frag = document.createDocumentFragment();
      if (before) frag.appendChild(document.createTextNode(before));
      var mark = document.createElement('mark');
      mark.className = 'cr-hl cr-hl-' + color;
      mark.setAttribute('data-ann-id', ann.id || '');
      if (ann.note && ann.note.length > 0) {
        mark.classList.add('has-note');
      }
      mark.textContent = mid;
      mark.addEventListener('click', function (ev) {
        ev.stopPropagation();
        var aid = this.getAttribute('data-ann-id') || '';
        if (aid && bridge() && typeof bridge().onAnnotationTap === 'function') {
          bridge().onAnnotationTap(aid);
        }
      });
      frag.appendChild(mark);
      if (after) frag.appendChild(document.createTextNode(after));
      if (t.node.parentNode) {
        t.node.parentNode.replaceChild(frag, t.node);
      }
    }
  }

  function applyAnnotations(list) {
    currentAnnotations = Array.isArray(list) ? list : [];
    clearAnnotationMarks();
    if (currentAnnotations.length === 0) return;
    if (currentFormat === 'svg' || currentFormat === 'csv' || currentFormat === 'code') return;

    var container = document.getElementById('md-content');
    if (!container) return;

    for (var a = 0; a < currentAnnotations.length; a++) {
      var ann = currentAnnotations[a];
      var quote = (ann.quote || '');
      if (!quote || quote.length < 1) continue;

      var walker = document.createTreeWalker(container, NodeFilter.SHOW_TEXT, {
        acceptNode: function (node) {
          var p = node.parentElement;
          if (!p) return NodeFilter.FILTER_REJECT;
          if (p.closest('.fmt-toolbar, .code-header, .cr-gutter, .katex-mathml, .mermaid-wrap, script, style, #cr-sel-bar')) {
            return NodeFilter.FILTER_REJECT;
          }
          return NodeFilter.FILTER_ACCEPT;
        }
      });
      var textNodes = [];
      var mapEntries = [];
      var fullText = '';
      var n;
      while ((n = walker.nextNode())) {
        var s = n.nodeValue || '';
        var start = fullText.length;
        fullText += s;
        textNodes.push(n);
        mapEntries.push({ start: start, end: fullText.length });
      }

      var matchIdx = -1;
      var anchorStr = (ann.prefix || '') + quote + (ann.suffix || '');
      if (anchorStr.length > quote.length) {
        var anchorPos = fullText.indexOf(anchorStr);
        if (anchorPos >= 0) {
          matchIdx = anchorPos + (ann.prefix || '').length;
        }
      }
      if (matchIdx < 0) {
        matchIdx = fullText.indexOf(quote);
      }
      if (matchIdx >= 0) {
        wrapTextRangeAsAnnotation(textNodes, mapEntries, matchIdx, matchIdx + quote.length, ann);
      }
    }
  }

  function ensureSelectionToolbar() {
    var bar = document.getElementById('cr-sel-bar');
    if (bar) return bar;
    bar = document.createElement('div');
    bar.id = 'cr-sel-bar';
    bar.className = 'cr-sel-bar';
    bar.style.display = 'none';
    var colors = ['yellow', 'green', 'blue', 'pink'];
    var html = '';
    for (var i = 0; i < colors.length; i++) {
      html += '<button type="button" class="cr-sel-dot dot-' + colors[i] + '" data-hl-color="' + colors[i] + '" aria-label="' + escapeHtml(rL('高亮')) + '"></button>';
    }
    html += '<button type="button" class="cr-sel-note-btn" data-hl-note="1">' + escapeHtml(rL('写批注')) + '</button>';
    bar.innerHTML = html;
    document.body.appendChild(bar);

    var dots = bar.querySelectorAll('[data-hl-color]');
    for (var d = 0; d < dots.length; d++) {
      dots[d].addEventListener('mousedown', function (ev) { ev.preventDefault(); });
      dots[d].addEventListener('click', function (ev) {
        ev.preventDefault();
        ev.stopPropagation();
        if (!pendingSelData) return;
        var chosen = this.getAttribute('data-hl-color') || 'yellow';
        var payload = {
          quote: pendingSelData.quote,
          prefix: pendingSelData.prefix,
          suffix: pendingSelData.suffix,
          color: chosen,
          needNote: false
        };
        hideSelectionToolbar();
        try {
          window.getSelection().removeAllRanges();
        } catch (e) {
          // ignore
        }
        if (bridge() && typeof bridge().onSelectionAnnotate === 'function') {
          bridge().onSelectionAnnotate(JSON.stringify(payload));
        }
      });
    }

    var noteBtn = bar.querySelector('[data-hl-note]');
    if (noteBtn) {
      noteBtn.addEventListener('mousedown', function (ev) { ev.preventDefault(); });
      noteBtn.addEventListener('click', function (ev) {
        ev.preventDefault();
        ev.stopPropagation();
        if (!pendingSelData) return;
        var payload = {
          quote: pendingSelData.quote,
          prefix: pendingSelData.prefix,
          suffix: pendingSelData.suffix,
          color: 'yellow',
          needNote: true
        };
        hideSelectionToolbar();
        try {
          window.getSelection().removeAllRanges();
        } catch (e) {
          // ignore
        }
        if (bridge() && typeof bridge().onSelectionAnnotate === 'function') {
          bridge().onSelectionAnnotate(JSON.stringify(payload));
        }
      });
    }
    return bar;
  }

  function hideSelectionToolbar() {
    var bar = document.getElementById('cr-sel-bar');
    if (bar) bar.style.display = 'none';
    pendingSelData = null;
  }

  function computeSelectionBarTop(rectTop, rectBottom, viewportH, barH) {
    var topPos;
    if (rectTop < 88) {
      // Near top edge, HarmonyOS flips its copy/select menu below rectBottom (~32-92px)
      topPos = rectBottom + 108;
    } else {
      // Normally system menu sits above selection and teardrop handles below (~36px)
      topPos = rectBottom + 44;
    }
    var maxTop = Math.max(12, viewportH - barH - 16);
    if (topPos > maxTop) {
      topPos = maxTop;
    }
    if (topPos < 12) {
      topPos = 12;
    }
    return Math.round(topPos);
  }

  function positionSelectionToolbar(rect) {
    var bar = ensureSelectionToolbar();
    bar.style.display = 'flex';
    var barW = bar.offsetWidth || 216;
    var barH = bar.offsetHeight || 40;
    var topPos = computeSelectionBarTop(rect.top, rect.bottom, window.innerHeight, barH);
    var leftPos = Math.max(12, Math.min(window.innerWidth - barW - 12, rect.left + (rect.width / 2) - (barW / 2)));
    bar.style.top = topPos + 'px';
    bar.style.left = Math.round(leftPos) + 'px';
  }

  function handleSelectionChange() {
    if (currentFormat !== 'md' && currentFormat !== 'txt' && currentFormat !== 'html') {
      hideSelectionToolbar();
      return;
    }
    var sel = window.getSelection ? window.getSelection() : null;
    if (!sel || sel.isCollapsed || sel.rangeCount === 0) {
      hideSelectionToolbar();
      return;
    }
    var text = sel.toString().trim();
    if (text.length < 2 || text.length > 800) {
      hideSelectionToolbar();
      return;
    }
    var container = document.getElementById('md-content');
    var range = sel.getRangeAt(0);
    if (!container || !container.contains(range.commonAncestorContainer)) {
      hideSelectionToolbar();
      return;
    }
    var plain = container.textContent || '';
    var pos = plain.indexOf(text);
    var prefix = pos > 0 ? plain.slice(Math.max(0, pos - 20), pos) : '';
    var suffix = pos >= 0 ? plain.slice(pos + text.length, pos + text.length + 20) : '';
    pendingSelData = { quote: text, prefix: prefix, suffix: suffix };

    positionSelectionToolbar(range.getBoundingClientRect());
  }

  document.addEventListener('selectionchange', function () {
    if (selTimer) clearTimeout(selTimer);
    selTimer = setTimeout(handleSelectionChange, 150);
  });

  window.addEventListener('scroll', function () {
    if (!pendingSelData) return;
    var bar = document.getElementById('cr-sel-bar');
    if (!bar || bar.style.display === 'none') return;
    var sel = window.getSelection ? window.getSelection() : null;
    if (!sel || sel.isCollapsed || sel.rangeCount === 0) {
      hideSelectionToolbar();
      return;
    }
    var rect = sel.getRangeAt(0).getBoundingClientRect();
    if (rect.bottom < 0 || rect.top > window.innerHeight) {
      bar.style.display = 'none';
      return;
    }
    positionSelectionToolbar(rect);
  }, { passive: true });

  window.crUpdateAnnotations = function (jsonStr) {
    try {
      var list = typeof jsonStr === 'string' ? JSON.parse(jsonStr) : jsonStr;
      applyAnnotations(list);
    } catch (e) {
      // ignore invalid annotations payload
    }
  };

  window.crScrollToAnnotation = function (annId) {
    var selector = '#md-content mark.cr-hl[data-ann-id="' + String(annId || '').replace(/"/g, '') + '"]';
    var el = document.querySelector(selector);
    if (!el) return;
    el.scrollIntoView({ behavior: 'smooth', block: 'center' });
    el.classList.remove('cr-hl-pulse');
    void el.offsetWidth;
    el.classList.add('cr-hl-pulse');
  };

  window.crCaptureBookmarkContext = function () {
    var maxScroll = Math.max(1, document.documentElement.scrollHeight - window.innerHeight);
    var ratio = Math.max(0, Math.min(1, window.scrollY / maxScroll));
    var headingId = getActiveHeadingId();
    var excerpt = '';
    var nodes = document.querySelectorAll('#md-content h1, #md-content h2, #md-content h3, #md-content p, #md-content li');
    for (var i = 0; i < nodes.length; i++) {
      var r = nodes[i].getBoundingClientRect();
      if (r.bottom > 18 && r.top < window.innerHeight) {
        var t = (nodes[i].textContent || '').replace(/\s+/g, ' ').trim();
        if (t.length >= 2) {
          excerpt = t.slice(0, 56);
          break;
        }
      }
    }
    if (!excerpt) {
      excerpt = currentFileName || rL('阅读位置');
    }
    return JSON.stringify({
      scrollRatio: ratio,
      headingId: headingId || '',
      excerpt: excerpt
    });
  };

  window.crGetHeadingRatio = function (headingId) {
    if (!headingId) return -1;
    var el = document.getElementById(headingId);
    if (!el) return -1;
    var maxScroll = Math.max(1, document.documentElement.scrollHeight - window.innerHeight);
    var absTop = el.getBoundingClientRect().top + window.scrollY;
    return Math.max(0, Math.min(1, absTop / maxScroll));
  };

  function applyPanguSpacing(container) {
    if (!panguSpacingEnabled || !container) return;
    var walker = document.createTreeWalker(container, NodeFilter.SHOW_TEXT, {
      acceptNode: function (node) {
        if (!node.nodeValue) return NodeFilter.FILTER_REJECT;
        var p = node.parentElement;
        if (!p) return NodeFilter.FILTER_REJECT;
        if (p.closest('pre, code, .katex, .mermaid-wrap, .fmt-toolbar, .code-header, .cr-gutter, script, style')) {
          return NodeFilter.FILTER_REJECT;
        }
        return NodeFilter.FILTER_ACCEPT;
      }
    });
    var n;
    while ((n = walker.nextNode())) {
      var v = n.nodeValue;
      var next = v
        .replace(/([\u4e00-\u9fff])([A-Za-z0-9])/g, '$1 $2')
        .replace(/([A-Za-z0-9])([\u4e00-\u9fff])/g, '$1 $2');
      if (next !== v) n.nodeValue = next;
    }
  }

  function applyZoomTransform() {
    var inner = document.getElementById('cr-zoom-inner');
    var pct = document.getElementById('cr-zoom-pct');
    if (inner) {
      inner.style.transform = 'translate(' + zoomState.tx.toFixed(1) + 'px,' + zoomState.ty.toFixed(1) + 'px) scale(' + zoomState.scale.toFixed(3) + ')';
    }
    if (pct) pct.textContent = Math.round(zoomState.scale * 100) + '%';
  }

  function closeFullscreenZoom() {
    var existing = document.getElementById('cr-zoom-modal');
    if (existing && existing.parentNode) existing.parentNode.removeChild(existing);
  }

  function openFullscreenZoom(cloneEl, titleText) {
    closeFullscreenZoom();
    var fitScale = 1;
    zoomState.scale = 1;
    zoomState.tx = 0;
    zoomState.ty = 0;

    var modal = document.createElement('div');
    modal.id = 'cr-zoom-modal';
    modal.className = 'cr-zoom-modal';
    modal.innerHTML = '<div class="cr-zoom-bar">' +
      '<span class="cr-zoom-title">' + escapeHtml(titleText || rL('全屏预览')) + '</span>' +
      '<button type="button" class="fmt-btn" id="cr-zm-out">−</button>' +
      '<span class="fmt-meta" id="cr-zoom-pct">100%</span>' +
      '<button type="button" class="fmt-btn" id="cr-zm-in">+</button>' +
      '<button type="button" class="fmt-btn" id="cr-zm-fit">' + escapeHtml(rL('复位')) + '</button>' +
      '<button type="button" class="fmt-btn primary" id="cr-zm-close">' + escapeHtml(rL('关闭')) + '</button>' +
      '</div>' +
      '<div class="cr-zoom-stage" id="cr-zoom-stage"><div class="cr-zoom-inner" id="cr-zoom-inner"></div></div>';
    document.body.appendChild(modal);

    var stage = document.getElementById('cr-zoom-stage');
    var inner = document.getElementById('cr-zoom-inner');
    if (inner && cloneEl) inner.appendChild(cloneEl);

    if (cloneEl && cloneEl.tagName && cloneEl.tagName.toUpperCase() === 'TABLE' && stage) {
      var tw = cloneEl.offsetWidth || 0;
      var th = cloneEl.offsetHeight || 0;
      var sw = (stage.clientWidth || window.innerWidth) - 24;
      var sh = (stage.clientHeight || (window.innerHeight - 60)) - 24;
      if (tw > 0 && th > 0 && sw > 0 && sh > 0 && (tw > sw || th > sh)) {
        fitScale = Math.max(0.35, Math.min(1, sw / tw, sh / th));
        zoomState.scale = fitScale;
        applyZoomTransform();
      }
    }

    document.getElementById('cr-zm-close').addEventListener('click', function () {
      closeFullscreenZoom();
    });
    document.getElementById('cr-zm-in').addEventListener('click', function () {
      zoomState.scale = Math.min(8, zoomState.scale * 1.25);
      applyZoomTransform();
    });
    document.getElementById('cr-zm-out').addEventListener('click', function () {
      zoomState.scale = Math.max(0.3, zoomState.scale / 1.25);
      applyZoomTransform();
    });
    document.getElementById('cr-zm-fit').addEventListener('click', function () {
      zoomState.scale = fitScale;
      zoomState.tx = 0;
      zoomState.ty = 0;
      applyZoomTransform();
    });

    bindPanZoomGestures(stage, zoomState, {
      minScale: 0.3,
      maxScale: 8,
      baseScale: fitScale,
      doubleTapThreshold: fitScale * 1.15,
      doubleTapScale: Math.min(8, fitScale * 2.2),
      resetPanOnZoomIn: true,
      onApply: applyZoomTransform
    });
  }

  function enhanceZoomableBlocks(container) {
    var mmdWraps = container.querySelectorAll('.mermaid-wrap');
    for (var i = 0; i < mmdWraps.length; i++) {
      if (mmdWraps[i].querySelector('.cr-expand-btn')) continue;
      var btn = document.createElement('button');
      btn.type = 'button';
      btn.className = 'cr-expand-btn';
      btn.textContent = rL('全屏缩放');
      btn.addEventListener('click', function (ev) {
        ev.stopPropagation();
        var wrap = this.closest('.mermaid-wrap');
        var svg = wrap ? wrap.querySelector('svg') : null;
        if (svg) {
          var prepared = prepareSvgCloneForZoom(svg, window.innerWidth || 360, Math.max(240, (window.innerHeight || 640) - 60));
          openFullscreenZoom(prepared, rL('Mermaid 图表'));
        }
      });
      mmdWraps[i].appendChild(btn);
    }

    var tblWraps = container.querySelectorAll('.table-wrap');
    for (var j = 0; j < tblWraps.length; j++) {
      if (tblWraps[j].querySelector('.cr-expand-btn')) continue;
      var tbtn = document.createElement('button');
      tbtn.type = 'button';
      tbtn.className = 'cr-expand-btn';
      tbtn.textContent = rL('全屏表格');
      tbtn.addEventListener('click', function (ev) {
        ev.stopPropagation();
        var wrap = this.closest('.table-wrap');
        var tbl = wrap ? wrap.querySelector('table') : null;
        if (tbl) openFullscreenZoom(tbl.cloneNode(true), rL('表格全屏预览'));
      });
      tblWraps[j].appendChild(tbtn);
    }
  }

  function updateTopProgressBar(ratio) {
    var bar = document.getElementById('cr-top-progress');
    if (!bar) {
      bar = document.createElement('div');
      bar.id = 'cr-top-progress';
      bar.className = 'cr-top-progress';
      document.body.appendChild(bar);
    }
    bar.style.width = Math.round(Math.max(0, Math.min(1, ratio)) * 1000) / 10 + '%';
  }

  function renderMarkdownBody(mdText, container) {
    var fm = extractFrontmatter(mdText);
    var codeCtx = protectCodeSegments(fm.body);
    var wikiCtx = preprocessWikilinks(codeCtx.text);
    var detailsCtx = preprocessDetails(wikiCtx.text, codeCtx);
    var fnCtx = preprocessFootnotes(detailsCtx.text, codeCtx);
    var restoredText = restoreCodeSegments(fnCtx.text, codeCtx);

    var mathResult = renderMathInMarkdown(restoredText);
    var md = createMarkdownEngine();
    var html = md.render(mathResult.text);

    html = html.replace(/@@CRMATH_(\d+)@@/g, function (_, n) {
      return mathResult.tokens[Number(n)] || '';
    });
    html = restoreDetailsHtml(html, detailsCtx.tokens);
    html = restoreFootnotesHtml(html, fnCtx, md, mathResult.tokens);
    html = restoreWikilinksHtml(html, wikiCtx.tokens);

    var fmHtml = renderFrontmatterCard(fm.entries);
    container.innerHTML = (fmHtml + html) || '<p class="loading-tip">' + escapeHtml(rL('（空文档）')) + '</p>';

    enhanceTaskLists(container);
    enhanceAlerts(container);
    applyPanguSpacing(container);
    buildTocFromDom(container);
    computeDocStats(container);
    bindInteractions(container);
    renderMermaidBlocks();
  }

  window.crPreviewMarkdown = function (b64Text) {
    try {
      var text = decodeBase64Utf8(b64Text);
      currentRawText = text;
      var savedRatio = lastStableRatio;
      var container = document.getElementById('md-content');
      if (!container) return;
      renderMarkdownBody(text, container);
      if (savedRatio > 0.01) {
        window.crScrollToRatio(savedRatio);
      }
    } catch (e) {
      // ignore live preview error
    }
  };

  window.crSetLang = function (lang, i18nJson) {
    try {
      i18nMap = (typeof i18nJson === 'string') ? JSON.parse(i18nJson) : (i18nJson || {});
    } catch (e) {
      i18nMap = {};
    }
    applyLangAttr(lang);
    closeFullscreenZoom();
    var oldBar = document.getElementById('cr-sel-bar');
    if (oldBar && oldBar.parentNode) oldBar.parentNode.removeChild(oldBar);
    var container = document.getElementById('md-content');
    if (!container) return;
    if (currentFormat === 'svg') renderSvgView(container);
    else if (currentFormat === 'code') renderCodeView(container);
    else if (currentFormat === 'txt') { renderTxtView(container); applyPanguSpacing(container); }
    else if (currentFormat === 'csv') renderCsvView(container);
    else if (currentFormat === 'html') renderHtmlView(container);
    else if (currentRawText) renderMarkdownBody(currentRawText, container);
    if (currentAnnotations && currentAnnotations.length > 0 && currentFormat !== 'svg' && currentFormat !== 'csv') {
      applyAnnotations(currentAnnotations);
    }
  };

  window.crRender = function (payloadBase64) {
    try {
      var raw = decodeBase64Utf8(payloadBase64);
      var payload = JSON.parse(raw);

      if (payload.i18n && typeof payload.i18n === 'object') {
        i18nMap = payload.i18n;
      }
      applyLangAttr(payload.lang || 'zh-Hans');
      closeFullscreenZoom();
      currentDocRelPath = payload.docRelPath || 'index.md';
      currentFileName = payload.fileName || currentDocRelPath || 'index.md';
      currentFormat = payload.format || 'md';
      currentRawText = payload.markdown || '';
      setBodyFormatMode(currentFormat);
      applyStyleInternal(payload);
      tocList = [];
      slugMap = {};
      mermaidCount = 0;
      clearSearchHighlights();

      var container = document.getElementById('md-content');

      if (currentFormat === 'svg') {
        svgState.scale = 1;
        svgState.tx = 0;
        svgState.ty = 0;
        svgState.viewMode = 'preview';
        renderSvgView(container);
      } else if (currentFormat === 'code') {
        codeState.lang = detectHighlightLangFromName(currentFileName);
        codeState.isJson = codeState.lang === 'json';
        codeState.jsonValid = false;
        codeState.parsedJson = null;
        if (codeState.isJson) {
          try {
            codeState.parsedJson = JSON.parse(currentRawText);
            codeState.jsonValid = true;
            codeState.viewMode = 'formatted';
          } catch (e) {
            codeState.viewMode = 'code';
          }
        } else {
          codeState.viewMode = 'code';
        }
        renderCodeView(container);
      } else if (currentFormat === 'txt') {
        txtState.mode = /\.log$/i.test(currentFileName) ? 'mono' : 'prose';
        renderTxtView(container);
        applyPanguSpacing(container);
      } else if (currentFormat === 'csv') {
        renderCsvView(container);
      } else if (currentFormat === 'html') {
        htmlState.mode = 'reader';
        htmlState.rawHtml = currentRawText;
        renderHtmlView(container);
      } else {
        renderMarkdownBody(currentRawText, container);
        notifyMetaReady();
      }

      if (payload.annotations && Array.isArray(payload.annotations)) {
        applyAnnotations(payload.annotations);
      } else {
        currentAnnotations = [];
      }

      if (payload.initialAnchor && String(payload.initialAnchor).trim().length > 0) {
        var anchorRaw = String(payload.initialAnchor).trim();
        setTimeout(function () {
          window.crScrollToHeading(anchorRaw);
        }, 140);
      } else if (payload.initialSearchKeyword && String(payload.initialSearchKeyword).trim().length > 0 && currentFormat !== 'svg' && currentFormat !== 'csv') {
        var kw = String(payload.initialSearchKeyword).trim();
        setTimeout(function () {
          window.crSearch(kw);
        }, 120);
      } else if (typeof payload.initialScrollRatio === 'number' && payload.initialScrollRatio > 0.01 && currentFormat !== 'svg') {
        setTimeout(function () {
          window.crScrollToRatio(payload.initialScrollRatio);
        }, 120);
      }
    } catch (err) {
      var el = document.getElementById('md-content');
      if (el) {
        el.innerHTML = '<pre>Render error: ' + escapeHtml(String(err)) + '</pre>';
      }
    }
  };

  window.addEventListener('scroll', function () {
    if (suppressScrollReport) return;
    var now = Date.now();
    if (now - lastScrollReport < 180) return;
    lastScrollReport = now;
    var maxScroll = Math.max(1, document.documentElement.scrollHeight - window.innerHeight);
    var ratio = Math.max(0, Math.min(1, window.scrollY / maxScroll));
    if (Math.abs((window.innerWidth || 0) - lastViewportWidth) <= 10) {
      lastStableRatio = ratio;
    }
    updateTopProgressBar(ratio);
    if (bridge() && typeof bridge().onScrollProgress === 'function') {
      bridge().onScrollProgress(ratio);
    }
  }, { passive: true });

  document.addEventListener('click', function (ev) {
    if (currentFormat === 'svg' || currentFormat === 'csv') return;
    var sel = window.getSelection ? window.getSelection() : null;
    if (sel && !sel.isCollapsed && sel.toString().trim().length > 0) return;
    var target = ev.target;
    if (!target || !target.closest) return;
    if (target.closest('a, button, input, summary, mark, img, pre, .code-wrap, .mermaid-wrap, .table-wrap, .fmt-toolbar, .svg-stage, #cr-zoom-modal, #cr-sel-bar')) {
      return;
    }
    if (bridge() && typeof bridge().onToggleImmersive === 'function') {
      bridge().onToggleImmersive();
    }
  });

  window.addEventListener('resize', function () {
    var curW = window.innerWidth || 0;
    if (Math.abs(curW - lastViewportWidth) > 20) {
      suppressScrollReport = true;
      if (resizeTimer) {
        clearTimeout(resizeTimer);
      }
      var targetRatio = lastStableRatio;
      resizeTimer = setTimeout(function () {
        lastViewportWidth = window.innerWidth || curW;
        if (window.requestAnimationFrame) {
          window.requestAnimationFrame(function () {
            window.crScrollToRatio(targetRatio);
          });
        } else {
          window.crScrollToRatio(targetRatio);
        }
      }, 90);
    }
  });
})();
