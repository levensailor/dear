import { useEffect, useState } from 'react';
import Markdown from 'react-markdown';
import remarkGfm from 'remark-gfm';
import type { Note, RepoStamp } from './library.ts';
import { repoFromNote } from './library.ts';

export type RepoMeta = {
  description: string;
  language: string;
  stars: number;
  forks: number;
  visibility: string;
  homepage: string;
  htmlURL: string;
};

const languageColors: Record<string, string> = {
  Python: '#3572A5', Swift: '#F05138', TypeScript: '#3178C6', JavaScript: '#F1E05A', Go: '#00ADD8',
  Rust: '#DEA584', Ruby: '#701516', Java: '#B07219', Kotlin: '#A97BFF', C: '#555555', 'C++': '#F34B7D',
  'C#': '#178600', PHP: '#4F5D95', HTML: '#E34C26', CSS: '#563D7C', Shell: '#89E051', Dart: '#00B4AB',
};

const metaCache = new Map<string, Promise<RepoMeta | null>>();

function parseMeta(value: unknown): RepoMeta | null {
  if (!value || typeof value !== 'object') return null;
  const row = value as Record<string, unknown>;
  if (typeof row.full_name !== 'string' || !row.full_name.includes('/')) return null;
  const visibility = typeof row.visibility === 'string' ? row.visibility : row.private === true ? 'private' : 'public';
  return {
    description: typeof row.description === 'string' ? row.description : '',
    language: typeof row.language === 'string' ? row.language : '',
    stars: typeof row.stargazers_count === 'number' ? row.stargazers_count : 0,
    forks: typeof row.forks_count === 'number' ? row.forks_count : 0,
    visibility,
    homepage: typeof row.homepage === 'string' ? row.homepage.trim() : '',
    htmlURL: typeof row.html_url === 'string' ? row.html_url : '',
  };
}

export function loadRepoMeta(fullName: string): Promise<RepoMeta | null> {
  const cached = metaCache.get(fullName);
  if (cached) return cached;
  const pending = fetch(`https://api.github.com/repos/${fullName}`, { headers: { Accept: 'application/vnd.github+json' } })
    .then(async response => response.ok ? parseMeta(await response.json()) : null)
    .catch(() => null);
  metaCache.set(fullName, pending);
  return pending;
}

function useRepoMeta(fullName: string) {
  const [meta, setMeta] = useState<RepoMeta | null>(null);
  useEffect(() => {
    if (!fullName) return;
    let stop = false;
    void loadRepoMeta(fullName).then(value => { if (!stop) setMeta(value); });
    return () => { stop = true; };
  }, [fullName]);
  return meta;
}

function label(visibility: string) {
  return visibility ? visibility.charAt(0).toUpperCase() + visibility.slice(1) : '';
}

export function RepoCards({ notes, selected, picked, onOpen, onTrash, watch }: {
  notes: Note[];
  selected: string;
  picked: readonly string[];
  onOpen: (id: string, event: { shiftKey: boolean; metaKey: boolean; ctrlKey: boolean }) => void;
  onTrash: (id: string) => void;
  watch: { current: (ids: string[]) => void };
}) {
  const [menu, setMenu] = useState<string | null>(null);
  useEffect(() => { watch.current(notes.map(note => note.id)); }, [notes, watch]);
  useEffect(() => {
    if (!menu) return;
    const close = () => setMenu(null);
    window.addEventListener('click', close);
    return () => window.removeEventListener('click', close);
  }, [menu]);
  return <div className="repo-list">{notes.map(note => {
    const stamp = repoFromNote(note.title, note.body);
    return <RepoCard key={note.id} note={note} stamp={stamp} selected={selected === note.id} picked={picked.includes(note.id)} menu={menu === note.id} onOpen={event => onOpen(note.id, event)} onTrash={() => onTrash(note.id)} onMenu={event => { event.stopPropagation(); setMenu(menu === note.id ? null : note.id); }} />;
  })}</div>;
}

function RepoCard({ note, stamp, selected, picked, menu, onOpen, onTrash, onMenu }: {
  note: Note;
  stamp: RepoStamp;
  selected: boolean;
  picked: boolean;
  menu: boolean;
  onOpen: (event: { shiftKey: boolean; metaKey: boolean; ctrlKey: boolean }) => void;
  onTrash: () => void;
  onMenu: (event: { stopPropagation: () => void }) => void;
}) {
  const meta = useRepoMeta(stamp.fullName);
  const title = stamp.name || note.title;
  const detail = meta?.description || stamp.detail;
  const language = meta?.language || stamp.language || '';
  const stars = meta?.stars ?? stamp.stars;
  const forks = meta?.forks ?? stamp.forks;
  const visibility = meta?.visibility || stamp.visibility || '';
  const url = meta?.htmlURL || stamp.url;
  return <div className="repo-card" aria-current={selected ? 'true' : undefined} aria-selected={picked} aria-busy={note.partial || undefined}>
    <button type="button" className="repo-card-main" onClick={event => onOpen(event)}>
      <span className="repo-card-name"><RepoIcon />{title}</span>
      {detail && <span className="repo-card-detail">{detail}</span>}
      <span className="repo-card-stats">
        {language && <span><i className="repo-lang" style={{ background: languageColors[language] ?? '#8B949E' }} />{language}</span>}
        {stars !== undefined && <span><StarIcon />{stars}</span>}
        {forks !== undefined && <span><ForkIcon />{forks}</span>}
      </span>
    </button>
    <div className="repo-card-tools">
      {visibility && <span className="repo-pill">{label(visibility)}</span>}
      <button type="button" className="repo-more" aria-label={`Actions for ${title}`} aria-expanded={menu} onClick={event => onMenu(event)}>···</button>
      {menu && <div className="repo-menu" role="menu" onClick={event => event.stopPropagation()}>
        {url && <a role="menuitem" href={url} target="_blank" rel="noreferrer">Open on GitHub</a>}
        <button type="button" role="menuitem" onClick={onTrash}>Move to Trash</button>
      </div>}
    </div>
  </div>;
}

