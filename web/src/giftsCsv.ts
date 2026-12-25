// CSV export and import for Gifts. Mirrors Dear/Integrations/GiftsCSV.swift; both check shared/gifts-csv-fixtures.json.

import {
  cleanCurrency, cleanGift, cleanLine, cleanMoney, cleanName, cleanQuantity, cleanStatus, cleanURL, giftLimits,
  type GiftFields, type GiftPriority, type GiftStatus,
} from './gifts.ts';

/** `list` replaced `occasion`; a file with an `occasion` column still maps it to the list. */
export const giftCsvColumns = [
  'recipient', 'list', 'title', 'status', 'price', 'currency', 'store', 'url', 'hidden_where', 'notes', 'priority', 'quantity',
] as const;

export type GiftCsvColumn = (typeof giftCsvColumns)[number];
export type CsvMapping = Partial<Record<GiftCsvColumn, number>>;

export type ParsedCsvRow = { line: number; cells: string[]; error?: string };
export type ParsedCsv = { headers: string[]; rows: ParsedCsvRow[]; fileError?: string };
export type SkippedCsvRow = { line: number; reason: string };
export type CsvImportPlan = { ready: GiftFields[]; skipped: SkippedCsvRow[]; fileError?: string };

export const giftCsvLabels: Record<GiftCsvColumn, string> = {
  recipient: 'For',
  list: 'List',
  title: 'Item name (required)',
  status: 'Status',
  price: 'Price',
  currency: 'Currency',
  store: 'Store',
  url: 'Link',
  hidden_where: 'Hidden where',
  notes: 'Notes',
  priority: 'Priority',
  quantity: 'Quantity',
};

const same = (a: string, b: string) => a.toLowerCase() === b.toLowerCase();

/** Prefixes formula-like cells with a single quote so spreadsheet apps do not execute them. */
export function escapeCsvFormula(value: string): string {
  if (!value) return '';
  const first = value[0];
  return first === '=' || first === '+' || first === '-' || first === '@' || first === '\t' || first === '\r' ? `'${value}` : value;
}

/** Reverses `escapeCsvFormula` on import so an exported CSV round-trips cleanly. */
export function unescapeCsvFormula(value: string): string {
  if (value.length >= 2 && value[0] === "'") {
    const second = value[1];
    if (second === '=' || second === '+' || second === '-' || second === '@' || second === '\t' || second === '\r') return value.slice(1);
  }
  return value;
}

