/**
 * The text of a mind map node. A title is stored as one string: `\n` is a line break, `**bold**`, `*italic*`, and
 * `<u>underline</u>` are styles, and a backslash comes before a star, a backslash, or a tag that is only text. A plain
 * title is stored exactly as it reads. The Mac and iPhone mirror this file in
 * `Dear/Integrations/MindMap/MindMapText.swift`; the `text` cases in `shared/mindmap-fixtures.json` hold the outputs
 * both must produce.
 */

/** A line breaks between words once it would pass this many characters. */
export const wrapAt = 40;

export type Mark = 'bold' | 'italic' | 'underline';
/** One bit per style, so a character can carry any mix of them. */
export const markBits: Readonly<Record<Mark, number>> = { bold: 1, italic: 2, underline: 4 };
const { bold, italic, underline } = markBits;
const everyMark = bold | italic | underline;

/** A title without its markup. `marks` holds one entry for every UTF-16 unit of `text`. */
export type StyledText = { text: string; marks: number[] };
/** Neighboring characters that share their styles. */
export type TextRun = { text: string; marks: number };
/** One drawn line: units `start` to `end`, with the next line starting at `next`, past the space or break between them. */
export type TextLine = { start: number; end: number; next: number };

const newline = 0x0a;

/** White space, from a fixed list so every client agrees on it. */
function blank(unit: number): boolean {
  return unit === 0x20 || (unit >= 0x09 && unit <= 0x0d) || unit === 0x85 || unit === 0xa0 || unit === 0x1680
    || (unit >= 0x2000 && unit <= 0x200a) || unit === 0x2028 || unit === 0x2029 || unit === 0x202f || unit === 0x205f
    || unit === 0x3000 || unit === 0xfeff;
}

const breaksLine = (unit: number) => (unit >= 0x0a && unit <= 0x0d) || unit === 0x85 || unit === 0x2028 || unit === 0x2029;
const isControl = (unit: number) => unit < 0x20 || unit === 0x7f;
const wrapsHere = (unit: number) => unit === 0x20 || unit === 0x09;
const isLowSurrogate = (unit: number) => unit >= 0xdc00 && unit <= 0xdfff;

function unstyled(text: string): StyledText {
  return { text, marks: new Array<number>(text.length).fill(0) };
}

// MARK: Reading and storing

/** Plain text, or markup that may switch styles. `used` holds the styles it switches; markup that uses none is only text. */
type Piece = { text: string; stars: number; tag: number; opens: boolean; closes: boolean; used: number };

const markup = /[\\*<]/;
const openTag = '<u>';
const closeTag = '</u>';
const isMarkup = (piece: Piece) => piece.stars > 0 || piece.tag !== 0;

function splitMarkup(source: string): Piece[] {
  const pieces: Piece[] = [];
  let plain = '';
  const add = (text: string, stars: number, tag: number) => { if (text) pieces.push({ text, stars, tag, opens: false, closes: false, used: 0 }); };
  const stop = (text: string, stars: number, tag: number) => {
    add(plain, 0, 0);
    plain = '';
    add(text, stars, tag);
  };
  for (let i = 0; i < source.length;) {
    const next = source[i + 1];
    if (source[i] === '\\' && (next === '\\' || next === '*' || next === '<')) {
      plain += next;
      i += 2;
    } else if (source[i] === '*') {
      let end = i + 1;
      while (source[end] === '*') end++;
      if (end - i > 3) plain += source.slice(i, end); else stop(source.slice(i, end), end - i, 0);
      i = end;
    } else if (source.startsWith(openTag, i)) {
      stop(openTag, 0, 1);
      i += openTag.length;
    } else if (source.startsWith(closeTag, i)) {
      stop(closeTag, 0, -1);
      i += closeTag.length;
    } else {
      plain += source[i];
      i++;
    }
  }
  add(plain, 0, 0);
  return pieces;
}

