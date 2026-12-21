# Competitive analysis

December 2026. This compares Dear with the ten apps closest to it: a native Apple, markdown-first notes app. It replaces the older Bear-only analysis. Claims about other apps come from the sources at the end; the Dear column comes from the code.

## Why these ten
Five are native Apple apps (Bear, Apple Notes, Craft, NotePlan, Drafts). Three keep notes as plain markdown files, as Dear does (Obsidian, iA Writer, NotePlan). Three are apps people commonly switch to or from (UpNote, Notion, Evernote). Left out: Ulysses (writing only), Standard Notes and Notesnook (encryption niche), Logseq (stalled), Joplin, Capacities, Anytype, Reflect, Simplenote, Agenda.

## The ten apps

| App | Platforms | Price (Dec 2026) | Storage | Recent changes | Known for |
|---|---|---|---|---|---|
| Bear | Mac, iOS, web (Nov 2026) | Free; Pro $3.99/mo or $39.99/yr | Database, CloudKit sync | LaTeX (2.5), CLI, MCP server and Claude connector (2.8), Workspaces (2.9), Mermaid, Siri AI, Bear 3.0, Bear Web | Nested tags, polished hybrid editor, locked notes, OCR |
| Apple Notes | All Apple devices, iCloud.com | Free | Apple database | Audio transcripts, Math Notes, markdown import/export one note at a time (26), Siri AI and markdown copy (27) | Free, built in, collaboration |
| Obsidian | Mac, Windows, Linux, iOS, Android | Free; Sync $4/mo, Publish $8/mo | Local markdown folder | CLI (1.12), Bases with kanban (1.14), mobile capture and widgets, native mobile UI (1.16) | Plugins, graph, wiki links, local files |
| Craft | Mac, iOS, Windows, web, Android | Free; Plus $4.80/mo yearly | Cloud database, some local folders | Kanban, Mermaid, MCP v2, Shortcuts rebuild, AI with your own key or on-device | Beautiful documents, whiteboards, tasks |
| NotePlan | Mac, iOS, web | About $8.33/mo yearly | Markdown files in iCloud | MCP server, plugins, Memo AI voice notes, Reminders sync, Siri AI, web clipper | Daily notes linked to a calendar |
| Drafts | Mac, iOS, Watch | Free; Pro $19.99/yr | CloudKit | On-device AI, 50+ Shortcuts actions, MCP and CLI, AI console | Capture first, then run actions |
| iA Writer | Mac, iOS, Windows, Android | One-time per platform | Markdown files, any folder | iA Writer 8, Authorship (typed vs pasted vs AI) | Focused writing |
| UpNote | All platforms | Free to 50 notes; $1.99/mo or $39.99 lifetime | Own cloud | Steady small updates | Cheap, simple, Bear-like |
| Notion | Web, desktop, mobile | Free, Plus $10, Business $20 per seat | Cloud database (offline since 2025) | AI agents (3.0), AI on mobile (3.2), Mail shut down | Databases, team wiki |
| Evernote | All platforms | Free to 50 notes, $99 to $249.99/yr | Cloud database | AI assistant and semantic search (v11), 2026 price restructuring | Web clipper, OCR, long history |

## Feature matrix
✓ yes, ◐ partial, ✗ no. A few cells for other apps (OCR, Spotlight, split view, handwriting) are best effort.

