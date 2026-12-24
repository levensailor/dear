// Block structure from remark with GFM, the parser rendered notes use, so the web reads a note the way swift-markdown does
// on the Mac and iPhone. Mirrors Dear/Model/MarkdownTree.swift; shared/frontmatter-fixtures.json and shared/prompt-fixtures.json check both.
import remarkGfm from 'remark-gfm';
import remarkParse from 'remark-parse';
import { unified } from 'unified';

/** Lines are counted from 0. A setext heading's last line is its `===` or `---` line. */
export type MarkdownHeading = { level: number; first: number; last: number; text: string };

type TreeNode = { type: string; value?: unknown; children?: TreeNode[] };

const parser = unified().use(remarkParse).use(remarkGfm).freeze();

function plainText(node: TreeNode): string {
  if (node.type === 'text' || node.type === 'inlineCode') return String(node.value ?? '');
  return (node.children ?? []).map(plainText).join('');
}

/**
 * Headings at the top level of `text`, so not inside code, quotes, lists, or HTML. `text` must break lines with "\n".
 * A stray "\r" counts as a space, since the parser would end a line there and shift every line number after it.
 */
export function markdownHeadings(text: string): MarkdownHeading[] {
  const headings: MarkdownHeading[] = [];
  for (const node of parser.parse(text.replaceAll('\r', ' ')).children) {
    if (node.type !== 'heading' || !node.position) continue;
    headings.push({
      level: node.depth,
      first: node.position.start.line - 1,
      last: node.position.end.line - 1,
      text: plainText(node as TreeNode).replace(/^[ \t]+|[ \t]+$/g, ''),
    });
  }
  return headings;
}

/**
 * The first and last line of the heading that opens `lines`, after any blank lines, when it can name the note: an ATX
 * heading or a setext heading over one line of text. Only the first block is parsed, since nothing after a blank line changes it.
 */
export function leadingHeading(lines: readonly string[]): { first: number; last: number } | undefined {
  const blank = (line: string) => /^[ \t\r]*$/.test(line);
  const first = lines.findIndex(line => !blank(line));
  if (first < 0) return undefined;
  let end = first + 1;
  while (end < lines.length && !blank(lines[end])) end += 1;
  const block = lines.slice(first, end).map(line => line.endsWith('\r') ? line.slice(0, -1) : line).join('\n');
  const heading = markdownHeadings(block)[0];
  if (!heading || heading.first !== 0 || heading.last - heading.first > 1) return undefined;
  return { first: first + heading.first, last: first + heading.last };
}
