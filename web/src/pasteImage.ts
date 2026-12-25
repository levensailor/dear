// A pasted or dropped picture becomes Markdown the note can store. Remote image URLs are not fetched.

const maxBytes = 12_000_000;
const maxEncoded = 900_000;

export type ImageBox = { width: number; x: number; y: number };

export function parseLayout(title?: string | null): ImageBox | undefined {
  const match = /^(\d{1,4}) (\d{1,4}) (\d{1,4})$/.exec(title ?? '');
  if (!match) return;
  const width = Number(match[1]);
  const x = Number(match[2]);
  const y = Number(match[3]);
  if (width < 48 || width > 4000 || x > 8000 || y > 8000) return;
  return { width, x, y };
}

export function layoutMarkdown(alt: string, src: string, box?: ImageBox): string {
  const label = alt.replace(/[\\[\]]/g, '\\$&');
  if (!box) return `![${label}](${src})`;
  return `![${label}](${src} "${box.width} ${box.x} ${box.y}")`;
}

export function imageMarkdown(type: string, base64: string, alt = 'Image', box?: ImageBox): string {
  const mime = /^image\/(png|jpeg|gif|webp)$/.test(type) ? type : '';
  const clean = base64.replace(/\s/g, '');
  if (!mime || !/^[A-Za-z0-9+/]+=*$/.test(clean) || !clean || clean.length > maxEncoded) return '';
  return layoutMarkdown(alt || 'Image', `data:${mime};base64,${clean}`, box);
}

type Drag = { frame: HTMLElement; mode: 'move' | 'resize'; sx: number; sy: number; x: number; y: number; width: number };

function place(frame: HTMLElement, width: number, x: number, y: number, canvas: HTMLElement) {
  const bounds = canvas.getBoundingClientRect();
  const maxW = Math.max(48, bounds.width);
  const maxH = Math.max(bounds.height, canvas.scrollHeight);
  const nextWidth = Math.round(Math.max(48, Math.min(width, maxW)));
  const nextX = Math.round(Math.max(0, Math.min(x, maxW - 24)));
  const nextY = Math.round(Math.max(0, Math.min(y, maxH - 24)));
  frame.classList.add('placed');
  frame.dataset.width = String(nextWidth);
  frame.dataset.x = String(nextX);
  frame.dataset.y = String(nextY);
  frame.style.width = `${nextWidth}px`;
  frame.style.left = `${nextX}px`;
  frame.style.top = `${nextY}px`;
  frame.dataset.markdown = layoutMarkdown(frame.dataset.alt ?? '', frame.dataset.destination ?? '', { width: nextWidth, x: nextX, y: nextY });
}

/** Drag a picture to move it. Drag its corner to scale it. Both stay inside the note. */
export function trackCanvasImages(root: HTMLElement, commit: () => void): () => void {
  let drag: Drag | null = null;
  const element = (target: EventTarget | null) => target instanceof Element ? target : target instanceof Node ? target.parentElement : null;
  const down = (event: PointerEvent) => {
    if (event.button !== 0) return;
    const target = element(event.target);
    const frame = target?.closest<HTMLElement>('.canvas-image');
    if (!frame || !root.contains(frame)) return;
    event.preventDefault();
    const rect = frame.getBoundingClientRect();
    const canvas = root.getBoundingClientRect();
    drag = {
      frame,
      mode: target?.closest('.canvas-resize') ? 'resize' : 'move',
      sx: event.clientX,
      sy: event.clientY,
      x: rect.left - canvas.left + root.scrollLeft,
      y: rect.top - canvas.top + root.scrollTop,
      width: rect.width || Number(frame.dataset.width) || 320,
    };
    frame.setPointerCapture(event.pointerId);
  };
  const move = (event: PointerEvent) => {
    if (!drag) return;
    if (drag.mode === 'resize') place(drag.frame, drag.width + event.clientX - drag.sx, drag.x, drag.y, root);
    else place(drag.frame, drag.width, drag.x + event.clientX - drag.sx, drag.y + event.clientY - drag.sy, root);
  };
  const up = () => { if (!drag) return; drag = null; commit(); };
  root.addEventListener('pointerdown', down);
  root.addEventListener('pointermove', move);
  root.addEventListener('pointerup', up);
  root.addEventListener('pointercancel', up);
  return () => {
    root.removeEventListener('pointerdown', down);
    root.removeEventListener('pointermove', move);
    root.removeEventListener('pointerup', up);
    root.removeEventListener('pointercancel', up);
  };
}

