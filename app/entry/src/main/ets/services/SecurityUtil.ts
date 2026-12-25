let idSeq: number = 0;

function mul32(a: number, b: number): number {
  const lo: number = (a & 0xffff) * b;
  const hi: number = ((a >>> 16) * b) & 0xffff;
  return (lo + (hi << 16)) >>> 0;
}

function encodeUtf8Bytes(input: string): Array<number> {
  const bytes: Array<number> = [];
  for (let i = 0; i < input.length; i++) {
    let code: number = input.charCodeAt(i);
    if (code >= 0xd800 && code <= 0xdbff && i + 1 < input.length) {
      const next: number = input.charCodeAt(i + 1);
      if (next >= 0xdc00 && next <= 0xdfff) {
        code = 0x10000 + ((code - 0xd800) << 10) + (next - 0xdc00);
        i += 1;
      }
    }
    if (code < 0x80) {
      bytes.push(code);
    } else if (code < 0x800) {
      bytes.push(0xc0 | (code >> 6));
      bytes.push(0x80 | (code & 0x3f));
    } else if (code < 0x10000) {
      bytes.push(0xe0 | (code >> 12));
      bytes.push(0x80 | ((code >> 6) & 0x3f));
      bytes.push(0x80 | (code & 0x3f));
    } else {
      bytes.push(0xf0 | (code >> 18));
      bytes.push(0x80 | ((code >> 12) & 0x3f));
      bytes.push(0x80 | ((code >> 6) & 0x3f));
      bytes.push(0x80 | (code & 0x3f));
    }
  }
  return bytes;
}

export function computeStablePathHash(input: string): string {
  const bytes: Array<number> = encodeUtf8Bytes(input);
  let h1: number = 0x811c9dc5;
  let h2: number = 0x9e3779b9;
  for (let i = 0; i < bytes.length; i++) {
    const b: number = bytes[i];
    h1 = mul32((h1 ^ b) >>> 0, 0x01000193);
    h2 = mul32(((h2 ^ b) + ((h2 << 5) | (h2 >>> 27))) >>> 0, 0x85ebca6b);
  }
  return `${(h1 >>> 0).toString(16).padStart(8, '0')}${(h2 >>> 0).toString(16).padStart(8, '0')}`;
}

export function buildRemoteDocId(prefix: 'gh' | 'dav', sourceId: string, relPath: string): string {
  const slug: string = relPath.replace(/[^a-zA-Z0-9_]/g, '_').slice(0, 48);
  return `${prefix}_${sourceId}_${slug}_${computeStablePathHash(relPath)}`;
}

export function nextUniqueId(prefix: string): string {
  idSeq += 1;
  return `${prefix}_${Date.now()}_${idSeq}`;
}

export function isSafeEntityId(id: string): boolean {
  return /^[A-Za-z0-9_-]{1,80}$/.test(id);
}

export function sanitizeEntityId(rawId: string | undefined, fallbackPrefix: string): string {
  if (rawId && isSafeEntityId(rawId)) {
    return rawId;
  }
  return nextUniqueId(fallbackPrefix);
}

export function normalizeSafeRelPath(rawPath: string): string {
  const trimmed: string = rawPath.trim();
  if (trimmed.length === 0 || trimmed.startsWith('/') || trimmed.indexOf('\\') >= 0 || trimmed.indexOf('\0') >= 0) {
    return '';
  }
  const parts: Array<string> = trimmed.split('/');
  const out: Array<string> = [];
  for (let i = 0; i < parts.length; i++) {
    const seg: string = parts[i];
    if (seg.length === 0 || seg === '.' || seg === '..') {
      return '';
    }
    out.push(seg);
  }
  return out.join('/');
}