| Feature | Dear | Bear | Apple Notes | Obsidian | Craft | NotePlan | Drafts | iA Writer | UpNote | Notion | Evernote |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Wiki links and backlinks | ✗ | ✓ | ◐ | ✓ | ✓ | ✓ | ◐ | ◐ | ◐ | ✓ | ✓ |
| Graph view | ✗ | ✗ | ✗ | ✓ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ |
| Live-styled markdown | ◐ | ✓ | ◐ | ✓ | ✓ | ✓ | ◐ | ◐ | ✓ | ✓ | ◐ |
| Tables | ◐ | ✓ | ✓ | ✓ | ✓ | ✓ | ◐ | ◐ | ✓ | ✓ | ✓ |
| Math (LaTeX) | ✗ | ✓ | ◐ | ✓ | ✓ | ✗ | ◐ | ✓ | ✗ | ✓ | ✗ |
| Mermaid diagrams | ✗ | ✓ | ✗ | ✓ | ✓ | ◐ | ✗ | ✗ | ✗ | ✓ | ✗ |
| Code highlighting by language | ◐ | ✓ | ✗ | ✓ | ✓ | ✓ | ◐ | ◐ | ✓ | ✓ | ◐ |
| Attachments, images, PDF | ◐ | ✓ | ✓ | ✓ | ✓ | ✓ | ✗ | ◐ | ✓ | ✓ | ✓ |
| OCR in images | ✗ | ✓ | ✓ | ✗ | ✗ | ✗ | ◐ | ✗ | ✗ | ✗ | ✓ |
| Handwriting, Pencil | ✗ | ◐ | ✓ | ◐ | ◐ | ✗ | ✗ | ✗ | ✗ | ✗ | ◐ |
| Audio and transcripts | ✗ | ✗ | ✓ | ◐ | ✗ | ◐ | ◐ | ✗ | ✗ | ✓ | ✓ |
| Web clipper | ✗ | ✓ | ◐ | ✓ | ◐ | ✓ | ◐ | ✗ | ✓ | ✓ | ✓ |
| Templates | ✗ | ✗ | ✗ | ✓ | ✓ | ✓ | ✓ | ◐ | ✓ | ✓ | ✓ |
| Daily notes | ✗ | ✗ | ✗ | ✓ | ✓ | ✓ | ◐ | ✗ | ✗ | ◐ | ✗ |
| Tasks with due dates, reminders | ◐ | ◐ | ◐ | ◐ | ✓ | ✓ | ◐ | ✗ | ◐ | ✓ | ✓ |
| Calendar | ✗ | ✗ | ✗ | ◐ | ✓ | ✓ | ✗ | ✗ | ✗ | ✓ | ✓ |
| Databases, properties | ✗ | ✗ | ✗ | ✓ | ✓ | ✓ | ✗ | ✗ | ✗ | ✓ | ✗ |
| Kanban, canvas, whiteboard | ✗ | ✗ | ✗ | ✓ | ✓ | ✓ | ✗ | ✗ | ✗ | ✓ | ✗ |
| Version history | ✗ | ✗ | ✗ | ✓ | ✓ | ◐ | ✓ | ◐ | ✓ | ✓ | ✓ |
| Publishing, share links | ✗ | ✗ | ◐ | ✓ | ✓ | ✓ | ◐ | ◐ | ✓ | ✓ | ✓ |
| Real-time collaboration | ✗ | ✗ | ✓ | ✗ | ✓ | ◐ | ✗ | ✗ | ✗ | ✓ | ✓ |
| End-to-end encryption | ✗ | ◐ | ◐ | ✓ | ✗ | ◐ | ◐ | ◐ | ✗ | ✗ | ✗ |
| Note locking | ✗ | ✓ | ✓ | ✗ | ◐ | ✗ | ✗ | ✗ | ✓ | ✗ | ◐ |
| Plugins, API | ◐ | ◐ | ◐ | ✓ | ◐ | ✓ | ✓ | ✗ | ✗ | ✓ | ◐ |
| MCP server, CLI | ✗ | ✓ | ✗ | ◐ | ✓ | ✓ | ✓ | ✗ | ✗ | ✓ | ✗ |
| Built-in AI | ◐ | ◐ | ✓ | ✗ | ✓ | ✓ | ✓ | ✗ | ✗ | ✓ | ✓ |
| Semantic search | ✗ | ✗ | ◐ | ✗ | ◐ | ✗ | ✗ | ✗ | ✗ | ✓ | ✓ |
| Shortcuts, App Intents | ✗ | ✓ | ✓ | ◐ | ✓ | ✓ | ✓ | ✓ | ◐ | ◐ | ◐ |
| Widgets | ✗ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✗ | ◐ | ✓ | ✓ |
| Share extension | ✗ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| Quick capture, menu bar | ✗ | ◐ | ✓ | ✓ | ✓ | ✓ | ✓ | ✗ | ◐ | ◐ | ✓ |
| Spotlight | ✗ | ✓ | ✓ | ◐ | ✓ | ◐ | ✓ | ✓ | ◐ | ✗ | ◐ |
| Export (PDF, HTML, DOCX, MD) | ◐ | ✓ | ◐ | ◐ | ✓ | ◐ | ✓ | ✓ | ✓ | ✓ | ◐ |
| Import from other apps | ◐ | ✓ | ◐ | ✓ | ✓ | ✓ | ◐ | ◐ | ✓ | ✓ | ◐ |
| Multiple windows, tabs | ✗ | ◐ | ◐ | ✓ | ✓ | ◐ | ✓ | ✓ | ◐ | ✓ | ✓ |
| Focus, typewriter mode | ✗ | ✓ | ✗ | ◐ | ◐ | ◐ | ✓ | ✓ | ✓ | ✗ | ✗ |
| Word count | ✓ | ✓ | ✗ | ✓ | ◐ | ◐ | ✓ | ✓ | ✓ | ◐ | ◐ |
| Themes | ✓ | ✓ | ✗ | ✓ | ✓ | ✓ | ✓ | ◐ | ✓ | ✗ | ✗ |
| Web app | ✗ | ✓ | ✓ | ✗ | ✓ | ✓ | ◐ | ✗ | ✗ | ✓ | ✓ |

