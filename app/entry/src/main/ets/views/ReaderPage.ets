import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { webview } from '@kit.ArkWeb';
import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { HdsNavDestination, HdsNavDestinationTitleMode, HdsNavigationMenuItemOptions, ScrollEffectType } from '@kit.UIDesignKit';
import { DocFileFormat, DocItem, DocStats, OrientationModeSetting, ReaderNavParam, ReaderSettings, TocItem } from '../models/Models';
import { ExportService } from '../services/ExportService';
import {
  getFileExtension,
  getFormatBadgeLabel,
  isEditableFormat,
  isTtsSupportedFormat,
  resolveDocFormat
} from '../services/FileFormatUtil';
import { StorageService } from '../services/StorageService';
import { TtsService, TtsStatus } from '../services/TtsService';
import { WebDavSyncService } from '../services/WebDavSyncService';
import { applyPreferredOrientation, setKeepScreenOn, showToastMsg } from './ThemeHelper';

interface MdQuickAction {
  label: string;
  snippet: string;
  blockLine: boolean;
}

const MD_QUICK_ACTIONS: Array<MdQuickAction> = [
  { label: 'H1', snippet: '# ', blockLine: true },
  { label: 'H2', snippet: '## ', blockLine: true },
  { label: '加粗', snippet: '**文本**', blockLine: false },
  { label: '斜体', snippet: '*文本*', blockLine: false },
  { label: '代码', snippet: '`code`', blockLine: false },
  { label: '代码块', snippet: '```\n\n```\n', blockLine: true },
  { label: '待办', snippet: '- [ ] ', blockLine: true },
  { label: '引用', snippet: '> ', blockLine: true },
  { label: '表格', snippet: '| 列1 | 列2 |\n| :--- | :--- |\n| 内容 | 内容 |\n', blockLine: true },
  { label: '分割线', snippet: '---\n', blockLine: true }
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
}

interface StylePayload {
  theme: string;
  fontSize: number;
  lineHeight: number;
  marginX: number;
  leftPad?: number;
  rightPad?: number;
  bottomPad?: number;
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
    onSvgErr: (msg: string) => void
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
  private ttsService: TtsService = new TtsService();

