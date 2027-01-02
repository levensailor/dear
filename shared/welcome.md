# Welcome to Dear

Dear is a notes app. Each note is a Markdown file, and the copies on your devices stay in step through the iCloud account on this device. Pick the device you are using. The pages below match that device.

<!-- device: macos -->

## Notes

Write in the editor, or leave Render Markdown on and edit the page itself. Show Markdown returns to the source. Use tags such as `#work/ideas`, real folders in the sidebar, pins, a todo list, and search. Import a Bear backup from the sidebar plus menu. Images and files live with the note and sync as part of your library.

## Integrations

Add one from the sidebar plus button, or from Add Integration on the home page.

### GitHub

A personal access token with the `repo` and `read:org` scopes. A token saved here, on iPhone, or on the web works in all three. It is kept out of the note. You choose which repositories get a note. Selecting one opens the README and the files.

### GitLab

A personal access token with the `read_api` scope, for gitlab.com or your own server. A token saved here, on iPhone, or on the web works in all three. The list matches GitLab, and selecting a project opens the README and the files.

### Readwise

A Readwise access token. A token saved here, on iPhone, or on the web works in all three. Each book, article, or podcast becomes a note in the Readwise folder with its author, source, tags, and highlights. Dear syncs on launch and every 15 minutes, and keeps what you write under `## My notes`. Right-click Readwise for Sync Now or to update or revoke the token.

### Dev folder

Point Dear at a folder of projects, usually `~/dev`. Each project folder becomes a note, and edits are saved in that folder. The launch button opens the project in Visual Studio Code when it is installed. This integration is only on the Mac.

### Skills

On this Mac, Dear reads `~/.agents/skills/<name>/`, including `SKILL.md` and the files in `scripts`, `references`, and `assets`. The list shows each skill once. Opening a skill shows the file editor and the skill folder. A missing icon uses the default. New skills start from the template, or you can paste a skill URL to install one.

### Accounts

A tile for each monthly bill: provider, account number, sign-in link, autopay, and last payment. An empty folder starts with Power, Water, Mortgage/Rent, Gym, and Internet. The X on a tile moves that bill to the Trash. Sync Gmail searches statement mail now, and Configure Gmail sets up that search. Link bank connects a bank through Plaid so balances, upcoming charges, subscriptions, and spending show above the tiles. A bank month replaces a Gmail month for the same bill. Unlink on an account card removes that account, and the last account unlinks the bank. The last twelve months draw on the tile.

### House

A small tile for each chore, with a countdown badge in the corner. Turn its two wheels to set how often, from 1 to 10 days, weeks, months, or years; the change saves on its own. Reset records that you did it today. The X moves a chore to the Trash. An empty folder starts with everyday upkeep, from an oil change to an air filter every 3 months.

### Countdown

A full-width box for each event, with a large name and icon and the days, weeks, or months until it. Sooner events sit at the top. A plus box adds one with a name, a date, and an icon from the design system. Click a box to edit it, and the X moves it to the Trash. Hide past events starts off.

### Songs

A lyrics editor with an iPhone on the page. Page breaks, pink and green cues, and chord pills show where each line lands. Songs are notes in a Songs folder, kept in setlist order.

### Prompts

A note for each project prompt. Write the instructions, pick Repo, Env, UI, Data, Persona, QA, Logs, Integrations, Artifacts, and Ship, then Copy the compiled prompt. Optimize rewrites the instructions with a connected AI provider. Launch runs on the Mac. Adding Prompts turns an existing Prompts folder into the integration.

### Inspiration

A plus adds a bubble. Click a bubble to name it or add a photo that fills the circle. Drag a bubble, then click the globe to save its place. Leaving and coming back shows the same globe.

### Vault

Add it from the marketplace. It finds passwords, PINs, keys, tokens, and card or account numbers in your notes on this Mac, with Apple Intelligence when it is on. It reads every note and owns no folder. Values stay masked until you unlock it with Touch ID or your password.

## Authentication

Dear itself signs in with the iCloud account already on this Mac. There is no separate Dear password. GitHub and GitLab use a personal access token that also works on iPhone and the web. Skills and the Dev folder use a folder you choose. Accounts can search Gmail through the bill service, and Link bank opens Plaid so you can sign in at your bank. The Vault, for secrets found in notes, unlocks with Touch ID or the password you set for it.

## Security

Notes stay in your private iCloud database. This Mac also keeps a local copy. A GitHub or GitLab token is saved in that same private database so your other Dear apps can use it, and it is not written into a note. The Vault looks for secrets on the device, keeps them masked until you reveal one, clears a copied value from the clipboard after a minute, and locks again after five minutes. A release build is signed and notarized when the release secrets are set. Without them, the first open uses the Finder Open control.

## Runtime

