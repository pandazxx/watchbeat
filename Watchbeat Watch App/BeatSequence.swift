import Foundation

/// A saved metronome sequence: an ordered list of beats and pauses plus the
/// intensity it plays at. Named to avoid clashing with `Swift.Sequence`.
struct BeatSequence: Identifiable, Codable, Hashable {
    var id = UUID()
    var items: [SequenceItem] = []
    var intensity: BeatIntensity = .strong
    /// How many times the whole sequence plays through. `0` repeats forever;
    /// `1` runs it exactly once.
    var repeatCount: Int = 0
    /// How the haptics are patterned while this sequence runs.
    var feedbackStyle: FeedbackStyle = .simple

    /// Smallest allowed interval, in seconds.
    static let minInterval = 1
    /// Largest allowed interval, in seconds.
    static let maxInterval = 600

    /// Compact label for the sequence list: intervals as numbers, pauses as
    /// `P`, joined by `-`. e.g. `3s → Pause → 5s` renders as `3-P-5`.
    var summary: String {
        items.map { $0.seconds.map(String.init) ?? "P" }.joined(separator: "-")
    }

    /// Whether the sequence has at least one beat. A pauses-only sequence has
    /// nothing to count down, so it can't be started.
    var hasBeat: Bool {
        items.contains { $0.seconds != nil }
    }

    mutating func addInterval(_ seconds: Int) {
        items.append(.beat(seconds: seconds.clamped(to: Self.minInterval...Self.maxInterval)))
    }

    mutating func addPause() {
        // A pause right after another pause is redundant — collapse them.
        guard items.last != .pause else { return }
        items.append(.pause)
    }

    mutating func removeItems(at offsets: IndexSet) {
        var updated = items
        updated.remove(atOffsets: offsets)
        // Deleting a beat between two pauses would leave them adjacent.
        items = Self.collapsingPauses(updated)
    }

    /// Collapses runs of consecutive pauses down to a single pause, leaving
    /// beats untouched.
    static func collapsingPauses(_ items: [SequenceItem]) -> [SequenceItem] {
        items.reduce(into: []) { result, item in
            if item == .pause, result.last == .pause { return }
            result.append(item)
        }
    }
}

extension BeatSequence {
    private enum CodingKeys: String, CodingKey {
        case id, items, intensity, repeatCount, feedbackStyle
    }

    // Custom decoding so sequences saved before repeatCount / feedbackStyle
    // existed still load, defaulting the new fields. (Encoding stays synthesized
    // via CodingKeys.)
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        items = try container.decode([SequenceItem].self, forKey: .items)
        intensity = try container.decode(BeatIntensity.self, forKey: .intensity)
        repeatCount = try container.decodeIfPresent(Int.self, forKey: .repeatCount) ?? 0
        feedbackStyle = try container.decodeIfPresent(FeedbackStyle.self, forKey: .feedbackStyle) ?? .simple
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
