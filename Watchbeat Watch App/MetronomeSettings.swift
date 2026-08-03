import Foundation

/// User-configurable metronome settings, persisted across launches.
final class MetronomeSettings: ObservableObject {
    /// Ordered sequence of beats and pauses. The metronome processes each item
    /// in turn — counting down and beating for a `.beat`, waiting for Resume on
    /// a `.pause` — then repeats from the start. e.g. `[.beat(3), .pause,
    /// .beat(10)]` beats at +3s, waits for Resume, beats +10s later, then loops.
    @Published var items: [SequenceItem] {
        didSet { persist() }
    }

    /// How strong each beat feels.
    @Published var intensity: BeatIntensity {
        didSet { UserDefaults.standard.set(intensity.rawValue, forKey: Keys.intensity) }
    }

    private let defaults: UserDefaults

    private enum Keys {
        /// JSON-encoded `[SequenceItem]`.
        static let sequence = "sequence"
        /// Legacy `[Int]` seconds, migrated to `.beat` items on first launch.
        static let legacyIntervals = "intervals"
        static let intensity = "intensity"
    }

    /// Smallest allowed interval, in seconds.
    static let minInterval = 1
    /// Largest allowed interval, in seconds.
    static let maxInterval = 600

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let data = defaults.data(forKey: Keys.sequence),
           let saved = try? JSONDecoder().decode([SequenceItem].self, from: data),
           !saved.isEmpty {
            items = Self.collapsingPauses(saved)
        } else if let legacy = defaults.array(forKey: Keys.legacyIntervals) as? [Int], !legacy.isEmpty {
            // Migrate a pre-Pause sequence: every stored interval was a beat.
            items = legacy.map { .beat(seconds: $0) }
        } else {
            items = [.beat(seconds: 1)]
        }

        if let raw = defaults.string(forKey: Keys.intensity),
           let value = BeatIntensity(rawValue: raw) {
            intensity = value
        } else {
            intensity = .strong
        }
    }

    /// Whether the sequence has at least one beat. A pauses-only sequence has
    /// nothing to count down, so Start is disabled until this is true.
    var hasBeat: Bool {
        items.contains { $0.seconds != nil }
    }

    func addInterval(_ seconds: Int) {
        items.append(.beat(seconds: seconds.clamped(to: Self.minInterval...Self.maxInterval)))
    }

    func addPause() {
        // A pause right after another pause is redundant — collapse them.
        guard items.last != .pause else { return }
        items.append(.pause)
    }

    func remove(at offsets: IndexSet) {
        var updated = items
        updated.remove(atOffsets: offsets)
        // Deleting a beat between two pauses would leave them adjacent.
        items = Self.collapsingPauses(updated)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: Keys.sequence)
        }
    }

    /// Collapses runs of consecutive pauses down to a single pause, leaving
    /// beats untouched.
    private static func collapsingPauses(_ items: [SequenceItem]) -> [SequenceItem] {
        items.reduce(into: []) { result, item in
            if item == .pause, result.last == .pause { return }
            result.append(item)
        }
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
