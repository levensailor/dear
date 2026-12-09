import { useEffect, useRef, useState, type CSSProperties } from 'react';
import { createRoot } from 'react-dom/client';
import Markdown from 'react-markdown';
import remarkGfm from 'remark-gfm';
import { connectCloud, emptySnapshot, errorCode, fetchAppearance, refreshNotes, saveAppearance, saveNote, fetchNote, type CloudAppearance } from './cloud.ts';
import { colors, defaults, resolveTheme, type Appearance } from './appearance.ts';
import { AppearancePanel } from './AppearancePanel.tsx';
import { formatMarkdown, toggleTask, type Format } from './format.ts';
import { conflictCopy, isTrashed, matchesNote, noteFromFields, titleKey, uniquePath, wikiPattern, type Note } from './library.ts';
import './style.css';

const apiToken = import.meta.env.VITE_CLOUDKIT_API_TOKEN?.trim();
const environment = import.meta.env.VITE_CLOUDKIT_ENVIRONMENT || 'development';
const containerID = import.meta.env.VITE_CLOUDKIT_CONTAINER || 'iCloud.com.levensailor.dear';
// Preview deployments must never connect to Production, even if given its build variables.
const cloudAvailable = !!apiToken && (environment !== 'production' || location.origin === 'https://dearnotes.app');
const demoNotes = [
  noteFromFields('field', 'Personal/Field Notes.md', '# Field Notes\n\nAn evening walk, the river after rain, and a few things worth keeping.\n\n## Before the next walk\n\n- [x] Clean the binoculars\n- [ ] Mark the footbridge on the map\n- [ ] Bring a pencil\n\nSee [[Reading List]] for the book about river birds.\n\n#outside/walks', Date.UTC(2026, 0, 14), true),
  noteFromFields('reading', 'Personal/Reading List.md', '# Reading List\n\n- *The Living Mountain*, Nan Shepherd\n- *The Peregrine*, J. A. Baker\n\n#books', Date.UTC(2026, 0, 13), false),
  noteFromFields('project', 'Projects/Studio.md', '# Studio\n\nIdeas for making the workspace a little quieter.\n\n| Next | Later |\n| --- | --- |\n| Desk lamp | Shelves |\n\n#projects', Date.UTC(2026, 0, 12), false),
];

const iconPaths = {
  all: 'M4 16l3-8h10l3 8v4H4z M4 16h5l1 2h4l1-2h5 M8 4h8',
  pinned: 'M9 3h6l-1 5 3 4v2H7v-2l3-4z M12 14v7',
  tasks: 'M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0z M8 12l3 3 5-6',
  trash: 'M4 6h16 M9 6V3h6v3 M6 6l1 15h10l1-15 M10 10v7 M14 10v7',
  folder: 'M3 6a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z',
  tag: 'M3 4h8l10 10-7 7L3 10z M7 8h.01',
};

function LibraryIcon({ name }: { name: keyof typeof iconPaths }) {
  return <svg className="library-icon" aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round"><path d={iconPaths[name]} /></svg>;
}

