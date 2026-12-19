import { asset } from '@kit.AssetStoreKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadToken';
const ALIAS_PREFIX: string = 'cloudread_pat_';

function strToUint8(value: string): Uint8Array {
  const encoder: util.TextEncoder = new util.TextEncoder();
  return encoder.encodeInto(value);
}

function uint8ToStr(bytes: Uint8Array): string {
  const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  return decoder.decodeToString(bytes);
}

export class TokenVaultService {
  static async saveToken(repoId: string, token: string): Promise<void> {
    const trimmed: string = token.trim();
    if (trimmed.length === 0) {
      await TokenVaultService.removeToken(repoId);
      return;
    }
    const attr: asset.AssetMap = new Map();
    attr.set(asset.Tag.ALIAS, strToUint8(ALIAS_PREFIX + repoId));
    attr.set(asset.Tag.SECRET, strToUint8(trimmed));
    attr.set(asset.Tag.ACCESSIBILITY, asset.Accessibility.DEVICE_UNLOCKED);
    attr.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    try {
      await asset.add(attr);
      hilog.info(DOMAIN, TAG, 'Saved PAT token for repo %{public}s', repoId);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to save PAT token: %{public}s', JSON.stringify(err));
      throw new Error('保存 GitHub Token 失败');
    }
  }

  static async getToken(repoId: string): Promise<string> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, strToUint8(ALIAS_PREFIX + repoId));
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

  static async removeToken(repoId: string): Promise<void> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, strToUint8(ALIAS_PREFIX + repoId));
    try {
      await asset.remove(query);
    } catch {
      // Ignore not-found when removing token
    }
  }
}
