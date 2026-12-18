import SwiftUI

/// Lucide strokes (ISC) for the board, the same paths as `shared/kanban-glyphs.json` and the web board.
/// They stay out of the folder icon picker.
enum KanbanGlyphs {
    static let plus = FolderIconSpec(id: "plus", label: "Plus", paths: ["M5 12h14", "M12 5v14"])
    static let more = FolderIconSpec(id: "more", label: "More", paths: ["M4 12a1 1 0 1 0 2 0a1 1 0 1 0-2 0", "M11 12a1 1 0 1 0 2 0a1 1 0 1 0-2 0", "M18 12a1 1 0 1 0 2 0a1 1 0 1 0-2 0"])
    static let close = FolderIconSpec(id: "close", label: "Close", paths: ["M18 6 6 18", "m6 6 12 12"])
    static let undo = FolderIconSpec(id: "undo", label: "Undo", paths: ["M9 14 4 9l5-5", "M4 9h10.5a5.5 5.5 0 0 1 5.5 5.5a5.5 5.5 0 0 1-5.5 5.5H11"])
    static let trash = FolderIconSpec(id: "trash", label: "Trash", paths: ["M10 11v6", "M14 11v6", "M19 6v14a2 2 0 0 1-2 2H7a2 2 0 0 1-2-2V6", "M3 6h18", "M8 6V4a2 2 0 0 1 2-2h4a2 2 0 0 1 2 2v2"])
}

struct KanbanGlyph: View {
    let spec: FolderIconSpec
    var size: CGFloat = 16

    var body: some View {
        IconPathsView(spec: spec, size: size, lineWidth: 1.75)
            .accessibilityHidden(true)
    }
}
