/// Tells a voice from the room around it, whatever the room sounds like.
nonisolated struct Quiet {
    private static let voiceAboveRoom: Float = 2.5
    private static let quietestRoom: Float = 0.0005
    private static let roomRisePerSound: Float = 1.01

    private var room: Float = 0.01

    mutating func isVoice(_ loudness: Float) -> Bool {
        room = max(min(room * Self.roomRisePerSound, loudness), Self.quietestRoom)
        return loudness > room * Self.voiceAboveRoom
    }
}
