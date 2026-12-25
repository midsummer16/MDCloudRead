import { uniformTypeDescriptor } from '@kit.ArkData';
import { DocFileFormat, DocItem, RepoIndexMode } from '../models/Models';

const MD_EXTS: Array<string> = ['.md', '.markdown'];
const SVG_EXTS: Array<string> = ['.svg'];
const PDF_EXTS: Array<string> = ['.pdf'];
const CSV_EXTS: Array<string> = ['.csv', '.tsv'];
const HTML_EXTS: Array<string> = ['.html', '.htm'];
const TXT_EXTS: Array<string> = ['.txt', '.log', '.text'];
const CODE_EXTS: Array<string> = [
  '.json', '.xml', '.yaml', '.yml', '.toml', '.ini', '.conf', '.cfg', '.env', '.properties',
  '.ts', '.tsx', '.js', '.jsx', '.mjs', '.cjs', '.ets', '.py', '.java', '.kt',
  '.c', '.h', '.cpp', '.hpp', '.cc', '.cs', '.go', '.rs', '.swift', '.rb', '.php',
  '.sh', '.bash', '.zsh', '.sql', '.css', '.scss', '.less', '.diff', '.patch',
  '.lua', '.r', '.graphql'
];

export const ALL_SUPPORTED_SUFFIX_FILTER: string =
  '全部支持文档 (.md,.svg,.pdf,.txt,.csv,.html,.json...)|' +
  '.md,.markdown,.svg,.pdf,.txt,.log,.text,.csv,.tsv,.html,.htm,' +
  '.json,.xml,.yaml,.yml,.toml,.ini,.conf,.cfg,.env,.properties,' +
  '.ts,.tsx,.js,.jsx,.mjs,.cjs,.ets,.py,.java,.kt,.c,.h,.cpp,.hpp,.cc,.cs,.go,.rs,.swift,.rb,.php,.sh,.bash,.zsh,.sql,.css,.scss,.less,.diff,.patch,.lua,.r,.graphql';

export function getFileExtension(fileName: string): string {
  const lower: string = fileName.toLowerCase();
  const dotIdx: number = lower.lastIndexOf('.');
  if (dotIdx < 0 || dotIdx === lower.length - 1) {
    return '';
  }
  return lower.slice(dotIdx);
}

function hasExtension(ext: string, list: Array<string>): boolean {
  for (let i = 0; i < list.length; i++) {
    if (ext === list[i]) {
      return true;
    }
  }
  return false;
}

export function detectFileFormat(fileName: string): DocFileFormat | undefined {
  const ext: string = getFileExtension(fileName);
  if (ext.length === 0) {
    return undefined;
  }
  if (hasExtension(ext, MD_EXTS)) return 'md';
  if (hasExtension(ext, SVG_EXTS)) return 'svg';
  if (hasExtension(ext, PDF_EXTS)) return 'pdf';
  if (hasExtension(ext, CSV_EXTS)) return 'csv';
  if (hasExtension(ext, HTML_EXTS)) return 'html';
  if (hasExtension(ext, TXT_EXTS)) return 'txt';
  if (hasExtension(ext, CODE_EXTS)) return 'code';
  return undefined;
}

export function resolveDocFormat(doc: DocItem): DocFileFormat {
  if (doc.fileFormat !== undefined) {
    return doc.fileFormat;
  }
  return detectFileFormat(doc.fileName) ?? 'md';
}

export function isIndexableForRepoMode(fileName: string, mode: RepoIndexMode): boolean {
  const fmt: DocFileFormat | undefined = detectFileFormat(fileName);
  if (fmt === undefined) {
    return false;
  }
  if (mode === 'all') {
    return true;
  }
  return fmt !== 'code';
}

export function isEditableFormat(fmt: DocFileFormat): boolean {
  return fmt !== 'pdf';
}

export function isTtsSupportedFormat(fmt: DocFileFormat): boolean {
  return fmt === 'md' || fmt === 'txt' || fmt === 'html';
}

export function getFormatBadgeLabel(fmt: DocFileFormat, fileName?: string): string {
  const ext: string = fileName ? getFileExtension(fileName) : '';
  if (fmt === 'md') return 'MD';
  if (fmt === 'svg') return 'SVG';
  if (fmt === 'pdf') return 'PDF';
  if (fmt === 'csv') return ext === '.tsv' ? 'TSV' : 'CSV';
  if (fmt === 'html') return 'HTML';
  if (fmt === 'txt') return ext === '.log' ? 'LOG' : 'TXT';
  if (ext.length > 1) {
    return ext.slice(1).toUpperCase().slice(0, 6);
  }
  return 'CODE';
}

