import { memo, useCallback, useEffect, useMemo, useRef, useState, useSyncExternalStore, type CSSProperties, type FormEvent, type KeyboardEvent } from 'react';
import { Controls, Handle, Position, ReactFlow, ReactFlowProvider, useReactFlow, type Edge, type Node, type NodeChange, type NodeProps } from '@xyflow/react';
import '@xyflow/react/dist/style.css';
import type { Note } from '../library.ts';
import {
  addChildNode, addSiblingAboveNode, addSiblingNode, canReparent, deleteNodes, deleteSingleNode, deleteSubtree, effectiveParents,
  focusNodes, foldNodes, insertParentNode, layoutMap, MindMapHistory, navigateMap, parseMap, renameNode, reorderNode, reparentNode,
  rootID, shiftNode, toggleCollapsed, trashNode, type LayoutNode, type MapNode, type NavDirection,
} from './model.ts';
import type { MindMapStore } from './store.ts';
import { downloadBlob, exportFileName, exportFormats, exportMap, themeOf, type ExportFormat } from './export.ts';

type MapNodeData = {
  item: LayoutNode;
  selected: boolean;
  editing: boolean;
  dropTarget: boolean;
  optionHeld: boolean;
  onSelect: (id: string, extend: boolean) => void;
  onStartEdit: (id: string) => void;
  onCommitEdit: (id: string, title: string) => void;
  onCancelEdit: () => void;
  onToggle: (id: string) => void;
  onAddChild: (id: string) => void;
  onMenu: (id: string, x: number, y: number) => void;
};
type DrawnNode = Node<MapNodeData, 'mind'>;
type MenuState = { id: string; x: number; y: number };

const handleStyle = { opacity: 0, pointerEvents: 'none' as const };
const fitOptions = { padding: 0.2, maxZoom: 1.25 };

