# FullBleed UI/UX Design Standard

This document describes the native FullBleed interface as implemented, then extracts the rules other apps can adopt. The marketing site is out of scope.

> This is the design reference for Dear's optional Blood design system. Dear's Blood system follows the device's light and dark mode; the theme builder and fixed themes described here belong to FullBleed. See the [current Blood profile](docs/design-systems/profiles.md#blood--blood) for Dear. The source links below refer to files in the original FullBleed project, and most of those files are not included in this repository. The separate `blood/` desktop notes library is a different project. Dear's implementation is in [Dear/Model/BloodTheme.swift](Dear/Model/BloodTheme.swift), [web/src/appearance.ts](web/src/appearance.ts), and the shared palettes in [shared/blood-themes.json](shared/blood-themes.json). Liquid Glass remains Dear's default look.

Use it as a product standard: copy the transferable rules, keep Markdown-only behavior in the adoption checklist, and treat the cited source files as the implementation of record.

## How to use this standard

| Layer | What to copy | What stays FullBleed-specific |
| --- | --- | --- |
| Principles | Write-through prefs, keyboard/pointer parity, confirm only for data loss | None |
| Tokens | Semantic palette keys, light/dark pairing, contrast checks | Built-in Light/Dark hex values if the new app has its own brand |
| Chrome | Toolbar, sidebars, status band, settings window, popovers | Locations, Outline, Markdown view modes |
| Interaction | Tabs, resize handles, find, drag and drop, save sheets | Slash commands, Visual editing, Mermaid, tables |
| Settings | Sidebar categories, history, grouped cards, immediate save | Editor, Panes, theme builder pages |

When a rule and a FullBleed control disagree, follow the rule and keep the control only if the new app needs the same job.

## Design principles

1. **The document is the product.** Chrome is quiet, compact, and themed. The canvas gets the remaining space.
2. **Write-through preferences.** Toggles, pickers, sliders, and shortcut edits apply and persist immediately. There is no Apply button.
3. **Keyboard and pointer do the same jobs.** Every frequent action has a menu item, a shortcut, and a visible control.
4. **Native window, custom surfaces.** AppKit owns the window, menus, sheets, text views, undo, and drag registration. The app paints toolbars, sidebars, tabs, and overlays.
5. **One source of truth, several presentations.** Source, Split, Preview, and Visual show the same Markdown. Switching views does not convert the file.
6. **Confirm only when work can be lost or overwritten.** Unsaved close, disk conflicts, gallery install, and shortcut restore ask. Ordinary toggles do not.
7. **Non-destructive theming.** Saving a theme writes a new file. Escape restores the color being edited. Gallery install never overwrites a local name.
8. **Empty states name the next action.** No locations: **Add Folder…**. No headings: **No headings yet**. No shortcut matches: **No matching commands**.
9. **Session chrome vs persisted layout.** View, editor, sidebar widths, and split ratio persist. Pop-out windows last for the session only.
10. **Local and offline first.** Preview, themes, and images from disk work without a network. Remote images are optional and can wait for a click.

## Visual system

### Semantic tokens

Every theme is a JSON object with `name`, `dark`, and 17 color keys. Both chrome and document rendering consume the same palette. Source: [blood/model.blood](blood/model.blood), [themes/Light.json](themes/Light.json), [themes/Dark.json](themes/Dark.json).

| Token | Role | Light | Dark |
| --- | --- | --- | --- |
| `bar` | Toolbar and start-screen fill | `#fbfafb` | `#1c1b21` |
| `panel` | Sidebars, tabs, find, settings sidebar | `#f5f4f6` | `#19181e` |
| `editor` | Source surface | `#fcfbfc` | `#1e1d24` |
| `paper` | Preview surface and settings detail | `#ffffff` | `#222128` |
| `ink` | Primary text | `#26232d` | `#eeeaf1` |
| `muted` | Secondary text and idle icons | `#696673` | `#aaa6b5` |
| `line` | Hairline rules and control borders | `#e4e1e7` | `#35333e` |
| `hover` | Hover fill and active tab | `#eae7ed` | `#34323d` |
| `selected` | Selection wash and confirm strips | `#fce2e6` | `#462732` |
| `accent` | Emphasis, caret, dirty marks, active outline | `#c22546` | `#ff718b` |
| `button` | Primary fill | `#d42e4e` | `#cc3452` |
| `buttonText` | Label on primary fill | `#ffffff` | `#ffffff` |
| `violet` | Syntax: keywords | `#8050b5` | `#c6a0ff` |
| `blue` | Syntax: functions | `#2366aa` | `#88bcff` |
| `green` | Syntax: strings | `#147662` | `#7ddac0` |
| `gold` | Syntax: numbers; find highlights | `#ad5716` | `#ffbe85` |
| `code` | Code-block and zoom-panel fill | `#f5f4f7` | `#19181f` |

