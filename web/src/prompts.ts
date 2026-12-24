import type { Note } from './library.ts';
import { leadingHeading, markdownHeadings } from './markdownTree.ts';

// Same rules as Dear/Integrations/PromptTemplate.swift, checked by shared/prompt-fixtures.json.

export const untitledPrompt = 'Untitled prompt';
/** A copy made this long after a prompt copy can still be saved as that prompt's result. */
export const resultWindowMs = 10 * 60 * 1000;
/** Shorter copies are treated as a name or a link, not an answer. */
export const resultMinLength = 80;

const promptRoot = /^Prompts(?: \d+)?$/;
const variable = /\{\{\s*([^{}\r\n]+?)\s*\}\}/g;
const heading = /^#{1,6}(?:\s+|$)/;

export type ClipKind = 'email' | 'url' | 'error' | 'code';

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

export function promptBody(title: string, template: string, results = ''): string {
  const name = title.replace(/[\r\n]+/g, ' ').trim() || untitledPrompt;
  const base = `# ${name}\n\n${template.replaceAll('\r\n', '\n')}`;
  const saved = results.replaceAll('\r\n', '\n').trim();
  return saved ? `${base.trimEnd()}\n\n## Results\n\n${saved}` : base;
}

function promptLines(body: string): { title: string; lines: string[]; results: string[] } {
  const text = body.replaceAll('\r\n', '\n');
  const lines = text.split('\n');
  const blank = (line: string) => !line.trim();
  let title = '';
  let start = lines.findIndex(line => !blank(line));
  if (start < 0) start = lines.length;
  const leading = leadingHeading(lines);
  if (leading) {
    const first = lines[leading.first].trim();
    title = leading.last === leading.first ? first.replace(heading, '').trim() : first;
    start = leading.last + 1;
  }
  while (start < lines.length && blank(lines[start])) start += 1;
  const split = markdownHeadings(text).find(found => found.level === 2 && found.text === 'Results' && found.first >= start);
  return split
    ? { title, lines: lines.slice(start, split.first), results: lines.slice(split.last + 1) }
    : { title, lines: lines.slice(start), results: [] };
}

export function readPrompt(note: Pick<Note, 'title' | 'body'>): { title: string; template: string } {
  const parts = promptLines(note.body);
  const title = parts.title || (note.title === 'Untitled' ? '' : note.title);
  return { title: title || untitledPrompt, template: parts.lines.join('\n').trimEnd() };
}

/** Saved answers under the prompt's `## Results` heading, newest first. */
export function promptResults(body: string): string {
  return promptLines(body).results.join('\n').trim();
}

/** One saved answer, with the values that produced it, placed above the earlier ones. */
export function addPromptResult(previous: string, stamp: string, values: readonly (readonly [string, string])[], text: string): string {
  const lines = [`### ${stamp}`];
  const shown = values.filter(([, value]) => value.trim()).map(([name, value]) => `- **${name}**: ${value.replace(/\s+/g, ' ').trim()}`);
  if (shown.length) lines.push('', ...shown);
  lines.push('', text.replaceAll('\r\n', '\n').trim());
  const entry = lines.join('\n');
  const earlier = previous.replaceAll('\r\n', '\n').trim();
  return earlier ? `${entry}\n\n${earlier}` : entry;
}

/** Local `YYYY-MM-DD HH:mm`, the heading of a saved result. */
export function resultStamp(date: Date): string {
  const two = (value: number) => String(value).padStart(2, '0');
  return `${date.getFullYear()}-${two(date.getMonth() + 1)}-${two(date.getDate())} ${two(date.getHours())}:${two(date.getMinutes())}`;
}

/** The newest long copy made within the window after a prompt was copied, if any. Clips are newest first. */
export function resultCandidate(copied: { text: string; at: number }, clips: readonly { text: string; at: number }[]): string | undefined {
  const sent = copied.text.trim();
  for (const clip of clips) {
    const text = clip.text.trim();
    if (clip.at <= copied.at || clip.at - copied.at > resultWindowMs) continue;
    if (text.length < resultMinLength || text === sent) continue;
    return text;
  }
  return undefined;
}

/** What kind of clipboard text a variable wants, from its name. */
export function clipKind(name: string): ClipKind | undefined {
  const key = name.toLowerCase();
  if (/e-?mail/.test(key)) return 'email';
  if (/url|link|href|website/.test(key)) return 'url';
  if (/error|exception|traceback|stack|crash/.test(key)) return 'error';
  if (/code|snippet|diff/.test(key)) return 'code';
  return undefined;
}

export function clipFits(kind: ClipKind, text: string): boolean {
  const value = text.trim();
  switch (kind) {
    case 'email': return /^[^\s@]+@[^\s@]+\.[A-Za-z]{2,}$/.test(value);
    case 'url': return /^https?:\/\/\S+$/i.test(value);
    case 'error': return /(error|exception|traceback|panic|fatal|failed)\b/i.test(value);
    case 'code': return value.includes('\n') && /[{};]|=>|^\s*(def|func|function|class|import|const|let|var|return)\b/m.test(value);
  }
}

/** The newest clipboard text that fits a variable's name. Texts are newest first. */
export function clipFor(name: string, texts: readonly string[]): string | undefined {
  const kind = clipKind(name);
  if (!kind) return undefined;
  return texts.find(text => text.trim() && clipFits(kind, text))?.trim();
}
