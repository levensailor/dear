import checks from '../../shared/skill-checks.json' with { type: 'json' };

// Same rules as Dear/Integrations/SkillCheck.swift, from shared/skill-checks.json. Runs on the device only.

export type SkillRule = { id: string; reason: string; patterns: string[] };
export type SkillFinding = { line: number; rule: string; reason: string; text: string };
export type SkillReviewLine = { line: number; text: string; reasons: string[] };

export const skillRules: SkillRule[] = checks.rules;

const compiled = skillRules.map(rule => ({ rule, patterns: rule.patterns.map(pattern => new RegExp(pattern, 'i')) }));
const cache = new Map<string, SkillFinding[]>();
const cacheLimit = 300;

/** Each SKILL.md line that matches a rule, ordered by line and then by rule. */
export function skillFindings(text: string): SkillFinding[] {
  const known = cache.get(text);
  if (known) return known;
  const findings: SkillFinding[] = [];
  text.split(/\r\n|\r|\n/).forEach((line, index) => {
    for (const { rule, patterns } of compiled) {
      if (patterns.some(pattern => pattern.test(line))) findings.push({ line: index + 1, rule: rule.id, reason: rule.reason, text: line.trim() });
    }
  });
  if (cache.size >= cacheLimit) cache.delete(cache.keys().next().value as string);
  cache.set(text, findings);
  return findings;
}

/** The findings grouped by line, for the skill view and the tile badge. */
export function skillReview(text: string): SkillReviewLine[] {
  const lines: SkillReviewLine[] = [];
  for (const finding of skillFindings(text)) {
    const last = lines.at(-1);
    if (last?.line === finding.line) last.reasons.push(finding.reason);
    else lines.push({ line: finding.line, text: finding.text, reasons: [finding.reason] });
  }
  return lines;
}

export function linesToReview(count: number) {
  return count === 1 ? '1 line to review' : `${count} lines to review`;
}
