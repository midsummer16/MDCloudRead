import { common } from '@kit.AbilityKit';
import { unifiedDataChannel, uniformTypeDescriptor } from '@kit.ArkData';
import { promptAction } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { DocFileFormat, DocItem, FullTextSearchHit, ReaderNavParam, RepoConfig, RepoNavParam, ResolvedLanguage, ShelfFolder, WebDavConfig } from '../models/Models';
import { ListDataSource } from '../models/ListDataSource';
import { classifyClipboardText, ClipboardIntent } from '../services/ClipboardUtil';
import { ExportService } from '../services/ExportService';
import { getFormatBadgeLabel, getFormatSymbol, isEditableFormat, resolveDocFormat } from '../services/FileFormatUtil';
import { GitHubSyncService } from '../services/GitHubSyncService';
import { L, Lf } from '../services/I18n';
import { ImportService } from '../services/ImportService';
import { StorageService } from '../services/StorageService';
import { TokenVaultService } from '../services/TokenVaultService';
import { WebClipperService } from '../services/WebClipperService';
import { WebDavSyncService } from '../services/WebDavSyncService';
import { confirmActionDialog, extractDropRecordsWithRetry, formatBytes, formatRelativeTime, HDS_TAB_BAR_HEIGHT_VP, HDS_TITLE_BAR_HEIGHT_VP, showActionMenuList, showToastMsg } from './ThemeHelper';

type FilterKind = 'all' | 'local' | 'cloud' | 'recent' | 'favorite';

type FormatFilterKind = 'all' | 'md' | 'svg' | 'pdf' | 'codetext' | 'tableweb';

type NewDocTemplate = 'blank' | 'todo' | 'tech';

interface CloudFolderCardItem {
  id: string;
  kind: 'github' | 'webdav';
  name: string;
  providerLabel: string;
  docCount: number;
  subDirCount: number;
  lastSyncAt: number;
  hasUnreadUpdate: boolean;
}

function matchesShelfFilters(
  doc: DocItem,
  filterKind: FilterKind,
  formatFilter: FormatFilterKind,
  folderId: string,
  tagLower: string
): boolean {
  if (filterKind === 'local' && doc.sourceType !== 'local' && doc.sourceType !== 'builtin') {
    return false;
  }
  if (filterKind === 'cloud' && doc.sourceType !== 'github' && doc.sourceType !== 'webdav') {
    return false;
  }
  if (filterKind === 'recent' && doc.lastReadAt <= 0) {
    return false;
  }
  if (filterKind === 'favorite' && !doc.isFavorite) {
    return false;
  }
  if (formatFilter !== 'all') {
    const f: DocFileFormat = resolveDocFormat(doc);
    if (formatFilter === 'md' && f !== 'md') return false;
    if (formatFilter === 'svg' && f !== 'svg') return false;
    if (formatFilter === 'pdf' && f !== 'pdf') return false;
    if (formatFilter === 'codetext' && f !== 'code' && f !== 'txt') return false;
    if (formatFilter === 'tableweb' && f !== 'csv' && f !== 'html') return false;
  }
  if (folderId.length > 0 && (doc.folderId ?? '') !== folderId) {
    return false;
  }
  if (tagLower.length > 0) {
    const tags: Array<string> | undefined = doc.tags;
    if (!tags || !tags.some((t: string) => t.toLowerCase() === tagLower)) {
      return false;
    }
  }
  return true;
}

@Component
export struct BookshelfTab {
  navPathStack: NavPathStack = new NavPathStack();
  scroller: Scroller = new Scroller();
  private lastHandledNewDocSeq: number = 0;
  private lastHandledClipSeq: number = 0;
  private pendingAssignDocId: string = '';
  private searchDebounceTimer: number = -1;
  private searchReqSeq: number = 0;
  private docsDataSource: ListDataSource<DocItem> = new ListDataSource<DocItem>();

  @StorageProp('dataRevision') @Watch('reloadDocs') dataRevision: number = 0;
  @StorageProp('topAvoidVp') topAvoidVp: number = 36;
  @StorageProp('bottomAvoidVp') bottomAvoidVp: number = 28;
  @StorageProp('leftAvoidVp') leftAvoidVp: number = 0;
  @StorageProp('rightAvoidVp') rightAvoidVp: number = 0;
  @StorageProp('isLandscape') isLandscape: boolean = false;
  @StorageProp('openNewDocSeq') @Watch('onExternalNewDocTrigger') openNewDocSeq: number = 0;
  @StorageProp('openWebClipSeq') @Watch('onExternalClipTrigger') openWebClipSeq: number = 0;
  @StorageProp('appLang') appLang: ResolvedLanguage = 'zh-Hans';
  @StorageProp('appAccent') appAccent: string = '#0A59F7';
  @StorageProp('appAccentText') appAccentText: string = '#0A59F7';

  @State docs: Array<DocItem> = [];
  @State cloudFolders: Array<CloudFolderCardItem> = [];
  @State fullTextHits: Array<FullTextSearchHit> = [];
  @State autoFullTextFallback: boolean = false;
  @State filterKind: FilterKind = 'all';
  @State formatFilter: FormatFilterKind = 'all';
  @State showFormatFilterBar: boolean = false;
  @State showFilterPanel: boolean = false;
  @State folders: Array<ShelfFolder> = [];
  @State allTags: Array<string> = [];
  @State selectedFolderId: string = '';
  @State selectedTag: string = '';
  @State showNewFolderBar: boolean = false;
  @State editingFolderId: string = '';
  @State newFolderName: string = '';
  @State searchScope: 'title' | 'fulltext' = 'title';
  @State searchKeyword: string = '';
  @State showNewDocSheet: boolean = false;
  @State showClipSheet: boolean = false;
  @State clipUrlInput: string = '';
  @State clipping: boolean = false;
  @State newDocTitle: string = '';
  @State newDocTemplate: NewDocTemplate = 'blank';

  aboutToAppear(): void {
    this.lastHandledNewDocSeq = this.openNewDocSeq;
    this.lastHandledClipSeq = this.openWebClipSeq;
    this.reloadDocs();
    if (AppStorage.get<boolean>('pendingNewDoc') ?? false) {
      AppStorage.setOrCreate('pendingNewDoc', false);
      setTimeout(() => {
        this.openNewDocSheet();
      }, 100);
    }
  }

  aboutToDisappear(): void {
    if (this.searchDebounceTimer !== -1) {
      clearTimeout(this.searchDebounceTimer);
      this.searchDebounceTimer = -1;
    }
  }

  onExternalNewDocTrigger(): void {
    if (this.openNewDocSeq > this.lastHandledNewDocSeq) {
      this.lastHandledNewDocSeq = this.openNewDocSeq;
      AppStorage.setOrCreate('pendingNewDoc', false);
      this.openNewDocSheet();
    }
  }

  onExternalClipTrigger(): void {
    if (this.openWebClipSeq > this.lastHandledClipSeq) {
      this.lastHandledClipSeq = this.openWebClipSeq;
      this.openClipSheet();
    }
  }

  openNewDocSheet(): void {
    this.showClipSheet = false;
    this.newDocTitle = '';
    this.newDocTemplate = 'blank';
    this.showNewDocSheet = true;
  }

  openClipSheet(): void {
    this.showNewDocSheet = false;
    this.clipUrlInput = '';
    this.showClipSheet = true;
  }

