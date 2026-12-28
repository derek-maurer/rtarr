import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var appModel

    var body: some View {
        @Bindable var appModel = appModel

        TabView(selection: $appModel.selectedTab) {
            BrowseScreen(kind: .movie)
                .tabItem { Label("Movies", systemImage: "film") }
                .tag(AppModel.Tab.movies)

            BrowseScreen(kind: .tvSeries)
                .tabItem { Label("TV", systemImage: "tv") }
                .tag(AppModel.Tab.tv)

            SearchScreen()
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
                .tag(AppModel.Tab.search)

            ActivityScreen()
                .tabItem { Label("Activity", systemImage: "arrow.down.circle") }
                .tag(AppModel.Tab.activity)

            SettingsView()
                .tabItem { Label("Settings", systemImage: "slider.horizontal.3") }
                .tag(AppModel.Tab.settings)
        }
        .tint(.rtarrAccent)
        .overlay(alignment: .bottom) {
            if let snackbar = appModel.snackbar {
                SnackbarView(message: snackbar) {
                    snackbar.action?()
                    appModel.dismissSnackbar()
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 92)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.35), value: appModel.snackbar?.id)
        .sheet(item: $appModel.pendingChoice) { choice in
            MatchPickerSheet(choice: choice)
                .environment(appModel)
                .environment(appModel.settings)
        }
        .task {
            await appModel.refreshConnections()
        }
    }
}
