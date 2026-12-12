// The bill bridge URL and read token stay in this browser. They are not written into a note.

import { accountBody, accountFileBase, applyMonthlyBill, billPeriodOf, billTileTitles, keepBill, uniquePath, type MonthlyBill, type Note } from './library.ts';

const storageKey = 'dear.bill-bridge';
const day = 24 * 60 * 60 * 1000;

export type BillBridgeSettings = { url: string; token: string; syncedAt: number };

type Jar = Pick<Storage, 'getItem' | 'setItem'>;

function browserJar(): Jar | null {
  try { return globalThis.localStorage ?? null; }
  catch { return null; }
}

export function readBillBridge(jar: Jar | null = browserJar()): BillBridgeSettings {
  const empty = { url: '', token: '', syncedAt: 0 };
  if (!jar) return empty;
  try {
    const parsed = JSON.parse(jar.getItem(storageKey) ?? '') as { url?: unknown; token?: unknown; syncedAt?: unknown };
    return {
      url: typeof parsed.url === 'string' ? parsed.url.trim() : '',
      token: typeof parsed.token === 'string' ? parsed.token.trim() : '',
      syncedAt: typeof parsed.syncedAt === 'number' ? parsed.syncedAt : 0,
    };
  } catch {
    return empty;
  }
}

export function saveBillBridge(settings: BillBridgeSettings, jar: Jar | null = browserJar()) {
  jar?.setItem(storageKey, JSON.stringify({
    url: settings.url.trim(),
    token: settings.token.trim(),
    syncedAt: settings.syncedAt,
  }));
}

/** HTTPS bridge root with no userinfo. Returns the origin plus any path, without a trailing slash. */
export function bridgeRoot(value: string): string | undefined {
  const trimmed = value.trim();
  if (!trimmed) return;
  try {
    const url = new URL(trimmed);
    if (url.protocol !== 'https:' || !url.hostname || url.username || url.password) return;
    return `${url.origin}${url.pathname.replace(/\/+$/, '')}`;
  } catch {
    return;
  }
}

export function billDue(now = Date.now(), syncedAt = readBillBridge().syncedAt): boolean {
  return now - syncedAt >= day;
}

export type BillChange = { id?: string; path: string; body: string };

/** Notes to write so each category's latest amount lands on its tile. Provider already on a tile is left as typed. */
export function planBillUpdates(notes: Note[], folder: string, bills: MonthlyBill[]): BillChange[] {
  const live = notes.filter(note => !note.path.startsWith('_Trash/'));
  const changes: BillChange[] = [];
  const taken = [...live];
  for (const bill of bills) {
    const titles = billTileTitles[bill.category];
    if (!titles || !['observed', 'estimate'].includes(bill.quality)) continue;
    if (!/^\d+(\.\d{1,2})?$/.test(bill.amount)) continue;
    const amount = Number(bill.amount);
    if (!Number.isFinite(amount) || amount < 0 || amount > 100000) continue;
    const match = live.find(note => note.folder === folder && titles.some(title => title.toLowerCase() === note.title.toLowerCase()));
    if (match) {
      if (!keepBill(billPeriodOf(match.body), bill.period)) continue;
      const body = applyMonthlyBill(match.body, bill);
      if (body !== match.body) changes.push({ id: match.id, path: match.path, body });
      continue;
    }
    const title = titles[0];
    let body = accountBody({ name: title, provider: bill.provider, account: '', signin: '', autopay: false, bill: '' });
    body = applyMonthlyBill(body, bill);
    const path = uniquePath(taken, folder, accountFileBase(title));
    const created = { path, body, id: undefined as string | undefined };
    changes.push(created);
    taken.push({ id: '', path, body, modified: 0, pinned: false, title, folder, tags: [], links: [] });
  }
  return changes;
}
