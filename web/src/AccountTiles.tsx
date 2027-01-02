import { useEffect, useLayoutEffect, useRef, useState } from 'react';
import { accountFields, accountSignInURL, billHistoryText, chartValues, compareAccounts, lastPayment, parseBillHistory, paymentMonth, paymentSeries, sparklinePaths, type Note } from './library.ts';
import type { PlaidSnapshot } from './plaid.ts';
import type { BridgeSettings } from './statements.ts';

const chart = { width: 560, height: 200, pad: 12 };
/** Account names shrink from the largest size until the whole name fits the tile width. */
export const accountNameSize = { min: 12, max: 28, step: 0.5 };

function AccountName({ text }: { text: string }) {
  const ref = useRef<HTMLHeadingElement>(null);
  useLayoutEffect(() => {
    const box = ref.current;
    if (!box) return;
    const fit = () => {
      let size = accountNameSize.max;
      box.style.fontSize = `${size}px`;
      while (size > accountNameSize.min && box.scrollWidth > box.clientWidth + 1) {
        size -= accountNameSize.step;
        box.style.fontSize = `${size}px`;
      }
    };
    fit();
    const observer = new ResizeObserver(fit);
    observer.observe(box);
    return () => observer.disconnect();
  }, [text]);
  return <h3 className="account-name" ref={ref}>{text}</h3>;
}

function BillSparkline({ body, title, onOpen }: { body: string; title: string; onOpen: () => void }) {
  const paths = sparklinePaths(chartValues(parseBillHistory(billHistoryText(body))));
  if (!paths.length) return null;
  return <button type="button" className="bill-spark-button" aria-label={`Payment history for ${title}`} onClick={onOpen}>
    <svg className="bill-spark" viewBox="0 0 120 28" aria-hidden="true">
      {paths.map((path, index) => <path key={index} d={path} />)}
    </svg>
  </button>;
}

/** Every saved month, the newest first, with a larger chart of the same months. */
function PaymentHistory({ note, onClose }: { note: Note; onClose: () => void }) {
  const points = parseBillHistory(billHistoryText(note.body));
  const series = paymentSeries(points);
  const paths = sparklinePaths(series.map(item => item.amount), chart.width, chart.height);
  const present = series.filter(item => item.amount != null).map(item => item.amount as number);
  const low = present.length ? Math.min(...present) : 0;
  const high = present.length ? Math.max(...present) : 0;
  useEffect(() => {
    const close = (event: KeyboardEvent) => { if (event.key === 'Escape') onClose(); };
    window.addEventListener('keydown', close);
    return () => window.removeEventListener('keydown', close);
  }, [onClose]);
  return <div className="skill-name-dialog" role="presentation" onClick={event => { if (event.target === event.currentTarget) onClose(); }}>
    <section className="skill-name-card payment-history" role="dialog" aria-modal="true" aria-labelledby="payment-history-title">
      <h2 id="payment-history-title">{note.title}</h2>
      <p>Payments by month.</p>
      {paths.length > 0 && <figure className="payment-chart">
        <svg viewBox={`0 0 ${chart.width} ${chart.height}`} role="img" aria-label={`${note.title} payments from ${paymentMonth(series[0].period)} to ${paymentMonth(series[series.length - 1].period)}`}>
          {paths.map((path, index) => <path key={index} d={path} />)}
        </svg>
        <figcaption>
          <span>{paymentMonth(series[0].period)}</span>
          <span>Low {low.toFixed(2)} · High {high.toFixed(2)}</span>
          <span>{paymentMonth(series[series.length - 1].period)}</span>
        </figcaption>
      </figure>}
      <table className="payment-table">
        <thead><tr><th scope="col">Month</th><th scope="col">Payment</th></tr></thead>
        <tbody>
          {[...points].reverse().map(point => <tr key={point.period}><th scope="row">{paymentMonth(point.period)}</th><td>{point.amount}</td></tr>)}
        </tbody>
      </table>
      <div className="skill-name-actions"><button type="button" className="btn-primary-soft" onClick={onClose}>Done</button></div>
    </section>
  </div>;
}

