import { useEffect, useMemo, useRef, useState, type ChangeEvent, type ClipboardEvent, type FormEvent, type KeyboardEvent as ReactKeyboardEvent, type ReactNode } from 'react';
import {
  addedTime, availabilityLabel, cents, cleanCurrency, cleanDate, cleanLine, cleanMoney, cleanName, cleanTax, cleanURL, defaultListName, duplicateList, emptyGift,
  filterGifts, formatMoney, freshConfig, giftAvailabilities, giftCurrencies, giftLimits, giftPriorities, giftSorts, giftStates, isConfigNote, isWrapped,
  linkFromPaste, listNames, listTotals, maxQuantity, migrateConfig, nextListName, readConfig, readGift, recipientsFor, sortGifts, stateCounts,
  stateLabel, stateOf, statusFor, withList, withListDetails, withoutList, withWrapped,
  type GiftAvailability, type GiftFields, type GiftPriority, type GiftRecipient, type GiftSort, type GiftState, type GiftsConfig,
} from './gifts.ts';
import {
  exportGiftsCsv, giftCsvColumns, giftCsvLabels, parseCsv, planCsvImport, suggestCsvMapping,
  type CsvMapping, type GiftCsvColumn, type ParsedCsv,
} from './giftsCsv.ts';
import type { Note } from './library.ts';
import { applyProduct, asOf, checkedStamp, pastedGift, refreshWait, storeFromURL, type UnfurlResult } from './unfurl.ts';

type Lookup = '' | 'loading' | 'ready' | 'manual';
type ItemForm = { note?: Note; fields: GiftFields; error: string; lookup?: Lookup; source?: string };
type ListForm = { mode: 'new' | 'edit' | 'duplicate'; original: string; name: string; date: string; budget: string; people: GiftRecipient[]; error: string };
type SettingsForm = { currency: string; tax: string; error: string };
type ExportForm = { scope: 'list' | 'all' };
type ImportForm = { list: string; fileName: string; parsed?: ParsedCsv; mapping: CsvMapping; busy: boolean; error: string };
type Item = { note: Note; fields: GiftFields; since: number };
type Pending = { id: string; store: string };

const same = (a: string, b: string) => a.toLowerCase() === b.toLowerCase();
const pasteKeys = () => /Mac|iPhone|iPad/.test(navigator.userAgent) ? '⌘V' : 'Ctrl+V';

function Icon({ name }: { name: 'plus' | 'more' | 'gift' | 'external' | 'link' | 'check' }) {
  const paths = {
    plus: 'M12 5v14 M5 12h14',
    more: 'M5 12h.01 M12 12h.01 M19 12h.01',
    gift: 'M20 12v9H4v-9 M2 7h20v5H2z M12 21V7 M12 7H7.5a2.5 2.5 0 1 1 0-5C11 2 12 7 12 7z M12 7h4.5a2.5 2.5 0 1 0 0-5C13 2 12 7 12 7z',
    external: 'M14 4h6v6 M10 14 20 4 M19 13v6a1 1 0 0 1-1 1H5a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1h6',
    link: 'M10 13a5 5 0 0 0 7.5.5l3-3a5 5 0 0 0-7-7l-1.7 1.7 M14 11a5 5 0 0 0-7.5-.5l-3 3a5 5 0 0 0 7 7l1.7-1.7',
    check: 'M20 6 9 17l-5-5',
  };
  return <svg className="ui-icon" aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={name === 'more' ? 3 : 1.75} strokeLinecap="round" strokeLinejoin="round"><path d={paths[name]} /></svg>;
}

/** The next step a card offers, worded for a wish list (Received) or a gift for someone (Given). */
function nextStep(fields: GiftFields): { state: GiftState; label: string } {
  const state = stateOf(fields.status);
  if (state === 'wanted') return { state: 'purchased', label: 'Mark purchased' };
  if (state === 'purchased') return { state: 'received', label: fields.recipient ? 'Mark given' : 'Mark received' };
  return { state: 'wanted', label: 'Move back to Wanted' };
}

/** A list's secondary actions behind one labeled ⋯ button. Arrow keys move, Escape closes and returns focus. */
function ListMenu({ items }: { items: { label: string; onSelect: () => void; disabled?: boolean; danger?: boolean }[] }) {
  const [open, setOpen] = useState(false);
  const wrap = useRef<HTMLDivElement>(null);
  const trigger = useRef<HTMLButtonElement>(null);
  useEffect(() => {
    if (!open) return;
    wrap.current?.querySelector<HTMLButtonElement>('[role="menuitem"]:not(:disabled)')?.focus();
    const close = (event: PointerEvent) => { if (!wrap.current?.contains(event.target as Node)) setOpen(false); };
    document.addEventListener('pointerdown', close);
    return () => document.removeEventListener('pointerdown', close);
  }, [open]);
  const onKey = (event: ReactKeyboardEvent) => {
    const all = [...(wrap.current?.querySelectorAll<HTMLButtonElement>('[role="menuitem"]:not(:disabled)') ?? [])];
    const at = all.indexOf(document.activeElement as HTMLButtonElement);
    if (event.key === 'Escape') { event.preventDefault(); event.stopPropagation(); setOpen(false); trigger.current?.focus(); }
    else if (event.key === 'ArrowDown') { event.preventDefault(); all[(at + 1) % all.length]?.focus(); }
    else if (event.key === 'ArrowUp') { event.preventDefault(); all[(at - 1 + all.length) % all.length]?.focus(); }
    else if (event.key === 'Home') { event.preventDefault(); all[0]?.focus(); }
    else if (event.key === 'End') { event.preventDefault(); all.at(-1)?.focus(); }
    else if (event.key === 'Tab') setOpen(false);
  };
  return <div className="gifts-menu" ref={wrap} onKeyDown={onKey}>
    <button ref={trigger} type="button" className="gifts-icon-button" aria-label="List options" title="List options" aria-haspopup="menu" aria-expanded={open} onClick={() => setOpen(value => !value)}>
      <Icon name="more" />
    </button>
    {open && <div className="gifts-menu-popover" role="menu" aria-label="List options">
      {items.map(item => <button key={item.label} type="button" role="menuitem" className={item.danger ? 'gifts-menu-danger' : undefined} disabled={item.disabled}
        onClick={() => { setOpen(false); item.onSelect(); }}>{item.label}</button>)}
    </div>}
  </div>;
}

