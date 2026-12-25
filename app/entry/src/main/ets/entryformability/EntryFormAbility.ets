import { Want } from '@kit.AbilityKit';
import { formBindingData, FormExtensionAbility, formInfo, formProvider } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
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
    return formBindingData.createFormBindingData(storage.buildWidgetPayload());
  }

  onUpdateForm(formId: string): void {
    const storage: StorageService = StorageService.getInstance();
    storage.init(this.context);
    const binding: formBindingData.FormBindingData = formBindingData.createFormBindingData(storage.buildWidgetPayload());
    formProvider.updateForm(formId, binding).catch((err: Error) => {
      hilog.warn(DOMAIN, TAG, 'onUpdateForm %{public}s failed: %{public}s', formId, err.message);
    });
  }

  onRemoveForm(formId: string): void {
    const storage: StorageService = StorageService.getInstance();
    storage.init(this.context);
    storage.removeFormId(formId);
    hilog.info(DOMAIN, TAG, 'onRemoveForm id=%{public}s', formId);
  }
}
