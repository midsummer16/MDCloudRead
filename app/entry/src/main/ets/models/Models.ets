export type DocSourceType = 'builtin' | 'local' | 'github';

export type DocFileFormat = 'md' | 'svg' | 'pdf' | 'code' | 'txt' | 'csv' | 'html';

export type RepoIndexMode = 'docs' | 'all';

export type ThemeModeSetting = 'system' | 'light' | 'dark';

export type ReaderThemeMode = 'auto' | 'paper';

export type OrientationModeSetting = 'sensor' | 'system' | 'portrait';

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
  repoId: string;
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
}
