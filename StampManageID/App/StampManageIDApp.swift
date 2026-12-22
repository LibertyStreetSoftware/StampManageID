import SwiftUI

@main
struct StampManageIDApp: App {
    @StateObject private var appState = AppState()

    init() {
        #if DEBUG
        print("🛠️ Debug build")
        #else
        print("🚀 Release build")
        #endif
    }

    var body: some Scene {
        WindowGroup {
            StartupView()
                .environmentObject(appState)
                .task {
                    appState.prepareDatabase()
                    appState.prepareSubscriptions()
                    appState.prepareCurrencyRates()
                }
        }
    }
}
