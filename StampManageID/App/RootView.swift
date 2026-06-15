import SwiftUI

struct RootView: View {
    @EnvironmentObject private var appState: AppState
    @AppStorage("hasCompletedOnboarding") private var hasCompletedOnboarding = false
    @State private var isShowingStartupPaywall = false
    @State private var hasRequestedStartupPaywall = false

    var body: some View {
        Group {
            if hasCompletedOnboarding {
                MainTabView()
            } else {
                OnboardingView {
                    hasCompletedOnboarding = true
                    presentStartupPaywallIfNeeded()
                }
            }
        }
        .subscriptionPaywall(isPresented: $isShowingStartupPaywall)
        .onAppear {
            guard hasCompletedOnboarding else { return }
            presentStartupPaywallIfNeeded()
        }
        .onChange(of: appState.subscriptionState) { _, _ in
            guard hasCompletedOnboarding else { return }
            presentStartupPaywallIfNeeded()
        }
    }

    private func presentStartupPaywallIfNeeded() {
        guard !hasRequestedStartupPaywall else { return }
        guard appState.subscriptionState == SubscriptionState.inactive else { return }
        guard !appState.hasActiveSubscription else { return }
        hasRequestedStartupPaywall = true
        isShowingStartupPaywall = true
    }
}
