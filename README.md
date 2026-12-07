# Dear

A Bear-style markdown notes app you control. Native SwiftUI for macOS and iOS. Logo is a deer.

- **Notes are plain `.md` files.** In iCloud mode they live in iCloud Drive > Dear, so sync is Apple's and the data is yours.
- Live markdown styling, `#nested/tags`, real folders, pins, trash, todo list, search.
- 9 themes + System + custom colors, font, size and spacing (synced via iCloud key-value store).
- Import Bear: in Bear, File > Export Notes > Markdown (or TextBundle), then Dear's sidebar `+` menu > Import.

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

### iCloud in the DMG
End users never configure anything: the app syncs through whichever iCloud account their Mac is signed into. For that, the signed app must carry a Developer ID provisioning profile with iCloud. Without it the DMG still works but keeps notes local.

1. developer.apple.com > Identifiers: App ID `com.levensailor.dear` with iCloud (Include CloudKit support off, iCloud Documents on) and container `iCloud.com.levensailor.dear`.
2. Profiles: new **Developer ID** profile (macOS) for that App ID, using your Developer ID Application cert. Download it.
3. `base64 -i Dear.provisionprofile | gh secret set DEVELOPER_ID_PROVISIONING_PROFILE -R levensailor/dear`
4. Tag a release. The build embeds the profile and uses `Dear-DMG-iCloud.entitlements`.
