import { useEffect, useMemo, useRef, useState } from 'react';
import type { Note } from './library.ts';
import { RenderedEditor } from './RenderedEditor.tsx';
import { SourceEditor } from './SourceEditor.tsx';
import {
  catalogFor, emptyIdentities, getPath, mergeConfig, missingRequired, promptPills, promptSheetGroups, setPath, summaries,
  type PromptConfig, type PromptIdentities,
} from './promptCatalog.ts';
import { PromptProjectDialog, SectionIcon } from './PromptProjectDialog.tsx';
import { compilePrompt, promptNoteBody, readPromptNote, type PromptContext } from './promptProject.ts';
import { promptConfig, promptHasSecrets, promptSecret, savePromptConfig, savePromptSecret, subscribePrompts } from './promptStore.ts';
import { untitledPrompt } from './prompts.ts';
import { subscribeAICredentials, type AIProvider } from './aiCredentials.ts';
import { apiOptions, openAISettings, savedKeys, withSelectedOption, type PromptAIOption } from './promptAI.ts';
import { listProviderModels, optimizePrompt } from './promptOptimize.ts';
import type { TicketDB } from './describe.ts';

type Props = {
  notes: Note[];
  identities?: PromptIdentities;
  ticketDB?: TicketDB | null;
  onSave: (note: Note, title: string, instructions: string, context: PromptContext[]) => void;
  onCreate: (title?: string, body?: string, config?: PromptConfig) => void | Promise<void>;
  onDelete: (note: Note) => void;
  onCopy: (text: string) => Promise<boolean>;
  onConfig: (noteId: string, config: PromptConfig) => void;
  onSecret: (noteId: string, path: string, value: string) => void;
};