Theme builder groups these keys as **Basics** (`editor`, `paper`, `ink`, `accent`, `muted`, `code`), **Interface** (`bar`, `panel`, `line`, `hover`, `selected`), and **Syntax & buttons** (`violet`, `blue`, `green`, `gold`, `button`, `buttonText`). Source: [blood/theme_builder.blood](blood/theme_builder.blood).

**System** follows macOS light and dark independently. A missing variant falls back to the built-in palette for that side. A fixed theme ignores the system appearance.

### Type

Chrome uses the UI framework faces: regular, medium, semibold, and bold. Sizes are in points.

| Use | Size | Weight |
| --- | --- | --- |
| Start-screen title | 32 | Semibold |
| Settings page title | 17 | Bold |
| Window filename | 13.5 | Semibold |
| Start-screen actions | 14 | Medium |
| Sidebar and outline rows | 12.5 | Regular, or semibold when active |
| Section labels | 12 | Semibold, `muted` |
| Bottom-bar mode labels | 12 | Medium |
| Status overlay | 11.5 | Native label |
| Settings controls | 12.5 | Medium |
| Settings notes | 12 | Regular, `muted` |

Document type scales with zoom `z` from 70% to 180% in steps of 10. Source body is about `14 × z`. Preview typing attributes are `16 × z`. Headings are H1 33, H2 24, H3 20, deeper 17, then scaled. Source paragraph spacing is `5 × z`. Preview spacing is `4 × z` plus `3 × z` after. Source: [blood/markdown.blood](blood/markdown.blood), [blood/textkit.blood](blood/textkit.blood).

Long labels truncate with an ellipsis. Source: [blood/view.blood](blood/view.blood).

### Space, radius, and hit targets

| Element | Size |
| --- | --- |
| Main window default | min(1260×830, visible frame) |
| Main window minimum | 840×540 |
| Settings window | 784×560, minimum 705×320 |
| Toolbar | 55 pt; 100 pt with the formatting row |
| Formatting row | 45 pt |
| Tab strip | 38 pt |
| Status / mode bar | 42 pt |
| Find bar | 74 pt |
| Icon button | 32×30, radius 7 |
| Settings button / menu | 28 pt tall, radius 7 |
| Start-screen action | 272×42, radius 10 |
| Sidebar row | 31 pt, radius 6 |
| Outline row | 29 pt; extra 6 pt before H1/H2 |
| Tab | width clamped 104–195, height 29, radius 6 |
| Tab close | 25×25 |
| Toggle | 36×22 capsule, 18 pt knob |
| Settings group card | radius 11, 1 pt `line` border |
| Popover | slash 230 wide, radius 11; folder 291×312 |
| Language picker | 328×354 |
| Code / diagram card | radius 12 |
| Divider hit area | 9 pt; visible rule 1 pt |
| Sidebar resize hit area | 10 pt |
| Pane grip | 40×19 or 19×40 |

Default sidebar and outline widths are 240 pt, clamped to at least 184 pt, and they leave 440 pt for the document. Double-click a resize handle to restore 240. Source: [blood/tabs.blood](blood/tabs.blood), [blood/handles.blood](blood/handles.blood).

### Color use

- Idle icon buttons use `ink` or `muted`. Active icon buttons use `accent` on a `selected` wash.
- Primary actions use `button` / `buttonText`. Hover shifts the fill toward `accent`.
- Selected file and outline rows wash `accent` at 14% in light and 5% in dark.
- Current source line uses `accent` at 5.5% opacity.
- Dirty documents show a 5×5 `accent` dot on the tab and a native `•` after the filename.
- Find matches use `gold` at 26% alpha.
- Hairlines are always 1 pt `line`.

