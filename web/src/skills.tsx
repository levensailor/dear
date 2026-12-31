import { useEffect, useMemo, useState, type CSSProperties, type ReactNode } from 'react';
import { createPortal } from 'react-dom';
import { folderIconCatalog } from './folderIcons.ts';
import { defaultSkillIcon, skillIcon, skillName, type Note } from './library.ts';
import { isSkillBinary, isSkillRootNote, skillBinaryBytes, skillCompanions, skillEntries, skillImageName, skillRelativePath } from './skillFiles.ts';
import { linesToReview, skillCard, skillReview } from './skillChecks.ts';

function skillMark(body: string): { iconID: string; glyph?: string } {
  const icon = skillIcon(body);
  if (icon && folderIconCatalog.some(item => item.id === icon)) return { iconID: icon };
  if (icon && [...icon].length <= 2) return { iconID: defaultSkillIcon, glyph: icon };
  return { iconID: defaultSkillIcon };
}

const skillSwatches = [
  { ink: '#C81D25', plate: '#FFE4E6' },
  { ink: '#1D4ED8', plate: '#DBEAFE' },
  { ink: '#15803D', plate: '#DCFCE7' },
  { ink: '#C2410C', plate: '#FFEDD5' },
  { ink: '#7E22CE', plate: '#F3E8FF' },
  { ink: '#0F766E', plate: '#CCFBF1' },
  { ink: '#BE185D', plate: '#FCE7F3' },
  { ink: '#A16207', plate: '#FEF3C7' },
];

function skillSwatch(name: string) {
  let index = 0;
  for (const char of name) index = (index + (char.codePointAt(0) ?? 0)) % skillSwatches.length;
  return skillSwatches[index];
}

function FolderMark() {
  return <svg className="dev-folder" viewBox="0 0 24 24" aria-hidden="true"><path fill="currentColor" d="M3 6a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z" /></svg>;
}

export function SkillRows({ notes, drafts, selected, picked, themeStyle, onOpen, onIcon, watch, icon }: {
  notes: Note[];
  drafts: Record<string, string>;
  selected: string;
  picked: readonly string[];
  themeStyle: CSSProperties;
  onOpen: (id: string, event: { shiftKey: boolean; metaKey: boolean; ctrlKey: boolean }) => void;
  onIcon: (note: Note, iconID: string) => void;
  watch: { current: (ids: string[]) => void };
  icon: (iconID: string, className: string) => ReactNode;
}) {
  const [menu, setMenu] = useState<{ id: string; top: number; left: number } | null>(null);
  useEffect(() => { watch.current(notes.map(note => note.id)); }, [notes, watch]);
  useEffect(() => {
    if (!menu) return;
    const close = () => setMenu(null);
    const onKey = (event: KeyboardEvent) => { if (event.key === 'Escape') close(); };
    window.addEventListener('click', close);
    window.addEventListener('keydown', onKey);
    return () => { window.removeEventListener('click', close); window.removeEventListener('keydown', onKey); };
  }, [menu]);
  const openMenu = menu ? notes.find(note => note.id === menu.id) : undefined;
  const openText = openMenu ? drafts[openMenu.id] ?? openMenu.body : '';
  const openMark = skillMark(openText);
  const cards = useMemo(() => notes.filter(isSkillRootNote).map(note => {
    const text = note.partial ? '' : (drafts[note.id] ?? note.body);
    return { note, card: skillCard(note.id, text, note.title, body => skillName(body) ?? '', skillMark) };
  }), [notes, drafts]);
  return <div className="skill-list">{cards.map(({ note, card }) => {
    const swatch = skillSwatch(card.name);
    const review = note.partial ? 0 : card.review;
    return <div className="skill-row" key={note.id} role="button" tabIndex={0} aria-current={selected === note.id ? 'true' : undefined} aria-selected={picked.includes(note.id)} aria-busy={note.partial || undefined} onPointerDown={event => { if (event.button === 0) onOpen(note.id, event); }} onKeyDown={event => { if (event.key === 'Enter' || event.key === ' ') { event.preventDefault(); onOpen(note.id, event); } }}>
      <button type="button" className="skill-icon-button" aria-label={`Choose icon for ${card.name}`} aria-haspopup="menu" aria-expanded={menu?.id === note.id} disabled={!!note.partial} style={{ '--skill-ink': swatch.ink, '--skill-plate': swatch.plate } as CSSProperties} onPointerDown={event => event.stopPropagation()} onClick={event => {
        event.stopPropagation();
        if (menu?.id === note.id) { setMenu(null); return; }
        const box = event.currentTarget.getBoundingClientRect();
        setMenu({ id: note.id, top: box.bottom + 6, left: Math.max(8, Math.min(box.left, window.innerWidth - 248)) });
      }}>
        {card.glyph ? <span className="skill-glyph" aria-hidden="true">{card.glyph}</span> : icon(card.iconID, 'skill-icon')}
      </button>
      <span className="skill-row-name">{card.name}</span>
      {review > 0 && <span className="skill-review-badge" role="img" aria-label={linesToReview(review)} title={linesToReview(review)}><span aria-hidden="true">!</span>{review}</span>}
    </div>;
  })}
  {menu && openMenu && createPortal(<div className="skill-icon-menu" role="menu" aria-label="Skill icons" style={{ ...themeStyle, top: menu.top, left: menu.left }} onClick={event => event.stopPropagation()}>
    {folderIconCatalog.map(spec => <button key={spec.id} type="button" role="menuitemradio" aria-checked={spec.id === openMark.iconID && !openMark.glyph} aria-label={spec.label} onClick={() => { onIcon(openMenu, spec.id); setMenu(null); }}>
      {icon(spec.id, 'skill-icon')}
    </button>)}
  </div>, document.body)}
  </div>;
}

