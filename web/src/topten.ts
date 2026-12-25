import shared from '../../shared/top10.json' with { type: 'json' };

/** Each list is a note in a Top 10 folder: a heading with the topic, then slots 1 to 10. `shared/top10.json` holds the starter topics. */
export const topTenSlots = 10;
export const topTenFolder = 'Top 10';

function loadTopics(rows: unknown): string[] {
  if (!Array.isArray(rows) || rows.length === 0) throw new Error('Top 10 topics are missing');
  return rows.map(row => {
    if (typeof row !== 'string' || !row.trim()) throw new Error('Invalid Top 10 topic');
    return row.trim();
  });
}

export const topTenTopics = loadTopics(shared.topics);

const topTenRoot = /^Top 10(?: \d+)?$/;
const prefix = /^top 10\b\s*/i;

export function topTenRoots(folders: readonly string[]): string[] {
  return [...new Set(folders.map(folder => folder.split('/')[0]).filter(folder => topTenRoot.test(folder)))].sort();
}

export function isTopTenRoot(folder: string): boolean {
  return topTenRoot.test(folder);
}

export function isTopTenFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return integrationFolders.includes(top) && topTenRoot.test(top);
}

/** The tile title: "Top 10" before the topic, unless the topic already starts with it. */
export function topTenHeading(topic: string): string {
  const clean = topic.trim();
  if (!clean) return 'Top 10';
  return prefix.test(clean) ? clean : `Top 10 ${clean}`;
}

function topicKey(topic: string): string {
  return topic.trim().replace(prefix, '').trim().toLowerCase();
}

/** Starter topics with no list yet, so adding the integration again never makes a second copy. */
export function topTenMissing(existing: readonly string[], topics: readonly string[] = topTenTopics): string[] {
  const have = new Set(existing.map(topicKey));
  return topics.filter(topic => !have.has(topicKey(topic)));
}

const frontMatter = /^---\r?\n[\s\S]*?\r?\n---(?:\r?\n|$)/;

/** Slots 1 to 10 from the note. A missing slot is empty, and the first line for a number wins. */
export function topTenEntries(body: string): string[] {
  const entries: (string | undefined)[] = Array(topTenSlots).fill(undefined);
  for (const line of body.replace(frontMatter, '').split(/\r?\n/)) {
    const match = line.match(/^\s*(\d{1,2})\.[ \t]*(.*?)\s*$/);
    if (!match) continue;
    const at = Number(match[1]) - 1;
    if (at >= 0 && at < topTenSlots && entries[at] === undefined) entries[at] = match[2];
  }
  return entries.map(entry => entry ?? '');
}

function cleanEntry(value: string): string {
  return value.replace(/[\r\n]+/g, ' ').trim();
}

export function topTenBody(topic: string, entries: readonly string[] = []): string {
  const lines = Array.from({ length: topTenSlots }, (_, at) => {
    const entry = cleanEntry(entries[at] ?? '');
    return entry ? `${at + 1}. ${entry}` : `${at + 1}.`;
  });
  return `# ${cleanEntry(topic)}\n\n${lines.join('\n')}\n`;
}

/** Sets one slot from the note as it is now, so editing two slots quickly keeps both. Front matter stays. */
export function withTopTenEntry(body: string, topic: string, slot: number, value: string): string {
  if (!Number.isInteger(slot) || slot < 0 || slot >= topTenSlots) return body;
  const entries = topTenEntries(body);
  entries[slot] = cleanEntry(value);
  return withTopTenEntries(body, topic, entries);
}

/** Writes slots 1 to 10 from the list as it is now. Front matter stays. */
export function withTopTenEntries(body: string, topic: string, entries: readonly string[]): string {
  const next = Array.from({ length: topTenSlots }, (_, at) => cleanEntry(entries[at] ?? ''));
  const head = body.match(frontMatter)?.[0] ?? '';
  const front = head && !head.endsWith('\n') ? `${head}\n` : head;
  return `${front}${front ? '\n' : ''}${topTenBody(topic, next)}`;
}

export function topTenFileBase(topic: string): string {
  const cleaned = topic.replace(/[/\\:*?"<>|]/g, '-').replace(/^[. ]+|[. ]+$/g, '').slice(0, 60).trim();
  return cleaned || 'Untitled';
}
