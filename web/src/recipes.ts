// Recipes: one Markdown note per recipe, and the Paprika export reader that writes them.
// Same rules as Dear/Model/RecipeFormat.swift; the paprika cases in shared/import-fixtures.json keep the two in step.
import { namedNoteID } from './kanban/model.ts';

export const recipesFolderName = 'Recipes';
export const recipesIcon = 'utensils';
export const newRecipeTitle = 'New recipe';

const recipesRoot = /^Recipes(?: \d+)?$/;

export function isRecipesRoot(folder: string): boolean {
  return recipesRoot.test(folder);
}

/** A Recipes folder is the card board only once the integration owns it; the starter folder stays a plain folder. */
export function isRecipesFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return integrationFolders.includes(top) && recipesRoot.test(top);
}

export function blankRecipe(title = newRecipeTitle): string {
  return `# ${oneLine(title) || newRecipeTitle}\n\n## Ingredients\n- \n\n## Instructions\n1. \n`;
}

export type PaprikaPhoto = { name: string; filename: string; data: string };
export type PaprikaRecipe = {
  uid: string; hash: string; name: string; description: string; ingredients: string; directions: string; notes: string;
  nutrition: string; servings: string; prepTime: string; cookTime: string; totalTime: string; difficulty: string;
  rating: number; categories: string[]; source: string; sourceURL: string; imageURL: string; created: string;
  photo: string; photoData: string; photoLarge: string; photos: PaprikaPhoto[];
};
export type RecipeMarker = { uid: string; hash: string };
/** The picture a recipe note shows: full size first, then Paprika's thumbnail, then its web address. */
export type RecipePhoto = { source: 'photos' | 'thumbnail'; name: string; data: string } | { source: 'url'; url: string };

function text(value: unknown): string {
  if (typeof value === 'string') return value;
  if (typeof value === 'number' && Number.isFinite(value)) return String(value);
  return '';
}

/** A Paprika recipe from its JSON. Missing or odd fields read as empty. */
export function parsePaprika(raw: unknown): PaprikaRecipe | undefined {
  if (!raw || typeof raw !== 'object' || Array.isArray(raw)) return undefined;
  const row = raw as Record<string, unknown>;
  const rating = typeof row.rating === 'number' ? row.rating : Number(text(row.rating));
  const photos: PaprikaPhoto[] = [];
  if (Array.isArray(row.photos)) {
    for (const item of row.photos) {
      if (!item || typeof item !== 'object') continue;
      const photo = item as Record<string, unknown>;
      const data = text(photo.data);
      if (data) photos.push({ name: text(photo.name), filename: text(photo.filename), data });
    }
  }
  return {
    uid: text(row.uid), hash: text(row.hash), name: text(row.name), description: text(row.description),
    ingredients: text(row.ingredients), directions: text(row.directions), notes: text(row.notes), nutrition: text(row.nutritional_info),
    servings: text(row.servings), prepTime: text(row.prep_time), cookTime: text(row.cook_time), totalTime: text(row.total_time),
    difficulty: text(row.difficulty), rating: Number.isFinite(rating) ? rating : 0,
    categories: Array.isArray(row.categories) ? row.categories.filter((item): item is string => typeof item === 'string') : [],
    source: text(row.source), sourceURL: text(row.source_url), imageURL: text(row.image_url), created: text(row.created),
    photo: text(row.photo), photoData: text(row.photo_data), photoLarge: text(row.photo_large), photos,
  };
}

function oneLine(value: string): string {
  return value.replace(/\s+/g, ' ').trim();
}

/** Paragraph text: Windows line ends go, trailing spaces go, and runs of blank lines become one. */
function clean(value: string): string {
  return value.replace(/\r\n?/g, '\n').split('\n').map(line => line.replace(/[ \t]+$/, '')).join('\n')
    .replace(/\n{3,}/g, '\n\n').replace(/^\n+|\n+$/g, '');
}

const listMarker = /^(?:[-*•]|[0-9]+[.)])\s+/;

