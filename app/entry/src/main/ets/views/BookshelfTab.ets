import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { DocFileFormat, DocItem, FullTextSearchHit, ReaderNavParam, RepoConfig, RepoNavParam, ShelfFolder, WebDavConfig } from '../models/Models';
import { classifyClipboardText, ClipboardIntent } from '../services/ClipboardUtil';
import { getFormatBadgeLabel, getFormatSymbol, resolveDocFormat } from '../services/FileFormatUtil';
import { GitHubSyncService } from '../services/GitHubSyncService';
import { ImportService } from '../services/ImportService';
import { StorageService } from '../services/StorageService';
import { WebClipperService } from '../services/WebClipperService';
import { formatBytes, formatRelativeTime, HDS_TAB_BAR_HEIGHT_VP, HDS_TITLE_BAR_HEIGHT_VP, showToastMsg } from './ThemeHelper';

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

@Component
export struct BookshelfTab {
  navPathStack: NavPathStack = new NavPathStack();
  scroller: Scroller = new Scroller();
  private lastHandledNewDocSeq: number = 0;
  private lastHandledClipSeq: number = 0;

  @StorageProp('dataRevision') @Watch('reloadDocs') dataRevision: number = 0;
  @StorageProp('topAvoidVp') topAvoidVp: number = 36;
  @StorageProp('bottomAvoidVp') bottomAvoidVp: number = 28;
  @StorageProp('leftAvoidVp') leftAvoidVp: number = 0;
  @StorageProp('rightAvoidVp') rightAvoidVp: number = 0;
  @StorageProp('isLandscape') isLandscape: boolean = false;
  @StorageProp('openNewDocSeq') @Watch('onExternalNewDocTrigger') openNewDocSeq: number = 0;
  @StorageProp('openWebClipSeq') @Watch('onExternalClipTrigger') openWebClipSeq: number = 0;
  @StorageProp('hasClipboardData') hasClipboardData: boolean = false;

  @State docs: Array<DocItem> = [];
  @State cloudFolders: Array<CloudFolderCardItem> = [];
  @State fullTextHits: Array<FullTextSearchHit> = [];
  @State filterKind: FilterKind = 'all';
  @State formatFilter: FormatFilterKind = 'all';
  @State showFormatFilterBar: boolean = false;
  @State folders: Array<ShelfFolder> = [];
  @State allTags: Array<string> = [];
  @State selectedFolderId: string = '';
  @State selectedTag: string = '';
  @State showNewFolderBar: boolean = false;
  @State newFolderName: string = '';
  @State searchScope: 'title' | 'fulltext' = 'title';
  @State searchKeyword: string = '';
  @State importing: boolean = false;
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

