import { useEffect, useRef, useState, type KeyboardEvent } from 'react';
import type { Note } from './library.ts';
import { topTenEntries, topTenHeading } from './topten.ts';
import {
  cleanDisplayName,
  computeRankOff,
  detectDuplicateTopTenItems,
  fetchTopTenResponses,
  publishTopTenChallenge,
  revokeTopTenChallenge,
  shareInviteText,
  topTenChallengeURL,
  topTenMaxNameLength,
  topTenMinItems,
  type ChallengeResponseRecord,
  type ChallengeSummary,
  type PublicCKDB,
  type TopTenChallengeMode,
} from './toptenSocial.ts';
import { RankOffGrid, TasteMatchCard } from './TopTenSocialPage.tsx';

const ACTIVE_KEY = 'dear-topten-active-challenges';
const OWNER_NAME_KEY = 'dear-topten-owner-name';

function loadActiveMap(): Record<string, ChallengeSummary> {
  try {
    const raw = localStorage.getItem(ACTIVE_KEY);
    return raw ? (JSON.parse(raw) as Record<string, ChallengeSummary>) : {};
  } catch {
    return {};
  }
}

function saveActiveMap(map: Record<string, ChallengeSummary>) {
  try {
    localStorage.setItem(ACTIVE_KEY, JSON.stringify(map));
  } catch { /* ignore */ }
}

/** One ranked slot, edited in place. It saves when it loses focus; Enter moves to the next slot and Escape puts the text back. */
function TopTenSlot({ rank, value, heading, disabled, onSave }: { rank: number; value: string; heading: string; disabled: boolean; onSave: (value: string) => void }) {
  const [draft, setDraft] = useState(value);
  const editing = useRef(false);
  const discard = useRef(false);
  useEffect(() => { if (!editing.current) setDraft(value); }, [value]);
  const commit = () => {
    editing.current = false;
    if (discard.current) { discard.current = false; return; }
    const next = draft.trim();
    if (next !== value) onSave(next);
    if (next !== draft) setDraft(next);
  };
  const onKeyDown = (event: KeyboardEvent<HTMLInputElement>) => {
    if (event.key === 'Escape') {
      event.preventDefault();
      setDraft(value);
      discard.current = true;
      event.currentTarget.blur();
      return;
    }
    if (event.key !== 'Enter') return;
    event.preventDefault();
    const list = event.currentTarget.closest('ol');
    const inputs = list ? [...list.querySelectorAll<HTMLInputElement>('input')] : [];
    const next = inputs[inputs.indexOf(event.currentTarget) + (event.shiftKey ? -1 : 1)];
    if (next) next.focus(); else event.currentTarget.blur();
  };
  return <li className="topten-slot">
    <span className="topten-rank" aria-hidden="true">{rank}</span>
    <input
      aria-label={`${heading} number ${rank}`}
      value={draft}
      placeholder="—"
      disabled={disabled}
      spellCheck={false}
      onFocus={() => { editing.current = true; }}
      onChange={event => setDraft(event.target.value)}
      onBlur={commit}
      onKeyDown={onKeyDown}
    />
  </li>;
}

