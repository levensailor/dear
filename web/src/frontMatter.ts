// YAML front matter: a `---` block that starts the note. It lives in the markdown body, so it syncs as written and every
// edit here leaves its bytes alone. Mirrors Dear/Model/FrontMatter.swift; both check shared/frontmatter-fixtures.json.
import { leadingHeading } from './markdownTree.ts';

export type FrontMatterValue = string | string[];
export type FrontMatterProperty = { key: string; value: FrontMatterValue };
export type TitleParts = { front: string; heading: string; rest: string };

const fence = /^---[ \t]*\r?\n(?:[\s\S]*?\r?\n)?---[ \t]*(?:\r?\n|$)/;
const keyLine = /^([^\s#:'"-][^:]*?)[ \t]*:(?:[ \t]+(.*?))?[ \t]*$/;
const listItem = /^-(?:[ \t]|$)/;
const tagShape = /^\p{L}[\p{L}\p{N}_/-]*$/u;

/** The leading `---` block, fences and final line break included, and everything after it. */
export function splitFrontMatter(body: string): { head: string; rest: string } {
  const head = fence.exec(body)?.[0] ?? '';
  return { head, rest: body.slice(head.length) };
}

const embeddedImage = /^image[ \t]*:[ \t]*["']?data:/;

/** The note as a share link publishes it. A photo held in front matter, such as a Wish List item's retailer thumbnail, stays in private iCloud. */
export function shareBody(body: string): string {
  const { head, rest } = splitFrontMatter(body);
  if (!head) return body;
  return head.split('\n').filter(line => !embeddedImage.test(line)).join('\n') + rest;
}

const escapes: Record<string, string> = { n: '\n', r: '\r', t: '\t', '"': '"', '\\': '\\' };

function scalar(raw: string): string {
  const text = raw.trim();
  if (text.length >= 2 && text.startsWith('"') && text.endsWith('"')) return text.slice(1, -1).replace(/\\(["\\nrt])/g, (_, code: string) => escapes[code]);
  if (text.length >= 2 && text.startsWith("'") && text.endsWith("'")) return text.slice(1, -1).replace(/''/g, "'");
  return text.replace(/(?:^|[ \t])#.*$/, '').trim();
}

function value(raw: string): FrontMatterValue {
  const text = raw.trim();
  if (text.startsWith('[') && text.endsWith(']')) return text.slice(1, -1).split(',').map(scalar).filter(Boolean);
  return scalar(text);
}

/** Top-level keys in order. Lists stay lists; folded text, block text, and nested maps become one line for display. */
export function frontMatterProperties(head: string): FrontMatterProperty[] {
  if (!head) return [];
  const lines = head.split(/\r?\n/);
  let close = lines.length - 1;
  while (close > 0 && lines[close].trimEnd() !== '---') close -= 1;
  const out: FrontMatterProperty[] = [];
  for (let i = 1; i < close; i++) {
    const match = keyLine.exec(lines[i]);
    if (!match) continue;
    const raw = match[2] ?? '';
    const nested: string[] = [];
    while (i + 1 < close && (!lines[i + 1].trim() || /^[ \t]/.test(lines[i + 1]) || (!raw && listItem.test(lines[i + 1])))) nested.push(lines[++i]);
    const block = nested.map(line => line.trim()).filter(line => line && !line.startsWith('#'));
    let parsed: FrontMatterValue;
    if (/^[|>][+-]?\d*$/.test(raw)) parsed = block.join(raw.startsWith('|') ? '\n' : ' ');
    else if (raw) parsed = value([raw, ...block].join(' '));
    else if (block.length && block.every(line => listItem.test(line))) parsed = block.map(line => scalar(line.slice(1))).filter(Boolean);
    else parsed = block.join(', ');
    out.push({ key: match[1], value: parsed });
  }
  return out;
}

/** Read a single-line field from integration metadata, ignoring folded and block values. */
export function frontField(body: string, key: string): string | undefined {
  const block = body.match(/^---\r?\n([\s\S]*?)\r?\n---/);
  const line = block?.[1].match(new RegExp(`^${key}:[ \\t]*(.*)$`, 'm'));
  const value = line?.[1].trim().replace(/^['"]|['"]$/g, '');
  if (!value || value === '>' || value === '|') return undefined;
  return value;
}

export const frontMatterText = (value: FrontMatterValue) => Array.isArray(value) ? value.join(', ') : value;

/** The `title` key, on one line, or ''. */
export function frontMatterTitle(properties: FrontMatterProperty[]): string {
  const found = properties.find(property => property.key === 'title');
  return found ? frontMatterText(found.value).replace(/\s+/g, ' ').trim() : '';
}

/** `tags` (or `tag`) as a list, a comma list, or words. A leading # is dropped and anything that is not a tag is skipped. */
export function frontMatterTags(properties: FrontMatterProperty[]): string[] {
  const raw = properties.filter(property => property.key === 'tags' || property.key === 'tag')
    .flatMap(({ value }) => Array.isArray(value) ? value : value.split(value.includes(',') ? ',' : /\s+/));
  return [...new Set(raw.map(tag => tag.trim().replace(/^#/, '')).filter(tag => tagShape.test(tag)))];
}

/** Properties for the rendered view's strip. The note title already shows in the header, so `title` never repeats here. */
export function frontMatterStrip(properties: FrontMatterProperty[]): { tags: string[]; rows: { key: string; text: string }[] } {
  return {
    tags: frontMatterTags(properties),
    rows: properties.filter(property => property.key !== 'title' && property.key !== 'tags' && property.key !== 'tag')
      .map(property => ({ key: property.key, text: frontMatterText(property.value) })).filter(row => row.text),
  };
}

const controls = /[\u0000-\u001f\u007f\u2028\u2029]/;
const plainSafe = (text: string) => !/^[-?:,[\]{}#&*!|>'"%@`]|: | #|:$/.test(text) && !controls.test(text) && text.trim() === text
  && !/^(?:true|false|yes|no|on|off|null|~|[-+]?(?:\d[\d_]*)?\.?\d+(?:e[-+]?\d+)?)$/i.test(text);

/**
 * One front matter value on one line. Line breaks and tabs become `\n`, `\r`, and `\t` inside double quotes, and other
 * control characters are dropped, so a value can never start another key or close the block with `---`.
 */
export function yamlString(text: string): string {
  if (plainSafe(text)) return text;
  const escaped = text.replace(/[\\"]/g, '\\$&').replace(/\n/g, '\\n').replace(/\r/g, '\\r').replace(/\t/g, '\\t').replace(/[\u0000-\u001f\u007f\u2028\u2029]/g, '');
  return `"${escaped}"`;
}

/** The block with its `title` line set to `title`. */
function withFrontMatterTitle(head: string, title: string): string {
  const lines = head.split('\n');
  const index = lines.findIndex((line, i) => i > 0 && /^title[ \t]*:/.test(line));
  if (index < 0) return head;
  const cr = lines[index].endsWith('\r') ? '\r' : '';
  let end = index + 1;
  while (end < lines.length && /^[ \t]+\S/.test(lines[end])) end += 1;
  lines.splice(index, end - index, `title: ${yamlString(title)}${cr}`);
  return lines.join('\n');
}

/** The first line under the front matter, and whether the front matter `title` names the note instead. */
function titleLine(body: string) {
  const { head, rest } = splitFrontMatter(body);
  const lines = rest.split('\n');
  const index = lines.findIndex(line => line.trim());
  const first = index < 0 ? '' : lines[index].trim();
  const fromFront = !head || leadingHeading(lines) ? '' : frontMatterTitle(frontMatterProperties(head));
  return { head, rest, lines, index, first, fromFront };
}

/** A heading under the front matter names the note. Otherwise the front matter `title` does, then the first line. */
export function noteTitle(body: string): string {
  const { first, fromFront } = titleLine(body);
  return fromFront || first.replace(/^#+\s*/, '') || 'Untitled';
}

/** Tags written in the front matter. */
export function noteFrontMatterTags(body: string): string[] {
  const { head } = splitFrontMatter(body);
  return head ? frontMatterTags(frontMatterProperties(head)) : [];
}

/** Puts `title` where the note's title comes from. A heading keeps its level. An empty note becomes a heading. */
export function retitled(body: string, title: string): string {
  const name = title.replace(/[\r\n]+/g, ' ').trim();
  if (!name) return body;
  const { head, rest, lines, index, first, fromFront } = titleLine(body);
  if (fromFront) return withFrontMatterTitle(head, name) + rest;
  if (index < 0) return `${head}# ${name}\n`;
  const hashes = /^(#{1,6})(?=[ \t])/.exec(first);
  const cr = lines[index].endsWith('\r') ? '\r' : '';
  lines[index] = (hashes ? `${hashes[1]} ${name}` : name) + cr;
  return head + lines.join('\n');
}

/** The same note retitled "<title> (conflict copy)", wherever its title comes from. */
export function conflictCopyBody(body: string): string {
  const { head, rest, lines, index, fromFront } = titleLine(body);
  if (fromFront) return withFrontMatterTitle(head, `${fromFront} (conflict copy)`) + rest;
  if (index < 0) return `${head}# Untitled (conflict copy)\n`;
  const cr = lines[index].endsWith('\r') ? '\r' : '';
  lines[index] = `${lines[index].trim()} (conflict copy)${cr}`;
  return head + lines.join('\n');
}

/** Front matter, then the blank lines and heading the title field shows, then everything below. Joined, they are the note. */
export function titleParts(body: string): TitleParts {
  const { head, rest } = splitFrontMatter(body);
  const lines = rest.split('\n');
  const index = leadingHeading(lines)?.last;
  if (index === undefined) return { front: head, heading: '', rest };
  let heading = lines.slice(0, index + 1).join('\n');
  if (index + 1 < lines.length) heading += '\n';
  return { front: head, heading, rest: lines.slice(index + 1).join('\n') };
}

/** What the source view edits: the whole note except the title heading. Front matter stays, as written. */
export function sourceText(body: string): string {
  const parts = titleParts(body);
  return parts.front + parts.rest;
}

/** Text below a title heading. A heading that ends the note has no newline, and text must not join its line. */
export function underHeading(heading: string, rest: string): string {
  return heading && rest && !heading.endsWith('\n') ? `${heading}\n${rest}` : heading + rest;
}

/** The note after a source view edit: the title heading goes back under whatever front matter the edit left. */
export function fromSourceText(body: string, edited: string): string {
  const { heading } = titleParts(body);
  if (!heading) return edited;
  const split = splitFrontMatter(edited);
  return split.head + underHeading(heading, split.rest);
}
