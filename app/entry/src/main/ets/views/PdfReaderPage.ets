import { common } from '@kit.AbilityKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { promptAction } from '@kit.ArkUI';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { pdfService, PdfView, pdfViewManager } from '@kit.PDFKit';
import { harmonyShare, systemShare } from '@kit.ShareKit';
import { HdsNavDestination, HdsNavDestinationTitleMode, HdsNavigationMenuItemOptions, ScrollEffectType } from '@kit.UIDesignKit';
import { DocBookmark, DocItem, OrientationModeSetting, PdfBookmarkItem, ReaderNavParam, ReaderSettings, ResolvedLanguage } from '../models/Models';
import { ExportService } from '../services/ExportService';
import { L, Lf } from '../services/I18n';
import { nextUniqueId } from '../services/SecurityUtil';
import { cloneSettings, StorageService } from '../services/StorageService';
import { applyPreferredOrientation, setKeepScreenOn, showActionMenuList, showToastMsg } from './ThemeHelper';

const MAX_BOOKMARKS: number = 300;
const MAX_BOOKMARK_DEPTH: number = 4;

interface PdfMetaResult {
  pageCount: number;
  bookmarks: Array<PdfBookmarkItem>;
}

function collectBookmarksRecursive(
  items: Array<pdfService.Bookmark>,
  level: number,
  out: Array<PdfBookmarkItem>
): void {
  if (level > MAX_BOOKMARK_DEPTH || out.length >= MAX_BOOKMARKS) {
    return;
  }
  for (let i = 0; i < items.length && out.length < MAX_BOOKMARKS; i++) {
    const bm: pdfService.Bookmark = items[i];
    try {
      const info: pdfService.BookmarkInfo = bm.getBookmarkInfo();
      const dest: pdfService.DestInfo = bm.getDestInfo();
      const title: string = (info.title ?? '').trim();
      const pageIdx: number = dest.pageIndex ?? 0;
      if (title.length > 0 && pageIdx >= 0) {
        out.push({
          title: title,
          pageIndex: pageIdx,
          level: level
        });
      }
      if (bm.hasChild()) {
        const children: Array<pdfService.Bookmark> = bm.getChildren();
        collectBookmarksRecursive(children, level + 1, out);
      }
    } catch {
      // skip malformed bookmark node
    }
  }
}

function extractPdfMeta(filePath: string, password: string): PdfMetaResult {
  const result: PdfMetaResult = { pageCount: 0, bookmarks: [] };
  const pdfDoc: pdfService.PdfDocument = new pdfService.PdfDocument();
  try {
    const parseRes: pdfService.ParseResult = pdfDoc.loadDocument(filePath, password);
    if (parseRes !== pdfService.ParseResult.PARSE_SUCCESS) {
      return result;
    }
    result.pageCount = pdfDoc.getPageCount();
    const roots: Array<pdfService.Bookmark> = pdfDoc.getRootBookmarks();
    if (roots && roots.length > 0) {
      collectBookmarksRecursive(roots, 0, result.bookmarks);
    }
  } catch {
    // ignore metadata extraction errors
  } finally {
    try {
      pdfDoc.releaseDocument();
    } catch {
      // ignore release failure
    }
  }
  return result;
}

@Component
export struct PdfReaderPage {
  navPathStack: NavPathStack = new NavPathStack();
  private pdfController: pdfViewManager.PdfController = new pdfViewManager.PdfController();
  private docLoaded: boolean = false;
  private isLoading: boolean = false;
  private viewMounted: boolean = false;
  private listenersRegistered: boolean = false;
  private lastSavedAt: number = 0;

  @StorageProp('topAvoidVp') topAvoidVp: number = 36;
  @StorageProp('bottomAvoidVp') bottomAvoidVp: number = 28;
  @StorageProp('leftAvoidVp') leftAvoidVp: number = 0;
  @StorageProp('rightAvoidVp') rightAvoidVp: number = 0;
  @StorageProp('isLandscape') isLandscape: boolean = false;
  @StorageProp('appLang') appLang: ResolvedLanguage = 'zh-Hans';
  @StorageProp('appAccent') appAccent: string = '#0A59F7';
  @StorageProp('appAccentText') appAccentText: string = '#0A59F7';

  @State doc: DocItem | undefined = undefined;
  @State settings: ReaderSettings = StorageService.getInstance().getSettings();
  @State totalPages: number = 0;
  @State currentPageIndex: number = 0;
  @State bookmarks: Array<PdfBookmarkItem> = [];
  @State userBookmarks: Array<DocBookmark> = [];
  @State tocTab: 'outline' | 'user' = 'outline';
  @State newBookmarkLabel: string = '';
  @State jumpPageInput: string = '1';

  @State isContinuous: boolean = true;
  @State pageLayout: pdfService.PageLayout = pdfService.PageLayout.LAYOUT_SINGLE;
  @State pageFit: pdfService.PageFit = pdfService.PageFit.FIT_WIDTH;

  @State showTocSheet: boolean = false;
  @State showStyleSheet: boolean = false;
  @State showSearchBar: boolean = false;
  @State searchKeyword: string = '';
  @State searchTotal: number = 0;
  @State searchCurrent: number = 0;

