import { isValidFolderIconID } from './folderIcons.ts';
import { folderName, isReservedFolder } from './library.ts';
import { adjustForContrast, contrastRatio } from './code.ts';
import bloodPalettes from '../../shared/blood-themes.json' with { type: 'json' };

export const colors = ['background', 'sidebar', 'text', 'secondary', 'accent', 'heading', 'code', 'codeBackground', 'quote', 'link', 'tag'] as const;
export const chromeKeys = ['bar', 'panel', 'editor', 'paper', 'ink', 'muted', 'line', 'hover', 'selected', 'button', 'buttonText', 'violet', 'blue', 'green', 'gold', 'code'] as const;
export type Theme = Record<typeof colors[number], string> & { id: string; name: string; isDark: boolean; isCustom: boolean };
export type BloodPalette = Theme & Record<typeof chromeKeys[number], string>;
export const chromeStyles = ['liquid', 'blood', 'te', 'cisco', 'duolingo', 'playstation', 'brutalism', 'bento', 'huggingface', 'miro', 'nike'] as const;
export const chromeTitles: Record<ChromeStyle, string> = {
  liquid: 'Liquid Glass', blood: 'Blood', te: 'Teenage Engineering', cisco: 'Cisco', duolingo: 'Duolingo',
  playstation: 'PlayStation', brutalism: 'Brutalism', bento: 'Bento', huggingface: 'Hugging Face', miro: 'Miro', nike: 'Nike',
};
export type ChromeStyle = typeof chromeStyles[number];
export const opacityScopes = ['full', 'menus'] as const;
export type OpacityScope = typeof opacityScopes[number];
export const sectionOpacityMin = 20;
export const sectionOpacityMax = 100;
export const sectionOpacityStep = 5;
type Typography = { fontName: string; fontSize: number; lineSpacing: number };
export type Appearance = Typography & {
  themeID: string; customThemes: Theme[]; // Retained only for older clients.
  accentColor?: string; typographyBySystem?: Partial<Record<ChromeStyle, Typography>>;
  folderIcons?: Record<string, string>; integrationFolders?: string[]; userFolders?: string[];
  chromeStyle?: ChromeStyle; sectionOpacity?: number; opacityScope?: OpacityScope;
};
export const appearanceID = 'Dear-Appearance-v1';
export const appearanceType = 'DearAppearance';
export const fonts = ['System', 'Serif', 'Mono', 'Avenir Next', 'Helvetica Neue', 'Georgia', 'Palatino', 'Menlo'];
export const defaults: Appearance = { themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, chromeStyle: 'liquid', sectionOpacity: 100, opacityScope: 'full' };

const builtIn = (id: string, name: string, isDark: boolean, hex: string) => ({ id, name, isDark, isCustom: false,
  ...Object.fromEntries(colors.map((key, i) => [key, `#${hex.split(' ')[i]}`])),
}) as Theme;

// Match the palettes in Dear/Model/Theme.swift, in the order of `colors` above.
const liquid = [
  builtIn('dear-light', 'Dear Light', false, 'FBFAF7 F4F1EB 2A2826 7A746C 5B6CFF 2A2826 7C4DFF F3EEF8 6E675F 3D5BD9 7A5EA7'),
  builtIn('dear-dark', 'Dear Dark', true, '1C1A24 16141E F4F0EA A39C94 9AA6FF F4F0EA D4B4FF 2A2636 C8C0B6 A8B6FF E2B6F0'),
];

const asBlood = (value: typeof bloodPalettes.light): BloodPalette => ({ ...value, isCustom: false });
export const bloodLight = asBlood(bloodPalettes.light);
export const bloodDark = asBlood(bloodPalettes.dark);

const te = (id: string, name: string, isDark: boolean, hex: string): BloodPalette => ({
  ...builtIn(id, name, isDark, hex),
  bar: isDark ? '#000000' : '#f5f5f5', panel: isDark ? '#0f0e12' : '#f5f5f5', editor: isDark ? '#000000' : '#f5f5f5',
  paper: isDark ? '#0f0e12' : '#f5f5f5', ink: isDark ? '#f5f5f5' : '#0f0e12', muted: isDark ? '#b2b2b2' : '#7f7f7f',
  line: isDark ? '#272727' : '#cccccc', hover: isDark ? '#272727' : '#e5e5e5', selected: isDark ? '#272727' : '#e5e5e5',
  button: isDark ? '#f5f5f5' : '#0f0e12', buttonText: isDark ? '#0f0e12' : '#f5f5f5',
  violet: isDark ? '#b2b2b2' : '#4d4d4d', blue: '#0071bb', green: '#006837', gold: '#f05a24', code: isDark ? '#0f0e12' : '#e5e5e5',
});
// colors order: background sidebar text secondary accent heading code codeBackground quote link tag
export const teLight = te('te-light', 'Teenage Engineering Light', false, 'F5F5F5 F5F5F5 0F0E12 7F7F7F F05A24 0F0E12 4D4D4D E5E5E5 7F7F7F 0F0E12 F05A24');
export const teDark = te('te-dark', 'Teenage Engineering Dark', true, '000000 0F0E12 F5F5F5 B2B2B2 F05A24 F5F5F5 B2B2B2 0F0E12 B2B2B2 F5F5F5 F05A24');

