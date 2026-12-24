// Product details for a pasted gift link. The browser can't read retail pages across origins, so `web/api/unfurl.py`
// fetches the page and returns only normalized fields. URL cleaning matches `ProductUnfurl` on the Mac and iPhone and the
// proxy; all three check shared/unfurl-fixtures.json.

import { ticketRecord, type TicketDB } from './describe.ts';
import {
  cleanAvailability, cleanCurrency, cleanImage, cleanLine, cleanMoney, cleanURL, emptyGift, giftCurrencies, giftLimits, titleFromURL,
  type GiftAvailability, type GiftFields,
} from './gifts.ts';

export const unfurlPath = '/api/unfurl';
export const unfurlTicketNote = 'gifts-unfurl';
/** A gift's product page is read again at most this often. */
export const refreshCooldown = 15 * 60 * 1000;

const trackingKeys = new Set(['gclid', 'dclid', 'fbclid', 'msclkid', 'mc_eid', 'mc_cid', 'igshid', '_ga', '_gl', 'ref', 'ref_', 'tag', 'si', 'yclid', 'twclid', 'gbraid', 'wbraid']);
const amazonHost = /(^|\.)amazon\.(com|[a-z]{2}|co\.[a-z]{2}|com\.[a-z]{2})$/;
const amazonShort = /(^|\.)(amzn\.to|amzn\.com|amzn\.eu|a\.co)$/;
const targetHost = /(^|\.)target\.com$/;