function SkillReviewPanel({ text }: { text: string }) {
  const lines = useMemo(() => skillReview(text), [text]);
  return <section className="skill-review" aria-label="SKILL.md lines to review">
    <h2 className={lines.length ? 'has-lines' : undefined}>{lines.length ? <><span className="skill-review-mark" aria-hidden="true">!</span>{linesToReview(lines.length)}</> : 'No lines to review'}</h2>
    {lines.length > 0 && <ol className="skill-review-list">{lines.map(row => <li key={row.line}>
      <span className="skill-review-line">Line {row.line}</span>
      <span className="skill-review-reason">{row.reasons.join(' · ')}</span>
      <code>{row.text.length > 240 ? `${row.text.slice(0, 240)}…` : row.text}</code>
    </li>)}</ol>}
    <p>Dear checks only SKILL.md, on this device. Other files in the skill folder are not checked.</p>
  </section>;
}

export function SkillBrowser({ skill, notes, drafts, demo, onChange }: {
  skill: Note;
  notes: Note[];
  drafts: Record<string, string>;
  demo: boolean;
  onChange: (note: Note, text: string) => void;
}) {
  const companions = skillCompanions(skill, notes);
  const files = useMemo(() => ['SKILL.md', ...companions.map(skillRelativePath).filter(Boolean)], [companions]);
  const [folder, setFolder] = useState('');
  const [relative, setRelative] = useState('SKILL.md');
  useEffect(() => { setFolder(''); setRelative('SKILL.md'); }, [skill.id]);
  const current = relative === 'SKILL.md' ? skill : companions.find(note => skillRelativePath(note) === relative);
  const text = current ? (drafts[current.id] ?? current.body) : '';
  const entries = skillEntries(files, folder);
  const binary = isSkillBinary(text);
  const image = binary && skillImageName(relative) ? skillBinaryBytes(text) : null;
  const imageURL = useMemo(() => {
    if (!image) return '';
    return URL.createObjectURL(new Blob([image as Uint8Array<ArrayBuffer>]));
  }, [image]);
  useEffect(() => () => { if (imageURL) URL.revokeObjectURL(imageURL); }, [imageURL]);

  return <div className="repo-browser">
    <div className="repo-browser-bar">
      <span>{skillName(drafts[skill.id] ?? skill.body) || skill.title}</span>
      <span>{relative}</span>
    </div>
    {relative === 'SKILL.md' && !skill.partial && <SkillReviewPanel text={text} />}
    <div className="repo-editor">
      {relative && <p className="repo-doc-name">{relative.split('/').pop()}</p>}
      {skill.partial || current?.partial
        ? <p className="note-loading">Loading skill…</p>
        : imageURL
          ? <img className="repo-preview" alt={relative} src={imageURL} />
          : binary
            ? <p className="note-loading">This file can't be edited as text.</p>
            : current
              ? <textarea className="dev-file skill-file" aria-label={relative === 'SKILL.md' ? 'Skill source' : 'Skill file'} spellCheck={false} readOnly={demo} value={text} onChange={event => onChange(current, event.target.value)} />
              : <p className="note-loading">Choose a file.</p>}
    </div>
    <div className="repo-folder">
      {folder && <p className="repo-crumb"><button type="button" onClick={() => setFolder('')}>Root</button>{folder.split('/').map((part, index, all) => <button type="button" key={`${index}-${part}`} onClick={() => setFolder(all.slice(0, index + 1).join('/'))}>/ {part}</button>)}</p>}
      <div className="repo-files">{entries.map(entry => <button type="button" key={entry.path} aria-current={!entry.directory && relative === entry.path ? 'true' : undefined} onClick={() => entry.directory ? setFolder(entry.path) : setRelative(entry.path)}>{entry.directory ? <FolderMark /> : <span className="dev-file-mark" aria-hidden="true" />}{entry.name}</button>)}</div>
    </div>
  </div>;
}