export function PromptsView({ notes, identities = emptyIdentities, ticketDB = null, onSave, onCreate, onDelete, onCopy, onConfig, onSecret }: Props) {
  const ordered = useMemo(() => [...notes].sort((a, b) => readPromptNote(a).title.localeCompare(readPromptNote(b).title)), [notes]);
  const [selectedID, setSelectedID] = useState(ordered[0]?.id ?? '');
  const selected = ordered.find(note => note.id === selectedID) ?? ordered[0];
  const [title, setTitle] = useState(ordered[0] ? '' : untitledPrompt);
  const [instructions, setInstructions] = useState('');
  const [context, setContext] = useState<PromptContext[]>([]);
  const [source, setSource] = useState(() => localStorage.getItem('dear.renderMarkdown') === '0');
  const [open, setOpen] = useState('');
  const [copy, setCopy] = useState<'idle' | 'copied' | 'failed'>('idle');
  const [tick, setTick] = useState(0);
  const [models, setModels] = useState<PromptAIOption[]>([]);
  const [pickedModel, setPickedModel] = useState('');
  const [optimizeStatus, setOptimizeStatus] = useState('');
  const [launchStatus, setLaunchStatus] = useState('');
  const [uploadOpen, setUploadOpen] = useState(false);
  const loaded = useRef('');
  const knownIDs = useRef<string[] | null>(null);
  const creating = useRef(false);
  const fileInput = useRef<HTMLInputElement>(null);
  const folderInput = useRef<HTMLInputElement>(null);
  const catalog = useMemo(() => catalogFor(identities), [identities]);

  useEffect(() => subscribePrompts(() => setTick(value => value + 1)), []);
  useEffect(() => subscribeAICredentials(() => setTick(value => value + 1)), []);
  useEffect(() => {
    const keys = savedKeys();
    const next = apiOptions(keys, {});
    setModels(next);
    if (!ticketDB) return;
    let stop = false;
    void Promise.all((Object.keys(keys) as AIProvider[]).map(async (provider): Promise<[AIProvider, string[]]> => {
      try { return [provider, await listProviderModels(ticketDB, provider)]; }
      catch { return [provider, []]; }
    })).then(rows => {
      if (stop) return;
      const live: Partial<Record<AIProvider, string[]>> = {};
      for (const [provider, ids] of rows) if (ids.length) live[provider] = ids;
      setModels(apiOptions(keys, live));
    });
    return () => { stop = true; };
  }, [ticketDB, tick]);
  const config = selected ? promptConfig(selected.id) : mergeConfig({});
  const savedModel = String(getPath(config, 'model.model_id') ?? '');
  useEffect(() => {
    if (savedModel) setPickedModel(savedModel);
    else if (!pickedModel && models[0] && selected) {
      setPickedModel(models[0].id);
      const next = mergeConfig(config);
      setPath(next, 'model.model_id', models[0].id);
      onConfig(selected.id, next);
    }
  }, [savedModel, models, selected?.id]);

  useEffect(() => {
    const ids = ordered.map(note => note.id);
    const added = knownIDs.current ? ids.find(id => !knownIDs.current!.includes(id)) : undefined;
    knownIDs.current = ids;
    if (added) {
      loaded.current = '';
      creating.current = false;
      setSelectedID(added);
    }
  }, [ordered]);

  useEffect(() => {
    if (!selected || selected.partial) return;
    const stamp = `${selected.id}\0${selected.body}`;
    if (loaded.current === stamp) return;
    const note = readPromptNote(selected);
    loaded.current = stamp;
    setTitle(note.title);
    setInstructions(note.instructions);
    setContext(note.context);
  }, [selected]);

  useEffect(() => {
    if (selected && !ordered.some(note => note.id === selected.id)) setSelectedID(ordered[0]?.id ?? '');
  }, [ordered, selected]);

  useEffect(() => {
    if (selected || ordered.length > 0) return;
    setTitle(current => current.trim() ? current : untitledPrompt);
    setInstructions('');
    setContext([]);
  }, [ordered.length, selected]);

  const hasSecret = selected ? promptHasSecrets(selected.id) : {};
  const missing = missingRequired(config, hasSecret, catalog);
  const lines = summaries(config);
  const compiled = selected ? compilePrompt(config, title || untitledPrompt, instructions, context, identities) : '';
  void tick;

  const saveNote = () => {
    if (!selected) return;
    const body = promptNoteBody(title, instructions, context);
    loaded.current = `${selected.id}\0${body}`;
    onSave(selected, title, instructions, context);
  };

  const changeConfig = (next: PromptConfig) => {
    if (!selected) return;
    savePromptConfig(selected.id, next);
    onConfig(selected.id, next);
  };

  const select = (id: string) => {
    saveNote();
    loaded.current = '';
    setSelectedID(id);
  };

  const draftName = () => {
    const name = title.trim();
    return name || untitledPrompt;
  };

  const nameEmptyPrompt = async () => {
    if (selected || creating.current) return;
    const name = title.trim();
    if (!name || name === untitledPrompt) return;
    creating.current = true;
    try { await onCreate(name); }
    finally { creating.current = false; }
  };

  const openMenus = (id: string) => {
    saveNote();
    if (!selected) {
      creating.current = true;
      void Promise.resolve(onCreate(draftName())).finally(() => { creating.current = false; });
    }
    setOpen(id);
  };

  const addContextUrl = () => {
    const value = window.prompt('URL')?.trim();
    if (!value) return;
    setContext(rows => rows.some(item => item.kind === 'link' && item.value === value) ? rows : [...rows, { kind: 'link', value }]);
  };

  const addUploadedContext = (files: FileList | null, folder: boolean) => {
    if (!files?.length) return;
    if (folder) {
      const name = files[0]?.webkitRelativePath.split('/')[0] || files[0]?.name;
      if (name) setContext(rows => rows.some(item => item.kind === 'folder' && item.value === name) ? rows : [...rows, { kind: 'folder', value: name }]);
      return;
    }
    const names = [...files].map(file => file.name).filter(Boolean);
    setContext(rows => {
      const next = [...rows];
      for (const name of names) if (!next.some(item => item.kind === 'document' && item.value === name)) next.push({ kind: 'document', value: name });
      return next;
    });
  };

  const urlCount = context.filter(item => item.kind === 'link' || item.kind === 'api-doc').length;
  const fileCount = context.filter(item => item.kind === 'document' || item.kind === 'folder').length;

  return (
    <div className="prompts">
      <div className="prompts-tabbar" role="tablist" aria-label="Prompts">
        <div className="prompts-tab-strip">
          {ordered.map(note => {
            const name = note.id === selected?.id ? (title || untitledPrompt) : readPromptNote(note).title;
            const on = note.id === selected?.id;
            return (
              <div key={note.id} className={`prompts-tab${on ? ' selected' : ''}`}>
                <button type="button" role="tab" aria-selected={on} className="prompts-tab-label" onClick={() => select(note.id)}>{name}</button>
                <button type="button" className="prompts-tab-close" aria-label={`Close ${name}`} onClick={() => onDelete(note)}>×</button>
              </div>
            );
          })}
        </div>
        <button type="button" className="prompts-button prompts-tab-new" onClick={() => { saveNote(); onCreate(); }}>New prompt</button>
      </div>
      <section className="panel prompts-editor">
        {ordered.length === 0 && <p className="prompts-muted">No prompts yet. Name Untitled prompt to create one.</p>}
        <input className="prompts-title" aria-label="Prompt title" placeholder={untitledPrompt} value={title} onChange={event => setTitle(event.target.value)} onBlur={() => { if (selected) saveNote(); else void nameEmptyPrompt(); }} onKeyDown={event => { if (event.key === 'Enter') { event.preventDefault(); event.currentTarget.blur(); } }} />
        <div className="prompts-toolbar">
          {promptPills(catalog).map(component => {
            const keys = new Set(promptSheetGroups(component.id, catalog).flatMap(group => group.fields.map(field => field.key)));
            const count = missing.filter(key => keys.has(key)).length;
            return <button type="button" key={component.id} className="prompts-chip" onClick={() => openMenus(component.id)}>
              <strong><SectionIcon id={component.id} />{component.label}</strong>
              <span>{lines[component.id] ?? component.description}</span>
              {count > 0 && <em>{count}</em>}
            </button>;
          })}
        </div>
        <div className="prompts-actions">
          <button type="button" className="prompts-button" onClick={() => setSource(value => !value)}>{source ? 'Show rendered' : 'Show source'}</button>
          {selected && <button type="button" className="prompts-button danger" onClick={() => onDelete(selected)}>Delete prompt</button>}
          <button type="button" className="prompts-button" disabled={!selected} onClick={saveNote}>Save prompt</button>
        </div>
        <div className="prompts-body" aria-label="Instructions">
          {source
            ? <SourceEditor value={instructions} grammarEnabled={false} onChange={setInstructions} />
            : <RenderedEditor body={instructions} onChange={setInstructions} />}
        </div>
      </section>
      <section className="panel prompts-fill" aria-label="Compiled prompt">
        <h3>Compiled prompt</h3>
        {missing.length > 0 && <p className="prompts-muted">{missing.length} required {missing.length === 1 ? 'field is' : 'fields are'} still empty.</p>}
        <pre className="prompts-preview" aria-label="Compiled prompt">{compiled}</pre>
        <button type="button" className="prompts-button accent" disabled={!selected || !compiled.trim()} onClick={() => {
          void onCopy(compiled).then(ok => {
            setCopy(ok ? 'copied' : 'failed');
            window.setTimeout(() => setCopy('idle'), 1200);
          });
        }}>{copy === 'copied' ? 'Copied' : copy === 'failed' ? 'Copy failed' : 'Copy'}</button>
      </section>
      <div className="prompts-dock" role="toolbar" aria-label="Prompt tools">
        <button type="button" className="prompts-button prompts-dock-icon" disabled={!selected} onClick={() => setLaunchStatus('Launch runs on the Mac.')}><DockIcon name="launch" />Launch</button>
        <button type="button" className="prompts-button prompts-dock-icon" disabled={!selected || !ticketDB || models.length === 0 || optimizeStatus === 'Optimizing…'} onClick={() => {
          if (!selected || !ticketDB) return;
          const modelID = pickedModel || savedModel || models[0]?.id || '';
          if (!modelID) { setOptimizeStatus('Connect an AI provider in Settings.'); return; }
          setOptimizeStatus('Optimizing…');
          void optimizePrompt(ticketDB, modelID, compiled).then(async rewritten => {
            const name = `${title || 'Untitled prompt'} optimized`;
            const body = `${promptNoteBody(name, rewritten, [{ kind: 'document', value: 'Reference context' }])}\n## Reference context\n\n${compiled}\n`;
            await onCreate(name, body, config);
            setOptimizeStatus('Opened the optimized prompt');
          }).catch(error => setOptimizeStatus(error instanceof Error ? error.message : 'Optimize failed.'));
        }}><DockIcon name="optimize" />Optimize</button>
        <select aria-label="Optimize model" value={pickedModel || savedModel} disabled={!selected || models.length === 0} onChange={event => {
          if (!selected) return;
          const value = event.target.value;
          setPickedModel(value);
          const next = mergeConfig(config);
          setPath(next, 'model.model_id', value);
          savePromptConfig(selected.id, next);
          onConfig(selected.id, next);
        }}>
          {models.length === 0
            ? <option value="">No model</option>
            : withSelectedOption(models, pickedModel || savedModel).map(option => <option key={option.id} value={option.id}>{option.label}</option>)}
        </select>
        {models.length === 0 && <button type="button" className="prompts-settings-link" onClick={openAISettings}>Connect AI in Settings</button>}
        <div className="prompts-split">
          <button type="button" className="prompts-dock-icon" disabled={!selected} onClick={addContextUrl}><DockIcon name="url" />Add URL</button>
          {urlCount > 0 && <span className="prompts-split-count" aria-label={`${urlCount} ${urlCount === 1 ? 'URL' : 'URLs'}`}>{urlCount}</span>}
        </div>
        <div className="prompts-dock-upload">
          <div className="prompts-split">
            <button type="button" className="prompts-dock-icon" disabled={!selected} aria-expanded={uploadOpen} onClick={() => setUploadOpen(open => !open)}><DockIcon name="files" />Add files or folder</button>
            {fileCount > 0 && <span className="prompts-split-count" aria-label={`${fileCount} ${fileCount === 1 ? 'file' : 'files'}`}>{fileCount}</span>}
          </div>
          {uploadOpen && <div className="prompts-dock-upload-menu">
            <button type="button" className="prompts-button" onClick={() => { setUploadOpen(false); fileInput.current?.click(); }}>Choose files</button>
            <button type="button" className="prompts-button" onClick={() => { setUploadOpen(false); folderInput.current?.click(); }}>Choose folder</button>
          </div>}
          <input ref={fileInput} type="file" hidden multiple aria-label="Context files" onChange={event => { addUploadedContext(event.currentTarget.files, false); event.currentTarget.value = ''; }} />
          <input ref={element => { folderInput.current = element; element?.setAttribute('webkitdirectory', ''); }} type="file" hidden multiple aria-label="Context folder" onChange={event => { addUploadedContext(event.currentTarget.files, true); event.currentTarget.value = ''; }} />
        </div>
        {context.map((item, index) => <span key={`${item.kind}-${item.value}`} className="prompts-chip">{item.value}<button type="button" aria-label={`Remove ${item.value}`} onClick={() => setContext(rows => rows.filter((_, i) => i !== index))}>×</button></span>)}
        {(launchStatus || optimizeStatus) && <span className="prompts-muted" role="status">{launchStatus || optimizeStatus}</span>}
      </div>
      {open && selected && <PromptProjectDialog
        componentID={open}
        config={config}
        catalog={catalog}
        noteID={selected.id}
        onClose={() => setOpen('')}
        onChange={changeConfig}
        onSecret={(path, value) => { savePromptSecret(selected.id, path, value); onSecret(selected.id, path, value); }}
      />}
    </div>
  );
}

