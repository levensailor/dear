import { useImperativeHandle, useLayoutEffect, useRef, type Ref, type SyntheticEvent } from 'react';
import {
  editorHTML, formatText, markBits, marksAt, marksIn, parseText, replaceText, withMark, withMarks, wrapText, type Mark, type StyledText,
} from './text.ts';

/** What the header's buttons can do to an open title. */
export type TitleEditorHandle = { toggle(mark: Mark): void; insertBreak(): void };

type Calls = {
  onDraft: (title: string) => void;
  onCommit: (title: string) => void;
  onCancel: () => void;
  /** The styles of the selected text, or of what is typed next. */
  onMarks: (marks: number) => void;
};
type Span = { start: number; end: number };
type Step = { value: StyledText; at: Span };

const markKeys: Record<string, Mark> = { b: 'bold', i: 'italic', u: 'underline' };
const nativeFormats: Record<string, Mark> = { formatBold: 'bold', formatItalic: 'italic', formatUnderline: 'underline' };
/** Typing with no longer pause than this undoes as one step. */
const typingPauseMs = 600;
const undoLimit = 100;

// MARK: The page's text

const isText = (node: Node): node is Text => node.nodeType === Node.TEXT_NODE;
const sizeOf = (leaf: Node) => (isText(leaf) ? leaf.data.length : 1);
const placeOf = (node: Node) => Array.prototype.indexOf.call(node.parentNode!.childNodes, node) as number;

/** The text and line breaks in order, without the last `<br>`, which only holds an empty line open. */
function leavesOf(box: Node): Node[] {
  const leaves: Node[] = [];
  const walk = (node: Node) => {
    if (isText(node)) { if (node.data) leaves.push(node); }
    else if ((node as Element).localName === 'br') leaves.push(node);
    else node.childNodes.forEach(walk);
  };
  box.childNodes.forEach(walk);
  if (leaves.length && !isText(leaves[leaves.length - 1])) leaves.pop();
  return leaves;
}

function marksOf(leaf: Node, box: Node): number {
  let bits = 0;
  for (let node = leaf.parentElement; node && node !== box; node = node.parentElement) {
    const name = node.localName;
    if (name === 'b' || name === 'strong' || /^(bold|[6-9]00)$/.test(node.style.fontWeight)) bits |= markBits.bold;
    if (name === 'i' || name === 'em' || node.style.fontStyle === 'italic') bits |= markBits.italic;
    if (name === 'u' || node.style.textDecorationLine.includes('underline')) bits |= markBits.underline;
  }
  return bits;
}

/** What the page holds after the browser edited it. Each character keeps its place, so offsets match the page. */
function readText(box: HTMLElement): StyledText {
  let text = '';
  const marks: number[] = [];
  for (const leaf of leavesOf(box)) {
    const part = isText(leaf) ? leaf.data.replace(/[\u00a0\t]/g, ' ').replace(/[\r\u2028\u2029]/g, '\n') : '\n';
    const bits = marksOf(leaf, box);
    text += part;
    for (let i = 0; i < part.length; i++) marks.push(bits);
  }
  return { text, marks };
}

function offsetOf(box: HTMLElement, node: Node, offset: number): number {
  const before = document.createRange();
  before.setStart(box, 0);
  before.setEnd(node, offset);
  let total = 0;
  for (const leaf of leavesOf(box)) {
    if (leaf === node) return total + offset;
    if (before.comparePoint(leaf.parentNode!, placeOf(leaf) + 1) > 0) break;
    total += sizeOf(leaf);
  }
  return total;
}

function readSpan(box: HTMLElement): Span | undefined {
  const selection = document.getSelection();
  if (!selection?.rangeCount) return;
  const range = selection.getRangeAt(0);
  if (!box.contains(range.startContainer) || !box.contains(range.endContainer)) return;
  return { start: offsetOf(box, range.startContainer, range.startOffset), end: offsetOf(box, range.endContainer, range.endOffset) };
}

/**
 * Where the caret goes for `offset`. At the start of a line it sits on that line; anywhere else it stays in the text
 * before it, so typing there keeps that text's style.
 */
function pointAt(box: HTMLElement, text: string, offset: number): [Node, number] {
  const startsLine = offset > 0 && wrapText(text).some(line => line.start === offset);
  let left = offset;
  for (const leaf of leavesOf(box)) {
    const size = sizeOf(leaf);
    if (left < size || (left === size && !startsLine)) return isText(leaf) ? [leaf, left] : [leaf.parentNode!, placeOf(leaf) + left];
    left -= size;
  }
  return [box, text.endsWith('\n') ? box.childNodes.length - 1 : box.childNodes.length];
}

// MARK: Editing

/**
 * One title open on the page. The browser edits the text, so typing, selection, dictation, and input methods work as
 * they do anywhere; after each edit the text is read back and drawn again with its styles and its lines wrapped where
 * the map wraps them. Redrawing empties the browser's own undo, so the title keeps one here.
 */
