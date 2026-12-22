import SwiftUI

struct MainTabView: View {
    @EnvironmentObject private var appState: AppState
    @State private var scanDraft: StampScanDraft?
    @State private var batchExitTab: AppTab?

    var body: some View {
        let locked = !appState.isIdentificationAccessAllowed
        Group {
            if #available(iOS 18.4, *) {
                TabView(selection: selection) {
                    Tab("Browse", systemImage: "rectangle.stack", value: AppTab.browse) {
                        SavedListView(batchExitTab: $batchExitTab)
                    }
                    Tab("Identify", systemImage: "viewfinder", value: AppTab.identification) {
                        identification
                    }
                    .disabled(locked)
                    Tab("Bulk Id", systemImage: "rectangle.stack.badge.plus", value: AppTab.bulkIdentification) {
                        bulkIdentification
                    }
                    .disabled(locked)
                    Tab("Reports", systemImage: "chart.bar", value: AppTab.reports) {
                        ReportsView()
                    }
                }
            } else {
                TabView(selection: selection) {
                    SavedListView(batchExitTab: $batchExitTab)
                        .tabItem { Label("Browse", systemImage: "rectangle.stack") }
                        .tag(AppTab.browse)
                    identification
                        .tabItem { Label("Identify", systemImage: locked ? "lock" : "viewfinder") }
                        .tag(AppTab.identification)
                    bulkIdentification
                        .tabItem { Label("Bulk Id", systemImage: locked ? "lock" : "rectangle.stack.badge.plus") }
                        .tag(AppTab.bulkIdentification)
                    ReportsView()
                        .tabItem { Label("Reports", systemImage: "chart.bar") }
                        .tag(AppTab.reports)
                }
            }
        }
        .onChange(of: appState.selectedCollectionID) { scanDraft = nil }
        .onChange(of: appState.savedStampNavigationRequestID) { scanDraft = nil }
    }

    // Older tab bars don't support disabling individual tabs.
    private var selection: Binding<AppTab> {
        Binding {
            appState.selectedTab == .settings ? .browse : appState.selectedTab
        } set: { tab in
            if tab == .identification || tab == .bulkIdentification {
                guard appState.isIdentificationAccessAllowed else { return }
            }
            // Close the batch detail before leaving Browse, including detours to other tabs.
            if tab != .browse, appState.isBrowsingBatchStamp {
                batchExitTab = tab
                return
            }
            appState.selectedTab = tab
        }
    }

    // Keep only the review photos when leaving the tab, never a live camera.
    private var identification: some View {
        ZStack {
            if appState.selectedTab == .identification {
                ScanView(draft: $scanDraft)
            }
        }
    }

    private var bulkIdentification: some View {
        // Each collection restores its own list, scroll position and review state.
        BulkIdentificationView()
            .id(appState.selectedCollectionID)
    }
}

// In tabletop mode the sidebar can float over the photo. Dismiss it on
// selection, then restore the two columns when the fold changes direction.
struct StampSplitNavigation {
    var visibility: NavigationSplitViewVisibility = .all
    var compactColumn: NavigationSplitViewColumn = .sidebar {
        didSet {
            if compactColumn == .sidebar { usedTabletopDetail = false }
        }
    }
    private var isTabletop = false
    private(set) var usedTabletopDetail = false

    mutating func showDetail() {
        compactColumn = .detail
        if isTabletop {
            usedTabletopDetail = true
            visibility = .detailOnly
        }
    }

    mutating func showSidebar() {
        compactColumn = .sidebar
        if isTabletop { visibility = .all }
    }

    mutating func updateTabletop(_ active: Bool) {
        guard isTabletop != active else { return }
        isTabletop = active
        if active && compactColumn == .detail {
            showDetail()
        } else {
            visibility = .all
        }
    }
}

extension View {
    // A detail shown by hiding a floating sidebar may have no system Back
    // button when it becomes the only column on the outer display.
    func stampDetailNavigation(
        _ navigation: Binding<StampSplitNavigation>,
        compact: Bool,
        title: LocalizedStringKey,
        backAction: (() -> Void)? = nil
    ) -> some View {
        let needsBack = backAction != nil || (compact && navigation.wrappedValue.usedTabletopDetail)
        return navigationBarBackButtonHidden(needsBack)
            .toolbar {
                if needsBack {
                    ToolbarItem(placement: .topBarLeading) {
                        Button(title, systemImage: "chevron.backward") {
                            if let backAction {
                                backAction()
                            } else {
                                navigation.wrappedValue.showSidebar()
                            }
                        }
                    }
                }
            }
    }

    func stampSplitNavigation(_ navigation: Binding<StampSplitNavigation>) -> some View {
        navigationSplitViewStyle(.balanced)
            .onGeometryChange(for: Bool.self) { proxy in
                guard let panels = proxy.stampPhotoPanels else { return false }
                return panels.photo.maxY <= panels.controls.minY
            } action: { active in
                navigation.wrappedValue.updateTabletop(active)
            }
    }
}