type RepoFile = { name: string; path: string; directory: boolean; url: string };
type RepoPage = {
  homepage: string;
  htmlURL: string;
  branches: number;
  tags: number;
  releaseName: string;
  releaseDate: string;
  releaseURL: string;
  readme: string;
  files: RepoFile[];
  missing: boolean;
};

function parseFiles(value: unknown): RepoFile[] {
  if (!Array.isArray(value)) return [];
  const files = value.flatMap(item => {
    if (!item || typeof item !== 'object') return [];
    const row = item as Record<string, unknown>;
    if (typeof row.name !== 'string' || typeof row.path !== 'string') return [];
    return [{ name: row.name, path: row.path, directory: row.type === 'dir', url: typeof row.html_url === 'string' ? row.html_url : '' }];
  });
  return files.sort((a, b) => (a.directory === b.directory ? a.name.localeCompare(b.name) : a.directory ? -1 : 1));
}

async function githubJSON(url: string): Promise<{ ok: boolean; status: number; value: unknown }> {
  const response = await fetch(url, { headers: { Accept: 'application/vnd.github+json' } });
  const value = response.ok ? await response.json() : null;
  return { ok: response.ok, status: response.status, value };
}

export function RepoBrowser({ stamp }: { stamp: RepoStamp }) {
  const [page, setPage] = useState<RepoPage | null>(null);
  const [path, setPath] = useState('');
  const [files, setFiles] = useState<RepoFile[] | null>(null);
  const [error, setError] = useState('');
  useEffect(() => { setPath(''); }, [stamp.fullName]);
  useEffect(() => {
    if (!stamp.fullName) return;
    let stop = false;
    setError('');
    setPage(null);
    const root = `https://api.github.com/repos/${stamp.fullName}`;
    void (async () => {
      try {
        const [repo, branches, tags, release, readme] = await Promise.all([
          githubJSON(root),
          githubJSON(`${root}/branches?per_page=100`),
          githubJSON(`${root}/tags?per_page=100`),
          githubJSON(`${root}/releases/latest`),
          fetch(`${root}/readme`, { headers: { Accept: 'application/vnd.github.raw' } }),
        ]);
        if (stop) return;
        if (repo.status === 404) { setPage({ homepage: '', htmlURL: stamp.url, branches: 0, tags: 0, releaseName: '', releaseDate: '', releaseURL: '', readme: '', files: [], missing: true }); return; }
        const meta = parseMeta(repo.value);
        const releaseRow = release.ok && release.value && typeof release.value === 'object' ? release.value as Record<string, unknown> : null;
        const named = typeof releaseRow?.name === 'string' ? releaseRow.name.trim() : '';
        setPage({
          homepage: meta?.homepage || stamp.homepage || '',
          htmlURL: meta?.htmlURL || stamp.url,
          branches: Array.isArray(branches.value) ? branches.value.length : 0,
          tags: Array.isArray(tags.value) ? tags.value.length : 0,
          releaseName: named || (typeof releaseRow?.tag_name === 'string' ? releaseRow.tag_name : ''),
          releaseDate: typeof releaseRow?.published_at === 'string' ? releaseRow.published_at : '',
          releaseURL: typeof releaseRow?.html_url === 'string' ? releaseRow.html_url : '',
          readme: readme.ok ? await readme.text() : '',
          files: [],
          missing: false,
        });
      } catch {
        if (!stop) setError('GitHub did not respond.');
      }
    })();
    return () => { stop = true; };
  }, [stamp.fullName, stamp.homepage, stamp.url]);
  useEffect(() => {
    if (!stamp.fullName || page?.missing) return;
    let stop = false;
    const suffix = path.split('/').filter(Boolean).map(encodeURIComponent).join('/');
    void githubJSON(`https://api.github.com/repos/${stamp.fullName}/contents${suffix ? `/${suffix}` : ''}`)
      .then(result => { if (!stop) setFiles(parseFiles(result.value)); })
      .catch(() => { if (!stop) setFiles([]); });
    return () => { stop = true; };
  }, [stamp.fullName, path, page?.missing]);
  if (!stamp.fullName) return <p className="note-loading">This repository has no GitHub link yet.</p>;
  if (error) return <p className="note-loading">{error}</p>;
  if (!page) return <p className="note-loading">Opening repository…</p>;
  if (page.missing) return <p className="note-loading">This repository is not public, so its files stay on the Mac that has the GitHub token.</p>;
  const site = page.homepage || page.htmlURL;
  const siteLabel = site.replace(/^https?:\/\//, '').replace(/\/$/, '');
  return <div className="repo-browser">
    <div className="repo-browser-bar">
      {site && <a href={site.includes('://') ? site : `https://${site}`}>{siteLabel}</a>}
      <span>{page.branches} {page.branches === 1 ? 'Branch' : 'Branches'}</span>
      <span>{page.tags} {page.tags === 1 ? 'Tag' : 'Tags'}</span>
      {page.releaseName && <a className="repo-release" href={page.releaseURL || undefined}>{page.releaseName} <em>Latest</em> {page.releaseDate && <time>{ago(page.releaseDate)}</time>}</a>}
    </div>
    {page.readme && <div className="repo-readme"><Markdown remarkPlugins={[remarkGfm]}>{page.readme}</Markdown></div>}
    {path && <p className="repo-crumb"><button type="button" onClick={() => setPath('')}>Root</button>{path.split('/').map((part, index, all) => <button type="button" key={part} onClick={() => setPath(all.slice(0, index + 1).join('/'))}>/ {part}</button>)}</p>}
    <div className="repo-files">{(files ?? []).map(file => file.directory
      ? <button type="button" key={file.path} onClick={() => setPath(file.path)}><FolderGlyph />{file.name}</button>
      : <a key={file.path} href={file.url} target="_blank" rel="noreferrer"><FileGlyph />{file.name}</a>)}
    </div>
  </div>;
}

function ago(iso: string) {
  const then = Date.parse(iso);
  if (Number.isNaN(then)) return '';
  const minutes = Math.round((then - Date.now()) / 60000);
  const format = new Intl.RelativeTimeFormat(undefined, { numeric: 'auto' });
  if (Math.abs(minutes) < 60) return format.format(minutes, 'minute');
  const hours = Math.round(minutes / 60);
  if (Math.abs(hours) < 24) return format.format(hours, 'hour');
  return format.format(Math.round(hours / 24), 'day');
}

function RepoIcon() {
  return <svg className="repo-glyph" viewBox="0 0 16 16" aria-hidden="true"><path fill="currentColor" d="M2 2.5A2.5 2.5 0 0 1 4.5 0h8.75a.75.75 0 0 1 .75.75v12.5a.75.75 0 0 1-.75.75h-2.5a.75.75 0 0 1 0-1.5h1.75v-2h-8a1 1 0 0 0-.714 1.7.75.75 0 0 1-.548 1.262h-.488A2.5 2.5 0 0 1 2 11.5Zm1.5 0v7.001c.164.07.356.123.548.151.24.035.498.049.752.049h8.25V1.5H4.5A1 1 0 0 0 3.5 2.5" /></svg>;
}
function StarIcon() {
  return <svg className="repo-glyph" viewBox="0 0 16 16" aria-hidden="true"><path fill="currentColor" d="M8 .25a.75.75 0 0 1 .673.418l1.882 3.815 4.21.612a.75.75 0 0 1 .416 1.279l-3.046 2.97.719 4.192a.751.751 0 0 1-1.088.791L8 12.347l-3.766 1.98a.75.75 0 0 1-1.088-.79l.72-4.194L.818 6.374a.75.75 0 0 1 .416-1.28l4.21-.611L7.327.668A.75.75 0 0 1 8 .25" /></svg>;
}
function ForkIcon() {
  return <svg className="repo-glyph" viewBox="0 0 16 16" aria-hidden="true"><path fill="currentColor" d="M5 5.372v.878c0 .414.336.75.75.75h4.5a.75.75 0 0 0 .75-.75v-.878a2.25 2.25 0 1 1 1.5 0v.878a2.25 2.25 0 0 1-2.25 2.25h-1.5v2.128a2.251 2.251 0 1 1-1.5 0V8.5h-1.5A2.25 2.25 0 0 1 3.5 6.25v-.878a2.25 2.25 0 1 1 1.5 0M5 3.25a.75.75 0 1 0-1.5 0 .75.75 0 0 0 1.5 0m6.5.75a.75.75 0 1 0 0-1.5.75.75 0 0 0 0 1.5m-3 8.75a.75.75 0 1 0-1.5 0 .75.75 0 0 0 1.5 0" /></svg>;
}
function FolderGlyph() {
  return <svg className="repo-file-icon" viewBox="0 0 64 64" aria-hidden="true"><path fill="#4A90E2" d="M6 16h18l6 6h28v30H6z" /><path fill="#78B4F5" d="M6 26h52v26H6z" /></svg>;
}
function FileGlyph() {
  return <svg className="repo-file-icon" viewBox="0 0 64 64" aria-hidden="true"><path fill="#F4F4F0" stroke="#C8C8C4" d="M16 6h22l12 12v40H16z" /><path fill="#E4E4E0" d="M38 6v12h12" /></svg>;
}
