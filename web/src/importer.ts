// Notes from other apps: Markdown files and folders, ZIP exports (Obsidian, Notion, Bear, Lex, Mem), Evernote .enex
// files, and Apple Notes HTML exports. Paprika recipe exports are read separately, by the Recipes board's Import from Paprika.
// The text rules match Dear/Model/ImportFormats.swift and RecipeFormat.swift; shared/import-fixtures.json keeps them in step.
import { isReservedFolder } from './library.ts';
import { imageMarkdown } from './pasteImage.ts';
import { createdTime, photoLine, readPaprikaRecipe, recipeMarker, recipeMarkdown, recipePhoto, recipesFolderName, type RecipeMarker } from './recipes.ts';

export type ImportFile = { path: string; modified: number; read: () => Promise<Uint8Array<ArrayBuffer> | undefined> };
/** `recipe` is set on a Paprika recipe, so a second import updates or skips it instead of adding a copy. */
export type ImportedNote = { folder: string; body: string; modified: number; recipe?: RecipeMarker };
/**
 * `left` counts pictures and attachments that did not fit in a web note. `recipes` counts Paprika exports Import Notes
 * left for the Recipes board.
 */
export type ImportSummary = { notes: ImportedNote[]; images: number; left: number; recipes: number };
/**
 * `recipes` is the folder Paprika recipes go to. `photo` turns a recipe's base64 JPEG into a note picture,
 * smaller when it needs to be; without it the picture is kept only when it already fits.
 */
export type ImportOptions = { recipes?: string; photo?: (base64: string) => Promise<string | undefined> };
export type EnexResource = { mime: string; name: string; data: string };
export type EnexNote = { title: string; created?: number; updated?: number; tags: string[]; content: string; resources: EnexResource[] };
export type HtmlNote = { title: string; created?: number; updated?: number; tags: string[]; body: string };

const noteFile = /\.(?:md|markdown|txt)$/i;
const enexFile = /\.enex$/i;
const htmlFile = /\.html?$/i;
const recipeFile = /\.paprikarecipe$/i;
const paprikaFile = /\.paprikarecipes?$/i;

export function isPaprikaFile(path: string): boolean {
  return paprikaFile.test(path);
}
const imageTypes: Record<string, string> = { png: 'image/png', jpg: 'image/jpeg', jpeg: 'image/jpeg', gif: 'image/gif', webp: 'image/webp' };
/** A CloudKit record holds at most 1 MB, so pictures stop once a note body reaches this size. */
const bodyBudget = 900_000;
const largestImage = 675_000;

