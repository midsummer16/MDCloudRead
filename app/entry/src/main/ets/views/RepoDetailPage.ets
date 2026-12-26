import { common } from '@kit.AbilityKit';
import { promptAction } from '@kit.ArkUI';
import { fileIo } from '@kit.CoreFileKit';
import { BlurStrategy, HdsNavDestination, HdsNavDestinationTitleMode, ScrollEffectType } from '@kit.UIDesignKit';
import { DocItem, ReaderNavParam, RepoConfig, RepoNavParam, RepoTreeNode, ResolvedLanguage, ShelfFolder, SyncResult, WebDavConfig } from '../models/Models';
import { ListDataSource } from '../models/ListDataSource';
import { ExportService } from '../services/ExportService';
import { getFormatBadgeLabel, getFormatSymbol, isEditableFormat, resolveDocFormat } from '../services/FileFormatUtil';
import { GitHubSyncService } from '../services/GitHubSyncService';
import { L, Lf } from '../services/I18n';
import { StorageService } from '../services/StorageService';
import { WebDavSyncService } from '../services/WebDavSyncService';
import { copyTextToClipboard, formatBytes, formatRelativeTime, HDS_TITLE_BAR_HEIGHT_VP, showActionMenuList, showToastMsg } from './ThemeHelper';

@Component
export struct RepoDetailPage {
  navPathStack: NavPathStack = new NavPathStack();
  private scroller: Scroller = new Scroller();

  @StorageProp('dataRevision') @Watch('refreshData') dataRevision: number = 0;
  @StorageProp('topAvoidVp') topAvoidVp: number = 36;
  @StorageProp('bottomAvoidVp') bottomAvoidVp: number = 28;
  @StorageProp('leftAvoidVp') leftAvoidVp: number = 0;
  @StorageProp('rightAvoidVp') rightAvoidVp: number = 0;
  @StorageProp('isLandscape') isLandscape: boolean = false;
  @StorageProp('appLang') appLang: ResolvedLanguage = 'zh-Hans';
  @StorageProp('appAccent') appAccent: string = '#0A59F7';
  @StorageProp('appAccentText') appAccentText: string = '#0A59F7';

  @State repoId: string = '';
  @State webdavId: string = '';
  @State repo: RepoConfig | undefined = undefined;
  @State webdav: WebDavConfig | undefined = undefined;
  @State allDocs: Array<DocItem> = [];
  @State currentDirPath: string = '';
  @State viewMode: 'tree' | 'flat' = 'tree';
  @State searchKeyword: string = '';
  @State syncing: boolean = false;
  private flatDocsDataSource: ListDataSource<DocItem> = new ListDataSource<DocItem>();
  private treeNodesDataSource: ListDataSource<RepoTreeNode> = new ListDataSource<RepoTreeNode>();

  private syncDataSources(): void {
    this.flatDocsDataSource.setData(this.getFilteredDocs());
    this.treeNodesDataSource.setData(this.getTreeNodes());
  }

  refreshData(): void {
    const storage: StorageService = StorageService.getInstance();
    if (this.webdavId.length > 0) {
      this.webdav = storage.getWebDavById(this.webdavId);
      this.allDocs = storage.getWebDavDocs(this.webdavId);
      this.syncDataSources();
      return;
    }
    if (!this.repoId) {
      return;
    }
    this.repo = storage.getRepoById(this.repoId);
    this.allDocs = storage.getRepoDocs(this.repoId);
    this.syncDataSources();
  }

  private async triggerSync(): Promise<void> {
    if (this.syncing) {
      return;
    }
    if (this.webdav) {
      this.syncing = true;
      try {
        const res: SyncResult = await WebDavSyncService.syncWebDav(this.webdav, true);
        showToastMsg(this.getUIContext(), res.message);
        this.refreshData();
      } finally {
        this.syncing = false;
      }
      return;
    }
    if (!this.repo) {
      return;
    }
    this.syncing = true;
    try {
      const res: SyncResult = await GitHubSyncService.syncRepo(this.repo, true);
      showToastMsg(this.getUIContext(), res.message);
      this.refreshData();
    } finally {
      this.syncing = false;
    }
  }