/** A picture wins when the clipboard has no real text, only a link or a file name. */
export function imagePasteWins(text: string, files: File[]): boolean {
  if (!files.length) return false;
  const trimmed = text.trim();
  if (!trimmed) return true;
  if (trimmed.includes('\n') || trimmed.length > 300) return false;
  return /^https?:\/\//i.test(trimmed) || /\.(png|jpe?g|gif|webp|heic|tiff?|bmp)$/i.test(trimmed);
}

export function imageFiles(data: DataTransfer | null): File[] {
  if (!data) return [];
  const files: File[] = [];
  const items = data.items ? Array.from(data.items) : [];
  for (const item of items) {
    if (item.kind === 'file' && item.type.startsWith('image/')) {
      const file = item.getAsFile();
      if (file) files.push(file);
    }
  }
  if (!files.length && data.files) {
    for (const file of Array.from(data.files)) {
      if (file.type.startsWith('image/')) files.push(file);
    }
  }
  return files;
}

function fileBase64(file: Blob): Promise<string> {
  return new Promise((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => {
      const raw = String(reader.result ?? '');
      resolve(raw.slice(raw.indexOf(',') + 1));
    };
    reader.onerror = () => reject(reader.error);
    reader.readAsDataURL(file);
  });
}

async function shrink(file: File): Promise<{ type: string; base64: string }> {
  const original = await fileBase64(file);
  if (typeof document === 'undefined' || file.size < 350_000) return { type: file.type, base64: original };
  try {
    const bitmap = await createImageBitmap(file);
    const max = 1600;
    const scale = Math.min(1, max / Math.max(bitmap.width, bitmap.height, 1));
    const canvas = document.createElement('canvas');
    canvas.width = Math.max(1, Math.round(bitmap.width * scale));
    canvas.height = Math.max(1, Math.round(bitmap.height * scale));
    canvas.getContext('2d')?.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    bitmap.close();
    const url = canvas.toDataURL('image/jpeg', 0.82);
    const base64 = url.slice(url.indexOf(',') + 1);
    if (base64 && base64.length <= maxEncoded) return { type: 'image/jpeg', base64 };
  } catch { /* the original bytes still count */ }
  return { type: file.type, base64: original };
}

/** A base64 JPEG or PNG as a note picture no wider or taller than `max`, so a full-size photo fits one CloudKit record. */
export async function shrunkPhotoMarkdown(base64: string, alt: string, max = 1280): Promise<string> {
  const type = base64.startsWith('iVBOR') ? 'image/png' : 'image/jpeg';
  if (typeof document === 'undefined') return imageMarkdown(type, base64, alt);
  try {
    const bytes = Uint8Array.from(atob(base64.replace(/\s/g, '')), char => char.charCodeAt(0));
    const bitmap = await createImageBitmap(new Blob([bytes], { type }));
    const scale = Math.min(1, max / Math.max(bitmap.width, bitmap.height, 1));
    const canvas = document.createElement('canvas');
    canvas.width = Math.max(1, Math.round(bitmap.width * scale));
    canvas.height = Math.max(1, Math.round(bitmap.height * scale));
    canvas.getContext('2d')?.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    bitmap.close();
    const url = canvas.toDataURL('image/jpeg', 0.8);
    return imageMarkdown('image/jpeg', url.slice(url.indexOf(',') + 1), alt);
  } catch {
    return imageMarkdown(type, base64, alt);
  }
}

export async function markdownForImageFiles(files: File[], box?: ImageBox): Promise<string> {
  const parts: string[] = [];
  for (const file of files) {
    if (!file.type.startsWith('image/') || file.size <= 0 || file.size > maxBytes) continue;
    const image = await shrink(file);
    const name = file.name.replace(/\.[^.]+$/, '').trim() || 'Image';
    const placed = box ? { ...box, y: box.y + parts.length * 36 } : undefined;
    const markdown = imageMarkdown(image.type, image.base64, name, placed);
    if (markdown) parts.push(markdown);
  }
  return parts.join('\n\n');
}

