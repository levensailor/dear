import { useEffect, useLayoutEffect, useMemo, useRef, useState, type CSSProperties, type PointerEvent as ReactPointerEvent } from 'react';
import type { Note } from './library.ts';
import { autoAddPageMarkers, fitFontSize, readSong, renderInlineMarkers, songTitleSize, splitByPageMarkers, tabNotes, type SongFields, type SongTabs, type TabNote, type TabPlacement } from './songs.ts';

const pillWidth = 32;
const pillHeight = 18;

/** Measures the name at the largest size, then scales it to the width the pill leaves it. */
function SongTitle({ text }: { text: string }) {
  const ref = useRef<HTMLSpanElement>(null);
  useLayoutEffect(() => {
    const element = ref.current;
    if (!element) return;
    const fit = () => {
      // Fractional widths: scrollWidth rounds, and a sub-pixel overflow still shows the ellipsis.
      const text = document.createRange();
      text.selectNodeContents(element);
      const available = element.getBoundingClientRect().width - 1;
      let size = songTitleSize.max;
      element.style.fontSize = `${size}px`;
      // System fonts change tracking with size, so one proportional step can still overflow.
      for (let pass = 0; pass < 4 && size > songTitleSize.min; pass++) {
        const natural = text.getBoundingClientRect().width;
        if (natural <= available) break;
        size = Math.max(songTitleSize.min, Math.min(size - 0.1, fitFontSize(available, natural, songTitleSize.min, size)));
        element.style.fontSize = `${size}px`;
      }
    };
    fit();
    const observer = new ResizeObserver(fit);
    observer.observe(element);
    return () => observer.disconnect();
  }, [text]);
  return <span ref={ref} className="songs-row-title">{text}</span>;
}

type Props = {
  notes: Note[];
  onSave: (note: Note, title: string, lyrics: string, fields: SongFields) => void;
  onCreate: () => void;
  onDelete: (note: Note) => void;
  onReorder: (ordered: Note[]) => void;
};

type Drag =
  | { kind: 'palette'; note: TabNote; pointerId: number; clientX: number; clientY: number }
  | { kind: 'placement'; placementId: string; pointerId: number; offsetX: number; offsetY: number; clientX: number; clientY: number; droppedOff: boolean }
  | { kind: 'song'; id: string };

