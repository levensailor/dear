import { Fragment, memo, useCallback, useEffect, useLayoutEffect, useMemo, useRef, useState, useSyncExternalStore, type CSSProperties, type FormEvent, type KeyboardEvent, type MouseEvent as ReactMouseEvent, type PointerEvent as ReactPointerEvent, type ReactNode, type RefObject } from 'react';
import {
  Controls, EdgeLabelRenderer, Handle, Position, ReactFlow, ReactFlowProvider, useReactFlow, ViewportPortal,
  type Edge, type EdgeProps, type Node, type NodeChange, type NodeProps, type Viewport,
} from '@xyflow/react';
import '@xyflow/react/dist/style.css';
import type { Note } from '../library.ts';
import {
  addChildNode, addMainNode, addSiblingAboveNode, addSiblingNode, arrowHead, canConnect, canReparent, clickSelection, curveLink, deleteNodes, deleteSingleNode, deleteSubtree,
  detachNode, dotRadius, dragPreview, dragSet, edgeScrollSpeed, effectiveParents, focusNodes, foldNodes, hasPosition, insertParentNode, labelName, layoutMap,
  linkDash, linkHandleRadius, linkMarkers, linkPaths, mapLabel, maxLinkWidth, minLinkWidth, MindMapHistory, moveNode, moveRoot, navigateMap, newConnection, newNodeTitle, nodeBounds,
  palette, parseMap, renameNode, reorderNode, reparentNode, resetPositions, restyleLink, retitleLink, revealRect, rootID, shiftNode, styleNodes, textLinkColor,
  toggleCollapsed, trashLink, trashLinksTouching, trashNode,
  type LayoutNode, type LinkPath, type LinkStyle, type MapConnection, type MapNode, type NavDirection,
} from './model.ts';
import { cleanTitle, markBits, plainSource, plainTitle, titleLines, titleMarks, type Mark, type TextRun } from './text.ts';
import { TitleEditor, type TitleEditorHandle } from './TitleEditor.tsx';
import type { MindMapLinkStore, MindMapStore } from './store.ts';
import { downloadBlob, exportFileName, exportFormats, exportMap, themeOf, type ExportFormat } from './export.ts';

type MapNodeData = {
  item: LayoutNode;
  selected: boolean;
  editing: boolean;
  dropTarget: boolean;
  optionHeld: boolean;
  /** Where the open title puts what the header's style buttons can do to it. */
  editor: RefObject<TitleEditorHandle | null>;
  onSelect: (id: string, extend: boolean) => void;
  onStartEdit: (id: string) => void;
  onCommitEdit: (id: string, title: string) => void;
  onCancelEdit: () => void;
  onDraft: (id: string, title: string) => void;
  onMarks: (marks: number) => void;
  onToggle: (id: string) => void;
  onAddChild: (id: string) => void;
  onRemove: (id: string) => void;
  onMenu: (id: string, x: number, y: number) => void;
};
type DrawnNode = Node<MapNodeData, 'mind'>;
type MenuState = { id: string; x: number; y: number };
/**
 * The node being dragged, its top-left corner, where the pointer holds it from that corner, and whether Space or `d`
 * already finished the drag.
 */
type DragState = { id: string; x: number; y: number; grabX: number; grabY: number; done: boolean };
/** A node to bring into view once it is drawn, with its parent when it was just added. */
type RevealState = { id: string; withParent: boolean };

const handleStyle = { opacity: 0, pointerEvents: 'none' as const };
const fitOptions = { padding: 0.2, maxZoom: 1.25 };
const revealMs = 250;
const navKeys: Record<string, NavDirection> = {
  ArrowUp: 'up', ArrowDown: 'down', ArrowLeft: 'left', ArrowRight: 'right',
};

/** The header's text styles, in the order and with the keys every editor uses. */
const textStyles: readonly { mark: Mark; name: string; key: string }[] = [
  { mark: 'bold', name: 'Bold', key: 'B' }, { mark: 'italic', name: 'Italic', key: 'I' }, { mark: 'underline', name: 'Underline', key: 'U' },
];
const modKey = typeof navigator !== 'undefined' && /Mac|iPhone|iPad/.test(navigator.platform || navigator.userAgent) ? '⌘' : 'Ctrl+';

function styledRun({ text, marks }: TextRun): ReactNode {
  let out: ReactNode = text;
  if (marks & markBits.underline) out = <u>{out}</u>;
  if (marks & markBits.italic) out = <em>{out}</em>;
  if (marks & markBits.bold) out = <strong>{out}</strong>;
  return out;
}

/** A node's text on the lines the layout gave it room for. */
const NodeTitle = memo(function NodeTitle({ title }: { title: string }) {
  return (
    <span className="mindmap-title">
      {titleLines(title).map((line, row) => <span key={row} className="mindmap-line">{line.map((run, at) => <Fragment key={at}>{styledRun(run)}</Fragment>)}</span>)}
    </span>
  );
});

const MindNode = memo(function MindNode({ data }: NodeProps<DrawnNode>) {
  const { item, selected, editing, dropTarget, optionHeld, editor, onSelect, onStartEdit, onCommitEdit, onCancelEdit, onDraft, onMarks, onToggle, onAddChild, onRemove, onMenu } = data;
  const root = item.depth === 0;
  const foldable = item.id !== rootID && item.children > 0;
  const name = plainTitle(item.title);
  const label = item.collapsed ? `Expand ${name}, ${item.hidden} hidden` : `Collapse ${name}`;
  const wellFolds = optionHeld && selected && foldable;
  const left = item.side < 0;
  /** While editing, the layout draws this node with the draft title, so the title it opened with is kept apart. */
  const openTitle = useRef(item.title);
  if (!editing) openTitle.current = item.title;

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
        <TitleEditor
          ref={editor}
          title={openTitle.current}
          placeholder={newNodeTitle}
          onDraft={title => onDraft(item.id, title)}
          onCommit={title => onCommitEdit(item.id, title)}
          onCancel={onCancelEdit}
          onMarks={onMarks}
        />
      ) : (
        <NodeTitle title={item.title} />
      )}
      {foldable && <button type="button" className={`mindmap-fold nodrag nopan ${left ? 'mindmap-fold-left' : ''}`} aria-label={label} aria-expanded={!item.collapsed} onClick={event => { event.stopPropagation(); onToggle(item.id); }}>
        {item.collapsed ? <span className="mindmap-badge">{item.hidden}</span> : <span aria-hidden="true">−</span>}
      </button>}
      {!editing && <button
        type="button"
        className={['mindmap-well', 'nodrag', 'nopan', left ? 'mindmap-well-left' : '', foldable ? 'mindmap-well-far' : '', wellFolds ? 'mindmap-well-fold' : ''].filter(Boolean).join(' ')}
        aria-label={wellFolds ? `${item.collapsed ? 'Unfold' : 'Fold'} ${name}` : `Add child to ${name}`}
        onClick={event => { event.stopPropagation(); if (wellFolds) onToggle(item.id); else onAddChild(item.id); }}
        onDoubleClick={event => event.stopPropagation()}
        data-glyph={wellGlyph}
      />}
      {!editing && item.id !== rootID && <button
        type="button"
        className={['mindmap-remove', 'nodrag', 'nopan', left ? 'mindmap-remove-right' : ''].filter(Boolean).join(' ')}
        aria-label={item.children > 0 ? `Delete ${name} and its subnodes` : `Delete ${name}`}
        onClick={event => { event.stopPropagation(); onRemove(item.id); }}
        onDoubleClick={event => event.stopPropagation()}
      />}
    </div>
  );
});

