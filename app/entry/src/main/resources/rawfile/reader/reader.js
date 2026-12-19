(function () {
  'use strict';

  var currentTheme = 'light';
  var searchHits = [];
  var activeHitIndex = -1;
  var lastScrollReport = 0;
  var suppressScrollReport = false;
  var tocList = [];
  var slugMap = {};
  var currentStats = { charCount: 0, wordCount: 0, readMinutes: 1, headingCount: 0 };
  var mermaidCount = 0;
  var currentDocRelPath = 'index.md';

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
      if (lightLink && darkLink) {
        lightLink.disabled = currentTheme === 'dark';
        darkLink.disabled = currentTheme !== 'dark';
      }
    }
    if (style.fontSize) root.style.setProperty('--cr-font-size', style.fontSize + 'px');
    if (style.lineHeight) root.style.setProperty('--cr-line-height', String(style.lineHeight));
    if (style.marginX !== undefined) root.style.setProperty('--cr-margin-x', style.marginX + 'px');
    if (style.topPad !== undefined) root.style.setProperty('--cr-top-pad', style.topPad + 'px');
    if (style.bottomPad !== undefined) root.style.setProperty('--cr-bottom-pad', style.bottomPad + 'px');
  }

  function protectCodeSegments(src) {
    var codeTokens = [];
    var text = src.replace(/(^|\n)(`{3,}|~{3,})[^\n]*\n[\s\S]*?\n\2[ \t]*(?=\n|$)/g, function (m) {
      var idx = codeTokens.length;
      codeTokens.push(m);
      return '\u0000CRCODE_' + idx + '\u0000';
    });
    text = text.replace(/(`+)([\s\S]*?)\1/g, function (m) {
      var idx = codeTokens.length;
      codeTokens.push(m);
      return '\u0000CRCODE_' + idx + '\u0000';
    });
    return { text: text, codeTokens: codeTokens };
  }

  function restoreCodeSegments(text, codeTokens) {
    if (!codeTokens || codeTokens.length === 0) return text;
    return text.replace(/\u0000CRCODE_(\d+)\u0000/g, function (_, n) {
      return codeTokens[Number(n)] || '';
    });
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
    return '<section class="frontmatter-card" aria-label="文档元数据">' + rows + '</section>\n';
  }

  function preprocessDetails(protectedText, codeTokens) {
    var detailTokens = [];
    var text = protectedText.replace(/<details\b([^>]*)>(?:\s*<summary\b[^>]*>([\s\S]*?)<\/summary>)?/gi, function (_, attrs, summary) {
      var idx = detailTokens.length;
      var isOpen = /\bopen\b/i.test(attrs || '');
      var restoredSummary = summary ? restoreCodeSegments(summary, codeTokens) : '';
      var cleanSummary = restoredSummary ? restoredSummary.replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim() : '点击展开详情';
      detailTokens.push({ open: isOpen, summary: cleanSummary || '点击展开详情' });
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

  function preprocessFootnotes(protectedText, codeTokens) {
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
        defs[defId] = restoreCodeSegments(bodyParts.join(' ').trim(), codeTokens);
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
        ' <a class="cr-fn-back" href="#cr-fnref-' + num + '" aria-label="返回正文">↩</a></li>';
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

    text = restoreCodeSegments(text, codeCtx.codeTokens);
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

      var highlighted = '';
      if (window.hljs) {
        try {
          if (lang && window.hljs.getLanguage(lang)) {
            highlighted = window.hljs.highlight(code, { language: lang, ignoreIllegals: true }).value;
          } else {
            highlighted = window.hljs.highlightAuto(code).value;
          }
        } catch (e) {
          highlighted = escapeHtml(code);
        }
      } else {
        highlighted = escapeHtml(code);
      }

      var label = lang ? escapeHtml(lang) : 'TEXT';
      var b64Code = encodeBase64Utf8(code);
      return (
        '<div class="code-wrap">' +
        '<div class="code-header">' +
        '<span class="code-lang">' + label + '</span>' +
        '<button type="button" class="copy-btn" data-code="' + b64Code + '">复制</button>' +
        '</div>' +
        '<pre><code class="hljs">' + highlighted + '</code></pre>' +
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
      note: '说明 · NOTE',
      tip: '提示 · TIP',
      important: '重要 · IMPORTANT',
      warning: '警告 · WARNING',
      caution: '注意 · CAUTION'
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
      var slug = title.toLowerCase().replace(/[^\w\u4e00-\u9fa5\s-]/g, '').trim().replace(/\s+/g, '-');
      if (slug && !Object.prototype.hasOwnProperty.call(slugMap, slug)) {
        slugMap[slug] = hid;
      }
      tocList.push({
        id: hid,
        level: Number(h.tagName.slice(1)),
        text: title || ('章节 ' + (tocList.length + 1))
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

  function renderMermaidBlocks() {
    if (!window.mermaid) return;
    var nodes = document.querySelectorAll('#md-content .mermaid');
    if (!nodes || nodes.length === 0) return;

    window.mermaid.initialize({
      startOnLoad: false,
      securityLevel: 'strict',
      theme: currentTheme === 'dark' ? 'dark' : 'default'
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
        btn.textContent = '已复制';
        setTimeout(function () {
          btn.textContent = old;
        }, 1200);
      });
    }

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

    var links = container.querySelectorAll('a');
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
              var decoded = decodeURIComponent(anchorRaw).toLowerCase();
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
        if (/\.(md|markdown)(#.*)?$/i.test(href)) {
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
      parent.replaceChild(document.createTextNode(mark.textContent || ''), mark);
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
        if (p.closest('.code-header, .katex-mathml, .mermaid-wrap, script, style')) {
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
      if (style && style.theme && style.theme !== oldTheme) {
        renderMermaidBlocks();
      }
    } catch (e) {
      // ignore invalid style JSON
    }
  };

  window.crScrollToHeading = function (id) {
    var el = document.getElementById(id);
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
    var skipNodes = clone.querySelectorAll('.frontmatter-card, .code-header, pre, .katex-mathml, .mermaid-wrap, script, style, .cr-fn-back');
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
    var maxScroll = Math.max(0, document.documentElement.scrollHeight - window.innerHeight);
    if (maxScroll <= 0) return;
    suppressScrollReport = true;
    window.scrollTo({ top: Math.round(maxScroll * Math.max(0, Math.min(1, ratio))), behavior: 'auto' });
    setTimeout(function () {
      suppressScrollReport = false;
    }, 250);
  };

  window.crRender = function (payloadBase64) {
    try {
      var raw = decodeBase64Utf8(payloadBase64);
      var payload = JSON.parse(raw);

      currentDocRelPath = payload.docRelPath || 'index.md';
      applyStyleInternal(payload);
      tocList = [];
      slugMap = {};
      mermaidCount = 0;
      clearSearchHighlights();

      var mdText = payload.markdown || '';
      var fm = extractFrontmatter(mdText);
      var codeCtx = protectCodeSegments(fm.body);
      var detailsCtx = preprocessDetails(codeCtx.text, codeCtx.codeTokens);
      var fnCtx = preprocessFootnotes(detailsCtx.text, codeCtx.codeTokens);
      var restoredText = restoreCodeSegments(fnCtx.text, codeCtx.codeTokens);

      var mathResult = renderMathInMarkdown(restoredText);
      var md = createMarkdownEngine();
      var html = md.render(mathResult.text);

      html = html.replace(/@@CRMATH_(\d+)@@/g, function (_, n) {
        return mathResult.tokens[Number(n)] || '';
      });
      html = restoreDetailsHtml(html, detailsCtx.tokens);
      html = restoreFootnotesHtml(html, fnCtx, md, mathResult.tokens);

      var fmHtml = renderFrontmatterCard(fm.entries);
      var container = document.getElementById('md-content');
      container.innerHTML = (fmHtml + html) || '<p class="loading-tip">（空文档）</p>';

      enhanceTaskLists(container);
      enhanceAlerts(container);
      buildTocFromDom(container);
      computeDocStats(container);
      bindInteractions(container);
      renderMermaidBlocks();

      if (bridge() && typeof bridge().onTocReady === 'function') {
        bridge().onTocReady(JSON.stringify(tocList));
      }
      if (bridge() && typeof bridge().onDocStats === 'function') {
        bridge().onDocStats(JSON.stringify(currentStats));
      }

      if (payload.initialSearchKeyword && String(payload.initialSearchKeyword).trim().length > 0) {
        var kw = String(payload.initialSearchKeyword).trim();
        setTimeout(function () {
          window.crSearch(kw);
        }, 120);
      } else if (typeof payload.initialScrollRatio === 'number' && payload.initialScrollRatio > 0.01) {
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
    if (bridge() && typeof bridge().onScrollProgress === 'function') {
      bridge().onScrollProgress(ratio);
    }
  }, { passive: true });
})();
