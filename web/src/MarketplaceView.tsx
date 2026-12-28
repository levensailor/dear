import { folderIconSpec } from './folderIcons.ts';
import { addsOnWeb, allowsMultiple, integrationCatalog, unavailableHere, type IntegrationID } from './integrations.ts';

function Mark({ iconID }: { iconID: string }) {
  const spec = folderIconSpec(iconID);
  const filled = spec.fill === true;
  return <svg className="library-icon" data-icon={iconID} aria-hidden="true" viewBox={spec.viewBox ?? '0 0 24 24'} fill={filled ? 'currentColor' : 'none'} stroke={filled ? 'none' : 'currentColor'} strokeWidth={filled ? 0 : 1.75} strokeLinecap="round" strokeLinejoin="round">
    {spec.paths.map((d, i) => <path key={i} d={d} />)}
  </svg>;
}

export function MarketplaceView({ added, onAdd, onOpen }: {
  added: (id: IntegrationID) => boolean;
  onAdd: (id: IntegrationID) => void;
  onOpen: (id: IntegrationID) => void;
}) {
  return (
    <section className="marketplace-board" aria-labelledby="marketplace-title">
      <h1 id="marketplace-title">Marketplace</h1>
      <p className="marketplace-lead">Integrations bring boards, chores, bills, and repositories into your notes. Each one syncs through your own iCloud account, on the Mac, iPhone, and web.</p>
      <div className="marketplace-grid">
        {integrationCatalog.map(entry => {
          const here = addsOnWeb(entry);
          const present = added(entry.id);
          return (
            <article className="marketplace-tile" key={entry.id}>
              <header>
                <Mark iconID={entry.icon} />
                <h2>{entry.name}</h2>
              </header>
              <p>{entry.tagline}</p>
              <ul className="marketplace-platforms">
                {(['Mac', 'iPhone', 'Web'] as const).map(platform => (
                  <li key={platform} className={entry.platforms.includes(platform) ? undefined : 'off'}>{platform}</li>
                ))}
              </ul>
              {!here ? <p className="marketplace-unavailable">{unavailableHere(entry)}</p>
                : present && !allowsMultiple(entry.id)
                  ? <button type="button" className="btn-ghost" onClick={() => onOpen(entry.id)}>Open {entry.name}</button>
                  : <button type="button" className="btn-primary-soft" onClick={() => onAdd(entry.id)}>{present ? 'Add Another' : `Add ${entry.name}`}</button>}
            </article>
          );
        })}
      </div>
    </section>
  );
}
