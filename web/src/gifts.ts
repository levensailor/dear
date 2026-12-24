// Gifts: one note per item in a Gifts folder, plus `_gifts.md` holding the lists, their people, budgets, tax, and currency.
// Mirrors Dear/Integrations/GiftsModel.swift; both check shared/gifts-fixtures.json.

import { frontMatterProperties, frontMatterText, splitFrontMatter, yamlString } from './frontMatter.ts';
import { namedNoteID } from './kanban/model.ts';
import type { Note } from './library.ts';

/** What the `status` key stores. Older clients show all six, so an item keeps its stored value while its state is unchanged. */
export type GiftStatus = 'idea' | 'to_buy' | 'ordered' | 'to_wrap' | 'wrapped' | 'given';

export const giftStatuses: { status: GiftStatus; label: string }[] = [
  { status: 'idea', label: 'Idea' },
  { status: 'to_buy', label: 'To buy' },
  { status: 'ordered', label: 'Ordered' },
  { status: 'to_wrap', label: 'To wrap' },
  { status: 'wrapped', label: 'Wrapped' },
  { status: 'given', label: 'Given' },
];

/** The three states a person sees. */
export type GiftState = 'wanted' | 'purchased' | 'received';

export const giftStates: { state: GiftState; label: string }[] = [
  { state: 'wanted', label: 'Wanted' },
  { state: 'purchased', label: 'Purchased' },
  { state: 'received', label: 'Received / Given' },
];

export function stateOf(status: GiftStatus): GiftState {
  if (status === 'given') return 'received';
  return status === 'idea' || status === 'to_buy' ? 'wanted' : 'purchased';
}

/** The stored status for a state. A status already in that state is kept, so an older client still sees To wrap or Wrapped. */
export function statusFor(state: GiftState, current: GiftStatus): GiftStatus {
  if (stateOf(current) === state) return current;
  return state === 'wanted' ? 'idea' : state === 'purchased' ? 'ordered' : 'given';
}

export function isWrapped(status: GiftStatus): boolean {
  return status === 'wrapped';
}

/** Wrapping only applies to something purchased and not yet given. */
export function withWrapped(status: GiftStatus, wrapped: boolean): GiftStatus {
  if (stateOf(status) !== 'purchased') return status;
  if (wrapped) return 'wrapped';
  return status === 'wrapped' ? 'ordered' : status;
}

export function stateLabel(state: GiftState): string {
  return giftStates.find(item => item.state === state)?.label ?? 'Wanted';
}

export type GiftPriority = 'must' | 'nice';
export const giftPriorities: { priority: GiftPriority; label: string }[] = [
  { priority: 'must', label: 'Must have' },
  { priority: 'nice', label: 'Nice to have' },
];

export function priorityLabel(priority: GiftPriority | undefined): string {
  return priority === 'must' ? 'Must have' : 'Nice to have';
}

export const giftCurrencies = ['USD', 'EUR', 'GBP', 'CAD', 'AUD', 'NZD', 'JPY', 'CHF', 'CNY', 'HKD', 'SGD', 'INR', 'KRW', 'MXN', 'BRL', 'ZAR', 'SEK', 'NOK', 'DKK', 'PLN'];
export const defaultCurrency = 'USD';
export const defaultListName = 'My wish list';
export const maxQuantity = 99;

/** Longest value kept for each field, in characters. A 40 KB JPEG is about 54,700 characters of data URL. */
export const giftLimits = { title: 200, name: 60, store: 100, url: 2000, hiddenWhere: 120, notes: 2000, image: 56_000 };

export type GiftAvailability = '' | 'in_stock' | 'out_of_stock' | 'preorder';
export const giftAvailabilities: { availability: GiftAvailability; label: string }[] = [
  { availability: '', label: 'Unknown' },
  { availability: 'in_stock', label: 'In stock' },
  { availability: 'out_of_stock', label: 'Out of stock' },
  { availability: 'preorder', label: 'Pre-order' },
];

