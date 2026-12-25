import { hilog } from '@kit.PerformanceAnalysisKit';
import { userAuth } from '@kit.UserAuthenticationKit';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadLock';

export class AppLockService {
  static getSupportedAuthTypes(): Array<userAuth.UserAuthType> {
    const candidates: Array<userAuth.UserAuthType> = [
      userAuth.UserAuthType.FACE,
      userAuth.UserAuthType.FINGERPRINT,
      userAuth.UserAuthType.PIN
    ];
    const supported: Array<userAuth.UserAuthType> = [];
    for (let i = 0; i < candidates.length; i++) {
      const authType: userAuth.UserAuthType = candidates[i];
      try {
        userAuth.getAvailableStatus(authType, userAuth.AuthTrustLevel.ATL2);
        supported.push(authType);
      } catch {
        // unsupported or not enrolled on this device
      }
    }
    return supported;
  }

  static isAuthAvailable(): boolean {
    return AppLockService.getSupportedAuthTypes().length > 0;
  }

  static authenticate(title: string): Promise<boolean> {
    const supported: Array<userAuth.UserAuthType> = AppLockService.getSupportedAuthTypes();
    if (supported.length === 0) {
      return Promise.resolve(false);
    }
    return new Promise<boolean>((resolve) => {
      let settled: boolean = false;
      const finish = (ok: boolean, instance?: userAuth.UserAuthInstance): void => {
        if (settled) {
          return;
        }
        settled = true;
        if (instance) {
          try {
            instance.off('result');
          } catch {
            // ignore unsubscribe error
          }
        }
        resolve(ok);
      };

      try {
        const challenge: Uint8Array = new Uint8Array(16);
        for (let i = 0; i < 16; i++) {
          challenge[i] = Math.floor(Math.random() * 256);
        }
        const authParam: userAuth.AuthParam = {
          challenge: challenge,
          authType: supported,
          authTrustLevel: userAuth.AuthTrustLevel.ATL2
        };
        const widgetParam: userAuth.WidgetParam = {
          title: title
        };
        const instance: userAuth.UserAuthInstance = userAuth.getUserAuthInstance(authParam, widgetParam);
        const callback: userAuth.IAuthCallback = {
          onResult: (res: userAuth.UserAuthResult): void => {
            const ok: boolean = res.result === userAuth.UserAuthResultCode.SUCCESS;
            hilog.info(DOMAIN, TAG, 'userAuth result=%{public}d ok=%{public}s', res.result, ok ? 'true' : 'false');
            finish(ok, instance);
          }
        };
        instance.on('result', callback);
        instance.start();
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'userAuth start failed: %{public}s', JSON.stringify(err));
        finish(false);
      }
    });
  }
}
