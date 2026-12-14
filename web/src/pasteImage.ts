// A pasted or dropped picture becomes Markdown the note can store. Remote image URLs are not fetched.

const maxBytes = 12_000_000;
const maxEncoded = 900_000;

export function imageMarkdown(type: string, base64: string, alt = 'Image'): string {
  const mime = /^image\/(png|jpeg|gif|webp)$/.test(type) ? type : '';
  const clean = base64.replace(/\s/g, '');
  if (!mime || !/^[A-Za-z0-9+/]+=*$/.test(clean) || !clean || clean.length > maxEncoded) return '';
  const label = alt.replace(/[\\[\]]/g, '\\$&') || 'Image';
  return `![${label}](data:${mime};base64,${clean})`;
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

export async function markdownForImageFiles(files: File[]): Promise<string> {
  const parts: string[] = [];
  for (const file of files) {
    if (!file.type.startsWith('image/') || file.size <= 0 || file.size > maxBytes) continue;
    const image = await shrink(file);
    const name = file.name.replace(/\.[^.]+$/, '').trim() || 'Image';
    const markdown = imageMarkdown(image.type, image.base64, name);
    if (markdown) parts.push(markdown);
  }
  return parts.join('\n\n');
}
