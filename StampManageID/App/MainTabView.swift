import SwiftUI

struct MainTabView: View {
    var body: some View {
        TabView {
            SavedListView()
                .tabItem {
                    Label("Browse", systemImage: "rectangle.stack")
                }

            ScanView()
                .tabItem {
                    Label("Identification", systemImage: "viewfinder")
                }

            ReportsView()
                .tabItem {
                    Label("Reports", systemImage: "chart.bar")
                }

            SettingsView()
                .tabItem {
                    Label("Settings", systemImage: "gearshape.fill")
                }
        }
        .tint(.stampBlue)
    }
}

