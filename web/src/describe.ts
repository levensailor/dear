import { shareType } from './share.ts';

export const describePath = '/api/inspiration/describe';
export const ticketNote = 'inspiration-describe';
export const ticketLifetime = 2 * 60 * 1000;

const hintKeys = ['name', 'alt', 'title', 'url', 'text'] as const;
export type ImageHints = Partial<Record<(typeof hintKeys)[number] | 'guess', string>>;

type TicketField = { value: string | number; type: 'TIMESTAMP' | 'STRING' };
export type TicketDB = {
  saveRecords(record: { recordType: string; recordName: string; fields: Record<string, TicketField> }): Promise<{ hasErrors?: boolean; records?: { recordName?: string }[] }>;
};

/** `note` names what the ticket is for; each endpoint accepts only its own kind. */
export function ticketRecord(name: string, now = Date.now(), note = ticketNote) {
  return {
    recordType: shareType,
    recordName: name,
    fields: {
      expires: { value: now + ticketLifetime, type: 'TIMESTAMP' as const },
      note: { value: note, type: 'STRING' as const },
    },
  };
}

/**
 * Names a pasted image with the vision model behind the web app's server.
 * CloudKit web tokens last one request, so the signed-in browser proves itself with a
 * short-lived public record that only an iCloud user can create; the server spends it.
 */
export async function describeImage(database: TicketDB, image: string, hints: ImageHints, fetcher: typeof fetch = fetch): Promise<string> {
  const ticket = crypto.randomUUID();
  const saved = await database.saveRecords(ticketRecord(ticket));
  if (saved.hasErrors || saved.records?.[0]?.recordName !== ticket) return '';
  const sent = Object.fromEntries(hintKeys.filter(key => hints[key]).map(key => [key, hints[key]]));
  const response = await fetcher(describePath, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ ticket, image, hints: sent }),
    cache: 'no-store',
  });
  if (!response.ok) return '';
  const data = await response.json().catch(() => ({})) as { title?: unknown };
  return typeof data.title === 'string' ? data.title : '';
}
