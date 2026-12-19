import { useEffect, useMemo, useRef, useState, type PointerEvent as ReactPointerEvent } from 'react';
import type { Note } from './library.ts';
import { bleed, bodyColors, bodyHex, designBody, emptyDesign, fullBleed, layerContains, layerCorners, letter, readDesign, seam, sheetSlots, solidBackgroundMask, subjectMask, trim, type Design, type Layer } from './lightr.ts';
import { mountLighter, startingPose, type LighterHandle, type LighterPose } from './lightrPreview.ts';

type Props = {
  notes: Note[];
  onSave: (note: Note, title: string, design: Design) => void;
  onCreate: () => void;
  onDelete: (note: Note) => void;
};

type Drag = { id: string; mode: 'move' | 'scale' | 'rotate'; startX: number; startY: number; layer: Layer };

export function LightrView({ notes, onSave, onCreate, onDelete }: Props) {
  const [selectedID, setSelectedID] = useState(notes[0]?.id ?? '');
  const selected = notes.find(note => note.id === selectedID) ?? notes[0];
  const [title, setTitle] = useState('Untitled wrap');
  const [design, setDesign] = useState<Design>(emptyDesign());
  const [layerID, setLayerID] = useState<string | null>(null);
  const [workspace, setWorkspace] = useState<'studio' | 'sheet'>('studio');
  const [showBleed, setShowBleed] = useState(true);
  const [showSeam, setShowSeam] = useState(true);
  const [inspect, setInspect] = useState<[number, number] | null>(null);
  const [pose, setPose] = useState<LighterPose>(startingPose);
  const [slots, setSlots] = useState<(string | null)[]>(Array(6).fill('active'));
  const [error, setError] = useState('');
  const [undo, setUndo] = useState<Design[]>([]);
  const [frame, setFrame] = useState(0);
  const loaded = useRef('');
  const art = useRef<HTMLCanvasElement | null>(null);
  const preview = useRef<HTMLCanvasElement | null>(null);
  const artHost = useRef<HTMLDivElement | null>(null);
  const previewHost = useRef<HTMLDivElement | null>(null);
  const lighter = useRef<LighterHandle | null>(null);
  const drag = useRef<Drag | null>(null);
  const orbit = useRef<{ x: number; y: number; travel: number } | null>(null);
  const images = useRef(new Map<string, HTMLImageElement>());
  const addImageRef = useRef<(file: Blob, name: string) => Promise<void>>(async () => {});

  useEffect(() => {
    if (!selected || selected.partial) return;
    const stamp = `${selected.id}\0${selected.body}`;
    if (loaded.current === stamp) return;
    const read = readDesign(selected);
    loaded.current = stamp;
    setTitle(read.title);
    setDesign(read.design);
    setLayerID(read.design.layers.at(-1)?.id ?? null);
    setUndo([]);
  }, [selected]);

  const layer = design.layers.find(item => item.id === layerID) ?? null;

  function commit(next: Design, remember = true) {
    if (remember) setUndo(stack => [...stack.slice(-30), design]);
    setDesign(next);
    if (selected && !selected.partial) onSave(selected, title, next);
  }

  function editLayer(id: string, patch: Partial<Layer>, remember = true) {
    commit({ ...design, layers: design.layers.map(item => item.id === id ? { ...item, ...patch } : item) }, remember);
  }

  async function addImage(file: Blob, name: string) {
    const bitmap = await createImageBitmap(file);
    const scaleDown = Math.min(1, 2400 / Math.max(bitmap.width, bitmap.height));
    const width = Math.max(1, Math.round(bitmap.width * scaleDown));
    const height = Math.max(1, Math.round(bitmap.height * scaleDown));
    const canvas = document.createElement('canvas');
    canvas.width = width;
    canvas.height = height;
    canvas.getContext('2d')!.drawImage(bitmap, 0, 0, width, height);
    const sourcePNG = canvas.toDataURL('image/png');
    const fit = Math.min(1, Math.min(trim.width / width, trim.height / height) * 0.62);
    const next: Layer = {
      id: crypto.randomUUID(), name, sourcePNG, maskPNG: null,
      center: [trim.width / 2, trim.height / 2], size: [width, height], scale: fit, angle: 0,
      outline: { enabled: false, color: { red: 1, green: 1, blue: 1, alpha: 1 }, radius: 12 },
    };
    commit({ ...design, layers: [...design.layers, next] });
    setLayerID(next.id);
    setWorkspace('studio');
  }
  addImageRef.current = addImage;

  useEffect(() => {
    const onPaste = (event: ClipboardEvent) => {
      const file = clipboardImage(event.clipboardData);
      if (!file) return;
      event.preventDefault();
      void addImageRef.current(file, file.name || 'Pasted Image');
    };
    window.addEventListener('paste', onPaste);
    return () => window.removeEventListener('paste', onPaste);
  }, []);

  async function paste() {
    try {
      const items = await navigator.clipboard.read();
      for (const item of items) {
        const type = item.types.find(entry => entry.startsWith('image/'));
        if (!type) continue;
        await addImage(await item.getType(type), 'Pasted Image');
        return;
      }
      setError('Copy an image, then paste it into the studio.');
    } catch {
      setError('Copy an image, then paste it into the studio.');
    }
  }

  function canvasPoint(event: ReactPointerEvent<HTMLCanvasElement>) {
    const canvas = art.current!;
    const box = canvas.getBoundingClientRect();
    const area = showBleed ? fullBleed : { x: 0, y: 0, width: trim.width, height: trim.height };
    const zoom = Math.min((canvas.width - 48) / area.width, (canvas.height - 48) / area.height);
    const originX = canvas.width / 2 - (area.x + area.width / 2) * zoom;
    const originY = canvas.height / 2 - (area.y + area.height / 2) * zoom;
    return {
      x: ((event.clientX - box.left) * (canvas.width / box.width) - originX) / zoom,
      y: ((event.clientY - box.top) * (canvas.height / box.height) - originY) / zoom,
      zoom,
    };
  }

  useEffect(() => {
    const hosts = [artHost.current, previewHost.current].filter((node): node is HTMLDivElement => !!node);
    if (!hosts.length) return;
    const fit = () => {
      const artCanvas = art.current;
      if (artCanvas && artHost.current) {
        const width = Math.max(1, Math.floor(artHost.current.clientWidth));
        const height = Math.max(1, Math.floor(artHost.current.clientHeight));
        if (artCanvas.width !== width || artCanvas.height !== height) {
          artCanvas.width = width;
          artCanvas.height = height;
        }
      }
      lighter.current?.resize(previewHost.current?.clientWidth ?? 1, previewHost.current?.clientHeight ?? 1);
      setFrame(value => value + 1);
    };
    const observer = new ResizeObserver(fit);
    hosts.forEach(host => observer.observe(host));
    fit();
    return () => observer.disconnect();
  }, [workspace]);

  useEffect(() => {
    const canvas = art.current;
    if (!canvas || workspace !== 'studio') return;
    const ctx = canvas.getContext('2d')!;
    const area = showBleed ? fullBleed : { x: 0, y: 0, width: trim.width, height: trim.height };
    const zoom = Math.min((canvas.width - 48) / area.width, (canvas.height - 48) / area.height);
    ctx.fillStyle = '#ece7df';
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    ctx.save();
    ctx.translate(canvas.width / 2, canvas.height / 2);
    ctx.scale(zoom, zoom);
    ctx.translate(-(area.x + area.width / 2), -(area.y + area.height / 2));
    ctx.shadowColor = 'rgba(0,0,0,0.25)';
    ctx.shadowBlur = 10 / zoom;
    ctx.shadowOffsetY = 3 / zoom;
    ctx.fillStyle = '#fff';
    ctx.fillRect(area.x, area.y, area.width, area.height);
    ctx.shadowColor = 'transparent';
    paintWrap(ctx, design, true, images.current, () => { canvas.dispatchEvent(new Event('lightr-redraw')); setFrame(value => value + 1); });
    if (showBleed) {
      ctx.strokeStyle = '#111';
      ctx.setLineDash([5 / zoom, 4 / zoom]);
      ctx.strokeRect(0, 0, trim.width, trim.height);
      ctx.setLineDash([]);
    }
    if (showSeam) {
      ctx.fillStyle = 'rgba(255, 140, 0, 0.26)';
      ctx.fillRect(trim.width - seam, 0, seam, trim.height);
      ctx.strokeStyle = '#ff8c00';
      ctx.beginPath();
      ctx.moveTo(trim.width - seam, 0);
      ctx.lineTo(trim.width - seam, trim.height);
      ctx.stroke();
    }
    if (layer) {
      const corners = layerCorners(layer);
      ctx.strokeStyle = '#2151A7';
      ctx.lineWidth = 1.5 / zoom;
      ctx.beginPath();
      corners.forEach(([x, y], index) => index ? ctx.lineTo(x, y) : ctx.moveTo(x, y));
      ctx.closePath();
      ctx.stroke();
      const handleY = layer.center[1] - (layer.size[1] * layer.scale) / 2 - 23 / zoom;
      ctx.beginPath();
      ctx.moveTo(layer.center[0], layer.center[1] - (layer.size[1] * layer.scale) / 2);
      ctx.lineTo(layer.center[0], handleY);
      ctx.stroke();
      ctx.beginPath();
      ctx.arc(layer.center[0], handleY, 5 / zoom, 0, Math.PI * 2);
      ctx.fillStyle = '#2151A7';
      ctx.fill();
      corners.forEach(([x, y]) => { ctx.beginPath(); ctx.arc(x, y, 4.5 / zoom, 0, Math.PI * 2); ctx.fill(); });
    }
    if (inspect) {
      ctx.strokeStyle = '#111';
      ctx.lineWidth = 2 / zoom;
      ctx.beginPath();
      ctx.moveTo(inspect[0] - 10, inspect[1]);
      ctx.lineTo(inspect[0] + 10, inspect[1]);
      ctx.moveTo(inspect[0], inspect[1] - 10);
      ctx.lineTo(inspect[0], inspect[1] + 10);
      ctx.stroke();
    }
    ctx.restore();
  }, [design, layer, showBleed, showSeam, inspect, workspace, frame]);

  useEffect(() => {
    const canvas = preview.current;
    if (!canvas || workspace !== 'studio') return;
    if (!lighter.current) lighter.current = mountLighter(canvas);
    const texture = document.createElement('canvas');
    texture.width = trim.width;
    texture.height = trim.height;
    paintWrap(texture.getContext('2d')!, design, true, images.current, () => setFrame(value => value + 1));
    lighter.current.setShell(design.bodyColor);
    lighter.current.setWrap(texture);
    lighter.current.setPose(pose);
    lighter.current.resize(canvas.clientWidth || canvas.width, canvas.clientHeight || canvas.height);
  }, [design, pose, workspace, frame]);

  useEffect(() => () => { lighter.current?.dispose(); lighter.current = null; }, []);

  const sheetDesigns = useMemo(() => slots.map(slot => {
    if (!slot) return null;
    if (slot === 'active') return design;
    const note = notes.find(item => item.id === slot);
    return note ? readDesign(note).design : null;
  }), [slots, design, notes]);

  const shellTitle = (color: Design['bodyColor']) => color === 'forestGreen' ? 'Forest Green' : color[0].toUpperCase() + color.slice(1);

  return <div className="lightr">
    <section className="lightr-main">
      <div className="lightr-top">
        <div className="lightr-tabs" role="tablist" aria-label="Wraps">
          {notes.map(note => {
            const name = note.partial ? 'Loading' : readDesign(note).title;
            const active = note.id === selected?.id;
            return <div key={note.id} className={active ? 'lightr-tab selected' : 'lightr-tab'}>
              <button type="button" role="tab" aria-selected={active} onClick={() => { loaded.current = ''; setSelectedID(note.id); }}>{name}</button>
              <button type="button" className="lightr-tab-close" aria-label={`Delete wrap ${name}`} onClick={() => onDelete(note)}>×</button>
            </div>;
          })}
          <button type="button" className="lightr-tab-new" onClick={onCreate}>New wrap</button>
        </div>
        <div className="lightr-toolbar">
          <input aria-label="Wrap name" value={title} onChange={event => setTitle(event.target.value)} onBlur={() => selected && onSave(selected, title, design)} />
          <div className="lightr-switch" role="group" aria-label="Workspace">
            <button type="button" aria-pressed={workspace === 'studio'} onClick={() => setWorkspace('studio')}>Wrap Studio</button>
            <button type="button" aria-pressed={workspace === 'sheet'} onClick={() => setWorkspace('sheet')}>Print Sheet</button>
          </div>
          <button type="button" onClick={() => void paste()}>Paste Image</button>
          <label className="lightr-file">Add image<input aria-label="Add image" type="file" accept="image/*" onChange={event => { const file = event.target.files?.[0]; if (file) void addImage(file, file.name); }} /></label>
          <button type="button" onClick={() => downloadWrap(design, false)}>PNG trim</button>
          <button type="button" onClick={() => downloadWrap(design, true)}>PNG bleed</button>
          <button type="button" onClick={() => downloadPDF(design)}>Wrap PDF</button>
          <button type="button" disabled={!undo.length} onClick={() => { const previous = undo.at(-1); if (!previous) return; setUndo(undo.slice(0, -1)); setDesign(previous); if (selected) onSave(selected, title, previous); }}>Undo</button>
        </div>
      </div>
      {error && <p role="alert">{error}</p>}
      {workspace === 'studio' ? <div className="lightr-studio">
        <div className="lightr-pane">
          <div className="lightr-pane-head"><strong>Flat Wrap</strong>
            <label><input type="checkbox" checked={showBleed} onChange={event => setShowBleed(event.target.checked)} /> Bleed</label>
            <label><input type="checkbox" checked={showSeam} onChange={event => setShowSeam(event.target.checked)} /> Back Seam</label>
          </div>
          <div className="lightr-stage" ref={artHost}>
            <canvas ref={art} aria-label="Wrap artboard" tabIndex={0}
              onPointerDown={event => {
                const point = canvasPoint(event);
                setInspect(null);
                if (layer) {
                  const handleY = layer.center[1] - (layer.size[1] * layer.scale) / 2 - 23 / point.zoom;
                  if (Math.hypot(point.x - layer.center[0], point.y - handleY) < 14 / point.zoom) {
                    drag.current = { id: layer.id, mode: 'rotate', startX: point.x, startY: point.y, layer };
                    return;
                  }
                  if (layerCorners(layer).some(([x, y]) => Math.hypot(point.x - x, point.y - y) < 12 / point.zoom)) {
                    drag.current = { id: layer.id, mode: 'scale', startX: point.x, startY: point.y, layer };
                    return;
                  }
                }
                const hit = [...design.layers].reverse().find(item => layerContains(item, point.x, point.y));
                setLayerID(hit?.id ?? null);
                if (hit) drag.current = { id: hit.id, mode: 'move', startX: point.x, startY: point.y, layer: hit };
              }}
              onPointerMove={event => {
                const current = drag.current;
                if (!current) return;
                const point = canvasPoint(event);
                const next = { ...current.layer };
                if (current.mode === 'move') next.center = [current.layer.center[0] + point.x - current.startX, current.layer.center[1] + point.y - current.startY];
                if (current.mode === 'scale') {
                  const before = Math.hypot(current.startX - current.layer.center[0], current.startY - current.layer.center[1]) || 1;
                  const after = Math.hypot(point.x - current.layer.center[0], point.y - current.layer.center[1]);
                  next.scale = Math.min(20, Math.max(0.03, current.layer.scale * after / before));
                }
                if (current.mode === 'rotate') {
                  const delta = Math.atan2(point.y - current.layer.center[1], point.x - current.layer.center[0]) - Math.atan2(current.startY - current.layer.center[1], current.startX - current.layer.center[0]);
                  const angle = current.layer.angle + delta;
                  next.angle = event.shiftKey ? Math.round(angle / (Math.PI / 12)) * (Math.PI / 12) : angle;
                }
                setDesign(value => ({ ...value, layers: value.layers.map(item => item.id === next.id ? next : item) }));
              }}
              onPointerUp={() => {
                if (!drag.current) return;
                const moved = design.layers.find(item => item.id === drag.current?.id);
                drag.current = null;
                if (moved) editLayer(moved.id, moved);
              }}
              onKeyDown={event => {
                if (!layer) return;
                const step = event.shiftKey ? 10 : 1;
                const delta = event.key === 'ArrowLeft' ? [-step, 0] : event.key === 'ArrowRight' ? [step, 0] : event.key === 'ArrowUp' ? [0, -step] : event.key === 'ArrowDown' ? [0, step] : null;
                if (delta) { event.preventDefault(); editLayer(layer.id, { center: [layer.center[0] + delta[0], layer.center[1] + delta[1]] }); }
                if (event.key === 'Delete' || event.key === 'Backspace') { event.preventDefault(); commit({ ...design, layers: design.layers.filter(item => item.id !== layer.id) }); setLayerID(null); }
                if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 'd') {
                  event.preventDefault();
                  const copy = { ...layer, id: crypto.randomUUID(), name: `${layer.name} Copy`, center: [layer.center[0] + 18, layer.center[1] + 18] as [number, number] };
                  commit({ ...design, layers: [...design.layers, copy] });
                  setLayerID(copy.id);
                }
                if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 'z') {
                  event.preventDefault();
                  const previous = undo.at(-1);
                  if (!previous) return;
                  setUndo(undo.slice(0, -1));
                  setDesign(previous);
                  if (selected) onSave(selected, title, previous);
                }
              }}
            />
          </div>
          <p className="lightr-meta">2.64 × 2.71 in · 792 × 813 px · 300 DPI{inspect ? ` · X ${Math.round(inspect[0])} Y ${Math.round(inspect[1])} px` : ''}</p>
        </div>
        <div className="lightr-pane lightr-preview-pane">
          <div className="lightr-pane-head"><strong>Lighter Studio</strong>
            <button type="button" onClick={() => { setPose(startingPose); setInspect(null); }}>Reset View</button>
          </div>
          <p className="lightr-meta">Drag to orbit · Scroll to zoom</p>
          <div className="lightr-stage lightr-preview-stage" ref={previewHost}>
            <canvas ref={preview} aria-label="Interactive lighter preview"
              onPointerDown={event => { orbit.current = { x: event.clientX, y: event.clientY, travel: 0 }; }}
              onPointerMove={event => {
                if (!orbit.current) return;
                const dx = event.clientX - orbit.current.x;
                const dy = event.clientY - orbit.current.y;
                orbit.current = { x: event.clientX, y: event.clientY, travel: orbit.current.travel + Math.hypot(dx, dy) };
                setPose(value => ({
                  yaw: value.yaw - dx * 0.009,
                  pitch: Math.max(-1.45, Math.min(1.45, value.pitch + dy * 0.009)),
                  distance: value.distance,
                }));
              }}
              onPointerUp={event => {
                const travel = orbit.current?.travel ?? 99;
                orbit.current = null;
                if (travel > 3) return;
                setInspect(lighter.current?.inspect(event.clientX, event.clientY) ?? null);
              }}
              onWheel={event => { event.preventDefault(); setPose(value => ({ ...value, distance: Math.max(3, Math.min(15, value.distance * Math.exp(event.deltaY * 0.002))) })); }}
            />
          </div>
          <div className="lightr-snaps">
            <button type="button" onClick={() => setPose({ yaw: 0, pitch: 0, distance: startingPose.distance })}>Front</button>
            <button type="button" onClick={() => setPose({ yaw: -Math.PI / 2, pitch: 0, distance: startingPose.distance })}>Left</button>
            <button type="button" onClick={() => setPose({ yaw: Math.PI / 2, pitch: 0, distance: startingPose.distance })}>Right</button>
            <button type="button" onClick={() => setPose({ yaw: Math.PI, pitch: 0, distance: startingPose.distance })}>Back Seam</button>
          </div>
        </div>
        <div className="lightr-inspector">
          <strong>Vinyl & Shell</strong>
          <div className="lightr-switch">
            <button type="button" aria-pressed={design.vinyl === 'white'} onClick={() => commit({ ...design, vinyl: 'white' })}>White Vinyl</button>
            <button type="button" aria-pressed={design.vinyl === 'clear'} onClick={() => commit({ ...design, vinyl: 'clear' })}>Clear Vinyl</button>
          </div>
          <div className="lightr-swatches" role="group" aria-label="Shell Color">
            {bodyColors.map(color => <button key={color} type="button" aria-label={shellTitle(color)} aria-pressed={design.bodyColor === color} style={{ background: bodyHex[color] }} onClick={() => commit({ ...design, bodyColor: color })} />)}
          </div>
          <label className="lightr-shell-fallback">Shell Color<select aria-label="Shell Color" value={design.bodyColor} onChange={event => commit({ ...design, bodyColor: event.target.value as Design['bodyColor'] })}>{bodyColors.map(color => <option key={color} value={color}>{shellTitle(color)}</option>)}</select></label>
          <strong>Layers</strong>
          {design.layers.length === 0 && <p className="lightr-meta">Copy an image, then paste it here to start.</p>}
          {[...design.layers].reverse().map(item => <button key={item.id} type="button" className={item.id === layerID ? 'selected' : ''} onClick={() => setLayerID(item.id)}>{item.name}</button>)}
          {layer && <>
            <div className="lightr-row">
              <button type="button" onClick={() => move(1)}>Bring Forward</button>
              <button type="button" onClick={() => move(-1)}>Send Backward</button>
              <button type="button" onClick={() => { const copy = { ...layer, id: crypto.randomUUID(), name: `${layer.name} Copy`, center: [layer.center[0] + 18, layer.center[1] + 18] as [number, number] }; commit({ ...design, layers: [...design.layers, copy] }); setLayerID(copy.id); }}>Duplicate</button>
              <button type="button" onClick={() => { commit({ ...design, layers: design.layers.filter(item => item.id !== layer.id) }); setLayerID(null); }}>Delete Layer</button>
            </div>
            <label>Scale {Math.round(layer.scale * 100)}%<input aria-label="Scale" type="range" min={3} max={2000} value={Math.round(layer.scale * 100)} onChange={event => editLayer(layer.id, { scale: Number(event.target.value) / 100 })} /></label>
            <label>Rotation {Math.round(layer.angle * 180 / Math.PI)}°<input aria-label="Rotation" type="range" min={-360} max={360} value={Math.round(layer.angle * 180 / Math.PI)} onChange={event => editLayer(layer.id, { angle: Number(event.target.value) * Math.PI / 180 })} /></label>
            {layer.maskPNG ? <button type="button" onClick={() => editLayer(layer.id, { maskPNG: null })}>Restore Background</button> : <div className="lightr-row">
              <button type="button" onClick={() => void cutout(layer, 'solid')}>Solid Color</button>
              <button type="button" onClick={() => void cutout(layer, 'subject')}>Subject</button>
            </div>}
            <label><input type="checkbox" checked={layer.outline.enabled} onChange={event => editLayer(layer.id, { outline: { ...layer.outline, enabled: event.target.checked } })} /> Die-Cut Outline</label>
            {layer.outline.enabled && <label>Outline {Math.round(layer.outline.radius)} px<input aria-label="Outline width" type="range" min={1} max={60} value={layer.outline.radius} onChange={event => editLayer(layer.id, { outline: { ...layer.outline, radius: Number(event.target.value) } })} /></label>}
          </>}
        </div>
      </div> : <div className="lightr-sheet">
        <SheetPreview designs={sheetDesigns} images={images.current} />
        <div className="lightr-sheet-slots">
          <strong>Sheet Slots</strong>
          <p className="lightr-meta">Two columns × three rows, with ⅛ in bleed and printed cut guides.</p>
          <div className="lightr-row">
            <button type="button" onClick={() => setSlots(Array(6).fill('active'))}>Fill with Active</button>
            <button type="button" onClick={() => setSlots(Array(6).fill(null))}>Clear Slots</button>
          </div>
          {slots.map((slot, index) => <label key={index}>Slot {index + 1}<select aria-label={`Slot ${index + 1}`} value={slot ?? ''} onChange={event => setSlots(current => current.map((item, i) => i === index ? event.target.value || null : item))}>
            <option value="">Empty</option>
            <option value="active">Active Wrap</option>
            {notes.map(note => <option key={note.id} value={note.id}>{readDesign(note).title}</option>)}
          </select></label>)}
          <button type="button" onClick={() => downloadSheet(sheetDesigns)}>Export Sheet PDF</button>
          <button type="button" onClick={() => printSheet(sheetDesigns)}>Print at 100%</button>
          <p>Cut along the inner edge of the black outline. Print at Actual Size on US Letter.</p>
        </div>
      </div>}
    </section>
  </div>;

  function move(step: number) {
    if (!layer) return;
    const index = design.layers.findIndex(item => item.id === layer.id);
    const next = index + step;
    if (next < 0 || next >= design.layers.length) return;
    const layers = [...design.layers];
    [layers[index], layers[next]] = [layers[next], layers[index]];
    commit({ ...design, layers });
  }

  async function cutout(target: Layer, method: 'solid' | 'subject') {
    const image = await loadImage(target.sourcePNG, images.current);
    const canvas = document.createElement('canvas');
    canvas.width = image.width;
    canvas.height = image.height;
    const ctx = canvas.getContext('2d')!;
    ctx.drawImage(image, 0, 0);
    const pixels = ctx.getImageData(0, 0, canvas.width, canvas.height);
    const mask = method === 'solid' ? solidBackgroundMask(pixels) : subjectMask(pixels);
    if (!mask) { setError(method === 'solid' ? 'No removable solid background was found at the image edges. Try Subject.' : 'No foreground subject was found. The original is unchanged.'); return; }
    const maskCanvas = document.createElement('canvas');
    maskCanvas.width = mask.width;
    maskCanvas.height = mask.height;
    maskCanvas.getContext('2d')!.putImageData(new ImageData(new Uint8ClampedArray(mask.data), mask.width, mask.height), 0, 0);
    editLayer(target.id, { maskPNG: maskCanvas.toDataURL('image/png') });
    setError('');
  }
}

