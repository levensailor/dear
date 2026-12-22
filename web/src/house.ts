import rawChores from '../../shared/house-chores.json' with { type: 'json' };

/**
 * Starter chores. Cleaning and yard cadences follow ordinary upkeep.
 * The timed checks follow published guidance:
 * air filter at least every 3 months (ENERGY STAR),
 * refrigerator water filter every 6 months (Whirlpool and GE),
 * smoke alarm test monthly (NFPA),
 * tire pressure check monthly (NHTSA).
 */
export type HouseUnit = 'day' | 'week' | 'month' | 'year';

/** The tile's two wheels: how many, and of what. */
export const houseEveryRange = { min: 1, max: 10 };
export const houseUnits: { unit: HouseUnit; label: string }[] = [
  { unit: 'day', label: 'Days' },
  { unit: 'week', label: 'Weeks' },
  { unit: 'month', label: 'Months' },
  { unit: 'year', label: 'Years' },
];

/** 1 to 10, plus an older chore's larger interval so the wheel can still show it. */
export function houseEveryChoices(current: number): number[] {
  const values = Array.from({ length: houseEveryRange.max - houseEveryRange.min + 1 }, (_, index) => houseEveryRange.min + index);
  return values.includes(current) ? values : [...values, current].sort((a, b) => a - b);
}

/** The tile's corner countdown: days, then weeks, months, and years as the gap grows. */
export function houseBadge(days: number): string {
  if (days === 0) return 'Today';
  const span = Math.abs(days);
  const amount = span < 14 ? `${span}d` : span < 60 ? `${Math.round(span / 7)}w` : span < 730 ? `${Math.round(span / 30.437)}mo` : `${Math.round(span / 365.25)}y`;
  return days < 0 ? `${amount} late` : amount;
}

export type HouseSeed = { room: string; name: string; every: number; unit: HouseUnit };

export type HouseFields = { name: string; room: string; every: number; unit: HouseUnit; done: string };

export type HouseTone = 'overdue' | 'due' | 'later';

const units = new Set<HouseUnit>(['day', 'week', 'month', 'year']);

function loadChores(rows: unknown): HouseSeed[] {
  if (!Array.isArray(rows) || rows.length === 0) throw new Error('House chores are missing');
  return rows.map(row => {
    if (!row || typeof row !== 'object') throw new Error('Invalid house chore');
    const chore = row as Partial<HouseSeed>;
    if (typeof chore.room !== 'string' || !chore.room.trim()) throw new Error('Invalid house room');
    if (typeof chore.name !== 'string' || !chore.name.trim()) throw new Error('Invalid house chore');
    if (typeof chore.every !== 'number' || !Number.isInteger(chore.every) || chore.every < 1 || chore.every > 120) throw new Error('Invalid house interval');
    if (typeof chore.unit !== 'string' || !units.has(chore.unit as HouseUnit)) throw new Error('Invalid house unit');
    return { room: chore.room.trim(), name: chore.name.trim(), every: chore.every, unit: chore.unit as HouseUnit };
  });
}

export const houseChores = loadChores(rawChores);

const houseRoot = /^House(?: \d+)?$/;

export function houseRoots(folders: readonly string[]): string[] {
  return [...new Set(folders.map(folder => folder.split('/')[0]).filter(folder => houseRoot.test(folder)))].sort();
}

export function isHouseFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return integrationFolders.includes(top) && houseRoot.test(top);
}

export function todayISO(now = new Date()): string {
  const month = String(now.getMonth() + 1).padStart(2, '0');
  const day = String(now.getDate()).padStart(2, '0');
  return `${now.getFullYear()}-${month}-${day}`;
}

function iso(date: Date): string {
  const month = String(date.getUTCMonth() + 1).padStart(2, '0');
  const day = String(date.getUTCDate()).padStart(2, '0');
  return `${date.getUTCFullYear()}-${month}-${day}`;
}

function clampDay(year: number, monthIndex: number, day: number): Date {
  const last = new Date(Date.UTC(year, monthIndex + 1, 0)).getUTCDate();
  return new Date(Date.UTC(year, monthIndex, Math.min(day, last)));
}

