import Foundation
import HealthKit
import os
import WatchKit

/// Drives the silent metronome.
///
/// Beats follow a repeating sequence of items: for a `.beat` the app waits its
/// interval, plays a haptic, then moves on; for a `.pause` it stops and waits
/// for the user to tap **Resume** before continuing. After the last item it
/// loops back to the first. To keep beating while the wrist is lowered or the
/// app is backgrounded, an `HKWorkoutSession` is held for the duration of the
/// run — watchOS keeps a workout app in the foreground runtime state, which
/// keeps the scheduled timers and the haptics alive.
final class MetronomeController: NSObject, ObservableObject {
    @Published private(set) var isRunning = false

    /// Whether the sequence is currently stopped at a `.pause`, waiting for the
    /// user to tap Resume.
    @Published private(set) var isPaused = false

    /// Absolute fire time of the upcoming beat. Drives the running view's
    /// countdown; republished on every beat so the countdown restarts for each
    /// segment.
    @Published private(set) var nextBeatDate = Date()
    /// The interval (seconds) currently counting down.
    @Published private(set) var currentInterval: TimeInterval = 0
    /// The item the next beat / Resume leads to, for the running view's
    /// "next: …" label.
    @Published private(set) var upcoming: SequenceItem?

    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    private var timer: Timer?

    private let device = WKInterfaceDevice.current()

    private let log = Logger(subsystem: "com.watchbeat.app", category: "beat")
    private static let timestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    // Active beat schedule.
    private var items: [SequenceItem] = []
    private var intensity: BeatIntensity = .strong
    private var index = 0
    private var beatCount = 0
    private var nextBeat = Date()

    func start(items: [SequenceItem], intensity: BeatIntensity) {
        guard !isRunning else { return }
        guard items.contains(where: { $0.seconds != nil }) else { return }

        self.items = items
        self.intensity = intensity
        self.index = 0
        self.beatCount = 0

        let sequence = items.map(\.label).joined(separator: ", ")
        log.info("Metronome starting — sequence [\(sequence, privacy: .public)], intensity \(intensity.rawValue, privacy: .public)")

        let typesToShare: Set = [HKObjectType.workoutType()]
        healthStore.requestAuthorization(toShare: typesToShare, read: []) { [weak self] _, _ in
            DispatchQueue.main.async {
                self?.beginSession()
            }
        }
    }

    func stop() {
        guard isRunning else { return }

        timer?.invalidate()
        timer = nil

        session?.end()
        session = nil

        isRunning = false
        isPaused = false

        log.info("Metronome stopped after \(self.beatCount, privacy: .public) beat(s)")
    }

    /// Continue past the pause the sequence is currently stopped at.
    func resume() {
        guard isRunning, isPaused else { return }

        index = (index + 1) % items.count
        // Real time passed while paused, so restart the drift-free schedule
        // from now rather than the stale absolute fire time.
        nextBeat = Date()
        isPaused = false

        log.info("Metronome resumed")
        arm()
    }

    private func beginSession() {
        guard !isRunning else { return }

        let configuration = HKWorkoutConfiguration()
        configuration.activityType = .other
        configuration.locationType = .indoor

        if let session = try? HKWorkoutSession(healthStore: healthStore, configuration: configuration) {
            session.delegate = self
            self.session = session
            session.startActivity(with: Date())
        }

        isRunning = true
        nextBeat = Date()
        arm()
    }

    /// Arms the item at `index`: schedules a beat for a `.beat`, or enters the
    /// paused state for a `.pause`.
    private func arm() {
        upcoming = items[(index + 1) % items.count]

        switch items[index] {
        case .pause:
            timer?.invalidate()
            timer = nil
            isPaused = true
            currentInterval = 0
            log.info("Metronome paused — waiting for resume")

        case .beat(let seconds):
            isPaused = false
            scheduleBeat(after: TimeInterval(seconds))
        }
    }

    /// Schedules a beat at an absolute time (relative to the previous scheduled
    /// beat, not "now"), so timing never drifts across a run.
    private func scheduleBeat(after interval: TimeInterval) {
        nextBeat = nextBeat.addingTimeInterval(interval)

        nextBeatDate = nextBeat
        currentInterval = interval

        let timer = Timer(fire: nextBeat, interval: 0, repeats: false) { [weak self] _ in
            self?.fireBeat()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func fireBeat() {
        device.play(intensity.hapticType)

        beatCount += 1
        let interval = currentInterval
        let timestamp = Self.timestampFormatter.string(from: Date())
        log.info("Beat #\(self.beatCount, privacy: .public) at \(timestamp, privacy: .public) (after \(Int(interval), privacy: .public)s)")

        index = (index + 1) % items.count
        arm()
    }
}

extension MetronomeController: HKWorkoutSessionDelegate {
    func workoutSession(
        _ workoutSession: HKWorkoutSession,
        didChangeTo toState: HKWorkoutSessionState,
        from fromState: HKWorkoutSessionState,
        date: Date
    ) {}

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            self?.stop()
        }
    }
}
