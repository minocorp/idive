import CoreGraphics
import Foundation
import Synchronization
import Testing
@preconcurrency import WebRTC
@testable import iDive

struct SkydivePilotTests {
    @Test(.timeLimit(.minutes(1))) func `a call carries commands, questions, answers and the screen`() async throws {
        let server = FakeSkydive()
        let phone = FakePhone()
        let pilot = SkydivePilot { offer, context in
            #expect(context.contains("com.apple.Preferences"))
            return try await server.answer(offer)
        }
        let opening = PhoneOpening { phone }
        var reports: [Report] = []
        try await pilot.fly(opening) { report in
            reports.append(report)
            switch report {
            case .idle:
                pilot.hear("커피 주문해줘")
                server.command("1", ["type": "computer.confirm", "title": "18,900원을 결제할까요?"])
            case .asking:
                #expect(phone.steps.isEmpty)
                pilot.answer(approved: true)
                server.command("2", ["type": "computer.click", "x": 294, "y": 640])
                server.command("3", ["type": "computer.ink", "tool": "text1", "text": "주문했어요."])
            case .said:
                Task {
                    while !server.hasScreen { try? await Task.sleep(for: .milliseconds(50)) }
                    server.command("4", ["type": "computer.hangup"])
                }
            default: break
            }
        }

        let question = Approval(question: "18,900원을 결제할까요?", detail: "")
        #expect(reports == [.idle, .asking(question), .working("Tapping"), .thinking, .said("주문했어요.")])
        #expect(phone.steps.count == 1)
        #expect(server.received.contains { $0["text"] == "커피 주문해줘" })
        let results = server.received.flatMap { $0["results"]?.array ?? [] }
        #expect(results.map { $0["command_id"] } == ["1", "2", "3"])
        #expect(results.allSatisfy { $0["status"] == "succeeded" })
    }

    @Test(.timeLimit(.minutes(1))) func `stopping during a question ends the call`() async throws {
        let server = FakeSkydive()
        let pilot = SkydivePilot { offer, _ in try await server.answer(offer) }
        let opening = PhoneOpening { FakePhone() }
        let (questions, continuation) = AsyncStream<Void>.makeStream()
        let flight = Task {
            try await pilot.fly(opening) { report in
                if report == .idle { server.command("1", ["type": "computer.confirm", "title": "Pay?"]) }
                if case .asking = report { continuation.yield() }
            }
        }
        for await _ in questions { break }
        flight.cancel()
        _ = await flight.result
    }
}

/// The other end of the call, on the same machine.
nonisolated private final class FakeSkydive: NSObject, RTCDataChannelDelegate, RTCVideoRenderer, @unchecked Sendable {
    private let factory = RTCPeerConnectionFactory()
    private let peer: RTCPeerConnection
    private let channel: RTCDataChannel
    private var video: RTCVideoTrack?
    private let messages = Mutex<[JSON]>([])
    private let frames = Mutex(0)

    var received: [JSON] { messages.withLock(\.self) }
    var hasScreen: Bool { frames.withLock { $0 > 0 } }

    override init() {
        let configuration = RTCDataChannelConfiguration()
        configuration.isNegotiated = true
        configuration.channelId = 0
        peer = factory.peerConnection(with: RTCConfiguration(), constraints: Self.constraints, delegate: nil)!
        channel = peer.dataChannel(forLabel: "", configuration: configuration)!
        super.init()
        channel.delegate = self
    }

    func answer(_ offer: String) async throws -> String {
        try await peer.setRemoteDescription(RTCSessionDescription(type: .offer, sdp: offer))
        video = peer.transceivers.compactMap { $0.receiver.track as? RTCVideoTrack }.first
        video?.add(self)
        try await peer.setLocalDescription(peer.answer(for: Self.constraints))
        while peer.iceGatheringState != .complete { try await Task.sleep(for: .milliseconds(20)) }
        return peer.localDescription!.sdp
    }

    func command(_ id: String, _ command: JSON) {
        let message: JSON = [
            "type": "computer.commands",
            "updates": [["op": "ready", "command_id": .string(id), "command": command]],
        ]
        channel.sendData(RTCDataBuffer(data: try! JSONEncoder().encode(message), isBinary: false))
    }

    func dataChannelDidChangeState(_ channel: RTCDataChannel) {}
    func dataChannel(_ channel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        guard let message = try? JSONDecoder().decode(JSON.self, from: buffer.data) else { return }
        messages.withLock { $0.append(message) }
    }

    func setSize(_ size: CGSize) {}
    func renderFrame(_ frame: RTCVideoFrame?) { frames.withLock { $0 += 1 } }

    private static var constraints: RTCMediaConstraints {
        RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
    }
}
