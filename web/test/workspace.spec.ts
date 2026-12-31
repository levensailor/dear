import { expect, test, type Locator, type Page } from '@playwright/test';
import { songBody } from '../src/songs.ts';

// The shell is transparent glass; the active theme shows in the color variables it sets.
function themeBackground(page: Page) {
  return page.locator('.shell').evaluate(shell => getComputedStyle(shell).getPropertyValue('--dear-background').trim().toLowerCase());
}

test('a new folder takes a typed name and a dragged note', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/?sample=1');
  const nav = page.getByRole('navigation', { name: 'Note collections' });
  await nav.getByRole('button', { name: 'New folder' }).click();
  await page.getByRole('textbox', { name: 'Folder name' }).fill('Travel');
  await page.getByRole('textbox', { name: 'Folder name' }).press('Enter');
  await expect(nav.getByRole('button', { name: 'Travel' })).toHaveAttribute('aria-pressed', 'true');
  await nav.getByRole('button', { name: /^All notes/ }).click();
  await page.locator('.note-row', { hasText: 'Studio' }).dragTo(nav.getByRole('button', { name: 'Travel' }));
  await nav.getByRole('button', { name: 'Travel' }).click();
  await expect(page.locator('.note-row', { hasText: 'Studio' })).toBeVisible();
  await expect(page.locator('.note-row')).toHaveCount(1);

  await nav.getByRole('button', { name: /^All notes/ }).click();
  const field = page.locator('.note-row', { hasText: 'Field Notes' });
  const reading = page.locator('.note-row', { hasText: 'Reading List' });
  await field.click();
  await reading.click({ modifiers: ['Shift'] });
  await expect(field).toHaveAttribute('aria-selected', 'true');
  await expect(reading).toHaveAttribute('aria-selected', 'true');
  await field.dragTo(nav.getByRole('button', { name: 'Travel' }));
  await nav.getByRole('button', { name: 'Travel' }).click();
  // The shift range from Field Notes to Reading List also takes Garden Plan and Weekly Review.
  await expect(page.locator('.note-row')).toHaveCount(5);
});

test('shift-click selects several notes and deletes them', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/?sample=1');
  const rows = page.locator('.note-row');
  await rows.nth(0).click();
  await rows.nth(2).click({ modifiers: ['Shift'] });
  await expect(rows).toHaveCount(6);
  for (const index of [0, 1, 2]) await expect(rows.nth(index)).toHaveAttribute('aria-selected', 'true');
  await expect(rows.nth(3)).not.toHaveAttribute('aria-selected', 'true');
  await page.locator('.list-actions').getByRole('button', { name: 'Trash 3 notes' }).click();
  await expect(page.locator('.note-row')).toHaveCount(3);
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: /^Trash/ }).click();
  await expect(page.locator('.note-row')).toHaveCount(3);
  await page.locator('.note-row').nth(0).click({ modifiers: ['Meta'] });
  await page.locator('.note-row').nth(1).click({ modifiers: ['Meta'] });
  await page.locator('.note-row').nth(2).click({ modifiers: ['Meta'] });
  await page.locator('.list-actions').getByRole('button', { name: 'Delete 3 notes' }).click();
  await expect(page.locator('.note-row')).toHaveCount(0);
});

test('Return in a rendered note keeps a single line break', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/?sample=1');
  const toggle = page.getByRole('button', { name: /^(Show Markdown|Render Markdown)$/ });
  if (await toggle.getAttribute('aria-pressed') !== 'true') await toggle.click();
  const rendered = page.getByRole('textbox', { name: 'Rendered note' });
  await rendered.getByText('An evening walk, the river after rain, and a few things worth keeping.').click();
  await page.keyboard.press(process.platform === 'darwin' ? 'Meta+ArrowRight' : 'End');
  await page.keyboard.type('alpha');
  await page.keyboard.press('Enter');
  await page.keyboard.type('beta');
  await expect(rendered.locator('p', { hasText: 'alpha' }).locator('br')).toHaveCount(1);
  await page.getByRole('button', { name: 'Show Markdown' }).click();
  const source = await page.getByRole('textbox', { name: 'Markdown source' }).inputValue();
  expect(source).toContain('alpha\nbeta');
  expect(source).not.toContain('alpha\n\nbeta');
});

test('Enter continues a checklist item and a bullet in the rendered note', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/?sample=1');
  const rendered = page.getByRole('textbox', { name: 'Rendered note' });
  const toggle = page.getByRole('button', { name: /^(Show Markdown|Render Markdown)$/ });
  await rendered.getByText('Bring a pencil').click();
  await page.keyboard.press(process.platform === 'darwin' ? 'Meta+ArrowRight' : 'End');
  await page.keyboard.press('Enter');
  await page.keyboard.type('Pack water');
  await expect(rendered.getByRole('checkbox', { name: 'Task' })).toHaveCount(4);
  await toggle.click();
  const source = page.getByRole('textbox', { name: 'Markdown source' });
  await expect(source).toHaveValue(/- \[ \] Bring a pencil\n- \[ \] Pack water/);
  await toggle.click();
  await page.getByRole('button', { name: /Weekly Review/ }).click();
  await rendered.getByText('Share links that open once').click();
  await page.keyboard.press(process.platform === 'darwin' ? 'Meta+ArrowRight' : 'End');
  await page.keyboard.press('Enter');
  await page.keyboard.type('Ship the notes');
  await toggle.click();
  await expect(source).toHaveValue(/- Share links that open once\n- Ship the notes/);
  await expect(source).not.toHaveValue(/- \[ \] Ship the notes/);
});

test('Checklist leaves the caret after the box, and Tab nests the next item', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/?sample=1');
  const rendered = page.getByRole('textbox', { name: 'Rendered note' });
  await rendered.getByText('Bring a pencil').click();
  await page.keyboard.press(process.platform === 'darwin' ? 'Meta+ArrowRight' : 'End');
  await page.keyboard.press('Enter');
  await page.keyboard.press('Tab');
  await page.keyboard.type('Pack water');
  await page.getByRole('button', { name: 'Show Markdown' }).click();
  await expect(page.getByRole('textbox', { name: 'Markdown source' })).toHaveValue(/- \[ \] Bring a pencil\n {2}- \[ \] Pack water/);
});

test('sample workspace supports mobile navigation, Markdown, and search', async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/?sample=1');
  const toggle = page.getByRole('button', { name: /^(Show Markdown|Render Markdown)$/ });
  const editor = page.getByRole('textbox', { name: 'Markdown source' });
  const rendered = page.getByRole('textbox', { name: 'Rendered note' });
  // The title heading lives in the Note title field; both editors show the text below it.
  await expect(page.getByRole('textbox', { name: 'Note title' })).toHaveValue('Field Notes');
  await expect(rendered.getByRole('heading', { name: 'Before the next walk' })).toBeVisible();
  await expect(toggle).toHaveAccessibleName('Show Markdown');
  await expect(toggle).toHaveAttribute('aria-pressed', 'true');
  // Tick a task and type into the rendered note; the Markdown source follows live.
  const task = rendered.getByRole('checkbox', { name: 'Task' }).nth(1);
  await task.click();
  await expect(task).toBeChecked();
  await rendered.getByRole('heading', { name: 'Before the next walk' }).click();
  // macOS Chromium does not move the caret to the line end on End.
  await page.keyboard.press(process.platform === 'darwin' ? 'Meta+ArrowRight' : 'End');
  await page.keyboard.type(' today');
  await expect(rendered.getByRole('heading', { name: 'Before the next walk today' })).toBeVisible();
  await page.keyboard.press('ControlOrMeta+Shift+p');
  await expect(toggle).toHaveAttribute('aria-pressed', 'false');
  const value = await editor.inputValue();
  expect(value).not.toContain('# Field Notes');
  expect(value).toContain('## Before the next walk today\n');
  expect(value).toContain('- [x] Mark the footbridge on the map');
  // Untouched blocks keep their exact Markdown, including the wiki link and tag.
  expect(value).toContain('See [[Reading List]] for the book about river birds.\n\n#outside/walks');
  await editor.fill('# In this tab only\n\n![remote](https://example.com/tracker.png)\n\n<button>raw</button>\n\nword');
  await editor.evaluate(element => { const input = element as HTMLTextAreaElement; input.setSelectionRange(input.value.length, input.value.length); });
  await page.getByRole('button', { name: 'Bold', exact: true }).click();
  await expect(editor).toHaveValue(/\*\*word\*\*$/);
  await expect(page.locator('link[rel=icon]')).toHaveAttribute('href', '/deer.png');
  await toggle.click();
  await expect(rendered.getByRole('heading', { name: 'In this tab only' })).toBeVisible();
  await expect(rendered.getByText('[Image: remote]')).toBeVisible();
  await expect(page.locator('img[src*="example.com"]')).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'raw', exact: true })).toHaveCount(0);
  // Bold in rendered mode writes Markdown, and the image is kept verbatim.
  await rendered.getByText('word').dblclick();
  await page.getByRole('button', { name: 'Bold', exact: true }).click();
  await toggle.click();
  await expect(editor).toHaveValue('# In this tab only\n\n![remote](https://example.com/tracker.png)\n\n<button>raw</button>\n\nword');
  await page.getByRole('button', { name: 'Library', exact: true }).click();
  // On a phone the sidebar, and the deer with it, only shows on the library page.
  await expect(page.locator('.brand img')).toBeVisible();
  const navigation = page.getByRole('navigation', { name: 'Note collections' });
  for (const label of ['All notes', 'Pinned', 'To do', 'Trash', 'Personal', 'books']) {
    await expect(navigation.getByRole('button', { name: label, exact: true }).locator('svg')).toBeVisible();
  }
  await expect(page.getByRole('button', { name: /Pinned: Field Notes/ }).locator('svg')).toBeVisible();
  await page.getByRole('searchbox').fill('peregrine');
  await expect(page.getByRole('button', { name: /Reading List/ })).toBeVisible();
  await expect(page.getByRole('button', { name: /Field Notes/ })).toHaveCount(0);
});