function Dialog({ title, id, onClose, onSubmit, wide, busy, children }: { title: string; id: string; onClose: () => void; onSubmit: (event: FormEvent) => void; wide?: boolean; busy?: boolean; children: ReactNode }) {
  const card = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const opener = document.activeElement as HTMLElement | null;
    card.current?.querySelector<HTMLElement>('input:not([type="hidden"]), select, textarea, button')?.focus();
    return () => { if (opener?.isConnected) opener.focus(); };
  }, []);
  return <form className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby={id} onSubmit={onSubmit}
    onKeyDown={event => { if (event.key === 'Escape' && !busy) { event.stopPropagation(); onClose(); } }}
    onClick={event => { if (event.target === event.currentTarget && !busy) onClose(); }}>
    <div ref={card} className={`skill-name-card gifts-dialog${wide ? ' gifts-form' : ''}`}>
      <h2 id={id}>{title}</h2>
      {children}
    </div>
  </form>;
}

/**
 * The Gifts board: a wish list first, then gift planning. Each list holds items as product cards with a status of Wanted,
 * Purchased, or Received / Given. Paste a product link anywhere on the board to add it, filled in from the store.
 * Matches `GiftsBoard` on the Mac and iPhone. Item text is only ever rendered as React text, never as markdown or HTML.
 */
