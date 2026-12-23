import { memo, useCallback, useEffect, useMemo, useRef, useState, useSyncExternalStore, type CSSProperties, type FormEvent, type KeyboardEvent } from 'react';
import { Controls, Handle, Position, ReactFlow, ReactFlowProvider, type Edge, type Node, type NodeChange, type NodeProps } from '@xyflow/react';
import '@xyflow/react/dist/style.css';
import type { Note } from '../library.ts';
import {
  addChildNode, addSiblingNode, canReparent, deleteSubtree, layoutMap, MindMapHistory, navigateMap, parseMap,
  renameNode, reparentNode, rootID, toggleCollapsed, trashNode, type LayoutNode, type MapNode, type NavDirection,
} from './model.ts';
import type { MindMapStore } from './store.ts';
import { downloadBlob, exportFileName, exportFormats, exportMap, themeOf, type ExportFormat } from './export.ts';

type MapNodeData = {
  item: LayoutNode;
  selected: boolean;
  editing: boolean;
  dropTarget: boolean;
  onSelect: (id: string) => void;
  onStartEdit: (id: string) => void;
  onCommitEdit: (id: string, title: string) => void;
  onCancelEdit: () => void;
  onToggle: (id: string) => void;
};
type DrawnNode = Node<MapNodeData, 'mind'>;

const handleStyle = { opacity: 0, pointerEvents: 'none' as const };
const fitOptions = { padding: 0.2, maxZoom: 1.25 };

const MindNode = memo(function MindNode({ data }: NodeProps<DrawnNode>) {
  const { item, selected, editing, dropTarget, onSelect, onStartEdit, onCommitEdit, onCancelEdit, onToggle } = data;
  const root = item.id === rootID;
  const foldable = !root && item.children > 0;
  const label = item.collapsed ? `Expand ${item.title}, ${item.hidden} hidden` : `Collapse ${item.title}`;
  const [draft, setDraft] = useState(item.title);
  const inputRef = useRef<HTMLInputElement>(null);
  const committed = useRef(false);

  useEffect(() => {
    if (!editing) return;
    committed.current = false;
    setDraft(item.title);
    requestAnimationFrame(() => {
      inputRef.current?.focus();
      inputRef.current?.select();
    });
  }, [editing, item.title]);

  const commit = () => {
    if (committed.current) return;
    committed.current = true;
    onCommitEdit(item.id, draft);
  };

  const classes = [
    'mindmap-node',
    root ? 'mindmap-root' : '',
    selected ? 'mindmap-selected' : '',
    dropTarget ? 'mindmap-drop-target' : '',
  ].filter(Boolean).join(' ');

  return (
    <div
      className={classes}
      data-node={item.id}
      data-depth={item.depth}
      data-selected={selected ? 'true' : undefined}
      style={{ '--branch': item.color || 'var(--dear-accent)' } as CSSProperties}
      onClick={event => { event.stopPropagation(); onSelect(item.id); }}
      onDoubleClick={event => { event.stopPropagation(); onStartEdit(item.id); }}
    >
      <Handle id="l-tgt" type="target" position={Position.Left} style={handleStyle} isConnectable={false} />
      <Handle id="r-tgt" type="target" position={Position.Right} style={handleStyle} isConnectable={false} />
      <Handle id="l-src" type="source" position={Position.Left} style={handleStyle} isConnectable={false} />
      <Handle id="r-src" type="source" position={Position.Right} style={handleStyle} isConnectable={false} />
      {editing ? (
        <input
          ref={inputRef}
          className="mindmap-inline-input nodrag nopan"
          aria-label="Node title"
          value={draft}
          onChange={event => setDraft(event.target.value)}
          onBlur={commit}
          onClick={event => event.stopPropagation()}
          onKeyDown={event => {
            event.stopPropagation();
            if (event.key === 'Enter') { event.preventDefault(); commit(); }
            if (event.key === 'Escape') { event.preventDefault(); committed.current = true; onCancelEdit(); }
          }}
        />
      ) : (
        <span className="mindmap-title">{item.title}</span>
      )}
      {foldable && <button type="button" className={`mindmap-fold nodrag nopan ${item.side < 0 ? 'mindmap-fold-left' : ''}`} aria-label={label} aria-expanded={!item.collapsed} onClick={event => { event.stopPropagation(); onToggle(item.id); }}>
        {item.collapsed ? <span className="mindmap-badge">{item.hidden}</span> : <span aria-hidden="true">−</span>}
      </button>}
    </div>
  );
});

