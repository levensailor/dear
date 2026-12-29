"""Design instructions per UI theme. Each guide covers palette, typography, layout, shapes and shadows, and motion."""

from __future__ import annotations

from dataclasses import dataclass
from typing import Annotated, Literal

from pydantic import BaseModel, Field

from .options import Opt

HexColor = Annotated[str, Field(pattern=r"^#[0-9A-Fa-f]{6}([0-9A-Fa-f]{2})?$")]


class ThemePreview(BaseModel):
    """Tokens the app uses to draw a sample screen for a theme. Colors are #RRGGBB or #RRGGBBAA."""

    background: Annotated[list[HexColor], Field(min_length=1, max_length=2)]
    surface: HexColor
    text: HexColor
    muted: HexColor
    accent: HexColor
    on_accent: HexColor
    border: HexColor
    border_width: float = 0
    radius: float = 0
    control_radius: float = 0
    shadow: HexColor | None = None
    shadow_x: float = 0
    shadow_y: float = 0
    shadow_blur: float = 0
    highlight: HexColor | None = None
    glow: bool = False
    bevel: bool = False
    border_style: Literal["solid", "rough"] = "solid"
    font: Literal["mono", "sans", "rounded", "serif", "hand", "pixel", "system98"] = "sans"
    heading_weight: Literal["regular", "semibold", "bold", "heavy"] = "bold"
    uppercase: bool = False
    hero: Annotated[list[HexColor], Field(max_length=2)] = []
    nav_fill: Annotated[list[HexColor], Field(max_length=2)] = []
    nav_text: HexColor | None = None
    decoration: Literal["none", "confetti", "grid", "blobs", "maximal", "dither", "stripes", "notebook", "aurora"] = "none"
    extras: list[HexColor] = []


@dataclass(frozen=True)
class Theme:
    id: str
    label: str
    summary: str
    palette: str
    typography: str
    layout: str
    shapes: str
    motion: str
    preview: ThemePreview

    def markdown(self) -> str:
        return "\n".join(
            [
                f"**{self.label}** — {self.summary}",
                "",
                f"- **Palette:** {self.palette}",
                f"- **Typography:** {self.typography}",
                f"- **Layout:** {self.layout}",
                f"- **Shapes and shadows:** {self.shapes}",
                f"- **Motion:** {self.motion}",
            ]
        )


