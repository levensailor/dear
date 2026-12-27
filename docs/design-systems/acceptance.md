# Cross-client acceptance fixtures

This is a **proposed test protocol**, not a run report. Use the [token contract](README.md), [component rules](components.md) and [profile treatments](profiles.md) as expected results. A screenshot can show the frame of a button; it cannot prove keyboard activation, contrast across backdrops or that a note survived a theme change.

## Coverage and setup

Run **Library, Editor, Settings, Setup and Board** for each of the ten alternatives plus `liquid`, on macOS, iPhone and web. Repeat for each of these color conditions:

1. `themeID: system`, OS light. Check the light profile, including `blood-light`.
2. `themeID: system`, OS dark. Check the dark profile, including `blood-dark`.
3. `themeID: nord`, OS light, then switch the OS to dark. Expect Nord in both cases: canvas `#2E3440`, sidebar `#272C36`, accent `#88C0D0` before local contrast corrections. Keep the system's component shapes and states.

That is 99 base combinations, each with five journeys. Run the accessibility passes below across the same surfaces. Where an OS owns a control, compare behavior and visual hierarchy rather than demanding identical pixels. Record unsupported OS features explicitly; do not count them as passes.

**Start state:** use a disposable copy of the [sample library](../../shared/demo-library/library.json) (`?sample=1` on web, `DEAR_DEMO_LIBRARY` in native debug builds). Reset between combinations. Use a test store for added records and simulated sync or connection outcomes. Never enter real credentials or mutate a live library.

- Select pinned `field` (Field Notes), with `garden` (Garden Plan) available. Keep `review-skill` as a raw Markdown control.
- Add a note titled `Signal Check` using the exact [fixture body](Signal%20Check.md). Keep a copy of the original bytes. Supply one light and one dark local image for the image test.
- Prepare a board named `Release` with `Next` containing `Draft`, `Review` in that order and `Done` containing `Publish`. Give `Review` the detail `Keep API case`.
- Use a narrow phone in portrait and a desktop window with all panes visible. For web start at 1280 × 800 CSS pixels, then narrow to 390 × 844 and test reflow at 320 CSS pixels. Test native text enlargement and browser zoom without resetting editor preferences.

## Library

1. Open All Notes. Verify DEAR, the deer, tagline, folder hierarchy, pinned Field Notes, and the active destination. Board notes and Skills do not become ordinary note rows.
2. Hover the selected row, then a different row. Move keyboard focus to a toolbar action. Selection stays visible and the focus indicator moves independently. On touch, select, open and go back; the list retains selection and position.
3. Start dragging Garden Plan from its text, cancel, then use its menu to move it to Work. Exactly one note changes folder, with the same identity. No handle box appears. Select two notes and confirm focus and membership remain distinguishable.
4. Search for `zz-no-result-482`. Expect an empty result and Clear search, not a blank page. Clear it. Collapse the middle pane or return from the phone detail view. Verify the restored scope.

## Editor

1. Open Signal Check rendered. Verify one visible title, a quote, links, tag, table headers, checked and unchecked tasks. Switch to source and back without edits. The original heading and byte content survive. Open the Skill and confirm no render toggle.
2. Check `input[0] != null`, punctuation between highlighted tokens, the comment, string, number and the entire unknown-language block. Measure **each** foreground against its actual fill. `code.ink == code.surface` fails even when every highlighted span passes. Copy a block and compare its contents, not its syntax markup.
3. Find `Signal`. Move to the next match and select text. Identify the current result versus other matches and the selection without relying on color. Repeat in code. Confirm the caret and focus ring remain unobscured.
4. Paste both images, resize and move one, remove one by context menu and one by backspace. Undo. Check that focus and image edges remain visible and aspect ratios survive. Restore the original note before the next step.
5. Type `unsaved API` and simulate delayed persistence, failure, retry and confirmation. Change appearance while pending. The draft, note ID and editor position survive. A failed save is not reported as saved. Retrying does not create a duplicate.

## Settings

1. With Nord selected, change Design System. Theme remains independently enabled. Compare the resulting editor values with `editorPreset` in [Swift](../../Dear/Model/BloodTheme.swift) and `designSystemPreset` on [web](../../web/src/appearance.ts). A genuine local switch applies the existing preset once.
2. Set `Georgia`, size `17`, line spacing `6`. Change theme only, reopen settings, then apply a remote appearance containing another valid system and these explicit overrides. Neither theme nor remote restoration resets the values. Return to Liquid Glass with Nord: no alternative toolbar, status band, or stray CSS treatment remains.
3. Restore the profile under test. Select System and change the OS appearance while settings stay open. Verify the correct pair, including the separate Blood bar, panel, editor and paper. Confirm both pickers still show their own values.
4. In a custom copy of a light theme set `code` equal to `codeBackground`, `secondary` equal to `sidebar`, and `accent` to `#FFD21E`. Verify readable local corrections in code, metadata and primary actions. Inspect the saved custom colors: no correction is persisted. A missing style uses Liquid Glass.
5. Set opacity to 40%. **Menu only:** menu and list fills fade; note, integration and content headline stay solid. **Full app:** content fills and headline treatment also respond. Compare 20% and 100% over light and dark backdrops. Text, controls, focus and icons do not inherit container opacity. Repeat with a board spanning two panes.

