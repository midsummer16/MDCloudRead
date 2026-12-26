import { util } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { rcp } from '@kit.RemoteCommunicationKit';
import { DocFileFormat, DocItem, RepoIndexMode, SyncResult, WebDavConfig } from '../models/Models';
import { detectFileFormat, extractDocTitle, extractMarkdownTags, getMimeByFormat, isIndexableForRepoMode } from './FileFormatUtil';
import { GitHubSyncService } from './GitHubSyncService';
import { L, Lf } from './I18n';
import { isAllowedAssetFileName } from './ImportService';
import {
  buildRemoteDocId,
  isHttpsDowngrade,
  isSafeEntityId,
  isSameOrigin,
  normalizeSafeRelPath,
  redactUrlSecrets,
  resolveRedirectUrl,
  resolveSameOriginWebDavHref
} from './SecurityUtil';
import { StorageService } from './StorageService';
import { TokenVaultService } from './TokenVaultService';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadWebDav';
const MAX_DEPTH: number = 5;
const MAX_FILES: number = 400;
const MAX_FILE_BYTES: number = 30 * 1024 * 1024;

interface DavEntry {
  href: string;
  decodedPath: string;
  name: string;
  isCollection: boolean;
  etag: string;
  size: number;
}

interface DavHttpResponse {
  statusCode: number;
  etag: string;
  bodyText: string;
  bodyBytes?: ArrayBuffer;
}

function encodeBasicAuth(username: string, password: string): string {
  const encoder: util.TextEncoder = new util.TextEncoder();
  const helper: util.Base64Helper = new util.Base64Helper();
  const bytes: Uint8Array = encoder.encodeInto(`${username}:${password}`);
  return `Basic ${helper.encodeToStringSync(bytes)}`;
}

function extractXmlTag(block: string, localTag: string): string {
  const re: RegExp = new RegExp(`<(?:\\w+:)?${localTag}\\b[^>]*>([\\s\\S]*?)<\\/(?:\\w+:)?${localTag}>`, 'i');
  const m: RegExpMatchArray | null = block.match(re);
  return m ? m[1].trim() : '';
}

function decodeXmlEntities(raw: string): string {
  return raw
    .replace(/&lt;/g, '<')
    .replace(/&gt;/g, '>')
    .replace(/&quot;/g, '"')
    .replace(/&apos;/g, '\'')
    .replace(/&amp;/g, '&');
}

function normalizePath(p: string): string {
  let clean: string = p.trim();
  const originMatch: RegExpMatchArray | null = clean.match(/^https?:\/\/[^/]+(\/.*)?$/i);
  if (originMatch) {
    clean = originMatch[1] ?? '/';
  }
  const qIdx: number = clean.indexOf('?');
  if (qIdx >= 0) {
    clean = clean.slice(0, qIdx);
  }
  if (!clean.startsWith('/')) {
    clean = `/${clean}`;
  }
  clean = clean.replace(/\/{2,}/g, '/');
  return clean;
}

function safeDecodePath(p: string): string {
  try {
    return decodeURIComponent(p);
  } catch {
    return p;
  }
}

function stripTrailingSlash(p: string): string {
  if (p.length > 1 && p.endsWith('/')) {
    return p.slice(0, -1);
  }
  return p;
}

function joinServerAndPath(serverUrl: string, remotePath: string): string {
  const trimmedServer: string = serverUrl.trim().replace(/\/+$/, '');
  const cleanRemote: string = remotePath.trim().replace(/^\/+/, '').replace(/\/+$/, '');
  if (cleanRemote.length === 0) {
    return `${trimmedServer}/`;
  }
  const encodedSegments: Array<string> = cleanRemote.split('/').filter((s: string) => s.length > 0).map((s: string) => encodeURIComponent(s));
  return `${trimmedServer}/${encodedSegments.join('/')}`;
}

function extractOrigin(url: string): string {
  const m: RegExpMatchArray | null = url.match(/^(https?:\/\/[^/]+)/i);
  return m ? m[1] : url;
}