test('CloudKit session reads a historical note and clears it on sign-out', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    let signOut;
    let identity = { user: { recordName: 'fixture' } };
    const container = {
      async setUpAuth() {
        const button = document.createElement('button');
        button.textContent = 'Fixture sign out';
        button.onclick = () => { identity = null; button.remove(); signOut(); };
        if (identity) document.getElementById('apple-sign-out-button').append(button);
        return identity;
      },
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(resolve => { signOut = resolve; }),
      privateCloudDatabase: { async fetchRecords(id) {
        if (id === 'Dear-Appearance-v1') return { records: [appearance] };
        return { records: [notes[id] ?? { recordName: id, serverErrorCode: 'NOT_FOUND' }] };
      }, async saveRecords(record, options) {
        if (record.recordType === 'Note') {
          if (options?.zoneID?.zoneName !== 'Notes') throw Error('Wrong zone');
          const existing = notes[record.recordName];
          if ((existing?.recordChangeTag) !== record.recordChangeTag) return { records: [{ recordName: record.recordName, serverErrorCode: 'CONFLICT' }] };
          notes[record.recordName] = { ...record, recordChangeTag: 't' + (++version) };
          window.saves.push(record);
          return { records: [notes[record.recordName]] };
        }
        if (record.recordChangeTag !== appearance.recordChangeTag) throw Error('Missing change tag');
        appearance = { ...record, recordChangeTag: 'second' }; return { records: [appearance] };
      }, async fetchRecordZoneChanges([options]) {
        const records = Object.values(notes).filter(record => !options.syncToken || changed.has(record.recordName));
        changed.clear();
        return { zones: [{ syncToken: 's' + version, records }] };
      } },
    };
    let version = 1;
    const changed = new Set();
    const notes = { OLD: { recordName: 'OLD', recordType: 'Note', recordChangeTag: 't1', fields: {
      path: { value: 'Archive/Older.md' }, body: { value: '# Older private note\\n' }, modified: { value: 1000 } } } };
    window.saves = [];
    // Simulates the Mac or iPhone saving a newer version of a note.
    window.remoteEdit = (id, body) => {
      notes[id] = { ...notes[id], recordChangeTag: 't' + (++version), fields: { ...notes[id].fields, body: { value: body }, modified: { value: Date.now() } } };
      changed.add(id);
    };
    let appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'first', fields: { payload: { value:
      JSON.stringify({themeID:'nord',customThemes:[],fontName:'Serif',fontSize:20,lineSpacing:6}) } } };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.goto('/');
  await page.getByRole('button', { name: /Older private note/ }).click();
  await page.getByRole('button', { name: 'Show Markdown', exact: true }).click();
  const editor = page.getByRole('textbox', { name: 'Markdown source' });
  const saves = () => page.evaluate(() => (window as unknown as { saves: { recordName: string; fields: { path: { value: string }; body: { value: string } } }[] }).saves);
  // Opens straight into the editor and saves itself, no Edit or Save step. The title heading lives in the Note title field.
  await expect(page.getByRole('textbox', { name: 'Note title' })).toHaveValue('Older private note');
  await editor.fill('\nEdited on the web');
  await expect(page.locator('.document-tools small')).toHaveText('Saved');
  expect((await saves()).at(-1)!.fields.body.value).toBe('# Older private note\n\nEdited on the web');
  // Another device's edit appears in the open note.
  await page.evaluate(() => (window as unknown as { remoteEdit(id: string, body: string): void }).remoteEdit('OLD', '# Older private note\n\nFrom the iPhone'));
  await page.evaluate(() => window.dispatchEvent(new Event('focus')));
  await expect(editor).toHaveValue(/From the iPhone/);
  // Both devices edit at once: this tab's text wins and the other version becomes a conflict copy.
  await page.evaluate(() => (window as unknown as { remoteEdit(id: string, body: string): void }).remoteEdit('OLD', '# Older private note\n\nFrom the Mac'));
  await editor.fill('\nTyped on the web');
  await expect(page.locator('.document-tools small')).toHaveText('Saved');
  const all = await saves();
  expect(all.find(save => save.fields.path.value === 'Archive/Older private note (conflict copy).md')!.fields.body.value).toBe('# Older private note (conflict copy)\n\nFrom the Mac');
  expect(all.at(-1)!.fields.body.value).toContain('Typed on the web');
  await page.getByRole('button', { name: 'New note' }).click();
  await page.getByRole('textbox', { name: 'Note name' }).fill('Written on the web');
  await page.getByRole('button', { name: 'Create note' }).click();
  await expect(editor).toBeFocused();
  const created = (await saves()).at(-1)!;
  expect(created.fields.path.value).toBe('Written on the web.md');
  expect(created.fields.body.value).toBe('# Written on the web\n');
  expect(created.recordName).toMatch(/^[0-9A-F-]{36}$/);
  await expect(page.getByRole('button', { name: /Written on the web/ })).toBeVisible();
  await page.getByRole('textbox', { name: 'Note title' }).fill('Revised title');
  await page.getByRole('textbox', { name: 'Note title' }).press('Enter');
  await expect(page.getByRole('button', { name: /Revised title/ })).toBeVisible();
  await page.locator('summary').filter({ hasText: 'Appearance' }).click();
  await expect(page.getByLabel('Font', { exact: true })).toHaveValue('Serif');
  await page.getByLabel('Design System', { exact: true }).selectOption('te');
  await expect(page.getByRole('status', { name: 'Appearance sync' })).toContainText('Appearance synced with iCloud');
  await expect.poll(() => themeBackground(page)).toBe('#f5f5f5');
  await page.getByLabel('Design System', { exact: true }).selectOption('liquid');
  await expect(page.getByLabel('Font', { exact: true })).toHaveValue('Serif');
  await page.getByRole('button', { name: 'Fixture sign out' }).click();
  await expect(page.getByText('Older private note')).toHaveCount(0);
  await expect(page.locator('header > small[role=status]')).toContainText("A notes app you'll fawn over");
});

// LEVE-17: with no newline after the heading, each keystroke used to join the title line.
test('typing under a heading-only title keeps the title', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const note = { recordName: 'H', recordType: 'Note', recordChangeTag: 't1', fields: {
      path: { value: 'Heading only.md' }, body: { value: '# Heading only' }, modified: { value: 1000 } } };
    window.saves = [];
    const container = {
      setUpAuth: async () => ({ user: { recordName: 'fixture' } }),
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        fetchRecords: async id => ({ records: [id === 'H' ? note : { recordName: id, serverErrorCode: 'NOT_FOUND' }] }),
        saveRecords: async record => { window.saves.push(record); return { records: [{ ...record, recordChangeTag: 't2' }] }; },
        fetchRecordZoneChanges: async () => ({ zones: [{ syncToken: 's1', records: [note] }] }),
      },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.goto('/');
  await page.getByRole('button', { name: /Heading only/ }).click();
  await page.getByRole('button', { name: 'Show Markdown', exact: true }).click();
  const editor = page.getByRole('textbox', { name: 'Markdown source' });
  await editor.pressSequentially('Body text');
  await expect(page.getByRole('textbox', { name: 'Note title' })).toHaveValue('Heading only');
  await expect(editor).toHaveValue('Body text');
  await expect(page.locator('.document-tools small')).toHaveText('Saved');
  const saved = await page.evaluate(() => (window as unknown as { saves: { recordName: string; fields: { body?: { value: string } } }[] }).saves.filter(save => save.recordName === 'H').at(-1)?.fields.body?.value);
  expect(saved).toBe('# Heading only\nBody text');
});

