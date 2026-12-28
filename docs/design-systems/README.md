# Dear design systems

This is the design and review contract for the ten alternatives to Liquid Glass on Mac, iPhone, and web. Liquid Glass remains the default. The separate `blood/` desktop project is out of scope. The acceptance fixtures are review targets, not a test report.

Start with a task such as selecting a note. [Component rules](components.md) define what the user must be able to do. [System profiles](profiles.md) define how each system communicates it. [Acceptance fixtures](acceptance.md) make the differences testable, including with the same accent. [Example tokens](example.tokens.json) show the interchange format for one control, not a new runtime dependency.

## What belongs to a system

The system determines the light and dark palettes, how panes relate, what looks actionable, how selection differs from focus, how controls respond, and where feedback appears. A device supplies color mode, input conventions and accessibility preferences. The note belongs to the user.

- Preserve DEAR, its deer and tagline, original casing of user content, image proportions, Markdown meaning, and existing commands. No third-party logos, mascots, rewards, or product-specific navigation.
- Preserve the menu, optional submenu, and content roles. If a board spans the last two columns it is **content**, not a menu. A phone may present those roles sequentially. Never add Mac window controls to web.
- Switching is immediate. Save the outgoing editor values, then restore the incoming values or use its preset on first selection. Reset editor defaults affects only the active system.
- Restore [synced preferences](../../CLOUDKIT.md#dearappearance) as a snapshot rather than replaying a picker action. Switching appearance must not submit edits, change the selected note, or discard drafts.

## Stored IDs and editor presets

The saved `chromeStyle` values and first-use editor presets below come from `editorPreset` in Swift and `designSystemPreset` on the web. Font size is from 11 to 28, and line spacing is from 0 to 14.

| Design system | `chromeStyle` | Font | Size | Line spacing |
|---|---|---|---|---|
| Liquid Glass | `liquid` | System | 16 on Mac and web, 17 on iPhone | 5 |
| Blood | `blood` | System | 16 | 5 |
| Teenage Engineering | `te` | Helvetica Neue | 16 | 3 |
| Cisco | `cisco` | Helvetica Neue | 16 | 9 |
| Duolingo | `duolingo` | Helvetica Neue | 15 | 8 |
| PlayStation | `playstation` | Helvetica Neue | 18 | 9 |
| Brutalism | `brutalism` | System | 16 | 5 |
| Bento | `bento` | System | 16 | 5 |
| Hugging Face | `huggingface` | Menlo | 15 | 8 |
| Miro | `miro` | System | 16 | 8 |
| Nike | `nike` | Helvetica Neue | 16 | 12 |

## Resolution order

1. Normalize the persisted `chromeStyle` using [Swift](../../Dear/Model/BloodTheme.swift) or [web](../../web/src/appearance.ts). Missing or unknown values use `liquid`. Keep the existing Liquid Glass path intact.
2. Use the OS light/dark side of the selected profile, including the [Blood pair](../../shared/blood-themes.json). Never activate a legacy `themeID` or custom palette.
3. Resolve the optional global accent override. Reset removes it. Keep meaning-specific colors such as pink/green Songs cues, user-assigned card colors, and danger indicators separate from the decorative accent. Resolve code ink separately from its panel fill.
4. Resolve component aliases and state layers. Apply accessibility overrides and test contrast on the **final visible surface**. Corrections are local to a role and state, never written into the user's palette.

Example: switching from Duolingo to Brutalism retains a custom blue accent but changes the raised primary action into a flat, square action. The selected note changes from an enclosed row with a marker to an inverse row; keyboard focus remains a separate outline.

## Token contract

Use [DTCG 2025.10 format](https://www.designtokens.org/tr/2025.10/format/): typed primitive values, semantic aliases, then component aliases. A dotted path below denotes nested groups, not a literal JSON key. Use `$type` and `$value`; reference a token as `{action.pressed}`. Types must agree, references must terminate, and missing values or cycles fail review. Use one resolved set per profile and mode, not mode names embedded in every component key.

For example, `button.primary.pressed.fill` resolves through `action.pressed`; `button.primary.pressed.label` separately resolves through `action.onPressed`. A raised edge is not a second label color. See the [Cisco light example](example.tokens.json).

### Colors and contrast pairs

| Semantic roles | Profile source and use | Check against |
|---|---|---|
| `surface.canvas`, `surface.paper`, `surface.editor` | `background`; workspace, rendered page, source | Body, heading, link, caret, selected text |
| `surface.panel`, `surface.bar`, `surface.raised` | `sidebar` for navigation and bars, `background` for menus and sheets | Local ink, icons and control outlines |
| `ink.primary`, `ink.heading`, `ink.muted`, `ink.quote` | `text`, `heading`, `secondary`, `quote` | Actual parent surface, including hover and selection |
| `ink.link`, `ink.tag`, `ink.onTag` | `link`, `tag`; choose on-tag ink separately | Paper, chip fill, selected row |
| `border.divider`, `border.control`, `border.strong` | Blend `text` toward local surface for decoration; stronger for necessary boundaries | Both sides of a control where required |
| `signal.accent`, `action.fill`, `action.hover`, `action.pressed`, `action.disabled` | `accent` for emphasis; derive distinct interactive fills and a neutral unavailable state | The matching on-color and surrounding surface |
| `action.onFill`, `action.onHover`, `action.onPressed`, `action.onDisabled` | Test `text` and `background` independently for each fill | Corresponding action state, including icons |
| `selection.fill`, `selection.ink`, `selection.marker`, `hover.fill` | Accent wash or inverse pair per profile; hover is transient | Selected text, marker and adjacent rows |
| `focus.inner`, `focus.outer`, `drop.target`, `drop.remove` | Contrasting keyline, focus ring, valid insertion indicator, destructive warning | Each adjacent surface; distinguish by shape and label |
| `status.info`, `status.success`, `status.warning`, `status.danger` | Independent status roles, each with `fill`, `ink` and `icon` | Status surface; include text or a recognizable symbol |
| `code.ink`, `code.surface`, `find.match`, `find.current` | `code`, `codeBackground`, highlight and current-match indicator | Plain code, each syntax span and highlighted text |
| `syntax.{keyword,string,number,comment,title,type,attribute,meta}` | Existing [native roles](../../Dear/Editor/CodeBlocks.swift) and [web roles](../../web/src/code.ts) | Code surface, selection and match background |
| `chart.series`, `chart.axis`, `chart.selected`, `cue.{pink,green}` | Distinguishable series and preserved domain cues | Plot or lyric surface; provide labels or patterns |

**Contrast gate.** Use [WCAG 2.2 AA](https://www.w3.org/TR/WCAG22/) on the composited foreground/background pair: at least 4.5:1 for normal text, 3:1 for large text and essential non-text indicators. Do not round a failing ratio up. Use the same targets on native clients. Disabled labels should remain legible even when exempt.

**Fallback policy.** Use the profile's intended pair first. If contrast fails, try the theme's primary ink and canvas as foreground candidates, then black or white, in that order. Where the foreground carries meaning, keep the signal on a marker and use readable ink for the label. If the backdrop varies, provide a local opaque backing or contrasting double outline. Do not globally darken the accent, hide inactive metadata, or rely on color alone. An inaccessible pair is a failed fixture, not a reason to modify stored colors.

### Other foundations

| Role family | Contract |
|---|---|
| `shape.{pane,card,field,action,chip,dialog}` | Square, hairline-corner, soft, rounded, or pill per role. Clip backgrounds and media, never focus rings or drag previews. |
| `stroke.{divider,control,selected,focus,drop}` | Independent rule, control boundary, persistent marker, focus shape, insertion indicator. A decorative rule cannot be the only control boundary. |
| `elevation.{base,raised,pressed,floating,toast}` | None, outline, hard lower edge, or soft shadow. Press feedback does not move neighboring content. |
| `overlay.scrim`, `layer.{base,sticky,popover,drag,modal,notice}` | Back to front in listed order. Close popovers and end drags before modal presentation. Notices never steal focus or cover dialog actions. |
| `icon.{idle,active,critical}` | Profile-specific outline, solid or geometric treatment; stable meaning, accessible name and recognizable silhouette. |
| `motion.{press,focus,enter,exit,reorder}` | Immediate, short fade, compression, or lift. Focus is immediate. Reduce Motion substitutes a static endpoint and explicit indicator; no feedback depends on animation. |

### State composition

Resolve the base variant first. Add persistent selection or completion, then transient hover or press. `selected + hover` keeps its selection fill and marker. Focus overlays these states, including invalid fields and selected rows. Disabled or busy suppresses further activation, including shortcuts, but does not erase a selection or error. Read-only content remains selectable and copyable. During a drag, a valid target, invalid target and removal warning are mutually exclusive; removal never looks like an ordinary drop.

## Platform mapping

| Surface | Consumer contract |
|---|---|
| SwiftUI | Resolve once through [ThemedRoot](../../Dear/DearApp.swift). Pass roles to sidebar, list, toolbar, plate, form and board styles. Preserve system sheets, keyboard commands, VoiceOver and iPhone back navigation. |
| Web | [App shell](../../web/src/main.tsx) exposes the resolved roles as inherited CSS properties. Scope component variants to roles. Use native semantics, `:focus-visible`, pointer-aware hover and keyboard equivalents. |
| Markdown | [RenderedPage](../../Dear/Views/RenderedPage.swift) and [web editor](../../web/src/RenderedEditor.tsx) consume identical document roles, including separate code ink and fill. Apply presentation without rewriting Markdown, selection or undo history. |
| Inspiration | [Shared globe](../../shared/inspiration/inspiration.html) receives the selected profile, light or dark mode, background, sidebar, text, accent and link colors. Mac and iPhone also send button and button-text colors. The shared stylesheet uses these values for each profile's controls, selection and focus. Changing appearance updates the existing stage and preserves the camera and open inspector. Keep the bundled web copy in `web/public/inspiration/` identical. Never persist presentation into board data. |

Follow [SectionOpacity](../../Dear/Model/SectionOpacity.swift). **Menu only** affects menu, submenu and associated chrome fills. **Full app** also affects the editor or integration background and headline treatment. Do not fade the entire view hierarchy or multiply opacity on nested fills. Reduce Transparency forces opaque surfaces for every profile without losing the saved scope or amount. Respect increased contrast and forced colors, including when shadows disappear.

Review in order: code and theme mapping, shared components, then integration-specific surfaces. A profile is ready only after the [same scenarios](acceptance.md) pass on each client.
