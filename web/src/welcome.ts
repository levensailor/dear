export const WELCOME_ID = 'DEAF0000-0000-4000-8000-000000000001';

export type DeviceID = 'macos' | 'ios' | 'web';

export const devices: { id: DeviceID; label: string }[] = [
  { id: 'macos', label: 'macOS' },
  { id: 'ios', label: 'iOS' },
  { id: 'web', label: 'Web' },
];

/** The checklist shipped before the device guide. An unedited copy is replaced. */
export const stockWelcome = `# Welcome to Dear

Notes here are plain markdown files. They sync through your iCloud account and you can open them in any editor.

- Use \`#tags\` anywhere, nested like \`#work/ideas\`
- Folders in the sidebar are real folders
- Pin a note from its context menu
- Pick a theme in Settings

- [ ] Import your Bear notes: in Bear choose File > Backup Notes, then use Import Bear Backup in Dear
- [ ] Add the starter folders from the sidebar menu`;

const normalize = (value: string) => value.replace(/\r\n/g, '\n').trim();

export function isStockWelcome(body: string): boolean {
  return normalize(body) === normalize(stockWelcome);
}

export function isWelcomeNote(note: { id: string; title: string }): boolean {
  return note.id === WELCOME_ID || note.title === 'Welcome to Dear';
}

const guideMarker = '<!-- device: ';

/** A copy of the device guide, as opposed to a note someone happened to title "Welcome to Dear". */
export function isWelcomeGuide(note: { id: string; title: string; body: string }): boolean {
  return note.id === WELCOME_ID || (note.title === 'Welcome to Dear' && note.body.includes(guideMarker));
}

/**
 * The guide copies to move to the Trash so one remains. Every client keeps the same one, the fixed id first and
 * otherwise the lowest id, so two devices cleaning up at once never trash each other's keeper.
 */
export function extraWelcomeGuides(liveNotes: readonly { id: string; title: string; body: string; partial?: boolean }[]): string[] {
  const guides = liveNotes.filter(note => !note.partial && isWelcomeGuide(note));
  if (guides.length < 2) return [];
  const keep = guides.find(note => note.id === WELCOME_ID) ?? guides.reduce((low, note) => (note.id < low.id ? note : low));
  return guides.filter(note => note.id !== keep.id).map(note => note.id);
}

/** The guide is created only for a library with no notes at all, Trash included: someone signing in for the first time. */
export function seedsWelcome(allNotes: readonly unknown[]): boolean {
  return allNotes.length === 0;
}

/** Shared introduction plus the section for one device. The other devices stay in the file. */
export function welcomeSlice(markdown: string, device: DeviceID): string {
  const marker = '<!-- device: ';
  const intro: string[] = [];
  const sections = new Map<string, string[]>();
  let current: string | undefined;
  for (const line of markdown.split(/\r?\n/)) {
    if (line.startsWith(marker) && line.endsWith(' -->')) {
      current = line.slice(marker.length, -4).trim();
      sections.set(current, []);
      continue;
    }
    if (current) sections.get(current)?.push(line);
    else intro.push(line);
  }
  return [...intro, ...(sections.get(device) ?? [])].join('\n').trim();
}

export type HomeBubble = { id: 'note' | 'github' | 'gitlab' | 'dev' | 'songs' | 'lightr' | 'inspiration' | 'prompts' | 'recipes' | 'skills' | 'accounts' | 'raindrop' | 'calendar' | 'house' | 'countdown' | 'topten' | 'gifts' | 'kanban' | 'mindmap' | 'vault' | 'readwise' | 'wordpress'; label: string; icon: string };

export const homeBubbles: HomeBubble[] = [
  { id: 'note', label: 'Note', icon: 'book-open' },
  { id: 'github', label: 'GitHub', icon: 'code' },
  { id: 'gitlab', label: 'GitLab', icon: 'git-branch' },
  { id: 'readwise', label: 'Readwise', icon: 'fa-quote-right' },
  { id: 'dev', label: 'Dev', icon: 'laptop' },
  { id: 'songs', label: 'Songs', icon: 'music' },
  { id: 'lightr', label: 'Lightr', icon: 'flame' },
  { id: 'inspiration', label: 'Inspiration', icon: 'globe' },
  { id: 'prompts', label: 'Prompts', icon: 'message-square' },
  { id: 'recipes', label: 'Recipes', icon: 'utensils' },
  { id: 'skills', label: 'Skills', icon: 'file-text' },
  { id: 'accounts', label: 'Accounts', icon: 'briefcase' },
  { id: 'raindrop', label: 'Raindrop', icon: 'bookmark' },
  { id: 'calendar', label: 'Calendar', icon: 'calendar' },
  { id: 'house', label: 'House', icon: 'home' },
  { id: 'countdown', label: 'Countdown', icon: 'calendar' },
  { id: 'topten', label: 'Top 10', icon: 'star' },
  { id: 'gifts', label: 'Wish List', icon: 'fa-gift' },
  { id: 'kanban', label: 'Kanban', icon: 'file-text' },
  { id: 'mindmap', label: 'Mind Map', icon: 'lightbulb' },
  { id: 'vault', label: 'Vault', icon: 'fa-key' },
  { id: 'wordpress', label: 'WordPress', icon: 'fa-rss' },
];

