// Unified cross-platform folder & integration icon catalog (Lucide, ISC license).
// Canonical source of truth: `shared/folder-icons.json` (verified in test/editor.test.ts against Swift + JSON).

export type FolderIconSpec = { id: string; label: string; paths: readonly string[] };

export const fallbackFolderIconID = 'folder';

export const folderIconDefaults: Record<string, string> = {
  repositories: 'code',
  github: 'code',
  gitlab: 'git-branch',
  dev: 'laptop',
  crutch: 'mic',
  work: 'briefcase',
  prompts: 'message-square',
  recipes: 'utensils',
  'house projects': 'hammer',
  'home maintenance': 'bell',
  band: 'music',
};

export const folderIconCatalog: readonly FolderIconSpec[] = [
  { id: 'folder', label: 'Folder', paths: [
    'M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z',
  ] },
  { id: 'mic', label: 'Microphone', paths: [
    'M12 2a3 3 0 0 0-3 3v7a3 3 0 0 0 6 0V5a3 3 0 0 0-3-3Z',
    'M19 10v2a7 7 0 0 1-14 0v-2',
    'M12 19v3',
  ] },
  { id: 'code', label: 'Code', paths: [
    'M16 18l6-6-6-6',
    'M8 6l-6 6 6 6',
  ] },
  { id: 'git-branch', label: 'Git Branch', paths: [
    'M6 3v12',
    'M18 9a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z',
    'M6 21a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z',
    'M18 9a9 9 0 0 1-9 9',
  ] },
  { id: 'laptop', label: 'Laptop', paths: [
    'M20 16V7a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v9m16 0H4m16 0 1.28 2.55a1 1 0 0 1-.9 1.45H3.62a1 1 0 0 1-.9-1.45L4 16',
  ] },
  { id: 'briefcase', label: 'Briefcase', paths: [
    'M16 20V4a2 2 0 0 0-2-2h-4a2 2 0 0 0-2 2v16',
    'M4 6h16a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H4a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2Z',
  ] },
  { id: 'message-square', label: 'Prompts', paths: [
    'M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2Z',
  ] },
  { id: 'utensils', label: 'Recipes', paths: [
    'M3 2v7c0 1.1.9 2 2 2h4a2 2 0 0 0 2-2V2',
    'M7 2v20',
    'M21 15V2a5 5 0 0 0-5 5v6c0 1.1.9 2 2 2h3Zm0 0v7',
  ] },
  { id: 'hammer', label: 'Projects', paths: [
    'M15 12l-8.373 8.373a1 1 0 1 1-3-3L12 9',
    'M18 15l4-4',
    'M21.5 11.5l-1.914-1.914A2 2 0 0 1 19 8.172V7l-2.26-2.26a6 6 0 0 0-4.202-1.756L9 2.96l.92.82A6.18 6.18 0 0 1 12 8.4V10l2 2h1.172a2 2 0 0 1 1.414.586L18.5 14.5',
  ] },
  { id: 'bell', label: 'Reminders', paths: [
    'M6 8a6 6 0 0 1 12 0c0 7 3 9 3 9H3s3-2 3-9',
    'M10.3 21a1.94 1.94 0 0 0 3.4 0',
  ] },
  { id: 'music', label: 'Music', paths: [
    'M9 18V5l12-2v13',
    'M9 18a3 3 0 1 1-6 0 3 3 0 0 1 6 0Z',
    'M21 16a3 3 0 1 1-6 0 3 3 0 0 1 6 0Z',
  ] },
  { id: 'book-open', label: 'Reading', paths: [
    'M2 3h6a4 4 0 0 1 4 4v14a3 3 0 0 0-3-3H2Z',
    'M22 3h-6a4 4 0 0 0-4 4v14a3 3 0 0 1 3-3h7Z',
  ] },
  { id: 'bookmark', label: 'Bookmark', paths: [
    'M19 21l-7-4-7 4V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2Z',
  ] },
  { id: 'calendar', label: 'Calendar', paths: [
    'M8 2v4',
    'M16 2v4',
    'M5 4h14a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2Z',
    'M3 10h18',
  ] },
  { id: 'camera', label: 'Camera', paths: [
    'M14.5 4h-5L7 7H4a2 2 0 0 0-2 2v9a2 2 0 0 0 2 2h16a2 2 0 0 0 2-2V9a2 2 0 0 0-2-2h-3l-2.5-3Z',
    'M12 16a3 3 0 1 0 0-6 3 3 0 0 0 0 6Z',
  ] },
  { id: 'compass', label: 'Explore', paths: [
    'M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20Z',
    'M16.24 7.76l-2.12 6.36-6.36 2.12 2.12-6.36 6.36-2.12Z',
  ] },
  { id: 'database', label: 'Database', paths: [
    'M12 8c4.97 0 9-1.34 9-3s-4.03-3-9-3-9 1.34-9 3 4.03 3 9 3Z',
    'M3 5v14c0 1.66 4.03 3 9 3s9-1.34 9-3V5',
    'M3 12c0 1.66 4.03 3 9 3s9-1.34 9-3',
  ] },
  { id: 'file-text', label: 'Document', paths: [
    'M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7Z',
    'M14 2v4a2 2 0 0 0 2 2h4',
    'M10 9H8',
    'M16 13H8',
    'M16 17H8',
  ] },
  { id: 'flame', label: 'Ideas', paths: [
    'M8.5 14.5A2.5 2.5 0 0 0 11 12c0-1.38-.5-2-1-3-1.072-2.143-.224-4.054 2-6 .5 2.5 2 4.9 4 6.5 2 1.6 3 3.5 3 5.5a7 7 0 1 1-14 0c0-1.153.433-2.294 1-3a2.5 2.5 0 0 0 2.5 2.5Z',
  ] },
  { id: 'globe', label: 'Web', paths: [
    'M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20Z',
    'M12 2a14.5 14.5 0 0 0 0 20 14.5 14.5 0 0 0 0-20',
    'M2 12h20',
  ] },
  { id: 'heart', label: 'Personal', paths: [
    'M19 14c1.49-1.46 3-3.21 3-5.5A5.5 5.5 0 0 0 16.5 3c-1.76 0-3 .5-4.5 2-1.5-1.5-2.74-2-4.5-2A5.5 5.5 0 0 0 2 8.5c0 2.3 1.5 4.05 3 5.5l7 7Z',
  ] },
  { id: 'home', label: 'Home', paths: [
    'M15 21v-8a1 1 0 0 0-1-1h-4a1 1 0 0 0-1 1v8',
    'M3 10a2 2 0 0 1 .709-1.528l7-5.999a2 2 0 0 1 2.582 0l7 5.999A2 2 0 0 1 21 10v9a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2Z',
  ] },
  { id: 'lightbulb', label: 'Lightbulb', paths: [
    'M15 14c.2-1 .7-1.7 1.5-2.5 1-.9 1.5-2.2 1.5-3.5A6 6 0 0 0 6 8c0 1 .2 2.2 1.5 3.5.7.7 1.3 1.5 1.5 2.5',
    'M9 18h6',
    'M10 22h4',
  ] },
  { id: 'rocket', label: 'Launch', paths: [
    'M4.5 16.5c-1.5 1.26-2 5-2 5s3.74-.5 5-2c.71-.84.7-2.13-.09-2.91a2.18 2.18 0 0 0-2.91-.09Z',
    'M12 15l-3-3a22 22 0 0 1 2-3.95A12.88 12.88 0 0 1 22 2c0 2.72-.78 7.5-6 11a22.35 22.35 0 0 1-4 2Z',
    'M9 12H4s.55-3.03 2-4c1.62-1.08 5 0 5 0',
    'M12 15v5s3.03-.55 4-2c1.08-1.62 0-5 0-5',
  ] },
  { id: 'star', label: 'Star', paths: [
    'M12 2l3.09 6.26L22 9.27l-5 4.87 1.18 6.88L12 17.77l-6.18 3.25L7 14.14 2 9.27l6.91-1.01L12 2Z',
  ] },
  { id: 'terminal', label: 'Terminal', paths: [
    'M4 17l6-6-6-6',
    'M12 19h8',
  ] },
];

const iconByID = new Map<string, FolderIconSpec>(folderIconCatalog.map(spec => [spec.id, spec]));

export const isValidFolderIconID = (id: unknown): id is string =>
  typeof id === 'string' && /^[a-z][a-z0-9-]{0,31}$/.test(id);

export function resolveFolderIconID(folder: string, overrides?: Record<string, string>): string {
  const explicit = overrides?.[folder];
  if (explicit && iconByID.has(explicit)) return explicit;
  const lower = folder.toLowerCase();
  if (folderIconDefaults[lower]) return folderIconDefaults[lower];
  const top = lower.split('/')[0];
  if (folderIconDefaults[top]) return folderIconDefaults[top];
  return fallbackFolderIconID;
}

export function folderIconPaths(iconID: string): readonly string[] {
  return (iconByID.get(iconID) ?? iconByID.get(fallbackFolderIconID)!).paths;
}
