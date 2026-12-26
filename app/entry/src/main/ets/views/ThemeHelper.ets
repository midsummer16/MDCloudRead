import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { unifiedDataChannel } from '@kit.ArkData';
import { CustomColors, CustomDarkColors, CustomTheme, promptAction, ThemeControl, window } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { fileIo, fileUri } from '@kit.CoreFileKit';
import { harmonyShare, systemShare } from '@kit.ShareKit';
import {
  BlurStrategy,
  HdsNavigationTitleBarStyle,
  ScrollEffectType,
  TitleBarStyleOptions
} from '@kit.UIDesignKit';
import { AccentPreset, AppAccentColor, DocItem, getAccentPreset, OrientationModeSetting, ResolvedLanguage, ThemeModeSetting } from '../models/Models';
import { getShareUtd, resolveDocFormat } from '../services/FileFormatUtil';
import { GitHubSyncService } from '../services/GitHubSyncService';
import { L, Lf } from '../services/I18n';
import { StorageService } from '../services/StorageService';
import { TokenVaultService } from '../services/TokenVaultService';
import { WebDavSyncService } from '../services/WebDavSyncService';

export const HDS_TITLE_BAR_HEIGHT_VP: number = 56;
export const HDS_TAB_BAR_HEIGHT_VP: number = 56;

export interface KnockShareHandle {
  windowId: number;
  handler: (target: harmonyShare.SharableTarget) => void;
}

