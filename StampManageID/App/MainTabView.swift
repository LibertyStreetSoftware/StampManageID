import SwiftUI

struct MainTabView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        TabView(selection: $appState.selectedTab) {
            SavedListView()
                .tabItem {
                    Label("Browse", systemImage: "rectangle.stack")
                }
                .tag(AppTab.browse)

            ScanView()
                .tabItem {
                    Label("Identification", systemImage: "viewfinder")
                }
                .tag(AppTab.identification)

            BulkIdentificationView()
                .tabItem {
                    Label("Bulk Id", systemImage: "rectangle.stack.badge.plus")
                }
                .tag(AppTab.bulkIdentification)

            ReportsView()
                .tabItem {
                    Label("Reports", systemImage: "chart.bar")
                }
                .tag(AppTab.reports)
        }
        .tint(.stampBlue)
        .onChange(of: appState.selectedTab) { _, selectedTab in
            switch selectedTab {
            case .identification:
                appState.resetIdentificationForNewCapture()
            case .bulkIdentification:
                appState.requestBulkPhotoSelection()
            default:
                break
            }
        }
    }
}
