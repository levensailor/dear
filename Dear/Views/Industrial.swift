import SwiftUI
#if canImport(AppKit)
import AppKit
#endif

// Physical cues belong to the component, not to the chosen accent or color scheme.
extension ChromeStyle {
    var geometry: (action: CGFloat, field: CGFloat, row: CGFloat, tile: CGFloat) {
        switch self {
        case .liquid:      (12, 10, 8, 16)
        case .blood:       (4, 3, 0, 3)
        case .te:          (2, 2, 2, 22)
        case .cisco:       (7, 5, 4, 8)
        case .duolingo:    (14, 12, 12, 16)
        case .playstation: (100, 4, 4, 9)
        case .brutalism:   (0, 0, 0, 0)
        case .bento:       (10, 9, 8, 18)
        case .huggingface: (7, 6, 5, 9)
        case .miro:        (8, 5, 5, 6)
        case .nike:        (100, 3, 0, 0)
        }
    }

    var inverseRows: Bool { self == .brutalism || self == .nike }
    var ruleWidth: CGFloat { self == .brutalism || self == .duolingo ? 2 : 1 }
    var boardRadius: CGFloat { self == .te ? 3 : geometry.tile }
}

extension View {
    /// Leave system buttons (including toolbar and form defaults) alone in Liquid Glass.
    func designPrimaryButton() -> some View { modifier(DesignAction(kind: .primary, native: .prominent)) }
    func designSecondaryButton() -> some View { modifier(DesignAction(kind: .secondary, native: .bordered)) }
    func designToolButton() -> some View { modifier(DesignAction(kind: .tool, native: .plain)) }
    func designCommitment() -> some View { modifier(DesignAction(kind: .primary, native: .automatic)) }
    func designAlternative() -> some View { modifier(DesignAction(kind: .secondary, native: .automatic)) }
    func designPromotedButton() -> some View { modifier(DesignAction(kind: .primary, native: .bordered)) }

    func designButtonFace(primary: Bool, pressed: Bool) -> some View {
        modifier(ActionFace(kind: primary ? .primary : .secondary, pressed: pressed))
    }
    func designBadge(due: Bool) -> some View { modifier(DesignBadge(due: due)) }

    /// The stock field remains responsible for input, focus traversal, secure entry and submission.
    func designField(focus: FocusState<Bool>.Binding? = nil, native: NativeField = .rounded) -> some View {
        modifier(DesignField(focus: focus, native: native))
    }

    func designRow(selected: Bool) -> some View { modifier(DesignRow(selected: selected)) }
    func designTile(selected: Bool = false) -> some View { modifier(DesignTile(selected: selected)) }
    func designPane(_ pane: SectionPane, divider: Bool = false) -> some View {
        modifier(DesignPane(pane: pane, divider: divider))
    }
    func designBand(status: Bool = false) -> some View { modifier(DesignBand(status: status)) }
    func designTab(active: Bool) -> some View { modifier(DesignTab(active: active)) }
}

private enum ActionKind { case primary, secondary, tool }
private enum NativeAction { case automatic, plain, bordered, prominent }

private struct DesignAction: ViewModifier {
    @Environment(\.dearChrome) private var chrome
    let kind: ActionKind
    let native: NativeAction

    func body(content: Content) -> some View {
        if chrome.flat {
            content.buttonStyle(ProfileButtonStyle(kind: kind))
        } else {
            switch native {
            case .automatic: content
            case .plain: content.buttonStyle(.plain)
            case .bordered: content.buttonStyle(.bordered)
            case .prominent: content.buttonStyle(.borderedProminent)
            }
        }
    }
}

/// The native Button owns activation and cancellation. Only the drawn layers change on press.
private struct ProfileButtonStyle: ButtonStyle {
    let kind: ActionKind
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(ActionFace(kind: kind, pressed: configuration.isPressed))
    }
}

private struct ActionFace: ViewModifier {
    @Environment(\.dearChrome) private var chrome
    @Environment(\.bloodPalette) private var palette
    @Environment(\.dearTheme) private var theme
    @Environment(\.controlSize) private var size
    @Environment(\.isEnabled) private var enabled
    @Environment(\.isFocused) private var focused
    @State private var hovered = false
    let kind: ActionKind
    let pressed: Bool

