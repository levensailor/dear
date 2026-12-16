import assert from 'node:assert/strict';
import test from 'node:test';
import { parseGitHubRepo, parseGitLabProject, projectsToAdd, projectsToRemove, repoNoteBody, repoNoteID } from '../src/hostProjects.ts';
import { noteFromFields, repoFromNote } from '../src/library.ts';

test('a GitLab project uses the same fields the Mac list reads', () => {
  const project = parseGitLabProject({
    id: 7,
    name: 'Display',
    path: 'widget',
    path_with_namespace: 'acme/widget',
    web_url: 'https://gitlab.com/acme/widget',
    description: 'A second project',
    visibility: 'private',
    namespace: { name: 'Acme', path: 'acme', kind: 'group' },
    permissions: { group_access: { access_level: 30 } },
    star_count: 3,
    forks_count: 1,
    open_issues_count: 4,
    created_at: '2026-01-02T00:00:00.000Z',
  });
  assert.ok(project);
  assert.equal(project.fullName, 'acme/widget');
  assert.equal(project.name, 'widget');
  assert.equal(project.namespace, 'Acme');
  assert.equal(project.role, 'Developer');
  assert.equal(project.stars, 3);
  assert.equal(project.created, '2026-01-02T00:00:00Z');
  const note = repoFromNote('widget', repoNoteBody(project));
  assert.equal(note.fullName, 'acme/widget');
  assert.equal(note.namespace, 'Acme');
  assert.equal(note.role, 'Developer');
  assert.equal(note.detail, 'A second project');
  assert.equal(note.issues, 4);
});

test('a GitHub repository uses the Mac list fields', () => {
  const repo = parseGitHubRepo({
    id: 4,
    name: 'ciscoaxl',
    full_name: 'octocat/ciscoaxl',
    html_url: 'https://github.com/octocat/ciscoaxl',
    description: 'Private SDK',
    private: true,
    language: 'Python',
    stargazers_count: 2,
    forks_count: 1,
    homepage: ' https://example.com ',
  });
  assert.equal(repo?.fullName, 'octocat/ciscoaxl');
  assert.equal(repo?.visibility, 'private');
  assert.equal(repo?.homepage, 'https://example.com');
  assert.equal(repo?.language, 'Python');
});

test('projects that already have a note, including in the Trash, are not added again', () => {
  const kept = noteFromFields('A', 'GitLab/dialops.md', repoNoteBody({
    id: '1', name: 'dialops', fullName: 'group/dialops', url: 'https://gitlab.com/group/dialops', detail: '',
    host: 'gitlab', stars: 0, forks: 0, visibility: 'private', homepage: '', namespace: 'Group', role: 'Owner',
    issues: 0, mergeRequests: 0, pipeline: '', created: '',
  }), 1, false);
  const trashed = noteFromFields('B', '_Trash/widget.md', repoNoteBody({
    id: '2', name: 'widget', fullName: 'acme/widget', url: 'https://gitlab.com/acme/widget', detail: '',
    host: 'gitlab', stars: 0, forks: 0, visibility: 'private', homepage: '', namespace: 'Acme', role: '',
    issues: 0, mergeRequests: 0, pipeline: '', created: '',
  }), 1, false);
  const shell = noteFromFields('C', 'GitLab/pending.md', '', 1, false);
  shell.partial = true;
  shell.body = '';
  shell.title = 'pending';
  const fresh = {
    id: '3', name: 'fresh', fullName: 'acme/fresh', url: 'https://gitlab.com/acme/fresh', detail: '',
    host: 'gitlab' as const, stars: 0, forks: 0, visibility: 'private', homepage: '', namespace: 'Acme', role: '',
    issues: 0, mergeRequests: 0, pipeline: '', created: '',
  };
  const added = projectsToAdd([kept, trashed, shell], [
    { ...fresh, id: '1', name: 'dialops', fullName: 'group/dialops' },
    { ...fresh, id: '2', name: 'widget', fullName: 'acme/widget' },
    { ...fresh, id: '9', name: 'pending', fullName: 'acme/pending' },
    fresh,
  ]);
  assert.deepEqual(added.map(project => project.fullName), ['acme/fresh']);
});

test('a project missing from a completed GitLab list is removed, and an empty list removes nothing', () => {
  const kept = noteFromFields('A', 'GitLab/dialops.md', repoNoteBody({
    id: '1', name: 'dialops', fullName: 'group/dialops', url: 'https://gitlab.com/group/dialops', detail: '',
    host: 'gitlab', stars: 0, forks: 0, visibility: 'private', homepage: '', namespace: 'Group', role: 'Owner',
    issues: 0, mergeRequests: 0, pipeline: '', created: '',
  }), 1, false);
  const gone = noteFromFields('B', 'GitLab/sensor.md', repoNoteBody({
    id: '2', name: 'sensor', fullName: 'customer-iot-projects/sensor', url: 'https://gitlab.com/customer-iot-projects/sensor', detail: '',
    host: 'gitlab', stars: 0, forks: 0, visibility: 'private', homepage: '', namespace: 'Customer IoT Projects', role: '',
    issues: 0, mergeRequests: 0, pipeline: '', created: '',
  }), 1, false);
  const live = repoFromNote(kept.title, kept.body);
  const remote = [{
    id: '1', name: 'dialops', fullName: live.fullName, url: live.url, detail: '',
    host: 'gitlab' as const, stars: 0, forks: 0, visibility: 'private', homepage: '', namespace: 'Group', role: 'Owner',
    issues: 0, mergeRequests: 0, pipeline: '', created: '',
  }];
  assert.deepEqual(projectsToRemove([kept, gone], remote, 'https://gitlab.com').map(note => note.id), ['B']);
  assert.deepEqual(projectsToRemove([kept, gone], remote, 'https://gitlab.example.com'), []);
  assert.deepEqual(projectsToRemove([kept, gone], []), []);
});

test('every client uses the same note id for one repository', async () => {
  const lifeos = await repoNoteID('github', 'Levensailor/LifeOS');
  assert.equal(lifeos, 'AC9B87DD-B3E2-5507-B12A-F3C43D08B91A');
  assert.equal(lifeos, await repoNoteID('github', 'levensailor/lifeos'));
  assert.notEqual(lifeos, await repoNoteID('gitlab', 'levensailor/lifeos', 'https://gitlab.com'));
  assert.equal(await repoNoteID('gitlab', 'acme/widget', 'https://gitlab.com/'), await repoNoteID('gitlab', 'acme/widget', 'https://gitlab.com'));
});
