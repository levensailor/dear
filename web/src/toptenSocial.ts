import { appOrigin } from './origins.ts';

export type TopTenChallengeMode = 'guess_mine' | 'rank_yours' | 'group';
export type GridCell = 'exact' | 'close' | 'off';

export const topTenChallengeType = 'DearTopTenChallenge';
export const topTenResponseType = 'DearTopTenResponse';
export const topTenChallengeLifetime = 7 * 24 * 60 * 60 * 1000;
export const topTenMaxResponses = 20;
export const topTenMinItems = 3;
export const topTenMaxItems = 10;
export const topTenMaxNameLength = 40;
export const topTenMaxEntryLength = 120;

export const topTenChallengePath = '/api/topten/challenge';
export const topTenRespondPath = '/api/topten/respond';
export const topTenResultsPath = '/api/topten/results';
export const topTenOwnerPath = '/api/topten/owner';
export const topTenOwnerKeyHeader = 'X-Dear-Owner-Key';
export const topTenViewerKeyHeader = 'X-Dear-Viewer-Key';
const topTenKeyBytes = 32;

/** A random 256-bit secret as 64 lowercase hex characters. Only its hash ever leaves the device. */
export function generateTopTenOwnerKey(): string {
  const bytes = new Uint8Array(topTenKeyBytes);
  crypto.getRandomValues(bytes);
  return [...bytes].map(b => b.toString(16).padStart(2, '0')).join('');
}

/** Lowercase hex SHA-256 of the key's UTF-8 bytes, matching `key_hash` in `web/api/topten.py` and Swift. */
export async function hashTopTenKey(key: string): Promise<string> {
  const digest = await crypto.subtle.digest('SHA-256', new TextEncoder().encode(key));
  return [...new Uint8Array(digest)].map(b => b.toString(16).padStart(2, '0')).join('');
}

export function topTenChallengeURL(token: string, origin = appOrigin): string {
  return `${origin.replace(/\/$/, '')}/?topten=${encodeURIComponent(token)}`;
}

/** Normalized item text for cross-list matching: NFKC, case-folded, punctuation removed, whitespace collapsed, leading article stripped. */
export function normalizeTopTenItem(text: string): string {
  return text
    .normalize('NFKC')
    .toLowerCase()
    .replace(/[^\p{L}\p{N}\s]/gu, ' ')
    .replace(/\s+/g, ' ')
    .trim()
    .replace(/^(?:the|a|an)\s+/, '')
    .trim();
}

/** Returns the first pair of items that collide after normalization, or null when all items are distinct. */
export function detectDuplicateTopTenItems(items: readonly string[]): [string, string] | null {
  const seen = new Map<string, string>();
  for (const item of items) {
    const key = normalizeTopTenItem(item);
    if (!key) continue;
    const prev = seen.get(key);
    if (prev !== undefined) return [prev, item];
    seen.set(key, item);
  }
  return null;
}

export function parseChallengeMode(raw: unknown): TopTenChallengeMode {
  return raw === 'group' || raw === 'guess_mine' ? raw : 'rank_yours';
}

export function cleanDisplayName(raw: string): string {
  return raw.replace(/\s+/g, ' ').trim();
}

export interface RankOffRow {
  item: string;
  ownerRank: number;
  friendRank: number;
  diff: number;
  cell: GridCell;
}

export interface RankOffResult {
  score: number;
  grid: GridCell[];
  emojiGrid: string;
  rows: RankOffRow[];
}

