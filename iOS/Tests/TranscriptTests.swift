import Testing
@testable import iDive

struct TranscriptTests {
    @Test func `an answer comes back after words that weren't meant for iDive`() {
        var transcript = Transcript()
        transcript.add("와이파이 켜줘", by: .user)
        transcript.add("켰어요.", by: .iDive)
        transcript.hearing = "v."
        #expect(transcript.latest == "v.")
        transcript.add("v.", by: .user)
        transcript.forgetNewestWords()
        #expect(transcript.latest == "켰어요.")
    }
}
