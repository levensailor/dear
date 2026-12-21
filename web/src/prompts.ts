import type { Note } from './library.ts';

// Same rules as Dear/Integrations/PromptTemplate.swift, checked by shared/prompt-fixtures.json.

export const untitledPrompt = 'Untitled prompt';

const promptRoot = /^Prompts(?: \d+)?$/;
const variable = /\{\{\s*([^{}\r\n]+?)\s*\}\}/g;
const heading = /^#{1,6}\s+/;

export function isPromptsRoot(folder: string): boolean {
  return promptRoot.test(folder);
}

export function isPromptsFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return integrationFolders.includes(top) && promptRoot.test(top);
}

/** Each `{{name}}` once, in the order it first appears. */
export function promptVariables(template: string): string[] {
  const names: string[] = [];
  for (const match of template.matchAll(variable)) {
    const name = match[1].trim();
    if (name && !names.includes(name)) names.push(name);
  }
  return names;
}

/** Fills every `{{name}}` that has a value. One without a value stays as written. */
export function fillPrompt(template: string, values: Readonly<Record<string, string>>): string {
  return template.replace(variable, (whole, raw: string) => {
    const name = raw.trim();
    const value = name && Object.hasOwn(values, name) ? values[name] : '';
    return value ? value : whole;
  });
}

export function promptBody(title: string, template: string): string {
  const name = title.replace(/[\r\n]+/g, ' ').trim() || untitledPrompt;
  return `# ${name}\n\n${template.replaceAll('\r\n', '\n')}`;
}

export function readPrompt(note: Pick<Note, 'title' | 'body'>): { title: string; template: string } {
  const lines = note.body.replaceAll('\r\n', '\n').split('\n');
  while (lines.length && !lines[0].trim()) lines.shift();
  let title = note.title === 'Untitled' ? '' : note.title;
  if (lines.length && heading.test(lines[0].trim())) {
    const text = lines.shift()!.trim().replace(heading, '').trim();
    if (text) title = text;
  }
  while (lines.length && !lines[0].trim()) lines.shift();
  return { title: title || untitledPrompt, template: lines.join('\n').trimEnd() };
}