export function computeRankOff(ownerItems: readonly string[], friendOrder: readonly string[]): RankOffResult {
  const n = ownerItems.length;
  const friendIndex = new Map<string, number>();
  friendOrder.forEach((item, idx) => {
    const key = normalizeTopTenItem(item);
    if (!friendIndex.has(key)) friendIndex.set(key, idx);
  });

  const rows: RankOffRow[] = ownerItems.map((item, ownerIdx) => {
    const fIdx = friendIndex.get(normalizeTopTenItem(item)) ?? ownerIdx;
    const diff = Math.abs(fIdx - ownerIdx);
    const cell: GridCell = diff === 0 ? 'exact' : diff <= 2 ? 'close' : 'off';
    return { item, ownerRank: ownerIdx + 1, friendRank: fIdx + 1, diff, cell };
  });

  const totalDiff = rows.reduce((sum, r) => sum + r.diff, 0);
  const maxDiff = Math.floor((n * n) / 2);
  const score = maxDiff > 0 ? Math.max(0, Math.min(100, Math.round(100 * (1 - totalDiff / maxDiff)))) : 100;
  const grid = rows.map(r => r.cell);
  const emojiGrid = grid.map(c => (c === 'exact' ? '🟩' : c === 'close' ? '🟨' : '⬜')).join('');
  return { score, grid, emojiGrid, rows };
}

/** Extrapolated Rank-Biased Overlap (Webber et al. 2010, Eq. 32) with default persistence p = 0.9. */
export function computeRBOExt(listA: readonly string[], listB: readonly string[], p = 0.9): number {
  let a = listA.map(normalizeTopTenItem).filter(Boolean);
  let b = listB.map(normalizeTopTenItem).filter(Boolean);
  if (a.length === 0 || b.length === 0) return 0;
  if (a.length < b.length) [a, b] = [b, a];

  const l = a.length;
  const s = b.length;
  const seenA = new Set<string>();
  const seenB = new Set<string>();
  let overlap = 0;
  let sum1 = 0;
  let sum2 = 0;
  let xs = 0;
  let xl = 0;

  for (let d = 1; d <= l; d++) {
    const itemA = a[d - 1];
    if (!seenA.has(itemA)) {
      seenA.add(itemA);
      if (seenB.has(itemA)) overlap++;
    }
    if (d <= s) {
      const itemB = b[d - 1];
      if (!seenB.has(itemB)) {
        seenB.add(itemB);
        if (seenA.has(itemB)) overlap++;
      }
    }
    if (d === s) xs = overlap;
    if (d === l) xl = overlap;
    const pd = Math.pow(p, d);
    sum1 += (overlap / d) * pd;
    if (d > s) {
      sum2 += ((xs * (d - s)) / (s * d)) * pd;
    }
  }

  return ((1 - p) / p) * (sum1 + sum2) + ((xl - xs) / l + xs / s) * Math.pow(p, l);
}

export interface TasteMatchGap {
  item: string;
  ownerRank: number;
  friendRank: number;
  diff: number;
}

export interface TasteMatchHotTake {
  item: string;
  friendRank: number;
  ownerRank: number | null;
}

export interface TasteMatchResult {
  percent: number;
  sharedTop3: string[];
  biggestGap: TasteMatchGap | null;
  hotTake: TasteMatchHotTake | null;
  noOverlap: boolean;
}

