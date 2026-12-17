import UIKit

// Expected: the hat stays on the avatar, flakes fall behind labels and settle at the
// upper edges, attached flakes move with the rows during the scroll and fade within
// 2.8 s, all flakes disappear when visibility is switched off at the end.
@main
final class Scene: UIResponder, UIApplicationDelegate {
    var window: UIWindow?
    private var snow: ChatSnowView!
    private let rows = UIView()
    private var surfaces: [(UInt32, CALayer)] = []
    private var previous: CFTimeInterval?
    private var elapsed: CFTimeInterval = 0
    private var frames = 0
    private var sawSettledSnow = false
    private var sawMeltingSnow = false
    private let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]

    private func signal(_ name: String) {
        try! "frames=\(frames) landed=\(sawSettledSnow) melted=\(sawMeltingSnow)".write(
            to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8
        )
    }

    @objc private func frame(_ link: CADisplayLink) {
        guard UIApplication.shared.applicationState == .active else { return }
        guard let last = previous else {
            if frames == 0 {
                signal("ready")
                frames += 1
            }
            guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("begin").path) else { return }
            previous = link.timestamp
            snow.visible = true
            return
        }
        // Slow virtual machines may draw very few frames per wall-clock second.
        // Match the time cap in the real snow renderer so every phase is recorded.
        elapsed += min(0.08, link.timestamp - last)
        previous = link.timestamp
        frames += 1
        let scroll = CGFloat(max(0, min(1, (elapsed - 3) / 0.8)))
        rows.transform = CGAffineTransform(translationX: 0, y: -42 * scroll)
        let layers: [CALayer] = surfaces.flatMap { $0.1.sublayers ?? [] }
        let children = layers.filter { $0.anchorPoint.y == 0.9 }
        precondition(children.allSatisfy { $0.position.y == 0 })
        sawSettledSnow = sawSettledSnow || !children.isEmpty
        sawMeltingSnow = sawMeltingSnow || children.contains { $0.opacity > 0 && $0.opacity < 0.95 }
        if elapsed > 7 && snow.visible {
            snow.visible = false
            precondition(snow.layer.sublayers?.isEmpty ?? true)
        }
        if elapsed > 8 {
            precondition(children.isEmpty && !snow.visible && sawSettledSnow && sawMeltingSnow)
            link.invalidate()
            signal("done")
        }
    }

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        let window = UIWindow(frame: UIScreen.main.bounds)
        let controller = UIViewController()
        window.rootViewController = controller
        self.window = window
        window.makeKeyAndVisible()
        let root = controller.view!
        root.backgroundColor = UIColor(red: 0.1, green: 0.22, blue: 0.34, alpha: 1)
        let avatar = UIView(frame: CGRect(x: 28, y: 92, width: 60, height: 60))
        avatar.backgroundColor = .systemTeal
        avatar.layer.cornerRadius = 30
        root.addSubview(avatar)
        let hat = UIImageView(image: avatarHolidayHat)
        hat.frame = CGRect(x: 7, y: -9, width: 34, height: 21.5)
        avatar.addSubview(hat)

        rows.frame = root.bounds
        root.addSubview(rows)
        for i in 0 ..< 7 {
            let label = UILabel(frame: CGRect(x: i % 2 == 0 ? 20 : 100, y: 215 + 84 * i, width: 240, height: 50))
            label.layer.backgroundColor = (i % 2 == 0 ? UIColor.systemIndigo : UIColor.systemBlue).cgColor
            label.layer.cornerRadius = 14
            label.text = "Сообщение  " + String(i + 1)
            label.textColor = .white
            label.textAlignment = .center
            rows.addSubview(label)
            surfaces.append((UInt32(i), label.layer))
        }
        snow = ChatSnowView(viewport: { $0.bounds }, visibleBubbles: { [weak self] in self?.surfaces ?? [] })
        root.insertSubview(snow, at: 0)
        precondition(snow.hitTest(.zero, with: nil) == nil)
        let link = CADisplayLink(target: self, selector: #selector(self.frame(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        link.add(to: .main, forMode: .common)
        return true
    }
}
