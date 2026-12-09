import { colors, fonts, themes, type Appearance, type Theme } from './appearance.ts';

export function AppearancePanel({ value, theme, status, change }: { value: Appearance; theme: Theme; status: string; change: (value: Appearance) => void }) {
  const update = (delta: Partial<Appearance>) => change({ ...value, ...delta });
  const customize = (delta: Partial<Theme>) => update({ customThemes: value.customThemes.map(item => item.id === theme.id ? { ...item, ...delta } : item) });
  return <details className="appearance-panel">
    <summary>Appearance</summary>
    <p role="status" aria-label="Appearance sync">{status}</p>
    <label>Theme<select aria-label="Theme" value={value.themeID} onChange={event => update({ themeID: event.target.value })}>
      <option value="system">System</option>
      {[...themes, ...value.customThemes].map(item => <option value={item.id} key={item.id}>{item.name}</option>)}
    </select></label>
    <label>Font<select aria-label="Font" value={value.fontName} onChange={event => update({ fontName: event.target.value })}>{fonts.map(font => <option key={font}>{font}</option>)}</select></label>
    <label>Size ({value.fontSize})<input type="range" min="11" max="28" value={value.fontSize} onChange={event => update({ fontSize: event.target.valueAsNumber })} /></label>
    <label>Line spacing ({value.lineSpacing})<input type="range" min="0" max="14" value={value.lineSpacing} onChange={event => update({ lineSpacing: event.target.valueAsNumber })} /></label>
    <button type="button" disabled={value.customThemes.length >= 100} onClick={() => {
      const copy = { ...theme, id: `custom-${crypto.randomUUID()}`, name: `${theme.name.slice(0, 95)} Copy`, isCustom: true };
      update({ themeID: copy.id, customThemes: [...value.customThemes, copy] });
    }}>Duplicate theme</button>
    {theme.isCustom && <div className="custom-colors">
      <label>Name<input maxLength={100} defaultValue={theme.name} key={`${theme.id}:${theme.name}`} onBlur={event => { if (event.target.value.trim()) customize({ name: event.target.value.trim() }); }} /></label>
      <label>Dark theme<input type="checkbox" checked={theme.isDark} onChange={event => customize({ isDark: event.target.checked })} /></label>
      {colors.map(key => <label key={key}>{key.replace(/([A-Z])/g, ' $1')}<input type="color" value={theme[key]} onChange={event => customize({ [key]: event.target.value })} /></label>)}
      <button type="button" onClick={() => update({ themeID: 'system', customThemes: value.customThemes.filter(item => item.id !== theme.id) })}>Delete custom theme</button>
    </div>}
  </details>;
}