class TitleSession {
  private box: HTMLElement;
  private calls: { current: Calls };
  private value: StyledText;
  private at: Span = { start: 0, end: 0 };
  /** Styles chosen with nothing selected, for the text typed next in that place. */
  private typing: { at: number; bits: number } | null = null;
  private composing = false;
  private done = false;
  private past: Step[] = [];
  private future: Step[] = [];
  /** What the last edit was, when, and where it left the caret, so an edit that carries on from it undoes with it. */
  private lastEdit = { kind: '', time: 0, caret: -1 };
  private shownMarks = -1;
  private frame: number;
  private listeners = new AbortController();

  constructor(box: HTMLElement, title: string, calls: { current: Calls }) {
    this.box = box;
    this.calls = calls;
    this.value = parseText(title);
    this.draw();
    const options = { signal: this.listeners.signal };
    box.addEventListener('keydown', this.handleKey, options);
    box.addEventListener('beforeinput', this.handleBeforeInput, options);
    box.addEventListener('input', this.handleInput, options);
    box.addEventListener('compositionstart', this.handleCompositionStart, options);
    box.addEventListener('compositionend', this.handleCompositionEnd, options);
    box.addEventListener('paste', this.handlePaste, options);
    box.addEventListener('drop', event => event.preventDefault(), options);
    box.addEventListener('blur', this.commit, options);
    document.addEventListener('selectionchange', this.handleSelection, options);
    this.frame = requestAnimationFrame(() => {
      box.focus({ preventScroll: true });
      this.select({ start: 0, end: this.value.text.length });
    });
  }

  close() {
    this.done = true;
    cancelAnimationFrame(this.frame);
    this.listeners.abort();
  }

  toggle(mark: Mark) {
    this.findSelection();
    const { start, end } = this.at;
    if (start === end) {
      this.typing = { at: start, bits: this.marks() ^ markBits[mark] };
      this.report();
      return;
    }
    const on = !(marksIn(this.value, start, end) & markBits[mark]);
    this.change(withMark(this.value, mark, on, start, end), this.at, 'style');
  }

  insertBreak() { this.insert('\n'); }

  private insert(raw: string) {
    // eslint-disable-next-line no-control-regex
    const text = raw.replace(/\r\n?|[\u2028\u2029]/g, '\n').replace(/\t/g, ' ').replace(/[\u0000-\u0009\u000b-\u001f\u007f]/g, '');
    this.findSelection();
    const { start, end } = this.at;
    const bits = start === end ? this.marks() : this.value.marks[start];
    const caret = start + text.length;
    this.typing = { at: caret, bits };
    this.change(replaceText(this.value, start, end, text, bits), { start: caret, end: caret }, 'insert');
  }

  private commit = () => {
    if (this.done) return;
    if (this.composing) { this.composing = false; this.readEdit(); }
    this.done = true;
    this.calls.current.onCommit(formatText(this.value));
  };

  private cancel() {
    this.done = true;
    this.calls.current.onCancel();
  }

  private handleKey = (event: KeyboardEvent) => {
    event.stopPropagation();
    // Safari reports the Return that accepts an input method's text as 229, after the composition has ended.
    if (event.isComposing || event.keyCode === 229) return;
    if (event.key === 'Enter') {
      event.preventDefault();
      if (event.shiftKey || event.altKey) this.insertBreak(); else this.commit();
      return;
    }
    if (event.key === 'Escape') {
      event.preventDefault();
      this.cancel();
      return;
    }
    if (!(event.metaKey || event.ctrlKey) || event.altKey) return;
    const key = event.key.toLowerCase();
    if (key === 'z' || (key === 'y' && !event.shiftKey)) {
      event.preventDefault();
      this.step(key === 'z' && !event.shiftKey);
    } else if (key in markKeys && !event.shiftKey) {
      event.preventDefault();
      this.toggle(markKeys[key]);
    }
  };

  /** Edits that arrive without a key press, such as from a phone's keyboard or the browser's own menus. */
  private handleBeforeInput = (event: InputEvent) => {
    const type = event.inputType;
    if (type === 'insertParagraph') { event.preventDefault(); this.commit(); }
    else if (type === 'insertLineBreak') { event.preventDefault(); this.insertBreak(); }
    else if (type === 'historyUndo' || type === 'historyRedo') { event.preventDefault(); this.step(type === 'historyUndo'); }
    else if (type.startsWith('format')) {
      event.preventDefault();
      if (type in nativeFormats) this.toggle(nativeFormats[type]);
    }
  };

  private handleInput = () => { if (!this.composing) this.readEdit(); };
  private handleCompositionStart = () => { this.composing = true; };
  private handleCompositionEnd = () => { this.composing = false; this.readEdit(); };

