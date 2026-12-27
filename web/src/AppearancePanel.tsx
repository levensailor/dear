import { useEffect, useRef, useState } from 'react';
import { chromeStyle, colors, flatChrome, fonts, opacityScope, sectionOpacity, sectionOpacityMax, sectionOpacityMin, sectionOpacityStep, themes, type Appearance, type Theme } from './appearance.ts';
import { folderIconCatalog, folderIconSpec, resolveFolderIconID } from './folderIcons.ts';
import { sortDirections, type SortDirection } from './integrationSort.ts';
import { SEMANTIC_MODEL_SIZE } from './semantic.ts';
import type { BridgeSettings } from './statements.ts';

export function AppearancePanel({ value, theme, status, activeFolder, change, sortDirection, changeSortDirection, grammarEnabled, changeGrammarEnabled, statements, statementStatus, saveStatements, connectStatements, semanticEnabled, semanticStatus, onToggleSemantic, onClearSemantic }: {
  value: Appearance; theme: Theme; status: string; activeFolder?: string; change: (value: Appearance) => void;
  sortDirection: SortDirection; changeSortDirection: (value: SortDirection) => void;
  grammarEnabled: boolean; changeGrammarEnabled: (enabled: boolean) => void;
  statements: BridgeSettings; statementStatus: string; saveStatements: (value: BridgeSettings) => void; connectStatements: (value: BridgeSettings) => void;
  semanticEnabled: boolean; semanticStatus: string; onToggleSemantic: (enabled: boolean) => void; onClearSemantic: () => void;
}) {
  const details = useRef<HTMLDetailsElement>(null);
  const [draft, setDraft] = useState(statements);
  const [reduceTransparency, setReduceTransparency] = useState(false);
  useEffect(() => { setDraft(statements); }, [statements]);
  useEffect(() => {
    const media = window.matchMedia('(prefers-reduced-transparency: reduce)');
    const sync = () => setReduceTransparency(media.matches);
    sync();
    media.addEventListener('change', sync);
    return () => media.removeEventListener('change', sync);
  }, []);
  const update = (delta: Partial<Appearance>) => change({ ...value, ...delta });
  const customize = (delta: Partial<Theme>) => update({ customThemes: value.customThemes.map(item => item.id === theme.id ? { ...item, ...delta } : item) });
  const setFolderIcon = (folder: string, iconID: string) => {
    const next = { ...(value.folderIcons ?? {}) };
    if (!iconID) delete next[folder];
    else next[folder] = iconID;
    update({ folderIcons: next });
  };

  useEffect(() => {
    const close = (event: MouseEvent) => {
      if (details.current?.open && !details.current.contains(event.target as Node)) details.current.open = false;
    };
    const onKey = (event: KeyboardEvent) => {
      if (event.key === 'Escape' && details.current?.open) {
        details.current.open = false;
        details.current.querySelector('summary')?.focus();
      }
    };
    document.addEventListener('pointerdown', close);
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('pointerdown', close);
      document.removeEventListener('keydown', onKey);
    };
  }, []);

  return <details ref={details} className="appearance-panel">
    <summary className="appearance-trigger">
      <svg className="ui-icon" aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round">
        <path d="M4 21v-7M4 10V3M12 21v-9M12 8V3M20 21v-5M20 12V3M2 14h4M10 8h4M18 16h4" />
      </svg>
      Appearance
    </summary>
    <div className="appearance-popover">
      <div className="appearance-head">
        <strong>Appearance</strong>
        <p role="status" aria-label="Appearance sync">{status}</p>
      </div>
      <div className="appearance-fields">
        <label>
          <span>Design System</span>
          <select aria-label="Design System" value={chromeStyle(value)} onChange={event => update({ chromeStyle: event.target.value === 'blood' || event.target.value === 'te' ? event.target.value : 'liquid' })}>
            <option value="liquid">Liquid Glass</option>
            <option value="blood">Blood</option>
            <option value="te">Teenage Engineering</option>
          </select>
        </label>
        <label className="range-field">
          <span>Opacity</span>
          <span className="range-control">
            <input type="range" min={sectionOpacityMin} max={sectionOpacityMax} step={sectionOpacityStep} value={sectionOpacity(value)} aria-label="Opacity" onChange={event => update({ sectionOpacity: event.target.valueAsNumber })} />
            <output className="num opacity-value">{sectionOpacity(value)}%</output>
          </span>
        </label>
        <label>
          <span>Apply to</span>
          <select aria-label="Opacity scope" value={opacityScope(value)} onChange={event => update({ opacityScope: event.target.value === 'menus' ? 'menus' : 'full' })}>
            <option value="full">Full app</option>
            <option value="menus">Menu only</option>
          </select>
        </label>
        {reduceTransparency && <p className="semantic-meta">Reduce Transparency is on, so every section stays solid.</p>}
        {flatChrome(value)
          ? <p className="semantic-meta">{chromeStyle(value) === 'te' ? 'Teenage Engineering Light and Dark follow System, or the light or dark side of the last Liquid Glass theme.' : 'Blood Light and Blood Dark follow System, or the light or dark side of the last Liquid Glass theme.'}</p>
          : <label>
          <span>Theme</span>
          <select aria-label="Theme" value={value.themeID} onChange={event => update({ themeID: event.target.value })}>
            <option value="system">System</option>
            {[...themes, ...value.customThemes].map(item => <option value={item.id} key={item.id}>{item.name}</option>)}
          </select>
        </label>}
        <label>
          <span>Font</span>
          <select aria-label="Font" value={value.fontName} onChange={event => update({ fontName: event.target.value })}>{fonts.map(font => <option key={font}>{font}</option>)}</select>
        </label>
        <label className="range-field">
          <span>Size</span>
          <span className="range-control">
            <input type="range" min="11" max="28" value={value.fontSize} onChange={event => update({ fontSize: event.target.valueAsNumber })} />
            <output className="num">{value.fontSize}px</output>
          </span>
        </label>
        <label className="range-field">
          <span>Line spacing</span>
          <span className="range-control">
            <input type="range" min="0" max="14" value={value.lineSpacing} onChange={event => update({ lineSpacing: event.target.valueAsNumber })} />
            <output className="num">{value.lineSpacing}</output>
          </span>
        </label>
        <label>
          <span>Default sort</span>
          <select aria-label="Default sort" value={sortDirection} onChange={event => changeSortDirection(event.target.value as SortDirection)}>
            {sortDirections.map(item => <option value={item.id} key={item.id}>{item.title}</option>)}
          </select>
        </label>
        <label className="toggle-field">
          <span>Grammar check</span>
          <input type="checkbox" aria-label="Grammar check" checked={grammarEnabled} onChange={event => changeGrammarEnabled(event.target.checked)} />
        </label>
        {activeFolder && <div className="folder-icon-field">
          <span>Folder icon</span>
          <div className="folder-icon-grid" role="radiogroup" aria-label="Folder icon">
            {folderIconCatalog.map(spec => {
              const selected = spec.id === resolveFolderIconID(activeFolder, value.folderIcons);
              return <button key={spec.id} type="button" role="radio" aria-checked={selected} aria-label={spec.label} onClick={() => setFolderIcon(activeFolder, spec.id)}>
                <FolderMark iconID={spec.id} />
              </button>;
            })}
          </div>
        </div>}
      </div>
      {!flatChrome(value) && <div className="appearance-actions">
        <button type="button" className="btn-subtle" disabled={value.customThemes.length >= 100} onClick={() => {
          const copy = { ...theme, id: `custom-${crypto.randomUUID()}`, name: `${theme.name.slice(0, 95)} Copy`, isCustom: true };
          update({ themeID: copy.id, customThemes: [...value.customThemes, copy] });
        }}>Duplicate theme</button>
      </div>}
      {!flatChrome(value) && theme.isCustom && <div className="custom-colors">
        <label><span>Name</span><input maxLength={100} defaultValue={theme.name} key={`${theme.id}:${theme.name}`} onBlur={event => { if (event.target.value.trim()) customize({ name: event.target.value.trim() }); }} /></label>
        <label className="checkbox-field"><span>Dark theme</span><input type="checkbox" checked={theme.isDark} onChange={event => customize({ isDark: event.target.checked })} /></label>
        <div className="color-grid">
          {colors.map(key => <label key={key} className="color-chip">
            <input type="color" value={theme[key]} onChange={event => customize({ [key]: event.target.value })} />
            <span>{key.replace(/([A-Z])/g, ' $1')}</span>
          </label>)}
        </div>
        <button type="button" className="btn-danger" onClick={() => update({ themeID: 'system', customThemes: value.customThemes.filter(item => item.id !== theme.id) })}>Delete custom theme</button>
      </div>}
      <div className="statement-block">
        <strong>Statements</strong>
        <label>Bridge URL<input aria-label="Bridge URL" value={draft.url} placeholder="https://" onChange={event => setDraft({ ...draft, url: event.target.value })} onBlur={event => { const next = { ...draft, url: event.target.value }; setDraft(next); if (next.url !== statements.url) saveStatements(next); }} /></label>
        <label>Read token<input aria-label="Read token" type="password" value={draft.token} onChange={event => setDraft({ ...draft, token: event.target.value })} onBlur={event => { const next = { ...draft, token: event.target.value }; setDraft(next); if (next.token !== statements.token) saveStatements(next); }} /></label>
        <label className="checkbox-field"><span>Find account statements in email</span><input aria-label="Find account statements in email" type="checkbox" checked={draft.enabled} onChange={event => { const next = { ...draft, enabled: event.target.checked }; setDraft(next); saveStatements(next); }} /></label>
        <button type="button" className="btn-subtle" onClick={() => connectStatements(draft)}>Connect Gmail</button>
        {statementStatus && <p role="status">{statementStatus}</p>}
      </div>
      <div className="statement-block">
        <strong>Semantic Search</strong>
        <label className="checkbox-field">
          <span>Search by meaning, related notes, and duplicates</span>
          <input aria-label="Enable semantic search" type="checkbox" checked={semanticEnabled} onChange={event => onToggleSemantic(event.target.checked)} />
        </label>
        <p className="semantic-meta">On-device model download: {SEMANTIC_MODEL_SIZE} (downloaded once when turned on). Embeddings stay on this device and are never synced.</p>
        {semanticStatus && <p role="status">{semanticStatus}</p>}
        {semanticEnabled && <button type="button" className="btn-subtle" onClick={onClearSemantic}>Clear local index</button>}
      </div>
    </div>
  </details>;
}

function FolderMark({ iconID }: { iconID: string }) {
  const spec = folderIconSpec(iconID);
  const filled = spec.fill === true;
  return <svg data-icon={iconID} aria-hidden="true" viewBox={spec.viewBox ?? '0 0 24 24'} fill={filled ? 'currentColor' : 'none'} stroke={filled ? 'none' : 'currentColor'} strokeWidth={filled ? 0 : 1.75} strokeLinecap="round" strokeLinejoin="round">
    {spec.paths.map((d, i) => <path key={i} d={d} />)}
  </svg>;
}
