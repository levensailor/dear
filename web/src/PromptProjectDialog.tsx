import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from 'react';
import { groupColumns } from './buttonGroup.ts';
import {
  asList, evaluate, getPath, mergeConfig, missingRequired, promptPills, promptSheetGroups, promptThemes, setPath, surfacesFromClients,
  type CatalogField, type CatalogGroup, type Json, type PromptCatalog, type PromptConfig, type PromptTheme,
} from './promptCatalog.ts';
import { promptHasSecrets, promptSecret } from './promptStore.ts';

const ON_OFF = [{ id: 'on', label: 'On' }, { id: 'off', label: 'Off' }];
const DROP_GROUP = new Set(['repository', 'variables', 'surfaces', 'theme', 'checks', 'logs', 'integrations', 'documentation', 'providers', 'store']);

const sectionIcons: Record<string, string[]> = {
  scm: ['M4 7h16v12H4z', 'M8 7V5a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2'],
  env: ['M8 6h13', 'M8 12h13', 'M8 18h13', 'M3 6h.01', 'M3 12h.01', 'M3 18h.01'],
  ui: ['M12 3v3', 'M18.5 5.5 16 8', 'M21 12h-3', 'M5.5 5.5 8 8', 'M3 12h3', 'M8 16l-3 5h14l-3-5', 'M9 16h6'],
  data: ['M12 3c4.4 0 8 1.3 8 3s-3.6 3-8 3-8-1.3-8-3 3.6-3 8-3z', 'M4 6v6c0 1.7 3.6 3 8 3s8-1.3 8-3V6', 'M4 12v6c0 1.7 3.6 3 8 3s8-1.3 8-3v-6'],
  auth: ['M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2', 'M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8z', 'M22 21v-2a4 4 0 0 0-3-3.87', 'M16 3.13a4 4 0 0 1 0 7.75'],
  quality: ['M12 3 4 7v6c0 5 3.4 7.7 8 9 4.6-1.3 8-4 8-9V7z', 'm9 12 2 2 4-4'],
  logs: ['M14 3H6a2 2 0 0 0-2 2v14a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V9z', 'M14 3v6h6', 'M8 13h8', 'M8 17h5'],
  integrations: ['M12 3v4', 'M8 7h8v4H8z', 'M4 13h6v6H4z', 'M14 13h6v6h-6z'],
  docs: ['M8 4h9a2 2 0 0 1 2 2v14H8a2 2 0 0 1-2-2V6a2 2 0 0 1 2-2z', 'M6 8H5a2 2 0 0 0-2 2v10a2 2 0 0 0 2 2h11'],
  ship: ['M3 7h18v12H3z', 'M3 7l3-4h12l3 4', 'M12 11v5', 'M9 14h6'],
};

export function SectionIcon({ id }: { id: string }) {
  const paths = sectionIcons[id] ?? sectionIcons.docs;
  return <svg className="prompts-section-glyph" viewBox="0 0 24 24" aria-hidden="true">{paths.map(d => <path key={d} d={d} />)}</svg>;
}

function asPreview(theme: PromptTheme): Record<string, Json> {
  return theme.preview ?? {};
}

function previewColor(preview: Record<string, Json>, key: string, fallback: string): string {
  const value = preview[key];
  if (typeof value === 'string' && value) return value;
  if (Array.isArray(value) && typeof value[0] === 'string') return value[0];
  return fallback;
}

function previewNumber(preview: Record<string, Json>, key: string, fallback: number): number {
  const value = preview[key];
  return typeof value === 'number' && Number.isFinite(value) ? value : fallback;
}

function showGroupTitle(componentLabel: string, group: CatalogGroup): boolean {
  const title = group.title.trim().toLowerCase();
  return title !== componentLabel.trim().toLowerCase() && !DROP_GROUP.has(title);
}

function showFieldLabel(field: CatalogField, group: CatalogGroup, componentLabel: string): boolean {
  const label = field.label.trim().toLowerCase();
  return label !== group.title.trim().toLowerCase() && label !== componentLabel.trim().toLowerCase();
}

function fieldOptions(field: CatalogField, config: PromptConfig) {
  const options = field.options ?? [];
  if (!field.options_from) return options;
  const allowed = new Set(asList(getPath(config, field.options_from)));
  return options.filter(option => allowed.has(option.id));
}

