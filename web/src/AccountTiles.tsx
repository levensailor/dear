import { useEffect, useState } from 'react';
import CardFlip from '@/components/kokonutui/card-flip';
import { billDefaults, billSchedule, billStatus } from './bills.ts';
import { houseBadge, houseEveryChoices, houseUnits, type HouseUnit } from './house.ts';
import { Wheel } from './HouseTiles.tsx';
import { accountFields, accountSignInURL, billHistoryText, chartValues, compareAccounts, lastPayment, parseBillHistory, paymentMonth, paymentSeries, sparklinePaths, type Note } from './library.ts';

const chart = { width: 560, height: 200, pad: 12 };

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
      <p>Payments found in Gmail, by month.</p>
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

/** Paid marks the bill paid today; once it has a schedule, the badge counts down to the next one and the wheels set how often it comes. */
function BillDue({ note, onPaid, onFrequency }: { note: Note; onPaid: (note: Note) => void; onFrequency: (note: Note, every: number, unit: HouseUnit) => void }) {
  const schedule = billSchedule(note.body);
  const [every, setEvery] = useState(schedule?.every ?? billDefaults.every);
  const [unit, setUnit] = useState<HouseUnit>(schedule?.unit ?? billDefaults.unit);
  useEffect(() => { if (schedule) { setEvery(schedule.every); setUnit(schedule.unit); } }, [schedule?.every, schedule?.unit]);
  const change = (nextEvery: number, nextUnit: HouseUnit) => {
    setEvery(nextEvery);
    setUnit(nextUnit);
    onFrequency(note, nextEvery, nextUnit);
  };
  return <div className="bill-due">
    <button type="button" className="house-done" aria-label={`Mark ${note.title} paid`} onClick={() => onPaid(note)}>Paid</button>
    {schedule && <div className="house-wheels">
      <Wheel label={`How many for ${note.title}`} className="every" values={houseEveryChoices(every)} value={every} format={String} onChange={next => change(next, unit)} />
      <Wheel label={`Days, weeks, months, or years for ${note.title}`} className="unit" values={houseUnits.map(item => item.unit)} value={unit} format={item => houseUnits.find(entry => entry.unit === item)?.label ?? item} onChange={next => change(every, next)} />
    </div>}
  </div>;
}

function BillBadge({ note }: { note: Note }) {
  const schedule = billSchedule(note.body);
  if (!schedule) return null;
  const status = billStatus(schedule);
  const label = `${note.title} bill ${status.label.toLowerCase()}`;
  return <span className="house-badge" data-tone={status.tone} role="img" aria-label={label} title={status.label}>{houseBadge(status.days)}</span>;
}

function AccountBack({ note, onOpen }: { note: Note; onOpen: () => void }) {
  const points = parseBillHistory(billHistoryText(note.body));
  return <div className="account-body account-back">
    <h3>{note.title}</h3>
    <p>Payments found in Gmail, by month.</p>
    {points.length ? <table className="payment-table">
      <thead><tr><th scope="col">Month</th><th scope="col">Payment</th></tr></thead>
      <tbody>
        {[...points].reverse().map(point => <tr key={point.period}><th scope="row">{paymentMonth(point.period)}</th><td>{point.amount}</td></tr>)}
      </tbody>
    </table> : <p>No payments found in Gmail yet.</p>}
    {points.length > 0 && <button type="button" className="btn-primary-soft" onClick={onOpen}>Payment history</button>}
  </div>;
}

export function AccountTiles({ notes, watch, onEdit, onAdd, onRemove, onSync, onPaid, onBillFrequency }: {
  notes: Note[];
  watch: { current: (ids: string[]) => void };
  onEdit: (note: Note) => void;
  onAdd: () => void;
  onRemove: (note: Note) => void;
  onSync: () => Promise<string>;
  onPaid: (note: Note) => void;
  onBillFrequency: (note: Note, every: number, unit: HouseUnit) => void;
}) {
  const [searching, setSearching] = useState(false);
  const [syncNote, setSyncNote] = useState('');
  const [history, setHistory] = useState<Note | null>(null);
  useEffect(() => { watch.current(notes.map(note => note.id)); }, [notes, watch]);
  const ordered = [...notes].sort((a, b) => compareAccounts(a.title, b.title));
  const shown = history ? notes.find(note => note.id === history.id) ?? history : null;
  return <div className="account-grid accounts">
    <div className="account-sync">
      <button type="button" disabled={searching} onClick={() => { setSearching(true); void onSync().then(setSyncNote).catch(() => setSyncNote('Gmail could not be searched.')).finally(() => setSearching(false)); }}>{searching ? 'Searching Gmail' : 'Sync Gmail'}</button>
      {syncNote ? <p>{syncNote}</p> : null}
    </div>
    {ordered.map(note => {
      const fields = accountFields(note.title, note.body);
      const link = accountSignInURL(fields.signin);
      const paid = lastPayment(note.body);
      const show = (value: string) => value || '—';
      return <CardFlip
        key={note.id}
        className="account-tile account-flip"
        faceClassName="account-flip-face"
        label={note.title}
        front={<>
          <div className="account-corner">
            <BillBadge note={note} />
            {paid && <span className="account-paid" role="img" aria-label={`Last payment ${paymentMonth(paid.period)}`}>{paymentMonth(paid.period)}</span>}
            <button type="button" className="account-edit-name" aria-label={`Edit ${note.title}`} onClick={() => onEdit(note)}>Edit</button>
            <button type="button" className="account-remove" aria-label={`Remove ${note.title}`} onClick={() => onRemove(note)}>×</button>
          </div>
          <div className="account-body">
            <h3>{note.title}</h3>
            <dl>
              <div><dt>Provider</dt><dd>{show(fields.provider)}</dd></div>
              <div><dt>Account</dt><dd>{show(fields.account)}</dd></div>
              <div><dt>Sign in</dt><dd>{link ? <a href={link} target="_blank" rel="noreferrer">Sign in</a> : '—'}</dd></div>
              <div><dt>Autopay</dt><dd>{fields.autopay ? 'Yes' : 'No'}</dd></div>
              <div><dt>Last payment</dt><dd className={paid ? 'gmail-amount' : undefined}>{show(paid?.amount ?? '')}</dd></div>
            </dl>
          </div>
          <div className="bill-foot">
            {!note.partial && <BillDue note={note} onPaid={onPaid} onFrequency={onBillFrequency} />}
            <BillSparkline body={note.body} title={note.title} onOpen={() => setHistory(note)} />
          </div>
        </>}
        back={<AccountBack note={note} onOpen={() => setHistory(note)} />}
      />;
    })}
    <button type="button" className="account-add" aria-label="Add account" onClick={onAdd}>+</button>
    {shown && <PaymentHistory note={shown} onClose={() => setHistory(null)} />}
  </div>;
}
