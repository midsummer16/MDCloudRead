import { common } from '@kit.AbilityKit';
import { taskpool } from '@kit.ArkTS';
import { zlib } from '@kit.BasicServicesKit';
import { fileIo, hash, picker } from '@kit.CoreFileKit';
import { DocAnnotation, DocBookmark, DocItem, ReaderSettings, RepoConfig, ResolvedLanguage, ShelfFolder, WebDavConfig } from '../models/Models';
import { chooseDialogOption } from '../views/ThemeHelper';
import { copyDirConcurrent, copyFileStreamConcurrent, copyUriWithLimitConcurrent } from './BackgroundTasks';
import { L, Lf } from './I18n';
import { MAX_IMPORT_ZIP_BYTES, validateExtractedDirQuotaAsync } from './ImportService';
import { normalizeSafeRelPath } from './SecurityUtil';
import { StorageService } from './StorageService';

const MAX_MANIFEST_BYTES: number = 5 * 1024 * 1024;
const MAX_MANIFEST_ITEMS: number = 5000;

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
  fileChecksums?: Record<string, string>;
  fileSizes?: Record<string, number>;
}

function copyDirRecursive(srcDir: string, dstDir: string, storage: StorageService, overwrite: boolean = true): Array<string> {
  const failed: Array<string> = [];
  if (!fileIo.accessSync(srcDir)) {
    return failed;
  }
  const stack: Array<Array<string>> = [[srcDir, dstDir, '']];
  while (stack.length > 0) {
    const frame: Array<string> | undefined = stack.pop();
    if (!frame || frame.length < 3) {
      continue;
    }
    const curSrc: string = frame[0];
    const curDst: string = frame[1];
    const relPrefix: string = frame[2];
    try {
      storage.ensureDir(curDst);
    } catch {
      failed.push(relPrefix.length > 0 ? relPrefix : curSrc);
      continue;
    }
    let names: Array<string> = [];
    try {
      names = fileIo.listFileSync(curSrc);
    } catch {
      failed.push(relPrefix.length > 0 ? relPrefix : curSrc);
      continue;
    }
    for (let i = 0; i < names.length; i++) {
      const name: string = names[i];
      const srcPath: string = `${curSrc}/${name}`;
      const dstPath: string = `${curDst}/${name}`;
      const childRel: string = relPrefix.length > 0 ? `${relPrefix}/${name}` : name;
      try {
        const st: fileIo.Stat = fileIo.statSync(srcPath);
        if (st.isDirectory()) {
          stack.push([srcPath, dstPath, childRel]);
        } else if (overwrite || !fileIo.accessSync(dstPath)) {
          fileIo.copyFileSync(srcPath, dstPath);
        }
      } catch {
        failed.push(childRel);
      }
    }
  }
  return failed;
}

async function copyDirCheckedAsync(srcDir: string, dstDir: string, storage: StorageService, overwrite: boolean = true): Promise<Array<string>> {
  try {
    return await taskpool.execute(copyDirConcurrent, srcDir, dstDir, overwrite) as Array<string>;
  } catch {
    return copyDirRecursive(srcDir, dstDir, storage, overwrite);
  }
}

function toRelUnderLocalDocs(absPath: string, localDocsDir: string): string {
  const prefix: string = localDocsDir.endsWith('/') ? localDocsDir : `${localDocsDir}/`;
  if (absPath.startsWith(prefix)) {
    return absPath.slice(prefix.length);
  }
  return '';
}

