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

    /// How many times the sequence should play through — `0` = forever.
    @Published private(set) var repeatCount = 0
    /// How many full passes through the sequence have completed so far.
    @Published private(set) var completedCycles = 0
    /// `true` when the run ended by reaching its repeat count (rather than the
    /// user tapping Stop), so the UI can show a "finished" screen.
    @Published private(set) var didFinish = false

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

    func start(items: [SequenceItem], intensity: BeatIntensity, repeatCount: Int = 0) {
        guard !isRunning else { return }
        guard items.contains(where: { $0.seconds != nil }) else { return }

        self.items = items
        self.intensity = intensity
        self.repeatCount = repeatCount
        self.index = 0
        self.beatCount = 0
        self.completedCycles = 0
        self.didFinish = false

        let sequence = items.map(\.label).joined(separator: ", ")
        let repeats = repeatCount == 0 ? "forever" : "×\(repeatCount)"
        log.info("Metronome starting — sequence [\(sequence, privacy: .public)] \(repeats, privacy: .public), intensity \(intensity.rawValue, privacy: .public)")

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

        // Real time passed while paused, so restart the drift-free schedule
        // from now rather than the stale absolute fire time.
        nextBeat = Date()
        isPaused = false

        log.info("Metronome resumed")
        advance()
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

        advance()
    }

    /// Moves to the next item, counting completed cycles and stopping once the
    /// repeat limit (if any) is reached. Shared by `fireBeat()` and `resume()`.
    private func advance() {
        let finishedCycle = index == items.count - 1
        index = (index + 1) % items.count

        if finishedCycle {
            completedCycles += 1
            if repeatCount != 0, completedCycles >= repeatCount {
                finish()
                return
            }
        }

        arm()
    }

    /// Ends a run that reached its repeat count. Unlike `stop()`, this leaves
    /// `didFinish` set so the UI can show a "finished" screen before returning
    /// to the list.
    private func finish() {
        log.info("Metronome finished \(self.completedCycles, privacy: .public) cycle(s)")
        didFinish = true
        stop()
    }

    /// Clears the finished state once the user dismisses the "finished" screen.
    func acknowledgeFinish() {
        didFinish = false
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
