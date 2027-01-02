/** Bank linking through the bill bridge. The Plaid secret and access tokens stay on the service. */

import { ticketRecord, type TicketDB } from './describe.ts';
import { accountLast4, applyBillHistory, billHistoryText, parseBillHistory, type BillPoint, type Note } from './library.ts';
import { bridgeSettings, normalizeBridge, type BridgeSettings } from './statements.ts';

export const ticketNote = 'plaid-bank';
export const oauthPath = '/plaid/oauth';
export const donePath = '/plaid/done';
const linkKey = 'dear.plaid-link';

export type PlaidItem = { item_id: string; institution: string; status: string };
export type PlaidAccount = { item_id: string; account_id: string; name: string; mask: string; type: string; subtype: string; current: string; available: string; limit: string; currency: string };
export type AccountStatistic = { provider: string; name: string; mask: string; title: string; value: string; limit: string; ratio: number | null; credit: boolean };
export type PlaidStream = { stream_id: string; merchant: string; amount: string; frequency: string; last_date: string; predicted_next_date: string; category: string };
export type PlaidSpend = { category: string; amount: string };
export type PlaidMonthRow = { note_id: string; months: BillPoint[] };
export type PlaidSnapshot = {
  items: PlaidItem[];
  accounts: PlaidAccount[];
  upcoming: PlaidStream[];
  subscriptions: PlaidStream[];
  spending: PlaidSpend[];
  months: PlaidMonthRow[];
  reconnect: boolean;
};

const emptySnapshot = (): PlaidSnapshot => ({
  items: [], accounts: [], upcoming: [], subscriptions: [], spending: [], months: [], reconnect: false,
});

function text(value: unknown): string {
  return typeof value === 'string' ? value : '';
}

function money(value: unknown): string {
  const raw = text(value);
  return /^\d{1,6}\.\d{2}$/.test(raw) ? raw : '';
}

function stream(value: unknown): PlaidStream | undefined {
  if (!value || typeof value !== 'object') return;
  const row = value as Record<string, unknown>;
  const merchant = text(row.merchant);
  const amount = money(row.amount);
  if (!merchant || !amount) return;
  return {
    stream_id: text(row.stream_id), merchant, amount, frequency: text(row.frequency),
    last_date: text(row.last_date), predicted_next_date: text(row.predicted_next_date), category: text(row.category),
  };
}

export function parseSnapshot(raw: unknown): PlaidSnapshot {
  if (!raw || typeof raw !== 'object') return emptySnapshot();
  const row = raw as Record<string, unknown>;
  const items = Array.isArray(row.items) ? row.items.flatMap(item => {
    if (!item || typeof item !== 'object') return [];
    const entry = item as Record<string, unknown>;
    const item_id = text(entry.item_id);
    if (!item_id) return [];
    return [{ item_id, institution: text(entry.institution) || 'Bank', status: text(entry.status) || 'ok' }];
  }) : [];
  const accounts = Array.isArray(row.accounts) ? row.accounts.flatMap(item => {
    if (!item || typeof item !== 'object') return [];
    const entry = item as Record<string, unknown>;
    const account_id = text(entry.account_id);
    if (!account_id) return [];
    return [{
      item_id: text(entry.item_id), account_id, name: text(entry.name), mask: text(entry.mask),
      type: text(entry.type), subtype: text(entry.subtype), current: money(entry.current),
      available: money(entry.available), limit: money(entry.limit), currency: text(entry.currency) || 'USD',
    }];
  }) : [];
  const upcoming = Array.isArray(row.upcoming) ? row.upcoming.flatMap(item => stream(item) ?? []) : [];
  const subscriptions = Array.isArray(row.subscriptions) ? row.subscriptions.flatMap(item => stream(item) ?? []) : [];
  const spending = Array.isArray(row.spending) ? row.spending.flatMap(item => {
    if (!item || typeof item !== 'object') return [];
    const entry = item as Record<string, unknown>;
    const amount = money(entry.amount);
    if (!amount) return [];
    return [{ category: text(entry.category) || 'OTHER', amount }];
  }) : [];
  const months = Array.isArray(row.months) ? row.months.flatMap(item => {
    if (!item || typeof item !== 'object') return [];
    const entry = item as Record<string, unknown>;
    const note_id = text(entry.note_id);
    if (!note_id || !Array.isArray(entry.months)) return [];
    const points = parseBillHistory(entry.months.map(point => {
      if (!point || typeof point !== 'object') return '';
      const month = point as Record<string, unknown>;
      return `${text(month.period)}:${money(month.amount)}`;
    }).join(','));
    return [{ note_id, months: points }];
  }) : [];
  return { items, accounts, upcoming, subscriptions, spending, months, reconnect: row.reconnect === true };
}

