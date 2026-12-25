import { billResets, billSchedule, billScheduleLines, withBillSchedule, type BillSchedule } from './bills.ts';
import { conflictCopyBody, noteFrontMatterTags, noteTitle, retitled, splitFrontMatter, titleParts } from './frontMatter.ts';
import { todayISO } from './house.ts';
import { isBoardListing } from './kanban/model.ts';
import { isMapListing } from './mindmap/model.ts';

export type Note = { id: string; path: string; body: string; modified: number; pinned: boolean; title: string; folder: string; tags: string[]; links: string[]; changeTag?: string; partial?: boolean; kind?: string; repoHost?: string; repoFullName?: string; snippet?: string };

export const titleKey = (value: string) => value.trim().normalize('NFKD').replace(/\p{M}/gu, '').toLowerCase();
export const wikiPattern = () => /\[\[([^\]|\n]+)(?:\|([^\]\n]*))?\]\]/g;

/** File name for a note title. A slash in the title is not a folder. */
export function noteFileBase(title: string): string {
  const cleaned = title.replace(/[\r\n]/g, ' ').replace(/[/\\:*?"<>|]/g, '-').replace(/^[. ]+|[. ]+$/g, '').slice(0, 60).trim();
  return cleaned || 'Untitled';
}

/** Front matter and the leading heading, including its trailing newline, then the text below. The title field shows the heading. */
export function splitTitleHeading(body: string): { prefix: string; rest: string } {
  const parts = titleParts(body);
  return { prefix: parts.front + parts.heading, rest: parts.rest };
}

/** Puts `title` where the note's title comes from. A heading keeps its level. An empty note becomes a heading. */
export function withTitle(body: string, title: string): string {
  return retitled(body, title);
}

export function noteFromFields(id: string, path: string, body: string, modified: number, pinned: boolean, changeTag?: string): Note {
  const title = noteTitle(body);
  const prose = splitFrontMatter(body).rest.replace(/```[\s\S]*?(?:```|$)|~~~[\s\S]*?(?:~~~|$)|`[^`\n]*`/g, ' ').replace(/^#{1,6}[ \t]+.*$/gm, ' ');
  return {
    id, path, body, modified, pinned, title, ...(changeTag ? { changeTag } : {}),
    folder: path.split('/').slice(0, -1).join('/'),
    tags: [...new Set([...[...prose.matchAll(/(?:^|\s)#(\p{L}[\p{L}\p{N}_/-]*)/gu)].map(match => match[1]), ...noteFrontMatterTags(body)])].sort(),
    links: [...new Set([...prose.matchAll(wikiPattern())].map(match => titleKey(match[1])))],
  };
}

// A list shell from path, date, and pin. Body, tags, and links arrive later.
export function catalogNote(id: string, path: string, modified: number, pinned: boolean, changeTag?: string): Note {
  const file = path.split('/').pop()?.replace(/\.md$/i, '') || 'Untitled';
  return {
    id, path, body: '', modified, pinned, partial: true, title: file || 'Untitled', ...(changeTag ? { changeTag } : {}),
    folder: path.split('/').slice(0, -1).join('/'), tags: [], links: [],
  };
}

export const byRecent = (a: Note, b: Note) => Number(b.pinned) - Number(a.pinned) || b.modified - a.modified;

/** Top-level folder names that belong to an integration. Kanban and Mind Map folders are named by the user, so their notes are recognized by body. */
const integrationRoots = ['Skills', 'GitHub', 'GitLab', 'Dev', 'Accounts', 'Bookmarks', 'Raindrop', 'House', 'Top 10', 'Gifts', 'Songs', 'Lightr', 'Inspiration', 'Prompts'];
const integrationRoot = new RegExp(`^(?:${integrationRoots.join('|')})(?: [0-9]+)?$`);
const reservedFolder = new RegExp(`^(?:${[...integrationRoots, '_Trash'].join('|')})(?: [0-9]+)?$`);

/** An integration's folder name. Folders synced before a name was reserved are dropped instead of failing the list. */
export function isReservedFolder(name: string): boolean {
  return reservedFolder.test(name);
}

/** A folder name the user typed. Slashes become dashes. Integration names are refused. */
export function folderName(raw: string): string | undefined {
  let name = raw.replace(/[/\\:?*"<>|]/g, '-').replace(/^[\s.]+|[\s.]+$/g, '');
  if (name.length > 60) name = name.slice(0, 60).replace(/[\s.]+$/g, '');
  if (!name || reservedFolder.test(name)) return;
  return name;
}

/** Ids from a note drag. Anything else dropped on a folder is ignored. */
export function draggedNoteIDs(raw: string): string[] {
  const lines = raw.split(/\r?\n/);
  if (lines[0] !== 'dear-notes:') return [];
  return lines.slice(1).map(id => id.trim()).filter(Boolean);
}

// Matches the native NoteStore.uniquePath: "Untitled.md", then "Untitled 2.md", compared case-insensitively.
export function uniquePath(notes: Note[], folder: string, base = 'Untitled'): string {
  const taken = new Set(notes.map(note => note.path.toLowerCase()));
  const path = (name: string) => folder ? `${folder}/${name}.md` : `${name}.md`;
  let candidate = path(base);
  for (let n = 2; taken.has(candidate.toLowerCase()); n++) candidate = path(`${base} ${n}`);
  return candidate;
}

// Same as native Conflict.copyBody: the title gets " (conflict copy)", and the front matter stays a fence.
export function conflictCopy(body: string): string {
  return conflictCopyBody(body);
}

// Plain prose preview for the note list, stripped of Markdown syntax noise.
// Long lines are picture data. Scanning them on every redraw freezes clicks.
export function noteExcerpt(body: string): string {
  const lines: string[] = [];
  let droppedTitle = false;
  let i = splitFrontMatter(body).head.length;
  while (i < body.length && lines.length < 12) {
    let end = body.indexOf('\n', i);
    if (end < 0) end = body.length;
    const cr = end > i && body.charCodeAt(end - 1) === 13 ? end - 1 : end;
    const wide = cr - i > 500;
    const line = wide ? '' : body.slice(i, cr).trim();
    i = end + 1;
    if (!line) {
      if (wide && !droppedTitle) droppedTitle = true;
      continue;
    }
    if (!droppedTitle) { droppedTitle = true; continue; }
    lines.push(line);
  }
  return lines
    .filter(line => !/^\|?(?:\s*:?-+:?\s*\|)+\s*:?-+:?\s*\|?$/.test(line) && !/^[-*_]{3,}$/.test(line) && !/^```|^~~~/.test(line))
    .map(line => line
      .replace(/^#+\s+/, '')
      .replace(/^>\s?/, '')
      .replace(/^(?:[-+*]|\d+[.)])\s+(?:\[[ xX]\]\s+)?/, '')
      .replace(/!\[([^\]]*)\]\([^)]*\)/g, '$1')
      .replace(/\[([^\]]+)\]\([^)]*\)/g, '$1')
      .replace(/\[\[([^\]|]+)(?:\|([^\]]+))?\]\]/g, (_, target: string, label?: string) => label || target)
      .replace(/(?:^|\s)#\p{L}[\p{L}\p{N}_/-]*/gu, ' ')
      .replace(/\|/g, ' ')
      .replace(/[*_~`]/g, '')
      .replace(/\s+/g, ' ')
      .trim())
    .filter(Boolean)
    .join(' ')
    .slice(0, 140);
}

export function formatModified(timestamp: number): string {
  if (!timestamp || !Number.isFinite(timestamp)) return '';
  const date = new Date(timestamp);
  const now = new Date();
  const sameYear = date.getFullYear() === now.getFullYear();
  return date.toLocaleDateString(undefined, sameYear ? { month: 'short', day: 'numeric' } : { month: 'short', day: 'numeric', year: 'numeric' });
}

export const isTrashed = (note: Note) => note.path.startsWith('_Trash/');

export function trashPath(notes: Note[], note: Note): string {
  const base = note.path.split('/').pop()?.replace(/\.md$/i, '') || 'Untitled';
  return uniquePath(notes, '_Trash', base);
}

export function rangeIDs(ids: readonly string[], anchor: string, target: string): string[] {
  const start = ids.indexOf(anchor);
  const end = ids.indexOf(target);
  if (start < 0 || end < 0) return [target];
  const [lo, hi] = start < end ? [start, end] : [end, start];
  return ids.slice(lo, hi + 1);
}

export function isIntegrationNote(note: Note, folders: readonly string[] = []): boolean {
  return folders.some(folder => folder && (note.folder === folder || note.folder.startsWith(`${folder}/`)));
}

/**
 * A note an integration owns: under a reserved integration folder, under a folder an integration was given, or a
 * Kanban or Mind Map board. It shows only on its integration's page. Native mirrors this in `NotePaths.isIntegrationOwned`.
 */
export function isIntegrationOwned(note: Note, folders: readonly string[] = []): boolean {
  return integrationRoot.test(note.folder.split('/')[0]) || isIntegrationNote(note, folders) || isBoardListing(note) || isMapListing(note);
}

/** All Notes, Pinned, To do, and tag views list only the user's own notes. */
export function isGeneralView(filter: string): boolean {
  return filter === 'all' || filter === 'pinned' || filter === 'tasks' || filter.startsWith('tag:');
}

/** Whether a note shows in the list for `filter`, leaving integration notes out of the general views. */
export function inView(note: Note, filter: string, query: string, folders: readonly string[] = []): boolean {
  return matchesNote(note, filter, query) && (!isGeneralView(filter) || !isIntegrationOwned(note, folders));
}

/** Tags of the user's own notes, with each parent of a nested tag, A to Z. */
export function generalTags(notes: readonly Note[], folders: readonly string[] = []): string[] {
  return [...new Set(notes.filter(note => !isTrashed(note) && !isIntegrationOwned(note, folders)).flatMap(note => note.tags.flatMap(tag => {
    const parts = tag.split('/');
    return parts.map((_, i) => parts.slice(0, i + 1).join('/'));
  })))].sort();
}

const skillRoot = /^Skills(?: \d+)?$/;

/** Top-level Skills folders, including "Skills 2", whether or not appearance has listed them yet. */
export function skillRoots(folders: readonly string[]): string[] {
  return [...new Set(folders.map(folder => folder.split('/')[0]).filter(folder => skillRoot.test(folder)))].sort();
}

export function isSkillsFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return integrationFolders.includes(top) && skillRoot.test(top);
}

const githubRoot = /^GitHub(?: \d+)?$/;

/** Top-level GitHub folders, including "GitHub 2", whether or not appearance has listed them yet. */
export function githubRoots(folders: readonly string[]): string[] {
  return [...new Set(folders.map(folder => folder.split('/')[0]).filter(folder => githubRoot.test(folder)))].sort();
}

export function isGithubFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return integrationFolders.includes(top) && githubRoot.test(top);
}

const gitlabRoot = /^GitLab(?: \d+)?$/;

/** Top-level GitLab folders, including "GitLab 2", whether or not appearance has listed them yet. */
export function gitlabRoots(folders: readonly string[]): string[] {
  return [...new Set(folders.map(folder => folder.split('/')[0]).filter(folder => gitlabRoot.test(folder)))].sort();
}

export function isGitlabFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return integrationFolders.includes(top) && gitlabRoot.test(top);
}

const devRoot = /^Dev(?: \d+)?$/;

export function isDevFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return integrationFolders.includes(top) && devRoot.test(top);
}

const accountRoot = /^Accounts(?: \d+)?$/;

/** The bills Dear creates the first time Accounts is added to an empty folder, in that order. */
export const starterAccounts = ['Power', 'Water', 'Mortgage/Rent', 'Gym', 'Internet'];

/** Top-level Accounts folders, including "Accounts 2". */
export function accountRoots(folders: readonly string[]): string[] {
  return [...new Set(folders.map(folder => folder.split('/')[0]).filter(folder => accountRoot.test(folder)))].sort();
}

export function isAccountsFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return integrationFolders.includes(top) && accountRoot.test(top);
}

export type AccountFields = { name: string; provider: string; account: string; signin: string; autopay: boolean; bill: string };

export function accountFields(title: string, body: string): AccountFields {
  return {
    name: title === 'Untitled' ? '' : title,
    provider: frontField(body, 'provider') ?? '',
    account: frontField(body, 'account') ?? '',
    signin: frontField(body, 'signin') ?? '',
    autopay: /^(yes|true)$/i.test(frontField(body, 'autopay') ?? ''),
    bill: frontField(body, 'bill') ?? '',
  };
}

/** A quoted front-matter scalar. Quotes and backslashes are dropped so one pair of quotes round-trips. */
function quoteField(value: string): string {
  const clean = value.replace(/[\r\n]/g, ' ').replace(/["\\]/g, '').trim();
  return `"${clean}"`;
}

export function accountBody(fields: AccountFields, history = '', schedule?: BillSchedule): string {
  const months = history ? `\nbill_history: ${quoteField(history)}` : '';
  const due = schedule ? `\n${billScheduleLines(schedule).join('\n')}` : '';
  return `---\nprovider: ${quoteField(fields.provider)}\naccount: ${quoteField(fields.account)}\nsignin: ${quoteField(fields.signin)}\nautopay: ${fields.autopay ? 'yes' : 'no'}\nbill: ${quoteField(fields.bill)}${months}${due}\n---\n\n# ${fields.name.trim()}\n`;
}

export type BillPoint = { period: string; amount: string };
const billPoint = /^(20\d\d-(?:0[1-9]|1[0-2])):(\d{1,6}\.\d{2})$/;

export function parseBillHistory(raw: string): BillPoint[] {
  const byPeriod = new Map<string, string>();
  for (const part of raw.split(',')) {
    const match = billPoint.exec(part.trim());
    if (!match) continue;
    const amount = Number(match[2]);
    if (!Number.isFinite(amount) || amount < 0 || amount > 100000) continue;
    byPeriod.set(match[1], match[2]);
  }
  return [...byPeriod.entries()].sort(([a], [b]) => a.localeCompare(b)).map(([period, amount]) => ({ period, amount }));
}

export function formatBillHistory(points: BillPoint[]): string {
  return parseBillHistory(points.map(point => `${point.period}:${point.amount}`).join(',')).map(point => `${point.period}:${point.amount}`).join(',');
}

export function billHistoryText(body: string): string {
  return frontField(body, 'bill_history') ?? '';
}

/** The amount typed on the account. Gmail history does not replace it. */
export function enteredBill(body: string): string {
  return frontField(body, 'bill') ?? '';
}

/** The newest payment saved from Gmail: its month and amount. */
export function lastPayment(body: string): BillPoint | undefined {
  return parseBillHistory(billHistoryText(body)).at(-1);
}

const paymentMonths = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/** "2026-12" as "Dec 2026". Statements are saved by month. */
export function paymentMonth(period: string): string {
  const [year, month] = period.split('-').map(Number);
  return `${paymentMonths[month - 1] ?? ''} ${year}`.trim();
}

/** Every month from the first payment to the newest, at most `limit`; a missing month is a gap, not zero. */
export function paymentSeries(points: BillPoint[], limit = 36): Array<{ period: string; amount: number | null }> {
  if (!points.length) return [];
  const [firstYear, firstMonth] = points[0].period.split('-').map(Number);
  const [lastYear, lastMonth] = points[points.length - 1].period.split('-').map(Number);
  const span = Math.min(limit, (lastYear - firstYear) * 12 + (lastMonth - firstMonth) + 1);
  const amounts = new Map(points.map(point => [point.period, Number(point.amount)]));
  const series: Array<{ period: string; amount: number | null }> = [];
  for (let i = span - 1; i >= 0; i--) {
    const date = new Date(Date.UTC(lastYear, lastMonth - 1 - i, 1));
    const period = `${date.getUTCFullYear()}-${String(date.getUTCMonth() + 1).padStart(2, '0')}`;
    series.push({ period, amount: amounts.get(period) ?? null });
  }
  return series;
}

export function accountLast4(account: string): string {
  const digits = account.replace(/\D/g, '');
  return digits.length >= 4 ? digits.slice(-4) : '';
}

/** Twelve months ending on the newest statement. A missing month is a gap, not zero. */
export function chartValues(points: BillPoint[]): Array<number | null> {
  if (!points.length) return [];
  const latest = points[points.length - 1].period;
  const [year, month] = latest.split('-').map(Number);
  const values: Array<number | null> = [];
  for (let i = 11; i >= 0; i--) {
    const date = new Date(Date.UTC(year, month - 1 - i, 1));
    const period = `${date.getUTCFullYear()}-${String(date.getUTCMonth() + 1).padStart(2, '0')}`;
    const found = points.find(point => point.period === period);
    values.push(found ? Number(found.amount) : null);
  }
  return values;
}

/** One path per run of months. A gap starts a new path so the line does not fall to zero. */
export function sparklinePaths(values: Array<number | null>, width = 120, height = 28): string[] {
  const present = values.filter((value): value is number => value != null);
  if (!present.length) return [];
  const min = Math.min(...present);
  const max = Math.max(...present);
  const span = max - min || 1;
  const pad = 3;
  const x = (index: number) => values.length <= 1 ? width / 2 : pad + (index * (width - pad * 2)) / (values.length - 1);
  const y = (value: number) => pad + (1 - (value - min) / span) * (height - pad * 2);
  const paths: string[] = [];
  let run: string[] = [];
  const flush = () => {
    if (run.length > 1) paths.push(run.join(' '));
    else if (run.length === 1) {
      const [mx, my] = run[0].slice(1).split(',').map(Number);
      paths.push(`M${(mx - 4).toFixed(1)},${my.toFixed(1)} L${(mx + 4).toFixed(1)},${my.toFixed(1)}`);
    }
    run = [];
  };
  values.forEach((value, index) => {
    if (value == null) { flush(); return; }
    run.push(`${run.length ? 'L' : 'M'}${x(index).toFixed(1)},${y(value).toFixed(1)}`);
  });
  flush();
  return paths;
}

function withFront(body: string, key: string, value: string): string {
  const line = `${key}: ${quoteField(value)}`;
  const fence = /^---\r?\n[\s\S]*?\r?\n---/.exec(body);
  if (!fence) return `---\n${line}\n---\n\n${body}`;
  const block = fence[0];
  const inner = block.slice(block.indexOf('\n') + 1, block.lastIndexOf('\n'));
  const pattern = new RegExp(`^${key}:[ \\t]*.*$`, 'm');
  const next = pattern.test(inner) ? inner.replace(pattern, line) : `${inner}\n${line}`;
  return `---\n${next}\n---${body.slice(block.length)}`;
}

/**
 * Writes the saved months onto the note. Returns undefined when the note already has them.
 * A statement for a newer month restarts the account's due-date countdown from today, as Reset does on a chore.
 */
export function applyBillHistory(body: string, months: BillPoint[], today = todayISO()): string | undefined {
  const clean = parseBillHistory(formatBillHistory(months));
  if (!clean.length) return;
  const line = formatBillHistory(clean);
  if (billHistoryText(body) === line) return;
  const next = withFront(body, 'bill_history', line);
  const schedule = billSchedule(body);
  const before = parseBillHistory(billHistoryText(body)).at(-1)?.period ?? '';
  return schedule && billResets(schedule, before, clean[clean.length - 1].period) ? withBillSchedule(next, { ...schedule, paid: today }) : next;
}

/** File name for an account. A slash in "Mortgage/Rent" is not a folder. */
export function accountFileBase(title: string): string {
  const cleaned = title.replace(/[/\\:*?"<>|]/g, '-').replace(/^[. ]+|[. ]+$/g, '').slice(0, 60).trim();
  return cleaned || 'Untitled';
}

export function accountSignInURL(value: string): string | undefined {
  const trimmed = value.trim();
  if (!trimmed) return;
  try {
    const url = new URL(trimmed);
    if (url.protocol !== 'http:' && url.protocol !== 'https:') return;
    if (!url.host) return;
    return url.href;
  } catch {
    return;
  }
}

/** Starter bills stay in their introduced order. Later accounts follow, A to Z. */
export function compareAccounts(a: string, b: string): number {
  const order = starterAccounts.map(titleKey);
  const ia = order.indexOf(titleKey(a));
  const ib = order.indexOf(titleKey(b));
  if (ia !== -1 || ib !== -1) {
    if (ia === -1) return 1;
    if (ib === -1) return -1;
    return ia - ib;
  }
  return a.localeCompare(b);
}

/** The project folder name from a Dev note, taken from its path line when there is one. */
export function devProjectName(title: string, body: string): string {
  const quoted = body.match(/`([^`\n]+)`/);
  const raw = (quoted?.[1] ?? title).trim();
  const parts = raw.replace(/^~(?=\/)/, '').split('/').filter(Boolean);
  return parts.at(-1) || title || 'Project';
}

export type RepoStamp = {
  fullName: string;
  detail: string;
  url: string;
  name: string;
  host?: 'github' | 'gitlab';
  origin?: string;
  language?: string;
  stars?: number;
  forks?: number;
  visibility?: string;
  homepage?: string;
  namespace?: string;
  role?: string;
  issues?: number;
  mergeRequests?: number;
  pipeline?: string;
  created?: string;
};

function readRepoStamp(body: string): Omit<RepoStamp, 'detail' | 'url' | 'name'> & { detail?: string } {
  const match = body.match(/<!-- dear-repo (\{[\s\S]*?\}) -->/);
  if (!match) return { fullName: '' };
  try {
    const value = JSON.parse(match[1]) as unknown;
    if (!value || typeof value !== 'object') return { fullName: '' };
    const row = value as Record<string, unknown>;
    const host = row.host === 'gitlab' ? 'gitlab' : row.host === 'github' ? 'github' : undefined;
    return {
      fullName: typeof row.fullName === 'string' ? row.fullName : '',
      host,
      language: typeof row.language === 'string' && row.language ? row.language : undefined,
      stars: typeof row.stars === 'number' ? row.stars : undefined,
      forks: typeof row.forks === 'number' ? row.forks : undefined,
      visibility: typeof row.visibility === 'string' && row.visibility ? row.visibility : undefined,
      homepage: typeof row.homepage === 'string' ? row.homepage : undefined,
      namespace: typeof row.namespace === 'string' ? row.namespace : undefined,
      role: typeof row.role === 'string' && row.role ? row.role : undefined,
      issues: typeof row.issues === 'number' ? row.issues : undefined,
      mergeRequests: typeof row.mergeRequests === 'number' ? row.mergeRequests : undefined,
      pipeline: typeof row.pipeline === 'string' ? row.pipeline : undefined,
      created: typeof row.created === 'string' && row.created ? row.created : undefined,
    };
  } catch {
    return { fullName: '' };
  }
}

function projectLink(body: string): { origin: string; fullName: string; url: string } {
  const linked = body.match(/<(https?:\/\/[^>\s]+)>/)?.[1] || body.match(/https?:\/\/[^\s>)]+/)?.[0] || '';
  try {
    const url = new URL(linked);
    return { origin: url.origin, url: linked, fullName: url.pathname.replace(/^\/|\/$/g, '').replace(/\/-\/.*$/, '') };
  } catch {
    return { origin: '', url: linked, fullName: '' };
  }
}

/** Name, link, and description from a GitHub or GitLab note, plus the stats the Mac stamps into it. */
export function repoFromNote(title: string, body: string): RepoStamp {
  const stamp = readRepoStamp(body);
  const link = projectLink(body);
  const gitlab = stamp.host === 'gitlab' || (stamp.host !== 'github' && /gitlab/i.test(link.origin));
  const fullName = stamp.fullName.includes('/') ? stamp.fullName : link.fullName.includes('/') ? link.fullName : '';
  const name = fullName.split('/').filter(Boolean).at(-1) || title;
  const quote = body.match(/^>[ \t]+(.+)$/m)?.[1]?.trim() ?? '';
  const origin = gitlab ? (link.origin || 'https://gitlab.com') : 'https://github.com';
  return {
    fullName,
    name,
    detail: quote,
    host: gitlab ? 'gitlab' : 'github',
    origin,
    url: link.url || (fullName ? `${origin}/${fullName}` : ''),
    language: stamp.language,
    stars: stamp.stars,
    forks: stamp.forks,
    visibility: stamp.visibility,
    homepage: stamp.homepage,
    namespace: stamp.namespace,
    role: stamp.role,
    issues: stamp.issues,
    mergeRequests: stamp.mergeRequests,
    pipeline: stamp.pipeline,
    created: stamp.created,
  };
}

/** A relative link or image in a repository file, resolved against the file's folder. External URLs stay put. */
export function joinRepoPath(directory: string, destination: string): string | null {
  let raw = destination.trim();
  if (raw.startsWith('<')) {
    const end = raw.indexOf('>');
    raw = end > 1 ? raw.slice(1, end) : raw.slice(1);
  }
  const titled = raw.match(/^(\S+)\s+["'][^"']*["']\s*$/);
  if (titled) raw = titled[1];
  if (!raw || raw.startsWith('#') || /^(https?:|mailto:)/i.test(raw)) return null;
  const path = raw.split('#')[0].split('?')[0];
  const parts = path.startsWith('/') ? [] : directory.split('/').filter(Boolean);
  for (const part of path.split('/')) {
    if (!part || part === '.') continue;
    if (part === '..') {
      if (!parts.length) return null;
      parts.pop();
      continue;
    }
    parts.push(part);
  }
  return parts.join('/');
}

/** Raw file address GitHub uses for images in a rendered README. */
export function repoRawURL(fullName: string, branch: string, path: string): string {
  const [owner, repo] = fullName.split('/');
  if (!owner || !repo) return '';
  const segments = [owner, repo, branch || 'HEAD', ...path.split('/').filter(Boolean)].map(encodeURIComponent);
  return `https://raw.githubusercontent.com/${segments.join('/')}`;
}

function frontField(body: string, key: string): string | undefined {
  const block = body.match(/^---\r?\n([\s\S]*?)\r?\n---/);
  const line = block?.[1].match(new RegExp(`^${key}:[ \\t]*(.*)$`, 'm'));
  const value = line?.[1].trim().replace(/^['"]|['"]$/g, '');
  if (!value || value === '>' || value === '|') return undefined;
  return value;
}

/** Shown on a skill tile until the skill chooses one of the shared icons. */
export const defaultSkillIcon = 'file-text';

/** Top-level `icon:` in a skill's front matter, when the author set one. */
export function skillIcon(body: string): string | undefined {
  return frontField(body, 'icon');
}

/** Writes `icon:` into the skill's front matter, adding a fence when the file has none. */
export function withSkillIcon(body: string, iconID: string): string {
  const fence = /^---\r?\n[\s\S]*?\r?\n---/.exec(body);
  if (!fence) return `---\nicon: ${iconID}\n---\n\n${body}`;
  const block = fence[0];
  const inner = block.slice(block.indexOf('\n') + 1, block.lastIndexOf('\n'));
  const next = /^icon:[ \t]*.*$/m.test(inner) ? inner.replace(/^icon:[ \t]*.*$/m, `icon: ${iconID}`) : `icon: ${iconID}\n${inner}`;
  return `---\n${next}\n---${body.slice(block.length)}`;
}

/** The skill's `name` key, which is also the folder under ~/.agents/skills. */
export function skillName(body: string): string | undefined {
  return frontField(body, 'name');
}

const notesWithTasks = new WeakMap<Note, boolean>();

function hasOpenTask(note: Note): boolean {
  const cached = notesWithTasks.get(note);
  if (cached !== undefined) return cached;
  const open = /^\s*[-+*]\s+\[ \]/m.test(note.body);
  notesWithTasks.set(note, open);
  return open;
}

export function matchesNote(note: Note, filter: string, query: string): boolean {
  if (note.path.split('/').pop()?.toLowerCase() === '_folder.md') return false;
  if (isTrashed(note) !== (filter === 'trash')) return false;
  if (filter === 'pinned' && !note.pinned) return false;
  if (filter === 'tasks' && !hasOpenTask(note)) return false;
  if (filter.startsWith('folder:')) {
    const folder = filter.slice(7);
    if (note.folder !== folder && !note.folder.startsWith(`${folder}/`)) return false;
  }
  if (filter.startsWith('tag:')) {
    const tag = filter.slice(4);
    if (!note.tags.some(value => value === tag || value.startsWith(`${tag}/`))) return false;
  }
  const term = titleKey(query);
  return !term || titleKey(`${note.path}\n${note.body}`).includes(term);
}
