import SwiftUI

struct ContentView: View {
    @StateObject private var metronome = MetronomeController()
    @StateObject private var settings = MetronomeSettings()

    var body: some View {
        if metronome.isRunning {
            RunningView(metronome: metronome, settings: settings)
        } else {
            SetupView(metronome: metronome, settings: settings)
        }
    }
}

/// Pre-start configuration: build the interval sequence, pick the intensity,
/// and start.
private struct SetupView: View {
    @ObservedObject var metronome: MetronomeController
    @ObservedObject var settings: MetronomeSettings

    @State private var newInterval = 3

    var body: some View {
        NavigationStack {
            List {
                Section("Intervals (seconds)") {
                    if settings.intervals.isEmpty {
                        Text("No intervals yet")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(settings.intervals.enumerated()), id: \.offset) { pair in
                        HStack {
                            Text("\(pair.offset + 1).")
                                .foregroundStyle(.secondary)
                            Text("\(pair.element)s")
                        }
                    }
                    .onDelete { settings.remove(at: $0) }
                }

                Section("Add interval") {
                    HStack {
                        Button {
                            newInterval = max(MetronomeSettings.minInterval, newInterval - 1)
                        } label: {
                            Image(systemName: "minus")
                        }
                        .buttonStyle(.bordered)

                        Text("\(newInterval)s")
                            .font(.title3)
                            .monospacedDigit()
                            .frame(maxWidth: .infinity)

                        Button {
                            newInterval = min(MetronomeSettings.maxInterval, newInterval + 1)
                        } label: {
                            Image(systemName: "plus")
                        }
                        .buttonStyle(.bordered)
                    }

                    Button {
                        settings.addInterval(newInterval)
                    } label: {
                        Label("Add", systemImage: "plus.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                }

                Section("Intensity") {
                    Picker("Intensity", selection: $settings.intensity) {
                        ForEach(BeatIntensity.allCases) { level in
                            Text(level.rawValue).tag(level)
                        }
                    }
                }

                Section {
                    Button {
                        metronome.start(intervals: settings.intervals, intensity: settings.intensity)
                    } label: {
                        Label("Start", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .tint(.green)
                    .disabled(settings.intervals.isEmpty)
                }
            }
            .navigationTitle("Watchbeat")
        }
    }
}

/// While the metronome is running: show the sequence and a Stop button.
private struct RunningView: View {
    @ObservedObject var metronome: MetronomeController
    @ObservedObject var settings: MetronomeSettings

    var body: some View {
        VStack(spacing: 12) {
            Text(settings.intervals.map { "\($0)s" }.joined(separator: " → "))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button {
                metronome.stop()
            } label: {
                Label("Stop", systemImage: "stop.fill")
                    .frame(maxWidth: .infinity)
            }
            .tint(.red)
            .controlSize(.large)
            .buttonStyle(.borderedProminent)
        }
        .padding()
    }
}

#Preview {
    ContentView()
}