  private getTreeNodes(): Array<RepoTreeNode> {
    const dirMap: Map<string, number> = new Map<string, number>();
    const files: Array<RepoTreeNode> = [];
    const prefix: string = this.currentDirPath.length > 0 ? `${this.currentDirPath}/` : '';

    for (let i = 0; i < this.allDocs.length; i++) {
      const doc: DocItem = this.allDocs[i];
      if (!doc.relativePath.startsWith(prefix)) {
        continue;
      }
      const rest: string = doc.relativePath.slice(prefix.length);
      const slashIdx: number = rest.indexOf('/');
      if (slashIdx < 0) {
        files.push({
          name: doc.fileName,
          path: doc.relativePath,
          isDir: false,
          doc: doc,
          childCount: 0
        });
      } else {
        const dirName: string = rest.slice(0, slashIdx);
        dirMap.set(dirName, (dirMap.get(dirName) ?? 0) + 1);
      }
    }

    const dirs: Array<RepoTreeNode> = [];
    dirMap.forEach((count: number, name: string) => {
      dirs.push({
        name: name,
        path: prefix + name,
        isDir: true,
        childCount: count
      });
    });
    dirs.sort((a: RepoTreeNode, b: RepoTreeNode) => a.name.localeCompare(b.name));
    files.sort((a: RepoTreeNode, b: RepoTreeNode) => a.name.localeCompare(b.name));
    return dirs.concat(files);
  }

  private getFilteredDocs(): Array<DocItem> {
    const kw: string = this.searchKeyword.trim().toLowerCase();
    if (kw.length === 0) {
      return this.allDocs;
    }
    return this.allDocs.filter((d: DocItem) =>
      d.title.toLowerCase().includes(kw) || d.relativePath.toLowerCase().includes(kw)
    );
  }

  private goUpDirectory(): void {
    const idx: number = this.currentDirPath.lastIndexOf('/');
    this.currentDirPath = idx >= 0 ? this.currentDirPath.slice(0, idx) : '';
    this.syncDataSources();
  }

  private openDoc(doc: DocItem, openInEditMode: boolean = false): void {
    const param: ReaderNavParam = { docId: doc.id, openInEditMode: openInEditMode };
    const targetPage: string = resolveDocFormat(doc) === 'pdf' ? 'PdfReaderPage' : 'ReaderPage';
    this.navPathStack.pushPathByName(targetPage, param);
  }

  private async openAssignFolderForDocs(docIds: Array<string>, title: string, isBatch: boolean): Promise<void> {
    const uiCtx: UIContext = this.getUIContext();
    const storage: StorageService = StorageService.getInstance();
    const folders: Array<ShelfFolder> = storage.getFolders();
    if (folders.length === 0) {
      showToastMsg(uiCtx, L('请先创建一个自定义分组', this.appLang));
      return;
    }
    const btns: Array<promptAction.Button> = [{ text: L('移出当前分组', this.appLang), color: $r('sys.color.font_secondary') }];
    const shownCount: number = Math.min(5, folders.length);
    for (let i = 0; i < shownCount; i++) {
      btns.push({ text: folders[i].name, color: this.appAccentText });
    }
    const chosen: number = await showActionMenuList(uiCtx, title, btns);
    if (chosen === 0) {
      if (isBatch) {
        storage.assignDocsFolder(docIds, '');
      } else {
        storage.assignDocFolder(docIds[0], '');
      }
      showToastMsg(uiCtx, L('已移出分组', this.appLang));
    } else if (chosen > 0 && chosen - 1 < shownCount) {
      const target: ShelfFolder = folders[chosen - 1];
      if (isBatch) {
        const count: number = storage.assignDocsFolder(docIds, target.id);
        showToastMsg(uiCtx, Lf('已将 {0} 份文档移至「{1}」', [String(count > 0 ? count : docIds.length), target.name], this.appLang));
      } else {
        storage.assignDocFolder(docIds[0], target.id);
        showToastMsg(uiCtx, Lf('已移至「{0}」', [target.name], this.appLang));
      }
    }
  }

