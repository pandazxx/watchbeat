import WatchKit

/// How strong each beat feels.
///
/// watchOS exposes no continuous haptic-strength API — `WKInterfaceDevice`
/// only plays named system haptics — so each level maps to a progressively
/// more pronounced haptic type. `.click` (the previous default) is subtle;
/// `.notification` is the most attention-grabbing built-in.
enum BeatIntensity: String, CaseIterable, Identifiable, Codable {
    case light = "Light"
    case medium = "Medium"
    case strong = "Strong"

    var id: String { rawValue }

    var hapticType: WKHapticType {
        switch self {
        case .light: return .click
        case .medium: return .start
        case .strong: return .notification
        }
    }
}
