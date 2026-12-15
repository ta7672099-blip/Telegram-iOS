import UIKit

// Expected: the hat stays on the avatar, flakes fall behind labels and settle at the
// upper edges, attached flakes move with the rows during the scroll and fade within
// 2.4 s, all flakes disappear when visibility is switched off at the end.
@main
final class Scene: UIResponder, UIApplicationDelegate {
    var window: UIWindow?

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

        let rows = UIView(frame: root.bounds)
        root.addSubview(rows)
        var surfaces: [(UInt32, CALayer)] = []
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
        let snow = ChatSnowView(viewport: { $0.bounds }, visibleBubbles: { surfaces })
        root.insertSubview(snow, at: 0)
        snow.visible = true
        precondition(snow.hitTest(.zero, with: nil) == nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
            UIView.animate(withDuration: 0.8) { rows.transform = CGAffineTransform(translationX: 0, y: -42) }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 7) { snow.visible = false }
        return true
    }
}
