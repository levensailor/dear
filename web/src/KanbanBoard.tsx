import { useMemo, useState } from 'react';
import { Kanban, type BoardData, type BoardItem } from 'react-kanban-kit';
import { addCard, addLane, boardBody, deleteCard, deleteLane, moveCard, moveLane, parseBoard, renameCard, renameLane, setCardText, type KanbanBoard as Board } from './kanban.ts';
import type { Note } from './library.ts';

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

export function KanbanBoardView({ note, onChange }: { note: Note; onChange: (body: string) => void }) {
  const parsed = parseBoard(note.body);
  const [open, setOpen] = useState('');
  const [laneEdit, setLaneEdit] = useState('');
  const dataSource = useMemo(() => parsed ? boardData(parsed.name, parsed.board) : undefined, [parsed]);
  const configMap = useMemo(() => {
    if (!parsed) return;
    const { name, board } = parsed;
    const commit = (next: Board) => onChange(boardBody(name, next));
    return {
      card: {
        isDraggable: true,
        render: ({ data }: { data: BoardItem }) => <article className="kanban-card">
          <input key={`${data.id}:${data.title}`} aria-label="Card name" defaultValue={data.title} onClick={event => event.stopPropagation()} onBlur={event => commit(renameCard(board, data.id, event.target.value))} onKeyDown={event => { if (event.key === 'Enter') event.currentTarget.blur(); }} />
          <button type="button" className="kanban-x" aria-label={`Delete ${data.title}`} onClick={event => { event.stopPropagation(); commit(deleteCard(board, data.id)); }}>×</button>
          {open === data.id && <textarea aria-label="Card details" defaultValue={String(data.content?.text ?? '')} rows={3} onClick={event => event.stopPropagation()} onBlur={event => commit(setCardText(board, data.id, event.target.value))} />}
        </article>,
      },
    };
  }, [onChange, open, parsed]);
  if (!parsed || !dataSource || !configMap) return null;
  const { name, board } = parsed;
  const commit = (next: Board) => onChange(boardBody(name, next));
  return <Kanban
    dataSource={dataSource}
    configMap={configMap}
    virtualization={false}
    allowColumnDrag
    allowColumnAdder
    allowListFooter={() => true}
    rootClassName="kanban-board"
    rootStyle={{ height: '100%', minHeight: 0 }}
    cardsGap={8}
    columnStyle={() => ({ background: 'color-mix(in srgb, var(--dear-text) 4%, var(--dear-background))', border: '1px solid var(--line)' })}
    columnHeaderStyle={() => ({ height: 'auto', minHeight: 28, background: 'transparent' })}
    cardWrapperStyle={() => ({ background: 'var(--dear-background)', border: '1px solid var(--line)', borderRadius: 8 })}
    renderColumnHeader={column => <header className="kanban-lane-name">
      {laneEdit === column.id
        ? <input aria-label="Lane name" defaultValue={column.title} autoFocus onBlur={event => { commit(renameLane(board, column.id, event.target.value)); setLaneEdit(''); }} onKeyDown={event => { if (event.key === 'Enter') event.currentTarget.blur(); }} />
        : <button type="button" onClick={() => setLaneEdit(column.id)}>{column.title}</button>}
      <button type="button" className="kanban-x" aria-label={`Delete ${column.title}`} onClick={() => commit(deleteLane(board, column.id))}>×</button>
    </header>}
    renderListFooter={column => <button type="button" className="kanban-add" aria-label="Add card" onClick={() => commit(addCard(board, column.id))}>+</button>}
    renderColumnAdder={() => <button type="button" className="kanban-lane-add" aria-label="Add lane" onClick={() => commit(addLane(board))}>+</button>}
    onCardMove={move => commit(moveCard(board, move.cardId, move.toColumnId, move.position))}
    onColumnMove={move => commit(moveLane(board, move.columnId, move.toIndex))}
    onCardClick={(event, card) => {
      const target = event.target;
      if (target instanceof Element && target.closest('input, textarea, button')) return;
      setOpen(current => current === card.id ? '' : card.id);
    }}
  />;
}
