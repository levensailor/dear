# Dear

A Bear-style markdown notes app you control, for Mac, iPhone and iPad, and the web. Notes sync through a private CloudKit database in your own iCloud account and are encrypted at rest; DEAR stands for Data Encrypted At Rest. Logo is a deer.

By Jeff Levensailor. Published by Levensailor, LLC. Contact: support@dearnotes.app.

## Links

| What | Where |
| --- | --- |
| Home page, features, and screenshots | https://dearnotes.app |
| Switch from another app, including Mem | https://dearnotes.app/switch, https://dearnotes.app/switch-from-mem |
| Web app | https://my.dearnotes.app |
| Integration marketplace | https://marketplace.dearnotes.app |
| Mac app (signed DMG, updates itself) | https://github.com/levensailor/dear/releases/latest |
| Privacy Policy, Terms of Use, Data Retention | https://dearnotes.app/privacy, https://dearnotes.app/terms, https://dearnotes.app/data-retention |

**Signing in.** There is no Dear account. The Mac and iPhone apps use the iCloud account already on the device. On the web, open https://my.dearnotes.app and choose Sign in with Apple; Apple's window signs you in to your private CloudKit database, and Dear never sees your password. Before you sign in, the web app offers a sample library. Signing out clears the session and the note cache in that browser.

**Old links.** `https://dearnotes.app/?share=`, `?add=`, and `?sample=` links redirect to my.dearnotes.app, and `https://dearnotes.app/marketplace` redirects to the marketplace.

