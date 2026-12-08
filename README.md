# Dear

A Bear-style markdown notes app you control. Native SwiftUI for macOS and iOS. Logo is a deer.

- **Notes are plain `.md` files** stored locally, and **synced through CloudKit** (a private database in the user's own iCloud account, like Bear). iCloud Drive does not need to be on, and users configure nothing.
- Live markdown styling, `#nested/tags`, real folders, pins, trash, todo list, search.
- 9 themes + System + custom colors, font, size and spacing (synced via iCloud key-value store).
- Import Bear: in Bear use File > Backup Notes (a `.bear2bk` file), then in Dear's sidebar `+` menu choose Import Bear Backup. Thousands of notes import in one batch, keeping dates, pins, trash and archive (archived notes go to an `Archive` folder). Re-importing never duplicates: each backup note is matched to the existing note with identical text, and only missing attachments are added. Images and files are stored under `_Attachments/<note id>/`, synced as CloudKit assets, and shown as a strip under the note. A folder of Markdown/TextBundle exports also works.

## Build
```
brew install xcodegen
xcodegen generate
open Dear.xcodeproj
```
For iCloud sync, set `DEVELOPMENT_TEAM` in `project.yml` (or pick your team in Xcode > Signing), regenerate, and enable iCloud in your account. Without a team the app runs and stores notes in `~/Documents/Dear`.

Releases build on a self-hosted runner (label `dear-mac`); see `.github/workflows/release.yml`.

Docs: [Bear analysis](docs/BEAR_ANALYSIS.md), [roadmap](docs/ROADMAP.md). Icon source: `tools/deer-icon.svg`, render with `tools/render-icons.swift`.

## Releases
Push a tag to build and publish a versioned DMG: `git tag v0.1.1 && git push origin v0.1.1`. The workflow in `.github/workflows/release.yml` attaches `Dear-<version>.dmg` to a GitHub release. Run `scripts/build-dmg.sh` locally to build one.

### Signing and notarization
With these repo secrets set, the DMG is signed (Developer ID, hardened runtime), notarized and stapled. Without them it falls back to an ad-hoc build (right-click > Open on first launch).

| Secret | Value |
|---|---|
| `DEVELOPER_ID_IDENTITY` | `Developer ID Application: Your Name (TEAMID)` |
| `DEVELOPER_ID_CERT_P12` | `base64 -i cert.p12` of the Developer ID Application cert |
| `DEVELOPER_ID_CERT_PASSWORD` | p12 export password |
| `APPLE_ID`, `APPLE_NOTARIZATION_PASSWORD`, `APPLE_TEAM_ID` | Apple ID, app-specific password, team id (or use `AC_API_KEY_ID`, `AC_API_ISSUER_ID`, `AC_API_KEY_P8` instead) |

### iCloud (CloudKit) in the DMG
End users configure nothing: the app syncs through whichever iCloud account the device is signed into. The signed app must carry a Developer ID provisioning profile with the CloudKit container.

1. developer.apple.com > Identifiers: App ID `com.levensailor.dear` with iCloud enabled (CloudKit on) and container `iCloud.com.levensailor.dear` assigned.
2. Profiles: **Developer ID** profile (macOS) for that App ID. Download it.
3. `base64 -i Dear.provisionprofile | gh secret set DEVELOPER_ID_PROVISIONING_PROFILE -R levensailor/dear`
4. **Deploy the schema.** Two record types, created in the CloudKit Dashboard (Development), then deployed to Production: `Note` (`path` String, `body` String, `modified` Date/Time, `pinned` Int(64)) and `Attachment` (`note` String, `name` String, `file` Asset). The old text: Release builds use CloudKit's Production environment, where record types are not created on the fly. Run a development-signed build from Xcode, create a note (this creates the `Note` record type in Development), then in the CloudKit Dashboard choose Deploy Schema Changes to Production.
5. Tag a release. The build embeds the profile and uses `Dear-DMG-iCloud.entitlements`.
