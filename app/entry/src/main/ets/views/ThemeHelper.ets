import { common, ConfigurationConstant } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { OrientationModeSetting, ThemeModeSetting } from '../models/Models';
import { L, Lf } from '../services/I18n';

export const HDS_TITLE_BAR_HEIGHT_VP: number = 56;
export const HDS_TAB_BAR_HEIGHT_VP: number = 56;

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

export function formatRelativeTime(ts: number): string {
  if (ts <= 0) {
    return L('尚未同步');
  }
  const diffSec: number = Math.max(0, Math.floor((Date.now() - ts) / 1000));
  if (diffSec < 60) {
    return L('刚刚');
  }
  const diffMin: number = Math.floor(diffSec / 60);
  if (diffMin < 60) {
    return Lf('{0} 分钟前', [String(diffMin)]);
  }
  const diffHour: number = Math.floor(diffMin / 60);
  if (diffHour < 24) {
    return Lf('{0} 小时前', [String(diffHour)]);
  }
  const diffDay: number = Math.floor(diffHour / 24);
  return Lf('{0} 天前', [String(diffDay)]);
}
