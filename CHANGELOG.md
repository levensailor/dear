# Changelog

## 2027-01-02

### Added

- 09:55 EST — Accounts can link a bank through Plaid on the Mac, iPhone, and web, showing balances, upcoming charges, subscriptions, and this month’s spending, and a bank month replaces a Gmail month on the same tile.

- 10:55 EST — Linking a bank syncs automatically and turns each recurring charge into an Accounts tile, merging with a matching Gmail tile when the provider or title is the same.

- 11:19 EST — Linked bank accounts appear as full-width statistic cards: checking shows the statement balance, and credit cards show balance against the credit limit.

- 11:43 EST — Each linked bank account card has its own Unlink button, so one unused account can be removed without disconnecting the rest of that bank.

## 2027-01-01

### Changed

- 10:43 EST — Prompts Ship picks several clients and a separate server, and the stack matches the intent unless you override it, on macOS, iOS, and web.

- 11:19 EST — Prompts Ship uses Tauri when macOS is chosen with Windows or Linux, keeps Swift when macOS stands alone, and lets the Mac be notarized while the other Apple clients go through the App Store.

- 12:15 EST — Prompts Ship drops the local runtime, port, and hot reload settings on macOS, iOS, and web.

## 2026-12-31

### Changed

- 11:20 EST — Songs show the setlist number in the top right of each title row, titles sit on the left, and the separate number column is gone on macOS, iOS, and web.

- 11:05 EST — Songs and song numbers use the same slight corner radius as the rest of the app on macOS, iOS, and web.

### Added

- 8:32 EST — Mind map nodes wrap after 40 characters, can hold more than one line, and take bold, italic, and underline from buttons next to Undo and Redo or from Command or Control with B, I, and U, on macOS, iOS, and web.

- 7:30 EST — Every choice in the Prompts Project dialog is a full-width button group on macOS, iOS, and web, including on and off settings, regions, and personas.

- 7:01 EST — Prompts theme samples show each theme name and description, Surfaces and Language are single button groups, and Lo-Fi, Neo-Nostalgia, and Windows 98 are gone from the theme list.

- 4:20 EST — The Prompts Project dialog puts theme samples side by side, and Density sits under the gallery instead of beside it.

- 12:40 EST — Prompts opens one Project dialog from any settings pill, with icon tabs, consolidated forms, and theme sample screens on the Mac, iPhone, and web.
- 11:20 EST — The Prompts tool dock shows Add URL and the file or folder picker as split button groups, with a count next to the button only after a URL or file is added.
- 10:50 EST — The Prompts tool dock uses icons for Launch, Optimize, Add URL, and the file or folder picker, asks for a URL when Add URL is clicked, and shows counts of URLs, files, and folders.
- 10:20 EST — Prompts lists Repo, Env, UI, Data, Persona, QA, Logs, Integrations, Artifacts, and Ship, keeps custom domain settings in Ship, and puts Launch, Optimize, model selection, a context URL, and a context file or folder picker in a tool dock at the bottom of the board.
- 10:13 EST — Skills open as a single-column list with a file editor and a folder navigator. Each skill keeps SKILL.md plus scripts, references, and assets, and a new skill can be installed from a URL or started from the template.

### Changed

- 13:40 EST — Prompts UI theme sample screens are twice as large, and screen density sits below the full theme gallery on the Mac, iPhone, and web.
- 10:35 EST — The skill editor no longer shows the SKILL.md review panel, and the folder navigator is one third shorter.
- 9:50 EST — The Prompts toolbar shows project options in five columns on iPhone and the web.
- 9:25 EST — Cloud agents for this repository start on macOS with Xcode 27.2 and generate the Xcode project.

## 2026-12-30

### Added

- 11:40 EST — Settings has AI providers for Anthropic, OpenAI, Google, xAI, and Cursor. Prompts lists available CLIs, providers, and models, and Optimize rewrites the instructions on the Mac, iPhone, and web.

### Fixed

- 11:42 EST — The web Prompts board builds after the Optimize model list is typed as a mutable list of model ids.
- 11:48 EST — Accounts tiles keep Edit and close nearer the right edge of the tile.
- 11:48 EST — Accounts close buttons sit at the top right of the tile again after the autopay pill moved to the top left.
- 11:52 EST — Accounts close buttons sit within the tile's right edge so the name can use the tile width.
- 12:00 EST — Accounts Edit and close sit at the top right of the tile after the autopay pill moved to the top left.
- 12:05 EST — Prompts links to AI providers in Settings when nothing is connected, lists every Cursor model the key can use, and shows the chosen model after selection.
- 12:48 EST — The Prompts model dropdown keeps the model you picked instead of returning to Choose a model.
- 11:20 EST — Accounts has Configure Gmail beside Sync Gmail, and both are buttons, on the Mac, iPhone, and web.
- 10:16 EST — Accounts tiles flip to the Gmail payment months on the back, on the Mac, iPhone, and web.

### Fixed

- 11:14 EST — Accounts tiles put the autopay pill at the top left and tighten the space between Edit, close, and the title, on the Mac, iPhone, and web.
- 11:28 EST — Clipboard tiles copy again when you click them.
- 11:20 EST — Accounts tiles stay on the front, show autopay as a pill, put the last-payment month next to Last payment, drop Paid and the countdown badge, and let the utility name span the tile and shrink to fit, on the Mac, iPhone, and web.

## 2026-12-29

### Added

- 18:24 EST — An empty Prompts board lets you name Untitled prompt, which creates that prompt, on the Mac, iPhone, and web.
- 18:20 EST — Prompts lists each prompt as a tab above the editor, with New prompt on the tab bar, on the Mac, iPhone, and web.
- 17:40 EST — Prompts is a project compiler on the Mac, iPhone, and web: instructions plus Repo, Persona, UI, Data, QA, Ship, Integrations, DNS, Logs, Artifacts, and Env, then Copy. Launch and Optimize run on the Mac.
- 14:25 EST — A selected category in the left menu uses a slightly darker shade of the sidebar, a little darker than hover, on the Mac, iPhone, and web.
- 10:42 EST — Countdown is a marketplace integration on the Mac, iPhone, and web: full-width event boxes sorted soonest first, with a plus box, edit and delete, and a Hide past events toggle that starts off.
- 10:15 EST — Pasting code into a note wraps it in a language fence, using lang-detector patterns and Markdown language tags.
- 10:50 EST — A code block shows a short language pill and a copy icon, and Enter after a pasted block continues as normal note text.
- 11:05 EST — Pasted code keeps every line in the block, and the language pill appears as soon as the paste lands.
- 11:20 EST — The copy icon beside a code block's language pill is visible.
- 11:30 EST — Undo and redo reverse a pasted code block.
- 11:40 EST — The first line of a pasted code block stays inside the block.

