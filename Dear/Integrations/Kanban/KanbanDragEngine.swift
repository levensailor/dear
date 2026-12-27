import SwiftUI
#if os(macOS)
import AppKit
#endif

/// Drags a card or a lane on the board. The board keeps the frames it measured; the engine turns the pointer into a
/// target, so nothing is written until the drop and a cancelled drag puts the item back.
@MainActor
@Observable
final class KanbanDragEngine {
    nonisolated static let space = "kanban-board"
    private static let edgeBand: CGFloat = 56
    private static let laneEdgeBand: CGFloat = 40

    enum Kind: Equatable { case card, lane }

    struct Item: Equatable {
        var kind: Kind
        var id: String
        var title: String
        var origin: CGRect
        /// Where the pointer grabbed the item, from its top-left corner.
        var grab: CGSize
    }

    enum Target: Equatable {
        /// `index` is the place among the lane's other live cards.
        case card(lane: String, index: Int)
        /// `index` is the place among the other lanes.
        case lane(index: Int)
    }

    enum Outcome {
        case none
        case remove(Item)
        case move(Item, Target)
    }

    struct LaneEdge: Equatable {
        var lane: String
        var direction: Int
    }

    private(set) var item: Item?
    private(set) var location: CGPoint = .zero
    private(set) var target: Target?
    private(set) var armed = false
    /// Horizontal auto-scroll while the pointer is near the board's left or right edge: -1, 0, or 1.
    private(set) var edge = 0
    private(set) var laneEdge: LaneEdge?
    /// Bumped on each lift, for haptics.
    private(set) var lifts = 0

    @ObservationIgnored var laneFrames: [String: CGRect] = [:]
    @ObservationIgnored var listFrames: [String: CGRect] = [:]
    @ObservationIgnored var cardFrames: [String: CGRect] = [:]
    @ObservationIgnored var boardFrame: CGRect = .zero
    @ObservationIgnored var laneOrder: [String] = []
    @ObservationIgnored var laneCards: [String: [String]] = [:]
    @ObservationIgnored private var cancelled = false
    @ObservationIgnored private var settling = false
    #if os(macOS)
    @ObservationIgnored private var keyMonitor: Any?
    #endif

    var dragging: Bool { item != nil && !settling }

    func isDragging(_ kind: Kind, _ id: String) -> Bool { item?.kind == kind && item?.id == id }

    func begin(_ kind: Kind, id: String, title: String, at point: CGPoint) {
        guard item == nil else { return }
        let frame = (kind == .card ? cardFrames[id] : laneFrames[id]) ?? CGRect(x: point.x - 120, y: point.y - 20, width: 240, height: 40)
        item = Item(kind: kind, id: id, title: title, origin: frame, grab: CGSize(width: point.x - frame.minX, height: point.y - frame.minY))
        cancelled = false
        settling = false
        armed = false
        lifts += 1
        installEscape()
        update(point)
    }

    /// Runs for every pointer move. Only `location` changes each time; the lanes read the rest, so those are set only when
    /// they differ.
    func update(_ point: CGPoint) {
        guard let item, !cancelled, !settling else { return }
        location = point
        let distance = Self.distance(from: point, to: laneFrames.values)
        let arm = distance > Kanban.dockArm || (armed && distance >= Kanban.dockDisarm)
        if armed != arm { armed = arm }
        let next = arm ? nil : resolve(item, point)
        if target != next { target = next }
        if boardFrame.width > 0 {
            let side = point.x < boardFrame.minX + Self.edgeBand ? -1 : (point.x > boardFrame.maxX - Self.edgeBand ? 1 : 0)
            if edge != side { edge = side }
        }
        var nextEdge: LaneEdge?
        if item.kind == .card, case .card(let lane, _)? = next, let list = listFrames[lane] {
            let direction = point.y < list.minY + Self.laneEdgeBand ? -1 : (point.y > list.maxY - Self.laneEdgeBand ? 1 : 0)
            if direction != 0 { nextEdge = LaneEdge(lane: lane, direction: direction) }
        }
        if laneEdge != nextEdge { laneEdge = nextEdge }
    }

    /// Ends the drag. A drop with no target, or after Escape, springs back to where it started.
    func end() -> Outcome {
        guard let item, !settling else { return .none }
        if !cancelled, armed {
            finish()
            return .remove(item)
        }
        if !cancelled, let target {
            finish()
            return .move(item, target)
        }
        springBack(item)
        return .none
    }

