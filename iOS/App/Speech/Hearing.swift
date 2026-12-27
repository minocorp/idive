protocol Hearing: AnyObject {
    func open(_ report: @escaping (Heard) -> Void) async throws
    func close()
}

enum Heard: Equatable {
    case words(String)
    /// The user has probably finished.
    case pause(String)
    case sentence(String)
}
