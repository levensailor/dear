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
