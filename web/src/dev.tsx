import { useEffect, useRef, useState } from 'react';
import { chooseDevRoot, devEntries, devFolderSupported, devRead, devWrite, savedDevRoot, type DevEntry } from './devFiles.ts';
import { formatModified, type Note } from './library.ts';

function FolderMark() {
  return <svg className="dev-folder" viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M3 6a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z" /></svg>;
}

export function DevRows({ notes, selected, onOpen, watch }: {
  notes: Note[];
  selected: string;
  onOpen: (id: string, event: { shiftKey: boolean; metaKey: boolean; ctrlKey: boolean }) => void;
  watch: { current: (ids: string[]) => void };
}) {
  useEffect(() => { watch.current(notes.map(note => note.id)); }, [notes, watch]);
  return <div className="dev-list">{notes.map(note => <button type="button" className="dev-row" key={note.id} aria-current={selected === note.id ? 'true' : undefined} onClick={event => onOpen(note.id, event)}>
    <FolderMark />
    <span className="dev-name">{note.title}</span>
    <span className="dev-date">{formatModified(note.modified)}</span>
  </button>)}</div>;
}

export function DevBrowser({ project }: { project: string }) {
  const [entries, setEntries] = useState<DevEntry[] | null>(null);
  const [path, setPath] = useState('');
  const [filePath, setFilePath] = useState('');
  const [fileName, setFileName] = useState('');
  const [draft, setDraft] = useState('');
  const [kind, setKind] = useState<'empty' | 'text' | 'image' | 'binary'>('empty');
  const [imageURL, setImageURL] = useState('');
  const [message, setMessage] = useState(devFolderSupported() ? 'Choose the dev folder to open its files.' : 'This browser cannot edit local folders. Open the project on the Mac that has the folder.');
  const [status, setStatus] = useState('');
  const [ready, setReady] = useState(false);
  const loaded = useRef('');
  const imageRef = useRef('');
  const ticket = useRef(0);

  useEffect(() => { setPath(''); setFilePath(''); setEntries(null); setReady(false); }, [project]);

  async function root() {
    return savedDevRoot();
  }

  async function refresh(folder = path) {
    const handle = await root();
    if (!handle) { setEntries(null); setReady(false); return; }
    setReady(true);
    const listed = await devEntries(handle, project, folder);
    setEntries(listed);
    setMessage('');
    if (!folder && !filePath) {
      const readme = listed.find(entry => !entry.directory && /^readme(\.md)?$/i.test(entry.name));
      if (readme) await openFile(readme.path, readme.name, handle);
    }
  }

  useEffect(() => { void refresh(path).catch(error => setMessage(error instanceof Error ? error.message : 'The project folder could not be opened.')); }, [path, project]);

  async function grant() {
    try {
      await chooseDevRoot();
      setMessage('');
      await refresh('');
    } catch (error) {
      if (error instanceof DOMException && error.name === 'AbortError') return;
      setMessage(error instanceof Error ? error.message : 'The dev folder could not be opened.');
    }
  }

  function rememberImage(url: string) {
    if (imageRef.current) URL.revokeObjectURL(imageRef.current);
    imageRef.current = url;
    setImageURL(url);
  }

  async function openFile(relative: string, name: string, existing?: Awaited<ReturnType<typeof root>>) {
    const handle = existing ?? await root();
    if (!handle) return;
    const mine = ++ticket.current;
    setFilePath(relative);
    setFileName(name);
    const parent = relative.split('/').slice(0, -1).join('/');
    if (parent !== path) setPath(parent);
    try {
      const file = await devRead(handle, project, relative);
      if (ticket.current !== mine) return;
      if (file.text !== undefined) {
        loaded.current = file.text;
        setDraft(file.text);
        setKind('text');
        rememberImage('');
        setStatus('Saved in the project folder');
      } else if (file.imageURL) {
        setKind('image');
        setDraft('');
        rememberImage(file.imageURL);
        setStatus('');
      } else {
        setKind('binary');
        setDraft('');
        setStatus('');
        setMessage('This file can\'t be edited as text.');
      }
    } catch (error) {
      if (ticket.current === mine) setMessage(error instanceof Error ? error.message : 'That file could not be opened.');
    }
  }

  useEffect(() => {
    if (kind !== 'text' || !filePath || draft === loaded.current) return;
    const relative = filePath;
    const text = draft;
    const timer = window.setTimeout(() => {
      void (async () => {
        const handle = await root();
        if (!handle) return;
        try {
          await devWrite(handle, project, relative, text);
          loaded.current = text;
          setStatus('Saved in the project folder');
        } catch (error) {
          setStatus(error instanceof Error ? error.message : 'The file could not be saved.');
        }
      })();
    }, 400);
    return () => window.clearTimeout(timer);
  }, [draft, filePath, kind, project]);

  return <div className="repo-browser">
    <div className="repo-browser-bar">
      <span>{project}</span>
      {status && <span>{status}</span>}
      {devFolderSupported() && <button type="button" onClick={() => void grant()}>{ready ? 'Change dev folder' : 'Choose the dev folder'}</button>}
    </div>
    <div className="repo-editor">
      {fileName && <p className="repo-doc-name">{fileName}</p>}
      {kind === 'text'
        ? <textarea className="dev-file" aria-label="Project file" spellCheck={false} value={draft} onChange={event => { setStatus('Saving…'); setDraft(event.target.value); }} />
        : kind === 'image' && imageURL ? <img className="repo-preview" alt={fileName} src={imageURL} />
        : <p className="note-loading">{message}</p>}
    </div>
    <div className="repo-folder">
      {path && <p className="repo-crumb"><button type="button" onClick={() => setPath('')}>Root</button>{path.split('/').map((part, index, all) => <button type="button" key={`${index}-${part}`} onClick={() => setPath(all.slice(0, index + 1).join('/'))}>/ {part}</button>)}</p>}
      <div className="repo-files">{(entries ?? []).map(entry => <button type="button" key={entry.path} aria-current={!entry.directory && filePath === entry.path ? 'true' : undefined} onClick={() => entry.directory ? setPath(entry.path) : void openFile(entry.path, entry.name)}>{entry.directory ? <FolderMark /> : <span className="dev-file-mark" aria-hidden="true" />}{entry.name}</button>)}</div>
    </div>
  </div>;
}
