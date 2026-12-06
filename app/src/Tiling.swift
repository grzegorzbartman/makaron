import CoreGraphics

enum TileLayout {
    case dwindle, accordion
}

enum Direction: String {
    case left, right, up, down
}

/// A dwindle tree, as in Hyprland. A split without a fixed direction puts its children side by side when its
/// area is wider than tall, and one above the other otherwise.
indirect enum TileNode: Equatable {
    case window(CGWindowID)
    case split(vertical: Bool?, ratio: CGFloat, first: TileNode, second: TileNode)

    var windows: [CGWindowID] {
        switch self {
        case .window(let id): [id]
        case .split(_, _, let first, let second): first.windows + second.windows
        }
    }

    func inserting(_ new: CGWindowID, nextTo target: CGWindowID) -> TileNode {
        switch self {
        case .window(let id) where id == target: .split(vertical: nil, ratio: 0.5, first: self, second: .window(new))
        case .window: self
        case .split(let vertical, let ratio, let first, let second):
            .split(vertical: vertical, ratio: ratio, first: first.inserting(new, nextTo: target),
                   second: second.inserting(new, nextTo: target))
        }
    }

    func removing(_ removed: CGWindowID) -> TileNode? {
        switch self {
        case .window(let id): id == removed ? nil : self
        case .split(let vertical, let ratio, let first, let second):
            switch (first.removing(removed), second.removing(removed)) {
            case (let first?, let second?): .split(vertical: vertical, ratio: ratio, first: first, second: second)
            case (let only?, nil), (nil, let only?): only
            case (nil, nil): nil
            }
        }
    }

    func swapping(_ a: CGWindowID, _ b: CGWindowID) -> TileNode {
        switch self {
        case .window(let id): .window(id == a ? b : id == b ? a : id)
        case .split(let vertical, let ratio, let first, let second):
            .split(vertical: vertical, ratio: ratio, first: first.swapping(a, b), second: second.swapping(a, b))
        }
    }

    var balanced: TileNode {
        switch self {
        case .window: self
        case .split(let vertical, _, let first, let second):
            .split(vertical: vertical, ratio: 0.5, first: first.balanced, second: second.balanced)
        }
    }

    /// Frames relative to the work area. `aspect` is the work area's width over its height.
    func frames(in rect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), aspect: CGFloat) -> [CGWindowID: CGRect] {
        switch self {
        case .window(let id): return [id: rect]
        case .split(let vertical, let ratio, let first, let second):
            let (a, b) = TileNode.divide(rect, vertical: TileNode.isVertical(vertical, rect, aspect), ratio: ratio)
            return first.frames(in: a, aspect: aspect).merging(second.frames(in: b, aspect: aspect)) { a, _ in a }
        }
    }

    /// Moves the nearest split above `window` that divides along `vertical`. `ratio` gets the window's side of
    /// that split (true for the first child), the split's area, and its ratio, and returns the new ratio.
    func resizing(_ window: CGWindowID, vertical wanted: Bool, in rect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1),
                  aspect: CGFloat, ratio newRatio: (Bool, CGRect, CGFloat) -> CGFloat) -> TileNode? {
        guard case .split(let fixed, let ratio, let first, let second) = self else { return nil }
        let vertical = TileNode.isVertical(fixed, rect, aspect)
        let (a, b) = TileNode.divide(rect, vertical: vertical, ratio: ratio)
        let inFirst = first.windows.contains(window)
        guard inFirst || second.windows.contains(window) else { return nil }
        if inFirst, let resized = first.resizing(window, vertical: wanted, in: a, aspect: aspect, ratio: newRatio) {
            return .split(vertical: fixed, ratio: ratio, first: resized, second: second)
        }
        if !inFirst, let resized = second.resizing(window, vertical: wanted, in: b, aspect: aspect, ratio: newRatio) {
            return .split(vertical: fixed, ratio: ratio, first: first, second: resized)
        }
        guard vertical == wanted else { return nil }
        let clamped = min(max(newRatio(inFirst, rect, ratio), Config.minSplitRatio), 1 - Config.minSplitRatio)
        return .split(vertical: fixed, ratio: clamped, first: first, second: second)
    }

    /// Turns the split that directly holds `window` from side by side to one above the other, or back.
    func flipping(_ window: CGWindowID, in rect: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1), aspect: CGFloat) -> TileNode {
        guard case .split(let fixed, let ratio, let first, let second) = self else { return self }
        let vertical = TileNode.isVertical(fixed, rect, aspect)
        if first == .window(window) || second == .window(window) {
            return .split(vertical: !vertical, ratio: ratio, first: first, second: second)
        }
        let (a, b) = TileNode.divide(rect, vertical: vertical, ratio: ratio)
        return .split(vertical: fixed, ratio: ratio, first: first.flipping(window, in: a, aspect: aspect),
                      second: second.flipping(window, in: b, aspect: aspect))
    }

    private static func isVertical(_ fixed: Bool?, _ rect: CGRect, _ aspect: CGFloat) -> Bool {
        fixed ?? (rect.height >= rect.width * aspect)
    }

    private static func divide(_ rect: CGRect, vertical: Bool, ratio: CGFloat) -> (CGRect, CGRect) {
        vertical
            ? rect.divided(atDistance: rect.height * ratio, from: .minYEdge)
            : rect.divided(atDistance: rect.width * ratio, from: .minXEdge)
    }
}

