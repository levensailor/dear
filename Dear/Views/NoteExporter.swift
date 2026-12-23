import SwiftUI
import WebKit
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Saves or shares a note as Markdown, HTML, or PDF. Asks first when the Vault's scanner finds secrets in it.
@MainActor
enum NoteExporter {
    enum Destination { case save, share }

    static func export(_ format: NoteExport.Format, to destination: Destination, noteID: UUID, store: NoteStore) {
        let title = store.note(noteID)?.title ?? "Note"
        let written = store.currentBody(noteID)
        let pictures = (store.attachments[noteID] ?? []).filter(\.isImage)
        Task { @MainActor in
            guard let body = await reviewSecrets(written) else { return }
            let images = await loadImages(pictures)
            do {
                let data = try await render(format, title: title, body: body, images: images)
                let name = NoteExport.fileName(title, format)
                switch destination {
                case .save: try save(data, name: name, type: UTType(filenameExtension: format.fileExtension) ?? .data)
                case .share: try share(data, name: name, title: title)
                }
            } catch {
                report(error)
            }
        }
    }

    /// Saves a finished file: the save panel on the Mac, the share sheet on iPhone. Nil data reports a failed export.
    static func deliver(_ data: Data?, name: String, type: UTType) {
        do {
            guard let data else { throw CocoaError(.fileWriteUnknown) }
            try save(data, name: name, type: type)
        } catch {
            report(error)
        }
    }

    private static func render(_ format: NoteExport.Format, title: String, body: String, images: [String: String]) async throws -> Data {
        switch format {
        case .markdown: return Data(NoteExport.markdown(body, images: images).utf8)
        case .html: return Data(NoteExport.html(title: title, body: body, images: images).utf8)
        case .pdf: return try await PDFRenderer().pdf(html: NoteExport.html(title: title, body: body, images: images))
        }
    }

    private static func loadImages(_ pictures: [NoteAttachment]) async -> [String: String] {
        await Task.detached(priority: .userInitiated) {
            var images: [String: String] = [:]
            for a in pictures {
                guard let data = try? Data(contentsOf: a.url),
                      let url = NoteExport.dataURL(data, fileExtension: a.url.pathExtension) else { continue }
                images[a.name.lowercased()] = url
            }
            return images
        }.value
    }

    /// The text to export: masked, as written, or nil to stop.
    private static func reviewSecrets(_ body: String) async -> String? {
        let hits = SecretScanner.scan(body)
        guard !hits.isEmpty else { return body }
        let kinds = Array(Set(hits.map(\.kind.title))).sorted().joined(separator: ", ")
        let title = hits.count == 1 ? "This note has a secret in it" : "This note has \(hits.count) secrets in it"
        let message = "The Vault found: \(kinds). Export Masked writes them as \(NoteExport.mask); Include Secrets writes them as they are in the note."
        switch await ask(title: title, message: message) {
        case .masked: return NoteExport.masked(body, secrets: hits.map(\.value))
        case .included: return body
        case .cancelled: return nil
        }
    }

    private enum SecretChoice { case masked, included, cancelled }

    private static func temporaryFile(_ data: Data, name: String) throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appendingPathComponent(name)
        try data.write(to: url, options: .atomic)
        return url
    }

    #if os(macOS)
    private static func ask(title: String, message: String) async -> SecretChoice {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Export Masked")
        alert.addButton(withTitle: "Include Secrets")
        alert.addButton(withTitle: "Cancel")
        switch alert.runModal() {
        case .alertFirstButtonReturn: return .masked
        case .alertSecondButtonReturn: return .included
        default: return .cancelled
        }
    }

    private static func save(_ data: Data, name: String, type: UTType) throws {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.canCreateDirectories = true
        panel.isExtensionHidden = false
        panel.allowedContentTypes = [type]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try data.write(to: url, options: .atomic)
    }

    private static func share(_ data: Data, name: String, title: String) throws {
        let file = try temporaryFile(data, name: name)
        let picker = NSSharingServicePicker(items: [file])
        if let view = NSApp.keyWindow?.contentView { picker.show(relativeTo: .zero, of: view, preferredEdge: .minY) }
    }

    private static func report(_ error: Error) {
        let alert = NSAlert()
        alert.messageText = "Couldn't Export"
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
    #else
    private static var presenter: UIViewController? {
        let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
        var top = scene?.keyWindow?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }

    private static func ask(title: String, message: String) async -> SecretChoice {
        guard let host = presenter else { return .cancelled }
        return await withCheckedContinuation { done in
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Export Masked", style: .default) { _ in done.resume(returning: .masked) })
            alert.addAction(UIAlertAction(title: "Include Secrets", style: .destructive) { _ in done.resume(returning: .included) })
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done.resume(returning: .cancelled) })
            host.present(alert, animated: true)
        }
    }

    /// The share sheet offers Save to Files, so saving and sharing are the same sheet on iPhone.
    private static func save(_ data: Data, name: String, type: UTType) throws {
        try share(data, name: name, title: name)
    }

    private static func share(_ data: Data, name: String, title: String) throws {
        let file = try temporaryFile(data, name: name)
        guard let host = presenter else { return }
        let controller = UIActivityViewController(activityItems: [file], applicationActivities: nil)
        controller.setValue(title, forKey: "subject")
        controller.popoverPresentationController?.sourceView = host.view
        host.present(controller, animated: true)
    }

    private static func report(_ error: Error) {
        guard let host = presenter else { return }
        let alert = UIAlertController(title: "Couldn't Export", message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        host.present(alert, animated: true)
    }
    #endif
}

