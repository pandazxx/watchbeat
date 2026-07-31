import Foundation

/// User-configurable metronome settings, persisted across launches.
final class MetronomeSettings: ObservableObject {
    /// Ordered beat intervals in whole seconds. The metronome waits each
    /// interval in turn, beating after it elapses, then repeats the sequence
    /// from the start. e.g. `[3, 2, 10]` beats at +3s, +5s, +15s, +18s, …
    @Published var intervals: [Int] {
        didSet { UserDefaults.standard.set(intervals, forKey: Keys.intervals) }
    }

    /// How strong each beat feels.
    @Published var intensity: BeatIntensity {
        didSet { UserDefaults.standard.set(intensity.rawValue, forKey: Keys.intensity) }
    }

    private enum Keys {
        static let intervals = "intervals"
        static let intensity = "intensity"
    }

    /// Smallest allowed interval, in seconds.
    static let minInterval = 1
    /// Largest allowed interval, in seconds.
    static let maxInterval = 600

    init(defaults: UserDefaults = .standard) {
        if let saved = defaults.array(forKey: Keys.intervals) as? [Int], !saved.isEmpty {
            intervals = saved
        } else {
            intervals = [1]
        }

        if let raw = defaults.string(forKey: Keys.intensity),
           let value = BeatIntensity(rawValue: raw) {
            intensity = value
        } else {
            intensity = .strong
        }
    }

    func addInterval(_ seconds: Int) {
        intervals.append(seconds.clamped(to: Self.minInterval...Self.maxInterval))
    }

    func remove(at offsets: IndexSet) {
        intervals.remove(atOffsets: offsets)
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