Dear notes: live styling is Bear-like but tasks and links aren't clickable yet; tables have an insert button but aren't aligned; attachments come only from import and sync; the Todo list has no dates; integrations (GitHub, GitLab, Dev, Songs) are the closest thing to an API; AI is on-device and used only by the Vault; import covers Bear backups and markdown folders.

## Table stakes
Scored across the ten competitors (✓ = 1, ◐ = 0.5). Dear's status in brackets.

| Rank | Feature | Score | Dear |
|---|---|---|---|
| 1 | Share extension | 10 | missing |
| 2 | Tables | 9 | partial |
| 3 | Attachments, images, PDF | 8.5 | partial |
| 3 | Widgets | 8.5 | missing |
| 5 | Shortcuts, App Intents | 8 | missing |
| 5 | Wiki links and backlinks | 8 | missing |
| 5 | Live-styled markdown | 8 | partial |
| 5 | Import from other apps | 8 | partial |
| 5 | Export | 8 | partial (no DOCX) |
| 5 | Multiple windows, tabs | 8 | missing |
| 11 | Code highlighting | 7.5 | partial |
| 11 | Templates | 7.5 | missing |
| 11 | Quick capture | 7.5 | missing |
| 11 | Web clipper | 7.5 | missing |
| 11 | Publishing, share links | 7.5 | missing |

Just below: version history, word count and Spotlight (7); built-in AI, MCP server or CLI, web app, themes and tasks with due dates (6.5).

The 2025-2026 trend: Bear, NotePlan, Craft, Drafts and Notion shipped MCP servers or CLIs; Bear, NotePlan, Drafts and Apple Notes added Siri AI and App Intents for iOS 27; Craft and Drafts adopted Apple's on-device models; Bear, Craft and Obsidian added Mermaid; Obsidian, Craft and NotePlan added kanban.

## What users complain about
- **Obsidian:** slow iOS app with large vaults (5 to 10 s launches, 40k-note vaults "almost unusable"); free iCloud sync stalls; data-loss threads even on paid Sync; plugin supply-chain risk (a malicious plugin delivered a remote access trojan; automated plugin review started May 2026).
- **Bear:** top requests are workspaces, revision history, YAML front matter, a calendar view and a command palette; no nested folders; Apple only. Bear closed several gaps in 2026 (workspaces, Mermaid, web), and its export is praised.
- **Evernote:** July 2026 tiers (Starter $99/yr with reported limits of 1 GB, 1,000 notes and 20 notebooks; Advanced $249.99/yr) drew "doubling my price to keep what I already have". Usage-limit triggers reportedly drove 51% of 2025 paid conversions.
- **Notion:** offline arrived only in August 2025 and must be enabled per page per device; AI moved to the Business plan in May 2025.
- **Apple Notes:** still no raw markdown editing, markdown features mostly Mac-only, data in a SQLite database.
- **Logseq:** the file version has stalled and the database version is beta with "data loss possible".
- **Craft, UpNote:** Craft's free limits and metered AI sessions; UpNote has no end-to-end encryption and stores notes on Firebase.

## Pricing
| App | Price |
|---|---|
| Apple Notes | Free |
| Obsidian | Free app; Sync $4/mo yearly; Commercial $50/yr |
| Bear Pro | $3.99/mo or $39.99/yr (earlier subscribers keep $2.99 / $29.99) |
| Craft | Plus $4.80/mo yearly; AI metered |
| Notion | AI needs Business, about $20 per member per month |
| Evernote | $99 to $249.99/yr |
| UpNote | $39.99 lifetime |

Subscription fatigue is loud but anecdotal; no rigorous survey for notes apps was found. Dear has almost no cost per user: sync uses the user's own iCloud and AI can run on-device. That makes a free core plus a one-time Pro license sustainable where Evernote and Notion can't offer it.