THEMES = [
    Theme(
        "brutalist",
        "Brutalist",
        "raw, honest, high-contrast UI that shows its structure.",
        "Paper #FFFFFF, ink #000000, one loud accent #FFDC00 for primary actions and selection, danger #FF3B30. "
        "Dark mode inverts paper and ink; keep the accent. Contrast at least 7:1 for text.",
        "Monospace everywhere: 'JetBrains Mono', 'SF Mono', ui-monospace. Weights 400 and 800 only. "
        "Scale 12/14/18/28/44 px. Labels and buttons UPPERCASE with 0.02em tracking.",
        "Visible grid with 1–2 px rules between regions. 4 px spacing unit; padding 4–8 px. "
        "Dense, left-aligned, no centered hero blocks. Tables over cards.",
        "Square corners (radius 0). Borders 2 px solid ink. Hard offset shadow 4px 4px 0 #000 on raised elements; no blur.",
        "Almost none. Press = translate(2px, 2px) and drop the shadow, 60 ms linear. No fades or springs.",
        ThemePreview(
            background=["#FFFFFF"], surface="#FFFFFF", text="#000000", muted="#555555", accent="#FFDC00", on_accent="#000000",
            border="#000000", border_width=2, shadow="#000000", shadow_x=4, shadow_y=4, font="mono", heading_weight="heavy", uppercase=True,
        ),
    ),
    Theme(
        "memphis",
        "Memphis",
        "1980s Memphis Group: playful clashing color and geometric confetti.",
        "Background #FFF8E7; primaries #FF4F81 (pink), #2EC4B6 (teal), #FFBF00 (yellow), #3D5AFE (blue); ink #1A1A1A. "
        "Use 3 colors max per component; patterns (squiggles, dots, zigzags) in two-tone.",
        "Display: 'Bungee', 'Archivo Black'; body: 'Inter', system-ui at 16 px. Headlines 40–64 px, tight 1.0 line height, slight rotation (-2deg) allowed on hero text.",
        "Asymmetric grid with overlapping decorative shapes behind content. Spacing unit 8 px; generous 24–32 px section padding. "
        "Keep reading areas calm; decoration lives in margins.",
        "Mix circles, triangles, and pill shapes. Radius 0 or full. 3 px ink outlines; flat offset shadows 6px 6px 0 in a contrasting primary.",
        "Bouncy: cubic-bezier(.34,1.56,.64,1), 250–350 ms. Shapes wobble on hover (rotate ±4deg). Respect prefers-reduced-motion.",
        ThemePreview(
            background=["#FFF8E7"], surface="#FFFFFF", text="#1A1A1A", muted="#555555", accent="#FF4F81", on_accent="#FFFFFF",
            border="#1A1A1A", border_width=3, control_radius=999, shadow="#3D5AFE", shadow_x=6, shadow_y=6, heading_weight="heavy",
            decoration="confetti", extras=["#2EC4B6", "#FFBF00", "#3D5AFE"],
        ),
    ),
    Theme(
        "neumorphism",
        "Neumorphism",
        "soft UI extruded from a single-color surface.",
        "Surface #E6E9EF; light shadow #FFFFFF; dark shadow #A3B1C6; text #2D3748; accent #5B8DEF used sparingly. "
        "Low contrast by nature, so add 2 px accent focus rings and keep body text at least 4.5:1.",
        "'Nunito', 'SF Pro Rounded', system-ui. Weights 400/600/700. Scale 13/15/18/24/32 px. Never rely on shadow alone for meaning.",
        "Centered cards on a single surface color. 8 px unit; 24 px card padding; 16 px gaps. Few elements per screen.",
        "Radius 16–24 px. Raised: box-shadow 8px 8px 16px #A3B1C6, -8px -8px 16px #FFFFFF. Pressed: same values inset. No borders.",
        "Ease-out 200 ms between raised and pressed states. Toggles slide with ease-in-out 180 ms.",
        ThemePreview(
            background=["#E6E9EF"], surface="#E6E9EF", text="#2D3748", muted="#718096", accent="#5B8DEF", on_accent="#FFFFFF",
            border="#E6E9EF", radius=20, control_radius=14, shadow="#A3B1C6", shadow_x=6, shadow_y=6, shadow_blur=12,
            highlight="#FFFFFF", font="rounded", heading_weight="bold",
        ),
    ),
    Theme(
        "flat",
        "Flat",
        "clean flat design: solid color, no depth effects.",
        "Background #FFFFFF; surface #F4F5F7; text #172B4D; primary #0052CC; success #36B37E; warning #FFAB00; danger #DE350B. "
        "Every color pairing passes WCAG AA.",
        "'Inter', 'SF Pro Text', system-ui. Weights 400/500/700. Scale 12/14/16/20/24/32 px; line height 1.5 for body.",
        "12-column grid, max width 1200 px. 8 px unit. Cards and lists separated by whitespace instead of borders.",
        "Radius 4–6 px. No shadows (or a single 1 px #DFE1E6 border). Icons are single-color glyphs.",
        "Fast and functional: 120–150 ms ease-out color and opacity transitions only.",
        ThemePreview(
            background=["#FFFFFF"], surface="#F4F5F7", text="#172B4D", muted="#6B778C", accent="#0052CC", on_accent="#FFFFFF",
            border="#DFE1E6", radius=6, control_radius=4, heading_weight="bold",
        ),
    ),
    Theme(
        "bento_box",
        "Bento Box",
        "modular tiles of different sizes, like a bento lunch box.",
        "Background #F5F5F7 (dark: #0B0B0F); tiles #FFFFFF (dark: #1C1C22); text #111111; one accent #6E56CF; "
        "give one hero tile a gradient (#6E56CF → #E5484D).",
        "'Geist', 'Inter', system-ui. Big numbers and headlines 32–56 px weight 700; captions 12–13 px weight 500 in #6B7280.",
        "CSS grid with 4–6 columns and dense packing; tiles span 1×1, 2×1, 2×2. Gap 12–16 px; tile padding 20–24 px. "
        "Each tile holds exactly one idea or metric.",
        "Radius 20–28 px on tiles, 12 px inside. Shadow 0 1px 2px rgba(0,0,0,.06), 0 8px 24px rgba(0,0,0,.06). 1 px hairline borders in dark mode.",
        "Tiles fade-and-rise on load (opacity 0→1, translateY 8px→0, 300 ms, 40 ms stagger). Hover scales 1.02 with ease-out 200 ms.",
        ThemePreview(
            background=["#F5F5F7"], surface="#FFFFFF", text="#111111", muted="#6B7280", accent="#6E56CF", on_accent="#FFFFFF",
            border="#FFFFFF", radius=24, control_radius=12, shadow="#00000014", shadow_y=8, shadow_blur=24, heading_weight="bold",
            hero=["#6E56CF", "#E5484D"],
        ),
    ),
    Theme(
        "dimensional_layering",
        "Dimensional Layering",
        "depth through stacked translucent planes and parallax.",
        "Base #0F172A; layers rgba(255,255,255,.06/.10/.16); text #E2E8F0; accent #38BDF8 with glow rgba(56,189,248,.35). "
        "Light mode: base #EEF2F7 with white layers.",
        "'Satoshi', 'Inter', system-ui. Weights 400/600/800. Headlines 36–60 px with -0.02em tracking.",
        "Three z-planes: background, content cards, floating controls. 8 px unit. Overlap planes by 16–32 px to show depth.",
        "Radius 16 px. Glass: backdrop-filter blur(16px) saturate(140%), 1 px rgba(255,255,255,.12) border. "
        "Elevation shadows grow per layer: 0 4px 12px, 0 12px 32px, 0 24px 64px rgba(0,0,0,.35).",
        "Parallax on scroll (background 0.3x, cards 1x). Lift on hover translateZ / translateY(-4px), 250 ms cubic-bezier(.2,.8,.2,1). Disable parallax for reduced motion.",
        ThemePreview(
            background=["#0F172A", "#1E293B"], surface="#FFFFFF14", text="#E2E8F0", muted="#94A3B8", accent="#38BDF8", on_accent="#0F172A",
            border="#FFFFFF1F", border_width=1, radius=16, control_radius=10, shadow="#00000059", shadow_y=12, shadow_blur=32,
            glow=True, heading_weight="heavy",
        ),
    ),
    Theme(
        "y2k",
        "Y2K",
        "late-90s optimism: chrome, bubbles, and translucent plastic.",
        "Background gradient #C9F0FF → #F5D0FE; chrome #E5E7EB → #9CA3AF; accents #00E5FF, #FF2BD6, #A3FF12; text #1E1B4B.",
        "Display: 'Syne', 'Michroma', or a bubbly rounded face; body: 'Inter'. Headlines with chrome gradient fill and 1 px white inner highlight.",
        "Floating windows and pill toolbars over the gradient. 8 px unit. Center-weighted hero with orbiting decorative stars.",
        "Pills and blobs (radius 999 px). Glossy highlight: linear-gradient(180deg, rgba(255,255,255,.8), transparent 50%). Soft colored glows 0 0 24px accent.",
        "Shimmer sweep on buttons (2 s loop, paused for reduced motion). Pop-in scale .9→1, 220 ms cubic-bezier(.34,1.56,.64,1).",
        ThemePreview(
            background=["#C9F0FF", "#F5D0FE"], surface="#FFFFFFB3", text="#1E1B4B", muted="#6B6BA3", accent="#FF2BD6", on_accent="#FFFFFF",
            border="#FFFFFF", border_width=1, radius=24, control_radius=999, shadow="#00E5FF66", shadow_blur=18, glow=True,
            heading_weight="heavy", extras=["#00E5FF", "#A3FF12"],
        ),
    ),
    Theme(
        "vaporwave",
        "Vaporwave",
        "neon-dusk retro computing with grid horizons.",
        "Background #1A0B2E; neon pink #FF71CE; cyan #01CDFE; mint #05FFA1; lavender #B967FF; sun gradient #FFB86C → #FF71CE. "
        "Text #F8F7FF; keep neon for accents and headings only.",
        "Display: 'Monoton', 'VT323' or a wide italic serif; body: 'IBM Plex Mono' 15 px. Optional full-width katakana as decoration only.",
        "Perspective grid floor at the bottom of hero sections; content in centered retro windows. 8 px unit.",
        "Radius 0–4 px window chrome with title bars. Neon glow text-shadow 0 0 8px currentColor. Scanline overlay at 4% opacity.",
        "Slow synth easing: 600–800 ms ease-in-out. Grid scrolls toward the viewer (paused for reduced motion). Hover = glow intensifies.",
        ThemePreview(
            background=["#1A0B2E", "#3B0F5C"], surface="#2A1450", text="#F8F7FF", muted="#B967FF", accent="#FF71CE", on_accent="#1A0B2E",
            border="#01CDFE", border_width=1, radius=2, control_radius=2, glow=True, font="mono", heading_weight="bold",
            decoration="grid", extras=["#01CDFE"],
        ),
    ),
    Theme(
        "e_ink",
        "E-Ink",
        "paper-like, calm, and readable, inspired by e-readers.",
        "Paper #F4F1EA; ink #1B1B1B; secondary #5C5C5C; rule #D6D2C4; single accent #2F4F4F. No pure white, no saturated color.",
        "Serif body: 'Literata', 'Iowan Old Style', Georgia, 18 px, line height 1.6, measure 60–72 characters. UI labels in 'Inter' 13 px.",
        "Single reading column, max width 680 px, wide margins. 8 px unit. Pagination or long scroll with clear section breaks.",
        "Radius 2 px. No shadows or gradients; 1 px rules in #D6D2C4. Dithered illustrations only.",
        "No animation. State changes are instant (simulates e-ink refresh). Optional 100 ms full-page fade on navigation.",
        ThemePreview(
            background=["#F4F1EA"], surface="#F4F1EA", text="#1B1B1B", muted="#5C5C5C", accent="#2F4F4F", on_accent="#F4F1EA",
            border="#D6D2C4", border_width=1, radius=2, control_radius=2, font="serif", heading_weight="semibold",
        ),
    ),
    Theme(
        "deformable",
        "Deformable",
        "squishy, elastic UI where elements stretch and morph under interaction.",
        "Background #FAFAFA (dark: #111113); blobs #7C3AED, #F97316, #10B981; text #18181B. Gradients flow between blob colors.",
        "'Clash Display', 'Space Grotesk' for headings 40–72 px; body 'Inter' 16 px. Variable fonts can animate weight on hover (400→700).",
        "Organic layout with blob-shaped containers; 8 px unit. Keep forms and text in calm rectangular regions.",
        "SVG blob shapes and radius morphing (border-radius 40% 60% 55% 45% / 50% 40% 60% 50%). Soft shadow 0 20px 40px rgba(124,58,237,.18).",
        "Spring physics (stiffness 300, damping 20): buttons squash to scaleX 1.08 / scaleY .92 on press, blobs morph over 4–8 s loops. "
        "Use Framer Motion or CSS @property transitions; respect prefers-reduced-motion.",
        ThemePreview(
            background=["#FAFAFA"], surface="#FFFFFF", text="#18181B", muted="#71717A", accent="#7C3AED", on_accent="#FFFFFF",
            border="#FFFFFF", radius=32, control_radius=999, shadow="#7C3AED2E", shadow_y=20, shadow_blur=40, heading_weight="heavy",
            decoration="blobs", extras=["#F97316", "#10B981"],
        ),
    ),
    Theme(
        "maximalism",
        "Maximalism",
        "more is more: rich color, layered pattern, oversized type, and dense overlapping composition.",
        "Base #FFF1E0; saturated set #FF3D7F (magenta), #FF8A00 (tangerine), #00B3A4 (jade), #5B2EFF (ultraviolet), #FFE14D (lemon); ink #1B0F2E. "
        "Each section gets its own background; pattern fills (stripes, dots, checkers) use two brand colors. Body text always sits on a solid panel at 4.5:1 or better.",
        "Display: 'Bricolage Grotesque', 'Anton', or a heavy condensed face at 64–120 px, mixing weights and italics inside one headline; body 'Inter' 16 px. "
        "Layer type over shapes and imagery; pair outlined and filled versions of the same word.",
        "Dense collage grid where elements break the grid: cards overlap by 16–40 px, stickers and badges sit on corners, marquee bands cross sections. "
        "8 px unit with tight 8–12 px gaps. Give every section one focal point so the density still reads.",
        "Mixed radii (0, 12 px, full) in the same view; 3 px ink outlines; stacked two-color offset shadows (4px 4px 0 magenta, 8px 8px 0 ultraviolet). Patterned fills on large surfaces.",
        "Energetic: marquee tickers, rotating stickers, scroll-triggered reveals 300–450 ms with overshoot. Freeze marquees and rotation for prefers-reduced-motion.",
        ThemePreview(
            background=["#FFF1E0"], surface="#FFFFFF", text="#1B0F2E", muted="#5B4A6B", accent="#FF3D7F", on_accent="#FFFFFF",
            border="#1B0F2E", border_width=3, radius=12, control_radius=999, shadow="#5B2EFF", shadow_x=6, shadow_y=6, heading_weight="heavy",
            hero=["#FF8A00", "#FF3D7F"], decoration="maximal", extras=["#FF8A00", "#00B3A4", "#5B2EFF", "#FFE14D"],
        ),
    ),
    Theme(
        "windows_98",
        "Windows 98",
        "late-90s desktop chrome: gray bevels, navy title bars, and pixel-precise controls.",
        "Desktop teal #008080; window face #C0C0C0; highlight #FFFFFF; shadow #808080; dark shadow #000000; title bar gradient #000080 → #1084D0 with white text; "
        "selection #000080 with white text. No other accent colors.",
        "'MS Sans Serif', 'Pixelated MS Sans Serif', Tahoma, Geneva at 11–12 px, weights 400 and 700 only; title bars bold 11 px. The 98.css font stack gives the most faithful result.",
        "Floating windows on the teal desktop, each with a title bar, menu bar, and status bar. 4 px unit; 6–8 px padding; controls on a strict grid; taskbar fixed at the bottom with a Start button.",
        "Square corners. Raised bevel: 1 px #FFFFFF top-left, 1 px #808080 plus 1 px #000000 bottom-right; inputs and lists use the inverse sunken bevel on white. "
        "Dotted 1 px focus rectangle. No shadows or gradients except the title bar. The 98.css library implements all of this.",
        "None beyond instant state changes; menus open without animation. Optional 150 ms outline 'zoom' when a window opens.",
        ThemePreview(
            background=["#008080"], surface="#C0C0C0", text="#000000", muted="#404040", accent="#000080", on_accent="#FFFFFF",
            border="#000000", border_width=1, bevel=True, font="system98", heading_weight="bold",
            nav_fill=["#000080", "#1084D0"], nav_text="#FFFFFF",
        ),
    ),
    Theme(
        "lofi",
        "Lo-Fi",
        "8-bit pixel art with a tiny palette and ordered dithering instead of gradients.",
        "Four-tone handheld palette #0F380F, #306230, #8BAC0F, #9BBC0F (or PICO-8's fixed 16 colors); nothing outside the palette. "
        "Replace every gradient with 2×2 or 4×4 Bayer dithering between neighboring tones.",
        "Pixel fonts at integer sizes only: 'Press Start 2P' for headings (8/16/24 px), 'VT323' or 'Silkscreen' for body at 16–20 px. "
        "Turn off font smoothing (-webkit-font-smoothing: none) and render images with image-rendering: pixelated.",
        "Everything snaps to an 8 px pixel grid; tile-based panels like a game HUD; scale assets by whole multiples (2x, 3x, 4x) only.",
        "No anti-aliased curves: square or stepped pixel corners; 2–4 px solid borders in the darkest tone; drop shadows are a hard 4 px block in the darkest tone. "
        "Icons are 16×16 sprites; photos get an ordered-dither filter.",
        "Frame-stepped animation at 8–12 fps with steps() easing; blinking cursors and sprite bob loops; no tweened easing. Pause loops for reduced motion.",
        ThemePreview(
            background=["#9BBC0F"], surface="#8BAC0F", text="#0F380F", muted="#306230", accent="#306230", on_accent="#9BBC0F",
            border="#0F380F", border_width=3, shadow="#0F380F", shadow_x=4, shadow_y=4, font="pixel", heading_weight="heavy", uppercase=True,
            decoration="dither", extras=["#306230"],
        ),
    ),
    Theme(
        "neo_nostalgia",
        "Neo-Nostalgia",
        "warm, familiar 70s–90s touches rebuilt with modern polish.",
        "Cream #F6EAD7; burnt orange #E4572E; mustard #F3A712; avocado #6A8D3A; teal #2A9D8F; espresso text #3B2416. "
        "Retro stripe bands (orange, mustard, teal) as accents; subtle film-grain noise at 4% over large surfaces.",
        "Display: 'Cooper Black', 'Recoleta', or 'Gloock', soft chunky serifs at 40–72 px; body 'DM Sans' 16 px. A script face ('Pacifico') for one-word stickers only.",
        "Modern 12-column grid (max 1200 px) with nostalgic artifacts layered in: polaroid-framed images, stripe dividers, rounded TV-screen panels. 8 px unit; roomy 24–32 px padding.",
        "Generous 16–28 px radius (TV-screen corners); 2 px espresso outlines on key cards; flat long shadows 0 6px 0 in mustard; sunburst and rainbow-stripe motifs.",
        "Warm and gentle: 250–400 ms ease-out, stickers rotate in slightly, optional VHS-style hover jitter. Respect prefers-reduced-motion.",
        ThemePreview(
            background=["#F6EAD7"], surface="#FFF8EC", text="#3B2416", muted="#7A5C45", accent="#E4572E", on_accent="#FFFFFF",
            border="#3B2416", border_width=2, radius=22, control_radius=999, shadow="#F3A712", shadow_y=6, font="serif", heading_weight="heavy",
            decoration="stripes", extras=["#E4572E", "#F3A712", "#2A9D8F"],
        ),
    ),
    Theme(
        "sketch",
        "Sketch Art",
        "hand-drawn notebook UI that looks sketched with a marker.",
        "Paper #FDFBF5 with faint blue rules #D6E4F0 and a red margin line #F4A6A6; graphite ink #2B2B2B; highlighter accent #FFE66D; secondary marker #4D96FF.",
        "'Kalam', 'Patrick Hand', or 'Caveat' for headings 28–48 px; body 'Patrick Hand' at 18 px; never more than two hand fonts. "
        "Long-form text can fall back to a neat face like 'Inter' when readability suffers.",
        "Notebook page: content sits on ruled lines with slightly imperfect alignment (±1–2 px offsets, ±1° rotation on cards). 8 px unit; arrows and doodles annotate key actions.",
        "Wobbly borders drawn with rough.js or SVG filters (feTurbulence + feDisplacementMap); 2 px graphite strokes drawn twice with a slight offset; "
        "highlighter fills behind selected items; no drop shadows, only scribbled underlines.",
        "Line-drawing reveals (stroke-dashoffset) 400–600 ms; hover wiggle ±1°. Respect prefers-reduced-motion.",
        ThemePreview(
            background=["#FDFBF5"], surface="#FDFBF5", text="#2B2B2B", muted="#6B6B6B", accent="#FFE66D", on_accent="#2B2B2B",
            border="#2B2B2B", border_width=2, radius=6, control_radius=6, border_style="rough", font="hand", heading_weight="bold",
            decoration="notebook", extras=["#D6E4F0", "#F4A6A6"],
        ),
    ),
    Theme(
        "cisco",
        "Cisco",
        "Cisco Code Exchange: soft navy–cyan aurora hero, Cisco Blue pills, and clean DevNet chrome.",
        "Page #F0F0F0 with cool tint #F8FDFF; surfaces #FFFFFF; ink #0D274D; muted #707273; Cisco Blue #0076D5 for primary actions and links; "
        "secondary navy #1E4471 for outlines and dark chrome; borders #D0D0D0; hero aurora #0D274D → #0076D5 with soft cyan glow #5EC8F2. "
        "Optional highlight #FFEA3C sparingly (badges only). Keep body text ≥4.5:1 on light panels.",
        "Sans everywhere: CiscoSans if available, else 'SF Pro', system-ui. Weights 400/600/700. "
        "Hero titles 36–56 px bold white on the aurora; body 15–16 px; chips and buttons sentence case, never all-caps.",
        "White top chrome, full-bleed aurora hero with centered search, then a dark (#0A0A0A) tile grid of ghost cards. "
        "8 px unit; generous 24–40 px section padding; search and filters dominate the first viewport.",
        "Pill controls (radius 999) for search, primary buttons, and filter chips; cards and tiles 16–24 px. "
        "1 px #D0D0D0 borders on light surfaces; ghost tiles use 1 px translucent white/blue strokes on black. Soft shadow 0 8px 24px rgba(13,39,77,0.12); glow on hero orbs, not hard offsets.",
        "Calm DevNet motion: 200–280 ms ease-out fades and soft scale on tile hover; hero orbs drift slowly. Respect prefers-reduced-motion (freeze orbs).",
        ThemePreview(
            background=["#F0F0F0", "#F8FDFF"], surface="#FFFFFF", text="#0D274D", muted="#707273", accent="#0076D5", on_accent="#FFFFFF",
            border="#D0D0D0", border_width=1, radius=16, control_radius=999,
            shadow="#0D274D1F", shadow_y=8, shadow_blur=24, glow=True, font="sans", heading_weight="bold",
            hero=["#0D274D", "#0076D5"], decoration="aurora", extras=["#5EC8F2", "#1E4471", "#0076D5"],
        ),
    ),
    Theme(
        "momentum",
        "Momentum",
        "Webex Momentum Design + Momentum UI: cyan primary, gray canvas, Inter, soft elevation, semantic tokens.",
        "Sources: current tokens in github.com/momentum-design/momentum-design (@momentum-design/tokens); classic component libs in "
        "github.com/momentum-design/momentum-ui (@momentum-ui/core, react, web-components — tokens/icons packages deprecated, migrate to @momentum-design/*). "
        "Stable light canvas: secondary #F7F7F7 / $md-gray-05–10, tertiary #EDEDED, solid primary #FFFFFF; text #1A1A1A / $md-gray-100 with muted #707070 ($md-gray-60); "
        "outline ≈ #00000075. Classic Momentum UI primary fill is cyan $md-blue-60 #007AA3 (hover $md-blue-70 #005E7D, pressed #064157) with light label — use this for filled CTAs and the brand accent; "
        "supporting ramp $md-blue-40 #07C1F5 → $md-blue-50 #00A0D1. Newer stable theme also offers near-black button.primary plus accent #1170CF for links/focus; prefer semantic "
        "--mds-color-theme-* (or legacy $md-*) over raw hex. Status: green #00AB50 / red #FF503C / mint #00D6A2. Dark: gray-100 canvas, white-alpha text. Optional glass white-alpha 40/60/80.",
        "Stack: Momentum, Inter, Arial, Helvetica Neue, Helvetica, sans-serif (@momentum-design/fonts; Inter replaced CiscoSansTT for product UI). "
        "16 px base, Major Third (1.25) rounded to 4 px. Roles: body (12/14/16), heading, headline; default body-midsize-medium (14/20, weight 500). Weights 400/500/700. Sentence case.",
        "Token spacing (pad/gap 4–16 px; 8 px control v-pad, 12 px h-pad). Build with Momentum UI components or @momentum-design/components; flat content on solid.primary/secondary; "
        "dialogs/popovers/toasts at elevation.3. Prefer semantic layout; stable or fluid density contracts.",
        "Radius: 2xs 2 / xs 4 / sm 8 / md 12 / lg 16 / full pill — cards sm–md, pills and avatars full. 1 px theme borders. "
        "Elevation.1 = 0 2px 8px rgba(0,0,0,0.2) resting cards; .2 hover; .3 overlays; .4 rare. Glass: background.glass.{light,medium,heavy} + blur as the soft alternative to hard shadows.",
        "Efficient, precise, responsive (Momentum motion): orientation over ornament; exits faster than entrances; smaller = faster; user-initiated snappy (motion.fast). "
        "Use --mds-motion-* durations (instant/fast/normal/relaxed/slow) and easing (standard/entrance/exit/linear). Respect prefers-reduced-motion.",
        ThemePreview(
            background=["#F7F7F7"], surface="#FFFFFF", text="#1A1A1A", muted="#707070", accent="#007AA3", on_accent="#FFFFFF",
            border="#00000075", border_width=1, radius=12, control_radius=999,
            shadow="#00000033", shadow_y=2, shadow_blur=8, font="sans", heading_weight="semibold",
            hero=["#005E7D", "#007AA3"], decoration="blobs", extras=["#C9F4FF", "#07C1F5", "#00A0D1"],
        ),
    ),
]

THEME_OPTIONS = [Opt(t.id, t.label, t.summary) for t in THEMES]
THEME_BY_ID = {t.id: t for t in THEMES}
