import { skillName, type Note } from './library.ts';

export const skillFileLimit = 512;
export const skillByteLimit = 16 * 1024 * 1024;
export const skillBinaryMark = 'dear-skill-binary:\n';

export type SkillFile = { relative: string; body: string };

/** The Skills folder a note belongs to, or empty when the note is not a skill. */
export function skillRootOf(folder: string): string {
  const top = folder.split('/')[0] ?? '';
  return /^Skills(?: \d+)?$/.test(top) ? top : '';
}

/** A skill's SKILL.md note sits in the Skills folder itself. */
export function isSkillRootNote(note: Note): boolean {
  const root = skillRootOf(note.folder);
  return !!root && note.folder === root;
}

/** A companion file lives under Skills/<skill>/…. */
export function isSkillFileNote(note: Note): boolean {
  const root = skillRootOf(note.folder);
  return !!root && note.folder !== root;
}

/** Folder names that identify this skill: the front-matter name and the note file name. */
export function skillKeys(note: Note): string[] {
  const file = note.path.split('/').pop()?.replace(/\.md$/i, '') ?? '';
  const named = skillName(note.body) ?? '';
  return [...new Set([named, file].filter(Boolean))];
}

/** Disk file name for a companion note. The note path always ends in .md. */
export function skillDiskName(note: Note): string {
  const base = note.path.split('/').pop() ?? '';
  return base.replace(/\.md$/i, '');
}

/** Path inside the skill folder, such as SKILL.md or scripts/validate.py. */
export function skillRelativePath(note: Note): string {
  if (isSkillRootNote(note)) return 'SKILL.md';
  const root = skillRootOf(note.folder);
  if (!root) return '';
  const rest = note.folder.slice(root.length + 1);
  const skill = rest.split('/')[0] ?? '';
  const inside = rest.slice(skill.length).replace(/^\//, '');
  const name = skillDiskName(note);
  return inside ? `${inside}/${name}` : name;
}

/** Companion notes that belong to this skill. */
export function skillCompanions(skill: Note, notes: readonly Note[]): Note[] {
  if (!isSkillRootNote(skill)) return [];
  const keys = new Set(skillKeys(skill).map(key => key.toLowerCase()));
  const root = skill.folder;
  return notes.filter(note => {
    if (note.id === skill.id || note.folder === root) return false;
    if (!note.folder.startsWith(`${root}/`)) return false;
    const skillFolder = note.folder.slice(root.length + 1).split('/')[0] ?? '';
    return keys.has(skillFolder.toLowerCase());
  });
}

/** Note path for a file inside a skill. SKILL.md stays the skill note in the Skills folder. */
export function skillNotePath(root: string, skill: string, relative: string): string {
  if (relative === 'SKILL.md') return `${root}/${skill}.md`;
  const parts = relative.split('/').filter(Boolean);
  const name = parts.pop() ?? 'file';
  const folder = [root, skill, ...parts].join('/');
  return `${folder}/${name}.md`;
}

export function skillFileFolder(root: string, skill: string, relative: string): string {
  const parts = relative.split('/').filter(Boolean);
  parts.pop();
  return [root, skill, ...parts].join('/');
}

export function skillFileBase(relative: string): string {
  return relative.split('/').pop() ?? relative;
}

/** One directory listing for the folder navigator. */
export function skillEntries(files: readonly string[], folder: string): { name: string; path: string; directory: boolean }[] {
  const prefix = folder ? `${folder}/` : '';
  const seen = new Map<string, boolean>();
  for (const file of files) {
    if (folder && file !== folder && !file.startsWith(prefix)) continue;
    const rest = folder ? file.slice(prefix.length) : file;
    if (!rest) continue;
    const name = rest.split('/')[0] ?? '';
    if (!name) continue;
    const directory = rest.includes('/');
    if (!seen.has(name) || directory) seen.set(name, directory || seen.get(name) === true);
  }
  return [...seen.entries()]
    .map(([name, directory]) => ({ name, path: folder ? `${folder}/${name}` : name, directory }))
    .sort((a, b) => (a.directory === b.directory ? a.name.localeCompare(b.name) : a.directory ? -1 : 1));
}

export function isSkillBinary(body: string): boolean {
  return body.startsWith(skillBinaryMark);
}

export function skillBinaryBody(bytes: Uint8Array): string {
  let binary = '';
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return skillBinaryMark + btoa(binary);
}

export function skillBinaryBytes(body: string): Uint8Array | null {
  if (!isSkillBinary(body)) return null;
  try {
    const raw = atob(body.slice(skillBinaryMark.length).replace(/\s+/g, ''));
    const bytes = new Uint8Array(raw.length);
    for (let i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
    return bytes;
  } catch {
    return null;
  }
}

export function skillImageName(name: string): boolean {
  return /\.(png|jpe?g|gif|webp|bmp|ico)$/i.test(name);
}

export const skillTemplateFiles: SkillFile[] = [
  { relative: 'references/guidelines.md', body: '# Guidelines\n\nAdd reference material this skill should load only when needed.\n' },
  { relative: 'assets/template.md', body: '# Template\n\nReplace this with a template the skill fills in.\n' },
  { relative: 'scripts/validate.py', body: '#!/usr/bin/env python3\n"""Validate this skill\'s output."""\n\n\ndef main() -> None:\n    print("ok")\n\n\nif __name__ == "__main__":\n    main()\n' },
];

export function validSkillSegment(part: string): boolean {
  return !!part && !part.startsWith('.') && !part.includes('/') && !part.includes('\\') && !part.includes('\0') && part !== '..';
}

export function validSkillRelative(relative: string): boolean {
  const parts = relative.split('/');
  return parts.length > 0 && parts.every(validSkillSegment);
}