export function getFormatSymbol(fmt: DocFileFormat): Resource {
  if (fmt === 'svg') return $r('sys.symbol.picture');
  if (fmt === 'pdf') return $r('sys.symbol.book_open_fill');
  if (fmt === 'csv') return $r('sys.symbol.square_grid_2x2');
  if (fmt === 'html') return $r('sys.symbol.doc_plaintext_and_compass');
  if (fmt === 'code') return $r('sys.symbol.code');
  if (fmt === 'txt') return $r('sys.symbol.doc_text');
  return $r('sys.symbol.doc_plaintext');
}

export function getHighlightLanguage(fileName: string): string {
  const ext: string = getFileExtension(fileName);
  switch (ext) {
    case '.ts':
    case '.tsx':
    case '.ets':
      return 'typescript';
    case '.js':
    case '.jsx':
    case '.mjs':
    case '.cjs':
      return 'javascript';
    case '.json':
      return 'json';
    case '.xml':
    case '.svg':
    case '.html':
    case '.htm':
      return 'xml';
    case '.yaml':
    case '.yml':
      return 'yaml';
    case '.toml':
    case '.ini':
    case '.conf':
    case '.cfg':
    case '.env':
    case '.properties':
      return 'ini';
    case '.py':
      return 'python';
    case '.java':
      return 'java';
    case '.kt':
      return 'kotlin';
    case '.c':
      return 'c';
    case '.h':
    case '.hpp':
    case '.cc':
    case '.cpp':
      return 'cpp';
    case '.cs':
      return 'csharp';
    case '.go':
      return 'go';
    case '.rs':
      return 'rust';
    case '.swift':
      return 'swift';
    case '.rb':
      return 'ruby';
    case '.php':
      return 'php';
    case '.sh':
    case '.bash':
    case '.zsh':
      return 'bash';
    case '.sql':
      return 'sql';
    case '.css':
      return 'css';
    case '.scss':
      return 'scss';
    case '.less':
      return 'less';
    case '.diff':
    case '.patch':
      return 'diff';
    case '.lua':
      return 'lua';
    case '.r':
      return 'r';
    case '.graphql':
      return 'graphql';
    case '.md':
    case '.markdown':
      return 'markdown';
    default:
      return 'plaintext';
  }
}

function stripLastExtension(fileName: string): string {
  const dotIdx: number = fileName.lastIndexOf('.');
  if (dotIdx > 0) {
    return fileName.slice(0, dotIdx);
  }
  return fileName;
}

export function extractDocTitle(fmt: DocFileFormat, fileName: string, content?: string): string {
  if (fmt === 'code') {
    return fileName;
  }
  if (fmt === 'md') {
    if (content) {
      const lines: Array<string> = content.split('\n');
      const maxScan: number = Math.min(lines.length, 40);
      for (let i = 0; i < maxScan; i++) {
        const line: string = lines[i].trim();
        if (line.startsWith('# ')) {
          const title: string = line.slice(2).trim();
          if (title.length > 0) {
            return title;
          }
        }
      }
    }
    return fileName.replace(/\.(md|markdown)$/i, '');
  }
  if ((fmt === 'html' || fmt === 'svg') && content) {
    const match: RegExpMatchArray | null = content.match(/<title[^>]*>([\s\S]*?)<\/title>/i);
    if (match && match[1]) {
      const cleaned: string = match[1].replace(/<[^>]+>/g, '').replace(/\s+/g, ' ').trim();
      if (cleaned.length > 0) {
        return cleaned.length > 80 ? cleaned.slice(0, 80) : cleaned;
      }
    }
  }
  return stripLastExtension(fileName);
}

export function inferExtensionFromMime(mimeType: string): string {
  const lower: string = mimeType.toLowerCase().split(';')[0].trim();
  if (lower === 'application/pdf' || lower === 'com.adobe.pdf') return '.pdf';
  if (lower === 'image/svg+xml' || lower === 'general.svg') return '.svg';
  if (lower === 'text/html' || lower === 'general.html') return '.html';
  if (lower === 'text/csv' || lower === 'general.comma-separated-values-text') return '.csv';
  if (lower === 'text/tab-separated-values' || lower === 'general.tab-separated-values-text') return '.tsv';
  if (lower === 'application/json') return '.json';
  if (lower === 'text/xml' || lower === 'application/xml' || lower === 'general.xml') return '.xml';
  if (lower === 'text/plain' || lower === 'general.plain-text' || lower === 'general.text') return '.txt';
  return '.md';
}