The Mac app is a native SwiftUI app. It runs on macOS 15 or later. Signed builds sync through CloudKit. An unsigned build keeps notes in `~/Documents/Dear` and says that iCloud is off. Updates come from Sparkle: the app checks GitHub Releases and asks before installing. Dear > Check for Updates… checks now. The window has close, minimize, and zoom.

## Repository and contributing

The source is [github.com/levensailor/dear](https://github.com/levensailor/dear). To change it, clone the repository, create a branch, and open a pull request that says why the change belongs. The Mac app is generated with XcodeGen from `project.yml`. The web app is the `web` directory. Do not commit secrets, `.env` files, or signing keys.

## Bugs and features

Report a bug or ask for a feature with a GitHub issue: [github.com/levensailor/dear/issues](https://github.com/levensailor/dear/issues). Include the device (this page is the Mac), the Dear version from the app menu, and what you expected to happen.

<!-- device: ios -->

## Notes

Notes are Markdown. Tags such as `#work/ideas`, folders, pins, a todo list, and search work the same as on the Mac. On iPhone the library is the first column. On iPad the note opens beside it. Import a Bear backup from the sidebar plus menu when you have the file on this device.

## Integrations

Add one from the sidebar plus button, or from Add Integration on the home page. The Dev folder integration is not on iPhone or iPad. It only runs on the Mac.

### GitHub

A personal access token with the `repo` and `read:org` scopes. A token saved here, on the Mac, or on the web works in all three. You choose which repositories get a note. Selecting one opens the README and the files.

### GitLab

A personal access token with the `read_api` scope, for gitlab.com or your own server. A token saved here, on the Mac, or on the web works in all three. Selecting a project opens the README and the files.

### Readwise

A Readwise access token. A token saved here, on the Mac, or on the web works in all three. Each book, article, or podcast becomes a note in the Readwise folder with its highlights, and what you write under `## My notes` stays.

### Skills

Skill notes and the files in each skill folder sync here through iCloud. The list shows each skill once. Opening a skill shows the file editor and the skill folder. You can install a skill from a URL or start one from the template. A Mac also writes those files to `~/.agents/skills`.

### Accounts

A tile for each monthly bill: provider, account number, sign-in link, autopay, and last payment. On iPhone the tiles fill the screen. On iPad they sit beside the sidebar. The X moves a bill to the Trash. Sync Gmail searches statement mail now, and Configure Gmail sets up that search. Link bank connects a bank through Plaid. Unlink on an account card removes that account, and the last account unlinks the bank. The last twelve months draw on the tile.

### House

A small tile for each chore, with a countdown badge in the corner. Turn its two wheels to set how often, from 1 to 10 days, weeks, months, or years; the change saves on its own. Reset records that you did it today. On iPhone the tiles sit two across. An empty folder starts with everyday upkeep, from an oil change to an air filter every 3 months.

### Countdown

The same countdown boxes as the Mac. A plus box adds an event with a name, a date, and an icon. Sooner events sit at the top. Hide past events starts off. The notes sync through iCloud.

### Songs

The same lyrics editor as the Mac, with the iPhone stage view on the page. Page breaks, cues, and chord pills stay with the song. Songs sync through iCloud.

### Prompts

The same project prompts as the Mac. Write the instructions, pick the menus, and tap Copy. Optimize uses a provider key saved in Settings. Launch runs on the Mac.

### Inspiration

The same globe as the Mac. A plus adds a bubble. Click a bubble to name it or add a photo, drag it, then click the globe to save its place. Coming back shows the same globe.

### Vault

Add it from the marketplace. It finds passwords, PINs, keys, tokens, and card or account numbers in your notes on this device. Values stay masked until you unlock it.

## Authentication

Dear signs in with the iCloud account on this iPhone or iPad. There is no separate Dear password. GitHub and GitLab use a personal access token that also works on the Mac and the web. Accounts can search Gmail through the bill service, and Link bank opens Plaid so you can sign in at your bank. The Vault unlocks with Face ID, Touch ID, or the password you set for it.

## Security

Notes stay in your private iCloud database. A GitHub or GitLab token is saved in that same private database so your other Dear apps can use it, and it is not written into a note. The Vault searches on the device, masks values until you reveal one, clears a copied value after a minute, and locks again after five minutes. Dear does not send note text to a server of its own.

## Runtime

The iPhone and iPad app is native SwiftUI and runs on iOS 18 or later. It uses the same iCloud library as the Mac and the web. There is no separate update checker. Updates come from the App Store when the app is installed that way. A development build uses the iCloud environment set for that build.

## Repository and contributing

The source is [github.com/levensailor/dear](https://github.com/levensailor/dear). To change it, clone the repository, create a branch, and open a pull request that says why the change belongs. The iOS app is the same SwiftUI target as the Mac, generated from `project.yml`.

## Bugs and features

Report a bug or ask for a feature with a GitHub issue: [github.com/levensailor/dear/issues](https://github.com/levensailor/dear/issues). Include that you are on iPhone or iPad, the iOS version, and what you expected to happen.

<!-- device: web -->

## Notes

After you sign in, this browser reads the same iCloud library as the Mac and iPhone apps. Render Markdown is the page. Show Markdown is the source. Edits save back to iCloud. Tags, folders, pins, the todo list, and search are here. A sample library is what you see before sign-in, and it is not your iCloud data.

## Integrations

Folders created by the Mac or iPhone app show under Integrations. Add Integration on this page explains each one. The Dev folder integration only edits files on a Mac.

### GitHub

Open the GitHub folder and save a personal access token, or save it on the Mac or iPhone. Scopes are `repo` and `read:org`. The token is sent only when Dear talks to GitHub, and it is not stored in the note.

### GitLab

Open the GitLab folder and save a personal access token, or save it on the Mac or iPhone, for gitlab.com or your own server. The scope is `read_api`. Dear then lists the projects that token can see.

### Readwise

Open the Readwise folder and save a Readwise access token, or save it on the Mac or iPhone. Each book, article, or podcast becomes a note with its highlights. Sync runs when you open Dear, every 15 minutes, and from the Sync button, and what you write under `## My notes` stays.

### Skills

Skills appear here as a list. Opening a skill shows `SKILL.md` and the other files in that skill folder. You can install a skill from a URL or start one from the template. Edits sync through iCloud, and a Mac writes them to `~/.agents/skills`.

### Accounts

Bills are tiles: provider, account number, sign-in link, autopay, and last payment. Add a bill with the plus tile. The X moves it to the Trash. Sync Gmail searches statement mail now, and Configure Gmail sets up that search. Link bank connects a bank through Plaid. Unlink on an account card removes that account, and the last account unlinks the bank. The last twelve months draw on the tile.

### House

Chores are small tiles with a countdown badge in the corner. Turn a tile's two wheels to set how often, from 1 to 10 days, weeks, months, or years; the change saves on its own. Reset records that you did it today. Add one with the plus tile, and the X moves a chore to the Trash. The same notes sync to the Mac and iPhone.

### Countdown

Each event is a full-width box with a large name and icon and the days, weeks, or months until it. Sooner events sit at the top. Add one with the plus box, click a box to edit it, and the X moves it to the Trash. Hide past events starts off. The same notes sync to the Mac and iPhone.

### Songs

Write a song, page the lyrics, and see an iPhone showing where that page lands. Pink and green cues and chord pills are on the page. The notes sync to the Mac and iPhone.

### Prompts

Add Prompts with Add Integration. Write the instructions, pick the menus, and choose Copy. The compiled prompt goes on the clipboard and into clipboard history, and the prompts sync to the Mac and iPhone. Optimize uses a provider key saved in Settings. Launch runs on the Mac.

### Inspiration

A plus adds a bubble. Click a bubble to name it or add a photo that fills the circle. Drag it, then click the globe to save its place. Coming back shows the same globe, and the note syncs to the Mac and iPhone.

### Vault

The Vault runs in the Mac and iPhone apps, where you add it from the marketplace. It scans notes on that device. This page does not scan notes.

## Authentication

Sign in with Apple. That sign-in is Apple's CloudKit sign-in for your private database. Dear's site does not take a separate password, and it does not keep your notes. A GitHub or GitLab token saved here is stored in that private database so the Mac and iPhone can use it. Signing out clears the CloudKit session in this browser.

## Security

The browser talks to Apple directly. Note text is not stored on the Dear website. A token you save for GitHub or GitLab is stored in your private iCloud database and is not written into the note. Do not put a CloudKit API token, a signing key, or a password into a note. The sample library is local to the tab until you leave it.

## Runtime

This is the web app, built with Vite and served at [my.dearnotes.app](https://my.dearnotes.app). The home page and the Privacy Policy are at [dearnotes.app](https://dearnotes.app), and the integration marketplace is at [marketplace.dearnotes.app](https://marketplace.dearnotes.app). It needs a current browser. The production site uses the production iCloud environment. A development deploy uses a development CloudKit token restricted to that site's address. The page does not include the Mac auto-update check.

## Repository and contributing

The source is [github.com/levensailor/dear](https://github.com/levensailor/dear). The web app is the `web` directory. To change it, clone the repository, create a branch, and open a pull request that says why the change belongs. From `web`, `npm test` runs the unit tests and `npm run test:browser` runs the browser tests.

## Bugs and features

Report a bug or ask for a feature with a GitHub issue: [github.com/levensailor/dear/issues](https://github.com/levensailor/dear/issues). Include that you are on the web, the browser you used, and what you expected to happen.
