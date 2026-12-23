import { rootID, type MapLayout } from './model.ts';

/**
 * PNG and PDF files of a whole map, drawn from the layout rather than captured from the screen, so the file holds every
 * visible node at any zoom. The Mac and iPhone draw the same picture in `Dear/Integrations/MindMap/MindMapExport.swift`.
 */
export type ExportFormat = 'png' | 'pdf';
export type ExportTheme = { background: string; text: string; accent: string; font: string };
export type ExportRect = { x: number; y: number; width: number; height: number };

/** Space around the tree, wide enough that a fold badge on the outermost node is not cut off. */
export const exportMargin = 40;
export const pngScale = 2;
export const pdfScale = 3;
/** The longest side and the most pixels a canvas may have, inside what Safari and Chrome will allocate. */
export const maxPixels = 8192;
export const maxArea = 16_000_000;
export const badgeRadius = 10;

export const exportFormats: readonly { format: ExportFormat; title: string }[] = [
  { format: 'png', title: 'PNG Image' },
  { format: 'pdf', title: 'PDF Document' },
];

/** The tree's area in layout points with the margin on every side, rounded out to whole points. */
export function exportRect(layout: MapLayout): ExportRect {
  const { minX, minY, maxX, maxY } = layout.bounds;
  if (![minX, minY, maxX, maxY].every(Number.isFinite)) return { x: -exportMargin, y: -exportMargin, width: exportMargin * 2, height: exportMargin * 2 };
  const x = Math.floor(minX - exportMargin);
  const y = Math.floor(minY - exportMargin);
  return { x, y, width: Math.ceil(maxX + exportMargin) - x, height: Math.ceil(maxY + exportMargin) - y };
}

/** The wanted pixel density, lowered when the canvas would pass `maxPixels` on a side or `maxArea` in total. */
export function exportScale(rect: ExportRect, wanted: number): number {
  const longest = Math.max(rect.width, rect.height, 1);
  const area = Math.max(rect.width * rect.height, 1);
  return Math.min(wanted, maxPixels / longest, Math.sqrt(maxArea / area));
}

