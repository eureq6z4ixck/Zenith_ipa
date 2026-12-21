import SwiftData
import SwiftUI
import ZenithAudioEngine
import ZenithCore
import ZenithUI

@main
struct ZenithApp: App {
    @State private var settings: AppSettings
    @State private var coordinator: PlaybackCoordinator

    init() {
        let appSettings = AppSettings()
        _settings = State(initialValue: appSettings)
        _coordinator = State(initialValue: PlaybackCoordinator(settings: appSettings))
    }

    var body: some Scene {
        WindowGroup {
            ZenithRootShell(coordinator: coordinator, settings: settings)
        }
        .modelContainer(for: ZenithSchema.models)
    }
}
