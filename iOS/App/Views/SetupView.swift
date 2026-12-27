import SwiftUI

struct SetupView: View {
    @Environment(Settings.self) private var settings
    @State private var pairing: Task<Void, Never>?
    @State private var showsAIs = false
    @State private var problem: Problem?

    var body: some View {
        NavigationStack {
            List {
                SetupStep(
                    title: "Pair this iPhone",
                    detail: pairing == nil
                        ? "Lets iDive tap and type for you. You need Wi-Fi."
                        : "Open Settings, then Privacy & Security, then Developer Mode, and choose iDive.",
                    isDone: settings.isPaired
                ) {
                    if let pairing {
                        HStack {
                            Button("Cancel", role: .cancel, action: pairing.cancel)
                                .buttonStyle(.bordered)
                            ProgressView()
                        }
                    } else {
                        Button("Pair", action: pair)
                            .buttonStyle(.borderedProminent)
                    }
                }
                SetupStep(
                    title: "Connect an AI",
                    detail: "Claude, Gemini or Skydive.",
                    isDone: settings.ai != nil
                ) {
                    Button("Connect") { showsAIs = true }
                        .buttonStyle(.borderedProminent)
                        .disabled(!settings.isPaired)
                }
            }
            .navigationTitle("Set up iDive")
            .navigationDestination(isPresented: $showsAIs) { AIView() }
        }
        .problemAlert($problem)
    }

    private func pair() {
        pairing = Task {
            defer { pairing = nil }
            do {
                settings.savePairing(try await Pairing().run())
            } catch is CancellationError {
            } catch {
                problem = Problem(error)
            }
        }
    }
}

private struct SetupStep<Actions: View>: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    let isDone: Bool
    @ViewBuilder let actions: Actions

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.headline)
                    if !isDone { Text(detail).font(.subheadline).foregroundStyle(.secondary) }
                }
                if !isDone { actions }
            }
            .padding(.vertical, 6)
        } icon: {
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isDone ? AnyShapeStyle(.green) : AnyShapeStyle(.tint))
        }
    }
}
