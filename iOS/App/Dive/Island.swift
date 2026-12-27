@preconcurrency import ActivityKit

final class Island {
    private var activity: Activity<DiveAttributes>?
    private var next: DiveAttributes.ContentState?
    private var updating: Task<Void, Never>?

    init() {
        for leftover in Activity<DiveAttributes>.activities {
            Task { await leftover.end(nil, dismissalPolicy: .immediate) }
        }
    }

    func show(_ state: DiveAttributes.ContentState?) {
        guard let state else {
            updating?.cancel()
            Task { [activity] in await activity?.end(nil, dismissalPolicy: .immediate) }
            activity = nil
            return
        }
        guard let activity else {
            let content = ActivityContent(state: state, staleDate: nil)
            activity = try? Activity.request(attributes: DiveAttributes(), content: content)
            return
        }
        next = state
        guard updating == nil else { return }
        updating = Task {
            while let state = next, !Task.isCancelled {
                next = nil
                await activity.update(ActivityContent(state: state, staleDate: nil), alertConfiguration: alert(for: state))
            }
            updating = nil
        }
    }

    /// An alert opens the island, but only once iDive's hands are off the screen under it.
    private func alert(for state: DiveAttributes.ContentState) -> AlertConfiguration? {
        switch state.phase {
        case .asking(let approval):
            AlertConfiguration(title: "\(approval.question)", body: "\(approval.detail)", sound: .default)
        case .answered:
            AlertConfiguration(title: "\(state.caption)", body: "", sound: .named("Silence.wav"))
        case .connecting, .listening, .thinking, .working:
            nil
        }
    }
}