  @State needPassword: boolean = false;
  @State passwordInput: string = '';
  @State passwordError: string = '';
  @State loadErrorMsg: string = '';
  @State loadingDoc: boolean = false;
  private disposed: boolean = false;
  private knockWindowId: number = -1;
  private knockShareHandler: (target: harmonyShare.SharableTarget) => void = (target: harmonyShare.SharableTarget) => {
    if (!this.doc) {
      target.reject(harmonyShare.SharableErrorCode.NO_CONTENT_ERROR).catch(() => {
        // ignore reject error
      });
      return;
    }
    try {
      if (!fileIo.accessSync(this.doc.filePath)) {
        target.reject(harmonyShare.SharableErrorCode.NO_CONTENT_ERROR).catch(() => {
          // ignore reject error
        });
        return;
      }
      const data: systemShare.SharedData = new systemShare.SharedData({
        utd: uniformTypeDescriptor.UniformDataType.PDF,
        uri: fileUri.getUriFromPath(this.doc.filePath),
        title: this.doc.title
      });
      target.share(data).catch(() => {
        // ignore share failure
      });
    } catch {
      target.reject(harmonyShare.SharableErrorCode.NO_CONTENT_ERROR).catch(() => {
        // ignore reject error
      });
    }
  };

  private syncActiveDocState(): void {
    if (!this.doc) {
      return;
    }
    const ratio: number = this.totalPages <= 1 ? 0 : Math.max(0, Math.min(1, this.currentPageIndex / (this.totalPages - 1)));
    AppStorage.setOrCreate('activeDocId', this.doc.id);
    AppStorage.setOrCreate('activeDocTitle', this.doc.title);
    AppStorage.setOrCreate('activeDocFileName', this.doc.fileName);
    AppStorage.setOrCreate('activeDocFilePath', this.doc.filePath);
    AppStorage.setOrCreate('activeDocRatio', ratio);
    AppStorage.setOrCreate('activeDocFormat', 'pdf');
  }

  aboutToAppear(): void {
    try {
      const winId: number = AppStorage.get<number>('mainWindowId') ?? -1;
      if (winId >= 0) {
        harmonyShare.on('knockShare', { windowId: winId }, this.knockShareHandler);
        this.knockWindowId = winId;
      } else {
        harmonyShare.on('knockShare', this.knockShareHandler);
      }
    } catch {
      // knockShare unsupported on this device
    }
  }

  aboutToDisappear(): void {
    try {
      if (this.knockWindowId >= 0) {
        harmonyShare.off('knockShare', { windowId: this.knockWindowId }, this.knockShareHandler);
      } else {
        harmonyShare.off('knockShare', this.knockShareHandler);
      }
    } catch {
      // ignore unsubscribe error
    }
    AppStorage.setOrCreate('activeDocId', '');
    this.disposed = true;
    this.persistProgressNow(true);
    this.releaseSafe();
    setKeepScreenOn(false);
  }

  private persistProgressNow(flushSnapshot: boolean = false): void {
    if (this.doc && this.totalPages > 0) {
      const ratio: number = this.totalPages <= 1 ? 1 : (this.currentPageIndex / (this.totalPages - 1));
      StorageService.getInstance().updateReadProgress(this.doc.id, Math.max(0, Math.min(1, ratio)), flushSnapshot);
      if (flushSnapshot) {
        StorageService.getInstance().flushBackupSnapshot();
      }
    }
  }

  private releaseSafe(): void {
    if (this.docLoaded) {
      try {
        this.pdfController.releaseDocument();
      } catch {
        // ignore release error
      }
      this.docLoaded = false;
    }
  }

  private registerListenersOnce(): void {
    if (this.listenersRegistered) {
      return;
    }
    this.listenersRegistered = true;
    try {
      this.pdfController.registerPageCountChangedListener((count: number) => {
        if (this.disposed) {
          return;
        }
        if (count > 0) {
          this.totalPages = count;
        }
      });
      this.pdfController.registerPageChangedListener((pageIndex: number) => {
        if (this.disposed) {
          return;
        }
        this.currentPageIndex = Math.max(0, pageIndex);
        this.jumpPageInput = String(this.currentPageIndex + 1);
        this.syncActiveDocState();
        const now: number = Date.now();
        if (now - this.lastSavedAt > 800) {
          this.lastSavedAt = now;
          this.persistProgressNow(false);
        }
      });
    } catch {
      // ignore listener registration failure
    }
  }

