# CloudKit schema

Container `iCloud.com.levensailor.dear`.

Private database encryption is CloudKit's encryption at rest. The public database holds `DearShare`, `DearTopTenChallenge`, and `DearTopTenResponse` records. `DearShare` and `DearTopTenChallenge` have no `_world` READ and are read and deleted by the server-to-server `DearShareService` role. Tokens, bill credentials, and note bodies stay in the private database.

CloudKit system fields exist on every record: `recordName`, `recordChangeTag`, creation and modification dates, and the change tag used for conflicts. They are not repeated below.

Index words mean the CloudKit dashboard flags: queryable, sortable, and searchable. `cloudkit/Schema.ckdb` declares indexes with `QUERYABLE`, `SORTABLE`, and `SEARCHABLE`; the flags below are what the clients already query, or what the suggested fields need.

## Deploying schema changes

1. Declare every new record type, field, index, and grant in `cloudkit/Schema.ckdb`.
2. Validate and import that file into Development with `cktool`, as described in the [Apple cktool skill](.agents/skills/apple-cktool/SKILL.md).
3. Review the diff and deploy to Production in CloudKit Console with **Deploy Schema Changes**. Release builds and `my.dearnotes.app` use Production, where record types are not created on the fly.
4. Record the exported Production schema in `cloudkit/Schema.production.ckdb`.

`cloudkit/verify-schema.ts` exports the Development schema and compares it byte for byte with `cloudkit/Schema.ckdb`. It uses the packages in `cloudkit/package.json` and needs `CKTOOL_MGMT_TOKEN`, `CLOUDKIT_TEAM_ID`, and `CLOUDKIT_CONTAINER_ID`. It does not import anything or touch Production.

CloudKit JS `saveRecords` resolves with `hasErrors` and `errors`, and Swift `modifyRecords(saving:deleting:)` reports per-record failures in `saveResults`, without necessarily throwing. Check those results before treating a save as successful. When the Rank-Off record types were missing from the schema, the clients ignored the refused saves and shared links to records that did not exist (LEVE-433).

## Zones

| Zone | Database | Sync |
|---|---|---|
| `Notes` | Private | `CKSyncEngine` in `Dear/Model/CloudSync.swift`. Web uses `fetchRecordZoneChanges` with the `noteRecordTypes` in `web/src/cloudSchema.ts`: `Note`, `Attachment`, `ExternalLink`, `KanbanCard`, `Statement`, `MindMapNode`, `MindMapConnection`, `PromptProject`, and `PromptSecret`. |
| Default | Private | Direct fetch and save by record name. Appearance, tokens, clipboard, and the bill bridge. |
| Default | Public | `DearShare`, `DearTopTenChallenge`, `DearTopTenResponse`. |

## Current records

### Note

Zone `Notes`. Record name is the note UUID, uppercase, the same value as `Note.id`.

| Field | Type | Now | Index |
|---|---|---|---|
| `path` | String | Relative path, such as `Recipes/Pasta.md`. Folder and trash are derived from it. Trash is the prefix `_Trash/`. | |
| `body` | String | The whole markdown document. | |
| `modified` | Date | Last edit. The web also tries a sort on `modifiedTimestamp` when `modified` is not sortable. | Sortable |
| `pinned` | Int64 | `1` pinned, `0` otherwise. | Queryable |

Written by `CloudSync.makeRecord` and `saveNote` in `web/src/cloud.ts`. A cold web fetch asks for `path`, `modified`, and `pinned` first, then loads `body`. Recent notes query `modified` descending (40) and `pinned` equals `1` (80).

`body` is the document for every feature. These values are parsed out of it and are not fields:

