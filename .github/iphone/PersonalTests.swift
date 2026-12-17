import Foundation

@main
struct PersonalTests {
    static func storage() throws {
        let manager = FileManager.default
        let scratch = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let suite = UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer {
            defaults.removePersistentDomain(forName: suite)
            try? manager.removeItem(at: scratch)
        }
        let support = scratch.appendingPathComponent("AppSupport")
        let group = scratch.appendingPathComponent("Shared")
        let first = try SGAppStorage.resolve(group: nil, support: support, defaults: defaults)
        precondition(first.isPrivate && first.container != support)
        let key = first.container.appendingPathComponent("telegram-data/.tempkey")
        let token = Data(UUID().uuidString.utf8)
        try token.write(to: key, options: .atomic)
        for candidate in [nil, group] {
            let reopened = try SGAppStorage.resolve(group: candidate, support: support, defaults: defaults)
            precondition(reopened.isPrivate && reopened.container == first.container)
            let restored = try Data(contentsOf: reopened.container.appendingPathComponent("telegram-data/.tempkey"))
            precondition(restored == token)
        }
        precondition(!manager.fileExists(atPath: group.path))
        defaults.removePersistentDomain(forName: suite)
        let otherSupport = scratch.appendingPathComponent("OtherSupport")
        let shared = try SGAppStorage.resolve(group: group, support: otherSupport, defaults: defaults)
        precondition(!shared.isPrivate && shared.container == group)
        do {
            _ = try SGAppStorage.resolve(group: nil, support: otherSupport, defaults: defaults)
            fatalError("Never switch a shared installation to an empty database.")
        } catch SGAppStorage.Failure.missingGroup {}
        precondition(!manager.fileExists(atPath: otherSupport.path))
        print("PASS • first launch without App Group, persistent local key, shared launch, interrupted group access")
    }

    static func main() throws {
        try storage()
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
        precondition(!fast.covered(by: [bubble]))
        precondition(slow.advance(seconds: 1.1, time: 1.6, bounds: bounds, surfaces: [bubble]))
        precondition(slow.covered(by: [bubble]) && !slow.covered(by: []))
        let fraction = fast.fraction
        let hit = fast.position
        precondition(hit.y == bubble.frame.minY)
        let scrolled = ChatSnowflake.Surface(id: 81, frame: bubble.frame.offsetBy(dx: 25, dy: 45))
        precondition(fast.advance(seconds: ChatSnowflake.hold, time: 2, bounds: bounds, surfaces: [scrolled]))
        precondition(fast.position.y == hit.y + 45 && abs(fast.position.x - hit.x - 25) < 0.001)
        precondition(fast.fraction == fraction && fast.opacity == 1 && fast.scale == 1)
        var recycled = fast
        precondition(!recycled.advance(seconds: 0.1, time: 2, bounds: bounds, surfaces: [.init(id: 82, frame: bubble.frame)]))
        var offscreen = fast
        precondition(!offscreen.advance(seconds: 0.01, time: 2, bounds: bounds, surfaces: [
            .init(id: 81, frame: bubble.frame.offsetBy(dx: 0, dy: -100))
        ]))
        let fixedTip = fast.position
        for step in 1 ... 49 {
            let previous = fast
            precondition(fast.advance(seconds: ChatSnowflake.melt / 50, time: 2, bounds: bounds, surfaces: [scrolled]))
            precondition(fast.position == fixedTip && fast.scale < previous.scale && fast.opacity < previous.opacity)
            if step == 25 { precondition(abs(fast.opacity - 0.5) < 0.001) }
        }
        precondition(!fast.advance(seconds: 0.04, time: 3, bounds: bounds, surfaces: [scrolled]))
        precondition(fast.scale == 0 && fast.opacity == 0)
        // A dropped frame must leave the tip on the first crossed edge, in either column.
        for x in [CGFloat(10), 175] {
            let upper = ChatSnowflake.Surface(id: 1, frame: CGRect(x: x, y: 70, width: 200, height: 36))
            let lower = ChatSnowflake.Surface(id: 2, frame: upper.frame.offsetBy(dx: 0, dy: 96))
            var flake = ChatSnowflake(position: CGPoint(x: x + 80, y: 69), speed: 30, canLand: true)
            precondition(flake.advance(seconds: 4, time: 1, bounds: bounds, surfaces: [lower, upper]))
            precondition(flake.restingOn == 1 && flake.position.y == 70 && abs(flake.position.x - x - 80) <= 4 / 30)
            let start = ChatSnowflake.approach(lower, x: x + 80, bounds: bounds, surfaces: [upper, lower])
            precondition(start?.y == upper.frame.maxY)
            let obscured = ChatSnowflake.Surface(id: 3, frame: lower.frame.offsetBy(dx: 0, dy: -40))
            precondition(ChatSnowflake.approach(lower, x: x + 80, bounds: bounds, surfaces: [obscured]) == nil)
            var hidden = ChatSnowflake(position: CGPoint(x: x + 80, y: 165), speed: 30, canLand: true)
            precondition(hidden.advance(seconds: 0.1, time: 1, bounds: bounds, surfaces: [obscured, lower]))
            precondition(hidden.restingOn == nil)
        }
        print("PASS • both columns, first contact, occlusion, scrolling, reuse, fixed tip and melting")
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
