import SwiftUI

struct ReportsView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        NavigationStack {
            List {
                Section("Collection") {
                    LabeledContent("Saved stamps", value: "\(appState.savedStamps.count)")
                    LabeledContent("Countries", value: "\(Set(appState.savedStamps.map { $0.identification.country }.filter { !$0.isEmpty }).count)")
                    LabeledContent("Categories", value: "\(Set(appState.savedStamps.map { $0.identification.category }.filter { !$0.isEmpty }).count)")
                }

                Section("Coming Later") {
                    Label("Value summaries", systemImage: "chart.line.uptrend.xyaxis")
                    Label("Country reports", systemImage: "globe.americas")
                    Label("Export collection", systemImage: "square.and.arrow.up")
                }
            }
            .navigationTitle("Reports")
        }
    }
}

