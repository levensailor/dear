import assert from 'node:assert/strict';
import { readdirSync, readFileSync } from 'node:fs';
import test from 'node:test';
import vm from 'node:vm';
import { fenced, richBlocks, type RichBlock } from '../src/rich.ts';

type Fixtures = {
  note: string;
  noteBlocks: RichBlock[];
  cases: { markdown: string; blocks: RichBlock[] }[];
  invalid: { diagram: string; math: string };
};

const shared = new URL('../../shared/', import.meta.url);
const fixtures = JSON.parse(readFileSync(new URL('rich-fixtures.json', shared), 'utf8')) as Fixtures;
const note = readFileSync(new URL(fixtures.note, shared), 'utf8');

test('the shared fixture note finds the same math and diagram as the Mac and iPhone', () => {
  assert.deepEqual(richBlocks(note), fixtures.noteBlocks);
});

test('dollar signs become math by the same rules as the Mac and iPhone', () => {
  for (const row of fixtures.cases) assert.deepEqual(richBlocks(row.markdown), row.blocks, JSON.stringify(row.markdown));
});

test('a diagram fence outlasts the backticks inside it', () => {
  assert.equal(fenced('mermaid', 'a'), '```mermaid\na\n```');
  assert.equal(fenced('mermaid', 'say ````hi````'), '`````mermaid\nsay ````hi````\n`````');
});

test('the renderer files are byte-identical between shared/ and web/public/', () => {
  const web = new URL('../public/render/', import.meta.url);
  const names = readdirSync(new URL('render/', shared)).filter(name => name !== 'fonts');
  assert.deepEqual(readdirSync(web).filter(name => name !== 'fonts').sort(), names.sort());
  for (const name of names) assert.ok(readFileSync(new URL(`render/${name}`, shared)).equals(readFileSync(new URL(name, web))), name);
  const fonts = readdirSync(new URL('render/fonts/', shared));
  assert.ok(fonts.length > 0 && fonts.every(name => name.endsWith('.woff2')));
  assert.deepEqual(readdirSync(new URL('fonts/', web)).sort(), fonts.sort());
});

test('the vendored versions match package.json', () => {
  const pkg = JSON.parse(readFileSync(new URL('../package.json', import.meta.url), 'utf8')) as { devDependencies: Record<string, string> };
  const katex = readFileSync(new URL('render/katex.min.css', shared), 'utf8');
  assert.ok(katex.includes(`content:"${pkg.devDependencies.katex}"`), 'katex.min.css version');
  const mermaid = readFileSync(new URL('render/mermaid.min.js', shared), 'utf8');
  assert.ok(mermaid.includes(`"${pkg.devDependencies.mermaid}"`), 'mermaid.min.js version');
});

test('the shared renderer draws the fixture note offline, and reports what it cannot draw', async () => {
  const context = vm.createContext({ console });
  context.globalThis = context;
  for (const name of ['katex.min.js', 'mermaid.min.js', 'render.js']) {
    vm.runInContext(readFileSync(new URL(`render/${name}`, shared), 'utf8'), context, { filename: name });
  }
  const render = context.DearRender as {
    math(tex: string, display: boolean): { html?: string; error?: string };
    diagram(source: string): Promise<{ svg?: string; error?: string }>;
  };
  for (const block of fixtures.noteBlocks) {
    if (block.kind === 'math') {
      const out = render.math(block.text, block.display);
      assert.equal(out.error, undefined, block.text);
      assert.match(out.html ?? '', block.display ? /^<span class="katex-display">/ : /^<span class="katex">/);
    } else {
      const out = await render.diagram(block.text);
      assert.equal(out.error, undefined, block.text);
      assert.match(out.svg ?? '', /^<svg [^>]*aria-roledescription="flowchart"/);
      assert.doesNotMatch(out.svg ?? '', /<script|<foreignObject|https?:\/\/(?!www\.w3\.org)/i);
    }
  }
  const badMath = render.math(fixtures.invalid.math, true);
  assert.equal(badMath.html, undefined);
  assert.match(badMath.error ?? '', /\S/);
  const badDiagram = await render.diagram(fixtures.invalid.diagram);
  assert.equal(badDiagram.svg, undefined);
  assert.match(badDiagram.error ?? '', /line 2/);
});
