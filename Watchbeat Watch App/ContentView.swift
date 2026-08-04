import SwiftUI

struct ContentView: View {
    @StateObject private var store = SequenceStore()
    @StateObject private var metronome = MetronomeController()

    /// The sequence being set up (a draft copy). Non-nil shows the setup view.
    @State private var editing: BeatSequence?
    /// The sequence currently running. Non-nil shows the metronome view.
    @State private var running: BeatSequence?

    var body: some View {
        Group {
            if let running {
                if metronome.didFinish {
                    FinishedView(sequence: running, cycles: metronome.completedCycles) {
                        metronome.acknowledgeFinish()
                        self.running = nil
                    }
                } else {
                    RunningView(metronome: metronome, sequence: running)
                }
            } else if let draft = editing {
                SetupView(
                    draft: draft,
                    onCancel: { editing = nil },
                    onStart: { saved in
                        store.save(saved)
                        editing = nil
                        running = saved
                        metronome.start(items: saved.items, intensity: saved.intensity, repeatCount: saved.repeatCount)
                    }
                )
            } else {
                SequenceListView(
                    store: store,
                    onAdd: { editing = BeatSequence() },
                    onSelect: { editing = $0 }
                )
            }
        }
        // A user Stop (or a failed workout session) flips isRunning off — return
        // to the list. A natural finish also flips it off but keeps `didFinish`
        // set, so we stay put and show the finished screen instead.
        .onChange(of: metronome.isRunning) { _, isRunning in
            if !isRunning, !metronome.didFinish { running = nil }
        }
    }
}

/// The library of saved sequences — the app's home screen.
private struct SequenceListView: View {
    @ObservedObject var store: SequenceStore
    let onAdd: () -> Void
    let onSelect: (BeatSequence) -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button(action: onAdd) {
                        Label("Add sequence", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                }

                Section("Sequences") {
                    if store.sequences.isEmpty {
                        Text("No sequences yet")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(store.sequences) { sequence in
                        Button {
                            onSelect(sequence)
                        } label: {
                            Text(sequence.summary)
                                .font(.title3)
                                .monospaced()
                        }
                    }
                    .onDelete { store.delete(at: $0) }
                }
            }
            .navigationTitle("Watchbeat")
        }
    }
}

/// Build or edit one sequence's items and intensity. Edits touch only a local
/// draft: Cancel discards it, Start persists it and begins the metronome.
private struct SetupView: View {
    @State private var draft: BeatSequence
    @State private var pickingInterval = false

    let onCancel: () -> Void
    let onStart: (BeatSequence) -> Void

