const cardDrag = Symbol('kanban-card-drag');
const laneDrag = Symbol('kanban-lane-drag');
const cardTarget = Symbol('kanban-card-target');
const laneTarget = Symbol('kanban-lane-target');
const boardTarget = Symbol('kanban-board-target');

type Data = Record<string | symbol, unknown>;

export type CardDrag = { [cardDrag]: true; id: string; title: string };
export type LaneDrag = { [laneDrag]: true; id: string; name: string };
export type CardTarget = { [cardTarget]: true; id: string; lane: string };
export type LaneTarget = { [laneTarget]: true; lane: string };
export type BoardTarget = { [boardTarget]: true };

export const cardDragData = (id: string, title: string): CardDrag => ({ [cardDrag]: true, id, title });
export const laneDragData = (id: string, name: string): LaneDrag => ({ [laneDrag]: true, id, name });
export const cardTargetData = (id: string, lane: string): CardTarget => ({ [cardTarget]: true, id, lane });
export const laneTargetData = (lane: string): LaneTarget => ({ [laneTarget]: true, lane });
export const boardTargetData = (): BoardTarget => ({ [boardTarget]: true });

export const isCardDrag = (data: Data): data is CardDrag => data[cardDrag] === true;
export const isLaneDrag = (data: Data): data is LaneDrag => data[laneDrag] === true;
export const isCardTarget = (data: Data): data is CardTarget => data[cardTarget] === true;
export const isLaneTarget = (data: Data): data is LaneTarget => data[laneTarget] === true;
export const isBoardTarget = (data: Data): data is BoardTarget => data[boardTarget] === true;
export const isKanbanDrag = (data: Data) => isCardDrag(data) || isLaneDrag(data);
