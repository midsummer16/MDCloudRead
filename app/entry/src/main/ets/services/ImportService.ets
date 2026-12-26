import { common } from '@kit.AbilityKit';
import { zlib } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DocFileFormat, DocItem, RepoIndexMode } from '../models/Models';
import {
  ALL_SUPPORTED_SUFFIX_FILTER,
  detectFileFormat,
  extractDocTitle,
  extractMarkdownTags,
  inferExtensionFromMime,
  isIndexableForRepoMode
} from './FileFormatUtil';
import { L } from './I18n';
import { buildRemoteDocId } from './SecurityUtil';
import { StorageService } from './StorageService';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadImport';

const ALLOWED_IMG_EXTS: Array<string> = ['.png', '.jpg', '.jpeg', '.gif', '.webp', '.svg', '.bmp'];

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
  indexMode: RepoIndexMode = 'all'
): void {
  const storage: StorageService = StorageService.getInstance();
  let entries: Array<string> = [];
  try {
    entries = fileIo.listFileSync(currentDir);
  } catch {
    return;
  }
  for (let i = 0; i < entries.length; i++) {
    const name: string = entries[i];
    if (name === '__MACOSX' || name === '.git' || name.startsWith('._')) {
      const skipPath: string = `${currentDir}/${name}`;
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
    const fullPath: string = `${currentDir}/${name}`;
    const relPath: string = relPrefix.length > 0 ? `${relPrefix}/${name}` : name;
    try {
      const st: fileIo.Stat = fileIo.statSync(fullPath);
      if (st.isDirectory()) {
        scanAndPrunePackageDir(fullPath, rootDir, relPath, sourceType, repoId, outDocs, indexMode);
      } else if (isIndexableForRepoMode(name, indexMode)) {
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

export class ImportService {
  static lastImportFailedCount: number = 0;

  private static copyUriToSandbox(uri: string, destPath: string): number {
    const srcFile: fileIo.File = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
    const dstFile: fileIo.File = fileIo.openSync(destPath, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
    let totalBytes: number = 0;
    try {
      const buf: ArrayBuffer = new ArrayBuffer(65536);
      while (true) {
        const readLen: number = fileIo.readSync(srcFile.fd, buf);
        if (readLen <= 0) {
          break;
        }
        fileIo.writeSync(dstFile.fd, buf, { length: readLen });
        totalBytes += readLen;
      }
    } finally {
      fileIo.closeSync(srcFile);
      fileIo.closeSync(dstFile);
    }
    return totalBytes;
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
      ImportService.copyUriToSandbox(uris[0], tmpZip);
      await zlib.decompressFile(tmpZip, extractDir, {});
      const imported: Array<DocItem> = [];
      scanAndPrunePackageDir(extractDir, extractDir, '', 'local', '', imported, 'all');
      if (imported.length > 0) {
        storage.addLocalDocs(imported);
      } else {
        storage.removeDirRecursive(extractDir);
      }
      return imported;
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
    ImportService.copyUriToSandbox(uri, destPath);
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
    ImportService.copyUriToSandbox(res.photoUris[0], destPath);
    return `images/${imgFileName}`;
  }
}