const systemPalette = (id: string, name: string, dark: boolean, canvas: string, panel: string, text: string, muted: string, accent: string, line: string): BloodPalette => ({
  ...builtIn(id, name, dark, `${canvas} ${panel} ${text} ${muted} ${accent} ${text} ${accent} ${panel} ${muted} ${accent} ${accent}`),
  bar: `#${canvas}`, panel: `#${panel}`, editor: `#${canvas}`, paper: `#${canvas}`, ink: `#${text}`, muted: `#${muted}`,
  line: `#${line}`, hover: `#${panel}`, selected: `#${accent}`, button: `#${accent}`, buttonText: dark ? `#${canvas}` : '#ffffff',
  violet: `#${accent}`, blue: `#${accent}`, green: '#16a34a', gold: '#d97706', code: `#${panel}`,
});
const systemPalettes: Partial<Record<ChromeStyle, { light: BloodPalette; dark: BloodPalette }>> = {
  blood: { light: bloodLight, dark: bloodDark },
  te: { light: teLight, dark: teDark },
  cisco: { light: systemPalette('cisco-light', 'Cisco Light', false, 'E8EBF1', 'FFFFFF', '0F1720', '58585B', '049FD9', '9E9EA2'), dark: systemPalette('cisco-dark', 'Cisco Dark', true, '0F1720', '1B2530', 'E8EBF1', '9E9EA2', '049FD9', '58585B') },
  duolingo: { light: systemPalette('duolingo-light', 'Duolingo Light', false, 'FFFFFF', 'F7F7F7', '3C3C3C', '777777', '58CC02', 'E5E5E5'), dark: systemPalette('duolingo-dark', 'Duolingo Dark', true, '1B1B1B', '262626', 'F7F7F7', 'AFAFAF', '58CC02', '3C3C3C') },
  playstation: { light: systemPalette('playstation-light', 'PlayStation Light', false, 'FFFFFF', 'F5F7FA', '1F1F1F', '6B6B6B', '0070CC', 'F3F3F3'), dark: systemPalette('playstation-dark', 'PlayStation Dark', true, '000000', '121314', 'FFFFFF', 'CCCCCC', '0070CC', '1F1F1F') },
  brutalism: { light: systemPalette('brutalism-light', 'Brutalism Light', false, 'FFFFFF', 'FFFFFF', '111827', '111827', 'DD614C', '111827'), dark: systemPalette('brutalism-dark', 'Brutalism Dark', true, '111827', '111827', 'FFFFFF', 'DAA144', 'DD614C', 'FFFFFF') },
  bento: { light: systemPalette('bento-light', 'Bento Light', false, 'FFF5E6', 'FAD4C0', '111827', '80A1C1', '80A1C1', 'FAD4C0'), dark: systemPalette('bento-dark', 'Bento Dark', true, '1C1917', '292524', 'FFF5E6', '80A1C1', 'FAD4C0', '44403C') },
  huggingface: { light: systemPalette('huggingface-light', 'Hugging Face Light', false, 'FAFAFA', 'FFFFFF', '0D1117', '6B7280', 'FFD21E', 'E5E7EB'), dark: systemPalette('huggingface-dark', 'Hugging Face Dark', true, '0D1117', '161B22', 'F9FAFB', '6B7280', 'FFD21E', '30363D') },
  miro: { light: systemPalette('miro-light', 'Miro Light', false, 'FFFFFF', 'FFFFFF', '1C1C1E', '555A6A', '5B76FE', 'C7CAD5'), dark: systemPalette('miro-dark', 'Miro Dark', true, '1C1C1E', '2A2A2E', 'FFFFFF', 'A5A8B5', '5B76FE', '555A6A') },
  nike: { light: systemPalette('nike-light', 'Nike Light', false, 'FFFFFF', 'F5F5F5', '111111', '707072', '111111', 'CACACB'), dark: systemPalette('nike-dark', 'Nike Dark', true, '111111', '1F1F21', 'FFFFFF', '9E9EA0', 'FFFFFF', '39393B') },
};

