#if DEBUG && os(macOS)
import AppKit

/// Dev-only benchmark: `Dear --bench <backup.bear2bk>` imports into the local test store and times hot paths.
@MainActor
enum Bench {
    static func ms(_ label: String, _ n: Int = 1, _ body: () -> Void) {
        let t = CFAbsoluteTimeGetCurrent()
        for _ in 0..<n { body() }
        let total = (CFAbsoluteTimeGetCurrent() - t) * 1000
        print(String(format: "BENCH %-38@ %9.3f ms%@", label as NSString, total / Double(n), n > 1 ? " (avg of \(n))" as NSString : "" as NSString))
    }

    static func run(store: NoteStore, backup: URL) async {
        _ = try? await store.importFrom(backup)
        try? await Task.sleep(for: .seconds(1))
        let notes = store.notes
        let big = notes.max { $0.body.utf8.count < $1.body.utf8.count }!
        let sortedBySize = notes.sorted { $0.body.utf8.count < $1.body.utf8.count }
        let median = sortedBySize[sortedBySize.count / 2]
        print("BENCH notes=\(notes.count) bigNoteKB=\(big.body.utf8.count / 1024) medianNoteKB=\(median.body.utf8.count / 1024)")
        BenchHooks.perKeystroke(store: store, big: big, median: median)
        let style = EditorStyle(theme: .dearLight, fontName: "System", fontSize: 16, lineSpacing: 5)
        for (label, n) in [("big", big), ("median", median)] {
            let ts = NSTextStorage(string: n.body)
            ms("highlight full (\(label))", label == "big" ? 3 : 50) { MarkdownHighlighter.apply(to: ts, style: style) }
            BenchHooks.highlightEdit(ts, style: style, label: label)
        }
        await BenchHooks.rescan(store: store)
    }
}
#endif
