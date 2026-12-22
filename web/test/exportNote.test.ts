import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import test from 'node:test';
import { exportFileName, exportHTML, exportPolicy } from '../src/exportNote.ts';
import { findSecrets, maskSecrets } from '../src/secrets.ts';

const fixture = readFileSync(new URL('../../shared/export-fixture.md', import.meta.url), 'utf8');

test('HTML export renders the shared fixture as a standalone page', () => {
  const html = exportHTML('Trip & Plans', fixture);
  assert.match(html, /^<!DOCTYPE html>/);
  assert.ok(html.includes(`<meta http-equiv="Content-Security-Policy" content="${exportPolicy}">`));
  assert.equal(exportPolicy, "default-src 'none'; img-src data:; style-src 'unsafe-inline'");
  assert.ok(html.includes('<title>Trip &amp; Plans</title>'));
  assert.ok(html.includes('<h1>Trip &amp; Plans</h1>'));
  assert.ok(html.includes('<strong>bags</strong>'));
  assert.ok(html.includes('<em>maps</em>'));
  assert.ok(html.includes('<a href="https://example.com/guide">the guide</a>'));
  assert.match(html, /<input type="checkbox" disabled=""\/> ?Book the hotel/);
  assert.match(html, /<input type="checkbox" disabled="" checked=""\/> ?Renew passport/);
  assert.ok(html.includes('<th style="text-align:left">Item</th>'));
  assert.ok(html.includes('<th style="text-align:right">Cost</th>'));
  assert.ok(html.includes('<blockquote>'));
  assert.ok(html.includes('<code class="language-swift">let x = &quot;&lt;b&gt;not bold&lt;/b&gt;&quot;\n</code>'));
  assert.ok(html.includes('<img src="data:image/png;base64,iVBORw0KGgo=" alt="Pasted"/>'));
});

test('HTML export loads nothing from the network and runs nothing', () => {
  const html = exportHTML('Trip', fixture);
  assert.doesNotMatch(html, /<img[^>]+src="(?!data:)/, 'only data URL pictures');
  assert.ok(html.includes('<a href="https://example.com/cat.png" class="remote-image">Remote</a>'), 'a web picture is a link');
  assert.ok(html.includes('[Image: Attached]'), 'an attachment the web cannot read stays a label');
  assert.doesNotMatch(html, /<script|<link|<iframe|url\(/i);
  assert.equal(exportHTML('<b>x</b>', '').includes('<title>&lt;b&gt;x&lt;/b&gt;</title>'), true);
});

test('HTML export shows front matter as properties, not raw YAML', () => {
  const html = exportHTML('Trip', '---\nstatus: draft\ntags: [travel]\n---\n# Trip\n');
  assert.ok(html.includes('<span class="front-matter-key">status</span> draft'));
  assert.ok(html.includes('<span class="front-matter-tag">#travel</span>'));
  assert.ok(html.includes('<h1>Trip</h1>'));
  assert.ok(!html.includes('<hr'));
});

test('exports mask what the Vault finds', () => {
  const hits = findSecrets(fixture);
  assert.deepEqual(hits.map(hit => hit.value), ['Gr33n!Tea']);
  const masked = maskSecrets(fixture, hits.map(hit => hit.value));
  assert.ok(masked.includes('Wifi password: •••• #travel'));
  assert.ok(!exportHTML('Trip', masked).includes('Gr33n!Tea'));
  assert.deepEqual(findSecrets('token: ghp_' + 'a'.repeat(36)).map(hit => hit.kind), ['apiKey']);
  assert.deepEqual(findSecrets('card 4111 1111 1111 1111').map(hit => hit.kind), ['card']);
  assert.deepEqual(findSecrets('The password is in 1Password'), []);
  assert.equal(maskSecrets('sk-abc and sk-abcdef', ['sk-abc', 'sk-abcdef']), '•••• and ••••');
});

test('export file names follow the note file', () => {
  assert.equal(exportFileName('Trip Plans.md', 'html'), 'Trip Plans.html');
  assert.equal(exportFileName('Trip/Plans: 2027', 'md'), 'Trip-Plans- 2027.md');
  assert.equal(exportFileName('  ', 'html'), 'Note.html');
});
