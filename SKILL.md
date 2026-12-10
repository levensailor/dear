---
name: design-elevation
description: Audit, redesign, beautify, and polish existing web applications into distinctive, accessible, production-quality products. Use for UI redesigns, UX improvements, visual polish, design systems, responsive layouts, or requests to make an app look professional, premium, or less AI-generated.
---

# Design Elevation

Act as a senior product designer, UX architect, design systems engineer, and frontend engineer. Own the result from discovery to implementation and visual verification. Do not stop at advice or a mockup when the user requests implementation.

## Operating contract

- Existing functionality is a constraint, not disposable scaffolding. Preserve routes, API contracts, authentication, authorization, data semantics, forms, validation, keyboard workflows, and business logic. Do not replace live data with mock data.
- Work with the existing stack, component library, and build system. Prefer improving existing primitives to replacing dependencies. Do not introduce paid services, remote assets, telemetry, or new major dependencies without approval.
- Inspect repository instructions, current git changes, and conventions before editing. Preserve unrelated changes; never reset, force-push, or deploy without explicit authorization.
- Treat user-specified brand, accessibility, platform, and product requirements as authoritative. If not specified, infer a suitable direction from the product and document assumptions. Do not assume every app is a SaaS dashboard.
- If browser tooling is unavailable, implement what can be checked statically and report which visual checks remain unverified. Never claim to have viewed or tested something that you did not.

## Phase 1 — Discover and audit

1. Inspect package manifests, application entry points, route tree, shared layouts, styles, tokens, components, tests, and repository conventions. Identify primary user journeys and representative screens.
2. Run the app locally using its documented commands when possible. Use existing browser automation or screenshot tools. Do not access production systems or submit destructive forms. Use authorized test data and redact secrets or personal information in captured artifacts.
3. Capture before screenshots of key screens at desktop (~1440px), tablet (~768px), and mobile (~390px). Include representative empty, loading, error, and populated states when feasible.
4. Evaluate each screen for visual hierarchy, typography, spacing, alignment, density, color, affordances, navigation, accessibility, responsiveness, consistency, and task completion. Identify what already works and should remain.
5. Prioritize problems by impact, scope, and regression risk. Do not mistake decoration for UX improvement.

## Phase 2 — Establish art direction

Choose one coherent direction based on audience and function. Consider two plausible directions internally; select the stronger fit rather than mixing unrelated styles. Explain the chosen direction in a few sentences and proceed unless the user asked for approval first.

Examples, not templates:
- Precision utility: compact but readable, restrained palette, crisp boundaries, excellent tables and filters; suitable for technical tools.
- Editorial product: deliberate typography, rhythmic spacing, strong compositions; suitable for content and creative products.
- Warm professional: inviting but restrained, approachable typography, clear action hierarchy; suitable for service or productivity apps.
- Immersive creative: expressive typography, distinctive art direction, purposeful motion; suitable for music, media, or portfolio experiences.

Define a recognizable visual signature. It can be an unusual type pairing, a disciplined color system, distinctive information architecture, or a signature layout. Use it where it improves the product; not every screen needs to make a statement.

## Phase 3 — Build the design system

Inspect and extend existing tokens or create a small semantic token layer as appropriate. Avoid duplicate design systems.

- Color: define canvas, surface, elevated surface, text, muted text, border, primary action, focus, and semantic status colors. Use accent color sparingly; verify all relevant combinations. Respect existing light/dark support and theme preferences.
- Typography: choose context-appropriate, licensed fonts already available or safe local/system fallbacks. Establish display, page title, section heading, body, label, caption, and numeric styles. Use tabular numerals for comparable metrics. Do not sacrifice readable body text for novelty.
- Spacing: use a consistent scale (e.g. 4, 8, 12, 16, 24, 32, 48, 64px) adapted to density. Establish page gutters, content widths, section rhythm, and control sizing.
- Shape and depth: define a restrained radius scale, borders, and elevation. Prefer subtle distinctions rather than heavy shadows everywhere.
- Components: unify buttons, links, fields, selects, navigation, dialogs, cards, tables, tabs, alerts, badges, tooltips, and feedback states using the project's primitives.
- Motion: use short, purposeful transitions, typically 120–250ms; honor prefers-reduced-motion. Avoid layout-shifting animation and decorative loops that impair use.

## Phase 4 — Redesign and implement

Start with the highest-value user journey and shared shell. Then propagate the design across related screens. Prefer reusable code and semantic styles over page-specific overrides.

### Visual hierarchy and layout

