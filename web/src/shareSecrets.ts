export type SecretKind = 'password' | 'apiKey' | 'privateKey' | 'pin' | 'card' | 'account';

export type SecretSpan = {
  start: number;
  end: number;
  value: string;
  kind: SecretKind;
};

export type ShareSegment =
  | { kind: 'text'; text: string }
  | { kind: 'secret'; id: string; text: string; secretKind: SecretKind };

const TOKENS: Array<[RegExp, SecretKind]> = [
  [/(-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]+?-----END [A-Z0-9 ]*PRIVATE KEY-----)/g, 'privateKey'],
  [/\b(gh[pousr]_[A-Za-z0-9]{36,255})\b/g, 'apiKey'],
  [/\b(github_pat_[A-Za-z0-9_]{22,255})\b/g, 'apiKey'],
  [/\b(glpat-[A-Za-z0-9_-]{20,})/g, 'apiKey'],
  [/\b((?:AKIA|ASIA)[0-9A-Z]{16})\b/g, 'apiKey'],
  [/\b(xox[abprs]-[A-Za-z0-9-]{10,})/g, 'apiKey'],
  [/\b((?:sk|rk)_(?:live|test)_[A-Za-z0-9]{16,})/g, 'apiKey'],
  [/\b(sk-(?:ant-|proj-)?[A-Za-z0-9_-]{20,})/g, 'apiKey'],
  [/\b(AIza[0-9A-Za-z_-]{35})/g, 'apiKey'],
  [/\b(eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,})/g, 'apiKey'],
  [/\b[a-zA-Z][a-zA-Z0-9+.-]*:\/\/[^\s:/@]+:([^\s@/]+)@/g, 'password'],
];

