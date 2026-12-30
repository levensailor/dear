import { useEffect, useState } from 'react';
import { aiProviders, saveAIKey, savedAIKey, subscribeAICredentials, type AIProvider } from './aiCredentials.ts';

const titles: Record<AIProvider, string> = {
  anthropic: 'Anthropic',
  openai: 'OpenAI',
  google: 'Google',
  xai: 'xAI',
  cursor: 'Cursor',
};

const hints: Record<AIProvider, string> = {
  anthropic: 'Paste a Claude Console API key. Claude.ai sign-in stays in Claude Code on the Mac.',
  openai: 'Paste an OpenAI API key. ChatGPT plan sign-in is not available in Dear yet.',
  google: 'Paste a Gemini API key from AI Studio.',
  xai: 'Paste a Grok API key from the Grok console.',
  cursor: 'Paste a Cursor user API key from the Cursor dashboard.',
};

export function AIProvidersPanel() {
  const [tick, setTick] = useState(0);
  const [editing, setEditing] = useState<AIProvider | null>(null);
  const [draft, setDraft] = useState('');
  const [note, setNote] = useState('');
  useEffect(() => subscribeAICredentials(() => setTick(value => value + 1)), []);

  return <div className="statement-block" id="ai-providers">
    <strong>AI providers</strong>
    <p className="semantic-meta">Optimize uses a saved key. Keys stay out of notes and sync through your private iCloud database. Command-line sign-in runs on the Mac.</p>
    {aiProviders.map(provider => {
      const saved = savedAIKey(provider);
      const open = !saved || editing === provider;
      return <div key={`${provider}-${tick}`} className="ai-provider-row">
        <span>{titles[provider]} · {saved ? 'Key saved' : 'Not connected'}</span>
        {open ? <>
          <input aria-label={`${titles[provider]} token`} type="password" value={editing === provider || !saved ? draft : ''} placeholder="Paste token" onChange={event => { setEditing(provider); setDraft(event.target.value); }} />
          <button type="button" className="btn-subtle" disabled={!draft.trim()} onClick={() => {
            try {
              saveAIKey(provider, draft);
              setDraft('');
              setEditing(null);
              setNote(`Saved the ${titles[provider]} key.`);
            } catch (error) {
              setNote(error instanceof Error ? error.message : 'Could not save that key.');
            }
          }}>Save</button>
        </> : <>
          <button type="button" className="btn-subtle" onClick={() => { setEditing(provider); setDraft(''); }}>Update</button>
          <button type="button" className="btn-subtle" onClick={() => { saveAIKey(provider, ''); setNote(`Revoked the ${titles[provider]} key.`); }}>Revoke</button>
        </>}
        <p className="semantic-meta">{hints[provider]}</p>
      </div>;
    })}
    {note && <p role="status">{note}</p>}
  </div>;
}