## Setup

1. Choose GitHub in Marketplace. Open its own setup directly. Verify the input label survives typing, keyboard navigation reaches Cancel, and empty or invalid input has a nearby accessible explanation.
2. In a test harness supply pending, offline, rejected, retry and connected states. Submit twice while pending: only one request is allowed. Verify state text and recovery, not only indicator color. A connected account replaces the form with compact update and revoke actions. No secret appears in output or captured evidence.
3. Open the project list with no selected repositories, then with one. Compare empty instructions against a real error and a loading placeholder. Dismiss the form or sheet. Focus returns to a sensible trigger and the selected repository stays visible.

## Board

1. Open Release. Verify the board uses the two right panes or a single phone lane with a lane strip. Open Review. Detail appears only while editing. Make a change and click away; reopening shows the saved detail.
2. Start moving Review. Capture the source slot, valid insertion before Publish and refused destination. Move clear of the lanes until Remove appears, then cancel. The original order and detail remain. With reduced motion the endpoint is still clear.
3. Drop Review before Publish. Expect `Next: Draft` and `Done: Review, Publish`. Move it back using a menu. Repeat with touch and the visible phone menu. No action depends solely on dragging or a hover reveal.
4. Remove Review past the board's removal threshold. Undo via the notice, then repeat with the platform undo command. Expect `Next: Draft, Review` and `Done: Publish` with the original card identity and detail. Repeat for a lane. Verify focus returns to the restored item or nearest surviving target.

## Additional integration samples

- **House / Top 10:** use a long mixed-case title. Reset and the countdown remain independent; editing a rank does not look like task completion. Test whole-item moves and menu equivalents.
- **Accounts:** use January `12.50`, missing February and March `0.00`. Show March as latest. Read exact amounts and distinguish missing from zero in accessible history.
- **Songs:** use two cue colors, a chord and a page break. Check meaning under Nord and increased contrast. Changing theme must not edit lyrics or chord placement.
- **Inspiration / Lightr:** paste a light and dark image, select, manipulate, dismiss and reopen. Verify tool focus, object selection, accessible action names and retained artwork. In the globe compare native embedded and browser control states.

## Profile checks

Under Nord, hide the picker and compare the same action, selected row and integration card. Fail a treatment distinguishable only by color or typography.

| Profile | Required evidence |
|---|---|
| Liquid Glass | Matches the pre-change reference, including restored shell, native navigation and saved theme |
| Blood | Ruled toolbar and paper, selected wash and rule, pending dot with state text |
| Teenage Engineering | Line-icon clusters, inset field, rectangular press inversion, borderless round tiles |
| Cisco | Grouped commands, selected rail, separate focus halo, labeled failure and Retry |
| Duolingo | Lower edge compresses on press, selected outline differs from completed check |
| PlayStation | Context band, double focus ring, card lift without page movement |
| Brutalism | Hard dividers, inverse row, offset focus, error attached to field |
| Bento | Module perimeter, row strip and control focus coexist after reflow |
| Hugging Face | Metadata chips and code header, local copy acknowledgement, readable fallback code |
| Miro | Active tool differs from object selection; source, insertion and removal are distinct |
| Nike | Inverse row, solid pill, edge-to-edge preview and unboxed text list |

## Accessibility and sign-off

- Compare normal text at **4.5:1** and large text and necessary non-text indicators at **3:1** against the actual composited background. Include selected hover, focus edges, find marks, muted metadata and error text. Check legibility with color removed.
- With keyboard alone, traverse, activate, cancel, dismiss and recover focus. No traps, clipped outlines or sticky elements hiding the target. With VoiceOver on Mac and iPhone and a browser screen reader, verify name, role, value, state and a single announcement per outcome.
- With touch alone verify no hover dependency, accidental adjacent activation or drag-only action. Target 44-point native hit regions; on web meet [WCAG 2.2 AA](https://www.w3.org/TR/WCAG22/) target-size and spacing requirements. Check long labels, enlarged text and the open keyboard.
- With Reduce Motion, remove travel, lift and bounce; preserve immediate state feedback. With Reduce Transparency, all section fills become opaque; disabling it restores 40% and the chosen scope. In forced colors or increased contrast, retain borders, selections, chart distinctions and focus even without shadows.
- Record `client/build`, `viewport`, `system`, `theme/OS`, `accessibility settings`, `journey/step`, `expected`, `actual`, `contrast pair/ratio`, and `pass/fail/blocked`. Attach the relevant state capture and keyboard or screen-reader observations. Do not use real note content or account data.

**Implementation handoff:** extend the [appearance unit tests](../../web/test/editor.test.ts), [shell tests](../../web/test/blood.spec.ts) and [opacity tests](../../web/test/opacity.spec.ts) alongside equivalent native checks. The current Blood System test expects `dear-light`; replace that expectation only with the corresponding resolver change. A profile cannot pass on a single client or a single screenshot.
