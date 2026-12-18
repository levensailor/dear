import type { ImageMetadata } from 'astro';

export type Device = 'mac' | 'iphone' | 'web' | 'web-phone';
export type Scheme = 'light' | 'dark';

const files = import.meta.glob<{ default: ImageMetadata }>('../assets/screenshots/*.png', { eager: true });

/** `scripts/screenshots.sh` writes `<device>-<scheme>.png`; a missing capture renders a placeholder frame. */
export function screenshot(device: Device, scheme: Scheme): ImageMetadata | undefined {
  return files[`../assets/screenshots/${device}-${scheme}.png`]?.default;
}