export type GiftFields = {
  title: string;
  recipient: string;
  /** The list the item is on. The key stays `occasion` so older clients keep reading it. */
  occasion: string;
  status: GiftStatus;
  store: string;
  url: string;
  /** Two decimals, or '' when not set. */
  price: string;
  currency: string;
  hiddenWhere: string;
  notes: string;
  /** Filled in from the product page. */
  availability?: GiftAvailability;
  /** When the product page was last read, `YYYY-MM-DDTHH:MM:SSZ`. */
  checkedAt?: string;
  /** A stored JPEG thumbnail as a data URL, never a retailer's address. */
  image?: string;
  priority?: GiftPriority;
  /** 1 to 99. */
  quantity?: number;
  /** When the item was added, `YYYY-MM-DDTHH:MM:SSZ`. Items from before this key sort by when the note last changed. */
  added?: string;
};

export type GiftRecipient = { name: string; budget: string };
/** A list. `date` is `YYYY-MM-DD` or ''; `budget` is two decimals or ''. */
export type GiftList = { name: string; date: string; budget: string; recipients: GiftRecipient[] };
export type GiftsConfig = { currency: string; tax: string; lists: GiftList[] };

export const configFileBase = '_gifts';
export const giftsMarker = 'config';

const giftsRoot = /^Gifts(?: \d+)?$/;

export function giftsRoots(folders: readonly string[]): string[] {
  return [...new Set(folders.map(folder => folder.split('/')[0]).filter(folder => giftsRoot.test(folder)))].sort();
}

export function isGiftsRoot(folder: string): boolean {
  return giftsRoot.test(folder);
}

/** The same CloudKit note id for one folder's `_gifts.md` on every client, matching `Gifts.configID(folder:)` natively. */
export function giftsConfigID(folder: string): Promise<string> {
  return namedNoteID('gifts', folder.split('/')[0] ?? folder);
}

export function isGiftsFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return integrationFolders.includes(top) && giftsRoot.test(top);
}

const controls = /[\u0000-\u001f\u007f\u2028\u2029]/g;

function cap(text: string, max: number): string {
  const chars = [...text];
  return chars.length > max ? chars.slice(0, max).join('').trim() : text;
}

/** One line: control characters and line breaks become spaces, runs of spaces become one, and the length is capped. */
export function cleanLine(text: string, max: number): string {
  return cap(text.replace(controls, ' ').replace(/\s+/g, ' ').trim(), max);
}

