export type Note = { id: string; path: string; body: string; modified: number; pinned: boolean; title: string; folder: string; tags: string[]; links: string[]; changeTag?: string };

export const titleKey = (value: string) => value.trim().normalize('NFKD').replace(/\p{M}/gu, '').toLowerCase();
export const wikiPattern = () => /\[\[([^\]|\n]+)(?:\|([^\]\n]*))?\]\]/g;

export function noteFromFields(id: string, path: string, body: string, modified: number, pinned: boolean, changeTag?: string): Note {
  const title = body.split(/\r?\n/).find(line => line.trim())?.trim().replace(/^#+\s*/, '') || 'Untitled';
  const prose = body.replace(/```[\s\S]*?(?:```|$)|~~~[\s\S]*?(?:~~~|$)|`[^`\n]*`/g, ' ');
  return {
    id, path, body, modified, pinned, title, ...(changeTag ? { changeTag } : {}),
    folder: path.split('/').slice(0, -1).join('/'),
    tags: [...new Set([...prose.matchAll(/(?:^|\s)#(\p{L}[\p{L}\p{N}_/-]*)/gu)].map(match => match[1]))].sort(),
    links: [...new Set([...prose.matchAll(wikiPattern())].map(match => titleKey(match[1])))],
  };
}

// Matches the native NoteStore.uniquePath: "Untitled.md", then "Untitled 2.md", compared case-insensitively.
export function uniquePath(notes: Note[], folder: string, base = 'Untitled'): string {
  const taken = new Set(notes.map(note => note.path.toLowerCase()));
  const path = (name: string) => folder ? `${folder}/${name}.md` : `${name}.md`;
  let candidate = path(base);
  for (let n = 2; taken.has(candidate.toLowerCase()); n++) candidate = path(`${base} ${n}`);
  return candidate;
}

// Same as native Conflict.copyBody: the first non-blank line gets " (conflict copy)".
export function conflictCopy(body: string): string {
  const lines = body.split('\n');
  const i = lines.findIndex(line => line.trim());
  if (i < 0) return '# Untitled (conflict copy)\n';
  lines[i] = `${lines[i].trim()} (conflict copy)`;
  return lines.join('\n');
}

export const isTrashed = (note: Note) => note.path.startsWith('_Trash/');

export function matchesNote(note: Note, filter: string, query: string): boolean {
  if (isTrashed(note) !== (filter === 'trash')) return false;
  if (filter === 'pinned' && !note.pinned) return false;
  if (filter === 'tasks' && !/^\s*[-+*]\s+\[ \]/m.test(note.body)) return false;
  if (filter.startsWith('folder:')) {
    const folder = filter.slice(7);
    if (note.folder !== folder && !note.folder.startsWith(`${folder}/`)) return false;
  }
  if (filter.startsWith('tag:')) {
    const tag = filter.slice(4);
    if (!note.tags.some(value => value === tag || value.startsWith(`${tag}/`))) return false;
  }
  return titleKey(`${note.path}\n${note.body}`).includes(titleKey(query));
}
