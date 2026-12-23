import { memo, useMemo, useRef, useState, useSyncExternalStore, type CSSProperties, type FormEvent } from 'react';
import { Controls, Handle, Position, ReactFlow, ReactFlowProvider, type Edge, type Node, type NodeProps } from '@xyflow/react';
import '@xyflow/react/dist/style.css';
import type { Note } from '../library.ts';
import { layoutMap, parseMap, rootID, type LayoutNode } from './model.ts';
import type { MindMapStore } from './store.ts';

type MapNodeData = { item: LayoutNode; onToggle: (id: string) => void };
type DrawnNode = Node<MapNodeData, 'mind'>;

const handleStyle = { opacity: 0, pointerEvents: 'none' as const };
const fitOptions = { padding: 0.2, maxZoom: 1.25 };

const MindNode = memo(function MindNode({ data }: NodeProps<DrawnNode>) {
  const { item, onToggle } = data;
  const root = item.id === rootID;
  const foldable = !root && item.children > 0;
  const label = item.collapsed ? `Expand ${item.title}, ${item.hidden} hidden` : `Collapse ${item.title}`;
  return (
    <div className={root ? 'mindmap-node mindmap-root' : 'mindmap-node'} data-node={item.id} data-depth={item.depth} style={{ '--branch': item.color || 'var(--dear-accent)' } as CSSProperties}>
      <Handle id="l-tgt" type="target" position={Position.Left} style={handleStyle} isConnectable={false} />
      <Handle id="r-tgt" type="target" position={Position.Right} style={handleStyle} isConnectable={false} />
      <Handle id="l-src" type="source" position={Position.Left} style={handleStyle} isConnectable={false} />
      <Handle id="r-src" type="source" position={Position.Right} style={handleStyle} isConnectable={false} />
      <span className="mindmap-title">{item.title}</span>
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
  const editing = useRef(false);
  const board = note.id.toUpperCase();
  const nodes = useMemo(() => [...all.values()].filter(node => node.board.toUpperCase() === board), [all, board]);
  const layout = useMemo(() => layoutMap(name, nodes), [name, nodes]);
  const toggle = useMemo(() => (id: string) => store.toggle(id), [store]);
  const drawn = useMemo<DrawnNode[]>(() => layout.nodes.map(item => ({
    id: item.id,
    type: 'mind',
    position: { x: item.x - item.width / 2, y: item.y - item.height / 2 },
    width: item.width,
    height: item.height,
    style: { width: item.width, height: item.height },
    data: { item, onToggle: toggle },
    draggable: false,
    connectable: false,
    selectable: false,
  })), [layout, toggle]);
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
    if (!editing.current) return;
    editing.current = false;
    const next = draft.trim().replace(/\s+/g, ' ');
    setRenaming(false);
    if (!next || next === name) return;
    setShownName(next);
    void Promise.resolve(onRename(note, next)).catch(() => setShownName(null));
  };

  return (
    <section className="mindmap" aria-label={`Mind map ${name}`}>
      <header className="mindmap-header">
        {renaming
          ? <form className="mindmap-rename" onSubmit={submit}>
              <input aria-label="Mind map name" value={draft} autoFocus onChange={event => setDraft(event.target.value)} onBlur={submit} onKeyDown={event => { if (event.key === 'Escape') { event.preventDefault(); editing.current = false; setRenaming(false); } }} />
            </form>
          : <h2 className="mindmap-name">{name}</h2>}
        {!renaming && <button type="button" className="btn-subtle" onClick={() => { editing.current = true; setDraft(name); setRenaming(true); }}>Rename</button>}
      </header>
      {status && <p className="kanban-status" role="status">{status}</p>}
      <div className="mindmap-canvas">
        <ReactFlow
          nodes={drawn}
          edges={edges}
          nodeTypes={nodeTypes}
          colorMode={dark ? 'dark' : 'light'}
          fitView
          fitViewOptions={fitOptions}
          minZoom={0.2}
          maxZoom={2.5}
          nodesDraggable={false}
          nodesConnectable={false}
          elementsSelectable={false}
        >
          <Controls showInteractive={false} fitViewOptions={fitOptions} />
        </ReactFlow>
      </div>
    </section>
  );
}
