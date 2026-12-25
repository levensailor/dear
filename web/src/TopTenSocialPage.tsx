import { useEffect, useMemo, useRef, useState, type KeyboardEvent } from 'react';
import {
  cleanDisplayName,
  computeRankOff,
  computeTasteMatch,
  fetchTopTenChallenge,
  rankOffShareText,
  scoreBand,
  submitTopTenResponse,
  tasteMatchShareText,
  topTenMaxNameLength,
  type GridCell,
  type TopTenChallengeMode,
} from './toptenSocial.ts';

export function RankOffGrid({ grid, score }: { grid: readonly GridCell[]; score: number }) {
  const exact = grid.filter(c => c === 'exact').length;
  const close = grid.filter(c => c === 'close').length;
  const off = grid.filter(c => c === 'off').length;
  const label = `Score ${score} out of 100. ${exact} spot on, ${close} close, ${off} off.`;
  return (
    <div className="topten-grid" role="img" aria-label={label}>
      {grid.map((cell, i) => (
        <span key={i} className={`topten-grid-cell topten-grid-${cell}`} aria-hidden="true">
          {cell === 'exact' ? '✓' : cell === 'close' ? '•' : ''}
        </span>
      ))}
    </div>
  );
}

export function TasteMatchCard({
  topic,
  ownerItems,
  friendItems,
  pairLabel,
  friendName,
}: {
  topic: string;
  ownerItems: readonly string[];
  friendItems: readonly string[];
  pairLabel: string;
  friendName: string;
}) {
  const [copied, setCopied] = useState(false);
  const match = useMemo(() => computeTasteMatch(ownerItems, friendItems, 0.9), [ownerItems, friendItems]);
  const band = match.noOverlap ? 'Totally different lists. Great conversation starter.' : scoreBand(match.percent, 'rank_yours');

  const copyResult = async () => {
    try {
      await navigator.clipboard.writeText(tasteMatchShareText(topic, match.percent));
      setCopied(true);
      window.setTimeout(() => setCopied(false), 1600);
    } catch { /* ignore clipboard denial */ }
  };

  return (
    <section className="topten-taste-card" aria-label={`Taste Match ${match.percent}%`}>
      <p className="topten-eyebrow">TASTE MATCH · {topic.toUpperCase()}</p>
      <p className="topten-taste-percent">{match.percent}%</p>
      <p className="topten-taste-pair">{pairLabel}</p>
      <p className="topten-taste-band">{band}</p>
      <hr className="topten-divider" />
      {match.noOverlap ? (
        <div className="topten-no-overlap">
          <div>
            <h4>Your top 3</h4>
            <ol>{ownerItems.slice(0, 3).map((item, i) => <li key={i}>{item}</li>)}</ol>
          </div>
          <div>
            <h4>{friendName}&apos;s top 3</h4>
            <ol>{friendItems.slice(0, 3).map((item, i) => <li key={i}>{item}</li>)}</ol>
          </div>
        </div>
      ) : (
        <ul className="topten-reasons">
          {match.sharedTop3.length > 0 && (
            <li><span aria-hidden="true">★</span> <strong>Both top 3:</strong> {match.sharedTop3.join(', ')}</li>
          )}
          {match.biggestGap && (
            <li>
              <span aria-hidden="true">↕</span> <strong>Biggest gap:</strong> {match.biggestGap.item} — your #{match.biggestGap.ownerRank}, their #{match.biggestGap.friendRank}
            </li>
          )}
          {match.hotTake && (
            <li>
              <span aria-hidden="true">🔥</span> <strong>Hot take:</strong> {friendName} has {match.hotTake.item} at #{match.hotTake.friendRank}.{' '}
              {match.hotTake.ownerRank ? `You have it at #${match.hotTake.ownerRank}.` : 'Not on your list.'}
            </li>
          )}
        </ul>
      )}
      <div className="topten-card-actions">
        <button type="button" className="btn-ghost" onClick={() => void copyResult()}>{copied ? 'Copied' : 'Copy result'}</button>
      </div>
    </section>
  );
}

