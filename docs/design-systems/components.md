# Component rules

These are proposed defaults for all ten [profiles](profiles.md). A profile changes the treatment, not the accessible name, operation, data model, keyboard shortcut, or availability of a feature. Apply its rules to every instance of a role. A toolbar icon, a selected row, and a primary action can all be HTML buttons without sharing their shape or press effect.

## State vocabulary

Each interactive part has a resting appearance and a visible response to input. Apply only meaningful states: a static divider has no hover, a push button is not a toggle, and a selected note is not a completed task.

| State | Required response | Easy mistake |
|---|---|---|
| Default / hover | Show affordance at rest. Pointer hover reinforces the target; touch never requires hover. | Revealing the only action on hover |
| Pressed / canceled | Show direct feedback on press, execute once on activation, restore on cancel. | Moving the hit area with a visual compression |
| Focused / selected | Independent ring for the current input target and persistent marker for the current value. Expose both to assistive technology. | Treating focus movement as a click |
| Disabled / read-only | Suppress unavailable actions and explain why when unclear. Keep read-only content selectable. | Dimming an entire pane or blocking Copy |
| Loading / saving | Keep dimensions and drafts stable. Name the pending operation, mark busy and block duplicate submission. | Showing “Saved” before confirmation |
| Empty / no results | Identify the empty scope and offer its next action. For a filtered list offer Clear search. | Seeding data to hide an empty view |
| Success / offline | Announce the outcome once. Distinguish a local change pending sync from a confirmed remote save. | Repeating notices every time a view renders |
| Invalid / error | Keep input and associate a persistent explanation and recovery action with its source. | Relying on a red border or transient toast |
| Dragging / targeted / removable | Distinguish source, preview, insertion position, refused destination and removal. Announce the destination or consequence. | Making an invalid drop look destructive |

