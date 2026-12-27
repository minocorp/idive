import CoreGraphics
import Foundation
import Testing
import UniformTypeIdentifiers
@testable import iDive

struct ModelTests {
    private let role = Role(instructions: "Be brief.", tools: Tool.all)

    @Test func `Claude gets the picture, the log and the tools`() throws {
        let request = Claude.request("User: 설정 열어줘", Screen(Picture.png()), role)
        let content = try #require(request["messages"]?.array.first?["content"]?.array)
        #expect(content[0]["source"]?["media_type"] == "image/jpeg")
        #expect(content[1]["text"] == "User: 설정 열어줘")
        #expect(request["tools"]?.array.count == Tool.all.count)
    }

    @Test func `Claude's tool calls and words are read`() {
        let reply: JSON = ["content": [
            ["type": "thinking", "thinking": "…"],
            ["type": "tool_use", "id": "1", "name": "tap", "input": ["x": 3, "y": 4]],
            ["type": "text", "text": "보냈어요."],
        ]]
        #expect(Claude.response(reply) == Response(words: "보냈어요.", calls: [.init(name: "tap", input: ["x": 3, "y": 4])]))
    }

    @Test func `Gemini gets the picture, the log and the tools`() throws {
        let request = Gemini.request("User: 설정 열어줘", try #require(Screen(Picture.png())), role)
        let content = try #require(request["input"]?.array.first?["content"]?.array)
        #expect(content[0]["mime_type"] == "image/jpeg")
        #expect(content[1]["text"] == "User: 설정 열어줘")
        #expect(request["tools"]?.array.first?["type"] == "function")
    }

    @Test func `Gemini's tool calls and words are read`() {
        let reply: JSON = ["steps": [
            ["type": "thought", "signature": "…"],
            ["type": "function_call", "id": "1", "name": "press", "arguments": ["button": "back"]],
            ["type": "model_output", "content": [["type": "text", "text": "끝났어요."]]],
        ]]
        #expect(Gemini.response(reply) == Response(words: "끝났어요.", calls: [.init(name: "press", input: ["button": "back"])]))
    }

    @Test func `whole numbers are sent without a decimal point`() throws {
        #expect(String(decoding: try JSONEncoder().encode(["max": 4096] as JSON), as: UTF8.self) == #"{"max":4096}"#)
    }
}
