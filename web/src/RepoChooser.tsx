// "Choose Repositories and Options…" for a GitHub or GitLab folder, the same options as the Mac and iPhone sheet.

import { useEffect, useState } from 'react';
import type { RemoteProject } from './hostProjects.ts';
import { draftFrom, eligibleProjects, type Ownership, type SelectionDraft, type SelectionEntry } from './repoSelection.ts';

const ownershipTitles: [Ownership, string][] = [['all', 'All'], ['personal', 'Personal'], ['team', 'Team and group']];

function subtitle(project: RemoteProject): string {
  return [project.fullName, project.fork ? 'fork' : '', project.archived ? 'archived' : ''].filter(Boolean).join(' · ');
}

export function RepoChooser({ host, base, projects, account, error, saving, onCancel, onSave }: {
  host: 'github' | 'gitlab';
  base?: SelectionEntry;
  projects?: RemoteProject[];
  account: string;
  error: string;
  saving: boolean;
  onCancel: () => void;
  onSave: (draft: SelectionDraft) => void;
}) {
  const [draft, setDraft] = useState<SelectionDraft | undefined>(() => projects ? draftFrom(base, projects) : undefined);
  const [query, setQuery] = useState('');
  useEffect(() => { if (projects) setDraft(draftFrom(base, projects)); }, [projects, base]);
  const change = (next: Partial<SelectionDraft>) => setDraft(current => current ? { ...current, ...next } : current);
  const eligible = draft && projects ? eligibleProjects(projects, draft, account) : [];
  const needle = query.trim().toLowerCase();
  const shown = needle ? eligible.filter(project => project.fullName.toLowerCase().includes(needle) || project.name.toLowerCase().includes(needle)) : eligible;
  const chosenCount = draft ? eligible.filter(project => draft.chosen.has(project.id)).length : 0;
  const choose = (ids: string[], on: boolean) => setDraft(current => {
    if (!current) return current;
    const chosen = new Set(current.chosen);
    for (const id of ids) { if (on) chosen.add(id); else chosen.delete(id); }
    return { ...current, chosen };
  });
  const noun = host === 'gitlab' ? 'projects' : 'repositories';
  return <form className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby="repo-chooser-title" onSubmit={event => { event.preventDefault(); if (draft) onSave(draft); }} onKeyDown={event => { if (event.key === 'Escape') onCancel(); }} onClick={event => { if (event.target === event.currentTarget) onCancel(); }}>
    <div className="skill-name-card integration-card repo-chooser">
      <h2 id="repo-chooser-title">Choose {noun}</h2>
      <fieldset className="repo-chooser-show" disabled={!draft || saving}>
        <legend>Show</legend>
        <div className="repo-ownership" role="radiogroup" aria-label="Projects">
          {ownershipTitles.map(([value, title]) => <label key={value}>
            <input type="radio" name="repo-ownership" value={value} checked={(draft?.ownership ?? 'all') === value} onChange={() => change({ ownership: value })} />{title}
          </label>)}
        </div>
        <label className="account-autopay"><input type="checkbox" checked={draft?.includeForks ?? true} onChange={event => change({ includeForks: event.target.checked })} />Include forks</label>
        <label className="account-autopay"><input type="checkbox" checked={draft?.includeArchived ?? true} onChange={event => change({ includeArchived: event.target.checked })} />Include archived</label>
        <label className="account-autopay"><input type="checkbox" checked={draft?.autoInclude ?? true} onChange={event => change({ autoInclude: event.target.checked })} />Add new repositories automatically</label>
      </fieldset>
      {error && <p className="skill-name-error" role="alert">{error}</p>}
      {!projects && !error && <p role="status">Loading {noun}…</p>}
      {draft && projects && <>
        <div className="repo-chooser-filter">
          <input type="search" aria-label={`Filter ${noun}`} placeholder={`Filter ${noun}`} value={query} onChange={event => setQuery(event.target.value)} />
          <button type="button" className="btn-ghost" onClick={() => choose(shown.map(project => project.id), true)}>All</button>
          <button type="button" className="btn-ghost" onClick={() => choose(shown.map(project => project.id), false)}>None</button>
        </div>
        <p className="repo-chooser-count">{chosenCount} of {eligible.length} chosen</p>
        <div className="repo-chooser-list">
          {shown.map(project => <label key={project.id} className="repo-chooser-row">
            <input type="checkbox" checked={draft.chosen.has(project.id)} onChange={event => choose([project.id], event.target.checked)} />
            <span><strong>{project.name}</strong><small>{subtitle(project)}</small></span>
          </label>)}
        </div>
      </>}
      <p className="repo-chooser-note">Repositories you uncheck, or that the options above hide, move their notes to the Trash. Checking one again brings its note back.</p>
      <div className="skill-name-actions">
        <button type="button" className="btn-ghost" onClick={onCancel}>Cancel</button>
        <button type="submit" className="btn-primary-soft" disabled={!draft || !projects || saving}>{saving ? 'Saving…' : 'Save'}</button>
      </div>
    </div>
  </form>;
}