### Fixed

- 18:24 EST — Prompts settings windows lay every field out in a row so the Mac, iPhone, and web menus fit without scrolling.
- 18:20 EST — Prompts settings menus show the catalog fields on the Mac, iPhone, and web instead of an empty sheet.

## 2026-12-28

### Added

- 22:11 EST — Tab after a new list item nests it under the item above.
- 21:17 EST — Sidebar and note-list highlights fill the full height of each row.
- 13:48 EST — The Mac sidebar places DEAR at the top of the column.
- 13:31 EST — The Mac sidebar shows a larger DEAR and deer, and the tagline stretches across the column.
- 13:03 EST — Dear reopens the last note, and the Mac sidebar matches the web wordmark with search above the note list.
- 12:50 EST — The Mac sidebar shows the DEAR wordmark, and Import Notes is in the File menu.
- 09:30 EST — On the Mac, drag the edges between the sidebar, note list, and note to resize them. The widths stay on that Mac.
- 09:40 EST — The iPhone app fills the whole screen. Lists, notes, and boards run under the status bar and home indicator, with full-width rows and no floating card around them.
- 08:41 EST — Marketplace opens inside the web app, the same way it already opens on the Mac and iPhone. The public marketplace site stays available.

## 2026-12-27

### Added

- 18:56 EST — Nine design systems join Liquid Glass and Blood on Mac, iPhone, and web: Teenage Engineering, Cisco, Duolingo, PlayStation, Brutalism, Bento, Hugging Face, Miro, and Nike. Each design system remembers its own font, size, and line spacing, and **Reset editor defaults** restores the current system's defaults.
- 18:56 EST — An accent color that stays the same when you switch design systems and syncs through iCloud. Reset it to use each system's own accent.
- Blood desktop Dear: a native notes library in `blood/` built with Blood 0.0.23 and BloodHeroUI. The window keeps the DEAR wordmark, All Notes, Pinned, Todo, Trash, folders, and tags, opens notes as rendered Markdown with Show Markdown as the alternate, and uses the demo library plus a Welcome to Dear note. New notes ask for a name, a rename keeps the same note id, and Move to Trash asks first.

### Changed

- Design systems switch immediately on Mac, iPhone, and web. Each one follows the device's light and dark mode and has its own controls, selection styles, and integration surfaces, including the Inspiration globe.
- Mac and iPhone write less to disk and do more work in the background, including clipboard syncing and semantic search. Integration API responses are cached in memory only.

### Removed

- The named theme picker and the custom palette editor on Mac, iPhone, and web. Saved historical palettes are retained for older app versions, but current versions no longer apply them.

### Fixed

- Return in a rendered note on Mac, iPhone, and web now inserts a single line break instead of adding a blank line. A blank line still starts a new paragraph, and the web displays and exports single line breaks as the Mac and iPhone do.
- Mac and iPhone keep items copied while clipboard history is syncing.
- Mac and iPhone reuse the saved semantic search index after launch instead of indexing every note again.
- Shared notes and Top 10 lists report a temporary service problem when iCloud returns an unexpected response, and Top 10 shows results only after confirming that a response was saved (LEVE-508).
- If some responses to an expired Top 10 list cannot be deleted, the daily cleanup keeps that list and tries again the next day (LEVE-508).
- Gmail scans report a handled error when an email cannot be read (LEVE-508).

## 2026-12-26

### Added

- Section opacity on Mac, iPhone, and web: Settings and the web Appearance panel have an opacity percentage from 20% to 100% in steps of 5, plus Full app or Menu only. Full app fades every section background; Menu only fades the sidebar and note list and leaves the editor solid. Text and controls stay fully opaque. The choice syncs in the appearance record, older records load as 100% and Full app, and Reduce Transparency keeps every section solid.
- Mem-to-Dear migration page at dearnotes.app/switch-from-mem (LEVE-374): export steps for Mem’s Markdown ZIP before the January 15, 2027 shutdown, import steps for Mac, iPhone, and web, and Data Encrypted At Rest positioning. `/migrate/mem` redirects there. Dear imports the Markdown ZIP, not a JSON dump.
- Blood look on Mac, iPhone, and web: Settings has a Look control for Liquid Glass or Blood. Liquid Glass stays the default. Blood uses the FullBleed palettes, compact toolbar, flat panels, hairlines, and a status band, and keeps the saved Liquid Glass theme so switching back restores it.

### Fixed

- Liquid Glass now fades with the opacity setting on Mac, iPhone, and web, including the wallpaper behind the window, so the desktop can show through. Menu only keeps the open note solid, and Reduce Transparency keeps every layer solid.
- The Blood look's pane resize handles align with the section boundaries.

## 2026-12-25

### Added

