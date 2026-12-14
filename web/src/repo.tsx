import { useEffect, useRef, useState, type FormEvent } from 'react';
import Markdown from 'react-markdown';
import remarkGfm from 'remark-gfm';
import type { Note, RepoStamp } from './library.ts';
import { checkHostToken, hasHostToken, normalizeOrigin, repoRequestHeaders, saveHostToken, subscribeHostTokens } from './hostTokens.ts';
import { joinRepoPath, repoFromNote, repoRawURL } from './library.ts';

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
  const pending = fetch(`https://api.github.com/repos/${fullName}`, { headers: repoRequestHeaders(`https://api.github.com/repos/${fullName}`) })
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

const avatarPaper = ['#E9F3FC', '#E8F5E9', '#F0F0F2', '#FDF2F8', '#FFF4E5', '#F3E8FF'];
const avatarInk = ['#1F75CB', '#217645', '#626168', '#9B3A6A', '#8A5A00', '#6941C6'];

function avatarHue(text: string) {
  return [...text].reduce((sum, character) => sum + character.charCodeAt(0), 0) % avatarPaper.length;
}

export function GitLabRows({ notes, selected, picked, onOpen, onTrash, watch }: {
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
  return <div className="gitlab-list">{notes.map(note => {
    const stamp = repoFromNote(note.title, note.body);
    const title = stamp.namespace ? `${stamp.namespace} / ${stamp.name || note.title}` : (stamp.name || note.title);
    const hue = avatarHue(stamp.namespace || stamp.name || note.title);
    const created = stamp.created ? `Created ${ago(stamp.created)}` : '';
    return <div key={note.id} className="gitlab-row" aria-current={selected === note.id ? 'true' : undefined} aria-selected={picked.includes(note.id)}>
      <button type="button" className="gitlab-main" onClick={event => onOpen(note.id, event)}>
        <span className="gitlab-avatar" style={{ background: avatarPaper[hue], color: avatarInk[hue] }}>{(stamp.namespace || stamp.name || note.title).slice(0, 1).toUpperCase()}</span>
        <span className="gitlab-copy">
          <span className="gitlab-title">{title}{(stamp.visibility === 'private' || stamp.visibility === 'internal') && <i className="gitlab-lock" aria-label={stamp.visibility}>🔒</i>}{stamp.role && <em>{stamp.role}</em>}</span>
          {stamp.detail && <span className="gitlab-detail">{stamp.detail}</span>}
          <span className="gitlab-stats">
            <i className={`gitlab-pipeline gitlab-pipeline-${stamp.pipeline === 'success' ? 'ok' : stamp.pipeline === 'failed' ? 'bad' : 'none'}`} aria-hidden="true">{stamp.pipeline === 'success' ? '✓' : stamp.pipeline === 'failed' ? '×' : '∅'}</i>
            <span>★ {stamp.stars ?? 0}</span>
            <span>⑂ {stamp.forks ?? 0}</span>
            <span>⎇ {stamp.mergeRequests ?? 0}</span>
            <span>□ {stamp.issues ?? 0}</span>
          </span>
          {created && <span className="gitlab-created">{created}</span>}
        </span>
      </button>
      <button type="button" className="repo-more" aria-label={`Actions for ${title}`} aria-expanded={menu === note.id} onClick={event => { event.stopPropagation(); setMenu(menu === note.id ? null : note.id); }}>···</button>
      {menu === note.id && <div className="repo-menu" role="menu" onClick={event => event.stopPropagation()}>
        {stamp.url && <a role="menuitem" href={stamp.url} target="_blank" rel="noreferrer">Open on GitLab</a>}
        <button type="button" role="menuitem" onClick={() => onTrash(note.id)}>Move to Trash</button>
      </div>}
    </div>;
  })}</div>;
}

type RepoFile = { name: string; path: string; directory: boolean; url: string };
type RepoPage = {
  homepage: string;
  htmlURL: string;
  branch: string;
  branches: number;
  tags: number;
  releaseName: string;
  releaseDate: string;
  releaseURL: string;
  readme: string;
  files: RepoFile[];
  missing: boolean;
};

type RepoDoc = {
  path: string;
  name: string;
  kind: 'markdown' | 'text' | 'image' | 'binary' | 'empty';
  text: string;
  imageURL: string;
  loading: boolean;
  error: string;
};

const markdownName = (name: string) => /\.(md|markdown|mdown|mkd)$/i.test(name);
const imageName = (name: string) => /\.(png|jpe?g|gif|webp|bmp|ico)$/i.test(name);

function fileKind(name: string): RepoDoc['kind'] {
  if (markdownName(name)) return 'markdown';
  if (imageName(name)) return 'image';
  return 'text';
}

function parseFiles(value: unknown): RepoFile[] {
  if (!Array.isArray(value)) return [];
  const files = value.flatMap(item => {
    if (!item || typeof item !== 'object') return [];
    const row = item as Record<string, unknown>;
    if (typeof row.name !== 'string' || typeof row.path !== 'string') return [];
    return [{ name: row.name, path: row.path, directory: row.type === 'dir' || row.type === 'tree', url: typeof row.html_url === 'string' ? row.html_url : '' }];
  });
  return files.sort((a, b) => (a.directory === b.directory ? a.name.localeCompare(b.name) : a.directory ? -1 : 1));
}

async function githubJSON(url: string): Promise<{ ok: boolean; status: number; value: unknown }> {
  const response = await fetch(url, { headers: repoRequestHeaders(url) });
  const value = response.ok ? await response.json() : null;
  return { ok: response.ok, status: response.status, value };
}

export function RepoBrowser({ stamp }: { stamp: RepoStamp }) {
  const [page, setPage] = useState<RepoPage | null>(null);
  const [path, setPath] = useState('');
  const [files, setFiles] = useState<RepoFile[] | null>(null);
  const [doc, setDoc] = useState<RepoDoc | null>(null);
  const [error, setError] = useState('');
  const [tokens, setTokens] = useState(0);
  const docRef = useRef(doc);
  const ticket = useRef(0);
  docRef.current = doc;
  useEffect(() => subscribeHostTokens(() => setTokens(value => value + 1)), []);
  useEffect(() => { setPath(''); setDoc(null); setFiles(null); }, [stamp.fullName]);
  useEffect(() => {
    if (!stamp.fullName) return;
    let stop = false;
    setError('');
    setPage(null);
    const gitlab = stamp.host === 'gitlab';
    const origin = stamp.origin || (gitlab ? 'https://gitlab.com' : 'https://github.com');
    const root = gitlab ? `${origin}/api/v4/projects/${encodeURIComponent(stamp.fullName)}` : `https://api.github.com/repos/${stamp.fullName}`;
    void (async () => {
      try {
        if (gitlab) {
          const project = await githubJSON(root);
          if (stop) return;
          if (!project.ok) {
            if (project.status === 401 || project.status === 403) { setError('The token was rejected.'); return; }
            setPage(emptyPage(stamp, true));
            return;
          }
          const row = project.value && typeof project.value === 'object' ? project.value as Record<string, unknown> : null;
          const branch = typeof row?.default_branch === 'string' && row.default_branch ? row.default_branch : 'HEAD';
          const [branches, tags, releases] = await Promise.all([
            githubJSON(`${root}/repository/branches?per_page=100`),
            githubJSON(`${root}/repository/tags?per_page=100`),
            githubJSON(`${root}/releases?per_page=1`),
          ]);
          if (stop) return;
          let readmeText = '';
          for (const name of ['README.md', 'README.markdown', 'README']) {
            const readmeURL = `${root}/repository/files/${encodeURIComponent(name)}/raw?ref=${encodeURIComponent(branch)}`;
            const response = await fetch(readmeURL, { headers: repoRequestHeaders(readmeURL) });
            if (response.ok) { readmeText = await response.text(); break; }
          }
          if (stop) return;
          const releaseRow = Array.isArray(releases.value) ? releases.value[0] as Record<string, unknown> | undefined : undefined;
          const named = typeof releaseRow?.name === 'string' ? releaseRow.name.trim() : '';
          const tag = typeof releaseRow?.tag_name === 'string' ? releaseRow.tag_name : '';
          setPage({
            homepage: '',
            htmlURL: typeof row?.web_url === 'string' ? row.web_url : stamp.url,
            branch,
            branches: Array.isArray(branches.value) ? branches.value.length : 0,
            tags: Array.isArray(tags.value) ? tags.value.length : 0,
            releaseName: named || tag,
            releaseDate: typeof releaseRow?.released_at === 'string' ? releaseRow.released_at : typeof releaseRow?.created_at === 'string' ? releaseRow.created_at : '',
            releaseURL: tag ? `${origin}/${stamp.fullName}/-/releases/${encodeURIComponent(tag)}` : '',
            readme: readmeText,
            files: [],
            missing: false,
          });
          setDoc(current => current?.path ? current : readmeDoc(readmeText));
          return;
        }
        const [repo, branches, tags, release, readme] = await Promise.all([
          githubJSON(root),
          githubJSON(`${root}/branches?per_page=100`),
          githubJSON(`${root}/tags?per_page=100`),
          githubJSON(`${root}/releases/latest`),
          fetch(`${root}/readme`, { headers: repoRequestHeaders(`${root}/readme`, { Accept: 'application/vnd.github.raw' }) }),
        ]);
        if (stop) return;
        if (repo.status === 401 || repo.status === 403) { setError('The token was rejected.'); return; }
        if (repo.status === 404) { setPage(emptyPage(stamp, true)); return; }
        const meta = parseMeta(repo.value);
        const repoRow = repo.value && typeof repo.value === 'object' ? repo.value as Record<string, unknown> : null;
        const branch = typeof repoRow?.default_branch === 'string' && repoRow.default_branch ? repoRow.default_branch : 'HEAD';
        const releaseRow = release.ok && release.value && typeof release.value === 'object' ? release.value as Record<string, unknown> : null;
        const named = typeof releaseRow?.name === 'string' ? releaseRow.name.trim() : '';
        const readmeText = readme.ok ? await readme.text() : '';
        setPage({
          homepage: meta?.homepage || stamp.homepage || '',
          htmlURL: meta?.htmlURL || stamp.url,
          branch,
          branches: Array.isArray(branches.value) ? branches.value.length : 0,
          tags: Array.isArray(tags.value) ? tags.value.length : 0,
          releaseName: named || (typeof releaseRow?.tag_name === 'string' ? releaseRow.tag_name : ''),
          releaseDate: typeof releaseRow?.published_at === 'string' ? releaseRow.published_at : '',
          releaseURL: typeof releaseRow?.html_url === 'string' ? releaseRow.html_url : '',
          readme: readmeText,
          files: [],
          missing: false,
        });
        if (!stop) setDoc(current => current?.path ? current : {
          path: readmeText ? 'README.md' : '',
          name: readmeText ? 'README.md' : '',
          kind: readmeText ? 'markdown' : 'empty',
          text: readmeText,
          imageURL: '',
          loading: false,
          error: '',
        });
      } catch {
        if (!stop) setError(stamp.host === 'gitlab' ? 'GitLab did not respond. Its files stay on the Mac that has the token.' : 'GitHub did not respond.');
      }
    })();
    return () => { stop = true; };
  }, [stamp.fullName, stamp.homepage, stamp.url, stamp.host, stamp.origin, tokens]);
  useEffect(() => {
    if (!stamp.fullName || page?.missing) return;
    let stop = false;
    const suffix = path.split('/').filter(Boolean).map(encodeURIComponent).join('/');
    const origin = stamp.origin || 'https://gitlab.com';
    const tree = stamp.host === 'gitlab'
      ? `${origin}/api/v4/projects/${encodeURIComponent(stamp.fullName)}/repository/tree?per_page=100${path ? `&path=${encodeURIComponent(path)}` : ''}`
      : `https://api.github.com/repos/${stamp.fullName}/contents${suffix ? `/${suffix}` : ''}`;
    void githubJSON(tree)
      .then(result => { if (!stop) setFiles(parseFiles(result.value)); })
      .catch(() => { if (!stop) setFiles([]); });
    return () => { stop = true; };
  }, [stamp.fullName, stamp.host, stamp.origin, path, page?.missing, tokens]);
  useEffect(() => {
    if (path || !files || !page?.readme) return;
    const readme = files.find(file => !file.directory && /^readme(\.|$)/i.test(file.name));
    if (!readme) return;
    setDoc(current => {
      if (!current || current.path !== 'README.md' || current.text !== page.readme) return current;
      if (current.path === readme.path && current.name === readme.name) return current;
      return { ...current, path: readme.path, name: readme.name };
    });
  }, [files, path, page?.readme]);

  function remember(next: RepoDoc) {
    const previous = docRef.current;
    if (previous?.imageURL) URL.revokeObjectURL(previous.imageURL);
    docRef.current = next;
    setDoc(next);
  }

  function openPath(filePath: string) {
    const clean = filePath.replace(/\/$/, '');
    if (!clean || filePath.endsWith('/')) { setPath(clean); return; }
    const name = clean.split('/').pop() || clean;
    const parent = clean.split('/').slice(0, -1).join('/');
    if (parent !== path) setPath(parent);
    if (page?.readme && doc?.text === page.readme && clean === doc.path) return;
    void loadFile(clean, name);
  }

  async function loadFile(filePath: string, name: string) {
    const mine = ++ticket.current;
    remember({ path: filePath, name, kind: fileKind(name), text: '', imageURL: '', loading: true, error: '' });
    const suffix = filePath.split('/').filter(Boolean).map(encodeURIComponent).join('/');
    try {
      const fileURL = stamp.host === 'gitlab'
        ? `${(stamp.origin || 'https://gitlab.com')}/api/v4/projects/${encodeURIComponent(stamp.fullName)}/repository/files/${encodeURIComponent(filePath)}/raw${page?.branch ? `?ref=${encodeURIComponent(page.branch)}` : ''}`
        : `https://api.github.com/repos/${stamp.fullName}/contents/${suffix}`;
      const response = await fetch(fileURL, { headers: repoRequestHeaders(fileURL, stamp.host === 'gitlab' ? {} : { Accept: 'application/vnd.github.raw' }) });
      if (ticket.current !== mine) return;
      if (!response.ok) { remember({ path: filePath, name, kind: 'empty', text: '', imageURL: '', loading: false, error: 'That file isn\'t available.' }); return; }
      const type = response.headers.get('content-type') ?? '';
      if (type.includes('json')) { setPath(filePath); remember(docRef.current?.path === filePath ? { ...docRef.current, loading: false, kind: 'empty', error: 'Choose a file.' } : docRef.current ?? { path: '', name: '', kind: 'empty', text: '', imageURL: '', loading: false, error: 'Choose a file.' }); return; }
      if (imageName(name)) {
        const blob = await response.blob();
        if (ticket.current !== mine) return;
        remember({ path: filePath, name, kind: 'image', text: '', imageURL: URL.createObjectURL(blob), loading: false, error: '' });
        return;
      }
      const text = await response.text();
      if (ticket.current !== mine) return;
      if (text.includes('\0') || text.length > 1_000_000) { remember({ path: filePath, name, kind: 'binary', text: '', imageURL: '', loading: false, error: '' }); return; }
      remember({ path: filePath, name, kind: fileKind(name), text, imageURL: '', loading: false, error: '' });
    } catch {
      if (ticket.current === mine) remember({ path: filePath, name, kind: 'empty', text: '', imageURL: '', loading: false, error: stamp.host === 'gitlab' ? 'GitLab did not respond.' : 'GitHub did not respond.' });
    }
  }

  if (!stamp.fullName) return <p className="note-loading">This repository has no GitHub link yet.</p>;
  const tokenKind = stamp.host === 'gitlab' ? 'gitlab' : 'github';
  const tokenForm = <HostTokenForm kind={tokenKind} origin={stamp.origin} />;
  const savedToken = hasHostToken(tokenKind, stamp.origin);
  if (error) return <div className="repo-token-block"><p className="note-loading">{error}</p>{tokenForm}</div>;
  if (!page) return <p className="note-loading">Opening repository…</p>;
  if (page.missing) return <div className="repo-token-block"><p className="note-loading">{savedToken ? `This ${tokenKind === 'gitlab' ? 'project' : 'repository'} is not visible to the token saved in this browser.` : `Save a ${tokenKind === 'gitlab' ? 'GitLab' : 'GitHub'} token to open this ${tokenKind === 'gitlab' ? 'project' : 'repository'}.`}</p>{tokenForm}</div>;
  const site = page.homepage || page.htmlURL;
  const siteLabel = site.replace(/^https?:\/\//, '').replace(/\/$/, '');
  const directory = doc?.path ? doc.path.split('/').slice(0, -1).join('/') : '';
  return <div className="repo-browser">
    <div className="repo-browser-bar">
      {site && <a href={site.includes('://') ? site : `https://${site}`}>{siteLabel}</a>}
      <span>{page.branches} {page.branches === 1 ? 'Branch' : 'Branches'}</span>
      <span>{page.tags} {page.tags === 1 ? 'Tag' : 'Tags'}</span>
      {page.releaseName && <a className="repo-release" href={page.releaseURL || undefined}>{page.releaseName} <em>Latest</em> {page.releaseDate && <time>{ago(page.releaseDate)}</time>}</a>}
    </div>
    <div className="repo-editor" aria-label={doc?.name || 'Repository file'}>
      {doc?.name && <p className="repo-doc-name">{doc.name}</p>}
      {doc?.loading ? <p className="note-loading">Opening {doc.name}…</p>
        : doc?.error ? <p className="note-loading">{doc.error}</p>
        : doc?.kind === 'markdown' ? <RepoMarkdown text={doc.text} directory={directory} rawBase={stamp.host === 'gitlab' ? `${stamp.origin || 'https://gitlab.com'}/${stamp.fullName}/-/raw/${encodeURIComponent(page.branch)}` : repoRawURL(stamp.fullName, page.branch, '').replace(/\/$/, '')} onOpen={openPath} />
        : doc?.kind === 'image' && doc.imageURL ? <img className="repo-preview" alt={doc.name} src={doc.imageURL} />
        : doc?.kind === 'text' ? <pre className="repo-source">{doc.text}</pre>
        : doc?.kind === 'binary' ? <p className="note-loading">This file can't be shown here. <a href={stamp.host === 'gitlab' ? `${stamp.origin || 'https://gitlab.com'}/${stamp.fullName}/-/blob/${encodeURIComponent(page.branch)}/${doc.path}` : `https://github.com/${stamp.fullName}/blob/${page.branch}/${doc.path}`}>Open on {stamp.host === 'gitlab' ? 'GitLab' : 'GitHub'}</a></p>
        : <p className="note-loading">Choose a file.</p>}
    </div>
    <div className="repo-folder">
      {path && <p className="repo-crumb"><button type="button" onClick={() => setPath('')}>Root</button>{path.split('/').map((part, index, all) => <button type="button" key={`${index}-${part}`} onClick={() => setPath(all.slice(0, index + 1).join('/'))}>/ {part}</button>)}</p>}
      <div className="repo-files">{(files ?? []).map(file => <button type="button" key={file.path} aria-current={!file.directory && doc?.path === file.path ? 'true' : undefined} onClick={() => file.directory ? setPath(file.path) : openPath(file.path)}>{file.directory ? <FolderGlyph /> : <FileGlyph />}{file.name}</button>)}</div>
    </div>
  </div>;
}

function emptyPage(stamp: RepoStamp, missing: boolean): RepoPage {
  return { homepage: '', htmlURL: stamp.url, branch: 'HEAD', branches: 0, tags: 0, releaseName: '', releaseDate: '', releaseURL: '', readme: '', files: [], missing };
}

function readmeDoc(text: string): RepoDoc {
  return { path: text ? 'README.md' : '', name: text ? 'README.md' : '', kind: text ? 'markdown' : 'empty', text, imageURL: '', loading: false, error: '' };
}

function RepoMarkdown({ text, directory, rawBase, onOpen }: { text: string; directory: string; rawBase: string; onOpen: (path: string) => void }) {
  return <div className="markdown-body repo-doc"><Markdown remarkPlugins={[remarkGfm]} components={{
    img: ({ src, alt }) => {
      const local = src ? joinRepoPath(directory, src) : null;
      const url = local && rawBase ? `${rawBase}/${local.split('/').filter(Boolean).map(encodeURIComponent).join('/')}` : src;
      return url ? <img src={url} alt={alt ?? ''} /> : null;
    },
    a: ({ href, children }) => {
      const local = href ? joinRepoPath(directory, href) : null;
      if (local) return <button type="button" onClick={() => onOpen(local)}>{children}</button>;
      return <a href={href} target="_blank" rel="noreferrer">{children}</a>;
    },
  }}>{text}</Markdown></div>;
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

export function HostTokenForm({ kind, origin = 'https://gitlab.com' }: { kind: 'github' | 'gitlab'; origin?: string }) {
  const host = kind === 'github' ? 'https://github.com' : normalizeOrigin(origin);
  const label = kind === 'github' ? 'GitHub token' : 'GitLab token';
  const [draft, setDraft] = useState('');
  const [saved, setSaved] = useState(() => hasHostToken(kind, host));
  const [editing, setEditing] = useState(false);
  const [account, setAccount] = useState('');
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  useEffect(() => subscribeHostTokens(() => setSaved(hasHostToken(kind, host))), [kind, host]);
  const createURL = kind === 'github'
    ? 'https://github.com/settings/tokens/new?scopes=repo,read:org&description=Dear'
    : `${host}/-/user_settings/personal_access_tokens?name=Dear&scopes=read_api`;

  async function onSubmit(event: FormEvent) {
    event.preventDefault();
    const token = draft.trim();
    if (!token) return;
    setBusy(true);
    setMessage('');
    try {
      const name = await checkHostToken(kind, token, host);
      saveHostToken(kind, token, host);
      metaCache.clear();
      setDraft('');
      setSaved(true);
      setAccount(name);
      setEditing(false);
      setMessage('');
    } catch (error) {
      setMessage(error instanceof Error ? error.message : 'The token was rejected.');
    } finally {
      setBusy(false);
    }
  }

  function revoke() {
    saveHostToken(kind, '', host);
    metaCache.clear();
    setDraft('');
    setAccount('');
    setEditing(false);
    setMessage('');
  }

  const fieldLabel = kind === 'gitlab' && host !== 'https://gitlab.com' ? `${label} for ${host}` : label;
  const hostNote = kind === 'gitlab' && host !== 'https://gitlab.com' ? ` · ${host.replace(/^https:\/\//, '')}` : '';
  if (saved && !editing) {
    const status = `${label} active${account ? ` · ${account}` : ''}${hostNote}`;
    return <div className="host-token host-token-active">
      <button type="button" className="host-token-pill" onClick={() => { setEditing(true); setMessage(''); }}>
        <span className="host-token-live">{status}</span>
      </button>
    </div>;
  }

  return <form className={saved ? 'host-token host-token-edit' : 'host-token'} onSubmit={event => void onSubmit(event)}>
    {!saved && <label>
      <span>{label}{hostNote}</span>
      <input type="password" aria-label={fieldLabel} autoComplete="off" spellCheck={false} value={draft} placeholder="Personal access token" onChange={event => setDraft(event.target.value)} />
    </label>}
    {saved && <input type="password" aria-label={fieldLabel} autoComplete="off" spellCheck={false} value={draft} placeholder="New personal access token" onChange={event => setDraft(event.target.value)} />}
    <span className="host-token-actions">
      <button type="submit" disabled={busy || !draft.trim()}>{busy ? 'Checking…' : 'Save token'}</button>
      {saved
        ? <>
          <button type="button" onClick={revoke}>Revoke</button>
          <button type="button" onClick={() => { setEditing(false); setDraft(''); setMessage(''); }}>Cancel</button>
        </>
        : <a href={createURL} target="_blank" rel="noreferrer">{kind === 'github' ? 'Create on GitHub' : 'Create on GitLab'}</a>}
    </span>
    {message && <p className="host-token-status">{message}</p>}
  </form>;
}