  private async confirmWebClip(): Promise<void> {
    if (this.clipping) {
      return;
    }
    const url: string = this.clipUrlInput.trim();
    if (url.length === 0) {
      showToastMsg(this.getUIContext(), '请输入网页 URL');
      return;
    }
    this.clipping = true;
    try {
      const created: DocItem = await WebClipperService.clipUrlToLocalDoc(url);
      this.showClipSheet = false;
      showToastMsg(this.getUIContext(), `已剪藏：${created.title}`);
      this.openReader(created);
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : '剪藏失败';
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
    const finalTitle: string = trimmed.length > 0 ? trimmed : '未命名文档';
    const initialBody: string = this.buildTemplateContent(finalTitle, this.newDocTemplate);
    const created: DocItem = StorageService.getInstance().createLocalDoc(finalTitle, initialBody);
    this.showNewDocSheet = false;
    this.openReader(created, undefined, true);
  }

  private async handleSmartPaste(result: PasteButtonOnClickResult): Promise<void> {
    const uiCtx: UIContext = this.getUIContext();
    if (result !== PasteButtonOnClickResult.SUCCESS) {
      showToastMsg(uiCtx, '未获取到剪贴板授权');
      return;
    }
    try {
      const pb: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
      const data: pasteboard.PasteData = await pb.getData();
      const text: string = data.getPrimaryText() ?? '';
      const intent: ClipboardIntent | null = classifyClipboardText(text);
      if (!intent) {
        showToastMsg(uiCtx, '剪贴板为空或暂无文本内容');
        return;
      }
      if (intent.kind === 'git_repo') {
        AppStorage.setOrCreate('pendingPrefillRepoUrl', intent.text);
        const prevSeq: number = AppStorage.get<number>('openAddRepoSeq') ?? 0;
        AppStorage.setOrCreate('openAddRepoSeq', prevSeq + 1);
        showToastMsg(uiCtx, '已识别 Git 仓库链接，请确认同步配置');
      } else if (intent.kind === 'web_url') {
        this.showNewDocSheet = false;
        this.clipUrlInput = intent.text;
        this.showClipSheet = true;
        showToastMsg(uiCtx, '已识别网页链接，可直接剪藏');
      } else {
        const created: DocItem = StorageService.getInstance().createLocalDoc(intent.title, intent.text);
        showToastMsg(uiCtx, `已从剪贴板新建：${created.title}`);
        this.openReader(created);
      }
    } catch {
      showToastMsg(uiCtx, '读取剪贴板失败');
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

  private openCloudFolder(folder: CloudFolderCardItem): void {
    const param: RepoNavParam = folder.kind === 'webdav'
      ? { webdavId: folder.id }
      : { repoId: folder.id };
    this.navPathStack.pushPathByName('RepoDetailPage', param);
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
    const trimmedKw: string = this.searchKeyword.trim();
    if (trimmedKw.length > 0 && this.searchScope === 'fulltext') {
      this.fullTextHits = storage.searchFullText(trimmedKw);
    } else {
      this.fullTextHits = [];
    }

    let list: Array<DocItem> = [];
    if (this.filterKind === 'local') {
      list = storage.getLocalDocs();
    } else if (this.filterKind === 'cloud') {
      list = storage.getCloudDocs();
    } else if (this.filterKind === 'recent') {
      list = storage.getRecentDocs();
    } else if (this.filterKind === 'favorite') {
      list = storage.getFavoriteDocs();
    } else {
      list = storage.getAllShelfDocs();
    }
    const fmtSet: Set<DocFileFormat> = new Set<DocFileFormat>();
    for (let i = 0; i < list.length; i++) {
      fmtSet.add(resolveDocFormat(list[i]));
    }
    this.showFormatFilterBar = fmtSet.size >= 2;
    if (!this.showFormatFilterBar && this.formatFilter !== 'all') {
      this.formatFilter = 'all';
    }
    if (this.formatFilter !== 'all') {
      list = list.filter((d: DocItem) => {
        const f: DocFileFormat = resolveDocFormat(d);
        if (this.formatFilter === 'md') return f === 'md';
        if (this.formatFilter === 'svg') return f === 'svg';
        if (this.formatFilter === 'pdf') return f === 'pdf';
        if (this.formatFilter === 'codetext') return f === 'code' || f === 'txt';
        if (this.formatFilter === 'tableweb') return f === 'csv' || f === 'html';
        return true;
      });
    }
    if (this.selectedFolderId.length > 0) {
      list = list.filter((d: DocItem) => (d.folderId ?? '') === this.selectedFolderId);
    }
    if (this.selectedTag.length > 0) {
      const targetLower: string = this.selectedTag.toLowerCase();
      list = list.filter((d: DocItem) => {
        const tags: Array<string> | undefined = d.tags;
        return tags !== undefined && tags.some((t: string) => t.toLowerCase() === targetLower);
      });
    }
    const kw: string = trimmedKw.toLowerCase();
    if (kw.length > 0) {
      list = list.filter((d: DocItem) =>
        d.title.toLowerCase().includes(kw) || d.relativePath.toLowerCase().includes(kw)
      );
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
  }

  async importMarkdown(): Promise<void> {
    if (this.importing) {
      return;
    }
    this.importing = true;
    try {
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const added: Array<DocItem> = await ImportService.importSupportedFiles(ctx);
      if (added.length > 0) {
        showToastMsg(this.getUIContext(), `已导入 ${added.length} 份文档`);
      }
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : '导入失败';
      showToastMsg(this.getUIContext(), msg);
    } finally {
      this.importing = false;
    }
  }

  async importZip(): Promise<void> {
    if (this.importing) {
      return;
    }
    this.importing = true;
    try {
      const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
      const added: Array<DocItem> = await ImportService.importZipPackage(ctx);
      if (added.length > 0) {
        showToastMsg(this.getUIContext(), `已解压并导入 ${added.length} 份文档`);
      } else {
        showToastMsg(this.getUIContext(), 'ZIP 包中未发现支持的文档');
      }
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : 'ZIP 导入失败';
      showToastMsg(this.getUIContext(), msg);
    } finally {
      this.importing = false;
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
      return '内置示例';
    }
    if (doc.sourceType === 'github') {
      const repo: RepoConfig | undefined = StorageService.getInstance().getRepoById(doc.repoId);
      if (repo) {
        return repo.name.length > 12 ? GitHubSyncService.getProviderLabel(repo.provider) : repo.name;
      }
      return 'Git 仓库';
    }
    if (doc.sourceType === 'webdav') {
      const dav: WebDavConfig | undefined = doc.webdavId ? StorageService.getInstance().getWebDavById(doc.webdavId) : undefined;
      const base: string = dav ? (dav.name.length > 12 ? 'WebDAV' : dav.name) : 'WebDAV';
      return doc.localModified ? `${base} · 待同步` : base;
    }
    return '本地';
  }

  @Builder
  private filterChip(label: string, kind: FilterKind) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.filterKind === kind ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.filterKind === kind ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.filterKind === kind ? $r('sys.color.brand') : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .borderRadius(16)
      .onClick(() => {
        this.filterKind = kind;
        this.reloadDocs();
      })
  }

  @Builder
  private formatFilterChip(label: string, kind: FormatFilterKind) {
    Text(label)
      .fontSize(12)
      .fontWeight(this.formatFilter === kind ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.formatFilter === kind ? $r('sys.color.font_emphasize') : $r('sys.color.font_secondary'))
      .backgroundColor(this.formatFilter === kind ? $r('sys.color.comp_background_list_card') : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 10, right: 10, top: 5, bottom: 5 })
      .borderRadius(12)
      .border({
        width: 1,
        color: this.formatFilter === kind ? $r('sys.color.brand') : Color.Transparent
      })
      .onClick(() => {
        this.formatFilter = kind;
        this.reloadDocs();
      })
  }

  @Builder
  private searchScopeChip(label: string, scope: 'title' | 'fulltext') {
    Text(label)
      .fontSize(12)
      .fontWeight(this.searchScope === scope ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.searchScope === scope ? $r('sys.color.font_emphasize') : $r('sys.color.font_secondary'))
      .backgroundColor(this.searchScope === scope ? $r('sys.color.comp_background_list_card') : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 12, right: 12, top: 5, bottom: 5 })
      .borderRadius(14)
      .border({
        width: 1,
        color: this.searchScope === scope ? $r('sys.color.brand') : Color.Transparent
      })
      .onClick(() => {
        this.searchScope = scope;
        this.reloadDocs();
      })
  }

  @Builder
  private templateChip(label: string, kind: NewDocTemplate) {
    Text(label)
      .fontSize(13)
      .fontWeight(this.newDocTemplate === kind ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.newDocTemplate === kind ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.newDocTemplate === kind ? $r('sys.color.brand') : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
      .borderRadius(14)
      .onClick(() => {
        this.newDocTemplate = kind;
      })
  }

  @Builder
  private actionButtonsRow(compact: boolean) {
    Row({ space: compact ? 6 : 8 }) {
      Button({ type: ButtonType.Normal }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.plus_square'))
            .fontSize(15)
            .fontColor([$r('sys.color.icon_on_primary')])
          Text('新建 .md')
            .fontSize(compact ? 12 : 13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_on_primary'))
        }
        .padding({ left: compact ? 10 : 10, right: compact ? 10 : 10, top: 8, bottom: 8 })
      }
      .backgroundColor($r('sys.color.brand'))
      .borderRadius(16)
      .layoutWeight(compact ? 0 : 1)
      .onClick(() => {
        this.openNewDocSheet();
      })

      Button({ type: ButtonType.Normal }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.doc_text'))
            .fontSize(15)
            .fontColor([$r('sys.color.icon_emphasize')])
          Text('导入文档')
            .fontSize(compact ? 12 : 13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_emphasize'))
        }
        .padding({ left: compact ? 10 : 10, right: compact ? 10 : 10, top: 8, bottom: 8 })
      }
      .backgroundColor($r('sys.color.comp_background_list_card'))
      .borderRadius(16)
      .layoutWeight(compact ? 0 : 1)
      .enabled(!this.importing)
      .onClick(() => {
        this.importMarkdown();
      })

      Button({ type: ButtonType.Normal }) {
        Row({ space: 5 }) {
          SymbolGlyph($r('sys.symbol.doc_zipper'))
            .fontSize(15)
            .fontColor([$r('sys.color.icon_emphasize')])
          Text('导入 .zip')
            .fontSize(compact ? 12 : 13)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_emphasize'))
        }
        .padding({ left: compact ? 10 : 10, right: compact ? 10 : 10, top: 8, bottom: 8 })
      }
      .backgroundColor($r('sys.color.comp_background_list_card'))
      .borderRadius(16)
      .layoutWeight(compact ? 0 : 1)
      .enabled(!this.importing)
      .onClick(() => {
        this.importZip();
      })
    }
    .width(compact ? 'auto' : '100%')
  }

  @Builder
  private newDocSheetBuilder() {
    Scroll() {
      Column() {
        Column({ space: 14 }) {
          Text('新建本地 Markdown 文档')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('sys.color.font_primary'))
            .width('100%')

          Column({ space: 8 }) {
            Text('文档标题')
              .fontSize(13)
              .fontColor($r('sys.color.font_secondary'))
            TextInput({ placeholder: '输入文档标题，如 会议纪要 / 学习笔记', text: this.newDocTitle })
              .height(42)
              .backgroundColor($r('sys.color.comp_background_list_card'))
              .borderRadius(12)
              .onChange((val: string) => {
                this.newDocTitle = val;
              })
          }
          .width('100%')
          .alignItems(HorizontalAlign.Start)

          Column({ space: 8 }) {
            Text('初始模板')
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
            Button('取消')
              .layoutWeight(1)
              .height(42)
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .fontColor($r('sys.color.font_primary'))
              .onClick(() => {
                this.showNewDocSheet = false;
              })
            Button('创建并开始编辑')
              .layoutWeight(2)
              .height(42)
              .backgroundColor($r('sys.color.brand'))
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
          Text('网页剪藏为离线 Markdown')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('sys.color.font_primary'))
            .width('100%')

          Text('输入技术博客或文档网页链接，自动提取标题与正文并保存为本地离线 .md')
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
            Button('取消')
              .layoutWeight(1)
              .height(42)
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .fontColor($r('sys.color.font_primary'))
              .onClick(() => {
                this.showClipSheet = false;
              })
            Button(this.clipping ? '正在剪藏...' : '抓取并保存')
              .layoutWeight(2)
              .height(42)
              .backgroundColor($r('sys.color.brand'))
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
      this.showNewFolderBar = true;
      showToastMsg(this.getUIContext(), '请先创建一个自定义分组');
      return;
    }
    const uiCtx: UIContext = this.getUIContext();
    try {
      let chosen: number = -1;
      const title: string = `移动「${doc.title.slice(0, 12)}」至分组`;
      if (this.folders.length === 1) {
        const res = await uiCtx.getPromptAction().showActionMenu({
          title: title,
          buttons: [
            { text: '移出当前分组', color: '#5C6270' },
            { text: this.folders[0].name, color: '#0A59F7' }
          ]
        });
        chosen = res.index;
      } else if (this.folders.length === 2) {
        const res = await uiCtx.getPromptAction().showActionMenu({
          title: title,
          buttons: [
            { text: '移出当前分组', color: '#5C6270' },
            { text: this.folders[0].name, color: '#0A59F7' },
            { text: this.folders[1].name, color: '#0A59F7' }
          ]
        });
        chosen = res.index;
      } else if (this.folders.length === 3) {
        const res = await uiCtx.getPromptAction().showActionMenu({
          title: title,
          buttons: [
            { text: '移出当前分组', color: '#5C6270' },
            { text: this.folders[0].name, color: '#0A59F7' },
            { text: this.folders[1].name, color: '#0A59F7' },
            { text: this.folders[2].name, color: '#0A59F7' }
          ]
        });
        chosen = res.index;
      } else {
        const res = await uiCtx.getPromptAction().showActionMenu({
          title: title,
          buttons: [
            { text: '移出当前分组', color: '#5C6270' },
            { text: this.folders[0].name, color: '#0A59F7' },
            { text: this.folders[1].name, color: '#0A59F7' },
            { text: this.folders[2].name, color: '#0A59F7' },
            { text: this.folders[3].name, color: '#0A59F7' }
          ]
        });
        chosen = res.index;
      }
      if (chosen === 0) {
        StorageService.getInstance().assignDocFolder(doc.id, '');
        showToastMsg(uiCtx, '已移出分组');
      } else if (chosen > 0 && chosen - 1 < this.folders.length) {
        const target: ShelfFolder = this.folders[chosen - 1];
        StorageService.getInstance().assignDocFolder(doc.id, target.id);
        showToastMsg(uiCtx, `已移至「${target.name}」`);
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
    .backgroundColor($r('sys.color.brand'))
    .borderRadius(18)
    .margin({ right: 8 })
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
      .onClick(() => {
        StorageService.getInstance().deleteLocalDoc(doc.id);
        showToastMsg(this.getUIContext(), '已移除文档');
      })
    }
  }

  build() {
    Stack() {
    Column() {
      List({ scroller: this.scroller, space: 10 }) {
      ListItem() {
        Column({ space: this.isLandscape ? 10 : 12 }) {
          if (this.isLandscape) {
            Row({ space: 10 }) {
              Search({ value: this.searchKeyword, placeholder: '搜索标题，或切换全文检索...' })
                .height(38)
                .layoutWeight(1)
                .backgroundColor($r('sys.color.comp_background_tertiary'))
                .onChange((val: string) => {
                  this.searchKeyword = val;
                  this.reloadDocs();
                })
              this.actionButtonsRow(true)
            }
            .width('100%')
          } else {
            Search({ value: this.searchKeyword, placeholder: '搜索标题，或切换全文检索...' })
              .height(40)
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .onChange((val: string) => {
                this.searchKeyword = val;
                this.reloadDocs();
              })
          }

          if (this.searchKeyword.trim().length > 0) {
            Row({ space: 8 }) {
              this.searchScopeChip('按标题', 'title')
              this.searchScopeChip('搜全文 (本地+GitHub)', 'fulltext')
              if (this.searchScope === 'fulltext') {
                Blank()
                Text(`${this.fullTextHits.length} 篇命中`)
                  .fontSize(12)
                  .fontColor($r('sys.color.font_tertiary'))
              }
            }
            .width('100%')
          }

          Scroll() {
            Row({ space: 8 }) {
              this.filterChip('全部', 'all')
              this.filterChip('本地', 'local')
              this.filterChip('云端', 'cloud')
              this.filterChip('最近', 'recent')
              this.filterChip('收藏', 'favorite')
            }
          }
          .align(Alignment.Start)
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          .width('100%')

          if (this.showFormatFilterBar) {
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

          Scroll() {
            Row({ space: 6 }) {
              Text('+ 分组')
                .fontSize(11)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.brand'))
                .backgroundColor($r('sys.color.comp_background_list_card'))
                .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                .borderRadius(11)
                .onClick(() => {
                  this.showNewFolderBar = !this.showNewFolderBar;
                })

              ForEach(this.folders, (f: ShelfFolder) => {
                Text(`📁 ${f.name}`)
                  .fontSize(11)
                  .fontWeight(this.selectedFolderId === f.id ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.selectedFolderId === f.id ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
                  .backgroundColor(this.selectedFolderId === f.id ? $r('sys.color.brand') : $r('sys.color.comp_background_tertiary'))
                  .padding({ left: 9, right: 9, top: 4, bottom: 4 })
                  .borderRadius(11)
                  .onClick(() => {
                    this.selectedTag = '';
                    this.selectedFolderId = this.selectedFolderId === f.id ? '' : f.id;
                    this.reloadDocs();
                  })
              }, (f: ShelfFolder) => f.id)

              ForEach(this.allTags, (tag: string) => {
                Text(`#${tag}`)
                  .fontSize(11)
                  .fontWeight(this.selectedTag === tag ? FontWeight.Medium : FontWeight.Normal)
                  .fontColor(this.selectedTag === tag ? $r('sys.color.font_on_primary') : $r('sys.color.font_emphasize'))
                  .backgroundColor(this.selectedTag === tag ? $r('sys.color.brand') : $r('sys.color.comp_background_tertiary'))
                  .padding({ left: 9, right: 9, top: 4, bottom: 4 })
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

          if (this.showNewFolderBar) {
            Row({ space: 8 }) {
              TextInput({ placeholder: '输入新分组名称...', text: this.newFolderName })
                .layoutWeight(1)
                .height(34)
                .backgroundColor($r('sys.color.comp_background_list_card'))
                .borderRadius(10)
                .onChange((val: string) => {
                  this.newFolderName = val;
                })
              Button('创建')
                .height(34)
                .fontSize(12)
                .backgroundColor($r('sys.color.brand'))
                .fontColor($r('sys.color.font_on_primary'))
                .onClick(() => {
                  if (this.newFolderName.trim().length > 0) {
                    StorageService.getInstance().createFolder(this.newFolderName);
                    this.newFolderName = '';
                    this.showNewFolderBar = false;
                  }
                })
            }
            .width('100%')
          }

          if (!this.isLandscape) {
            this.actionButtonsRow(false)
          }

          Row({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.text_clipboard'))
              .fontSize(15)
              .fontColor([this.hasClipboardData ? $r('sys.color.brand') : $r('sys.color.icon_secondary')])
            Text(this.hasClipboardData ? '检测到剪贴板内容 · 智能识别链接或笔记' : '智能粘贴 · 识别网页剪藏 / Git 仓库 / 笔记')
              .fontSize(12)
              .fontColor($r('sys.color.font_secondary'))
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            PasteButton({ icon: PasteIconStyle.LINES, text: PasteDescription.PASTE, buttonType: ButtonType.Capsule })
              .height(30)
              .fontSize(12)
              .iconSize(14)
              .fontColor($r('sys.color.font_on_primary'))
              .iconColor($r('sys.color.icon_on_primary'))
              .backgroundColor($r('sys.color.brand'))
              .onClick((_event: ClickEvent, result: PasteButtonOnClickResult) => {
                this.handleSmartPaste(result);
              })
          }
          .width('100%')
          .padding({ left: 12, right: 8, top: 6, bottom: 6 })
          .backgroundColor($r('sys.color.comp_background_list_card'))
          .borderRadius(16)
        }
        .width('100%')
        .constraintSize({ maxWidth: 760 })
        .padding({ top: HDS_TITLE_BAR_HEIGHT_VP + this.topAvoidVp + 6, bottom: 4 })
      }

      if (this.searchKeyword.trim().length > 0 && this.searchScope === 'fulltext') {
        if (this.fullTextHits.length === 0) {
          ListItem() {
            Column({ space: 10 }) {
              SymbolGlyph($r('sys.symbol.magnifyingglass'))
                .fontSize(44)
                .fontColor([$r('sys.color.icon_secondary')])
              Text('未在文档正文或标题中找到匹配')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor($r('sys.color.font_primary'))
              Text('已扫描所有本地文档与已同步的 GitHub 仓库文档')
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
                    .fontColor([$r('sys.color.icon_emphasize')])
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
                    .fontColor($r('sys.color.brand'))
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                    .borderRadius(5)
                  Text(this.sourceLabel(hit.doc))
                    .fontSize(11)
                    .fontColor($r('sys.color.font_emphasize'))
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
                  Text(hit.matchCount > 0 ? `命中 ${hit.matchCount} 处` : '标题匹配')
                    .fontSize(11)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.brand'))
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
              .onClick(() => {
                this.openReader(hit.doc, this.searchKeyword.trim());
              })
            }
          }, (hit: FullTextSearchHit) => `${hit.doc.id}_${hit.matchCount}_${hit.snippet.length}`)
        }
      } else if (this.docs.length === 0 && this.cloudFolders.length === 0) {
        ListItem() {
          Column({ space: 10 }) {
            SymbolGlyph($r('sys.symbol.book_pages'))
              .fontSize(48)
              .fontColor([$r('sys.color.icon_secondary')])
            Text(this.searchKeyword ? '未找到匹配的文档' : '暂无文档')
              .fontSize(16)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_primary'))
            Text('点击上方按钮导入 .md / .svg / .pdf / 代码 / CSV / HTML 或 .zip 包，或前往「云同步」拉取仓库')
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
                      .fontColor([$r('sys.color.brand')])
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
                    .fontColor([$r('sys.color.brand')])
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
                    .fontColor($r('sys.color.brand'))
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                    .borderRadius(5)

                  Text(`${folder.docCount} 份文档`)
                    .fontSize(12)
                    .fontColor($r('sys.color.font_secondary'))

                  if (folder.subDirCount > 0) {
                    Text(`${folder.subDirCount} 个子目录`)
                      .fontSize(12)
                      .fontColor($r('sys.color.font_tertiary'))
                  }

                  if (folder.lastSyncAt > 0) {
                    Text(formatRelativeTime(folder.lastSyncAt))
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
            .onClick(() => {
              this.openCloudFolder(folder);
            })
          }
        }, (folder: CloudFolderCardItem) => `${folder.kind}_${folder.id}_${folder.docCount}_${folder.subDirCount}_${folder.hasUnreadUpdate}_${folder.lastSyncAt}`)

        ForEach(this.docs, (doc: DocItem) => {
          ListItem() {
            Row({ space: 12 }) {
              Stack() {
                SymbolGlyph(getFormatSymbol(resolveDocFormat(doc)))
                  .fontSize(22)
                  .fontColor([$r('sys.color.icon_emphasize')])
              }
              .width(42)
              .height(42)
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .borderRadius(12)

              Column({ space: 4 }) {
                Text(doc.title)
                  .fontSize(16)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })

                Row({ space: 6 }) {
                  Text(getFormatBadgeLabel(resolveDocFormat(doc), doc.fileName))
                    .fontSize(10)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.brand'))
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                    .borderRadius(5)

                  Text(this.sourceLabel(doc))
                    .fontSize(11)
                    .fontColor($r('sys.color.font_emphasize'))
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                    .borderRadius(6)

                  if (doc.tags && doc.tags.length > 0) {
                    Text(`#${doc.tags[0]}`)
                      .fontSize(10)
                      .fontColor($r('sys.color.font_emphasize'))
                  }

                  Text(formatBytes(doc.fileSize))
                    .fontSize(12)
                    .fontColor($r('sys.color.font_tertiary'))

                  if (doc.scrollProgress > 0.01) {
                    Text(`已读 ${Math.round(doc.scrollProgress * 100)}%`)
                      .fontSize(12)
                      .fontColor($r('sys.color.font_secondary'))
                  } else if (doc.lastReadAt > 0) {
                    Text(formatRelativeTime(doc.lastReadAt))
                      .fontSize(12)
                      .fontColor($r('sys.color.font_tertiary'))
                  }
                }
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph(doc.isFavorite ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
                  .fontSize(18)
                  .fontColor([doc.isFavorite ? $r('sys.color.warning') : $r('sys.color.icon_secondary')])
              }
              .width(34)
              .height(34)
              .backgroundColor(Color.Transparent)
              .onClick(() => {
                StorageService.getInstance().toggleFavorite(doc.id);
              })
            }
            .width('100%')
            .constraintSize({ maxWidth: 760 })
            .padding(14)
            .backgroundColor($r('sys.color.comp_background_list_card'))
            .borderRadius(20)
            .onClick(() => {
              this.openReader(doc);
            })
          }
          .swipeAction({
            start: { builder: () => { this.swipeFolderAction(doc); } },
            end: { builder: () => { this.swipeDeleteAction(doc); } }
          })
        }, (doc: DocItem) => `${doc.id}_${doc.updatedAt}_${doc.isFavorite}_${Math.round(doc.scrollProgress * 100)}`)
      }

      ListItem() {
        Row().height(HDS_TAB_BAR_HEIGHT_VP + this.bottomAvoidVp + 36)
      }
    }
    .layoutWeight(1)
    .width('100%')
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
