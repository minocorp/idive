import CoreGraphics
import Foundation

nonisolated struct Gemini: VisionModel {
    static let model = "gemini-helium"
    private static let api = URL(string: "https://generativelanguage.googleapis.com/v1beta/")!

    let key: String

    private var headers: [String: String] { ["x-goog-api-key": key] }

    func checkKey() async throws {
        _ = try await WebAPI.get(Self.api.appending(path: "models/\(Self.model)"), headers: headers)
    }

    func grid(for size: CGSize) -> CGSize { CGSize(width: 1000, height: 1000) }

    func warmUp(_ role: Role) async throws { try await checkKey() }

    func respond(to log: String, seeing screen: Screen, as role: Role) async throws -> Response {
        let request = Self.request(log, screen, role)
        return Self.response(
            try await WebAPI.post(request, to: Self.api.appending(path: "interactions"), headers: headers)
        )
    }

    static func request(_ log: String, _ screen: Screen, _ role: Role) -> JSON {
        [
            "model": .string(model),
            "store": false,
            "generation_config": ["thinking_level": "low"],
            "system_instruction": .string(role.instructions),
            "tools": .array(role.tools.map {
                [
                    "type": "function",
                    "name": .string($0.name),
                    "description": .string($0.description),
                    "parameters": $0.schema,
                ]
            }),
            "input": [
                [
                    "type": "user_input",
                    "content": [
                        [
                            "type": "image",
                            "mime_type": "image/jpeg",
                            "data": .string(screen.jpeg.base64EncodedString()),
                        ],
                        ["type": "text", "text": .string(log)],
                    ],
                ]
            ],
        ]
    }

    static func response(_ reply: JSON) -> Response {
        let steps = reply["steps"]?.array ?? []
        let output = steps.filter { $0["type"] == "model_output" }.flatMap { $0["content"]?.array ?? [] }
        return Response(
            words: output.compactMap { $0["text"]?.string }.joined(separator: " "),
            calls: steps.filter { $0["type"] == "function_call" }.compactMap { step in
                guard let name = step["name"]?.string else { return nil }
                return Response.Call(name: name, input: step["arguments"] ?? [:])
            }
        )
    }
}
