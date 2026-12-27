import AppIntents
import SwiftUI

@main
struct IDiveApp: App {
    @State private var settings: Settings
    @State private var dive: Dive

    init() {
        let settings = Settings()
        let dive = Dive(settings: settings)
        _settings = State(initialValue: settings)
        _dive = State(initialValue: dive)
        DiveRemote.toggle = dive.toggle
        DiveRemote.stop = dive.stop
        DiveRemote.answer = dive.answer
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(settings)
                .environment(dive)
        }
    }
}

struct DiveShortcuts: AppShortcutsProvider {
    static let shortcutTileColor = ShortcutTileColor.navy

    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: ToggleDiveIntent(),
            phrases: ["Start \(.applicationName)", "Talk to \(.applicationName)"],
            shortTitle: "Start",
            systemImageName: "waveform"
        )
    }
}
