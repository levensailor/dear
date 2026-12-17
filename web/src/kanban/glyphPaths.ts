/** Lucide strokes (ISC) for the board. `shared/kanban-glyphs.json` holds the same paths for the Mac and iPhone. */
export const kanbanGlyphs = {
  plus: ['M5 12h14', 'M12 5v14'],
  more: ['M4 12a1 1 0 1 0 2 0a1 1 0 1 0-2 0', 'M11 12a1 1 0 1 0 2 0a1 1 0 1 0-2 0', 'M18 12a1 1 0 1 0 2 0a1 1 0 1 0-2 0'],
  close: ['M18 6 6 18', 'm6 6 12 12'],
  undo: ['M9 14 4 9l5-5', 'M4 9h10.5a5.5 5.5 0 0 1 5.5 5.5a5.5 5.5 0 0 1-5.5 5.5H11'],
} as const;

export type GlyphName = keyof typeof kanbanGlyphs;
