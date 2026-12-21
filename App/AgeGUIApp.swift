import SwiftUI

@main
struct AgeGUIApp: App {
    @State private var state = AppState()

    var body: some Scene {
        WindowGroup("Age Archive") {
            ArchiveView(state: state)
        }
        .windowResizability(.contentSize)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}