export function GiftsView({ notes, configID, saving, onSaveGift, onTrash, onSaveConfig, onUnfurl }: {
  notes: Note[];
  configID?: string;
  saving: boolean;
  onSaveGift: (note: Note | undefined, fields: GiftFields) => Promise<void>;
  onTrash: (notes: Note[]) => void;
  onSaveConfig: (config: GiftsConfig, note: Note | undefined) => Promise<void>;
  onUnfurl: (url: string) => Promise<UnfurlResult>;
}) {
  const [picked, setPicked] = useState('');
  const [filter, setFilter] = useState<GiftState | 'all'>('all');
  const [showPurchased, setShowPurchased] = useState(true);
  const [sort, setSort] = useState<GiftSort>('added');
  const [person, setPerson] = useState<string>();
  const [itemForm, setItemForm] = useState<ItemForm | null>(null);
  const [listForm, setListForm] = useState<ListForm | null>(null);
  const [removing, setRemoving] = useState<string | null>(null);
  const [settingsForm, setSettingsForm] = useState<SettingsForm | null>(null);
  const [exportForm, setExportForm] = useState<ExportForm | null>(null);
  const [importForm, setImportForm] = useState<ImportForm | null>(null);
  const [pending, setPending] = useState<Pending[]>([]);
  const [notice, setNotice] = useState('');

  const configNote = useMemo(() => {
    const configs = notes.filter(note => !note.partial && isConfigNote(note));
    return configs.find(note => note.id === configID) ?? [...configs].sort((a, b) => a.id.localeCompare(b.id))[0];
  }, [notes, configID]);
  const items = useMemo<Item[]>(() => notes.filter(note => !isConfigNote(note)).map(note => {
    const fields = readGift(note.body);
    return { note, fields, since: addedTime(fields, Math.floor(note.modified / 1000)) };
  }), [notes]);
  const fields = useMemo(() => items.map(item => item.fields), [items]);
  const config = useMemo(() => migrateConfig(configNote ? readConfig(configNote.body) : freshConfig(), fields), [configNote, fields]);
  const lists = useMemo(() => listNames(config, fields), [config, fields]);
  const current = lists.find(name => same(name, picked)) ?? lists[0] ?? defaultListName;
  const list = config.lists.find(item => same(item.name, current));
  const onList = useMemo(() => items.filter(item => same(item.fields.occasion, current)), [items, current]);
  const people = useMemo(() => recipientsFor(config, current, fields), [config, current, fields]);
  const counts = useMemo(() => stateCounts(onList), [onList]);
  const shown = useMemo(() => sortGifts(filterGifts(onList, { state: filter, showPurchased, person }), sort), [onList, filter, showPurchased, person, sort]);
  const totals = useMemo(() => listTotals(config, current, fields), [config, current, fields]);
  const money = (amount: number) => formatMoney(amount, config.currency);
  const loading = notes.some(note => note.partial);
  const dialogOpen = !!(itemForm || listForm || removing || settingsForm || exportForm || importForm);

  const saveConfig = (next: GiftsConfig) => onSaveConfig(next, configNote);
  const pickList = (name: string) => { setPicked(name); setPerson(undefined); setFilter('all'); };
  const create = (draft: GiftFields) => onSaveGift(undefined, { ...draft, added: draft.added || checkedStamp(new Date()) });
  const openNew = () => setItemForm({ fields: { ...emptyGift(current, person ?? ''), currency: config.currency }, error: '' });

  const addFromLink = async (url: string) => {
    const id = crypto.randomUUID();
    const store = storeFromURL(url);
    const target = current;
    setPending(rows => [...rows, { id, store }]);
    setNotice(`Adding an item from ${store}…`);
    if (filter !== 'all' && filter !== 'wanted') setFilter('all');
    try {
      const result = await onUnfurl(url);
      const item = pastedGift(url, target, config.currency, result, new Date());
      await onSaveGift(undefined, item);
      setNotice(result.state === 'ready'
        ? `Added ${item.title} to ${target}.`
        : `Added ${item.title} to ${target}. ${item.store || 'This store'} doesn't share details, so open the item to add its price.`);
    } finally {
      setPending(rows => rows.filter(row => row.id !== id));
    }
  };
  const addRef = useRef(addFromLink);
  addRef.current = addFromLink;
  const blocked = useRef(false);
  blocked.current = dialogOpen;

  useEffect(() => {
    const onPaste = (event: globalThis.ClipboardEvent) => {
      if (blocked.current) return;
      const target = event.target instanceof Element ? event.target : null;
      if (target?.closest('input, textarea, select, [contenteditable="true"], [role="dialog"]')) return;
      const url = linkFromPaste(event.clipboardData?.getData('text') ?? '');
      if (!url) return;
      event.preventDefault();
      void addRef.current(url);
    };
    document.addEventListener('paste', onPaste);
    return () => document.removeEventListener('paste', onPaste);
  }, []);

  const pasteFromClipboard = async () => {
    try {
      const url = linkFromPaste(await navigator.clipboard.readText());
      if (url) await addFromLink(url);
      else setNotice('There is no link on the clipboard. Copy a product link, then paste it here.');
    } catch {
      setNotice(`Press ${pasteKeys()} to paste a product link here.`);
    }
  };

  const setState = (item: Item, state: GiftState) => {
    const status = statusFor(state, item.fields.status);
    if (status !== item.fields.status) void onSaveGift(item.note, { ...item.fields, status });
  };

  const submitItem = async (event: FormEvent) => {
    event.preventDefault();
    if (!itemForm) return;
    const draft = itemForm.fields;
    if (!cleanLine(draft.title, giftLimits.title)) { setItemForm({ ...itemForm, error: 'Enter what the item is.' }); return; }
    if (draft.price.trim() && !cleanMoney(draft.price)) { setItemForm({ ...itemForm, error: 'Enter the price as a number, like 24.99.' }); return; }
    if (draft.url.trim() && !cleanURL(draft.url)) { setItemForm({ ...itemForm, error: 'Links must start with http:// or https://.' }); return; }
    if (itemForm.note) await onSaveGift(itemForm.note, draft);
    else await create(draft);
    setItemForm(null);
  };

  /** Fills the open form from the product page. The answer lands on whatever the form holds by then, so typing meanwhile is kept. */
  const lookUp = async (url: string) => {
    if (!cleanURL(url)) return;
    setItemForm(form => form && { ...form, lookup: 'loading', error: '' });
    const result = await onUnfurl(url);
    setItemForm(form => form && {
      ...form,
      fields: applyProduct(form.fields, result, new Date()),
      lookup: result.state,
      source: result.state === 'ready' ? result.product.store : result.store,
    });
  };

  const pasteLink = (event: ClipboardEvent<HTMLInputElement>) => {
    const pasted = linkFromPaste(event.clipboardData.getData('text'));
    if (!pasted || !itemForm) return;
    event.preventDefault();
    setItemForm({ ...itemForm, fields: { ...itemForm.fields, url: pasted }, error: '' });
    void lookUp(pasted);
  };

  const submitList = async (event: FormEvent) => {
    event.preventDefault();
    if (!listForm) return;
    const name = cleanName(listForm.name);
    if (!name) { setListForm({ ...listForm, error: 'Enter a name for the list.' }); return; }
    if (listForm.budget.trim() && !cleanMoney(listForm.budget)) { setListForm({ ...listForm, error: 'Enter the budget as a number, like 150.' }); return; }
    if (listForm.people.some(row => row.budget.trim() && !cleanMoney(row.budget))) { setListForm({ ...listForm, error: 'Enter each budget as a number, like 50.' }); return; }
    const taken = lists.some(item => same(item, name) && !(listForm.mode === 'edit' && same(item, listForm.original)));
    if (taken && listForm.mode !== 'duplicate') { setListForm({ ...listForm, error: `There's already a list called ${name}.` }); return; }
    let next: GiftsConfig;
    if (listForm.mode === 'new') next = withListDetails(withList(config, name), name, { name, date: listForm.date, budget: listForm.budget });
    else if (listForm.mode === 'duplicate') next = duplicateList(config, listForm.original, name);
    else {
      next = withListDetails(config, listForm.original, { name, date: listForm.date, budget: listForm.budget });
      const rows = listForm.people.map(row => ({ name: cleanName(row.name), budget: cleanMoney(row.budget) })).filter(row => row.name);
      const unique = rows.filter((row, index) => rows.findIndex(other => same(other.name, row.name)) === index);
      next = { ...next, lists: next.lists.map(item => same(item.name, name) ? { ...item, recipients: unique } : item) };
    }
    await saveConfig(next);
    if (listForm.mode === 'edit' && name !== listForm.original) {
      for (const item of items.filter(row => same(row.fields.occasion, listForm.original))) await onSaveGift(item.note, { ...item.fields, occasion: name });
    }
    pickList(name);
    setListForm(null);
  };

  const removeList = async () => {
    if (!removing) return;
    const doomed = items.filter(item => same(item.fields.occasion, removing));
    if (doomed.length) onTrash(doomed.map(item => item.note));
    await saveConfig(withoutList(config, removing));
    setNotice(`Deleted ${removing}${doomed.length ? ` and moved ${doomed.length} ${doomed.length === 1 ? 'item' : 'items'} to the Trash` : ''}.`);
    setRemoving(null);
    pickList('');
  };

  const submitSettings = async (event: FormEvent) => {
    event.preventDefault();
    if (!settingsForm) return;
    if (settingsForm.tax.trim() && !cleanTax(settingsForm.tax)) { setSettingsForm({ ...settingsForm, error: 'Enter a rate below 100, like 7.25.' }); return; }
    await saveConfig({ ...config, currency: cleanCurrency(settingsForm.currency), tax: settingsForm.tax });
    setSettingsForm(null);
  };

  const downloadCsv = (event: FormEvent) => {
    event.preventDefault();
    if (!exportForm) return;
    const scope = exportForm.scope === 'list' ? current : undefined;
    const csv = exportGiftsCsv(fields, scope);
    const slug = (scope ?? 'all').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'gifts';
    const url = URL.createObjectURL(new Blob([csv], { type: 'text/csv;charset=utf-8' }));
    const link = document.createElement('a');
    link.href = url;
    link.download = `gifts-${slug}.csv`;
    document.body.appendChild(link);
    link.click();
    link.remove();
    URL.revokeObjectURL(url);
    setExportForm(null);
  };

  const pickCsvFile = async (event: ChangeEvent<HTMLInputElement>) => {
    const file = event.target.files?.[0];
    if (!file || !importForm) return;
    try {
      const parsed = parseCsv(await file.text());
      const mapping = parsed.headers.length ? suggestCsvMapping(parsed.headers) : {};
      setImportForm({ ...importForm, fileName: file.name, parsed, mapping, error: '' });
    } catch {
      setImportForm({ ...importForm, fileName: file.name, parsed: undefined, mapping: {}, error: 'Could not read that file.' });
    }
  };

  const importPlan = useMemo(
    () => importForm?.parsed ? planCsvImport(importForm.parsed, importForm.mapping, importForm.list, config.currency) : undefined,
    [importForm, config.currency],
  );

  const submitImport = async (event: FormEvent) => {
    event.preventDefault();
    if (!importForm || !importPlan || !importPlan.ready.length) return;
    setImportForm({ ...importForm, busy: true, error: '' });
    try {
      for (const item of importPlan.ready) await create(item);
      setImportForm(null);
    } catch {
      setImportForm(form => form && { ...form, busy: false, error: 'Could not import every item.' });
    }
  };

  const setMappingColumn = (col: GiftCsvColumn, value: string) => {
    setImportForm(form => {
      if (!form) return form;
      const next: CsvMapping = { ...form.mapping };
      if (value === '') delete next[col];
      else next[col] = Number(value);
      return { ...form, mapping: next };
    });
  };

  const editList = () => setListForm({ mode: 'edit', original: current, name: current, date: list?.date ?? '', budget: list?.budget ?? '', people: (list?.recipients ?? []).map(row => ({ ...row })), error: '' });
  const menu = [
    { label: 'Edit list…', onSelect: editList },
    { label: 'Duplicate list…', onSelect: () => setListForm({ mode: 'duplicate', original: current, name: nextListName(current), date: '', budget: '', people: [], error: '' }) },
    { label: 'Tax and currency…', onSelect: () => setSettingsForm({ currency: config.currency, tax: config.tax, error: '' }) },
    { label: 'Import CSV…', onSelect: () => setImportForm({ list: current, fileName: '', mapping: {}, busy: false, error: '' }), disabled: saving },
    { label: 'Export CSV…', onSelect: () => setExportForm({ scope: onList.length ? 'list' : 'all' }), disabled: !items.length },
    { label: 'Delete list…', onSelect: () => setRemoving(current), danger: true },
  ];

  const dateLabel = list?.date ? new Date(`${list.date}T12:00:00`).toLocaleDateString(undefined, { month: 'long', day: 'numeric', year: 'numeric' }) : '';
  const over = totals.budget > 0 && totals.spent > totals.budget;
  const meter = totals.budget > 0 ? Math.min(100, Math.round((totals.spent / totals.budget) * 100)) : 0;
  const stateFilters: { value: GiftState | 'all'; label: string; count: number }[] = [
    { value: 'all', label: 'All', count: onList.length },
    ...giftStates.map(item => ({ value: item.state, label: item.label, count: counts[item.state] })),
  ];

  return <section className="gifts" aria-label="Gifts">
    <header className="gifts-head">
      <div className="gifts-title">
        <label className="gifts-list-pick">
          <span className="sr-only">List</span>
          <select aria-label="List" value={current} onChange={event => pickList(event.target.value)}>
            {lists.map(name => <option key={name} value={name}>{name}</option>)}
          </select>
        </label>
        <p className="gifts-sub">
          <span>{onList.length} {onList.length === 1 ? 'item' : 'items'}</span>
          {dateLabel && <span>{dateLabel}</span>}
          {loading && <span>Loading…</span>}
        </p>
      </div>
      <div className="gifts-head-actions">
        <button type="button" className="btn-subtle" title="Start another list, like Mom or Wedding registry" onClick={() => setListForm({ mode: 'new', original: '', name: '', date: '', budget: '', people: [], error: '' })}>
          <Icon name="plus" />New list
        </button>
        <ListMenu items={menu} />
        <button type="button" className="btn-primary-soft gifts-add" disabled={saving} onClick={openNew}><Icon name="plus" />Add item</button>
      </div>
    </header>

    {totals.budget > 0 && <div className="gifts-budget">
      <div className="gifts-budget-text">
        <strong className={over ? 'gifts-over' : undefined}>{money(totals.spent)} spent of {money(totals.budget)}</strong>
        {totals.planned > 0 && <span>{money(totals.planned)} still wanted</span>}
        {config.tax && <span>Includes {config.tax}% tax</span>}
        {totals.otherCurrency > 0 && <span>{totals.otherCurrency} in another currency not counted</span>}
      </div>
      <div className="gifts-meter" role="meter" aria-label="Spent of budget" aria-valuemin={0} aria-valuemax={totals.budget} aria-valuenow={Math.min(totals.spent, totals.budget)} aria-valuetext={`${money(totals.spent)} spent of ${money(totals.budget)}`}>
        <span className={over ? 'gifts-meter-fill gifts-meter-over' : 'gifts-meter-fill'} style={{ width: `${meter}%` }} />
      </div>
    </div>}

    {onList.length > 0 && <div className="gifts-toolbar">
      <div className="gifts-segments" role="group" aria-label="Show items">
        {stateFilters.map(item => <button key={item.value} type="button" aria-pressed={filter === item.value} onClick={() => setFilter(item.value)}>
          {item.label}{' '}<span className="gifts-segment-count">{item.count}</span>
        </button>)}
      </div>
      <div className="gifts-controls">
        {people.length > 0 && <label className="gifts-control">
          <span>For</span>
          <select aria-label="For" value={person ?? ''} onChange={event => setPerson(event.target.value || undefined)}>
            <option value="">Everyone</option>
            {people.map(row => <option key={row.name} value={row.name}>{row.name}</option>)}
          </select>
        </label>}
        <label className="gifts-control">
          <span>Sort</span>
          <select aria-label="Sort" value={sort} onChange={event => setSort(event.target.value as GiftSort)}>
            {giftSorts.map(item => <option key={item.sort} value={item.sort}>{item.label}</option>)}
          </select>
        </label>
        {filter === 'all' && <label className="gifts-switch">
          <input type="checkbox" role="switch" checked={showPurchased} onChange={event => setShowPurchased(event.target.checked)} />
          <span>Show purchased</span>
        </label>}
      </div>
    </div>}

    <p className="gifts-notice" role="status" aria-live="polite">{notice}</p>

    {onList.length === 0 && pending.length === 0
      ? <div className="gifts-empty-state">
        <span className="gifts-empty-icon"><Icon name="gift" /></span>
        <h3>Nothing on {current} yet</h3>
        <p>Keep everything you want from any store in one place, with its picture, price, and whether it's in stock.</p>
        <div className="gifts-paste-zone">
          <Icon name="link" />
          <span>Copy a product link, then press <kbd>{pasteKeys()}</kbd> anywhere here to add it, filled in.</span>
        </div>
        <div className="gifts-empty-actions">
          <button type="button" className="btn-subtle" onClick={() => { void pasteFromClipboard(); }}><Icon name="link" />Paste link</button>
        </div>
      </div>
      : <>
        <p className="gifts-paste-hint">Paste a product link anywhere on this list to add it.</p>
        {shown.length === 0 && pending.length === 0
          ? <div className="gifts-none">
            <p>No items match these filters.</p>
            <button type="button" className="btn-subtle" onClick={() => { setFilter('all'); setShowPurchased(true); setPerson(undefined); }}>Show every item</button>
          </div>
          : <ul className="gifts-grid" aria-label={`Items on ${current}`}>
            {pending.map(row => <li key={row.id} className="gifts-card gifts-card-pending" aria-busy="true">
              <div className="gifts-card-media"><Icon name="gift" /></div>
              <div className="gifts-card-body"><span className="gifts-card-title">Adding from {row.store}…</span></div>
            </li>)}
            {shown.map(item => {
              const state = stateOf(item.fields.status);
              const step = nextStep(item.fields);
              const quantity = item.fields.quantity ?? 1;
              return <li key={item.note.id} className="gifts-card" data-state={state}>
                <button type="button" className="gifts-card-open" onClick={() => setItemForm({ note: item.note, fields: item.fields, error: '' })}>
                  <span className="gifts-card-media">
                    {item.fields.image ? <img src={item.fields.image} alt="" /> : <Icon name="gift" />}
                    {item.fields.priority === 'must' && <span className="gifts-badge">Must have</span>}
                  </span>
                  <span className="gifts-card-body">
                    <span className="gifts-card-title">{item.fields.title}</span>
                    {(item.fields.store || item.fields.recipient) && <span className="gifts-card-store">
                      {[item.fields.store, item.fields.recipient && `For ${item.fields.recipient}`].filter(Boolean).join(' · ')}
                    </span>}
                    <span className="gifts-card-price">
                      {item.fields.price
                        ? <strong className={item.fields.currency === config.currency ? undefined : 'gifts-muted'}>{formatMoney(cents(item.fields.price), item.fields.currency)}</strong>
                        : <span className="gifts-muted">No price yet</span>}
                      {quantity > 1 && <span className="gifts-qty">Qty {quantity}</span>}
                    </span>
                    {(item.fields.availability || item.fields.checkedAt) && <span className="gifts-card-facts">
                      {item.fields.availability && <span className={`gifts-stock gifts-stock-${item.fields.availability}`}>{availabilityLabel(item.fields.availability)}</span>}
                      {item.fields.checkedAt && <span>{asOf(item.fields.checkedAt)}</span>}
                    </span>}
                  </span>
                </button>
                <div className="gifts-card-foot">
                  <span className={`gifts-state gifts-state-${state}`}>{stateLabel(state)}</span>
                  <button type="button" className="gifts-step" aria-label={`${step.label}: ${item.fields.title}`} title={step.label} onClick={() => setState(item, step.state)}>{step.label}</button>
                  {item.fields.url && <a className="gifts-view" href={item.fields.url} target="_blank" rel="noopener noreferrer nofollow" title={`Open ${item.fields.store || 'the store'} in a new tab`} aria-label={`View ${item.fields.title} at ${item.fields.store || 'the store'}, opens in a new tab`}>
                    View<Icon name="external" />
                  </a>}
                </div>
              </li>;
            })}
          </ul>}
      </>}

    {itemForm && <Dialog title={itemForm.note ? 'Edit item' : 'Add item'} id="gift-form-title" wide onClose={() => setItemForm(null)} onSubmit={event => { void submitItem(event); }}>
      <div className="gifts-link-row">
        <label>Link<input aria-label="Link" type="url" value={itemForm.fields.url} maxLength={giftLimits.url} placeholder="Paste a product link to fill in the rest" onPaste={pasteLink} onChange={event => setItemForm({ ...itemForm, fields: { ...itemForm.fields, url: event.target.value }, error: '', lookup: '' })} /></label>
        <button type="button" className="btn-subtle" disabled={!cleanURL(itemForm.fields.url) || itemForm.lookup === 'loading'} onClick={() => { void lookUp(itemForm.fields.url); }}>Fill in</button>
      </div>
      {itemForm.lookup && <p className="gifts-lookup" role="status">
        {itemForm.lookup === 'loading' ? 'Looking up the product…'
          : itemForm.lookup === 'ready' ? `Filled in from ${itemForm.source || 'the store'}. Check the details before saving.`
          : `${itemForm.source || 'This store'} doesn't share product details, so enter them below.`}
      </p>}
      {itemForm.fields.image && <img className="gifts-thumb-large" src={itemForm.fields.image} alt="" width={120} height={120} />}
      <label>Item<input aria-label="Item" value={itemForm.fields.title} maxLength={giftLimits.title} placeholder="Wool scarf" onChange={event => setItemForm({ ...itemForm, fields: { ...itemForm.fields, title: event.target.value }, error: '' })} /></label>
      <div className="gifts-form-row">
        <label>Price<input aria-label="Price" inputMode="decimal" value={itemForm.fields.price} placeholder="24.99" onChange={event => setItemForm({ ...itemForm, fields: { ...itemForm.fields, price: event.target.value }, error: '' })} /></label>
        <label>Currency<select aria-label="Currency" value={itemForm.fields.currency} onChange={event => setItemForm({ ...itemForm, fields: { ...itemForm.fields, currency: event.target.value } })}>
          {giftCurrencies.map(code => <option key={code} value={code}>{code}</option>)}
        </select></label>
      </div>
      <div className="gifts-form-row gifts-form-row-even">
        <label>Store<input aria-label="Store" value={itemForm.fields.store} maxLength={giftLimits.store} placeholder="Wool & Co" onChange={event => setItemForm({ ...itemForm, fields: { ...itemForm.fields, store: event.target.value } })} /></label>
        <label>Quantity<input aria-label="Quantity" type="number" min={1} max={maxQuantity} step={1} value={itemForm.fields.quantity ?? 1} onChange={event => setItemForm({ ...itemForm, fields: { ...itemForm.fields, quantity: Math.max(1, Math.min(maxQuantity, Math.round(Number(event.target.value) || 1))) } })} /></label>
      </div>
      <fieldset className="gifts-choice">
        <legend>Priority</legend>
        {giftPriorities.map(item => <label key={item.priority}>
          <input type="radio" name="gift-priority" checked={(itemForm.fields.priority ?? 'nice') === item.priority} onChange={() => setItemForm({ ...itemForm, fields: { ...itemForm.fields, priority: item.priority as GiftPriority } })} />
          <span>{item.label}</span>
        </label>)}
      </fieldset>
      <fieldset className="gifts-choice">
        <legend>Status</legend>
        {giftStates.map(item => <label key={item.state}>
          <input type="radio" name="gift-state" checked={stateOf(itemForm.fields.status) === item.state} onChange={() => setItemForm({ ...itemForm, fields: { ...itemForm.fields, status: statusFor(item.state, itemForm.fields.status) } })} />
          <span>{item.label}</span>
        </label>)}
      </fieldset>
      <div className="gifts-form-row gifts-form-row-even">
        <label>List<select aria-label="Item list" value={itemForm.fields.occasion} onChange={event => setItemForm({ ...itemForm, fields: { ...itemForm.fields, occasion: event.target.value } })}>
          {(lists.some(name => same(name, itemForm.fields.occasion)) ? lists : [...lists, itemForm.fields.occasion]).map(name => <option key={name} value={name}>{name}</option>)}
        </select></label>
        <label>For (optional)<input aria-label="For" list="gift-people" value={itemForm.fields.recipient} maxLength={giftLimits.name} placeholder="Me" onChange={event => setItemForm({ ...itemForm, fields: { ...itemForm.fields, recipient: event.target.value } })} /></label>
      </div>
      <datalist id="gift-people">{people.map(row => <option key={row.name} value={row.name} />)}</datalist>
      <label>Availability<select aria-label="Availability" value={itemForm.fields.availability ?? ''} onChange={event => setItemForm({ ...itemForm, fields: { ...itemForm.fields, availability: event.target.value as GiftAvailability } })}>
        {giftAvailabilities.map(item => <option key={item.availability} value={item.availability}>{item.label}</option>)}
      </select></label>
      {itemForm.fields.checkedAt && <p className="gifts-asof">
        <span>Price and availability {asOf(itemForm.fields.checkedAt)}</span>
        {refreshWait(itemForm.fields, Date.now()) !== Number.POSITIVE_INFINITY && <button type="button" className="btn-subtle" disabled={itemForm.lookup === 'loading' || refreshWait(itemForm.fields, Date.now()) > 0} title={refreshWait(itemForm.fields, Date.now()) > 0 ? 'Checked in the last 15 minutes' : 'Read the product page again'} onClick={() => { void lookUp(itemForm.fields.url); }}>Refresh</button>}
      </p>}
      <label>Notes<textarea aria-label="Notes" value={itemForm.fields.notes} maxLength={giftLimits.notes} rows={3} placeholder="Size, color, or anything else worth remembering" onChange={event => setItemForm({ ...itemForm, fields: { ...itemForm.fields, notes: event.target.value } })} /></label>
      <details className="gifts-details">
        <summary>Gift details</summary>
        <p>For a gift you're giving: whether it's wrapped and where it's hidden.</p>
        {stateOf(itemForm.fields.status) === 'purchased' && <label className="gifts-check">
          <input type="checkbox" checked={isWrapped(itemForm.fields.status)} onChange={event => setItemForm({ ...itemForm, fields: { ...itemForm.fields, status: withWrapped(itemForm.fields.status, event.target.checked) } })} />
          <span>Wrapped</span>
        </label>}
        <label>Hidden where<input aria-label="Hidden where" value={itemForm.fields.hiddenWhere} maxLength={giftLimits.hiddenWhere} placeholder="Hall closet, top shelf" onChange={event => setItemForm({ ...itemForm, fields: { ...itemForm.fields, hiddenWhere: event.target.value } })} /></label>
      </details>
      {itemForm.error && <p className="skill-name-error" role="alert">{itemForm.error}</p>}
      <div className="skill-name-actions">
        {itemForm.note && <button type="button" className="btn-ghost gifts-trash" onClick={() => { onTrash([itemForm.note!]); setItemForm(null); }}>Move to Trash</button>}
        <button type="button" className="btn-ghost" onClick={() => setItemForm(null)}>Cancel</button>
        <button type="submit" className="btn-primary-soft gifts-add" disabled={saving || !itemForm.fields.title.trim()}>Save item</button>
      </div>
    </Dialog>}

    {listForm && <Dialog title={listForm.mode === 'new' ? 'New list' : listForm.mode === 'edit' ? 'Edit list' : 'Duplicate list'} id="gift-list-title" wide={listForm.mode === 'edit'} onClose={() => setListForm(null)} onSubmit={event => { void submitList(event); }}>
      {listForm.mode === 'duplicate' && <p>Copies the people and budgets from {listForm.original}. Its items stay where they are.</p>}
      <label>Name<input aria-label="List name" value={listForm.name} maxLength={giftLimits.name} placeholder="Mom, Wedding registry, or Birthday – Sam" onChange={event => setListForm({ ...listForm, name: event.target.value, error: '' })} /></label>
      {listForm.mode !== 'duplicate' && <div className="gifts-form-row gifts-form-row-even">
        <label>Date (optional)<input aria-label="List date" type="date" value={cleanDate(listForm.date)} onChange={event => setListForm({ ...listForm, date: event.target.value })} /></label>
        <label>Budget (optional)<input aria-label="List budget" inputMode="decimal" value={listForm.budget} placeholder="200" onChange={event => setListForm({ ...listForm, budget: event.target.value, error: '' })} /></label>
      </div>}
      {listForm.mode === 'edit' && <fieldset className="gifts-people">
        <legend>People and their budgets</legend>
        {!listForm.people.length && <p>No one yet. Add people to give each a budget.</p>}
        {listForm.people.map((row, index) => <div key={index} className="gifts-person-row">
          <input aria-label={`Person ${index + 1} name`} value={row.name} maxLength={giftLimits.name} placeholder="Name" onChange={event => setListForm({ ...listForm, people: listForm.people.map((item, at) => at === index ? { ...item, name: event.target.value } : item), error: '' })} />
          <input aria-label={`Person ${index + 1} budget`} inputMode="decimal" value={row.budget} placeholder="Budget" onChange={event => setListForm({ ...listForm, people: listForm.people.map((item, at) => at === index ? { ...item, budget: event.target.value } : item), error: '' })} />
          <button type="button" className="btn-ghost" aria-label={`Remove ${row.name || `person ${index + 1}`}`} title="Remove" onClick={() => setListForm({ ...listForm, people: listForm.people.filter((_, at) => at !== index) })}>Remove</button>
        </div>)}
        <button type="button" className="btn-subtle" onClick={() => setListForm({ ...listForm, people: [...listForm.people, { name: '', budget: '' }] })}><Icon name="plus" />Add person</button>
      </fieldset>}
      {listForm.error && <p className="skill-name-error" role="alert">{listForm.error}</p>}
      <div className="skill-name-actions">
        <button type="button" className="btn-ghost" onClick={() => setListForm(null)}>Cancel</button>
        <button type="submit" className="btn-primary-soft gifts-add" disabled={saving || !listForm.name.trim()}>{listForm.mode === 'new' ? 'Create list' : listForm.mode === 'edit' ? 'Save list' : 'Duplicate'}</button>
      </div>
    </Dialog>}

    {removing && <Dialog title="Delete list" id="gift-remove-title" onClose={() => setRemoving(null)} onSubmit={event => { event.preventDefault(); void removeList(); }}>
      <p>{(() => {
        const count = items.filter(item => same(item.fields.occasion, removing)).length;
        return count ? `Delete ${removing}? Its ${count} ${count === 1 ? 'item moves' : 'items move'} to the Trash.` : `Delete ${removing}? It has no items.`;
      })()}</p>
      <div className="skill-name-actions">
        <button type="button" className="btn-ghost" onClick={() => setRemoving(null)}>Cancel</button>
        <button type="submit" className="btn-primary-soft gifts-danger">Delete list</button>
      </div>
    </Dialog>}

    {settingsForm && <Dialog title="Tax and currency" id="gift-settings-title" onClose={() => setSettingsForm(null)} onSubmit={event => { void submitSettings(event); }}>
      <label>Currency<select aria-label="Board currency" value={settingsForm.currency} onChange={event => setSettingsForm({ ...settingsForm, currency: event.target.value })}>
        {giftCurrencies.map(code => <option key={code} value={code}>{code}</option>)}
      </select></label>
      <label>Sales tax %<input aria-label="Sales tax" inputMode="decimal" value={settingsForm.tax} placeholder="Optional, like 7.25" onChange={event => setSettingsForm({ ...settingsForm, tax: event.target.value, error: '' })} /></label>
      {settingsForm.error && <p className="skill-name-error" role="alert">{settingsForm.error}</p>}
      <div className="skill-name-actions">
        <button type="button" className="btn-ghost" onClick={() => setSettingsForm(null)}>Cancel</button>
        <button type="submit" className="btn-primary-soft gifts-add" disabled={saving}>Save</button>
      </div>
    </Dialog>}

    {exportForm && <Dialog title="Export CSV" id="gift-export-title" onClose={() => setExportForm(null)} onSubmit={downloadCsv}>
      <label>Export<select aria-label="Export scope" value={exportForm.scope} onChange={event => setExportForm({ scope: event.target.value as 'list' | 'all' })}>
        <option value="list">{current} ({onList.length})</option>
        <option value="all">Every list ({items.length})</option>
      </select></label>
      <div className="skill-name-actions">
        <button type="button" className="btn-ghost" onClick={() => setExportForm(null)}>Cancel</button>
        <button type="submit" className="btn-primary-soft gifts-add">Download CSV</button>
      </div>
    </Dialog>}

    {importForm && <Dialog title="Import CSV" id="gift-import-title" wide busy={importForm.busy} onClose={() => setImportForm(null)} onSubmit={event => { void submitImport(event); }}>
      <label>Import into list<select aria-label="Import list" value={importForm.list} onChange={event => setImportForm({ ...importForm, list: event.target.value })}>
        {lists.map(name => <option key={name} value={name}>{name}</option>)}
      </select></label>
      <p>Rows with their own list or occasion column keep it.</p>
      <label>CSV file<input aria-label="CSV file" type="file" accept=".csv,text/csv" onChange={event => { void pickCsvFile(event); }} /></label>
      {importForm.error && <p className="skill-name-error" role="alert">{importForm.error}</p>}
      {importPlan?.fileError && <p className="skill-name-error" role="alert">{importPlan.fileError}</p>}
      {importForm.parsed && !importForm.parsed.fileError && <>
        <fieldset className="gifts-csv-map">
          <legend>Column mapping</legend>
          {giftCsvColumns.map(col => <label key={col}>
            <span>{giftCsvLabels[col]}</span>
            <select aria-label={`Map ${col}`} value={importForm.mapping[col] === undefined ? '' : String(importForm.mapping[col])} onChange={event => setMappingColumn(col, event.target.value)}>
              <option value="">(Skip)</option>
              {importForm.parsed!.headers.map((header, idx) => <option key={idx} value={String(idx)}>{header || `Column ${idx + 1}`}</option>)}
            </select>
          </label>)}
        </fieldset>
        <div className="gifts-csv-preview" aria-label="CSV preview">
          <table>
            <thead><tr>{importForm.parsed.headers.map((header, idx) => <th key={idx}>{header || `Column ${idx + 1}`}</th>)}</tr></thead>
            <tbody>{importForm.parsed.rows.slice(0, 3).map(row => <tr key={row.line}>{importForm.parsed!.headers.map((_, idx) => <td key={idx}>{row.cells[idx] ?? ''}</td>)}</tr>)}</tbody>
          </table>
        </div>
        {importPlan && <div className="gifts-csv-summary" role="status">
          <strong>{importPlan.ready.length} {importPlan.ready.length === 1 ? 'item' : 'items'} ready to import</strong>
          {importPlan.skipped.length > 0 && <ul className="gifts-csv-skipped">
            {importPlan.skipped.slice(0, 10).map((item, idx) => <li key={idx}>Row {item.line}: {item.reason}</li>)}
            {importPlan.skipped.length > 10 && <li>…and {importPlan.skipped.length - 10} more skipped</li>}
          </ul>}
        </div>}
      </>}
      <div className="skill-name-actions">
        <button type="button" className="btn-ghost" disabled={importForm.busy} onClick={() => setImportForm(null)}>Cancel</button>
        <button type="submit" className="btn-primary-soft gifts-add" disabled={saving || importForm.busy || !importPlan || !importPlan.ready.length}>
          {importForm.busy ? 'Importing…' : `Import ${importPlan?.ready.length ?? 0}`}
        </button>
      </div>
    </Dialog>}
  </section>;
}