export function exportFileName(name: string, format: ExportFormat): string {
  const base = name.replace(/[/:\\?*"<>|\r\n]/g, '-').trim();
  return `${base || 'Mind Map'}.${format}`;
}

/** The map's theme from the page, so the file matches what is on screen. */
export function themeOf(element: Element): ExportTheme {
  const style = getComputedStyle(element);
  const read = (name: string, fallback: string) => style.getPropertyValue(name).trim() || fallback;
  return {
    background: read('--dear-background', '#FBFAF7'),
    text: read('--dear-text', '#2A2826'),
    accent: read('--dear-accent', '#5B6CFF'),
    font: style.fontFamily || 'system-ui, sans-serif',
  };
}

function roundedRect(ctx: CanvasRenderingContext2D, x: number, y: number, width: number, height: number, radius: number) {
  ctx.beginPath();
  ctx.moveTo(x + radius, y);
  ctx.arcTo(x + width, y, x + width, y + height, radius);
  ctx.arcTo(x + width, y + height, x, y + height, radius);
  ctx.arcTo(x, y + height, x, y, radius);
  ctx.arcTo(x, y, x + width, y, radius);
  ctx.closePath();
}

function fitted(ctx: CanvasRenderingContext2D, text: string, width: number): string {
  if (ctx.measureText(text).width <= width) return text;
  const chars = [...text];
  while (chars.length && ctx.measureText(`${chars.join('')}…`).width > width) chars.pop();
  return `${chars.join('')}…`;
}

/** Draws the map in layout coordinates: connectors, then nodes, then fold badges with their hidden counts. */
export function drawMap(ctx: CanvasRenderingContext2D, layout: MapLayout, theme: ExportTheme) {
  const byID = new Map(layout.nodes.map(node => [node.id, node]));
  ctx.lineWidth = 2;
  for (const edge of layout.edges) {
    const from = byID.get(edge.from);
    const to = byID.get(edge.to);
    if (!from || !to) continue;
    const startX = from.x + edge.side * from.width / 2;
    const endX = to.x - edge.side * to.width / 2;
    const midX = (startX + endX) / 2;
    ctx.beginPath();
    ctx.moveTo(startX, from.y);
    ctx.bezierCurveTo(midX, from.y, midX, to.y, endX, to.y);
    ctx.strokeStyle = edge.color;
    ctx.stroke();
  }
  ctx.textAlign = 'center';
  ctx.textBaseline = 'middle';
  for (const node of layout.nodes) {
    const root = node.depth === 0;
    const branch = node.color || theme.accent;
    const left = node.x - node.width / 2;
    const top = node.y - node.height / 2;
    roundedRect(ctx, left, top, node.width, node.height, root ? 14 : 10);
    if (root) {
      ctx.fillStyle = branch;
      ctx.fill();
    } else {
      ctx.fillStyle = theme.background;
      ctx.fill();
      ctx.globalAlpha = 0.12;
      ctx.fillStyle = branch;
      ctx.fill();
      ctx.globalAlpha = 1;
      ctx.lineWidth = 2;
      ctx.strokeStyle = branch;
      ctx.stroke();
    }
    ctx.font = `${root ? 700 : 400} ${root ? 16 : 13}px ${theme.font}`;
    ctx.fillStyle = root ? theme.background : theme.text;
    ctx.fillText(fitted(ctx, node.title, node.width - 24), node.x, node.y);
    if (node.id === rootID || node.children === 0) continue;
    const cx = node.x + (node.side < 0 ? -1 : 1) * node.width / 2;
    ctx.font = `700 11px ${theme.font}`;
    const label = node.collapsed ? String(node.hidden) : '−';
    const width = Math.max(badgeRadius * 2, ctx.measureText(label).width + 10);
    roundedRect(ctx, cx - width / 2, node.y - badgeRadius, width, badgeRadius * 2, badgeRadius);
    ctx.fillStyle = node.collapsed ? branch : theme.background;
    ctx.fill();
    if (!node.collapsed) {
      ctx.strokeStyle = branch;
      ctx.stroke();
    }
    ctx.fillStyle = node.collapsed ? '#fff' : theme.text;
    ctx.fillText(label, cx, node.y);
  }
}

/** A canvas holding the whole map on its theme background at `scale` pixels per layout point. */
export function mapCanvas(layout: MapLayout, theme: ExportTheme, scale: number): HTMLCanvasElement {
  const rect = exportRect(layout);
  const canvas = document.createElement('canvas');
  canvas.width = Math.max(1, Math.round(rect.width * scale));
  canvas.height = Math.max(1, Math.round(rect.height * scale));
  const ctx = canvas.getContext('2d');
  if (!ctx) throw new Error('This browser could not draw the map.');
  ctx.fillStyle = theme.background;
  ctx.fillRect(0, 0, canvas.width, canvas.height);
  ctx.scale(canvas.width / rect.width, canvas.height / rect.height);
  ctx.translate(-rect.x, -rect.y);
  drawMap(ctx, layout, theme);
  return canvas;
}

export async function mapPNG(layout: MapLayout, theme: ExportTheme): Promise<Blob> {
  const canvas = mapCanvas(layout, theme, exportScale(exportRect(layout), pngScale));
  const blob = await new Promise<Blob | null>(done => canvas.toBlob(done, 'image/png'));
  if (!blob) throw new Error('This browser could not make the PNG.');
  return blob;
}

/** One page the size of the map in points, holding a lossless image of it at `pdfScale`. */
export async function mapPDF(layout: MapLayout, theme: ExportTheme): Promise<Blob> {
  const rect = exportRect(layout);
  const canvas = mapCanvas(layout, theme, exportScale(rect, pdfScale));
  const pixels = canvas.getContext('2d')!.getImageData(0, 0, canvas.width, canvas.height).data;
  const bytes = await imagePDF(canvas.width, canvas.height, pixels, rect.width, rect.height);
  return new Blob([bytes as Uint8Array<ArrayBuffer>], { type: 'application/pdf' });
}

async function deflate(data: Uint8Array): Promise<Uint8Array> {
  const stream = new Blob([data as Uint8Array<ArrayBuffer>]).stream().pipeThrough(new CompressionStream('deflate'));
  return new Uint8Array(await new Response(stream).arrayBuffer());
}

/**
 * A one-page PDF showing an RGBA image (alpha dropped) across a `pageWidth` by `pageHeight` point page. The image is
 * zlib-compressed RGB, which PDF reads with FlateDecode, so text edges stay as sharp as the canvas drew them.
 */
export async function imagePDF(width: number, height: number, rgba: ArrayLike<number>, pageWidth: number, pageHeight: number): Promise<Uint8Array> {
  const rgb = new Uint8Array(width * height * 3);
  for (let src = 0, dst = 0; dst < rgb.length; src += 4, dst += 3) {
    rgb[dst] = rgba[src];
    rgb[dst + 1] = rgba[src + 1];
    rgb[dst + 2] = rgba[src + 2];
  }
  const image = await deflate(rgb);
  const encoder = new TextEncoder();
  const chunks: Uint8Array[] = [];
  const offsets: number[] = [];
  let length = 0;
  const push = (data: string | Uint8Array) => {
    const bytes = typeof data === 'string' ? encoder.encode(data) : data;
    chunks.push(bytes);
    length += bytes.length;
  };
  const object = (body: string) => { offsets.push(length); push(body); };
  push('%PDF-1.4\n%\xE2\xE3\xCF\xD3\n');
  object('1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n');
  object('2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj\n');
  object(`3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 ${pageWidth} ${pageHeight}] /Resources << /XObject << /Im0 4 0 R >> >> /Contents 5 0 R >> endobj\n`);
  object(`4 0 obj << /Type /XObject /Subtype /Image /Width ${width} /Height ${height} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /FlateDecode /Length ${image.length} >> stream\n`);
  push(image);
  push('\nendstream endobj\n');
  const content = `q ${pageWidth} 0 0 ${pageHeight} 0 0 cm /Im0 Do Q`;
  object(`5 0 obj << /Length ${content.length} >> stream\n${content}\nendstream endobj\n`);
  const xref = length;
  push(`xref\n0 6\n0000000000 65535 f \n${offsets.map(offset => `${String(offset).padStart(10, '0')} 00000 n \n`).join('')}trailer << /Size 6 /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF\n`);
  const out = new Uint8Array(length);
  let cursor = 0;
  for (const chunk of chunks) { out.set(chunk, cursor); cursor += chunk.length; }
  return out;
}

export async function exportMap(format: ExportFormat, layout: MapLayout, theme: ExportTheme): Promise<Blob> {
  return format === 'png' ? mapPNG(layout, theme) : mapPDF(layout, theme);
}

export function downloadBlob(blob: Blob, name: string) {
  const url = URL.createObjectURL(blob);
  const link = document.createElement('a');
  link.href = url;
  link.download = name;
  document.body.appendChild(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1000);
}
