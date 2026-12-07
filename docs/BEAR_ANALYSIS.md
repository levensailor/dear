# Bear: UI, layout and functionality analysis

Source: Bear 2 (macOS/iOS), https://bear.app. Used here as the reference for Dear's v1.

## Layout (macOS, three columns)
1. **Sidebar** (narrow, tinted): fixed smart lists (Notes, Untagged, Todo, Today, Locked, Trash, Archive), then a **nested tag tree** (`#work/project`). Tags are the only organizing primitive; there are no folders.
2. **Note list** (middle): title, 1-2 line snippet, date, pinned notes on top, sort by modified/created/title, search field above it with live match highlighting.
3. **Editor** (right): single column, generous margins, no chrome. Header/footer toolbar appears on hover.

iOS collapses this to sidebar -> list -> editor navigation, with a formatting bar above the keyboard.

## Editor behavior
- Markdown is **styled live in place** (not split preview). Syntax characters stay visible but dimmed.
- First line is the title. No separate title field.
- `#tag` typed inline creates tags. Nested with `/`.
- Lists, todos (`- [ ]`), quotes continue on Enter and end on a blank item.
- Code blocks with syntax highlighting, tables, footnotes, wiki links `[[Note]]`, images/files inline.
- Focus mode, typewriter scrolling, word/char count popover, note info.

## Customization
- ~12 themes (Bear Light/Dark, Solarized, Dracula, Toothpaste, ...) incl. paired light/dark.
- Editor font, size, line spacing, editor width. Sidebar width and list density.

## Storage and sync
- SQLite database in a group container, **not** plain files. Sync is CloudKit (private DB), so notes are locked inside the app unless exported.
- Export: Markdown, TextBundle, HTML, PDF, DOCX. Import: Markdown/TextBundle/Evernote/etc.
- Pro features: sync, themes, export, locking, encryption.

## Pain points that motivate Dear
- Tags-only model gets unwieldy at thousands of notes. No folders, no collections with behavior.
- Slow release cadence. No plugin or integration surface. Closed data format.

## Must-haves carried into Dear
| Requirement | Dear v1 approach |
|---|---|
| iCloud sync | Like Bear: CloudKit private database (CKSyncEngine) in the user's iCloud account, iCloud Drive not required. Local copies are plain `.md` files. |
| Markdown | Live-styled editor (headings, bold/italic, code, quotes, lists, todos, links, tags). Smart list continuation. |
| Themes | 9 built-in themes + System (auto light/dark) + fully custom colors, font, size, spacing. Themes sync via iCloud key-value store. |
| Organization | Real folders **and** nested `#tags`, pinned notes, smart lists. |
