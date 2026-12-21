import { useEffect, useMemo, useRef, useState } from 'react';
import type { Note } from './library.ts';
import { fillPrompt, promptVariables, readPrompt, untitledPrompt } from './prompts.ts';

type Props = {
  notes: Note[];
  onSave: (note: Note, title: string, template: string) => void;
  onCreate: () => void;
  onDelete: (note: Note) => void;
  /** Puts the text on the clipboard and in clipboard history. False when the browser refused. */
  onCopy: (text: string) => Promise<boolean>;
};

export function PromptsView({ notes, onSave, onCreate, onDelete, onCopy }: Props) {
  const ordered = useMemo(() => [...notes].sort((a, b) => readPrompt(a).title.localeCompare(readPrompt(b).title)), [notes]);
  const [selectedID, setSelectedID] = useState(ordered[0]?.id ?? '');
  const selected = ordered.find(note => note.id === selectedID) ?? ordered[0];
  const [title, setTitle] = useState('');
  const [template, setTemplate] = useState('');
  const [values, setValues] = useState<Record<string, string>>({});
  const [copy, setCopy] = useState<'idle' | 'copied' | 'failed'>('idle');
  const loaded = useRef('');
  const knownIDs = useRef<string[] | null>(null);
  const copyTimer = useRef(0);

  useEffect(() => {
    const ids = ordered.map(note => note.id);
    const added = knownIDs.current ? ids.find(id => !knownIDs.current!.includes(id)) : undefined;
    knownIDs.current = ids;
    if (added) {
      loaded.current = '';
      setSelectedID(added);
    }
  }, [ordered]);

  useEffect(() => {
    if (!selected || selected.partial) return;
    const stamp = `${selected.id}\0${selected.body}`;
    if (loaded.current === stamp) return;
    const sameNote = loaded.current.startsWith(`${selected.id}\0`);
    const prompt = readPrompt(selected);
    loaded.current = stamp;
    setTitle(prompt.title);
    setTemplate(prompt.template);
    if (!sameNote) setValues({});
  }, [selected]);

  useEffect(() => () => window.clearTimeout(copyTimer.current), []);

  const names = useMemo(() => promptVariables(template), [template]);
  const filled = useMemo(() => fillPrompt(template, values), [template, values]);

  function save() {
    if (!selected || selected.partial) return;
    onSave(selected, title, template);
  }

  async function copyFilled() {
    const ok = await onCopy(filled);
    setCopy(ok ? 'copied' : 'failed');
    window.clearTimeout(copyTimer.current);
    copyTimer.current = window.setTimeout(() => setCopy('idle'), 1200);
  }

  return <div className="prompts">
    <section className="prompts-list panel" aria-label="Prompts">
      <div className="prompts-list-head">
        <p className="prompts-kicker">Prompts</p>
        <button type="button" className="prompts-button" onClick={onCreate}>New prompt</button>
      </div>
      {ordered.length === 0 ? <p className="prompts-muted">No prompts yet. Create one and write {'{{name}}'} where a value goes.</p> : <ul>
        {ordered.map(note => {
          const prompt = readPrompt(note);
          const count = promptVariables(prompt.template).length;
          return <li key={note.id}>
            <button type="button" className={note.id === selected?.id ? 'prompts-row selected' : 'prompts-row'} onClick={() => { loaded.current = ''; setSelectedID(note.id); }}>
              <span className="prompts-row-title">{prompt.title}</span>
              {note.partial ? <span className="prompts-muted">Loading</span> : count > 0 && <span className="prompts-count" aria-label={`${count} ${count === 1 ? 'variable' : 'variables'}`}>{count}</span>}
            </button>
          </li>;
        })}
      </ul>}
    </section>
    <section className="prompts-editor panel">
      <input className="prompts-title" aria-label="Prompt title" placeholder={untitledPrompt} value={title} disabled={!selected || !!selected.partial} onChange={event => setTitle(event.target.value)} />
      <p className="prompts-muted prompts-hint">Write {'{{name}}'} where a value goes. Each name becomes a field.</p>
      <textarea id="prompt-template" aria-label="Prompt" value={template} disabled={!selected || !!selected.partial} onChange={event => setTemplate(event.target.value)} />
      <div className="prompts-actions">
        {selected && <button type="button" className="prompts-button danger" onClick={() => onDelete(selected)}>Delete prompt</button>}
        <button type="button" className="prompts-button" onClick={save} disabled={!selected || selected.partial}>Save prompt</button>
      </div>
    </section>
    <aside className="prompts-fill panel" aria-label="Fill in">
      <h3>Fill in</h3>
      {names.length === 0
        ? <p className="prompts-muted">No {'{{variables}}'} in this prompt. Copy sends it as written.</p>
        : <div className="prompts-fields">
          {names.map(name => <label key={name} className="prompts-field">
            <span>{name}</span>
            <input aria-label={name} value={values[name] ?? ''} placeholder={`{{${name}}}`} onChange={event => setValues(current => ({ ...current, [name]: event.target.value }))} />
          </label>)}
        </div>}
      <pre className="prompts-preview" aria-label="Filled prompt">{filled}</pre>
      <button type="button" className="prompts-button prompts-copy" onClick={() => { void copyFilled(); }} disabled={!selected || !!selected.partial || !filled.trim()}>
        {copy === 'copied' ? 'Copied' : copy === 'failed' ? 'Could not copy' : 'Copy'}
      </button>
    </aside>
  </div>;
}
