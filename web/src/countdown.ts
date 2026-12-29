import { frontField } from './frontMatter.ts';
import { folderIconCatalog, fallbackFolderIconID } from './folderIcons.ts';

/** Each countdown is a note in a Countdown folder. Same rules as Dear/Integrations/Countdown.swift. */
export const countdownFolderName = 'Countdown';
export const countdownIcon = 'calendar';
export const countdownHidePastKey = 'dear.countdown.hidePast';

const countdownRoot = /^Countdown(?: \d+)?$/;
const isoDate = /^\d{4}-\d{2}-\d{2}$/;

export type CountdownFields = { name: string; date: string; icon: string };

export function isCountdownRoot(folder: string): boolean {
  return countdownRoot.test(folder);
}

export function countdownRoots(folders: readonly string[]): string[] {
  return [...new Set(folders.map(folder => folder.split('/')[0]).filter(folder => countdownRoot.test(folder)))].sort();
}

export function isCountdownFolder(folder: string | undefined, integrationFolders: readonly string[]): boolean {
  if (!folder) return false;
  const top = folder.split('/')[0];
  return integrationFolders.includes(top) && countdownRoot.test(top);
}

export function countdownFileBase(name: string): string {
  return name.replace(/[/:\\?*"<>|]/g, '-').replace(/^[.\s]+|[.\s]+$/g, '').slice(0, 60) || 'Untitled';
}

function quote(value: string): string {
  return `"${value.replace(/[\r\n"\\]/g, ' ').trim()}"`;
}

export function countdownBody(fields: CountdownFields): string {
  const name = fields.name.trim() || 'Untitled';
  const icon = knownIcon(fields.icon);
  return `---\ndate: ${quote(fields.date)}\nicon: ${icon}\n---\n\n# ${name}\n`;
}

export function countdownFields(title: string, body: string): CountdownFields | undefined {
  const date = frontField(body, 'date');
  if (!date || !isoDate.test(date)) return undefined;
  const icon = knownIcon(frontField(body, 'icon') ?? countdownIcon);
  const name = title === 'Untitled' ? '' : title;
  return { name, date, icon };
}

export function knownIcon(icon: string): string {
  return folderIconCatalog.some(item => item.id === icon) ? icon : countdownIcon || fallbackFolderIconID;
}

function utcDay(iso: string): number {
  const [year, month, day] = iso.split('-').map(Number);
  return Date.UTC(year, month - 1, day) / 86_400_000;
}

export function countdownDays(date: string, today: string): number {
  return utcDay(date) - utcDay(today);
}

/** Days, then weeks, then months. Matches `Countdown.label` on the Mac and iPhone. */
export function countdownLabel(days: number): string {
  if (days === 0) return 'Today';
  const span = Math.abs(days);
  let amount: number;
  let unit: string;
  if (span < 14) {
    amount = span;
    unit = span === 1 ? 'day' : 'days';
  } else if (span < 60) {
    amount = Math.max(2, Math.round(span / 7));
    unit = amount === 1 ? 'week' : 'weeks';
  } else {
    amount = Math.max(2, Math.round(span / 30.437));
    unit = amount === 1 ? 'month' : 'months';
  }
  return days < 0 ? `${amount} ${unit} ago` : `${amount} ${unit} until`;
}

export function countdownPast(days: number): boolean {
  return days < 0;
}

/** Upcoming soonest first, then past events most recent first. */
export function sortCountdowns<T extends { name: string; date: string }>(items: readonly T[], today: string): T[] {
  return [...items].sort((left, right) => {
    const leftDays = countdownDays(left.date, today);
    const rightDays = countdownDays(right.date, today);
    const leftPast = leftDays < 0;
    const rightPast = rightDays < 0;
    if (leftPast !== rightPast) return leftPast ? 1 : -1;
    if (leftDays !== rightDays) return leftPast ? rightDays - leftDays : leftDays - rightDays;
    return left.name.localeCompare(right.name);
  });
}

export function readHidePast(storage: Pick<Storage, 'getItem'> = localStorage): boolean {
  return storage.getItem(countdownHidePastKey) === '1';
}

export function writeHidePast(hide: boolean, storage: Pick<Storage, 'setItem'> = localStorage): void {
  storage.setItem(countdownHidePastKey, hide ? '1' : '0');
}
