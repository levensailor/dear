# Ten design system profiles

These recommendations adapt references to Dear. They are not official brand kits. Each profile inherits the [component behaviors](components.md) and [token contract](README.md). The colors below are **System-mode starting values**, not certified contrast pairs. Where two values are shown they are light / dark. A named theme replaces palette choices, not the physical cues described here. In particular, a signal is not necessarily a readable button fill or text color.

## Blood · `blood`

Make the document the clearest surface. Use [Blood Light and Dark](../../shared/blood-themes.json) for bar, panel, editor surround and paper separately. Accent is crimson `#C22546` / pink `#FF718B`. Use `violet` as the candidate code ink and `codeBackground` as fill, not the legacy `code` fill as text. Gold marks find results.

- **Shell and navigation:** Thin continuous rules join the toolbar, panes and status band. Use restrained outline icons. Hover lightly shades a row; selection keeps a wash and leading rule. Focus adds a separate inset rectangle.
- **Controls and feedback:** Small-corner solid primary, ruled secondary and flat icon actions. Press deepens the fill without lift. Settings use grouped, ruled fields. A dirty dot plus state text becomes confirmed status or a persistent recovery action in the band.
- **Documents and integrations:** Keep paper distinct from its surround. Underline the current find result. Use flat, ruled board lanes and a stronger insertion rule. Popovers have an edge, not a floating glass blur.
- **Exception:** On iPhone move the status into the current task. Do not compress the reading surface to reproduce a desktop footer.