export function computeTasteMatch(ownerItems: readonly string[], friendItems: readonly string[], p = 0.9): TasteMatchResult {
  const percent = Math.max(0, Math.min(100, Math.round(computeRBOExt(ownerItems, friendItems, p) * 100)));

  const ownerMap = new Map<string, { item: string; rank: number }>();
  ownerItems.forEach((item, i) => {
    const key = normalizeTopTenItem(item);
    if (key && !ownerMap.has(key)) ownerMap.set(key, { item, rank: i + 1 });
  });

  const friendMap = new Map<string, { item: string; rank: number }>();
  friendItems.forEach((item, i) => {
    const key = normalizeTopTenItem(item);
    if (key && !friendMap.has(key)) friendMap.set(key, { item, rank: i + 1 });
  });

  const friendTop3Keys = new Set(friendItems.slice(0, 3).map(normalizeTopTenItem).filter(Boolean));
  const sharedTop3 = ownerItems.slice(0, 3).filter(item => friendTop3Keys.has(normalizeTopTenItem(item)));

  let overlapCount = 0;
  let biggestGap: TasteMatchGap | null = null;
  for (let i = 0; i < ownerItems.length; i++) {
    const item = ownerItems[i];
    const key = normalizeTopTenItem(item);
    const match = friendMap.get(key);
    if (!match) continue;
    overlapCount++;
    const diff = Math.abs(match.rank - (i + 1));
    if (diff > 0 && (!biggestGap || diff > biggestGap.diff)) {
      biggestGap = { item, ownerRank: i + 1, friendRank: match.rank, diff };
    }
  }

  // Hot take: first top-3 friend item missing from owner's list;
  // for identical item sets (rank_yours), first top-3 friend item the owner ranked in their bottom half.
  let hotTake: TasteMatchHotTake | null = null;
  for (let i = 0; i < Math.min(3, friendItems.length); i++) {
    const item = friendItems[i];
    const key = normalizeTopTenItem(item);
    const inOwner = ownerMap.get(key);
    if (!inOwner) {
      hotTake = { item, friendRank: i + 1, ownerRank: null };
      break;
    }
  }
  if (!hotTake && ownerItems.length >= 4) {
    const bottomHalfStart = Math.floor(ownerItems.length / 2) + 1;
    for (let i = 0; i < Math.min(3, friendItems.length); i++) {
      const item = friendItems[i];
      const key = normalizeTopTenItem(item);
      const inOwner = ownerMap.get(key);
      if (inOwner && inOwner.rank >= bottomHalfStart) {
        hotTake = { item: inOwner.item, friendRank: i + 1, ownerRank: inOwner.rank };
        break;
      }
    }
  }

  return { percent, sharedTop3, biggestGap, hotTake, noOverlap: overlapCount === 0 };
}

export interface GroupMember {
  name: string;
  items: readonly string[];
}

export interface GroupRankingEntry {
  item: string;
  key: string;
  points: number;
  count: number;
}

export interface GroupControversy {
  item: string;
  /** Population variance of the ranks given by members who included the item. */
  variance: number;
  highRank: number;
  highBy: string;
  lowRank: number;
  lowBy: string;
}

export interface GroupMemberMatch {
  name: string;
  percent: number;
}

export interface GroupConsensusResult {
  memberCount: number;
  ranking: GroupRankingEntry[];
  consensus: string[];
  matches: GroupMemberMatch[];
  controversial: GroupControversy | null;
  closest: GroupMemberMatch | null;
  outlier: GroupMemberMatch | null;
}

function compareCodePoints(a: string, b: string): number {
  const ca = Array.from(a, ch => ch.codePointAt(0) ?? 0);
  const cb = Array.from(b, ch => ch.codePointAt(0) ?? 0);
  for (let i = 0; i < Math.min(ca.length, cb.length); i++) {
    if (ca[i] !== cb[i]) return ca[i] - cb[i];
  }
  return ca.length - cb.length;
}

/** Owner first (when they ranked at least the minimum), then responses oldest first, ties by response ID. */
export function groupMembers(
  ownerName: string,
  ownerItems: readonly string[],
  responses: readonly { id: string; displayName: string; order: readonly string[]; created: number }[],
): GroupMember[] {
  const members: GroupMember[] = [];
  if (ownerItems.length >= topTenMinItems) members.push({ name: ownerName.trim() || 'Owner', items: ownerItems });
  const sorted = [...responses].sort((a, b) => (a.created - b.created) || compareCodePoints(a.id, b.id));
  for (const r of sorted) members.push({ name: r.displayName, items: r.order });
  return members;
}

/**
 * Borda count consensus: #1 earns 10 points, #2 earns 9, and so on. Items match by normalized text and show the first
 * member's original wording. Ties break by how many members included the item, then by normalized text in code point order.
 */
