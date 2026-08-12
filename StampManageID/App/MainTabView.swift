import SwiftUI

struct MainTabView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        currentContent
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Color.clear
                    .frame(height: 136)
            }
            .overlay(alignment: .bottom) {
                StampTabBar(
                    selection: $appState.selectedTab,
                    isIdentificationAccessAllowed: appState.isIdentificationAccessAllowed
                )
                .ignoresSafeArea(edges: .bottom)
            }
            .onChange(of: appState.selectedTab) { _, selectedTab in
                switch selectedTab {
                case .identification:
                    appState.resetIdentificationForNewCapture()
                case .bulkIdentification:
                    if appState.bulkCapturedImagesRequest == nil {
                        appState.requestBulkPhotoSelection()
                    }
                default:
                    break
                }
            }
    }

    @ViewBuilder
    private var currentContent: some View {
        switch appState.selectedTab {
        case .browse:
            SavedListView()
        case .identification:
            ScanView()
        case .bulkIdentification:
            BulkIdentificationView()
        case .reports:
            ReportsView()
        case .settings:
            SavedListView()
        }
    }
}

private struct StampTabBar: View {
    @Binding var selection: AppTab
    let isIdentificationAccessAllowed: Bool

    private let tabs: [StampTabItem] = [
        StampTabItem(tab: .browse, title: "Browse", systemImage: "rectangle.stack", selectedWidth: 110),
        StampTabItem(tab: .identification, title: "Identify", systemImage: "viewfinder", selectedWidth: 110, requiresIdentificationAccess: true),
        StampTabItem(tab: .bulkIdentification, title: "Bulk Id", systemImage: "rectangle.stack.badge.plus", selectedWidth: 110, requiresIdentificationAccess: true),
        StampTabItem(tab: .reports, title: "Reports", systemImage: "chart.bar", selectedWidth: 110)
    ]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(tabs) { item in
                let isLocked = item.requiresIdentificationAccess && !isIdentificationAccessAllowed
                Button {
                    guard !isLocked else { return }
                    selection = item.tab
                } label: {
                    StampTabButton(item: item, isSelected: selection == item.tab, isLocked: isLocked)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(item.title)
                .disabled(isLocked)
            }
        }
        .padding(6)
        .frame(maxWidth: 430)
        .background {
            Capsule()
                .fill(.regularMaterial)
            Capsule()
                .fill(Color(.systemBackground).opacity(0.86))
        }
        .clipShape(Capsule())
        .overlay {
            Capsule()
                .stroke(Color.white.opacity(0.18), lineWidth: 1)
        }
        .shadow(color: .black.opacity(0.28), radius: 18, x: 0, y: 8)
        .padding(.horizontal, 18)
        .padding(.top, 8)
    }
}

private struct StampTabButton: View {
    let item: StampTabItem
    let isSelected: Bool
    let isLocked: Bool

    var body: some View {
        VStack(spacing: 3) {
            Image(systemName: item.systemImage)
                .font(.system(size: 25, weight: .semibold))
                .symbolRenderingMode(.hierarchical)
                .frame(height: 28)

            Text(item.title)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .allowsTightening(true)
                .frame(maxWidth: .infinity)
        }
        .foregroundStyle(foregroundColor)
        .frame(width: isSelected ? item.selectedWidth : 70, height: 64)
        .background {
            if isSelected {
                Capsule()
                    .fill(Color.primary.opacity(0.14))
            }
        }
        .contentShape(Capsule())
        .opacity(isLocked ? 0.42 : 1)
        .animation(.snappy(duration: 0.2), value: isSelected)
    }

    private var foregroundColor: Color {
        if isLocked {
            return .secondary
        }

        return isSelected ? .stampBlue : .primary
    }
}

private struct StampTabItem: Identifiable {
    let tab: AppTab
    let title: LocalizedStringKey
    let systemImage: String
    let selectedWidth: CGFloat
    var requiresIdentificationAccess = false

    var id: AppTab { tab }
}
