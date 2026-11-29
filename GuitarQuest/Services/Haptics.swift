import UIKit

/// Centralized haptics so the Settings toggle is respected everywhere.
@MainActor
enum Haptics {
    static let enabledKey = "settings.haptics"

    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    }

    private static let light = UIImpactFeedbackGenerator(style: .light)
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let heavy = UIImpactFeedbackGenerator(style: .heavy)
    private static let notification = UINotificationFeedbackGenerator()
    private static let selection = UISelectionFeedbackGenerator()

    /// Button press-down.
    static func tap() { guard isEnabled else { return }; light.impactOccurred() }
    /// Crisp "in tune" click.
    static func click() { guard isEnabled else { return }; rigid.impactOccurred(intensity: 1) }
    /// Combo milestone / big hit.
    static func thump() { guard isEnabled else { return }; heavy.impactOccurred() }
    static func select() { guard isEnabled else { return }; selection.selectionChanged() }
    static func success() { guard isEnabled else { return }; notification.notificationOccurred(.success) }
    static func warning() { guard isEnabled else { return }; notification.notificationOccurred(.warning) }
    static func error() { guard isEnabled else { return }; notification.notificationOccurred(.error) }

    /// Call before latency-sensitive moments (rhythm game start, tuner).
    static func prepare() {
        light.prepare(); rigid.prepare(); notification.prepare()
    }
}
