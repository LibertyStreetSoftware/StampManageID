import SwiftUI

@main
struct StampManageIDApp: App {
    @StateObject private var appState = AppState()

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(appState)
                .task {
                    appState.prepareDatabase()
                    appState.prepareSubscriptions()
                }
        }
    }
}

