import SafariServices
import SwiftUI

struct AIView: View {
    @Environment(Settings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        Form {
            if settings.connected.count > 1 {
                Picker("Use", selection: $settings.chosenAI) {
                    ForEach(AI.allCases.filter(settings.connected.contains)) { Text($0.name) }
                }
            }
            KeySection(ai: .claude, note: "Get a key at platform.claude.com. You pay Anthropic for what you use.") {
                try await Claude(key: $0).checkKey()
            }
            KeySection(ai: .gemini, note: "Get a key at aistudio.google.com. You pay Google for what you use.") {
                try await Gemini(key: $0).checkKey()
            }
            SkydiveSection()
        }
        .navigationTitle("AI")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct KeySection: View {
    let ai: AI
    let note: LocalizedStringKey
    let check: (String) async throws -> Void

    @Environment(Settings.self) private var settings
    @State private var key = ""
    @State private var isChecking = false
    @State private var problem: Problem?

    var body: some View {
        Section {
            if settings.connected.contains(ai) {
                ConnectedRow(ai: ai)
            } else {
                HStack {
                    SecureField("API Key", text: $key)
                        .submitLabel(.done)
                        .onSubmit(connect)
                    if isChecking {
                        ProgressView()
                    } else if !key.isEmpty {
                        Button("Connect", action: connect)
                    }
                }
            }
        } header: {
            Text(ai.name)
        } footer: {
            Text(note)
        }
        .problemAlert($problem)
    }

    private func connect() {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty, !isChecking else { return }
        isChecking = true
        Task {
            defer { isChecking = false }
            do {
                try await check(key)
                settings.connect(ai, with: Data(key.utf8))
                self.key = ""
            } catch {
                problem = Problem(error)
            }
        }
    }
}

private struct SkydiveSection: View {
    private struct Page: Identifiable {
        let id: URL
    }

    @Environment(Settings.self) private var settings
    @State private var page: Page?
    @State private var signIn: Task<Void, Never>?
    @State private var problem: Problem?

    var body: some View {
        Section {
            if settings.connected.contains(.skydive) {
                ConnectedRow(ai: .skydive)
            } else {
                Button("Sign in with ChatGPT", action: connect)
            }
        } header: {
            Text("Skydive")
        } footer: {
            Text("""
                Included in ChatGPT Pro and Business Premium. OpenAI has no official way in for other apps, so \
                its page says Codex and this may stop working.
                """)
        }
        .sheet(item: $page) {
            signIn?.cancel()
        } content: {
            SafariView(url: $0.id).ignoresSafeArea()
        }
        .problemAlert($problem)
    }

    private func connect() {
        signIn?.cancel()
        signIn = Task {
            defer { page = nil }
            do {
                settings.connect(.skydive, with: try await ChatGPTAccount.signIn { page = Page(id: $0) })
            } catch is CancellationError {
            } catch {
                problem = Problem(error)
            }
        }
    }
}

private struct ConnectedRow: View {
    let ai: AI
    @Environment(Settings.self) private var settings

    var body: some View {
        LabeledContent("Connected") {
            Image(systemName: "checkmark").foregroundStyle(.green).accessibilityHidden(true)
        }
        Button("Disconnect", role: .destructive) { settings.disconnect(ai) }
    }
}

private struct SafariView: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ controller: SFSafariViewController, context: Context) {}
}