- **Notes are plain `.md` files** stored locally, and **synced through CloudKit** (a private database in the user's own iCloud account). iCloud Drive does not need to be on, and users configure nothing.
- Live markdown styling, `#nested/tags`, real folders, pins, trash, todo list, search.
- Rendered notes draw `$...$` and `$$...$$` math with KaTeX and ```` ```mermaid ```` blocks as theme-colored diagrams, from one bundled renderer on the Mac, iPhone, and web that makes no network requests.
- **Search by meaning** (off by default): Settings > Semantic Search on the Mac and iPhone, or the Appearance panel on the web, adds meaning-based search, related notes, and duplicate hints under the editor. Embeddings are computed and cached on each device and never synced; see [docs/semantic-search.md](docs/semantic-search.md).
- **Grammar check** (web): an opt-in, offline Harper check in source mode, run in a background worker. It skips code, front matter, and Skills, and is turned on or off in the Appearance panel.
- 9 themes + System + custom colors, font, size and spacing, synced via iCloud.
- **Look** in Settings on the Mac and iPhone, or the Appearance panel on the web: **Liquid Glass** is the default. **Blood** uses flat panels, a compact toolbar, and a status band, with Blood Light and Blood Dark following System or the light or dark side of the saved Liquid Glass theme. Switching back restores that theme.
- **Opacity** in the same place: 20% to 100% in steps of 5, synced via iCloud. **Full app** fades the backgrounds of every section, including the open note, integration screens, and the Dear headline. **Menu only** fades the sidebar and the list beside it and leaves the content solid. Text and controls stay fully opaque, and Reduce Transparency keeps every section solid.
- Import notes: in Dear's sidebar `+` menu choose Import Notes (on the web, the import button next to Folders, or `https://my.dearnotes.app/?import=1`). It reads Obsidian vaults (folder or ZIP), Notion Markdown & CSV ZIPs (Part ZIPs included; page IDs drop off names and page links become `[[wiki links]]`), Evernote `.enex` notebooks (tags, checklists, and pictures), Apple Notes HTML exports (folders, checklists, formatting, and images), Markdown from Apple Notes, Lex, or any app, and Bear `.bear2bk` backups (dates, pins, trash, and archive). Re-importing never duplicates: each note is matched to the existing note with identical text, and only missing attachments are added. On the Mac and iPhone, images and files are stored under `_Attachments/<note id>/`, synced as CloudKit assets; the web stores pictures in the note as data URLs up to the 1 MB record limit. The shared text rules are in `Dear/Model/ImportFormats.swift` and `web/src/importer.ts`, kept in step by `shared/import-fixtures.json`. The public guide is at `https://dearnotes.app/switch`. The Mem shutdown guide is at `https://dearnotes.app/switch-from-mem` (`/migrate/mem` redirects there): export a Markdown ZIP from Mem and import it; Dear does not import JSON dumps.
- **Export and share a note** as Markdown, HTML, or PDF. Mac: File > Export, or the Share menu above the note (Send as… opens the share menu, Export as… saves a file). iPhone: the Share menu opens the share sheet, which also offers Save to Files. Web: Download .md, .html, and PDF (the print dialog's Save as PDF). Markdown carries attached pictures inside as data URLs; HTML and PDF use the same renderer as the editor and load nothing from the internet. When the Vault's patterns find a password, key, or number in the note, Dear asks first and can mask each one as `••••`.
- **Integrations** (sidebar > Integrations > `+`): most keep a folder of notes, and the launch button beside a note's title opens what it's about. Notes owned by an integration appear on that integration's page; All Notes, Pinned, Untagged, Todo, tag views, Quick Open, and Spotlight leave them out. The same rule applies on the Mac, iPhone, and web through `NotePaths.isIntegrationOwned` in `Dear/Model/NotePaths.swift` and `isIntegrationOwned` in `web/src/library.ts`, checked by the `integrationOwned` cases in `shared/note-fixtures.json`.
  - **Kanban**: named boards of lanes and cards on the Mac, iPhone, and web. Drag cards within or across lanes, pull a card or lane off the board to remove it with Undo, and sync each card as its own iCloud record.
  - **Mind Map**: named mind maps on the Mac, iPhone, and web, kept as browser-style tabs above the canvas (add, rename, reorder, and close to the Trash). Add siblings and children from the keyboard or the plus beside each node, edit titles inline, fold branches with hidden counts, select several nodes at once, and use the node context menu or Focus to work on one branch. Any node drags with its subtree and stays where it is dropped; it reconnects only when dropped on another node or with Space held, Option-Command-R returns it to automatic layout, and Shift-Return adds a main node of its own. Command-L or Create Connection, then a click on another node, or a Shift-drag between nodes, draws a cross connection between nodes that are not parent and child. A plain click or tap on empty canvas saves any title being edited and clears the selection. Every action undoes in one step, and the whole map exports as PNG or PDF. Each node and each cross connection syncs through iCloud as its own record.
  - **Accounts**: a tile for each monthly bill on the Mac, iPhone, and web, with a countdown, frequency wheels, and the last twelve months of Gmail statements drawn as a chart through the optional bill bridge.
  - **Skills** (Mac and iPhone): agent skills from `~/.agents/skills/<name>/SKILL.md` kept as raw markdown tiles, with on-device safety checks for lines to review. The Mac creates and edits the files; the iPhone and web show the synced notes.
  - **Calendar** (Mac and iPhone): shows today's and tomorrow's Apple Calendar events, including iCloud, Google, Exchange, and Outlook calendars on the device. Add it from the Marketplace and choose **Allow Calendar Access**; Dear reads events and does not change them. If access is denied, open the system settings from the Calendar page, allow full access, and choose **Check Again**. Selecting an event opens or creates its note in the Meetings folder with the date, time, location, video link, attendees, and agenda. Each occurrence of a recurring event gets its own note. Any Prompts note can serve as the meeting note template, with variables such as `{{title}}`, `{{date}}`, `{{time}}`, `{{datetime}}`, `{{location}}`, `{{attendees}}`, `{{video}}`, `{{agenda}}`, and `{{calendar}}`. Meeting notes sync through iCloud; the Calendar integration itself is not on the web.
  - **GitHub** / **GitLab**: a note per repository or project. A personal access token saved on the Mac, iPhone, or web app is stored in the private iCloud database and works on the others. GitLab works with gitlab.com or your own server.
  - **Readwise**: a note per book, article, or podcast in a Readwise folder, with its metadata and highlights. Sync runs on launch, every 15 minutes, and from Sync; text under `## My notes` is kept. The Readwise token is shared across clients like the GitHub and GitLab tokens.
  - **Dev Folder** (macOS): a project for each folder in a directory such as `~/dev`. Selecting a project shows a read/write editor above a folder navigator, and edits save to the project's files; launch opens the project in VS Code.
  - **Lightr**: a lighter-wrap studio on the Mac, iPhone, and web. Paste or add art, move it on a 2.64 × 2.71 in wrap, preview it on a lighter, remove a background, and print a six-slot US Letter sheet. Each wrap is a note and syncs through iCloud.
  - **Inspiration**: a globe of bubbles on the Mac, iPhone, and web. Click a spot on the globe without spinning it and a plus appears there; choose it to add a bubble at that spot, or press + to add one facing you. Click a bubble to name it or add a photo that fills the circle, drag it, then click the globe to save its place. Leaving and coming back shows the same globe. The board is a note and syncs through iCloud.
  - **Songs**: a lyrics editor and setlist on the Mac, iPhone, and web. The page shows an iPhone and where the current lyric page lands, with pink and green cues, page breaks, and chord pills you drag onto the screen. Each song is a note in a Songs folder and syncs through iCloud.
  - **Prompts**: prompt notes on the Mac, iPhone, and web. Write `{{name}}` where a value goes. Opening a prompt lists each name once as a field; Copy fills them in, puts the text on the clipboard, and records it in clipboard history. Each prompt is a note in a Prompts folder and syncs through iCloud.
  - **Vault** (Mac and iPhone, added from the marketplace; it owns no folder): finds passwords, PINs, keys, tokens and card or account numbers in your notes, on device (patterns, plus Apple Intelligence when it's on). Unlocks with Touch ID or your password, keeps values masked until revealed, clears copied values from the clipboard after a minute, and locks after five minutes.
  - **WordPress** (Mac only for now, added from the marketplace; it owns no folder): publishes a note to a self-hosted WordPress site (5.6 or later, over https) as a draft post in block editor format. Setup asks for the site address, your username, and an Application Password (wp-admin > Users > Profile > Application Passwords); Check Connection must succeed before the site is added. The password stays in this Mac's Keychain only (`dear.wordpress.<id>`), never in notes, the integrations file, iCloud, or logs. In a note, Share > Publish to WordPress (draft) creates the draft, and later Update on WordPress sends the new text to the same post without changing its status. Headings, paragraphs, bold, italic, strikethrough, code, links, nested lists, quotes, rules, fenced code, and tables convert to core blocks; task boxes become plain list items, `[[wiki links]]` become their text, inline `#tags` are dropped, and images are left out with a warning. Choosing the site under Integrations shows its sign-in, Check Connection, Replace Application Password, and each published note with Edit in WordPress.
  - **Raindrop**: your Raindrop.io bookmarks as notes on the Mac, iPhone, and web. Paste a Raindrop Test token (create an app at app.raindrop.io/settings/integrations); it stays in the Keychain or browser and syncs through its own private iCloud record. Collections become folders and each bookmark a note with its link, excerpt, tags, note, and highlights. Edits, new notes, and moves go back to Raindrop, and a trashed note moves the bookmark to Raindrop's Trash, never deleting it for good. Each client checks Raindrop once a minute and scans only when something changed, within Raindrop's 120 requests a minute. Existing Chrome Bookmarks notes are kept untouched as ordinary notes and can be imported into Raindrop in one step.
  - **House**: a scheduler of household chores. Each small tile has a countdown badge in its corner and two wheels, 1 to 10 and days, weeks, months, or years, that save how often as soon as they settle. Reset records that you did it today. An empty folder starts from an everyday upkeep list, from an oil change to an air filter every 3 months. The notes sync through iCloud to the Mac, iPhone, and web.
  - **Top 10**: ranked lists as tiles in the Accounts layout. Each tile shows its title and slots 1 to 10 that you edit in place or drag to reorder, and a plus tile adds a list for any topic. **This or that** is optional: it places a new item by comparing two titles at a time, or **Re-rank this list** reorders the whole list, and never replaces dragging. Skip, Undo, and Too close to call are available during comparisons; on the Mac and web, the left and right arrows choose and Esc leaves. **Rank-Off** and **Group list** share a list with friends; see [Top 10 Social](#top-10-social-rank-off--taste-match). Adding Top 10 seeds nine empty lists, from Comedies to Live Performances, without duplicating ones already there. The notes sync through iCloud to the Mac, iPhone, and web.
  - **Wish List**: lists of things you want and gifts you plan to give. It starts with My wish list; add more lists, each with an optional date and the people you're shopping for. Paste a product link anywhere on the board, or choose Add item, to add a card with its photo, store, price "as of", and stock; on the Mac and iPhone an Amazon link also brings its photo, and Amazon, Target, and blocked pages on the web are named from the link instead. Any item without a photo takes one you paste (Cmd/Ctrl+V), drop, or choose, scaled to the same small thumbnail, and an item with a link offers Get photo to read the page again. Mark each item Wanted, Purchased, or Received, set Must have or Nice to have, a quantity, and who it is for, and sort by priority, price, date added, or status. Each item keeps its own price and currency, with no budgets or tax. Wrapping and hiding sit in a collapsed Gift details section, and Duplicate list (people only), Currency, CSV, rename, and delete are in the list's ⋯ menu. The folder is still stored as `Gifts` so older versions keep finding every item. Item notes stay out of All Notes, Spotlight, and Siri suggestions, and sync through iCloud to the Mac, iPhone, and web.
  - **Recipes**: a photo card for each recipe on the Mac, iPhone, and web; a card opens the recipe note with its photo, times, stars, ingredients, and instructions. Import from Paprika, next to New recipe on the board, reads a `.paprikarecipes` export (or a single `.paprikarecipe`) and updates changed recipes on a re-import instead of adding copies. A recipe without a photo gets one from its recipe page or a free photo library, with credit.
- **Quick Capture** without finding Dear first. iPhone: add Dear Quick Capture to Control Center, the Lock Screen, or the Action button, or add the Quick Capture Lock Screen widget. Mac: File > Quick Capture… (Control-Cmd-N). Captures save to an `Inbox` folder; Apple Intelligence (macOS 26 or iOS 26) names a capture that has no title, and otherwise its first line does. Record dictates a voice note that Apple's Speech framework transcribes on the device; the audio is deleted after transcription and only the text is saved. Any app can open the sheet with `dear://v1/capture`.
- **Shortcuts and Siri**: Capture Note, Append to Note, Search Notes, Open Note, Quick Capture, Reset Chore, Add Card to Board, and Copy Prompt, on the Mac and iPhone. Capture Note saves text without opening Dear, so a shortcut set to show in the share sheet captures from any app.
- **AI agents (MCP, macOS)**: Settings > AI agents (MCP) > Let AI agents read my notes starts an MCP server at `http://127.0.0.1:47833/mcp` that only this Mac can reach. Copy Cursor config gives the `mcp.json` entry, and Copy Claude Code command gives `claude mcp add --transport http dear …`; both carry a bearer token that stays in the Keychain (New Token replaces it). Tools: `search_notes` and `list_notes` (filter by folder or tag; the Trash and integration boards such as Songs and Kanban are left out unless `include_boards` is set), `list_folders`, `read_note`, `read_section`, and, after you turn on Let agents edit notes, `create_note`, `append_to_note`, `replace_section`, and `str_replace`. Secrets the Vault's patterns detect reach the agent as `[redacted …]`, every edit must name the version it read, notes with unsaved typing or that belong to an integration board are refused, and each edit keeps the old text in Version History. Skills in `~/.agents/skills` are served through MCP's Skills extension (SEP-2640, `io.modelcontextprotocol/skills`): `skills/list` and `skills/get` return each skill's front matter and a SHA-256 manifest of its files, and `resources/read` and `resources/directory/read` read `skill://<name>/…` files without leaving that skill's folder. The folder is read on each request, so adding, editing, or trashing a skill shows up without a restart, and nothing the server returns leaves the Mac.
- **Links for launchers and automation**: `dear://v1/open`, `search`, `create`, `append`, and `card` work on the Mac and iPhone, and `https://my.dearnotes.app/?open=<id>` opens a note on the web. Routes that change notes need the per-device write token from Settings > Links. The Mac also keeps a titles-only `~/Library/Application Support/Dear/index.json` for launchers to search. The contract is in [docs/url-scheme.md](docs/url-scheme.md).
- **Auto update** (macOS): Sparkle checks GitHub Releases every hour and asks before installing. Dear > Check for Updates… checks now.

## Build
```
brew install xcodegen
scripts/fetch-sparkle.sh    # downloads Sparkle (auto update) into Vendor/, checksum-verified
xcodegen generate
open Dear.xcodeproj
```
For iCloud sync, set `DEVELOPMENT_TEAM` in `project.yml` (or pick your team in Xcode > Signing), regenerate, and enable iCloud in your account. Without a team the app runs and stores notes in `~/Documents/Dear`.

Releases build on a self-hosted runner (label `dear-mac`); see `.github/workflows/release.yml`.

## Marketing site (dearnotes.app)

`site/` is an Astro 7 and Tailwind v4 site built from the [AstroWind](https://github.com/arthelokyo/astrowind) template (MIT, see `site/LICENSE.md`). It is deployed by the Vercel project `dear-site` (root directory `site`, production branch `main`) on `dearnotes.app`, `www.dearnotes.app` (redirects to the apex), and `marketplace.dearnotes.app`.

- Every product name, address, and legal value lives under `dear:` in `site/src/config.yaml`.
- The marketplace page is built from `shared/integrations.json`, the integration summaries in `web/src/welcome.ts`, and `shared/folder-icons.json`. `site/middleware.ts` serves it at the root of `marketplace.dearnotes.app`.
- `site/vercel.json` redirects old app links on the apex to my.dearnotes.app and sets the security headers. The site sets no cookies and loads no third-party scripts.
- From `site/`: `npm ci`, `npm run dev`, `npm run check`, `npm run build`, and `npm run test:browser`. Site checks runs on pushes to `main` and pull requests that touch `site/`, `shared/`, or `web/src/welcome.ts`.
- `scripts/screenshots.sh [mac] [iphone] [web]` rebuilds the screenshots in `site/src/assets/screenshots/` from `shared/demo-library/`. It builds Debug apps under a separate bundle id and points them at the demo library with the DEBUG-only `DEAR_DEMO_LIBRARY` variable, so your own library is never opened. The Mac capture needs Screen Recording permission for the terminal that runs it.

Docs: [CloudKit schema](CLOUDKIT.md), [bill bridge](dear_mcp_bridge/README.md), [competitive analysis](docs/COMPETITIVE_ANALYSIS.md), [roadmap](docs/ROADMAP.md), [contributing](CONTRIBUTING.md), [changelog](CHANGELOG.md). Icon source: `tools/deer-icon.png`, render with `tools/render-icons.swift`.

## Dear in Blood

`blood/` is a desktop Dear notes library written in Blood 0.0.23 with [BloodHeroUI](https://porabuild.com/bloodheroui/llms.txt). It uses that page's `package.blood` Git pins (`v0.1.4`) and `hero.*` controls. The window shows the DEAR wordmark, All Notes, Pinned, Todo, Trash, folders, and tags. Notes open as rendered Markdown; Show Markdown is the source editor. The library starts from the Welcome note and `shared/demo-library/` titles. New note asks for a name, a rename keeps the note id, and Move to Trash asks first. Notes stay in the open window.

Install Blood 0.0.23, then from `blood/`:

```
blood pkg lock
blood load .
blood check
blood lint
blood test --guard
blood run
```

Blood checks on GitHub Actions installs the same compiler and runs that sequence on every push that touches `blood/`.

## Dear Web (my.dearnotes.app)

The web app is the Vite project in `web/`, deployed by the Vercel project `dear` (root directory `web`, production branch `main`) at https://my.dearnotes.app. Run `npm ci`, `npm test`, and `npm run dev` from `web/`; `npm run test:browser` runs the Playwright tests. With no CloudKit configuration the site offers the sample library from `shared/demo-library/`.

1. Vercel Production environment: `VITE_CLOUDKIT_API_TOKEN` (the Production CloudKit API token) and `VITE_CLOUDKIT_ENVIRONMENT=production`. The token's Allowed Origins in CloudKit Console must include `my.dearnotes.app`. The app uses the Production environment only at `VITE_APP_ORIGIN` (default `https://my.dearnotes.app`), so preview deployments never connect to Production. `VITE_MARKETPLACE_URL` defaults to `https://marketplace.dearnotes.app`.
2. Leave ordinary preview deployments without a CloudKit token. To test against Development, deploy to a stable hostname with a Development token restricted to that origin and `VITE_CLOUDKIT_ENVIRONMENT=development`.
3. Use Apple CloudKit JS's default sign-in flow. Do not use an Apple OAuth key, a server-to-server key, or a user's web auth token in the browser.

### Share endpoint

`web/api/share.py` is a FastAPI function on the same project. `POST /api/share/open` reads a `DearShare` record from the public database with a CloudKit server-to-server key, deletes it, and only then returns it, so a link opens once. `GET /api/share/sweep` runs daily from the Vercel cron in `web/vercel.json` and deletes links past their 7-day expiry. Logs go to the console and a 1 MB rotating file (3 copies) in `/tmp`, with Eastern timestamps, function names, and line numbers; they never contain tokens or note text.

1. Create a key pair: `openssl ecparam -name prime256v1 -genkey -noout -out eckey.pem`, then `openssl ec -in eckey.pem -pubout`. Add the public key under Tokens & Keys > Server-to-Server Keys in each CloudKit environment. Keep `eckey.pem` out of the repository.
2. Set these on the Vercel project, Production with the Production key and Preview with the Development key: `CLOUDKIT_CONTAINER`, `CLOUDKIT_ENVIRONMENT`, `CLOUDKIT_KEY_ID`, `CLOUDKIT_PRIVATE_KEY` (Sensitive), and, in Production, `CRON_SECRET` (Sensitive). See `web/.env.example`.
3. `DearShare` grants no READ to `_world`, so shares cannot be listed. The `DearShareService` security role reads and writes them: assign it, in CloudKit Console, to the user record the key acts as (the `users/caller` record name for the key) in Development and Production.
4. `pytest web/test/test_share_api.py` runs the endpoint tests; Web checks runs them on every push.

The same function serves `POST /api/inspiration/describe`, which names an image pasted onto the web Inspiration globe. CloudKit web auth tokens are single-use, so the signed-in browser first creates a two-minute `DearShare` ticket (note `inspiration-describe`) that only an iCloud user can create; the endpoint deletes it, sends the image through Vercel AI Gateway to `INSPIRATION_MODEL` (default `google/gemini-2.5-flash`) with zero data retention required, and returns a 3 to 15 character title. It authenticates to the Gateway with the deployment's `x-vercel-oidc-token` header, or `AI_GATEWAY_API_KEY` when set. The Mac and iPhone name images on the device with Vision and Apple Intelligence instead.

### Top 10 Social (Rank-Off & Taste Match)
Top 10 tiles on Mac, iPhone, and web can publish a `DearTopTenChallenge` record to CloudKit's public database and share `https://my.dearnotes.app/?topten=<token>`, and include a **Rank Offs** button per topic for current and past Rank Offs and responses. Friends play in the browser with no iCloud account through `web/api/topten.py`:
- `GET /api/topten/challenge?t=<token>`: fetches the challenge with the server-to-server key and returns only the topic title, owner name, `mode`, item count, and slot limits (never the owner's items or other friends' responses).
- `POST /api/topten/respond`: takes JSON `{"token": "<token>", "displayName": "<name>", "order": ["<first>", "<second>", "<third>"]}`, is rate-limited per IP, validates display name (1–40 chars) and the friend's own 3–10 unique entries (max 120 chars each), computes Taste Match (`RBO_ext`, p=0.9) server-side, writes `DearTopTenResponse` (with the SHA-256 of a fresh viewer key) to CloudKit's public database, and returns `responseId`, `viewerKey` (shown once), the owner's list, and all submitted friends' lists.
- `GET /api/topten/results?t=<token>&r=<responseId>` with header `X-Dear-Viewer-Key: <viewerKey>`: returns the owner's list and all submitted friends' lists only for a response of that Rank-Off presented with its own viewer key (403 `unauthorized` otherwise), and returns 410 if the Rank-Off was revoked or expired.
- `GET /api/topten/owner?t=<token>` with header `X-Dear-Owner-Key: <ownerKey>`: the owner's Rank Offs history. Returns `{"state":"ready","responses":[{id, displayName, order, score, created}]}` only when the key's SHA-256 matches the challenge's `ownerKeyHash` (403 `unauthorized` otherwise), including after the Rank-Off is revoked or expires, until the daily sweep deletes it. The owner key is made on the publishing device and kept in its local history; friends cannot read `DearTopTenResponse` from CloudKit at all.
- `GET /api/topten/og?t=<token>` & `GET /api/topten/page?topten=<token>`: serves a 1200×630 PNG Open Graph card and HTML meta tags showing only the list topic (never item names).
- `GET /api/topten/sweep`: daily cron at 09:29 UTC, requiring `Authorization: Bearer <CRON_SECRET>`, deleting expired `DearTopTenChallenge` records and their `DearTopTenResponse` records.

Each function instance allows 20 submissions and 60 reads (challenge, results, and owner combined) per minute per IP, returning 429 above that. A link that already has its maximum of 20 responses returns 410 `full` to new visitors. The function uses the same `CLOUDKIT_*` and `CRON_SECRET` settings as the share endpoint. Two optional variables apply only to this function: `DEAR_APP_ORIGIN` sets the origin of preview image links (default `https://my.dearnotes.app`), and `DEAR_TOPTEN_LOG_DIR` sets the folder for its rotating log (default `/tmp`). From `web/`, `python -m pytest -q test/test_topten_api.py` runs its tests, as Web checks does.

**Group lists.** The **Group list** button on a Top 10 tile publishes the same record with `mode` `group`. The owner's list counts as one vote once it has 3 or more items. Otherwise `items` is left out and the owner only collects lists. Everyone adds their own 3–10 picks through the link, with the same privacy rules, 20-response cap, 7-day expiry, and revoke as a Rank-Off. After submitting, each member sees the group's consensus Top 10 and fun stats, and the owner sees the same in **Rank Offs**:
- Consensus is a Borda count: #1 is worth 10 points, #2 is worth 9, and so on. Items match by normalized text. Ties break by how many members included the item, then alphabetically by normalized text in code point order.
- **Most controversial** is the item with the largest rank variance among members who included it. **Closest to the group** and **the outlier** are the members with the highest and lowest `RBO_ext` against the consensus. The outlier appears only when there are 3 or more members and it differs from the closest.
- The share text, `Dear Group Top 10 · <topic>` / `<n> lists · <percent>% in sync with the group`, names no items.

Scoring (`RBO_ext` `p=0.9` Taste Match and normalization) and the owner-key hash are verified in Swift, TypeScript, and Python against `shared/topten-social-fixtures.json`. The group Borda consensus and its stats are verified in Swift and TypeScript against the same file.

`DearTopTenChallenge` and `DearTopTenResponse` are declared in `cloudkit/Schema.ckdb` (fields and grants in [CLOUDKIT.md](CLOUDKIT.md)) and are included in the Production snapshot `cloudkit/Schema.production.ckdb`. In a new container, deploy them to Production (CloudKit Console > Deploy Schema Changes) before sharing links. If a save is refused, Mac, iPhone, and web show an error instead of sharing a link. Links created before the record types were deployed still show "not found"; create a new Rank-Off to share again.

### Product link endpoint

`POST /api/unfurl` in `web/api/unfurl.py` reads product details for a Wish List link pasted on the web. The signed-in browser creates a short-lived `DearShare` ticket (`gifts-unfurl`), which the endpoint deletes before fetching the page. It returns normalized product fields and a small JPEG thumbnail, and uses the same CloudKit server settings as the share endpoint. Amazon and Target links return manual entry. From `web/`, `python -m pytest -q test/test_unfurl_api.py` runs its tests.

### Appearance sync

The browser contacts Apple directly; no note content is stored by Vercel. Google OAuth and Sign in with Apple identity tokens do not authorize the user's private CloudKit database.

To enable appearance sync, create a `DearAppearance` record type with one `payload` **String** field in the CloudKit Development schema. Deploy the schema change to Production (review the schema diff first). Updated native clients and the web app share a single `Dear-Appearance-v1` record in the user's **private default zone**. Use the same Apple Account, open updated native Dear to seed the record from the existing appearance settings, then refresh the web app. This record syncs the theme, look, opacity, custom palettes, font, size, line spacing, folder icons, and folder lists; note drafts and native-only preferences do not sync here. Verify on a disposable Apple Account before rollout.

## Releases
Every push to `main` builds on the self-hosted `dear-mac` runner, except a push that only changes `web/`, `site/`, `dear_mcp_bridge/`, `blood/`, `docs/`, `.cursor/`, root Markdown files, or the site, bridge, and Blood workflows. The workflow increments the latest `vMAJOR.MINOR.PATCH` tag's patch number, tags the pushed commit after the build succeeds, and publishes `Dear-<version>.dmg` on GitHub. To choose a version explicitly, push a new version tag. To build `main` again without pushing, run `gh workflow run release.yml --ref main`. Run `scripts/build-dmg.sh` for a local build without publishing.

### Signing and notarization
With these repo secrets set, the DMG is signed (Developer ID, hardened runtime), notarized and stapled. Without them it falls back to an ad-hoc build (right-click > Open on first launch).

| Secret | Value |
|---|---|
| `DEVELOPER_ID_IDENTITY` | `Developer ID Application: Your Name (TEAMID)` |
| `DEVELOPER_ID_CERT_P12` | `base64 -i cert.p12` of the Developer ID Application cert |
| `DEVELOPER_ID_CERT_PASSWORD` | p12 export password |
| `APPLE_ID`, `APPLE_NOTARIZATION_PASSWORD`, `APPLE_TEAM_ID` | Apple ID, app-specific password, team id (or use `AC_API_KEY_ID`, `AC_API_ISSUER_ID`, `AC_API_KEY_P8` instead) |
| `SPARKLE_ED_PRIVATE_KEY` | Auto-update signing key: `Vendor/Sparkle/bin/generate_keys --account dear -x key.txt`, then `gh secret set SPARKLE_ED_PRIVATE_KEY < key.txt` and delete `key.txt`. Its public half is `SUPublicEDKey` in `Dear/Resources/Info.plist`. With it set, each release also publishes `appcast.xml`, the feed installed copies check. The update window shows `RELEASE-NOTES.md` from that commit. |

### iCloud (CloudKit) in the DMG
End users configure nothing: the app syncs through whichever iCloud account the device is signed into. The signed app must carry a Developer ID provisioning profile with the CloudKit container.

1. developer.apple.com > Identifiers: App ID `com.levensailor.dear` with iCloud enabled (CloudKit on) and container `iCloud.com.levensailor.dear` assigned.
2. Profiles: **Developer ID** profile (macOS) for that App ID. Download it.
3. `base64 -i Dear.provisionprofile | gh secret set DEVELOPER_ID_PROVISIONING_PROFILE -R levensailor/dear`
4. **Deploy the schema.** Import `cloudkit/Schema.ckdb` into Development (see `CLOUDKIT.md`), then deploy to Production in the CloudKit Console (Dashboard > Deploy Schema Changes). Release builds use CloudKit's Production environment, where record types are not created on the fly.
5. Tag a release. The build embeds the profile and uses `Dear-DMG-iCloud.entitlements`.