/// Lays out an exported page in WebKit, offline, and prints it to US Letter PDF pages.
@MainActor
final class PDFRenderer: NSObject, WKNavigationDelegate {
    private static let page = CGRect(x: 0, y: 0, width: 612, height: 792)
    private static let margin: CGFloat = 36
    private let webView: WKWebView
    private var loading: CheckedContinuation<Void, Error>?
    #if os(macOS)
    private var printing: CheckedContinuation<Bool, Never>?
    #endif

    override init() {
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        config.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: CGRect(x: 0, y: 0, width: Self.page.width - 2 * Self.margin, height: Self.page.height), configuration: config)
        super.init()
        webView.navigationDelegate = self
    }

    func pdf(html: String) async throws -> Data {
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            loading = c
            webView.loadHTMLString(html, baseURL: nil)
        }
        #if os(macOS)
        return try await printMac()
        #else
        return printPages()
        #endif
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading?.resume()
        loading = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loading?.resume(throwing: error)
        loading = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loading?.resume(throwing: error)
        loading = nil
    }

    #if os(macOS)
    private func printMac() async throws -> Data {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Export-\(UUID().uuidString).pdf")
        defer { try? FileManager.default.removeItem(at: url) }
        let info = NSPrintInfo()
        info.paperSize = Self.page.size
        info.topMargin = Self.margin; info.bottomMargin = Self.margin
        info.leftMargin = Self.margin; info.rightMargin = Self.margin
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = false
        info.isVerticallyCentered = false
        info.jobDisposition = .save
        info.dictionary().setObject(url, forKey: NSPrintInfo.AttributeKey.jobSavingURL.rawValue as NSString)
        let operation = webView.printOperation(with: info)
        operation.showsPrintPanel = false
        operation.showsProgressPanel = false
        operation.view?.frame = webView.bounds
        let done: Bool
        if let window = NSApp.keyWindow ?? NSApp.mainWindow {
            done = await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
                printing = c
                operation.runModal(for: window, delegate: self, didRun: #selector(printOperationDidRun(_:success:contextInfo:)), contextInfo: nil)
            }
        } else {
            done = operation.run()
        }
        guard done else { throw CocoaError(.fileWriteUnknown) }
        return try Data(contentsOf: url)
    }

    @objc private func printOperationDidRun(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
        printing?.resume(returning: success)
        printing = nil
    }
    #else
    private func printPages() -> Data {
        let renderer = UIPrintPageRenderer()
        renderer.addPrintFormatter(webView.viewPrintFormatter(), startingAtPageAt: 0)
        renderer.setValue(NSValue(cgRect: Self.page), forKey: "paperRect")
        renderer.setValue(NSValue(cgRect: Self.page.insetBy(dx: Self.margin, dy: Self.margin)), forKey: "printableRect")
        let data = NSMutableData()
        UIGraphicsBeginPDFContextToData(data, Self.page, nil)
        renderer.prepare(forDrawingPages: NSRange(location: 0, length: renderer.numberOfPages))
        for i in 0..<renderer.numberOfPages {
            UIGraphicsBeginPDFPage()
            renderer.drawPage(at: i, in: UIGraphicsGetPDFContextBounds())
        }
        UIGraphicsEndPDFContext()
        return data as Data
    }
    #endif
}