const nodeTypes = { mind: MindNode };

type Props = { note: Note; store: MindMapStore; dark: boolean; onRename: (note: Note, name: string) => Promise<unknown> };

/** One mind map: the map name at the center and its branches drawn with the shared tidy-tree layout. */
export function MindMapView(props: Props) {
  return <ReactFlowProvider><MindMapCanvas {...props} /></ReactFlowProvider>;
}

function MindMapCanvas({ note, store, dark, onRename }: Props) {
  const all = useSyncExternalStore(store.subscribe, store.getSnapshot);
  const status = useSyncExternalStore(store.subscribe, () => store.status());
  const doc = useMemo(() => parseMap(note.body), [note.body]);
  const [shownName, setShownName] = useState<string | null>(null);
  const name = shownName ?? doc?.name ?? note.title;
  if (shownName !== null && shownName === doc?.name) setShownName(null);
  const [renaming, setRenaming] = useState(false);
  const [draft, setDraft] = useState('');
  const editingHeader = useRef(false);

  const [selectedID, setSelectedID] = useState<string>(rootID);
  const [editingID, setEditingID] = useState<string | null>(null);
  const [dragPos, setDragPos] = useState<{ id: string; x: number; y: number } | null>(null);
  const [dropTargetID, setDropTargetID] = useState<string | null>(null);
  const historyRef = useRef(new MindMapHistory());
  const [, setHistoryTick] = useState(0);
  const canvasRef = useRef<HTMLDivElement>(null);
  const sectionRef = useRef<HTMLElement>(null);
  const exportRef = useRef<HTMLDivElement>(null);
  const [exportOpen, setExportOpen] = useState(false);
  const [exporting, setExporting] = useState(false);
  const [exportError, setExportError] = useState('');

  const board = note.id.toUpperCase();
  const nodes = useMemo(() => [...all.values()].filter(node => node.board.toUpperCase() === board), [all, board]);
  const layout = useMemo(() => layoutMap(name, nodes), [name, nodes]);

  useEffect(() => {
    historyRef.current.clear();
    setSelectedID(rootID);
    setEditingID(null);
    setHistoryTick(tick => tick + 1);
  }, [board]);

  useEffect(() => {
    if (!exportOpen) return;
    const close = (event: Event) => {
      const outside = event.type === 'keydown' ? (event as { key?: string }).key === 'Escape' : !exportRef.current?.contains(event.target as Element | null);
      if (outside) setExportOpen(false);
    };
    document.addEventListener('pointerdown', close);
    document.addEventListener('keydown', close);
    return () => {
      document.removeEventListener('pointerdown', close);
      document.removeEventListener('keydown', close);
    };
  }, [exportOpen]);

  /** Exports what the map shows, folds included, but always the whole tree rather than the zoomed view. */
  const handleExport = async (format: ExportFormat) => {
    setExportOpen(false);
    if (!sectionRef.current) return;
    setExporting(true);
    setExportError('');
    try {
      const blob = await exportMap(format, layout, themeOf(sectionRef.current));
      downloadBlob(blob, exportFileName(name, format));
    } catch (error) {
      setExportError(error instanceof Error ? error.message : 'Could not export the map.');
    } finally {
      setExporting(false);
    }
  };

  const focusCanvas = useCallback(() => {
    canvasRef.current?.focus({ preventScroll: true });
  }, []);

  const record = useCallback((before: MapNode[], after: MapNode[], selectBefore: string, selectAfter: string) => {
    historyRef.current.push({ before, after, selectBefore, selectAfter });
    setHistoryTick(tick => tick + 1);
  }, []);

  const handleSelect = useCallback((id: string) => {
    setSelectedID(id);
    if (editingID && editingID !== id) setEditingID(null);
    focusCanvas();
  }, [editingID, focusCanvas]);

  const handleStartEdit = useCallback((id: string) => {
    if (id === rootID) {
      editingHeader.current = true;
      setDraft(name);
      setRenaming(true);
      return;
    }
    setSelectedID(id);
    setEditingID(id);
  }, [name]);

  const handleCommitEdit = useCallback((id: string, title: string) => {
    setEditingID(null);
    const current = store.node(id);
    if (current) {
      const updated = renameNode(current, title, Date.now());
      if (updated) {
        record([current], [updated], id, id);
        store.change(updated);
      }
    }
    focusCanvas();
  }, [store, record, focusCanvas]);

  const handleCancelEdit = useCallback(() => {
    setEditingID(null);
    focusCanvas();
  }, [focusCanvas]);

  const handleToggle = useCallback((id: string) => {
    const current = store.node(id);
    if (!current) return;
    const next = toggleCollapsed(current, Date.now());
    record([current], [next], selectedID, selectedID);
    store.change(next);
  }, [store, record, selectedID]);

  const handleAddChild = useCallback((parentID: string) => {
    const now = Date.now();
    const { node: created, unfolded } = addChildNode(board, nodes, parentID, now);
    const before: MapNode[] = [trashNode(created, now)];
    const after: MapNode[] = [created];
    if (unfolded) {
      const prevParent = store.node(unfolded.id);
      if (prevParent) before.push(prevParent);
      after.push(unfolded);
    }
    record(before, after, selectedID, created.id);
    store.changeAll(after);
    setSelectedID(created.id);
    setEditingID(created.id);
  }, [board, nodes, store, record, selectedID]);

  const handleAddSibling = useCallback((siblingID: string) => {
    const now = Date.now();
    const created = addSiblingNode(board, nodes, siblingID, now);
    record([trashNode(created, now)], [created], selectedID, created.id);
    store.change(created);
    setSelectedID(created.id);
    setEditingID(created.id);
  }, [board, nodes, store, record, selectedID]);

  const handleDelete = useCallback((id: string) => {
    if (!id || id === rootID) return;
    const current = layout.nodes.find(item => item.id === id);
    const nextSelect = current?.parent || rootID;
    const now = Date.now();
    const trashed = deleteSubtree(nodes, id, now);
    if (!trashed.length) return;
    const before = trashed.map(item => store.node(item.id)).filter((item): item is MapNode => !!item);
    record(before, trashed, id, nextSelect);
    store.changeAll(trashed);
    setSelectedID(nextSelect);
    setEditingID(null);
  }, [layout, nodes, store, record]);

  const handleReparent = useCallback((id: string, targetID: string) => {
    const now = Date.now();
    const moved = reparentNode(nodes, id, targetID, now);
    if (!moved) return;
    const prev = store.node(id);
    if (!prev) return;
    const before: MapNode[] = [prev];
    const after: MapNode[] = [moved];
    if (targetID !== rootID) {
      const target = store.node(targetID);
      if (target?.collapsed) {
        before.push(target);
        after.push({ ...target, collapsed: false, rev: target.rev + 1, modified: now });
      }
    }
    record(before, after, selectedID, id);
    store.changeAll(after);
    setSelectedID(id);
  }, [nodes, store, record, selectedID]);

  const handleUndo = useCallback(() => {
    const entry = historyRef.current.popUndo();
    if (!entry) return;
    store.applySnapshots(entry.before);
    setSelectedID(entry.selectBefore);
    setEditingID(null);
    setHistoryTick(tick => tick + 1);
  }, [store]);

  const handleRedo = useCallback(() => {
    const entry = historyRef.current.popRedo();
    if (!entry) return;
    store.applySnapshots(entry.after);
    setSelectedID(entry.selectAfter);
    setEditingID(null);
    setHistoryTick(tick => tick + 1);
  }, [store]);

  const handleKeyDown = useCallback((event: KeyboardEvent<HTMLDivElement>) => {
    if (editingID || renaming) return;
    const mod = event.metaKey || event.ctrlKey;
    if (mod && event.key.toLowerCase() === 'z') {
      event.preventDefault();
      if (event.shiftKey) handleRedo(); else handleUndo();
      return;
    }
    if (mod && event.key.toLowerCase() === 'y') {
      event.preventDefault();
      handleRedo();
      return;
    }
    if (mod || event.altKey) return;
    const navKeys: Record<string, NavDirection> = {
      ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right',
    };
    if (event.key in navKeys) {
      event.preventDefault();
      const next = navigateMap(layout, selectedID, navKeys[event.key]);
      if (next) setSelectedID(next);
      return;
    }
    if (event.key === 'Tab') {
      event.preventDefault();
      handleAddChild(selectedID);
      return;
    }
    if (event.key === 'Enter') {
      event.preventDefault();
      handleAddSibling(selectedID);
      return;
    }
    if (event.key === ' ') {
      event.preventDefault();
      const current = layout.nodes.find(item => item.id === selectedID);
      if (current && current.id !== rootID && current.children > 0) handleToggle(selectedID);
      return;
    }
    if (event.key === 'Backspace' || event.key === 'Delete') {
      event.preventDefault();
      handleDelete(selectedID);
      return;
    }
    if (event.key === 'F2') {
      event.preventDefault();
      handleStartEdit(selectedID);
    }
  }, [editingID, renaming, layout, selectedID, handleUndo, handleRedo, handleAddChild, handleAddSibling, handleToggle, handleDelete, handleStartEdit]);

  const findDropTarget = useCallback((draggedID: string, x: number, y: number): string | null => {
    const dragged = layout.nodes.find(item => item.id === draggedID);
    if (!dragged) return null;
    const cx = x + dragged.width / 2;
    const cy = y + dragged.height / 2;
    const margin = 12;
    for (const candidate of layout.nodes) {
      if (candidate.id === draggedID) continue;
      if (!canReparent(nodes, draggedID, candidate.id)) continue;
      const halfW = candidate.width / 2 + margin;
      const halfH = candidate.height / 2 + margin;
      if (Math.abs(cx - candidate.x) <= halfW && Math.abs(cy - candidate.y) <= halfH) return candidate.id;
    }
    return null;
  }, [layout, nodes]);

  const handleNodesChange = useCallback((changes: NodeChange<DrawnNode>[]) => {
    for (const change of changes) {
      if (change.type === 'position' && change.position && change.dragging) {
        setDragPos({ id: change.id, x: change.position.x, y: change.position.y });
        setDropTargetID(findDropTarget(change.id, change.position.x, change.position.y));
      }
    }
  }, [findDropTarget]);

  const handleNodeDragStop = useCallback((_event: unknown, dragged: DrawnNode) => {
    const target = findDropTarget(dragged.id, dragged.position.x, dragged.position.y);
    setDragPos(null);
    setDropTargetID(null);
    if (target) handleReparent(dragged.id, target);
  }, [findDropTarget, handleReparent]);

  const drawn = useMemo<DrawnNode[]>(() => layout.nodes.map(item => {
    const dragging = dragPos?.id === item.id;
    const root = item.id === rootID;
    return {
      id: item.id,
      type: 'mind',
      position: dragging ? { x: dragPos.x, y: dragPos.y } : { x: item.x - item.width / 2, y: item.y - item.height / 2 },
      width: item.width,
      height: item.height,
      style: { width: item.width, height: item.height },
      data: {
        item,
        selected: selectedID === item.id,
        editing: editingID === item.id,
        dropTarget: dropTargetID === item.id,
        onSelect: handleSelect,
        onStartEdit: handleStartEdit,
        onCommitEdit: handleCommitEdit,
        onCancelEdit: handleCancelEdit,
        onToggle: handleToggle,
      },
      draggable: !root && editingID !== item.id,
      connectable: false,
      selectable: false,
    };
  }), [layout, dragPos, selectedID, editingID, dropTargetID, handleSelect, handleStartEdit, handleCommitEdit, handleCancelEdit, handleToggle]);

  const edges = useMemo<Edge[]>(() => layout.edges.map(edge => ({
    id: `${edge.from}->${edge.to}`,
    source: edge.from,
    target: edge.to,
    sourceHandle: edge.side > 0 ? 'r-src' : 'l-src',
    targetHandle: edge.side > 0 ? 'l-tgt' : 'r-tgt',
    type: 'default',
    style: { stroke: edge.color, strokeWidth: 2 },
    selectable: false,
    focusable: false,
  })), [layout]);

  const submit = (event: FormEvent) => {
    event.preventDefault();
    if (!editingHeader.current) return;
    editingHeader.current = false;
    const next = draft.trim().replace(/\s+/g, ' ');
    setRenaming(false);
    if (!next || next === name) return;
    setShownName(next);
    void Promise.resolve(onRename(note, next)).catch(() => setShownName(null));
  };

  return (
    <section ref={sectionRef} className="mindmap" aria-label={`Mind map ${name}`}>
      <header className="mindmap-header">
        {renaming
          ? <form className="mindmap-rename" onSubmit={submit}>
              <input aria-label="Mind map name" value={draft} autoFocus onChange={event => setDraft(event.target.value)} onBlur={submit} onKeyDown={event => { if (event.key === 'Escape') { event.preventDefault(); editingHeader.current = false; setRenaming(false); } }} />
            </form>
          : <h2 className="mindmap-name">{name}</h2>}
        {!renaming && <button type="button" className="btn-subtle" onClick={() => { editingHeader.current = true; setDraft(name); setRenaming(true); }}>Rename</button>}
        <div className="mindmap-actions">
          <button type="button" className="btn-subtle" aria-label="Undo" disabled={!historyRef.current.canUndo} onClick={handleUndo}>Undo</button>
          <button type="button" className="btn-subtle" aria-label="Redo" disabled={!historyRef.current.canRedo} onClick={handleRedo}>Redo</button>
          <div ref={exportRef} className="mindmap-export">
            <button type="button" className="btn-subtle" aria-haspopup="menu" aria-expanded={exportOpen} disabled={exporting} onClick={() => setExportOpen(open => !open)}>{exporting ? 'Exporting…' : 'Export'}</button>
            {exportOpen && <div className="repo-menu" role="menu" aria-label="Export map">
              {exportFormats.map(item => <button key={item.format} type="button" role="menuitem" onClick={() => { void handleExport(item.format); }}>{item.title}</button>)}
            </div>}
          </div>
        </div>
      </header>
      {status && <p className="kanban-status" role="status">{status}</p>}
      {exportError && <p className="kanban-status" role="alert">{exportError}</p>}
      <div
        ref={canvasRef}
        className="mindmap-canvas"
        tabIndex={0}
        onKeyDown={handleKeyDown}
      >
        <ReactFlow
          nodes={drawn}
          edges={edges}
          nodeTypes={nodeTypes}
          colorMode={dark ? 'dark' : 'light'}
          fitView
          fitViewOptions={fitOptions}
          minZoom={0.2}
          maxZoom={2.5}
          nodesDraggable
          nodesConnectable={false}
          elementsSelectable={false}
          onNodesChange={handleNodesChange}
          onNodeDragStop={handleNodeDragStop}
          onPaneClick={() => { setEditingID(null); focusCanvas(); }}
        >
          <Controls showInteractive={false} fitViewOptions={fitOptions} />
        </ReactFlow>
      </div>
    </section>
  );
}