  private handlePaste = (event: ClipboardEvent) => {
    event.preventDefault();
    event.stopPropagation();
    const text = event.clipboardData?.getData('text/plain');
    if (text) this.insert(text);
  };

  private handleSelection = () => {
    if (this.composing || this.done || !this.findSelection()) return;
    if (this.typing && (this.at.start !== this.typing.at || this.at.end !== this.typing.at)) this.typing = null;
    this.report();
  };

  private findSelection(): boolean {
    const at = readSpan(this.box);
    if (at) this.at = at;
    return !!at;
  }

  /** Takes in an edit the browser made. */
  private readEdit() {
    const at = readSpan(this.box) ?? this.at;
    let next = readText(this.box);
    if (this.typing && next.text.length > this.value.text.length && at.end > this.typing.at) next = withMarks(next, this.typing.at, at.end, this.typing.bits);
    this.typing = null;
    if (next.text === this.value.text && next.marks.every((bits, i) => bits === this.value.marks[i])) {
      if (this.draw()) this.select(at);
      return;
    }
    this.change(next, at, next.text.length > this.value.text.length ? 'type' : 'delete');
  }

  private change(value: StyledText, at: Span, kind: 'type' | 'delete' | 'insert' | 'style') {
    const time = performance.now();
    const last = this.lastEdit;
    const more = (kind === 'type' || kind === 'delete') && last.kind === kind && time - last.time < typingPauseMs
      && this.at.start === last.caret && this.at.end === last.caret;
    if (!more) {
      this.past.push({ value: this.value, at: this.at });
      if (this.past.length > undoLimit) this.past.shift();
    }
    this.future = [];
    this.lastEdit = { kind, time, caret: at.end };
    this.show({ value, at });
  }

  private step(back: boolean) {
    const [from, to] = back ? [this.past, this.future] : [this.future, this.past];
    const next = from.pop();
    if (!next) return;
    to.push({ value: this.value, at: this.at });
    this.typing = null;
    this.lastEdit = { kind: '', time: 0, caret: -1 };
    this.show(next);
    this.select(next.at);
  }

  private show({ value, at }: Step) {
    this.value = value;
    this.at = at;
    if (this.draw()) this.select(at);
    this.calls.current.onDraft(formatText(value));
    this.report();
  }

  /** Draws the text when the page differs from it. True when it did, and the caret needs to be put back. */
  private draw(): boolean {
    const html = editorHTML(this.value);
    const stale = this.box.innerHTML !== html;
    if (stale) this.box.innerHTML = html;
    this.box.toggleAttribute('data-empty', !this.value.text);
    return stale;
  }

  private select(at: Span) {
    this.at = at;
    const start = pointAt(this.box, this.value.text, at.start);
    const end = at.end === at.start ? start : pointAt(this.box, this.value.text, at.end);
    document.getSelection()?.setBaseAndExtent(start[0], start[1], end[0], end[1]);
  }

  private marks(): number {
    const { start, end } = this.at;
    if (start !== end) return marksIn(this.value, start, end);
    return this.typing?.bits ?? marksAt(this.value, start);
  }

  private report() {
    const marks = this.marks();
    if (marks === this.shownMarks) return;
    this.shownMarks = marks;
    this.calls.current.onMarks(marks);
  }
}

const keepInside = (event: SyntheticEvent) => event.stopPropagation();

/**
 * A node's title open for typing, in the node's own font and color. Return saves it, Shift-Return or Option-Return adds
 * a line, and Command or Control with B, I, or U styles the selected text or what is typed next.
 */
export function TitleEditor({ ref, title, placeholder, onDraft, onCommit, onCancel, onMarks }: Calls & {
  ref?: Ref<TitleEditorHandle>;
  /** The title as it was when it opened. */
  title: string;
  placeholder: string;
}) {
  const box = useRef<HTMLDivElement>(null);
  const session = useRef<TitleSession | null>(null);
  const opened = useRef(title);
  const calls = useRef<Calls>({ onDraft, onCommit, onCancel, onMarks });
  calls.current = { onDraft, onCommit, onCancel, onMarks };

  useLayoutEffect(() => {
    const open = new TitleSession(box.current!, opened.current, calls);
    session.current = open;
    return () => {
      open.close();
      session.current = null;
    };
  }, []);

  useImperativeHandle(ref, () => ({
    toggle: mark => session.current?.toggle(mark),
    insertBreak: () => session.current?.insertBreak(),
  }), []);

  return (
    <div
      ref={box}
      className="mindmap-inline-input nodrag nopan"
      contentEditable
      suppressContentEditableWarning
      role="textbox"
      aria-multiline="true"
      aria-label="Node title"
      data-placeholder={placeholder}
      spellCheck={false}
      onClick={keepInside}
      onDoubleClick={keepInside}
      onContextMenu={keepInside}
    />
  );
}