function GmailConfig({ statements, status, onSave, onConnect, onClose }: {
  statements: BridgeSettings;
  status: string;
  onSave: (value: BridgeSettings) => void;
  onConnect: (value: BridgeSettings) => void;
  onClose: () => void;
}) {
  const [draft, setDraft] = useState(statements);
  useEffect(() => { setDraft(statements); }, [statements]);
  useEffect(() => {
    const close = (event: KeyboardEvent) => { if (event.key === 'Escape') onClose(); };
    window.addEventListener('keydown', close);
    return () => window.removeEventListener('keydown', close);
  }, [onClose]);
  return <div className="skill-name-dialog" role="presentation" onClick={event => { if (event.target === event.currentTarget) onClose(); }}>
    <section className="skill-name-card gmail-config" role="dialog" aria-modal="true" aria-labelledby="gmail-config-title">
      <h2 id="gmail-config-title">Configure Gmail</h2>
      <p>Dear matches each tile’s provider, and the last four digits of the account number when you set one. A month is saved only when the message has one amount. The Gmail sign-in stays on the bill service.</p>
      <div className="statement-block">
        <label>Bridge URL<input aria-label="Bridge URL" value={draft.url} placeholder="https://" onChange={event => setDraft({ ...draft, url: event.target.value })} /></label>
        <label>Read token<input aria-label="Read token" type="password" value={draft.token} onChange={event => setDraft({ ...draft, token: event.target.value })} /></label>
        <label className="checkbox-field"><span>Find account statements in email</span><input aria-label="Find account statements in email" type="checkbox" checked={draft.enabled} onChange={event => setDraft({ ...draft, enabled: event.target.checked })} /></label>
        {status && <p role="status">{status}</p>}
      </div>
      <div className="skill-name-actions">
        <button type="button" className="btn-ghost" onClick={onClose}>Done</button>
        <button type="button" className="btn-subtle" onClick={() => onSave(draft)}>Save</button>
        <button type="button" className="btn-primary-soft" onClick={() => onConnect(draft)}>Connect Gmail</button>
      </div>
    </section>
  </div>;
}