  @StorageProp('isDarkMode') @Watch('onSystemThemeChanged') isDarkMode: boolean = false;
  @StorageProp('topAvoidVp') topAvoidVp: number = 36;
  @StorageProp('bottomAvoidVp') bottomAvoidVp: number = 28;
  @StorageProp('leftAvoidVp') @Watch('onLayoutMetricsChanged') leftAvoidVp: number = 0;
  @StorageProp('rightAvoidVp') @Watch('onLayoutMetricsChanged') rightAvoidVp: number = 0;
  @StorageProp('isLandscape') @Watch('onLayoutMetricsChanged') isLandscape: boolean = false;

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
  @State editText: string = '';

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
      const now: number = Date.now();
      if (this.doc && now - this.lastProgressSavedAt > 900) {
        this.lastProgressSavedAt = now;
        StorageService.getInstance().updateReadProgress(this.doc.id, clamped);
      }
    },
    (code: string) => {
      try {
        const pb: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
        const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, code);
        pb.setData(data);
        showToastMsg(this.getUIContext(), '代码已复制到剪贴板');
      } catch {
        showToastMsg(this.getUIContext(), '复制失败');
      }
    },
    (src: string, alt: string) => {
      this.imgScale = 1;
      this.imgOffsetX = 0;
      this.imgOffsetY = 0;
      let resolvedSrc: string = src;
      const pkgPrefix: string = 'https://cloudread.local/pkg/';
      if (src.startsWith(pkgPrefix) && this.doc) {
        try {
          const rel: string = decodeURIComponent(src.slice(pkgPrefix.length).split('?')[0].split('#')[0]);
          if (rel.length > 0 && !rel.includes('..')) {
            resolvedSrc = fileUri.getUriFromPath(`${this.doc.baseDir}/${rel}`);
          }
        } catch {
          resolvedSrc = src;
        }
      }
      this.previewImageSrc = resolvedSrc;
      this.previewImageAlt = alt;
    },
    (url: string) => {
      try {
        const pb: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
        const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, url);
        pb.setData(data);
        showToastMsg(this.getUIContext(), `已复制外链: ${url}`);
      } catch {
        showToastMsg(this.getUIContext(), url);
      }
    },
    (relPath: string) => {
      if (!this.doc) {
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
        this.renderCurrentDoc();
        showToastMsg(this.getUIContext(), `已跳转: ${nextDoc.title}`);
      } else {
        showToastMsg(this.getUIContext(), `未找到仓库文档: ${relPath}`);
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
      showToastMsg(this.getUIContext(), `PNG 生成失败: ${msg}`);
    }
  );

  aboutToAppear(): void {
    this.ttsService.setStatusListener((status: TtsStatus) => {
      this.ttsStatus = status;
    });
    this.ttsService.setErrorListener((msg: string) => {
      showToastMsg(this.getUIContext(), msg);
    });
  }

  aboutToDisappear(): void {
    this.ttsService.stopAndRelease();
    setKeepScreenOn(false);
    this.persistProgressNow();
  }

  private persistProgressNow(): void {
    if (this.doc) {
      StorageService.getInstance().updateReadProgress(this.doc.id, this.lastProgressRatio);
    }
  }

  private resolveEffectiveTheme(): string {
    if (this.settings.readerTheme === 'paper') {
      return 'paper';
    }
    return this.isDarkMode ? 'dark' : 'light';
  }

  onSystemThemeChanged(): void {
    this.pushStyleOnly();
  }

  onLayoutMetricsChanged(): void {
    this.pushStyleOnly(false);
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
          showToastMsg(uiCtx, 'PNG 图片已保存');
        }
      }
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : '操作失败';
      showToastMsg(uiCtx, `PNG 导出或分享失败: ${msg}`);
    } finally {
      this.exporting = false;
    }
  }

  private renderCurrentDoc(): void {
    if (!this.webReady || !this.doc) {
      return;
    }
    const kwToApply: string = this.pendingSearchKeyword;
    this.pendingSearchKeyword = '';
    const markdown: string = StorageService.getInstance().readDocText(this.doc);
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
      initialSearchKeyword: kwToApply.length > 0 ? kwToApply : undefined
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
      bottomPad: Math.max(48, Math.round(this.bottomAvoidVp + 36))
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
      showToastMsg(this.getUIContext(), '请先退出编辑再开启朗读');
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
    const ok: boolean = await this.ttsService.startParagraphs(paragraphs);
    if (ok) {
      this.showTtsBar = true;
    } else {
      showToastMsg(this.getUIContext(), this.ttsService.getLastError() || '当前设备离线语音引擎暂不可用');
    }
  }

  private insertMdSnippet(snippet: string, blockLine: boolean): void {
    if (blockLine && this.editText.length > 0 && !this.editText.endsWith('\n')) {
      this.editText = `${this.editText}\n${snippet}`;
    } else {
      this.editText = `${this.editText}${snippet}`;
    }
  }

  private insertTodayDate(): void {
    const now: Date = new Date();
    const y: number = now.getFullYear();
    const m: string = String(now.getMonth() + 1).padStart(2, '0');
    const d: string = String(now.getDate()).padStart(2, '0');
    this.insertMdSnippet(`${y}-${m}-${d}`, false);
  }

  private async triggerExportOrShare(): Promise<void> {
    if (!this.doc) {
      return;
    }
    if (this.isEditing) {
      showToastMsg(this.getUIContext(), '请先退出编辑再导出或分享');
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
          title: '分享或导出 SVG 矢量图',
          buttons: [
            { text: '导出为高清 PNG 图片', color: '#0A59F7' },
            { text: '导出为 PDF 文档', color: '#0A59F7' },
            { text: '系统分享 PNG 图片', color: '#0A59F7' },
            { text: '系统分享原 SVG 文件', color: '#0A59F7' }
          ]
        });
        chosenIndex = res.index;
      } else {
        const res = await uiCtx.getPromptAction().showActionMenu({
          title: '分享或导出文档',
          buttons: [
            { text: '导出为 PDF 文档', color: '#0A59F7' },
            { text: '系统分享 PDF', color: '#0A59F7' },
            { text: `系统分享原文件 (${extLabel})`, color: '#0A59F7' }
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
          showToastMsg(uiCtx, '正在渲染高清 PNG...');
          this.webController.runJavaScript(`window.crRequestSvgPng(2, 'save')`).catch(() => {
            this.exporting = false;
            showToastMsg(uiCtx, 'PNG 生成失败');
          });
          return;
        }
        if (chosenIndex === 1) {
          showToastMsg(uiCtx, '正在生成 PDF...');
          const saved: boolean = await ExportService.exportPdfWithPicker(hostCtx, this.webController, this.doc.title);
          if (saved) {
            showToastMsg(uiCtx, 'PDF 导出成功');
          }
        } else if (chosenIndex === 2) {
          showToastMsg(uiCtx, '正在准备 PNG 分享...');
          this.webController.runJavaScript(`window.crRequestSvgPng(2, 'share')`).catch(() => {
            this.exporting = false;
            showToastMsg(uiCtx, 'PNG 生成失败');
          });
          return;
        } else if (chosenIndex === 3) {
          await ExportService.shareOriginalFile(hostCtx, this.doc);
        }
      } else {
        if (chosenIndex === 0) {
          showToastMsg(uiCtx, '正在生成 PDF...');
          const saved: boolean = await ExportService.exportPdfWithPicker(hostCtx, this.webController, this.doc.title);
          if (saved) {
            showToastMsg(uiCtx, 'PDF 导出成功');
          }
        } else if (chosenIndex === 1) {
          showToastMsg(uiCtx, '正在准备 PDF 分享...');
          await ExportService.sharePdfFile(hostCtx, this.webController, this.doc);
        } else if (chosenIndex === 2) {
          await ExportService.shareOriginalFile(hostCtx, this.doc);
        }
      }
    } catch (err) {
      const msg: string = err instanceof Error ? err.message : '操作失败';
      showToastMsg(uiCtx, `导出或分享失败: ${msg}`);
    } finally {
      this.exporting = false;
    }
  }

  private handleInterceptAsset(url: string): WebResourceResponse | null {
    const prefix: string = 'https://cloudread.local/pkg/';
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
          label: '目录',
          action: () => {
            this.openTocSheet();
          }
        }
      });
    }
    if (isTtsSupportedFormat(fmt)) {
      items.push({
        content: {
          icon: $r('sys.symbol.speaker_wave_2'),
          label: '朗读',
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
          label: '搜索',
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
          label: '排版',
          action: () => {
            this.openStyleSheet();
          }
        }
      },
      {
        content: {
          icon: $r('sys.symbol.share'),
          label: '分享导出',
          action: () => {
            this.triggerExportOrShare();
          }
        }
      },
      {
        content: {
          icon: this.doc?.isFavorite ? $r('sys.symbol.star_fill') : $r('sys.symbol.star'),
          label: '收藏',
          action: () => {
            if (this.doc) {
              const nextFav: boolean = StorageService.getInstance().toggleFavorite(this.doc.id);
              const refreshed: DocItem | undefined = StorageService.getInstance().getDocById(this.doc.id);
              if (refreshed) {
                this.doc = refreshed;
              }
              showToastMsg(this.getUIContext(), nextFav ? '已加入收藏' : '已取消收藏');
            }
          }
        }
      }
    );

    if (this.doc && this.doc.sourceType !== 'github' && isEditableFormat(fmt)) {
      items.push({
        content: {
          icon: $r('sys.symbol.square_and_pencil'),
          label: '编辑',
          action: () => {
            if (!this.doc) {
              return;
            }
            if (!this.isEditing) {
              this.ttsService.stopAndRelease();
              this.showTtsBar = false;
              this.editText = StorageService.getInstance().readDocText(this.doc);
              this.isEditing = true;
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
  private orientationChip(label: string, mode: OrientationModeSetting) {
    Text(label)
      .fontSize(12)
      .fontWeight(this.settings.orientationMode === mode ? FontWeight.Medium : FontWeight.Normal)
      .fontColor(this.settings.orientationMode === mode ? $r('sys.color.font_on_primary') : $r('sys.color.font_secondary'))
      .backgroundColor(this.settings.orientationMode === mode ? $r('sys.color.brand') : $r('sys.color.comp_background_tertiary'))
      .padding({ left: 10, right: 10, top: 7, bottom: 7 })
      .borderRadius(12)
      .layoutWeight(1)
      .textAlign(TextAlign.Center)
      .onClick(() => {
        this.settings = {
          themeMode: this.settings.themeMode,
          readerTheme: this.settings.readerTheme,
          fontSize: this.settings.fontSize,
          lineHeight: this.settings.lineHeight,
          marginX: this.settings.marginX,
          globalWifiOnly: this.settings.globalWifiOnly,
          defaultMirrorPrefix: this.settings.defaultMirrorPrefix,
          keepScreenOn: this.settings.keepScreenOn,
          orientationMode: mode
        };
        applyPreferredOrientation(mode);
        this.pushStyleOnly(true);
      })
  }

  @Builder
  private tocSheetBuilder() {
    Column() {
      Column() {
        Column({ space: 4 }) {
          Row() {
            Text('文档目录')
              .fontSize(18)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('sys.color.font_primary'))
              .layoutWeight(1)
            Text(`${this.tocItems.length} 节`)
              .fontSize(13)
              .fontColor($r('sys.color.font_tertiary'))
          }
          .width('100%')

          if (this.docStats.wordCount > 0) {
            Text(`约 ${this.docStats.wordCount} 字 · ${this.docStats.charCount} 字符 · 预计阅读 ${this.docStats.readMinutes} 分钟`)
              .fontSize(12)
              .fontColor($r('sys.color.font_secondary'))
              .width('100%')
          }
        }
        .width('100%')
        .padding({ left: 20, right: 20, top: 16, bottom: 12 })

        if (this.tocItems.length === 0) {
          Column({ space: 8 }) {
            SymbolGlyph($r('sys.symbol.list_bullet'))
              .fontSize(36)
              .fontColor([$r('sys.color.icon_secondary')])
            Text('当前文档无标题层级')
              .fontSize(14)
              .fontColor($r('sys.color.font_tertiary'))
          }
          .width('100%')
          .padding({ top: 48 })
        } else {
          List({ space: 4 }) {
            ForEach(this.tocItems, (item: TocItem) => {
              ListItem() {
                Row({ space: 8 }) {
                  if (item.id === this.activeTocId) {
                    Row()
                      .width(3)
                      .height(16)
                      .borderRadius(2)
                      .backgroundColor($r('sys.color.brand'))
                  }
                  Text(item.text)
                    .fontSize(item.level <= 2 ? 15 : 14)
                    .fontWeight(item.id === this.activeTocId || item.level === 1 ? FontWeight.Medium : FontWeight.Normal)
                    .fontColor(item.id === this.activeTocId
                      ? $r('sys.color.font_emphasize')
                      : (item.level <= 2 ? $r('sys.color.font_primary') : $r('sys.color.font_secondary')))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                }
                .width('100%')
                .backgroundColor(item.id === this.activeTocId ? $r('sys.color.comp_background_tertiary') : Color.Transparent)
                .padding({ left: 14 + Math.max(0, item.level - 1) * 14, right: 14, top: 11, bottom: 11 })
                .borderRadius(12)
                .onClick(() => {
                  this.activeTocId = item.id;
                  this.showTocSheet = false;
                  this.webController.runJavaScript(`window.crScrollToHeading(${JSON.stringify(item.id)})`).catch(() => {
                    // ignore scroll script error
                  });
                })
              }
            }, (item: TocItem) => `${this.doc ? this.doc.id : ''}_${item.id}_${item.text}`)
          }
          .layoutWeight(1)
          .padding({ left: 8, right: 8, bottom: 20 })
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
          Text('阅读排版与护眼主题')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor($r('sys.color.font_primary'))
            .width('100%')

          Column({ space: 12 }) {
            Text('阅读配色')
              .fontSize(13)
              .fontColor($r('sys.color.font_secondary'))
            Row({ space: 10 }) {
              Button('跟随系统浅/深色')
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .backgroundColor(this.settings.readerTheme === 'auto' ? $r('sys.color.brand') : $r('sys.color.comp_background_tertiary'))
                .fontColor(this.settings.readerTheme === 'auto' ? $r('sys.color.font_on_primary') : $r('sys.color.font_primary'))
                .onClick(() => {
                  this.settings = {
                    themeMode: this.settings.themeMode,
                    readerTheme: 'auto',
                    fontSize: this.settings.fontSize,
                    lineHeight: this.settings.lineHeight,
                    marginX: this.settings.marginX,
                    globalWifiOnly: this.settings.globalWifiOnly,
                    defaultMirrorPrefix: this.settings.defaultMirrorPrefix,
                    keepScreenOn: this.settings.keepScreenOn,
                    orientationMode: this.settings.orientationMode
                  };
                  this.pushStyleOnly();
                })

              Button('护眼纸感')
                .layoutWeight(1)
                .height(38)
                .fontSize(13)
                .backgroundColor(this.settings.readerTheme === 'paper' ? $r('sys.color.brand') : $r('sys.color.comp_background_tertiary'))
                .fontColor(this.settings.readerTheme === 'paper' ? $r('sys.color.font_on_primary') : $r('sys.color.font_primary'))
                .onClick(() => {
                  this.settings = {
                    themeMode: this.settings.themeMode,
                    readerTheme: 'paper',
                    fontSize: this.settings.fontSize,
                    lineHeight: this.settings.lineHeight,
                    marginX: this.settings.marginX,
                    globalWifiOnly: this.settings.globalWifiOnly,
                    defaultMirrorPrefix: this.settings.defaultMirrorPrefix,
                    keepScreenOn: this.settings.keepScreenOn,
                    orientationMode: this.settings.orientationMode
                  };
                  this.pushStyleOnly();
                })
            }

            Divider().color($r('sys.color.comp_divider'))

            Column({ space: 8 }) {
              Text('屏幕旋转')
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
                Text('阅读时保持屏幕常亮')
                  .fontSize(14)
                  .fontWeight(FontWeight.Medium)
                  .fontColor($r('sys.color.font_primary'))
                Text('长文档精读时防止自动熄屏')
                  .fontSize(12)
                  .fontColor($r('sys.color.font_tertiary'))
              }
              .layoutWeight(1)
              .alignItems(HorizontalAlign.Start)

              Toggle({ type: ToggleType.Switch, isOn: this.settings.keepScreenOn })
                .onChange((val: boolean) => {
                  this.settings = {
                    themeMode: this.settings.themeMode,
                    readerTheme: this.settings.readerTheme,
                    fontSize: this.settings.fontSize,
                    lineHeight: this.settings.lineHeight,
                    marginX: this.settings.marginX,
                    globalWifiOnly: this.settings.globalWifiOnly,
                    defaultMirrorPrefix: this.settings.defaultMirrorPrefix,
                    keepScreenOn: val,
                    orientationMode: this.settings.orientationMode
                  };
                  setKeepScreenOn(val);
                  this.pushStyleOnly();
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
              Text(`字号大小: ${this.settings.fontSize} px`)
                .fontSize(14)
                .fontColor($r('sys.color.font_primary'))
              Blank()
            }.width('100%')
            Slider({ value: this.settings.fontSize, min: 13, max: 24, step: 1 })
              .onChange((val: number) => {
                this.settings.fontSize = Math.round(val);
                this.pushStyleOnly();
              })

            Row() {
              Text(`行距倍数: ${this.settings.lineHeight.toFixed(1)}`)
                .fontSize(14)
                .fontColor($r('sys.color.font_primary'))
              Blank()
            }.width('100%')
            Slider({ value: this.settings.lineHeight * 10, min: 14, max: 21, step: 1 })
              .onChange((val: number) => {
                this.settings.lineHeight = Math.round(val) / 10;
                this.pushStyleOnly();
              })

            Row() {
              Text(`左右边距: ${this.settings.marginX} px`)
                .fontSize(14)
                .fontColor($r('sys.color.font_primary'))
              Blank()
            }.width('100%')
            Slider({ value: this.settings.marginX, min: 10, max: 32, step: 2 })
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
    .backgroundColor($r('sys.color.background_secondary'))
  }

  build() {
    HdsNavDestination() {
      Stack({ alignContent: Alignment.BottomEnd }) {
        Column() {
          if (this.showSearchBar && !this.isEditing) {
            Row({ space: 8 }) {
              TextInput({ placeholder: '文内搜索关键词...', text: this.searchKeyword })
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

          Stack() {
            Web({ src: $rawfile('reader/index.html'), controller: this.webController })
              .width('100%')
              .height('100%')
              .visibility(this.isEditing ? Visibility.None : Visibility.Visible)
              .javaScriptAccess(true)
              .domStorageAccess(true)
              .fileAccess(false)
              .darkMode(WebDarkMode.Auto)
              .backgroundColor(this.settings.readerTheme === 'paper'
                ? '#F6F1E7'
                : (this.isDarkMode ? '#0F1115' : '#FFFFFF'))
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
                  'onSvgPngError'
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

            if (this.isEditing) {
              Column({ space: this.isLandscape ? 6 : 10 }) {
                Row({ space: 10 }) {
                  Text(`轻量编辑模式 (${getFormatBadgeLabel(this.currentDocFormat(), this.doc?.fileName)})`)
                    .fontSize(13)
                    .fontWeight(FontWeight.Medium)
                    .fontColor($r('sys.color.font_secondary'))
                    .layoutWeight(1)
                  Button('取消')
                    .height(30)
                    .fontSize(13)
                    .backgroundColor($r('sys.color.comp_background_tertiary'))
                    .fontColor($r('sys.color.font_primary'))
                    .onClick(() => {
                      this.isEditing = false;
                    })
                  Button('保存并预览')
                    .height(30)
                    .fontSize(13)
                    .backgroundColor($r('sys.color.brand'))
                    .fontColor($r('sys.color.font_on_primary'))
                    .onClick(async () => {
                      if (this.doc && StorageService.getInstance().saveLocalDocText(this.doc.id, this.editText)) {
                        const refreshed: DocItem | undefined = StorageService.getInstance().getDocById(this.doc.id);
                        this.doc = refreshed;
                        this.isEditing = false;
                        this.renderCurrentDoc();
                        if (refreshed && refreshed.sourceType === 'webdav') {
                          const pushRes = await WebDavSyncService.pushSingleDoc(refreshed);
                          showToastMsg(this.getUIContext(), pushRes.success ? pushRes.message : `本地已保存（${pushRes.message}）`);
                        } else {
                          showToastMsg(this.getUIContext(), '文档已保存');
                        }
                      }
                    })
                }
                .width('100%')

                if (this.currentDocFormat() === 'md') {
                  Scroll() {
                    Row({ space: 6 }) {
                      ForEach(MD_QUICK_ACTIONS, (act: MdQuickAction) => {
                        Button(act.label)
                          .height(28)
                          .fontSize(12)
                          .padding({ left: 10, right: 10 })
                          .backgroundColor($r('sys.color.comp_background_list_card'))
                          .fontColor($r('sys.color.font_emphasize'))
                          .borderRadius(10)
                          .onClick(() => {
                            this.insertMdSnippet(act.snippet, act.blockLine);
                          })
                      }, (act: MdQuickAction) => act.label)

                      Button('日期')
                        .height(28)
                        .fontSize(12)
                        .padding({ left: 10, right: 10 })
                        .backgroundColor($r('sys.color.comp_background_list_card'))
                        .fontColor($r('sys.color.font_emphasize'))
                        .borderRadius(10)
                        .onClick(() => {
                          this.insertTodayDate();
                        })
                    }
                  }
                  .scrollable(ScrollDirection.Horizontal)
                  .scrollBar(BarState.Off)
                  .width('100%')
                }

                TextArea({ text: this.editText })
                  .layoutWeight(1)
                  .width('100%')
                  .fontSize(14)
                  .fontColor($r('sys.color.font_primary'))
                  .backgroundColor($r('sys.color.comp_background_list_card'))
                  .borderRadius(16)
                  .onChange((val: string) => {
                    this.editText = val;
                  })
              }
              .width('100%')
              .height('100%')
              .backgroundColor($r('sys.color.background_secondary'))
              .padding({
                left: Math.max(14, this.leftAvoidVp + 10),
                right: Math.max(14, this.rightAvoidVp + 10),
                top: 6,
                bottom: Math.max(10, this.bottomAvoidVp + 8)
              })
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

        if (!this.isEditing && this.previewImageSrc.length === 0 && this.currentDocFormat() !== 'svg' && this.scrollProgressPct >= 10) {
          Row({ space: 5 }) {
            Text(`${this.scrollProgressPct}%`)
              .fontSize(12)
              .fontWeight(FontWeight.Medium)
              .fontColor($r('sys.color.font_primary'))
            SymbolGlyph($r('sys.symbol.arrow_up'))
              .fontSize(14)
              .fontColor([$r('sys.color.icon_emphasize')])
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
          .onClick(() => {
            this.webController.runJavaScript('window.crScrollToTop()').catch(() => {
              // ignore scroll top error
            });
          })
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
              .backgroundColor($r('sys.color.brand'))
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
                .fontColor($r('sys.color.font_emphasize'))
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
      }
      .width('100%')
      .height('100%')
      .backgroundColor($r('sys.color.background_primary'))
      .bindSheet($$this.showTocSheet, this.tocSheetBuilder(), {
        height: this.isLandscape ? SheetSize.LARGE : SheetSize.MEDIUM,
        detents: [SheetSize.MEDIUM, SheetSize.LARGE],
        dragBar: true,
        showClose: true,
        backgroundColor: $r('sys.color.background_secondary'),
        onDisappear: () => {
          this.showTocSheet = false;
        }
      })
    }
    .titleMode(HdsNavDestinationTitleMode.MINI)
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
          mainTitle: this.doc ? this.doc.title : '阅读'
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
        if (param.initialSearchKeyword && param.initialSearchKeyword.trim().length > 0) {
          this.pendingSearchKeyword = param.initialSearchKeyword.trim();
          this.searchKeyword = this.pendingSearchKeyword;
          this.showSearchBar = true;
        }
        this.doc = StorageService.getInstance().getDocById(param.docId);
        if (this.doc) {
          this.lastProgressRatio = this.doc.scrollProgress;
          this.scrollProgressPct = Math.round(this.doc.scrollProgress * 100);
          if (param.openInEditMode && this.doc.sourceType !== 'github') {
            this.editText = StorageService.getInstance().readDocText(this.doc);
            this.isEditing = true;
          }
        }
        this.renderCurrentDoc();
      }
    })
  }
}
