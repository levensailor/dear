import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// One thing the user copied. Kept on this device only, never in a note or iCloud.
struct ClipboardEntry: Identifiable, Codable, Equatable {
    var id: UUID
    var text: String
    var image: Data?
    var date: Date
}

/// The last 40 copies. macOS can read the clipboard without a prompt. iOS asks the first time.
@MainActor
@Observable
final class ClipboardStore {
    static let limit = 40
    private static let allowedKey = "DearClipboardRemember"
    private static let imageCap = 1_500_000
    private static let textCap = 50_000

    private(set) var items: [ClipboardEntry] = []
    private var lastChange = -1
    private var timer: Timer?
    private var loaded = false

    /// iPhone and iPad ask before Dear reads a copy made in another app. The Mac does not.
    var needsPrompt: Bool {
        #if os(iOS)
        !UserDefaults.standard.bool(forKey: Self.allowedKey)
        #else
        false
        #endif
    }

    func start() {
        load()
        #if os(macOS)
        capture()
        watch()
        #else
        if !needsPrompt { watch() }
        #endif
    }

    /// The user agreed to let Dear read the clipboard. iOS shows its own paste prompt on the first read.
    func allow() {
        #if os(iOS)
        UserDefaults.standard.set(true, forKey: Self.allowedKey)
        #endif
        lastChange = -1
        capture()
        watch()
    }

    func captureIfActive() {
        guard !needsPrompt else { return }
        capture()
    }

    func copy(_ item: ClipboardEntry) {
        #if os(macOS)
        let board = NSPasteboard.general
        board.clearContents()
        if !item.text.isEmpty { board.setString(item.text, forType: .string) }
        if let image = item.image { board.setData(image, forType: .png) }
        lastChange = board.changeCount
        #else
        let board = UIPasteboard.general
        if let image = item.image, let picture = UIImage(data: image) {
            board.image = picture
        } else {
            board.string = item.text
        }
        lastChange = board.changeCount
        #endif
        add(text: item.text, image: item.image)
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        save()
    }

    func clear() {
        items = []
        save()
    }

    private func watch() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.capture() }
        }
    }

    private func capture() {
        #if os(macOS)
        let board = NSPasteboard.general
        guard board.changeCount != lastChange else { return }
        lastChange = board.changeCount
        let text = board.string(forType: .string) ?? ""
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            add(text: text, image: nil)
        } else if let image = Self.png(from: board) {
            add(text: "", image: image)
        }
        #else
        guard !needsPrompt else { return }
        let board = UIPasteboard.general
        guard board.changeCount != lastChange else { return }
        lastChange = board.changeCount
        let text = board.string ?? ""
        if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            add(text: text, image: nil)
        } else if let image = board.image?.pngData(), image.count <= Self.imageCap {
            add(text: "", image: image)
        }
        #endif
    }

    #if os(macOS)
    private static func png(from board: NSPasteboard) -> Data? {
        if let data = board.data(forType: .png), data.count <= imageCap { return data }
        guard let tiff = board.data(forType: .tiff),
              let rep = NSBitmapImageRep(data: tiff),
              let png = rep.representation(using: .png, properties: [:]),
              png.count <= imageCap else { return nil }
        return png
    }
    #endif

    private func add(text: String, image: Data?) {
        let stored = String(text.prefix(Self.textCap))
        let visible = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !visible.isEmpty || image != nil else { return }
        if let first = items.first, first.text == stored, first.image == image { return }
        items.removeAll { $0.text == stored && $0.image == image }
        items.insert(ClipboardEntry(id: UUID(), text: stored, image: image, date: Date()), at: 0)
        if items.count > Self.limit { items.removeLast(items.count - Self.limit) }
        save()
    }

    private static var fileURL: URL { NoteStore.supportDir.appendingPathComponent("clipboard.json") }

    private func load() {
        guard !loaded else { return }
        loaded = true
        guard let data = try? Data(contentsOf: Self.fileURL),
              let saved = try? JSONDecoder().decode([ClipboardEntry].self, from: data) else { return }
        items = Array(saved.prefix(Self.limit))
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? data.write(to: Self.fileURL, options: .atomic)
        NoteStore.protect(Self.fileURL)
    }
}

