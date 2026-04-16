import SwiftUI

@main
struct CheatSheetApp: App {
    @StateObject private var frontmostAppMonitor = FrontmostAppMonitor()
    @StateObject private var liveShortcutProvider = LiveShortcutProvider()
    private let library = ShortcutLibrary.load()

    var body: some Scene {
        MenuBarExtra("CheatSheet", systemImage: "command.square") {
            CheatSheetView(
                library: library,
                frontmostAppMonitor: frontmostAppMonitor,
                liveShortcutProvider: liveShortcutProvider
            )
        }
        .menuBarExtraStyle(.window)

        Settings {
            EmptyView()
        }
    }
}
