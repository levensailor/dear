import { expect, test } from '@playwright/test';

const repos = [
  { id: 1, name: 'notes', full_name: 'jeff/notes', html_url: 'https://github.com/jeff/notes', owner: { login: 'jeff', type: 'User' }, visibility: 'private' },
  { id: 2, name: 'site', full_name: 'jeff/site', html_url: 'https://github.com/jeff/site', owner: { login: 'jeff', type: 'User' }, visibility: 'public' },
  { id: 3, name: 'widget', full_name: 'acme/widget', html_url: 'https://github.com/acme/widget', owner: { login: 'acme', type: 'Organization' }, visibility: 'public' },
];

// Chosen on the Mac: "Add new repositories automatically" off, notes and site checked, widget left out.
const macChoice = {
  folders: {
    GitHub: {
      host: 'github', origin: '',
      ownership: { value: 'all', modified: 0 },
      includeForks: { value: true, modified: 0 },
      includeArchived: { value: true, modified: 0 },
      autoInclude: { value: false, modified: 1000 },
      repos: { '1': { on: true, modified: 1000 }, '2': { on: true, modified: 1000 }, '3': { on: false, modified: 1000 } },
    },
  },
};

test('a GitHub folder adds notes only for the repositories chosen on the Mac, and the web can choose more', async ({ page }) => {
  await page.route('https://api.github.com/**', route => {
    const url = route.request().url();
    if (url.includes('/user/repos')) return route.fulfill({ contentType: 'application/json', body: JSON.stringify(repos) });
    if (url.endsWith('/user')) return route.fulfill({ contentType: 'application/json', body: JSON.stringify({ login: 'jeff' }) });
    return route.fulfill({ status: 404, body: '' });
  });
  await page.route('https://cdn.apple-cloudkit.com/**', route => route.fulfill({ contentType: 'text/javascript', body: `
    window.savedNotes = [];
    window.selection = ${JSON.stringify(JSON.stringify(macChoice))};
    const appearance = { recordName: 'Dear-Appearance-v1', recordChangeTag: 'a1', fields: { payload: { value:
      JSON.stringify({ themeID: 'system', customThemes: [], fontName: 'System', fontSize: 16, lineSpacing: 5, folderIcons: {}, integrationFolders: ['GitHub'] }) } } };
    const tokens = { recordName: 'Dear-Host-Tokens-v1', recordChangeTag: 'k1', fields: { payload: { value:
      JSON.stringify({ github: { token: 'ghp_from_icloud', modified: 5000 } }) } } };
    const note = { recordName: 'HELLO', recordType: 'Note', recordChangeTag: 't1', fields: { path: { value: 'Hello.md' }, modified: { value: 2000 }, body: { value: '# Hello\\n' } } };
    let selectionTag = 1;
    const container = {
      async setUpAuth() { return { user: { recordName: 'fixture' } }; },
      whenUserSignsIn: () => new Promise(() => {}),
      whenUserSignsOut: () => new Promise(() => {}),
      privateCloudDatabase: {
        async fetchRecords(id) {
          if (id === 'Dear-Appearance-v1') return { records: [appearance] };
          if (id === 'Dear-Host-Tokens-v1') return { records: [tokens] };
          if (id === 'Dear-Repo-Selection-v1') return { records: [{ recordName: id, recordChangeTag: 'r' + selectionTag, fields: { payload: { value: window.selection } } }] };
          return { records: [].concat(id).map(name => ({ recordName: name, serverErrorCode: 'NOT_FOUND' })) };
        },
        async saveRecords(input) {
          const records = [].concat(input);
          for (const record of records) {
            if (record.recordType === 'Note') window.savedNotes.push(record.fields.path.value);
            if (record.recordName === 'Dear-Repo-Selection-v1') { window.selection = record.fields.payload.value; selectionTag++; }
          }
          return { records: records.map(record => ({ ...record, recordChangeTag: 'saved' })) };
        },
        async fetchRecordZoneChanges() { return { zones: [{ syncToken: 's1', records: [note] }] }; },
      },
    };
    window.CloudKit = { configure() {}, getDefaultContainer: () => container };
  ` }));
  await page.goto('/');
  await page.getByRole('navigation', { name: 'Note collections' }).getByRole('button', { name: 'GitHub', exact: true }).click();
  const githubNotes = () => page.evaluate(() => ((window as unknown as { savedNotes: string[] }).savedNotes).filter(path => path.startsWith('GitHub/')).sort());
  await expect.poll(githubNotes).toEqual(['GitHub/notes.md', 'GitHub/site.md']);
  await page.waitForTimeout(1500);
  expect(await githubNotes()).toEqual(['GitHub/notes.md', 'GitHub/site.md']);

  await page.getByRole('button', { name: 'Choose Repositories and Options…' }).click();
  const dialog = page.getByRole('dialog', { name: 'Choose repositories' });
  await expect(dialog.getByText('2 of 3 chosen')).toBeVisible();
  await expect(dialog.getByRole('checkbox', { name: 'Add new repositories automatically' })).not.toBeChecked();
  await dialog.getByRole('radio', { name: 'Team and group' }).check();
  await expect(dialog.getByText('0 of 1 chosen')).toBeVisible();
  await dialog.getByRole('radio', { name: 'All' }).check();
  await dialog.getByRole('checkbox', { name: /widget/ }).check();
  await expect(dialog.getByText('3 of 3 chosen')).toBeVisible();
  await dialog.getByRole('button', { name: 'Save' }).click();
  await expect(dialog).toHaveCount(0);

  const shared = JSON.parse(await page.evaluate(() => (window as unknown as { selection: string }).selection)) as typeof macChoice;
  expect(shared.folders.GitHub.repos['3'].on).toBe(true);
  expect(shared.folders.GitHub.repos['3'].modified).toBeGreaterThan(1000);
  expect(shared.folders.GitHub.repos['1']).toEqual({ on: true, modified: 1000 });
  expect(shared.folders.GitHub.autoInclude).toEqual({ value: false, modified: 1000 });
  await expect.poll(githubNotes).toEqual(['GitHub/notes.md', 'GitHub/site.md', 'GitHub/widget.md']);
});