    func body(content: Content) -> some View {
        let tool = kind == .tool
        let primary = kind == .primary
        let compact = size == .small || size == .mini
        let radius = tool ? chrome.geometry.field : chrome.geometry.action
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let active = enabled && pressed
        let reverse = active && (chrome == .te || chrome == .brutalism)
        let fill = Color(hex: primary ? palette.button : palette.paper)
        let darkBand = tool && chrome == .playstation && !theme.isDark
        let ink = darkBand ? theme.backgroundColor : Color(hex: primary ? palette.buttonText : palette.ink)
        let raised = chrome == .duolingo && primary && enabled
        let hardPress = active && (chrome == .huggingface || chrome == .miro)
        let edge = Color(hex: chrome == .brutalism || hardPress ? palette.ink : palette.muted)
        let outline = hardPress || reverse || kind == .secondary || (primary && chrome == .brutalism)
        content
            .fontWeight(tool ? nil : .semibold)
            .foregroundStyle(reverse ? fill : ink)
            .padding(.horizontal, tool ? 0 : compact ? 8 : 13)
            .padding(.vertical, tool ? 0 : compact ? 4 : 7)
            #if os(iOS)
            .frame(minWidth: tool ? 44 : nil, minHeight: compact ? 32 : 44)
            #else
            .frame(minWidth: tool ? 28 : nil, minHeight: tool ? 28 : nil)
            #endif
            .contentShape(Rectangle())
            .background {
                if raised && !active {
                    shape.fill(Color(hex: palette.ink)).offset(y: 3)
                }
                shape.fill(reverse ? ink : tool ? Color.clear : fill)
                if !reverse && !hardPress && enabled && (hovered || active) {
                    shape.fill(primary ? Color.black.opacity(active ? 0.16 : 0.07) : ink.opacity(active ? 0.15 : 0.07))
                }
                if outline {
                    shape.strokeBorder(edge, lineWidth: hardPress ? 2 : chrome.ruleWidth)
                }
            }
            .overlay { FocusOutline(visible: focused && enabled, radius: radius) }
            .opacity(enabled ? 1 : 0.5)
            .onHover { hovered = $0 }
    }
}

private struct DesignBadge: ViewModifier {
    @Environment(\.dearChrome) private var chrome
    @Environment(\.dearTheme) private var theme
    @Environment(\.bloodPalette) private var palette
    let due: Bool

    func body(content: Content) -> some View {
        let fill = chrome.flat ? Color(hex: palette.button) : theme.accentColor
        let ink = chrome.flat ? Color(hex: palette.buttonText) : theme.backgroundColor
        let shape = RoundedRectangle(cornerRadius: chrome.flat ? chrome.geometry.field : 100, style: .continuous)
        content.foregroundStyle(due ? ink : theme.textColor)
            .padding(.horizontal, 7)
            .padding(.vertical, 3)
            .background(shape.fill(due ? fill : theme.backgroundColor.opacity(0.8)))
            .overlay(shape.strokeBorder(due ? fill : theme.textColor.opacity(0.15), lineWidth: 1))
    }
}

private struct FocusOutline: View {
    @Environment(\.dearChrome) private var chrome
    @Environment(\.dearTheme) private var theme
    let visible: Bool
    let radius: CGFloat

