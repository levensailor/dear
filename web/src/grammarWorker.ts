import type { GrammarIssue, GrammarSuggestion } from './grammar.ts';

type LinterLike = {
  lint(text: string, options?: { language?: 'markdown' }): Promise<Array<{
    span(): { start: number; end: number };
    message(): string;
    lint_kind(): string;
    suggestions(): Array<{ kind(): number; get_replacement_text(): string }>;
  }>>;
};

let linterPromise: Promise<LinterLike> | null = null;

function loadLinter(): Promise<LinterLike> {
  if (!linterPromise) {
    linterPromise = (async () => {
      const [{ LocalLinter }, { slimBinary }] = await Promise.all([
        import('harper.js'),
        import('harper.js/slimBinary'),
      ]);
      const linter = new LocalLinter({ binary: slimBinary });
      return linter as unknown as LinterLike;
    })();
  }
  return linterPromise;
}

function mapSuggestion(kind: number, text: string): GrammarSuggestion {
  if (kind === 1) return { kind: 'remove', text: '', label: 'Remove' };
  if (kind === 2) return { kind: 'insert_after', text, label: `Insert "${text}"` };
  return { kind: 'replace', text, label: text };
}

self.addEventListener('message', async (event: MessageEvent<{ id: number; text: string }>) => {
  const { id, text } = event.data;
  try {
    const linter = await loadLinter();
    const lints = await linter.lint(text, { language: 'markdown' });
    const issues: GrammarIssue[] = lints
      .map(lint => {
        const span = lint.span();
        const suggestions = lint.suggestions().map(s => mapSuggestion(s.kind(), s.get_replacement_text()));
        return {
          start: span.start,
          end: span.end,
          message: lint.message(),
          kind: lint.lint_kind(),
          suggestions,
        };
      })
      .filter(issue => issue.end > issue.start)
      .sort((a, b) => a.start - b.start || a.end - b.end);
    self.postMessage({ id, issues });
  } catch (error) {
    self.postMessage({ id, error: error instanceof Error ? error.message : String(error) });
  }
});
