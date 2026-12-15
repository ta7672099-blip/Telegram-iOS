import Foundation

/// Positions are in the chat's unrotated coordinate space, except for landed flakes.
struct ChatSnowflake {
    struct Surface {
        let id: UInt32
        let frame: CGRect
    }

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

    var opacity: CGFloat {
        return max(0, min(1, (2.4 - self.age) / 1.2))
    }

    /// False retires a flake when its message disappears, it melts, or it leaves the viewport.
    mutating func advance(seconds: CGFloat, time: CGFloat, bounds: CGRect, surfaces: [Surface]) -> Bool {
        if let id = self.restingOn {
            self.age += seconds
            return self.opacity > 0 && surfaces.contains(where: { $0.id == id })
        }
        let y = self.position.y
        self.position.y += self.speed * seconds
        self.position.x += sin(time * 0.9 + self.speed) * 5 * seconds
        if self.canLand {
            for surface in surfaces {
                let frame = surface.frame
                let top = frame.minY - 1
                if y < top, self.position.y >= top, self.position.x > frame.minX + 16,
                   self.position.x < frame.maxX - 16, bounds.contains(self.position) {
                    self.restingOn = surface.id
                    self.fraction = (self.position.x - frame.minX) / frame.width
                    break
                }
            }
        }
        return self.position.y <= bounds.maxY + 4
    }
}
