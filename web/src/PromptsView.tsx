import { useEffect, useMemo, useRef, useState } from 'react';
import type { Clip } from './clipboard.ts';
import type { Note } from './library.ts';
import { clipFor, fillPrompt, promptResults, promptVariables, readPrompt, resultCandidate, untitledPrompt } from './prompts.ts';

/** A filled-in prompt that was just copied, so the answer copied next can be saved under it. */
export type PromptCopy = { noteId: string; names: string[]; values: Record<string, string>; text: string; at: number };

/** How many recent copies a prompt field offers. */
const fillChoices = 5;

type Props = {
  notes: Note[];
  /** Clipboard history, newest first. */
  clips: Clip[];
  promptCopy: PromptCopy | null;
  onSave: (note: Note, title: string, template: string) => void;
  onCreate: () => void;
  onDelete: (note: Note) => void;
  /** Puts the text on the clipboard and in clipboard history. False when the browser refused. */
  onCopy: (text: string, copy: PromptCopy) => Promise<boolean>;
  onSaveResult: (copy: PromptCopy, result: string) => void;
  onDismissResult: () => void;
  /** Reads the clipboard after a click, for browsers that only allow it then. */
  onPasteResult: () => void;
};

function menuLabel(text: string): string {
  const line = text.replace(/\s+/g, ' ').trim();
  return line.length > 60 ? `${line.slice(0, 59)}…` : line;
}

export function PromptsView({ notes, clips, promptCopy, onSave, onCreate, onDelete, onCopy, onSaveResult, onDismissResult, onPasteResult }: Props) {
  const ordered = useMemo(() => [...notes].sort((a, b) => readPrompt(a).title.localeCompare(readPrompt(b).title)), [notes]);
  const [selectedID, setSelectedID] = useState(ordered[0]?.id ?? '');
  const selected = ordered.find(note => note.id === selectedID) ?? ordered[0];
  const [title, setTitle] = useState('');
  const [template, setTemplate] = useState('');
  const [values, setValues] = useState<Record<string, string>>({});
  const [copy, setCopy] = useState<'idle' | 'copied' | 'failed'>('idle');
  const [clipMenu, setClipMenu] = useState('');
  const loaded = useRef('');
  const knownIDs = useRef<string[] | null>(null);
  const copyTimer = useRef(0);
  const recent = useMemo(() => {
    const seen = new Set<string>();
    const texts: string[] = [];
    for (const clip of clips) {
      const text = clip.text.trim();
      if (!text || seen.has(text)) continue;
      seen.add(text);
      texts.push(text);
    }
    return texts;
  }, [clips]);
  const recentRef = useRef(recent);
  recentRef.current = recent;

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
    if (!sameNote) {
      const next: Record<string, string> = {};
      for (const name of promptVariables(prompt.template)) {
        const text = clipFor(name, recentRef.current);
        if (text) next[name] = text;
      }
      setValues(next);
    }
  }, [selected]);

  useEffect(() => () => window.clearTimeout(copyTimer.current), []);

  useEffect(() => {
    if (!clipMenu) return;
    const close = (event: PointerEvent) => {
      if (!(event.target instanceof Element) || !event.target.closest('.prompts-clip')) setClipMenu('');
    };
    const escape = (event: KeyboardEvent) => { if (event.key === 'Escape') setClipMenu(''); };
    document.addEventListener('pointerdown', close);
    document.addEventListener('keydown', escape);
    return () => { document.removeEventListener('pointerdown', close); document.removeEventListener('keydown', escape); };
  }, [clipMenu]);

  const names = useMemo(() => promptVariables(template), [template]);
  const filled = useMemo(() => fillPrompt(template, values), [template, values]);
  const pending = promptCopy && selected && promptCopy.noteId === selected.id ? promptCopy : null;
  const result = pending ? resultCandidate(pending, clips) : undefined;
  const results = selected && !selected.partial ? promptResults(selected.body) : '';
  const resultCount = results.split('\n').filter(line => line.startsWith('### ')).length;

  function save() {
    if (!selected || selected.partial) return;
    onSave(selected, title, template);
  }

  async function copyFilled() {
    if (!selected) return;
    const ok = await onCopy(filled, { noteId: selected.id, names, values, text: filled, at: Date.now() });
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
          {names.map(name => <div key={name} className="prompts-field">
            <span>{name}</span>
            <div className="prompts-input">
              <input aria-label={name} value={values[name] ?? ''} placeholder={`{{${name}}}`} onChange={event => setValues(current => ({ ...current, [name]: event.target.value }))} />
              <div className="prompts-clip">
                <button type="button" className="prompts-clip-button" aria-label={`Fill ${name} from clipboard`} aria-haspopup="menu" aria-expanded={clipMenu === name} onClick={() => setClipMenu(current => current === name ? '' : name)}>⧉</button>
                {clipMenu === name && <div className="prompts-clip-menu" role="menu">
                  {recent.length === 0
                    ? <p className="prompts-muted">Nothing copied yet</p>
                    : recent.slice(0, fillChoices).map(text => <button key={text} type="button" role="menuitem" onClick={() => { setValues(current => ({ ...current, [name]: text })); setClipMenu(''); }}>{menuLabel(text)}</button>)}
                </div>}
              </div>
            </div>
          </div>)}
        </div>}
      <pre className="prompts-preview" aria-label="Filled prompt">{filled}</pre>
      <button type="button" className="prompts-button prompts-copy" onClick={() => { void copyFilled(); }} disabled={!selected || !!selected.partial || !filled.trim()}>
        {copy === 'copied' ? 'Copied' : copy === 'failed' ? 'Could not copy' : 'Copy'}
      </button>
      {pending && (result
        ? <div className="prompts-result" role="group" aria-label="Save as result">
          <strong>Save as result?</strong>
          <p className="prompts-muted">{result.length > 280 ? `${result.slice(0, 279)}…` : result}</p>
          <div className="prompts-actions">
            <button type="button" className="prompts-button" onClick={onDismissResult}>Dismiss</button>
            <button type="button" className="prompts-button accent" onClick={() => onSaveResult(pending, result)}>Save result</button>
          </div>
        </div>
        : <div className="prompts-result waiting">
          <p className="prompts-muted">Copy the answer to save it under this prompt.</p>
          <div className="prompts-actions">
            <button type="button" className="prompts-button" onClick={onDismissResult}>Dismiss</button>
            <button type="button" className="prompts-button" onClick={onPasteResult}>Paste result</button>
          </div>
        </div>)}
      {results && <details className="prompts-results">
        <summary>Results ({resultCount})</summary>
        <pre>{results}</pre>
      </details>}
    </aside>
  </div>;
}