  private async loadPdfIfReady(password: string = ''): Promise<void> {
    if (!this.viewMounted || !this.doc || this.isLoading) {
      return;
    }
    this.isLoading = true;
    this.loadingDoc = true;
    this.loadErrorMsg = '';
    this.passwordError = '';
    try {
      this.releaseSafe();
      this.registerListenersOnce();
      const meta: PdfMetaResult = extractPdfMeta(this.doc.filePath, password);
      if (meta.pageCount > 0) {
        this.totalPages = meta.pageCount;
      }
      this.bookmarks = meta.bookmarks;
      const pendingRatio: number = AppStorage.get<number>('pendingOpenRatio') ?? -1;
      const startRatio: number = (pendingRatio >= 0 && pendingRatio <= 1) ? pendingRatio : this.doc.scrollProgress;
      if (pendingRatio >= 0 && pendingRatio <= 1) {
        AppStorage.setOrCreate('pendingOpenRatio', -1);
      }
      const initPage: number = meta.pageCount > 1
        ? Math.min(meta.pageCount - 1, Math.max(0, Math.round(startRatio * (meta.pageCount - 1))))
        : 0;

      const parseRes: pdfService.ParseResult = await this.pdfController.loadDocument(
        this.doc.filePath,
        password,
        initPage
      );
      if (this.disposed) {
        if (parseRes === pdfService.ParseResult.PARSE_SUCCESS) {
          try {
            this.pdfController.releaseDocument();
          } catch {
            // ignore release after dispose
          }
        }
        return;
      }
      if (parseRes === pdfService.ParseResult.PARSE_SUCCESS) {
        this.docLoaded = true;
        this.needPassword = false;
        const count: number = this.pdfController.getPageCount();
        if (count > 0) {
          this.totalPages = count;
        }
        this.currentPageIndex = Math.max(0, this.pdfController.getPageIndex());
        this.jumpPageInput = String(this.currentPageIndex + 1);
        this.syncActiveDocState();
        this.applyPdfDisplayOptions();
      } else if (parseRes === pdfService.ParseResult.PARSE_ERROR_PASSWORD) {
        this.needPassword = true;
        this.passwordError = password.length > 0 ? L('密码不正确，请重新输入', this.appLang) : '';
      } else if (parseRes === pdfService.ParseResult.PARSE_ERROR_FILE) {
        this.loadErrorMsg = L('无法读取 PDF 文件，文件可能已损坏或被移除', this.appLang);
      } else if (parseRes === pdfService.ParseResult.PARSE_ERROR_FORMAT) {
        this.loadErrorMsg = L('PDF 格式不受支持或文件头异常', this.appLang);
      } else {
        this.loadErrorMsg = Lf('打开 PDF 失败（错误码 {0}）', [String(parseRes)], this.appLang);
      }
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : L('PDF 加载异常', this.appLang);
      this.loadErrorMsg = msg;
    } finally {
      this.isLoading = false;
      this.loadingDoc = false;
    }
  }

  private applyPdfDisplayOptions(): void {
    if (!this.docLoaded) {
      return;
    }
    try {
      this.pdfController.setPageFit(this.pageFit);
      this.pdfController.setPageContinuous(this.isContinuous);
      this.pdfController.setPageLayout(this.pageLayout);
    } catch {
      // ignore option error
    }
  }

  private jumpToPageNumber(oneBased: number): void {
    if (!this.docLoaded || this.totalPages <= 0) {
      return;
    }
    const clamped: number = Math.max(1, Math.min(this.totalPages, Math.round(oneBased)));
    this.currentPageIndex = clamped - 1;
    this.jumpPageInput = String(clamped);
    this.syncActiveDocState();
    try {
      this.pdfController.goToPage(clamped - 1);
    } catch {
      // ignore goToPage error
    }
  }

  private runPdfSearch(): void {
    if (!this.docLoaded) {
      return;
    }
    const kw: string = this.searchKeyword.trim();
    if (kw.length === 0) {
      try {
        this.pdfController.clearSearch();
      } catch {
        // ignore clear error
      }
      this.searchTotal = 0;
      this.searchCurrent = 0;
      return;
    }
    try {
      this.pdfController.searchKey(kw, (total: number) => {
        this.searchTotal = total;
        this.searchCurrent = total > 0 ? 1 : 0;
      });
    } catch {
      this.searchTotal = 0;
      this.searchCurrent = 0;
    }
  }

  private stepPdfSearch(delta: number): void {
    if (!this.docLoaded || this.searchTotal <= 0) {
      return;
    }
    const nextIdx: number = (this.searchCurrent - 1 + delta + this.searchTotal) % this.searchTotal;
    try {
      this.pdfController.setSearchIndex(nextIdx);
      this.searchCurrent = nextIdx + 1;
    } catch {
      // ignore search nav error
    }
  }

  private refreshUserBookmarks(): void {
    if (!this.doc) {
      this.userBookmarks = [];
      return;
    }
    this.userBookmarks = StorageService.getInstance().getBookmarks(this.doc.id);
  }

  private findCurrentPageBookmark(): DocBookmark | undefined {
    const list: Array<DocBookmark> = this.userBookmarks;
    const page: number = this.currentPageIndex;
    for (let i = 0; i < list.length; i++) {
      if (list[i].pageIndex === page) {
        return list[i];
      }
    }
    return undefined;
  }

  private async openPdfQuickMenu(): Promise<void> {
    const uiCtx: UIContext = this.getUIContext();
    const hasBm: boolean = this.findCurrentPageBookmark() !== undefined;
    const btns: Array<promptAction.Button> = [
      { text: L('跳至首页', this.appLang), color: this.appAccentText },
      { text: L('跳至末页', this.appLang), color: this.appAccentText },
      { text: L(hasBm ? '取消书签' : '添加书签', this.appLang), color: this.appAccentText }
    ];
    const idx: number = await showActionMenuList(uiCtx, L('PDF 快捷操作', this.appLang), btns);
    if (idx === 0) {
      this.jumpToPageNumber(1);
    } else if (idx === 1) {
      this.jumpToPageNumber(this.totalPages);
    } else if (idx === 2) {
      this.toggleCurrentPageBookmark();
    }
  }

  private toggleCurrentPageBookmark(): void {
    if (!this.doc) {
      return;
    }
    const existing: DocBookmark | undefined = this.findCurrentPageBookmark();
    if (existing) {
      StorageService.getInstance().deleteBookmark(existing.id);
      this.refreshUserBookmarks();
      showToastMsg(this.getUIContext(), Lf('已取消第 {0} 页书签', [String(this.currentPageIndex + 1)], this.appLang));
      return;
    }
    this.addCurrentPageBookmark();
  }

