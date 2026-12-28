import SwiftUI

@main
struct RTarrApp: App {
    @State private var appModel: AppModel

    init() {
        let arguments = ProcessInfo.processInfo.arguments
        // Test/screenshot hook: "-rtarrResetSettings" clears saved servers, defaults and API keys at launch.
        if arguments.contains("-rtarrResetSettings") {
            SettingsStore.resetPersistedState()
        }
        let model = AppModel(settings: SettingsStore())
        // Test/screenshot hook: "-rtarrStartTab movies|tv|search|library|settings" opens straight to a tab.
        if let index = arguments.firstIndex(of: "-rtarrStartTab"), index + 1 < arguments.count {
            switch arguments[index + 1] {
            case "movies": model.selectedTab = .movies
            case "tv": model.selectedTab = .tv
            case "search": model.selectedTab = .search
            case "activity", "library": model.selectedTab = .activity
            case "settings": model.selectedTab = .settings
            default: break
            }
        }
        _appModel = State(initialValue: model)
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(appModel)
                .environment(appModel.settings)
        }
    }
}
