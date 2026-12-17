import { kanbanGlyphs, type GlyphName } from './glyphPaths.ts';

export function Glyph({ name, size = 16 }: { name: GlyphName; size?: number }) {
  return <svg className="kanban-glyph" viewBox="0 0 24 24" width={size} height={size} fill="none" stroke="currentColor" strokeWidth={1.75} strokeLinecap="round" strokeLinejoin="round" aria-hidden="true">
    {kanbanGlyphs[name].map(d => <path key={d} d={d} />)}
  </svg>;
}
