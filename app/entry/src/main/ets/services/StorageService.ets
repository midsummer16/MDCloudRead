import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { fileIo } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AnnotationColor,
  DocAnnotation,
  DocBookmark,
  DocItem,
  FullTextSearchHit,
  ReaderSettings,
  RepoConfig,
  ShelfFolder,
  StorageStats,
  WebDavConfig,
  WidgetCardPayload
} from '../models/Models';
import { detectFileFormat, extractDocTitle, extractMarkdownTags, getFormatBadgeLabel, resolveDocFormat } from './FileFormatUtil';
import { isRtlLang, L, Lf } from './I18n';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadStorage';
const PREF_NAME: string = 'cloudread_prefs';
const KEY_DOCS: string = 'docs_index';
const KEY_REPOS: string = 'repos_index';
const KEY_WEBDAV: string = 'webdav_index';
const KEY_BOOKMARKS: string = 'doc_bookmarks';
const KEY_ANNOTATIONS: string = 'doc_annotations';
const KEY_FOLDERS: string = 'shelf_folders';
const KEY_SETTINGS: string = 'reader_settings';
const KEY_FORM_IDS: string = 'widget_form_ids';
const KEY_INIT: string = 'builtin_seeded_v1';
const KEY_SCHEMA_VERSION: string = 'schema_version';
const SCHEMA_VERSION: number = 3;
const BACKUP_FILE_NAME: string = 'cloudread_index_backup.json';
// shortcut: hides all ^\d+- tags (e.g. #2026-note) until old cached repo docs are re-synced
const ANCHOR_SLUG_TAG_RE: RegExp = /^\d+-[a-z0-9_\-\u4e00-\u9fa5]+$/i;

interface IndexBackupPayload {
  schemaVersion?: number;
  docs?: Array<Partial<DocItem>>;
  repos?: Array<Partial<RepoConfig>>;
  webdavs?: Array<Partial<WebDavConfig>>;
  bookmarks?: Array<DocBookmark>;
  annotations?: Array<DocAnnotation>;
  folders?: Array<ShelfFolder>;
  settings?: Partial<ReaderSettings>;
}

interface RankedSearchHit {
  hit: FullTextSearchHit;
  titleMatched: boolean;
}

const WELCOME_MARKDOWN: string = `# 欢迎使用 MD云阅读

> 基于 **HarmonyOS HDS 设计规范** 与 **离线 ArkWeb 引擎** 打造的 Markdown 文档阅读器。

## 核心能力速览

- [x] **离线全功能渲染**：内置 \`markdown-it\`、\`highlight.js\`、\`KaTeX\` 与 \`Mermaid\`
- [x] **本地文档导入**：支持多选 \`.md\` 与含相对路径配图的 \`.zip\` 文档包
- [x] **GitHub 仓库同步**：支持公开与私有仓库（PAT 加密托管）、指定分支/子目录、国内镜像加速与自动检测更新
- [x] **鸿蒙原生视觉**：自动适配系统浅色 / 深色模式与护眼纸感阅读主题

---

## 1. GFM 表格与排版示例

| 模块 | 实现技术 | 特点 |
| :--- | :--- | :--- |
| 主框架 | \`HdsNavigation\` + \`HdsTabs\` | 滚动渐变模糊标题栏与沉浸式避让 |
| 阅读内核 | 离线 \`ArkWeb\` + \`rawfile\` | 支持复杂表格、数学公式、图表与图片缩放 |
| 密钥安全 | \`AssetStoreKit\` | 私有仓库 PAT 令牌硬件级加密隔离 |
| 仓库同步 | Zipball + ETag / Commit SHA | 无变更 304 跳过，节省流量与 API 配额 |

---

## 2. 代码高亮与一键复制

\`\`\`typescript
import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';

@Component
export struct CloudReadSample {
  @State count: number = 0;

  build() {
    Column({ space: 12 }) {
      Text(\`MD云阅读 已就绪: \${this.count}\`)
        .fontColor($r('sys.color.font_primary'))
    }
  }
}
\`\`\`

---

## 3. 离线 KaTeX 数学公式

行内公式：质能方程 $E = mc^2$ 与欧拉恒等式 $e^{i\\pi} + 1 = 0$。

块级高斯积分公式：

$$
\\int_{-\\infty}^{+\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}
$$

---

## 4. 离线 Mermaid 流程图

\`\`\`mermaid
flowchart LR
  A["本地 .md / .zip 导入"] --> C["应用沙箱托管"]
  B["GitHub Zipball 同步"] --> C
  C --> D["ArkWeb 离线引擎"]
  D --> E["TOC 大纲 / 搜索 / 图片缩放"]
\`\`\`

---

## 5. 快速体验提示

1. 点击右上角 **目录** 图标可快速跳转到任意章节。
2. 点击 **排版** 图标可切换 **护眼纸感**、字号、行距与页边距。
3. 本地导入或本欢迎文档支持点击右上角 **编辑** 按钮进行轻量修订；GitHub 同步文档保持只读以避免覆盖上游修改。
`;

export function createDefaultSettings(): ReaderSettings {
  return {
    themeMode: 'system',
    readerTheme: 'auto',
    fontSize: 16,
    lineHeight: 1.7,
    marginX: 18,
    globalWifiOnly: false,
    defaultMirrorPrefix: '',
    keepScreenOn: false,
    orientationMode: 'sensor',
    customFontFile: '',
    customFontName: '',
    codeLineNumbers: true,
    codeAutoCollapse: true,
    panguSpacing: false,
    appLockEnabled: false,
    languageMode: 'system'
  };
}

export function cloneSettings(src: ReaderSettings): ReaderSettings {
  return {
    themeMode: src.themeMode,
    readerTheme: src.readerTheme,
    fontSize: src.fontSize,
    lineHeight: src.lineHeight,
    marginX: src.marginX,
    globalWifiOnly: src.globalWifiOnly,
    defaultMirrorPrefix: src.defaultMirrorPrefix,
    keepScreenOn: src.keepScreenOn,
    orientationMode: src.orientationMode,
    customFontFile: src.customFontFile ?? '',
    customFontName: src.customFontName ?? '',
    codeLineNumbers: src.codeLineNumbers ?? true,
    codeAutoCollapse: src.codeAutoCollapse ?? true,
    panguSpacing: src.panguSpacing ?? false,
    appLockEnabled: src.appLockEnabled ?? false,
    languageMode: src.languageMode ?? 'system'
  };
}

export class StorageService {
  private static instance: StorageService | undefined = undefined;
  private prefs: preferences.Preferences | undefined = undefined;
  private filesDir: string = '';
  private initialized: boolean = false;

  static getInstance(): StorageService {
    if (StorageService.instance === undefined) {
      StorageService.instance = new StorageService();
    }
    return StorageService.instance;
  }