const nodeTypes = { mind: MindNode };

/** Names for the connection colors: the theme's own two, then the branch palette in order. */
const linkColorNames: readonly { value: string; name: string }[] = [
  { value: '', name: 'Accent' }, { value: textLinkColor, name: 'Text' },
  ...['Orange', 'Blue', 'Green', 'Purple', 'Amber', 'Teal', 'Pink', 'Indigo'].map((name, index) => ({ value: palette[index], name })),
];
const markerNames: Record<string, string> = { none: 'None', arrow: 'Arrow', dot: 'Dot' };
const linkWidths = Array.from({ length: maxLinkWidth - minLinkWidth + 1 }, (_, index) => minLinkWidth + index);

/** A connection's color on screen: the theme accent, the theme text color, or its own. */
function linkStroke(value: string): string {
  if (!value) return 'var(--dear-accent)';
  return value === textLinkColor ? 'var(--dear-text)' : value;
}

type LinkEdgeData = {
  path: LinkPath;
  label: string;
  selected: boolean;
  editing: boolean;
  onCommitTitle: (id: string, title: string) => void;
  onCancelTitle: () => void;
  onCurveStart: (id: string, event: ReactPointerEvent<HTMLDivElement>) => void;
  onStraighten: (id: string) => void;
};
type DrawnLink = Edge<LinkEdgeData, 'link'>;

function markerShape(marker: string, tip: { x: number; y: number }, control: { x: number; y: number }, other: { x: number; y: number }, width: number, color: string) {
  if (marker === 'arrow') {
    const points = arrowHead(tip, control, other, width).map(point => `${point.x},${point.y}`).join(' ');
    return <polygon points={points} style={{ fill: color }} />;
  }
  if (marker === 'dot') return <circle cx={tip.x} cy={tip.y} r={dotRadius(width)} style={{ fill: color }} />;
  return null;
}

/** A cross connection: a curve from node edge to node edge, with its markers, title, and on the selected line the bend handle. */
const LinkEdge = memo(function LinkEdge({ data }: EdgeProps<DrawnLink>) {
  const [draft, setDraft] = useState('');
  const inputRef = useRef<HTMLInputElement>(null);
  const committed = useRef(false);
  const editing = !!data?.editing;
  const pathTitle = data?.path.title ?? '';
  useEffect(() => {
    if (!editing) return;
    committed.current = false;
    setDraft(pathTitle);
    requestAnimationFrame(() => { inputRef.current?.focus({ preventScroll: true }); inputRef.current?.select(); });
  }, [editing, pathTitle]);
  if (!data) return null;
  const { path, selected, label } = data;
  const d = `M ${path.startX} ${path.startY} Q ${path.controlX} ${path.controlY} ${path.endX} ${path.endY}`;
  const color = linkStroke(path.color);
  const control = { x: path.controlX, y: path.controlY };
  const start = { x: path.startX, y: path.startY };
  const end = { x: path.endX, y: path.endY };
  const commit = () => {
    if (committed.current) return;
    committed.current = true;
    data.onCommitTitle(path.id, draft);
  };
  const at = `translate(-50%, -50%) translate(${path.midX}px, ${path.midY}px)`;
  return (
    <>
      <g className="mindmap-link" data-link={path.id} data-selected={selected ? 'true' : undefined}>
        {selected && <path d={d} className="mindmap-link-glow" style={{ strokeWidth: path.width + 6 }} />}
        <path d={d} className="mindmap-link-line" style={{ stroke: color, strokeWidth: path.width, strokeDasharray: path.dashed ? linkDash(path.width).join(' ') : undefined }} />
        {markerShape(path.endMarker, end, control, start, path.width, color)}
        {markerShape(path.startMarker, start, control, end, path.width, color)}
        <path d={d} className="mindmap-link-hit" role="button" aria-label={label} aria-pressed={selected} />
      </g>
      <EdgeLabelRenderer>
        {editing
          ? <input
              ref={inputRef}
              className="mindmap-link-input nodrag nopan"
              aria-label="Connection title"
              style={{ transform: at }}
              value={draft}
              onChange={event => setDraft(event.target.value)}
              onBlur={commit}
              onKeyDown={event => {
                event.stopPropagation();
                if (event.key === 'Enter') { event.preventDefault(); commit(); }
                if (event.key === 'Escape') { event.preventDefault(); committed.current = true; data.onCancelTitle(); }
              }}
            />
          : path.title && <div className="mindmap-link-title" style={{ transform: at, borderColor: color }}>{path.title}</div>}
        {selected && !editing && <div
          className="mindmap-link-handle nodrag nopan"
          role="button"
          aria-label="Bend connection"
          title="Drag to bend; double-click to straighten"
          style={{ transform: at, width: linkHandleRadius * 2, height: linkHandleRadius * 2 }}
          onPointerDown={event => data.onCurveStart(path.id, event)}
          onDoubleClick={event => { event.stopPropagation(); data.onStraighten(path.id); }}
        />}
      </EdgeLabelRenderer>
    </>
  );
});

const edgeTypes = { link: LinkEdge };

/**
 * `onLabel` saves the text at the map's center, with its styles and line breaks, and returns the saved note. Its plain
 * text is the map name. `editRoot` opens the map name for typing once, for a map just made with the tab bar's plus;
 * `onEditRoot` clears it.
 */
type Props = {
  note: Note; store: MindMapStore; links: MindMapLinkStore; dark: boolean;
  onLabel: (note: Note, label: string) => Promise<Note | undefined>;
  editRoot?: boolean; onEditRoot?: () => void;
};

const viewKey = (board: string) => `dear.mindmap.view.${board}`;

/** Where this browser last left a map's zoom and pan, so switching tabs comes back to the same view. */
function savedView(board: string): Viewport | undefined {
  try {
    const raw = JSON.parse(localStorage.getItem(viewKey(board)) ?? 'null') as Partial<Viewport> | null;
    if (!raw || ![raw.x, raw.y, raw.zoom].every(value => typeof value === 'number' && Number.isFinite(value)) || raw.zoom! <= 0) return;
    return { x: raw.x!, y: raw.y!, zoom: raw.zoom! };
  } catch {
    return;
  }
}

function saveView(board: string, view: Viewport) {
  try { localStorage.setItem(viewKey(board), JSON.stringify({ x: view.x, y: view.y, zoom: view.zoom })); } catch { /* private mode keeps no view */ }
}

/** One mind map: the map name at the center and its branches drawn with the shared tidy-tree layout. */
export function MindMapView(props: Props) {
  return <ReactFlowProvider><MindMapCanvas {...props} /></ReactFlowProvider>;
}