export function SongsView({ notes, onSave, onCreate, onDelete, onReorder }: Props) {
  const ordered = useMemo(() => [...notes].sort((a, b) => readSong(a).fields.sort - readSong(b).fields.sort || a.title.localeCompare(b.title)), [notes]);
  const [selectedID, setSelectedID] = useState(ordered[0]?.id ?? '');
  const selected = ordered.find(note => note.id === selectedID) ?? ordered[0];
  const [title, setTitle] = useState('');
  const [lyrics, setLyrics] = useState('');
  const [fields, setFields] = useState<SongFields>({ startsOn: '', hidden: false, sort: 0, tabs: { version: 1, pages: [] } });
  const [pageIndex, setPageIndex] = useState(0);
  const [drag, setDrag] = useState<Drag | null>(null);
  const textarea = useRef<HTMLTextAreaElement | null>(null);
  const screen = useRef<HTMLDivElement | null>(null);
  const loaded = useRef('');
  const knownIDs = useRef<string[] | null>(null);

  useEffect(() => {
    const ids = ordered.map(note => note.id);
    const added = knownIDs.current?.find(id => !ids.includes(id)) ? undefined : ids.find(id => knownIDs.current && !knownIDs.current.includes(id));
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
    const song = readSong(selected);
    loaded.current = stamp;
    setTitle(song.title);
    setLyrics(song.lyrics);
    setFields(song.fields);
    setPageIndex(0);
  }, [selected]);

  const pages = useMemo(() => splitByPageMarkers(lyrics), [lyrics]);
  const safePage = Math.min(pageIndex, Math.max(pages.length - 1, 0));
  const currentPage = pages[safePage] ?? '';
  const lineCount = currentPage ? currentPage.split(/\r?\n/).length : 0;
  const dense = lineCount > 28 || currentPage.length > 850;
  const placements = fields.tabs.pages.find(page => page.pageIndex === safePage)?.notes ?? [];

  function save() {
    if (!selected || selected.partial) return;
    onSave(selected, title, lyrics, { ...fields, tabs: reconcile(fields.tabs, pages.length) });
  }

  function wrap(open: string, close = open) {
    const input = textarea.current;
    if (!input) return;
    const start = input.selectionStart;
    const end = input.selectionEnd;
    const picked = lyrics.slice(start, end);
    if (!picked) { input.focus(); return; }
    const wrapped = picked.startsWith(open) && picked.endsWith(close);
    const replacement = wrapped ? picked.slice(open.length, picked.length - close.length) : `${open}${picked}${close}`;
    const next = lyrics.slice(0, start) + replacement + lyrics.slice(end);
    setLyrics(next);
    requestAnimationFrame(() => {
      input.focus();
      input.setSelectionRange(start, start + replacement.length);
    });
  }

  function moveSong(targetID: string) {
    if (!drag || drag.kind !== 'song' || drag.id === targetID) return;
    const ids = ordered.map(note => note.id);
    const from = ids.indexOf(drag.id);
    const to = ids.indexOf(targetID);
    if (from < 0 || to < 0) return;
    const next = [...ordered];
    const [row] = next.splice(from, 1);
    next.splice(to, 0, row);
    onReorder(next);
  }

  function place(note: TabNote, clientX: number, clientY: number) {
    const rect = screen.current?.getBoundingClientRect();
    if (!rect || !inside(rect, clientX, clientY)) return;
    const point = normalize(rect, clientX, clientY);
    const placement: TabPlacement = { id: crypto.randomUUID(), note, x: point.x, y: point.y };
    setFields(current => ({ ...current, tabs: addPlacement(current.tabs, safePage, placement) }));
  }

  return <div className="songs">
    <section className="songs-list panel" aria-label="Songs">
      <div className="songs-list-head">
        <p className="songs-kicker">Songs</p>
        <button type="button" className="songs-button" onClick={onCreate}>New song</button>
      </div>
      {ordered.length === 0 ? <p className="songs-muted">No songs yet. Create the first one to shape pages for the iPhone.</p> : <ul>
        {ordered.map((note, index) => {
          const song = readSong(note);
          return <li key={note.id} onDragOver={event => event.preventDefault()} onDrop={() => moveSong(note.id)}>
            <button type="button" className={note.id === selected?.id ? 'songs-row selected' : 'songs-row'} draggable aria-label={`${song.title}, song ${index + 1}`} onClick={() => { loaded.current = ''; setSelectedID(note.id); }} onDragStart={() => setDrag({ kind: 'song', id: note.id })} onDragEnd={() => setDrag(current => current?.kind === 'song' ? null : current)}>
              <SongTitle text={song.title} />
              <span className="songs-row-index" aria-hidden="true">{index + 1}</span>
              {note.partial && <span className="songs-muted">Loading</span>}
            </button>
          </li>;
        })}
      </ul>}
    </section>
    <section className="songs-editor panel">
      <input className="songs-title" aria-label="Song title" placeholder="Untitled song" value={title} onChange={event => setTitle(event.target.value)} />
      <div className="songs-tools" aria-label="Lyrics formatting tools">
        <div className="songs-cues">
          <button type="button" className="songs-tool pink" onClick={() => wrap('**')}>Pink cue</button>
          <button type="button" className="songs-tool green" onClick={() => wrap('~~')}>Green cue</button>
          <button type="button" className="songs-tool" onClick={() => { setLyrics(autoAddPageMarkers(lyrics)); setPageIndex(0); }}>Auto add page breaks</button>
        </div>
        <div className="songs-palette" aria-label="Tab note palette">
          {tabNotes.map(note => <div key={note} role="button" className="songs-pill" aria-label={`Add ${note} to page ${safePage + 1}`} onPointerDown={event => startPalette(event, note)} onPointerMove={movePalette} onPointerUp={endPalette} onPointerCancel={endPalette}>{note}</div>)}
        </div>
      </div>
      <textarea id="song-lyrics" ref={textarea} aria-label="Lyrics" value={lyrics} disabled={!!selected?.partial} onChange={event => setLyrics(event.target.value)} />
      <div className="songs-actions">
        {selected && <button type="button" className="songs-button danger" onClick={() => onDelete(selected)}>Delete song</button>}
        <button type="button" className="songs-button" onClick={save} disabled={!selected || selected.partial}>Save lyrics</button>
      </div>
    </section>
    <aside className="songs-stage panel" aria-label="iPhone stage">
      <div className="songs-phone">
        <div className="songs-screen" ref={screen}>
          <div className="songs-lyrics" dangerouslySetInnerHTML={{ __html: renderInlineMarkers(currentPage) }} />
          {placements.map(placement => {
            const moving = drag?.kind === 'placement' && drag.placementId === placement.id;
            const style: CSSProperties = { left: `${placement.x * 100}%`, top: `${placement.y * 100}%` };
            return <div key={placement.id} role="button" className={`songs-pill placed${moving ? drag.droppedOff ? ' removing' : ' dragging' : ''}`} style={style} aria-label={`${placement.note} pill, drag to move or off-screen to remove`} onPointerDown={event => startPlacement(event, placement)} onPointerMove={movePlacement} onPointerUp={endPlacement} onPointerCancel={endPlacement}>{placement.note}</div>;
          })}
          <div className="songs-page-count">Page {Math.min(safePage + 1, pages.length)} / {pages.length}</div>
        </div>
      </div>
      <div className="songs-pages">
        <button type="button" className="songs-button quiet" disabled={safePage === 0} onClick={() => setPageIndex(value => Math.max(0, value - 1))}>Previous</button>
        <button type="button" className="songs-button quiet" disabled={safePage >= pages.length - 1} onClick={() => setPageIndex(value => Math.min(pages.length - 1, value + 1))}>Next</button>
      </div>
      <p className={dense ? 'songs-dense' : 'songs-muted'}>{lineCount} lines on this page{dense ? '. This may be too dense for the iPhone stage view.' : '. This should be readable if the lines stay short.'}</p>
    </aside>
    {drag?.kind === 'palette' && <div className="songs-pill ghost" aria-hidden="true" style={{ left: drag.clientX - pillWidth / 2, top: drag.clientY - pillHeight / 2 }}>{drag.note}</div>}
  </div>;

  function startPalette(event: ReactPointerEvent<HTMLDivElement>, note: TabNote) {
    event.currentTarget.setPointerCapture(event.pointerId);
    setDrag({ kind: 'palette', note, pointerId: event.pointerId, clientX: event.clientX, clientY: event.clientY });
    event.preventDefault();
  }

  function movePalette(event: ReactPointerEvent<HTMLDivElement>) {
    setDrag(current => current?.kind === 'palette' && current.pointerId === event.pointerId ? { ...current, clientX: event.clientX, clientY: event.clientY } : current);
  }

  function endPalette(event: ReactPointerEvent<HTMLDivElement>) {
    if (drag?.kind === 'palette' && drag.pointerId === event.pointerId) place(drag.note, event.clientX, event.clientY);
    if (event.currentTarget.hasPointerCapture(event.pointerId)) event.currentTarget.releasePointerCapture(event.pointerId);
    setDrag(current => current?.kind === 'palette' ? null : current);
  }

  function startPlacement(event: ReactPointerEvent<HTMLDivElement>, placement: TabPlacement) {
    const box = event.currentTarget.getBoundingClientRect();
    event.currentTarget.setPointerCapture(event.pointerId);
    setDrag({ kind: 'placement', placementId: placement.id, pointerId: event.pointerId, offsetX: event.clientX - box.left, offsetY: event.clientY - box.top, clientX: event.clientX, clientY: event.clientY, droppedOff: false });
    event.preventDefault();
  }

  function movePlacement(event: ReactPointerEvent<HTMLDivElement>) {
    if (!drag || drag.kind !== 'placement' || drag.pointerId !== event.pointerId) return;
    const rect = screen.current?.getBoundingClientRect() ?? null;
    const over = !!rect && inside(rect, event.clientX, event.clientY);
    setDrag({ ...drag, clientX: event.clientX, clientY: event.clientY, droppedOff: !over });
    if (over && rect) {
      const point = normalize(rect, event.clientX - drag.offsetX + pillWidth / 2, event.clientY - drag.offsetY + pillHeight / 2);
      setFields(current => ({ ...current, tabs: movePlacementTo(current.tabs, safePage, drag.placementId, point.x, point.y) }));
    }
  }

  function endPlacement(event: ReactPointerEvent<HTMLDivElement>) {
    if (drag?.kind === 'placement' && drag.pointerId === event.pointerId) {
      const rect = screen.current?.getBoundingClientRect() ?? null;
      if (!rect || !inside(rect, event.clientX, event.clientY)) {
        setFields(current => ({ ...current, tabs: dropPlacement(current.tabs, safePage, drag.placementId) }));
      }
    }
    if (event.currentTarget.hasPointerCapture(event.pointerId)) event.currentTarget.releasePointerCapture(event.pointerId);
    setDrag(current => current?.kind === 'placement' ? null : current);
  }
}

