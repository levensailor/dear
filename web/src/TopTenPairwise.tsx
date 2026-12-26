import { useEffect, useMemo, useRef, useState, type KeyboardEvent } from 'react';
import { topTenHeading, topTenSlots } from './topten.ts';
import { PairwiseSession, padTopTen, sameTopTenItem, type PairSide } from './toptenPairwise.ts';

type Phase = 'menu' | 'add' | 'compare' | 'done';

export function TopTenPairwiseDialog({
  topic,
  entries,
  onSave,
  onClose,
}: {
  topic: string;
  entries: string[];
  onSave: (entries: string[]) => void;
  onClose: () => void;
}) {
  const heading = topTenHeading(topic);
  const filled = entries.map(value => value.trim()).filter(Boolean);
  const empty = filled.length === 0;
  const [phase, setPhase] = useState<Phase>(empty ? 'add' : 'menu');
  const [ranked, setRanked] = useState<string[]>(filled);
  const [draft, setDraft] = useState('');
  const [error, setError] = useState('');
  const [session, setSession] = useState<PairwiseSession | null>(null);
  const [tick, setTick] = useState(0);
  const addRef = useRef<HTMLInputElement>(null);
  const dialogRef = useRef<HTMLDivElement>(null);
  const view = session?.view();
  const live = tick >= 0 ? view : view;

  useEffect(() => {
    if (phase === 'add') addRef.current?.focus();
    else dialogRef.current?.focus();
  }, [phase, session, tick]);

  const persist = (next: string[]) => {
    setRanked(next);
    onSave(padTopTen(next, topTenSlots));
  };

  const startInsert = (item: string) => {
    const clean = item.replace(/\s+/g, ' ').trim();
    if (!clean) { setError('Type an item to add.'); return; }
    if (ranked.length >= topTenSlots) { setError('This list already has 10 items.'); return; }
    if (ranked.some(existing => sameTopTenItem(existing, clean))) { setError('That item is already on the list.'); return; }
    const next = PairwiseSession.insert(ranked, clean);
    setError('');
    setDraft('');
    setSession(next);
    if (next.view().done) {
      persist(next.view().ranked);
      setSession(null);
      setPhase(next.view().ranked.length >= topTenSlots ? 'done' : 'add');
    } else {
      setPhase('compare');
    }
    setTick(value => value + 1);
  };

  const startRerank = () => {
    const next = PairwiseSession.rerank(ranked);
    setSession(next);
    setPhase(next.view().done ? 'done' : 'compare');
    if (next.view().done) persist(next.view().ranked);
    setTick(value => value + 1);
  };

  const refresh = (current: PairwiseSession) => {
    const end = current.view();
    setTick(value => value + 1);
    if (!end.done) return;
    if (!end.skippedItem) persist(end.ranked);
    setSession(null);
    setPhase(end.ranked.length >= topTenSlots || end.mode === 'rerank' ? 'done' : 'add');
  };

  const choose = (side: PairSide) => {
    if (!session) return;
    session.choose(side);
    refresh(session);
  };

  const onDialogKey = (event: KeyboardEvent<HTMLDivElement>) => {
    if (event.key === 'Escape') {
      event.preventDefault();
      onClose();
      return;
    }
    if (phase !== 'compare' || !session) return;
    if (event.key === 'ArrowLeft') { event.preventDefault(); choose('left'); }
    if (event.key === 'ArrowRight') { event.preventDefault(); choose('right'); }
  };

  const progress = useMemo(() => {
    if (!live || live.done || !live.maxComparisons) return '';
    return `comparison ${live.comparison} of up to ${live.maxComparisons}`;
  }, [live]);

  return (
    <div
      className="skill-name-dialog"
      role="dialog"
      aria-modal="true"
      aria-labelledby="topten-pairwise-title"
      onKeyDown={onDialogKey}
      onClick={event => { if (event.target === event.currentTarget) onClose(); }}
    >
      <div className="skill-name-card topten-rankoff-modal topten-pairwise-modal" ref={dialogRef} tabIndex={-1}>
        <h2 id="topten-pairwise-title">This or that · {heading}</h2>
        <p className="topten-modal-sub">Optional. Dragging and typing stay the usual way to rank. Esc leaves this builder.</p>

        {phase === 'menu' && (
          <>
            <p>Fill the list one item at a time, or re-rank what you already have. You can stop whenever you want.</p>
            <div className="skill-name-actions">
              {ranked.length < topTenSlots && (
                <button type="button" className="btn-primary-soft" onClick={() => setPhase('add')}>Add items</button>
              )}
              {ranked.length >= 2 && (
                <button type="button" className="btn-ghost" onClick={startRerank}>Re-rank this list</button>
              )}
              <button type="button" className="btn-ghost" onClick={onClose}>Not now</button>
            </div>
          </>
        )}

        {phase === 'add' && (
          <form
            onSubmit={event => { event.preventDefault(); startInsert(draft); }}
          >
            <p className="topten-modal-sub">{ranked.length} of {topTenSlots} placed. About {Math.max(1, Math.ceil(Math.log2(ranked.length + 1)))} choices place the next item.</p>
            {ranked.length > 0 && (
              <ol className="topten-pairwise-preview">
                {ranked.map((item, at) => <li key={`${item}-${at}`}>{at + 1}. {item}</li>)}
              </ol>
            )}
            <label className="topten-name-field">
              <span>New item</span>
              <input ref={addRef} value={draft} onChange={event => setDraft(event.target.value)} placeholder="Airplane!" />
            </label>
            {error && <p className="skill-name-error" role="alert">{error}</p>}
            <div className="skill-name-actions">
              <button type="submit" className="btn-primary-soft">Place it</button>
              {ranked.length >= 2 && <button type="button" className="btn-ghost" onClick={startRerank}>Re-rank this list</button>}
              <button type="button" className="btn-ghost" onClick={onClose}>Done</button>
            </div>
          </form>
        )}

        {phase === 'compare' && live && live.left && live.right && (
          <>
            <p className="topten-kbd-hint" aria-live="polite">{progress}. Left and right arrows choose. Esc exits.</p>
            <div className="topten-pairwise-pair" role="group" aria-label={`Which is better? Left: ${live.left}. Right: ${live.right}. Left arrow chooses ${live.left}. Right arrow chooses ${live.right}.`}>
              <button type="button" className="topten-pairwise-choice" onClick={() => choose('left')} aria-label={`Left: ${live.left}. Choose with left arrow.`}>
                <span className="topten-pairwise-side">Left</span>
                <strong>{live.left}</strong>
              </button>
              <button type="button" className="topten-pairwise-choice" onClick={() => choose('right')} aria-label={`Right: ${live.right}. Choose with right arrow.`}>
                <span className="topten-pairwise-side">Right</span>
                <strong>{live.right}</strong>
              </button>
            </div>
            <div className="skill-name-actions topten-pairwise-tools">
              <button type="button" className="btn-ghost" onClick={() => { session?.skip(); if (session) refresh(session); }}>Skip</button>
              <button type="button" className="btn-ghost" onClick={() => { session?.undo(); setTick(value => value + 1); }}>Undo</button>
              <button type="button" className="btn-ghost" onClick={() => { session?.tooClose(); if (session) refresh(session); }}>Too close to call</button>
              {live.mode === 'rerank' && (
                <button type="button" className="btn-ghost" onClick={() => { session?.stop(); if (session) refresh(session); }}>Stop and keep order</button>
              )}
            </div>
          </>
        )}

        {phase === 'done' && (
          <>
            <p>Saved this order on the list.</p>
            <ol className="topten-pairwise-preview">
              {ranked.map((item, at) => <li key={`${item}-${at}`}>{at + 1}. {item}</li>)}
            </ol>
            <div className="skill-name-actions">
              {ranked.length < topTenSlots && <button type="button" className="btn-primary-soft" onClick={() => setPhase('add')}>Add another</button>}
              <button type="button" className="btn-ghost" onClick={onClose}>Close</button>
            </div>
          </>
        )}
      </div>
    </div>
  );
}
