import { common, createLowlight } from 'lowlight';
import type { Root, RootContent } from 'hast';
import languagesData from '../../shared/code-languages.json' with { type: 'json' };
import fenceData from '../../shared/markdown-fence-languages.json' with { type: 'json' };
import rolesData from '../../shared/code-roles.json' with { type: 'json' };
import { detectLang } from './langDetect.ts';
import type { Theme } from './appearance.ts';

export type CodeRole = 'keyword' | 'string' | 'number' | 'comment' | 'title' | 'type' | 'attribute' | 'meta';
export type CodeLanguage = { id: string; name: string; aliases: string[]; extensions: string[] };
export type FencedCodeBlock = {
  fenceChar: '`' | '~';
  fenceLength: number;
  indent: number;
  info: string;
  language: string;
  content: string;
  copyText: string;
  startOffset: number;
  endOffset: number;
  contentStartOffset: number;
  contentEndOffset: number;
};

export const codeLanguages: CodeLanguage[] = languagesData.languages;
const roleDefaults = rolesData.roles as Record<CodeRole, { themeField: keyof Theme }>;
const scopeMap = rolesData.scopes as Record<string, CodeRole>;

const aliasToId = new Map<string, string>();
const idToLang = new Map<string, CodeLanguage>();
for (const lang of codeLanguages) {
  idToLang.set(lang.id, lang);
  aliasToId.set(lang.id.toLowerCase(), lang.id);
  aliasToId.set(lang.name.toLowerCase(), lang.id);
  for (const alias of lang.aliases) aliasToId.set(alias.toLowerCase(), lang.id);
}

export function canonicalLanguage(raw: string): string {
  const token = raw.trim().split(/\s+/)[0] ?? '';
  if (!token) return '';
  const lower = token.toLowerCase();
  return aliasToId.get(lower) ?? lower;
}

export function languageDisplayName(id: string): string {
  const canonical = canonicalLanguage(id);
  if (!canonical) return 'Plain Text';
  return idToLang.get(canonical)?.name ?? canonical;
}

const shortForms: Record<string, string> = {
  javascript: 'js', typescript: 'ts', python: 'py', ruby: 'rb', yaml: 'yaml',
  cpp: 'cpp', csharp: 'cs', kotlin: 'kt', rust: 'rs', bash: 'sh',
  markdown: 'md', xml: 'html', makefile: 'make', objectivec: 'm',
  plaintext: 'txt', shell: 'sh',
};

