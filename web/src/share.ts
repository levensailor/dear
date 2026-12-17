export const shareLifetime = 7 * 24 * 60 * 60 * 1000;
export const shareType = 'DearShare';

export function shareToken(): string {
  return crypto.randomUUID();
}

export function shareURL(token: string, origin = 'https://dearnotes.app'): string {
  return `${origin.replace(/\/$/, '')}/?share=${encodeURIComponent(token)}`;
}

export function shareState(expires: number, used: boolean, now = Date.now()): 'ok' | 'used' | 'expired' {
  if (used) return 'used';
  if (!Number.isFinite(expires) || expires <= now) return 'expired';
  return 'ok';
}

type ShareField = { value: string | number; type?: 'TIMESTAMP' | 'INT64' | 'STRING' };
type ShareDB = {
  fetchRecords(id: string): Promise<{ records?: { recordName: string; fields?: Record<string, { value?: unknown; type?: string }>; recordChangeTag?: string }[] }>;
  saveRecords(record: { recordType: string; recordName: string; recordChangeTag?: string; fields: Record<string, ShareField> }): Promise<unknown>;
};

export function shareExpiresField(now = Date.now()): { value: number; type: 'TIMESTAMP' } {
  return { value: now + shareLifetime, type: 'TIMESTAMP' };
}

export function readShareExpires(value: unknown): number {
  if (value instanceof Date) return value.getTime();
  if (typeof value === 'number' && Number.isFinite(value)) return value;
  if (typeof value === 'string') {
    const parsed = Date.parse(value);
    if (Number.isFinite(parsed)) return parsed;
  }
  return Number.NaN;
}

export async function publishShare(database: Pick<ShareDB, 'saveRecords'>, note: { title: string; body: string; note?: string }, origin?: string): Promise<string> {
  const token = shareToken();
  await database.saveRecords({
    recordType: shareType,
    recordName: token,
    fields: {
      title: { value: note.title, type: 'STRING' },
      body: { value: note.body, type: 'STRING' },
      expires: shareExpiresField(),
      used: { value: 0, type: 'INT64' },
      ...(note.note ? { note: { value: note.note, type: 'STRING' } } : {}),
    },
  });
  return shareURL(token, origin);
}

export async function openShare(database: ShareDB, token: string): Promise<{ title: string; body: string } | 'used' | 'expired' | 'missing'> {
  const result = await database.fetchRecords(token);
  const record = result.records?.[0];
  if (!record?.fields) return 'missing';
  const title = String(record.fields.title?.value ?? 'Shared note');
  const body = String(record.fields.body?.value ?? '');
  const expires = readShareExpires(record.fields.expires?.value);
  const used = record.fields.used?.value === 1 || record.fields.used?.value === '1';
  const state = shareState(expires, used);
  if (state !== 'ok') return state;
  await database.saveRecords({
    recordType: shareType,
    recordName: token,
    ...(record.recordChangeTag ? { recordChangeTag: record.recordChangeTag } : {}),
    fields: { title: { value: title }, body: { value: body }, expires: { value: expires, type: 'TIMESTAMP' }, used: { value: 1, type: 'INT64' } },
  });
  return { title, body };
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
