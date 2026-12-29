export type Format = 'bold' | 'italic' | 'code' | 'quote' | 'checklist' | 'table' | '0' | '1' | '2' | '3' | '4' | '5' | '6';

/** Enter at the end of a list, task, or quote continues it. An empty item clears the marker. */
export function continueList(text: string, caret: number): { text: string; caret: number } | undefined {
  const lineStart = caret === 0 ? 0 : text.lastIndexOf('\n', caret - 1) + 1;
  const nextBreak = text.indexOf('\n', caret);
  const lineEnd = nextBreak < 0 ? text.length : nextBreak;
  if (caret !== lineEnd) return undefined;
  const line = text.slice(lineStart, lineEnd);
  const task = /^(\s*)([-*+])\s\[[ xX]\]\s(.*)$/.exec(line);
  const bullet = /^(\s*)([-*+])\s(.*)$/.exec(line);
  const ordered = /^(\s*)(\d+)([.)])\s(.*)$/.exec(line);
  const quote = /^(\s*>\s?)(.*)$/.exec(line);
  const finish = (prefix: string, rest: string) => {
    if (!rest.trim()) return { text: text.slice(0, lineStart) + text.slice(lineEnd), caret: lineStart };
    const inserted = '\n' + prefix;
    return { text: text.slice(0, caret) + inserted + text.slice(caret), caret: caret + inserted.length };
  };
  if (task) return finish(`${task[1]}${task[2]} [ ] `, task[3]);
  if (bullet) return finish(`${bullet[1]}${bullet[2]} `, bullet[3]);
  if (ordered) return finish(`${ordered[1]}${Number(ordered[2]) + 1}${ordered[3]} `, ordered[4]);
  if (quote) return finish(quote[1], quote[2]);
  return undefined;
}

/** Tab on a list line nests it under the item above. Shift+Tab moves it back out. */
export function indentList(text: string, caret: number, outdent: boolean): { text: string; caret: number } | undefined {
  const lineStart = caret === 0 ? 0 : text.lastIndexOf('\n', caret - 1) + 1;
  const nextBreak = text.indexOf('\n', caret);
  const lineEnd = nextBreak < 0 ? text.length : nextBreak;
  const line = text.slice(lineStart, lineEnd);
  const item = /^(\s*)(?:[-*+]|\d+[.)])\s/.exec(line);
  if (!item) return undefined;
  if (outdent) {
    const cut = line.startsWith('  ') ? 2 : line.startsWith('\t') || line.startsWith(' ') ? 1 : 0;
    if (!cut) return undefined;
    return { text: text.slice(0, lineStart) + line.slice(cut) + text.slice(lineEnd), caret: Math.max(lineStart, caret - cut) };
  }
  if (lineStart === 0) return undefined;
  const previousEnd = lineStart - 1;
  const previousStart = text.lastIndexOf('\n', previousEnd - 1) + 1;
  const previous = /^(\s*)(?:[-*+]|\d+[.)])\s/.exec(text.slice(previousStart, previousEnd));
  if (!previous || item[1].length >= previous[1].length + 2) return undefined;
  return { text: text.slice(0, lineStart) + '  ' + text.slice(lineStart), caret: caret + 2 };
}

export function toggleTask(text: string, offset: number): string {
  const match = /^(?:[-+*]|\d+[.)])[ \t]+\[([ xX])\]/.exec(text.slice(offset));
  if (!match) return text;
  const marker = offset + match[0].length - 2;
  return text.slice(0, marker) + (match[1] === ' ' ? 'x' : ' ') + text.slice(marker + 1);
}

export function formatMarkdown(text: string, start: number, end: number, action: Format) {
  const replace = (from: number, to: number, value: string, head: number, tail = head) =>
    ({ text: text.slice(0, from) + value + text.slice(to), start: head, end: tail });
  const lineStart = start === 0 ? 0 : text.lastIndexOf('\n', start - 1) + 1;
  const next = text.indexOf('\n', Math.max(start, end - 1));
  const lineEnd = next < 0 ? text.length : next;
  const block = text.slice(lineStart, lineEnd);
  if (action === 'table') {
    const before = lineEnd === 0 ? '' : '\n\n';
    const table = '| Column 1 | Column 2 |\n| --- | --- |\n|  |  |';
    return replace(lineEnd, lineEnd, before + table + (lineEnd < text.length ? '\n' : ''),
      lineEnd + before.length + 2, lineEnd + before.length + 10);
  }
  if (action === 'code' && (text.slice(start, end).includes('\n') || !block.trim())) {
    const fence = block.match(/^(`{3,}|~{3,})[^\n]*\n([\s\S]*)\n\1[ \t]*$/);
    const out = fence ? fence[2] : `\`\`\`\n${block}\n\`\`\``;
    const head = lineStart + (fence ? 0 : 4);
    return replace(lineStart, lineEnd, out, head, head + (fence ? out.length : block.length));
  }
  if (action === 'bold' || action === 'italic' || action === 'code') {
    const marker = { bold: '**', italic: '*', code: '`' }[action];
    const caret = start;
    const range = start !== end;
    if (start === end) {
      start -= text.slice(0, start).match(/[\p{L}\p{N}]+$/u)?.[0].length ?? 0;
      end += text.slice(end).match(/^[\p{L}\p{N}]+/u)?.[0].length ?? 0;
    }
    const selected = text.slice(start, end), size = marker.length;
    const active = (count: number) => action === 'italic' ? count % 2 === 1 : count >= size;
    const char = marker[0];
    const runs = (value: string, fromStart: boolean) => {
      let count = 0;
      while (count < value.length && value[fromStart ? count : value.length - count - 1] === char) count++;
      return count;
    };
    if (active(Math.min(runs(text.slice(0, start), false), runs(text.slice(end), true)))) {
      return replace(start - size, end + size, selected, (range ? start : caret) - size, (range ? end : caret) - size);
    }
    if (selected.length > 2 * size && active(Math.min(runs(selected, true), runs(selected, false)))) {
      return replace(start, end, selected.slice(size, -size), start, end - 2 * size);
    }
    return replace(start, end, marker + selected + marker, (range ? start : caret) + size, (range ? end : caret) + size);
  }
  const lines = block.split('\n');
  const test = action === 'quote' ? /^> ?/ : /^(\s*)[-*+] \[[ xX]\] ?/;
  const content = lines.filter(line => line.trim());
  const remove = content.length > 0 && content.every(line => test.test(line));
  const out = lines.map(line => {
    if (action === 'quote') return remove ? line.replace(test, '') : `> ${line}`;
    if (lines.length > 1 && !line.trim()) return line;
    if (action === 'checklist') return remove ? line.replace(test, '$1') : test.test(line) ? line :
      line.replace(/^(\s*)(?:(?:[-*+]|\d+[.)]) )?/, '$1- [ ] ');
    const heading = line.match(/^#{1,6}[\t ]+/)?.[0] ?? '';
    const level = Number(action);
    return (level && heading.trim().length !== level ? `${'#'.repeat(level)} ` : '') + line.slice(heading.length);
  }).join('\n');
  if (start === end) return replace(lineStart, lineEnd, out, Math.max(lineStart, Math.min(lineStart + out.length, start + out.length - block.length)));
  return replace(lineStart, lineEnd, out, lineStart, lineStart + out.length);
}