function SheetPreview({ designs, images }: { designs: (Design | null)[]; images: Map<string, HTMLImageElement> }) {
  const ref = useRef<HTMLCanvasElement | null>(null);
  const host = useRef<HTMLDivElement | null>(null);
  const [frame, setFrame] = useState(0);
  useEffect(() => {
    const node = host.current;
    if (!node) return;
    const fit = () => {
      const canvas = ref.current;
      if (!canvas) return;
      const width = Math.max(1, Math.floor(node.clientWidth));
      const height = Math.max(1, Math.floor(node.clientHeight));
      if (canvas.width !== width || canvas.height !== height) {
        canvas.width = width;
        canvas.height = height;
      }
      setFrame(value => value + 1);
    };
    const observer = new ResizeObserver(fit);
    observer.observe(node);
    fit();
    return () => observer.disconnect();
  }, []);
  useEffect(() => {
    const canvas = ref.current;
    if (!canvas) return;
    const ctx = canvas.getContext('2d')!;
    ctx.fillStyle = '#d9d3c8';
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    const scale = Math.min((canvas.width - 32) / letter.width, (canvas.height - 32) / letter.height);
    const originX = (canvas.width - letter.width * scale) / 2;
    const originY = (canvas.height - letter.height * scale) / 2;
    ctx.save();
    ctx.translate(originX, originY);
    ctx.scale(scale, scale);
    ctx.fillStyle = '#fff';
    ctx.fillRect(0, 0, letter.width, letter.height);
    sheetSlots().forEach((slot, index) => {
      const design = designs[index];
      if (design) {
        ctx.save();
        ctx.beginPath();
        ctx.rect(slot.bleed.x, slot.bleed.y, slot.bleed.width, slot.bleed.height);
        ctx.clip();
        ctx.translate(slot.trim.x, slot.trim.y);
        ctx.scale(slot.trim.width / trim.width, slot.trim.height / trim.height);
        paintWrap(ctx, design, false, images, () => setFrame(value => value + 1));
        ctx.restore();
        drawCutGuides(ctx, slot);
      } else {
        ctx.setLineDash([4, 4]);
        ctx.strokeStyle = '#bbb';
        ctx.strokeRect(slot.bleed.x, slot.bleed.y, slot.bleed.width, slot.bleed.height);
        ctx.setLineDash([]);
      }
    });
    ctx.restore();
  }, [designs, images, frame]);
  return <div className="lightr-sheet-page" ref={host}><canvas ref={ref} aria-label="Six-slot Letter sheet preview" /></div>;
}

