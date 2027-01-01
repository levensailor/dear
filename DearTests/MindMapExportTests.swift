import XCTest
import CoreGraphics
import ImageIO

@MainActor
final class MindMapExportTests: XCTestCase {
    private func node(_ id: String, parent: String = "", rank: String, title: String, collapsed: Bool = false) -> MindMap.Node {
        MindMap.Node(id: id, board: "B", parent: parent, rank: rank, title: title, collapsed: collapsed, color: "", rev: 1, trashed: 0, modified: 0)
    }

    private func sampleLayout(folded: Bool = false) -> MindMap.Layout {
        MindMap.layoutMap(title: "Plans", nodes: [
            node("goals", rank: "a0", title: "Goals", collapsed: folded),
            node("month", parent: "goals", rank: "a0", title: "This month"),
            node("year", parent: "goals", rank: "a1", title: "This year"),
            node("ideas", rank: "a1", title: "Ideas"),
            node("tasks", rank: "a2", title: "Tasks"),
            node("call", parent: "tasks", rank: "a0", title: "Call the bank about the statement"),
        ])
    }

    func testExportedPNGHoldsTheWholeTreeAtTwiceTheLayoutSize() throws {
        let layout = sampleLayout()
        let data = try XCTUnwrap(MindMapExport.pngData(layout, colors: .light))
        XCTAssertEqual(Array(data.prefix(8)), [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
        let source = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let rect = MindMapExport.canvasRect(layout)
        XCTAssertEqual(CGFloat(image.width), rect.width * MindMapExport.pngScale, accuracy: 1)
        XCTAssertEqual(CGFloat(image.height), rect.height * MindMapExport.pngScale, accuracy: 1)
    }

    func testExportedPDFIsOnePageTheSizeOfTheMap() throws {
        let layout = sampleLayout()
        let data = try XCTUnwrap(MindMapExport.pdfData(layout, colors: .dark))
        XCTAssertEqual(String(decoding: data.prefix(5), as: UTF8.self), "%PDF-")
        let provider = try XCTUnwrap(CGDataProvider(data: data as CFData))
        let pdf = try XCTUnwrap(CGPDFDocument(provider))
        XCTAssertEqual(pdf.numberOfPages, 1)
        let box = try XCTUnwrap(pdf.page(at: 1)).getBoxRect(.mediaBox)
        let rect = MindMapExport.canvasRect(layout)
        XCTAssertEqual(box.width, rect.width, accuracy: 1)
        XCTAssertEqual(box.height, rect.height, accuracy: 1)
    }

    func testTheExportAreaCoversEveryNodeAndFoldBadge() {
        for folded in [false, true] {
            let layout = sampleLayout(folded: folded)
            let rect = MindMapExport.canvasRect(layout)
            for placed in layout.nodes {
                XCTAssertTrue(rect.contains(MindMapPainter.frame(placed)), placed.id)
                guard MindMapPainter.foldable(placed) else { continue }
                let c = MindMapPainter.badgeCenter(placed)
                let r = MindMapPainter.badgeRadius
                XCTAssertTrue(rect.contains(CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), placed.id)
            }
        }
        let folded = sampleLayout(folded: true)
        XCTAssertEqual(folded.nodes.first { $0.id == "goals" }?.hidden, 2)
        XCTAssertNotNil(MindMapExport.pngData(folded, colors: .light))
    }

    func testThePainterLeavesOutOnlyTheTitleOpenForEditing() {
        let layout = sampleLayout()
        let painter = MindMapPainter(colors: .light, editingID: "month")
        for placed in layout.nodes {
            XCTAssertEqual(painter.drawsTitle(placed), placed.id != "month", placed.id)
        }
        XCTAssertTrue(layout.nodes.allSatisfy(MindMapPainter(colors: .light).drawsTitle))
    }

    func testTheEditedNodeGrowsWithItsDraftTitle() {
        let short = MindMap.layoutMap(title: "Plans", nodes: [node("goals", rank: "a0", title: "Go")])
        let long = MindMap.layoutMap(title: "Plans", nodes: [node("goals", rank: "a0", title: "Goals for the whole year")])
        let width = { (layout: MindMap.Layout) in layout.nodes.first { $0.id == "goals" }?.width ?? 0 }
        XCTAssertGreaterThan(width(long), width(short))
        XCTAssertEqual(width(long), MindMap.nodeSize("Goals for the whole year").width)
    }

    func testAVeryLargeMapKeepsThePNGWithinTheSizeLimit() {
        XCTAssertEqual(MindMapExport.pngScale(for: CGRect(x: 0, y: 0, width: 800, height: 600)), 2)
        let big = CGRect(x: 0, y: 0, width: 16384, height: 900)
        XCTAssertEqual(big.width * MindMapExport.pngScale(for: big), MindMapExport.maxPixels, accuracy: 0.001)
    }

    func testFileNamesUseTheMapName() {
        XCTAssertEqual(MindMapExport.fileName("Plans", .png), "Plans.png")
        XCTAssertEqual(MindMapExport.fileName("Q1/Q2: plans", .pdf), "Q1-Q2- plans.pdf")
        XCTAssertEqual(MindMapExport.fileName("  ", .pdf), "Mind Map.pdf")
    }
}