  private handleDropEvent(event?: DragEvent): void {
    if (!event) {
      return;
    }
    const uiCtx: UIContext = this.getUIContext();
    extractDropRecordsWithRetry(
      event,
      (records: Array<unifiedDataChannel.UnifiedRecord>): boolean => {
        try {
          const fileUris: Array<string> = [];
          let handledUrl: string = '';
          let handledText: string = '';
          for (let i = 0; i < records.length; i++) {
            const rec: unifiedDataChannel.UnifiedRecord = records[i];
            const recType: string = rec.getType();
            if (recType === uniformTypeDescriptor.UniformDataType.FILE) {
              const uri: string = (rec as unifiedDataChannel.File).uri ?? '';
              if (uri.length > 0) {
                fileUris.push(uri);
              }
            } else if (recType === uniformTypeDescriptor.UniformDataType.HYPERLINK && handledUrl.length === 0) {
              handledUrl = ((rec as unifiedDataChannel.Hyperlink).url ?? '').trim();
            } else if (recType === uniformTypeDescriptor.UniformDataType.PLAIN_TEXT && handledText.length === 0) {
              handledText = ((rec as unifiedDataChannel.PlainText).textContent ?? '').trim();
            }
          }
          if (fileUris.length > 0) {
            void this.importDroppedUrisAsync(fileUris);
            return true;
          }
          const candidate: string = handledUrl.length > 0 ? handledUrl : handledText;
          if (candidate.length === 0) {
            return false;
          }
          const intent: ClipboardIntent | null = classifyClipboardText(candidate);
          if (!intent) {
            return false;
          }
          if (intent.kind === 'git_repo') {
            AppStorage.setOrCreate('pendingPrefillRepoUrl', intent.text);
            const prevSeq: number = AppStorage.get<number>('openAddRepoSeq') ?? 0;
            AppStorage.setOrCreate('openAddRepoSeq', prevSeq + 1);
            return true;
          }
          if (intent.kind === 'web_url') {
            this.openClipSheet();
            this.clipUrlInput = intent.text;
            return true;
          }
          const created: DocItem = StorageService.getInstance().createLocalDoc(
            intent.title.length > 0 ? intent.title : L('拖入笔记', this.appLang),
            intent.text
          );
          showToastMsg(uiCtx, L('已创建本地 Markdown 笔记', this.appLang));
          this.openReader(created);
          return true;
        } catch {
          return false;
        }
      },
      () => {
        showToastMsg(uiCtx, L('拖拽内容暂不支持', this.appLang));
      }
    );
  }

  private async importDroppedUrisAsync(uris: Array<string>): Promise<void> {
    const uiCtx: UIContext = this.getUIContext();
    const imported: Array<DocItem> = [];
    for (let i = 0; i < uris.length; i++) {
      try {
        const doc: DocItem | undefined = await ImportService.importExternalUriAsync(uris[i]);
        if (doc) {
          imported.push(doc);
        }
      } catch {
        // continue importing remaining dropped files
      }
    }
    if (imported.length > 0) {
      showToastMsg(uiCtx, Lf('已拖入 {0} 份文档', [String(imported.length)], this.appLang));
      if (imported.length === 1) {
        this.openReader(imported[0]);
      }
    } else {
      showToastMsg(uiCtx, L('拖拽内容暂不支持', this.appLang));
    }
  }

  private async confirmWebClip(): Promise<void> {
    if (this.clipping) {
      return;
    }
    const url: string = this.clipUrlInput.trim();
    if (url.length === 0) {
      showToastMsg(this.getUIContext(), L('请输入网页 URL', this.appLang));
      return;
    }
    this.clipping = true;
    try {
      const created: DocItem = await WebClipperService.clipUrlToLocalDoc(url);
      this.showClipSheet = false;
      showToastMsg(this.getUIContext(), Lf('已剪藏：{0}', [created.title], this.appLang));
      this.openReader(created);
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : L('剪藏失败', this.appLang);
      showToastMsg(this.getUIContext(), msg);
    } finally {
      this.clipping = false;
    }
  }

  private buildTemplateContent(title: string, tpl: NewDocTemplate): string {
    const now: Date = new Date();
    const y: number = now.getFullYear();
    const m: string = String(now.getMonth() + 1).padStart(2, '0');
    const d: string = String(now.getDate()).padStart(2, '0');
    const today: string = `${y}-${m}-${d}`;
    if (tpl === 'todo') {
      return `---\ndate: ${today}\ntags: [待办]\n---\n\n# ${title}\n\n## 今日清单\n\n- [ ] 待办事项 1\n- [ ] 待办事项 2\n\n## 备忘记录\n\n`;
    }
    if (tpl === 'tech') {
      return `---\ndate: ${today}\ntags: [笔记, 技术]\n---\n\n# ${title}\n\n> [!NOTE]\n> 在此填写背景摘要或核心结论。\n\n## 1. 背景与目标\n\n\n## 2. 实现方案\n\n\`\`\`typescript\n// 代码示例\n\`\`\`\n\n## 3. 验证清单\n\n- [ ] 验证项\n`;
    }
    return `# ${title}\n\n`;
  }

  private confirmCreateNewDoc(): void {
    const trimmed: string = this.newDocTitle.trim();
    const finalTitle: string = trimmed.length > 0 ? trimmed : L('未命名文档', this.appLang);
    const initialBody: string = this.buildTemplateContent(finalTitle, this.newDocTemplate);
    const created: DocItem = StorageService.getInstance().createLocalDoc(finalTitle, initialBody);
    this.showNewDocSheet = false;
    this.openReader(created, undefined, true);
  }

  private async handleSmartPaste(result: PasteButtonOnClickResult): Promise<void> {
    const uiCtx: UIContext = this.getUIContext();
    if (result !== PasteButtonOnClickResult.SUCCESS) {
      showToastMsg(uiCtx, L('未获取到剪贴板授权', this.appLang));
      return;
    }
    try {
      const pb: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
      const data: pasteboard.PasteData = await pb.getData();
      const text: string = data.getPrimaryText() ?? '';
      const intent: ClipboardIntent | null = classifyClipboardText(text);
      if (!intent) {
        showToastMsg(uiCtx, L('剪贴板为空或暂无文本内容', this.appLang));
        return;
      }
      if (intent.kind === 'git_repo') {
        AppStorage.setOrCreate('pendingPrefillRepoUrl', intent.text);
        const prevSeq: number = AppStorage.get<number>('openAddRepoSeq') ?? 0;
        AppStorage.setOrCreate('openAddRepoSeq', prevSeq + 1);
        showToastMsg(uiCtx, L('已识别 Git 仓库链接，请确认同步配置', this.appLang));
      } else if (intent.kind === 'web_url') {
        this.showNewDocSheet = false;
        this.clipUrlInput = intent.text;
        this.showClipSheet = true;
        showToastMsg(uiCtx, L('已识别网页链接，可直接剪藏', this.appLang));
      } else {
        const clipTitle: string = intent.title === '剪贴板笔记' ? L('剪贴板笔记', this.appLang) : intent.title;
        const created: DocItem = StorageService.getInstance().createLocalDoc(clipTitle, intent.text);
        showToastMsg(uiCtx, Lf('已从剪贴板新建：{0}', [created.title], this.appLang));
        this.openReader(created);
      }
    } catch {
      showToastMsg(uiCtx, L('读取剪贴板失败', this.appLang));
    }
  }

  private countTopSubDirs(docs: Array<DocItem>): number {
    const dirSet: Set<string> = new Set<string>();
    for (let i = 0; i < docs.length; i++) {
      const slashIdx: number = docs[i].relativePath.indexOf('/');
      if (slashIdx > 0) {
        dirSet.add(docs[i].relativePath.slice(0, slashIdx));
      }
    }
    return dirSet.size;
  }

  private buildCloudFolderCards(storage: StorageService): Array<CloudFolderCardItem> {
    const cards: Array<CloudFolderCardItem> = [];
    const repos: Array<RepoConfig> = storage.getRepos();
    for (let i = 0; i < repos.length; i++) {
      const r: RepoConfig = repos[i];
      const rDocs: Array<DocItem> = storage.getRepoDocs(r.id);
      if (rDocs.length > 0) {
        cards.push({
          id: r.id,
          kind: 'github',
          name: r.name,
          providerLabel: GitHubSyncService.getProviderLabel(r.provider),
          docCount: rDocs.length,
          subDirCount: this.countTopSubDirs(rDocs),
          lastSyncAt: r.lastSyncAt,
          hasUnreadUpdate: r.hasUnreadUpdate
        });
      }
    }
    const davs: Array<WebDavConfig> = storage.getWebDavConfigs();
    for (let i = 0; i < davs.length; i++) {
      const w: WebDavConfig = davs[i];
      const wDocs: Array<DocItem> = storage.getWebDavDocs(w.id);
      if (wDocs.length > 0) {
        cards.push({
          id: w.id,
          kind: 'webdav',
          name: w.name,
          providerLabel: 'WebDAV',
          docCount: wDocs.length,
          subDirCount: this.countTopSubDirs(wDocs),
          lastSyncAt: w.lastSyncAt,
          hasUnreadUpdate: w.hasUnreadUpdate
        });
      }
    }
    cards.sort((a: CloudFolderCardItem, b: CloudFolderCardItem) => b.lastSyncAt - a.lastSyncAt);
    return cards;
  }

