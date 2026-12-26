import { common } from '@kit.AbilityKit';
import { unifiedDataChannel, uniformTypeDescriptor } from '@kit.ArkData';
import { promptAction } from '@kit.ArkUI';
import { util } from '@kit.ArkTS';
import { webview } from '@kit.ArkWeb';
import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { harmonyShare, systemShare } from '@kit.ShareKit';
import { HdsNavDestination, HdsNavDestinationTitleMode, HdsNavigationMenuItemOptions, ScrollEffectType } from '@kit.UIDesignKit';
import {
  AnnotationColor,
  AppAccentColor,
  DocAnnotation,
  DocBookmark,
  DocFileFormat,
  DocItem,
  DocStats,
  getReaderAccentHex,
  OrientationModeSetting,
  ReaderNavParam,
  ReaderSettings,
  ReaderThemeMode,
  ResolvedLanguage,
  TocItem
} from '../models/Models';
import { computeMdInsertEdit, MdEditResult } from '../services/EditorUtil';
import { ExportService } from '../services/ExportService';
import {
  getFileExtension,
  getFormatBadgeLabel,
  isEditableFormat,
  isTtsSupportedFormat,
  resolveDocFormat
} from '../services/FileFormatUtil';
import { getReaderI18nPayload, L, Lf } from '../services/I18n';
import { ImportedFontInfo, ImportService } from '../services/ImportService';
import { nextUniqueId } from '../services/SecurityUtil';
import { cloneSettings, StorageService } from '../services/StorageService';
import { TtsService, TtsStatus } from '../services/TtsService';
import { WebDavSyncService } from '../services/WebDavSyncService';
import { WidgetRefreshService } from '../services/WidgetRefreshService';
import { applyPreferredOrientation, confirmActionDialog, copyTextToClipboard, extractDropRecordsWithRetry, setKeepScreenOn, showActionMenuList, showToastMsg } from './ThemeHelper';

interface MdQuickAction {
  label: string;
  prefix: string;
  suffix: string;
  blockLine: boolean;
}

const MD_QUICK_ACTIONS: Array<MdQuickAction> = [
  { label: 'H1', prefix: '# ', suffix: '', blockLine: true },
  { label: 'H2', prefix: '## ', suffix: '', blockLine: true },
  { label: '加粗', prefix: '**', suffix: '**', blockLine: false },
  { label: '斜体', prefix: '*', suffix: '*', blockLine: false },
  { label: '代码', prefix: '`', suffix: '`', blockLine: false },
  { label: '代码块', prefix: '```\n', suffix: '\n```\n', blockLine: true },
  { label: '待办', prefix: '- [ ] ', suffix: '', blockLine: true },
  { label: '引用', prefix: '> ', suffix: '', blockLine: true },
  { label: '表格', prefix: '| 列1 | 列2 |\n| :--- | :--- |\n| 内容 | 内容 |\n', suffix: '', blockLine: true },
  { label: '分割线', prefix: '---\n', suffix: '', blockLine: true }
];

interface RenderPayload {
  markdown: string;
  docRelPath: string;
  fileName: string;
  format: DocFileFormat;
  theme: string;
  fontSize: number;
  lineHeight: number;
  marginX: number;
  leftPad?: number;
  rightPad?: number;
  topPad: number;
  bottomPad: number;
  initialScrollRatio: number;
  initialSearchKeyword?: string;
  initialAnchor?: string;
  annotations?: Array<DocAnnotation>;
  customFontUrl?: string;
  codeLineNumbers?: boolean;
  codeAutoCollapse?: boolean;
  panguSpacing?: boolean;
  lang?: string;
  i18n?: Record<string, string>;
  accentColor?: string;
}

interface BookmarkContextPayload {
  scrollRatio?: number;
  headingId?: string;
  excerpt?: string;
}

interface SelectionAnnotatePayload {
  quote?: string;
  prefix?: string;
  suffix?: string;
  color?: AnnotationColor;
  needNote?: boolean;
}

interface StylePayload {
  theme: string;
  fontSize: number;
  lineHeight: number;
  marginX: number;
  leftPad?: number;
  rightPad?: number;
  bottomPad?: number;
  customFontUrl?: string;
  codeLineNumbers?: boolean;
  codeAutoCollapse?: boolean;
  panguSpacing?: boolean;
  accentColor?: string;
}

interface TocStatePayload {
  toc?: Array<TocItem>;
  activeId?: string;
  stats?: DocStats;
}

class CloudReadBridge {
  private onToc: (tocJson: string) => void;
  private onStats: (statsJson: string) => void;
  private onProgress: (ratio: number) => void;
  private onCopy: (code: string) => void;
  private onImage: (src: string, alt: string) => void;
  private onExternal: (url: string) => void;
  private onRelDoc: (relPath: string) => void;
  private onSearch: (current: number, total: number) => void;
  private onSvgPng: (b64: string, mode: string) => void;
  private onSvgErr: (msg: string) => void;
  private onWiki: (target: string, anchor: string) => void;
  private onSelAnn: (jsonStr: string) => void;
  private onTapAnn: (annId: string) => void;
  private onImmersive: () => void;

  constructor(
    onToc: (tocJson: string) => void,
    onStats: (statsJson: string) => void,
    onProgress: (ratio: number) => void,
    onCopy: (code: string) => void,
    onImage: (src: string, alt: string) => void,
    onExternal: (url: string) => void,
    onRelDoc: (relPath: string) => void,
    onSearch: (current: number, total: number) => void,
    onSvgPng: (b64: string, mode: string) => void,
    onSvgErr: (msg: string) => void,
    onWiki: (target: string, anchor: string) => void,
    onSelAnn: (jsonStr: string) => void,
    onTapAnn: (annId: string) => void,
    onImmersive: () => void
  ) {
    this.onToc = onToc;
    this.onStats = onStats;
    this.onProgress = onProgress;
    this.onCopy = onCopy;
    this.onImage = onImage;
    this.onExternal = onExternal;
    this.onRelDoc = onRelDoc;
    this.onSearch = onSearch;
    this.onSvgPng = onSvgPng;
    this.onSvgErr = onSvgErr;
    this.onWiki = onWiki;
    this.onSelAnn = onSelAnn;
    this.onTapAnn = onTapAnn;
    this.onImmersive = onImmersive;
  }

  onTocReady(tocJson: string): void {
    this.onToc(tocJson);
  }

  onDocStats(statsJson: string): void {
    this.onStats(statsJson);
  }

  onScrollProgress(ratio: number): void {
    this.onProgress(ratio);
  }

  copyCode(code: string): void {
    this.onCopy(code);
  }

  openImage(src: string, alt: string): void {
    this.onImage(src, alt);
  }

  openExternalUrl(url: string): void {
    this.onExternal(url);
  }

  openRelativeDoc(relPath: string): void {
    this.onRelDoc(relPath);
  }

  onSearchResult(current: number, total: number): void {
    this.onSearch(current, total);
  }

  onSvgPngReady(b64: string, mode: string): void {
    this.onSvgPng(b64, mode);
  }

  onSvgPngError(msg: string): void {
    this.onSvgErr(msg);
  }

  openWikiLink(target: string, anchor: string): void {
    this.onWiki(target, anchor);
  }

  onSelectionAnnotate(jsonStr: string): void {
    this.onSelAnn(jsonStr);
  }

  onAnnotationTap(annId: string): void {
    this.onTapAnn(annId);
  }

  onToggleImmersive(): void {
    this.onImmersive();
  }
}

function getMimeType(filePath: string): string {
  const lower: string = filePath.toLowerCase();
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  if (lower.endsWith('.gif')) return 'image/gif';
  if (lower.endsWith('.webp')) return 'image/webp';
  if (lower.endsWith('.svg')) return 'image/svg+xml';
  if (lower.endsWith('.bmp')) return 'image/bmp';
  return 'application/octet-stream';
}

@Component
export struct ReaderPage {
  navPathStack: NavPathStack = new NavPathStack();
  private webController: webview.WebviewController = new webview.WebviewController();
  private base64Helper: util.Base64Helper = new util.Base64Helper();
  private textEncoder: util.TextEncoder = new util.TextEncoder();
  private lastProgressSavedAt: number = 0;
  private lastProgressRatio: number = 0;
  private webReady: boolean = false;
  private pendingSearchKeyword: string = '';
  private pendingAnchor: string = '';
  private previewTimer: number = -1;
  private ttsService: TtsService = new TtsService();
  private editAreaController: TextAreaController = new TextAreaController();
  private editDraft: string = '';
  private editSelStart: number = 0;
  private editSelEnd: number = 0;

  @StorageProp('isDarkMode') @Watch('onSystemThemeChanged') isDarkMode: boolean = false;
  @StorageProp('appAccentId') @Watch('onSystemThemeChanged') appAccentId: AppAccentColor = 'blue';
  @StorageProp('appAccent') appAccent: string = '#0A59F7';
  @StorageProp('appAccentText') appAccentText: string = '#0A59F7';
  @StorageProp('topAvoidVp') topAvoidVp: number = 36;
  @StorageProp('bottomAvoidVp') bottomAvoidVp: number = 28;
  @StorageProp('leftAvoidVp') @Watch('onLayoutMetricsChanged') leftAvoidVp: number = 0;
  @StorageProp('rightAvoidVp') @Watch('onLayoutMetricsChanged') rightAvoidVp: number = 0;
  @StorageProp('isLandscape') @Watch('onLayoutMetricsChanged') isLandscape: boolean = false;
  @StorageProp('appLang') @Watch('onLanguageChanged') appLang: ResolvedLanguage = 'zh-Hans';

  @State doc: DocItem | undefined = undefined;
  @State settings: ReaderSettings = StorageService.getInstance().getSettings();
  @State tocItems: Array<TocItem> = [];
  @State activeTocId: string = '';
  @State docStats: DocStats = { charCount: 0, wordCount: 0, readMinutes: 1, headingCount: 0 };
  @State scrollProgressPct: number = 0;
  @State showTocSheet: boolean = false;
  @State showStyleSheet: boolean = false;
  @State showSearchBar: boolean = false;
  @State searchKeyword: string = '';
  @State searchCurrent: number = 0;
  @State searchTotal: number = 0;
  @State exporting: boolean = false;
  @State showTtsBar: boolean = false;
  @State ttsStatus: TtsStatus = {
    isPlaying: false,
    isPaused: false,
    currentIndex: 0,
    totalChunks: 0,
    speed: 1.0
  };

  @State previewImageSrc: string = '';
  @State previewImageAlt: string = '';
  @State imgScale: number = 1;
  @State imgOffsetX: number = 0;
  @State imgOffsetY: number = 0;

  @State isEditing: boolean = false;
  @State editInitText: string = '';
  @State immersiveMode: boolean = false;

  @State tocTab: 'toc' | 'bookmarks' | 'annotations' | 'backlinks' = 'toc';
  @State docBookmarks: Array<DocBookmark> = [];
  @State docAnnotations: Array<DocAnnotation> = [];
  @State backlinkDocs: Array<DocItem> = [];
  @State newBookmarkLabel: string = '';

  @State showNoteOverlay: boolean = false;
  @State editingAnnId: string = '';
  @State noteDraftQuote: string = '';
  @State noteDraftPrefix: string = '';
  @State noteDraftSuffix: string = '';
  @State noteDraftColor: AnnotationColor = 'yellow';
  @State noteDraftText: string = '';

