import XCTest

struct SimulatorControls: Controls {
    private static let names = [
        "com.apple.Preferences": "설정", "com.apple.MobileAddressBook": "연락처", "com.apple.reminders": "미리 알림",
        "com.apple.mobilecal": "캘린더", "com.apple.mobilesafari": "Safari", "com.apple.Maps": "지도",
        "com.apple.mobileslideshow": "사진", "com.apple.DocumentsApp": "파일", "com.apple.Health": "건강",
    ]

    @MainActor private var springboard: XCUIApplication { XCUIApplication(bundleIdentifier: "com.apple.springboard") }

    var apps: [InstalledApp] { Self.names.map { InstalledApp(id: $0, name: $1) } }

    var screen: Screen {
        get async throws {
            guard let screen = await Screen(XCUIScreen.main.screenshot().pngRepresentation) else { throw PhoneFailure.lost }
            return screen
        }
    }

    @MainActor func touch(from start: CGPoint, to end: CGPoint, for duration: Duration) async throws {
        func place(_ point: CGPoint) -> XCUICoordinate {
            springboard.coordinate(withNormalizedOffset: CGVector(dx: point.x, dy: point.y))
        }
        if start == end {
            place(start).press(forDuration: duration / .seconds(1))
        } else {
            place(start).press(forDuration: 0.02, thenDragTo: place(end), withVelocity: .default, thenHoldForDuration: 0.1)
        }
    }

    @MainActor func press(_ key: Key) async throws {
        switch key {
        case .home: XCUIDevice.shared.press(.home)
        case .selectAll: springboard.typeKey("a", modifierFlags: .command)
        case .delete: springboard.typeKey(.delete, modifierFlags: [])
        case .enter: springboard.typeKey(.return, modifierFlags: [])
        }
    }

    @MainActor func paste(_ text: String) async throws {
        UIPasteboard.general.string = text
        springboard.typeKey("v", modifierFlags: .command)
    }

    @MainActor func open(_ app: String, at url: String?) async throws {
        guard Self.names.keys.contains(app) else { throw PhoneFailure.invalid }
        if let url = url.flatMap(URL.init) {
            XCUIDevice.shared.system.open(url)
        } else {
            XCUIApplication(bundleIdentifier: app).activate()
        }
    }
}
