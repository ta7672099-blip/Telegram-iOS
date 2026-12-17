import UIKit
import TelegramCore
import ChatMessageBubbleItemNode
import ChatHistoryListViewBackend
import Display

/// A disconnected conversation using real text bubbles, the rotated chat list and
/// the shipping renderer. Only the backdrop, title and messages are fixtures.
/// Expect both edges to catch flakes, a 1.15 s hold, 1.65 s of uniform shrink and
/// fade, no drift during the scroll, and no flakes left when the scene closes.
@MainActor
final class SnowChatRecording: NSObject {
    private let host: WidgetHarnessListHost
    private let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    private var snow: ChatSnowView!
    private var frameIndex = 0
    private var capture: UIGraphicsImageRenderer?
    private var moved: CGFloat = 0
    private var started = false
    private var left = false
    private var right = false
    private var melted = false
    private var followed = false
    private var lastPositions: [ObjectIdentifier: (UInt32, CGFloat, CGFloat)] = [:]

    init(host: WidgetHarnessListHost, view: UIView) {
        self.host = host
        super.init()
        let lines = [
            "Уже вышла?", "Да, иду мимо парка", "Как там на улице?", "Тихо и совсем светло",
            "А у нас всё ещё дождь", "Посмотри в окно!", "Первый снег!", "И крупными хлопьями",
            "Идём гулять?", "Давай к реке", "Встретимся у моста?", "Буду через десять минут",
            "Бери варежки", "Уже в кармане", "Я захвачу термос", "С чаем?",
            "С какао и корицей", "Тогда я за булочками", "Видишь огни на ёлке?", "Да, они уже горят!",
            "На льду такие блики", "Я у фонаря", "Вижу тебя!", "И я тебя"
        ]
        let top = view.safeAreaInsets.top + WidgetHarnessRootViewController.readoutHeight
        let backdrop = CAGradientLayer()
        backdrop.frame = view.bounds
        backdrop.colors = [UIColor(red: 0.075, green: 0.155, blue: 0.26, alpha: 1).cgColor,
                           UIColor(red: 0.075, green: 0.25, blue: 0.32, alpha: 1).cgColor]
        view.layer.insertSublayer(backdrop, at: 0)
        let header = UIView(frame: CGRect(x: 0, y: 0, width: view.bounds.width, height: top))
        header.backgroundColor = UIColor(red: 0.065, green: 0.11, blue: 0.18, alpha: 1)
        let name = UILabel(frame: CGRect(x: 0, y: top - 42, width: view.bounds.width, height: 22))
        name.font = .systemFont(ofSize: 17, weight: .semibold)
        name.textColor = .white
        name.textAlignment = .center
        name.text = "Аня"
        header.addSubview(name)
        let detail = UILabel(frame: name.frame.offsetBy(dx: 0, dy: 17))
        detail.font = .systemFont(ofSize: 12)
        detail.textColor = .lightGray
        detail.textAlignment = .center
        detail.text = "тестовый чат"
        header.addSubview(detail)
        view.addSubview(header)
        host.load(posts: [], chatLines: lines)
        snow = ChatSnowView(viewport: { parent in
            return parent.bounds.inset(by: UIEdgeInsets(top: top, left: 0, bottom: parent.safeAreaInsets.bottom, right: 0))
        }, visibleBubbles: { [weak self] in self?.bubbles() ?? [] })
        view.insertSubview(snow, belowSubview: host.node.view)
        precondition(snow.hitTest(.zero, with: nil) == nil)
        let link = CADisplayLink(target: self, selector: #selector(self.step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
        link.add(to: .main, forMode: .common)
    }

    private func bubbles() -> [(UInt32, CALayer)] {
        var result: [(UInt32, CALayer)] = []
        host.listView.forEachVisibleItemNode { node in
            guard let bubble = node as? ChatMessageBubbleItemNode,
                  let id = bubble.item?.message.stableId, let layer = bubble.snowLandingLayer else { return }
            result.append((id, layer))
        }
        return result
    }

    private func signal(_ name: String) {
        let text = "incoming=\(left) outgoing=\(right) melting=\(melted) follows=\(followed) scroll=\(moved)"
        try! text.write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
    }

    @objc private func step(_ link: CADisplayLink) {
        guard UIApplication.shared.applicationState == .active, let parent = snow.superview else { return }
        let current = bubbles()
        if !started {
            guard current.count >= 4 else { return }
            started = true
            signal("ready")
        }
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        if capture == nil {
            guard FileManager.default.fileExists(atPath: folder.appendingPathComponent("begin").path) else { return }
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            format.opaque = true
            capture = UIGraphicsImageRenderer(bounds: parent.bounds, format: format)
        }

        // simctl may drop whole seconds on a busy Intel host. Also capture the
        // live layer tree at each simulation step, with no interpolation.
        let time = CGFloat(frameIndex) / 30

        // Two real scrolls through the backend, one in each direction.
        func ease(_ t: CGFloat) -> CGFloat {
            let v = min(1, max(0, t))
            return v * v * (3 - 2 * v)
        }
        let offset = 120 * ease((time - 2.25) / 1.15) - 103 * ease((time - 5.85) / 1.15)
        let delta = offset - moved
        if abs(delta) > 0.01 {
            _ = host.listView.scrollWithDirection(delta > 0 ? .down : .up, distance: abs(delta))
            moved = offset
        }
        snow.renderFrame(seconds: 1.0 / 30.0, time: time)
        let bytes = capture!.pngData { canvas in
            parent.layer.render(in: canvas.cgContext)
        }
        let name = String(format: "chat-%03d.png", frameIndex)
        try! bytes.write(to: folder.appendingPathComponent(name))
        frameIndex += 1
        var positions: [ObjectIdentifier: (UInt32, CGFloat, CGFloat)] = [:]
        for (id, bubble) in bubbles() {
            let frame = bubble.convert(bubble.bounds, to: parent.layer)
            for child in bubble.sublayers ?? [] where child.anchorPoint.y == 0.9 && child.bounds.width <= 10 {
                let key = ObjectIdentifier(child)
                let tip = bubble.convert(child.position, to: parent.layer)
                precondition(abs(tip.y - frame.minY) < 0.1)
                if frame.midX < parent.bounds.midX { left = true } else { right = true }
                let scale = child.affineTransform().a
                if child.opacity > 0.07 && child.opacity < 0.8 && scale < 0.98 { melted = true }
                if let old = lastPositions[key], old.0 == id, abs(tip.y - old.1) > 0.2 && abs(tip.x - old.2) < 0.1 {
                    followed = true
                }
                positions[key] = (id, tip.y, tip.x)
            }
        }
        lastPositions = positions
        if time >= 9.0 {
            link.invalidate()
            signal("done")
            snow.visible = false
            precondition(snow.layer.sublayers?.isEmpty ?? true)
            for (_, bubble) in bubbles() {
                let children: [CALayer] = bubble.sublayers ?? []
                precondition(!children.contains { $0.anchorPoint.y == 0.9 })
            }
            signal("cleared")
        }
    }
}
