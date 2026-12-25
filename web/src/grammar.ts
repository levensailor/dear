import { splitFrontMatter } from './frontMatter.ts';

export type GrammarSuggestion = {
  kind: 'replace' | 'remove' | 'insert_after';
  text: string;
  label: string;
};

export type GrammarIssue = {
  start: number;
  end: number;
  message: string;
  kind: string;
  suggestions: GrammarSuggestion[];
};

type Jar = Pick<Storage, 'getItem' | 'setItem'> | undefined;

const grammarKey = 'dear.grammarCheck';

/** Grammar checking is on by default because Harper runs lazily off the main thread. */
export function readGrammarEnabled(jar: Jar): boolean {
  try { return jar?.getItem(grammarKey) !== 'false'; } catch { return true; }
}

export function saveGrammarEnabled(jar: Jar, enabled: boolean) {
  try { jar?.setItem(grammarKey, enabled ? 'true' : 'false'); } catch { /* private mode keeps it for this tab */ }
}

function blankPreservingNewlines(text: string): string {
  return text.replace(/[^\r\n]/g, ' ');
}

/**
 * Replaces front matter, fenced code blocks, and inline code spans with spaces of identical length
 * so Harper skips them while keeping every character offset aligned with the original source text.
 */
export function maskForGrammar(text: string): string {
  if (!text) return text;
  const { head, rest } = splitFrontMatter(text);
  const maskedHead = head ? blankPreservingNewlines(head) : '';

  // Mask fenced code blocks (``` or ~~~) line by line so offsets stay exact.
  const lines = rest.match(/[^\r\n]*(?:\r?\n|$)/g) ?? [];
  let inFence: { char: string; len: number } | null = null;
  const maskedLines: string[] = [];

  for (const line of lines) {
    if (!line) continue;
    const trimmed = line.replace(/^[ \t]{0,3}/, '');
    if (!inFence) {
      const open = /^(`{3,}|~{3,})/.exec(trimmed);
      if (open) {
        inFence = { char: open[1][0], len: open[1].length };
        maskedLines.push(blankPreservingNewlines(line));
        continue;
      }
      // Mask inline code spans (`...`) on non-fenced lines.
      const maskedInline = line.replace(/(`+)([^`\r\n]*?)\1/g, match => blankPreservingNewlines(match));
      maskedLines.push(maskedInline);
    } else {
      maskedLines.push(blankPreservingNewlines(line));
      const close = new RegExp(`^${inFence.char}{${inFence.len},}[ \\t]*(?:\\r?\\n|$)`);
      if (close.test(trimmed)) inFence = null;
    }
  }

  return maskedHead + maskedLines.join('');
}

/** Applies a grammar suggestion to the source text. */
export function applyGrammarFix(text: string, issue: Pick<GrammarIssue, 'start' | 'end'>, suggestion: GrammarSuggestion): string {
  if (issue.start < 0 || issue.end < issue.start || issue.end > text.length) return text;
  if (suggestion.kind === 'remove') return text.slice(0, issue.start) + text.slice(issue.end);
  if (suggestion.kind === 'insert_after') return text.slice(0, issue.end) + suggestion.text + text.slice(issue.end);
  return text.slice(0, issue.start) + suggestion.text + text.slice(issue.end);
}

/** Finds the first grammar issue covering a caret offset. */
export function issueAtOffset(issues: readonly GrammarIssue[], offset: number): GrammarIssue | undefined {
  return issues.find(issue => offset >= issue.start && offset <= issue.end);
}

type WorkerResponse = { id: number; issues: GrammarIssue[] } | { id: number; error: string };

let worker: Worker | null = null;
let requestID = 0;
const pending = new Map<number, { resolve: (issues: GrammarIssue[]) => void; reject: (err: unknown) => void }>();

function ensureWorker(): Worker {
  if (worker) return worker;
  worker = new Worker(new URL('./grammarWorker.ts', import.meta.url), { type: 'module' });
  worker.addEventListener('message', (event: MessageEvent<WorkerResponse>) => {
    const entry = pending.get(event.data.id);
    if (!entry) return;
    pending.delete(event.data.id);
    if ('error' in event.data) entry.reject(new Error(event.data.error));
    else entry.resolve(event.data.issues);
  });
  worker.addEventListener('error', event => {
    for (const entry of pending.values()) entry.reject(event.error ?? new Error(event.message));
    pending.clear();
    worker?.terminate();
    worker = null;
  });
  return worker;
}

/** Lazily loads Harper in a Web Worker and lints the masked Markdown source. */
export function checkGrammar(text: string): Promise<GrammarIssue[]> {
  const masked = maskForGrammar(text);
  if (!masked.trim()) return Promise.resolve([]);
  const id = ++requestID;
  const active = ensureWorker();
  return new Promise<GrammarIssue[]>((resolve, reject) => {
    pending.set(id, { resolve, reject });
    active.postMessage({ id, text: masked });
  });
}