/** A short line such as "Prep" or "Make Rue" that names the group under it. */
function isGroupName(line: string): boolean {
  const words = line.split(/\s+/).filter(Boolean).length;
  return [...line].length <= 24 && words <= 3 && !/[.!?,;:]$/.test(line) && !/^[#>*•0-9-]/.test(line);
}

/**
 * Paprika's ingredients or directions as a list. Blank lines keep the groups apart. A short line that stands alone
 * before the next group, or that opens a group of long steps, stays a plain line naming that group, and numbering
 * starts again under it.
 */
export function recipeList(value: string, numbered: boolean): string {
  const blocks: string[][] = [];
  let block: string[] = [];
  for (const raw of clean(value).split('\n')) {
    const line = raw.trim();
    if (line) block.push(line);
    else if (block.length) { blocks.push(block); block = []; }
  }
  if (block.length) blocks.push(block);
  const out: string[] = [];
  let pending = '';
  let n = 1;
  blocks.forEach((lines, index) => {
    if (lines.length === 1 && index < blocks.length - 1 && isGroupName(lines[0])) {
      if (pending) out.push(pending);
      pending = lines[0];
      return;
    }
    let items = lines;
    let heading = '';
    if (lines.length > 1 && isGroupName(lines[0]) && [...lines[1]].length >= 60) {
      heading = lines[0];
      items = lines.slice(1);
    }
    if (pending && heading) { out.push(pending); pending = ''; }
    const title = pending || heading;
    pending = '';
    if (title) n = 1;
    const rows = items.map(item => {
      const body = item.replace(listMarker, '') || item;
      return numbered ? `${n++}. ${body}` : `- ${body}`;
    });
    out.push((title ? [title, ...rows] : rows).join('\n'));
  });
  if (pending) out.push(pending);
  return out.join('\n\n');
}

/** Categories as nested tags: "Merican" becomes #recipes/merican. */
export function categoryTags(categories: readonly string[]): string {
  const out: string[] = [];
  for (const raw of categories) {
    const slug = oneLine(raw).toLowerCase().replace(/ /g, '-').replace(/[^\p{L}\p{N}_-]/gu, '');
    if (slug && !out.includes(slug)) out.push(slug);
  }
  return out.map(slug => `#recipes/${slug}`).join(' ');
}

/** Times, servings, difficulty, stars, and category tags on one line. Empty parts are left out. */
export function recipeMeta(recipe: PaprikaRecipe): string {
  const parts: string[] = [];
  const add = (label: string, value: string) => { const shown = oneLine(value); if (shown) parts.push(`${label} ${shown}`); };
  add('Prep', recipe.prepTime);
  add('Cook', recipe.cookTime);
  add('Total', recipe.totalTime);
  add('Serves', recipe.servings);
  add('Difficulty', recipe.difficulty);
  const stars = Math.max(0, Math.min(5, Math.round(recipe.rating)));
  if (stars) parts.push('★'.repeat(stars));
  const tags = categoryTags(recipe.categories);
  if (tags) parts.push(tags);
  return parts.join(' · ');
}

function sourceLine(recipe: PaprikaRecipe): string {
  const parts: string[] = [];
  const source = oneLine(recipe.source);
  const url = oneLine(recipe.sourceURL);
  if (source) parts.push(source);
  if (url) parts.push(/^https?:\/\/\S+$/i.test(url) ? `<${url}>` : url);
  return parts.length ? `Source: ${parts.join(' · ')}` : '';
}

function markerPart(value: string): string {
  return value.replace(/[^A-Za-z0-9_-]/g, '');
}

const markerPattern = /<!-- paprika:([A-Za-z0-9_-]+)(?: ([A-Za-z0-9_-]+))? -->/;

/** The line earlier imports ended a recipe note with. Notes keep it only until `migrateRecipeMarkers` moves it to the store. */
export function readPaprikaMarker(body: string): RecipeMarker | undefined {
  const match = markerPattern.exec(body);
  return match ? { uid: match[1], hash: match[2] ?? '' } : undefined;
}

export function stripPaprikaMarker(body: string): string {
  return body.replace(/\n*<!-- paprika:[A-Za-z0-9_-]+(?: [A-Za-z0-9_-]+)? -->[ \t]*/, '');
}

export function recipeMarker(recipe: PaprikaRecipe): RecipeMarker | undefined {
  const uid = markerPart(recipe.uid);
  return uid ? { uid, hash: markerPart(recipe.hash) } : undefined;
}

/** The recipe note. `photo` is the picture's Markdown line, which differs between the apps and the web. */
export function recipeMarkdown(recipe: PaprikaRecipe, photo?: string): string {
  const blocks = [`# ${oneLine(recipe.name) || 'Untitled'}`];
  if (photo) blocks.push(photo);
  const meta = recipeMeta(recipe);
  if (meta) blocks.push(meta);
  const description = clean(recipe.description);
  if (description) blocks.push(description);
  const ingredients = recipeList(recipe.ingredients, false);
  if (ingredients) blocks.push(`## Ingredients\n${ingredients}`);
  const directions = recipeList(recipe.directions, true);
  if (directions) blocks.push(`## Instructions\n${directions}`);
  const nutrition = clean(recipe.nutrition);
  if (nutrition) blocks.push(`## Nutrition\n${nutrition}`);
  const notes = [clean(recipe.notes), sourceLine(recipe)].filter(Boolean).join('\n\n');
  if (notes) blocks.push(`## Notes\n${notes}`);
  return `${blocks.join('\n\n')}\n`;
}

function photoName(name: string, fallback: string): string {
  const clean = name.replace(/[/\\:]/g, '-').trim();
  const base = clean || `${markerPart(fallback) || 'photo'}.jpg`;
  return /\.(?:jpe?g|png|gif|webp|heic)$/i.test(base) ? base : `${base}.jpg`;
}

export function recipePhoto(recipe: PaprikaRecipe): RecipePhoto | undefined {
  const large = recipe.photos.find(photo => recipe.photoLarge && photo.filename === recipe.photoLarge) ?? recipe.photos[0];
  if (large) return { source: 'photos', name: photoName(large.filename, recipe.uid), data: large.data };
  if (recipe.photoData) return { source: 'thumbnail', name: photoName(recipe.photo, recipe.uid), data: recipe.photoData };
  const url = oneLine(recipe.imageURL);
  if (/^https?:\/\/\S+$/i.test(url)) return { source: 'url', url };
  return undefined;
}

/** The Markdown line for a recipe picture at `target`. */
export function photoLine(target: string): string {
  return `![photo](${target})`;
}

/** Paprika's "2022-12-13 22:50:50", read as the local time it was written in. */
export function createdParts(value: string): number[] | undefined {
  const match = /^(\d{4})-(\d{2})-(\d{2})[ T](\d{2}):(\d{2}):(\d{2})/.exec(value.trim());
  return match ? match.slice(1).map(Number) : undefined;
}

export function createdTime(value: string): number | undefined {
  const parts = createdParts(value);
  if (!parts) return undefined;
  const time = new Date(parts[0], parts[1] - 1, parts[2], parts[3], parts[4], parts[5]).getTime();
  return Number.isFinite(time) ? time : undefined;
}

const imagePattern = /!\[([^\]\n]*)\]\(\s*<?([^)\s>]+)>?/g;
const placeholderAlt = /^placeholder(?: · |$)/;