  init(context: common.Context): void {
    if (this.initialized) {
      return;
    }
    this.filesDir = context.filesDir;
    this.ensureDir(this.getLocalDocsDir());
    this.ensureDir(this.getReposDir());
    this.ensureDir(this.getWebDavDir());
    this.ensureDir(this.getFontsDir());
    this.ensureDir(this.getTmpDir());
    this.prefs = preferences.getPreferencesSync(context, { name: PREF_NAME });
    this.restoreFromBackupIfNeeded();
    this.seedWelcomeIfNeeded();
    try {
      const curVer: number = this.prefs.getSync(KEY_SCHEMA_VERSION, 0) as number;
      if (curVer < SCHEMA_VERSION) {
        this.prefs.putSync(KEY_SCHEMA_VERSION, SCHEMA_VERSION);
        this.prefs.flushSync();
      }
      if (!fileIo.accessSync(this.getBackupFilePath())) {
        this.writeBackupSnapshot();
      }
    } catch {
      // ignore non-critical schema/backup initialization errors
    }
    this.initialized = true;
    if (AppStorage.get<number>('dataRevision') === undefined) {
      AppStorage.setOrCreate('dataRevision', 1);
    }
    hilog.info(DOMAIN, TAG, 'StorageService initialized at %{public}s', this.filesDir);
  }

  getFilesDir(): string {
    return this.filesDir;
  }

  getLocalDocsDir(): string {
    return `${this.filesDir}/local_docs`;
  }

  getReposDir(): string {
    return `${this.filesDir}/repos`;
  }

  getWebDavDir(): string {
    return `${this.filesDir}/webdav`;
  }

  getFontsDir(): string {
    return `${this.filesDir}/fonts`;
  }

  getTmpDir(): string {
    return `${this.filesDir}/tmp`;
  }

  ensureDir(dirPath: string): void {
    if (!dirPath) {
      return;
    }
    try {
      if (!fileIo.accessSync(dirPath)) {
        fileIo.mkdirSync(dirPath, true);
      }
    } catch {
      try {
        fileIo.mkdirSync(dirPath, true);
      } catch (err) {
        hilog.error(DOMAIN, TAG, 'mkdirSync failed %{public}s: %{public}s', dirPath, JSON.stringify(err));
      }
    }
  }