## Window architecture

```mermaid
flowchart TB
  startScreen[StartScreen]
  mainWindow[MainWindow]
  settingsWindow[SettingsWindow]
  startScreen --> mainWindow
  mainWindow --> toolbar[Toolbar]
  mainWindow --> leftSidebar[Locations]
  mainWindow --> canvas[DocumentCanvas]
  mainWindow --> outline[Outline]
  mainWindow --> bottomBar[ModeBar]
  mainWindow --> settingsWindow
```

The window uses a unified toolbar. Blood paints the chrome; native text views occupy the document surface. The window stays hidden until the first frame is ready. Source: [blood/main.blood](blood/main.blood), [blood/view.blood](blood/view.blood).

### Start screen

Shown when **Show start screen on launch** is on, the document has no path, and the draft is clean. Opening a file from Finder or the command line skips it. Source: [blood/start.blood](blood/start.blood), [blood/model.blood](blood/model.blood).

- Background: `bar`.
- Center: 112×112 icon, product name, then **New Document**, **Open File…**, **Open Folder…**.
- The primary action is filled. Each action shows its current shortcut on the right.
- Up to six recent documents appear beside the actions when any exist: filename plus parent folder.
- Bottom left: **Settings**. Bottom right: **Don’t show again**.
- Window title is the product name. The editor title is `{document} — {product}`.

### Toolbar

Left: sidebar toggle, open folder. Center: filename, truncated, with the dirty mark. Right: formatting (`Aa`) and export. A 1 pt rule closes the band. Source: [blood/view.blood](blood/view.blood).

The formatting row appears in Source, Split, and Visual when enabled. It is hidden in Preview-only. Turning it on from Preview switches to Split. Buttons, in order: heading, bold, italic, strikethrough, quote, lists, task, link, image, table, inline code, fence, diagram, math. Hairline separators group those clusters. In Split, a trailing sync toggle sits at the right.

### Sidebars

**Locations** (left) lists pinned folders, nested files, and up to six recents. Header actions: refresh and add folder. **Settings** sits above a bottom rule. Rows indent `depth × 14 + 6`. Folder icons open a style popover. Right-click offers color and icon, Show in Finder, and Remove from Sidebar for pinned roots. Non-Markdown files reveal in Finder. Source: [blood/sidebar.blood](blood/sidebar.blood), [blood/menus.blood](blood/menus.blood).

**Outline** (right) lists headings. H1 and H2 are semibold. Deeper levels are muted. The active heading gets an accent marker and wash. Click jumps to the heading. Empty copy: **No headings yet**.

Both panels toggle from the toolbar, bottom bar, or View menu. Drag the inner edge to resize. Toggle Sidebar is `⇧⌘B`.

### Tabs

The strip appears when **Open documents in tabs** is on, or when more than one document is already open. Source: [blood/tabs.blood](blood/tabs.blood).

- Active tab: `hover` fill, `ink` title.
- Inactive tab: `muted` title.
- Drag less than 4 pt selects. A longer drag reorders and shows an accent drop line.
- Close control, middle-click, or `⌘W` closes. Unsaved tab close offers **Keep in Closed Tabs**.
- Reopen Closed Tab keeps the last 20 closed drafts in memory until quit.
- With tabs off, New and Open replace the active document after a save prompt. **New Tab** still opens a tab.

### Document canvas

Native text views fill the area between sidebars, below the tab strip and find bar, and above the status bar. Source uses a line-number gutter when enabled and a top inset of `26 × z`. Preview uses a horizontal inset of `24 × z` and aligns the first heading cap with Source. Source: [blood/textkit.blood](blood/textkit.blood).

### Bottom bar

When the status bar is on (`⌘/`):

- Left: a 238×30 `panel` pill with **Edit**, **Split**, and **Preview**.
- In Edit: a **Source** / **Visual** flip control.
- Right: Outline and Find toggles.
- Center, when space allows: word count, reading time at 220 words per minute, and, if wider than 370 pt, line, column, and zoom.