    var body: some View {
        if visible && chrome.flat {
            let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
            let inset = chrome == .blood
            let double = chrome == .playstation || chrome == .cisco
            ZStack {
                shape.strokeBorder(theme.backgroundColor, lineWidth: double ? 5 : 3)
                if double { shape.strokeBorder(theme.textColor, lineWidth: 1).padding(3) }
                shape.strokeBorder(chrome == .te || chrome == .brutalism ? theme.textColor : theme.accentInk, lineWidth: 2)
            }
            .padding(inset ? 2 : double ? -5 : -3)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

enum NativeField { case plain, rounded, setup, name }

private struct DesignField: ViewModifier {
    @Environment(\.dearChrome) private var chrome
    @Environment(\.dearTheme) private var theme
    @Environment(\.bloodPalette) private var palette
    @FocusState private var localFocus: Bool
    let focus: FocusState<Bool>.Binding?
    let native: NativeField

    func body(content: Content) -> some View {
        let binding = focus ?? $localFocus
        if chrome.flat {
            let inset = chrome == .te || chrome == .bento
            let shape = RoundedRectangle(cornerRadius: chrome.geometry.field, style: .continuous)
            content.textFieldStyle(.plain)
                .focused(binding)
                .foregroundStyle(theme.textColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(shape.fill(Color(hex: inset ? palette.hover : palette.paper)))
                .overlay(shape.strokeBorder(inset ? theme.secondaryColor.opacity(0.45) : theme.secondaryColor, lineWidth: chrome.ruleWidth))
                .overlay { FocusOutline(visible: binding.wrappedValue, radius: chrome.geometry.field) }
        } else {
            switch native {
            case .plain: content.textFieldStyle(.plain).focused(binding)
            case .rounded: content.textFieldStyle(.roundedBorder).focused(binding)
            case .name, .setup:
                content.textFieldStyle(.plain)
                    .focused(binding)
                    .padding(native == .setup ? 8 : 10)
                    .overlay(Rectangle().stroke(native == .setup ? Color.primary.opacity(0.55) : theme.textColor, lineWidth: 1))
            }
        }
    }
}

/// Native List still owns tags, multi-selection, keyboard navigation and drag gestures.
private struct DesignRow: ViewModifier {
    @Environment(\.dearChrome) private var chrome
    @Environment(\.dearTheme) private var theme
    @Environment(\.bloodPalette) private var palette
    @Environment(\.isFocused) private var focused
    @State private var hovered = false
    let selected: Bool
    var sidebar = false

    func body(content: Content) -> some View {
        if chrome.flat {
            let inverse = !sidebar && chrome.inverseRows && selected
            let shape = Rectangle()
            let ink = inverse ? theme.backgroundColor : theme.textColor
            let symbol = chrome == .duolingo || (selected && (chrome == .te || chrome == .cisco))
            content
                .symbolVariant(symbol || chrome == .nike ? .fill : .none)
                .foregroundStyle(ink, inverse ? ink : theme.secondaryColor)
                .tint(inverse ? ink : theme.accentInk)
                .underline(hovered && chrome.inverseRows && !sidebar)
                .padding(.horizontal, chrome == .huggingface ? 14 : 8)
                .padding(.vertical, 5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .background { rowBackground }
                .overlay(alignment: .leading) {
                    if selected && !sidebar { marker(shape).allowsHitTesting(false).accessibilityHidden(true) }
                }
                .overlay(alignment: .bottom) {
                    if chrome == .huggingface { Rectangle().fill(Color(hex: palette.line)).frame(height: 1) }
                }
                .overlay { FocusOutline(visible: focused, radius: chrome.geometry.row) }
                .onHover { hovered = $0 }
                .accessibilityAddTraits(selected ? .isSelected : [])
                .listRowBackground(rowBackground)
        } else { content }
    }

    @ViewBuilder private var rowBackground: some View {
        if sidebar && selected {
            ZStack {
                Color(hex: palette.panel)
                Color(hex: palette.ink).opacity(0.13)
            }
        } else if sidebar && hovered {
            Color(hex: palette.hover)
        } else if selected {
            Color(hex: palette.selected)
        } else if hovered && !chrome.inverseRows {
            Color(hex: palette.hover)
        } else {
            Color.clear
        }
    }

    @ViewBuilder private func marker(_ shape: Rectangle) -> some View {
        switch chrome {
        case .blood, .cisco, .bento:
            Capsule().fill(theme.accentInk).frame(width: chrome == .cisco ? 5 : 3)
                .padding(.vertical, chrome == .bento ? 5 : 0)
        case .te:
            shape.strokeBorder(theme.textColor, lineWidth: 1)
        case .duolingo:
            shape.strokeBorder(theme.accentInk, lineWidth: 2)
                .overlay(alignment: .leading) { Circle().fill(theme.accentInk).frame(width: 6, height: 6) }
        case .playstation:
            VStack(spacing: 0) { Spacer(minLength: 0); Rectangle().fill(theme.accentInk).frame(height: 3) }
        case .huggingface:
            Image(systemName: "bookmark.fill").font(.caption2).foregroundStyle(theme.accentInk).padding(.leading, 2)
        case .miro:
            shape.strokeBorder(theme.accentInk, lineWidth: 2)
        case .liquid, .brutalism, .nike: EmptyView()
        }
    }
}

private struct DesignTile: ViewModifier {
    @Environment(\.dearChrome) private var chrome
    @Environment(\.bloodPalette) private var palette
    @Environment(\.dearTheme) private var theme
    @Environment(\.isFocused) private var focused
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false
    let selected: Bool

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: chrome.geometry.tile, style: .continuous)
        let highlight = selected || (chrome == .playstation && hovered)
        let edge = highlight ? theme.accentInk : Color(hex: palette.line)
        content.background {
            shape.fill(Color(hex: chrome == .te ? palette.hover : palette.panel))
                .shadow(color: .black.opacity(chrome == .playstation && focused && !reduceMotion ? 0.16 : 0), radius: 8, y: 3)
            if highlight || (chrome != .te && chrome != .nike) {
                shape.strokeBorder(edge, lineWidth: highlight ? 2 : chrome.ruleWidth)
            }
        }
        .overlay { FocusOutline(visible: focused, radius: chrome.geometry.tile) }
        .onHover { if chrome == .playstation { hovered = $0 } }
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct DesignPane: ViewModifier {
    @Environment(\.dearChrome) private var chrome
    @Environment(\.bloodPalette) private var palette
    @Environment(\.dearEdgeToEdge) private var edgeToEdge
    let pane: SectionPane
    let divider: Bool

    func body(content: Content) -> some View {
        let module = chrome == .bento && !edgeToEdge
        let shape = WindowShape(radius: module ? chrome.geometry.tile : 0, open: edgeToEdge)
        let line = Color(hex: palette.line)
        content
            .dearSectionBackground(Color(hex: pane == .sidebar ? palette.panel : pane == .editor ? palette.editor : palette.paper), pane: pane)
            .clipShape(shape)
            .overlay(alignment: .trailing) {
                if module { RoundedRectangle(cornerRadius: chrome.geometry.tile, style: .continuous).strokeBorder(Color(hex: palette.ink).opacity(0.22), lineWidth: 1) }
                else if divider { Rectangle().fill(line).frame(width: chrome.ruleWidth) }
            }
            .padding(module ? 5 : 0)
    }
}

private struct DesignBand: ViewModifier {
    @Environment(\.dearChrome) private var chrome
    @Environment(\.dearTheme) private var theme
    @Environment(\.bloodPalette) private var palette
    let status: Bool

    func body(content: Content) -> some View {
        let reverse = chrome == .playstation && !theme.isDark
        let line = Color(hex: palette.line)
        let ink = reverse ? theme.backgroundColor : theme.textColor
        content
            .foregroundStyle(status && !reverse ? theme.secondaryColor : ink)
            .dearSectionBackground(reverse ? theme.textColor : Color(hex: palette.bar), pane: .sidebar)
            .overlay(alignment: status ? .top : .bottom) {
                Rectangle().fill(chrome == .miro ? theme.accentInk : line).frame(height: chrome.ruleWidth)
            }
    }
}

private struct DesignTab: ViewModifier {
    @Environment(\.dearChrome) private var chrome
    @Environment(\.dearTheme) private var theme
    let active: Bool
    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            if active && chrome.flat {
                Rectangle().fill(theme.accentInk).frame(height: chrome == .playstation ? 4 : 2)
                    .allowsHitTesting(false)
            }
        }
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

/// Warm wallpaper behind the frosted window. The panes sit on top of it.
/// Opacity fades this canvas with the other layers so the computer background can show through.
struct LiquidBackdrop: View {
    var dark: Bool
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    var body: some View {
        let factor = SectionOpacity.factor(percent: settings.sectionOpacity, scope: settings.opacityScope, pane: .sidebar, reduceTransparency: reduceTransparency)
        ZStack {
            LinearGradient(
                colors: dark
                    ? [Color(hex: "241C45"), Color(hex: "1E3A8A"), Color(hex: "7C2D12")]
                    : [Color(hex: "FF8D42"), Color(hex: "6A78F0"), Color(hex: "FF6A45")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(colors: [Color(hex: dark ? "312E81" : "FFB067").opacity(0.95), .clear], center: .topLeading, startRadius: 40, endRadius: 560)
            RadialGradient(colors: [Color(hex: dark ? "1D4ED8" : "6D86FF").opacity(0.9), .clear], center: .topTrailing, startRadius: 20, endRadius: 520)
            RadialGradient(colors: [Color(hex: dark ? "9A3412" : "FF7B52").opacity(0.85), .clear], center: .bottomTrailing, startRadius: 10, endRadius: 480)
            RadialGradient(colors: [Color(hex: dark ? "6D28D9" : "C9A6FF").opacity(0.75), .clear], center: .bottomLeading, startRadius: 10, endRadius: 420)
        }
        .opacity(factor)
        .accessibilityHidden(true)
    }
}

extension View {
    /// Frosted window over the wallpaper. Glass is the window chrome, not the note text.
    func glassWindow() -> some View {
        modifier(GlassWindow())
    }

    /// A paper pane inside the glass window: rounded, lightly lifted, readable.
    func paperCard(dark: Bool) -> some View {
        modifier(PaperCard(dark: dark))
    }
}

extension View {
    /// Flat Blood window: no wallpaper, no glass, hairline edges.
    func bloodWindow() -> some View {
        modifier(BloodWindow())
    }

    /// A Blood pane: panel or paper fill, 1 pt hairline, no lift.
    func bloodCard() -> some View {
        modifier(BloodCard())
    }

    func bloodPlate() -> some View {
        modifier(BloodPlate())
    }
}

private struct BloodWindow: ViewModifier {
    @Environment(\.bloodPalette) private var palette
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let factor = SectionOpacity.factor(percent: settings.sectionOpacity, scope: settings.opacityScope, pane: .sidebar, reduceTransparency: reduceTransparency)
        content.background(Color(hex: palette.bar).opacity(factor))
    }
}

private struct BloodCard: ViewModifier {
    @Environment(\.bloodPalette) private var palette

    func body(content: Content) -> some View {
        content
            .background(Color(hex: palette.paper))
            .overlay(Rectangle().strokeBorder(Color(hex: palette.line), lineWidth: 1))
    }
}

private struct BloodPlate: ViewModifier {
    func body(content: Content) -> some View {
        content.designTile()
    }
}

extension View {
    /// Section fill. Text and controls stay opaque; only the pane color uses the chosen opacity.
    func dearSectionBackground(_ color: Color, pane: SectionPane, base: Double = 1) -> some View {
        modifier(DearSectionBackground(color: color, pane: pane, base: base))
    }

    /// The solid page behind an edge-to-edge column. An iPhone has no desktop to reveal, so a faded section shows the
    /// wallpaper over the theme's own color, and text keeps its contrast at the lowest opacity.
    func edgeToEdgePage() -> some View { modifier(EdgeToEdgePage()) }

    /// Full-width rows on an edge-to-edge screen. Elsewhere the list keeps its platform style.
    func edgeToEdgeList() -> some View { modifier(EdgeToEdgeList()) }

    /// Side margins for a row or section header in an `edgeToEdgeList`.
    func edgeToEdgeRow(header: Bool = false) -> some View { modifier(EdgeToEdgeRow(header: header)) }

    /// Removes the system color a plain list draws behind a row. Rows with their own plate do not use this.
    func edgeToEdgeClearRow() -> some View { modifier(EdgeToEdgeClearRow()) }

    /// A sidebar or project row. The plain list would draw the system color behind it, so it draws its own.
    func menuRow(selected: Bool, sidebar: Bool = false) -> some View { modifier(MenuRow(selected: selected, sidebar: sidebar)) }

    /// Turns off the AppKit list selection so the row keeps its own plate on every design system.
    func hideMacListSelection() -> some View {
        #if os(macOS)
        background(MacListSelectionHider())
            .onReceive(NotificationCenter.default.publisher(for: NSTableView.selectionDidChangeNotification)) { note in
                (note.object as? NSTableView)?.selectionHighlightStyle = .none
            }
            .onReceive(NotificationCenter.default.publisher(for: NSTableView.selectionIsChangingNotification)) { note in
                (note.object as? NSTableView)?.selectionHighlightStyle = .none
            }
        #else
        self
        #endif
    }

    /// Side margin for the note title and the strips around the note.
    func noteMargin() -> some View { modifier(NoteMargin()) }

    /// Keeps rows readable as they scroll behind the bottom controls and the home indicator.
    func edgeToEdgeBar() -> some View { modifier(EdgeToEdgeBar()) }

    /// Lets the wallpaper show through iPhone split-view columns.
    @ViewBuilder func dearClearNavigationBackground() -> some View {
        #if os(iOS)
        containerBackground(.clear, for: .navigation)
        #else
        self
        #endif
    }
}

extension EnvironmentValues {
    /// True on an iPhone, and in an iPad window narrow enough for the iPhone layout: sections fill the screen under the
    /// status bar and home indicator instead of sitting in a floating window.
    @Entry var dearEdgeToEdge = false
}

enum EdgeToEdge {
    static let margin: CGFloat = 20
}

/// The window outline. An open one reaches past the view, so a section's color can run under the system bars. It is one
/// shape rather than two branches, so resizing an iPad window does not rebuild the columns.
private struct WindowShape: Shape {
    var radius: CGFloat
    var open: Bool

    func path(in rect: CGRect) -> Path {
        if open { return Path(rect.insetBy(dx: -400, dy: -400)) }
        return RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
    }
}

private struct EdgeToEdgePage: ViewModifier {
    @Environment(\.dearEdgeToEdge) private var edgeToEdge
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome

    func body(content: Content) -> some View {
        content.background {
            if edgeToEdge {
                ZStack {
                    theme.backgroundColor
                    if !chrome.flat { LiquidBackdrop(dark: theme.isDark) }
                }
                .ignoresSafeArea()
            }
        }
    }
}

private struct EdgeToEdgeList: ViewModifier {
    @Environment(\.dearEdgeToEdge) private var edgeToEdge

    func body(content: Content) -> some View {
        if edgeToEdge {
            content.listStyle(.plain).scrollContentBackground(.hidden)
        } else {
            content
        }
    }
}

private struct EdgeToEdgeRow: ViewModifier {
    @Environment(\.dearEdgeToEdge) private var edgeToEdge
    @Environment(\.dearChrome) private var chrome
    let header: Bool

    func body(content: Content) -> some View {
        // The flat looks already pad each row by 8 points inside its selection plate.
        // Row plates fill the full height, so the highlight has no gap above or below.
        let side: CGFloat = edgeToEdge ? (chrome.flat && !header ? EdgeToEdge.margin - 8 : EdgeToEdge.margin) : 0
        let vertical: CGFloat = header ? 4 : 0
        content.listRowInsets(EdgeInsets(top: vertical, leading: side, bottom: vertical, trailing: side))
    }
}

private struct EdgeToEdgeClearRow: ViewModifier {
    @Environment(\.dearEdgeToEdge) private var edgeToEdge

    func body(content: Content) -> some View {
        content.listRowBackground(edgeToEdge ? Color.clear : nil)
    }
}

private struct MenuRow: ViewModifier {
    @Environment(\.dearChrome) private var chrome
    @Environment(\.dearTheme) private var theme
    @State private var hovered = false
    let selected: Bool
    var sidebar = false

    func body(content: Content) -> some View {
        if chrome.flat {
            content.modifier(DesignRow(selected: selected, sidebar: sidebar)).focusEffectDisabled().edgeToEdgeRow()
        } else {
            content
                .foregroundStyle(theme.textColor)
                .focusEffectDisabled()
                .edgeToEdgeRow()
                .onHover { hovered = $0 }
                .listRowBackground(plate)
        }
    }

    @ViewBuilder private var plate: some View {
        if sidebar {
            if selected {
                ZStack {
                    theme.sidebarColor
                    theme.textColor.opacity(0.12)
                }
            } else if hovered {
                ZStack {
                    theme.sidebarColor
                    theme.textColor.opacity(0.07)
                }
            } else {
                Color.clear
            }
        } else if selected {
            ZStack {
                theme.sidebarColor
                theme.accentColor.opacity(0.18)
            }
        } else {
            Color.clear
        }
    }
}

private struct NoteMargin: ViewModifier {
    @Environment(\.dearEdgeToEdge) private var edgeToEdge

    func body(content: Content) -> some View {
        content.padding(.horizontal, edgeToEdge ? EdgeToEdge.margin : 16)
    }
}

private struct EdgeToEdgeBar: ViewModifier {
    @Environment(\.dearEdgeToEdge) private var edgeToEdge
    @Environment(\.dearChrome) private var chrome
    @Environment(\.dearTheme) private var theme

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, edgeToEdge ? 10 : 0)
            .background {
                if edgeToEdge {
                    Rectangle()
                        .fill(chrome.flat ? AnyShapeStyle(theme.sidebarColor) : AnyShapeStyle(.bar))
                        .ignoresSafeArea()
                }
            }
    }
}

private struct DearSectionBackground: ViewModifier {
    @Environment(AppSettings.self) private var settings
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    var color: Color
    var pane: SectionPane
    var base: Double

    func body(content: Content) -> some View {
        let factor = SectionOpacity.factor(percent: settings.sectionOpacity, scope: settings.opacityScope, pane: pane, reduceTransparency: reduceTransparency)
        content.background(color.opacity(base * factor))
    }
}

struct PlateHeader: View {
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome
    var title: String

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: chrome == .te ? .regular : .semibold))
            .textCase(nil)
            .foregroundStyle(theme.secondaryColor)
            .padding(.top, 10)
            .padding(.bottom, 2)
    }
}

extension View {
    /// Rounded paper card. The shadow stays on the plate so it does not reprint the title.
    func paperPlate() -> some View {
        modifier(PaperPlate())
    }
}

/// Liquid Glass chrome. Opacity fades the glass with the menu, including Menu only.
private struct GlassWindow: ViewModifier {
    @Environment(AppSettings.self) private var settings
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearEdgeToEdge) private var edgeToEdge
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let factor = SectionOpacity.factor(percent: settings.sectionOpacity, scope: settings.opacityScope, pane: .sidebar, reduceTransparency: reduceTransparency)
        content
            .background { if !edgeToEdge { glass(shape: shape, factor: factor) } }
            .clipShape(WindowShape(radius: 22, open: edgeToEdge))
    }

    @ViewBuilder private func glass(shape: RoundedRectangle, factor: Double) -> some View {
        if reduceTransparency {
            shape.fill(theme.backgroundColor)
        } else if #available(macOS 26, iOS 26, *) {
            shape
                .fill(theme.backgroundColor.opacity(0.22 * factor))
                .glassEffect(.regular.tint(theme.backgroundColor.opacity(0.28 * factor)), in: shape)
        } else {
            shape.fill(.regularMaterial).opacity(factor)
        }
    }
}

