import { expect, test, type Page } from '@playwright/test';
import { promptNoteBody } from '../src/promptProject.ts';

const follow = promptNoteBody('Follow-up email', 'Write a follow-up about the launch.');
const plain = promptNoteBody('Summarize', 'Summarize the text above in three bullets.');

const idea = { recordName: 'N1', recordType: 'Note', recordChangeTag: 't1', fields: {
  path: { value: 'Ideas.md' }, modified: { value: 900 }, pinned: { value: 0 }, body: { value: '# Ideas\n\nA plain note.' },
} };

async function openPrompts(page: Page, records = [
  { recordName: 'P1', recordType: 'Note', recordChangeTag: 't1', fields: {
    path: { value: 'Prompts/Follow-up email.md' }, modified: { value: 1000 }, pinned: { value: 0 }, body: { value: follow },
  } },
  { recordName: 'P2', recordType: 'Note', recordChangeTag: 't1', fields: {
    path: { value: 'Prompts/Summarize.md' }, modified: { value: 1001 }, pinned: { value: 0 }, body: { value: plain },
  } },
  idea,
]) {
  await page.addInitScript(() => {
    const copies: string[] = [];
    (window as unknown as { copies: string[] }).copies = copies;
    Object.defineProperty(navigator, 'clipboard', { configurable: true, value: {
      writeText: async (text: string) => { copies.push(text); },
      readText: async () => copies.at(-1) ?? '',
    } });
  });
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: { Prompts: 'message-square' }, integrationFolders: ['Prompts'] }) } } };
    const notes = ${JSON.stringify(records)};
    const container = {
      setUpAuth: async () => ({ userRecordName: 'u' }),
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        fetchRecords: async () => ({ records: [appearance] }),
        saveRecords: async record => {
          if (record.recordType === 'Note' || record.recordType === 'PromptProject') (window.saved ??= []).push(record);
          return { records: [{ ...record, recordChangeTag: 't2' }] };
        },
        fetchRecordZoneChanges: async () => ({ zones: [{ syncToken: 's1', records: notes }] }),
      },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.setViewportSize({ width: 1400, height: 900 });
  await page.goto('/');
}