function drawCutGuides(ctx: CanvasRenderingContext2D, slot: ReturnType<typeof sheetSlots>[number]) {
  ctx.fillStyle = '#fff';
  ctx.fillRect(slot.trim.x - 1.15, slot.trim.y - 1.15, slot.trim.width + 2.3, 1.15);
  ctx.fillRect(slot.trim.x - 1.15, slot.trim.y + slot.trim.height, slot.trim.width + 2.3, 1.15);
  ctx.fillRect(slot.trim.x - 1.15, slot.trim.y, 1.15, slot.trim.height);
  ctx.fillRect(slot.trim.x + slot.trim.width, slot.trim.y, 1.15, slot.trim.height);
  ctx.fillStyle = '#111';
  ctx.fillRect(slot.trim.x - 0.55, slot.trim.y - 0.55, slot.trim.width + 1.1, 0.55);
  ctx.fillRect(slot.trim.x - 0.55, slot.trim.y + slot.trim.height, slot.trim.width + 1.1, 0.55);
  ctx.fillRect(slot.trim.x - 0.55, slot.trim.y, 0.55, slot.trim.height);
  ctx.fillRect(slot.trim.x + slot.trim.width, slot.trim.y, 0.55, slot.trim.height);
  ctx.strokeStyle = '#111';
  ctx.lineWidth = 0.25;
  const reach = 7;
  for (const x of [slot.trim.x, slot.trim.x + slot.trim.width]) {
    ctx.beginPath();
    ctx.moveTo(x, slot.bleed.y - 2);
    ctx.lineTo(x, slot.bleed.y - reach);
    ctx.moveTo(x, slot.bleed.y + slot.bleed.height + 2);
    ctx.lineTo(x, slot.bleed.y + slot.bleed.height + reach);
    ctx.stroke();
  }
  for (const y of [slot.trim.y, slot.trim.y + slot.trim.height]) {
    ctx.beginPath();
    ctx.moveTo(slot.bleed.x - 2, y);
    ctx.lineTo(slot.bleed.x - reach, y);
    ctx.moveTo(slot.bleed.x + slot.bleed.width + 2, y);
    ctx.lineTo(slot.bleed.x + slot.bleed.width + reach, y);
    ctx.stroke();
  }
}