  private openCloudFolder(folder: CloudFolderCardItem, initialViewMode?: 'tree' | 'flat'): void {
    const param: RepoNavParam = folder.kind === 'webdav'
      ? { webdavId: folder.id, initialViewMode: initialViewMode }
      : { repoId: folder.id, initialViewMode: initialViewMode };
    this.navPathStack.pushPathByName('RepoDetailPage', param);
  }

  private async openCloudFolderActionMenu(folder: CloudFolderCardItem): Promise<void> {
    const uiCtx: UIContext = this.getUIContext();
    const btns: Array<promptAction.Button> = [
      { text: L('立即同步', this.appLang), color: this.appAccentText },
      { text: L('平铺查看全部文档', this.appLang), color: this.appAccentText }
    ];
    const actions: Array<string> = ['sync', 'flat'];
    if (folder.hasUnreadUpdate) {
      btns.push({ text: L('标记已读', this.appLang), color: this.appAccentText });
      actions.push('read');
    }
    btns.push({ text: L('移除同步源', this.appLang), color: '#E84026' });
    actions.push('remove');

    const idx: number = await showActionMenuList(
      uiCtx,
      Lf('目录「{0}」', [folder.name.slice(0, 14)], this.appLang),
      btns
    );
    if (idx < 0 || idx >= actions.length) {
      return;
    }
    const action: string = actions[idx];
    const storage: StorageService = StorageService.getInstance();
    if (action === 'sync') {
      showToastMsg(uiCtx, L('正在同步...', this.appLang));
      if (folder.kind === 'webdav') {
        const cfg: WebDavConfig | undefined = storage.getWebDavById(folder.id);
        if (cfg) {
          const res = await WebDavSyncService.syncWebDav(cfg, true);
          showToastMsg(uiCtx, res.message);
        }
      } else {
        const repo: RepoConfig | undefined = storage.getRepoById(folder.id);
        if (repo) {
          const res = await GitHubSyncService.syncRepo(repo, true);
          showToastMsg(uiCtx, res.message);
        }
      }
    } else if (action === 'flat') {
      this.openCloudFolder(folder, 'flat');
    } else if (action === 'read') {
      if (folder.kind === 'webdav') {
        storage.markWebDavRead(folder.id);
      } else {
        storage.markRepoRead(folder.id);
      }
      showToastMsg(uiCtx, L('已标记已读', this.appLang));
    } else if (action === 'remove') {
      const ok: boolean = await confirmActionDialog(
        uiCtx,
        Lf('移除同步源「{0}」？', [folder.name], this.appLang),
        L('将删除该同步源配置、本地离线缓存与凭据，不可撤销。', this.appLang),
        L('移除', this.appLang),
        L('取消', this.appLang)
      );
      if (!ok) {
        return;
      }
      if (folder.kind === 'webdav') {
        storage.deleteWebDavConfig(folder.id);
        TokenVaultService.removeWebDavPassword(folder.id);
        showToastMsg(uiCtx, Lf('已移除网盘 {0}', [folder.name], this.appLang));
      } else {
        storage.deleteRepo(folder.id);
        TokenVaultService.removeToken(folder.id);
        showToastMsg(uiCtx, Lf('已移除仓库 {0}', [folder.name], this.appLang));
      }
    }
  }

  reloadDocs(): void {
    const storage: StorageService = StorageService.getInstance();
    this.folders = storage.getFolders();
    this.allTags = storage.getAllTags();
    if (this.selectedFolderId.length > 0 && !this.folders.some((f: ShelfFolder) => f.id === this.selectedFolderId)) {
      this.selectedFolderId = '';
    }
    if (this.selectedTag.length > 0 && this.allTags.indexOf(this.selectedTag) < 0) {
      this.selectedTag = '';
    }
    const fk: FilterKind = this.filterKind;
    const ff: FormatFilterKind = this.formatFilter;
    const fid: string = this.selectedFolderId;
    const tagLower: string = this.selectedTag.toLowerCase();
    const trimmedKw: string = this.searchKeyword.trim();
    const myReqSeq: number = ++this.searchReqSeq;
    if (trimmedKw.length > 0 && this.searchScope === 'fulltext') {
      storage.searchFullTextAsync(trimmedKw).then((rawHits: Array<FullTextSearchHit>) => {
        if (myReqSeq !== this.searchReqSeq) {
          return;
        }
        this.fullTextHits = rawHits.filter((h: FullTextSearchHit) => matchesShelfFilters(h.doc, fk, ff, fid, tagLower));
      }).catch(() => {
        // ignore async search failure
      });
    } else {
      this.fullTextHits = [];
    }

    let list: Array<DocItem> = [];
    if (fk === 'local') {
      list = storage.getLocalDocs();
    } else if (fk === 'cloud') {
      list = storage.getCloudDocs();
    } else if (fk === 'recent') {
      list = storage.getRecentDocs();
    } else if (fk === 'favorite') {
      list = storage.getFavoriteDocs();
    } else {
      list = storage.getAllShelfDocs();
    }
    const fmtSet: Set<DocFileFormat> = new Set<DocFileFormat>();
    for (let i = 0; i < list.length; i++) {
      fmtSet.add(resolveDocFormat(list[i]));
    }
    this.showFormatFilterBar = fmtSet.size >= 2;
    let activeFormatFilter: FormatFilterKind = ff;
    if (!this.showFormatFilterBar && activeFormatFilter !== 'all') {
      activeFormatFilter = 'all';
      this.formatFilter = 'all';
    }
    if (activeFormatFilter !== 'all' || fid.length > 0 || tagLower.length > 0) {
      list = list.filter((d: DocItem) => matchesShelfFilters(d, 'all', activeFormatFilter, fid, tagLower));
    }
    const kw: string = trimmedKw.toLowerCase();
    if (kw.length > 0) {
      list = list.filter((d: DocItem) =>
        d.title.toLowerCase().includes(kw) || d.relativePath.toLowerCase().includes(kw)
      );
    }
    if (trimmedKw.length > 0 && this.searchScope === 'title' && list.length === 0) {
      this.autoFullTextFallback = false;
      storage.searchFullTextAsync(trimmedKw).then((rawHits: Array<FullTextSearchHit>) => {
        if (myReqSeq !== this.searchReqSeq) {
          return;
        }
        const hits: Array<FullTextSearchHit> = rawHits
          .filter((h: FullTextSearchHit) => matchesShelfFilters(h.doc, fk, activeFormatFilter, fid, tagLower));
        this.fullTextHits = hits;
        this.autoFullTextFallback = hits.length > 0;
      }).catch(() => {
        // ignore async fallback search failure
      });
    } else {
      this.autoFullTextFallback = false;
    }
    const groupCloudAsFolders: boolean =
      (this.filterKind === 'all' || this.filterKind === 'cloud') &&
      this.formatFilter === 'all' &&
      this.selectedFolderId.length === 0 &&
      this.selectedTag.length === 0 &&
      trimmedKw.length === 0;
    if (groupCloudAsFolders) {
      this.cloudFolders = this.buildCloudFolderCards(storage);
      this.docs = this.filterKind === 'cloud'
        ? []
        : list.filter((d: DocItem) => d.sourceType === 'local' || d.sourceType === 'builtin');
    } else {
      this.cloudFolders = [];
      this.docs = list;
    }
    this.docsDataSource.setData(this.docs);
  }

  private activeSecondaryFilterCount(): number {
    let count: number = 0;
    if (this.formatFilter !== 'all') {
      count += 1;
    }
    if (this.selectedFolderId.length > 0) {
      count += 1;
    }
    if (this.selectedTag.length > 0) {
      count += 1;
    }
    return count;
  }

  private clearSecondaryFilters(): void {
    this.formatFilter = 'all';
    this.selectedFolderId = '';
    this.selectedTag = '';
    this.reloadDocs();
  }

  private formatFilterLabel(kind: FormatFilterKind): string {
    if (kind === 'md') return 'MD';
    if (kind === 'svg') return 'SVG';
    if (kind === 'pdf') return 'PDF';
    if (kind === 'codetext') return L('代码文本', this.appLang);
    if (kind === 'tableweb') return L('表格网页', this.appLang);
    return L('全部格式', this.appLang);
  }

  private selectedFolderName(): string {
    const found: ShelfFolder | undefined = this.folders.find((f: ShelfFolder) => f.id === this.selectedFolderId);
    return found ? found.name : '';
  }

