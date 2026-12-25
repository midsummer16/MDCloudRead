import { common } from '@kit.AbilityKit';
import { zlib } from '@kit.BasicServicesKit';
import { fileIo, picker } from '@kit.CoreFileKit';
import { DocAnnotation, DocBookmark, DocItem, ReaderSettings, RepoConfig, ShelfFolder, WebDavConfig } from '../models/Models';
import { L, Lf } from './I18n';
import { StorageService } from './StorageService';

interface BackupManifest {
  schemaVersion: number;
  appVersion: string;
  exportedAt: number;
  docs: Array<DocItem>;
  repos: Array<RepoConfig>;
  webdavs: Array<WebDavConfig>;
  bookmarks?: Array<DocBookmark>;
  annotations?: Array<DocAnnotation>;
  folders?: Array<ShelfFolder>;
  settings: ReaderSettings;
}

function copyDirRecursive(srcDir: string, dstDir: string, storage: StorageService): void {
  if (!fileIo.accessSync(srcDir)) {
    return;
  }
  storage.ensureDir(dstDir);
  let names: Array<string> = [];
  try {
    names = fileIo.listFileSync(srcDir);
  } catch {
    return;
  }
  for (let i = 0; i < names.length; i++) {
    const name: string = names[i];
    const srcPath: string = `${srcDir}/${name}`;
    const dstPath: string = `${dstDir}/${name}`;
    try {
      const st: fileIo.Stat = fileIo.statSync(srcPath);
      if (st.isDirectory()) {
        copyDirRecursive(srcPath, dstPath, storage);
      } else {
        fileIo.copyFileSync(srcPath, dstPath);
      }
    } catch {
      // skip unreadable file
    }
  }
}

function toRelUnderLocalDocs(absPath: string, localDocsDir: string): string {
  const prefix: string = localDocsDir.endsWith('/') ? localDocsDir : `${localDocsDir}/`;
  if (absPath.startsWith(prefix)) {
    return absPath.slice(prefix.length);
  }
  return '';
}

function writeBufferToUri(uri: string, filePath: string): void {
  const srcFile: fileIo.File = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
  const dstFile: fileIo.File = fileIo.openSync(
    uri,
    fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
  );
  try {
    const buf: ArrayBuffer = new ArrayBuffer(65536);
    while (true) {
      const n: number = fileIo.readSync(srcFile.fd, buf);
      if (n <= 0) {
        break;
      }
      fileIo.writeSync(dstFile.fd, buf, { length: n });
    }
  } finally {
    fileIo.closeSync(srcFile);
    fileIo.closeSync(dstFile);
  }
}

function copyUriToFile(uri: string, destPath: string): void {
  const srcFile: fileIo.File = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
  const dstFile: fileIo.File = fileIo.openSync(
    destPath,
    fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC
  );
  try {
    const buf: ArrayBuffer = new ArrayBuffer(65536);
    while (true) {
      const n: number = fileIo.readSync(srcFile.fd, buf);
      if (n <= 0) {
        break;
      }
      fileIo.writeSync(dstFile.fd, buf, { length: n });
    }
  } finally {
    fileIo.closeSync(srcFile);
    fileIo.closeSync(dstFile);
  }
}

export class BackupService {
  static async exportFullBackup(context: common.UIAbilityContext): Promise<boolean> {
    const storage: StorageService = StorageService.getInstance();
    const ts: number = Date.now();
    const stageDir: string = `${storage.getTmpDir()}/backup_stage_${ts}`;
    const tmpZip: string = `${storage.getTmpDir()}/backup_${ts}.zip`;
    storage.ensureDir(storage.getTmpDir());
    storage.ensureDir(stageDir);

    try {
      const localDocsDir: string = storage.getLocalDocsDir();
      const localDocs: Array<DocItem> = storage.getLocalDocs().map((d: DocItem): DocItem => {
        const relFile: string = toRelUnderLocalDocs(d.filePath, localDocsDir);
        const relBase: string = toRelUnderLocalDocs(d.baseDir, localDocsDir);
        const copy: DocItem = {
          id: d.id,
          title: d.title,
          fileName: d.fileName,
          relativePath: d.relativePath,
          sourceType: d.sourceType,
          repoId: d.repoId,
          filePath: relFile.length > 0 ? relFile : d.fileName,
          baseDir: relBase,
          fileSize: d.fileSize,
          updatedAt: d.updatedAt,
          lastReadAt: d.lastReadAt,
          scrollProgress: d.scrollProgress,
          isFavorite: d.isFavorite,
          fileFormat: d.fileFormat,
          tags: d.tags,
          folderId: d.folderId
        };
        return copy;
      });

      const manifest: BackupManifest = {
        schemaVersion: 3,
        appVersion: '1.9.5',
        exportedAt: ts,
        docs: localDocs,
        repos: storage.getRepos(),
        webdavs: storage.getWebDavConfigs(),
        bookmarks: storage.getBookmarks(),
        annotations: storage.getAnnotations(),
        folders: storage.getFolders(),
        settings: storage.getSettings()
      };
      storage.writeTextFile(`${stageDir}/manifest.json`, JSON.stringify(manifest));
      copyDirRecursive(localDocsDir, `${stageDir}/local_docs`, storage);
      copyDirRecursive(storage.getFontsDir(), `${stageDir}/fonts`, storage);

      await zlib.compressFile(stageDir, tmpZip, {});

      const now: Date = new Date();
      const stamp: string = `${now.getFullYear()}${String(now.getMonth() + 1).padStart(2, '0')}${String(now.getDate()).padStart(2, '0')}`;
      const savePicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      options.newFileNames = [`MDCloudRead_Backup_${stamp}.zip`];
      options.fileSuffixChoices = [`${L('ZIP 备份包 (.zip)')}|.zip`];

      const uris: Array<string> = await savePicker.save(options);
      if (!uris || uris.length === 0) {
        return false;
      }
      writeBufferToUri(uris[0], tmpZip);
      return true;
    } finally {
      storage.removeDirRecursive(stageDir);
      try {
        if (fileIo.accessSync(tmpZip)) {
          fileIo.unlinkSync(tmpZip);
        }
      } catch {
        // ignore cleanup error
      }
    }
  }

