import SwiftUI

/// Warm wallpaper behind the frosted window. The panes sit on top of it.
struct LiquidBackdrop: View {
    var dark: Bool

    var body: some View {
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
        .accessibilityHidden(true)
    }
}

extension View {
    /// Frosted window over the wallpaper. Glass is the window chrome, not the note text.
    @ViewBuilder func glassWindow() -> some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        if #available(macOS 26, iOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }

    /// A paper pane inside the glass window: rounded, lightly lifted, readable.
    func paperCard(dark: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return clipShape(shape)
            .overlay(shape.strokeBorder(Color.white.opacity(dark ? 0.14 : 0.62), lineWidth: 1))
            .shadow(color: Color.black.opacity(dark ? 0.28 : 0.08), radius: 16, y: 6)
    }
}

struct PlateHeader: View {
    @Environment(\.dearTheme) private var theme
    var title: String

    var body: some View {
        Text(title)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(theme.secondaryColor)
            .padding(.top, 10)
            .padding(.bottom, 2)
    }
}

struct IndustrialPlate: ViewModifier {
    @Environment(\.dearTheme) private var theme
    var selected: Bool = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        content
            .background(theme.backgroundColor.opacity(theme.isDark ? 0.88 : 0.92), in: shape)
            .overlay(shape.strokeBorder(selected ? theme.accentColor.opacity(0.7) : theme.textColor.opacity(0.12), lineWidth: 1))
    }
}

extension View {
    func industrialPlate(selected: Bool = false) -> some View {
        modifier(IndustrialPlate(selected: selected))
    }

    /// Rounded paper card. The shadow stays on the plate so it does not reprint the title.
    func paperPlate() -> some View {
        modifier(PaperPlate())
    }
}

private struct PaperPlate: ViewModifier {
    @Environment(\.dearTheme) private var theme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        content.background {
            shape
                .fill(theme.backgroundColor)
                .overlay(shape.strokeBorder(theme.textColor.opacity(0.1), lineWidth: 1))
                .shadow(color: Color.black.opacity(0.08), radius: 12, y: 4)
        }
    }
}
