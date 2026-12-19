import type { Note } from './library.ts';

export const lightrDpi = 300;
export const trim = { width: 792, height: 813 };
export const bleed = 0.125 * lightrDpi;
export const seam = 0.125 * lightrDpi;
export const fullBleed = { x: -bleed, y: -bleed, width: trim.width + bleed * 2, height: trim.height + bleed * 2 };
export const letter = { width: 612, height: 792 };
export const sheetGutter = 18;
export const pointsPerPixel = 72 / lightrDpi;

export type SheetSlot = {
  bleed: { x: number; y: number; width: number; height: number };
  trim: { x: number; y: number; width: number; height: number };
};

export function sheetSlots(): SheetSlot[] {
  const width = fullBleed.width * pointsPerPixel;
  const height = fullBleed.height * pointsPerPixel;
  const inset = bleed * pointsPerPixel;
  const totalWidth = 2 * width + sheetGutter;
  const totalHeight = 3 * height + 2 * sheetGutter;
  return Array.from({ length: 6 }, (_, index) => {
    const x = (letter.width - totalWidth) / 2 + (index % 2) * (width + sheetGutter);
    const y = (letter.height - totalHeight) / 2 + Math.floor(index / 2) * (height + sheetGutter);
    return {
      bleed: { x, y, width, height },
      trim: { x: x + inset, y: y + inset, width: width - inset * 2, height: height - inset * 2 },
    };
  });
}

export type Vinyl = 'white' | 'clear';
export type BodyColor = 'red' | 'blue' | 'yellow' | 'black' | 'white' | 'pink' | 'forestGreen';
export const bodyColors: BodyColor[] = ['red', 'blue', 'yellow', 'black', 'white', 'pink', 'forestGreen'];
export const bodyHex: Record<BodyColor, string> = {
  red: '#D32135', blue: '#2151A7', yellow: '#F5CB39', black: '#23252A', white: '#F0EFEA', pink: '#EC75A8', forestGreen: '#246145',
};

export type Ink = { red: number; green: number; blue: number; alpha: number };
export type Outline = { enabled: boolean; color: Ink; radius: number };
export type Layer = {
  id: string;
  name: string;
  sourcePNG: string;
  maskPNG: string | null;
  center: [number, number];
  size: [number, number];
  scale: number;
  angle: number;
  outline: Outline;
};
export type Design = { vinyl: Vinyl; bodyColor: BodyColor; layers: Layer[] };

const root = /^Lightr(?: \d+)?$/;
const marker = '<!-- dear-lightr ';

export function lightrRoots(folders: readonly string[]): string[] {
  return [...new Set(folders.map(folder => folder.split('/')[0]).filter(folder => root.test(folder)))].sort();
}

export function isLightrFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return integrationFolders.includes(top) && root.test(top);
}

export function emptyDesign(): Design {
  return { vinyl: 'white', bodyColor: 'red', layers: [] };
}

export function designBody(title: string, design: Design): string {
  const name = title.replace(/[\r\n]+/g, ' ').trim() || 'Untitled wrap';
  return `# ${name}\n\n${marker}${JSON.stringify({ version: 1, design })} -->\n`;
}

export function readDesign(note: Pick<Note, 'title' | 'body'>): { title: string; design: Design } {
  const title = note.title === 'Untitled' ? 'Untitled wrap' : note.title;
  const line = note.body.split('\n').find(item => item.startsWith(marker) && item.endsWith(' -->'));
  if (!line) return { title, design: emptyDesign() };
  try {
    const parsed = JSON.parse(line.slice(marker.length, -4)) as { version?: number; design?: Design };
    if (parsed.version !== 1 || !parsed.design) return { title, design: emptyDesign() };
    return { title, design: normalize(parsed.design) };
  } catch {
    return { title, design: emptyDesign() };
  }
}

function normalize(design: Design): Design {
  const vinyl: Vinyl = design.vinyl === 'clear' ? 'clear' : 'white';
  const bodyColor = bodyColors.includes(design.bodyColor) ? design.bodyColor : 'red';
  const layers = (design.layers ?? []).flatMap(layer => {
    if (!layer?.id || typeof layer.sourcePNG !== 'string') return [];
    return [{
      ...layer,
      maskPNG: layer.maskPNG ?? null,
      center: pair(layer.center, [trim.width / 2, trim.height / 2]),
      size: pair(layer.size, [1, 1]),
      scale: Number(layer.scale) || 1,
      angle: Number(layer.angle) || 0,
      outline: layer.outline ?? { enabled: false, color: { red: 1, green: 1, blue: 1, alpha: 1 }, radius: 12 },
    }];
  });
  return { vinyl, bodyColor, layers };
}