test('large note list preserves full title, excerpt, and date rows without shrinking', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const records = Array.from({ length: 80 }, (_, i) => ({
      recordName: 'N' + i, recordType: 'Note', recordChangeTag: 't1',
      fields: {
        path: { value: (i % 2 ? 'Gitlab/' : '') + 'Note ' + i + '.md' },
        body: { value: '# Note Title ' + i + '\\n\\nPreview body for note ' + i },
        modified: { value: Date.UTC(2026, 9, 28) - i * 86400000 },
        pinned: { value: i === 0 ? 1 : 0 },
      },
    }));
    const container = {
      setUpAuth: async () => ({ userRecordName: 'u' }),
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        fetchRecords: async () => ({ records: [{ serverErrorCode: 'NOT_FOUND' }] }),
        fetchRecordZoneChanges: async () => ({ zones: [{ syncToken: 's1', records }] }),
      },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.goto('/');
  const first = page.getByRole('button', { name: /Note Title 0/ });
  await expect(first).toBeVisible();
  const sizes = await first.evaluate(row => ({
    title: row.querySelector('strong')!.getBoundingClientRect().height,
    excerpt: row.querySelector('.note-excerpt')!.getBoundingClientRect().height,
    meta: row.querySelector('.note-meta')!.getBoundingClientRect().height,
  }));
  expect(sizes.title).toBeGreaterThan(12);
  expect(sizes.excerpt).toBeGreaterThan(12);
  expect(sizes.meta).toBeGreaterThan(10);
});

test('renders synced and default unified folder icons and syncs folder icon edits', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    let appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'dear-light', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: { 'My Songs': 'mic' } }) } } };
    const records = [
      { recordName: 'R1', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'My Songs/Chorus.md' }, body: { value: '# Chorus' }, modified: { value: 2000 } } },
      { recordName: 'R2', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'GitLab/API.md' }, body: { value: '# API' }, modified: { value: 1000 } } },
    ];
    const container = {
      setUpAuth: async () => ({ userRecordName: 'u' }),
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        fetchRecords: async id => ({ records: [id === 'Dear-Appearance-v1' ? appearance : { recordName: id, serverErrorCode: 'NOT_FOUND' }] }),
        saveRecords: async record => {
          // Host token, bridge, and clipboard syncs save their own records alongside the appearance.
          if (record.recordName !== 'Dear-Appearance-v1') return { records: [{ ...record, recordChangeTag: 'other' }] };
          appearance = { ...record, recordChangeTag: 'a2' };
          window.savedAppearance = JSON.parse(record.fields.payload.value);
          return { records: [appearance] };
        },
        fetchRecordZoneChanges: async () => ({ zones: [{ syncToken: 's1', records }] }),
      },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.goto('/');
  const nav = page.getByRole('navigation', { name: 'Note collections' });
  await expect(nav.getByRole('button', { name: 'My Songs', exact: true }).locator('svg')).toHaveAttribute('data-icon', 'mic');
  await expect(nav.getByRole('button', { name: 'GitLab', exact: true }).locator('svg')).toHaveAttribute('data-icon', 'git-branch');
  await nav.getByRole('button', { name: 'My Songs', exact: true }).click();
  await page.locator('summary').filter({ hasText: 'Appearance' }).click();
  await page.getByRole('radiogroup', { name: 'Folder icon' }).getByRole('radio', { name: 'Music' }).click();
  await expect(nav.getByRole('button', { name: 'My Songs', exact: true }).locator('svg')).toHaveAttribute('data-icon', 'music');
  await expect(page.getByRole('status', { name: 'Appearance sync' })).toHaveText('Appearance synced with iCloud');
  await page.getByLabel('Accent color', { exact: true }).fill('#88c0d0');
  await expect.poll(() => page.evaluate(() => (window as unknown as { savedAppearance?: { accentColor: string } }).savedAppearance?.accentColor)).toBe('#88c0d0');
  await expect(page.getByRole('status', { name: 'Appearance sync' })).toHaveText('Appearance synced with iCloud');
  const saved = await page.evaluate(() => (window as unknown as { savedAppearance: { themeID: string; folderIcons: Record<string, string> } }).savedAppearance);
  expect(saved.themeID).toBe('system');
  expect(saved.folderIcons['My Songs']).toBe('music');
});

function contrast(foreground: string, background: string) {
  const channels = (color: string) => (color.match(/\d+(?:\.\d+)?/g) ?? []).slice(0, 3).map(Number);
  const linear = (value: number) => {
    const channel = value / 255;
    return channel <= 0.03928 ? channel / 12.92 : ((channel + 0.055) / 1.055) ** 2.4;
  };
  const luminance = (color: string) => {
    const [r, g, b] = channels(color).map(linear);
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
  };
  const [lighter, darker] = [luminance(foreground), luminance(background)].sort((a, b) => b - a);
  return (lighter + 0.05) / (darker + 0.05);
}

async function iconContrast(icon: Locator) {
  const colors = await icon.evaluate(element => {
    const button = element.closest('.skill-icon-button');
    const painted = button && getComputedStyle(button).backgroundColor !== 'rgba(0, 0, 0, 0)' ? button : null;
    const surface = painted ?? element.closest('.skill-row, .skill-icon-menu');
    return {
      foreground: getComputedStyle(element).color,
      background: surface ? getComputedStyle(surface).backgroundColor : '',
    };
  });
  return contrast(colors.foreground, colors.background);
}

test('font awesome icons are choices for a folder and a skill', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/?sample=1');
  const nav = page.getByRole('navigation', { name: 'Note collections' });
  await nav.getByRole('button', { name: 'Projects', exact: true }).click();
  await page.locator('summary').filter({ hasText: 'Appearance' }).click();
  const icons = page.getByRole('radiogroup', { name: 'Folder icon' });
  const github = icons.getByRole('radio', { name: 'GitHub' });
  await expect(github).toHaveCount(1);
  await expect(github).toHaveText('');
  await github.click();
  const icon = nav.getByRole('button', { name: 'Projects', exact: true }).locator('svg');
  await expect(icon).toHaveAttribute('data-icon', 'fa-github');
  await expect(icon).toHaveAttribute('fill', 'currentColor');
  await expect(icon).toHaveAttribute('viewBox', '0 0 496 512');
  await nav.getByRole('button', { name: 'Skills', exact: true }).click();
  await page.locator('.skill-row').nth(1).getByRole('button', { name: 'Choose icon for field-guide' }).click();
  const gitlab = page.getByRole('menuitemradio', { name: 'GitLab' });
  await gitlab.scrollIntoViewIfNeeded();
  await gitlab.click();
  await expect(page.locator('.skill-row').nth(1).locator('.skill-icon')).toHaveAttribute('data-icon', 'fa-gitlab');
});

