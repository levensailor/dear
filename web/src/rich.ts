import { mathFromMarkdown } from 'mdast-util-math';
import { math } from 'micromark-extension-math';
import remarkGfm from 'remark-gfm';
import remarkParse from 'remark-parse';
import { unified } from 'unified';

// Math (`$…$`, `$$…$$`) and Mermaid diagrams in a rendered note. The Mac and iPhone parse the same rules in
// MarkdownHTML.swift, shared/rich-fixtures.json holds both to them, and shared/render/render.js draws on every client.

type Code = number | null;
type Token = { type: string };
type State = (code: Code) => State | undefined;
type Effects = { enter(type: string): Token; exit(type: string): Token; consume(code: Code): void };
type Context = { events: [string, Token][] };

const dollar = 36;
const isSpace = (code: Code) => code === 32 || code === 9 || code === -1 || code === -2;
const isLineEnding = (code: Code) => code !== null && code < -2;
const isDigit = (code: Code) => code !== null && code >= 48 && code <= 57;

/**
 * Inline math with Pandoc's dollar rules, so prices stay text: the opening `$` (or `$$`) is followed by a
 * non-space, the closing run is the same length, follows a non-space, and is not followed by a digit.
 * Inline math stays on one line.
 */
const mathText = {
  name: 'mathText',
  previous(this: Context, code: Code) {
    return code !== dollar || this.events[this.events.length - 1][1].type === 'characterEscape';
  },
  tokenize(effects: Effects, ok: State, nok: State): State {
    let sizeOpen = 0, size = 0, previous: Code = null;
    let token: Token;
    const open: State = code => {
      if (code === dollar) { effects.consume(code); sizeOpen++; return open; }
      if (sizeOpen > 2 || code === null || isSpace(code) || isLineEnding(code)) return nok(code);
      effects.exit('mathTextSequence');
      effects.enter('mathTextData');
      return data(code);
    };
    const data: State = code => {
      if (code === null || isLineEnding(code)) return nok(code);
      if (code === dollar) {
        effects.exit('mathTextData');
        token = effects.enter('mathTextSequence');
        size = 0;
        return close(code);
      }
      effects.consume(code);
      previous = code;
      return data;
    };
    const close: State = code => {
      if (code === dollar) { effects.consume(code); size++; return close; }
      if (size === sizeOpen && previous !== dollar && !isSpace(previous) && !isDigit(code)) {
        effects.exit('mathTextSequence');
        effects.exit('mathText');
        return ok(code);
      }
      token.type = 'mathTextData';
      previous = dollar;
      return data(code);
    };
    return code => {
      effects.enter('mathText');
      effects.enter('mathTextSequence');
      return open(code);
    };
  },
};

/** remark plugin: display math from micromark-extension-math, inline math with the rules above. */
export function remarkDearMath(this: unknown) {
  const data = (this as { data(): Record<string, unknown[] | undefined> }).data();
  (data.micromarkExtensions ??= []).push({ flow: math().flow, text: { [dollar]: mathText } });
  (data.fromMarkdownExtensions ??= []).push(mathFromMarkdown());
}

export type RichBlock = { kind: 'math' | 'diagram'; display: boolean; text: string };
type Node = { type: string; value?: string; lang?: string | null; children?: Node[] };

/** The formulas and diagrams a note renders, in order. */
export function richBlocks(markdown: string): RichBlock[] {
  const tree = unified().use(remarkParse).use(remarkGfm).use(remarkDearMath).parse(markdown) as Node;
  const out: RichBlock[] = [];
  const walk = (node: Node) => {
    if (node.type === 'inlineMath') out.push({ kind: 'math', display: false, text: node.value ?? '' });
    else if (node.type === 'math') out.push({ kind: 'math', display: true, text: node.value ?? '' });
    else if (node.type === 'code' && node.lang === 'math') out.push({ kind: 'math', display: true, text: node.value ?? '' });
    else if (node.type === 'code' && node.lang === 'mermaid') out.push({ kind: 'diagram', display: true, text: node.value ?? '' });
    node.children?.forEach(walk);
  };
  walk(tree);
  return out;
}

/** A fenced block for code, with a fence longer than any backtick run inside it. */
export function fenced(lang: string, code: string): string {
  const fence = '`'.repeat(1 + Math.max(2, ...Array.from(code.matchAll(/`+/g), m => m[0].length)));
  return `${fence}${lang}\n${code}\n${fence}`;
}

const loaded = new Map<string, Promise<void>>();

function load(name: string): Promise<void> {
  const known = loaded.get(name);
  if (known) return known;
  const href = `${import.meta.env.BASE_URL}render/${name}`;
  const done = new Promise<void>((resolve, reject) => {
    const element = name.endsWith('.css')
      ? Object.assign(document.createElement('link'), { rel: 'stylesheet', href })
      : Object.assign(document.createElement('script'), { src: href, async: false });
    element.onload = () => resolve();
    element.onerror = () => { element.remove(); loaded.delete(name); reject(new Error(`Could not load ${name}`)); };
    document.head.append(element);
  });
  loaded.set(name, done);
  return done;
}

declare global {
  interface Window { DearRender?: { apply(root: Element): Promise<void> } }
}

export const hasRich = (root: Element) => !!root.querySelector('.dear-math:not([data-rendered]), .dear-diagram:not([data-rendered])');

/**
 * Draws the note's math and diagrams. KaTeX and Mermaid load from this site the first time a note needs them,
 * so they stay out of the first-load bundle. Until then, and if loading fails, the source text shows.
 */
export async function renderRich(root: Element): Promise<void> {
  const formulas = !!root.querySelector('.dear-math:not([data-rendered])');
  const drawings = !!root.querySelector('.dear-diagram:not([data-rendered])');
  if (!formulas && !drawings) return;
  await Promise.all([
    load('render.css'), load('render.js'),
    ...(formulas ? [load('katex.min.css'), load('katex.min.js')] : []),
    ...(drawings ? [load('mermaid.min.js')] : []),
  ]);
  if (root.isConnected) await window.DearRender?.apply(root);
}
