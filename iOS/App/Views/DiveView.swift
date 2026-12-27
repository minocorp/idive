import SwiftUI

struct DiveView: View {
    let phase: DivePhase
    let transcript: Transcript

    @Environment(Dive.self) private var dive
    @State private var typed = ""

    var body: some View {
        Group {
            if case .asking(let approval) = phase {
                ApprovalView(approval: approval)
            } else {
                TranscriptView(transcript: transcript)
            }
        }
        .safeAreaInset(edge: .top) {
            PhaseLabel(phase: phase)
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
        }
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                TextField("Type instead", text: $typed)
                    .submitLabel(.send)
                    .onSubmit(send)
                    .padding(.horizontal, 20)
                    .frame(minHeight: 52)
                    .glassEffect(.regular.interactive())
                Button("Stop", systemImage: "stop.fill", action: dive.stop)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.glassProminent)
                    .buttonBorderShape(.circle)
                    .controlSize(.extraLarge)
                    .tint(.red)
            }
            .padding()
        }
        .animation(.default, value: phase)
    }

    private func send() {
        guard !typed.isEmpty else { return }
        dive.hear(typed)
        typed = ""
    }
}

private struct TranscriptView: View {
    let transcript: Transcript

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 20) {
                ForEach(transcript.lines) { line in
                    Text(line.words)
                        .font(line.speaker == .user ? .title3 : .title2.bold())
                        .foregroundStyle(line.speaker == .user ? .secondary : .primary)
                }
                if !transcript.hearing.isEmpty {
                    Text(transcript.hearing).font(.title3)
                }
            }
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 24)
        }
        .defaultScrollAnchor(.bottom)
        .animation(.default, value: transcript)
    }
}

private struct ApprovalView: View {
    let approval: Approval
    @Environment(Dive.self) private var dive

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            VStack(alignment: .leading, spacing: 8) {
                Text(approval.question).font(.largeTitle.bold())
                Text(approval.detail).font(.title3).foregroundStyle(.secondary)
            }
            HStack {
                Button { dive.answer(approved: false) } label: { Text("Don’t Allow").frame(maxWidth: .infinity) }
                    .buttonStyle(.glass)
                Button { dive.answer(approved: true) } label: { Text("Allow").frame(maxWidth: .infinity) }
                    .buttonStyle(.glassProminent)
            }
            .controlSize(.extraLarge)
        }
        .padding(.horizontal, 24)
        .frame(maxHeight: .infinity)
    }
}