export function computeGroupConsensus(members: readonly GroupMember[], p = 0.9): GroupConsensusResult {
  type Tally = { item: string; key: string; points: number; ranks: { rank: number; by: string }[] };
  const tallies = new Map<string, Tally>();
  for (const member of members) {
    const seen = new Set<string>();
    let rank = 0;
    for (const raw of member.items) {
      const key = normalizeTopTenItem(raw);
      if (!key || seen.has(key)) continue;
      seen.add(key);
      rank++;
      if (rank > topTenMaxItems) break;
      let tally = tallies.get(key);
      if (!tally) {
        tally = { item: raw, key, points: 0, ranks: [] };
        tallies.set(key, tally);
      }
      tally.points += topTenMaxItems + 1 - rank;
      tally.ranks.push({ rank, by: member.name });
    }
  }

  const sorted = [...tallies.values()].sort((a, b) =>
    (b.points - a.points) || (b.ranks.length - a.ranks.length) || compareCodePoints(a.key, b.key));
  const ranking = sorted.map(t => ({ item: t.item, key: t.key, points: t.points, count: t.ranks.length }));
  const consensus = ranking.slice(0, topTenMaxItems).map(r => r.item);

  let controversial: GroupControversy | null = null;
  let bestNum = 0;
  let bestDen = 1;
  for (const t of sorted) {
    const k = t.ranks.length;
    if (k < 2) continue;
    const sum = t.ranks.reduce((s, r) => s + r.rank, 0);
    const sumSq = t.ranks.reduce((s, r) => s + r.rank * r.rank, 0);
    const num = k * sumSq - sum * sum;
    const den = k * k;
    if (num > 0 && num * bestDen > bestNum * den) {
      bestNum = num;
      bestDen = den;
      let high = t.ranks[0];
      let low = t.ranks[0];
      for (const r of t.ranks) {
        if (r.rank < high.rank) high = r;
        if (r.rank > low.rank) low = r;
      }
      controversial = { item: t.item, variance: num / den, highRank: high.rank, highBy: high.by, lowRank: low.rank, lowBy: low.by };
    }
  }

  const matches = members.map(m => ({
    name: m.name,
    percent: Math.max(0, Math.min(100, Math.round(computeRBOExt(m.items, consensus, p) * 100))),
  }));
  let closest: GroupMemberMatch | null = null;
  let outlier: GroupMemberMatch | null = null;
  if (matches.length >= 2) {
    closest = matches.reduce((best, m) => (m.percent > best.percent ? m : best));
  }
  if (matches.length >= 3) {
    const low = matches.reduce((worst, m) => (m.percent < worst.percent ? m : worst));
    if (closest && low.percent < closest.percent) outlier = low;
  }

  return { memberCount: members.length, ranking, consensus, matches, controversial, closest, outlier };
}

export function groupShareText(topic: string, memberCount: number, percent: number): string {
  const cleanTopic = topic.replace(/^top 10\b\s*/i, '').trim() || topic.trim() || 'Top 10';
  return `Dear Group Top 10 · ${cleanTopic}\n${memberCount} lists · ${percent}% in sync with the group`;
}

export function rankOffShareText(topic: string, emojiGrid: string, score: number, token: string): string {
  const cleanTopic = topic.replace(/^top 10\b\s*/i, '').trim() || topic.trim() || 'Top 10';
  return `Dear Top 10 · ${cleanTopic}\n${emojiGrid}  ${score}/100\nmy.dearnotes.app/?topten=${token}`;
}

export function tasteMatchShareText(topic: string, percent: number): string {
  const cleanTopic = topic.replace(/^top 10\b\s*/i, '').trim() || topic.trim() || 'Top 10';
  return `Dear Taste Match · ${cleanTopic}\n${percent}%`;
}

export function scoreBand(score: number, mode: TopTenChallengeMode, ownerName = 'your friend'): string {
  const owner = ownerName.trim() || 'your friend';
  if (mode === 'guess_mine') {
    if (score >= 100) return 'Mind reader.';
    if (score >= 80) return `You know ${owner} well.`;
    if (score >= 60) return 'Pretty close.';
    if (score >= 40) return 'Half right.';
    if (score >= 20) return 'Bold guesses.';
    return 'Not even close. Respect.';
  }
  if (score >= 100) return 'Same brain.';
  if (score >= 80) return 'Basically twins.';
  if (score >= 60) return 'Lots in common.';
  if (score >= 40) return 'Some common ground.';
  if (score >= 20) return 'Different tastes.';
  return 'Total opposites. Respect.';
}

