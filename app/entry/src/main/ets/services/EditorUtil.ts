export interface MdEditResult {
  nextText: string;
  deleteStart: number;
  deleteEnd: number;
  insertOffset: number;
  insertText: string;
  nextCaret: number;
}

export function computeMdInsertEdit(
  source: string,
  rawStart: number,
  rawEnd: number,
  prefix: string,
  suffix: string,
  blockLine: boolean
): MdEditResult {
  const len: number = source.length;
  const clampedA: number = Math.max(0, Math.min(len, Math.floor(rawStart)));
  const clampedB: number = Math.max(0, Math.min(len, Math.floor(rawEnd)));
  const start: number = Math.min(clampedA, clampedB);
  const end: number = Math.max(clampedA, clampedB);

  const needNewline: boolean = blockLine && start > 0 && source.charAt(start - 1) !== '\n';
  const leadingNewline: string = needNewline ? '\n' : '';
  const selected: string = source.slice(start, end);
  const insertText: string = `${leadingNewline}${prefix}${selected}${suffix}`;
  const nextText: string = `${source.slice(0, start)}${insertText}${source.slice(end)}`;

  let nextCaret: number = start + insertText.length;
  if (selected.length === 0 && suffix.length > 0) {
    nextCaret = start + leadingNewline.length + prefix.length;
  }

  return {
    nextText: nextText,
    deleteStart: start,
    deleteEnd: end,
    insertOffset: start,
    insertText: insertText,
    nextCaret: nextCaret
  };
}
