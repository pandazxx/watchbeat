import Foundation

/// One element of the metronome sequence.
///
/// A sequence is an ordered mix of beats and pauses. A `.beat` counts down its
/// interval and then plays a haptic; a `.pause` stops the sequence until the
/// user taps **Resume**, then processing continues with the next item. The whole
/// sequence loops.
enum SequenceItem: Codable, Hashable {
    /// Count down `seconds`, then beat.
    case beat(seconds: Int)
    /// Stop and wait for the user to resume.
    case pause

    /// Short label for lists and the running view — `"3s"` or `"Pause"`.
    var label: String {
        switch self {
        case .beat(let seconds): return "\(seconds)s"
        case .pause: return "Pause"
        }
    }

    /// The interval in seconds for a beat, or `nil` for a pause.
    var seconds: Int? {
        if case .beat(let seconds) = self { return seconds }
        return nil
    }
}
