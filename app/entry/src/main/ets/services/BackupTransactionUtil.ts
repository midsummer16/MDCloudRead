export interface ArchiveQuota {
  maxZipBytes: number;
  maxTotalBytes: number;
  maxFiles: number;
  maxDepth: number;
  maxSingleBytes: number;
}

export const LOCAL_ZIP_QUOTA: ArchiveQuota = {
  maxZipBytes: 50 * 1024 * 1024,
  maxTotalBytes: 200 * 1024 * 1024,
  maxFiles: 1000,
  maxDepth: 10,
  maxSingleBytes: 30 * 1024 * 1024
};

export const BACKUP_ZIP_QUOTA: ArchiveQuota = {
  maxZipBytes: 200 * 1024 * 1024,
  maxTotalBytes: 400 * 1024 * 1024,
  maxFiles: 2000,
  maxDepth: 10,
  maxSingleBytes: 30 * 1024 * 1024
};

export const GITHUB_ZIP_QUOTA: ArchiveQuota = {
  maxZipBytes: 50 * 1024 * 1024,
  maxTotalBytes: 200 * 1024 * 1024,
  maxFiles: 10000,
  maxDepth: 20,
  maxSingleBytes: 50 * 1024 * 1024
};

export interface RestoreFileOp {
  src: string;
  dst: string;
  key: string;
}

export interface StagedVerifyFs {
  exists: (p: string) => boolean;
  fileSize: (p: string) => number;
  sha256: (p: string) => Promise<string>;
}

export interface VerifyManifestChecksums {
  schemaVersion: number;
  entrySizes?: Record<string, number>;
  entryChecksums?: Record<string, string>;
  fileSizes?: Record<string, number>;
  fileChecksums?: Record<string, string>;
}

export interface RestoreFsOps {
  exists: (p: string) => boolean;
  ensureParentDir: (p: string) => void;
  moveFile: (src: string, dst: string) => void;
  removeFile: (p: string) => void;
}

interface RollbackJournalEntry {
  dst: string;
  backupPath: string;
  existed: boolean;
}

export function checkZipPreExtractSize(declaredBytes: number, quota: ArchiveQuota): string {
  if (!Number.isFinite(declaredBytes) || declaredBytes < 0) {
    return 'invalid';
  }
  if (declaredBytes > quota.maxTotalBytes) {
    return 'total';
  }
  return '';
}

export async function verifyStagedRestoreOps(
  ops: Array<RestoreFileOp>,
  manifest: VerifyManifestChecksums,
  fsCheck: StagedVerifyFs
): Promise<string> {
  for (let i = 0; i < ops.length; i++) {
    const op: RestoreFileOp = ops[i];
    if (!fsCheck.exists(op.src)) {
      return 'missing';
    }
    const legacyRel: string = op.key.startsWith('local_docs/') ? op.key.slice('local_docs/'.length) : '';
    let expectedSize: number | undefined = undefined;
    if (manifest.entrySizes && manifest.entrySizes[op.key] !== undefined) {
      expectedSize = manifest.entrySizes[op.key];
    } else if (legacyRel.length > 0 && manifest.fileSizes && manifest.fileSizes[legacyRel] !== undefined) {
      expectedSize = manifest.fileSizes[legacyRel];
    }
    let expectedSha: string | undefined = undefined;
    if (manifest.entryChecksums && manifest.entryChecksums[op.key] !== undefined) {
      expectedSha = manifest.entryChecksums[op.key];
    } else if (legacyRel.length > 0 && manifest.fileChecksums && manifest.fileChecksums[legacyRel] !== undefined) {
      expectedSha = manifest.fileChecksums[legacyRel];
    }
    if (manifest.schemaVersion >= 4 && (expectedSize === undefined || expectedSha === undefined)) {
      return 'missing_checksum';
    }
    if (expectedSize !== undefined && fsCheck.fileSize(op.src) !== expectedSize) {
      return 'size';
    }
    if (expectedSha !== undefined) {
      const actualSha: string = (await fsCheck.sha256(op.src)).toLowerCase();
      if (actualSha !== expectedSha.toLowerCase()) {
        return 'checksum';
      }
    }
  }
  return '';
}

export function commitFileOpsWithRollback(
  ops: Array<RestoreFileOp>,
  rollbackDir: string,
  fsOps: RestoreFsOps,
  afterFilesCommit: () => void
): void {
  const journal: Array<RollbackJournalEntry> = [];
  try {
    for (let i = 0; i < ops.length; i++) {
      const op: RestoreFileOp = ops[i];
      fsOps.ensureParentDir(op.dst);
      if (fsOps.exists(op.dst)) {
        const backupPath: string = `${rollbackDir}/bak_${i}`;
        fsOps.ensureParentDir(backupPath);
        fsOps.moveFile(op.dst, backupPath);
        journal.push({ dst: op.dst, backupPath: backupPath, existed: true });
      } else {
        journal.push({ dst: op.dst, backupPath: '', existed: false });
      }
      fsOps.moveFile(op.src, op.dst);
    }
    afterFilesCommit();
  } catch (err) {
    for (let i = journal.length - 1; i >= 0; i--) {
      const entry: RollbackJournalEntry = journal[i];
      try {
        if (fsOps.exists(entry.dst)) {
          fsOps.removeFile(entry.dst);
        }
      } catch {
        // best-effort rollback cleanup
      }
      if (entry.existed && entry.backupPath.length > 0) {
        try {
          if (fsOps.exists(entry.backupPath)) {
            fsOps.ensureParentDir(entry.dst);
            fsOps.moveFile(entry.backupPath, entry.dst);
          }
        } catch {
          // best-effort rollback restore
        }
      }
    }
    if (err instanceof Error) {
      throw err;
    }
    throw new Error('COMMIT_FAILED');
  }
}