function inside(rect: DOMRect, x: number, y: number): boolean {
  return x >= rect.left && x <= rect.right && y >= rect.top && y <= rect.bottom;
}

function normalize(rect: DOMRect, centerX: number, centerY: number): { x: number; y: number } {
  const maxX = Math.max(rect.width - pillWidth, 1);
  const maxY = Math.max(rect.height - pillHeight, 1);
  const x = Math.min(maxX, Math.max(0, centerX - rect.left - pillWidth / 2));
  const y = Math.min(maxY, Math.max(0, centerY - rect.top - pillHeight / 2));
  return { x: x / Math.max(rect.width, 1), y: y / Math.max(rect.height, 1) };
}

function reconcile(tabs: SongTabs, pageCount: number): SongTabs {
  const pages = tabs.pages.filter(page => page.pageIndex < pageCount);
  return pages.length === tabs.pages.length ? tabs : { version: 1, pages };
}

function addPlacement(tabs: SongTabs, pageIndex: number, placement: TabPlacement): SongTabs {
  const index = tabs.pages.findIndex(page => page.pageIndex === pageIndex);
  if (index < 0) return { version: 1, pages: [...tabs.pages, { pageIndex, notes: [placement] }].sort((a, b) => a.pageIndex - b.pageIndex) };
  return { version: 1, pages: tabs.pages.map((page, i) => i === index ? { ...page, notes: [...page.notes, placement] } : page) };
}

function movePlacementTo(tabs: SongTabs, pageIndex: number, id: string, x: number, y: number): SongTabs {
  return { version: 1, pages: tabs.pages.map(page => page.pageIndex === pageIndex ? { ...page, notes: page.notes.map(note => note.id === id ? { ...note, x, y } : note) } : page) };
}

function dropPlacement(tabs: SongTabs, pageIndex: number, id: string): SongTabs {
  return { version: 1, pages: tabs.pages.map(page => page.pageIndex === pageIndex ? { ...page, notes: page.notes.filter(note => note.id !== id) } : page) };
}
