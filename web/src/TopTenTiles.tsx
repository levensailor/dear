import { useEffect, useRef, useState, type KeyboardEvent } from 'react';
import type { Note } from './library.ts';
import { topTenEntries, topTenHeading } from './topten.ts';

/** One ranked slot, edited in place. It saves when it loses focus; Enter moves to the next slot and Escape puts the text back. */
function TopTenSlot({ rank, value, heading, disabled, onSave }: { rank: number; value: string; heading: string; disabled: boolean; onSave: (value: string) => void }) {
  const [draft, setDraft] = useState(value);
  const editing = useRef(false);
  const discard = useRef(false);
  useEffect(() => { if (!editing.current) setDraft(value); }, [value]);
  const commit = () => {
    editing.current = false;
    if (discard.current) { discard.current = false; return; }
    const next = draft.trim();
    if (next !== value) onSave(next);
    if (next !== draft) setDraft(next);
  };
  const onKeyDown = (event: KeyboardEvent<HTMLInputElement>) => {
    if (event.key === 'Escape') {
      event.preventDefault();
      setDraft(value);
      discard.current = true;
      event.currentTarget.blur();
      return;
    }
    if (event.key !== 'Enter') return;
    event.preventDefault();
    const list = event.currentTarget.closest('ol');
    const inputs = list ? [...list.querySelectorAll<HTMLInputElement>('input')] : [];
    const next = inputs[inputs.indexOf(event.currentTarget) + (event.shiftKey ? -1 : 1)];
    if (next) next.focus(); else event.currentTarget.blur();
  };
  return <li className="topten-slot">
    <span className="topten-rank" aria-hidden="true">{rank}</span>
    <input
      aria-label={`${heading} number ${rank}`}
      value={draft}
      placeholder="—"
      disabled={disabled}
      spellCheck={false}
      onFocus={() => { editing.current = true; }}
      onChange={event => setDraft(event.target.value)}
      onBlur={commit}
      onKeyDown={onKeyDown}
    />
  </li>;
}

export function TopTenTiles({ notes, watch, onSlot, onAdd, onRemove }: {
  notes: Note[];
  watch: { current: (ids: string[]) => void };
  onSlot: (note: Note, slot: number, value: string) => void;
  onAdd: () => void;
  onRemove: (note: Note) => void;
}) {
  useEffect(() => { watch.current(notes.map(note => note.id)); }, [notes, watch]);
  const ordered = [...notes].sort((a, b) => a.title.localeCompare(b.title));
  return <div className="account-grid toptens">
    {ordered.map(note => {
      const heading = topTenHeading(note.title);
      const entries = topTenEntries(note.partial ? '' : note.body);
      return <section className="account-tile topten-tile" key={note.id} aria-label={heading}>
        <div className="account-corner">
          <button type="button" className="account-remove" aria-label={`Remove ${heading}`} onClick={() => onRemove(note)}>×</button>
        </div>
        <div className="account-body">
          <h3>{heading}</h3>
          <ol className="topten-list">
            {entries.map((entry, at) => <TopTenSlot key={at} rank={at + 1} value={entry} heading={heading} disabled={!!note.partial} onSave={value => onSlot(note, at, value)} />)}
          </ol>
        </div>
      </section>;
    })}
    <button type="button" className="account-add" aria-label="New Top 10 list" onClick={onAdd}>+</button>
  </div>;
}