function segment(raw: string): string {
  let name = raw.replace(/ [0-9a-f]{32}$/i, '').replace(/[\\:?*"<>|]/g, '-').replace(/^[\s.]+|[\s.]+$/g, '');
  if (name.length > 60) name = name.slice(0, 60).replace(/[\s.]+$/g, '');
  return name;
}

/** A note name from its file. The extension and Notion's 32-character page id come off. */
export function cleanName(file: string): string {
  return segment(file.replace(/\.(?:md|markdown|txt|enex|html?)$/i, '')) || 'Untitled';
}

/** Hidden folders (.obsidian, .trash) and macOS ZIP metadata are not notes. */
export function skipPath(path: string): boolean {
  return path.split('/').some(part => part.startsWith('.') || part === '__MACOSX');
}

/** The Dear folder for an imported file. A top folder named like an integration gets "Imported " in front. */
export function importFolder(path: string): string {
  const parts = path.split('/').slice(0, -1).map(segment).filter(Boolean);
  if (parts.length && (isReservedFolder(parts[0]) || parts[0].toLowerCase() === '_attachments')) parts[0] = `Imported ${parts[0]}`;
  return parts.join('/');
}

const frontMatter = /^---\n[\s\S]*?\n---(?:\n|$)/;

/** The note text with its name as a heading, unless it already starts with one. Front matter stays on top. */
export function titled(name: string, text: string): string {
  const clean = text.replace(/^\uFEFF/, '').replace(/\r\n?/g, '\n');
  let head = frontMatter.exec(clean)?.[0] ?? '';
  const rest = clean.slice(head.length);
  const first = rest.split('\n').find(line => line.trim());
  if (first !== undefined && /^ {0,3}#[ \t]/.test(first)) return clean;
  if (head && !head.endsWith('\n')) head += '\n';
  const title = name.replace(/\s+/g, ' ').trim() || 'Untitled';
  return first === undefined ? `${head}# ${title}\n` : `${head}# ${title}\n\n${rest.replace(/^\n+/, '')}`;
}

const embedPattern = /!\[\[([^\]|#\n]+)(?:#[^\]|\n]*)?(?:\|[^\]\n]*)?\]\]|!\[([^\]\n]*)\]\(\s*(<[^>\n]+>|[^)\s]+)(?:\s+"[^"\n]*")?\s*\)/g;
const pageLink = /(?<!!)\[([^\]\n]*)\]\(\s*(<[^>\n]+>|[^)\s]+)\s*\)/g;
const scheme = /^[a-z][a-z0-9+.-]*:/i;

function unwrap(target: string): string {
  return target.startsWith('<') && target.endsWith('>') ? target.slice(1, -1) : target;
}

function decoded(target: string): string {
  try { return decodeURIComponent(target); } catch { return target; }
}

/** Rewrites picture embeds: Obsidian's `![[file]]` and Markdown's `![alt](path)`. `link` returns new Markdown, or nothing to keep the original. */
export function rewriteEmbeds(body: string, link: (alt: string, target: string) => string | undefined): string {
  return body.replace(embedPattern, (match: string, wiki: string | undefined, alt: string | undefined, path: string | undefined) => {
    if (wiki !== undefined) return link('', wiki.trim()) ?? match;
    const raw = unwrap(path ?? '');
    if (scheme.test(raw)) return match;
    return link(alt ?? '', decoded(raw)) ?? match;
  });
}

function normalize(path: string): string {
  const out: string[] = [];
  for (const part of path.split('/')) {
    if (!part || part === '.') continue;
    if (part === '..') out.pop();
    else out.push(part);
  }
  return out.join('/');
}

/** The file an embed points at: beside the note, from the top of the import, then any file with that name (Obsidian's shortest links). */
export function resolveAttachment(target: string, dir: string, files: readonly string[]): string | undefined {
  for (const path of [normalize(dir ? `${dir}/${target}` : target), normalize(target)]) if (files.includes(path)) return path;
  const name = target.split('/').pop()?.toLowerCase();
  return name ? files.find(file => file.split('/').pop()?.toLowerCase() === name) : undefined;
}

/** Links between exported pages (Notion, or Obsidian with Markdown links) become Dear [[wiki links]]. */
export function noteLinks(body: string): string {
  return body.replace(pageLink, (match: string, _label: string, path: string) => {
    const raw = unwrap(path);
    if (scheme.test(raw)) return match;
    const file = decoded(raw).replace(/#.*$/, '').split('/').pop() ?? '';
    return /\.md$/i.test(file) ? `[[${cleanName(file)}]]` : match;
  });
}

/** Tags as Dear hashtags. Spaces become dashes; a tag must start with a letter. */
export function tagLine(tags: readonly string[]): string {
  const out: string[] = [];
  for (const raw of tags) {
    const tag = raw.trim().replace(/\s+/g, '-').replace(/[^\p{L}\p{N}_/-]/gu, '');
    if (/^\p{L}/u.test(tag) && !out.includes(tag)) out.push(tag);
  }
  return out.map(tag => `#${tag}`).join(' ');
}

/** An ENEX time such as 20260623T190504Z, always UTC. */
export function enexDate(value: string): number | undefined {
  const m = /^(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z$/.exec(value.trim());
  return m ? Date.UTC(Number(m[1]), Number(m[2]) - 1, Number(m[3]), Number(m[4]), Number(m[5]), Number(m[6])) : undefined;
}

const namedEntities: Record<string, string> = { amp: '&', lt: '<', gt: '>', quot: '"', apos: "'", nbsp: ' ' };

export function decodeEntities(text: string): string {
  return text.replace(/&(#x[0-9a-f]+|#[0-9]+|[a-z]+);/gi, (match: string, code: string) => {
    if (code.startsWith('#')) {
      const n = code[1] === 'x' || code[1] === 'X' ? parseInt(code.slice(2), 16) : parseInt(code.slice(1), 10);
      return n > 0 && n <= 0x10ffff && (n < 0xd800 || n > 0xdfff) ? String.fromCodePoint(n) : match;
    }
    return namedEntities[code.toLowerCase()] ?? match;
  });
}

function field(xml: string, tag: string): string | undefined {
  return new RegExp(`<${tag}(?:\\s[^>]*)?>([\\s\\S]*?)</${tag}>`).exec(xml)?.[1];
}

/** The notes in an Evernote export. Each attachment keeps its base64 data; ENML is converted later. */
export function parseEnex(xml: string): EnexNote[] {
  const notes: EnexNote[] = [];
  for (const [, raw] of xml.matchAll(/<note>([\s\S]*?)<\/note>/g)) {
    const box = /<content>\s*(?:<!\[CDATA\[([\s\S]*?)\]\]>|([\s\S]*?))\s*<\/content>/.exec(raw);
    const content = box ? (box[1] ?? decodeEntities(box[2] ?? '')) : '';
    const rest = box ? raw.slice(0, box.index) + raw.slice(box.index + box[0].length) : raw;
    const resources: EnexResource[] = [];
    for (const [, res] of rest.matchAll(/<resource>([\s\S]*?)<\/resource>/g)) {
      resources.push({
        mime: decodeEntities(field(res, 'mime') ?? '').trim(),
        name: decodeEntities(field(res, 'file-name') ?? '').trim(),
        data: (field(res, 'data') ?? '').replace(/\s+/g, ''),
      });
    }
    const meta = rest.replace(/<resource>[\s\S]*?<\/resource>/g, '');
    notes.push({
      title: decodeEntities(field(meta, 'title') ?? '').trim(),
      created: enexDate(field(meta, 'created') ?? ''),
      updated: enexDate(field(meta, 'updated') ?? ''),
      tags: [...meta.matchAll(/<tag>([\s\S]*?)<\/tag>/g)].map(m => decodeEntities(m[1]).trim()).filter(Boolean),
      content,
      resources,
    });
  }
  return notes;
}

const enmlToken = /<!--[\s\S]*?-->|<!\[CDATA\[[\s\S]*?\]\]>|<\?[\s\S]*?\?>|<![^>]*>|<\/?([a-zA-Z][\w:-]*)((?:[^>"']|"[^"]*"|'[^']*')*)>|[^<]+|</g;

function attributes(text: string): Record<string, string> {
  const out: Record<string, string> = {};
  for (const m of text.matchAll(/([\w:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')/g)) out[m[1].toLowerCase()] = decodeEntities(m[2] ?? m[3] ?? '');
  return out;
}

/** Evernote's note XML as Markdown. `media` returns the Markdown for an attachment, found by its MD5 hash. */
export function enmlToMarkdown(enml: string, media: (hash: string, type: string) => string): string {
  let out = '';
  const lists: { ordered: boolean; todo: boolean; n: number }[] = [];
  const links: string[] = [];
  const divs: boolean[] = [];
  let code = 0;
  let hidden = 0;
  const lineStart = () => /^\s*(?:[-*] (?:\[[ x]\] )?|\d+\. )?$/.test(out.slice(out.lastIndexOf('\n') + 1));
  const newline = () => { if (out && !lineStart()) out += '\n'; };
  const blank = () => { newline(); if (out && !out.endsWith('\n\n')) out += '\n'; };
  for (const m of enml.replace(/\r\n?/g, '\n').matchAll(enmlToken)) {
    const raw = m[0];
    const tag = m[1]?.toLowerCase();
    if (!tag) {
      if (raw.startsWith('<') && raw !== '<') continue;
      if (hidden) continue;
      let text = decodeEntities(raw);
      if (!code) {
        text = text.replace(/\s+/g, ' ');
        if (!out || out.endsWith('\n') || out.endsWith(' ')) text = text.replace(/^ /, '');
      }
      out += text;
      continue;
    }
    const closing = raw.startsWith('</');
    const opening = !closing && !raw.endsWith('/>');
    if (tag === 'en-crypt') {
      if (opening) hidden++;
      else if (closing) hidden = Math.max(0, hidden - 1);
      continue;
    }
    if (hidden) continue;
    const attrs: Record<string, string> = closing ? {} : attributes(m[2] ?? '');
    switch (tag) {
      case 'br': out += '\n'; break;
      case 'div':
        if (closing) {
          if (divs.pop()) { newline(); out += '```\n\n'; code = Math.max(0, code - 1); }
          else newline();
        } else if (opening) {
          const block = !code && /en-codeblock\s*:\s*true/.test(attrs.style ?? '');
          divs.push(block);
          if (block) { blank(); out += '```\n'; code++; }
          else if (!code) newline();
        }
        break;
      case 'p': blank(); break;
      case 'pre':
        if (closing) { newline(); out += '```\n\n'; code = Math.max(0, code - 1); }
        else if (opening) { blank(); out += '```\n'; code++; }
        break;
      case 'h1': case 'h2': case 'h3': case 'h4': case 'h5': case 'h6':
        blank();
        if (!closing) out += `${'#'.repeat(Number(tag[1]))} `;
        break;
      case 'b': case 'strong': if (!code) out += '**'; break;
      case 'i': case 'em': if (!code) out += '*'; break;
      case 's': case 'strike': case 'del': if (!code) out += '~~'; break;
      case 'code': if (!code) out += '`'; break;
      case 'a':
        if (closing) { const href = links.pop(); if (href) out += `](${href})`; }
        else if (opening) { const href = attrs.href ?? ''; links.push(href); if (href) out += '['; }
        break;
      case 'ul': case 'ol':
        if (closing) { lists.pop(); if (lists.length) newline(); else blank(); }
        else if (opening) { newline(); lists.push({ ordered: tag === 'ol', todo: /en-todo\s*:\s*true/.test(attrs.style ?? ''), n: 0 }); }
        break;
      case 'li':
        if (closing) { newline(); break; }
        if (out && !out.endsWith('\n')) out += '\n';
        {
          const list = lists[lists.length - 1];
          const indent = '  '.repeat(Math.max(0, lists.length - 1));
          if (list?.todo) out += `${indent}- [${/en-checked\s*:\s*true/.test(attrs.style ?? '') ? 'x' : ' '}] `;
          else if (list?.ordered) { list.n++; out += `${indent}${list.n}. `; }
          else out += `${indent}- `;
        }
        break;
      case 'en-todo':
        if (!closing) out += `${!out || out.endsWith('\n') ? '- ' : ''}[${attrs.checked === 'true' ? 'x' : ' '}] `;
        break;
      case 'hr': blank(); out += '---\n\n'; break;
      case 'en-media': if (!closing) out += media(attrs.hash ?? '', attrs.type ?? ''); break;
      case 'img': if (!closing && /^https?:/i.test(attrs.src ?? '')) out += `![${attrs.alt ?? ''}](${attrs.src})`; break;
      case 'table': newline(); break;
      case 'tr': if (closing) newline(); break;
      case 'td': case 'th': if (opening && out && !out.endsWith('\n')) out += ' | '; break;
    }
  }
  const text = out.split('\n').map(line => line.replace(/[ \t]+$/, '')).join('\n').replace(/\n{3,}/g, '\n\n').replace(/^\n+|\n+$/g, '');
  return text ? `${text}\n` : '';
}

/** An ISO-8601 or ENEX date from an HTML meta tag, in UTC milliseconds. */
export function htmlDate(value: string): number | undefined {
  const s = value.trim();
  if (!s) return undefined;
  const enex = enexDate(s);
  if (enex !== undefined) return enex;
  const m = /^(\d{4})-(\d{2})-(\d{2})(?:[T ](\d{2}):(\d{2})(?::(\d{2}))?(?:\.\d+)?(Z|[+-]\d{2}:?\d{2})?)?$/.exec(s);
  if (!m) return undefined;
  const iso = `${m[1]}-${m[2]}-${m[3]}T${m[4] ?? '00'}:${m[5] ?? '00'}:${m[6] ?? '00'}${m[7] ?? 'Z'}`;
  const ms = Date.parse(iso);
  return Number.isNaN(ms) ? undefined : ms;
}

/** Extracts title, dates, tags, and body HTML from an Apple Notes or generic HTML export. */
export function parseHtmlNote(html: string): HtmlNote {
  const titleMatch = /<title(?:\s[^>]*)?>([\s\S]*?)<\/title>/i.exec(html);
  const title = titleMatch ? decodeEntities(titleMatch[1]).replace(/\s+/g, ' ').trim() : '';
  let created: number | undefined;
  let updated: number | undefined;
  const tags: string[] = [];
  for (const m of html.matchAll(/<meta\b((?:[^>"']|"[^"]*"|'[^']*')*)>/gi)) {
    const attrs = attributes(m[1] ?? '');
    const name = (attrs.name ?? attrs.property ?? '').toLowerCase();
    const content = (attrs.content ?? '').trim();
    if (!content) continue;
    if (name === 'created' || name === 'creation-date' || name === 'date') created ??= htmlDate(content);
    else if (name === 'modified' || name === 'updated' || name === 'modification-date') updated ??= htmlDate(content);
    else if (name === 'keywords' || name === 'tags') {
      for (const part of content.split(',')) {
        const tag = part.trim();
        if (tag && !tags.includes(tag)) tags.push(tag);
      }
    }
  }
  const bodyMatch = /<body(?:\s[^>]*)?>([\s\S]*?)<\/body>/i.exec(html);
  return { title, created, updated, tags, body: bodyMatch ? bodyMatch[1] : html };
}

/** Converts Apple Notes / HTML export markup to Markdown. `media` turns an `<img src>` into Markdown. */
export function htmlToMarkdown(html: string, media: (src: string, alt: string) => string): string {
  let out = '';
  const lists: { ordered: boolean; n: number }[] = [];
  const links: string[] = [];
  let code = 0;
  let hidden = 0;
  let quote = 0;
  const lineStart = () => /^\s*(?:>\s*)*(?:[-*] (?:\[[ x]\] )?|\d+\. )?$/.test(out.slice(out.lastIndexOf('\n') + 1));
  const newline = () => { if (out && !lineStart()) out += '\n'; };
  const blank = () => { newline(); if (out && !out.endsWith('\n\n')) out += '\n'; };
  for (const m of html.replace(/\r\n?/g, '\n').matchAll(enmlToken)) {
    const raw = m[0];
    const tag = m[1]?.toLowerCase();
    if (!tag) {
      if (raw.startsWith('<') && raw !== '<') continue;
      if (hidden) continue;
      let text = decodeEntities(raw);
      if (!code) {
        text = text.replace(/\s+/g, ' ');
        if (!out || out.endsWith('\n') || out.endsWith(' ')) text = text.replace(/^ /, '');
      }
      if (quote && text && (!out || out.endsWith('\n'))) out += '> '.repeat(quote);
      out += text;
      continue;
    }
    const closing = raw.startsWith('</');
    const opening = !closing && !raw.endsWith('/>');
    if (tag === 'head' || tag === 'style' || tag === 'script' || tag === 'noscript') {
      if (opening) hidden++;
      else if (closing) hidden = Math.max(0, hidden - 1);
      continue;
    }
    if (hidden) continue;
    const attrs: Record<string, string> = closing ? {} : attributes(m[2] ?? '');
    switch (tag) {
      case 'br': out += '\n'; break;
      case 'div':
        if (closing) newline();
        else if (opening && !code) newline();
        break;
      case 'p': blank(); break;
      case 'blockquote':
        if (closing) { quote = Math.max(0, quote - 1); blank(); }
        else if (opening) { blank(); quote++; }
        break;
      case 'pre':
        if (closing) { newline(); out += '```\n\n'; code = Math.max(0, code - 1); }
        else if (opening) { blank(); out += '```\n'; code++; }
        break;
      case 'h1': case 'h2': case 'h3': case 'h4': case 'h5': case 'h6':
        blank();
        if (!closing) out += `${'#'.repeat(Number(tag[1]))} `;
        break;
      case 'b': case 'strong': if (!code) out += '**'; break;
      case 'i': case 'em': if (!code) out += '*'; break;
      case 's': case 'strike': case 'del': if (!code) out += '~~'; break;
      case 'code': if (!code) out += '`'; break;
      case 'a':
        if (closing) { const href = links.pop(); if (href) out += `](${href})`; }
        else if (opening) { const href = attrs.href ?? ''; links.push(href); if (href) out += '['; }
        break;
      case 'ul': case 'ol':
        if (closing) { lists.pop(); if (lists.length) newline(); else blank(); }
        else if (opening) { newline(); lists.push({ ordered: tag === 'ol', n: 0 }); }
        break;
      case 'li':
        if (closing) { newline(); break; }
        if (out && !out.endsWith('\n')) out += '\n';
        {
          const list = lists[lists.length - 1];
          const indent = '  '.repeat(Math.max(0, lists.length - 1));
          const cls = (attrs.class ?? '').toLowerCase();
          if (attrs['data-checked'] === 'true' || /\bchecked\b/.test(cls)) out += `${indent}- [x] `;
          else if (attrs['data-checked'] === 'false' || /\bunchecked\b/.test(cls)) out += `${indent}- [ ] `;
          else if (list?.ordered) { list.n++; out += `${indent}${list.n}. `; }
          else out += `${indent}- `;
        }
        break;
      case 'input':
        if (!closing && (attrs.type ?? '').toLowerCase() === 'checkbox') {
          const checked = 'checked' in attrs || /\bchecked\b/i.test(m[2] ?? '');
          if (out.endsWith('- ')) out += `[${checked ? 'x' : ' '}] `;
          else out += `${!out || out.endsWith('\n') ? '- ' : ''}[${checked ? 'x' : ' '}] `;
        }
        break;
      case 'hr': blank(); out += '---\n\n'; break;
      case 'img':
        if (!closing && attrs.src) out += media(attrs.src, attrs.alt ?? '');
        break;
      case 'table': newline(); break;
      case 'tr': if (closing) newline(); break;
      case 'td': case 'th': if (opening && out && !out.endsWith('\n')) out += ' | '; break;
    }
  }
  const text = out.split('\n').map(line => line.replace(/[ \t]+$/, '')).join('\n').replace(/\n{3,}/g, '\n\n').replace(/^\n+|\n+$/g, '');
  return text ? `${text}\n` : '';
}

const md5Shifts = [7, 12, 17, 22, 5, 9, 14, 20, 4, 11, 16, 23, 6, 10, 15, 21];
const md5Constants = Array.from({ length: 64 }, (_, i) => Math.floor(Math.abs(Math.sin(i + 1)) * 2 ** 32) >>> 0);

/** Evernote finds an attachment by the MD5 of its bytes; the browser's crypto API has no MD5. */
export function md5(bytes: Uint8Array): string {
  const length = bytes.length;
  const padded = new Uint8Array(((length + 8) >>> 6) * 64 + 64);
  padded.set(bytes);
  padded[length] = 0x80;
  const view = new DataView(padded.buffer);
  view.setUint32(padded.length - 8, (length * 8) >>> 0, true);
  view.setUint32(padded.length - 4, Math.floor(length / 0x20000000), true);
  let a0 = 0x67452301, b0 = 0xefcdab89, c0 = 0x98badcfe, d0 = 0x10325476;
  for (let offset = 0; offset < padded.length; offset += 64) {
    let a = a0, b = b0, c = c0, d = d0;
    for (let i = 0; i < 64; i++) {
      let f: number, g: number;
      if (i < 16) { f = (b & c) | (~b & d); g = i; }
      else if (i < 32) { f = (d & b) | (~d & c); g = (5 * i + 1) % 16; }
      else if (i < 48) { f = b ^ c ^ d; g = (3 * i + 5) % 16; }
      else { f = c ^ (b | ~d); g = (7 * i) % 16; }
      const sum = (a + f + md5Constants[i] + view.getUint32(offset + g * 4, true)) >>> 0;
      const s = md5Shifts[(i >> 4) * 4 + (i % 4)];
      a = d; d = c; c = b;
      b = (b + ((sum << s) | (sum >>> (32 - s)))) >>> 0;
    }
    a0 = (a0 + a) >>> 0; b0 = (b0 + b) >>> 0; c0 = (c0 + c) >>> 0; d0 = (d0 + d) >>> 0;
  }
  return [a0, b0, c0, d0].map(n => [0, 8, 16, 24].map(s => ((n >>> s) & 0xff).toString(16).padStart(2, '0')).join('')).join('');
}

export type ZipEntry = { name: string; method: number; compressed: number; size: number; offset: number; modified: number };

function dosTime(date: number, time: number): number {
  if (!date) return 0;
  return new Date(1980 + (date >> 9), ((date >> 5) & 15) - 1, date & 31, time >> 11, (time >> 5) & 63, (time & 31) * 2).getTime();
}

/** The files in a ZIP (stored or deflated, no zip64), read from its central directory. */
export function zipEntries(data: Uint8Array<ArrayBuffer>): ZipEntry[] | undefined {
  const view = new DataView(data.buffer, data.byteOffset, data.byteLength);
  let end = -1;
  for (let i = data.length - 22; i >= Math.max(0, data.length - 22 - 65535); i--) {
    if (view.getUint32(i, true) === 0x06054b50) { end = i; break; }
  }
  if (end < 0) return undefined;
  const count = view.getUint16(end + 10, true);
  let p = view.getUint32(end + 16, true);
  if (count === 0xffff || p === 0xffffffff) throw new Error('This archive is larger than 4 GB. Unzip it and choose the folder instead.');
  const names = new TextDecoder();
  const entries: ZipEntry[] = [];
  for (let n = 0; n < count; n++) {
    if (p + 46 > data.length || view.getUint32(p, true) !== 0x02014b50) return undefined;
    const nameLength = view.getUint16(p + 28, true);
    entries.push({
      name: names.decode(data.subarray(p + 46, p + 46 + nameLength)),
      method: view.getUint16(p + 10, true),
      compressed: view.getUint32(p + 20, true),
      size: view.getUint32(p + 24, true),
      offset: view.getUint32(p + 42, true),
      modified: dosTime(view.getUint16(p + 14, true), view.getUint16(p + 12, true)),
    });
    p += 46 + nameLength + view.getUint16(p + 30, true) + view.getUint16(p + 32, true);
  }
  return entries;
}

export async function zipRead(data: Uint8Array<ArrayBuffer>, entry: ZipEntry): Promise<Uint8Array<ArrayBuffer> | undefined> {
  const view = new DataView(data.buffer, data.byteOffset, data.byteLength);
  const o = entry.offset;
  if (o + 30 > data.length || view.getUint32(o, true) !== 0x04034b50) return undefined;
  const start = o + 30 + view.getUint16(o + 26, true) + view.getUint16(o + 28, true);
  if (start + entry.compressed > data.length) return undefined;
  const raw = data.slice(start, start + entry.compressed);
  if (entry.method === 0) return raw;
  if (entry.method !== 8) return undefined;
  try {
    const stream = new Blob([raw]).stream().pipeThrough(new DecompressionStream('deflate-raw'));
    return new Uint8Array(await new Response(stream).arrayBuffer());
  } catch {
    return undefined;
  }
}

/** Opens ZIPs (and Notion's Part ZIPs inside them) into a flat list of files. */
async function expand(files: readonly ImportFile[]): Promise<ImportFile[]> {
  const out: ImportFile[] = [];
  const open = async (file: ImportFile, depth: number): Promise<void> => {
    if (skipPath(file.path)) return;
    if (!/\.(?:zip|bear2bk|paprikarecipes)$/i.test(file.path) || depth > 1) { out.push(file); return; }
    const data = await file.read();
    const entries = data && zipEntries(data);
    if (!data || !entries) {
      if (depth) return;
      throw new Error(`${file.path.split('/').pop()} is not a ZIP archive Dear can read.`);
    }
    const prefix = file.path.split('/').slice(0, -1).join('/');
    for (const entry of entries) {
      if (entry.name.endsWith('/')) continue;
      await open({ path: prefix ? `${prefix}/${entry.name}` : entry.name, modified: entry.modified || file.modified, read: () => zipRead(data, entry) }, depth + 1);
    }
  };
  for (const file of files) await open(file, 0);
  return out;
}

function base64(bytes: Uint8Array): string {
  let text = '';
  for (let i = 0; i < bytes.length; i += 0x8000) text += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(text);
}

function fromBase64(data: string): Uint8Array | undefined {
  try {
    const text = atob(data);
    const bytes = new Uint8Array(text.length);
    for (let i = 0; i < text.length; i++) bytes[i] = text.charCodeAt(i);
    return bytes;
  } catch {
    return undefined;
  }
}

const imageType = (path: string) => imageTypes[path.split('.').pop()?.toLowerCase() ?? ''];

/** A recipe picture as note Markdown, or nothing when it would not fit in the note. */
async function recipePicture(base64: string, photo: ImportOptions['photo']): Promise<string | undefined> {
  const line = photo ? await photo(base64) : imageMarkdown(base64.startsWith('iVBOR') ? 'image/png' : 'image/jpeg', base64, 'photo');
  return line && line.length <= largestImage ? line : undefined;
}

/**
 * Reads the chosen files, folders, and archives into Dear notes. Pictures are stored in the note, as when pasted.
 * Paprika exports are counted in `recipes` rather than read; `collectPaprika` reads them.
 */
export async function collectImport(files: readonly ImportFile[]): Promise<ImportSummary> {
  const chosen = files.filter(file => !paprikaFile.test(file.path));
  const all = (await expand(chosen)).sort((a, b) => (a.path < b.path ? -1 : a.path > b.path ? 1 : 0));
  const others = all.filter(file => !noteFile.test(file.path) && !enexFile.test(file.path) && !htmlFile.test(file.path) && !recipeFile.test(file.path));
  const byPath = new Map(others.map(file => [file.path, file]));
  const paths = others.map(file => file.path);
  const summary: ImportSummary = { notes: [], images: 0, left: 0, recipes: files.length - chosen.length + all.filter(file => recipeFile.test(file.path)).length };
  const decoder = new TextDecoder();
  for (const file of all) {
    if (noteFile.test(file.path)) {
      const data = await file.read();
      const text = data ? decoder.decode(data) : '';
      if (!text.trim()) continue;
      const dir = file.path.split('/').slice(0, -1).join('/');
      const bundle = /([^/]+)\.textbundle$/i.exec(dir);
      const linked = noteLinks(text);
      const wanted = new Set<string>();
      rewriteEmbeds(linked, (_alt, target) => {
        const path = resolveAttachment(target, dir, paths);
        if (path && imageType(path)) wanted.add(path);
        return undefined;
      });
      const sources = new Map<string, string>();
      for (const path of wanted) {
        const bytes = await byPath.get(path)?.read();
        if (bytes && bytes.length <= largestImage) sources.set(path, base64(bytes));
      }
      let size = linked.length;
      const body = rewriteEmbeds(linked, (alt, target) => {
        const path = resolveAttachment(target, dir, paths);
        const type = path ? imageType(path) : undefined;
        if (!path || !type) return undefined;
        const source = sources.get(path);
        const markdown = source ? imageMarkdown(type, source, alt || 'Image') : '';
        if (!markdown || size + markdown.length > bodyBudget) { summary.left++; return undefined; }
        size += markdown.length;
        summary.images++;
        return markdown;
      });
      const name = cleanName(bundle ? bundle[1] : file.path.split('/').pop() ?? '');
      summary.notes.push({ folder: importFolder(bundle ? dir : file.path), body: titled(name, body), modified: file.modified });
    } else if (enexFile.test(file.path)) {
      const data = await file.read();
      if (!data) continue;
      const folder = importFolder(`${file.path.replace(enexFile, '')}/note`);
      for (const note of parseEnex(decoder.decode(data))) {
        const resources = new Map<string, EnexResource>();
        for (const res of note.resources) {
          const bytes = fromBase64(res.data);
          if (bytes) resources.set(md5(bytes), res);
        }
        let size = note.content.length;
        const markdown = enmlToMarkdown(note.content, hash => {
          const res = resources.get(hash.toLowerCase());
          if (!res) return '';
          const image = imageMarkdown(res.mime, res.data, res.name || 'Image');
          if (image && size + image.length <= bodyBudget) { size += image.length; summary.images++; return image; }
          summary.left++;
          return `(attachment: ${res.name || res.mime || 'file'})`;
        });
        const tags = tagLine(note.tags);
        const text = tags ? `${markdown}${markdown ? '\n' : ''}${tags}\n` : markdown;
        summary.notes.push({ folder, body: titled(note.title || 'Untitled', text), modified: note.updated ?? note.created ?? file.modified });
      }
    } else if (htmlFile.test(file.path)) {
      const data = await file.read();
      if (!data) continue;
      const parsed = parseHtmlNote(decoder.decode(data));
      const dir = file.path.split('/').slice(0, -1).join('/');
      const wanted = new Set<string>();
      htmlToMarkdown(parsed.body, src => {
        if (!scheme.test(src)) {
          const path = resolveAttachment(decoded(src), dir, paths);
          if (path && imageType(path)) wanted.add(path);
        }
        return '';
      });
      const sources = new Map<string, string>();
      for (const path of wanted) {
        const bytes = await byPath.get(path)?.read();
        if (bytes && bytes.length <= largestImage) sources.set(path, base64(bytes));
      }
      let size = parsed.body.length;
      const markdown = htmlToMarkdown(parsed.body, (src, alt) => {
        if (/^https?:/i.test(src)) return `![${alt}](${src})`;
        const dataUrl = /^data:(image\/[a-z0-9.+-]+);base64,([\s\S]+)$/i.exec(src);
        if (dataUrl) {
          const image = imageMarkdown(dataUrl[1], dataUrl[2].replace(/\s+/g, ''), alt || 'Image');
          if (image && size + image.length <= bodyBudget) { size += image.length; summary.images++; return image; }
          summary.left++;
          return '';
        }
        const path = resolveAttachment(decoded(src), dir, paths);
        const type = path ? imageType(path) : undefined;
        if (!path || !type) return '';
        const source = sources.get(path);
        const image = source ? imageMarkdown(type, source, alt || 'Image') : '';
        if (!image || size + image.length > bodyBudget) { summary.left++; return ''; }
        size += image.length;
        summary.images++;
        return image;
      });
      if (!markdown.trim() && !parsed.title) continue;
      const tags = tagLine(parsed.tags);
      const text = tags ? `${markdown}${markdown ? '\n' : ''}${tags}\n` : markdown;
      const name = parsed.title || cleanName(file.path.split('/').pop() ?? '');
      summary.notes.push({ folder: importFolder(file.path), body: titled(name, text), modified: parsed.updated ?? parsed.created ?? file.modified });
    }
  }
  return summary;
}

/** Reads Paprika exports (`.paprikarecipes` archives and single `.paprikarecipe` files) into one note per recipe. */
export async function collectPaprika(files: readonly ImportFile[], options: ImportOptions = {}): Promise<ImportSummary> {
  const all = (await expand(files.filter(file => paprikaFile.test(file.path)))).sort((a, b) => (a.path < b.path ? -1 : a.path > b.path ? 1 : 0));
  const summary: ImportSummary = { notes: [], images: 0, left: 0, recipes: 0 };
  for (const file of all) {
    if (recipeFile.test(file.path)) {
      const data = await file.read();
      const recipe = data && await readPaprikaRecipe(data);
      if (!recipe) continue;
      summary.recipes++;
      const choice = recipePhoto(recipe);
      let photo: string | undefined;
      if (choice?.source === 'url') photo = photoLine(choice.url);
      else if (choice) {
        photo = await recipePicture(choice.data, options.photo);
        if (!photo && choice.source === 'photos' && recipe.photoData) photo = await recipePicture(recipe.photoData, options.photo);
        if (photo) summary.images++;
        else summary.left++;
      }
      const marker = recipeMarker(recipe);
      summary.notes.push({
        folder: options.recipes ?? recipesFolderName,
        body: recipeMarkdown(recipe, photo),
        modified: createdTime(recipe.created) ?? file.modified,
        ...(marker ? { recipe: marker } : {}),
      });
    }
  }
  return summary;
}
