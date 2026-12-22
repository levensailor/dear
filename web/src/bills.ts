import { addInterval, daysBetween, frontField, houseEveryRange, houseLabel, todayISO, validDate, type HouseTone, type HouseUnit } from './house.ts';

// Same rules as Dear/Integrations/BillSchedule.swift, checked by shared/bill-fixtures.json.

/** When a bill was last paid and how often it comes. Saved on the account as `paid`, `every`, and `unit`. */
export type BillSchedule = { paid: string; every: number; unit: HouseUnit };

export const billDefaults = { every: 1, unit: 'month' as HouseUnit };
const units = new Set<HouseUnit>(['day', 'week', 'month', 'year']);
const maxEvery = 120;

/** A schedule needs a real paid date. A missing or broken interval means once a month. */
export function parseBillSchedule(paid: string | undefined, every: string | undefined, unit: string | undefined): BillSchedule | undefined {
  if (!paid || !validDate(paid)) return undefined;
  const count = Number(every);
  return {
    paid,
    every: every && /^\d+$/.test(every) && count >= houseEveryRange.min && count <= maxEvery ? count : billDefaults.every,
    unit: unit && units.has(unit as HouseUnit) ? unit as HouseUnit : billDefaults.unit,
  };
}

export function billSchedule(body: string): BillSchedule | undefined {
  return parseBillSchedule(frontField(body, 'paid'), frontField(body, 'every'), frontField(body, 'unit'));
}

export function billStatus(schedule: BillSchedule, today = todayISO()): { days: number; label: string; tone: HouseTone } {
  const days = daysBetween(today, addInterval(schedule.paid, schedule.every, schedule.unit));
  const tone: HouseTone = days < 0 ? 'overdue' : days === 0 ? 'due' : 'later';
  return { days, label: houseLabel(days, schedule.unit), tone };
}

/** A Gmail statement for a newer month than the last one, and after the paid date, counts as paid. */
export function billResets(schedule: BillSchedule | undefined, before: string, after: string): boolean {
  if (!schedule || !after) return false;
  return after > before && after > schedule.paid.slice(0, 7);
}

function setLine(body: string, key: string, line: string): string {
  const fence = /^---\r?\n[\s\S]*?\r?\n---/.exec(body);
  if (!fence) return `---\n${line}\n---\n\n${body}`;
  const block = fence[0];
  const inner = block.slice(block.indexOf('\n') + 1, block.lastIndexOf('\n'));
  const pattern = new RegExp(`^${key}:[ \\t]*.*$`, 'm');
  const next = pattern.test(inner) ? inner.replace(pattern, line) : `${inner}\n${line}`;
  return `---\n${next}\n---${body.slice(block.length)}`;
}

export function billScheduleLines(schedule: BillSchedule): string[] {
  return [`paid: "${schedule.paid}"`, `every: ${schedule.every}`, `unit: ${schedule.unit}`];
}

/** The account with this schedule. Every other line stays as it was. */
export function withBillSchedule(body: string, schedule: BillSchedule): string {
  const [paid, every, unit] = billScheduleLines(schedule);
  return setLine(setLine(setLine(body, 'paid', paid), 'every', every), 'unit', unit);
}