| Kind | Where it lives in `body` |
|---|---|
| Ordinary note | Markdown. Title is the first heading. Tags are `#tags`. Links are `[[Title]]`. |
| Skill | YAML front matter (`name`, `icon`, `description`) in a Skills folder. |
| GitHub or GitLab repo | `<!-- dear-repo {…} -->` plus a `<url>`. |
| Kanban | One note per board holds the lanes as `<!-- dear-kanban2 {...} -->` JSON. Each card is a `KanbanCard` record. The note id is a UUID v5 of `kanban` and the board name. |
| Mind map | One note per map: `# Name` and `<!-- dear-mindmap {"v":1} -->`. Each branch is a `MindMapNode` record. The note id is a UUID v5 of `mindmap` and the folder name. |
| Account | Front matter: `provider`, `account`, `signin`, `autopay`, `bill`, `bill_history` (`YYYY-MM:amount` pairs). |
| House | Front matter: `room`, `every`, `unit`, `done`. |
| Bookmark, lyric, dev project | Markdown in that integration's folder. |
| Top 10 | A `# Topic` heading followed by lines `1.` to `10.`. |
| Calendar meeting | Markdown in the Meetings folder, followed by `<!-- dear-calendar key="<event id>@<start time>" -->`, which identifies one occurrence of an event. |
| Recipes | Markdown recipe notes, plus a hidden `_recipes.md` in each Recipes folder that maps Paprika ids to notes and content hashes. |

### Attachment

Zone `Notes`. Record name is the attachment id.

| Field | Type | Now | Index |
|---|---|---|---|
| `note` | String | Parent note UUID. Stays a string because existing attachment records already use it. | Queryable |
| `noteRef` | Reference | Parent `Note`. Added in development beside `note`. | Queryable |
| `name` | String | File name. | |
| `file` | Asset | Bytes at `_Attachments/<noteID>/<name>`. | |

A missing Production `Attachment` type is remembered for 15 minutes and uploads pause. See `attachmentsBlockedUntil` in `CloudSync.swift`.

### DearAppearance

Private default zone. One string field, `payload`, holds JSON. Six record names share this type.

| Record name | JSON | Cap |
|---|---|---|
| `Dear-Appearance-v1` | `chromeStyle`, `accentColor`, `typographyBySystem`, `fontName`, `fontSize`, `lineSpacing`, `folderIcons`, `integrationFolders`, `userFolders`, `sectionOpacity`, `opacityScope`, legacy `themeID` and `customThemes` | 64,000 UTF-16 units |
| `Dear-Host-Tokens-v1` | `github` and optional `readwise` slots of `{ token, modified }`, and `gitlab`, an object of those slots keyed by origin | 16,000 UTF-16 units |
| `Dear-Raindrop-Token-v1` | `{ token, modified }`. An empty `token` with a `modified` time revokes the token on other devices. Kept separate so an older app rewriting `Dear-Host-Tokens-v1` cannot drop it. | 4,000 UTF-16 units |
| `Dear-Repo-Selection-v1` | `{ folders: { <integration folder>: { host, origin, ownership?, includeForks?, includeArchived?, autoInclude?, repos } } }`. Each option is `{ value, modified }` and each repository ID maps to `{ on, modified }`. The later `modified` wins; a tie keeps the iCloud copy. A missing option uses the default, and a missing repository follows `autoInclude`. | 500,000 UTF-16 units, 30 folders, 5,000 repositories per folder |
| `Dear-Clipboard-v1` | `{ items: [{ id, text, at, image? }], removed, cleared }` for the last 40 copies. `image` is a data URL. | About 700 KB |
| `Dear-Bill-Bridge-v1` | `url`, `token`, and `enabled` slots of `{ value, modified }` | The bridge read token. The Gmail refresh token stays on the bill service. |

