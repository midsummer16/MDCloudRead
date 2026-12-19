import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { uniformTypeDescriptor } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { DocItem, ReaderSettings } from '../models/Models';
import { GitHubSyncService } from '../services/GitHubSyncService';
import { ImportService } from '../services/ImportService';
import { StorageService } from '../services/StorageService';
import { applyAppColorMode, registerMainWindow, syncSystemBarAppearance } from '../views/ThemeHelper';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadAbility';

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | undefined = undefined;

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'Ability onCreate, want=%{public}s, reason=%{public}d',
      want.abilityName ?? '', launchParam.launchReason);
    const storage: StorageService = StorageService.getInstance();
    storage.init(this.context);
    const settings: ReaderSettings = storage.getSettings();
    applyAppColorMode(this.context, settings.themeMode);
    try {
      const mdUtd: string = uniformTypeDescriptor.getUniformDataTypeByFilenameExtension('.md');
      hilog.info(DOMAIN, TAG, 'Device UTD for .md: %{public}s', mdUtd);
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

  private handleIncomingWant(want: Want): void {
    if (!want) {
      return;
    }
    const targetUri: string = this.resolveWantUri(want);
    if (targetUri.length === 0) {
      return;
    }
    hilog.info(DOMAIN, TAG, 'handleIncomingWant uri=%{public}s, action=%{public}s, type=%{public}s',
      targetUri, want.action ?? '', want.type ?? '');
    const doc: DocItem | undefined = ImportService.importExternalUri(targetUri);
    if (doc) {
      AppStorage.setOrCreate('pendingOpenDocId', doc.id);
      const prevSeq: number = AppStorage.get<number>('pendingOpenDocSeq') ?? 0;
      AppStorage.setOrCreate('pendingOpenDocSeq', prevSeq + 1);
    }
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onDestroy');
  }

  private updateAvoidAreas(win: window.Window): void {
    try {
      const uiCtx: UIContext = win.getUIContext();
      const sysArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const navArea: window.AvoidArea = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      const topVp: number = uiCtx.px2vp(sysArea.topRect.height);
      const bottomVp: number = uiCtx.px2vp(navArea.bottomRect.height);
      AppStorage.setOrCreate('topAvoidVp', topVp);
      AppStorage.setOrCreate('bottomAvoidVp', bottomVp);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'updateAvoidAreas failed: %{public}s', JSON.stringify(err));
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageCreate');
    windowStage.getMainWindow((err, win) => {
      if (!err.code && win) {
        this.mainWindow = win;
        registerMainWindow(win);
        win.setWindowLayoutFullScreen(true).then(() => {
          this.updateAvoidAreas(win);
          syncSystemBarAppearance(AppStorage.get<boolean>('isDarkMode') ?? false);
        }).catch(() => {
          this.updateAvoidAreas(win);
          syncSystemBarAppearance(AppStorage.get<boolean>('isDarkMode') ?? false);
        });
        win.on('avoidAreaChange', () => {
          this.updateAvoidAreas(win);
        });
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
      }
      hilog.info(DOMAIN, TAG, '%{public}s', 'Succeeded in loading pages/Index');
    });
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    const settings: ReaderSettings = StorageService.getInstance().getSettings();
    if (settings.themeMode === 'system' && newConfig.colorMode !== undefined) {
      const isDark: boolean = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
      AppStorage.setOrCreate('isDarkMode', isDark);
      syncSystemBarAppearance(isDark);
    }
  }

  onWindowStageDestroy(): void {
    this.mainWindow = undefined;
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onForeground');
    GitHubSyncService.autoSyncDueRepos().catch((err: Error) => {
      hilog.warn(DOMAIN, TAG, 'autoSyncDueRepos error: %{public}s', err.message);
    });
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onBackground');
  }
}