export function buildHdsTitleBarStyle(enableScrollBlur: boolean, includeBackIcon: boolean): TitleBarStyleOptions {
  const barStyle: HdsNavigationTitleBarStyle = includeBackIcon
    ? {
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
    : {
      contentStyle: {
        titleStyle: {
          mainTitleColor: $r('sys.color.font_primary')
        },
        menuStyle: {
          iconColor: $r('sys.color.icon_primary')
        }
      }
    };
  if (enableScrollBlur) {
    return {
      blurStrategy: BlurStrategy.ENABLE,
      scrollEffectOpts: {
        enableScrollEffect: true,
        scrollEffectType: ScrollEffectType.GRADIENT_BLUR
      },
      originalStyle: barStyle,
      scrollEffectStyle: barStyle
    };
  }
  return {
    scrollEffectOpts: {
      enableScrollEffect: false,
      scrollEffectType: ScrollEffectType.COMMON_BLUR
    },
    originalStyle: barStyle,
    scrollEffectStyle: barStyle
  };
}

export function registerKnockShare(getDoc: () => DocItem | undefined): KnockShareHandle {
  const handler: (target: harmonyShare.SharableTarget) => void = (target: harmonyShare.SharableTarget) => {
    const doc: DocItem | undefined = getDoc();
    if (!doc) {
      target.reject(harmonyShare.SharableErrorCode.NO_CONTENT_ERROR).catch(() => {
        // ignore reject error
      });
      return;
    }
    try {
      if (!fileIo.accessSync(doc.filePath)) {
        target.reject(harmonyShare.SharableErrorCode.NO_CONTENT_ERROR).catch(() => {
          // ignore reject error
        });
        return;
      }
      const data: systemShare.SharedData = new systemShare.SharedData({
        utd: getShareUtd(resolveDocFormat(doc), doc.fileName),
        uri: fileUri.getUriFromPath(doc.filePath),
        title: doc.title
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
  let windowId: number = -1;
  try {
    const winId: number = AppStorage.get<number>('mainWindowId') ?? -1;
    if (winId >= 0) {
      harmonyShare.on('knockShare', { windowId: winId }, handler);
      windowId = winId;
    } else {
      harmonyShare.on('knockShare', handler);
    }
  } catch {
    // knockShare unsupported on this device
  }
  return { windowId: windowId, handler: handler };
}

export function unregisterKnockShare(handle: KnockShareHandle | undefined): void {
  if (!handle) {
    return;
  }
  try {
    if (handle.windowId >= 0) {
      harmonyShare.off('knockShare', { windowId: handle.windowId }, handle.handler);
    } else {
      harmonyShare.off('knockShare', handle.handler);
    }
  } catch {
    // ignore unsubscribe error
  }
}

export function syncActiveDocState(doc: DocItem, ratio: number): void {
  AppStorage.setOrCreate('activeDocId', doc.id);
  AppStorage.setOrCreate('activeDocTitle', doc.title);
  AppStorage.setOrCreate('activeDocFileName', doc.fileName);
  AppStorage.setOrCreate('activeDocFilePath', doc.filePath);
  AppStorage.setOrCreate('activeDocRatio', ratio);
  AppStorage.setOrCreate('activeDocFormat', resolveDocFormat(doc));
}

export function clearActiveDocState(): void {
  AppStorage.setOrCreate('activeDocId', '');
}

export async function syncAllCloudSources(uiCtx: UIContext, lang?: ResolvedLanguage): Promise<void> {
  const storage: StorageService = StorageService.getInstance();
  const hasRepos: boolean = storage.getRepos().length > 0;
  const hasDavs: boolean = storage.getWebDavConfigs().length > 0;
  if (!hasRepos && !hasDavs) {
    showToastMsg(uiCtx, L('暂无已配置的 Git 仓库', lang));
    return;
  }
  showToastMsg(uiCtx, L('开始同步所有云端源...', lang));
  const gitMsg: string = hasRepos ? await GitHubSyncService.syncAllManual() : '';
  const davMsg: string = hasDavs ? await WebDavSyncService.syncAllManual() : '';
  const summary: string = [gitMsg, davMsg].filter((s: string) => s.length > 0).join('；');
  showToastMsg(uiCtx, summary || L('全部同步完成', lang));
}

export async function confirmRemoveCloudSource(
  uiCtx: UIContext,
  kind: 'github' | 'webdav',
  id: string,
  name: string,
  lang?: ResolvedLanguage,
  titleKey?: string
): Promise<boolean> {
  const defaultTitleKey: string = kind === 'webdav' ? '移除网盘「{0}」？' : '移除仓库「{0}」？';
  const ok: boolean = await confirmActionDialog(
    uiCtx,
    Lf(titleKey ?? defaultTitleKey, [name], lang),
    L('将删除该同步源配置、本地离线缓存与凭据，不可撤销。', lang),
    L('移除', lang),
    L('取消', lang)
  );
  if (!ok) {
    return false;
  }
  const storage: StorageService = StorageService.getInstance();
  if (kind === 'webdav') {
    storage.deleteWebDavConfig(id);
    TokenVaultService.removeWebDavPassword(id);
    showToastMsg(uiCtx, Lf('已移除网盘 {0}', [name], lang));
  } else {
    storage.deleteRepo(id);
    TokenVaultService.removeToken(id);
    showToastMsg(uiCtx, Lf('已移除仓库 {0}', [name], lang));
  }
  return true;
}

class AppCustomColors implements CustomColors {
  brand: ResourceColor;
  compBackgroundEmphasize: ResourceColor;
  interactiveFocus: ResourceColor;
  fontEmphasize: ResourceColor;
  iconEmphasize: ResourceColor;

  constructor(fillHex: string, textHex: string) {
    this.brand = fillHex;
    this.compBackgroundEmphasize = fillHex;
    this.interactiveFocus = fillHex;
    this.fontEmphasize = textHex;
    this.iconEmphasize = textHex;
  }
}

class AppCustomTheme implements CustomTheme {
  colors: CustomColors;
  darkColors: CustomDarkColors;

  constructor(lightFill: string, lightText: string, darkFill: string, darkText: string) {
    this.colors = new AppCustomColors(lightFill, lightText);
    this.darkColors = new AppCustomColors(darkFill, darkText);
  }
}

export function buildCustomTheme(id?: AppAccentColor): CustomTheme {
  const preset: AccentPreset = getAccentPreset(id);
  return new AppCustomTheme(preset.lightFill, preset.lightText, preset.darkFill, preset.darkText);
}

export function applyAppAccentColor(id?: AppAccentColor, isDarkOverride?: boolean): void {
  const preset: AccentPreset = getAccentPreset(id);
  const isDark: boolean = isDarkOverride ?? (AppStorage.get<boolean>('isDarkMode') ?? false);
  AppStorage.setOrCreate('appAccentId', preset.id);
  AppStorage.setOrCreate('appAccent', isDark ? preset.darkFill : preset.lightFill);
  AppStorage.setOrCreate('appAccentText', isDark ? preset.darkText : preset.lightText);
  try {
    ThemeControl.setDefaultTheme(buildCustomTheme(preset.id));
  } catch {
    // ThemeControl may be unavailable before loadContent
  }
}

let mainWindowRef: window.Window | undefined = undefined;

export function registerMainWindow(win: window.Window): void {
  mainWindowRef = win;
}

export function setKeepScreenOn(enabled: boolean): void {
  if (!mainWindowRef) {
    return;
  }
  try {
    mainWindowRef.setWindowKeepScreenOn(enabled).catch(() => {
      // ignore keep screen on error
    });
  } catch {
    // ignore keep screen on error
  }
}

export function applyPreferredOrientation(mode: OrientationModeSetting): void {
  if (!mainWindowRef) {
    return;
  }
  let target: window.Orientation = window.Orientation.AUTO_ROTATION;
  if (mode === 'portrait') {
    target = window.Orientation.PORTRAIT;
  } else if (mode === 'system') {
    target = window.Orientation.AUTO_ROTATION_UNSPECIFIED;
  }
  try {
    mainWindowRef.setPreferredOrientation(target).catch(() => {
      // ignore preferred orientation error
    });
  } catch {
    // ignore preferred orientation error
  }
}

export function syncSystemBarAppearance(isDark: boolean): void {
  if (!mainWindowRef) {
    return;
  }
  try {
    mainWindowRef.setWindowSystemBarProperties({
      statusBarColor: '#00000000',
      statusBarContentColor: isDark ? '#FFFFFF' : '#182431',
      isStatusBarLightIcon: isDark,
      navigationBarColor: '#00000000',
      navigationBarContentColor: isDark ? '#FFFFFF' : '#182431'
    }).catch(() => {
      // ignore system bar style error
    });
  } catch {
    // ignore system bar style error
  }
}

export function applyAppColorMode(context: common.UIAbilityContext, mode: ThemeModeSetting): void {
  try {
    const appCtx = context.getApplicationContext();
    let isDark: boolean = false;
    if (mode === 'light') {
      appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_LIGHT);
      isDark = false;
    } else if (mode === 'dark') {
      appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
      isDark = true;
    } else {
      appCtx.setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
      const sysMode: number | undefined = context.config?.colorMode;
      isDark = sysMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    }
    AppStorage.setOrCreate('isDarkMode', isDark);
    applyAppAccentColor(AppStorage.get<AppAccentColor>('appAccentId'), isDark);
    syncSystemBarAppearance(isDark);
  } catch {
    // ignore color mode failures on unsupported contexts
  }
}

export function showToastMsg(uiContext: UIContext, message: string): void {
  try {
    uiContext.getPromptAction().showToast({
      message: message,
      duration: 2000
    });
  } catch {
    // ignore toast failure
  }
}

export async function showActionMenuList(
  uiCtx: UIContext,
  title: string,
  btns: Array<promptAction.Button>
): Promise<number> {
  if (btns.length === 0) {
    return -1;
  }
  try {
    const pa = uiCtx.getPromptAction();
    if (btns.length === 1) {
      const res = await pa.showActionMenu({ title: title, buttons: [btns[0]] });
      return res.index;
    }
    if (btns.length === 2) {
      const res = await pa.showActionMenu({ title: title, buttons: [btns[0], btns[1]] });
      return res.index;
    }
    if (btns.length === 3) {
      const res = await pa.showActionMenu({ title: title, buttons: [btns[0], btns[1], btns[2]] });
      return res.index;
    }
    if (btns.length === 4) {
      const res = await pa.showActionMenu({ title: title, buttons: [btns[0], btns[1], btns[2], btns[3]] });
      return res.index;
    }
    if (btns.length === 5) {
      const res = await pa.showActionMenu({ title: title, buttons: [btns[0], btns[1], btns[2], btns[3], btns[4]] });
      return res.index;
    }
    const res = await pa.showActionMenu({ title: title, buttons: [btns[0], btns[1], btns[2], btns[3], btns[4], btns[5]] });
    return res.index;
  } catch {
    return -1;
  }
}

export async function chooseDialogOption(
  uiCtx: UIContext,
  title: string,
  message: string,
  btns: Array<promptAction.Button>
): Promise<number> {
  if (btns.length === 0) {
    return -1;
  }
  try {
    const res = await uiCtx.getPromptAction().showDialog({
      title: title,
      message: message,
      buttons: btns
    });
    return res.index;
  } catch {
    return -1;
  }
}

export async function confirmActionDialog(
  uiCtx: UIContext,
  title: string,
  message: string,
  confirmText: string,
  cancelText: string,
  confirmColor: string = '#E84026'
): Promise<boolean> {
  const idx: number = await chooseDialogOption(uiCtx, title, message, [
    { text: cancelText, color: $r('sys.color.font_secondary') },
    { text: confirmText, color: confirmColor }
  ]);
  return idx === 1;
}

export function copyTextToClipboard(text: string): boolean {
  try {
    const pb: pasteboard.SystemPasteboard = pasteboard.getSystemPasteboard();
    const data: pasteboard.PasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, text);
    pb.setDataSync(data);
    return true;
  } catch {
    return false;
  }
}

export function extractDropRecordsWithRetry(
  event: DragEvent,
  onRecords: (records: Array<unifiedDataChannel.UnifiedRecord>) => boolean,
  onFailed?: () => void,
  retriesLeft: number = 3
): void {
  try {
    const data: unifiedDataChannel.UnifiedData = event.getData();
    const records: Array<unifiedDataChannel.UnifiedRecord> = data ? data.getRecords() : [];
    if (records.length > 0) {
      const ok: boolean = onRecords(records);
      try {
        event.setResult(ok ? DragResult.DRAG_SUCCESSFUL : DragResult.DRAG_FAILED);
      } catch {
        // ignore setResult failure
      }
      if (!ok && onFailed) {
        onFailed();
      }
      return;
    }
  } catch {
    // Large cross-app UDMF payloads may arrive slightly after onDrop; retry below.
  }
  if (retriesLeft > 0) {
    setTimeout(() => {
      extractDropRecordsWithRetry(event, onRecords, onFailed, retriesLeft - 1);
    }, 500);
    return;
  }
  try {
    event.setResult(DragResult.DRAG_FAILED);
  } catch {
    // ignore setResult failure
  }
  if (onFailed) {
    onFailed();
  }
}

export function formatBytes(bytes: number): string {
  if (bytes <= 0) {
    return '0 B';
  }
  if (bytes < 1024) {
    return `${bytes} B`;
  }
  if (bytes < 1024 * 1024) {
    return `${(bytes / 1024).toFixed(1)} KB`;
  }
  return `${(bytes / (1024 * 1024)).toFixed(2)} MB`;
}

export function formatRelativeTime(ts: number, lang?: ResolvedLanguage): string {
  if (ts <= 0) {
    return L('尚未同步', lang);
  }
  const diffSec: number = Math.max(0, Math.floor((Date.now() - ts) / 1000));
  if (diffSec < 60) {
    return L('刚刚', lang);
  }
  const diffMin: number = Math.floor(diffSec / 60);
  if (diffMin < 60) {
    return Lf('{0} 分钟前', [String(diffMin)], lang);
  }
  const diffHour: number = Math.floor(diffMin / 60);
  if (diffHour < 24) {
    return Lf('{0} 小时前', [String(diffHour)], lang);
  }
  const diffDay: number = Math.floor(diffHour / 24);
  return Lf('{0} 天前', [String(diffDay)], lang);
}
