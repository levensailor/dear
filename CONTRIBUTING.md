# Contributing to Dear

Thanks for helping. Every change goes through a feature branch and a pull request that explains why it belongs in Dear.

## 1. Make a feature branch

```bash
git clone https://github.com/levensailor/dear.git
cd dear
git switch main
git pull
git switch -c feature/short-description
```

Use one branch per change, named for what it does, such as `feature/kanban-due-dates` or `fix/share-link-expiry`.

## 2. Make the change

- The Mac and iPhone app is SwiftUI, generated with XcodeGen from `project.yml` (`xcodegen generate`).
- The web app is `web/` (`npm ci`, `npm test`, `npm run test:browser`).
- The marketing site and marketplace are `site/` (`npm ci`, `npm run check`, `npm run build`, `npm run test:browser`).
- The Blood desktop notes library is `blood/`. Install Blood 0.0.23, then run `blood pkg lock`, `blood load .`, `blood check`, `blood lint`, `blood test --guard`, and `blood run`.
- Shared data the clients read, such as `shared/integrations.json` and `shared/welcome.md`, keeps the Mac, iPhone, and web in step. Change behavior on all three unless the change is meant for one client.
- A new general note view or search surface must leave out integration notes with `NotePaths.isIntegrationOwned` (Swift) or `isIntegrationOwned` (web). Use these shared rules rather than a separate folder list, and add cases to `integrationOwned` in `shared/note-fixtures.json` when the rule changes.
- A change to CloudKit records needs the matching declaration in `cloudkit/Schema.ckdb`; see [Deploying schema changes](CLOUDKIT.md#deploying-schema-changes).
- Playwright's `page.emulateMedia()` does not support a `reducedTransparency` option. See `web/test/opacity.spec.ts` for how the opacity tests cover Reduce Transparency.
- For appearance changes, follow the [design system documentation](docs/design-systems/README.md). Apply synced appearance settings as a complete snapshot, and update the existing Inspiration globe so its camera and open inspector stay in place.
- When joining a note's title heading to its body on the web, use `underHeading` in `web/src/frontMatter.ts`. Both the source and rendered editors use it to keep the body on a separate line when the title has no trailing newline (LEVE-17).
- Add or update tests for what you change. Native unit tests are the `DearTests` scheme; keep tested logic in plain Swift files and list them under `DearTests` in `project.yml`. Rules the web also implements share fixtures in `shared/*-fixtures.json`.
- Web checks runs only the browser test files listed in [`.github/workflows/web.yml`](.github/workflows/web.yml). Add a new browser test file there so it runs on pull requests. `web/test/recovery.spec.ts` covers failed saves, expired sessions, import and export, and large libraries. The web note list renders only some rows at a time, so tests of a large library should filter it before checking which rows appear.
- Set `PLAYWRIGHT_CHANNEL` to use an installed browser channel for the web or site browser tests, for example `PLAYWRIGHT_CHANNEL=chrome npm run test:browser`. Without it, Playwright uses its bundled browser.
- After changing the rendered editor (`EditorAttributes`, `MarkdownHTML`, `RenderedEditing`), run `tools/check-rendered-editing.swift` by hand as its header describes. It needs a real window, so Native checks does not run it.
- Do not commit secrets, `.env` files, signing keys, or CloudKit server-to-server keys.

## 3. Open a pull request

```bash
git push -u origin feature/short-description
gh pr create --base main --fill
```

In the pull request description, say:

- **Why** the change should be added: the problem it solves or what it makes possible for people using Dear.
- **What** changed, on which clients (Mac, iPhone, web, site).
- **How you checked it**: tests you ran or added, and screenshots for anything visible.
- Anything that needs a manual step, such as a CloudKit schema deploy or a Vercel environment variable.

GitHub Actions runs Web checks, Site checks, and Native checks on the pull request. A maintainer reviews it and merges it into `main`, which deploys the web app and the site and builds the Mac release.

## Reporting bugs and ideas

Open an issue at https://github.com/levensailor/dear/issues, or email support@dearnotes.app. Say which client you were on, what you expected, and what happened.
