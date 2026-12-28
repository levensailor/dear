# Competitive analysis

December 2026, last checked against competitor changelogs on December 28, 2026. This compares Dear with the ten apps closest to it: a native Apple, markdown-first notes app. It replaces the older Bear-only analysis. Claims about other apps come from the sources at the end; the Dear column comes from the code on `main`.

## Why these ten
Five are native Apple apps (Bear, Apple Notes, Craft, NotePlan, Drafts). Three keep notes as plain markdown files, as Dear does (Obsidian, iA Writer, NotePlan). Three are apps people commonly switch to or from (UpNote, Notion, Evernote). These ten apps are the competitor registry for each changelog review. Left out: Ulysses (writing only), Standard Notes and Notesnook (encryption niche), Logseq (stalled), Joplin, Capacities, Anytype, Reflect, Simplenote, Agenda.

## The ten apps

| App | Platforms | Price (Dec 2026) | Storage | Recent changes | Known for |
|---|---|---|---|---|---|
| Bear | Mac, iOS, web (Nov 2026) | Free; Pro $3.99/mo or $39.99/yr | Database, CloudKit sync | LaTeX (2.5), CLI, MCP server and Claude connector (2.8), Workspaces (2.9), Mermaid, Siri AI (2.10.1), typewriter mode (3.0.3), Bear Web (Nov 24), selection stats and PDF export with a table of contents (3.0.8, Dec 22) | Nested tags, polished hybrid editor, locked notes, OCR |
| Apple Notes | All Apple devices, iCloud.com | Free | Apple database | Audio transcripts, Math Notes, markdown import/export one note at a time (26), Siri AI and Copy/Paste as Markdown on the Mac only (27); iOS 27.3 (Dec 14) expanded Siri AI editing and organization inside Notes; no Notes changes reported in iOS 27.4 beta 1 | Free, built in, collaboration |
| Obsidian | Mac, Windows, Linux, iOS, Android | Free; Sync $4/mo, Publish $8/mo | Local markdown folder | CLI (1.12), Bases with kanban and opening single markdown files (1.14); 1.16.2 public (Dec 22): native mobile UI, scanning and drawing, voice capture widgets, default templates, tag rename; Dec 26 survey announced collaboration for 2027 | Plugins, graph, wiki links, local files |
| Craft | Mac, iOS, Windows, web, Android | Free; Plus $8/mo or $6/mo billed yearly | Cloud database, some local folders | Kanban, Mermaid, Shortcuts rebuild, AI with your own key or on-device; 3.7.4 (Dec 14): MCP v3 (partial edits, estimated 46.6% less agent usage), rewritten iOS share sheet, Mac Quick Entry with attachments, Space Guests; OCR including handwriting announced for early 2027 | Beautiful documents, whiteboards, tasks |
| NotePlan | Mac, iOS, web | About $8.33/mo yearly | Markdown files in iCloud | Two-way Apple Reminders sync (3.21.2), Siri AI (3.21.3), built-in MCP server and Mac share extension (3.22), Mac widgets, Safari web clipper and pinned notes (3.22.1, Dec 2), Memo AI voice notes | Daily notes linked to a calendar |
| Drafts | Mac, iOS, Watch | Free; Pro $19.99/yr | CloudKit | On-device AI, 50+ Shortcuts actions; 56.0 builds MCP and CLI into the app (writes need Pro), rebuilds Spotlight on OS 27 app entities for Siri, and lets the chat console use local model servers (Ollama, LM Studio); 56.0.2 adds Apex Markdown and RTF export; iOS 56.0.3 (Dec 24) fixes background email | Capture first, then run actions |
| iA Writer | Mac, iOS, Windows; Android returning, Linux beta | One-time per platform | Markdown files, any folder | iA Writer 8, Authorship (typed vs pasted vs AI); 8.3 (Dec 12) adds offline Style Check and rebuilt syntax highlighting in 20 languages; rebuilt Android app and Linux beta announced Dec 15–16 | Focused writing |
| UpNote | All platforms | Free to 50 notes; $1.99/mo or $39.99 lifetime | Own cloud | Steady small updates; iOS 9.22.11 (Oct 23) optimized for iPhone Duo; desktop 9.22.9 (Oct 26) fixes | Cheap, simple, Bear-like |
| Notion | Web, desktop, mobile | Free, Plus $10, Business $20 per seat | Cloud database (offline since 2025) | AI agents (3.0), Mail shut down, a skills library that downloads as `SKILL.md` for Claude Code, Codex and Cursor (3.7), Skills API and MCP overhaul (3.8), Notion Notetaker (Dec 1), MCP file reads (Dec 15), Custom Blocks beta (Dec 16) | Databases, team wiki |
| Evernote | All platforms | Free to 50 notes, $99 to $249.99/yr | Cloud database | AI assistant and semantic search (v11), 2026 price restructuring, inline video (Dec 3), searchable note menu (Dec 9); 11.48.3 (Dec 22–24) adds AI task assignment, recurring date ranges, bulk duplication, and undo for tag removal | Web clipper, OCR, long history |

