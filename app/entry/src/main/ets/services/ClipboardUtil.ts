export type ClipboardIntentKind = 'git_repo' | 'web_url' | 'markdown';

export interface ClipboardIntent {
  kind: ClipboardIntentKind;
  text: string;
  title: string;
}

const GIT_REPO_URL_RE: RegExp = /^https?:\/\/(www\.)?(github\.com|gitee\.com|gitlab\.com)\/[A-Za-z0-9._-]+\/[A-Za-z0-9._-]+(\.git)?\/?$/i;

export function classifyClipboardText(raw: string): ClipboardIntent | null {
  const trimmed: string = raw.trim();
  if (trimmed.length === 0) {
    return null;
  }
  if (!/\s/.test(trimmed) && /^https?:\/\//i.test(trimmed)) {
    if (GIT_REPO_URL_RE.test(trimmed)) {
      return { kind: 'git_repo', text: trimmed, title: '' };
    }
    return { kind: 'web_url', text: trimmed, title: '' };
  }
  const lines: Array<string> = trimmed.split(/\r?\n/);
  let title: string = '';
  for (let i = 0; i < lines.length; i++) {
    const line: string = lines[i].trim().replace(/^#+\s*/, '');
    if (line.length > 0) {
      title = line.slice(0, 24);
      break;
    }
  }
  return {
    kind: 'markdown',
    text: trimmed,
    title: title.length > 0 ? title : '剪贴板笔记'
  };
}