function pair(value: unknown, fallback: [number, number]): [number, number] {
  if (Array.isArray(value) && value.length >= 2) return [Number(value[0]) || 0, Number(value[1]) || 0];
  if (value && typeof value === 'object' && 'x' in value && 'y' in value) {
    const point = value as { x: number; y: number };
    return [Number(point.x) || 0, Number(point.y) || 0];
  }
  if (value && typeof value === 'object' && 'width' in value && 'height' in value) {
    const size = value as { width: number; height: number };
    return [Number(size.width) || 1, Number(size.height) || 1];
  }
  return fallback;
}

export function layerContains(layer: Layer, x: number, y: number): boolean {
  const dx = x - layer.center[0];
  const dy = y - layer.center[1];
  const cos = Math.cos(-layer.angle);
  const sin = Math.sin(-layer.angle);
  const lx = dx * cos - dy * sin;
  const ly = dx * sin + dy * cos;
  const hw = layer.size[0] * layer.scale / 2;
  const hh = layer.size[1] * layer.scale / 2;
  return lx >= -hw && lx <= hw && ly >= -hh && ly <= hh;
}

export function layerCorners(layer: Layer): [number, number][] {
  const hw = layer.size[0] * layer.scale / 2;
  const hh = layer.size[1] * layer.scale / 2;
  return [[-hw, -hh], [hw, -hh], [hw, hh], [-hw, hh]].map(([x, y]) => {
    const cos = Math.cos(layer.angle);
    const sin = Math.sin(layer.angle);
    return [layer.center[0] + x * cos - y * sin, layer.center[1] + x * sin + y * cos];
  });
}

/** Remove a flat edge color, keeping matching pixels that are enclosed by the artwork. */
export type PixelImage = { width: number; height: number; data: Uint8ClampedArray };

export function solidBackgroundMask(image: PixelImage): PixelImage | null {
  const { width, height, data } = image;
  const edges: number[] = [];
  for (let x = 0; x < width; x += 1) {
    edges.push(x, (height - 1) * width + x);
  }
  for (let y = 1; y < height - 1; y += 1) {
    edges.push(y * width, y * width + width - 1);
  }
  const opaque = edges.filter(index => data[index * 4 + 3] === 255);
  if (!opaque.length) return null;
  const channel = (offset: number) => {
    const values = opaque.map(index => data[index * 4 + offset]).sort((a, b) => a - b);
    return values[Math.floor(values.length / 2)];
  };
  const target = [channel(0), channel(1), channel(2)];
  const matches = (index: number) => {
    const alpha = data[index * 4 + 3];
    if (alpha === 0) return true;
    return Math.abs(data[index * 4] - target[0]) <= 20
      && Math.abs(data[index * 4 + 1] - target[1]) <= 20
      && Math.abs(data[index * 4 + 2] - target[2]) <= 20;
  };
  if (opaque.filter(matches).length * 5 < opaque.length * 3) return null;
  const keep = new Uint8ClampedArray(width * height).fill(255);
  const queue: number[] = [];
  const visit = (index: number) => {
    if (keep[index] === 0 || !matches(index)) return;
    keep[index] = 0;
    queue.push(index);
  };
  edges.forEach(visit);
  for (let head = 0; head < queue.length; head += 1) {
    const index = queue[head];
    const x = index % width;
    if (x > 0) visit(index - 1);
    if (x + 1 < width) visit(index + 1);
    if (index >= width) visit(index - width);
    if (index + width < keep.length) visit(index + width);
  }
  if (!keep.some((value, index) => value && data[index * 4 + 3])) return null;
  const mask: PixelImage = { width, height, data: new Uint8ClampedArray(width * height * 4) };
  for (let i = 0; i < keep.length; i += 1) {
    mask.data[i * 4] = keep[i];
    mask.data[i * 4 + 1] = keep[i];
    mask.data[i * 4 + 2] = keep[i];
    mask.data[i * 4 + 3] = 255;
  }
  return mask;
}

export function subjectMask(image: PixelImage): PixelImage | null {
  const solid = solidBackgroundMask(image);
  if (solid) return solid;
  const { width, height, data } = image;
  const edge = [0, 1, 2].map(offset => data[offset]);
  const mask: PixelImage = { width, height, data: new Uint8ClampedArray(width * height * 4) };
  let kept = 0;
  for (let i = 0; i < width * height; i += 1) {
    const diff = Math.abs(data[i * 4] - edge[0]) + Math.abs(data[i * 4 + 1] - edge[1]) + Math.abs(data[i * 4 + 2] - edge[2]);
    const on = data[i * 4 + 3] > 12 && diff > 48;
    mask.data[i * 4] = on ? 255 : 0;
    mask.data[i * 4 + 1] = on ? 255 : 0;
    mask.data[i * 4 + 2] = on ? 255 : 0;
    mask.data[i * 4 + 3] = 255;
    if (on) kept += 1;
  }
  return kept ? mask : null;
}