/** Drops the fragment, tracking and affiliate query keys, and Amazon's `/ref=` path segment. */
export function stripTracking(url: string): string {
  const base = url.split('#')[0];
  const at = base.indexOf('?');
  const path = (at < 0 ? base : base.slice(0, at)).replace(/\/ref=[^/?#]*/g, '');
  const query = at < 0 ? '' : base.slice(at + 1);
  const kept = query.split('&').filter(pair => {
    if (!pair) return false;
    const key = pair.split('=')[0].toLowerCase();
    return !key.startsWith('utm_') && !trackingKeys.has(key);
  });
  return kept.length ? `${path}?${kept.join('&')}` : path;
}

export function hostOf(url: string): string {
  const match = /^https?:\/\/([^/?#]+)/i.exec(url);
  if (!match) return '';
  const authority = match[1].split('@').pop() ?? '';
  if (authority.startsWith('[')) return authority.slice(1).split(']')[0].toLowerCase();
  return authority.split(':')[0].toLowerCase();
}

export function storeFromURL(url: string): string {
  const host = hostOf(url);
  return host.startsWith('www.') ? host.slice(4) : host;
}

/** Amazon and Target go straight to manual entry: their terms forbid automated fetching. */
export function isManualOnlyHost(host: string): boolean {
  const name = host.toLowerCase().replace(/\.$/, '');
  return amazonHost.test(name) || amazonShort.test(name) || targetHost.test(name);
}

export type UnfurledProduct = { title: string; image: string; price: string; currency: string; availability: GiftAvailability; store: string };
export type UnfurlResult = { state: 'ready'; url: string; product: UnfurledProduct } | { state: 'manual'; url: string; store: string };

const text = (value: unknown) => typeof value === 'string' ? value : '';

/** The proxy's answer, read field by field. Anything unexpected is treated as manual entry. */
export function readUnfurl(data: unknown, url: string): UnfurlResult | null {
  if (!data || typeof data !== 'object') return null;
  const record = data as Record<string, unknown>;
  const answered = stripTracking(cleanURL(text(record.url))) || url;
  if (record.state === 'manual') return { state: 'manual', url: answered, store: cleanLine(text(record.store), giftLimits.store) || storeFromURL(answered) };
  if (record.state !== 'ready' || !record.product || typeof record.product !== 'object') return null;
  const product = record.product as Record<string, unknown>;
  const currency = text(product.currency).trim().toUpperCase();
  const found: UnfurledProduct = {
    title: cleanLine(text(product.title), giftLimits.title),
    image: cleanImage(text(product.image)),
    price: cleanMoney(text(product.price)),
    currency: giftCurrencies.includes(currency) ? currency : '',
    availability: cleanAvailability(text(product.availability)),
    store: cleanLine(text(product.store), giftLimits.store),
  };
  return found.title ? { state: 'ready', url: answered, product: found } : { state: 'manual', url: answered, store: found.store || storeFromURL(answered) };
}

/**
 * Looks up a product link through the web app's server. The signed-in browser proves itself with a short-lived public
 * record of the gifts kind, which the server deletes before fetching. Amazon and Target never reach the server.
 */
export async function unfurlProduct(database: TicketDB | null, input: string, fetcher: typeof fetch = fetch): Promise<UnfurlResult> {
  const url = stripTracking(cleanURL(input));
  const manual: UnfurlResult = { state: 'manual', url, store: storeFromURL(url) };
  if (!url || !database || isManualOnlyHost(hostOf(url))) return manual;
  try {
    const ticket = crypto.randomUUID();
    const saved = await database.saveRecords(ticketRecord(ticket, Date.now(), unfurlTicketNote));
    if (saved.hasErrors || saved.records?.[0]?.recordName !== ticket) return manual;
    const response = await fetcher(unfurlPath, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ ticket, url }),
      cache: 'no-store',
      referrerPolicy: 'no-referrer',
    });
    if (!response.ok) return manual;
    return readUnfurl(await response.json().catch(() => null), url) ?? manual;
  } catch {
    return manual;
  }
}

/** `YYYY-MM-DDTHH:MM:SSZ`, the form `checked_at` keeps. */
export function checkedStamp(now: Date): string {
  return now.toISOString().replace(/\.\d{3}Z$/, 'Z');
}

/** The lookup applied to the form. A title or store already typed stays; price, availability, and the thumbnail update. */
export function applyProduct(fields: GiftFields, result: UnfurlResult, now: Date): GiftFields {
  const url = result.url || fields.url;
  if (result.state === 'manual') return { ...fields, url, store: fields.store.trim() ? fields.store : result.store };
  const { product } = result;
  return {
    ...fields,
    url,
    title: fields.title.trim() ? fields.title : product.title,
    store: fields.store.trim() ? fields.store : product.store,
    price: product.price || fields.price,
    currency: product.price && product.currency ? product.currency : fields.currency,
    availability: product.availability || cleanAvailability(fields.availability),
    image: product.image || fields.image || '',
    checkedAt: checkedStamp(now),
  };
}

/**
 * A pasted link as a new item on `list`, filled in from the product page when the store shares it. A store that
 * doesn't still gets an item, named from the address, so the paste is never lost.
 */
export function pastedGift(url: string, list: string, currency: string, result: UnfurlResult, now: Date): GiftFields {
  const filled = applyProduct({ ...emptyGift(list), url: stripTracking(cleanURL(url)), currency: cleanCurrency(currency), added: checkedStamp(now) }, result, now);
  const store = filled.store || storeFromURL(filled.url);
  return { ...filled, store, title: filled.title || titleFromURL(filled.url) || (store ? `Item from ${store}` : 'New item') };
}

/**
 * What a paste tells the person. Amazon and Target links say why they weren't read here, since the web app never fetches
 * them, and point to Add photo or the Mac and iPhone apps, which read the page on the device.
 */
export function pasteNotice(item: GiftFields, list: string, result: UnfurlResult): string {
  const added = `Added ${item.title} to ${list}.`;
  if (result.state === 'ready') return added;
  const store = item.store || 'This store';
  if (isManualOnlyHost(hostOf(item.url))) {
    return `${added} The web app can't read ${store} pages, so use Add photo and open the item to add its price, or paste the link in Dear on a Mac or iPhone.`;
  }
  return `${added} ${store} doesn't share details, so open the item to add its price.`;
}

/** Milliseconds until the gift's page may be read again, or 0 now. Amazon and Target are read only when pasted, so never. */
export function refreshWait(fields: GiftFields, now: number): number {
  const url = cleanURL(fields.url);
  if (!url || isManualOnlyHost(hostOf(url))) return Number.POSITIVE_INFINITY;
  const checked = fields.checkedAt ? Date.parse(fields.checkedAt) : Number.NaN;
  return Number.isNaN(checked) ? 0 : Math.max(0, checked + refreshCooldown - now);
}

export function asOf(checkedAt: string | undefined): string {
  const time = checkedAt ? Date.parse(checkedAt) : Number.NaN;
  if (Number.isNaN(time)) return '';
  return `as of ${new Date(time).toLocaleDateString(undefined, { month: 'short', day: 'numeric', year: 'numeric' })}`;
}
