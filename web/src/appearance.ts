import { isValidFolderIconID } from './folderIcons.ts';
import { folderName, isReservedFolder } from './library.ts';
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
export type Appearance = { themeID: string; customThemes: Theme[]; fontName: string; fontSize: number; lineSpacing: number; folderIcons?: Record<string, string>; integrationFolders?: string[]; userFolders?: string[]; chromeStyle?: ChromeStyle; sectionOpacity?: number; opacityScope?: OpacityScope };
export const appearanceID = 'Dear-Appearance-v1';
export const appearanceType = 'DearAppearance';
export const fonts = ['System', 'Serif', 'Mono', 'Avenir Next', 'Helvetica Neue', 'Georgia', 'Palatino', 'Menlo'];
export const defaults: Appearance = { themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, chromeStyle: 'liquid', sectionOpacity: 100, opacityScope: 'full' };

const builtIn = (id: string, name: string, isDark: boolean, hex: string) => ({ id, name, isDark, isCustom: false,
  ...Object.fromEntries(colors.map((key, i) => [key, `#${hex.split(' ')[i]}`])),
}) as Theme;

// Match the palettes in Dear/Model/Theme.swift, in the order of `colors` above.
export const themes = [
  builtIn('dear-light', 'Dear Light', false, 'FBFAF7 F4F1EB 2A2826 7A746C 5B6CFF 2A2826 7C4DFF F3EEF8 6E675F 3D5BD9 7A5EA7'),
  builtIn('dear-dark', 'Dear Dark', true, '1C1A24 16141E F4F0EA A39C94 9AA6FF F4F0EA D4B4FF 2A2636 C8C0B6 A8B6FF E2B6F0'),
  builtIn('paper', 'Paper', false, 'FFFFFF F4F4F5 1C1C1E 8E8E93 007AFF 000000 C7254E F2F2F4 6C6C70 007AFF AF52DE'),
  builtIn('solarized-light', 'Solarized Light', false, 'FDF6E3 EEE8D5 586E75 93A1A1 CB4B16 B58900 2AA198 EEE8D5 839496 268BD2 6C71C4'),
  builtIn('solarized-dark', 'Solarized Dark', true, '002B36 00212B 93A1A1 586E75 CB4B16 B58900 2AA198 073642 839496 268BD2 6C71C4'),
  builtIn('dracula', 'Dracula', true, '282A36 21222C F8F8F2 6272A4 FF79C6 BD93F9 50FA7B 343746 8B9BC9 8BE9FD FFB86C'),
  builtIn('nord', 'Nord', true, '2E3440 272C36 D8DEE9 7B88A1 88C0D0 81A1C1 A3BE8C 3B4252 9AA5BB 88C0D0 B48EAD'),
  builtIn('forest', 'Forest', true, '1B241E 151C17 DCE5DA 7F917F 8FBF6A B5D98F E0C27A 243028 9BAE9A 7FC4B0 D49A6A'),
  builtIn('midnight', 'Midnight', true, '0D1117 090C10 C9D1D9 6E7681 58A6FF 79C0FF FFA657 161B22 8B949E 58A6FF D2A8FF'),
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

function followTheme(base: BloodPalette, theme: Theme): BloodPalette {
  return {
    ...base, ...theme,
    bar: theme.sidebar, panel: theme.sidebar, editor: theme.background, paper: theme.background,
    ink: theme.text, muted: theme.secondary, line: theme.secondary, hover: theme.sidebar,
    selected: theme.accent, button: theme.accent, code: theme.codeBackground,
  };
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
  if (!value || !Array.isArray(value.customThemes) || value.customThemes.length > 100 ||
    !fonts.includes(value.fontName) || !Number.isFinite(value.fontSize) || value.fontSize < 11 || value.fontSize > 28 ||
    !Number.isFinite(value.lineSpacing) || value.lineSpacing < 0 || value.lineSpacing > 14) throw new Error('Invalid appearance');
  const ids = new Set(['system', ...themes.map(t => t.id)]);
  for (const theme of value.customThemes) {
    if (!theme || typeof theme.id !== 'string' || !/^custom-[\w-]{1,64}$/.test(theme.id) || ids.has(theme.id) ||
      typeof theme.name !== 'string' || theme.name.length > 100 || !theme.name.trim() || typeof theme.isDark !== 'boolean' || theme.isCustom !== true ||
      colors.some(key => typeof theme[key] !== 'string' || !/^#[\da-f]{6}$/i.test(theme[key]))) throw new Error('Invalid custom theme');
    ids.add(theme.id);
  }
  if (!ids.has(value.themeID)) throw new Error('Unknown theme');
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

const appearanceCache = 'dear.appearance';

export function readCachedAppearance(): Appearance | undefined {
  try {
    const raw = localStorage.getItem(appearanceCache);
    return raw ? parseAppearance(raw) : undefined;
  } catch { return undefined; }
}

export function cacheAppearance(value: Appearance) {
  try { localStorage.setItem(appearanceCache, JSON.stringify(value)); } catch { /* private mode */ }
}

function liquidTheme(appearance: Appearance, dark: boolean): Theme {
  const palette = appearance.themeID === 'system' ? systemPalettes[chromeStyle(appearance)] : undefined;
  if (palette) return dark ? palette.dark : palette.light;
  return [...themes, ...appearance.customThemes].find(theme => theme.id === appearance.themeID) ?? themes[dark ? 1 : 0];
}

export function bloodDarkSide(appearance: Appearance, dark: boolean): boolean {
  if (appearance.themeID === 'system') return dark;
  return liquidTheme(appearance, dark).isDark;
}

export function resolveBlood(appearance: Appearance, dark: boolean): BloodPalette {
  return bloodDarkSide(appearance, dark) ? bloodDark : bloodLight;
}

export function resolveFlat(appearance: Appearance, dark: boolean): BloodPalette {
  const theme = liquidTheme(appearance, dark);
  const palette = systemPalettes[chromeStyle(appearance)];
  if (palette && appearance.themeID === 'system') return theme.isDark ? palette.dark : palette.light;
  const base = palette ? (theme.isDark ? palette.dark : palette.light) : (theme.isDark ? bloodDark : bloodLight);
  return followTheme(base, theme);
}

export function resolveTheme(appearance: Appearance, dark: boolean): Theme {
  return liquidTheme(appearance, dark);
}
