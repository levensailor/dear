import { shareBody } from './frontMatter.ts';
import { appOrigin } from './origins.ts';

export const shareLifetime = 7 * 24 * 60 * 60 * 1000;
export const shareType = 'DearShare';
export const shareOpenPath = '/api/share/open';

export function shareToken(): string {
  return crypto.randomUUID();
}

export function shareURL(token: string, origin = appOrigin): string {
  return `${origin.replace(/\/$/, '')}/?share=${encodeURIComponent(token)}`;
}

type ShareField = { value: string | number; type?: 'TIMESTAMP' | 'INT64' | 'STRING' };
type ShareDB = {
  saveRecords(record: { recordType: string; recordName: string; fields: Record<string, ShareField> }): Promise<unknown>;
};

export function shareExpiresField(now = Date.now()): { value: number; type: 'TIMESTAMP' } {
  return { value: now + shareLifetime, type: 'TIMESTAMP' };
}

export async function publishShare(database: ShareDB, note: { title: string; body: string; note?: string }, origin?: string): Promise<string> {
  const token = shareToken();
  await database.saveRecords({
    recordType: shareType,
    recordName: token,
    fields: {
      title: { value: note.title, type: 'STRING' },
      body: { value: shareBody(note.body), type: 'STRING' },
      expires: shareExpiresField(),
      used: { value: 0, type: 'INT64' },
      ...(note.note ? { note: { value: note.note, type: 'STRING' } } : {}),
    },
  });
  return shareURL(token, origin);
}

export type ShareResult = { title: string; body: string } | 'used' | 'expired' | 'missing' | 'unavailable';

/** The server deletes the shared copy before it answers, so a link opens once. */
export async function openShare(token: string, fetcher: typeof fetch = fetch): Promise<ShareResult> {
  let response: Response;
  try {
    response = await fetcher(shareOpenPath, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ token }),
      cache: 'no-store',
    });
  } catch {
    return 'unavailable';
  }
  const data = await response.json().catch(() => ({})) as { state?: unknown; title?: unknown; body?: unknown };
  if (response.ok && data.state === 'ready') return { title: String(data.title ?? 'Shared note'), body: String(data.body ?? '') };
  if (data.state === 'used' || data.state === 'expired' || data.state === 'missing') return data.state;
  return 'unavailable';
}

export function skillSlug(name: string): string {
  return name.toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_+|_+$/g, '').slice(0, 80);
}

export function skillHeading(name: string): string {
  const words = name.split(/[_-]+/).filter(Boolean).map(word => word.slice(0, 1).toUpperCase() + word.slice(1));
  return words.join(' ') || 'New Skill';
}

export const skillScaffold = (name: string, title = skillHeading(name), icon?: string) => `---
name: ${name}
${icon ? `icon: ${icon}\n` : ''}description: >
  Describe what this skill accomplishes, when an agent
  should use it, and which tasks should trigger it.
metadata:
  author: ""
  version: "1.0.0"
---

# ${title}

## Objective

Describe the purpose and desired outcome of this skill.

## When to Use

- Describe a relevant use case.
- Describe another triggering scenario.

## When Not to Use

- Describe scenarios outside the scope of this skill.

## Inputs

- Required input.
- Optional input.
- Environmental prerequisites.

## Instructions

1. Inspect the available context.
2. Validate required inputs.
3. Perform the primary workflow.
4. Verify the results.
5. Generate the expected output.

## Constraints

- Follow existing project conventions.
- Do not make assumptions about missing information.
- Obtain approval before destructive operations.
- Do not expose credentials or sensitive information.

## Output Format

Describe the expected deliverable, structure,
format and level of detail.

## Supporting Resources

Load these resources only when necessary:

- \`references/guidelines.md\`
- \`assets/template.md\`
- \`scripts/validate.py\`

## Completion Criteria

- All required inputs have been processed.
- The output conforms to the expected format.
- Results have been validated.
- Limitations and errors have been reported.
`;