Use the [state composition order](README.md#state-composition) for overlaps. On web use native controls and matching checked, expanded, selected, invalid, described-by and busy semantics where applicable. On Apple platforms supply equivalent traits, values and actions. Hide decorative duplicate glyphs from screen readers.

## Shell and navigation

| Component and parts | Behavior and limits |
|---|---|
| `shell.pane` · menu, optional list, content, separator | Keep the content primary. Collapsing a pane keeps context and provides a reachable way back. Resizable separators expose a value and keyboard adjustment; never require a precise drag. |
| `navigation.item` · icon, name, optional count, disclosure | Distinguish the current destination from an expanded group. Provide an explicit disclosure action. Counts do not replace names; long names remain available to assistive technology. |
| `note.row` · pin, title, summary, metadata, contextual actions | Select or drag from the whole row. Preserve selected fill on hover. Show multi-selection membership and count separately from keyboard focus. Keep menu actions reachable without a drag handle. |
| `toolbar.group` · related commands, overflow, shortcuts | Keep the primary command discoverable. Move lower-priority items into labeled overflow before clipping. Preserve command names and shortcuts across menu and toolbar. |
| `status.band` · state icon, message, recovery | On desktop place it outside the scrolling document. On phone move important status into the header or contextual notice. Do not cover the caret or software keyboard. |
| `search.field` · label, query, clear, result count | Clear restores the unfiltered scope. Announce result changes without moving focus. Keep global search distinct from find-in-note. |
| `tabs.item` · title, current marker, optional close | Preserve the active item as tabs overflow. Support keyboard movement and explicit activation. Closing returns focus to a surviving neighbor or the creation action. |

## Controls and overlays

| Component and parts | Behavior and limits |
|---|---|
| `button` · optional symbol, verb, pending indicator | One primary commitment per task. Secondary is quieter; destructive names the consequence and uses the critical role. Icon-only controls need an accessible name and desktop tooltip. |
| `field` · visible label, input, optional hint, error | Keep the label after entry. Distinguish required, read-only and invalid. Preserve values on retry, never echo secrets in help or errors. |
| `toggle`, `picker`, `slider` · label, value, control | A switch is binary, a picker chooses one value, a slider exposes units and keyboard steps. Apply ordinary settings immediately. Never substitute a decorative pill for a real control. |
| `chip` · icon or text, optional remove action | Separate static metadata, filter selection and removal. A removable tag names its target, and a static status does not look like a button. |
| `menu`, `popover` · anchor, choices, current mark | Keyboard and touch can reach every action. Escape or dismissal restores focus to the trigger. Avoid nesting independent floating menus over a sheet. |
| `dialog` · title, task, cancel, commitment | Use for a bounded task or irreversible loss. Contain focus, prefer a safe initial action, return focus on close. Use platform sheets on phone. Do not confirm every reversible edit. |
| `notice` · icon, outcome, optional Undo | Toast for brief confirmation, persistent inline banner for required recovery. Never steal focus. Undo also has a non-timed menu or keyboard equivalent. |
| `feedback` · progress, placeholder, next action | A placeholder preserves layout, is not interactive and is silent next to an announced busy state. Replace it with content, an empty action, or an actionable error. |

## Document surfaces

| Component and parts | Behavior and limits |
|---|---|
| `document.header` · title, mode, actions | Show the note title once. Suppress a duplicate first heading in rendered mode only. Notes open rendered; Skills remain raw with no render toggle. |
| `document.markdown` · text, heading, quote, links, tags | Preserve hierarchy and actual casing. Quotes use a rule or inset. Links have a non-color cue. Tags remain distinguishable from links and buttons. No card around each paragraph. |
| `document.task` · checkbox and label | Completion uses a check and announced state. The text stays readable and the row is not mistaken for a selected note. |
| `document.code` · inline run or block, language, optional Copy | Separate ink, surface and syntax roles. Unknown language falls back to readable plain code. Copy the source payload without the presentation label, highlighting, or fence. |
| `document.table` · header, rows, cells | Keep header relationships and row boundaries. Scroll wide data locally rather than pushing navigation off screen. |
| `document.image` · media, selection edge, resize affordance, menu | Preserve aspect ratio and inline location. Keep paste, movement, scale, backspace and context removal available. Selection must survive light and dark imagery. |
| `document.find` · query, count, next/previous, matches | Distinguish current match from other matches and text selection with an outline or underline. Keep matched glyphs legible, including inside code. |
| `document.save` · pending, confirmed, conflict or failure | Put status near the affected note. A conflict offers a recovery path without replacing the draft. Theme changes never pretend to save content. |

## Integrations

| Component and parts | Behavior and limits |
|---|---|
| `marketplace.tile` · icon, title, purpose, availability, Add | Route directly to the chosen integration's setup. Explain device requirements in place. Do not offer an unsupported action. |
| `setup.form` · identity, labeled inputs, validation, connection status | Separate setup from an active connection. On success replace credential entry with compact update/revoke actions. Keep failure and retry next to the affected service. |
| `board.lane`, `board.card` · name, items, add, menu, editor | Show extra detail only when open. Preserve in-place edits, explicit Done, removal and outside save. A phone offers a lane selector and visible card menu. |
| `board.drop` · source slot, moving preview, insertion line, Remove badge | Keep ordering stable until commit. Show Remove only past the board's removal threshold. Escape cancels, release commits once, Undo restores position. Expose equivalent move and remove commands. |
| `tile.metric` · title, value, date or state, action | Accounts shows the newest statement and month. House keeps Reset, countdown and close distinct. Top 10 keeps rank and editable entry separate. Do not put every part in its own card. |
| `chart.history` · series, axis, selected period, details | Show the exact date and value without requiring color, hover or visual estimation. Missing is not zero. Provide a readable history alternative. |
| `songs.cue` · lyric, chord, cue, page boundary | Preserve pink and green cue meaning, chord pills and page breaks. Supply a textual or symbolic distinction. Do not recolor cues to match a theme accent. |
| `canvas.tool` · toolbar, selected object, inspector, dismiss | In Inspiration and Lightr, separate tool activation from object selection. Keep controls legible over arbitrary images. Preserve paste, orbit or pan, editing and dismissal without replacing the user's media. |

## Applying a profile

Use the profile's pane treatment for the shell and document surround, action treatment for controls, selection treatment for persistent choices, and surface treatment for cards and overlays. Use neutral versions for secondary controls. Destructive actions keep their own label and status treatment. If a native picker, dialog, or accessibility setting takes ownership of rendering, preserve the platform behavior and style its surrounding surface instead. A profile must never require a new gesture to do an existing job.
