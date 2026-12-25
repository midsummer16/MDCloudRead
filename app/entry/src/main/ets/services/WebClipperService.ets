import { rcp } from '@kit.RemoteCommunicationKit';
import { DocItem } from '../models/Models';
import { L, Lf } from './I18n';
import { StorageService } from './StorageService';

const MAX_HTML_BYTES: number = 3 * 1024 * 1024;

function decodeEntities(raw: string): string {
  return raw
    .replace(/&nbsp;/gi, ' ')
    .replace(/&lt;/gi, '<')
    .replace(/&gt;/gi, '>')
    .replace(/&quot;/gi, '"')
    .replace(/&#39;|&apos;/gi, '\'')
    .replace(/&#(\d+);/g, (_m: string, code: string) => {
      const n: number = parseInt(code, 10);
      return (!isNaN(n) && n > 0 && n < 65536) ? String.fromCharCode(n) : '';
    })
    .replace(/&amp;/gi, '&');
}

function resolveAbsUrl(rawUrl: string, baseUrl: string): string {
  const trimmed: string = rawUrl.trim();
  if (trimmed.length === 0 || /^https?:\/\//i.test(trimmed) || trimmed.startsWith('data:')) {
    return trimmed;
  }
  const originMatch: RegExpMatchArray | null = baseUrl.match(/^(https?:\/\/[^/]+)/i);
  if (!originMatch) {
    return trimmed;
  }
  const origin: string = originMatch[1];
  if (trimmed.startsWith('//')) {
    return origin.startsWith('https') ? `https:${trimmed}` : `http:${trimmed}`;
  }
  if (trimmed.startsWith('/')) {
    return `${origin}${trimmed}`;
  }
  const lastSlash: number = baseUrl.lastIndexOf('/');
  const dirBase: string = lastSlash > origin.length ? baseUrl.slice(0, lastSlash + 1) : `${origin}/`;
  return `${dirBase}${trimmed}`;
}

function htmlToMarkdown(html: string, sourceUrl: string): string {
  let content: string = html;
  const articleMatch: RegExpMatchArray | null = content.match(/<article\b[^>]*>([\s\S]*?)<\/article>/i);
  if (articleMatch && articleMatch[1].length > 200) {
    content = articleMatch[1];
  } else {
    const mainMatch: RegExpMatchArray | null = content.match(/<main\b[^>]*>([\s\S]*?)<\/main>/i);
    if (mainMatch && mainMatch[1].length > 200) {
      content = mainMatch[1];
    } else {
      const bodyMatch: RegExpMatchArray | null = content.match(/<body\b[^>]*>([\s\S]*?)<\/body>/i);
      if (bodyMatch) {
        content = bodyMatch[1];
      }
    }
  }

  content = content
    .replace(/<!--[\s\S]*?-->/g, '')
    .replace(/<(script|style|noscript|iframe|object|embed|svg|nav|footer|aside|form|button)\b[^>]*>[\s\S]*?<\/\1>/gi, '');

  // Preserve <pre><code> blocks first
  const codeBlocks: Array<string> = [];
  content = content.replace(/<pre\b[^>]*>(?:\s*<code\b[^>]*>)?([\s\S]*?)(?:<\/code>\s*)?<\/pre>/gi, (_m: string, inner: string) => {
    const idx: number = codeBlocks.length;
    const cleanCode: string = decodeEntities(inner.replace(/<[^>]+>/g, '')).replace(/^\n+|\n+$/g, '');
    codeBlocks.push(`\n\`\`\`\n${cleanCode}\n\`\`\`\n`);
    return `\n\n@@CLIPCODE_${idx}@@\n\n`;
  });

  content = content
    .replace(/<h([1-6])\b[^>]*>([\s\S]*?)<\/h\1>/gi, (_m: string, level: string, inner: string) => {
      const hashes: string = '#'.repeat(parseInt(level, 10));
      return `\n\n${hashes} ${inner.replace(/<[^>]+>/g, '').trim()}\n\n`;
    })
    .replace(/<img\b[^>]*src=["']([^"']+)["'][^>]*>/gi, (m: string, src: string) => {
      const altMatch: RegExpMatchArray | null = m.match(/alt=["']([^"']*)["']/i);
      const alt: string = altMatch ? altMatch[1].trim() : L('图片');
      return `\n\n![${alt}](${resolveAbsUrl(decodeEntities(src), sourceUrl)})\n\n`;
    })
    .replace(/<a\b[^>]*href=["']([^"']+)["'][^>]*>([\s\S]*?)<\/a>/gi, (_m: string, href: string, inner: string) => {
      const text: string = inner.replace(/<[^>]+>/g, '').trim();
      const abs: string = resolveAbsUrl(decodeEntities(href), sourceUrl);
      if (text.length === 0 || /^javascript:/i.test(abs)) {
        return text;
      }
      return `[${text}](${abs})`;
    })
    .replace(/<(strong|b)\b[^>]*>([\s\S]*?)<\/\1>/gi, '**$2**')
    .replace(/<(em|i)\b[^>]*>([\s\S]*?)<\/\1>/gi, '*$2*')
    .replace(/<code\b[^>]*>([\s\S]*?)<\/code>/gi, '`$1`')
    .replace(/<blockquote\b[^>]*>([\s\S]*?)<\/blockquote>/gi, (_m: string, inner: string) => {
      const clean: string = inner.replace(/<[^>]+>/g, ' ').replace(/\s+/g, ' ').trim();
      return clean.length > 0 ? `\n\n> ${clean}\n\n` : '';
    })
    .replace(/<li\b[^>]*>([\s\S]*?)<\/li>/gi, '\n- $1')
    .replace(/<hr\s*\/?>/gi, '\n\n---\n\n')
    .replace(/<br\s*\/?>/gi, '\n')
    .replace(/<\/(p|div|section|tr|ul|ol)>/gi, '\n\n')
    .replace(/<\/(td|th)>/gi, ' | ')
    .replace(/<[^>]+>/g, '');

  content = decodeEntities(content)
    .replace(/@@CLIPCODE_(\d+)@@/g, (_m: string, idxStr: string) => codeBlocks[parseInt(idxStr, 10)] ?? '')
    .replace(/[ \t]+\n/g, '\n')
    .replace(/\n{3,}/g, '\n\n')
    .trim();

  return content;
}

