import { forwardRef, useEffect, useImperativeHandle, useMemo, useRef, useState, type ClipboardEvent, type DragEvent, type KeyboardEvent, type MouseEvent, type ReactNode } from 'react';
import { applyGrammarFix, checkGrammar, issueAtOffset, type GrammarIssue, type GrammarSuggestion } from './grammar.ts';

type Props = {
  value: string;
  grammarEnabled: boolean;
  /** Skills are plain text. The field stays a source editor, with no Markdown rendering. */
  plain?: boolean;
  onChange: (value: string) => void;
  onKeyDown?: (event: KeyboardEvent<HTMLTextAreaElement>) => void;
  onContextMenu?: (event: MouseEvent<HTMLTextAreaElement>) => void;
  onPaste?: (event: ClipboardEvent<HTMLTextAreaElement>) => void;
  onDrop?: (event: DragEvent<HTMLTextAreaElement>) => void;
};

type ActivePopover = {
  issue: GrammarIssue;
  x: number;
  y: number;
};

export const SourceEditor = forwardRef<HTMLTextAreaElement, Props>(function SourceEditor(
  { value, grammarEnabled, plain, onChange, onKeyDown, onContextMenu, onPaste, onDrop },
  forwardedRef,
) {
  const wrapRef = useRef<HTMLDivElement>(null);
  const textareaRef = useRef<HTMLTextAreaElement>(null);
  const backdropRef = useRef<HTMLDivElement>(null);
  const popoverRef = useRef<HTMLDivElement>(null);
  const [issues, setIssues] = useState<GrammarIssue[]>([]);
  const [ignored, setIgnored] = useState<Set<string>>(() => new Set());
  const [active, setActive] = useState<ActivePopover | null>(null);

  useImperativeHandle(forwardedRef, () => textareaRef.current as HTMLTextAreaElement, []);

  // Debounced background grammar check in the Harper Web Worker.
  useEffect(() => {
    if (!grammarEnabled || !value.trim()) {
      setIssues([]);
      setActive(null);
      return;
    }
    let cancelled = false;
    const timer = window.setTimeout(() => {
      void checkGrammar(value)
        .then(next => {
          if (!cancelled) setIssues(next);
        })
        .catch(() => {
          if (!cancelled) setIssues([]);
        });
    }, 300);
    return () => {
      cancelled = true;
      window.clearTimeout(timer);
    };
  }, [value, grammarEnabled]);

  // Close popover when clicking outside or pressing Escape.
  useEffect(() => {
    if (!active) return;
    const onPointer = (event: PointerEvent) => {
      const target = event.target as Node | null;
      if (popoverRef.current?.contains(target)) return;
      if (textareaRef.current?.contains(target)) return;
      setActive(null);
    };
    const onKey = (event: globalThis.KeyboardEvent) => {
      if (event.key === 'Escape') setActive(null);
    };
    document.addEventListener('pointerdown', onPointer);
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('pointerdown', onPointer);
      document.removeEventListener('keydown', onKey);
    };
  }, [active]);

  const visibleIssues = useMemo(() => {
    if (!grammarEnabled) return [];
    return issues.filter(issue => {
      if (issue.end > value.length) return false;
      const key = `${issue.start}:${issue.end}:${value.slice(issue.start, issue.end)}`;
      return !ignored.has(key);
    });
  }, [issues, ignored, value, grammarEnabled]);

  const backdropNodes = useMemo(() => {
    if (!visibleIssues.length) return value + (value.endsWith('\n') ? ' ' : '');
    const nodes: ReactNode[] = [];
    let cursor = 0;
    for (let i = 0; i < visibleIssues.length; i++) {
      const issue = visibleIssues[i];
      if (issue.start < cursor) continue;
      if (issue.start > cursor) nodes.push(value.slice(cursor, issue.start));
      nodes.push(
        <mark key={`${issue.start}-${issue.end}-${i}`} className="grammar-mark" data-grammar-kind={issue.kind}>
          {value.slice(issue.start, issue.end)}
        </mark>,
      );
      cursor = issue.end;
    }
    if (cursor < value.length) nodes.push(value.slice(cursor));
    if (value.endsWith('\n')) nodes.push(' ');
    return nodes;
  }, [value, visibleIssues]);

  const syncScroll = () => {
    if (!textareaRef.current || !backdropRef.current) return;
    backdropRef.current.scrollTop = textareaRef.current.scrollTop;
    backdropRef.current.scrollLeft = textareaRef.current.scrollLeft;
  };

  const handleClick = (event: MouseEvent<HTMLTextAreaElement>) => {
    if (!grammarEnabled || !visibleIssues.length || !textareaRef.current || !wrapRef.current) {
      setActive(null);
      return;
    }
    const offset = textareaRef.current.selectionStart ?? -1;
    const hit = issueAtOffset(visibleIssues, offset);
    if (!hit) {
      setActive(null);
      return;
    }
    const rect = wrapRef.current.getBoundingClientRect();
    const x = Math.max(8, Math.min(event.clientX - rect.left, Math.max(8, rect.width - 260)));
    const y = Math.max(8, event.clientY - rect.top + 18);
    setActive({ issue: hit, x, y });
  };

  const applySuggestion = (suggestion: GrammarSuggestion) => {
    if (!active) return;
    const next = applyGrammarFix(value, active.issue, suggestion);
    setActive(null);
    onChange(next);
  };

  const ignoreActive = () => {
    if (!active) return;
    const { issue } = active;
    const key = `${issue.start}:${issue.end}:${value.slice(issue.start, issue.end)}`;
    setIgnored(prev => new Set(prev).add(key));
    setActive(null);
  };

  return (
    <div ref={wrapRef} className={plain ? 'source-editor-wrap skill-plain' : 'source-editor-wrap'}>
      {grammarEnabled && (
        <div ref={backdropRef} className="grammar-backdrop" aria-hidden="true">
          {backdropNodes}
        </div>
      )}
      <textarea
        ref={textareaRef}
        aria-label={plain ? 'Skill source' : 'Markdown source'}
        value={value}
        spellCheck={false}
        placeholder="Start writing..."
        onChange={event => {
          setActive(null);
          onChange(event.target.value);
        }}
        onClick={handleClick}
        onScroll={syncScroll}
        onKeyDown={onKeyDown}
        onContextMenu={onContextMenu}
        onPaste={onPaste}
        onDrop={onDrop}
      />
      {active && (
        <div
          ref={popoverRef}
          className="grammar-popover"
          role="dialog"
          aria-label="Grammar suggestions"
          style={{ left: active.x, top: active.y }}
        >
          <p className="grammar-message">{active.issue.message}</p>
          <div className="grammar-actions">
            {active.issue.suggestions.slice(0, 5).map((suggestion, index) => (
              <button
                key={`${suggestion.kind}-${suggestion.text}-${index}`}
                type="button"
                className="grammar-fix-btn"
                onClick={() => applySuggestion(suggestion)}
              >
                {suggestion.label}
              </button>
            ))}
            <button type="button" className="grammar-ignore-btn" onClick={ignoreActive}>
              Ignore
            </button>
          </div>
        </div>
      )}
    </div>
  );
});
