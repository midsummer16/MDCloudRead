import { BusinessError } from '@kit.BasicServicesKit';
import { formBindingData, formProvider } from '@kit.FormKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { WidgetCardPayload } from '../models/Models';
import { StorageService } from './StorageService';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadWidget';
const ERR_FORM_ID_NOT_EXIST: number = 16501001;

export class WidgetRefreshService {
  static async refreshAllForms(): Promise<void> {
    const storage: StorageService = StorageService.getInstance();
    const formIds: Array<string> = storage.getFormIds();
    if (formIds.length === 0) {
      return;
    }
    const payload: WidgetCardPayload = storage.buildWidgetPayload();
    const binding: formBindingData.FormBindingData = formBindingData.createFormBindingData(payload);
    for (let i = 0; i < formIds.length; i++) {
      const id: string = formIds[i];
      try {
        await formProvider.updateForm(id, binding);
      } catch (err) {
        const bErr: BusinessError = err as BusinessError;
        hilog.warn(DOMAIN, TAG, 'updateForm %{public}s failed code=%{public}d', id, bErr.code ?? -1);
        if (bErr.code === ERR_FORM_ID_NOT_EXIST) {
          storage.removeFormId(id);
        }
      }
    }
  }
}
