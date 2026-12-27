import SwiftUI

struct PhaseLabel: View {
    let phase: DivePhase

    var body: some View {
        Label(title, systemImage: symbol).foregroundStyle(phase.color)
    }

    private var title: String {
        switch phase {
        case .connecting(let step), .thinking(let step), .working(let step): step
        case .listening, .answered: "Listening"
        case .asking: "Asking"
        }
    }

    private var symbol: String {
        switch phase {
        case .connecting: "antenna.radiowaves.left.and.right"
        case .listening, .answered: "waveform"
        case .thinking: "ellipsis"
        case .working: "hand.tap.fill"
        case .asking: "questionmark.circle.fill"
        }
    }
}

nonisolated extension DivePhase {
    var color: Color {
        if case .asking = self { .orange } else { .cyan }
    }

    var isBusy: Bool {
        switch self {
        case .connecting, .thinking, .working: true
        case .listening, .asking, .answered: false
        }
    }
}