function paintWrap(ctx: CanvasRenderingContext2D, design: Design, simulate: boolean, cache: Map<string, HTMLImageElement>, redraw: () => void) {
  if (design.vinyl === 'white' || simulate) {
    ctx.fillStyle = design.vinyl === 'white' ? '#fff' : bodyHex[design.bodyColor];
    ctx.fillRect(fullBleed.x, fullBleed.y, fullBleed.width, fullBleed.height);
  }
  for (const layer of design.layers) {
    const image = cache.get(layer.sourcePNG);
    if (!image) { void loadImage(layer.sourcePNG, cache).then(redraw); continue; }
    const mask = layer.maskPNG ? cache.get(layer.maskPNG) : undefined;
    if (layer.maskPNG && !mask) { void loadImage(layer.maskPNG, cache).then(redraw); continue; }
    const art = document.createElement('canvas');
    art.width = image.width;
    art.height = image.height;
    const paint = art.getContext('2d')!;
    paint.drawImage(image, 0, 0);
    if (mask) {
      paint.globalCompositeOperation = 'destination-in';
      paint.drawImage(mask, 0, 0);
      paint.globalCompositeOperation = 'source-over';
    }
    ctx.save();
    ctx.translate(layer.center[0], layer.center[1]);
    ctx.rotate(layer.angle);
    const w = layer.size[0] * layer.scale;
    const h = layer.size[1] * layer.scale;
    if (layer.outline.enabled) {
      ctx.shadowColor = `rgba(${Math.round(layer.outline.color.red * 255)}, ${Math.round(layer.outline.color.green * 255)}, ${Math.round(layer.outline.color.blue * 255)}, ${layer.outline.color.alpha})`;
      ctx.shadowBlur = layer.outline.radius * layer.scale;
    }
    ctx.drawImage(art, -w / 2, -h / 2, w, h);
    ctx.restore();
  }
}