## Feature matrix
✓ yes, ◐ partial, ✗ no. A few cells for other apps (OCR, Spotlight, split view, handwriting) are best effort.

| Feature | Dear | Bear | Apple Notes | Obsidian | Craft | NotePlan | Drafts | iA Writer | UpNote | Notion | Evernote |
|---|---|---|---|---|---|---|---|---|---|---|---|
| Wiki links and backlinks | ✓ | ✓ | ◐ | ✓ | ✓ | ✓ | ◐ | ◐ | ◐ | ✓ | ✓ |
| Graph view | ✗ | ✗ | ✗ | ✓ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ | ✗ |
| Live-styled markdown | ◐ | ✓ | ◐ | ✓ | ✓ | ✓ | ◐ | ◐ | ✓ | ✓ | ◐ |
| Tables | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ◐ | ◐ | ✓ | ✓ | ✓ |
| Math (LaTeX) | ✓ | ✓ | ◐ | ✓ | ✓ | ✗ | ◐ | ✓ | ✗ | ✓ | ✗ |
| Mermaid diagrams | ✓ | ✓ | ✗ | ✓ | ✓ | ◐ | ✗ | ✗ | ✗ | ✓ | ✗ |
| Code highlighting by language | ✓ | ✓ | ✗ | ✓ | ✓ | ✓ | ◐ | ◐ | ✓ | ✓ | ◐ |
| Attachments, images, PDF | ◐ | ✓ | ✓ | ✓ | ✓ | ✓ | ✗ | ◐ | ✓ | ✓ | ✓ |
| OCR in images | ✗ | ✓ | ✓ | ✗ | ✗ | ✗ | ◐ | ✗ | ✗ | ✗ | ✓ |
| Handwriting, Pencil | ✗ | ◐ | ✓ | ◐ | ◐ | ✗ | ✗ | ✗ | ✗ | ✗ | ◐ |
| Audio and transcripts | ◐ | ✗ | ✓ | ◐ | ✗ | ◐ | ◐ | ✗ | ✗ | ✓ | ✓ |
| Web clipper | ✗ | ✓ | ◐ | ✓ | ◐ | ✓ | ◐ | ✗ | ✓ | ✓ | ✓ |
| Templates | ◐ | ✗ | ✗ | ✓ | ✓ | ✓ | ✓ | ◐ | ✓ | ✓ | ✓ |
| Daily notes | ✗ | ✗ | ✗ | ✓ | ✓ | ✓ | ◐ | ✗ | ✗ | ◐ | ✗ |
| Tasks with due dates, reminders | ◐ | ◐ | ◐ | ◐ | ✓ | ✓ | ◐ | ✗ | ◐ | ✓ | ✓ |
| Calendar | ◐ | ✗ | ✗ | ◐ | ✓ | ✓ | ✗ | ✗ | ✗ | ✓ | ✓ |
| Databases, properties | ◐ | ✗ | ✗ | ✓ | ✓ | ✓ | ✗ | ✗ | ✗ | ✓ | ✗ |
| Kanban, canvas, whiteboard | ✓ | ✗ | ✗ | ✓ | ✓ | ✓ | ✗ | ✗ | ✗ | ✓ | ✗ |
| Version history | ✓ | ✗ | ✗ | ✓ | ✓ | ◐ | ✓ | ◐ | ✓ | ✓ | ✓ |
| Publishing, share links | ◐ | ✗ | ◐ | ✓ | ✓ | ✓ | ◐ | ◐ | ✓ | ✓ | ✓ |
| Real-time collaboration | ✗ | ✗ | ✓ | ✗ | ✓ | ◐ | ✗ | ✗ | ✗ | ✓ | ✓ |
| End-to-end encryption | ✗ | ◐ | ◐ | ✓ | ✗ | ◐ | ◐ | ◐ | ✗ | ✗ | ✗ |
| Note locking | ✗ | ✓ | ✓ | ✗ | ◐ | ✗ | ✗ | ✗ | ✓ | ✗ | ◐ |
| Plugins, API | ◐ | ◐ | ◐ | ✓ | ◐ | ✓ | ✓ | ✗ | ✗ | ✓ | ◐ |
| MCP server, CLI | ◐ | ✓ | ✗ | ◐ | ✓ | ✓ | ✓ | ✗ | ✗ | ✓ | ◐ |
| Built-in AI | ◐ | ◐ | ✓ | ✗ | ✓ | ✓ | ✓ | ✗ | ✗ | ✓ | ✓ |
| Semantic search | ✓ | ✗ | ◐ | ✗ | ◐ | ✗ | ✗ | ✗ | ✗ | ✓ | ✓ |
| Shortcuts, App Intents | ✓ | ✓ | ✓ | ◐ | ✓ | ✓ | ✓ | ✓ | ◐ | ◐ | ◐ |
| Widgets | ◐ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✗ | ◐ | ✓ | ✓ |
| Share extension | ✗ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ | ✓ |
| Quick capture, menu bar | ◐ | ◐ | ✓ | ✓ | ✓ | ✓ | ✓ | ✗ | ◐ | ◐ | ✓ |
| Spotlight | ◐ | ✓ | ✓ | ◐ | ✓ | ◐ | ✓ | ✓ | ◐ | ✗ | ◐ |
| Export (PDF, HTML, DOCX, MD) | ◐ | ✓ | ◐ | ◐ | ✓ | ◐ | ✓ | ✓ | ✓ | ✓ | ◐ |
| Import from other apps | ✓ | ✓ | ◐ | ✓ | ✓ | ✓ | ◐ | ◐ | ✓ | ✓ | ◐ |
| Multiple windows, tabs | ✗ | ◐ | ◐ | ✓ | ✓ | ◐ | ✓ | ✓ | ◐ | ✓ | ✓ |
| Focus, typewriter mode | ✗ | ✓ | ✗ | ◐ | ◐ | ◐ | ✓ | ✓ | ✓ | ✗ | ✗ |
| Word count | ✓ | ✓ | ✗ | ✓ | ◐ | ◐ | ✓ | ✓ | ✓ | ◐ | ◐ |
| Themes | ✓ | ✓ | ✗ | ✓ | ✓ | ✓ | ✓ | ◐ | ✓ | ✗ | ✗ |
| Web app | ✓ | ✓ | ✓ | ✗ | ✓ | ✓ | ◐ | ✗ | ✗ | ✓ | ✓ |

