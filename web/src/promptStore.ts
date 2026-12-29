import { mergeConfig, type PromptConfig } from './promptCatalog.ts';
import { promptProjectFields, promptProjectName, promptSecretFields, promptSecretName, type CloudPromptProject, type CloudPromptSecret } from './cloudSchema.ts';
import { saveCompanion, type PrivateDatabase } from './cloud.ts';

const projectsKey = 'dear.promptProjects';
const secretsKey = 'dear.promptSecrets';
const tagsKey = 'dear.promptTags';

type StoredProject = { config: PromptConfig; modified: number };
type StoredSecret = { value: string; modified: number };

function readJSON<T>(key: string, fallback: T): T {
  try { return JSON.parse(localStorage.getItem(key) ?? '') as T; } catch { return fallback; }
}

function writeJSON(key: string, value: unknown) {
  localStorage.setItem(key, JSON.stringify(value));
}

let projects = readJSON<Record<string, StoredProject>>(projectsKey, {});
let secrets = readJSON<Record<string, StoredSecret>>(secretsKey, {});
let tags = readJSON<Record<string, string>>(tagsKey, {});
const listeners = new Set<() => void>();

function emit() { for (const listener of listeners) listener(); }

export function subscribePrompts(listener: () => void): () => void {
  listeners.add(listener);
  return () => { listeners.delete(listener); };
}

export function promptConfig(noteId: string): PromptConfig {
  return mergeConfig(projects[noteId.toUpperCase()]?.config);
}

export function promptSecret(noteId: string, path: string): string {
  return secrets[`${noteId.toUpperCase()}|${path}`]?.value ?? '';
}

export function promptHasSecrets(noteId: string): Record<string, boolean> {
  const found: Record<string, boolean> = {};
  const prefix = `${noteId.toUpperCase()}|`;
  for (const [key, row] of Object.entries(secrets)) {
    if (key.startsWith(prefix) && row.value) found[key.slice(prefix.length)] = true;
  }
  return found;
}

export function savePromptConfig(noteId: string, config: PromptConfig) {
  const id = noteId.toUpperCase();
  projects[id] = { config: mergeConfig(config), modified: Date.now() };
  writeJSON(projectsKey, projects);
  emit();
}

export function savePromptSecret(noteId: string, path: string, value: string) {
  const key = `${noteId.toUpperCase()}|${path}`;
  if (!value) delete secrets[key];
  else secrets[key] = { value, modified: Date.now() };
  writeJSON(secretsKey, secrets);
  emit();
}

export function receivePromptRecords(projectsIn: Map<string, CloudPromptProject> | undefined, secretsIn: Map<string, CloudPromptSecret> | undefined) {
  let changed = false;
  for (const row of projectsIn?.values() ?? []) {
    const current = projects[row.noteId];
    if (current && current.modified > row.modified) continue;
    projects[row.noteId] = { config: mergeConfig(row.config), modified: row.modified };
    if (row.tag) tags[promptProjectName(row.noteId)] = row.tag;
    changed = true;
  }
  for (const row of secretsIn?.values() ?? []) {
    const key = `${row.noteId}|${row.path}`;
    const current = secrets[key];
    if (current && current.modified > row.modified) continue;
    if (!row.value) delete secrets[key];
    else secrets[key] = { value: row.value, modified: row.modified };
    if (row.tag) tags[promptSecretName(row.noteId, row.path)] = row.tag;
    changed = true;
  }
  if (!changed) return;
  writeJSON(projectsKey, projects);
  writeJSON(secretsKey, secrets);
  writeJSON(tagsKey, tags);
  emit();
}

export async function pushPromptConfig(database: PrivateDatabase, noteId: string) {
  const id = noteId.toUpperCase();
  const row = projects[id];
  if (!row) return;
  const name = promptProjectName(id);
  const saved = await saveCompanion(database, {
    recordName: name,
    recordType: 'PromptProject',
    recordChangeTag: tags[name],
    fields: promptProjectFields(id, row.config, row.modified),
  }, { zoneName: 'Notes' });
  if (saved?.recordChangeTag) {
    tags[name] = saved.recordChangeTag;
    writeJSON(tagsKey, tags);
  }
}

export async function pushPromptSecret(database: PrivateDatabase, noteId: string, path: string) {
  const id = noteId.toUpperCase();
  const name = promptSecretName(id, path);
  const value = promptSecret(id, path);
  const saved = await saveCompanion(database, {
    recordName: name,
    recordType: 'PromptSecret',
    recordChangeTag: tags[name],
    fields: promptSecretFields(id, path, value, Date.now()),
  }, { zoneName: 'Notes' });
  if (saved?.recordChangeTag) {
    tags[name] = saved.recordChangeTag;
    writeJSON(tagsKey, tags);
  }
}
