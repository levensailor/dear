// Recipes: one Markdown note per recipe, and the Paprika export reader that writes them.
// Same rules as Dear/Model/RecipeFormat.swift; the paprika cases in shared/import-fixtures.json keep the two in step.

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

/** Where a re-import finds the note: Paprika's uid, and the hash that changes when the recipe does. */
export function paprikaMarker(uid: string, hash: string): string {
  const id = markerPart(uid);
  const version = markerPart(hash);
  return version ? `<!-- paprika:${id} ${version} -->` : `<!-- paprika:${id} -->`;
}

export function readPaprikaMarker(body: string): RecipeMarker | undefined {
  const match = /<!-- paprika:([A-Za-z0-9_-]+)(?: ([A-Za-z0-9_-]+))? -->/.exec(body);
  return match ? { uid: match[1], hash: match[2] ?? '' } : undefined;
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
  const marker = recipeMarker(recipe);
  if (marker) blocks.push(paprikaMarker(marker.uid, marker.hash));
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

/** The first picture in a recipe note, for its card. */
export function recipePhotoTarget(body: string): string | undefined {
  const match = /!\[[^\]\n]*\]\(\s*<?([^)\s>]+)>?/.exec(body);
  return match?.[1];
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