export class WebClipperService {
  static async clipUrlToLocalDoc(rawUrl: string): Promise<DocItem> {
    let url: string = rawUrl.trim();
    if (url.length === 0) {
      throw new Error(L('请输入网页 URL'));
    }
    if (/^[a-zA-Z][a-zA-Z0-9+.-]*:\/\//.test(url) && !/^https?:\/\//i.test(url)) {
      throw new Error(L('仅支持 http:// 或 https:// 网页链接'));
    }
    if (!/^https?:\/\//i.test(url)) {
      url = `https://${url}`;
    }

    const session: rcp.Session = rcp.createSession({
      requestConfiguration: {
        transfer: {
          autoRedirect: true,
          maxAutoRedirects: 5,
          timeout: {
            connectMs: 15000,
            transferMs: 30000,
            inactivityMs: 15000
          }
        }
      }
    });

    let htmlText: string = '';
    try {
      const headers: rcp.RequestHeaders = {
        'user-agent': 'Mozilla/5.0 (HarmonyOS; CloudRead) AppleWebKit/537.36',
        'accept': 'text/html,application/xhtml+xml,text/plain;q=0.9,*/*;q=0.8'
      };
      const req: rcp.Request = new rcp.Request(url, 'GET', headers);
      const res: rcp.Response = await session.fetch(req);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw new Error(Lf('抓取网页失败 (HTTP {0})', [String(res.statusCode)]));
      }
      if (res.body && res.body.byteLength > MAX_HTML_BYTES) {
        throw new Error(L('网页体积超过 3 MB，暂不支持剪藏'));
      }
      htmlText = res.toString() ?? '';
    } finally {
      session.close();
    }

    if (htmlText.trim().length === 0) {
      throw new Error(L('网页返回内容为空'));
    }

    const titleMatch: RegExpMatchArray | null = htmlText.match(/<title[^>]*>([\s\S]*?)<\/title>/i);
    const title: string = titleMatch
      ? decodeEntities(titleMatch[1].replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim()).slice(0, 70)
      : L('网页剪藏');
    const bodyMd: string = htmlToMarkdown(htmlText, url);

    const now: Date = new Date();
    const y: number = now.getFullYear();
    const m: string = String(now.getMonth() + 1).padStart(2, '0');
    const d: string = String(now.getDate()).padStart(2, '0');
    const finalMd: string =
      `---\ntitle: "${title.replace(/"/g, '\\"')}"\nsource: "${url}"\nclipped_at: ${y}-${m}-${d}\n---\n\n` +
      `# ${title}\n\n> ${L('原文来源：')}${url}\n\n${bodyMd || L('（未能提取到正文文本）')}\n`;

    return StorageService.getInstance().createLocalDoc(title, finalMd);
  }
}