test('skills are a single column with a file editor and a folder navigator', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/?sample=1');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'Skills', exact: true }).click();
  await expect(page.getByPlaceholder('Search skills')).toBeVisible();
  await expect(page.locator('.list-heading .num')).toHaveText('2 skills');
  const rows = page.locator('.skill-row');
  await expect(rows).toHaveCount(2);
  await expect(page.locator('.note-row')).toHaveCount(0);
  await expect(page.locator('.skill-tile')).toHaveCount(0);
  await expect(rows.nth(0)).toContainText('review');
  await expect(rows.nth(0).locator('.skill-icon')).toHaveAttribute('data-icon', 'music');
  await expect(rows.nth(1)).toContainText('field-guide');
  await expect(rows.nth(1).locator('.skill-icon')).toHaveAttribute('data-icon', 'file-text');
  expect(await iconContrast(rows.nth(0).locator('.skill-icon'))).toBeGreaterThanOrEqual(3);
  await rows.nth(1).getByRole('button', { name: 'Choose icon for field-guide' }).click();
  const menuIcon = page.getByRole('menu', { name: 'Skill icons' }).locator('.skill-icon').first();
  expect(await iconContrast(menuIcon)).toBeGreaterThanOrEqual(3);
  await page.getByRole('menuitemradio', { name: 'Lightbulb' }).click();
  await expect(rows.nth(1).locator('.skill-icon')).toHaveAttribute('data-icon', 'lightbulb');
  await rows.nth(1).click();
  await expect(page.getByRole('button', { name: /^(Show Markdown|Render Markdown)$/ })).toHaveCount(0);
  await expect(page.getByRole('group', { name: 'Markdown formatting' })).toHaveCount(0);
  await expect(page.getByRole('textbox', { name: 'Skill source' })).toHaveValue(/icon: lightbulb/);
  await expect(page.getByRole('region', { name: 'SKILL.md lines to review' })).toHaveCount(0);
  await expect(page.getByText('Dear checks only SKILL.md')).toHaveCount(0);
  await page.keyboard.press('ControlOrMeta+Shift+p');
  await expect(page.getByRole('textbox', { name: 'Rendered note' })).toHaveCount(0);
  const boxes = await rows.evaluateAll(nodes => nodes.map(node => {
    const box = node.getBoundingClientRect();
    return { x: box.x, y: box.y, width: box.width, height: box.height };
  }));
  expect(boxes[0].width).toBeGreaterThan(boxes[0].height);
  expect(boxes[1].y).toBeGreaterThan(boxes[0].y);
  expect(Math.abs(boxes[0].x - boxes[1].x)).toBeLessThan(2);
  await expect(page.locator('.repo-folder.skill-folder')).toBeVisible();
  const panes = await page.locator('.repo-browser').evaluate(node => {
    const folder = node.querySelector('.skill-folder');
    return { browser: node.getBoundingClientRect().height, folder: folder?.getBoundingClientRect().height ?? 0 };
  });
  expect(panes.folder / panes.browser).toBeLessThan(0.32);
  await expect(page.locator('.repo-files')).toContainText('SKILL.md');
  await expect(page.locator('.repo-files')).toContainText('scripts');
  await page.locator('.repo-files').getByRole('button', { name: 'scripts' }).click();
  await page.locator('.repo-files').getByRole('button', { name: 'validate.py' }).click();
  await expect(page.getByRole('textbox', { name: 'Skill file' })).toHaveValue(/Validate this skill's output|Check that a field note/);
  await page.locator('.repo-crumb').getByRole('button', { name: 'Root' }).click();
  await page.locator('.repo-files').getByRole('button', { name: 'SKILL.md' }).click();
  await expect(page.getByRole('textbox', { name: 'Skill source' })).toHaveValue(/name: field-guide|icon: lightbulb/);
  await rows.nth(0).click();
  await expect(page.getByRole('textbox', { name: 'Skill source' })).toHaveValue(/name: review/);
  await rows.nth(1).click();
  await expect(page.getByRole('button', { name: 'Copy', exact: true })).toHaveAttribute('title', 'Copy skill');
  await page.emulateMedia({ colorScheme: 'dark' });
  await expect.poll(() => iconContrast(rows.nth(1).locator('.skill-icon'))).toBeGreaterThanOrEqual(3);
  await rows.nth(1).getByRole('button', { name: 'Choose icon for field-guide' }).click();
  await expect.poll(() => iconContrast(page.getByRole('menu', { name: 'Skill icons' }).locator('.skill-icon').first())).toBeGreaterThanOrEqual(3);
});

test('a new skill starts from the SKILL.md template', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, integrationFolders: ['Skills'] }) } } };
    const container = {
      setUpAuth: async () => ({ userRecordName: 'u' }),
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        fetchRecords: async () => ({ records: [appearance] }),
        saveRecords: async record => {
          window.created = record;
          (window.saves ||= []).push(record);
          return { records: [{ ...record, recordChangeTag: 't1' }] };
        },
        fetchRecordZoneChanges: async () => ({ zones: [{ syncToken: 's1', records: [] }] }),
      },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.goto('/');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'Skills', exact: true }).click();
  await page.getByRole('button', { name: 'New skill' }).click();
  const dialog = page.getByRole('dialog', { name: 'Add a skill' });
  await expect(dialog).toBeVisible();
  await expect(page.getByRole('textbox', { name: 'Markdown source' })).toHaveCount(0);
  await expect(dialog.getByLabel('Skill URL')).toBeVisible();
  await dialog.getByLabel('Skill name').fill('research and analysis');
  await expect(dialog.getByText('~/.agents/skills/research_and_analysis/SKILL.md')).toBeVisible();
  await dialog.getByRole('button', { name: 'Create skill' }).click();
  const editor = page.getByRole('textbox', { name: 'Skill source' });
  await expect(editor).toHaveValue(/^---\nname: research_and_analysis\n/);
  await expect(editor).toHaveValue(/# research_and_analysis\n\n## Objective/);
  await expect(page.locator('.skill-row')).toContainText('research_and_analysis');
  await expect(page.locator('.repo-files')).toContainText('scripts');
  const saves = await page.evaluate(() => (window as unknown as { saves: { fields: { path: { value: string }; body: { value: string } } }[] }).saves);
  expect(saves.map(record => record.fields.path.value)).toEqual(expect.arrayContaining([
    'Skills/research_and_analysis.md',
    'Skills/research_and_analysis/scripts/validate.py.md',
    'Skills/research_and_analysis/references/guidelines.md.md',
    'Skills/research_and_analysis/assets/template.md.md',
  ]));
  expect(saves.find(record => record.fields.path.value === 'Skills/research_and_analysis.md')?.fields.body.value).toContain('name: research_and_analysis');
});

test('a skill URL installs SKILL.md and the files beside it', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, integrationFolders: ['Skills'] }) } } };
    const container = {
      setUpAuth: async () => ({ userRecordName: 'u' }),
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        fetchRecords: async () => ({ records: [appearance] }),
        saveRecords: async record => {
          (window.saves ||= []).push(record);
          return { records: [{ ...record, recordChangeTag: 't1' }] };
        },
        fetchRecordZoneChanges: async () => ({ zones: [{ syncToken: 's1', records: [] }] }),
      },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.route('https://api.github.com/repos/anthropics/skills/contents/skills/pdf**', async route => {
    const url = route.request().url();
    if (url.includes('/scripts')) {
      await route.fulfill({ contentType: 'application/json', body: JSON.stringify([
        { name: 'extract.py', path: 'skills/pdf/scripts/extract.py', type: 'file', size: 12, download_url: 'https://raw.githubusercontent.com/anthropics/skills/main/skills/pdf/scripts/extract.py' },
      ]) });
      return;
    }
    await route.fulfill({ contentType: 'application/json', body: JSON.stringify([
      { name: 'SKILL.md', path: 'skills/pdf/SKILL.md', type: 'file', size: 40, download_url: 'https://raw.githubusercontent.com/anthropics/skills/main/skills/pdf/SKILL.md' },
      { name: 'scripts', path: 'skills/pdf/scripts', type: 'dir', size: 0, download_url: null },
    ]) });
  });
  await page.route('https://raw.githubusercontent.com/anthropics/skills/main/skills/pdf/SKILL.md', route => route.fulfill({ contentType: 'text/plain', body: '---\nname: pdf\ndescription: Read PDF files.\n---\n\n# PDF\n' }));
  await page.route('https://raw.githubusercontent.com/anthropics/skills/main/skills/pdf/scripts/extract.py', route => route.fulfill({ contentType: 'text/plain', body: 'print("pdf")\n' }));
  await page.goto('/');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'Skills', exact: true }).click();
  await page.getByRole('button', { name: 'New skill' }).click();
  const dialog = page.getByRole('dialog', { name: 'Add a skill' });
  await dialog.getByLabel('Skill URL').fill('https://github.com/anthropics/skills/tree/main/skills/pdf');
  await dialog.getByRole('button', { name: 'Install' }).first().click();
  await expect(page.locator('.skill-row')).toContainText('pdf');
  await expect(page.getByRole('textbox', { name: 'Skill source' })).toHaveValue(/name: pdf/);
  await page.locator('.repo-files').getByRole('button', { name: 'scripts' }).click();
  await page.locator('.repo-files').getByRole('button', { name: 'extract.py' }).click();
  await expect(page.getByRole('textbox', { name: 'Skill file' })).toHaveValue(/print\("pdf"\)/);
});

test('a refresh shows the cached library before iCloud reports changes', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    let release = () => {};
    const container = {
      setUpAuth: async () => ({ user: { recordName: 'fixture' } }),
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        fetchRecords: async () => ({ records: [] }),
        saveRecords: async () => ({ records: [] }),
        async fetchRecordZoneChanges([options]) {
          window.zoneCalls.push(options.syncToken || '');
          if (options.syncToken) await new Promise(resolve => { release = resolve; });
          return { zones: [{ syncToken: options.syncToken || 's1', records: options.syncToken ? [] : [{
            recordName: 'OLD', recordType: 'Note', recordChangeTag: 't1',
            fields: { path: { value: 'Inbox/Cached note.md' }, body: { value: '# Cached note' }, modified: { value: 1000 } },
          }] }] };
        },
      },
    };
    window.zoneCalls = [];
    window.releaseZone = () => release();
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.goto('/');
  const note = page.getByRole('button', { name: /Cached note/ });
  await expect(note).toBeVisible();
  await page.waitForFunction(async () => {
    const database = await new Promise<IDBDatabase>((resolve, reject) => {
      const open = indexedDB.open('dear-notes');
      open.onerror = () => reject(open.error);
      open.onsuccess = () => resolve(open.result);
    });
    const stored = await new Promise<string | undefined>((resolve, reject) => {
      const request = database.transaction('libraries', 'readonly').objectStore('libraries').get('iCloud.com.levensailor.dear\0fixture');
      request.onerror = () => reject(request.error);
      request.onsuccess = () => resolve(request.result);
    });
    database.close();
    return typeof stored === 'string' && stored.includes('Cached note');
  });
  await page.reload();
  await expect(note).toBeVisible();
  await expect.poll(() => page.evaluate(() => (window as unknown as { zoneCalls: string[] }).zoneCalls)).toEqual(['s1']);
  await page.evaluate(() => (window as unknown as { releaseZone(): void }).releaseZone());
});