  removeDirRecursive(dirPath: string): void {
    try {
      if (!fileIo.accessSync(dirPath)) {
        return;
      }
      fileIo.rmdirSync(dirPath);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'rmdirSync fallback for %{public}s: %{public}s', dirPath, JSON.stringify(err));
    }
  }

  extractMarkdownTitle(content: string, fallbackName: string): string {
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
    return fallbackName.replace(/\.(md|markdown)$/i, '');
  }

  private getBackupFilePath(): string {
    return `${this.filesDir}/${BACKUP_FILE_NAME}`;
  }

  private normalizeDoc(raw: Partial<DocItem>): DocItem {
    const filePath: string = raw.filePath ?? '';
    const fileName: string = raw.fileName ?? 'untitled.md';
    return {
      id: raw.id ?? `doc_${Date.now()}`,
      title: raw.title ?? fileName.replace(/\.(md|markdown)$/i, ''),
      fileName: fileName,
      relativePath: raw.relativePath ?? fileName,
      sourceType: raw.sourceType ?? 'local',
      repoId: raw.repoId ?? '',
      filePath: filePath,
      baseDir: raw.baseDir ?? this.getLocalDocsDir(),
      fileSize: raw.fileSize ?? 0,
      updatedAt: raw.updatedAt ?? Date.now(),
      lastReadAt: raw.lastReadAt ?? 0,
      scrollProgress: raw.scrollProgress ?? 0,
      isFavorite: raw.isFavorite ?? false,
      fileFormat: raw.fileFormat ?? detectFileFormat(fileName) ?? 'md',
      webdavId: raw.webdavId,
      remoteHref: raw.remoteHref,
      remoteEtag: raw.remoteEtag,
      localModified: raw.localModified ?? false,
      tags: Array.isArray(raw.tags) ? raw.tags.filter((t: string) => !ANCHOR_SLUG_TAG_RE.test(t)) : [],
      folderId: raw.folderId ?? ''
    };
  }

  private normalizeRepo(raw: Partial<RepoConfig>): RepoConfig {
    const owner: string = raw.owner ?? '';
    const repo: string = raw.repo ?? '';
    return {
      id: raw.id ?? `repo_${Date.now()}`,
      name: raw.name ?? `${owner}/${repo}`,
      owner: owner,
      repo: repo,
      branch: raw.branch ?? 'main',
      subPath: raw.subPath ?? '',
      isPrivate: raw.isPrivate ?? false,
      mirrorPrefix: raw.mirrorPrefix ?? '',
      autoSync: raw.autoSync ?? true,
      syncIntervalMinutes: raw.syncIntervalMinutes ?? 120,
      wifiOnly: raw.wifiOnly ?? true,
      lastCommitSha: raw.lastCommitSha ?? '',
      lastEtag: raw.lastEtag ?? '',
      lastSyncAt: raw.lastSyncAt ?? 0,
      docCount: raw.docCount ?? 0,
      hasUnreadUpdate: raw.hasUnreadUpdate ?? false,
      lastError: raw.lastError ?? '',
      indexMode: raw.indexMode ?? 'docs',
      provider: raw.provider ?? 'github',
      baseUrl: raw.baseUrl ?? ''
    };
  }

  private normalizeWebDav(raw: Partial<WebDavConfig>): WebDavConfig {
    return {
      id: raw.id ?? `dav_${Date.now()}`,
      name: raw.name ?? (raw.serverUrl ?? 'WebDAV 网盘'),
      serverUrl: raw.serverUrl ?? '',
      remotePath: raw.remotePath ?? '/',
      username: raw.username ?? '',
      autoSync: raw.autoSync ?? true,
      syncIntervalMinutes: raw.syncIntervalMinutes ?? 120,
      wifiOnly: raw.wifiOnly ?? true,
      indexMode: raw.indexMode ?? 'docs',
      lastSyncAt: raw.lastSyncAt ?? 0,
      docCount: raw.docCount ?? 0,
      hasUnreadUpdate: raw.hasUnreadUpdate ?? false,
      lastError: raw.lastError ?? ''
    };
  }

  private normalizeSettings(raw: Partial<ReaderSettings>): ReaderSettings {
    const defaults: ReaderSettings = createDefaultSettings();
    return {
      themeMode: raw.themeMode ?? defaults.themeMode,
      readerTheme: raw.readerTheme ?? defaults.readerTheme,
      fontSize: raw.fontSize ?? defaults.fontSize,
      lineHeight: raw.lineHeight ?? defaults.lineHeight,
      marginX: raw.marginX ?? defaults.marginX,
      globalWifiOnly: raw.globalWifiOnly ?? defaults.globalWifiOnly,
      defaultMirrorPrefix: raw.defaultMirrorPrefix ?? defaults.defaultMirrorPrefix,
      keepScreenOn: raw.keepScreenOn ?? defaults.keepScreenOn,
      orientationMode: raw.orientationMode ?? defaults.orientationMode,
      customFontFile: raw.customFontFile ?? defaults.customFontFile,
      customFontName: raw.customFontName ?? defaults.customFontName,
      codeLineNumbers: raw.codeLineNumbers ?? defaults.codeLineNumbers,
      codeAutoCollapse: raw.codeAutoCollapse ?? defaults.codeAutoCollapse,
      panguSpacing: raw.panguSpacing ?? defaults.panguSpacing,
      appLockEnabled: raw.appLockEnabled ?? defaults.appLockEnabled,
      languageMode: raw.languageMode ?? defaults.languageMode
    };
  }

  private restoreFromBackupIfNeeded(): void {
    if (!this.prefs) {
      return;
    }
    try {
      const hasDocsKey: boolean = this.prefs.hasSync(KEY_DOCS);
      const hasReposKey: boolean = this.prefs.hasSync(KEY_REPOS);
      const hasWebDavKey: boolean = this.prefs.hasSync(KEY_WEBDAV);
      if (hasDocsKey || hasReposKey || hasWebDavKey) {
        return;
      }
      const backupPath: string = this.getBackupFilePath();
      if (!fileIo.accessSync(backupPath)) {
        return;
      }
      const rawText: string = fileIo.readTextSync(backupPath);
      const payload: IndexBackupPayload = JSON.parse(rawText) as IndexBackupPayload;
      if (Array.isArray(payload.docs) && payload.docs.length > 0) {
        const docs: Array<DocItem> = payload.docs.map((d: Partial<DocItem>) => this.normalizeDoc(d));
        this.prefs.putSync(KEY_DOCS, JSON.stringify(docs));
        this.prefs.putSync(KEY_INIT, true);
      }
      if (Array.isArray(payload.repos) && payload.repos.length > 0) {
        const repos: Array<RepoConfig> = payload.repos.map((r: Partial<RepoConfig>) => this.normalizeRepo(r));
        this.prefs.putSync(KEY_REPOS, JSON.stringify(repos));
      }
      if (Array.isArray(payload.webdavs) && payload.webdavs.length > 0) {
        const davs: Array<WebDavConfig> = payload.webdavs.map((w: Partial<WebDavConfig>) => this.normalizeWebDav(w));
        this.prefs.putSync(KEY_WEBDAV, JSON.stringify(davs));
      }
      if (Array.isArray(payload.bookmarks) && payload.bookmarks.length > 0) {
        this.prefs.putSync(KEY_BOOKMARKS, JSON.stringify(payload.bookmarks));
      }
      if (Array.isArray(payload.annotations) && payload.annotations.length > 0) {
        this.prefs.putSync(KEY_ANNOTATIONS, JSON.stringify(payload.annotations));
      }
      if (Array.isArray(payload.folders) && payload.folders.length > 0) {
        this.prefs.putSync(KEY_FOLDERS, JSON.stringify(payload.folders));
      }
      if (payload.settings) {
        this.prefs.putSync(KEY_SETTINGS, JSON.stringify(this.normalizeSettings(payload.settings)));
      }
      this.prefs.putSync(KEY_SCHEMA_VERSION, SCHEMA_VERSION);
      this.prefs.flushSync();
      hilog.info(DOMAIN, TAG, 'Restored index from backup snapshot');
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'restoreFromBackupIfNeeded skipped: %{public}s', JSON.stringify(err));
    }
  }

  private writeBackupSnapshot(): void {
    if (!this.filesDir || !this.prefs) {
      return;
    }
    try {
      const snapshot: IndexBackupPayload = {
        schemaVersion: SCHEMA_VERSION,
        docs: this.getAllDocs(),
        repos: this.getRepos(),
        webdavs: this.getWebDavConfigs(),
        bookmarks: this.getBookmarks(),
        annotations: this.getAnnotations(),
        folders: this.getFolders(),
        settings: this.getSettings()
      };
      this.writeTextFile(this.getBackupFilePath(), JSON.stringify(snapshot));
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'writeBackupSnapshot failed: %{public}s', JSON.stringify(err));
    }
  }

  private seedWelcomeIfNeeded(): void {
    if (!this.prefs) {
      return;
    }
    const seeded: boolean = this.prefs.getSync(KEY_INIT, false) as boolean;
    const existingDocs: Array<DocItem> = this.getAllDocs();
    if (seeded || existingDocs.length > 0) {
      if (!seeded) {
        this.prefs.putSync(KEY_INIT, true);
        this.prefs.flushSync();
      }
      return;
    }
    const welcomeDir: string = `${this.getLocalDocsDir()}/builtin_welcome`;
    this.ensureDir(welcomeDir);
    const filePath: string = `${welcomeDir}/welcome.md`;
    this.writeTextFile(filePath, WELCOME_MARKDOWN);
    const now: number = Date.now();
    const stat: fileIo.Stat = fileIo.statSync(filePath);
    const welcomeDoc: DocItem = {
      id: 'builtin_welcome',
      title: '欢迎使用 MD云阅读',
      fileName: 'welcome.md',
      relativePath: 'welcome.md',
      sourceType: 'builtin',
      repoId: '',
      filePath: filePath,
      baseDir: welcomeDir,
      fileSize: stat.size,
      updatedAt: now,
      lastReadAt: now,
      scrollProgress: 0,
      isFavorite: true,
      fileFormat: 'md',
      tags: ['示例', '指南']
    };
    const docs: Array<DocItem> = this.getAllDocs();
    docs.unshift(welcomeDoc);
    this.saveDocsInternal(docs);
    this.prefs.putSync(KEY_INIT, true);
    this.prefs.flushSync();
  }

  writeTextFile(filePath: string, content: string): void {
    const file: fileIo.File = fileIo.openSync(filePath, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
    try {
      fileIo.writeSync(file.fd, content);
    } finally {
      fileIo.closeSync(file);
    }
  }

  readDocText(doc: DocItem): string {
    try {
      return fileIo.readTextSync(doc.filePath);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'readDocText failed %{public}s: %{public}s', doc.filePath, JSON.stringify(err));
      return '# 读取文档失败\n\n文件可能已被移除或损坏。';
    }
  }

  saveLocalDocText(docId: string, content: string): boolean {
    const docs: Array<DocItem> = this.getAllDocs();
    const idx: number = docs.findIndex((item: DocItem) => item.id === docId);
    if (idx < 0) {
      return false;
    }
    const target: DocItem = docs[idx];
    if (target.sourceType === 'github' || resolveDocFormat(target) === 'pdf') {
      return false;
    }
    this.writeTextFile(target.filePath, content);
    const stat: fileIo.Stat = fileIo.statSync(target.filePath);
    target.fileSize = stat.size;
    target.updatedAt = Date.now();
    const fmt = resolveDocFormat(target);
    target.title = extractDocTitle(fmt, target.fileName, content);
    if (fmt === 'md') {
      target.tags = extractMarkdownTags(content);
    }
    if (target.sourceType === 'webdav') {
      target.localModified = true;
    }
    docs[idx] = target;
    this.saveDocsInternal(docs);
    this.bumpDataRevision();
    return true;
  }

  getAllDocs(): Array<DocItem> {
    if (!this.prefs) {
      return [];
    }
    const raw: string = this.prefs.getSync(KEY_DOCS, '[]') as string;
    try {
      const parsed: Array<Partial<DocItem>> = JSON.parse(raw) as Array<Partial<DocItem>>;
      return Array.isArray(parsed) ? parsed.map((d: Partial<DocItem>) => this.normalizeDoc(d)) : [];
    } catch {
      return [];
    }
  }

  getAllShelfDocs(): Array<DocItem> {
    return this.getAllDocs()
      .sort((a: DocItem, b: DocItem) => Math.max(b.lastReadAt, b.updatedAt) - Math.max(a.lastReadAt, a.updatedAt));
  }

  getCloudDocs(): Array<DocItem> {
    return this.getAllDocs()
      .filter((d: DocItem) => d.sourceType === 'github' || d.sourceType === 'webdav')
      .sort((a: DocItem, b: DocItem) => Math.max(b.lastReadAt, b.updatedAt) - Math.max(a.lastReadAt, a.updatedAt));
  }

  getLocalDocs(): Array<DocItem> {
    return this.getAllDocs()
      .filter((d: DocItem) => d.sourceType === 'local' || d.sourceType === 'builtin')
      .sort((a: DocItem, b: DocItem) => b.updatedAt - a.updatedAt);
  }

  getRepoDocs(repoId: string): Array<DocItem> {
    return this.getAllDocs()
      .filter((d: DocItem) => d.sourceType === 'github' && d.repoId === repoId)
      .sort((a: DocItem, b: DocItem) => a.relativePath.localeCompare(b.relativePath));
  }

  getWebDavDocs(webdavId: string): Array<DocItem> {
    return this.getAllDocs()
      .filter((d: DocItem) => d.sourceType === 'webdav' && d.webdavId === webdavId)
      .sort((a: DocItem, b: DocItem) => a.relativePath.localeCompare(b.relativePath));
  }

  getDocById(docId: string): DocItem | undefined {
    return this.getAllDocs().find((d: DocItem) => d.id === docId);
  }

  findDocByRelativePath(baseDir: string, relPath: string): DocItem | undefined {
    const cleaned: string = relPath.replace(/^\/+/, '');
    return this.getAllDocs().find((d: DocItem) => d.baseDir === baseDir && d.relativePath === cleaned);
  }

  getRecentDocs(): Array<DocItem> {
    return this.getAllDocs()
      .filter((d: DocItem) => d.lastReadAt > 0)
      .sort((a: DocItem, b: DocItem) => b.lastReadAt - a.lastReadAt);
  }

  getFavoriteDocs(): Array<DocItem> {
    return this.getAllDocs()
      .filter((d: DocItem) => d.isFavorite)
      .sort((a: DocItem, b: DocItem) => b.updatedAt - a.updatedAt);
  }

  searchFullText(keyword: string, maxResults: number = 60): Array<FullTextSearchHit> {
    const kw: string = keyword.trim().toLowerCase();
    if (kw.length === 0) {
      return [];
    }
    const docs: Array<DocItem> = this.getAllDocs();
    const ranked: Array<RankedSearchHit> = [];
    for (let i = 0; i < docs.length; i++) {
      const doc: DocItem = docs[i];
      const titleMatch: boolean = doc.title.toLowerCase().includes(kw) || doc.relativePath.toLowerCase().includes(kw);
      let matchCount: number = 0;
      let firstPos: number = -1;
      let content: string = '';

      const fmt = resolveDocFormat(doc);
      const maxScanBytes: number = fmt === 'svg' ? 1024 * 1024 : 2 * 1024 * 1024;
      if (fmt !== 'pdf' && doc.fileSize <= maxScanBytes) {
        try {
          content = fileIo.readTextSync(doc.filePath);
          const lowerContent: string = content.toLowerCase();
          let searchFrom: number = 0;
          while (matchCount < 999) {
            const idx: number = lowerContent.indexOf(kw, searchFrom);
            if (idx < 0) {
              break;
            }
            if (firstPos < 0) {
              firstPos = idx;
            }
            matchCount += 1;
            searchFrom = idx + kw.length;
          }
        } catch {
          // ignore unreadable files during scan
        }
      }

      if (matchCount === 0 && !titleMatch) {
        continue;
      }

      let snippet: string = doc.relativePath;
      if (firstPos >= 0 && content.length > 0) {
        const startIdx: number = Math.max(0, firstPos - 24);
        const endIdx: number = Math.min(content.length, firstPos + kw.length + 60);
        const sliceText: string = content.slice(startIdx, endIdx).replace(/\s+/g, ' ').trim();
        const prefix: string = startIdx > 0 ? '...' : '';
        const suffix: string = endIdx < content.length ? '...' : '';
        snippet = `${prefix}${sliceText}${suffix}`;
      }

      ranked.push({
        hit: {
          doc: doc,
          snippet: snippet,
          matchCount: matchCount
        },
        titleMatched: titleMatch
      });
    }

    ranked.sort((a: RankedSearchHit, b: RankedSearchHit) => {
      const aTitle: number = a.titleMatched ? 1 : 0;
      const bTitle: number = b.titleMatched ? 1 : 0;
      if (aTitle !== bTitle) {
        return bTitle - aTitle;
      }
      if (a.hit.matchCount !== b.hit.matchCount) {
        return b.hit.matchCount - a.hit.matchCount;
      }
      return b.hit.doc.updatedAt - a.hit.doc.updatedAt;
    });

    const limit: number = Math.min(ranked.length, Math.max(1, maxResults));
    const result: Array<FullTextSearchHit> = [];
    for (let i = 0; i < limit; i++) {
      result.push(ranked[i].hit);
    }
    return result;
  }

  addLocalDocs(newDocs: Array<DocItem>): void {
    if (newDocs.length === 0) {
      return;
    }
    const docs: Array<DocItem> = this.getAllDocs();
    for (let i = newDocs.length - 1; i >= 0; i--) {
      docs.unshift(newDocs[i]);
    }
    this.saveDocsInternal(docs);
    this.bumpDataRevision();
  }

  createLocalDoc(rawTitle: string, initialContent?: string): DocItem {
    const trimmed: string = rawTitle.trim();
    const title: string = trimmed.length > 0 ? trimmed : '未命名文档';
    const cleanedBase: string = title.replace(/[/\\:*?"<>|\r\n]+/g, '_').trim().slice(0, 50);
    const safeBase: string = cleanedBase.length > 0 ? cleanedBase : 'note';
    const lowerBase: string = safeBase.toLowerCase();
    const fileName: string = (lowerBase.endsWith('.md') || lowerBase.endsWith('.markdown'))
      ? safeBase
      : `${safeBase}.md`;

    const ts: number = Date.now();
    const docDir: string = `${this.getLocalDocsDir()}/note_${ts}`;
    this.ensureDir(docDir);
    const filePath: string = `${docDir}/${fileName}`;
    const body: string = initialContent !== undefined && initialContent.length > 0
      ? initialContent
      : `# ${title}\n\n`;
    this.writeTextFile(filePath, body);
    const stat: fileIo.Stat = fileIo.statSync(filePath);
    const doc: DocItem = {
      id: `note_${ts}`,
      title: this.extractMarkdownTitle(body, fileName),
      fileName: fileName,
      relativePath: fileName,
      sourceType: 'local',
      repoId: '',
      filePath: filePath,
      baseDir: docDir,
      fileSize: stat.size,
      updatedAt: ts,
      lastReadAt: ts,
      scrollProgress: 0,
      isFavorite: false,
      fileFormat: 'md',
      tags: extractMarkdownTags(body),
      folderId: ''
    };
    this.addLocalDocs([doc]);
    return doc;
  }

  deleteLocalDoc(docId: string): void {
    const docs: Array<DocItem> = this.getAllDocs();
    const target: DocItem | undefined = docs.find((d: DocItem) => d.id === docId);
    if (!target || target.sourceType === 'github') {
      return;
    }
    try {
      if (fileIo.accessSync(target.filePath)) {
        fileIo.unlinkSync(target.filePath);
      }
    } catch {
      // ignore unlink failure
    }
    const remaining: Array<DocItem> = docs.filter((d: DocItem) => d.id !== docId);
    // Clean parent folder only if no other doc uses the same baseDir
    const stillUsesBase: boolean = remaining.some((d: DocItem) => d.baseDir === target.baseDir);
    if (!stillUsesBase && target.baseDir.startsWith(this.getLocalDocsDir())) {
      this.removeDirRecursive(target.baseDir);
    }
    this.saveDocsInternal(remaining);
    this.bumpDataRevision();
  }

  toggleFavorite(docId: string): boolean {
    const docs: Array<DocItem> = this.getAllDocs();
    const idx: number = docs.findIndex((d: DocItem) => d.id === docId);
    if (idx < 0) {
      return false;
    }
    docs[idx].isFavorite = !docs[idx].isFavorite;
    const nextState: boolean = docs[idx].isFavorite;
    this.saveDocsInternal(docs);
    this.bumpDataRevision();
    return nextState;
  }

  updateReadProgress(docId: string, ratio: number): void {
    const docs: Array<DocItem> = this.getAllDocs();
    const idx: number = docs.findIndex((d: DocItem) => d.id === docId);
    if (idx < 0) {
      return;
    }
    const clamped: number = Math.max(0, Math.min(1, ratio));
    docs[idx].scrollProgress = clamped;
    docs[idx].lastReadAt = Date.now();
    this.saveDocsInternal(docs);
    this.bumpDataRevision();
  }

  getRepos(): Array<RepoConfig> {
    if (!this.prefs) {
      return [];
    }
    const raw: string = this.prefs.getSync(KEY_REPOS, '[]') as string;
    try {
      const parsed: Array<Partial<RepoConfig>> = JSON.parse(raw) as Array<Partial<RepoConfig>>;
      return Array.isArray(parsed) ? parsed.map((r: Partial<RepoConfig>) => this.normalizeRepo(r)) : [];
    } catch {
      return [];
    }
  }

  getRepoById(repoId: string): RepoConfig | undefined {
    return this.getRepos().find((r: RepoConfig) => r.id === repoId);
  }

  saveRepo(repo: RepoConfig): void {
    const repos: Array<RepoConfig> = this.getRepos();
    const idx: number = repos.findIndex((r: RepoConfig) => r.id === repo.id);
    if (idx >= 0) {
      repos[idx] = repo;
    } else {
      repos.unshift(repo);
    }
    this.saveReposInternal(repos);
    this.bumpDataRevision();
  }

  deleteRepo(repoId: string): void {
    const repos: Array<RepoConfig> = this.getRepos().filter((r: RepoConfig) => r.id !== repoId);
    this.saveReposInternal(repos);
    const docs: Array<DocItem> = this.getAllDocs().filter((d: DocItem) => d.repoId !== repoId);
    this.saveDocsInternal(docs);
    this.removeDirRecursive(`${this.getReposDir()}/${repoId}`);
    this.bumpDataRevision();
  }

  markRepoRead(repoId: string): void {
    const repos: Array<RepoConfig> = this.getRepos();
    const idx: number = repos.findIndex((r: RepoConfig) => r.id === repoId);
    if (idx >= 0 && repos[idx].hasUnreadUpdate) {
      repos[idx].hasUnreadUpdate = false;
      this.saveReposInternal(repos);
      this.bumpDataRevision();
    }
  }

  replaceRepoDocs(repoId: string, newDocs: Array<DocItem>): void {
    const existing: Array<DocItem> = this.getAllDocs();
    const oldMap: Map<string, DocItem> = new Map<string, DocItem>();
    const kept: Array<DocItem> = [];
    for (let i = 0; i < existing.length; i++) {
      const item: DocItem = existing[i];
      if (item.sourceType === 'github' && item.repoId === repoId) {
        oldMap.set(item.relativePath, item);
      } else {
        kept.push(item);
      }
    }
    for (let i = 0; i < newDocs.length; i++) {
      const doc: DocItem = newDocs[i];
      const prev: DocItem | undefined = oldMap.get(doc.relativePath);
      if (prev) {
        doc.isFavorite = prev.isFavorite;
        doc.scrollProgress = prev.scrollProgress;
        doc.lastReadAt = prev.lastReadAt;
      }
      kept.push(doc);
    }
    this.saveDocsInternal(kept);
    this.bumpDataRevision();
  }

  getWebDavConfigs(): Array<WebDavConfig> {
    if (!this.prefs) {
      return [];
    }
    const raw: string = this.prefs.getSync(KEY_WEBDAV, '[]') as string;
    try {
      const parsed: Array<Partial<WebDavConfig>> = JSON.parse(raw) as Array<Partial<WebDavConfig>>;
      return Array.isArray(parsed) ? parsed.map((w: Partial<WebDavConfig>) => this.normalizeWebDav(w)) : [];
    } catch {
      return [];
    }
  }

  getWebDavById(webdavId: string): WebDavConfig | undefined {
    return this.getWebDavConfigs().find((w: WebDavConfig) => w.id === webdavId);
  }

  saveWebDavConfig(cfg: WebDavConfig): void {
    const list: Array<WebDavConfig> = this.getWebDavConfigs();
    const idx: number = list.findIndex((w: WebDavConfig) => w.id === cfg.id);
    if (idx >= 0) {
      list[idx] = cfg;
    } else {
      list.unshift(cfg);
    }
    this.saveWebDavInternal(list);
    this.bumpDataRevision();
  }

  deleteWebDavConfig(webdavId: string): void {
    const list: Array<WebDavConfig> = this.getWebDavConfigs().filter((w: WebDavConfig) => w.id !== webdavId);
    this.saveWebDavInternal(list);
    const docs: Array<DocItem> = this.getAllDocs().filter((d: DocItem) => d.webdavId !== webdavId);
    this.saveDocsInternal(docs);
    this.removeDirRecursive(`${this.getWebDavDir()}/${webdavId}`);
    this.bumpDataRevision();
  }

  markWebDavRead(webdavId: string): void {
    const list: Array<WebDavConfig> = this.getWebDavConfigs();
    const idx: number = list.findIndex((w: WebDavConfig) => w.id === webdavId);
    if (idx >= 0 && list[idx].hasUnreadUpdate) {
      list[idx].hasUnreadUpdate = false;
      this.saveWebDavInternal(list);
      this.bumpDataRevision();
    }
  }

  replaceWebDavDocs(webdavId: string, newDocs: Array<DocItem>): void {
    const existing: Array<DocItem> = this.getAllDocs();
    const oldMap: Map<string, DocItem> = new Map<string, DocItem>();
    const kept: Array<DocItem> = [];
    for (let i = 0; i < existing.length; i++) {
      const item: DocItem = existing[i];
      if (item.sourceType === 'webdav' && item.webdavId === webdavId) {
        oldMap.set(item.relativePath, item);
      } else {
        kept.push(item);
      }
    }
    for (let i = 0; i < newDocs.length; i++) {
      const doc: DocItem = newDocs[i];
      const prev: DocItem | undefined = oldMap.get(doc.relativePath);
      if (prev) {
        doc.isFavorite = prev.isFavorite;
        doc.scrollProgress = prev.scrollProgress;
        doc.lastReadAt = prev.lastReadAt;
      }
      kept.push(doc);
    }
    this.saveDocsInternal(kept);
    this.bumpDataRevision();
  }

  updateDocSyncMeta(docId: string, etag: string, localModified: boolean): void {
    const docs: Array<DocItem> = this.getAllDocs();
    const idx: number = docs.findIndex((d: DocItem) => d.id === docId);
    if (idx < 0) {
      return;
    }
    docs[idx].remoteEtag = etag;
    docs[idx].localModified = localModified;
    docs[idx].updatedAt = Date.now();
    this.saveDocsInternal(docs);
    this.bumpDataRevision();
  }

  importBackupSnapshot(
    restoredLocalDocs: Array<DocItem>,
    restoredRepos: Array<RepoConfig>,
    restoredWebDavs: Array<WebDavConfig>,
    restoredSettings?: Partial<ReaderSettings>,
    restoredBookmarks?: Array<DocBookmark>,
    restoredAnnotations?: Array<DocAnnotation>,
    restoredFolders?: Array<ShelfFolder>
  ): number {
    const currentDocs: Array<DocItem> = this.getAllDocs();
    const docIdSet: Set<string> = new Set<string>();
    const mergedDocs: Array<DocItem> = [];
    for (let i = 0; i < restoredLocalDocs.length; i++) {
      const normalized: DocItem = this.normalizeDoc(restoredLocalDocs[i]);
      docIdSet.add(normalized.id);
      mergedDocs.push(normalized);
    }
    for (let i = 0; i < currentDocs.length; i++) {
      if (!docIdSet.has(currentDocs[i].id)) {
        mergedDocs.push(currentDocs[i]);
      }
    }
    this.saveDocsInternal(mergedDocs);

    const curRepos: Array<RepoConfig> = this.getRepos();
    const repoIds: Set<string> = new Set<string>(curRepos.map((r: RepoConfig) => r.id));
    for (let i = 0; i < restoredRepos.length; i++) {
      const norm: RepoConfig = this.normalizeRepo(restoredRepos[i]);
      if (!repoIds.has(norm.id)) {
        curRepos.push(norm);
        repoIds.add(norm.id);
      }
    }
    this.saveReposInternal(curRepos);

    const curDavs: Array<WebDavConfig> = this.getWebDavConfigs();
    const davIds: Set<string> = new Set<string>(curDavs.map((w: WebDavConfig) => w.id));
    for (let i = 0; i < restoredWebDavs.length; i++) {
      const norm: WebDavConfig = this.normalizeWebDav(restoredWebDavs[i]);
      if (!davIds.has(norm.id)) {
        curDavs.push(norm);
        davIds.add(norm.id);
      }
    }
    this.saveWebDavInternal(curDavs);

    if (restoredBookmarks && restoredBookmarks.length > 0 && this.prefs) {
      const curBms: Array<DocBookmark> = this.getBookmarks();
      const bmIds: Set<string> = new Set<string>(curBms.map((b: DocBookmark) => b.id));
      for (let i = 0; i < restoredBookmarks.length; i++) {
        if (!bmIds.has(restoredBookmarks[i].id)) {
          curBms.push(restoredBookmarks[i]);
          bmIds.add(restoredBookmarks[i].id);
        }
      }
      this.prefs.putSync(KEY_BOOKMARKS, JSON.stringify(curBms));
      this.prefs.flushSync();
    }
    if (restoredAnnotations && restoredAnnotations.length > 0 && this.prefs) {
      const curAnns: Array<DocAnnotation> = this.getAnnotations();
      const annIds: Set<string> = new Set<string>(curAnns.map((a: DocAnnotation) => a.id));
      for (let i = 0; i < restoredAnnotations.length; i++) {
        if (!annIds.has(restoredAnnotations[i].id)) {
          curAnns.push(restoredAnnotations[i]);
          annIds.add(restoredAnnotations[i].id);
        }
      }
      this.prefs.putSync(KEY_ANNOTATIONS, JSON.stringify(curAnns));
      this.prefs.flushSync();
    }
    if (restoredFolders && restoredFolders.length > 0 && this.prefs) {
      const curFolders: Array<ShelfFolder> = this.getFolders();
      const fIds: Set<string> = new Set<string>(curFolders.map((f: ShelfFolder) => f.id));
      for (let i = 0; i < restoredFolders.length; i++) {
        if (!fIds.has(restoredFolders[i].id)) {
          curFolders.push(restoredFolders[i]);
          fIds.add(restoredFolders[i].id);
        }
      }
      this.prefs.putSync(KEY_FOLDERS, JSON.stringify(curFolders));
      this.prefs.flushSync();
    }

    if (restoredSettings && this.prefs) {
      const normalized: ReaderSettings = this.normalizeSettings(restoredSettings);
      // Avoid locking out a target device that may not have biometrics enrolled.
      normalized.appLockEnabled = false;
      this.prefs.putSync(KEY_SETTINGS, JSON.stringify(normalized));
      this.prefs.flushSync();
      this.writeBackupSnapshot();
    }
    this.bumpDataRevision();
    return restoredLocalDocs.length;
  }

  getBookmarks(docId?: string): Array<DocBookmark> {
    if (!this.prefs) {
      return [];
    }
    const raw: string = this.prefs.getSync(KEY_BOOKMARKS, '[]') as string;
    try {
      const parsed: Array<DocBookmark> = JSON.parse(raw) as Array<DocBookmark>;
      const list: Array<DocBookmark> = Array.isArray(parsed) ? parsed : [];
      if (docId !== undefined && docId.length > 0) {
        return list.filter((b: DocBookmark) => b.docId === docId).sort((a: DocBookmark, b: DocBookmark) => b.createdAt - a.createdAt);
      }
      return list.sort((a: DocBookmark, b: DocBookmark) => b.createdAt - a.createdAt);
    } catch {
      return [];
    }
  }

  addBookmark(bm: DocBookmark): void {
    if (!this.prefs) {
      return;
    }
    const list: Array<DocBookmark> = this.getBookmarks();
    list.unshift(bm);
    this.prefs.putSync(KEY_BOOKMARKS, JSON.stringify(list));
    this.prefs.flushSync();
    this.writeBackupSnapshot();
    this.bumpDataRevision();
  }

  deleteBookmark(id: string): void {
    if (!this.prefs) {
      return;
    }
    const list: Array<DocBookmark> = this.getBookmarks().filter((b: DocBookmark) => b.id !== id);
    this.prefs.putSync(KEY_BOOKMARKS, JSON.stringify(list));
    this.prefs.flushSync();
    this.writeBackupSnapshot();
    this.bumpDataRevision();
  }

  getAnnotations(docId?: string): Array<DocAnnotation> {
    if (!this.prefs) {
      return [];
    }
    const raw: string = this.prefs.getSync(KEY_ANNOTATIONS, '[]') as string;
    try {
      const parsed: Array<DocAnnotation> = JSON.parse(raw) as Array<DocAnnotation>;
      const list: Array<DocAnnotation> = Array.isArray(parsed) ? parsed : [];
      if (docId !== undefined && docId.length > 0) {
        return list.filter((a: DocAnnotation) => a.docId === docId).sort((a: DocAnnotation, b: DocAnnotation) => b.createdAt - a.createdAt);
      }
      return list.sort((a: DocAnnotation, b: DocAnnotation) => b.createdAt - a.createdAt);
    } catch {
      return [];
    }
  }

  addAnnotation(ann: DocAnnotation): void {
    if (!this.prefs) {
      return;
    }
    const list: Array<DocAnnotation> = this.getAnnotations();
    list.unshift(ann);
    this.prefs.putSync(KEY_ANNOTATIONS, JSON.stringify(list));
    this.prefs.flushSync();
    this.writeBackupSnapshot();
    this.bumpDataRevision();
  }

  updateAnnotationNote(id: string, note: string, color?: AnnotationColor): void {
    if (!this.prefs) {
      return;
    }
    const list: Array<DocAnnotation> = this.getAnnotations();
    const idx: number = list.findIndex((a: DocAnnotation) => a.id === id);
    if (idx < 0) {
      return;
    }
    list[idx].note = note;
    if (color !== undefined) {
      list[idx].color = color;
    }
    this.prefs.putSync(KEY_ANNOTATIONS, JSON.stringify(list));
    this.prefs.flushSync();
    this.writeBackupSnapshot();
    this.bumpDataRevision();
  }

  deleteAnnotation(id: string): void {
    if (!this.prefs) {
      return;
    }
    const list: Array<DocAnnotation> = this.getAnnotations().filter((a: DocAnnotation) => a.id !== id);
    this.prefs.putSync(KEY_ANNOTATIONS, JSON.stringify(list));
    this.prefs.flushSync();
    this.writeBackupSnapshot();
    this.bumpDataRevision();
  }

  getFolders(): Array<ShelfFolder> {
    if (!this.prefs) {
      return [];
    }
    const raw: string = this.prefs.getSync(KEY_FOLDERS, '[]') as string;
    try {
      const parsed: Array<ShelfFolder> = JSON.parse(raw) as Array<ShelfFolder>;
      return Array.isArray(parsed) ? parsed : [];
    } catch {
      return [];
    }
  }

  createFolder(rawName: string): ShelfFolder {
    const clean: string = rawName.trim().slice(0, 24);
    const folder: ShelfFolder = {
      id: `fld_${Date.now()}`,
      name: clean.length > 0 ? clean : '新分组',
      createdAt: Date.now()
    };
    if (!this.prefs) {
      return folder;
    }
    const list: Array<ShelfFolder> = this.getFolders();
    list.push(folder);
    this.prefs.putSync(KEY_FOLDERS, JSON.stringify(list));
    this.prefs.flushSync();
    this.writeBackupSnapshot();
    this.bumpDataRevision();
    return folder;
  }

  deleteFolder(folderId: string): void {
    if (!this.prefs) {
      return;
    }
    const list: Array<ShelfFolder> = this.getFolders().filter((f: ShelfFolder) => f.id !== folderId);
    this.prefs.putSync(KEY_FOLDERS, JSON.stringify(list));
    const docs: Array<DocItem> = this.getAllDocs();
    for (let i = 0; i < docs.length; i++) {
      if (docs[i].folderId === folderId) {
        docs[i].folderId = '';
      }
    }
    this.prefs.putSync(KEY_DOCS, JSON.stringify(docs));
    this.prefs.flushSync();
    this.writeBackupSnapshot();
    this.bumpDataRevision();
  }

  assignDocFolder(docId: string, folderId: string): void {
    const docs: Array<DocItem> = this.getAllDocs();
    const idx: number = docs.findIndex((d: DocItem) => d.id === docId);
    if (idx < 0) {
      return;
    }
    docs[idx].folderId = folderId;
    this.saveDocsInternal(docs);
    this.bumpDataRevision();
  }

  getAllTags(): Array<string> {
    const docs: Array<DocItem> = this.getAllDocs();
    const tagSet: Set<string> = new Set<string>();
    const out: Array<string> = [];
    for (let i = 0; i < docs.length; i++) {
      const tags: Array<string> | undefined = docs[i].tags;
      if (tags && tags.length > 0) {
        for (let j = 0; j < tags.length; j++) {
          const t: string = tags[j];
          // Filter anchor slugs like #1-our-philosophy or #31-步骤一-xxx already cached from older repo syncs
          if (ANCHOR_SLUG_TAG_RE.test(t)) {
            continue;
          }
          const key: string = t.toLowerCase();
          if (!tagSet.has(key)) {
            tagSet.add(key);
            out.push(t);
          }
        }
      }
    }
    return out.sort((a: string, b: string) => a.localeCompare(b));
  }

  findDocByWikiTarget(rawTarget: string): DocItem | undefined {
    const target: string = rawTarget.trim();
    if (target.length === 0) {
      return undefined;
    }
    const lower: string = target.toLowerCase();
    const lowerNoExt: string = lower.replace(/\.(md|markdown)$/i, '');
    const docs: Array<DocItem> = this.getAllDocs();
    // 1. Exact title
    for (let i = 0; i < docs.length; i++) {
      if (docs[i].title === target) return docs[i];
    }
    // 2. Case-insensitive title or filename without ext
    for (let i = 0; i < docs.length; i++) {
      const d: DocItem = docs[i];
      const nameNoExt: string = d.fileName.toLowerCase().replace(/\.(md|markdown)$/i, '');
      if (d.title.toLowerCase() === lower || nameNoExt === lowerNoExt || d.fileName.toLowerCase() === lower) {
        return d;
      }
    }
    // 3. Relative path suffix match
    for (let i = 0; i < docs.length; i++) {
      const relLower: string = docs[i].relativePath.toLowerCase().replace(/\.(md|markdown)$/i, '');
      if (relLower === lowerNoExt || relLower.endsWith(`/${lowerNoExt}`)) {
        return docs[i];
      }
    }
    return undefined;
  }

  findBacklinks(targetDoc: DocItem): Array<DocItem> {
    const titleLower: string = targetDoc.title.toLowerCase();
    const nameNoExtLower: string = targetDoc.fileName.toLowerCase().replace(/\.(md|markdown)$/i, '');
    const docs: Array<DocItem> = this.getAllDocs();
    const hits: Array<DocItem> = [];
    for (let i = 0; i < docs.length; i++) {
      const d: DocItem = docs[i];
      if (d.id === targetDoc.id || resolveDocFormat(d) !== 'md' || d.fileSize > 512 * 1024) {
        continue;
      }
      try {
        const text: string = fileIo.readTextSync(d.filePath);
        const re: RegExp = /\[\[([^\]|#]+)(?:[|#][^\]]*)?\]\]/g;
        let m: RegExpExecArray | null = re.exec(text);
        while (m !== null) {
          const refLower: string = m[1].trim().toLowerCase().replace(/\.(md|markdown)$/i, '');
          if (refLower === titleLower || refLower === nameNoExtLower) {
            hits.push(d);
            break;
          }
          m = re.exec(text);
        }
      } catch {
        // ignore unreadable doc
      }
    }
    return hits;
  }

  getSettings(): ReaderSettings {
    const defaults: ReaderSettings = createDefaultSettings();
    if (!this.prefs) {
      return defaults;
    }
    const raw: string = this.prefs.getSync(KEY_SETTINGS, '') as string;
    if (!raw) {
      return defaults;
    }
    try {
      const parsed: Partial<ReaderSettings> = JSON.parse(raw) as Partial<ReaderSettings>;
      return this.normalizeSettings(parsed);
    } catch {
      return defaults;
    }
  }

  saveSettings(settings: ReaderSettings): void {
    if (!this.prefs) {
      return;
    }
    this.prefs.putSync(KEY_SETTINGS, JSON.stringify(settings));
    this.prefs.flushSync();
    this.writeBackupSnapshot();
    this.bumpDataRevision();
  }

  getFormIds(): Array<string> {
    if (!this.prefs) {
      return [];
    }
    const raw: string = this.prefs.getSync(KEY_FORM_IDS, '[]') as string;
    try {
      const parsed: Array<string> = JSON.parse(raw) as Array<string>;
      return Array.isArray(parsed) ? parsed.filter((id: string) => typeof id === 'string' && id.length > 0) : [];
    } catch {
      return [];
    }
  }

  addFormId(formId: string): void {
    if (!this.prefs || formId.length === 0) {
      return;
    }
    const ids: Array<string> = this.getFormIds();
    if (ids.indexOf(formId) >= 0) {
      return;
    }
    ids.push(formId);
    this.prefs.putSync(KEY_FORM_IDS, JSON.stringify(ids));
    this.prefs.flushSync();
  }

  removeFormId(formId: string): void {
    if (!this.prefs || formId.length === 0) {
      return;
    }
    const ids: Array<string> = this.getFormIds().filter((id: string) => id !== formId);
    this.prefs.putSync(KEY_FORM_IDS, JSON.stringify(ids));
    this.prefs.flushSync();
  }

  buildWidgetPayload(): WidgetCardPayload {
    const picked: Array<DocItem> = [];
    const seen: Set<string> = new Set<string>();
    const recent: Array<DocItem> = this.getRecentDocs();
    for (let i = 0; i < recent.length && picked.length < 3; i++) {
      if (!seen.has(recent[i].id)) {
        seen.add(recent[i].id);
        picked.push(recent[i]);
      }
    }
    if (picked.length < 3) {
      const all: Array<DocItem> = this.getAllShelfDocs();
      for (let i = 0; i < all.length && picked.length < 3; i++) {
        if (!seen.has(all[i].id)) {
          seen.add(all[i].id);
          picked.push(all[i]);
        }
      }
    }
    const formatMeta = (doc: DocItem): string => {
      const badge: string = getFormatBadgeLabel(resolveDocFormat(doc), doc.fileName);
      const prog: string = doc.scrollProgress > 0.01
        ? Lf('已读 {0}%', [String(Math.round(doc.scrollProgress * 100))])
        : L('未读');
      return `${badge} · ${prog}`;
    };
    return {
      count: picked.length,
      item0Id: picked.length > 0 ? picked[0].id : '',
      item0Title: picked.length > 0 ? picked[0].title : '',
      item0Meta: picked.length > 0 ? formatMeta(picked[0]) : '',
      item1Id: picked.length > 1 ? picked[1].id : '',
      item1Title: picked.length > 1 ? picked[1].title : '',
      item1Meta: picked.length > 1 ? formatMeta(picked[1]) : '',
      item2Id: picked.length > 2 ? picked[2].id : '',
      item2Title: picked.length > 2 ? picked[2].title : '',
      item2Meta: picked.length > 2 ? formatMeta(picked[2]) : '',
      appTitle: L('MD云阅读'),
      newBtn: L('+ 新建'),
      emptyTitle: L('暂无最近文档'),
      emptyDesc: L('点击打开书架开始阅读'),
      isRtl: isRtlLang()
    };
  }

  getStorageStats(): StorageStats {
    const docs: Array<DocItem> = this.getAllDocs();
    const repos: Array<RepoConfig> = this.getRepos();
    const webdavs: Array<WebDavConfig> = this.getWebDavConfigs();
    const localSize: number = this.computeDirSize(this.getLocalDocsDir());
    const repoSize: number = this.computeDirSize(this.getReposDir());
    const webdavSize: number = this.computeDirSize(this.getWebDavDir());
    const fontSizeBytes: number = this.computeDirSize(this.getFontsDir());
    const tmpSize: number = this.computeDirSize(this.getTmpDir());
    return {
      docCount: docs.length,
      repoCount: repos.length + webdavs.length,
      totalBytes: localSize + repoSize + webdavSize + fontSizeBytes + tmpSize,
      tmpBytes: tmpSize
    };
  }

  clearTempCache(): void {
    this.removeDirRecursive(this.getTmpDir());
    this.ensureDir(this.getTmpDir());
    this.bumpDataRevision();
  }

  private computeDirSize(dirPath: string): number {
    let total: number = 0;
    try {
      if (!fileIo.accessSync(dirPath)) {
        return 0;
      }
      const names: Array<string> = fileIo.listFileSync(dirPath);
      for (let i = 0; i < names.length; i++) {
        const full: string = `${dirPath}/${names[i]}`;
        const st: fileIo.Stat = fileIo.statSync(full);
        if (st.isDirectory()) {
          total += this.computeDirSize(full);
        } else {
          total += st.size;
        }
      }
    } catch {
      return total;
    }
    return total;
  }

  private saveDocsInternal(docs: Array<DocItem>): void {
    if (!this.prefs) {
      return;
    }
    this.prefs.putSync(KEY_DOCS, JSON.stringify(docs));
    this.prefs.flushSync();
    this.writeBackupSnapshot();
  }

  private saveReposInternal(repos: Array<RepoConfig>): void {
    if (!this.prefs) {
      return;
    }
    this.prefs.putSync(KEY_REPOS, JSON.stringify(repos));
    this.prefs.flushSync();
    this.writeBackupSnapshot();
  }

  private saveWebDavInternal(list: Array<WebDavConfig>): void {
    if (!this.prefs) {
      return;
    }
    this.prefs.putSync(KEY_WEBDAV, JSON.stringify(list));
    this.prefs.flushSync();
    this.writeBackupSnapshot();
  }

  private bumpDataRevision(): void {
    const current: number = AppStorage.get<number>('dataRevision') ?? 0;
    AppStorage.setOrCreate('dataRevision', current + 1);
  }
}
