import { Configuration, ConfigurationConstant, Want } from '@kit.AbilityKit';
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
    const rawDim: Object | undefined = params ? params[formInfo.FormParam.DIMENSION_KEY] : undefined;
    const formId: string = typeof rawId === 'string' ? rawId : '';
    const dim: number = typeof rawDim === 'number' ? rawDim : 0;
    if (formId.length > 0) {
      storage.addFormId(formId);
      if (dim > 0) {
        storage.setFormDimension(formId, dim);
      }
    }
    const isCompact: boolean = dim === formInfo.FormDimension.Dimension_2_2;
    const isDark: boolean = this.context.config?.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    hilog.info(DOMAIN, TAG, 'onAddForm id=%{public}s dim=%{public}d', formId, dim);
    initI18n(this.context, storage.getSettings().languageMode);
    return formBindingData.createFormBindingData(storage.buildWidgetPayload(isCompact, isDark));
  }

  onUpdateForm(formId: string): void {
    const storage: StorageService = StorageService.getInstance();
    storage.init(this.context);
    initI18n(this.context, storage.getSettings().languageMode);
    const isCompact: boolean = storage.getFormDimension(formId) === formInfo.FormDimension.Dimension_2_2;
    const isDark: boolean = this.context.config?.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    const binding: formBindingData.FormBindingData = formBindingData.createFormBindingData(storage.buildWidgetPayload(isCompact, isDark));
    formProvider.updateForm(formId, binding).catch((err: Error) => {
      hilog.warn(DOMAIN, TAG, 'onUpdateForm %{public}s failed: %{public}s', formId, err.message);
    });
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    const storage: StorageService = StorageService.getInstance();
    storage.init(this.context);
    initI18n(this.context, storage.getSettings().languageMode, newConfig.language);
    const isDark: boolean = newConfig.colorMode !== undefined
      ? newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK
      : (this.context.config?.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK);
    const ids: Array<string> = storage.getFormIds();
    for (let i = 0; i < ids.length; i++) {
      const formId: string = ids[i];
      const isCompact: boolean = storage.getFormDimension(formId) === formInfo.FormDimension.Dimension_2_2;
      const binding: formBindingData.FormBindingData = formBindingData.createFormBindingData(storage.buildWidgetPayload(isCompact, isDark));
      formProvider.updateForm(formId, binding).catch(() => {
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