  static async importFullBackup(context: common.UIAbilityContext): Promise<string> {
    const storage: StorageService = StorageService.getInstance();
    const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = [`${L('ZIP 备份包 (.zip)')}|.zip`];

    const uris: Array<string> = await docPicker.select(options);
    if (!uris || uris.length === 0) {
      return '';
    }

    const ts: number = Date.now();
    const tmpZip: string = `${storage.getTmpDir()}/restore_${ts}.zip`;
    const extractDir: string = `${storage.getTmpDir()}/restore_extract_${ts}`;
    storage.ensureDir(storage.getTmpDir());
    storage.ensureDir(extractDir);

    try {
      copyUriToFile(uris[0], tmpZip);
      await zlib.decompressFile(tmpZip, extractDir, {});

      let rootDir: string = extractDir;
      if (!fileIo.accessSync(`${rootDir}/manifest.json`)) {
        const subs: Array<string> = fileIo.listFileSync(extractDir);
        if (subs.length === 1) {
          const candidate: string = `${extractDir}/${subs[0]}`;
          if (fileIo.accessSync(`${candidate}/manifest.json`)) {
            rootDir = candidate;
          }
        }
      }
      const manifestPath: string = `${rootDir}/manifest.json`;
      if (!fileIo.accessSync(manifestPath)) {
        throw new Error(L('备份包缺少 manifest.json，请确认是 MD云阅读导出的备份'));
      }
      const rawJson: string = fileIo.readTextSync(manifestPath);
      const manifest: BackupManifest = JSON.parse(rawJson) as BackupManifest;

      const localDocsDir: string = storage.getLocalDocsDir();
      if (fileIo.accessSync(`${rootDir}/local_docs`)) {
        copyDirRecursive(`${rootDir}/local_docs`, localDocsDir, storage);
      }
      if (fileIo.accessSync(`${rootDir}/fonts`)) {
        copyDirRecursive(`${rootDir}/fonts`, storage.getFontsDir(), storage);
      }

      const restoredDocs: Array<DocItem> = [];
      if (Array.isArray(manifest.docs)) {
        for (let i = 0; i < manifest.docs.length; i++) {
          const d: DocItem = manifest.docs[i];
          const relFile: string = (d.filePath.startsWith('/') || d.filePath.includes('..')) ? '' : d.filePath;
          if (relFile.length === 0) {
            continue;
          }
          const absFile: string = `${localDocsDir}/${relFile}`;
          const safeBase: string = (!d.baseDir.startsWith('/') && !d.baseDir.includes('..')) ? d.baseDir : '';
          const absBase: string = safeBase.length > 0 ? `${localDocsDir}/${safeBase}` : localDocsDir;
          if (fileIo.accessSync(absFile)) {
            restoredDocs.push({
              id: d.id,
              title: d.title,
              fileName: d.fileName,
              relativePath: d.relativePath,
              sourceType: d.sourceType,
              repoId: d.repoId,
              filePath: absFile,
              baseDir: absBase,
              fileSize: d.fileSize,
              updatedAt: d.updatedAt,
              lastReadAt: d.lastReadAt,
              scrollProgress: d.scrollProgress,
              isFavorite: d.isFavorite,
              fileFormat: d.fileFormat,
              tags: d.tags,
              folderId: d.folderId
            });
          }
        }
      }

      const repos: Array<RepoConfig> = Array.isArray(manifest.repos) ? manifest.repos : [];
      const webdavs: Array<WebDavConfig> = Array.isArray(manifest.webdavs) ? manifest.webdavs : [];
      storage.importBackupSnapshot(
        restoredDocs,
        repos,
        webdavs,
        manifest.settings,
        Array.isArray(manifest.bookmarks) ? manifest.bookmarks : undefined,
        Array.isArray(manifest.annotations) ? manifest.annotations : undefined,
        Array.isArray(manifest.folders) ? manifest.folders : undefined
      );

      return Lf('已恢复 {0} 份文档、{1} 个 Git 仓、{2} 个 WebDAV（私有凭据需重填）', [String(restoredDocs.length), String(repos.length), String(webdavs.length)]);
    } finally {
      storage.removeDirRecursive(extractDir);
      try {
        if (fileIo.accessSync(tmpZip)) {
          fileIo.unlinkSync(tmpZip);
        }
      } catch {
        // ignore cleanup error
      }
    }
  }
}
