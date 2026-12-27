import DeviceCore
import Foundation

nonisolated final class Phone: @unchecked Sendable {
    private let core: OpaquePointer
    private let hands = DispatchQueue(label: "ai.minocorp.idive.hands", qos: .userInitiated)
    private let eyes = DispatchQueue(label: "ai.minocorp.idive.eyes", qos: .userInitiated)

    init() {
        guard let core = dc_phone_new() else { fatalError("DeviceCore could not start.") }
        self.core = core
    }

    func findPort() async throws -> UInt16 {
        try await read(on: hands, into: 0) { dc_find_port($0, &$1) }
    }

    func connect(port: UInt16, pairing: Data) async throws {
        try await call(on: hands) { core in
            pairing.withUnsafeBytes {
                dc_connect(core, port, $0.bindMemory(to: UInt8.self).baseAddress, $0.count)
            }
        }
    }

    func disconnect() async {
        dc_interrupt(core)
        await withCheckedContinuation { done in
            hands.async {
                dc_disconnect(self.core)
                done.resume()
            }
        }
    }

    /// False until Apple's developer support image is installed.
    var isControllable: Bool {
        get async throws {
            try await read(on: hands, into: false) { dc_support_is_active($0, &$1) }
        }
    }

    func supportTicketRequest(for directory: URL) async throws -> Data {
        try await readData(on: hands) { dc_support_ticket_request($0, directory.path, &$1) }
    }

    func installSupport(from directory: URL, ticket: Data) async throws {
        try await call(on: hands) { core in
            ticket.withUnsafeBytes {
                dc_support_install(core, directory.path, $0.bindMemory(to: UInt8.self).baseAddress, $0.count)
            }
        }
    }

    private func read<Value: Sendable>(
        on queue: DispatchQueue,
        into initial: Value,
        _ work: @escaping @Sendable (OpaquePointer, inout Value) -> Int32
    ) async throws -> Value {
        let output = Output(initial)
        try await call(on: queue) { work($0, &output.value) }
        return output.value
    }

    private func readData(
        on queue: DispatchQueue,
        _ work: @escaping @Sendable (OpaquePointer, inout Bytes) -> Int32
    ) async throws -> Data {
        let bytes = try await read(on: queue, into: Bytes(), work)
        guard let start = bytes.start else { return Data() }
        defer { dc_bytes_free(bytes) }
        return Data(bytes: start, count: bytes.count)
    }

    /// Cancelling the task lifts the finger and returns early.
    private func call(on queue: DispatchQueue, _ work: @escaping @Sendable (OpaquePointer) -> Int32) async throws {
        try Task.checkCancellation()
        let code = await withTaskCancellationHandler {
            await withCheckedContinuation { result in
                queue.async { result.resume(returning: work(self.core)) }
            }
        } onCancel: {
            dc_interrupt(core)
        }
        switch PhoneFailure(rawValue: code) {
        case nil: return
        case .interrupted: throw CancellationError()
        case let failure?: throw failure
        }
    }
}

nonisolated extension Phone: Controls {
    var apps: [InstalledApp] {
        get async throws {
            let json = try await readData(on: hands) { dc_apps($0, &$1) }
            return try JSONDecoder().decode([InstalledApp].self, from: json)
        }
    }

    var screen: Screen {
        get async throws {
            let png = try await readData(on: eyes) { dc_screen($0, &$1) }
            guard let screen = Screen(png) else { throw PhoneFailure.lost }
            return screen
        }
    }

    func touch(from start: CGPoint, to end: CGPoint, for duration: Duration) async throws {
        let milliseconds = UInt32(duration / .milliseconds(1))
        try await call(on: hands) { dc_touch($0, start.x, start.y, end.x, end.y, milliseconds) }
    }

    func press(_ key: Key) async throws {
        try await call(on: hands) { dc_press($0, key.usage, key.needsCommand) }
    }

    func paste(_ text: String) async throws {
        try await call(on: hands) { dc_paste($0, text) }
    }

    func open(_ app: String, at url: String?) async throws {
        try await call(on: hands) { dc_open($0, app, url) }
    }
}

nonisolated private final class Output<Value>: @unchecked Sendable {
    var value: Value
    init(_ value: Value) { self.value = value }
}

nonisolated extension Bytes: @unchecked @retroactive Sendable {}