export function chromeStyle(appearance: Appearance): ChromeStyle {
  return chromeStyles.includes(appearance.chromeStyle as ChromeStyle) ? appearance.chromeStyle as ChromeStyle : 'liquid';
}

export function flatChrome(appearance: Appearance): boolean {
  return chromeStyle(appearance) !== 'liquid';
}

export function designSystemPreset(style: ChromeStyle): Pick<Appearance, 'fontName' | 'fontSize' | 'lineSpacing'> {
  if (style === 'te') return { fontName: 'Helvetica Neue', fontSize: 16, lineSpacing: 3 };
  if (style === 'cisco') return { fontName: 'Helvetica Neue', fontSize: 16, lineSpacing: 9 };
  if (style === 'duolingo') return { fontName: 'Helvetica Neue', fontSize: 15, lineSpacing: 8 };
  if (style === 'playstation') return { fontName: 'Helvetica Neue', fontSize: 18, lineSpacing: 9 };
  if (style === 'huggingface') return { fontName: 'Menlo', fontSize: 15, lineSpacing: 8 };
  if (style === 'miro') return { fontName: 'System', fontSize: 16, lineSpacing: 8 };
  if (style === 'nike') return { fontName: 'Helvetica Neue', fontSize: 16, lineSpacing: 12 };
  return { fontName: 'System', fontSize: 16, lineSpacing: 5 };
}

// Keep the active values at the top level so old records and remote edits work unchanged.
export function switchDesignSystem(value: Appearance, next: ChromeStyle): Appearance {
  const current = chromeStyle(value);
  if (current === next) return value;
  const { fontName, fontSize, lineSpacing } = value;
  const saved = { ...value.typographyBySystem, [current]: { fontName, fontSize, lineSpacing } };
  const typography = saved[next] ?? designSystemPreset(next);
  delete saved[next];
  return { ...value, ...typography, chromeStyle: next, typographyBySystem: saved };
}

function validTypography(value: Typography) {
  return value && fonts.includes(value.fontName) && Number.isFinite(value.fontSize) && value.fontSize >= 11 && value.fontSize <= 28 &&
    Number.isFinite(value.lineSpacing) && value.lineSpacing >= 0 && value.lineSpacing <= 14;
}

export function sectionOpacity(appearance: Appearance): number {
  return appearance.sectionOpacity ?? 100;
}

export function opacityScope(appearance: Appearance): OpacityScope {
  return appearance.opacityScope === 'menus' ? 'menus' : 'full';
}

export function isValidSectionOpacity(value: unknown): value is number {
  return typeof value === 'number' && Number.isInteger(value) && value >= sectionOpacityMin && value <= sectionOpacityMax && value % sectionOpacityStep === 0;
}

export function isValidOpacityScope(value: unknown): value is OpacityScope {
  return value === 'full' || value === 'menus';
}