/**
 * Reads a stored title. One star switches italic, two bold, three both. Stars open only before a character and close
 * only after one, so `5 * 3` stays as it is, and markup without a partner is only text.
 */
export function parseText(source: string): StyledText {
  if (!markup.test(source)) return unstyled(source);
  const pieces = splitMarkup(source);
  let edge = true;
  for (const piece of pieces) {
    if (isMarkup(piece)) piece.closes = !edge; else edge = blank(piece.text.charCodeAt(piece.text.length - 1));
  }
  edge = true;
  for (const piece of [...pieces].reverse()) {
    if (isMarkup(piece)) piece.opens = !edge; else edge = blank(piece.text.charCodeAt(0));
  }
  const pair = (bit: number, carries: (piece: Piece) => boolean) => {
    let open: Piece | undefined;
    for (const piece of pieces) {
      if (!carries(piece)) continue;
      if (!open) {
        if (piece.opens) open = piece;
      } else if (piece.closes) {
        open.used |= bit;
        piece.used |= bit;
        open = undefined;
      }
    }
  };
  pair(bold, piece => piece.stars >= 2);
  pair(italic, piece => piece.stars % 2 === 1);
  let start: Piece | undefined;
  for (const piece of pieces) {
    if (piece.tag > 0) {
      start ??= piece;
    } else if (piece.tag < 0 && start) {
      start.used = underline;
      piece.used = underline;
      start = undefined;
    }
  }

  let text = '';
  let bits = 0;
  const marks: number[] = [];
  const add = (part: string) => {
    text += part;
    for (let i = 0; i < part.length; i++) marks.push(bits);
  };
  for (const piece of pieces) {
    const spent = (piece.used & bold ? 2 : 0) + (piece.used & italic ? 1 : 0);
    const spare = piece.stars ? piece.text.slice(spent) : piece.used ? '' : piece.text;
    const opening = (bits & piece.used) === 0;
    if (opening) add(spare);
    bits ^= piece.used;
    if (!opening) add(spare);
  }
  return { text, marks };
}

/** The styles a title can store: one never starts or ends on white space, where it would not show. */
function trimmedMarks({ text, marks }: StyledText): number[] {
  const out = [...marks];
  for (const bit of [bold, italic, underline]) {
    for (let i = 0; i < out.length;) {
      if (!(out[i] & bit)) { i++; continue; }
      let end = i;
      while (end < out.length && out[end] & bit) end++;
      let first = i, last = end;
      while (first < last && blank(text.charCodeAt(first))) first++;
      while (last > first && blank(text.charCodeAt(last - 1))) last--;
      for (let at = i; at < end; at++) if (at < first || at >= last) out[at] &= ~bit;
      i = end;
    }
  }
  return out;
}

/** The markup between two characters with different styles. */
function switchMarks(from: number, to: number): string {
  const changed = from ^ to;
  const stars = '*'.repeat((changed & bold ? 2 : 0) + (changed & italic ? 1 : 0));
  return (changed & from & underline ? closeTag : '') + stars + (changed & to & underline ? openTag : '');
}

/** The stored form of a title. Text that reads back the same is left alone; otherwise characters that look like markup are escaped. */
export function formatText(value: StyledText): string {
  const { text } = value;
  const marks = trimmedMarks(value);
  if (!marks.some(Boolean) && parseText(text).text === text) return text;
  let out = '';
  let bits = 0;
  for (let i = 0; i < text.length; i++) {
    if (marks[i] !== bits) {
      out += switchMarks(bits, marks[i]);
      bits = marks[i];
    }
    const tag = text[i] === '<' && (text.startsWith(openTag, i) || text.startsWith(closeTag, i));
    out += text[i] === '\\' || text[i] === '*' || tag ? `\\${text[i]}` : text[i];
  }
  return out + switchMarks(bits, 0);
}

