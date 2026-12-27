import SwiftUI
import WidgetKit

struct DiveActivity: Widget {
    /// Anything wider pushes the clock off the screen.
    private static let widestStep: CGFloat = 76
    private static let besideCamera: CGFloat = 32
    /// Keeps the first letter of the last line out of the round corner.
    private static let sides: CGFloat = 26

    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DiveAttributes.self) { context in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    PhaseLabel(phase: context.state.phase).font(.subheadline)
                    Spacer()
                    StopButton()
                }
                DiveDetails(state: context.state)
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    PhaseLabel(phase: context.state.phase).font(.subheadline).lineLimit(1).frame(height: Self.besideCamera)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    StopButton().frame(height: Self.besideCamera)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    DiveDetails(state: context.state)
                }
            } compactLeading: {
                PhaseLabel(phase: context.state.phase).labelStyle(.iconOnly)
            } compactTrailing: {
                if context.state.phase.isBusy {
                    PhaseLabel(phase: context.state.phase)
                        .labelStyle(.titleOnly)
                        .font(.caption.bold())
                        .lineLimit(1)
                        .frame(maxWidth: Self.widestStep)
                }
            } minimal: {
                PhaseLabel(phase: context.state.phase).labelStyle(.iconOnly)
            }
            .contentMargins(.horizontal, Self.sides, for: .expanded)
            .keylineTint(context.state.phase.color)
        }
    }
}

private struct DiveDetails: View {
    let state: DiveAttributes.ContentState

    var body: some View {
        if case .asking(let approval) = state.phase {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(approval.question).font(.headline)
                    Text(approval.detail).font(.subheadline).foregroundStyle(.secondary)
                }
                .lineLimit(1)
                HStack {
                    Button(intent: AnswerIntent(approved: false)) { Text("Don’t Allow").frame(maxWidth: .infinity) }
                        .tint(.gray)
                        .foregroundStyle(.primary)
                    Button(intent: AnswerIntent(approved: true)) { Text("Allow").frame(maxWidth: .infinity) }
                        .buttonStyle(.borderedProminent)
                        .tint(.cyan)
                        .foregroundStyle(.black)
                }
                .font(.headline)
            }
        } else if !state.caption.isEmpty {
            Text(state.caption)
                .font(.headline)
                .lineLimit(3)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct StopButton: View {
    var body: some View {
        Button("Stop", systemImage: "stop.fill", intent: StopDiveIntent())
            .labelStyle(.iconOnly)
            .buttonBorderShape(.circle)
            .controlSize(.small)
            .tint(.red)
    }
}