test('a prompt compiles the project menus and copies with one tap', async ({ page }) => {
  await openPrompts(page);
  const nav = page.getByRole('navigation', { name: 'Note collections' });
  await nav.getByRole('button', { name: /^All notes/ }).click();
  await expect(page.locator('.note-row', { hasText: 'Ideas' })).toBeVisible();
  await expect(page.locator('.note-row', { hasText: 'Follow-up email' })).toHaveCount(0);

  await nav.getByRole('button', { name: 'Prompts', exact: true }).click();
  await expect(page.locator('.list')).toBeHidden();
  const board = page.locator('.prompts');
  await expect(board.locator('.prompts-tab')).toHaveCount(2);
  await expect(board.getByLabel('Prompt title')).toHaveValue('Follow-up email');
  const toolbarColumns = await board.locator('.prompts-toolbar').evaluate(node => getComputedStyle(node).gridTemplateColumns.split(' ').filter(Boolean).length);
  expect(toolbarColumns).toBe(5);
  await expect(board.getByRole('button', { name: /Repo/ })).toBeVisible();
  await expect(board.locator('.prompts-preview')).toContainText('Write a follow-up about the launch.');
  await expect(board.locator('.prompts-preview')).toContainText('Source control:');
  await board.getByRole('button', { name: /Repo/ }).click();
  const sheet = page.getByRole('dialog', { name: 'Project' });
  await expect(sheet).toBeVisible();
  await expect(sheet.getByRole('heading', { name: 'Project' })).toBeVisible();
  await expect(sheet.getByRole('heading', { name: 'Repo' })).toHaveCount(0);
  await expect(sheet.getByRole('tab', { name: /Repo/ })).toHaveAttribute('aria-selected', 'true');
  await expect(sheet.getByRole('tab', { name: /Repo/ }).locator('svg')).toBeVisible();
  await expect(sheet.getByRole('radio', { name: 'GitHub' })).toHaveAttribute('aria-checked', 'true');
  await sheet.getByRole('tab', { name: /^UI\b/ }).click();
  await expect(sheet).toBeVisible();
  await expect(sheet.getByRole('tab', { name: /^UI\b/ })).toHaveAttribute('aria-selected', 'true');
  await expect(sheet.locator('.prompts-theme-sample')).toHaveCount(14);
  await expect(sheet.getByRole('option', { name: 'Brutalist' })).toBeVisible();
  await sheet.getByRole('button', { name: 'Done' }).click();
  await expect(sheet).toHaveCount(0);

  await expect(board.locator('.prompts-toolbar .prompts-chip strong')).toHaveText(['Repo', 'Env', 'UI', 'Data', 'Persona', 'QA', 'Logs', 'Integrations', 'Artifacts', 'Ship']);
  await expect(board.getByRole('button', { name: /^DNS\b/ })).toHaveCount(0);
  const dock = board.getByRole('toolbar', { name: 'Prompt tools' });
  await expect(dock.getByRole('button', { name: 'Launch' })).toBeVisible();
  await expect(dock.getByRole('button', { name: 'Optimize' })).toBeVisible();
  await expect(dock.getByRole('button', { name: 'Launch' }).locator('svg')).toBeVisible();
  await expect(dock.getByRole('button', { name: 'Optimize' }).locator('svg')).toBeVisible();
  await expect(dock.getByLabel('Optimize model')).toBeVisible();
  await expect(dock.getByRole('button', { name: 'Connect AI in Settings' })).toBeVisible();
  await expect(dock.getByLabel('Context URL')).toHaveCount(0);
  await expect(dock.getByRole('button', { name: 'Add URL' }).locator('svg')).toBeVisible();
  await expect(dock.getByRole('button', { name: 'Add files or folder' }).locator('svg')).toBeVisible();
  await expect(dock.locator('.prompts-split')).toHaveCount(2);
  await expect(dock.locator('.prompts-split-count')).toHaveCount(0);
  page.once('dialog', async dialog => {
    expect(dialog.type()).toBe('prompt');
    expect(dialog.message()).toBe('URL');
    await dialog.accept('https://example.com/spec');
  });
  await dock.getByRole('button', { name: 'Add URL' }).click();
  await expect(dock.getByLabel('1 URL')).toHaveText('1');
  await dock.getByRole('button', { name: 'Add files or folder' }).click();
  const [fileChooser] = await Promise.all([
    page.waitForEvent('filechooser'),
    dock.getByRole('button', { name: 'Choose files' }).click(),
  ]);
  await fileChooser.setFiles({ name: 'notes.txt', mimeType: 'text/plain', buffer: Buffer.from('notes') });
  await expect(dock.getByLabel('1 file')).toHaveText('1');
  await expect(board.locator('.prompts-fill').getByRole('button', { name: 'Copy' })).toBeVisible();
  await expect(board.locator('.prompts-actions').getByRole('button', { name: 'Copy' })).toHaveCount(0);

  await board.getByRole('button', { name: 'Copy' }).first().click();
  await expect(board.getByRole('button', { name: 'Copied' }).first()).toBeVisible();
  const copies = await page.evaluate(() => (window as unknown as { copies: string[] }).copies);
  expect(copies[0]).toContain('Write a follow-up about the launch.');
  const history = await page.evaluate(() => JSON.parse(localStorage.getItem('dear.clipboard') ?? '{}') as { items?: { text: string }[] });
  expect(history.items?.[0]?.text).toContain('Write a follow-up about the launch.');
});

test('a new prompt is saved as a note in the Prompts folder', async ({ page }) => {
  await openPrompts(page);
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'Prompts', exact: true }).click();
  const board = page.locator('.prompts');
  await board.getByRole('button', { name: 'New prompt' }).click();
  await expect(board.getByLabel('Prompt title')).toHaveValue('Untitled prompt');
  await board.getByLabel('Prompt title').fill('Standup');
  await board.getByRole('button', { name: 'Show source' }).click();
  await board.locator('.prompts-body textarea').fill('Yesterday and today.');
  await board.getByRole('button', { name: 'Save prompt' }).click();
  await expect.poll(async () => page.evaluate(() => {
    const saved = (window as unknown as { saved?: { fields: { path: { value: string }; body: { value: string } } }[] }).saved ?? [];
    return saved.at(-1)?.fields.path.value;
  })).toBe('Prompts/Standup.md');
  const body = await page.evaluate(() => (window as unknown as { saved: { fields: { body: { value: string } } }[] }).saved.at(-1)!.fields.body.value);
  expect(body).toBe('# Standup\n\nYesterday and today.\n');
});

test('naming Untitled creates the first prompt', async ({ page }) => {
  await openPrompts(page, [idea]);
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'Prompts', exact: true }).click();
  const board = page.locator('.prompts');
  await expect(board.locator('.prompts-tab')).toHaveCount(0);
  const title = board.getByLabel('Prompt title');
  await expect(title).toBeEnabled();
  await expect(title).toHaveValue('Untitled prompt');
  await title.fill('Standup');
  await title.blur();
  await expect(board.locator('.prompts-tab')).toHaveCount(1);
  await expect(board.getByRole('tab', { name: 'Standup' })).toBeVisible();
  await expect.poll(async () => page.evaluate(() => {
    const saved = (window as unknown as { saved?: { recordType?: string; fields?: { path?: { value: string } } }[] }).saved ?? [];
    return saved.filter(record => record.recordType === 'Note').at(-1)?.fields?.path?.value;
  })).toBe('Prompts/Standup.md');
});