function App() {
  const [demo, setDemo] = useState(false);
  const [notes, setNotes] = useState<Note[]>([]);
  const [connected, setConnected] = useState(false);
  const [status, setStatus] = useState(cloudAvailable ? 'Connecting to iCloud...' : 'iCloud is not configured for this deployment.');
  const [filter, setFilter] = useState('all');
  const [query, setQuery] = useState('');
  const [selected, setSelected] = useState('');
  const [source, setSource] = useState(true);
  const [drafts, setDrafts] = useState<Record<string, string>>({});
  const [appearance, setAppearance] = useState(defaults);
  const [appearanceStatus, setAppearanceStatus] = useState('Changes stay in this tab.');
  const [dark, setDark] = useState(() => matchMedia('(prefers-color-scheme: dark)').matches);
  const [page, setPage] = useState<'library' | 'note'>('library');
  const search = useRef<HTMLInputElement>(null);
  const editor = useRef<HTMLTextAreaElement>(null);
  const refresh = useRef<() => void>(() => {});
  const persist = useRef<((note: Note, body: string) => Promise<Note | undefined>) | undefined>(undefined);
  const load = useRef<((id: string) => Promise<Note | undefined>) | undefined>(undefined);
  const draftsRef = useRef<Record<string, string>>({});
  const [saving, setSaving] = useState(false);
  // Version each draft started from, so a refresh that pulls a newer copy cannot be silently overwritten.
  const draftBase = useRef<Record<string, { tag?: string; body: string }>>({});
  const saveShortcut = useRef<() => void>(() => {});
  const pendingAppearance = useRef<Appearance | undefined>(undefined);

  useEffect(() => {
    const preference = matchMedia('(prefers-color-scheme: dark)');
    const update = () => setDark(preference.matches);
    preference.addEventListener('change', update);
    return () => preference.removeEventListener('change', update);
  }, []);

  useEffect(() => {
    if (!Object.keys(drafts).length) return;
    const warn = (event: BeforeUnloadEvent) => { event.preventDefault(); event.returnValue = ''; };
    window.addEventListener('beforeunload', warn);
    return () => window.removeEventListener('beforeunload', warn);
  }, [drafts]);

  useEffect(() => {
    if (!cloudAvailable) return;
    let stopped = false, running = false, epoch = 0, nextFetch = 0, failures = 0;
    let session: AbortController | undefined;
    let snapshot = emptySnapshot();
    let cloudAppearance: CloudAppearance | undefined;
    let appearanceLoaded = false;
    let interval: number | undefined;
    const clear = () => {
      epoch++;
      session?.abort();
      session = undefined;
      running = false;
      failures = 0;
      nextFetch = 0;
      snapshot = emptySnapshot();
      cloudAppearance = undefined; appearanceLoaded = false; pendingAppearance.current = undefined;
      setAppearance(defaults); setAppearanceStatus('Changes stay in this tab.');
      setNotes([]); setSelected(''); draftsRef.current = {}; setDrafts({}); draftBase.current = {}; setPage('library'); setFilter('all'); setQuery('');
      setConnected(false);
    };
    const onWake = () => refresh.current();
    const onVisible = () => { if (!document.hidden) onWake(); };
    void connectCloud(apiToken!, environment, containerID).then(container => {
      if (stopped) return;
      const update = async () => {
        if (!session || stopped || running || document.hidden || Date.now() < nextFetch) return;
        if (!navigator.onLine) { setStatus('Offline. Reconnect to refresh iCloud notes.'); return; }
        const generation = epoch;
        running = true;
        if (!snapshot.token) setStatus('Reading your iCloud library...');
        try {
          const next = await refreshNotes(container.privateCloudDatabase, snapshot, session.signal);
          if (stopped || generation !== epoch) return;
          snapshot = next;
          failures = 0;
          setNotes([...next.notes.values()]);
          setStatus('Up to date with iCloud');
        } catch (error) {
          if (stopped || generation !== epoch) return;
          const code = errorCode(error);
          if (['AUTHENTICATION_REQUIRED', 'NOT_AUTHENTICATED', 'AUTHENTICATION_FAILED'].includes(code)) {
            clear();
            setStatus('iCloud session expired. Reload this page to sign in again.');
          } else if (code === 'ZONE_NOT_FOUND') {
            snapshot = emptySnapshot();
            setNotes([]);
            setStatus('No Dear library found in this iCloud environment. Check that the native app has synced.');
          } else {
            failures++;
            nextFetch = Date.now() + Math.min(120_000, 5_000 * 2 ** failures);
            setStatus('Could not complete iCloud sync. Try refreshing in a moment.');
          }
        }
        if (stopped || generation !== epoch) return;
        try {
          const pending = pendingAppearance.current;
          const database = container.privateCloudDatabase;
          const previous = cloudAppearance;
          const remote = await fetchAppearance(database);
          if (stopped || generation !== epoch) return;
          cloudAppearance = remote;
          if (pending && pending === pendingAppearance.current) {
            if (appearanceLoaded && previous?.tag !== remote?.tag) {
              pendingAppearance.current = undefined;
              setAppearance(remote?.value ?? defaults);
              setAppearanceStatus('Appearance changed on another device. Your unsynced change was not saved.');
            } else {
              const saved = await saveAppearance(database, pending, remote?.tag);
              if (stopped || generation !== epoch) return;
              cloudAppearance = saved;
              if (pendingAppearance.current === pending) {
                pendingAppearance.current = undefined;
                setAppearanceStatus('Appearance synced with iCloud');
              }
            }
          } else if (!pendingAppearance.current && remote) {
            setAppearance(remote.value);
            setAppearanceStatus('Appearance synced with iCloud');
          } else if (!pendingAppearance.current) {
            setAppearanceStatus('Appearance can sync with iCloud once configured.');
          }
          appearanceLoaded = true;
        } catch {
          if (!stopped && generation === epoch) setAppearanceStatus('Appearance not synced. Check the CloudKit appearance setup or retry.');
        } finally {
          if (generation === epoch) running = false;
        }
      };
      refresh.current = () => { void update(); };
      persist.current = async (note, body) => {
        if (!session) throw new Error('Not signed in');
        const generation = epoch;
        const saved = await saveNote(container.privateCloudDatabase, note, body);
        if (stopped || generation !== epoch) return;
        snapshot = { ...snapshot, notes: new Map(snapshot.notes).set(saved.id, saved) };
        setNotes([...snapshot.notes.values()]);
        return saved;
      };
      load.current = id => fetchNote(container.privateCloudDatabase, id);
      // Near-real-time: an incremental zone fetch is cheap, so poll often while the tab is visible.
      interval = window.setInterval(onWake, 4_000);
      const signedIn = () => {
        if (stopped) return;
        clear();
        setDemo(false);
        session = new AbortController();
        setConnected(true);
        setAppearanceStatus('Checking iCloud appearance...');
        void update();
        void container.whenUserSignsOut().then(() => {
          if (stopped) return;
          clear();
          void watchAuth();
        }).catch(authFailed);
      };
      const authFailed = () => { if (!stopped) { clear(); setStatus('iCloud sign-in could not be completed. Reload to try again.'); } };
      const watchAuth = async () => {
        try {
          const identity = await container.setUpAuth();
          if (stopped) return;
          if (identity) { signedIn(); return; }
          setStatus('Sign in with the Apple Account you use for Dear.');
          await container.whenUserSignsIn();
          signedIn();
        } catch { authFailed(); }
      };
      void watchAuth();
    }).catch(() => { if (!stopped) setStatus('Unable to load CloudKit. Reload to try again.'); });
    window.addEventListener('focus', onWake);
    window.addEventListener('online', onWake);
    document.addEventListener('visibilitychange', onVisible);
    return () => {
      stopped = true; session?.abort(); clearInterval(interval);
      window.removeEventListener('focus', onWake);
      window.removeEventListener('online', onWake);
      document.removeEventListener('visibilitychange', onVisible);
    };
  }, []);

  useEffect(() => {
    const shortcut = (event: KeyboardEvent) => {
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 'k') {
        event.preventDefault(); setPage('library'); requestAnimationFrame(() => search.current?.focus());
      }
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 's') { event.preventDefault(); saveShortcut.current(); }
    };
    window.addEventListener('keydown', shortcut);
    return () => window.removeEventListener('keydown', shortcut);
  }, []);

  const library = demo ? demoNotes : notes;
  const notesRef = useRef(library); notesRef.current = library;
  const active = demo || connected;
  const current = library.find(note => note.id === selected);
  const visible = library.filter(note => matchesNote(note, filter, query)).sort((a, b) => Number(b.pinned) - Number(a.pinned) || b.modified - a.modified);
  const folders = [...new Set(library.filter(note => !isTrashed(note)).flatMap(({ folder }) => {
    const parts = folder ? folder.split('/') : [];
    return parts.map((_, i) => parts.slice(0, i + 1).join('/'));
  }))].sort();
  const tags = [...new Set(library.filter(note => !isTrashed(note)).flatMap(note => note.tags.flatMap(tag => {
    const parts = tag.split('/');
    return parts.map((_, i) => parts.slice(0, i + 1).join('/'));
  })))].sort();
  const open = (id: string) => { setSelected(id); setPage('note'); };
  const show = (id: string) => { setFilter(id); setQuery(''); setPage('library'); };
  const enterDemo = () => { setDemo(true); setFilter('all'); setQuery(''); open(demoNotes[0].id); };
  const hasDraft = !!current && Object.hasOwn(drafts, current.id);
  const body = current ? hasDraft ? drafts[current.id] : current.body : '';
  const theme = resolveTheme(appearance, dark);
  const style = {
    ...Object.fromEntries(colors.map(key => [`--dear-${key}`, theme[key]])),
    '--editor-font': ({ System: 'system-ui', Serif: 'Georgia, serif', Mono: 'ui-monospace, monospace' } as Record<string, string>)[appearance.fontName] ?? `"${appearance.fontName}", system-ui`,
    '--editor-size': `${appearance.fontSize}px`, '--editor-spacing': `${appearance.lineSpacing}px`,
    colorScheme: theme.isDark ? 'dark' : 'light',
  } as CSSProperties;
  const changeAppearance = (value: Appearance) => {
    setAppearance(value);
    if (!connected) return;
    pendingAppearance.current = value;
    setAppearanceStatus('Saving appearance...');
  };
  useEffect(() => {
    if (!pendingAppearance.current || !connected) return;
    const timer = setTimeout(() => refresh.current(), 400);
    return () => clearTimeout(timer);
  }, [appearance, connected]);
  const editDraft = (value: string) => {
    if (!current) return;
    if (!Object.hasOwn(draftsRef.current, current.id)) draftBase.current[current.id] ??= { tag: current.changeTag, body: current.body };
    const next = { ...draftsRef.current };
    if (value === draftBase.current[current.id]?.body && !flushing.current.has(current.id)) { delete next[current.id]; delete draftBase.current[current.id]; }
    else next[current.id] = value;
    draftsRef.current = next; setDrafts(next);
  };
  const flushing = useRef(new Set<string>());
  const dropDraft = (id: string, text: string) => {
    if (draftsRef.current[id] !== text) return false;
    const next = { ...draftsRef.current }; delete next[id]; delete draftBase.current[id];
    draftsRef.current = next; setDrafts(next);
    return true;
  };
  // Autosave one note. Mirrors the native Conflict rules: if only this tab changed, send it; if another device also
  // changed the text, keep what is being typed here and save the other device's version as a "(conflict copy)" note.
  const flush = async (id: string) => {
    if (demo || !persist.current || flushing.current.has(id)) return;
    flushing.current.add(id);
    setSaving(true);
    try {
      for (let attempt = 0; attempt < 5 && Object.hasOwn(draftsRef.current, id); attempt++) {
        const text = draftsRef.current[id], base = draftBase.current[id];
        const note = notesRef.current.find(candidate => candidate.id === id);
        if (!note || !base) return;
        try {
          const saved = await persist.current({ ...note, changeTag: base.tag }, text);
          if (!saved) return;
          if (!dropDraft(id, text)) draftBase.current[id] = { tag: saved.changeTag, body: text };
          setStatus('Saved to iCloud');
          continue;
        } catch (error) {
          if (errorCode(error) !== 'CONFLICT') throw error;
        }
        const server = await load.current?.(id);
        if (!server) { setStatus('This note was deleted on another device. Download your text to keep it.'); return; }
        if (server.body !== base.body && server.body !== text) {
          const copy = noteFromFields(crypto.randomUUID().toUpperCase(), uniquePath(notesRef.current, server.folder, `${server.title.replace(/[/:\\?*"<>|]/g, '-').replace(/^[. ]+|[. ]+$/g, '').slice(0, 60) || 'Untitled'} (conflict copy)`),
            '', Date.now(), false);
          await persist.current(copy, conflictCopy(server.body));
          setStatus('Also edited on another device: that version was saved as a conflict copy.');
        }
        draftBase.current[id] = { tag: server.changeTag, body: server.body };
      }
    } catch (error) {
      const code = errorCode(error);
      setStatus(['AUTHENTICATION_REQUIRED', 'NOT_AUTHENTICATED', 'AUTHENTICATION_FAILED'].includes(code)
        ? 'iCloud session expired. Download your edits, then reload to sign in again.' : 'Could not save to iCloud. Retrying when you edit again.');
    } finally { flushing.current.delete(id); setSaving(flushing.current.size > 0); }
  };
  useEffect(() => {
    if (demo || !connected) return;
    const ids = Object.keys(drafts).filter(id => !flushing.current.has(id));
    if (!ids.length) return;
    const timer = setTimeout(() => ids.forEach(id => void flush(id)), 700);
    return () => clearTimeout(timer);
  });
  const format = (action: Format) => {
    const input = editor.current;
    if (!input) return;
    const edit = formatMarkdown(input.value, input.selectionStart, input.selectionEnd, action);
    editDraft(edit.text);
    requestAnimationFrame(() => { if (editor.current === input) { input.focus(); input.setSelectionRange(edit.start, edit.end); } });
  };
  saveShortcut.current = () => Object.keys(draftsRef.current).forEach(id => void flush(id));
  const createNote = async () => {
    if (demo || !persist.current) return;
    const folder = filter.startsWith('folder:') ? filter.slice(7) : '';
    // Upper-case UUID record names match the native apps' note IDs; no change tag means CloudKit creates, never overwrites.
    const note = noteFromFields(crypto.randomUUID().toUpperCase(), uniquePath(library, folder), '', Date.now(), false);
    setSaving(true); setStatus('Creating note...');
    try {
      await persist.current(note, '');
      if (filter === 'trash' || filter === 'pinned' || filter === 'tasks' || filter.startsWith('tag:')) setFilter('all');
      setQuery(''); setSource(true); open(note.id);
      setStatus('Note created in iCloud');
      requestAnimationFrame(() => editor.current?.focus());
    } catch { setStatus('Could not create the note in iCloud. Try again.'); }
    finally { setSaving(false); }
  };
  const download = () => {
    if (!current) return;
    const url = URL.createObjectURL(new Blob([body], { type: 'text/markdown;charset=utf-8' }));
    const anchor = document.createElement('a');
    anchor.href = url; anchor.download = current.path.split('/').at(-1) || 'Note.md';
    anchor.click(); setTimeout(() => URL.revokeObjectURL(url), 1_000);
  };
  const nav = (id: string, label: string, icon: keyof typeof iconPaths) => <button key={id} type="button" className="nav" aria-pressed={filter === id} onClick={() => show(id)}><LibraryIcon name={icon} />{label}</button>;

  return <div className="shell" data-page={page} style={style}>
    <aside className="sidebar">
      <div className="brand"><img className="monogram" src="/deer.svg" alt="" width="40" height="40" /><div>Dear<span>NOTES</span></div></div>
      {active && <nav aria-label="Note collections">
        <h2>Library</h2>
        {nav('all', 'All notes', 'all')}{nav('pinned', 'Pinned', 'pinned')}{nav('tasks', 'To do', 'tasks')}{nav('trash', 'Trash', 'trash')}
        {!!folders.length && <h2>Folders</h2>}{folders.map(folder => nav(`folder:${folder}`, folder, 'folder'))}
        {!!tags.length && <h2>Tags</h2>}{tags.map(tag => nav(`tag:${tag}`, tag, 'tag'))}
      </nav>}
      <footer>{demo ? <button onClick={() => { if (Object.keys(drafts).length && !confirm('Discard sample drafts?')) return; setDemo(false); setPage('library'); draftsRef.current = {}; setDrafts({}); }}>Exit sample library</button> : 'iCloud beta'}</footer>
    </aside>
    <div className="list" hidden={!active}>
      <label className="search"><span className="sr-only">Search notes</span><input ref={search} type="search" value={query} placeholder="Search notes" onChange={event => setQuery(event.target.value)} /><kbd aria-hidden="true">⌘ K</kbd></label>
      <div className="list-heading"><span>{visible.length} {visible.length === 1 ? 'note' : 'notes'}</span>{!demo && <span><button onClick={() => void createNote()} disabled={saving}>New note</button> <button onClick={() => refresh.current()}>Refresh</button></span>}</div>
      {visible.map(note => <button className="note-row" type="button" key={note.id} aria-current={selected === note.id ? 'true' : undefined} onClick={() => open(note.id)}><strong>{note.pinned && <><LibraryIcon name="pinned" /><span className="sr-only">Pinned: </span></>}{note.title}</strong><small>{note.folder || 'Library'}</small><span>{note.body.split(/\r?\n/).filter(line => line.trim()).slice(1).join(' ').slice(0, 90)}</span></button>)}
      {!visible.length && <p className="empty">No matching notes.</p>}
    </div>
    <main>
      <header className="topbar">
        {active && <button className="back" onClick={() => setPage('library')}><span aria-hidden="true">‹ </span>Library</button>}
        <small role="status">{demo ? 'Sample library · draft edits stay in this tab' : status}</small>
        {active && <AppearancePanel value={appearance} theme={theme} status={appearanceStatus} change={changeAppearance} />}
        <div id="apple-sign-out-button" onClickCapture={event => {
          if (Object.keys(drafts).length && !confirm('Sign out and discard local drafts? Download them first to keep your edits.')) {
            event.preventDefault(); event.stopPropagation();
          }
        }} />
      </header>
      <section className="welcome" hidden={active}>
        <p className="eyebrow">YOUR NOTES, ON THE WEB</p><h1>A quiet place<br />for your thoughts.</h1>
        <p>Read and edit the Dear notes you already keep in iCloud. Your library stays in your Apple Account, not on our servers.</p>
        <div id="apple-sign-in-button" /><button onClick={enterDemo}>Explore a sample library</button>
      </section>
      {active && current && <article>
        <div className="document-tools"><span>{current.path}</span>{!demo && <small aria-live="polite">{saving ? 'Saving…' : hasDraft ? 'Edited' : 'Saved'}</small>}<button aria-pressed={!source} onClick={() => setSource(!source)}>{source ? 'Preview' : 'Edit'}</button><button onClick={download}>Download .md</button></div>
        {source ? <>
          {demo && <p className="draft-status">Sample draft · edits stay in this tab</p>}
          <div className="format-toolbar" role="group" aria-label="Markdown formatting">
            <select aria-label="Heading" value="" onChange={event => format(event.target.value as Format)}>
              <option value="" disabled>Heading</option><option value="0">Body text</option>
              {[1, 2, 3, 4, 5, 6].map(level => <option key={level} value={level}>Heading {level}</option>)}
            </select>
            {([['Bold', 'bold'], ['Italic', 'italic'], ['Code', 'code'], ['Quote', 'quote'], ['Checklist', 'checklist'], ['Table', 'table']] as const).map(([label, action]) =>
              <button key={action} type="button" onMouseDown={event => event.preventDefault()} onClick={() => format(action)}>{label}</button>)}
          </div>
          <textarea ref={editor} aria-label="Markdown source" value={body} spellCheck={false} onChange={event => editDraft(event.target.value)} onKeyDown={event => {
            if ((event.metaKey || event.ctrlKey) && ['b', 'i'].includes(event.key.toLowerCase())) {
              event.preventDefault(); format(event.key.toLowerCase() === 'b' ? 'bold' : 'italic');
            }
          }} />
        </> : <div className="markdown-body" title="Double-click to edit" onDoubleClick={event => {
          if ((event.target as Element).closest('a, button')) return;
          setSource(true); requestAnimationFrame(() => editor.current?.focus());
        }}>
          
          <Markdown remarkPlugins={[remarkGfm]} skipHtml components={{
            img: ({ alt }) => <span>[Image: {alt || 'attachment'}]</span>,
            a: ({ href, children }) => href && /^(https?:|mailto:)/i.test(href) ? <a href={href} target="_blank" rel="noopener noreferrer">{children}</a> : <span>{children}</span>,
            li: ({ node, children, ...props }) => {
              const offset = node?.position?.start.offset;
              const updated = offset === undefined ? body : toggleTask(body, offset);
              return <li {...props} onClick={event => {
                const task = (event.target as Element).closest('button[data-task]');
                if (updated !== body && task?.closest('li') === event.currentTarget) editDraft(updated);
              }}>{children}</li>;
            },
            input: ({ type, checked }) => type === 'checkbox' ?
              <button type="button" role="checkbox" aria-checked={!!checked} aria-label="Task" className="task-box" data-task="">{checked ? '✓' : ''}</button> : null,
          }}>{body}</Markdown></div>}
        {current.links.length > 0 && <div className="related"><h2>Wiki links</h2>{[...new Set([...body.matchAll(wikiPattern())].map(match => match[1]))].map(target => {
          const note = library.find(candidate => !isTrashed(candidate) && titleKey(candidate.title) === titleKey(target));
          return note ? <button key={target} onClick={() => open(note.id)}>{target}</button> : <span key={target}>{target} (not found)</span>;
        })}</div>}
        {library.some(note => !isTrashed(note) && note.links.includes(titleKey(current.title))) && <div className="related"><h2>Backlinks</h2>{library.filter(note => !isTrashed(note) && note.links.includes(titleKey(current.title))).map(note => <button key={note.id} onClick={() => open(note.id)}>{note.title}</button>)}</div>}
      </article>}
      {active && !current && <section className="welcome"><p className="eyebrow">DEAR NOTES</p><h1>Open a note.</h1><p>Choose a note from your library, or search by title, tag, or text.</p></section>}
    </main>
  </div>;
}

createRoot(document.getElementById('root')!).render(<App />);