function parsePropfindXml(xmlText: string, requestUrl: string): Array<DavEntry> {
  const entries: Array<DavEntry> = [];
  const reqNorm: string = stripTrailingSlash(safeDecodePath(normalizePath(requestUrl)));
  const respRe: RegExp = /<(?:\w+:)?response\b[^>]*>([\s\S]*?)<\/(?:\w+:)?response>/gi;
  let match: RegExpExecArray | null = respRe.exec(xmlText);
  while (match !== null) {
    const block: string = match[1];
    const hrefRaw: string = decodeXmlEntities(extractXmlTag(block, 'href'));
    if (hrefRaw.length > 0) {
      const decodedHref: string = stripTrailingSlash(safeDecodePath(normalizePath(hrefRaw)));
      if (decodedHref !== reqNorm) {
        const resTypeBlock: string = extractXmlTag(block, 'resourcetype');
        const isCollection: boolean = /<(?:\w+:)?collection\b/i.test(resTypeBlock) || hrefRaw.endsWith('/');
        const etagRaw: string = decodeXmlEntities(extractXmlTag(block, 'getetag')).replace(/^W\//i, '').replace(/^"|"$/g, '');
        const lenStr: string = extractXmlTag(block, 'getcontentlength');
        const sizeVal: number = lenStr.length > 0 ? Math.max(0, parseInt(lenStr, 10) || 0) : 0;
        const slashIdx: number = decodedHref.lastIndexOf('/');
        const name: string = slashIdx >= 0 ? decodedHref.slice(slashIdx + 1) : decodedHref;
        if (name.length > 0 && !name.startsWith('._') && name !== '.git') {
          entries.push({
            href: hrefRaw,
            decodedPath: decodedHref,
            name: name,
            isCollection: isCollection,
            etag: etagRaw,
            size: sizeVal
          });
        }
      }
    }
    match = respRe.exec(xmlText);
  }
  return entries;
}

interface DavCollectState {
  files: Array<DavEntry>;
  truncated: boolean;
}

async function rcpFetch(
  url: string,
  method: string,
  headers: rcp.RequestHeaders,
  content?: string | ArrayBuffer,
  redirectsLeft: number = 5
): Promise<DavHttpResponse> {
  const session: rcp.Session = rcp.createSession({
    requestConfiguration: {
      transfer: {
        autoRedirect: false,
        timeout: {
          connectMs: 15000,
          transferMs: 45000,
          inactivityMs: 20000
        }
      }
    }
  });
  let statusCode: number = 0;
  let location: string = '';
  let etagVal: string = '';
  let textBody: string = '';
  let bodyBytes: ArrayBuffer | undefined = undefined;
  try {
    const req: rcp.Request = new rcp.Request(url, method, headers, content);
    const resp: rcp.Response = await session.fetch(req);
    statusCode = resp.statusCode;
    const rawLocation: string | undefined = resp.headers.location;
    if (typeof rawLocation === 'string') {
      location = rawLocation.trim();
    }
    const rawEtag: string | undefined = resp.headers.etag;
    if (typeof rawEtag === 'string') {
      etagVal = rawEtag.replace(/^W\//i, '').replace(/^"|"$/g, '');
    }
    textBody = resp.body ? (resp.toString() ?? '') : '';
    bodyBytes = resp.body;
  } finally {
    session.close();
  }

  if (statusCode >= 300 && statusCode < 400 && location.length > 0) {
    if (redirectsLeft <= 0) {
      throw new Error(L('重定向次数过多'));
    }
    const resolvedUrl: string = resolveRedirectUrl(url, location);
    if (resolvedUrl.length === 0) {
      throw new Error(L('重定向地址无效'));
    }
    if (isHttpsDowngrade(url, resolvedUrl)) {
      hilog.warn(DOMAIN, TAG, 'Blocked HTTPS downgrade redirect: %{public}s', redactUrlSecrets(resolvedUrl));
      throw new Error(L('拒绝不安全的 HTTPS 到 HTTP 重定向'));
    }
    const nextHeaders: rcp.RequestHeaders = {};
    const sameOrigin: boolean = isSameOrigin(url, resolvedUrl);
    const headerKeys: Array<string> = Object.keys(headers);
    for (let i = 0; i < headerKeys.length; i++) {
      const k: string = headerKeys[i];
      const lowerK: string = k.toLowerCase();
      if (!sameOrigin && (lowerK === 'authorization' || lowerK === 'cookie')) {
        continue;
      }
      nextHeaders[k] = headers[k];
    }
    return await rcpFetch(resolvedUrl, method, nextHeaders, content, redirectsLeft - 1);
  }

  return {
    statusCode: statusCode,
    etag: etagVal,
    bodyText: textBody,
    bodyBytes: bodyBytes
  };
}

function writeBufferSync(filePath: string, data: ArrayBuffer): void {
  const file: fileIo.File = fileIo.openSync(
    filePath,
    fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
  );
  try {
    fileIo.writeSync(file.fd, data);
  } finally {
    fileIo.closeSync(file);
  }
}

function ensureParentDir(storage: StorageService, filePath: string): void {
  const idx: number = filePath.lastIndexOf('/');
  if (idx > 0) {
    storage.ensureDir(filePath.slice(0, idx));
  }
}

function saveWebDavConflictCopy(storage: StorageService, doc: DocItem, bytes: ArrayBuffer): void {
  const ts: number = Date.now();
  const dotIdx: number = doc.fileName.lastIndexOf('.');
  const stem: string = dotIdx > 0 ? doc.fileName.slice(0, dotIdx) : doc.fileName;
  const ext: string = dotIdx > 0 ? doc.fileName.slice(dotIdx) : '';
  const conflictName: string = `${stem}.conflict_${ts}${ext}`;
  const conflictDir: string = `${storage.getLocalDocsDir()}/conflict_${ts}`;
  const conflictPath: string = `${conflictDir}/${conflictName}`;
  storage.ensureDir(conflictDir);
  writeBufferSync(conflictPath, bytes);
  const fmt: DocFileFormat = detectFileFormat(doc.fileName) ?? 'txt';
  let content: string | undefined = undefined;
  if ((fmt === 'md' || fmt === 'html' || fmt === 'svg') && bytes.byteLength <= 512 * 1024) {
    try {
      content = fileIo.readTextSync(conflictPath);
    } catch {
      content = undefined;
    }
  }
  storage.addLocalDocs([{
    id: `conflict_${ts}`,
    title: `${doc.title} (${L('冲突副本')})`,
    fileName: conflictName,
    relativePath: conflictName,
    sourceType: 'local',
    repoId: '',
    filePath: conflictPath,
    baseDir: conflictDir,
    fileSize: bytes.byteLength,
    updatedAt: ts,
    lastReadAt: 0,
    scrollProgress: 0,
    isFavorite: false,
    fileFormat: fmt,
    tags: (fmt === 'md' && content) ? extractMarkdownTags(content) : [],
    folderId: doc.folderId ?? ''
  }]);
}

export class WebDavSyncService {
  private static syncingIds: Set<string> = new Set<string>();

  static async testConnection(cfg: WebDavConfig, password: string): Promise<SyncResult> {
    if (!cfg.serverUrl.trim()) {
      return { success: false, updated: false, docCount: 0, message: L('请输入 WebDAV 服务器地址') };
    }
    const targetUrl: string = joinServerAndPath(cfg.serverUrl, cfg.remotePath);
    const headers: rcp.RequestHeaders = {
      'Depth': '0',
      'Content-Type': 'application/xml; charset=utf-8'
    };
    if (cfg.username.trim().length > 0 || password.length > 0) {
      headers['authorization'] = encodeBasicAuth(cfg.username.trim(), password);
    }
    const body: string = '<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:getetag/></d:prop></d:propfind>';
    try {
      const res: DavHttpResponse = await rcpFetch(targetUrl, 'PROPFIND', headers, body);
      if (res.statusCode === 207 || (res.statusCode >= 200 && res.statusCode < 300)) {
        return { success: true, updated: false, docCount: 0, message: Lf('连接成功 (HTTP {0})', [String(res.statusCode)]) };
      }
      if (res.statusCode === 401 || res.statusCode === 403) {
        return { success: false, updated: false, docCount: 0, message: Lf('认证失败 (HTTP {0})，请检查用户名与应用密码', [String(res.statusCode)]) };
      }
      return { success: false, updated: false, docCount: 0, message: Lf('连接返回异常状态 HTTP {0}', [String(res.statusCode)]) };
    } catch (err) {
      const msg: string = GitHubSyncService.formatSyncError(err as Object);
      return { success: false, updated: false, docCount: 0, message: Lf('连接失败: {0}', [msg]) };
    }
  }

  private static async collectRemoteFiles(
    origin: string,
    dirUrl: string,
    rootDecoded: string,
    depth: number,
    headers: rcp.RequestHeaders,
    state: DavCollectState
  ): Promise<void> {
    if (depth > MAX_DEPTH || state.files.length >= MAX_FILES) {
      state.truncated = true;
      return;
    }
    const propUrl: string = dirUrl.endsWith('/') ? dirUrl : `${dirUrl}/`;
    const body: string = '<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:getetag/><d:getcontentlength/></d:prop></d:propfind>';
    const propHeaders: rcp.RequestHeaders = {
      'Depth': '1',
      'Content-Type': 'application/xml; charset=utf-8'
    };
    if (headers['authorization'] !== undefined) {
      propHeaders['authorization'] = headers['authorization'];
    }
    const res: DavHttpResponse = await rcpFetch(propUrl, 'PROPFIND', propHeaders, body);
    const hasMultistatus: boolean = /<(?:\w+:)?multistatus\b/i.test(res.bodyText);
    const hasResponse: boolean = /<(?:\w+:)?response\b/i.test(res.bodyText);
    if (res.statusCode !== 207 || !hasMultistatus || !hasResponse) {
      throw new Error(Lf('PROPFIND 响应异常 (HTTP {0})', [String(res.statusCode)]));
    }
    const entries: Array<DavEntry> = parsePropfindXml(res.bodyText, propUrl);
    for (let i = 0; i < entries.length; i++) {
      if (state.files.length >= MAX_FILES) {
        state.truncated = true;
        break;
      }
      const entry: DavEntry = entries[i];
      if (!entry.decodedPath.startsWith(rootDecoded)) {
        continue;
      }
      const safeUrl: string = resolveSameOriginWebDavHref(entry.href, origin);
      if (safeUrl.length === 0) {
        continue;
      }
      if (entry.isCollection) {
        await WebDavSyncService.collectRemoteFiles(origin, safeUrl, rootDecoded, depth + 1, headers, state);
      } else {
        state.files.push(entry);
      }
    }
  }

  static async pushSingleDoc(doc: DocItem): Promise<SyncResult> {
    if (doc.sourceType !== 'webdav' || !doc.webdavId || !doc.remoteHref) {
      return { success: false, updated: false, docCount: 0, message: L('非 WebDAV 文档') };
    }
    const storage: StorageService = StorageService.getInstance();
    const cfg: WebDavConfig | undefined = storage.getWebDavById(doc.webdavId);
    if (!cfg) {
      return { success: false, updated: false, docCount: 0, message: L('未找到对应的 WebDAV 配置') };
    }
    const password: string = await TokenVaultService.getWebDavPassword(cfg.id);
    const origin: string = extractOrigin(cfg.serverUrl.trim());
    const targetUrl: string = resolveSameOriginWebDavHref(doc.remoteHref, origin);
    if (targetUrl.length === 0) {
      return { success: false, updated: false, docCount: 0, message: L('远端文档路径无效或跨源，已拒绝访问') };
    }
    const authHeaders: rcp.RequestHeaders = {};
    if (cfg.username.trim().length > 0 || password.length > 0) {
      authHeaders['authorization'] = encodeBasicAuth(cfg.username.trim(), password);
    }

    try {
      // Conflict check via HEAD before overwriting remote
      if (doc.remoteEtag && doc.remoteEtag.length > 0) {
        const headRes: DavHttpResponse = await rcpFetch(targetUrl, 'HEAD', authHeaders);
        if (headRes.statusCode !== 405 && headRes.statusCode !== 501) {
          if (headRes.statusCode === 401 || headRes.statusCode === 403 || headRes.statusCode >= 500) {
            return {
              success: false,
              updated: false,
              docCount: 0,
              message: Lf('推送前校验失败 (HTTP {0})', [String(headRes.statusCode)])
            };
          }
          if (headRes.statusCode >= 200 && headRes.statusCode < 300 && headRes.etag.length > 0 && headRes.etag !== doc.remoteEtag) {
            const getRes: DavHttpResponse = await rcpFetch(targetUrl, 'GET', authHeaders);
            if (getRes.bodyBytes && getRes.bodyBytes.byteLength > 0) {
              saveWebDavConflictCopy(storage, doc, getRes.bodyBytes);
            }
            return {
              success: false,
              updated: false,
              docCount: 1,
              message: L('远端文件已被其他设备更新，已保留远端副本冲突备份，请手动合并')
            };
          }
        }
      }

      const content: string = fileIo.readTextSync(doc.filePath);
      const putHeaders: rcp.RequestHeaders = {
        'Content-Type': `${getMimeByFormat(detectFileFormat(doc.fileName) ?? 'txt', doc.fileName)}; charset=utf-8`
      };
      if (authHeaders['authorization'] !== undefined) {
        putHeaders['authorization'] = authHeaders['authorization'];
      }
      if (doc.remoteEtag && doc.remoteEtag.length > 0) {
        putHeaders['If-Match'] = `"${doc.remoteEtag}"`;
      }
      const putRes: DavHttpResponse = await rcpFetch(targetUrl, 'PUT', putHeaders, content);
      if (putRes.statusCode === 412) {
        const getRes: DavHttpResponse = await rcpFetch(targetUrl, 'GET', authHeaders);
        if (getRes.bodyBytes && getRes.bodyBytes.byteLength > 0) {
          saveWebDavConflictCopy(storage, doc, getRes.bodyBytes);
        }
        return {
          success: false,
          updated: false,
          docCount: 1,
          message: L('远端文件已被其他设备更新，已保留远端副本冲突备份，请手动合并')
        };
      }
      if (putRes.statusCode >= 200 && putRes.statusCode < 300) {
        storage.updateDocSyncMeta(doc.id, putRes.etag || doc.remoteEtag || '', false);
        return { success: true, updated: true, docCount: 1, message: L('已保存并同步回 WebDAV') };
      }
      return { success: false, updated: false, docCount: 0, message: Lf('推送失败 (HTTP {0})', [String(putRes.statusCode)]) };
    } catch (err) {
      const msg: string = GitHubSyncService.formatSyncError(err as Object);
      return { success: false, updated: false, docCount: 0, message: Lf('推送失败: {0}', [msg]) };
    }
  }

  static async syncWebDav(cfg: WebDavConfig, force: boolean): Promise<SyncResult> {
    if (WebDavSyncService.syncingIds.has(cfg.id)) {
      return { success: false, updated: false, docCount: cfg.docCount, message: L('该 WebDAV 正在同步中') };
    }
    WebDavSyncService.syncingIds.add(cfg.id);
    const storage: StorageService = StorageService.getInstance();
    const settings = storage.getSettings();
    try {
      if (!force && (cfg.wifiOnly || settings.globalWifiOnly) && !GitHubSyncService.isWifiConnected()) {
        return { success: false, updated: false, docCount: cfg.docCount, message: L('已跳过：当前非 Wi-Fi 网络') };
      }
      const password: string = await TokenVaultService.getWebDavPassword(cfg.id);
      const authHeaders: rcp.RequestHeaders = {};
      if (cfg.username.trim().length > 0 || password.length > 0) {
        authHeaders['authorization'] = encodeBasicAuth(cfg.username.trim(), password);
      }

      // 1. Push any locally modified docs first
      const existingDocs: Array<DocItem> = storage.getWebDavDocs(cfg.id);
      const existingMap: Map<string, DocItem> = new Map<string, DocItem>();
      let pushedCount: number = 0;
      for (let i = 0; i < existingDocs.length; i++) {
        const d: DocItem = existingDocs[i];
        existingMap.set(d.relativePath, d);
        if (d.localModified) {
          const pushRes: SyncResult = await WebDavSyncService.pushSingleDoc(d);
          if (pushRes.success) {
            pushedCount += 1;
            const refreshed: DocItem | undefined = storage.getDocById(d.id);
            if (refreshed) {
              existingMap.set(refreshed.relativePath, refreshed);
            }
          }
        }
      }

      // 2. Recursively list remote entries via PROPFIND
      if (!isSafeEntityId(cfg.id)) {
        throw new Error(L('WebDAV 配置 ID 不合法'));
      }
      const rootUrl: string = joinServerAndPath(cfg.serverUrl, cfg.remotePath);
      const origin: string = extractOrigin(cfg.serverUrl.trim());
      const rootDecoded: string = stripTrailingSlash(safeDecodePath(normalizePath(rootUrl)));
      const collectState: DavCollectState = { files: [], truncated: false };
      await WebDavSyncService.collectRemoteFiles(origin, rootUrl, rootDecoded, 0, authHeaders, collectState);
      const remoteFiles: Array<DavEntry> = collectState.files;

      const indexMode: RepoIndexMode = cfg.indexMode ?? 'docs';
      const davRootDir: string = `${storage.getWebDavDir()}/${cfg.id}`;
      storage.ensureDir(davRootDir);
      const nextDocs: Array<DocItem> = [];
      const seenRelPaths: Set<string> = new Set<string>();
      let downloadedCount: number = 0;
      let failedCount: number = 0;

      for (let i = 0; i < remoteFiles.length; i++) {
        const entry: DavEntry = remoteFiles[i];
        const isIndexable: boolean = isIndexableForRepoMode(entry.name, indexMode);
        const isAsset: boolean = isAllowedAssetFileName(entry.name);
        if (!isIndexable && !isAsset) {
          continue;
        }
        if (entry.size > MAX_FILE_BYTES) {
          continue;
        }
        const rawRel: string = entry.decodedPath.slice(rootDecoded.length).replace(/^\/+/, '');
        const relPath: string = normalizeSafeRelPath(rawRel);
        if (relPath.length === 0) {
          continue;
        }
        const fileUrl: string = resolveSameOriginWebDavHref(entry.href, origin);
        if (fileUrl.length === 0) {
          continue;
        }
        const localPath: string = `${davRootDir}/${relPath}`;
        const prevDoc: DocItem | undefined = existingMap.get(relPath);
        seenRelPaths.add(relPath);

        let needsDownload: boolean = true;
        if (!force && prevDoc && fileIo.accessSync(localPath)) {
          if (entry.etag.length > 0 && prevDoc.remoteEtag === entry.etag) {
            needsDownload = false;
          }
        }
        if (prevDoc && prevDoc.localModified) {
          // Preserve unpushed local edit; do not overwrite with remote
          nextDocs.push(prevDoc);
          continue;
        }

        if (needsDownload) {
          let dlOk: boolean = false;
          try {
            const getRes: DavHttpResponse = await rcpFetch(fileUrl, 'GET', authHeaders);
            if (getRes.statusCode >= 200 && getRes.statusCode < 300 && getRes.bodyBytes &&
              getRes.bodyBytes.byteLength <= MAX_FILE_BYTES) {
              ensureParentDir(storage, localPath);
              writeBufferSync(localPath, getRes.bodyBytes);
              downloadedCount += 1;
              dlOk = true;
            }
          } catch {
            dlOk = false;
          }
          if (!dlOk) {
            failedCount += 1;
            if (prevDoc && isIndexable && fileIo.accessSync(prevDoc.filePath)) {
              nextDocs.push(prevDoc);
            }
            continue;
          }
        }

        if (isIndexable && fileIo.accessSync(localPath)) {
          const fmt: DocFileFormat = detectFileFormat(entry.name) ?? 'txt';
          const st: fileIo.Stat = fileIo.statSync(localPath);
          let content: string | undefined = undefined;
          if ((fmt === 'md' || fmt === 'html' || fmt === 'svg') && st.size <= 512 * 1024) {
            try {
              content = fileIo.readTextSync(localPath);
            } catch {
              content = undefined;
            }
          }
          const title: string = extractDocTitle(fmt, entry.name, content);
          const docId: string = buildRemoteDocId('dav', cfg.id, relPath);
          nextDocs.push({
            id: docId,
            title: title,
            fileName: entry.name,
            relativePath: relPath,
            sourceType: 'webdav',
            repoId: '',
            webdavId: cfg.id,
            remoteHref: normalizePath(entry.href),
            remoteEtag: entry.etag,
            localModified: false,
            filePath: localPath,
            baseDir: davRootDir,
            fileSize: st.size,
            updatedAt: prevDoc && !needsDownload ? prevDoc.updatedAt : Date.now(),
            lastReadAt: prevDoc ? prevDoc.lastReadAt : 0,
            scrollProgress: prevDoc ? prevDoc.scrollProgress : 0,
            isFavorite: prevDoc ? prevDoc.isFavorite : false,
            fileFormat: fmt,
            tags: (fmt === 'md' && content) ? extractMarkdownTags(content) : (prevDoc ? prevDoc.tags : []),
            folderId: prevDoc ? (prevDoc.folderId ?? '') : ''
          });
        }
      }

      if (remoteFiles.length > 0 && nextDocs.length === 0 && failedCount > 0) {
        throw new Error(L('WebDAV 文件下载全部失败，已保留原有缓存'));
      }
      if (collectState.truncated) {
        for (let i = 0; i < existingDocs.length; i++) {
          const d: DocItem = existingDocs[i];
          if (!seenRelPaths.has(d.relativePath) && fileIo.accessSync(d.filePath)) {
            nextDocs.push(d);
          }
        }
      }

      storage.replaceWebDavDocs(cfg.id, nextDocs);
      cfg.lastSyncAt = Date.now();
      cfg.docCount = nextDocs.length;
      cfg.hasUnreadUpdate = downloadedCount > 0;
      cfg.lastError = '';
      storage.saveWebDavConfig(cfg);

      hilog.info(DOMAIN, TAG, 'Synced WebDAV %{public}s: total=%{public}d dl=%{public}d push=%{public}d fail=%{public}d',
        cfg.name, nextDocs.length, downloadedCount, pushedCount, failedCount);
      const extraHint: string = (collectState.truncated ? L('（已达 400 份上限，未覆盖文档已保留）') : '') +
        (failedCount > 0 ? Lf('（{0} 份下载失败已保留旧版）', [String(failedCount)]) : '');
      return {
        success: true,
        updated: downloadedCount > 0 || pushedCount > 0,
        docCount: nextDocs.length,
        message: `${Lf('WebDAV 同步完成：{0} 份（拉取 {1}，推送 {2}）', [String(nextDocs.length), String(downloadedCount), String(pushedCount)])}${extraHint}`
      };
    } catch (err) {
      const msg: string = GitHubSyncService.formatSyncError(err as Object);
      cfg.lastError = msg;
      storage.saveWebDavConfig(cfg);
      hilog.error(DOMAIN, TAG, 'syncWebDav error: %{public}s', msg);
      return { success: false, updated: false, docCount: cfg.docCount, message: msg };
    } finally {
      WebDavSyncService.syncingIds.delete(cfg.id);
    }
  }

  static async syncAllManual(): Promise<string> {
    const list: Array<WebDavConfig> = StorageService.getInstance().getWebDavConfigs();
    if (list.length === 0) {
      return '';
    }
    let updated: number = 0;
    let failed: number = 0;
    for (let i = 0; i < list.length; i++) {
      const res: SyncResult = await WebDavSyncService.syncWebDav(list[i], true);
      if (!res.success) {
        failed += 1;
      } else if (res.updated) {
        updated += 1;
      }
    }
    return Lf('WebDAV：{0} 个有更新', [String(updated)]) + (failed > 0 ? Lf('，{0} 个失败', [String(failed)]) : '');
  }

  static async autoSyncDueWebDavs(): Promise<void> {
    const list: Array<WebDavConfig> = StorageService.getInstance().getWebDavConfigs();
    const now: number = Date.now();
    for (let i = 0; i < list.length; i++) {
      const cfg: WebDavConfig = list[i];
      if (!cfg.autoSync) {
        continue;
      }
      const intervalMs: number = Math.max(15, cfg.syncIntervalMinutes) * 60 * 1000;
      if (now - cfg.lastSyncAt >= intervalMs) {
        await WebDavSyncService.syncWebDav(cfg, false);
      }
    }
  }
}