/** RFC 4180 cell encoding with formula-injection escaping. */
export function escapeCsvCell(value: string): string {
  const safe = escapeCsvFormula(value.replace(/\r\n?/g, '\n'));
  return /[,"\n\r]/.test(safe) ? `"${safe.replace(/"/g, '""')}"` : safe;
}

/** Exports either one list (when `list` is given) or every item to a safe CSV string. */
export function exportGiftsCsv(gifts: readonly GiftFields[], list?: string): string {
  const items = list ? gifts.filter(gift => same(gift.occasion, list)) : gifts;
  const lines = [giftCsvColumns.join(',')];
  for (const raw of items) {
    const gift = cleanGift(raw);
    const cells = [
      gift.recipient,
      gift.occasion,
      gift.title,
      gift.status,
      gift.price,
      gift.currency,
      gift.store,
      gift.url,
      gift.hiddenWhere,
      gift.notes,
      gift.priority ?? 'nice',
      String(gift.quantity ?? 1),
    ];
    lines.push(cells.map(escapeCsvCell).join(','));
  }
  return `${lines.join('\n')}\n`;
}

/** RFC 4180 CSV parser that preserves embedded newlines inside quoted fields and flags malformed quoting. */
export function parseCsv(raw: string): ParsedCsv {
  const text = raw.startsWith('\uFEFF') ? raw.slice(1) : raw;
  if (!text.trim()) return { headers: [], rows: [], fileError: 'The CSV file is empty.' };

  const records: ParsedCsvRow[] = [];
  let row: string[] = [];
  let field = '';
  let inQuotes = false;
  let justClosedQuote = false;
  let rowError: string | undefined;
  let line = 1;
  let rowStartLine = 1;
  let atFieldStart = true;

  const pushRow = () => {
    row.push(field);
    field = '';
    const isEmpty = !rowError && row.length === 1 && row[0] === '';
    if (!isEmpty) records.push({ line: rowStartLine, cells: row, error: rowError });
    row = [];
    rowError = undefined;
    justClosedQuote = false;
    atFieldStart = true;
  };

  for (let i = 0; i < text.length; i += 1) {
    const ch = text[i];
    if (inQuotes) {
      if (ch === '"') {
        if (text[i + 1] === '"') {
          field += '"';
          i += 1;
        } else {
          inQuotes = false;
          justClosedQuote = true;
        }
      } else {
        if (ch === '\r') {
          field += '\n';
          if (text[i + 1] === '\n') i += 1;
          line += 1;
        } else {
          field += ch;
          if (ch === '\n') line += 1;
        }
      }
      continue;
    }

    if (justClosedQuote) {
      if (ch === ',') {
        row.push(field);
        field = '';
        justClosedQuote = false;
        atFieldStart = true;
      } else if (ch === '\r' || ch === '\n') {
        if (ch === '\r' && text[i + 1] === '\n') i += 1;
        line += 1;
        pushRow();
        rowStartLine = line;
      } else if (ch === ' ' || ch === '\t') {
        // Tolerate trailing spaces after closing quote.
      } else {
        rowError ??= 'Unexpected character after closing quote';
        field += ch;
      }
      continue;
    }

    if (atFieldStart && ch === '"') {
      inQuotes = true;
      atFieldStart = false;
    } else if (ch === ',') {
      row.push(field);
      field = '';
      atFieldStart = true;
    } else if (ch === '\r' || ch === '\n') {
      if (ch === '\r' && text[i + 1] === '\n') i += 1;
      line += 1;
      pushRow();
      rowStartLine = line;
    } else if (ch === '"') {
      rowError ??= 'Unescaped quote inside unquoted field';
      field += ch;
      atFieldStart = false;
    } else {
      field += ch;
      atFieldStart = false;
    }
  }

  if (inQuotes) {
    rowError ??= 'Unterminated quoted field';
  }
  if (field.length > 0 || row.length > 0 || rowError) {
    pushRow();
  }

  if (!records.length) return { headers: [], rows: [], fileError: 'The CSV file is empty.' };
  const [headerRow, ...dataRows] = records;
  if (headerRow.error) return { headers: [], rows: [], fileError: `Header row (line ${headerRow.line}): ${headerRow.error}.` };
  const headers = headerRow.cells.map(cell => cell.trim());
  if (!headers.some(Boolean)) return { headers: [], rows: [], fileError: 'The CSV header row is empty.' };
  if (!dataRows.length) return { headers, rows: [], fileError: 'No gift rows found in this CSV.' };
  return { headers, rows: dataRows };
}

const headerAliases: Record<GiftCsvColumn, readonly string[]> = {
  recipient: ['recipient', 'for', 'person', 'who', 'to', 'giftee', 'recipient name', 'owner'],
  list: ['list', 'list name', 'wishlist', 'wish list', 'registry', 'occasion', 'event', 'holiday'],
  title: ['title', 'gift', 'item', 'gift idea', 'item name', 'product', 'product name', 'name'],
  status: ['status', 'state', 'stage', 'purchased', 'bought', 'claimed', 'wrapped', 'given'],
  price: ['price', 'cost', 'amount', 'est. price', 'estimated price', 'unit price'],
  currency: ['currency', 'curr'],
  store: ['store', 'shop', 'retailer', 'vendor', 'merchant', 'where to buy', 'brand'],
  url: ['url', 'link', 'product url', 'product link', 'website', 'web link', 'buy link'],
  hidden_where: ['hidden_where', 'hidden where', 'hidden', 'hiding spot', 'hiding place', 'location', 'stored'],
  notes: ['notes', 'note', 'comments', 'comment', 'details', 'memo', 'description'],
  priority: ['priority', 'must have', 'importance'],
  quantity: ['quantity', 'qty', 'count', 'desired quantity'],
};

function normalizeHeader(text: string): string {
  return text.trim().toLowerCase().replace(/[\s_-]+/g, ' ');
}

/** Guesses column indices for Dear, Google Sheets, and ThingsToGetMe CSV exports. */
export function suggestCsvMapping(headers: readonly string[]): CsvMapping {
  const mapping: CsvMapping = {};
  const used = new Set<number>();
  const normalized = headers.map(normalizeHeader);

  for (const column of giftCsvColumns) {
    const aliases = headerAliases[column].map(normalizeHeader);
    const exactIndex = normalized.findIndex((header, idx) => !used.has(idx) && aliases.includes(header));
    if (exactIndex !== -1) {
      mapping[column] = exactIndex;
      used.add(exactIndex);
    }
  }
  return mapping;
}

function importStatus(raw: string): GiftStatus {
  const value = raw.trim().toLowerCase().replace(/[\s-]+/g, '_');
  if (!value) return 'idea';
  if (value === 'yes' || value === 'true' || value === 'purchased' || value === 'bought' || value === 'claimed') return 'ordered';
  if (value === 'no' || value === 'false' || value === 'unclaimed' || value === 'open' || value === 'need_to_buy') return 'to_buy';
  if (value === 'wanted' || value === 'want' || value === 'wish') return 'idea';
  if (value === 'delivered' || value === 'done' || value === 'gifted' || value === 'received' || value === 'received/given' || value === 'received_/_given') return 'given';
  if (value === 'arrived') return 'to_wrap';
  return cleanStatus(value);
}

function importPriority(raw: string): GiftPriority {
  const value = raw.trim().toLowerCase();
  return value === 'must' || value === 'must have' || value === 'high' || value === 'yes' || value === 'true' ? 'must' : 'nice';
}

/** Validates and converts parsed CSV rows into cleaned `GiftFields`, collecting skipped rows with reasons. */
export function planCsvImport(
  parsed: ParsedCsv,
  mapping: CsvMapping,
  targetList: string,
  defaultCurrency: string,
): CsvImportPlan {
  if (parsed.fileError) return { ready: [], skipped: [], fileError: parsed.fileError };
  if (mapping.title === undefined) return { ready: [], skipped: [], fileError: 'Choose a column for Item name before importing.' };

  const ready: GiftFields[] = [];
  const skipped: SkippedCsvRow[] = [];
  const fallbackList = cleanName(targetList);
  const fallbackCurrency = cleanCurrency(defaultCurrency);

  const cellAt = (cells: string[], col: GiftCsvColumn): string => {
    const idx = mapping[col];
    if (idx === undefined || idx < 0 || idx >= cells.length) return '';
    return unescapeCsvFormula(cells[idx]);
  };

  for (const row of parsed.rows) {
    if (row.error) {
      skipped.push({ line: row.line, reason: row.error });
      continue;
    }
    const extraNonEmpty = row.cells.slice(parsed.headers.length).some(cell => cell.trim() !== '');
    if (extraNonEmpty) {
      skipped.push({ line: row.line, reason: 'Unexpected extra columns' });
      continue;
    }

    const rawTitle = cellAt(row.cells, 'title');
    const title = cleanLine(rawTitle, giftLimits.title);
    if (!title) {
      skipped.push({ line: row.line, reason: 'Missing item name' });
      continue;
    }

    const rawPrice = cellAt(row.cells, 'price').trim();
    const price = rawPrice ? cleanMoney(rawPrice) : '';
    if (rawPrice && !price) {
      skipped.push({ line: row.line, reason: `Invalid price "${rawPrice}"` });
      continue;
    }

    const rawUrl = cellAt(row.cells, 'url').trim();
    const url = rawUrl ? cleanURL(rawUrl) : '';
    if (rawUrl && !url) {
      skipped.push({ line: row.line, reason: `Invalid URL "${rawUrl}"` });
      continue;
    }

    const rawList = cleanName(cellAt(row.cells, 'list'));
    const rawCurrency = cellAt(row.cells, 'currency').trim();

    ready.push(cleanGift({
      title,
      recipient: cellAt(row.cells, 'recipient'),
      occasion: rawList || fallbackList,
      status: importStatus(cellAt(row.cells, 'status')),
      store: cellAt(row.cells, 'store'),
      url,
      price,
      currency: rawCurrency ? cleanCurrency(rawCurrency) : fallbackCurrency,
      hiddenWhere: cellAt(row.cells, 'hidden_where'),
      notes: cellAt(row.cells, 'notes'),
      priority: importPriority(cellAt(row.cells, 'priority')),
      quantity: cleanQuantity(cellAt(row.cells, 'quantity')),
    }));
  }

  return { ready, skipped };
}
