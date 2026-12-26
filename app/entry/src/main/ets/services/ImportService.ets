import { common } from '@kit.AbilityKit';
import { taskpool } from '@kit.ArkTS';
import { zlib } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DocFileFormat, DocItem, RepoIndexMode, ResolvedLanguage } from '../models/Models';
import { copyUriWithLimitConcurrent, validateDirQuotaConcurrent } from './BackgroundTasks';
import {
  ArchiveQuota,
  BACKUP_ZIP_QUOTA,
  checkZipPreExtractSize,
  GITHUB_ZIP_QUOTA,
  LOCAL_ZIP_QUOTA
} from './BackupTransactionUtil';
import {
  ALL_SUPPORTED_SUFFIX_FILTER,
  detectFileFormat,
  extractDocTitle,
  extractMarkdownTags,
  inferExtensionFromMime,
  isIndexableForRepoMode
} from './FileFormatUtil';
import { L, Lf } from './I18n';
import { buildRemoteDocId } from './SecurityUtil';
import { StorageService } from './StorageService';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadImport';

export { ArchiveQuota, BACKUP_ZIP_QUOTA, GITHUB_ZIP_QUOTA, LOCAL_ZIP_QUOTA };

export const MAX_IMPORT_ZIP_BYTES: number = LOCAL_ZIP_QUOTA.maxZipBytes;
export const MAX_EXTRACT_TOTAL_BYTES: number = LOCAL_ZIP_QUOTA.maxTotalBytes;
export const MAX_EXTRACT_FILES: number = LOCAL_ZIP_QUOTA.maxFiles;
export const MAX_EXTRACT_DEPTH: number = LOCAL_ZIP_QUOTA.maxDepth;
export const MAX_SINGLE_FILE_BYTES: number = LOCAL_ZIP_QUOTA.maxSingleBytes;

const ALLOWED_IMG_EXTS: Array<string> = ['.png', '.jpg', '.jpeg', '.gif', '.webp', '.svg', '.bmp'];

export async function validateZipBeforeExtractAsync(
  zipPath: string,
  quota: ArchiveQuota = LOCAL_ZIP_QUOTA,
  lang?: ResolvedLanguage
): Promise<void> {
  let origSize: number = -1;
  try {
    origSize = await zlib.getOriginalSize(zipPath);
  } catch {
    throw new Error(L('压缩包格式无效或已损坏', lang));
  }
  const verdict: string = checkZipPreExtractSize(origSize, quota);
  if (verdict === 'total') {
    const totalMb: string = String(Math.round(quota.maxTotalBytes / (1024 * 1024)));
    throw new Error(Lf('压缩包解压总大小超过上限（{0} MB）', [totalMb], lang));
  }
  if (verdict === 'invalid') {
    throw new Error(L('压缩包格式无效或已损坏', lang));
  }
}

export async function validateExtractedDirQuotaAsync(
  rootDir: string,
  quota: ArchiveQuota = LOCAL_ZIP_QUOTA,
  lang?: ResolvedLanguage
): Promise<void> {
  let code: string = '';
  try {
    code = await taskpool.execute(
      validateDirQuotaConcurrent,
      rootDir,
      quota.maxFiles,
      quota.maxDepth,
      quota.maxSingleBytes,
      quota.maxTotalBytes
    ) as string;
  } catch {
    let fileCount: number = 0;
    let totalBytes: number = 0;
    const dirs: Array<string> = [rootDir];
    const depths: Array<number> = [0];
    while (dirs.length > 0 && code.length === 0) {
      const cur: string | undefined = dirs.pop();
      const depth: number = depths.pop() ?? 0;
      if (!cur) {
        continue;
      }
      if (depth > quota.maxDepth) {
        code = 'depth';
        break;
      }
      const names: Array<string> = fileIo.listFileSync(cur);
      for (let i = 0; i < names.length; i++) {
        const full: string = `${cur}/${names[i]}`;
        const st: fileIo.Stat = fileIo.statSync(full);
        if (st.isDirectory()) {
          if (depth + 1 > quota.maxDepth) {
            code = 'depth';
            break;
          }
          dirs.push(full);
          depths.push(depth + 1);
        } else {
          fileCount += 1;
          if (fileCount > quota.maxFiles) {
            code = 'files';
            break;
          }
          if (st.size > quota.maxSingleBytes) {
            code = 'single';
            break;
          }
          totalBytes += st.size;
          if (totalBytes > quota.maxTotalBytes) {
            code = 'total';
            break;
          }
        }
      }
    }
  }
  if (code === 'files') {
    throw new Error(Lf('压缩包内文件数量超过上限（最多 {0} 个）', [String(quota.maxFiles)], lang));
  }
  if (code === 'depth') {
    throw new Error(Lf('压缩包目录层级过深（最多 {0} 层）', [String(quota.maxDepth)], lang));
  }
  if (code === 'single') {
    const singleMb: string = String(Math.round(quota.maxSingleBytes / (1024 * 1024)));
    throw new Error(Lf('压缩包内存在超过 {0} MB 的单个文件', [singleMb], lang));
  }
  if (code === 'total') {
    const totalMb: string = String(Math.round(quota.maxTotalBytes / (1024 * 1024)));
    throw new Error(Lf('压缩包解压总大小超过上限（{0} MB）', [totalMb], lang));
  }
  if (code === 'io') {
    throw new Error(L('压缩包内容校验失败', lang));
  }
}