export const integrationSummaries: Record<Exclude<HomeBubble['id'], 'note'>, string> = {
  github: 'A personal access token with the repo and read:org scopes. A token saved on the Mac, iPhone, or web app works on the others. You choose which repositories get a note.',
  gitlab: 'A personal access token with the read_api scope, for gitlab.com or your own server. A token saved on the Mac, iPhone, or web app lists the same projects on the others.',
  readwise: 'A Readwise access token, saved once for the Mac, iPhone, and web app. Each book, article, or podcast becomes a note in a Readwise folder, with its author, source, tags, and every highlight. Dear rewrites the highlights on each sync and keeps what you write under My notes. Notes stay if you revoke the token.',
  dev: 'On a Mac, point Dear at a folder of projects, usually ~/dev. Each project becomes a note, and edits are saved in that folder. This integration is not on iPhone, iPad, or the web.',
  songs: 'A lyrics editor with an iPhone on the page. Page breaks, pink and green cues, and chord pills show where each line lands. The songs are notes, so they sync to the Mac, iPhone, and web.',
  lightr: 'A lighter-wrap studio. Paste art, preview it on a lighter, remove a background, and print a six-slot Letter sheet. Each wrap is a note, so it syncs to the Mac, iPhone, and web.',
  inspiration: 'Click a spot on the globe without spinning it, and a plus appears there to add a bubble. Click a bubble to name it or add a photo that fills the circle. Drag a bubble, then click the globe to save its place. The board is a note, so it returns the same way on the Mac, iPhone, and web.',
  prompts: 'A note for each project prompt. Write the instructions, pick Repo, Env, UI, Data, Persona, QA, Logs, Integrations, Artifacts, and Ship, then Copy the compiled prompt. Optimize rewrites the instructions with a connected AI provider. Launch runs on the Mac. The prompts are notes, so they sync to the Mac, iPhone, and web.',
  recipes: 'A photo card for each recipe. Opening one shows its note: the photo, times and stars, ingredients, and instructions. Import from Paprika on the board reads a Paprika export (.paprikarecipes), and importing it again updates changed recipes instead of adding copies. A recipe without a photo gets a matching picture when one can be found. The recipes are notes, so they sync to the Mac, iPhone, and web.',
  skills: 'A list of skills. Opening one shows SKILL.md and the files in scripts, references, and assets. Install a skill from a URL or start one from the template. A Mac also keeps the files in ~/.agents/skills.',
  accounts: 'A tile for each monthly bill: provider, account number, sign-in link, autopay, and last payment, with the last twelve months drawn on the tile. Sync Gmail, Configure Gmail, Link bank, and Sync bank sit above the tiles. An empty folder starts with Power, Water, Mortgage/Rent, Gym, and Internet.',
  raindrop: 'Paste a Raindrop.io Test token from Settings, Integrations, then your app. Each collection becomes a folder and each bookmark a note with its link, excerpt, tags, note, and highlights. Edits, moves, and deletes sync both ways, and a deleted bookmark goes to Raindrop’s Trash. The token syncs to your other devices through iCloud.',
  calendar: 'On the Mac and iPhone, Calendar shows today and tomorrow’s events from Apple Calendar. Click an event to open or create its meeting note in your Meetings folder, using the Default template. This page shows the synced meeting notes.',
  house: 'A small tile for each chore, with a countdown badge in the corner. Two wheels set how often, from 1 to 10 days, weeks, months, or years, and save on their own. Reset records that you did it today. An empty folder starts with everyday upkeep, from an oil change to an air filter every 3 months.',
  countdown: 'A full-width box for each event, with a large name and icon and the days, weeks, or months until it. Sooner events sit at the top. A plus box adds one with a name, a date, and an icon. Hide past events starts off. The notes sync to the Mac, iPhone, and web.',
  topten: 'A tile for each ranked list, numbered 1 to 10. Click a slot to type in it, and it saves when you leave it. A plus adds a list for any topic. It starts with Comedies, Horror Movies, Christmas Movies, Actors, TV Series, Albums, Fast Food Restaurants, Books, and Live Performances, and adding it again only fills in the ones that are missing.',
  gifts: 'Lists of things you want and gifts you plan to give. Paste a product link to add it with its photo, price, and stock, or add a photo yourself by pasting, dropping, or choosing one. Mark each item Wanted, Purchased, or Received, and sort by priority or price. Item notes stay out of All Notes, Spotlight, and Siri.',
  kanban: 'A board of lanes and cards. You name the board, and that name is what shows under Integrations. A new board starts with one lane.',
  mindmap: 'A mind map with your map name at the center and branches around it, each top-level branch in its own color. You name the map, and that name shows under Integrations. Keep more maps as tabs above the canvas. Fold a branch to hide it behind a count, and zoom, pan, or fit the map to the window.',
  vault: 'On the Mac and iPhone, the Vault finds passwords, PINs, keys, tokens, and card or account numbers in your notes, on the device. Values stay masked until you unlock it with Touch ID, Face ID, or your device password. Add it from the marketplace in the Mac or iPhone app. The web app does not scan notes.',
  wordpress: 'On a Mac, publish a note to your self-hosted WordPress site as a draft post in block editor format. Sign in with your site address, username, and an Application Password from wp-admin, which stays in that Mac’s Keychain. Add it from the marketplace in the Mac app. Publishing from iPhone and the web comes later.',
};