  private submitFolderInput(): void {
    const name: string = this.newFolderName.trim();
    if (name.length === 0) {
      return;
    }
    if (this.editingFolderId.length > 0) {
      const ok: boolean = StorageService.getInstance().renameFolder(this.editingFolderId, name);
      if (ok) {
        showToastMsg(this.getUIContext(), L('已重命名分组', this.appLang));
      }
      this.pendingAssignDocId = '';
    } else {
      const created: ShelfFolder = StorageService.getInstance().createFolder(name);
      if (this.pendingAssignDocId.length > 0) {
        StorageService.getInstance().assignDocFolder(this.pendingAssignDocId, created.id);
        showToastMsg(this.getUIContext(), Lf('已创建并移至「{0}」', [created.name], this.appLang));
        this.pendingAssignDocId = '';
      }
    }
    this.editingFolderId = '';
    this.newFolderName = '';
    this.showNewFolderBar = false;
  }

  private async openDocActionMenu(doc: DocItem): Promise<void> {
    const uiCtx: UIContext = this.getUIContext();
    const btns: Array<promptAction.Button> = [];
    const actions: Array<string> = [];
    if (doc.sourceType !== 'github' && isEditableFormat(resolveDocFormat(doc))) {
      btns.push({ text: L('直接编辑', this.appLang), color: this.appAccentText });
      actions.push('edit');
    }
    btns.push({ text: L('移至分组', this.appLang), color: this.appAccentText });
    actions.push('folder');
    btns.push({ text: L('分享原文件', this.appLang), color: this.appAccentText });
    actions.push('share');
    if (doc.sourceType === 'local' || doc.sourceType === 'builtin') {
      btns.push({ text: L('移除文档', this.appLang), color: '#E84026' });
      actions.push('delete');
    }
    const idx: number = await showActionMenuList(
      uiCtx,
      Lf('操作「{0}」', [doc.title.slice(0, 14)], this.appLang),
      btns
    );
    if (idx < 0 || idx >= actions.length) {
      return;
    }
    const action: string = actions[idx];
    if (action === 'edit') {
      this.openReader(doc, undefined, true);
    } else if (action === 'folder') {
      await this.openAssignFolderMenu(doc);
    } else if (action === 'share') {
      try {
        const hostCtx: common.UIAbilityContext = uiCtx.getHostContext() as common.UIAbilityContext;
        await ExportService.shareOriginalFile(hostCtx, doc);
      } catch (err) {
        const msg: string = err instanceof Error ? err.message : L('操作失败', this.appLang);
        showToastMsg(uiCtx, Lf('分享失败: {0}', [msg], this.appLang));
      }
    } else if (action === 'delete') {
      const ok: boolean = await confirmActionDialog(
        uiCtx,
        Lf('移除文档「{0}」？', [doc.title.slice(0, 18)], this.appLang),
        L('移除后本地文件与相关书签批注将一并删除，不可撤销。', this.appLang),
        L('移除', this.appLang),
        L('取消', this.appLang)
      );
      if (!ok) {
        return;
      }
      StorageService.getInstance().deleteLocalDoc(doc.id);
      showToastMsg(uiCtx, L('已移除文档', this.appLang));
    }
  }

  private async openFolderActionMenu(folder: ShelfFolder): Promise<void> {
    const uiCtx: UIContext = this.getUIContext();
    try {
      const res = await uiCtx.getPromptAction().showActionMenu({
        title: Lf('分组「{0}」', [folder.name], this.appLang),
        buttons: [
          { text: L('重命名分组', this.appLang), color: this.appAccentText },
          { text: L('删除分组（保留文档）', this.appLang), color: '#E84026' }
        ]
      });
      if (res.index === 0) {
        this.editingFolderId = folder.id;
        this.newFolderName = folder.name;
        this.showNewFolderBar = true;
        this.showFilterPanel = true;
      } else if (res.index === 1) {
        StorageService.getInstance().deleteFolder(folder.id);
        if (this.selectedFolderId === folder.id) {
          this.selectedFolderId = '';
        }
        if (this.editingFolderId === folder.id) {
          this.editingFolderId = '';
          this.newFolderName = '';
          this.showNewFolderBar = false;
        }
        showToastMsg(uiCtx, Lf('已删除分组「{0}」', [folder.name], this.appLang));
      }
    } catch {
      // cancelled action menu
    }
  }

  private openReader(doc: DocItem, initialSearchKeyword?: string, openInEditMode: boolean = false): void {
    const param: ReaderNavParam = {
      docId: doc.id,
      initialSearchKeyword: initialSearchKeyword,
      openInEditMode: openInEditMode
    };
    const targetPage: string = resolveDocFormat(doc) === 'pdf' ? 'PdfReaderPage' : 'ReaderPage';
    this.navPathStack.pushPathByName(targetPage, param);
  }

  private sourceLabel(doc: DocItem): string {
    if (doc.sourceType === 'builtin') {
      return L('内置示例', this.appLang);
    }
    if (doc.sourceType === 'github') {
      const repo: RepoConfig | undefined = StorageService.getInstance().getRepoById(doc.repoId);
      if (repo) {
        return repo.name.length > 12 ? GitHubSyncService.getProviderLabel(repo.provider) : repo.name;
      }
      return L('Git 仓库', this.appLang);
    }
    if (doc.sourceType === 'webdav') {
      const dav: WebDavConfig | undefined = doc.webdavId ? StorageService.getInstance().getWebDavById(doc.webdavId) : undefined;
      const base: string = dav ? (dav.name.length > 12 ? 'WebDAV' : dav.name) : 'WebDAV';
      return doc.localModified ? `${base} · ${L('待同步', this.appLang)}` : base;
    }
    return L('本地', this.appLang);
  }

