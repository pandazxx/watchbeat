import Foundation

/// How a sequence's haptics are patterned, to make the metronome feel distinct
/// from an ordinary notification.
///
/// watchOS exposes no haptic-amplitude API, so "stronger" is approximated by
/// choosing a more pronounced system haptic and/or repeating pulses. Each style
/// layers a pattern on top of the sequence's `BeatIntensity`.
enum FeedbackStyle: String, CaseIterable, Identifiable, Codable {
    /// One haptic per beat at the chosen intensity — the original behavior.
    case simple = "Simple"
    /// The per-beat haptic ramps up then eases across the cycle (a tide curve),
    /// with a double strong pulse marking the cycle end.
    case tide = "Tide"
    /// A light tick every second through each interval, a double strong pulse at
    /// the cycle end, and a triple strong pulse on pause.
    case progress = "Progress"

    var id: String { rawValue }
}
