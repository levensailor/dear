/** Distance past a lane that arms the Dock-style remove gesture. */
export const ARM_PX = 75;
/** Coming back inside this distance puts the card away again. */
export const DISARM_PX = 65;

export type Box = { left: number; top: number; right: number; bottom: number };
export type Point = { x: number; y: number };

/** How far the pointer is from the nearest lane. Zero while it is inside one. */
export function distanceOutside(point: Point, lanes: readonly Box[]): number {
  let best = Number.POSITIVE_INFINITY;
  for (const lane of lanes) {
    const dx = Math.max(lane.left - point.x, 0, point.x - lane.right);
    const dy = Math.max(lane.top - point.y, 0, point.y - lane.bottom);
    best = Math.min(best, Math.hypot(dx, dy));
  }
  return best;
}

/** Arm at 75px and disarm at 65px so the badge does not flicker on the boundary. */
export function nextArmed(armed: boolean, distance: number): boolean {
  if (distance > ARM_PX) return true;
  if (distance < DISARM_PX) return false;
  return armed;
}