export interface ImportedFontInfo {
  fileName: string;
  displayName: string;
}

export function isMarkdownFileName(name: string): boolean {
  const lower: string = name.toLowerCase();
  return lower.endsWith('.md') || lower.endsWith('.markdown');
}

export function isAllowedAssetFileName(name: string): boolean {
  if (isMarkdownFileName(name)) {
    return true;
  }
  const lower: string = name.toLowerCase();
  for (let i = 0; i < ALLOWED_IMG_EXTS.length; i++) {
    if (lower.endsWith(ALLOWED_IMG_EXTS[i])) {
      return true;
    }
  }
  return false;
}

function decodeUriFileName(uri: string, fallback: string): string {
  const idx: number = uri.lastIndexOf('/');
  const rawName: string = idx >= 0 ? uri.slice(idx + 1) : fallback;
  try {
    return decodeURIComponent(rawName).replace(/[/\\:*?"<>|]/g, '_');
  } catch {
    return rawName.replace(/[/\\:*?"<>|]/g, '_');
  }
}

export function scanAndPrunePackageDir(
  currentDir: string,
  rootDir: string,
  relPrefix: string,
  sourceType: 'local' | 'github',
  repoId: string,
  outDocs: Array<DocItem>,
  indexMode: RepoIndexMode = 'all',
  maxDepth: number = MAX_EXTRACT_DEPTH
): void {
  const storage: StorageService = StorageService.getInstance();
  const dirStack: Array<string> = [currentDir];
  const prefixStack: Array<string> = [relPrefix];
  const depthStack: Array<number> = [0];

  while (dirStack.length > 0) {
    const curDir: string | undefined = dirStack.pop();
    const curPrefix: string = prefixStack.pop() ?? '';
    const depth: number = depthStack.pop() ?? 0;
    if (!curDir || depth > maxDepth) {
      continue;
    }
    let entries: Array<string> = [];
    try {
      entries = fileIo.listFileSync(curDir);
    } catch {
      continue;
    }
    for (let i = 0; i < entries.length; i++) {
      const name: string = entries[i];
      if (name === '__MACOSX' || name === '.git' || name.startsWith('._')) {
        const skipPath: string = `${curDir}/${name}`;
        try {
          const stSkip: fileIo.Stat = fileIo.statSync(skipPath);
          if (stSkip.isDirectory()) {
            storage.removeDirRecursive(skipPath);
          } else {
            fileIo.unlinkSync(skipPath);
          }
        } catch {
          // ignore
        }
        continue;
      }
      const fullPath: string = `${curDir}/${name}`;
      const relPath: string = curPrefix.length > 0 ? `${curPrefix}/${name}` : name;
      try {
        const st: fileIo.Stat = fileIo.statSync(fullPath);
        if (st.isDirectory()) {
          if (depth + 1 <= maxDepth) {
            dirStack.push(fullPath);
            prefixStack.push(relPath);
            depthStack.push(depth + 1);
          }
        } else if (isIndexableForRepoMode(name, indexMode)) {
          if (outDocs.length >= MAX_EXTRACT_FILES) {
            break;
          }
          const fmt: DocFileFormat = detectFileFormat(name) ?? 'md';
          let content: string | undefined = undefined;
          if ((fmt === 'md' || fmt === 'html' || fmt === 'svg') && st.size <= 512 * 1024) {
            try {
              content = StorageService.readFileTextSmart(fullPath);
            } catch {
              content = undefined;
            }
          }
          const title: string = extractDocTitle(fmt, name, content);
          const docId: string = sourceType === 'github'
            ? buildRemoteDocId('gh', repoId, relPath)
            : `zip_${Date.now()}_${outDocs.length}_${name.replace(/[^a-zA-Z0-9_]/g, '_')}`;
          outDocs.push({
            id: docId,
            title: title,
            fileName: name,
            relativePath: relPath,
            sourceType: sourceType,
            repoId: repoId,
            filePath: fullPath,
            baseDir: rootDir,
            fileSize: st.size,
            updatedAt: Date.now(),
            lastReadAt: 0,
            scrollProgress: 0,
            isFavorite: false,
            fileFormat: fmt,
            tags: (fmt === 'md' && content) ? extractMarkdownTags(content) : []
          });
        } else if (!isAllowedAssetFileName(name)) {
          fileIo.unlinkSync(fullPath);
        }
      } catch (err) {
        hilog.warn(DOMAIN, TAG, 'scan entry error %{public}s: %{public}s', fullPath, JSON.stringify(err));
      }
    }
  }
}

export class ImportService {
  static lastImportFailedCount: number = 0;

  private static copyUriToSandbox(uri: string, destPath: string, maxBytes: number = MAX_SINGLE_FILE_BYTES): number {
    const srcFile: fileIo.File = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
    const dstFile: fileIo.File = fileIo.openSync(destPath, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
    let totalBytes: number = 0;
    let exceeded: boolean = false;
    try {
      const buf: ArrayBuffer = new ArrayBuffer(65536);
      while (true) {
        const readLen: number = fileIo.readSync(srcFile.fd, buf);
        if (readLen <= 0) {
          break;
        }
        totalBytes += readLen;
        if (maxBytes > 0 && totalBytes > maxBytes) {
          exceeded = true;
          break;
        }
        fileIo.writeSync(dstFile.fd, buf, { length: readLen });
      }
    } finally {
      fileIo.closeSync(srcFile);
      fileIo.closeSync(dstFile);
    }
    if (exceeded) {
      try {
        if (fileIo.accessSync(destPath)) {
          fileIo.unlinkSync(destPath);
        }
      } catch {
        // ignore partial cleanup failure
      }
      throw new Error(L('文件体积超过导入上限'));
    }
    return totalBytes;
  }

  private static async copyUriToSandboxAsync(
    uri: string,
    destPath: string,
    maxBytes: number = MAX_SINGLE_FILE_BYTES
  ): Promise<number> {
    try {
      return await taskpool.execute(copyUriWithLimitConcurrent, uri, destPath, maxBytes) as number;
    } catch (err) {
      if (err instanceof Error && err.message === 'SIZE_LIMIT_EXCEEDED') {
        throw new Error(L('文件体积超过导入上限'));
      }
      return ImportService.copyUriToSandbox(uri, destPath, maxBytes);
    }
  }

  static async importSupportedFiles(context: common.UIAbilityContext): Promise<Array<DocItem>> {
    const storage: StorageService = StorageService.getInstance();
    const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 20;
    options.fileSuffixFilters = [
      `${L('全部支持文档 (.md,.svg,.pdf,.txt,.csv,.html,.json...)')}${ALL_SUPPORTED_SUFFIX_FILTER.slice(ALL_SUPPORTED_SUFFIX_FILTER.indexOf('|'))}`,
      `${L('SVG 矢量图 (.svg)')}|.svg`,
      `${L('PDF 文档 (.pdf)')}|.pdf`,
      'Markdown (.md, .markdown)|.md,.markdown',
      `${L('表格与网页 (.csv, .tsv, .html)')}|.csv,.tsv,.html,.htm`
    ];

    const uris: Array<string> = await docPicker.select(options);
    if (!uris || uris.length === 0) {
      return [];
    }

    ImportService.lastImportFailedCount = 0;
    const imported: Array<DocItem> = [];
    const ts: number = Date.now();
    for (let i = 0; i < uris.length; i++) {
      const uri: string = uris[i];
      const fileName: string = decodeUriFileName(uri, `doc_${i + 1}.md`);
      const detected: DocFileFormat | undefined = detectFileFormat(fileName);
      const finalName: string = detected !== undefined ? fileName : `${fileName}.txt`;
      const fmt: DocFileFormat = detected ?? 'txt';
      const docDir: string = `${storage.getLocalDocsDir()}/${fmt}_${ts}_${i}`;
      try {
        storage.ensureDir(docDir);
        const destPath: string = `${docDir}/${finalName}`;
        const size: number = await ImportService.copyUriToSandboxAsync(uri, destPath, MAX_SINGLE_FILE_BYTES);
        let content: string | undefined = undefined;
        if ((fmt === 'md' || fmt === 'html' || fmt === 'svg') && size <= 512 * 1024) {
          try {
            content = StorageService.readFileTextSmart(destPath);
          } catch {
            content = undefined;
          }
        }
        const title: string = extractDocTitle(fmt, finalName, content);
        imported.push({
          id: `local_${ts}_${i}`,
          title: title,
          fileName: finalName,
          relativePath: finalName,
          sourceType: 'local',
          repoId: '',
          filePath: destPath,
          baseDir: docDir,
          fileSize: size,
          updatedAt: ts,
          lastReadAt: 0,
          scrollProgress: 0,
          isFavorite: false,
          fileFormat: fmt
        });
      } catch (err) {
        ImportService.lastImportFailedCount += 1;
        hilog.warn(DOMAIN, TAG, 'importSupportedFiles failed %{public}s: %{public}s', uri, JSON.stringify(err));
        storage.removeDirRecursive(docDir);
      }
    }
    if (imported.length > 0) {
      storage.addLocalDocs(imported);
    }
    return imported;
  }

  static async importMarkdownFiles(context: common.UIAbilityContext): Promise<Array<DocItem>> {
    return await ImportService.importSupportedFiles(context);
  }

  static async importZipPackage(context: common.UIAbilityContext): Promise<Array<DocItem>> {
    const storage: StorageService = StorageService.getInstance();
    const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = [`${L('ZIP 文档包 (.zip)')}|.zip`];

    const uris: Array<string> = await docPicker.select(options);
    if (!uris || uris.length === 0) {
      return [];
    }

    const ts: number = Date.now();
    const tmpZip: string = `${storage.getTmpDir()}/import_${ts}.zip`;
    const extractDir: string = `${storage.getLocalDocsDir()}/zip_${ts}`;
    storage.ensureDir(storage.getTmpDir());
    storage.ensureDir(extractDir);

    try {
      await ImportService.copyUriToSandboxAsync(uris[0], tmpZip, LOCAL_ZIP_QUOTA.maxZipBytes);
      await validateZipBeforeExtractAsync(tmpZip, LOCAL_ZIP_QUOTA);
      await zlib.decompressFile(tmpZip, extractDir, {});
      await validateExtractedDirQuotaAsync(extractDir, LOCAL_ZIP_QUOTA);
      const imported: Array<DocItem> = [];
      scanAndPrunePackageDir(extractDir, extractDir, '', 'local', '', imported, 'all');
      if (imported.length > 0) {
        storage.addLocalDocs(imported);
      } else {
        storage.removeDirRecursive(extractDir);
      }
      return imported;
    } catch (err) {
      storage.removeDirRecursive(extractDir);
      if (err instanceof Error) {
        throw err;
      }
      throw new Error(L('ZIP 导入失败'));
    } finally {
      try {
        if (fileIo.accessSync(tmpZip)) {
          fileIo.unlinkSync(tmpZip);
        }
      } catch {
        // ignore cleanup failure
      }
    }
  }

  static async importExternalUriAsync(uri: string, mimeType?: string): Promise<DocItem | undefined> {
    if (!uri || uri.trim().length === 0) {
      return undefined;
    }
    const storage: StorageService = StorageService.getInstance();
    let docDir: string = '';
    try {
      const rawName: string = decodeUriFileName(uri, 'external_doc');
      let detected: DocFileFormat | undefined = detectFileFormat(rawName);
      let finalName: string = rawName;
      if (detected === undefined) {
        const inferredExt: string = inferExtensionFromMime(mimeType ?? '');
        finalName = `${rawName}${inferredExt}`;
        detected = detectFileFormat(finalName) ?? 'md';
      }
      const fmt: DocFileFormat = detected;
      const ts: number = Date.now();
      docDir = `${storage.getLocalDocsDir()}/ext_${ts}`;
      storage.ensureDir(docDir);
      const destPath: string = `${docDir}/${finalName}`;
      const size: number = await ImportService.copyUriToSandboxAsync(uri, destPath, MAX_SINGLE_FILE_BYTES);
      let content: string | undefined = undefined;
      if ((fmt === 'md' || fmt === 'html' || fmt === 'svg') && size <= 512 * 1024) {
        try {
          content = StorageService.readFileTextSmart(destPath);
        } catch {
          content = undefined;
        }
      }
      const title: string = extractDocTitle(fmt, finalName, content);
      const doc: DocItem = {
        id: `ext_${ts}`,
        title: title,
        fileName: finalName,
        relativePath: finalName,
        sourceType: 'local',
        repoId: '',
        filePath: destPath,
        baseDir: docDir,
        fileSize: size,
        updatedAt: ts,
        lastReadAt: ts,
        scrollProgress: 0,
        isFavorite: false,
        fileFormat: fmt,
        tags: (fmt === 'md' && content) ? extractMarkdownTags(content) : []
      };
      storage.addLocalDocs([doc]);
      return doc;
    } catch (err) {
      if (docDir.length > 0) {
        storage.removeDirRecursive(docDir);
      }
      hilog.warn(DOMAIN, TAG, 'importExternalUriAsync failed %{public}s: %{public}s', uri, JSON.stringify(err));
      return undefined;
    }
  }

  static importExternalUri(uri: string, mimeType?: string): DocItem | undefined {
    if (!uri || uri.trim().length === 0) {
      return undefined;
    }
    const storage: StorageService = StorageService.getInstance();
    try {
      const rawName: string = decodeUriFileName(uri, 'external_doc');
      let detected: DocFileFormat | undefined = detectFileFormat(rawName);
      let finalName: string = rawName;
      if (detected === undefined) {
        const inferredExt: string = inferExtensionFromMime(mimeType ?? '');
        finalName = `${rawName}${inferredExt}`;
        detected = detectFileFormat(finalName) ?? 'md';
      }
      const fmt: DocFileFormat = detected;
      const ts: number = Date.now();
      const docDir: string = `${storage.getLocalDocsDir()}/ext_${ts}`;
      storage.ensureDir(docDir);
      const destPath: string = `${docDir}/${finalName}`;
      const size: number = ImportService.copyUriToSandbox(uri, destPath);
      let content: string | undefined = undefined;
      if ((fmt === 'md' || fmt === 'html' || fmt === 'svg') && size <= 512 * 1024) {
        try {
          content = StorageService.readFileTextSmart(destPath);
        } catch {
          content = undefined;
        }
      }
      const title: string = extractDocTitle(fmt, finalName, content);
      const doc: DocItem = {
        id: `ext_${ts}`,
        title: title,
        fileName: finalName,
        relativePath: finalName,
        sourceType: 'local',
        repoId: '',
        filePath: destPath,
        baseDir: docDir,
        fileSize: size,
        updatedAt: ts,
        lastReadAt: ts,
        scrollProgress: 0,
        isFavorite: false,
        fileFormat: fmt,
        tags: (fmt === 'md' && content) ? extractMarkdownTags(content) : []
      };
      storage.addLocalDocs([doc]);
      return doc;
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'importExternalUri failed %{public}s: %{public}s', uri, JSON.stringify(err));
      return undefined;
    }
  }

  static async importCustomFont(context: common.UIAbilityContext): Promise<ImportedFontInfo | null> {
    const storage: StorageService = StorageService.getInstance();
    const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = [`${L('字体文件 (.ttf, .otf, .woff2)')}|.ttf,.otf,.woff2`];

    const uris: Array<string> = await docPicker.select(options);
    if (!uris || uris.length === 0) {
      return null;
    }
    const uri: string = uris[0];
    const rawName: string = decodeUriFileName(uri, `font_${Date.now()}.ttf`);
    const safeName: string = rawName.replace(/[^a-zA-Z0-9._\u4e00-\u9fa5-]/g, '_');
    const finalName: string = /\.(ttf|otf|woff2)$/i.test(safeName) ? safeName : `${safeName}.ttf`;
    storage.ensureDir(storage.getFontsDir());
    const destPath: string = `${storage.getFontsDir()}/${finalName}`;
    await ImportService.copyUriToSandboxAsync(uri, destPath, MAX_SINGLE_FILE_BYTES);
    const displayName: string = finalName.replace(/\.(ttf|otf|woff2)$/i, '');
    return {
      fileName: finalName,
      displayName: displayName
    };
  }

  static async importPhotoToDocDir(docBaseDir: string): Promise<string> {
    const photoPicker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
    const opts: photoAccessHelper.PhotoSelectOptions = {
      MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
      maxSelectNumber: 1
    };
    const res: photoAccessHelper.PhotoSelectResult = await photoPicker.select(opts);
    if (!res || !res.photoUris || res.photoUris.length === 0) {
      return '';
    }
    const storage: StorageService = StorageService.getInstance();
    const imagesDir: string = `${docBaseDir}/images`;
    storage.ensureDir(imagesDir);
    const imgFileName: string = `img_${Date.now()}.jpg`;
    const destPath: string = `${imagesDir}/${imgFileName}`;
    await ImportService.copyUriToSandboxAsync(res.photoUris[0], destPath, MAX_SINGLE_FILE_BYTES);
    return `images/${imgFileName}`;
  }
}