private struct PaperCard: ViewModifier {
    @Environment(\.dearChrome) private var chrome
    var dark: Bool

    func body(content: Content) -> some View {
        if chrome.flat {
            content.bloodCard()
        } else {
            let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
            content.clipShape(shape)
                .overlay(shape.strokeBorder(Color.white.opacity(dark ? 0.14 : 0.62), lineWidth: 1))
                .shadow(color: Color.black.opacity(dark ? 0.28 : 0.08), radius: 16, y: 6)
        }
    }
}

private struct PaperPlate: ViewModifier {
    @Environment(\.dearTheme) private var theme
    @Environment(\.dearChrome) private var chrome

    func body(content: Content) -> some View {
        if chrome.flat {
            content.bloodPlate()
        } else {
            let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
            content.background {
                shape
                    .fill(theme.backgroundColor)
                    .overlay(shape.strokeBorder(theme.textColor.opacity(0.1), lineWidth: 1))
                    .shadow(color: Color.black.opacity(0.08), radius: 12, y: 4)
            }
        }
    }
}

#if os(macOS)
/// Finds the AppKit table behind a SwiftUI List and turns off the system selection fill.
private struct MacListSelectionHider: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ nsView: NSView, context: Context) { (nsView as? Probe)?.hideSelection() }

    final class Probe: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            hideSelection()
        }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            hideSelection()
        }

        override func layout() {
            super.layout()
            hideSelection()
        }

        func hideSelection() {
            let apply = { [weak self] in
                guard let self else { return }
                for table in self.tables() { table.selectionHighlightStyle = .none }
            }
            apply()
            DispatchQueue.main.async(execute: apply)
        }

        private func tables() -> [NSTableView] {
            var found: [NSTableView] = []
            if let table = enclosingScrollView?.documentView as? NSTableView { found.append(table) }
            var node: NSView? = self
            var depth = 0
            while let current = node, depth < 10 {
                collectTables(in: current, into: &found)
                node = current.superview
                depth += 1
            }
            if let root = window?.contentView { collectTables(in: root, into: &found) }
            return found
        }

        private func collectTables(in view: NSView, into found: inout [NSTableView]) {
            if let table = view as? NSTableView, !found.contains(where: { $0 === table }) {
                found.append(table)
            }
            if let scroll = view as? NSScrollView, let table = scroll.documentView as? NSTableView, !found.contains(where: { $0 === table }) {
                found.append(table)
            }
            for child in view.subviews { collectTables(in: child, into: &found) }
        }
    }
}
#endif