test('a settings pill opens the Project dialog on that tab', async ({ page }) => {
  await openPrompts(page);
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'Prompts', exact: true }).click();
  const board = page.locator('.prompts');
  await board.getByRole('button', { name: /Repo/ }).click();
  const sheet = page.getByRole('dialog', { name: 'Project' });
  await expect(sheet).toBeVisible();
  await expect(sheet.getByRole('heading', { name: 'Project' })).toBeVisible();
  for (const label of ['Repo', 'Env', 'UI', 'Data', 'Persona', 'QA', 'Logs', 'Integrations', 'Artifacts', 'Ship']) {
    const tab = sheet.getByRole('tab', { name: new RegExp(`^${label}\\b`) });
    await expect(tab).toBeVisible();
    await expect(tab.locator('svg')).toBeVisible();
    await tab.click();
    await expect(sheet).toBeVisible();
    await expect(tab).toHaveAttribute('aria-selected', 'true');
    await expect(sheet.getByRole('heading', { name: label, exact: true })).toHaveCount(0);
  }
  await sheet.getByRole('tab', { name: /^UI\b/ }).click();
  await expect(sheet.locator('.prompts-theme-sample')).toHaveCount(14);
  const sample = sheet.locator('.prompts-theme-sample').first();
  await expect(sample).toHaveCSS('min-height', '184px');
  await expect(sample.locator('.prompts-theme-heading')).toHaveText('Brutalist');
  await expect(sample.locator('.prompts-theme-desc')).toContainText('raw, honest, high-contrast UI');
  await expect(sheet.getByRole('option', { name: 'Windows 98' })).toHaveCount(0);
  await expect(sheet.getByRole('option', { name: 'Lo-Fi' })).toHaveCount(0);
  await expect(sheet.getByRole('option', { name: 'Neo-Nostalgia' })).toHaveCount(0);
  await expect(sheet.locator('.prompts-theme-name')).toHaveCount(0);
  await expect(sheet.locator('.prompts-theme-desc')).toHaveCount(14);
  for (const desc of await sheet.locator('.prompts-theme-desc').all()) {
    await expect(desc).not.toHaveText('');
  }
  const sampleBox = await sample.boundingBox();
  expect(sampleBox?.height ?? 0).toBeGreaterThanOrEqual(184);
  const secondBox = await sheet.locator('.prompts-theme-sample').nth(1).boundingBox();
  expect(Math.abs((secondBox?.y ?? 0) - (sampleBox?.y ?? 0))).toBeLessThan(2);
  expect(secondBox?.x ?? 0).toBeGreaterThan((sampleBox?.x ?? 0) + 40);
  const lastSample = sheet.locator('.prompts-theme-sample').last();
  const density = sheet.getByRole('radiogroup', { name: 'Density' });
  await density.scrollIntoViewIfNeeded();
  await expect(density).toBeVisible();
  const layout = await sheet.evaluate(node => {
    const samples = [...node.querySelectorAll('.prompts-theme-sample')].map(sample => sample.getBoundingClientRect());
    const last = samples.reduce((lowest, box) => box.bottom > lowest.bottom ? box : lowest);
    const densityBox = node.querySelector('[aria-label="Density"]')?.getBoundingClientRect();
    const surfaces = [...node.querySelectorAll('[aria-label="Surfaces"] .prompts-choice')].map(button => button.getBoundingClientRect());
    const language = [...node.querySelectorAll('[aria-label="Language"] .prompts-choice')].map(button => button.getBoundingClientRect());
    const helper = [...node.querySelectorAll('.prompts-muted')].find(item => item.textContent?.includes('Pick externalized strings now'));
    const languageField = helper?.closest('.prompts-field')?.getBoundingClientRect();
    const body = node.querySelector('.prompts-project-body')?.getBoundingClientRect();
    const helperBox = helper?.getBoundingClientRect();
    return {
      lastBottom: last.bottom,
      densityTop: densityBox?.top ?? 0,
      surfacesSameRow: surfaces.length === 5 && surfaces.every(box => Math.abs(box.y - surfaces[0].y) < 2),
      languageSameRow: language.length === 2 && Math.abs(language[0].y - language[1].y) < 2,
      languageWide: language.every(box => box.width >= 140),
      helperSpans: !!helperBox && !!languageField && !!body && Math.abs(helperBox.width - languageField.width) < 4 && helperBox.width > body.width * 0.7,
    };
  });
  expect(layout.densityTop).toBeGreaterThanOrEqual(layout.lastBottom - 1);
  expect(layout.surfacesSameRow).toBe(true);
  expect(layout.languageSameRow).toBe(true);
  expect(layout.languageWide).toBe(true);
  expect(layout.helperSpans).toBe(true);
  await lastSample.scrollIntoViewIfNeeded();
  await expect(sheet.locator('.prompts-project-body')).toHaveCSS('overflow-y', 'auto');
  await sheet.getByRole('tab', { name: /^Ship\b/ }).click();
  await expect(sheet.getByRole('radio', { name: 'Local' })).toBeVisible();
  await expect(sheet.getByText('Custom domains apply when Ship is Vercel or AWS. Pick one of those targets to set DNS here.')).toBeVisible();
  await sheet.getByRole('button', { name: 'Done' }).click();
  await expect(sheet).toHaveCount(0);
});

