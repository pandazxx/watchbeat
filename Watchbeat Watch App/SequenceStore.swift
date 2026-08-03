import Foundation

/// The user's library of saved sequences, persisted across launches.
///
/// Sequences are only ever added or updated via `save(_:)` (which the setup
/// view calls on Start) and removed via `delete(at:)`. Identical sequences are
/// allowed — there is no deduplication.
final class SequenceStore: ObservableObject {
    @Published private(set) var sequences: [BeatSequence] {
        didSet { persist() }
    }

    private let defaults: UserDefaults

    private enum Keys {
        /// JSON-encoded `[BeatSequence]`.
        static let sequences = "sequences"
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if let data = defaults.data(forKey: Keys.sequences),
           let saved = try? JSONDecoder().decode([BeatSequence].self, from: data) {
            sequences = saved
        } else {
            sequences = []
        }
    }

    /// Inserts a new sequence, or replaces the existing one with the same id.
    func save(_ sequence: BeatSequence) {
        if let index = sequences.firstIndex(where: { $0.id == sequence.id }) {
            sequences[index] = sequence
        } else {
            sequences.append(sequence)
        }
    }

    func delete(at offsets: IndexSet) {
        sequences.remove(atOffsets: offsets)
    }

    private func persist() {
        if let data = try? JSONEncoder().encode(sequences) {
            defaults.set(data, forKey: Keys.sequences)
        }
    }
}
