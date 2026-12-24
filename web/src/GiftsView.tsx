import { useMemo, useState, type ChangeEvent, type ClipboardEvent, type FormEvent } from 'react';
import {
  availabilityLabel, cents, cleanLine, cleanMoney, cleanName, cleanTax, cleanURL, copyOccasion, emptyGift, formatMoney, freshConfig, giftAvailabilities, giftCurrencies,
  giftLimits, giftStatuses, isConfigNote, nextOccasionName, nextStatus, occasionNames, occasionTotals, readConfig, readGift, statusLabel, withOccasion, withoutRecipient,
  withRecipient, type GiftAvailability, type GiftFields, type GiftStatus, type GiftsConfig,
} from './gifts.ts';
import {
  exportGiftsCsv, giftCsvColumns, giftCsvLabels, parseCsv, planCsvImport, suggestCsvMapping,
  type CsvMapping, type GiftCsvColumn, type ParsedCsv,
} from './giftsCsv.ts';
import type { Note } from './library.ts';
import { applyProduct, asOf, refreshWait, type UnfurlResult } from './unfurl.ts';

type Lookup = '' | 'loading' | 'ready' | 'manual';
type GiftForm = { note?: Note; fields: GiftFields; error: string; lookup?: Lookup; source?: string };
type OccasionForm = { copyFrom?: string; name: string; error: string };
type RecipientForm = { original?: string; name: string; budget: string; error: string };
type SettingsForm = { currency: string; tax: string; error: string };
type ExportForm = { scope: 'occasion' | 'all' };
type ImportForm = { occasion: string; fileName: string; parsed?: ParsedCsv; mapping: CsvMapping; busy: boolean; error: string };

const same = (a: string, b: string) => a.toLowerCase() === b.toLowerCase();
const thisYear = () => new Date().getFullYear();

/**
 * The Gifts board: an occasion, its recipients with budget against spent, and the gift pipeline from Idea to Given.
 * Matches `GiftsBoard` on the Mac and iPhone. Gift text is only ever rendered as React text, never as markdown or HTML.
 */
