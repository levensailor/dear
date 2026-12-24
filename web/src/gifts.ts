// Gifts: one note per gift in a Gifts folder, plus `_gifts.md` holding occasions, recipients, budgets, tax, and currency.
// Mirrors Dear/Integrations/GiftsModel.swift; both check shared/gifts-fixtures.json.

import { frontMatterProperties, frontMatterText, splitFrontMatter, yamlString } from './frontMatter.ts';
import { namedNoteID } from './kanban/model.ts';
import type { Note } from './library.ts';

export type GiftStatus = 'idea' | 'to_buy' | 'ordered' | 'to_wrap' | 'wrapped' | 'given';

/** The pipeline, in order. */
export const giftStatuses: { status: GiftStatus; label: string }[] = [
  { status: 'idea', label: 'Idea' },
  { status: 'to_buy', label: 'To buy' },
  { status: 'ordered', label: 'Ordered' },
  { status: 'to_wrap', label: 'To wrap' },
  { status: 'wrapped', label: 'Wrapped' },
  { status: 'given', label: 'Given' },
];

/** Statuses whose price counts as spent. A gift still to buy counts as planned; an idea counts as neither. */
const spentStatuses = new Set<GiftStatus>(['ordered', 'to_wrap', 'wrapped', 'given']);

export const giftCurrencies = ['USD', 'EUR', 'GBP', 'CAD', 'AUD', 'NZD', 'JPY', 'CHF', 'CNY', 'HKD', 'SGD', 'INR', 'KRW', 'MXN', 'BRL', 'ZAR', 'SEK', 'NOK', 'DKK', 'PLN'];
export const defaultCurrency = 'USD';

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
};

export type GiftRecipient = { name: string; budget: string };
export type GiftOccasion = { name: string; recipients: GiftRecipient[] };
export type GiftsConfig = { currency: string; tax: string; occasions: GiftOccasion[] };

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

/** A recipient or occasion name. A colon would read as a budget in `_gifts.md`, and a leading # as a heading. */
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

export function cleanAvailability(text: string | undefined): GiftAvailability {
  const value = (text ?? '').trim();
  return giftAvailabilities.find(item => item.availability === value)?.availability ?? '';
}

export function cleanCheckedAt(text: string | undefined): string {
  const value = (text ?? '').trim();
  return /^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z$/.test(value) && !Number.isNaN(Date.parse(value)) ? value : '';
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
  };
}

const quoted = (text: string) => text ? yamlString(text) : '""';

/** A gift note: front matter only. The `title` key names the note. Product fields are written only once they are set. */
export function giftBody(input: GiftFields): string {
  const gift = cleanGift(input);
  return [
    '---',
    `title: ${quoted(gift.title || 'Untitled gift')}`,
    `recipient: ${quoted(gift.recipient)}`,
    `occasion: ${quoted(gift.occasion)}`,
    `status: ${gift.status}`,
    `store: ${quoted(gift.store)}`,
    `url: ${quoted(gift.url)}`,
    `price: ${quoted(gift.price)}`,
    `currency: ${gift.currency}`,
    ...(gift.availability ? [`availability: ${gift.availability}`] : []),
    ...(gift.checkedAt ? [`checked_at: ${quoted(gift.checkedAt)}`] : []),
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
  });
}