In `Dear-Appearance-v1`, `chromeStyle` is a [design system ID](docs/design-systems/README.md#stored-ids-and-editor-presets), `sectionOpacity` is 20 to 100 in steps of 5, and `opacityScope` is `full` or `menus`. Older records without these fields load as Liquid Glass, 100%, and Full app. `accentColor` is optional `#RRGGBB`; absence restores profile colors. The active system uses top-level `fontName`, `fontSize`, and `lineSpacing`. Optional `typographyBySystem` maps inactive IDs to objects with those three fields. A local switch saves the outgoing values and restores the incoming ones, or its preset. A remote load applies the complete snapshot without switching logic. Named palettes no longer resolve: `themeID` writes `system` and historical `customThemes` pass through for backward compatibility. No new record fields are needed. Older clients that rewrite the payload may drop the new settings.

No indexes. Clients fetch each record by name.

### DearShare

Public default zone. Record name is the one-time token.

| Field | Type | Now | Index |
|---|---|---|---|
| `title` | String | Copy of the note title. | |
| `body` | String | Copy of the note body. | |
| `expires` | Timestamp | Seven days from publish. | |
| `used` | Int64 | `0` until the link is opened, then `1`. | |

Opening the link via `/api/share/open` reads the record with the `DearShareService` server-to-server key, deletes it, and then returns it so a link opens once. A daily cron deletes expired records past 7 days. This is not a `CKShare`.

### DearTopTenChallenge

Public default zone. Record name is the Rank-Off token in `https://my.dearnotes.app/?topten=<token>`. Created by the owner's Mac, iPhone, or signed-in web app.

| Field | Type | Now | Index |
|---|---|---|---|
| `title` | String | List topic without the "Top 10" prefix. | |
| `items` | String list | Owner's filled slots in rank order, 3 to 10. Left out for a group list whose owner ranked fewer than 3. | |
| `mode` | String | `rank_yours`, `group` (group list), or legacy `guess_mine`. | |
| `ownerName` | String | Optional, at most 40 characters. | |
| `expires` | Timestamp | Seven days from publish. | Queryable, sortable (daily sweep) |
| `maxResponses` | Int64 | `20`. | |
| `revoked` | Int64 | `0`, or `1` once the owner ends it. | |
| `listID` | String | The owner's Top 10 note ID. | |
| `ownerKeyHash` | String | Lowercase hex SHA-256 of a random 256-bit owner key made on the publishing device. The key stays in that device's local Rank-Off history and is sent only as the `X-Dear-Owner-Key` header to `GET /api/topten/owner`. Missing on Rank-Offs published before LEVE-409; their responses can't be read. | |

Grants: `_icloud` CREATE, `_creator` WRITE (revoke), `DearShareService` READ and WRITE (`/api/topten/*` lookups and the sweep). No `_icloud` or `_world` READ, so challenges cannot be read or listed by friends or with the web API token.

### DearTopTenResponse

Public default zone. Record name is a random UUID. Created only by `/api/topten/respond` with the server-to-server key.

| Field | Type | Now | Index |
|---|---|---|---|
| `challenge` | String | The challenge token. | Queryable |
| `displayName` | String | Typed by the friend, at most 40 characters. | |
| `order` | String list | The friend's order. | |
| `score` | Int64 | Rank-Off score, 0 to 100. | |
| `created` | Timestamp | Submission time. | Sortable |
| `viewerKeyHash` | String | Lowercase hex SHA-256 of the viewer key `/api/topten/respond` returns once to the submitting friend. `/api/topten/results` requires that key in the `X-Dear-Viewer-Key` header. | |

Grants: `DearShareService` READ, CREATE, and WRITE; `_creator` WRITE. No `_icloud` or `_world` READ or CREATE: a signed-in friend must not be able to query other friends' lists by `challenge` or forge a response. Owners read responses through `GET /api/topten/owner` with their owner key, and friends through `GET /api/topten/results` with their viewer key; both check the record server-side. `web/test/test_topten_api.py` fails if either grant comes back.

Both types must be in the Production schema before Rank-Off links work: release builds and `my.dearnotes.app` use Production, where CloudKit does not create record types on the fly. They are included in `cloudkit/Schema.production.ckdb`, recorded after the December 25, 2026 deploy. `web/test/test_topten_api.py` fails if `Schema.ckdb` stops declaring a field or index the API sends.

## Stored on the device only

| Data | Where | Why it matters |
|---|---|---|
| Local integration links | `integrations.json` on the device | The device's copy of which note is which GitHub, GitLab, Dev, or Readwise item. These links also sync as `ExternalLink` records, described below. |
| Integration `known` and `selected` | Same file | The working copy of which repos are chosen. `Dear-Repo-Selection-v1` is the copy the iPhone and web read. Unchoosing a repo trashes the note. |
| Dev folder grant | Security-scoped bookmark | The grant cannot move to another Mac. |
| WordPress application password | Keychain, `dear.wordpress.<configID>` | Stays on the Mac that publishes to WordPress. |
| Keychain copy of tokens | Keychain | The private CloudKit payload is the copy other clients read. |
| `sync-state.json` | Application Support | Record system fields and body hashes, plus the sync cursor at that moment. It is written again only when a record changes. |
| `engine-sync-state.json` | Application Support | Sync cursor. Every fetch changes it, so it has a small file of its own. On launch the file written last supplies the cursor. When `sync-state.json` cannot be read, Dear ignores this one and fetches everything again. |
| Integration API responses | Memory, through `Dear/Integrations/APISession.swift` | Mac and iPhone keep these responses in an 8 MB memory cache instead of the shared on-disk cache. |

Clipboard sync on Mac and iPhone records a local revision before merging in the background. If the user copies or removes an item during that merge, Dear discards the merge result and syncs again, so the newer change is kept (`Dear/Integrations/Clipboard.swift`). Clipboard and appearance records are saved to iCloud only when their contents change.

`ExternalLink` today: `integration`, `externalID`, `target`, `baseHash`, `created`, `updated`, `hidden`, `fullName`, `detail`, `language`, `stars`, `forks`, `visibility`, `homepage`, `namespace`, `role`, `issues`, `mergeRequests`, `pipeline`.

## Add these fields to current records

Keep every current field. Old records omit the new ones. Readers derive the old meaning from `path` and `body` when a new field is empty.

### Note

| Field | Type | Values | Index |
|---|---|---|---|
| `title` | String | First heading, or the file name. | Searchable, queryable |
| `folder` | String | Parent path. Empty at the library root. | Queryable |
| `kind` | String | `note`, `skill`, `repo`, `kanban`, `mindmap`, `account`, `house`, `topten`, `gift`, `bookmark`, `readwise`, `song`, `lightr`, `inspiration`, `prompt`, `dev` | Queryable. Wish List items say `gift` (their folder is still `Gifts`), Raindrop bookmarks say `bookmark`, and Recipes and Calendar meeting notes say `note`. Records saved before Lyrics was retired may still say `lyrics`. |
| `tags` | List of String | Hashtags outside code. | Queryable |
| `trashed` | Int64 | `1` when `path` is under `_Trash/`. | Queryable |
| `snippet` | String | The short line already shown in the list. | |
| `repoHost` | String | `github` or `gitlab` when `kind` is `repo`. | Queryable |
| `repoFullName` | String | `owner/name` when `kind` is `repo`. | Queryable |

`body` stays the document. These fields are a copy so a list and a repository lookup do not need every body.

### Attachment

| Field | Type | Change | Index |
|---|---|---|---|
| `note` | String | Already a string on existing records, so the type stays. | Queryable |
| `noteRef` | Reference to `Note` | The parent note. The schema file cannot set the delete rule; set Delete Self in the dashboard if a deleted note should remove its files. | Queryable |

### DearShare

| Field | Type | Change | Index |
|---|---|---|---|
| `expires` | Timestamp | Already stored. | Queryable, sortable |
| `note` | String | The private note id this copy came from. The public record must not include tokens or other notes. | |

## New records

Add these beside the current records. Do not stop writing the current record until every client can read the new one.

### ExternalLink

Zone `Notes`. Record name is `link-` plus the note UUID. The note already uses the bare UUID, and record names are unique per zone.

| Field | Type | Index |
|---|---|---|
| `note` | Reference to `Note` | Queryable |
| `integration` | String | Queryable |
| `kind` | String | Queryable. `github`, `gitlab`, `dev`, `readwise` |
| `externalID` | String | Queryable |
| `target` | String | |
| `fullName` | String | Queryable. `owner/name` |
| `host` | String | Queryable |
| `hidden` | Int64 | Queryable |
| `baseHash` | String | |
| `created` | Date | Sortable |
| `updated` | Date | Sortable |
| `detail` | String | |
| `language` | String | |
| `stars` | Int64 | |
| `forks` | Int64 | |
| `visibility` | String | |
| `homepage` | String | |
| `namespace` | String | |
| `role` | String | |
| `issues` | Int64 | |
| `mergeRequests` | Int64 | |
| `pipeline` | String | |

A security-scoped bookmark stays on the Mac that granted it. `target` may hold a display path.

### KanbanCard

Zone `Notes`. Record name is the card id.

| Field | Type | Index |
|---|---|---|
| `board` | Reference to the board `Note` | Queryable |
| `lane` | String, the lane id | Queryable |
| `rank` | String, a fractional index; cards sort by `rank`, then record name | Sortable |
| `title` | String | |
| `text` | String | |
| `trashed` | Int64, 0 or the removal time in ms | Queryable |
| `modified` | Timestamp of the last change | |
| `rev` | Int64 | |
| `order` | Double, written by older clients only | Sortable |

The card record is the only copy of a card. A move writes `lane` and `rank` on that one card, and a save sends only the field groups that changed, on top of the record's change tag. A stale tag reads the server copy, lays the changed groups over it, and saves again, so a move on one device and a rename on another both stay. Removing a card sets `trashed`; Undo clears it, and any client deletes a card trashed for more than 30 days. Deleting a board note for good deletes its cards.

The board note keeps the lanes: `{"deleted":[{id,rev}],"lanes":[{id,name,rank,rev}],"v":2}` with sorted keys, so every client writes the same bytes. A note from an older client, with cards inside it, is moved to card records by the first client that reads it; a record with a higher `rev` is kept and a tombstone keeps a deleted card deleted. `shared/kanban-fixtures.json` holds the keys, note text, and merges every client must reproduce.

`rank`, `trashed`, and `modified` are in `cloudkit/Schema.ckdb` and the Production snapshot `cloudkit/Schema.production.ckdb`. In an environment where they are missing, a card save is refused; the Mac and iPhone keep the change in `kanban-cards.json` and the web keeps it in the tab, and both retry every 15 minutes.

### PromptProject

Zone `Notes`. Record name is `prompt-` plus the note UUID.

| Field | Type | Index |
|---|---|---|
| `note` | Reference to the prompt `Note` | Queryable |
| `config` | String JSON of the eleven menus. Secret values are empty. | |
| `modified` | Timestamp of the last change | Sortable |

### PromptSecret

Zone `Notes`. Record name is `prompt-secret-` plus the note UUID and the secret path with dots replaced by underscores.

| Field | Type | Index |
|---|---|---|
| `note` | Reference to the prompt `Note` | Queryable |
| `path` | String, such as `scm.pat` | Queryable |
| `value` | String | |
| `modified` | Timestamp of the last change | Sortable |

Compiled prompts list env names only. Secret values never go in the note body.

### MindMapNode

Zone `Notes`. Record name is the node id.

| Field | Type | Index |
|---|---|---|
| `board` | Reference to the map `Note` | Queryable |
| `parent` | String, the parent node id, or empty for a main branch | Queryable |
| `rank` | String, a fractional index; siblings sort by `rank`, then record name | Sortable |
| `title` | String | |
| `collapsed` | Int64, 1 when the branch is folded | |
| `color` | String, `#RRGGBB` or empty for the branch color | |
| `trashed` | Int64, 0 or the removal time in ms | Queryable |
| `modified` | Timestamp of the last change | |
| `rev` | Int64 | |
| `offsetX`, `offsetY` | Double. For a branch, its offset in points from its automatic slot; the subtree moves with it. For a main node of its own, its center. Missing means 0. | |
| `floating` | Int64, 1 when a node with an empty `parent` is a main node of its own instead of a branch of the map name. Missing means 0. | |

The map name is the root and lives in the note heading, not in a record. A save sends only the field groups that changed (placement, title, collapsed, color, trashed, position) on top of the change tag, where position is `offsetX`, `offsetY`, and `floating` together, and a stale tag merges those groups into the server copy, as cards do. A new node in its automatic slot leaves the position fields out, and a record without them loads in automatic layout, so maps saved before these fields existed open unchanged. The three position fields must be deployed to Production before moving a node or adding a main node saves there. A new map writes the starter branches from `shared/mindmap-starter.json` with ids every client derives from the map id, so two devices seeding the same map write the same records. Removing a map moves its note to the Trash; deleting it for good deletes its nodes. `shared/mindmap-fixtures.json` holds the ids, note text, and tidy-tree layout every client must reproduce.

`MindMapNode` must be deployed to Production before node saves work there. Until then the Mac and iPhone keep changes in `mindmap-nodes.json`, the web keeps them in the tab, and both retry every 15 minutes; the web also reads notes without the type so the rest of the library still loads. `MindMapNode`, including its position fields, and `MindMapConnection` are included in `cloudkit/Schema.production.ckdb`.

### MindMapConnection

Zone `Notes`. Record name is the connection id. Each record is a cross connection between two nodes that are not parent and child.

| Field | Type | Index |
|---|---|---|
| `board` | Reference to the map `Note` | Queryable |
| `fromNode` | String, the starting node id, or `root` for the map name | Queryable |
| `toNode` | String, the ending node id, or `root` for the map name | Queryable |
| `title` | String | |
| `curveX`, `curveY` | Double. Offset of the line's midpoint from the straight path, in points. Zero is a straight line. | |
| `startMarker`, `endMarker` | String. `none`, `arrow`, or `dot`. New connections start with `none` and end with `arrow`. | |
| `lineWidth` | Int64, 1 to 6; default 2 | |
| `dashed` | Int64, 1 when dashed. New connections are dashed. | |
| `color` | String. Empty for the theme accent, `text` for the theme text color, or `#RRGGBB`. | |
| `trashed` | Int64, 0 or the removal time in ms | Queryable |
| `modified` | Timestamp of the last change | |
| `rev` | Int64 | |

A stale change tag merges the unsent field groups (ends, title, curve, style, trashed) into the server copy. Deleting a node trashes the connections that touch it in the same undo step. Connections trashed for more than 30 days expire. If the record type is missing from Production, the Mac and iPhone keep connections on the device and retry every 15 minutes, and the web keeps them in the tab.

### Statement

Zone `Notes`. Record name is `<account note UUID>:<YYYY-MM>`.

| Field | Type | Index |
|---|---|---|
| `account` | Reference to the account `Note` | Queryable |
| `period` | String | Queryable, sortable. `YYYY-MM` |
| `amount` | Double | |
| `source` | String | `gmail` or `entered` |

The typed amount on the account stays in the note. A statement does not replace it. `source` `entered` is the typed amount for that month when one is saved. `source` `gmail` is the scanned statement.

### Folder

Private default zone. Record name is the folder name.

| Field | Type | Index |
|---|---|---|
| `name` | String | Queryable |
| `icon` | String | |
| `order` | Double | Sortable |
| `kind` | String | Queryable. `user` or `integration` |

### Appearance

Private default zone. Record name `Dear-Appearance-fields-v1`. The payload record keeps the name `Dear-Appearance-v1`. Mac and iPhone mirror some appearance values here when they change. The [DearAppearance](#dearappearance) payload remains the record that stores the design system, accent color, and per-system editor settings, so keep it when migrating these records.

| Field | Type | Index |
|---|---|---|
| `themeID` | String | Current clients write `system`. |
| `fontName` | String | |
| `fontSize` | Double | |
| `lineSpacing` | Double | |
| `customThemes` | String | JSON list of historical themes, retained for older clients. |
| `folderIcons` | String | JSON object until `Folder` records exist. |

`integrationFolders` and `userFolders` move to `Folder`.

### AI credentials

Private `DearAppearance` record `Dear-AI-Credentials-v1`. The payload is a JSON object of Anthropic, OpenAI, Google, xAI, and Cursor keys. The keys are never written into a note. `AICredential` is declared for the same fields if a later client stores one record per provider.

### HostToken

Private default zone. Record name is `github`, `readwise`, or `gitlab:<origin>`. Readwise is stored with the host `readwise.io` and an empty origin.

| Field | Type | Index |
|---|---|---|
| `host` | String | Queryable. `github` or `gitlab` |
| `origin` | String | Queryable. Empty for GitHub. |
| `token` | String | Private database only. |
| `modified` | Date | Sortable |

### ClipboardItem

Private default zone. Record name is the clip UUID.

| Field | Type | Index |
|---|---|---|
| `text` | String | |
| `at` | Date | Sortable |
| `image` | Asset | Omit when the clip is text. |
| `removed` | Int64 | Queryable. `1` after the user deletes it. |

Keep the newest 40 clips with `removed` equal to `0`.

### BillBridge

Private default zone. Record name `Dear-Bill-Bridge-fields-v1`. The payload record keeps the name `Dear-Bill-Bridge-v1`.

| Field | Type | Index |
|---|---|---|
| `url` | String | |
| `token` | String | Private database only. |
| `enabled` | Int64 | |
| `urlModified` | Date | |
| `tokenModified` | Date | |
| `enabledModified` | Date | |

## Indexes to create

| Record | Field | Flags |
|---|---|---|
| `Note` | `modified` | Sortable |
| `Note` | `pinned` | Queryable |
| `Note` | `folder` | Queryable |
| `Note` | `kind` | Queryable |
| `Note` | `title` | Queryable, searchable |
| `Note` | `tags` | Queryable |
| `Note` | `trashed` | Queryable |
| `Note` | `repoHost` | Queryable |
| `Note` | `repoFullName` | Queryable |
| `Attachment` | `note` | Queryable |
| `Attachment` | `noteRef` | Queryable |
| `ExternalLink` | `note` | Queryable |
| `ExternalLink` | `kind` | Queryable |
| `ExternalLink` | `externalID` | Queryable |
| `ExternalLink` | `fullName` | Queryable |
| `ExternalLink` | `host` | Queryable |
| `ExternalLink` | `hidden` | Queryable |
| `ExternalLink` | `updated` | Sortable |
| `KanbanCard` | `board` | Queryable |
| `KanbanCard` | `lane` | Queryable |
| `KanbanCard` | `order` | Sortable |
| `KanbanCard` | `rank` | Sortable |
| `KanbanCard` | `trashed` | Queryable |
| `MindMapNode` | `board` | Queryable |
| `MindMapNode` | `parent` | Queryable |
| `MindMapNode` | `rank` | Sortable |
| `MindMapNode` | `trashed` | Queryable |
| `MindMapConnection` | `board` | Queryable |
| `MindMapConnection` | `fromNode` | Queryable |
| `MindMapConnection` | `toNode` | Queryable |
| `MindMapConnection` | `trashed` | Queryable |
| `Statement` | `account` | Queryable |
| `Statement` | `period` | Queryable, sortable |
| `Folder` | `name` | Queryable |
| `Folder` | `kind` | Queryable |
| `Folder` | `order` | Sortable |
| `HostToken` | `host` | Queryable |
| `HostToken` | `origin` | Queryable |
| `HostToken` | `modified` | Sortable |
| `ClipboardItem` | `at` | Sortable |
| `ClipboardItem` | `removed` | Queryable |
| `DearShare` | `expires` | Queryable, sortable |
| `DearTopTenChallenge` | `expires` | Queryable, sortable |
| `DearTopTenResponse` | `challenge` | Queryable |
| `DearTopTenResponse` | `created` | Sortable |

## Leave as they are

The markdown `body` remains the note. `DearShare` remains the public one-time copy. A security-scoped bookmark stays on the Mac that the user approved. The Gmail refresh token stays on the bill service.
