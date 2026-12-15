import Foundation

/// Local to this installation. Each feature is independently opt-in.
public enum SGPersonalOption: String {
    case hats, snow, deletionMarkers

    public var changed: Notification.Name {
        return Notification.Name("Swiftgram.personal." + self.rawValue)
    }

    public var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: self.changed.rawValue) }
        nonmutating set {
            guard self.enabled != newValue else { return }
            UserDefaults.standard.set(newValue, forKey: self.changed.rawValue)
            NotificationCenter.default.post(name: self.changed, object: nil)
        }
    }
}
