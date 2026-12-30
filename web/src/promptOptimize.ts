// Optimize on the web: the signed-in browser proves itself with a short-lived ticket, then the
// server calls the chosen provider with the person's key and keeps neither the key nor the prompt.

import { ticketRecord, type TicketDB } from './describe.ts';
import { savedAIKey, type AIProvider } from './aiCredentials.ts';
import { splitModelID } from './promptAI.ts';

export const optimizePath = '/api/prompts/optimize';
export const modelsPath = '/api/prompts/models';
export const optimizeTicket = 'prompt-optimize';
export const modelsTicket = 'prompt-models';

export const optimizeInstructions = `You rewrite prompts for autonomous coding agents.

Below is a prompt with sections Project configuration, UI design, Instructions, and Context, followed by REFERENCE CONTEXT
(API documentation and example code chosen for this project's build, data, runtime, access, and quality gates).

Rewrite only the Instructions so an agent can execute them top to bottom:
- Keep every requirement and opinion the author stated. Do not invent features.
- Ground each step in the reference context: name the concrete libraries, endpoints, files, and commands it shows.
- Make deliverables and acceptance checks specific and testable.
- Remove filler and repetition. Use short markdown headings and bullet lists.
- Leave out Project configuration, UI design, and Context; the app appends them again.
- Reply with the rewritten Instructions markdown only. No preamble and no closing remarks.

--- PROMPT ---

`;

async function spendTicket(database: TicketDB, note: string): Promise<string> {
  const ticket = crypto.randomUUID();
  const saved = await database.saveRecords(ticketRecord(ticket, Date.now(), note));
  if (saved.hasErrors || saved.records?.[0]?.recordName !== ticket) throw new Error('Sign in to Optimize this prompt.');
  return ticket;
}

export async function listProviderModels(database: TicketDB, provider: AIProvider, fetcher: typeof fetch = fetch): Promise<string[]> {
  const key = savedAIKey(provider);
  if (!key) return [];
  const ticket = await spendTicket(database, modelsTicket);
  const response = await fetcher(modelsPath, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ ticket, provider, key }),
  });
  const body = await response.json() as { models?: unknown };
  return Array.isArray(body.models) ? body.models.filter((id): id is string => typeof id === 'string') : [];
}

export async function optimizePrompt(database: TicketDB, modelID: string, compiled: string, fetcher: typeof fetch = fetch): Promise<string> {
  const { route, model } = splitModelID(modelID);
  if (!savedAIKey(route as AIProvider)) throw new Error('Save a provider key in Settings to Optimize this prompt.');
  const ticket = await spendTicket(database, optimizeTicket);
  const message = `${optimizeInstructions}${compiled}\n\n--- REFERENCE CONTEXT ---\n\nUse the project's chosen stack and quality gates.\n`;
  const response = await fetcher(optimizePath, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify({ ticket, provider: route, model, key: savedAIKey(route as AIProvider), message }),
  });
  const body = await response.json() as { text?: unknown; error?: unknown };
  if (!response.ok || typeof body.text !== 'string' || !body.text.trim()) {
    throw new Error(typeof body.error === 'string' ? body.error : 'The model request failed.');
  }
  return body.text.trim();
}