function clipboardImage(data: DataTransfer | null) {
  if (!data) return null;
  for (const item of data.items) {
    if (!item.type.startsWith('image/')) continue;
    const file = item.getAsFile();
    if (file) return file;
  }
  for (const file of data.files) {
    if (file.type.startsWith('image/')) return file;
  }
  return null;
}

function loadImage(src: string, cache: Map<string, HTMLImageElement>) {
  const existing = cache.get(src);
  if (existing?.complete) return Promise.resolve(existing);
  return new Promise<HTMLImageElement>((resolve, reject) => {
    const image = new Image();
    image.onload = () => { cache.set(src, image); resolve(image); };
    image.onerror = () => reject(new Error('The image could not be decoded.'));
    image.src = src;
  });
}

function renderWrap(design: Design, withBleed: boolean) {
  const canvas = document.createElement('canvas');
  const box = withBleed ? fullBleed : { x: 0, y: 0, width: trim.width, height: trim.height };
  canvas.width = box.width;
  canvas.height = box.height;
  const ctx = canvas.getContext('2d')!;
  ctx.translate(-box.x, -box.y);
  paintWrap(ctx, design, false, new Map(), () => {});
  return canvas;
}

function downloadWrap(design: Design, withBleed: boolean) {
  const canvas = renderWrap(design, withBleed);
  const link = document.createElement('a');
  link.download = withBleed ? 'wrap-bleed.png' : 'wrap-trim.png';
  link.href = canvas.toDataURL('image/png');
  link.click();
}

