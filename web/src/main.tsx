import { useEffect, useRef, useState } from 'react';
import { createRoot } from 'react-dom/client';
import Markdown from 'react-markdown';
import remarkGfm from 'remark-gfm';
import { connectCloud, emptySnapshot, errorCode, refreshNotes } from './cloud.ts';
import { isTrashed, matchesNote, noteFromFields, titleKey, wikiPattern, type Note } from './library.ts';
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
  const [source, setSource] = useState(false);
  const [draft, setDraft] = useState<{ id: string; body: string }>();
  const [page, setPage] = useState<'library' | 'note'>('library');
  const search = useRef<HTMLInputElement>(null);
  const refresh = useRef<() => void>(() => {});

  useEffect(() => {
    if (!cloudAvailable) return;
    let stopped = false, running = false, epoch = 0, nextFetch = 0, failures = 0;
    let session: AbortController | undefined;
    let snapshot = emptySnapshot();
    let interval: number | undefined;
    const clear = () => {
      epoch++;
      session?.abort();
      session = undefined;
      running = false;
      failures = 0;
      nextFetch = 0;
      snapshot = emptySnapshot();
      setNotes([]); setSelected(''); setDraft(undefined); setPage('library'); setFilter('all'); setQuery('');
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
        setStatus(snapshot.token ? 'Refreshing iCloud...' : 'Reading your iCloud library...');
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
        } finally {
          if (generation === epoch) running = false;
        }
      };
      refresh.current = () => { void update(); };
      interval = window.setInterval(onWake, 30_000);
      const signedIn = () => {
        if (stopped) return;
        clear();
        setDemo(false);
        session = new AbortController();
        setConnected(true);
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
    };
    window.addEventListener('keydown', shortcut);
    return () => window.removeEventListener('keydown', shortcut);
  }, []);

  const library = demo ? demoNotes : notes;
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
  const body = current ? draft?.id === current.id ? draft.body : current.body : '';
  const download = () => {
    if (!current) return;
    const url = URL.createObjectURL(new Blob([body], { type: 'text/markdown;charset=utf-8' }));
    const anchor = document.createElement('a');
    anchor.href = url; anchor.download = current.path.split('/').at(-1) || 'Note.md';
    anchor.click(); setTimeout(() => URL.revokeObjectURL(url), 1_000);
  };
  const nav = (id: string, label: string, icon: keyof typeof iconPaths) => <button key={id} type="button" className="nav" aria-pressed={filter === id} onClick={() => show(id)}><LibraryIcon name={icon} />{label}</button>;

  return <div className="shell" data-page={page}>
    <aside className="sidebar">
      <div className="brand"><div className="monogram" aria-hidden="true">D</div><div>Dear<span>NOTES</span></div></div>
      {active && <nav aria-label="Note collections">
        <h2>Library</h2>
        {nav('all', 'All notes', 'all')}{nav('pinned', 'Pinned', 'pinned')}{nav('tasks', 'To do', 'tasks')}{nav('trash', 'Trash', 'trash')}
        {!!folders.length && <h2>Folders</h2>}{folders.map(folder => nav(`folder:${folder}`, folder, 'folder'))}
        {!!tags.length && <h2>Tags</h2>}{tags.map(tag => nav(`tag:${tag}`, tag, 'tag'))}
      </nav>}
      <footer>{demo ? <button onClick={() => { setDemo(false); setPage('library'); setDraft(undefined); }}>Exit sample library</button> : 'iCloud read-only beta'}</footer>
    </aside>
    <div className="list" hidden={!active}>
      <label className="search"><span className="sr-only">Search notes</span><input ref={search} type="search" value={query} placeholder="Search notes" onChange={event => setQuery(event.target.value)} /><kbd aria-hidden="true">⌘ K</kbd></label>
      <div className="list-heading"><span>{visible.length} {visible.length === 1 ? 'note' : 'notes'}</span>{!demo && <button onClick={() => refresh.current()}>Refresh</button>}</div>
      {visible.map(note => <button className="note-row" type="button" key={note.id} aria-current={selected === note.id ? 'true' : undefined} onClick={() => open(note.id)}><strong>{note.pinned && <><LibraryIcon name="pinned" /><span className="sr-only">Pinned: </span></>}{note.title}</strong><small>{note.folder || 'Library'}</small><span>{note.body.split(/\r?\n/).filter(line => line.trim()).slice(1).join(' ').slice(0, 90)}</span></button>)}
      {!visible.length && <p className="empty">No matching notes.</p>}
    </div>
    <main>
      <header className="topbar">
        {active && <button className="back" onClick={() => setPage('library')}><span aria-hidden="true">‹ </span>Library</button>}
        <small role="status">{demo ? 'Sample library · draft edits stay in this tab' : status}</small>
        <div id="apple-sign-out-button" />
      </header>
      <section className="welcome" hidden={active}>
        <p className="eyebrow">YOUR NOTES, ON THE WEB</p><h1>A quiet place<br />for your thoughts.</h1>
        <p>Read the Dear notes you already keep in iCloud. Your library stays in your Apple Account, not on our servers.</p>
        <div id="apple-sign-in-button" /><button onClick={enterDemo}>Explore a sample library</button>
      </section>
      {active && current && <article>
        <div className="document-tools"><span>{current.path}</span><button aria-pressed={source} onClick={() => setSource(!source)}>{source ? 'Render Markdown' : 'Markdown source'}</button><button onClick={download}>Download .md</button></div>
        {source ? <textarea aria-label="Markdown source" readOnly={!demo} value={body} spellCheck={false} onChange={event => setDraft({ id: current.id, body: event.target.value })} /> :
          <Markdown remarkPlugins={[remarkGfm]} skipHtml components={{
            img: ({ alt }) => <span>[Image: {alt || 'attachment'}]</span>,
            a: ({ href, children }) => href && /^(https?:|mailto:)/i.test(href) ? <a href={href} target="_blank" rel="noopener noreferrer">{children}</a> : <span>{children}</span>,
          }}>{body}</Markdown>}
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