test('a GitHub folder lists repository cards', async ({ page }) => {
  await page.route('https://api.github.com/**', route => {
    const url = route.request().url();
    if (url.endsWith('/readme')) return route.fulfill({ body: '# ciscoaxl\n\nPython SDK for Cisco CUCM AXL API\n' });
    if (url.includes('/contents')) {
      const raw = (route.request().headers().accept ?? '').includes('github.raw');
      if (raw && url.includes('/docs/guide.md')) return route.fulfill({ body: '# Guide\n\nHello from the folder.\n' });
      if (url.includes('/contents/docs')) return route.fulfill({ contentType: 'application/json', body: JSON.stringify([{ name: 'guide.md', path: 'docs/guide.md', type: 'file', html_url: 'https://github.com/levensailor/ciscoaxl/blob/main/docs/guide.md' }]) });
      if (raw) return route.fulfill({ body: '# ciscoaxl\n\nPython SDK for Cisco CUCM AXL API\n' });
      return route.fulfill({ contentType: 'application/json', body: JSON.stringify([
        { name: 'README.md', path: 'README.md', type: 'file', html_url: 'https://github.com/levensailor/ciscoaxl/blob/main/README.md' },
        { name: 'docs', path: 'docs', type: 'dir', html_url: 'https://github.com/levensailor/ciscoaxl/tree/main/docs' },
      ]) });
    }
    if (url.includes('/branches')) return route.fulfill({ contentType: 'application/json', body: JSON.stringify([{ name: 'main' }]) });
    if (url.includes('/tags')) return route.fulfill({ contentType: 'application/json', body: '[]' });
    if (url.includes('/releases/latest')) return route.fulfill({ status: 404, body: '' });
    return route.fulfill({ contentType: 'application/json', body: JSON.stringify({ full_name: 'levensailor/ciscoaxl', private: false, visibility: 'public', default_branch: 'main', description: 'Python SDK for Cisco CUCM AXL API', language: 'Python', stargazers_count: 96, forks_count: 45, homepage: 'https://dearnotes.app', html_url: 'https://github.com/levensailor/ciscoaxl' }) });
  });
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const container = {
      async setUpAuth() { return { user: { recordName: 'fixture' } }; },
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        async fetchRecords(id) {
          if (id === 'Dear-Appearance-v1') return { records: [appearance] };
          return { records: [{ recordName: id, serverErrorCode: 'NOT_FOUND' }] };
        },
        async saveRecords(record) { return { records: [{ ...record, recordChangeTag: 'saved' }] }; },
        async fetchRecordZoneChanges() { return { zones: [{ syncToken: 's1', records: [note] }] }; },
      },
    };
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, integrationFolders: ['GitHub'] }) } } };
    const note = { recordName: 'REPO', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'GitHub/ciscoaxl.md' }, modified: { value: 2000 }, body: { value:
      '# ciscoaxl\\n\\n<https://github.com/levensailor/ciscoaxl>\\n\\n> Python SDK for Cisco CUCM AXL API\\n<!-- dear-repo {"fullName":"levensailor/ciscoaxl","language":"Python","stars":96,"forks":45,"visibility":"public","homepage":"https://dearnotes.app"} -->\\n' } } };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.goto('/');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'GitHub', exact: true }).click();
  const card = page.locator('.repo-card');
  await expect(card).toContainText('ciscoaxl');
  await expect(card).toContainText('Public');
  await expect(card).toContainText('Python SDK for Cisco CUCM AXL API');
  await expect(card).toContainText('Python');
  await expect(card).toContainText('96');
  await expect(page.locator('.note-row')).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'New note' })).toHaveCount(0);
  await card.locator('.repo-card-main').click();
  await expect(page.getByRole('heading', { name: 'ciscoaxl' })).toBeVisible();
  await expect(page.getByText('1 Branch')).toBeVisible();
  await expect(page.getByRole('button', { name: 'README.md' })).toBeVisible();
  await page.getByRole('button', { name: 'docs' }).click();
  await page.getByRole('button', { name: 'guide.md' }).click();
  await expect(page.getByRole('heading', { name: 'Guide' })).toBeVisible();
  await expect(page.getByText('Hello from the folder.')).toBeVisible();
});

test('a GitHub folder sends the token saved in this browser', async ({ page }) => {
  let authorization = '';
  await page.route('https://api.github.com/**', route => {
    const url = route.request().url();
    if (url.includes('/repos/')) authorization = route.request().headers().authorization ?? '';
    if (url.endsWith('/user')) return route.fulfill({ contentType: 'application/json', body: JSON.stringify({ login: 'octocat' }) });
    if (url.includes('/user/repos')) return route.fulfill({ contentType: 'application/json', body: '[]' });
    if (url.endsWith('/readme')) return route.fulfill({ body: '# ciscoaxl\n\nHello from the token.\n' });
    if (url.includes('/contents')) return route.fulfill({ contentType: 'application/json', body: '[]' });
    if (url.includes('/branches')) return route.fulfill({ contentType: 'application/json', body: JSON.stringify([{ name: 'main' }]) });
    if (url.includes('/tags')) return route.fulfill({ contentType: 'application/json', body: '[]' });
    if (url.includes('/releases/latest')) return route.fulfill({ status: 404, body: '' });
    return route.fulfill({ contentType: 'application/json', body: JSON.stringify({ full_name: 'levensailor/ciscoaxl', private: true, visibility: 'private', default_branch: 'main', html_url: 'https://github.com/levensailor/ciscoaxl' }) });
  });
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const container = {
      async setUpAuth() { return { user: { recordName: 'fixture' } }; },
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        async fetchRecords(id) {
          if (id === 'Dear-Appearance-v1') return { records: [appearance] };
          return { records: [{ recordName: id, serverErrorCode: 'NOT_FOUND' }] };
        },
        async saveRecords(record) { return { records: [{ ...record, recordChangeTag: 'saved' }] }; },
        async fetchRecordZoneChanges() { return { zones: [{ syncToken: 's1', records: [note] }] }; },
      },
    };
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, integrationFolders: ['GitHub'] }) } } };
    const note = { recordName: 'REPO', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'GitHub/ciscoaxl.md' }, modified: { value: 2000 }, body: { value:
      '# ciscoaxl\\n\\n<https://github.com/levensailor/ciscoaxl>\\n\\n> Private SDK\\n<!-- dear-repo {"fullName":"levensailor/ciscoaxl","visibility":"private"} -->\\n' } } };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.goto('/');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'GitHub', exact: true }).click();
  await page.getByLabel('GitHub token').fill('ghp_test_token');
  await page.getByRole('button', { name: 'Save token' }).click();
  await expect(page.getByRole('button', { name: 'GitHub token active · octocat' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Update' })).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'Revoke' })).toHaveCount(0);
  await expect(page.getByLabel('GitHub token')).toHaveCount(0);
  await page.getByRole('button', { name: 'GitHub token active · octocat' }).click();
  await page.getByLabel('GitHub token').fill('ghp_replacement');
  await page.getByRole('button', { name: 'Cancel' }).click();
  await expect(page.getByRole('button', { name: 'GitHub token active · octocat' })).toBeVisible();
  await page.locator('.repo-card-main').click();
  await expect(page.getByRole('heading', { name: 'ciscoaxl' })).toBeVisible();
  await expect(page.getByText('Hello from the token.')).toBeVisible();
  expect(authorization).toBe('Bearer ghp_test_token');
});

test('a GitLab folder lists projects', async ({ page }) => {
  await page.route('https://gitlab.com/api/v4/**', route => {
    const url = route.request().url();
    if (url.includes('/repository/files/') && url.includes('/raw')) return route.fulfill({ body: '# dialops\n\nTelephony control\n' });
    if (url.includes('/repository/tree')) return route.fulfill({ contentType: 'application/json', body: JSON.stringify([{ name: 'README.md', path: 'README.md', type: 'blob' }]) });
    if (url.includes('/repository/branches')) return route.fulfill({ contentType: 'application/json', body: JSON.stringify([{ name: 'main' }]) });
    if (url.includes('/repository/tags')) return route.fulfill({ contentType: 'application/json', body: '[]' });
    if (url.includes('/releases')) return route.fulfill({ contentType: 'application/json', body: '[]' });
    return route.fulfill({ contentType: 'application/json', body: JSON.stringify({ default_branch: 'main', web_url: 'https://gitlab.com/levensailor/dialops' }) });
  });
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const container = {
      async setUpAuth() { return { user: { recordName: 'fixture' } }; },
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        async fetchRecords(id) {
          if (id === 'Dear-Appearance-v1') return { records: [appearance] };
          return { records: [{ recordName: id, serverErrorCode: 'NOT_FOUND' }] };
        },
        async saveRecords(record) { return { records: [{ ...record, recordChangeTag: 'saved' }] }; },
        async fetchRecordZoneChanges() { return { zones: [{ syncToken: 's1', records: [note] }] }; },
      },
    };
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, integrationFolders: ['GitLab'] }) } } };
    const note = { recordName: 'GL', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'GitLab/dialops.md' }, modified: { value: 2000 }, body: { value:
      '# dialops\\n\\n<https://gitlab.com/levensailor/dialops>\\n\\n> Telephony control\\n<!-- dear-repo {"fullName":"levensailor/dialops","host":"gitlab","namespace":"Jeff Levensailor","role":"Owner","stars":0,"forks":1,"issues":0,"mergeRequests":2,"pipeline":"success","visibility":"private","created":"2026-11-20T00:00:00Z"} -->\\n' } } };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.goto('/');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'GitLab', exact: true }).click();
  const row = page.locator('.gitlab-row');
  await expect(row).toContainText('Jeff Levensailor / dialops');
  const chrome = await row.evaluate(node => {
    const style = getComputedStyle(node);
    return { radius: style.borderRadius, background: style.backgroundColor, border: style.borderTopWidth };
  });
  expect(chrome.radius).toBe('10px');
  expect(chrome.border).toBe('1px');
  expect(chrome.background).not.toBe('rgba(0, 0, 0, 0)');
  await expect(row).toContainText('Owner');
  await expect(row).toContainText('Telephony control');
  await expect(row).toContainText('Created');
  await expect(page.locator('.note-row')).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'New project' })).toHaveCount(0);
  await row.locator('.gitlab-main').click();
  await expect(page.getByRole('heading', { name: 'dialops' })).toBeVisible();
  await expect(page.getByText('1 Branch')).toBeVisible();
  await expect(page.getByRole('button', { name: 'README.md' })).toBeVisible();
});