Dear notes: wiki links with backlinks, aligned tables, YAML frontmatter, version history, Kanban boards, Mind Map, and the web app are shipped. Rendered notes show LaTeX math and Mermaid diagrams, and code blocks have language highlighting. Pictures and files can be pasted or dropped into a note. Quick Capture on the iPhone Lock Screen, Control Center and Action button, and Control-Cmd-N on the Mac, work with App Intents; Quick Capture on Mac and iPhone also records voice, transcribes it on the device and deletes the audio. Spotlight indexes note titles and folders only. The dedicated share extension is still planned.

The built-in Mac MCP server reads notes, serves skills and allows opt-in partial edits; it hides Vault-detected secrets and rejects stale edits. Dear has no CLI, and the MCP server does not return attachment contents. Semantic search, related notes and duplicate hints are opt-in and run on each device; the web editor also has offline grammar checking. The Calendar integration on Mac and iPhone shows today's and tomorrow's events and creates meeting notes titled after calendar events. Prompts with `{{variables}}` are the closest thing to templates and can be used for Calendar meeting notes. The Todo list has no dates. Mac and iPhone support `dear://v1` links. Share links are one-time `DearShare` links; WordPress on the Mac publishes draft posts. Export covers Markdown, HTML and PDF, without DOCX. Import covers Bear backups, Markdown folders and ZIP files, Obsidian, Notion, Evernote ENEX and Apple Notes (Markdown and HTML). Raindrop and Readwise save bookmarks and highlights; Dear has no dedicated web clipper since the Chrome Bookmarks extension was retired. On December 27, Dear replaced its named theme picker and custom palette editor with ten design systems on Mac, iPhone and web, each with its own editor settings, plus a synced accent color. Dear also imports Mem's Markdown ZIP exports and has a migration page for Mem users before that service closes on January 15, 2027. On December 28, 2026, all matrix values were reviewed and remain as shown.

