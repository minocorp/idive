import CoreGraphics
import Foundation
@preconcurrency import WebRTC

final class SkydiveCall: NSObject {
    private static let connectionLimit = Duration.seconds(15)

    let messages: AsyncStream<JSON>

    private let incoming: AsyncStream<JSON>.Continuation
    private let factory: RTCPeerConnectionFactory
    private let peer: RTCPeerConnection
    private let channel: RTCDataChannel
    private let video: RTCVideoSource
    private let capturer: RTCVideoCapturer

    override init() {
        RTCInitializeSSL()
        let sound = RTCAudioSessionConfiguration.webRTC()
        sound.categoryOptions = .whileDiving
        RTCAudioSessionConfiguration.setWebRTC(sound)
        factory = RTCPeerConnectionFactory(
            encoderFactory: RTCDefaultVideoEncoderFactory(),
            decoderFactory: RTCDefaultVideoDecoderFactory()
        )
        (messages, incoming) = AsyncStream.makeStream()
        let configuration = RTCConfiguration()
        configuration.sdpSemantics = .unifiedPlan
        let channelConfiguration = RTCDataChannelConfiguration()
        channelConfiguration.isNegotiated = true
        channelConfiguration.channelId = 0
        guard let peer = factory.peerConnection(with: configuration, constraints: .none, delegate: nil),
              let channel = peer.dataChannel(forLabel: "", configuration: channelConfiguration)
        else { fatalError("WebRTC could not start.") }
        self.peer = peer
        self.channel = channel
        video = factory.videoSource(forScreenCast: true)
        capturer = RTCVideoCapturer(delegate: video)
        super.init()

        peer.add(factory.audioTrack(withTrackId: "microphone"), streamIds: ["phone"])
        let sending = RTCRtpTransceiverInit()
        sending.direction = .sendOnly
        peer.addTransceiver(with: factory.videoTrack(with: video, trackId: "screen"), init: sending)
        channel.delegate = self
    }

    func start(_ exchange: (_ offer: String) async throws -> String) async throws {
        try await peer.setLocalDescription(peer.offer(for: .none))
        while peer.iceGatheringState != .complete {
            try await Task.sleep(for: .milliseconds(20))
        }
        let answer = try await exchange(peer.localDescription?.sdp ?? "")
        try await peer.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: answer))
        preferSharpText()
        let deadline = ContinuousClock.now + Self.connectionLimit
        while channel.readyState != .open {
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// WebRTC starts at a rate that leaves text on a new screen unreadable for seconds.
    private func preferSharpText() {
        peer.setBweMinBitrateBps(300_000, currentBitrateBps: 3_000_000, maxBitrateBps: 10_000_000)
        for sender in peer.senders where sender.track?.kind == kRTCMediaStreamTrackKindVideo {
            let parameters = sender.parameters
            parameters.degradationPreference = NSNumber(value: RTCDegradationPreference.maintainResolution.rawValue)
            parameters.encodings.first?.maxBitrateBps = 8_000_000
            sender.parameters = parameters
        }
    }

    func show(_ screen: Screen) {
        guard let pixels = screen.pixelBuffer else { return }
        let frame = RTCVideoFrame(
            buffer: RTCCVPixelBuffer(pixelBuffer: pixels),
            rotation: ._0,
            timeStampNs: Int64(ProcessInfo.processInfo.systemUptime * 1_000_000_000)
        )
        video.capturer(capturer, didCapture: frame)
    }

    func send(_ message: JSON) {
        guard let data = try? JSONEncoder().encode(message) else { return }
        channel.sendData(RTCDataBuffer(data: data, isBinary: false))
    }

    func close() {
        incoming.finish()
        channel.close()
        peer.close()
    }
}

extension SkydiveCall: RTCDataChannelDelegate {
    nonisolated func dataChannelDidChangeState(_ channel: RTCDataChannel) {
        if channel.readyState == .closed { incoming.finish() }
    }

    nonisolated func dataChannel(_ channel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        guard let message = try? JSONDecoder().decode(JSON.self, from: buffer.data) else { return }
        incoming.yield(message)
    }
}

private extension RTCMediaConstraints {
    static var none: RTCMediaConstraints {
        RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
    }
}

private extension Screen {
    var pixelBuffer: CVPixelBuffer? {
        // Video encoders refuse odd sizes.
        let width = image.width / 2 * 2
        let height = image.height / 2 * 2
        let attributes = [kCVPixelBufferIOSurfacePropertiesKey: [:] as CFDictionary] as CFDictionary
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, attributes, &buffer)
        guard let buffer else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let context = CGContext(
            data: CVPixelBufferGetBaseAddress(buffer),
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer),
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )
        context?.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return buffer
    }
}
