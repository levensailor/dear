# Roadmap

Each collection is a folder (already seeded by "Add Starter Folders"). Integrations write plain markdown into the folder, so they sync like any note.

| Phase | Item | Notes |
|---|---|---|
| v0.1 (done) | Editor, folders, tags, themes, iCloud files, Bear import | |
| v0.2 | Prompts folder | Frontmatter (`title`, `tags`), one-tap copy of the fenced prompt block, variables like `{{input}}` |
| v0.2 | Recipes, House Projects | Templates for new notes in a folder, checklists |
| v0.3 | Scheduler (Home Maintenance) | Recurring tasks in note frontmatter (`every: 3 months`), local notifications, "due" smart list |
| v0.4 | Repositories | Token-based GitHub and a self-hosted GitLab API; one `notes.md` per repo under `Repositories/<host>/<repo>/`; two-way sync by file mtime |
| v0.4 | Work (internal projects site) | Read-only pull of projects and notes from the Vercel app's API. Needs an API/auth decision |
| v0.5 | Band (crutch-ios.vercel.app) | Setlists and gig notes via its API. Needs API details |
| later | Wiki links `[[note]]`, images/attachments, tables, folder picker for custom storage root, Mac-only Markdown preview, Quick Open |

## Open questions
- Auth for the work site and crutch-ios: do they expose an API or token?
- GitLab and GitHub tokens belong in Keychain, not in iCloud files.