  private async openDocActionMenu(doc: DocItem): Promise<void> {
    const uiCtx: UIContext = this.getUIContext();
    const btns: Array<promptAction.Button> = [];
    const actions: Array<string> = [];
    const editable: boolean = isEditableFormat(resolveDocFormat(doc));
    if (doc.sourceType !== 'github' && editable) {
      btns.push({ text: L('直接编辑', this.appLang), color: this.appAccentText });
      actions.push('edit');
    } else if (doc.sourceType === 'github' && editable) {
      btns.push({ text: L('另存为本地可编辑副本', this.appLang), color: this.appAccentText });
      actions.push('copy_local');
    }
    btns.push({ text: L(doc.isFavorite ? '取消收藏' : '加入收藏', this.appLang), color: this.appAccentText });
    actions.push('fav');
    btns.push({ text: L('移至分组', this.appLang), color: this.appAccentText });
    actions.push('folder');
    btns.push({ text: L('分享原文件', this.appLang), color: this.appAccentText });
    actions.push('share');
    btns.push({ text: L('复制路径', this.appLang), color: this.appAccentText });
    actions.push('copy_path');

    const idx: number = await showActionMenuList(
      uiCtx,
      Lf('操作「{0}」', [doc.title.slice(0, 14)], this.appLang),
      btns
    );
    if (idx < 0 || idx >= actions.length) {
      return;
    }
    const action: string = actions[idx];
    const storage: StorageService = StorageService.getInstance();
    if (action === 'edit') {
      this.openDoc(doc, true);
    } else if (action === 'copy_local') {
      let text: string = '';
      try {
        if (!fileIo.accessSync(doc.filePath)) {
          showToastMsg(uiCtx, L('源文件读取失败，无法创建本地副本', this.appLang));
          return;
        }
        text = fileIo.readTextSync(doc.filePath);
      } catch {
        showToastMsg(uiCtx, L('源文件读取失败，无法创建本地副本', this.appLang));
        return;
      }
      const copy: DocItem = storage.createLocalDoc(doc.title, text);
      showToastMsg(uiCtx, L('已创建本地可编辑副本', this.appLang));
      this.openDoc(copy, true);
    } else if (action === 'fav') {
      const nextFav: boolean = storage.toggleFavorite(doc.id);
      showToastMsg(uiCtx, L(nextFav ? '已加入收藏' : '已取消收藏', this.appLang));
    } else if (action === 'folder') {
      await this.openAssignFolderForDocs(
        [doc.id],
        Lf('移动「{0}」至分组', [doc.title.slice(0, 12)], this.appLang),
        false
      );
    } else if (action === 'share') {
      try {
        const hostCtx: common.UIAbilityContext = uiCtx.getHostContext() as common.UIAbilityContext;
        await ExportService.shareOriginalFile(hostCtx, doc);
      } catch (err) {
        const msg: string = err instanceof Error ? err.message : L('操作失败', this.appLang);
        showToastMsg(uiCtx, Lf('分享失败: {0}', [msg], this.appLang));
      }
    } else if (action === 'copy_path') {
      if (copyTextToClipboard(doc.relativePath)) {
        showToastMsg(uiCtx, L('已复制路径', this.appLang));
      }
    }
  }

  private async openSubDirActionMenu(node: RepoTreeNode): Promise<void> {
    const uiCtx: UIContext = this.getUIContext();
    const prefix: string = `${node.path}/`;
    const all: Array<DocItem> = this.allDocs;
    const subDocs: Array<DocItem> = [];
    for (let i = 0; i < all.length; i++) {
      if (all[i].relativePath.startsWith(prefix)) {
        subDocs.push(all[i]);
      }
    }
    const ids: Array<string> = subDocs.map((d: DocItem) => d.id);
    const allFav: boolean = subDocs.length > 0 && subDocs.every((d: DocItem) => d.isFavorite);
    const storage: StorageService = StorageService.getInstance();
    const hasFolders: boolean = storage.getFolders().length > 0;

    const btns: Array<promptAction.Button> = [
      { text: L('平铺查看此目录文档', this.appLang), color: this.appAccentText },
      { text: L(allFav ? '取消此目录收藏' : '收藏此目录全部文档', this.appLang), color: this.appAccentText }
    ];
    const actions: Array<string> = ['flat', 'fav_all'];
    if (hasFolders) {
      btns.push({ text: L('全部移至分组', this.appLang), color: this.appAccentText });
      actions.push('folder_all');
    }
    btns.push({ text: L('复制目录路径', this.appLang), color: this.appAccentText });
    actions.push('copy_path');

    const idx: number = await showActionMenuList(
      uiCtx,
      Lf('目录「{0}」', [node.name.slice(0, 14)], this.appLang),
      btns
    );
    if (idx < 0 || idx >= actions.length) {
      return;
    }
    const action: string = actions[idx];
    if (action === 'flat') {
      this.viewMode = 'flat';
      this.searchKeyword = prefix;
      this.syncDataSources();
    } else if (action === 'fav_all') {
      const count: number = storage.setDocsFavorite(ids, !allFav);
      showToastMsg(uiCtx, Lf(allFav ? '已取消收藏 {0} 份文档' : '已收藏 {0} 份文档', [String(count > 0 ? count : ids.length)], this.appLang));
    } else if (action === 'folder_all') {
      await this.openAssignFolderForDocs(
        ids,
        Lf('移动目录「{0}」至分组', [node.name.slice(0, 12)], this.appLang),
        true
      );
    } else if (action === 'copy_path') {
      if (copyTextToClipboard(node.path)) {
        showToastMsg(uiCtx, L('已复制路径', this.appLang));
      }
    }
  }