const imageSelector = '.canvas-image, .image-chip';

/** Grows a deletion so an image markdown token, and a line that is only that image, goes in one piece. */
export function expandImageSpan(text: string, start: number, end: number): { start: number; end: number } {
  let from = start;
  let to = end;
  let changed = false;
  for (const match of text.matchAll(/!\[[^\]\n]*\]\([^)\n]*\)/g)) {
    const tokenStart = match.index ?? 0;
    const tokenEnd = tokenStart + match[0].length;
    if (tokenStart >= to || tokenEnd <= from) continue;
    from = Math.min(from, tokenStart);
    to = Math.max(to, tokenEnd);
    const lineStart = text.lastIndexOf('\n', tokenStart - 1) + 1;
    const lineBreak = text.indexOf('\n', tokenEnd);
    const lineEnd = lineBreak === -1 ? text.length : lineBreak;
    if (!text.slice(lineStart, tokenStart).trim() && !text.slice(tokenEnd, lineEnd).trim()) {
      from = Math.min(from, lineStart);
      to = Math.max(to, lineBreak === -1 ? lineEnd : lineEnd + 1);
    }
    changed = true;
  }
  return changed ? { start: from, end: to } : { start, end };
}

/** The menu for an image. One is open at a time. */
export function openImageMenu(x: number, y: number, paint: CSSStyleDeclaration, onDelete: () => void) {
  document.querySelectorAll('.image-menu').forEach(node => node.remove());
  const panel = document.createElement('div');
  panel.className = 'image-menu';
  panel.setAttribute('role', 'menu');
  const button = document.createElement('button');
  button.type = 'button';
  button.textContent = 'Delete Image';
  const close = () => { panel.remove(); document.removeEventListener('pointerdown', dismiss, true); };
  button.addEventListener('click', event => { event.preventDefault(); close(); onDelete(); });
  panel.append(button);
  panel.style.setProperty('--menu-bg', paint.getPropertyValue('--dear-background').trim() || paint.backgroundColor);
  panel.style.setProperty('--menu-fg', paint.getPropertyValue('--text').trim() || paint.color);
  panel.style.setProperty('--menu-accent', paint.getPropertyValue('--accent').trim() || paint.color);
  document.body.append(panel);
  panel.style.left = `${Math.min(x, window.innerWidth - panel.offsetWidth - 8)}px`;
  panel.style.top = `${Math.min(y, window.innerHeight - panel.offsetHeight - 8)}px`;
  const dismiss = (event: Event) => { if (event.target instanceof Node && panel.contains(event.target)) return; close(); };
  document.addEventListener('pointerdown', dismiss, true);
}