The overlay hides when the remaining width is under 148 pt. Source: [blood/statistics.blood](blood/statistics.blood).

### Panes

Split can be side by side or stacked, with Preview on any edge. Ratio stays between 20% and 80%; **Balance** restores 50%. Drag the divider to resize. Double-click it to balance. Source: [blood/panes.blood](blood/panes.blood), [blood/handles.blood](blood/handles.blood).

The six-dot grip sits on Preview. A short click opens the pane menu. A drag toward an edge highlights the destination. A drop outside the window pops Preview out. Detached windows start at 620×680, minimum 320×280, titled `{document} — Editor` or `{document} — Preview`. Closing the extra window docks the pane. Scroll sync works only while both panes share the main window.

## Interaction patterns

### View modes

| Control | Result |
| --- | --- |
| Bottom **Edit** | Returns to the last Source or Visual editor |
| Bottom **Split** | Source and Preview together |
| Bottom **Preview** | Rendered document only |
| Flip **Source** / **Visual** | Changes the editor while staying in Edit |
| `⌘1` `⌘2` `⌘3` `⌘4` | Source, Split, Preview, Visual |

The chosen view and editor persist. New blank drafts open in the default editor and do not overwrite the saved view for files. Source: [blood/model.blood](blood/model.blood), [README.md](README.md).

### Editing

Source shows Markdown with syntax color. Visual hides markup and types into the rendered document. Both edit the same buffer. Undo is document-level, not rich-text substitution.

- Return continues a list, quote, or task at the same indent. Return on an empty item leaves the list. Inside a fence, Return inserts a newline.
- Three backticks at the start of a line create a paired fence. A language tag plus Return enters the body.
- Click a task checkbox to toggle it. Completed tasks use strikethrough and muted text.
- Click a code-block language to open the picker. The return arrow leaves the block.
- `⌥Return` in a table cell inserts `<br>`.
- Double-click Preview in Split jumps to Source at that place.

### Slash commands

A slash at the beginning of a line, after optional indent, opens a 230 pt menu. The query may grow to 24 UTF-16 units. The menu is not modal, so the caret stays in the text view. Up/Down wrap. Return accepts. Escape dismisses. Choosing **Table…** opens a 10×8 size grid; Escape returns to the list. Source: [blood/commands.blood](blood/commands.blood), [blood/overlay.blood](blood/overlay.blood), [blood/popovers.blood](blood/popovers.blood).

### Find and replace

`⌘F` opens a 74 pt bar over the document. Fields: **Find in Markdown** and **Replace with**. Toggles: Match Case, Regex. Actions: previous, next, Replace, All, Done. Escape closes. Return finds next; `⇧Return` finds previous. Opening Find seeds the query from the selection. Status reads `N of M`, **Refine query**, or **No matches**. Source: [blood/findbar.blood](blood/findbar.blood).

### Popovers and pickers

| Overlay | Behavior |
| --- | --- |
| Slash / table grid | Anchored to the caret; keyboard stays in the editor |
| Language picker | Searchable list; arrows, Return, Escape; anchored to the caret or language badge |
| Folder style | Modal dimming; outside click dismisses; color, icon, Reset |
| Image / Mermaid zoom | Click to enlarge; diagrams also offer Edit |
| Code-block hover | Language, Copy, leave/edit; Copy shows **Copied** for about one second |

### Drag, drop, and Finder

Drop Markdown files on the start screen, editor, or preview. One file follows the tab preference. Several files open as tabs. Invalid drops are rejected as a group. Open Folder pins a location; it does not open a document. Source: [blood/lifecycle.blood](blood/lifecycle.blood).

### Save, conflict, and error

- Save uses atomic writes and checks the file on disk first.
- If the file changed on disk: **This file changed on disk. Replace it?** with Cancel / Replace.
- Unsaved window close: **Save changes to “{name}”?** with Save, Cancel, and Don’t Save.
- Unsaved tab close uses the same sheet with **Keep in Closed Tabs**.
- Read failure: **Couldn’t read this file as UTF-8 text.**
- Save failure: the system reason, or **Could not save the document.**
- Saving a path already open in another tab: **That file is already open in another tab.**
- The red close button asks the app to quit so unsaved tabs can be reviewed. Source: [blood/cocoa.blood](blood/cocoa.blood), [blood/host.m](blood/host.m).

