import Foundation

@main
struct PersonalTests {
    static func main() {
        let options: [SGPersonalOption] = [.hats, .snow, .deletionMarkers]
        precondition(options.allSatisfy { !$0.enabled })
        SGPersonalOption.hats.enabled = true
        precondition(SGPersonalOption.hats.enabled && !SGPersonalOption.snow.enabled)
        SGPersonalOption.snow.enabled = true
        SGPersonalOption.hats.enabled = false
        precondition(SGPersonalOption.snow.enabled && !SGPersonalOption.deletionMarkers.enabled)
        for option in options { UserDefaults.standard.removeObject(forKey: option.changed.rawValue) }

        let bounds = CGRect(x: 0, y: 0, width: 390, height: 800)
        let bubble = ChatSnowflake.Surface(id: 81, frame: CGRect(x: 50, y: 90, width: 200, height: 50))
        var slow = ChatSnowflake(position: CGPoint(x: 150, y: 75), speed: 15, canLand: false)
        var fast = ChatSnowflake(position: CGPoint(x: 150, y: 75), speed: 30, canLand: true)
        for i in 1 ... 15 {
            precondition(slow.advance(seconds: 1 / 30, time: CGFloat(i) / 30, bounds: bounds, surfaces: [bubble]))
            precondition(fast.advance(seconds: 1 / 30, time: CGFloat(i) / 30, bounds: bounds, surfaces: [bubble]))
        }
        precondition(slow.position.y < fast.position.y && fast.restingOn == bubble.id && slow.restingOn == nil)
        let fraction = fast.fraction
        let scrolled = ChatSnowflake.Surface(id: 81, frame: bubble.frame.offsetBy(dx: 25, dy: 45))
        precondition(fast.advance(seconds: 1.6, time: 2, bounds: bounds, surfaces: [scrolled]))
        precondition(fast.fraction == fraction && fast.opacity > 0 && fast.opacity < 1)
        var recycled = fast
        precondition(!recycled.advance(seconds: 0.1, time: 2, bounds: bounds, surfaces: [.init(id: 82, frame: bubble.frame)]))
        precondition(!fast.advance(seconds: 1, time: 3, bounds: bounds, surfaces: [scrolled]))
        var corner = ChatSnowflake(position: CGPoint(x: 51, y: 88), speed: 20, canLand: true)
        precondition(corner.advance(seconds: 0.1, time: 1, bounds: bounds, surfaces: [bubble]))
        precondition(corner.restingOn == nil)
        precondition(!corner.advance(seconds: 60, time: 61, bounds: bounds, surfaces: []))

        var history = DeletionMarkers<Int>()
        func observe(_ eligible: Set<Int>, _ present: Set<Int>, deleted: Set<Int> = [], hasEarlier: Bool = false) -> [Int] {
            return history.update(eligible: eligible, present: present, hasEarlier: hasEarlier, hasLater: false, confirmed: {
                return Array(deleted.intersection($0))
            })
        }
        // 4 represents a timer, so it is present but never eligible.
        precondition(observe([1, 3, 5], [1, 3, 4, 5], deleted: [2]).isEmpty)
        precondition(observe([1, 5], [1, 5], deleted: [2, 3, 4]) == [3])
        precondition(observe([1, 5], [1, 5]) == [3])
        precondition(observe([5], [5], hasEarlier: true).isEmpty)
        precondition(observe([1, 5], [1, 5]).isEmpty)
        precondition(observe([1], [1], deleted: [5]) == [5])
        precondition(observe([1, 5], [1, 5]).isEmpty)
        precondition(observe([], [], deleted: [1, 5]).isEmpty)
        precondition(observe(Set(1...100), Set(1...100)).isEmpty)
        precondition(observe([100], [100], deleted: Set(1...99)).count == 64)

        for bits in 0 ..< 64 {
            let rule = PhotoExportPolicy(protected: bits & 1 != 0, hasTimer: bits & 2 != 0,
                                         ephemeral: bits & 4 != 0, expired: bits & 8 != 0,
                                         paid: bits & 16 != 0, invoice: bits & 32 != 0)
            precondition(rule.allowsExport == (bits == 0))
        }
        print("PASS • independent defaults, snowfall, scrolling, melt, deletion positions and 64 export combinations")
    }
}
