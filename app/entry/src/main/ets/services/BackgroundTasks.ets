import { util } from '@kit.ArkTS';
import { fileIo } from '@kit.CoreFileKit';

@Concurrent
export function computeDirsSizeConcurrent(dirPaths: Array<string>): Array<number> {
  const results: Array<number> = [];
  for (let d = 0; d < dirPaths.length; d++) {
    let total: number = 0;
    const stack: Array<string> = [dirPaths[d]];
    while (stack.length > 0) {
      const cur: string | undefined = stack.pop();
      if (!cur) {
        continue;
      }
      try {
        if (!fileIo.accessSync(cur)) {
          continue;
        }
        const names: Array<string> = fileIo.listFileSync(cur);
        for (let i = 0; i < names.length; i++) {
          const full: string = `${cur}/${names[i]}`;
          const st: fileIo.Stat = fileIo.statSync(full);
          if (st.isDirectory()) {
            stack.push(full);
          } else {
            total += st.size;
          }
        }
      } catch {
        // skip inaccessible directory entry
      }
    }
    results.push(total);
  }
  return results;
}

@Concurrent
export function scanFullTextConcurrent(
  entries: Array<Array<string>>,
  keywordLower: string,
  maxResults: number
): Array<Array<string>> {
  if (keywordLower.length === 0) {
    return [];
  }
  const ranked: Array<Array<string>> = [];
  for (let i = 0; i < entries.length; i++) {
    const entry: Array<string> = entries[i];
    if (entry.length < 5) {
      continue;
    }
    const docId: string = entry[0];
    const title: string = entry[1];
    const relPath: string = entry[2];
    const filePath: string = entry[3];
    const scanFlag: string = entry[4];
    const titleMatch: boolean = title.toLowerCase().includes(keywordLower) || relPath.toLowerCase().includes(keywordLower);
    let matchCount: number = 0;
    let firstPos: number = -1;
    let content: string = '';

    if (scanFlag === '1') {
      try {
        const st: fileIo.Stat = fileIo.statSync(filePath);
        if (st.size > 0) {
          const file: fileIo.File = fileIo.openSync(filePath, fileIo.OpenMode.READ_ONLY);
          let bytes: Uint8Array;
          try {
            const buf: ArrayBuffer = new ArrayBuffer(st.size);
            const readLen: number = fileIo.readSync(file.fd, buf);
            bytes = readLen < st.size ? new Uint8Array(buf, 0, Math.max(0, readLen)) : new Uint8Array(buf);
          } finally {
            fileIo.closeSync(file);
          }
          if (bytes.length > 0) {
            try {
              const strictUtf8: util.TextDecoder = util.TextDecoder.create('utf-8', { fatal: true, ignoreBOM: false });
              content = strictUtf8.decodeToString(bytes, { stream: false });
            } catch {
              try {
                const gbDecoder: util.TextDecoder = util.TextDecoder.create('gb18030', { fatal: false, ignoreBOM: false });
                content = gbDecoder.decodeToString(bytes, { stream: false });
              } catch {
                const looseUtf8: util.TextDecoder = util.TextDecoder.create('utf-8', { fatal: false, ignoreBOM: false });
                content = looseUtf8.decodeToString(bytes, { stream: false });
              }
            }
          }
        }
        const lowerContent: string = content.toLowerCase();
        let searchFrom: number = 0;
        while (matchCount < 999) {
          const idx: number = lowerContent.indexOf(keywordLower, searchFrom);
          if (idx < 0) {
            break;
          }
          if (firstPos < 0) {
            firstPos = idx;
          }
          matchCount += 1;
          searchFrom = idx + keywordLower.length;
        }
      } catch {
        // ignore unreadable file during scan
      }
    }

    if (matchCount === 0 && !titleMatch) {
      continue;
    }

    let snippet: string = relPath;
    if (firstPos >= 0 && content.length > 0) {
      const startIdx: number = Math.max(0, firstPos - 24);
      const endIdx: number = Math.min(content.length, firstPos + keywordLower.length + 60);
      const sliceText: string = content.slice(startIdx, endIdx).replace(/\s+/g, ' ').trim();
      const prefix: string = startIdx > 0 ? '...' : '';
      const suffix: string = endIdx < content.length ? '...' : '';
      snippet = `${prefix}${sliceText}${suffix}`;
    }

    ranked.push([docId, snippet, String(matchCount), titleMatch ? '1' : '0']);
  }

  ranked.sort((a: Array<string>, b: Array<string>) => {
    const aTitle: number = a[3] === '1' ? 1 : 0;
    const bTitle: number = b[3] === '1' ? 1 : 0;
    if (aTitle !== bTitle) {
      return bTitle - aTitle;
    }
    return Number(b[2]) - Number(a[2]);
  });
  return ranked.slice(0, maxResults);
}

@Concurrent
export function copyFileStreamConcurrent(src: string, dst: string): boolean {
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
    return true;
  } finally {
    fileIo.closeSync(srcFile);
    fileIo.closeSync(dstFile);
  }
}