export function shareInviteText(topic: string, _count?: number, mode?: TopTenChallengeMode): string {
  const cleanTopic = topic.replace(/^top 10\b\s*/i, '').trim() || topic.trim();
  if (mode === 'group') return `Let's make a group Top 10 ${cleanTopic}. Add yours and see what we all agree on.`;
  return `I made my Top 10 ${cleanTopic}. Make yours and let's see how our taste matches.`;
}

/** Deterministic-safe shuffle that never returns the original order or its exact reverse (when n >= 3). */
export function shuffleChallengeItems(items: readonly string[], rng: () => number = Math.random): string[] {
  const out = [...items];
  if (out.length < 3) return out;
  const sameAs = (a: readonly string[], b: readonly string[]) => a.every((v, i) => v === b[i]);
  const rev = [...items].reverse();
  for (let attempt = 0; attempt < 12; attempt++) {
    for (let i = out.length - 1; i > 0; i--) {
      const j = Math.floor(rng() * (i + 1));
      [out[i], out[j]] = [out[j], out[i]];
    }
    if (!sameAs(out, items) && !sameAs(out, rev)) return out;
  }
  // Guaranteed non-original, non-reverse rotation for n >= 3
  return [items[1], items[0], ...items.slice(2)];
}

export interface ChallengeSummary {
  token: string;
  listID: string;
  title: string;
  items: string[];
  mode: TopTenChallengeMode;
  ownerName: string;
  created?: number;
  expires: number;
  revoked: boolean;
  /** Absent on Rank-Offs created before owner keys; their responses can no longer be read. */
  ownerKey?: string;
}

export interface ChallengeResponseRecord {
  id: string;
  challenge: string;
  displayName: string;
  order: string[];
  score: number;
  created: number;
}

type CKField = { value: string | number | string[]; type?: 'STRING' | 'STRING_LIST' | 'INT64' | 'TIMESTAMP' };
type CKSaveResult = { records?: { recordName: string; recordChangeTag?: string; serverErrorCode?: string }[]; errors?: unknown[]; hasErrors?: boolean };
export type PublicCKDB = {
  saveRecords(record: { recordType: string; recordName: string; recordChangeTag?: string; fields: Record<string, CKField> }): Promise<CKSaveResult>;
  fetchRecords?(recordName: string): Promise<{ records?: { recordName: string; recordChangeTag?: string; fields?: Record<string, { value?: unknown }> }[] }>;
};

/** CloudKit JS resolves `saveRecords` even when the record was refused, reporting the failure in `errors`/`hasErrors`. */
function requireSaved(result: CKSaveResult | undefined, recordName: string): void {
  const failure = result?.errors?.[0];
  if (failure) throw failure instanceof Error ? failure : new Error(`CloudKit refused ${recordName}`);
  const saved = result?.records?.find(record => record.recordName === recordName);
  if (result?.hasErrors || !saved || saved.serverErrorCode) throw new Error(`CloudKit did not save ${recordName}`);
}