  @Builder
  private filterChip(labelKey: string, kind: FilterKind) {
    Text(L(labelKey, this.appLang))
      .fontSize(13)
      .fontWeight(this.filterKind === kind ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.filterKind === kind ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.filterKind === kind ? this.appAccent : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .borderRadius(16)
      .onClick(() => {
        this.filterKind = kind;
        this.reloadDocs();
      })
  }

  @Builder
  private formatFilterChip(labelKey: string, kind: FormatFilterKind) {
    Text(kind === 'md' || kind === 'svg' || kind === 'pdf' ? labelKey : L(labelKey, this.appLang))
      .fontSize(12)
      .fontWeight(this.formatFilter === kind ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.formatFilter === kind ? this.appAccentText : $r('sys.color.font_secondary'))
      .backgroundColor(this.formatFilter === kind ? $r('sys.color.comp_background_list_card') : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .borderRadius(12)
      .border({
        width: 1,
        color: this.formatFilter === kind ? this.appAccent : Color.Transparent
      })
      .onClick(() => {
        this.formatFilter = kind;
        this.reloadDocs();
      })
  }

  @Builder
  private searchScopeChip(labelKey: string, scope: 'title' | 'fulltext') {
    Text(L(labelKey, this.appLang))
      .fontSize(12)
      .fontWeight(this.searchScope === scope ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.searchScope === scope ? this.appAccentText : $r('sys.color.font_secondary'))
      .backgroundColor(this.searchScope === scope ? $r('sys.color.comp_background_list_card') : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 12, right: 12, top: 5, bottom: 5 })
      .borderRadius(14)
      .border({
        width: 1,
        color: this.searchScope === scope ? this.appAccent : Color.Transparent
      })
      .onClick(() => {
        this.searchScope = scope;
        this.reloadDocs();
      })
  }

  @Builder
  private templateChip(labelKey: string, kind: NewDocTemplate) {
    Text(L(labelKey, this.appLang))
      .fontSize(13)
      .fontWeight(this.newDocTemplate === kind ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.newDocTemplate === kind ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.newDocTemplate === kind ? this.appAccent : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .borderRadius(14)
      .onClick(() => {
        this.newDocTemplate = kind;
      })
  }

  @Builder
  private activeFilterPill(kind: 'format' | 'folder' | 'tag', onRemove: () => void) {
    Row({ space: 4 }) {
      Text(kind === 'format'
        ? this.formatFilterLabel(this.formatFilter)
        : (kind === 'folder' ? `📁 ${this.selectedFolderName()}` : `#${this.selectedTag}`))
        .fontSize(11)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.appAccentText)
      SymbolGlyph($r('sys.symbol.xmark'))
        .fontSize(10)
        .fontColor([this.appAccentText])
    }
    .padding({ left: 9, right: 7, top: 4, bottom: 4 })
    .backgroundColor($r('sys.color.comp_background_list_card'))
    .border({ width: 1, color: this.appAccent })
    .borderRadius(12)
    .onClick(() => {
      onRemove();
    })
  }

  @Builder
  private newDocSheetBuilder() {
    Scroll() {
      Column() {
        Column({ space: 14 }) {
          Text(L('新建本地 Markdown 文档', this.appLang))
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('sys.color.font_primary'))
            .width('100%')

          Column({ space: 8 }) {
            Text(L('文档标题', this.appLang))
              .fontSize(13)
              .fontColor($r('sys.color.font_secondary'))
            TextInput({ placeholder: L('输入文档标题，如 会议纪要 / 学习笔记', this.appLang), text: this.newDocTitle })
              .height(42)
              .backgroundColor($r('sys.color.comp_background_list_card'))
              .borderRadius(12)
              .onChange((val: string) => {
                this.newDocTitle = val;
              })
              .onSubmit(() => {
                this.confirmCreateNewDoc();
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          Column({ space: 8 }) {
            Text(L('初始模板', this.appLang))
              .fontSize(13)
              .fontColor($r('sys.color.font_secondary'))
            Row({ space: 8 }) {
              this.templateChip('空白笔记', 'blank')
              this.templateChip('待办清单', 'todo')
              this.templateChip('技术文档', 'tech')
            }
            .width('100%')
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          Row({ space: 10 }) {
            Button(L('取消', this.appLang))
              .layoutWeight(1)
              .height(42)
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .fontColor($r('sys.color.font_primary'))
              .onClick(() => {
                this.showNewDocSheet = false;
              })
            Button(L('创建并开始编辑', this.appLang))
              .layoutWeight(2)
              .height(42)
              .backgroundColor(this.appAccent)
              .fontColor($r('sys.color.font_on_primary'))
              .onClick(() => {
                this.confirmCreateNewDoc();
              })
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: 620 })
        .padding({
          left: Math.max(18, this.leftAvoidVp + 12),
          right: Math.max(18, this.rightAvoidVp + 12),
          top: 18,
          bottom: 28
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    .backgroundColor($r('sys.color.background_secondary'))
  }

  @Builder
  private clipSheetBuilder() {
    Scroll() {
      Column() {
        Column({ space: 14 }) {
          Text(L('网页剪藏为离线 Markdown', this.appLang))
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('sys.color.font_primary'))
            .width('100%')

          Text(L('输入技术博客或文档网页链接，自动提取标题与正文并保存为本地离线 .md', this.appLang))
            .fontSize(12)
            .fontColor($r('sys.color.font_secondary'))
            .width('100%')

          TextInput({ placeholder: 'https://example.com/article', text: this.clipUrlInput })
            .height(42)
            .backgroundColor($r('sys.color.comp_background_list_card'))
            .borderRadius(12)
            .onChange((val: string) => {
              this.clipUrlInput = val;
            })
            .onSubmit(() => {
              this.confirmWebClip();
            })

          Row({ space: 10 }) {
            Button(L('取消', this.appLang))
              .layoutWeight(1)
              .height(42)
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .fontColor($r('sys.color.font_primary'))
              .onClick(() => {
                this.showClipSheet = false;
              })
            Button(L(this.clipping ? '正在剪藏...' : '抓取并保存', this.appLang))
              .layoutWeight(2)
              .height(42)
              .backgroundColor(this.appAccent)
              .fontColor($r('sys.color.font_on_primary'))
              .enabled(!this.clipping)
              .onClick(() => {
                this.confirmWebClip();
              })
          }
          .width('100%')
        }
        .width('100%')
        .constraintSize({ maxWidth: 620 })
        .padding({
          left: Math.max(18, this.leftAvoidVp + 12),
          right: Math.max(18, this.rightAvoidVp + 12),
          top: 18,
          bottom: 28
        })
      }
      .width('100%')
      .alignItems(HorizontalAlign.Center)
    }
    .width('100%')
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    .backgroundColor($r('sys.color.background_secondary'))
  }

  private async openAssignFolderMenu(doc: DocItem): Promise<void> {
    if (this.folders.length === 0) {
      this.pendingAssignDocId = doc.id;
      this.showFilterPanel = true;
      this.editingFolderId = '';
      this.newFolderName = '';
      this.showNewFolderBar = true;
      this.scroller.scrollEdge(Edge.Top);
      showToastMsg(this.getUIContext(), L('请先创建一个自定义分组', this.appLang));
      return;
    }
    const uiCtx: UIContext = this.getUIContext();
    try {
      const title: string = Lf('移动「{0}」至分组', [doc.title.slice(0, 12)], this.appLang);
      const btns: Array<promptAction.Button> = [{ text: L('移出当前分组', this.appLang), color: $r('sys.color.font_secondary') }];
      const shownCount: number = Math.min(4, this.folders.length);
      for (let i = 0; i < shownCount; i++) {
        btns.push({ text: this.folders[i].name, color: this.appAccentText });
      }
      const createIdx: number = btns.length;
      btns.push({ text: L('+ 新建分组并移入', this.appLang), color: this.appAccentText });
      const chosen: number = await showActionMenuList(uiCtx, title, btns);
      if (chosen === 0) {
        StorageService.getInstance().assignDocFolder(doc.id, '');
        showToastMsg(uiCtx, L('已移出分组', this.appLang));
      } else if (chosen === createIdx) {
        this.pendingAssignDocId = doc.id;
        this.showFilterPanel = true;
        this.editingFolderId = '';
        this.newFolderName = '';
        this.showNewFolderBar = true;
        this.scroller.scrollEdge(Edge.Top);
      } else if (chosen > 0 && chosen - 1 < shownCount) {
        const target: ShelfFolder = this.folders[chosen - 1];
        StorageService.getInstance().assignDocFolder(doc.id, target.id);
        showToastMsg(uiCtx, Lf('已移至「{0}」', [target.name], this.appLang));
      }
    } catch {
      // cancelled
    }
  }

  @Builder
  private swipeFolderAction(doc: DocItem) {
    Button() {
      SymbolGlyph($r('sys.symbol.folder_fill'))
        .fontSize(20)
        .fontColor([$r('sys.color.icon_on_primary')])
    }
    .width(64)
    .height('100%')
    .backgroundColor(this.appAccent)
    .borderRadius(18)
    .margin({ right: 8 })
    .accessibilityText(L('移至分组', this.appLang))
    .onClick(() => {
      this.openAssignFolderMenu(doc);
    })
  }

  @Builder
  private swipeDeleteAction(doc: DocItem) {
    if (doc.sourceType === 'local' || doc.sourceType === 'builtin') {
      Button() {
        SymbolGlyph($r('sys.symbol.trash'))
          .fontSize(20)
          .fontColor([$r('sys.color.icon_on_primary')])
      }
      .width(64)
      .height('100%')
      .backgroundColor($r('sys.color.alert'))
      .borderRadius(18)
      .margin({ left: 8 })
      .accessibilityText(L('移除文档', this.appLang))
      .onClick(async () => {
        const ok: boolean = await confirmActionDialog(
          this.getUIContext(),
          Lf('移除文档「{0}」？', [doc.title.slice(0, 18)], this.appLang),
          L('移除后本地文件与相关书签批注将一并删除，不可撤销。', this.appLang),
          L('移除', this.appLang),
          L('取消', this.appLang)
        );
        if (!ok) {
          return;
        }
        StorageService.getInstance().deleteLocalDoc(doc.id);
        showToastMsg(this.getUIContext(), L('已移除文档', this.appLang));
      })
    }
  }

  build() {
    Stack() {
    Column() {
      List({ scroller: this.scroller, space: 10 }) {
      ListItem() {
        Column({ space: 10 }) {
          Row({ space: 8 }) {
            Search({ value: this.searchKeyword, placeholder: L('搜索标题，或切换全文检索...', this.appLang) })
              .height(44)
              .layoutWeight(1)
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .onChange((val: string) => {
                this.searchKeyword = val;
                if (this.searchDebounceTimer !== -1) {
                  clearTimeout(this.searchDebounceTimer);
                  this.searchDebounceTimer = -1;
                }
                if (val.trim().length === 0) {
                  this.reloadDocs();
                } else {
                  this.searchDebounceTimer = setTimeout(() => {
                    this.searchDebounceTimer = -1;
                    this.reloadDocs();
                  }, 300);
                }
              })

            // Recreate PasteButton on accent change so security component stays static per instance.
            ForEach([this.appAccent], (accentHex: string) => {
              PasteButton({ icon: PasteIconStyle.LINES, buttonType: ButtonType.Circle })
                .width(44)
                .height(44)
                .iconSize(18)
                .iconColor($r('sys.color.icon_on_primary'))
                .backgroundColor(accentHex)
                .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                  this.handleSmartPaste(result);
                })
            }, (accentHex: string) => accentHex)
          }
          .width('100%')

          if (this.searchKeyword.trim().length > 0) {
            Row({ space: 8 }) {
              this.searchScopeChip('按标题', 'title')
              this.searchScopeChip('搜全文 (本地+GitHub)', 'fulltext')
              if (this.searchScope === 'fulltext') {
                Blank()
                Text(Lf('{0} 篇命中', [String(this.fullTextHits.length)], this.appLang))
                  .fontSize(12)
                  .fontColor($r('sys.color.font_tertiary'))
              }
            }
            .width('100%')
          }

          Row({ space: 8 }) {
            Scroll() {
              Row({ space: 8 }) {
                this.filterChip('全部', 'all')
                this.filterChip('本地', 'local')
                this.filterChip('云端', 'cloud')
                this.filterChip('最近', 'recent')
                this.filterChip('收藏', 'favorite')
              }
            }
            .layoutWeight(1)
            .align(Alignment.Start)
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })

            Row({ space: 4 }) {
              SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
                .fontSize(14)
                .fontColor([
                  (this.showFilterPanel || this.activeSecondaryFilterCount() > 0)
                    ? $r('sys.color.icon_on_primary')
                    : $r('sys.color.icon_secondary')
                ])
              Text(this.activeSecondaryFilterCount() > 0
                ? `${L('筛选', this.appLang)} · ${this.activeSecondaryFilterCount()}`
                : L('筛选', this.appLang))
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(
                  (this.showFilterPanel || this.activeSecondaryFilterCount() > 0)
                    ? $r('sys.color.font_on_primary')
                    : $r('sys.color.font_secondary')
                )
            }
            .padding({ left: 11, right: 11, top: 7, bottom: 7 })
            .backgroundColor(
              (this.showFilterPanel || this.activeSecondaryFilterCount() > 0)
                ? this.appAccent
                : $r('sys.color.comp_background_list_card')
            )
            .borderRadius(16)
            .onClick(() => {
              this.showFilterPanel = !this.showFilterPanel;
              if (!this.showFilterPanel) {
                this.showNewFolderBar = false;
                this.editingFolderId = '';
                this.pendingAssignDocId = '';
              }
            })
          }
          .width('100%')

          if (!this.showFilterPanel && this.activeSecondaryFilterCount() > 0) {
            Scroll() {
              Row({ space: 6 }) {
                if (this.formatFilter !== 'all') {
                  this.activeFilterPill('format', () => {
                    this.formatFilter = 'all';
                    this.reloadDocs();
                  })
                }
                if (this.selectedFolderId.length > 0 && this.selectedFolderName().length > 0) {
                  this.activeFilterPill('folder', () => {
                    this.selectedFolderId = '';
                    this.reloadDocs();
                  })
                }
                if (this.selectedTag.length > 0) {
                  this.activeFilterPill('tag', () => {
                    this.selectedTag = '';
                    this.reloadDocs();
                  })
                }
                if (this.activeSecondaryFilterCount() >= 2) {
                  Text(L('重置', this.appLang))
                    .fontSize(11)
                    .fontColor($r('sys.color.font_tertiary'))
                    .padding({ left: 6, right: 6, top: 4, bottom: 4 })
                    .onClick(() => {
                      this.clearSecondaryFilters();
                    })
                }
              }
            }
            .align(Alignment.Start)
            .scrollable(ScrollDirection.Horizontal)
            .scrollBar(BarState.Off)
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            .width('100%')
          }

          if (this.showFilterPanel) {
            Column({ space: 10 }) {
              Row({ space: 8 }) {
                Text(L('筛选', this.appLang))
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Blank()
                if (this.activeSecondaryFilterCount() > 0) {
                  Text(L('重置', this.appLang))
                    .fontSize(12)
                    .fontColor(this.appAccentText)
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .onClick(() => {
                      this.clearSecondaryFilters();
                    })
                }
                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph($r('sys.symbol.xmark'))
                    .fontSize(13)
                    .fontColor([$r('sys.color.icon_secondary')])
                }
                .width(24)
                .height(24)
                .responseRegion({ x: -10, y: -10, width: 44, height: 44 })
                .accessibilityText(L('收起筛选', this.appLang))
                .backgroundColor($r('sys.color.comp_background_tertiary'))
                .onClick(() => {
                  this.showFilterPanel = false;
                  this.showNewFolderBar = false;
                  this.editingFolderId = '';
                  this.pendingAssignDocId = '';
                })
              }
              .width('100%')

              if (this.showFormatFilterBar) {
                Column({ space: 6 }) {
                  Text(L('格式', this.appLang))
                    .fontSize(11)
                    .fontColor($r('sys.color.font_tertiary'))
                  Scroll() {
                    Row({ space: 6 }) {
                      this.formatFilterChip('全部格式', 'all')
                      this.formatFilterChip('MD', 'md')
                      this.formatFilterChip('SVG', 'svg')
                      this.formatFilterChip('PDF', 'pdf')
                      this.formatFilterChip('代码文本', 'codetext')
                      this.formatFilterChip('表格网页', 'tableweb')
                    }
                  }
                  .align(Alignment.Start)
                  .scrollable(ScrollDirection.Horizontal)
                  .scrollBar(BarState.Off)
                  .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
                  .width('100%')
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }

              Column({ space: 6 }) {
                Row() {
                  Text(L('分组', this.appLang))
                    .fontSize(11)
                    .fontColor($r('sys.color.font_tertiary'))
                  Blank()
                  if (this.folders.length > 0) {
                    Text(L('长按管理', this.appLang))
                      .fontSize(11)
                      .fontColor($r('sys.color.font_tertiary'))
                  }
                }
                .width('100%')

                Scroll() {
                  Row({ space: 6 }) {
                    Text(L('+ 分组', this.appLang))
                      .fontSize(11)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.appAccentText)
                      .backgroundColor($r('sys.color.comp_background_tertiary'))
                      .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                      .borderRadius(11)
                      .onClick(() => {
                        if (this.showNewFolderBar && this.editingFolderId.length === 0) {
                          this.showNewFolderBar = false;
                          this.pendingAssignDocId = '';
                        } else {
                          this.editingFolderId = '';
                          this.newFolderName = '';
                          this.showNewFolderBar = true;
                        }
                      })

                    ForEach(this.folders, (f: ShelfFolder) => {
                      Row() {
                        Text(`📁 ${f.name}`)
                          .fontSize(11)
                          .fontWeight(this.selectedFolderId === f.id ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor(this.selectedFolderId === f.id ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
                      }
                      .backgroundColor(this.selectedFolderId === f.id ? this.appAccent : $r('sys.color.comp_background_tertiary'))
                      .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                      .borderRadius(11)
                      .gesture(
                        GestureGroup(GestureMode.Exclusive,
                          LongPressGesture({ repeat: false, duration: 400 })
                            .onAction(() => {
                              this.openFolderActionMenu(f);
                            }),
                          TapGesture({ count: 1 })
                            .onAction(() => {
                              this.selectedTag = '';
                              this.selectedFolderId = this.selectedFolderId === f.id ? '' : f.id;
                              this.reloadDocs();
                            })
                        )
                      )
                    }, (f: ShelfFolder) => `${f.id}_${f.name}`)
                  }
                }
                .align(Alignment.Start)
                .scrollable(ScrollDirection.Horizontal)
                .scrollBar(BarState.Off)
                .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
                .width('100%')

                if (this.showNewFolderBar) {
                  Row({ space: 6 }) {
                    TextInput({
                      placeholder: L(this.editingFolderId.length > 0 ? '输入新的分组名称...' : '输入新分组名称...', this.appLang),
                      text: this.newFolderName
                    })
                      .layoutWeight(1)
                      .height(34)
                      .backgroundColor($r('sys.color.comp_background_tertiary'))
                      .borderRadius(10)
                      .onChange((val: string) => {
                        this.newFolderName = val;
                      })
                      .onSubmit(() => {
                        this.submitFolderInput();
                      })
                    Button(L(this.editingFolderId.length > 0 ? '保存' : '创建', this.appLang))
                      .height(34)
                      .fontSize(12)
                      .backgroundColor(this.appAccent)
                      .fontColor($r('sys.color.font_on_primary'))
                      .onClick(() => {
                        this.submitFolderInput();
                      })
                    Button({ type: ButtonType.Circle }) {
                      SymbolGlyph($r('sys.symbol.xmark'))
                        .fontSize(13)
                        .fontColor([$r('sys.color.icon_secondary')])
                    }
                    .width(30)
                    .height(30)
                    .responseRegion({ x: -7, y: -7, width: 44, height: 44 })
                    .accessibilityText(L('取消', this.appLang))
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .onClick(() => {
                      this.showNewFolderBar = false;
                      this.editingFolderId = '';
                      this.newFolderName = '';
                      this.pendingAssignDocId = '';
                    })
                  }
                  .width('100%')
                }
              }
              .width('100%')
              .alignItems(HorizontalAlign.Start)

              if (this.allTags.length > 0) {
                Column({ space: 6 }) {
                  Text(L('标签', this.appLang))
                    .fontSize(11)
                    .fontColor($r('sys.color.font_tertiary'))
                  Scroll() {
                    Row({ space: 6 }) {
                      ForEach(this.allTags, (tag: string) => {
                        Text(`#${tag}`)
                          .fontSize(11)
                          .fontWeight(this.selectedTag === tag ? FontWeight.Medium : FontWeight.Normal)
                          .fontColor(this.selectedTag === tag ? $r('sys.color.font_on_primary') : this.appAccentText)
                          .backgroundColor(this.selectedTag === tag ? this.appAccent : $r('sys.color.comp_background_tertiary'))
                          .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                          .borderRadius(11)
                          .onClick(() => {
                            this.selectedFolderId = '';
                            this.selectedTag = this.selectedTag === tag ? '' : tag;
                            this.reloadDocs();
                          })
                      }, (tag: string) => tag)
                    }
                  }
                  .align(Alignment.Start)
                  .scrollable(ScrollDirection.Horizontal)
                  .scrollBar(BarState.Off)
                  .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
                  .width('100%')
                }
                .width('100%')
                .alignItems(HorizontalAlign.Start)
              }
            }
            .width('100%')
            .padding(12)
            .backgroundColor($r('sys.color.comp_background_list_card'))
            .borderRadius(16)
          }
        }
        .width('100%')
        .constraintSize({ maxWidth: 760 })
        .padding({ top: HDS_TITLE_BAR_HEIGHT_VP + this.topAvoidVp + 6, bottom: 4 })
      }

      if (this.searchKeyword.trim().length > 0 && (this.searchScope === 'fulltext' || this.autoFullTextFallback)) {
        if (this.autoFullTextFallback) {
          ListItem() {
            Text(Lf('标题无匹配，已自动展示正文命中（{0} 篇）', [String(this.fullTextHits.length)], this.appLang))
              .fontSize(12)
              .fontColor(this.appAccentText)
              .width('100%')
              .constraintSize({ maxWidth: 760 })
              .padding({ left: 4, right: 4, bottom: 2 })
          }
        }
        if (this.fullTextHits.length === 0) {
          ListItem() {
            Column({ space: 10 }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(44)
                .fontColor([$r('sys.color.icon_secondary')])
              Text(L('未在文档正文或标题中找到匹配', this.appLang))
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.font_primary'))
              Text(L('已扫描所有本地文档与已同步的 GitHub 仓库文档', this.appLang))
                .fontSize(13)
                .fontColor($r('sys.color.font_tertiary'))
                .textAlign(TextAlign.Center)
            }
            .width('100%')
            .constraintSize({ maxWidth: 760 })
            .padding({ top: 56, bottom: 56, left: 24, right: 24 })
            .alignItems(HorizontalAlign.Center)
          }
        } else {
          ForEach(this.fullTextHits, (hit: FullTextSearchHit) => {
            ListItem() {
              Column({ space: 8 }) {
                Row({ space: 10 }) {
                  SymbolGlyph(hit.doc.sourceType === 'github' ? $r('sys.symbol.cloud') : getFormatSymbol(resolveDocFormat(hit.doc)))
                    .fontSize(20)
                    .fontColor([this.appAccentText])
                  Text(hit.doc.title)
                    .fontSize(15)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_primary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  Text(getFormatBadgeLabel(resolveDocFormat(hit.doc), hit.doc.fileName))
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.appAccentText)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                    .borderRadius(5)
                  Text(this.sourceLabel(hit.doc))
                    .fontSize(11)
                    .fontColor(this.appAccentText)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .borderRadius(6)
                }
                .width('100%')

                Row({ space: 8 }) {
                  Text(hit.doc.relativePath)
                    .fontSize(11)
                    .fontColor($r('sys.color.font_tertiary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  Text(hit.matchCount > 0 ? Lf('命中 {0} 处', [String(hit.matchCount)], this.appLang) : L('标题匹配', this.appLang))
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.appAccentText)
                }
                .width('100%')

                if (hit.snippet.length > 0) {
                  Text(hit.snippet)
                    .fontSize(13)
                    .fontColor($r('sys.color.font_secondary'))
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .width('100%')
                    .padding({ left: 10, right: 10, top: 7, bottom: 7 })
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .borderRadius(10)
                }
              }
              .width('100%')
              .constraintSize({ maxWidth: 760 })
              .padding(14)
              .backgroundColor($r('sys.color.comp_background_list_card'))
              .borderRadius(20)
              .gesture(
                GestureGroup(GestureMode.Exclusive,
                  LongPressGesture({ repeat: false, duration: 400 })
                    .onAction(() => {
                      this.openDocActionMenu(hit.doc);
                    }),
                  TapGesture({ count: 1 })
                    .onAction(() => {
                      this.openReader(hit.doc, this.searchKeyword.trim());
                    })
                )
              )
            }
          }, (hit: FullTextSearchHit) => `${hit.doc.id}_${hit.matchCount}_${hit.snippet.length}`)
        }
      } else if (this.docs.length === 0 && this.cloudFolders.length === 0) {
        ListItem() {
          Column({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.book_pages'))
              .fontSize(48)
              .fontColor([$r('sys.color.icon_secondary')])
            Text(L(this.searchKeyword ? '未找到匹配的文档' : '暂无文档', this.appLang))
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_primary'))
            Text(L('点击右上角按钮新建或导入文档，或前往「云同步」拉取仓库', this.appLang))
              .fontSize(13)
              .fontColor($r('sys.color.font_tertiary'))
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .constraintSize({ maxWidth: 760 })
          .padding({ top: 56, bottom: 56, left: 24, right: 24 })
          .alignItems(HorizontalAlign.Center)
        }
      } else {
        ForEach(this.cloudFolders, (folder: CloudFolderCardItem) => {
          ListItem() {
            Row({ space: 12 }) {
              if (folder.hasUnreadUpdate) {
                Badge({ value: '', style: { badgeSize: 8, badgeColor: $r('sys.color.warning') } }) {
                  Stack() {
                    SymbolGlyph($r('sys.symbol.folder_fill'))
                      .fontSize(22)
                      .fontColor([this.appAccentText])
                  }
                  .width(42)
                  .height(42)
                  .backgroundColor($r('sys.color.comp_background_tertiary'))
                  .borderRadius(12)
                }
              } else {
                Stack() {
                  SymbolGlyph($r('sys.symbol.folder_fill'))
                    .fontSize(22)
                    .fontColor([this.appAccentText])
                }
                .width(42)
                .height(42)
                .backgroundColor($r('sys.color.comp_background_tertiary'))
                .borderRadius(12)
              }

              Column({ space: 4 }) {
                Text(folder.name)
                  .fontSize(16)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })

                Row({ space: 6 }) {
                  Text(folder.providerLabel)
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .fontColor(this.appAccentText)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                    .borderRadius(5)

                  Text(Lf('{0} 份文档', [String(folder.docCount)], this.appLang))
                    .fontSize(12)
                    .fontColor($r('sys.color.font_secondary'))

                  if (folder.subDirCount > 0) {
                    Text(Lf('{0} 个子目录', [String(folder.subDirCount)], this.appLang))
                      .fontSize(12)
                      .fontColor($r('sys.color.font_tertiary'))
                  }

                  if (folder.lastSyncAt > 0) {
                    Text(formatRelativeTime(folder.lastSyncAt, this.appLang))
                      .fontSize(12)
                      .fontColor($r('sys.color.font_tertiary'))
                  }
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(16)
                .fontColor([$r('sys.color.icon_secondary')])
            }
            .width('100%')
            .constraintSize({ maxWidth: 760 })
            .padding(14)
            .backgroundColor($r('sys.color.comp_background_list_card'))
            .borderRadius(20)
            .gesture(
              GestureGroup(GestureMode.Exclusive,
                LongPressGesture({ repeat: false, duration: 400 })
                  .onAction(() => {
                    this.openCloudFolderActionMenu(folder);
                  }),
                TapGesture({ count: 1 })
                  .onAction(() => {
                    this.openCloudFolder(folder);
                  })
              )
            )
          }
        }, (folder: CloudFolderCardItem) => `${folder.kind}_${folder.id}_${folder.name}_${folder.docCount}_${folder.subDirCount}_${folder.hasUnreadUpdate}_${folder.lastSyncAt}`)

        LazyForEach(this.docsDataSource, (doc: DocItem) => {
          ListItem() {
            BookshelfDocRow({
              doc: doc,
              appLang: this.appLang,
              appAccentText: this.appAccentText,
              onOpen: (target: DocItem) => {
                this.openReader(target);
              },
              onMenu: (target: DocItem) => {
                this.openDocActionMenu(target);
              }
            })
              .reuseId(doc.tags && doc.tags.length > 0 ? 'doc_tagged' : 'doc_plain')
          }
          .swipeAction({
            start: { builder: () => { this.swipeFolderAction(doc); } },
            end: { builder: () => { this.swipeDeleteAction(doc); } }
          })
        }, (doc: DocItem) => `${doc.id}_${doc.title}_${doc.updatedAt}_${doc.isFavorite}_${Math.round(doc.scrollProgress * 100)}`)
      }

      ListItem() {
        Row().height(HDS_TAB_BAR_HEIGHT_VP + this.bottomAvoidVp + 36)
      }
    }
    .layoutWeight(1)
    .width('100%')
    .cachedCount(6)
    .alignListItem(ListItemAlign.Center)
    .padding({
      left: Math.max(16, this.leftAvoidVp + 12),
      right: Math.max(16, this.rightAvoidVp + 12)
    })
    .backgroundColor($r('sys.color.background_secondary'))
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('sys.color.background_secondary'))
    .bindSheet($$this.showNewDocSheet, this.newDocSheetBuilder(), {
      height: this.isLandscape ? SheetSize.LARGE : SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: true,
      backgroundColor: $r('sys.color.background_secondary'),
      onDisappear: () => {
        this.showNewDocSheet = false;
      }
    })
    }
    .width('100%')
    .height('100%')
    .backgroundColor($r('sys.color.background_secondary'))
    .allowDrop([
      uniformTypeDescriptor.UniformDataType.FILE,
      uniformTypeDescriptor.UniformDataType.PLAIN_TEXT,
      uniformTypeDescriptor.UniformDataType.HYPERLINK
    ])
    .onDrop((event?: DragEvent) => {
      this.handleDropEvent(event);
    })
    .bindSheet($$this.showClipSheet, this.clipSheetBuilder(), {
      height: this.isLandscape ? SheetSize.LARGE : SheetSize.FIT_CONTENT,
      dragBar: true,
      showClose: true,
      backgroundColor: $r('sys.color.background_secondary'),
      onDisappear: () => {
        this.showClipSheet = false;
      }
    })
  }
}

@Reusable
@Component
struct BookshelfDocRow {
  @Prop doc: DocItem;
  @Prop appLang: ResolvedLanguage = 'zh-Hans';
  @Prop appAccentText: string = '#0A59F7';
  onOpen: (target: DocItem) => void = () => {};
  onMenu: (target: DocItem) => void = () => {};

  aboutToReuse(params: Record<string, Object>): void {
    if (params['doc']) {
      this.doc = params['doc'] as DocItem;
    }
    if (typeof params['appLang'] === 'string') {
      this.appLang = params['appLang'] as ResolvedLanguage;
    }
    if (typeof params['appAccentText'] === 'string') {
      this.appAccentText = params['appAccentText'] as string;
    }
  }

  private resolveSourceText(): string {
    if (this.doc.sourceType === 'builtin') {
      return L('内置示例', this.appLang);
    }
    if (this.doc.sourceType === 'github') {
      const repo: RepoConfig | undefined = StorageService.getInstance().getRepoById(this.doc.repoId);
      if (repo) {
        return repo.name.length > 12 ? GitHubSyncService.getProviderLabel(repo.provider) : repo.name;
      }
      return L('Git 仓库', this.appLang);
    }
    if (this.doc.sourceType === 'webdav') {
      const dav: WebDavConfig | undefined = this.doc.webdavId ? StorageService.getInstance().getWebDavById(this.doc.webdavId) : undefined;
      const base: string = dav ? (dav.name.length > 12 ? 'WebDAV' : dav.name) : 'WebDAV';
      return this.doc.localModified ? `${base} · ${L('待同步', this.appLang)}` : base;
    }
    return L('本地', this.appLang);
  }

  build() {
    Row({ space: 12 }) {
      Stack() {
        SymbolGlyph(getFormatSymbol(resolveDocFormat(this.doc)))
          .fontSize(22)
          .fontColor([this.appAccentText])
      }
      .width(42)
      .height(42)
      .backgroundColor($r('sys.color.comp_background_tertiary'))
      .borderRadius(12)

      Column({ space: 4 }) {
        Text(this.doc.title)
          .fontSize(16)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })

        Row({ space: 6 }) {
          Text(getFormatBadgeLabel(resolveDocFormat(this.doc), this.doc.fileName))
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.appAccentText)
            .backgroundColor($r('sys.color.comp_background_tertiary'))
            .padding({ left: 5, right: 5, top: 2, bottom: 2 })
            .borderRadius(5)

          Text(this.resolveSourceText())
            .fontSize(11)
            .fontColor(this.appAccentText)
            .backgroundColor($r('sys.color.comp_background_tertiary'))
            .padding({ left: 6, right: 6, top: 2, bottom: 2 })
            .borderRadius(6)

          if (this.doc.tags && this.doc.tags.length > 0) {
            Text(`#${this.doc.tags[0]}`)
              .fontSize(10)
              .fontColor(this.appAccentText)
          }

          Text(formatBytes(this.doc.fileSize))
            .fontSize(12)
            .fontColor($r('sys.color.font_tertiary'))

          if (this.doc.scrollProgress > 0.01) {
            Text(Lf('已读 {0}%', [String(Math.round(this.doc.scrollProgress * 100))], this.appLang))
              .fontSize(12)
              .fontColor($r('sys.color.font_secondary'))
          } else if (this.doc.lastReadAt > 0) {
            Text(formatRelativeTime(this.doc.lastReadAt, this.appLang))
              .fontSize(12)
              .fontColor($r('sys.color.font_tertiary'))
          }
        }
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph(this.doc.isFavorite ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
          .fontSize(18)
          .fontColor([this.doc.isFavorite ? $r('sys.color.warning') : $r('sys.color.icon_secondary')])
      }
      .width(34)
      .height(34)
      .responseRegion({ x: -7, y: -7, width: 48, height: 48 })
      .accessibilityText(L(this.doc.isFavorite ? '取消收藏' : '加入收藏', this.appLang))
      .backgroundColor(Color.Transparent)
      .onClick(() => {
        StorageService.getInstance().toggleFavorite(this.doc.id);
      })
    }
    .width('100%')
    .constraintSize({ maxWidth: 760 })
    .padding(14)
    .backgroundColor($r('sys.color.comp_background_list_card'))
    .borderRadius(20)
    .gesture(
      GestureGroup(GestureMode.Exclusive,
        LongPressGesture({ repeat: false, duration: 400 })
          .onAction(() => {
            this.onMenu(this.doc);
          }),
        TapGesture({ count: 1 })
          .onAction(() => {
            this.onOpen(this.doc);
          })
      )
    )
  }
}
