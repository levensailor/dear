import { useEffect, useLayoutEffect, useRef, useState, type KeyboardEvent } from 'react';
import { houseBadge, houseEveryChoices, houseFields, houseStatus, houseUnits, todayISO, type HouseUnit } from './house.ts';
import type { Note } from './library.ts';

const settleDelay = 140;
/** Chore names shrink from the largest size to the smallest until the whole name fits its box. */
export const houseNameSize = { min: 10, max: 18, step: 0.5 };

function HouseName({ text }: { text: string }) {
  const ref = useRef<HTMLParagraphElement>(null);
  useLayoutEffect(() => {
    const box = ref.current;
    if (!box) return;
    const fit = () => {
      box.classList.remove('spill');
      const fits = () => box.scrollHeight <= box.clientHeight + 1 && box.scrollWidth <= box.clientWidth + 1;
      let size = houseNameSize.max;
      box.style.fontSize = `${size}px`;
      while (size > houseNameSize.min && !fits()) {
        size -= houseNameSize.step;
        box.style.fontSize = `${size}px`;
      }
      if (!fits()) box.classList.add('spill');
    };
    fit();
    const observer = new ResizeObserver(fit);
    observer.observe(box);
    return () => observer.disconnect();
  }, [text]);
  return <p className="house-name" ref={ref}>{text}</p>;
}

/** A three-row scroll wheel. It reports a value only once scrolling settles, so one turn saves once. */
export function Wheel<T extends string | number>({ label, className, values, value, format, onChange }: {
  label: string;
  className: string;
  values: T[];
  value: T;
  format: (value: T) => string;
  onChange: (value: T) => void;
}) {
  const scroller = useRef<HTMLDivElement>(null);
  const settle = useRef(0);
  const index = Math.max(0, values.indexOf(value));
  const row = () => scroller.current?.querySelector('.house-wheel-item')?.getBoundingClientRect().height || 1;

  useEffect(() => {
    const el = scroller.current;
    if (el && Math.round(el.scrollTop / row()) !== index) el.scrollTop = index * row();
  }, [index]);
  useEffect(() => () => window.clearTimeout(settle.current), []);

  const go = (next: number) => {
    const target = Math.min(values.length - 1, Math.max(0, next));
    scroller.current?.scrollTo({ top: target * row(), behavior: 'smooth' });
  };
  const onScroll = () => {
    window.clearTimeout(settle.current);
    settle.current = window.setTimeout(() => {
      const el = scroller.current;
      if (!el) return;
      const picked = values[Math.min(values.length - 1, Math.max(0, Math.round(el.scrollTop / row())))];
      if (picked !== undefined && picked !== value) onChange(picked);
    }, settleDelay);
  };
  const onKeyDown = (event: KeyboardEvent) => {
    if (event.key !== 'ArrowUp' && event.key !== 'ArrowDown') return;
    event.preventDefault();
    go(index + (event.key === 'ArrowDown' ? 1 : -1));
  };

  return <div className={`house-wheel ${className}`}>
    <div className="house-wheel-scroll" ref={scroller} role="listbox" aria-label={label} tabIndex={0} onScroll={onScroll} onKeyDown={onKeyDown}>
      <div className="house-wheel-pad" aria-hidden="true" />
      {values.map((item, at) => <div key={item} role="option" aria-selected={item === value} className="house-wheel-item" onClick={() => go(at)}>{format(item)}</div>)}
      <div className="house-wheel-pad" aria-hidden="true" />
    </div>
  </div>;
}

function HouseTile({ note, now, onEdit, onReset, onFrequency, onRemove }: {
  note: Note;
  now: string;
  onEdit: (note: Note) => void;
  onReset: (note: Note) => void;
  onFrequency: (note: Note, every: number, unit: HouseUnit) => void;
  onRemove: (note: Note) => void;
}) {
  const fields = note.partial ? undefined : houseFields(note.title, note.body);
  const status = fields ? houseStatus(fields, now) : undefined;
  const [every, setEvery] = useState(fields?.every ?? 1);
  const [unit, setUnit] = useState<HouseUnit>(fields?.unit ?? 'month');
  useEffect(() => { if (fields) { setEvery(fields.every); setUnit(fields.unit); } }, [fields?.every, fields?.unit]);
  const label = note.partial ? 'Loading' : status?.label ?? 'Set a schedule';
  const change = (nextEvery: number, nextUnit: HouseUnit) => {
    setEvery(nextEvery);
    setUnit(nextUnit);
    onFrequency(note, nextEvery, nextUnit);
  };
  return <div className="account-tile house-tile" data-tone={status?.tone ?? 'later'}>
    <button type="button" className="account-edit" aria-label={`Edit ${note.title}`} onClick={() => onEdit(note)} />
    <div className="house-top">
      <button type="button" className="house-done" aria-label={`Reset ${note.title}`} disabled={!fields} onClick={() => onReset(note)}>Reset</button>
      <span className="house-badge" data-tone={status?.tone ?? 'later'} role="img" aria-label={label} title={label}>{status ? houseBadge(status.days) : '—'}</span>
      <button type="button" className="house-remove" aria-label={`Remove ${note.title}`} onClick={() => onRemove(note)}>×</button>
    </div>
    <div className="account-body">
      <HouseName text={note.title} />
      {fields && <p className="house-meta">{fields.room}</p>}
    </div>
    {fields && <div className="house-wheels">
      <Wheel label={`How many for ${note.title}`} className="every" values={houseEveryChoices(every)} value={every} format={String} onChange={next => change(next, unit)} />
      <Wheel label={`Days, weeks, months, or years for ${note.title}`} className="unit" values={houseUnits.map(item => item.unit)} value={unit} format={item => houseUnits.find(entry => entry.unit === item)?.label ?? item} onChange={next => change(every, next)} />
    </div>}
  </div>;
}

export function HouseTiles({ notes, watch, onEdit, onReset, onFrequency, onAdd, onRemove }: {
  notes: Note[];
  watch: { current: (ids: string[]) => void };
  onEdit: (note: Note) => void;
  onReset: (note: Note) => void;
  onFrequency: (note: Note, every: number, unit: HouseUnit) => void;
  onAdd: () => void;
  onRemove: (note: Note) => void;
}) {
  useEffect(() => { watch.current(notes.map(note => note.id)); }, [notes, watch]);
  const now = todayISO();
  const days = (note: Note) => {
    const fields = houseFields(note.title, note.body);
    return fields ? houseStatus(fields, now).days : Number.POSITIVE_INFINITY;
  };
  const ordered = [...notes].sort((a, b) => days(a) - days(b) || a.title.localeCompare(b.title));
  return <div className="account-grid houses">
    {ordered.map(note => <HouseTile key={note.id} note={note} now={now} onEdit={onEdit} onReset={onReset} onFrequency={onFrequency} onRemove={onRemove} />)}
    <button type="button" className="account-add" aria-label="Add chore" onClick={onAdd}>+</button>
  </div>;
}
