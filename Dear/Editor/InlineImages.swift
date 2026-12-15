import SwiftUI
import ImageIO
#if canImport(AppKit)
import AppKit
#else
import UIKit
#endif

/// Pictures drawn under `![](assets/…)` lines in the editor (TextKit 2). The line keeps its text; its paragraph
/// gets bottom spacing as tall as the picture, and `ImageLayoutFragment` draws the picture in that space.
final class InlineImages: NSObject, NSTextLayoutManagerDelegate {
    /// Image files of the note being edited, by lowercased file name.
    var files: [String: URL] = [:]
    /// Called on the main thread when a picture finishes loading, to redraw it.
    var onLoaded: (() -> Void)?
    /// The layout manager's earlier delegate, if the text view had set one; asked for other paragraphs.
    weak var next: NSTextLayoutManagerDelegate?
    /// The text width the spacing was last worked out for.
    private(set) var width: CGFloat = 0

    static let maxHeight: CGFloat = 420
    static let gap: CGFloat = 8

    private var natural: [URL: CGSize] = [:]
    private var images: [String: CGImage] = [:]
    private var loading: Set<String> = []

    func url(for name: String) -> URL? { files[name.lowercased()] }

    /// The size a picture is shown at: its own size in points, shrunk to fit the width and the height cap.
    static func fit(_ size: CGSize, width: CGFloat, maxHeight: CGFloat = maxHeight) -> CGSize {
        guard size.width > 0, size.height > 0, width > 0 else { return .zero }
        var w = min(size.width, width)
        var h = w * size.height / size.width
        if h > maxHeight { h = maxHeight; w = h * size.width / size.height }
        return CGSize(width: w.rounded(), height: h.rounded())
    }

    /// Reads a picture's size from its header (cheap), in points, honoring its DPI and rotation.
    static func naturalSize(_ url: URL) -> CGSize? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? CGFloat, let h = p[kCGImagePropertyPixelHeight] as? CGFloat else { return nil }
        let dpi = (p[kCGImagePropertyDPIWidth] as? CGFloat).flatMap { $0 > 0 ? $0 : nil } ?? 72
        let scale = 72 / dpi
        let turned = ((p[kCGImagePropertyOrientation] as? Int) ?? 1) >= 5
        return turned ? CGSize(width: h * scale, height: w * scale) : CGSize(width: w * scale, height: h * scale)
    }

    static func decode(_ url: URL, maxPixel: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceShouldCacheImmediately: true,
                                     kCGImageSourceThumbnailMaxPixelSize: maxPixel]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    /// The size the named picture is shown at, or nil when its file isn't here (yet) or can't be read.
    func displaySize(for name: String, width: CGFloat) -> CGSize? {
        guard let url = url(for: name) else { return nil }
        if natural[url] == nil, let s = Self.naturalSize(url) { natural[url] = s }
        guard let n = natural[url] else { return nil }
        let s = Self.fit(n, width: width)
        return s == .zero ? nil : s
    }

    /// Gives each picture line bottom spacing for its picture, and starts loading pictures not yet decoded.
    /// Call inside `beginEditing`/`endEditing`, after the highlighter has tagged the lines.
    func applySpacing(to storage: NSTextStorage, in range: NSRange? = nil, width: CGFloat) {
        self.width = width
        let ns = storage.string as NSString
        let target = range.map { ns.lineRange(for: $0) } ?? NSRange(location: 0, length: ns.length)
        guard target.length > 0 else { return }
        storage.enumerateAttribute(.dearImage, in: target) { value, run, _ in
            guard let name = value as? String else { return }
            let size = displaySize(for: name, width: width)
            let spacing = size.map { $0.height + 2 * Self.gap } ?? 0
            let para = ns.paragraphRange(for: run)
            let current = storage.attribute(.paragraphStyle, at: para.location, effectiveRange: nil) as? NSParagraphStyle
            if abs((current?.paragraphSpacing ?? 0) - spacing) > 0.5 {
                let p = (current?.mutableCopy() as? NSMutableParagraphStyle) ?? NSMutableParagraphStyle()
                p.paragraphSpacing = spacing
                storage.addAttribute(.paragraphStyle, value: p, range: para)
            }
            if let size, let url = url(for: name) { request(url, size: size) }
        }
    }

    private static var scale: CGFloat {
        #if canImport(AppKit)
        NSScreen.main?.backingScaleFactor ?? 2
        #else
        UITraitCollection.current.displayScale > 0 ? UITraitCollection.current.displayScale : 2
        #endif
    }

    /// Pixel sizes come in steps so a small width change reuses the decoded picture.
    private static func pixels(for size: CGSize) -> Int {
        let px = Int(max(size.width, size.height) * scale)
        return min(4000, (px + 255) / 256 * 256)
    }

    private func request(_ url: URL, size: CGSize) {
        let px = Self.pixels(for: size)
        let key = "\(px)|" + url.path
        guard images[key] == nil, !loading.contains(key) else { return }
        loading.insert(key)
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let img = Self.decode(url, maxPixel: px)
            DispatchQueue.main.async {
                guard let self else { return }
                self.loading.remove(key)
                guard let img else { return }
                if self.images.count > 60 { self.images.removeAll() }
                self.images[key] = img
                self.onLoaded?()
            }
        }
    }

    /// What a picture line shows now: its size, and the picture once decoded. Nil while the file is missing.
    func picture(_ name: String) -> (size: CGSize, image: CGImage?)? {
        guard let url = url(for: name), let size = displaySize(for: name, width: width) else { return nil }
        return (size, image(url, size: size))
    }

    /// The decoded picture for a file at a shown size, or any size already decoded while the right one loads.
    func image(_ url: URL, size: CGSize) -> CGImage? {
        if let exact = images["\(Self.pixels(for: size))|" + url.path] { return exact }
        let suffix = "|" + url.path
        return images.first { $0.key.hasSuffix(suffix) }?.value
    }

    /// Lays out every picture paragraph again (after a picture loads or a file arrives).
    static func invalidate(_ storage: NSTextStorage, in tlm: NSTextLayoutManager?) {
        guard let tlm, let tcm = tlm.textContentManager else { return }
        let start = tcm.documentRange.location
        storage.enumerateAttribute(.dearImage, in: NSRange(location: 0, length: storage.length)) { value, run, _ in
            guard value != nil, let a = tcm.location(start, offsetBy: run.location),
                  let b = tcm.location(a, offsetBy: run.length), let r = NSTextRange(location: a, end: b) else { return }
            tlm.invalidateLayout(for: r)
        }
        tlm.textViewportLayoutController.layoutViewport()
    }

    // MARK: NSTextLayoutManagerDelegate

    func textLayoutManager(_ textLayoutManager: NSTextLayoutManager, textLayoutFragmentFor location: NSTextLocation,
                           in textElement: NSTextElement) -> NSTextLayoutFragment {
        let range = textElement.elementRange
        guard let p = textElement as? NSTextParagraph, p.attributedString.length > 0,
              let name = p.attributedString.attribute(.dearImage, at: 0, effectiveRange: nil) as? String else {
            return next?.textLayoutManager?(textLayoutManager, textLayoutFragmentFor: location, in: textElement)
                ?? NSTextLayoutFragment(textElement: textElement, range: range)
        }
        // The fragment asks for its picture when drawn: TextKit keeps fragments across layout passes,
        // so one made before the file arrived or the picture decoded still shows it later.
        let f = ImageLayoutFragment(textElement: textElement, range: range)
        f.source = self
        f.name = name
        if let content = textLayoutManager.textContentManager, let start = range?.location {
            f.characterIndex = content.offset(from: content.documentRange.location, to: start)
        }
        return f
    }
}