/** A recipe note's card picture: the first real photo, or else the placeholder found for it. */
export function recipePhotoTarget(body: string): string | undefined {
  let placeholder: string | undefined;
  for (const match of body.matchAll(imagePattern)) {
    if (!placeholderAlt.test(match[1])) return match[2];
    placeholder ??= match[2];
  }
  return placeholder;
}

export function hasRealPhoto(body: string): boolean {
  return [...body.matchAll(imagePattern)].some(match => !placeholderAlt.test(match[1]));
}

// MARK: The store

/**
 * `_recipes.md` in a Recipes folder: which note each Paprika recipe became, so a re-import updates or skips it, and whether
 * its placeholder photo was looked for. The note bodies stay free of import bookkeeping.
 */
export const recipeStoreBase = '_recipes';
export type RecipeStoreEntry = { uid: string; hash: string; note: string; checked: boolean };

/** The same note id for one Recipes folder's `_recipes.md` on every client, matching `RecipeFormat.storeID(folder:)` natively. */
export function recipeStoreID(folder: string): Promise<string> {
  return namedNoteID('recipes', folder.split('/')[0] ?? folder);
}

const storeHead = '---\nrecipes: paprika\n---\n';
const storeLine = /^- ([A-Za-z0-9_-]+) ([A-Za-z0-9_-]+|-) ([0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12})( checked)?$/;

