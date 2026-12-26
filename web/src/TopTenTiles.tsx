import { useEffect, useRef, useState, type KeyboardEvent } from 'react';
import type { Note } from './library.ts';
import { topTenEntries, topTenHeading } from './topten.ts';
import {
  cleanDisplayName,
  computeTasteMatch,
  detectDuplicateTopTenItems,
  fetchTopTenOwnerResponses,
  groupMembers,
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
import { GroupConsensusCard, TasteMatchCard } from './TopTenSocialPage.tsx';
import { TopTenPairwiseDialog } from './TopTenPairwise.tsx';
import { moveTopTenSlot } from './toptenPairwise.ts';

const ACTIVE_KEY = 'dear-topten-active-challenges';
const HISTORY_KEY = 'dear-topten-history';
const OWNER_NAME_KEY = 'dear-topten-owner-name';

function loadHistoryMap(): Record<string, ChallengeSummary[]> {
  const map: Record<string, ChallengeSummary[]> = {};
  try {
    const rawHistory = localStorage.getItem(HISTORY_KEY);
    if (rawHistory) {
      const parsed = JSON.parse(rawHistory) as Record<string, ChallengeSummary[]>;
      for (const [listID, list] of Object.entries(parsed)) {
        if (Array.isArray(list)) map[listID] = list;
      }
    }
  } catch { /* ignore */ }
  // Migrate any legacy single-entry active challenges without losing guess_mine records.
  try {
    const rawActive = localStorage.getItem(ACTIVE_KEY);
    if (rawActive) {
      const parsed = JSON.parse(rawActive) as Record<string, ChallengeSummary>;
      for (const [listID, summary] of Object.entries(parsed)) {
        if (!summary || !summary.token) continue;
        const list = map[listID] ?? [];
        if (!list.some(item => item.token === summary.token)) {
          list.unshift(summary);
          map[listID] = list;
        }
      }
    }
  } catch { /* ignore */ }
  return map;
}

function saveHistoryMap(map: Record<string, ChallengeSummary[]>) {
  try {
    localStorage.setItem(HISTORY_KEY, JSON.stringify(map));
  } catch { /* ignore */ }
}

function isChallengeActive(c: ChallengeSummary, now = Date.now()): boolean {
  return !c.revoked && c.expires > now;
}

function formatSubmittedTime(ms: number): string {
  if (!ms) return '';
  try {
    return new Date(ms).toLocaleString(undefined, { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' });
  } catch {
    return '';
  }
}

/** One ranked slot, edited in place. It saves when it loses focus; Enter moves to the next slot and Escape puts the text back. */
function TopTenSlot({ rank, value, heading, disabled, onSave, onDragStart, onDrop }: { rank: number; value: string; heading: string; disabled: boolean; onSave: (value: string) => void; onDragStart: () => void; onDrop: () => void }) {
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
  return <li
    className="topten-slot"
    onDragOver={event => { if (!disabled) { event.preventDefault(); event.dataTransfer.dropEffect = 'move'; } }}
    onDrop={event => { event.preventDefault(); if (!disabled) onDrop(); }}
  >
    <span
      className="topten-rank"
      draggable={!disabled}
      aria-hidden="true"
      title="Drag to reorder"
      onDragStart={event => {
        if (disabled) return;
        event.dataTransfer.setData('text/plain', String(rank));
        event.dataTransfer.effectAllowed = 'move';
        onDragStart();
      }}
    >{rank}</span>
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

export function TopTenTiles({ notes, watch, onSlot, onReorder, onAdd, onRemove, publicDB }: {
  notes: Note[];
  watch: { current: (ids: string[]) => void };
  onSlot: (note: Note, slot: number, value: string) => void;
  onReorder: (note: Note, entries: string[]) => void;
  onAdd: () => void;
  onRemove: (note: Note) => void;
  publicDB?: PublicCKDB | null;
}) {
  useEffect(() => { watch.current(notes.map(note => note.id)); }, [notes, watch]);
  const [historyMap, setHistoryMap] = useState<Record<string, ChallengeSummary[]>>(() => loadHistoryMap());
  const [modalNote, setModalNote] = useState<Note | null>(null);
  const [modalView, setModalView] = useState<'create' | 'history'>('create');
  const [createMode, setCreateMode] = useState<TopTenChallengeMode>('rank_yours');
  const [ownerName, setOwnerName] = useState(() => {
    try { return localStorage.getItem(OWNER_NAME_KEY) ?? ''; } catch { return ''; }
  });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState('');
  const [copiedToken, setCopiedToken] = useState<string | null>(null);
  const [responsesByToken, setResponsesByToken] = useState<Record<string, ChallengeResponseRecord[]>>({});
  const [selectedTasteMatch, setSelectedTasteMatch] = useState<{ challenge: ChallengeSummary; response: ChallengeResponseRecord } | null>(null);
  const [pairwiseNote, setPairwiseNote] = useState<Note | null>(null);
  const dragFrom = useRef<number | null>(null);

  const ordered = [...notes].sort((a, b) => a.title.localeCompare(b.title));

  const loadResponsesForList = (challenges: ChallengeSummary[]) => {
    for (const challenge of challenges) {
      if (!challenge.ownerKey) continue;
      void fetchTopTenOwnerResponses(challenge.token, challenge.ownerKey)
        .then(result => {
          if (result.state === 'ready') setResponsesByToken(prev => ({ ...prev, [challenge.token]: result.responses }));
        })
        .catch(() => { /* ignore */ });
    }
  };

  const openStartRankOff = (note: Note, mode: TopTenChallengeMode = 'rank_yours') => {
    setModalNote(note);
    setModalView('create');
    setCreateMode(mode);
    setError('');
    setCopiedToken(null);
    setSelectedTasteMatch(null);
  };

  const openHistory = (note: Note) => {
    setModalNote(note);
    setModalView('history');
    setError('');
    setCopiedToken(null);
    setSelectedTasteMatch(null);
    loadResponsesForList(historyMap[note.id] ?? []);
  };

  const createChallenge = async (note: Note, filled: string[], mode: TopTenChallengeMode) => {
    if (!publicDB) {
      setError(mode === 'group' ? 'Sign in to iCloud to start a group list.' : 'Sign in to iCloud to send a Rank-Off.');
      return;
    }
    const items = mode === 'group' && filled.length < topTenMinItems ? [] : filled;
    if (typeof navigator !== 'undefined' && !navigator.onLine) {
      setError("You're offline. Try again when you're connected.");
      return;
    }
    setBusy(true);
    setError('');
    try {
      const cleanName = cleanDisplayName(ownerName).slice(0, topTenMaxNameLength);
      try { localStorage.setItem(OWNER_NAME_KEY, cleanName); } catch { /* ignore */ }
      const { token, url, expires, ownerKey } = await publishTopTenChallenge(publicDB, {
        listID: note.id,
        title: note.title,
        items,
        mode,
        ownerName: cleanName,
      });
      const summary: ChallengeSummary = {
        token,
        listID: note.id,
        title: note.title.replace(/^top 10\b\s*/i, '').trim() || note.title,
        items,
        mode,
        ownerName: cleanName,
        created: Date.now(),
        expires,
        revoked: false,
        ownerKey,
      };
      const existing = historyMap[note.id] ?? [];
      const next = { ...historyMap, [note.id]: [summary, ...existing] };
      setHistoryMap(next);
      saveHistoryMap(next);
      setModalView('history');
      const invite = `${shareInviteText(summary.title, undefined, mode)}\n${url}`;
      if (typeof navigator !== 'undefined' && navigator.share) {
        try { await navigator.share({ text: invite, url }); } catch { /* cancelled */ }
      } else if (typeof navigator !== 'undefined' && navigator.clipboard) {
        try {
          await navigator.clipboard.writeText(invite);
          setCopiedToken(token);
          window.setTimeout(() => setCopiedToken(null), 1800);
        } catch { /* ignore */ }
      }
    } catch {
      setError("Couldn't create link. Try again.");
    } finally {
      setBusy(false);
    }
  };

  const revokeChallenge = async (note: Note, challenge: ChallengeSummary) => {
    if (!publicDB) return;
    setBusy(true);
    setError('');
    try {
      await revokeTopTenChallenge(publicDB, challenge.token);
      const updated = (historyMap[note.id] ?? []).map(c =>
        c.token === challenge.token ? { ...c, revoked: true } : c,
      );
      const next = { ...historyMap, [note.id]: updated };
      setHistoryMap(next);
      saveHistoryMap(next);
      if (selectedTasteMatch?.challenge.token === challenge.token) setSelectedTasteMatch(null);
    } catch {
      setError("Couldn't end this Rank-Off. Try again.");
    } finally {
      setBusy(false);
    }
  };

  const modalEntries = modalNote ? topTenEntries(modalNote.partial ? '' : modalNote.body).filter(Boolean) : [];
  const modalDup = detectDuplicateTopTenItems(modalEntries);
  const modalHistory = modalNote ? (historyMap[modalNote.id] ?? []) : [];
  const activeChallenges = modalHistory.filter(c => isChallengeActive(c));
  const pastChallenges = modalHistory.filter(c => !isChallengeActive(c));

  const renderChallengeCard = (note: Note, challenge: ChallengeSummary, active: boolean) => {
    const responses = responsesByToken[challenge.token] ?? [];
    const statusLabel = active ? 'Active' : challenge.revoked ? 'Revoked' : 'Expired';
    const isGroup = challenge.mode === 'group';
    return (
      <li key={challenge.token} className="topten-history-item">
        <div className="topten-response-head">
          <strong>{challenge.title}</strong>
          <span className="topten-status-badge">
            {statusLabel}{challenge.mode === 'guess_mine' ? ' · Legacy (Guess mode)' : isGroup ? ' · Group list' : ''}
          </span>
        </div>
        {isGroup && (
          <GroupConsensusCard
            topic={challenge.title}
            members={groupMembers(challenge.ownerName, challenge.items, responses)}
            selfOrder={challenge.items.length >= topTenMinItems ? challenge.items : undefined}
          />
        )}
        <p className="topten-modal-sub">
          {!challenge.ownerKey
            ? 'Responses for this older Rank-Off are no longer available.'
            : responses.length === 0 ? 'No responses yet.' : `${responses.length} ${responses.length === 1 ? 'response' : 'responses'}`}
        </p>
        {active && (
          <div className="topten-modal-actions-row">
            <button
              type="button"
              className="btn-primary-soft"
              onClick={async () => {
                const url = topTenChallengeURL(challenge.token);
                try {
                  await navigator.clipboard.writeText(`${shareInviteText(challenge.title, undefined, challenge.mode)}\n${url}`);
                  setCopiedToken(challenge.token);
                  window.setTimeout(() => setCopiedToken(null), 1600);
                } catch { /* ignore */ }
              }}
            >
              {copiedToken === challenge.token ? 'Link copied' : 'Copy link'}
            </button>
            <button type="button" className="btn-ghost" disabled={busy} onClick={() => void revokeChallenge(note, challenge)}>
              {isGroup ? 'End group list' : 'End Rank-Off'}
            </button>
          </div>
        )}
        {responses.length > 0 && (
          <ul className="topten-responses-list">
            {responses.map(resp => {
              const tm = challenge.items.length > 0 ? computeTasteMatch(challenge.items, resp.order, 0.9) : null;
              return (
                <li key={resp.id} className="topten-response-item">
                  <div className="topten-response-head">
                    <strong>{resp.displayName}</strong>
                    {tm && <span>{tm.percent}% Taste Match</span>}
                  </div>
                  {resp.created > 0 && <p className="topten-modal-sub">{formatSubmittedTime(resp.created)}</p>}
                  <ol className="topten-compare-list">
                    {resp.order.map((item, i) => (
                      <li key={i}>
                        <span className="topten-order-rank">{i + 1}</span>
                        <span>{item}</span>
                      </li>
                    ))}
                  </ol>
                  {tm && (
                    <button
                      type="button"
                      className="btn-ghost"
                      onClick={() => setSelectedTasteMatch({ challenge, response: resp })}
                    >
                      Taste Match details
                    </button>
                  )}
                </li>
              );
            })}
          </ul>
        )}
      </li>
    );
  };

  return <>
    <div className="account-grid toptens">
      {ordered.map(note => {
        const heading = topTenHeading(note.title);
        const entries = topTenEntries(note.partial ? '' : note.body);
        const listHistory = historyMap[note.id] ?? [];
        const hasLive = listHistory.some(c => isChallengeActive(c));
        return <section className="account-tile topten-tile" key={note.id} aria-label={heading}>
          <div className="account-corner">
            <button type="button" className="account-remove" aria-label={`Remove ${heading}`} onClick={() => onRemove(note)}>×</button>
          </div>
          <div className="account-body">
            <h3>{heading}</h3>
            <ol className="topten-list">
              {entries.map((entry, at) => <TopTenSlot
                key={at}
                rank={at + 1}
                value={entry}
                heading={heading}
                disabled={!!note.partial}
                onSave={value => onSlot(note, at, value)}
                onDragStart={() => { dragFrom.current = at; }}
                onDrop={() => {
                  const from = dragFrom.current;
                  dragFrom.current = null;
                  if (from === null || from === at) return;
                  onReorder(note, moveTopTenSlot(entries, from, at));
                }}
              />)}
            </ol>
            <div className="topten-tile-footer">
              <button
                type="button"
                className="btn-ghost topten-rankoff-btn"
                disabled={!!note.partial}
                aria-label={`This or that for ${heading}`}
                onClick={() => setPairwiseNote(note)}
              >
                This or that
              </button>
              <button
                type="button"
                className="btn-ghost topten-rankoff-btn"
                disabled={!!note.partial}
                aria-label={`Rank-Off for ${heading}`}
                onClick={() => openStartRankOff(note)}
              >
                ⇅ Rank-Off
              </button>
              <button
                type="button"
                className="btn-ghost topten-rankoff-btn"
                disabled={!!note.partial}
                aria-label={`Group list for ${heading}`}
                onClick={() => openStartRankOff(note, 'group')}
              >
                Group list
              </button>
              <button
                type="button"
                className="btn-ghost topten-rankoff-btn"
                disabled={!!note.partial}
                aria-label={`Rank Offs for ${heading}`}
                onClick={() => openHistory(note)}
              >
                Rank Offs{hasLive ? ' •' : ''}
              </button>
            </div>
          </div>
        </section>;
      })}
      <button type="button" className="account-add" aria-label="New Top 10 list" onClick={onAdd}>+</button>
    </div>

    {pairwiseNote && (
      <TopTenPairwiseDialog
        topic={pairwiseNote.title}
        entries={topTenEntries(pairwiseNote.partial ? '' : pairwiseNote.body)}
        onSave={entries => onReorder(pairwiseNote, entries)}
        onClose={() => setPairwiseNote(null)}
      />
    )}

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
          {modalView === 'history' ? (
            <>
              <h2 id="topten-rankoff-title">Rank Offs · {topTenHeading(modalNote.title)}</h2>
              {modalHistory.length === 0 ? (
                <p className="topten-modal-sub">No Rank Offs yet for this topic.</p>
              ) : (
                <>
                  {activeChallenges.length > 0 && (
                    <section>
                      <h3>Current</h3>
                      <ul className="topten-responses-list">
                        {activeChallenges.map(c => renderChallengeCard(modalNote, c, true))}
                      </ul>
                    </section>
                  )}
                  {pastChallenges.length > 0 && (
                    <section>
                      <h3>Past</h3>
                      <ul className="topten-responses-list">
                        {pastChallenges.map(c => renderChallengeCard(modalNote, c, false))}
                      </ul>
                    </section>
                  )}
                </>
              )}
              {selectedTasteMatch && (
                <TasteMatchCard
                  topic={selectedTasteMatch.challenge.title}
                  ownerItems={selectedTasteMatch.challenge.items}
                  friendItems={selectedTasteMatch.response.order}
                  pairLabel={`You & ${selectedTasteMatch.response.displayName}`}
                  friendName={selectedTasteMatch.response.displayName}
                />
              )}
              {error && <p className="skill-name-error" role="alert">{error}</p>}
              <div className="skill-name-actions">
                <button type="button" className="btn-primary-soft" onClick={() => openStartRankOff(modalNote)}>New Rank-Off</button>
                <button type="button" className="btn-ghost" onClick={() => setModalNote(null)}>Close</button>
              </div>
            </>
          ) : createMode === 'group' && !(modalEntries.length >= topTenMinItems && modalDup) ? (
            <>
              <h2 id="topten-rankoff-title">Start a group list</h2>
              <p className="topten-modal-sub">
                Everyone adds their own Top 10 through the link. Dear ranks the group&apos;s consensus: #1 is worth 10 points, #10 is worth 1.
              </p>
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
                {modalEntries.length >= topTenMinItems
                  ? 'Your list counts as one vote.'
                  : `Your list isn't included until you rank at least ${topTenMinItems}.`}{' '}
                Everyone who adds a list can see the others. The link works for 7 days, for up to 20 people.
              </p>
              {error && <p className="skill-name-error" role="alert">{error}</p>}
              <div className="skill-name-actions">
                <button type="button" className="btn-ghost" onClick={() => setModalNote(null)}>Cancel</button>
                <button type="button" className="btn-primary-soft" disabled={busy} onClick={() => void createChallenge(modalNote, modalEntries, 'group')}>
                  {busy ? 'Making link…' : 'Create link'}
                </button>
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
              <h2 id="topten-rankoff-title">{createMode === 'group' ? 'Start a group list' : 'Start a Rank-Off'}</h2>
              <p role="alert">Two slots look the same: <em>{modalDup[0]}</em> and <em>{modalDup[1]}</em>. Change one to start.</p>
              <div className="skill-name-actions">
                <button type="button" className="btn-primary-soft" onClick={() => setModalNote(null)}>Back to list</button>
              </div>
            </>
          ) : (
            <>
              <h2 id="topten-rankoff-title">Start a Rank-Off</h2>
              <p className="topten-modal-sub">
                Friends see only the topic title first, build their own Top 10, and then see your list and Taste Match.
              </p>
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
                Your list stays hidden until a friend submits theirs. Everyone who submits to this Rank-Off can see each other&apos;s lists. The link works for 7 days, for up to 20 friends.
              </p>
              {error && <p className="skill-name-error" role="alert">{error}</p>}
              <div className="skill-name-actions">
                <button type="button" className="btn-ghost" onClick={() => setModalNote(null)}>Cancel</button>
                <button type="button" className="btn-primary-soft" disabled={busy} onClick={() => void createChallenge(modalNote, modalEntries, 'rank_yours')}>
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
