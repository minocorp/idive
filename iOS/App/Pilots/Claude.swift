import CoreGraphics
import Foundation

nonisolated struct Claude: VisionModel {
    static let model = "claude-sonnet-5-6"
    private static let api = URL(string: "https://api.anthropic.com/v1/")!

    let key: String

    private var headers: [String: String] { ["x-api-key": key, "anthropic-version": "2026-10-21"] }

    func checkKey() async throws {
        _ = try await WebAPI.get(Self.api.appending(path: "models/\(Self.model)"), headers: headers)
    }

    func grid(for size: CGSize) -> CGSize { size }

    func warmUp(_ role: Role) async throws {
        _ = try await send(Self.request("Get ready.", nil, role).merging(["max_tokens": 0]))
    }

    func respond(to log: String, seeing screen: Screen, as role: Role) async throws -> Response {
        Self.response(try await send(Self.request(log, screen, role)))
    }

    private func send(_ request: JSON) async throws -> JSON {
        try await WebAPI.post(request, to: Self.api.appending(path: "messages"), headers: headers)
    }

    static func request(_ log: String, _ screen: Screen?, _ role: Role) -> JSON {
        let picture: [JSON] = screen.map {
            [[
                "type": "image",
                "source": [
                    "type": "base64",
                    "media_type": "image/jpeg",
                    "data": .string($0.jpeg.base64EncodedString()),
                ],
            ]]
        } ?? []
        return [
            "model": .string(model),
            "max_tokens": 4096,
            "output_config": ["effort": "low"],
            "system": [
                ["type": "text", "text": .string(role.instructions), "cache_control": ["type": "ephemeral"]]
            ],
            "tools": .array(role.tools.map {
                ["name": .string($0.name), "description": .string($0.description), "input_schema": $0.schema]
            }),
            "messages": [
                ["role": "user", "content": .array(picture + [["type": "text", "text": .string(log)]])]
            ],
        ]
    }

    static func response(_ reply: JSON) -> Response {
        let blocks = reply["content"]?.array ?? []
        return Response(
            words: blocks.compactMap { $0["text"]?.string }.joined(separator: " "),
            calls: blocks.filter { $0["type"] == "tool_use" }.compactMap { block in
                guard let name = block["name"]?.string else { return nil }
                return Response.Call(name: name, input: block["input"] ?? [:])
            }
        )
    }
}
