import { useEffect, useRef, useState } from 'react';
import { draggable, dropTargetForElements } from '@atlaskit/pragmatic-drag-and-drop/adapter/element-adapter';
import { autoScrollForElements } from '@atlaskit/pragmatic-drag-and-drop-auto-scroll/element';
import { combine } from '@atlaskit/pragmatic-drag-and-drop/combine';
import { attachClosestEdge } from '@atlaskit/pragmatic-drag-and-drop-hitbox/closest-edge/attach-closest-edge';
import { extractClosestEdge } from '@atlaskit/pragmatic-drag-and-drop-hitbox/closest-edge/extract-closest-edge';
import type { Edge } from '@atlaskit/pragmatic-drag-and-drop-hitbox/types';
import { KanbanCardView } from './Card.tsx';
import { isCardDrag, isKanbanDrag, isLaneDrag, laneDragData, laneTargetData } from './dnd.ts';
import { Glyph } from './glyphs.tsx';
import type { Card, Lane } from './model.ts';

type Props = {
  lane: Lane;
  cards: Card[];
  openCard: string | null;
  editing: boolean;
  register: (id: string, node: HTMLElement | null) => void;
  registerLane: (id: string, node: HTMLElement | null) => void;
  onOpen: (id: string | null) => void;
  onEdit: (id: string, change: { title?: string; text?: string }) => void;
  onRemoveCard: (id: string) => void;
  onCardMenu: (id: string, anchor: DOMRect) => void;
  onLaneMenu: (id: string, anchor: DOMRect) => void;
  onRename: (id: string, name: string | null) => void;
  onStartRename: (id: string) => void;
  onAddCard: (lane: string) => void;
};

export function KanbanLaneView(props: Props) {
  const { lane, cards, openCard, editing } = props;
  const column = useRef<HTMLElement | null>(null);
  const header = useRef<HTMLElement | null>(null);
  const list = useRef<HTMLDivElement | null>(null);
  const [dragging, setDragging] = useState(false);
  const [tinted, setTinted] = useState(false);
  const [edge, setEdge] = useState<Edge | null>(null);

  useEffect(() => {
    const element = column.current;
    const handle = header.current;
    const scroller = list.current;
    if (!element || !handle || !scroller) return;
    return combine(
      draggable({
        element,
        dragHandle: handle,
        canDrag: () => !editing,
        getInitialData: () => laneDragData(lane.id, lane.name),
        onDragStart: () => setDragging(true),
        onDrop: () => setDragging(false),
      }),
      dropTargetForElements({
        element,
        canDrop: ({ source }) => isKanbanDrag(source.data),
        getData: ({ input, source }) => isLaneDrag(source.data)
          ? attachClosestEdge(laneTargetData(lane.id), { element, input, allowedEdges: ['left', 'right'] })
          : laneTargetData(lane.id),
        getIsSticky: () => true,
        onDrag: ({ self, source, location }) => {
          if (isLaneDrag(source.data)) {
            setEdge(source.data.id === lane.id ? null : extractClosestEdge(self.data));
            return;
          }
          setTinted(location.current.dropTargets[0]?.element === element);
        },
        onDragLeave: () => { setEdge(null); setTinted(false); },
        onDrop: () => { setEdge(null); setTinted(false); },
      }),
      autoScrollForElements({ element: scroller, canScroll: ({ source }) => isCardDrag(source.data) }),
    );
  }, [lane.id, lane.name, editing]);

  const setColumn = (node: HTMLElement | null) => {
    column.current = node;
    props.registerLane(lane.id, node);
  };

  return <section
    ref={setColumn}
    className={`kanban-lane${dragging ? ' kanban-lane-ghost' : ''}${tinted ? ' kanban-lane-target' : ''}`}
    data-lane={lane.id}
    aria-label={`${lane.name}, ${cards.length} ${cards.length === 1 ? 'card' : 'cards'}`}
  >
    {edge && <span className={`kanban-lane-line kanban-drop-${edge}`} aria-hidden="true" />}
    <header ref={header} className="kanban-lane-head">
      {editing
        ? <LaneName name={lane.name} onDone={name => props.onRename(lane.id, name)} />
        : <button type="button" className="kanban-lane-title" onClick={() => props.onStartRename(lane.id)} aria-label={`Rename ${lane.name}`}>{lane.name}</button>}
      <span className="kanban-count" aria-hidden="true">{cards.length}</span>
      <button type="button" className="kanban-icon" aria-label={`Move or remove ${lane.name}`} onClick={event => props.onLaneMenu(lane.id, event.currentTarget.getBoundingClientRect())}>
        <Glyph name="more" />
      </button>
    </header>
    <div ref={list} className="kanban-cards">
      {cards.map(card => <KanbanCardView
        key={card.id}
        card={card}
        lane={lane.id}
        open={openCard === card.id}
        register={props.register}
        onOpen={props.onOpen}
        onEdit={props.onEdit}
        onRemove={props.onRemoveCard}
        onMenu={props.onCardMenu}
      />)}
    </div>
    <button type="button" className="kanban-add" aria-label={`Add a card to ${lane.name}`} onClick={() => props.onAddCard(lane.id)}>
      <Glyph name="plus" />
    </button>
  </section>;
}

/** A lane name edits in place. Enter or leaving the field saves it; Escape keeps the old name. */
function LaneName({ name, onDone }: { name: string; onDone: (name: string | null) => void }) {
  const [value, setValue] = useState(name);
  const done = useRef(false);
  const finish = (next: string | null) => {
    if (done.current) return;
    done.current = true;
    onDone(next);
  };
  return <input
    className="kanban-lane-input"
    aria-label="Lane name"
    value={value}
    autoFocus
    onFocus={event => event.currentTarget.select()}
    onChange={event => setValue(event.target.value)}
    onBlur={() => finish(value)}
    onKeyDown={event => {
      if (event.key === 'Enter') { event.preventDefault(); finish(value); }
      if (event.key === 'Escape') { event.preventDefault(); finish(null); }
    }}
  />;
}