function copyFileStream(src: string, dst: string): void {
  const srcFile: fileIo.File = fileIo.openSync(src, fileIo.OpenMode.READ_ONLY);
  const dstFile: fileIo.File = fileIo.openSync(
    dst,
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

      const docFailed: Array<string> = await copyDirCheckedAsync(localDocsDir, `${stageDir}/local_docs`, storage, true);
      if (docFailed.length > 0) {
        throw new Error(Lf('备份中止：有 {0} 个文档文件复制失败', [String(docFailed.length)]));
      }
      const fontFailed: Array<string> = await copyDirCheckedAsync(storage.getFontsDir(), `${stageDir}/fonts`, storage, true);
      if (fontFailed.length > 0) {
        throw new Error(Lf('备份中止：有 {0} 个字体文件复制失败', [String(fontFailed.length)]));
      }

      const checksums: Record<string, string> = {};
      const fileSizes: Record<string, number> = {};
      for (let i = 0; i < localDocs.length; i++) {
        const d: DocItem = localDocs[i];
        const stagedPath: string = `${stageDir}/local_docs/${d.filePath}`;
        if (!fileIo.accessSync(stagedPath)) {
          throw new Error(Lf('备份校验失败：缺少文档文件 {0}', [d.fileName]));
        }
        const st: fileIo.Stat = fileIo.statSync(stagedPath);
        fileSizes[d.filePath] = st.size;
        try {
          checksums[d.filePath] = await hash.hash(stagedPath, 'sha256');
        } catch {
          throw new Error(Lf('备份摘要计算失败：{0}', [d.fileName]));
        }
      }

      const manifest: BackupManifest = {
        schemaVersion: 3,
        appVersion: '1.12.2',
        exportedAt: ts,
        docs: localDocs,
        repos: storage.getRepos(),
        webdavs: storage.getWebDavConfigs(),
        bookmarks: storage.getBookmarks(),
        annotations: storage.getAnnotations(),
        folders: storage.getFolders(),
        settings: storage.getSettings(),
        fileChecksums: checksums,
        fileSizes: fileSizes
      };
      storage.writeTextFile(`${stageDir}/manifest.json`, JSON.stringify(manifest));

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
      try {
        await taskpool.execute(copyFileStreamConcurrent, tmpZip, uris[0]);
      } catch {
        copyFileStream(tmpZip, uris[0]);
      }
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

  static async importFullBackup(
    context: common.UIAbilityContext,
    uiCtx: UIContext,
    lang?: ResolvedLanguage
  ): Promise<string> {
    const storage: StorageService = StorageService.getInstance();
    const docPicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
    const options: picker.DocumentSelectOptions = new picker.DocumentSelectOptions();
    options.maxSelectNumber = 1;
    options.fileSuffixFilters = [`${L('ZIP 备份包 (.zip)', lang)}|.zip`];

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
      try {
        await taskpool.execute(copyUriWithLimitConcurrent, uris[0], tmpZip, MAX_IMPORT_ZIP_BYTES);
      } catch (copyErr) {
        if (copyErr instanceof Error && copyErr.message === 'SIZE_LIMIT_EXCEEDED') {
          throw new Error(L('备份包体积超过上限（50 MB）', lang));
        }
        copyFileStream(uris[0], tmpZip);
        if (fileIo.statSync(tmpZip).size > MAX_IMPORT_ZIP_BYTES) {
          throw new Error(L('备份包体积超过上限（50 MB）', lang));
        }
      }
      await zlib.decompressFile(tmpZip, extractDir, {});
      await validateExtractedDirQuotaAsync(extractDir);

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
        throw new Error(L('备份包缺少 manifest.json，请确认是 MD云阅读导出的备份', lang));
      }
      if (fileIo.statSync(manifestPath).size > MAX_MANIFEST_BYTES) {
        throw new Error(L('备份清单文件过大，已中止恢复', lang));
      }
      const rawJson: string = fileIo.readTextSync(manifestPath);
      const manifest: BackupManifest = JSON.parse(rawJson) as BackupManifest;
      if (typeof manifest.schemaVersion !== 'number' || !Number.isInteger(manifest.schemaVersion) ||
        manifest.schemaVersion < 1 || manifest.schemaVersion > 10) {
        throw new Error(L('备份清单版本不受支持', lang));
      }
      const manifestDocs: Array<DocItem> = Array.isArray(manifest.docs) ? manifest.docs : [];
      const repos: Array<RepoConfig> = Array.isArray(manifest.repos) ? manifest.repos : [];
      const webdavs: Array<WebDavConfig> = Array.isArray(manifest.webdavs) ? manifest.webdavs : [];
      const bms: Array<DocBookmark> = Array.isArray(manifest.bookmarks) ? manifest.bookmarks : [];
      const anns: Array<DocAnnotation> = Array.isArray(manifest.annotations) ? manifest.annotations : [];
      const folders: Array<ShelfFolder> = Array.isArray(manifest.folders) ? manifest.folders : [];
      if (manifestDocs.length > MAX_MANIFEST_ITEMS || repos.length > MAX_MANIFEST_ITEMS ||
        webdavs.length > MAX_MANIFEST_ITEMS || bms.length > MAX_MANIFEST_ITEMS ||
        anns.length > MAX_MANIFEST_ITEMS || folders.length > MAX_MANIFEST_ITEMS) {
        throw new Error(L('备份清单条目数超出上限，已中止恢复', lang));
      }
      const checksums: Record<string, string> | undefined = manifest.fileChecksums;
      const expectedSizes: Record<string, number> | undefined = manifest.fileSizes;

      const choice: number = await chooseDialogOption(
        uiCtx,
        L('确认恢复整库备份', lang),
        Lf(
          '备份含 {0} 份本地文档、{1} 个 Git 仓、{2} 个 WebDAV。\n「智能合并」保留本地较新文档与现有配置；「覆盖恢复」将按 ID 覆盖同名文档、同步源、书签、批注、分组与设置（不含私有凭据）。',
          [String(manifestDocs.length), String(repos.length), String(webdavs.length)],
          lang
        ),
        [
          { text: L('取消', lang), color: $r('sys.color.font_secondary') },
          { text: L('智能合并', lang), color: '#0A59F7' },
          { text: L('覆盖恢复', lang), color: '#E84026' }
        ]
      );
      if (choice <= 0) {
        return '';
      }
      const overwriteMode: boolean = choice === 2;

      const localDocsDir: string = storage.getLocalDocsDir();
      const backupLocalDir: string = `${rootDir}/local_docs`;
      if (fileIo.accessSync(`${rootDir}/fonts`)) {
        const fontErrs: Array<string> = await copyDirCheckedAsync(`${rootDir}/fonts`, storage.getFontsDir(), storage, overwriteMode);
        if (fontErrs.length > 0) {
          throw new Error(Lf('恢复失败：有 {0} 个字体文件写入失败', [String(fontErrs.length)], lang));
        }
      }

      const existingMap: Map<string, DocItem> = new Map<string, DocItem>();
      const curDocs: Array<DocItem> = storage.getAllDocs();
      for (let i = 0; i < curDocs.length; i++) {
        existingMap.set(curDocs[i].id, curDocs[i]);
      }

      if (overwriteMode && fileIo.accessSync(backupLocalDir)) {
        const docErrs: Array<string> = await copyDirCheckedAsync(backupLocalDir, localDocsDir, storage, true);
        if (docErrs.length > 0) {
          throw new Error(Lf('恢复失败：有 {0} 个文档文件写入失败', [String(docErrs.length)], lang));
        }
      }

      const restoredDocs: Array<DocItem> = [];
      let checksumFailed: number = 0;
      for (let i = 0; i < manifestDocs.length; i++) {
        const d: DocItem = manifestDocs[i];
        const relFile: string = normalizeSafeRelPath(d.filePath ?? '');
        if (relFile.length === 0) {
          continue;
        }
        const safeBase: string = normalizeSafeRelPath(d.baseDir ?? '');
        const absFile: string = `${localDocsDir}/${relFile}`;
        const absBase: string = safeBase.length > 0 ? `${localDocsDir}/${safeBase}` : localDocsDir;
        if (!overwriteMode) {
          const existing: DocItem | undefined = existingMap.get(d.id);
          if (existing && existing.updatedAt >= d.updatedAt) {
            continue;
          }
          const srcFile: string = `${backupLocalDir}/${relFile}`;
          if (!fileIo.accessSync(srcFile)) {
            continue;
          }
          const parentSlash: number = absFile.lastIndexOf('/');
          if (parentSlash > 0) {
            storage.ensureDir(absFile.slice(0, parentSlash));
          }
          fileIo.copyFileSync(srcFile, absFile);
          if (safeBase.length > 0 && fileIo.accessSync(`${backupLocalDir}/${safeBase}`)) {
            await copyDirCheckedAsync(`${backupLocalDir}/${safeBase}`, absBase, storage, false);
          }
        }
        if (fileIo.accessSync(absFile)) {
          if (expectedSizes && expectedSizes[relFile] !== undefined) {
            if (fileIo.statSync(absFile).size !== expectedSizes[relFile]) {
              checksumFailed += 1;
              continue;
            }
          }
          if (checksums && checksums[relFile] !== undefined) {
            const actualSha: string = (await hash.hash(absFile, 'sha256')).toLowerCase();
            if (actualSha !== checksums[relFile].toLowerCase()) {
              checksumFailed += 1;
              continue;
            }
          }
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
      if (checksumFailed > 0) {
        throw new Error(Lf('恢复校验失败：有 {0} 份文档摘要或大小不匹配', [String(checksumFailed)], lang));
      }

      storage.importBackupSnapshot(
        restoredDocs,
        repos,
        webdavs,
        manifest.settings,
        bms.length > 0 ? bms : undefined,
        anns.length > 0 ? anns : undefined,
        folders.length > 0 ? folders : undefined,
        overwriteMode
      );

      return Lf('已恢复 {0} 份文档、{1} 个 Git 仓、{2} 个 WebDAV（私有凭据需重填）', [String(restoredDocs.length), String(repos.length), String(webdavs.length)], lang);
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