export function getShareUtd(fmt: DocFileFormat, fileName: string): string {
  const ext: string = getFileExtension(fileName);
  if (fmt === 'md') return uniformTypeDescriptor.UniformDataType.MARKDOWN;
  if (fmt === 'pdf') return uniformTypeDescriptor.UniformDataType.PDF;
  if (fmt === 'html') return uniformTypeDescriptor.UniformDataType.HTML;
  if (fmt === 'csv') {
    return ext === '.tsv'
      ? uniformTypeDescriptor.UniformDataType.TAB_SEPARATED_VALUES_TEXT
      : uniformTypeDescriptor.UniformDataType.COMMA_SEPARATED_VALUES_TEXT;
  }
  if (fmt === 'txt') return uniformTypeDescriptor.UniformDataType.PLAIN_TEXT;
  if (ext.length > 1) {
    try {
      const queried: string = uniformTypeDescriptor.getUniformDataTypeByFilenameExtension(ext);
      if (queried && queried.length > 0) {
        return queried;
      }
    } catch {
      // fallback below
    }
  }
  if (fmt === 'svg') {
    return uniformTypeDescriptor.UniformDataType.XML;
  }
  return uniformTypeDescriptor.UniformDataType.PLAIN_TEXT;
}

export function getMimeByFormat(fmt: DocFileFormat, fileName: string): string {
  const ext: string = getFileExtension(fileName);
  if (fmt === 'pdf') return 'application/pdf';
  if (fmt === 'svg') return 'image/svg+xml';
  if (fmt === 'html') return 'text/html';
  if (fmt === 'csv') return ext === '.tsv' ? 'text/tab-separated-values' : 'text/csv';
  if (fmt === 'md') return 'text/markdown';
  if (ext === '.json') return 'application/json';
  if (ext === '.xml') return 'text/xml';
  return 'text/plain';
}

export function extractMarkdownTags(content: string): Array<string> {
  const result: Array<string> = [];
  const seen: Set<string> = new Set<string>();
  const addTag = (raw: string): void => {
    const cleaned: string = raw.trim().replace(/^#/, '').replace(/^["']|["']$/g, '').trim();
    if (cleaned.length === 0 || cleaned.length > 24) {
      return;
    }
    if (/^[0-9a-fA-F]{3,8}$/.test(cleaned) || /^\d+$/.test(cleaned)) {
      return;
    }
    const lower: string = cleaned.toLowerCase();
    if (!seen.has(lower) && result.length < 12) {
      seen.add(lower);
      result.push(cleaned);
    }
  };

  let body: string = content;
  const fmMatch: RegExpMatchArray | null = content.match(/^(?:\uFEFF)?---\r?\n([\s\S]*?)\r?\n---(?:\r?\n|$)/);
  if (fmMatch) {
    const fmLines: Array<string> = fmMatch[1].split(/\r?\n/);
    let inTagsList: boolean = false;
    for (let i = 0; i < fmLines.length; i++) {
      const line: string = fmLines[i];
      const kv: RegExpMatchArray | null = line.match(/^([A-Za-z0-9_-]+)\s*:\s*(.*)$/);
      if (kv) {
        const key: string = kv[1].toLowerCase();
        const val: string = kv[2].trim();
        if (key === 'tags' || key === 'tag') {
          inTagsList = val.length === 0;
          if (val.startsWith('[') && val.endsWith(']')) {
            const parts: Array<string> = val.slice(1, -1).split(',');
            for (let p = 0; p < parts.length; p++) {
              addTag(parts[p]);
            }
          } else if (val.length > 0) {
            const parts: Array<string> = val.split(/[,\s]+/);
            for (let p = 0; p < parts.length; p++) {
              addTag(parts[p]);
            }
          }
        } else {
          inTagsList = false;
        }
      } else if (inTagsList) {
        const itemMatch: RegExpMatchArray | null = line.match(/^\s*-\s+(.+)$/);
        if (itemMatch) {
          addTag(itemMatch[1]);
        }
      }
    }
    body = content.slice(fmMatch[0].length);
  }

  // Strip code blocks, inline code, link targets, HTML hrefs, and URLs before scanning inline #tags
  const cleanedBody: string = body
    .replace(/```[\s\S]*?```/g, ' ')
    .replace(/`[^`\n]+`/g, ' ')
    .replace(/\]\([^)]*\)/g, ' ')
    .replace(/href\s*=\s*["'][^"']*["']/gi, ' ')
    .replace(/https?:\/\/\S+/gi, ' ');
  const tagRe: RegExp = /(?:^|[\s(（])#([A-Za-z0-9_\-\u4e00-\u9fa5]{1,24})(?=$|[\s,.;:!?，。；：！？)）])/gm;
  let m: RegExpExecArray | null = tagRe.exec(cleanedBody);
  while (m !== null && result.length < 12) {
    addTag(m[1]);
    m = tagRe.exec(cleanedBody);
  }
  return result;
}
