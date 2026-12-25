import { BlurStrategy, HdsNavDestination, HdsNavDestinationTitleMode, ScrollEffectType } from '@kit.UIDesignKit';
import { DocItem, ReaderNavParam, RepoConfig, RepoNavParam, RepoTreeNode, ResolvedLanguage, SyncResult, WebDavConfig } from '../models/Models';
import { getFormatBadgeLabel, getFormatSymbol, resolveDocFormat } from '../services/FileFormatUtil';
import { GitHubSyncService } from '../services/GitHubSyncService';
import { L, Lf } from '../services/I18n';
import { StorageService } from '../services/StorageService';
import { WebDavSyncService } from '../services/WebDavSyncService';
import { formatBytes, formatRelativeTime, HDS_TITLE_BAR_HEIGHT_VP, showToastMsg } from './ThemeHelper';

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

  refreshData(): void {
    const storage: StorageService = StorageService.getInstance();
    if (this.webdavId.length > 0) {
      this.webdav = storage.getWebDavById(this.webdavId);
      this.allDocs = storage.getWebDavDocs(this.webdavId);
      return;
    }
    if (!this.repoId) {
      return;
    }
    this.repo = storage.getRepoById(this.repoId);
    this.allDocs = storage.getRepoDocs(this.repoId);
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
  }

  private openDoc(doc: DocItem): void {
    const param: ReaderNavParam = { docId: doc.id };
    const targetPage: string = resolveDocFormat(doc) === 'pdf' ? 'PdfReaderPage' : 'ReaderPage';
    this.navPathStack.pushPathByName(targetPage, param);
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
          ForEach(this.getFilteredDocs(), (doc: DocItem) => {
            ListItem() {
              Row({ space: 12 }) {
                SymbolGlyph(getFormatSymbol(resolveDocFormat(doc)))
                  .fontSize(20)
                  .fontColor([this.appAccentText])
                Column({ space: 3 }) {
                  Row({ space: 6 }) {
                    Text(doc.title)
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('sys.color.font_primary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                    Text(getFormatBadgeLabel(resolveDocFormat(doc), doc.fileName))
                      .fontSize(10)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.appAccentText)
                      .backgroundColor($r('sys.color.comp_background_tertiary'))
                      .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                      .borderRadius(5)
                  }
                  .width('100%')
                  Text(doc.scrollProgress > 0.01
                    ? `${doc.relativePath} · ${formatBytes(doc.fileSize)} · ${Lf('已读 {0}%', [String(Math.round(doc.scrollProgress * 100))], this.appLang)}`
                    : `${doc.relativePath} · ${formatBytes(doc.fileSize)}`)
                    .fontSize(12)
                    .fontColor($r('sys.color.font_tertiary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph(doc.isFavorite ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
                    .fontSize(18)
                    .fontColor([doc.isFavorite ? $r('sys.color.warning') : $r('sys.color.icon_secondary')])
                }
                .width(32)
                .height(32)
                .backgroundColor(Color.Transparent)
                .onClick(() => {
                  StorageService.getInstance().toggleFavorite(doc.id);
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
              .onClick(() => {
                this.openDoc(doc);
              })
            }
          }, (doc: DocItem) => `${doc.id}_${doc.updatedAt}_${doc.isFavorite}_${Math.round(doc.scrollProgress * 100)}`)
        } else {
          ForEach(this.getTreeNodes(), (node: RepoTreeNode) => {
            ListItem() {
              Row({ space: 12 }) {
                SymbolGlyph(node.isDir ? $r('sys.symbol.folder_fill') : (node.doc ? getFormatSymbol(resolveDocFormat(node.doc)) : $r('sys.symbol.doc_text')))
                  .fontSize(22)
                  .fontColor([this.appAccentText])

                Column({ space: 3 }) {
                  Row({ space: 6 }) {
                    Text(node.isDir ? node.name : (node.doc ? node.doc.title : node.name))
                      .fontSize(15)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('sys.color.font_primary'))
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                    if (!node.isDir && node.doc) {
                      Text(getFormatBadgeLabel(resolveDocFormat(node.doc), node.doc.fileName))
                        .fontSize(10)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.appAccentText)
                        .backgroundColor($r('sys.color.comp_background_tertiary'))
                        .padding({ left: 5, right: 5, top: 2, bottom: 2 })
                        .borderRadius(5)
                    }
                  }
                  .width('100%')
                  Text(node.isDir
                    ? Lf('{0} 份文档', [String(node.childCount)], this.appLang)
                    : (node.doc && node.doc.scrollProgress > 0.01
                      ? `${node.name} · ${formatBytes(node.doc.fileSize)} · ${Lf('已读 {0}%', [String(Math.round(node.doc.scrollProgress * 100))], this.appLang)}`
                      : `${node.name} · ${formatBytes(node.doc ? node.doc.fileSize : 0)}`))
                    .fontSize(12)
                    .fontColor($r('sys.color.font_tertiary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                }
                .layoutWeight(1)
                .alignItems(HorizontalAlign.Start)

                if (!node.isDir && node.doc) {
                  Button({ type: ButtonType.Circle }) {
                    SymbolGlyph(node.doc.isFavorite ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'))
                      .fontSize(18)
                      .fontColor([node.doc.isFavorite ? $r('sys.color.warning') : $r('sys.color.icon_secondary')])
                  }
                  .width(32)
                  .height(32)
                  .backgroundColor(Color.Transparent)
                  .onClick(() => {
                    if (node.doc) {
                      StorageService.getInstance().toggleFavorite(node.doc.id);
                    }
                  })
                }

                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(16)
                  .fontColor([$r('sys.color.icon_secondary')])
              }
              .width('100%')
              .constraintSize({ maxWidth: 760 })
              .padding(14)
              .backgroundColor($r('sys.color.comp_background_list_card'))
              .borderRadius(18)
              .onClick(() => {
                if (node.isDir) {
                  this.currentDirPath = node.path;
                } else if (node.doc) {
                  this.openDoc(node.doc);
                }
              })
            }
          }, (node: RepoTreeNode) => `${node.path}_${node.isDir}_${node.childCount}_${node.doc ? node.doc.isFavorite : false}_${node.doc ? Math.round(node.doc.scrollProgress * 100) : 0}`)
        }

        ListItem() {
          Row().height(this.bottomAvoidVp + 24)
        }
      }
      .width('100%')
      .height('100%')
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