export function emptyGift(occasion: string, recipient = ''): GiftFields {
  return { title: '', recipient, occasion, status: 'idea', store: '', url: '', price: '', currency: defaultCurrency, hiddenWhere: '', notes: '', availability: '', checkedAt: '', image: '' };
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

export function readConfig(body: string): GiftsConfig {
  const read = properties(body);
  const occasions: GiftOccasion[] = [];
  let current: GiftOccasion | undefined;
  for (const raw of splitFrontMatter(body).rest.split(/\r?\n/)) {
    const line = raw.trim();
    const heading = /^##[ \t]+(.+)$/.exec(line);
    if (heading) {
      const name = cleanName(heading[1]);
      current = name ? occasions.find(item => same(item.name, name)) : undefined;
      if (name && !current) occasions.push(current = { name, recipients: [] });
      continue;
    }
    const item = /^[-*][ \t]+(.*?)(?::[ \t]*([^:]*))?$/.exec(line);
    if (!item || !current) continue;
    const name = cleanName(item[1]);
    if (!name || current.recipients.some(recipient => same(recipient.name, name))) continue;
    current.recipients.push({ name, budget: cleanMoney(item[2] ?? '') });
  }
  return { currency: cleanCurrency(read.get('currency') ?? ''), tax: cleanTax(read.get('tax') ?? ''), occasions };
}

/** `_gifts.md`. The heading keeps the file name, so the note never moves. */
export function configBody(config: GiftsConfig): string {
  const tax = cleanTax(config.tax);
  const lines = ['---', `gifts: ${giftsMarker}`, `currency: ${cleanCurrency(config.currency)}`, `tax: ${quoted(tax)}`, '---', `# ${configFileBase}`];
  const seen: string[] = [];
  for (const occasion of config.occasions) {
    const name = cleanName(occasion.name);
    if (!name || seen.some(item => same(item, name))) continue;
    seen.push(name);
    lines.push('', `## ${name}`);
    const people: string[] = [];
    for (const recipient of occasion.recipients) {
      const person = cleanName(recipient.name);
      if (!person || people.some(item => same(item, person))) continue;
      people.push(person);
      const budget = cleanMoney(recipient.budget);
      lines.push(budget ? `- ${person}: ${budget}` : `- ${person}`);
    }
  }
  return `${lines.join('\n')}\n`;
}

export function freshConfig(year: number): GiftsConfig {
  return { currency: defaultCurrency, tax: '', occasions: [{ name: `Holiday ${year}`, recipients: [] }] };
}

/** "Holiday 2025" becomes "Holiday 2026". A name without a year gets next year after it. */
export function nextOccasionName(name: string, thisYear: number): string {
  const match = /^(.*?)(\d{4})(\D*)$/.exec(name);
  if (match && Number(match[2]) >= 1900) return `${match[1]}${Number(match[2]) + 1}${match[3]}`;
  return `${name} ${thisYear + 1}`.trim();
}

/** Copies an occasion's recipients and budgets into another, adding the occasion if it is new. Gifts never copy. */
export function copyOccasion(config: GiftsConfig, from: string, to: string): GiftsConfig {
  const target = cleanName(to);
  const source = config.occasions.find(item => same(item.name, from));
  if (!target || !source) return config;
  const existing = config.occasions.find(item => same(item.name, target));
  if (!existing) return { ...config, occasions: [...config.occasions, { name: target, recipients: source.recipients.map(recipient => ({ ...recipient })) }] };
  const added = source.recipients.filter(recipient => !existing.recipients.some(item => same(item.name, recipient.name)));
  return { ...config, occasions: config.occasions.map(item => item === existing ? { ...item, recipients: [...item.recipients, ...added.map(recipient => ({ ...recipient }))] } : item) };
}

export function withOccasion(config: GiftsConfig, name: string): GiftsConfig {
  const clean = cleanName(name);
  if (!clean || config.occasions.some(item => same(item.name, clean))) return config;
  return { ...config, occasions: [...config.occasions, { name: clean, recipients: [] }] };
}

/** Adds the recipient, or sets the budget of one already there. */
export function withRecipient(config: GiftsConfig, occasion: string, name: string, budget: string): GiftsConfig {
  const person = cleanName(name);
  const base = withOccasion(config, occasion);
  if (!person) return base;
  return {
    ...base,
    occasions: base.occasions.map(item => {
      if (!same(item.name, cleanName(occasion))) return item;
      const found = item.recipients.some(recipient => same(recipient.name, person));
      const recipients = found
        ? item.recipients.map(recipient => same(recipient.name, person) ? { ...recipient, budget: cleanMoney(budget) } : recipient)
        : [...item.recipients, { name: person, budget: cleanMoney(budget) }];
      return { ...item, recipients };
    }),
  };
}

export function withoutRecipient(config: GiftsConfig, occasion: string, name: string): GiftsConfig {
  return { ...config, occasions: config.occasions.map(item => same(item.name, occasion) ? { ...item, recipients: item.recipients.filter(recipient => !same(recipient.name, name)) } : item) };
}

/** The config's occasions in order, then any only gifts name, A to Z. */
export function occasionNames(config: GiftsConfig, gifts: readonly GiftFields[]): string[] {
  const names = config.occasions.map(item => item.name);
  const extra = [...new Set(gifts.map(gift => gift.occasion).filter(name => name && !names.some(item => same(item, name))))].sort((a, b) => a.localeCompare(b));
  return [...names, ...extra.filter((name, index) => extra.findIndex(item => same(item, name)) === index)];
}

/** The occasion's recipients in order, then anyone only its gifts name. A recipient only gifts name has no budget. */
export function recipientsFor(config: GiftsConfig, occasion: string, gifts: readonly GiftFields[]): GiftRecipient[] {
  const listed = config.occasions.find(item => same(item.name, occasion))?.recipients ?? [];
  const out = listed.map(recipient => ({ ...recipient }));
  for (const gift of gifts) {
    if (!same(gift.occasion, occasion) || !gift.recipient || out.some(item => same(item.name, gift.recipient))) continue;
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

/** Spent plus tax, rounded half up to the cent, in whole-number arithmetic so every client gets the same total. */
export function withTax(amount: number, tax: string): number {
  const rate = cleanTax(tax);
  if (!rate) return amount;
  const [whole, fraction = ''] = rate.split('.');
  const thousandths = Number(whole) * 1000 + Number(fraction.padEnd(3, '0'));
  return amount + Math.floor((amount * thousandths + 50_000) / 100_000);
}

export type RecipientTotal = { name: string; budget: number | null; spent: number; planned: number; gifts: number };
export type OccasionTotals = { recipients: RecipientTotal[]; budget: number; spent: number; planned: number; otherCurrency: number };

/** Budget against spent per recipient and for the occasion. Spent includes tax; only gifts in the board's currency add in. */
export function occasionTotals(config: GiftsConfig, occasion: string, gifts: readonly GiftFields[]): OccasionTotals {
  const people = recipientsFor(config, occasion, gifts);
  const inOccasion = gifts.filter(gift => same(gift.occasion, occasion));
  let otherCurrency = 0;
  const recipients = people.map(person => {
    let spent = 0;
    let planned = 0;
    let count = 0;
    for (const gift of inOccasion) {
      if (!same(gift.recipient, person.name)) continue;
      count += 1;
      if (gift.currency !== config.currency) { if (gift.price) otherCurrency += 1; continue; }
      if (spentStatuses.has(gift.status)) spent += cents(gift.price);
      else if (gift.status === 'to_buy') planned += cents(gift.price);
    }
    return { name: person.name, budget: person.budget ? cents(person.budget) : null, spent: withTax(spent, config.tax), planned: withTax(planned, config.tax), gifts: count };
  });
  for (const gift of inOccasion) if (!gift.recipient && gift.currency !== config.currency && gift.price) otherCurrency += 1;
  const unassigned = inOccasion.filter(gift => !gift.recipient && gift.currency === config.currency);
  const loose = {
    spent: withTax(unassigned.filter(gift => spentStatuses.has(gift.status)).reduce((sum, gift) => sum + cents(gift.price), 0), config.tax),
    planned: withTax(unassigned.filter(gift => gift.status === 'to_buy').reduce((sum, gift) => sum + cents(gift.price), 0), config.tax),
  };
  return {
    recipients,
    budget: recipients.reduce((sum, item) => sum + (item.budget ?? 0), 0),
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

export function nextStatus(status: GiftStatus): GiftStatus | undefined {
  const index = giftStatuses.findIndex(item => item.status === status);
  return giftStatuses[index + 1]?.status;
}

export function statusLabel(status: GiftStatus): string {
  return giftStatuses.find(item => item.status === status)?.label ?? 'Idea';
}