export function isRecipeStore(note: { path: string; body: string }): boolean {
  const file = note.path.split('/').pop()?.replace(/\.md$/i, '').toLowerCase() ?? '';
  return file === recipeStoreBase || file.startsWith(`${recipeStoreBase} `) || note.body.startsWith(storeHead);
}

export function readRecipeStore(body: string): RecipeStoreEntry[] {
  const byUid = new Map<string, RecipeStoreEntry>();
  for (const raw of body.split(/\r?\n/)) {
    const match = storeLine.exec(raw.trim());
    if (match) byUid.set(match[1], { uid: match[1], hash: match[2] === '-' ? '' : match[2], note: match[3].toUpperCase(), checked: !!match[4] });
  }
  return [...byUid.values()];
}

/** Sorted by uid, so two clients writing the same entries write the same text. */
export function recipeStoreBody(entries: readonly RecipeStoreEntry[]): string {
  const byUid = new Map<string, RecipeStoreEntry>();
  for (const entry of entries) {
    const uid = markerPart(entry.uid);
    if (uid && /^[0-9A-Fa-f-]{36}$/.test(entry.note)) byUid.set(uid, { ...entry, uid, hash: markerPart(entry.hash) });
  }
  const lines = [...byUid.values()].sort((a, b) => (a.uid < b.uid ? -1 : a.uid > b.uid ? 1 : 0))
    .map(entry => `- ${entry.uid} ${entry.hash || '-'} ${entry.note.toUpperCase()}${entry.checked ? ' checked' : ''}`);
  return `${storeHead}# ${recipeStoreBase}\n\nDear keeps this note to match Paprika re-imports. Leave it as it is.\n${lines.length ? `\n${lines.join('\n')}\n` : ''}`;
}

/**
 * Notes still ending in an earlier import's marker: the marker moves into the store and comes off the note.
 * `changed` lists the notes to save, after the store is saved.
 */
export function migrateRecipeMarkers(notes: readonly { id: string; body: string }[], entries: readonly RecipeStoreEntry[]): { entries: RecipeStoreEntry[]; changed: { id: string; body: string }[] } {
  const byUid = new Map(entries.map(entry => [entry.uid, entry]));
  const changed: { id: string; body: string }[] = [];
  for (const note of notes) {
    const marker = readPaprikaMarker(note.body);
    if (!marker) continue;
    const known = byUid.get(marker.uid);
    if (!known || known.note !== note.id.toUpperCase()) byUid.set(marker.uid, { uid: marker.uid, hash: marker.hash, note: note.id.toUpperCase(), checked: false });
    changed.push({ id: note.id, body: stripPaprikaMarker(note.body) });
  }
  return { entries: [...byUid.values()], changed };
}

/** What a re-import does with one recipe: add a note, leave its note alone, or rewrite it because the recipe changed. */
export function recipeImportAction(entry: RecipeStoreEntry | undefined, hash: string, exists: (note: string) => boolean): 'add' | 'same' | 'update' {
  if (!entry || !exists(entry.note)) return 'add';
  return entry.hash === hash ? 'same' : 'update';
}

// MARK: Placeholder photos

