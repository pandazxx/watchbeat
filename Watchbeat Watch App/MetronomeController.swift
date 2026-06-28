import Foundation
import HealthKit
import WatchKit

/// Drives the silent metronome.
///
/// A haptic is played once every second. To keep beating while the wrist is
/// lowered or the app is backgrounded, an `HKWorkoutSession` is held for the
/// duration of the run — watchOS keeps a workout app running in the foreground
/// runtime state, which keeps both the timer and the haptics alive.
final class MetronomeController: NSObject, ObservableObject {
    @Published private(set) var isRunning = false

    private let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    private var timer: Timer?

    private let device = WKInterfaceDevice.current()

    func start() {
        guard !isRunning else { return }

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

        startTicking()
        isRunning = true
    }

    private func startTicking() {
        playHaptic()

        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            self?.playHaptic()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    private func playHaptic() {
        device.play(.click)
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