function cents(value: string): number | null {
  if (!/^\d{1,6}\.\d{2}$/.test(value)) return null;
  return Math.round(Number(value) * 100);
}

function moneyFromCents(value: number): string {
  return (value / 100).toFixed(2);
}

/** Checking shows the statement balance. Credit shows balance against the limit. */
export function accountStatistic(account: PlaidAccount, provider: string): AccountStatistic {
  const credit = account.type === 'credit' || /credit/i.test(account.subtype);
  const current = cents(account.current);
  const available = cents(account.available);
  const stored = cents(account.limit);
  const limitCents = stored ?? (credit && current != null && available != null ? current + available : null);
  const limit = limitCents == null ? '' : moneyFromCents(limitCents);
  const ratio = credit && current != null && limitCents ? Math.min(1, Math.max(0, current / limitCents)) : null;
  return {
    provider: provider || 'Bank',
    name: account.name || 'Account',
    mask: account.mask,
    title: credit ? 'Balance' : 'Statement balance',
    value: account.current,
    limit,
    ratio: ratio == null ? null : Math.round(ratio * 10000) / 10000,
    credit,
  };
}

export function foldName(value: string): string {
  return value.toLowerCase().replace(/[^a-z0-9]/g, '');
}

/** A Gmail tile matches a bank merchant when the title or provider is the same name. */
export function tileMatchesMerchant(title: string, provider: string, merchant: string): boolean {
  const needle = foldName(merchant);
  if (!needle) return false;
  return [title, provider].some(name => {
    const hay = foldName(name);
    return hay.length > 0 && (hay.includes(needle) || needle.includes(hay));
  });
}

function noteProvider(body: string): string {
  return (body.match(/^provider:[ \t]*"?(.*?)"?$/m)?.[1] ?? '').trim();
}

/** Recurring merchants that do not already have an Accounts tile. */
export function missingStreams(notes: { title: string; body: string }[], streams: PlaidStream[]): PlaidStream[] {
  const seen = new Set<string>();
  const missing: PlaidStream[] = [];
  for (const stream of streams) {
    const key = foldName(stream.merchant);
    if (!key || seen.has(key)) continue;
    seen.add(key);
    if (notes.some(note => tileMatchesMerchant(note.title, noteProvider(note.body), stream.merchant))) continue;
    missing.push(stream);
  }
  return missing;
}

/** Plaid months replace a Gmail month for the same period. The typed bill stays as it is. */
export function overlayPlaidHistory(body: string, months: BillPoint[], today?: string): string | undefined {
  if (!months.length) return;
  const current = parseBillHistory(billHistoryText(body));
  const byPeriod = new Map(current.map(point => [point.period, point.amount]));
  for (const point of months) byPeriod.set(point.period, point.amount);
  const merged = [...byPeriod.entries()].sort(([a], [b]) => a.localeCompare(b)).map(([period, amount]) => ({ period, amount }));
  return applyBillHistory(body, merged, today);
}

export function plaidMonthsOn(body: string): Set<string> {
  return new Set((body.match(/^plaid_months:[ \t]*"?([0-9,-]*)"?/m)?.[1] ?? '').split(',').filter(Boolean));
}

export function withPlaidMonths(body: string, periods: string[]): string {
  const known = plaidMonthsOn(body);
  for (const period of periods) if (/^20\d\d-(0[1-9]|1[0-2])$/.test(period)) known.add(period);
  const line = [...known].sort().join(',');
  if (!line) return body;
  if (/^plaid_months:/m.test(body)) return body.replace(/^plaid_months:[ \t]*.*$/m, `plaid_months: "${line}"`);
  return body.replace(/^---\r?\n/, `---\nplaid_months: "${line}"\n`);
}

async function ticket(database: TicketDB): Promise<string> {
  const name = crypto.randomUUID();
  const saved = await database.saveRecords(ticketRecord(name, Date.now(), ticketNote));
  if (saved.hasErrors || saved.records?.[0]?.recordName !== name) return '';
  return name;
}