Clipboard actions that succeed show **Copied** for about one second in Settings.

## Settings pattern

Settings open in a separate window with `⌘,`. The window follows the active theme. Source: [blood/settingsview.blood](blood/settingsview.blood), [blood/settingsloop.blood](blood/settingsloop.blood).

- Left sidebar is fixed. Width is `clamp(window × 0.255, 176, 228)`.
- Categories: General, Appearance, Editor, Panes, Shortcuts. Each row is 36 pt with a 22×22 tinted icon tile.
- The active category uses `button` / `buttonText`.
- Back and forward chevrons keep a history stack. Choosing a category truncates the forward branch.
- Only the detail column scrolls. The form is centered and at most 740 pt wide.
- Page title is 17 pt bold. There is no Apply button.

Standard pages use section labels and grouped `panel` cards with hairline dividers. A switch row is one hit target; the thumb is decorative. Menus and buttons are 28 pt tall. Notes wrap in `muted` 12 pt. Source: [blood/settingspages.blood](blood/settingspages.blood), [blood/settingscontrols.blood](blood/settingscontrols.blood).

| Page | Contents |
| --- | --- |
| General | Start screen, remote images, Make Default, agent access Off / Read Only / Read & Edit, Copy Config, Copy Path |
| Appearance | Theme library, System light/dark pair, theme builder, contrast report |
| Editor | Startup view, default editor, tabs, text size, line numbers, wrap, current line, slash commands, table align |
| Panes | Preview position, editor ratio, scroll sync, pop-out |
| Shortcuts | Search, record, per-row reset, Restore Defaults |

Shortcut recording requires `⌘` or `⌃`, optionally with `⇧` or `⌥`, or F1–F19 and arrows. Delete clears. Escape cancels. A collision names the command that already owns the chord. System commands such as Copy and Quit stay reserved. `⌘F` on the Shortcuts page filters the list.

Appearance can follow **System** or lock a fixed theme. Browse Themes opens the gallery. `fullbleed://theme/{id}` and `fullbleed://family/{id}` ask **Use Theme** or **Use Family** before installing. The builder starts from any installed palette, edits swatches or six-digit hex, updates a live sample, and restores the original color on Escape. **Save Theme** writes a new file. **Use for light mode** or **Use for dark mode** replaces one side of the System pair.

Contrast uses WCAG 2.2 on solid token pairs: 4.5:1 AA and 7:1 AAA for text, 3:1 AA for icons. Grades use the unrounded ratio. Failing pairs sort first. Source: [site/themes/contrast.json](site/themes/contrast.json), [blood/contrast.blood](blood/contrast.blood).

Agent access starts **Off**. The note under the controls states what local tools can read or change. Copy actions write the CLI path or MCP JSON and show **Copied**.

## Keyboard

Default chords live in [blood/menus.blood](blood/menus.blood). Users can rebind app commands in Settings. Menus update immediately.

| Keys | Action |
| --- | --- |
| `⌘,` | Settings |
| `⌘N` / `⌘O` / `⇧⌘O` | New / Open / Open Folder |
| `⌘S` / `⇧⌘S` | Save / Save As |
| `⌘T` / `⌘W` / `⇧⌘T` | New tab / Close / Reopen closed tab |
| `⇧⌘[` / `⇧⌘]` | Previous / Next tab |
| `⌘1` `⌘2` `⌘3` `⌘4` | Source / Split / Preview / Visual |
| `⇧⌘R` / `⇧⌘P` | Swap panes / Pop out preview |
| `⇧⌘B` / `⇧⌘F` | Sidebar / Formatting toolbar |
| `⌘/` | Status bar |
| `⌘F` | Find and replace |
| `⌘B` / `⌘I` / `⇧⌘X` | Bold / Italic / Strikethrough |
| `⌘K` / `⌘E` | Link / Inline code |
| `⇧⌘L` | Code block or language |
| `⇧⌘A` | Note callout |
| `⇧⌘E` / `⌘P` | Export HTML / Print or PDF |
| `⌘=` / `⌘-` / `⌘0` | Zoom in / out / actual size |
| Escape | Close find, slash menu, picker, or color edit |

