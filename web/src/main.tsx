import { memo, startTransition, useEffect, useMemo, useRef, useState, type CSSProperties, type DragEvent, type FormEvent, type KeyboardEvent as ReactKeyboardEvent, type MouseEvent as ReactMouseEvent, type PointerEvent as ReactPointerEvent } from 'react';
import { createRoot } from 'react-dom/client';
import { clearLegacyCloudCookie, cloudSessionFromMessage, connectCloud, deleteCards, deleteNote, duplicateRepoIDs, emptySnapshot, enableRecordBatch, errorCode, fetchAppearance, fetchNoteBodies, fetchRecentNotes, forgetCloudSession, overlayNotes, refreshNotes, rememberCloudSession, saveAppearance, saveCards, saveConnections, saveNodes, saveNote, saveNoteCompanions, fetchNote, signInAttemptFinished, zoneReplacesSave, type CloudAppearance, type PrivateDatabase, type Snapshot } from './cloud.ts';
import { browserLibraryCache, libraryOwner } from './noteCache.ts';
import { adjustForContrast, caretInsideFence, pastedCodeMarkdown, themeSyntaxColors } from './code.ts';
import { cacheAppearance, chromeKeys, chromeStyle, colors, defaults, flatChrome, onColor, opacityScope, readCachedAppearance, resolveFlat, resolveTheme, sectionOpacity, type Appearance } from './appearance.ts';
import { AppearancePanel } from './AppearancePanel.tsx';
import { readGrammarEnabled, saveGrammarEnabled } from './grammar.ts';
import { SourceEditor } from './SourceEditor.tsx';
import { SemanticIndex, TransformersEmbedder, isSemanticEnabled, setSemanticEnabled, type SemanticMatch } from './semantic.ts';
import { folderIconSpec, resolveFolderIconID } from './folderIcons.ts';
import { RenderedEditor, type RenderedHandle } from './RenderedEditor.tsx';
import { continueList, formatMarkdown, indentList, type Format } from './format.ts';
import { fromSourceText, sourceText } from './frontMatter.ts';
import { parseBookmark } from './bookmarks.ts';
import { bookmarksMigrationDoneKey, importLegacyBookmarks, legacyBookmarkNotes, retiredBookmarksNoticeKey } from './bookmarkMigration.ts';
import { collectImport, collectPaprika, isPaprikaFile } from './importer.ts';
import { accountBody, accountFields, accountFileBase, accountRoots, billHistoryText, byRecent, conflictCopy, devProjectName, draggedNoteIDs, folderName, formatModified, generalTags, githubRoots, gitlabRoots, inView, isAccountsFolder, isDevFolder, isGithubFolder, isGitlabFolder, isIntegrationNote, isSkillsFolder, isTrashed, matchesNote, noteExcerpt, noteFileBase, noteFromFields, rangeIDs, repoFromNote, skillName, skillRoots, titleKey, trashPath, uniquePath, wikiPattern, withSkillIcon, withTitle, type AccountFields, type Note } from './library.ts';
import { clearClips, clipboardLimit, clipboardPermission, copyStoredClip, loadClips, readClipboard, rememberClip, removeClip, subscribeClipboard, type Clip } from './clipboard.ts';
import { syncClipboard } from './clipboardSync.ts';
import { extraWelcomeGuides, homeBubbles, integrationSummaries, isStockWelcome, isWelcomeNote, seedsWelcome, WELCOME_ID, type HomeBubble } from './welcome.ts';
import { WelcomeGuide, welcomeMarkdown } from './welcome.tsx';
import { DevBrowser, DevRows } from './dev.tsx';
import { GitLabRows, HostTokenForm, RepoBrowser, RepoCards } from './repo.tsx';
import { gitlabTokenOrigins, hasHostToken, normalizeOrigin, savedToken, subscribeHostTokens } from './hostTokens.ts';
import { browserDeps, isReadwiseFolder, isReadwiseRoot, mergeReadwiseBody, readReadwiseState, readwiseBody, readwiseDue, readwiseFileBase, readwiseFolder, readwiseIcon, readwiseNoteID, readwiseRoots, readwiseTitle, runReadwiseSync, stateForKey, tokenKey, writeReadwiseState, type ReadwiseBook } from './readwise.ts';
import { ReadwisePanel } from './ReadwisePanel.tsx';
import { syncHostTokens } from './hostTokenSync.ts';
import { syncAICredentials } from './aiCredentialSync.ts';
import { hasRaindropStamp, isRaindropFolder, isRaindropRoot, parseRaindrop, RaindropClient, raindropPollMs, raindropRoots } from './raindrop.ts';
import { freshState as freshRaindropState, syncRaindrop, type PendingDelete as RaindropPending, type SyncNote as RaindropSyncNote, type SyncState as RaindropSyncState } from './raindropSync.ts';
import { raindropToken, subscribeRaindropToken, syncRaindropToken } from './raindropToken.ts';
import { ImportBookmarksDialog, RaindropDeletes, RaindropTokenForm, RetiredBookmarksNotice } from './RaindropPanel.tsx';
import { chosenProjects, editedEntry, emptyEntry, encodeSelectionBook, needsAccount, readRepoSelection, saveRepoSelection, selectionFor, type SelectionBook, type SelectionDraft, type SelectionEntry } from './repoSelection.ts';
import { RepoChooser } from './RepoChooser.tsx';
import { bridgeSettings, connectGmail, normalizeBridge, pullBillHistory, pushScan, saveBridge, searchGmail, subscribeBridge, syncBridge, syncLabel, type BridgeSettings } from './statements.ts';
import { expandImageSpan, imageFiles, imagePasteWins, markdownForImageFiles, openImageMenu, shrunkPhotoMarkdown } from './pasteImage.ts';
import { hostAccount, listGitHubRepos, listGitLabProjects, projectsToAdd, projectsToRemove, repoFileBase, repoNoteBody, repoNoteID, type RemoteProject } from './hostProjects.ts';
import { houseBody, houseChores, houseEveryRange, houseFields, houseFileBase, houseRoots, isHouseFolder, todayISO, type HouseFields, type HouseUnit } from './house.ts';
import { HouseTiles } from './HouseTiles.tsx';
import { countdownBody, countdownFields, countdownFileBase, countdownFolderName, countdownIcon, countdownRoots, isCountdownFolder, type CountdownFields } from './countdown.ts';
import { CountdownIconPicker, CountdownView } from './CountdownView.tsx';
import { configBody, configFileBase, freshConfig, giftBody, giftsConfigID, giftsDisplayName, giftsRoots, isGiftsFolder, isGiftsRoot, readGift, wishListName, type GiftFields, type GiftsConfig } from './gifts.ts';
import { GiftsView } from './GiftsView.tsx';
import { billSchedule } from './bills.ts';
import { AccountTiles } from './AccountTiles.tsx';
import { createLinkToken, donePath, exchangePublicToken, hideBankAccount, loadPlaid, missingStreams, oauthPath, overlayPlaidHistory, pullSnapshot, savedLinkToken, withPlaidMonths, type PlaidSnapshot } from './plaid.ts';
import { TopTenTiles } from './TopTenTiles.tsx';
import { TopTenSocialPage } from './TopTenSocialPage.tsx';
import { isTopTenFolder, isTopTenRoot, topTenBody, topTenFileBase, topTenFolder, topTenMissing, topTenRoots, withTopTenEntries, withTopTenEntry } from './topten.ts';
import { SongsView } from './SongsView.tsx';
import { isSongsFolder, readSong, songBody, songRoots, type SongFields } from './songs.ts';
import { LightrView } from './LightrView.tsx';
import { designBody, emptyDesign, isLightrFolder, lightrRoots, type Design } from './lightr.ts';
import { PromptsView } from './PromptsView.tsx';
import { isPromptsFolder, isPromptsRoot, untitledPrompt } from './prompts.ts';
import { promptNoteBody, type PromptContext } from './promptProject.ts';
import { mergeConfig, type PromptConfig } from './promptCatalog.ts';
import { pushPromptConfig, pushPromptSecret, receivePromptRecords, savePromptConfig } from './promptStore.ts';
import { RecipesView } from './RecipesView.tsx';
import {
  blankRecipe, findPlaceholder, isRecipeStore, isRecipesFolder, isRecipesRoot, migrateRecipeMarkers, placeholderLookups, readPaprikaMarker, readRecipeStore,
  recipeImportAction, recipePhotoTarget, recipeSourceURL, recipeStoreBase, recipeStoreBody, recipeStoreID, recipesFolderName, recipesIcon, withoutPlaceholder,
  withPlaceholder, type PlaceholderSources, type RecipeStoreEntry,
} from './recipes.ts';
import { InspirationView } from './InspirationView.tsx';
import { boardBody as inspirationBody, inspirationBoards, inspirationNoteID, isInspirationFolder, inspirationRoots, mergeBoards, primaryInspirationNote, readBoard } from './inspiration.ts';
import { boardBody, boardNoteID, boardNoteIn, freshDoc, isBoardListing, isKanbanFolder, kanbanRoots, mergeDocs, parseBoard, placeCards, primaryBoardID, rehomeCards, selectionCards, selectionTitles, sortedLanes, sourceLink, type BoardDoc, type Lane } from './kanban/model.ts';
import { shareFilename, splitSecretSegments } from './shareSecrets.ts';
import { KanbanBoardView, KanbanMenu, type BoardChange } from './kanban/Board.tsx';
import { KanbanStore } from './kanban/store.ts';
import { freshDoc as freshMap, isMapListing, isMindMapFolder, mapBody, mapNoteID, mapNoteIn, mindMapRoots, parseMap, relabelMap, renameMap, seedNodes, defaultMapName } from './mindmap/model.ts';
import { closedMap, closedMapsIn, mapTabsIn, newMapName, newTabRank, planMindMapMerge, reopenedMap, reorderedTabs, rerankedMap, type MergeMap } from './mindmap/tabs.ts';
import { MindMapLinkStore, MindMapStore } from './mindmap/store.ts';
import { MindMapView } from './mindmap/MindMapView.tsx';
import { MindMapTabs } from './mindmap/MindMapTabs.tsx';
import { clearAddRequest, takeAddRequest, type IntegrationID } from './integrations.ts';
import { clearOpenRequest, findLinkedNote, takeOpenRequest } from './deepLink.ts';
import { defaultFolderSort, readFolderSorts, readSortDirection, saveFolderSorts, saveSortDirection, sortByDirection, sortIntegrationNotes, type FolderSort, type LinkDates, type SortDirection } from './integrationSort.ts';
import { SortMenu } from './SortMenu.tsx';
import { openShare, publishShare, skillScaffold, skillSlug } from './share.ts';
import { SkillBrowser, SkillRows } from './skills.tsx';
import { isSkillRootNote, skillCompanions, skillNotePath, skillTemplateFiles } from './skillFiles.ts';
import { installSkillFromURL, SkillInstallError } from './skillInstall.ts';
import { exportFileName, exportHTML } from './exportNote.ts';
import { findSecrets, maskSecrets, secretMask, secretTitles } from './secrets.ts';
import { describeImage, type ImageHints } from './describe.ts';
import { storeFromURL, unfurlProduct } from './unfurl.ts';
import { demoNotes } from './demo.ts';
import { appOrigin } from './origins.ts';
import { MarketplaceView } from './MarketplaceView.tsx';
import { Skeleton, SkulletProvider } from 'skullet/react';
import { TextMorph } from 'torph/react';
import 'skullet/styles.css';
import './tailwind.css';
import './style.css';

const apiToken = import.meta.env.VITE_CLOUDKIT_API_TOKEN?.trim();
const environment = import.meta.env.VITE_CLOUDKIT_ENVIRONMENT || 'development';
const containerID = import.meta.env.VITE_CLOUDKIT_CONTAINER || 'iCloud.com.levensailor.dear';
// Preview deployments must never connect to Production, even if given its build variables.
const cloudAvailable = !!apiToken && (environment !== 'production' || location.origin === appOrigin);
const sampleStart = new URLSearchParams(location.search).get('sample') === '1';
const mapRemovalMessage = 'The map and its branches move to the Trash on every device. Restore the map from the Trash to bring it back.';
const boardRemovalMessage = 'The board and its cards move to the Trash on every device. Restore the board from the Trash to bring it back.';
const sessionJar = (() => { try { return sessionStorage; } catch { return undefined; } })();
const localJar = (() => { try { return localStorage; } catch { return undefined; } })();
/** An integration picked in the marketplace, opened once this tab is signed in. */
const marketplaceAdd = takeAddRequest(location.search, sessionJar);
if (new URLSearchParams(location.search).has('add')) {
  const url = new URL(location.href);
  url.searchParams.delete('add');
  history.replaceState(history.state, '', url.pathname + url.search + url.hash);
}
/** The site's switch page links to `?import=1`, which opens the import dialog once this tab is signed in. */
const importStart = new URLSearchParams(location.search).has('import');
if (importStart) {
  const url = new URL(location.href);
  url.searchParams.delete('import');
  history.replaceState(history.state, '', url.pathname + url.search + url.hash);
}
/** A note from `?open=<id>`, opened once this tab is signed in and the note has loaded. */
const linkedNote = takeOpenRequest(location.search, sessionJar);
if (new URLSearchParams(location.search).has('open')) {
  const url = new URL(location.href);
  url.searchParams.delete('open');
  history.replaceState(history.state, '', url.pathname + url.search + url.hash);
}
const signInTagline = "A notes app you'll fawn over";
const appleMountID = 'apple-sign-in-button';
const sidebarPaneMin = 168;
const listPaneMin = 220;
const editorPaneMin = 320;
const defaultSidebarPane = 228;
const defaultListPane = 296;

function readPaneWidths() {
  try {
    const raw = JSON.parse(localStorage.getItem('dear.paneWidths') || '') as { sidebar?: unknown; list?: unknown };
    const sidebar = Number(raw.sidebar);
    const list = Number(raw.list);
    return {
      sidebar: Number.isFinite(sidebar) ? sidebar : defaultSidebarPane,
      list: Number.isFinite(list) ? list : defaultListPane,
    };
  } catch {
    return { sidebar: defaultSidebarPane, list: defaultListPane };
  }
}

function clampPane(value: number, min: number, max: number) {
  return Math.min(Math.max(value, min), Math.max(min, max));
}

function paneMax(shellWidth: number, listOpen: boolean, other: number, blood: boolean) {
  const inset = blood ? 0 : 20;
  const gaps = blood ? 0 : (listOpen ? 20 : 10);
  return shellWidth - inset - gaps - other - editorPaneMin;
}

const iconPaths = {
  all: 'M4 16l3-8h10l3 8v4H4z M4 16h5l1 2h4l1-2h5 M8 4h8',
  pinned: 'M9 3h6l-1 5 3 4v2H7v-2l3-4z M12 14v7',
  tasks: 'M21 12a9 9 0 1 1-18 0 9 9 0 0 1 18 0z M8 12l3 3 5-6',
  trash: 'M4 6h16 M9 6V3h6v3 M6 6l1 15h10l1-15 M10 10v7 M14 10v7',
  clipboard: 'M9 4h6a1 1 0 0 1 1 1v1h2a1 1 0 0 1 1 1v13a1 1 0 0 1-1 1H6a1 1 0 0 1-1-1V7a1 1 0 0 1 1-1h2V5a1 1 0 0 1 1-1z M9 4a3 3 0 0 1 6 0',
  folder: 'M3 6a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z',
  tag: 'M3 4h8l10 10-7 7L3 10z M7 8h.01',
  search: 'M11 4a7 7 0 1 0 0 14 7 7 0 0 0 0-14z M21 21l-4.35-4.35',
  plus: 'M12 5v14 M5 12h14',
  refresh: 'M21 12a9 9 0 1 1-2.64-6.36L21 8 M21 3v5h-5',
  render: 'M4 5h16a1 1 0 0 1 1 1v12a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1V6a1 1 0 0 1 1-1z M7 9h6 M7 13h10 M7 16h8',
  download: 'M12 3v12 M7 10l5 5 5-5 M5 20h14',
  link: 'M10 13a5 5 0 0 0 7.07 0l2.12-2.12a5 5 0 0 0-7.07-7.07L10.5 5.43 M14 11a5 5 0 0 0-7.07 0L4.81 13.1a5 5 0 0 0 7.07 7.07l1.6-1.6',
};

function LibraryIcon({ name, className = 'library-icon' }: { name: keyof typeof iconPaths; className?: string }) {
  return <svg className={className} aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.75" strokeLinecap="round" strokeLinejoin="round"><path d={iconPaths[name]} /></svg>;
}

function FolderIcon({ iconID, className = 'library-icon' }: { iconID: string; className?: string }) {
  const spec = folderIconSpec(iconID);
  const filled = spec.fill === true;
  return <svg className={className} data-icon={iconID} aria-hidden="true" viewBox={spec.viewBox ?? '0 0 24 24'} fill={filled ? 'currentColor' : 'none'} stroke={filled ? 'none' : 'currentColor'} strokeWidth={filled ? 0 : 1.75} strokeLinecap="round" strokeLinejoin="round">
    {spec.paths.map((d, i) => <path key={i} d={d} />)}
  </svg>;
}

const ROW_ESTIMATE = 96;

function NoteRows({ notes, selected, picked, onOpen, watch, scroller }: {
  notes: Note[];
  selected: string;
  picked: readonly string[];
  onOpen: (id: string, event: { shiftKey: boolean; metaKey: boolean; ctrlKey: boolean }) => void;
  watch: { current: (ids: string[]) => void };
  scroller: { current: HTMLDivElement | null };
}) {
  const [range, setRange] = useState({ start: 0, end: 0 });
  const [ready, setReady] = useState(false);
  const measure = () => {
    const el = scroller.current;
    if (!el || !notes.length) return;
    const style = getComputedStyle(el);
    const selfScroll = style.overflowY !== 'visible' && el.clientHeight > 0;
    const startPx = selfScroll ? el.scrollTop : Math.max(0, -el.getBoundingClientRect().top);
    const view = selfScroll ? el.clientHeight : window.innerHeight;
    if (view <= 0) { setReady(false); return; }
    const start = Math.max(0, Math.floor(startPx / ROW_ESTIMATE) - 8);
    const end = Math.min(notes.length, Math.ceil((startPx + view) / ROW_ESTIMATE) + 8);
    setReady(true);
    setRange(prev => prev.start === start && prev.end === end ? prev : { start, end });
  };
  useEffect(() => {
    measure();
    const el = scroller.current;
    const onScroll = () => measure();
    el?.addEventListener('scroll', onScroll, { passive: true });
    window.addEventListener('scroll', onScroll, { passive: true });
    window.addEventListener('resize', onScroll);
    const observer = new ResizeObserver(onScroll);
    if (el) observer.observe(el);
    return () => {
      el?.removeEventListener('scroll', onScroll);
      window.removeEventListener('scroll', onScroll);
      window.removeEventListener('resize', onScroll);
      observer.disconnect();
    };
  }, [notes.length, scroller]);
  const shown = ready ? range : { start: 0, end: Math.min(notes.length, 30) };
  useEffect(() => {
    watch.current(notes.slice(shown.start, Math.min(notes.length, shown.end + 20)).map(note => note.id));
  }, [notes, shown.start, shown.end, watch]);
  if (!notes.length) return null;
  return <div className="list-window">
    <div style={{ height: shown.start * ROW_ESTIMATE }} />
    {notes.slice(shown.start, shown.end).map(note => {
      const excerpt = note.partial ? '' : noteExcerpt(note.body);
      const modified = formatModified(note.modified);
      const folderName = note.folder && !isTrashed(note) ? note.folder.split('/').at(-1) : '';
      // The browser starts the drag after its own movement threshold and suppresses the click.
      // dragstart can report the original press coordinates even when the pointer has moved.
      return <button className="note-row" type="button" key={note.id} draggable aria-current={selected === note.id ? 'true' : undefined} aria-selected={picked.includes(note.id)} aria-busy={note.partial || undefined} onClick={event => onOpen(note.id, event)} onDragStart={event => {
        const ids = picked.includes(note.id) ? [...picked] : [note.id];
        event.dataTransfer.setData('text/plain', `dear-notes:\n${ids.join('\n')}`);
        event.dataTransfer.effectAllowed = 'move';
      }}>
        <strong>{note.pinned && <span className="sr-only">Pinned: </span>}{note.title}</strong>
        {excerpt && <span className="note-excerpt">{excerpt}</span>}
        {(note.pinned || modified || folderName) && <small className="note-meta">
          {note.pinned && <LibraryIcon name="pinned" />}
          {modified && <span className="num">{modified}</span>}
          {folderName && <span className="note-folder">· {folderName}</span>}
        </small>}
      </button>;
    })}
    <div style={{ height: Math.max(0, notes.length - shown.end) * ROW_ESTIMATE }} />
  </div>;
}

const AppleSignIn = memo(function AppleSignIn() {
  return <div id={appleMountID} aria-hidden="true" />;
});
const AppleSignOut = memo(function AppleSignOut() {
  return <div id="apple-sign-out-button" />;
});

function SampleNotes() {
  return <div className="list-window">{['Recent note', 'Pinned note', 'Another note'].map(title => <button className="note-row" type="button" key={title} tabIndex={-1}>
    <strong>{title}</strong>
    <span className="note-excerpt">Loading the rest of the library.</span>
    <small className="note-meta"><span className="num">Today</span></small>
  </button>)}</div>;
}


function ClipboardTiles({ clips, copied, copyFailed, permission, onCopy, onRemove, onClear, onAllow }: {
  clips: Clip[];
  copied: string;
  copyFailed: string;
  permission: 'granted' | 'prompt' | 'denied' | 'unknown';
  onCopy: (clip: Clip) => void;
  onRemove: (id: string) => void;
  onClear: () => void;
  onAllow: () => void;
}) {
  const when = (at: number) => new Intl.RelativeTimeFormat(undefined, { numeric: 'auto' }).format(Math.round((at - Date.now()) / 60_000), 'minute');
  return <div className="account-grid">
    <div className="clip-tools">
      <p>{clips.length ? `${clips.length} of ${clipboardLimit}` : 'Clipboard'}</p>
      {clips.length > 0 && <button type="button" className="btn-ghost" onClick={onClear}>Clear</button>}
    </div>
    {permission !== 'granted' && <div className="clip-ask">
      <h3>Remember copies</h3>
      <p>{permission === 'denied' ? 'Clipboard access is blocked in this browser.' : 'This browser asks before Dear reads something copied in another app. Copies you make in Dear are kept either way. The last 40 sync with your other devices.'}</p>
      {permission !== 'denied' && <button type="button" className="btn-primary-soft" onClick={onAllow}>Allow clipboard</button>}
    </div>}
    {!clips.length && permission === 'granted' && <p className="clip-empty">Copies show up here. The last {clipboardLimit} sync with your other devices.</p>}
    {clips.map(clip => <div className="account-tile clip-tile" key={clip.id}>
      <button type="button" className="account-edit" aria-label="Copy item" onClick={() => onCopy(clip)} />
      <button type="button" className="account-remove" aria-label="Remove copy" onClick={() => onRemove(clip.id)}>×</button>
      <div className="account-body">
        <time dateTime={new Date(clip.at).toISOString()}>{when(clip.at)}</time>
        {clip.image && <img className="clip-image" alt="" src={clip.image} />}
        {clip.text.trim() && <p>{clip.text}</p>}
        {copyFailed === clip.id
          ? <span className="clip-copy-error" role="alert">Could not copy this item. Check your browser’s clipboard permissions and try again.</span>
          : <span>{copied === clip.id ? 'Copied' : 'Tap to copy'}</span>}
      </div>
    </div>)}
  </div>;
}

/** Opening uses the link up, so it waits for a click: link previews and mail scanners never press the button. */
function PlaidResume({ done }: { done: boolean }) {
  const [message, setMessage] = useState(done ? 'Bank linking finished. You can return to Dear.' : 'Finishing bank sign-in…');
  useEffect(() => {
    if (done) return;
    const token = savedLinkToken();
    if (!token) { setMessage('Start Link bank from Accounts.'); return; }
    void loadPlaid().then(Plaid => {
      Plaid.create({
        token,
        receivedRedirectUri: window.location.href,
        onSuccess: (publicToken, metadata) => {
          try { sessionStorage.setItem('dear.plaid-public', JSON.stringify({ publicToken, institution: metadata.institution ?? {} })); } catch { /* ignore */ }
          window.location.replace('/');
        },
        onExit: () => { window.location.replace('/'); },
      }).open();
    }).catch(() => setMessage('Plaid Link could not load.'));
  }, [done]);
  return <main className="share-page"><p>{message}</p></main>;
}