## Where Dear is already different
- **Vault.** Automatic detection of passwords, API keys, card numbers and account numbers in notes, shown behind Touch ID with timed reveal and a self-clearing clipboard. No mainstream competitor does this; Obsidian has only a placeholder plugin. Security writers warn that infostealers target unencrypted note databases.
- **Notes tied to code.** GitHub and GitLab repositories and local `~/dev` folders become notes with launch buttons. Only niche Git-sync apps (NotesHub, GitJournal, Notebranch) come close, and none do this.
- **Self-cleaning library.** Empty-note cleanup and archiving of notes not read in a set time. The "note graveyard" is a common complaint; no mainstream app automates it. It must stay reversible, since some users reject deletion.
- **Plain files with native polish and free sync.** Markdown files on disk, synced through the user's iCloud with no account and no subscription for sync.
- **Two-way sync with a band's setlist app.** A niche extra, not a headline.

## Openings worth taking
- **Secret-aware agent access.** MCP access to notes is now table stakes (Bear, Obsidian CLI, Notion, Craft, NotePlan, Drafts), so Dear needs it, but an MCP server that redacts Vault-detected secrets before an agent reads a note answers "should I let an AI read my notes?". No one was found doing this.
- **Version history over plain files.** Bear's second most requested feature.
- **On-device AI over notes.** Shipping examples are thin. Apple's 2026 terms give Small Business Program apps its Private Cloud Compute model at no API cost; whether that applies to a Mac app sold outside the App Store is unverified.
- **Siri app skills.** App Intents for the new Siri reach users in spring 2027; shipping early is a short window.
- **Avoid:** AI meeting notes (a crowded commodity) and leading with "native Mac markdown app" alone (crowded with indie apps).

## Positioning
**"The notes app for people who build things."** Lead with notes tied to code and projects, back it with privacy by construction (no account, no server, plain files, on-device AI, the Vault), and make the self-cleaning library the delight. Sell it as free core plus one-time Pro, with no AI meter.

## Sources
- Bear: https://blog.bear.app/2026/11/bear-web-is-almost-here-and-bear-pro-is-getting-a-new-price/, https://blog.bear.app/, https://blog.bear.app/2025/08/bear-now-supports-math-formulas/, https://community.bear.app/c/feedback/feature-request/15, https://www.g2.com/products/bear/reviews
- Apple Notes: https://www.macrumors.com/guide/ios-18-notes-app, https://appleinsider.com/inside/ios-26/tips/how-to-import-and-export-markdown-with-apple-notes-in-ios-26, https://macrumors.com/2026/06/17/ios-27-apple-notes-app-new-features, https://9to5mac.com/2026/06/10/heres-everything-new-for-apple-notes-in-ios-27/, https://sixcolors.com/post/2026/10/why-notes-will-never-let-us-edit-markdown/, https://news.ycombinator.com/item?id=44183923
- Obsidian: https://obsidian.md/pricing, https://obsidian.md/changelog/, https://forum.obsidian.md/t/performance-issues-on-iphone-14-pro-with-large-vault-40-000-notes-using-obsidian-sync/98759, https://forum.obsidian.md/t/icloud-sync-only-goes-one-way/51570, https://forum.obsidian.md/t/obsidian-sync-on-iphone-overwrites-newer-data-causing-data-loss/85214, https://alternativeto.net/news/2026/5/obsidian-launches-community-hub-with-automated-plugin-reviews-and-enhanced-safety/
- Craft: https://www.craft.do/pricing, https://www.craft.do/blog/category/whats-new
- NotePlan: https://noteplan.co/changelog
- Drafts: https://docs.getdrafts.com/changelog
- iA Writer: https://ia.net/writer
- UpNote: https://getupnote.com/, https://makerstack.co/reviews/upnote-review/
- Notion: https://www.notion.com/pricing, https://www.notion.com/releases/2026-01-20, https://techcrunch.com/2025/08/20/finally-notion-now-works-without-an-internet-connection/
- Evernote: https://talk.tidbits.com/t/evernote-2026-price-tiers-floored-me/33792, https://gigazine.net/news/20261103-evernote-pricing-experiments/, https://www.engadget.com/evernotes-biggest-update-since-2020-goes-all-in-on-ai-180000340.html
- Logseq: https://discuss.logseq.com/t/the-endless-wait-for-logseq-db/33283
- Market: https://www.totaldefense.com/security-blog/why-your-notes-app-is-not-a-safe-for-private-information/, https://chatforest.com/reviews/note-taking-knowledge-management-mcp-servers/, https://techcrunch.com/2026/03/25/granola-raises-125m-hits-1-5b-valuation-as-it-expands-from-meeting-notetaker-to-enterprise-ai-app/, https://developer.apple.com/wwdc26/guides/ios/, https://9to5mac.com/2026/11/03/developers-can-now-create-advanced-app-skills-for-siri-ai