export function addInterval(done: string, every: number, unit: HouseUnit): string {
  const [year, month, day] = done.split('-').map(Number);
  if (unit === 'month') {
    const total = month - 1 + every;
    const nextYear = year + Math.floor(total / 12);
    const nextMonth = ((total % 12) + 12) % 12;
    return iso(clampDay(nextYear, nextMonth, day));
  }
  if (unit === 'year') return iso(clampDay(year + every, month - 1, day));
  const date = new Date(Date.UTC(year, month - 1, day));
  date.setUTCDate(date.getUTCDate() + (unit === 'week' ? every * 7 : every));
  return iso(date);
}

function utcDay(value: string): number {
  const [year, month, day] = value.split('-').map(Number);
  return Math.floor(Date.UTC(year, month - 1, day) / 86_400_000);
}

export function daysBetween(from: string, to: string): number {
  return utcDay(to) - utcDay(from);
}

export function houseLabel(days: number, unit: HouseUnit): string {
  if (days === 0) return 'Due today';
  const overdue = days < 0;
  const span = Math.abs(days);
  const tail = overdue ? 'overdue' : 'left';
  const monthScale = unit === 'month' || unit === 'year';
  if (span >= (monthScale ? 28 : 60)) {
    const months = Math.max(1, Math.round(span / 30.437));
    return `${months} ${months === 1 ? 'month' : 'months'} ${tail}`;
  }
  if (span >= 14) {
    const weeks = Math.max(1, Math.round(span / 7));
    return `${weeks} ${weeks === 1 ? 'week' : 'weeks'} ${tail}`;
  }
  return `${span} ${span === 1 ? 'day' : 'days'} ${tail}`;
}

export function houseEvery(every: number, unit: HouseUnit): string {
  if (every === 1) return `Every ${unit}`;
  return `Every ${every} ${unit}s`;
}

export function frontField(body: string, key: string): string | undefined {
  const block = body.match(/^---\r?\n([\s\S]*?)\r?\n---/);
  const line = block?.[1].match(new RegExp(`^${key}:[ \\t]*(.*)$`, 'm'));
  const value = line?.[1].trim().replace(/^['"]|['"]$/g, '');
  if (!value || value === '>' || value === '|') return undefined;
  return value;
}

export function validDate(value: string): boolean {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(value)) return false;
  const [year, month, day] = value.split('-').map(Number);
  if (month < 1 || month > 12 || day < 1) return false;
  return iso(new Date(Date.UTC(year, month - 1, day))) === value;
}

export function houseFields(title: string, body: string): HouseFields | undefined {
  const every = Number(frontField(body, 'every'));
  const unit = frontField(body, 'unit');
  const done = frontField(body, 'done');
  const room = frontField(body, 'room')?.trim() || 'House';
  if (!Number.isInteger(every) || every < 1 || every > 120) return undefined;
  if (!unit || !units.has(unit as HouseUnit)) return undefined;
  if (!done || !validDate(done)) return undefined;
  return { name: title === 'Untitled' ? '' : title, room, every, unit: unit as HouseUnit, done };
}

function quote(value: string): string {
  const clean = value.replace(/[\r\n]/g, ' ').replace(/["\\]/g, '').trim();
  return `"${clean}"`;
}

export function houseBody(fields: HouseFields): string {
  const room = fields.room.trim() || 'House';
  const name = fields.name.trim();
  return `---\nroom: ${quote(room)}\nevery: ${fields.every}\nunit: ${fields.unit}\ndone: ${quote(fields.done)}\n---\n\n# ${name}\n`;
}

export function houseFileBase(title: string): string {
  const cleaned = title.replace(/[/\\:*?"<>|]/g, '-').replace(/^[. ]+|[. ]+$/g, '').slice(0, 60).trim();
  return cleaned || 'Untitled';
}

export function houseStatus(fields: HouseFields, now = todayISO()): { days: number; label: string; tone: HouseTone } {
  const due = addInterval(fields.done, fields.every, fields.unit);
  const days = daysBetween(now, due);
  const tone: HouseTone = days < 0 ? 'overdue' : days === 0 ? 'due' : 'later';
  return { days, label: houseLabel(days, fields.unit), tone };
}
