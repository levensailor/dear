import { useEffect, useRef, useState } from 'react';
import { draggable, dropTargetForElements } from '@atlaskit/pragmatic-drag-and-drop/adapter/element-adapter';
import { combine } from '@atlaskit/pragmatic-drag-and-drop/combine';
import { attachClosestEdge } from '@atlaskit/pragmatic-drag-and-drop-hitbox/closest-edge/attach-closest-edge';
import { extractClosestEdge } from '@atlaskit/pragmatic-drag-and-drop-hitbox/closest-edge/extract-closest-edge';
import type { Edge } from '@atlaskit/pragmatic-drag-and-drop-hitbox/types';
import { cardDragData, cardTargetData, isCardDrag } from './dnd.ts';
import { Glyph } from './glyphs.tsx';
import type { Card } from './model.ts';

/** Text edits wait this long after typing stops before they save, so a sentence is one record write. */
const textSaveMs = 600;

type Props = {
  card: Card;
  lane: string;
  open: boolean;
  register: (id: string, node: HTMLElement | null) => void;
  onOpen: (id: string | null) => void;
  onEdit: (id: string, change: { title?: string; text?: string }) => void;
  onRemove: (id: string) => void;
  onMenu: (id: string, anchor: DOMRect) => void;
};

export function KanbanCardView({ card, lane, open, register, onOpen, onEdit, onRemove, onMenu }: Props) {
  const ref = useRef<HTMLDivElement | null>(null);
  const [dragging, setDragging] = useState(false);
  const [edge, setEdge] = useState<Edge | null>(null);

  useEffect(() => {
    const element = ref.current;
    if (!element) return;
    return combine(
      draggable({
        element,
        canDrag: () => !open,
        getInitialData: () => cardDragData(card.id, card.title),
        onDragStart: () => setDragging(true),
        onDrop: () => setDragging(false),
      }),
      dropTargetForElements({
        element,
        canDrop: ({ source }) => isCardDrag(source.data),
        getData: ({ input }) => attachClosestEdge(cardTargetData(card.id, lane), { element, input, allowedEdges: ['top', 'bottom'] }),
        getIsSticky: () => true,
        onDrag: ({ self, source }) => setEdge(source.data.id === card.id ? null : extractClosestEdge(self.data)),
        onDragLeave: () => setEdge(null),
        onDrop: () => setEdge(null),
      }),
    );
  }, [card.id, card.title, lane, open]);

  const setRef = (node: HTMLDivElement | null) => {
    ref.current = node;
    register(card.id, node);
  };

  if (open) return <div ref={setRef} className="kanban-card kanban-card-open" data-card={card.id}>
    <CardEditor card={card} onEdit={onEdit} onRemove={() => onRemove(card.id)} onClose={() => onOpen(null)} />
  </div>;

  return <div
    ref={setRef}
    className={`kanban-card${dragging ? ' kanban-card-ghost' : ''}`}
    data-card={card.id}
    role="button"
    tabIndex={0}
    aria-label={`${card.title}. Press Enter to open, or the menu key to move or remove it.`}
    onClick={() => onOpen(card.id)}
    onKeyDown={event => {
      if (event.target !== event.currentTarget) return;
      if (event.key === 'Enter' || event.key === ' ') { event.preventDefault(); onOpen(card.id); }
      if (event.key === 'ContextMenu' || (event.shiftKey && event.key === 'F10')) { event.preventDefault(); onMenu(card.id, event.currentTarget.getBoundingClientRect()); }
    }}
    onContextMenu={event => { event.preventDefault(); onMenu(card.id, new DOMRect(event.clientX, event.clientY, 0, 0)); }}
  >
    {edge && <span className={`kanban-drop-line kanban-drop-${edge}`} aria-hidden="true" />}
    <span className="kanban-card-title">{card.title}</span>
    {card.text.trim() && <span className="kanban-card-more" aria-hidden="true">…</span>}
    <button type="button" className="kanban-icon kanban-card-menu" aria-label={`Move or remove ${card.title}`} onClick={event => { event.stopPropagation(); onMenu(card.id, event.currentTarget.getBoundingClientRect()); }}>
      <Glyph name="more" />
    </button>
  </div>;
}

/**
 * The open card: its title and details edit in place, and extra text shows only here. Leaving it, by clicking
 * anywhere else, saves and closes it the way Done does.
 */
function CardEditor({ card, onEdit, onRemove, onClose }: { card: Card; onEdit: Props['onEdit']; onRemove: () => void; onClose: () => void }) {
  const [title, setTitle] = useState(card.title);
  const [text, setText] = useState(card.text);
  const timer = useRef<ReturnType<typeof setTimeout> | undefined>(undefined);
  const latest = useRef({ title, text });
  latest.current = { title, text };

  const commit = () => {
    if (timer.current) clearTimeout(timer.current);
    timer.current = undefined;
    onEdit(card.id, latest.current);
  };
  const later = () => {
    if (timer.current) clearTimeout(timer.current);
    timer.current = setTimeout(commit, textSaveMs);
  };
  useEffect(() => () => { if (timer.current) { clearTimeout(timer.current); onEdit(card.id, latest.current); } }, []); // eslint-disable-line react-hooks/exhaustive-deps

  return <div
    className="kanban-editor"
    onBlur={event => {
      // Switching to another app blurs the field too; the card stays open for when the window comes back.
      if (!document.hasFocus() || event.currentTarget.contains(event.relatedTarget as Node | null)) return;
      commit();
      onClose();
    }}
    onKeyDown={event => { if (event.key === 'Escape') { event.preventDefault(); commit(); onClose(); } }}
  >
    <input
      aria-label="Card name"
      value={title}
      autoFocus
      onFocus={event => event.currentTarget.select()}
      onChange={event => { setTitle(event.target.value); later(); }}
      onKeyDown={event => { if (event.key === 'Enter') { event.preventDefault(); commit(); onClose(); } }}
    />
    <textarea aria-label="Card details" rows={3} placeholder="Details" value={text} onChange={event => { setText(event.target.value); later(); }} />
    <div className="kanban-editor-actions">
      <button type="button" className="kanban-icon kanban-trash" aria-label="Remove card" title="Remove" onClick={() => { commit(); onRemove(); }}><Glyph name="trash" /></button>
      <button type="button" className="kanban-done" onClick={() => { commit(); onClose(); }}>Done</button>
    </div>
  </div>;
}
