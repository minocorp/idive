import Foundation

typealias PhoneOpening = Task<any Controls, any Error>

protocol Pilot: AnyObject, Sendable {
    /// Reports `idle` once it hears the user. Returns when they ask to stop.
    func fly(_ opening: PhoneOpening, report: @escaping @MainActor (Report) -> Void) async throws
    func hear(_ words: String)
    func answer(approved: Bool)
}

enum Report: Equatable {
    case hearing(String)
    case heard(String)
    case working(String)
    case thinking
    case asking(Approval)
    case said(String)
    /// The newest words weren't meant for iDive.
    case ignored
    case idle
}
