import { useMemo, useState } from 'react';
import { folderIconCatalog, folderIconSpec } from './folderIcons.ts';
import type { Note } from './library.ts';
import { countdownDays, countdownFields, countdownLabel, countdownPast, readHidePast, sortCountdowns, writeHidePast, type CountdownFields } from './countdown.ts';
import { todayISO } from './house.ts';

type Props = {
  notes: Note[];
  canEdit: boolean;
  onAdd: () => void;
  onEdit: (note: Note, fields: CountdownFields) => void;
  onRemove: (note: Note) => void;
};

function Glyph({ icon }: { icon: string }) {
  const spec = folderIconSpec(icon);
  const filled = spec.fill === true;
  return <svg aria-hidden="true" viewBox={spec.viewBox ?? '0 0 24 24'} fill={filled ? 'currentColor' : 'none'} stroke={filled ? 'none' : 'currentColor'} strokeWidth={filled ? 0 : 1.75} strokeLinecap="round" strokeLinejoin="round">
    {spec.paths.map((d, i) => <path key={i} d={d} />)}
  </svg>;
}

/** Full-width countdown boxes. The Mac and iPhone CountdownBoard match this list. */
export function CountdownView({ notes, canEdit, onAdd, onEdit, onRemove }: Props) {
  const today = todayISO();
  const [hidePast, setHidePast] = useState(readHidePast);
  const rows = useMemo(() => {
    const items = notes.flatMap(note => {
      const fields = countdownFields(note.title, note.body);
      return fields ? [{ note, fields, days: countdownDays(fields.date, today) }] : [];
    });
    const visible = hidePast ? items.filter(item => !countdownPast(item.days)) : items;
    return sortCountdowns(visible.map(item => ({ ...item, name: item.fields.name || item.note.title, date: item.fields.date })), today);
  }, [notes, hidePast, today]);

  const toggle = () => {
    const next = !hidePast;
    setHidePast(next);
    writeHidePast(next);
  };

  return <section className="countdown" aria-label="Countdown">
    <header className="countdown-head">
      <h2>Countdown</h2>
      <label className="countdown-hide">
        <input type="checkbox" checked={hidePast} onChange={toggle} />
        Hide past events
      </label>
    </header>
    <ul className="countdown-list">
      {rows.map(item => <li key={item.note.id} className={`countdown-card${countdownPast(item.days) ? ' countdown-past' : ''}`}>
        <button type="button" className="countdown-open" onClick={() => canEdit && onEdit(item.note, item.fields)} disabled={!canEdit}>
          <span className="countdown-icon"><Glyph icon={item.fields.icon} /></span>
          <span className="countdown-copy">
            <span className="countdown-name">{item.fields.name || item.note.title}</span>
            <span className="countdown-until">{countdownLabel(item.days)}</span>
          </span>
        </button>
        {canEdit && <button type="button" className="countdown-trash" aria-label={`Move ${item.fields.name || item.note.title} to the Trash`} title="Move to Trash" onClick={() => onRemove(item.note)}>×</button>}
      </li>)}
      {canEdit && <li>
        <button type="button" className="countdown-add" aria-label="Add countdown" onClick={onAdd}>+</button>
      </li>}
    </ul>
  </section>;
}

export function CountdownIconPicker({ icon, onPick }: { icon: string; onPick: (id: string) => void }) {
  return <div className="countdown-icons" role="listbox" aria-label="Avatar">
    {folderIconCatalog.map(spec => {
      const filled = spec.fill === true;
      return <button key={spec.id} type="button" role="option" aria-selected={spec.id === icon} aria-label={spec.label} className={spec.id === icon ? 'countdown-icon-pick selected' : 'countdown-icon-pick'} onClick={() => onPick(spec.id)}>
        <svg aria-hidden="true" viewBox={spec.viewBox ?? '0 0 24 24'} fill={filled ? 'currentColor' : 'none'} stroke={filled ? 'none' : 'currentColor'} strokeWidth={filled ? 0 : 1.75} strokeLinecap="round" strokeLinejoin="round">
          {spec.paths.map((d, i) => <path key={i} d={d} />)}
        </svg>
      </button>;
    })}
  </div>;
}
