import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { KeyboardAvoidMode, ThemeControl, window } from '@kit.ArkUI';
import { webview } from '@kit.ArkWeb';
import { deviceInfo } from '@kit.BasicServicesKit';
import { fileIo } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DocFileFormat, DocItem, ReaderSettings } from '../models/Models';
import { GitHubSyncService } from '../services/GitHubSyncService';
import { applyAppLanguage, initI18n, L } from '../services/I18n';
import { ImportService } from '../services/ImportService';
import { StorageService } from '../services/StorageService';
import { WebDavSyncService } from '../services/WebDavSyncService';
import { WidgetRefreshService } from '../services/WidgetRefreshService';
import { applyAppColorMode, applyAppAccentColor, applyPreferredOrientation, buildCustomTheme, registerMainWindow, syncSystemBarAppearance } from '../views/ThemeHelper';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadAbility';
const LOCK_TIMEOUT_MS: number = 15000;

interface WidgetRouterParams {
  docId?: string;
  quickAction?: string;
}

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | undefined = undefined;
  private lastBackgroundAt: number = 0;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'Ability onCreate, want=%{public}s, reason=%{public}d',
      want.abilityName ?? '', launchParam.launchReason);
    const storage: StorageService = StorageService.getInstance();
    storage.init(this.context);
    const settings: ReaderSettings = storage.getSettings();
    initI18n(this.context, settings.languageMode, this.context.config?.language);
    applyAppColorMode(this.context, settings.themeMode);
    applyAppAccentColor(settings.accentColor);
    AppStorage.setOrCreate('isAppLocked', settings.appLockEnabled ?? false);
    AppStorage.setOrCreate('isAppLockPrompting', false);
    AppStorage.setOrCreate('webSecurityModeEnabled', false);
    // Must precede initializeWebEngine(); keep JIT enabled for offline KaTeX/Mermaid/highlight.js.
    if (deviceInfo.apiAvailable('26.0.0')) {
      try {
        webview.WebviewController.enableAdvancedSecurityMode({
          disableJITCompilation: false,
          disableWebAssembly: true,
          disableWebGL: true,
          disablePDFViewer: true,
          disableMathML: true,
          disableServiceWorker: true,
          disableNonProxyUDP: true
        });
        AppStorage.setOrCreate('webSecurityModeEnabled', true);
      } catch (secErr) {
        hilog.error(DOMAIN, TAG, 'enableAdvancedSecurityMode failed: %{public}s', JSON.stringify(secErr));
      }
    }
    try {
      webview.WebviewController.initializeWebEngine();
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'initializeWebEngine failed: %{public}s', JSON.stringify(err));
    }
    try {
      const probeExts: Array<string> = ['.md', '.svg', '.pdf', '.csv', '.html', '.json'];
      for (let i = 0; i < probeExts.length; i++) {
        try {
          const ext: string = probeExts[i];
          const utd: string = uniformTypeDescriptor.getUniformDataTypeByFilenameExtension(ext);
          hilog.info(DOMAIN, TAG, 'Device UTD for %{public}s: %{public}s', ext, utd);
        } catch {
          hilog.info(DOMAIN, TAG, 'Device UTD for %{public}s: unavailable', probeExts[i]);
        }
      }
    } catch {
      // ignore UTD query failure
    }
    this.handleIncomingWant(want);
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'Ability onNewWant, want=%{public}s, reason=%{public}d',
      want.abilityName ?? '', launchParam.launchReason);
    this.handleIncomingWant(want);
  }

  private resolveWantUri(want: Want): string {
    if (want.uri && want.uri.length > 0) {
      return want.uri;
    }
    if (want.parameters) {
      const streamObj: Object | undefined = want.parameters['ability.params.stream'];
      if (typeof streamObj === 'string' && streamObj.length > 0) {
        return streamObj;
      }
      if (Array.isArray(streamObj)) {
        const list: Array<Object> = streamObj as Array<Object>;
        if (list.length > 0 && typeof list[0] === 'string') {
          return list[0] as string;
        }
      }
    }
    return '';
  }

  private handleWidgetParams(want: Want): boolean {
    const params: Record<string, Object> | undefined = want.parameters;
    if (!params) {
      return false;
    }
    let docId: string = '';
    let quickAction: string = '';
    const rawJson: Object | undefined = params['params'];
    if (typeof rawJson === 'string' && rawJson.length > 0) {
      try {
        const parsed: WidgetRouterParams = JSON.parse(rawJson) as WidgetRouterParams;
        docId = typeof parsed.docId === 'string' ? parsed.docId : '';
        quickAction = typeof parsed.quickAction === 'string' ? parsed.quickAction : '';
      } catch {
        // ignore malformed widget params JSON
      }
    }
    if (docId.length === 0 && typeof params['docId'] === 'string') {
      docId = params['docId'] as string;
    }
    if (quickAction.length === 0 && typeof params['quickAction'] === 'string') {
      quickAction = params['quickAction'] as string;
    }
    if (docId.length > 0) {
      AppStorage.setOrCreate('pendingOpenDocId', docId);
      const prevSeq: number = AppStorage.get<number>('pendingOpenDocSeq') ?? 0;
      AppStorage.setOrCreate('pendingOpenDocSeq', prevSeq + 1);
      return true;
    }
    if (quickAction === 'new_doc') {
      AppStorage.setOrCreate('pendingNewDoc', true);
      const prevSeq: number = AppStorage.get<number>('openNewDocSeq') ?? 0;
      AppStorage.setOrCreate('openNewDocSeq', prevSeq + 1);
      return true;
    }
    return false;
  }

  private handleContinuationParams(want: Want): boolean {
    const params: Record<string, Object> | undefined = want.parameters;
    if (!params) {
      return false;
    }
    const rawDocId: Object | undefined = params['continueDocId'];
    if (typeof rawDocId !== 'string' || rawDocId.length === 0) {
      return false;
    }
    const storage: StorageService = StorageService.getInstance();
    let targetDoc: DocItem | undefined = storage.getDocById(rawDocId);
    if (!targetDoc) {
      const rawInline: Object | undefined = params['continueInlineText'];
      if (typeof rawInline === 'string' && rawInline.length > 0) {
        const rawTitle: Object | undefined = params['continueTitle'];
        const title: string = typeof rawTitle === 'string' && rawTitle.length > 0 ? rawTitle : '接续文档';
        const rawFileName: Object | undefined = params['continueFileName'];
        const fileName: string | undefined = typeof rawFileName === 'string' && rawFileName.length > 0 ? rawFileName : undefined;
        const rawFmt: Object | undefined = params['continueFormat'];
        let explicitFmt: DocFileFormat | undefined = undefined;
        if (rawFmt === 'md' || rawFmt === 'svg' || rawFmt === 'pdf' || rawFmt === 'code' ||
          rawFmt === 'txt' || rawFmt === 'csv' || rawFmt === 'html') {
          explicitFmt = rawFmt as DocFileFormat;
        }
        targetDoc = storage.createLocalDoc(title, rawInline, fileName, explicitFmt);
      }
    }
    if (!targetDoc) {
      AppStorage.setOrCreate('pendingContinuationMsg', L('该文档未在当前设备同步或体积较大，请通过碰一碰或云同步打开'));
      const toastSeq: number = AppStorage.get<number>('pendingToastSeq') ?? 0;
      AppStorage.setOrCreate('pendingToastSeq', toastSeq + 1);
      return true;
    }
    const rawRatio: Object | undefined = params['continueRatio'];
    if (typeof rawRatio === 'number' && !isNaN(rawRatio) && rawRatio >= 0 && rawRatio <= 1) {
      AppStorage.setOrCreate('pendingOpenRatio', rawRatio);
    }
    AppStorage.setOrCreate('pendingOpenDocId', targetDoc.id);
    const prevSeq: number = AppStorage.get<number>('pendingOpenDocSeq') ?? 0;
    AppStorage.setOrCreate('pendingOpenDocSeq', prevSeq + 1);
    return true;
  }

  private handleIncomingWant(want: Want): void {
    if (!want) {
      return;
    }
    if (this.handleContinuationParams(want)) {
      return;
    }
    if (this.handleWidgetParams(want)) {
      return;
    }
    const targetUri: string = this.resolveWantUri(want);
    if (targetUri.length === 0) {
      return;
    }
    hilog.info(DOMAIN, TAG, 'handleIncomingWant uri=%{public}s, action=%{public}s, type=%{public}s',
      targetUri, want.action ?? '', want.type ?? '');
    ImportService.importExternalUriAsync(targetUri, want.type).then((doc: DocItem | undefined) => {
      if (doc) {
        AppStorage.setOrCreate('pendingOpenDocId', doc.id);
        const prevSeq: number = AppStorage.get<number>('pendingOpenDocSeq') ?? 0;
        AppStorage.setOrCreate('pendingOpenDocSeq', prevSeq + 1);
      } else {
        AppStorage.setOrCreate('pendingContinuationMsg', L('文件导入失败或超出大小上限'));
        const toastSeq: number = AppStorage.get<number>('pendingToastSeq') ?? 0;
        AppStorage.setOrCreate('pendingToastSeq', toastSeq + 1);
      }
    }).catch(() => {
      AppStorage.setOrCreate('pendingContinuationMsg', L('文件导入失败或超出大小上限'));
      const toastSeq: number = AppStorage.get<number>('pendingToastSeq') ?? 0;
      AppStorage.setOrCreate('pendingToastSeq', toastSeq + 1);
    });
  }

  onContinue(wantParam: Record<string, Object>): AbilityConstant.OnContinueResult {
    const activeDocId: string = AppStorage.get<string>('activeDocId') ?? '';
    if (activeDocId.length === 0) {
      return AbilityConstant.OnContinueResult.MISMATCH;
    }
    const title: string = AppStorage.get<string>('activeDocTitle') ?? '';
    const fileName: string = AppStorage.get<string>('activeDocFileName') ?? '';
    const filePath: string = AppStorage.get<string>('activeDocFilePath') ?? '';
    const ratio: number = AppStorage.get<number>('activeDocRatio') ?? 0;
    const fmt: string = AppStorage.get<string>('activeDocFormat') ?? 'md';
    wantParam['continueDocId'] = activeDocId;
    wantParam['continueTitle'] = title;
    wantParam['continueFileName'] = fileName;
    wantParam['continueRatio'] = ratio;
    wantParam['continueFormat'] = fmt;
    if (fmt !== 'pdf' && filePath.length > 0) {
      try {
        if (fileIo.accessSync(filePath) && fileIo.statSync(filePath).size <= 512 * 1024) {
          wantParam['continueInlineText'] = StorageService.readFileTextSmart(filePath);
        }
      } catch {
        // skip inline text if unreadable
      }
    }
    return AbilityConstant.OnContinueResult.AGREE;
  }

  onWindowStageRestore(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageRestore');
    this.onWindowStageCreate(windowStage);
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onDestroy');
  }

  private updateAvoidAreas(win: window.Window): void {
    try {
      const uiCtx: UIContext = win.getUIContext();
      const sysArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const navArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      const cutoutArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT);
      const topVp: number = Math.max(uiCtx.px2vp(sysArea.topRect.height), uiCtx.px2vp(cutoutArea.topRect.height));
      const bottomVp: number = uiCtx.px2vp(navArea.bottomRect.height);
      const leftVp: number = Math.max(uiCtx.px2vp(sysArea.leftRect.width), uiCtx.px2vp(cutoutArea.leftRect.width));
      const rightVp: number = Math.max(uiCtx.px2vp(sysArea.rightRect.width), uiCtx.px2vp(cutoutArea.rightRect.width));
      AppStorage.setOrCreate('topAvoidVp', topVp);
      AppStorage.setOrCreate('bottomAvoidVp', bottomVp);
      AppStorage.setOrCreate('leftAvoidVp', leftVp);
      AppStorage.setOrCreate('rightAvoidVp', rightVp);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'updateAvoidAreas failed: %{public}s', JSON.stringify(err));
    }
  }

  private updateWindowMetrics(win: window.Window, pxW?: number, pxH?: number): void {
    try {
      const uiCtx: UIContext = win.getUIContext();
      let w: number = pxW ?? 0;
      let h: number = pxH ?? 0;
      if (w <= 0 || h <= 0) {
        const rect: window.Rect = win.getWindowProperties().windowRect;
        w = rect.width;
        h = rect.height;
      }
        if (w > 0 && h > 0) {
          const widthVp: number = uiCtx.px2vp(w);
          const widthBp: string = widthVp >= 840 ? 'lg' : (widthVp >= 600 ? 'md' : 'sm');
          AppStorage.setOrCreate('isLandscape', w > h);
          AppStorage.setOrCreate('windowWidthVp', widthVp);
          AppStorage.setOrCreate('widthBp', widthBp);
        }
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'updateWindowMetrics failed: %{public}s', JSON.stringify(err));
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageCreate');
    windowStage.getMainWindow((err, win) => {
      if (!err.code && win) {
        this.mainWindow = win;
        try {
          AppStorage.setOrCreate('mainWindowId', win.getWindowProperties().id);
        } catch {
          // ignore window id query failure
        }
        registerMainWindow(win);
        applyPreferredOrientation(StorageService.getInstance().getSettings().orientationMode);
        this.updateWindowMetrics(win);
        win.setWindowLayoutFullScreen(true).then(() => {
          this.updateAvoidAreas(win);
          this.updateWindowMetrics(win);
          syncSystemBarAppearance(AppStorage.get<boolean>('isDarkMode') ?? false);
        }).catch(() => {
          this.updateAvoidAreas(win);
          this.updateWindowMetrics(win);
          syncSystemBarAppearance(AppStorage.get<boolean>('isDarkMode') ?? false);
        });
        win.on('avoidAreaChange', () => {
          this.updateAvoidAreas(win);
        });
        win.on('windowSizeChange', (size: window.Size) => {
          this.updateWindowMetrics(win, size.width, size.height);
          this.updateAvoidAreas(win);
        });
        try {
          win.on('windowStatusChange', (status: window.WindowStatusType) => {
            AppStorage.setOrCreate('windowStatus', status);
            this.updateWindowMetrics(win);
            this.updateAvoidAreas(win);
          });
        } catch {
          // ignore windowStatusChange unsupported on older runtime
        }
      }
    });

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load pages/Index. Code: %{public}d, Msg: %{public}s',
          err.code, err.message);
        return;
      }
      if (this.mainWindow) {
        this.updateAvoidAreas(this.mainWindow);
        this.updateWindowMetrics(this.mainWindow);
        try {
          this.mainWindow.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
        } catch (kbErr) {
          hilog.warn(DOMAIN, TAG, 'setKeyboardAvoidMode failed: %{public}s', JSON.stringify(kbErr));
        }
      }
      const curSettings: ReaderSettings = StorageService.getInstance().getSettings();
      ThemeControl.setDefaultTheme(buildCustomTheme(curSettings.accentColor));
      if (curSettings.languageMode && curSettings.languageMode !== 'system') {
        applyAppLanguage(this.context, curSettings.languageMode, true);
      }
      hilog.info(DOMAIN, TAG, '%{public}s', 'Succeeded in loading pages/Index');
    });
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    const settings: ReaderSettings = StorageService.getInstance().getSettings();
    if (settings.themeMode === 'system' && newConfig.colorMode !== undefined) {
      const isDark: boolean = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      AppStorage.setOrCreate('isDarkMode', isDark);
      applyAppAccentColor(settings.accentColor, isDark);
      syncSystemBarAppearance(isDark);
    }
    if ((settings.languageMode ?? 'system') === 'system' && newConfig.language) {
      initI18n(this.context, 'system', newConfig.language);
      WidgetRefreshService.refreshAllForms().catch(() => {
        // ignore widget refresh failure
      });
    }
  }

  onWindowStageDestroy(): void {
    if (this.mainWindow) {
      try {
        this.mainWindow.off('avoidAreaChange');
      } catch {
        // ignore unsubscribe failure
      }
      try {
        this.mainWindow.off('windowSizeChange');
      } catch {
        // ignore unsubscribe failure
      }
      try {
        this.mainWindow.off('windowStatusChange');
      } catch {
        // ignore unsubscribe failure
      }
    }
    this.mainWindow = undefined;
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onForeground');
    const settings: ReaderSettings = StorageService.getInstance().getSettings();
    const isPrompting: boolean = AppStorage.get<boolean>('isAppLockPrompting') ?? false;
    if ((settings.appLockEnabled ?? false) && !isPrompting && this.lastBackgroundAt > 0 &&
      Date.now() - this.lastBackgroundAt > LOCK_TIMEOUT_MS) {
      AppStorage.setOrCreate('isAppLocked', true);
    }
    const isLocked: boolean = AppStorage.get<boolean>('isAppLocked') ?? false;
    if (!isLocked) {
      GitHubSyncService.autoSyncDueRepos().catch((err: Error) => {
        hilog.warn(DOMAIN, TAG, 'autoSyncDueRepos error: %{public}s', err.message);
      });
      WebDavSyncService.autoSyncDueWebDavs().catch((err: Error) => {
        hilog.warn(DOMAIN, TAG, 'autoSyncDueWebDavs error: %{public}s', err.message);
      });
    }
  }

  onBackground(): void {
    this.lastBackgroundAt = Date.now();
    StorageService.getInstance().flushSyncNow();
    WidgetRefreshService.refreshAllForms().catch(() => {
      // ignore widget refresh failure
    });
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onBackground');
  }
}
