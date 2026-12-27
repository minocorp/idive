import SwiftUI

struct RootView: View {
    @Environment(Settings.self) private var settings
    @Environment(Dive.self) private var dive

    var body: some View {
        @Bindable var dive = dive
        Group {
            if let phase = dive.phase {
                DiveView(phase: phase, transcript: dive.transcript)
            } else if settings.isReady {
                HomeView()
            } else {
                SetupView()
            }
        }
        .animation(.default, value: dive.phase == nil)
        .problemAlert($dive.problem)
    }
}

extension View {
    func problemAlert(_ problem: Binding<Problem?>) -> some View {
        alert(isPresented: problem.isPresent, error: problem.wrappedValue) { _ in
            Button("OK") {}
        } message: {
            Text($0.advice)
        }
    }
}

private extension Binding where Value == Problem? {
    var isPresent: Binding<Bool> {
        Binding<Bool> { wrappedValue != nil } set: { if !$0 { wrappedValue = nil } }
    }
}