  @Builder
  private modeChip(labelKey: string, mode: 'tree' | 'flat') {
    Text(L(labelKey, this.appLang))
      .fontSize(13)
      .fontWeight(this.viewMode === mode ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.viewMode === mode ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.viewMode === mode ? this.appAccent : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 14, right: 14, top: 6, bottom: 6 })
      .borderRadius(14)
      .onClick(() => {
        this.viewMode = mode;
        this.syncDataSources();
      })
  }

  build() {
    HdsNavDestination() {
      List({ scroller: this.scroller, space: 10 }) {
        ListItem() {
          Column({ space: 10 }) {
            if (this.repo || this.webdav) {
              Row({ space: 10 }) {
                Column({ space: 4 }) {
                  Text(this.webdav
                    ? `${this.webdav.serverUrl}${this.webdav.remotePath}`
                    : `${GitHubSyncService.getProviderLabel(this.repo?.provider)} · ${this.repo?.owner}/${this.repo?.repo} · ${this.repo?.branch}`)
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_primary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(Lf('共 {0} 份文档 · {1}', [String(this.allDocs.length), formatRelativeTime(this.webdav ? this.webdav.lastSyncAt : (this.repo ? this.repo.lastSyncAt : 0), this.appLang)], this.appLang))
                    .fontSize(12)
                    .fontColor($r('sys.color.font_secondary'))
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Button(L(this.syncing ? '同步中' : '立即同步', this.appLang))
                  .fontSize(12)
                  .height(32)
                  .backgroundColor(this.appAccent)
                  .fontColor($r('sys.color.font_on_primary'))
                  .enabled(!this.syncing)
                  .onClick(() => {
                    this.triggerSync();
                  })
              }
              .width('100%')
              .padding(14)
              .backgroundColor($r('sys.color.comp_background_list_card'))
              .borderRadius(18)
            }

            Search({ value: this.searchKeyword, placeholder: L('在仓库中搜索文档...', this.appLang) })
              .height(40)
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .onChange((val: string) => {
                this.searchKeyword = val;
                this.syncDataSources();
              })

            if (this.searchKeyword.trim().length === 0) {
              Row({ space: 8 }) {
                this.modeChip('目录浏览', 'tree')
                this.modeChip('全部平铺', 'flat')
                if (this.viewMode === 'tree' && this.currentDirPath.length > 0) {
                  Blank()
                  Button(L('返回上级', this.appLang))
                    .type(ButtonType.Normal)
                    .fontSize(12)
                    .height(28)
                    .borderRadius(14)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .fontColor(this.appAccentText)
                    .onClick(() => {
                      this.goUpDirectory();
                    })
                }
              }
              .width('100%')

              if (this.viewMode === 'tree') {
                Text(Lf('路径: /{0}', [this.currentDirPath], this.appLang))
                  .fontSize(12)
                  .fontColor($r('sys.color.font_tertiary'))
                  .width('100%')
              }
            }
          }
          .width('100%')
          .constraintSize({ maxWidth: 760 })
          .padding({ top: HDS_TITLE_BAR_HEIGHT_VP + this.topAvoidVp + 6, bottom: 2 })
        }

        if (this.allDocs.length === 0) {
          ListItem() {
            Column({ space: 8 }) {
              SymbolGlyph($r('sys.symbol.folder'))
                .fontSize(44)
                .fontColor([$r('sys.color.icon_secondary')])
              Text(L('仓库中暂无支持的文档', this.appLang))
                .fontSize(15)
                .fontColor($r('sys.color.font_secondary'))
            }
            .width('100%')
            .constraintSize({ maxWidth: 760 })
            .padding({ top: 48, bottom: 48 })
            .alignItems(HorizontalAlign.Center)
          }
        } else if (this.searchKeyword.trim().length > 0 || this.viewMode === 'flat') {
          LazyForEach(this.flatDocsDataSource, (doc: DocItem) => {
            ListItem() {
              RepoDocRow({
                doc: doc,
                appLang: this.appLang,
                appAccentText: this.appAccentText,
                onOpen: (target: DocItem) => {
                  this.openDoc(target);
                },
                onMenu: (target: DocItem) => {
                  this.openDocActionMenu(target);
                }
              })
            }
          }, (doc: DocItem) => `${doc.id}_${doc.title}_${doc.updatedAt}_${doc.isFavorite}_${Math.round(doc.scrollProgress * 100)}`)
        } else {
          LazyForEach(this.treeNodesDataSource, (node: RepoTreeNode) => {
            ListItem() {
              if (node.isDir) {
                RepoDirRow({
                  node: node,
                  appLang: this.appLang,
                  appAccentText: this.appAccentText,
                  onOpenDir: (target: RepoTreeNode) => {
                    this.currentDirPath = target.path;
                    this.syncDataSources();
                  },
                  onMenuDir: (target: RepoTreeNode) => {
                    this.openSubDirActionMenu(target);
                  }
                })
                  .reuseId('repo_dir')
              } else if (node.doc) {
                RepoDocRow({
                  doc: node.doc,
                  appLang: this.appLang,
                  appAccentText: this.appAccentText,
                  onOpen: (target: DocItem) => {
                    this.openDoc(target);
                  },
                  onMenu: (target: DocItem) => {
                    this.openDocActionMenu(target);
                  }
                })
                  .reuseId('repo_file')
              }
            }
          }, (node: RepoTreeNode) => `${node.path}_${node.isDir}_${node.childCount}_${node.doc ? node.doc.title : ''}_${node.doc ? node.doc.isFavorite : false}_${node.doc ? Math.round(node.doc.scrollProgress * 100) : 0}`)
        }

        ListItem() {
          Row().height(this.bottomAvoidVp + 24)
        }
      }
      .width('100%')
      .height('100%')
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
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .direction(this.appLang === 'ar' ? Direction.Rtl : Direction.Ltr)
    .bindToScrollable([this.scroller])
    .titleBar({
      avoidLayoutSafeArea: true,
      style: {
        blurStrategy: BlurStrategy.ENABLE,
        scrollEffectOpts: {
          enableScrollEffect: true,
          scrollEffectType: ScrollEffectType.GRADIENT_BLUR
        },
        originalStyle: {
          contentStyle: {
            titleStyle: {
              mainTitleColor: $r('sys.color.font_primary')
            },
            menuStyle: {
              iconColor: $r('sys.color.icon_primary')
            },
            backIconStyle: {
              iconColor: $r('sys.color.icon_primary')
            }
          }
        },
        scrollEffectStyle: {
          contentStyle: {
            titleStyle: {
              mainTitleColor: $r('sys.color.font_primary')
            },
            menuStyle: {
              iconColor: $r('sys.color.icon_primary')
            },
            backIconStyle: {
              iconColor: $r('sys.color.icon_primary')
            }
          }
        }
      },
      content: {
        title: {
          mainTitle: this.webdav ? this.webdav.name : (this.repo ? this.repo.name : L('目录浏览', this.appLang))
        },
        menu: {
          value: [
            {
              content: {
                icon: $r('sys.symbol.arrow_clockwise'),
                label: L('同步', this.appLang),
                action: () => {
                  this.triggerSync();
                }
              }
            }
          ]
        }
      }
    })
    .onReady((ctx: NavDestinationContext) => {
      const param: RepoNavParam | undefined = ctx.pathInfo.param as RepoNavParam | undefined;
      if (param && param.initialViewMode === 'flat') {
        this.viewMode = 'flat';
      }
      if (param && param.webdavId) {
        this.webdavId = param.webdavId;
        StorageService.getInstance().markWebDavRead(this.webdavId);
        this.refreshData();
      } else if (param && param.repoId) {
        this.repoId = param.repoId;
        StorageService.getInstance().markRepoRead(this.repoId);
        this.refreshData();
      }
    })
  }
}

@Reusable
@Component
struct RepoDocRow {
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

  build() {
    Row({ space: 12 }) {
      SymbolGlyph(getFormatSymbol(resolveDocFormat(this.doc)))
        .fontSize(20)
        .fontColor([this.appAccentText])
      Column({ space: 3 }) {
        Row({ space: 6 }) {
          Text(this.doc.title)
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_primary'))
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .layoutWeight(1)
          Text(getFormatBadgeLabel(resolveDocFormat(this.doc), this.doc.fileName))
            .fontSize(10)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.appAccentText)
            .backgroundColor($r('sys.color.comp_background_tertiary'))
            .padding({ left: 5, right: 5, top: 2, bottom: 2 })
            .borderRadius(5)
        }
        .width('100%')
        Text(this.doc.scrollProgress > 0.01
          ? `${this.doc.relativePath} · ${formatBytes(this.doc.fileSize)} · ${Lf('已读 {0}%', [String(Math.round(this.doc.scrollProgress * 100))], this.appLang)}`
          : `${this.doc.relativePath} · ${formatBytes(this.doc.fileSize)}`)
          .fontSize(12)
          .fontColor($r('sys.color.font_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .layoutWeight(1)
      .alignItems(HorizontalAlign.Start)

      Button({ type: ButtonType.Circle }) {
        SymbolGlyph(this.doc.isFavorite ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
          .fontSize(18)
          .fontColor([this.doc.isFavorite ? $r('sys.color.warning') : $r('sys.color.icon_secondary')])
      }
      .width(32)
      .height(32)
      .responseRegion({ x: -8, y: -8, width: 48, height: 48 })
      .accessibilityText(L(this.doc.isFavorite ? '取消收藏' : '加入收藏', this.appLang))
      .backgroundColor(Color.Transparent)
      .onClick(() => {
        StorageService.getInstance().toggleFavorite(this.doc.id);
      })

      SymbolGlyph($r('sys.symbol.chevron_right'))
        .fontSize(16)
        .fontColor([$r('sys.color.icon_secondary')])
    }
    .width('100%')
    .constraintSize({ maxWidth: 760 })
    .padding(14)
    .backgroundColor($r('sys.color.comp_background_list_card'))
    .borderRadius(18)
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

@Reusable
@Component
struct RepoDirRow {
  @Prop node: RepoTreeNode;
  @Prop appLang: ResolvedLanguage = 'zh-Hans';
  @Prop appAccentText: string = '#0A59F7';
  onOpenDir: (target: RepoTreeNode) => void = () => {};
  onMenuDir: (target: RepoTreeNode) => void = () => {};

  aboutToReuse(params: Record<string, Object>): void {
    if (params['node']) {
      this.node = params['node'] as RepoTreeNode;
    }
    if (typeof params['appLang'] === 'string') {
      this.appLang = params['appLang'] as ResolvedLanguage;
    }
    if (typeof params['appAccentText'] === 'string') {
      this.appAccentText = params['appAccentText'] as string;
    }
  }

  build() {
    Row({ space: 12 }) {
      SymbolGlyph($r('sys.symbol.folder_fill'))
        .fontSize(22)
        .fontColor([this.appAccentText])

      Column({ space: 3 }) {
        Text(this.node.name)
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_primary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .width('100%')
        Text(Lf('{0} 份文档', [String(this.node.childCount)], this.appLang))
          .fontSize(12)
          .fontColor($r('sys.color.font_tertiary'))
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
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
    .borderRadius(18)
    .gesture(
      GestureGroup(GestureMode.Exclusive,
        LongPressGesture({ repeat: false, duration: 400 })
          .onAction(() => {
            this.onMenuDir(this.node);
          }),
        TapGesture({ count: 1 })
          .onAction(() => {
            this.onOpenDir(this.node);
          })
      )
    )
  }
}
