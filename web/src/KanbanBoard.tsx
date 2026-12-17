import { useRef, useState } from 'react';
import { Kanban, type BoardData, type BoardItem } from 'react-kanban-kit';
import { addCard, addLane, boardBody, deleteCard, deleteLane, moveCard, moveLane, parseBoard, renameCard, renameLane, setCardText, type KanbanBoard as Board } from './kanban.ts';
import type { Note } from './library.ts';

type Editor = { id: string; kind: 'card' | 'lane'; title: string; text: string; x: number; y: number };

function boardData(name: string, board: Board): BoardData {
  const lanes = [...board.lanes].sort((a, b) => a.order - b.order || a.id.localeCompare(b.id));
  const data: BoardData = {
    root: { id: 'root', title: name, parentId: null, children: lanes.map(lane => lane.id), totalChildrenCount: lanes.length },
  };
  for (const lane of lanes) {
    const cards = [...lane.cards].sort((a, b) => a.order - b.order || a.id.localeCompare(b.id));
    data[lane.id] = { id: lane.id, title: lane.name, parentId: 'root', children: cards.map(card => card.id), totalChildrenCount: cards.length };
    for (const card of cards) {
      data[card.id] = {
        id: card.id,
        title: card.title,
        parentId: lane.id,
        children: [],
        totalChildrenCount: 0,
        type: 'card',
        content: { text: card.text },
      };
    }
  }
  return data;
}

function place(rect: DOMRect): { x: number; y: number } {
  return { x: Math.min(rect.left, window.innerWidth - 260), y: Math.min(rect.bottom + 8, window.innerHeight - 180) };
}

export function KanbanBoardView({ note, onChange }: { note: Note; onChange: (body: string) => void | Promise<unknown> }) {
  const [shown, setShown] = useState<string | null>(null);
  if (shown !== null && note.body === shown) setShown(null);
  const parsed = parseBoard(shown ?? note.body);
  const [edit, setEdit] = useState<Editor | null>(null);
  const dragged = useRef(false);
  const drag = useRef<{ kind: 'card' | 'lane'; id: string } | null>(null);
  const boardRef = useRef<Board | null>(parsed?.board ?? null);
  const nameRef = useRef(parsed?.name ?? '');
  if (!parsed) return null;
  const { name, board } = parsed;
  const reveal = (text: string) => {
    setShown(text);
    void Promise.resolve(onChange(text)).catch(() => setShown(current => current === text ? null : current));
  };
  boardRef.current = board;
  nameRef.current = name;
  const commit = (next: Board) => reveal(boardBody(name, next));
  const saveEdit = (next: Editor) => {
    const current = boardRef.current;
    const title = nameRef.current;
    if (!current) return;
    const updated = next.kind === 'lane'
      ? renameLane(current, next.id, next.title)
      : setCardText(renameCard(current, next.id, next.title), next.id, next.text);
    reveal(boardBody(title, updated));
    setEdit(null);
  };
  const arm = (kind: 'card' | 'lane', id: string) => {
    if (drag.current?.id === id) return;
    drag.current = { kind, id };
    dragged.current = true;
    const point = { x: 0, y: 0 };
    let moved = false;
    const move = (event: PointerEvent) => { moved = true; point.x = event.clientX; point.y = event.clientY; };
    const up = () => {
      window.removeEventListener('pointermove', move);
      const item = drag.current;
      drag.current = null;
      const current = boardRef.current;
      const title = nameRef.current;
      if (!moved || !item || !current) return;
      const inside = [...document.querySelectorAll('.kanban-board .rkk-column-outer')].some(column => {
        const rect = column.getBoundingClientRect();
        return point.x >= rect.left && point.x <= rect.right && point.y >= rect.top && point.y <= rect.bottom;
      });
      if (inside) return;
      const next = item.kind === 'lane' ? deleteLane(current, item.id) : deleteCard(current, item.id);
      reveal(boardBody(title, next));
    };
    window.addEventListener('pointermove', move);
    window.addEventListener('pointerup', up, { once: true });
  };
  return <>
    <Kanban
      dataSource={boardData(name, board)}
      configMap={{
        card: {
          isDraggable: true,
          render: ({ data }: { data: BoardItem }) => <article className="kanban-card">
            <span className="kanban-card-title">{data.title}</span>
          </article>,
        },
      }}
      virtualization={false}
      allowColumnDrag
      allowColumnAdder
      allowListFooter={() => true}
      rootClassName="kanban-board"
      rootStyle={{ height: '100%', minHeight: 0 }}
      cardsGap={16}
      columnStyle={() => ({ background: 'color-mix(in srgb, var(--dear-text) 4%, var(--dear-background))', border: '1px solid var(--line)' })}
      columnHeaderStyle={() => ({ height: 'auto', minHeight: 28, background: 'transparent' })}
      cardWrapperStyle={() => ({ background: 'var(--dear-background)', border: '1px solid var(--line)', borderRadius: 8 })}
      renderColumnHeader={column => <header className="kanban-lane-name">
        <button type="button" onClick={event => {
          if (dragged.current) { dragged.current = false; return; }
          const rect = event.currentTarget.getBoundingClientRect();
          setEdit({ id: column.id, kind: 'lane', title: column.title, text: '', ...place(rect) });
        }}>{column.title}</button>
      </header>}
      renderListFooter={column => <button type="button" className="kanban-add" aria-label="Add card" onClick={() => commit(addCard(board, column.id))}>+</button>}
      renderColumnAdder={() => <button type="button" className="kanban-lane-add" aria-label="Add lane" onClick={() => commit(addLane(board))}>+</button>}
      onCardMove={move => commit(moveCard(board, move.cardId, move.toColumnId, move.position))}
      onColumnMove={move => commit(moveLane(board, move.columnId, move.toIndex))}
      onCardDndStateChange={info => {
        if ((info.state.type === 'is-dragging' || info.state.type === 'is-dragging-and-left-self' || info.state.type === 'preview') && info.card) arm('card', info.card.id);
      }}
      onColumnDndStateChange={info => {
        if ((info.state.type === 'is-dragging' || info.state.type === 'is-dragging-and-left-self' || info.state.type === 'preview') && info.column) arm('lane', info.column.id);
      }}
      onCardClick={(event, card) => {
        if (dragged.current) { dragged.current = false; return; }
        const rect = event.currentTarget.getBoundingClientRect();
        setEdit({ id: card.id, kind: 'card', title: card.title, text: String(card.content?.text ?? ''), ...place(rect) });
      }}
    />
    {edit && <form className="kanban-pop" style={{ left: edit.x, top: edit.y }} onSubmit={event => { event.preventDefault(); saveEdit(edit); }} onPointerDown={event => event.stopPropagation()}>
      <input aria-label={edit.kind === 'lane' ? 'Lane name' : 'Card name'} value={edit.title} autoFocus onChange={event => setEdit({ ...edit, title: event.target.value })} onKeyDown={event => { if (event.key === 'Escape') setEdit(null); }} />
      {edit.kind === 'card' && <textarea aria-label="Card details" rows={3} value={edit.text} onChange={event => setEdit({ ...edit, text: event.target.value })} />}
      <button type="submit" className="btn-primary-soft">Done</button>
    </form>}
    {edit && <button type="button" className="kanban-pop-scrim" aria-label="Close editor" onClick={() => saveEdit(edit)} />}
  </>;
}
