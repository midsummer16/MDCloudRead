import { common } from '@kit.AbilityKit';
import { util } from '@kit.ArkTS';
import { i18n } from '@kit.LocalizationKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { AppLanguageMode, ResolvedLanguage } from '../models/Models';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadI18n';

export interface LanguageOption {
  code: AppLanguageMode;
  nativeLabel: string;
}

export const LANGUAGE_OPTIONS: Array<LanguageOption> = [
  { code: 'zh-Hans', nativeLabel: '简体中文' },
  { code: 'zh-Hant', nativeLabel: '繁體中文' },
  { code: 'en', nativeLabel: 'English' },
  { code: 'ja', nativeLabel: '日本語' },
  { code: 'ko', nativeLabel: '한국어' },
  { code: 'ar', nativeLabel: 'العربية' },
  { code: 'de', nativeLabel: 'Deutsch' },
  { code: 'it', nativeLabel: 'Italiano' },
  { code: 'fr', nativeLabel: 'Français' }
];

const NATIVE_NAMES: Record<string, string> = {
  'zh-Hans': '简体中文',
  'zh-Hant': '繁體中文',
  'en': 'English',
  'ja': '日本語',
  'ko': '한국어',
  'ar': 'العربية',
  'de': 'Deutsch',
  'it': 'Italiano',
  'fr': 'Français'
};

const SYSTEM_LOCALE_TAGS: Record<string, string> = {
  'zh-Hans': 'zh-Hans',
  'zh-Hant': 'zh-Hant',
  'en': 'en-Latn-US',
  'ja': 'ja-JP',
  'ko': 'ko-KR',
  'ar': 'ar-EG',
  'de': 'de-DE',
  'it': 'it-IT',
  'fr': 'fr-FR'
};

export const READER_I18N_KEYS: Array<string> = [
  '... 其余 {0} 项已省略',
  'Mermaid 图表',
  'SVG 内容为空或解析失败',
  'SVG 源码',
  'SVG 解析失败：{0}',
  'SVG 转光栅图像失败',
  'XML 解析失败',
  '{0} / {1} 行 · {2} 列',
  '{0} 元素',
  '{0} 行',
  '保留原样式',
  '全屏缩放',
  '全屏表格',
  '全屏预览',
  '全展开',
  '全收起',
  '关闭',
  '写批注',
  '列 {0}',
  '加载更多 (+500 行，剩余 {0} 行)',
  '原源码',
  '双指无损缩放 · 单指拖动平移 · 双击放大 / 复位',
  '取消换行',
  '图形预览',
  '复位',
  '复制',
  '复制全文',
  '复制源码',
  '展开全部 {0} 行',
  '已复制',
  '折叠树',
  '提示 · TIP',
  '收起代码',
  '文档元数据',
  '格式化',
  '注意 · CAUTION',
  '深灰',
  '点击展开详情',
  '离线安全模式 · 已禁用脚本',
  '章节 {0}',
  '等宽行号',
  '筛选表格行关键字...',
  '纯白',
  '纯黑',
  '绘制 PNG 失败: {0}',
  '自动换行',
  '自适应尺寸',
  '表格全屏预览',
  '警告 · WARNING',
  '说明 · NOTE',
  '返回正文',
  '适应',
  '透明棋盘格',
  '重置排序',
  '重要 · IMPORTANT',
  '长文排版',
  '阅读位置',
  '阅读排版',
  '非有效 SVG 根节点',
  '高亮',
  '（空文本）',
  '（空文档）',
  '（空网页）',
  '（空表格）'
];

let activeLang: ResolvedLanguage = 'zh-Hans';
let activeDict: Record<string, string> = {};

export function resolveSystemLanguage(rawLocale?: string): ResolvedLanguage {
  let raw: string = rawLocale ?? '';
  if (raw.length === 0) {
    try {
      raw = i18n.System.getSystemLanguage();
    } catch {
      raw = 'zh-Hans';
    }
  }
  const norm: string = raw.toLowerCase().replace(/_/g, '-');
  if (norm.startsWith('zh')) {
    if (norm.indexOf('hant') >= 0 || norm.indexOf('-tw') >= 0 || norm.indexOf('-hk') >= 0 || norm.indexOf('-mo') >= 0) {
      return 'zh-Hant';
    }
    return 'zh-Hans';
  }
  if (norm.startsWith('ja')) {
    return 'ja';
  }
  if (norm.startsWith('ko')) {
    return 'ko';
  }
  if (norm.startsWith('ar')) {
    return 'ar';
  }
  if (norm.startsWith('de')) {
    return 'de';
  }
  if (norm.startsWith('it')) {
    return 'it';
  }
  if (norm.startsWith('fr')) {
    return 'fr';
  }
  return 'en';
}

