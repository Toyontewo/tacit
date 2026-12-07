import SwiftUI

@main
struct TacitApp: App {
    @State private var model: AppModel
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false

    init() {
        // Before anything reads settings, the data folder or the Keychain.
        LegacyMigration.run()
        _model = State(initialValue: AppModel())
    }

    var body: some Scene {
        MenuBarExtra {
            MenuBarContent()
                .environment(model)
        } label: {
            MenuBarLabel(model: model)
        }

        Window("Tacit", id: WindowID.main) {
            MainWindowView()
                .environment(model)
                .tracksDockPresence()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1120, height: 720)
        .defaultLaunchBehavior(hasCompletedOnboarding ? .suppressed : .presented)

        Window("New Call", id: WindowID.precall) {
            PreCallView()
                .environment(model)
                .tracksDockPresence()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 540, height: 720)
        .defaultLaunchBehavior(.suppressed)

        Window("Live Transcript", id: WindowID.transcript) {
            LiveTranscriptView()
                .environment(model)
                .tracksDockPresence()
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 780, height: 640)
        .defaultLaunchBehavior(.suppressed)

        Settings {
            SettingsView()
                .environment(model)
                .tracksDockPresence()
        }
    }
}

/// The menu bar icon. It's always on screen, so it's where the app grabs SwiftUI's window
/// actions for code outside the scene graph (overlay panels, hotkeys).
private struct MenuBarLabel: View {
    let model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Image(model.call.phase == .live ? "MenuBarLive" : "MenuBarIdle")
            .onAppear {
                model.openWindowAction = { openWindow(id: $0) }
                model.openSettingsAction = { openSettings() }
                #if DEBUG
                if UserDefaults.standard.string(forKey: "debugSidebar") != nil { openWindow(id: WindowID.main) }
                // `-debugOpenWindow precall` opens that window at launch.
                if let id = UserDefaults.standard.string(forKey: "debugOpenWindow") { openWindow(id: id) }
                // `-debugStartCall YES` starts a real call at launch (pair with `-debugDropSTT 15`).
                if UserDefaults.standard.bool(forKey: "debugStartCall") {
                    Task {
                        try? await Task.sleep(for: .seconds(2))
                        await model.startCall()
                        openWindow(id: WindowID.transcript)
                    }
                }
                #endif
            }
    }
}

enum WindowID {
    static let main = "main"
    static let transcript = "transcript"
    static let precall = "precall"
}
