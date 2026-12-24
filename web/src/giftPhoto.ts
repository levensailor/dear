// A photo a person adds to a wish list item by pasting, dropping, or choosing a file. It becomes the same thumbnail a
// product lookup stores: a JPEG data URL at most 240 px on a side and `giftLimits.image` characters, flattened on white.
// Matches `ProductUnfurl.userPhoto` on the Mac and iPhone.

import { cleanImage } from './gifts.ts';

export const photoEdges = [240, 180, 120];
export const photoQualities = [0.82, 0.7, 0.58, 0.46];
/** Larger files are refused before decoding. */
export const photoFileLimit = 25 * 1024 * 1024;
const photoPixels = 40_000_000;

/** The size that fits inside `edge` on its longer side. A smaller image is never enlarged. */
export function fitSize(width: number, height: number, edge: number): { width: number; height: number } {
  if (!(width > 0 && height > 0)) return { width: 0, height: 0 };
  const scale = Math.min(1, edge / Math.max(width, height));
  return { width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale)) };
}

/** The first encoding that is a usable thumbnail, trying lower quality, then a smaller edge. '' when none fits. */
export function smallestFit(encode: (edge: number, quality: number) => string): string {
  for (const edge of photoEdges) {
    for (const quality of photoQualities) {
      const url = cleanImage(encode(edge, quality));
      if (url) return url;
    }
  }
  return '';
}

/** A raster image file. SVG is left out because it is a document, not a picture. */
export function isPhotoFile(file: Pick<Blob, 'type' | 'size'>): boolean {
  const type = file.type.toLowerCase();
  return type.startsWith('image/') && type !== 'image/svg+xml' && file.size > 0 && file.size <= photoFileLimit;
}

/** The first image in a paste or drop, or null. */
export function photoFromTransfer(data: DataTransfer | null | undefined): File | null {
  if (!data) return null;
  for (const file of [...data.files]) if (isPhotoFile(file)) return file;
  for (const item of [...data.items]) {
    if (item.kind !== 'file') continue;
    const file = item.getAsFile();
    if (file && isPhotoFile(file)) return file;
  }
  return null;
}

/** Whether a drag carries files, so a drop target can accept it before the files can be read. */
export function carriesFiles(data: DataTransfer | null | undefined): boolean {
  return !!data && [...data.types].includes('Files');
}

/** Scales the image into the stored thumbnail. '' when it can't be decoded or won't fit. */
export async function photoThumbnail(file: Blob): Promise<string> {
  if (!isPhotoFile(file)) return '';
  const bitmap = await createImageBitmap(file).catch(() => null);
  if (!bitmap) return '';
  try {
    if (bitmap.width * bitmap.height > photoPixels) return '';
    const canvas = document.createElement('canvas');
    const context = canvas.getContext('2d');
    if (!context) return '';
    return smallestFit((edge, quality) => {
      const { width, height } = fitSize(bitmap.width, bitmap.height, edge);
      canvas.width = width;
      canvas.height = height;
      context.fillStyle = '#ffffff';
      context.fillRect(0, 0, width, height);
      context.drawImage(bitmap, 0, 0, width, height);
      return canvas.toDataURL('image/jpeg', quality);
    });
  } finally {
    bitmap.close();
  }
}