/** A person or list name. A colon would read as a budget in `_gifts.md`, and a leading # as a heading. */
export function cleanName(text: string): string {
  return cleanLine(text.replace(/:/g, ' ').replace(/^[\s#*-]+/, ''), giftLimits.name);
}

/** Notes keep their line breaks; every other control character goes. */
export function cleanNotes(text: string): string {
  const kept = text.replace(/\r\n?/g, '\n').replace(/[\u0000-\u0009\u000b-\u001f\u007f\u2028\u2029]/g, ' ');
  return cap(kept.split('\n').map(line => line.replace(/[ \t]+$/, '')).join('\n').replace(/\n{3,}/g, '\n\n').trim(), giftLimits.notes);
}

/** An http or https address, or ''. */
export function cleanURL(text: string): string {
  const url = cleanLine(text, giftLimits.url).replace(/\s/g, '');
  return /^https?:\/\/[^\s/?#]+/i.test(url) ? url : '';
}

/** "$1,234.5" becomes "1234.50". Anything that is not an amount becomes ''. */
export function cleanMoney(text: string): string {
  const match = /^(\d{1,7})(?:\.(\d{1,2}))?$/.exec(text.replace(/[\s,$€£¥]/g, ''));
  if (!match) return '';
  return `${match[1].replace(/^0+(?=\d)/, '')}.${(match[2] ?? '').padEnd(2, '0')}`;
}

/** A tax rate in percent, up to 99.999. "07.250" becomes "7.25". */
export function cleanTax(text: string): string {
  const match = /^(\d{1,2})(?:\.(\d{1,3}))?$/.exec(text.replace(/[\s%]/g, ''));
  if (!match) return '';
  const whole = match[1].replace(/^0+(?=\d)/, '');
  const fraction = (match[2] ?? '').replace(/0+$/, '');
  const rate = fraction ? `${whole}.${fraction}` : whole;
  return rate === '0' ? '' : rate;
}

export function cleanCurrency(text: string): string {
  const code = text.trim().toUpperCase();
  return giftCurrencies.includes(code) ? code : defaultCurrency;
}

export function cleanStatus(text: string): GiftStatus {
  const value = text.trim().toLowerCase().replace(/[\s-]+/g, '_');
  return giftStatuses.find(item => item.status === value)?.status ?? 'idea';
}

export function cleanPriority(text: string | undefined): GiftPriority {
  return (text ?? '').trim().toLowerCase() === 'must' ? 'must' : 'nice';
}

/** A whole number from 1 to 99; anything else is 1. */
export function cleanQuantity(value: string | number | undefined): number {
  const text = String(value ?? '').trim();
  if (!/^\d{1,2}$/.test(text)) return 1;
  const count = Number(text);
  return count >= 1 && count <= maxQuantity ? count : 1;
}

export function cleanAvailability(text: string | undefined): GiftAvailability {
  const value = (text ?? '').trim();
  return giftAvailabilities.find(item => item.availability === value)?.availability ?? '';
}

export function cleanCheckedAt(text: string | undefined): string {
  const value = (text ?? '').trim();
  return /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/.test(value) && !Number.isNaN(Date.parse(value)) ? value : '';
}

/** A calendar date, `YYYY-MM-DD`, or ''. */
export function cleanDate(text: string | undefined): string {
  const value = (text ?? '').trim();
  const match = /^(\d{4})-(\d{2})-(\d{2})$/.exec(value);
  if (!match) return '';
  const [year, month, day] = [Number(match[1]), Number(match[2]), Number(match[3])];
  const date = new Date(Date.UTC(year, month - 1, day));
  return date.getUTCFullYear() === year && date.getUTCMonth() === month - 1 && date.getUTCDate() === day ? value : '';
}

/** Only a JPEG data URL small enough to sit in the note. */
export function cleanImage(text: string | undefined): string {
  const value = (text ?? '').trim();
  return value.length <= giftLimits.image && /^data:image\/jpeg;base64,[A-Za-z0-9+/]+={0,2}$/.test(value) ? value : '';
}

/** Every field through the same cleaner, whether typed here, read from another device, or pasted. */
export function cleanGift(fields: GiftFields): GiftFields {
  return {
    title: cleanLine(fields.title, giftLimits.title),
    recipient: cleanName(fields.recipient),
    occasion: cleanName(fields.occasion),
    status: cleanStatus(fields.status),
    store: cleanLine(fields.store, giftLimits.store),
    url: cleanURL(fields.url),
    price: cleanMoney(fields.price),
    currency: cleanCurrency(fields.currency),
    hiddenWhere: cleanLine(fields.hiddenWhere, giftLimits.hiddenWhere),
    notes: cleanNotes(fields.notes),
    availability: cleanAvailability(fields.availability),
    checkedAt: cleanCheckedAt(fields.checkedAt),
    image: cleanImage(fields.image),
    priority: cleanPriority(fields.priority),
    quantity: cleanQuantity(fields.quantity),
    added: cleanCheckedAt(fields.added),
  };
}

const quoted = (text: string) => text ? yamlString(text) : '""';

/** An item note: front matter only. The `title` key names the note. Optional fields are written only once they are set. */
export function giftBody(input: GiftFields): string {
  const gift = cleanGift(input);
  return [
    '---',
    `title: ${quoted(gift.title || 'Untitled item')}`,
    `recipient: ${quoted(gift.recipient)}`,
    `occasion: ${quoted(gift.occasion)}`,
    `status: ${gift.status}`,
    `store: ${quoted(gift.store)}`,
    `url: ${quoted(gift.url)}`,
    `price: ${quoted(gift.price)}`,
    `currency: ${gift.currency}`,
    ...(gift.availability ? [`availability: ${gift.availability}`] : []),
    ...(gift.checkedAt ? [`checked_at: ${quoted(gift.checkedAt)}`] : []),
    ...(gift.priority === 'must' ? ['priority: must'] : []),
    ...(gift.quantity !== 1 ? [`quantity: ${gift.quantity}`] : []),
    ...(gift.added ? [`added: ${quoted(gift.added)}`] : []),
    `hidden_where: ${quoted(gift.hiddenWhere)}`,
    `notes: ${quoted(gift.notes)}`,
    ...(gift.image ? [`image: ${quoted(gift.image)}`] : []),
    '---',
    '',
  ].join('\n');
}

function properties(body: string): Map<string, string> {
  const out = new Map<string, string>();
  for (const { key, value } of frontMatterProperties(splitFrontMatter(body).head)) if (!out.has(key)) out.set(key, frontMatterText(value));
  return out;
}

export function readGift(body: string): GiftFields {
  const read = properties(body);
  const field = (key: string) => read.get(key) ?? '';
  return cleanGift({
    title: field('title'),
    recipient: field('recipient'),
    occasion: field('occasion'),
    status: field('status') as GiftStatus,
    store: field('store'),
    url: field('url'),
    price: field('price'),
    currency: field('currency'),
    hiddenWhere: field('hidden_where'),
    notes: field('notes'),
    availability: field('availability') as GiftAvailability,
    checkedAt: field('checked_at'),
    image: field('image'),
    priority: field('priority') as GiftPriority,
    quantity: field('quantity'),
    added: field('added'),
  } as unknown as GiftFields);
}

export function emptyGift(list: string, recipient = ''): GiftFields {
  return {
    title: '', recipient, occasion: list, status: 'idea', store: '', url: '', price: '', currency: defaultCurrency, hiddenWhere: '', notes: '',
    availability: '', checkedAt: '', image: '', priority: 'nice', quantity: 1, added: '',
  };
}

export function availabilityLabel(availability: GiftAvailability | undefined): string {
  return giftAvailabilities.find(item => item.availability === (availability ?? ''))?.label ?? 'Unknown';
}

export function isConfigBody(body: string): boolean {
  return properties(body).get('gifts') === giftsMarker;
}

export function isConfigNote(note: Pick<Note, 'path' | 'body'>): boolean {
  const file = note.path.split('/').pop()?.replace(/\.md$/i, '').toLowerCase() ?? '';
  return file === configFileBase || file.startsWith(`${configFileBase} `) || isConfigBody(note.body);
}

const same = (a: string, b: string) => a.toLowerCase() === b.toLowerCase();

/**
 * Lists are `## Name` sections. A section may start with `date:` and `budget:` lines, which older clients skip,
 * then one `- Person: budget` line per person.
 */
export function readConfig(body: string): GiftsConfig {
  const read = properties(body);
  const lists: GiftList[] = [];
  let current: GiftList | undefined;
  for (const raw of splitFrontMatter(body).rest.split(/\r?\n/)) {
    const line = raw.trim();
    const heading = /^##[ \t]+(.+)$/.exec(line);
    if (heading) {
      const name = cleanName(heading[1]);
      current = name ? lists.find(item => same(item.name, name)) : undefined;
      if (name && !current) lists.push(current = { name, date: '', budget: '', recipients: [] });
      continue;
    }
    if (!current) continue;
    const detail = /^(date|budget):[ \t]*(.*)$/i.exec(line);
    if (detail) {
      if (detail[1].toLowerCase() === 'date') current.date ||= cleanDate(detail[2]);
      else current.budget ||= cleanMoney(detail[2]);
      continue;
    }
    const item = /^[-*][ \t]+(.*?)(?::[ \t]*([^:]*))?$/.exec(line);
    if (!item) continue;
    const name = cleanName(item[1]);
    if (!name || current.recipients.some(recipient => same(recipient.name, name))) continue;
    current.recipients.push({ name, budget: cleanMoney(item[2] ?? '') });
  }
  return { currency: cleanCurrency(read.get('currency') ?? ''), tax: cleanTax(read.get('tax') ?? ''), lists };
}

/** `_gifts.md`. The heading keeps the file name, so the note never moves. */
export function configBody(config: GiftsConfig): string {
  const tax = cleanTax(config.tax);
  const lines = ['---', `gifts: ${giftsMarker}`, `currency: ${cleanCurrency(config.currency)}`, `tax: ${quoted(tax)}`, '---', `# ${configFileBase}`];
  const seen: string[] = [];
  for (const list of config.lists) {
    const name = cleanName(list.name);
    if (!name || seen.some(item => same(item, name))) continue;
    seen.push(name);
    lines.push('', `## ${name}`);
    const date = cleanDate(list.date);
    const budget = cleanMoney(list.budget);
    if (date) lines.push(`date: ${date}`);
    if (budget) lines.push(`budget: ${budget}`);
    const people: string[] = [];
    for (const recipient of list.recipients) {
      const person = cleanName(recipient.name);
      if (!person || people.some(item => same(item, person))) continue;
      people.push(person);
      const personBudget = cleanMoney(recipient.budget);
      lines.push(personBudget ? `- ${person}: ${personBudget}` : `- ${person}`);
    }
  }
  return `${lines.join('\n')}\n`;
}

export function blankList(name: string): GiftList {
  return { name, date: '', budget: '', recipients: [] };
}

export function freshConfig(): GiftsConfig {
  return { currency: defaultCurrency, tax: '', lists: [blankList(defaultListName)] };
}

/**
 * Earlier versions started every board with an empty "Holiday <year>". While that is still the only list and nothing
 * uses it, it reads as "My wish list". A list with items, people, a date, or a budget keeps its name.
 */
export function migrateConfig(config: GiftsConfig, gifts: readonly GiftFields[]): GiftsConfig {
  if (config.lists.length !== 1) return config;
  const [only] = config.lists;
  const untouched = /^Holiday \d{4}$/.test(only.name) && !only.recipients.length && !only.date && !only.budget;
  if (!untouched || gifts.some(gift => same(gift.occasion, only.name))) return config;
  return { ...config, lists: [{ ...only, name: defaultListName }] };
}

/** "Birthday 2025" becomes "Birthday 2026". A name without a year gets " (copy)". */
export function nextListName(name: string): string {
  const match = /^(.*?)(\d{4})(\D*)$/.exec(name);
  if (match && Number(match[2]) >= 1900) return `${match[1]}${Number(match[2]) + 1}${match[3]}`;
  return `${name} (copy)`.trim();
}

/** Copies a list's people and budgets into another, adding the list if it is new. Items and the date never copy. */
export function duplicateList(config: GiftsConfig, from: string, to: string): GiftsConfig {
  const target = cleanName(to);
  const source = config.lists.find(item => same(item.name, from));
  if (!target || !source) return config;
  const existing = config.lists.find(item => same(item.name, target));
  if (!existing) return { ...config, lists: [...config.lists, { name: target, date: '', budget: source.budget, recipients: source.recipients.map(recipient => ({ ...recipient })) }] };
  const added = source.recipients.filter(recipient => !existing.recipients.some(item => same(item.name, recipient.name)));
  return { ...config, lists: config.lists.map(item => item === existing ? { ...item, budget: item.budget || source.budget, recipients: [...item.recipients, ...added.map(recipient => ({ ...recipient }))] } : item) };
}

export function withList(config: GiftsConfig, name: string): GiftsConfig {
  const clean = cleanName(name);
  if (!clean || config.lists.some(item => same(item.name, clean))) return config;
  return { ...config, lists: [...config.lists, blankList(clean)] };
}

/** Renames a list and sets its date and budget. A list only items name is added. The caller moves its items. */
export function withListDetails(config: GiftsConfig, original: string, details: { name: string; date: string; budget: string }): GiftsConfig {
  const name = cleanName(details.name);
  if (!name) return config;
  const base = config.lists.some(item => same(item.name, original)) ? config : withList(config, original);
  return {
    ...base,
    lists: base.lists.map(item => same(item.name, original) ? { ...item, name, date: cleanDate(details.date), budget: cleanMoney(details.budget) } : item),
  };
}

export function withoutList(config: GiftsConfig, name: string): GiftsConfig {
  return { ...config, lists: config.lists.filter(item => !same(item.name, name)) };
}

/** Adds the person, or sets the budget of one already there. */
export function withRecipient(config: GiftsConfig, list: string, name: string, budget: string): GiftsConfig {
  const person = cleanName(name);
  const base = withList(config, list);
  if (!person) return base;
  return {
    ...base,
    lists: base.lists.map(item => {
      if (!same(item.name, cleanName(list))) return item;
      const found = item.recipients.some(recipient => same(recipient.name, person));
      const recipients = found
        ? item.recipients.map(recipient => same(recipient.name, person) ? { ...recipient, budget: cleanMoney(budget) } : recipient)
        : [...item.recipients, { name: person, budget: cleanMoney(budget) }];
      return { ...item, recipients };
    }),
  };
}

export function withoutRecipient(config: GiftsConfig, list: string, name: string): GiftsConfig {
  return { ...config, lists: config.lists.map(item => same(item.name, list) ? { ...item, recipients: item.recipients.filter(recipient => !same(recipient.name, name)) } : item) };
}

/** The config's lists in order, then any only items name, A to Z. With none at all, "My wish list". */
export function listNames(config: GiftsConfig, gifts: readonly GiftFields[]): string[] {
  const names = config.lists.map(item => item.name);
  const extra = [...new Set(gifts.map(gift => gift.occasion).filter(name => name && !names.some(item => same(item, name))))].sort((a, b) => a.localeCompare(b));
  const all = [...names, ...extra.filter((name, index) => extra.findIndex(item => same(item, name)) === index)];
  return all.length ? all : [defaultListName];
}

/** The list's people in order, then anyone only its items name. Someone only items name has no budget. */
export function recipientsFor(config: GiftsConfig, list: string, gifts: readonly GiftFields[]): GiftRecipient[] {
  const listed = config.lists.find(item => same(item.name, list))?.recipients ?? [];
  const out = listed.map(recipient => ({ ...recipient }));
  for (const gift of gifts) {
    if (!same(gift.occasion, list) || !gift.recipient || out.some(item => same(item.name, gift.recipient))) continue;
    out.push({ name: gift.recipient, budget: '' });
  }
  return out;
}

export function cents(money: string): number {
  const clean = cleanMoney(money);
  if (!clean) return 0;
  const [whole, fraction] = clean.split('.');
  return Number(whole) * 100 + Number(fraction);
}

/** Price times quantity, in cents. */
export function lineTotal(gift: GiftFields): number {
  return cents(gift.price) * cleanQuantity(gift.quantity);
}

/** Spent plus tax, rounded half up to the cent, in whole-number arithmetic so every client gets the same total. */
export function withTax(amount: number, tax: string): number {
  const rate = cleanTax(tax);
  if (!rate) return amount;
  const [whole, fraction = ''] = rate.split('.');
  const thousandths = Number(whole) * 1000 + Number(fraction.padEnd(3, '0'));
  return amount + Math.floor((amount * thousandths + 50_000) / 100_000);
}

export type RecipientTotal = { name: string; budget: number | null; spent: number; planned: number; gifts: number };
/** `budget` is 0 when the list has none. */
export type ListTotals = { recipients: RecipientTotal[]; budget: number; spent: number; planned: number; otherCurrency: number };

/**
 * Spent (purchased or received) and planned (wanted) per person and for the list, with tax. Only items in the board's
 * currency add in. The list's budget is its own, or else the sum of its people's budgets.
 */
export function listTotals(config: GiftsConfig, list: string, gifts: readonly GiftFields[]): ListTotals {
  const people = recipientsFor(config, list, gifts);
  const onList = gifts.filter(gift => same(gift.occasion, list));
  const spends = (gift: GiftFields) => stateOf(gift.status) !== 'wanted';
  let otherCurrency = 0;
  const recipients = people.map(person => {
    let spent = 0;
    let planned = 0;
    let count = 0;
    for (const gift of onList) {
      if (!same(gift.recipient, person.name)) continue;
      count += 1;
      if (gift.currency !== config.currency) { if (gift.price) otherCurrency += 1; continue; }
      if (spends(gift)) spent += lineTotal(gift);
      else planned += lineTotal(gift);
    }
    return { name: person.name, budget: person.budget ? cents(person.budget) : null, spent: withTax(spent, config.tax), planned: withTax(planned, config.tax), gifts: count };
  });
  for (const gift of onList) if (!gift.recipient && gift.currency !== config.currency && gift.price) otherCurrency += 1;
  const unassigned = onList.filter(gift => !gift.recipient && gift.currency === config.currency);
  const loose = {
    spent: withTax(unassigned.filter(spends).reduce((sum, gift) => sum + lineTotal(gift), 0), config.tax),
    planned: withTax(unassigned.filter(gift => !spends(gift)).reduce((sum, gift) => sum + lineTotal(gift), 0), config.tax),
  };
  const own = cents(config.lists.find(item => same(item.name, list))?.budget ?? '');
  return {
    recipients,
    budget: own || recipients.reduce((sum, item) => sum + (item.budget ?? 0), 0),
    spent: recipients.reduce((sum, item) => sum + item.spent, loose.spent),
    planned: recipients.reduce((sum, item) => sum + item.planned, loose.planned),
    otherCurrency,
  };
}

export function formatMoney(amount: number, currency: string): string {
  try {
    return new Intl.NumberFormat(undefined, { style: 'currency', currency }).format(amount / 100);
  } catch {
    return `${(amount / 100).toFixed(2)} ${currency}`;
  }
}

export type GiftSort = 'added' | 'priority' | 'price_low' | 'price_high' | 'status';
export const giftSorts: { sort: GiftSort; label: string }[] = [
  { sort: 'added', label: 'Date added' },
  { sort: 'priority', label: 'Priority' },
  { sort: 'price_low', label: 'Price: low to high' },
  { sort: 'price_high', label: 'Price: high to low' },
  { sort: 'status', label: 'Status' },
];

/** Seconds since 1970 an item was added, or `fallback` (when its note last changed) for items from before `added`. */
export function addedTime(gift: GiftFields, fallback: number): number {
  const time = gift.added ? Date.parse(gift.added) : Number.NaN;
  return Number.isNaN(time) ? fallback : Math.floor(time / 1000);
}

export type SortableGift = { fields: GiftFields; since: number };

const stateRank: Record<GiftState, number> = { wanted: 0, purchased: 1, received: 2 };

/** Sorts a copy. Ties go to the newest, then by title. Items without a price sort after priced ones either way. */
export function sortGifts<T extends SortableGift>(items: readonly T[], sort: GiftSort): T[] {
  const newest = (a: T, b: T) => b.since - a.since || (a.fields.title.toLowerCase() < b.fields.title.toLowerCase() ? -1 : a.fields.title.toLowerCase() > b.fields.title.toLowerCase() ? 1 : 0);
  const priced = (a: T, b: T, direction: 1 | -1) => {
    const [pa, pb] = [a.fields.price ? cents(a.fields.price) : null, b.fields.price ? cents(b.fields.price) : null];
    if (pa === null || pb === null) return pa === pb ? 0 : pa === null ? 1 : -1;
    return (pa - pb) * direction;
  };
  const compare: Record<GiftSort, (a: T, b: T) => number> = {
    added: () => 0,
    priority: (a, b) => (a.fields.priority === 'must' ? 0 : 1) - (b.fields.priority === 'must' ? 0 : 1),
    price_low: (a, b) => priced(a, b, 1),
    price_high: (a, b) => priced(a, b, -1),
    status: (a, b) => stateRank[stateOf(a.fields.status)] - stateRank[stateOf(b.fields.status)],
  };
  return [...items].sort((a, b) => compare[sort](a, b) || newest(a, b));
}

export type GiftFilter = { state: GiftState | 'all'; showPurchased: boolean; person?: string };

/** One state, or everything; with everything, "Show purchased" off hides purchased and received items. */
export function filterGifts<T extends { fields: GiftFields }>(items: readonly T[], filter: GiftFilter): T[] {
  return items.filter(({ fields }) => {
    const state = stateOf(fields.status);
    if (filter.state !== 'all' ? state !== filter.state : !filter.showPurchased && state !== 'wanted') return false;
    return filter.person === undefined || same(fields.recipient, filter.person);
  });
}

export function stateCounts(items: readonly { fields: GiftFields }[]): Record<GiftState, number> {
  const counts: Record<GiftState, number> = { wanted: 0, purchased: 0, received: 0 };
  for (const { fields } of items) counts[stateOf(fields.status)] += 1;
  return counts;
}

/** The first http or https address in pasted text, or ''. */
export function linkFromPaste(text: string): string {
  for (const token of text.trim().split(/\s+/)) {
    const url = cleanURL(token.replace(/^[<("']+|[>)"',.]+$/g, ''));
    if (url) return url;
  }
  return '';
}

const pathNoise = new Set(['dp', 'gp', 'product', 'products', 'p', 'ip', 'item', 'items', 'itm', 'shop', 'buy', 'listing', 'site', 'en', 'us', 'www', 'collections', 'catalog']);

/**
 * A readable name from a product address, for stores that don't share details: the longest path part made of words,
 * like `Sony-WH-1000XM5-Headphones` in an Amazon link. '' when the address has none.
 */
export function titleFromURL(url: string): string {
  const match = /^https?:\/\/[^/?#]+([^?#]*)/i.exec(cleanURL(url));
  if (!match) return '';
  let best = '';
  for (const raw of match[1].split('/')) {
    let part = raw;
    try { part = decodeURIComponent(raw); } catch { /* keep the raw part */ }
    part = part.replace(/\.(html?|aspx?|php)$/i, '');
    const words = part.split(/[-_+\s]+/).filter(Boolean);
    if (words.length < 2 || pathNoise.has(part.toLowerCase())) continue;
    if (words.filter(word => /[a-z]{2,}/i.test(word)).length < 2) continue;
    const name = words.join(' ');
    if (name.length > best.length) best = name;
  }
  return cleanLine(best, giftLimits.title);
}