export function GiftsView({ notes, configID, saving, onSaveGift, onTrash, onSaveConfig, onUnfurl }: {
  notes: Note[];
  configID?: string;
  saving: boolean;
  onSaveGift: (note: Note | undefined, fields: GiftFields) => Promise<void>;
  onTrash: (note: Note) => void;
  onSaveConfig: (config: GiftsConfig, note: Note | undefined) => Promise<void>;
  onUnfurl: (url: string) => Promise<UnfurlResult>;
}) {
  const [picked, setPicked] = useState('');
  const [recipient, setRecipient] = useState<string>();
  const [giftForm, setGiftForm] = useState<GiftForm | null>(null);
  const [occasionForm, setOccasionForm] = useState<OccasionForm | null>(null);
  const [recipientForm, setRecipientForm] = useState<RecipientForm | null>(null);
  const [settingsForm, setSettingsForm] = useState<SettingsForm | null>(null);
  const [exportForm, setExportForm] = useState<ExportForm | null>(null);
  const [importForm, setImportForm] = useState<ImportForm | null>(null);

  const configNote = useMemo(() => {
    const configs = notes.filter(note => !note.partial && isConfigNote(note));
    return configs.find(note => note.id === configID) ?? [...configs].sort((a, b) => a.id.localeCompare(b.id))[0];
  }, [notes, configID]);
  const config = useMemo(() => configNote ? readConfig(configNote.body) : freshConfig(thisYear()), [configNote]);
  const gifts = useMemo(() => notes.filter(note => !isConfigNote(note)).map(note => ({ note, fields: readGift(note.body) })), [notes]);
  const fields = useMemo(() => gifts.map(gift => gift.fields), [gifts]);
  const occasions = useMemo(() => occasionNames(config, fields), [config, fields]);
  const current = occasions.find(name => same(name, picked)) ?? occasions[0] ?? '';
  const totals = useMemo(() => occasionTotals(config, current, fields), [config, current, fields]);
  const shown = gifts.filter(gift => same(gift.fields.occasion, current) && (!recipient || same(gift.fields.recipient, recipient)));
  const money = (amount: number) => formatMoney(amount, config.currency);
  const loading = notes.some(note => note.partial);

  const saveConfig = (next: GiftsConfig) => onSaveConfig(next, configNote);

  const submitGift = async (event: FormEvent) => {
    event.preventDefault();
    if (!giftForm) return;
    const draft = giftForm.fields;
    if (!cleanLine(draft.title, giftLimits.title)) { setGiftForm({ ...giftForm, error: 'Enter what the gift is.' }); return; }
    if (draft.price.trim() && !cleanMoney(draft.price)) { setGiftForm({ ...giftForm, error: 'Enter the price as a number, like 24.99.' }); return; }
    if (draft.url.trim() && !cleanURL(draft.url)) { setGiftForm({ ...giftForm, error: 'Links must start with http:// or https://.' }); return; }
    await onSaveGift(giftForm.note, draft);
    setGiftForm(null);
  };

  const submitOccasion = async (event: FormEvent) => {
    event.preventDefault();
    if (!occasionForm) return;
    const name = cleanName(occasionForm.name);
    if (!name) { setOccasionForm({ ...occasionForm, error: 'Enter a name for the occasion.' }); return; }
    const next = occasionForm.copyFrom ? copyOccasion(config, occasionForm.copyFrom, name) : withOccasion(config, name);
    await saveConfig(next);
    setPicked(name);
    setRecipient(undefined);
    setOccasionForm(null);
  };

  const submitRecipient = async (event: FormEvent) => {
    event.preventDefault();
    if (!recipientForm) return;
    const name = cleanName(recipientForm.name);
    if (!name) { setRecipientForm({ ...recipientForm, error: 'Enter a name.' }); return; }
    if (recipientForm.budget.trim() && !cleanMoney(recipientForm.budget)) { setRecipientForm({ ...recipientForm, error: 'Enter the budget as a number, like 150.' }); return; }
    let next = config;
    if (recipientForm.original && !same(recipientForm.original, name)) next = withoutRecipient(next, current, recipientForm.original);
    await saveConfig(withRecipient(next, current, name, recipientForm.budget));
    setRecipientForm(null);
  };

  const submitSettings = async (event: FormEvent) => {
    event.preventDefault();
    if (!settingsForm) return;
    if (settingsForm.tax.trim() && !cleanTax(settingsForm.tax)) { setSettingsForm({ ...settingsForm, error: 'Enter a rate below 100, like 7.25.' }); return; }
    await saveConfig({ ...config, currency: settingsForm.currency, tax: settingsForm.tax });
    setSettingsForm(null);
  };

  const downloadCsv = (event: FormEvent) => {
    event.preventDefault();
    if (!exportForm) return;
    const scopeOccasion = exportForm.scope === 'occasion' && current ? current : undefined;
    const csv = exportGiftsCsv(fields, scopeOccasion);
    const slug = (scopeOccasion ?? 'all').toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '') || 'gifts';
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
      const text = await file.text();
      const parsed = parseCsv(text);
      const mapping = parsed.headers.length ? suggestCsvMapping(parsed.headers) : {};
      setImportForm({ ...importForm, fileName: file.name, parsed, mapping, error: '' });
    } catch {
      setImportForm({ ...importForm, fileName: file.name, parsed: undefined, mapping: {}, error: 'Could not read that file.' });
    }
  };

  const importPlan = useMemo(
    () => importForm?.parsed ? planCsvImport(importForm.parsed, importForm.mapping, importForm.occasion, config.currency) : undefined,
    [importForm, config.currency],
  );

  const submitImport = async (event: FormEvent) => {
    event.preventDefault();
    if (!importForm || !importPlan || !importPlan.ready.length) return;
    setImportForm({ ...importForm, busy: true, error: '' });
    try {
      for (const item of importPlan.ready) await onSaveGift(undefined, item);
      setImportForm(null);
    } catch {
      setImportForm(form => form && { ...form, busy: false, error: 'Could not import all gifts.' });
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

  /** Fills the open form from the product page. The answer lands on whatever the form holds by then, so typing meanwhile is kept. */
  const lookUp = async (url: string) => {
    if (!cleanURL(url)) return;
    setGiftForm(form => form && { ...form, lookup: 'loading', error: '' });
    const result = await onUnfurl(url);
    setGiftForm(form => form && {
      ...form,
      fields: applyProduct(form.fields, result, new Date()),
      lookup: result.state,
      source: result.state === 'ready' ? result.product.store : result.store,
    });
  };

  const pasteLink = (event: ClipboardEvent<HTMLInputElement>) => {
    const pasted = event.clipboardData.getData('text').trim();
    if (!cleanURL(pasted) || !giftForm) return;
    event.preventDefault();
    setGiftForm({ ...giftForm, fields: { ...giftForm.fields, url: pasted }, error: '' });
    void lookUp(pasted);
  };

  const setStatus = (gift: { note: Note; fields: GiftFields }, status: GiftStatus) => {
    if (status !== gift.fields.status) void onSaveGift(gift.note, { ...gift.fields, status });
  };

  const budgetOf = (name: string) => config.occasions.find(item => same(item.name, current))?.recipients.find(item => same(item.name, name))?.budget ?? '';

  return <section className="gifts" aria-label="Gifts">
    <header className="gifts-head">
      <label className="gifts-occasion">
        <span className="sr-only">Occasion</span>
        <select aria-label="Occasion" value={current} onChange={event => { setPicked(event.target.value); setRecipient(undefined); }} disabled={!occasions.length}>
          {occasions.map(name => <option key={name} value={name}>{name}</option>)}
        </select>
      </label>
      <div className="gifts-actions">
        <button type="button" className="btn-ghost" onClick={() => setOccasionForm({ name: '', error: '' })}>New occasion</button>
        <button type="button" className="btn-ghost" disabled={!current} onClick={() => setOccasionForm({ copyFrom: current, name: nextOccasionName(current, thisYear()), error: '' })}>Copy last year's recipients and budgets</button>
        <button type="button" className="btn-ghost" onClick={() => setSettingsForm({ currency: config.currency, tax: config.tax, error: '' })}>Tax and currency</button>
        <button type="button" className="btn-ghost" disabled={!gifts.length} onClick={() => setExportForm({ scope: current ? 'occasion' : 'all' })}>Export CSV</button>
        <button type="button" className="btn-ghost" disabled={!current || saving} onClick={() => setImportForm({ occasion: current, fileName: '', mapping: {}, busy: false, error: '' })}>Import CSV</button>
        <button type="button" className="btn-primary-soft" disabled={!current || saving} onClick={() => setGiftForm({ fields: { ...emptyGift(current, recipient), currency: config.currency }, error: '' })}>Add gift</button>
      </div>
    </header>
    <div className="gifts-summary" aria-live="polite">
      <strong className={totals.budget > 0 && totals.spent > totals.budget ? 'gifts-over' : undefined}>
        {totals.budget > 0 ? `${money(totals.spent)} spent of ${money(totals.budget)}` : `${money(totals.spent)} spent`}
      </strong>
      {totals.planned > 0 && <span>{money(totals.planned)} still to buy</span>}
      {config.tax && <span>Includes {config.tax}% tax</span>}
      {totals.otherCurrency > 0 && <span>{totals.otherCurrency} in another currency not counted</span>}
      {loading && <span>Loading gifts…</span>}
    </div>
    <div className="gifts-chips" role="group" aria-label="Recipients">
      <button type="button" className="gifts-chip" aria-pressed={!recipient} onClick={() => setRecipient(undefined)}>
        <span className="gifts-chip-name">All</span>
        <span className="gifts-chip-money">{totals.budget > 0 ? `${money(totals.spent)} / ${money(totals.budget)}` : money(totals.spent)}</span>
      </button>
      {totals.recipients.map(row => <span key={row.name} className="gifts-chip-wrap">
        <button type="button" className="gifts-chip" aria-pressed={!!recipient && same(recipient, row.name)} onClick={() => setRecipient(row.name)}>
          <span className="gifts-chip-name">{row.name}</span>
          <span className={`gifts-chip-money${row.budget !== null && row.spent > row.budget ? ' gifts-over' : ''}`}>{row.budget !== null ? `${money(row.spent)} / ${money(row.budget)}` : money(row.spent)}</span>
        </button>
        <button type="button" className="gifts-chip-edit" aria-label={`Edit ${row.name}`} onClick={() => setRecipientForm({ original: row.name, name: row.name, budget: budgetOf(row.name), error: '' })}>✎</button>
      </span>)}
      <button type="button" className="gifts-chip gifts-chip-add" disabled={!current} onClick={() => setRecipientForm({ name: '', budget: '', error: '' })}>+ Recipient</button>
    </div>
    <div className="gifts-pipeline">
      {giftStatuses.map(({ status, label }) => {
        const items = shown.filter(gift => gift.fields.status === status);
        return <section key={status} className="gifts-column" aria-label={label}>
          <h3><span>{label}</span><span>{items.length}</span></h3>
          {items.map(gift => {
            const next = nextStatus(gift.fields.status);
            return <article key={gift.note.id} className="gifts-card">
              <button type="button" className="gifts-card-open" onClick={() => setGiftForm({ note: gift.note, fields: gift.fields, error: '' })}>
                {gift.fields.image && <img className="gifts-thumb" src={gift.fields.image} alt="" width={48} height={48} />}
                <span className="gifts-card-title">{gift.fields.title}</span>
                <span className="gifts-card-meta">
                  {gift.fields.recipient && <span>{gift.fields.recipient}</span>}
                  {gift.fields.price && <span className={gift.fields.currency === config.currency ? undefined : 'gifts-muted'}>{formatMoney(cents(gift.fields.price), gift.fields.currency)}</span>}
                  {gift.fields.availability && <span className={`gifts-stock gifts-stock-${gift.fields.availability}`}>{availabilityLabel(gift.fields.availability)}</span>}
                </span>
                {gift.fields.checkedAt && <span className="gifts-card-store">Price {asOf(gift.fields.checkedAt)}</span>}
                {gift.fields.store && <span className="gifts-card-store">{gift.fields.store}</span>}
                {gift.fields.hiddenWhere && <span className="gifts-card-store">Hidden: {gift.fields.hiddenWhere}</span>}
              </button>
              <div className="gifts-card-actions">
                <select aria-label={`Status for ${gift.fields.title}`} value={gift.fields.status} onChange={event => setStatus(gift, event.target.value as GiftStatus)}>
                  {giftStatuses.map(item => <option key={item.status} value={item.status}>{item.label}</option>)}
                </select>
                {next && <button type="button" aria-label={`Move ${gift.fields.title} to ${statusLabel(next)}`} title={`Move to ${statusLabel(next)}`} onClick={() => setStatus(gift, next)}>→</button>}
                {gift.fields.url && <a href={gift.fields.url} target="_blank" rel="noopener noreferrer nofollow" aria-label={`Open link for ${gift.fields.title}`}>↗</a>}
                <button type="button" aria-label={`Trash ${gift.fields.title}`} onClick={() => onTrash(gift.note)}>🗑</button>
              </div>
            </article>;
          })}
          {!items.length && <p className="gifts-empty">Nothing here</p>}
        </section>;
      })}
    </div>

    {giftForm && <form className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby="gift-form-title" onSubmit={event => { void submitGift(event); }} onKeyDown={event => { if (event.key === 'Escape') setGiftForm(null); }} onClick={event => { if (event.target === event.currentTarget) setGiftForm(null); }}>
      <div className="skill-name-card gifts-form">
        <h2 id="gift-form-title">{giftForm.note ? 'Edit gift' : 'Add gift'}</h2>
        <div className="gifts-link-row">
          <label>Link<input aria-label="Link" type="url" value={giftForm.fields.url} maxLength={giftLimits.url} placeholder="Paste a product link" onPaste={pasteLink} onChange={event => setGiftForm({ ...giftForm, fields: { ...giftForm.fields, url: event.target.value }, error: '', lookup: '' })} /></label>
          <button type="button" className="btn-ghost" disabled={!cleanURL(giftForm.fields.url) || giftForm.lookup === 'loading'} onClick={() => { void lookUp(giftForm.fields.url); }}>Fill in</button>
        </div>
        {giftForm.lookup && <p className="gifts-lookup" role="status">
          {giftForm.lookup === 'loading' ? 'Looking up the product…'
            : giftForm.lookup === 'ready' ? `Filled in from ${giftForm.source || 'the store'}. Check the details before saving.`
            : `${giftForm.source || 'This store'} doesn't share product details, so enter them below.`}
        </p>}
        {giftForm.fields.image && <img className="gifts-thumb gifts-thumb-large" src={giftForm.fields.image} alt="" width={96} height={96} />}
        <label>Gift<input aria-label="Gift" value={giftForm.fields.title} maxLength={giftLimits.title} placeholder="Lego set" onChange={event => setGiftForm({ ...giftForm, fields: { ...giftForm.fields, title: event.target.value }, error: '' })} /></label>
        <label>For<input aria-label="Recipient" list="gift-recipients" value={giftForm.fields.recipient} maxLength={giftLimits.name} placeholder="Mom" onChange={event => setGiftForm({ ...giftForm, fields: { ...giftForm.fields, recipient: event.target.value } })} /></label>
        <datalist id="gift-recipients">{totals.recipients.map(row => <option key={row.name} value={row.name} />)}</datalist>
        <label>Occasion<select aria-label="Gift occasion" value={giftForm.fields.occasion} onChange={event => setGiftForm({ ...giftForm, fields: { ...giftForm.fields, occasion: event.target.value } })}>
          {(occasions.some(name => same(name, giftForm.fields.occasion)) ? occasions : [...occasions, giftForm.fields.occasion]).map(name => <option key={name} value={name}>{name}</option>)}
        </select></label>
        <label>Status<select aria-label="Gift status" value={giftForm.fields.status} onChange={event => setGiftForm({ ...giftForm, fields: { ...giftForm.fields, status: event.target.value as GiftStatus } })}>
          {giftStatuses.map(item => <option key={item.status} value={item.status}>{item.label}</option>)}
        </select></label>
        <label>Store<input aria-label="Store" value={giftForm.fields.store} maxLength={giftLimits.store} placeholder="Toy Barn" onChange={event => setGiftForm({ ...giftForm, fields: { ...giftForm.fields, store: event.target.value } })} /></label>
        <div className="gifts-form-row">
          <label>Price<input aria-label="Price" inputMode="decimal" value={giftForm.fields.price} placeholder="24.99" onChange={event => setGiftForm({ ...giftForm, fields: { ...giftForm.fields, price: event.target.value }, error: '' })} /></label>
          <label>Currency<select aria-label="Currency" value={giftForm.fields.currency} onChange={event => setGiftForm({ ...giftForm, fields: { ...giftForm.fields, currency: event.target.value } })}>
            {giftCurrencies.map(code => <option key={code} value={code}>{code}</option>)}
          </select></label>
        </div>
        <label>Availability<select aria-label="Availability" value={giftForm.fields.availability ?? ''} onChange={event => setGiftForm({ ...giftForm, fields: { ...giftForm.fields, availability: event.target.value as GiftAvailability } })}>
          {giftAvailabilities.map(item => <option key={item.availability} value={item.availability}>{item.label}</option>)}
        </select></label>
        {giftForm.fields.checkedAt && <p className="gifts-asof">
          <span>Price and availability {asOf(giftForm.fields.checkedAt)}</span>
          {refreshWait(giftForm.fields, Date.now()) !== Number.POSITIVE_INFINITY && <button type="button" className="btn-ghost" disabled={giftForm.lookup === 'loading' || refreshWait(giftForm.fields, Date.now()) > 0} title={refreshWait(giftForm.fields, Date.now()) > 0 ? 'Checked in the last 15 minutes' : undefined} onClick={() => { void lookUp(giftForm.fields.url); }}>Refresh</button>}
        </p>}
        <label>Hidden where<input aria-label="Hidden where" value={giftForm.fields.hiddenWhere} maxLength={giftLimits.hiddenWhere} placeholder="Hall closet, top shelf" onChange={event => setGiftForm({ ...giftForm, fields: { ...giftForm.fields, hiddenWhere: event.target.value } })} /></label>
        <label>Notes<textarea aria-label="Notes" value={giftForm.fields.notes} maxLength={giftLimits.notes} rows={3} onChange={event => setGiftForm({ ...giftForm, fields: { ...giftForm.fields, notes: event.target.value } })} /></label>
        {giftForm.error && <p className="skill-name-error" role="alert">{giftForm.error}</p>}
        <div className="skill-name-actions">
          {giftForm.note && <button type="button" className="btn-ghost" onClick={() => { onTrash(giftForm.note!); setGiftForm(null); }}>Move to Trash</button>}
          <button type="button" className="btn-ghost" onClick={() => setGiftForm(null)}>Cancel</button>
          <button type="submit" className="btn-primary-soft" disabled={saving || !giftForm.fields.title.trim()}>Save gift</button>
        </div>
      </div>
    </form>}

    {occasionForm && <form className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby="occasion-form-title" onSubmit={event => { void submitOccasion(event); }} onKeyDown={event => { if (event.key === 'Escape') setOccasionForm(null); }} onClick={event => { if (event.target === event.currentTarget) setOccasionForm(null); }}>
      <div className="skill-name-card">
        <h2 id="occasion-form-title">{occasionForm.copyFrom ? 'Copy occasion' : 'New occasion'}</h2>
        {occasionForm.copyFrom !== undefined && <>
          <label>Copy from<select aria-label="Copy from" value={occasionForm.copyFrom} onChange={event => setOccasionForm({ ...occasionForm, copyFrom: event.target.value, name: nextOccasionName(event.target.value, thisYear()) })}>
            {occasions.map(name => <option key={name} value={name}>{name}</option>)}
          </select></label>
          <p>Recipients and budgets are copied. Gifts stay with the occasion they belong to.</p>
        </>}
        <label>Occasion<input aria-label="Occasion name" value={occasionForm.name} maxLength={giftLimits.name} placeholder={`Holiday ${thisYear()}`} onChange={event => setOccasionForm({ ...occasionForm, name: event.target.value, error: '' })} /></label>
        {occasionForm.error && <p className="skill-name-error" role="alert">{occasionForm.error}</p>}
        <div className="skill-name-actions">
          <button type="button" className="btn-ghost" onClick={() => setOccasionForm(null)}>Cancel</button>
          <button type="submit" className="btn-primary-soft" disabled={saving || !occasionForm.name.trim()}>{occasionForm.copyFrom ? 'Copy' : 'Add'}</button>
        </div>
      </div>
    </form>}

    {recipientForm && <form className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby="recipient-form-title" onSubmit={event => { void submitRecipient(event); }} onKeyDown={event => { if (event.key === 'Escape') setRecipientForm(null); }} onClick={event => { if (event.target === event.currentTarget) setRecipientForm(null); }}>
      <div className="skill-name-card">
        <h2 id="recipient-form-title">{recipientForm.original ? 'Edit recipient' : 'Add recipient'}</h2>
        <label>Name<input aria-label="Recipient name" value={recipientForm.name} maxLength={giftLimits.name} placeholder="Mom" onChange={event => setRecipientForm({ ...recipientForm, name: event.target.value, error: '' })} /></label>
        <label>Budget<input aria-label="Budget" inputMode="decimal" value={recipientForm.budget} placeholder="150.00" onChange={event => setRecipientForm({ ...recipientForm, budget: event.target.value, error: '' })} /></label>
        {recipientForm.error && <p className="skill-name-error" role="alert">{recipientForm.error}</p>}
        <div className="skill-name-actions">
          {recipientForm.original && <button type="button" className="btn-ghost" onClick={() => { void saveConfig(withoutRecipient(config, current, recipientForm.original!)); if (recipient && same(recipient, recipientForm.original!)) setRecipient(undefined); setRecipientForm(null); }}>Remove</button>}
          <button type="button" className="btn-ghost" onClick={() => setRecipientForm(null)}>Cancel</button>
          <button type="submit" className="btn-primary-soft" disabled={saving || !recipientForm.name.trim()}>Save</button>
        </div>
      </div>
    </form>}

    {settingsForm && <form className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby="gift-settings-title" onSubmit={event => { void submitSettings(event); }} onKeyDown={event => { if (event.key === 'Escape') setSettingsForm(null); }} onClick={event => { if (event.target === event.currentTarget) setSettingsForm(null); }}>
      <div className="skill-name-card">
        <h2 id="gift-settings-title">Tax and currency</h2>
        <label>Currency<select aria-label="Board currency" value={settingsForm.currency} onChange={event => setSettingsForm({ ...settingsForm, currency: event.target.value })}>
          {giftCurrencies.map(code => <option key={code} value={code}>{code}</option>)}
        </select></label>
        <label>Sales tax %<input aria-label="Sales tax" inputMode="decimal" value={settingsForm.tax} placeholder="Optional, like 7.25" onChange={event => setSettingsForm({ ...settingsForm, tax: event.target.value, error: '' })} /></label>
        {settingsForm.error && <p className="skill-name-error" role="alert">{settingsForm.error}</p>}
        <div className="skill-name-actions">
          <button type="button" className="btn-ghost" onClick={() => setSettingsForm(null)}>Cancel</button>
          <button type="submit" className="btn-primary-soft" disabled={saving}>Save</button>
        </div>
      </div>
    </form>}

    {exportForm && <form className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby="gift-export-title" onSubmit={downloadCsv} onKeyDown={event => { if (event.key === 'Escape') setExportForm(null); }} onClick={event => { if (event.target === event.currentTarget) setExportForm(null); }}>
      <div className="skill-name-card">
        <h2 id="gift-export-title">Export CSV</h2>
        <label>Export scope<select aria-label="Export scope" value={exportForm.scope} onChange={event => setExportForm({ scope: event.target.value as 'occasion' | 'all' })}>
          {current && <option value="occasion">{current} ({gifts.filter(item => same(item.fields.occasion, current)).length})</option>}
          <option value="all">All gifts ({gifts.length})</option>
        </select></label>
        <div className="skill-name-actions">
          <button type="button" className="btn-ghost" onClick={() => setExportForm(null)}>Cancel</button>
          <button type="submit" className="btn-primary-soft">Download CSV</button>
        </div>
      </div>
    </form>}

    {importForm && <form className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby="gift-import-title" onSubmit={event => { void submitImport(event); }} onKeyDown={event => { if (event.key === 'Escape' && !importForm.busy) setImportForm(null); }} onClick={event => { if (event.target === event.currentTarget && !importForm.busy) setImportForm(null); }}>
      <div className="skill-name-card gifts-form gifts-csv-dialog">
        <h2 id="gift-import-title">Import CSV</h2>
        <label>Import into occasion<select aria-label="Import occasion" value={importForm.occasion} onChange={event => setImportForm({ ...importForm, occasion: event.target.value })}>
          {occasions.map(name => <option key={name} value={name}>{name}</option>)}
        </select></label>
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
            <strong>{importPlan.ready.length} {importPlan.ready.length === 1 ? 'gift' : 'gifts'} ready to import</strong>
            {importPlan.skipped.length > 0 && <ul className="gifts-csv-skipped">
              {importPlan.skipped.slice(0, 10).map((item, idx) => <li key={idx}>Row {item.line}: {item.reason}</li>)}
              {importPlan.skipped.length > 10 && <li>…and {importPlan.skipped.length - 10} more skipped</li>}
            </ul>}
          </div>}
        </>}
        <div className="skill-name-actions">
          <button type="button" className="btn-ghost" disabled={importForm.busy} onClick={() => setImportForm(null)}>Cancel</button>
          <button type="submit" className="btn-primary-soft" disabled={saving || importForm.busy || !importPlan || !importPlan.ready.length}>
            {importForm.busy ? 'Importing…' : `Import ${importPlan?.ready.length ?? 0}`}
          </button>
        </div>
      </div>
    </form>}
  </section>;
}
