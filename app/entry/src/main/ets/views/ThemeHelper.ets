import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { unifiedDataChannel } from '@kit.ArkData';
import { CustomColors, CustomDarkColors, CustomTheme, promptAction, ThemeControl, window } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { AccentPreset, AppAccentColor, getAccentPreset, OrientationModeSetting, ResolvedLanguage, ThemeModeSetting } from '../models/Models';
import { L, Lf } from '../services/I18n';

export const HDS_TITLE_BAR_HEIGHT_VP: number = 56;
export const HDS_TAB_BAR_HEIGHT_VP: number = 56;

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