const dockIcons = {
  launch: ['M4.5 16.5c-1.5 1.26-2 5-2 5s3.74-.5 5-2c.71-.84.7-2.13-.09-2.91a2.18 2.18 0 0 0-2.91-.09z', 'm12 15-3-3a22 22 0 0 1 2-3.95A12.88 12.88 0 0 1 22 2c0 2.72-.78 7.5-6 11a22.35 22.35 0 0 1-4 2z', 'M9 12H4s.55-3.03 2-4c1.62-1.08 5 0 5 0', 'M12 15v5s3.03-.55 4-2c1.08-1.62 0-5 0-5'],
  optimize: ['m12 3-1.9 5.8a2 2 0 0 1-1.3 1.3L3 12l5.8 1.9a2 2 0 0 1 1.3 1.3L12 21l1.9-5.8a2 2 0 0 1 1.3-1.3L21 12l-5.8-1.9a2 2 0 0 1-1.3-1.3L12 3Z'],
  url: ['M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71', 'M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71'],
  files: ['M20 20a2 2 0 0 0 2-2V8a2 2 0 0 0-2-2h-7.9a2 2 0 0 1-1.69-.9L9.6 3.9A2 2 0 0 0 7.93 3H4a2 2 0 0 0-2 2v13a2 2 0 0 0 2 2Z'],
} as const;

function DockIcon({ name }: { name: keyof typeof dockIcons }) {
  return <svg className="prompts-dock-glyph" viewBox="0 0 24 24" aria-hidden="true">{dockIcons[name].map(d => <path key={d} d={d} />)}</svg>;
}
