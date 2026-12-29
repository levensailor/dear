import { forwardRef, useEffect, useImperativeHandle, useLayoutEffect, useRef } from 'react';
import { renderToStaticMarkup } from 'react-dom/server';
import Markdown from 'react-markdown';
import remarkGfm from 'remark-gfm';
import { canonicalLanguage, highlightToHTML, isCodeHighlightEnabled, languageShortForm, markdownFenceLanguage, pastedCodeMarkdown, detectCodeLanguage } from './code.ts';
import { noteURL, remarkHardBreaks } from './exportNote.ts';
import type { Format } from './format.ts';
import { frontMatterProperties, frontMatterStrip, splitFrontMatter, underHeading } from './frontMatter.ts';
import { splitTitleHeading } from './library.ts';
import { imageFiles, imagePasteWins, layoutMarkdown, markdownForImageFiles, parseLayout, trackCanvasImages, trackImageEditing } from './pasteImage.ts';
import { fenced, hasRich, remarkDearMath, renderRich } from './rich.ts';

// Editable rendered Markdown, ported from the Mac app's RenderedEditing.swift. Each top-level block remembers the exact
// source it came from, so blocks you don't touch are written back byte for byte and only edited blocks are re-serialised.

type Root = { children: { type: string; position?: { start: { offset?: number }; end: { offset?: number } }; properties?: Record<string, unknown> }[] };
const annotate = () => (tree: Root) => {
  for (const node of tree.children) {
    const start = node.position?.start.offset, end = node.position?.end.offset;
    if (node.type === 'element' && start !== undefined && end !== undefined) node.properties = { ...node.properties, dataStart: start, dataEnd: end };
  }
};
const safeLink = (href = '') => /^(https?:|mailto:)/i.test(href);