async function post(path: string, body: Record<string, unknown>, settings: BridgeSettings = bridgeSettings()): Promise<Response | undefined> {
  const base = normalizeBridge(settings.url);
  if (!base || settings.token.length < 32) return;
  return fetch(new URL(path, base.endsWith('/') ? base : `${base}/`), {
    method: 'POST',
    headers: { Authorization: `Bearer ${settings.token}`, Accept: 'application/json', 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  });
}

function tiles(notes: Note[]) {
  return notes.filter(note => !note.partial).map(note => ({
    id: note.id.toUpperCase(),
    title: note.title,
    provider: (note.body.match(/^provider:[ \t]*"?(.*?)"?$/m)?.[1] ?? '').trim(),
    account_last4: accountLast4((note.body.match(/^account:[ \t]*"?(.*?)"?$/m)?.[1] ?? '').trim()),
  }));
}

export async function pullSnapshot(database: TicketDB, notes: Note[], sync = false, settings: BridgeSettings = bridgeSettings()): Promise<PlaidSnapshot | undefined> {
  const name = await ticket(database);
  if (!name) return;
  const response = await post('/v1/plaid/snapshot', { ticket: name, accounts: tiles(notes), sync }, settings);
  if (!response?.ok) return;
  return parseSnapshot(await response.json());
}

export async function createLinkToken(database: TicketDB, platform: 'web' | 'native', itemId = '', settings: BridgeSettings = bridgeSettings()): Promise<{ link_token: string; hosted_link_url: string } | undefined> {
  const name = await ticket(database);
  if (!name) return;
  const response = await post('/v1/plaid/link-token', { ticket: name, platform, item_id: itemId }, settings);
  if (!response?.ok) return;
  const payload = await response.json() as { link_token?: unknown; hosted_link_url?: unknown };
  const link_token = text(payload.link_token);
  if (!link_token) return;
  try { sessionStorage.setItem(linkKey, link_token); } catch { /* private mode */ }
  return { link_token, hosted_link_url: text(payload.hosted_link_url) };
}

export function savedLinkToken(): string {
  try { return sessionStorage.getItem(linkKey) ?? ''; } catch { return ''; }
}

export async function exchangePublicToken(database: TicketDB, publicToken: string, institutionId = '', institutionName = '', settings: BridgeSettings = bridgeSettings()): Promise<boolean> {
  const name = await ticket(database);
  if (!name) return false;
  const response = await post('/v1/plaid/exchange', {
    ticket: name, public_token: publicToken, institution_id: institutionId, institution_name: institutionName,
  }, settings);
  return Boolean(response?.ok);
}

export async function completeHostedLink(database: TicketDB, linkToken: string, settings: BridgeSettings = bridgeSettings()): Promise<boolean> {
  const name = await ticket(database);
  if (!name) return false;
  const response = await post('/v1/plaid/complete', { ticket: name, link_token: linkToken }, settings);
  return Boolean(response?.ok);
}

export async function unlinkBank(database: TicketDB, itemId: string, settings: BridgeSettings = bridgeSettings()): Promise<boolean> {
  const name = await ticket(database);
  if (!name) return false;
  const response = await post('/v1/plaid/unlink', { ticket: name, item_id: itemId }, settings);
  return Boolean(response?.ok);
}

export async function hideBankAccount(database: TicketDB, accountId: string, settings: BridgeSettings = bridgeSettings()): Promise<boolean> {
  const name = await ticket(database);
  if (!name) return false;
  const response = await post('/v1/plaid/hide-account', { ticket: name, account_id: accountId }, settings);
  return Boolean(response?.ok);
}

type PlaidLink = {
  create(config: {
    token: string;
    receivedRedirectUri?: string;
    onSuccess: (publicToken: string, metadata: { institution?: { institution_id?: string; name?: string } }) => void;
    onExit: () => void;
  }): { open(): void };
};

declare global {
  interface Window { Plaid?: PlaidLink }
}

export function loadPlaid(): Promise<PlaidLink> {
  if (window.Plaid) return Promise.resolve(window.Plaid);
  return new Promise((resolve, reject) => {
    const script = document.createElement('script');
    script.src = 'https://cdn.plaid.com/link/v2/stable/link-initialize.js';
    script.onload = () => window.Plaid ? resolve(window.Plaid) : reject(new Error('Plaid Link unavailable'));
    script.onerror = () => reject(new Error('Plaid Link unavailable'));
    document.head.append(script);
  });
}
