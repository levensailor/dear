#!/usr/bin/env node
// Vendors the pinned KaTeX and Mermaid builds next to Dear's renderer, for WebKit (macOS/iOS) and the web.
// Run after changing either version in web/package.json: node scripts/build-render-bundle.mjs
import { copyFileSync, mkdirSync, readdirSync, rmSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const modules = resolve(root, 'web/node_modules');
const shared = resolve(root, 'shared/render');
const web = resolve(root, 'web/public/render');

const vendor = [
  ['katex/dist/katex.min.js', 'katex.min.js'],
  ['katex/dist/katex.min.css', 'katex.min.css'],
  ['katex/LICENSE', 'katex.LICENSE.txt'],
  ['mermaid/dist/mermaid.min.js', 'mermaid.min.js'],
  ['mermaid/LICENSE', 'mermaid.LICENSE.txt'],
];
// Every engine Dear runs in reads woff2, so the woff and ttf fallbacks stay out of the apps.
const fonts = readdirSync(resolve(modules, 'katex/dist/fonts')).filter(name => name.endsWith('.woff2'));

rmSync(resolve(shared, 'fonts'), { recursive: true, force: true });
mkdirSync(resolve(shared, 'fonts'), { recursive: true });
for (const [from, to] of vendor) copyFileSync(resolve(modules, from), resolve(shared, to));
for (const name of fonts) copyFileSync(resolve(modules, 'katex/dist/fonts', name), resolve(shared, 'fonts', name));

rmSync(web, { recursive: true, force: true });
mkdirSync(resolve(web, 'fonts'), { recursive: true });
for (const name of readdirSync(shared)) if (name !== 'fonts') copyFileSync(resolve(shared, name), resolve(web, name));
for (const name of fonts) copyFileSync(resolve(shared, 'fonts', name), resolve(web, 'fonts', name));
console.log(`Vendored KaTeX, Mermaid, and ${fonts.length} fonts into shared/render and web/public/render`);