- Top 10 "This or that" pairwise builder on Mac, iPhone, and web (LEVE-411): each Top 10 tile can drag slots to reorder, which stays the default, and offers optional **This or that** to place a new item with binary insertion (about 4 comparisons for 10 slots) or **Re-rank this list** as a merge-sort pass (10 items need at most 25 choices). Skip, undo, and "too close to call" keep the current position; a re-rank can stop early and keep the order so far. Mac and web use left and right arrows to choose and Esc to leave. Empty starter lists can be filled this way. Ranking stays on the device and uses the existing Top 10 note format. Swift and TypeScript share `shared/topten-pairwise-fixtures.json`.
- Top 10 Social group lists on Mac, iPhone, and web (12:30 EST, LEVE-410): the new **Group list** button on every Top 10 tile publishes a `DearTopTenChallenge` with `mode` `group`, and friends add their own 3–10 picks through `my.dearnotes.app/?topten=<token>` with no account. After submitting, everyone sees a consensus Top 10 by Borda count (#1 is worth 10 points; ties break by how many lists include the item, then alphabetically), the most controversial pick (largest rank variance), who's closest to the group and the outlier (by `RBO_ext` against the consensus), and a share text with no item names. The owner's list counts once it has 3 or more items, and a group list can start with none. The privacy rules, 20-response cap, 7-day expiry, and revoke match Rank-Off. `/api/topten/*` now returns `mode`, and Swift and TypeScript share the new `groupConsensus` fixtures. No CloudKit schema change.
- Top 10 Social — Rank-Off redesign & Rank Offs history on Mac, iPhone, and web (LEVE-434): removed `guess_mine` mode so Rank-Off is always "rank your own". Friends opening a shared link see only the topic title (the owner's items are never sent before submit), type their own 3–10 picks with drag and keyboard reorder, and after submitting see the owner's list side by side, Taste Match (`RBO_ext`, p=0.9), and every other friend who submitted to the same Rank-Off (with `GET /api/topten/results` gated by submission ID and hidden when revoked). Added a **Rank Offs** button next to every Top 10 topic tile on Mac, iPhone, and web showing current and past Rank Offs with all responses and revoke controls.
- Calendar integration on the Mac and iPhone (LEVE-256): shows today's and tomorrow's Apple Calendar events (iCloud, Google, Exchange, and Outlook accounts on the device). Clicking an event opens or creates its meeting note in the Meetings folder with date, time, location, video link, attendees, and agenda; each recurring instance gets its own note, keyed by a hidden `dear-calendar` marker. Any Prompts note can be the meeting note template, and denied access shows a prompt that opens System Settings.
- Mind Map on the Mac, iPhone, and web: a plain click or tap on empty canvas clears the selection, after saving any title being edited. Clicking a node, its fold control, or its plus still works as before, panning and dragging keep the selection, and with nothing selected Delete, Backspace, and other node shortcuts do nothing while the arrow keys start again from the center.
- Top 10 Social — Rank-Off & Taste Match on Mac, iPhone, and web (LEVE-407): start a Rank-Off (`guess_mine` or `rank_yours`) from any Top 10 tile with at least 3 filled slots, publishing a `DearTopTenChallenge` record to CloudKit's public database and sharing `https://my.dearnotes.app/?topten=<token>`. Friends play in the web app with no account (display name, drag and keyboard reorder, server-side validation and scoring via `web/api/topten.py`, reveal with spoiler-free emoji grid, Taste Match card using RBO_ext p=0.9 with shared top 3 / biggest gap / hot take, and Open Graph preview cards showing the topic only). Owners view per-friend scores, grids, Taste Match, and can revoke live links; expired challenges and responses are swept daily. Swift and TypeScript scoring share `shared/topten-social-fixtures.json`.

### Changed

- Skills and other integration notes now appear only within their integrations on Mac, iPhone, and web. They no longer appear in All Notes, Pinned, Untagged, Todo, tag views, Quick Open, or Spotlight, including Readwise highlights (LEVE-440).

### Removed

- The Rank-Off mode in which friends guessed the owner's ranking was removed. Friends now submit their own ranking in every Rank-Off (LEVE-434).

### Fixed

- New Rank-Off links open correctly. If Dear cannot save a Rank-Off to iCloud, it shows an error and does not share a link. Links created before this fix still do not open; create a new Rank-Off to share the list (LEVE-433).

### Security

- Rank-Off responses are visible only to the owner and to friends who have submitted to that Rank-Off. Other signed-in users can no longer read or create responses directly in iCloud (LEVE-409).
- Expired Rank-Off results are no longer available to friends, reading shared lists is rate-limited, and control characters are removed from submitted names and items (LEVE-408).

## 2026-12-24

- Search by meaning on the Mac, iPhone, and web, off by default: turning it on in Settings (the Appearance panel on the web) shows the model download size first, then adds meaning-based search, related notes, and duplicate hints under the editor. Embeddings are computed and cached on each device and never synced or sent anywhere, and Trash and integration boards are left out.
- Voice notes in Quick Capture on the Mac and iPhone: Record dictates a note that Apple's Speech framework transcribes on the device, the transcript goes into the capture sheet and saves to Inbox as Markdown, and the audio file is deleted after transcription.
- Private, offline grammar checking in the web editor, powered by Harper: it runs in a background worker, underlines issues in source mode with click-to-apply suggestions, skips code blocks, front matter, and Skills, and is turned on or off in the Appearance panel.
- Import Apple Notes HTML exports on the Mac, iPhone, and web, with their folders, checklists, formatting, tags, dates, and images; re-importing still skips notes already in Dear.
- Recipes (12:46 EST, LEVE-377): Import from Paprika sits next to New recipe on the Mac, iPhone, and web board, and Import Notes no longer offers Paprika; a Paprika file that still reaches Import Notes is imported into Recipes, and Paprika files nested in another archive are left out with a pointer to the board. The `<!-- paprika:uid hash -->` line is gone from recipe notes: each Recipes folder keeps a hidden `_recipes.md` (one id on every client) mapping Paprika uids to notes and hashes, existing notes move their marker there on first open, and re-imports still update changed recipes and skip the rest. A recipe without a photo gets a placeholder picture, looked for once: the recipe page's og:image, then Openverse, then Wikimedia Commons (keyless, with attribution in the alt text), else the icon card; a real photo replaces it, and failures never block an import.
- Math and diagrams in rendered notes on the Mac, iPhone, and web: `$...$` and `$$...$$` draw with KaTeX, and ```` ```mermaid ```` blocks draw with Mermaid, from one shared renderer bundled with each client so nothing loads from the network. Prices like $5 stay text, Show Markdown keeps the source, a block that fails shows its source and an error, and diagrams follow the theme in light and dark mode. The web loads the renderer only when a note needs it, and iPhone gains a read-only Render Markdown view.
- Wish List: pasted Amazon links fill in the product name, photo, store (Amazon), and buy box price on the Mac and iPhone. Product pages are read up to the 2 MB cap instead of being discarded when longer, and when a page gives no name or photo the on-device LinkPresentation preview (what Messages shows) fills them in as a stored JPEG thumbnail, never a retailer image address. Robot check titles are never accepted as a product name, and the web explains that it doesn't read Amazon pages (LEVE-315).
- Recipes on the Mac, iPhone, and web, with a Paprika importer: add Recipes from the Marketplace to get a folder of photo cards that open as notes with the photo, times, stars, category tags, ingredients, and instructions. Import Notes and the web `?import=1` dialog read a Paprika `.paprikarecipes` export (or single `.paprikarecipe`) into the Recipes folder, keeping Paprika's ingredient and step groups, created dates, and the full-size photo (as an attachment on the Mac and iPhone, a resized picture on the web). Each note remembers the recipe's Paprika uid, so importing again updates changed recipes and skips the rest instead of adding copies. The Swift and web importers write the same Markdown, checked by shared fixtures.
- Dear's Mac MCP server serves your agent skills through MCP's Skills extension (SEP-2640): `skills/list`, `skills/get`, `resources/read` for SKILL.md and its companion files, and `resources/directory/read`, all confined to each skill's folder in `~/.agents/skills` and updated live as skills change in Dear. A new `list_notes` tool and `search_notes` filter notes by folder or tag, never return trashed notes, and leave out integration boards (Songs, Lightr, Inspiration, Kanban, House, Mind Map, Accounts) unless asked. Everything stays on 127.0.0.1 on the Mac.
- The Mac and iPhone apps parse Markdown with Apple's swift-markdown (cmark-gfm, Apache-2.0), and the web uses remark for the same checks, so every client finds the same title heading, Prompts `## Results` section, and MCP sections. Setext titles hide once, and headings inside code, HTML comments, quotes, and front matter no longer count. New cases in `shared/frontmatter-fixtures.json` and `shared/prompt-fixtures.json` keep both parsers in step.
- Wish List: link an Amazon list on the Mac, iPhone, and web. The list options menu offers Link an Amazon list… (Edit Amazon list link… once set), and a list with a link shows Open on Amazon in its header, which opens the saved address in the browser or the Amazon app; the same dialog edits or removes it. The link is an optional `amazon: <url>` line under the list's `## Name` section in `_gifts.md`, so it syncs as part of that note with no CloudKit schema change, older clients skip the line, and files without it load unchanged. Only https addresses on Amazon country sites or Amazon short links (`a.co`, `amzn.to`) with no user name or port are kept, and control characters and line breaks are flattened so the link stays on one line. No client or proxy fetches the list. `shared/gifts-fixtures.json` pins the rules for web and Swift.
- Add Top 10 on the Mac, iPhone, and web: ranked lists as tiles in the Accounts layout, each with its title and slots 1 to 10 that you click and type in right on the tile, saving when you leave the slot. A plus tile adds a list for any topic. Adding the integration seeds empty Comedies, Horror Movies, Christmas Movies, Actors, TV Series, Albums, Fast Food Restaurants, Books, and Live Performances lists, and adding it again only fills in the ones that are missing. Each list is a note in a Top 10 folder that syncs through iCloud and stays out of All Notes.
- Wish List on the Mac, iPhone, and web: Gifts is renamed Wish List in the Marketplace, the Integrations sidebar, the board, menus, setup, and the welcome note, while the stored folder, id, and kind stay `Gifts`/`gifts` so older clients keep finding every item and no migration runs. List budgets, per-person budgets, the spent-of-budget meter, and the tax setting are removed; each item keeps its own price and currency, Duplicate list copies people only, and an older `_gifts.md` with `tax:`, `budget:`, or `- Person: 50.00` lines still reads every list and person, dropping the amounts on the next rewrite. Pasted links now capture a photo more often: the Mac and iPhone read Amazon's own product title and photo (`#landingImage` sizes, `data-old-hires`, or a book cover) when the page has no OpenGraph image, while the web proxy still never fetches Amazon or Target. Any item without a photo offers Add photo (paste with Cmd/Ctrl+V, drop, or choose a file) and, when it has a link, Get photo, which reads the page again with Amazon allowed on the Mac and iPhone because a person asked. Every added photo becomes the same JPEG data-URL thumbnail of at most 240 px and 40 KB; no retailer image address is stored. No CloudKit schema change.
- Add WordPress on the Mac: publish a note to a self-hosted WordPress site as a draft post. Setup takes the site's https:// address, a username, and an Application Password, checks them with `GET /wp-json/wp/v2/users/me?context=edit`, and keeps the password in this Mac's Keychain only. Share > Publish to WordPress (draft) converts the note to Gutenberg block markup and creates the draft with `POST /wp/v2/posts`; later pushes update the same post with `POST /wp/v2/posts/<id>` and leave its status alone. Each note's post ID, link, and `modified_gmt` are kept on this device, apart from integration links. Images are left out with a warning until media upload lands, task boxes become plain list items, `[[wiki links]]` become text, and inline `#tags` are dropped. Errors are fixed messages and redirects are not followed, so the password never reaches the screen, logs, or another address. `shared/wordpress-fixtures.json` pins the converter, site address rules, and request shapes.
- Mind Map hover minus on the Mac, iPhone, and web: hovering a node (or selecting it on iPhone and touch screens) shows a minus on its top corner toward its parent, beside the plus that adds a child. It deletes the node and every subnode as one undo step and moves selection to the parent; the map name has none. Delete and Backspace still remove the highlighted branch and leave a title being edited alone.

## 2026-12-23

- Gifts redesign on the Mac, iPhone, and web: a wish list first, with no holiday assumption. New boards start with "My wish list"; occasions become lists with an optional date and budget, and an untouched `Holiday <year>` list from before becomes My wish list while lists with items keep their names. Item cards show a picture, store, price "as of", stock, Must have or Nice to have, quantity, and an optional "for", as a grid on the Mac and web and a list on iPhone. One Add item button, and pasting a product link anywhere on the board adds a filled-in card. Status is Wanted, Purchased, and Received/Given segments (the six stored values still map onto them, so older clients read every note), wrapping and hiding sit in a collapsed Gift details section, the budget meter shows only when a budget exists, and Duplicate list, CSV, rename, and delete moved into a labeled ⋯ menu. Sort by priority, price, date added, or status, with a Show purchased toggle. Gift notes gain optional `priority`, `quantity`, and `added` lines, lists optional `date` and `budget` lines, and CSV a `list` column that still accepts `occasion`; no CloudKit schema change.
- Retire the Chrome Bookmarks integration on the Mac, iPhone, and web in favor of Raindrop.io: remove Chrome Bookmarks from the Marketplace, the Mac native-messaging host and Unix socket, and the Chrome NativeMessagingHosts entitlement. Existing notes under `Bookmarks/…` are never deleted; a one-time notice explains the change with a button to set up Raindrop, and connecting Raindrop offers a one-time "Import my Dear bookmarks into Raindrop" action that batch-creates raindrops (at most 100 per request, throttled), preserves nested folders as collections, and links each note so re-running creates no duplicates. Declining leaves the old notes untouched as ordinary notes with no sync, and older app versions never trash or rewrite notes. Manual step: unpublish the Dear Bookmarks extension from the Chrome Web Store.
- Add Raindrop on the Mac, iPhone, and web: paste a Raindrop Test token and your collections become folders under a Raindrop folder, with a note for each bookmark holding its link, excerpt, tags, note, and highlights. Edits, new notes, and moves in Dear go back to Raindrop and Raindrop changes show within a minute, with a three-way merge. A trashed note moves the bookmark to Raindrop's Trash and is never deleted for good; more than three deletes ask first, and a sync that would trash more than half the notes is blocked. The token is kept in the Keychain or browser and syncs through its own private iCloud record, separate from the GitHub and GitLab tokens.
- Gifts fill in from a product link on the Mac, iPhone, and web: paste a link and the title, price, currency, availability, store, and a small thumbnail fill in from Shopify's product file, then the page's Schema.org Product data, then OpenGraph. Tracking parameters (`utm_*`, `gclid`, `fbclid`, `ref`, `tag`) are removed before any request, the thumbnail is stored in the note as a JPEG of at most 240 px and 40 KB so no retailer image is ever loaded, and each gift shows "as of" with a Refresh limited to once every 15 minutes. Amazon, Target, and any page that is blocked or shows a CAPTCHA open manual entry with the link and store already filled in. The Mac and iPhone read the page directly; the web goes through `/api/unfurl`, which needs a two-minute single-use ticket, resolves and checks every address (private, loopback, link-local, and metadata addresses are refused, including after redirects and DNS rebinding), allows https on ports 80 and 443 only, follows at most 3 redirects, and stops at 2 MB or 8 seconds. Gift notes gain optional `availability`, `checked_at`, and `image` lines; no CloudKit schema change.
- Add Gifts on the Mac, iPhone, and web: add it from the Marketplace to get a board with an occasion switcher, recipients with budget against spent (with optional sales tax), and a pipeline from Idea, To buy, Ordered, To wrap, and Wrapped to Given. Each gift is a note with its recipient, occasion, store, link, price, currency, hiding place, and notes; `_gifts.md` keeps occasions, recipients, and budgets, and "Copy last year's recipients and budgets" starts a new occasion without copying gifts. Gift notes stay out of All Notes, Spotlight, Siri and Shortcuts suggestions, the launcher, and recent notes, every field is sanitized and shown as plain text, and front-matter values escape line breaks and `---`. No CloudKit schema change.
- Mind Map tabs on the Mac, iPhone, and web: one Mind Map integration now holds several maps as browser-style tabs above the canvas. The + adds a blank map named Mind Map (then Mind Map 2, and so on) with its name open for typing, renaming a map in place, from the header, or by double-clicking its tab renames the tab at once, and tabs reorder by dragging or with the keyboard. Closing a tab asks first and moves the map and its branches to the Trash; Undo, Reopen, or restoring it from the Trash brings the tab back. Each browser and device remembers the open tab and each map's zoom and pan. Shortcuts are Command-T, Shift-Command-W, Control-Tab, and Command-1 to 9 on the Mac, and Alt-T, Alt-W, Alt-[ and Alt-], and Alt-1 to 9 on the web. An existing map becomes the first tab unchanged, and adding Mind Map from the Marketplace opens the one you have.
- Mind Map cross connections on the Mac, iPhone, and web: Command-L or Create Connection then a click on another node, or a Shift-drag from node to node, draws a dashed arrow between two nodes that are not parent and child. A selected line bends by its middle handle (double-click straightens it), takes a title, and has start and end markers, width, dash, and theme color in a connection bar and context menu; Backspace or Delete Connection removes it. Deleting a node trashes its connections in the same undo step. Each line syncs through iCloud as its own `MindMapConnection` record, draws in PNG and PDF export, and older maps open unchanged.
- Switch to Dear page: a Mem card explains importing a Mem ZIP of Markdown notes before Mem closes on January 15, 2027, and the header and description name Mem alongside the other apps.
- Add Readwise on the Mac, iPhone, and web: save a Readwise token once and every client syncs each book, article, or podcast into a note in the Readwise folder, with its author, category, source, tags, and highlights. Sync runs on launch, every 15 minutes, and from Sync, resumes a large first sync, and waits out rate limits. Each sync rewrites the highlights and keeps the text under `## My notes`, a deleted item's note goes to the Trash, and revoking the token stops syncing and keeps the notes.
- Mind Map dragging and view on the Mac, iPhone, and web: any node drags with its whole subtree, and dragging the center node moves every branch attached to it while main nodes of their own stay put. A drop stays exactly where it is let go (no more snap-back; Option-Command-R and Reset Position still restore automatic layout), a node reconnects only when the pointer is over another node or Space is pressed, and dragging near the edge scrolls the canvas. New nodes and nodes reached with the arrow keys pan into view, zooming out only when needed and jumping instead of animating with Reduce Motion. The canvas no longer draws a focus ring around itself or React Flow's node wrappers.
- Mind Map layout control on the Mac, iPhone, and web: drag a node away from its place to keep it there with its branch drawn to it, drop it near its slot (shown as a dashed outline) to snap back, hold Option to place it freely, and press Option-Command-R to return it to automatic layout. Shift-Return adds a main node of its own, Shift-Command-D, the context menu, or `d` while dragging detaches a branch into one, and arrows, fit to screen, and PNG and PDF export cover every main node. While dragging, Space connects to the node under the pointer, and Option or Command on drop keeps the node's color. Positions sync as new optional fields on each node, older maps open unchanged, and every action undoes in one step.
- Mind Map editing on the Mac, iPhone, and web: a plus on each node's outer side adds a child (beside the selected node on iPhone), and Option turns it into a fold arrow. Option-Return adds a sibling above, Option-Tab inserts a parent, Command-Up/Down reorders siblings, Command-Left/Right crosses the center or moves a node a level, and Option-Backspace deletes one node and keeps its children. Shift-click and Shift-arrow select several nodes to fold or delete together, a context menu (right-click, Control-click, or long-press) lists the node actions, and Focus shows one branch with a breadcrumb back. Every action undoes in one step, with no change to synced records.
- Export a Mind Map as PNG or PDF on the Mac, iPhone, and web. The file holds the whole tree whatever the zoom, in the current theme with branch colors, connectors, and fold badges. The Mac uses a save panel, the iPhone the share sheet, and the web downloads the file.
- Edit Mind Maps interactively on the Mac, iPhone, and web: Return adds a sibling, Tab adds a child, arrow keys navigate, Space folds, Delete removes a branch, double-click or tap edits titles inline, and dragging a branch onto another node reparents it without cycles. iPhone and iPad add a node action bar (Child, Sibling, Edit, Fold, Move to, Delete), and Undo and Redo work across every change.
- Add Mind Map on the Mac, iPhone, and web: add a named map from the Marketplace, rename it, and remove it to the Trash like a Kanban board. Each map opens on a starter tree laid out the same way on every client, with a color for each main branch, zoom, pan, fit to screen, and folding with a count of hidden branches. Each branch syncs through iCloud as its own record, and map notes stay out of All Notes.

## 2026-12-22

- Vault, the MCP server's secret masking, and note export on the Mac and iPhone recognize about a hundred key and token formats adapted from the gitleaks rules (MIT), from GitLab, Slack, Anthropic, and OpenAI keys to Vercel tokens and age keys. Each rule runs only when its prefix appears in a note, inline images are skipped, and a key matched by several patterns is listed once.
- The web app upgrades `three` from 0.160 to 0.188 for the Lightr 3D lighter.
- Skills on the Mac, iPhone, and web check each SKILL.md on the device for lines to review: piping a download into a shell, running decoded base64, downloading and running a file, fetching from a throwaway host or raw IP, hiding steps from the user or turning off safety checks, and reading SSH keys, the Keychain, browser profiles, or crypto wallets. A tile with a match shows a small badge, and the skill view lists each line with its reason. Dear never blocks or changes the skill, checks only SKILL.md, and uses one shared rule set and fixture suite on every client.
- App Intents on the Mac and iPhone: Reset Chore, Add Card to Board, Copy Prompt, Append to Note, and Open Note work from Siri, Shortcuts, Spotlight, and the Action Button. Spotlight indexes note titles and folders only, never note text, and a result opens the note.
- Prompt Result Capture on the Mac, iPhone, and web: after Copy, a long copy made within 10 minutes is offered as the prompt's result and saved under a `## Results` heading with the values that produced it, newest first. The web reads other apps' copies when clipboard access is allowed, and offers Paste result otherwise.
- Fill from Clipboard on the Mac, iPhone, and web: each prompt field has a menu of the five most recent copies, and a field named like email, URL or link, error, or code fills itself from the newest copy that fits.
- Send Selection to Board on the Mac, iPhone, and web: selected lines in a note become cards at the end of a chosen board lane, without list, task, quote, or heading marks, each linking back with `From [[Note Title]]`.
- Bill countdown on Accounts tiles on the Mac, iPhone, and web: Paid starts a countdown badge like House chores, two wheels set how often the bill comes, and a Gmail statement for a newer month restarts it.
- Quick Capture on the iPhone Lock Screen, Control Center, and Action button, a Lock Screen widget, and Control-Cmd-N on the Mac: a blank note that saves to Inbox, named by Apple Intelligence when it's on and by its first line otherwise.
- App Intents on the Mac and iPhone for Shortcuts and Siri: Capture Note (no need to open Dear, so it also works from the share sheet through a shortcut), Append to Note, Search Notes, Open Note, and Quick Capture, plus a `dear://v1/capture` link that opens the capture sheet.
- A built-in MCP server on the Mac for AI agents such as Claude Code and Cursor, at 127.0.0.1 with a Keychain token: search, list folders, read notes and sections, and, when allowed in Settings, create, append, replace a section, or replace one passage. Detected secrets are redacted, edits must name the version they read, and every edit is kept in Version History.
- Import notes from other apps on the Mac, iPhone, and web: Obsidian vaults (folder or ZIP), Notion Markdown & CSV exports (including Part ZIPs), Evernote `.enex` notebooks, Apple Notes and Lex Markdown, and any `.md`, `.markdown`, or `.txt` files. Notion page IDs drop off names, links between pages become `[[wiki links]]`, embedded pictures come along, Evernote tags, checklists, and notebooks map to hashtags, to-dos, and folders, and re-importing skips notes already in Dear. The text rules are shared between Swift and the web through `shared/import-fixtures.json`.
- Add a Switch page at dearnotes.app/switch with export steps for Obsidian, Notion, Evernote, Apple Notes, and Markdown apps, and a button that opens the web import after sign-in (`?import=1`).
- Add `dear://v1` links on the Mac and iPhone (`open`, `search`, `create`, `append`, and `card`) on a shared action layer that writes through `NoteStore`. Write links need a per-device token from Settings > Links (Copy and Regenerate), kept in this device's Keychain and never synced. The Mac writes a titles-only `~/Library/Application Support/Dear/index.json` without the Trash for launchers, the web opens `?open=<id>`, and Settings can keep local, opt-in counts of link use.

## 2026-12-21

- Choose GitHub and GitLab repositories and options on the web: Choose Repositories and Options… in a GitHub or GitLab folder offers All, Personal, or Team and group, Include forks, Include archived, Add new repositories automatically, and a checkbox per repository. The choice syncs through iCloud with the Mac and iPhone, and the web adds notes only for the repositories chosen on any device.
- Sort integration folders on the web like on the Mac and iPhone: a Sort menu by Last Updated (default), Date Modified, Date Created, or Title, oldest or newest first (A to Z or Z to A for titles), with pinned notes on top. Appearance has a Default sort (Newest first or Oldest first) that sets the date order and flips the other lists, which keep pinned notes first. The folder choices and default are kept in this browser.
- Export a note as Markdown, HTML, or PDF on the Mac (File > Export and the Share menu), iPhone (the share sheet), and web (Download .md, .html, and PDF). Markdown carries attached pictures as data URLs, HTML and PDF use the editor's renderer and load nothing from the network, and secrets the Vault would find are masked as •••• after a warning.
- Accounts tiles on the Mac, iPhone, and web use larger type, show the newest Gmail amount as Last payment with its month in a pill at the top right, and open the payment history with a larger chart from the graph; the typed Entered amount leaves the tile, and the add tile matches the other tiles' shape.
- Add Prompts on the Mac, iPhone, and web: a prompt list, a template editor, and a field for each unique `{{name}}`. Copy fills them in, puts the text on the clipboard, and records it in clipboard history. Prompt notes stay out of All Notes, Prompts is a reserved folder name, and adding the integration turns an existing Prompts folder into it.
- Notes support YAML front matter on the Mac, iPhone, and web: a `---` block at the top of a note is kept byte for byte through editing, renames, conflict copies, and iCloud sync. Rendered view shows it as a compact property strip with tags, source view shows it raw, and skills stay raw markdown. A front matter `title` names a note only when no heading leads it, so the title still shows once, and front matter `tags` join the note's tags.
- Inspiration on the Mac, iPhone, and web follows the Dear theme instead of a black stage: the globe sits on the app's pane, its sphere, rim, bubbles, and rings take the theme's page, text, and accent colors, and the bubble card matches the app's paper panes in light and dark.

## 2026-12-20

- House tiles on the Mac, iPhone, and web put Reset, the countdown badge, and the close button along the top, so the chore name spans the tile; the name's font shrinks as needed so the whole name always shows.
- House tiles on the Mac, iPhone, and web are smaller, with a countdown badge in the top right corner, two wheels for how often (1 to 10, and days, weeks, months, or years) that save as soon as they settle, and Reset in place of Done. A new House starts with a new everyday upkeep list, from an oil change to sweeping the porch.

## 2026-12-19

- Remove an Inspiration bubble with the trash button next to Add image on the Mac, iPhone, and web; its picture and links go with it.
- Paste an image onto the Inspiration globe to make a bubble with it, named in 3 to 15 characters for its topic: by Apple Vision and Apple Intelligence on the Mac and iPhone, and by a vision model for signed-in web users. Add image opens the file picker on the Mac, and bubble photos are stored small enough to fit many on a board.
- Inspiration offers its plus where you click the globe without spinning it, and adds the bubble at that spot; the fixed plus in the corner is gone, and the + key adds a bubble facing you, on the Mac, iPhone, and web.
- Inspiration on the Mac, iPhone, and web adds bubbles with a plus. Click a bubble to name it or fill it with a cropped photo, drag it, and click the globe to save. Coming back shows the same globe.
- Paste an image into Lightr with the keyboard shortcut on the web and Mac, the same way Paste Image adds a layer.
- Move the Lightr wrap list to GIMP-style tabs at the top right on the Mac, iPhone, and web, with New wrap beside the tabs.
- Round the Lightr 3D lighter on the Mac, iPhone, and web so the body corners, top and bottom rims, and metal hood follow a BIC Maxi.

## 2026-12-18

- Match Lightr on the Mac, iPhone, and web to the original studio: a flat wrap, a BIC-style 3D lighter you can orbit, a vinyl and shell inspector, and a six-slot Letter sheet with cut guides.
- Match the Songs board on the Mac and iPhone to the web: three bordered panels that stack when narrow, capsule buttons, fitted song-name pills, cue buttons that wrap the selected lyrics, and chord pills that stay on the stage and show when they will be removed.
- Add Inspiration on the Mac, iPhone, and web: a globe of ideas you place, drag, resize, and link. The board is a note and syncs across devices.
- Vault is now an integration in the marketplace on the Mac and iPhone instead of a fixed Library row. Add it once and it shows under Integrations; it reads every note and owns no folder.
- Retire the Lyrics integration: Songs is the lyrics integration on the Mac, iPhone, and web. Each device moves its old Lyrics folder to the Trash once, and Dear no longer talks to the lyrics site.
- Size each song name in the Songs list to fill its pill: short names grow to the pill's height and long names shrink to its width, on one line, on the Mac, iPhone, and web.
- Add Lightr on the Mac, iPhone, and web: a lighter-wrap studio with a flat collage, a 3D preview, background removal, and a six-slot Letter sheet. Each wrap is a note and syncs across devices.
- Songs shows in the Mac sidebar once the app update installs. The previous Mac build could not compile the song list.
- Song rows show only the song name. The “Edit lyrics” label is gone on the Mac, iPhone, and web.
- Songs brought over from the lyrics site keep their setlist order, page breaks, and chord pills.
- The Songs editor puts cue buttons on the left and chord notes on the right, above lyrics that fill the pane. The iPhone preview is just the screen.
- Add Songs on the Mac, iPhone, and web: a lyrics editor with an iPhone showing where each page lands, plus cues, page breaks, and chord pills.
- The web app moves to my.dearnotes.app and the integration marketplace to marketplace.dearnotes.app, while dearnotes.app becomes the home page; old share, add, and sample links redirect.
- Shared notes are no longer world-readable in CloudKit; a DearShareService role lets the share endpoint read and delete them, so links cannot be listed by anyone.
- The Mac, iPhone, and web apps share one demo library, and scripts/screenshots.sh captures all three in light and dark for the home page.
- A marketing site for dearnotes.app, built from the AstroWind template in `site/`, shows the Mac, iPhone, and web apps, how they sync, what runs where, and the integrations, with Privacy Policy, Terms of Use, and Data Retention pages and a static marketplace page for marketplace.dearnotes.app.
- Shared note links open once through a server endpoint on the web app, which deletes the shared copy as it serves it and clears unopened links after seven days.
- An integration marketplace lists every integration: on the Mac and iPhone it fills the two right panes, and on the web it is a public page at dearnotes.app/marketplace where adding one signs you in first.
- Right-click a Kanban board under Integrations to remove it, as with other integrations; the board and its cards move to the Trash, on the Mac, iPhone, and web.
- An open Kanban card has a trash button next to Done, and clicking anywhere else on the board saves and closes it the way Done does, on the Mac, iPhone, and web.

## 2026-12-17

- Rebuild Kanban on the Mac, iPhone, and web: each card is its own iCloud record ordered by a rank, so a move saves one card and a sync no longer reshuffles or brings back cards.
- Removing a Kanban card or lane, by dragging it off the board or from its menu, shows Undo for five seconds, and Command-Z or Control-Z works too.
- Every Kanban drag has a menu equivalent, screen readers hear where a card landed, and a phone shows one lane at a time with a lane strip.
- Kanban boards from earlier versions move to card records the first time any device opens them, keeping deleted cards deleted.

- Dragging a Kanban card off its lane shows a Remove badge, and letting go past that point removes it with a poof, on the Mac, iPhone, and web.
- A Kanban card opens its name in a small editor, and dragging it off the lane removes it, on the Mac, iPhone, and web.
- The web Kanban board drags cards and lanes, and a card edited on the Mac, iPhone, or web stays one card.
- Notes save their title, folder, kind, and tags in iCloud, and a GitHub, GitLab, Dev, or Lyrics item stays one note on the Mac, iPhone, and web.
- Kanban cards and account statement months sync as their own records. The amount you type on an account stays the entered amount.
- A shared link remembers which note it came from. Appearance, folders, host tokens, clipboard text, and the bill connection sync as their own records.

## 2026-12-16

- Gmail search uses the sender from each starred example bill, and saves the labeled amount due when a prior balance is also shown.
- The mortgage search reads noreply-servicing@myloanservicer.com so password mail does not crowd out the payment.
- GitLab projects that are no longer in the synced list move to the Trash on the Mac, iPhone, and web.
- Kanban boards are named by you and shared across the Mac, iPhone, and web, with lanes and cards that stay one copy when they sync.

## 2026-12-15

- Find account statements in Gmail from Settings and draw the last twelve months as a line on each account tile, on the Mac, iPhone, and web.
- Account tiles label the amount you type as Entered and the statement amount as Gmail, on the Mac, iPhone, and web.
- CFPUA statements from cfpua-ebill.org are included when the account provider is CFPUA.
- Accounts has a Sync Gmail button that searches mail now, on the Mac, iPhone, and web.
- Name a note when you create it, and rename it from the title at the top of the note, on the Mac, iPhone, and web.
- Trashing a note no longer makes another Untitled copy appear in the library.
- The Mac update window shows a short summary from RELEASE-NOTES.md instead of the GitHub release page. Each push replaces that file.

## 2026-12-14

- Restyle the Mac, iPhone, and web apps as a liquid-glass window: a warm gradient behind a frosted frame, rounded paper panes, and quiet controls.
- On the web, drop the floating window frame so the panes fill the page. A saved GitHub or GitLab token is a pill; click it to replace or revoke the token.
- Drag the edges between the sidebar, note list, and editor on the web, the way a code editor resizes its panes. The widths stay on this browser.
- Keep the last 40 copies in sync across the Mac, iPhone, and web. iPhone and the web still ask before reading a copy made in another app.
- Drag a pasted picture to move it on the note, and drag its corner to resize it, on the Mac and the web.
- A picture is part of the note: Backspace removes it, and Delete Image is on the menu you get from a right-click, on the Mac, iPhone, and web.
- Restore the brutalist DEAR wordmark: heavy capitals beside a deer of the same height, with the tagline Data Encrypted At Rest.
- Put the deer to the right of DEAR, and let Data Encrypted At Rest run the full width of the sidebar.

## 2026-12-13

- Add a House integration. Opening it shows how long is left on each household chore, including an air filter every 3 months and a refrigerator water filter every 6 months. Done records that you did it today, and the notes sync across the Mac, iPhone, and web.
- Show four account tiles in a row on a wide window, with the type at three quarters of the previous size.
- Use a GitHub or GitLab token saved on the Mac, iPhone, or web app on the other two. The website then lists every project that token can see, not only projects already opened on another device.
- Add a Bookmarks integration. Chrome bookmarks become notes in the same folders. Adds, edits, and deletes on the Mac or iPhone are applied by a Chrome extension when the Mac app and Chrome are both open. The website shows the notes.
- Keep the last 40 copies in a Clipboard view of tiles, on this device only. iPhone and the web ask before reading a copy made in another app. The Mac does not need that prompt.
- Encrypt the local Dear library on disk with Apple file protection. Notes stay ordinary markdown while the Mac or iPhone is unlocked. Skills and iCloud are unchanged.
- Show skill tiles at half the previous height, with the icon and name scaled to fit.
- Add a folder from the plus next to Folders on Mac, iPhone, and the web, then type its name. Drag a note onto a folder to move it there. An empty folder stays in the sidebar and syncs with the other devices.

## 2026-12-12

- After a GitHub or GitLab token is saved, replace the token form with a short active line and buttons to update or revoke it.
- Open a library with no note selected on a home page that can create a note, add an integration, or open the docs, with a bubble for a note and each integration.
- Replace the stock Welcome to Dear note with a guide for the device you are using, and a switcher for macOS, iOS, and the web. New libraries already include that note.
- Name the song sync integration Lyrics in the sidebar.
- Add an Accounts integration: the list is hidden, and the rest of the window is tiles for each monthly bill, including Power, Water, Mortgage/Rent, Gym, and Internet, plus a tile to add another.
- Remove an account from the X on its tile. The main Mac window keeps close, minimize, and zoom.
- Keep the sign-in tagline while the Apple window is still open, instead of saying sign-in did not complete.
- Open the web sign-in card as DEAR, with the tagline "A notes app you'll fawn over" and the standard Sign in with Apple button, over the blurred sample library.
- Use the cartoon deer as the icon on Mac, iOS, and the web, filling the icon edge to edge with no frame around it.
- On a Mac, read every ~/.agents/skills/<name>/SKILL.md and create a note for each one, named after that folder, with the default icon when the file does not set one.
- Let the sandboxed Mac app read and write ~/.agents/skills, so installed skills show up and skills created in Dear are saved there.

## 2026-12-11

- Use the red deer as the icon on Mac, iOS, and the web.
- Open notes on the rendered page. Show Markdown is the control that reveals the source, and Render Markdown returns to the page. Skills stay as Markdown source, with no render control.
- Show GitHub as repositories: a card for each repo, and the README, latest release, and files when one is selected. The same cards are on the web.
- Open a repository file in the editor, with the folder grid underneath. Markdown is rendered the way GitHub shows it, and choosing a folder opens the files inside it.
- Show GitLab projects in GitLab's list: namespace, role, pipeline, stars, forks, merge requests, and issues. Selecting one opens the README and files, the same way a GitHub repository does.
- Keep a Skills folder under Integrations, with skill tiles and skill wording, even when this device has not saved an integration list yet.
- Draw the Mac window as the same industrial columns as the web app: wordmark, search, list, and an editor bar in the pane.
- Add Font Awesome marks to every folder and skill icon picker, including GitHub, GitLab, and the other listed icons.
- Choose a folder icon from the pictures themselves. The picker no longer lists the icon names.
- Save a GitHub or GitLab token in the web app. It stays in this browser and is sent when that host is opened.
- Fit each skill name inside its tile. The tile has a hard black shadow, and the icon is larger and in color.
- Let notes, skills, Lyrics, and Dev use the full view pane, with the editor menu on one row.
- Show Dev as projects in a Finder-style list. Opening one shows its files, with the editor on top and the folder underneath, and edits are saved into the folder.

## 2026-12-10

- Redesign the web, Mac, and iOS apps as one industrial system: Swiss print on light themes, tactical telemetry on dark themes, with sharp grids, heavy headers, monospace labels, and hazard red. Notes, themes, and sync work as before.
- Select multiple notes and delete them on the web, Mac, and iOS. Notes move to the Trash, and notes already in the Trash are deleted permanently.
- Keep the web library on this browser, so a refresh shows your notes immediately and iCloud sends only what changed.
- Show Skills as named tiles, two per row, and start each new skill from the SKILL.md template.
- Ask for a skill name before creating it, and use that name for the folder, the name field, and the tile.
- Show a default icon on every skill tile, and let a click on the icon choose a new one.
