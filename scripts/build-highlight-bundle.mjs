#!/usr/bin/env node
// Builds the pinned highlight.js common-set bundle for JavaScriptCore (macOS/iOS) and web parity.
import { mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { build } from '../web/node_modules/esbuild/lib/main.js';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const catalog = JSON.parse(readFileSync(resolve(root, 'shared/code-languages.json'), 'utf8'));
const ids = catalog.languages.map(l => l.id);

const imports = ids.map((id, i) => `import lang_${i} from 'highlight.js/lib/languages/${id}';`).join('\n');
const registrations = ids.map((id, i) => `hljs.registerLanguage(${JSON.stringify(id)}, lang_${i});`).join('\n');

const entry = `
import hljs from 'highlight.js/lib/core';
${imports}
${registrations}

globalThis.DearHighlight = {
  highlight(code, language) {
    if (!language || !hljs.getLanguage(language)) {
      return { value: '', language: '' };
    }
    const res = hljs.highlight(code, { language, ignoreIllegals: true });
    return { value: res.value, language: res.language || language };
  },
  highlightAuto(code, subset) {
    const res = subset && subset.length ? hljs.highlightAuto(code, subset) : hljs.highlightAuto(code);
    return {
      value: res.value,
      language: res.language || '',
      relevance: res.relevance || 0,
      secondBestRelevance: res.secondBest ? res.secondBest.relevance : 0
    };
  },
  listLanguages() {
    return hljs.listLanguages();
  }
};
`;

const result = await build({
  stdin: {
    contents: entry,
    resolveDir: resolve(root, 'web'),
    loader: 'js',
  },
  bundle: true,
  minify: true,
  format: 'iife',
  target: ['es2020'],
  write: false,
});

const out = result.outputFiles[0].contents;
for (const rel of ['shared/code/highlight.min.js', 'web/public/code/highlight.min.js']) {
  const dest = resolve(root, rel);
  mkdirSync(dirname(dest), { recursive: true });
  writeFileSync(dest, out);
}
console.log(`Built highlight.min.js (${out.length} bytes, ${ids.length} languages)`);