test('a GitLab token saved in iCloud lists projects that are not notes yet', async ({ page }) => {
  let tokenHeader = '';
  const projects = [
    { id: 1, name: 'Dialops', path: 'dialops', path_with_namespace: 'levensailor/dialops', web_url: 'https://gitlab.com/levensailor/dialops', description: 'Telephony control', visibility: 'private', namespace: { name: 'Jeff Levensailor', path: 'levensailor', kind: 'user' }, permissions: { project_access: { access_level: 50 } }, star_count: 0, forks_count: 1, open_issues_count: 0, created_at: '2026-11-20T00:00:00.000Z' },
    { id: 2, name: 'Widget', path: 'widget', path_with_namespace: 'acme/widget', web_url: 'https://gitlab.com/acme/widget', description: 'A second project', visibility: 'private', namespace: { name: 'Acme', path: 'acme', kind: 'group' }, permissions: { group_access: { access_level: 30 } }, star_count: 3, forks_count: 0, open_issues_count: 1, created_at: '2026-01-02T00:00:00.000Z' },
  ];
  await page.route('https://gitlab.com/api/v4/**', route => {
    const url = route.request().url();
    tokenHeader = route.request().headers()['private-token'] ?? tokenHeader;
    if (url.includes('/projects?')) return route.fulfill({ contentType: 'application/json', body: JSON.stringify(projects) });
    if (url.includes('/pipelines')) return route.fulfill({ contentType: 'application/json', body: JSON.stringify([{ id: 9, status: 'success' }]) });
    if (url.includes('/merge_requests')) return route.fulfill({ contentType: 'application/json', body: '[]', headers: { 'X-Total': '4' } });
    return route.fulfill({ contentType: 'application/json', body: JSON.stringify({ default_branch: 'main' }) });
  });
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const container = {
      async setUpAuth() { return { user: { recordName: 'fixture' } }; },
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        async fetchRecords(id) {
          if (id === 'Dear-Appearance-v1') return { records: [appearance] };
          if (id === 'Dear-Host-Tokens-v1') return { records: [tokens] };
          return { records: [{ recordName: id, serverErrorCode: 'NOT_FOUND' }] };
        },
        async saveRecords(record) { return { records: [{ ...record, recordChangeTag: 'saved' }] }; },
        async fetchRecordZoneChanges() { return { zones: [{ syncToken: 's1', records: [note] }] }; },
      },
    };
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, integrationFolders: ['GitLab'] }) } } };
    const tokens = { recordName: 'Dear-Host-Tokens-v1', recordChangeTag: 'k1', fields: { payload: { value:
      JSON.stringify({ gitlab: { 'https://gitlab.com': { token: 'glpat-from-icloud', modified: 5000 } } }) } } };
    const note = { recordName: 'GL', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'GitLab/dialops.md' }, modified: { value: 2000 }, body: { value:
      '# dialops\\n\\n<https://gitlab.com/levensailor/dialops>\\n\\n> Telephony control\\n<!-- dear-repo {"fullName":"levensailor/dialops","host":"gitlab","namespace":"Jeff Levensailor","role":"Owner","stars":0,"forks":1,"issues":0,"mergeRequests":2,"pipeline":"success","visibility":"private","created":"2026-11-20T00:00:00Z"} -->\\n' } } };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.goto('/');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'GitLab', exact: true }).click();
  await expect(page.getByText('GitLab token active')).toBeVisible();
  await expect(page.getByText('Acme / widget')).toBeVisible();
  await expect(page.getByText('A second project')).toBeVisible();
  await expect(page.getByText('Developer')).toBeVisible();
  await expect(page.locator('.gitlab-row')).toHaveCount(2);
  expect(tokenHeader).toBe('glpat-from-icloud');
});

test('a Dev folder lists projects and opens an editable file pane', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const container = {
      async setUpAuth() { return { user: { recordName: 'fixture' } }; },
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        async fetchRecords(id) {
          if (id === 'Dear-Appearance-v1') return { records: [appearance] };
          return { records: [{ recordName: id, serverErrorCode: 'NOT_FOUND' }] };
        },
        async saveRecords(record) { return { records: [{ ...record, recordChangeTag: 'saved' }] }; },
        async fetchRecordZoneChanges() { return { zones: [{ syncToken: 's1', records: [note] }] }; },
      },
    };
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, integrationFolders: ['Dev'] }) } } };
    const note = { recordName: 'DEV', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Dev/dialops.md' }, modified: { value: 2000 }, body: { value:
      '# dialops\\n\\n\`~/dev/dialops\`\\n\\n## Ideas\\n' } } };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.goto('/');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'Dev', exact: true }).click();
  await expect(page.getByPlaceholder('Search projects')).toBeVisible();
  await expect(page.locator('.list-heading .num')).toHaveText('1 project');
  await expect(page.locator('.note-row')).toHaveCount(0);
  await expect(page.getByRole('button', { name: 'New project' })).toHaveCount(0);
  const row = page.locator('.dev-row');
  await expect(row).toContainText('dialops');
  await row.click();
  await expect(page.getByRole('button', { name: 'Choose the dev folder' })).toBeVisible();
  await expect(page.locator('.repo-folder')).toBeVisible();
  await expect(page.getByRole('textbox', { name: 'Project file' })).toHaveCount(0);
});

test('clipboard hides the list and asks before reading other apps', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/?sample=1');
  const nav = page.getByRole('navigation', { name: 'Note collections' });
  await nav.getByRole('button', { name: 'Clipboard' }).click();
  await expect(page.locator('.list')).toBeHidden();
  await expect(page.getByRole('heading', { name: 'Remember copies' })).toBeVisible();
  await expect(page.getByRole('button', { name: 'Allow clipboard' })).toBeVisible();
  const brand = page.locator('.brand strong');
  await brand.evaluate(node => {
    const range = document.createRange();
    range.selectNodeContents(node);
    const selection = window.getSelection();
    selection?.removeAllRanges();
    selection?.addRange(range);
    document.execCommand('copy');
  });
  await expect(page.locator('.clip-tile')).toContainText(/dear/i);
  await page.context().grantPermissions(['clipboard-read', 'clipboard-write']);
  await page.locator('.clip-tile').getByRole('button', { name: 'Copy item' }).click();
  await expect(page.locator('.clip-tile')).toContainText('Copied');
});

const clipboardPixel = 'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==';