export function renderHTML(markdown: string): string {
  return renderToStaticMarkup(<Markdown remarkPlugins={[remarkGfm, remarkDearMath, remarkHardBreaks]} rehypePlugins={[annotate]} skipHtml urlTransform={noteURL} components={{
    // A pasted picture stays in the note. Other pictures stay chips so the page never fetches a remote image.
    img: ({ alt, src, title }) => {
      const box = parseLayout(title);
      const markdown = layoutMarkdown(alt ?? '', src ?? '', box);
      if (src?.startsWith('data:image/')) return <span className={box ? 'canvas-image placed' : 'canvas-image'} contentEditable={false} data-markdown={markdown} data-destination={src} data-alt={alt ?? ''} data-width={box ? String(box.width) : undefined} data-x={box ? String(box.x) : undefined} data-y={box ? String(box.y) : undefined} style={box ? { width: box.width, left: box.x, top: box.y } : undefined}><img alt={alt ?? ''} src={src} draggable={false} /><i className="canvas-resize" aria-label="Resize image" /></span>;
      return <span className="image-chip" contentEditable={false} data-markdown={markdown}>[Image: {alt || 'attachment'}]</span>;
    },
    a: ({ href, children }) => <a href={safeLink(href) ? href : undefined} data-destination={href}>{children}</a>,
    input: ({ type, checked }) => type === 'checkbox' ? <input type="checkbox" aria-label="Task" defaultChecked={!!checked} /> : null,
    // Math and diagrams keep their Markdown in data-markdown, so saving writes back what was typed.
    code: ({ node, className, children }) => {
      if (!className?.includes('math-inline')) return <code className={className}>{children}</code>;
      const tex = String(children ?? '');
      const start = node?.position?.start.offset, end = node?.position?.end.offset;
      const source = start !== undefined && end !== undefined ? markdown.slice(start, end) : `$${tex}$`;
      return <span className="dear-math" contentEditable={false} data-tex={tex} data-markdown={source}>{source}</span>;
    },
    pre: ({ node: _node, children, ...rest }) => {
      const child = Array.isArray(children) ? children[0] : children;
      const props = (child && typeof child === 'object' && 'props' in child ? (child as { props: { className?: string; children?: unknown } }).props : {}) as { className?: string; children?: unknown };
      const rawLang = props.className?.match(/language-([\w+#.-]+)/)?.[1] ?? '';
      const lang = canonicalLanguage(rawLang);
      const rawCode = String(props.children ?? '').replace(/\n$/, '');
      const block = rest as Record<string, unknown>;
      const offsets = { 'data-start': block['data-start'] as number | undefined, 'data-end': block['data-end'] as number | undefined };
      if (rawLang === 'math') {
        const source = props.className?.includes('math-display') ? `$$\n${rawCode}\n$$` : fenced('math', rawCode);
        return <div {...offsets} className="dear-math dear-math-display" contentEditable={false} data-tex={rawCode} data-markdown={source}>{rawCode}</div>;
      }
      if (rawLang === 'mermaid') {
        return <div {...offsets} className="dear-diagram" contentEditable={false} data-diagram={rawCode} data-markdown={fenced('mermaid', rawCode)}><pre><code>{rawCode}</code></pre></div>;
      }
      const highlighted = isCodeHighlightEnabled() && lang && lang !== 'plaintext' ? highlightToHTML(rawCode, lang) : null;
      return (
        <pre {...rest} data-code-lang={rawLang}>
          <span className="code-toolbar" contentEditable={false}>
            <span className="code-lang-pill">{languageShortForm(rawLang || lang)}</span>
            <button type="button" className="code-copy-btn" aria-label="Copy code">
              <svg viewBox="0 0 16 16" width="13" height="13" aria-hidden="true"><rect x="5.5" y="5.5" width="8" height="8" rx="1.2" fill="none" stroke="currentColor" strokeWidth="1.4"/><path d="M3.5 10.5h-1A1.5 1.5 0 0 1 1 9V2.5A1.5 1.5 0 0 1 2.5 1H9a1.5 1.5 0 0 1 1.5 1.5v1" fill="none" stroke="currentColor" strokeWidth="1.4"/></svg>
            </button>
          </span>
          {highlighted !== null
            ? <code className={rawLang ? `language-${rawLang}` : undefined} dangerouslySetInnerHTML={{ __html: highlighted }} />
            : <code className={rawLang ? `language-${rawLang}` : undefined}>{rawCode}</code>}
        </pre>
      );
    },
  }}>{markdown}</Markdown>);
}

const tag = (node: Node) => (node as Element).localName ?? '';
const kids = (node: Node) => Array.from(node.childNodes);
const unescapeWiki = (text: string) => text.replace(/\\\[\\\[(.*?)\\\]\\\]/g, (_, inner: string) => `[[${inner.replace(/\\([\\*_`~[\]<>])/g, '$1')}]]`);
const literal = (text: string) => unescapeWiki(text.replace(/\u00a0/g, ' ').replace(/[\\*_`~[\]<>]/g, '\\$&'));
const plain = (text: string) => text.replace(/\u00a0/g, ' ');
const protectLine = (line: string) => line.replace(/^(\s*)(#{1,6}\s|[-+>](?:\s|$)|\|)/, '$1\\$2')
  .replace(/^(\s*\d{1,9})([.)])(?=\s)/, '$1\\$2').replace(/^(\s*)(-(?:\s*-){2,}\s*)$/, '$1\\$2');
const marks = (marker: string, text: string) => text.replace(/\S(?:.*\S)?/g, part => marker + part + marker);
const blockTags = /^(p|div|h[1-6]|pre|hr|blockquote|ul|ol|table)$/;

function inlineNodes(nodes: Node[]): string {
  const end = tag(nodes.at(-1) ?? document.createTextNode('')) === 'br' ? -1 : nodes.length;   // caret placeholder
  return nodes.slice(0, end).map(inline).join('');
}

function inline(node: Node): string {
  if (node.nodeType === Node.TEXT_NODE) return literal((node as Text).data);
  if (node.nodeType !== Node.ELEMENT_NODE) return '';
  const element = node as HTMLElement, name = tag(node), text = () => inlineNodes(kids(node));
  if (element.dataset.markdown) return element.dataset.markdown;
  if (name === 'br') return '\n';
  if (name === 'strong' || name === 'b') return marks('**', text());
  if (name === 'em' || name === 'i') return marks('*', text());
  if (name === 'del' || name === 's' || name === 'strike') return marks('~~', text());
  if (name === 'code') {
    const value = plain(element.textContent ?? '');
    const ticks = '`'.repeat(1 + Math.max(0, ...Array.from(value.matchAll(/`+/g), m => m[0].length)));
    return value ? ticks + (value.startsWith('`') || value.endsWith('`') ? ` ${value} ` : value) + ticks : '';
  }
  if (name === 'a') {
    const label = plain(element.textContent ?? ''), dest = element.dataset.destination;
    if (!dest) return text();
    return label === dest ? dest : `[${text()}](${dest})`;
  }
  if (name === 'input') return '';
  if (name === 'span') {
    let value = text();
    if (/^(bold|[6-9]00)$/.test(element.style.fontWeight)) value = marks('**', value);
    if (element.style.fontStyle === 'italic') value = marks('*', value);
    if (element.style.textDecorationLine.includes('line-through')) value = marks('~~', value);
    return value;
  }
  return text();
}

const paragraph = (nodes: Node[]) => inlineNodes(nodes).split('\n').map(protectLine).join('\n');

function block(node: HTMLElement, depth = 0): string {
  const name = tag(node);
  if (node.dataset.markdown) return node.dataset.markdown;
  if (/^h[1-6]$/.test(name)) {
    const value = inlineNodes(kids(node)).replace(/\s+(#+)\s*$/, part => part.replace(/#/g, '\\#'));
    return value ? '#'.repeat(Number(name[1])) + ' ' + value : '';
  }
  if (name === 'pre') {
    const codeEl = node.querySelector('code');
    const lang = node.dataset.codeLang ?? codeEl?.className.match(/language-([\w+#.-]+)/)?.[1] ?? '';
    const value = (codeEl ? codePlain(codeEl) : node.innerText).replace(/\n$/, '');
    const fence = '`'.repeat(1 + Math.max(2, ...Array.from(value.matchAll(/`+/g), m => m[0].length)));
    return `${fence}${lang}\n${value}\n${fence}`;
  }
  if (name === 'hr') return '---';
  if (name === 'blockquote') return flow(kids(node)).split('\n').map(line => line ? '> ' + line : '>').join('\n');
  if (name === 'ul' || name === 'ol') {
    return Array.from(node.children).filter(li => tag(li) === 'li').map((li, index) => {
      const nodes = kids(li);
      const nested = nodes.filter(n => ['ul', 'ol'].includes(tag(n))) as HTMLElement[];
      const rest = nodes.filter(n => !nested.includes(n as HTMLElement));
      const task = li.querySelector<HTMLInputElement>(':scope > input[type=checkbox], :scope > p:first-child > input[type=checkbox]');
      const marker = name === 'ol' ? `${(node as HTMLOListElement).start + index}. ` : '- ';
      const indent = '  '.repeat(depth);
      const value = flow(rest).trim().split('\n').join('\n' + indent + '  ');
      if (!value && !task && !nested.length) return '';
      return indent + marker + (task ? (task.checked ? '[x] ' : '[ ] ') : '') + value + nested.map(list => '\n' + block(list, depth + 1)).join('');
    }).filter(Boolean).join('\n');
  }
  if (name === 'table') {
    const rows = Array.from((node as HTMLTableElement).rows);
    if (!rows.length) return '';
    const align = Array.from(rows[0].cells, cell => ({ left: ':---', center: ':---:', right: '---:' } as Record<string, string>)[cell.style.textAlign] ?? '---');
    const row = (values: string[]) => '| ' + values.join(' | ') + ' |';
    const values = (r: HTMLTableRowElement) => Array.from(r.cells, cell => inlineNodes(kids(cell)).replace(/\n/g, ' ').replace(/\|/g, '\\|'));
    return [row(values(rows[0])), row(align), ...rows.slice(1).map(r => row(values(r)))].join('\n');
  }
  return flow(kids(node));
}

type Original = { html: string; source: string; before: string };
function flow(nodes: Node[], originals?: Map<string, Original>): string {
  const parts: { text: string; original?: Original; unchanged?: boolean }[] = [];
  let run: Node[] = [];
  const flushRun = () => { if (run.length) parts.push({ text: paragraph(run) }); run = []; };
  for (const node of nodes) {
    if (!blockTags.test(tag(node))) { run.push(node); continue; }
    // Ignore the renderer's structural whitespace, not the user's inline spaces.
    if (run.every(n => n.nodeType === Node.TEXT_NODE && /^\s*$/.test((n as Text).data))) run = [];
    flushRun();
    const element = node as HTMLElement;
    const original = originals?.get(element.dataset.start ?? '');
    const unchanged = !!original && original.html === element.outerHTML;
    parts.push({ text: unchanged ? original!.source : block(element), original, unchanged });
  }
  if (run.every(n => n.nodeType === Node.TEXT_NODE && /^\s*$/.test((n as Text).data))) run = [];
  flushRun();
  const used = new Set<Original>();
  return parts.filter(part => part.text !== '').map(({ text, original, unchanged }, i, kept) => {
    // Return can clone a block's attributes onto the new half; only the first keeps the original spacing.
    const before = original && !used.has(original) ? original.before : null;
    if (original) used.add(original);
    if (!i) return (before ?? '') + text;
    return (before && (before !== '\n' || unchanged && kept[i - 1].unchanged) ? before : '\n\n') + text;
  }).join('');
}

const escapeHTML = (text: string) => text.replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]!);

function caretAtEnd(block: HTMLElement, range: Range): boolean {
  if (!range.collapsed) return false;
  const tail = document.createRange();
  tail.selectNodeContents(block);
  tail.setStart(range.endContainer, range.endOffset);
  return tail.toString().replace(/\u00a0/g, ' ').trim() === '';
}

function codePlain(node: Node): string {
  const text = codePlainWalk(node);
  return node.firstChild instanceof Element && node.firstChild.localName === 'br' ? text.replace(/^\n/, '') : text;
}

function codePlainWalk(node: Node): string {
  if (node.nodeType === Node.TEXT_NODE) return (node as Text).data.replace(/\u00a0/g, ' ');
  if (node.nodeType !== Node.ELEMENT_NODE) return '';
  if ((node as Element).localName === 'br') return '\n';
  return Array.from(node.childNodes).map(codePlainWalk).join('');
}

const copyIcon = '<svg viewBox="0 0 16 16" width="13" height="13" aria-hidden="true"><rect x="5.5" y="5.5" width="8" height="8" rx="1.2" fill="none" stroke="currentColor" stroke-width="1.4"/><path d="M3.5 10.5h-1A1.5 1.5 0 0 1 1 9V2.5A1.5 1.5 0 0 1 2.5 1H9a1.5 1.5 0 0 1 1.5 1.5v1" fill="none" stroke="currentColor" stroke-width="1.4"/></svg>';

function insertPastedCodeBlock(root: HTMLElement, code: string, lang: string) {
  const canonical = canonicalLanguage(lang);
  // A leading <br> keeps insertHTML from pulling the first line out of the block.
  const body = '<br>' + (isCodeHighlightEnabled() && canonical && canonical !== 'plaintext' ? highlightToHTML(code, canonical) : escapeHTML(code)).replace(/\n/g, '<br>');
  const html = `<pre data-code-lang="${escapeHTML(lang)}"><span class="code-toolbar" contenteditable="false"><span class="code-lang-pill">${escapeHTML(languageShortForm(lang))}</span><button type="button" class="code-copy-btn" aria-label="Copy code">${copyIcon}</button></span><code${lang ? ` class="language-${escapeHTML(lang)}"` : ''}>${body}</code></pre><p><br></p>`;
  // insertHTML keeps the paste on the browser undo stack. Newlines become <br> so the first line stays in the block.
  if (!document.execCommand('insertHTML', false, html)) {
    const wrap = document.createElement('div');
    wrap.innerHTML = html;
    const selection = getSelection();
    if (selection?.rangeCount && root.contains(selection.anchorNode)) {
      const range = selection.getRangeAt(0);
      range.deleteContents();
      range.insertNode(wrap.lastElementChild!);
      range.insertNode(wrap.firstElementChild!);
    } else {
      root.append(...Array.from(wrap.childNodes));
    }
  }
  const selection = getSelection();
  const node = selection?.anchorNode;
  const el = node instanceof Element ? node : node?.parentElement;
  const pre = el?.closest('pre')
    ?? (el?.localName === 'p' ? el.previousElementSibling : null)
    ?? el?.previousElementSibling
    ?? root.querySelector('pre:last-of-type');
  placeCaretAfterCode(root, pre instanceof HTMLElement && pre.localName === 'pre' ? pre : null);
}

function placeCaretAfterCode(root: HTMLElement, known?: HTMLElement | null) {
  const selection = getSelection();
  const node = selection?.anchorNode;
  const pre = known ?? (node instanceof Element ? node : node?.parentElement)?.closest('pre')
    ?? root.querySelector('pre:last-of-type');
  if (!(pre instanceof HTMLElement) || !root.contains(pre)) return;
  if (pre.parentElement && pre.parentElement !== root) pre.parentElement.after(pre);
  let next = pre.nextElementSibling;
  if (!(next instanceof HTMLElement) || next.localName !== 'p') {
    next = document.createElement('p');
    next.append(document.createElement('br'));
    pre.after(next);
  }
  const range = document.createRange();
  range.setStart(next, 0);
  range.collapse(true);
  selection?.removeAllRanges();
  selection?.addRange(range);
}

export type RenderedHandle = { perform(action: Format): void; focus(): void };

export const RenderedEditor = forwardRef<RenderedHandle, { body: string; onChange(text: string): void }>(function RenderedEditor({ body, onChange }, ref) {
  const doc = useRef<HTMLDivElement>(null);
  const state = useRef({ last: '', prefix: '', originals: new Map<string, Original>(), trailing: '', composing: false, onChange });
  state.current.onChange = onChange;

  const source = () => {
    const s = state.current;
    return underHeading(s.prefix, flow(kids(doc.current!), s.originals) + s.trailing);
  };
  const commit = () => {
    const s = state.current;
    if (s.composing || !doc.current) return;
    const text = source();
    if (text === s.last) return;
    s.last = text;
    s.onChange(text);
  };

  // Re-render only when the text changed somewhere else (source mode, another device), never for our own edits.
  useLayoutEffect(() => {
    const s = state.current, root = doc.current!;
    if (body === s.last && root.childNodes.length) return;
    const split = splitTitleHeading(body);
    root.innerHTML = renderHTML(split.rest);
    s.prefix = split.prefix;
    s.originals = new Map();
    let end = 0;
    for (const element of Array.from(root.children) as HTMLElement[]) {
      const start = Number(element.dataset.start), stop = Number(element.dataset.end);
      if (!Number.isFinite(start) || !Number.isFinite(stop)) continue;
      s.originals.set(String(start), { html: element.outerHTML, source: split.rest.slice(start, stop), before: split.rest.slice(end, start) });
      end = stop;
    }
    s.trailing = split.rest.slice(end);
    s.last = body;
    if (hasRich(root)) {
      // Drawing changes a block's HTML but not its Markdown, so a drawn block still counts as untouched.
      const drawn = new Map(Array.from(root.children, element => [element as HTMLElement, element.outerHTML]));
      void renderRich(root).catch(() => {}).finally(() => {
        for (const [element, html] of drawn) {
          const original = s.originals.get(element.dataset.start ?? '');
          if (original?.html === html) original.html = element.outerHTML;
        }
      });
    }
  }, [body]);

  useEffect(() => {
    const root = doc.current!;
    const s = state.current;
    const onInput = (event: Event) => { if (!(event as InputEvent).isComposing) commit(); };
    const onStart = () => { s.composing = true; };
    const onEnd = () => { s.composing = false; commit(); };
    const placeImages = (files: File[]) => {
      const count = root.querySelectorAll('.canvas-image').length;
      void markdownForImageFiles(files, { width: 320, x: 36, y: 36 + count * 36 }).then(markdown => {
        if (!markdown || !root.isConnected) return;
        root.focus();
        const html = markdown.split('\n\n').map(block => {
          const match = /^!\[([^\]]*)\]\((data:image\/[^ )]+) "(\d+) (\d+) (\d+)"\)$/.exec(block);
          if (!match) return '';
          const attr = block.replace(/&/g, '&amp;').replace(/"/g, '&quot;');
          return `<span class="canvas-image placed" contenteditable="false" data-markdown="${attr}" data-destination="${match[2]}" data-alt="${match[1]}" data-width="${match[3]}" data-x="${match[4]}" data-y="${match[5]}" style="width:${match[3]}px;left:${match[4]}px;top:${match[5]}px"><img alt="" src="${match[2]}" draggable="false"><i class="canvas-resize" aria-label="Resize image"></i></span>`;
        }).join('');
        if (html) document.execCommand('insertHTML', false, html);
        commit();
      });
    };
    const onPaste = (event: ClipboardEvent) => {   // never insert HTML or a remote image address from the clipboard
      event.preventDefault();
      const text = event.clipboardData?.getData('text/plain') ?? '';
      const files = imageFiles(event.clipboardData);
      if (imagePasteWins(text, files)) { placeImages(files); return; }
      if (text) {
        const insideCode = !!getSelection()?.anchorNode?.parentElement?.closest('pre, code');
        const wrapped = !insideCode && pastedCodeMarkdown(text);
        if (wrapped) {
          const lang = markdownFenceLanguage(detectCodeLanguage(text));
          const code = text.replace(/\r\n/g, '\n').replace(/\n$/, '');
          insertPastedCodeBlock(root, code, lang);
        } else {
          document.execCommand('insertText', false, text);
        }
        commit();
      }
    };
    const onDrop = (event: DragEvent) => {
      const files = imageFiles(event.dataTransfer);
      if (files.length) { event.preventDefault(); placeImages(files); return; }
      if (Array.from(event.dataTransfer?.types ?? []).some(t => t !== 'text/plain')) event.preventDefault();
    };
    const onClick = (event: MouseEvent) => {
      const target = event.target as HTMLElement;
      const copyBtn = target.closest('.code-copy-btn') as HTMLButtonElement | null;
      if (copyBtn) {
        event.preventDefault();
        event.stopPropagation();
        const pre = copyBtn.closest('pre');
        const codeEl = pre?.querySelector('code');
        const raw = (codeEl ? codePlain(codeEl) : '').replace(/\n$/, '');
        void navigator.clipboard?.writeText(raw);
        copyBtn.classList.add('is-copied');
        setTimeout(() => { if (copyBtn.isConnected) copyBtn.classList.remove('is-copied'); }, 1500);
        return;
      }
      if (target.closest('.code-toolbar')) return;
      if (target instanceof HTMLInputElement && target.type === 'checkbox') {
        // Reflect the state in the attribute so the block counts as edited.
        requestAnimationFrame(() => { target.toggleAttribute('checked', target.checked); commit(); });
        return;
      }
      const link = target.closest('a');
      if (!link) return;
      event.preventDefault();
      if ((event.metaKey || event.ctrlKey) && link.getAttribute('href')) window.open(link.getAttribute('href')!, '_blank', 'noopener,noreferrer');
    };
    const stopCanvas = trackCanvasImages(root, commit);
    const stopImages = trackImageEditing(root, commit);
    const lineIsEmpty = (range: Range, paragraph: Node) => {
      let node: Node | null = range.startContainer;
      let offset = range.startOffset;
      if (node.nodeType === Node.TEXT_NODE) {
        const text = (node.textContent ?? '').replace(/\u00a0/g, ' ');
        if (text.slice(0, offset).trim() || text.slice(offset).trim()) return false;
        node = node.previousSibling;
      } else node = node.childNodes[offset - 1] ?? null;
      while (node && node !== paragraph) {
        if (node.nodeType === 1 && (node as Element).localName === 'br') return true;
        if (node.nodeType === 1 && (node as Element).matches('img, .canvas-image, input')) return false;
        if ((node.textContent ?? '').replace(/\u00a0/g, ' ').trim()) return false;
        node = node.previousSibling;
      }
      return true;
    };
    const taskInput = (item: HTMLElement) =>
      item.querySelector<HTMLInputElement>(':scope > input[type=checkbox], :scope > p:first-child > input[type=checkbox]');
    const itemIsEmpty = (item: HTMLElement) => {
      const copy = item.cloneNode(true) as HTMLElement;
      copy.querySelectorAll('input[type=checkbox], ul, ol').forEach(node => node.remove());
      return !(copy.textContent ?? '').replace(/\u00a0/g, ' ').trim();
    };
    const placeCaret = (item: HTMLElement) => {
      const selection = getSelection()!;
      const box = taskInput(item);
      const range = document.createRange();
      const text = box?.nextSibling;
      if (text?.nodeType === Node.TEXT_NODE) range.setStart(text, text.textContent?.startsWith(' ') ? 1 : 0);
      else if (box) range.setStartAfter(box);
      else {
        const first = item.firstChild;
        if (first?.nodeType === Node.TEXT_NODE) range.setStart(first, 0);
        else range.setStart(item, first ? 1 : 0);
      }
      range.collapse(true);
      selection.removeAllRanges();
      selection.addRange(range);
    };
    const continueItem = (item: HTMLElement) => {
      const selection = getSelection()!;
      const range = selection.getRangeAt(0);
      if (!range.collapsed) range.deleteContents();
      const list = item.parentElement;
      if (!list) return;
      if (itemIsEmpty(item) && !item.querySelector(':scope > ul, :scope > ol')) {
        const paragraph = document.createElement('p');
        paragraph.append(document.createElement('br'));
        const following = item.nextElementSibling;
        item.remove();
        if (!list.children.length) list.replaceWith(paragraph);
        else if (!following) list.after(paragraph);
        else {
          const rest = document.createElement(list.localName);
          let next: Element | null = following;
          while (next) {
            const sibling: Element | null = next.nextElementSibling;
            rest.append(next);
            next = sibling;
          }
          list.after(paragraph);
          paragraph.after(rest);
        }
        const caret = document.createRange();
        caret.setStart(paragraph, 0);
        caret.collapse(true);
        selection.removeAllRanges();
        selection.addRange(caret);
        return;
      }
      const box = taskInput(item);
      const afterBox = document.createRange();
      if (box) afterBox.setStartAfter(box);
      if (box && range.compareBoundaryPoints(Range.START_TO_START, afterBox) < 0) {
        const after = box.nextSibling;
        if (after?.nodeType === Node.TEXT_NODE) range.setStart(after, after.textContent?.startsWith(' ') ? 1 : 0);
        else range.setStartAfter(box);
        range.collapse(true);
      }
      const next = document.createElement('li');
      const tail = document.createRange();
      tail.setStart(range.startContainer, range.startOffset);
      tail.setEnd(item, item.childNodes.length);
      next.append(tail.extractContents());
      next.querySelectorAll('input[type=checkbox]').forEach(node => node.remove());
      if (box) {
        const input = document.createElement('input');
        input.type = 'checkbox';
        input.setAttribute('aria-label', 'Task');
        next.insertBefore(document.createTextNode(' '), next.firstChild);
        next.insertBefore(input, next.firstChild);
      } else if (!(next.textContent ?? '').replace(/\u00a0/g, ' ').trim() && !next.querySelector('ul, ol, br')) {
        next.append(document.createElement('br'));
      }
      item.after(next);
      placeCaret(next);
    };
    const nestItem = (item: HTMLElement, outdent: boolean) => {
      const list = item.parentElement;
      if (!list || (list.localName !== 'ul' && list.localName !== 'ol')) return false;
      if (outdent) {
        const host = list.parentElement;
        if (!host || host.localName !== 'li') return false;
        host.after(item);
        if (!list.children.length) list.remove();
        placeCaret(item);
        return true;
      }
      const previous = item.previousElementSibling;
      if (!(previous instanceof HTMLElement) || previous.localName !== 'li') return false;
      let nested = Array.from(previous.children).find(child => child.localName === list.localName);
      if (!nested) {
        nested = document.createElement(list.localName);
        previous.append(nested);
      }
      nested.append(item);
      placeCaret(item);
      return true;
    };
    const onKey = (event: KeyboardEvent) => {
      if ((event.metaKey || event.ctrlKey) && !event.altKey && (event.key === 'z' || event.key === 'Z' || event.key === 'y')) {
        requestAnimationFrame(() => commit());
      }
      if (event.key === 'Tab' && !event.altKey && !event.metaKey && !event.ctrlKey && !event.isComposing) {
        const selection = getSelection();
        const start = selection?.anchorNode instanceof Element ? selection.anchorNode : selection?.anchorNode?.parentElement;
        const item = start?.closest('li');
        if (item && root.contains(item) && nestItem(item, event.shiftKey)) {
          event.preventDefault();
          commit();
          return;
        }
      }
      if (event.key !== 'Enter' || event.shiftKey || event.altKey || event.metaKey || event.ctrlKey || event.isComposing) return;
      const selection = getSelection();
      if (!selection?.rangeCount || !root.contains(selection.anchorNode)) return;
      const start = selection.anchorNode instanceof Element ? selection.anchorNode : selection.anchorNode?.parentElement;
      const item = start?.closest('li');
      if (item && root.contains(item)) {
        event.preventDefault();
        continueItem(item);
        commit();
        return;
      }
      const pre = start?.closest('pre');
      if (pre && root.contains(pre)) {
        const range = selection.getRangeAt(0);
        if (caretAtEnd(pre, range)) {
          event.preventDefault();
          placeCaretAfterCode(root, pre);
          commit();
        }
        return;
      }
      if (!start || start.closest('table, h1, h2, h3, h4, h5, h6')) return;
      const paragraph = start.closest('p');
      if (!paragraph && start !== root && !root.contains(start)) return;
      event.preventDefault();
      const range = selection.getRangeAt(0);
      if (!range.collapsed) range.deleteContents();
      const block = paragraph ?? root;
      document.execCommand(lineIsEmpty(selection.getRangeAt(0), block) && paragraph ? 'insertParagraph' : 'insertLineBreak');
      commit();
    };
    root.addEventListener('keydown', onKey);
    root.addEventListener('input', onInput);
    root.addEventListener('compositionstart', onStart);
    root.addEventListener('compositionend', onEnd);
    root.addEventListener('paste', onPaste);
    root.addEventListener('drop', onDrop);
    root.addEventListener('click', onClick);
    document.execCommand('defaultParagraphSeparator', false, 'p');
    return () => {
      stopCanvas();
      stopImages();
      root.removeEventListener('keydown', onKey);
      root.removeEventListener('input', onInput);
      root.removeEventListener('compositionstart', onStart);
      root.removeEventListener('compositionend', onEnd);
      root.removeEventListener('paste', onPaste);
      root.removeEventListener('drop', onDrop);
      root.removeEventListener('click', onClick);
    };
  }, []);

  useImperativeHandle(ref, () => ({
    focus: () => doc.current?.focus(),
    perform(action) {
      const root = doc.current!;
      root.focus();
      const selection = getSelection()!;
      if (!root.contains(selection.anchorNode)) selection.collapse(root, 0);
      const within = (selector: string) => selection.anchorNode?.parentElement?.closest(selector);
      if (action === 'bold' || action === 'italic') document.execCommand(action);
      else if (/^[0-6]$/.test(action)) document.execCommand('formatBlock', false, action === '0' ? 'p' : `h${action}`);
      else if (action === 'quote') document.execCommand('formatBlock', false, within('blockquote') ? 'p' : 'blockquote');
      else if (action === 'code') document.execCommand('insertHTML', false, `<code>${escapeHTML(selection.toString() || 'code')}</code>`);
      else if (action === 'table') document.execCommand('insertHTML', false, '<table><thead><tr><th>Column 1</th><th>Column 2</th></tr></thead><tbody><tr><td><br></td><td><br></td></tr></tbody></table><p><br></p>');
      else if (action === 'checklist') {
        if (!within('li')) {
          if (within('h1,h2,h3,h4,h5,h6,pre')) document.execCommand('formatBlock', false, 'p');
          document.execCommand('insertUnorderedList');
        }
        const item = within('li');
        if (item && !item.querySelector(':scope > input[type=checkbox], :scope > p > input[type=checkbox]')) {
          const box = document.createElement('input');
          box.type = 'checkbox';
          box.setAttribute('aria-label', 'Task');
          const host = item.querySelector(':scope > p') ?? item;
          host.insertBefore(document.createTextNode(' '), host.firstChild);
          host.insertBefore(box, host.firstChild);
        }
        const placed = within('li') ?? item;
        if (placed) {
          const box = placed.querySelector('input[type=checkbox]');
          const range = document.createRange();
          const text = box?.nextSibling;
          if (text?.nodeType === Node.TEXT_NODE) range.setStart(text, (text.textContent ?? '').startsWith(' ') ? 1 : 0);
          else if (box) range.setStartAfter(box);
          else range.setStart(placed, 0);
          range.collapse(true);
          selection.removeAllRanges();
          selection.addRange(range);
        }
      }
      commit();
    },
  }), []);

  return (
    <div className="rendered-editor-wrap">
      <PropertyStrip body={body} />
      <div ref={doc} className="markdown-body rendered-editor" contentEditable suppressContentEditableWarning role="textbox" aria-multiline="true" aria-label="Rendered note" spellCheck />
    </div>
  );
});

/** Front matter as one compact line. The block itself rides in the editor's prefix, so it is saved exactly as written. */
export function PropertyStrip({ body }: { body: string }) {
  const { head } = splitFrontMatter(body);
  if (!head) return null;
  const { tags, rows } = frontMatterStrip(frontMatterProperties(head));
  if (!tags.length && !rows.length) return null;
  return <div className="front-matter" aria-label="Front matter">
    {rows.map((row, index) => <span key={`${row.key}-${index}`} className="front-matter-row"><span className="front-matter-key">{row.key}</span> {row.text}</span>)}
    {tags.map(tag => <span key={tag} className="front-matter-tag">#{tag}</span>)}
  </div>;
}