## Table stakes
Scored across the ten competitors (✓ = 1, ◐ = 0.5). Dear's status in brackets.

| Rank | Feature | Score | Dear |
|---|---|---|---|
| 1 | Share extension | 10 | missing (Capture Note works from the share sheet through Shortcuts) |
| 2 | Tables | 9 | shipped |
| 3 | Attachments, images, PDF | 8.5 | partial |
| 3 | Widgets | 8.5 | partial (iPhone Lock Screen and Control Center capture) |
| 5 | Shortcuts, App Intents | 8 | shipped |
| 5 | Wiki links and backlinks | 8 | shipped |
| 5 | Live-styled markdown | 8 | partial |
| 5 | Import from other apps | 8 | shipped |
| 5 | Export | 8 | partial (no DOCX) |
| 5 | Multiple windows, tabs | 8 | missing |
| 11 | Code highlighting | 7.5 | shipped |
| 11 | Templates | 7.5 | partial (Prompts) |
| 11 | Quick capture | 7.5 | shipped (no Mac menu bar yet) |
| 11 | Web clipper | 7.5 | missing (Raindrop and Readwise save links and highlights) |
| 11 | Publishing, share links | 7.5 | partial (one-time links; WordPress drafts on Mac) |

Just below: version history (shipped), word count (shipped), Spotlight (partial: titles and folders) and MCP server (shipped on the Mac, no CLI) (7); built-in AI (partial), web app (shipped), themes and tasks with due dates (6.5).

The 2025-2026 trend: Bear, NotePlan, Craft, Drafts and Notion shipped MCP servers or CLIs; Bear, NotePlan, Drafts and Apple Notes added Siri AI and App Intents for iOS 27; Craft and Drafts adopted Apple's on-device models; Bear, Craft and Obsidian added Mermaid; Obsidian, Craft and NotePlan added kanban. In the fourth quarter of 2026 the trend moved from "has an MCP server" to "MCP and CLI built into the app" (Drafts 56, NotePlan 3.22) with cheaper partial edits (Craft MCP v3), and from "has a share extension" to capture that never opens the app (Obsidian Lock Screen and Control Center capture, Craft Quick Entry, NotePlan Mac share extension and widgets).

## Changelog watch
Each entry is a material change seen in a competitor's changelog, what it means for Dear, and the call: ignore, monitor, match, differentiate, integrate or investigate.

### December 28, 2026
All sources below were observed on December 28, 2026, for Dear. The review covers the ten registered competitors since the December 27 review on LEVE-507. None of the official sources checked shows a newly introduced or removed feature after that review.