export function PromptProjectDialog({ componentID, config, catalog, noteID, onClose, onChange, onSecret }: {
  componentID: string;
  config: PromptConfig;
  catalog: PromptCatalog;
  noteID: string;
  onClose: () => void;
  onChange: (config: PromptConfig) => void;
  onSecret: (path: string, value: string) => void;
}) {
  const pills = promptPills(catalog);
  const [currentID, setCurrentID] = useState(componentID);
  const [draft, setDraft] = useState(() => mergeConfig(config));
  const component = catalog.components.find(item => item.id === currentID) ?? pills[0];
  const hasSecret = promptHasSecrets(noteID);
  const missing = missingRequired(draft, hasSecret, catalog);
  const update = (key: string, value: Json) => {
    const next = mergeConfig(draft);
    setPath(next, key, value);
    if (key === 'ship.clients') setPath(next, 'ui.surfaces', surfacesFromClients(asList(value)));
    setDraft(next);
  };

  useEffect(() => {
    const onKey = (event: KeyboardEvent) => { if (event.key === 'Escape') onClose(); };
    document.addEventListener('keydown', onKey);
    return () => document.removeEventListener('keydown', onKey);
  }, [onClose]);

  const tabMissing = (id: string) => {
    const keys = new Set(promptSheetGroups(id, catalog).flatMap(group => group.fields.map(field => field.key)));
    return missing.filter(key => keys.has(key)).length;
  };

  if (!component) return null;
  const groups = promptSheetGroups(currentID, catalog).filter(group => evaluate(group.visible_when, draft));

  return (
    <div className="prompts-sheet" role="dialog" aria-modal="true" aria-label="Project" onClick={onClose}>
      <div className="prompts-sheet-card panel" onClick={event => event.stopPropagation()}>
        <div className="prompts-project-head">
          <h3>Project</h3>
          <button type="button" className="prompts-button accent" onClick={() => { onChange(draft); onClose(); }}>Done</button>
        </div>
        <div className="prompts-project">
          <div className="prompts-project-rail" role="tablist" aria-label="Project sections">
            {pills.map(item => {
              const on = item.id === currentID;
              const count = tabMissing(item.id);
              return (
                <button type="button" key={item.id} role="tab" id={`prompts-tab-${item.id}`} aria-selected={on} aria-controls="prompts-project-panel" className={`prompts-project-tab${on ? ' on' : ''}`} onClick={() => setCurrentID(item.id)}>
                  <SectionIcon id={item.id} />
                  <span>{item.label}</span>
                  {count > 0 && <em>{count}</em>}
                </button>
              );
            })}
          </div>
          <div className="prompts-project-body" id="prompts-project-panel" role="tabpanel" aria-labelledby={`prompts-tab-${currentID}`}>
            <p className="prompts-muted">{component.description}</p>
            <div className="prompts-project-grid">
              {groups.map(group => (
                <GroupBlock key={group.id} group={group} componentLabel={component.label} config={draft} noteID={noteID} onChange={update} onSecret={onSecret} />
              ))}
            </div>
          </div>
        </div>
        <div className="prompts-project-foot">
          {missing.length > 0
            ? <p className="prompts-muted">{missing.length} required {missing.length === 1 ? 'field is' : 'fields are'} still empty.</p>
            : <p className="prompts-muted">All required fields are filled.</p>}
        </div>
      </div>
    </div>
  );
}

function GroupBlock({ group, componentLabel, config, noteID, onChange, onSecret }: {
  group: CatalogGroup;
  componentLabel: string;
  config: PromptConfig;
  noteID: string;
  onChange: (key: string, value: Json) => void;
  onSecret: (path: string, value: string) => void;
}) {
  const fields = group.fields.filter(field => evaluate(field.visible_when, config) && !(field.options_from && fieldOptions(field, config).length === 0));
  const setup = (group.instructions?.length ?? 0) > 0 || (group.links?.length ?? 0) > 0;
  return (
    <section className="prompts-group">
      {showGroupTitle(componentLabel, group) && <h4>{group.title}</h4>}
      {group.description && <p className="prompts-muted">{group.description}</p>}
      {setup && (
        <details className="prompts-setup">
          <summary>Setup</summary>
          {group.instructions && group.instructions.length > 0 && <ol>{group.instructions.map(step => <li key={step}>{step}</li>)}</ol>}
          {group.links?.map(link => link.kind === 'oauth_helper'
            ? <p key={link.label} className="prompts-muted">{link.label} runs on the Mac.</p>
            : <p key={link.label}><a href={link.url} target="_blank" rel="noreferrer">{link.label}</a></p>)}
        </details>
      )}
      {fields.map(field => (
        <Field key={field.key} field={field} group={group} componentLabel={componentLabel} config={config} noteID={noteID} onChange={onChange} onSecret={onSecret} />
      ))}
    </section>
  );
}

