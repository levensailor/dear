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

Docs: [Bear analysis](docs/BEAR_ANALYSIS.md), [roadmap](docs/ROADMAP.md). Icon source: `tools/deer-icon.svg`, render with `tools/render-icons.swift`.

## Releases
Push a tag to build and publish a versioned DMG: `git tag v0.1.0 && git push origin v0.1.0`. The workflow in `.github/workflows/release.yml` attaches `Dear-<version>.dmg` to a GitHub release. Builds are ad-hoc signed, so on first launch right-click the app and choose Open. Run `scripts/build-dmg.sh` to build locally.
