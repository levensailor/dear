import detectorData from '../../shared/lang-detector.json' with { type: 'json' };

type Checker = { pattern: string; points: number; nearTop?: boolean };
type LanguageSpec = { name: string; fence: string; checkers: Checker[] };

const languages = detectorData.languages as LanguageSpec[];
const compiled = languages.map(language => ({
  ...language,
  checkers: language.checkers.map(checker => ({
    ...checker,
    regex: new RegExp(checker.pattern),
  })),
}));

function nearTop(index: number, lineCount: number): boolean {
  if (lineCount <= 10) return true;
  return index < lineCount / 10;
}

function pointsFor(line: string, checkers: { regex: RegExp; points: number }[]): number {
  let total = 0;
  for (const checker of checkers) {
    checker.regex.lastIndex = 0;
    if (checker.regex.test(line)) total += checker.points;
  }
  return total;
}

/** Score a snippet with the lang-detector patterns. Unknown starts at 1 point. */
export function detectLang(snippet: string): { language: string; fence: string; points: number } {
  let lines = snippet.replace(/\r\n?/g, '\n').replace(/\n{2,}/g, '\n').split('\n');
  if (lines.length > 500) {
    lines = lines.filter((_, index) => nearTop(index, lines.length) || index % Math.ceil(lines.length / 500) === 0);
  }

  let best = { language: 'Unknown', fence: '', points: 1 };
  for (const language of compiled) {
    let points = 0;
    for (let index = 0; index < lines.length; index++) {
      const checkers = nearTop(index, lines.length)
        ? language.checkers
        : language.checkers.filter(checker => !checker.nearTop);
      points += pointsFor(lines[index] ?? '', checkers);
    }
    if (points > best.points) best = { language: language.name, fence: language.fence, points };
  }
  return best;
}
