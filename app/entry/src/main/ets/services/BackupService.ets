import { common } from '@kit.AbilityKit';
import { taskpool } from '@kit.ArkTS';
import { zlib } from '@kit.BasicServicesKit';
import { fileIo, hash, picker } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { DocAnnotation, DocBookmark, DocItem, ReaderSettings, RepoConfig, ResolvedLanguage, ShelfFolder, WebDavConfig } from '../models/Models';
import { chooseDialogOption, confirmActionDialog, formatBytes } from '../views/ThemeHelper';
import { copyDirConcurrent, copyUriWithLimitConcurrent } from './BackgroundTasks';
import {
  CommitOutcome,
  commitFileOpsWithRollback,
  RestoreFileOp,
  RestoreFsOps,
  StagedVerifyFs,
  VerifyManifestChecksums,
  verifyStagedRestoreOps
} from './BackupTransactionUtil';
import { L, Lf } from './I18n';
import { BACKUP_ZIP_QUOTA, copyUriWithLimitSync, validateExtractedDirQuotaAsync, validateZipBeforeExtractAsync } from './ImportService';
import { normalizeSafeRelPath } from './SecurityUtil';
import { StorageService } from './StorageService';

const DOMAIN: number = 0x0000;
const TAG: string = 'CloudReadBackup';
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
  entryChecksums?: Record<string, string>;
  entrySizes?: Record<string, number>;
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

function collectRelFilesUnder(baseDir: string): Array<string> {
  const result: Array<string> = [];
  if (!fileIo.accessSync(baseDir)) {
    return result;
  }
  const stack: Array<Array<string>> = [[baseDir, '']];
  while (stack.length > 0) {
    const frame: Array<string> | undefined = stack.pop();
    if (!frame || frame.length < 2) {
      continue;
    }
    const curDir: string = frame[0];
    const relPrefix: string = frame[1];
    const names: Array<string> = fileIo.listFileSync(curDir);
    for (let i = 0; i < names.length; i++) {
      const name: string = names[i];
      const fullPath: string = `${curDir}/${name}`;
      const childRel: string = relPrefix.length > 0 ? `${relPrefix}/${name}` : name;
      const st: fileIo.Stat = fileIo.statSync(fullPath);
      if (st.isDirectory()) {
        stack.push([fullPath, childRel]);
      } else {
        const safeRel: string = normalizeSafeRelPath(childRel);
        if (safeRel.length > 0) {
          result.push(safeRel);
        }
      }
    }
  }
  return result;
}

function moveFileWithFallback(src: string, dst: string): void {
  try {
    fileIo.renameSync(src, dst);
  } catch {
    fileIo.copyFileSync(src, dst);
    fileIo.unlinkSync(src);
  }
}

function toRelUnderLocalDocs(absPath: string, localDocsDir: string): string {
  const prefix: string = localDocsDir.endsWith('/') ? localDocsDir : `${localDocsDir}/`;
  if (absPath.startsWith(prefix)) {
    return absPath.slice(prefix.length);
  }
  return '';
}

export class BackupService {
  static async exportFullBackup(
    context: common.UIAbilityContext,
    uiCtx?: UIContext,
    lang?: ResolvedLanguage
  ): Promise<number> {
    const storage: StorageService = StorageService.getInstance();
    const allDocs: Array<DocItem> = storage.getAllDocs();
    let pendingWebDav: number = 0;
    for (let i = 0; i < allDocs.length; i++) {
      if (allDocs[i].sourceType === 'webdav' && allDocs[i].localModified === true) {
        pendingWebDav += 1;
      }
    }
    if (pendingWebDav > 0 && uiCtx) {
      const proceed: boolean = await confirmActionDialog(
        uiCtx,
        L('存在未同步的 WebDAV 修改', lang),
        Lf(
          '检测到 {0} 份 WebDAV 文档有未推送的本地修改。手动整库备份不包含 WebDAV 缓存，建议先前往云同步推送后再导出。是否仍继续导出？',
          [String(pendingWebDav)],
          lang
        ),
        L('继续导出', lang),
        L('取消', lang),
        '#0A59F7'
      );
      if (!proceed) {
        return 0;
      }
    }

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
        throw new Error(Lf('备份中止：有 {0} 个文档文件复制失败', [String(docFailed.length)], lang));
      }
      const fontFailed: Array<string> = await copyDirCheckedAsync(storage.getFontsDir(), `${stageDir}/fonts`, storage, true);
      if (fontFailed.length > 0) {
        throw new Error(Lf('备份中止：有 {0} 个字体文件复制失败', [String(fontFailed.length)], lang));
      }

