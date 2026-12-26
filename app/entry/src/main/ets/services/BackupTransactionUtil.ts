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

export interface CommitOutcome {
  ok: boolean;
  rollbackComplete: boolean;
  failedRollbackPaths: Array<string>;
  errorMessage: string;
}

export interface PrefsStoreOps {
  has: (key: string) => boolean;
  getString: (key: string) => string;
  putString: (key: string, val: string) => void;
  deleteKey: (key: string) => void;
  flushSync: () => void;
}

export interface PrefsKeyWrite {
  key: string;
  value: string;
}

interface RollbackJournalEntry {
  dst: string;
  backupPath: string;
  existed: boolean;
}

interface PrefsSnapshotEntry {
  key: string;
  existed: boolean;
  prevValue: string;
}

function readU16LE(bytes: Uint8Array, offset: number): number {
  return (bytes[offset] | (bytes[offset + 1] << 8)) >>> 0;
}

function readU32LE(bytes: Uint8Array, offset: number): number {
  return (
    bytes[offset] |
    (bytes[offset + 1] << 8) |
    (bytes[offset + 2] << 16) |
    (bytes[offset + 3] << 24)
  ) >>> 0;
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

export function inspectZipCentralDirectory(
  fileSize: number,
  readSlice: (offset: number, length: number) => Uint8Array,
  quota: ArchiveQuota
): string {
  if (!Number.isFinite(fileSize) || fileSize < 22) {
    return 'invalid';
  }
  const tailLen: number = Math.min(fileSize, 65557);
  const tail: Uint8Array = readSlice(fileSize - tailLen, tailLen);
  if (tail.length < 22) {
    return 'invalid';
  }
  let eocdPos: number = -1;
  for (let pos = tail.length - 22; pos >= 0; pos--) {
    if (
      tail[pos] === 0x50 &&
      tail[pos + 1] === 0x4b &&
      tail[pos + 2] === 0x05 &&
      tail[pos + 3] === 0x06
    ) {
      const commentLen: number = readU16LE(tail, pos + 20);
      if (commentLen === tail.length - (pos + 22)) {
        eocdPos = pos;
        break;
      }
    }
  }
  if (eocdPos < 0) {
    return 'invalid';
  }
  const totalEntries: number = readU16LE(tail, eocdPos + 10);
  const cdSize: number = readU32LE(tail, eocdPos + 12);
  const cdOffset: number = readU32LE(tail, eocdPos + 16);
  if (totalEntries === 0xffff || cdSize === 0xffffffff || cdOffset === 0xffffffff) {
    return 'zip64';
  }
  if (cdSize > 32 * 1024 * 1024 || cdOffset + cdSize > fileSize) {
    return 'invalid';
  }
  if (totalEntries > quota.maxFiles) {
    return 'files';
  }
  if (totalEntries === 0) {
    return '';
  }
  const cd: Uint8Array = readSlice(cdOffset, cdSize);
  if (cd.length < cdSize) {
    return 'invalid';
  }
  let pos: number = 0;
  let fileCount: number = 0;
  let totalBytes: number = 0;
  for (let idx = 0; idx < totalEntries; idx++) {
    if (pos + 46 > cd.length) {
      return 'invalid';
    }
    if (
      cd[pos] !== 0x50 ||
      cd[pos + 1] !== 0x4b ||
      cd[pos + 2] !== 0x01 ||
      cd[pos + 3] !== 0x02
    ) {
      return 'invalid';
    }
    const uncompressedSize: number = readU32LE(cd, pos + 24);
    const nameLen: number = readU16LE(cd, pos + 28);
    const extraLen: number = readU16LE(cd, pos + 30);
    const commentLen: number = readU16LE(cd, pos + 32);
    if (uncompressedSize === 0xffffffff) {
      return 'zip64';
    }
    const nameStart: number = pos + 46;
    const nextPos: number = nameStart + nameLen + extraLen + commentLen;
    if (nextPos > cd.length || nameLen === 0) {
      return 'invalid';
    }
    let name: string = '';
    for (let j = 0; j < nameLen; j++) {
      const b: number = cd[nameStart + j];
      if (b === 0) {
        return 'invalid';
      }
      name += b < 0x80 ? String.fromCharCode(b) : 'x';
    }
    if (name.startsWith('/') || name.indexOf('\\') >= 0) {
      return 'invalid';
    }
    const isDir: boolean = name.endsWith('/');
    const trimmed: string = isDir ? name.slice(0, -1) : name;
    const segments: Array<string> = trimmed.length > 0 ? trimmed.split('/') : [];
    for (let s = 0; s < segments.length; s++) {
      if (segments[s] === '..') {
        return 'invalid';
      }
    }
    if (isDir) {
      if (segments.length > quota.maxDepth) {
        return 'depth';
      }
    } else {
      if (segments.length === 0) {
        return 'invalid';
      }
      const depth: number = segments.length - 1;
      if (depth > quota.maxDepth) {
        return 'depth';
      }
      fileCount += 1;
      if (fileCount > quota.maxFiles) {
        return 'files';
      }
      if (uncompressedSize > quota.maxSingleBytes) {
        return 'single';
      }
      totalBytes += uncompressedSize;
      if (totalBytes > quota.maxTotalBytes) {
        return 'total';
      }
    }
    pos = nextPos;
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
): CommitOutcome {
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
    return {
      ok: true,
      rollbackComplete: true,
      failedRollbackPaths: [],
      errorMessage: ''
    };
  } catch (err) {
    const failedRollbackPaths: Array<string> = [];
    for (let i = journal.length - 1; i >= 0; i--) {
      const entry: RollbackJournalEntry = journal[i];
      try {
        if (fsOps.exists(entry.dst)) {
          fsOps.removeFile(entry.dst);
        }
      } catch {
        if (!entry.existed) {
          failedRollbackPaths.push(entry.dst);
        }
      }
      if (entry.existed && entry.backupPath.length > 0) {
        try {
          if (fsOps.exists(entry.backupPath)) {
            fsOps.ensureParentDir(entry.dst);
            fsOps.moveFile(entry.backupPath, entry.dst);
          }
        } catch {
          failedRollbackPaths.push(entry.dst);
        }
      }
    }
    const errMsg: string = err instanceof Error ? err.message : 'COMMIT_FAILED';
    return {
      ok: false,
      rollbackComplete: failedRollbackPaths.length === 0,
      failedRollbackPaths: failedRollbackPaths,
      errorMessage: errMsg
    };
  }
}

export function applyAtomicPrefsWrites(writes: Array<PrefsKeyWrite>, store: PrefsStoreOps): void {
  const snapshots: Array<PrefsSnapshotEntry> = [];
  for (let i = 0; i < writes.length; i++) {
    const key: string = writes[i].key;
    const existed: boolean = store.has(key);
    snapshots.push({
      key: key,
      existed: existed,
      prevValue: existed ? store.getString(key) : ''
    });
  }
  try {
    for (let i = 0; i < writes.length; i++) {
      store.putString(writes[i].key, writes[i].value);
    }
    store.flushSync();
  } catch (err) {
    for (let i = snapshots.length - 1; i >= 0; i--) {
      const snap: PrefsSnapshotEntry = snapshots[i];
      try {
        if (snap.existed) {
          store.putString(snap.key, snap.prevValue);
        } else {
          store.deleteKey(snap.key);
        }
      } catch {
        // best-effort preference rollback
      }
    }
    try {
      store.flushSync();
    } catch {
      // best-effort preference flush during rollback
    }
    if (err instanceof Error) {
      throw err;
    }
    throw new Error('PREFS_COMMIT_FAILED');
  }
}
