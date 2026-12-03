import SwiftUI

/// Where the name of an outline goes: inside a band, outside a view that the name would cover.
enum LayoutOutlineLabel {
    case topLeading
    case bottomLeading
    case bottomTrailing
    /// Outside the leading edge, at its centre.
    case before
    /// Outside the leading edge, at its top.
    case beforeTop
    /// Outside the trailing edge, at its centre.
    case after
    /// Outside the bottom edge, at its centre.
    case below
}

extension View {
    /// A Debug build draws the view's bounds and `name` while Show View Borders is on.
    @inline(__always)
    func layoutOutline(
        _ name: @autoclosure () -> String, label: LayoutOutlineLabel = .topLeading
    ) -> some View {
        #if DEBUG
        return modifier(LayoutOutline(name: name(), label: label))
        #else
        return self
        #endif
    }
}

#if DEBUG
/// A rect that a view names inside its own bounds, for a layout fact that no view frame shows.
struct LayoutAnnotation {
    let rect: CGRect
    let name: String
    var label = LayoutOutlineLabel.topLeading
}

/// The Show View Borders outline. `UserDefaults` holds the switch, so no owner wires it.
struct LayoutOutline: ViewModifier {
    static let defaultsKey = "debugShowsViewBorders"
    /// One for the app: an outline must know the outlines beside it, in whatever view they are.
    static let map = LayoutOutlineMap()
    private static let annotationDash: [CGFloat] = [4, 3]

    /// The code's own name for the view, so a name read off the screen finds the view.
    let name: String
    let label: LayoutOutlineLabel
    @AppStorage(LayoutOutline.defaultsKey) private var isOn = false
    @State private var id = UUID()

    func body(content: Content) -> some View {
        // The branches are inside the overlays: one around `content` would rebuild the editor.
        content
            .overlay {
                if isOn { outline }
            }
            .overlay(alignment: placement.anchor) {
                // A point on the bounds holds the name: no alignment guide leaves an overlay.
                if isOn {
                    Color.clear.frame(width: 0, height: 0)
                        .overlay(alignment: placement.pin) { nameTag }
                }
            }
    }

    private var outline: some View {
        ZStack {
            if Self.map.hovered == id {
                Rectangle().fill(color.opacity(Theme.Colors.outlineHoverOpacity))
            }
            Rectangle().strokeBorder(color, lineWidth: Theme.Size.hairline)
            LayoutOutlineAnchor(id: id).frame(width: 0, height: 0)
        }
        .onGeometryChange(for: CGRect.self) {
            $0.frame(in: .global)
        } action: {
            Self.map.setFrame($0, of: id)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var nameTag: some View {
        Text(name)
            .font(.system(size: Theme.Size.outlineLabel, weight: .medium))
            .foregroundStyle(Theme.Colors.outlineLabelInk)
            .padding(.horizontal, Theme.Spacing.xxs)
            .background(color)
            .fixedSize()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    /// The point of the bounds that holds the name, and the point of the name that sits on it.
    private var placement: (anchor: Alignment, pin: Alignment) {
        switch label {
        case .topLeading: (.topLeading, .topLeading)
        case .bottomLeading: (.bottomLeading, .bottomLeading)
        case .bottomTrailing: (.bottomTrailing, .bottomTrailing)
        case .before: (.leading, .trailing)
        case .beforeTop: (.topLeading, .topTrailing)
        case .after: (.trailing, .leading)
        case .below: (.bottom, .top)
        }
    }

    private var color: Color {
        Theme.Colors.outlinePalette[Self.map.colorIndices[id] ?? 0]
    }
}

// MARK: - AppKit

extension LayoutOutline {
    /// For an AppKit view's `draw(_:)`: its annotations, dashed and named, while the switch is on.
    @MainActor
    static func draw(_ annotations: @autoclosure () -> [LayoutAnnotation], in view: NSView) {
        guard UserDefaults.standard.bool(forKey: defaultsKey), let window = view.window else { return }
        let hairline = Theme.Size.hairline
        let font = NSFont.systemFont(ofSize: Theme.Size.outlineLabel, weight: .medium)
        // The caller draws after this, so the stroke colour must not leak into it.
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        var drawn: [(frame: CGRect, colorIndex: Int)] = []
        for annotation in annotations() {
            // Only the part in view has neighbours: the rest of a scrolled rect touches nothing.
            let visible = annotation.rect.intersection(view.visibleRect)
            let frame = LayoutOutlineMap.globalRect(visible, of: view)
            let index = map.freeColorIndex(touching: frame, in: window, besides: drawn)
            drawn.append((frame, index))
            let color = NSColor(Theme.Colors.outlinePalette[index])
            let path = NSBezierPath(rect: annotation.rect.insetBy(dx: hairline / 2, dy: hairline / 2))
            path.lineWidth = hairline
            path.setLineDash(annotationDash, count: annotationDash.count, phase: 0)
            color.setStroke()
            path.stroke()
            let name = NSAttributedString(
                string: " \(annotation.name) ",
                attributes: [
                    .font: font, .foregroundColor: NSColor(Theme.Colors.outlineLabelInk),
                    .backgroundColor: color
                ])
            let label = annotation.label
            name.draw(at: label.origin(of: name.size(), on: annotation.rect, isFlipped: view.isFlipped))
        }
    }

    /// AppKit drawing does not observe the switch or the colours, so each change asks for a redraw.
    @MainActor
    static func redrawAnnotations() {
        func invalidate(_ view: NSView) {
            view.needsDisplay = true
            view.subviews.forEach(invalidate)
        }
        // The frame view, not `contentView`: a title-bar accessory is outside the content.
        NSApp.windows.compactMap { $0.contentView?.superview ?? $0.contentView }.forEach(invalidate)
    }
}

extension LayoutOutlineLabel {
    /// The name's drawing origin on `rect`, the same places as the SwiftUI outline uses.
    fileprivate func origin(of size: CGSize, on rect: CGRect, isFlipped: Bool) -> CGPoint {
        let (x, top): (CGFloat, CGFloat) =
            switch self {
            case .topLeading: (rect.minX, 0)
            case .bottomLeading: (rect.minX, rect.height - size.height)
            case .bottomTrailing: (rect.maxX - size.width, rect.height - size.height)
            case .before: (rect.minX - size.width, (rect.height - size.height) / 2)
            case .beforeTop: (rect.minX - size.width, 0)
            case .after: (rect.maxX, (rect.height - size.height) / 2)
            case .below: (rect.midX - size.width / 2, rect.height)
            }
        return CGPoint(x: x, y: isFlipped ? rect.minY + top : rect.maxY - top - size.height)
    }
}

/// The menu bar's switch for the outlines.
struct LayoutOutlineToggle: View {
    @AppStorage(LayoutOutline.defaultsKey) private var isOn = false

    var body: some View {
        Toggle("Show View Borders", isOn: Binding(get: { isOn }, set: { setOn($0) }))
    }

    private func setOn(_ on: Bool) {
        isOn = on
        LayoutOutline.redrawAnnotations()
    }
}
#endif
