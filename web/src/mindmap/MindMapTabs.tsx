import { useCallback, useEffect, useLayoutEffect, useRef, useState, type DragEvent, type KeyboardEvent, type ReactNode } from 'react';
import type { Note } from '../library.ts';
import type { MapTab } from './tabs.ts';

type Props = {
  folder: string;
  tabs: MapTab<Note>[];
  closed: MapTab<Note>[];
  /** Makes a map at the end of the row and resolves to its note id. */
  onNew: () => Promise<string | undefined>;
  onClose: (note: Note) => Promise<unknown>;
  onReopen: (id: string) => Promise<unknown>;
  onRename: (note: Note, name: string) => Promise<unknown>;
  onMove: (id: string, index: number) => Promise<unknown>;
  render: (tab: MapTab<Note>, editRoot: boolean, doneEditingRoot: () => void) => ReactNode;
};

const dragType = 'application/x-dear-map-tab';
const undoMs = 6000;
const selectedKey = (folder: string) => `dear.mindmap.tab.${folder}`;

function rememberedTab(folder: string): string {
  try { return localStorage.getItem(selectedKey(folder)) ?? ''; } catch { return ''; }
}

function editable(target: EventTarget | null): boolean {
  const el = target as HTMLElement | null;
  return !!el && (el.isContentEditable || ['INPUT', 'TEXTAREA', 'SELECT'].includes(el.tagName));
}

/**
 * A Mind Map integration's maps as browser-style tabs above the canvas, the same row the Mac and iPhone show. Browsers
 * keep Control-T, Control-W, Control-Tab, and Control-1 to 9 for their own tabs, so the map shortcuts use Option or Alt.
 */