async function openClipboardCopies(page: Page) {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.addInitScript(image => {
    const now = Date.now();
    localStorage.setItem('dear.clipboard', JSON.stringify({
      items: [
        { id: '11111111-1111-4111-8111-111111111111', text: '', at: now, image },
        { id: '22222222-2222-4222-8222-222222222222', text: 'Image caption', at: now - 1, image },
        { id: '33333333-3333-4333-8333-333333333333', text: 'Plain text', at: now - 2 },
      ],
      removed: [],
      cleared: 0,
    }));
    const state = { failImage: false, failText: false, writes: [] as Record<string, string>[] };
    Object.assign(window, { clipboardTest: state });
    Object.defineProperty(navigator, 'clipboard', {
      configurable: true,
      value: {
        write: async (items: ClipboardItem[]) => {
          if (state.failImage) throw new DOMException('Clipboard denied', 'NotAllowedError');
          const written: Record<string, string> = {};
          for (const item of items) {
            for (const type of item.types) {
              const blob = await item.getType(type);
              written[type] = type === 'text/plain' ? await blob.text() : `${blob.type}:${blob.size}`;
            }
          }
          state.writes.push(written);
        },
        writeText: async (text: string) => {
          if (state.failText) throw new DOMException('Clipboard denied', 'NotAllowedError');
          state.writes.push({ 'text/plain': text });
        },
      },
    });
  }, clipboardPixel);
  await page.goto('/?sample=1');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'Clipboard' }).click();
  await expect(page.locator('.clip-tile')).toHaveCount(3);
}

type ClipboardTestState = { failImage: boolean; failText: boolean; writes: Record<string, string>[] };

async function setClipboardFailures(page: Page, failImage: boolean, failText = false) {
  await page.evaluate(({ failImage, failText }) => {
    Object.assign((window as unknown as { clipboardTest: ClipboardTestState }).clipboardTest, { failImage, failText });
  }, { failImage, failText });
}

async function clipboardWrites(page: Page) {
  return page.evaluate(() => (window as unknown as { clipboardTest: ClipboardTestState }).clipboardTest.writes);
}

test('failed image-only clipboard copy shows an error and allows retrying', async ({ page }) => {
  const errors: string[] = [];
  page.on('pageerror', error => errors.push(error.message));
  await openClipboardCopies(page);
  const tile = page.locator('.clip-tile').first();
  const copy = tile.getByRole('button', { name: 'Copy item' });
  await expect(tile).toContainText('Tap to copy');

  await setClipboardFailures(page, true, true);
  await copy.click();
  await expect(tile.getByRole('alert')).toHaveText('Could not copy this item. Check your browser’s clipboard permissions and try again.');
  await expect(tile).not.toContainText('Copied');
  expect(await clipboardWrites(page)).toEqual([]);

  await setClipboardFailures(page, false);
  await copy.click();
  await expect(tile).toContainText('Copied');
  await expect(tile.getByRole('alert')).toHaveCount(0);
  const size = Buffer.from(clipboardPixel.split(',')[1], 'base64').length;
  expect(await clipboardWrites(page)).toEqual([{ 'image/png': `image/png:${size}` }]);

  // A failure immediately after a successful copy replaces the success message.
  await setClipboardFailures(page, true);
  await copy.click();
  await expect(tile.getByRole('alert')).toBeVisible();
  await expect(tile).not.toContainText('Copied');
  expect(await clipboardWrites(page)).toHaveLength(1);
  await expect(page.locator('.clip-tile')).toHaveCount(3);
  expect(errors).toEqual([]);
});

test('clipboard copies images with text and falls back to text when needed', async ({ page }) => {
  await openClipboardCopies(page);
  const combined = page.locator('.clip-tile').filter({ hasText: 'Image caption' });
  const plain = page.locator('.clip-tile').filter({ hasText: 'Plain text' });
  const size = Buffer.from(clipboardPixel.split(',')[1], 'base64').length;

  await combined.getByRole('button', { name: 'Copy item' }).click();
  await expect(combined).toContainText('Copied');
  expect(await clipboardWrites(page)).toEqual([{ 'image/png': `image/png:${size}`, 'text/plain': 'Image caption' }]);

  await setClipboardFailures(page, true);
  await combined.getByRole('button', { name: 'Copy item' }).click();
  await expect.poll(() => clipboardWrites(page)).toHaveLength(2);
  await expect(combined).toContainText('Copied');
  await expect(combined.getByRole('alert')).toHaveCount(0);
  expect((await clipboardWrites(page))[1]).toEqual({ 'text/plain': 'Image caption' });

  await setClipboardFailures(page, true, true);
  await combined.getByRole('button', { name: 'Copy item' }).click();
  await expect(combined.getByRole('alert')).toContainText('Could not copy this item.');
  await expect(combined).not.toContainText('Copied');

  await plain.getByRole('button', { name: 'Copy item' }).click();
  await expect(plain.getByRole('alert')).toContainText('Could not copy this item.');
  await expect(combined.getByRole('alert')).toHaveCount(0);

  await setClipboardFailures(page, false);
  await plain.getByRole('button', { name: 'Copy item' }).click();
  await expect(plain).toContainText('Copied');
  await expect(page.locator('.clip-tile').getByRole('alert')).toHaveCount(0);
  expect((await clipboardWrites(page)).at(-1)).toEqual({ 'text/plain': 'Plain text' });
});

test('dropping a picture into a note keeps the image', async ({ page }) => {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/?sample=1');
  await page.locator('.note-row', { hasText: 'Studio' }).click();
  const editor = page.locator('.rendered-editor');
  await expect(editor).toBeVisible();
  await editor.evaluate(node => {
    const png = Uint8Array.from(atob('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='), char => char.charCodeAt(0));
    const file = new File([png], 'pixel.png', { type: 'image/png' });
    const transfer = new DataTransfer();
    transfer.items.add(file);
    node.dispatchEvent(new DragEvent('drop', { bubbles: true, cancelable: true, dataTransfer: transfer }));
  });
  const frame = page.locator('.canvas-image');
  await expect(frame.locator('img')).toHaveAttribute('src', /^data:image\/png;base64,/);
  const box = (await frame.boundingBox())!;
  await page.mouse.move(box.x + 40, box.y + 24);
  await page.mouse.down();
  await page.mouse.move(box.x + 150, box.y + 120, { steps: 8 });
  await page.mouse.up();
  const handle = page.getByLabel('Resize image');
  const handleBox = (await handle.boundingBox())!;
  await page.mouse.move(handleBox.x + 6, handleBox.y + 6);
  await page.mouse.down();
  await page.mouse.move(handleBox.x + 80, handleBox.y + 6, { steps: 6 });
  await page.mouse.up();
  await page.getByRole('button', { name: 'Show Markdown' }).click();
  const source = page.getByRole('textbox', { name: 'Markdown source' });
  await expect(source).toHaveValue(/!\[[^\]]*\]\(data:image\/png;base64,/);
  const layout = (await source.inputValue()).match(/"(\d+) (\d+) (\d+)"/);
  expect(layout).toBeTruthy();
  expect(Number(layout?.[1])).toBeGreaterThan(320);
  expect(Number(layout?.[2])).toBeGreaterThan(36);
});

async function dropPixel(page: Page) {
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.abort());
  await page.goto('/?sample=1');
  await page.locator('.note-row', { hasText: 'Studio' }).click();
  const editor = page.locator('.rendered-editor');
  await expect(editor).toBeVisible();
  await editor.evaluate(node => {
    const png = Uint8Array.from(atob('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg=='), char => char.charCodeAt(0));
    const file = new File([png], 'pixel.png', { type: 'image/png' });
    const transfer = new DataTransfer();
    transfer.items.add(file);
    node.dispatchEvent(new DragEvent('drop', { bubbles: true, cancelable: true, dataTransfer: transfer }));
  });
  await expect(page.locator('.canvas-image img')).toHaveAttribute('src', /^data:image\/png;base64,/);
}

test('backspace removes a pasted picture', async ({ page }) => {
  await dropPixel(page);
  await page.locator('.canvas-image').click();
  await page.keyboard.press('Backspace');
  await expect(page.locator('.canvas-image')).toHaveCount(0);
  await page.getByRole('button', { name: 'Show Markdown' }).click();
  await expect(page.getByRole('textbox', { name: 'Markdown source' })).not.toHaveValue(/data:image\/png/);
});

test('the image menu deletes a pasted picture', async ({ page }) => {
  await dropPixel(page);
  await page.locator('.canvas-image').click({ button: 'right' });
  await page.getByRole('button', { name: 'Delete Image' }).click();
  await expect(page.locator('.canvas-image')).toHaveCount(0);
  await page.getByRole('button', { name: 'Show Markdown' }).click();
  await expect(page.getByRole('textbox', { name: 'Markdown source' })).not.toHaveValue(/data:image\/png/);
});