      const entryChecksums: Record<string, string> = {};
      const entrySizes: Record<string, number> = {};
      const checksums: Record<string, string> = {};
      const fileSizes: Record<string, number> = {};
      const stagedDocRels: Array<string> = collectRelFilesUnder(`${stageDir}/local_docs`);
      for (let i = 0; i < stagedDocRels.length; i++) {
        const rel: string = stagedDocRels[i];
        const stagedPath: string = `${stageDir}/local_docs/${rel}`;
        const key: string = `local_docs/${rel}`;
        entrySizes[key] = fileIo.statSync(stagedPath).size;
        try {
          entryChecksums[key] = await hash.hash(stagedPath, 'sha256');
        } catch {
          throw new Error(Lf('备份摘要计算失败：{0}', [rel], lang));
        }
      }
      const stagedFontRels: Array<string> = collectRelFilesUnder(`${stageDir}/fonts`);
      for (let i = 0; i < stagedFontRels.length; i++) {
        const rel: string = stagedFontRels[i];
        const stagedPath: string = `${stageDir}/fonts/${rel}`;
        const key: string = `fonts/${rel}`;
        entrySizes[key] = fileIo.statSync(stagedPath).size;
        try {
          entryChecksums[key] = await hash.hash(stagedPath, 'sha256');
        } catch {
          throw new Error(Lf('备份摘要计算失败：{0}', [rel], lang));
        }
      }
      for (let i = 0; i < localDocs.length; i++) {
        const d: DocItem = localDocs[i];
        const docKey: string = `local_docs/${d.filePath}`;
        if (entryChecksums[docKey] === undefined || entrySizes[docKey] === undefined) {
          throw new Error(Lf('备份校验失败：缺少文档文件 {0}', [d.fileName], lang));
        }
        fileSizes[d.filePath] = entrySizes[docKey];
        checksums[d.filePath] = entryChecksums[docKey];
      }

      const manifest: BackupManifest = {
        schemaVersion: 4,
        appVersion: '1.12.6',
        exportedAt: ts,
        docs: localDocs,
        repos: storage.getRepos(),
        webdavs: storage.getWebDavConfigs(),
        bookmarks: storage.getBookmarks(),
        annotations: storage.getAnnotations(),
        folders: storage.getFolders(),
        settings: storage.getSettings(),
        fileChecksums: checksums,
        fileSizes: fileSizes,
        entryChecksums: entryChecksums,
        entrySizes: entrySizes
      };
      storage.writeTextFile(`${stageDir}/manifest.json`, JSON.stringify(manifest));

      await validateExtractedDirQuotaAsync(stageDir, BACKUP_ZIP_QUOTA, lang);
      await zlib.compressFile(stageDir, tmpZip, {});

      const zipSize: number = fileIo.statSync(tmpZip).size;
      if (zipSize > BACKUP_ZIP_QUOTA.maxZipBytes) {
        throw new Error(Lf('导出的备份包体积（{0}）超过上限（200 MB），请清理部分大文件后再备份', [formatBytes(zipSize)], lang));
      }

      const now: Date = new Date();
      const stamp: string = `${now.getFullYear()}${String(now.getMonth() + 1).padStart(2, '0')}${String(now.getDate()).padStart(2, '0')}`;
      const savePicker: picker.DocumentViewPicker = new picker.DocumentViewPicker(context);
      const options: picker.DocumentSaveOptions = new picker.DocumentSaveOptions();
      options.newFileNames = [`MDCloudRead_Backup_${stamp}.zip`];
      options.fileSuffixChoices = [`${L('ZIP 备份包 (.zip)', lang)}|.zip`];