    init(draft: BeatSequence, onCancel: @escaping () -> Void, onStart: @escaping (BeatSequence) -> Void) {
        _draft = State(initialValue: draft)
        self.onCancel = onCancel
        self.onStart = onStart
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Sequence") {
                    if draft.items.isEmpty {
                        Text("No items yet")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(draft.items.enumerated()), id: \.offset) { pair in
                        HStack {
                            Text("\(pair.offset + 1).")
                                .foregroundStyle(.secondary)
                            Text(pair.element.label)
                            if pair.element.seconds == nil {
                                Image(systemName: "pause.circle")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .onDelete { draft.removeItems(at: $0) }
                }

                Section("Add") {
                    Button {
                        pickingInterval = true
                    } label: {
                        Label("Add interval", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }

                    Button {
                        draft.addPause()
                    } label: {
                        Label("Add pause", systemImage: "pause.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                }

                Section("Intensity") {
                    Picker("Intensity", selection: $draft.intensity) {
                        ForEach(BeatIntensity.allCases) { level in
                            Text(level.rawValue).tag(level)
                        }
                    }
                }

                Section("Repeat") {
                    // A tap-only −/+ row rather than a Stepper: a Stepper binds
                    // the Digital Crown, which fights the list's crown scrolling.
                    HStack {
                        Button {
                            draft.repeatCount = max(0, draft.repeatCount - 1)
                        } label: {
                            Image(systemName: "minus")
                        }
                        .buttonStyle(.bordered)

                        Text(draft.repeatCount == 0 ? "∞" : "×\(draft.repeatCount)")
                            .font(.title3)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.5)
                            .frame(maxWidth: .infinity)

                        Button {
                            draft.repeatCount = min(99, draft.repeatCount + 1)
                        } label: {
                            Image(systemName: "plus")
                        }
                        .buttonStyle(.bordered)
                    }
                }

                Section {
                    Button {
                        onStart(draft)
                    } label: {
                        Label("Start", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .tint(.green)
                    .disabled(!draft.hasBeat)

                    Button(role: .cancel, action: onCancel) {
                        Label("Cancel", systemImage: "xmark")
                            .frame(maxWidth: .infinity)
                    }
                }
            }
            .navigationTitle("Sequence")
            .sheet(isPresented: $pickingInterval) {
                IntervalPickerView(
                    onConfirm: { seconds in
                        draft.addInterval(seconds)
                        pickingInterval = false
                    },
                    onCancel: { pickingInterval = false }
                )
            }
        }
    }
}

/// A second-level picker for choosing an interval with the Digital Crown.
/// Confirm (✓) adds it to the sequence; cancel (✗) discards.
private struct IntervalPickerView: View {
    @State private var seconds = 3.0
    @FocusState private var crownFocused: Bool

    let onConfirm: (Int) -> Void
    let onCancel: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Text("\(Int(seconds))s")
                .font(.system(size: 44, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .focusable()
                .focused($crownFocused)
                .digitalCrownRotation(
                    $seconds,
                    from: Double(BeatSequence.minInterval),
                    through: Double(BeatSequence.maxInterval),
                    by: 1,
                    sensitivity: .medium,
                    isContinuous: false
                )

            HStack(spacing: 16) {
                Button(role: .cancel, action: onCancel) {
                    Image(systemName: "xmark")
                        .frame(maxWidth: .infinity)
                }
                .tint(.red)

                Button {
                    onConfirm(Int(seconds))
                } label: {
                    Image(systemName: "checkmark")
                        .frame(maxWidth: .infinity)
                }
                .tint(.green)
            }
            .buttonStyle(.bordered)
        }
        .padding()
        // Give the crown-bound view focus so the Crown Sequencer attaches to it;
        // without this watchOS logs "Crown Sequencer was set up without a view
        // property" and the crown indicator misbehaves.
        .onAppear { crownFocused = true }
    }
}

/// While the metronome is running: show the sequence, the countdown (or a
/// Resume button while paused), and a Stop button.
private struct RunningView: View {
    @ObservedObject var metronome: MetronomeController
    let sequence: BeatSequence

    var body: some View {
        // A ScrollView (not a fixed VStack) so the Stop button is always fully
        // shown and reachable, even on smaller watches where the content would
        // otherwise overflow the safe area and clip the button.
        ScrollView {
            VStack(spacing: 10) {
                Text(sequence.items.map(\.label).joined(separator: " → "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                // The countdown box: a Resume button while paused, otherwise the
                // live countdown to the next beat.
                if metronome.isPaused {
                    Button {
                        metronome.resume()
                    } label: {
                        Label("Resume", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .tint(.green)
                    .controlSize(.large)
                    .buttonStyle(.borderedProminent)
                } else {
                    // SwiftUI ticks this label itself against the absolute fire
                    // time, so it needs no timer here and restarts each time
                    // `nextBeatDate` republishes on a beat.
                    Text(timerInterval: Date.now...max(Date.now, metronome.nextBeatDate), countsDown: true)
                        .font(.system(size: 44, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                }

                if let upcoming = metronome.upcoming {
                    Text("next: \(upcoming.label)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if metronome.repeatCount != 0 {
                    Text("cycle \(min(metronome.completedCycles + 1, metronome.repeatCount)) / \(metronome.repeatCount)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }

                Button {
                    metronome.stop()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .tint(.red)
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }
}

/// Shown when a sequence finishes its repeat count. OK returns to the list.
private struct FinishedView: View {
    let sequence: BeatSequence
    let cycles: Int
    let onDismiss: () -> Void

    var body: some View {
        // A ScrollView so the OK button is always fully shown and reachable,
        // even when the content would overflow a smaller watch's safe area.
        ScrollView {
            VStack(spacing: 8) {
                Image(systemName: "checkmark.circle.fill")
                    .font(.largeTitle)
                    .foregroundStyle(.green)

                Text("Finished")
                    .font(.headline)

                Text(sequence.summary)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .monospaced()

                Text("\(cycles) cycle\(cycles == 1 ? "" : "s")")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()

                Button(action: onDismiss) {
                    Text("OK")
                        .frame(maxWidth: .infinity)
                }
                .tint(.green)
                .controlSize(.large)
                .buttonStyle(.borderedProminent)
                .padding(.top, 4)
            }
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }
}

#Preview {
    ContentView()
}