  private addCurrentPageBookmark(): void {
    if (!this.doc) {
      return;
    }
    const pageNum: number = this.currentPageIndex + 1;
    const ratio: number = this.totalPages <= 1 ? 1 : (this.currentPageIndex / (this.totalPages - 1));
    const bm: DocBookmark = {
      id: nextUniqueId('pbm'),
      docId: this.doc.id,
      label: this.newBookmarkLabel.trim().length > 0 ? this.newBookmarkLabel.trim() : Lf('第 {0} 页书签', [String(pageNum)], this.appLang),
      excerpt: `${this.doc.title} · P${pageNum}/${Math.max(1, this.totalPages)}`,
      scrollRatio: Math.max(0, Math.min(1, ratio)),
      pageIndex: this.currentPageIndex,
      createdAt: Date.now()
    };
    StorageService.getInstance().addBookmark(bm);
    this.newBookmarkLabel = '';
    this.refreshUserBookmarks();
    showToastMsg(this.getUIContext(), Lf('已收藏第 {0} 页', [String(pageNum)], this.appLang));
  }

  private openTocSheet(): void {
    this.showStyleSheet = false;
    this.jumpPageInput = String(this.currentPageIndex + 1);
    this.refreshUserBookmarks();
    this.showTocSheet = true;
  }

  private openStyleSheet(): void {
    this.showTocSheet = false;
    this.showStyleSheet = true;
  }

  private async triggerExportOrShare(): Promise<void> {
    if (!this.doc) {
      return;
    }
    const uiCtx: UIContext = this.getUIContext();
    let chosenIndex: number = -1;
    try {
      const res = await uiCtx.getPromptAction().showActionMenu({
        title: L('分享或另存 PDF', this.appLang),
        buttons: [
          { text: L('系统分享 PDF 文档', this.appLang), color: this.appAccentText },
          { text: L('另存 PDF 到文件管理', this.appLang), color: this.appAccentText }
        ]
      });
      chosenIndex = res.index;
    } catch {
      return;
    }
    const hostCtx: common.UIAbilityContext = uiCtx.getHostContext() as common.UIAbilityContext;
    try {
      if (chosenIndex === 0) {
        await ExportService.shareOriginalFile(hostCtx, this.doc);
      } else if (chosenIndex === 1) {
        const saved: boolean = await ExportService.exportOriginalFileWithPicker(hostCtx, this.doc);
        if (saved) {
          showToastMsg(uiCtx, L('PDF 已保存', this.appLang));
        }
      }
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : L('操作失败', this.appLang);
      showToastMsg(uiCtx, Lf('导出或分享失败: {0}', [msg], this.appLang));
    }
  }

  private buildMenuItems(): Array<HdsNavigationMenuItemOptions> {
    return [
      {
        content: {
          icon: $r('sys.symbol.list_bullet'),
          label: L('目录跳页', this.appLang),
          action: () => {
            this.openTocSheet();
          }
        }
      },
      {
        content: {
          icon: this.findCurrentPageBookmark() ? $r('sys.symbol.bookmark_fill') : $r('sys.symbol.bookmark'),
          label: L(this.findCurrentPageBookmark() ? '取消书签' : '添加书签', this.appLang),
          action: () => {
            this.toggleCurrentPageBookmark();
          }
        }
      },
      {
        content: {
          icon: $r('sys.symbol.magnifyingglass'),
          label: L('搜索', this.appLang),
          action: () => {
            this.showSearchBar = !this.showSearchBar;
            if (!this.showSearchBar) {
              this.searchKeyword = '';
              this.runPdfSearch();
            }
          }
        }
      },
      {
        content: {
          icon: $r('sys.symbol.slider_horizontal_2'),
          label: L('版式', this.appLang),
          action: () => {
            this.openStyleSheet();
          }
        }
      },
      {
        content: {
          icon: $r('sys.symbol.share'),
          label: L('分享导出', this.appLang),
          action: () => {
            this.triggerExportOrShare();
          }
        }
      },
      {
        content: {
          icon: this.doc?.isFavorite ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'),
          label: L('收藏', this.appLang),
          action: () => {
            if (this.doc) {
              const nextFav: boolean = StorageService.getInstance().toggleFavorite(this.doc.id);
              const refreshed: DocItem | undefined = StorageService.getInstance().getDocById(this.doc.id);
              if (refreshed) {
                this.doc = refreshed;
              }
              showToastMsg(this.getUIContext(), L(nextFav ? '已加入收藏' : '已取消收藏', this.appLang));
            }
          }
        }
      }
    ];
  }

