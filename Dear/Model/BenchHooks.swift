#if DEBUG && os(macOS)
import AppKit

/// Version-specific measurements. "After" = the work the optimized UI does.
/// Keystrokes no longer change observed state, so sidebar, list and search work runs once per commit (typing pause), not per key.
@MainActor
enum BenchHooks {
    static func perKeystroke(store: NoteStore, big: Note, median: Note) {
        for (label, n) in [("big", big), ("median", median)] {
            var body = n.body
            Bench.ms("store.update per keystroke (\(label))", 50) { body += "x"; store.update(n.id, body: body) }
        }
        Bench.ms("sidebar body (counts+tags)", 20) {
            let c = store.counts
            var total = c.all + c.pinned + c.untagged + c.todo + c.trash
            for f in store.folders where f != Note.trashFolder { total += c.folders[f] ?? 0 }
            total += c.tags.count
            _ = total
        }
        Bench.ms("note list items x2 (filter+sort)", 20) {
            let general = store.generalIDs
            for _ in 0..<2 { _ = filter(store.ordered, item: .all, pinned: store.pinned) { general.contains($0.id) } }
        }
        Bench.ms("search 'meeting' (all notes)", 20) {
            let q = Note.fold("meeting")
            _ = store.ordered.filter { $0.matches(folded: q) }
        }
        Bench.ms("editor footer word count (big)", 20) { _ = TextStats.count(big.body) }
        Bench.ms("note(id) lookup x4 (editor pane)", 200) { for _ in 0..<4 { _ = store.note(median.id) } }
        Bench.ms("derived rebuild (once per commit)", 20) { store.benchRebuildDerived() }
        store.flushAll()
    }

    static func highlightEdit(_ ts: NSTextStorage, style: EditorStyle, label: String) {
        // The editor restyles only the edited lines unless a code fence changed.
        let tracker = RestyleTracker()
        tracker.reset(ts.string as NSString)
        Bench.ms("highlight per keystroke (\(label))", 50) {
            let loc = ts.length / 2
            ts.replaceCharacters(in: NSRange(location: loc, length: 0), with: "x")
            tracker.noteEdit(NSRange(location: loc, length: 1))
            let ns = ts.string as NSString
            if let r = tracker.takeRange(text: ns) {
                MarkdownHighlighter.apply(to: ts, style: style, range: r)
            } else {
                tracker.reset(ns)
                MarkdownHighlighter.apply(to: ts, style: style)
            }
        }
    }

    static func rescan(store: NoteStore) async {
        await store.benchRescan()
        await store.benchRescan()
    }
}
#endif