export function TopTenTiles({ notes, watch, onSlot, onAdd, onRemove, publicDB }: {
  notes: Note[];
  watch: { current: (ids: string[]) => void };
  onSlot: (note: Note, slot: number, value: string) => void;
  onAdd: () => void;
  onRemove: (note: Note) => void;
  publicDB?: PublicCKDB | null;
}) {
  useEffect(() => { watch.current(notes.map(note => note.id)); }, [notes, watch]);
  const [activeMap, setActiveMap] = useState<Record<string, ChallengeSummary>>(() => loadActiveMap());
  const [modalNote, setModalNote] = useState<Note | null>(null);
  const [mode, setMode] = useState<TopTenChallengeMode>('guess_mine');
  const [ownerName, setOwnerName] = useState(() => {
    try { return localStorage.getItem(OWNER_NAME_KEY) ?? ''; } catch { return ''; }
  });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [copiedLink, setCopiedLink] = useState(false);
  const [responses, setResponses] = useState<ChallengeResponseRecord[]>([]);
  const [selectedTasteMatch, setSelectedTasteMatch] = useState<ChallengeResponseRecord | null>(null);

  const ordered = [...notes].sort((a, b) => a.title.localeCompare(b.title));

  const openRankOff = (note: Note) => {
    setModalNote(note);
    setError('');
    setCopiedLink(false);
    setSelectedTasteMatch(null);
    const live = activeMap[note.id];
    if (live && !live.revoked && live.expires > Date.now() && publicDB) {
      void fetchTopTenResponses(publicDB, live.token).then(setResponses).catch(() => setResponses([]));
    } else {
      setResponses([]);
    }
  };

  const createChallenge = async (note: Note, filled: string[]) => {
    if (!publicDB) {
      setError('Sign in to iCloud to send a Rank-Off.');
      return;
    }
    if (typeof navigator !== 'undefined' && !navigator.onLine) {
      setError("You're offline. Try again when you're connected.");
      return;
    }
    setBusy(true);
    setError('');
    try {
      const cleanName = cleanDisplayName(ownerName).slice(0, topTenMaxNameLength);
      try { localStorage.setItem(OWNER_NAME_KEY, cleanName); } catch { /* ignore */ }
      const { token, url, expires } = await publishTopTenChallenge(publicDB, {
        listID: note.id,
        title: note.title,
        items: filled,
        mode,
        ownerName: cleanName,
      });
      const summary: ChallengeSummary = {
        token,
        listID: note.id,
        title: note.title.replace(/^top 10\b\s*/i, '').trim() || note.title,
        items: filled,
        mode,
        ownerName: cleanName,
        expires,
        revoked: false,
      };
      const next = { ...activeMap, [note.id]: summary };
      setActiveMap(next);
      saveActiveMap(next);
      setResponses([]);
      const invite = `${shareInviteText(summary.title, filled.length, mode)}\n${url}`;
      if (typeof navigator !== 'undefined' && navigator.share) {
        try { await navigator.share({ text: invite, url }); } catch { /* cancelled */ }
      } else if (typeof navigator !== 'undefined' && navigator.clipboard) {
        try {
          await navigator.clipboard.writeText(invite);
          setCopiedLink(true);
          window.setTimeout(() => setCopiedLink(false), 1800);
        } catch { /* ignore */ }
      }
    } catch {
      setError("Couldn't create link. Try again.");
    } finally {
      setBusy(false);
    }
  };

  const revokeChallenge = async (note: Note, live: ChallengeSummary) => {
    if (!publicDB) return;
    setBusy(true);
    try {
      await revokeTopTenChallenge(publicDB, live.token);
      const next = { ...activeMap };
      delete next[note.id];
      setActiveMap(next);
      saveActiveMap(next);
      setResponses([]);
      setSelectedTasteMatch(null);
    } catch {
      setError("Couldn't end this Rank-Off. Try again.");
    } finally {
      setBusy(false);
    }
  };

  const modalEntries = modalNote ? topTenEntries(modalNote.partial ? '' : modalNote.body).filter(Boolean) : [];
  const modalDup = detectDuplicateTopTenItems(modalEntries);
  const modalLive = modalNote ? activeMap[modalNote.id] : undefined;
  const isModalLive = !!(modalLive && !modalLive.revoked && modalLive.expires > Date.now());

  return <>
    <div className="account-grid toptens">
      {ordered.map(note => {
        const heading = topTenHeading(note.title);
        const entries = topTenEntries(note.partial ? '' : note.body);
        const live = activeMap[note.id];
        const isLive = !!(live && !live.revoked && live.expires > Date.now());
        return <section className="account-tile topten-tile" key={note.id} aria-label={heading}>
          <div className="account-corner">
            <button type="button" className="account-remove" aria-label={`Remove ${heading}`} onClick={() => onRemove(note)}>×</button>
          </div>
          <div className="account-body">
            <h3>{heading}</h3>
            <ol className="topten-list">
              {entries.map((entry, at) => <TopTenSlot key={at} rank={at + 1} value={entry} heading={heading} disabled={!!note.partial} onSave={value => onSlot(note, at, value)} />)}
            </ol>
            <div className="topten-tile-footer">
              <button
                type="button"
                className="btn-ghost topten-rankoff-btn"
                disabled={!!note.partial}
                aria-label={`Rank-Off for ${heading}`}
                onClick={() => openRankOff(note)}
              >
                ⇅ Rank-Off
              </button>
              {isLive && (
                <button type="button" className="topten-live-chip" onClick={() => openRankOff(note)}>
                  Live •
                </button>
              )}
            </div>
          </div>
        </section>;
      })}
      <button type="button" className="account-add" aria-label="New Top 10 list" onClick={onAdd}>+</button>
    </div>

    {modalNote && (
      <div
        className="skill-name-dialog"
        role="dialog"
        aria-modal="true"
        aria-labelledby="topten-rankoff-title"
        onKeyDown={e => { if (e.key === 'Escape') setModalNote(null); }}
        onClick={e => { if (e.target === e.currentTarget) setModalNote(null); }}
      >
        <div className="skill-name-card topten-rankoff-modal">
          {isModalLive && modalLive ? (
            <>
              <h2 id="topten-rankoff-title">Rank-Off · {modalLive.title}</h2>
              <p className="topten-modal-sub">
                {responses.length === 0 ? 'Waiting for friends to play.' : `${responses.length} played`}
              </p>
              <div className="topten-modal-actions-row">
                <button
                  type="button"
                  className="btn-primary-soft"
                  onClick={async () => {
                    const url = topTenChallengeURL(modalLive.token);
                    try {
                      await navigator.clipboard.writeText(`${shareInviteText(modalLive.title, modalLive.items.length, modalLive.mode)}\n${url}`);
                      setCopiedLink(true);
                      window.setTimeout(() => setCopiedLink(false), 1600);
                    } catch { /* ignore */ }
                  }}
                >
                  {copiedLink ? 'Link copied' : 'Copy link'}
                </button>
                <button type="button" className="btn-ghost" disabled={busy} onClick={() => void revokeChallenge(modalNote, modalLive)}>
                  End Rank-Off
                </button>
              </div>
              {responses.length > 0 && (
                <ul className="topten-responses-list">
                  {responses.map(resp => {
                    const ro = computeRankOff(modalLive.items, resp.order);
                    return (
                      <li key={resp.id} className="topten-response-item">
                        <div className="topten-response-head">
                          <strong>{resp.displayName}</strong>
                          <span>{resp.score}/100</span>
                        </div>
                        <RankOffGrid grid={ro.grid} score={resp.score} />
                        {modalLive.mode === 'rank_yours' && (
                          <button type="button" className="btn-ghost" onClick={() => setSelectedTasteMatch(resp)}>
                            Taste Match
                          </button>
                        )}
                      </li>
                    );
                  })}
                </ul>
              )}
              {selectedTasteMatch && (
                <TasteMatchCard
                  topic={modalLive.title}
                  ownerItems={modalLive.items}
                  friendItems={selectedTasteMatch.order}
                  pairLabel={`You & ${selectedTasteMatch.displayName}`}
                  friendName={selectedTasteMatch.displayName}
                />
              )}
              {error && <p className="skill-name-error" role="alert">{error}</p>}
              <div className="skill-name-actions">
                <button type="button" className="btn-ghost" onClick={() => setModalNote(null)}>Close</button>
              </div>
            </>
          ) : modalEntries.length < topTenMinItems ? (
            <>
              <h2 id="topten-rankoff-title">Almost there</h2>
              <p>Rank at least {topTenMinItems} to start a Rank-Off. You&apos;ve got {modalEntries.length}.</p>
              <div className="skill-name-actions">
                <button type="button" className="btn-primary-soft" onClick={() => setModalNote(null)}>Keep ranking</button>
              </div>
            </>
          ) : modalDup ? (
            <>
              <h2 id="topten-rankoff-title">Start a Rank-Off</h2>
              <p role="alert">Two slots look the same: <em>{modalDup[0]}</em> and <em>{modalDup[1]}</em>. Change one to start.</p>
              <div className="skill-name-actions">
                <button type="button" className="btn-primary-soft" onClick={() => setModalNote(null)}>Back to list</button>
              </div>
            </>
          ) : (
            <>
              <h2 id="topten-rankoff-title">Start a Rank-Off</h2>
              <fieldset className="topten-mode-group">
                <legend>How should friends play?</legend>
                <label className="topten-mode-option">
                  <input type="radio" name="topten-mode" checked={mode === 'guess_mine'} onChange={() => setMode('guess_mine')} />
                  <span>
                    <strong>Guess my order</strong>
                    <small>They put your {modalEntries.length} in the order they think you ranked them.</small>
                  </span>
                </label>
                <label className="topten-mode-option">
                  <input type="radio" name="topten-mode" checked={mode === 'rank_yours'} onChange={() => setMode('rank_yours')} />
                  <span>
                    <strong>Rank them your way</strong>
                    <small>They order your {modalEntries.length} by their own taste. You get a Taste Match.</small>
                  </span>
                </label>
              </fieldset>
              <label className="topten-name-field">
                <span>Your name (optional)</span>
                <input
                  type="text"
                  maxLength={topTenMaxNameLength}
                  value={ownerName}
                  onChange={e => setOwnerName(e.target.value)}
                  placeholder="Optional"
                />
              </label>
              <p className="topten-privacy-note">
                Friends see the title, these {modalEntries.length} items, and your name if you add one. Nothing else. The link works for 7 days, for up to 20 friends. Edits you make later won&apos;t change this Rank-Off.
              </p>
              {error && <p className="skill-name-error" role="alert">{error}</p>}
              <div className="skill-name-actions">
                <button type="button" className="btn-ghost" onClick={() => setModalNote(null)}>Cancel</button>
                <button type="button" className="btn-primary-soft" disabled={busy} onClick={() => void createChallenge(modalNote, modalEntries)}>
                  {busy ? 'Making link…' : 'Create link'}
                </button>
              </div>
            </>
          )}
        </div>
      </div>
    )}
  </>;
}
