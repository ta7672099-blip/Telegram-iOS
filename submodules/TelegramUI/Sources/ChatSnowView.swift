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
    private var active = true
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
            for (_, layer) in self.particles { layer.removeFromSuperlayer() }
            self.particles.removeAll()
            return
        }
        if self.link == nil {
            self.lastTime = CACurrentMediaTime()
            let link = CADisplayLink(target: self.driver, selector: #selector(Driver.advance))
            if #available(iOS 15.0, *) {
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 20, maximum: 30, preferred: 30)
            } else {
                link.preferredFramesPerSecond = 30
            }
            link.add(to: .main, forMode: .common)
            self.link = link
        }
    }

    private static let image = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { renderer in
        let context = renderer.cgContext
        context.translateBy(x: 4, y: 4)
        context.setLineCap(.round)
        context.setLineWidth(1.15)
        context.setStrokeColor(UIColor.white.cgColor)
        context.setShadow(offset: .zero, blur: 1, color: UIColor(red: 0.13, green: 0.43, blue: 0.67, alpha: 0.65).cgColor)
        for _ in 0 ..< 3 {
            context.move(to: CGPoint(x: -2.9, y: 0))
            context.addLine(to: CGPoint(x: 2.9, y: 0))
            context.strokePath()
            context.rotate(by: .pi / 3)
        }
    }.cgImage

    private func tick() {
        guard let parent = self.superview else { return }
        let now = CACurrentMediaTime()
        let dt = CGFloat(min(now - self.lastTime, 0.08))
        self.lastTime = now
        let rect = self.viewport(parent).intersection(parent.bounds)
        guard !rect.isEmpty else { return }
        if self.frame != rect { self.frame = rect }

        var surfaces: [ChatSnowflake.Surface] = []
        var layers: [UInt32: CALayer] = [:]
        for (id, layer) in self.visibleBubbles() {
            let frame = layer.convert(layer.bounds, to: self.layer)
            guard frame.width > 32, self.bounds.contains(CGPoint(x: frame.midX, y: frame.minY)) else { continue }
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
            let side = CGFloat.random(in: 3.5 ... 7.5)
            layer.bounds = CGRect(x: 0, y: 0, width: side, height: side)
            self.layer.addSublayer(layer)
            let start = CGPoint(x: CGFloat.random(in: 0 ... rect.width), y: seed ? CGFloat.random(in: 0 ... rect.height) : -4)
            self.particles.append((ChatSnowflake(position: start, speed: CGFloat.random(in: 15 ... 34), canLand: Bool.random()), layer))
        }
        for i in self.particles.indices.reversed() {
            var flake = self.particles[i].0
            let layer = self.particles[i].1
            guard i < count, flake.advance(seconds: dt, time: CGFloat(now), bounds: self.bounds, surfaces: surfaces) else {
                layer.removeFromSuperlayer()
                self.particles.remove(at: i)
                continue
            }
            if let id = flake.restingOn, let bubble = layers[id] {
                // Inherit the actual bubble transform, even during interactive scrolling and spring animations.
                if layer.superlayer !== bubble { bubble.addSublayer(layer) }
                layer.position = CGPoint(x: bubble.bounds.minX + flake.fraction * bubble.bounds.width, y: bubble.bounds.minY - 0.8)
                layer.opacity = Float(flake.opacity)
                let scale = 0.3 + 0.7 * flake.opacity
                layer.setAffineTransform(CGAffineTransform(scaleX: scale, y: scale * 0.65))
            } else {
                layer.position = flake.position
                layer.opacity = 0.72
            }
            self.particles[i].0 = flake
        }
    }
}
