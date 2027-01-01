/**
 * Columns for a setting's button group, from the width each button needs to keep its label on one line.
 * One row when they all fit, otherwise even columns in balanced rows. Same rule as `ButtonGroupLayout.swift`.
 */
export function groupColumns(widths: number[], available: number, gap: number): number {
  const count = widths.length;
  if (count < 2) return 1;
  const total = widths.reduce((sum, width) => sum + width, 0) + gap * (count - 1);
  if (total <= available) return count;
  const fit = Math.max(1, Math.floor((available + gap) / (Math.max(...widths) + gap)));
  return Math.ceil(count / Math.ceil(count / fit));
}
