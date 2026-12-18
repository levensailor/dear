import manifest from '../../shared/demo-library/library.json' with { type: 'json' };
import { noteFromFields, type Note } from './library.ts';

const bodies = import.meta.glob<string>('../../shared/demo-library/**/*.md', { query: '?raw', import: 'default', eager: true });

/** The sample library shown before sign-in, the same notes the Mac and iPhone demo mode opens. */
export const demoNotes: Note[] = manifest.notes.map(entry => {
  const body = bodies[`../../shared/demo-library/${entry.path}`];
  if (body === undefined) throw new Error(`Missing demo note ${entry.path}`);
  return noteFromFields(entry.id, entry.path, body, Date.parse(entry.modified), entry.pinned);
});
