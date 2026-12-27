import SwiftUI

struct HomeView: View {
    @Environment(Dive.self) private var dive
    @State private var showsSettings = false

    var body: some View {
        NavigationStack {
            ContentUnavailableView {
                Label("Say it, watch it happen", systemImage: "water.waves")
            } description: {
                Text("“Tell Jisu I’ll be ten minutes late”")
            }
            .toolbar {
                Button("Settings", systemImage: "gearshape") { showsSettings = true }
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 12) {
                    Button(action: dive.start) {
                        Label("Start", systemImage: "waveform")
                            .font(.title3.bold())
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.extraLarge)
                    Text("To start from any app, add iDive to the Action button or Control Center.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }
                .padding()
            }
            .sheet(isPresented: $showsSettings) { SettingsView() }
        }
    }
}
