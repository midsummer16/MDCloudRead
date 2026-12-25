import { zlib } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { connection, http } from '@kit.NetworkKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DocItem, GitProviderType, ParsedGitHubRepo, ReaderSettings, RepoConfig, SyncResult } from '../models/Models';
import { scanAndPrunePackageDir } from './ImportService';
import { StorageService } from './StorageService';
import { TokenVaultService } from './TokenVaultService';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadGitHub';
const MAX_ZIP_BYTES: number = 50 * 1024 * 1024;

interface GitCommitPayload {
  sha?: string;
  id?: string;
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
          const nextHeaders: Record<string, string> = {};
          const oldHost: string = GitHubSyncService.extractHost(url);
          const nextHost: string = GitHubSyncService.extractHost(location);
          const headerKeys: Array<string> = Object.keys(headers);
          for (let i = 0; i < headerKeys.length; i++) {
            const hk: string = headerKeys[i];
            if (hk.toLowerCase() === 'authorization' && oldHost !== nextHost) {
              continue;
            }
            nextHeaders[hk] = headers[hk];
          }
          return await GitHubSyncService.requestUrl(location, nextHeaders, expectBinary, redirectsLeft - 1);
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

  private static writeArrayBufferToFile(filePath: string, data: ArrayBuffer): void {
    const file: fileIo.File = fileIo.openSync(filePath, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
    try {
      fileIo.writeSync(file.fd, data);
    } finally {
      fileIo.closeSync(file);
    }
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

  private static buildDownloadUrl(repo: RepoConfig, defaultMirror: string, token: string): string {
    const provider: GitProviderType = repo.provider ?? 'github';
    const branch: string = repo.branch.trim() || 'main';
    const encBranch: string = encodeURIComponent(branch);
    if (provider === 'gitee') {
      const zip: string = `https://gitee.com/${repo.owner}/${repo.repo}/repository/archive/${encBranch}.zip`;
      return (repo.isPrivate && token.length > 0) ? `${zip}?access_token=${encodeURIComponent(token)}` : zip;
    }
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
    const cleanSub: string = subPath.trim().replace(/^\/+/, '').replace(/\/+$/, '');
    if (cleanSub.length > 0) {
      const subDir: string = `${topDir}/${cleanSub}`;
      if (!fileIo.accessSync(subDir)) {
        throw new Error(`仓库中未找到子目录: ${cleanSub}`);
      }
      return subDir;
    }
    return topDir;
  }

  static async syncRepo(repo: RepoConfig, force: boolean): Promise<SyncResult> {
    if (GitHubSyncService.syncingIds.has(repo.id)) {
      return { success: false, updated: false, docCount: repo.docCount, message: '该仓库正在同步中' };
    }
    GitHubSyncService.syncingIds.add(repo.id);
    const storage: StorageService = StorageService.getInstance();
    const settings: ReaderSettings = storage.getSettings();

    const tmpZip: string = `${storage.getTmpDir()}/repo_${repo.id}_${Date.now()}.zip`;
    const tmpExtract: string = `${storage.getTmpDir()}/repo_extract_${repo.id}_${Date.now()}`;

    try {
      if (!force && (repo.wifiOnly || settings.globalWifiOnly) && !GitHubSyncService.isWifiConnected()) {
        return { success: false, updated: false, docCount: repo.docCount, message: '已跳过：当前非 Wi-Fi 网络' };
      }

      const token: string = repo.isPrivate ? await TokenVaultService.getToken(repo.id) : '';
      if (repo.isPrivate && token.length === 0) {
        repo.lastError = '私有仓库缺少 PAT 令牌，请在编辑仓库中重新填入';
        storage.saveRepo(repo);
        return { success: false, updated: false, docCount: repo.docCount, message: repo.lastError };
      }

      const provider: GitProviderType = repo.provider ?? 'github';
      const providerLabel: string = GitHubSyncService.getProviderLabel(provider);
      const branch: string = repo.branch.trim() || 'main';
      const commitUrl: string = GitHubSyncService.buildCommitUrl(repo, token);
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
      const checkRes: HttpFetchResult = await GitHubSyncService.requestUrl(commitUrl, apiHeaders, false);
      if (checkRes.statusCode === 304) {
        repo.lastSyncAt = Date.now();
        repo.lastError = '';
        storage.saveRepo(repo);
        return { success: true, updated: false, docCount: repo.docCount, message: '已是最新版本 (304)' };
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
        if (!force && remoteSha.length > 0 && remoteSha === repo.lastCommitSha && repo.docCount > 0) {
          repo.lastSyncAt = Date.now();
          repo.lastEtag = nextEtag;
          repo.lastError = '';
          storage.saveRepo(repo);
          return { success: true, updated: false, docCount: repo.docCount, message: '已是最新版本' };
        }
        if (remoteSha.length > 0) {
          nextSha = remoteSha;
        }
      } else if (checkRes.statusCode === 401 || checkRes.statusCode === 403) {
        const msg: string = `${providerLabel} 鉴权或限流失败 (HTTP ${checkRes.statusCode})`;
        repo.lastError = msg;
        storage.saveRepo(repo);
        return { success: false, updated: false, docCount: repo.docCount, message: msg };
      } else if (checkRes.statusCode === 404) {
        const msg: string = `仓库或分支未找到 (${repo.owner}/${repo.repo}@${branch})`;
        repo.lastError = msg;
        storage.saveRepo(repo);
        return { success: false, updated: false, docCount: repo.docCount, message: msg };
      }

      // Download Zipball
      const zipUrl: string = GitHubSyncService.buildDownloadUrl(repo, settings.defaultMirrorPrefix, token);
      const dlHeaders: Record<string, string> = {
        'User-Agent': 'CloudRead-HarmonyOS'
      };
      if (repo.isPrivate && token.length > 0) {
        GitHubSyncService.applyAuthHeader(dlHeaders, provider, token);
        if (provider === 'github') {
          dlHeaders['Accept'] = 'application/vnd.github+json';
        }
      }

      const dlRes: HttpFetchResult = await GitHubSyncService.requestUrl(zipUrl, dlHeaders, true);
      if (dlRes.statusCode < 200 || dlRes.statusCode >= 300 || !dlRes.binaryData || dlRes.binaryData.byteLength === 0) {
        const msg: string = `Zipball 下载失败 (HTTP ${dlRes.statusCode})`;
        repo.lastError = msg;
        storage.saveRepo(repo);
        return { success: false, updated: false, docCount: repo.docCount, message: msg };
      }

      storage.ensureDir(storage.getTmpDir());
      storage.ensureDir(tmpExtract);
      GitHubSyncService.writeArrayBufferToFile(tmpZip, dlRes.binaryData);
      await zlib.decompressFile(tmpZip, tmpExtract, {});

      const sourceContentDir: string = GitHubSyncService.resolveExtractedContentRoot(tmpExtract, repo.subPath);
      const repoRoot: string = `${storage.getReposDir()}/${repo.id}`;
      storage.ensureDir(storage.getReposDir());
      storage.removeDirRecursive(repoRoot);
      fileIo.renameSync(sourceContentDir, repoRoot);

      const newDocs: Array<DocItem> = [];
      scanAndPrunePackageDir(repoRoot, repoRoot, '', 'github', repo.id, newDocs, repo.indexMode ?? 'docs');
      storage.replaceRepoDocs(repo.id, newDocs);

      repo.lastCommitSha = nextSha;
      repo.lastEtag = nextEtag;
      repo.lastSyncAt = Date.now();
      repo.docCount = newDocs.length;
      repo.hasUnreadUpdate = newDocs.length > 0;
      repo.lastError = '';
      storage.saveRepo(repo);

      hilog.info(DOMAIN, TAG, 'Synced repo %{public}s/%{public}s: %{public}d docs', repo.owner, repo.repo, newDocs.length);
      return {
        success: true,
        updated: true,
        docCount: newDocs.length,
        message: `同步成功，共 ${newDocs.length} 篇文档`
      };
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : JSON.stringify(err);
      repo.lastError = msg;
      storage.saveRepo(repo);
      hilog.error(DOMAIN, TAG, 'syncRepo error: %{public}s', msg);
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
      return '暂无已配置的 Git 仓库';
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
    return `同步完成：${updatedCount} 个仓库有更新` + (failCount > 0 ? `，${failCount} 个失败` : '');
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
