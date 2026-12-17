# Dear workflow

After completing and verifying a requested repository update, commit the changes for that update and push the current branch to its upstream in the same session, unless the user asks otherwise. Treat this as standing authorization for those commits and pushes. Do not include unrelated changes or secrets, commit empty updates, or force-push.

Before that commit, replace `RELEASE-NOTES.md` completely with a fresh summary of this push: 3 to 8 lines, one sentence per line. Do not append. The Mac update feed reads that file.

After that push, check GitHub Actions for the commit with `gh`. If a job this change triggered failed, read the failed log, fix the cause, commit, and push again. Repeat until those jobs pass. Do not ask for a pasted log. Warnings are not failures. Stop only when the failure is outside this repo, such as missing secrets, billing, or an offline runner, and say what is blocking it. Use the Actions log as the Mac compile check instead of a local `xcodebuild`.

## Learned User Preferences

- Apply shared behavior to macOS, iOS, and web together unless the change is explicitly scoped to one client. Theme, tokens, clipboard, notes, folders, images, and multi-select delete are shared.
- Notes open as rendered markdown, with show-source as the alternate. Skills stay raw markdown and have no render toggle.
- Skills are tiles with a name and icon, not note rows. Names wrap or shrink to stay inside the tile. Icons must stay visible in light and dark mode, and the icon picker shows the glyph rather than the name.
- Default to `main`. Use a feature branch when asked, and return to `main` after that branch is merged.
- The web sign-in title is DEAR and the tagline is "A notes app you'll fawn over". Leave the tagline up while Sign in with Apple is in progress. Clear stale iCloud cookies when showing sign-in, and cache notes behind a separate login page so a refresh does not reload the library.
- A GitHub or GitLab token saved on any client works on the others. Once it is saved, replace the token form with a compact active control for update or revoke, and do not show the GitLab host on that control.
- GitHub and GitLab use repo cards, and GitLab cards borrow the GitHub card styling. The Dev integration is a project list with a read/write editor above a folder navigator, not a notes list. A repository found while several clients are open is created once. A GitHub or GitLab project that leaves the chosen list moves to the Trash on macOS, iOS, and web, and choosing it again brings the note back.
- Images in a note are inline on every client: paste, scale, move, backspace, and delete from the context menu.
- Drag a note by the whole row. Do not add a separate drag-handle box.
- Keep the brutalist wordmark: bold DEAR, a deer of the same height to its right, and "Data Encrypted At Rest" across the full sidebar. The web app does not use the Mac window chrome.
- A note title shows once in the header, and a repeated heading under that title stays hidden on macOS, iOS, and web. You can name a note when creating it and rename it later. A rename keeps the same note id, and iPhone and the web add a cloud note only when that note is not already on the device. Deleting text stays on that note, and trashing a note removes it without creating another.
- A selected note row keeps its accent color whether the pointer is on the row or not.

## Learned Workspace Facts

- Dear is a CloudKit-synced markdown notes app for macOS, iOS, and the web (`https://dearnotes.app`). DEAR means Data Encrypted At Rest. The library signs in with the user's iCloud account; Google OAuth does not authorize the private CloudKit database.
- On a Mac, skills are `~/.agents/skills/<name>/SKILL.md`. Dear imports every skill folder there, names the note after the folder, uses a default icon when the file has none, and must be allowed to read and write that directory. A new skill asks for the name first; that name is the folder and the markdown `name` field. iPhone and web show the synced notes; creating and editing the files is a Mac action.
- Lyrics is the sidebar name for the Crutch lyrics integration. The on-disk folder stays `Crutch`. Title and lyrics sync both ways; trashing a note deletes the song, and more than three at once asks first.
- New libraries get one "Welcome to Dear" note, written for the current device, with a switcher for macOS, iOS, and web.
- GitHub and GitLab personal access tokens are stored in the private iCloud database. GitLab can be gitlab.com or a self-hosted server.
- Clipboard history keeps the last 40 items and syncs across clients. The sandboxed Mac app should prompt when it needs `~/.agents/skills` or Application Support instead of failing silently.
- macOS releases build on the self-hosted `dear-mac` GitHub Actions runner and ship through Sparkle. The web app is the `web/` Vite project on Vercel, production branch `main`.
- Bookmarks connects Chrome through the macOS folder prompt. Connect opens that prompt in Library, keeps the Application Support permission, and installs the connection.
- Settings can find account statements in Gmail through the `dear_mcp_bridge` bill service on Vercel, including while the Mac is closed. The scan calls the Gmail API directly and does not use the Gmail MCP server; the encryption key stays on the service. A daily scan and the Accounts Sync Gmail button match each account by provider, by the last four digits when the account number is set, and by the sender from a starred example bill. CFPUA matches mail from cfpua-ebill.org, and the mortgage matches noreply-servicing@myloanservicer.com so password mail is left out. The saved amount is the one labeled amount due, bill total, amount paid, or current charges, and a prior balance is ignored. A month is saved only when one amount is clear, including from a statement PDF. Each tile keeps a typed amount labeled Entered and shows the newest statement labeled Gmail, with the last twelve months as a small line under Gmail and a gap where a month is missing, on macOS, iOS, and web. A statement does not replace the typed amount. Dear does not read the bank, and Gmail sign-in stays on the service.
- Kanban is a named board under Integrations, and you can keep more than one. The name you give replaces Kanban in the sidebar. A board fills the middle and right panes the way House does, on macOS, iOS, and web. It opens with one lane. A dashed plus adds a card named task or another lane, lane names edit in place, and the whole card drags within a lane and across lanes. Dragging a card or lane off the board, or Remove in its menu, removes it with an Undo toast and Cmd or Ctrl+Z. Every drag has a menu equivalent. Extra text shows only while that card is open. Lanes scroll up and down, the board scrolls sideways, and a phone shows one lane at a time with a lane strip. The board note holds the lanes; each card is its own KanbanCard record ordered by a fractional rank, so a move saves one card.