function downloadPDF(design: Design) {
  const canvas = renderWrap(design, true);
  downloadBlob(jpegPDF(canvas, (fullBleed.width * 72) / 300, (fullBleed.height * 72) / 300), 'wrap.pdf');
}

function downloadSheet(designs: (Design | null)[]) {
  downloadBlob(sheetPDF(designs), 'lightr-sheet.pdf');
}

function printSheet(designs: (Design | null)[]) {
  const blob = sheetPDF(designs);
  const url = URL.createObjectURL(blob);
  const frame = window.open(url);
  frame?.addEventListener('load', () => frame.print());
}

function sheetPDF(designs: (Design | null)[]) {
  const canvas = document.createElement('canvas');
  canvas.width = 2550;
  canvas.height = 3300;
  const ctx = canvas.getContext('2d')!;
  ctx.fillStyle = '#fff';
  ctx.fillRect(0, 0, canvas.width, canvas.height);
  const scale = canvas.width / letter.width;
  ctx.scale(scale, scale);
  sheetSlots().forEach((slot, index) => {
    const design = designs[index];
    if (!design) return;
    ctx.save();
    ctx.beginPath();
    ctx.rect(slot.bleed.x, slot.bleed.y, slot.bleed.width, slot.bleed.height);
    ctx.clip();
    ctx.translate(slot.trim.x, slot.trim.y);
    ctx.scale(slot.trim.width / trim.width, slot.trim.height / trim.height);
    paintWrap(ctx, design, false, new Map(), () => {});
    ctx.restore();
    drawCutGuides(ctx, slot);
  });
  return jpegPDF(canvas, 612, 792);
}

