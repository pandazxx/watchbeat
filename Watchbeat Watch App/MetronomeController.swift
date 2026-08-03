import Foundation
import HealthKit
import os
import WatchKit

/// Drives the silent metronome.
///
/// Beats follow a repeating sequence of intervals: the app waits each interval
/// in turn, plays a haptic when it elapses, then loops back to the first. To
/// keep beating while the wrist is lowered or the app is backgrounded, an
/// `HKWorkoutSession` is held for the duration of the run — watchOS keeps a
/// workout app in the foreground runtime state, which keeps the scheduled
/// timers and the haptics alive.
final class MetronomeController: NSObject, ObservableObject {
    @Published private(set) var isRunning = false

    /// Absolute fire time of the upcoming beat. Drives the running view's
    /// countdown; republished on every beat so the countdown restarts for each
    /// segment.
    @Published private(set) var nextBeatDate = Date()
    /// The interval (seconds) currently counting down.
    @Published private(set) var currentInterval: TimeInterval = 0
    /// The interval (seconds) that follows the current one.
    @Published private(set) var nextInterval: TimeInterval = 0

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
    private var intervals: [TimeInterval] = []
    private var intensity: BeatIntensity = .strong
    private var index = 0
    private var beatCount = 0
    private var nextBeat = Date()

    func start(intervals seconds: [Int], intensity: BeatIntensity) {
        guard !isRunning else { return }

        let intervals = seconds
            .map { TimeInterval(max(MetronomeSettings.minInterval, $0)) }
        guard !intervals.isEmpty else { return }

        self.intervals = intervals
        self.intensity = intensity
        self.index = 0
        self.beatCount = 0

        let sequence = intervals.map { "\(Int($0))s" }.joined(separator: ", ")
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

        log.info("Metronome stopped after \(self.beatCount, privacy: .public) beat(s)")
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
        scheduleNextBeat()
    }

    /// Schedules the next beat at an absolute time (relative to the previous
    /// scheduled beat, not "now"), so timing never drifts across many beats.
    private func scheduleNextBeat() {
        nextBeat = nextBeat.addingTimeInterval(intervals[index])

        nextBeatDate = nextBeat
        currentInterval = intervals[index]
        nextInterval = intervals[(index + 1) % intervals.count]

        let timer = Timer(fire: nextBeat, interval: 0, repeats: false) { [weak self] _ in
            self?.fireBeat()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func fireBeat() {
        device.play(intensity.hapticType)

        beatCount += 1
        let interval = intervals[index]
        let timestamp = Self.timestampFormatter.string(from: Date())
        log.info("Beat #\(self.beatCount, privacy: .public) at \(timestamp, privacy: .public) (after \(Int(interval), privacy: .public)s)")

        index = (index + 1) % intervals.count
        scheduleNextBeat()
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
