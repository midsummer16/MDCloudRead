import { Configuration, Want } from '@kit.AbilityKit';
import { formBindingData, FormExtensionAbility, formInfo, formProvider } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { initI18n } from '../services/I18n';
import { StorageService } from '../services/StorageService';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadForm';

export default class EntryFormAbility extends FormExtensionAbility {
  onAddForm(want: Want): formBindingData.FormBindingData {
    const storage: StorageService = StorageService.getInstance();
    storage.init(this.context);
    const params: Record<string, Object> | undefined = want.parameters;
    const rawId: Object | undefined = params ? params[formInfo.FormParam.IDENTITY_KEY] : undefined;
    const formId: string = typeof rawId === 'string' ? rawId : '';
    if (formId.length > 0) {
      storage.addFormId(formId);
    }
    hilog.info(DOMAIN, TAG, 'onAddForm id=%{public}s', formId);
    initI18n(this.context, storage.getSettings().languageMode);
    return formBindingData.createFormBindingData(storage.buildWidgetPayload());
  }

  onUpdateForm(formId: string): void {
    const storage: StorageService = StorageService.getInstance();
    storage.init(this.context);
    initI18n(this.context, storage.getSettings().languageMode);
    const binding: formBindingData.FormBindingData = formBindingData.createFormBindingData(storage.buildWidgetPayload());
    formProvider.updateForm(formId, binding).catch((err: Error) => {
      hilog.warn(DOMAIN, TAG, 'onUpdateForm %{public}s failed: %{public}s', formId, err.message);
    });
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    const storage: StorageService = StorageService.getInstance();
    storage.init(this.context);
    initI18n(this.context, storage.getSettings().languageMode, newConfig.language);
    const ids: Array<string> = storage.getFormIds();
    const binding: formBindingData.FormBindingData = formBindingData.createFormBindingData(storage.buildWidgetPayload());
    for (let i = 0; i < ids.length; i++) {
      formProvider.updateForm(ids[i], binding).catch(() => {
        // ignore stale form refresh failure
      });
    }
  }

  onRemoveForm(formId: string): void {
    const storage: StorageService = StorageService.getInstance();
    storage.init(this.context);
    storage.removeFormId(formId);
    hilog.info(DOMAIN, TAG, 'onRemoveForm id=%{public}s', formId);
  }
}