struct ClipboardBoard: View {
    @Environment(ClipboardStore.self) private var clipboard
    @Environment(\.dearTheme) private var theme
    @State private var copied: UUID?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text(clipboard.items.isEmpty ? "Clipboard" : "\(clipboard.items.count) of \(ClipboardStore.limit)")
                        .font(.system(size: 13, weight: .bold, design: .monospaced))
                        .foregroundStyle(theme.secondaryColor)
                    Spacer()
                    if !clipboard.items.isEmpty {
                        Button("Clear") { clipboard.clear() }
                            .buttonStyle(.borderless)
                    }
                }
                if clipboard.needsPrompt {
                    prompt
                }
                if clipboard.items.isEmpty && !clipboard.needsPrompt {
                    Text("Copies show up here. The last \(ClipboardStore.limit) stay on this device.")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(theme.secondaryColor)
                        .frame(maxWidth: .infinity, minHeight: 160, alignment: .leading)
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 18)], spacing: 18) {
                    ForEach(clipboard.items) { item in
                        ClipboardTile(item: item, copied: copied == item.id, onCopy: {
                            clipboard.copy(item)
                            copied = item.id
                        }, onRemove: { clipboard.remove(item.id) })
                    }
                }
            }
            .padding(18)
        }
        .background(theme.backgroundColor)
    }

    private var prompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Remember copies")
                .font(.system(size: 22, weight: .black))
                .foregroundStyle(theme.textColor)
            Text("iOS asks before Dear reads something copied in another app. The last \(ClipboardStore.limit) stay on this device.")
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(theme.secondaryColor)
            Button("Remember copies") { clipboard.allow() }
                .buttonStyle(.borderedProminent)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            Rectangle()
                .fill(theme.backgroundColor)
                .overlay(Rectangle().stroke(Color.black, lineWidth: 3))
                .shadow(color: .black, radius: 0, x: 4, y: 4)
        }
    }
}

private struct ClipboardTile: View {
    @Environment(\.dearTheme) private var theme
    let item: ClipboardEntry
    let copied: Bool
    let onCopy: () -> Void
    let onRemove: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.date, format: .relative(presentation: .named))
                .font(.system(size: 10, weight: .bold, design: .monospaced))
                .textCase(.uppercase)
                .foregroundStyle(theme.secondaryColor)
                .padding(.trailing, 28)
            preview
            Text(copied ? "Copied" : "Tap to copy")
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(theme.accentColor)
            Spacer(minLength: 0)
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)
        .background {
            Rectangle()
                .fill(theme.backgroundColor)
                .overlay(Rectangle().stroke(Color.black, lineWidth: 3))
                .shadow(color: .black, radius: 0, x: 4, y: 4)
        }
        .overlay(alignment: .topTrailing) {
            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(theme.textColor)
                    .frame(width: 28, height: 28)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Remove copy")
            .padding(8)
        }
        .contentShape(Rectangle())
        .onTapGesture(perform: onCopy)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: "Copy") { onCopy() }
    }

    @ViewBuilder private var preview: some View {
        let text = item.text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !text.isEmpty {
            Text(text)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(theme.textColor)
                .lineLimit(8)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        if let image = item.image {
            #if os(macOS)
            if let picture = NSImage(data: image) {
                Image(nsImage: picture).resizable().scaledToFit().frame(maxHeight: 120)
            }
            #else
            if let picture = UIImage(data: image) {
                Image(uiImage: picture).resizable().scaledToFit().frame(maxHeight: 120)
            }
            #endif
        }
    }
}