/** A picture found for a recipe without one. `credit` says where it came from and under what license. */
export type PlaceholderPhoto = { url: string; credit: string };
export type PlaceholderResult = { state: 'found'; photo: PlaceholderPhoto } | { state: 'none' } | { state: 'failed' };
export type PhotoLookup = () => Promise<PlaceholderPhoto | undefined>;

const titlesWithoutSearch = new Set([newRecipeTitle.toLowerCase(), 'untitled']);

function cleanCredit(value: string): string {
  const text = value.replace(/<[^>]*>/g, ' ').replace(/&amp;/g, '&').replace(/&quot;/g, '"').replace(/&#0?39;/g, "'").replace(/&nbsp;/g, ' ')
    .replace(/[[\]()<>\\]/g, ' ');
  const line = oneLine(text);
  return [...line].length > 160 ? [...line].slice(0, 160).join('').trim() : line;
}

/** A picture address that stays one Markdown link target. */
function linkTarget(url: string): string {
  return url.trim().replace(/[ ()<>]/g, char => `%${char.charCodeAt(0).toString(16).toUpperCase().padStart(2, '0')}`);
}

/** The placeholder's Markdown line. Its alt text marks it, so a real photo added later wins the card and replaces it. */
export function placeholderLine(photo: PlaceholderPhoto): string {
  const credit = cleanCredit(photo.credit);
  return `![${credit ? `placeholder · ${credit}` : 'placeholder'}](${linkTarget(photo.url)})`;
}

/** The placeholder goes where an imported photo would: right under the title. A note that has any picture is left alone. */
export function withPlaceholder(body: string, photo: PlaceholderPhoto): string {
  if (recipePhotoTarget(body)) return body;
  const line = placeholderLine(photo);
  if (!body.startsWith('# ')) return `${line}\n\n${body}`;
  const end = body.indexOf('\n');
  const head = end < 0 ? body : body.slice(0, end);
  const rest = body.slice(head.length);
  return `${head}\n\n${line}${rest.startsWith('\n') ? rest : `\n${rest}`}`;
}

/** Once a note has a real photo, its placeholder line comes out. */
export function withoutPlaceholder(body: string): string {
  if (!hasRealPhoto(body)) return body;
  return body.replace(/\n*!\[placeholder(?: · [^\]\n]*)?\]\([^)\n]*\)[ \t]*/g, '');
}

/** The recipe page from the note's `Source:` line. */
export function recipeSourceURL(body: string): string | undefined {
  return /^Source:.*<(https?:\/\/[^\s>]+)>[ \t]*$/m.exec(body)?.[1];
}

export function searchTitle(title: string): string {
  const shown = oneLine(title);
  return shown && !titlesWithoutSearch.has(shown.toLowerCase()) ? shown : '';
}

export function openverseURL(title: string): string {
  return `https://api.openverse.org/v1/images/?q=${encodeURIComponent(searchTitle(title))}&page_size=5&mature=false`;
}

export function commonsURL(title: string): string {
  const search = encodeURIComponent(`${searchTitle(title)} filetype:bitmap`);
  return `https://commons.wikimedia.org/w/api.php?action=query&format=json&formatversion=2&origin=*&generator=search&gsrnamespace=6&gsrlimit=5&gsrsearch=${search}&prop=imageinfo&iiprop=url%7Cextmetadata&iiextmetadatafilter=Artist%7CLicenseShortName%7CObjectName&iiurlwidth=640`;
}

const record = (value: unknown): Record<string, unknown> | undefined => value && typeof value === 'object' && !Array.isArray(value) ? value as Record<string, unknown> : undefined;
const https = (value: unknown): string => typeof value === 'string' && /^https:\/\/\S+$/i.test(value) ? value : '';

function licenseName(license: string, version: string): string {
  const name = license.toLowerCase();
  if (name === 'cc0') return 'CC0';
  if (name === 'pdm') return 'Public Domain Mark';
  return name ? oneLine(`CC ${name.toUpperCase()} ${version}`) : '';
}