/** Short file-style label for a code block, such as .py or .tsx. */
export function languageShortForm(raw: string | null | undefined): string {
  const token = (raw ?? '').trim().split(/\s+/)[0]?.toLowerCase() ?? '';
  if (!token || token === 'plaintext' || token === 'text' || token === 'txt') return '.txt';
  if (!idToLang.has(token) && /^[a-z0-9+#.-]{1,8}$/.test(token)) return token.startsWith('.') ? token : `.${token}`;
  const canonical = canonicalLanguage(token);
  const ext = shortForms[canonical] ?? idToLang.get(canonical)?.extensions[0] ?? canonical;
  return `.${ext}`;
}

const markdownFences = new Set(fenceData.languages);
const catalogFence = fenceData.fromCatalog as Record<string, string>;

/** Fence tag from the Markdown supported-language list, such as js or rb. */
export function markdownFenceLanguage(raw: string | null | undefined): string {
  const token = (raw ?? '').trim().split(/\s+/)[0] ?? '';
  if (!token) return '';
  const lower = token.toLowerCase();
  if (markdownFences.has(lower)) return lower;
  const canonical = canonicalLanguage(lower);
  return catalogFence[canonical] ?? (markdownFences.has(canonical) ? canonical : canonical);
}

export function scopeToRole(className: string): CodeRole | null {
  for (const token of className.split(/\s+/)) {
    if (!token.startsWith('hljs-')) continue;
    const scope = token.slice(5);
    if (scopeMap[scope]) return scopeMap[scope];
    const base = scope.split(/[_.-]/)[0];
    if (scopeMap[base]) return scopeMap[base];
  }
  return null;
}

export const codeHighlightKey = 'dear.codeHighlight';
export function isCodeHighlightEnabled(): boolean {
  try { return localStorage.getItem(codeHighlightKey) !== 'false'; } catch { return true; }
}

const lowlight = createLowlight(common);

const escapeHTML = (text: string) => text.replace(/[&<>"]/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' })[c]!);

function hastToHTML(nodes: RootContent[]): string {
  let out = '';
  for (const node of nodes) {
    if (node.type === 'text') {
      out += escapeHTML(node.value);
    } else if (node.type === 'element') {
      const classes = Array.isArray(node.properties?.className)
        ? node.properties.className.map(String).join(' ')
        : String(node.properties?.className ?? '');
      const role = scopeToRole(classes);
      const inner = hastToHTML(node.children);
      out += role ? `<span class="dear-tok-${role}">${inner}</span>` : inner;
    }
  }
  return out;
}

export function tokenizeRoles(code: string, language: string): CodeRole[] {
  const canonical = canonicalLanguage(language);
  if (!canonical || !lowlight.registered(canonical)) return [];
  const tree: Root = lowlight.highlight(canonical, code);
  const roles = new Set<CodeRole>();
  const walk = (nodes: RootContent[]) => {
    for (const node of nodes) {
      if (node.type !== 'element') continue;
      const classes = Array.isArray(node.properties?.className)
        ? node.properties.className.map(String).join(' ')
        : String(node.properties?.className ?? '');
      const role = scopeToRole(classes);
      if (role) roles.add(role);
      walk(node.children);
    }
  };
  walk(tree.children);
  return Array.from(roles);
}

export function highlightToHTML(code: string, language: string): string {
  const canonical = canonicalLanguage(language);
  if (!canonical || canonical === 'plaintext' || !lowlight.registered(canonical)) {
    return escapeHTML(code);
  }
  const tree: Root = lowlight.highlight(canonical, code);
  return hastToHTML(tree.children);
}

export function parseFencedBlocks(markdown: string): FencedCodeBlock[] {
  const blocks: FencedCodeBlock[] = [];
  const lines = markdown.split('\n');
  let offset = 0;
  let open: {
    fenceChar: '`' | '~';
    fenceLength: number;
    indent: number;
    info: string;
    startOffset: number;
    contentStartOffset: number;
    contentLines: string[];
  } | null = null;

  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    const lineStart = offset;
    const lineEnd = offset + line.length;
    const nextOffset = i + 1 < lines.length ? lineEnd + 1 : lineEnd;

    if (!open) {
      const m = line.match(/^( *)([`~]{3,})(.*)$/);
      if (m) {
        const indent = m[1].length;
        const fence = m[2];
        const fenceChar = fence[0] as '`' | '~';
        const info = m[3].trim();
        // CommonMark: backtick fence info string cannot contain backticks.
        if (fenceChar === '`' && info.includes('`')) {
          offset = nextOffset;
          continue;
        }
        open = {
          fenceChar,
          fenceLength: fence.length,
          indent,
          info,
          startOffset: lineStart,
          contentStartOffset: nextOffset,
          contentLines: [],
        };
      }
    } else {
      const closeRe = new RegExp(`^ *${open.fenceChar}{${open.fenceLength},}\\s*$`);
      if (closeRe.test(line)) {
        const rawContent = open.contentLines.join('\n');
        blocks.push({
          fenceChar: open.fenceChar,
          fenceLength: open.fenceLength,
          indent: open.indent,
          info: open.info,
          language: canonicalLanguage(open.info),
          content: rawContent,
          copyText: stripCommonIndent(rawContent, open.indent),
          startOffset: open.startOffset,
          endOffset: lineEnd,
          contentStartOffset: open.contentStartOffset,
          contentEndOffset: Math.max(open.contentStartOffset, lineStart - 1),
        });
        open = null;
      } else {
        open.contentLines.push(line);
      }
    }
    offset = nextOffset;
  }

  if (open) {
    const rawContent = open.contentLines.join('\n');
    blocks.push({
      fenceChar: open.fenceChar,
      fenceLength: open.fenceLength,
      indent: open.indent,
      info: open.info,
      language: canonicalLanguage(open.info),
      content: rawContent,
      copyText: stripCommonIndent(rawContent, open.indent),
      startOffset: open.startOffset,
      endOffset: offset,
      contentStartOffset: open.contentStartOffset,
      contentEndOffset: offset,
    });
  }
  return blocks;
}

function stripCommonIndent(text: string, maxIndent: number): string {
  if (!maxIndent) return text;
  return text.split('\n').map(line => {
    let i = 0;
    while (i < maxIndent && i < line.length && line[i] === ' ') i++;
    return line.slice(i);
  }).join('\n');
}

// Structural gate: separates code from prose before running language detection.
export function isLikelyCode(text: string): boolean {
  const trimmed = text.trim();
  if (!trimmed) return false;
  // Already fenced markdown is not a raw code paste.
  if (/^(`{3,}|~{3,})/.test(trimmed)) return false;
  // Single URL or short single-line prose.
  if (/^https?:\/\/\S+$/.test(trimmed)) return false;
  const lines = trimmed.split('\n');
  // Shebang is a definitive code signal.
  if (/^#!\s*\//.test(lines[0])) return true;
  // Valid JSON object or array.
  if ((trimmed.startsWith('{') && trimmed.endsWith('}')) || (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
    try {
      const parsed = JSON.parse(trimmed);
      if (parsed && typeof parsed === 'object') return true;
    } catch { /* not JSON */ }
  }

  let score = 0;
  // Strong code keywords at line starts.
  const keywordLines = lines.filter(l => /^\s*(import\s|export\s|from\s+\S+\s+import|package\s+\w|func\s|fn\s|def\s|class\s|struct\s|enum\s|interface\s|type\s+\w+\s*=|const\s|let\s|var\s|public\s|private\s|SELECT\s|FROM\s|WHERE\s|ORDER\s+BY\s|GROUP\s+BY\s|INSERT\s|UPDATE\s|DELETE\s|CREATE\s+TABLE|set\s+-[euo]|if\s*\(|for\s*\(|while\s*\(|return\s)/i.test(l)).length;
  if (keywordLines >= 1) score += 2;
  if (keywordLines >= 2) score += 2;

  // Code punctuation: braces, semicolons at EOL, arrows, assignment operators.
  const braceLines = lines.filter(l => /[{};]\s*$/.test(l)).length;
  if (braceLines >= 2) score += 2;
  if (/(=>|->|::|===|!==|\|\||&&)/.test(trimmed)) score += 2;
  if (/^\s*<\/?[a-zA-Z][\w-]*(\s|>)/.test(trimmed) && /<\/[a-zA-Z][\w-]*>\s*$/.test(trimmed)) score += 3;

  // Indentation structure (at least 2 indented non-bullet lines).
  const indentedCode = lines.filter(l => /^( {2,}|\t)[^\s-*+]/.test(l)).length;
  if (indentedCode >= 2 && lines.length >= 3) score += 1;

  // Penalize obvious prose sentences (long lines of words ending in period without code punctuation).
  const proseLines = lines.filter(l => /^[A-Z][a-z]+(\s+[a-zA-Z0-9,'"-]+){5,}[.!?]$/.test(l.trim())).length;
  if (proseLines >= 1 && braceLines === 0 && keywordLines === 0) score -= 3;

  const detected = detectLang(trimmed);
  if (detected.language !== 'Unknown' && detected.points >= 6) score += 2;

  return score >= 3;
}

export function detectCodeLanguage(text: string): string | null {
  const trimmed = text.trim();
  if (!trimmed) return null;
  const firstLine = trimmed.split('\n')[0] ?? '';

  // 1. Shebang
  if (firstLine.startsWith('#!')) {
    if (/\b(bash|sh|zsh)\b/.test(firstLine)) return 'bash';
    if (/\bpython[0-9.]*\b/.test(firstLine)) return 'python';
    if (/\bnode\b/.test(firstLine)) return 'javascript';
    if (/\bruby\b/.test(firstLine)) return 'ruby';
    if (/\bperl\b/.test(firstLine)) return 'perl';
    if (/\bphp\b/.test(firstLine)) return 'php';
  }

  // 2. JSON
  if ((trimmed.startsWith('{') && trimmed.endsWith('}')) || (trimmed.startsWith('[') && trimmed.endsWith(']'))) {
    try {
      const parsed = JSON.parse(trimmed);
      if (parsed && typeof parsed === 'object') return 'json';
    } catch { /* not JSON */ }
  }

  // 3. High-signal language heuristics
  if (/^\s*import\s+(SwiftUI|Foundation|UIKit|AppKit)\b/m.test(trimmed) || /\bsome\s+View\b/.test(trimmed)) return 'swift';
  if (/^\s*package\s+\w+\s*$/m.test(trimmed) && /\bfunc\s+\w+\s*\(/.test(trimmed)) return 'go';
  if (/\bfn\s+\w+\s*\(/.test(trimmed) && (/\blet\s+(mut\s+)?\w+/.test(trimmed) || /println!|vec!/.test(trimmed))) return 'rust';
  if (/^\s*(SELECT|INSERT\s+INTO|UPDATE\s+\w+\s+SET|DELETE\s+FROM|CREATE\s+TABLE)\b/im.test(trimmed)) return 'sql';
  if (/^\s*(export\s+)?(function|const|interface|type)\s+\w+.*:\s*(string|number|boolean|void|unknown|any)\b/m.test(trimmed)) return 'typescript';
  if (/^\s*def\s+\w+\s*\([^)]*\)\s*:/m.test(trimmed)) return 'python';
  if (/^\s*set\s+-[euo]+/m.test(trimmed) || /\b(fi|done|esac)\s*$/m.test(trimmed)) return 'bash';

  // 4. lang-detector pattern scores
  const detected = detectLang(trimmed);
  if (detected.language !== 'Unknown' && detected.points > 1) return detected.fence;

  // 5. highlightAuto fallback
  const auto = lowlight.highlightAuto(trimmed);
  const lang = auto.data?.language;
  return lang ? canonicalLanguage(lang) : null;
}

/** Markdown for a paste that is code, or null when the paste should stay plain text. */
export function pastedCodeMarkdown(text: string): string | null {
  if (!isLikelyCode(text)) return null;
  return wrapInFence(text, detectCodeLanguage(text));
}

export function caretInsideFence(text: string, caret: number): boolean {
  return parseFencedBlocks(text).some(block => caret >= block.contentStartOffset && caret <= block.endOffset);
}

export function wrapInFence(code: string, language?: string | null): string {
  const clean = code.replace(/\r\n/g, '\n').replace(/\n$/, '');
  const longest = Math.max(2, ...Array.from(clean.matchAll(/`+/g), m => m[0].length));
  const fence = '`'.repeat(longest + 1);
  const lang = language ? markdownFenceLanguage(language) : '';
  return `${fence}${lang}\n${clean}\n${fence}`;
}

// Contrast utilities (WCAG 2.1 relative luminance)
function hexToRgb(hex: string): [number, number, number] {
  const clean = hex.replace('#', '');
  const n = parseInt(clean, 16);
  return [(n >> 16) & 255, (n >> 8) & 255, n & 255];
}

function luminance(hex: string): number {
  const [r, g, b] = hexToRgb(hex).map(v => {
    const s = v / 255;
    return s <= 0.03928 ? s / 12.92 : Math.pow((s + 0.055) / 1.055, 2.4);
  });
  return 0.2126 * r + 0.7152 * g + 0.0722 * b;
}

export function contrastRatio(fg: string, bg: string): number {
  const l1 = luminance(fg);
  const l2 = luminance(bg);
  const [hi, lo] = l1 >= l2 ? [l1, l2] : [l2, l1];
  return (hi + 0.05) / (lo + 0.05);
}

export function adjustForContrast(fg: string, bg: string, isDark: boolean, minRatio = 4.5): string {
  if (contrastRatio(fg, bg) >= minRatio) return fg;
  let [r, g, b] = hexToRgb(fg);
  const target = isDark ? 255 : 0;
  for (let step = 1; step <= 20; step++) {
    const t = step / 20;
    const nr = Math.round(r + (target - r) * t);
    const ng = Math.round(g + (target - g) * t);
    const nb = Math.round(b + (target - b) * t);
    const candidate = `#${((1 << 24) | (nr << 16) | (ng << 8) | nb).toString(16).slice(1).toUpperCase()}`;
    if (contrastRatio(candidate, bg) >= minRatio) return candidate;
  }
  return isDark ? '#F4F4F0' : '#111111';
}

export function themeSyntaxColors(theme: Theme): Record<CodeRole, string> {
  const out = {} as Record<CodeRole, string>;
  for (const [role, spec] of Object.entries(roleDefaults) as [CodeRole, { themeField: keyof Theme }][]) {
    const raw = String(theme[spec.themeField] ?? theme.text);
    out[role] = adjustForContrast(raw, theme.codeBackground, theme.isDark, 4.5);
  }
  return out;
}