  @Builder
  private orientationChip(labelKey: string, mode: OrientationModeSetting) {
    Text(L(labelKey, this.appLang))
      .fontSize(12)
      .fontWeight(this.settings.orientationMode === mode ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.settings.orientationMode === mode ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.settings.orientationMode === mode ? this.appAccent : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 10, right: 10, top: 7, bottom: 7 })
      .borderRadius(12)
      .layoutWeight(1)
      .textAlign(TextAlign.Center)
      .onClick(() => {
        const next: ReaderSettings = cloneSettings(this.settings);
        next.orientationMode = mode;
        this.settings = next;
        applyPreferredOrientation(mode);
        StorageService.getInstance().saveSettings(this.settings);
      })
  }

  @Builder
  private tocSheetBuilder() {
    Column() {
      Column({ space: 12 }) {
        Row({ space: 8 }) {
          Text(Lf('目录与跳页 ({0})', [String(this.bookmarks.length)], this.appLang))
            .fontSize(13)
            .fontWeight(this.tocTab === 'outline' ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.tocTab === 'outline' ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
            .backgroundColor(this.tocTab === 'outline' ? this.appAccent : $r('sys.color.comp_background_tertiary'))
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(12)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.tocTab = 'outline';
            })

          Text(Lf('我的书签 ({0})', [String(this.userBookmarks.length)], this.appLang))
            .fontSize(13)
            .fontWeight(this.tocTab === 'user' ? FontWeight.Medium : FontWeight.Normal)
            .fontColor(this.tocTab === 'user' ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
            .backgroundColor(this.tocTab === 'user' ? this.appAccent : $r('sys.color.comp_background_tertiary'))
            .padding({ left: 12, right: 12, top: 6, bottom: 6 })
            .borderRadius(12)
            .layoutWeight(1)
            .textAlign(TextAlign.Center)
            .onClick(() => {
              this.tocTab = 'user';
              this.refreshUserBookmarks();
            })
        }
        .width('100%')

        if (this.tocTab === 'user') {
          Row({ space: 8 }) {
            TextInput({ placeholder: L('可选：页码书签备注', this.appLang), text: this.newBookmarkLabel })
              .layoutWeight(1)
              .height(36)
              .backgroundColor($r('sys.color.comp_background_list_card'))
              .borderRadius(10)
              .onChange((val: string) => {
                this.newBookmarkLabel = val;
              })
            Button(Lf('收藏 P{0}', [String(this.currentPageIndex + 1)], this.appLang))
              .height(36)
              .fontSize(12)
              .backgroundColor(this.appAccent)
              .fontColor($r('sys.color.font_on_primary'))
              .onClick(() => {
                this.addCurrentPageBookmark();
              })
          }
          .width('100%')

          if (this.userBookmarks.length === 0) {
            Column({ space: 6 }) {
              SymbolGlyph($r('sys.symbol.bookmark'))
                .fontSize(32)
                .fontColor([$r('sys.color.icon_secondary')])
              Text(L('暂无 PDF 书签，点击上方按钮收藏当前页码', this.appLang))
                .fontSize(13)
                .fontColor($r('sys.color.font_tertiary'))
            }
            .width('100%')
            .padding({ top: 32, bottom: 24 })
          } else {
            List({ space: 6 }) {
              ForEach(this.userBookmarks, (bm: DocBookmark) => {
                ListItem() {
                  Row({ space: 10 }) {
                    SymbolGlyph($r('sys.symbol.bookmark_fill'))
                      .fontSize(18)
                      .fontColor([this.appAccentText])
                    Column({ space: 2 }) {
                      Text(bm.label)
                        .fontSize(14)
                        .fontWeight(FontWeight.Medium)
                        .fontColor($r('sys.color.font_primary'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                      Text(bm.excerpt)
                        .fontSize(12)
                        .fontColor($r('sys.color.font_tertiary'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                    }
                    .layoutWeight(1)
                    .alignItems(HorizontalAlign.Start)

                    Text(`P${(bm.pageIndex ?? 0) + 1}`)
                      .fontSize(12)
                      .fontColor(this.appAccentText)

                    Button({ type: ButtonType.Circle }) {
                      SymbolGlyph($r('sys.symbol.trash'))
                        .fontSize(15)
                        .fontColor([$r('sys.color.icon_secondary')])
                    }
                    .width(28)
                    .height(28)
                    .responseRegion({ x: -8, y: -8, width: 44, height: 44 })
                    .accessibilityText(L('删除书签', this.appLang))
                    .backgroundColor(Color.Transparent)
                    .onClick(() => {
                      StorageService.getInstance().deleteBookmark(bm.id);
                      this.refreshUserBookmarks();
                    })
                  }
                  .width('100%')
                  .padding(12)
                  .backgroundColor($r('sys.color.comp_background_list_card'))
                  .borderRadius(14)
                  .onClick(() => {
                    this.jumpToPageNumber((bm.pageIndex ?? 0) + 1);
                    this.showTocSheet = false;
                  })
                }
              }, (bm: DocBookmark) => bm.id)
            }
            .layoutWeight(1)
            .width('100%')
            .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
          }
        } else {
        Row() {
          Text(L('PDF 目录与快速跳页', this.appLang))
            .fontSize(15)
            .fontWeight(FontWeight.Medium)
            .fontColor($r('sys.color.font_primary'))
            .layoutWeight(1)
          Text(Lf('共 {0} 页', [String(Math.max(1, this.totalPages))], this.appLang))
            .fontSize(13)
            .fontColor($r('sys.color.font_tertiary'))
        }
        .width('100%')

        Column({ space: 10 }) {
          Row({ space: 8 }) {
            Text(L('跳转至第', this.appLang))
              .fontSize(13)
              .fontColor($r('sys.color.font_secondary'))
            TextInput({ text: this.jumpPageInput })
              .width(72)
              .height(34)
              .type(InputType.Number)
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .borderRadius(10)
              .textAlign(TextAlign.Center)
              .onChange((val: string) => {
                this.jumpPageInput = val;
              })
            Text(Lf('/ {0} 页', [String(Math.max(1, this.totalPages))], this.appLang))
              .fontSize(13)
              .fontColor($r('sys.color.font_secondary'))
            Blank()
            Button(L('跳转', this.appLang))
              .height(32)
              .fontSize(12)
              .backgroundColor(this.appAccent)
              .fontColor($r('sys.color.font_on_primary'))
              .onClick(() => {
                const target: number = parseInt(this.jumpPageInput, 10);
                if (!isNaN(target)) {
                  this.jumpToPageNumber(target);
                  this.showTocSheet = false;
                }
              })
          }
          .width('100%')

          if (this.totalPages > 1) {
            Slider({ value: this.currentPageIndex + 1, min: 1, max: this.totalPages, step: 1 })
              .selectedColor(this.appAccent)
              .onChange((val: number, mode: SliderChangeMode) => {
                const pageNum: number = Math.round(val);
                this.jumpPageInput = String(pageNum);
                if (mode === SliderChangeMode.End || mode === SliderChangeMode.Click) {
                  this.jumpToPageNumber(pageNum);
                }
              })
          }
        }
        .width('100%')
        .padding(12)
        .backgroundColor($r('sys.color.comp_background_list_card'))
        .borderRadius(16)

        Text(Lf('书签目录 ({0})', [String(this.bookmarks.length)], this.appLang))
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor($r('sys.color.font_secondary'))
          .width('100%')

        if (this.bookmarks.length === 0) {
          Column({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.book_open_fill'))
              .fontSize(32)
              .fontColor([$r('sys.color.icon_secondary')])
            Text(L('该 PDF 未内置书签目录，可使用上方滑块快速跳页', this.appLang))
              .fontSize(13)
              .fontColor($r('sys.color.font_tertiary'))
              .textAlign(TextAlign.Center)
          }
          .width('100%')
          .padding({ top: 32, bottom: 24 })
        } else {
          List({ space: 4 }) {
            ForEach(this.bookmarks, (item: PdfBookmarkItem, idx: number) => {
              ListItem() {
                Row({ space: 8 }) {
                  Text(item.title)
                    .fontSize(item.level === 0 ? 15 : 14)
                    .fontWeight(item.level === 0 ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(item.pageIndex === this.currentPageIndex ? this.appAccentText : $r('sys.color.font_primary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  Text(`P${item.pageIndex + 1}`)
                    .fontSize(12)
                    .fontColor($r('sys.color.font_tertiary'))
                }
                .width('100%')
                .backgroundColor(item.pageIndex === this.currentPageIndex ? $r('sys.color.comp_background_tertiary') : Color.Transparent)
                .padding({ left: 12 + item.level * 14, right: 12, top: 10, bottom: 10 })
                .borderRadius(12)
                .onClick(() => {
                  this.jumpToPageNumber(item.pageIndex + 1);
                  this.showTocSheet = false;
                })
              }
            }, (item: PdfBookmarkItem, idx: number) => `${idx}_${item.pageIndex}_${item.title}`)
          }
          .layoutWeight(1)
          .width('100%')
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
        }
      }
      .width('100%')
      .height('100%')
      .constraintSize({ maxWidth: 640 })
      .padding({
        left: Math.max(16, this.leftAvoidVp + 12),
        right: Math.max(16, this.rightAvoidVp + 12),
        top: 16,
        bottom: 20
      })
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .backgroundColor($r('sys.color.background_secondary'))
  }

  @Builder
  private styleSheetBuilder() {
    Scroll() {
      Column() {
        Column({ space: 14 }) {
          Text(L('PDF 阅读版式', this.appLang))
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('sys.color.font_primary'))
            .width('100%')

          Column({ space: 12 }) {
            Text(L('页面缩放适应', this.appLang))
              .fontSize(13)
              .fontColor($r('sys.color.font_secondary'))
            Row({ space: 10 }) {
              Button(L('适应宽度', this.appLang))
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .backgroundColor(this.pageFit === pdfService.PageFit.FIT_WIDTH ? this.appAccent : $r('sys.color.comp_background_tertiary'))
                .fontColor(this.pageFit === pdfService.PageFit.FIT_WIDTH ? $r('sys.color.font_on_primary') : $r('sys.color.font_primary'))
                .onClick(() => {
                  this.pageFit = pdfService.PageFit.FIT_WIDTH;
                  this.applyPdfDisplayOptions();
                })
              Button(L('适应整页', this.appLang))
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .backgroundColor(this.pageFit === pdfService.PageFit.FIT_PAGE ? this.appAccent : $r('sys.color.comp_background_tertiary'))
                .fontColor(this.pageFit === pdfService.PageFit.FIT_PAGE ? $r('sys.color.font_on_primary') : $r('sys.color.font_primary'))
                .onClick(() => {
                  this.pageFit = pdfService.PageFit.FIT_PAGE;
                  this.applyPdfDisplayOptions();
                })
            }

            Divider().color($r('sys.color.comp_divider'))

            Text(L('页面布局', this.appLang))
              .fontSize(13)
              .fontColor($r('sys.color.font_secondary'))
            Row({ space: 10 }) {
              Button(L('单页视图', this.appLang))
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .backgroundColor(this.pageLayout === pdfService.PageLayout.LAYOUT_SINGLE ? this.appAccent : $r('sys.color.comp_background_tertiary'))
                .fontColor(this.pageLayout === pdfService.PageLayout.LAYOUT_SINGLE ? $r('sys.color.font_on_primary') : $r('sys.color.font_primary'))
                .onClick(() => {
                  this.pageLayout = pdfService.PageLayout.LAYOUT_SINGLE;
                  this.applyPdfDisplayOptions();
                })
              Button(L('双页视图', this.appLang))
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .backgroundColor(this.pageLayout === pdfService.PageLayout.LAYOUT_DOUBLE ? this.appAccent : $r('sys.color.comp_background_tertiary'))
                .fontColor(this.pageLayout === pdfService.PageLayout.LAYOUT_DOUBLE ? $r('sys.color.font_on_primary') : $r('sys.color.font_primary'))
                .onClick(() => {
                  this.pageLayout = pdfService.PageLayout.LAYOUT_DOUBLE;
                  this.applyPdfDisplayOptions();
                })
            }

            Divider().color($r('sys.color.comp_divider'))

            Row() {
              Column({ space: 2 }) {
                Text(L('连续滚动浏览', this.appLang))
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Text(L('关闭后按整页翻页浏览', this.appLang))
                  .fontSize(12)
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.isContinuous })
                .selectedColor(this.appAccent)
                .onChange((val: boolean) => {
                  this.isContinuous = val;
                  this.applyPdfDisplayOptions();
                })
            }
            .width('100%')

            Divider().color($r('sys.color.comp_divider'))

            Column({ space: 8 }) {
              Text(L('屏幕旋转', this.appLang))
                .fontSize(13)
                .fontColor($r('sys.color.font_secondary'))
              Row({ space: 8 }) {
                this.orientationChip('陀螺仪自动', 'sensor')
                this.orientationChip('跟随系统', 'system')
                this.orientationChip('锁定竖屏', 'portrait')
              }
              .width('100%')
            }
            .width('100%')
            .alignItems(HorizontalAlign.Start)

            Divider().color($r('sys.color.comp_divider'))

            Row() {
              Column({ space: 2 }) {
                Text(L('阅读时保持屏幕常亮', this.appLang))
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Text(L('长文档精读时防止自动熄屏', this.appLang))
                  .fontSize(12)
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.settings.keepScreenOn })
                .selectedColor(this.appAccent)
                .onChange((val: boolean) => {
                  const next: ReaderSettings = cloneSettings(this.settings);
                  next.keepScreenOn = val;
                  this.settings = next;
                  setKeepScreenOn(val);
                  StorageService.getInstance().saveSettings(this.settings);
                })
            }
            .width('100%')
          }
          .padding(14)
          .backgroundColor($r('sys.color.comp_background_list_card'))
          .borderRadius(18)
          .alignItems(HorizontalAlign.Start)
        }
        .width('100%')
        .constraintSize({ maxWidth: 640 })
        .padding({
          left: Math.max(16, this.leftAvoidVp + 12),
          right: Math.max(16, this.rightAvoidVp + 12),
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

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.BottomEnd }) {
        Column() {
          if (this.showSearchBar) {
            Row({ space: 8 }) {
              TextInput({ placeholder: L('在 PDF 中搜索关键词...', this.appLang), text: this.searchKeyword })
                .layoutWeight(1)
                .height(36)
                .onChange((val: string) => {
                  this.searchKeyword = val;
                })
                .onSubmit(() => {
                  this.runPdfSearch();
                })
              Button(L('查找', this.appLang))
                .height(32)
                .fontSize(12)
                .backgroundColor(this.appAccent)
                .fontColor($r('sys.color.font_on_primary'))
                .onClick(() => {
                  this.runPdfSearch();
                })
              Text(`${this.searchCurrent}/${this.searchTotal}`)
                .fontSize(12)
                .fontColor($r('sys.color.font_secondary'))
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.chevron_up'))
                  .fontSize(16)
                  .fontColor([$r('sys.color.icon_primary')])
              }
              .width(32)
              .height(32)
              .responseRegion({ x: -6, y: -6, width: 44, height: 44 })
              .accessibilityText(L('上一处', this.appLang))
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .onClick(() => {
                this.stepPdfSearch(-1);
              })
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.chevron_down'))
                  .fontSize(16)
                  .fontColor([$r('sys.color.icon_primary')])
              }
              .width(32)
              .height(32)
              .responseRegion({ x: -6, y: -6, width: 44, height: 44 })
              .accessibilityText(L('下一处', this.appLang))
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .onClick(() => {
                this.stepPdfSearch(1);
              })
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(15)
                  .fontColor([$r('sys.color.icon_secondary')])
              }
              .width(32)
              .height(32)
              .responseRegion({ x: -6, y: -6, width: 44, height: 44 })
              .accessibilityText(L('关闭搜索', this.appLang))
              .backgroundColor(Color.Transparent)
              .onClick(() => {
                this.showSearchBar = false;
                this.searchKeyword = '';
                this.runPdfSearch();
              })
            }
            .width('100%')
            .padding({
              left: Math.max(14, this.leftAvoidVp + 10),
              right: Math.max(10, this.rightAvoidVp + 8),
              top: 6,
              bottom: 8
            })
            .backgroundColor($r('sys.color.background_secondary'))
          }

          Stack() {
            PdfView({
              controller: this.pdfController,
              pageLayout: this.pageLayout,
              isContinuous: this.isContinuous,
              showScroll: true,
              pageFit: this.pageFit
            })
              .width('100%')
              .height('100%')
              .onAppear(() => {
                this.viewMounted = true;
                this.loadPdfIfReady('');
              })

            if (this.loadingDoc) {
              Column({ space: 10 }) {
                LoadingProgress()
                  .width(36)
                  .height(36)
                  .color(this.appAccent)
                Text(L('正在加载原生 PDF 渲染引擎...', this.appLang))
                  .fontSize(13)
                  .fontColor($r('sys.color.font_secondary'))
              }
              .width('100%')
              .height('100%')
              .justifyContent(FlexAlign.Center)
              .backgroundColor($r('sys.color.background_primary'))
            } else if (this.needPassword) {
              Column({ space: 12 }) {
                SymbolGlyph($r('sys.symbol.lock'))
                  .fontSize(40)
                  .fontColor([this.appAccentText])
                Text(L('此 PDF 已加密保护', this.appLang))
                  .fontSize(17)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('sys.color.font_primary'))
                TextInput({ placeholder: L('请输入文档打开密码', this.appLang), text: this.passwordInput })
                  .type(InputType.Password)
                  .width('82%')
                  .constraintSize({ maxWidth: 340 })
                  .height(42)
                  .backgroundColor($r('sys.color.comp_background_list_card'))
                  .borderRadius(12)
                  .onChange((val: string) => {
                    this.passwordInput = val;
                  })
                  .onSubmit(() => {
                    this.loadPdfIfReady(this.passwordInput);
                  })
                if (this.passwordError.length > 0) {
                  Text(this.passwordError)
                    .fontSize(12)
                    .fontColor($r('sys.color.alert'))
                }
                Button(L('解锁并打开', this.appLang))
                  .width('82%')
                  .constraintSize({ maxWidth: 340 })
                  .height(42)
                  .backgroundColor(this.appAccent)
                  .fontColor($r('sys.color.font_on_primary'))
                  .onClick(() => {
                    this.loadPdfIfReady(this.passwordInput);
                  })
              }
              .width('100%')
              .height('100%')
              .justifyContent(FlexAlign.Center)
              .backgroundColor($r('sys.color.background_secondary'))
            } else if (this.loadErrorMsg.length > 0) {
              Column({ space: 10 }) {
                SymbolGlyph($r('sys.symbol.book_open_fill'))
                  .fontSize(42)
                  .fontColor([$r('sys.color.icon_secondary')])
                Text(this.loadErrorMsg)
                  .fontSize(14)
                  .fontColor($r('sys.color.font_secondary'))
                  .textAlign(TextAlign.Center)
                  .padding({ left: 24, right: 24 })
              }
              .width('100%')
              .height('100%')
              .justifyContent(FlexAlign.Center)
              .backgroundColor($r('sys.color.background_secondary'))
            }
          }
          .layoutWeight(1)
          .width('100%')
        }
        .width('100%')
        .height('100%')
        .bindSheet($$this.showStyleSheet, this.styleSheetBuilder(), {
          height: this.isLandscape ? SheetSize.LARGE : SheetSize.FIT_CONTENT,
          dragBar: true,
          showClose: true,
          backgroundColor: $r('sys.color.background_secondary'),
          onDisappear: () => {
            this.showStyleSheet = false;
          }
        })

        if (this.totalPages > 0 && !this.needPassword && this.loadErrorMsg.length === 0) {
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.book_open_fill'))
              .fontSize(13)
              .fontColor([this.appAccentText])
            Text(Lf('第 {0} / {1} 页', [String(this.currentPageIndex + 1), String(this.totalPages)], this.appLang))
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_primary'))
          }
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .borderRadius(20)
          .backgroundColor($r('sys.color.comp_background_list_card'))
          .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
          .shadow({ radius: 12, color: '#24000000', offsetX: 0, offsetY: 4 })
          .margin({
            right: Math.max(16, this.rightAvoidVp + 12),
            bottom: Math.max(18, this.bottomAvoidVp + 12)
          })
          .gesture(
            GestureGroup(GestureMode.Exclusive,
              LongPressGesture({ repeat: false, duration: 400 })
                .onAction(() => {
                  this.openPdfQuickMenu();
                }),
              TapGesture({ count: 1 })
                .onAction(() => {
                  this.openTocSheet();
                })
            )
          )
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('sys.color.background_primary'))
      .bindSheet($$this.showTocSheet, this.tocSheetBuilder(), {
        height: this.isLandscape ? SheetSize.LARGE : SheetSize.MEDIUM,
        detents: [SheetSize.MEDIUM, SheetSize.LARGE],
        dragBar: true,
        showClose: false,
        backgroundColor: $r('sys.color.background_secondary'),
        onDisappear: () => {
          this.showTocSheet = false;
        }
      })
    }
    .titleMode(HdsNavDestinationTitleMode.MINI)
    .direction(this.appLang === 'ar' ? Direction.Rtl : Direction.Ltr)
    .titleBar({
      avoidLayoutSafeArea: true,
      enableComponentSafeArea: true,
      style: {
        scrollEffectOpts: {
          enableScrollEffect: false,
          scrollEffectType: ScrollEffectType.COMMON_BLUR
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
          mainTitle: this.doc ? this.doc.title : L('PDF 阅读', this.appLang)
        },
        menu: {
          value: this.buildMenuItems()
        }
      }
    })
    .onReady((ctx: NavDestinationContext) => {
      this.settings = StorageService.getInstance().getSettings();
      setKeepScreenOn(this.settings.keepScreenOn);
      const param: ReaderNavParam | undefined = ctx.pathInfo.param as ReaderNavParam | undefined;
      if (param && param.docId) {
        this.doc = StorageService.getInstance().getDocById(param.docId);
        this.syncActiveDocState();
        this.loadPdfIfReady('');
      }
    })
  }
}