Reference: [Dear's Blood standard](../../BLOOD.md).

## Teenage Engineering · `te`

Make actions feel like instrument controls. Use warm white `#F5F5F5` / true black `#000000`, ink `#0F0E12` / `#F5F5F5` and an orange `#F05A24` signal for a small number of active details.

- **Shell and navigation:** Group original line icons by job, with short lowercase labels where appropriate. Use flat planes and fine rules. Hover changes one neutral step. Selection adds an edge and solid symbol; focus draws a separate high-contrast frame.
- **Controls and feedback:** Nearly square ink-filled primary, outline secondary, recessed neutral fields and technical switch marks. Press reverses ink and fill immediately. Reserve the only soft shadow for a toast; error copy stays beside its control.
- **Documents and integrations:** Keep the page unframed. Pair terse metadata with clear values. Integration tiles are generously rounded, borderless and identified by original line art. An active tile gains a marker, not a permanent shadow.
- **Exception:** Retain DEAR, proper nouns, shortcuts, user text and code exactly. Do not transplant a storefront's giant calls to action, thin type, watermarks, gradients, bounce or hover scaling.

Reference: [Teenage Engineering UI/UX skill and design guide](https://github.com/dot-Justin/teenage-engineering-ui-ux-skill).

## Cisco · `cisco`

Prioritize connection health and reliable operation. Use cool workspace `#E8EBF1` / `#0F1720`, panel `#FFFFFF` / `#1B2530`, signal blue `#049FD9`, and a separate indigo commitment `#005073` with `#00364D` pressed in light mode.

- **Shell and navigation:** Group labeled line-icon commands by operation. Keep the bar distinct from the work surface. Hover adds a neutral tint; selection adds a side rail and active icon. Focus uses a contrasting halo with an inner keyline.
- **Controls and feedback:** Soft rectangular primary, outlined secondary, labeled fields and clearly checked toggles. Darken the action on press. Replace Connect with a busy label during connection, then a symbol and named state. Put Retry next to the failure.
- **Documents and integrations:** Keep the reading page quiet. Use lightly outlined cards, aligned status columns and labeled chart series. In setup group identity, permissions and connection state separately. Mark a valid drop with a bounded slot.
- **Exception:** Never represent “Connected” with a blue dot alone. Reserve persistent banners for problems that affect the whole workspace.

References: [Cisco design study](https://github.com/H0NEYP0T-466/Design-Systems/blob/master/cisco/DESIGN.md), [Cisco Design](https://cisco.design/).

## Duolingo · `duolingo`

Make completion and the next step easy to recognize. Use white `#FFFFFF` / charcoal `#1B1B1B` and green `#58CC02` with dark label ink where needed.

- **Shell and navigation:** Use rounded boundaries, friendly filled icons and simple labels. Hover adds a tint. Selection encloses the row and adds a destination marker; a separate outer ring shows focus. A check means **done**, not “this note is open.”
- **Controls and feedback:** Rounded primary with a hard lower edge, outlined secondary and rounded fields. On press compress the edge without moving the hit area. A disabled control loses its raised edge. Pair success checks with text and keep recoverable errors inline.
- **Documents and integrations:** Keep prose, tables and code flat. Use the raised treatment on House Reset and setup commitments, not every tile. For Kanban show a rounded insertion slot, not a completion check.
- **Exception:** No points, streaks, mascot, compulsory celebration or bouncing text. Under Reduce Motion change the edge instantly.

References: [Duolingo design study](https://github.com/H0NEYP0T-466/Design-Systems/blob/master/duolingo/DESIGN.md), [Duolingo design guidelines](https://design.duolingo.com/).

## PlayStation · `playstation`

Make navigation by focus unambiguous. Use a dark navigation band over a light `#FFFFFF` / dark `#000000` reading plane. Separate cobalt `#0070CC` status from brighter cyan `#1EAEDB` interaction cues. On light surfaces give cyan a dark companion edge.

- **Shell and navigation:** Group contextual actions in the band with clean geometric icons. A filled tab or persistent bar marks the current destination. A double ring follows keyboard focus without activating the target. Hover outlines an unselected card.
- **Controls and feedback:** Pill commitments, outlined alternatives and more rectangular text fields. Press cancels any lift and deepens the fill. Keep progress and failure in the card or sheet that owns the operation.
- **Documents and integrations:** Context cards can lift gently on focus; rows and prose never lift. Use a framed slot for board drops. Keep menus readable against image previews with an opaque local panel.
- **Exception:** Retain standard tab order, touch behavior and shortcuts. Do not add controller prompts or force dark document colors under a named theme.

References: [PlayStation design study](https://github.com/H0NEYP0T-466/Design-Systems/blob/master/playstation/DESIGN.md), [PlayStation accessibility](https://www.playstation.com/accessibility/).

## Brutalism · `brutalism`

Make hierarchy explicit through edges and inversion. Use white `#FFFFFF` and ink `#111827`, reversed in dark mode, with clay `#DD614C` for actions and ochre `#DAA144` for highlights.

- **Shell and navigation:** Square corners, continuous solid dividers and blunt geometric symbols. Hover underlines the target. Selection inverts the full row. Focus is an offset outline visible on both polarities.
- **Controls and feedback:** Solid slab primary, boxed secondary and open text links with permanent underlines. Press produces an immediate hard inversion. Fields have complete boundaries. Attach an explicit “Error” label and recovery instruction directly below the field.
- **Documents and integrations:** Use rules for tables and quote blocks. Board lanes share edges and show a heavy insertion line. Menus and dialogs use a hard perimeter without blur or shadow.
- **Exception:** Do not invert the whole document for a selected row. Keep supporting text, code and destructive warnings legible; harsh geometry is not permission to reduce contrast.

Reference: [Brutalism design study](https://github.com/H0NEYP0T-466/Design-Systems/blob/master/brutalism/DESIGN.md).

## Bento · `bento`

Let the user see how tasks fit together. Use cream `#FFF5E6` / `#1C1917` canvas, peach `#FAD4C0` / `#292524` modules, slate `#80A1C1` accents and strong local ink.

- **Shell and navigation:** Give each pane one rounded outer surface with a labeled header and simple outline icon. Mark the active module at its perimeter. Selected rows use a local strip and fill; focused controls get their own ring. Hover shades only the target.
- **Controls and feedback:** Soft rectangular actions, inset fields and segmented choices. Press darkens the local fill. Keep progress, empty actions and recoverable errors within the owning module. Only a true modal dims the workspace.
- **Documents and integrations:** One editor module, not one per paragraph. Align Accounts, House and Top 10 tiles by header and content. Indicate insertion with an empty outlined module. Preserve reading order when modules reflow.
- **Exception:** Collapse to a single usable column before clipping controls. Any resize or rearrange affordance needs a keyboard or menu equivalent. Avoid a recursive grid of cards inside cards.

Reference: [Bento design study](https://github.com/H0NEYP0T-466/Design-Systems/blob/master/bento/DESIGN.md).

## Hugging Face · `huggingface`

Make documents, code and metadata easy to inspect. Use off-white `#FAFAFA` / slate `#0D1117`, lightly outlined panels and yellow `#FFD21E` for highlights or filled actions with dark ink.

- **Shell and navigation:** Use fine outlined icons and quiet ruled rows. Hover underlines links. A filled bookmark-like marker and tinted row show selection, while focus outlines the actual control. Keep metadata chips outlined and visibly distinct from filters.
- **Controls and feedback:** Soft rectangular actions, outlined inputs and labeled copy controls. Press strengthens the keyline. Copy changes its own label to “Copied” and announces once; failure leaves a local retry, not a false success.
- **Documents and integrations:** Give code a contrasting surface, language header and accessible Copy action. In repository cards separate name, provenance, tags and action. Show board insertion with a dashed placeholder and solid leading marker.
- **Exception:** Yellow is not body or link ink on a light surface. Never decorate every noun as a chip or sacrifice plain-code contrast for syntax color.

References: [Hugging Face design study](https://github.com/H0NEYP0T-466/Design-Systems/blob/master/huggingface/DESIGN.md), [Hugging Face documentation](https://huggingface.co/docs).

## Miro · `miro`

Prioritize manipulation of objects without losing context. Use white `#FFFFFF` / charcoal `#1C1C1E`, blue `#5B76FE` for tools, and coral `#FFC6C6` / `#600000` and teal `#C3FAF5` / `#187574` as secondary board accents.

- **Shell and navigation:** Separate the tool strip from the working canvas. Line icons gain an active backing. Hover highlights one tool, press insets it, selection frames the object, and keyboard focus outlines its control independently.
- **Controls and feedback:** Soft rectangular primary, neutral tool buttons and bounded inspector fields. Float the contextual menu above the canvas. Use elevation only for floating tools or the moving object. Put recovery next to the affected item.
- **Documents and integrations:** Keep prose still. For boards, retain a source placeholder, lift the preview, show a solid insertion line at a valid target, and show a barred symbol at an invalid one. Removal replaces insertion with a labeled trash badge. Undo names the removed item.
- **Exception:** Card colors belong to users. Preserve menu parity for moves and removal. Do not add a new drag handle, fake collaborators, or canvas gestures to normal note rows.

References: [Miro design study](https://github.com/H0NEYP0T-466/Design-Systems/blob/master/miro/DESIGN.md), [Miro design system](https://miro.com/miro-design-system/).

## Nike · `nike`

Use decisive actions and unframed content. Use white `#FFFFFF` / near-black `#111111` with inverse primary ink. Start with `#1151FF` for links and `#D30005` for critical feedback; lighten both as needed on dark surfaces.

- **Shell and navigation:** Use shadowless rows and strong monochrome pictograms. Hover underlines a label, selection inverts the row, and focus adds a contrasting outside keyline. Keep secondary navigation visibly subordinate.
- **Controls and feedback:** Solid pill primary, outlined pill secondary and simple rectangular fields. Press steps to a neutral shade; unavailable actions lose emphasis. Pair critical text with an icon and explicit recovery verb.
- **Documents and integrations:** Media can fill a preview tile edge to edge. Keep titles outside unpredictable image areas or on an opaque backing. Use a single strong line for board insertion. Let text lists remain unboxed.
- **Exception:** Preserve image aspect ratio in notes and the original case of every user title. Do not turn data rows, links, or tags into campaign buttons.

References: [Nike design study](https://github.com/H0NEYP0T-466/Design-Systems/blob/master/nike/DESIGN.md), [Nike](https://www.nike.com/).

## Review rule

With Nord applied everywhere, reviewers should still recognize the profiles by selection, control response and content framing. Use the [profile checks](acceptance.md#profile-checks) before accepting a palette-only treatment.
