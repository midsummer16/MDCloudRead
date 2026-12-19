import { common } from '@kit.AbilityKit';
import { zlib } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DocItem } from '../models/Models';
import { StorageService } from './StorageService';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadImport';

const ALLOWED_IMG_EXTS: Array<string> = ['.png', '.jpg', '.jpeg', '.gif', '.webp', '.svg', '.bmp'];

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
  outDocs: Array<DocItem>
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
        scanAndPrunePackageDir(fullPath, rootDir, relPath, sourceType, repoId, outDocs);
      } else if (isMarkdownFileName(name)) {
        const content: string = fileIo.readTextSync(fullPath);
        const title: string = storage.extractMarkdownTitle(content, name);
        const docId: string = sourceType === 'github'
          ? `gh_${repoId}_${relPath.replace(/[^a-zA-Z0-9_]/g, '_')}`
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
          isFavorite: false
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

  static async importMarkdownFiles(context: common.UIAbilityContext): Promise<Array<DocItem>> {
    const storage: StorageService = StorageService.getInstance();
    const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 20;
    options.fileSuffixFilters = ['Markdown (.md, .markdown)|.md,.markdown'];

    const uris: Array<string> = await docPicker.select(options);
    if (!uris || uris.length === 0) {
      return [];
    }

    const imported: Array<DocItem> = [];
    const ts: number = Date.now();
    for (let i = 0; i < uris.length; i++) {
      const uri: string = uris[i];
      const fileName: string = decodeUriFileName(uri, `doc_${i + 1}.md`);
      const finalName: string = isMarkdownFileName(fileName) ? fileName : `${fileName}.md`;
      const docDir: string = `${storage.getLocalDocsDir()}/md_${ts}_${i}`;
      storage.ensureDir(docDir);
      const destPath: string = `${docDir}/${finalName}`;
      const size: number = ImportService.copyUriToSandbox(uri, destPath);
      const content: string = fileIo.readTextSync(destPath);
      const title: string = storage.extractMarkdownTitle(content, finalName);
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
        isFavorite: false
      });
    }
    storage.addLocalDocs(imported);
    return imported;
  }

  static async importZipPackage(context: common.UIAbilityContext): Promise<Array<DocItem>> {
    const storage: StorageService = StorageService.getInstance();
    const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = ['ZIP 文档包 (.zip)|.zip'];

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
      scanAndPrunePackageDir(extractDir, extractDir, '', 'local', '', imported);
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

  static importExternalUri(uri: string): DocItem | undefined {
    if (!uri || uri.trim().length === 0) {
      return undefined;
    }
    const storage: StorageService = StorageService.getInstance();
    try {
      const fileName: string = decodeUriFileName(uri, 'external_doc.md');
      const finalName: string = isMarkdownFileName(fileName) ? fileName : `${fileName}.md`;
      const ts: number = Date.now();
      const docDir: string = `${storage.getLocalDocsDir()}/ext_${ts}`;
      storage.ensureDir(docDir);
      const destPath: string = `${docDir}/${finalName}`;
      const size: number = ImportService.copyUriToSandbox(uri, destPath);
      const content: string = fileIo.readTextSync(destPath);
      const title: string = storage.extractMarkdownTitle(content, finalName);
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
        isFavorite: false
      };
      storage.addLocalDocs([doc]);
      return doc;
    } catch (err) {
      hilog.warn(DOMAIN, TAG, 'importExternalUri failed %{public}s: %{public}s', uri, JSON.stringify(err));
      return undefined;
    }
  }
}