function Field({ field, group, componentLabel, config, noteID, onChange, onSecret }: {
  field: CatalogField;
  group: CatalogGroup;
  componentLabel: string;
  config: PromptConfig;
  noteID: string;
  onChange: (key: string, value: Json) => void;
  onSecret: (path: string, value: string) => void;
}) {
  const value = getPath(config, field.key);
  const labeled = field.kind === 'boolean' || showFieldLabel(field, group, componentLabel);
  const help = field.hint || field.description;
  const options = fieldOptions(field, config);
  const wrap = (control: ReactNode, span = false) => (
    <div className={`prompts-field${span ? ' prompts-span' : ''}`}>
      {labeled && <span>{field.label}</span>}
      {control}
      {help && <p className="prompts-muted">{help}</p>}
    </div>
  );

  if (field.key === 'ui.theme') {
    const selected = typeof value === 'string' ? value : promptThemes[0]?.id ?? '';
    const density = String(getPath(config, 'ui.density') ?? 'compact');
    const accent = typeof getPath(config, 'ui.accent_override') === 'string' ? String(getPath(config, 'ui.accent_override')) : '';
    return (
      <div className="prompts-field prompts-span">
        <div className="prompts-theme-gallery" role="listbox" aria-label={field.label}>
          {promptThemes.map(item => (
            <button type="button" key={item.id} role="option" aria-selected={item.id === selected} aria-label={item.label} className={`prompts-theme-card${item.id === selected ? ' on' : ''}`} onClick={() => onChange(field.key, item.id)}>
              <ThemeSample theme={item} density={density} accentOverride={accent} />
            </button>
          ))}
        </div>
      </div>
    );
  }

  if (field.kind === 'color' || field.key === 'ui.accent_override') {
    const current = typeof value === 'string' ? value : '';
    return wrap(
      <div className="prompts-swatches" role="listbox" aria-label={field.label}>
        <button type="button" role="option" aria-selected={!current} aria-label="Theme default" className={`prompts-swatch default${!current ? ' on' : ''}`} onClick={() => onChange(field.key, null)} />
        {options.map(option => (
          <button type="button" key={option.id} role="option" aria-selected={current.toLowerCase() === option.id.toLowerCase()} aria-label={option.label} className={`prompts-swatch${current.toLowerCase() === option.id.toLowerCase() ? ' on' : ''}`} style={{ background: option.id }} onClick={() => onChange(field.key, option.id)} />
        ))}
        <input type="color" aria-label="Custom accent" value={/^#[0-9a-fA-F]{6}$/.test(current) ? current : '#c45c26'} onChange={event => onChange(field.key, event.target.value)} />
        <input aria-label="Accent hex" placeholder={field.placeholder ?? '#RRGGBB'} value={current} onChange={event => onChange(field.key, event.target.value || null)} />
      </div>,
      true,
    );
  }

  if (field.kind === 'secret') {
    return wrap(<input type="password" aria-label={field.label} defaultValue={promptSecret(noteID, field.key)} onBlur={event => onSecret(field.key, event.target.value)} />);
  }
  if (field.kind === 'boolean') {
    return wrap(<ButtonGroup label={field.label} options={ON_OFF} selected={[value === true ? 'on' : 'off']} onPick={id => onChange(field.key, id === 'on')} />, true);
  }
  if (field.kind === 'select') {
    const sample = field.key === 'ui.density' ? densitySample : undefined;
    return wrap(<ButtonGroup label={field.label} options={options} selected={typeof value === 'string' ? [value] : []} sample={sample} onPick={id => onChange(field.key, id)} />, true);
  }
  if (field.kind === 'multiselect') {
    const selected = asList(value);
    const exclusive = (id: string) => options.find(option => option.id === id)?.exclusive === true;
    return wrap(<ButtonGroup label={field.label} options={options} selected={selected} multiple onPick={id => {
      if (selected.includes(id)) onChange(field.key, selected.filter(item => item !== id));
      else onChange(field.key, exclusive(id) ? [id] : [...selected.filter(item => !exclusive(item)), id]);
    }} />, true);
  }
  if (field.kind === 'number') {
    return wrap(<input type="number" aria-label={field.label} value={typeof value === 'number' ? value : 0} onChange={event => onChange(field.key, Number(event.target.value))} />);
  }
  if (field.kind === 'envlist') {
    return <EnvTable field={field} config={config} noteID={noteID} onChange={onChange} onSecret={onSecret} />;
  }
  if (field.kind === 'list') {
    const rows = Array.isArray(value) ? value.filter((item): item is string => typeof item === 'string') : [];
    return wrap(<textarea aria-label={field.label} value={rows.join('\n')} onChange={event => onChange(field.key, event.target.value.split('\n').map(line => line.trim()).filter(Boolean))} />, true);
  }
  return wrap(<input aria-label={field.label} value={typeof value === 'string' ? value : ''} placeholder={field.placeholder ?? ''} onChange={event => onChange(field.key, event.target.value)} />);
}

/** One setting's choices. Every label stays on one line, so a list too long for one row wraps into even rows. */
function ButtonGroup({ label, options, selected, multiple = false, sample, onPick }: {
  label: string;
  options: { id: string; label: string }[];
  selected: string[];
  multiple?: boolean;
  sample?: (id: string) => ReactNode;
  onPick: (id: string) => void;
}) {
  const ref = useRef<HTMLDivElement>(null);
  const [columns, setColumns] = useState(options.length || 1);
  const labels = options.map(option => option.label).join('\n');
  useLayoutEffect(() => {
    const group = ref.current;
    if (!group) return;
    const fit = () => {
      // Buttons stretch to fill their column. Letting go of that for a moment gives the width each one needs.
      group.style.justifyItems = 'start';
      const widths = Array.from(group.children, button => button.getBoundingClientRect().width);
      group.style.justifyItems = '';
      setColumns(groupColumns(widths, group.getBoundingClientRect().width, parseFloat(getComputedStyle(group).columnGap)));
    };
    fit();
    const observer = new ResizeObserver(fit);
    observer.observe(group);
    return () => observer.disconnect();
  }, [labels]);
  return (
    <div ref={ref} className="prompts-button-group" role={multiple ? 'group' : 'radiogroup'} aria-label={label} style={{ gridTemplateColumns: `repeat(${columns}, minmax(max-content, 1fr))` }}>
      {options.map(option => {
        const on = selected.includes(option.id);
        return (
          <button type="button" key={option.id} role={multiple ? 'checkbox' : 'radio'} aria-checked={on} className={`${sample ? 'prompts-density-card' : 'prompts-choice'}${on ? ' on' : ''}`} onClick={() => onPick(option.id)}>
            {sample?.(option.id)}
            {option.label}
          </button>
        );
      })}
    </div>
  );
}

function densitySample(id: string) {
  return <span className={`prompts-density-sample ${id}`} aria-hidden="true"><i /><i /><i /></span>;
}

function EnvTable({ field, config, noteID, onChange, onSecret }: {
  field: CatalogField;
  config: PromptConfig;
  noteID: string;
  onChange: (key: string, value: Json) => void;
  onSecret: (path: string, value: string) => void;
}) {
  const rows = Array.isArray(getPath(config, field.key)) ? getPath(config, field.key) as { name?: string; value?: string | null; secret?: boolean }[] : [];
  const [revealed, setRevealed] = useState<Record<number, boolean>>({});
  return (
    <div className="prompts-field prompts-span">
      {rows.length === 0
        ? <button type="button" className="prompts-button" onClick={() => onChange(field.key, [{ name: '', value: '', secret: false }])}>Add variable</button>
        : (
          <table className="prompts-env-table">
            <thead><tr><th>Name</th><th>Value</th><th>Secret</th><th></th><th></th></tr></thead>
            <tbody>
              {rows.map((row, index) => (
                <tr key={index}>
                  <td><input aria-label="Env name" value={row.name ?? ''} onChange={event => {
                    const next = rows.map((item, i) => i === index ? { ...item, name: event.target.value } : item);
                    onChange(field.key, next);
                  }} /></td>
                  <td>
                    {row.secret && !revealed[index]
                      ? <input type="password" aria-label="Env secret" defaultValue={promptSecret(noteID, `env.${row.name ?? ''}`)} onBlur={event => onSecret(`env.${row.name ?? ''}`, event.target.value)} />
                      : row.secret
                        ? <input aria-label="Env secret" defaultValue={promptSecret(noteID, `env.${row.name ?? ''}`)} onBlur={event => onSecret(`env.${row.name ?? ''}`, event.target.value)} />
                        : <input aria-label="Env value" value={row.value ?? ''} onChange={event => {
                          const next = rows.map((item, i) => i === index ? { ...item, value: event.target.value } : item);
                          onChange(field.key, next);
                        }} />}
                  </td>
                  <td><label className="check"><input type="checkbox" aria-label="Secret" checked={!!row.secret} onChange={event => {
                    const next = rows.map((item, i) => i === index ? { ...item, secret: event.target.checked, value: event.target.checked ? null : item.value } : item);
                    onChange(field.key, next);
                  }} />Secret</label></td>
                  <td>{row.secret && <button type="button" className="prompts-button" aria-label={revealed[index] ? 'Hide secret' : 'Show secret'} onClick={() => setRevealed(current => ({ ...current, [index]: !current[index] }))}>{revealed[index] ? 'Hide' : 'Show'}</button>}</td>
                  <td><button type="button" className="prompts-button" aria-label="Remove variable" onClick={() => onChange(field.key, rows.filter((_, i) => i !== index))}>×</button></td>
                </tr>
              ))}
            </tbody>
          </table>
        )}
      {rows.length > 0 && <button type="button" className="prompts-button" onClick={() => onChange(field.key, [...rows, { name: '', value: '', secret: false }])}>Add variable</button>}
    </div>
  );
}

function ThemeSample({ theme, density, accentOverride }: { theme: PromptTheme; density: string; accentOverride: string }) {
  const preview = asPreview(theme);
  const accent = accentOverride || previewColor(preview, 'accent', '#5B6CFF');
  const onAccent = previewColor(preview, 'on_accent', '#ffffff');
  const pad = density === 'spacious' ? 28 : density === 'comfortable' ? 20 : 12;
  const radius = previewNumber(preview, 'radius', 8);
  const control = previewNumber(preview, 'control_radius', radius);
  const font = preview.font === 'mono' || preview.font === 'pixel' ? 'ui-monospace, monospace' : preview.font === 'serif' || preview.font === 'hand' ? 'ui-serif, serif' : 'ui-sans-serif, system-ui';
  const deco = typeof preview.decoration === 'string' ? preview.decoration : 'none';
  return (
    <span
      className={`prompts-theme-sample deco-${deco}`}
      style={{
        background: previewColor(preview, 'background', '#ffffff'),
        color: previewColor(preview, 'text', '#111111'),
        border: `${Math.max(1, previewNumber(preview, 'border_width', 1))}px solid ${previewColor(preview, 'border', '#111111')}`,
        borderRadius: radius,
        fontFamily: font,
        padding: pad,
        textTransform: preview.uppercase === true ? 'uppercase' : 'none',
      }}
    >
      <span className="prompts-theme-nav" style={{ background: accent, color: onAccent, borderRadius: Math.min(control, 12) }}>Nav</span>
      <span className="prompts-theme-heading">{theme.label}</span>
      <span className="prompts-theme-body" style={{ color: previewColor(preview, 'muted', '#666666') }}>Body line</span>
      <span className="prompts-theme-cardlet" style={{ background: previewColor(preview, 'surface', '#ffffff'), borderColor: previewColor(preview, 'border', '#111111'), borderRadius: radius }}>
        <span className="prompts-theme-desc" style={{ color: previewColor(preview, 'muted', '#666666') }}>{theme.summary}</span>
        <span className="prompts-theme-go" style={{ background: accent, color: onAccent, borderRadius: Math.min(control, 12) }}>Go</span>
      </span>
    </span>
  );
}
