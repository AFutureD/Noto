#if DEBUG
import SwiftUI

/// Show View Borders: colours each outline apart from those it touches, and finds the hovered one.
@MainActor
@Observable
final class LayoutOutlineMap {
    private(set) var colorIndices: [UUID: Int] = [:]
    /// The smallest outline under the pointer, so a control wins over the band around it.
    private(set) var hovered: UUID?

    private struct Outline {
        /// When it joined: the colouring goes in this order, so a colour does not move on a resize.
        let order: Int
        var window: ObjectIdentifier?
        var frame: CGRect?
    }

    /// An outline with its window and its frame in that window's `.global` space.
    private typealias Placed = (id: UUID, order: Int, window: ObjectIdentifier, frame: CGRect)

    @ObservationIgnored private var outlines: [UUID: Outline] = [:]
    @ObservationIgnored private var trackers: [ObjectIdentifier: LayoutOutlinePointerTracker] = [:]
    @ObservationIgnored private var nextOrder = 0

    func setFrame(_ frame: CGRect, of id: UUID) {
        update(id) { $0.frame = frame }
    }

    func setWindow(_ window: NSWindow?, of id: UUID) {
        update(id) { $0.window = window.map(ObjectIdentifier.init) }
        if let window, trackers[ObjectIdentifier(window)] == nil {
            trackers[ObjectIdentifier(window)] = LayoutOutlinePointerTracker(window: window)
        }
        dropIdleTrackers()
    }

    func remove(_ id: UUID) {
        outlines[id] = nil
        if hovered == id { hovered = nil }
        recolor()
        dropIdleTrackers()
    }

    /// `point` is in the window's `.global` space; nil when the pointer left the window.
    func pointerMoved(to point: CGPoint?, in window: ObjectIdentifier) {
        let under = placed.filter { $0.window == window && point.map($0.frame.contains) == true }
        // Of two equal frames the later one is the inner one, as far as the map can tell.
        let innermost = under.min { (Self.area($0), -$0.order) < (Self.area($1), -$1.order) }
        if hovered != innermost?.id { hovered = innermost?.id }
    }

    /// For an annotation: the first colour that no outline it touches, and none of `drawn`, has.
    func freeColorIndex(
        touching frame: CGRect, in window: NSWindow, besides drawn: [(frame: CGRect, colorIndex: Int)]
    ) -> Int {
        let id = ObjectIdentifier(window)
        var taken = Set(drawn.filter { Self.touch($0.frame, frame) }.map(\.colorIndex))
        for outline in placed where outline.window == id && Self.touch(outline.frame, frame) {
            if let index = colorIndices[outline.id] { taken.insert(index) }
        }
        return Self.pick(keeping: nil, avoiding: taken)
    }

    /// `rect` of `view` in SwiftUI's `.global` space: the window's content view, from its top-left.
    static func globalRect(_ rect: CGRect, of view: NSView) -> CGRect {
        guard let content = view.window?.contentView, !rect.isNull else { return .null }
        let converted = view.convert(rect, to: content)
        guard !content.isFlipped else { return converted }
        return CGRect(
            x: converted.minX, y: content.bounds.height - converted.maxY, width: converted.width,
            height: converted.height)
    }

    // MARK: - Private

    private var placed: [Placed] {
        outlines.compactMap { id, outline in
            guard let window = outline.window, let frame = outline.frame else { return nil }
            return (id, outline.order, window, frame)
        }
    }

    private func update(_ id: UUID, _ change: (inout Outline) -> Void) {
        var outline = outlines[id] ?? Outline(order: nextOrder)
        if outlines[id] == nil { nextOrder += 1 }
        change(&outline)
        outlines[id] = outline
        recolor()
    }

    /// Greedy, and an outline keeps its colour while no neighbour before it has the same one.
    private func recolor() {
        let ordered = placed.sorted { $0.order < $1.order }
        var assigned: [UUID: Int] = [:]
        for outline in ordered {
            let neighbours = ordered.filter {
                $0.id != outline.id && $0.window == outline.window && Self.touch($0.frame, outline.frame)
            }
            let taken = Set(neighbours.compactMap { assigned[$0.id] })
            assigned[outline.id] = Self.pick(keeping: colorIndices[outline.id], avoiding: taken)
        }
        guard assigned != colorIndices else { return }
        colorIndices = assigned
        LayoutOutline.redrawAnnotations()
    }

    /// Four colours do not always suffice for nested frames; the first colour is the fallback.
    private static func pick(keeping current: Int?, avoiding taken: Set<Int>) -> Int {
        if let current, !taken.contains(current) { return current }
        return Theme.Colors.outlinePalette.indices.first { !taken.contains($0) } ?? 0
    }

    private static func area(_ outline: Placed) -> CGFloat {
        outline.frame.width * outline.frame.height
    }

    /// Frames that share an edge or overlap: a point of slack makes an edge count.
    private static func touch(_ first: CGRect, _ second: CGRect) -> Bool {
        !first.isNull && !second.isNull && first.insetBy(dx: -1, dy: -1).intersects(second)
    }

    private func dropIdleTrackers() {
        let used = Set(outlines.values.compactMap(\.window))
        for (window, tracker) in trackers where !used.contains(window) {
            tracker.stop()
            trackers[window] = nil
        }
    }
}

/// A zero-size view in each outline: only an `NSView` knows the window it is in.
struct LayoutOutlineAnchor: NSViewRepresentable {
    let id: UUID

    func makeNSView(context: Context) -> LayoutOutlineAnchorView {
        LayoutOutlineAnchorView(id: id)
    }

    func updateNSView(_ view: LayoutOutlineAnchorView, context: Context) {}

    static func dismantleNSView(_ view: LayoutOutlineAnchorView, coordinator: ()) {
        LayoutOutline.map.remove(view.id)
    }
}

final class LayoutOutlineAnchorView: NSView {
    let id: UUID

    init(id: UUID) {
        self.id = id
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("LayoutOutlineAnchorView is built in code")
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        LayoutOutline.map.setWindow(window, of: id)
    }
}

/// Follows the pointer over one window, key or not; `onHover` misses a view with hit testing off.
private final class LayoutOutlinePointerTracker: NSResponder {
    private let window: ObjectIdentifier
    private weak var content: NSView?
    private var area: NSTrackingArea?

    init(window: NSWindow) {
        self.window = ObjectIdentifier(window)
        content = window.contentView
        super.init()
        let area = NSTrackingArea(
            rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self)
        content?.addTrackingArea(area)
        self.area = area
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("LayoutOutlinePointerTracker is built in code")
    }

    func stop() {
        if let area { content?.removeTrackingArea(area) }
        area = nil
    }

    // Overrides, not new `@objc` methods: AppKit sends `mouseMoved:`, and only an override has it.
    override func mouseEntered(with event: NSEvent) { report(event) }
    override func mouseMoved(with event: NSEvent) { report(event) }

    override func mouseExited(with event: NSEvent) {
        LayoutOutline.map.pointerMoved(to: nil, in: window)
    }

    private func report(_ event: NSEvent) {
        guard let content else { return }
        let point = content.convert(event.locationInWindow, from: nil)
        let global = content.isFlipped ? point : CGPoint(x: point.x, y: content.bounds.height - point.y)
        LayoutOutline.map.pointerMoved(to: global, in: window)
    }
}
#endif