export function AccountTiles({ notes, watch, onEdit, onAdd, onRemove, onSync, statements, statementStatus, onSaveStatements, onConnectGmail, bank, onLinkBank, onSyncBank, onUnlinkBank, onAddSubscription }: {
  notes: Note[];
  watch: { current: (ids: string[]) => void };
  onEdit: (note: Note) => void;
  onAdd: () => void;
  onRemove: (note: Note) => void;
  onSync: () => Promise<string>;
  statements: BridgeSettings;
  statementStatus: string;
  onSaveStatements: (value: BridgeSettings) => void;
  onConnectGmail: (value: BridgeSettings) => void;
  bank?: PlaidSnapshot;
  onLinkBank?: (itemId?: string) => Promise<string>;
  onSyncBank?: () => Promise<string>;
  onUnlinkBank?: (itemId: string) => Promise<void>;
  onAddSubscription?: (merchant: string) => void;
}) {
  const [searching, setSearching] = useState(false);
  const [syncNote, setSyncNote] = useState('');
  const [history, setHistory] = useState<Note | null>(null);
  const [configuring, setConfiguring] = useState(false);
  const [banking, setBanking] = useState(false);
  useEffect(() => { watch.current(notes.map(note => note.id)); }, [notes, watch]);
  const ordered = [...notes].sort((a, b) => compareAccounts(a.title, b.title));
  const shown = history ? notes.find(note => note.id === history.id) ?? history : null;
  const reconnect = bank?.items.find(item => item.status !== 'ok');
  return <div className="account-grid accounts">
    <div className="account-sync">
      <button type="button" className="btn-primary-soft" disabled={searching} onClick={() => { setSearching(true); void onSync().then(setSyncNote).catch(() => setSyncNote('Gmail could not be searched.')).finally(() => setSearching(false)); }}>{searching ? 'Searching Gmail' : 'Sync Gmail'}</button>
      <button type="button" className="btn-subtle" onClick={() => setConfiguring(true)}>Configure Gmail</button>
      {onLinkBank && <button type="button" className="btn-primary-soft" disabled={banking} onClick={() => { setBanking(true); void onLinkBank().then(setSyncNote).catch(() => setSyncNote('The bank could not be linked.')).finally(() => setBanking(false)); }}>{banking ? 'Linking bank' : 'Link bank'}</button>}
      {onSyncBank && <button type="button" className="btn-subtle" disabled={banking} onClick={() => { setBanking(true); void onSyncBank().then(setSyncNote).catch(() => setSyncNote('The bank could not be synced.')).finally(() => setBanking(false)); }}>Sync bank</button>}
      {syncNote ? <p>{syncNote}</p> : null}
    </div>
    {reconnect && onLinkBank && <p className="account-reconnect" role="status">
      {reconnect.institution} needs you to sign in again.
      <button type="button" className="btn-subtle" onClick={() => { void onLinkBank(reconnect.item_id).then(setSyncNote); }}>Reconnect</button>
    </p>}
    {bank && bank.accounts.length > 0 && <section className="account-bank" aria-label="Linked accounts">
      <h2>Linked accounts</h2>
      <ul>
        {bank.accounts.map(account => <li key={account.account_id}>
          <strong>{account.name || 'Account'}</strong>
          {account.mask ? <span> ···{account.mask}</span> : null}
          <span> {account.current || '—'}</span>
        </li>)}
      </ul>
      {onUnlinkBank && bank.items.map(item => <button key={item.item_id} type="button" className="btn-ghost" onClick={() => { void onUnlinkBank(item.item_id); }}>Unlink {item.institution}</button>)}
    </section>}
    {bank && bank.upcoming.length > 0 && <section className="account-bank" aria-label="Upcoming charges">
      <h2>Upcoming</h2>
      <ul>
        {bank.upcoming.map(row => <li key={row.stream_id || row.merchant}>
          <strong>{row.merchant}</strong> {row.amount}{row.predicted_next_date ? ` · ${row.predicted_next_date}` : ''}
        </li>)}
      </ul>
    </section>}
    {bank && bank.subscriptions.length > 0 && <section className="account-bank" aria-label="Subscriptions">
      <h2>Subscriptions</h2>
      <ul>
        {bank.subscriptions.map(row => <li key={row.stream_id || row.merchant}>
          <strong>{row.merchant}</strong> {row.amount} · {row.frequency.toLowerCase().replace('_', ' ')}
          {onAddSubscription && <button type="button" className="btn-subtle" onClick={() => onAddSubscription(row.merchant)}>Add as tile</button>}
        </li>)}
      </ul>
    </section>}
    {bank && bank.spending.length > 0 && <section className="account-bank" aria-label="Spending this month">
      <h2>Spending this month</h2>
      <ul>
        {bank.spending.map(row => <li key={row.category}><strong>{row.category.replaceAll('_', ' ').toLowerCase()}</strong> {row.amount}</li>)}
      </ul>
    </section>}
    {ordered.map(note => {
      const fields = accountFields(note.title, note.body);
      const link = accountSignInURL(fields.signin);
      const paid = lastPayment(note.body);
      const show = (value: string) => value || '—';
      return <article key={note.id} className="account-tile" aria-label={note.title}>
        <div className="account-corner">
          <span className="account-autopay-pill" data-on={fields.autopay ? 'yes' : 'no'}>{fields.autopay ? 'Autopay' : 'No autopay'}</span>
          <div className="account-corner-actions">
            <button type="button" className="account-edit-name" aria-label={`Edit ${note.title}`} onClick={() => onEdit(note)}>Edit</button>
            <button type="button" className="account-remove" aria-label={`Remove ${note.title}`} onClick={() => onRemove(note)}>×</button>
          </div>
        </div>
        <div className="account-body">
          <AccountName text={note.title} />
          <dl>
            <div><dt>Provider</dt><dd>{show(fields.provider)}</dd></div>
            <div><dt>Account</dt><dd>{show(fields.account)}</dd></div>
            <div><dt>Sign in</dt><dd>{link ? <a href={link} target="_blank" rel="noreferrer">Sign in</a> : '—'}</dd></div>
          </dl>
          <dl>
            <div>
              <dt className="account-last-label">Last payment{paid && <span className="account-paid">{paymentMonth(paid.period)}</span>}</dt>
              <dd className={paid ? 'gmail-amount' : undefined}>{show(paid?.amount ?? '')}</dd>
            </div>
          </dl>
        </div>
        <div className="bill-foot">
          <BillSparkline body={note.body} title={note.title} onOpen={() => setHistory(note)} />
        </div>
      </article>;
    })}
    <button type="button" className="account-add" aria-label="Add account" onClick={onAdd}>+</button>
    {shown && <PaymentHistory note={shown} onClose={() => setHistory(null)} />}
    {configuring && <GmailConfig statements={statements} status={statementStatus} onSave={onSaveStatements} onConnect={onConnectGmail} onClose={() => setConfiguring(false)} />}
  </div>;
}