/** The first Openverse result with a picture: its thumbnail, with title, creator, and license as the credit. */
export function openversePhoto(data: unknown): PlaceholderPhoto | undefined {
  const results = record(data)?.results;
  if (!Array.isArray(results)) return undefined;
  for (const raw of results) {
    const row = record(raw);
    if (!row || row.mature === true) continue;
    const url = https(row.thumbnail) || https(row.url);
    if (!url) continue;
    const title = cleanCredit(text(row.title));
    const creator = cleanCredit(text(row.creator));
    const license = licenseName(text(row.license), text(row.license_version));
    const credit = [title ? `"${title}"` : '', creator ? `by ${creator}` : ''].filter(Boolean).join(' ');
    return { url, credit: [credit, license, 'via Openverse'].filter(Boolean).join(', ') };
  }
  return undefined;
}

/** The best-ranked Wikimedia Commons file with a thumbnail, credited from its file page. */
export function commonsPhoto(data: unknown): PlaceholderPhoto | undefined {
  const pages = record(record(data)?.query)?.pages;
  if (!Array.isArray(pages)) return undefined;
  const ranked = pages.map(record).filter((page): page is Record<string, unknown> => !!page)
    .sort((a, b) => (typeof a.index === 'number' ? a.index : Infinity) - (typeof b.index === 'number' ? b.index : Infinity));
  for (const page of ranked) {
    const info = Array.isArray(page.imageinfo) ? record(page.imageinfo[0]) : undefined;
    const url = https(info?.thumburl);
    if (!info || !url) continue;
    const meta = record(info.extmetadata) ?? {};
    const value = (key: string) => cleanCredit(text(record(meta[key])?.value));
    const title = value('ObjectName');
    const artist = value('Artist');
    const credit = [title ? `"${title}"` : '', artist ? `by ${artist}` : ''].filter(Boolean).join(' ');
    return { url, credit: [credit, value('LicenseShortName'), 'via Wikimedia Commons'].filter(Boolean).join(', ') };
  }
  return undefined;
}

/** How a placeholder is looked for, injected so tests can stand in for the network. Each may throw on a failed request. */
export type PlaceholderSources = {
  pagePhoto: (url: string) => Promise<PlaceholderPhoto | undefined>;
  getJSON: (url: string) => Promise<unknown>;
};

/** In order: the recipe page's own picture, then Openverse, then Wikimedia Commons. */
export function placeholderLookups(title: string, source: string | undefined, sources: PlaceholderSources): PhotoLookup[] {
  const lookups: PhotoLookup[] = [];
  if (source) lookups.push(() => sources.pagePhoto(source));
  if (searchTitle(title)) {
    lookups.push(async () => openversePhoto(await sources.getJSON(openverseURL(title))));
    lookups.push(async () => commonsPhoto(await sources.getJSON(commonsURL(title))));
  }
  return lookups;
}

/** The first lookup that finds a picture. When none does, `failed` means a request failed and the next pass tries again. */
export async function findPlaceholder(lookups: readonly PhotoLookup[]): Promise<PlaceholderResult> {
  let failed = false;
  for (const lookup of lookups) {
    try {
      const photo = await lookup();
      if (photo?.url) return { state: 'found', photo };
    } catch {
      failed = true;
    }
  }
  return failed ? { state: 'failed' } : { state: 'none' };
}

async function gunzip(bytes: Uint8Array<ArrayBuffer>): Promise<Uint8Array<ArrayBuffer> | undefined> {
  try {
    const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'));
    return new Uint8Array(await new Response(stream).arrayBuffer());
  } catch {
    return undefined;
  }
}

/** One `.paprikarecipe`: gzip JSON as Paprika writes it, or plain JSON. */
export async function readPaprikaRecipe(bytes: Uint8Array<ArrayBuffer>): Promise<PaprikaRecipe | undefined> {
  const raw = bytes.length > 2 && bytes[0] === 0x1f && bytes[1] === 0x8b ? await gunzip(bytes) : bytes;
  if (!raw) return undefined;
  try {
    return parsePaprika(JSON.parse(new TextDecoder().decode(raw).replace(/^\uFEFF/, '')));
  } catch {
    return undefined;
  }
}
