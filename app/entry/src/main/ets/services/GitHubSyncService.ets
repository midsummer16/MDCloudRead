import { zlib } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { connection, http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DocItem, GitProviderType, ParsedGitHubRepo, ReaderSettings, RepoConfig, SyncResult } from '../models/Models';
import { isIndexableForRepoMode } from './FileFormatUtil';
import { L, Lf } from './I18n';
import {
  GITHUB_ZIP_QUOTA,
  scanAndPrunePackageDir,
  validateExtractedDirQuotaAsync,
  validateZipBeforeExtractAsync
} from './ImportService';
import {
  isHttpsDowngrade,
  isSafeEntityId,
  isSameOrigin,
  normalizeSafeRelPath,
  redactUrlSecrets,
  resolveRedirectUrl
} from './SecurityUtil';
import { StorageService } from './StorageService';
import { TokenVaultService } from './TokenVaultService';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadGitHub';
const MAX_ZIP_BYTES: number = 50 * 1024 * 1024;
const MAX_GITEE_DOCS: number = 150;
const MAX_GITEE_FILE_BYTES: number = 8 * 1024 * 1024;

interface GitCommitPayload {
  sha?: string;
  id?: string;
}

interface RepoMetaPayload {
  default_branch?: string;
}

interface GiteeTreeEntry {
  path?: string;
  type?: string;
  size?: number;
}

interface GiteeTreePayload {
  tree?: Array<GiteeTreeEntry>;
  truncated?: boolean;
}

interface HttpFetchResult {
  statusCode: number;
  headers: Record<string, string>;
  textData: string;
  binaryData?: ArrayBuffer;
}

export class GitHubSyncService {
  private static syncingIds: Set<string> = new Set<string>();

  static getProviderLabel(provider?: GitProviderType): string {
    if (provider === 'gitee') return 'Gitee';
    if (provider === 'gitlab') return 'GitLab';
    if (provider === 'gitea') return 'Gitea';
    return 'GitHub';
  }

  static parseRepoInput(raw: string, preferredProvider?: GitProviderType): ParsedGitHubRepo | null {
    let text: string = raw.trim();
    text = text.replace(/\.git$/i, '').replace(/\/+$/, '');
    let detectedProvider: GitProviderType = preferredProvider ?? 'github';
    let detectedBaseUrl: string = '';

    const fullUrlMatch: RegExpMatchArray | null = text.match(/^(https?:\/\/[^/]+)\/(.+)$/i);
    if (fullUrlMatch) {
      const origin: string = fullUrlMatch[1];
      const hostLower: string = GitHubSyncService.extractHost(origin);
      text = fullUrlMatch[2];
      if (hostLower.includes('github.com')) {
        detectedProvider = 'github';
      } else if (hostLower.includes('gitee.com')) {
        detectedProvider = 'gitee';
      } else if (hostLower.includes('gitlab.com')) {
        detectedProvider = 'gitlab';
        detectedBaseUrl = origin;
      } else if (hostLower.includes('gitlab')) {
        detectedProvider = 'gitlab';
        detectedBaseUrl = origin;
      } else if (hostLower.includes('gitea') || hostLower.includes('forgejo')) {
        detectedProvider = 'gitea';
        detectedBaseUrl = origin;
      } else if (preferredProvider === 'gitlab' || preferredProvider === 'gitea') {
        detectedProvider = preferredProvider;
        detectedBaseUrl = origin;
      }
    }

    const parts: Array<string> = text.split('/').filter((s: string) => s.length > 0);
    if (parts.length < 2) {
      return null;
    }
    if (parts[0] === 'blob' || parts[0] === 'tree') {
      return null;
    }
    return {
      owner: parts[0],
      repo: parts[1],
      provider: detectedProvider,
      baseUrl: detectedBaseUrl
    };
  }

  static isWifiConnected(): boolean {
    try {
      const netHandle: connection.NetHandle = connection.getDefaultNetSync();
      if (!netHandle || netHandle.netId === 0) {
        return false;
      }
      const caps: connection.NetCapabilities = connection.getNetCapabilitiesSync(netHandle);
      const bearers: Array<connection.NetBearType> | undefined = caps.bearerTypes;
      if (!bearers) {
        return false;
      }
      return bearers.indexOf(connection.NetBearType.BEARER_WIFI) >= 0;
    } catch {
      return false;
    }
  }