const LABELED: Array<[RegExp, SecretKind]> = [
  [/\b(?:password|passwd|pwd|passphrase|pw)\b\s*(?:[:=]|is|-)\s*([^\s]+)/gi, 'password'],
  [/\b(?:password|passwd|pwd|passphrase|pw)\s+(?=[^\s]*[0-9!@#$%^&*?])([^\s]+)/gi, 'password'],
  [/\bpass\b\s*(?:[:=]|is)\s*([^\s]+)/gi, 'password'],
  [/\b(?:passcode|pin(?: code| number)?)\b\s*(?:[:=#]|is)?\s*([0-9]{3,8})\b/gi, 'pin'],
  [/\b(?:door|gate|garage|alarm|lock|safe|lockbox|keypad|access|entry|security|combo)\s+code\b\s*(?:[:=#]|is)?\s*([A-Za-z0-9#*]{3,12})(?![A-Za-z0-9])/gi, 'pin'],
  [/\bcombination\b\s*(?:[:=]|is)?\s*([0-9][0-9-\s]{2,14}[0-9])/gi, 'pin'],
  [/\b(?:api[ _-]?key|secret(?:[ _-]?key)?|access[ _-]?key|client[ _-]?secret|auth[ _-]?token|token|bearer)\b\s*[:=]\s*([^\s]{8,})/gi, 'apiKey'],
  [/\b(?:account|acct)(?:\s*(?:number|no\.?|#))?\s*[:=#]?\s*([0-9]{6,17})\b/gi, 'account'],
  [/\brouting(?:\s*(?:number|no\.?|#))?\s*[:=#]?\s*([0-9]{9})\b/gi, 'account'],
  [/\b(?:ssn|social security(?: number)?)\b\s*[:=#]?\s*([0-9]{3}-?[0-9]{2}-?[0-9]{4})\b/gi, 'account'],
];

const CARD_RE = /\b(?:\d[ -]?){12,18}\d\b/g;

const STOPWORDS = new Set([
  'is', 'the', 'a', 'an', 'to', 'for', 'and', 'or', 'of', 'in', 'on', 'it', 'my', 'your', 'our', 'their', 'this', 'that',
  'reset', 'manager', 'managers', 'protected', 'required', 'changed', 'change', 'here', 'below', 'above', 'same', 'none',
  'n/a', 'na', 'tbd', 'field', 'policy', 'hint', 'hints', 'rules', 'expired', 'expires', 'less', 'free', 'login', 'with',
  'when', 'was', 'be', 'been', 'will', 'should', 'must', 'can', 'not', 'ask', 'see', 'use', 'using', 'unknown', '?',
  '1password', 'bitwarden', 'lastpass', 'keychain', 'vault', 'stored', 'saved', 'via', 'from',
]);

const WRAP_CHARS = new Set(['`', '"', "'", '*', '“', '”', '‘', '’', '<', '>']);
const TRAILING_PUNCT = new Set(['.', ',', ';', ':', ')', ']']);

function trimSpan(text: string, start: number, end: number): { start: number; end: number; value: string } {
  let s = start;
  let e = end;
  while (s < e && WRAP_CHARS.has(text[s])) s++;
  while (e > s && WRAP_CHARS.has(text[e - 1])) e--;
  while (e > s && TRAILING_PUNCT.has(text[e - 1])) e--;
  while (s < e && WRAP_CHARS.has(text[s])) s++;
  while (e > s && WRAP_CHARS.has(text[e - 1])) e--;
  return { start: s, end: e, value: text.slice(s, e) };
}

function plausible(value: string, kind: SecretKind): boolean {
  if (STOPWORDS.has(value.toLowerCase())) return false;
  if (value.startsWith('http') || value.startsWith('[') || value.startsWith('(') || value.startsWith('#')) return false;
  if (kind === 'pin' || kind === 'account' || kind === 'card') return value.length >= 3;
  return value.length >= 4;
}

export function luhn(digits: number[]): boolean {
  let sum = 0;
  for (let i = 0; i < digits.length; i++) {
    const d = digits[digits.length - 1 - i];
    if (i % 2 === 1) {
      const x = d * 2;
      sum += x > 9 ? x - 9 : x;
    } else {
      sum += d;
    }
  }
  return sum % 10 === 0;
}

/** Finds secret spans in shared note text, matching Dear's Vault patterns. */
export function findSecretSpans(text: string): SecretSpan[] {
  const candidates: SecretSpan[] = [];

  for (const [pattern, kind] of [...TOKENS, ...LABELED]) {
    pattern.lastIndex = 0;
    let match: RegExpExecArray | null;
    while ((match = pattern.exec(text)) !== null) {
      const group = match[1];
      if (!group) continue;
      const offsetInMatch = match[0].lastIndexOf(group);
      if (offsetInMatch < 0) continue;
      const rawStart = match.index + offsetInMatch;
      const rawEnd = rawStart + group.length;
      const trimmed = kind === 'privateKey'
        ? { start: rawStart, end: rawEnd, value: group }
        : trimSpan(text, rawStart, rawEnd);
      if (!trimmed.value || !plausible(trimmed.value, kind)) continue;
      candidates.push({ start: trimmed.start, end: trimmed.end, value: trimmed.value, kind });
    }
  }

  CARD_RE.lastIndex = 0;
  let cardMatch: RegExpExecArray | null;
  while ((cardMatch = CARD_RE.exec(text)) !== null) {
    const raw = cardMatch[0];
    const digits = [...raw].filter(ch => ch >= '0' && ch <= '9').map(Number);
    if (digits.length >= 13 && digits.length <= 19 && luhn(digits)) {
      candidates.push({ start: cardMatch.index, end: cardMatch.index + raw.length, value: raw, kind: 'card' });
    }
  }

  // Sort by start ascending, then longer spans first so we keep the most complete match on overlap.
  candidates.sort((a, b) => a.start - b.start || (b.end - b.start) - (a.end - a.start));

  const out: SecretSpan[] = [];
  let cursor = 0;
  for (const span of candidates) {
    if (span.start < cursor) continue;
    out.push(span);
    cursor = span.end;
  }
  return out;
}

export function splitSecretSegments(text: string, spans: SecretSpan[] = findSecretSpans(text)): ShareSegment[] {
  if (!spans.length) return [{ kind: 'text', text }];
  const segments: ShareSegment[] = [];
  let cursor = 0;
  spans.forEach((span, idx) => {
    if (span.start > cursor) segments.push({ kind: 'text', text: text.slice(cursor, span.start) });
    segments.push({ kind: 'secret', id: `secret-${idx}`, text: text.slice(span.start, span.end), secretKind: span.kind });
    cursor = span.end;
  });
  if (cursor < text.length) segments.push({ kind: 'text', text: text.slice(cursor) });
  return segments;
}

export function shareFilename(title: string): string {
  const base = title
    .trim()
    .replace(/[<>:"/\\|?*\x00-\x1f]/g, '')
    .replace(/\s+/g, '-')
    .replace(/-+/g, '-')
    .replace(/^-|-$/g, '')
    .slice(0, 80);
  return `${base || 'shared-note'}.md`;
}