    func cancel() {
        guard item != nil else { return }
        cancelled = true
        armed = false
        target = nil
        edge = 0
        laneEdge = nil
    }

    private func springBack(_ item: Item) {
        settling = true
        target = nil
        armed = false
        edge = 0
        laneEdge = nil
        removeEscape()
        withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
            location = CGPoint(x: item.origin.minX + item.grab.width, y: item.origin.minY + item.grab.height)
        }
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(280))
            self?.finish()
        }
    }

    private func finish() {
        item = nil
        target = nil
        armed = false
        edge = 0
        laneEdge = nil
        settling = false
        removeEscape()
    }

    private func resolve(_ item: Item, _ point: CGPoint) -> Target? {
        switch item.kind {
        case .card:
            guard let lane = laneOrder.first(where: { id in laneFrames[id].map { point.x >= $0.minX && point.x <= $0.maxX } ?? false }) else { return nil }
            let others = (laneCards[lane] ?? []).filter { $0 != item.id }
            var index = others.count
            for (offset, id) in others.enumerated() {
                if let frame = cardFrames[id], point.y < frame.midY { index = offset; break }
            }
            return .card(lane: lane, index: index)
        case .lane:
            let others = laneOrder.filter { $0 != item.id }
            var index = others.count
            for (offset, id) in others.enumerated() {
                if let frame = laneFrames[id], point.x < frame.midX { index = offset; break }
            }
            return .lane(index: index)
        }
    }

    /// How far the point is from the nearest lane. Zero while it is inside one.
    static func distance(from point: CGPoint, to rects: some Collection<CGRect>) -> CGFloat {
        var best = CGFloat.infinity
        for rect in rects {
            let dx = max(rect.minX - point.x, 0, point.x - rect.maxX)
            let dy = max(rect.minY - point.y, 0, point.y - rect.maxY)
            best = min(best, hypot(dx, dy))
        }
        return best
    }

    private func installEscape() {
        #if os(macOS)
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard event.keyCode == 53 else { return event }
            MainActor.assumeIsolated { self?.cancel() }
            return nil
        }
        #endif
    }

    private func removeEscape() {
        #if os(macOS)
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        #endif
    }
}

/// Makes a card or lane header draggable. A Mac starts after a few points of movement; an iPhone or iPad after
/// a short press, so a plain swipe still scrolls.
struct KanbanDragSource: ViewModifier {
    let engine: KanbanDragEngine
    let kind: KanbanDragEngine.Kind
    let id: String
    let title: String
    var enabled = true
    let onDrop: (KanbanDragEngine.Outcome) -> Void

    func body(content: Content) -> some View {
        #if os(iOS)
        content.simultaneousGesture(press, including: enabled ? .all : .subviews)
        #else
        content.gesture(drag, including: enabled ? .all : .subviews)
        #endif
    }

    private var drag: some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .named(KanbanDragEngine.space))
            .onChanged { value in
                if engine.item == nil { engine.begin(kind, id: id, title: title, at: value.startLocation) }
                guard engine.isDragging(kind, id) else { return }
                engine.update(value.location)
            }
            .onEnded { _ in
                guard engine.isDragging(kind, id) else { return }
                onDrop(engine.end())
            }
    }

    private var press: some Gesture {
        LongPressGesture(minimumDuration: 0.25)
            .sequenced(before: DragGesture(minimumDistance: 0, coordinateSpace: .named(KanbanDragEngine.space)))
            .onChanged { value in
                guard case .second(true, let drag?) = value else { return }
                if engine.item == nil { engine.begin(kind, id: id, title: title, at: drag.startLocation) }
                guard engine.isDragging(kind, id) else { return }
                engine.update(drag.location)
            }
            .onEnded { _ in
                guard engine.isDragging(kind, id) else { return }
                onDrop(engine.end())
            }
    }
}

extension View {
    func kanbanDraggable(_ engine: KanbanDragEngine, _ kind: KanbanDragEngine.Kind, id: String, title: String, enabled: Bool = true,
                         onDrop: @escaping (KanbanDragEngine.Outcome) -> Void) -> some View {
        modifier(KanbanDragSource(engine: engine, kind: kind, id: id, title: title, enabled: enabled, onDrop: onDrop))
    }

    /// Reports this view's frame in the board's coordinate space.
    func kanbanFrame(_ report: @escaping (CGRect) -> Void) -> some View {
        onGeometryChange(for: CGRect.self, of: { $0.frame(in: .named(KanbanDragEngine.space)) }, action: report)
    }
}