  static formatSyncError(err: Object): string {
    let code: number = 0;
    let rawMsg: string = '';
    if (typeof err === 'string') {
      const trimmed: string = err.trim();
      if (trimmed.startsWith('{')) {
        try {
          const parsed: Record<string, Object> = JSON.parse(trimmed) as Record<string, Object>;
          const parsedCode: Object | undefined = parsed['code'];
          const parsedMsg: Object | undefined = parsed['message'];
          if (typeof parsedCode === 'number') {
            code = parsedCode;
          }
          if (typeof parsedMsg === 'string') {
            rawMsg = parsedMsg;
          }
        } catch {
          rawMsg = trimmed;
        }
      } else {
        rawMsg = trimmed;
      }
    } else if (err instanceof Error) {
      rawMsg = err.message;
    } else {
      const rec: Record<string, Object> = err as Record<string, Object>;
      const rawCode: Object | undefined = rec['code'];
      const recMsg: Object | undefined = rec['message'];
      if (typeof rawCode === 'number') {
        code = rawCode;
      }
      if (typeof recMsg === 'string') {
        rawMsg = recMsg;
      }
    }
    const lower: string = rawMsg.toLowerCase();
    if (code === 2300028 || lower.indexOf('timeout') >= 0 || lower.indexOf('timed out') >= 0) {
      return L('网络连接超时，请检查网络或配置加速镜像前缀');
    }
    if (code === 2300006 || lower.indexOf('resolve host') >= 0 || lower.indexOf('dns') >= 0) {
      return L('域名解析失败，请检查网络连接');
    }
    if (code === 2300007 || lower.indexOf("couldn't connect") >= 0 || lower.indexOf('connect failed') >= 0) {
      return L('无法连接服务器，请检查网络或配置加速镜像前缀');
    }
    if (code === 2300060 || code === 2300058 || lower.indexOf('ssl') >= 0 || lower.indexOf('certificate') >= 0) {
      return L('HTTPS 证书校验失败，请检查系统时间或网络');
    }
    const clean: string = redactUrlSecrets(rawMsg.replace(/\s+/g, ' ').trim());
    if (clean.length === 0 || clean === '[object Object]') {
      return code > 0 ? Lf('网络请求异常 ({0})', [String(code)]) : L('同步发生未知网络异常');
    }
    return clean.length > 120 ? `${clean.slice(0, 117)}...` : clean;
  }

