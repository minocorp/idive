import BackgroundTasks

final class BackgroundHold {
    private static let identifier = "\(Bundle.main.bundleIdentifier!).pairing.session"
    private static weak var current: BackgroundHold?
    private static let isRegistered = BGTaskScheduler.shared.register(
        forTaskWithIdentifier: identifier,
        using: .main
    ) { task in
        guard let task = task as? BGContinuedProcessingTask else { return }
        if let current { current.adopt(task) } else { task.setTaskCompleted(success: true) }
    }

    private let limit: Duration
    private var task: BGContinuedProcessingTask?

    init(limit: Duration) {
        self.limit = limit
        Self.current = self
        guard Self.isRegistered else { return }
        let request = BGContinuedProcessingTaskRequest(
            identifier: Self.identifier,
            title: "Pairing iDive",
            subtitle: "Choose iDive under Developer Mode"
        )
        request.strategy = .fail
        BGTaskScheduler.shared.submitTaskRequest(request) { _ in }
    }

    func advance(to elapsed: Duration) {
        task?.progress.completedUnitCount = elapsed.components.seconds
    }

    func end() {
        task?.setTaskCompleted(success: true)
        task = nil
        Self.current = nil
    }

    private func adopt(_ task: BGContinuedProcessingTask) {
        task.progress.totalUnitCount = limit.components.seconds
        self.task = task
    }
}
