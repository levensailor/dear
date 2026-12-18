import { StrictMode, type CSSProperties } from 'react';
import { createRoot } from 'react-dom/client';
import { colors, defaults, readCachedAppearance, resolveTheme } from './appearance.ts';
import { cloudSessionStore } from './cloud.ts';
import { folderIconSpec } from './folderIcons.ts';
import { addsOnWeb, integrationCatalog, type CatalogEntry, type Platform } from './integrations.ts';
import { integrationSummaries } from './welcome.ts';
import './style.css';

const containerID = import.meta.env.VITE_CLOUDKIT_CONTAINER || 'iCloud.com.levensailor.dear';
const platforms: Platform[] = ['Mac', 'iPhone', 'Web'];

/** Anyone can browse. A saved iCloud session only changes the wording; adding still happens in the signed-in app. */
function hasSession(): boolean {
  try { return !!cloudSessionStore().getToken(containerID); } catch { return false; }
}

function Icon({ id }: { id: string }) {
  const spec = folderIconSpec(id);
  const filled = spec.fill === true;
  return <svg className="market-icon" aria-hidden="true" viewBox={spec.viewBox ?? '0 0 24 24'} fill={filled ? 'currentColor' : 'none'} stroke={filled ? 'none' : 'currentColor'} strokeWidth={filled ? 0 : 1.75} strokeLinecap="round" strokeLinejoin="round">
    {spec.paths.map((d, i) => <path key={i} d={d} />)}
  </svg>;
}

function Tile({ entry, session }: { entry: CatalogEntry; session: boolean }) {
  const native = entry.platforms.includes('iPhone') ? 'the Mac or iPhone app' : 'the Mac app';
  return <li className="market-tile">
    <div className="market-tile-head">
      <Icon id={entry.icon} />
      <h2>{entry.name}</h2>
    </div>
    <p className="market-tagline">{entry.tagline}</p>
    <details className="market-details">
      <summary>Details</summary>
      <p>{integrationSummaries[entry.id]}</p>
    </details>
    <ul className="market-platforms" aria-label={`${entry.name} works on`}>
      {platforms.map(platform => <li key={platform} className={entry.platforms.includes(platform) ? 'on' : undefined} aria-hidden={!entry.platforms.includes(platform)}>{platform}</li>)}
    </ul>
    {addsOnWeb(entry)
      ? <a className="market-add" href={`/?add=${entry.id}`}>{session ? `Add ${entry.name}` : `Sign in to add ${entry.name}`}</a>
      : <p className="market-native">Add it in {native}.</p>}
  </li>;
}

function Marketplace() {
  const dark = typeof matchMedia === 'function' && matchMedia('(prefers-color-scheme: dark)').matches;
  const theme = resolveTheme(readCachedAppearance() ?? defaults, dark);
  const style = { ...Object.fromEntries(colors.map(key => [`--dear-${key}`, theme[key]])), colorScheme: theme.isDark ? 'dark' : 'light' } as CSSProperties;
  const session = hasSession();
  return <main className="market" style={style} data-scheme={theme.isDark ? 'dark' : 'light'}>
    <header className="market-head">
      <a className="market-brand" href="/">DEAR</a>
      <a className="market-open" href="/">{session ? 'Open your notes' : 'Sign in'}</a>
    </header>
    <section className="market-intro">
      <h1>Marketplace</h1>
      <p>Integrations bring boards, chores, bills, and repositories into your notes. Each one syncs through your own iCloud account, on the Mac, iPhone, and web.</p>
    </section>
    <ul className="market-grid" aria-label="Integrations">
      {integrationCatalog.map(entry => <Tile key={entry.id} entry={entry} session={session} />)}
    </ul>
  </main>;
}

createRoot(document.getElementById('root')!).render(<StrictMode><Marketplace /></StrictMode>);
