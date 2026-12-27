import SwiftUI

struct SettingsView: View {
    @Environment(Settings.self) private var settings
    @Environment(Dive.self) private var dive
    @Environment(\.dismiss) private var dismiss
    @State private var asksToReset = false
    @State private var problem: Problem?

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            Form {
                Section {
                    NavigationLink {
                        AIView()
                    } label: {
                        LabeledContent("AI", value: settings.ai?.name ?? "None")
                    }
                }
                Section {
                    Toggle("Speak Replies", isOn: $settings.speaksReplies)
                }
                Section {
                    Button("Reset Pairing", role: .destructive) { asksToReset = true }
                        .confirmationDialog("Reset pairing?", isPresented: $asksToReset) {
                            Button("Reset Pairing", role: .destructive, action: reset)
                        } message: {
                            Text("iDive can’t control this iPhone until you pair it again.")
                        }
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                Button("Done", systemImage: "checkmark", role: .confirm) { dismiss() }
            }
            .problemAlert($problem)
        }
    }

    private func reset() {
        Task {
            do {
                try await dive.resetPairing()
                dismiss()
            } catch {
                problem = Problem(error)
            }
        }
    }
}
