// Secret patterns from the Mac and iPhone Vault (SecretScanner in Dear/Integrations/Vault.swift), so an export
// can mask what the Vault would flag. Keep the two lists in step.

export type SecretKind = 'password' | 'apiKey' | 'privateKey' | 'pin' | 'card' | 'account';
export type SecretHit = { kind: SecretKind; value: string };

export const secretTitles: Record<SecretKind, string> = {
  password: 'Password', apiKey: 'API key or token', privateKey: 'Private key', pin: 'PIN or code', card: 'Card number', account: 'Account or ID number',
};

const tokens: [RegExp, SecretKind][] = [
  [/(-----BEGIN [A-Z0-9 ]*PRIVATE KEY-----[\s\S]+?-----END [A-Z0-9 ]*PRIVATE KEY-----)/g, 'privateKey'],
  [/\b(gh[pousr]_[A-Za-z0-9]{36,255})\b/g, 'apiKey'],
  [/\b(github_pat_[A-Za-z0-9_]{22,255})\b/g, 'apiKey'],
  [/\b(glpat-[A-Za-z0-9_\-]{20,})/g, 'apiKey'],
  [/\b((?:AKIA|ASIA)[0-9A-Z]{16})\b/g, 'apiKey'],
  [/\b(xox[abprs]-[A-Za-z0-9-]{10,})/g, 'apiKey'],
  [/\b((?:sk|rk)_(?:live|test)_[A-Za-z0-9]{16,})/g, 'apiKey'],
  [/\b(sk-(?:ant-|proj-)?[A-Za-z0-9_\-]{20,})/g, 'apiKey'],
  [/\b(AIza[0-9A-Za-z_\-]{35})/g, 'apiKey'],
  [/\b(eyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,})/g, 'apiKey'],
  [/\b[a-zA-Z][a-zA-Z0-9+.\-]*:\/\/[^\s:/@]+:([^\s@/]+)@/g, 'password'],
];

const labeled: [RegExp, SecretKind][] = [
  [/\b(?:password|passwd|pwd|passphrase|pw)\b\s*(?:[:=]|is|-)\s*([^\s]+)/gi, 'password'],
  [/\b(?:password|passwd|pwd|passphrase|pw)\s+(?=[^\s]*[0-9!@#$%^&*?])([^\s]+)/gi, 'password'],
  [/\bpass\b\s*(?:[:=]|is)\s*([^\s]+)/gi, 'password'],
  [/\b(?:passcode|pin(?: code| number)?)\b\s*(?:[:=#]|is)?\s*([0-9]{3,8})\b/gi, 'pin'],
  [/\b(?:door|gate|garage|alarm|lock|safe|lockbox|keypad|access|entry|security|combo)\s+code\b\s*(?:[:=#]|is)?\s*([A-Za-z0-9#*]{3,12})(?![A-Za-z0-9])/gi, 'pin'],
  [/\bcombination\b\s*(?:[:=]|is)?\s*([0-9][0-9\-\s]{2,14}[0-9])/gi, 'pin'],
  [/\b(?:api[ _-]?key|secret(?:[ _-]?key)?|access[ _-]?key|client[ _-]?secret|auth[ _-]?token|token|bearer)\b\s*[:=]\s*([^\s]{8,})/gi, 'apiKey'],
  [/\b(?:account|acct)(?:\s*(?:number|no\.?|#))?\s*[:=#]?\s*([0-9]{6,17})\b/gi, 'account'],
  [/\brouting(?:\s*(?:number|no\.?|#))?\s*[:=#]?\s*([0-9]{9})\b/gi, 'account'],
  [/\b(?:ssn|social security(?: number)?)\b\s*[:=#]?\s*([0-9]{3}-?[0-9]{2}-?[0-9]{4})\b/gi, 'account'],
];

const card = /\b(?:\d[ -]?){12,18}\d\b/g;

const stopwords = new Set([
  'is', 'the', 'a', 'an', 'to', 'for', 'and', 'or', 'of', 'in', 'on', 'it', 'my', 'your', 'our', 'their', 'this', 'that',
  'reset', 'manager', 'managers', 'protected', 'required', 'changed', 'change', 'here', 'below', 'above', 'same', 'none',
  'n/a', 'na', 'tbd', 'field', 'policy', 'hint', 'hints', 'rules', 'expired', 'expires', 'less', 'free', 'login', 'with',
  'when', 'was', 'be', 'been', 'will', 'should', 'must', 'can', 'not', 'ask', 'see', 'use', 'using', 'unknown', '?',
  '1password', 'bitwarden', 'lastpass', 'keychain', 'vault', 'stored', 'saved', 'via', 'from',
]);

const wrap = /^[`"'*“”‘’<>]+|[`"'*“”‘’<>]+$/g;

export function cleanSecret(raw: string): string {
  let value = raw.replace(wrap, '');
  value = value.replace(/[.,;:)\]]+$/, '');
  return value.replace(wrap, '');
}

function plausible(value: string, kind: SecretKind): boolean {
  if (stopwords.has(value.toLowerCase())) return false;
  if (/^(http|\[|\(|#)/.test(value)) return false;
  return kind === 'pin' || kind === 'account' || kind === 'card' ? value.length >= 3 : value.length >= 4;
}

export function luhn(digits: number[]): boolean {
  let sum = 0;
  digits.slice().reverse().forEach((d, i) => { if (i % 2) { const x = d * 2; sum += x > 9 ? x - 9 : x; } else sum += d; });
  return sum % 10 === 0;
}

export function findSecrets(text: string): SecretHit[] {
  const out: SecretHit[] = [];
  const seen = new Set<string>();
  const add = (kind: SecretKind, raw: string) => {
    const value = kind === 'privateKey' ? raw : cleanSecret(raw);
    if (!plausible(value, kind) || seen.has(value)) return;
    seen.add(value);
    out.push({ kind, value });
  };
  for (const [pattern, kind] of [...tokens, ...labeled]) {
    for (const match of text.matchAll(pattern)) if (match[1]) add(kind, match[1]);
  }
  for (const match of text.matchAll(card)) {
    const digits = Array.from(match[0].replace(/\D/g, ''), Number);
    if (digits.length >= 13 && digits.length <= 19 && luhn(digits) && new Set(digits).size > 1) add('card', match[0]);
  }
  return out;
}

export const secretMask = '••••';

/** Replaces each secret with the mask, longest first so a value inside another is not left half shown. */
export function maskSecrets(text: string, secrets: string[]): string {
  return secrets.filter(Boolean).sort((a, b) => b.length - a.length).reduce((body, value) => body.split(value).join(secretMask), text);
}