export function MindMapTabs({ folder, tabs, closed, onNew, onClose, onReopen, onRename, onMove, render }: Props) {
  const [selectedID, setSelectedID] = useState(() => rememberedTab(folder));
  const [editRootID, setEditRootID] = useState('');
  const [renamingID, setRenamingID] = useState('');
  const [renameDraft, setRenameDraft] = useState('');
  const [undo, setUndo] = useState<{ id: string; name: string } | null>(null);
  const [dropAt, setDropAt] = useState<number | null>(null);
  const [edges, setEdges] = useState({ left: false, right: false });
  const [reopenOpen, setReopenOpen] = useState(false);
  const stripRef = useRef<HTMLDivElement>(null);
  const tabRefs = useRef(new Map<string, HTMLButtonElement>());
  const draggingID = useRef('');
  const renameDone = useRef(false);
  const current = tabs.find(tab => tab.id.toUpperCase() === selectedID.toUpperCase()) ?? tabs[0];
  const panelID = `mindmap-panel-${folder.replace(/[^A-Za-z0-9_-]/g, '-')}`;

  useEffect(() => { setSelectedID(rememberedTab(folder)); setRenamingID(''); setUndo(null); }, [folder]);

  const select = useCallback((id: string, focus = false) => {
    setSelectedID(id);
    try { localStorage.setItem(selectedKey(folder), id); } catch { /* private mode keeps no tab */ }
    if (focus) requestAnimationFrame(() => tabRefs.current.get(id)?.focus());
  }, [folder]);

  const measure = useCallback(() => {
    const strip = stripRef.current;
    if (!strip) return;
    const left = strip.scrollLeft > 1;
    const right = strip.scrollLeft + strip.clientWidth < strip.scrollWidth - 1;
    setEdges(prev => (prev.left === left && prev.right === right ? prev : { left, right }));
  }, []);

  useLayoutEffect(() => {
    measure();
    const strip = stripRef.current;
    if (!strip || typeof ResizeObserver === 'undefined') return;
    const observer = new ResizeObserver(measure);
    observer.observe(strip);
    return () => observer.disconnect();
  }, [measure, tabs.length]);

  useEffect(() => {
    if (current) tabRefs.current.get(current.id)?.scrollIntoView?.({ block: 'nearest', inline: 'nearest' });
  }, [current?.id]);

  useEffect(() => {
    if (!undo) return;
    const timer = window.setTimeout(() => setUndo(null), undoMs);
    return () => window.clearTimeout(timer);
  }, [undo]);

  const newTab = useCallback(async () => {
    const id = await onNew();
    if (!id) return;
    setEditRootID(id);
    select(id);
  }, [onNew, select]);

  const close = useCallback(async (tab: MapTab<Note>) => {
    if (!window.confirm(`Close “${tab.name}”? The map and its branches move to the Trash on every device. Restore it from the Trash, or choose Undo, to bring the tab back.`)) return;
    const index = tabs.findIndex(item => item.id === tab.id);
    const neighbor = tabs[index + 1] ?? tabs[index - 1];
    if (current?.id === tab.id && neighbor) select(neighbor.id);
    setUndo({ id: tab.id, name: tab.name });
    await onClose(tab.note);
  }, [tabs, current?.id, onClose, select]);

  const reopen = useCallback(async (id: string) => {
    setUndo(null);
    setReopenOpen(false);
    select(id);
    await onReopen(id);
  }, [onReopen, select]);

  const doneEditingRoot = useCallback(() => setEditRootID(''), []);

  const startRename = (tab: MapTab<Note>) => {
    renameDone.current = false;
    setRenameDraft(tab.name);
    setRenamingID(tab.id);
  };

  const cancelRename = () => {
    renameDone.current = true;
    setRenamingID('');
  };

  const commitRename = (tab: MapTab<Note>) => {
    if (renameDone.current) return;
    renameDone.current = true;
    setRenamingID('');
    const next = renameDraft.trim().replace(/\s+/g, ' ');
    if (next && next !== tab.name && !tab.note.partial) void onRename(tab.note, next);
  };

  const step = useCallback((by: number) => {
    if (!tabs.length || !current) return;
    const index = tabs.findIndex(tab => tab.id === current.id);
    select(tabs[(index + by + tabs.length) % tabs.length].id, true);
  }, [tabs, current, select]);

  const jump = useCallback((number: number) => {
    const tab = number === 9 ? tabs.at(-1) : tabs[number - 1];
    if (tab) select(tab.id, true);
  }, [tabs, select]);

  useEffect(() => {
    const onKey = (event: globalThis.KeyboardEvent) => {
      if (!event.altKey || event.ctrlKey || event.metaKey || event.defaultPrevented || editable(event.target)) return;
      const digit = /^Digit([1-9])$/.exec(event.code);
      if (event.code === 'KeyT' && event.shiftKey) { if (closed[0]) void reopen(closed[0].id); }
      else if (event.code === 'KeyT') void newTab();
      else if (event.code === 'KeyW' && !event.shiftKey) { if (current) void close(current); }
      else if (event.code === 'BracketRight') step(1);
      else if (event.code === 'BracketLeft') step(-1);
      else if (digit && !event.shiftKey) jump(Number(digit[1]));
      else return;
      event.preventDefault();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [closed, current, newTab, close, reopen, step, jump]);

  const tabKey = (event: KeyboardEvent<HTMLButtonElement>, tab: MapTab<Note>, index: number) => {
    const move = event.key === 'ArrowRight' ? 1 : event.key === 'ArrowLeft' ? -1 : 0;
    if (move && event.altKey && event.shiftKey) {
      event.preventDefault();
      void onMove(tab.id, index + move);
      requestAnimationFrame(() => tabRefs.current.get(tab.id)?.focus());
    } else if (move) {
      event.preventDefault();
      step(move);
    } else if (event.key === 'Home' || event.key === 'End') {
      event.preventDefault();
      const target = event.key === 'Home' ? tabs[0] : tabs.at(-1);
      if (target) select(target.id, true);
    } else if (event.key === 'F2') {
      event.preventDefault();
      startRename(tab);
    } else if (event.key === 'Delete' || event.key === 'Backspace') {
      event.preventDefault();
      void close(tab);
    }
  };

  const dropIndex = (event: DragEvent<HTMLElement>, index: number) => {
    const box = event.currentTarget.getBoundingClientRect();
    return event.clientX > box.left + box.width / 2 ? index + 1 : index;
  };

  const drop = (event: DragEvent<HTMLElement>, slot: number) => {
    event.preventDefault();
    setDropAt(null);
    const id = event.dataTransfer.getData(dragType) || draggingID.current;
    draggingID.current = '';
    const from = tabs.findIndex(tab => tab.id === id);
    if (from < 0) return;
    void onMove(id, from < slot ? slot - 1 : slot);
  };

  const scrollBy = (direction: number) => {
    const strip = stripRef.current;
    if (strip) strip.scrollBy({ left: direction * strip.clientWidth * 0.7, behavior: 'smooth' });
  };

  return (
    <div className="mindmap-tabs">
      <div className="mindmap-tabbar" data-fade-left={edges.left || undefined} data-fade-right={edges.right || undefined}>
        {edges.left && <button type="button" className="mindmap-tab-scroll" aria-label="Scroll maps left" tabIndex={-1} onClick={() => scrollBy(-1)}>‹</button>}
        <div
          ref={stripRef}
          className="mindmap-tab-strip"
          role="tablist"
          aria-label="Mind maps"
          onScroll={measure}
          onDragOver={event => { if (event.target === event.currentTarget && draggingID.current) { event.preventDefault(); setDropAt(tabs.length); } }}
          onDrop={event => { if (event.target === event.currentTarget) drop(event, tabs.length); }}
        >
          {tabs.map((tab, index) => {
            const selected = tab.id === current?.id;
            return <div
              key={tab.id}
              role="presentation"
              className="mindmap-tab"
              data-selected={selected || undefined}
              data-drop={dropAt === index ? 'before' : dropAt === index + 1 && index === tabs.length - 1 ? 'after' : undefined}
              draggable={renamingID !== tab.id}
              onDragStart={event => { draggingID.current = tab.id; event.dataTransfer.setData(dragType, tab.id); event.dataTransfer.effectAllowed = 'move'; }}
              onDragEnd={() => { draggingID.current = ''; setDropAt(null); }}
              onDragOver={event => { if (!draggingID.current) return; event.preventDefault(); event.dataTransfer.dropEffect = 'move'; setDropAt(dropIndex(event, index)); }}
              onDragLeave={event => { if (!event.currentTarget.contains(event.relatedTarget as Node | null)) setDropAt(null); }}
              onDrop={event => drop(event, dropIndex(event, index))}
            >
              {renamingID === tab.id
                ? <input
                    className="mindmap-tab-rename"
                    aria-label="Map name"
                    value={renameDraft}
                    autoFocus
                    onFocus={event => event.currentTarget.select()}
                    onChange={event => setRenameDraft(event.target.value)}
                    onBlur={() => commitRename(tab)}
                    onKeyDown={event => {
                      if (event.key === 'Enter') { event.preventDefault(); commitRename(tab); }
                      if (event.key === 'Escape') { event.preventDefault(); cancelRename(); }
                    }}
                  />
                : <button
                    ref={el => { if (el) tabRefs.current.set(tab.id, el); else tabRefs.current.delete(tab.id); }}
                    type="button"
                    role="tab"
                    className="mindmap-tab-label"
                    aria-selected={selected}
                    aria-controls={panelID}
                    aria-posinset={index + 1}
                    aria-setsize={tabs.length}
                    tabIndex={selected ? 0 : -1}
                    title={tab.name}
                    onClick={() => select(tab.id)}
                    onDoubleClick={() => startRename(tab)}
                    onKeyDown={event => tabKey(event, tab, index)}
                  >{tab.name}</button>}
              <button type="button" className="mindmap-tab-close" aria-label={`Close ${tab.name}`} title="Close map (Alt-W)" tabIndex={-1} onClick={() => void close(tab)}>×</button>
            </div>;
          })}
        </div>
        {edges.right && <button type="button" className="mindmap-tab-scroll" aria-label="Scroll maps right" tabIndex={-1} onClick={() => scrollBy(1)}>›</button>}
        <button type="button" className="mindmap-tab-new" aria-label="New map" title="New map (Alt-T)" onClick={() => void newTab()}>+</button>
        {closed.length > 0 && <div className="mindmap-tab-reopen">
          <button type="button" className="btn-subtle" aria-haspopup="menu" aria-expanded={reopenOpen} title="Reopen a closed map (Alt-Shift-T)" onClick={() => setReopenOpen(open => !open)}>Reopen</button>
          {reopenOpen && <div className="repo-menu" role="menu" aria-label="Closed maps">
            {closed.map(tab => <button key={tab.id} type="button" role="menuitem" onClick={() => void reopen(tab.id)}>{tab.name}</button>)}
          </div>}
        </div>}
      </div>
      <div className="mindmap-tab-panel" id={panelID} role="tabpanel" aria-label={current?.name ?? 'No maps open'}>
        {current
          ? render(current, editRootID.toUpperCase() === current.id.toUpperCase(), doneEditingRoot)
          : <div className="mindmap-tabs-empty">
              <h2>No maps open</h2>
              <button type="button" className="btn-primary-soft" onClick={() => void newTab()}>New Map</button>
              {closed[0] && <button type="button" className="btn-ghost" onClick={() => void reopen(closed[0].id)}>Reopen “{closed[0].name}”</button>}
            </div>}
      </div>
      {undo && <div className="mindmap-tab-toast" role="status">
        <span>Closed “{undo.name}”</span>
        <button type="button" className="btn-subtle" onClick={() => void reopen(undo.id)}>Undo</button>
      </div>}
    </div>
  );
}
