import Foundation

/// All positions describe the lower tip of a flake in the unrotated chat viewport.
struct ChatSnowflake {
    struct Surface {
        let id: UInt32
        let frame: CGRect

        // Stay clear of both the tail and the rounded corners, on either side.
        var inset: CGFloat { min(23, frame.width * 0.4) }

        func accepts(x: CGFloat, bounds: CGRect) -> Bool {
            return frame.width > 32 && x >= frame.minX + inset && x <= frame.maxX - inset
                && bounds.insetBy(dx: 5, dy: 0).contains(CGPoint(x: x, y: frame.minY))
                && frame.minY >= bounds.minY + 10
        }
    }

    static let hold: CGFloat = 1.15
    static let melt: CGFloat = 1.65

    private(set) var position: CGPoint
    let speed: CGFloat
    let canLand: Bool
    private(set) var restingOn: UInt32?
    private(set) var fraction: CGFloat = 0
    private(set) var age: CGFloat = 0

    init(position: CGPoint, speed: CGFloat, canLand: Bool) {
        self.position = position
        self.speed = speed
        self.canLand = canLand
    }

    /// Keep a few unobstructed approaches in the lower half of a dense chat, too.
    /// New flakes start above the viewport or emerge from behind an earlier row.
    static func approach(_ target: Surface, x: CGFloat, bounds: CGRect, surfaces: [Surface]) -> CGPoint? {
        guard target.accepts(x: x, bounds: bounds) else { return nil }
        var startY = bounds.minY
        for other in surfaces where other.id != target.id && other.frame.minY < target.frame.minY {
            if x >= other.frame.minX - 6 && x <= other.frame.maxX + 6 {
                startY = max(startY, other.frame.maxY)
            }
        }
        guard target.frame.minY - startY >= 30 else { return nil }
        return CGPoint(x: x, y: startY)
    }

    var opacity: CGFloat {
        let t = min(1, max(0, (self.age - Self.hold) / Self.melt))
        return (1 - t) * (1 - t) * (1 + 2 * t)
    }

    var scale: CGFloat { sqrt(self.opacity) }

    /// Text must stay legible even when a wallpaper or a theme draws translucent bubbles.
    func covered(by surfaces: [Surface]) -> Bool {
        guard self.restingOn == nil else { return false }
        let body = CGRect(x: self.position.x - 4, y: self.position.y - 8, width: 8, height: 8)
        return surfaces.contains { $0.frame.intersects(body) }
    }

    /// False retires a flake when its message disappears, it melts, or it leaves the viewport.
    mutating func advance(seconds: CGFloat, time: CGFloat, bounds: CGRect, surfaces: [Surface]) -> Bool {
        if let id = self.restingOn {
            self.age += seconds
            guard self.age < Self.hold + Self.melt,
                  let surface = surfaces.first(where: { $0.id == id }) else { return false }
            let x = surface.frame.minX + self.fraction * surface.frame.width
            self.position = CGPoint(x: x, y: surface.frame.minY)
            return surface.accepts(x: x, bounds: bounds)
        }

        let from = self.position
        let dx = sin(time * 0.9 + self.speed) * 4 * seconds
        let dy = self.speed * seconds
        self.position = CGPoint(x: from.x + dx, y: from.y + dy)
        if self.canLand && dy > 0 {
            // Intersect the actual path, even if a slow frame crosses more than one edge.
            for surface in surfaces {
                let top = surface.frame.minY
                guard from.y < top, self.position.y >= top else { continue }
                let x = from.x + dx * ((top - from.y) / dy)
                guard surface.accepts(x: x, bounds: bounds) else { continue }
                let clearance = CGRect(x: x - 5, y: top - 10, width: 10, height: 10)
                guard !surfaces.contains(where: { $0.id != surface.id && $0.frame.intersects(clearance) }) else { continue }
                self.position = CGPoint(x: x, y: top)
                self.restingOn = surface.id
                self.fraction = (x - surface.frame.minX) / surface.frame.width
            }
        }
        return self.position.y <= bounds.maxY + 10
    }
}