test('every choice in the Project dialog is one full-width button group', async ({ page }) => {
  await openPrompts(page);
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'Prompts', exact: true }).click();
  const board = page.locator('.prompts');
  await expect(board.locator('.prompts-preview')).toContainText('Add a GitHub Actions workflow');
  await board.getByRole('button', { name: /Repo/ }).click();
  const sheet = page.getByRole('dialog', { name: 'Project' });
  const openTab = (name: string) => sheet.getByRole('tab', { name: new RegExp(`^${name}\\b`) }).click();
  const group = (name: string) => sheet.getByLabel(name, { exact: true });
  const pick = (name: string, option: string) => group(name).getByText(option, { exact: true }).click();
  // Groups narrower than their section, or with a button that leaves the group, cuts its label, or wraps it.
  const misfits = () => sheet.evaluate(node => [...node.querySelectorAll('.prompts-button-group')].filter(item => {
    const box = item.getBoundingClientRect();
    const section = item.closest('.prompts-group')!.getBoundingClientRect();
    const buttons = [...item.children] as HTMLElement[];
    return Math.abs(box.width - section.width) > 1 || buttons.some(button => button.scrollWidth > button.clientWidth + 1
      || button.getBoundingClientRect().right > box.right + 1 || button.offsetHeight !== buttons[0].offsetHeight);
  }).map(item => item.getAttribute('aria-label')));
  const rowSizes = (name: string) => group(name).evaluate(node => {
    const rows = new Map<number, number>();
    for (const button of node.children) {
      const top = Math.round(button.getBoundingClientRect().top);
      rows.set(top, (rows.get(top) ?? 0) + 1);
    }
    return [...rows.values()];
  });
  const checkTab = async () => {
    expect(await sheet.locator('.prompts-button-group').count()).toBeGreaterThan(0);
    await expect(sheet.locator('select, input[type="checkbox"]')).toHaveCount(0);
    expect(await misfits()).toEqual([]);
  };

  await pick('CI pipeline', 'Off');
  await expect(group('CI pipeline').getByRole('radio', { name: 'Off' })).toHaveAttribute('aria-checked', 'true');
  await checkTab();

  await openTab('Persona');
  await pick('Sign-in providers', 'Local');
  await expect(group('Default for new sign-ups')).toHaveCount(0);
  await pick('Common personas', 'Owner');
  await pick('Common personas', 'Admin');
  await expect(group('Default for new sign-ups').getByRole('radio')).toHaveText(['Owner', 'Admin']);
  await pick('Default for new sign-ups', 'Admin');
  await checkTab();
  const personas = await rowSizes('Common personas');
  expect(personas.length).toBeGreaterThan(1);
  expect(new Set(personas.slice(0, -1)).size).toBe(1);

  await openTab('UI');
  await pick('Surfaces', 'CLI');
  await expect(group('Surfaces').locator('[aria-checked="true"]')).toHaveText(['Web', 'CLI']);
  await pick('Surfaces', 'API only');
  await expect(group('Surfaces').locator('[aria-checked="true"]')).toHaveText(['API only']);
  await pick('Surfaces', 'Web');
  await expect(group('Surfaces').locator('[aria-checked="true"]')).toHaveText(['Web']);

  await openTab('Logs');
  for (const name of ['Syslog', 'REST API', 'Database']) await pick('Destinations', name);
  await checkTab();
  for (const name of ['UI', 'Data', 'QA', 'Integrations', 'Artifacts']) {
    await openTab(name);
    await checkTab();
  }
  await openTab('Ship');
  for (const target of ['Vercel', 'App Store', 'Systemd', 'Container', 'AWS']) {
    await pick('Target', target);
    await checkTab();
  }
  await pick('Region', 'us-west-2 Oregon');
  await page.setViewportSize({ width: 390, height: 844 });
  await expect.poll(misfits).toEqual([]);
  await page.setViewportSize({ width: 1400, height: 900 });

  await sheet.getByRole('button', { name: 'Done' }).click();
  await expect(board.locator('.prompts-preview')).not.toContainText('Add a GitHub Actions workflow');
  await expect(board.locator('.prompts-preview')).toContainText('us-west-2');
});
