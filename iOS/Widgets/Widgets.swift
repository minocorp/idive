import AppIntents
import SwiftUI
import WidgetKit

@main
struct Widgets: WidgetBundle {
    var body: some Widget {
        DiveControl()
        DiveActivity()
    }
}

struct DiveControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ai.minocorp.idive.control") {
            ControlWidgetButton(action: ToggleDiveIntent()) {
                Label("iDive", systemImage: "waveform")
            }
        }
        .displayName("iDive")
        .description("Start or stop talking to this iPhone.")
    }
}
