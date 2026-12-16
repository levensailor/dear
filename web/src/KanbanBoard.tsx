import { useState, type DragEvent } from 'react';
import { addCard, addLane, deleteCard, deleteLane, moveCard, parseBoard, renameCard, renameLane, setCardText, boardBody, type KanbanBoard as Board, type KanbanCard, type KanbanLane } from './kanban.ts';
import type { Note } from './library.ts';

export function KanbanBoardView({ note, onChange }: { note: Note; onChange: (body: string) => void }) {
  const parsed = parseBoard(note.body);
  const [open, setOpen] = useState('');
  const [laneEdit, setLaneEdit] = useState('');
  const [dragID, setDragID] = useState('');
  if (!parsed) return null;
  const { name, board } = parsed;
  const commit = (next: Board) => onChange(boardBody(name, next));
  const lanes = [...board.lanes].sort((a, b) => a.order - b.order || a.id.localeCompare(b.id));
  const dropOn = (lane: KanbanLane, index: number) => (event: DragEvent) => {
    const id = event.dataTransfer.getData('text/plain') || dragID;
    if (!id.startsWith('kanban:')) return;
    event.preventDefault();
    event.stopPropagation();
    commit(moveCard(board, id.slice('kanban:'.length), lane.id, index));
    setDragID('');
  };
  return <div className="kanban-board">
    {lanes.map(lane => {
      const cards = [...lane.cards].sort((a, b) => a.order - b.order || a.id.localeCompare(b.id));
      return <section className="kanban-lane" key={lane.id} onDragOver={event => event.preventDefault()} onDrop={dropOn(lane, cards.length)}>
        <header className="kanban-lane-name">
          {laneEdit === lane.id
            ? <input aria-label="Lane name" defaultValue={lane.name} autoFocus onBlur={event => { commit(renameLane(board, lane.id, event.target.value)); setLaneEdit(''); }} onKeyDown={event => { if (event.key === 'Enter') event.currentTarget.blur(); }} />
            : <button type="button" onClick={() => setLaneEdit(lane.id)}>{lane.name}</button>}
          <button type="button" className="kanban-x" aria-label={`Delete ${lane.name}`} onClick={() => commit(deleteLane(board, lane.id))}>×</button>
        </header>
        <div className="kanban-cards">
          {cards.map((card, index) => <Card key={card.id} card={card} open={open === card.id} onOpen={() => setOpen(current => current === card.id ? '' : card.id)} onTitle={title => commit(renameCard(board, card.id, title))} onText={text => commit(setCardText(board, card.id, text))} onDelete={() => commit(deleteCard(board, card.id))} onDrag={() => setDragID(`kanban:${card.id}`)} onDrop={dropOn(lane, index)} />)}
        </div>
        <button type="button" className="kanban-add" aria-label="Add card" onClick={() => commit(addCard(board, lane.id))}>+</button>
      </section>;
    })}
    <button type="button" className="kanban-lane kanban-lane-add" aria-label="Add lane" onClick={() => commit(addLane(board))}>+</button>
  </div>;
}

function Card({ card, open, onOpen, onTitle, onText, onDelete, onDrag, onDrop }: {
  card: KanbanCard;
  open: boolean;
  onOpen: () => void;
  onTitle: (title: string) => void;
  onText: (text: string) => void;
  onDelete: () => void;
  onDrag: () => void;
  onDrop: (event: DragEvent) => void;
}) {
  return <article className="kanban-card" draggable onDragStart={event => { event.dataTransfer.setData('text/plain', `kanban:${card.id}`); event.dataTransfer.effectAllowed = 'move'; onDrag(); }} onDragOver={event => event.preventDefault()} onDrop={onDrop} onClick={onOpen}>
    <input key={`${card.id}:${card.rev}:${card.title}`} aria-label="Card name" defaultValue={card.title} onClick={event => event.stopPropagation()} onBlur={event => onTitle(event.target.value)} onKeyDown={event => { if (event.key === 'Enter') event.currentTarget.blur(); }} />
    <button type="button" className="kanban-x" aria-label={`Delete ${card.title}`} onClick={event => { event.stopPropagation(); onDelete(); }}>×</button>
    {open && <textarea aria-label="Card details" defaultValue={card.text} rows={3} onClick={event => event.stopPropagation()} onBlur={event => onText(event.target.value)} />}
  </article>;
}