| Change | Source date | Dear today | Call |
|---|---|---|---|
| Obsidian ecosystem: the third-party [cyanheads/obsidian-mcp-server 3.11.0](https://github.com/cyanheads/obsidian-mcp-server/releases/tag/v3.11.0) lets agents move or rename notes while updating links, return backlinks, rename or delete sections, and rename frontmatter properties. It also serializes parallel edits and refuses to edit PDFs and images as text. This is a community tool, not an Obsidian release, and was published shortly before the previous review but was not recorded then. Verified from the release notes. Confidence: high for the release, low for adoption. | Dec 27 (UTC) | Mac MCP server searches, lists, reads and creates notes, appends text, replaces sections and replaces exact passages. It redacts detected secrets and rejects stale edits; it has no move, rename or backlink tool. | **MONITOR.** Consider adding backlink reads and link-preserving moves to the later developer tools work, keeping them opt-in and reversible. |
| Craft [3.7.4](https://www.craft.do/whats-new) says it was Craft's last release of 2026. Craft plans to keep improving existing features in 2027 and to work on search and tags, with text recognition for images and PDFs previewed for its first 2027 release. Previously recorded release; the search and tag plans were not previously noted here. Confidence: high. | Dec 14 | On-device semantic search and nested tags; global tag rename was prioritized on LEVE-388. | **MONITOR.** Keep the existing global tag rename priority. |

No removal of a major competitor feature was found. The third-party Obsidian MCP release restricts some unsafe writes, such as overwriting a file whose name differs only by letter case.

Emerging expectations (inferred): agents are increasingly expected to organize a library, including moving notes and preserving links, in addition to reading and editing text. The community Obsidian release is one early signal. The expectations recorded on December 27 still apply: hands-free voice editing, voice capture outside the app, agent access to attachments with privacy controls, and library-wide tag management.

Positioning: keep "the notes app for people who build things." Dear's notes tied to code and projects, free iCloud sync, version history and secret redaction remain the basis for that position. The order approved on LEVE-602 starts with an import preview before Mem closes, followed by the share extension, TestFlight, the voice capture widget and global tag rename. MCP attachment reads remain dependent on security-reviewed restricted agent access.

#### Coverage on December 28, 2026
| Competitor | Latest item checked |
|---|---|
| Bear | [iOS App Store](https://apps.apple.com/us/app/bear-markdown-notes-journal/id1016366447) and Mac App Store, 3.0.8, Dec 21; [blog](https://blog.bear.app/), Dec 17 |
| Apple Notes | [Apple releases](https://developer.apple.com/news/releases/), Dec 22; [iOS 27 updates](https://support.apple.com/en-us/149076), iOS 27.3.1 security fixes |
| Obsidian | [Changelog](https://obsidian.md/changelog/), 1.16.2, Dec 22; [blog](https://obsidian.md/blog/), Dec 26 |
| Craft | [What's new](https://www.craft.do/whats-new) and [App Store](https://apps.apple.com/us/app/id1487937127), 3.7.4, Dec 14 |
| NotePlan | [Changelog](https://noteplan.co/changelog), 3.22.1, Dec 2 |
| Drafts | [iOS App Store](https://apps.apple.com/us/app/drafts/id1236254471), 56.0.3, Dec 24; Mac 56.0.2, Dec 19; [changelog](https://docs.getdrafts.com/changelog/) |
| iA Writer | [Version history](https://ia.net/writer/support/help/version-history/apple); App Store iOS 8.3.1, Dec 20, and Mac 8.3.1, Dec 21; [blog](https://ia.net/writer/blog), Dec 21 |
| UpNote | [Desktop release notes](https://help.getupnote.com/resources/release-notes/mac-windows-and-linux-apps), 9.22.9, Oct 26; [iOS](https://apps.apple.com/us/app/upnote-notes-diary-journal/id1389634515), 9.22.11, Oct 23 |
| Notion | [Releases](https://www.notion.com/releases), Dec 16; [developer changelog](https://developers.notion.com/page/changelog), Dec 15; iOS 1.7.361, Dec 17 |
| Evernote | [Release notes](https://evernote.com/release-notes) and [what's new](https://evernote.com/whats-new); 11.48.3, iOS Dec 22 and Mac Dec 24 |

### December 27, 2026
All sources below were observed on December 27, 2026. The review covers changes since the December 25 review on LEVE-388, plus earlier December changes that were missing from this document. No tracked competitor published a new feature release between December 25 and December 27 in the sources checked. The only new announcement in that period was Obsidian's survey.

| Change | Source date | Dear today | Call |
|---|---|---|---|
| Obsidian plans to bring collaboration in 2027. In its [survey](https://obsidian.md/2026/) of 3,785 users, half collaborate or would like to, most often with family or a partner. The survey requires an Obsidian account and leans toward engaged users. Confidence: high for the announcement, medium for its relevance to Dear users. | Dec 26 | One-time share links; WordPress drafts on Mac. Real-time collaboration is not planned. | **MONITOR.** Kanye kept the roadmap order on LEVE-476. Revisit if Obsidian ships collaboration that people use and Dear users ask for ongoing shared notes. |
| Apple Notes: iOS 27.3 lets Siri AI create, edit and delete notes, folders and tags, lock notes, edit checklists, and start recordings or scans ([Apple](https://www.apple.com/newsroom/2026/12/apple-expands-siri-ai-to-be-even-more-helpful-with-27-3-software-updates/), [9to5Mac](https://9to5mac.com/2026/12/15/apple-notes-adds-a-powerful-new-advantage-in-ios-27-3/)). Confidence: high. | Dec 14 | Siri and Shortcuts can capture, append, search and open notes; the Mac MCP server supports partial edits. | **MONITOR.** This gives the free built-in app an advantage in hands-free editing. Keep Siri app skills on the roadmap for spring 2027, when third-party apps are expected to gain similar controls, and route voice edits through the existing version history. |
| Obsidian 1.16.2 public release: native mobile UI, voice capture widgets, scanning and drawing, tag rename and nesting, default templates ([desktop](https://obsidian.md/changelog/2026-12-22-desktop-v1.16.2/), [mobile](https://obsidian.md/changelog/2026-12-22-mobile-v1.16.2/)). Confidence: high. | Dec 22 | Native apps; on-device voice capture inside Quick Capture; no dedicated voice capture widget or library-wide tag rename found. | **MATCH.** Kanye prioritized a voice capture widget and then global tag rename on LEVE-388. Obsidian's native mobile interface narrows Dear's advantage on iPhone polish. |
| Evernote 11.48.3: AI task assignment, recurring task date ranges, bulk duplication, calendar titles for untitled notes, and undo when removing tags ([release notes](https://evernote.com/release-notes), [Mac App Store](https://apps.apple.com/us/app/evernote/id406056744?mt=12)). Confidence: high. | Dec 22–24 | Calendar creates meeting notes named after events; recurring tasks are planned for v0.7. | **IGNORE.** Team task automation is outside Dear's focus. Include undo if Dear adds library-wide tag removal. |
| Notion MCP reads page attachments up to 5 MiB ([developer changelog](https://developers.notion.com/page/changelog)). Earlier, on Dec 4, Notion deprecated `notion-query-multiple-data-sources` in favor of `notion-query-data-sources`; the old tool still works for now. Confidence: high. | Dec 4–15 | Mac MCP server reads and edits note text with secret redaction; no attachment tool. | **INVESTIGATE.** Continue the previously prioritized review of attachment reads, scanning extracted text for secrets before returning it. |
| iA Writer 8.3 adds offline Style Check; iA announced a rebuilt Android app and a Linux beta ([8.3](https://ia.net/writer/support/help/version-history/apple), [Android](https://ia.net/topics/return-of-the-droid), [Linux](https://ia.net/topics/ia-writer-for-linux)). Confidence: high. | Dec 12–16 | Offline grammar checking in the web editor; Mac, iPhone and web clients. | **MONITOR.** Offline writing assistance fits Dear's privacy position, but expanding to Android or Linux would not change its Apple and web focus. |
| Drafts iOS 56.0.3 fixes background email ([App Store](https://apps.apple.com/us/app/drafts/id1236254471)). Confidence: high. | Dec 24 | Not applicable. | **IGNORE.** Bug fix only. |
| Craft Plus is listed at $8/month or $6/month billed yearly ([pricing](https://www.craft.do/pricing)), compared with $4.80/month yearly recorded here previously. No announcement dating this price change was found. Confidence: high for the current listing. | Undated | Sync through the user's own iCloud; planned free core plus one-time Pro. | **MONITOR.** The higher listed price supports Dear's free-sync positioning. |

Other removals and restrictions: Evernote 11.48.3 allows tag deletion only from the Tags view and requires macOS 12 or later for desktop. Notion saves unsupported date mentions as plain text and removes empty ones (Dec 15). No tracked competitor removed a major feature in the latest releases checked.

Emerging expectations (inferred from the releases and survey above):
- Voice control is expanding from creating notes to editing and organizing them, as Apple Notes shows.
- Capture on mobile increasingly includes voice and works without opening the app.
- Agents are expected to read attachments as well as note text, while users still want control over privacy. Obsidian reports that two in five respondents use AI with their notes, most AI users prefer local models, and the most common uses are organizing notes, semantic search and extracting information.
- Users expect tags to be manageable across the whole library, including renaming, moving and undoing removal.

Positioning: keep "the notes app for people who build things." Obsidian's survey supports the value of local files, Markdown and privacy. Apple's Siri controls and Obsidian's native mobile interface reduce the advantage of native Apple integration alone, so Dear should emphasize notes connected to code and projects, secret redaction for agents, and free sync.

#### Coverage on December 27, 2026
| Competitor | Latest item checked |
|---|---|
| Bear | [3.0.8](https://apps.apple.com/us/app/bear-markdown-notes-journal/id1016366447), Dec 21 (UTC); [blog](https://blog.bear.app/), Dec 17 |
| Apple Notes | [Apple releases](https://developer.apple.com/news/releases/), Dec 22; [iOS 27 updates](https://support.apple.com/en-us/149076) |
| Obsidian | [Changelog](https://obsidian.md/changelog/), 1.16.2, Dec 22; [blog](https://obsidian.md/blog/), Dec 26 |
| Craft | [What's new](https://www.craft.do/whats-new), 3.7.4, Dec 14 |
| NotePlan | [Changelog](https://noteplan.co/changelog), 3.22.1, Dec 2 |
| Drafts | [iOS App Store](https://apps.apple.com/us/app/drafts/id1236254471), 56.0.3, Dec 24; [changelog](https://docs.getdrafts.com/changelog/) |
| iA Writer | [iOS 8.3.1](https://apps.apple.com/us/app/ia-writer-focused-writing/id775737172), Dec 20; Mac 8.3.1, Dec 21; [blog](https://ia.net/writer/blog), Dec 21 |
| UpNote | [Desktop release notes](https://help.getupnote.com/resources/release-notes/mac-windows-and-linux-apps), 9.22.9, Oct 26; [iOS](https://apps.apple.com/us/app/upnote-notes-diary-journal/id1389634515), 9.22.11, Oct 23 |
| Notion | [Releases](https://www.notion.com/releases), Dec 16; [developer changelog](https://developers.notion.com/page/changelog), Dec 15 |
| Evernote | [What's new](https://evernote.com/whats-new), Dec 23; Mac 11.48.3, Dec 24 |

### December 22, 2026
The entries below record what was known on December 22. Dear has since shipped Quick Capture, a Lock Screen widget, App Intents, the Mac MCP server, Markdown, HTML and PDF export, and skills over MCP; see the current feature matrix and [CHANGELOG.md](../CHANGELOG.md).

| Change | Source date | Dear today | Call |
|---|---|---|---|
| Capture without opening the app: Obsidian Quick Capture on the Lock Screen, Control Center and Shortcuts with Apple Intelligence titles; Craft rewritten iOS share sheet and Mac Quick Entry with attachments; NotePlan Mac share extension, Mac widgets and a Safari clipper | Dec 2 to 21 | No share extension, widgets, App Intents or quick capture | Match. Every Apple-native competitor now has this; it is item 1 of Later in the roadmap and should move up. |
| MCP and CLI built into the app: Drafts 56.0 (writes need Pro), NotePlan 3.22, Craft MCP v3 with partial edits, Notion MCP overhaul with memory sync | Oct 13 to Dec | None for notes (`dear_mcp_bridge` handles bills only) | Differentiate. Ship it built in, with partial edits from day one, and redact Vault-detected secrets before an agent reads a note. Drafts gating writes behind Pro is a pricing model to copy. |
| Notion skills library downloads as `SKILL.md` for Claude Code, Codex and Cursor (3.7); a Skills API syncs skills to GitHub and skills over MCP are coming (3.8) | Sep 15, Oct 13, Oct 19 | Skills integration syncs `~/.agents/skills` as notes on the Mac, iPhone and web | Differentiate. Dear edits the real files two-way with no account; Notion is a team library that you re-download. Monitor skills over MCP. |
| Obsidian Bases kanban (1.14); NotePlan kanban upgrades | Oct 5 | Kanban boards on every client | Ignore. Already matched. |
| Bear 3.0.8 selection stats and PDF export with a table of contents and inline formulas | Dec 22 | Word count shipped; export in review | Monitor. Check that Dear's PDF export adds a table of contents for long notes. |
| Craft OCR for images and PDFs, including handwriting, announced for early 2027; Obsidian 1.16 scanning and drawing | Dec | Apple Vision already names Inspiration photos; no OCR search | Investigate. On-device Vision text recognition for pasted images would make them searchable at little cost. |
| Obsidian default template for new notes and tag rename (1.16.0) | Dec 2 | Prompts only; folder templates planned for v0.7 | Monitor. Folder templates in v0.7 cover it. |
| NotePlan two-way Apple Reminders sync | Aug 6 | House chores and Kanban cards stay inside Dear | Investigate. A House chore due today could appear in Reminders. |
| Drafts chat console on local model servers (Ollama, LM Studio) | 56.0 | On-device Apple models only | Monitor. |
| Notion Notetaker and Custom Blocks beta | Dec 1, Dec 16 | Not applicable | Ignore. AI meeting notes are a crowded commodity, as noted below. |
| Apple Notes: Copy and Paste as Markdown on macOS 27; nothing new for Notes in iOS 26.2 | Oct 26, Dec 14 | Markdown is Dear's native format | Ignore. |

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
| Obsidian | Free app, including for work ([Commercial license optional](https://obsidian.md/blog/) since May 2025); Sync $4/mo yearly |
| Bear Pro | $3.99/mo or $39.99/yr (earlier subscribers keep $2.99 / $29.99) |
| Craft | Plus $8/mo or $6/mo billed yearly; AI metered |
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
- Craft December 2026 release: https://www.craft.do/whats-new
- Bear 3.0.x release history: https://apps.apple.com/us/app/bear-markdown-notes-journal/id1016366447, https://community.bear.app/t/bear-web-update-were-live/20275
- Notion 3.7, 3.8, Notetaker and Custom Blocks: https://www.notion.com/releases
- Apple Notes in iOS 26.2: https://support.apple.com/en-us/123075
- NotePlan: https://noteplan.co/changelog
- Drafts: https://docs.getdrafts.com/changelog
- iA Writer: https://ia.net/writer
- UpNote: https://getupnote.com/, https://makerstack.co/reviews/upnote-review/
- Notion: https://www.notion.com/pricing, https://www.notion.com/releases/2026-01-20, https://techcrunch.com/2025/08/20/finally-notion-now-works-without-an-internet-connection/
- Evernote: https://talk.tidbits.com/t/evernote-2026-price-tiers-floored-me/33792, https://gigazine.net/news/20261103-evernote-pricing-experiments/, https://www.engadget.com/evernotes-biggest-update-since-2020-goes-all-in-on-ai-180000340.html
- Logseq: https://discuss.logseq.com/t/the-endless-wait-for-logseq-db/33283
- Market: https://www.totaldefense.com/security-blog/why-your-notes-app-is-not-a-safe-for-private-information/, https://chatforest.com/reviews/note-taking-knowledge-management-mcp-servers/, https://techcrunch.com/2026/03/25/granola-raises-125m-hits-1-5b-valuation-as-it-expands-from-meeting-notetaker-to-enterprise-ai-app/, https://developer.apple.com/wwdc26/guides/ios/, https://9to5mac.com/2026/11/03/developers-can-now-create-advanced-app-skills-for-siri-ai