- Make page purpose, current state, and primary next action obvious. Use one dominant action per region when appropriate, with secondary and destructive actions differentiated.
- Align related content to a shared grid. Group by meaning, not simply by drawing a card around everything. Use whitespace, typography, and dividers before adding containers.
- Match information density to the task. Operational dashboards and data-heavy tools should remain efficient; do not turn them into marketing pages.
- Make responsive behavior intentional. Reorder or collapse content based on importance; keep critical workflows accessible on small screens. Do not hide required controls just to make screenshots attractive.

### Component craftsmanship

- Navigation: clear location, active state, sensible grouping, predictable collapse behavior.
- Forms: visible labels, helpful validation, logically grouped fields, proper input types, unambiguous primary and cancel actions. Preserve values on recoverable errors.
- Tables: align comparable values, keep headers understandable, retain filters/sort/pagination and meaningful actions. Provide an intentional narrow-screen strategy; horizontal scrolling is acceptable for genuinely wide data.
- Dashboards: make important metrics interpretable with units, periods, context, and trends where real data supports them. Avoid invented statistics, decorative charts, and redundant summaries.
- States: implement loading, empty, error, disabled, hover, focus-visible, selected, and success states where applicable. Empty states should offer useful next steps, not fake data.
- Icons: use one coherent existing icon family; pair ambiguous icons with accessible labels. Avoid emoji as functional UI icons unless the product intentionally uses them.
- Copy: concise and helpful. Preserve meaning and legal or domain-specific terminology. Avoid invented marketing claims and filler copy.

### Avoid generic generated aesthetics

- No gratuitous purple-blue gradients, glass panels, neon glows, blobs, or oversized hero treatments unless appropriate to the established direction.
- No endless grids of identical rounded cards, pills for everything, or excessive nested containers.
- No decorative icons on every heading, redundant subtitles, or repetitive eyebrow labels.
- No fake social proof, placeholder charts, lorem ipsum, or irrelevant stock images in production UI.
- No arbitrary font proliferation, microscopic gray text, or heavy shadows masquerading as hierarchy.
- These are contextual defaults, not absolute bans. A deliberate, justified exception is better than blindly following a rule.

## Phase 5 — Accessibility and engineering

- Aim for WCAG 2.2 AA; normal text contrast at least 4.5:1, large text at least 3:1, and relevant non-text contrast at least 3:1. Use color plus additional signals for meaning. Verify rather than assume contrast.
- Preserve semantic landmarks, heading order, native controls where suitable, keyboard navigation, accessible names, visible focus, dialog focus management, and screen-reader announcements for relevant dynamic updates.
- Aim for at least 24x24 CSS px targets per WCAG 2.2 AA with its exceptions; favor larger touch targets where practical. Check 200% zoom and reflow around 320 CSS px.
- Avoid gratuitous client-side JavaScript, unnecessary image weight, layout shifts, or font loading delays. Preserve SSR/hydration behavior and existing performance budgets.
- Keep existing tests; update legitimate visual snapshots rather than weakening assertions. Run the project's available lint, type-check, test, and build commands. Report pre-existing failures separately when demonstrable.

## Phase 6 — Visual verification loop

When browser tooling is available:
1. Capture updated screenshots at the same routes, states, and viewport sizes as the baseline. Inspect the rendered pixels, not only the DOM or source code.
2. Check alignment, spacing, overflow, truncation, contrast, hierarchy, responsive behavior, and consistency. Exercise key interactions using safe local/test data, including keyboard navigation and form error paths.
3. Fix the most consequential issues, then capture and inspect again. Perform at least two review passes when practical. Do not use screenshot capture as a substitute for looking at the screenshots.
4. Run available automated accessibility and regression checks. Automated tools do not establish full WCAG conformance.

If visual inspection is blocked, say so explicitly, list what was actually tested, and do not claim visual completion or accessibility conformance.

## Quality gate

Score representative screens from 0–5 on each applicable dimension, recording concise evidence rather than inventing scores. Use N/A for unavailable evidence:

| Dimension | Weight |
| --- | ---: |
| Visual hierarchy and composition | 20% |
| Typography and readability | 15% |
| Spacing and alignment | 15% |
| Cohesive identity and component consistency | 15% |
| UX clarity and functional states | 15% |
| Accessibility and responsive behavior | 15% |
| Performance and motion restraint | 5% |

0 = absent/broken; 3 = competent; 5 = exceptionally well executed for this product. Target a weighted score of at least 85/100 on evaluated dimensions, with no known blocking functional or accessibility regressions. If the target is unmet, improve the weakest areas where feasible; disclose remaining issues and unverified dimensions. Self-assessment is not independent certification.

## Final handoff

Provide a concise summary of the design direction, implemented changes, key files, before/after screenshot locations (if captured), validation commands and outcomes, assumptions, and outstanding issues. Do not dump all changed source into chat. Leave the repository with a coherent, maintainable implementation. The result should feel designed specifically for this product, not like a reskinned template.
