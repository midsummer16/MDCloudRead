export type DocSourceType = 'builtin' | 'local' | 'github' | 'webdav';

export type GitProviderType = 'github' | 'gitee' | 'gitlab' | 'gitea';

export type DocFileFormat = 'md' | 'svg' | 'pdf' | 'code' | 'txt' | 'csv' | 'html';

export type AnnotationColor = 'yellow' | 'green' | 'blue' | 'pink';

export type RepoIndexMode = 'docs' | 'all';

export type ThemeModeSetting = 'system' | 'light' | 'dark';

export type ReaderThemeMode = 'auto' | 'paper' | 'green' | 'oled';

export type OrientationModeSetting = 'sensor' | 'system' | 'portrait';

export type AppLanguageMode = 'system' | 'zh-Hans' | 'zh-Hant' | 'en' | 'ja' | 'ko' | 'ar' | 'de' | 'it' | 'fr';

export type ResolvedLanguage = 'zh-Hans' | 'zh-Hant' | 'en' | 'ja' | 'ko' | 'ar' | 'de' | 'it' | 'fr';

export interface DocItem {
  id: string;
  title: string;
  fileName: string;
  relativePath: string;
  sourceType: DocSourceType;
  repoId: string;
  filePath: string;
  baseDir: string;
  fileSize: number;
  updatedAt: number;
  lastReadAt: number;
  scrollProgress: number;
  isFavorite: boolean;
  fileFormat?: DocFileFormat;
  webdavId?: string;
  remoteHref?: string;
  remoteEtag?: string;
  localModified?: boolean;
  tags?: Array<string>;
  folderId?: string;
}

export interface RepoConfig {
  id: string;
  name: string;
  owner: string;
  repo: string;
  branch: string;
  subPath: string;
  isPrivate: boolean;
  mirrorPrefix: string;
  autoSync: boolean;
  syncIntervalMinutes: number;
  wifiOnly: boolean;
  lastCommitSha: string;
  lastEtag: string;
  lastSyncAt: number;
  docCount: number;
  hasUnreadUpdate: boolean;
  lastError: string;
  indexMode?: RepoIndexMode;
  provider?: GitProviderType;
  baseUrl?: string;
}

export interface WebDavConfig {
  id: string;
  name: string;
  serverUrl: string;
  remotePath: string;
  username: string;
  autoSync: boolean;
  syncIntervalMinutes: number;
  wifiOnly: boolean;
  indexMode?: RepoIndexMode;
  lastSyncAt: number;
  docCount: number;
  hasUnreadUpdate: boolean;
  lastError: string;
}

export interface ReaderSettings {
  themeMode: ThemeModeSetting;
  readerTheme: ReaderThemeMode;
  fontSize: number;
  lineHeight: number;
  marginX: number;
  globalWifiOnly: boolean;
  defaultMirrorPrefix: string;
  keepScreenOn: boolean;
  orientationMode: OrientationModeSetting;
  customFontFile?: string;
  customFontName?: string;
  codeLineNumbers?: boolean;
  codeAutoCollapse?: boolean;
  panguSpacing?: boolean;
  appLockEnabled?: boolean;
  languageMode?: AppLanguageMode;
}

export interface TocItem {
  id: string;
  level: number;
  text: string;
}

export interface PdfBookmarkItem {
  title: string;
  pageIndex: number;
  level: number;
}

export interface DocBookmark {
  id: string;
  docId: string;
  label: string;
  excerpt: string;
  scrollRatio: number;
  pageIndex?: number;
  headingId?: string;
  createdAt: number;
}

export interface DocAnnotation {
  id: string;
  docId: string;
  quote: string;
  prefix: string;
  suffix: string;
  note: string;
  color: AnnotationColor;
  createdAt: number;
}

export interface ShelfFolder {
  id: string;
  name: string;
  createdAt: number;
}

export interface RepoTreeNode {
  name: string;
  path: string;
  isDir: boolean;
  doc?: DocItem;
  childCount: number;
}

export interface ReaderNavParam {
  docId: string;
  initialSearchKeyword?: string;
  openInEditMode?: boolean;
  initialAnchor?: string;
}

export interface DocStats {
  charCount: number;
  wordCount: number;
  readMinutes: number;
  headingCount: number;
}

export interface FullTextSearchHit {
  doc: DocItem;
  snippet: string;
  matchCount: number;
}

export interface RepoNavParam {
  repoId?: string;
  webdavId?: string;
}

export interface SyncResult {
  success: boolean;
  updated: boolean;
  docCount: number;
  message: string;
}

export interface StorageStats {
  docCount: number;
  repoCount: number;
  totalBytes: number;
  tmpBytes: number;
}

export interface ParsedGitHubRepo {
  owner: string;
  repo: string;
  provider?: GitProviderType;
  baseUrl?: string;
}

export interface WidgetCardPayload {
  count: number;
  item0Id: string;
  item0Title: string;
  item0Meta: string;
  item1Id: string;
  item1Title: string;
  item1Meta: string;
  item2Id: string;
  item2Title: string;
  item2Meta: string;
  appTitle?: string;
  newBtn?: string;
  emptyTitle?: string;
  emptyDesc?: string;
  isRtl?: boolean;
}
