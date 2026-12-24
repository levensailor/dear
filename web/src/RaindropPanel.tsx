import { useEffect, useState, type FormEvent } from 'react';
import { RaindropClient } from './raindrop.ts';
import { raindropToken, saveRaindropToken, subscribeRaindropToken } from './raindropToken.ts';

const createURL = 'https://app.raindrop.io/settings/integrations';

/** Paste a Raindrop Test token once; after that a compact pill updates or revokes it, like the GitHub token. */
export function RaindropTokenForm({ onSaved }: { onSaved?: () => void }) {
  const [draft, setDraft] = useState('');
  const [saved, setSaved] = useState(() => !!raindropToken());
  const [editing, setEditing] = useState(false);
  const [account, setAccount] = useState('');
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  useEffect(() => subscribeRaindropToken(() => setSaved(!!raindropToken())), []);

  async function onSubmit(event: FormEvent) {
    event.preventDefault();
    const token = draft.trim();
    if (!token) return;
    setBusy(true);
    setMessage('');
    try {
      const name = await new RaindropClient(token).user();
      saveRaindropToken(token);
      setDraft('');
      setSaved(true);
      setAccount(name);
      setEditing(false);
      onSaved?.();
    } catch (error) {
      setMessage(error instanceof Error ? error.message : 'Raindrop rejected the token.');
    } finally {
      setBusy(false);
    }
  }

  function revoke() {
    saveRaindropToken('');
    setDraft('');
    setAccount('');
    setEditing(false);
    setMessage('');
  }

  if (saved && !editing) {
    return <div className="host-token host-token-active">
      <button type="button" className="host-token-pill" onClick={() => { setEditing(true); setMessage(''); }}>
        <span className="host-token-live">{`Raindrop token active${account ? ` · ${account}` : ''}`}</span>
      </button>
    </div>;
  }

  return <form className={saved ? 'host-token host-token-edit' : 'host-token'} onSubmit={event => void onSubmit(event)}>
    {!saved && <label>
      <span>Raindrop token</span>
      <input type="password" aria-label="Raindrop token" autoComplete="off" spellCheck={false} value={draft} placeholder="Test token" onChange={event => setDraft(event.target.value)} />
    </label>}
    {saved && <input type="password" aria-label="Raindrop token" autoComplete="off" spellCheck={false} value={draft} placeholder="New test token" onChange={event => setDraft(event.target.value)} />}
    <span className="host-token-actions">
      <button type="submit" disabled={busy || !draft.trim()}>{busy ? 'Checking…' : 'Save token'}</button>
      {saved
        ? <>
          <button type="button" onClick={revoke}>Revoke</button>
          <button type="button" onClick={() => { setEditing(false); setDraft(''); setMessage(''); }}>Cancel</button>
        </>
        : <a href={createURL} target="_blank" rel="noreferrer">Create on Raindrop</a>}
    </span>
    {message && <p className="host-token-status">{message}</p>}
  </form>;
}

/** Asks before Dear moves several bookmarks to Raindrop's Trash at once. */
export function RaindropDeletes({ titles, onDelete, onKeep }: { titles: string[]; onDelete: () => void; onKeep: () => void }) {
  return <div className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby="raindrop-deletes-title" onKeyDown={event => { if (event.key === 'Escape') onKeep(); }}>
    <div className="skill-name-card">
      <h2 id="raindrop-deletes-title">Delete {titles.length} bookmarks in Raindrop?</h2>
      <p>These notes went to the Trash in Dear. Deleting moves the bookmarks to Raindrop’s Trash. Keeping leaves them in Raindrop and stops syncing these notes.</p>
      <p>{titles.slice(0, 5).join(', ')}{titles.length > 5 ? `, and ${titles.length - 5} more` : ''}</p>
      <div className="skill-name-actions">
        <button type="button" className="btn-ghost" autoFocus onClick={onKeep}>Keep in Raindrop</button>
        <button type="button" className="btn-primary-soft" onClick={onDelete}>Delete in Raindrop</button>
      </div>
    </div>
  </div>;
}
