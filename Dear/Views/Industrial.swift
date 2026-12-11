import SwiftUI
import CoreGraphics
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// Grain and, on dark themes, CRT scanlines. Hits pass through.
struct IndustrialField: View {
    var dark: Bool

    var body: some View {
        ZStack {
            IndustrialTexture.image
                .resizable(resizingMode: .tile)
                .opacity(dark ? 0.1 : 0.07)
                .blendMode(dark ? .overlay : .multiply)
            if dark {
                Canvas { context, size in
                    var y: CGFloat = 0
                    while y < size.height {
                        context.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 2)), with: .color(.black.opacity(0.1)))
                        y += 4
                    }
                }
                .allowsHitTesting(false)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

enum IndustrialTexture {
    static let image: Image = {
        let width = 64
        let height = 64
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        var state: UInt32 = 0xC0FFEE
        for index in 0..<(width * height) {
            state = state &* 1664525 &+ 1013904223
            let value = UInt8((state >> 24) & 0xFF)
            let offset = index * 4
            pixels[offset] = value
            pixels[offset + 1] = value
            pixels[offset + 2] = value
            pixels[offset + 3] = 255
        }
        let rendered: CGImage? = pixels.withUnsafeMutableBytes { raw in
            let space = CGColorSpaceCreateDeviceRGB()
            let context = CGContext(
                data: raw.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
            return context?.makeImage()
        }
        #if canImport(AppKit)
        let picture = rendered.map { NSImage(cgImage: $0, size: NSSize(width: width, height: height)) } ?? NSImage()
        return Image(nsImage: picture)
        #else
        let picture = rendered.map { UIImage(cgImage: $0) } ?? UIImage()
        return Image(uiImage: picture)
        #endif
    }()
}

struct PlateHeader: View {
    @Environment(\.dearTheme) private var theme
    var title: String

    var body: some View {
        Text("[ \(title.uppercased()) ]")
            .font(.system(size: 11, weight: .bold, design: .monospaced))
            .tracking(1.6)
            .foregroundStyle(theme.accentColor)
            .padding(.top, 8)
    }
}

struct IndustrialPlate: ViewModifier {
    @Environment(\.dearTheme) private var theme
    var selected: Bool = false

    func body(content: Content) -> some View {
        content
            .background(theme.backgroundColor)
            .overlay(Rectangle().stroke(selected ? theme.accentColor : theme.textColor.opacity(0.45), lineWidth: selected ? 2 : 1))
    }
}

extension View {
    func industrialPlate(selected: Bool = false) -> some View {
        modifier(IndustrialPlate(selected: selected))
    }
}
