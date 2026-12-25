import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { L } from './I18n';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadToken';
const ALIAS_PREFIX: string = 'cloudread_pat_';
const WEBDAV_ALIAS_PREFIX: string = 'cloudread_dav_';

function strToUint8(value: string): Uint8Array {
  const encoder: util.TextEncoder = new util.TextEncoder();
  return encoder.encodeInto(value);
}

function uint8ToStr(bytes: Uint8Array): string {
  const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  return decoder.decodeToString(bytes);
}

export class TokenVaultService {
  static async saveSecret(alias: string, secret: string): Promise<void> {
    const trimmed: string = secret.trim();
    if (trimmed.length === 0) {
      await TokenVaultService.removeSecret(alias);
      return;
    }
    const attr: asset.AssetMap = new Map();
    attr.set(asset.Tag.ALIAS, strToUint8(alias));
    attr.set(asset.Tag.SECRET, strToUint8(trimmed));
    attr.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_UNLOCKED);
    attr.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    try {
      await asset.add(attr);
      hilog.info(DOMAIN, TAG, 'Saved secret alias=%{public}s', alias);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to save secret alias=%{public}s: %{public}s', alias, JSON.stringify(err));
      throw new Error(L('保存安全凭据失败'));
    }
  }

  static async getSecret(alias: string): Promise<string> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, strToUint8(alias));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    try {
      const res: Array<asset.AssetMap> = await asset.query(query);
      if (res.length === 0) {
        return '';
      }
      const secretVal: asset.Value | undefined = res[0].get(asset.Tag.SECRET);
      if (secretVal instanceof Uint8Array) {
        return uint8ToStr(secretVal);
      }
      return '';
    } catch {
      return '';
    }
  }

  static async removeSecret(alias: string): Promise<void> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, strToUint8(alias));
    try {
      await asset.remove(query);
    } catch {
      // Ignore not-found when removing secret
    }
  }

  static async saveToken(repoId: string, token: string): Promise<void> {
    await TokenVaultService.saveSecret(ALIAS_PREFIX + repoId, token);
  }

  static async getToken(repoId: string): Promise<string> {
    return await TokenVaultService.getSecret(ALIAS_PREFIX + repoId);
  }

  static async removeToken(repoId: string): Promise<void> {
    await TokenVaultService.removeSecret(ALIAS_PREFIX + repoId);
  }

  static async saveWebDavPassword(webdavId: string, password: string): Promise<void> {
    await TokenVaultService.saveSecret(WEBDAV_ALIAS_PREFIX + webdavId, password);
  }

  static async getWebDavPassword(webdavId: string): Promise<string> {
    return await TokenVaultService.getSecret(WEBDAV_ALIAS_PREFIX + webdavId);
  }

  static async removeWebDavPassword(webdavId: string): Promise<void> {
    await TokenVaultService.removeSecret(WEBDAV_ALIAS_PREFIX + webdavId);
  }
}
