import CoreGraphics

nonisolated enum Move: Equatable, Sendable {
    case step(Step, label: String)
    case ask(Approval)
    case ignore
    case end

    struct Mistake: Error, Equatable {
        let explanation: String
    }

    init(_ call: Response.Call, on grid: CGSize) throws(Mistake) {
        let input = call.input
        let label = input["label"]?.string ?? call.name

        func text(_ name: String) throws(Mistake) -> String {
            guard let text = input[name]?.string, !text.isEmpty else { throw Mistake(explanation: "\(name) is missing") }
            return text
        }
        func point(_ x: String, _ y: String) throws(Mistake) -> CGPoint {
            guard let x = input[x]?.number, let y = input[y]?.number else {
                throw Mistake(explanation: "\(x) and \(y) are missing")
            }
            let point = CGPoint(x: x / grid.width, y: y / grid.height)
            guard (0...1).contains(point.x), (0...1).contains(point.y) else {
                throw Mistake(explanation: "that point is off the screen")
            }
            return point
        }
        func choice<Choice: RawRepresentable<String>>(_ name: String) throws(Mistake) -> Choice {
            guard let choice = Choice(rawValue: try text(name)) else {
                throw Mistake(explanation: "\(name) has no such option")
            }
            return choice
        }

        switch call.name {
        case "tap":
            let point = try point("x", "y")
            self = .step(input["hold"]?.bool == true ? .hold(point) : .tap(point), label: label)
        case "scroll":
            let center = input["x"] == nil ? CGPoint(x: 0.5, y: 0.5) : try point("x", "y")
            self = .step(.scroll(try choice("direction"), try choice("distance"), around: center), label: label)
        case "drag":
            self = .step(.drag(from: try point("from_x", "from_y"), to: try point("to_x", "to_y")), label: label)
        case "type":
            let typing = Step.type(
                input["text"]?.string ?? "",
                replacing: input["replace"]?.bool ?? false,
                submitting: input["submit"]?.bool ?? false
            )
            self = .step(typing, label: label)
        case "press":
            let button: Button = try choice("button")
            self = .step(button.step, label: label)
        case "open":
            self = .step(.open(app: try text("app"), url: input["url"]?.string), label: label)
        case "wait":
            self = .step(.wait(.seconds(1)), label: label)
        case "ask_approval":
            self = .ask(Approval(question: try text("question"), detail: input["detail"]?.string ?? ""))
        case "ignore": self = .ignore
        case "end": self = .end
        default: throw Mistake(explanation: "there is no tool called \(call.name)")
        }
    }

    enum Button: String, CaseIterable {
        case home, back, enter, delete

        var step: Step {
            switch self {
            case .home: .press(.home)
            case .back: .goBack
            case .enter: .press(.enter)
            case .delete: .press(.delete)
            }
        }
    }
}

nonisolated extension Tool {
    static let all: [Tool] = [
        Tool(
            "tap", "Tap the center of one control.",
            ["x": x, "y": y, "hold": ["type": "boolean", "description": "Press and hold, for a context menu"]],
            required: ["x", "y"]
        ),
        Tool(
            "scroll", "Show more of a page or list. down shows what is further down.",
            [
                "direction": choice(Step.Direction.allCases.map(\.rawValue)),
                "distance": choice(Step.Distance.allCases.map(\.rawValue)),
                "x": x, "y": y,
            ],
            required: ["direction", "distance"]
        ),
        Tool(
            "drag",
            "Move a slider, an item or a picker wheel. From the top right edge down opens Control Center.",
            ["from_x": x, "from_y": y, "to_x": x, "to_y": y],
            required: ["from_x", "from_y", "to_x", "to_y"]
        ),
        Tool(
            "type", "Enter text in the focused field, in any language. Tap the field first.",
            [
                "text": ["type": "string"],
                "replace": ["type": "boolean", "description": "Replace everything in the field"],
                "submit": ["type": "boolean", "description": "Press Return afterwards"],
            ],
            required: ["text"]
        ),
        Tool(
            "press", "Press a button. home only when the user asks for the Home Screen.",
            ["button": choice(Move.Button.allCases.map(\.rawValue))],
            required: ["button"]
        ),
        Tool(
            "open", "Open or switch to an app from anywhere, optionally at an address it understands.",
            [
                "app": ["type": "string", "description": "The app's bundle ID"],
                "url": [
                    "type": "string",
                    "description": "Such as https://… for Safari, maps://?q=… for Maps or prefs:root=WIFI for Settings",
                ],
            ],
            required: ["app"]
        ),
        Tool("wait", "Wait a second for a page that is still loading.", [:], required: []),
        Tool(
            "ask_approval", "Ask the user to allow the next step. Their answer comes back in the log.",
            [
                "question": ["type": "string", "description": "What will happen, as a short question: Pay ₩18,900?"],
                "detail": ["type": "string", "description": "What it is for, in a few words"],
            ],
            required: ["question"]
        ),
        Tool("ignore", "Do nothing, because the newest words weren't meant for you.", [:], required: []),
        Tool("end", "Stop iDive. Only when the user just asked to stop, never because a request is done.", [:], required: []),
    ]

    private static let x: JSON = ["type": "integer", "description": "Position across the screen"]
    private static let y: JSON = ["type": "integer", "description": "Position down the screen"]

    private static func choice(_ values: [String]) -> JSON {
        ["type": "string", "enum": .array(values.map { .string($0) })]
    }

    private init(_ name: String, _ description: String, _ fields: [String: JSON], required: [String]) {
        let label: JSON = [
            "type": "string",
            "description": """
                What this does, in the user's language, shown in a tiny space while it happens. \
                At most 10 letters, or 7 in Korean: Typing, 메시지 입력
                """,
        ]
        let isStep = !["ask_approval", "ignore", "end"].contains(name)
        self.name = name
        self.description = description
        schema = [
            "type": "object",
            "properties": .object(isStep ? fields.merging(["label": label]) { $1 } : fields),
            "required": .array(((isStep ? ["label"] : []) + required).map { .string($0) }),
        ]
    }
}
