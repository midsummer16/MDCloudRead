import { BackupExtensionAbility, BundleVersion } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { ReaderSettings } from '../models/Models';
import { cloneSettings, StorageService } from '../services/StorageService';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadBackup';

export default class CloudReadBackupExtension extends BackupExtensionAbility {
  onBackup(): void {
    hilog.info(DOMAIN, TAG, 'System backup started');
    try {
      const storage: StorageService = StorageService.getInstance();
      storage.init(this.context);
      storage.flushBackupSnapshot();
      storage.flushSyncNow();
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'onBackup prep failed: %{public}s', JSON.stringify(err));
    }
  }

  onRestore(bundleVersion: BundleVersion): void {
    hilog.info(DOMAIN, TAG, 'System restore started from code=%{public}d name=%{public}s',
      bundleVersion.code, bundleVersion.name);
    try {
      const storage: StorageService = StorageService.getInstance();
      storage.init(this.context);
      const cur: ReaderSettings = storage.getSettings();
      if (cur.appLockEnabled) {
        const next: ReaderSettings = cloneSettings(cur);
        next.appLockEnabled = false;
        storage.saveSettings(next);
      }
      storage.flushSyncNow();
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'onRestore prep failed: %{public}s', JSON.stringify(err));
    }
  }
}