type SavedReveal = {
  score: number;
  ownerItems: string[];
  order: string[];
  mode: TopTenChallengeMode;
  title: string;
  ownerName: string;
  displayName: string;
};

const draftKey = (token: string) => `dear-topten-draft:${token}`;
const playedKey = (token: string) => `dear-topten-played:${token}`;

export function TopTenSocialPage({ token }: { token: string }) {
  const [phase, setPhase] = useState<'loading' | 'landing' | 'ordering' | 'sending' | 'reveal' | 'played' | 'expired' | 'revoked' | 'full' | 'missing' | 'offline'>('loading');
  const [title, setTitle] = useState('Top 10');
  const [mode, setMode] = useState<TopTenChallengeMode>('guess_mine');
  const [ownerName, setOwnerName] = useState('');
  const [displayName, setDisplayName] = useState('');
  const [order, setOrder] = useState<string[]>([]);
  const [reveal, setReveal] = useState<SavedReveal | null>(null);
  const [errorMsg, setErrorMsg] = useState('');
  const [copied, setCopied] = useState(false);
  const [online, setOnline] = useState(() => (typeof navigator === 'undefined' ? true : navigator.onLine));
  const [pickedIndex, setPickedIndex] = useState<number | null>(null);
  const [pickedOrigin, setPickedOrigin] = useState<number | null>(null);
  const [announcement, setAnnouncement] = useState('');
  const [dragIndex, setDragIndex] = useState<number | null>(null);
  const revealHeadingRef = useRef<HTMLHeadingElement>(null);
  const rowRefs = useRef<(HTMLLIElement | null)[]>([]);

  const isMac = typeof navigator !== 'undefined' && /Mac|iPhone|iPad/.test(navigator.platform || navigator.userAgent);

  useEffect(() => {
    const onOnline = () => setOnline(true);
    const onOffline = () => setOnline(false);
    window.addEventListener('online', onOnline);
    window.addEventListener('offline', onOffline);
    return () => {
      window.removeEventListener('online', onOnline);
      window.removeEventListener('offline', onOffline);
    };
  }, []);

  const load = async () => {
    try {
      const saved = localStorage.getItem(playedKey(token));
      if (saved) {
        const parsed = JSON.parse(saved) as SavedReveal;
        if (parsed && Array.isArray(parsed.ownerItems)) {
          setReveal(parsed);
          setTitle(parsed.title);
          setMode(parsed.mode);
          setOwnerName(parsed.ownerName);
          setPhase('played');
          return;
        }
      }
    } catch { /* ignore storage errors */ }

    if (typeof navigator !== 'undefined' && !navigator.onLine) {
      setPhase('offline');
      return;
    }

    setPhase('loading');
    const result = await fetchTopTenChallenge(token);
    if (result.state === 'ready') {
      setTitle(result.title);
      setMode(result.mode);
      setOwnerName(result.ownerName);
      let initialOrder = result.items;
      try {
        const draft = localStorage.getItem(draftKey(token));
        if (draft) {
          const parsed = JSON.parse(draft) as { order?: string[]; displayName?: string };
          if (Array.isArray(parsed.order) && parsed.order.length === result.items.length &&
              [...parsed.order].sort().join('\0') === [...result.items].sort().join('\0')) {
            initialOrder = parsed.order;
          }
          if (typeof parsed.displayName === 'string') setDisplayName(parsed.displayName);
        }
      } catch { /* ignore */ }
      setOrder(initialOrder);
      setPhase('landing');
    } else if (result.state === 'unavailable') {
      setPhase('offline');
    } else {
      setPhase(result.state);
    }
  };

  useEffect(() => { void load(); }, [token]);

  useEffect(() => {
    if (phase === 'ordering' || phase === 'landing') {
      try {
        localStorage.setItem(draftKey(token), JSON.stringify({ order, displayName }));
      } catch { /* ignore */ }
    }
  }, [order, displayName, phase, token]);

  useEffect(() => {
    if (phase === 'reveal') {
      revealHeadingRef.current?.focus();
    }
  }, [phase]);

  const cleanedName = cleanDisplayName(displayName);
  const nameValid = cleanedName.length >= 1 && cleanedName.length <= topTenMaxNameLength;
  const ownerLabel = ownerName.trim() || 'A friend';

  const moveItem = (from: number, to: number, announce = true) => {
    if (to < 0 || to >= order.length || from === to) return;
    const item = order[from];
    const next = [...order];
    next.splice(from, 1);
    next.splice(to, 0, item);
    setOrder(next);
    if (announce) setAnnouncement(`Moved ${item} to ${to + 1} of ${order.length}.`);
    requestAnimationFrame(() => rowRefs.current[to]?.focus());
  };

  const onRowKeyDown = (index: number, event: KeyboardEvent<HTMLLIElement>) => {
    const item = order[index];
    if (event.altKey && (event.key === 'ArrowUp' || event.key === 'ArrowDown')) {
      event.preventDefault();
      moveItem(index, event.key === 'ArrowUp' ? index - 1 : index + 1);
      return;
    }
    if (event.key === ' ' || event.key === 'Enter') {
      event.preventDefault();
      if (pickedIndex === null) {
        setPickedIndex(index);
        setPickedOrigin(index);
        setAnnouncement(`${item} picked up. Position ${index + 1} of ${order.length}.`);
      } else {
        setAnnouncement(`Dropped ${order[pickedIndex]} at ${pickedIndex + 1} of ${order.length}.`);
        setPickedIndex(null);
        setPickedOrigin(null);
      }
      return;
    }
    if (event.key === 'Escape' && pickedIndex !== null && pickedOrigin !== null) {
      event.preventDefault();
      moveItem(pickedIndex, pickedOrigin, false);
      setAnnouncement(`Put back at ${pickedOrigin + 1}.`);
      setPickedIndex(null);
      setPickedOrigin(null);
      return;
    }
    if (pickedIndex !== null && (event.key === 'ArrowUp' || event.key === 'ArrowDown')) {
      event.preventDefault();
      const target = event.key === 'ArrowUp' ? pickedIndex - 1 : pickedIndex + 1;
      if (target >= 0 && target < order.length) {
        moveItem(pickedIndex, target);
        setPickedIndex(target);
      }
    }
  };

  const submit = async () => {
    if (!online || !nameValid) return;
    setErrorMsg('');
    setPhase('sending');
    const res = await submitTopTenResponse(token, cleanedName, order);
    if (res.state === 'ready') {
      const saved: SavedReveal = {
        score: res.score,
        ownerItems: res.ownerItems,
        order: res.order,
        mode: res.mode,
        title: res.title,
        ownerName: res.ownerName,
        displayName: cleanedName,
      };
      setReveal(saved);
      try {
        localStorage.setItem(playedKey(token), JSON.stringify(saved));
        localStorage.removeItem(draftKey(token));
      } catch { /* ignore */ }
      setPhase('reveal');
    } else if (res.state === 'expired' || res.state === 'revoked' || res.state === 'full' || res.state === 'missing') {
      setPhase(res.state);
    } else if (res.state === 'rate_limited') {
      setErrorMsg('Too many attempts. Wait a moment and try again.');
      setPhase('ordering');
    } else {
      setErrorMsg("Couldn't send that. Your order is saved here. Try again?");
      setPhase('ordering');
    }
  };

  const rankOffResult = useMemo(
    () => (reveal ? computeRankOff(reveal.ownerItems, reveal.order) : null),
    [reveal],
  );

  const copyGrid = async () => {
    if (!reveal || !rankOffResult) return;
    try {
      await navigator.clipboard.writeText(rankOffShareText(reveal.title, rankOffResult.emojiGrid, reveal.score, token));
      setCopied(true);
      window.setTimeout(() => setCopied(false), 1600);
    } catch { /* ignore */ }
  };

  const shareGrid = async () => {
    if (!reveal || !rankOffResult || typeof navigator === 'undefined' || !navigator.share) return;
    try {
      await navigator.share({ text: rankOffShareText(reveal.title, rankOffResult.emojiGrid, reveal.score, token) });
    } catch { /* user cancelled */ }
  };

  return (
    <main className="shell">
      <article className="document topten-social-page">
        <p className="topten-eyebrow">RANK-OFF</p>

        {phase === 'loading' && <p className="note-loading">Loading Rank-Off…</p>}

        {phase === 'offline' && (
          <div className="topten-ended">
            <h1>You&apos;re offline</h1>
            <p className="note-loading">Check your connection and try again.</p>
            <button type="button" className="btn-primary-soft" onClick={() => void load()}>Retry</button>
          </div>
        )}

        {(phase === 'expired' || phase === 'revoked' || phase === 'full' || phase === 'missing') && (
          <div className="topten-ended">
            <h1>
              {phase === 'expired' ? 'This Rank-Off expired' :
               phase === 'revoked' ? 'This Rank-Off was ended' :
               phase === 'full' ? 'This Rank-Off is full' :
               'Rank-Off not found'}
            </h1>
            <p className="note-loading">
              {phase === 'expired' ? 'Challenge links last for 7 days.' :
               phase === 'revoked' ? 'The owner closed this link.' :
               phase === 'full' ? 'All 20 spots have been taken.' :
               'This link does not exist or has expired.'}
            </p>
            <a className="topten-cta-link" href="https://dearnotes.app">Make your own Top 10 in Dear →</a>
          </div>
        )}

        {phase === 'landing' && (
          <form className="topten-landing" onSubmit={e => { e.preventDefault(); if (nameValid) setPhase('ordering'); }}>
            <h1 className="topten-social-title">TOP 10 {title.toUpperCase()}</h1>
            <p className="topten-social-sub">
              {mode === 'guess_mine'
                ? `${ownerLabel} ranked their top ${order.length}. Can you guess the order?`
                : `${ownerLabel} ranked their top ${order.length}. Now rank them your way.`}
            </p>
            <label className="topten-name-field">
              <span>Your name</span>
              <input
                type="text"
                value={displayName}
                maxLength={topTenMaxNameLength}
                onChange={e => setDisplayName(e.target.value)}
                placeholder="Type your name"
                autoFocus
              />
              {displayName.length >= 30 && (
                <span className="topten-name-count">{cleanedName.length}/{topTenMaxNameLength}</span>
              )}
            </label>
            <button type="submit" className="btn-primary-soft" disabled={!nameValid}>Start</button>
            <p className="topten-privacy-note">
              No account needed. {ownerLabel} sees your name, your order and your score.
            </p>
          </form>
        )}

        {(phase === 'ordering' || phase === 'sending') && (
          <div className="topten-ordering">
            <h1 className="topten-social-title">TOP 10 {title.toUpperCase()}</h1>
            <p className="topten-social-sub">
              {mode === 'guess_mine'
                ? `Drag to match ${ownerLabel}'s order. #1 on top.`
                : 'Drag into your order. Favorite on top.'}
            </p>
            <p className="topten-kbd-hint">Tip: {isMac ? '⌥' : 'Alt'} + ↑/↓ moves the selected row.</p>

            {!online && (
              <p className="topten-offline-banner" role="status">
                You&apos;re offline. Your order is safe here. Lock it in when you&apos;re back.
              </p>
            )}
            {errorMsg && <p className="skill-name-error" role="alert">{errorMsg}</p>}

            <ol className="topten-order-list" role="list">
              {order.map((item, idx) => (
                <li
                  key={item}
                  ref={el => { rowRefs.current[idx] = el; }}
                  className={`topten-order-row${pickedIndex === idx ? ' is-picked' : ''}${dragIndex === idx ? ' is-dragging' : ''}`}
                  tabIndex={0}
                  draggable={phase === 'ordering'}
                  aria-label={`${item}, position ${idx + 1} of ${order.length}`}
                  aria-keyshortcuts="Alt+ArrowUp Alt+ArrowDown Space Enter Escape"
                  onKeyDown={e => onRowKeyDown(idx, e)}
                  onDragStart={() => setDragIndex(idx)}
                  onDragOver={e => e.preventDefault()}
                  onDrop={() => {
                    if (dragIndex !== null && dragIndex !== idx) moveItem(dragIndex, idx);
                    setDragIndex(null);
                  }}
                  onDragEnd={() => setDragIndex(null)}
                >
                  <span className="topten-order-rank" aria-hidden="true">{idx + 1}</span>
                  <span className="topten-drag-handle" aria-hidden="true">⋮⋮</span>
                  <span className="topten-order-label">{item}</span>
                  <div className="topten-move-btns">
                    <button
                      type="button"
                      className="btn-ghost topten-move-btn"
                      aria-label={`Move ${item} up`}
                      disabled={idx === 0 || phase === 'sending'}
                      onClick={() => moveItem(idx, idx - 1)}
                    >↑</button>
                    <button
                      type="button"
                      className="btn-ghost topten-move-btn"
                      aria-label={`Move ${item} down`}
                      disabled={idx === order.length - 1 || phase === 'sending'}
                      onClick={() => moveItem(idx, idx + 1)}
                    >↓</button>
                  </div>
                </li>
              ))}
            </ol>

            <div className="topten-sticky-submit">
              <button
                type="button"
                className="btn-primary-soft"
                disabled={!online || phase === 'sending'}
                onClick={() => void submit()}
              >
                {phase === 'sending' ? 'Locking in…' : 'Lock it in'}
              </button>
            </div>
            <div className="sr-only" aria-live="polite">{announcement}</div>
          </div>
        )}

        {(phase === 'reveal' || phase === 'played') && reveal && rankOffResult && (
          <div className="topten-reveal">
            {phase === 'played' && <p className="topten-played-note">You already played. Here&apos;s how you did.</p>}
            <h1
              ref={revealHeadingRef}
              tabIndex={-1}
              className="topten-reveal-score"
              aria-label={`${reveal.score} out of 100. ${scoreBand(reveal.score, reveal.mode, reveal.ownerName || 'your friend')}`}
            >
              {reveal.score}/100
            </h1>
            <p className="topten-reveal-band">{scoreBand(reveal.score, reveal.mode, reveal.ownerName || 'your friend')}</p>
            <RankOffGrid grid={rankOffResult.grid} score={reveal.score} />

            <div className="topten-reveal-actions">
              <button type="button" className="btn-primary-soft" onClick={() => void copyGrid()}>
                {copied ? 'Copied' : 'Copy grid'}
              </button>
              {typeof navigator !== 'undefined' && 'share' in navigator && (
                <button type="button" className="btn-ghost" onClick={() => void shareGrid()}>Share</button>
              )}
            </div>

            <div className="topten-reveal-list-head">
              <span>{(reveal.ownerName.trim() || 'OWNER').toUpperCase()}&apos;S ORDER</span>
              <span>YOU</span>
            </div>
            <ol className="topten-reveal-list">
              {rankOffResult.rows.map(row => {
                const chip = row.diff === 0 ? '✓ spot on' : row.diff <= 2 ? `off by ${row.diff}` : `you: #${row.friendRank}`;
                const srText = `Number ${row.ownerRank}, ${row.item}. You put it at ${row.friendRank}, ${row.diff === 0 ? 'spot on' : `off by ${row.diff}`}.`;
                return (
                  <li key={row.ownerRank} className="topten-reveal-row" aria-label={srText}>
                    <span className="topten-order-rank" aria-hidden="true">{row.ownerRank}</span>
                    <span className="topten-order-label" aria-hidden="true">{row.item}</span>
                    <span className={`topten-chip topten-chip-${row.cell}`} aria-hidden="true">#{row.friendRank} {chip}</span>
                  </li>
                );
              })}
            </ol>

            {reveal.mode === 'rank_yours' && (
              <TasteMatchCard
                topic={reveal.title}
                ownerItems={reveal.order}
                friendItems={reveal.ownerItems}
                pairLabel={`You & ${reveal.ownerName.trim() || 'your friend'}`}
                friendName={reveal.ownerName.trim() || 'Your friend'}
              />
            )}

            <p className="topten-footer-cta">
              <a className="topten-cta-link" href="https://dearnotes.app">Make your own Top 10 in Dear →</a>
            </p>
          </div>
        )}
      </article>
    </main>
  );
}