const MindNode = memo(function MindNode({ data }: NodeProps<DrawnNode>) {
  const { item, selected, editing, dropTarget, optionHeld, onSelect, onStartEdit, onCommitEdit, onCancelEdit, onToggle, onAddChild, onMenu } = data;
  const root = item.id === rootID;
  const foldable = !root && item.children > 0;
  const label = item.collapsed ? `Expand ${item.title}, ${item.hidden} hidden` : `Collapse ${item.title}`;
  const [draft, setDraft] = useState(item.title);
  const inputRef = useRef<HTMLInputElement>(null);
  const committed = useRef(false);
  const wellFolds = optionHeld && selected && foldable;
  const left = item.side < 0;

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

  const wellGlyph = !wellFolds ? '+' : (item.collapsed !== left ? '‹' : '›');

  return (
    <div
      className={classes}
      data-node={item.id}
      data-depth={item.depth}
      data-selected={selected ? 'true' : undefined}
      style={{ '--branch': item.color || 'var(--dear-accent)' } as CSSProperties}
      onClick={event => { event.stopPropagation(); onSelect(item.id, event.shiftKey); }}
      onDoubleClick={event => { event.stopPropagation(); onStartEdit(item.id); }}
      onContextMenu={event => { event.preventDefault(); event.stopPropagation(); onMenu(item.id, event.clientX, event.clientY); }}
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
      {foldable && <button type="button" className={`mindmap-fold nodrag nopan ${left ? 'mindmap-fold-left' : ''}`} aria-label={label} aria-expanded={!item.collapsed} onClick={event => { event.stopPropagation(); onToggle(item.id); }}>
        {item.collapsed ? <span className="mindmap-badge">{item.hidden}</span> : <span aria-hidden="true">−</span>}
      </button>}
      {!editing && <button
        type="button"
        className={['mindmap-well', 'nodrag', 'nopan', left ? 'mindmap-well-left' : '', foldable ? 'mindmap-well-far' : '', wellFolds ? 'mindmap-well-fold' : ''].filter(Boolean).join(' ')}
        aria-label={wellFolds ? `${item.collapsed ? 'Unfold' : 'Fold'} ${item.title}` : `Add child to ${item.title}`}
        onClick={event => { event.stopPropagation(); if (wellFolds) onToggle(item.id); else onAddChild(item.id); }}
        onDoubleClick={event => event.stopPropagation()}
        data-glyph={wellGlyph}
      />}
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
  const flow = useReactFlow();
  const doc = useMemo(() => parseMap(note.body), [note.body]);
  const [shownName, setShownName] = useState<string | null>(null);
  const name = shownName ?? doc?.name ?? note.title;
  if (shownName !== null && shownName === doc?.name) setShownName(null);
  const [renaming, setRenaming] = useState(false);
  const [draft, setDraft] = useState('');
  const editingHeader = useRef(false);

  /** Drawn node ids; the last one is where keyboard actions start. In focus mode the drawn root stands for the focused node. */
  const [selection, setSelection] = useState<string[]>([rootID]);
  const [editingID, setEditingID] = useState<string | null>(null);
  const [focusID, setFocusID] = useState<string | null>(null);
  const [menu, setMenu] = useState<MenuState | null>(null);
  const [optionHeld, setOptionHeld] = useState(false);
  const [dragPos, setDragPos] = useState<{ id: string; x: number; y: number } | null>(null);
  const [dropTargetID, setDropTargetID] = useState<string | null>(null);
  const historyRef = useRef(new MindMapHistory());
  const [, setHistoryTick] = useState(0);
  const canvasRef = useRef<HTMLDivElement>(null);
  const sectionRef = useRef<HTMLElement>(null);
  const exportRef = useRef<HTMLDivElement>(null);
  const menuRef = useRef<HTMLDivElement>(null);
  const [exportOpen, setExportOpen] = useState(false);
  const [exporting, setExporting] = useState(false);
  const [exportError, setExportError] = useState('');

  const board = note.id.toUpperCase();
  const nodes = useMemo(() => [...all.values()].filter(node => node.board.toUpperCase() === board), [all, board]);
  const fullLayout = useMemo(() => layoutMap(name, nodes), [name, nodes]);
  const focused = focusID ? nodes.find(node => node.id === focusID && !node.trashed) : undefined;
  const layout = useMemo(() => {
    if (!focused) return fullLayout;
    const color = fullLayout.nodes.find(item => item.id === focused.id)?.color ?? '';
    return layoutMap(focused.title, focusNodes(nodes, focused.id, color));
  }, [focused, fullLayout, nodes]);
  const primary = selection[selection.length - 1] ?? rootID;

  const real = useCallback((id: string) => (id === rootID && focusID ? focusID : id), [focusID]);
  const drawnID = useCallback((id: string) => (focusID && id === focusID ? rootID : id), [focusID]);
  const selectOne = useCallback((id: string) => setSelection([id]), []);

  useEffect(() => {
    historyRef.current.clear();
    setSelection([rootID]);
    setEditingID(null);
    setFocusID(null);
    setMenu(null);
    setHistoryTick(tick => tick + 1);
  }, [board]);

  useEffect(() => {
    if (focusID && !focused) setFocusID(null);
  }, [focusID, focused]);

  const fittedFocus = useRef(focusID);
  useEffect(() => {
    if (fittedFocus.current === focusID) return;
    fittedFocus.current = focusID;
    const frame = requestAnimationFrame(() => { void flow.fitView(fitOptions); });
    return () => cancelAnimationFrame(frame);
  }, [focusID, flow]);

  useEffect(() => {
    const track = (event: globalThis.KeyboardEvent) => setOptionHeld(event.altKey);
    const clear = () => setOptionHeld(false);
    window.addEventListener('keydown', track);
    window.addEventListener('keyup', track);
    window.addEventListener('blur', clear);
    return () => {
      window.removeEventListener('keydown', track);
      window.removeEventListener('keyup', track);
      window.removeEventListener('blur', clear);
    };
  }, []);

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

  useEffect(() => {
    if (!menu) return;
    const close = (event: Event) => {
      if (event.type === 'keydown') {
        if ((event as { key?: string }).key !== 'Escape') return;
        setMenu(null);
        canvasRef.current?.focus({ preventScroll: true });
        return;
      }
      if (!menuRef.current?.contains(event.target as Element | null)) setMenu(null);
    };
    document.addEventListener('pointerdown', close);
    document.addEventListener('keydown', close);
    requestAnimationFrame(() => menuRef.current?.querySelector<HTMLButtonElement>('[role="menuitem"]')?.focus());
    return () => {
      document.removeEventListener('pointerdown', close);
      document.removeEventListener('keydown', close);
    };
  }, [menu]);

  /** Exports what the map shows, folds included, but always the whole tree rather than the zoomed or focused view. */
  const handleExport = async (format: ExportFormat) => {
    setExportOpen(false);
    if (!sectionRef.current) return;
    setExporting(true);
    setExportError('');
    try {
      const blob = await exportMap(format, fullLayout, themeOf(sectionRef.current));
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

  /** Saves one edit as one undo step. A node that did not exist before undoes to trashed. */
  const apply = useCallback((after: MapNode[], selectAfter: string) => {
    if (!after.length) return;
    const before = after.map(item => store.node(item.id) ?? trashNode(item, item.modified));
    record(before, after, real(primary), selectAfter);
    store.changeAll(after);
    selectOne(drawnID(selectAfter));
  }, [store, record, real, primary, selectOne, drawnID]);

  const handleSelect = useCallback((id: string, extend: boolean) => {
    if (extend) {
      setSelection(prev => prev.includes(id) ? (prev.length > 1 ? prev.filter(item => item !== id) : prev) : [...prev, id]);
    } else {
      selectOne(id);
    }
    if (editingID && editingID !== id) setEditingID(null);
    setMenu(null);
    focusCanvas();
  }, [editingID, focusCanvas, selectOne]);

  const handleStartEdit = useCallback((id: string) => {
    setMenu(null);
    if (id === rootID && !focusID) {
      editingHeader.current = true;
      setDraft(name);
      setRenaming(true);
      return;
    }
    selectOne(id);
    setEditingID(id);
  }, [name, focusID, selectOne]);

  const handleCommitEdit = useCallback((id: string, title: string) => {
    setEditingID(null);
    const target = real(id);
    const current = store.node(target);
    if (current) {
      const updated = renameNode(current, title, Date.now());
      if (updated) {
        record([current], [updated], target, target);
        store.change(updated);
      }
    }
    focusCanvas();
  }, [store, record, focusCanvas, real]);

  const handleCancelEdit = useCallback(() => {
    setEditingID(null);
    focusCanvas();
  }, [focusCanvas]);

  const handleToggle = useCallback((id: string) => {
    const current = store.node(real(id));
    if (!current) return;
    const next = toggleCollapsed(current, Date.now());
    record([current], [next], real(primary), real(primary));
    store.change(next);
  }, [store, record, primary, real]);

  const handleFoldSelection = useCallback(() => {
    const changed = foldNodes(nodes, selection.filter(id => id !== rootID).map(real), Date.now());
    if (!changed.length) return;
    const before = changed.map(item => store.node(item.id)).filter((item): item is MapNode => !!item);
    record(before, changed, real(primary), real(primary));
    store.changeAll(changed);
  }, [nodes, selection, real, store, record, primary]);

  const startEditing = useCallback((id: string) => {
    selectOne(drawnID(id));
    setEditingID(drawnID(id));
  }, [selectOne, drawnID]);

  const handleAddChild = useCallback((parentID: string) => {
    const { node: created, unfolded } = addChildNode(board, nodes, real(parentID), Date.now());
    apply(unfolded ? [created, unfolded] : [created], created.id);
    startEditing(created.id);
  }, [board, nodes, real, apply, startEditing]);

  const handleAddSibling = useCallback((siblingID: string, above = false) => {
    if (siblingID === rootID) { handleAddChild(rootID); return; }
    const now = Date.now();
    const created = above ? addSiblingAboveNode(board, nodes, real(siblingID), now) : addSiblingNode(board, nodes, real(siblingID), now);
    apply([created], created.id);
    startEditing(created.id);
  }, [board, nodes, real, apply, startEditing, handleAddChild]);

  const handleInsertParent = useCallback((id: string) => {
    if (id === rootID) return;
    const result = insertParentNode(board, nodes, real(id), Date.now());
    if (!result) return;
    apply([result.node, result.moved], result.node.id);
    startEditing(result.node.id);
  }, [board, nodes, real, apply, startEditing]);

  const handleReorder = useCallback((id: string, direction: -1 | 1) => {
    if (id === rootID) return;
    const moved = reorderNode(nodes, real(id), direction, Date.now());
    if (moved) apply([moved], moved.id);
  }, [nodes, real, apply]);

  const handleShift = useCallback((id: string, direction: -1 | 1) => {
    const item = layout.nodes.find(entry => entry.id === id);
    if (!item || id === rootID || item.side === 0) return;
    const result = shiftNode(nodes, real(id), item.side, direction, Date.now());
    if (result) apply(result.unfolded ? [result.node, result.unfolded] : [result.node], result.node.id);
  }, [layout, nodes, real, apply]);

  const afterDelete = useCallback((id: string) => {
    const item = layout.nodes.find(entry => entry.id === id);
    return real(item?.parent || rootID);
  }, [layout, real]);

  const handleDelete = useCallback((id: string) => {
    if (!id || id === rootID) return;
    const trashed = deleteSubtree(nodes, real(id), Date.now());
    if (!trashed.length) return;
    apply(trashed, afterDelete(id));
    setEditingID(null);
  }, [nodes, real, apply, afterDelete]);

  const handleDeleteSingle = useCallback((id: string) => {
    if (!id || id === rootID) return;
    const changed = deleteSingleNode(nodes, real(id), Date.now());
    if (!changed.length) return;
    apply(changed, afterDelete(id));
    setEditingID(null);
  }, [nodes, real, apply, afterDelete]);

  const handleDeleteSelected = useCallback(() => {
    const ids = selection.filter(id => id !== rootID);
    if (!ids.length) return;
    const trashed = deleteNodes(nodes, ids.map(real), Date.now());
    if (!trashed.length) return;
    const gone = new Set(trashed.map(item => item.id));
    let next = afterDelete(primary);
    const parents = effectiveParents(nodes);
    while (gone.has(next)) next = parents.get(next) || rootID;
    apply(trashed, next);
    setEditingID(null);
  }, [selection, nodes, real, afterDelete, primary, apply]);

  const handleReparent = useCallback((id: string, targetID: string) => {
    const now = Date.now();
    const target = real(targetID);
    const moved = reparentNode(nodes, real(id), target, now);
    if (!moved) return;
    const after: MapNode[] = [moved];
    const parent = target === rootID ? undefined : store.node(target);
    if (parent?.collapsed) after.push({ ...parent, collapsed: false, rev: parent.rev + 1, modified: now });
    apply(after, moved.id);
  }, [nodes, store, real, apply]);

  const enterFocus = useCallback((id: string) => {
    const target = real(id);
    if (target === rootID) return;
    setFocusID(target);
    setSelection([rootID]);
    setEditingID(null);
    setMenu(null);
    focusCanvas();
  }, [real, focusCanvas]);

  const exitFocus = useCallback(() => {
    const was = focusID;
    setFocusID(null);
    setSelection([was ?? rootID]);
    setMenu(null);
    focusCanvas();
  }, [focusID, focusCanvas]);

  const handleUndo = useCallback(() => {
    const entry = historyRef.current.popUndo();
    if (!entry) return;
    store.applySnapshots(entry.before);
    selectOne(drawnID(entry.selectBefore));
    setEditingID(null);
    setHistoryTick(tick => tick + 1);
  }, [store, selectOne, drawnID]);

  const handleRedo = useCallback(() => {
    const entry = historyRef.current.popRedo();
    if (!entry) return;
    store.applySnapshots(entry.after);
    selectOne(drawnID(entry.selectAfter));
    setEditingID(null);
    setHistoryTick(tick => tick + 1);
  }, [store, selectOne, drawnID]);

  const openMenu = useCallback((id: string, x: number, y: number) => {
    const box = canvasRef.current?.getBoundingClientRect();
    if (!box) return;
    setSelection(prev => (prev.includes(id) ? [...prev.filter(item => item !== id), id] : [id]));
    setEditingID(null);
    setMenu({ id, x: x - box.left, y: y - box.top });
  }, []);

  const openMenuAtNode = useCallback((id: string) => {
    const element = canvasRef.current?.querySelector(`[data-node="${CSS.escape(id)}"]`);
    if (!element) return;
    const rect = element.getBoundingClientRect();
    openMenu(id, rect.left + rect.width / 2, rect.bottom);
  }, [openMenu]);

  const handleKeyDown = useCallback((event: KeyboardEvent<HTMLDivElement>) => {
    if (editingID || renaming || menu) return;
    const mod = event.metaKey || event.ctrlKey;
    const key = event.key;
    if (mod && key.toLowerCase() === 'z') {
      event.preventDefault();
      if (event.shiftKey) handleRedo(); else handleUndo();
      return;
    }
    if (mod && key.toLowerCase() === 'y') {
      event.preventDefault();
      handleRedo();
      return;
    }
    if (key === 'Escape') {
      if (selection.length > 1) { event.preventDefault(); selectOne(primary); return; }
      if (focusID) { event.preventDefault(); exitFocus(); }
      return;
    }
    if (key === 'ContextMenu' || (key === 'F10' && event.shiftKey)) {
      event.preventDefault();
      openMenuAtNode(primary);
      return;
    }
    const navKeys: Record<string, NavDirection> = {
      ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right',
    };
    if (key in navKeys) {
      const direction = navKeys[key];
      if (event.altKey) return;
      event.preventDefault();
      if (mod) {
        if (direction === 'up' || direction === 'down') handleReorder(primary, direction === 'up' ? -1 : 1);
        else handleShift(primary, direction === 'left' ? -1 : 1);
        return;
      }
      const next = navigateMap(layout, primary, direction);
      if (!next) return;
      if (event.shiftKey) setSelection(prev => [...prev.filter(item => item !== next), next]);
      else selectOne(next);
      return;
    }
    if (mod) return;
    if (key === 'Tab') {
      event.preventDefault();
      if (event.altKey) handleInsertParent(primary); else handleAddChild(primary);
      return;
    }
    if (key === 'Enter') {
      event.preventDefault();
      handleAddSibling(primary, event.altKey);
      return;
    }
    if (key === 'Backspace' || key === 'Delete') {
      event.preventDefault();
      if (event.altKey) handleDeleteSingle(primary);
      else if (selection.length > 1) handleDeleteSelected();
      else handleDelete(primary);
      return;
    }
    if (event.altKey) return;
    if (key === ' ') {
      event.preventDefault();
      handleFoldSelection();
      return;
    }
    if (key === 'F2') {
      event.preventDefault();
      handleStartEdit(primary);
    }
  }, [editingID, renaming, menu, layout, selection, primary, focusID, selectOne, exitFocus, openMenuAtNode, handleUndo, handleRedo, handleReorder, handleShift,
    handleInsertParent, handleAddChild, handleAddSibling, handleDeleteSingle, handleDeleteSelected, handleDelete, handleFoldSelection, handleStartEdit]);

  const findDropTarget = useCallback((draggedID: string, x: number, y: number): string | null => {
    const dragged = layout.nodes.find(item => item.id === draggedID);
    if (!dragged) return null;
    const cx = x + dragged.width / 2;
    const cy = y + dragged.height / 2;
    const margin = 12;
    for (const candidate of layout.nodes) {
      if (candidate.id === draggedID) continue;
      if (!canReparent(nodes, real(draggedID), real(candidate.id))) continue;
      const halfW = candidate.width / 2 + margin;
      const halfH = candidate.height / 2 + margin;
      if (Math.abs(cx - candidate.x) <= halfW && Math.abs(cy - candidate.y) <= halfH) return candidate.id;
    }
    return null;
  }, [layout, nodes, real]);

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

  const selected = useMemo(() => new Set(selection), [selection]);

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
        selected: selected.has(item.id),
        editing: editingID === item.id,
        dropTarget: dropTargetID === item.id,
        optionHeld,
        onSelect: handleSelect,
        onStartEdit: handleStartEdit,
        onCommitEdit: handleCommitEdit,
        onCancelEdit: handleCancelEdit,
        onToggle: handleToggle,
        onAddChild: handleAddChild,
        onMenu: openMenu,
      },
      draggable: !root && editingID !== item.id,
      connectable: false,
      selectable: false,
    };
  }), [layout, dragPos, selected, editingID, dropTargetID, optionHeld, handleSelect, handleStartEdit, handleCommitEdit, handleCancelEdit, handleToggle, handleAddChild, openMenu]);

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

  /** The focused node's ancestors, outermost first, for the breadcrumb. */
  const trail = useMemo(() => {
    if (!focused) return [];
    const parents = effectiveParents(nodes);
    const byID = new Map(nodes.map(node => [node.id, node]));
    const out: MapNode[] = [];
    let up = parents.get(focused.id) ?? '';
    while (up && out.length < nodes.length) {
      const node = byID.get(up);
      if (!node) break;
      out.unshift(node);
      up = parents.get(up) ?? '';
    }
    return out;
  }, [focused, nodes]);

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

  const menuItem = menu ? layout.nodes.find(item => item.id === menu.id) : undefined;
  const menuIsRoot = menu?.id === rootID;
  const selectedNodes = selection.filter(id => id !== rootID);
  const runMenu = (action: () => void) => {
    setMenu(null);
    action();
    focusCanvas();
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
      {focused && <nav className="mindmap-focus" aria-label="Focus path">
        <button type="button" className="btn-subtle" onClick={exitFocus}>{name}</button>
        {trail.map(node => <span key={node.id} className="mindmap-crumb"><span aria-hidden="true">›</span><button type="button" className="btn-subtle" onClick={() => enterFocus(node.id)}>{node.title}</button></span>)}
        <span className="mindmap-crumb"><span aria-hidden="true">›</span><span aria-current="location">{focused.title}</span></span>
        <button type="button" className="btn-subtle mindmap-exit-focus" onClick={exitFocus}>Exit Focus</button>
      </nav>}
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
          selectionKeyCode={null}
          multiSelectionKeyCode={null}
          deleteKeyCode={null}
          onNodesChange={handleNodesChange}
          onNodeDragStop={handleNodeDragStop}
          onPaneClick={() => { setEditingID(null); setMenu(null); focusCanvas(); }}
          onPaneContextMenu={event => { event.preventDefault(); setMenu(null); }}
        >
          <Controls showInteractive={false} fitViewOptions={fitOptions} />
        </ReactFlow>
        {menu && menuItem && <div
          ref={menuRef}
          className="repo-menu mindmap-menu"
          role="menu"
          aria-label={`Actions for ${menuItem.title}`}
          style={{ left: menu.x, top: menu.y }}
          onKeyDown={event => {
            if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp') return;
            event.preventDefault();
            const items = [...(menuRef.current?.querySelectorAll<HTMLButtonElement>('[role="menuitem"]') ?? [])];
            const at = items.indexOf(document.activeElement as HTMLButtonElement);
            items[(at + (event.key === 'ArrowDown' ? 1 : items.length - 1)) % items.length]?.focus();
          }}
        >
          <button type="button" role="menuitem" onClick={() => runMenu(() => handleAddChild(menu.id))}>Add Child</button>
          {!menuIsRoot && <button type="button" role="menuitem" onClick={() => runMenu(() => handleAddSibling(menu.id))}>Add Sibling</button>}
          {!menuIsRoot && menuItem.children > 0 && <button type="button" role="menuitem" onClick={() => runMenu(() => (selectedNodes.length > 1 ? handleFoldSelection() : handleToggle(menu.id)))}>{menuItem.collapsed ? 'Unfold' : 'Fold'}</button>}
          {!menuIsRoot && <button type="button" role="menuitem" onClick={() => runMenu(() => enterFocus(menu.id))}>Enter Focus</button>}
          {menuIsRoot && focused && <button type="button" role="menuitem" onClick={() => runMenu(exitFocus)}>Exit Focus</button>}
          {!menuIsRoot && <button type="button" role="menuitem" onClick={() => runMenu(() => handleDelete(menu.id))}>Delete Node</button>}
          {!menuIsRoot && <button type="button" role="menuitem" onClick={() => runMenu(() => handleDeleteSingle(menu.id))}>Delete Single Node</button>}
          {selectedNodes.length > 1 && <button type="button" role="menuitem" onClick={() => runMenu(handleDeleteSelected)}>Delete Selected Nodes</button>}
        </div>}
      </div>
    </section>
  );
}