/** A title in its one canonical form: `\n` line breaks, no other control characters, and no white space around it or before a break. */
export function cleanTitle(source: string): string {
  const { text, marks } = parseText(source);
  const units: string[] = [];
  const kept: number[] = [];
  const last = () => (units.length ? units[units.length - 1].charCodeAt(0) : newline);
  for (let i = 0; i < text.length; i++) {
    const unit = text.charCodeAt(i);
    if (breaksLine(unit)) {
      if (unit === 0x0d && text.charCodeAt(i + 1) === newline) continue;
      while (last() !== newline && blank(last())) { units.pop(); kept.pop(); }
      units.push('\n');
      kept.push(marks[i]);
    } else if (isControl(unit)) {
      const before = i ? text.charCodeAt(i - 1) : newline;
      if (isControl(before) && !breaksLine(before)) continue;
      units.push(' ');
      kept.push(marks[i]);
    } else {
      units.push(text[i]);
      kept.push(marks[i]);
    }
  }
  let from = 0, to = units.length;
  while (from < to && blank(units[from].charCodeAt(0))) from++;
  while (to > from && blank(units[to - 1].charCodeAt(0))) to--;
  return formatText({ text: units.slice(from, to).join(''), marks: kept.slice(from, to) });
}

/** A title as one line of plain text, for tabs, menus, and labels. */
export function plainTitle(source: string): string {
  return parseText(source).text.split('\n').map(line => line.trim()).filter(Boolean).join(' ');
}

/** The stored form of text that has no styles, so stars in a map's name stay stars. */
export function plainSource(text: string): string {
  return formatText(unstyled(text));
}

// MARK: Lines

/** Breaks text into lines of at most `limit` characters between words. A word longer than a line is split. */
export function wrapText(text: string, limit = wrapAt): TextLine[] {
  const lines: TextLine[] = [];
  let start = 0;
  for (;;) {
    const found = text.indexOf('\n', start);
    const stop = found < 0 ? text.length : found;
    const after = found < 0 ? text.length : found + 1;
    for (;;) {
      let at = start, count = 0;
      while (at < stop && count < limit) {
        at += at + 1 < stop && isLowSurrogate(text.charCodeAt(at + 1)) ? 2 : 1;
        count++;
      }
      if (at >= stop) {
        lines.push({ start, end: stop, next: after });
        break;
      }
      let space = at;
      while (space > start && !wrapsHere(text.charCodeAt(space))) space--;
      let end = space;
      while (end > start && wrapsHere(text.charCodeAt(end - 1))) end--;
      let next = space;
      if (space === start || end === start) {
        end = at;
        next = at;
      } else {
        while (next < stop && wrapsHere(text.charCodeAt(next))) next++;
      }
      if (next >= stop) {
        lines.push({ start, end, next: after });
        break;
      }
      lines.push({ start, end, next });
      start = next;
    }
    if (found < 0) return lines;
    start = after;
  }
}

function runsOf({ text, marks }: StyledText, start: number, end: number): TextRun[] {
  const runs: TextRun[] = [];
  for (let from = start; from < end;) {
    let to = from + 1;
    while (to < end && marks[to] === marks[from]) to++;
    runs.push({ text: text.slice(from, to), marks: marks[from] });
    from = to;
  }
  return runs;
}

const lineCache = new Map<string, TextRun[][]>();
const lineCacheLimit = 2000;

/** A title's drawn lines. Every client draws these, so a map breaks its lines in the same places everywhere. */
export function titleLines(source: string): TextRun[][] {
  const known = lineCache.get(source);
  if (known) return known;
  const value = parseText(source);
  const lines = wrapText(value.text).map(line => runsOf(value, line.start, line.end));
  if (lineCache.size >= lineCacheLimit) lineCache.clear();
  lineCache.set(source, lines);
  return lines;
}

function codePoints(value: string): number {
  let count = 0;
  for (const _ of value) count++;
  return count;
}

/** How many characters a title's longest line has, and how many lines. */
export function titleSize(source: string): { columns: number; lines: number } {
  const lines = titleLines(source);
  const columns = lines.reduce((most, line) => Math.max(most, line.reduce((sum, run) => sum + codePoints(run.text), 0)), 0);
  return { columns, lines: lines.length };
}