/** An image is one object in the note: Backspace removes it, and the menu deletes it. */
export function trackImageEditing(root: HTMLElement, commit: () => void): () => void {
  let menu: HTMLElement | null = null;
  let stickUntil = 0;
  const frames = () => Array.from(root.querySelectorAll<HTMLElement>(imageSelector));
  const closeMenu = () => { menu?.remove(); menu = null; };
  const clear = () => frames().forEach(frame => frame.classList.remove('is-selected'));
  const select = (frame: HTMLElement) => { clear(); frame.classList.add('is-selected'); };
  const imageOf = (target: EventTarget | null) => {
    const node = target instanceof Element ? target : target instanceof Node ? target.parentElement : null;
    const frame = node?.closest<HTMLElement>(imageSelector);
    return frame && root.contains(frame) ? frame : null;
  };
  const remove = (frame: HTMLElement) => {
    const parent = frame.parentNode;
    const next = frame.nextSibling;
    frame.remove();
    closeMenu();
    if (parent) {
      const range = document.createRange();
      const offset = next ? Array.prototype.indexOf.call(parent.childNodes, next) : parent.childNodes.length;
      range.setStart(parent, Math.max(0, offset));
      range.collapse(true);
      const selection = getSelection();
      selection?.removeAllRanges();
      selection?.addRange(range);
    }
    commit();
  };
  const showMenu = (frame: HTMLElement, x: number, y: number) => {
    select(frame);
    openImageMenu(x, y, getComputedStyle(root), () => remove(frame));
    menu = document.querySelector<HTMLElement>('.image-menu');
  };
  const step = (node: Node | null, backward: boolean): Node | null => {
    if (!node || node === root) return null;
    const sibling = backward ? node.previousSibling : node.nextSibling;
    if (sibling) return sibling;
    return node.parentNode && node.parentNode !== root ? step(node.parentNode, backward) : null;
  };
  const neighbor = (range: Range, backward: boolean): HTMLElement | null => {
    let node: Node | null = range.startContainer;
    const offset = range.startOffset;
    if (node.nodeType === Node.TEXT_NODE) {
      const text = node as Text;
      if (backward ? offset > 0 : offset < text.length) return null;
      node = step(node, backward);
    } else {
      node = node.childNodes[backward ? offset - 1 : offset] ?? step(node, backward);
    }
    for (let i = 0; node && i < 6; i++) {
      if (node instanceof HTMLElement && node.matches(imageSelector)) return node;
      if (node instanceof HTMLElement && node.matches('br')) { node = step(node, backward); continue; }
      if (node.nodeType === Node.TEXT_NODE && /^[\s\u00a0]*$/.test((node as Text).data)) { node = step(node, backward); continue; }
      if (node instanceof HTMLElement && node.querySelector(imageSelector) && !node.textContent?.trim()) {
        const found = (backward ? node.lastElementChild : node.firstElementChild)?.closest<HTMLElement>(imageSelector);
        if (found) return found;
      }
      return null;
    }
    return null;
  };
  const onPointerDown = (event: PointerEvent) => {
    if (menu && event.target instanceof Node && menu.contains(event.target)) return;
    const frame = imageOf(event.target);
    if (!frame) { if (event.button === 0) { clear(); closeMenu(); } return; }
    stickUntil = performance.now() + 400;
    select(frame);
    root.focus();
    if (event.button !== 0) closeMenu();
  };
  const onKey = (event: KeyboardEvent) => {
    if ((event.key !== 'Backspace' && event.key !== 'Delete') || event.altKey || event.metaKey || event.ctrlKey) return;
    const selected = root.querySelector<HTMLElement>(`${imageSelector}.is-selected`);
    if (selected) { event.preventDefault(); remove(selected); return; }
    const selection = getSelection();
    if (!selection?.rangeCount || !root.contains(selection.anchorNode)) return;
    const range = selection.getRangeAt(0);
    if (!range.collapsed) {
      const hit = frames().filter(frame => range.intersectsNode(frame));
      if (!hit.length) return;
      event.preventDefault();
      hit.forEach(frame => frame.remove());
      closeMenu();
      commit();
      return;
    }
    const frame = neighbor(range, event.key === 'Backspace');
    if (!frame) return;
    event.preventDefault();
    remove(frame);
  };
  const onMenu = (event: MouseEvent) => {
    const frame = imageOf(event.target);
    if (!frame) { closeMenu(); return; }
    event.preventDefault();
    showMenu(frame, event.clientX, event.clientY);
  };
  const onSelection = () => { if (performance.now() < stickUntil) return; clear(); };
  const onDismiss = (event: Event) => { if (menu && event.target instanceof Node && !menu.contains(event.target)) closeMenu(); };
  root.addEventListener('pointerdown', onPointerDown);
  root.addEventListener('keydown', onKey);
  root.addEventListener('contextmenu', onMenu);
  document.addEventListener('selectionchange', onSelection);
  document.addEventListener('pointerdown', onDismiss);
  return () => {
    closeMenu();
    root.removeEventListener('pointerdown', onPointerDown);
    root.removeEventListener('keydown', onKey);
    root.removeEventListener('contextmenu', onMenu);
    document.removeEventListener('selectionchange', onSelection);
    document.removeEventListener('pointerdown', onDismiss);
  };
}