test('songs shows the iPhone and where each lyric page lands', async ({ page }) => {
  const first = songBody('Start a Fire', 'light the **match**\n#####\nsecond page', {
    startsOn: '', hidden: false, sort: 0, tabs: { version: 1, pages: [] },
  });
  const second = songBody('Pete Davidson', 'later', {
    startsOn: '', hidden: false, sort: 1, tabs: { version: 1, pages: [] },
  });
  const records = [
    { recordName: 'S1', recordType: 'Note', recordChangeTag: 't1', fields: {
      path: { value: 'Songs/Start a Fire.md' }, modified: { value: 1000 }, pinned: { value: 0 }, body: { value: first },
    } },
    { recordName: 'S2', recordType: 'Note', recordChangeTag: 't1', fields: {
      path: { value: 'Songs/Pete Davidson.md' }, modified: { value: 1001 }, pinned: { value: 0 }, body: { value: second },
    } },
  ];
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: { Songs: 'music' }, integrationFolders: ['Songs'] }) } } };
    const notes = ${JSON.stringify(records)};
    const container = {
      setUpAuth: async () => ({ userRecordName: 'u' }),
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        fetchRecords: async () => ({ records: [appearance] }),
        saveRecords: async record => {
          if (record.recordType === 'Note') window.created = record;
          return { records: [{ ...record, recordChangeTag: 't2' }] };
        },
        fetchRecordZoneChanges: async () => ({ zones: [{ syncToken: 's1', records: notes }] }),
      },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.setViewportSize({ width: 1400, height: 900 });
  await page.goto('/');
  const nav = page.getByRole('navigation', { name: 'Note collections' });
  await nav.getByRole('button', { name: 'Songs', exact: true }).click();
  await expect(page.locator('.list')).toBeHidden();
  const board = page.locator('.songs');
  await expect(board.getByText('iPhone 16 Pro simulator')).toHaveCount(0);
  await expect(board.getByText(/Drag a note/)).toHaveCount(0);
  const tools = board.locator('.songs-tools');
  await expect(tools.getByRole('button', { name: 'Pink cue' })).toBeVisible();
  await expect(tools.getByRole('button', { name: 'Add A to page 1' })).toBeVisible();
  await expect(board.locator('.songs-phone')).toBeVisible();
  const lyricsBox = await board.locator('#song-lyrics').boundingBox();
  const editorBox = await board.locator('.songs-editor').boundingBox();
  const screenBox = await board.locator('.songs-screen').boundingBox();
  const stageLyrics = await board.locator('.songs-lyrics').boundingBox();
  expect(lyricsBox!.height).toBeGreaterThan(editorBox!.height * 0.45);
  expect(stageLyrics!.height).toBeGreaterThan(screenBox!.height * 0.7);
  await expect(board.locator('.songs-lyrics mark.pink')).toHaveText('match');
  await expect(board.getByText('Page 1 / 2')).toBeVisible();
  await board.getByRole('button', { name: 'Next' }).click();
  await expect(board.locator('.songs-lyrics')).toHaveText('second page');
  await expect(board.getByText('Page 2 / 2')).toBeVisible();
  await board.getByRole('button', { name: 'Previous' }).click();
  await board.getByRole('button', { name: 'New song' }).click();
  await expect(board.getByLabel('Song title')).toHaveValue('Untitled song');
  const created = await page.evaluate(() => (window as unknown as { created: { fields: { path: { value: string }; body: { value: string } } } }).created);
  expect(created.fields.path.value).toBe('Songs/Untitled song.md');
  expect(created.fields.body.value).toContain('<!-- dear-song');
});

test('lightr opens the wrap studio and the print sheet', async ({ page }) => {
  const body = '# Tour wrap\n\n<!-- dear-lightr {"version":1,"design":{"vinyl":"white","bodyColor":"red","layers":[]}} -->\n';
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: { Lightr: 'flame' }, integrationFolders: ['Lightr'] }) } } };
    const notes = [{ recordName: 'L1', recordType: 'Note', recordChangeTag: 't1', fields: {
      path: { value: 'Lightr/Tour wrap.md' }, modified: { value: 1000 }, pinned: { value: 0 }, body: { value: ${JSON.stringify(body)} },
    } }];
    const container = {
      setUpAuth: async () => ({ userRecordName: 'u' }),
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        fetchRecords: async () => ({ records: [appearance] }),
        saveRecords: async record => {
          if (record.recordType === 'Note') window.created = record;
          return { records: [{ ...record, recordChangeTag: 't2' }] };
        },
        fetchRecordZoneChanges: async () => ({ zones: [{ syncToken: 's1', records: notes }] }),
      },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.setViewportSize({ width: 1400, height: 900 });
  await page.goto('/');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'Lightr', exact: true }).click();
  await expect(page.locator('.list')).toBeHidden();
  const studio = page.locator('.lightr');
  await expect(studio.getByLabel('Wrap artboard')).toBeVisible();
  await expect(studio.getByRole('tablist', { name: 'Wraps' })).toBeVisible();
  await expect(studio.getByRole('tab', { name: 'Tour wrap' })).toBeVisible();
  await expect(studio.getByLabel('Interactive lighter preview')).toBeInViewport();
  await expect(studio.getByText('Vinyl & Shell')).toBeInViewport();
  await page.evaluate(async () => {
    const canvas = document.createElement('canvas');
    canvas.width = 12;
    canvas.height = 12;
    const paint = canvas.getContext('2d')!;
    paint.fillStyle = '#2151A7';
    paint.fillRect(0, 0, 12, 12);
    const blob = await new Promise<Blob>(resolve => canvas.toBlob(value => resolve(value!), 'image/png'));
    const file = new File([blob], 'paste.png', { type: 'image/png' });
    const data = new DataTransfer();
    data.items.add(file);
    window.dispatchEvent(new ClipboardEvent('paste', { clipboardData: data, bubbles: true, cancelable: true }));
  });
  await expect(studio.getByRole('button', { name: 'paste.png' })).toBeVisible();
  await studio.getByRole('button', { name: 'Clear Vinyl' }).click();
  await studio.getByRole('button', { name: 'Print Sheet' }).click();
  await expect(studio.getByLabel('Six-slot Letter sheet preview')).toBeVisible();
  await studio.getByRole('button', { name: 'New wrap' }).click();
  const created = await page.evaluate(() => (window as unknown as { created: { fields: { path: { value: string }; body: { value: string } } } }).created);
  expect(created.fields.path.value).toBe('Lightr/Untitled wrap.md');
  expect(created.fields.body.value).toContain('<!-- dear-lightr');
});

test('inspiration opens the globe and keeps the board in the note', async ({ page }) => {
  // Labels only draw on the side facing the camera, which starts level on +z; the bubble sits off center so the click below lands on the globe.
  const body = '# Inspiration\n\n<!-- dear-inspiration {"version":1,"entities":[{"id":"a","kind":"text","theta":1.07,"phi":1.27,"scale":1,"title":"a line"}],"edges":[],"media":{}} -->\n';
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: { Inspiration: 'globe' }, integrationFolders: ['Inspiration'] }) } } };
    const notes = [{ recordName: 'I1', recordType: 'Note', recordChangeTag: 't1', fields: {
      path: { value: 'Inspiration/Inspiration.md' }, modified: { value: 1000 }, pinned: { value: 0 }, body: { value: ${JSON.stringify(body)} },
    } }];
    const container = {
      setUpAuth: async () => ({ userRecordName: 'u' }),
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        fetchRecords: async () => ({ records: [appearance] }),
        saveRecords: async record => {
          if (record.recordType === 'Note') window.created = record;
          return { records: [{ ...record, recordChangeTag: 't2' }] };
        },
        fetchRecordZoneChanges: async () => ({ zones: [{ syncToken: 's1', records: notes }] }),
      },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.setViewportSize({ width: 1400, height: 900 });
  await page.goto('/');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'Inspiration', exact: true }).click();
  await expect(page.locator('.list')).toBeHidden();
  const board = page.locator('.inspiration-board');
  await expect(board.locator('.insp-word')).toHaveText('Inspiration');
  await expect(board.locator('.insp-title')).toHaveText('a line');
  await expect(board.getByRole('button', { name: 'text' })).toHaveCount(0);
  const box = (await board.boundingBox())!;
  await page.mouse.click(box.x + box.width / 2, box.y + box.height / 2);
  await board.getByRole('button', { name: 'Add bubble' }).click();
  await board.getByLabel('Bubble name').fill('second line');
  await expect.poll(async () => page.evaluate(() => (window as unknown as { created?: { fields: { body: { value: string } } } }).created?.fields.body.value ?? '')).toContain('second line');
});

