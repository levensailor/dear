import SwiftUI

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
    @Environment(\.bloodPalette) private var palette

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        content.background {
            shape
                .fill(Color(hex: palette.panel))
                .overlay(shape.strokeBorder(Color(hex: palette.line), lineWidth: 1))
        }
    }
}

extension View {
    /// Section fill. Text and controls stay opaque; only the pane color uses the chosen opacity.
    func dearSectionBackground(_ color: Color, pane: SectionPane, base: Double = 1) -> some View {
        modifier(DearSectionBackground(color: color, pane: pane, base: base))
    }

    /// Lets the wallpaper show through iPhone split-view columns.
    @ViewBuilder func dearClearNavigationBackground() -> some View {
        #if os(iOS)
        containerBackground(.clear, for: .navigation)
        #else
        self
        #endif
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
            .font(.system(size: 11, weight: chrome == .te ? .light : .semibold))
            .textCase(chrome == .te ? .lowercase : nil)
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
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let factor = SectionOpacity.factor(percent: settings.sectionOpacity, scope: settings.opacityScope, pane: .sidebar, reduceTransparency: reduceTransparency)
        content
            .background { glass(shape: shape, factor: factor) }
            .clipShape(shape)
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
