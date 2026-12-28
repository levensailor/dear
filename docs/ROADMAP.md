# Roadmap

**Positioning:** the notes app for people who build things. Notes tied to code and projects, private by construction (no account, no server, plain markdown files, your own iCloud, on-device AI), and a library that cleans itself. Free core plus a one-time Pro license, no AI meter. See [COMPETITIVE_ANALYSIS.md](COMPETITIVE_ANALYSIS.md) for the research behind this.

None of the planned milestones needs a CloudKit schema change.

## Shipped
| Version | Items |
|---|---|
| v0.1 | Editor with live markdown styling, folders, nested tags, themes, plain files synced through CloudKit, Bear import |
| v0.2 | Attachments sync, formatting toolbar, speed work |
| v0.3 | Integrations: GitHub, GitLab, Dev folders (VS Code), Lyrics two-way sync (since replaced by Songs); Vault; Sparkle auto update |
| v0.3.2 | Integration sorting, choosing repositories, Vault in Library, auto organize (empty notes, archive unread) |
| v0.4 | Integration tokens kept in this device's Keychain (never iCloud Keychain or backups) and synced through the private CloudKit record (`Dear-Host-Tokens-v1`); version history with restore; conflict copies instead of last-writer-wins |
| v0.5 | Clickable tasks and links; Quick Open (Cmd-O); `[[wiki links]]` with autocomplete and backlinks; aligned tables |
| v0.6 | Paste or drop pictures and files into a note, pictures shown inline under their line; Mac preview (Shift-Cmd-P) that never loads from the web |
| Dec 2026 | Capture without finding Dear: Quick Capture on the iPhone Lock Screen, Control Center, and Action button, and Control-Cmd-N on the Mac; App Intents for Shortcuts and Siri (capture, append, search, open); Apple Intelligence titles for captures. A built-in MCP server on the Mac (read, search, and opt-in partial edits) that hides Vault-detected secrets and rejects stale edits |
| Dec 2026 | Mind Map, Recipes, Readwise, Wish List, Raindrop, WordPress (Mac), Calendar (Mac and iPhone), and Top 10 with Rank-Off, group lists, and optional pairwise ranking; on-device semantic search; voice notes; KaTeX and Mermaid; eleven design systems with a shared accent color and per-system editor settings, and section opacity. See [CHANGELOG.md](../CHANGELOG.md). |

## Planned
| Version | Theme | Items |
|---|---|---|
| v0.7 | Structure | YAML frontmatter (shipped: parsed on every client, kept byte for byte, property strip in rendered view); Recipes (shipped as the Recipes integration); folder templates (House Projects); Prompts with one-tap copy and `{{variables}}` (shipped as the Prompts integration); scheduler with recurring tasks, reminders and a Due list (Home Maintenance) |
| v0.8 | Capture | Shipped in Dec 2026 except the share extension and TestFlight. Capture without opening Dear, on the Mac and iPhone (not the web). One set of note actions (create, append, search, open) that run without the main window, shared later by the `dear://v1` URL scheme and the MCP server; App Intents for Shortcuts, Spotlight and Siri; a share extension for text, links and pictures that files each capture as its own note in an Inbox folder; a Lock Screen and Control Center capture button on iPhone; TestFlight for the iPhone app |
| v0.9 | Agent access | Shipped in Dec 2026 without the CLI, and with opt-in edits. Read-only MCP server and `dear` CLI served by the Mac app: search, list folders, read a note, read a section. Every reply passes through the Vault secret scanner, which agents cannot turn off; Dear promises to hide the secrets it detects, not every secret. Off until you turn it on in Settings |
| v0.10 | Storage | Choose where notes live on the Mac |
| staged | Dear Web | Shipped at https://my.dearnotes.app: CloudKit sign-in, read and write sync, images in notes, rendered editing, imports, and browser versions of most integrations. Vault remains on the Mac and iPhone. |
| blocked | Work | Read-only pull of projects and notes from the internal projects site. Needs its API: base URL, auth (token or Vercel bypass header), endpoints, content format |

## Later
Ordered by how many competitors have it and how well it fits the positioning.

1. **Apple platform basics:** after v0.8 Capture, home screen widgets, Spotlight on App Entities, Mac menu bar quick capture and Mac Control Center controls (both need a Mac extension and a second provisioning profile), multiple windows. Ship Siri app skills as soon as Apple opens them (spring 2027).
2. **Export and import:** Markdown, PDF, HTML and share sheet export shipped on the Mac, iPhone and web, as did importers for Evernote (ENEX), Notion, Obsidian and Apple Notes exports; still to do: a Print command.
3. **iOS distribution:** the App Store, after TestFlight ships with v0.8.
4. **Privacy:** end-to-end encrypted sync (`CKRecord.encryptedValues`, needs a Production schema deploy and a migration), locked notes, app lock, a data-flow page in Settings.
5. **Developer tools:** a `dear` CLI over the MCP server; token savings of MCP section reads and edits measured on the demo library, and whether writes need Pro; richer repo notes (README, issues, CI status); open in Terminal, Claude Code or Xcode; code blocks with copy and run.
6. **Private AI:** on-device semantic search, related notes and duplicate detection shipped; still to do: "ask your notes", summaries and tag suggestions.
7. **Note health:** a view of stale, duplicate, empty, untagged and broken-link notes, reversible actions with a log, a weekly resurfacing digest.
8. **If asked for:** Safari web clipper, drawing, OCR search, shared notes. Already shipped: Mermaid and LaTeX, voice notes transcribed on the Mac and iPhone, one-time share links, and publishing drafts to WordPress from the Mac.

**Not planned:** graph view, Notion-style databases, real-time collaboration.