      const uris: Array<string> = await savePicker.save(options);
      if (!uris || uris.length === 0) {
        return 0;
      }
      try {
        await taskpool.execute(copyUriWithLimitConcurrent, tmpZip, uris[0], 0);
      } catch {
        copyUriWithLimitSync(tmpZip, uris[0], 0);
      }
      return zipSize;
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
    const rollbackDir: string = `${storage.getTmpDir()}/restore_rollback_${ts}`;
    storage.ensureDir(storage.getTmpDir());
    storage.ensureDir(extractDir);

    let preserveRollbackDir: boolean = false;
    try {
      try {
        await taskpool.execute(copyUriWithLimitConcurrent, uris[0], tmpZip, BACKUP_ZIP_QUOTA.maxZipBytes);
      } catch (copyErr) {
        const errText: string = copyErr instanceof Error ? copyErr.message : String(copyErr);
        if (errText.includes('SIZE_LIMIT_EXCEEDED')) {
          throw new Error(Lf('备份包体积超过上限（{0} MB）', ['200'], lang));
        }
        try {
          copyUriWithLimitSync(uris[0], tmpZip, BACKUP_ZIP_QUOTA.maxZipBytes);
        } catch (syncErr) {
          const syncText: string = syncErr instanceof Error ? syncErr.message : String(syncErr);
          if (syncText.includes('SIZE_LIMIT_EXCEEDED')) {
            throw new Error(Lf('备份包体积超过上限（{0} MB）', ['200'], lang));
          }
          throw syncErr instanceof Error ? syncErr : new Error(L('文件复制任务繁忙，请重试', lang));
        }
      }
      await validateZipBeforeExtractAsync(tmpZip, BACKUP_ZIP_QUOTA, lang);
      await zlib.decompressFile(tmpZip, extractDir, {});
      await validateExtractedDirQuotaAsync(extractDir, BACKUP_ZIP_QUOTA, lang);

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
      const fontsDir: string = storage.getFontsDir();
      const backupLocalDir: string = `${rootDir}/local_docs`;
      const backupFontsDir: string = `${rootDir}/fonts`;

      // Phase 1: prepare and verify every staged file inside extractDir before touching live dirs.
      const ops: Array<RestoreFileOp> = [];
      const seenDst: Set<string> = new Set<string>();
      const pushOp = (src: string, dst: string, key: string): void => {
        if (!seenDst.has(dst)) {
          seenDst.add(dst);
          ops.push({ src: src, dst: dst, key: key });
        }
      };

      const fontRels: Array<string> = collectRelFilesUnder(backupFontsDir);
      for (let i = 0; i < fontRels.length; i++) {
        const rel: string = fontRels[i];
        const dst: string = `${fontsDir}/${rel}`;
        if (overwriteMode || !fileIo.accessSync(dst)) {
          pushOp(`${backupFontsDir}/${rel}`, dst, `fonts/${rel}`);
        }
      }

      const existingMap: Map<string, DocItem> = new Map<string, DocItem>();
      const curDocs: Array<DocItem> = storage.getAllDocs();
      for (let i = 0; i < curDocs.length; i++) {
        existingMap.set(curDocs[i].id, curDocs[i]);
      }

      const restoredDocs: Array<DocItem> = [];
      if (overwriteMode) {
        const localRels: Array<string> = collectRelFilesUnder(backupLocalDir);
        for (let i = 0; i < localRels.length; i++) {
          const rel: string = localRels[i];
          pushOp(`${backupLocalDir}/${rel}`, `${localDocsDir}/${rel}`, `local_docs/${rel}`);
        }
      }

      for (let i = 0; i < manifestDocs.length; i++) {
        const d: DocItem = manifestDocs[i];
        const relFile: string = normalizeSafeRelPath(d.filePath ?? '');
        if (relFile.length === 0) {
          continue;
        }
        const safeBase: string = normalizeSafeRelPath(d.baseDir ?? '');
        const absFile: string = `${localDocsDir}/${relFile}`;
        const absBase: string = safeBase.length > 0 ? `${localDocsDir}/${safeBase}` : localDocsDir;
        const srcFile: string = `${backupLocalDir}/${relFile}`;
        if (!overwriteMode) {
          const existing: DocItem | undefined = existingMap.get(d.id);
          if (existing && existing.updatedAt >= d.updatedAt) {
            continue;
          }
          if (!fileIo.accessSync(srcFile)) {
            throw new Error(L('备份校验失败：存在缺失或损坏的文件，原有数据未改动', lang));
          }
          pushOp(srcFile, absFile, `local_docs/${relFile}`);
          if (safeBase.length > 0 && fileIo.accessSync(`${backupLocalDir}/${safeBase}`)) {
            const assetRels: Array<string> = collectRelFilesUnder(`${backupLocalDir}/${safeBase}`);
            for (let j = 0; j < assetRels.length; j++) {
              const assetRel: string = `${safeBase}/${assetRels[j]}`;
              const assetDst: string = `${localDocsDir}/${assetRel}`;
              if (!seenDst.has(assetDst) && !fileIo.accessSync(assetDst)) {
                pushOp(`${backupLocalDir}/${assetRel}`, assetDst, `local_docs/${assetRel}`);
              }
            }
          }
        } else if (!fileIo.accessSync(srcFile)) {
          throw new Error(L('备份校验失败：存在缺失或损坏的文件，原有数据未改动', lang));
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

      const verifyMeta: VerifyManifestChecksums = {
        schemaVersion: manifest.schemaVersion,
        entrySizes: manifest.entrySizes,
        entryChecksums: manifest.entryChecksums,
        fileSizes: manifest.fileSizes,
        fileChecksums: manifest.fileChecksums
      };
      const verifyFs: StagedVerifyFs = {
        exists: (p: string): boolean => fileIo.accessSync(p),
        fileSize: (p: string): number => fileIo.statSync(p).size,
        sha256: async (p: string): Promise<string> => await hash.hash(p, 'sha256')
      };
      const verifyErr: string = await verifyStagedRestoreOps(ops, verifyMeta, verifyFs);
      if (verifyErr.length > 0) {
        throw new Error(L('备份校验失败：存在缺失或损坏的文件，原有数据未改动', lang));
      }

      // Phase 2: commit via same-FS move with rollback journal covering files and preferences.
      const restoreFs: RestoreFsOps = {
        exists: (p: string): boolean => fileIo.accessSync(p),
        ensureParentDir: (p: string): void => storage.ensureParentDir(p),
        moveFile: (src: string, dst: string): void => moveFileWithFallback(src, dst),
        removeFile: (p: string): void => fileIo.unlinkSync(p)
      };
      const outcome: CommitOutcome = commitFileOpsWithRollback(ops, rollbackDir, restoreFs, () => {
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
      });
      if (!outcome.ok) {
        hilog.error(DOMAIN, TAG, 'Backup restore commit failed: %{public}s (rollbackComplete=%{public}s, failed=%{public}s)',
          outcome.errorMessage, String(outcome.rollbackComplete), outcome.failedRollbackPaths.join(','));
        if (!outcome.rollbackComplete) {
          preserveRollbackDir = true;
          throw new Error(Lf('恢复失败且部分旧文件回滚异常，旧文件备份已保留在 {0}', [rollbackDir], lang));
        }
        throw new Error(L('恢复失败，已回滚全部已写入文件，原有数据未受损', lang));
      }

      return Lf('已恢复 {0} 份文档、{1} 个 Git 仓、{2} 个 WebDAV（私有凭据需重填）', [String(restoredDocs.length), String(repos.length), String(webdavs.length)], lang);
    } finally {
      storage.removeDirRecursive(extractDir);
      if (!preserveRollbackDir) {
        storage.removeDirRecursive(rollbackDir);
      }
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