function jpegPDF(canvas: HTMLCanvasElement, width: number, height: number) {
  const jpeg = canvas.toDataURL('image/jpeg', 0.92);
  const binary = atob(jpeg.split(',')[1]);
  const bytes = new Uint8Array(binary.length);
  for (let i = 0; i < binary.length; i += 1) bytes[i] = binary.charCodeAt(i);
  const encoder = new TextEncoder();
  const chunks: Uint8Array[] = [];
  const offsets: number[] = [];
  let length = 0;
  const push = (text: string) => { const data = encoder.encode(text); chunks.push(data); length += data.length; };
  const pushBytes = (data: Uint8Array) => { chunks.push(data); length += data.length; };
  push('%PDF-1.4\n');
  const mark = () => offsets.push(length);
  mark(); push('1 0 obj << /Type /Catalog /Pages 2 0 R >> endobj\n');
  mark(); push('2 0 obj << /Type /Pages /Kids [3 0 R] /Count 1 >> endobj\n');
  mark(); push(`3 0 obj << /Type /Page /Parent 2 0 R /MediaBox [0 0 ${width} ${height}] /Resources << /XObject << /Im0 4 0 R >> >> /Contents 5 0 R >> endobj\n`);
  mark(); push(`4 0 obj << /Type /XObject /Subtype /Image /Width ${canvas.width} /Height ${canvas.height} /ColorSpace /DeviceRGB /BitsPerComponent 8 /Filter /DCTDecode /Length ${bytes.length} >> stream\n`);
  pushBytes(bytes); push('\nendstream endobj\n');
  const content = `q ${width} 0 0 ${height} 0 0 cm /Im0 Do Q`;
  mark(); push(`5 0 obj << /Length ${content.length} >> stream\n${content}\nendstream endobj\n`);
  const xref = length;
  push(`xref\n0 6\n0000000000 65535 f \n${offsets.map(offset => `${String(offset).padStart(10, '0')} 00000 n \n`).join('')}trailer << /Size 6 /Root 1 0 R >>\nstartxref\n${xref}\n%%EOF`);
  const out = new Uint8Array(length);
  let cursor = 0;
  for (const chunk of chunks) { out.set(chunk, cursor); cursor += chunk.length; }
  return new Blob([out], { type: 'application/pdf' });
}

function downloadBlob(blob: Blob, name: string) {
  const link = document.createElement('a');
  link.href = URL.createObjectURL(blob);
  link.download = name;
  link.click();
}

export { designBody };