export async function publishTopTenChallenge(
  database: PublicCKDB,
  input: { listID: string; title: string; items: string[]; mode?: TopTenChallengeMode; ownerName?: string },
  origin?: string,
): Promise<{ token: string; url: string; expires: number; ownerKey: string }> {
  const token = crypto.randomUUID();
  const ownerKey = generateTopTenOwnerKey();
  const expires = Date.now() + topTenChallengeLifetime;
  const cleanTitle = input.title.replace(/^top 10\b\s*/i, '').trim() || input.title.trim();
  const fields: Record<string, CKField> = {
    title: { value: cleanTitle, type: 'STRING' },
    mode: { value: input.mode ?? 'rank_yours', type: 'STRING' },
    expires: { value: expires, type: 'TIMESTAMP' },
    maxResponses: { value: topTenMaxResponses, type: 'INT64' },
    revoked: { value: 0, type: 'INT64' },
    listID: { value: input.listID, type: 'STRING' },
    ownerKeyHash: { value: await hashTopTenKey(ownerKey), type: 'STRING' },
  };
  if (input.items.length > 0) fields.items = { value: input.items, type: 'STRING_LIST' };
  const owner = cleanDisplayName(input.ownerName ?? '').slice(0, topTenMaxNameLength);
  if (owner) fields.ownerName = { value: owner, type: 'STRING' };
  requireSaved(await database.saveRecords({ recordType: topTenChallengeType, recordName: token, fields }), token);
  return { token, url: topTenChallengeURL(token, origin), expires, ownerKey };
}

export async function revokeTopTenChallenge(database: PublicCKDB, token: string): Promise<void> {
  let changeTag: string | undefined;
  if (database.fetchRecords) {
    const res = await database.fetchRecords(token);
    changeTag = res.records?.[0]?.recordChangeTag;
  }
  requireSaved(await database.saveRecords({
    recordType: topTenChallengeType,
    recordName: token,
    ...(changeTag ? { recordChangeTag: changeTag } : {}),
    fields: { revoked: { value: 1, type: 'INT64' } },
  }), token);
}

export type FetchOwnerResponsesResult =
  | { state: 'ready'; responses: ChallengeResponseRecord[] }
  | { state: 'missing' | 'unauthorized' | 'rate_limited' | 'unavailable' };

/** The owner's responses for one Rank-Off, read through the server with the owner key (never straight from CloudKit). */
export async function fetchTopTenOwnerResponses(
  token: string,
  ownerKey: string,
  fetcher: typeof fetch = fetch,
): Promise<FetchOwnerResponsesResult> {
  let response: Response;
  try {
    response = await fetcher(`${topTenOwnerPath}?t=${encodeURIComponent(token)}`, {
      headers: { [topTenOwnerKeyHeader]: ownerKey },
      cache: 'no-store',
    });
  } catch {
    return { state: 'unavailable' };
  }
  const data = await response.json().catch(() => ({})) as Record<string, unknown>;
  if (response.ok && data.state === 'ready') {
    return { state: 'ready', responses: parseResponsesList(data.responses, token).sort((a, b) => b.created - a.created) };
  }
  const state = data.state;
  if (state === 'missing' || state === 'unauthorized' || state === 'rate_limited') return { state };
  return { state: 'unavailable' };
}

export type FetchChallengeResult =
  | { state: 'ready'; title: string; ownerName: string; mode: TopTenChallengeMode; itemCount: number; minItems: number; maxItems: number }
  | { state: 'missing' | 'expired' | 'revoked' | 'full' | 'unavailable' };

export async function fetchTopTenChallenge(token: string, fetcher: typeof fetch = fetch): Promise<FetchChallengeResult> {
  let response: Response;
  try {
    response = await fetcher(`${topTenChallengePath}?t=${encodeURIComponent(token)}`, { cache: 'no-store' });
  } catch {
    return { state: 'unavailable' };
  }
  const data = await response.json().catch(() => ({})) as Record<string, unknown>;
  if (response.ok && data.state === 'ready' && typeof data.title === 'string') {
    return {
      state: 'ready',
      title: String(data.title || 'Top 10'),
      ownerName: String(data.ownerName ?? ''),
      mode: parseChallengeMode(data.mode),
      itemCount: Number(data.itemCount ?? topTenMaxItems),
      minItems: Number(data.minItems ?? topTenMinItems),
      maxItems: Number(data.maxItems ?? topTenMaxItems),
    };
  }
  const state = data.state;
  if (state === 'missing' || state === 'expired' || state === 'revoked' || state === 'full') return { state };
  return { state: 'unavailable' };
}

