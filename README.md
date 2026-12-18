# Dear

A Bear-style markdown notes app you control. Native SwiftUI for macOS and iOS. Logo is a deer.

- **Notes are plain `.md` files** stored locally, and **synced through CloudKit** (a private database in the user's own iCloud account, like Bear). iCloud Drive does not need to be on, and users configure nothing.
- Live markdown styling, `#nested/tags`, real folders, pins, trash, todo list, search.
- 9 themes + System + custom colors, font, size and spacing (synced via iCloud key-value store).
- Import Bear: in Bear use File > Backup Notes (a `.bear2bk` file), then in Dear's sidebar `+` menu choose Import Bear Backup. Thousands of notes import in one batch, keeping dates, pins, trash and archive (archived notes go to an `Archive` folder). Re-importing never duplicates: each backup note is matched to the existing note with identical text, and only missing attachments are added. Images and files are stored under `_Attachments/<note id>/`, synced as CloudKit assets, and shown as a strip under the note. A folder of Markdown/TextBundle exports also works.
- **Integrations** (sidebar > Integrations > `+`): each one keeps a folder of notes, and the launch button beside a note's title opens what it's about.
  - **GitHub** / **GitLab**: a note per repository or project. A personal access token saved on the Mac, iPhone, or web app is stored in the private iCloud database and works on the others. GitLab works with gitlab.com or your own server.
  - **Dev Folder** (macOS): a note per folder in `~/dev`; launch opens it in VS Code.
  - **Lyrics**: songs from the Crutch lyrics manager as notes (`# Title` + lyrics), synced both ways through its existing API about once a minute. A new note in the folder becomes a song; trashing a note deletes the song (more than three at once asks first). Start chord, order, visibility and tabs are left as they are. When both sides changed, the newer edit wins and the other is kept as a "(conflict copy)" note. The folder on disk stays `Crutch`.
  - **Vault**: finds passwords, PINs, keys, tokens and card or account numbers in your notes, on device (patterns, plus Apple Intelligence when it's on). Unlocks with Touch ID or your password, keeps values masked until revealed, clears copied values from the clipboard after a minute, and locks after five minutes.
  - **Bookmarks**: every Chrome bookmark as a note, in the same folders. Add, edit, and delete them in Dear on the Mac or iPhone. A Chrome extension is the only thing that changes Chrome, and it applies those edits when the Mac app and Chrome are both open. The website shows the notes. In Chrome, turn on Developer mode and load the extension folder Dear installs under `~/Library/Application Support/Dear/ChromeExtension`. If macOS will not let Dear create that folder, it asks you to allow the Application Support folder.
  - **House**: a scheduler of household chores. Each tile shows how long is left, such as 3 months for the air filter or 6 months for the refrigerator water filter. Done records that you did it today. An empty folder starts from a household catch-up list. The notes sync through iCloud to the Mac, iPhone, and web.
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

Docs: [competitive analysis](docs/COMPETITIVE_ANALYSIS.md), [roadmap](docs/ROADMAP.md). Icon source: `tools/deer-icon.png`, render with `tools/render-icons.swift`.

## Dear Web

The integration marketplace is public at `https://dearnotes.app/marketplace`; anyone can browse it, and adding an integration signs you in to the app first.

Run `npm ci`, `npm test`, and `npm run dev` from `web/`. With no CloudKit configuration, the site offers a sample library. The beta reads Production notes when deployed on `https://dearnotes.app` with CloudKit configured. Source edits are local drafts that can be downloaded as Markdown. The beta does not write notes to iCloud or fetch attachments yet.

1. In Vercel, import `levensailor/dear` with root directory `web`, framework Vite, and production branch `main`.
2. First deploy to a stable staging hostname with a Development CloudKit API token restricted to that exact origin. Set `VITE_CLOUDKIT_API_TOKEN`, `VITE_CLOUDKIT_ENVIRONMENT=development`, and optionally `VITE_CLOUDKIT_CONTAINER` for a test container. Leave ordinary preview deployments unconfigured. Verify a real Apple Account can read a known older note in the `Notes` zone and sign out. Do not use an Apple OAuth key, a server-to-server key, or a user's web auth token here.
3. Once validated, attach `dearnotes.app` to the Vercel project and verify ownership and TLS. Configure a separate Production CloudKit API token restricted to `https://dearnotes.app` and set `VITE_CLOUDKIT_ENVIRONMENT=production` only in Vercel's Production environment. Use Apple CloudKit JS's default sign-in flow. Validate with a disposable Apple Account before sharing the beta.

The browser contacts Apple directly; no note content is stored by Vercel. Google OAuth and Sign in with Apple identity tokens do not authorize the user's private CloudKit database.

To enable appearance sync, create a `DearAppearance` record type with one `payload` **String** field in the CloudKit Development schema. Deploy the schema change to Production (review the schema diff first). Updated native clients and the web app share a single `Dear-Appearance-v1` record in the user's **private default zone**. Use the same Apple Account, open updated native Dear to seed the record from the existing appearance settings, then refresh the web app. Only theme, custom palettes, font, size, and line spacing sync here; note drafts and native-only preferences do not. Verify on a disposable Apple Account before rollout.

## Releases
Every push to `main` builds on the self-hosted `dear-mac` runner. The workflow increments the latest `vMAJOR.MINOR.PATCH` tag's patch number, tags the pushed commit after the build succeeds, and publishes `Dear-<version>.dmg` on GitHub. To choose a version explicitly, push a new version tag. To build `main` again without pushing, run `gh workflow run release.yml --ref main`. Run `scripts/build-dmg.sh` for a local build without publishing.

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
4. **Deploy the schema.** Two record types, created in the CloudKit Dashboard (Development), then deployed to Production: `Note` (`path` String, `body` String, `modified` Date/Time, `pinned` Int(64)) and `Attachment` (`note` String, `name` String, `file` Asset). Release builds use CloudKit's Production environment, where record types are not created on the fly, so deploy before the first release sync (Dashboard > Deploy Schema Changes).
5. Tag a release. The build embeds the profile and uses `Dear-DMG-iCloud.entitlements`.