## Accessibility

- Text views keep AppKit focus, selection, and the undo manager. After layout, focus returns to the editor.
- Task attachments expose Completed or Incomplete.
- Resize handles, the pane grip, settings switches, find toggles, and shortcut restore have accessibility descriptions.
- Settings switch rows expose one VoiceOver target for the whole row.
- Disabled settings buttons report the disabled state and draw at 50% opacity.
- Theme contrast is measured in the builder. Increase Contrast is available from the system but does not switch themes automatically.
- Preview hover uses a hand cursor on actions and an I-beam in editable Visual text.
- Read-only preview regions refuse insertion.

Main toolbar, sidebar, and tab buttons currently rely on visible labels or symbols. New apps adopting this standard should name those controls for VoiceOver even if FullBleed has not finished that pass.

## Defaults worth copying

From [blood/model.blood](blood/model.blood):

| Preference | Default |
| --- | --- |
| Start screen | On |
| Open documents in | Split |
| Default editor | Source |
| Tabs | Off |
| Text size | 100% |
| Line numbers, wrap, current line, slash commands | On |
| Auto-align tables | Off |
| Remote images | On |
| Scroll sync | On |
| Split ratio | 50% |
| Preview position | Right of Source |
| Theme | System, Light + Dark pair |
| Agent access | Off |

## Adoption checklist

Copy these into a new app:

- [ ] Semantic tokens for chrome, canvas, text, accent, and primary buttons, with a light and a dark palette
- [ ] System appearance plus an optional fixed theme
- [ ] Compact toolbar, optional side panels, and a bottom status band
- [ ] 32 pt icon buttons, 28 pt settings controls, 1 pt hairlines, 7 pt control radius
- [ ] Persist layout the user arranged; keep transient windows in the session
- [ ] Write-through settings in a separate window with category sidebar and history
- [ ] Grouped setting cards, full-row switches, immediate save
- [ ] Confirm unsaved close, overwrite, and destructive restore
- [ ] Empty states that name the next action
- [ ] Keyboard shortcut for every frequent command, with a recorder that requires `⌘` or `⌃`
- [ ] Find as an in-window bar, not a separate dialog, when the canvas is the product
- [ ] Drag and drop that validates the whole selection before opening anything
- [ ] Contrast checks before a custom theme can ship

Leave these in FullBleed unless the new app is also a Markdown editor:

- Slash commands, Visual editing, task checkboxes, table pipes, YAML properties
- Mermaid, math, callouts, and the Markdown language picker
- Locations as a Markdown folder tree and Outline as a heading list
- `fullbleed://` theme links and the Blood CLI / MCP access panel

## Source map

| Concern | Files |
| --- | --- |
| Chrome layout | [blood/view.blood](blood/view.blood), [blood/start.blood](blood/start.blood) |
| Tabs and widths | [blood/tabs.blood](blood/tabs.blood) |
| Sidebars | [blood/sidebar.blood](blood/sidebar.blood) |
| Panes and handles | [blood/panes.blood](blood/panes.blood), [blood/handles.blood](blood/handles.blood) |
| Editing | [blood/editing.blood](blood/editing.blood), [blood/presentation.blood](blood/presentation.blood) |
| Overlays | [blood/overlay.blood](blood/overlay.blood), [blood/popovers.blood](blood/popovers.blood), [blood/findbar.blood](blood/findbar.blood) |
| Settings | [blood/settingsview.blood](blood/settingsview.blood), [blood/settingspages.blood](blood/settingspages.blood), [blood/appearance_view.blood](blood/appearance_view.blood) |
| Themes | [themes/Light.json](themes/Light.json), [themes/Dark.json](themes/Dark.json) |
| Menus and shortcuts | [blood/menus.blood](blood/menus.blood), [blood/shortcuts.blood](blood/shortcuts.blood) |
| Preferences | [blood/model.blood](blood/model.blood) |
