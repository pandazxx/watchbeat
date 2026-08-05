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
    /// Per-second sub-ticks scheduled within the current interval (Progress).
    private var tickTimers: [Timer] = []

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
    private var feedbackStyle: FeedbackStyle = .simple
    private var index = 0
    private var beatCount = 0
    private var nextBeat = Date()
    /// Number of beats (excluding pauses) in one pass of the sequence.
    private var beatsInCycle = 0
    /// Ordinal of the current beat within the cycle, reset each cycle. Drives the
    /// Tide intensity curve.
    private var beatInCycle = 0

    func start(items: [SequenceItem], intensity: BeatIntensity, repeatCount: Int = 0, feedbackStyle: FeedbackStyle = .simple) {
        guard !isRunning else { return }
        guard items.contains(where: { $0.seconds != nil }) else { return }

        self.items = items
        self.intensity = intensity
        self.repeatCount = repeatCount
        self.feedbackStyle = feedbackStyle
        self.index = 0
        self.beatCount = 0
        self.completedCycles = 0
        self.didFinish = false
        self.beatsInCycle = items.filter { $0.seconds != nil }.count
        self.beatInCycle = 0

        cancelTicks()

        let sequence = items.map(\.label).joined(separator: ", ")
        let repeats = repeatCount == 0 ? "forever" : "×\(repeatCount)"
        log.info("Metronome starting — sequence [\(sequence, privacy: .public)] \(repeats, privacy: .public), intensity \(intensity.rawValue, privacy: .public), feedback \(feedbackStyle.rawValue, privacy: .public)")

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
        cancelTicks()
        // Any in-flight pulse burst (a few taps ~0.2s apart) is fire-and-forget
        // and simply finishes — e.g. the cycle-end pulse on the final cycle,
        // which stops right after.

        session?.end()
        session = nil

        isRunning = false
        isPaused = false

        log.info("Metronome stopped after \(self.beatCount, privacy: .public) beat(s)")
    }

    private func cancelTicks() {
        tickTimers.forEach { $0.invalidate() }
        tickTimers.removeAll()
    }

    /// Plays `times` taps of `type`, the first now and the rest spaced ~0.2s
    /// apart so watchOS registers them as distinct pulses. Follow-up taps are
    /// fire-and-forget (a burst lasts under a second).
    private func playPulses(_ type: WKHapticType, times: Int, spacing: TimeInterval = 0.2) {
        guard times > 0 else { return }
        device.play(type)
        for i in 1..<max(1, times) {
            let pulse = Timer(timeInterval: spacing * Double(i), repeats: false) { [weak self] _ in
                self?.device.play(type)
            }
            RunLoop.main.add(pulse, forMode: .common)
        }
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
            cancelTicks()
            isPaused = true
            currentInterval = 0
            // Progress: three strong pulses announce the pause.
            if feedbackStyle == .progress {
                playPulses(.notification, times: 3)
            }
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

        scheduleTicks(interval: interval, beatAt: nextBeat)
    }

    /// Progress: a light tick at each whole second within the interval (all but
    /// the final second, which is the beat itself).
    private func scheduleTicks(interval: TimeInterval, beatAt: Date) {
        cancelTicks()
        guard feedbackStyle == .progress else { return }

        let whole = Int(interval)
        guard whole > 1 else { return }

        let intervalStart = beatAt.addingTimeInterval(-interval)
        for second in 1..<whole {
            let tick = Timer(fire: intervalStart.addingTimeInterval(TimeInterval(second)), interval: 0, repeats: false) { [weak self] _ in
                self?.device.play(.click)
            }
            RunLoop.main.add(tick, forMode: .common)
            tickTimers.append(tick)
        }
    }

    private func fireBeat() {
        cancelTicks()

        // The beat that completes a cycle is announced by the cycle-end pulses
        // (see advance), so don't also play its own tap under a pattern style.
        let endsCycle = index == items.count - 1
        if !(endsCycle && feedbackStyle != .simple) {
            switch feedbackStyle {
            case .simple, .progress:
                device.play(intensity.hapticType)
            case .tide:
                device.play(tideHaptic(for: beatInCycle, of: beatsInCycle))
            }
        }

        beatCount += 1
        beatInCycle += 1
        let interval = currentInterval
        let timestamp = Self.timestampFormatter.string(from: Date())
        log.info("Beat #\(self.beatCount, privacy: .public) at \(timestamp, privacy: .public) (after \(Int(interval), privacy: .public)s)")

        advance()
    }

    /// Tide curve: soft at the cycle's edges, strongest in the middle.
    private func tideHaptic(for beat: Int, of total: Int) -> WKHapticType {
        guard total > 1 else { return .notification }
        let position = Double(beat) / Double(total - 1)   // 0…1 across the cycle
        let strength = sin(position * .pi)                 // 0 at ends, 1 mid
        switch strength {
        case ..<0.34: return .click
        case ..<0.67: return .start
        default: return .notification
        }
    }

    /// Moves to the next item, counting completed cycles and stopping once the
    /// repeat limit (if any) is reached. Shared by `fireBeat()` and `resume()`.
    private func advance() {
        let finishedCycle = index == items.count - 1
        index = (index + 1) % items.count

        if finishedCycle {
            completedCycles += 1
            beatInCycle = 0
            // Tide / Progress: a double strong pulse marks the cycle end.
            if feedbackStyle != .simple {
                playPulses(.notification, times: 2)
            }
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
