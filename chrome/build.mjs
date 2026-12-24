import { build } from 'esbuild';
import { execFileSync } from 'node:child_process';
import { existsSync, rmSync } from 'node:fs';
import { dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = dirname(fileURLToPath(import.meta.url));
const extDir = resolve(root, 'dear-bookmarks');
const outFile = resolve(extDir, 'clip-content.js');
const zipFile = resolve(root, 'store/dear-bookmarks.zip');

await build({
  entryPoints: [resolve(root, 'src/clip-content.js')],
  bundle: true,
  format: 'iife',
  platform: 'browser',
  target: ['chrome120'],
  minify: true,
  legalComments: 'inline',
  footer: { js: 'globalThis.__dearClipResult;' },
  outfile: outFile,
});

if (existsSync(zipFile)) {
  rmSync(zipFile);
}
execFileSync('zip', ['-r', '-q', zipFile, '.'], { cwd: extDir });
console.log(`Built ${outFile} and ${zipFile}`);