  private bridge: CloudReadBridge = new CloudReadBridge(
    (tocJson: string) => {
      try {
        this.tocItems = JSON.parse(tocJson) as Array<TocItem>;
      } catch {
        this.tocItems = [];
      }
    },
    (statsJson: string) => {
      try {
        const parsed: DocStats = JSON.parse(statsJson) as DocStats;
        this.docStats = parsed;
      } catch {
        // ignore invalid stats payload
      }
    },
    (ratio: number) => {
      const clamped: number = Math.max(0, Math.min(1, ratio));
      this.lastProgressRatio = clamped;
      this.scrollProgressPct = Math.round(clamped * 100);
      this.syncActiveDocState();
      const now: number = Date.now();
      if (this.doc && now - this.lastProgressSavedAt > 900) {
        this.lastProgressSavedAt = now;
        StorageService.getInstance().updateReadProgress(this.doc.id, clamped, false);
      }
    },
    (code: string) => {
      if (typeof code !== 'string' || code.length > 512 * 1024) {
        return;
      }
      try {
        const pb: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
        const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, code);
        pb.setDataSync(data);
        showToastMsg(this.getUIContext(), L('代码已复制到剪贴板', this.appLang));
      } catch {
        showToastMsg(this.getUIContext(), L('复制失败', this.appLang));
      }
    },
    (src: string, alt: string) => {
      if (typeof src !== 'string' || src.length === 0) {
        return;
      }
      const pkgPrefix: string = 'https://cloudread.local/pkg/';
      const isSafeDataImg: boolean = /^data:image\/(png|jpe?g|gif|webp|bmp);/i.test(src);
      if (!src.startsWith(pkgPrefix) && !isSafeDataImg) {
        return;
      }
      this.imgScale = 1;
      this.imgOffsetX = 0;
      this.imgOffsetY = 0;
      let resolvedSrc: string = src;
      if (src.startsWith(pkgPrefix) && this.doc) {
        try {
          const rel: string = decodeURIComponent(src.slice(pkgPrefix.length).split('?')[0].split('#')[0]);
          if (rel.length > 0 && !rel.includes('..')) {
            resolvedSrc = fileUri.getUriFromPath(`${this.doc.baseDir}/${rel}`);
          } else {
            return;
          }
        } catch {
          return;
        }
      }
      this.previewImageSrc = resolvedSrc;
      this.previewImageAlt = typeof alt === 'string' ? alt.slice(0, 200) : '';
    },
    (url: string) => {
      if (typeof url !== 'string' || url.length > 2048 || !/^https?:\/\//i.test(url.trim())) {
        return;
      }
      const cleanUrl: string = url.trim();
      try {
        const pb: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
        const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, cleanUrl);
        pb.setDataSync(data);
        showToastMsg(this.getUIContext(), Lf('已复制外链: {0}', [cleanUrl], this.appLang));
      } catch {
        showToastMsg(this.getUIContext(), cleanUrl);
      }
    },
    (relPath: string) => {
      if (!this.doc || typeof relPath !== 'string' || relPath.length === 0 || relPath.length > 512 ||
        relPath.startsWith('/') || relPath.includes('..')) {
        return;
      }
      if (this.isEditing) {
        showToastMsg(this.getUIContext(), L('请先保存或退出编辑后再跳转文档', this.appLang));
        return;
      }
      const nextDoc: DocItem | undefined = StorageService.getInstance().findDocByRelativePath(this.doc.baseDir, relPath);
      if (nextDoc) {
        this.ttsService.stopAndRelease();
        this.showTtsBar = false;
        this.persistProgressNow();
        if (resolveDocFormat(nextDoc) === 'pdf') {
          const param: ReaderNavParam = { docId: nextDoc.id };
          this.navPathStack.pushPathByName('PdfReaderPage', param);
          return;
        }
        this.doc = nextDoc;
        this.activeTocId = '';
        this.lastProgressRatio = nextDoc.scrollProgress;
        this.scrollProgressPct = Math.round(nextDoc.scrollProgress * 100);
        this.syncActiveDocState();
        this.renderCurrentDoc();
        showToastMsg(this.getUIContext(), Lf('已跳转: {0}', [nextDoc.title], this.appLang));
      } else {
        showToastMsg(this.getUIContext(), Lf('未找到仓库文档: {0}', [relPath], this.appLang));
      }
    },
    (current: number, total: number) => {
      this.searchCurrent = current;
      this.searchTotal = total;
    },
    (b64: string, mode: string) => {
      this.handleSvgPngResult(b64, mode);
    },
    (msg: string) => {
      this.exporting = false;
      showToastMsg(this.getUIContext(), Lf('PNG 生成失败: {0}', [msg], this.appLang));
    },
    (target: string, anchor: string) => {
      this.handleOpenWikiLink(target, anchor);
    },
    (jsonStr: string) => {
      this.handleSelectionAnnotate(jsonStr);
    },
    (annId: string) => {
      this.handleAnnotationTap(annId);
    },
    () => {
      if (!this.isEditing) {
        this.immersiveMode = !this.immersiveMode;
      }
    }
  );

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
      const ext: string = getFileExtension(this.doc.fileName);
      let utd: string = uniformTypeDescriptor.UniformDataType.FILE;
      if (ext.length > 0) {
        try {
          utd = uniformTypeDescriptor.getUniformDataTypeByFilenameExtension(ext);
        } catch {
          utd = uniformTypeDescriptor.UniformDataType.FILE;
        }
      }
      const data: systemShare.SharedData = new systemShare.SharedData({
        utd: utd,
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
    AppStorage.setOrCreate('activeDocId', this.doc.id);
    AppStorage.setOrCreate('activeDocTitle', this.doc.title);
    AppStorage.setOrCreate('activeDocFileName', this.doc.fileName);
    AppStorage.setOrCreate('activeDocFilePath', this.doc.filePath);
    AppStorage.setOrCreate('activeDocRatio', this.lastProgressRatio);
    AppStorage.setOrCreate('activeDocFormat', resolveDocFormat(this.doc));
  }

  aboutToAppear(): void {
    this.ttsService.setStatusListener((status: TtsStatus) => {
      this.ttsStatus = status;
    });
    this.ttsService.setErrorListener((msg: string) => {
      showToastMsg(this.getUIContext(), msg);
    });
    this.ttsService.setStopListener(() => {
      this.showTtsBar = false;
    });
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
    if (this.previewTimer !== -1) {
      clearTimeout(this.previewTimer);
      this.previewTimer = -1;
    }
    if (this.isEditing && this.doc && this.editDraft !== this.editInitText) {
      StorageService.getInstance().saveLocalDocText(this.doc.id, this.editDraft);
    }
    this.ttsService.stopAndRelease();
    setKeepScreenOn(false);
    this.persistProgressNow();
  }

  private persistProgressNow(): void {
    if (this.doc) {
      StorageService.getInstance().updateReadProgress(this.doc.id, this.lastProgressRatio, true);
      StorageService.getInstance().flushBackupSnapshot();
      WidgetRefreshService.refreshAllForms().catch(() => {
        // ignore widget refresh failure
      });
    }
  }

  private resolveEffectiveTheme(): string {
    if (this.settings.readerTheme === 'paper') {
      return 'paper';
    }
    if (this.settings.readerTheme === 'green') {
      return 'green';
    }
    if (this.settings.readerTheme === 'oled') {
      return 'oled';
    }
    return this.isDarkMode ? 'dark' : 'light';
  }

  private resolveThemeBgHex(): string {
    if (this.settings.readerTheme === 'paper') {
      return '#F6F1E7';
    }
    if (this.settings.readerTheme === 'green') {
      return '#E3EDCD';
    }
    if (this.settings.readerTheme === 'oled') {
      return '#000000';
    }
    return this.isDarkMode ? '#0F1115' : '#FFFFFF';
  }

  private resolveCustomFontUrl(): string {
    const fn: string = this.settings.customFontFile ?? '';
    return fn.length > 0 ? `https://cloudread.local/fonts/${encodeURIComponent(fn)}` : '';
  }

  private scheduleLivePreview(): void {
    if (!this.webReady || !this.isEditing || !this.isLandscape || this.currentDocFormat() !== 'md') {
      return;
    }
    if (this.previewTimer !== -1) {
      clearTimeout(this.previewTimer);
    }
    this.previewTimer = setTimeout(() => {
      this.previewTimer = -1;
      const bytes: Uint8Array = this.textEncoder.encodeInto(this.editDraft);
      const b64: string = this.base64Helper.encodeToStringSync(bytes);
      this.webController.runJavaScript(`window.crPreviewMarkdown('${b64}')`).catch(() => {
        // ignore live preview error
      });
    }, 300);
  }

  private async handleInsertPhoto(): Promise<void> {
    if (!this.doc) {
      return;
    }
    try {
      const relPath: string = await ImportService.importPhotoToDocDir(this.doc.baseDir);
      if (relPath.length > 0) {
        this.applyMdQuickEdit(`![${L('图片', this.appLang)}](${relPath})\n`, '', true);
        showToastMsg(this.getUIContext(), L('图片已插入', this.appLang));
      }
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : L('插图失败', this.appLang);
      showToastMsg(this.getUIContext(), msg);
    }
  }

  onSystemThemeChanged(): void {
    this.pushStyleOnly();
  }

  onLayoutMetricsChanged(): void {
    this.pushStyleOnly(false);
  }

  onLanguageChanged(): void {
    if (!this.webReady) {
      return;
    }
    const i18nJson: string = JSON.stringify(JSON.stringify(getReaderI18nPayload()));
    this.webController.runJavaScript(`window.crSetLang && window.crSetLang(${JSON.stringify(this.appLang)}, ${i18nJson})`).catch(() => {
      // ignore language update error
    });
  }

  private currentDocFormat(): DocFileFormat {
    return this.doc ? resolveDocFormat(this.doc) : 'md';
  }

  private async handleSvgPngResult(b64: string, mode: string): Promise<void> {
    if (!this.doc) {
      this.exporting = false;
      return;
    }
    const uiCtx: UIContext = this.getUIContext();
    const hostCtx: common.UIAbilityContext = uiCtx.getHostContext() as common.UIAbilityContext;
    try {
      if (mode === 'share') {
        await ExportService.shareBase64Png(hostCtx, b64, this.doc);
      } else {
        const saved: boolean = await ExportService.exportBase64PngWithPicker(hostCtx, b64, this.doc.title);
        if (saved) {
          showToastMsg(uiCtx, L('PNG 图片已保存', this.appLang));
        }
      }
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : L('操作失败', this.appLang);
      showToastMsg(uiCtx, Lf('PNG 导出或分享失败: {0}', [msg], this.appLang));
    } finally {
      this.exporting = false;
    }
  }

  private refreshMetaLists(): void {
    if (!this.doc) {
      this.docBookmarks = [];
      this.docAnnotations = [];
      this.backlinkDocs = [];
      return;
    }
    const storage: StorageService = StorageService.getInstance();
    this.docBookmarks = storage.getBookmarks(this.doc.id);
    this.docAnnotations = storage.getAnnotations(this.doc.id);
    this.backlinkDocs = storage.findBacklinks(this.doc);
  }

  private pushAnnotationsToWeb(): void {
    if (!this.webReady) {
      return;
    }
    const jsonArg: string = JSON.stringify(JSON.stringify(this.docAnnotations));
    this.webController.runJavaScript(`window.crUpdateAnnotations(${jsonArg})`).catch(() => {
      // ignore update annotations error
    });
  }

  private handleOpenWikiLink(target: string, anchor: string): void {
    if (!this.doc) {
      return;
    }
    if (target.length === 0 && anchor.length > 0) {
      this.webController.runJavaScript(`window.crScrollToHeading(${JSON.stringify(anchor)})`).catch(() => {
        // ignore scroll error
      });
      return;
    }
    if (this.isEditing) {
      showToastMsg(this.getUIContext(), L('请先保存或退出编辑后再跳转文档', this.appLang));
      return;
    }
    const found: DocItem | undefined = StorageService.getInstance().findDocByWikiTarget(target);
    if (!found) {
      showToastMsg(this.getUIContext(), Lf('未找到双链文档: [[{0}]]', [target], this.appLang));
      return;
    }
    this.ttsService.stopAndRelease();
    this.showTtsBar = false;
    this.persistProgressNow();
    if (resolveDocFormat(found) === 'pdf') {
      const param: ReaderNavParam = { docId: found.id };
      this.navPathStack.pushPathByName('PdfReaderPage', param);
      return;
    }
    this.doc = found;
    this.pendingAnchor = anchor;
    this.activeTocId = '';
    this.lastProgressRatio = found.scrollProgress;
    this.scrollProgressPct = Math.round(found.scrollProgress * 100);
    this.refreshMetaLists();
    this.renderCurrentDoc();
    showToastMsg(this.getUIContext(), Lf('双链跳转: {0}', [found.title], this.appLang));
  }

  private handleSelectionAnnotate(jsonStr: string): void {
    if (!this.doc) {
      return;
    }
    try {
      const payload: SelectionAnnotatePayload = JSON.parse(jsonStr) as SelectionAnnotatePayload;
      const quote: string = (payload.quote ?? '').trim();
      if (quote.length === 0) {
        return;
      }
      const color: AnnotationColor = payload.color ?? 'yellow';
      if (payload.needNote) {
        this.editingAnnId = '';
        this.noteDraftQuote = quote;
        this.noteDraftPrefix = payload.prefix ?? '';
        this.noteDraftSuffix = payload.suffix ?? '';
        this.noteDraftColor = color;
        this.noteDraftText = '';
        this.showNoteOverlay = true;
      } else {
        const ann: DocAnnotation = {
          id: nextUniqueId('ann'),
          docId: this.doc.id,
          quote: quote,
          prefix: payload.prefix ?? '',
          suffix: payload.suffix ?? '',
          note: '',
          color: color,
          createdAt: Date.now()
        };
        StorageService.getInstance().addAnnotation(ann);
        this.refreshMetaLists();
        this.pushAnnotationsToWeb();
        showToastMsg(this.getUIContext(), L('已添加高亮', this.appLang));
      }
    } catch {
      // ignore invalid selection JSON
    }
  }

  private handleAnnotationTap(annId: string): void {
    const found: DocAnnotation | undefined = this.docAnnotations.find((a: DocAnnotation) => a.id === annId);
    if (!found) {
      return;
    }
    this.editingAnnId = found.id;
    this.noteDraftQuote = found.quote;
    this.noteDraftPrefix = found.prefix;
    this.noteDraftSuffix = found.suffix;
    this.noteDraftColor = found.color;
    this.noteDraftText = found.note;
    this.showNoteOverlay = true;
  }

  private findNearbyBookmark(ratio?: number): DocBookmark | undefined {
    const targetRatio: number = ratio !== undefined ? ratio : this.lastProgressRatio;
    const list: Array<DocBookmark> = this.docBookmarks;
    const activeId: string = this.activeTocId;
    if (activeId.length > 0) {
      for (let i = 0; i < list.length; i++) {
        if (list[i].headingId === activeId) {
          return list[i];
        }
      }
    }
    for (let i = 0; i < list.length; i++) {
      const bm: DocBookmark = list[i];
      if ((!bm.headingId || activeId.length === 0 || bm.headingId === activeId) &&
        Math.abs(bm.scrollRatio - targetRatio) < 0.02) {
        return bm;
      }
    }
    return undefined;
  }

  private async openProgressQuickMenu(): Promise<void> {
    const uiCtx: UIContext = this.getUIContext();
    const hasNearby: boolean = this.findNearbyBookmark() !== undefined;
    const btns: Array<promptAction.Button> = [
      { text: L('跳至文档末尾', this.appLang), color: this.appAccentText },
      { text: L(hasNearby ? '取消书签' : '添加书签', this.appLang), color: this.appAccentText },
      { text: L(this.immersiveMode ? '退出沉浸阅读' : '开启沉浸阅读', this.appLang), color: this.appAccentText }
    ];
    const idx: number = await showActionMenuList(uiCtx, L('快捷阅读操作', this.appLang), btns);
    if (idx === 0) {
      this.webController.runJavaScript('window.crScrollToRatio(1)').catch(() => {
        // ignore scroll end error
      });
    } else if (idx === 1) {
      this.toggleQuickBookmark();
    } else if (idx === 2) {
      this.immersiveMode = !this.immersiveMode;
    }
  }

  private async openBookmarkActionMenu(bm: DocBookmark): Promise<void> {
    const uiCtx: UIContext = this.getUIContext();
    const btns: Array<promptAction.Button> = [
      { text: L('复制书签摘要', this.appLang), color: this.appAccentText },
      { text: L('删除书签', this.appLang), color: '#E84026' }
    ];
    const idx: number = await showActionMenuList(uiCtx, bm.label.slice(0, 18), btns);
    if (idx === 0) {
      if (copyTextToClipboard(`${bm.label}\n${bm.excerpt}`)) {
        showToastMsg(uiCtx, L('已复制', this.appLang));
      }
    } else if (idx === 1) {
      StorageService.getInstance().deleteBookmark(bm.id);
      this.refreshMetaLists();
    }
  }

  private async openAnnotationActionMenu(ann: DocAnnotation): Promise<void> {
    const uiCtx: UIContext = this.getUIContext();
    const btns: Array<promptAction.Button> = [
      { text: L('编辑批注与颜色', this.appLang), color: this.appAccentText },
      { text: L('复制摘录与批注', this.appLang), color: this.appAccentText },
      { text: L('删除高亮', this.appLang), color: '#E84026' }
    ];
    const idx: number = await showActionMenuList(uiCtx, ann.quote.slice(0, 18), btns);
    if (idx === 0) {
      this.showTocSheet = false;
      this.handleAnnotationTap(ann.id);
    } else if (idx === 1) {
      const content: string = ann.note.length > 0 ? `${ann.quote}\n${ann.note}` : ann.quote;
      if (copyTextToClipboard(content)) {
        showToastMsg(uiCtx, L('已复制', this.appLang));
      }
    } else if (idx === 2) {
      StorageService.getInstance().deleteAnnotation(ann.id);
      this.refreshMetaLists();
      this.pushAnnotationsToWeb();
    }
  }

  private async openTocItemActionMenu(item: TocItem, index: number): Promise<void> {
    if (!this.doc) {
      return;
    }
    const uiCtx: UIContext = this.getUIContext();
    const btns: Array<promptAction.Button> = [
      { text: L('在此章节添加书签', this.appLang), color: this.appAccentText },
      { text: L('复制章节标题', this.appLang), color: this.appAccentText }
    ];
    const idx: number = await showActionMenuList(uiCtx, item.text.slice(0, 18), btns);
    if (idx === 0) {
      if (item.id.length > 0 && this.docBookmarks.some((b: DocBookmark) => b.headingId === item.id)) {
        showToastMsg(uiCtx, L('该章节已存在书签', this.appLang));
        return;
      }
      const total: number = Math.max(1, this.tocItems.length);
      let realRatio: number = Math.max(0, Math.min(1, index / total));
      if (this.webReady && item.id.length > 0) {
        try {
          const rawRatio: string = await this.webController.runJavaScript(
            `window.crGetHeadingRatio(${JSON.stringify(item.id)})`
          );
          const parsedRatio: number = Number(rawRatio);
          if (Number.isFinite(parsedRatio) && parsedRatio >= 0 && parsedRatio <= 1) {
            realRatio = parsedRatio;
          }
        } catch {
          // fallback to index ratio
        }
      }
      const bm: DocBookmark = {
        id: nextUniqueId('hbm'),
        docId: this.doc.id,
        label: item.text.trim().slice(0, 32),
        excerpt: item.text.trim(),
        scrollRatio: realRatio,
        headingId: item.id,
        createdAt: Date.now()
      };
      StorageService.getInstance().addBookmark(bm);
      this.refreshMetaLists();
      showToastMsg(uiCtx, L('已添加书签', this.appLang));
    } else if (idx === 1) {
      if (copyTextToClipboard(item.text)) {
        showToastMsg(uiCtx, L('已复制', this.appLang));
      }
    }
  }

  private async toggleQuickBookmark(): Promise<void> {
    if (!this.doc || this.isEditing) {
      return;
    }
    const existing: DocBookmark | undefined = this.findNearbyBookmark();
    if (existing) {
      StorageService.getInstance().deleteBookmark(existing.id);
      this.refreshMetaLists();
      showToastMsg(this.getUIContext(), L('已取消当前位置书签', this.appLang));
      return;
    }
    await this.addCurrentPositionBookmark();
  }

  private async addCurrentPositionBookmark(): Promise<void> {
    if (!this.doc) {
      return;
    }
    let ratio: number = this.lastProgressRatio;
    let headingId: string = this.activeTocId;
    let excerpt: string = this.doc.title;
    if (this.webReady) {
      try {
        const rawRes: string = await this.webController.runJavaScript('window.crCaptureBookmarkContext()');
        if (rawRes) {
          let parsed: Object | string = JSON.parse(rawRes) as Object | string;
          if (typeof parsed === 'string') {
            parsed = JSON.parse(parsed) as Object;
          }
          const ctx: BookmarkContextPayload = parsed as BookmarkContextPayload;
          if (typeof ctx.scrollRatio === 'number') {
            ratio = Math.max(0, Math.min(1, ctx.scrollRatio));
          }
          if (typeof ctx.headingId === 'string') {
            headingId = ctx.headingId;
          }
          if (typeof ctx.excerpt === 'string' && ctx.excerpt.trim().length > 0) {
            excerpt = ctx.excerpt.trim();
          }
        }
      } catch {
        // fallback to last known scroll progress
      }
    }
    let labelText: string = this.newBookmarkLabel.trim();
    if (labelText.length === 0) {
      const matchedHeading: TocItem | undefined = headingId.length > 0
        ? this.tocItems.find((t: TocItem) => t.id === headingId)
        : undefined;
      if (matchedHeading && matchedHeading.text.trim().length > 0) {
        labelText = `${matchedHeading.text.trim().slice(0, 24)} · ${Math.round(ratio * 100)}%`;
      } else {
        labelText = Lf('{0}% 位置书签', [String(Math.round(ratio * 100))], this.appLang);
      }
    }
    const bm: DocBookmark = {
      id: nextUniqueId('bm'),
      docId: this.doc.id,
      label: labelText,
      excerpt: excerpt,
      scrollRatio: ratio,
      headingId: headingId,
      createdAt: Date.now()
    };
    StorageService.getInstance().addBookmark(bm);
    this.newBookmarkLabel = '';
    this.refreshMetaLists();
    showToastMsg(this.getUIContext(), L('已添加书签', this.appLang));
  }

  private exportAnnotationsToNote(): void {
    if (this.isEditing) {
      showToastMsg(this.getUIContext(), L('请先退出编辑再导出读书笔记', this.appLang));
      return;
    }
    if (!this.doc || this.docAnnotations.length === 0) {
      showToastMsg(this.getUIContext(), L('当前文档暂无高亮批注', this.appLang));
      return;
    }
    const lines: Array<string> = [
      `---`,
      `tags: [${L('读书笔记', this.appLang)}, ${L('批注', this.appLang)}]`,
      `---`,
      ``,
      `# ${this.doc.title} · ${L('划线批注汇总', this.appLang)}`,
      ``,
      `> ${L('来源文档：', this.appLang)}[[${this.doc.title}]]`,
      ``
    ];
    for (let i = 0; i < this.docAnnotations.length; i++) {
      const a: DocAnnotation = this.docAnnotations[i];
      lines.push(`> ${a.quote}`);
      if (a.note.trim().length > 0) {
        lines.push(``);
        lines.push(`**${L('批注', this.appLang)}**：${a.note.trim()}`);
      }
      lines.push(``);
      lines.push(`---`);
      lines.push(``);
    }
    const created: DocItem = StorageService.getInstance().createLocalDoc(`${this.doc.title}_${L('读书笔记', this.appLang)}`, lines.join('\n'));
    this.showTocSheet = false;
    showToastMsg(this.getUIContext(), Lf('已导出：{0}', [created.title], this.appLang));
    const param: ReaderNavParam = { docId: created.id };
    this.navPathStack.pushPathByName('ReaderPage', param);
  }

  private annotationColorHex(color: AnnotationColor): string {
    if (color === 'green') return '#4ADE80';
    if (color === 'blue') return '#60A5FA';
    if (color === 'pink') return '#F472B6';
    return '#FACC15';
  }

  private renderCurrentDoc(): void {
    if (!this.webReady || !this.doc) {
      return;
    }
    const kwToApply: string = this.pendingSearchKeyword;
    this.pendingSearchKeyword = '';
    const anchorToApply: string = this.pendingAnchor;
    this.pendingAnchor = '';
    const markdown: string = StorageService.getInstance().readDocText(this.doc);
    this.refreshMetaLists();
    const payload: RenderPayload = {
      markdown: markdown,
      docRelPath: this.doc.relativePath,
      fileName: this.doc.fileName,
      format: resolveDocFormat(this.doc),
      theme: this.resolveEffectiveTheme(),
      fontSize: this.settings.fontSize,
      lineHeight: this.settings.lineHeight,
      marginX: this.settings.marginX,
      leftPad: Math.max(this.settings.marginX, Math.round(this.leftAvoidVp + 12)),
      rightPad: Math.max(this.settings.marginX, Math.round(this.rightAvoidVp + 12)),
      topPad: 14,
      bottomPad: Math.max(48, Math.round(this.bottomAvoidVp + 36)),
      initialScrollRatio: this.doc.scrollProgress,
      initialSearchKeyword: kwToApply.length > 0 ? kwToApply : undefined,
      initialAnchor: anchorToApply.length > 0 ? anchorToApply : undefined,
      annotations: this.docAnnotations,
      customFontUrl: this.resolveCustomFontUrl(),
      codeLineNumbers: this.settings.codeLineNumbers ?? true,
      codeAutoCollapse: this.settings.codeAutoCollapse ?? true,
      panguSpacing: this.settings.panguSpacing ?? false,
      lang: this.appLang,
      i18n: getReaderI18nPayload(),
      accentColor: getReaderAccentHex(this.appAccentId, this.resolveEffectiveTheme() === 'dark' || this.resolveEffectiveTheme() === 'oled')
    };
    const bytes: Uint8Array = this.textEncoder.encodeInto(JSON.stringify(payload));
    const b64: string = this.base64Helper.encodeToStringSync(bytes);
    this.webController.runJavaScript(`window.crRender('${b64}')`).catch(() => {
      // ignore render script invocation error
    });
  }

  private pushStyleOnly(persist: boolean = true): void {
    if (persist) {
      StorageService.getInstance().saveSettings(this.settings);
    }
    if (!this.webReady) {
      return;
    }
    const style: StylePayload = {
      theme: this.resolveEffectiveTheme(),
      fontSize: this.settings.fontSize,
      lineHeight: this.settings.lineHeight,
      marginX: this.settings.marginX,
      leftPad: Math.max(this.settings.marginX, Math.round(this.leftAvoidVp + 12)),
      rightPad: Math.max(this.settings.marginX, Math.round(this.rightAvoidVp + 12)),
      bottomPad: Math.max(48, Math.round(this.bottomAvoidVp + 36)),
      customFontUrl: this.resolveCustomFontUrl(),
      codeLineNumbers: this.settings.codeLineNumbers ?? true,
      codeAutoCollapse: this.settings.codeAutoCollapse ?? true,
      panguSpacing: this.settings.panguSpacing ?? false,
      accentColor: getReaderAccentHex(this.appAccentId, this.resolveEffectiveTheme() === 'dark' || this.resolveEffectiveTheme() === 'oled')
    };
    const jsonArg: string = JSON.stringify(JSON.stringify(style));
    this.webController.runJavaScript(`window.crApplyStyle(${jsonArg})`).catch(() => {
      // ignore style update error
    });
  }

  private syncTocFromWeb(): void {
    if (!this.webReady) {
      return;
    }
    this.webController.runJavaScript('window.crGetTocState()').then((rawRes: string) => {
      if (!rawRes) {
        return;
      }
      try {
        let parsed: Object | string = JSON.parse(rawRes) as Object | string;
        if (typeof parsed === 'string') {
          parsed = JSON.parse(parsed) as Object;
        }
        const stateObj: TocStatePayload = parsed as TocStatePayload;
        if (Array.isArray(stateObj.toc)) {
          this.tocItems = stateObj.toc;
        }
        if (typeof stateObj.activeId === 'string') {
          this.activeTocId = stateObj.activeId;
        }
        if (stateObj.stats) {
          this.docStats = stateObj.stats;
        }
      } catch {
        // ignore invalid TOC state payload
      }
    }).catch(() => {
      // ignore runJavaScript error
    });
  }

  private openTocSheet(): void {
    this.showStyleSheet = false;
    this.syncTocFromWeb();
    this.refreshMetaLists();
    this.showTocSheet = true;
  }

  private openStyleSheet(): void {
    this.showTocSheet = false;
    this.showStyleSheet = true;
  }

  private async toggleTtsReader(): Promise<void> {
    if (this.showTtsBar) {
      this.ttsService.stopAndRelease();
      this.showTtsBar = false;
      return;
    }
    if (!this.doc) {
      return;
    }
    if (this.isEditing) {
      showToastMsg(this.getUIContext(), L('请先退出编辑再开启朗读', this.appLang));
      return;
    }
    let paragraphs: Array<string> = [];
    if (this.webReady) {
      try {
        const rawRes: string = await this.webController.runJavaScript('window.crGetSpeechParagraphs()');
        if (rawRes) {
          let parsed: Object | string = JSON.parse(rawRes) as Object | string;
          if (typeof parsed === 'string') {
            parsed = JSON.parse(parsed) as Object;
          }
          if (Array.isArray(parsed)) {
            const arr: Array<Object> = parsed as Array<Object>;
            for (let i = 0; i < arr.length; i++) {
              if (typeof arr[i] === 'string') {
                paragraphs.push(arr[i] as string);
              }
            }
          }
        }
      } catch {
        paragraphs = [];
      }
    }
    if (paragraphs.length === 0) {
      const mdText: string = StorageService.getInstance().readDocText(this.doc);
      paragraphs = TtsService.extractPlainParagraphsFromMarkdown(mdText);
    }
    const hostCtx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const ok: boolean = await this.ttsService.startParagraphs(paragraphs, hostCtx, this.doc.title);
    if (ok) {
      this.showTtsBar = true;
    } else {
      showToastMsg(this.getUIContext(), this.ttsService.getLastError() || L('当前设备离线语音引擎暂不可用', this.appLang));
    }
  }

  private enterEditMode(): void {
    if (!this.doc) {
      return;
    }
    this.ttsService.stopAndRelease();
    this.showTtsBar = false;
    const raw: string = StorageService.getInstance().readDocText(this.doc);
    this.editDraft = raw;
    this.editInitText = raw;
    this.editSelStart = raw.length;
    this.editSelEnd = raw.length;
    this.isEditing = true;
  }

  private applyMdQuickEdit(prefix: string, suffix: string, blockLine: boolean): void {
    let start: number = this.editSelStart;
    let end: number = this.editSelEnd;
    try {
      const sel: TextRange = this.editAreaController.getSelection();
      if (typeof sel.start === 'number' && typeof sel.end === 'number' && sel.start >= 0 && sel.end >= 0) {
        start = sel.start;
        end = sel.end;
      }
    } catch {
      // fallback to tracked selection range
    }
    const res: MdEditResult = computeMdInsertEdit(this.editDraft, start, end, prefix, suffix, blockLine);
    try {
      this.editAreaController.clearPreviewText();
      if (res.deleteEnd > res.deleteStart) {
        this.editAreaController.deleteText({ start: res.deleteStart, end: res.deleteEnd });
      }
      this.editAreaController.addText(res.insertText, { offset: res.insertOffset });
      this.editAreaController.caretPosition(res.nextCaret);
      this.editAreaController.scrollToVisible({ start: res.nextCaret, end: res.nextCaret });
    } catch {
      // update local draft even if controller is temporarily detached
    }
    this.editDraft = res.nextText;
    this.editSelStart = res.nextCaret;
    this.editSelEnd = res.nextCaret;
    this.scheduleLivePreview();
  }

  private insertTodayDate(): void {
    const now: Date = new Date();
    const y: number = now.getFullYear();
    const m: string = String(now.getMonth() + 1).padStart(2, '0');
    const d: string = String(now.getDate()).padStart(2, '0');
    this.applyMdQuickEdit(`${y}-${m}-${d}`, '', false);
  }

  private async triggerExportOrShare(): Promise<void> {
    if (!this.doc) {
      return;
    }
    if (this.isEditing) {
      showToastMsg(this.getUIContext(), L('请先退出编辑再导出或分享', this.appLang));
      return;
    }
    if (this.exporting) {
      return;
    }
    const uiCtx: UIContext = this.getUIContext();
    const fmt: DocFileFormat = resolveDocFormat(this.doc);
    const extLabel: string = getFileExtension(this.doc.fileName) || `.${fmt}`;
    let chosenIndex: number = -1;
    try {
      if (fmt === 'svg') {
        const res = await uiCtx.getPromptAction().showActionMenu({
          title: L('分享或导出 SVG 矢量图', this.appLang),
          buttons: [
            { text: L('导出为高清 PNG 图片', this.appLang), color: this.appAccentText },
            { text: L('导出为 PDF 文档', this.appLang), color: this.appAccentText },
            { text: L('系统分享 PNG 图片', this.appLang), color: this.appAccentText },
            { text: L('系统分享原 SVG 文件', this.appLang), color: this.appAccentText }
          ]
        });
        chosenIndex = res.index;
      } else {
        const res = await uiCtx.getPromptAction().showActionMenu({
          title: L('分享或导出文档', this.appLang),
          buttons: [
            { text: L('导出为 PDF 文档', this.appLang), color: this.appAccentText },
            { text: L('系统分享 PDF', this.appLang), color: this.appAccentText },
            { text: Lf('系统分享原文件 ({0})', [extLabel], this.appLang), color: this.appAccentText }
          ]
        });
        chosenIndex = res.index;
      }
    } catch {
      return;
    }

    const hostCtx: common.UIAbilityContext = uiCtx.getHostContext() as common.UIAbilityContext;
    this.exporting = true;
    try {
      if (fmt === 'svg') {
        if (chosenIndex === 0) {
          showToastMsg(uiCtx, L('正在渲染高清 PNG...', this.appLang));
          this.webController.runJavaScript(`window.crRequestSvgPng(2, 'save')`).catch(() => {
            this.exporting = false;
            showToastMsg(uiCtx, L('PNG 生成失败', this.appLang));
          });
          return;
        }
        if (chosenIndex === 1) {
          showToastMsg(uiCtx, L('正在生成 PDF...', this.appLang));
          const saved: boolean = await ExportService.exportPdfWithPicker(hostCtx, this.webController, this.doc.title);
          if (saved) {
            showToastMsg(uiCtx, L('PDF 导出成功', this.appLang));
          }
        } else if (chosenIndex === 2) {
          showToastMsg(uiCtx, L('正在准备 PNG 分享...', this.appLang));
          this.webController.runJavaScript(`window.crRequestSvgPng(2, 'share')`).catch(() => {
            this.exporting = false;
            showToastMsg(uiCtx, L('PNG 生成失败', this.appLang));
          });
          return;
        } else if (chosenIndex === 3) {
          await ExportService.shareOriginalFile(hostCtx, this.doc);
        }
      } else {
        if (chosenIndex === 0) {
          showToastMsg(uiCtx, L('正在生成 PDF...', this.appLang));
          const saved: boolean = await ExportService.exportPdfWithPicker(hostCtx, this.webController, this.doc.title);
          if (saved) {
            showToastMsg(uiCtx, L('PDF 导出成功', this.appLang));
          }
        } else if (chosenIndex === 1) {
          showToastMsg(uiCtx, L('正在准备 PDF 分享...', this.appLang));
          await ExportService.sharePdfFile(hostCtx, this.webController, this.doc);
        } else if (chosenIndex === 2) {
          await ExportService.shareOriginalFile(hostCtx, this.doc);
        }
      }
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : L('操作失败', this.appLang);
      showToastMsg(uiCtx, Lf('导出或分享失败: {0}', [msg], this.appLang));
    } finally {
      this.exporting = false;
    }
  }

  private handleInterceptAsset(url: string): WebResourceResponse | null {
    const fontPrefix: string = 'https://cloudread.local/fonts/';
    if (url.startsWith(fontPrefix)) {
      try {
        const fontName: string = decodeURIComponent(url.slice(fontPrefix.length).split('?')[0].split('#')[0]);
        if (fontName.includes('..') || fontName.length === 0) {
          return null;
        }
        const fontPath: string = `${StorageService.getInstance().getFontsDir()}/${fontName}`;
        if (!fileIo.accessSync(fontPath)) {
          return null;
        }
        const stFont: fileIo.Stat = fileIo.statSync(fontPath);
        if (stFont.isDirectory() || stFont.size <= 0 || stFont.size > 40 * 1024 * 1024) {
          return null;
        }
        const fBuf: ArrayBuffer = new ArrayBuffer(stFont.size);
        const fFile: fileIo.File = fileIo.openSync(fontPath, fileIo.OpenMode.READ_ONLY);
        try {
          fileIo.readSync(fFile.fd, fBuf);
        } finally {
          fileIo.closeSync(fFile);
        }
        const lowerFont: string = fontPath.toLowerCase();
        let fontMime: string = 'font/ttf';
        if (lowerFont.endsWith('.woff2')) {
          fontMime = 'font/woff2';
        } else if (lowerFont.endsWith('.otf')) {
          fontMime = 'font/otf';
        }
        const fResp: WebResourceResponse = new WebResourceResponse();
        fResp.setResponseData(fBuf);
        fResp.setResponseEncoding('utf-8');
        fResp.setResponseMimeType(fontMime);
        fResp.setResponseCode(200);
        fResp.setReasonMessage('OK');
        fResp.setResponseIsReady(true);
        return fResp;
      } catch {
        return null;
      }
    }
    const prefix: string = 'https://cloudread.local/pkg/';
    if (this.doc && resolveDocFormat(this.doc) === 'html' &&
      /^https?:\/\//i.test(url) && !url.startsWith('https://cloudread.local/')) {
      const blocked: WebResourceResponse = new WebResourceResponse();
      blocked.setResponseData('');
      blocked.setResponseEncoding('utf-8');
      blocked.setResponseMimeType('text/plain');
      blocked.setResponseCode(403);
      blocked.setReasonMessage('Blocked in offline HTML mode');
      blocked.setResponseIsReady(true);
      return blocked;
    }
    if (!this.doc || !url.startsWith(prefix)) {
      return null;
    }
    try {
      const rawPath: string = decodeURIComponent(url.slice(prefix.length).split('?')[0].split('#')[0]);
      if (rawPath.includes('..') || rawPath.length === 0) {
        return null;
      }
      const targetPath: string = `${this.doc.baseDir}/${rawPath}`;
      if (!fileIo.accessSync(targetPath)) {
        return null;
      }
      const st: fileIo.Stat = fileIo.statSync(targetPath);
      if (st.isDirectory() || st.size <= 0 || st.size > 20 * 1024 * 1024) {
        return null;
      }
      const buf: ArrayBuffer = new ArrayBuffer(st.size);
      const file: fileIo.File = fileIo.openSync(targetPath, fileIo.OpenMode.READ_ONLY);
      try {
        fileIo.readSync(file.fd, buf);
      } finally {
        fileIo.closeSync(file);
      }
      const resp: WebResourceResponse = new WebResourceResponse();
      resp.setResponseData(buf);
      resp.setResponseEncoding('utf-8');
      resp.setResponseMimeType(getMimeType(targetPath));
      resp.setResponseCode(200);
      resp.setReasonMessage('OK');
      resp.setResponseIsReady(true);
      return resp;
    } catch {
      return null;
    }
  }

  private buildMenuItems(): Array<HdsNavigationMenuItemOptions> {
    const fmt: DocFileFormat = this.currentDocFormat();
    const items: Array<HdsNavigationMenuItemOptions> = [];
    if (fmt !== 'svg' && fmt !== 'csv') {
      items.push({
        content: {
          icon: $r('sys.symbol.list_bullet'),
          label: L('目录', this.appLang),
          action: () => {
            this.openTocSheet();
          }
        }
      });
    }
    if (!this.isEditing && this.doc) {
      const hasNearby: boolean = this.findNearbyBookmark() !== undefined;
      items.push({
        content: {
          icon: hasNearby ? $r('sys.symbol.bookmark_fill') : $r('sys.symbol.bookmark'),
          label: L(hasNearby ? '取消书签' : '添加书签', this.appLang),
          action: () => {
            this.toggleQuickBookmark();
          }
        }
      });
    }
    if (isTtsSupportedFormat(fmt)) {
      items.push({
        content: {
          icon: $r('sys.symbol.speaker_wave_2'),
          label: L('朗读', this.appLang),
          action: () => {
            this.toggleTtsReader();
          }
        }
      });
    }
    if (fmt !== 'svg' && fmt !== 'csv') {
      items.push({
        content: {
          icon: $r('sys.symbol.magnifyingglass'),
          label: L('搜索', this.appLang),
          action: () => {
            this.showSearchBar = !this.showSearchBar;
            if (!this.showSearchBar) {
              this.searchKeyword = '';
              this.webController.runJavaScript(`window.crSearch('')`).catch(() => {
                // ignore search clear error
              });
            }
          }
        }
      });
    }
    items.push(
      {
        content: {
          icon: $r('sys.symbol.slider_horizontal_2'),
          label: L('排版', this.appLang),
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
    );

    if (this.doc && this.doc.sourceType !== 'github' && isEditableFormat(fmt)) {
      items.push({
        content: {
          icon: $r('sys.symbol.square_and_pencil'),
          label: L('编辑', this.appLang),
          action: () => {
            if (!this.doc) {
              return;
            }
            if (!this.isEditing) {
              this.enterEditMode();
            } else {
              this.isEditing = false;
            }
          }
        }
      });
    }
    return items;
  }

  @Builder
  private readerThemeChip(labelKey: string, mode: ReaderThemeMode) {
    Text(L(labelKey, this.appLang))
      .fontSize(12)
      .fontWeight(this.settings.readerTheme === mode ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.settings.readerTheme === mode ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.settings.readerTheme === mode ? this.appAccent : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 8, right: 8, top: 8, bottom: 8 })
      .borderRadius(12)
      .layoutWeight(1)
      .textAlign(TextAlign.Center)
      .onClick(() => {
        const next: ReaderSettings = cloneSettings(this.settings);
        next.readerTheme = mode;
        this.settings = next;
        this.pushStyleOnly();
      })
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
        this.pushStyleOnly(true);
      })
  }

  @Builder
  private tocSheetTabChip(tab: 'toc' | 'bookmarks' | 'annotations' | 'backlinks') {
    Text(tab === 'toc'
      ? Lf('目录({0})', [String(this.tocItems.length)], this.appLang)
      : (tab === 'bookmarks'
        ? Lf('书签({0})', [String(this.docBookmarks.length)], this.appLang)
        : (tab === 'annotations'
          ? Lf('批注({0})', [String(this.docAnnotations.length)], this.appLang)
          : Lf('双链({0})', [String(this.backlinkDocs.length)], this.appLang))))
      .fontSize(12)
      .fontWeight(this.tocTab === tab ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.tocTab === tab ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.tocTab === tab ? this.appAccent : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .borderRadius(12)
      .layoutWeight(1)
      .textAlign(TextAlign.Center)
      .onClick(() => {
        this.tocTab = tab;
        this.refreshMetaLists();
      })
  }

  @Builder
  private noteColorDot(color: AnnotationColor) {
    Row()
      .width(26)
      .height(26)
      .borderRadius(13)
      .backgroundColor(this.annotationColorHex(color))
      .border({
        width: this.noteDraftColor === color ? 2.5 : 0,
        color: $r('sys.color.font_primary')
      })
      .onClick(() => {
        this.noteDraftColor = color;
      })
  }

  @Builder
  private tocSheetBuilder() {
    Column() {
      Column() {
        Column({ space: 10 }) {
          Row({ space: 6 }) {
            this.tocSheetTabChip('toc')
            this.tocSheetTabChip('bookmarks')
            this.tocSheetTabChip('annotations')
            this.tocSheetTabChip('backlinks')
          }
          .width('100%')

          if (this.tocTab === 'toc' && this.docStats.wordCount > 0) {
            Text(Lf('约 {0} 字 · {1} 字符 · 预计阅读 {2} 分钟', [String(this.docStats.wordCount), String(this.docStats.charCount), String(this.docStats.readMinutes)], this.appLang))
              .fontSize(12)
              .fontColor($r('sys.color.font_secondary'))
              .width('100%')
          }
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 14, bottom: 10 })

        if (this.tocTab === 'bookmarks') {
          Column({ space: 10 }) {
            Row({ space: 8 }) {
              TextInput({ placeholder: L('可选：书签备注名称', this.appLang), text: this.newBookmarkLabel })
                .layoutWeight(1)
                .height(36)
                .backgroundColor($r('sys.color.comp_background_list_card'))
                .borderRadius(10)
                .onChange((val: string) => {
                  this.newBookmarkLabel = val;
                })
              Button(L('加书签', this.appLang))
                .height(36)
                .fontSize(12)
                .backgroundColor(this.appAccent)
                .fontColor($r('sys.color.font_on_primary'))
                .onClick(() => {
                  this.addCurrentPositionBookmark();
                })
            }
            .width('100%')

            if (this.docBookmarks.length === 0) {
              Column({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.bookmark'))
                  .fontSize(32)
                  .fontColor([$r('sys.color.icon_secondary')])
                Text(L('暂无文内书签，可直接点击右上角书签按钮或此处「加书签」', this.appLang))
                  .fontSize(13)
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .width('100%')
              .padding({ top: 36 })
            } else {
              List({ space: 6 }) {
                ForEach(this.docBookmarks, (bm: DocBookmark) => {
                  ListItem() {
                    Row({ space: 10 }) {
                      SymbolGlyph($r('sys.symbol.bookmark_fill'))
                        .fontSize(18)
                        .fontColor([this.appAccentText])
                      Column({ space: 3 }) {
                        Text(bm.label)
                          .fontSize(14)
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('sys.color.font_primary'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(bm.excerpt)
                          .fontSize(12)
                          .fontColor($r('sys.color.font_secondary'))
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      Text(`${Math.round(bm.scrollRatio * 100)}%`)
                        .fontSize(11)
                        .fontColor($r('sys.color.font_tertiary'))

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
                        this.refreshMetaLists();
                      })
                    }
                    .width('100%')
                    .padding(12)
                    .backgroundColor($r('sys.color.comp_background_list_card'))
                    .borderRadius(14)
                    .gesture(
                      GestureGroup(GestureMode.Exclusive,
                        LongPressGesture({ repeat: false, duration: 400 })
                          .onAction(() => {
                            this.openBookmarkActionMenu(bm);
                          }),
                        TapGesture({ count: 1 })
                          .onAction(() => {
                            this.showTocSheet = false;
                            if (bm.id.startsWith('hbm_') && bm.headingId && bm.headingId.length > 0) {
                              this.webController.runJavaScript(`window.crScrollToHeading(${JSON.stringify(bm.headingId)})`).catch(() => {
                                // ignore scroll script error
                              });
                            } else {
                              this.webController.runJavaScript(`window.crScrollToRatio(${bm.scrollRatio})`).catch(() => {
                                // ignore scroll error
                              });
                            }
                          })
                      )
                    )
                  }
                }, (bm: DocBookmark) => bm.id)
              }
              .layoutWeight(1)
              .width('100%')
              .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            }
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 16 })
        } else if (this.tocTab === 'annotations') {
          Column({ space: 10 }) {
            if (this.docAnnotations.length > 0) {
              Button(L('一键汇总导出读书笔记 (.md)', this.appLang))
                .width('100%')
                .height(36)
                .fontSize(13)
                .backgroundColor(this.appAccent)
                .fontColor($r('sys.color.font_on_primary'))
                .onClick(() => {
                  this.exportAnnotationsToNote();
                })
            }

            if (this.docAnnotations.length === 0) {
              Column({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.pencil_line'))
                  .fontSize(32)
                  .fontColor([$r('sys.color.icon_secondary')])
                Text(L('在正文中长按选中文字即可划线高亮或写批注', this.appLang))
                  .fontSize(13)
                  .fontColor($r('sys.color.font_tertiary'))
                  .textAlign(TextAlign.Center)
              }
              .width('100%')
              .padding({ top: 36 })
            } else {
              List({ space: 6 }) {
                ForEach(this.docAnnotations, (ann: DocAnnotation) => {
                  ListItem() {
                    Row({ space: 10 }) {
                      Row()
                        .width(4)
                        .height(42)
                        .borderRadius(2)
                        .backgroundColor(this.annotationColorHex(ann.color))
                      Column({ space: 4 }) {
                        Text(ann.quote)
                          .fontSize(13)
                          .fontColor($r('sys.color.font_primary'))
                          .maxLines(2)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        if (ann.note.length > 0) {
                          Text(Lf('批注：{0}', [ann.note], this.appLang))
                            .fontSize(12)
                            .fontColor(this.appAccentText)
                            .maxLines(2)
                            .textOverflow({ overflow: TextOverflow.Ellipsis })
                        }
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)

                      Button({ type: ButtonType.Circle }) {
                        SymbolGlyph($r('sys.symbol.trash'))
                          .fontSize(15)
                          .fontColor([$r('sys.color.icon_secondary')])
                      }
                      .width(28)
                      .height(28)
                      .responseRegion({ x: -8, y: -8, width: 44, height: 44 })
                      .accessibilityText(L('删除批注', this.appLang))
                      .backgroundColor(Color.Transparent)
                      .onClick(() => {
                        StorageService.getInstance().deleteAnnotation(ann.id);
                        this.refreshMetaLists();
                        this.pushAnnotationsToWeb();
                      })
                    }
                    .width('100%')
                    .padding(12)
                    .backgroundColor($r('sys.color.comp_background_list_card'))
                    .borderRadius(14)
                    .gesture(
                      GestureGroup(GestureMode.Exclusive,
                        LongPressGesture({ repeat: false, duration: 400 })
                          .onAction(() => {
                            this.openAnnotationActionMenu(ann);
                          }),
                        TapGesture({ count: 1 })
                          .onAction(() => {
                            this.showTocSheet = false;
                            this.webController.runJavaScript(`window.crScrollToAnnotation(${JSON.stringify(ann.id)})`).catch(() => {
                              // ignore scroll error
                            });
                          })
                      )
                    )
                  }
                }, (ann: DocAnnotation) => `${ann.id}_${ann.color}_${ann.note.length}`)
              }
              .layoutWeight(1)
              .width('100%')
              .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            }
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 16 })
        } else if (this.tocTab === 'backlinks') {
          Column({ space: 8 }) {
            Text(L('引用了本文档的 Markdown 文档（[[双链]]）', this.appLang))
              .fontSize(12)
              .fontColor($r('sys.color.font_secondary'))
              .width('100%')

            if (this.backlinkDocs.length === 0) {
              Column({ space: 6 }) {
                SymbolGlyph($r('sys.symbol.link'))
                  .fontSize(32)
                  .fontColor([$r('sys.color.icon_secondary')])
                Text(L('暂无其他文档引用本文', this.appLang))
                  .fontSize(13)
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .width('100%')
              .padding({ top: 36 })
            } else {
              List({ space: 6 }) {
                ForEach(this.backlinkDocs, (bd: DocItem) => {
                  ListItem() {
                    Row({ space: 10 }) {
                      SymbolGlyph($r('sys.symbol.link'))
                        .fontSize(18)
                        .fontColor([this.appAccentText])
                      Column({ space: 2 }) {
                        Text(bd.title)
                          .fontSize(14)
                          .fontWeight(FontWeight.Medium)
                          .fontColor($r('sys.color.font_primary'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                        Text(bd.relativePath)
                          .fontSize(12)
                          .fontColor($r('sys.color.font_tertiary'))
                          .maxLines(1)
                          .textOverflow({ overflow: TextOverflow.Ellipsis })
                      }
                      .layoutWeight(1)
                      .alignItems(HorizontalAlign.Start)
                      SymbolGlyph($r('sys.symbol.chevron_right'))
                        .fontSize(15)
                        .fontColor([$r('sys.color.icon_secondary')])
                    }
                    .width('100%')
                    .padding(12)
                    .backgroundColor($r('sys.color.comp_background_list_card'))
                    .borderRadius(14)
                    .onClick(() => {
                      this.showTocSheet = false;
                      this.handleOpenWikiLink(bd.title, '');
                    })
                  }
                }, (bd: DocItem) => bd.id)
              }
              .layoutWeight(1)
              .width('100%')
              .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
            }
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 16 })
        } else if (this.tocItems.length === 0) {
          Column({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.list_bullet'))
              .fontSize(36)
              .fontColor([$r('sys.color.icon_secondary')])
            Text(L('当前文档无标题层级', this.appLang))
              .fontSize(14)
              .fontColor($r('sys.color.font_tertiary'))
          }
          .width('100%')
          .padding({ top: 48 })
        } else {
          List({ space: 4 }) {
            ForEach(this.tocItems, (item: TocItem, index: number) => {
              ListItem() {
                Row({ space: 8 }) {
                  if (item.id === this.activeTocId) {
                    Row()
                      .width(3)
                      .height(16)
                      .borderRadius(2)
                      .backgroundColor(this.appAccent)
                  }
                  Text(item.text)
                    .fontSize(item.level <= 2 ? 15 : 14)
                    .fontWeight(item.id === this.activeTocId || item.level === 1 ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(item.id === this.activeTocId
                      ? this.appAccentText
                      : (item.level <= 2 ? $r('sys.color.font_primary') : $r('sys.color.font_secondary')))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                }
                .width('100%')
                .backgroundColor(item.id === this.activeTocId ? $r('sys.color.comp_background_tertiary') : Color.Transparent)
                .padding({ left: 14 + Math.max(0, item.level - 1) * 14, right: 14, top: 11, bottom: 11 })
                .borderRadius(12)
                .gesture(
                  GestureGroup(GestureMode.Exclusive,
                    LongPressGesture({ repeat: false, duration: 400 })
                      .onAction(() => {
                        this.openTocItemActionMenu(item, index);
                      }),
                    TapGesture({ count: 1 })
                      .onAction(() => {
                        this.activeTocId = item.id;
                        this.showTocSheet = false;
                        this.webController.runJavaScript(`window.crScrollToHeading(${JSON.stringify(item.id)})`).catch(() => {
                          // ignore scroll script error
                        });
                      })
                  )
                )
              }
            }, (item: TocItem) => `${this.doc ? this.doc.id : ''}_${item.id}_${item.text}`)
          }
          .layoutWeight(1)
          .padding({ left: 8, right: 8, bottom: 20 })
          .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
        }
      }
      .width('100%')
      .height('100%')
      .constraintSize({ maxWidth: 640 })
    }
    .width('100%')
    .height('100%')
    .alignItems(HorizontalAlign.Center)
    .padding({ left: Math.max(0, this.leftAvoidVp), right: Math.max(0, this.rightAvoidVp) })
    .backgroundColor($r('sys.color.background_secondary'))
  }

  @Builder
  private styleSheetBuilder() {
    Scroll() {
      Column() {
        Column({ space: 14 }) {
          Text(L('阅读排版与护眼主题', this.appLang))
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('sys.color.font_primary'))
            .width('100%')

          Column({ space: 12 }) {
            Text(L('阅读配色', this.appLang))
              .fontSize(13)
              .fontColor($r('sys.color.font_secondary'))
            Row({ space: 6 }) {
              this.readerThemeChip('跟随系统', 'auto')
              this.readerThemeChip('暖纸感', 'paper')
              this.readerThemeChip('护眼绿', 'green')
              this.readerThemeChip('OLED纯黑', 'oled')
            }
            .width('100%')

            Divider().color($r('sys.color.comp_divider'))

            Row({ space: 8 }) {
              Column({ space: 2 }) {
                Text(L('正文字体', this.appLang))
                  .fontSize(13)
                  .fontColor($r('sys.color.font_secondary'))
                Text(this.settings.customFontName && this.settings.customFontName.length > 0 ? this.settings.customFontName : L('系统默认字体', this.appLang))
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Button(L('导入字体', this.appLang))
                .height(30)
                .fontSize(12)
                .backgroundColor($r('sys.color.comp_background_tertiary'))
                .fontColor(this.appAccentText)
                .onClick(async () => {
                  try {
                    const ctx: common.UIAbilityContext = this.getUIContext().getHostContext() as common.UIAbilityContext;
                    const info: ImportedFontInfo | null = await ImportService.importCustomFont(ctx);
                    if (info) {
                      const next: ReaderSettings = cloneSettings(this.settings);
                      next.customFontFile = info.fileName;
                      next.customFontName = info.displayName;
                      this.settings = next;
                      this.pushStyleOnly();
                      showToastMsg(this.getUIContext(), Lf('已应用字体：{0}', [info.displayName], this.appLang));
                    }
                  } catch (err) {
                    const msg: string = err instanceof Error ? err.message : L('导入字体失败', this.appLang);
                    showToastMsg(this.getUIContext(), msg);
                  }
                })

              if (this.settings.customFontFile && this.settings.customFontFile.length > 0) {
                Button(L('恢复', this.appLang))
                  .height(30)
                  .fontSize(12)
                  .backgroundColor($r('sys.color.comp_background_tertiary'))
                  .fontColor($r('sys.color.font_secondary'))
                  .onClick(() => {
                    const next: ReaderSettings = cloneSettings(this.settings);
                    next.customFontFile = '';
                    next.customFontName = '';
                    this.settings = next;
                    this.pushStyleOnly();
                  })
              }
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
                  this.pushStyleOnly();
                })
            }
            .width('100%')

            Divider().color($r('sys.color.comp_divider'))

            Row() {
              Text(L('代码块显示行号', this.appLang))
                .fontSize(14)
                .fontColor($r('sys.color.font_primary'))
                .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.settings.codeLineNumbers ?? true })
                .selectedColor(this.appAccent)
                .onChange((val: boolean) => {
                  const next: ReaderSettings = cloneSettings(this.settings);
                  next.codeLineNumbers = val;
                  this.settings = next;
                  this.pushStyleOnly();
                  this.renderCurrentDoc();
                })
            }
            .width('100%')

            Row() {
              Text(L('长代码自动折叠 (>25行)', this.appLang))
                .fontSize(14)
                .fontColor($r('sys.color.font_primary'))
                .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.settings.codeAutoCollapse ?? true })
                .selectedColor(this.appAccent)
                .onChange((val: boolean) => {
                  const next: ReaderSettings = cloneSettings(this.settings);
                  next.codeAutoCollapse = val;
                  this.settings = next;
                  this.pushStyleOnly();
                  this.renderCurrentDoc();
                })
            }
            .width('100%')

            Row() {
              Text(L('中英文混排自动加空格', this.appLang))
                .fontSize(14)
                .fontColor($r('sys.color.font_primary'))
                .layoutWeight(1)
              Toggle({ type: ToggleType.Switch, isOn: this.settings.panguSpacing ?? false })
                .selectedColor(this.appAccent)
                .onChange((val: boolean) => {
                  const next: ReaderSettings = cloneSettings(this.settings);
                  next.panguSpacing = val;
                  this.settings = next;
                  this.pushStyleOnly();
                  this.renderCurrentDoc();
                })
            }
            .width('100%')
          }
          .padding(14)
          .backgroundColor($r('sys.color.comp_background_list_card'))
          .borderRadius(18)
          .alignItems(HorizontalAlign.Start)

          Column({ space: 12 }) {
            Row() {
              Text(Lf('字号大小: {0} px', [String(this.settings.fontSize)], this.appLang))
                .fontSize(14)
                .fontColor($r('sys.color.font_primary'))
              Blank()
            }.width('100%')
            Slider({ value: this.settings.fontSize, min: 13, max: 24, step: 1 })
              .selectedColor(this.appAccent)
              .onChange((val: number) => {
                this.settings.fontSize = Math.round(val);
                this.pushStyleOnly();
              })

            Row() {
              Text(Lf('行距倍数: {0}', [this.settings.lineHeight.toFixed(1)], this.appLang))
                .fontSize(14)
                .fontColor($r('sys.color.font_primary'))
              Blank()
            }.width('100%')
            Slider({ value: this.settings.lineHeight * 10, min: 14, max: 21, step: 1 })
              .selectedColor(this.appAccent)
              .onChange((val: number) => {
                this.settings.lineHeight = Math.round(val) / 10;
                this.pushStyleOnly();
              })

            Row() {
              Text(Lf('左右边距: {0} px', [String(this.settings.marginX)], this.appLang))
                .fontSize(14)
                .fontColor($r('sys.color.font_primary'))
              Blank()
            }.width('100%')
            Slider({ value: this.settings.marginX, min: 10, max: 32, step: 2 })
              .selectedColor(this.appAccent)
              .onChange((val: number) => {
                this.settings.marginX = Math.round(val);
                this.pushStyleOnly();
              })
          }
          .padding(14)
          .backgroundColor($r('sys.color.comp_background_list_card'))
          .borderRadius(18)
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
          if (this.showSearchBar && !this.isEditing) {
            Row({ space: 8 }) {
              TextInput({ placeholder: L('文内搜索关键词...', this.appLang), text: this.searchKeyword })
                .layoutWeight(1)
                .height(36)
                .onChange((val: string) => {
                  this.searchKeyword = val;
                  this.webController.runJavaScript(`window.crSearch(${JSON.stringify(val)})`).catch(() => {
                    // ignore search error
                  });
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
                this.webController.runJavaScript('window.crSearchNav(-1)').catch(() => {
                  // ignore nav error
                });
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
                this.webController.runJavaScript('window.crSearchNav(1)').catch(() => {
                  // ignore nav error
                });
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
                this.webController.runJavaScript(`window.crSearch('')`).catch(() => {
                  // ignore search clear error
                });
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

          Row() {
            if (this.isEditing) {
              Column({ space: this.isLandscape ? 6 : 10 }) {
                Row({ space: 10 }) {
                  Text(this.isLandscape && this.currentDocFormat() === 'md'
                    ? L('分屏编辑 · 右侧实时预览', this.appLang)
                    : Lf('轻量编辑模式 ({0})', [getFormatBadgeLabel(this.currentDocFormat(), this.doc?.fileName)], this.appLang))
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_secondary'))
                    .layoutWeight(1)
                  Button(L('取消', this.appLang))
                    .height(30)
                    .fontSize(13)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .fontColor($r('sys.color.font_primary'))
                    .onClick(async () => {
                      if (this.editDraft !== this.editInitText) {
                        const discard: boolean = await confirmActionDialog(
                          this.getUIContext(),
                          L('放弃未保存的修改？', this.appLang),
                          L('离开编辑将丢失当前未保存的内容。', this.appLang),
                          L('放弃修改', this.appLang),
                          L('继续编辑', this.appLang)
                        );
                        if (!discard) {
                          return;
                        }
                      }
                      if (this.previewTimer !== -1) {
                        clearTimeout(this.previewTimer);
                        this.previewTimer = -1;
                      }
                      this.isEditing = false;
                      this.renderCurrentDoc();
                    })
                  Button(L('保存并预览', this.appLang))
                    .height(30)
                    .fontSize(13)
                    .backgroundColor(this.appAccent)
                    .fontColor($r('sys.color.font_on_primary'))
                    .onClick(async () => {
                      if (this.previewTimer !== -1) {
                        clearTimeout(this.previewTimer);
                        this.previewTimer = -1;
                      }
                      if (this.doc && StorageService.getInstance().saveLocalDocText(this.doc.id, this.editDraft)) {
                        const refreshed: DocItem | undefined = StorageService.getInstance().getDocById(this.doc.id);
                        this.doc = refreshed;
                        this.editInitText = this.editDraft;
                        this.isEditing = false;
                        this.renderCurrentDoc();
                        if (refreshed && refreshed.sourceType === 'webdav') {
                          const pushRes = await WebDavSyncService.pushSingleDoc(refreshed);
                          showToastMsg(this.getUIContext(), pushRes.success ? pushRes.message : Lf('本地已保存（{0}）', [pushRes.message], this.appLang));
                        } else {
                          showToastMsg(this.getUIContext(), L('文档已保存', this.appLang));
                        }
                      }
                    })
                }
                .width('100%')

                if (this.currentDocFormat() === 'md') {
                  Scroll() {
                    Row({ space: 6 }) {
                      Button(L('插图', this.appLang))
                        .height(28)
                        .fontSize(12)
                        .padding({ left: 10, right: 10 })
                        .backgroundColor(this.appAccent)
                        .fontColor($r('sys.color.font_on_primary'))
                        .borderRadius(10)
                        .focusable(false)
                        .onClick(() => {
                          this.handleInsertPhoto();
                        })

                      ForEach(MD_QUICK_ACTIONS, (act: MdQuickAction) => {
                        Button(L(act.label, this.appLang))
                          .height(28)
                          .fontSize(12)
                          .padding({ left: 10, right: 10 })
                          .backgroundColor($r('sys.color.comp_background_list_card'))
                          .fontColor(this.appAccentText)
                          .borderRadius(10)
                          .focusable(false)
                          .onClick(() => {
                            this.applyMdQuickEdit(act.prefix, act.suffix, act.blockLine);
                          })
                      }, (act: MdQuickAction) => `${act.label}_${this.appLang}`)

                      Button(L('日期', this.appLang))
                        .height(28)
                        .fontSize(12)
                        .padding({ left: 10, right: 10 })
                        .backgroundColor($r('sys.color.comp_background_list_card'))
                        .fontColor(this.appAccentText)
                        .borderRadius(10)
                        .focusable(false)
                        .onClick(() => {
                          this.insertTodayDate();
                        })
                    }
                  }
                  .scrollable(ScrollDirection.Horizontal)
                  .scrollBar(BarState.Off)
                  .edgeEffect(EdgeEffect.Spring, { alwaysEnabled: true })
                  .width('100%')
                }

                // Initialize TextArea once per edit session so quick inserts never reset scroll or caret.
                TextArea({ text: this.editInitText, controller: this.editAreaController })
                  .layoutWeight(1)
                  .width('100%')
                  .fontSize(14)
                  .fontColor($r('sys.color.font_primary'))
                  .backgroundColor($r('sys.color.comp_background_list_card'))
                  .borderRadius(16)
                  .onTextSelectionChange((start: number, end: number) => {
                    this.editSelStart = start;
                    this.editSelEnd = end;
                  })
                  .onChange((val: string) => {
                    this.editDraft = val;
                    this.scheduleLivePreview();
                  })
              }
              .width(this.isLandscape && this.currentDocFormat() === 'md' ? '50%' : '100%')
              .height('100%')
              .backgroundColor($r('sys.color.background_secondary'))
              .allowDrop([uniformTypeDescriptor.UniformDataType.PLAIN_TEXT])
              .onDrop((event?: DragEvent) => {
                if (!event) {
                  return;
                }
                extractDropRecordsWithRetry(event, (records: Array<unifiedDataChannel.UnifiedRecord>): boolean => {
                  let inserted: boolean = false;
                  for (let i = 0; i < records.length; i++) {
                    if (records[i].getType() === uniformTypeDescriptor.UniformDataType.PLAIN_TEXT) {
                      const dropped: string = (records[i] as unifiedDataChannel.PlainText).textContent ?? '';
                      if (dropped.length > 0) {
                        this.applyMdQuickEdit(dropped, '', false);
                        inserted = true;
                      }
                    }
                  }
                  return inserted;
                });
              })
              .padding({
                left: Math.max(12, this.leftAvoidVp + 8),
                right: this.isLandscape && this.currentDocFormat() === 'md' ? 8 : Math.max(12, this.rightAvoidVp + 8),
                top: 6,
                bottom: Math.max(10, this.bottomAvoidVp + 8)
              })
            }

            Web({ src: $rawfile('reader/index.html'), controller: this.webController })
              .layoutWeight(this.isEditing && !(this.isLandscape && this.currentDocFormat() === 'md') ? 0 : 1)
              .width(this.isEditing && !(this.isLandscape && this.currentDocFormat() === 'md') ? 0 : undefined)
              .height('100%')
              .visibility(this.isEditing && !(this.isLandscape && this.currentDocFormat() === 'md') ? Visibility.None : Visibility.Visible)
              .javaScriptAccess(true)
              .domStorageAccess(true)
              .fileAccess(false)
              .darkMode(WebDarkMode.Auto)
              .overScrollMode(OverScrollMode.ALWAYS)
              .backgroundColor(this.resolveThemeBgHex())
              .javaScriptProxy({
                object: this.bridge,
                name: 'cloudReadBridge',
                methodList: [
                  'onTocReady',
                  'onDocStats',
                  'onScrollProgress',
                  'copyCode',
                  'openImage',
                  'openExternalUrl',
                  'openRelativeDoc',
                  'onSearchResult',
                  'onSvgPngReady',
                  'onSvgPngError',
                  'openWikiLink',
                  'onSelectionAnnotate',
                  'onAnnotationTap',
                  'onToggleImmersive'
                ],
                controller: this.webController
              })
              .onInterceptRequest((event) => {
                if (!event || !event.request) {
                  return null;
                }
                return this.handleInterceptAsset(event.request.getRequestUrl());
              })
              .onPageEnd(() => {
                this.webReady = true;
                this.renderCurrentDoc();
              })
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

        if (!this.isEditing && this.previewImageSrc.length === 0 && this.currentDocFormat() !== 'svg' && this.scrollProgressPct >= 10) {
          Row({ space: 5 }) {
            Text(`${this.scrollProgressPct}%`)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_primary'))
            SymbolGlyph($r('sys.symbol.arrow_up'))
              .fontSize(14)
              .fontColor([this.appAccentText])
          }
          .padding({ left: 12, right: 12, top: 8, bottom: 8 })
          .borderRadius(20)
          .backgroundColor($r('sys.color.comp_background_list_card'))
          .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
          .shadow({ radius: 12, color: '#24000000', offsetX: 0, offsetY: 4 })
          .margin({
            right: Math.max(16, this.rightAvoidVp + 12),
            bottom: this.showTtsBar ? Math.max(84, this.bottomAvoidVp + 76) : Math.max(18, this.bottomAvoidVp + 12)
          })
          .gesture(
            GestureGroup(GestureMode.Exclusive,
              LongPressGesture({ repeat: false, duration: 400 })
                .onAction(() => {
                  this.openProgressQuickMenu();
                }),
              TapGesture({ count: 1 })
                .onAction(() => {
                  this.webController.runJavaScript('window.crScrollToTop()').catch(() => {
                    // ignore scroll top error
                  });
                })
            )
          )
        }

        if (this.showTtsBar && !this.isEditing && this.previewImageSrc.length === 0) {
          Row() {
            Row({ space: 8 }) {
              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.chevron_left'))
                  .fontSize(16)
                  .fontColor([$r('sys.color.icon_primary')])
              }
              .width(34)
              .height(34)
              .responseRegion({ x: -7, y: -7, width: 48, height: 48 })
              .accessibilityText(L('上一段', this.appLang))
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .onClick(() => {
                this.ttsService.jumpDelta(-1);
              })

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph(this.ttsStatus.isPlaying ? $r('sys.symbol.pause_fill') : $r('sys.symbol.play_fill'))
                  .fontSize(17)
                  .fontColor([$r('sys.color.icon_on_primary')])
              }
              .width(38)
              .height(38)
              .responseRegion({ x: -5, y: -5, width: 48, height: 48 })
              .accessibilityText(L(this.ttsStatus.isPlaying ? '暂停朗读' : '继续朗读', this.appLang))
              .backgroundColor(this.appAccent)
              .onClick(() => {
                if (this.ttsStatus.isPlaying) {
                  this.ttsService.pause();
                } else {
                  this.ttsService.resume();
                }
              })

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.chevron_right'))
                  .fontSize(16)
                  .fontColor([$r('sys.color.icon_primary')])
              }
              .width(34)
              .height(34)
              .responseRegion({ x: -7, y: -7, width: 48, height: 48 })
              .accessibilityText(L('下一段', this.appLang))
              .backgroundColor($r('sys.color.comp_background_tertiary'))
              .onClick(() => {
                this.ttsService.jumpDelta(1);
              })

              Blank()

              Button(`${this.ttsStatus.speed}x`)
                .height(30)
                .fontSize(12)
                .padding({ left: 10, right: 10 })
                .backgroundColor($r('sys.color.comp_background_tertiary'))
                .fontColor(this.appAccentText)
                .borderRadius(15)
                .onClick(() => {
                  this.ttsService.cycleSpeed();
                })

              Text(`${Math.min(this.ttsStatus.currentIndex + 1, Math.max(1, this.ttsStatus.totalChunks))}/${Math.max(1, this.ttsStatus.totalChunks)}`)
                .fontSize(12)
                .fontColor($r('sys.color.font_secondary'))

              Button({ type: ButtonType.Circle }) {
                SymbolGlyph($r('sys.symbol.xmark'))
                  .fontSize(14)
                  .fontColor([$r('sys.color.icon_secondary')])
              }
              .width(30)
              .height(30)
              .responseRegion({ x: -7, y: -7, width: 44, height: 44 })
              .accessibilityText(L('停止朗读', this.appLang))
              .backgroundColor(Color.Transparent)
              .onClick(() => {
                this.ttsService.stopAndRelease();
                this.showTtsBar = false;
              })
            }
            .width('100%')
            .constraintSize({ maxWidth: 460 })
            .padding({ left: 12, right: 10, top: 8, bottom: 8 })
            .borderRadius(26)
            .backgroundColor($r('sys.color.comp_background_list_card'))
            .backgroundBlurStyle(BlurStyle.COMPONENT_THICK)
            .shadow({ radius: 14, color: '#26000000', offsetX: 0, offsetY: 4 })
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
          .padding({
            left: Math.max(16, this.leftAvoidVp + 12),
            right: Math.max(16, this.rightAvoidVp + 12),
            bottom: Math.max(18, this.bottomAvoidVp + 10)
          })
          .hitTestBehavior(HitTestMode.Transparent)
        }

        if (this.previewImageSrc.length > 0) {
          Stack({ alignContent: Alignment.TopEnd }) {
            Column() {
              Image(this.previewImageSrc)
                .objectFit(ImageFit.Contain)
                .width('100%')
                .height('100%')
                .scale({ x: this.imgScale, y: this.imgScale })
                .translate({ x: this.imgOffsetX, y: this.imgOffsetY })
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
            .gesture(
              GestureGroup(GestureMode.Parallel,
                PinchGesture()
                  .onActionUpdate((ev: GestureEvent) => {
                    this.imgScale = Math.max(1, Math.min(4, ev.scale));
                  }),
                PanGesture()
                  .onActionUpdate((ev: GestureEvent) => {
                    if (this.imgScale > 1) {
                      this.imgOffsetX = ev.offsetX;
                      this.imgOffsetY = ev.offsetY;
                    }
                  }),
                TapGesture({ count: 2 })
                  .onAction(() => {
                    if (this.imgScale > 1.1) {
                      this.imgScale = 1;
                      this.imgOffsetX = 0;
                      this.imgOffsetY = 0;
                    } else {
                      this.imgScale = 2;
                    }
                  })
              )
            )

            Button({ type: ButtonType.Circle }) {
              SymbolGlyph($r('sys.symbol.xmark'))
                .fontSize(20)
                .fontColor([Color.White])
            }
            .width(40)
            .height(40)
            .responseRegion({ x: -4, y: -4, width: 48, height: 48 })
            .accessibilityText(L('关闭预览', this.appLang))
            .backgroundColor('#66000000')
            .margin({ top: this.topAvoidVp + 16, right: 16 })
            .onClick(() => {
              this.previewImageSrc = '';
            })
          }
          .width('100%')
          .height('100%')
          .backgroundColor('#E6000000')
        }

        if (this.showNoteOverlay) {
          Column() {
            Column({ space: 12 }) {
              Row() {
                Text(L(this.editingAnnId.length > 0 ? '编辑高亮与批注' : '添加划线批注', this.appLang))
                  .fontSize(16)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('sys.color.font_primary'))
                  .layoutWeight(1)
                Button({ type: ButtonType.Circle }) {
                  SymbolGlyph($r('sys.symbol.xmark'))
                    .fontSize(16)
                    .fontColor([$r('sys.color.icon_secondary')])
                }
                .width(30)
                .height(30)
                .responseRegion({ x: -7, y: -7, width: 44, height: 44 })
                .accessibilityText(L('关闭', this.appLang))
                .backgroundColor(Color.Transparent)
                .onClick(() => {
                  this.showNoteOverlay = false;
                })
              }
              .width('100%')

              Text(this.noteDraftQuote)
                .fontSize(12)
                .fontColor($r('sys.color.font_secondary'))
                .maxLines(3)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .width('100%')
                .padding(10)
                .backgroundColor($r('sys.color.comp_background_tertiary'))
                .borderRadius(10)

              Row({ space: 12 }) {
                Text(L('颜色', this.appLang))
                  .fontSize(13)
                  .fontColor($r('sys.color.font_secondary'))
                this.noteColorDot('yellow')
                this.noteColorDot('green')
                this.noteColorDot('blue')
                this.noteColorDot('pink')
              }
              .width('100%')

              TextArea({ placeholder: L('写下你的思考或批注（可留空仅高亮）...', this.appLang), text: this.noteDraftText })
                .height(92)
                .fontSize(14)
                .backgroundColor($r('sys.color.comp_background_tertiary'))
                .borderRadius(12)
                .onChange((val: string) => {
                  this.noteDraftText = val;
                })

              Row({ space: 10 }) {
                if (this.editingAnnId.length > 0) {
                  Button(L('删除高亮', this.appLang))
                    .height(38)
                    .fontSize(13)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .fontColor($r('sys.color.alert'))
                    .onClick(() => {
                      StorageService.getInstance().deleteAnnotation(this.editingAnnId);
                      this.showNoteOverlay = false;
                      this.refreshMetaLists();
                      this.pushAnnotationsToWeb();
                    })
                }
                Button(L('保存', this.appLang))
                  .layoutWeight(1)
                  .height(38)
                  .fontSize(13)
                  .backgroundColor(this.appAccent)
                  .fontColor($r('sys.color.font_on_primary'))
                  .onClick(() => {
                    if (!this.doc) {
                      return;
                    }
                    if (this.editingAnnId.length > 0) {
                      StorageService.getInstance().updateAnnotationNote(this.editingAnnId, this.noteDraftText.trim(), this.noteDraftColor);
                    } else {
                      StorageService.getInstance().addAnnotation({
                        id: nextUniqueId('ann'),
                        docId: this.doc.id,
                        quote: this.noteDraftQuote,
                        prefix: this.noteDraftPrefix,
                        suffix: this.noteDraftSuffix,
                        note: this.noteDraftText.trim(),
                        color: this.noteDraftColor,
                        createdAt: Date.now()
                      });
                    }
                    this.showNoteOverlay = false;
                    this.refreshMetaLists();
                    this.pushAnnotationsToWeb();
                    showToastMsg(this.getUIContext(), L('批注已保存', this.appLang));
                  })
              }
              .width('100%')
            }
            .width('88%')
            .constraintSize({ maxWidth: 420 })
            .padding(16)
            .backgroundColor($r('sys.color.comp_background_list_card'))
            .borderRadius(20)
            .shadow({ radius: 24, color: '#44000000', offsetX: 0, offsetY: 8 })
          }
          .width('100%')
          .height('100%')
          .justifyContent(FlexAlign.Center)
          .backgroundColor('#66000000')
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
    .hideTitleBar(this.immersiveMode && !this.isEditing, true)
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
          mainTitle: this.doc ? this.doc.title : L('阅读', this.appLang)
        },
        menu: {
          value: this.buildMenuItems()
        }
      }
    })
    .onBackPressed(() => {
      if (this.previewImageSrc.length > 0) {
        this.previewImageSrc = '';
        return true;
      }
      if (this.showNoteOverlay) {
        this.showNoteOverlay = false;
        return true;
      }
      if (this.showSearchBar) {
        this.showSearchBar = false;
        this.searchKeyword = '';
        this.webController.runJavaScript(`window.crSearch('')`).catch(() => {
          // ignore search clear error
        });
        return true;
      }
      return false;
    })
    .onReady((ctx: NavDestinationContext) => {
      this.settings = StorageService.getInstance().getSettings();
      setKeepScreenOn(this.settings.keepScreenOn);
      const param: ReaderNavParam | undefined = ctx.pathInfo.param as ReaderNavParam | undefined;
      if (param && param.docId) {
        if (param.initialSearchKeyword && param.initialSearchKeyword.trim().length > 0) {
          this.pendingSearchKeyword = param.initialSearchKeyword.trim();
          this.searchKeyword = this.pendingSearchKeyword;
          this.showSearchBar = true;
        }
        if (param.initialAnchor && param.initialAnchor.trim().length > 0) {
          this.pendingAnchor = param.initialAnchor.trim();
        }
        this.doc = StorageService.getInstance().getDocById(param.docId);
        if (this.doc) {
          const pendingRatio: number = AppStorage.get<number>('pendingOpenRatio') ?? -1;
          if (pendingRatio >= 0 && pendingRatio <= 1) {
            this.lastProgressRatio = pendingRatio;
            AppStorage.setOrCreate('pendingOpenRatio', -1);
          } else {
            this.lastProgressRatio = this.doc.scrollProgress;
          }
          this.scrollProgressPct = Math.round(this.lastProgressRatio * 100);
          this.syncActiveDocState();
          this.refreshMetaLists();
          if (param.openInEditMode && this.doc.sourceType !== 'github') {
            this.enterEditMode();
          }
        }
        this.renderCurrentDoc();
      }
    })
  }
}