struct TiledDesktop {
    var layout = TileLayout.dwindle
    var root: TileNode?
    var floating: Set<CGWindowID> = []
    var zoomed: CGWindowID?

    var tiled: [CGWindowID] { root?.windows ?? [] }

    /// Brings the tree in line with the tileable windows on the desktop. New windows split the focused window, or
    /// the window added before them, so several new windows wind in a spiral like Hyprland's dwindle. A floating
    /// window stays floating while it exists, also while its app is hidden.
    mutating func reconcile(with windows: [CGWindowID], existing: Set<CGWindowID>, focused: CGWindowID?) {
        floating.formIntersection(existing)
        let wanted = windows.filter { !floating.contains($0) }
        for gone in tiled where !wanted.contains(gone) { root = root?.removing(gone) }
        var target = focused.flatMap { tiled.contains($0) ? $0 : nil } ?? tiled.last
        for new in wanted where !tiled.contains(new) {
            root = target.flatMap { root?.inserting(new, nextTo: $0) } ?? .window(new)
            target = new
        }
        if let zoomed, !tiled.contains(zoomed) { self.zoomed = nil }
    }

    /// `accordionStep` is the accordion padding relative to the work area's width.
    func frames(aspect: CGFloat, accordionStep: CGFloat) -> [CGWindowID: CGRect] {
        let whole = CGRect(x: 0, y: 0, width: 1, height: 1)
        var frames: [CGWindowID: CGRect]
        switch layout {
        case .dwindle:
            frames = root?.frames(aspect: aspect) ?? [:]
        case .accordion:
            let windows = tiled
            frames = Dictionary(uniqueKeysWithValues: windows.enumerated().map { index, id in
                let before = CGFloat(index) * accordionStep
                let after = CGFloat(windows.count - 1 - index) * accordionStep
                return (id, CGRect(x: before, y: 0, width: 1 - before - after, height: 1))
            })
        }
        if let zoomed { frames[zoomed] = whole }
        return frames
    }

    static func neighbor(of window: CGWindowID, _ direction: Direction, in frames: [CGWindowID: CGRect]) -> CGWindowID? {
        guard let from = frames[window] else { return nil }
        let epsilon = 0.001
        let candidates = frames.compactMap { id, frame -> (id: CGWindowID, distance: CGFloat, overlap: CGFloat, frame: CGRect)? in
            guard id != window else { return nil }
            let distance: CGFloat
            let overlap: CGFloat
            switch direction {
            case .left: (distance, overlap) = (from.minX - frame.maxX, min(from.maxY, frame.maxY) - max(from.minY, frame.minY))
            case .right: (distance, overlap) = (frame.minX - from.maxX, min(from.maxY, frame.maxY) - max(from.minY, frame.minY))
            case .up: (distance, overlap) = (from.minY - frame.maxY, min(from.maxX, frame.maxX) - max(from.minX, frame.minX))
            case .down: (distance, overlap) = (frame.minY - from.maxY, min(from.maxX, frame.maxX) - max(from.minX, frame.minX))
            }
            return distance > -epsilon && overlap > epsilon ? (id, distance, overlap, frame) : nil
        }
        return candidates.min {
            ($0.distance, -$0.overlap, $0.frame.minY, $0.frame.minX) < ($1.distance, -$1.overlap, $1.frame.minY, $1.frame.minX)
        }?.id
    }
}