/// A paragraph that draws its picture under its text.
final class ImageLayoutFragment: NSTextLayoutFragment {
    weak var source: InlineImages?
    var name = ""
    /// Document offset of this paragraph, so a click on the picture can find its line.
    var characterIndex = -1

    var picture: (size: CGSize, image: CGImage?)? { source?.picture(name) }

    func pictureRect(in frame: CGRect) -> CGRect? {
        guard let size = picture?.size else { return nil }
        return imageRect(size).offsetBy(dx: frame.minX, dy: frame.minY)
    }

    private func imageRect(_ size: CGSize) -> CGRect {
        // The note's last paragraph also has an empty line for the caret after the final newline; skip it.
        let last = (textLineFragments.last { $0.characterRange.length > 0 } ?? textLineFragments.last)?.typographicBounds ?? .zero
        let x = textLineFragments.first.map { $0.typographicBounds.minX + $0.glyphOrigin.x } ?? 0
        return CGRect(x: x, y: last.maxY + InlineImages.gap, width: size.width, height: size.height)
    }

    override var renderingSurfaceBounds: CGRect {
        guard let p = picture else { return super.renderingSurfaceBounds }
        return super.renderingSurfaceBounds.union(imageRect(p.size))
    }

    override func draw(at point: CGPoint, in context: CGContext) {
        super.draw(at: point, in: context)
        guard let (size, image) = picture else { return }
        let r = imageRect(size).offsetBy(dx: point.x, dy: point.y)
        context.saveGState()
        context.addPath(CGPath(roundedRect: r, cornerWidth: 6, cornerHeight: 6, transform: nil))
        context.clip()
        if let image {
            // The text view's coordinates run top to bottom; a CGImage draws bottom to top.
            context.translateBy(x: r.minX, y: r.maxY)
            context.scaleBy(x: 1, y: -1)
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(origin: .zero, size: r.size))
        } else {
            context.setFillColor(CGColor(gray: 0.5, alpha: 0.12))
            context.fill(r)
        }
        context.restoreGState()
    }
}
