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
                Section("Sequence") {
                    if settings.items.isEmpty {
                        Text("No items yet")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(Array(settings.items.enumerated()), id: \.offset) { pair in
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

                    Button {
                        settings.addPause()
                    } label: {
                        Label("Add pause", systemImage: "pause.circle.fill")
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
                        metronome.start(items: settings.items, intensity: settings.intensity)
                    } label: {
                        Label("Start", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .tint(.green)
                    .disabled(!settings.hasBeat)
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
        VStack(spacing: 8) {
            Text(settings.items.map(\.label).joined(separator: " → "))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Spacer(minLength: 0)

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

            Spacer(minLength: 0)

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
