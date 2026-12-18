import { DEAR } from 'astrowind:config';
import catalog from '@shared/integrations.json';
import folderIcons from '@shared/folder-icons.json';
import { integrationSummaries } from '@web/welcome.ts';

export type Platform = 'Mac' | 'iPhone' | 'Web';
export const platforms: Platform[] = ['Mac', 'iPhone', 'Web'];

export const platformLabels: Record<Platform, string> = {
  Mac: 'Mac',
  iPhone: 'iPhone & iPad',
  Web: 'Web',
};

type CatalogEntry = { id: string; kind: string; name: string; icon: string; tagline: string; platforms: Platform[] };
type IconSpec = { id: string; label: string; paths: string[]; viewBox?: string; fill?: boolean };

const icons = folderIcons.icons as IconSpec[];
const summaries = integrationSummaries as Record<string, string>;

/** Integrations that only some clients can add still show their synced notes elsewhere. */
const showsNotesOn: Record<string, Platform[]> = {
  lyrics: ['Web'],
  skills: ['Web'],
  bookmarks: ['Web'],
};

export interface Integration extends CatalogEntry {
  summary: string;
  addURL?: string;
  nativeApp: string;
  support: Record<Platform, 'add' | 'view' | 'none'>;
}

export const integrations: Integration[] = (catalog.integrations as CatalogEntry[]).map((entry) => {
  const support = Object.fromEntries(
    platforms.map((platform) => [
      platform,
      entry.platforms.includes(platform) ? 'add' : showsNotesOn[entry.id]?.includes(platform) ? 'view' : 'none',
    ])
  ) as Integration['support'];
  return {
    ...entry,
    summary: summaries[entry.id] ?? entry.tagline,
    addURL: entry.platforms.includes('Web') ? `${DEAR.appURL}/?add=${encodeURIComponent(entry.id)}` : undefined,
    nativeApp: entry.platforms.includes('iPhone') ? 'the Mac or iPhone app' : 'the Mac app',
    support,
  };
});

const escapeAttribute = (value: string) => value.replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;');

/** The same stroked Lucide or filled Font Awesome glyph the apps draw for an integration. */
export function iconSVG(id: string, className = 'h-7 w-7'): string {
  const spec = icons.find((icon) => icon.id === id) ?? icons.find((icon) => icon.id === 'folder');
  if (!spec) return '';
  const viewBox = spec.viewBox ?? `0 0 ${folderIcons.viewBox} ${folderIcons.viewBox}`;
  const paint = spec.fill
    ? 'fill="currentColor" stroke="none"'
    : `fill="none" stroke="currentColor" stroke-width="${folderIcons.strokeWidth}" stroke-linecap="round" stroke-linejoin="round"`;
  const paths = spec.paths.map((d) => `<path d="${escapeAttribute(d)}" />`).join('');
  return `<svg class="${escapeAttribute(className)}" viewBox="${escapeAttribute(viewBox)}" ${paint} aria-hidden="true">${paths}</svg>`;
}

export const supportText: Record<Integration['support'][Platform], string> = {
  add: 'Add and use',
  view: 'Shows the synced notes',
  none: 'Not available',
};