function parseResponsesList(raw: unknown, token: string): ChallengeResponseRecord[] {
  if (!Array.isArray(raw)) return [];
  return raw
    .filter((r): r is Record<string, unknown> => !!r && typeof r === 'object')
    .map(r => ({
      id: String(r.id ?? ''),
      challenge: token,
      displayName: String(r.displayName ?? 'Friend'),
      order: Array.isArray(r.order) ? r.order.map(String) : [],
      score: Number(r.score ?? 0),
      created: Number(r.created ?? 0),
    }))
    .filter(r => r.id && r.order.length > 0);
}

export type SubmitResponseResult =
  | {
      state: 'ready';
      responseId: string;
      viewerKey: string;
      score: number;
      ownerItems: string[];
      order: string[];
      title: string;
      ownerName: string;
      mode: TopTenChallengeMode;
      responses: ChallengeResponseRecord[];
    }
  | { state: 'expired' | 'revoked' | 'full' | 'missing' | 'invalid' | 'rate_limited' | 'unavailable' };

export async function submitTopTenResponse(
  token: string,
  displayName: string,
  order: readonly string[],
  fetcher: typeof fetch = fetch,
): Promise<SubmitResponseResult> {
  let response: Response;
  try {
    response = await fetcher(topTenRespondPath, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ token, displayName, order }),
      cache: 'no-store',
    });
  } catch {
    return { state: 'unavailable' };
  }
  const data = await response.json().catch(() => ({})) as Record<string, unknown>;
  if (response.ok && data.state === 'ready' && Array.isArray(data.ownerItems)) {
    return {
      state: 'ready',
      responseId: String(data.responseId ?? ''),
      viewerKey: String(data.viewerKey ?? ''),
      score: Number(data.score ?? 0),
      ownerItems: data.ownerItems.map(String),
      order: Array.isArray(data.order) ? data.order.map(String) : [...order],
      title: String(data.title ?? 'Top 10'),
      ownerName: String(data.ownerName ?? ''),
      mode: parseChallengeMode(data.mode),
      responses: parseResponsesList(data.responses, token),
    };
  }
  const state = data.state;
  if (state === 'expired' || state === 'revoked' || state === 'full' || state === 'missing' || state === 'invalid' || state === 'rate_limited') {
    return { state };
  }
  return { state: 'unavailable' };
}

export type FetchResultsResult =
  | {
      state: 'ready';
      responseId: string;
      title: string;
      ownerName: string;
      mode: TopTenChallengeMode;
      ownerItems: string[];
      responses: ChallengeResponseRecord[];
    }
  | { state: 'missing' | 'revoked' | 'expired' | 'unauthorized' | 'unavailable' };

export async function fetchTopTenResults(
  token: string,
  responseId: string,
  viewerKey: string,
  fetcher: typeof fetch = fetch,
): Promise<FetchResultsResult> {
  let response: Response;
  try {
    response = await fetcher(
      `${topTenResultsPath}?t=${encodeURIComponent(token)}&r=${encodeURIComponent(responseId)}`,
      { headers: { [topTenViewerKeyHeader]: viewerKey }, cache: 'no-store' },
    );
  } catch {
    return { state: 'unavailable' };
  }
  const data = await response.json().catch(() => ({})) as Record<string, unknown>;
  if (response.ok && data.state === 'ready' && Array.isArray(data.ownerItems)) {
    return {
      state: 'ready',
      responseId: String(data.responseId ?? responseId),
      title: String(data.title ?? 'Top 10'),
      ownerName: String(data.ownerName ?? ''),
      mode: parseChallengeMode(data.mode),
      ownerItems: data.ownerItems.map(String),
      responses: parseResponsesList(data.responses, token),
    };
  }
  const state = data.state;
  if (state === 'missing' || state === 'revoked' || state === 'expired' || state === 'unauthorized') return { state };
  return { state: 'unavailable' };
}