export function resolveLanguageMode(mode: AppLanguageMode | undefined, sysLocale?: string): ResolvedLanguage {
  if (!mode || mode === 'system') {
    return resolveSystemLanguage(sysLocale);
  }
  return mode;
}

export function toSystemLocaleTag(lang: ResolvedLanguage): string {
  return SYSTEM_LOCALE_TAGS[lang] ?? 'en-Latn-US';
}

export function getLanguageNativeName(lang: ResolvedLanguage): string {
  return NATIVE_NAMES[lang] ?? 'English';
}

export function getCurrentLang(): ResolvedLanguage {
  return activeLang;
}

export function isRtlLang(lang?: ResolvedLanguage): boolean {
  return (lang ?? activeLang) === 'ar';
}

function loadDictSync(context: common.Context, lang: ResolvedLanguage): Record<string, string> {
  if (lang === 'zh-Hans') {
    return {};
  }
  try {
    const bytes: Uint8Array = context.resourceManager.getRawFileContentSync(`i18n/${lang}.json`);
    const decoder: util.TextDecoder = util.TextDecoder.create('utf-8');
    const jsonText: string = decoder.decodeToString(bytes);
    const parsed: Record<string, string> = JSON.parse(jsonText) as Record<string, string>;
    return parsed ?? {};
  } catch (err) {
    hilog.warn(DOMAIN, TAG, 'loadDictSync failed for %{public}s: %{public}s', lang, JSON.stringify(err));
    return {};
  }
}

export function initI18n(context: common.Context, mode?: AppLanguageMode, sysLocale?: string): ResolvedLanguage {
  const resolved: ResolvedLanguage = resolveLanguageMode(mode, sysLocale);
  if (resolved !== activeLang || (resolved !== 'zh-Hans' && Object.keys(activeDict).length === 0)) {
    activeDict = loadDictSync(context, resolved);
    activeLang = resolved;
  }
  AppStorage.setOrCreate('appLang', resolved);
  AppStorage.setOrCreate('isRtl', resolved === 'ar');
  return resolved;
}

export function applyAppLanguage(
  context: common.UIAbilityContext,
  mode: AppLanguageMode,
  updateRuntimeSystemLocale: boolean
): ResolvedLanguage {
  const resolved: ResolvedLanguage = initI18n(context, mode);
  const preferredTag: string = mode === 'system' ? 'default' : toSystemLocaleTag(resolved);
  try {
    i18n.System.setAppPreferredLanguage(preferredTag);
  } catch (err) {
    hilog.warn(DOMAIN, TAG, 'setAppPreferredLanguage failed tag=%{public}s: %{public}s', preferredTag, JSON.stringify(err));
  }
  if (updateRuntimeSystemLocale) {
    try {
      const targetSys: string = mode === 'system' ? i18n.System.getSystemLanguage() : toSystemLocaleTag(resolved);
      context.getApplicationContext().setLanguage(targetSys);
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'setLanguage failed: %{public}s', JSON.stringify(err));
    }
  }
  return resolved;
}

export function getReaderI18nPayload(readerKeys?: Array<string>): Record<string, string> {
  const keys: Array<string> = readerKeys ?? READER_I18N_KEYS;
  const out: Record<string, string> = {};
  for (let i = 0; i < keys.length; i++) {
    const k: string = keys[i];
    out[k] = activeDict[k] ?? k;
  }
  return out;
}

export function L(key: string, lang?: ResolvedLanguage): string {
  if (lang && lang === 'zh-Hans' && activeLang === 'zh-Hans') {
    return key;
  }
  const translated: string | undefined = activeDict[key];
  return (translated !== undefined && translated.length > 0) ? translated : key;
}

export function Lf(key: string, args: Array<string>, lang?: ResolvedLanguage): string {
  let text: string = L(key, lang);
  for (let i = 0; i < args.length; i++) {
    text = text.replace(`{${i}}`, args[i]);
  }
  return text;
}
