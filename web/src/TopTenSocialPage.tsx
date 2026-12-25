import { useEffect, useMemo, useRef, useState, type KeyboardEvent } from 'react';
import {
  cleanDisplayName,
  computeGroupConsensus,
  computeRBOExt,
  computeTasteMatch,
  detectDuplicateTopTenItems,
  fetchTopTenChallenge,
  fetchTopTenResults,
  groupMembers,
  groupShareText,
  scoreBand,
  submitTopTenResponse,
  tasteMatchShareText,
  topTenMaxEntryLength,
  topTenMaxItems,
  topTenMaxNameLength,
  topTenMinItems,
  type ChallengeResponseRecord,
  type GridCell,
  type GroupMember,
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
  selfLabel = 'Your top 3',
}: {
  topic: string;
  ownerItems: readonly string[];
  friendItems: readonly string[];
  pairLabel: string;
  friendName: string;
  selfLabel?: string;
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
            <h4>{selfLabel}</h4>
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

export function GroupConsensusCard({
  topic,
  members,
  selfOrder,
}: {
  topic: string;
  members: readonly GroupMember[];
  selfOrder?: readonly string[];
}) {
  const [copied, setCopied] = useState(false);
  const result = useMemo(() => computeGroupConsensus(members, 0.9), [members]);
  const selfPercent = selfOrder
    ? Math.max(0, Math.min(100, Math.round(computeRBOExt(selfOrder, result.consensus, 0.9) * 100)))
    : null;
  const pointsByItem = new Map(result.ranking.map(r => [r.item, r]));

  const copyResult = async () => {
    if (selfPercent === null) return;
    try {
      await navigator.clipboard.writeText(groupShareText(topic, result.memberCount, selfPercent));
      setCopied(true);
      window.setTimeout(() => setCopied(false), 1600);
    } catch { /* ignore clipboard denial */ }
  };

  return (
    <section className="topten-taste-card topten-group-card" aria-label={`Group Top 10 from ${result.memberCount} lists`}>
      <p className="topten-eyebrow">GROUP TOP 10 · {topic.toUpperCase()}</p>
      {selfPercent !== null && <p className="topten-taste-percent">{selfPercent}% in sync</p>}
      <p className="topten-taste-pair">
        {result.memberCount} {result.memberCount === 1 ? 'list' : 'lists'} · #1 is worth 10 points, #10 is worth 1
      </p>
      {result.consensus.length === 0 ? (
        <p className="topten-taste-band">No lists yet.</p>
      ) : (
        <ol className="topten-compare-list topten-group-consensus">
          {result.consensus.map((item, i) => {
            const entry = pointsByItem.get(item);
            return (
              <li key={i}>
                <span className="topten-order-rank">{i + 1}</span>
                <span>{item}</span>
                {entry && (
                  <span className="topten-group-points">
                    {entry.points} pts · {entry.count} {entry.count === 1 ? 'list' : 'lists'}
                  </span>
                )}
              </li>
            );
          })}
        </ol>
      )}
      <hr className="topten-divider" />
      {result.memberCount < 2 ? (
        <p className="topten-taste-band">Fun stats show up once two people have added a list.</p>
      ) : (
        <ul className="topten-reasons">
          {result.controversial && (
            <li>
              <span aria-hidden="true">🔥</span> <strong>Most controversial:</strong> {result.controversial.item}: #{result.controversial.highRank} for{' '}
              {result.controversial.highBy}, #{result.controversial.lowRank} for {result.controversial.lowBy}
            </li>
          )}
          {result.closest && (
            <li>
              <span aria-hidden="true">🎯</span> <strong>Closest to the group:</strong> {result.closest.name} ({result.closest.percent}%)
            </li>
          )}
          {result.outlier && (
            <li>
              <span aria-hidden="true">🦄</span> <strong>The outlier:</strong> {result.outlier.name} ({result.outlier.percent}%)
            </li>
          )}
        </ul>
      )}
      {selfPercent !== null && (
        <div className="topten-card-actions">
          <button type="button" className="btn-ghost" onClick={() => void copyResult()}>{copied ? 'Copied' : 'Copy result'}</button>
        </div>
      )}
    </section>
  );
}

type SavedReveal = {
  responseId: string;
  /** Absent on reveals saved before viewer keys; those show the saved copy without refreshing. */
  viewerKey?: string;
  score: number;
  ownerItems: string[];
  order: string[];
  title: string;
  ownerName: string;
  displayName: string;
  mode?: TopTenChallengeMode;
  responses: ChallengeResponseRecord[];
};

const draftKey = (token: string) => `dear-topten-draft:${token}`;
const playedKey = (token: string) => `dear-topten-played:${token}`;

function emptySlots(count = topTenMaxItems): string[] {
  return Array.from({ length: count }, () => '');
}

export function TopTenSocialPage({ token }: { token: string }) {
  const [phase, setPhase] = useState<'loading' | 'landing' | 'ordering' | 'sending' | 'reveal' | 'played' | 'expired' | 'revoked' | 'full' | 'missing' | 'offline'>('loading');
  const [title, setTitle] = useState('Top 10');
  const [ownerName, setOwnerName] = useState('');
  const [mode, setMode] = useState<TopTenChallengeMode>('rank_yours');
  const [minItems, setMinItems] = useState(topTenMinItems);
  const [maxItems, setMaxItems] = useState(topTenMaxItems);
  const [displayName, setDisplayName] = useState('');
  const [slots, setSlots] = useState<string[]>(() => emptySlots());
  const [reveal, setReveal] = useState<SavedReveal | null>(null);
  const [errorMsg, setErrorMsg] = useState('');
  const [online, setOnline] = useState(() => (typeof navigator === 'undefined' ? true : navigator.onLine));
  const [announcement, setAnnouncement] = useState('');
  const [dragIndex, setDragIndex] = useState<number | null>(null);
  const revealHeadingRef = useRef<HTMLHeadingElement>(null);
  const inputRefs = useRef<(HTMLInputElement | null)[]>([]);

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
    let saved: SavedReveal | null = null;
    try {
      const raw = localStorage.getItem(playedKey(token));
      if (raw) {
        const parsed = JSON.parse(raw) as SavedReveal;
        if (parsed && Array.isArray(parsed.ownerItems) && Array.isArray(parsed.order)) {
          saved = parsed;
        }
      }
    } catch { /* ignore storage errors */ }

    if (saved) {
      setReveal(saved);
      setTitle(saved.title);
      setOwnerName(saved.ownerName);
      setMode(saved.mode ?? 'rank_yours');
      setPhase('played');
      if (saved.responseId && saved.viewerKey && (typeof navigator === 'undefined' || navigator.onLine)) {
        const fresh = await fetchTopTenResults(token, saved.responseId, saved.viewerKey);
        if (fresh.state === 'ready') {
          const updated: SavedReveal = {
            ...saved,
            title: fresh.title,
            ownerName: fresh.ownerName,
            mode: fresh.mode,
            ownerItems: fresh.ownerItems,
            responses: fresh.responses,
          };
          setMode(fresh.mode);
          setReveal(updated);
          try { localStorage.setItem(playedKey(token), JSON.stringify(updated)); } catch { /* ignore */ }
        } else if (fresh.state === 'revoked' || fresh.state === 'expired') {
          try { localStorage.removeItem(playedKey(token)); } catch { /* ignore */ }
          setReveal(null);
          setPhase(fresh.state);
        }
      }
      return;
    }

    if (typeof navigator !== 'undefined' && !navigator.onLine) {
      setPhase('offline');
      return;
    }

    setPhase('loading');
    const result = await fetchTopTenChallenge(token);
    if (result.state === 'ready') {
      setTitle(result.title);
      setOwnerName(result.ownerName);
      setMode(result.mode);
      setMinItems(result.minItems);
      setMaxItems(result.maxItems);
      let initialSlots = emptySlots(result.maxItems);
      try {
        const draft = localStorage.getItem(draftKey(token));
        if (draft) {
          const parsed = JSON.parse(draft) as { slots?: string[]; displayName?: string };
          if (Array.isArray(parsed.slots) && parsed.slots.length === result.maxItems) {
            initialSlots = parsed.slots.map(s => String(s ?? ''));
          }
          if (typeof parsed.displayName === 'string') setDisplayName(parsed.displayName);
        }
      } catch { /* ignore */ }
      setSlots(initialSlots);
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
        localStorage.setItem(draftKey(token), JSON.stringify({ slots, displayName }));
      } catch { /* ignore */ }
    }
  }, [slots, displayName, phase, token]);

  useEffect(() => {
    if (phase === 'reveal') {
      revealHeadingRef.current?.focus();
    }
  }, [phase]);

  const cleanedName = cleanDisplayName(displayName);
  const nameValid = cleanedName.length >= 1 && cleanedName.length <= topTenMaxNameLength;
  const ownerLabel = ownerName.trim() || 'A friend';
  const filledEntries = useMemo(() => slots.map(s => s.replace(/\s+/g, ' ').trim()).filter(Boolean), [slots]);
  const duplicate = useMemo(() => detectDuplicateTopTenItems(filledEntries), [filledEntries]);
  const canSubmit = online && nameValid && filledEntries.length >= minItems && !duplicate;

  const updateSlot = (index: number, value: string) => {
    setSlots(prev => {
      const next = [...prev];
      next[index] = value.slice(0, topTenMaxEntryLength);
      return next;
    });
  };

  const moveSlot = (from: number, to: number, announce = true) => {
    if (to < 0 || to >= slots.length || from === to) return;
    const item = slots[from] || `slot ${from + 1}`;
    setSlots(prev => {
      const next = [...prev];
      const [moved] = next.splice(from, 1);
      next.splice(to, 0, moved);
      return next;
    });
    if (announce) setAnnouncement(`Moved ${item} to position ${to + 1} of ${slots.length}.`);
    requestAnimationFrame(() => inputRefs.current[to]?.focus());
  };

  const onInputKeyDown = (index: number, event: KeyboardEvent<HTMLInputElement>) => {
    if (event.altKey && (event.key === 'ArrowUp' || event.key === 'ArrowDown')) {
      event.preventDefault();
      moveSlot(index, event.key === 'ArrowUp' ? index - 1 : index + 1);
      return;
    }
    if (event.key === 'Enter') {
      event.preventDefault();
      const target = index + (event.shiftKey ? -1 : 1);
      if (target >= 0 && target < slots.length) inputRefs.current[target]?.focus();
    }
  };

  const submit = async () => {
    if (!canSubmit) return;
    setErrorMsg('');
    setPhase('sending');
    const res = await submitTopTenResponse(token, cleanedName, filledEntries);
    if (res.state === 'ready') {
      const saved: SavedReveal = {
        responseId: res.responseId,
        viewerKey: res.viewerKey,
        score: res.score,
        ownerItems: res.ownerItems,
        order: res.order,
        title: res.title,
        ownerName: res.ownerName,
        displayName: cleanedName,
        mode: res.mode,
        responses: res.responses,
      };
      setMode(res.mode);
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
    } else if (res.state === 'invalid') {
      setErrorMsg(`Add ${minItems}–${maxItems} unique entries and try again.`);
      setPhase('ordering');
    } else {
      setErrorMsg("Couldn't send that. Your list is saved here. Try again?");
      setPhase('ordering');
    }
  };

  const ownerTasteMatch = useMemo(
    () => (reveal ? computeTasteMatch(reveal.order, reveal.ownerItems, 0.9) : null),
    [reveal],
  );

  const otherFriends = useMemo(() => {
    if (!reveal) return [];
    return (reveal.responses ?? []).filter(r => r.id !== reveal.responseId);
  }, [reveal]);

  const isGroup = mode === 'group';
  const noun = isGroup ? 'group list' : 'Rank-Off';
  const Noun = isGroup ? 'Group list' : 'Rank-Off';

  const groupRows = useMemo(() => {
    if (!reveal) return [];
    const rows: { key: string; name: string; order: string[]; isYou: boolean }[] = [];
    if (reveal.ownerItems.length >= topTenMinItems) {
      rows.push({ key: 'owner', name: reveal.ownerName.trim() || 'Owner', order: reveal.ownerItems, isYou: false });
    }
    const byOrder = [...(reveal.responses ?? [])].sort((a, b) => (a.created - b.created) || (a.id < b.id ? -1 : a.id > b.id ? 1 : 0));
    for (const r of byOrder) rows.push({ key: r.id, name: r.displayName, order: r.order, isYou: r.id === reveal.responseId });
    return rows;
  }, [reveal]);

  const groupMemberList = useMemo(
    () => (reveal ? groupMembers(reveal.ownerName, reveal.ownerItems, reveal.responses ?? []) : []),
    [reveal],
  );

  return (
    <main className="shell">
      <article className="document topten-social-page">
        <p className="topten-eyebrow">{isGroup ? 'GROUP LIST' : 'RANK-OFF'}</p>

        {phase === 'loading' && <p className="note-loading">Loading…</p>}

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
              {phase === 'expired' ? `This ${noun} expired` :
               phase === 'revoked' ? `This ${noun} was ended` :
               phase === 'full' ? `This ${noun} is full` :
               `${Noun} not found`}
            </h1>
            <p className="note-loading">
              {phase === 'expired' ? 'Links last for 7 days.' :
               phase === 'revoked' ? 'The owner closed this link.' :
               phase === 'full' ? 'All 20 spots have been taken.' :
               'This link does not exist or has expired.'}
            </p>
            <a className="topten-cta-link" href="https://dearnotes.app" rel="noopener noreferrer">Make your own Top 10 in Dear →</a>
          </div>
        )}

        {phase === 'landing' && (
          <form className="topten-landing" onSubmit={e => { e.preventDefault(); if (nameValid) setPhase('ordering'); }}>
            <h1 className="topten-social-title">TOP 10 {title.toUpperCase()}</h1>
            <p className="topten-social-sub">
              {isGroup
                ? `${ownerLabel} started a group Top 10. Add your own list, then see what the group agrees on.`
                : `${ownerLabel} made their Top 10. Build your own list first, then see theirs and compare your taste.`}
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
              No account needed. Everyone who submits to this {noun} can see each other&apos;s lists and Taste Match.
            </p>
          </form>
        )}

        {(phase === 'ordering' || phase === 'sending') && (
          <div className="topten-ordering">
            <h1 className="topten-social-title">TOP 10 {title.toUpperCase()}</h1>
            <p className="topten-social-sub">
              Type your own picks into slots 1–{maxItems} (at least {minItems}). #1 on top.
            </p>
            <p className="topten-kbd-hint">
              {filledEntries.length}/{maxItems} filled · Drag or press {isMac ? '⌥' : 'Alt'} + ↑/↓ to reorder.
            </p>

            {!online && (
              <p className="topten-offline-banner" role="status">
                You&apos;re offline. Your list is safe here. Lock it in when you&apos;re back.
              </p>
            )}
            {duplicate && (
              <p className="skill-name-error" role="alert">
                Two entries look the same: <em>{duplicate[0]}</em> and <em>{duplicate[1]}</em>.
              </p>
            )}
            {errorMsg && <p className="skill-name-error" role="alert">{errorMsg}</p>}

            <ol className="topten-order-list" role="list">
              {slots.map((value, idx) => (
                <li
                  key={idx}
                  className={`topten-order-row${dragIndex === idx ? ' is-dragging' : ''}`}
                  draggable={phase === 'ordering'}
                  onDragStart={() => setDragIndex(idx)}
                  onDragOver={e => e.preventDefault()}
                  onDrop={() => {
                    if (dragIndex !== null && dragIndex !== idx) moveSlot(dragIndex, idx);
                    setDragIndex(null);
                  }}
                  onDragEnd={() => setDragIndex(null)}
                >
                  <span className="topten-order-rank" aria-hidden="true">{idx + 1}</span>
                  <span className="topten-drag-handle" aria-hidden="true">⋮⋮</span>
                  <input
                    ref={el => { inputRefs.current[idx] = el; }}
                    type="text"
                    className="topten-entry-input"
                    value={value}
                    maxLength={topTenMaxEntryLength}
                    disabled={phase === 'sending'}
                    aria-label={`Rank ${idx + 1}`}
                    placeholder={idx < minItems ? `Pick #${idx + 1}` : `Pick #${idx + 1} (optional)`}
                    onChange={e => updateSlot(idx, e.target.value)}
                    onKeyDown={e => onInputKeyDown(idx, e)}
                  />
                  <div className="topten-move-btns">
                    <button
                      type="button"
                      className="btn-ghost topten-move-btn"
                      aria-label={`Move slot ${idx + 1} up`}
                      disabled={idx === 0 || phase === 'sending'}
                      onClick={() => moveSlot(idx, idx - 1)}
                    >↑</button>
                    <button
                      type="button"
                      className="btn-ghost topten-move-btn"
                      aria-label={`Move slot ${idx + 1} down`}
                      disabled={idx === slots.length - 1 || phase === 'sending'}
                      onClick={() => moveSlot(idx, idx + 1)}
                    >↓</button>
                  </div>
                </li>
              ))}
            </ol>

            <div className="topten-sticky-submit">
              <button
                type="button"
                className="btn-primary-soft"
                disabled={!canSubmit || phase === 'sending'}
                onClick={() => void submit()}
              >
                {phase === 'sending' ? 'Locking in…' : 'Lock it in'}
              </button>
            </div>
            <div className="sr-only" aria-live="polite">{announcement}</div>
          </div>
        )}

        {(phase === 'reveal' || phase === 'played') && reveal && isGroup && (
          <div className="topten-reveal">
            {phase === 'played' && <p className="topten-played-note">You already added your list. Here&apos;s the group so far.</p>}
            <h1 ref={revealHeadingRef} tabIndex={-1} className="topten-reveal-score">
              Group Top 10
            </h1>

            <GroupConsensusCard topic={reveal.title} members={groupMemberList} selfOrder={reveal.order} />

            <section className="topten-other-friends" aria-label="Everyone's lists">
              <h2>EVERYONE&apos;S LISTS ({groupRows.length})</h2>
              <ul className="topten-responses-list">
                {groupRows.map(row => (
                  <li key={row.key} className="topten-response-item">
                    <div className="topten-response-head">
                      <strong>{row.isYou ? `${row.name} (you)` : row.name}</strong>
                      {!row.isYou && <span>{computeTasteMatch(reveal.order, row.order, 0.9).percent}% Taste Match with you</span>}
                    </div>
                    <ol className="topten-compare-list">
                      {row.order.map((item, i) => (
                        <li key={i}>
                          <span className="topten-order-rank">{i + 1}</span>
                          <span>{item}</span>
                        </li>
                      ))}
                    </ol>
                  </li>
                ))}
              </ul>
            </section>

            <p className="topten-footer-cta">
              <a className="topten-cta-link" href="https://dearnotes.app" rel="noopener noreferrer">Make your own Top 10 in Dear →</a>
            </p>
          </div>
        )}

        {(phase === 'reveal' || phase === 'played') && reveal && !isGroup && ownerTasteMatch && (
          <div className="topten-reveal">
            {phase === 'played' && <p className="topten-played-note">You already played. Here&apos;s how everyone compares.</p>}
            <h1
              ref={revealHeadingRef}
              tabIndex={-1}
              className="topten-reveal-score"
              aria-label={`Taste Match ${ownerTasteMatch.percent} percent with ${reveal.ownerName.trim() || 'your friend'}`}
            >
              {ownerTasteMatch.percent}% match
            </h1>

            <TasteMatchCard
              topic={reveal.title}
              ownerItems={reveal.order}
              friendItems={reveal.ownerItems}
              pairLabel={`You & ${reveal.ownerName.trim() || 'your friend'}`}
              friendName={reveal.ownerName.trim() || 'Your friend'}
            />

            <section className="topten-side-by-side" aria-label="Side by side comparison">
              <div className="topten-compare-col">
                <h2>YOUR LIST</h2>
                <ol className="topten-compare-list">
                  {reveal.order.map((item, i) => (
                    <li key={i}>
                      <span className="topten-order-rank">{i + 1}</span>
                      <span>{item}</span>
                    </li>
                  ))}
                </ol>
              </div>
              <div className="topten-compare-col">
                <h2>{(reveal.ownerName.trim() || 'OWNER').toUpperCase()}&apos;S LIST</h2>
                <ol className="topten-compare-list">
                  {reveal.ownerItems.map((item, i) => (
                    <li key={i}>
                      <span className="topten-order-rank">{i + 1}</span>
                      <span>{item}</span>
                    </li>
                  ))}
                </ol>
              </div>
            </section>

            {otherFriends.length > 0 && (
              <section className="topten-other-friends" aria-label="Other friends who played">
                <h2>ALSO PLAYED ({otherFriends.length})</h2>
                <ul className="topten-responses-list">
                  {otherFriends.map(friend => {
                    const match = computeTasteMatch(reveal.order, friend.order, 0.9);
                    return (
                      <li key={friend.id} className="topten-response-item">
                        <div className="topten-response-head">
                          <strong>{friend.displayName}</strong>
                          <span>{match.percent}% Taste Match with you</span>
                        </div>
                        <ol className="topten-compare-list">
                          {friend.order.map((item, i) => (
                            <li key={i}>
                              <span className="topten-order-rank">{i + 1}</span>
                              <span>{item}</span>
                            </li>
                          ))}
                        </ol>
                      </li>
                    );
                  })}
                </ul>
              </section>
            )}

            <p className="topten-footer-cta">
              <a className="topten-cta-link" href="https://dearnotes.app" rel="noopener noreferrer">Make your own Top 10 in Dear →</a>
            </p>
          </div>
        )}
      </article>
    </main>
  );
}
