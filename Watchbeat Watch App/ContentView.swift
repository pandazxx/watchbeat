import SwiftUI

struct ContentView: View {
    @StateObject private var metronome = MetronomeController()

    var body: some View {
        VStack {
            if metronome.isRunning {
                Button {
                    metronome.stop()
                } label: {
                    Label("Stop", systemImage: "stop.fill")
                        .frame(maxWidth: .infinity)
                }
                .tint(.red)
            } else {
                Button {
                    metronome.start()
                } label: {
                    Label("Start", systemImage: "play.fill")
                        .frame(maxWidth: .infinity)
                }
                .tint(.green)
            }
        }
        .controlSize(.large)
        .buttonStyle(.borderedProminent)
        .padding()
    }
}

#Preview {
    ContentView()
}