function MindMapCanvas({ note, store, links, dark, onLabel, editRoot, onEditRoot }: Props) {
  const all = useSyncExternalStore(store.subscribe, store.getSnapshot);
  const allLinks = useSyncExternalStore(links.subscribe, links.getSnapshot);
  const nodeStatus = useSyncExternalStore(store.subscribe, () => store.status());
  const linkStatus = useSyncExternalStore(links.subscribe, () => links.status());
  const status = nodeStatus || linkStatus;
  const flow = useReactFlow();
  const doc = useMemo(() => parseMap(note.body), [note.body]);
  /** New text for the center shows at once, until this page has the note its save made, whose time is `saved`. */
  const [newLabel, setNewLabel] = useState<{ text: string; saved?: number } | null>(null);
  const label = newLabel?.text ?? (doc ? mapLabel(doc) : plainSource(note.title));
  const name = labelName(label);
  if (newLabel?.saved !== undefined && note.modified >= newLabel.saved) setNewLabel(null);
  const labelSaves = useRef<Promise<void>>(Promise.resolve());
  const labelNote = useRef<Note | undefined>(undefined);
  const latest = useRef({ note, onLabel });
  latest.current = { note, onLabel };
  const [renaming, setRenaming] = useState(false);
  const [draft, setDraft] = useState('');
  const editingHeader = useRef(false);

  /** Drawn node ids; the last one is where keyboard actions start. In focus mode the drawn root stands for the focused node. */
  const [selection, setSelection] = useState<string[]>([rootID]);
  const [editingID, setEditingID] = useState<string | null>(null);
  /** The open title as typed, so the edited node grows by the layout's width rules. */
  const [editDraft, setEditDraft] = useState<{ id: string; title: string } | null>(null);
  const titleEditor = useRef<TitleEditorHandle | null>(null);
  /** The styles of the text selected in the open title, or of what is typed next. */
  const [editMarks, setEditMarks] = useState(0);
  const [focusID, setFocusID] = useState<string | null>(null);
  const [menu, setMenu] = useState<MenuState | null>(null);
  const [optionHeld, setOptionHeld] = useState(false);
  const [dragPos, setDragPos] = useState<{ id: string; x: number; y: number } | null>(null);
  const [dropTargetID, setDropTargetID] = useState<string | null>(null);
  const [reveal, setReveal] = useState<RevealState | null>(null);
  const dragRef = useRef<DragState | null>(null);
  const grabRef = useRef({ x: 0, y: 0 });
  const historyRef = useRef(new MindMapHistory());
  const [, setHistoryTick] = useState(0);
  const canvasRef = useRef<HTMLDivElement>(null);
  const sectionRef = useRef<HTMLElement>(null);
  const exportRef = useRef<HTMLDivElement>(null);
  const menuRef = useRef<HTMLDivElement>(null);
  const [exportOpen, setExportOpen] = useState(false);
  const [exporting, setExporting] = useState(false);
  const [exportError, setExportError] = useState('');
  /** The selected cross connection. Selecting a node clears it. */
  const [selectedLink, setSelectedLink] = useState<string | null>(null);
  const [editingLink, setEditingLink] = useState<string | null>(null);
  const [linkMenu, setLinkMenu] = useState<MenuState | null>(null);
  /** Set by Command-L or Create Connection: the next node clicked becomes the other end. A drawn id. */
  const [connectFrom, setConnectFrom] = useState<string | null>(null);
  /** A Shift-drag from a node draws a line to the pointer, in map coordinates. */
  const [connectDrag, setConnectDrag] = useState<{ from: string; x: number; y: number } | null>(null);
  const connectRef = useRef<string | null>(null);
  /** The connection whose midpoint is being dragged, and where that midpoint is now. */
  const [curving, setCurving] = useState<{ id: string; x: number; y: number } | null>(null);
  const linkMenuRef = useRef<HTMLDivElement>(null);

  const board = note.id.toUpperCase();
  const nodes = useMemo(() => [...all.values()].filter(node => node.board.toUpperCase() === board), [all, board]);
  const boardLinks = useMemo(() => [...allLinks.values()].filter(link => link.board.toUpperCase() === board), [allLinks, board]);
  const fullLayout = useMemo(() => layoutMap(label, nodes), [label, nodes]);
  const real = useCallback((id: string) => (id === rootID && focusID ? focusID : id), [focusID]);
  const editingRoot = editingID === rootID && !focusID;
  const shapedLabel = editingRoot && editDraft?.id === rootID ? editDraft.title : label;
  const shapedNodes = useMemo(() => {
    if (!editingID || editDraft?.id !== editingID || editingRoot) return nodes;
    const target = real(editingID);
    return nodes.map(node => (node.id === target ? { ...node, title: editDraft.title } : node));
  }, [nodes, editingID, editDraft, real, editingRoot]);
  const shapedFull = useMemo(() => (shapedNodes === nodes && shapedLabel === label ? fullLayout : layoutMap(shapedLabel, shapedNodes)), [shapedNodes, nodes, fullLayout, label, shapedLabel]);
  const focused = focusID ? shapedNodes.find(node => node.id === focusID && !node.trashed) : undefined;
  const layout = useMemo(() => {
    if (!focused) return shapedFull;
    const color = shapedFull.nodes.find(item => item.id === focused.id)?.color ?? '';
    return layoutMap(focused.title, focusNodes(shapedNodes, focused.id, color));
  }, [focused, shapedFull, shapedNodes]);
  const primary = selection[selection.length - 1] ?? rootID;

  /** What the header's style buttons show: the open title's styles, or the ones every selected node has throughout. */
  const shownMarks = useMemo(() => {
    if (editingID) return editMarks;
    const titles = layout.nodes.filter(item => selection.includes(item.id)).map(item => item.title);
    return titles.length ? titles.reduce((marks, title) => marks & titleMarks(title), titleMarks(titles[0])) : 0;
  }, [editingID, editMarks, layout, selection]);

  useEffect(() => { setEditDraft(null); }, [editingID]);
  const handleDraft = useCallback((id: string, title: string) => setEditDraft({ id, title }), []);

  const drawnID = useCallback((id: string) => (focusID && id === focusID ? rootID : id), [focusID]);
  const selectOne = useCallback((id: string) => setSelection([id]), []);

  useEffect(() => {
    historyRef.current.clear();
    setSelection([rootID]);
    setEditingID(null);
    setFocusID(null);
    setMenu(null);
    setReveal(null);
    setSelectedLink(null);
    setEditingLink(null);
    setLinkMenu(null);
    setConnectFrom(null);
    setConnectDrag(null);
    setCurving(null);
    setHistoryTick(tick => tick + 1);
  }, [board]);

  useEffect(() => {
    if (!editRoot) return;
    onEditRoot?.();
    setSelection([rootID]);
    setEditingID(rootID);
  }, [board, editRoot, onEditRoot]);
  const [initialView] = useState(() => savedView(board));

  useEffect(() => {
    if (!linkMenu) return;
    const close = (event: Event) => {
      if (event.type === 'keydown') {
        if ((event as { key?: string }).key !== 'Escape') return;
        setLinkMenu(null);
        canvasRef.current?.focus({ preventScroll: true });
        return;
      }
      if (!linkMenuRef.current?.contains(event.target as Element | null)) setLinkMenu(null);
    };
    document.addEventListener('pointerdown', close);
    document.addEventListener('keydown', close);
    requestAnimationFrame(() => linkMenuRef.current?.querySelector<HTMLButtonElement>('[role="menuitem"]')?.focus());
    return () => {
      document.removeEventListener('pointerdown', close);
      document.removeEventListener('keydown', close);
    };
  }, [linkMenu]);

  /** Pans, and zooms out only if it must, so a node that was just added or reached by keyboard is in view. */
  useEffect(() => {
    if (!reveal) return;
    const item = layout.nodes.find(entry => entry.id === reveal.id);
    if (!item) return;
    setReveal(null);
    const rect = nodeBounds(layout, reveal.withParent && item.parent ? [item.id, item.parent] : [item.id]);
    const box = canvasRef.current?.querySelector('.react-flow')?.getBoundingClientRect();
    if (!rect || !box?.width || !box.height) return;
    const view = flow.getViewport();
    const next = revealRect(rect, view, box.width, box.height);
    if (next.x === view.x && next.y === view.y && next.zoom === view.zoom) return;
    const still = window.matchMedia?.('(prefers-reduced-motion: reduce)').matches;
    void flow.setViewport(next, still ? undefined : { duration: revealMs });
  }, [reveal, layout, flow]);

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

  useLayoutEffect(() => {
    const element = menuRef.current, canvas = canvasRef.current;
    if (!menu || !element || !canvas) return;
    const inset = 8;
    element.style.left = `${Math.max(inset, Math.min(menu.x, canvas.clientWidth - element.offsetWidth - inset))}px`;
    element.style.top = `${Math.max(inset, Math.min(menu.y, canvas.clientHeight - element.offsetHeight - inset))}px`;
  }, [menu]);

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
      const blob = await exportMap(format, fullLayout, themeOf(sectionRef.current), linkPaths(fullLayout, boardLinks));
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

  const record = useCallback((before: MapNode[], after: MapNode[], selectBefore: string, selectAfter: string, linksBefore?: MapConnection[], linksAfter?: MapConnection[]) => {
    historyRef.current.push({ before, after, selectBefore, selectAfter, ...(linksAfter?.length ? { linksBefore, linksAfter } : {}) });
    setHistoryTick(tick => tick + 1);
  }, []);

  /** Saves run one after another, each from the note the last one made, so quick changes and undo land in order. */
  const saveLabel = useCallback((text: string) => {
    const change = { text };
    setNewLabel(change);
    labelSaves.current = labelSaves.current.then(async () => {
      const { note: shown, onLabel: save } = latest.current;
      const last = labelNote.current;
      const saved = await save(last && last.modified >= shown.modified ? last : shown, text).catch(() => undefined);
      if (saved) labelNote.current = saved;
      setNewLabel(current => (current !== change ? current : saved ? { text, saved: saved.modified } : null));
    });
  }, []);

  /** Saves new text for the map's center, with any nodes that changed along with it, as one undo step. */
  const applyLabel = useCallback((next: string, after: MapNode[] = []) => {
    const before = after.map(item => store.node(item.id)).filter((item): item is MapNode => !!item);
    historyRef.current.push({ before, after, selectBefore: real(primary), selectAfter: real(primary), labelBefore: label, labelAfter: next });
    setHistoryTick(tick => tick + 1);
    store.changeAll(after);
    saveLabel(next);
  }, [store, real, primary, label, saveLabel]);

  /**
   * Saves one edit as one undo step. A node that did not exist before undoes to trashed. Deleting a node trashes the
   * connections that end at it in the same step, so undo brings them back with it.
   */
  const apply = useCallback((after: MapNode[], selectAfter: string) => {
    if (!after.length) return;
    const before = after.map(item => store.node(item.id) ?? trashNode(item, item.modified));
    const removed = new Set(after.filter(item => item.trashed && !store.node(item.id)?.trashed).map(item => item.id));
    const linksAfter = removed.size ? trashLinksTouching(removed, boardLinks, Date.now()) : [];
    const linksBefore = linksAfter.map(link => links.node(link.id)!).filter(Boolean);
    record(before, after, real(primary), selectAfter, linksBefore, linksAfter);
    store.changeAll(after);
    links.changeAll(linksAfter);
    selectOne(drawnID(selectAfter));
  }, [store, links, boardLinks, record, real, primary, selectOne, drawnID]);

  /** Saves one connection edit as one undo step. A connection that did not exist before undoes to trashed. */
  const applyLinks = useCallback((after: MapConnection[]) => {
    if (!after.length) return;
    const before = after.map(link => links.node(link.id) ?? trashLink(link, link.modified));
    record([], [], real(primary), real(primary), before, after);
    links.changeAll(after);
  }, [links, record, real, primary]);

  /** Connections as the drawn layout uses them: in focus mode the focused node is the drawn root, and the map name is not drawn. */
  const drawnLinks = useMemo(() => boardLinks.flatMap(link => {
    if (!focusID) return [link];
    if (link.from === rootID || link.to === rootID) return [];
    return [{ ...link, from: drawnID(link.from), to: drawnID(link.to) }];
  }), [boardLinks, focusID, drawnID]);

  const selectLink = useCallback((id: string) => {
    setSelectedLink(id);
    setEditingID(null);
    setMenu(null);
    canvasRef.current?.focus({ preventScroll: true });
  }, []);

  const createLink = useCallback((from: string, to: string) => {
    const a = real(from), b = real(to);
    if (!canConnect(a, b, nodes, boardLinks)) return;
    const link = newConnection(board, a, b, Date.now());
    applyLinks([link]);
    setConnectFrom(null);
    selectLink(link.id);
  }, [real, nodes, boardLinks, board, applyLinks, selectLink]);

  const startConnect = useCallback((id: string) => {
    setMenu(null);
    setEditingID(null);
    setSelectedLink(null);
    setSelection([id]);
    setConnectFrom(id);
    canvasRef.current?.focus({ preventScroll: true });
  }, []);

  const restyle = useCallback((id: string, style: LinkStyle) => {
    const link = links.node(id);
    const next = link && restyleLink(link, style, Date.now());
    if (next) applyLinks([next]);
  }, [links, applyLinks]);

  const straighten = useCallback((id: string) => {
    const link = links.node(id);
    const next = link && curveLink(link, 0, 0, Date.now());
    if (next) applyLinks([next]);
  }, [links, applyLinks]);

  const deleteLink = useCallback((id: string) => {
    const link = links.node(id);
    if (!link || link.trashed) return;
    applyLinks([trashLink(link, Date.now())]);
    setSelectedLink(current => (current === id ? null : current));
    setEditingLink(null);
    canvasRef.current?.focus({ preventScroll: true });
  }, [links, applyLinks]);

  const startLinkTitle = useCallback((id: string) => {
    setLinkMenu(null);
    setSelectedLink(id);
    setEditingLink(id);
  }, []);

  const commitLinkTitle = useCallback((id: string, title: string) => {
    setEditingLink(null);
    const link = links.node(id);
    const next = link && retitleLink(link, title, Date.now());
    if (next) applyLinks([next]);
    canvasRef.current?.focus({ preventScroll: true });
  }, [links, applyLinks]);

  const cancelLinkTitle = useCallback(() => {
    setEditingLink(null);
    canvasRef.current?.focus({ preventScroll: true });
  }, []);

  const layoutRef = useRef(layout);
  useEffect(() => { layoutRef.current = layout; }, [layout]);

  /** Drags the midpoint of a connection; letting go bends the line through where it was let go. */
  const startCurve = useCallback((id: string, event: ReactPointerEvent<HTMLDivElement>) => {
    if (event.button !== 0) return;
    event.preventDefault();
    event.stopPropagation();
    const startX = event.clientX, startY = event.clientY;
    let moved = false;
    let last = { x: 0, y: 0 };
    const move = (next: PointerEvent) => {
      if (!moved && Math.hypot(next.clientX - startX, next.clientY - startY) < 3) return;
      moved = true;
      last = flow.screenToFlowPosition({ x: next.clientX, y: next.clientY });
      setCurving({ id, ...last });
    };
    const up = () => {
      window.removeEventListener('pointermove', move);
      window.removeEventListener('pointerup', up);
      window.removeEventListener('pointercancel', up);
      setCurving(null);
      if (!moved) return;
      const link = links.node(id);
      const byID = new Map(layoutRef.current.nodes.map(item => [item.id, item]));
      const from = link && byID.get(drawnID(link.from)), to = link && byID.get(drawnID(link.to));
      if (!link || !from || !to) return;
      const next = curveLink(link, last.x - (from.x + to.x) / 2, last.y - (from.y + to.y) / 2, Date.now());
      if (next) applyLinks([next]);
    };
    window.addEventListener('pointermove', move);
    window.addEventListener('pointerup', up);
    window.addEventListener('pointercancel', up);
  }, [flow, links, drawnID, applyLinks]);

  const handleSelect = useCallback((id: string, extend: boolean) => {
    if (connectFrom) {
      if (id !== connectFrom) createLink(connectFrom, id);
      focusCanvas();
      return;
    }
    setSelectedLink(null);
    setSelection(prev => clickSelection(prev, id, extend));
    if (editingID && editingID !== id) setEditingID(null);
    setMenu(null);
    focusCanvas();
  }, [connectFrom, createLink, editingID, focusCanvas]);

  /** A plain click on empty canvas. Focusing the canvas first blurs an open title field, which saves it. */
  const handlePaneClick = useCallback(() => {
    focusCanvas();
    setEditingID(null);
    setMenu(null);
    setLinkMenu(null);
    setSelectedLink(null);
    setConnectFrom(null);
    setSelection(prev => clickSelection(prev, null, false));
  }, [focusCanvas]);

  const handleStartEdit = useCallback((id: string) => {
    setMenu(null);
    selectOne(id);
    setEditingID(id);
  }, [selectOne]);

  const handleCommitEdit = useCallback((id: string, title: string) => {
    setEditingID(null);
    if (id === rootID && !focusID) {
      const next = cleanTitle(title);
      if (labelName(next) && next !== label) applyLabel(next);
      focusCanvas();
      return;
    }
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
  }, [store, record, focusCanvas, real, focusID, label, applyLabel]);

  const handleCancelEdit = useCallback(() => {
    setEditingID(null);
    focusCanvas();
  }, [focusCanvas]);

  /** Styles the text selected in the open title, or with none open the whole text of every selected node. */
  const handleMark = useCallback((mark: Mark) => {
    if (editingID) { titleEditor.current?.toggle(mark); return; }
    const ids = selection.map(real);
    const styled = styleNodes(nodes, ids, mark, Date.now(), ids.includes(rootID) ? label : undefined);
    if (styled.label !== undefined) { applyLabel(styled.label, styled.nodes); return; }
    if (!styled.nodes.length) return;
    const before = styled.nodes.map(item => store.node(item.id)).filter((item): item is MapNode => !!item);
    record(before, styled.nodes, real(primary), real(primary));
    store.changeAll(styled.nodes);
  }, [editingID, selection, real, nodes, label, applyLabel, store, record, primary]);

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

  /** Opens a node that was just added for its title, and brings it and its parent into view. */
  const startEditing = useCallback((id: string) => {
    selectOne(drawnID(id));
    setEditingID(drawnID(id));
    setReveal({ id: drawnID(id), withParent: true });
  }, [selectOne, drawnID]);

  const handleAddChild = useCallback((parentID: string) => {
    const { node: created, unfolded } = addChildNode(board, nodes, real(parentID), Date.now());
    apply(unfolded ? [created, unfolded] : [created], created.id);
    startEditing(created.id);
  }, [board, nodes, real, apply, startEditing]);

  const handleAddSibling = useCallback((siblingID: string, above = false) => {
    if (siblingID === rootID || layout.nodes.find(item => item.id === siblingID)?.depth === 0) { handleAddChild(siblingID); return; }
    const now = Date.now();
    const created = above ? addSiblingAboveNode(board, nodes, real(siblingID), now) : addSiblingNode(board, nodes, real(siblingID), now);
    apply([created], created.id);
    startEditing(created.id);
  }, [board, nodes, layout, real, apply, startEditing, handleAddChild]);

  /** Shift-Return: a new main node below the whole map, so focus mode ends to show it. */
  const handleAddMain = useCallback(() => {
    const created = addMainNode(board, nodes, fullLayout, Date.now());
    setFocusID(null);
    apply([created], created.id);
    setSelection([created.id]);
    setEditingID(created.id);
    setReveal({ id: created.id, withParent: false });
  }, [board, nodes, fullLayout, apply]);

  /** Drops a node with its center exactly at (x, y), with its subtree. */
  const handleMove = useCallback((id: string, x: number, y: number) => {
    const moved = moveNode(nodes, layout, real(id), x, y, Date.now());
    if (moved) apply([moved], moved.id);
  }, [nodes, layout, real, apply]);

  /**
   * Drops the map name (dx, dy) from where it was. Its branches go with it and the main nodes of their own stay where
   * they are on screen. In focus mode nothing else is drawn, so only the view moves.
   */
  const handleMoveRoot = useCallback((dx: number, dy: number) => {
    const result = moveRoot(focusID ? [] : nodes, dx, dy, Date.now());
    if (!result.dx && !result.dy) return;
    const view = flow.getViewport();
    if (result.nodes.length) apply(result.nodes, real(rootID));
    void flow.setViewport({ x: view.x + result.dx * view.zoom, y: view.y + result.dy * view.zoom, zoom: view.zoom });
  }, [focusID, nodes, flow, apply, real]);

  /** Makes a subtree its own main node, where it is drawn now or at (x, y) while dragging. */
  const handleDetach = useCallback((id: string, at?: { x: number; y: number }) => {
    const target = real(id);
    const item = fullLayout.nodes.find(entry => entry.id === target);
    const point = at && !focusID ? at : item;
    if (!point) return;
    const detached = detachNode(nodes, target, point.x, point.y, Date.now());
    if (!detached) return;
    setFocusID(null);
    apply([detached], detached.id);
    setSelection([detached.id]);
  }, [nodes, fullLayout, focusID, real, apply]);

  /** Option-Command-R: every selected node goes back to automatic layout, as one undo step. */
  const handleResetPositions = useCallback(() => {
    const changed = resetPositions(nodes, selection.map(real), Date.now());
    if (!changed.length) return;
    const before = changed.map(item => store.node(item.id)).filter((item): item is MapNode => !!item);
    record(before, changed, real(primary), real(primary));
    store.changeAll(changed);
  }, [nodes, selection, real, store, record, primary]);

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

  /** The hover minus: the node and its subtree go, and keyboard actions continue from its parent. */
  const handleRemove = useCallback((id: string) => {
    setMenu(null);
    handleDelete(id);
    focusCanvas();
  }, [handleDelete, focusCanvas]);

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

  /** `keepStyle` (Option or Command on drop) keeps the color the node shows instead of taking the new branch's. */
  const handleReparent = useCallback((id: string, targetID: string, keepStyle = false) => {
    const now = Date.now();
    const target = real(targetID);
    const keepColor = keepStyle ? layout.nodes.find(item => item.id === id)?.color ?? '' : '';
    const moved = reparentNode(nodes, real(id), target, now, keepColor);
    if (!moved) return;
    const after: MapNode[] = [moved];
    const parent = target === rootID ? undefined : store.node(target);
    if (parent?.collapsed) after.push({ ...parent, collapsed: false, rev: parent.rev + 1, modified: now });
    apply(after, moved.id);
  }, [nodes, layout, store, real, apply]);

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
    links.applySnapshots(entry.linksBefore ?? []);
    if (entry.labelBefore !== undefined) saveLabel(entry.labelBefore);
    selectOne(drawnID(entry.selectBefore));
    setEditingID(null);
    setEditingLink(null);
    setHistoryTick(tick => tick + 1);
  }, [store, links, saveLabel, selectOne, drawnID]);

  const handleRedo = useCallback(() => {
    const entry = historyRef.current.popRedo();
    if (!entry) return;
    store.applySnapshots(entry.after);
    links.applySnapshots(entry.linksAfter ?? []);
    if (entry.labelAfter !== undefined) saveLabel(entry.labelAfter);
    selectOne(drawnID(entry.selectAfter));
    setEditingID(null);
    setEditingLink(null);
    setHistoryTick(tick => tick + 1);
  }, [store, links, saveLabel, selectOne, drawnID]);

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
    if (editingID || editingLink || renaming || menu || linkMenu) return;
    const mod = event.metaKey || event.ctrlKey;
    const key = event.key;
    if (mod && !event.altKey && !event.shiftKey && key.toLowerCase() === 'l') {
      event.preventDefault();
      if (connectFrom) setConnectFrom(null); else if (selection.length) startConnect(primary);
      return;
    }
    if (key === 'Escape' && connectFrom) {
      event.preventDefault();
      setConnectFrom(null);
      return;
    }
    if (selectedLink && !mod && !event.altKey) {
      if (key === 'Backspace' || key === 'Delete') { event.preventDefault(); deleteLink(selectedLink); return; }
      if (key === 'Escape') { event.preventDefault(); setSelectedLink(null); return; }
      if (key === 'Enter' || key === 'F2') { event.preventDefault(); startLinkTitle(selectedLink); return; }
    }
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
    const style = mod && !event.altKey && !event.shiftKey ? textStyles.find(item => item.key.toLowerCase() === key.toLowerCase()) : undefined;
    if (style) {
      event.preventDefault();
      handleMark(style.mark);
      return;
    }
    if (!selection.length && key !== 'Escape' && !(key in navKeys)) return;
    if (mod && event.altKey && event.code === 'KeyR') {
      event.preventDefault();
      handleResetPositions();
      return;
    }
    if (mod && event.shiftKey && event.code === 'KeyD') {
      event.preventDefault();
      handleDetach(primary);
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
      setReveal({ id: next, withParent: false });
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
      if (event.shiftKey) handleAddMain(); else handleAddSibling(primary, event.altKey);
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
  }, [editingID, editingLink, renaming, menu, linkMenu, connectFrom, selectedLink, startConnect, deleteLink, startLinkTitle,
    layout, selection, primary, focusID, selectOne, exitFocus, openMenuAtNode, handleUndo, handleRedo, handleMark, handleReorder, handleShift,
    handleInsertParent, handleAddChild, handleAddSibling, handleAddMain, handleResetPositions, handleDetach, handleDeleteSingle, handleDeleteSelected,
    handleDelete, handleFoldSelection, handleStartEdit]);

  /** The node whose frame is under the pointer at (x, y), if the dragged node can connect to it. */
  const findDropTarget = useCallback((draggedID: string, x: number, y: number): string | null => {
    if (draggedID === rootID) return null;
    const moving = dragSet(layout, draggedID);
    for (const candidate of [...layout.nodes].reverse()) {
      if (moving.has(candidate.id) || !canReparent(nodes, real(draggedID), real(candidate.id))) continue;
      if (Math.abs(x - candidate.x) <= candidate.width / 2 && Math.abs(y - candidate.y) <= candidate.height / 2) return candidate.id;
    }
    return null;
  }, [layout, nodes, real]);

  /** The drawn node under (x, y) that `from` may connect to. */
  const findConnectTarget = useCallback((from: string, x: number, y: number): string | null => {
    for (const candidate of [...layout.nodes].reverse()) {
      if (candidate.id === from || !canConnect(real(from), real(candidate.id), nodes, boardLinks)) continue;
      if (Math.abs(x - candidate.x) <= candidate.width / 2 && Math.abs(y - candidate.y) <= candidate.height / 2) return candidate.id;
    }
    return null;
  }, [layout, nodes, boardLinks, real]);

  /** A drag that starts with Shift held draws a new connection instead of moving the node. */
  const handleNodeDragStart = useCallback((event: MouseEvent | TouchEvent, dragged: DrawnNode) => {
    const at = 'touches' in event ? event.touches[0] ?? event.changedTouches[0] : event;
    if (!at) return;
    const point = flow.screenToFlowPosition({ x: at.clientX, y: at.clientY });
    grabRef.current = { x: point.x - dragged.position.x, y: point.y - dragged.position.y };
    connectRef.current = event.shiftKey ? dragged.id : null;
    if (connectRef.current) {
      setSelectedLink(null);
      setConnectDrag({ from: dragged.id, x: point.x, y: point.y });
    }
  }, [flow]);

  const handleNodesChange = useCallback((changes: NodeChange<DrawnNode>[]) => {
    for (const change of changes) {
      if (change.type === 'position' && change.position && change.dragging && connectRef.current === change.id) {
        const x = change.position.x + grabRef.current.x, y = change.position.y + grabRef.current.y;
        setConnectDrag({ from: change.id, x, y });
        setDropTargetID(findConnectTarget(change.id, x, y));
        continue;
      }
      if (change.type === 'position' && change.position && change.dragging) {
        if (dragRef.current?.done && dragRef.current.id === change.id) continue;
        const { x, y } = change.position;
        const grab = grabRef.current;
        dragRef.current = { id: change.id, x, y, grabX: grab.x, grabY: grab.y, done: false };
        setDragPos({ id: change.id, x, y });
        setDropTargetID(findDropTarget(change.id, x + grab.x, y + grab.y));
      }
    }
  }, [findDropTarget, findConnectTarget]);

  /**
   * With the pointer over another node the drop reconnects to it, and Option or Command keeps the node's color.
   * Anywhere else the node and its subtree stay exactly where they were let go. A Shift-drag connects to the node
   * it is let go on.
   */
  const handleNodeDragStop = useCallback((event: { altKey: boolean; metaKey: boolean }, dragged: DrawnNode) => {
    const connecting = connectRef.current;
    if (connecting) {
      connectRef.current = null;
      setConnectDrag(null);
      setDropTargetID(null);
      const target = findConnectTarget(connecting, dragged.position.x + grabRef.current.x, dragged.position.y + grabRef.current.y);
      if (target) createLink(connecting, target);
      return;
    }
    const drag = dragRef.current;
    dragRef.current = null;
    setDragPos(null);
    setDropTargetID(null);
    if (!drag || drag.done) return;
    const item = dragged.data.item;
    const home = layout.nodes.find(entry => entry.id === dragged.id) ?? item;
    const x = dragged.position.x + item.width / 2;
    const y = dragged.position.y + item.height / 2;
    if (dragged.id === rootID) { handleMoveRoot(x - home.x, y - home.y); return; }
    const target = findDropTarget(dragged.id, dragged.position.x + drag.grabX, dragged.position.y + drag.grabY);
    if (target) handleReparent(dragged.id, target, event.altKey || event.metaKey);
    else handleMove(dragged.id, x, y);
  }, [layout, findDropTarget, findConnectTarget, createLink, handleReparent, handleMove, handleMoveRoot]);

  const draggingID = dragPos?.id ?? null;
  /** While dragging, Space connects to the node under the pointer at once and `d` detaches the dragged subtree. */
  useEffect(() => {
    if (!draggingID) return;
    const onKey = (event: globalThis.KeyboardEvent) => {
      const drag = dragRef.current;
      const item = drag && layout.nodes.find(entry => entry.id === drag.id);
      if (!drag || drag.done || !item || event.metaKey || event.ctrlKey) return;
      const finish = () => {
        event.preventDefault();
        event.stopPropagation();
        drag.done = true;
        setDragPos(null);
        setDropTargetID(null);
      };
      if (event.key === ' ') {
        const target = findDropTarget(drag.id, drag.x + drag.grabX, drag.y + drag.grabY);
        if (!target) { event.preventDefault(); event.stopPropagation(); return; }
        finish();
        handleReparent(drag.id, target, event.altKey);
      } else if (event.key.toLowerCase() === 'd' && drag.id !== rootID) {
        finish();
        handleDetach(drag.id, { x: drag.x + item.width / 2, y: drag.y + item.height / 2 });
      }
    };
    window.addEventListener('keydown', onKey, true);
    return () => window.removeEventListener('keydown', onKey, true);
  }, [draggingID, layout, findDropTarget, handleReparent, handleDetach]);

  const selected = useMemo(() => new Set(selection), [selection]);

  /** While a node is dragged, its whole subtree follows it. */
  const shown = useMemo(() => {
    const item = dragPos && layout.nodes.find(entry => entry.id === dragPos.id);
    if (!dragPos || !item) return layout;
    return dragPreview(layout, item.id, dragPos.x - (item.x - item.width / 2), dragPos.y - (item.y - item.height / 2));
  }, [layout, dragPos]);

  const drawn = useMemo<DrawnNode[]>(() => shown.nodes.map(item => {
    return {
      id: item.id,
      type: 'mind',
      position: { x: item.x - item.width / 2, y: item.y - item.height / 2 },
      width: item.width,
      height: item.height,
      style: { width: item.width, height: item.height },
      data: {
        item,
        selected: selected.has(item.id),
        editing: editingID === item.id,
        dropTarget: dropTargetID === item.id,
        optionHeld,
        editor: titleEditor,
        onSelect: handleSelect,
        onStartEdit: handleStartEdit,
        onCommitEdit: handleCommitEdit,
        onCancelEdit: handleCancelEdit,
        onDraft: handleDraft,
        onMarks: setEditMarks,
        onToggle: handleToggle,
        onAddChild: handleAddChild,
        onRemove: handleRemove,
        onMenu: openMenu,
      },
      draggable: editingID !== item.id,
      connectable: false,
      selectable: false,
      focusable: false,
    };
  }), [shown, selected, editingID, dropTargetID, optionHeld, handleSelect, handleStartEdit, handleCommitEdit, handleCancelEdit, handleDraft, handleToggle, handleAddChild,
    handleRemove, openMenu]);

  /** The connections drawn on the shown layout, following a dragged node and a midpoint being bent. */
  const paths = useMemo(() => {
    const byID = new Map(shown.nodes.map(item => [item.id, item]));
    const bent = !curving ? drawnLinks : drawnLinks.map(link => {
      const from = byID.get(link.from), to = byID.get(link.to);
      if (link.id !== curving.id || !from || !to) return link;
      return { ...link, curveX: curving.x - (from.x + to.x) / 2, curveY: curving.y - (from.y + to.y) / 2 };
    });
    return linkPaths(shown, bent);
  }, [shown, drawnLinks, curving]);

  const linkLabel = useCallback((path: LinkPath) => {
    const link = drawnLinks.find(item => item.id === path.id);
    const title = (id: string) => plainTitle(shown.nodes.find(item => item.id === id)?.title ?? '');
    const ends = link ? `${title(link.from)} to ${title(link.to)}` : '';
    return path.title ? `Connection ${path.title}, ${ends}` : `Connection, ${ends}`;
  }, [drawnLinks, shown]);

  const edges = useMemo<Edge[]>(() => [
    ...layout.edges.map(edge => ({
      id: `${edge.from}->${edge.to}`,
      source: edge.from,
      target: edge.to,
      sourceHandle: edge.side > 0 ? 'r-src' : 'l-src',
      targetHandle: edge.side > 0 ? 'l-tgt' : 'r-tgt',
      type: 'default',
      style: { stroke: edge.color, strokeWidth: 2 },
      selectable: false,
      focusable: false,
    })),
    ...paths.map((path): DrawnLink => {
      const link = drawnLinks.find(item => item.id === path.id)!;
      return {
        id: `link:${path.id}`,
        source: link.from,
        target: link.to,
        sourceHandle: 'r-src',
        targetHandle: 'l-tgt',
        type: 'link',
        className: 'nopan',
        selectable: false,
        focusable: false,
        data: {
          path,
          label: linkLabel(path),
          selected: selectedLink === path.id,
          editing: editingLink === path.id,
          onCommitTitle: commitLinkTitle,
          onCancelTitle: cancelLinkTitle,
          onCurveStart: startCurve,
          onStraighten: straighten,
        },
      };
    }),
  ], [layout, paths, drawnLinks, linkLabel, selectedLink, editingLink, commitLinkTitle, cancelLinkTitle, startCurve, straighten]);

  const linkID = (edge: Edge) => (edge.type === 'link' ? edge.id.slice('link:'.length) : null);

  const openLinkMenu = useCallback((id: string, x: number, y: number) => {
    const box = canvasRef.current?.getBoundingClientRect();
    if (!box) return;
    selectLink(id);
    setLinkMenu({ id, x: x - box.left, y: y - box.top });
  }, [selectLink]);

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
    if (next && next !== name) applyLabel(plainSource(next));
  };

  const activeLink = selectedLink ? boardLinks.find(link => link.id === selectedLink && !link.trashed) : undefined;
  const menuLink = linkMenu ? boardLinks.find(link => link.id === linkMenu.id && !link.trashed) : undefined;
  const connectName = connectFrom ? plainTitle(layout.nodes.find(item => item.id === connectFrom)?.title ?? label) : '';
  const connectStart = connectDrag ? layout.nodes.find(item => item.id === connectDrag.from) : undefined;
  const menuItem = menu ? layout.nodes.find(item => item.id === menu.id) : undefined;
  const menuIsRoot = menu?.id === rootID;
  const menuIsMain = menuItem?.depth === 0;
  const menuNode = menu && !menuIsRoot ? store.node(real(menu.id)) : undefined;
  const canReset = selection.some(id => { const item = store.node(real(id)); return !!item && hasPosition(item) && !item.floating; });
  const selectedNodes = selection.filter(id => id !== rootID);
  const runMenu = (action: () => void) => {
    setMenu(null);
    action();
    focusCanvas();
  };
  /** A press on a style button leaves the keyboard where it is, so an open title stays open with its text selected. */
  const keepFocus = (event: ReactMouseEvent) => event.preventDefault();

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
          <button
            type="button"
            className="btn-subtle"
            aria-pressed={!!connectFrom}
            title={connectFrom ? 'Cancel Connection' : 'Create Connection (⌘L)'}
            onClick={() => { if (connectFrom) setConnectFrom(null); else startConnect(primary); }}
          >{connectFrom ? 'Cancel Connection' : 'Create Connection'}</button>
          <button type="button" className="btn-subtle" aria-label="Undo" disabled={!historyRef.current.canUndo} onClick={handleUndo}>Undo</button>
          <button type="button" className="btn-subtle" aria-label="Redo" disabled={!historyRef.current.canRedo} onClick={handleRedo}>Redo</button>
          <div className="mindmap-format" role="group" aria-label="Text style">
            {textStyles.map(item => <button
              key={item.mark}
              type="button"
              className={`btn-toggle mindmap-format-${item.mark}`}
              aria-label={item.name}
              aria-pressed={(shownMarks & markBits[item.mark]) !== 0}
              title={`${item.name} (${modKey}${item.key})`}
              disabled={!editingID && !selection.length}
              onMouseDown={keepFocus}
              onClick={() => handleMark(item.mark)}
            >{item.key}</button>)}
            <button
              type="button"
              className="btn-toggle"
              aria-label="Line Break"
              title="Line Break (Shift-Return)"
              disabled={!editingID}
              onMouseDown={keepFocus}
              onClick={() => titleEditor.current?.insertBreak()}
            ><span aria-hidden="true">↵</span></button>
          </div>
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
        {trail.map(node => <span key={node.id} className="mindmap-crumb"><span aria-hidden="true">›</span><button type="button" className="btn-subtle" onClick={() => enterFocus(node.id)}>{plainTitle(node.title)}</button></span>)}
        <span className="mindmap-crumb"><span aria-hidden="true">›</span><span aria-current="location">{plainTitle(focused.title)}</span></span>
        <button type="button" className="btn-subtle mindmap-exit-focus" onClick={exitFocus}>Exit Focus</button>
      </nav>}
      {status && <p className="kanban-status" role="status">{status}</p>}
      {exportError && <p className="kanban-status" role="alert">{exportError}</p>}
      {connectFrom && <p className="mindmap-connect-hint" role="status">
        Choose a node to connect to {connectName}.
        <button type="button" className="btn-subtle" onClick={() => { setConnectFrom(null); focusCanvas(); }}>Cancel</button>
      </p>}
      {activeLink && <div className="mindmap-link-bar" role="toolbar" aria-label="Connection">
        <span className="mindmap-link-bar-name">{activeLink.title || 'Connection'}</span>
        <button type="button" className="btn-subtle" onClick={() => startLinkTitle(activeLink.id)}>{activeLink.title ? 'Edit Title' : 'Add Title'}</button>
        {(activeLink.curveX !== 0 || activeLink.curveY !== 0) && <button type="button" className="btn-subtle" onClick={() => straighten(activeLink.id)}>Straighten</button>}
        <label>Start
          <select value={activeLink.startMarker} onChange={event => restyle(activeLink.id, { startMarker: event.target.value })}>
            {linkMarkers.map(marker => <option key={marker} value={marker}>{markerNames[marker]}</option>)}
          </select>
        </label>
        <label>End
          <select value={activeLink.endMarker} onChange={event => restyle(activeLink.id, { endMarker: event.target.value })}>
            {linkMarkers.map(marker => <option key={marker} value={marker}>{markerNames[marker]}</option>)}
          </select>
        </label>
        <label>Width
          <select value={activeLink.width} onChange={event => restyle(activeLink.id, { width: Number(event.target.value) })}>
            {linkWidths.map(width => <option key={width} value={width}>{width} pt</option>)}
          </select>
        </label>
        <label>
          <input type="checkbox" checked={activeLink.dashed} onChange={event => restyle(activeLink.id, { dashed: event.target.checked })} />
          Dashed
        </label>
        <label>Color
          <select value={activeLink.color} onChange={event => restyle(activeLink.id, { color: event.target.value })}>
            {linkColorNames.map(item => <option key={item.name} value={item.value}>{item.name}</option>)}
          </select>
        </label>
        <button type="button" className="btn-subtle mindmap-link-delete" onClick={() => deleteLink(activeLink.id)}>Delete Connection</button>
      </div>}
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
          edgeTypes={edgeTypes}
          colorMode={dark ? 'dark' : 'light'}
          fitView={!initialView}
          defaultViewport={initialView}
          onMoveEnd={(_, view) => saveView(board, view)}
          fitViewOptions={fitOptions}
          minZoom={0.2}
          maxZoom={2.5}
          nodesDraggable
          nodesConnectable={false}
          elementsSelectable={false}
          selectionKeyCode={null}
          multiSelectionKeyCode={null}
          deleteKeyCode={null}
          nodesFocusable={false}
          edgesFocusable={false}
          autoPanOnNodeDrag
          autoPanSpeed={edgeScrollSpeed}
          onNodesChange={handleNodesChange}
          onNodeDragStart={handleNodeDragStart}
          onNodeDragStop={handleNodeDragStop}
          onEdgeClick={(event, edge) => {
            const id = linkID(edge);
            if (!id) return;
            event.stopPropagation();
            if (connectFrom) return;
            selectLink(id);
          }}
          onEdgeDoubleClick={(event, edge) => {
            const id = linkID(edge);
            if (!id) return;
            event.stopPropagation();
            startLinkTitle(id);
          }}
          onEdgeContextMenu={(event, edge) => {
            const id = linkID(edge);
            if (!id) return;
            event.preventDefault();
            event.stopPropagation();
            setMenu(null);
            openLinkMenu(id, event.clientX, event.clientY);
          }}
          onPaneClick={handlePaneClick}
          onPaneContextMenu={event => { event.preventDefault(); setMenu(null); setLinkMenu(null); }}
        >
          <Controls showInteractive={false} fitViewOptions={fitOptions} />
          {connectDrag && connectStart && <ViewportPortal>
            <svg className="mindmap-connect-line" aria-hidden="true">
              <line x1={connectStart.x} y1={connectStart.y} x2={connectDrag.x} y2={connectDrag.y} />
            </svg>
          </ViewportPortal>}
        </ReactFlow>
        {linkMenu && menuLink && <div
          ref={linkMenuRef}
          className="repo-menu mindmap-menu"
          role="menu"
          aria-label="Actions for connection"
          style={{ left: linkMenu.x, top: linkMenu.y }}
          onKeyDown={event => {
            if (event.key !== 'ArrowDown' && event.key !== 'ArrowUp') return;
            event.preventDefault();
            const items = [...(linkMenuRef.current?.querySelectorAll<HTMLButtonElement>('[role="menuitem"]') ?? [])];
            const at = items.indexOf(document.activeElement as HTMLButtonElement);
            items[(at + (event.key === 'ArrowDown' ? 1 : items.length - 1)) % items.length]?.focus();
          }}
        >
          <button type="button" role="menuitem" onClick={() => startLinkTitle(menuLink.id)}>{menuLink.title ? 'Edit Title' : 'Add Title'}</button>
          {(menuLink.curveX !== 0 || menuLink.curveY !== 0) && <button type="button" role="menuitem" onClick={() => { setLinkMenu(null); straighten(menuLink.id); focusCanvas(); }}>Straighten</button>}
          <button type="button" role="menuitem" onClick={() => { setLinkMenu(null); restyle(menuLink.id, { dashed: !menuLink.dashed }); focusCanvas(); }}>{menuLink.dashed ? 'Solid Line' : 'Dashed Line'}</button>
          <button type="button" role="menuitem" onClick={() => { setLinkMenu(null); restyle(menuLink.id, { endMarker: menuLink.endMarker === 'arrow' ? 'none' : 'arrow' }); focusCanvas(); }}>{menuLink.endMarker === 'arrow' ? 'Remove Arrow' : 'Add Arrow'}</button>
          <button type="button" role="menuitem" onClick={() => { setLinkMenu(null); deleteLink(menuLink.id); }}>Delete Connection</button>
        </div>}
        {menu && menuItem && <div
          ref={menuRef}
          className="repo-menu mindmap-menu"
          role="menu"
          aria-label={`Actions for ${plainTitle(menuItem.title)}`}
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
          {!menuIsMain && <button type="button" role="menuitem" onClick={() => runMenu(() => handleAddSibling(menu.id))}>Add Sibling</button>}
          {menuIsRoot && !focused && <button type="button" role="menuitem" onClick={() => runMenu(handleAddMain)}>New Main Node</button>}
          {!menuIsMain && menuNode && <button type="button" role="menuitem" onClick={() => runMenu(() => handleDetach(menu.id))}>Detach</button>}
          {canReset && <button type="button" role="menuitem" onClick={() => runMenu(handleResetPositions)}>Reset Position</button>}
          {!menuIsRoot && menuItem.children > 0 && <button type="button" role="menuitem" onClick={() => runMenu(() => (selectedNodes.length > 1 ? handleFoldSelection() : handleToggle(menu.id)))}>{menuItem.collapsed ? 'Unfold' : 'Fold'}</button>}
          <button type="button" role="menuitem" onClick={() => runMenu(() => startConnect(menu.id))}>Create Connection</button>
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