export function parseAppearance(payload: string): Appearance {
  if (payload.length > 64_000) throw new Error('Oversized appearance');
  const value = JSON.parse(payload) as Appearance;
  if (!validTypography(value)) throw new Error('Invalid appearance');
  if (value.accentColor !== undefined && (typeof value.accentColor !== 'string' || !/^#[\da-f]{6}$/i.test(value.accentColor))) throw new Error('Invalid accent color');
  const saved = value.typographyBySystem;
  if (saved !== undefined) {
    if (!saved || typeof saved !== 'object' || Array.isArray(saved)) throw new Error('Invalid typography');
    for (const [system, type] of Object.entries(saved)) {
      if (!chromeStyles.includes(system as ChromeStyle) || !validTypography(type)) throw new Error('Invalid typography');
      const { fontName, fontSize, lineSpacing } = type;
      saved[system as ChromeStyle] = { fontName, fontSize, lineSpacing };
    }
  }
  value.themeID = 'system';
  value.customThemes ??= [];
  if (!Array.isArray(value.customThemes) || value.customThemes.length > 100) throw new Error('Invalid legacy palettes');
  const ids = new Set<string>();
  for (const theme of value.customThemes) {
    if (!theme || typeof theme.id !== 'string' || !/^custom-[\w-]{1,64}$/.test(theme.id) || ids.has(theme.id) ||
      typeof theme.name !== 'string' || theme.name.length > 100 || !theme.name.trim() || typeof theme.isDark !== 'boolean' || theme.isCustom !== true ||
      colors.some(key => typeof theme[key] !== 'string' || !/^#[\da-f]{6}$/i.test(theme[key]))) throw new Error('Invalid custom theme');
    ids.add(theme.id);
  }
  const opacity = value.sectionOpacity === undefined ? 100 : value.sectionOpacity;
  if (!isValidSectionOpacity(opacity)) throw new Error('Invalid section opacity');
  const scope = value.opacityScope === undefined ? 'full' : value.opacityScope;
  if (!isValidOpacityScope(scope)) throw new Error('Invalid opacity scope');
  const folderIcons: Record<string, string> = {};
  if (value.folderIcons !== undefined) {
    if (!value.folderIcons || typeof value.folderIcons !== 'object' || Array.isArray(value.folderIcons)) throw new Error('Invalid folder icons');
    const entries = Object.entries(value.folderIcons);
    if (entries.length > 500) throw new Error('Too many folder icons');
    for (const [folder, icon] of entries) {
      if (!folder.trim() || folder.length > 200 || !isValidFolderIconID(icon)) throw new Error('Invalid folder icon entry');
      folderIcons[folder] = icon;
    }
  }
  const integrationFolders: string[] = [];
  if (value.integrationFolders !== undefined) {
    if (!Array.isArray(value.integrationFolders) || value.integrationFolders.length > 100) throw new Error('Invalid integration folders');
    for (const folder of value.integrationFolders) {
      if (typeof folder !== 'string' || !folder.trim() || folder.length > 200 || integrationFolders.includes(folder)) throw new Error('Invalid integration folder');
      integrationFolders.push(folder);
    }
  }
  const userFolders: string[] = [];
  if (value.userFolders !== undefined) {
    if (!Array.isArray(value.userFolders) || value.userFolders.length > 200) throw new Error('Invalid folders');
    for (const folder of value.userFolders) {
      if (typeof folder === 'string' && isReservedFolder(folder)) continue;
      if (typeof folder !== 'string' || folderName(folder) !== folder || userFolders.some(existing => existing.toLowerCase() === folder.toLowerCase())) throw new Error('Invalid folder');
      userFolders.push(folder);
    }
  }
  const parsed = { ...value, folderIcons, chromeStyle: chromeStyle(value), sectionOpacity: opacity, opacityScope: scope };
  if (integrationFolders.length) parsed.integrationFolders = integrationFolders;
  else delete parsed.integrationFolders;
  if (userFolders.length) parsed.userFolders = userFolders;
  else delete parsed.userFolders;
  return parsed;
}

const appearanceCache = (sample: boolean) => sample ? 'dear.sample.appearance' : 'dear.appearance';

export function readCachedAppearance(sample = false): Appearance | undefined {
  try {
    const raw = localStorage.getItem(appearanceCache(sample));
    return raw ? parseAppearance(raw) : undefined;
  } catch { return undefined; }
}

export function cacheAppearance(value: Appearance, sample = false) {
  try { localStorage.setItem(appearanceCache(sample), JSON.stringify(value)); } catch { /* private mode */ }
}

export function onColor(fill: string): string {
  return contrastRatio('#000000', fill) > contrastRatio('#ffffff', fill) ? '#000000' : '#ffffff';
}

function blend(foreground: string, background: string, amount: number): string {
  return '#' + [1, 3, 5].map(i => {
    const fg = parseInt(foreground.slice(i, i + 2), 16);
    const bg = parseInt(background.slice(i, i + 2), 16);
    return Math.round(bg + (fg - bg) * amount).toString(16).padStart(2, '0');
  }).join('');
}

function readable(base: Theme, accent?: string): Theme {
  const ink = (color: string, surface = base.background) => adjustForContrast(color, surface, base.isDark);
  return {
    ...base, accent: accent ?? base.accent,
    secondary: ink(ink(base.secondary), base.sidebar), quote: ink(base.quote),
    code: ink(base.code, base.codeBackground), link: ink(accent ?? base.link), tag: ink(accent ?? base.tag),
  };
}

export function resolveFlat(appearance: Appearance, dark: boolean): BloodPalette {
  const style = chromeStyle(appearance);
  const pair = systemPalettes[style] ?? systemPalettes.blood!;
  const base = dark ? pair.dark : pair.light;
  const button = appearance.accentColor ?? (style === 'cisco' ? '#005073' : base.button);
  // The legacy chrome `code` key is a surface. Never pass it to the document as ink.
  const doc = readable({ ...base, code: base.violet, link: style === 'nike' ? '#1151FF' : base.link }, appearance.accentColor);
  const selected = style === 'brutalism' || style === 'nike' ? base.ink
    : style === 'blood' && !appearance.accentColor ? base.selected : blend(doc.accent, base.panel, dark ? 0.24 : 0.16);
  return { ...base, ...doc, selected, button, buttonText: onColor(button), muted: doc.secondary,
    hover: blend(base.ink, base.panel, 0.08), violet: doc.code };
}

export function resolveTheme(appearance: Appearance, dark: boolean): Theme {
  return flatChrome(appearance) ? resolveFlat(appearance, dark) : readable(liquid[dark ? 1 : 0], appearance.accentColor);
}
