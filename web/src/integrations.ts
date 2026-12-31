import type { HomeBubble } from './welcome.ts';

export type IntegrationID = Exclude<HomeBubble['id'], 'note'>;
export type Platform = 'Mac' | 'iPhone' | 'Web';
export type CatalogEntry = { id: IntegrationID; kind: string; name: string; icon: string; tagline: string; platforms: Platform[] };

/** The marketplace list. `shared/integrations.json` holds the same entries for the Mac and iPhone. */
export const integrationCatalog: CatalogEntry[] = [
  { id: 'kanban', kind: 'kanban', name: 'Kanban', icon: 'file-text', tagline: 'Named boards of lanes and cards that sync on every device.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'mindmap', kind: 'mindmap', name: 'Mind Map', icon: 'lightbulb', tagline: 'Mind maps of branches you fold, zoom, and pan, synced on every device.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'house', kind: 'house', name: 'House', icon: 'home', tagline: 'A small tile for each chore, with a countdown and wheels for how often.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'countdown', kind: 'countdown', name: 'Countdown', icon: 'calendar', tagline: 'A full-width box for each event, with days, weeks, or months until it.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'gifts', kind: 'gifts', name: 'Wish List', icon: 'fa-gift', tagline: 'A wish list for anything you want from any store, plus the gifts you plan to give.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'accounts', kind: 'accounts', name: 'Accounts', icon: 'briefcase', tagline: 'A tile for each monthly bill, with the last twelve months drawn on it.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'topten', kind: 'topten', name: 'Top 10', icon: 'star', tagline: 'A tile for each ranked list, with slots 1 to 10 you edit in place.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'github', kind: 'github', name: 'GitHub', icon: 'code', tagline: 'A note for each repository you choose, from a personal access token.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'gitlab', kind: 'gitlab', name: 'GitLab', icon: 'git-branch', tagline: 'A note for each project on gitlab.com or your own server.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'readwise', kind: 'readwise', name: 'Readwise', icon: 'fa-quote-right', tagline: 'A note for each book, article, or podcast you highlight in Readwise.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'songs', kind: 'songs', name: 'Songs', icon: 'music', tagline: 'Write lyrics, page them for an iPhone, and drop chord pills on the screen.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'lightr', kind: 'lightr', name: 'Lightr', icon: 'flame', tagline: 'Design a lighter wrap, preview it in 3D, and print a Letter sheet.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'inspiration', kind: 'inspiration', name: 'Inspiration', icon: 'globe', tagline: 'Add a bubble, name it or fill it with a photo, and drag it on the globe.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'prompts', kind: 'prompts', name: 'Prompts', icon: 'message-square', tagline: 'Project prompts with Repo, Persona, UI, and the other menus, compiled and copied on every device.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'recipes', kind: 'recipes', name: 'Recipes', icon: 'utensils', tagline: 'A photo card for each recipe, with a Paprika importer to bring them all over.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'raindrop', kind: 'raindrop', name: 'Raindrop', icon: 'bookmark', tagline: 'Your Raindrop.io bookmarks as notes, synced both ways.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'skills', kind: 'skills', name: 'Skills', icon: 'file-text', tagline: 'Agent skills with SKILL.md, scripts, references, and assets. Install from a URL or start from the template.', platforms: ['Mac', 'iPhone', 'Web'] },
  { id: 'calendar', kind: 'calendar', name: 'Calendar', icon: 'calendar', tagline: "Today and tomorrow's Apple Calendar events, one click from a meeting note.", platforms: ['Mac', 'iPhone'] },
  { id: 'vault', kind: 'vault', name: 'Vault', icon: 'fa-key', tagline: 'Finds passwords and keys in your notes and keeps them masked.', platforms: ['Mac', 'iPhone'] },
  { id: 'wordpress', kind: 'wordpress', name: 'WordPress', icon: 'fa-rss', tagline: 'Publish notes to your self-hosted WordPress site as draft posts.', platforms: ['Mac'] },
  { id: 'dev', kind: 'dev', name: 'Dev Folder', icon: 'laptop', tagline: 'A note for each project in a folder on your Mac.', platforms: ['Mac'] },
];

export const addsOnWeb = (entry: CatalogEntry) => entry.platforms.includes('Web');

/** Matches the Mac and iPhone: these integrations can be added more than once. */
export const allowsMultiple = (id: IntegrationID) => id === 'kanban' || id === 'github' || id === 'gitlab' || id === 'wordpress' || id === 'dev';

export function unavailableHere(entry: CatalogEntry) {
  if (addsOnWeb(entry)) return '';
  return entry.platforms.includes('iPhone') ? 'Add it on the Mac or iPhone.' : 'Add it in the Mac app.';
}

const pendingKey = 'dear.pendingIntegration';

/** `?add=<id>` from the marketplace, kept until the person has signed in. */
export function takeAddRequest(search: string, storage: Pick<Storage, 'getItem' | 'setItem' | 'removeItem'> | undefined): IntegrationID | undefined {
  const requested = new URLSearchParams(search).get('add');
  const known = (id: string | null) => integrationCatalog.find(entry => entry.id === id)?.id;
  if (known(requested)) {
    try { storage?.setItem(pendingKey, requested!); } catch { /* private mode keeps it for this load */ }
    return known(requested);
  }
  try { return known(storage?.getItem(pendingKey) ?? null); } catch { return undefined; }
}

export function clearAddRequest(storage: Pick<Storage, 'removeItem'> | undefined) {
  try { storage?.removeItem(pendingKey); } catch { /* nothing stored */ }
}
