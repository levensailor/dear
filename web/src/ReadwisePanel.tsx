import { useEffect, useState, type FormEvent } from 'react';
import { hasHostToken, saveHostToken, subscribeHostTokens } from './hostTokens.ts';
import { checkReadwiseToken, readwiseTokenURL } from './readwise.ts';

/** The Readwise folder's header: the token form, then a compact control with Update and Revoke once it is saved. */
export function ReadwisePanel({ running, message, onSync }: { running: boolean; message: string; onSync: () => void }) {
  const [saved, setSaved] = useState(() => hasHostToken('readwise'));
  const [editing, setEditing] = useState(false);
  const [draft, setDraft] = useState('');
  const [error, setError] = useState('');
  const [busy, setBusy] = useState(false);
  useEffect(() => subscribeHostTokens(() => setSaved(hasHostToken('readwise'))), []);

  async function onSubmit(event: FormEvent) {
    event.preventDefault();
    const token = draft.trim();
    if (!token) return;
    setBusy(true);
    setError('');
    try {
      await checkReadwiseToken(token);
      saveHostToken('readwise', token);
      setDraft('');
      setSaved(true);
      setEditing(false);
    } catch (failure) {
      setError(failure instanceof Error ? failure.message : 'Readwise rejected the token.');
    } finally {
      setBusy(false);
    }
  }

  function revoke() {
    saveHostToken('readwise', '');
    setDraft('');
    setEditing(false);
    setError('');
  }

  return <div className="host-tokens readwise-panel">
    {saved && !editing
      ? <div className="host-token host-token-active">
        <button type="button" className="host-token-pill" onClick={() => { setEditing(true); setError(''); }}>
          <span className="host-token-live">Readwise token active</span>
        </button>
      </div>
      : <form className={saved ? 'host-token host-token-edit' : 'host-token'} onSubmit={event => void onSubmit(event)}>
        {!saved && <label>
          <span>Readwise token</span>
          <input type="password" aria-label="Readwise token" autoComplete="off" spellCheck={false} value={draft} placeholder="Access token" onChange={event => setDraft(event.target.value)} />
        </label>}
        {saved && <input type="password" aria-label="Readwise token" autoComplete="off" spellCheck={false} value={draft} placeholder="New access token" onChange={event => setDraft(event.target.value)} />}
        <span className="host-token-actions">
          <button type="submit" disabled={busy || !draft.trim()}>{busy ? 'Checking…' : saved ? 'Update' : 'Save token'}</button>
          {saved
            ? <>
              <button type="button" onClick={revoke}>Revoke</button>
              <button type="button" onClick={() => { setEditing(false); setDraft(''); setError(''); }}>Cancel</button>
            </>
            : <a href={readwiseTokenURL} target="_blank" rel="noreferrer">Get a token from Readwise</a>}
        </span>
        {error && <p className="host-token-status" role="alert">{error}</p>}
      </form>}
    {saved && <button type="button" className="btn-ghost repo-chooser-open" onClick={onSync} disabled={running}>{running ? 'Syncing…' : 'Sync'}</button>}
    {message && <p className="host-token-status" role="status">{message}</p>}
  </div>;
}
