import { folderIconSpec } from './folderIcons.ts';
import type { Note } from './library.ts';
import { recipePhotoTarget, recipesIcon } from './recipes.ts';

type Props = {
  notes: Note[];
  canEdit: boolean;
  onOpen: (note: Note) => void;
  onCreate: () => void;
  onImport: () => void;
  onDelete: (note: Note) => void;
};

/** Pictures the browser can show. Photos the Mac or iPhone stored as attachments show the placeholder here. */
function cardPhoto(note: Note): string | undefined {
  const target = recipePhotoTarget(note.body);
  return target && /^(?:data:image\/|https?:\/\/)/i.test(target) ? target : undefined;
}

function Placeholder() {
  const spec = folderIconSpec(recipesIcon);
  return <div className="recipe-placeholder">
    <svg aria-hidden="true" viewBox={spec.viewBox ?? '0 0 24 24'} fill="none" stroke="currentColor" strokeWidth={1.75} strokeLinecap="round" strokeLinejoin="round">
      {spec.paths.map((d, i) => <path key={i} d={d} />)}
    </svg>
  </div>;
}

/** Recipes as photo cards. Opening a card shows the recipe note; the Mac and iPhone RecipesBoard match this grid. */
export function RecipesView({ notes, canEdit, onOpen, onCreate, onImport, onDelete }: Props) {
  return <section className="recipes" aria-label="Recipes">
    <header className="recipes-head">
      <h2>Recipes</h2>
      <div className="recipes-actions">
        <button type="button" className="btn-ghost" onClick={onImport} disabled={!canEdit}>Import from Paprika</button>
        <button type="button" className="btn-primary-soft" onClick={onCreate} disabled={!canEdit}>New recipe</button>
      </div>
    </header>
    {notes.length === 0
      ? <p className="recipes-empty">No recipes yet. Add one with New recipe, or bring a Paprika export (.paprikarecipes) in with Import from Paprika.</p>
      : <ul className="recipes-grid">
        {notes.map(note => {
          const photo = cardPhoto(note);
          return <li key={note.id} className="recipe-card">
            <button type="button" className="recipe-open" onClick={() => onOpen(note)}>
              {photo ? <img className="recipe-photo" src={photo} alt="" loading="lazy" /> : <Placeholder />}
              <span className="recipe-title">{note.title}</span>
            </button>
            {canEdit && <button type="button" className="recipe-trash" aria-label={`Move ${note.title} to the Trash`} title="Move to Trash" onClick={() => onDelete(note)}>×</button>}
          </li>;
        })}
      </ul>}
  </section>;
}
