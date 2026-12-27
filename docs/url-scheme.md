# `dear://v1` links and the titles index

Launchers (Raycast, Alfred), App Intents, and other automation use these links to open, search, and change notes on the Mac and iPhone. The contract is versioned: a change that breaks a v1 link gets a new version (`dear://v2`), and v1 keeps working.

The parser and the token check live in `Dear/Actions/DearLink.swift`. The actions they call live in `Dear/Actions/DearActions.swift`, and every write goes through `NoteStore`, so CloudKit sync, Kanban card records, and the Trash rules apply. `DearTests/DearLinkTests.swift` covers the encoding and the token rules.

## Encoding

- Every parameter is a query item, percent-encoded as UTF-8. Encode everything except `A–Z a–z 0–9 - . _ ~` (JavaScript's `encodeURIComponent` is fine).
- `+` is a literal plus, not a space. Encode a space as `%20`.
- A raw `#` starts a URL fragment and would cut the text short, so Dear refuses a link with a fragment instead of saving part of it. Encode `#` as `%23`.
- Each parameter may appear once. A repeated parameter (for example two `token`s) is refused.
- Unknown parameters are ignored, so newer launchers can add optional ones.
- Titles, queries, board names, and lane names are one line: line breaks become spaces. `text` keeps its line breaks.
- `text` may be up to 256 KB of UTF-8. Titles and names may be up to 500 characters.

## Routes

| Route | Parameters | Token | What it does |
| --- | --- | --- | --- |
| `dear://v1/open` | `id` (note UUID, any case) | No | Opens the note. |
| `dear://v1/search` | `q` (optional) | No | Opens Quick Open with `q` typed in. |
| `dear://v1/create` | `title`, `text`, `folder` (all optional, but `title` or `text` must have content) | Yes | Creates a note. The title becomes the `# heading`, then the text. `folder` is a path such as `Work/Inbox`; empty means the top of the library. |
| `dear://v1/append` | `id`, `text` | Yes | Adds `text` on its own line at the end of the note, keeping any unsaved typing. |
| `dear://v1/card` | `board`, `title`, `lane` (optional) | Yes | Adds a card at the bottom of a lane. `board` is the board's note id, its name, or its folder. `lane` is a lane name or id; empty means the first lane. Names ignore case and accents. |
| `dear://v1/capture` | none | No | Opens the Quick Capture sheet, which saves to `Inbox`. The iPhone Lock Screen widget uses it. |

Dear opens the note, Quick Open, or the board after a route succeeds.

Refused links show an alert in Dear and change nothing. Reasons include: an unknown version or route; a missing, repeated, invalid, or too-long parameter; an unencoded `#`; a missing or wrong token; a note that doesn't exist, is in the Trash (for `append`), or is a Kanban board (for `append`); a folder that starts with `.` or `_` or belongs to an integration (Songs, House, Prompts, and so on); and a board name that matches no board, or more than one.

## Write token

- `create`, `append`, and `card` need `token=<token>`. Without it, or with a token that doesn't match, Dear refuses the link. A device with no token refuses every write.
- The token is 32 random bytes in base64url (43 characters). It is made the first time Settings > Links shows it, and it is kept in this device's Keychain as a this-device-only item. It is not synced to iCloud.
- Settings > Links has **Copy** and **Regenerate**. Copy marks the clipboard item concealed and transient, so Dear's own clipboard history (which syncs) and other clipboard managers skip it; on iPhone the copy stays off Universal Clipboard and expires after five minutes. Regenerate makes a new token, and links with the old one stop working.
- Dear compares tokens in constant time and never logs the token or the link. The log records only the route name and the reason for a refusal.
- `open` and `search` need no token.

## Local counters

Settings > Links > **Count link use on this device** turns on counters for each route and for refused links. They are off by default, stay in this device's preferences, and are never sent anywhere. Reset Counts clears them.

## Titles index (Mac)

Dear writes `~/Library/Application Support/Dear/index.json` (the real Application Support folder, not the app's container) a second after notes change:

```json
{
  "notes": [
    { "folder": "Home", "id": "6F1C2D3E-4F50-4617-8899-AABBCCDDEEFF", "kind": "kanban", "title": "Home", "updatedAt": "2026-12-22T14:00:00Z" }
  ],
  "version": 1
}
```

- Each entry has only `id`, `title`, `folder`, `kind`, and `updatedAt`. Note text is never written.
- Notes in the Trash and Wish List notes are left out. Other integration notes are included, with their kind, so launchers can find them. Created, renamed, moved, and trashed notes show up after the next write.
- `kind` is the CloudKit kind: `note`, `kanban`, `mindmap`, `song`, `house`, `account`, `topten`, `prompt`, `lightr`, `inspiration`, `skill`, `bookmark`, `readwise`, `repo` (GitHub and GitLab), or `dev`. A launcher can list Kanban boards from the `kanban` entries.
- Entries are sorted newest first. Open one with `dear://v1/open?id=<id>`.
- The sandboxed app reaches the folder through the existing `home-relative-path` exception in `Dear-macOS.entitlements`. If macOS won't let Dear create the folder, Settings > Links says so and offers Allow Application Support.

**Read access check.** On this project's Mac (macOS 26.7), an unsandboxed process read a file that sandboxed Dear had written in `~/Library/Application Support/Dear/` with no prompt. macOS's "access data from other apps" prompt covers other apps' containers (`~/Library/Containers`, `~/Library/Group Containers`), and this folder is neither. Files Dear writes there carry a quarantine attribute, which affects launching them, not reading them. Raycast extensions run outside the sandbox, so they read the index the same way.

## Web

`https://my.dearnotes.app/?open=<id>` opens the note once the person has signed in and the note has loaded, like `?add=<id>`. The id must be a note UUID (any case); anything else is ignored. The request is kept in the tab's session storage through the sign-in, then cleared.
