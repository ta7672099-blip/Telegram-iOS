import UIKit

final class ChatSnowView: UIView {
    @MainActor private final class Driver: NSObject {
        weak var owner: ChatSnowView?
        @objc func advance() { self.owner?.tick() }
    }

    private let driver = Driver()
    private var link: CADisplayLink?
    private let viewport: (UIView) -> CGRect
    private let visibleBubbles: () -> [(UInt32, CALayer)]
    private var particles: [(ChatSnowflake, CALayer)] = []
    private var lastTime: CFTimeInterval = 0
    private var active = UIApplication.shared.applicationState == .active
    var visible = false {
        didSet { self.updateActivity() }
    }

    init(viewport: @escaping (UIView) -> CGRect, visibleBubbles: @escaping () -> [(UInt32, CALayer)]) {
        self.viewport = viewport
        self.visibleBubbles = visibleBubbles
        super.init(frame: .zero)
        self.driver.owner = self
        self.isUserInteractionEnabled = false
        self.accessibilityElementsHidden = true
        self.clipsToBounds = true
        let center = NotificationCenter.default
        for name in [UIAccessibility.reduceMotionStatusDidChangeNotification,
                     UIApplication.didBecomeActiveNotification, UIApplication.willResignActiveNotification] {
            center.addObserver(self, selector: #selector(self.changed(_:)), name: name, object: nil)
        }
    }

    required init?(coder: NSCoder) { return nil }

    deinit {
        self.link?.invalidate()
        for (_, layer) in self.particles { layer.removeFromSuperlayer() }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        self.updateActivity()
    }

    @objc private func changed(_ note: Notification) {
        if note.name == UIApplication.willResignActiveNotification { self.active = false }
        if note.name == UIApplication.didBecomeActiveNotification { self.active = true }
        self.updateActivity()
    }

    private func updateActivity() {
        guard self.visible, self.active, self.window != nil,
              !UIAccessibility.isReduceMotionEnabled else {
            self.link?.invalidate()
            self.link = nil
            self.clearParticles()
            return
        }
        if self.link == nil {
            self.lastTime = CACurrentMediaTime()
            let link = CADisplayLink(target: self.driver, selector: #selector(Driver.advance))
            link.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    private func clearParticles() {
        for (_, layer) in self.particles { layer.removeFromSuperlayer() }
        self.particles.removeAll()
    }

    // The bottom spoke ends at y = 9. Use this same point as the layer anchor in
    // flight and at rest, so shrinking never lifts a flake off its message.
    private static let image = UIGraphicsImageRenderer(size: CGSize(width: 10, height: 10)).image { renderer in
        let context = renderer.cgContext
        context.translateBy(x: 5, y: 5)
        context.setLineCap(.round)
        context.setLineWidth(1.0)
        context.setStrokeColor(UIColor.white.cgColor)
        context.setShadow(offset: .zero, blur: 1.2, color: UIColor(red: 0.06, green: 0.28, blue: 0.54, alpha: 0.9).cgColor)
        for _ in 0 ..< 6 {
            context.move(to: .zero)
            context.addLine(to: CGPoint(x: 0, y: 3.6))
            for x in [-1.0, 1.0] {
                context.move(to: CGPoint(x: 0, y: 1.9))
                context.addLine(to: CGPoint(x: x, y: 2.8))
            }
            context.rotate(by: .pi / 3)
        }
        context.strokePath()
    }.cgImage

    private func spawn(bounds: CGRect, seed: Bool, surfaces: [ChatSnowflake.Surface]) -> ChatSnowflake {
        if self.particles.count.isMultiple(of: 3) || (!seed && Bool.random()) {
            for target in surfaces.shuffled() where target.frame.width > 32 {
                let edge = target.frame.insetBy(dx: target.inset, dy: 0)
                let x = CGFloat.random(in: edge.minX ... edge.maxX)
                guard var start = ChatSnowflake.approach(target, x: x, bounds: bounds, surfaces: surfaces) else { continue }
                if seed {
                    start.y = max(start.y, target.frame.minY - CGFloat.random(in: 25 ... 75))
                }
                return ChatSnowflake(position: start, speed: CGFloat.random(in: 24 ... 38), canLand: true)
            }
        }
        let start = CGPoint(x: CGFloat.random(in: 0 ... bounds.width), y: seed ? CGFloat.random(in: 0 ... bounds.height) : 0)
        return ChatSnowflake(position: start, speed: CGFloat.random(in: 16 ... 34), canLand: Bool.random())
    }

    private func tick() {
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(now - self.lastTime, 0.08))
        self.lastTime = now
        self.renderFrame(seconds: dt, time: CGFloat(now))
    }

    /// The offline chat recorder advances this same renderer at fixed intervals.
    func renderFrame(seconds dt: CGFloat, time: CGFloat) {
        guard let parent = self.superview else { return }
        let rect = self.viewport(parent).intersection(parent.bounds)
        guard !rect.isEmpty else { self.clearParticles(); return }
        if self.frame != rect { self.frame = rect }

        var surfaces: [ChatSnowflake.Surface] = []
        var layers: [UInt32: CALayer] = [:]
        for (id, layer) in self.visibleBubbles() {
            let frame = layer.convert(layer.bounds, to: self.layer)
            guard frame.width > 32, self.bounds.intersects(frame) else { continue }
            surfaces.append(.init(id: id, frame: frame))
            layers[id] = layer
        }

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let count = min(64, max(12, Int(rect.width * rect.height / 7500)))
        let seed = self.particles.isEmpty
        while self.particles.count < count {
            let layer = CALayer()
            layer.contents = Self.image
            let flake = self.spawn(bounds: self.bounds, seed: seed, surfaces: surfaces)
            let side = flake.canLand ? CGFloat.random(in: 8 ... 10) : CGFloat.random(in: 4 ... 6)
            layer.anchorPoint = CGPoint(x: 0.5, y: 0.9)
            layer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            self.layer.addSublayer(layer)
            self.particles.append((flake, layer))
        }
        for i in self.particles.indices.reversed() {
            var flake = self.particles[i].0
            let layer = self.particles[i].1
            let previous = flake.restingOn
            guard i < count, flake.advance(seconds: dt, time: time, bounds: self.bounds, surfaces: surfaces) else {
                layer.removeFromSuperlayer()
                self.particles.remove(at: i)
                continue
            }
            layer.isHidden = flake.covered(by: surfaces)
            if let id = flake.restingOn {
                // Both the message and its background layer must still match. Never
                // transfer a settled flake to a replacement or recycled bubble.
                guard let bubble = layers[id], previous == nil || layer.superlayer === bubble else {
                    layer.removeFromSuperlayer()
                    self.particles.remove(at: i)
                    continue
                }
                let contact = CGPoint(x: bubble.bounds.minX + flake.fraction * bubble.bounds.width, y: bubble.bounds.minY)
                if previous == nil {
                    // A second flake directly on top would make a melting one appear to grow again.
                    let crowded = self.particles.contains { particle in
                        return particle.1.superlayer === bubble && abs(particle.1.position.x - contact.x) < 12
                    }
                    if crowded {
                        layer.removeFromSuperlayer()
                        self.particles.remove(at: i)
                        continue
                    }
                    bubble.addSublayer(layer)
                }
                layer.position = contact
                layer.setAffineTransform(CGAffineTransform(scaleX: flake.scale, y: flake.scale))
            } else {
                layer.position = flake.position
            }
            layer.opacity = Float(flake.opacity) * (flake.canLand ? 0.96 : 0.67)
            self.particles[i].0 = flake
        }
    }
}