// MARK: Styles

/** The styles that every visible character from `start` to `end` has. */
export function marksIn(value: StyledText, start = 0, end = value.text.length): number {
  let bits = everyMark, seen = false;
  for (let i = start; i < end; i++) {
    if (blank(value.text.charCodeAt(i))) continue;
    bits &= value.marks[i];
    seen = true;
  }
  return seen ? bits : 0;
}

/** The styles text typed at `offset` takes: those of the character before it, or at the start of a line the one after. */
export function marksAt({ text, marks }: StyledText, offset: number): number {
  const inLine = offset > 0 && text[offset - 1] !== '\n';
  const startsText = !inLine && offset < text.length && text[offset] !== '\n';
  return marks[startsText ? offset : offset - 1] ?? 0;
}

export function withMark(value: StyledText, mark: Mark, on: boolean, start = 0, end = value.text.length): StyledText {
  const bit = markBits[mark];
  return { text: value.text, marks: value.marks.map((bits, i) => (i < start || i >= end ? bits : on ? bits | bit : bits & ~bit)) };
}

/** The text with units `start` to `end` in exactly these styles. */
export function withMarks(value: StyledText, start: number, end: number, bits: number): StyledText {
  return { text: value.text, marks: value.marks.map((mark, i) => (i < start || i >= end ? mark : bits)) };
}

export function replaceText(value: StyledText, start: number, end: number, text: string, bits: number): StyledText {
  return {
    text: value.text.slice(0, start) + text + value.text.slice(end),
    marks: [...value.marks.slice(0, start), ...new Array<number>(text.length).fill(bits), ...value.marks.slice(end)],
  };
}

/** The styles a whole title has. */
export function titleMarks(source: string): number {
  return marksIn(parseText(source));
}

/** Switches a style on a set of titles together: on for all of them, or off when every one already has it throughout. */
export function toggleTitles(titles: readonly string[], mark: Mark): string[] {
  const values = titles.map(parseText);
  const on = !values.every(value => marksIn(value) & markBits[mark]);
  return values.map(value => formatText(withMark(value, mark, on)));
}

// MARK: Editing on the page

/** The class on the spot after which an open title's next line starts. Its CSS draws the break, so the text has none. */
export const wrapClass = 'mindmap-wrap';

const escapeHTML = (text: string) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/\u00a0/g, '&nbsp;');

function styledHTML(html: string, marks: number): string {
  let out = html;
  if (marks & underline) out = `<u>${out}</u>`;
  if (marks & italic) out = `<i>${out}</i>`;
  if (marks & bold) out = `<b>${out}</b>`;
  return out;
}

/**
 * An open title as the page edits it, with its lines wrapped where the map wraps them. A trailing line break is followed
 * by a `<br>`, which holds the empty last line open.
 */
export function editorHTML({ text, marks }: StyledText): string {
  const spaces = new Set<number>();
  const splits = new Set<number>();
  for (const line of wrapText(text).slice(0, -1)) {
    if (text[line.next - 1] === '\n') continue;
    if (line.next > line.end) spaces.add(line.next - 1); else splits.add(line.next);
  }
  let out = '';
  let from = 0;
  const flush = (to: number) => {
    if (to > from) out += styledHTML(escapeHTML(text.slice(from, to)), marks[from]);
    from = to;
  };
  for (let i = 0; i < text.length; i++) {
    if (splits.has(i)) {
      flush(i);
      out += `<span class="${wrapClass}"></span>`;
    } else if (marks[i] !== marks[from]) {
      flush(i);
    }
    if (spaces.has(i)) {
      flush(i);
      out += styledHTML(`<span class="${wrapClass}">${escapeHTML(text[i])}</span>`, marks[i]);
      from = i + 1;
    }
  }
  flush(text.length);
  return text.endsWith('\n') ? `${out}<br>` : out;
}