export function extractOriginWithScheme(url: string): string {
  const m: RegExpMatchArray | null = url.trim().match(/^(https?):\/\/([^/?#]+)/i);
  if (!m) {
    return '';
  }
  const scheme: string = m[1].toLowerCase();
  let hostPort: string = m[2].toLowerCase();
  if (scheme === 'http' && hostPort.endsWith(':80')) {
    hostPort = hostPort.slice(0, -3);
  } else if (scheme === 'https' && hostPort.endsWith(':443')) {
    hostPort = hostPort.slice(0, -4);
  }
  return `${scheme}://${hostPort}`;
}

export function isSameOrigin(urlA: string, urlB: string): boolean {
  const originA: string = extractOriginWithScheme(urlA);
  const originB: string = extractOriginWithScheme(urlB);
  return originA.length > 0 && originA === originB;
}

export function isHttpsDowngrade(fromUrl: string, toUrl: string): boolean {
  return fromUrl.trim().toLowerCase().startsWith('https://') &&
    toUrl.trim().toLowerCase().startsWith('http://');
}

function resolveDotSegments(rawPath: string): string {
  const parts: Array<string> = rawPath.split('/');
  const stack: Array<string> = [];
  for (let i = 0; i < parts.length; i++) {
    const seg: string = parts[i];
    if (seg.length === 0 || seg === '.') {
      continue;
    }
    if (seg === '..') {
      if (stack.length > 0) {
        stack.pop();
      }
    } else {
      stack.push(seg);
    }
  }
  return `/${stack.join('/')}`;
}

export function resolveRedirectUrl(currentUrl: string, location: string): string {
  const loc: string = location.trim();
  if (loc.length === 0) {
    return '';
  }
  if (/^https?:\/\//i.test(loc)) {
    return loc;
  }
  if (/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(loc)) {
    return '';
  }
  const curTrim: string = currentUrl.trim();
  const origin: string = extractOriginWithScheme(curTrim);
  if (origin.length === 0) {
    return '';
  }
  if (loc.startsWith('//')) {
    const schemePrefix: string = curTrim.toLowerCase().startsWith('https://') ? 'https:' : 'http:';
    return `${schemePrefix}${loc}`;
  }
  if (loc.startsWith('/')) {
    return `${origin}${loc}`;
  }
  const baseNoHash: string = curTrim.split('#')[0].split('?')[0];
  const m: RegExpMatchArray | null = baseNoHash.match(/^https?:\/\/[^/]+(\/.*)?$/i);
  const curPath: string = (m && m[1]) ? m[1] : '/';
  const lastSlash: number = curPath.lastIndexOf('/');
  const baseDir: string = lastSlash >= 0 ? curPath.slice(0, lastSlash + 1) : '/';
  const locHashIdx: number = loc.indexOf('#');
  const locNoHash: string = locHashIdx >= 0 ? loc.slice(0, locHashIdx) : loc;
  const locQIdx: number = locNoHash.indexOf('?');
  const locPath: string = locQIdx >= 0 ? locNoHash.slice(0, locQIdx) : locNoHash;
  const locQuery: string = locQIdx >= 0 ? locNoHash.slice(locQIdx) : '';
  return `${origin}${resolveDotSegments(`${baseDir}${locPath}`)}${locQuery}`;
}

export function resolveSameOriginWebDavHref(href: string, serverUrl: string): string {
  const trimmed: string = href.trim();
  if (trimmed.length === 0 || trimmed.startsWith('//')) {
    return '';
  }
  const serverOrigin: string = extractOriginWithScheme(serverUrl);
  if (serverOrigin.length === 0) {
    return '';
  }
  if (/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(trimmed)) {
    if (/^https?:\/\//i.test(trimmed) && isSameOrigin(trimmed, serverOrigin)) {
      return trimmed;
    }
    return '';
  }
  let clean: string = trimmed;
  const qIdx: number = clean.indexOf('?');
  if (qIdx >= 0) {
    clean = clean.slice(0, qIdx);
  }
  if (!clean.startsWith('/')) {
    clean = `/${clean}`;
  }
  clean = clean.replace(/\/{2,}/g, '/');
  return `${serverOrigin}${clean}`;
}

export function redactUrlSecrets(text: string): string {
  if (text.length === 0) {
    return '';
  }
  return text
    .replace(/([?&](?:access_token|private_token|token|password|pwd)=)[^&\s"'<>]+/gi, '$1***')
    .replace(/(Authorization\s*:\s*)(?:(?:Bearer|Basic|Token)\s+)?[^\s,;]+/gi, '$1***')
    .replace(/\b(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]+/gi, '$1 ***');
}