function SharePage({ token }: { token: string }) {
  const [state, setState] = useState<'waiting' | 'loading' | 'used' | 'expired' | 'missing' | 'unavailable' | 'ready'>('waiting');
  const [note, setNote] = useState<{ title: string; body: string } | null>(null);
  const [saved, setSaved] = useState(false);
  const [copiedAll, setCopiedAll] = useState(false);
  const [copiedSecret, setCopiedSecret] = useState('');
  const [revealed, setRevealed] = useState<Record<string, boolean>>({});

  const segments = useMemo(() => (note ? splitSecretSegments(note.body) : []), [note]);
  const secretIDs = useMemo(() => segments.filter(s => s.kind === 'secret').map(s => s.id), [segments]);
  const allRevealed = secretIDs.length > 0 && secretIDs.every(id => revealed[id]);

  useEffect(() => {
    if (state !== 'ready' || saved) return;
    const onBeforeUnload = (e: BeforeUnloadEvent) => {
      e.preventDefault();
      e.returnValue = '';
    };
    window.addEventListener('beforeunload', onBeforeUnload);
    return () => window.removeEventListener('beforeunload', onBeforeUnload);
  }, [state, saved]);

  const open = async () => {
    setState('loading');
    const result = await openShare(token);
    if (typeof result === 'string') setState(result);
    else { setNote(result); setState('ready'); }
  };

  const copyAll = async () => {
    if (!note) return;
    try {
      await navigator.clipboard.writeText(note.body);
      setSaved(true);
      setCopiedAll(true);
      window.setTimeout(() => setCopiedAll(false), 1800);
    } catch { /* ignore clipboard denial */ }
  };

  const downloadNote = () => {
    if (!note) return;
    const blob = new Blob([note.body], { type: 'text/markdown;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = shareFilename(note.title);
    document.body.appendChild(link);
    link.click();
    link.remove();
    URL.revokeObjectURL(url);
    setSaved(true);
  };

  const toggleSecret = (id: string) => {
    setRevealed(prev => ({ ...prev, [id]: !prev[id] }));
  };

  const toggleAllSecrets = () => {
    const next = !allRevealed;
    setRevealed(Object.fromEntries(secretIDs.map(id => [id, next])));
  };

  const copySecret = async (id: string, value: string) => {
    try {
      await navigator.clipboard.writeText(value);
      setCopiedSecret(id);
      window.setTimeout(() => setCopiedSecret(cur => (cur === id ? '' : cur)), 1500);
    } catch { /* ignore clipboard denial */ }
  };

  return <main className="shell">
    <article className="document">
      <div className="document-header share-header">
        <h1>{note?.title ?? 'Shared note'}</h1>
        {state === 'ready' && note && <div className="share-actions">
          {secretIDs.length > 0 && <button type="button" className="btn-ghost" onClick={toggleAllSecrets}>{allRevealed ? 'Mask all' : 'Reveal all'}</button>}
          <button type="button" className="btn-ghost" onClick={() => void copyAll()}>{copiedAll ? 'Copied' : 'Copy'}</button>
          <button type="button" className="btn-primary-soft" onClick={downloadNote}>Download .md</button>
        </div>}
      </div>
      {state === 'waiting' && <div className="share-gate">
        <p className="note-loading">Someone shared a note with you. It opens once, and the link stops working after that.</p>
        <button type="button" className="btn-primary-soft" onClick={() => void open()}>Open note</button>
      </div>}
      {state === 'loading' && <p className="note-loading">Opening the shared note…</p>}
      {(state === 'used' || state === 'missing') && <p className="note-loading">This link was already opened, or it does not exist.</p>}
      {state === 'expired' && <p className="note-loading">This link expired.</p>}
      {state === 'unavailable' && <p className="note-loading">Shared notes are unavailable right now. Try the link again later.</p>}
      {state === 'ready' && <pre className="share-body">{segments.map((seg, i) => {
        if (seg.kind === 'text') return <span key={i}>{seg.text}</span>;
        const isRevealed = !!revealed[seg.id];
        return <span key={seg.id} className="share-secret-wrap">
          <span
            className={isRevealed ? 'share-secret share-secret-revealed' : 'share-secret share-secret-masked'}
            role="button"
            tabIndex={0}
            aria-pressed={isRevealed}
            title={isRevealed ? 'Click to mask' : 'Click to reveal'}
            onClick={() => toggleSecret(seg.id)}
            onKeyDown={e => {
              if (e.key === 'Enter' || e.key === ' ') {
                e.preventDefault();
                toggleSecret(seg.id);
              }
            }}
          >{seg.text}</span>
          <button
            type="button"
            className="share-secret-copy"
            aria-label={copiedSecret === seg.id ? 'Copied secret' : 'Copy secret'}
            onClick={() => void copySecret(seg.id, seg.text)}
          >{copiedSecret === seg.id ? 'Copied' : 'Copy'}</button>
        </span>;
      })}</pre>}
    </article>
  </main>;
}

/** One lane of one board that selected lines can become cards in. */
type SendTarget = { folder: string; board: string; doc: BoardDoc; lane: Lane };
type RecipeStore = { note: Note; entries: RecipeStoreEntry[] };
/** Each placeholder photo request gives up after this long. */
const recipeLookupTimeout = 8000;
/** Openverse allows a few anonymous searches a day, so one pass looks for at most this many photos. */
const recipeLookupsPerPass = 25;

function App() {
  const [demo, setDemo] = useState(sampleStart);
  const [gone, setGone] = useState<string[]>([]);
  const [trashedDemo, setTrashedDemo] = useState<string[]>([]);
  const [moved, setMoved] = useState<Record<string, string>>({});
  const [namingFolder, setNamingFolder] = useState(false);
  const [folderDraft, setFolderDraft] = useState('');
  const [dropFolder, setDropFolder] = useState<string | null>(null);
  const folderInput = useRef<HTMLInputElement>(null);
  const [notes, setNotes] = useState<Note[]>([]);
  const [connected, setConnected] = useState(false);
  const [status, setStatus] = useState(cloudAvailable ? 'Connecting to iCloud...' : 'iCloud is not configured for this deployment.');
  const [signInReady, setSignInReady] = useState(false);
  const [filter, setFilter] = useState('all');
  const [query, setQuery] = useState('');
  const [selected, setSelected] = useState(sampleStart ? demoNotes[0].id : '');
  const [skillAsk, setSkillAsk] = useState(false);
  const [skillDraft, setSkillDraft] = useState('');
  const [skillURL, setSkillURL] = useState('');
  const [skillError, setSkillError] = useState('');
  const [noteAsk, setNoteAsk] = useState(false);
  const [noteDraft, setNoteDraft] = useState('');
  const [noteError, setNoteError] = useState('');
  const [titleDraft, setTitleDraft] = useState('');
  const titleFocus = useRef(false);
  const [accountForm, setAccountForm] = useState<(AccountFields & { id?: string }) | null>(null);
  const [houseForm, setHouseForm] = useState<(HouseFields & { id?: string }) | null>(null);
  const [houseError, setHouseError] = useState('');
  const [countdownForm, setCountdownForm] = useState<(CountdownFields & { id?: string }) | null>(null);
  const [countdownError, setCountdownError] = useState('');
  const [topTenTopic, setTopTenTopic] = useState<string | null>(null);
  const [topTenError, setTopTenError] = useState('');
  const [kanbanName, setKanbanName] = useState('');
  const [kanbanError, setKanbanError] = useState('');
  const [mapName, setMapName] = useState('');
  const [mapError, setMapError] = useState('');
  const [clips, setClips] = useState<Clip[]>(() => loadClips());
  const [clipCopied, setClipCopied] = useState('');
  const [clipCopyFailed, setClipCopyFailed] = useState('');
  const clipCopyAttempt = useRef(0);
  const copyClip = async (clip: Clip) => {
    const attempt = ++clipCopyAttempt.current;
    setClipCopied('');
    setClipCopyFailed('');
    try {
      await copyStoredClip(clip);
      if (attempt !== clipCopyAttempt.current) return;
      setClipCopied(clip.id);
      window.setTimeout(() => {
        if (attempt === clipCopyAttempt.current) setClipCopied('');
      }, 1200);
    } catch {
      if (attempt === clipCopyAttempt.current) setClipCopyFailed(clip.id);
    }
  };
  const [clipPermission, setClipPermission] = useState<'granted' | 'prompt' | 'denied' | 'unknown'>('unknown');
  const [accountError, setAccountError] = useState('');
  const [librarySettled, setLibrarySettled] = useState(false);
  const [sampleDocs, setSampleDocs] = useState<Note | null>(null);
  const [addIntegration, setAddIntegration] = useState<HomeBubble['id'] | 'list' | null>(null);
  const welcomeSeeded = useRef(false);
  const welcomeCollapse = useRef('');
  const [picked, setPicked] = useState<string[]>([]);
  const [rendered, setRendered] = useState(() => localStorage.getItem('dear.renderMarkdown') !== '0');
  const [sortDirection, setSortDirection] = useState<SortDirection>(() => readSortDirection(localJar));
  const [folderSorts, setFolderSorts] = useState<Record<string, FolderSort>>(() => readFolderSorts(localJar));
  const changeSortDirection = (direction: SortDirection) => { saveSortDirection(localJar, direction); setSortDirection(direction); };
  const changeFolderSort = (folder: string, choice: FolderSort) => setFolderSorts(current => {
    const next = { ...current, [folder]: choice };
    saveFolderSorts(localJar, next);
    return next;
  });
  const [sidebarWidth, setSidebarWidth] = useState(() => readPaneWidths().sidebar);
  const [listWidth, setListWidth] = useState(() => readPaneWidths().list);
  const renderedEditor = useRef<RenderedHandle>(null);
  const toggleRendered = () => setRendered(value => { localStorage.setItem('dear.renderMarkdown', value ? '0' : '1'); return !value; });
  const toggleShortcut = useRef(toggleRendered);
  const skillEditor = useRef(false);
  const deleteShortcut = useRef(() => {});
  const [drafts, setDrafts] = useState<Record<string, string>>({});
  const [appearance, setAppearance] = useState(() => readCachedAppearance(demo) ?? defaults);
  const [appearanceStatus, setAppearanceStatus] = useState(demo ? 'Saved in this browser.' : 'Changes stay in this tab.');
  const [dark, setDark] = useState(() => matchMedia('(prefers-color-scheme: dark)').matches);
  const [reduceTransparency, setReduceTransparency] = useState(() => matchMedia('(prefers-reduced-transparency: reduce)').matches);
  const [page, setPage] = useState<'library' | 'note'>(sampleStart ? 'note' : 'library');
  const search = useRef<HTMLInputElement>(null);
  const editor = useRef<HTMLTextAreaElement>(null);
  const refresh = useRef<() => void>(() => {});
  const persist = useRef<((note: Note, body: string, modified?: number) => Promise<Note | undefined>) | undefined>(undefined);
  const bridgeDB = useRef<PrivateDatabase | undefined>(undefined);
  const [bridge, setBridge] = useState<BridgeSettings>(() => bridgeSettings());
  const [grammarEnabled, setGrammarEnabled] = useState<boolean>(() => readGrammarEnabled(localStorage));
  const [statementStatus, setStatementStatus] = useState('');
  const [bank, setBank] = useState<PlaidSnapshot | undefined>();
  const hostDB = useRef<PrivateDatabase | undefined>(undefined);
  const addingProjects = useRef(new Set<string>());
  const cloudLinks = useRef<{ fullName: string; hidden?: boolean; noteId: string }[]>([]);
  const linkDates = useRef<ReadonlyMap<string, LinkDates>>(new Map());
  const hidingLinks = useRef(new Set<string>());
  const [tokenEpoch, setTokenEpoch] = useState(0);
  /** Repositories chosen on any device. Undefined until read, so a folder adds nothing it may not have chosen. */
  const [repoSelection, setRepoSelection] = useState<SelectionBook | undefined>(undefined);
  const [repoChooser, setRepoChooser] = useState<{ folder: string; host: 'github' | 'gitlab'; origin: string; base?: SelectionEntry; projects?: RemoteProject[]; account: string; error: string; saving: boolean } | null>(null);
  const takeRepoSelection = (book: SelectionBook) => setRepoSelection(current => current && encodeSelectionBook(current) === encodeSelectionBook(book) ? current : book);
  const erase = useRef<((id: string) => Promise<void>) | undefined>(undefined);
  const load = useRef<((id: string) => Promise<Note | undefined>) | undefined>(undefined);
  const kanbanStore = useMemo(() => new KanbanStore(), []);
  const semanticIndex = useMemo(() => new SemanticIndex(), []);
  const semanticEmbedder = useMemo(() => new TransformersEmbedder(), []);
  const [semanticEnabled, setSemanticEnabledState] = useState(() => isSemanticEnabled());
  const [semanticMode, setSemanticMode] = useState(false);
  const [semanticStatus, setSemanticStatus] = useState('');
  const [semanticVersion, setSemanticVersion] = useState(0);
  const [semanticHits, setSemanticHits] = useState<SemanticMatch[]>([]);
  /** Each board folder's fixed note id, so this tab shows the same board note as the Mac and iPhone. */
  const [boardIDs, setBoardIDs] = useState<Record<string, string>>({});
  const [boardMenu, setBoardMenu] = useState<{ folder: string; x: number; y: number } | null>(null);
  const mindMapStore = useMemo(() => new MindMapStore(), []);
  const mindMapLinks = useMemo(() => new MindMapLinkStore(), []);
  /** Each mind map folder's fixed note id, so this tab shows the same map note as the Mac and iPhone. */
  const [mapIDs, setMapIDs] = useState<Record<string, string>>({});
  const [sendMenu, setSendMenu] = useState<{ x: number; y: number; text: string; targets: SendTarget[] } | null>(null);
  const pendingAdd = useRef<IntegrationID | undefined>(marketplaceAdd);
  useEffect(() => {
    if (!connected || !pendingAdd.current) return;
    setAddIntegration(pendingAdd.current);
    pendingAdd.current = undefined;
    clearAddRequest(sessionJar);
  }, [connected]);
  const [importAsk, setImportAsk] = useState(false);
  const [importing, setImporting] = useState('');
  const importFiles = useRef<HTMLInputElement>(null);
  const paprikaFiles = useRef<HTMLInputElement>(null);
  const importFolderInput = useRef<HTMLInputElement>(null);
  const pendingImport = useRef(importStart);
  useEffect(() => {
    if (!connected || !pendingImport.current) return;
    pendingImport.current = false;
    setImportAsk(true);
  }, [connected]);
  /** Saves a lane change to a board note. A newer board on the server gets the same change applied again. */
  const saveBoardChange = async (note: Note, change: BoardChange) => {
    const save = persist.current;
    if (!save) throw new Error('Not signed in');
    const attempt = async (base: Note) => {
      const doc = parseBoard(base.body);
      if (!doc) return;
      const body = boardBody(change(doc));
      if (body !== base.body) await save(base, body);
    };
    try {
      await attempt(note);
    } catch (error) {
      if (errorCode(error) !== 'CONFLICT') throw error;
      const server = await load.current?.(note.id);
      if (!server) throw error;
      await attempt(server);
    }
  };
  const draftsRef = useRef<Record<string, string>>({});
  const [saving, setSaving] = useState(false);
  const [syncing, setSyncing] = useState(false);
  const [copied, setCopied] = useState(false);
  const [shared, setShared] = useState('Share');
  const [typing, setTyping] = useState(false);
  const [caretOn, setCaretOn] = useState(true);
  // Version each draft started from, so a refresh that pulls a newer copy cannot be silently overwritten.
  const draftBase = useRef<Record<string, { tag?: string; body: string }>>({});
  const saveShortcut = useRef<() => void>(() => {});
  const formatShortcut = useRef<(action: Format) => void>(() => {});
  const pendingAppearance = useRef<Appearance | undefined>(undefined);
  const visibleIds = useRef<string[]>([]);
  const wakeBodies = useRef(() => {});
  const selectedRef = useRef('');
  const anchorRef = useRef('');
  const pickedRef = useRef<string[]>([]);
  const filterRef = useRef('all');
  const queryRef = useRef('');
  const listRef = useRef<HTMLDivElement>(null);
  const shellRef = useRef<HTMLDivElement>(null);
  const shareDB = useRef<PrivateDatabase | null>(null);
  const typingTimer = useRef(0);
  const watchRows = useRef<(ids: string[]) => void>(() => {});
  const gateRef = useRef(false);

  useEffect(() => {
    const preference = matchMedia('(prefers-color-scheme: dark)');
    const update = () => setDark(preference.matches);
    preference.addEventListener('change', update);
    return () => preference.removeEventListener('change', update);
  }, []);

  useEffect(() => {
    const preference = matchMedia('(prefers-reduced-transparency: reduce)');
    const update = () => setReduceTransparency(preference.matches);
    preference.addEventListener('change', update);
    return () => preference.removeEventListener('change', update);
  }, []);

  useEffect(() => {
    if (!Object.keys(drafts).length) return;
    const warn = (event: BeforeUnloadEvent) => { event.preventDefault(); event.returnValue = ''; };
    window.addEventListener('beforeunload', warn);
    return () => window.removeEventListener('beforeunload', warn);
  }, [drafts]);

  useEffect(() => {
    if (!cloudAvailable) return;
    let stopped = false, running = false, appearanceBusy = false, epoch = 0, nextFetch = 0, failures = 0, firstPaint = true;
    let session: AbortController | undefined;
    let zoneSnap = emptySnapshot();
    const bodies = new Map<string, Note>();
    const localSaves = new Map<string, Note>();
    const missing = new Set<string>();
    const inflight = new Set<string>();
    let bodyWake: (() => void) | undefined;
    let cloudAppearance: CloudAppearance | undefined;
    let appearanceLoaded = false;
    let interval: number | undefined;
    const wake = () => { const fn = bodyWake; bodyWake = undefined; fn?.(); };
    const dropping = new Set<string>();
    const publish = () => {
      if (zoneSnap.complete) for (const id of [...bodies.keys()]) if (!zoneSnap.notes.has(id) && !localSaves.has(id)) bodies.delete(id);
      const loaded = [...zoneSnap.notes.values()].map(note => bodies.get(note.id) ?? localSaves.get(note.id) ?? note);
      for (const id of duplicateRepoIDs(loaded)) {
        if (dropping.has(id) || !erase.current) continue;
        dropping.add(id);
        zoneSnap.notes.delete(id);
        bodies.delete(id);
        localSaves.delete(id);
        void erase.current(id).finally(() => dropping.delete(id));
      }
      const list = [...overlayNotes(zoneSnap, bodies.values(), localSaves.values()).values()];
      cloudLinks.current = [...(zoneSnap.links?.values() ?? [])];
      linkDates.current = new Map([...(zoneSnap.links?.values() ?? [])].map(link => [link.noteId.toUpperCase(), { created: link.created, updated: link.updated }] as const));
      for (const link of cloudLinks.current) {
        if (!link.hidden || hidingLinks.current.has(link.noteId)) continue;
        const note = list.find(item => item.id.toUpperCase() === link.noteId.toUpperCase());
        if (!note || note.partial || note.path.startsWith('_Trash/')) continue;
        hidingLinks.current.add(link.noteId);
        const path = `_Trash/${note.path}`;
        void persist.current?.({ ...note, path }, note.body).finally(() => hidingLinks.current.delete(link.noteId));
      }
      notesRef.current = list;
      if (firstPaint || list.length <= 80) { firstPaint = false; setNotes(list); }
      else startTransition(() => setNotes(list));
    };
    /** After a full read: older boards become card records, and cards of boards deleted for good are removed. */
    const reconcileBoards = () => {
      const boards = notesRef.current.flatMap(note => {
        if (note.partial || isTrashed(note) || !note.body.includes('<!-- dear-kanban')) return [];
        const doc = parseBoard(note.body);
        return doc ? [{ id: note.id, body: note.body, doc }] : [];
      });
      kanbanStore.reconcile(boards, new Set([...zoneSnap.notes.keys(), ...localSaves.keys()]), async board => {
        const note = notesRef.current.find(item => item.id === board.id);
        if (note && persist.current) await saveBoardChange(note, doc => ({ ...doc, cards: [], version: 2 })).catch(() => undefined);
      });
      void foldBoards(boards);
      mindMapStore.reconcile(new Set([...zoneSnap.notes.keys(), ...localSaves.keys()]));
      mindMapLinks.reconcile(new Set([...zoneSnap.notes.keys(), ...localSaves.keys()]));
    };
    const folding = new Set<string>();
    /**
     * A folder keeps one board. An extra board note (a conflict copy from an older client) gives its lanes to the
     * primary board, its cards move there, and the extra note goes to the Trash.
     */
    const foldBoards = async (boards: { id: string; doc: BoardDoc }[]) => {
      const groups = new Map<string, { id: string; doc: BoardDoc }[]>();
      for (const board of boards) {
        const top = notesRef.current.find(note => note.id === board.id)?.folder.split('/')[0];
        if (top) groups.set(top, [...(groups.get(top) ?? []), board]);
      }
      for (const [top, group] of groups) {
        if (group.length < 2 || folding.has(top) || group.some(board => board.doc.version === 1 || board.doc.cards.length)) continue;
        folding.add(top);
        try {
          const primaryID = primaryBoardID(group.map(board => board.id), await boardNoteID(top));
          const primary = notesRef.current.find(note => note.id === primaryID);
          const extras = group.filter(board => board.id !== primaryID);
          if (!primaryID || !primary || !persist.current) continue;
          const fold = (doc: BoardDoc) => extras.reduce((merged, extra) => mergeDocs(merged, { ...extra.doc, cards: [] }), doc);
          await saveBoardChange(primary, fold);
          const merged = fold(parseBoard(primary.body) ?? group.find(board => board.id === primaryID)!.doc);
          const extraIDs = new Set(extras.map(board => board.id.toUpperCase()));
          const moving = [...kanbanStore.getSnapshot().values()].filter(card => extraIDs.has(card.board.toUpperCase()));
          const staying = kanbanStore.cards(primaryID).filter(card => !card.trashed);
          for (const card of rehomeCards(merged, primaryID, moving, staying, Date.now())) kanbanStore.change(card);
          for (const extra of extras) {
            const note = notesRef.current.find(item => item.id === extra.id);
            if (note) await persist.current({ ...note, path: trashPath(notesRef.current, note) }, note.body);
          }
        } catch {
          // The next full read tries again.
        } finally {
          folding.delete(top);
        }
      }
    };
    const libraryCache = browserLibraryCache();
    let libraryUser: string | undefined;
    let rememberTimer = 0;
    let cacheStamp = '';
    const shownLibrary = (): Snapshot => ({ notes: overlayNotes(zoneSnap, bodies.values(), localSaves.values()), cards: zoneSnap.cards, nodes: zoneSnap.nodes, connections: zoneSnap.connections, token: zoneSnap.token, complete: zoneSnap.complete === true });
    const revision = (snapshot: Snapshot) => {
      let stamp = snapshot.token ?? '';
      for (const note of snapshot.notes.values()) {
        const body = note.body;
        let sample = 0;
        const step = Math.max(97, Math.floor(body.length / 24));
        for (let i = 0; i < body.length; i += step) sample = (sample * 33 + body.charCodeAt(i)) >>> 0;
        stamp += `\0${note.id}\0${note.changeTag ?? ''}\0${note.modified}\0${note.pinned ? 1 : 0}\0${note.partial ? 1 : 0}\0${note.path}\0${body.length}\0${sample}`;
      }
      for (const card of snapshot.cards?.values() ?? []) stamp += `\0${card.id}\0${card.tag ?? ''}\0${card.modified}`;
      for (const node of snapshot.nodes?.values() ?? []) stamp += `\0${node.id}\0${node.tag ?? ''}\0${node.modified}`;
      for (const link of snapshot.connections?.values() ?? []) stamp += `\0${link.id}\0${link.tag ?? ''}\0${link.modified}`;
      return stamp;
    };
    const remember = () => {
      if (!libraryUser || !zoneSnap.complete || !zoneSnap.token) return;
      const snapshot = shownLibrary();
      const stamp = revision(snapshot);
      if (stamp === cacheStamp) return;
      cacheStamp = stamp;
      void libraryCache.write(containerID, libraryUser, snapshot);
    };
    const scheduleRemember = () => {
      window.clearTimeout(rememberTimer);
      rememberTimer = window.setTimeout(() => { rememberTimer = 0; remember(); }, 400);
    };
    const onHide = () => remember();
    const clear = () => {
      epoch++;
      session?.abort();
      session = undefined;
      running = false;
      failures = 0;
      nextFetch = 0;
      firstPaint = true;
      zoneSnap = emptySnapshot();
      kanbanStore.reset();
      mindMapStore.reset();
      mindMapLinks.reset();
      bodies.clear(); localSaves.clear(); missing.clear(); inflight.clear();
      cloudAppearance = undefined; appearanceLoaded = false; pendingAppearance.current = undefined;
      setRepoSelection(undefined); setRepoChooser(null);
      setAppearance(defaults); setAppearanceStatus('Changes stay in this tab.');
      setNotes([]); notesRef.current = []; setSelected(''); selectedRef.current = ''; setPicked([]); pickedRef.current = []; anchorRef.current = ''; filterRef.current = 'all'; queryRef.current = ''; visibleIds.current = [];
      setLibrarySettled(false);
      welcomeSeeded.current = false;
      welcomeCollapse.current = '';
      draftsRef.current = {}; setDrafts({}); draftBase.current = {}; setPage('library'); setFilter('all'); setQuery('');
      setSyncing(false);
      setConnected(false);
      wake();
    };
    const onWake = () => refresh.current();
    const onVisible = () => { if (!document.hidden) onWake(); };
    void connectCloud(apiToken!, environment, containerID).then(container => {
      if (stopped) return;
      const database = container.privateCloudDatabase;
      hostDB.current = database;
      enableRecordBatch(database);
      kanbanStore.connect({ save: writes => saveCards(database, writes), remove: ids => deleteCards(database, ids) });
      mindMapStore.connect({ save: writes => saveNodes(database, writes), remove: ids => deleteCards(database, ids) });
      mindMapLinks.connect({ save: writes => saveConnections(database, writes), remove: ids => deleteCards(database, ids) });
      const needsBody = (id: string) => {
        if (missing.has(id) || inflight.has(id)) return false;
        const zoneNote = zoneSnap.notes.get(id);
        const loaded = bodies.get(id) ?? localSaves.get(id);
        if (!zoneNote?.partial) return false;
        return !(loaded && !loaded.partial && (!zoneNote.changeTag || loaded.changeTag === zoneNote.changeTag));
      };
      const settleStatus = () => {
        if (!zoneSnap.complete) return;
        const hot = [...zoneSnap.notes.values()].sort(byRecent).slice(0, 40).some(note => needsBody(note.id));
        const visible = visibleIds.current.some(needsBody) || (!!selectedRef.current && needsBody(selectedRef.current));
        if (!hot && !visible) setStatus(current => /^(Loading|Reading)/.test(current) ? 'Up to date with iCloud' : current);
      };
      const waitBodies = (ms: number) => new Promise<void>(resolve => {
        const timer = window.setTimeout(() => { if (bodyWake === finish) bodyWake = undefined; resolve(); }, ms);
        const finish = () => { clearTimeout(timer); resolve(); };
        bodyWake = finish;
      });
      const pump = async (generation: number) => {
        while (!stopped && generation === epoch) {
          if (document.hidden) { await waitBodies(1_000); continue; }
          const ids: string[] = [];
          const push = (id: string) => { if (needsBody(id) && !ids.includes(id)) ids.push(id); };
          if (selectedRef.current) push(selectedRef.current);
          for (const id of visibleIds.current) push(id);
          const ranked = [...zoneSnap.notes.values()].sort(byRecent);
          for (const note of ranked.slice(0, 40)) push(note.id);
          const eager = !!queryRef.current.trim() || filterRef.current === 'tasks' || filterRef.current.startsWith('tag:');
          if (ids.length < 8 && (eager || zoneSnap.complete)) for (const note of ranked) { push(note.id); if (ids.length >= 8) break; }
          if (!ids.length) { await waitBodies(400); continue; }
          const batch = ids.slice(0, 12);
          const priority = visibleIds.current.some(id => batch.includes(id)) || batch.includes(selectedRef.current) || ranked.slice(0, 40).some(note => batch.includes(note.id));
          batch.forEach(id => inflight.add(id));
          try {
            const loaded = await fetchNoteBodies(database, batch, session!.signal);
            if (stopped || generation !== epoch) return;
            for (const note of loaded) bodies.set(note.id, note);
            if (batch.length === 1 && !loaded.length) missing.add(batch[0]);
            publish();
            settleStatus();
          } catch {
            if (stopped || generation !== epoch || session?.signal.aborted) return;
            await waitBodies(1_500);
          } finally {
            batch.forEach(id => inflight.delete(id));
          }
          if (!priority) await waitBodies(120);
        }
      };
      const syncAppearance = async () => {
        if (!session || stopped || appearanceBusy || document.hidden) return;
        const generation = epoch;
        const started = pendingAppearance.current;
        appearanceBusy = true;
        try {
          const pending = pendingAppearance.current;
          const previous = cloudAppearance;
          const remote = await fetchAppearance(database);
          if (stopped || generation !== epoch) return;
          cloudAppearance = remote;
          if (pending && pending === pendingAppearance.current) {
            if (appearanceLoaded && previous?.tag !== remote?.tag) {
              pendingAppearance.current = undefined;
              setAppearance(remote?.value ?? defaults);
              setAppearanceStatus('Appearance changed on another device. Your unsynced change was not saved.');
            } else {
              const saved = await saveAppearance(database, pending, remote?.tag);
              if (stopped || generation !== epoch) return;
              cloudAppearance = saved;
              if (pendingAppearance.current === pending) {
                pendingAppearance.current = undefined;
                setAppearanceStatus('Appearance synced with iCloud');
              }
            }
          } else if (!pendingAppearance.current && remote) {
            setAppearance(remote.value);
            setAppearanceStatus('Appearance synced with iCloud');
          } else if (!pendingAppearance.current) {
            setAppearanceStatus('Appearance can sync with iCloud once configured.');
          }
          appearanceLoaded = true;
        } catch {
          if (!stopped && generation === epoch) setAppearanceStatus('Appearance not synced. Check the CloudKit appearance setup or retry.');
        } finally {
          appearanceBusy = false;
          if (!stopped && generation === epoch && pendingAppearance.current && pendingAppearance.current !== started) void syncAppearance();
        }
      };
      const update = async () => {
        if (!session || stopped || document.hidden) return;
        if (!navigator.onLine) { setStatus('Offline. Reconnect to refresh iCloud notes.'); return; }
        void syncAppearance();
        void syncHostTokens(database).catch(() => {});
        void syncAICredentials(database).catch(() => {});
        void syncRaindropToken(database).catch(() => {});
        const selectionSession = session;
        void readRepoSelection(database).then(book => { if (!stopped && session === selectionSession) takeRepoSelection(book); }).catch(() => {});
        void syncBridge(database).catch(() => {});
        void syncClipboard(database).catch(() => {});
        if (running || Date.now() < nextFetch) return;
        const generation = epoch;
        const activeSession = session;
        running = true;
        const cold = !zoneSnap.token;
        if (cold) { setSyncing(true); setStatus('Reading your iCloud library...'); }
        const accept = (page: Snapshot) => {
          if (stopped || generation !== epoch) return;
          const notes = new Map(page.notes);
          for (const [id, saved] of localSaves) {
            const remote = notes.get(id);
            if (zoneReplacesSave(remote, saved)) {
              localSaves.delete(id);
              bodies.delete(id);
              continue;
            }
            if (remote && remote.changeTag === saved.changeTag && !remote.partial) localSaves.delete(id);
            else notes.set(id, saved);
          }
          zoneSnap = { ...page, notes };
          receivePromptRecords(zoneSnap.promptProjects, zoneSnap.promptSecrets);
          kanbanStore.receive(zoneSnap.cards ?? new Map());
          mindMapStore.receive(zoneSnap.nodes ?? new Map());
          mindMapLinks.receive(zoneSnap.connections ?? new Map());
          publish();
          if (page.complete) reconcileBoards();
          wake();
          if (!page.complete) {
            const count = zoneSnap.notes.size;
            setStatus(`Loading library… ${count} ${count === 1 ? 'note' : 'notes'}`);
          } else {
            setLibrarySettled(true);
            remember();
          }
        };
        const notesJob = (async () => {
          if (cold) void fetchRecentNotes(database, activeSession.signal).then(recent => {
            if (stopped || generation !== epoch) return;
            for (const note of recent) bodies.set(note.id, note);
            publish();
            wake();
          }).catch(() => {});
          let painted = false;
          // A poll only returns changes since the token, so cards, links, and statements carry over from the last read.
          const next = await refreshNotes(database, { notes: zoneSnap.notes, links: zoneSnap.links, cards: zoneSnap.cards, statements: zoneSnap.statements, promptProjects: zoneSnap.promptProjects, promptSecrets: zoneSnap.promptSecrets, token: zoneSnap.token }, activeSession.signal, {
            onReset: () => {
              zoneSnap = emptySnapshot(); bodies.clear(); missing.clear(); cacheStamp = ''; publish();
              if (libraryUser) void libraryCache.forget(containerID, libraryUser);
            },
            onPage: async page => {
              accept(page);
              if (!painted) {
                painted = true;
                await new Promise(resolve => requestAnimationFrame(() => resolve(undefined)));
              }
            },
          });
          if (stopped || generation !== epoch) return;
          accept(next);
          failures = 0;
          setStatus(next.notes.size && [...next.notes.values()].some(note => note.partial) ? 'Loading recent notes…' : 'Up to date with iCloud');
          wake();
        })();
        try { await notesJob; }
        catch (error) {
          if (stopped || generation !== epoch) return;
          const code = errorCode(error);
          if (['AUTHENTICATION_REQUIRED', 'NOT_AUTHENTICATED', 'AUTHENTICATION_FAILED'].includes(code)) {
            clear();
            forgetCloudSession(containerID);
            setStatus(signInTagline);
            void watchAuth();
          } else if (code === 'ZONE_NOT_FOUND') {
            zoneSnap = emptySnapshot();
            bodies.clear();
            cacheStamp = '';
            setNotes([]);
            if (libraryUser) void libraryCache.forget(containerID, libraryUser);
            setLibrarySettled(true);
            setStatus('No Dear library found in this iCloud environment. Check that the native app has synced.');
          } else {
            failures++;
            nextFetch = Date.now() + Math.min(120_000, 5_000 * 2 ** failures);
            setStatus('Could not complete iCloud sync. Try refreshing in a moment.');
          }
        }
        finally { if (generation === epoch) { running = false; setSyncing(false); } }
      };
      refresh.current = () => { void update(); };
      bridgeDB.current = database;
      persist.current = async (note, body, modified) => {
        if (!session) throw new Error('Not signed in');
        const generation = epoch;
        const saved = await saveNote(database, note, body, modified);
        await saveNoteCompanions(database, saved, body);
        if (stopped || generation !== epoch) return;
        localSaves.set(saved.id, saved);
        bodies.set(saved.id, saved);
        zoneSnap = { ...zoneSnap, notes: new Map(zoneSnap.notes).set(saved.id, saved) };
        publish();
        scheduleRemember();
        return saved;
      };
      erase.current = async id => {
        if (!session) throw new Error('Not signed in');
        const generation = epoch;
        await deleteNote(database, id);
        if (stopped || generation !== epoch) return;
        const notes = new Map(zoneSnap.notes);
        notes.delete(id);
        zoneSnap = { ...zoneSnap, notes };
        localSaves.delete(id);
        bodies.delete(id);
        publish();
        scheduleRemember();
      };
      load.current = id => fetchNote(database, id);
      shareDB.current = container.publicCloudDatabase;
      wakeBodies.current = wake;
      // Near-real-time: an incremental zone fetch is cheap, so poll often while the tab is visible.
      interval = window.setInterval(onWake, 4_000);
      const signedIn = async (identity: unknown) => {
        if (stopped) return;
        const user = libraryOwner(identity);
        const cached = user ? await libraryCache.read(containerID, user) : undefined;
        if (stopped) return;
        clear();
        if (stopped) return;
        libraryUser = user;
        if (user) void libraryCache.retain(containerID, user);
        setDemo(false);
        if (cached?.token && cached.notes.size) {
          zoneSnap = cached;
          kanbanStore.receive(cached.cards ?? new Map());
          mindMapStore.receive(cached.nodes ?? new Map());
          mindMapLinks.receive(cached.connections ?? new Map());
          for (const note of cached.notes.values()) if (!note.partial) bodies.set(note.id, note);
          cacheStamp = revision(cached);
          publish();
          setStatus('Up to date with iCloud');
        }
        session = new AbortController();
        setSignInReady(false);
        setConnected(true);
        setAppearanceStatus('Loading your appearance...');
        void pump(epoch);
        void update();
        void container.whenUserSignsOut().then(() => {
          if (stopped) return;
          const previous = libraryUser;
          libraryUser = undefined;
          cacheStamp = '';
          window.clearTimeout(rememberTimer);
          clear();
          void libraryCache.forget(containerID, previous);
          void watchAuth();
        }).catch(authFailed);
      };
      const authFailed = () => { if (!stopped) { forgetCloudSession(containerID); clear(); setSignInReady(false); setStatus('iCloud sign-in could not be completed. Reload to try again.'); } };
      const waitForSignIn = async () => {
        let dropped = false;
        const onPopupMessage = (event: MessageEvent) => {
          const token = cloudSessionFromMessage(event.data);
          if (!token) return;
          rememberCloudSession(containerID, token);
          if (!dropped) return;
          dropped = false;
          void container.setUpAuth().catch(() => {});
        };
        window.addEventListener('message', onPopupMessage);
        try {
          while (!stopped) {
            try {
              const user = await container.whenUserSignsIn();
              if (!stopped) await signedIn(user);
              return;
            } catch (error) {
              if (stopped) return;
              // A message from the opening Apple window is not the user giving up.
              if (!signInAttemptFinished(error)) {
                dropped = true;
                setStatus(signInTagline);
                continue;
              }
              dropped = false;
              forgetCloudSession(containerID);
              clear();
              setStatus('iCloud sign-in did not complete. Use the sign-in button to try again.');
            }
          }
        } finally {
          window.removeEventListener('message', onPopupMessage);
        }
      };
      const watchAuth = async () => {
        setSignInReady(false);
        try {
          // The sign-in button reads whatever ckSession cookie is already set.
          // Drop it before asking CloudKit, and again once the button is shown,
          // so the login does not reuse an expired token.
          clearLegacyCloudCookie(containerID);
          let identity = await container.setUpAuth();
          if (stopped) return;
          if (!identity) {
            forgetCloudSession(containerID);
            identity = await container.setUpAuth();
            if (stopped) return;
          }
          if (identity) { await signedIn(identity); return; }
          clearLegacyCloudCookie(containerID);
          setSignInReady(true);
          setStatus(signInTagline);
          await waitForSignIn();
        } catch { authFailed(); }
      };
      void watchAuth();
    }).catch(() => { if (!stopped) setStatus('Unable to load CloudKit. Reload to try again.'); });
    window.addEventListener('focus', onWake);
    window.addEventListener('online', onWake);
    window.addEventListener('pagehide', onHide);
    document.addEventListener('visibilitychange', onVisible);
    return () => {
      remember();
      stopped = true; session?.abort(); wake(); clearInterval(interval); window.clearTimeout(rememberTimer);
      window.removeEventListener('pagehide', onHide);
      window.removeEventListener('focus', onWake);
      window.removeEventListener('online', onWake);
      document.removeEventListener('visibilitychange', onVisible);
    };
  }, []);

  useEffect(() => {
    const shortcut = (event: KeyboardEvent) => {
      if (gateRef.current) return;
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 'k') {
        event.preventDefault(); setPage('library'); requestAnimationFrame(() => search.current?.focus());
      }
      if ((event.metaKey || event.ctrlKey) && event.shiftKey && event.key.toLowerCase() === 'p') {
        event.preventDefault();
        if (!skillEditor.current) toggleShortcut.current();
      }
      if ((event.metaKey || event.ctrlKey) && !event.shiftKey && ['b', 'i'].includes(event.key.toLowerCase()) && (event.target as Element).closest?.('textarea, .rendered-editor')) {
        event.preventDefault(); formatShortcut.current(event.key.toLowerCase() === 'b' ? 'bold' : 'italic');
      }
      if ((event.metaKey || event.ctrlKey) && event.key.toLowerCase() === 's') { event.preventDefault(); saveShortcut.current(); }
      const editing = (event.target as Element | null)?.closest?.('textarea, input, .rendered-editor, [contenteditable="true"]');
      if (!editing && (event.key === 'Delete' || event.key === 'Backspace')) { event.preventDefault(); deleteShortcut.current(); }
    };
    window.addEventListener('keydown', shortcut);
    return () => window.removeEventListener('keydown', shortcut);
  }, []);

  const showGate = !demo && !connected;
  gateRef.current = showGate;
  const library = useMemo(() => {
    let source = (demo || showGate ? demoNotes : notes).filter(note => !gone.includes(note.id));
    if (demo && trashedDemo.length) source = source.map(note => trashedDemo.includes(note.id) && !isTrashed(note) ? { ...note, path: `_Trash/${note.path.split('/').pop()}` } : note);
    if (demo && Object.keys(moved).length) source = source.map(note => moved[note.id] ? noteFromFields(note.id, moved[note.id], note.body, note.modified, note.pinned) : note);
    if (demo && sampleDocs && !source.some(note => note.id === sampleDocs.id)) source = [...source, sampleDocs];
    return source;
  }, [demo, showGate, notes, gone, trashedDemo, moved, sampleDocs]);
  const notesRef = useRef(library); notesRef.current = library;
  const boardRoots = useMemo(() => kanbanRoots(library), [library]);
  useEffect(() => {
    const missing = boardRoots.filter(root => !boardIDs[root]);
    if (!missing.length) return;
    let live = true;
    void Promise.all(missing.map(async root => [root, await boardNoteID(root)] as const)).then(pairs => {
      if (live) setBoardIDs(current => ({ ...current, ...Object.fromEntries(pairs) }));
    });
    return () => { live = false; };
  }, [boardRoots, boardIDs]);
  const mapRoots = useMemo(() => mindMapRoots(library), [library]);
  useEffect(() => {
    const missing = mapRoots.filter(root => !mapIDs[root]);
    if (!missing.length) return;
    let live = true;
    void Promise.all(missing.map(async root => [root, await mapNoteID(root)] as const)).then(pairs => {
      if (live) setMapIDs(current => ({ ...current, ...Object.fromEntries(pairs) }));
    });
    return () => { live = false; };
  }, [mapRoots, mapIDs]);
  useEffect(() => {
    if (demo || !librarySettled || !persist.current) return;
    const live = library.filter(note => !isTrashed(note));
    const extras = extraWelcomeGuides(live);
    const key = extras.join(',');
    if (extras.length && welcomeCollapse.current !== key) {
      welcomeCollapse.current = key;
      void removeNotes(extras);
    }
    if (welcomeSeeded.current || library.some(note => note.partial)) return;
    const existing = live.find(note => isWelcomeNote(note));
    welcomeSeeded.current = true;
    if (existing) {
      if (isStockWelcome(existing.body)) void persist.current(existing, welcomeMarkdown);
      return;
    }
    if (!seedsWelcome(library)) return;
    const note = noteFromFields(WELCOME_ID, 'Welcome to Dear.md', welcomeMarkdown, Date.now(), false);
    void persist.current(note, welcomeMarkdown);
  }, [demo, librarySettled, library]);
  const mindMapMergeKey = useRef('');
  useEffect(() => {
    if (demo || !librarySettled || !persist.current) return;
    if (library.some(note => note.partial && note.kind === 'mindmap')) return;
    if (mapRoots.some(root => !mapIDs[root])) return;
    const maps: MergeMap[] = [];
    const folderSet = new Set<string>(mapRoots);
    for (const note of library) {
      if (note.partial) continue;
      const doc = parseMap(note.body);
      if (!doc) continue;
      const trashed = isTrashed(note);
      const top = trashed ? '_Trash' : (note.folder.split('/')[0] ?? '');
      if (trashed && doc.home) folderSet.add(doc.home.split('/')[0] ?? '');
      maps.push({ id: note.id, folder: top, rank: doc.rank ?? '', home: doc.home ?? '', trashed, modified: note.modified });
    }
    const folders = [...folderSet].filter(Boolean).sort();
    const plan = planMindMapMerge(folders, maps, mapIDs);
    if (!plan) return;
    const key = JSON.stringify(plan);
    if (mindMapMergeKey.current === key) return;
    mindMapMergeKey.current = key;
    const save = persist.current;
    void (async () => {
      try {
        const working = notesRef.current.map(note => ({ ...note }));
        let movedCount = 0;
        for (const move of plan.moves) {
          const note = notesRef.current.find(item => item.id === move.id);
          if (!note || note.partial) continue;
          const body = rerankedMap(draftsRef.current[note.id] ?? note.body, move.rank) ?? (draftsRef.current[note.id] ?? note.body);
          const base = (note.path.split('/').pop() || defaultMapName).replace(/\.md$/i, '');
          const path = uniquePath(working.filter(item => item.id !== note.id), move.toFolder, base);
          const index = working.findIndex(item => item.id === note.id);
          if (index >= 0) working[index] = { ...working[index], path };
          await save({ ...note, path }, body);
          movedCount++;
        }
        let rehomedCount = 0;
        for (const rehome of plan.rehomes) {
          const note = notesRef.current.find(item => item.id === rehome.id);
          if (!note || note.partial) continue;
          const body = closedMap(draftsRef.current[note.id] ?? note.body, rehome.home);
          if (!body) continue;
          await save(note, body);
          rehomedCount++;
        }
        try {
          const primaryKey = `dear.mindmap.tab.${plan.primary}`;
          if (!localStorage.getItem(primaryKey)) {
            for (const folder of plan.removeFolders) {
              const saved = localStorage.getItem(`dear.mindmap.tab.${folder}`);
              if (saved) { localStorage.setItem(primaryKey, saved); break; }
            }
          }
        } catch { /* private mode keeps no tab */ }
        if (plan.removeFolders.includes(filterRef.current.split('/')[0] ?? '')) {
          setFilter(plan.primary);
        }
        if (movedCount > 0 || rehomedCount > 0 || plan.removeFolders.length > 0) {
          console.info(`[mindmap] Merged mind map integrations: moved ${movedCount} maps, rehomed ${rehomedCount} trashed maps, removed ${plan.removeFolders.length} entries`);
        }
      } catch {
        mindMapMergeKey.current = '';
      }
    })();
  }, [demo, librarySettled, library, mapRoots, mapIDs]);
  useEffect(() => { listRef.current?.scrollTo(0, 0); setPicked([]); anchorRef.current = ''; }, [filter, query]);
  selectedRef.current = selected;
  pickedRef.current = picked;
  filterRef.current = filter;
  queryRef.current = query;
  watchRows.current = ids => { visibleIds.current = ids; wakeBodies.current(); };
  const active = demo || connected || showGate;
  useEffect(() => {
    if (!showGate) return;
    setFilter('all');
    setQuery('');
    setPage('note');
    selectedRef.current = demoNotes[0].id;
    setSelected(demoNotes[0].id);
  }, [showGate]);
  const current = library.find(note => note.id === selected);
  useEffect(() => {
    if (!titleFocus.current) setTitleDraft(current && current.title !== 'Untitled' ? current.title : '');
  }, [current?.id, current?.title]);
  const integrationFolders = useMemo(() => {
    const synced = appearance.integrationFolders ?? [];
    const folders = library.filter(note => !isTrashed(note)).map(note => note.folder);
    const discovered = [...skillRoots(folders), ...githubRoots(folders), ...gitlabRoots(folders), ...accountRoots(folders), ...raindropRoots(folders), ...houseRoots(folders), ...countdownRoots(folders), ...topTenRoots(folders), ...giftsRoots(folders), ...songRoots(folders), ...lightrRoots(folders), ...inspirationRoots(folders), ...readwiseRoots(folders), ...kanbanRoots(library), ...mapRoots];
    const base = demo || showGate ? ['Skills', ...synced] : synced;
    return [...new Set([...base, ...discovered])];
  }, [demo, showGate, appearance.integrationFolders, library, mapRoots]);
  /** The integration folder whose list is showing, keyed by its top folder. Tile and board views order themselves. */
  const sortFolder = useMemo(() => {
    const folder = filter.startsWith('folder:') ? filter.slice(7) : '';
    const top = folder.split('/')[0];
    if (!top || !integrationFolders.includes(top)) return undefined;
    const tiled = [isAccountsFolder, isHouseFolder, isCountdownFolder, isTopTenFolder, isGiftsFolder, isSongsFolder, isLightrFolder, isPromptsFolder, isRecipesFolder, isInspirationFolder].some(test => test(folder, integrationFolders)) || isKanbanFolder(folder, library) || isMindMapFolder(folder, library);
    return tiled ? undefined : top;
  }, [filter, integrationFolders, library]);
  const folderSort = sortFolder ? folderSorts[sortFolder] ?? defaultFolderSort : undefined;
  useEffect(() => {
    if (!semanticEnabled) {
      setSemanticMode(false);
      setSemanticHits([]);
      setSemanticStatus('');
      return;
    }
    let cancelled = false;
    setSemanticStatus('Indexing on this device…');
    void semanticIndex.reconcile(library, semanticEmbedder, (done, total) => {
      if (!cancelled) setSemanticStatus(`Indexing ${done}/${total} on this device…`);
    }).then(() => {
      if (!cancelled) {
        setSemanticVersion(v => v + 1);
        setSemanticStatus(`${semanticIndex.size} ${semanticIndex.size === 1 ? 'note' : 'notes'} indexed locally`);
      }
    }).catch(() => {
      if (!cancelled) setSemanticStatus('Could not load on-device model');
    });
    return () => { cancelled = true; };
  }, [semanticEnabled, library, semanticIndex, semanticEmbedder]);

  useEffect(() => {
    if (!semanticEnabled || !semanticMode || !query.trim()) {
      setSemanticHits([]);
      return;
    }
    let cancelled = false;
    const timer = window.setTimeout(() => {
      void semanticEmbedder.embed(query.trim()).then(vec => {
        if (!cancelled) setSemanticHits(semanticIndex.search(vec, library));
      }).catch(() => {
        if (!cancelled) setSemanticHits([]);
      });
    }, 180);
    return () => { cancelled = true; window.clearTimeout(timer); };
  }, [semanticEnabled, semanticMode, query, library, semanticVersion, semanticIndex, semanticEmbedder]);

  const visible = useMemo(() => {
    if (semanticEnabled && semanticMode && query.trim()) {
      const allowed = new Set(library.filter(note => inView(note, filter, '', integrationFolders)).map(n => n.id));
      return semanticHits.map(hit => hit.note).filter(note => allowed.has(note.id));
    }
    const list = library.filter(note => inView(note, filter, query, integrationFolders));
    const folder = filter.startsWith('folder:') ? filter.slice(7) : '';
    const shown = isSkillsFolder(folder, integrationFolders) ? list.filter(isSkillRootNote) : list;
    return folderSort ? sortIntegrationNotes(shown, folderSort, sortDirection, linkDates.current) : shown.sort(sortByDirection(sortDirection));
  }, [library, filter, query, integrationFolders, folderSort, sortDirection, semanticEnabled, semanticMode, semanticHits]);
  const folders = useMemo(() => {
    const fromNotes = library.filter(note => !isTrashed(note) && !isIntegrationNote(note, integrationFolders)).flatMap(({ folder }) => {
      const parts = folder ? folder.split('/') : [];
      return parts.map((_, i) => parts.slice(0, i + 1).join('/'));
    });
    const named = (appearance.userFolders ?? []).filter(folder => folderName(folder) === folder && !integrationFolders.includes(folder.split('/')[0]));
    return [...new Set([...fromNotes, ...named])].sort((a, b) => a.localeCompare(b));
  }, [library, integrationFolders, appearance.userFolders]);
  const tags = useMemo(() => generalTags(library, integrationFolders), [library, integrationFolders]);
  const choose = (id: string, event: { shiftKey: boolean; metaKey: boolean; ctrlKey: boolean }) => {
    if (event.metaKey || event.ctrlKey) {
      setPicked(current => current.includes(id) ? current.filter(item => item !== id) : [...current, id]);
      anchorRef.current = id;
      return;
    }
    const ids = event.shiftKey && anchorRef.current ? rangeIDs(visible.map(note => note.id), anchorRef.current, id) : [id];
    if (!event.shiftKey) anchorRef.current = id;
    setPicked(ids);
    if (!event.shiftKey) open(id);
  };
  const open = (id: string) => { selectedRef.current = id; setSelected(id); setPage('note'); wakeBodies.current(); try { localStorage.setItem('dear.lastNote', id); } catch { /* The note still opens when storage is blocked. */ } };
  const pendingOpen = useRef(linkedNote);
  const restoredLast = useRef(false);
  useEffect(() => {
    if (restoredLast.current || sampleStart || pendingOpen.current || selectedRef.current || !notes.length) return;
    restoredLast.current = true;
    let saved = '';
    try { saved = localStorage.getItem('dear.lastNote') || ''; } catch { return; }
    if (saved && notes.some(note => note.id === saved)) open(saved);
  }, [notes]);
  useEffect(() => {
    if (!connected || !pendingOpen.current) return;
    const id = findLinkedNote(library.map(note => note.id), pendingOpen.current);
    // A cached library can miss a new note; wait for the full load before giving up.
    if (!id && !librarySettled) return;
    pendingOpen.current = undefined;
    clearOpenRequest(sessionJar);
    if (id) open(id);
  }, [connected, librarySettled, library]);
  const removeNotes = async (ids: string[]) => {
    const unique = [...new Set(ids)].filter(Boolean);
    const extra = unique.flatMap(id => {
      const note = notesRef.current.find(item => item.id === id);
      return note && isSkillRootNote(note) ? skillCompanions(note, notesRef.current).map(file => file.id) : [];
    });
    const targets = [...new Set([...unique, ...extra])].flatMap(id => {
      const note = notesRef.current.find(item => item.id === id);
      return note ? [note] : [];
    });
    if (!targets.length) return;
    const forever = targets.every(isTrashed);
    try {
      if (demo) {
        if (forever) setGone(current => [...new Set([...current, ...targets.map(note => note.id)])]);
        else setTrashedDemo(current => [...new Set([...current, ...targets.filter(note => !isTrashed(note)).map(note => note.id)])]);
      } else if (forever) {
        for (const note of targets) await erase.current?.(note.id);
      } else {
        const working = [...notesRef.current];
        for (const note of targets) {
          if (isTrashed(note)) continue;
          const loaded = note.partial ? await load.current?.(note.id) : note;
          if (!loaded) continue;
          const path = trashPath(working, loaded);
          const index = working.findIndex(item => item.id === loaded.id);
          if (index >= 0) working[index] = { ...working[index], path };
          const text = draftsRef.current[loaded.id] ?? loaded.body;
          const tag = draftBase.current[loaded.id]?.tag ?? loaded.changeTag;
          const moved = { ...loaded, path, ...(tag ? { changeTag: tag } : {}) };
          try {
            await persist.current?.(moved, text);
          } catch (error) {
            if (errorCode(error) !== 'CONFLICT') throw error;
            const server = await load.current?.(loaded.id);
            if (!server) throw error;
            await persist.current?.({ ...server, path }, text);
          }
          if (draftsRef.current[loaded.id] === text) {
            const next = { ...draftsRef.current };
            delete next[loaded.id];
            delete draftBase.current[loaded.id];
            draftsRef.current = next;
            setDrafts(next);
          }
        }
      }
      setPicked(current => current.filter(id => !unique.includes(id)));
      if (unique.includes(selectedRef.current)) { selectedRef.current = ''; setSelected(''); setPage('library'); }
      const count = targets.length;
      setStatus(forever ? (count === 1 ? 'Deleted' : `Deleted ${count} notes`) : (count === 1 ? 'Moved to Trash' : `Moved ${count} notes to Trash`));
    } catch {
      setStatus(forever ? 'Could not delete the notes. Try again.' : 'Could not move the notes to Trash. Try again.');
    }
  };
  deleteShortcut.current = () => { void removeNotes(picked.length ? picked : selected ? [selected] : []); };
  const moveNotes = async (ids: string[], folder: string) => {
    const targets = [...new Set(ids)].flatMap(id => {
      const note = notesRef.current.find(item => item.id === id);
      return note && note.folder !== folder ? [note] : [];
    });
    if (!targets.length) return;
    const label = targets.length === 1 ? `Moved to ${folder}` : `Moved ${targets.length} notes to ${folder}`;
    if (demo) {
      setTrashedDemo(current => current.filter(id => !targets.some(note => note.id === id)));
      setMoved(current => {
        const next = { ...current };
        const working = notesRef.current.map(note => ({ ...note }));
        for (const note of targets) {
          const base = (note.path.split('/').pop() || 'Untitled').replace(/\.md$/i, '');
          const path = uniquePath(working.filter(item => item.id !== note.id), folder, base);
          next[note.id] = path;
          const index = working.findIndex(item => item.id === note.id);
          if (index >= 0) working[index] = { ...working[index], path };
        }
        return next;
      });
      setStatus(label);
      return;
    }
    if (!persist.current) return;
    try {
      const working = notesRef.current.map(note => ({ ...note }));
      for (const note of targets) {
        const loaded = note.partial ? await load.current?.(note.id) : note;
        if (!loaded) continue;
        const text = draftsRef.current[loaded.id] ?? loaded.body;
        const base = (loaded.path.split('/').pop() || 'Untitled').replace(/\.md$/i, '');
        const path = uniquePath(working.filter(item => item.id !== loaded.id), folder, base);
        const index = working.findIndex(item => item.id === loaded.id);
        if (index >= 0) working[index] = { ...working[index], path };
        await persist.current({ ...loaded, path }, text);
        if (draftsRef.current[loaded.id] === text) {
          const next = { ...draftsRef.current };
          delete next[loaded.id];
          delete draftBase.current[loaded.id];
          draftsRef.current = next;
          setDrafts(next);
        }
      }
      setStatus(label);
    } catch {
      setStatus('Could not move the notes. Try again.');
    }
  };
  const addFolder = (raw: string) => {
    const name = folderName(raw);
    if (!name) return;
    const existing = folders.find(folder => folder.toLowerCase() === name.toLowerCase());
    if (!existing) {
      const next = [...(appearance.userFolders ?? []), name].sort((a, b) => a.localeCompare(b));
      changeAppearance({ ...appearance, userFolders: next });
    }
    setNamingFolder(false);
    setFolderDraft('');
    show(existing ? `folder:${existing}` : `folder:${name}`);
  };
  const show = (id: string) => { setFilter(id); setQuery(''); setPage('library'); };
  const startAppleSignIn = () => {
    const button = document.getElementById(appleMountID)?.querySelector<HTMLElement>('.apple-auth-button');
    if (!button?.onclick) {
      setStatus('Apple sign-in is still connecting. Try again in a moment.');
      return;
    }
    clearLegacyCloudCookie(containerID);
    setStatus(signInTagline);
    button.click();
  };
  const hasDraft = !!current && Object.hasOwn(drafts, current.id);
  const body = current ? hasDraft ? drafts[current.id] : current.body : '';
  const look = chromeStyle(appearance);
  const blood = useMemo(() => flatChrome(appearance) ? resolveFlat(appearance, dark) : undefined, [appearance, dark]);
  const theme = useMemo(() => blood ?? resolveTheme(appearance, dark), [blood, appearance, dark]);
  const style = {
    ...Object.fromEntries(colors.map(key => [`--dear-${key}`, theme[key]])),
    '--dear-accent-ink': adjustForContrast(theme.accent, theme.background, dark),
    '--dear-on-accent': onColor(theme.accent),
    ...(blood ? Object.fromEntries(chromeKeys.map(key => [`--blood-${key}`, blood[key]])) : {}),
    ...Object.fromEntries(Object.entries(themeSyntaxColors(theme)).map(([role, color]) => [`--dear-tok-${role}`, color])),
    '--editor-font': ({ System: 'system-ui', Serif: 'Georgia, serif', Mono: 'ui-monospace, monospace' } as Record<string, string>)[appearance.fontName] ?? `"${appearance.fontName}", system-ui`,
    '--editor-size': `${appearance.fontSize}px`, '--editor-spacing': `${appearance.lineSpacing}px`,
    '--pane-sidebar': `${sidebarWidth}px`,
    '--pane-list': `${listWidth}px`,
    '--menu-opacity': reduceTransparency ? '1' : `${sectionOpacity(appearance) / 100}`,
    '--editor-opacity': reduceTransparency || opacityScope(appearance) === 'menus' ? '1' : `${sectionOpacity(appearance) / 100}`,
    '--canvas-opacity': reduceTransparency ? '1' : `${sectionOpacity(appearance) / 100}`,
    colorScheme: theme.isDark ? 'dark' : 'light',
  } as CSSProperties;
  const changeAppearance = (value: Appearance) => {
    setAppearance(value);
    if (demo) cacheAppearance(value, true);
    if (!connected) return;
    pendingAppearance.current = value;
    setAppearanceStatus('Saving appearance...');
  };
  useEffect(() => {
    if (!pendingAppearance.current || !connected) return;
    const timer = setTimeout(() => refresh.current(), 400);
    return () => clearTimeout(timer);
  }, [appearance, connected]);
  const onSourceKey = (event: ReactKeyboardEvent<HTMLTextAreaElement>) => {
    if (event.key === 'Tab' && !event.altKey && !event.metaKey && !event.ctrlKey && !event.nativeEvent.isComposing) {
      const field = event.currentTarget;
      const start = field.selectionStart ?? 0;
      if (start === (field.selectionEnd ?? start)) {
        const next = indentList(field.value, start, event.shiftKey);
        if (next) {
          event.preventDefault();
          editSource(next.text);
          requestAnimationFrame(() => { field.selectionStart = next.caret; field.selectionEnd = next.caret; });
          return;
        }
      }
    }
    if (event.key === 'Enter' && !event.shiftKey && !event.altKey && !event.metaKey && !event.ctrlKey && !event.nativeEvent.isComposing) {
      const field = event.currentTarget;
      const start = field.selectionStart ?? 0;
      if (start === (field.selectionEnd ?? start)) {
        const next = continueList(field.value, start);
        if (next) {
          event.preventDefault();
          editSource(next.text);
          requestAnimationFrame(() => { field.selectionStart = next.caret; field.selectionEnd = next.caret; });
          return;
        }
      }
    }
    if ((event.key !== 'Backspace' && event.key !== 'Delete') || event.altKey || event.metaKey || event.ctrlKey) return;
    const field = event.currentTarget;
    let start = field.selectionStart ?? 0;
    let end = field.selectionEnd ?? start;
    if (start === end) {
      if (event.key === 'Backspace') { if (!start) return; start -= 1; }
      else { if (end >= field.value.length) return; end += 1; }
    }
    const span = expandImageSpan(field.value, start, end);
    if (span.start === start && span.end === end) return;
    event.preventDefault();
    editSource(field.value.slice(0, span.start) + field.value.slice(span.end));
    const caret = span.start;
    requestAnimationFrame(() => { field.selectionStart = caret; field.selectionEnd = caret; });
  };
  /** Every lane of every board, for sending selected lines as cards. */
  const sendTargets = (): SendTarget[] => boardRoots.flatMap(folder => {
    const note = boardNoteIn(library, folder, boardIDs[folder]);
    const doc = note && !note.partial ? parseBoard(note.body) : undefined;
    return note && doc ? sortedLanes(doc).map(lane => ({ folder, board: note.id.toUpperCase(), doc, lane })) : [];
  });
  const sendToBoard = (text: string, target: SendTarget) => {
    if (!current) return;
    const titles = selectionTitles(text);
    if (!titles.length) { setStatus('Nothing to send'); return; }
    const after = placeCards(target.doc, kanbanStore.cards(target.board)).get(target.lane.id)?.at(-1)?.rank ?? null;
    for (const card of selectionCards(target.board, target.lane.id, after, titles, sourceLink(current.title), Date.now())) kanbanStore.change(card);
    setStatus(`${titles.length} ${titles.length === 1 ? 'card' : 'cards'} sent to ${target.folder} / ${target.lane.name}`);
  };
  /** Right-clicking selected text offers Copy and a Send to item for each board lane. */
  const onSelectionMenu = (event: ReactMouseEvent<HTMLElement>, text: string) => {
    if (event.defaultPrevented || !text.trim() || !current || current.partial) return;
    const targets = sendTargets();
    if (!targets.length) return;
    event.preventDefault();
    setSendMenu({ x: event.clientX, y: event.clientY, text, targets });
  };
  const onSourceMenu = (event: ReactMouseEvent<HTMLTextAreaElement>) => {
    const field = event.currentTarget;
    const start = field.selectionStart ?? 0;
    const end = field.selectionEnd ?? start;
    const from = start === end ? Math.max(0, start - 1) : start;
    const to = start === end ? Math.min(field.value.length, start + 1) : end;
    const span = expandImageSpan(field.value, from, to);
    if (span.start === from && span.end === to) {
      if (start !== end) onSelectionMenu(event, field.value.slice(start, end));
      return;
    }
    event.preventDefault();
    openImageMenu(event.clientX, event.clientY, getComputedStyle(field), () => {
      editSource(field.value.slice(0, span.start) + field.value.slice(span.end));
    });
  };
  const pasteImages = (data: DataTransfer | null, event: { preventDefault(): void; currentTarget: HTMLTextAreaElement }) => {
    const text = data?.getData('text/plain') ?? '';
    const files = imageFiles(data);
    const field = event.currentTarget;
    if (imagePasteWins(text, files)) {
      event.preventDefault();
      const start = field.selectionStart ?? field.value.length;
      const end = field.selectionEnd ?? start;
      const currentBody = field.value;
      void markdownForImageFiles(files).then(markdown => {
        if (markdown) editSource(currentBody.slice(0, start) + markdown + currentBody.slice(end));
      });
      return;
    }
    if (openRepo || openDev || !text) return;
    const start = field.selectionStart ?? field.value.length;
    if (caretInsideFence(field.value, start)) return;
    const wrapped = pastedCodeMarkdown(text);
    if (!wrapped) return;
    event.preventDefault();
    const end = field.selectionEnd ?? start;
    const prefix = start > 0 && field.value[start - 1] !== '\n' ? '\n' : '';
    const suffix = end < field.value.length && field.value[end] !== '\n' ? '\n' : '';
    field.setSelectionRange(start, end);
    const inserted = prefix + wrapped + suffix;
    if (!document.execCommand('insertText', false, inserted)) {
      editSource(field.value.slice(0, start) + inserted + field.value.slice(end));
      const caret = start + inserted.length;
      requestAnimationFrame(() => { field.selectionStart = caret; field.selectionEnd = caret; });
    }
  };
  const editDraft = (value: string) => {
    if (!current || current.partial) return;
    editNoteDraft(current, value);
  };
  const editNoteDraft = (note: Note, value: string) => {
    if (note.partial) return;
    setTyping(true);
    window.clearTimeout(typingTimer.current);
    typingTimer.current = window.setTimeout(() => setTyping(false), 1200);
    if (!Object.hasOwn(draftsRef.current, note.id)) draftBase.current[note.id] ??= { tag: note.changeTag, body: note.body };
    const next = { ...draftsRef.current };
    if (value === draftBase.current[note.id]?.body && !flushing.current.has(note.id)) { delete next[note.id]; delete draftBase.current[note.id]; }
    else next[note.id] = value;
    draftsRef.current = next; setDrafts(next);
  };
  const flushing = useRef(new Set<string>());
  const dropDraft = (id: string, text: string) => {
    if (draftsRef.current[id] !== text) return false;
    const next = { ...draftsRef.current }; delete next[id]; delete draftBase.current[id];
    draftsRef.current = next; setDrafts(next);
    return true;
  };
  // Autosave one note. Mirrors the native Conflict rules: if only this tab changed, send it; if another device also
  // changed the text, keep what is being typed here and save the other device's version as a "(conflict copy)" note.
  const flush = async (id: string) => {
    if (demo || !persist.current || flushing.current.has(id)) return;
    flushing.current.add(id);
    setSaving(true);
    try {
      for (let attempt = 0; attempt < 5 && Object.hasOwn(draftsRef.current, id); attempt++) {
        const text = draftsRef.current[id], base = draftBase.current[id];
        const note = notesRef.current.find(candidate => candidate.id === id);
        if (!note || note.partial || !base) return;
        try {
          const saved = await persist.current({ ...note, changeTag: base.tag }, text);
          if (!saved) return;
          if (!dropDraft(id, text)) draftBase.current[id] = { tag: saved.changeTag, body: text };
          setStatus('Saved to iCloud');
          continue;
        } catch (error) {
          if (errorCode(error) !== 'CONFLICT') throw error;
        }
        const server = await load.current?.(id);
        if (!server) { setStatus('This note was deleted on another device. Download your text to keep it.'); return; }
        if (server.body !== base.body && server.body !== text) {
          const copy = noteFromFields(crypto.randomUUID().toUpperCase(), uniquePath(notesRef.current, server.folder, `${server.title.replace(/[/:\\?*"<>|]/g, '-').replace(/^[. ]+|[. ]+$/g, '').slice(0, 60) || 'Untitled'} (conflict copy)`),
            '', Date.now(), false);
          await persist.current(copy, conflictCopy(server.body));
          setStatus('Also edited on another device: that version was saved as a conflict copy.');
        }
        draftBase.current[id] = { tag: server.changeTag, body: server.body };
      }
    } catch (error) {
      const code = errorCode(error);
      setStatus(['AUTHENTICATION_REQUIRED', 'NOT_AUTHENTICATED', 'AUTHENTICATION_FAILED'].includes(code)
        ? 'iCloud session expired. Download your edits, then reload to sign in again.' : 'Could not save to iCloud. Retrying when you edit again.');
    } finally { flushing.current.delete(id); setSaving(flushing.current.size > 0); }
  };
  useEffect(() => {
    if (demo || !connected) return;
    const ids = Object.keys(drafts).filter(id => !flushing.current.has(id));
    if (!ids.length) return;
    const timer = setTimeout(() => ids.forEach(id => void flush(id)), 700);
    return () => clearTimeout(timer);
  });
  const format = (action: Format) => {
    if (!current || current.partial) return;
    if (rendered) { renderedEditor.current?.perform(action); return; }
    const input = editor.current;
    if (!input) return;
    const edit = formatMarkdown(input.value, input.selectionStart, input.selectionEnd, action);
    editSource(edit.text);
    requestAnimationFrame(() => { if (editor.current === input) { input.focus(); input.setSelectionRange(edit.start, edit.end); } });
  };
  formatShortcut.current = format;
  saveShortcut.current = () => Object.keys(draftsRef.current).forEach(id => void flush(id));
  const openDocs = async () => {
    const existing = notesRef.current.find(note => !isTrashed(note) && isWelcomeNote(note))
      ?? notesRef.current.find(note => isWelcomeNote(note));
    if (demo || !persist.current) {
      const note = existing ?? noteFromFields(WELCOME_ID, 'Welcome to Dear.md', welcomeMarkdown, Date.now(), false);
      setSampleDocs(note);
      open(note.id);
      return;
    }
    if (existing && !isStockWelcome(existing.body)) { open(existing.id); return; }
    const base = existing ?? noteFromFields(WELCOME_ID, 'Welcome to Dear.md', welcomeMarkdown, Date.now(), false);
    const saved = await persist.current(isStockWelcome(base.body) || !existing ? { ...base, body: welcomeMarkdown } : base, welcomeMarkdown);
    if (saved) open(saved.id);
  };
  const integrationFolder = (id: Exclude<HomeBubble['id'], 'note'>) => {
    const tops = [...new Set(library.map(note => note.folder.split('/')[0]).filter(Boolean))];
    const match = (pattern: RegExp) => tops.find(folder => pattern.test(folder));
    if (id === 'github') return match(/^GitHub(?: \d+)?$/);
    if (id === 'gitlab') return match(/^GitLab(?: \d+)?$/);
    if (id === 'dev') return match(/^Dev(?: \d+)?$/);
    if (id === 'skills') return match(/^Skills(?: \d+)?$/);
    if (id === 'raindrop') return integrationFolders.find(isRaindropRoot) ?? match(/^Raindrop(?: \d+)?$/);
    if (id === 'house') return match(/^House(?: \d+)?$/);
    if (id === 'countdown') return match(/^Countdown(?: \d+)?$/);
    if (id === 'topten') return tops.find(isTopTenRoot);
    if (id === 'gifts') return match(/^Gifts(?: \d+)?$/);
    if (id === 'songs') return match(/^Songs(?: \d+)?$/);
    if (id === 'lightr') return match(/^Lightr(?: \d+)?$/);
    if (id === 'inspiration') return match(/^Inspiration(?: \d+)?$/);
    if (id === 'readwise') return integrationFolders.find(isReadwiseRoot);
    // A Prompts folder from the old starter set is an ordinary folder until the integration is added.
    if (id === 'prompts') return integrationFolders.find(isPromptsRoot);
    if (id === 'recipes') return integrationFolders.find(isRecipesRoot);
    if (id === 'mindmap') return mapRoots[0];
    if (id === 'kanban' || id === 'vault' || id === 'wordpress') return undefined;
    return match(/^Accounts(?: \d+)?$/);
  };
  const createAccounts = async () => {
    if (!persist.current) return;
    for (const title of ['Power', 'Water', 'Mortgage/Rent', 'Gym', 'Internet']) {
      const body = accountBody({ name: title, provider: '', account: '', signin: '', autopay: false, bill: '' });
      const note = noteFromFields(crypto.randomUUID().toUpperCase(), `Accounts/${accountFileBase(title)}.md`, body, Date.now(), false);
      await persist.current(note, body);
    }
    setAddIntegration(null);
    show('folder:Accounts');
  };
  const createHouse = async () => {
    if (!persist.current) return;
    const done = todayISO();
    let libraryNotes = notesRef.current;
    setStatus('Creating chores...');
    try {
      for (const chore of houseChores) {
        const text = houseBody({ ...chore, done });
        const path = uniquePath(libraryNotes, 'House', houseFileBase(chore.name));
        const note = noteFromFields(crypto.randomUUID().toUpperCase(), path, text, Date.now(), false);
        libraryNotes = [...libraryNotes, note];
        await persist.current(note, text);
      }
      setAddIntegration(null);
      show('folder:House');
    } catch {
      setStatus('Could not create the chores in iCloud. Try again.');
    }
  };
  /** Adds the starter lists that are not there yet, so adding Top 10 again never makes a second copy. */
  const createTopTen = async () => {
    if (!persist.current) return;
    const folder = integrationFolder('topten') ?? topTenFolder;
    let libraryNotes = notesRef.current;
    const existing = libraryNotes.filter(note => !isTrashed(note) && note.folder.split('/')[0] === folder).map(note => note.title);
    setStatus('Creating Top 10 lists...');
    try {
      for (const topic of topTenMissing(existing)) {
        const text = topTenBody(topic);
        const path = uniquePath(libraryNotes, folder, topTenFileBase(topic));
        const note = noteFromFields(crypto.randomUUID().toUpperCase(), path, text, Date.now(), false);
        libraryNotes = [...libraryNotes, note];
        await persist.current(note, text);
      }
      setAddIntegration(null);
      show(`folder:${folder}`);
    } catch {
      setStatus('Could not create the Top 10 lists in iCloud. Try again.');
    }
  };
  /** A board has no notes to leave behind, so removing it moves its board note, and with it the cards, to the Trash. */
  const removeBoard = async (folder: string) => {
    const ids = library.filter(note => !isTrashed(note) && (note.folder === folder || note.folder.startsWith(`${folder}/`)) && (isBoardListing(note) || isMapListing(note))).map(note => note.id);
    await removeNotes(ids);
    const synced = appearance.integrationFolders ?? [];
    if (synced.includes(folder)) changeAppearance({ ...appearance, integrationFolders: synced.filter(item => item !== folder) });
    if (filter === `folder:${folder}`) show('all');
  };
  /** GitHub and GitLab start as a folder under Integrations; the folder asks for the personal access token. */
  const addHostIntegration = (id: 'github' | 'gitlab') => {
    const folder = id === 'github' ? 'GitHub' : 'GitLab';
    const icon = id === 'github' ? 'code' : 'git-branch';
    changeAppearance({ ...appearance, folderIcons: { ...appearance.folderIcons, [folder]: appearance.folderIcons?.[folder] ?? icon }, integrationFolders: [...new Set([...(appearance.integrationFolders ?? []), folder])] });
    setAddIntegration(null);
    show(`folder:${folder}`);
  };
  /** Raindrop starts as an empty folder under Integrations; the folder asks for the Test token, then fills on the first sync. */
  const addRaindrop = () => {
    const folder = 'Raindrop';
    changeAppearance({ ...appearance, folderIcons: { ...appearance.folderIcons, [folder]: appearance.folderIcons?.[folder] ?? 'bookmark' }, integrationFolders: [...new Set([...(appearance.integrationFolders ?? []), folder])] });
    setAddIntegration(null);
    show(`folder:${folder}`);
  };
  /** Readwise starts as a folder under Integrations; the folder asks for the access token and syncs. */
  const addReadwiseIntegration = () => {
    const folder = readwiseFolder;
    changeAppearance({ ...appearance, folderIcons: { ...appearance.folderIcons, [folder]: appearance.folderIcons?.[folder] ?? readwiseIcon }, integrationFolders: [...new Set([...(appearance.integrationFolders ?? []), folder])] });
    setAddIntegration(null);
    show(`folder:${folder}`);
  };
  const createKanban = async () => {
    if (!persist.current) return;
    const name = folderName(kanbanName);
    if (!name) { setKanbanError('Enter a board name.'); return; }
    if (library.some(note => !isTrashed(note) && (note.folder === name || note.folder.startsWith(`${name}/`)))) { setKanbanError('A folder with this name already exists.'); return; }
    const text = boardBody(freshDoc(name));
    const note = noteFromFields(await boardNoteID(name), `${name}/Board.md`, text, Date.now(), false);
    setStatus('Creating board...');
    try {
      await persist.current(note, text);
      changeAppearance({ ...appearance, folderIcons: { ...appearance.folderIcons, [name]: 'file-text' }, integrationFolders: [...new Set([...(appearance.integrationFolders ?? []), name])] });
      setAddIntegration(null);
      setKanbanName('');
      setKanbanError('');
      show(`folder:${name}`);
    } catch (error) {
      if (errorCode(error) === 'CONFLICT' || errorCode(error) === 'SERVER_RECORD_CHANGED') { setAddIntegration(null); show(`folder:${name}`); return; }
      setStatus('Could not create the board in iCloud. Try again.');
    }
  };
  const createMindMap = async () => {
    if (!persist.current) return;
    const name = folderName(mapName);
    if (!name) { setMapError('Enter a map name.'); return; }
    if (library.some(note => !isTrashed(note) && (note.folder === name || note.folder.startsWith(`${name}/`)))) { setMapError('A folder with this name already exists.'); return; }
    const text = mapBody(freshMap(name));
    const note = noteFromFields(await mapNoteID(name), `${name}/${defaultMapName}.md`, text, Date.now(), false);
    setStatus('Creating mind map...');
    try {
      await persist.current(note, text);
      for (const node of await seedNodes(note.id, Date.now())) mindMapStore.change(node);
      changeAppearance({ ...appearance, folderIcons: { ...appearance.folderIcons, [name]: 'lightbulb' }, integrationFolders: [...new Set([...(appearance.integrationFolders ?? []), name])] });
      setAddIntegration(null);
      setMapName('');
      setMapError('');
      show(`folder:${name}`);
    } catch (error) {
      if (errorCode(error) === 'CONFLICT' || errorCode(error) === 'SERVER_RECORD_CHANGED') { setAddIntegration(null); show(`folder:${name}`); return; }
      setStatus('Could not create the mind map in iCloud. Try again.');
    }
  };
  /** Renames a map by rewriting its heading. A newer map note on the server is renamed instead. */
  const renameMindMap = async (note: Note, name: string) => {
    const save = persist.current;
    if (!save) throw new Error('Not signed in');
    const attempt = async (base: Note) => {
      const body = renameMap(base.body, name);
      if (body) await save(base, body);
    };
    try {
      await attempt(note);
    } catch (error) {
      if (errorCode(error) !== 'CONFLICT') throw error;
      const server = await load.current?.(note.id);
      if (!server) throw error;
      await attempt(server);
    }
  };
  /** Saves a map note with a new body or path and returns it as saved. A newer copy on the server gets the same change instead. */
  const saveMapNote = async (note: Note, change: (body: string) => string | undefined, path?: string) => {
    const save = persist.current;
    if (!save) throw new Error('Not signed in');
    const attempt = async (base: Note) => {
      const body = change(base.body);
      return body !== undefined || path ? await save(path ? { ...base, path } : base, body ?? base.body) : base;
    };
    const loaded = note.partial ? await load.current?.(note.id) : note;
    if (!loaded) throw new Error('Map not loaded');
    try {
      return await attempt(loaded);
    } catch (error) {
      if (errorCode(error) !== 'CONFLICT') throw error;
      const server = await load.current?.(note.id);
      if (!server) throw error;
      return await attempt(server);
    }
  };
  /** Saves the text at a map's center, with its styles and line breaks. Its plain text is the map name, so the tab and sidebar follow. */
  const labelMindMap = (note: Note, label: string) => saveMapNote(note, body => relabelMap(body, label));
  /** A blank map at the end of the folder's tabs, named Mind Map or the next free number. */
  const createMapTab = async (folder: string) => {
    if (demo || !persist.current) return;
    const tabs = mapTabsIn(notesRef.current, folder, mapIDs[folder]);
    const name = newMapName(tabs.map(tab => tab.name));
    const text = mapBody({ ...freshMap(name), rank: newTabRank(tabs) });
    const note = noteFromFields(crypto.randomUUID().toUpperCase(), uniquePath(notesRef.current, folder, noteFileBase(name)), text, Date.now(), false);
    try {
      const saved = await persist.current(note, text);
      return saved?.id ?? note.id;
    } catch {
      setStatus('Could not create the map in iCloud. Try again.');
    }
  };
  /** Closing a tab moves its map, and with it the branches, to the Trash, remembering the folder so it can come back. */
  const closeMapTab = async (note: Note, folder: string) => {
    if (demo || !persist.current) return;
    try {
      await saveMapNote(note, body => closedMap(body, folder), trashPath(notesRef.current, note));
      setStatus('Moved to Trash');
    } catch {
      setStatus('Could not move the map to Trash. Try again.');
    }
  };
  /** A closed map goes back to the folder it was closed from, at its old place in the tabs. */
  const reopenMapTab = async (id: string) => {
    const note = notesRef.current.find(item => item.id === id);
    if (demo || !persist.current || !note) return;
    try {
      const loaded = note.partial ? await load.current?.(note.id) : note;
      const home = loaded ? parseMap(loaded.body)?.home : '';
      if (!loaded || !home) return;
      const base = (loaded.path.split('/').pop() || defaultMapName).replace(/\.md$/i, '');
      await saveMapNote(loaded, reopenedMap, uniquePath(notesRef.current.filter(item => item.id !== id), home, base));
    } catch {
      setStatus('Could not reopen the map. Try again.');
    }
  };
  const moveMapTab = async (folder: string, id: string, index: number) => {
    if (demo || !persist.current) return;
    const tabs = mapTabsIn(notesRef.current, folder, mapIDs[folder]);
    try {
      for (const change of reorderedTabs(tabs, mapIDs[folder] ?? '', id, index)) {
        const tab = tabs.find(item => item.id === change.id);
        if (tab) await saveMapNote(tab.note, body => rerankedMap(body, change.rank));
      }
    } catch {
      setStatus('Could not move the map tab. Try again.');
    }
  };
  const creating = useRef(false);
  const createNote = async (requested?: string) => {
    if (demo || !persist.current || creating.current) return;
    const folder = filter.startsWith('folder:') ? filter.slice(7) : '';
    if (isGithubFolder(folder, integrationFolders) || isGitlabFolder(folder, integrationFolders) || isDevFolder(folder, integrationFolders) || isAccountsFolder(folder, integrationFolders) || isHouseFolder(folder, integrationFolders) || isCountdownFolder(folder, integrationFolders) || isTopTenFolder(folder, integrationFolders) || isGiftsFolder(folder, integrationFolders) || isSongsFolder(folder, integrationFolders) || isLightrFolder(folder, integrationFolders) || isInspirationFolder(folder, integrationFolders) || isPromptsFolder(folder, integrationFolders) || isKanbanFolder(folder, library) || isMindMapFolder(folder, library)) return;
    const skills = isSkillsFolder(folder, integrationFolders);
    let path = uniquePath(library, folder);
    let text = '';
    if (skills) {
      const slug = skillSlug(requested ?? '');
      if (!slug) { setSkillError('Enter a name.'); return; }
      const taken = library.some(note => !isTrashed(note) && isSkillRootNote(note) && (skillName(note.body) === slug || note.path.split('/').pop()?.replace(/\.md$/i, '').toLowerCase() === slug));
      if (taken) { setSkillError('A skill with this name already exists.'); return; }
      path = uniquePath(library, folder, slug);
      text = skillScaffold(slug, slug);
      setSkillAsk(false);
      creating.current = true;
      const note = noteFromFields(crypto.randomUUID().toUpperCase(), path, text, Date.now(), false);
      setSaving(true); setStatus('Creating skill...');
      try {
        await persist.current(note, text);
        const taken = [...library, note];
        for (const file of skillTemplateFiles) {
          const filePath = skillNotePath(folder, slug, file.relative);
          const child = noteFromFields(crypto.randomUUID().toUpperCase(), filePath, file.body, Date.now(), false);
          await persist.current(child, file.body);
          taken.push(child);
        }
        if (filter === 'trash' || filter === 'pinned' || filter === 'tasks' || filter.startsWith('tag:')) setFilter('all');
        setQuery(''); open(note.id);
        setStatus('Skill created in iCloud');
      } catch { setStatus('Could not create the skill in iCloud. Try again.'); }
      finally { creating.current = false; setSaving(false); }
      return;
    } else {
      const name = (requested ?? '').trim().replace(/[\r\n]+/g, ' ');
      if (!name) { setNoteError('Enter a name.'); return; }
      path = uniquePath(library, folder, noteFileBase(name));
      text = isRecipesFolder(folder, integrationFolders) ? blankRecipe(name) : withTitle('', name);
      setNoteAsk(false);
    }
    // Upper-case UUID record names match the native apps' note IDs; no change tag means CloudKit creates, never overwrites.
    creating.current = true;
    const note = noteFromFields(crypto.randomUUID().toUpperCase(), path, text, Date.now(), false);
    setSaving(true); setStatus(skills ? 'Creating skill...' : 'Creating note...');
    try {
      await persist.current(note, text);
      if (filter === 'trash' || filter === 'pinned' || filter === 'tasks' || filter.startsWith('tag:')) setFilter('all');
      setQuery(''); open(note.id);
      if (isRecipesFolder(folder, integrationFolders)) setRecipeOpen(note.id);
      setStatus(skills ? 'Skill created in iCloud' : 'Note created in iCloud');
      requestAnimationFrame(() => (editor.current ?? renderedEditor.current)?.focus());
    } catch { setStatus(skills ? 'Could not create the skill in iCloud. Try again.' : 'Could not create the note in iCloud. Try again.'); }
    finally { creating.current = false; setSaving(false); }
  };
  const installSkill = async () => {
    if (demo || !persist.current || creating.current) return;
    const folder = filter.startsWith('folder:') ? filter.slice(7) : '';
    if (!isSkillsFolder(folder, integrationFolders)) return;
    const address = skillURL.trim();
    if (!address) { setSkillError('Paste a skill URL.'); return; }
    creating.current = true;
    setSaving(true); setStatus('Installing skill...'); setSkillError('');
    try {
      const installed = await installSkillFromURL(address);
      const taken = library.some(note => !isTrashed(note) && isSkillRootNote(note) && (skillName(note.body) === installed.name || note.path.split('/').pop()?.replace(/\.md$/i, '').toLowerCase() === installed.name.toLowerCase()));
      if (taken) { setSkillError('A skill with this name already exists.'); return; }
      const skillFile = installed.files.find(file => file.relative === 'SKILL.md');
      if (!skillFile) { setSkillError('That address does not contain a SKILL.md file.'); return; }
      const path = uniquePath(library, folder, installed.name);
      const note = noteFromFields(crypto.randomUUID().toUpperCase(), path, skillFile.body, Date.now(), false);
      await persist.current(note, skillFile.body);
      for (const file of installed.files) {
        if (file.relative === 'SKILL.md') continue;
        const child = noteFromFields(crypto.randomUUID().toUpperCase(), skillNotePath(folder, installed.name, file.relative), file.body, Date.now(), false);
        await persist.current(child, file.body);
      }
      setSkillAsk(false);
      setQuery(''); open(note.id);
      setStatus('Skill installed in iCloud');
    } catch (error) {
      setSkillError(error instanceof SkillInstallError || error instanceof Error ? error.message : 'The skill could not be installed.');
    } finally { creating.current = false; setSaving(false); }
  };
  const importSources = (files: readonly File[]) => files.map(file => ({
    path: file.webkitRelativePath || file.name,
    modified: file.lastModified,
    read: async () => new Uint8Array(await file.arrayBuffer()),
  }));
  /** Notes from other apps. A Paprika export chosen here goes to the recipe import, as if chosen on the Recipes board. */
  const runImport = async (list: FileList | null) => {
    const save = persist.current;
    if (demo || !save || importing || !list?.length) return;
    setImportAsk(false);
    setImporting('Reading files...');
    const files = [...list];
    const paprika = files.filter(file => isPaprikaFile(file.name));
    const rest = files.filter(file => !isPaprikaFile(file.name));
    let shown = '';
    try {
      const parts: string[] = [];
      if (rest.length) {
        const summary = await collectImport(importSources(rest));
        const known = new Set(notesRef.current.filter(note => !note.partial).map(note => note.body));
        const taken = [...notesRef.current];
        let added = 0, same = 0, failed = 0;
        for (const [index, item] of summary.notes.entries()) {
          if (known.has(item.body)) { same++; continue; }
          setImporting(`Importing ${index + 1} of ${summary.notes.length}...`);
          const draft = noteFromFields('', '', item.body, item.modified, false);
          const note = noteFromFields(crypto.randomUUID().toUpperCase(), uniquePath(taken, item.folder, noteFileBase(draft.title)), item.body, item.modified, false);
          try {
            await save(note, item.body, item.modified);
            taken.push(note);
            known.add(item.body);
            added++;
          } catch { failed++; }
        }
        parts.push(`Imported ${added} ${added === 1 ? 'note' : 'notes'}`);
        if (same) parts.push(`${same} already in Dear`);
        if (failed) parts.push(`${failed} could not be saved`);
        if (summary.left) parts.push(`${summary.left} large pictures or attachments left out (import on the Mac or iPhone to keep them)`);
        if (summary.recipes) parts.push(`${summary.recipes} Paprika ${summary.recipes === 1 ? 'recipe' : 'recipes'} inside the archive left out. Use Import from Paprika on the Recipes board for them`);
        if (added) shown = 'all';
      }
      if (paprika.length) {
        const recipes = await importRecipeFiles(paprika, save);
        parts.push(...recipes.parts);
        if (recipes.changed) shown = `folder:${recipes.root}`;
      }
      setStatus(`${parts.join('. ')}.`);
      if (shown) show(shown);
    } catch (error) {
      setStatus(error instanceof Error && error.message ? error.message : 'Could not read those files.');
    } finally {
      setImporting('');
      if (importFiles.current) importFiles.current.value = '';
      if (importFolderInput.current) importFolderInput.current.value = '';
    }
  };
  /** The Recipes board's Import from Paprika. */
  const runPaprikaImport = async (list: FileList | null) => {
    const save = persist.current;
    if (demo || !save || importing || !list?.length) return;
    setImporting('Reading recipes...');
    try {
      const recipes = await importRecipeFiles([...list], save);
      setStatus(`${recipes.parts.join('. ')}.`);
      if (recipes.changed) show(`folder:${recipes.root}`);
    } catch (error) {
      setStatus(error instanceof Error && error.message ? error.message : 'Could not read those files.');
    } finally {
      setImporting('');
      if (paprikaFiles.current) paprikaFiles.current.value = '';
    }
  };
  const askForSkill = () => { setSkillDraft(''); setSkillURL(''); setSkillError(''); setSkillAsk(true); };
  const askForNote = () => { setNoteDraft(''); setNoteError(''); setNoteAsk(true); };
  const renameCurrent = async () => {
    const note = notesRef.current.find(item => item.id === selectedRef.current);
    if (demo || !persist.current || !note || note.partial || isSkillsFolder(note.folder, integrationFolders) || isGithubFolder(note.folder, integrationFolders) || isGitlabFolder(note.folder, integrationFolders) || isDevFolder(note.folder, integrationFolders) || isAccountsFolder(note.folder, integrationFolders) || isHouseFolder(note.folder, integrationFolders) || isCountdownFolder(note.folder, integrationFolders) || isTopTenFolder(note.folder, integrationFolders) || isGiftsFolder(note.folder, integrationFolders) || isSongsFolder(note.folder, integrationFolders) || isLightrFolder(note.folder, integrationFolders) || isInspirationFolder(note.folder, integrationFolders) || isPromptsFolder(note.folder, integrationFolders) || isKanbanFolder(note.folder, library) || isMindMapFolder(note.folder, library)) return;
    const name = titleDraft.trim();
    if (!name || name === note.title) return;
    const text = withTitle(draftsRef.current[note.id] ?? note.body, name);
    const path = uniquePath(notesRef.current.filter(item => item.id !== note.id), note.folder, noteFileBase(name));
    const tag = draftBase.current[note.id]?.tag ?? note.changeTag;
    try {
      await persist.current({ ...note, path, ...(tag ? { changeTag: tag } : {}) }, text);
      if (Object.hasOwn(draftsRef.current, note.id)) {
        const next = { ...draftsRef.current };
        delete next[note.id];
        delete draftBase.current[note.id];
        draftsRef.current = next;
        setDrafts(next);
      }
      setTitleDraft(name);
    } catch {
      setStatus('Could not rename the note. Try again.');
    }
  };
  const blankAccount = (): AccountFields & { id?: string } => ({ name: '', provider: '', account: '', signin: '', autopay: false, bill: '' });
  const editAccount = (note: Note) => {
    if (note.partial) return;
    setAccountError('');
    setAccountForm({ ...accountFields(note.title, draftsRef.current[note.id] ?? note.body), id: note.id });
  };
  const saveAccount = async (event: FormEvent) => {
    event.preventDefault();
    const draft = accountForm;
    if (demo || !persist.current || !draft) return;
    const name = draft.name.trim();
    if (!name) { setAccountError('Enter a name.'); return; }
    const folder = filter.startsWith('folder:') ? filter.slice(7) : '';
    if (!isAccountsFolder(folder, integrationFolders)) return;
    const existing = draft.id ? library.find(note => note.id === draft.id) : undefined;
    const text = accountBody({ ...draft, name }, existing ? billHistoryText(existing.body) : '', existing ? billSchedule(existing.body) : undefined);
    const path = uniquePath(library.filter(note => note.id !== existing?.id), folder, accountFileBase(name));
    const note = existing
      ? { ...existing, path }
      : noteFromFields(crypto.randomUUID().toUpperCase(), path, text, Date.now(), false);
    setSaving(true);
    setStatus(existing ? 'Saving account...' : 'Creating account...');
    try {
      await persist.current(note, text);
      setAccountForm(null);
      setStatus(existing ? 'Account updated in iCloud' : 'Account created in iCloud');
    } catch {
      setStatus('Could not save the account in iCloud. Try again.');
    } finally { setSaving(false); }
  };
  const blankHouse = (): HouseFields & { id?: string } => ({ name: '', room: 'Kitchen', every: 1, unit: 'month', done: todayISO() });
  const editHouse = (note: Note) => {
    if (note.partial) return;
    const fields = houseFields(note.title, draftsRef.current[note.id] ?? note.body) ?? blankHouse();
    setHouseError('');
    setHouseForm({ ...fields, name: note.title === 'Untitled' ? fields.name : note.title, id: note.id });
  };
  const saveHouse = async (event: FormEvent) => {
    event.preventDefault();
    const draft = houseForm;
    if (demo || !persist.current || !draft) return;
    const name = draft.name.trim();
    if (!name) { setHouseError('Enter a name.'); return; }
    const every = Number(draft.every);
    const existing = draft.id ? library.find(note => note.id === draft.id) : undefined;
    const kept = existing ? houseFields(existing.title, existing.body)?.every : undefined;
    if (!Number.isInteger(every) || every < houseEveryRange.min || (every > houseEveryRange.max && every !== kept)) { setHouseError(`Enter an interval from ${houseEveryRange.min} to ${houseEveryRange.max}.`); return; }
    if (!/^\d{4}-\d{2}-\d{2}$/.test(draft.done)) { setHouseError('Enter the last time this was done.'); return; }
    const folder = filter.startsWith('folder:') ? filter.slice(7) : '';
    if (!isHouseFolder(folder, integrationFolders)) return;
    const text = houseBody({ ...draft, name, every, room: draft.room.trim() || 'House' });
    const path = uniquePath(library.filter(note => note.id !== existing?.id), folder, houseFileBase(name));
    const note = existing
      ? { ...existing, path }
      : noteFromFields(crypto.randomUUID().toUpperCase(), path, text, Date.now(), false);
    setSaving(true);
    setStatus(existing ? 'Saving chore...' : 'Creating chore...');
    try {
      await persist.current(note, text);
      setHouseForm(null);
      setStatus(existing ? 'Chore updated in iCloud' : 'Chore created in iCloud');
    } catch {
      setStatus('Could not save the chore in iCloud. Try again.');
    } finally { setSaving(false); }
  };
  const saveHouseChange = async (note: Note, change: Partial<HouseFields>) => {
    if (demo || !persist.current || note.partial) return;
    const fields = houseFields(note.title, draftsRef.current[note.id] ?? note.body);
    if (!fields) return;
    const text = houseBody({ ...fields, name: note.title, ...change });
    setSaving(true);
    try {
      await persist.current(note, text);
      setStatus('Chore updated in iCloud');
    } catch {
      setStatus('Could not save the chore in iCloud. Try again.');
    } finally { setSaving(false); }
  };
  const saveTopTenSlot = async (note: Note, slot: number, value: string) => {
    if (demo || !persist.current || note.partial) return;
    const latest = notesRef.current.find(item => item.id === note.id) ?? note;
    const text = draftsRef.current[note.id] ?? latest.body;
    const next = withTopTenEntry(text, latest.title, slot, value);
    if (next === text) return;
    setSaving(true);
    try {
      await persist.current(latest, next);
      setStatus('List updated in iCloud');
    } catch {
      setStatus('Could not save the list in iCloud. Try again.');
    } finally { setSaving(false); }
  };
  const saveTopTenEntries = async (note: Note, entries: string[]) => {
    if (demo || !persist.current || note.partial) return;
    const latest = notesRef.current.find(item => item.id === note.id) ?? note;
    const text = draftsRef.current[note.id] ?? latest.body;
    const next = withTopTenEntries(text, latest.title, entries);
    if (next === text) return;
    setSaving(true);
    try {
      await persist.current(latest, next);
      setStatus('List updated in iCloud');
    } catch {
      setStatus('Could not save the list in iCloud. Try again.');
    } finally { setSaving(false); }
  };
  const saveTopTen = async (event: FormEvent) => {
    event.preventDefault();
    const topic = (topTenTopic ?? '').replace(/\s+/g, ' ').trim();
    if (demo || !persist.current) return;
    if (!topic) { setTopTenError('Enter a topic.'); return; }
    const folder = filter.startsWith('folder:') ? filter.slice(7).split('/')[0] : '';
    if (!isTopTenFolder(folder, integrationFolders)) return;
    const taken = library.filter(note => !isTrashed(note) && note.folder.split('/')[0] === folder).map(note => note.title);
    if (!topTenMissing(taken, [topic]).length) { setTopTenError('There is already a list for that topic.'); return; }
    const text = topTenBody(topic);
    const note = noteFromFields(crypto.randomUUID().toUpperCase(), uniquePath(library, folder, topTenFileBase(topic)), text, Date.now(), false);
    setSaving(true);
    setStatus('Creating list...');
    try {
      await persist.current(note, text);
      setTopTenTopic(null);
      setStatus('List created in iCloud');
    } catch {
      setStatus('Could not create the list in iCloud. Try again.');
    } finally { setSaving(false); }
  };
  const resetHouse = (note: Note) => saveHouseChange(note, { done: todayISO() });
  const saveHouseFrequency = (note: Note, every: number, unit: HouseUnit) => saveHouseChange(note, { every, unit });
  const chooseSkillIcon = (note: Note, iconID: string) => {
    if (note.partial) return;
    const text = draftsRef.current[note.id] ?? note.body;
    if (!Object.hasOwn(draftsRef.current, note.id)) draftBase.current[note.id] ??= { tag: note.changeTag, body: note.body };
    const next = { ...draftsRef.current, [note.id]: withSkillIcon(text, iconID) };
    draftsRef.current = next;
    setDrafts(next);
  };
  const skillFolderName = skillSlug(skillDraft);
  /** Markdown and HTML download as files; PDF opens the print dialog, whose Save as PDF keeps the note's title. */
  const download = (kind: 'md' | 'html' | 'pdf') => {
    if (!current || current.partial) return;
    let text = body;
    const found = findSecrets(body);
    if (found.length) {
      const kinds = Array.from(new Set(found.map(hit => secretTitles[hit.kind]))).join(', ');
      if (!confirm(`This note has ${found.length === 1 ? 'a secret' : `${found.length} secrets`} in it (${kinds}).\n\nOK exports with ${found.length === 1 ? 'it' : 'them'} masked as ${secretMask}. Cancel stops the export.`)) return;
      text = maskSecrets(body, found.map(hit => hit.value));
    }
    const name = current.path.split('/').at(-1) || 'Note.md';
    if (kind === 'pdf') {
      const frame = document.createElement('iframe');
      frame.setAttribute('aria-hidden', 'true');
      frame.style.cssText = 'position:fixed;right:0;bottom:0;width:0;height:0;border:0';
      frame.srcdoc = exportHTML(current.title, text);
      frame.onload = () => {
        const page = frame.contentWindow;
        if (!page) { frame.remove(); return; }
        page.addEventListener('afterprint', () => frame.remove());
        page.focus();
        page.print();
      };
      document.body.append(frame);
      return;
    }
    const blob = kind === 'html'
      ? new Blob([exportHTML(current.title, text)], { type: 'text/html;charset=utf-8' })
      : new Blob([text], { type: 'text/markdown;charset=utf-8' });
    const url = URL.createObjectURL(blob);
    const anchor = document.createElement('a');
    anchor.href = url; anchor.download = exportFileName(name, kind);
    anchor.click(); setTimeout(() => URL.revokeObjectURL(url), 1_000);
  };
  useEffect(() => { if (connected) cacheAppearance(appearance); }, [appearance, connected]);
  useEffect(() => {
    if (!typing) return;
    const id = window.setInterval(() => setCaretOn(on => !on), 530);
    return () => clearInterval(id);
  }, [typing]);
  const copyNote = async () => {
    if (!current || current.partial) return;
    await navigator.clipboard.writeText(body);
    setCopied(true);
    window.setTimeout(() => setCopied(false), 1400);
  };
  const shareNote = async () => {
    if (!current || current.partial) return;
    setShared('Sharing');
    try {
      const db = shareDB.current;
      if (!db || demo) throw new Error('offline');
      const url = await publishShare(db, { title: current.title, body, note: current.id }, location.origin);
      await navigator.clipboard.writeText(url);
      setShared('Link copied');
    } catch {
      try { await navigator.clipboard.writeText(body); setShared('Note copied'); }
      catch { setShared('Could not share'); }
    }
    window.setTimeout(() => setShared('Share'), 1600);
  };
  useEffect(() => {
    const meta = document.querySelector<HTMLMetaElement>('meta[name="theme-color"]');
    if (meta) meta.content = theme.background;
  }, [theme.background]);
  useEffect(() => {
    const input = editor.current;
    if (!input || rendered) return;
    input.style.height = 'auto';
    input.style.height = `${Math.max(input.scrollHeight, 360)}px`;
  }, [body, rendered, current?.id, appearance.fontSize, appearance.lineSpacing]);

  const counts = useMemo(() => ({
    all: library.filter(note => inView(note, 'all', '', integrationFolders)).length,
    pinned: library.filter(note => inView(note, 'pinned', '', integrationFolders)).length,
    tasks: library.filter(note => inView(note, 'tasks', '', integrationFolders)).length,
    trash: library.filter(note => matchesNote(note, 'trash', '')).length,
  }), [library, integrationFolders]);
  const loadingLibrary = syncing || (!demo && library.some(note => note.partial));
  const activeFolder = filter.startsWith('folder:') ? filter.slice(7) : undefined;
  const skills = isSkillsFolder(activeFolder, integrationFolders);
  useEffect(() => {
    if (!skills) return;
    watchRows.current(visible.map(note => note.id));
  }, [skills, visible]);
  useEffect(() => {
    if (demo || !connected) return;
    let raw = '';
    try { raw = sessionStorage.getItem('dear.plaid-public') ?? ''; sessionStorage.removeItem('dear.plaid-public'); } catch { return; }
    if (!raw) return;
    const tickets = shareDB.current as unknown as import('./describe.ts').TicketDB | null;
    if (!tickets) return;
    try {
      const pending = JSON.parse(raw) as { publicToken?: string; institution?: { institution_id?: string; name?: string } };
      if (!pending.publicToken) return;
      void exchangePublicToken(tickets, pending.publicToken, pending.institution?.institution_id, pending.institution?.name);
    } catch { /* ignore a broken resume payload */ }
  }, [connected, demo]);
  const accounts = isAccountsFolder(activeFolder, integrationFolders);
  const accountSyncKey = library.filter(note => !note.partial && isAccountsFolder(note.folder, integrationFolders)).map(note => `${note.id}|${accountFields(note.title, note.body).provider}|${accountFields(note.title, note.body).account}`).join('\n');
  useEffect(() => subscribeBridge(() => setBridge(bridgeSettings())), []);
  useEffect(() => {
    if (!accounts || demo) return;
    const notes = library.filter(note => !note.partial && !isTrashed(note) && isAccountsFolder(note.folder, integrationFolders));
    if (!notes.length) return;
    let stop = false;
    void pullBillHistory(notes).then(async updates => {
      for (const update of updates) {
        const note = notes.find(item => item.id === update.id);
        if (stop || !note || !persist.current) return;
        await persist.current(note, update.body);
      }
      const tickets = shareDB.current;
      if (stop || !tickets) return;
      if (stop) return;
      await refreshBank(notes, true);
    }).catch(() => {});
    return () => { stop = true; };
  }, [accounts, accountSyncKey, demo, integrationFolders]);
  const applyBankMonths = async (notes: Note[], snapshot: PlaidSnapshot) => {
    if (!persist.current) return;
    for (const row of snapshot.months) {
      const note = notes.find(item => item.id.toUpperCase() === row.note_id.toUpperCase());
      if (!note) continue;
      const overlaid = overlayPlaidHistory(note.body, row.months);
      const body = overlaid ? withPlaidMonths(overlaid, row.months.map(point => point.period)) : withPlaidMonths(note.body, row.months.map(point => point.period));
      if (body !== note.body) await persist.current(note, body);
    }
  };
  const seedBankTiles = async (notes: Note[], snapshot: PlaidSnapshot, folder: string) => {
    if (!persist.current || !folder) return notes;
    let libraryNotes = notesRef.current;
    const created: Note[] = [];
    for (const stream of missingStreams(notes, snapshot.upcoming)) {
      const body = accountBody({ name: stream.merchant, provider: stream.merchant, account: '', signin: '', autopay: true, bill: stream.amount });
      const path = uniquePath(libraryNotes, folder, accountFileBase(stream.merchant));
      const note = noteFromFields(crypto.randomUUID().toUpperCase(), path, body, Date.now(), false);
      libraryNotes = [...libraryNotes, note];
      created.push(note);
      await persist.current(note, body);
    }
    return [...notes, ...created];
  };
  const refreshBank = async (notes: Note[], sync: boolean) => {
    const tickets = shareDB.current as unknown as import('./describe.ts').TicketDB | null;
    if (!tickets) return;
    let snapshot = await pullSnapshot(tickets, notes, sync);
    if (sync && snapshot && snapshot.items.length && !snapshot.upcoming.length) {
      await new Promise(resolve => setTimeout(resolve, 2000));
      snapshot = await pullSnapshot(tickets, notes, true) ?? snapshot;
    }
    if (!snapshot) return;
    const folder = notes[0]?.folder.split('/')[0] ?? '';
    const nextNotes = await seedBankTiles(notes, snapshot, folder);
    if (nextNotes.length !== notes.length) snapshot = await pullSnapshot(tickets, nextNotes, false) ?? snapshot;
    setBank(snapshot);
    await applyBankMonths(nextNotes, snapshot);
    return snapshot;
  };
  const syncAccounts = async () => {
    const notes = library.filter(note => !note.partial && !isTrashed(note) && isAccountsFolder(note.folder, integrationFolders));
    const result = await searchGmail(notes);
    if (result?.searched && persist.current) {
      const updates = await pullBillHistory(notes);
      for (const update of updates) {
        const note = notes.find(item => item.id === update.id);
        if (note) await persist.current(note, update.body);
      }
    }
    await refreshBank(notes, true);
    return syncLabel(result);
  };
  const linkBank = async (itemId?: string) => {
    const tickets = shareDB.current as unknown as import('./describe.ts').TicketDB | null;
    if (!tickets) return 'Sign in to link a bank.';
    const created = await createLinkToken(tickets, 'web', itemId ?? '');
    if (!created) return 'Add the bridge address and read token first.';
    const Plaid = await loadPlaid();
    return await new Promise<string>(resolve => {
      Plaid.create({
        token: created.link_token,
        onSuccess: (publicToken, metadata) => {
          void exchangePublicToken(tickets, publicToken, metadata.institution?.institution_id, metadata.institution?.name).then(async ok => {
            if (!ok) { resolve('The bank could not be linked.'); return; }
            const notes = library.filter(note => !note.partial && !isTrashed(note) && isAccountsFolder(note.folder, integrationFolders));
            await refreshBank(notes, true);
            resolve('Bank linked.');
          });
        },
        onExit: () => resolve(''),
      }).open();
    });
  };
  const syncBank = async () => {
    const tickets = shareDB.current as unknown as import('./describe.ts').TicketDB | null;
    if (!tickets) return 'Sign in to sync a bank.';
    const notes = library.filter(note => !note.partial && !isTrashed(note) && isAccountsFolder(note.folder, integrationFolders));
    const snapshot = await refreshBank(notes, true);
    if (!snapshot) return 'The bank could not be synced.';
    return snapshot.items.length ? 'Bank synced.' : 'Link a bank first.';
  };
  const house = isHouseFolder(activeFolder, integrationFolders);
  const countdown = isCountdownFolder(activeFolder, integrationFolders);
  const countdownNotes = useMemo(() => library.filter(note => !isTrashed(note) && !!activeFolder && (note.folder === activeFolder || note.folder.startsWith(`${activeFolder}/`)) && isCountdownFolder(note.folder, integrationFolders)), [library, activeFolder, integrationFolders]);
  useEffect(() => { if (countdown) watchRows.current(countdownNotes.map(note => note.id)); }, [countdown, countdownNotes]);
  const blankCountdown = (): CountdownFields & { id?: string } => ({ name: '', date: todayISO(), icon: countdownIcon });
  const editCountdown = (note: Note, fields: CountdownFields) => {
    setCountdownError('');
    setCountdownForm({ ...fields, name: note.title === 'Untitled' ? fields.name : note.title, id: note.id });
  };
  const saveCountdown = async (event: FormEvent) => {
    event.preventDefault();
    const draft = countdownForm;
    if (demo || !persist.current || !draft) return;
    const name = draft.name.trim();
    if (!name) { setCountdownError('Enter a name.'); return; }
    if (!/^\d{4}-\d{2}-\d{2}$/.test(draft.date)) { setCountdownError('Enter a date.'); return; }
    const folder = filter.startsWith('folder:') ? filter.slice(7) : '';
    if (!isCountdownFolder(folder, integrationFolders)) return;
    const text = countdownBody({ name, date: draft.date, icon: draft.icon });
    const existing = draft.id ? library.find(note => note.id === draft.id) : undefined;
    const path = uniquePath(library.filter(note => note.id !== existing?.id), folder, countdownFileBase(name));
    const note = existing
      ? { ...existing, path }
      : noteFromFields(crypto.randomUUID().toUpperCase(), path, text, Date.now(), false);
    setSaving(true);
    setStatus(existing ? 'Saving countdown...' : 'Creating countdown...');
    try {
      await persist.current(note, text);
      setCountdownForm(null);
      setStatus(existing ? 'Countdown updated in iCloud' : 'Countdown created in iCloud');
    } catch {
      setStatus('Could not save the countdown in iCloud. Try again.');
    } finally { setSaving(false); }
  };
  const addCountdown = () => {
    const folder = countdownFolderName;
    changeAppearance({ ...appearance, folderIcons: { ...appearance.folderIcons, [folder]: appearance.folderIcons?.[folder] ?? countdownIcon }, integrationFolders: [...new Set([...(appearance.integrationFolders ?? []), folder])] });
    setAddIntegration(null);
    show(`folder:${folder}`);
  };
  const topten = isTopTenFolder(activeFolder, integrationFolders);
  const songs = isSongsFolder(activeFolder, integrationFolders);
  const songNotes = useMemo(() => library.filter(note => !isTrashed(note) && !!activeFolder && (note.folder === activeFolder || note.folder.startsWith(`${activeFolder}/`)) && isSongsFolder(note.folder, integrationFolders)).sort((a, b) => readSong(a).fields.sort - readSong(b).fields.sort || a.title.localeCompare(b.title)), [library, activeFolder, integrationFolders]);
  useEffect(() => { if (songs) watchRows.current(songNotes.map(note => note.id)); }, [songs, songNotes]);
  const saveSong = async (note: Note, songTitle: string, lyrics: string, fields: SongFields) => {
    if (demo || !persist.current) return;
    const text = songBody(songTitle, lyrics, fields);
    const path = uniquePath(library.filter(item => item.id !== note.id), note.folder, noteFileBase(songTitle));
    setSaving(true);
    setStatus('Saving song...');
    try {
      await persist.current({ ...note, path }, text);
      setStatus('Song updated in iCloud');
    } catch {
      setStatus('Could not save the song in iCloud. Try again.');
    } finally { setSaving(false); }
  };
  const createSong = async () => {
    if (demo || !persist.current || !activeFolder || !isSongsFolder(activeFolder, integrationFolders)) return;
    const sort = songNotes.reduce((max, note) => Math.max(max, readSong(note).fields.sort), -1) + 1;
    const text = songBody('Untitled song', '', { startsOn: '', hidden: false, sort, tabs: { version: 1, pages: [] } });
    const path = uniquePath(library, activeFolder, noteFileBase('Untitled song'));
    const note = noteFromFields(crypto.randomUUID().toUpperCase(), path, text, Date.now(), false);
    setSaving(true);
    setStatus('Creating song...');
    try {
      await persist.current(note, text);
      setStatus('Song created in iCloud');
    } catch {
      setStatus('Could not create the song in iCloud. Try again.');
    } finally { setSaving(false); }
  };
  const reorderSongs = async (ordered: Note[]) => {
    if (demo || !persist.current) return;
    for (let index = 0; index < ordered.length; index += 1) {
      const note = ordered[index];
      const song = readSong(note);
      if (song.fields.sort === index) continue;
      const text = songBody(song.title, song.lyrics, { ...song.fields, sort: index });
      try { await persist.current(note, text); } catch { setStatus('Could not save the song order. Try again.'); return; }
    }
  };
  const addSongs = () => {
    const folder = 'Songs';
    changeAppearance({ ...appearance, folderIcons: { ...appearance.folderIcons, [folder]: appearance.folderIcons?.[folder] ?? 'music' }, integrationFolders: [...new Set([...(appearance.integrationFolders ?? []), folder])] });
    setAddIntegration(null);
    show(`folder:${folder}`);
  };
  const lightr = isLightrFolder(activeFolder, integrationFolders);
  const lightrNotes = useMemo(() => library.filter(note => !isTrashed(note) && !!activeFolder && (note.folder === activeFolder || note.folder.startsWith(`${activeFolder}/`)) && isLightrFolder(note.folder, integrationFolders)), [library, activeFolder, integrationFolders]);
  useEffect(() => { if (lightr) watchRows.current(lightrNotes.map(note => note.id)); }, [lightr, lightrNotes]);
  const saveLightr = async (note: Note, wrapTitle: string, design: Design) => {
    if (demo || !persist.current) return;
    const text = designBody(wrapTitle, design);
    const path = uniquePath(library.filter(item => item.id !== note.id), note.folder, noteFileBase(wrapTitle));
    try { await persist.current({ ...note, path }, text); } catch { setStatus('Could not save the wrap in iCloud. Try again.'); }
  };
  const createLightr = async () => {
    if (demo || !persist.current || !activeFolder || !isLightrFolder(activeFolder, integrationFolders)) return;
    const text = designBody('Untitled wrap', emptyDesign());
    const path = uniquePath(library, activeFolder, noteFileBase('Untitled wrap'));
    const note = noteFromFields(crypto.randomUUID().toUpperCase(), path, text, Date.now(), false);
    try { await persist.current(note, text); } catch { setStatus('Could not create the wrap in iCloud. Try again.'); }
  };
  const addLightr = () => {
    const folder = 'Lightr';
    changeAppearance({ ...appearance, folderIcons: { ...appearance.folderIcons, [folder]: appearance.folderIcons?.[folder] ?? 'flame' }, integrationFolders: [...new Set([...(appearance.integrationFolders ?? []), folder])] });
    setAddIntegration(null);
    show(`folder:${folder}`);
  };
  const addSkills = () => {
    const folder = 'Skills';
    changeAppearance({ ...appearance, folderIcons: { ...appearance.folderIcons, [folder]: appearance.folderIcons?.[folder] ?? 'file-text' }, integrationFolders: [...new Set([...(appearance.integrationFolders ?? []), folder])] });
    setAddIntegration(null);
    show(`folder:${folder}`);
  };
  const gifts = isGiftsFolder(activeFolder, integrationFolders);
  const giftsRoot = gifts ? activeFolder?.split('/')[0] : undefined;
  const giftNotes = useMemo(() => giftsRoot ? library.filter(note => !isTrashed(note) && (note.folder === giftsRoot || note.folder.startsWith(`${giftsRoot}/`))) : [], [library, giftsRoot]);
  useEffect(() => { if (gifts) watchRows.current(giftNotes.map(note => note.id)); }, [gifts, giftNotes]);
  const [giftsConfigNoteID, setGiftsConfigNoteID] = useState<string>();
  useEffect(() => {
    let stop = false;
    if (giftsRoot) void giftsConfigID(giftsRoot).then(id => { if (!stop) setGiftsConfigNoteID(id); });
    return () => { stop = true; };
  }, [giftsRoot]);
  const saveGift = async (note: Note | undefined, fields: GiftFields) => {
    if (demo || !persist.current || !giftsRoot) return;
    const text = giftBody(fields);
    const base = noteFileBase(readGift(text).title);
    const target = note
      ? { ...note, path: uniquePath(library.filter(item => item.id !== note.id), note.folder, base) }
      : noteFromFields(crypto.randomUUID().toUpperCase(), uniquePath(library, giftsRoot, base), text, Date.now(), false);
    setSaving(true);
    try {
      await persist.current(target, text);
      setStatus(note ? 'Item updated in iCloud' : 'Item added in iCloud');
    } catch {
      setStatus('Could not save the item in iCloud. Try again.');
    } finally { setSaving(false); }
  };
  const unfurlGift = (url: string) => unfurlProduct(demo ? null : shareDB.current, url);
  /** `_gifts.md` keeps one id per folder on every client, so two devices adding Gifts write the same note. */
  const saveGiftsConfig = async (config: GiftsConfig, existing: Note | undefined, root = giftsRoot) => {
    if (demo || !persist.current || !root) return;
    const text = configBody(config);
    const id = await giftsConfigID(root);
    const target = existing ?? notesRef.current.find(note => note.id === id) ?? noteFromFields(id, `${root}/${configFileBase}.md`, text, Date.now(), false);
    if (target.partial) { setStatus(`${wishListName} is still loading. Try again in a moment.`); return; }
    if (existing && existing.body === text) return;
    try { await persist.current(target, text); } catch { setStatus('Could not save the lists in iCloud. Try again.'); }
  };
  const addGifts = async () => {
    const folder = 'Gifts';
    changeAppearance({ ...appearance, folderIcons: { ...appearance.folderIcons, [folder]: appearance.folderIcons?.[folder] ?? 'fa-gift' }, integrationFolders: [...new Set([...(appearance.integrationFolders ?? []), folder])] });
    await saveGiftsConfig(freshConfig(), undefined, folder);
    setAddIntegration(null);
    show(`folder:${folder}`);
  };
  const prompts = isPromptsFolder(activeFolder, integrationFolders);
  const promptNotes = useMemo(() => library.filter(note => !isTrashed(note) && !!activeFolder && (note.folder === activeFolder || note.folder.startsWith(`${activeFolder}/`)) && isPromptsFolder(note.folder, integrationFolders)), [library, activeFolder, integrationFolders]);
  useEffect(() => { if (prompts) watchRows.current(promptNotes.map(note => note.id)); }, [prompts, promptNotes]);
  const savePrompt = async (note: Note, promptTitle: string, instructions: string, context: PromptContext[]) => {
    if (demo || !persist.current) return;
    const text = promptNoteBody(promptTitle, instructions, context);
    const path = uniquePath(library.filter(item => item.id !== note.id), note.folder, noteFileBase(promptTitle.trim() || untitledPrompt));
    setSaving(true);
    setStatus('Saving prompt...');
    try {
      await persist.current({ ...note, path }, text);
      setStatus('Prompt updated in iCloud');
    } catch {
      setStatus('Could not save the prompt in iCloud. Try again.');
    } finally { setSaving(false); }
  };
  const createPrompt = async (name = untitledPrompt, body?: string, config?: PromptConfig) => {
    if (demo || !persist.current || !activeFolder || !isPromptsFolder(activeFolder, integrationFolders)) return;
    const title = name.replace(/[\r\n]+/g, ' ').trim() || untitledPrompt;
    const text = body ?? promptNoteBody(title, '');
    const path = uniquePath(library, activeFolder, noteFileBase(title));
    const note = noteFromFields(crypto.randomUUID().toUpperCase(), path, text, Date.now(), false);
    try {
      await persist.current(note, text);
      savePromptConfig(note.id, mergeConfig(config ?? {}));
      if (bridgeDB.current) await pushPromptConfig(bridgeDB.current, note.id);
    } catch { setStatus('Could not create the prompt in iCloud. Try again.'); }
  };
  const copyPrompt = async (text: string) => {
    try { await navigator.clipboard.writeText(text); } catch { return false; }
    setClips(rememberClip(text, Date.now()));
    return true;
  };
  const savePromptMenus = (noteId: string, config: PromptConfig) => {
    savePromptConfig(noteId, config);
    if (bridgeDB.current) void pushPromptConfig(bridgeDB.current, noteId);
  };
  const savePromptSecretValue = (noteId: string, path: string, value: string) => {
    if (bridgeDB.current) void pushPromptSecret(bridgeDB.current, noteId, path);
    void value;
  };
  const addPrompts = () => {
    const folder = 'Prompts';
    changeAppearance({ ...appearance, folderIcons: { ...appearance.folderIcons, [folder]: appearance.folderIcons?.[folder] ?? 'message-square' }, integrationFolders: [...new Set([...(appearance.integrationFolders ?? []), folder])] });
    setAddIntegration(null);
    show(`folder:${folder}`);
  };
  const recipes = isRecipesFolder(activeFolder, integrationFolders);
  const recipeNotes = useMemo(() => library.filter(note => !isTrashed(note) && !!activeFolder && (note.folder === activeFolder || note.folder.startsWith(`${activeFolder}/`)) && isRecipesFolder(note.folder, integrationFolders) && !isRecipeStore(note)).sort((a, b) => a.title.localeCompare(b.title)), [library, activeFolder, integrationFolders]);
  useEffect(() => { if (recipes) watchRows.current(recipeNotes.map(note => note.id)); }, [recipes, recipeNotes]);
  /** Import, tidy, and photo passes run one at a time, so `_recipes.md` is never written by two of them at once. */
  const recipeQueue = useRef<Promise<unknown>>(Promise.resolve());
  const queueRecipes = <T,>(job: () => Promise<T>): Promise<T> => {
    const next = recipeQueue.current.then(job);
    recipeQueue.current = next.catch(() => undefined);
    return next;
  };
  const recipeFillStop = useRef(false);
  const recipeTidying = useRef(false);
  const recipePhotosTried = useRef(new Set<string>());
  /** `_recipes.md` for a Recipes folder, or a new one under the folder's id. Undefined while it can't be read. */
  const recipeStore = async (root: string): Promise<RecipeStore | undefined> => {
    const id = await recipeStoreID(root);
    const found = notesRef.current.find(note => note.id === id);
    if (!found) return { note: noteFromFields(id, `${root}/${recipeStoreBase}.md`, recipeStoreBody([]), Date.now(), false), entries: [] };
    const full = found.partial ? await load.current?.(id).catch(() => undefined) : found;
    if (!full || full.partial) return undefined;
    return isTrashed(full) ? { note: { ...full, path: `${root}/${recipeStoreBase}.md` }, entries: [] } : { note: full, entries: readRecipeStore(full.body) };
  };
  const saveRecipeStore = async (store: RecipeStore, entries: readonly RecipeStoreEntry[]): Promise<RecipeStore> => {
    const save = persist.current;
    if (!save) throw new Error('Sign in to save recipes.');
    const text = recipeStoreBody(entries);
    if (text === store.note.body) return { note: store.note, entries: [...entries] };
    const saved = await save(store.note, text);
    return { note: saved ?? { ...store.note, body: text }, entries: [...entries] };
  };
  /** Loaded recipe notes in `root`, store excluded. `all` loads the ones not read yet, as an import needs. */
  const recipeBodies = async (root: string, storeID: string, all: boolean): Promise<Note[]> => {
    const out: Note[] = [];
    for (const note of notesRef.current) {
      if (isTrashed(note) || note.id === storeID || note.folder.split('/')[0] !== root) continue;
      const full = note.partial ? (all ? await load.current?.(note.id).catch(() => undefined) : undefined) : note;
      if (full && !full.partial) out.push(full);
    }
    return out;
  };
  /** Earlier imports' markers move into the store, which is saved first so a marker is never lost, then come off the notes. */
  const migrateRecipes = async (store: RecipeStore, notes: readonly Note[], save: NonNullable<typeof persist.current>): Promise<RecipeStore> => {
    const { entries, changed } = migrateRecipeMarkers(notes, store.entries);
    if (!changed.length) return store;
    const saved = await saveRecipeStore(store, entries);
    for (const item of changed) {
      const note = notes.find(candidate => candidate.id === item.id);
      if (note) await save(note, item.body).catch(() => undefined);
    }
    return saved;
  };
  /** Markers come off loaded recipe notes, and a placeholder comes out once the note has a real photo. */
  const tidyRecipes = (root: string) => queueRecipes(async () => {
    const save = persist.current;
    if (demo || !save) return;
    const store = await recipeStore(root);
    if (!store) return;
    const notes = await recipeBodies(root, store.note.id, false);
    await migrateRecipes(store, notes, save);
    for (const note of notes) {
      const latest = notesRef.current.find(item => item.id === note.id && !item.partial) ?? note;
      const body = withoutPlaceholder(latest.body);
      if (body !== latest.body) await save(latest, body).catch(() => undefined);
    }
  });
  /**
   * A placeholder photo for each imported recipe without one, looked for once: the store marks it checked whether a
   * picture was found or not. A failed lookup stays unchecked, so a later pass tries again; nothing here blocks the board.
   */
  const fillRecipePhotos = (root: string) => queueRecipes(async () => {
    const save = persist.current;
    if (demo || !save) return;
    recipeFillStop.current = false;
    const store = await recipeStore(root);
    if (!store) return;
    const sources: PlaceholderSources = {
      pagePhoto: async url => {
        const result = await unfurlProduct(shareDB.current, url);
        return result.state === 'ready' && result.product.image ? { url: result.product.image, credit: `From ${result.product.store || storeFromURL(url)}` } : undefined;
      },
      getJSON: async url => {
        const response = await fetch(url, { signal: AbortSignal.timeout(recipeLookupTimeout), credentials: 'omit', referrerPolicy: 'no-referrer', cache: 'no-store' });
        if (!response.ok) throw new Error(`HTTP ${response.status}`);
        return response.json();
      },
    };
    const entries = new Map(store.entries.map(entry => [entry.uid, entry]));
    let checked = 0;
    let looked = 0;
    for (const entry of store.entries) {
      if (entry.checked) continue;
      if (recipeFillStop.current || looked >= recipeLookupsPerPass) break;
      const found = notesRef.current.find(note => note.id === entry.note);
      if (!found || isTrashed(found)) continue;
      const note = found.partial ? await load.current?.(found.id).catch(() => undefined) : found;
      if (!note || note.partial) continue;
      if (!recipePhotoTarget(note.body)) {
        looked++;
        const result = await findPlaceholder(placeholderLookups(note.title, recipeSourceURL(note.body), sources));
        if (result.state === 'failed') continue;
        if (result.state === 'found') {
          const latest = notesRef.current.find(item => item.id === note.id && !item.partial) ?? note;
          try { await save(latest, withPlaceholder(latest.body, result.photo)); } catch { continue; }
        }
      }
      entries.set(entry.uid, { ...entry, checked: true });
      checked++;
    }
    if (checked) await saveRecipeStore(store, [...entries.values()]).catch(() => undefined);
  });
  /** Paprika exports into the Recipes folder. `_recipes.md` matches each recipe to its note, so a second import updates or skips it. */
  const importRecipeFiles = async (files: readonly File[], save: NonNullable<typeof persist.current>): Promise<{ parts: string[]; root: string; changed: boolean }> => {
    const root = integrationFolder('recipes') ?? recipesFolderName;
    const summary = await collectPaprika(importSources(files), { recipes: root, photo: base64 => shrunkPhotoMarkdown(base64, 'photo') });
    if (!summary.notes.length) return { parts: ['No Paprika recipes found. Choose a .paprikarecipes export from Paprika'], root, changed: false };
    if (!(appearance.integrationFolders ?? []).includes(root)) {
      changeAppearance({ ...appearance, folderIcons: { ...appearance.folderIcons, [root]: appearance.folderIcons?.[root] ?? recipesIcon }, integrationFolders: [...new Set([...(appearance.integrationFolders ?? []), root])] });
    }
    recipeFillStop.current = true;
    const result = await queueRecipes(async () => {
      setImporting('Checking recipes already in Dear...');
      let store = await recipeStore(root);
      if (!store) throw new Error('Recipes are still loading. Try again in a moment.');
      const existing = await recipeBodies(root, store.note.id, true);
      store = await migrateRecipes(store, existing, save);
      const entries = new Map(store.entries.map(entry => [entry.uid, entry]));
      const alive = (id: string) => notesRef.current.some(note => note.id === id && !isTrashed(note));
      const known = new Set(existing.map(note => note.body));
      const taken = [...notesRef.current];
      let added = 0, same = 0, updated = 0, failed = 0;
      for (const [index, item] of summary.notes.entries()) {
        const marker = item.recipe;
        const entry = marker && entries.get(marker.uid);
        const action = marker ? recipeImportAction(entry, marker.hash, alive) : known.has(item.body) ? 'same' : 'add';
        if (action === 'same') { same++; continue; }
        if (action === 'update' && marker && entry) {
          setImporting(`Updating ${index + 1} of ${summary.notes.length}...`);
          try {
            const listed = notesRef.current.find(note => note.id === entry.note);
            const full = listed?.partial ? await load.current?.(listed.id) : listed;
            if (!full || full.partial) throw new Error('not loaded');
            await save(full, item.body);
            entries.set(marker.uid, { ...entry, hash: marker.hash, checked: false });
            updated++;
          } catch { failed++; }
          continue;
        }
        setImporting(`Importing ${index + 1} of ${summary.notes.length}...`);
        const draft = noteFromFields('', '', item.body, item.modified, false);
        const note = noteFromFields(crypto.randomUUID().toUpperCase(), uniquePath(taken, item.folder, noteFileBase(draft.title)), item.body, item.modified, false);
        try {
          await save(note, item.body, item.modified);
          taken.push(note);
          known.add(item.body);
          if (marker) entries.set(marker.uid, { uid: marker.uid, hash: marker.hash, note: note.id, checked: false });
          added++;
        } catch { failed++; }
      }
      const parts = [`Imported ${added} ${added === 1 ? 'recipe' : 'recipes'}`];
      if (updated) parts.push(`Updated ${updated} ${updated === 1 ? 'recipe' : 'recipes'}`);
      if (same) parts.push(`${same} already in Dear`);
      if (failed) parts.push(`${failed} could not be saved`);
      if (summary.left) parts.push(`${summary.left} large photos left out (import on the Mac or iPhone to keep them)`);
      try { await saveRecipeStore(store, [...entries.values()]); } catch { parts.push('Dear could not save which recipes came from Paprika, so importing the same export again may add copies'); }
      return { parts, root, changed: added + updated > 0 };
    });
    void fillRecipePhotos(root).catch(() => undefined);
    return result;
  };
  const recipesRoot = recipes ? activeFolder?.split('/')[0] : undefined;
  useEffect(() => {
    if (!recipesRoot || demo || !persist.current || recipeTidying.current) return;
    if (!recipeNotes.some(note => !note.partial && (readPaprikaMarker(note.body) || withoutPlaceholder(note.body) !== note.body))) return;
    recipeTidying.current = true;
    void tidyRecipes(recipesRoot).catch(() => undefined).finally(() => { recipeTidying.current = false; });
  }, [recipesRoot, recipeNotes]);
  useEffect(() => {
    if (!recipesRoot || demo || !persist.current || !recipeNotes.length || recipePhotosTried.current.has(recipesRoot)) return;
    recipePhotosTried.current.add(recipesRoot);
    void fillRecipePhotos(recipesRoot).catch(() => undefined);
  }, [recipesRoot, recipeNotes.length]);
  /** The recipe whose note is open over the cards; the cards come back when it closes or the folder changes. */
  const [recipeOpen, setRecipeOpen] = useState('');
  useEffect(() => { setRecipeOpen(''); }, [filter]);
  const recipeShown = recipes && !!recipeOpen && current?.id === recipeOpen;
  const addRecipes = () => {
    const folder = recipesFolderName;
    changeAppearance({ ...appearance, folderIcons: { ...appearance.folderIcons, [folder]: appearance.folderIcons?.[folder] ?? recipesIcon }, integrationFolders: [...new Set([...(appearance.integrationFolders ?? []), folder])] });
    setAddIntegration(null);
    show(`folder:${folder}`);
  };
  const inspiration = isInspirationFolder(activeFolder, integrationFolders);
  const inspirationTop = inspiration ? activeFolder?.split('/')[0] ?? '' : '';
  const [inspirationIDs, setInspirationIDs] = useState<Record<string, string>>({});
  useEffect(() => {
    if (!inspirationTop || inspirationIDs[inspirationTop]) return;
    let live = true;
    void inspirationNoteID(inspirationTop).then(id => { if (live) setInspirationIDs(current => ({ ...current, [inspirationTop]: id })); });
    return () => { live = false; };
  }, [inspirationTop, inspirationIDs]);
  const inspirationNotes = useMemo(() => inspirationTop ? inspirationBoards(library, inspirationTop) : [], [library, inspirationTop]);
  const inspirationNote = inspirationTop ? primaryInspirationNote(library, inspirationTop, inspirationIDs[inspirationTop]) : undefined;
  useEffect(() => { if (inspiration) watchRows.current(inspirationNotes.map(note => note.id)); }, [inspiration, inspirationNotes]);
  const foldingInspiration = useRef('');
  useEffect(() => {
    const preferred = inspirationIDs[inspirationTop];
    if (demo || !librarySettled || !persist.current || !inspirationTop || !preferred || inspirationNotes.length < 2) return;
    if (inspirationNotes.some(note => note.partial) || foldingInspiration.current === inspirationTop) return;
    const primary = primaryInspirationNote(inspirationNotes, inspirationTop, preferred);
    if (!primary) return;
    const extras = inspirationNotes.filter(note => note.id !== primary.id);
    foldingInspiration.current = inspirationTop;
    void (async () => {
      try {
        const merged = inspirationBody(mergeBoards(readBoard(primary.body), extras.map(note => readBoard(note.body))));
        if (merged !== primary.body) await persist.current?.(primary, merged);
        for (const extra of extras) await persist.current?.({ ...extra, path: trashPath(notesRef.current, extra) }, extra.body);
      } catch {
        setStatus('Could not merge the Inspiration boards in iCloud. Try again.');
      } finally {
        foldingInspiration.current = '';
      }
    })();
  }, [demo, librarySettled, inspirationTop, inspirationIDs, inspirationNotes]);
  const saveInspiration = async (note: Note, body: string) => {
    if (demo || !persist.current) return;
    try { await persist.current(note, body); } catch { setStatus('Could not save the globe in iCloud. Try again.'); }
  };
  const describeInspirationImage = async (image: string, hints: ImageHints) => {
    const db = shareDB.current;
    if (!db || demo) return '';
    try { return await describeImage(db, image, hints); } catch { return ''; }
  };
  const createInspiration = async () => {
    if (demo || !librarySettled || !persist.current || !inspirationTop) return;
    if (library.some(note => note.partial && !isTrashed(note) && (note.folder === inspirationTop || note.folder.startsWith(`${inspirationTop}/`)))) return;
    if (inspirationBoards(library, inspirationTop).length) return;
    const id = inspirationIDs[inspirationTop] ?? await inspirationNoteID(inspirationTop);
    if (library.some(note => note.id.toUpperCase() === id)) return;
    const text = inspirationBody({ entities: [], edges: [], media: {} });
    const path = uniquePath(library, inspirationTop, noteFileBase('Inspiration'));
    const note = noteFromFields(id, path, text, Date.now(), false);
    try { await persist.current(note, text); } catch { setStatus('Could not create the globe in iCloud. Try again.'); }
  };
  useEffect(() => { if (inspiration && !inspirationNote) void createInspiration(); }, [inspiration, inspirationNote?.id, inspirationTop, librarySettled, library]);
  const addInspiration = () => {
    const folder = 'Inspiration';
    changeAppearance({ ...appearance, folderIcons: { ...appearance.folderIcons, [folder]: appearance.folderIcons?.[folder] ?? 'globe' }, integrationFolders: [...new Set([...(appearance.integrationFolders ?? []), folder])] });
    setAddIntegration(null);
    show(`folder:${folder}`);
  };
  const kanban = isKanbanFolder(activeFolder, library);
  const kanbanTop = activeFolder?.split('/')[0] ?? '';
  const kanbanNote = kanban ? boardNoteIn(library, kanbanTop, boardIDs[kanbanTop]) : undefined;
  const waitingBoard = kanbanNote?.partial ? kanbanNote.id : '';
  useEffect(() => { if (waitingBoard) watchRows.current([waitingBoard]); }, [waitingBoard]);
  const mindmap = isMindMapFolder(activeFolder, library);
  const mapTop = activeFolder?.split('/')[0] ?? '';
  const mapTabs = useMemo(() => mindmap ? mapTabsIn(library, mapTop, mapIDs[mapTop]) : [], [mindmap, library, mapTop, mapIDs]);
  const closedMaps = useMemo(() => mindmap ? closedMapsIn(library, mapTop) : [], [mindmap, library, mapTop]);
  // A closed map's folder is in its body, so trashed maps load too, to find the ones this tab bar can reopen.
  const waitingMaps = mindmap ? library.filter(note => note.partial && note.kind === 'mindmap' && (isTrashed(note) || mapTabs.some(tab => tab.id === note.id))).map(note => note.id).join(',') : '';
  useEffect(() => { if (waitingMaps) watchRows.current(waitingMaps.split(',')); }, [waitingMaps]);
  const clipboard = filter === 'clipboard';
  const marketplace = filter === 'marketplace';
  useEffect(() => subscribeClipboard(() => setClips(loadClips())), []);
  useEffect(() => {
    const onCopy = () => {
      const text = document.getSelection()?.toString() ?? '';
      if (text.trim()) setClips(rememberClip(text));
    };
    document.addEventListener('copy', onCopy);
    return () => document.removeEventListener('copy', onCopy);
  }, []);
  useEffect(() => {
    if (!clipboard) return;
    let stop = false;
    void clipboardPermission().then(state => { if (!stop) setClipPermission(state); });
    return () => { stop = true; };
  }, [clipboard]);
  useEffect(() => {
    if (!clipboard || clipPermission !== 'granted') return;
    let stop = false;
    const pull = async () => {
      try {
        const snap = await readClipboard();
        if (!stop && (snap.text.trim() || snap.image)) setClips(rememberClip(snap.text, Date.now(), undefined, snap.image));
      } catch {
        if (!stop) setClipPermission('prompt');
      }
    };
    void pull();
    const id = window.setInterval(() => { void pull(); }, 1000);
    return () => { stop = true; window.clearInterval(id); };
  }, [clipboard, clipPermission]);
  const github = isGithubFolder(activeFolder, integrationFolders);
  const gitlab = isGitlabFolder(activeFolder, integrationFolders);
  const dev = isDevFolder(activeFolder, integrationFolders);
  const gitlabHosts = gitlab ? [...new Set(visible.flatMap(note => {
    const stamp = repoFromNote(note.title, note.body);
    return stamp?.host === 'gitlab' && stamp.origin ? [stamp.origin] : [];
  }))] : [];
  const folderShells = activeFolder ? library.filter(note => (note.folder === activeFolder || note.folder.startsWith(`${activeFolder}/`)) && (note.partial || !note.body)).length : 0;
  useEffect(() => subscribeHostTokens(() => setTokenEpoch(value => value + 1)), []);
  const folderSelection = repoSelection && activeFolder ? repoSelection.folders[activeFolder] : undefined;
  const selectionKey = repoSelection ? encodeSelectionBook({ folders: folderSelection && activeFolder ? { [activeFolder]: folderSelection } : {} }) : '';
  useEffect(() => {
    if (demo || !librarySettled || !persist.current || !activeFolder) return;
    if (!github && !gitlab) return;
    const save = persist.current;
    const selection = repoSelection;
    let stop = false;
    const removeMissing = async (remote: Awaited<ReturnType<typeof listGitLabProjects>>, origin: string) => {
      const folderNotes = notesRef.current.filter(note => note.folder === activeFolder || note.folder.startsWith(`${activeFolder}/`));
      const stale = projectsToRemove(folderNotes, remote, origin);
      if (!stale.length) return;
      let working = [...notesRef.current];
      for (const note of stale) {
        if (stop) return;
        const path = trashPath(working, note);
        const index = working.findIndex(item => item.id === note.id);
        if (index >= 0) working[index] = { ...working[index], path };
        await save({ ...note, path }, note.body);
      }
      setStatus(stale.length === 1 ? 'Removed 1 project that is no longer on the host.' : `Removed ${stale.length} projects that are no longer on the host.`);
    };
    const addProjects = async (remote: Awaited<ReturnType<typeof listGitLabProjects>>, host: 'github' | 'gitlab', origin = '') => {
      // Until the shared choice is read, a repository left out on the Mac or iPhone could be added here.
      if (!selection) return;
      const entry = selectionFor(selection, activeFolder, host, origin);
      const account = needsAccount(entry) ? await hostAccount(host, origin) : '';
      if (stop) return;
      let notes = notesRef.current;
      for (const project of projectsToAdd(notes, remote, cloudLinks.current, entry, account)) {
        const key = `${project.host}:${project.fullName.toLowerCase()}`;
        if (stop || addingProjects.current.has(key)) continue;
        addingProjects.current.add(key);
        const path = uniquePath(notes, activeFolder, repoFileBase(project.name));
        const body = repoNoteBody(project);
        const id = (await repoNoteID(project.host, project.fullName, project.host === 'gitlab' ? origin : '')).toUpperCase();
        if (notes.some(note => note.id.toUpperCase() === id)) { addingProjects.current.delete(key); continue; }
        const note = noteFromFields(id, path, body, Date.now(), false);
        notes = [...notes, note];
        try { await save(note, body); }
        catch (error) {
          if (errorCode(error) !== 'CONFLICT' && errorCode(error) !== 'SERVER_RECORD_CHANGED') throw error;
        }
        finally { addingProjects.current.delete(key); }
        if (stop) return;
      }
    };
    void (async () => {
      try {
        if (gitlab) {
          const origins = [...new Set([...gitlabTokenOrigins(), ...gitlabHosts])];
          for (const origin of origins) {
            if (stop || !hasHostToken('gitlab', origin)) continue;
            const remote = await listGitLabProjects(origin);
            await removeMissing(remote, origin);
            await addProjects(remote, 'gitlab', origin);
          }
        }
        if (!stop && github && hasHostToken('github')) {
          const remote = await listGitHubRepos();
          await removeMissing(remote, 'https://github.com');
          await addProjects(remote, 'github');
        }
      } catch (error) {
        if (!stop) setStatus(error instanceof Error ? error.message : 'The repository list did not load.');
      }
    })();
    return () => { stop = true; };
  }, [demo, librarySettled, github, gitlab, activeFolder, gitlabHosts.join('\0'), tokenEpoch, folderShells, selectionKey]);
  const raindrop = isRaindropFolder(activeFolder, integrationFolders);
  const raindropRoot = integrationFolders.find(isRaindropRoot);
  const [raindropEpoch, setRaindropEpoch] = useState(0);
  const [raindropPending, setRaindropPending] = useState<RaindropPending[]>([]);
  const raindropState = useRef<RaindropSyncState>(freshRaindropState());
  const raindropAnswer = useRef<{ confirmed: Set<string>; declined: Set<string> }>({ confirmed: new Set(), declined: new Set() });
  const raindropKick = useRef<() => void>(() => {});
  useEffect(() => subscribeRaindropToken(() => setRaindropEpoch(value => value + 1)), []);
  useEffect(() => {
    if (demo || !librarySettled || !persist.current || !raindropRoot) return;
    const token = raindropToken();
    if (!token) return;
    const root = raindropRoot;
    const client = new RaindropClient(token);
    let stop = false;
    let running = false;
    const loadedBodies = new Map<string, Note>();
    const candidate = (note: Note) => note.folder === root || note.folder.startsWith(`${root}/`) || (isTrashed(note) && (note.kind === 'bookmark' || hasRaindropStamp(note.body)));
    const pass = async () => {
      if (stop || running || document.hidden || !navigator.onLine) return;
      const save = persist.current;
      if (!save) return;
      running = true;
      try {
        // The planner reads every Raindrop note's stamp, so bodies that have not loaded yet are fetched first.
        const known = new Map<string, Note>();
        for (const note of notesRef.current) {
          if (!candidate(note)) continue;
          const cached = loadedBodies.get(note.id);
          const loaded = !note.partial ? note : cached && cached.changeTag === note.changeTag && cached.path === note.path ? cached : await load.current?.(note.id);
          if (stop) return;
          if (loaded && note.partial) loadedBodies.set(note.id, { ...loaded, changeTag: note.changeTag ?? loaded.changeTag });
          if (loaded && (!isTrashed(loaded) || hasRaindropStamp(loaded.body))) known.set(loaded.id, loaded);
        }
        const working = () => [...notesRef.current.filter(note => !known.has(note.id)), ...known.values()];
        const host = {
          notes: (): RaindropSyncNote[] => [...known.values()].map(note => ({ id: note.id, path: note.path, body: note.body, modified: note.modified, trashed: isTrashed(note), editing: Object.hasOwn(draftsRef.current, note.id) })),
          save: async (id: string, path: string, body: string) => {
            const existing = known.get(id) ?? notesRef.current.find(note => note.id.toUpperCase() === id.toUpperCase());
            const note = existing ? { ...existing, path } : noteFromFields(id, path, body, Date.now(), false);
            let saved: Note | undefined;
            try { saved = await save(note, body); }
            catch (error) {
              if (errorCode(error) !== 'CONFLICT' && errorCode(error) !== 'SERVER_RECORD_CHANGED') throw error;
              const server = await load.current?.(id);
              if (!server) throw error;
              saved = await save({ ...server, path }, body);
            }
            if (saved) known.set(saved.id, saved);
          },
          trash: async (id: string) => {
            const note = known.get(id);
            if (!note) return;
            await host.save(id, trashPath(working(), note), note.body);
          },
          uniquePath: (folder: string, base: string) => uniquePath(working(), folder, base),
          now: () => Date.now(),
        };
        const answer = raindropAnswer.current;
        raindropAnswer.current = { confirmed: new Set(), declined: new Set() };
        const result = await syncRaindrop({ client, host, root, state: raindropState.current, confirmed: answer.confirmed, declined: answer.declined });
        if (stop) return;
        raindropState.current = result.state;
        setRaindropPending(result.pending);
        if (result.warning) setStatus(result.warning);
        else if (result.changes) setStatus(result.changes === 1 ? 'Synced 1 Raindrop change' : `Synced ${result.changes} Raindrop changes`);
      } catch (error) {
        if (!stop) setStatus(error instanceof Error ? error.message : 'Raindrop did not sync. Dear will try again.');
      } finally {
        running = false;
      }
    };
    raindropKick.current = () => { void pass(); };
    void pass();
    const id = window.setInterval(() => { void pass(); }, raindropPollMs);
    const wake = () => { if (!document.hidden) void pass(); };
    document.addEventListener('visibilitychange', wake);
    return () => { stop = true; window.clearInterval(id); document.removeEventListener('visibilitychange', wake); raindropKick.current = () => {}; };
  }, [demo, librarySettled, raindropRoot, raindropEpoch]);
  const answerRaindropDeletes = (remove: boolean) => {
    const ids = new Set(raindropPending.map(item => item.noteId));
    raindropAnswer.current = remove ? { confirmed: ids, declined: new Set() } : { confirmed: new Set(), declined: ids };
    setRaindropPending([]);
    raindropKick.current();
  };
  const [retiredNoticeDismissed, setRetiredNoticeDismissed] = useState(() => {
    try { return localStorage.getItem(retiredBookmarksNoticeKey) === '1'; } catch { return false; }
  });
  const [migrationDone, setMigrationDone] = useState(() => {
    try { return localStorage.getItem(bookmarksMigrationDoneKey) === '1'; } catch { return false; }
  });
  const [migratingBookmarks, setMigratingBookmarks] = useState(false);
  const legacyBookmarks = useMemo(() => {
    if (demo || !librarySettled) return [];
    const syncNotes: RaindropSyncNote[] = library.map(note => ({
      id: note.id, path: note.path, body: note.body, modified: note.modified, trashed: isTrashed(note), editing: false,
    }));
    return legacyBookmarkNotes(syncNotes);
  }, [demo, librarySettled, library]);
  const showRetiredBookmarksNotice = !demo && librarySettled && !raindropRoot && !retiredNoticeDismissed && legacyBookmarks.length > 0;
  const showImportBookmarksOffer = !demo && librarySettled && !!raindropRoot && !!raindropToken() && !migrationDone && legacyBookmarks.length > 0;
  const dismissRetiredBookmarksNotice = () => {
    setRetiredNoticeDismissed(true);
    try { localStorage.setItem(retiredBookmarksNoticeKey, '1'); } catch { /* ignore */ }
  };
  const declineLegacyBookmarksImport = () => {
    setMigrationDone(true);
    setRetiredNoticeDismissed(true);
    try {
      localStorage.setItem(bookmarksMigrationDoneKey, '1');
      localStorage.setItem(retiredBookmarksNoticeKey, '1');
    } catch { /* ignore */ }
  };
  const runLegacyBookmarksImport = async () => {
    const token = raindropToken();
    const root = raindropRoot;
    const db = persist.current;
    if (!token || !root || !db) return;
    setMigratingBookmarks(true);
    try {
      const client = new RaindropClient(token);
      const result = await importLegacyBookmarks({
        client,
        host: {
          notes: () => notesRef.current.map(note => ({ id: note.id, path: note.path, body: note.body, modified: note.modified, trashed: isTrashed(note), editing: false })),
          save: async (id, path, nextBody) => {
            const existing = notesRef.current.find(n => n.id === id);
            if (!existing) return;
            await db({ ...existing, path }, nextBody);
          },
          uniquePath: (folder, base) => uniquePath(notesRef.current, folder, base),
        },
        legacyRoot: 'Bookmarks',
        raindropRoot: root,
      });
      declineLegacyBookmarksImport();
      setStatus(`Imported ${result.imported} bookmark${result.imported === 1 ? '' : 's'} into Raindrop`);
      raindropKick.current();
    } catch (error) {
      setStatus(error instanceof Error ? error.message : 'Could not import bookmarks into Raindrop.');
    } finally {
      setMigratingBookmarks(false);
    }
  };
  const readwise = isReadwiseFolder(activeFolder, integrationFolders);
  const readwiseRoot = integrationFolders.find(isReadwiseRoot);
  const readwiseReady = !!readwiseRoot && hasHostToken('readwise');
  const [readwiseSync, setReadwiseSync] = useState({ running: false, message: '' });
  const readwiseRunning = useRef(false);
  /** The note for one Readwise item. A save that meets another device's copy reads it and merges again. */
  const upsertReadwise = async (book: ReadwiseBook, folder: string) => {
    const save = persist.current;
    const read = load.current;
    if (!save) throw new Error('Sign in to sync Readwise.');
    const id = await readwiseNoteID(book.user_book_id);
    let note = notesRef.current.find(item => item.id.toUpperCase() === id);
    if (note && (note.partial || !note.body) && read) note = await read(id) ?? note;
    for (let attempt = 1; ; attempt++) {
      const known = note && !note.partial ? note : undefined;
      const body = known ? mergeReadwiseBody(known.body, book) : readwiseBody(book);
      if (known && known.body === body) return;
      const target = known ?? noteFromFields(id, uniquePath(notesRef.current, folder, readwiseFileBase(readwiseTitle(book))), body, Date.now(), false);
      try {
        await save(target, body);
        return;
      } catch (error) {
        const code = errorCode(error);
        if (attempt >= 4) throw error;
        if (['THROTTLED', 'RATE_LIMIT_EXCEEDED', 'ZONE_BUSY', 'TRY_AGAIN_LATER'].includes(code)) {
          const seconds = Number((error as { retryAfter?: unknown }).retryAfter);
          await new Promise(resolve => setTimeout(resolve, (Number.isFinite(seconds) && seconds > 0 ? seconds : 30) * 1000));
          continue;
        }
        if ((code !== 'CONFLICT' && code !== 'SERVER_RECORD_CHANGED') || !read) throw error;
        note = await read(id);
      }
    }
  };
  /** An item deleted in Readwise sends its note to the Trash, not out of the library. */
  const trashReadwise = async (userBookId: number) => {
    const save = persist.current;
    const read = load.current;
    if (!save) return;
    const id = await readwiseNoteID(userBookId);
    let note = notesRef.current.find(item => item.id.toUpperCase() === id);
    if ((!note || note.partial || !note.body) && read) note = await read(id);
    if (!note || note.partial || isTrashed(note)) return;
    await save({ ...note, path: trashPath(notesRef.current, note) }, note.body);
  };
  const syncReadwise = async (manual: boolean) => {
    const folder = integrationFolders.find(isReadwiseRoot);
    const token = savedToken('readwise');
    if (demo || !folder || !token || !persist.current || readwiseRunning.current) return;
    readwiseRunning.current = true;
    try {
      let state = stateForKey(readReadwiseState(), await tokenKey(token));
      if (!manual && !readwiseDue(state, Date.now())) return;
      state = { ...state, lastRun: Date.now() };
      writeReadwiseState(state);
      setReadwiseSync({ running: true, message: 'Syncing Readwise…' });
      const result = await runReadwiseSync(token, state, {
        upsert: book => upsertReadwise(book, folder),
        trash: trashReadwise,
        save: writeReadwiseState,
        stopped: () => savedToken('readwise') !== token,
      }, browserDeps());
      const changed = result.upserted + result.trashed;
      setReadwiseSync({ running: false, message: !result.finished ? 'Readwise sync stopped.' : changed ? `Readwise synced: ${result.upserted} updated, ${result.trashed} moved to the Trash.` : 'Readwise is up to date.' });
    } catch (error) {
      setReadwiseSync({ running: false, message: error instanceof Error ? error.message : 'Readwise did not sync.' });
    } finally {
      readwiseRunning.current = false;
    }
  };
  const syncReadwiseRef = useRef(syncReadwise);
  syncReadwiseRef.current = syncReadwise;
  useEffect(() => {
    if (demo || !librarySettled || !readwiseReady) return;
    void syncReadwiseRef.current(false);
    const id = window.setInterval(() => { void syncReadwiseRef.current(false); }, 60_000);
    return () => window.clearInterval(id);
  }, [demo, librarySettled, readwiseReady, tokenEpoch]);
  /** The GitLab server this folder's choices belong to: the one already chosen, else the first with a token. */
  const chooserOrigin = gitlab
    ? (folderSelection?.host === 'gitlab' && hasHostToken('gitlab', folderSelection.origin) ? normalizeOrigin(folderSelection.origin) : [...gitlabTokenOrigins(), ...gitlabHosts].find(origin => hasHostToken('gitlab', origin)) ?? '')
    : '';
  const chooserReady = !demo && !!repoSelection && (gitlab ? !!chooserOrigin : github && hasHostToken('github'));
  const openRepoChooser = async () => {
    const database = hostDB.current;
    if (!activeFolder || !database || !chooserReady) return;
    const host = gitlab ? 'gitlab' : 'github';
    const folder = activeFolder;
    const origin = host === 'gitlab' ? chooserOrigin : '';
    setRepoChooser({ folder, host, origin, account: '', error: '', saving: false });
    try {
      const [book, projects, account] = await Promise.all([
        readRepoSelection(database),
        host === 'github' ? listGitHubRepos() : listGitLabProjects(origin),
        hostAccount(host, origin),
      ]);
      takeRepoSelection(book);
      const base = selectionFor(book, folder, host, origin);
      setRepoChooser(current => current?.folder === folder ? { ...current, base, projects, account } : current);
    } catch (error) {
      setRepoChooser(current => current?.folder === folder ? { ...current, error: error instanceof Error ? error.message : 'The repository list did not load.' } : current);
    }
  };
  /**
   * Save in the options sheet, as on the Mac: the choice goes to iCloud, a repository left out or hidden by an
   * option moves its note to the Trash, and one chosen again comes back. New choices get notes from the folder sync.
   */
  const saveRepoChooser = async (draft: SelectionDraft) => {
    const chooser = repoChooser;
    const database = hostDB.current;
    const save = persist.current;
    if (!chooser?.projects || !database || !save) return;
    setRepoChooser({ ...chooser, saving: true, error: '' });
    try {
      const entry = editedEntry(chooser.base, emptyEntry(chooser.host, chooser.origin), draft, chooser.projects, Date.now());
      const book = await saveRepoSelection(database, chooser.folder, entry);
      const key = (project: RemoteProject) => project.fullName.toLowerCase();
      const listed = new Set(chooser.projects.map(key));
      const before = new Set(chosenProjects(chooser.projects, chooser.base, chooser.account).map(key));
      const after = new Set(chosenProjects(chooser.projects, book.folders[chooser.folder], chooser.account).map(key));
      const inFolder = (note: Note) => note.folder === chooser.folder || note.folder.startsWith(`${chooser.folder}/`);
      const repoNotes = notesRef.current.flatMap(note => {
        if (note.partial || !note.body) return [];
        const stamp = repoFromNote(note.title, note.body);
        const name = stamp.fullName.toLowerCase();
        if (!listed.has(name) || stamp.host !== chooser.host) return [];
        if (chooser.host === 'gitlab' && normalizeOrigin(stamp.origin ?? '') !== normalizeOrigin(chooser.origin)) return [];
        return [{ note, name, title: stamp.name }];
      });
      const live = new Set(repoNotes.filter(item => !isTrashed(item.note) && inFolder(item.note)).map(item => item.name));
      let working = [...notesRef.current];
      let trashed = 0, restored = 0;
      for (const { note, name, title } of repoNotes) {
        let path = '';
        if (!isTrashed(note) && inFolder(note) && !after.has(name)) { path = trashPath(working, note); trashed++; }
        else if (isTrashed(note) && after.has(name) && !before.has(name) && !live.has(name)) { path = uniquePath(working, chooser.folder, repoFileBase(title)); live.add(name); restored++; }
        if (!path) continue;
        working = working.map(item => item.id === note.id ? { ...item, path } : item);
        await save({ ...note, path }, note.body);
      }
      takeRepoSelection(book);
      setRepoChooser(null);
      const moved = [trashed && `${trashed} moved to the Trash`, restored && `${restored} brought back`].filter(Boolean).join(', ');
      setStatus(moved ? `Saved repository choices. ${moved}.` : 'Saved repository choices.');
    } catch {
      setRepoChooser(current => current ? { ...current, saving: false, error: 'Could not save the choices in iCloud. Try again.' } : current);
    }
  };
  const noun = skills ? 'skill' : gitlab || dev ? 'project' : github ? 'repo' : 'note';
  const nouns = skills ? 'skills' : gitlab || dev ? 'projects' : github ? 'repos' : 'notes';
  const openSkill = !!current && isSkillRootNote(current);
  const openRepo = !!current && (isGithubFolder(current.folder, integrationFolders) || isGitlabFolder(current.folder, integrationFolders));
  const openDev = !!current && isDevFolder(current.folder, integrationFolders);
  const rawSource = openSkill || openRepo || openDev || accounts || house;
  const editSource = (value: string) => editDraft(rawSource ? value : fromSourceText(body, value));
  const devProject = openDev && current ? devProjectName(current.title, current.body) : '';
  const repoStamp = openRepo && current ? repoFromNote(current.title, current.body) : undefined;
  skillEditor.current = openSkill || openRepo || openDev;
  const pickedNotes = library.filter(note => picked.includes(note.id));
  const selectionDeleteLabel = `${pickedNotes.length > 0 && pickedNotes.every(isTrashed) ? 'Delete' : 'Trash'} ${picked.length} ${picked.length === 1 ? noun : nouns}`;
  const statusTone = /unable|could not|expired|offline|not found/i.test(status) ? 'warn'
    : /saved|up to date|created/i.test(status) ? 'ok' : 'idle';
  const nav = (id: string, label: string, icon: keyof typeof iconPaths, count?: number) => (
    <button key={id} type="button" className="nav" aria-pressed={filter === id} onClick={() => show(id)}>
      <LibraryIcon name={icon} />
      <span className="nav-label">{label}</span>
      {count !== undefined && count > 0 && <span className="nav-count" aria-hidden="true">{count}</span>}
    </button>
  );
  const folderNav = (folder: string, droppable = false) => {
    const iconID = resolveFolderIconID(folder, appearance.folderIcons);
    const takeDrop = (event: DragEvent) => {
      const types = event.dataTransfer ? [...event.dataTransfer.types] : [];
      if (!droppable || !types.includes('text/plain')) return;
      event.preventDefault();
      event.dataTransfer.dropEffect = 'move';
    };
    const map = !droppable && isMindMapFolder(folder, library);
    const board = map || (!droppable && isKanbanFolder(folder, library));
    const mapped = map ? mapNoteIn(library, folder, mapIDs[folder]) : undefined;
    const label = mapped && !mapped.partial ? mapped.title : !droppable && isGiftsRoot(folder) ? giftsDisplayName(folder) : folder;
    return <button key={`folder:${folder}`} type="button" className={dropFolder === folder ? 'nav drop-over' : 'nav'} aria-pressed={filter === `folder:${folder}`} aria-dropeffect={droppable ? 'move' : undefined} onClick={() => show(`folder:${folder}`)} onContextMenu={board ? event => { event.preventDefault(); setBoardMenu({ folder, x: event.clientX, y: event.clientY }); } : undefined} onDragEnter={event => {
      takeDrop(event);
      if (!droppable) return;
      const depth = Number(event.currentTarget.dataset.dropDepth || 0) + 1;
      event.currentTarget.dataset.dropDepth = String(depth);
      setDropFolder(current => current === folder ? current : folder);
    }} onDragOver={takeDrop} onDragLeave={event => {
      const depth = Number(event.currentTarget.dataset.dropDepth || 1) - 1;
      event.currentTarget.dataset.dropDepth = String(Math.max(0, depth));
      if (depth > 0) return;
      setDropFolder(current => current === folder ? null : current);
    }} onDrop={event => {
      if (!droppable) return;
      event.preventDefault();
      event.currentTarget.dataset.dropDepth = '0';
      setDropFolder(null);
      void moveNotes(draggedNoteIDs(event.dataTransfer.getData('text/plain')), folder);
    }}>
      <FolderIcon iconID={iconID} />
      <span className="nav-label">{label}</span>
    </button>;
  };
  const pathParts = current ? current.path.split('/') : [];
  const listOpen = active && !accounts && !house && !countdown && !topten && !gifts && !songs && !lightr && !prompts && !recipes && !inspiration && !clipboard && !marketplace && !kanban && !mindmap;
  const resizePane = (which: 'sidebar' | 'list', event: ReactPointerEvent<HTMLDivElement>) => {
    if (event.button !== 0) return;
    event.preventDefault();
    const startX = event.clientX;
    const origin = which === 'sidebar' ? sidebarWidth : listWidth;
    const shellWidth = shellRef.current?.clientWidth ?? 0;
    const other = which === 'sidebar' ? (listOpen ? listWidth : 0) : sidebarWidth;
    const max = paneMax(shellWidth, listOpen, other, look === 'blood');
    const min = which === 'sidebar' ? sidebarPaneMin : listPaneMin;
    const handle = event.currentTarget;
    handle.setPointerCapture(event.pointerId);
    handle.dataset.dragging = 'true';
    const previousCursor = document.body.style.cursor;
    const previousSelect = document.body.style.userSelect;
    document.body.style.cursor = 'col-resize';
    document.body.style.userSelect = 'none';
    const finish = (clientX: number) => {
      const next = clampPane(origin + clientX - startX, min, max);
      const widths = { sidebar: which === 'sidebar' ? next : sidebarWidth, list: which === 'list' ? next : listWidth };
      if (which === 'sidebar') setSidebarWidth(widths.sidebar);
      else setListWidth(widths.list);
      localStorage.setItem('dear.paneWidths', JSON.stringify(widths));
      return next;
    };
    const move = (pointer: PointerEvent) => {
      const next = clampPane(origin + pointer.clientX - startX, min, max);
      if (which === 'sidebar') setSidebarWidth(next);
      else setListWidth(next);
    };
    const stop = (pointer: PointerEvent) => {
      handle.removeEventListener('pointermove', move);
      handle.removeEventListener('pointerup', stop);
      handle.removeEventListener('pointercancel', stop);
      delete handle.dataset.dragging;
      document.body.style.cursor = previousCursor;
      document.body.style.userSelect = previousSelect;
      finish(pointer.clientX);
    };
    handle.addEventListener('pointermove', move);
    handle.addEventListener('pointerup', stop);
    handle.addEventListener('pointercancel', stop);
  };
  const nudgePane = (which: 'sidebar' | 'list', delta: number) => {
    const shellWidth = shellRef.current?.clientWidth ?? 0;
    const other = which === 'sidebar' ? (listOpen ? listWidth : 0) : sidebarWidth;
    const max = paneMax(shellWidth, listOpen, other, look === 'blood');
    const min = which === 'sidebar' ? sidebarPaneMin : listPaneMin;
    const current = which === 'sidebar' ? sidebarWidth : listWidth;
    const next = clampPane(current + delta, min, max);
    const widths = { sidebar: which === 'sidebar' ? next : sidebarWidth, list: which === 'list' ? next : listWidth };
    setSidebarWidth(widths.sidebar);
    setListWidth(widths.list);
    localStorage.setItem('dear.paneWidths', JSON.stringify(widths));
  };

  return <div ref={shellRef} className="shell" data-page={page} data-active={active ? 'true' : 'false'} data-gate={showGate ? 'true' : 'false'} data-scheme={theme.isDark ? 'dark' : 'light'} data-chrome={look} data-opacity-scope={opacityScope(appearance)} data-reduce-transparency={reduceTransparency ? 'true' : 'false'} data-translucent={!reduceTransparency && sectionOpacity(appearance) < 100 ? 'true' : 'false'} style={style}>
    <aside className="sidebar" inert={showGate}>
      <div className="brand">
        <div className="brand-mark">
          <strong>DEAR</strong>
          <img className="monogram" src="/deer.png" alt="" />
        </div>
        <p className="brand-tagline">Data Encrypted At Rest</p>
      </div>
      {active && <nav aria-label="Note collections">
        <h2>Library</h2>
        <div className="nav-group">
          {nav('all', 'All notes', 'all', counts.all)}
          {nav('pinned', 'Pinned', 'pinned', counts.pinned)}
          {nav('tasks', 'To do', 'tasks', counts.tasks)}
          {nav('trash', 'Trash', 'trash', counts.trash)}
          {nav('clipboard', 'Clipboard', 'clipboard', clips.length || undefined)}
        </div>
        <h2>Integrations</h2><div className="nav-group">
          <button type="button" className="nav" aria-pressed={marketplace} onClick={() => show('marketplace')}><FolderIcon iconID="compass" /><span className="nav-label">Marketplace</span></button>
          {integrationFolders.map(folder => folderNav(folder))}
        </div>
        {boardMenu && <KanbanMenu x={boardMenu.x} y={boardMenu.y} onClose={() => setBoardMenu(null)} items={[{ label: 'Remove Integration…', danger: true, run: () => {
          if (confirm(`Remove ${boardMenu.folder}? ${isMindMapFolder(boardMenu.folder, library) ? mapRemovalMessage : boardRemovalMessage}`)) void removeBoard(boardMenu.folder);
        } }]} />}
        <div className="nav-heading">
          <h2>Folders</h2>
          <span className="nav-actions">
            {!demo && <button type="button" className="nav-add" aria-label="Import notes" title="Import notes from Evernote, Notion, Obsidian, Apple Notes, or Markdown" disabled={!!importing} onClick={() => setImportAsk(true)}>
              <LibraryIcon name="download" />
            </button>}
            <button type="button" className="nav-add" aria-label="New folder" onClick={() => { setFolderDraft(''); setNamingFolder(true); }}>
              <LibraryIcon name="plus" />
            </button>
          </span>
        </div>
        {namingFolder && <form className="folder-create" onSubmit={event => { event.preventDefault(); addFolder(folderDraft); }}>
          <input ref={folderInput} aria-label="Folder name" value={folderDraft} placeholder="Folder name" autoFocus onChange={event => setFolderDraft(event.target.value)} onKeyDown={event => { if (event.key === 'Escape') { event.preventDefault(); setNamingFolder(false); setFolderDraft(''); } }} />
        </form>}
        {!!folders.length && <div className="nav-group">{folders.map(folder => folderNav(folder, true))}</div>}
        {!!tags.length && <><h2>Tags</h2><div className="nav-group">{tags.map(tag => nav(`tag:${tag}`, tag, 'tag'))}</div></>}
      </nav>}
      <footer>{demo
        ? <button type="button" className="btn-subtle" onClick={() => { if (Object.keys(drafts).length && !confirm('Discard sample drafts?')) return; setDemo(false); setGone([]); setTrashedDemo([]); setPage('library'); draftsRef.current = {}; setDrafts({}); }}>Exit sample library</button>
        : <span className="sidebar-badge">iCloud Notes</span>}</footer>
    </aside>
    <div className="pane-sash" role="separator" aria-orientation="vertical" aria-label="Resize sidebar" aria-valuemin={sidebarPaneMin} aria-valuenow={Math.round(sidebarWidth)} tabIndex={0} onPointerDown={event => resizePane('sidebar', event)} onKeyDown={event => {
      if (event.key === 'ArrowLeft') { event.preventDefault(); nudgePane('sidebar', -16); }
      if (event.key === 'ArrowRight') { event.preventDefault(); nudgePane('sidebar', 16); }
    }} />
    <div className="list" hidden={!active || accounts || house || topten || gifts || songs || lightr || prompts || recipes || inspiration || clipboard || marketplace || kanban || mindmap} inert={showGate}>
      <div className="list-top">
        <label className="search">
          <LibraryIcon name="search" className="ui-icon search-icon" />
          <span className="sr-only">Search {nouns}</span>
          <input ref={search} type="search" value={query} placeholder={semanticEnabled && semanticMode ? `Search ${nouns} by meaning` : `Search ${nouns}`} onChange={event => setQuery(event.target.value)} />
          {semanticEnabled && <button type="button" className={`semantic-mode-btn${semanticMode ? ' active' : ''}`} aria-pressed={semanticMode} title="Toggle meaning-based search" onClick={() => setSemanticMode(mode => !mode)}>{semanticMode ? 'Meaning' : 'Text'}</button>}
          <kbd aria-hidden="true">⌘K</kbd>
        </label>
        <div className="list-heading">
          <span className="num">{loadingLibrary && !visible.length ? 'Loading…' : `${visible.length} ${visible.length === 1 ? noun : nouns}`}</span>
          <span className="list-actions">
            {picked.length > 0 && <button type="button" className="btn-ghost btn-icon-label" onClick={() => deleteShortcut.current()}>
              <LibraryIcon name="trash" className="ui-icon" />{selectionDeleteLabel}
            </button>}
            {sortFolder && folderSort && <SortMenu value={folderSort} direction={sortDirection} change={choice => changeFolderSort(sortFolder, choice)} />}
            {!demo && <>
              {!github && !gitlab && !dev && !readwise && <button type="button" className="btn-primary-soft" onClick={() => skills ? askForSkill() : askForNote()} disabled={saving}>
                <LibraryIcon name="plus" className="ui-icon" />New {noun}
              </button>}
              <button type="button" className="btn-ghost btn-icon-label" aria-label="Refresh" title="Refresh iCloud" onClick={() => refresh.current()}>
                <LibraryIcon name="refresh" className="ui-icon" />
              </button>
            </>}
          </span>
        </div>
        {raindrop && <div className="host-tokens"><RaindropTokenForm /></div>}
        {(github || gitlab) && <div className="host-tokens">
          {github && <HostTokenForm kind="github" />}
          {gitlab && (gitlabHosts.length ? gitlabHosts : ['https://gitlab.com']).map(origin => <HostTokenForm key={origin} kind="gitlab" origin={origin} />)}
          {chooserReady && <button type="button" className="btn-ghost repo-chooser-open" onClick={() => void openRepoChooser()}>Choose Repositories and Options…</button>}
        </div>}
        {readwise && !demo && <ReadwisePanel running={readwiseSync.running} message={readwiseSync.message} onSync={() => void syncReadwise(true)} />}
      </div>
      <div className="list-items" ref={listRef} aria-busy={loadingLibrary || undefined}>
        <SkulletProvider mode={theme.isDark ? 'dark' : 'light'}>
          <Skeleton loading={loadingLibrary && !visible.length} label={`Loading ${nouns}`} id="note-list">
            {loadingLibrary && !visible.length ? (skills ? <div className="skill-list"><span className="skill-row" /><span className="skill-row" /></div> : github || gitlab ? <div className="repo-list"><span className="repo-card" /><span className="repo-card" /></div> : dev ? <div className="dev-list"><span className="dev-row" /><span className="dev-row" /></div> : <SampleNotes />) : skills
              ? <SkillRows key={`${filter}\0${query}`} notes={visible} drafts={drafts} selected={selected} picked={picked} themeStyle={style} onOpen={choose} onIcon={chooseSkillIcon} watch={watchRows} icon={(iconID, className) => <FolderIcon iconID={iconID} className={className} />} />
              : gitlab
                ? <GitLabRows key={`${filter}\0${query}`} notes={visible} selected={selected} picked={picked} onOpen={choose} onTrash={id => void removeNotes([id])} watch={watchRows} />
              : github
                ? <RepoCards key={`${filter}\0${query}`} notes={visible} selected={selected} picked={picked} onOpen={choose} onTrash={id => void removeNotes([id])} watch={watchRows} />
              : dev
                ? <DevRows key={`${filter}\0${query}`} notes={visible} selected={selected} onOpen={choose} watch={watchRows} />
                : <NoteRows key={`${filter}\0${query}`} notes={visible} selected={selected} picked={picked} onOpen={choose} watch={watchRows} scroller={listRef} />}
          </Skeleton>
        </SkulletProvider>
        {!visible.length && <div className="empty">
          <p>{loadingLibrary ? `Loading ${nouns}…` : `No matching ${nouns}.`}</p>
          {query && !loadingLibrary && <button type="button" className="btn-subtle" onClick={() => setQuery('')}>Clear search</button>}
        </div>}
      </div>
    </div>
    {listOpen && <div className="pane-sash" role="separator" aria-orientation="vertical" aria-label="Resize note list" aria-valuemin={listPaneMin} aria-valuenow={Math.round(listWidth)} tabIndex={0} onPointerDown={event => resizePane('list', event)} onKeyDown={event => {
      if (event.key === 'ArrowLeft') { event.preventDefault(); nudgePane('list', -16); }
      if (event.key === 'ArrowRight') { event.preventDefault(); nudgePane('list', 16); }
    }} />}
    <main inert={showGate}>
      <header className="topbar">
        {active && <button type="button" className="back btn-ghost" onClick={() => setPage('library')}><span aria-hidden="true">‹</span> Library</button>}
        <small role="status" className="sync-status" data-tone={demo ? 'demo' : statusTone}>
          <span className="status-dot" aria-hidden="true" />
          {demo ? 'Sample library · draft edits stay in this tab' : status}
        </small>
        <div className="topbar-end">
          {active && <AppearancePanel value={appearance} theme={theme} status={appearanceStatus} activeFolder={activeFolder} change={changeAppearance} sortDirection={sortDirection} changeSortDirection={changeSortDirection} grammarEnabled={grammarEnabled} changeGrammarEnabled={next => { setGrammarEnabled(next); saveGrammarEnabled(localStorage, next); }} statements={bridge} statementStatus={statementStatus} semanticEnabled={semanticEnabled} semanticStatus={semanticStatus} onToggleSemantic={next => { setSemanticEnabled(next); setSemanticEnabledState(next); }} onClearSemantic={() => { void semanticIndex.clear().then(() => { setSemanticVersion(v => v + 1); setSemanticStatus('Local index cleared'); }); }} saveStatements={next => {
            const url = normalizeBridge(next.url);
            const token = next.token.trim();
            if (next.url.trim() && !url) { setStatementStatus('The bridge address must be https.'); return; }
            if (token && token.length < 32) { setStatementStatus('The read token must be at least 32 characters.'); return; }
            if (next.enabled && (!url || token.length < 32)) { setStatementStatus('Add the bridge address and read token before finding statements.'); return; }
            saveBridge({ url, token, enabled: next.enabled });
            setBridge(bridgeSettings());
            setStatementStatus('Saved');
            const database = bridgeDB.current;
            if (database) void syncBridge(database).catch(() => {});
            void pushScan().catch(() => {});
          }} connectStatements={next => {
            const url = normalizeBridge(next.url);
            const token = next.token.trim();
            if (!url || token.length < 32) { setStatementStatus('Add the bridge address and read token first.'); return; }
            saveBridge({ url, token, enabled: next.enabled });
            setBridge(bridgeSettings());
            setStatementStatus('Saved');
            const database = bridgeDB.current;
            if (database) void syncBridge(database).catch(() => {});
            void pushScan().then(async () => {
              const link = await connectGmail();
              if (link) window.open(link, '_blank', 'noopener');
            }).catch(() => {});
          }} />}
          <div style={{ display: 'contents' }} onClickCapture={event => {
            if (Object.keys(drafts).length && !confirm('Sign out and discard local drafts? Download them first to keep your edits.')) {
              event.preventDefault(); event.stopPropagation();
            }
          }}><AppleSignOut /></div>
        </div>
      </header>
      <div className="main-scroll">
        {marketplace ? <MarketplaceView added={id => !!integrationFolder(id) || (id === 'kanban' && integrationFolders.some(folder => isKanbanFolder(folder, library)))} onAdd={id => setAddIntegration(id)} onOpen={id => { const folder = integrationFolder(id); if (folder) show(`folder:${folder}`); }} /> : clipboard ? <ClipboardTiles clips={clips} copied={clipCopied} copyFailed={clipCopyFailed} permission={clipPermission} onCopy={clip => { void copyClip(clip); }} onRemove={id => setClips(removeClip(id))} onClear={() => setClips(clearClips())} onAllow={() => { void readClipboard().then(snap => { setClipPermission('granted'); if (snap.text.trim() || snap.image) setClips(rememberClip(snap.text, Date.now(), undefined, snap.image)); }).catch(() => setClipPermission('denied')); }} /> : kanban ? (kanbanNote && !kanbanNote.partial ? <KanbanBoardView note={kanbanNote} store={kanbanStore} onSaveBoard={saveBoardChange} /> : <p className="kanban-wait">Loading board…</p>) : mindmap ? <MindMapTabs
          folder={mapTop}
          tabs={mapTabs}
          closed={closedMaps}
          onNew={() => createMapTab(mapTop)}
          onClose={note => closeMapTab(note, mapTop)}
          onReopen={reopenMapTab}
          onRename={renameMindMap}
          onMove={(id, index) => moveMapTab(mapTop, id, index)}
          render={(tab, editRoot, doneEditingRoot) => tab.note.partial
            ? <p className="kanban-wait">Loading map…</p>
            : <MindMapView key={tab.id} note={tab.note} store={mindMapStore} links={mindMapLinks} dark={theme.isDark} onLabel={labelMindMap} editRoot={editRoot} onEditRoot={doneEditingRoot} />}
        /> : topten ? <TopTenTiles notes={visible} watch={watchRows} publicDB={shareDB.current as unknown as import('./toptenSocial.ts').PublicCKDB | null} onSlot={(note, slot, value) => { void saveTopTenSlot(note, slot, value); }} onReorder={(note, entries) => { void saveTopTenEntries(note, entries); }} onAdd={() => { setTopTenError(''); setTopTenTopic(''); }} onRemove={note => { void removeNotes([note.id]); }} /> : house ? <HouseTiles notes={visible} watch={watchRows} onEdit={editHouse} onReset={note => { void resetHouse(note); }} onFrequency={(note, every, unit) => { void saveHouseFrequency(note, every, unit); }} onAdd={() => { setHouseError(''); setHouseForm(blankHouse()); }} onRemove={note => { void removeNotes([note.id]); }} /> : countdown ? <CountdownView notes={countdownNotes} canEdit={!demo && !!persist.current} onAdd={() => { setCountdownError(''); setCountdownForm(blankCountdown()); }} onEdit={editCountdown} onRemove={note => { void removeNotes([note.id]); }} /> : gifts ? <GiftsView notes={giftNotes} configID={giftsConfigNoteID} saving={saving} onSaveGift={saveGift} onTrash={items => { void removeNotes(items.map(note => note.id)); }} onSaveConfig={saveGiftsConfig} onUnfurl={unfurlGift} /> : songs ? <SongsView notes={songNotes} onSave={(note, songTitle, lyrics, fields) => { void saveSong(note, songTitle, lyrics, fields); }} onCreate={() => { void createSong(); }} onDelete={note => { void removeNotes([note.id]); }} onReorder={ordered => { void reorderSongs(ordered); }} /> : lightr ? <LightrView notes={lightrNotes} onSave={(note, wrapTitle, design) => { void saveLightr(note, wrapTitle, design); }} onCreate={() => { void createLightr(); }} onDelete={note => { void removeNotes([note.id]); }} /> : prompts ? <PromptsView notes={promptNotes} ticketDB={demo ? null : shareDB.current} onSave={(note, promptTitle, instructions, context) => { void savePrompt(note, promptTitle, instructions, context); }} onCreate={(name, body, config) => { void createPrompt(name, body, config); }} onDelete={note => { void removeNotes([note.id]); }} onCopy={copyPrompt} onConfig={savePromptMenus} onSecret={savePromptSecretValue} /> : recipes && !recipeShown ? <RecipesView notes={recipeNotes} onOpen={note => { open(note.id); setRecipeOpen(note.id); }} onCreate={askForNote} onImport={() => paprikaFiles.current?.click()} onDelete={note => { void removeNotes([note.id]); }} canEdit={!demo && !!persist.current} />
        : inspiration ? (inspirationNote && !inspirationNote.partial
          ? <InspirationView theme={theme} note={inspirationNote} onSave={(note, body) => { void saveInspiration(note, body); }} describe={describeInspirationImage} />
          : <p className="kanban-wait">Loading board…</p>)
        : accounts ? <AccountTiles notes={visible} watch={watchRows} onEdit={editAccount} onAdd={() => { setAccountError(''); setAccountForm(blankAccount()); }} onRemove={note => { void removeNotes([note.id]); }} onSync={syncAccounts} statements={bridge} statementStatus={statementStatus} bank={bank} onLinkBank={demo ? undefined : linkBank} onSyncBank={demo ? undefined : syncBank} onUnlinkAccount={demo ? undefined : async accountId => { const tickets = shareDB.current as unknown as import('./describe.ts').TicketDB | null; if (!tickets) return; await hideBankAccount(tickets, accountId); const notes = library.filter(note => !note.partial && !isTrashed(note) && isAccountsFolder(note.folder, integrationFolders)); const snapshot = await pullSnapshot(tickets, notes); if (snapshot) setBank(snapshot); }} onSaveStatements={next => {
            const url = normalizeBridge(next.url);
            const token = next.token.trim();
            if (next.url.trim() && !url) { setStatementStatus('The bridge address must be https.'); return; }
            if (token && token.length < 32) { setStatementStatus('The read token must be at least 32 characters.'); return; }
            if (next.enabled && (!url || token.length < 32)) { setStatementStatus('Add the bridge address and read token before finding statements.'); return; }
            saveBridge({ url, token, enabled: next.enabled });
            setBridge(bridgeSettings());
            setStatementStatus('Saved');
            const database = bridgeDB.current;
            if (database) void syncBridge(database).catch(() => {});
            void pushScan().catch(() => {});
          }} onConnectGmail={next => {
            const url = normalizeBridge(next.url);
            const token = next.token.trim();
            if (!url || token.length < 32) { setStatementStatus('Add the bridge address and read token first.'); return; }
            saveBridge({ url, token, enabled: next.enabled });
            setBridge(bridgeSettings());
            setStatementStatus('Saved');
            const database = bridgeDB.current;
            if (database) void syncBridge(database).catch(() => {});
            void pushScan().then(async () => {
              const link = await connectGmail();
              if (link) window.open(link, '_blank', 'noopener');
            }).catch(() => {});
          }} /> : active && current && (<article className={openRepo || openDev || openSkill ? 'repo-article' : undefined}>
          <div className="document-header">
            {recipeShown && <button type="button" className="recipe-back" onClick={() => setRecipeOpen('')}>‹ Recipes</button>}
            {!openSkill && !openRepo && !openDev && !accounts && !house && <input className="note-title-input" aria-label="Note title" placeholder="Note title" value={titleDraft} onFocus={() => { titleFocus.current = true; }} onBlur={() => { titleFocus.current = false; void renameCurrent(); }} onChange={event => setTitleDraft(event.target.value)} onKeyDown={event => { if (event.key === 'Enter') { event.preventDefault(); event.currentTarget.blur(); } }} />}
            <div className="document-tools">
              <span className="doc-path" title={current.path}>
                {pathParts.slice(0, -1).map((part, i) => <span key={i} className="path-seg">{part} <span aria-hidden="true">/</span> </span>)}
                <span className="path-file">{pathParts.at(-1)}</span>
              </span>
              {!openSkill && !openRepo && !openDev && !(rendered && isWelcomeNote(current)) && <div className="format-toolbar" role="group" aria-label="Markdown formatting">
                <select aria-label="Heading" value="" onChange={event => format(event.target.value as Format)}>
                  <option value="" disabled>Heading</option><option value="0">Body text</option>
                  {[1, 2, 3, 4, 5, 6].map(level => <option key={level} value={level}>Heading {level}</option>)}
                </select>
                <span className="toolbar-sep" aria-hidden="true" />
                {([
                  ['Bold', 'bold', '⌘B'],
                  ['Italic', 'italic', '⌘I'],
                  ['Code', 'code', ''],
                  ['Quote', 'quote', ''],
                  ['Checklist', 'checklist', ''],
                  ['Table', 'table', ''],
                ] as const).map(([label, action, shortcut]) =>
                  <button key={action} type="button" className="format-btn" title={shortcut ? `${label} (${shortcut})` : label} onMouseDown={event => event.preventDefault()} onClick={() => format(action)}>{label}</button>)}
              </div>}
              <div className="doc-actions">
                {!demo && <small className="save-pill" aria-live="polite">{current.partial ? 'Loading…' : saving ? 'Saving…' : hasDraft ? 'Edited' : 'Saved'}</small>}
                <span className="typing-caret" aria-hidden="true"><TextMorph>{typing && caretOn ? '▌' : ''}</TextMorph></span>
                {current && isRaindropFolder(current.folder, integrationFolders) && parseRaindrop(body).fields.url && <a className="btn-ghost" href={parseRaindrop(body).fields.url} target="_blank" rel="noreferrer">Open bookmark</a>}
                {current && !isRaindropFolder(current.folder, integrationFolders) && (current.folder === 'Bookmarks' || current.folder.startsWith('Bookmarks/')) && parseBookmark(body).url && <a className="btn-ghost" href={parseBookmark(body).url} target="_blank" rel="noreferrer">Open bookmark</a>}
                <button type="button" className="btn-ghost" title={openRepo ? 'Copy repository' : openSkill ? 'Copy skill' : 'Copy note'} onClick={() => void copyNote()} disabled={!!current.partial}>
                  <TextMorph>{copied ? 'Copied' : 'Copy'}</TextMorph>
                </button>
                <button type="button" className="btn-ghost" title={openSkill ? 'Share skill' : 'Share a one-time link'} onClick={() => void shareNote()} disabled={!!current.partial}>
                  <TextMorph>{shared}</TextMorph>
                </button>
                {!openSkill && !openRepo && !openDev && <button type="button" className="btn-toggle" aria-pressed={rendered} title={rendered ? 'Show Markdown (⇧⌘P)' : 'Render Markdown (⇧⌘P)'} onClick={toggleRendered}>
                  <LibraryIcon name="render" className="ui-icon" />{rendered ? 'Show Markdown' : 'Render Markdown'}
                </button>}
                <button type="button" className="btn-ghost" title={current && isTrashed(current) ? 'Delete forever' : 'Move to Trash'} onClick={() => void removeNotes(current ? [current.id] : [])}>
                  <LibraryIcon name="trash" className="ui-icon" />{current && isTrashed(current) ? 'Delete' : 'Trash'}
                </button>
                <button type="button" className="btn-ghost" title="Download Markdown file" onClick={() => download('md')} disabled={!!current.partial}>
                  <LibraryIcon name="download" className="ui-icon" />Download .md
                </button>
                <button type="button" className="btn-ghost" title="Download a web page that loads nothing from the internet" onClick={() => download('html')} disabled={!!current.partial}>
                  <LibraryIcon name="download" className="ui-icon" />.html
                </button>
                <button type="button" className="btn-ghost" title="Print, or choose Save as PDF" onClick={() => download('pdf')} disabled={!!current.partial}>
                  <LibraryIcon name="download" className="ui-icon" />PDF
                </button>
              </div>
            </div>
          </div>
          {semanticEnabled && !current.partial && !openSkill && !openRepo && !openDev && (() => {
            void semanticVersion;
            const dups = semanticIndex.duplicateHints(current.id, library);
            if (!dups.length) return null;
            return <div className="semantic-duplicate-hint" role="status">
              <span>Possible duplicate:</span>
              {dups.map(item => <button type="button" className="related-chip" key={item.note.id} onClick={() => open(item.note.id)}>{item.note.title} ({Math.round(item.score * 100)}%)</button>)}
            </div>;
          })()}
          <div className="editor-surface" onContextMenu={rendered && !openSkill && !openRepo && !openDev ? event => onSelectionMenu(event, window.getSelection()?.toString() ?? '') : undefined}>
            {sendMenu && <KanbanMenu x={sendMenu.x} y={sendMenu.y} onClose={() => setSendMenu(null)} items={[
              { label: 'Copy', run: () => { void navigator.clipboard.writeText(sendMenu.text).then(() => setClips(rememberClip(sendMenu.text))).catch(() => setStatus('Could not copy')); } },
              ...sendMenu.targets.map(target => ({ label: `Send to ${target.folder} / ${target.lane.name}`, run: () => sendToBoard(sendMenu.text, target) })),
            ]} />}
            {current.partial
              ? <p className="note-loading">Loading {openRepo ? 'repository' : openSkill ? 'skill' : 'note'}…</p>
              : openRepo && repoStamp
                ? <RepoBrowser stamp={repoStamp} />
              : openDev
                ? <DevBrowser project={devProject} />
              : openSkill
                ? <SkillBrowser skill={current} notes={library} drafts={drafts} demo={demo} onChange={editNoteDraft} />
              : rendered && !openSkill && isWelcomeNote(current)
                ? <WelcomeGuide markdown={body} />
              : rendered && !openSkill
                ? <RenderedEditor ref={renderedEditor} body={body} onChange={editDraft} />
                : <SourceEditor ref={editor} value={rawSource ? body : sourceText(body)} grammarEnabled={grammarEnabled && !openSkill && !openRepo && !openDev} plain={openSkill} onChange={editSource} onKeyDown={onSourceKey} onContextMenu={onSourceMenu} onPaste={event => pasteImages(event.clipboardData, event)} onDrop={event => pasteImages(event.dataTransfer, event)} />}
          </div>
          {!current.partial && current.links.length > 0 && <div className="related"><h2>Wiki links</h2><div className="related-list">{[...new Set([...body.matchAll(wikiPattern())].map(match => match[1]))].map(target => {
            const note = library.find(candidate => !isTrashed(candidate) && titleKey(candidate.title) === titleKey(target));
            return note
              ? <button type="button" className="related-chip" key={target} onClick={() => open(note.id)}><LibraryIcon name="link" className="ui-icon" />{target}</button>
              : <span className="related-missing" key={target}>{target} (not found)</span>;
          })}</div></div>}
          {library.some(note => !isTrashed(note) && note.links.includes(titleKey(current.title))) && <div className="related"><h2>Backlinks</h2><div className="related-list">{library.filter(note => !isTrashed(note) && note.links.includes(titleKey(current.title))).map(note =>
            <button type="button" className="related-chip" key={note.id} onClick={() => open(note.id)}><LibraryIcon name="link" className="ui-icon" />{note.title}</button>)}</div></div>}
          {semanticEnabled && !current.partial && !openSkill && !openRepo && !openDev && (() => {
            void semanticVersion;
            const related = semanticIndex.relatedNotes(current.id, library);
            if (!related.length) return null;
            return <div className="related"><h2>Related notes</h2><div className="related-list">{related.map(item =>
              <button type="button" className="related-chip" key={item.note.id} onClick={() => open(item.note.id)}>{item.note.title}</button>)}</div></div>;
          })()}
        </article>)}
        {active && !current && !clipboard && !marketplace && !kanban && !mindmap && !songs && !lightr && !prompts && !recipes && !inspiration && !house && !countdown && !topten && !gifts && !accounts && <section className="welcome welcome-empty">
          <p className="eyebrow">/// Dear notes</p>
          <h1>Open a {noun}.</h1>
          <p className="welcome-lead">Choose a {noun} from your library, or search by title, tag, or text.</p>
          {!github && !gitlab && !dev && !accounts && !house && !countdown && <div className="welcome-actions">
            <button type="button" className="btn-primary-soft" onClick={() => skills ? askForSkill() : askForNote()} disabled={saving}>
              <LibraryIcon name="plus" className="ui-icon" />Create a {noun}
            </button>
            {filter === 'all' && <>
              <button type="button" className="btn-ghost" onClick={() => setAddIntegration('list')}>Add Integration</button>
              <button type="button" className="btn-ghost" onClick={() => void openDocs()}>View Docs</button>
            </>}
          </div>}
          {filter === 'all' && <div className="home-bubbles">
            {homeBubbles.map(item => <button key={item.id} type="button" className="home-bubble" onClick={() => item.id === 'note' ? askForNote() : setAddIntegration(item.id)}>
              <FolderIcon iconID={item.icon} className="ui-icon" />
              {item.label}
            </button>)}
          </div>}
        </section>}
      </div>
    </main>
    {look !== 'liquid' && <footer className="blood-status" role="status">
      <span>{current?.folder || (filter === 'all' ? 'All notes' : filter)}</span>
      <span>{body.trim() ? `${body.trim().split(/\s+/).length} words` : ''}</span>
      <span>{demo ? 'Sample library' : status}</span>
    </footer>}
    <AppleSignIn />
    {showGate && <>
      <div className="sign-in-scrim" />
      <div className="sign-in-gate" role="dialog" aria-modal="true" aria-labelledby="sign-in-title">
        <div className="sign-in-card">
          <div className="brand-mark sign-in-mark">
            <h1 id="sign-in-title">DEAR</h1>
            <img src="/deer.png" alt="" />
          </div>
          <p className="brand-tagline">Data Encrypted At Rest</p>
          <p role="status">{/connect(?:ing|ed)|unable|could not|expired|offline|not found|not configured|did not complete|reload/i.test(status) ? status : signInTagline}</p>
          <button type="button" className="apple-auth" onClick={startAppleSignIn} disabled={!signInReady}>
            <svg viewBox="0 0 18 22" aria-hidden="true"><path fill="currentColor" d="M14.94 11.64c.02-2.35 1.92-3.48 2.01-3.53-1.1-1.6-2.8-1.82-3.41-1.84-1.45-.15-2.84.86-3.57.86-.74 0-1.88-.83-3.09-.81-1.59.02-3.05.92-3.87 2.35-1.65 2.86-.42 7.1 1.19 9.42.79 1.14 1.73 2.42 2.96 2.37 1.19-.05 1.64-.77 3.08-.77 1.43 0 1.84.77 3.09.74 1.28-.02 2.09-1.16 2.87-2.31.9-1.32 1.27-2.6 1.29-2.66-.03-.01-2.48-.95-2.5-3.77zM12.6 5.05c.65-.79 1.09-1.89.97-2.98-.94.04-2.08.63-2.75 1.41-.6.7-1.13 1.82-.99 2.89 1.05.08 2.12-.53 2.77-1.32z" /></svg>
            Sign In with Apple
          </button>
          {!signInReady && status.includes('Reload to try again.') && <button type="button" className="btn-ghost" onClick={() => location.reload()}>Retry</button>}
        </div>
      </div>
    </>}
    {addIntegration && <div className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby="add-integration-title" onKeyDown={event => { if (event.key === 'Escape') setAddIntegration(null); }} onClick={event => { if (event.target === event.currentTarget) setAddIntegration(null); }}>
      <div className="skill-name-card integration-card">
        {addIntegration === 'list' ? <>
          <h2 id="add-integration-title">Add Integration</h2>
          <div className="integration-choices">
            {homeBubbles.filter(item => item.id !== 'note').map(item => <button key={item.id} type="button" className="integration-choice" onClick={() => setAddIntegration(item.id)}>
              <FolderIcon iconID={item.icon} />
              <span>{item.label}</span>
            </button>)}
          </div>
          <div className="skill-name-actions">
            <button type="button" className="btn-ghost" onClick={() => { setAddIntegration(null); show('marketplace'); }}>Browse the marketplace</button>
            <button type="button" className="btn-ghost" autoFocus onClick={() => setAddIntegration(null)}>Close</button>
          </div>
        </> : addIntegration !== 'note' ? <>
          <h2 id="add-integration-title">{homeBubbles.find(item => item.id === addIntegration)?.label}</h2>
          <p>{integrationSummaries[addIntegration]}</p>
          {addIntegration === 'kanban' && <>
            <label>Board name<input aria-label="Board name" value={kanbanName} placeholder="Work" onChange={event => { setKanbanName(event.target.value); setKanbanError(''); }} /></label>
            {kanbanError && <p className="skill-name-error" role="alert">{kanbanError}</p>}
          </>}
          {addIntegration === 'mindmap' && integrationFolder('mindmap') && <p>Your Mind Map is already added. Add more maps with the + in the tab bar above the map.</p>}
          {addIntegration === 'mindmap' && !integrationFolder('mindmap') && <>
            <label>Map name<input aria-label="Map name" value={mapName} placeholder="Plans" onChange={event => { setMapName(event.target.value); setMapError(''); }} /></label>
            {mapError && <p className="skill-name-error" role="alert">{mapError}</p>}
          </>}
          <div className="skill-name-actions">
            {integrationFolder(addIntegration) && <button type="button" className="btn-primary-soft" onClick={() => { const folder = integrationFolder(addIntegration); setAddIntegration(null); if (folder) show(`folder:${folder}`); }}>Open</button>}
            {addIntegration === 'accounts' && !integrationFolder('accounts') && <button type="button" className="btn-primary-soft" onClick={() => void createAccounts()} disabled={!persist.current}>Create Accounts</button>}
            {addIntegration === 'house' && !integrationFolder('house') && <button type="button" className="btn-primary-soft" onClick={() => void createHouse()} disabled={!persist.current}>Create House</button>}
            {addIntegration === 'countdown' && !integrationFolder('countdown') && <button type="button" className="btn-primary-soft" onClick={addCountdown} disabled={!persist.current}>Add Countdown</button>}
            {addIntegration === 'gifts' && !integrationFolder('gifts') && <button type="button" className="btn-primary-soft" onClick={() => void addGifts()} disabled={!persist.current}>Add {wishListName}</button>}
            {addIntegration === 'topten' && <button type="button" className="btn-primary-soft" onClick={() => void createTopTen()} disabled={!persist.current}>{integrationFolder('topten') ? 'Add missing lists' : 'Create Top 10'}</button>}
            {addIntegration === 'songs' && !integrationFolder('songs') && <button type="button" className="btn-primary-soft" onClick={addSongs} disabled={!persist.current}>Add Songs</button>}
            {addIntegration === 'lightr' && !integrationFolder('lightr') && <button type="button" className="btn-primary-soft" onClick={addLightr} disabled={!persist.current}>Add Lightr</button>}
            {addIntegration === 'skills' && !integrationFolder('skills') && <button type="button" className="btn-primary-soft" onClick={addSkills} disabled={!persist.current}>Add Skills</button>}
            {addIntegration === 'prompts' && !integrationFolder('prompts') && <button type="button" className="btn-primary-soft" onClick={addPrompts} disabled={!persist.current}>Add Prompts</button>}
            {addIntegration === 'recipes' && !integrationFolder('recipes') && <button type="button" className="btn-primary-soft" onClick={addRecipes} disabled={!persist.current}>Add Recipes</button>}
            {addIntegration === 'inspiration' && !integrationFolder('inspiration') && <button type="button" className="btn-primary-soft" onClick={addInspiration} disabled={!persist.current}>Add Inspiration</button>}
            {addIntegration === 'kanban' && <button type="button" className="btn-primary-soft" onClick={() => void createKanban()} disabled={!persist.current || !kanbanName.trim()}>Create board</button>}
            {addIntegration === 'mindmap' && !integrationFolder('mindmap') && <button type="button" className="btn-primary-soft" onClick={() => void createMindMap()} disabled={!persist.current || !mapName.trim()}>Create map</button>}
            {addIntegration === 'raindrop' && !integrationFolder('raindrop') && <button type="button" className="btn-primary-soft" onClick={addRaindrop} disabled={!persist.current}>Add Raindrop</button>}
            {(addIntegration === 'github' || addIntegration === 'gitlab') && !integrationFolder(addIntegration) && <button type="button" className="btn-primary-soft" onClick={() => addHostIntegration(addIntegration)} disabled={!persist.current}>Add {addIntegration === 'github' ? 'GitHub' : 'GitLab'}</button>}
            {addIntegration === 'readwise' && !integrationFolder('readwise') && <button type="button" className="btn-primary-soft" onClick={addReadwiseIntegration} disabled={!persist.current}>Add Readwise</button>}
            <button type="button" className="btn-ghost" onClick={() => setAddIntegration('list')}>All integrations</button>
            <button type="button" className="btn-ghost" onClick={() => setAddIntegration(null)}>Close</button>
          </div>
        </> : null}
      </div>
    </div>}
    {raindropPending.length > 0 && <RaindropDeletes titles={raindropPending.map(item => item.title)} onDelete={() => answerRaindropDeletes(true)} onKeep={() => answerRaindropDeletes(false)} />}
    {showRetiredBookmarksNotice && <RetiredBookmarksNotice count={legacyBookmarks.length} onSetup={() => { dismissRetiredBookmarksNotice(); setAddIntegration('raindrop'); }} onDismiss={dismissRetiredBookmarksNotice} />}
    {showImportBookmarksOffer && <ImportBookmarksDialog count={legacyBookmarks.length} busy={migratingBookmarks} onImport={() => { void runLegacyBookmarksImport(); }} onDecline={declineLegacyBookmarksImport} />}
    {repoChooser && <RepoChooser host={repoChooser.host} base={repoChooser.base} projects={repoChooser.projects} account={repoChooser.account} error={repoChooser.error} saving={repoChooser.saving} onCancel={() => setRepoChooser(null)} onSave={draft => void saveRepoChooser(draft)} />}
    {accountForm && <form className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby="account-form-title" onSubmit={event => { void saveAccount(event); }} onKeyDown={event => { if (event.key === 'Escape') setAccountForm(null); }} onClick={event => { if (event.target === event.currentTarget) setAccountForm(null); }}>
      <div className="skill-name-card">
        <h2 id="account-form-title">{accountForm.id ? 'Edit account' : 'Add account'}</h2>
        <label>Name<input aria-label="Account name" value={accountForm.name} placeholder="Power" onChange={event => { setAccountForm({ ...accountForm, name: event.target.value }); setAccountError(''); }} /></label>
        <label>Provider<input aria-label="Provider" value={accountForm.provider} placeholder="Progress Energy" onChange={event => setAccountForm({ ...accountForm, provider: event.target.value })} /></label>
        <label>Account number<input aria-label="Account number" value={accountForm.account} onChange={event => setAccountForm({ ...accountForm, account: event.target.value })} /></label>
        <label>Sign-in link<input aria-label="Sign-in link" type="url" value={accountForm.signin} placeholder="https://" onChange={event => setAccountForm({ ...accountForm, signin: event.target.value })} /></label>
        <label className="account-autopay"><input aria-label="Autopay" type="checkbox" checked={accountForm.autopay} onChange={event => setAccountForm({ ...accountForm, autopay: event.target.checked })} />Autopay</label>
        <label>Entered<input aria-label="Entered" value={accountForm.bill} placeholder="0.00" onChange={event => setAccountForm({ ...accountForm, bill: event.target.value })} /></label>
        {accountError && <p className="skill-name-error" role="alert">{accountError}</p>}
        <div className="skill-name-actions">
          <button type="button" className="btn-ghost" onClick={() => setAccountForm(null)}>Cancel</button>
          <button type="submit" className="btn-primary-soft" disabled={saving || !accountForm.name.trim()}>Save account</button>
        </div>
      </div>
    </form>}
    {topTenTopic !== null && <form className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby="topten-form-title" onSubmit={event => { void saveTopTen(event); }} onKeyDown={event => { if (event.key === 'Escape') setTopTenTopic(null); }} onClick={event => { if (event.target === event.currentTarget) setTopTenTopic(null); }}>
      <div className="skill-name-card">
        <h2 id="topten-form-title">New Top 10 list</h2>
        <label>Topic<input aria-label="Topic" autoFocus value={topTenTopic} placeholder="Concerts" onChange={event => { setTopTenTopic(event.target.value); setTopTenError(''); }} /></label>
        {topTenError && <p className="skill-name-error" role="alert">{topTenError}</p>}
        <div className="skill-name-actions">
          <button type="button" className="btn-ghost" onClick={() => setTopTenTopic(null)}>Cancel</button>
          <button type="submit" className="btn-primary-soft" disabled={saving || !topTenTopic.trim()}>Create list</button>
        </div>
      </div>
    </form>}
    {countdownForm && <form className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby="countdown-form-title" onSubmit={event => { void saveCountdown(event); }} onKeyDown={event => { if (event.key === 'Escape') setCountdownForm(null); }} onClick={event => { if (event.target === event.currentTarget) setCountdownForm(null); }}>
      <div className="skill-name-card">
        <h2 id="countdown-form-title">{countdownForm.id ? 'Edit countdown' : 'Add countdown'}</h2>
        <label>Name<input aria-label="Event name" value={countdownForm.name} placeholder="New Year" onChange={event => { setCountdownForm({ ...countdownForm, name: event.target.value }); setCountdownError(''); }} /></label>
        <label>Date<input aria-label="Event date" type="date" value={countdownForm.date} onChange={event => setCountdownForm({ ...countdownForm, date: event.target.value })} /></label>
        <p className="countdown-avatar-label">Avatar</p>
        <CountdownIconPicker icon={countdownForm.icon} onPick={icon => setCountdownForm({ ...countdownForm, icon })} />
        {countdownError && <p className="skill-name-error" role="alert">{countdownError}</p>}
        <div className="skill-name-actions">
          <button type="button" className="btn-ghost" onClick={() => setCountdownForm(null)}>Cancel</button>
          <button type="submit" className="btn-primary-soft" disabled={saving || !countdownForm.name.trim()}>Save countdown</button>
        </div>
      </div>
    </form>}
    {houseForm && <form className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby="house-form-title" onSubmit={event => { void saveHouse(event); }} onKeyDown={event => { if (event.key === 'Escape') setHouseForm(null); }} onClick={event => { if (event.target === event.currentTarget) setHouseForm(null); }}>
      <div className="skill-name-card">
        <h2 id="house-form-title">{houseForm.id ? 'Edit chore' : 'Add chore'}</h2>
        <label>Name<input aria-label="Chore name" value={houseForm.name} placeholder="Replace or clean the air filter" onChange={event => { setHouseForm({ ...houseForm, name: event.target.value }); setHouseError(''); }} /></label>
        <label>Room<input aria-label="Room" value={houseForm.room} placeholder="Kitchen" onChange={event => setHouseForm({ ...houseForm, room: event.target.value })} /></label>
        <label>Every<input aria-label="Every" type="number" min={houseEveryRange.min} max={Math.max(houseEveryRange.max, houseForm.every)} value={houseForm.every} onChange={event => setHouseForm({ ...houseForm, every: Number(event.target.value) })} /></label>
        <label>Unit<select aria-label="Unit" value={houseForm.unit} onChange={event => setHouseForm({ ...houseForm, unit: event.target.value as HouseUnit })}>
          <option value="day">Days</option>
          <option value="week">Weeks</option>
          <option value="month">Months</option>
          <option value="year">Years</option>
        </select></label>
        <label>Last done<input aria-label="Last done" type="date" value={houseForm.done} onChange={event => setHouseForm({ ...houseForm, done: event.target.value })} /></label>
        {houseError && <p className="skill-name-error" role="alert">{houseError}</p>}
        <div className="skill-name-actions">
          <button type="button" className="btn-ghost" onClick={() => setHouseForm(null)}>Cancel</button>
          <button type="submit" className="btn-primary-soft" disabled={saving || !houseForm.name.trim()}>Save chore</button>
        </div>
      </div>
    </form>}
    {noteAsk && <form className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby="note-name-title" onSubmit={event => { event.preventDefault(); void createNote(noteDraft); }} onKeyDown={event => { if (event.key === 'Escape') setNoteAsk(false); }} onClick={event => { if (event.target === event.currentTarget) setNoteAsk(false); }}>
      <div className="skill-name-card">
        <h2 id="note-name-title">Name this note</h2>
        <p>You can rename it later from the title at the top of the note.</p>
        <input autoFocus aria-label="Note name" value={noteDraft} placeholder="Grocery list" onChange={event => { setNoteDraft(event.target.value); setNoteError(''); }} />
        {noteError && <p className="skill-name-error" role="alert">{noteError}</p>}
        <div className="skill-name-actions">
          <button type="button" className="btn-ghost" onClick={() => setNoteAsk(false)}>Cancel</button>
          <button type="submit" className="btn-primary-soft" disabled={saving || !noteDraft.trim()}>Create note</button>
        </div>
      </div>
    </form>}
    <input ref={importFiles} type="file" hidden multiple accept=".zip,.md,.markdown,.txt,.enex,.html,.htm" onChange={event => void runImport(event.currentTarget.files)} />
    <input ref={paprikaFiles} type="file" hidden multiple accept=".paprikarecipes,.paprikarecipe" onChange={event => void runPaprikaImport(event.currentTarget.files)} />

    <input ref={element => { element?.setAttribute('webkitdirectory', ''); importFolderInput.current = element; }} type="file" hidden onChange={event => void runImport(event.currentTarget.files)} />
    {importing && <p className="import-progress" role="status">{importing}</p>}
    {importAsk && <div className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby="import-title" onKeyDown={event => { if (event.key === 'Escape') setImportAsk(false); }} onClick={event => { if (event.target === event.currentTarget) setImportAsk(false); }}>
      <div className="skill-name-card">
        <h2 id="import-title">Import notes</h2>
        <p>Choose an export from Notion or Lex (.zip), Evernote (.enex), Apple Notes (.html), or Markdown files. Choose a folder for an Obsidian vault or an exported folder.</p>
        <p>Pictures come along inside each note. Folders keep their names, and notes already in Dear are skipped.</p>
        <div className="skill-name-actions">
          <button type="button" className="btn-ghost" onClick={() => setImportAsk(false)}>Cancel</button>
          <button type="button" className="btn-ghost" onClick={() => importFolderInput.current?.click()}>Choose folder</button>
          <button type="button" className="btn-primary-soft" autoFocus onClick={() => importFiles.current?.click()}>Choose files</button>
        </div>
      </div>
    </div>}
    {skillAsk && <form className="skill-name-dialog" role="dialog" aria-modal="true" aria-labelledby="skill-name-title" onSubmit={event => { event.preventDefault(); if (skillURL.trim()) void installSkill(); else void createNote(skillDraft); }} onKeyDown={event => { if (event.key === 'Escape') setSkillAsk(false); }} onClick={event => { if (event.target === event.currentTarget) setSkillAsk(false); }}>
      <div className="skill-name-card">
        <h2 id="skill-name-title">Add a skill</h2>
        <p>Paste a skill URL to install it, or name a new skill to start from the template.</p>
        <input autoFocus aria-label="Skill URL" value={skillURL} placeholder="https://github.com/owner/repo/tree/main/skills/pdf" onChange={event => { setSkillURL(event.target.value); setSkillError(''); }} />
        <p className="skill-name-path">GitHub, GitLab, or a SKILL.md address.</p>
        <input aria-label="Skill name" value={skillDraft} placeholder="research and analysis" onChange={event => { setSkillDraft(event.target.value); setSkillError(''); }} />
        <p className="skill-name-path">~/.agents/skills/{skillFolderName || '…'}/SKILL.md</p>
        {skillError && <p className="skill-name-error" role="alert">{skillError}</p>}
        <div className="skill-name-actions">
          <button type="button" className="btn-ghost" onClick={() => setSkillAsk(false)}>Cancel</button>
          <button type="button" className="btn-ghost" disabled={saving || !skillURL.trim()} onClick={() => void installSkill()}>Install</button>
          <button type="submit" className="btn-primary-soft" disabled={saving || (!skillURL.trim() && !skillFolderName)}>{skillURL.trim() ? 'Install' : 'Create skill'}</button>
        </div>
      </div>
    </form>}
  </div>;
}

const params = new URLSearchParams(location.search);
const shareToken = params.get('share');
const topTenToken = params.get('topten');
const plaidResume = location.pathname === oauthPath || location.pathname === donePath;
createRoot(document.getElementById('root')!).render(
  plaidResume ? <PlaidResume done={location.pathname === donePath} /> : topTenToken ? <TopTenSocialPage token={topTenToken} /> : shareToken ? <SharePage token={shareToken} /> : <App />
);
