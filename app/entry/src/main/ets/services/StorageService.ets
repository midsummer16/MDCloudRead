import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { taskpool, util } from '@kit.ArkTS';
import { deviceInfo } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { i18n } from '@kit.LocalizationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AnnotationColor,
  DocAnnotation,
  DocBookmark,
  DocFileFormat,
  DocItem,
  FullTextSearchHit,
  getAccentPreset,
  ReaderSettings,
  RepoConfig,
  ShelfFolder,
  StorageStats,
  WebDavConfig,
  WidgetCardPayload
} from '../models/Models';
import { computeDirsSizeConcurrent, scanFullTextConcurrent } from './BackgroundTasks';
import { detectFileFormat, extractDocTitle, extractMarkdownTags, getFormatBadgeLabel, resolveDocFormat } from './FileFormatUtil';
import { isRtlLang, L, Lf } from './I18n';
import { isSafeEntityId, sanitizeEntityId } from './SecurityUtil';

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
const KEY_FORM_DIMS: string = 'widget_form_dims';
const KEY_INIT: string = 'builtin_seeded_v1';
const KEY_WELCOME_VERSION: string = 'builtin_welcome_ver';
const WELCOME_DOC_VERSION: number = 3;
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

const WELCOME_MARKDOWN: string = `---
title: 欢迎使用 MD云阅读
version: "1.12.0"
tags: [指南, 示例, 测试]
---

# 欢迎使用 MD云阅读

> [!NOTE]
> 本文既是 **MD云阅读** 全功能指南，也是一份完整的 **渲染与编辑测试文档**。你可以直接浏览下方全部语法效果，或点击右上角 **编辑** 在文末「编辑测试沙箱」体验实时分屏与快捷格式工具。

> [!TIP]
> 鸿蒙本地优先架构：所有文档、书签、四色批注、分组与偏好均保存在设备沙箱中；升级采用原地覆盖安装，数据完整保留。

> [!IMPORTANT]
> 云同步（Git 仓库 / WebDAV）与网页剪藏仅在你的设备与你配置的目标地址之间直连，不经过任何第三方中转服务器；私有凭据由 \`AssetStoreKit\` 加密托管。

> [!WARNING]
> 本版本已移除自定义首启隐私弹窗（符合应用市场托管规范），你随时可在 **设置 → 隐私与安全 → 隐私声明** 查看完整说明。

> [!CAUTION]
> 整库 \`.zip\` 备份为安全考虑会自动剔除 Git PAT 令牌与 WebDAV 密码；恢复备份至新设备后请重新填写凭据。

---

## 核心能力速览

- [x] **多格式离线阅读**：Markdown、独立 SVG 矢量图、原生 PDF（加密解锁 / 目录 / 双页）、代码 / JSON 折叠树、TXT / LOG、CSV / TSV 表格及离线 HTML
- [x] **统一书架与云端同步**：**GitHub / Gitee / GitLab / Gitea** 增量拉取（默认分支自动探测 + 目录树）与 **WebDAV**（坚果云 / Alist / NAS / Nextcloud）双向回推与冲突副本保护
- [x] **知识库与创作**：全格式书签、4 色划线批注与读书笔记导出、自定义分组与 \`#标签\`、Obsidian \`[[双链]]\` 与反向链接、横屏 50/50 分屏编辑与零权限相册插图
- [x] **听书、隐私与系统集成**：离线语音朗读（媒体音量键控制 + \`AVSession\` 锁屏播控）、生物识别/PIN 应用隐私锁、\`PasteButton\` 智能粘贴、\`2×2 / 2×4\` 深浅色桌面卡片与网页 URL 剪藏
- [x] **多语言、无障碍与大字号**：跟随系统或手动切换 10 种语言（含阿拉伯语 RTL）、6 套语义主题色、暖纸感 / 护眼绿 / OLED 纯黑、自定义本地字体、陀螺仪自动旋转与系统字体缩放适配

---

## 1. 行内排版测试

普通文本、**粗体强调**、*斜体文字*、***粗斜体组合***、~~删除线~~、\`行内代码 inlineCode()\`、键盘按键 <kbd>Ctrl</kbd>+<kbd>S</kbd>、以及 [HarmonyOS 开发者文档](https://developer.huawei.com/)。

---

## 2. 宽表格测试（全屏缩放 / 排序）

| 模块 | 核心能力 | 关键 Kit / 技术 | 默认支持 | 备注 |
| :--- | :--- | :--- | :---: | :--- |
| 主框架与视觉 | 悬浮毛玻璃 \`HdsTabs\`、弹性回弹、10 语言与 RTL | \`@kit.UIDesignKit\` + \`@kit.LocalizationKit\` | ✅ | 支持深浅色冷启闪屏 |
| 多格式阅读 | MD / SVG / 代码树 / CSV 筛选 / 离线 HTML | 离线 \`ArkWeb\` + \`rawfile\` | ✅ | 预加载引擎提速 |
| 原生 PDF | 加密解锁、目录与页码书签、文内搜索、双页 | \`@kit.PDFKit\` | ✅ | 支持连续滚动 |
| 云端同步 | 多 Git 平台与 WebDAV 双向同步、412 冲突副本 | \`NetworkKit\` + \`RCP\` + \`AssetStoreKit\` | ✅ | 凭据加密不落备份 |
| 离线听书 | 分段朗读、倍速、媒体音量通道、锁屏播控 | \`CoreSpeechKit\` + \`AVSessionKit\` | ✅ | 后台持续播放 |
| 隐私与安全 | 生物识别/PIN 应用锁、随机 challenge、整库备份 | \`UserAuthKit\` + \`CryptoArchitectureKit\` | ✅ | 卡片自动脱敏 |

> 点击本表格右上角 **全屏表格**，体验双指缩放与横向拖拽。

---

## 3. 代码高亮与折叠测试

### TypeScript（ArkTS）

\`\`\`typescript
import { HdsNavigation, HdsNavigationTitleMode } from '@kit.UIDesignKit';

@Component
export struct CloudReadSample {
  @State count: number = 0;

  build() {
    Column({ space: 12 }) {
      Text(\`MD云阅读 v1.12.0 已就绪: \${this.count}\`)
        .fontColor($r('sys.color.font_primary'))
    }
  }
}
\`\`\`

### JSON

\`\`\`json
{
  "app": "MD云阅读",
  "bundleName": "com.ztt.CloudRead",
  "version": "1.12.0",
  "features": ["markdown", "svg", "pdf", "git-sync", "webdav", "tts", "app-lock"],
  "contact": "ztt@njust.edu.cn"
}
\`\`\`

---

## 4. 离线 KaTeX 数学公式

行内公式：质能方程 $E = mc^2$ 与欧拉恒等式 $e^{i\\pi} + 1 = 0$。

块级高斯积分与正态分布：

$$
\\int_{-\\infty}^{+\\infty} e^{-x^2}\\,dx = \\sqrt{\\pi}, \\qquad
f(x) = \\frac{1}{\\sigma\\sqrt{2\\pi}}\\exp\\!\\left(-\\frac{(x-\\mu)^2}{2\\sigma^2}\\right)
$$

---

## 5. 离线 Mermaid 图表（支持全屏缩放）

### 流程图（flowchart LR）

\`\`\`mermaid
flowchart LR
  A["本地导入 / 新建 / 剪藏"] --> D["应用沙箱托管"]
  B["Git 仓库增量同步"] --> D
  C["WebDAV 双向同步"] --> D
  D --> E["ArkWeb / PDFKit 离线引擎"]
  E --> F["书签 / 批注 / 双链 / 朗读"]
\`\`\`

### 时序图（sequenceDiagram）

\`\`\`mermaid
sequenceDiagram
  participant U as 用户
  participant S as 书架
  participant W as ArkWeb 引擎
  participant T as 离线朗读 TTS
  U->>S: 点击文档或快捷打开
  S->>W: 载入本地正文与批注
  W-->>U: 渲染目录 / 公式 / 图表
  U->>T: 启动朗读并锁屏
  T-->>U: AVSession 持续播控
\`\`\`

---

## 6. 折叠面板、脚注与双链测试

<details>
<summary>点击展开：支持的文件格式与导出能力</summary>

- **文档与矢量**：\`.md\`、\`.markdown\`、\`.svg\`（可导出高清 PNG / 系统分享）、\`.pdf\`
- **代码与配置**：\`.json\`（格式化与折叠树）、\`.xml\`、\`.yaml\`、\`.ts/.ets/.js/.py/.c/.cpp/.go/.rs/.sql\` 等 38 种语言
- **纯文本与表格**：\`.txt\`、\`.log\`、\`.csv\`、\`.tsv\`（排序、筛选、分页）
- **网页与整包**：离线 \`.html\`（安全清洗）、含配图 \`.zip\` 文档包

</details>

尝试点击双链跳转回本文：[[欢迎使用 MD云阅读]]，也可以点击脚注标号体验页内跳转[^1]。

[^1]: 本应用所有本地文档、批注与配置均保存在设备沙箱中；如有疑问请联系 \`ztt@njust.edu.cn\`。

---

## 7. 常用手势与操作速查

1. **目录与知识库**：点击右上角 **目录** 按钮，切换「目录 / 书签 / 批注 / 双链」4 个页签；长按目录项可快速加书签。
2. **划词高亮与批注**：在正文长按选中文本，**四色高亮栏出现在选区下方**（避免遮挡系统「复制 / 全选」），可汇总导出为读书笔记 \`.md\`。
3. **沉浸与快捷编辑**：点击空白段落隐藏/恢复顶栏；横屏编辑 Markdown 自动开启 50/50 分屏预览，快捷按钮均在当前光标处插入。
4. **排版、旋转与语言**：在 **排版** 面板切换阅读背景、本地字体、代码折叠、混排空格与屏幕旋转；前往 **设置** 可切换语言、主题色与隐私锁。
5. **返回键层级**：阅读页按系统返回键会依次关闭图片/图表全屏预览、批注弹层与文内搜索栏，再返回书架。
6. **智能粘贴与云同步**：书架点击 **粘贴** 自动识别 Git 仓库、网页剪藏链接或笔记文本；长按书架文档/目录/分组可唤起快捷操作菜单。

---

## 8. ✏️ 编辑测试沙箱

> 以下区域专供你在「编辑模式」下实测光标处插入 **加粗 / 斜体 / 行内代码 / 列表 / 引用 / 链接 / 代码块 / 相册插图** 以及放弃修改确认弹窗与自动保存：

- [ ] 待测项 A：把光标放在这里，点击「加粗」或「斜体」按钮测试光标插入
- [ ] 待测项 B：在下一行输入 \`-\` 或点击「待办列表」新增任务
- [ ] 待测项 C：切换横屏查看左侧编辑、右侧实时渲染效果
- [ ] 待测项 D：点击「取消」确认是否弹出「放弃未保存修改」提示

<!-- 可以在此处自由涂鸦测试，不会影响上方功能示例 -->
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
    languageMode: 'system',
    accentColor: 'blue'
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
    languageMode: src.languageMode ?? 'system',
    accentColor: getAccentPreset(src.accentColor).id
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
      id: sanitizeEntityId(raw.id, 'repo'),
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
      id: sanitizeEntityId(raw.id, 'dav'),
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
      languageMode: raw.languageMode ?? defaults.languageMode,
      accentColor: getAccentPreset(raw.accentColor).id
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
      const hasBookmarksKey: boolean = this.prefs.hasSync(KEY_BOOKMARKS);
      const hasAnnotationsKey: boolean = this.prefs.hasSync(KEY_ANNOTATIONS);
      const hasFoldersKey: boolean = this.prefs.hasSync(KEY_FOLDERS);
      const hasSettingsKey: boolean = this.prefs.hasSync(KEY_SETTINGS);
      if (hasDocsKey && hasReposKey && hasWebDavKey && hasBookmarksKey &&
        hasAnnotationsKey && hasFoldersKey && hasSettingsKey) {
        return;
      }
      const backupPath: string = this.getBackupFilePath();
      if (!fileIo.accessSync(backupPath)) {
        return;
      }
      const rawText: string = fileIo.readTextSync(backupPath);
      const payload: IndexBackupPayload = JSON.parse(rawText) as IndexBackupPayload;
      let restoredAny: boolean = false;
      if (!hasDocsKey && Array.isArray(payload.docs) && payload.docs.length > 0) {
        const docs: Array<DocItem> = payload.docs.map((d: Partial<DocItem>) => this.normalizeDoc(d));
        this.prefs.putSync(KEY_DOCS, JSON.stringify(docs));
        this.prefs.putSync(KEY_INIT, true);
        restoredAny = true;
      }
      if (!hasReposKey && Array.isArray(payload.repos) && payload.repos.length > 0) {
        const repos: Array<RepoConfig> = payload.repos.map((r: Partial<RepoConfig>) => this.normalizeRepo(r));
        this.prefs.putSync(KEY_REPOS, JSON.stringify(repos));
        restoredAny = true;
      }
      if (!hasWebDavKey && Array.isArray(payload.webdavs) && payload.webdavs.length > 0) {
        const davs: Array<WebDavConfig> = payload.webdavs.map((w: Partial<WebDavConfig>) => this.normalizeWebDav(w));
        this.prefs.putSync(KEY_WEBDAV, JSON.stringify(davs));
        restoredAny = true;
      }
      if (!hasBookmarksKey && Array.isArray(payload.bookmarks) && payload.bookmarks.length > 0) {
        this.prefs.putSync(KEY_BOOKMARKS, JSON.stringify(payload.bookmarks));
        restoredAny = true;
      }
      if (!hasAnnotationsKey && Array.isArray(payload.annotations) && payload.annotations.length > 0) {
        this.prefs.putSync(KEY_ANNOTATIONS, JSON.stringify(payload.annotations));
        restoredAny = true;
      }
      if (!hasFoldersKey && Array.isArray(payload.folders) && payload.folders.length > 0) {
        this.prefs.putSync(KEY_FOLDERS, JSON.stringify(payload.folders));
        restoredAny = true;
      }
      if (!hasSettingsKey && payload.settings) {
        this.prefs.putSync(KEY_SETTINGS, JSON.stringify(this.normalizeSettings(payload.settings)));
        restoredAny = true;
      }
      if (restoredAny) {
        this.prefs.putSync(KEY_SCHEMA_VERSION, SCHEMA_VERSION);
        this.prefs.flushSync();
        hilog.info(DOMAIN, TAG, 'Restored missing index keys from backup snapshot');
      }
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
    const savedWelcomeVer: number = this.prefs.getSync(KEY_WELCOME_VERSION, 0) as number;
    const existingDocs: Array<DocItem> = this.getAllDocs();
    if (seeded || existingDocs.length > 0) {
      if (!seeded) {
        this.prefs.putSync(KEY_INIT, true);
      }
      if (savedWelcomeVer < WELCOME_DOC_VERSION) {
        const idx: number = existingDocs.findIndex((d: DocItem) => d.id === 'builtin_welcome' && d.sourceType === 'builtin');
        if (idx >= 0) {
          const target: DocItem = existingDocs[idx];
          try {
            const oldText: string = fileIo.accessSync(target.filePath) ? fileIo.readTextSync(target.filePath) : '';
            const isBuiltinV1: boolean = oldText.indexOf('## 核心能力速览') >= 0 && oldText.indexOf('## 5. 快速体验提示') >= 0;
            const isBuiltinV2: boolean = oldText.indexOf('## 核心能力速览') >= 0 && oldText.indexOf('## 6. 常用手势与操作速查') >= 0;
            if (isBuiltinV1 || isBuiltinV2) {
              this.ensureDir(target.baseDir);
              this.writeTextFile(target.filePath, WELCOME_MARKDOWN);
              const updatedStat: fileIo.Stat = fileIo.statSync(target.filePath);
              target.title = '欢迎使用 MD云阅读';
              target.fileSize = updatedStat.size;
              target.updatedAt = Date.now();
              target.tags = extractMarkdownTags(WELCOME_MARKDOWN);
              this.saveDocsInternal(existingDocs);
            }
          } catch {
            // keep existing welcome file intact if unreadable
          }
        }
        this.prefs.putSync(KEY_WELCOME_VERSION, WELCOME_DOC_VERSION);
      }
      this.prefs.flushSync();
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
      tags: extractMarkdownTags(WELCOME_MARKDOWN)
    };
    const docs: Array<DocItem> = this.getAllDocs();
    docs.unshift(welcomeDoc);
    this.saveDocsInternal(docs);
    this.prefs.putSync(KEY_INIT, true);
    this.prefs.putSync(KEY_WELCOME_VERSION, WELCOME_DOC_VERSION);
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

  static readFileTextSmart(filePath: string, maxBytes: number = 10 * 1024 * 1024): string {
    const stat: fileIo.Stat = fileIo.statSync(filePath);
    if (stat.size <= 0) {
      return '';
    }
    const readCap: number = maxBytes > 0 ? Math.min(stat.size, maxBytes) : stat.size;
    const file: fileIo.File = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
    let bytes: Uint8Array;
    try {
      const buf: ArrayBuffer = new ArrayBuffer(readCap);
      const readLen: number = fileIo.readSync(file.fd, buf);
      bytes = readLen < readCap ? new Uint8Array(buf, 0, Math.max(0, readLen)) : new Uint8Array(buf);
    } finally {
      fileIo.closeSync(file);
    }
    if (bytes.length === 0) {
      return '';
    }
    try {
      const strictUtf8: util.TextDecoder = util.TextDecoder.create('utf-8', { fatal: true, ignoreBOM: false });
      return strictUtf8.decodeToString(bytes, { stream: false });
    } catch {
      // Non-UTF-8 bytes; detect encoding on API 26+ before GB18030 fallback.
    }
    if (deviceInfo.apiAvailable('26.0.0')) {
      try {
        const info: i18n.EncodingInfo = i18n.Unicode.detectEncoding(bytes);
        if (info.confidence >= 50 && info.encodingName.length > 0) {
          const detected: util.TextDecoder = util.TextDecoder.create(info.encodingName.toLowerCase(), { fatal: false, ignoreBOM: false });
          return detected.decodeToString(bytes, { stream: false });
        }
      } catch {
        // ignore encoding detection failure and continue fallback
      }
    }
    try {
      const gbDecoder: util.TextDecoder = util.TextDecoder.create('gb18030', { fatal: false, ignoreBOM: false });
      return gbDecoder.decodeToString(bytes, { stream: false });
    } catch {
      const looseUtf8: util.TextDecoder = util.TextDecoder.create('utf-8', { fatal: false, ignoreBOM: false });
      return looseUtf8.decodeToString(bytes, { stream: false });
    }
  }

  readDocText(doc: DocItem): string {
    try {
      const maxReadBytes: number = 10 * 1024 * 1024;
      const stat: fileIo.Stat = fileIo.statSync(doc.filePath);
      const text: string = StorageService.readFileTextSmart(doc.filePath, maxReadBytes);
      if (stat.size > maxReadBytes) {
        const notice: string = L('文件超过 10 MB，已截断仅展示前 10 MB 内容以防止卡顿');
        return resolveDocFormat(doc) === 'md' ? `> [!WARNING]\n> ${notice}\n\n${text}` : `${text}\n\n[${notice}]`;
      }
      return text;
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
          content = StorageService.readFileTextSmart(doc.filePath);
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

  createLocalDoc(
    rawTitle: string,
    initialContent?: string,
    rawFileName?: string,
    explicitFormat?: DocFileFormat
  ): DocItem {
    const trimmed: string = rawTitle.trim();
    const title: string = trimmed.length > 0 ? trimmed : '未命名文档';
    const rawNameSource: string = rawFileName && rawFileName.trim().length > 0 ? rawFileName.trim() : title;
    const cleanedBase: string = rawNameSource.replace(/[/\\:*?"<>|\r\n]+/g, '_').trim().slice(0, 64);
    const safeBase: string = cleanedBase.length > 0 ? cleanedBase : 'note';
    const detectedByName: DocFileFormat | undefined = detectFileFormat(safeBase);
    const fmt: DocFileFormat = explicitFormat ?? detectedByName ?? 'md';
    let fileName: string = safeBase;
    if (detectedByName === undefined) {
      if (fmt === 'txt') {
        fileName = `${safeBase}.txt`;
      } else if (fmt === 'csv') {
        fileName = `${safeBase}.csv`;
      } else if (fmt === 'html') {
        fileName = `${safeBase}.html`;
      } else if (fmt === 'svg') {
        fileName = `${safeBase}.svg`;
      } else if (fmt === 'code') {
        fileName = `${safeBase}.txt`;
      } else {
        const lowerBase: string = safeBase.toLowerCase();
        fileName = (lowerBase.endsWith('.md') || lowerBase.endsWith('.markdown')) ? safeBase : `${safeBase}.md`;
      }
    }

    const ts: number = Date.now();
    const docDir: string = `${this.getLocalDocsDir()}/note_${ts}`;
    this.ensureDir(docDir);
    const filePath: string = `${docDir}/${fileName}`;
    const body: string = initialContent !== undefined && initialContent.length > 0
      ? initialContent
      : (fmt === 'md' ? `# ${title}\n\n` : '');
    this.writeTextFile(filePath, body);
    const stat: fileIo.Stat = fileIo.statSync(filePath);
    const doc: DocItem = {
      id: `note_${ts}`,
      title: fmt === 'md' ? this.extractMarkdownTitle(body, fileName) : extractDocTitle(fmt, fileName, body),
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
      fileFormat: fmt,
      tags: fmt === 'md' ? extractMarkdownTags(body) : [],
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
    const removedIds: Set<string> = new Set<string>([docId]);
    this.purgeMetaForDocIds(removedIds);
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

  updateReadProgress(docId: string, ratio: number, notifyUi: boolean = true): void {
    const docs: Array<DocItem> = this.getAllDocs();
    const idx: number = docs.findIndex((d: DocItem) => d.id === docId);
    if (idx < 0 || !this.prefs) {
      return;
    }
    const clamped: number = Math.max(0, Math.min(1, ratio));
    docs[idx].scrollProgress = clamped;
    docs[idx].lastReadAt = Date.now();
    // Skip disk snapshot during high-frequency scroll writes; caller flushes on exit.
    this.prefs.putSync(KEY_DOCS, JSON.stringify(docs));
    this.flushPrefsAsync();
    if (notifyUi) {
      this.bumpDataRevision();
    }
  }

  flushBackupSnapshot(): void {
    this.writeBackupSnapshot();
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

  private purgeMetaForDocIds(removedIds: Set<string>): void {
    if (!this.prefs || removedIds.size === 0) {
      return;
    }
    const curBms: Array<DocBookmark> = this.getBookmarks();
    const nextBms: Array<DocBookmark> = curBms.filter((b: DocBookmark) => !removedIds.has(b.docId));
    const curAnns: Array<DocAnnotation> = this.getAnnotations();
    const nextAnns: Array<DocAnnotation> = curAnns.filter((a: DocAnnotation) => !removedIds.has(a.docId));
    let changed: boolean = false;
    if (nextBms.length !== curBms.length) {
      this.prefs.putSync(KEY_BOOKMARKS, JSON.stringify(nextBms));
      changed = true;
    }
    if (nextAnns.length !== curAnns.length) {
      this.prefs.putSync(KEY_ANNOTATIONS, JSON.stringify(nextAnns));
      changed = true;
    }
    if (changed) {
      this.flushPrefsAsync();
      this.writeBackupSnapshot();
    }
  }

  private migrateDocMetaIds(idRemap: Map<string, string>): void {
    if (!this.prefs || idRemap.size === 0) {
      return;
    }
    const curBms: Array<DocBookmark> = this.getBookmarks();
    let bmChanged: boolean = false;
    for (let i = 0; i < curBms.length; i++) {
      const nextId: string | undefined = idRemap.get(curBms[i].docId);
      if (nextId !== undefined) {
        curBms[i].docId = nextId;
        bmChanged = true;
      }
    }
    const curAnns: Array<DocAnnotation> = this.getAnnotations();
    let annChanged: boolean = false;
    for (let i = 0; i < curAnns.length; i++) {
      const nextId: string | undefined = idRemap.get(curAnns[i].docId);
      if (nextId !== undefined) {
        curAnns[i].docId = nextId;
        annChanged = true;
      }
    }
    if (bmChanged) {
      this.prefs.putSync(KEY_BOOKMARKS, JSON.stringify(curBms));
    }
    if (annChanged) {
      this.prefs.putSync(KEY_ANNOTATIONS, JSON.stringify(curAnns));
    }
    if (bmChanged || annChanged) {
      this.flushPrefsAsync();
      this.writeBackupSnapshot();
    }
  }

  deleteRepo(repoId: string): void {
    const repos: Array<RepoConfig> = this.getRepos().filter((r: RepoConfig) => r.id !== repoId);
    this.saveReposInternal(repos);
    const allDocs: Array<DocItem> = this.getAllDocs();
    const removedIds: Set<string> = new Set<string>();
    const keptDocs: Array<DocItem> = [];
    for (let i = 0; i < allDocs.length; i++) {
      if (allDocs[i].repoId === repoId) {
        removedIds.add(allDocs[i].id);
      } else {
        keptDocs.push(allDocs[i]);
      }
    }
    this.saveDocsInternal(keptDocs);
    this.purgeMetaForDocIds(removedIds);
    if (isSafeEntityId(repoId)) {
      this.removeDirRecursive(`${this.getReposDir()}/${repoId}`);
    }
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
    const oldIdCounts: Map<string, number> = new Map<string, number>();
    const kept: Array<DocItem> = [];
    for (let i = 0; i < existing.length; i++) {
      const item: DocItem = existing[i];
      if (item.sourceType === 'github' && item.repoId === repoId) {
        oldMap.set(item.relativePath, item);
        oldIdCounts.set(item.id, (oldIdCounts.get(item.id) ?? 0) + 1);
      } else {
        kept.push(item);
      }
    }
    const idRemap: Map<string, string> = new Map<string, string>();
    for (let i = 0; i < newDocs.length; i++) {
      const doc: DocItem = newDocs[i];
      const prev: DocItem | undefined = oldMap.get(doc.relativePath);
      if (prev) {
        doc.isFavorite = prev.isFavorite;
        doc.scrollProgress = prev.scrollProgress;
        doc.lastReadAt = prev.lastReadAt;
        doc.folderId = prev.folderId ?? '';
        if (prev.id !== doc.id && (oldIdCounts.get(prev.id) ?? 0) === 1) {
          idRemap.set(prev.id, doc.id);
        }
      }
      kept.push(doc);
    }
    this.saveDocsInternal(kept);
    this.migrateDocMetaIds(idRemap);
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
    const allDocs: Array<DocItem> = this.getAllDocs();
    const removedIds: Set<string> = new Set<string>();
    const keptDocs: Array<DocItem> = [];
    for (let i = 0; i < allDocs.length; i++) {
      if (allDocs[i].webdavId === webdavId) {
        removedIds.add(allDocs[i].id);
      } else {
        keptDocs.push(allDocs[i]);
      }
    }
    this.saveDocsInternal(keptDocs);
    this.purgeMetaForDocIds(removedIds);
    if (isSafeEntityId(webdavId)) {
      this.removeDirRecursive(`${this.getWebDavDir()}/${webdavId}`);
    }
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
    const oldIdCounts: Map<string, number> = new Map<string, number>();
    const kept: Array<DocItem> = [];
    for (let i = 0; i < existing.length; i++) {
      const item: DocItem = existing[i];
      if (item.sourceType === 'webdav' && item.webdavId === webdavId) {
        oldMap.set(item.relativePath, item);
        oldIdCounts.set(item.id, (oldIdCounts.get(item.id) ?? 0) + 1);
      } else {
        kept.push(item);
      }
    }
    const idRemap: Map<string, string> = new Map<string, string>();
    for (let i = 0; i < newDocs.length; i++) {
      const doc: DocItem = newDocs[i];
      const prev: DocItem | undefined = oldMap.get(doc.relativePath);
      if (prev) {
        doc.isFavorite = prev.isFavorite;
        doc.scrollProgress = prev.scrollProgress;
        doc.lastReadAt = prev.lastReadAt;
        doc.folderId = prev.folderId ?? '';
        if (prev.id !== doc.id && (oldIdCounts.get(prev.id) ?? 0) === 1) {
          idRemap.set(prev.id, doc.id);
        }
      }
      kept.push(doc);
    }
    this.saveDocsInternal(kept);
    this.migrateDocMetaIds(idRemap);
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
    restoredFolders?: Array<ShelfFolder>,
    overwriteExisting: boolean = false
  ): number {
    const currentDocs: Array<DocItem> = this.getAllDocs();
    const docMap: Map<string, DocItem> = new Map<string, DocItem>();
    const order: Array<string> = [];
    for (let i = 0; i < currentDocs.length; i++) {
      docMap.set(currentDocs[i].id, currentDocs[i]);
      order.push(currentDocs[i].id);
    }
    for (let i = 0; i < restoredLocalDocs.length; i++) {
      const normalized: DocItem = this.normalizeDoc(restoredLocalDocs[i]);
      const existing: DocItem | undefined = docMap.get(normalized.id);
      if (!existing) {
        docMap.set(normalized.id, normalized);
        order.unshift(normalized.id);
      } else if (overwriteExisting || normalized.updatedAt > existing.updatedAt) {
        docMap.set(normalized.id, normalized);
      }
    }
    const mergedDocs: Array<DocItem> = [];
    const seenMerged: Set<string> = new Set<string>();
    for (let i = 0; i < order.length; i++) {
      const id: string = order[i];
      if (!seenMerged.has(id)) {
        seenMerged.add(id);
        const d: DocItem | undefined = docMap.get(id);
        if (d) {
          mergedDocs.push(d);
        }
      }
    }
    this.saveDocsInternal(mergedDocs);

    const curRepos: Array<RepoConfig> = this.getRepos();
    const repoIdxMap: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < curRepos.length; i++) {
      repoIdxMap.set(curRepos[i].id, i);
    }
    for (let i = 0; i < restoredRepos.length; i++) {
      const norm: RepoConfig = this.normalizeRepo(restoredRepos[i]);
      const existIdx: number | undefined = repoIdxMap.get(norm.id);
      if (existIdx === undefined) {
        repoIdxMap.set(norm.id, curRepos.length);
        curRepos.push(norm);
      } else if (overwriteExisting) {
        curRepos[existIdx] = norm;
      }
    }
    this.saveReposInternal(curRepos);

    const curDavs: Array<WebDavConfig> = this.getWebDavConfigs();
    const davIdxMap: Map<string, number> = new Map<string, number>();
    for (let i = 0; i < curDavs.length; i++) {
      davIdxMap.set(curDavs[i].id, i);
    }
    for (let i = 0; i < restoredWebDavs.length; i++) {
      const norm: WebDavConfig = this.normalizeWebDav(restoredWebDavs[i]);
      const existIdx: number | undefined = davIdxMap.get(norm.id);
      if (existIdx === undefined) {
        davIdxMap.set(norm.id, curDavs.length);
        curDavs.push(norm);
      } else if (overwriteExisting) {
        curDavs[existIdx] = norm;
      }
    }
    this.saveWebDavInternal(curDavs);

    if (restoredBookmarks && restoredBookmarks.length > 0 && this.prefs) {
      const curBms: Array<DocBookmark> = this.getBookmarks();
      const bmIdxMap: Map<string, number> = new Map<string, number>();
      for (let i = 0; i < curBms.length; i++) {
        bmIdxMap.set(curBms[i].id, i);
      }
      for (let i = 0; i < restoredBookmarks.length; i++) {
        const bm: DocBookmark = restoredBookmarks[i];
        const existIdx: number | undefined = bmIdxMap.get(bm.id);
        if (existIdx === undefined) {
          bmIdxMap.set(bm.id, curBms.length);
          curBms.push(bm);
        } else if (overwriteExisting) {
          curBms[existIdx] = bm;
        }
      }
      this.prefs.putSync(KEY_BOOKMARKS, JSON.stringify(curBms));
      this.flushPrefsAsync();
    }
    if (restoredAnnotations && restoredAnnotations.length > 0 && this.prefs) {
      const curAnns: Array<DocAnnotation> = this.getAnnotations();
      const annIdxMap: Map<string, number> = new Map<string, number>();
      for (let i = 0; i < curAnns.length; i++) {
        annIdxMap.set(curAnns[i].id, i);
      }
      for (let i = 0; i < restoredAnnotations.length; i++) {
        const ann: DocAnnotation = restoredAnnotations[i];
        const existIdx: number | undefined = annIdxMap.get(ann.id);
        if (existIdx === undefined) {
          annIdxMap.set(ann.id, curAnns.length);
          curAnns.push(ann);
        } else if (overwriteExisting) {
          curAnns[existIdx] = ann;
        }
      }
      this.prefs.putSync(KEY_ANNOTATIONS, JSON.stringify(curAnns));
      this.flushPrefsAsync();
    }
    if (restoredFolders && restoredFolders.length > 0 && this.prefs) {
      const curFolders: Array<ShelfFolder> = this.getFolders();
      const fIdxMap: Map<string, number> = new Map<string, number>();
      for (let i = 0; i < curFolders.length; i++) {
        fIdxMap.set(curFolders[i].id, i);
      }
      for (let i = 0; i < restoredFolders.length; i++) {
        const folder: ShelfFolder = restoredFolders[i];
        const existIdx: number | undefined = fIdxMap.get(folder.id);
        if (existIdx === undefined) {
          fIdxMap.set(folder.id, curFolders.length);
          curFolders.push(folder);
        } else if (overwriteExisting) {
          curFolders[existIdx] = folder;
        }
      }
      this.prefs.putSync(KEY_FOLDERS, JSON.stringify(curFolders));
      this.flushPrefsAsync();
    }

    if (overwriteExisting && restoredSettings && this.prefs) {
      const normalized: ReaderSettings = this.normalizeSettings(restoredSettings);
      // Avoid locking out a target device that may not have biometrics enrolled.
      normalized.appLockEnabled = false;
      this.prefs.putSync(KEY_SETTINGS, JSON.stringify(normalized));
      this.flushPrefsAsync();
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
    this.flushPrefsAsync();
    this.writeBackupSnapshot();
    this.bumpDataRevision();
  }

  deleteBookmark(id: string): void {
    if (!this.prefs) {
      return;
    }
    const list: Array<DocBookmark> = this.getBookmarks().filter((b: DocBookmark) => b.id !== id);
    this.prefs.putSync(KEY_BOOKMARKS, JSON.stringify(list));
    this.flushPrefsAsync();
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
    this.flushPrefsAsync();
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
    this.flushPrefsAsync();
    this.writeBackupSnapshot();
    this.bumpDataRevision();
  }

  deleteAnnotation(id: string): void {
    if (!this.prefs) {
      return;
    }
    const list: Array<DocAnnotation> = this.getAnnotations().filter((a: DocAnnotation) => a.id !== id);
    this.prefs.putSync(KEY_ANNOTATIONS, JSON.stringify(list));
    this.flushPrefsAsync();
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
    this.flushPrefsAsync();
    this.writeBackupSnapshot();
    this.bumpDataRevision();
    return folder;
  }

  renameFolder(folderId: string, rawName: string): boolean {
    if (!this.prefs) {
      return false;
    }
    const clean: string = rawName.trim().slice(0, 24);
    if (clean.length === 0) {
      return false;
    }
    const list: Array<ShelfFolder> = this.getFolders();
    const idx: number = list.findIndex((f: ShelfFolder) => f.id === folderId);
    if (idx < 0) {
      return false;
    }
    list[idx].name = clean;
    this.prefs.putSync(KEY_FOLDERS, JSON.stringify(list));
    this.flushPrefsAsync();
    this.writeBackupSnapshot();
    this.bumpDataRevision();
    return true;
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
    this.flushPrefsAsync();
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

  setDocsFavorite(docIds: Array<string>, favorite: boolean): number {
    if (docIds.length === 0) {
      return 0;
    }
    const idSet: Set<string> = new Set<string>(docIds);
    const docs: Array<DocItem> = this.getAllDocs();
    let changed: number = 0;
    for (let i = 0; i < docs.length; i++) {
      if (idSet.has(docs[i].id) && docs[i].isFavorite !== favorite) {
        docs[i].isFavorite = favorite;
        changed += 1;
      }
    }
    if (changed > 0) {
      this.saveDocsInternal(docs);
      this.bumpDataRevision();
    }
    return changed;
  }

  assignDocsFolder(docIds: Array<string>, folderId: string): number {
    if (docIds.length === 0) {
      return 0;
    }
    const idSet: Set<string> = new Set<string>(docIds);
    const docs: Array<DocItem> = this.getAllDocs();
    let changed: number = 0;
    for (let i = 0; i < docs.length; i++) {
      if (idSet.has(docs[i].id) && (docs[i].folderId ?? '') !== folderId) {
        docs[i].folderId = folderId;
        changed += 1;
      }
    }
    if (changed > 0) {
      this.saveDocsInternal(docs);
      this.bumpDataRevision();
    }
    return changed;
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
        const text: string = StorageService.readFileTextSmart(d.filePath);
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
    this.flushPrefsAsync();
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
    this.flushPrefsAsync();
  }

  removeFormId(formId: string): void {
    if (!this.prefs || formId.length === 0) {
      return;
    }
    const ids: Array<string> = this.getFormIds().filter((id: string) => id !== formId);
    this.prefs.putSync(KEY_FORM_IDS, JSON.stringify(ids));
    const dims: Record<string, number> = this.getFormDimensionsMap();
    if (dims[formId] !== undefined) {
      const nextDims: Record<string, number> = {};
      const keys: Array<string> = Object.keys(dims);
      for (let i = 0; i < keys.length; i++) {
        const k: string = keys[i];
        if (k !== formId) {
          nextDims[k] = dims[k];
        }
      }
      this.prefs.putSync(KEY_FORM_DIMS, JSON.stringify(nextDims));
    }
    this.flushPrefsAsync();
  }

  private getFormDimensionsMap(): Record<string, number> {
    if (!this.prefs) {
      return {};
    }
    const raw: string = this.prefs.getSync(KEY_FORM_DIMS, '{}') as string;
    try {
      const parsed: Record<string, number> = JSON.parse(raw) as Record<string, number>;
      return parsed && typeof parsed === 'object' ? parsed : {};
    } catch {
      return {};
    }
  }

  setFormDimension(formId: string, dim: number): void {
    if (!this.prefs || formId.length === 0) {
      return;
    }
    const dims: Record<string, number> = this.getFormDimensionsMap();
    dims[formId] = dim;
    this.prefs.putSync(KEY_FORM_DIMS, JSON.stringify(dims));
    this.flushPrefsAsync();
  }

  getFormDimension(formId: string): number {
    const dims: Record<string, number> = this.getFormDimensionsMap();
    return dims[formId] ?? 0;
  }

  buildWidgetPayload(isCompact: boolean = false, isDarkOverride?: boolean): WidgetCardPayload {
    const settings: ReaderSettings = this.getSettings();
    const isDark: boolean = isDarkOverride ?? (AppStorage.get<boolean>('isDarkMode') ?? settings.themeMode === 'dark');
    const preset = getAccentPreset(settings.accentColor);
    const accentHex: string = isDark ? preset.darkFill : preset.lightFill;
    if (settings.appLockEnabled) {
      return {
        count: 0,
        item0Id: '',
        item0Title: '',
        item0Meta: '',
        item1Id: '',
        item1Title: '',
        item1Meta: '',
        item2Id: '',
        item2Title: '',
        item2Meta: '',
        appTitle: L('MD云阅读'),
        newBtn: L('+ 新建'),
        emptyTitle: L('隐私锁已开启'),
        emptyDesc: L('点击验证身份后查看文档'),
        isRtl: isRtlLang(),
        accentColor: accentHex,
        isCompact: isCompact
      };
    }
    const maxItems: number = isCompact ? 2 : 3;
    const picked: Array<DocItem> = [];
    const seen: Set<string> = new Set<string>();
    const recent: Array<DocItem> = this.getRecentDocs();
    for (let i = 0; i < recent.length && picked.length < maxItems; i++) {
      if (!seen.has(recent[i].id)) {
        seen.add(recent[i].id);
        picked.push(recent[i]);
      }
    }
    if (picked.length < maxItems) {
      const all: Array<DocItem> = this.getAllShelfDocs();
      for (let i = 0; i < all.length && picked.length < maxItems; i++) {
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
      item2Id: !isCompact && picked.length > 2 ? picked[2].id : '',
      item2Title: !isCompact && picked.length > 2 ? picked[2].title : '',
      item2Meta: !isCompact && picked.length > 2 ? formatMeta(picked[2]) : '',
      appTitle: L('MD云阅读'),
      newBtn: L('+ 新建'),
      emptyTitle: L('暂无最近文档'),
      emptyDesc: L('点击打开书架开始阅读'),
      isRtl: isRtlLang(),
      accentColor: accentHex,
      isCompact: isCompact
    };
  }

  private flushPrefsAsync(): void {
    if (!this.prefs) {
      return;
    }
    try {
      this.prefs.flush().catch(() => {
        // ignore async flush error; onBackground calls flushSyncNow
      });
    } catch {
      // ignore flush error
    }
  }

  flushSyncNow(): void {
    if (!this.prefs) {
      return;
    }
    try {
      this.prefs.flushSync();
    } catch {
      // ignore sync flush error on background exit
    }
  }

  async searchFullTextAsync(keyword: string, maxResults: number = 60): Promise<Array<FullTextSearchHit>> {
    const kw: string = keyword.trim().toLowerCase();
    if (kw.length === 0) {
      return [];
    }
    const docs: Array<DocItem> = this.getAllDocs();
    const docMap: Map<string, DocItem> = new Map<string, DocItem>();
    const entries: Array<Array<string>> = [];
    for (let i = 0; i < docs.length; i++) {
      const doc: DocItem = docs[i];
      docMap.set(doc.id, doc);
      const fmt = resolveDocFormat(doc);
      const maxScanBytes: number = fmt === 'svg' ? 1024 * 1024 : 2 * 1024 * 1024;
      const shouldScan: boolean = fmt !== 'pdf' && doc.fileSize <= maxScanBytes;
      entries.push([doc.id, doc.title, doc.relativePath, doc.filePath, shouldScan ? '1' : '0']);
    }
    try {
      const raw: Array<Array<string>> = await taskpool.execute(
        scanFullTextConcurrent,
        entries,
        kw,
        maxResults
      ) as Array<Array<string>>;
      const hits: Array<FullTextSearchHit> = [];
      for (let i = 0; i < raw.length; i++) {
        const row: Array<string> = raw[i];
        if (row.length < 3) {
          continue;
        }
        const doc: DocItem | undefined = docMap.get(row[0]);
        if (!doc) {
          continue;
        }
        hits.push({
          doc: doc,
          snippet: row[1],
          matchCount: Number(row[2])
        });
      }
      return hits;
    } catch {
      return this.searchFullText(keyword, maxResults);
    }
  }

  async getStorageStatsAsync(): Promise<StorageStats> {
    const docs: Array<DocItem> = this.getAllDocs();
    const repos: Array<RepoConfig> = this.getRepos();
    const webdavs: Array<WebDavConfig> = this.getWebDavConfigs();
    try {
      const sizes: Array<number> = await taskpool.execute(
        computeDirsSizeConcurrent,
        [
          this.getLocalDocsDir(),
          this.getReposDir(),
          this.getWebDavDir(),
          this.getFontsDir(),
          this.getTmpDir()
        ]
      ) as Array<number>;
      let total: number = 0;
      for (let i = 0; i < sizes.length; i++) {
        total += sizes[i];
      }
      return {
        docCount: docs.length,
        repoCount: repos.length + webdavs.length,
        totalBytes: total,
        tmpBytes: sizes.length >= 5 ? sizes[4] : 0
      };
    } catch {
      return this.getStorageStats();
    }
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
    this.flushPrefsAsync();
    this.writeBackupSnapshot();
  }

  private saveReposInternal(repos: Array<RepoConfig>): void {
    if (!this.prefs) {
      return;
    }
    this.prefs.putSync(KEY_REPOS, JSON.stringify(repos));
    this.flushPrefsAsync();
    this.writeBackupSnapshot();
  }

  private saveWebDavInternal(list: Array<WebDavConfig>): void {
    if (!this.prefs) {
      return;
    }
    this.prefs.putSync(KEY_WEBDAV, JSON.stringify(list));
    this.flushPrefsAsync();
    this.writeBackupSnapshot();
  }

  private bumpDataRevision(): void {
    const current: number = AppStorage.get<number>('dataRevision') ?? 0;
    AppStorage.setOrCreate('dataRevision', current + 1);
  }
}