  private static extractHost(url: string): string {
    const m: RegExpMatchArray | null = url.match(/^https?:\/\/([^/:?#]+)/i);
    return m ? m[1].toLowerCase() : '';
  }

  private static getHeaderCaseInsensitive(headers: Record<string, string>, key: string): string {
    const target: string = key.toLowerCase();
    const keys: Array<string> = Object.keys(headers);
    for (let i = 0; i < keys.length; i++) {
      if (keys[i].toLowerCase() === target) {
        return headers[keys[i]];
      }
    }
    return '';
  }

  private static normalizeHeaders(rawHeaderObj: Object): Record<string, string> {
    const result: Record<string, string> = {};
    const keys: Array<string> = Object.keys(rawHeaderObj);
    const jsonMap: Record<string, Object> = rawHeaderObj as Record<string, Object>;
    for (let i = 0; i < keys.length; i++) {
      const k: string = keys[i];
      const v: Object | undefined = jsonMap[k];
      if (v !== undefined && v !== null) {
        result[k] = String(v);
      }
    }
    return result;
  }

  private static async requestUrl(
    url: string,
    headers: Record<string, string>,
    expectBinary: boolean,
    redirectsLeft: number = 5
  ): Promise<HttpFetchResult> {
    const req: http.HttpRequest = http.createHttp();
    try {
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        header: headers,
        expectDataType: expectBinary ? http.HttpDataType.ARRAY_BUFFER : http.HttpDataType.STRING,
        connectTimeout: 15000,
        readTimeout: 60000,
        maxLimit: MAX_ZIP_BYTES
      };
      const res: http.HttpResponse = await req.request(url, options);
      const normHeaders: Record<string, string> = GitHubSyncService.normalizeHeaders(res.header);

      if (res.responseCode >= 300 && res.responseCode < 400 && redirectsLeft > 0) {
        const location: string = GitHubSyncService.getHeaderCaseInsensitive(normHeaders, 'location');
        if (location.length > 0) {
          const resolvedUrl: string = resolveRedirectUrl(url, location);
          if (resolvedUrl.length === 0) {
            throw new Error(L('重定向地址无效'));
          }
          if (isHttpsDowngrade(url, resolvedUrl)) {
            throw new Error(L('已拦截不安全的 HTTPS 降级重定向'));
          }
          const sameOrigin: boolean = isSameOrigin(url, resolvedUrl);
          const nextHeaders: Record<string, string> = {};
          const headerKeys: Array<string> = Object.keys(headers);
          for (let i = 0; i < headerKeys.length; i++) {
            const hk: string = headerKeys[i];
            const hkLower: string = hk.toLowerCase();
            if (!sameOrigin && (hkLower === 'authorization' || hkLower === 'private-token' ||
              hkLower === 'x-auth-token' || hkLower === 'cookie')) {
              continue;
            }
            nextHeaders[hk] = headers[hk];
          }
          return await GitHubSyncService.requestUrl(resolvedUrl, nextHeaders, expectBinary, redirectsLeft - 1);
        }
      }

      if (expectBinary) {
        const buf: ArrayBuffer = res.result instanceof ArrayBuffer ? res.result : new ArrayBuffer(0);
        return {
          statusCode: res.responseCode,
          headers: normHeaders,
          textData: '',
          binaryData: buf
        };
      }
      return {
        statusCode: res.responseCode,
        headers: normHeaders,
        textData: typeof res.result === 'string' ? res.result : ''
      };
    } finally {
      req.destroy();
    }
  }

  private static isZipBuffer(buf: ArrayBuffer): boolean {
    if (buf.byteLength < 4) {
      return false;
    }
    const head: Uint8Array = new Uint8Array(buf, 0, 2);
    return head[0] === 0x50 && head[1] === 0x4B;
  }

  private static encodePathSegments(relPath: string): string {
    const parts: Array<string> = relPath.split('/');
    const encoded: Array<string> = [];
    for (let i = 0; i < parts.length; i++) {
      encoded.push(encodeURIComponent(parts[i]));
    }
    return encoded.join('/');
  }

  private static buildRepoMetaUrl(repo: RepoConfig, token: string): string {
    const provider: GitProviderType = repo.provider ?? 'github';
    if (provider === 'gitee') {
      const base: string = `https://gitee.com/api/v5/repos/${repo.owner}/${repo.repo}`;
      return (repo.isPrivate && token.length > 0) ? `${base}?access_token=${encodeURIComponent(token)}` : base;
    }
    if (provider === 'gitlab') {
      const root: string = (repo.baseUrl && repo.baseUrl.trim().length > 0 ? repo.baseUrl.trim() : 'https://gitlab.com').replace(/\/+$/, '');
      const projId: string = encodeURIComponent(`${repo.owner}/${repo.repo}`);
      return `${root}/api/v4/projects/${projId}`;
    }
    if (provider === 'gitea') {
      const root: string = (repo.baseUrl && repo.baseUrl.trim().length > 0 ? repo.baseUrl.trim() : 'https://gitea.com').replace(/\/+$/, '');
      return `${root}/api/v1/repos/${repo.owner}/${repo.repo}`;
    }
    return `https://api.github.com/repos/${repo.owner}/${repo.repo}`;
  }

  private static async resolveDefaultBranch(
    repo: RepoConfig,
    apiHeaders: Record<string, string>,
    token: string
  ): Promise<string> {
    const current: string = repo.branch.trim() || 'main';
    try {
      const metaUrl: string = GitHubSyncService.buildRepoMetaUrl(repo, token);
      const res: HttpFetchResult = await GitHubSyncService.requestUrl(metaUrl, apiHeaders, false);
      if (res.statusCode === 200 && res.textData.length > 0) {
        const meta: RepoMetaPayload = JSON.parse(res.textData) as RepoMetaPayload;
        const detected: string = (meta.default_branch ?? '').trim();
        if (detected.length > 0) {
          return detected;
        }
      }
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'resolveDefaultBranch meta query failed: %{public}s', redactUrlSecrets(JSON.stringify(err)));
    }
    if (current === 'main') {
      return 'master';
    }
    if (current === 'master') {
      return 'main';
    }
    return '';
  }

  private static scoreGiteeDocPath(relPath: string): number {
    const lower: string = relPath.toLowerCase();
    if (/^readme(\.[a-z0-9]+)?$/.test(lower)) {
      return 0;
    }
    if (lower.startsWith('docs/') || lower.startsWith('doc/')) {
      return 1;
    }
    return 2;
  }

  private static commitRepoDirSwap(
    repo: RepoConfig,
    sourceDir: string,
    repoBakDir: string,
    nextSha: string,
    nextEtag: string,
    indexMode: 'docs' | 'all',
    updateSha: boolean,
    maxDepth: number
  ): Array<DocItem> {
    if (!isSafeEntityId(repo.id)) {
      throw new Error(L('仓库配置 ID 不合法'));
    }
    const storage: StorageService = StorageService.getInstance();
    const repoRoot: string = `${storage.getReposDir()}/${repo.id}`;
    storage.ensureDir(storage.getReposDir());
    const prevDocs: Array<DocItem> = storage.getRepoDocs(repo.id);
    const prevSha: string = repo.lastCommitSha;
    const prevEtag: string = repo.lastEtag;
    const prevSyncAt: number = repo.lastSyncAt;
    const prevDocCount: number = repo.docCount;
    const prevUnread: boolean = repo.hasUnreadUpdate;
    const prevError: string = repo.lastError;
    let backedUpOld: boolean = false;
    let restoreOk: boolean = true;
    if (fileIo.accessSync(repoRoot)) {
      storage.removeDirRecursive(repoBakDir);
      fileIo.renameSync(repoRoot, repoBakDir);
      backedUpOld = true;
    }
    try {
      fileIo.renameSync(sourceDir, repoRoot);
      const newDocs: Array<DocItem> = [];
      scanAndPrunePackageDir(
        repoRoot,
        repoRoot,
        '',
        'github',
        repo.id,
        newDocs,
        indexMode,
        maxDepth,
        GITHUB_ZIP_QUOTA.maxFiles
      );
      storage.replaceRepoDocs(repo.id, newDocs);
      if (updateSha) {
        repo.lastCommitSha = nextSha;
      }
      repo.lastEtag = nextEtag;
      repo.lastSyncAt = Date.now();
      repo.docCount = newDocs.length;
      repo.hasUnreadUpdate = newDocs.length > 0;
      repo.lastError = '';
      storage.saveRepo(repo);
      return newDocs;
    } catch (swapErr) {
      try {
        storage.removeDirRecursive(repoRoot);
      } catch {
        // ignore partial cleanup failure
      }
      if (backedUpOld && fileIo.accessSync(repoBakDir)) {
        try {
          fileIo.renameSync(repoBakDir, repoRoot);
        } catch {
          restoreOk = false;
        }
      }
      try {
        storage.replaceRepoDocs(repo.id, prevDocs);
      } catch {
        // best-effort index rollback
      }
      repo.lastCommitSha = prevSha;
      repo.lastEtag = prevEtag;
      repo.lastSyncAt = prevSyncAt;
      repo.docCount = prevDocCount;
      repo.hasUnreadUpdate = prevUnread;
      repo.lastError = prevError;
      throw new Error(GitHubSyncService.formatSyncError(swapErr as Object));
    } finally {
      if (restoreOk) {
        storage.removeDirRecursive(repoBakDir);
      }
    }
  }

  private static async syncGiteeViaApiTree(
    repo: RepoConfig,
    token: string,
    apiHeaders: Record<string, string>,
    nextSha: string,
    tmpExtract: string,
    repoBakDir: string
  ): Promise<SyncResult> {
    const storage: StorageService = StorageService.getInstance();
    const branch: string = repo.branch.trim() || 'main';
    const encBranch: string = encodeURIComponent(branch);
    const tokenQuery: string = (repo.isPrivate && token.length > 0)
      ? `&access_token=${encodeURIComponent(token)}`
      : '';
    const treeUrl: string =
      `https://gitee.com/api/v5/repos/${repo.owner}/${repo.repo}/git/trees/${encBranch}?recursive=1${tokenQuery}`;
    const treeRes: HttpFetchResult = await GitHubSyncService.requestUrl(treeUrl, apiHeaders, false);
    if (treeRes.statusCode !== 200 || treeRes.textData.length === 0) {
      const msg: string = Lf('Gitee 目录树获取失败 (HTTP {0})', [String(treeRes.statusCode)]);
      repo.lastError = msg;
      storage.saveRepo(repo);
      return { success: false, updated: false, docCount: repo.docCount, message: msg };
    }

    let entries: Array<GiteeTreeEntry> = [];
    let isTreeTruncated: boolean = false;
    try {
      const parsed: GiteeTreePayload = JSON.parse(treeRes.textData) as GiteeTreePayload;
      if (!Array.isArray(parsed.tree)) {
        const msg: string = L('Gitee 目录树响应异常，已保留现有缓存');
        repo.lastError = msg;
        storage.saveRepo(repo);
        return { success: false, updated: false, docCount: repo.docCount, message: msg };
      }
      entries = parsed.tree;
      isTreeTruncated = parsed.truncated === true;
    } catch {
      const msg: string = L('Gitee 目录树响应解析失败');
      repo.lastError = msg;
      storage.saveRepo(repo);
      return { success: false, updated: false, docCount: repo.docCount, message: msg };
    }

    const rawSub: string = repo.subPath.trim();
    const cleanSub: string = rawSub.length > 0 ? normalizeSafeRelPath(rawSub) : '';
    if (rawSub.length > 0 && cleanSub.length === 0) {
      const msg: string = L('子目录路径不合法，禁止包含 .. 或绝对路径');
      repo.lastError = msg;
      storage.saveRepo(repo);
      return { success: false, updated: false, docCount: repo.docCount, message: msg };
    }
    const subPrefix: string = cleanSub.length > 0 ? `${cleanSub}/` : '';
    const indexMode = repo.indexMode ?? 'docs';
    const candidates: Array<string> = [];

    for (let i = 0; i < entries.length; i++) {
      const item: GiteeTreeEntry = entries[i];
      if (item.type !== 'blob' || !item.path) {
        continue;
      }
      const fullRel: string = normalizeSafeRelPath(item.path.replace(/^\/+/, ''));
      if (fullRel.length === 0) {
        continue;
      }
      if (subPrefix.length > 0 && !fullRel.startsWith(subPrefix)) {
        continue;
      }
      const size: number = item.size ?? 0;
      if (size > MAX_GITEE_FILE_BYTES) {
        continue;
      }
      const depth: number = fullRel.split('/').length - 1;
      if (depth > GITHUB_ZIP_QUOTA.maxDepth) {
        continue;
      }
      const slashIdx: number = fullRel.lastIndexOf('/');
      const fileName: string = slashIdx >= 0 ? fullRel.slice(slashIdx + 1) : fullRel;
      if (isIndexableForRepoMode(fileName, indexMode)) {
        candidates.push(fullRel);
      }
    }

    const totalMatched: number = candidates.length;
    if (totalMatched === 0) {
      if (isTreeTruncated) {
        const msg: string = L('Gitee 目录树被截断，请配置子目录（如 docs）后重试');
        repo.lastError = msg;
        storage.saveRepo(repo);
        return { success: false, updated: false, docCount: repo.docCount, message: msg };
      }
      const msg: string = cleanSub.length > 0
        ? Lf('子目录 {0} 下未找到可索引文档', [cleanSub])
        : L('仓库中未找到可索引文档');
      repo.lastError = '';
      repo.lastSyncAt = Date.now();
      repo.docCount = 0;
      storage.replaceRepoDocs(repo.id, []);
      storage.saveRepo(repo);
      return { success: true, updated: false, docCount: 0, message: msg };
    }

    candidates.sort((a: string, b: string) => {
      const relA: string = subPrefix.length > 0 ? a.slice(subPrefix.length) : a;
      const relB: string = subPrefix.length > 0 ? b.slice(subPrefix.length) : b;
      const scoreDiff: number = GitHubSyncService.scoreGiteeDocPath(relA) - GitHubSyncService.scoreGiteeDocPath(relB);
      if (scoreDiff !== 0) {
        return scoreDiff;
      }
      const depthDiff: number = relA.split('/').length - relB.split('/').length;
      if (depthDiff !== 0) {
        return depthDiff;
      }
      return relA.localeCompare(relB);
    });

    const selected: Array<string> = candidates.slice(0, MAX_GITEE_DOCS);
    storage.ensureDir(tmpExtract);
    let nextIdx: number = 0;
    let downloadedCount: number = 0;
    let totalDownloadedBytes: number = 0;
    let budgetExceeded: boolean = false;
    const rawTokenQuery: string = (repo.isPrivate && token.length > 0)
      ? `?access_token=${encodeURIComponent(token)}`
      : '';
    const workerCount: number = Math.min(4, selected.length);
    const dlHeaders: Record<string, string> = {
      'User-Agent': 'CloudRead-HarmonyOS'
    };

    const runWorker = async (): Promise<void> => {
      while (nextIdx < selected.length && !budgetExceeded) {
        const myIdx: number = nextIdx;
        nextIdx += 1;
        const fullRel: string = selected[myIdx];
        const localRel: string = subPrefix.length > 0 ? fullRel.slice(subPrefix.length) : fullRel;
        const lowerRel: string = localRel.toLowerCase();
        const isHtmlFile: boolean = lowerRel.endsWith('.html') || lowerRel.endsWith('.htm');
        const rawUrl: string =
          `https://gitee.com/${repo.owner}/${repo.repo}/raw/${encBranch}/${GitHubSyncService.encodePathSegments(fullRel)}${rawTokenQuery}`;
        try {
          const res: HttpFetchResult = await GitHubSyncService.requestUrl(rawUrl, dlHeaders, true);
          if (res.statusCode < 200 || res.statusCode >= 300 || !res.binaryData || res.binaryData.byteLength === 0) {
            continue;
          }
          if (res.binaryData.byteLength > MAX_GITEE_FILE_BYTES) {
            continue;
          }
          if (totalDownloadedBytes + res.binaryData.byteLength > GITHUB_ZIP_QUOTA.maxTotalBytes) {
            budgetExceeded = true;
            break;
          }
          const ct: string = GitHubSyncService.getHeaderCaseInsensitive(res.headers, 'content-type').toLowerCase();
          if (!isHtmlFile && ct.includes('text/html')) {
            continue;
          }
          totalDownloadedBytes += res.binaryData.byteLength;
          const destPath: string = `${tmpExtract}/${localRel}`;
          storage.ensureParentDir(destPath);
          storage.writeBinaryFile(destPath, res.binaryData);
          downloadedCount += 1;
        } catch (err) {
          hilog.warn(DOMAIN, TAG, 'Gitee raw download failed %{public}s: %{public}s', fullRel, redactUrlSecrets(JSON.stringify(err)));
        }
      }
    };

    const workers: Array<Promise<void>> = [];
    for (let w = 0; w < workerCount; w++) {
      workers.push(runWorker());
    }
    await Promise.all(workers);

    if (budgetExceeded) {
      const totalMb: string = String(Math.round(GITHUB_ZIP_QUOTA.maxTotalBytes / (1024 * 1024)));
      const msg: string = Lf('Gitee 下载体积超过上限（{0} MB），已保留原有缓存', [totalMb]);
      repo.lastError = msg;
      storage.saveRepo(repo);
      return { success: false, updated: false, docCount: repo.docCount, message: msg };
    }
    if (downloadedCount === 0) {
      const msg: string = L('Gitee 文档下载失败（可能触发限流或登录校验）');
      repo.lastError = msg;
      storage.saveRepo(repo);
      return { success: false, updated: false, docCount: repo.docCount, message: msg };
    }

    await validateExtractedDirQuotaAsync(tmpExtract, GITHUB_ZIP_QUOTA);
    const newDocs: Array<DocItem> = GitHubSyncService.commitRepoDirSwap(
      repo,
      tmpExtract,
      repoBakDir,
      nextSha,
      '',
      indexMode,
      !isTreeTruncated,
      GITHUB_ZIP_QUOTA.maxDepth
    );

    const suffix: string = isTreeTruncated
      ? L('（Gitee 目录树已截断，建议配置子目录后重试）')
      : (totalMatched > MAX_GITEE_DOCS
        ? Lf('（共匹配 {0} 篇，大仓可配置子目录如 docs）', [String(totalMatched)])
        : '');
    hilog.info(DOMAIN, TAG, 'Synced Gitee repo %{public}s/%{public}s@%{public}s: %{public}d/%{public}d docs',
      repo.owner, repo.repo, branch, newDocs.length, totalMatched);
    return {
      success: true,
      updated: true,
      docCount: newDocs.length,
      message: `${Lf('同步成功，共 {0} 篇文档', [String(newDocs.length)])}${suffix}`
    };
  }

  private static buildCommitUrl(repo: RepoConfig, token: string): string {
    const provider: GitProviderType = repo.provider ?? 'github';
    const branch: string = repo.branch.trim() || 'main';
    const encBranch: string = encodeURIComponent(branch);
    if (provider === 'gitee') {
      const base: string = `https://gitee.com/api/v5/repos/${repo.owner}/${repo.repo}/commits/${encBranch}`;
      return (repo.isPrivate && token.length > 0) ? `${base}?access_token=${encodeURIComponent(token)}` : base;
    }
    if (provider === 'gitlab') {
      const root: string = (repo.baseUrl && repo.baseUrl.trim().length > 0 ? repo.baseUrl.trim() : 'https://gitlab.com').replace(/\/+$/, '');
      const projId: string = encodeURIComponent(`${repo.owner}/${repo.repo}`);
      return `${root}/api/v4/projects/${projId}/repository/commits/${encBranch}`;
    }
    if (provider === 'gitea') {
      const root: string = (repo.baseUrl && repo.baseUrl.trim().length > 0 ? repo.baseUrl.trim() : 'https://gitea.com').replace(/\/+$/, '');
      return `${root}/api/v1/repos/${repo.owner}/${repo.repo}/commits?sha=${encBranch}&limit=1`;
    }
    return `https://api.github.com/repos/${repo.owner}/${repo.repo}/commits/${encBranch}`;
  }

  private static buildDownloadUrl(repo: RepoConfig, defaultMirror: string): string {
    const provider: GitProviderType = repo.provider ?? 'github';
    const branch: string = repo.branch.trim() || 'main';
    const encBranch: string = encodeURIComponent(branch);
    if (provider === 'gitlab') {
      const root: string = (repo.baseUrl && repo.baseUrl.trim().length > 0 ? repo.baseUrl.trim() : 'https://gitlab.com').replace(/\/+$/, '');
      const projId: string = encodeURIComponent(`${repo.owner}/${repo.repo}`);
      return `${root}/api/v4/projects/${projId}/repository/archive.zip?sha=${encBranch}`;
    }
    if (provider === 'gitea') {
      const root: string = (repo.baseUrl && repo.baseUrl.trim().length > 0 ? repo.baseUrl.trim() : 'https://gitea.com').replace(/\/+$/, '');
      return `${root}/${repo.owner}/${repo.repo}/archive/${encBranch}.zip`;
    }
    if (repo.isPrivate) {
      return `https://api.github.com/repos/${repo.owner}/${repo.repo}/zipball/${encBranch}`;
    }
    const rawZipUrl: string = `https://github.com/${repo.owner}/${repo.repo}/archive/refs/heads/${encBranch}.zip`;
    const mirror: string = (repo.mirrorPrefix || defaultMirror).trim();
    if (mirror.length === 0) {
      return rawZipUrl;
    }
    const prefix: string = mirror.endsWith('/') ? mirror : `${mirror}/`;
    return `${prefix}${rawZipUrl}`;
  }

  private static applyAuthHeader(headers: Record<string, string>, provider: GitProviderType, token: string): void {
    if (token.length === 0) {
      return;
    }
    if (provider === 'gitlab') {
      headers['PRIVATE-TOKEN'] = token;
    } else if (provider === 'gitea') {
      headers['Authorization'] = `token ${token}`;
    } else if (provider === 'github') {
      headers['Authorization'] = `Bearer ${token}`;
    }
  }

  private static resolveExtractedContentRoot(extractRoot: string, subPath: string): string {
    const entries: Array<string> = fileIo.listFileSync(extractRoot);
    let topDir: string = extractRoot;
    if (entries.length === 1) {
      const candidate: string = `${extractRoot}/${entries[0]}`;
      try {
        if (fileIo.statSync(candidate).isDirectory()) {
          topDir = candidate;
        }
      } catch {
        // ignore
      }
    }
    const rawSub: string = subPath.trim();
    if (rawSub.length > 0) {
      const cleanSub: string = normalizeSafeRelPath(rawSub);
      if (cleanSub.length === 0) {
        throw new Error(L('子目录路径不合法，禁止包含 .. 或绝对路径'));
      }
      const subDir: string = `${topDir}/${cleanSub}`;
      if (!fileIo.accessSync(subDir)) {
        throw new Error(Lf('仓库中未找到子目录: {0}', [cleanSub]));
      }
      return subDir;
    }
    return topDir;
  }

  static async syncRepo(repo: RepoConfig, force: boolean): Promise<SyncResult> {
    if (GitHubSyncService.syncingIds.has(repo.id)) {
      return { success: false, updated: false, docCount: repo.docCount, message: L('该仓库正在同步中') };
    }
    GitHubSyncService.syncingIds.add(repo.id);
    const storage: StorageService = StorageService.getInstance();
    const settings: ReaderSettings = storage.getSettings();

    const syncTs: number = Date.now();
    const tmpZip: string = `${storage.getTmpDir()}/repo_${repo.id}_${syncTs}.zip`;
    const tmpExtract: string = `${storage.getTmpDir()}/repo_extract_${repo.id}_${syncTs}`;
    const repoBakDir: string = `${storage.getTmpDir()}/repo_bak_${repo.id}_${syncTs}`;

    try {
      if (!force && (repo.wifiOnly || settings.globalWifiOnly) && !GitHubSyncService.isWifiConnected()) {
        return { success: false, updated: false, docCount: repo.docCount, message: L('已跳过：当前非 Wi-Fi 网络') };
      }

      const token: string = repo.isPrivate ? await TokenVaultService.getToken(repo.id) : '';
      if (repo.isPrivate && token.length === 0) {
        repo.lastError = L('私有仓库缺少 PAT 令牌，请在编辑仓库中重新填入');
        storage.saveRepo(repo);
        return { success: false, updated: false, docCount: repo.docCount, message: repo.lastError };
      }

      const provider: GitProviderType = repo.provider ?? 'github';
      const providerLabel: string = GitHubSyncService.getProviderLabel(provider);
      let branch: string = repo.branch.trim() || 'main';
      let commitUrl: string = GitHubSyncService.buildCommitUrl(repo, token);
      const apiHeaders: Record<string, string> = {
        'User-Agent': 'CloudRead-HarmonyOS',
        'Accept': 'application/json'
      };
      if (provider === 'github') {
        apiHeaders['Accept'] = 'application/vnd.github+json';
      }
      GitHubSyncService.applyAuthHeader(apiHeaders, provider, token);
      if (!force && repo.lastEtag.length > 0 && provider === 'github') {
        apiHeaders['If-None-Match'] = repo.lastEtag;
      }

      let nextSha: string = repo.lastCommitSha;
      let nextEtag: string = repo.lastEtag;
      let checkRes: HttpFetchResult = await GitHubSyncService.requestUrl(commitUrl, apiHeaders, false);
      if (checkRes.statusCode === 404 || checkRes.statusCode === 422) {
        const detectedBranch: string = await GitHubSyncService.resolveDefaultBranch(repo, apiHeaders, token);
        if (detectedBranch.length > 0 && detectedBranch !== branch) {
          hilog.info(DOMAIN, TAG, 'Auto-detected default branch for %{public}s/%{public}s: %{public}s -> %{public}s',
            repo.owner, repo.repo, branch, detectedBranch);
          branch = detectedBranch;
          repo.branch = detectedBranch;
          storage.saveRepo(repo);
          commitUrl = GitHubSyncService.buildCommitUrl(repo, token);
          checkRes = await GitHubSyncService.requestUrl(commitUrl, apiHeaders, false);
        }
      }

      const repoRootCheck: string = `${storage.getReposDir()}/${repo.id}`;
      const hasLocalCache: boolean = isSafeEntityId(repo.id) && repo.docCount > 0 && fileIo.accessSync(repoRootCheck);
      if (checkRes.statusCode === 304 && hasLocalCache) {
        repo.lastSyncAt = Date.now();
        repo.lastError = '';
        storage.saveRepo(repo);
        return { success: true, updated: false, docCount: repo.docCount, message: L('已是最新版本 (304)') };
      }
      if (checkRes.statusCode === 200) {
        let remoteSha: string = '';
        try {
          const parsedRaw: Object = JSON.parse(checkRes.textData) as Object;
          if (Array.isArray(parsedRaw)) {
            const arr: Array<GitCommitPayload> = parsedRaw as Array<GitCommitPayload>;
            if (arr.length > 0) {
              remoteSha = arr[0].sha ?? arr[0].id ?? '';
            }
          } else {
            const obj: GitCommitPayload = parsedRaw as GitCommitPayload;
            remoteSha = obj.sha ?? obj.id ?? '';
          }
        } catch {
          remoteSha = '';
        }
        const respEtag: string = GitHubSyncService.getHeaderCaseInsensitive(checkRes.headers, 'etag');
        if (respEtag.length > 0) {
          nextEtag = respEtag;
        }
        if (!force && remoteSha.length > 0 && remoteSha === repo.lastCommitSha && hasLocalCache) {
          repo.lastSyncAt = Date.now();
          repo.lastEtag = nextEtag;
          repo.lastError = '';
          storage.saveRepo(repo);
          return { success: true, updated: false, docCount: repo.docCount, message: L('已是最新版本') };
        }
        if (remoteSha.length > 0) {
          nextSha = remoteSha;
        }
      } else if (checkRes.statusCode === 403 && provider === 'github' && !repo.isPrivate) {
        // GitHub unauthenticated API rate limit does not apply to direct zipball archive downloads.
        hilog.warn(DOMAIN, TAG, 'GitHub API rate-limited (403) for %{public}s/%{public}s, falling back to direct zipball',
          repo.owner, repo.repo);
      } else if (checkRes.statusCode === 401 || checkRes.statusCode === 403) {
        const msg: string = Lf('{0} 鉴权或限流失败 (HTTP {1})', [providerLabel, String(checkRes.statusCode)]);
        repo.lastError = msg;
        storage.saveRepo(repo);
        return { success: false, updated: false, docCount: repo.docCount, message: msg };
      } else if (checkRes.statusCode === 404 || checkRes.statusCode === 422) {
        const msg: string = Lf('仓库或分支未找到 ({0}/{1}@{2})', [repo.owner, repo.repo, branch]);
        repo.lastError = msg;
        storage.saveRepo(repo);
        return { success: false, updated: false, docCount: repo.docCount, message: msg };
      }

      if (provider === 'gitee') {
        return await GitHubSyncService.syncGiteeViaApiTree(repo, token, apiHeaders, nextSha, tmpExtract, repoBakDir);
      }

      // Download Zipball
      let zipUrl: string = GitHubSyncService.buildDownloadUrl(repo, settings.defaultMirrorPrefix);
      const dlHeaders: Record<string, string> = {
        'User-Agent': 'CloudRead-HarmonyOS'
      };
      if (repo.isPrivate && token.length > 0) {
        GitHubSyncService.applyAuthHeader(dlHeaders, provider, token);
        if (provider === 'github') {
          dlHeaders['Accept'] = 'application/vnd.github+json';
        }
      }

      let dlRes: HttpFetchResult = await GitHubSyncService.requestUrl(zipUrl, dlHeaders, true);
      if (dlRes.statusCode === 404 && provider === 'github' && !repo.isPrivate && branch === 'main') {
        const prevBranch: string = repo.branch;
        repo.branch = 'master';
        zipUrl = GitHubSyncService.buildDownloadUrl(repo, settings.defaultMirrorPrefix);
        const retryRes: HttpFetchResult = await GitHubSyncService.requestUrl(zipUrl, dlHeaders, true);
        if (retryRes.statusCode >= 200 && retryRes.statusCode < 300 && retryRes.binaryData &&
          GitHubSyncService.isZipBuffer(retryRes.binaryData)) {
          dlRes = retryRes;
          branch = 'master';
          storage.saveRepo(repo);
          hilog.info(DOMAIN, TAG, 'Zipball fallback main->master succeeded for %{public}s/%{public}s',
            repo.owner, repo.repo);
        } else {
          repo.branch = prevBranch;
        }
      }
      if (dlRes.statusCode < 200 || dlRes.statusCode >= 300 || !dlRes.binaryData || dlRes.binaryData.byteLength === 0) {
        const msg: string = Lf('Zipball 下载失败 (HTTP {0})', [String(dlRes.statusCode)]);
        repo.lastError = msg;
        storage.saveRepo(repo);
        return { success: false, updated: false, docCount: repo.docCount, message: msg };
      }
      if (!GitHubSyncService.isZipBuffer(dlRes.binaryData)) {
        const msg: string = L('远端未返回有效 ZIP 文件（可能触发登录校验、分支错误或镜像异常）');
        repo.lastError = msg;
        storage.saveRepo(repo);
        return { success: false, updated: false, docCount: repo.docCount, message: msg };
      }

      storage.ensureDir(storage.getTmpDir());
      storage.ensureDir(tmpExtract);
      storage.writeBinaryFile(tmpZip, dlRes.binaryData);
      await validateZipBeforeExtractAsync(tmpZip, GITHUB_ZIP_QUOTA);
      await zlib.decompressFile(tmpZip, tmpExtract, {});
      await validateExtractedDirQuotaAsync(tmpExtract, GITHUB_ZIP_QUOTA);

      const sourceContentDir: string = GitHubSyncService.resolveExtractedContentRoot(tmpExtract, repo.subPath);
      const newDocs: Array<DocItem> = GitHubSyncService.commitRepoDirSwap(
        repo,
        sourceContentDir,
        repoBakDir,
        nextSha,
        nextEtag,
        repo.indexMode ?? 'docs',
        true,
        GITHUB_ZIP_QUOTA.maxDepth
      );

      hilog.info(DOMAIN, TAG, 'Synced repo %{public}s/%{public}s: %{public}d docs', repo.owner, repo.repo, newDocs.length);
      return {
        success: true,
        updated: true,
        docCount: newDocs.length,
        message: Lf('同步成功，共 {0} 篇文档', [String(newDocs.length)])
      };
    } catch (err) {
      const msg: string = GitHubSyncService.formatSyncError(err as Object);
      repo.lastError = msg;
      storage.saveRepo(repo);
      hilog.error(DOMAIN, TAG, 'syncRepo error: %{public}s', redactUrlSecrets(msg));
      return { success: false, updated: false, docCount: repo.docCount, message: msg };
    } finally {
      GitHubSyncService.syncingIds.delete(repo.id);
      try {
        if (fileIo.accessSync(tmpZip)) {
          fileIo.unlinkSync(tmpZip);
        }
      } catch {
        // ignore
      }
      storage.removeDirRecursive(tmpExtract);
    }
  }

  static async syncAllManual(): Promise<string> {
    const repos: Array<RepoConfig> = StorageService.getInstance().getRepos();
    if (repos.length === 0) {
      return L('暂无已配置的 Git 仓库');
    }
    let updatedCount: number = 0;
    let failCount: number = 0;
    for (let i = 0; i < repos.length; i++) {
      const res: SyncResult = await GitHubSyncService.syncRepo(repos[i], true);
      if (!res.success) {
        failCount += 1;
      } else if (res.updated) {
        updatedCount += 1;
      }
    }
    return Lf('同步完成：{0} 个仓库有更新', [String(updatedCount)]) + (failCount > 0 ? Lf('，{0} 个失败', [String(failCount)]) : '');
  }

  static async autoSyncDueRepos(): Promise<void> {
    const repos: Array<RepoConfig> = StorageService.getInstance().getRepos();
    const now: number = Date.now();
    for (let i = 0; i < repos.length; i++) {
      const r: RepoConfig = repos[i];
      if (!r.autoSync) {
        continue;
      }
      const intervalMs: number = Math.max(15, r.syncIntervalMinutes) * 60 * 1000;
      if (now - r.lastSyncAt >= intervalMs) {
        await GitHubSyncService.syncRepo(r, false);
      }
    }
  }
}
